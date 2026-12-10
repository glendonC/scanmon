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
	"res://ui/species_tree_overlay.gd",
	"res://ui/trainer_creator_screen.gd",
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


func _check_common(screen: Control, res: Vector2, tag: String, stage_name: String = "") -> void:
	## stage_name: a full-bleed shader stage that is the screen's own content (trainer studio), not a box.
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
		if c is ColorRect and gr.size.x >= res.x * 0.9 and gr.size.y >= res.y * 0.9 and not (c.name == stage_name and c.material is ShaderMaterial):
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
	var code_disp := lobby.find_child("PartyCodeLabel", true, false)
	_assert(code_disp is DS.DSCodeDisplay and (code_disp as Control).is_visible_in_tree() and (code_disp as DS.DSCodeDisplay).code == "NYC1", "%s: party code NYC1 on the front surface in the DS code display" % tag)
	if code_disp is DS.DSCodeDisplay:
		_assert((code_disp as Control).size.y >= DS.CODE_CELL.y - 0.5, "%s: party code is large (%d px cells)" % [tag, int((code_disp as Control).size.y)])
	var qr := lobby.find_child("FireteamQRCode", true, false) as Control
	_assert(qr != null and qr is DS.QRCodeView and qr.is_visible_in_tree(), "%s: QR invite is the ScanmonDS.QRCodeView on the front surface" % tag)
	if qr != null:
		_assert(qr.size.x >= 116.0 and qr.size.y >= 116.0, "%s: QR view at least 116 px (%s)" % [tag, str(qr.size)])
	# A scannable code is whole or out of view, never cut by the scroll area.
	_assert(not lobby.is_qr_cropped(), "%s: the QR code is not cropped by the left scroll" % tag)
	var cards: int = 0
	var portraits: int = 0
	for n in _all_nodes(lobby):
		if n is Control and (n as Control).is_visible_in_tree():
			if String(n.name).begins_with("FireteamMemberCard_"):
				cards += 1
			if String(n.name).begins_with("MemberPortrait") and n is DS.DSRosterRow:
				portraits += 1
				# The sub line fits beside the status, so it is never cut mid word.
				var rr := n as DS.DSRosterRow
				var status_w: float = DS.text_size(rr.status.to_upper(), DS.Type.CAPTION).x + 12.0 + (24.0 if rr.done else 0.0)
				var room: float = rr.size.x - 60.0 - 12.0 - status_w
				var sub_w: float = DS.text_size(rr.sub.to_upper(), DS.Type.CAPTION).x
				_assert(sub_w <= room + 0.5, "%s: roster sub line '%s' fits (%d of %d px)" % [tag, rr.sub, int(sub_w), int(room)])
	_assert(cards == 3, "%s: live roster shows 3 member cards (%d)" % [tag, cards])
	_assert(portraits == 3, "%s: every member card leads with a DS roster row and portrait tile (%d)" % [tag, portraits])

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
	var tag := "atlas @%dx%d" % [int(res.x), int(res.y)]
	var tmp_save := "user://test_screens_social_atlas.json"
	var store: ProgressionStoreCls = ProgressionStoreCls.new(tmp_save)
	store.reset_to_defaults(false)
	store.add_resonance_xp(20000, "social_atlas_test", false)
	var before := _orphans()
	var holder := _make_holder(res)
	var atlas: AtlasCls = AtlasCls.new()
	holder.add_child(atlas)
	atlas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bps: Array = _bps.duplicate()
	bps.append_array(Assembler.load_wave11_discovered_species())
	atlas.open_atlas(bps, store)
	await _frames(6)

	for sig in ["close_requested", "specimen_evolved", "equip_to_slot_requested", "inspect_in_studio_requested"]:
		_assert(atlas.has_signal(sig), "%s: signal %s preserved" % [tag, sig])
	_check_common(atlas, res, tag + " tree")
	var scrim := atlas.find_child("AtlasScrim", true, false) as ColorRect
	_assert(scrim != null and scrim.color.is_equal_approx(DS.SCRIM), "%s: the world shows through DS.SCRIM" % tag)

	# One tile family, all on screen, none overlapping, clear of the header and footer
	var canvas = atlas._canvas_view
	var rects: Array[Rect2] = canvas.get_tile_screen_rects()
	_assert(rects.size() == atlas.get_filtered_entries().size() and rects.size() >= 14, "%s: one tile per shown species (%d)" % [tag, rects.size()])
	var same_size := true
	var inside := true
	var overlap := 0
	var union_r := Rect2()
	var top_bar := (atlas.find_child("AtlasTopBar", true, false) as Control).get_global_rect()
	var footer := (atlas.find_child("AtlasCanvasFooter", true, false) as Control).get_global_rect()
	var hits_chrome := 0
	for i in range(rects.size()):
		var r: Rect2 = rects[i]
		if not r.size.is_equal_approx(rects[0].size):
			same_size = false
		if not Rect2(Vector2.ZERO, res).encloses(r):
			inside = false
		if r.intersects(top_bar) or r.intersects(footer):
			hits_chrome += 1
		union_r = r if i == 0 else union_r.merge(r)
		for j in range(i + 1, rects.size()):
			if r.grow(-0.5).intersects(rects[j].grow(-0.5)):
				overlap += 1
	_assert(same_size, "%s: every species tile is the same size" % tag)
	_assert(rects.size() > 0 and rects[0].size.y >= 52.0, "%s: tiles read at fit zoom (%s)" % [tag, str(rects[0].size) if rects.size() > 0 else "none"])
	_assert(inside, "%s: every tile is on screen at fit zoom" % tag)
	_assert(overlap == 0, "%s: no two tiles overlap (%d)" % [tag, overlap])
	_assert(hits_chrome == 0, "%s: no tile sits under the header or footer (%d)" % [tag, hits_chrome])
	_assert(union_r.size.x >= res.x * 0.6 or union_r.size.y >= res.y * 0.6, "%s: the tree uses the screen (%s)" % [tag, str(union_r.size)])
	# Hover shows the code-anchored DS tooltip under the tile, and leaving clears it
	if rects.size() > 0:
		var mm := InputEventMouseMotion.new()
		mm.position = rects[0].get_center()
		canvas._gui_input(mm)
		var tip := canvas.get_node_or_null(DS.TOOLTIP_NODE) as Control
		_assert(tip is DS.DSTooltip and tip.visible, "%s: hovering a tile shows the DS tooltip" % tag)
		if tip != null:
			_assert(tip.global_position.y >= rects[0].end.y or tip.global_position.y + tip.size.y <= rects[0].position.y, "%s: the tooltip sits clear of its tile" % tag)
		var away := InputEventMouseMotion.new()
		away.position = Vector2(4.0, res.y - 4.0)
		canvas._gui_input(away)
		_assert(tip == null or not tip.visible, "%s: leaving the tile hides the tooltip" % tag)
	var legacy_panels := 0
	for n in _all_nodes(atlas):
		var scr: Script = n.get_script()
		if scr != null and String(scr.resource_path).contains("evolution_stage_panel"):
			legacy_panels += 1
	_assert(legacy_panels == 0, "%s: drawer uses DS components, not the legacy stage panel" % tag)

	# Filters and sort are DS tab bars; active filters show as chips
	var tabs_ok := atlas.find_child("AtlasViewTabs", true, false) is DS.DSTabBar
	for facet in ["element", "rarity", "locomotion", "stage", "ownership", "sort"]:
		tabs_ok = tabs_ok and (atlas.find_child("FilterTabs_" + facet, true, false) is DS.DSTabBar)
	_assert(tabs_ok, "%s: view, filter and sort controls are DS tab bars" % tag)
	_assert(atlas.find_child("AtlasFiltersButton", true, false) is DS.DSButton, "%s: filters open from a DS button" % tag)
	atlas._toggle_filters_popover(true)
	await _frames(2)
	_check_common(atlas, res, tag + " filters")
	atlas.set_filter("rarity", "Epic")
	await _frames(1)
	var chips := atlas.find_child("AtlasFilterChips", true, false) as Control
	var chip_n := 0
	if chips != null:
		for c in chips.get_children():
			if c is DS.DSStatChip and not c.is_queued_for_deletion():
				chip_n += 1
	_assert(chip_n == 1, "%s: one active filter shows one chip (%d)" % [tag, chip_n])
	_assert((atlas.find_child("FilterTabs_rarity", true, false) as DS.DSTabBar).get_active_tab() == "Epic", "%s: the rarity tab follows the filter" % tag)
	atlas.set_filter("rarity", "All")
	atlas._toggle_filters_popover(false)

	# Drawer: EVOLVE and slot buttons are DS buttons and still work
	var owned_e: Dictionary = {}
	for e in atlas._all_entries:
		if bool(e.get("owned", false)) and int(e.get("evolution_stage", 1)) < 3:
			owned_e = e
			break
	var stage_before: int = int(owned_e.get("evolution_stage", 1))
	atlas._on_canvas_node_clicked(owned_e)
	await _frames(3)
	_assert(atlas.is_inspector_open(), "%s: clicking a tile opens the drawer" % tag)
	_check_common(atlas, res, tag + " drawer")
	var drawer := (atlas.find_child("FloatingNodeInspector", true, false) as Control).get_global_rect()
	_assert(not drawer.intersects(top_bar), "%s: drawer clears the header" % tag)
	var evolve := atlas.find_child("EvolveButton", true, false)
	_assert(evolve is DS.DSButton and (evolve as Control).is_visible_in_tree(), "%s: EVOLVE is a visible DS button" % tag)
	var slots := 0
	for i in range(3):
		var b := atlas.find_child("EquipSlotButton_%d" % (i + 1), true, false)
		if b is DS.DSButton and (b as Control).is_visible_in_tree():
			slots += 1
	_assert(slots == 3, "%s: three equip-to-slot DS buttons (%d)" % [tag, slots])
	var eq := [-1]
	atlas.equip_to_slot_requested.connect(func(_bp: Dictionary, sl: int): eq[0] = sl)
	var b2 := atlas.find_child("EquipSlotButton_2", true, false) as DS.DSButton
	if b2 != null:
		b2.pressed.emit()
	_assert(eq[0] == 1, "%s: slot 2 emits equip_to_slot_requested with index 1" % tag)
	var evolved := [-1]
	atlas.specimen_evolved.connect(func(_sid: String, st: int, _bp: Dictionary): evolved[0] = st)
	if evolve is DS.DSButton:
		_assert(not (evolve as DS.DSButton).disabled, "%s: EVOLVE is enabled with enough XP" % tag)
		(evolve as DS.DSButton).pressed.emit()
	_assert(evolved[0] == stage_before + 1, "%s: EVOLVE advances the stage (%d to %d)" % [tag, stage_before, evolved[0]])

	# Grid view draws the same tile family
	atlas.set_view_mode("grid")
	await _frames(3)
	var grid_cards := 0
	for n in _all_nodes(atlas):
		if n is AtlasCls.SpeciesGridCard and (n as Control).is_visible_in_tree():
			grid_cards += 1
	_assert(grid_cards == atlas.get_filtered_entries().size(), "%s: grid shows one card per species (%d)" % [tag, grid_cards])
	_check_common(atlas, res, tag + " grid")
	atlas.set_view_mode("canvas")
	atlas.close_atlas()
	_assert(not atlas.is_open(), "%s: closes" % tag)

	_free_holder(holder)
	await _frames(1)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])
	if FileAccess.file_exists(tmp_save):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_save))


