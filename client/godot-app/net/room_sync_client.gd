class_name RoomSyncClient
extends Node
## Real-Time Shared Room Multiplayer WebSocket Client for Scanmon (Godot 4.7.2).
##
## Uses native Godot 4.7.2 `WebSocketPeer` (zero external plugins) to connect to
## `/v1/rooms/{code}/ws` over LAN Wi-Fi or localhost, throttle local locomotion
## broadcasts to a strict 20 Hz ceiling (0.05s), exchange live `scanmon.blueprint.v1`
## updates (including Compounding Species First-Discovery dynamic shells), broadcast ability VFX /
## shared NYC world reactions / social emotes, measure live RTT ping/pong, and
## gracefully auto-reconnect with exponential backoff on transient network drops.

signal room_connected(room_code: String)
signal room_disconnected(reason: String)
signal peer_joined(peer_id: String, peer_info: Dictionary)
signal peer_state_updated(peer_id: String, state: Dictionary)
signal peer_blueprint_updated(peer_id: String, blueprint: Dictionary)
## A player in the room has just hatched a creature from a scan (not merely switched creatures).
## `info`: player_name, species_name, blueprint, new_species.
signal peer_hatched(peer_id: String, info: Dictionary)
signal peer_ability_received(peer_id: String, event: Dictionary)
signal peer_world_reaction_received(peer_id: String, event: Dictionary)
signal peer_emote_received(peer_id: String, emote: Dictionary)
signal peer_left(peer_id: String)
signal latency_updated(rtt_ms: int)
signal boss_state_received(boss_state: Dictionary)
signal boss_defeated_received(summary: Dictionary)
signal boss_weakpoint_broken_received(event_data: Dictionary)
signal peer_trainer_updated(peer_id: String, trainer_appearance: Dictionary, control_mode: String)
signal auth_rejected(reason: String)
signal species_shell_ready(event_data: Dictionary)
signal splat_postcard_shared(event_data: Dictionary)
signal splat_postcard_downloaded(scsplat_bytes: PackedByteArray, title: String, city_id: String, sha256_hex: String)
signal splat_postcard_upload_failed(reason: String)
signal shell_asset_downloaded(slug: String, sha256: String, local_path: String, species_id: String)
signal shell_download_failed(slug: String, sha256: String, reason: String)
signal world_quests_synced(payload: Dictionary)
signal species_evolutions_synced(species_id: String, payload: Dictionary)
signal pvp_challenge_received(event_data: Dictionary)
signal pvp_challenge_declined(event_data: Dictionary)
signal pvp_match_started(payload: Dictionary)
signal pvp_match_state_updated(payload: Dictionary)
signal pvp_match_ended(summary: Dictionary)
signal ball_state_received(ball: Dictionary)
signal ball_goal_received(payload: Dictionary)

const AssemblerRef = preload("res://creatures/pipeline3b_assembler.gd")

const STATE_SEND_INTERVAL_S: float = 0.05  # 20 Hz state sync throttle
const PING_INTERVAL_S: float = 5.0
const WS_BUFFER_BYTES: int = 131072        # 128 KB framing headroom for 64 KB cap
const MAX_OUTBOUND_BYTES: int = 65536      # Matches server MAX_INBOUND_MESSAGE_BYTES
const MAX_SPLAT_BYTES: int = 1572864       # 1.5 MB hard cap matching Gateway /v1/splats
const MAX_SPLAT_COUNT: int = 24576         # Matches GaussianSplatRenderer.MAX_SPLATS & Gateway SPLAT_MAX_COUNT

const RECONNECT_INITIAL_DELAY_S: float = 1.0
const RECONNECT_MAX_DELAY_S: float = 10.0

const CLOSE_CODE_BAD_REQUEST: int = 4400
const CLOSE_CODE_UNAUTHORIZED: int = 4401
const CLOSE_CODE_REPLACED: int = 4402
const CLOSE_CODE_ROOM_FULL: int = 4408

# Pre-accept WS rejection yields code 1006 / -1 immediately after connect
const FAST_PREACCEPT_AUTH_WINDOW_MS: int = 1500
const FAST_PREACCEPT_AUTH_THRESHOLD: int = 2
const AUTH_FAILED_MESSAGE: String = "Auth Failed: Check LAN Token"
const VALID_BOSS_CHANNELS: PackedStringArray = ["Kinetic", "Electric", "Thermal", "Fluid", "Acoustic", "Optical"]

var auto_reconnect: bool = true

var _ws: WebSocketPeer = null
var _ws_base_url: String = ""
var _room_code: String = ""
var _player_id: String = ""
var _player_name: String = ""
var _bearer_token: String = ""
var _active_blueprint: Dictionary = {}

## The top-level blueprint fields the room accepts (the server's ALLOWED_BLUEPRINT_TOP_KEYS).
## Anything else the game keeps on a creature for itself, such as how it was met, is left out:
## the server refuses the whole update over one field it does not know.
const ROOM_BLUEPRINT_KEYS: Array[String] = [
	"schema_version", "specimen_id", "species_id", "display_name", "taxonomy", "morphology",
	"shader_uniforms", "combat_budget", "abilities", "personal_identity", "origin_swatch_card",
	"enrichment", "discovery_meta",
]
var _active_trainer_appearance: Dictionary = {}

var _is_connected: bool = false
var _manual_disconnect: bool = false
var _reconnect_pending: bool = false
var _reconnect_timer: float = 0.0
var _reconnect_attempts: int = 0
var _connect_started_ms: int = 0
var _consecutive_fast_auth_closes: int = 0

var _state_send_accum: float = STATE_SEND_INTERVAL_S
var _has_pending_state: bool = false
var _pending_state_payload: Dictionary = {}
var _ping_accum: float = 0.0
var _latency_ms: int = -1

# Connected remote peers keyed by peer_id (excludes local player)
var _peers: Dictionary = {}
var _world_prop_overrides: Dictionary = {}
var _active_boss_state: Dictionary = {}
var _active_pvp_match: Dictionary = {}
var _pvp_leaderboard: Array = []
var _inflight_shell_downloads: Dictionary = {}  # sha256 -> true
var _inflight_splat_downloads: Dictionary = {}  # sha256 -> true
var _http_base_url: String = ""


func _exit_tree() -> void:
	_manual_disconnect = true
	_reconnect_pending = false
	if _ws != null:
		var st := _ws.get_ready_state()
		if st == WebSocketPeer.STATE_OPEN or st == WebSocketPeer.STATE_CONNECTING:
			_ws.close(1000, "client_exit")
		_ws = null
	_is_connected = false


func _process(delta: float) -> void:
	# 1. Handle graceful auto-reconnect backoff timer
	if _reconnect_pending and not _manual_disconnect and auto_reconnect:
		_reconnect_timer -= delta
		if _reconnect_timer <= 0.0:
			_reconnect_pending = false
			_open_socket()
		return

	if _ws == null:
		return

	_ws.poll()
	var ready_state := _ws.get_ready_state()

	if ready_state == WebSocketPeer.STATE_OPEN:
		# Drain all inbound JSON frames
		while _ws != null and _ws.get_available_packet_count() > 0:
			var pkt: PackedByteArray = _ws.get_packet()
			if _ws.was_string_packet():
				_handle_inbound_text(pkt.get_string_from_utf8())

		# Flush throttled 20 Hz state_update if due
		_state_send_accum += delta
		if _is_connected and _has_pending_state and _state_send_accum >= STATE_SEND_INTERVAL_S:
			_flush_pending_state()

		# Periodic ping for live latency readout
		if _is_connected:
			_ping_accum += delta
			if _ping_accum >= PING_INTERVAL_S:
				_ping_accum = 0.0
				send_ping()

	elif ready_state == WebSocketPeer.STATE_CLOSED:
		var close_code: int = _ws.get_close_code()
		var close_reason: String = _ws.get_close_reason()
		_handle_socket_closed(close_code, close_reason)


