extends SceneTree
## Player identity verification (headless): every install of the game is its own player.
##   1. Two installs with default settings join a room as two different players (the real
##      coordinator join path, with a room client that records what it was asked to join as).
##   2. The id is random, URL safe, accepted by the server's rules, and survives a restart.
##   3. One process can be told to be another player (environment variable or command line),
##      so two windows on one machine can share a room.
##   4. Each install sends its own id on a scan (read off the wire by a local socket).
##   5. A save made under the old shared id still loads with every creature.
##   6. Live, only when asked: two real room clients on a running local server both stay
##      connected and each sees the other.
##   7. The creature screen never shows a player id: the first discovery chips name the
##      discoverer only when the creature's record carries a display name.
##   8. A species made by the system (the bundled canon, a kind seeded before an event, or no
##      discoverer recorded) is nobody's first discovery: no badge, no pioneer chip, no id.
##
## Run: /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_player_identity.gd
##
## Live part (free, fixture server):
##   SCANMON_LAN_TOKEN=<any text> tools/start_lan_room.sh --fixture --port 8796
##   SCANMON_IDENTITY_LIVE=1 SCANMON_GATEWAY_URL=http://127.0.0.1:8796 SCANMON_LAN_TOKEN=<same text> \
##     /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_player_identity.gd

