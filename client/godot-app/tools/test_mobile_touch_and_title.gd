extends SceneTree
## Headless Verification Suite:
##   1. PlayerController virtual touch movement vector + multi-touch left-zone camera orbit guard
##   2. MobileTouchControls (auto-visibility + preview force-visible, optical thumbstick drag,
##      simultaneous multi-touch action arc, context-sensitive DUEL/INTERACT, 1-tap NYC/Tokyo/London
##      city switcher, Photo Mode toggle, and ZERO overlapping rects at 1280x800 & 1206x556!)
##   3. ScanmonTitleScreen (live 3D editorial layout, stats subtitle updates, all 4 action pill
##      signals, dismiss_animated fade-out, and 0 orphan node leaks on teardown!)
##
## Run via:
## /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_mobile_touch_and_title.gd

const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const PlayerCtrlCls = preload("res://combat/player_controller.gd")
const MobileTouchCls = preload("res://ui/mobile_touch_controls.gd")
const HUDCls = preload("res://ui/hud.gd")
const TitleScreenCls = preload("res://ui/title_screen.gd")
const UnifiedDS = preload("res://ui/design_system.gd")

var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []
var _has_run: bool = false


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		push_error("[FAIL] " + msg)


func _process(_delta: float) -> bool:
	if _has_run:
		return true
	_has_run = true
	_run_all()
	return true


func _run_all() -> void:
	var t0_us: int = Time.get_ticks_usec()
	print("=================================================================")
	print("iOS Mobile Touch Controls & Live 3D Title Screen Suite")
	print("=================================================================")

	_test_player_virtual_move_and_camera_guard()
	_test_mobile_touch_controls()
	_test_title_screen()

	var elapsed_ms: float = float(Time.get_ticks_usec() - t0_us) / 1000.0
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _total, elapsed_ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for fl in _failures:
			print("  - ", fl)
		quit(1)