# -----------------------------------------------------------------------------
# Public Connection & Inspection API
# -----------------------------------------------------------------------------

func connect_to_room(
	ws_base_url: String,
	room_code: String,
	player_id: String,
	player_name: String,
	initial_blueprint: Dictionary,
	bearer_token: String = ""
) -> Error:
	# Cleanly shut down any prior connection without triggering reconnect
	_close_socket_internal(false)

	_ws_base_url = _normalize_ws_base_url(ws_base_url)
	_http_base_url = _derive_http_base_url(_ws_base_url)
	_room_code = room_code.strip_edges().to_upper()
	_player_id = player_id.strip_edges()
	_player_name = player_name.strip_edges()
	if _player_name.is_empty():
		_player_name = _player_id.left(16).to_upper() if not _player_id.is_empty() else "TRAINER"
	_bearer_token = bearer_token.strip_edges()
	_active_blueprint = blueprint_for_room(initial_blueprint)

	_manual_disconnect = false
	_reconnect_pending = false
	_reconnect_attempts = 0
	_consecutive_fast_auth_closes = 0
	_state_send_accum = STATE_SEND_INTERVAL_S
	_has_pending_state = false
	_pending_state_payload.clear()
	_peers.clear()
	_world_prop_overrides.clear()
	_active_boss_state.clear()
	_active_pvp_match.clear()
	_pvp_leaderboard.clear()
	_latency_ms = -1

	if _ws_base_url.is_empty() or _room_code.length() != 4:
		push_warning("RoomSyncClient: Invalid ws_base_url (%s) or room_code (%s)" % [_ws_base_url, _room_code])
		return ERR_INVALID_PARAMETER

	return _open_socket()


func disconnect_from_room() -> void:
	var had_session: bool = (_ws != null or _is_connected or _reconnect_pending)
	_manual_disconnect = true
	_reconnect_pending = false
	_reconnect_attempts = 0
	_has_pending_state = false
	_pending_state_payload.clear()

	# Notify listeners of departed remote peers cleanly
	var existing_ids: Array = _peers.keys()
	_peers.clear()
	_world_prop_overrides.clear()
	for pid in existing_ids:
		peer_left.emit(String(pid))

	_close_socket_internal(true)
	if had_session:
		room_disconnected.emit("manual_disconnect")


func is_connected_to_room() -> bool:
	return _is_connected and _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func get_room_code() -> String:
	return _room_code


func get_local_player_id() -> String:
	return _player_id


func get_peer_count() -> int:
	return _peers.size()


func get_latency_ms() -> int:
	return _latency_ms


func get_world_prop_overrides() -> Dictionary:
	return _world_prop_overrides.duplicate(true)


func get_active_boss_state() -> Dictionary:
	return _active_boss_state.duplicate(true)


func get_active_pvp_match() -> Dictionary:
	return _active_pvp_match.duplicate(true)


func get_pvp_leaderboard() -> Array:
	return _pvp_leaderboard.duplicate(true)


func set_auto_reconnect(enabled: bool) -> void:
	auto_reconnect = enabled


func get_connected_peers_summary() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for pid in _peers.keys():
		var info: Dictionary = _peers[pid]
		var bp: Variant = info.get("blueprint", null)
		var species_id: String = String(info.get("species_id", ""))
		var species_name: String = String(info.get("species_name", ""))
		var dominant_material: String = ""
		if typeof(bp) == TYPE_DICTIONARY:
			var bp_dict := bp as Dictionary
			if species_id.is_empty():
				species_id = String(bp_dict.get("species_id", ""))
			if species_name.is_empty():
				species_name = String(bp_dict.get("display_name", ""))
			var tax: Variant = bp_dict.get("taxonomy", {})
			if typeof(tax) == TYPE_DICTIONARY:
				dominant_material = String((tax as Dictionary).get("dominant_material", ""))
		result.append({
			"player_id": String(pid),
			"player_name": String(info.get("player_name", String(pid))),
			"species_id": species_id,
			"species_name": species_name,
			"dominant_material": dominant_material,
			"pioneer_badge": bool(info.get("pioneer_badge", false)),
			"pos": info.get("pos", [0.0, 0.0, 0.0]),
			"yaw": float(info.get("yaw", 0.0)),
			"anim_state": String(info.get("anim_state", "Idle_Breath")),
			"coherence": float(info.get("coherence", 75.0)),
			"poise": float(info.get("poise", 74.0)),
			"control_mode": String(info.get("control_mode", "trainer")),
			"trainer_appearance": (info["trainer_appearance"] as Dictionary).duplicate(true) if typeof(info.get("trainer_appearance", null)) == TYPE_DICTIONARY else {},
			"is_simulated": bool(info.get("is_simulated", false)),
		})
	return result


# -----------------------------------------------------------------------------
# Public Outbound Sync API (20 Hz throttled state + immediate events)
# -----------------------------------------------------------------------------

func send_local_state(
	pos: Vector3,
	yaw: float,
	vel: Vector2,
	anim_state: String,
	coherence: float,
	poise: float,
	district: String,
	control_mode: String = "trainer",
	squad_positions: Array = []
) -> void:
	var clean_mode: String = "synchro" if control_mode.strip_edges().to_lower() == "synchro" else "trainer"
	var payload: Dictionary = {
		"type": "state_update",
		"pos": [snappedf(pos.x, 0.001), snappedf(pos.y, 0.001), snappedf(pos.z, 0.001)],
		"yaw": snappedf(yaw, 0.001),
		"vel": [snappedf(vel.x, 0.001), snappedf(vel.y, 0.001)],
		"anim_state": anim_state,
		"coherence": snappedf(coherence, 0.01),
		"poise": snappedf(poise, 0.01),
		"district": district,
		"control_mode": clean_mode,
	}
	if not squad_positions.is_empty():
		var clean_sq: Array = []
		for item in squad_positions:
			if clean_sq.size() >= 3:
				break
			if item is Vector3:
				var v := item as Vector3
				clean_sq.append([snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)])
			elif typeof(item) == TYPE_ARRAY and (item as Array).size() >= 3:
				var a := item as Array
				clean_sq.append([snappedf(float(a[0]), 0.001), snappedf(float(a[1]), 0.001), snappedf(float(a[2]), 0.001)])
		if not clean_sq.is_empty():
			payload["squad_positions"] = clean_sq
	_pending_state_payload = payload
	_has_pending_state = true
	if is_connected_to_room() and _state_send_accum >= STATE_SEND_INTERVAL_S:
		_flush_pending_state()


func send_trainer_appearance(
	profile: Dictionary,
	squad_species: Array = [],
	control_mode: String = "trainer"
) -> void:
	var clean_mode: String = "synchro" if control_mode.strip_edges().to_lower() == "synchro" else "trainer"
	var clean_species: Array = []
	for sp in squad_species:
		if clean_species.size() >= 3:
			break
		var s: String = String(sp).strip_edges().to_lower()
		if s.begins_with("species_") and s.length() <= 56:
			clean_species.append(s)

	var appearance: Dictionary = {
		"hair_style": String(profile.get("hair_style", "waves")).strip_edges().to_lower(),
		"outfit_style": String(profile.get("outfit_style", "parka")).strip_edges().to_lower(),
		"colorway_id": String(profile.get("colorway_id", "soho_terracotta")).strip_edges().to_lower(),
		"skin_tone_idx": clampi(int(profile.get("skin_tone_idx", 1)), 0, 7),
		"scanner_finish": String(profile.get("scanner_finish", "leica_silver")).strip_edges().to_lower(),
		"squad_species": clean_species,
		"control_mode": clean_mode,
	}
	_active_trainer_appearance = appearance.duplicate(true)
	if not is_connected_to_room():
		return
	_send_json({
		"type": "trainer_appearance_update",
		"trainer_appearance": _active_trainer_appearance.duplicate(true),
	})