const PlatformBridgeCls = preload("res://platform/platform_bridge.gd")
const RoomCoordCls = preload("res://scenes/room_multiplayer_coordinator.gd")
const RoomClientCls = preload("res://net/room_sync_client.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const InspectionScreenCls = preload("res://ui/inspection_screen.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const DS = preload("res://ui/design_system.gd")
const UIKitCls = preload("res://ui/ui_theme_kit.gd")

const OLD_SHARED_ID: String = "player_local_dev"
const OVERRIDE_ENV: String = "SCANMON_PLAYER_ID"
const SERVER_MAX_ID_LEN: int = 64
const URL_SAFE: String = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"


class StubMain extends Node:
	## The fields of MainController that the room join path reads.
	var platform_bridge: Node = null
	var room_client: Node = null
	var room_lobby_overlay: Node = null
	var director_overlay: Node = null
	var player: Node = null
	var _local_player_name: String = "Tester"


class RecordingRoomClient extends Node:
	var joined_as: Array[String] = []

	func connect_to_room(_url: String, _code: String, player_id: String, _name: String, _bp: Dictionary, _token: String = "") -> Error:
		joined_as.append(player_id)
		return OK


var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []
var _paths: Array[String] = []
var _nodes: Array[Node] = []


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		printerr("[FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== SCANMON PLAYER IDENTITY SUITE ===")
	# Default settings: no override left over from the shell that started the test.
	OS.unset_environment(OVERRIDE_ENV)
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_test_two_installs_join_as_two_players()
	_test_id_shape_and_restart()
	_test_override_for_a_second_window()
	await _test_scan_sends_own_id()
	_test_old_save_still_loads()
	await _test_live_room()
	await _test_no_player_id_on_creature_screen()
	await _test_system_species_is_nobodys_discovery()
	_cleanup()
	for _i in range(4):
		await process_frame
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(orphans_after == orphans_before, "0 orphan nodes after the suite (delta=%d)" % (orphans_after - orphans_before))
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed" % [_passed, _total])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for fl in _failures:
			print("  - ", fl)
		quit(1)


# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

func _identity_path(install: String) -> String:
	## One file per pretend install. The process id keeps two test runs on one machine apart.
	var path: String = "user://test_identity_%d_%s.json" % [OS.get_process_id(), install]
	if not _paths.has(path):
		_paths.append(path)
	return path


func _new_client(install: String) -> Node:
	## One game client, built the way MainController builds its bridge. `install` stands for
	## one copy of the game: two machines have two `user://` folders, so two identity files.
	var bridge: Node = PlatformBridgeCls.new()
	bridge.name = "PlatformBridge_%s_%d" % [install, _nodes.size()]
	bridge.set("identity_path", _identity_path(install))
	root.add_child(bridge)
	_nodes.append(bridge)
	return bridge


func _new_main(bridge: Node, room_client: Node, player_name: String) -> StubMain:
	var main := StubMain.new()
	main.platform_bridge = bridge
	main.room_client = room_client
	main._local_player_name = player_name
	root.add_child(main)
	root.add_child(room_client)
	_nodes.append(main)
	_nodes.append(room_client)
	return main


func _is_url_safe(id: String) -> bool:
	for i in range(id.length()):
		if not URL_SAFE.contains(id[i]):
			return false
	return not id.is_empty()


func _server_accepts(id: String) -> bool:
	## The room route keeps a stripped id of at most 64 characters; the scan route reads it from
	## a header. An id passes unchanged when it is short, URL safe and has no outer spaces.
	return _is_url_safe(id) and id.length() <= SERVER_MAX_ID_LEN and id == id.strip_edges() and id.uri_encode() == id


func _wait_until(check: Callable, seconds: float) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if check.call():
			return true
		await process_frame
	return bool(check.call())


func _cleanup() -> void:
	OS.unset_environment(OVERRIDE_ENV)
	for n in _nodes:
		if is_instance_valid(n):
			n.queue_free()
	_nodes.clear()
	for p in _paths:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	_paths.clear()


# -----------------------------------------------------------------------------
# 1. Two installs, default settings, one room
# -----------------------------------------------------------------------------

func _test_two_installs_join_as_two_players() -> void:
	print("\n[1/8] Two installs with default settings join as two players...")
	var bridge_a := _new_client("a")
	var bridge_b := _new_client("b")
	var rec_a := RecordingRoomClient.new()
	var rec_b := RecordingRoomClient.new()
	var main_a := _new_main(bridge_a, rec_a, "Ada")
	var main_b := _new_main(bridge_b, rec_b, "Ben")
	var coord_a := RoomCoordCls.new(main_a)
	var coord_b := RoomCoordCls.new(main_b)
	coord_a.on_join_room_requested("ws://127.0.0.1:8796", "NYC1", "Ada")
	coord_b.on_join_room_requested("ws://127.0.0.1:8796", "NYC1", "Ben")
	_assert(rec_a.joined_as.size() == 1 and rec_b.joined_as.size() == 1, "each client asked to join the room once")
	var id_a: String = rec_a.joined_as[0] if rec_a.joined_as.size() == 1 else ""
	var id_b: String = rec_b.joined_as[0] if rec_b.joined_as.size() == 1 else ""
	_assert(not id_a.is_empty() and not id_b.is_empty(), "both clients join with a player id")
	_assert(id_a != id_b, "two installs join the room as two different players (got '%s' and '%s'); the server closes the older of two connections that share an id" % [id_a, id_b])
	_assert(id_a != OLD_SHARED_ID and id_b != OLD_SHARED_ID, "no client joins as the old shared id '%s'" % OLD_SHARED_ID)
	_assert(id_a == String(bridge_a.player_id) and id_b == String(bridge_b.player_id), "the room is joined with the same id the bridge sends on scans")
	coord_a.dispose()
	coord_b.dispose()


# -----------------------------------------------------------------------------
# 2. Shape of the id, and a restart
# -----------------------------------------------------------------------------

func _test_id_shape_and_restart() -> void:
	print("\n[2/8] The id is random, URL safe and kept across a restart...")
	var first := _new_client("restart")
	var id: String = String(first.player_id)
	_assert(_server_accepts(id), "the id passes the server's rules unchanged: URL safe, at most %d characters (got '%s')" % [SERVER_MAX_ID_LEN, id])
	_assert(id.length() >= 12, "the id is long enough that two installs do not collide (length %d)" % id.length())
	var user_name: String = OS.get_environment("USER").strip_edges().to_lower()
	var hardware_id: String = OS.get_unique_id().strip_edges().to_lower()
	_assert(user_name.length() < 3 or not id.to_lower().contains(user_name), "the id does not contain the user name")
	_assert(hardware_id.length() < 3 or not id.to_lower().contains(hardware_id), "the id does not contain the machine's hardware id")
	# Two installs on this same machine differ (section 1), so the id cannot be derived from it.

	var saved: bool = FileAccess.file_exists(_identity_path("restart"))
	_assert(saved, "the id is saved under user:// the first time it is needed")
	var again := _new_client("restart")
	_assert(String(again.player_id) == id and id != OLD_SHARED_ID, "a restart of the same install keeps the same id")

	# A damaged identity file must not stop the game: it gets a fresh id and a readable file.
	var damaged_path: String = _identity_path("damaged")
	var f := FileAccess.open(damaged_path, FileAccess.WRITE)
	f.store_string("{ not json")
	f.close()
	var healed := _new_client("damaged")
	var healed_id: String = String(healed.player_id)
	_assert(_server_accepts(healed_id) and healed_id != OLD_SHARED_ID, "a damaged identity file is replaced by a fresh id")
	var healed_again := _new_client("damaged")
	_assert(String(healed_again.player_id) == healed_id, "the replaced identity file is kept from then on")

	# An identity file holding something the server would change is not used as it is.
	var odd_path: String = _identity_path("odd")
	var g := FileAccess.open(odd_path, FileAccess.WRITE)
	g.store_string(JSON.stringify({"player_id": "has spaces and / slashes"}))
	g.close()
	var odd := _new_client("odd")
	_assert(_server_accepts(String(odd.player_id)), "an id in the file that is not URL safe is replaced")

	var default_path: String = String(first.get("identity_path")) if first.get("identity_path") != null else ""
	var game_default: String = String((PlatformBridgeCls as Script).get_script_constant_map().get("DEFAULT_IDENTITY_PATH", ""))
	_assert(default_path.begins_with("user://") and game_default.begins_with("user://"), "the game keeps the id under user://")


# -----------------------------------------------------------------------------
# 3. A second window on the same machine
# -----------------------------------------------------------------------------

func _test_override_for_a_second_window() -> void:
	print("\n[3/8] One process can be told to be another player...")
	var window_one := _new_client("shared")
	var saved_id: String = String(window_one.player_id)

	OS.set_environment(OVERRIDE_ENV, "second-window")
	var window_two := _new_client("shared")
	_assert(String(window_two.player_id) == "second-window", "%s makes this process that player (got '%s')" % [OVERRIDE_ENV, String(window_two.player_id)])
	_assert(String(window_two.player_id) != saved_id, "two windows that share one user:// folder are two players when one has the override")

	OS.set_environment(OVERRIDE_ENV, "  Player Two!/ ")
	var messy := _new_client("shared")
	_assert(String(messy.player_id) == "PlayerTwo", "an override is cleaned to URL safe characters (got '%s')" % String(messy.player_id))

	OS.set_environment(OVERRIDE_ENV, "x".repeat(200))
	var long_one := _new_client("shared")
	_assert(String(long_one.player_id).length() == SERVER_MAX_ID_LEN, "an override is cut to the %d characters the server keeps" % SERVER_MAX_ID_LEN)

	OS.set_environment(OVERRIDE_ENV, " !! ")
	var empty_one := _new_client("shared")
	_assert(String(empty_one.player_id) == saved_id, "an override with nothing usable in it falls back to the saved id")

	OS.unset_environment(OVERRIDE_ENV)
	var later := _new_client("shared")
	_assert(String(later.player_id) == saved_id, "the override is never saved: without it the install has its own id again")

	if window_one.has_method("player_id_from_args"):
		_assert(String(window_one.call("player_id_from_args", PackedStringArray(["--player-id=p2"]))) == "p2", "command line: --player-id=p2")
		_assert(String(window_one.call("player_id_from_args", PackedStringArray(["--fullscreen", "--player-id", "p3"]))) == "p3", "command line: --player-id p3")
		_assert(String(window_one.call("player_id_from_args", PackedStringArray(["--fullscreen"]))) == "", "command line: no id given means no override")
		_assert(String(window_one.call("player_id_from_args", PackedStringArray(["--player-id"]))) == "", "command line: a flag with no value means no override")
	else:
		_assert(false, "the bridge reads a player id from the command line (player_id_from_args)")


# -----------------------------------------------------------------------------
# 4. A scan carries the install's own id
# -----------------------------------------------------------------------------

func _read_scan_player_header(bridge: Node) -> String:
	## Sends one scan to a socket on this machine and returns the x-player-id header it carried.
	var server := TCPServer.new()
	if server.listen(0, "127.0.0.1") != OK:
		return "<no socket>"
	var url: String = "http://127.0.0.1:%d/v1/scans" % server.get_local_port()
	bridge.scan_via_local_gateway(PackedByteArray([0xFF, 0xD8, 0xFF, 0xD9]), 12.0, false, url)
	var conn: StreamPeerTCP = null
	var raw := PackedByteArray()
	var found: String = "<no request>"
	var deadline: int = Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if conn == null and server.is_connection_available():
			conn = server.take_connection()
		if conn == null:
			continue
		conn.poll()
		var n: int = conn.get_available_bytes()
		if n > 0:
			raw.append_array(conn.get_data(n)[1])
		var head: String = raw.get_string_from_ascii()
		var end: int = head.find("\r\n\r\n")
		if end < 0:
			continue
		found = "<no header>"
		for line in head.substr(0, end).split("\r\n"):
			if line.to_lower().begins_with("x-player-id:"):
				found = line.substr(line.find(":") + 1).strip_edges()
		break
	bridge.cancel_scan()
	if conn != null:
		conn.disconnect_from_host()
	server.stop()
	return found


func _test_scan_sends_own_id() -> void:
	print("\n[4/8] Each install sends its own id on a scan...")
	var bridge_a := _new_client("a")
	var bridge_b := _new_client("b")
	bridge_a.auto_poll = false
	bridge_b.auto_poll = false
	var sent_a: String = await _read_scan_player_header(bridge_a)
	var sent_b: String = await _read_scan_player_header(bridge_b)
	_assert(sent_a == String(bridge_a.player_id) and sent_b == String(bridge_b.player_id), "a scan carries the bridge's id in x-player-id (got '%s' and '%s')" % [sent_a, sent_b])
	_assert(sent_a != sent_b, "two installs send two different ids on scans, so the daily cap of new scans is per install (got '%s' and '%s')" % [sent_a, sent_b])
	_assert(sent_a != OLD_SHARED_ID and sent_b != OLD_SHARED_ID, "no scan is sent as the old shared id")


# -----------------------------------------------------------------------------
# 5. An old save
# -----------------------------------------------------------------------------

func _old_creature(n: int) -> Dictionary:
	return {
		"schema_version": "scanmon.blueprint.v1",
		"specimen_id": "spc_old_save_%d" % n,
		"species_id": "species_old_save_%d" % n,
		"display_name": "Oldsave %d" % n,
		"is_first_discovery": n == 0,
		"first_discoverer_player_id": OLD_SHARED_ID,
		"taxonomy": {"dominant_material": "ceramic_mineral", "rig_archetype": "biped"},
	}


func _test_old_save_still_loads() -> void:
	print("\n[5/8] A save made under the old shared id still loads...")
	var save_path: String = "user://test_identity_%d_save.json" % OS.get_process_id()
	var creatures_path: String = "%s_creatures.json" % save_path.get_basename()
	_paths.append(save_path)
	_paths.append(creatures_path)
	var before := ProgressionStoreCls.new(save_path, false)
	for n in range(3):
		before.add_scanned_creature(_old_creature(n), false)
	before.record_first_discovery("species_old_save_0")
	_assert(before.save_scanned_creatures() and before.save_to_disk(), "the old save is written")

	# The game starts again, now as an install with its own id.
	var bridge := _new_client("old_save")
	_assert(String(bridge.player_id) != OLD_SHARED_ID, "the install no longer uses the old shared id")
	var after := ProgressionStoreCls.new(save_path, true)
	var kept: Array[Dictionary] = after.get_scanned_creatures()
	_assert(kept.size() == 3, "every creature of the old save loads (got %d of 3)" % kept.size())
	var same: bool = kept.size() == 3
	for n in range(kept.size()):
		same = same and String(kept[n].get("specimen_id", "")) == "spc_old_save_%d" % n
		same = same and String(kept[n].get("first_discoverer_player_id", "")) == OLD_SHARED_ID
	_assert(same, "the creatures keep their order and the discoverer recorded when they were made")
	_assert(after.is_species_discovered("species_old_save_0"), "species found under the old id stay found")


# -----------------------------------------------------------------------------
# 6. Live: two real room clients on a running local server
# -----------------------------------------------------------------------------

func _peer_ids(client: Node) -> Array[String]:
	var out: Array[String] = []
	for row in client.get_connected_peers_summary():
		out.append(String((row as Dictionary).get("player_id", "")))
	return out


func _test_live_room() -> void:
	if OS.get_environment("SCANMON_IDENTITY_LIVE").strip_edges() != "1":
		print("\n[6/8] Live room: skipped (set SCANMON_IDENTITY_LIVE=1 with a server running, see the top of this file)")
		return
	print("\n[6/8] Live room: two default clients on a running server...")
	var room: String = OS.get_environment("SCANMON_IDENTITY_ROOM").strip_edges()
	if room.is_empty():
		room = "NYC1"
	var bridge_a := _new_client("a")
	var bridge_b := _new_client("b")
	var client_a: Node = RoomClientCls.new()
	var client_b: Node = RoomClientCls.new()
	var main_a := _new_main(bridge_a, client_a, "Ada")
	var main_b := _new_main(bridge_b, client_b, "Ben")
	var coord_a := RoomCoordCls.new(main_a)
	var coord_b := RoomCoordCls.new(main_b)
	var drops: Array[String] = []
	client_a.room_disconnected.connect(func(reason: String): drops.append("Ada: %s" % reason))
	client_b.room_disconnected.connect(func(reason: String): drops.append("Ben: %s" % reason))
	# The address the game offers in its lobby: the scan server's, as a socket address.
	var url: String = String(bridge_a.gateway_url).replace("/v1/scans", "").replace("http://", "ws://").replace("https://", "wss://")
	print("  server %s room %s" % [url, room])

	coord_a.on_join_room_requested(url, room, "Ada")
	var a_in: bool = await _wait_until(func(): return client_a.is_connected_to_room(), 6.0)
	_assert(a_in, "the first client connects to the room")
	coord_b.on_join_room_requested(url, room, "Ben")
	var b_in: bool = await _wait_until(func(): return client_b.is_connected_to_room(), 6.0)
	_assert(b_in, "the second client connects to the room")
	# Long enough for the server to close the older connection if it were going to.
	await _wait_until(func(): return not drops.is_empty() or (_peer_ids(client_a).size() == 1 and _peer_ids(client_b).size() == 1), 4.0)
	await _wait_until(func(): return not drops.is_empty(), 2.0)

	_assert(client_a.is_connected_to_room() and client_b.is_connected_to_room(), "both clients are still connected after the second one joined (drops: %s)" % str(drops))
	_assert(drops.is_empty(), "the server closed neither connection (drops: %s)" % str(drops))
	var id_a: String = String(client_a.get_local_player_id())
	var id_b: String = String(client_b.get_local_player_id())
	_assert(id_a != id_b, "the server knows the two clients by two ids (got '%s' and '%s')" % [id_a, id_b])
	_assert(_peer_ids(client_a) == [id_b] if id_a != id_b else false, "the first client sees the second in the room (sees %s)" % str(_peer_ids(client_a)))
	_assert(_peer_ids(client_b) == [id_a] if id_a != id_b else false, "the second client sees the first in the room (sees %s)" % str(_peer_ids(client_b)))

	client_a.disconnect_from_room()
	client_b.disconnect_from_room()
	coord_a.dispose()
	coord_b.dispose()
	for _i in range(6):
		await process_frame


# -----------------------------------------------------------------------------
# 7. No player id on the creature screen
# -----------------------------------------------------------------------------

func _discovery_chip_texts(scr: Node) -> Array[String]:
	## The chips of the two rows that tell a creature's discovery.
	var out: Array[String] = []
	for row_name in ["_stage_discovery_row", "_origin_pioneer_row"]:
		var row: Variant = scr.get(row_name)
		if not (row is Node):
			continue
		for c in (row as Node).get_children():
			if c is DS.DSStatChip and not c.is_queued_for_deletion():
				out.append(("%s %s" % [(c as DS.DSStatChip).label, (c as DS.DSStatChip).value]).strip_edges())
	return out


func _screen_texts(scr: Node) -> Array[String]:
	## Every piece of text the screen holds, shown or not.
	var out: Array[String] = []
	var stack: Array[Node] = [scr]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n.is_queued_for_deletion():
			continue
		if n is Label:
			out.append((n as Label).text)
		elif n is RichTextLabel:
			out.append((n as RichTextLabel).text)
		elif n is Button:
			out.append((n as Button).text)
		elif n is DS.DSStatChip:
			out.append("%s %s" % [(n as DS.DSStatChip).label, (n as DS.DSStatChip).value])
	return out


func _has_text(texts: Array[String], wanted: String) -> bool:
	## The design system draws chip text in capitals, so letter case does not count.
	for t in texts:
		if t.to_lower() == wanted.to_lower():
			return true
	return false


func _first_text_with(texts: Array[String], needles: Array[String]) -> String:
	for t in texts:
		for needle in needles:
			if not needle.is_empty() and t.to_lower().contains(needle.to_lower()):
				return t
	return ""


func _test_no_player_id_on_creature_screen() -> void:
	print("\n[7/8] The creature screen never shows a player id...")
	var golden: Array = Assembler.load_golden_blueprints()
	_assert(not golden.is_empty(), "a bundled creature loads for the creature screen")
	if golden.is_empty():
		return
	var install_id: String = String(_new_client("chip").player_id)
	# [what the record says about its discoverer, the display name it carries, the chip expected beside "First discovery"]
	var cases: Array = [
		[install_id, "", ""],
		[OLD_SHARED_ID, "", ""],
		["pioneer_seojun", "", ""],
		["ply_pioneer_toaster_nyc", "", ""],
		["player_commuter", "", ""],
		["", "", ""],
		[install_id, "Ada", "Pioneer: Ada"],
		[install_id, install_id, ""],
		[install_id, install_id.left(16).to_upper(), ""],
	]
	var bps: Array = []
	for c in cases:
		var bp: Dictionary = (golden[0] as Dictionary).duplicate(true)
		bp["encounter_mode"] = "FIRST_DISCOVERY_GENESIS"
		bp["is_first_discovery"] = true
		if not String(c[0]).is_empty():
			bp["first_discoverer_player_id"] = String(c[0])
		if not String(c[1]).is_empty():
			bp["first_discoverer_name"] = String(c[1])
		bps.append(bp)

	var store_path: String = "user://test_identity_%d_studio.json" % OS.get_process_id()
	_paths.append(store_path)
	_paths.append("%s_creatures.json" % store_path.get_basename())
	var scr := InspectionScreenCls.new()
	scr.name = "IdentityStudioUnderTest"
	root.add_child(scr)
	scr.set_anchors_preset(Control.PRESET_TOP_LEFT)
	scr.position = Vector2.ZERO
	scr.size = Vector2(1280, 720)
	scr.set_progression_store(ProgressionStoreCls.new(store_path, false))
	scr.set_blueprints(bps, 0)
	for i in range(cases.size()):
		scr.show_specimen(i, false)
		for _f in range(2):
			await process_frame
		var id: String = String(cases[i][0])
		var shown_name: String = String(cases[i][1])
		var want: String = String(cases[i][2])
		var chips: Array[String] = _discovery_chip_texts(scr)
		var what: String = "discoverer '%s'%s" % [id, (" named '%s'" % shown_name) if not shown_name.is_empty() else ""]
		_assert(_has_text(chips, "First discovery"), "%s: the chips still say First discovery (chips %s)" % [what, str(chips)])
		var needles: Array[String] = ["ply_", "player_", "pioneer_", OLD_SHARED_ID, id]
		if id.begins_with("pioneer_"):
			needles.append(id.substr(8))
		var leak: String = _first_text_with(chips, needles)
		_assert(leak.is_empty(), "%s: no player id reaches the discovery chips (found '%s')" % [what, leak])
		var leak_anywhere: String = _first_text_with(_screen_texts(scr), ["ply_", OLD_SHARED_ID, id])
		_assert(leak_anywhere.is_empty(), "%s: no player id is anywhere on the creature screen (found '%s')" % [what, leak_anywhere])
		if want.is_empty():
			_assert(_first_text_with(chips, ["Pioneer:"]).is_empty(), "%s: no discoverer is named when the record carries no display name (chips %s)" % [what, str(chips)])
		else:
			_assert(_has_text(chips, want), "%s: the discoverer's display name is shown (chips %s)" % [what, str(chips)])
	for _f in range(2):
		await process_frame
	root.remove_child(scr)
	scr.free()


# -----------------------------------------------------------------------------
# 8. A species made by the system is nobody's first discovery
# -----------------------------------------------------------------------------

func _discovery_record(base: Dictionary, mode: String, is_first: bool, discoverer_id: String, shown_name: String) -> Dictionary:
	var bp: Dictionary = base.duplicate(true)
	for k in ["encounter_mode", "is_first_discovery", "first_discoverer_player_id", "first_discoverer_name", "discovery", "discovery_metadata"]:
		bp.erase(k)
	if not mode.is_empty():
		bp["encounter_mode"] = mode
	if is_first:
		bp["is_first_discovery"] = true
	if not discoverer_id.is_empty():
		bp["first_discoverer_player_id"] = discoverer_id
	if not shown_name.is_empty():
		bp["first_discoverer_name"] = shown_name
	return bp


func _unique_lower(texts: Array[String]) -> Array[String]:
	var out: Array[String] = []
	for t in texts:
		if not out.has(t.to_lower()):
			out.append(t.to_lower())
	return out


func _index_row_labels(scr: Node, idx: int) -> Array[String]:
	## The texts of one row of the creature list at the side of the screen.
	var out: Array[String] = []
	var list: Variant = scr.get("_index_list")
	if not (list is Node) or idx >= (list as Node).get_child_count():
		return out
	var stack: Array[Node] = [(list as Node).get_child(idx)]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is Label:
			out.append((n as Label).text.to_lower())
	return out


func _test_system_species_is_nobodys_discovery() -> void:
	print("\n[8/8] A species made by the system is nobody's first discovery...")
	var kit: RefCounted = UIKitCls.new()
	if kit.has_method("is_system_discoverer"):
		for system_id in ["system_canonical", "seed_backpack", " SEED_Pizza ", "System_Canonical", ""]:
			_assert(bool(kit.call("is_system_discoverer", system_id)), "'%s' is the system, not a player" % system_id)
		for player_id in ["ply_0123456789abcdef", OLD_SHARED_ID, "ply_web_1a2b3c4d", "seedling", "p2"]:
			_assert(not bool(kit.call("is_system_discoverer", player_id)), "'%s' is a player, not the system" % player_id)
	else:
		_assert(false, "one shared helper says whether a discoverer is the system (ScanmonUIKit.is_system_discoverer)")

	var golden: Array = Assembler.load_golden_blueprints()
	if golden.is_empty():
		_assert(false, "a bundled creature loads for the creature screen")
		return
	var base: Dictionary = golden[0]
	var me: String = String(_new_client("seeded").player_id)
	var other: String = "ply_0123456789abcdef"
	# [what it is, encounter mode, first discovery flag, discoverer id, display name carried,
	#  the discovery chips expected, the mark expected on its row of the creature list, the kind]
	var cases: Array = [
		["a seeded kind a guest scans", "CORE_SPECIES_MATCH", false, "seed_backpack", "", [], "", "canonical"],
		["a seeded kind in another material", "MATERIAL_FORM_VARIANT", false, "seed_backpack", "", ["material form variant"], "variant", "variant"],
		["a seeded kind whose record carries a name", "CORE_SPECIES_MATCH", false, "seed_backpack", "Seeder", [], "", "canonical"],
		["a seeded kind with a first discovery flag left on it", "CORE_SPECIES_MATCH", true, "seed_backpack", "", [], "", "canonical"],
		["the bundled canon", "CORE_SPECIES_MATCH", false, "system_canonical", "", [], "", "canonical"],
		["a species with no discoverer recorded", "CORE_SPECIES_MATCH", false, "", "", [], "", "canonical"],
		["this player's own first discovery", "FIRST_DISCOVERY_GENESIS", true, me, "", ["first discovery"], "pioneer", "pioneer"],
		["this player's own first discovery with the name saved", "FIRST_DISCOVERY_GENESIS", true, me, "Glendon", ["first discovery", "pioneer: glendon"], "pioneer", "pioneer"],
		["an old first discovery that recorded no id", "", true, "", "", ["first discovery"], "pioneer", "pioneer"],
		["a species another player found, no name known", "CORE_SPECIES_MATCH", false, other, "", ["first discovery"], "pioneer", "pioneer"],
		["a species another player found, name known", "CORE_SPECIES_MATCH", false, other, "Ada", ["first discovery", "pioneer: ada"], "pioneer", "pioneer"],
		["a species another player found, named with a system id", "CORE_SPECIES_MATCH", false, other, "seed_backpack", ["first discovery"], "pioneer", "pioneer"],
	]
	var bps: Array = []
	for c in cases:
		bps.append(_discovery_record(base, String(c[1]), bool(c[2]), String(c[3]), String(c[4])))

	for i in range(cases.size()):
		var info: Dictionary = UIKitCls.detect_discovery_badge(bps[i])
		var id: String = String(cases[i][3])
		_assert(String(info.get("kind", "")) == String(cases[i][7]), "%s: is read as '%s' (got '%s')" % [String(cases[i][0]), String(cases[i][7]), String(info.get("kind", ""))])
		var said: String = str(info.values()).to_lower()
		var raw_seen: bool = (not id.is_empty() and said.contains(id.to_lower())) or said.contains("seed_") or said.contains("ply_")
		_assert(not raw_seen, "%s: what the game says about its discovery holds no id (got %s)" % [String(cases[i][0]), str(info)])

	var store_path: String = "user://test_identity_%d_seeded.json" % OS.get_process_id()
	_paths.append(store_path)
	_paths.append("%s_creatures.json" % store_path.get_basename())
	var scr := InspectionScreenCls.new()
	scr.name = "IdentitySeededStudioUnderTest"
	root.add_child(scr)
	scr.set_anchors_preset(Control.PRESET_TOP_LEFT)
	scr.position = Vector2.ZERO
	scr.size = Vector2(1280, 720)
	scr.set_progression_store(ProgressionStoreCls.new(store_path, false))
	scr.set_blueprints(bps, 0)
	for i in range(cases.size()):
		scr.show_specimen(i, false)
		for _f in range(2):
			await process_frame
		var what: String = String(cases[i][0])
		var want_chips: Array[String] = []
		for w in (cases[i][5] as Array):
			want_chips.append(String(w))
		var chips: Array[String] = _unique_lower(_discovery_chip_texts(scr))
		_assert(chips == want_chips, "%s: the discovery chips are %s (got %s)" % [what, str(want_chips), str(chips)])
		var row: Array[String] = _index_row_labels(scr, i)
		var mark: String = "pioneer" if row.has("pioneer") else ("variant" if row.has("variant") else "")
		_assert(mark == String(cases[i][6]), "%s: its row in the creature list is marked '%s' (got '%s')" % [what, String(cases[i][6]), mark])
		var leak: String = _first_text_with(_screen_texts(scr), ["seed_", "ply_", "system_canonical", OLD_SHARED_ID, String(cases[i][3])])
		_assert(leak.is_empty(), "%s: no id is anywhere on the creature screen (found '%s')" % [what, leak])
	for _f in range(2):
		await process_frame
	root.remove_child(scr)
	scr.free()
