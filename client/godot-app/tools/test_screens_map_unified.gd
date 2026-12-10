extends SceneTree
## Lane screens-map: World Atlas, Local Tactical Map and Title on the unified UI system.
##
## Checks, at 1280x800 and 1720x720:
##   - both files carry the unified marker and use no pill buttons or legacy action pills
##   - every visible control stays inside the viewport, no two sibling chrome panels intersect
##   - no text under 12 px, no opaque full-screen dark box over the 3D world
##   - atlas and tactical map share the same chrome components (header, info card, key hints, markers)
##   - projected labels and markers never intersect each other or the chrome
##   - the city focus state shows exactly one card, with the focused city clear of the chrome
##   - every map command carries its keycap; ESC and ENTER act on the map
##   - title: one primary action, the rest in the same DSButton family, signals intact
##   - both screens free with zero orphan nodes

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const TitleScreenCls = preload("res://ui/title_screen.gd")
const MapIntroCls = preload("res://ui/nyc_map_intro.gd")
const DS = preload("res://ui/design_system.gd")

const MARKER: String = "# ui-system: unified"
const RESOLUTIONS: Array[Vector2i] = [Vector2i(1280, 800), Vector2i(1720, 720)]

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _done: bool = false
var _t0: int = 0


func _initialize() -> void:
	_t0 = Time.get_ticks_msec()
	_run.call_deferred()


func _process(_delta: float) -> bool:
	return _done


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		_failures.append(msg)
		push_error("[FAIL] %s" % msg)


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _set_res(res: Vector2i) -> void:
	DisplayServer.window_set_size(res)
	root.size = res
	root.content_scale_size = res


func _run() -> void:
	print("=================================================================")
	print("screens-map: World Atlas, Local Tactical Map and Title (unified)")
	print("=================================================================")
	_test_markers_and_sources()
	await _test_title()
	await _test_map()
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _passed + _failed, float(Time.get_ticks_msec() - _t0)])
	if _failed == 0:
		print("STATUS: PASS (0 failures)")
	else:
		print("STATUS: FAIL (%d failures)" % _failed)
		for f in _failures:
			print("  - " + f)
	_done = true
	quit(0 if _failed == 0 else 1)


# ----------------------------------------------------------------------------------------------
# Shared helpers
# ----------------------------------------------------------------------------------------------

func _read(path: String) -> String:
	var fa := FileAccess.open(path, FileAccess.READ)
	if fa == null:
		return ""
	var txt := fa.get_as_text()
	fa.close()
	return txt


func _has_marker(path: String) -> bool:
	var lines := _read(path).split("\n")
	for i in range(mini(5, lines.size())):
		if lines[i].strip_edges() == MARKER:
			return true
	return false


func _visible_controls(node: Node, out: Array[Control]) -> void:
	for c in node.get_children():
		if c is Control:
			var ctrl := c as Control
			if not ctrl.visible:
				continue
			out.append(ctrl)
			_visible_controls(ctrl, out)
		elif c is CanvasItem and not (c as CanvasItem).visible:
			continue
		else:
			_visible_controls(c, out)


func _font_px(ctrl: Control) -> int:
	if ctrl is RichTextLabel:
		return ctrl.get_theme_font_size("normal_font_size")
	return ctrl.get_theme_font_size("font_size")