func send_blueprint_update(bp: Dictionary, hatched: bool = false) -> void:
	## `hatched` marks the update sent when a scan has just become this creature, so the room can
	## say who hatched what.
	if bp.is_empty():
		return
	if String(bp.get("schema_version", "")) != "scanmon.blueprint.v1":
		push_warning("RoomSyncClient: Refusing to broadcast blueprint without schema_version == scanmon.blueprint.v1")
		return
	_active_blueprint = blueprint_for_room(bp)
	if not is_connected_to_room():
		return
	var payload: Dictionary = {
		"type": "blueprint_update",
		"blueprint": _active_blueprint,
		"pioneer_badge": _detect_pioneer_badge(_active_blueprint),
	}
	if hatched:
		payload["hatched"] = true
	_send_json(payload)


func send_ability_event(
	origin: Vector3,
	forward: Vector3,
	channel: String,
	display_name: String,
	radius_m: float,
	magnitude_milli: int,
	target_peer_id: String = ""
) -> void:
	if not is_connected_to_room():
		return
	var payload: Dictionary = {
		"type": "ability_event",
		"origin": [snappedf(origin.x, 0.001), snappedf(origin.y, 0.001), snappedf(origin.z, 0.001)],
		"forward": [snappedf(forward.x, 0.001), snappedf(forward.y, 0.001), snappedf(forward.z, 0.001)],
		"channel": channel,
		"display_name": display_name,
		"radius_m": snappedf(radius_m, 0.01),
		"magnitude_milli": magnitude_milli,
	}
	if not target_peer_id.is_empty():
		payload["target_peer_id"] = target_peer_id
	_send_json(payload)


func send_world_reaction_event(
	prop_id: String,
	reaction_kind: String,
	pos: Vector3,
	state: String,
	ttl_ticks: int
) -> void:
	if not is_connected_to_room() or prop_id.strip_edges().is_empty():
		return
	_send_json({
		"type": "world_reaction_event",
		"prop_id": prop_id,
		"reaction_kind": reaction_kind,
		"pos": [snappedf(pos.x, 0.001), snappedf(pos.y, 0.001), snappedf(pos.z, 0.001)],
		"state": state,
		"ttl_ticks": ttl_ticks,
	})


func send_emote(kind: String, target_peer_id: String = "") -> void:
	if not is_connected_to_room():
		return
	var clean_kind := kind.strip_edges().to_lower()
	if clean_kind.is_empty():
		return
	var payload: Dictionary = {
		"type": "emote_event",
		"kind": clean_kind,
	}
	if not target_peer_id.is_empty():
		payload["target_peer_id"] = target_peer_id
	_send_json(payload)


func send_ball_kick(rel_pos: Vector3, vel: Vector3) -> bool:
	## Plaza Ball: a local body touched the ball. Positions are relative to the pitch centre.
	if not is_connected_to_room():
		return false
	return _send_json({
		"type": "ball_kick",
		"pos": [snappedf(rel_pos.x, 0.001), snappedf(rel_pos.y, 0.001), snappedf(rel_pos.z, 0.001)],
		"vel": [snappedf(vel.x, 0.001), snappedf(vel.y, 0.001), snappedf(vel.z, 0.001)],
	})


func send_ball_goal(kick_seq: int, side: String) -> bool:
	## Plaza Ball: the shot with this sequence number crossed a goal line on this client.
	if not is_connected_to_room():
		return false
	return _send_json({"type": "ball_goal", "seq": kick_seq, "side": side})


func send_boss_spawn(city_id: String) -> void:
	if not is_connected_to_room():
		return
	var clean_city := city_id.strip_edges()
	if clean_city.is_empty():
		clean_city = "nyc_manhattan_lower"
	_send_json({
		"type": "boss_spawn_event",
		"city_id": clean_city,
	})


func send_boss_damage(
	damage: int,
	poise_damage: int,
	channel: String,
	weakpoint_id: String = "",
	city_id: String = ""
) -> void:
	if not is_connected_to_room():
		return
	var clean_ch := channel.strip_edges()
	if not VALID_BOSS_CHANNELS.has(clean_ch):
		clean_ch = "Kinetic"
	var payload: Dictionary = {
		"type": "boss_damage_event",
		"damage": clampi(damage, 1, 140),
		"poise_damage": clampi(poise_damage, 0, 80),
		"channel": clean_ch,
	}
	var clean_wp := weakpoint_id.strip_edges()
	var clean_city := city_id.strip_edges()
	# 100% backward-compat: legacy callers passed city_id as the 4th positional argument
	if clean_city.is_empty() and _looks_like_city_id(clean_wp):
		clean_city = clean_wp
		clean_wp = ""
	if not clean_wp.is_empty():
		payload["weakpoint_id"] = clean_wp.to_lower()
	if not clean_city.is_empty():
		payload["city_id"] = clean_city
	_send_json(payload)


static func _looks_like_city_id(val: String) -> bool:
	var low := val.strip_edges().to_lower()
	return (
		low.begins_with("nyc_")
		or low.begins_with("tokyo_")
		or low.begins_with("london_")
		or low.begins_with("seoul_")
	)


func send_ping() -> void:
	if not is_connected_to_room():
		return
	_send_json({
		"type": "ping",
		"client_time_ms": Time.get_ticks_msec(),
	})


# -----------------------------------------------------------------------------
# Pure-Local Headless Verification Helper (Tagged for Automated Tests Only)
# -----------------------------------------------------------------------------

func inject_simulated_peer_for_test(
	peer_id: String,
	peer_name: String,
	bp: Dictionary,
	pos: Vector3
) -> void:
	var bp_copy: Dictionary = bp.duplicate(true)
	var peer_info: Dictionary = {
		"player_id": peer_id,
		"player_name": peer_name,
		"pos": [pos.x, pos.y, pos.z],
		"yaw": 0.0,
		"vel": [0.0, 0.0],
		"anim_state": "Idle_Breath",
		"coherence": 75.0,
		"poise": 74.0,
		"district": "manhattan_pilot",
		"blueprint": bp_copy,
		"species_id": String(bp_copy.get("species_id", "")),
		"species_name": String(bp_copy.get("display_name", "")),
		"pioneer_badge": _detect_pioneer_badge(bp_copy),
		"is_simulated": true,
	}
	_peers[peer_id] = peer_info
	peer_joined.emit(peer_id, peer_info.duplicate(true))
	if not bp_copy.is_empty():
		peer_blueprint_updated.emit(peer_id, bp_copy.duplicate(true))


func remove_simulated_peer_for_test(peer_id: String) -> void:
	if _peers.has(peer_id):
		_peers.erase(peer_id)
		peer_left.emit(peer_id)


func simulate_preaccept_close_for_test(close_code: int, elapsed_ms: int = 120, bearer_token_override: String = "") -> void:
	if not bearer_token_override.is_empty():
		_bearer_token = bearer_token_override
	_manual_disconnect = false
	_is_connected = false
	_connect_started_ms = maxi(0, Time.get_ticks_msec() - maxi(0, elapsed_ms))
	_handle_socket_closed(close_code, "")


# -----------------------------------------------------------------------------
# Internal WebSocket Transport & Message Routing
# -----------------------------------------------------------------------------

static func _derive_http_base_url(ws_base: String) -> String:
	var u := ws_base.strip_edges()
	if u.begins_with("wss://"):
		return "https://" + u.substr(6)
	if u.begins_with("ws://"):
		return "http://" + u.substr(5)
	return u


func set_gateway_http_base_url(raw_url: String, bearer_token: String = "") -> void:
	var norm_ws := _normalize_ws_base_url(raw_url)
	_http_base_url = _derive_http_base_url(norm_ws)
	if not bearer_token.strip_edges().is_empty():
		_bearer_token = bearer_token.strip_edges()


