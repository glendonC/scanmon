class_name PvPMatchController
extends Node
## Client-Side Live Room 1v1 Battle Court PvP Coordinator (Godot 4.7.2).
##
## Bridges `RoomSyncClient` server-authoritative PvP events with local gameplay,
## `BattleCourtController`, `RemotePeerAvatar`, and `CombatSpatialSim` without
## directly modifying `ui/*.gd` - cleanly emitting state signals to `main_controller.gd`.
##
## Supports BOTH:
##   - Active Combatant Mode (Local Mac/iOS vs Phone/Mac/iOS peer inside the Battle Court)
##   - Live Spectator Mode (Two phones/peers dueling live inside the room's Battle Court on the Host big screen!)

signal pvp_challenge_prompt_changed(challenge: Dictionary)
signal pvp_match_activated(match_data: Dictionary, is_local_fighting: bool)
signal pvp_match_updated(match_data: Dictionary, last_event: Dictionary)
signal pvp_match_finished(summary: Dictionary)
signal pvp_callout(message: String, accent: Color)

var room_client: RoomSyncClient = null
var active_match: Dictionary = {}
var pending_incoming_challenge: Dictionary = {}
var pending_outgoing_target_id: String = ""
var leaderboard: Array = []

var is_local_fighting: bool = false
var is_spectating: bool = false
var opponent_peer_id: String = ""
var local_fighter_slot: String = ""  # "fighter_a" | "fighter_b" | ""


func bind_room_client(client: RoomSyncClient) -> void:
	if room_client == client:
		return
	room_client = client
	if room_client == null:
		return
	if not room_client.pvp_challenge_received.is_connected(_on_pvp_challenge_received):
		room_client.pvp_challenge_received.connect(_on_pvp_challenge_received)
	if not room_client.pvp_challenge_declined.is_connected(_on_pvp_challenge_declined):
		room_client.pvp_challenge_declined.connect(_on_pvp_challenge_declined)
	if not room_client.pvp_match_started.is_connected(_on_pvp_match_started):
		room_client.pvp_match_started.connect(_on_pvp_match_started)
	if not room_client.pvp_match_state_updated.is_connected(_on_pvp_match_state_updated):
		room_client.pvp_match_state_updated.connect(_on_pvp_match_state_updated)
	if not room_client.pvp_match_ended.is_connected(_on_pvp_match_ended):
		room_client.pvp_match_ended.connect(_on_pvp_match_ended)
	if not room_client.room_disconnected.is_connected(_on_room_disconnected):
		room_client.room_disconnected.connect(_on_room_disconnected)


func reset_state() -> void:
	active_match.clear()
	pending_incoming_challenge.clear()
	pending_outgoing_target_id = ""
	is_local_fighting = false
	is_spectating = false
	opponent_peer_id = ""
	local_fighter_slot = ""


func is_match_active() -> bool:
	return not active_match.is_empty()


func is_local_combatant() -> bool:
	return is_match_active() and is_local_fighting


func has_incoming_challenge() -> bool:
	return not pending_incoming_challenge.is_empty()


func get_active_match_id() -> String:
	return String(active_match.get("match_id", ""))


func get_opponent_peer_id() -> String:
	return opponent_peer_id


func get_court_center() -> Vector3:
	return _parse_vec3(active_match.get("court_center", [0.0, 0.0, 12.0]), Vector3(0.0, 0.0, 12.0))


func get_court_radius() -> float:
	return clampf(float(active_match.get("court_radius_m", 9.5)), 5.5, 18.0)


func get_local_corner_pos() -> Vector3:
	if local_fighter_slot.is_empty():
		return get_court_center()
	var f_raw: Variant = active_match.get(local_fighter_slot, {})
	if typeof(f_raw) == TYPE_DICTIONARY:
		return _parse_vec3((f_raw as Dictionary).get("corner_pos", []), get_court_center())
	return get_court_center()


func get_fighter_ids() -> PackedStringArray:
	var out := PackedStringArray()
	if not is_match_active():
		return out
	var fa: Variant = active_match.get("fighter_a", {})
	var fb: Variant = active_match.get("fighter_b", {})
	if typeof(fa) == TYPE_DICTIONARY and not String((fa as Dictionary).get("player_id", "")).is_empty():
		out.append(String((fa as Dictionary).get("player_id", "")))
	if typeof(fb) == TYPE_DICTIONARY and not String((fb as Dictionary).get("player_id", "")).is_empty():
		out.append(String((fb as Dictionary).get("player_id", "")))
	return out