# =============================================================================
# 1. PlayerController Virtual Move Vector & Multi-Touch Camera Orbit Guard
# =============================================================================
func _test_player_virtual_move_and_camera_guard() -> void:
	print("\n[1/3] Testing PlayerController Virtual Touch Input & Multi-Touch Camera Guard...")
	var world_root := Node3D.new()
	world_root.name = "TouchPlayerTestWorld"
	root.add_child(world_root)

	# Flat ground collider so CharacterBody3D physics stays grounded cleanly
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	var gcs := CollisionShape3D.new()
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(80.0, 1.0, 80.0)
	gcs.shape = gbox
	gcs.position = Vector3(0.0, -0.5, 0.0)
	ground.add_child(gcs)
	world_root.add_child(ground)

	var bps := Assembler.load_golden_blueprints()
	var player := PlayerCtrlCls.new()
	player.name = "TestPlayer"
	world_root.add_child(player)
	player.initialize(bps, {})
	player.global_position = Vector3(0.0, 0.05, 0.0)
	player._cam_yaw = 0.0
	player._cam_pitch = -0.34
	player.controls_active = true

	# 1A. Clamping & getter
	_assert(player.get_virtual_move_vector() == Vector2.ZERO, "Initial virtual move vector is Vector2.ZERO")
	player.set_virtual_move_vector(Vector2(3.0, -4.0))
	var clamped := player.get_virtual_move_vector()
	_assert(absf(clamped.length() - 1.0) < 0.001, "set_virtual_move_vector clamps magnitude to <= 1.0 (got %.4f)" % clamped.length())
	_assert(clamped.x > 0.59 and clamped.y < -0.79, "set_virtual_move_vector preserves direction after clamping")

	# 1B. Drives real camera-relative horizontal velocity during _physics_process
	player.set_virtual_move_vector(Vector2(0.0, -1.0))  # Full forward along -Z when _cam_yaw == 0
	var dt: float = 1.0 / 60.0
	for _i in range(24):
		player._physics_process(dt)
	var horiz_speed: float = Vector2(player.velocity.x, player.velocity.z).length()
	_assert(horiz_speed > player.move_speed * 0.75, "Virtual move vector drives real horizontal velocity (%.2f m/s vs move_speed %.2f)" % [horiz_speed, player.move_speed])
	_assert(player.velocity.z < -2.0 and absf(player.velocity.x) < 0.5, "Forward virtual input (0, -1) drives -Z when _cam_yaw == 0 (vel=%s)" % str(player.velocity))

	# 1C. clear_virtual_move_vector() zeroes input & decelerates cleanly
	player.clear_virtual_move_vector()
	_assert(player.get_virtual_move_vector() == Vector2.ZERO, "clear_virtual_move_vector resets vector to Vector2.ZERO")
	for _i in range(45):
		player._physics_process(dt)
	var stopped_speed: float = Vector2(player.velocity.x, player.velocity.z).length()
	_assert(stopped_speed < 0.15, "Clearing virtual move vector decelerates player cleanly to rest (speed=%.3f)" % stopped_speed)

	# 1D. Multi-touch camera guard: left virtual thumbstick zone ignored, right-side drag orbits!
	player.set_touch_controls_active(true)
	_assert(player.is_touch_controls_active(), "set_touch_controls_active(true) enables touch mode")
	var vp_sz := root.get_visible_rect().size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		vp_sz = Vector2(1280.0, 720.0)

	var yaw_before: float = player._cam_yaw
	var pitch_before: float = player._cam_pitch

	# Left thumb touches inside left zone (x < 0.36 * w, y > 0.45 * h) & drags even beyond 36%
	var left_touch := InputEventScreenTouch.new()
	left_touch.index = 0
	left_touch.pressed = true
	left_touch.position = Vector2(vp_sz.x * 0.14, vp_sz.y * 0.76)
	player._unhandled_input(left_touch)

	var left_drag := InputEventScreenDrag.new()
	left_drag.index = 0
	left_drag.position = Vector2(vp_sz.x * 0.42, vp_sz.y * 0.72)  # Dragged slightly outside zone!
	left_drag.relative = Vector2(90.0, -40.0)
	player._unhandled_input(left_drag)

	_assert(absf(player._cam_yaw - yaw_before) < 0.0001 and absf(player._cam_pitch - pitch_before) < 0.0001, "Left-zone thumbstick touch drag does NOT move camera yaw/pitch")

	# Direct left-zone ScreenDrag without prior Touch is also ignored
	var raw_left_drag := InputEventScreenDrag.new()
	raw_left_drag.index = 4
	raw_left_drag.position = Vector2(vp_sz.x * 0.12, vp_sz.y * 0.80)
	raw_left_drag.relative = Vector2(75.0, -30.0)
	player._unhandled_input(raw_left_drag)
	_assert(absf(player._cam_yaw - yaw_before) < 0.0001, "Direct ScreenDrag inside left thumbstick zone is ignored by camera")

	# Simultaneous right thumb (index = 1) orbits camera cleanly while left thumb (index = 0) is still down!
	var right_touch := InputEventScreenTouch.new()
	right_touch.index = 1
	right_touch.pressed = true
	right_touch.position = Vector2(vp_sz.x * 0.72, vp_sz.y * 0.42)
	player._unhandled_input(right_touch)

	var right_drag := InputEventScreenDrag.new()
	right_drag.index = 1
	right_drag.position = Vector2(vp_sz.x * 0.78, vp_sz.y * 0.38)
	right_drag.relative = Vector2(100.0, -40.0)
	player._unhandled_input(right_drag)

	_assert(absf(player._cam_yaw - yaw_before) > 0.30, "Simultaneous right-thumb ScreenDrag orbits camera yaw smoothly (delta=%.3f)" % absf(player._cam_yaw - yaw_before))
	_assert(absf(player._cam_pitch - pitch_before) > 0.10, "Simultaneous right-thumb ScreenDrag orbits camera pitch smoothly (delta=%.3f)" % absf(player._cam_pitch - pitch_before))

	# Release both fingers cleanly
	for idx in [0, 1]:
		var rel := InputEventScreenTouch.new()
		rel.index = idx
		rel.pressed = false
		rel.position = Vector2.ZERO
		player._unhandled_input(rel)

	root.remove_child(world_root)
	world_root.free()
	print("  PlayerController virtual touch velocity & simultaneous dual-thumb camera guard verified!")


# =============================================================================
# 2. MobileTouchControls Signals, Multi-Touch, City Strip & Zero-Overlap Audit
# =============================================================================
func _test_mobile_touch_controls() -> void:
	print("\n[2/3] Testing MobileTouchControls (Thumbstick, Action Arc, Cities, Photo & Zero Overlap)...")
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var touch_ui := MobileTouchCls.new()
	touch_ui.name = "TestMobileTouchControls"
	root.add_child(touch_ui)
	touch_ui.position = Vector2.ZERO
	touch_ui.size = Vector2(1280.0, 800.0)
	touch_ui._layout_controls()

	# Force-visible preview toggle for desktop / headless testing
	touch_ui.set_force_visible(true)
	_assert(touch_ui.visible and touch_ui.is_force_visible(), "set_force_visible(true) makes MobileTouchControls visible in preview mode")

	# Capture all 7 signals
	var move_events: Array[Vector2] = []
	var strike_count: Array[int] = [0]
	var dodge_count: Array[int] = [0]
	var lock_count: Array[int] = [0]
	var interact_count: Array[int] = [0]
	var city_warps: Array[String] = []
	var photo_states: Array[bool] = []

	touch_ui.move_vector_changed.connect(func(v: Vector2): move_events.append(v))
	touch_ui.strike_pressed.connect(func(): strike_count[0] += 1)
	touch_ui.dodge_pressed.connect(func(): dodge_count[0] += 1)
	touch_ui.lock_on_pressed.connect(func(): lock_count[0] += 1)
	touch_ui.interact_pressed.connect(func(): interact_count[0] += 1)
	touch_ui.city_warp_requested.connect(func(cid: String): city_warps.append(cid))
	touch_ui.photo_mode_toggled.connect(func(en: bool): photo_states.append(en))

	# 2A. Thumbstick touch press + drag + simultaneous STRIKE multi-touch + release!
	var ts_rect: Rect2 = touch_ui._thumbstick.get_global_rect()
	var ts_center: Vector2 = ts_rect.get_center()

	var t_down := InputEventScreenTouch.new()
	t_down.index = 0
	t_down.pressed = true
	t_down.position = ts_center
	touch_ui._thumbstick._input(t_down)

	var t_drag := InputEventScreenDrag.new()
	t_drag.index = 0
	t_drag.position = ts_center + Vector2(68.0, -52.0)  # Beyond max travel -> must normalize <= 1.0
	touch_ui._thumbstick._input(t_drag)

	_assert(not move_events.is_empty(), "Thumbstick touch drag emits move_vector_changed")
	var last_v: Vector2 = move_events[move_events.size() - 1]
	_assert(last_v.length() > 0.95 and last_v.length() <= 1.001, "Thumbstick emits normalized vector <= 1.0 (len=%.4f)" % last_v.length())
	_assert(last_v.x > 0.65 and last_v.y < -0.50, "Thumbstick vector direction matches screen-space right/up drag (%s)" % str(last_v))
	_assert(touch_ui.get_move_vector().distance_to(last_v) < 0.001, "get_move_vector() matches emitted vector")

	# Simultaneous finger index 1 taps STRIKE while finger index 0 holds thumbstick!
	_simulate_touch_tap(touch_ui._btn_strike, 1)
	_assert(strike_count[0] == 1, "STRIKE medallion emits strike_pressed during simultaneous multi-touch")
	_assert(touch_ui._thumbstick.is_dragging(), "Thumbstick retains active touch index 0 during right-thumb STRIKE tap")

	# Release thumbstick finger 0 -> snaps back to Vector2.ZERO
	var t_up := InputEventScreenTouch.new()
	t_up.index = 0
	t_up.pressed = false
	t_up.position = ts_center
	touch_ui._thumbstick._input(t_up)
	_assert(touch_ui.get_move_vector() == Vector2.ZERO and move_events[move_events.size() - 1] == Vector2.ZERO, "Thumbstick release emits Vector2.ZERO and clears vector")

	# Mouse fallback drag verification in preview mode
	var m_down := InputEventMouseButton.new()
	m_down.button_index = MOUSE_BUTTON_LEFT
	m_down.pressed = true
	m_down.position = touch_ui._thumbstick.size * 0.5 + Vector2(-40.0, 0.0)
	touch_ui._thumbstick._gui_input(m_down)
	_assert(touch_ui.get_move_vector().x < -0.80, "Mouse fallback drag drives thumbstick cleanly in preview mode")
	var m_up := InputEventMouseButton.new()
	m_up.button_index = MOUSE_BUTTON_LEFT
	m_up.pressed = false
	m_up.position = touch_ui._thumbstick.size * 0.5
	touch_ui._thumbstick._gui_input(m_up)
	_assert(touch_ui.get_move_vector() == Vector2.ZERO, "Mouse fallback release clears thumbstick vector")

	# 2B. Right Action Arc buttons: DODGE, LOCK-ON, Context-Sensitive DUEL/INTERACT
	_simulate_touch_tap(touch_ui._btn_dodge, 1)
	_assert(dodge_count[0] == 1, "DODGE medallion emits dodge_pressed")

	_simulate_touch_tap(touch_ui._btn_lock_on, 1)
	touch_ui.set_lock_on_active(true)
	_assert(lock_count[0] == 1 and touch_ui._btn_lock_on.is_active_toggle, "LOCK-ON button emits lock_on_pressed & toggles active visual")

	# Context-sensitive INTERACT hidden initially, pops on set_interact_action(), emits interact_pressed!
	_assert(not touch_ui._btn_interact.visible, "DUEL / INTERACT button starts hidden when interact_label == ''")
	touch_ui.set_interact_action("[F] SPAR WITH MAYA & SHUTTERHOP")
	_assert(touch_ui._btn_interact.visible, "set_interact_action() reveals glowing DUEL / INTERACT button")
	_assert(not touch_ui._btn_interact.display_label.begins_with("[F]"), "Interact touch pill strips desktop '[F]' prefix cleanly ('%s')" % touch_ui._btn_interact.display_label)
	_simulate_touch_tap(touch_ui._btn_interact, 1)
	_assert(interact_count[0] == 1, "DUEL / INTERACT button emits interact_pressed")

	# 2C. 1-Tap Global City Switcher Strip (`NYC` | `TOKYO` | `LONDON`) + `PHOTO` Mode Toggle
	_assert(touch_ui.get_active_city() == MobileTouchCls.CITY_NYC, "Default active city is nyc_manhattan_lower")
	_simulate_touch_tap(touch_ui._btn_city_tokyo, 2)
	_assert(city_warps.size() == 1 and city_warps[0] == "tokyo_shibuya", "TOKYO mini-pill emits city_warp_requested('tokyo_shibuya')")
	_assert(touch_ui.get_active_city() == "tokyo_shibuya", "set_active_city highlights tokyo_shibuya")

	_simulate_touch_tap(touch_ui._btn_city_london, 2)
	_assert(city_warps.size() == 2 and city_warps[1] == "london_soho", "LONDON mini-pill emits city_warp_requested('london_soho')")
	_assert(touch_ui.get_active_city() == "london_soho", "set_active_city highlights london_soho")

	_simulate_touch_tap(touch_ui._btn_city_nyc, 2)
	_assert(city_warps.size() == 3 and city_warps[2] == "nyc_manhattan_lower", "NYC mini-pill emits city_warp_requested('nyc_manhattan_lower')")

	_simulate_touch_tap(touch_ui._btn_photo, 2)
	_assert(photo_states.size() == 1 and photo_states[0] == true and touch_ui.is_photo_mode(), "PHOTO button toggles photo_mode_toggled(true)")
	_assert(not touch_ui._thumbstick.visible and not touch_ui._btn_strike.visible, "Photo mode cleanly hides combat thumbstick & action medallions")
	_simulate_touch_tap(touch_ui._btn_photo, 2)
	_assert(photo_states.size() == 2 and photo_states[1] == false and not touch_ui.is_photo_mode(), "Second PHOTO tap restores combat controls cleanly")
	_assert(touch_ui._thumbstick.visible and touch_ui._btn_strike.visible and touch_ui._btn_interact.visible, "Combat controls & active interact pill restore after exiting Photo mode")

	# 2D. ZERO OVERLAPPING RECTS AUDIT at BOTH 1280x800 AND iPhone 17 Pro landscape 1206x556!
	for res_spec in [
		{"name": "Desktop 1280x800", "size": Vector2(1280.0, 800.0)},
		{"name": "iPhone 17 Pro Landscape 1206x556", "size": Vector2(1206.0, 556.0)},
	]:
		var vp_res: Vector2 = res_spec["size"]
		var tag: String = String(res_spec["name"])
		touch_ui.position = Vector2.ZERO
		touch_ui.size = vp_res
		touch_ui._layout_controls()

		var rects := touch_ui.get_control_rects()
		_assert(rects.size() == 6, "[%s] All 6 mobile control widgets laid out (got %d)" % [tag, rects.size()])

		# Check all widgets strictly inside viewport
		var vp_bounds := Rect2(Vector2.ZERO, vp_res)
		var out_of_bounds: Array[String] = []
		for k in rects.keys():
			var r: Rect2 = rects[k]
			if not vp_bounds.encloses(r):
				out_of_bounds.append("%s=%s" % [k, str(r)])
		_assert(out_of_bounds.is_empty(), "[%s] All mobile widgets strictly inside viewport (oob: %s)" % [tag, ", ".join(out_of_bounds)])

		# Pairwise non-overlap among MobileTouchControls widgets
		var keys := rects.keys()
		var self_overlaps: Array[String] = []
		for i in range(keys.size()):
			for j in range(i + 1, keys.size()):
				var ra: Rect2 = rects[keys[i]]
				var rb: Rect2 = rects[keys[j]]
				if ra.intersects(rb):
					self_overlaps.append("%s x %s" % [keys[i], keys[j]])
		_assert(self_overlaps.is_empty(), "[%s] ZERO pairwise overlaps among mobile controls (%s)" % [tag, ", ".join(self_overlaps)])

		# Non-overlap against the Play HUD zone budgets (contract C2, ScanmonDS.hud_zone_rects).
		# In touch mode the stick owns bottom-left, so the ticker budget is not checked here.
		var c2_zones: Dictionary = UnifiedDS.hud_zone_rects(vp_res)
		var hud_zones := {
			"hud_top_left": c2_zones["top_left"],
			"hud_top_center": c2_zones["top_center"],
			"hud_bottom_center": c2_zones["bottom_center"],
			"hud_bottom_right": c2_zones["bottom_right"],
		}
		var hud_overlaps: Array[String] = []
		for mk in rects.keys():
			var mr: Rect2 = rects[mk]
			for hk in hud_zones.keys():
				var hr: Rect2 = hud_zones[hk]
				if mr.intersects(hr):
					hud_overlaps.append("%s(%s) x %s(%s)" % [mk, str(mr), hk, str(hr)])
		_assert(hud_overlaps.is_empty(), "[%s] ZERO overlaps between MobileTouchControls and ScanmonHUD (%s)" % [tag, "; ".join(hud_overlaps)])

	# Hide interact cleanly
	touch_ui.set_interact_action("")
	_assert(not touch_ui._btn_interact.visible, "set_interact_action('') hides DUEL / INTERACT button cleanly")

	# 2E. Verify CombatPillDock / ScanmonHUD hides desktop [Q][R][E][J][SPC] keycaps in touch mode!
	var hud_test := HUDCls.new()
	hud_test.name = "TestTouchModeHUD"
	root.add_child(hud_test)
	hud_test.configure_theme({})
	var dock := hud_test.get_action_dock()
	_assert(dock != null and dock.tiles.size() == 5, "ScanmonHUD exposes its action dock with all 5 tiles")
	_assert(dock.are_keycaps_visible() and not dock.is_touch_mode(), "Desktop mode shows [Q][R][E][J][SPC] keycaps by default")
	hud_test.set_touch_mode(true)
	_assert(hud_test.is_touch_mode() and dock.is_touch_mode() and not dock.are_keycaps_visible(), "CombatPillDock.set_touch_mode(true) hides [Q][R][E][J][SPC] keycap hints cleanly")
	_assert(hud_test.get_companion_zone() != null and not hud_test.get_companion_zone().visible, "Touch mode hides the desktop companion zone (the [TAB] entry) cleanly")
	hud_test.set_desktop_hints_visible(true)
	_assert(not hud_test.is_touch_mode() and dock.are_keycaps_visible(), "set_desktop_hints_visible(true) restores desktop keycaps cleanly")
	touch_ui.bind_hud(hud_test)
	_assert(hud_test.is_touch_mode() and not dock.are_keycaps_visible(), "MobileTouchControls.bind_hud() automatically syncs touch mode onto CombatPillDock")
	root.remove_child(hud_test)
	hud_test.free()

	# Clean teardown & 0 orphan leak check
	root.remove_child(touch_ui)
	touch_ui.free()
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(orphans_after == orphans_before, "MobileTouchControls tears down with 0 orphan leaks (delta=%d)" % (orphans_after - orphans_before))
	print("  MobileTouchControls multi-touch, signals, Photo Mode & zero-overlap layouts verified!")


# =============================================================================
# 3. ScanmonTitleScreen Layout, Stats Badge, 4 Action Pills & Zero-Leak Teardown
# =============================================================================
func _test_title_screen() -> void:
	print("\n[3/3] Testing ScanmonTitleScreen (Live 3D Overlay, Stats Badge, 4 Pills & 0 Orphan Leaks)...")
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var title := TitleScreenCls.new()
	title.name = "TestScanmonTitleScreen"
	root.add_child(title)
	title.position = Vector2.ZERO
	title.size = Vector2(1280.0, 800.0)
	title._layout_editorial_column()

	# 3A. Verify editorial typography, wordmark & default stats subtitle
	_assert(title._eyebrow_lbl != null and title._eyebrow_lbl.text.contains("NEW YORK") and title._eyebrow_lbl.text.contains("TOKYO") and title._eyebrow_lbl.text.contains("LONDON"), "Eyebrow ticker names NEW YORK · TOKYO · LONDON")
	_assert(title._wordmark_rtl != null and title._wordmark_rtl.text.contains("SCAN") and title._wordmark_rtl.text.contains("MON"), "Two-tone SCANMON wordmark renders cleanly")
	_assert(title._emblem != null, "Terracotta/cobalt Leica aperture emblem built")
	_assert(title.get_stats_subtitle().contains("11 SPECIES") and title.get_stats_subtitle().contains("3 GLOBAL CITIES") and title.get_stats_subtitle().contains("SHARED ROOMS"), "Default stats subtitle renders '11 SPECIES · 3 GLOBAL CITIES · SHARED ROOMS' (got '%s')" % title.get_stats_subtitle())

	# 3B. Verify set_stats_subtitle() updates dynamically
	title.set_stats_subtitle(14, 3, 2)
	var sub_after := title.get_stats_subtitle()
	_assert(sub_after.contains("14 SPECIES") and sub_after.contains("3 GLOBAL CITIES") and sub_after.contains("2 TRAINERS DEFEATED"), "set_stats_subtitle(14, 3, 2) updates badge cleanly (got '%s')" % sub_after)
	title.set_stats_subtitle(11, 3, 0)
	_assert(title.get_stats_subtitle().contains("SHARED ROOMS"), "set_stats_subtitle(11, 3, 0) restores SHARED ROOMS badge")

	# 3C. Verify all 4 action pill signals & touch-friendly geometry at 1280x800 and 1206x556
	var sig_counts := {
		"play": 0,
		"scan": 0,
		"room": 0,
		"studio": 0,
	}
	title.play_world_requested.connect(func(): sig_counts["play"] = int(sig_counts["play"]) + 1)
	title.scan_object_requested.connect(func(): sig_counts["scan"] = int(sig_counts["scan"]) + 1)
	title.join_room_requested.connect(func(): sig_counts["room"] = int(sig_counts["room"]) + 1)
	title.open_studio_requested.connect(func(): sig_counts["studio"] = int(sig_counts["studio"]) + 1)

	var btns := title.get_action_buttons()
	_assert(btns.size() == 4, "ScanmonTitleScreen exposes all 4 action pills")
	for res_v in [Vector2(1280.0, 800.0), Vector2(1206.0, 556.0)]:
		title.size = res_v
		title._layout_editorial_column()
		var col_min_h: float = title._editorial_column.get_combined_minimum_size().y
		_assert(col_min_h <= res_v.y - 36.0, "Editorial column minimum height (%.1f) fits comfortably inside %dx%d" % [col_min_h, int(res_v.x), int(res_v.y)])

	_simulate_mouse_click(btns["enter_world"])
	_simulate_mouse_click(btns["scan_object"])
	_simulate_mouse_click(btns["join_room"])
	_simulate_mouse_click(btns["open_studio"])
	_assert(int(sig_counts["play"]) == 1, "ENTER WORLD emits play_world_requested")
	_assert(int(sig_counts["scan"]) == 1, "SCAN REAL OBJECT emits scan_object_requested")
	_assert(int(sig_counts["room"]) == 1, "JOIN SHARED ROOM emits join_room_requested")
	_assert(int(sig_counts["studio"]) == 1, "STUDIO & FIELD GUIDE emits open_studio_requested")

	# Also verify iOS touch tap on TitleActionPill!
	_simulate_touch_tap(btns["enter_world"], 0)
	_assert(int(sig_counts["play"]) == 2, "ENTER WORLD emits play_world_requested via InputEventScreenTouch")

	# 3D. Verify dismiss_animated() launches clean 0.35s fade-out (and fires callback synchronously when detached)
	var done_fired: Array[bool] = [false]
	title.dismiss_animated(func(): done_fired[0] = true)
	_assert(title.is_dismissing() and title._dismiss_tween != null and title._dismiss_tween.is_valid(), "dismiss_animated() starts smooth 0.35s fade-out tween inside tree")
	# Simulate tween completion cleanly via instant step
	title._dismiss_tween.custom_step(0.40)
	_assert(done_fired[0] == true and not title.visible and not title.is_dismissing(), "dismiss_animated() completes fade, hides overlay & fires on_done callback")

	# Clean teardown & 0 orphan leak check!
	root.remove_child(title)
	title.free()
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(orphans_after == orphans_before, "ScanmonTitleScreen tears down with 0 orphan leaks (delta=%d)" % (orphans_after - orphans_before))
	print("  ScanmonTitleScreen live overlay, stats subtitle, 4 action signals & 0 orphan leaks verified!")


# =============================================================================
# Test Event Simulation Helpers
# =============================================================================
func _simulate_touch_tap(ctrl: Control, touch_idx: int) -> void:
	var c := ctrl.get_global_rect().get_center()
	var down := InputEventScreenTouch.new()
	down.index = touch_idx
	down.pressed = true
	down.position = c
	ctrl._input(down)

	var up := InputEventScreenTouch.new()
	up.index = touch_idx
	up.pressed = false
	up.position = c
	ctrl._input(up)


func _simulate_mouse_click(ctrl: Control) -> void:
	var local_c := ctrl.size * 0.5
	if local_c.x < 4.0 or local_c.y < 4.0:
		local_c = ctrl.custom_minimum_size * 0.5
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = local_c
	ctrl._gui_input(down)

	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = local_c
	ctrl._gui_input(up)