func request_shell_download(
	slug: String,
	sha256: String,
	shell_url_path: String = "",
	species_id: String = ""
) -> bool:
	## Asynchronously download a missing content-addressed `.glb` shell from `/v1/shells/{sha256}.glb`,
	## SHA-256 verify BEFORE writing to the bounded `user://shells/` LRU cache, and emit
	## `shell_asset_downloaded` so live creatures hot-swap cleanly!
	var clean_slug := slug.strip_edges().to_lower()
	var clean_sha := sha256.strip_edges().to_lower()
	if not AssemblerRef.is_safe_shell_slug(clean_slug) or not AssemblerRef.is_valid_sha256_hex(clean_sha):
		shell_download_failed.emit(clean_slug, clean_sha, "INVALID_SLUG_OR_SHA256")
		return false

	# Fast-path: already bundled or SHA-256 verified in local user://shells/ LRU cache!
	var existing := AssemblerRef.get_verified_cached_shell_path("shell:%s" % clean_slug, clean_sha)
	if not existing.is_empty():
		shell_asset_downloaded.emit(clean_slug, clean_sha, existing, species_id)
		return true

	if _http_base_url.is_empty() or _inflight_shell_downloads.has(clean_sha):
		return false
	if not is_inside_tree():
		return false

	var rel_url := shell_url_path.strip_edges()
	var canonical_path := "/v1/shells/%s.glb" % clean_sha
	if rel_url.is_empty():
		rel_url = canonical_path
	var full_url := ""
	if rel_url.begins_with("http://") or rel_url.begins_with("https://"):
		# Strict same-origin guard so Bearer tokens can NEVER be sent to arbitrary external hosts!
		var expected_full := "%s%s" % [_http_base_url.trim_suffix("/"), canonical_path]
		if rel_url != expected_full:
			shell_download_failed.emit(clean_slug, clean_sha, "UNTRUSTED_SHELL_ORIGIN")
			return false
		full_url = rel_url
	else:
		if rel_url != canonical_path:
			shell_download_failed.emit(clean_slug, clean_sha, "UNTRUSTED_SHELL_PATH")
			return false
		full_url = "%s%s" % [_http_base_url.trim_suffix("/"), rel_url]

	_inflight_shell_downloads[clean_sha] = true
	var req := HTTPRequest.new()
	req.body_size_limit = AssemblerRef.MAX_SHELL_GLB_BYTES
	req.timeout = 12.0
	add_child(req)

	var headers := PackedStringArray(["Accept: model/gltf-binary"])
	if not _bearer_token.is_empty():
		headers.append("Authorization: Bearer %s" % _bearer_token)

	req.request_completed.connect(func(result: int, response_code: int, _resp_headers: PackedStringArray, body: PackedByteArray) -> void:
		_inflight_shell_downloads.erase(clean_sha)
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
			shell_download_failed.emit(clean_slug, clean_sha, "HTTP_%d_RES_%d" % [response_code, result])
			return
		var stored: Dictionary = AssemblerRef.store_verified_shell_glb(clean_slug, body, clean_sha)
		if bool(stored.get("ok", false)):
			shell_asset_downloaded.emit(clean_slug, clean_sha, String(stored.get("path", "")), species_id)
		else:
			shell_download_failed.emit(clean_slug, clean_sha, String(stored.get("reason", "VERIFY_FAILED")))
	)

	var err: Error = req.request(full_url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		_inflight_shell_downloads.erase(clean_sha)
		req.queue_free()
		shell_download_failed.emit(clean_slug, clean_sha, "REQUEST_ERR_%d" % err)
		return false
	return true


func ensure_blueprint_shells_downloaded(bp: Dictionary) -> int:
	## Inspect a received blueprint's `modular_parts` + `shell_hashes` and trigger
	## automatic download for any missing remote `shell:<slug>` binaries!
	var morph: Variant = bp.get("morphology", null)
	if typeof(morph) != TYPE_DICTIONARY:
		return 0
	var mdict := morph as Dictionary
	var parts: Variant = mdict.get("modular_parts", null)
	var hashes: Variant = mdict.get("shell_hashes", null)
	if typeof(parts) != TYPE_DICTIONARY or typeof(hashes) != TYPE_DICTIONARY:
		return 0
	var pdict := parts as Dictionary
	var hdict := hashes as Dictionary
	var sp_id := String(bp.get("species_id", ""))
	var triggered: int = 0
	var pairs: Array = [
		[String(pdict.get("back_shell", "")), String(hdict.get("torso_sha256", ""))],
		[String(pdict.get("head_crest", "")), String(hdict.get("crest_sha256", ""))],
	]
	for pair in pairs:
		var spec: String = pair[0]
		var sha: String = pair[1]
		if spec.begins_with("shell:") and AssemblerRef.is_valid_sha256_hex(sha):
			var slug := spec.substr(6).strip_edges().to_lower()
			if AssemblerRef.get_verified_cached_shell_path(spec, sha).is_empty():
				if request_shell_download(slug, sha, "/v1/shells/%s.glb" % sha, sp_id):
					triggered += 1
	return triggered


func fetch_world_quests_async(city_id: String = "") -> bool:
	## Non-blocking gateway sync for `GET /v1/world/quests` (client keeps full offline fallback).
	if _http_base_url.is_empty() or not is_inside_tree():
		return false
	var url := "%s/v1/world/quests" % _http_base_url
	if not city_id.strip_edges().is_empty():
		url += "?city_id=%s" % city_id.strip_edges().uri_encode()
	var req := HTTPRequest.new()
	req.timeout = 6.0
	add_child(req)
	var headers := PackedStringArray(["Accept: application/json"])
	if not _bearer_token.is_empty():
		headers.append("Authorization: Bearer %s" % _bearer_token)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			return
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if typeof(parsed) == TYPE_DICTIONARY:
			world_quests_synced.emit(parsed as Dictionary)
	)
	var err := req.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		return false
	return true


func fetch_species_evolutions_async(species_id: String) -> bool:
	## Non-blocking gateway sync for `GET /v1/species/{species_id}/evolutions` (0-pt power-creep verified).
	var sid := species_id.strip_edges().to_lower()
	if _http_base_url.is_empty() or not is_inside_tree() or not sid.begins_with("species_"):
		return false
	var url := "%s/v1/species/%s/evolutions" % [_http_base_url, sid.uri_encode()]
	var req := HTTPRequest.new()
	req.timeout = 6.0
	add_child(req)
	var headers := PackedStringArray(["Accept: application/json"])
	if not _bearer_token.is_empty():
		headers.append("Authorization: Bearer %s" % _bearer_token)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			return
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if typeof(parsed) == TYPE_DICTIONARY:
			species_evolutions_synced.emit(sid, parsed as Dictionary)
	)
	var err := req.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		return false
	return true


func send_splat_postcard_share(sha256_hex: String, city_id: String, title: String, splat_count: int) -> bool:
	var clean_sha := sha256_hex.strip_edges().to_lower()
	if not AssemblerRef.is_valid_sha256_hex(clean_sha):
		return false
	return _send_json({
		"type": "splat_postcard_share",
		"sha256": clean_sha,
		"city_id": city_id.strip_edges().left(48),
		"title": title.strip_edges().left(64),
		"splat_count": clampi(splat_count, 0, MAX_SPLAT_COUNT),
	})