func _check_common(screen: Control, vp: Vector2, tag: String) -> void:
	var ctrls: Array[Control] = []
	_visible_controls(screen, ctrls)
	var view := Rect2(Vector2.ZERO, vp).grow(0.5)
	var outside: Array[String] = []
	var small: Array[String] = []
	var dark_boxes: Array[String] = []
	var pills: int = 0
	for c in ctrls:
		var gr := c.get_global_rect()
		if gr.size.x >= 1.0 and gr.size.y >= 1.0 and not view.encloses(gr):
			outside.append("%s %s" % [c.name, str(gr)])
		if (c is Label or c is RichTextLabel) and not String(c.get("text")).strip_edges().is_empty():
			var px := _font_px(c)
			if px < 12:
				small.append("%s %dpx" % [c.name, px])
		var sc: Script = c.get_script()
		if sc != null and (String(sc.resource_path).ends_with("scanmon_pill_button.gd") or c.get_class() == "ScanmonPillButton"):
			pills += 1
		if c is ColorRect:
			var cr := c as ColorRect
			if cr.color.a > 0.6 and gr.size.x * gr.size.y > vp.x * vp.y * 0.5:
				dark_boxes.append(String(c.name))
	_assert(outside.is_empty(), "%s: every visible control stays inside the viewport %s" % [tag, str(outside.slice(0, 4))])
	_assert(small.is_empty(), "%s: no text under 12 px %s" % [tag, str(small.slice(0, 4))])
	_assert(pills == 0, "%s: no ScanmonPillButton remains (%d)" % [tag, pills])
	_assert(dark_boxes.is_empty(), "%s: no opaque full-screen box over the 3D world %s" % [tag, str(dark_boxes)])


func _pairwise_clear(rects: Array[Rect2], tag: String, what: String) -> void:
	var hits: Array[String] = []
	for i in range(rects.size()):
		for j in range(i + 1, rects.size()):
			var inter := rects[i].intersection(rects[j])
			if inter.size.x > 0.5 and inter.size.y > 0.5:
				hits.append("%s x %s" % [str(rects[i]), str(rects[j])])
	_assert(hits.is_empty(), "%s: no two %s intersect (%d hits) %s" % [tag, what, hits.size(), str(hits.slice(0, 2))])


# ----------------------------------------------------------------------------------------------
# 1. Sources
# ----------------------------------------------------------------------------------------------

func _test_markers_and_sources() -> void:
	print("\n[1/3] Marker and sources")
	for path in ["res://ui/nyc_map_intro.gd", "res://ui/title_screen.gd"]:
		_assert(_has_marker(path), "%s carries the unified marker" % path)
		var src := _read(path)
		_assert(not src.contains("scanmon_pill_button") and not src.contains("ScanmonPillButton"), "%s holds no pill button" % path)
		_assert(not src.contains("ui_theme_kit.gd"), "%s no longer styles through ScanmonUIKit" % path)
	var title_src := _read("res://ui/title_screen.gd")
	_assert(not title_src.contains("class TitleActionPill") and not title_src.contains("class CustomizeScoutBadge"),
		"title_screen.gd deletes its local action pill and badge widgets")
	var map_src := _read("res://ui/nyc_map_intro.gd")
	_assert(map_src.contains("RepulsionSolver.solve_non_overlapping_rects"), "map calls the LabelRepulsionSolver")


# ----------------------------------------------------------------------------------------------
# 2. Title
# ----------------------------------------------------------------------------------------------