func get_opponent_state() -> Dictionary:
	if not is_local_combatant():
		return {}
	var opp_key := "fighter_b" if local_fighter_slot == "fighter_a" else "fighter_a"
	var opp_raw: Variant = active_match.get(opp_key, {})
	return (opp_raw as Dictionary).duplicate(true) if typeof(opp_raw) == TYPE_DICTIONARY else {}


func get_local_fighter_state() -> Dictionary:
	if not is_local_combatant() or local_fighter_slot.is_empty():
		return {}
	var loc_raw: Variant = active_match.get(local_fighter_slot, {})
	return (loc_raw as Dictionary).duplicate(true) if typeof(loc_raw) == TYPE_DICTIONARY else {}


# -----------------------------------------------------------------------------
# Outbound Actions (Called by MainController hotkeys / peer interactions)
# -----------------------------------------------------------------------------

func challenge_peer(
	target_player_id: String,
	city_id: String,
	court_center: Vector3,
	court_radius_m: float = 9.5
) -> bool:
	if room_client == null or not room_client.is_connected_to_room():
		return false
	if is_match_active():
		pvp_callout.emit("A Battle Court duel is already live in this room!", Color(1.0, 0.78, 0.36))
		return false
	var sent := room_client.send_pvp_challenge(target_player_id, city_id, court_center, court_radius_m)
	if sent:
		pending_outgoing_target_id = target_player_id
		pvp_callout.emit("DUEL CHALLENGE SENT — WAITING FOR ACCEPT", Color(0.96, 0.78, 0.34))
	return sent


func accept_incoming_challenge() -> bool:
	if room_client == null or pending_incoming_challenge.is_empty():
		return false
	var cid := String(pending_incoming_challenge.get("challenge_id", ""))
	if cid.is_empty():
		return false
	var ok := room_client.respond_pvp_challenge(cid, true)
	if ok:
		pending_incoming_challenge.clear()
		pvp_challenge_prompt_changed.emit({})
	return ok


func decline_incoming_challenge() -> bool:
	if room_client == null or pending_incoming_challenge.is_empty():
		return false
	var cid := String(pending_incoming_challenge.get("challenge_id", ""))
	if cid.is_empty():
		return false
	var ok := room_client.respond_pvp_challenge(cid, false)
	pending_incoming_challenge.clear()
	pvp_challenge_prompt_changed.emit({})
	return ok


func report_local_hit(
	damage: int,
	poise_damage: int,
	channel: String,
	ability_name: String,
	primitive: String = "Impulse",
	origin: Vector3 = Vector3.ZERO,
	target_pos: Vector3 = Vector3.ZERO
) -> bool:
	if room_client == null or not is_local_combatant():
		return false
	var mid := get_active_match_id()
	if mid.is_empty():
		return false
	return room_client.send_pvp_attack(
		mid,
		clampi(damage, 1, 38),
		clampi(poise_damage, 0, 34),
		channel,
		ability_name,
		primitive,
		origin,
		target_pos
	)


func forfeit_current_match() -> bool:
	if room_client == null or not is_local_combatant():
		return false
	return room_client.send_pvp_forfeit(get_active_match_id())


# -----------------------------------------------------------------------------
# Inbound Server Event Handlers
# -----------------------------------------------------------------------------

func _on_pvp_challenge_received(ev: Dictionary) -> void:
	var local_id := room_client.get_local_player_id() if room_client != null else ""
	var target_id := String(ev.get("target_id", ""))
	var challenger_id := String(ev.get("challenger_id", ""))
	var challenger_name := String(ev.get("challenger_name", "SCOUT"))
	var challenger_sp := String(ev.get("challenger_species", "Scanmon"))
	if not local_id.is_empty() and target_id == local_id and not is_match_active():
		pending_incoming_challenge = ev.duplicate(true)
		pvp_challenge_prompt_changed.emit(pending_incoming_challenge.duplicate(true))
		pvp_callout.emit(
			"%s (%s) CHALLENGES YOU!  [Y] ACCEPT  ·  [X] DECLINE" % [challenger_name.to_upper(), challenger_sp],
			Color(1.0, 0.80, 0.34)
		)
	elif challenger_id != local_id and target_id != local_id:
		var target_name := String(ev.get("target_name", "SCOUT"))
		pvp_callout.emit(
			"%s CHALLENGED %s TO A BATTLE COURT DUEL" % [challenger_name.to_upper(), target_name.to_upper()],
			Color(0.70, 0.88, 1.0)
		)