# =============================================================================
# 3. Trainer creator
# =============================================================================
func _test_creator(res: Vector2) -> void:
	var tag := "creator @%dx%d" % [int(res.x), int(res.y)]
	var before := _orphans()
	var holder := _make_holder(res)
	var cr: CreatorCls = CreatorCls.new()
	holder.add_child(cr)
	cr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cr.open_creator({}, _bps[0] if not _bps.is_empty() else {})
	await _frames(4)

	for sig in ["profile_confirmed", "profile_changed", "back_pressed"]:
		_assert(cr.has_signal(sig), "%s: signal %s preserved" % [tag, sig])
	_check_common(cr, res, tag, "StageTonalBackdrop")
	_assert(not cr.has_raw_primitives(), "%s: 3D studio has 0 raw primitives" % tag)

	# The 3D trainer stays the star: the stage view is the largest area and the panel is docked
	var panel := cr.find_child("CreatorCustomizerPanel", true, false) as Control
	var stage := cr.find_child("TrainerStudioViewportContainer", true, false) as Control
	_assert(panel is PanelContainer and stage != null, "%s: docked panel and studio view exist" % tag)
	if panel != null and stage != null:
		var pr := panel.get_global_rect()
		var sr := stage.get_global_rect()
		_assert(sr.size.x >= res.x * 0.6, "%s: the studio view is the largest area (%d px wide)" % [tag, int(sr.size.x)])
		_assert(absf(pr.end.x - (res.x - float(DS.MARGIN))) < 1.0 and pr.position.y >= float(DS.MARGIN) - 0.5, "%s: panel docks at the margin" % tag)
		_assert(sr.end.x <= pr.position.x + 0.5, "%s: the studio view ends where the panel starts" % tag)
		var plate := (cr.find_child("StageTopCaption", true, false) as Control).get_global_rect()
		_assert(plate.end.y <= res.y * 0.35 and plate.end.x <= sr.end.x * 0.6, "%s: the stage caption sits top left, clear of the pair (%s)" % [tag, str(plate)])
		_assert(not plate.intersects(pr), "%s: stage caption clears the panel" % tag)
	var hdr := cr.find_child("TrainerStudioHeader", true, false)
	_assert(hdr is DS.DSScreenHeader, "%s: panel opens with the DS screen header" % tag)

	# Inputs and pickers are system components
	var cs := cr.find_child("CallsignLineEdit", true, false) as LineEdit
	_assert(cs != null and cs.custom_minimum_size.y >= float(DS.BTN_H) - 0.5, "%s: callsign is the DS input" % tag)
	var groups := {"HairChip_": 5, "OutfitChip_": 5, "ColorwayChip_": 5, "SkinSwatch_": 4, "ScannerChip_": 3}
	var tiles_ok := true
	var swatch_ok := true
	var sel_counts := {}
	for prefix in groups.keys():
		sel_counts[prefix] = 0
	var tiles: Array[Control] = []
	for n in _all_nodes(cr):
		for prefix in groups.keys():
			if String(n.name).begins_with(prefix):
				if not (n is CreatorCls.OptionTile):
					tiles_ok = false
					continue
				var t := n as CreatorCls.OptionTile
				tiles.append(t)
				if t.selected:
					sel_counts[prefix] = int(sel_counts[prefix]) + 1
				var wants_swatch: bool = prefix in ["ColorwayChip_", "SkinSwatch_", "ScannerChip_"]
				if t.has_swatch != wants_swatch:
					swatch_ok = false
	_assert(tiles_ok and tiles.size() == 22, "%s: one option tile family for every picker (%d)" % [tag, tiles.size()])
	_assert(swatch_ok, "%s: colors, skin and camera finish show their color as swatch content" % tag)
	var one_each := true
	for prefix in sel_counts.keys():
		if int(sel_counts[prefix]) != 1:
			one_each = false
	_assert(one_each, "%s: exactly one tile is selected per picker %s" % [tag, str(sel_counts)])
	var overlap := 0
	for i in range(tiles.size()):
		for j in range(i + 1, tiles.size()):
			if tiles[i].get_global_rect().grow(-0.5).intersects(tiles[j].get_global_rect().grow(-0.5)):
				overlap += 1
	_assert(overlap == 0, "%s: no two option tiles overlap (%d)" % [tag, overlap])
	var min_w := 9999.0
	for t in tiles:
		min_w = minf(min_w, t.size.x)
	_assert(min_w >= 64.0, "%s: option tiles are at least 64 px wide (%d)" % [tag, int(min_w)])
	var form_scroll := cr.find_child("CustomizerScroll", true, false) as Control
	var clipped := 0
	if form_scroll != null:
		var fr := form_scroll.get_global_rect().grow(0.5)
		for t in tiles:
			if not fr.encloses(t.get_global_rect()):
				clipped += 1
	_assert(form_scroll != null and clipped == 0, "%s: every picker fits in the panel without scrolling (%d clipped)" % [tag, clipped])
	var truncated := 0
	for t in tiles:
		if CreatorCls.fit_text((t as CreatorCls.OptionTile).caption, t.size.x - 8.0).ends_with("..."):
			truncated += 1
	_assert(truncated == 0, "%s: no tile caption is truncated (%d)" % [tag, truncated])

	# Selection follows the profile and emits profile_changed
	var changed := [0]
	cr.profile_changed.connect(func(_p: Dictionary): changed[0] += 1)
	var cw_tile := cr.find_child("ColorwayChip_shibuya_indigo", true, false) as CreatorCls.OptionTile
	if cw_tile != null:
		cw_tile.picked.emit(cw_tile.key)
	_assert(String(cr.get_current_profile().get("colorway_id", "")) == "shibuya_indigo" and cw_tile != null and cw_tile.selected, "%s: picking a colorway tile selects it and updates the profile" % tag)
	var skin_tile := cr.find_child("SkinSwatch_3", true, false) as CreatorCls.OptionTile
	if skin_tile != null:
		skin_tile.picked.emit(skin_tile.key)
	_assert(int(cr.get_current_profile().get("skin_tone_idx", -1)) == 3 and skin_tile != null and skin_tile.selected, "%s: picking a skin tile sets skin_tone_idx" % tag)
	_assert(changed[0] == 2, "%s: each pick emits profile_changed once (%d)" % [tag, changed[0]])
	cr.set_callsign("SCOUT_M5")
	var cap := cr.find_child("StageCaptionLabel", true, false) as Label
	_assert(cap != null and cap.text.begins_with("SCOUT_M5 · "), "%s: the stage caption follows the callsign" % tag)

	# Pose previews are a DS tab bar
	var poses := cr.find_child("PosePreviewTabs", true, false) as DS.DSTabBar
	_assert(poses != null, "%s: pose previews are a DS tab bar" % tag)
	cr.preview_pose("cheer")
	_assert(poses != null and poses.get_active_tab() == "cheer", "%s: the pose tab follows preview_pose" % tag)
	cr.preview_pose("idle")

	# Footer actions are DS buttons and keep their signals
	var back := cr.find_child("BtnCreatorBack", true, false)
	var done := cr.find_child("BtnCreatorDone", true, false)
	_assert(back is DS.DSButton and done is DS.DSButton, "%s: Back and Save & play are DS buttons" % tag)
	var fired := {"back": false, "done": {}}
	cr.back_pressed.connect(func(): fired["back"] = true)
	cr.profile_confirmed.connect(func(p: Dictionary): fired["done"] = p)
	if back is DS.DSButton:
		(back as DS.DSButton).pressed.emit()
	if done is DS.DSButton:
		(done as DS.DSButton).pressed.emit()
	_assert(bool(fired["back"]), "%s: Back emits back_pressed" % tag)
	_assert(String((fired["done"] as Dictionary).get("callsign", "")) == "SCOUT_M5", "%s: Save & play emits the current profile" % tag)
	if done is Control and panel != null:
		_assert(panel.get_global_rect().encloses((done as Control).get_global_rect()), "%s: Save & play sits inside the panel" % tag)

	_free_holder(holder)
	await _frames(1)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])