func _test_title() -> void:
	print("\n[2/3] Title screen")
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for res in RESOLUTIONS:
		_set_res(res)
		var vp := Vector2(res)
		var tag := "title@%dx%d" % [res.x, res.y]
		var title := TitleScreenCls.new()
		root.add_child(title)
		title.position = Vector2.ZERO
		title.size = vp
		title._layout_editorial_column()
		await _frames(3)
		title._layout_editorial_column()
		await _frames(2)
		_check_common(title, vp, tag)

		var btns: Dictionary = title.get_action_buttons()
		_assert(btns.size() == 4, "%s: four action buttons" % tag)
		var all_btns: Array = btns.values()
		all_btns.append(title.get_customize_scout_button())
		var family_ok := true
		var primaries: int = 0
		for b in all_btns:
			if not (b is DS.DSButton):
				family_ok = false
				continue
			var k: int = int((b as DS.DSButton).kind)
			if k == DS.DSButton.Kind.PRIMARY or k == DS.DSButton.Kind.ACCENT:
				primaries += 1
		_assert(family_ok, "%s: every title action is a DSButton (one family)" % tag)
		_assert(primaries == 1, "%s: exactly one primary action (got %d)" % [tag, primaries])
		var enter_btn = btns.get("enter_world")
		_assert(enter_btn is DS.DSButton and (enter_btn as DS.DSButton).kind == DS.DSButton.Kind.PRIMARY, "%s: ENTER WORLD is the primary" % tag)

		var plates: Array[Rect2] = []
		for p in title.get_chrome_plates():
			plates.append((p as Control).get_global_rect())
		_assert(plates.size() >= 2, "%s: title chrome sits on plates (%d)" % [tag, plates.size()])
		_pairwise_clear(plates, tag, "title plates")
		var tag_lbl: Control = title._tagline_lbl
		var on_plate := false
		for p in title.get_chrome_plates():
			if (p as Control).is_ancestor_of(tag_lbl):
				on_plate = true
		_assert(on_plate, "%s: the tagline sits on a plate" % tag)

		for sig in ["play_world_requested", "scan_object_requested", "join_room_requested", "open_studio_requested", "customize_scout_requested"]:
			_assert(title.has_signal(sig), "%s: keeps signal %s" % [tag, sig])
		var fired: Array[int] = [0]
		title.customize_scout_requested.connect(func(): fired[0] += 1)
		var cust: DS.DSButton = title.get_customize_scout_button()
		var down := InputEventMouseButton.new()
		down.button_index = MOUSE_BUTTON_LEFT
		down.pressed = true
		down.position = cust.size * 0.5
		cust._gui_input(down)
		var up := down.duplicate() as InputEventMouseButton
		up.pressed = false
		cust._gui_input(up)
		_assert(fired[0] == 1, "%s: customize trainer emits customize_scout_requested" % tag)

		root.remove_child(title)
		title.free()
	await _frames(2)
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(orphans_after == orphans_before, "title frees with 0 orphan nodes (delta %d)" % (orphans_after - orphans_before))


# ----------------------------------------------------------------------------------------------
# 3. Atlas and tactical map
# ----------------------------------------------------------------------------------------------

func _map_chrome(map: Control) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for r in map.get_chrome_rects():
		out.append(r)
	return out