func _on_pvp_challenge_declined(ev: Dictionary) -> void:
	var cid := String(ev.get("challenge_id", ""))
	if String(pending_incoming_challenge.get("challenge_id", "")) == cid:
		pending_incoming_challenge.clear()
		pvp_challenge_prompt_changed.emit({})
	var local_id := room_client.get_local_player_id() if room_client != null else ""
	if String(ev.get("challenger_id", "")) == local_id:
		pending_outgoing_target_id = ""
		pvp_callout.emit(
			"%s DECLINED THE DUEL" % String(ev.get("target_name", "SCOUT")).to_upper(),
			Color(0.82, 0.82, 0.88)
		)


func _on_pvp_match_started(payload: Dictionary) -> void:
	var match_raw: Variant = payload.get("match", payload)
	if typeof(match_raw) != TYPE_DICTIONARY:
		return
	active_match = (match_raw as Dictionary).duplicate(true)
	if payload.has("leaderboard") and typeof(payload["leaderboard"]) == TYPE_ARRAY:
		leaderboard = (payload["leaderboard"] as Array).duplicate(true)

	pending_incoming_challenge.clear()
	pending_outgoing_target_id = ""
	pvp_challenge_prompt_changed.emit({})

	var local_id := room_client.get_local_player_id() if room_client != null else ""
	var fa: Dictionary = active_match.get("fighter_a", {}) as Dictionary
	var fb: Dictionary = active_match.get("fighter_b", {}) as Dictionary
	var fa_id := String(fa.get("player_id", ""))
	var fb_id := String(fb.get("player_id", ""))

	if not local_id.is_empty() and fa_id == local_id:
		is_local_fighting = true
		is_spectating = false
		local_fighter_slot = "fighter_a"
		opponent_peer_id = fb_id
	elif not local_id.is_empty() and fb_id == local_id:
		is_local_fighting = true
		is_spectating = false
		local_fighter_slot = "fighter_b"
		opponent_peer_id = fa_id
	else:
		is_local_fighting = false
		is_spectating = true
		local_fighter_slot = ""
		opponent_peer_id = ""

	pvp_match_activated.emit(active_match.duplicate(true), is_local_fighting)
	var a_name := String(fa.get("player_name", "FIGHTER A")).to_upper()
	var b_name := String(fb.get("player_name", "FIGHTER B")).to_upper()
	if is_local_fighting:
		pvp_callout.emit("BATTLE COURT LIVE — %s VS %s!" % [a_name, b_name], Color(1.0, 0.44, 0.28))
	else:
		pvp_callout.emit("SPECTATING LIVE DUEL: %s VS %s" % [a_name, b_name], Color(0.55, 0.90, 1.0))


func _on_pvp_match_state_updated(payload: Dictionary) -> void:
	var match_raw: Variant = payload.get("match", null)
	if typeof(match_raw) == TYPE_DICTIONARY:
		active_match = (match_raw as Dictionary).duplicate(true)
	var ev_raw: Variant = payload.get("event", active_match.get("last_event", {}))
	var ev: Dictionary = (ev_raw as Dictionary).duplicate(true) if typeof(ev_raw) == TYPE_DICTIONARY else {}
	pvp_match_updated.emit(active_match.duplicate(true), ev)


func _on_pvp_match_ended(summary: Dictionary) -> void:
	if summary.has("leaderboard") and typeof(summary["leaderboard"]) == TYPE_ARRAY:
		leaderboard = (summary["leaderboard"] as Array).duplicate(true)
	reset_state()
	var w_name := String(summary.get("winner_name", "SCOUT")).to_upper()
	var w_sp := String(summary.get("winner_species", "Scanmon"))
	pvp_callout.emit("★ %s (%s) WINS THE BATTLE COURT!" % [w_name, w_sp], Color(0.32, 0.96, 0.66))
	pvp_match_finished.emit(summary.duplicate(true))


func _on_room_disconnected(_reason: String) -> void:
	if is_match_active() or has_incoming_challenge():
		reset_state()
		pvp_challenge_prompt_changed.emit({})


static func _parse_vec3(raw: Variant, fallback: Vector3) -> Vector3:
	if typeof(raw) == TYPE_ARRAY and (raw as Array).size() >= 3:
		var a := raw as Array
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback
