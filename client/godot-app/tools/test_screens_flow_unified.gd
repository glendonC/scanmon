extends SceneTree
## Lane screens-flow: unified UI checks for the scan studio, the emergence reveal, photo mode and
## the mobile touch controls.
##
## Each screen is mounted inside a SubViewport of the exact capture size (1280x800, 1720x720 and,
## for touch, 1206x556), laid out, audited and freed with 0 orphan nodes.
##
## Run:
##   /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_screens_flow_unified.gd

const DS = preload("res://ui/design_system.gd")
const ScanCls = preload("res://ui/scan_screen.gd")
const EmergeCls = preload("res://ui/emergence_screen.gd")
const PhotoCls = preload("res://ui/photo_mode_controller.gd")
const TouchCls = preload("res://ui/mobile_touch_controls.gd")

const PILL_PATH: String = "res://ui/scanmon_pill_button.gd"
const COMPANION_PATH: String = "res://ui/optical_companion_widget.gd"
const MARKER: String = "# ui-system: unified"
const FILES: Array[String] = [
	"res://ui/scan_screen.gd",
	"res://ui/emergence_screen.gd",
	"res://ui/photo_mode_controller.gd",
	"res://ui/mobile_touch_controls.gd",
]
const RESOLUTIONS: Array[Vector2] = [Vector2(1280.0, 800.0), Vector2(1720.0, 720.0)]
const TOUCH_RESOLUTIONS: Array[Vector2] = [Vector2(1280.0, 800.0), Vector2(1720.0, 720.0), Vector2(1206.0, 556.0)]
const MIN_TOUCH: float = 44.0

var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []
var _blueprints: Array = []


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		push_error("[FAIL] " + msg)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var t0: int = Time.get_ticks_usec()
	print("=================================================================")
	print("screens-flow: scan studio, emergence, photo mode, touch controls")
	print("=================================================================")
	_load_blueprints()
	_test_sources()
	for res in RESOLUTIONS:
		await _test_scan(res)
	for res in RESOLUTIONS:
		await _test_emergence(res)
	await _test_flow_chrome_shared()
	for res in RESOLUTIONS:
		await _test_photo(res)
	for res in TOUCH_RESOLUTIONS:
		await _test_touch(res)

	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _total, ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for f in _failures:
			print("  - ", f)
		quit(1)


# =============================================================================
# Helpers
# =============================================================================
func _load_blueprints() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/fixtures/golden_blueprints.json"))
	if typeof(parsed) == TYPE_DICTIONARY:
		_blueprints = (parsed as Dictionary).get("blueprints", [])
	elif typeof(parsed) == TYPE_ARRAY:
		_blueprints = parsed
	_assert(not _blueprints.is_empty(), "golden blueprints load")


func _make_viewport(res: Vector2) -> SubViewport:
	var sv := SubViewport.new()
	sv.size = Vector2i(res)
	sv.disable_3d = false
	sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(sv)
	return sv


func _make_host(sv: SubViewport, res: Vector2) -> Control:
	var host := Control.new()
	host.name = "Host"
	host.position = Vector2.ZERO
	host.size = res
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv.add_child(host)
	return host


func _settle(frames: int = 3) -> void:
	for i in range(frames):
		await process_frame


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _collect_controls(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is Window:
			continue
		if c is Control:
			out.append(c)
		if c is SubViewport:
			continue
		_collect_controls(c, out)


func _visible_controls(n: Node) -> Array:
	var all: Array = []
	_collect_controls(n, all)
	var out: Array = []
	for c in all:
		var ctrl := c as Control
		if ctrl.is_visible_in_tree() and ctrl.size.x > 0.5 and ctrl.size.y > 0.5:
			out.append(ctrl)
	return out


func _under_scroll(c: Control) -> bool:
	var p := c.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false


func _script_path(n: Object) -> String:
	var s: Variant = n.get_script()
	if s is Script:
		return (s as Script).resource_path
	return ""


func _audit_common(tag: String, scope: Node, res: Vector2) -> void:
	var vis := _visible_controls(scope)
	var vp := Rect2(Vector2.ZERO, res)
	var oob: Array[String] = []
	var pills: int = 0
	var small_text: Array[String] = []
	var dashes: Array[String] = []
	var raw_buttons: Array[String] = []
	for c in vis:
		var ctrl := c as Control
		if _script_path(ctrl) == PILL_PATH:
			pills += 1
		if not _under_scroll(ctrl):
			var r := ctrl.get_global_rect()
			if not vp.grow(0.5).encloses(r):
				oob.append("%s %s" % [ctrl.name, str(r)])
		if ctrl is Label:
			var lbl := ctrl as Label
			var fs: int = lbl.get_theme_font_size("font_size")
			if fs < 12 and not lbl.text.is_empty():
				small_text.append("%s=%d" % [lbl.name, fs])
			if lbl.text.contains(char(0x2014)):
				dashes.append(lbl.name)
		if ctrl is Button and not (ctrl is DS.DSCloseButton):
			raw_buttons.append(String(ctrl.name))
	_assert(oob.is_empty(), "%s: no control extends past the viewport (%s)" % [tag, ", ".join(oob)])
	_assert(pills == 0, "%s: no ScanmonPillButton remains (%d)" % [tag, pills])
	_assert(small_text.is_empty(), "%s: every label is at least 12 px (%s)" % [tag, ", ".join(small_text)])
	_assert(dashes.is_empty(), "%s: no em dash in any label (%s)" % [tag, ", ".join(dashes)])
	_assert(raw_buttons.is_empty(), "%s: every button is a ScanmonDS component (%s)" % [tag, ", ".join(raw_buttons)])

	# No two sibling panels intersect.
	var overlaps: Array[String] = []
	var all: Array = []
	_collect_controls(scope, all)
	all.push_front(scope)
	for n in all:
		var panels: Array = []
		for ch in (n as Node).get_children():
			if ch is PanelContainer and (ch as Control).is_visible_in_tree():
				panels.append(ch)
		for i in range(panels.size()):
			for j in range(i + 1, panels.size()):
				var ra := (panels[i] as Control).get_global_rect()
				var rb := (panels[j] as Control).get_global_rect()
				if ra.intersects(rb):
					overlaps.append("%s x %s" % [panels[i].name, panels[j].name])
	_assert(overlaps.is_empty(), "%s: no two sibling panels intersect (%s)" % [tag, ", ".join(overlaps)])

	# No opaque full-screen dark box (a 3D stage is content, not a box).
	var boxes: Array[String] = []
	for c in vis:
		var ctrl := c as Control
		if ctrl is SubViewportContainer:
			continue
		var r := ctrl.get_global_rect().intersection(vp)
		if r.get_area() < vp.get_area() * 0.85:
			continue
		var a: float = 0.0
		if ctrl is ColorRect:
			a = (ctrl as ColorRect).color.a
		elif ctrl is PanelContainer or ctrl is Panel:
			var sb := ctrl.get_theme_stylebox("panel")
			if sb is StyleBoxFlat:
				a = (sb as StyleBoxFlat).bg_color.a
		if a >= 0.85:
			boxes.append(String(ctrl.name))
	_assert(boxes.is_empty(), "%s: no opaque full-screen box (%s)" % [tag, ", ".join(boxes)])


func _panels_hitting(scope: Node, r: Rect2) -> Array[String]:
	var out: Array[String] = []
	for c in _visible_controls(scope):
		if c is PanelContainer and (c as Control).get_global_rect().intersects(r):
			out.append(String((c as Control).name))
	return out


func _find_first(n: Node, pred: Callable) -> Node:
	for c in n.get_children():
		if pred.call(c):
			return c
		var deep := _find_first(c, pred)
		if deep != null:
			return deep
	return null


# =============================================================================
# 0. Sources: marker, no pill button, no circles
# =============================================================================
func _test_sources() -> void:
	print("\n[0] Sources")
	for path in FILES:
		var txt := FileAccess.get_file_as_string(path)
		var head: PackedStringArray = txt.split("\n")
		var marked := false
		for i in range(mini(5, head.size())):
			if head[i].strip_edges() == MARKER:
				marked = true
		_assert(marked, "%s carries the unified marker" % path)
		_assert(not txt.contains("scanmon_pill_button") and not txt.contains("PillBtnCls"), "%s does not load ScanmonPillButton" % path)
		_assert(not txt.contains("draw_circle(") and not txt.contains("draw_arc("), "%s draws no circles or arcs" % path)


# =============================================================================
# 1. Scan studio
# =============================================================================
func _test_scan(res: Vector2) -> void:
	var tag := "scan %dx%d" % [int(res.x), int(res.y)]
	print("\n[1] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var scan := ScanCls.new()
	host.add_child(scan)
	await _settle(4)
	scan.select_preset(0)
	scan.set_status_message("Analyzing optical frame %s Scanmon Vision" % char(0x2014))
	scan.set_companion_mood("thinking")
	await _settle(2)

	_audit_common(tag, scan, res)

	var subject: Rect2 = scan.get_subject_rect()
	_assert(subject.size.x >= 300.0, "%s: subject crop is at least 300 px (%s)" % [tag, str(subject)])
	var hits := _panels_hitting(scan, subject)
	_assert(hits.is_empty(), "%s: no panel covers the scanned subject (%s)" % [tag, ", ".join(hits)])

	var qr := _find_first(scan, func(n): return n is DS.QRCodeView) as Control
	_assert(qr != null and qr.size.x >= 116.0, "%s: phone companion uses ScanmonDS.QRCodeView at 116 px or more" % tag)
	if qr != null:
		_assert(String(qr.get("payload_text")) == scan.get_companion_url(), "%s: QR encodes the companion url" % tag)

	var lumi := _find_first(scan, func(n): return _script_path(n) == COMPANION_PATH) as Control
	_assert(lumi != null, "%s: Lumi is the shared companion widget" % tag)
	if lumi != null:
		_assert(lumi.size.x <= 60.0 and lumi.size.x >= 52.0, "%s: Lumi is HUD size (%s)" % [tag, str(lumi.size)])
		_assert(String(lumi.get("mood_id")) != "thinking", "%s: Lumi keeps her HUD form while thinking" % tag)
		scan.set_companion_form("plush_ghost")
		_assert(String(lumi.get("form_id")) == "plush_ghost", "%s: Lumi form follows the HUD form" % tag)

	var hdr := _find_first(scan, func(n): return n is DS.DSScreenHeader) as DS.DSScreenHeader
	_assert(hdr != null, "%s: shared flow header present" % tag)
	var steps := _find_first(scan, func(n): return n is DS.DSProgressSteps and n.name == "FlowSteps") as DS.DSProgressSteps
	_assert(steps != null and steps.current == 0, "%s: flow steps show step 1 active" % tag)

	var got: Array = []
	scan.capture_subject_requested.connect(func(pid: String, live: bool): got.append([pid, live]))
	var hatch := _find_first(scan, func(n): return n.name == "PrimaryScanButton") as DS.DSButton
	_assert(hatch != null and hatch.kind == DS.DSButton.Kind.PRIMARY, "%s: hatch is the one primary button" % tag)
	if hatch != null:
		hatch.pressed.emit()
	_assert(got.size() == 1 and got[0] == ["ceramic_mug", false], "%s: hatching a sample emits capture_subject_requested (%s)" % [tag, str(got)])
	var nav: Array[int] = [0, 0]
	scan.back_to_inspect_pressed.connect(func(): nav[0] += 1)
	scan.jump_to_play_pressed.connect(func(): nav[1] += 1)
	var b_back := _find_first(scan, func(n): return n.name == "BackToStudioButton") as DS.DSButton
	var b_world := _find_first(scan, func(n): return n.name == "EnterWorldButton") as DS.DSButton
	if b_back != null and b_world != null:
		b_back.pressed.emit()
		b_world.pressed.emit()
	_assert(nav[0] == 1 and nav[1] == 1, "%s: studio and enter world buttons emit their signals" % tag)

	var primaries: int = 0
	for c in _visible_controls(scan):
		if c is DS.DSButton and (c as DS.DSButton).kind == DS.DSButton.Kind.PRIMARY:
			primaries += 1
	_assert(primaries == 1, "%s: exactly one primary action (%d)" % [tag, primaries])

	# Photo staging path keeps working.
	var img := Image.create(64, 48, false, Image.FORMAT_RGBA8)
	img.fill(DS.SIGNAL)
	var tmp := OS.get_user_data_dir().path_join("screens_flow_test_photo.png")
	img.save_png(tmp)
	_assert(scan.load_photo_from_path(tmp) and scan.has_imported_photo(), "%s: photo import stages a photo" % tag)
	var file_req: Array[String] = []
	scan.photo_file_scan_requested.connect(func(p: String): file_req.append(p))
	if hatch != null:
		hatch.pressed.emit()
	_assert(file_req.size() == 1 and file_req[0] == tmp, "%s: hatch with a staged photo emits photo_file_scan_requested" % tag)
	await _settle(1)
	_audit_common(tag + " photo", scan, res)
	scan.clear_imported_photo()
	_assert(not scan.has_imported_photo(), "%s: clear_imported_photo resets" % tag)
	DirAccess.remove_absolute(tmp)

	sv.remove_child(host)
	host.free()
	root.remove_child(sv)
	sv.free()
	await _settle(2)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])


# =============================================================================
# 2. Emergence
# =============================================================================
func _test_emergence(res: Vector2) -> void:
	var tag := "emergence %dx%d" % [int(res.x), int(res.y)]
	print("\n[2] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)
	var bp: Dictionary = _blueprints[0] if not _blueprints.is_empty() else {}
	em.set_preview_state(bp, 0.72, 1.65)
	await _settle(3)

	_audit_common(tag, em, res)
	var subject: Rect2 = em.get_subject_rect()
	_assert(subject.size.x >= 300.0, "%s: creature stage square is at least 300 px (%s)" % [tag, str(subject)])
	var hits := _panels_hitting(em, subject)
	_assert(hits.is_empty(), "%s: no panel covers the emerging creature (%s)" % [tag, ", ".join(hits)])
	_assert(em.get("_driver") != null, "%s: the creature stands on a 3D stage" % tag)
	_assert(not em.is_meet_enabled(), "%s: meet is locked at 72 percent" % tag)
	var steps := _find_first(em, func(n): return n is DS.DSProgressSteps and n.name == "FlowSteps") as DS.DSProgressSteps
	_assert(steps != null and steps.current == 1 and is_equal_approx(steps.ratio, 0.72), "%s: flow steps show step 2 active" % tag)

	em.set_preview_state(bp, 1.0, 1.65)
	_assert(em.is_meet_enabled(), "%s: meet unlocks when ready" % tag)

	var reveals: Array[int] = [0]
	var rescans: Array[int] = [0]
	em.reveal_specimen_pressed.connect(func(_b: Dictionary): reveals[0] += 1)
	em.rescan_pressed.connect(func(): rescans[0] += 1)
	em.start_emergence(bp, true)
	_assert(not em.is_meet_enabled(), "%s: start_emergence relocks meet" % tag)
	for i in range(140):
		em._process(0.1)
	_assert(reveals[0] == 0 and em.is_meet_enabled(), "%s: the finished reveal waits for the player (%d)" % [tag, reveals[0]])
	var meet := _find_first(em, func(n): return n.name == "MeetCompanionButton") as DS.DSButton
	if meet != null:
		meet.pressed.emit()
		meet.pressed.emit()
	_assert(reveals[0] == 1, "%s: entering the world emits reveal once (%d)" % [tag, reveals[0]])
	var resc := _find_first(em, func(n): return n.name == "RescanButton") as DS.DSButton
	if resc != null:
		resc.pressed.emit()
	_assert(rescans[0] == 1, "%s: rescan emits rescan_pressed" % tag)

	sv.remove_child(host)
	host.free()
	root.remove_child(sv)
	sv.free()
	await _settle(2)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])


func _test_flow_chrome_shared() -> void:
	print("\n[2b] shared flow chrome")
	var res := Vector2(1280.0, 800.0)
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var scan := ScanCls.new()
	var em := EmergeCls.new()
	host.add_child(scan)
	host.add_child(em)
	await _settle(3)
	var bar_a := _find_first(scan, func(n): return n.name == "FlowTopBar") as Control
	var bar_b := _find_first(em, func(n): return n.name == "FlowTopBar") as Control
	_assert(bar_a != null and bar_b != null and bar_a.get_global_rect() == bar_b.get_global_rect(), "scan and emergence share one header bar rect")
	# The flow chrome keeps the 24 px screen margin like every other screen.
	var m: float = float(DS.MARGIN)
	if bar_a != null:
		var br: Rect2 = bar_a.get_global_rect()
		_assert(absf(br.position.x - m) <= 0.5 and absf(br.position.y - m) <= 0.5 and absf(res.x - br.end.x - m) <= 0.5, "the flow header bar keeps the 24 px margin (%s)" % str(br))
	var deck := _find_first(scan, func(n): return n.name == "ScanDeckPanel") as Control
	_assert(deck != null, "scan side panel present")
	if deck != null and bar_a != null:
		var dr: Rect2 = deck.get_global_rect()
		_assert(absf(res.x - dr.end.x - m) <= 0.5 and absf(res.y - dr.end.y - m) <= 0.5, "the scan side panel keeps the right and bottom margin (%s)" % str(dr))
		_assert(dr.position.y >= bar_a.get_global_rect().end.y + float(DS.SPACE_SM) - 0.5, "the scan side panel sits 8 px under the header bar")
	var st_a := _find_first(scan, func(n): return n.name == "FlowSteps")
	var st_b := _find_first(em, func(n): return n.name == "FlowSteps")
	_assert(st_a != null and st_b != null and st_a is DS.DSProgressSteps and st_a.get("labels") == st_b.get("labels"), "scan and emergence show the same progress steps")
	sv.remove_child(host)
	host.free()
	root.remove_child(sv)
	sv.free()
	await _settle(2)


# =============================================================================
# 3. Photo mode
# =============================================================================
func _test_photo(res: Vector2) -> void:
	var tag := "photo %dx%d" % [int(res.x), int(res.y)]
	print("\n[3] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var photo := PhotoCls.new()
	sv.add_child(photo)
	await _settle(2)
	photo.open_photo_mode(null, "New York · Washington Sq", "Kilnmug")
	await _settle(3)
	var scope: Node = photo.get("_root_control")
	_assert(scope != null, "%s: photo root control exists" % tag)
	if scope == null:
		return
	_audit_common(tag, scope, res)

	var vf: Object = photo.get("_viewfinder")
	_assert(vf != null and vf.has_method("get_frame_rect"), "%s: viewfinder reports its frame rect" % tag)
	if vf != null and vf.has_method("get_frame_rect"):
		var frame: Rect2 = vf.call("get_frame_rect")
		_assert(frame.size.x > res.x * 0.6 and frame.size.y > res.y * 0.5, "%s: frame is most of the screen (%s)" % [tag, str(frame)])
		var hits := _panels_hitting(scope, frame)
		_assert(hits.is_empty(), "%s: nothing covers the subject inside the frame (%s)" % [tag, ", ".join(hits)])
		_assert(float(vf.get("matte_alpha")) == 0.0, "%s: no matte veils the photo" % tag)

	# Every command shows its keycap.
	var keyed := {"GridToggleButton": "G", "ZoomOutButton": "-", "ZoomInButton": "+", "ShutterButton": "SPACE", "ExitPhotoModeButton": "P"}
	for nm in keyed.keys():
		var b := _find_first(scope, func(n): return n.name == nm)
		_assert(b is DS.DSButton and String((b as DS.DSButton).hotkey_text) == String(keyed[nm]), "%s: %s shows keycap %s" % [tag, nm, keyed[nm]])
	var looks := _find_first(scope, func(n): return n.name == "LookTabs") as DS.DSTabBar
	_assert(looks != null and looks.prev_key == "Q" and looks.next_key == "E", "%s: film looks are tabs with Q and E keycaps" % tag)
	var poses := _find_first(scope, func(n): return n.name == "PoseTabs") as DS.DSTabBar
	var pose_badges: Array[String] = []
	if poses != null:
		for t in (poses.get("_tabs") as Array):
			pose_badges.append(String((t as Dictionary).get("badge", "")))
	_assert(pose_badges == ["1", "2", "3", "4"], "%s: poses carry keycaps 1 to 4 (%s)" % [tag, str(pose_badges)])
	var shutter := _find_first(scope, func(n): return n.name == "ShutterButton") as DS.DSButton
	_assert(shutter != null and shutter.kind == DS.DSButton.Kind.PRIMARY, "%s: shutter is the one primary action" % tag)
	var primaries: int = 0
	for c in _visible_controls(scope):
		if c is DS.DSButton and (c as DS.DSButton).kind == DS.DSButton.Kind.PRIMARY:
			primaries += 1
	_assert(primaries == 1, "%s: exactly one primary action (%d)" % [tag, primaries])

	# Keys drive the same commands.
	var ke := InputEventKey.new()
	ke.pressed = true
	ke.keycode = KEY_E
	photo._unhandled_input(ke)
	_assert(photo.get_active_film_look() == "monochrom", "%s: E cycles to the next film look (%s)" % [tag, photo.get_active_film_look()])
	ke.keycode = KEY_Q
	photo._unhandled_input(ke)
	_assert(photo.get_active_film_look() == "natural", "%s: Q cycles back" % tag)
	ke.keycode = KEY_3
	photo._unhandled_input(ke)
	_assert(photo.get_active_pose() == "ROAR", "%s: key 3 requests the third pose" % tag)
	if looks != null:
		looks.tab_selected.emit("golden_400")
		_assert(photo.get_active_film_look() == "golden_400", "%s: look tab selects the film look" % tag)
	photo.close_photo_mode()
	_assert(not photo.is_photo_mode_open(), "%s: closes" % tag)

	root.remove_child(sv)
	sv.free()
	await _settle(2)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])


# =============================================================================
# 4. Touch controls
# =============================================================================
func _test_touch(res: Vector2) -> void:
	var tag := "touch %dx%d" % [int(res.x), int(res.y)]
	print("\n[4] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var touch := TouchCls.new()
	sv.add_child(touch)
	await _settle(2)
	touch.position = Vector2.ZERO
	touch.size = res
	touch.set_force_visible(true)
	touch.set_interact_action("Talk to Maya & Shutterhop")
	touch._layout_controls()
	await _settle(2)
	_assert(touch.visible and touch.is_force_visible(), "%s: set_force_visible shows the controls" % tag)
	_audit_common(tag, touch, res)

	var targets: Dictionary = {}
	for k in ["_thumbstick", "_btn_strike", "_btn_dodge", "_btn_lock_on", "_btn_interact",
			"_btn_city_nyc", "_btn_city_tokyo", "_btn_city_london", "_btn_city_seoul", "_btn_raid", "_btn_photo"]:
		var c: Variant = touch.get(k)
		if c is Control and (c as Control).is_visible_in_tree():
			targets[k] = (c as Control).get_global_rect()
	_assert(targets.size() == 11, "%s: all 11 touch targets are visible (%d)" % [tag, targets.size()])
	var small: Array[String] = []
	for k in targets.keys():
		var r: Rect2 = targets[k]
		if r.size.x < MIN_TOUCH or r.size.y < MIN_TOUCH:
			small.append("%s %s" % [k, str(r.size)])
	_assert(small.is_empty(), "%s: every touch target is at least 44 px on both axes (%s)" % [tag, ", ".join(small)])

	var zones: Dictionary = DS.hud_zone_rects(res)
	var hits: Array[String] = []
	for k in targets.keys():
		var r: Rect2 = targets[k]
		for z in ["top_left", "top_center"]:
			if r.intersects(zones[z] as Rect2):
				hits.append("%s x %s" % [k, z])
	_assert(hits.is_empty(), "%s: no touch control intersects the squad or top-center zone (%s)" % [tag, ", ".join(hits)])
	var keys := targets.keys()
	var pair_hits: Array[String] = []
	for i in range(keys.size()):
		for j in range(i + 1, keys.size()):
			if (targets[keys[i]] as Rect2).intersects(targets[keys[j]] as Rect2):
				pair_hits.append("%s x %s" % [keys[i], keys[j]])
	_assert(pair_hits.is_empty(), "%s: touch targets do not overlap (%s)" % [tag, ", ".join(pair_hits)])

	# One square family: action tiles are ScanmonDS touch tiles at spec size, the strip is DS buttons.
	for k in ["_btn_strike", "_btn_dodge", "_btn_lock_on", "_btn_interact"]:
		var t: Variant = touch.get(k)
		_assert(t is DS.DSTouchTile and (t as Control).size == TouchCls.ACTION_TILE and TouchCls.ACTION_TILE == Vector2(84.0, 68.0), "%s: %s is a ScanmonDS touch tile at the HUD touch dock size 84 x 68" % [tag, k])
	var it := touch.get("_btn_interact") as Control
	_assert(String(it.get("display_label")) == "TALK", "%s: interact shows only the verb, the world cue names the target (%s)" % [tag, it.get("display_label")])
	touch.set_interact_action("[F] SPAR WITH MAYA")
	_assert(String(it.get("display_label")) == "SPAR" and String(it.get("glyph")) == "burst", "%s: duel verbs drop the keycap and use the burst glyph" % tag)
	touch.set_interact_action("Talk to Maya & Shutterhop")

	# Contract C2 touch layer.
	var zr: Dictionary = touch.get_zone_rects()
	var zone_count: int = 0
	for zk in zr.keys():
		zone_count += (zr[zk] as Array).size()
	_assert(zone_count == 6 and (zr["bottom_left"] as Array).size() == 1 and (zr["bottom_right"] as Array).size() == 4 and (zr["top_center"] as Array).is_empty() and (zr["top_left"] as Array).is_empty(), "%s: get_zone_rects reports stick, four tiles and the city plate, nothing top-left or top-center (%s)" % [tag, str(zr)])
	# Clear of the Play HUD touch dock band (bottom 86 px plus one gap).
	var dock_hits: Array[String] = []
	for k in ["_btn_strike", "_btn_dodge", "_btn_lock_on", "_btn_interact"]:
		if (targets[k] as Rect2).end.y > res.y - 94.0:
			dock_hits.append(k)
	_assert(dock_hits.is_empty(), "%s: action tiles stay above the HUD touch dock (%s)" % [tag, ", ".join(dock_hits)])
	for k in ["_btn_city_nyc", "_btn_city_tokyo", "_btn_city_london", "_btn_city_seoul", "_btn_raid", "_btn_photo"]:
		_assert(touch.get(k) is DS.DSButton, "%s: %s is a ScanmonDS button" % [tag, k])
	var stick: Variant = touch.get("_thumbstick")
	_assert(stick is Control and is_equal_approx((stick as Control).size.x, (stick as Control).size.y), "%s: thumbstick pad is square" % tag)

	# Same gestures, same signals.
	var strikes: Array[int] = [0]
	touch.strike_pressed.connect(func(): strikes[0] += 1)
	var strike := touch.get("_btn_strike") as Control
	if strike != null:
		var down := InputEventMouseButton.new()
		down.button_index = MOUSE_BUTTON_LEFT
		down.pressed = true
		down.position = strike.size * 0.5
		strike._gui_input(down)
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT
		up.pressed = false
		up.position = strike.size * 0.5
		strike._gui_input(up)
		var emu := InputEventMouseButton.new()
		emu.device = InputEvent.DEVICE_ID_EMULATION
		emu.button_index = MOUSE_BUTTON_LEFT
		emu.pressed = true
		emu.position = strike.size * 0.5
		strike._gui_input(emu)
		emu.pressed = false
		strike._gui_input(emu)
	_assert(strikes[0] == 1, "%s: mouse click fires strike once and touch emulation is ignored (%d)" % [tag, strikes[0]])
	touch.set_interact_action("")
	_assert(not (touch.get("_btn_interact") as Control).visible, "%s: empty interact hides the wide tile" % tag)

	root.remove_child(sv)
	sv.free()
	await _settle(2)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])
