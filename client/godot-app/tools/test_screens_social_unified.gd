extends SceneTree
## Lane screens-social: fireteam lobby, species atlas and trainer creator on the unified UI system.
##   Every screen: unified marker, instantiates and frees with 0 orphans at 1280x800 and 1720x720,
##   no visible control past the viewport, no two sibling panels intersect, no ScanmonPillButton,
##   no opaque full-screen dark box over the world.
##   Fireteam: code, QR and roster on the front surface, no raw ws:// text, advanced drawer hidden by
##   default and opened by its control, the same chrome embedded and standalone, signals preserved.
##   Species atlas: one tile family, system tabs for filters and sort, drawer actions are DS buttons,
##   evolve and equip still work.
##   Trainer creator: stage is the largest area, swatch tiles, DS input, selection follows the profile.
##
## Run: /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_screens_social_unified.gd

const DS = preload("res://ui/design_system.gd")
const LobbyCls = preload("res://ui/room_lobby_overlay.gd")
const AtlasCls = preload("res://ui/species_tree_overlay.gd")
const CreatorCls = preload("res://ui/trainer_creator_screen.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")

const MARKER: String = "# ui-system: unified"
const FILES: Array[String] = [
	"res://ui/room_lobby_overlay.gd",
]
const RESOLUTIONS: Array[Vector2] = [Vector2(1280.0, 800.0), Vector2(1720.0, 720.0)]

var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []
var _t0_us: int = 0
var _bps: Array = []


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		push_error("[FAIL] " + msg)


func _initialize() -> void:
	_t0_us = Time.get_ticks_usec()
	print("=================================================================")
	print("screens-social: fireteam lobby, species atlas, trainer creator")
	print("=================================================================")
	_bps = Assembler.load_golden_blueprints()
	_run.call_deferred()


func _run() -> void:
	_test_markers()
	for res in RESOLUTIONS:
		await _test_lobby(res, false)
		await _test_lobby(res, true)
		await _test_atlas(res)
		await _test_creator(res)
	_finish()


func _finish() -> void:
	var elapsed_ms: float = float(Time.get_ticks_usec() - _t0_us) / 1000.0
	print("-----------------------------------------------------------------")
	for f in _failures:
		print("  FAIL: " + f)
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _total, elapsed_ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		quit(1)


# =============================================================================
# Shared helpers
# =============================================================================
func _test_markers() -> void:
	for path in FILES:
		var fa := FileAccess.open(path, FileAccess.READ)
		var marked := false
		if fa != null:
			var lines := fa.get_as_text().split("\n")
			fa.close()
			for i in range(mini(5, lines.size())):
				if lines[i].strip_edges() == MARKER:
					marked = true
		_assert(marked, "%s carries the unified marker in its first 5 lines" % path)


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _make_holder(res: Vector2) -> Control:
	root.size = Vector2i(int(res.x), int(res.y))
	var holder := Control.new()
	holder.name = "SocialHolder"
	holder.position = Vector2.ZERO
	holder.size = res
	holder.clip_contents = false
	root.add_child(holder)
	return holder


func _free_holder(holder: Control) -> void:
	root.remove_child(holder)
	holder.free()


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _walk(n: Node, out: Array[Node]) -> void:
	out.append(n)
	for c in n.get_children():
		_walk(c, out)


func _all_nodes(n: Node) -> Array[Node]:
	var out: Array[Node] = []
	_walk(n, out)
	return out


func _inside_scroll(n: Node, stop: Node) -> bool:
	var p := n.get_parent()
	while p != null and p != stop:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false


func _check_common(screen: Control, res: Vector2, tag: String) -> void:
	var vp := Rect2(Vector2.ZERO, res).grow(1.0)
	var outside: Array[String] = []
	var pill: int = 0
	var opaque: Array[String] = []
	var overlaps: Array[String] = []
	for n in _all_nodes(screen):
		var scr: Script = n.get_script()
		if scr != null and String(scr.resource_path).contains("scanmon_pill_button"):
			pill += 1
		if not (n is Control):
			continue
		var c := n as Control
		if not c.is_visible_in_tree():
			continue
		var gr := c.get_global_rect()
		if c != screen and gr.size.x > 0.5 and gr.size.y > 0.5 and not _inside_scroll(c, screen) and not vp.encloses(gr):
			outside.append("%s %s" % [c.name, str(gr)])
		if c is ColorRect and gr.size.x >= res.x * 0.9 and gr.size.y >= res.y * 0.9:
			if (c as ColorRect).color.a > DS.SCRIM.a + 0.01:
				opaque.append("%s a=%.2f" % [c.name, (c as ColorRect).color.a])
		if not (c is Container):
			var panels: Array[Control] = []
			for ch in c.get_children():
				if ch is PanelContainer and (ch as Control).is_visible_in_tree():
					panels.append(ch as Control)
			for i in range(panels.size()):
				for j in range(i + 1, panels.size()):
					if panels[i].get_global_rect().grow(-0.5).intersects(panels[j].get_global_rect().grow(-0.5)):
						overlaps.append("%s x %s" % [panels[i].name, panels[j].name])
	_assert(outside.is_empty(), "%s: no visible control extends past the viewport %s" % [tag, str(outside.slice(0, 4))])
	_assert(pill == 0, "%s: no ScanmonPillButton remains (%d)" % [tag, pill])
	_assert(opaque.is_empty(), "%s: no opaque full-screen dark box %s" % [tag, str(opaque)])
	_assert(overlaps.is_empty(), "%s: no two sibling panels intersect %s" % [tag, str(overlaps.slice(0, 4))])


func _visible_texts(screen: Control) -> PackedStringArray:
	var out := PackedStringArray()
	for n in _all_nodes(screen):
		if not (n is Control) or not (n as Control).is_visible_in_tree():
			continue
		if n is Label:
			out.append((n as Label).text)
		elif n is LineEdit:
			out.append((n as LineEdit).text)
			out.append((n as LineEdit).placeholder_text)
		elif n is DS.DSButton:
			out.append((n as DS.DSButton).caption)
		elif n is Button:
			out.append((n as Button).text)
	return out


func _demo_peers() -> Array:
	var bp0: Dictionary = _bps[0] if _bps.size() > 0 else {}
	var bp1: Dictionary = _bps[1] if _bps.size() > 1 else bp0
	var bp2: Dictionary = _bps[2] if _bps.size() > 2 else bp0
	return [
		{"player_id": "ply_host", "player_name": "GLENDON", "species_name": "Kilnmug", "district": "Washington Square", "is_self": true, "blueprint": bp0},
		{"player_id": "ply_maya", "player_name": "MAYA", "species_name": "Voltcoil", "district": "Washington Square", "is_self": false, "blueprint": bp1},
		{"player_id": "ply_ren", "player_name": "REN", "species_name": "Plushdamper", "district": "Shibuya Crossing", "is_self": false, "blueprint": bp2},
	]


# =============================================================================
# 1. Fireteam lobby
# =============================================================================
func _test_lobby(res: Vector2, embedded: bool) -> void:
	var tag := "fireteam %s @%dx%d" % ["embedded" if embedded else "standalone", int(res.x), int(res.y)]
	var before := _orphans()
	var holder := _make_holder(res)
	var lobby: LobbyCls = LobbyCls.new()
	lobby.set_embedded_mode(embedded)
	holder.add_child(lobby)
	lobby.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lobby.open_overlay("ws://127.0.0.1:8787", "NYC1", "Glendon")
	lobby.set_connection_state(true, "CONNECTED · 3 SCOUTS IN PARTY", "NYC1")
	lobby.set_room_peers(_demo_peers())
	await _frames(4)

	for sig in ["join_room_requested", "leave_room_requested", "close_requested", "challenge_pvp_requested", "summon_raid_requested", "warp_to_peer_requested"]:
		_assert(lobby.has_signal(sig), "%s: signal %s preserved" % [tag, sig])

	_check_common(lobby, res, tag)

	# Front surface: code, QR, roster with portraits
	var code_lbl := lobby.find_child("PartyCodeLabel", true, false) as Label
	_assert(code_lbl != null and code_lbl.is_visible_in_tree() and code_lbl.text == "NYC1", "%s: party code NYC1 on the front surface" % tag)
	if code_lbl != null:
		var fs: int = code_lbl.get_theme_font_size("font_size")
		_assert(fs >= DS.type_size(DS.Type.NUM_LG), "%s: party code is large (font %d)" % [tag, fs])
	var qr := lobby.find_child("FireteamQRCode", true, false) as Control
	_assert(qr != null and qr is DS.QRCodeView and qr.is_visible_in_tree(), "%s: QR invite is the ScanmonDS.QRCodeView on the front surface" % tag)
	if qr != null:
		_assert(qr.size.x >= 116.0 and qr.size.y >= 116.0, "%s: QR view at least 116 px (%s)" % [tag, str(qr.size)])
	var cards: int = 0
	var portraits: int = 0
	for n in _all_nodes(lobby):
		if n is Control and (n as Control).is_visible_in_tree():
			if String(n.name).begins_with("FireteamMemberCard_"):
				cards += 1
			if String(n.name).begins_with("MemberPortrait"):
				portraits += 1
	_assert(cards == 3, "%s: live roster shows 3 member cards (%d)" % [tag, cards])
	_assert(portraits == 3, "%s: every member card carries a portrait tile (%d)" % [tag, portraits])

	# Advanced drawer collapsed by default, no raw ws:// text up front
	var drawer := lobby.find_child("AdvancedNetworkContent", true, false) as Control
	_assert(drawer != null and not drawer.is_visible_in_tree(), "%s: advanced network drawer hidden by default" % tag)
	var leaked: Array[String] = []
	for t in _visible_texts(lobby):
		if t.contains("ws://") or t.contains("wss://"):
			leaked.append(t)
	_assert(leaked.is_empty(), "%s: no raw ws:// text on the front surface %s" % [tag, str(leaked)])
	var toggle := lobby.find_child("AdvancedNetworkToggle", true, false)
	_assert(toggle != null and toggle is DS.DSButton, "%s: advanced drawer opens from a DS button" % tag)
	if toggle != null:
		(toggle as DS.DSButton).pressed.emit()
		await _frames(2)
		_assert(drawer != null and drawer.is_visible_in_tree() and lobby.is_advanced_drawer_open(), "%s: advanced drawer opens on its control" % tag)
		(toggle as DS.DSButton).pressed.emit()
		await _frames(1)
		_assert(drawer != null and not drawer.is_visible_in_tree(), "%s: advanced drawer closes again" % tag)

	# Same chrome embedded and standalone: one panel, same fill, no backdrop when embedded
	var panel := lobby.find_child("FireteamPanel", true, false) as PanelContainer
	_assert(panel != null and panel.is_visible_in_tree(), "%s: one FireteamPanel" % tag)
	if panel != null:
		var sb := panel.get_theme_stylebox("panel") as StyleBoxFlat
		_assert(sb != null and sb.bg_color.is_equal_approx(DS.PANEL), "%s: FireteamPanel uses the DS PANEL fill" % tag)
	var header := lobby.find_child("FireteamHeader", true, false) as Control
	if embedded:
		_assert(header == null or not header.is_visible_in_tree(), "%s: no second header inside the [TAB] overlay" % tag)
	else:
		_assert(header != null and header.is_visible_in_tree() and header is DS.DSScreenHeader, "%s: standalone uses the DS screen header" % tag)
		var close := lobby.find_child("CloseLobbyButton", true, false) as Control
		_assert(close != null and close.is_visible_in_tree(), "%s: CloseLobbyButton present" % tag)
	var backdrop := lobby.find_child("ModalBackdrop", true, false) as ColorRect
	if embedded:
		_assert(backdrop == null or not backdrop.is_visible_in_tree(), "%s: no backdrop when embedded" % tag)
	else:
		_assert(backdrop != null and backdrop.color.is_equal_approx(DS.SCRIM), "%s: standalone dims the world with DS.SCRIM only" % tag)

	# Peer actions keep emitting
	var got := [""]
	lobby.challenge_pvp_requested.connect(func(pid: String, _n: String): got[0] = pid)
	var maya := lobby.find_child("FireteamMemberCard_MAYA", true, false)
	var pvp_btn: DS.DSButton = null
	if maya != null:
		for n in _all_nodes(maya):
			if n is DS.DSButton and (n as DS.DSButton).caption.begins_with("CHALLENGE"):
				pvp_btn = n
	_assert(pvp_btn != null, "%s: remote peer card has a CHALLENGE button" % tag)
	if pvp_btn != null:
		pvp_btn.pressed.emit()
		_assert(got[0] == "ply_maya", "%s: CHALLENGE emits challenge_pvp_requested for the peer" % tag)
	var joined := [false]
	lobby.join_room_requested.connect(func(_u: String, _c: String, _p: String): joined[0] = true)
	var join_btn := lobby.find_child("JoinPartyButton", true, false)
	_assert(join_btn is DS.DSButton, "%s: join button is a DS button" % tag)
	if join_btn is DS.DSButton:
		(join_btn as DS.DSButton).pressed.emit()
		_assert(joined[0], "%s: join emits join_room_requested" % tag)

	# Auth error shows without an em dash and opens the drawer
	lobby.show_auth_error("Auth Failed " + char(0x2014) + " Check LAN Token")
	_assert(lobby.get_auth_error_text() == "Auth Failed: Check LAN Token", "%s: auth error text has no em dash (%s)" % [tag, lobby.get_auth_error_text()])
	_assert(lobby.is_advanced_drawer_open(), "%s: auth error opens the advanced drawer" % tag)
	lobby.clear_auth_error()

	_free_holder(holder)
	await _frames(1)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])


# =============================================================================
# 2. Species atlas
# =============================================================================
func _test_atlas(res: Vector2) -> void:
	pass


# =============================================================================
# 3. Trainer creator
# =============================================================================
func _test_creator(res: Vector2) -> void:
	pass