func send_pvp_challenge(
	target_player_id: String,
	city_id: String = "",
	court_center: Vector3 = Vector3(0.0, 0.0, 12.0),
	court_radius_m: float = 9.5
) -> bool:
	var clean_target := target_player_id.strip_edges()
	if not is_connected_to_room() or clean_target.is_empty():
		return false
	var payload: Dictionary = {
		"type": "pvp_challenge_send",
		"target_player_id": clean_target,
		"court_center": [
			snappedf(court_center.x, 0.01),
			snappedf(court_center.y, 0.01),
			snappedf(court_center.z, 0.01),
		],
		"court_radius_m": snappedf(clampf(court_radius_m, 5.5, 18.0), 0.05),
	}
	var clean_city := city_id.strip_edges().left(48)
	if not clean_city.is_empty():
		payload["city_id"] = clean_city
	return _send_json(payload)


func respond_pvp_challenge(challenge_id: String, accept: bool) -> bool:
	var clean_cid := challenge_id.strip_edges()
	if not is_connected_to_room() or clean_cid.is_empty():
		return false
	return _send_json({
		"type": "pvp_challenge_respond",
		"challenge_id": clean_cid,
		"accept": accept,
	})


func send_pvp_attack(
	match_id: String,
	damage: int,
	poise_damage: int,
	channel: String,
	ability_name: String,
	primitive: String = "Impulse",
	origin: Vector3 = Vector3.ZERO,
	target_pos: Vector3 = Vector3.ZERO
) -> bool:
	if not is_connected_to_room() or match_id.strip_edges().is_empty():
		return false
	var clean_ch := channel.strip_edges()
	if not (clean_ch in VALID_BOSS_CHANNELS):
		clean_ch = "Kinetic"
	return _send_json({
		"type": "pvp_attack_event",
		"match_id": match_id.strip_edges(),
		"damage": clampi(damage, 1, 38),
		"poise_damage": clampi(poise_damage, 0, 34),
		"channel": clean_ch,
		"ability_name": ability_name.strip_edges().left(48),
		"primitive": primitive.strip_edges().left(32),
		"origin": [snappedf(origin.x, 0.01), snappedf(origin.y, 0.01), snappedf(origin.z, 0.01)],
		"target_pos": [snappedf(target_pos.x, 0.01), snappedf(target_pos.y, 0.01), snappedf(target_pos.z, 0.01)],
	})


func send_pvp_forfeit(match_id: String = "") -> bool:
	if not is_connected_to_room():
		return false
	var payload: Dictionary = {"type": "pvp_forfeit"}
	var clean_mid := match_id.strip_edges()
	if not clean_mid.is_empty():
		payload["match_id"] = clean_mid
	return _send_json(payload)


static func _sha256_hex_bytes(raw: PackedByteArray) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(raw)
	return hc.finish().hex_encode().to_lower()


func upload_and_share_splat_postcard(
	scsplat_bytes: PackedByteArray,
	city_id: String,
	title: String,
	splat_count: int
) -> bool:
	## Uploads a verified <= 1.5 MB compressed SCSPLAT1 3D Gaussian Splat postcard to
	## POST /v1/splats with X-Scanmon-Splat-Sha256 integrity header, then broadcasts
	## `splat_postcard_share` over the active room WebSocket!
	if scsplat_bytes.size() < 36 or scsplat_bytes.size() > MAX_SPLAT_BYTES:
		splat_postcard_upload_failed.emit("INVALID_SPLAT_SIZE")
		return false
	if scsplat_bytes.slice(0, 8).get_string_from_ascii() != "SCSPLAT1":
		splat_postcard_upload_failed.emit("INVALID_SCSPLAT1_MAGIC")
		return false
	if _http_base_url.is_empty() or not is_inside_tree():
		splat_postcard_upload_failed.emit("NO_GATEWAY_URL")
		return false

	var sha_hex: String = _sha256_hex_bytes(scsplat_bytes)
	var clean_city: String = city_id.strip_edges().left(48)
	var clean_title: String = title.strip_edges().left(64)
	var clean_count: int = clampi(splat_count, 0, MAX_SPLAT_COUNT)

	var req := HTTPRequest.new()
	req.timeout = 12.0
	add_child(req)
	var headers := PackedStringArray([
		"Content-Type: application/octet-stream",
		"X-Scanmon-Splat-Sha256: %s" % sha_hex,
	])
	if not _bearer_token.is_empty():
		headers.append("Authorization: Bearer %s" % _bearer_token)

	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			splat_postcard_upload_failed.emit("HTTP_%d_RES_%d" % [code, result])
			return
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		var confirmed_sha: String = sha_hex
		var confirmed_cnt: int = clean_count
		if typeof(parsed) == TYPE_DICTIONARY:
			var pd := parsed as Dictionary
			var srv_sha := String(pd.get("sha256", "")).strip_edges().to_lower()
			if AssemblerRef.is_valid_sha256_hex(srv_sha):
				confirmed_sha = srv_sha
			confirmed_cnt = clampi(int(pd.get("splat_count", clean_count)), 0, MAX_SPLAT_COUNT)
		if is_connected_to_room():
			send_splat_postcard_share(confirmed_sha, clean_city, clean_title, confirmed_cnt)
	)
	var url := "%s/v1/splats" % _http_base_url.trim_suffix("/")
	var err := req.request_raw(url, headers, HTTPClient.METHOD_POST, scsplat_bytes)
	if err != OK:
		req.queue_free()
		splat_postcard_upload_failed.emit("REQUEST_ERR_%d" % err)
		return false
	return true