func _test_map() -> void:
	print("\n[3/3] World Atlas and Local Tactical Map")
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_set_res(RESOLUTIONS[0])
	var mc: MainCtrlCls = MainCtrlCls.new()
	root.add_child(mc)
	await _frames(4)
	var map: MapIntroCls = mc.map_intro_screen
	_assert(map != null, "main controller mounts the map screen")
	if map == null:
		root.remove_child(mc)
		mc.free()
		return
	for hook in ["set_atlas_preview_state", "focus_atlas_city", "set_preview_state", "select_continent_tab", "set_map_mode"]:
		_assert(map.has_method(hook), "map keeps hook %s" % hook)

	for res in RESOLUTIONS:
		_set_res(res)
		var vp := Vector2(res)
		await _frames(2)

		# 3A. World Atlas, NYC focused
		var tag := "atlas_world@%dx%d" % [res.x, res.y]
		mc.set_ui_screen("MAP", false)
		map.set_atlas_preview_state(-36.0, "nyc_manhattan_lower", 2.2, false)
		map.select_continent_tab("North America", true)
		map.focus_atlas_city("nyc_manhattan_lower", false)
		await _frames(4)
		map._update_callout_projections()
		await _frames(2)
		_check_atlas(map, vp, tag)

		# 3B. City focus, Tokyo (the satellite city)
		tag = "atlas_city_focus@%dx%d" % [res.x, res.y]
		map.select_continent_tab("Asia", true)
		map.focus_atlas_city("tokyo_shibuya", false)
		map._atlas_yaw_rad = map._atlas_target_yaw_rad
		map._position_atlas_camera(true)
		await _frames(4)
		map._update_callout_projections()
		await _frames(2)
		_check_atlas(map, vp, tag)
		var cam: Camera3D = map.get_map_camera()
		var disc = map.get_floating_world_disc()
		if cam != null and disc != null:
			var tok: Vector2 = cam.unproject_position(disc.get_city_label_anchor("tokyo_shibuya", 25.5))
			var drawer: Rect2 = map._continent_selector_panel.get_global_rect()
			var card: Rect2 = map._atlas_hero_card.get_global_rect()
			_assert(tok.x > vp.x * 0.18 and tok.x < card.position.x - 24.0, "%s: focused Tokyo sits in the open stage left of the card (x %.0f)" % [tag, tok.x])
			_assert(tok.y > vp.y * 0.18 and tok.y < drawer.position.y - 48.0, "%s: focused Tokyo sits clear above the drawer (y %.0f, drawer %.0f)" % [tag, tok.y, drawer.position.y])

		# 3C. Keycaps on every command
		_assert(map._atlas_hero_dive_btn.hotkey_text == "ENTER", "%s: dive button shows its ENTER keycap" % tag)
		_assert(map._btn_close_map is DS.DSButton and (map._btn_close_map as DS.DSButton).hotkey_text == "ESC", "%s: close shows its ESC keycap" % tag)
		_assert(map._atlas_hints.get_key_count() >= 3, "%s: atlas footer shows at least 3 keycap hints" % tag)

		# 3D. Local tactical map, fountain selected
		tag = "tactical_map@%dx%d" % [res.x, res.y]
		map.set_map_mode("local")
		map.set_preview_state(480.0, -38.0, 1.4)
		map.select_pin("wsp_fountain")
		await _frames(4)
		map._update_callout_projections()
		await _frames(2)
		_check_common(map, vp, tag)
		_assert(map._detail_card.visible and not map._atlas_hero_card.visible, "%s: single detail card for the selected pin" % tag)
		_assert(map._detail_travel_btn.hotkey_text == "ENTER", "%s: fast travel shows its ENTER keycap" % tag)
		_assert(map._local_hints.visible and map._local_hints.get_key_count() >= 3, "%s: local footer shows at least 3 keycap hints" % tag)
		_assert(map._header_plate.visible and map._utility_plate.visible, "%s: shared header and utility plates are visible" % tag)
		_assert(map._detail_card.get_script() == map._atlas_hero_card.get_script(), "%s: atlas and tactical cards are the same component" % tag)
		_assert(map._local_hints.get_script() == map._atlas_hints.get_script(), "%s: atlas and tactical key hints are the same component" % tag)
		var chrome := _map_chrome(map)
		_pairwise_clear(chrome, tag, "chrome panels")
		var labels: Array[Rect2] = map.get_visible_label_rects()
		_assert(labels.size() >= 4, "%s: projects markers and district labels (%d)" % [tag, labels.size()])
		# Every pin carries a label, and no name shows twice.
		var pin_owners: Dictionary = {}
		var seen_text: Dictionary = {}
		var dup_text: Array[String] = []
		for lp in map._callout_overlay.label_plates:
			pin_owners[String(lp.get("owner_id", ""))] = true
			var lt: String = String(lp.get("text", "")).to_upper()
			if seen_text.has(lt):
				dup_text.append(lt)
			seen_text[lt] = true
		var bare_pins: int = 0
		for pin_src in [map._callout_overlay.callouts, map._callout_overlay.live_beacons]:
			for pin in pin_src:
				if not pin_owners.has(String(pin.get("id", ""))):
					bare_pins += 1
		_assert(bare_pins == 0, "%s: every landmark, trainer and scout pin carries a label (%d bare)" % [tag, bare_pins])
		_assert(dup_text.is_empty(), "%s: no map label text shows twice %s" % [tag, str(dup_text)])
		_pairwise_clear(labels, tag, "map labels or markers")
		_labels_clear_of_chrome(labels, chrome, vp, tag)
		var card_r: Rect2 = map._detail_card.get_global_rect()
		var margin_x: float = DS.compute_safe_margin_x(vp.x, float(DS.MARGIN))
		_assert(absf((vp.y - card_r.end.y) - float(DS.MARGIN)) <= 1.0, "%s: card sits on the bottom margin (%.0f)" % [tag, vp.y - card_r.end.y])
		_assert(absf((vp.x - card_r.end.x) - margin_x) <= 1.0, "%s: card sits on the right margin (%.0f)" % [tag, vp.x - card_r.end.x])

	# 3E. Keys act on the map
	var closes: Array[int] = [0]
	map.close_map_pressed.connect(func(): closes[0] += 1)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	map._unhandled_key_input(esc)
	_assert(closes[0] == 1, "ESC on the map emits close_map_pressed")
	mc.set_ui_screen("MAP", false)
	map.set_atlas_preview_state(-36.0, "london_soho", 2.2, false)
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	map._unhandled_key_input(enter)
	_assert(map.is_atlas_diving(), "ENTER in the atlas starts the dive into the focused city")
	map.deactivate(true)

	mc.set_ui_screen("PLAY", false)
	await _frames(2)
	root.remove_child(mc)
	mc.free()
	await _frames(3)
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(orphans_after == orphans_before, "map screen and main controller free with 0 orphan nodes (delta %d)" % (orphans_after - orphans_before))


func _check_atlas(map: Control, vp: Vector2, tag: String) -> void:
	_check_common(map, vp, tag)
	var cards: int = 0
	for c in [map._atlas_hero_card, map._detail_card]:
		if (c as Control).visible:
			cards += 1
	_assert(cards == 1 and map._atlas_hero_card.visible, "%s: city focus shows a single card" % tag)
	_assert(map._header_plate.visible and map._utility_plate.visible and map._continent_selector_panel.visible,
		"%s: header, utility plate and city drawer are visible" % tag)
	var chrome := _map_chrome(map)
	_assert(chrome.size() >= 4, "%s: chrome rects reported (%d)" % [tag, chrome.size()])
	_pairwise_clear(chrome, tag, "chrome panels")
	var labels: Array[Rect2] = map.get_visible_label_rects()
	_assert(labels.size() >= 8, "%s: projects city markers and labels (%d)" % [tag, labels.size()])
	_pairwise_clear(labels, tag, "atlas labels or markers")
	# Every atlas marker carries a label (no bare tiles), and city cells never cut their meta line.
	var owners: Dictionary = {}
	for lp in map._callout_overlay.label_plates:
		owners[String(lp.get("owner_id", ""))] = true
	var bare: int = 0
	for al in map._callout_overlay.atlas_labels:
		if not owners.has(String(al.get("city_id", ""))):
			bare += 1
	_assert(bare == 0, "%s: every atlas marker carries a label (%d bare)" % [tag, bare])
	var cut: Array[String] = []
	var here_pips: int = 0
	for cid in map._continent_city_buttons.keys():
		var cell: Control = map._continent_city_buttons[cid]
		if cell.find_child("CityHerePip", true, false) != null:
			here_pips += 1
		var sub_lbl := cell.find_child("CitySubLbl", true, false) as Label
		if sub_lbl != null and sub_lbl.is_visible_in_tree():
			if sub_lbl.text.contains("·") or DS.text_size(sub_lbl.text.to_upper(), DS.Type.CAPTION).x > sub_lbl.size.x + 0.5:
				cut.append(sub_lbl.text)
	_assert(cut.is_empty(), "%s: city cell meta lines fit and carry the country alone %s" % [tag, str(cut)])
	_assert(here_pips <= 1, "%s: at most one city cell carries the here pip (%d)" % [tag, here_pips])
	_labels_clear_of_chrome(labels, chrome, vp, tag)
	var card_r: Rect2 = map._atlas_hero_card.get_global_rect()
	var margin_x: float = DS.compute_safe_margin_x(vp.x, float(DS.MARGIN))
	_assert(absf((vp.x - card_r.end.x) - margin_x) <= 1.0, "%s: card keeps the right margin (%.0f)" % [tag, vp.x - card_r.end.x])
	_assert(absf(card_r.size.x - 320.0) <= 0.5, "%s: card width is fixed at 320 (%.0f)" % [tag, card_r.size.x])


func _labels_clear_of_chrome(labels: Array[Rect2], chrome: Array[Rect2], vp: Vector2, tag: String) -> void:
	var hits: int = 0
	var outside: int = 0
	var view := Rect2(Vector2.ZERO, vp)
	for l in labels:
		if not view.encloses(l):
			outside += 1
		for c in chrome:
			var inter := l.intersection(c)
			if inter.size.x > 0.5 and inter.size.y > 0.5:
				hits += 1
	_assert(outside == 0, "%s: every label and marker stays on screen (%d off)" % [tag, outside])
	_assert(hits == 0, "%s: no label or marker sits under the chrome (%d hits)" % [tag, hits])