func request_splat_download(
	sha256_hex: String,
	city_id: String = "",
	title: String = "3D Splat Postcard",
	splat_url_path: String = ""
) -> bool:
	## Asynchronously fetches a peer-shared 3D Splat Portal Postcard from
	## GET /v1/splats/{sha256}.scsplat (same-origin + SHA-256 verified before emit!).
	var clean_sha := sha256_hex.strip_edges().to_lower()
	if not AssemblerRef.is_valid_sha256_hex(clean_sha):
		return false
	if _http_base_url.is_empty() or _inflight_splat_downloads.has(clean_sha) or not is_inside_tree():
		return false

	var canonical_path := "/v1/splats/%s.scsplat" % clean_sha
	var rel_url := splat_url_path.strip_edges()
	if rel_url.is_empty():
		rel_url = canonical_path
	if rel_url != canonical_path:
		var expected_full := "%s%s" % [_http_base_url.trim_suffix("/"), canonical_path]
		if rel_url != expected_full:
			return false
	var full_url := "%s%s" % [_http_base_url.trim_suffix("/"), canonical_path]

	_inflight_splat_downloads[clean_sha] = true
	var req := HTTPRequest.new()
	req.body_size_limit = MAX_SPLAT_BYTES
	req.timeout = 12.0
	add_child(req)
	var headers := PackedStringArray(["Accept: application/octet-stream"])
	if not _bearer_token.is_empty():
		headers.append("Authorization: Bearer %s" % _bearer_token)

	var clean_city: String = city_id.strip_edges().left(48)
	var clean_title: String = title.strip_edges().left(64)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		_inflight_splat_downloads.erase(clean_sha)
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			return
		if body.size() < 36 or body.size() > MAX_SPLAT_BYTES:
			return
		if body.slice(0, 8).get_string_from_ascii() != "SCSPLAT1":
			return
		if _sha256_hex_bytes(body) != clean_sha:
			push_warning("RoomSyncClient: Splat postcard SHA-256 mismatch; rejected.")
			return
		splat_postcard_downloaded.emit(body, clean_title, clean_city, clean_sha)
	)
	var err := req.request(full_url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		_inflight_splat_downloads.erase(clean_sha)
		req.queue_free()
		return false
	return true


func simulate_species_shell_ready_for_test(event_data: Dictionary) -> void:
	_on_species_shell_ready(event_data)


func _on_species_shell_ready(msg: Dictionary) -> void:
	var ev := msg.duplicate(true)
	species_shell_ready.emit(ev)
	var sp_id := String(ev.get("species_id", ""))
	var shells: Variant = ev.get("shells", null)
	if typeof(shells) == TYPE_DICTIONARY:
		var sdict := shells as Dictionary
		for slot_key in ["torso", "crest"]:
			var item: Variant = sdict.get(slot_key, null)
			if typeof(item) == TYPE_DICTIONARY:
				var idict := item as Dictionary
				var slug := String(idict.get("slug", ""))
				var sha := String(idict.get("sha256", ""))
				var url := String(idict.get("url", ""))
				if not slug.is_empty() and AssemblerRef.is_valid_sha256_hex(sha):
					request_shell_download(slug, sha, url, sp_id)


static func _normalize_ws_base_url(raw_url: String) -> String:
	var u := raw_url.strip_edges()
	if u.is_empty():
		return ""
	if u.begins_with("https://"):
		u = "wss://" + u.substr(8)
	elif u.begins_with("http://"):
		u = "ws://" + u.substr(7)
	elif not u.begins_with("ws://") and not u.begins_with("wss://"):
		u = "ws://" + u
	# Allow callers to pass PlatformBridge.gateway_url (e.g. http://127.0.0.1:8787/v1/scans) gracefully
	if u.ends_with("/v1/scans"):
		u = u.substr(0, u.length() - 9)
	while u.ends_with("/"):
		u = u.substr(0, u.length() - 1)
	return u


static func blueprint_for_room(bp: Dictionary) -> Dictionary:
	## The copy of a creature that goes to the room: only the fields the server accepts. A species
	## this player founded keeps that mark where the server reads it (taxonomy.is_first_discovery).
	var out: Dictionary = {}
	for key in ROOM_BLUEPRINT_KEYS:
		if bp.has(key) and typeof(bp[key]) != TYPE_NIL:
			out[key] = without_nulls(bp[key])
	if bp.get("is_first_discovery", false) is bool and bool(bp.get("is_first_discovery", false)) and typeof(out.get("taxonomy", null)) == TYPE_DICTIONARY:
		(out["taxonomy"] as Dictionary)["is_first_discovery"] = true
	return out


static func without_nulls(value: Variant) -> Variant:
	## A deep copy with every null dictionary entry left out. The server writes "not set" as null;
	## the game reads fields with a default, and a default only applies to a key that is missing.
	if typeof(value) == TYPE_DICTIONARY:
		var out: Dictionary = {}
		for key in (value as Dictionary).keys():
			var item: Variant = (value as Dictionary)[key]
			if typeof(item) != TYPE_NIL:
				out[key] = without_nulls(item)
		return out
	if typeof(value) == TYPE_ARRAY:
		var items: Array = []
		for item in (value as Array):
			items.append(without_nulls(item))
		return items
	return value


static func is_first_discovery_blueprint(bp: Dictionary) -> bool:
	var tax: Variant = bp.get("taxonomy", null)
	if typeof(tax) != TYPE_DICTIONARY:
		return false
	var flag: Variant = (tax as Dictionary).get("is_first_discovery", false)
	return flag is bool and bool(flag)


static func _detect_pioneer_badge(bp: Dictionary) -> bool:
	if bp.is_empty():
		return false
	var tax: Variant = bp.get("taxonomy", {})
	if typeof(tax) == TYPE_DICTIONARY:
		var t := tax as Dictionary
		var tier := String(t.get("discovery_rarity_tier", "")).to_lower()
		var zone := String(t.get("match_zone", "")).to_lower()
		if tier == "pioneer" or zone == "first_discovery" or zone == "first_discovery_genesis":
			return true
	var morph: Variant = bp.get("morphology", {})
	if typeof(morph) == TYPE_DICTIONARY:
		var parts: Variant = (morph as Dictionary).get("modular_parts", {})
		if typeof(parts) == TYPE_DICTIONARY:
			var p := parts as Dictionary
			if String(p.get("back_shell", "")).begins_with("shell:") or String(p.get("head_crest", "")).begins_with("shell:"):
				return true
	return false


func _open_socket() -> Error:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = WS_BUFFER_BYTES
	_ws.outbound_buffer_size = WS_BUFFER_BYTES

	if not _bearer_token.is_empty():
		_ws.handshake_headers = PackedStringArray([
			"Authorization: Bearer %s" % _bearer_token,
		])

	var query_parts := PackedStringArray()
	if not _player_id.is_empty():
		query_parts.append("player_id=%s" % _player_id.uri_encode())
	if not _player_name.is_empty():
		query_parts.append("player_name=%s" % _player_name.uri_encode())
	# Note: LAN Bearer token is sent strictly via Authorization handshake header (never URL query!)
	# and pioneer_badge is derived server-side from validated blueprint taxonomy, never client query.

	var full_url := "%s/v1/rooms/%s/ws" % [_ws_base_url, _room_code.uri_encode()]
	if not query_parts.is_empty():
		full_url += "?" + "&".join(query_parts)

	_connect_started_ms = Time.get_ticks_msec()
	var err: Error = _ws.connect_to_url(full_url)
	if err != OK:
		push_warning("RoomSyncClient: connect_to_url failed for %s (err=%d)" % [_room_code, err])
		_ws = null
		_schedule_reconnect("connect_error_%d" % err)
	return err


func _close_socket_internal(send_close_frame: bool) -> void:
	_is_connected = false
	if _ws != null:
		if send_close_frame:
			var st := _ws.get_ready_state()
			if st == WebSocketPeer.STATE_OPEN or st == WebSocketPeer.STATE_CONNECTING:
				_ws.close(1000, "client_disconnect")
		_ws = null


func _flush_pending_state() -> void:
	if not _has_pending_state or _pending_state_payload.is_empty():
		return
	_state_send_accum = 0.0
	_has_pending_state = false
	_send_json(_pending_state_payload)


func _send_json(payload: Dictionary) -> bool:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	var text: String = JSON.stringify(payload)
	if text.to_utf8_buffer().size() > MAX_OUTBOUND_BYTES:
		push_warning("RoomSyncClient: Outbound JSON exceeded %d byte cap; dropped" % MAX_OUTBOUND_BYTES)
		return false
	return _ws.send_text(text) == OK


func _handle_socket_closed(close_code: int, close_reason: String) -> void:
	var was_connected: bool = _is_connected
	_is_connected = false
	_ws = null

	# Clear remote peers and notify scene controller cleanly
	var stale_ids: Array = _peers.keys()
	_peers.clear()
	for pid in stale_ids:
		peer_left.emit(String(pid))

	var reason_str: String = close_reason if not close_reason.is_empty() else ("closed_%d" % close_code)

	# Detect explicit 4401 OR consecutive fast pre-accept closes (1006 / -1 within 1.5s)
	# when a LAN Bearer token is set, and surface an explicit Auth Failed message instead of spin-reconnecting.
	if close_code == CLOSE_CODE_UNAUTHORIZED:
		_consecutive_fast_auth_closes = 0
		_reconnect_pending = false
		auth_rejected.emit(AUTH_FAILED_MESSAGE)
		room_disconnected.emit(AUTH_FAILED_MESSAGE)
		return

	if not was_connected and not _bearer_token.is_empty() and (close_code == 1006 or close_code == -1):
		var elapsed_ms: int = maxi(0, Time.get_ticks_msec() - _connect_started_ms)
		if elapsed_ms <= FAST_PREACCEPT_AUTH_WINDOW_MS:
			_consecutive_fast_auth_closes += 1
			if _consecutive_fast_auth_closes >= FAST_PREACCEPT_AUTH_THRESHOLD:
				_reconnect_pending = false
				auth_rejected.emit(AUTH_FAILED_MESSAGE)
				room_disconnected.emit(AUTH_FAILED_MESSAGE)
				return
		else:
			_consecutive_fast_auth_closes = 0
	else:
		_consecutive_fast_auth_closes = 0

	if was_connected or close_code in [CLOSE_CODE_ROOM_FULL, CLOSE_CODE_BAD_REQUEST]:
		room_disconnected.emit(reason_str)

	if _manual_disconnect or not auto_reconnect:
		return

	# Never spin-reconnect on explicit policy rejections (auth, full room, replaced session, bad room code)
	if close_code in [CLOSE_CODE_UNAUTHORIZED, CLOSE_CODE_REPLACED, CLOSE_CODE_ROOM_FULL, CLOSE_CODE_BAD_REQUEST]:
		return

	_schedule_reconnect(reason_str)


func _schedule_reconnect(_reason: String) -> void:
	if _manual_disconnect or not auto_reconnect:
		return
	_reconnect_attempts += 1
	var delay: float = minf(
		RECONNECT_MAX_DELAY_S,
		RECONNECT_INITIAL_DELAY_S * pow(2.0, float(mini(_reconnect_attempts - 1, 4)))
	)
	_reconnect_timer = delay
	_reconnect_pending = true


func _handle_inbound_text(raw_text: String) -> void:
	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var msg := parsed as Dictionary
	var msg_type: String = String(msg.get("type", ""))

	match msg_type:
		"room_snapshot", "room_welcome":
			_on_room_snapshot(msg)
		"peer_joined":
			_on_peer_joined(msg)
		"peer_state":
			_on_peer_state(msg)
		"peer_blueprint_changed":
			_on_peer_blueprint_changed(msg)
		"peer_trainer_updated":
			_on_peer_trainer_updated(msg)
		"peer_ability_event":
			var ab_pid: String = String(msg.get("player_id", ""))
			if not ab_pid.is_empty() and ab_pid != _player_id:
				peer_ability_received.emit(ab_pid, msg)
		"world_reaction_event":
			_on_world_reaction_event(msg)
		"peer_emote":
			var em_pid: String = String(msg.get("player_id", ""))
			if not em_pid.is_empty() and em_pid != _player_id:
				peer_emote_received.emit(em_pid, msg)
		"boss_state_event":
			_on_boss_state_event(msg)
		"boss_weakpoint_broken_event":
			_on_boss_weakpoint_broken_event(msg)
		"boss_defeated_event":
			_on_boss_defeated_event(msg)
		"species_shell_ready":
			_on_species_shell_ready(msg)
		"splat_postcard_shared":
			splat_postcard_shared.emit(msg.duplicate(true))
		"pvp_challenge_received":
			pvp_challenge_received.emit(msg.duplicate(true))
		"pvp_challenge_declined":
			pvp_challenge_declined.emit(msg.duplicate(true))
		"pvp_match_started":
			_on_pvp_match_started(msg)
		"pvp_match_state":
			_on_pvp_match_state(msg)
		"pvp_match_ended":
			_on_pvp_match_ended(msg)
		"peer_left":
			_on_peer_left(msg)
		"ball_state":
			var bs_raw: Variant = msg.get("ball", null)
			if typeof(bs_raw) == TYPE_DICTIONARY:
				ball_state_received.emit((bs_raw as Dictionary).duplicate(true))
		"ball_goal":
			ball_goal_received.emit(msg.duplicate(true))
		"pong":
			var sent_ms: int = int(msg.get("client_time_ms", -1))
			if sent_ms >= 0:
				_latency_ms = maxi(0, Time.get_ticks_msec() - sent_ms)
				latency_updated.emit(_latency_ms)
		"error":
			push_warning(
				"RoomSyncClient server error [%s]: %s"
				% [String(msg.get("code", "unknown")), String(msg.get("detail", ""))]
			)


func _on_room_snapshot(msg: Dictionary) -> void:
	var server_room: String = String(msg.get("room_code", _room_code))
	if not server_room.is_empty():
		_room_code = server_room
	var assigned_id: String = String(msg.get("self_player_id", ""))
	if not assigned_id.is_empty():
		_player_id = assigned_id

	_is_connected = true
	_reconnect_attempts = 0
	_consecutive_fast_auth_closes = 0
	_reconnect_pending = false
	_ping_accum = 0.0
	room_connected.emit(_room_code)

	# Immediately share our active creature blueprint & custom human trainer appearance!
	if not _active_blueprint.is_empty():
		send_blueprint_update(_active_blueprint)
	if not _active_trainer_appearance.is_empty():
		_send_json({
			"type": "trainer_appearance_update",
			"trainer_appearance": _active_trainer_appearance.duplicate(true),
		})

	# Sync existing peers in the room
	var snapshot_peers: Variant = msg.get("peers", [])
	if typeof(snapshot_peers) == TYPE_ARRAY:
		for item in (snapshot_peers as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var pinfo: Dictionary = without_nulls(item)
			var pid: String = String(pinfo.get("player_id", ""))
			if pid.is_empty() or pid == _player_id:
				continue
			_peers[pid] = pinfo
			peer_joined.emit(pid, pinfo.duplicate(true))
			var bp: Variant = pinfo.get("blueprint", null)
			if typeof(bp) == TYPE_DICTIONARY and not (bp as Dictionary).is_empty():
				var bp_copy := (bp as Dictionary).duplicate(true)
				ensure_blueprint_shells_downloaded(bp_copy)
				peer_blueprint_updated.emit(pid, bp_copy)
			var tapp: Variant = pinfo.get("trainer_appearance", null)
			if typeof(tapp) == TYPE_DICTIONARY and not (tapp as Dictionary).is_empty():
				var tmode: String = String(pinfo.get("control_mode", (tapp as Dictionary).get("control_mode", "trainer")))
				peer_trainer_updated.emit(pid, (tapp as Dictionary).duplicate(true), tmode)

	# Sync active shared NYC world prop overrides (ruptured hydrants, wet puddles)
	var overrides: Variant = msg.get("world_prop_overrides", {})
	if typeof(overrides) == TYPE_DICTIONARY:
		_world_prop_overrides = (overrides as Dictionary).duplicate(true)
		for prop_id in _world_prop_overrides.keys():
			var ov: Variant = _world_prop_overrides[prop_id]
			if typeof(ov) == TYPE_DICTIONARY:
				var ov_dict := (ov as Dictionary).duplicate(true)
				var owner_id: String = String(ov_dict.get("updated_by", "room_snapshot"))
				if not ov_dict.has("ttl_ticks") and ov_dict.has("remaining_ttl_ticks"):
					ov_dict["ttl_ticks"] = int(ov_dict["remaining_ttl_ticks"])
				peer_world_reaction_received.emit(owner_id, ov_dict)

	# Sync active Co-Op Raid Boss state on room join if present
	var boss_snap: Variant = msg.get("boss", null)
	if typeof(boss_snap) == TYPE_DICTIONARY:
		_active_boss_state = (boss_snap as Dictionary).duplicate(true)
		if bool(_active_boss_state.get("active", false)):
			boss_state_received.emit(_active_boss_state.duplicate(true))

	# Sync the Plaza Ball (newest kick and the goal tally) on room join
	var ball_snap: Variant = msg.get("ball", null)
	if typeof(ball_snap) == TYPE_DICTIONARY:
		ball_state_received.emit((ball_snap as Dictionary).duplicate(true))

	# Sync live Room PvP leaderboard, active Battle Court duel, and pending challenges
	var lb_snap: Variant = msg.get("pvp_leaderboard", [])
	if typeof(lb_snap) == TYPE_ARRAY:
		_pvp_leaderboard = (lb_snap as Array).duplicate(true)
	var pvp_snap: Variant = msg.get("active_pvp_match", null)
	if typeof(pvp_snap) == TYPE_DICTIONARY and not (pvp_snap as Dictionary).is_empty():
		_active_pvp_match = (pvp_snap as Dictionary).duplicate(true)
		pvp_match_started.emit({
			"match": _active_pvp_match.duplicate(true),
			"leaderboard": _pvp_leaderboard.duplicate(true),
		})
	else:
		_active_pvp_match.clear()
		var pend_snap: Variant = msg.get("pending_pvp_challenges", [])
		if typeof(pend_snap) == TYPE_ARRAY:
			for ch_item in (pend_snap as Array):
				if typeof(ch_item) == TYPE_DICTIONARY and String((ch_item as Dictionary).get("target_id", "")) == _player_id:
					pvp_challenge_received.emit((ch_item as Dictionary).duplicate(true))


func _on_pvp_match_started(msg: Dictionary) -> void:
	var m_raw: Variant = msg.get("match", null)
	if typeof(m_raw) == TYPE_DICTIONARY:
		_active_pvp_match = (m_raw as Dictionary).duplicate(true)
	var lb_raw: Variant = msg.get("leaderboard", null)
	if typeof(lb_raw) == TYPE_ARRAY:
		_pvp_leaderboard = (lb_raw as Array).duplicate(true)
	pvp_match_started.emit(msg.duplicate(true))


func _on_pvp_match_state(msg: Dictionary) -> void:
	var m_raw: Variant = msg.get("match", null)
	if typeof(m_raw) == TYPE_DICTIONARY:
		_active_pvp_match = (m_raw as Dictionary).duplicate(true)
	pvp_match_state_updated.emit(msg.duplicate(true))


func _on_pvp_match_ended(msg: Dictionary) -> void:
	_active_pvp_match.clear()
	var lb_raw: Variant = msg.get("leaderboard", null)
	if typeof(lb_raw) == TYPE_ARRAY:
		_pvp_leaderboard = (lb_raw as Array).duplicate(true)
	pvp_match_ended.emit(msg.duplicate(true))


func _on_boss_state_event(msg: Dictionary) -> void:
	var raw_boss: Variant = msg.get("boss", msg)
	if typeof(raw_boss) != TYPE_DICTIONARY:
		return
	var bdict: Dictionary = (raw_boss as Dictionary).duplicate(true)
	if msg.has("last_hit") and typeof(msg["last_hit"]) == TYPE_DICTIONARY:
		bdict["last_hit"] = (msg["last_hit"] as Dictionary).duplicate(true)
	if msg.has("triggered_by_name"):
		bdict["triggered_by_name"] = String(msg["triggered_by_name"])
	if msg.has("spawned_new"):
		bdict["spawned_new"] = bool(msg["spawned_new"])
	_active_boss_state = bdict.duplicate(true)
	boss_state_received.emit(bdict)


func _on_boss_defeated_event(msg: Dictionary) -> void:
	_active_boss_state["active"] = false
	_active_boss_state["hp"] = 0
	boss_defeated_received.emit(msg.duplicate(true))


func _on_boss_weakpoint_broken_event(msg: Dictionary) -> void:
	if msg.has("weakpoints") and typeof(msg["weakpoints"]) == TYPE_ARRAY:
		_active_boss_state["weakpoints"] = (msg["weakpoints"] as Array).duplicate(true)
	if msg.has("community_milestone") and typeof(msg["community_milestone"]) == TYPE_DICTIONARY:
		_active_boss_state["community_milestone"] = (msg["community_milestone"] as Dictionary).duplicate(true)
	boss_weakpoint_broken_received.emit(msg.duplicate(true))


func _on_peer_trainer_updated(msg: Dictionary) -> void:
	var pid: String = String(msg.get("player_id", ""))
	if pid.is_empty() or pid == _player_id:
		return
	var raw_app: Variant = msg.get("trainer_appearance", null)
	if typeof(raw_app) != TYPE_DICTIONARY:
		return
	var app_dict := (raw_app as Dictionary).duplicate(true)
	var mode_raw: String = String(msg.get("control_mode", app_dict.get("control_mode", "trainer"))).strip_edges().to_lower()
	var clean_mode: String = "synchro" if mode_raw == "synchro" else "trainer"
	var entry: Dictionary = _peers.get(pid, {"player_id": pid})
	entry["trainer_appearance"] = app_dict
	entry["control_mode"] = clean_mode
	if msg.has("player_name"):
		entry["player_name"] = String(msg["player_name"])
	_peers[pid] = entry
	peer_trainer_updated.emit(pid, app_dict.duplicate(true), clean_mode)


func _on_peer_joined(msg: Dictionary) -> void:
	var pid: String = String(msg.get("player_id", ""))
	if pid.is_empty() or pid == _player_id:
		return
	var peer_dict: Dictionary = {}
	var raw_peer: Variant = msg.get("peer", null)
	if typeof(raw_peer) == TYPE_DICTIONARY:
		peer_dict = without_nulls(raw_peer)
	else:
		peer_dict = without_nulls(msg)
	peer_dict["player_id"] = pid
	_peers[pid] = peer_dict
	peer_joined.emit(pid, peer_dict.duplicate(true))
	var tapp: Variant = peer_dict.get("trainer_appearance", null)
	if typeof(tapp) == TYPE_DICTIONARY and not (tapp as Dictionary).is_empty():
		var tmode: String = String(peer_dict.get("control_mode", (tapp as Dictionary).get("control_mode", "trainer")))
		peer_trainer_updated.emit(pid, (tapp as Dictionary).duplicate(true), tmode)


func _on_peer_state(msg: Dictionary) -> void:
	var pid: String = String(msg.get("player_id", ""))
	if pid.is_empty() or pid == _player_id:
		return
	var entry: Dictionary = _peers.get(pid, {"player_id": pid})
	for k in ["pos", "yaw", "vel", "anim_state", "coherence", "poise", "district", "control_mode", "squad_positions"]:
		if msg.has(k):
			entry[k] = msg[k]
	_peers[pid] = entry
	peer_state_updated.emit(pid, msg)


func _on_peer_blueprint_changed(msg: Dictionary) -> void:
	var pid: String = String(msg.get("player_id", ""))
	if pid.is_empty() or pid == _player_id:
		return
	var bp: Variant = msg.get("blueprint", null)
	if typeof(bp) != TYPE_DICTIONARY:
		return
	var bp_dict: Dictionary = without_nulls(bp)
	var entry: Dictionary = _peers.get(pid, {"player_id": pid})
	entry["blueprint"] = bp_dict
	entry["species_id"] = String(msg.get("species_id", bp_dict.get("species_id", "")))
	entry["species_name"] = String(msg.get("species_name", bp_dict.get("display_name", "")))
	if msg.has("player_name"):
		entry["player_name"] = String(msg["player_name"])
	if msg.has("pioneer_badge"):
		entry["pioneer_badge"] = bool(msg["pioneer_badge"])
	_peers[pid] = entry
	ensure_blueprint_shells_downloaded(bp_dict)
	peer_blueprint_updated.emit(pid, bp_dict.duplicate(true))
	if typeof(msg.get("hatched", false)) == TYPE_BOOL and bool(msg.get("hatched", false)):
		peer_hatched.emit(pid, {
			"player_name": String(entry.get("player_name", "Player")),
			"species_name": String(entry.get("species_name", bp_dict.get("display_name", ""))),
			"blueprint": bp_dict.duplicate(true),
			"new_species": is_first_discovery_blueprint(bp_dict),
		})


func _on_world_reaction_event(msg: Dictionary) -> void:
	var pid: String = String(msg.get("player_id", ""))
	var prop_id: String = String(msg.get("prop_id", ""))
	if not prop_id.is_empty():
		if int(msg.get("ttl_ticks", 0)) > 0:
			_world_prop_overrides[prop_id] = msg.duplicate(true)
		else:
			_world_prop_overrides.erase(prop_id)
	if pid != _player_id:
		peer_world_reaction_received.emit(pid, msg)


func _on_peer_left(msg: Dictionary) -> void:
	var pid: String = String(msg.get("player_id", ""))
	if pid.is_empty() or pid == _player_id:
		return
	_peers.erase(pid)
	peer_left.emit(pid)
