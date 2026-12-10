extends SceneTree
## Dialogue Focus Camera Headless Verification Suite (Godot 4.7.2):
##   1. Rig topology: `CameraSpringTip` lives under `CameraSpringArm`; `MainCamera` is a direct child of
##      `PlayerController` (never of the spring arm) and never uses the `top_level` escape hatch.
##   2. Normal play: across real physics frames the camera equals the spring tip (zoom, orbit, occlusion kept).
##   3. Interaction focus: the camera blends without a jump to the dialogue close-up and holds it across
##      physics frames (SpringArm3D's internal pass cannot move it).
##   4. Framing: the subject projects to the horizontal center (within 4 percent) with the head in the
##      upper-middle band, clear of the dialogue plate, at 1280x800 and 1720x720.
##   5. Depth of field: far and near blur enabled around a focus distance that matches the subject;
##      fully off after exit, with tracking and FOV restored.
##   6. Live flow: `[F]` on Maya in Washington Square through MainController, then close. 0 orphans.
##   7. Dialogue plate (unified system): no 2D portrait, nothing drawn behind the plate, one option row
##      component for every state, type floor 12 px, no clipped copy, no long dash in any persona line.
##
## Run via:
##   /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_dialogue_focus_camera.gd

const PlayerCtrlCls = preload("res://combat/player_controller.gd")
const MainCtrlCls = preload("res://scenes/main_controller.gd")
const DialogueOverlayCls = preload("res://ui/npc_dialogue_overlay.gd")
const DS = preload("res://ui/design_system.gd")
const PersonaCatalogCls = preload("res://world/npc_persona_catalog.gd")

const RESOLUTIONS: Array[Vector2] = [Vector2(1280.0, 800.0), Vector2(1720.0, 720.0)]
const SUBJECT_HEIGHT_M: float = 1.48
const CENTER_TOLERANCE: float = 0.04
const HEAD_BAND_TOP: float = 0.16
const HEAD_BAND_BOTTOM: float = 0.50
const PLATE_CLEARANCE_PX: float = 24.0

var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []
var _finished: bool = false


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		push_error("[FAIL] " + msg)


func _initialize() -> void:
	_run_all()


func _process(_delta: float) -> bool:
	return _finished


func _run_all() -> void:
	var t0_us: int = Time.get_ticks_usec()
	print("=================================================================")
	print("Dialogue Focus Camera Rig, Framing & Depth-of-Field Test Suite")
	print("=================================================================")
	await process_frame
	# Fast-forward 4x with an unchanged 1/60 s physics delta (240 ticks per real second, each scaled x4).
	var prev_time_scale: float = Engine.time_scale
	var prev_ticks: int = Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = prev_ticks * 4
	Engine.time_scale = 4.0

	await _test_rig_topology_and_tracking()
	await _test_focus_hold_framing_and_dof()
	await _test_dialogue_plate_unified()

	# MainController owns Engine.time_scale (slow-mo resets), so the live flow runs in real time.
	Engine.time_scale = prev_time_scale
	Engine.physics_ticks_per_second = prev_ticks
	await _test_live_maya_dialogue_flow()
	await process_frame
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(orphans == 0, "ZERO orphan node leaks at suite exit (got %d)" % orphans)

	var elapsed_ms: float = float(Time.get_ticks_usec() - t0_us) / 1000.0
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _total, elapsed_ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures, 0 orphan leaks)")
		_finished = true
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for fl in _failures:
			print("  - ", fl)
		_finished = true
		quit(1)


# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

func _physics_frames(count: int) -> void:
	## `physics_frame` fires at the start of a tick, so one extra await guarantees `count` whole ticks ran.
	for _i in range(count + 1):
		await physics_frame


func _project(cam: Camera3D, world_pt: Vector3, vp: Vector2) -> Vector3:
	## Screen fraction (x, y in 0..1) plus view depth for an explicit viewport size (vertical FOV kept).
	var local: Vector3 = cam.global_transform.affine_inverse() * world_pt
	if local.z > -0.01:
		return Vector3(-9.0, -9.0, -1.0)
	var half_tan: float = tan(deg_to_rad(cam.fov) * 0.5)
	var aspect: float = vp.x / vp.y
	var nx: float = (local.x / -local.z) / (half_tan * aspect)
	var ny: float = (local.y / -local.z) / half_tan
	return Vector3(0.5 + nx * 0.5, 0.5 - ny * 0.5, -local.z)


func _xform_delta(a: Transform3D, b: Transform3D) -> float:
	var d: float = a.origin.distance_to(b.origin)
	d = maxf(d, a.basis.x.distance_to(b.basis.x))
	d = maxf(d, a.basis.y.distance_to(b.basis.y))
	d = maxf(d, a.basis.z.distance_to(b.basis.z))
	return d


func _make_floor(parent: Node3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "FocusTestFloor"
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120.0, 1.0, 120.0)
	cs.shape = box
	cs.position = Vector3(0.0, -0.5, 0.0)
	body.add_child(cs)
	parent.add_child(body)
	return body


func _make_wall(parent: Node3D, center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "FocusTestWall"
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	parent.add_child(body)
	body.global_position = center
	return body


func _spring_tip(pc: PlayerCtrlCls) -> Node3D:
	return pc.get_node_or_null("CameraOrbitPivot/CameraSpringArm/CameraSpringTip") as Node3D


func _assert_framing(cam: Camera3D, subject_pos: Vector3, plate_overlay: DialogueOverlayCls, label: String, height_m: float = SUBJECT_HEIGHT_M) -> void:
	var chest: Vector3 = subject_pos + Vector3(0.0, height_m * 0.72, 0.0)
	var head: Vector3 = subject_pos + Vector3(0.0, height_m * 0.92, 0.0)
	var crown: Vector3 = subject_pos + Vector3(0.0, height_m, 0.0)
	for vp in RESOLUTIONS:
		var tag: String = "%s @ %dx%d" % [label, int(vp.x), int(vp.y)]
		var p_chest: Vector3 = _project(cam, chest, vp)
		var p_head: Vector3 = _project(cam, head, vp)
		var p_crown: Vector3 = _project(cam, crown, vp)
		_assert(p_chest.z > 0.5, "%s: subject is in front of the camera (depth %.2f m)" % [tag, p_chest.z])
		_assert(absf(p_chest.x - 0.5) <= CENTER_TOLERANCE, "%s: subject chest at horizontal center within 4%% (x=%.3f)" % [tag, p_chest.x])
		_assert(absf(p_head.x - 0.5) <= CENTER_TOLERANCE, "%s: subject head at horizontal center within 4%% (x=%.3f)" % [tag, p_head.x])
		_assert(p_head.y >= HEAD_BAND_TOP and p_head.y <= HEAD_BAND_BOTTOM, "%s: head sits in the upper-middle band %.2f..%.2f (y=%.3f)" % [tag, HEAD_BAND_TOP, HEAD_BAND_BOTTOM, p_head.y])
		_assert(p_crown.y >= 0.06, "%s: crown keeps headroom below the top edge (y=%.3f)" % [tag, p_crown.y])
		if plate_overlay != null:
			plate_overlay.size = vp
			plate_overlay._layout_stage()
			_assert(plate_overlay.has_method("get_plate_rect"), "%s: dialogue overlay exposes get_plate_rect()" % tag)
			if plate_overlay.has_method("get_plate_rect"):
				var plate: Rect2 = plate_overlay.call("get_plate_rect")
				var head_px: float = p_head.y * vp.y
				var chest_px: float = p_chest.y * vp.y
				_assert(plate.size.y > 40.0 and plate.position.y > vp.y * 0.5, "%s: dialogue plate occupies the lower half (top=%.0f, h=%.0f)" % [tag, plate.position.y, plate.size.y])
				_assert(head_px + PLATE_CLEARANCE_PX <= plate.position.y, "%s: head clears the dialogue plate by >= 24 px (head=%.0f, plate top=%.0f)" % [tag, head_px, plate.position.y])
				_assert(chest_px <= plate.position.y, "%s: chest stays above the dialogue plate (chest=%.0f, plate top=%.0f)" % [tag, chest_px, plate.position.y])


func _assert_dof_on(cam: Camera3D, focus_pt: Vector3, label: String) -> void:
	var attrs := cam.attributes as CameraAttributesPractical
	_assert(attrs != null, "%s: camera carries CameraAttributesPractical" % label)
	if attrs == null:
		return
	var subj_dist: float = cam.global_position.distance_to(focus_pt)
	_assert(attrs.dof_blur_far_enabled, "%s: far depth-of-field blur enabled" % label)
	_assert(attrs.dof_blur_amount >= 0.06, "%s: blur amount is visible (%.3f)" % [label, attrs.dof_blur_amount])
	_assert(attrs.dof_blur_far_distance > subj_dist + 0.15 and attrs.dof_blur_far_distance <= subj_dist + 1.6, "%s: far blur starts just behind the subject (far=%.2f, subject=%.2f)" % [label, attrs.dof_blur_far_distance, subj_dist])
	_assert(attrs.dof_blur_far_transition > 0.5, "%s: far blur ramps in over a soft transition (%.2f m)" % [label, attrs.dof_blur_far_transition])
	if attrs.dof_blur_near_enabled:
		_assert(attrs.dof_blur_near_distance < subj_dist - 0.4, "%s: near blur ends in front of the subject (near=%.2f, subject=%.2f)" % [label, attrs.dof_blur_near_distance, subj_dist])
	var pc := cam.get_parent() as PlayerCtrlCls
	if pc != null:
		_assert(pc.has_method("get_interaction_focus_distance"), "%s: PlayerController exposes get_interaction_focus_distance()" % label)
		if pc.has_method("get_interaction_focus_distance"):
			var fd: float = float(pc.call("get_interaction_focus_distance"))
			_assert(absf(fd - subj_dist) <= 0.12, "%s: focus distance matches the subject (focus=%.2f, subject=%.2f)" % [label, fd, subj_dist])


func _assert_dof_off(cam: Camera3D, label: String) -> void:
	var attrs := cam.attributes as CameraAttributesPractical
	if attrs == null:
		_assert(true, "%s: no camera attributes means depth of field is off" % label)
		return
	_assert(not attrs.dof_blur_far_enabled, "%s: far blur disabled" % label)
	_assert(not attrs.dof_blur_near_enabled, "%s: near blur disabled" % label)
	_assert(is_zero_approx(attrs.dof_blur_amount), "%s: blur amount is zero (%.3f)" % [label, attrs.dof_blur_amount])


# -----------------------------------------------------------------------------
# 1. Rig topology and normal-play tracking
# -----------------------------------------------------------------------------

func _test_rig_topology_and_tracking() -> void:
	print("\n[1/4] Rig topology, spring-tip tracking, zoom, orbit and occlusion...")
	var world := Node3D.new()
	world.name = "FocusRigWorld"
	root.add_child(world)
	_make_floor(world)

	var pc := PlayerCtrlCls.new()
	pc.name = "FocusRigPlayer"
	world.add_child(pc)
	pc.global_position = Vector3(0.0, 0.05, 0.0)
	pc.set_controls_active(true)

	var cam := pc.get_camera()
	var spring := pc.get_node_or_null("CameraOrbitPivot/CameraSpringArm") as SpringArm3D
	var tip := _spring_tip(pc)
	_assert(cam != null, "PlayerController mounts MainCamera")
	_assert(spring != null, "CameraOrbitPivot/CameraSpringArm exists")
	_assert(tip != null, "CameraSpringTip Node3D exists under the SpringArm3D")
	_assert(cam != null and cam.get_parent() == pc, "MainCamera's parent is the PlayerController (got %s)" % (str(cam.get_parent().name) if cam != null and cam.get_parent() != null else "null"))
	_assert(cam != null and not cam.top_level, "MainCamera does not use top_level")
	var cams_under_spring: int = 0
	if spring != null:
		for ch in spring.get_children():
			if ch is Camera3D:
				cams_under_spring += 1
	_assert(cams_under_spring == 0, "No Camera3D is parented to the SpringArm3D (got %d)" % cams_under_spring)
	if cam == null or spring == null or tip == null:
		root.remove_child(world)
		world.free()
		return

	await _physics_frames(30)
	_assert(_xform_delta(cam.global_transform, tip.global_transform) < 0.002, "Normal play: camera equals spring tip after physics frames (delta %.4f)" % _xform_delta(cam.global_transform, tip.global_transform))
	var pivot := pc.get_node("CameraOrbitPivot") as Node3D
	var open_len: float = tip.global_position.distance_to(pivot.global_position)
	_assert(absf(open_len - spring.spring_length) < 0.35 and open_len > 3.0, "Normal play: tip rides the open spring length (tip %.2f m, spring %.2f m)" % [open_len, spring.spring_length])
	_assert(is_equal_approx(cam.fov, PlayerCtrlCls.CAMERA_BASE_FOV), "Normal play: camera rests at base FOV (%.2f)" % cam.fov)
	_assert_dof_off(cam, "Normal play")

	# Orbit, zoom and teleport keep the camera glued to the tip.
	pc.apply_manual_camera_orbit(0.9, 0.12)
	pc.global_position = Vector3(6.0, 0.05, -4.0)
	for _i in range(6):
		var z_in := InputEventMouseButton.new()
		z_in.button_index = MOUSE_BUTTON_WHEEL_UP
		z_in.pressed = true
		pc._unhandled_input(z_in)
	await _physics_frames(60)
	_assert(_xform_delta(cam.global_transform, tip.global_transform) < 0.002, "Orbit + zoom + move: camera still equals spring tip (delta %.4f)" % _xform_delta(cam.global_transform, tip.global_transform))
	var zoomed_len: float = tip.global_position.distance_to(pivot.global_position)
	_assert(zoomed_len < open_len - 0.3, "Scroll zoom still shortens the spring (%.2f m -> %.2f m)" % [open_len, zoomed_len])

	# Occlusion: a wall right behind the camera shortens the spring and the camera follows the tip.
	var back_dir: Vector3 = (tip.global_position - pivot.global_position).normalized()
	var flat_back := Vector3(back_dir.x, 0.0, back_dir.z).normalized()
	var wall := _make_wall(world, pivot.global_position + flat_back * 1.9 + Vector3(0.0, 1.0, 0.0), Vector3(0.4, 9.0, 0.4))
	wall.look_at(wall.global_position + flat_back, Vector3.UP)
	wall.scale = Vector3(30.0, 1.0, 1.0)
	await _physics_frames(45)
	var occluded_len: float = tip.global_position.distance_to(pivot.global_position)
	_assert(occluded_len < 2.4, "Occlusion: wall behind the rig shortens the spring (%.2f m)" % occluded_len)
	_assert(_xform_delta(cam.global_transform, tip.global_transform) < 0.002, "Occlusion: camera follows the occluded tip (delta %.4f)" % _xform_delta(cam.global_transform, tip.global_transform))

	root.remove_child(world)
	world.free()
	await process_frame


# -----------------------------------------------------------------------------
# 2. Focus blend, hold, framing and depth of field
# -----------------------------------------------------------------------------

func _test_focus_hold_framing_and_dof() -> void:
	print("\n[2/4] Focus blend, close-up hold across physics frames, framing and DOF...")
	var world := Node3D.new()
	world.name = "FocusHoldWorld"
	root.add_child(world)
	_make_floor(world)

	var pc := PlayerCtrlCls.new()
	pc.name = "FocusHoldPlayer"
	world.add_child(pc)
	pc.global_position = Vector3(0.0, 0.05, 0.0)
	pc.set_controls_active(true)

	var plate_overlay := DialogueOverlayCls.new()
	plate_overlay.name = "FocusPlateOverlay"
	root.add_child(plate_overlay)

	var cam := pc.get_camera()
	var tip := _spring_tip(pc)
	if cam == null or tip == null:
		_assert(false, "Focus test needs MainCamera and CameraSpringTip")
		root.remove_child(plate_overlay)
		plate_overlay.free()
		root.remove_child(world)
		world.free()
		return
	await _physics_frames(20)

	# Player distances cover walking right up to the NPC and the edge of the [F] radius.
	var subject_offsets: Array[Vector3] = [Vector3(1.9, 0.0, 2.3), Vector3(-0.9, 0.0, 0.5), Vector3(0.0, 0.0, 2.2), Vector3(4.5, 0.0, -6.5)]
	for off in subject_offsets:
		var subject_pos: Vector3 = pc.global_position + off
		var label: String = "Focus (subject %.1f m away)" % Vector2(off.x, off.z).length()
		pc.enter_interaction_focus(subject_pos, SUBJECT_HEIGHT_M, 38.5)
		_assert(pc.is_interaction_focus_active(), "%s: focus is active after enter" % label)

		# Live blend: monotonic, no pops.
		var prev_pos: Vector3 = cam.global_position
		var prev_blend: float = pc.get_interaction_focus_blend()
		var max_step: float = 0.0
		var monotonic: bool = true
		for _i in range(70):
			await physics_frame
			max_step = maxf(max_step, cam.global_position.distance_to(prev_pos))
			prev_pos = cam.global_position
			var b: float = pc.get_interaction_focus_blend()
			if b < prev_blend - 0.0001:
				monotonic = false
			prev_blend = b
		_assert(monotonic, "%s: blend rises monotonically" % label)
		_assert(pc.get_interaction_focus_blend() > 0.985, "%s: blend settles at the close-up (%.3f)" % [label, pc.get_interaction_focus_blend()])
		_assert(max_step < 0.75, "%s: camera never pops during the pull (max step %.3f m)" % [label, max_step])

		# Hold: SpringArm3D's internal physics pass must not move the camera.
		pc.set_interaction_focus_instant_for_test(true, subject_pos, SUBJECT_HEIGHT_M)
		await _physics_frames(2)
		var held: Transform3D = cam.global_transform
		var worst_drift: float = 0.0
		for _i in range(12):
			await physics_frame
			worst_drift = maxf(worst_drift, _xform_delta(cam.global_transform, held))
		_assert(worst_drift < 0.001, "%s: close-up holds across 12 physics frames (drift %.5f)" % [label, worst_drift])
		_assert(cam.global_position.distance_to(tip.global_position) > 0.6, "%s: camera left the spring tip for the close-up (%.2f m apart)" % [label, cam.global_position.distance_to(tip.global_position)])
		var chest: Vector3 = subject_pos + Vector3(0.0, SUBJECT_HEIGHT_M * 0.72, 0.0)
		var shot_dist: float = cam.global_position.distance_to(chest)
		_assert(shot_dist >= 1.6 and shot_dist <= 3.4, "%s: portrait distance is a medium close-up (%.2f m)" % [label, shot_dist])
		_assert(cam.fov >= 32.0 and cam.fov <= 42.0, "%s: portrait FOV applied (%.2f)" % [label, cam.fov])
		_assert(cam.get_parent() == pc and not cam.top_level, "%s: camera stays a plain child of PlayerController" % label)

		# The player's own body must never render between the lens and the subject: it is either behind
		# the lens, inside the near-plane clear zone, or well off the sight line.
		var head: Vector3 = subject_pos + Vector3(0.0, SUBJECT_HEIGHT_M * 0.92, 0.0)
		var fwd: Vector3 = -cam.global_transform.basis.z
		var body_pt: Vector3 = pc.global_position + Vector3(0.0, 1.1, 0.0)
		var body_depth: float = (body_pt - cam.global_position).dot(fwd)
		var seg: Vector3 = head - cam.global_position
		var t_seg: float = clampf((body_pt - cam.global_position).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
		var body_gap: float = body_pt.distance_to(cam.global_position + seg * t_seg)
		_assert(body_depth + 0.34 <= cam.near or body_gap >= 0.55, "%s: player body never renders in front of the subject (depth %.2f m, near %.2f m, gap %.2f m)" % [label, body_depth, cam.near, body_gap])
		var subj_depth: float = (chest - cam.global_position).dot(fwd)
		_assert(cam.near <= subj_depth - 0.28, "%s: near plane keeps the subject's front intact (near %.2f m, subject %.2f m)" % [label, cam.near, subj_depth])

		_assert_framing(cam, subject_pos, plate_overlay, label)
		_assert_dof_on(cam, chest, label)

		# Exit: tracking, FOV and DOF restored.
		pc.exit_interaction_focus()
		_assert(not pc.is_interaction_focus_active(), "%s: focus inactive after exit" % label)
		var exit_max_step: float = 0.0
		prev_pos = cam.global_position
		for _i in range(90):
			await physics_frame
			exit_max_step = maxf(exit_max_step, cam.global_position.distance_to(prev_pos))
			prev_pos = cam.global_position
		_assert(is_zero_approx(pc.get_interaction_focus_blend()), "%s: blend returns to zero (%.4f)" % [label, pc.get_interaction_focus_blend()])
		_assert(exit_max_step < 0.75, "%s: camera never pops on the way back (max step %.3f m)" % [label, exit_max_step])
		_assert(_xform_delta(cam.global_transform, tip.global_transform) < 0.002, "%s: exit restores spring-tip tracking (delta %.4f)" % [label, _xform_delta(cam.global_transform, tip.global_transform)])
		_assert(absf(cam.fov - PlayerCtrlCls.CAMERA_BASE_FOV) < 0.05, "%s: exit restores base FOV (%.2f)" % [label, cam.fov])
		_assert(is_equal_approx(cam.near, PlayerCtrlCls.CAMERA_NEAR_M), "%s: exit restores the near plane (%.3f)" % [label, cam.near])
		_assert_dof_off(cam, label + " after exit")

	# Instant test toggles behave the same across physics frames.
	var snap_subject: Vector3 = pc.global_position + Vector3(0.0, 0.0, -3.0)
	pc.set_interaction_focus_instant_for_test(true, snap_subject, SUBJECT_HEIGHT_M)
	_assert(is_equal_approx(pc.get_interaction_focus_blend(), 1.0), "Instant enter snaps blend to 1.0")
	await _physics_frames(4)
	_assert_framing(cam, snap_subject, null, "Instant enter")
	pc.set_interaction_focus_instant_for_test(false)
	await _physics_frames(4)
	_assert(_xform_delta(cam.global_transform, tip.global_transform) < 0.002, "Instant exit snaps back onto the spring tip")
	_assert_dof_off(cam, "Instant exit")

	root.remove_child(plate_overlay)
	plate_overlay.free()
	root.remove_child(world)
	world.free()
	await process_frame


# -----------------------------------------------------------------------------
# 3. Dialogue plate in the unified system
# -----------------------------------------------------------------------------

func _collect_labels(node: Node, out: Array[Label]) -> void:
	if node is Label:
		out.append(node as Label)
	for ch in node.get_children():
		_collect_labels(ch, out)


func _label_fits(lbl: Label, role: int) -> bool:
	var shown: String = lbl.text.to_upper() if lbl.uppercase else lbl.text
	return DS.text_size(shown, role).x <= lbl.size.x + 0.5


func _test_dialogue_plate_unified() -> void:
	print("\n[3/4] Dialogue plate: one row component, no portrait, nothing behind the plate, clean copy...")
	var long_dash: String = String.chr(0x2014)
	var profiles: Dictionary = PersonaCatalogCls.get_all_dialogue_profiles()
	_assert(profiles.size() >= 4, "Persona catalog exposes dialogue profiles (%d)" % profiles.size())
	var quest_states: Array[Dictionary] = [
		{},
		{"quest_id": "q_probe", "state": "available", "title": "Kiln Glaze Survey", "short_objective": "Scan Conductive/Acoustic item or trigger Arc Chain", "reward_xp": 120},
		{"quest_id": "q_probe", "state": "active", "title": "Kiln Glaze Survey", "short_objective": "Scan Conductive/Acoustic item or trigger Arc Chain", "reward_xp": 120},
		{"quest_id": "q_probe", "state": "completed", "title": "Kiln Glaze Survey", "reward_xp": 120, "reward_cosmetic_label": "SoHo Kiln Colorway"},
	]
	for vp in RESOLUTIONS:
		var tag: String = "%dx%d" % [int(vp.x), int(vp.y)]
		var dlg := DialogueOverlayCls.new()
		root.add_child(dlg)
		dlg.set_anchors_preset(Control.PRESET_TOP_LEFT)
		dlg.size = vp
		var closed_ids: Array[String] = []
		dlg.dialogue_closed.connect(func(tid: String): closed_ids.append(tid))

		dlg.open_for_npc({"trainer_id": "trainer_maya", "trainer_name": "Maya", "species_name": "Shutterhop", "defeated": true}, quest_states[3], true, false)
		await process_frame
		await process_frame
		var plate: Rect2 = dlg.get_plate_rect()
		_assert(plate.size.x <= 720.0 and plate.size.y <= 242.0, "%s: plate stays compact (%dx%d, never taller than the old stage)" % [tag, int(plate.size.x), int(plate.size.y)])
		_assert(absf(plate.get_center().x - vp.x * 0.5) <= 1.0, "%s: plate is centered (center x %.1f)" % [tag, plate.get_center().x])
		_assert(is_equal_approx(plate.end.y, vp.y - float(DS.MARGIN)), "%s: plate rests one margin above the bottom edge (end y %.1f)" % [tag, plate.end.y])
		_assert(dlg.find_child("NPCPortraitCanvas", true, false) == null, "%s: no 2D portrait repeats the 3D speaker" % tag)
		_assert(dlg.find_child("DialogueScrim", true, false) == null, "%s: no scrim is drawn behind the plate" % tag)
		var drawn_outside: int = 0
		for ch in dlg.get_children():
			var c := ch as Control
			if c == null or not c.visible or c.name == "DialogueClickCatcher":
				continue
			if not plate.grow(float(DS.GRID) + 1.0).encloses(Rect2(dlg.position + c.position, c.size)):
				drawn_outside += 1
		_assert(drawn_outside == 0, "%s: nothing but the plate is drawn (%d stray nodes)" % [tag, drawn_outside])
		var catcher := dlg.find_child("DialogueClickCatcher", true, false) as Control
		_assert(catcher != null and catcher.get_script() == null and catcher.get_child_count() == 0, "%s: the click catcher is a bare Control that draws nothing" % tag)

		var labels: Array[Label] = []
		_collect_labels(dlg, labels)
		var smallest: int = 999
		for lbl in labels:
			smallest = mini(smallest, lbl.get_theme_font_size("font_size"))
		_assert(labels.size() >= 8 and smallest >= 12, "%s: every label meets the 12 px type floor (smallest %d of %d labels)" % [tag, smallest, labels.size()])

		# One option row component, whatever the state.
		var clipped: Array[String] = []
		var foreign_rows: int = 0
		var off_palette: int = 0
		for q_info in quest_states:
			for recruited in [false, true]:
				dlg.open_for_npc({"trainer_id": "trainer_maya", "trainer_name": "Maya", "species_name": "Shutterhop"}, q_info, recruited, false)
				await process_frame
				var rows: Array = dlg.get_choice_buttons()
				if rows.size() != 4:
					foreign_rows += 1
					continue
				for r in rows:
					var row := r as DialogueOverlayCls.ChoiceRow
					if row == null or not is_equal_approx(row.size.y, float(DS.ROW_H)):
						foreign_rows += 1
						continue
					var ink: Color = row._title.get_theme_color("font_color")
					if not (ink.is_equal_approx(DS.INK) or ink.is_equal_approx(DS.INK_2)):
						off_palette += 1
					if row._check.shown != row.is_done:
						off_palette += 1
					if not _label_fits(row._title, DS.Type.LABEL) or not _label_fits(row._tag, DS.Type.CAPTION):
						clipped.append("%s / %s" % [row.get_title(), row.get_tag()])
				var foot: Label = dlg._footer_lbl
				if foot.get_line_count() > DialogueOverlayCls.FOOTER_MAX_LINES or foot.get_visible_line_count() < foot.get_line_count():
					clipped.append("footer: " + dlg.get_footer_text())
		_assert(foreign_rows == 0, "%s: all four options are the one ChoiceRow at row height in every quest and ally state (%d off)" % [tag, foreign_rows])
		_assert(off_palette == 0, "%s: option state is ink plus a check, never a hue (%d off)" % [tag, off_palette])
		_assert(clipped.is_empty(), "%s: no option or footer copy is clipped (%s)" % [tag, ", ".join(clipped)])

		# Keyboard focus is exactly one selected row.
		dlg._move_keyboard_focus(1)
		var selected: int = 0
		for r in dlg.get_choice_buttons():
			if (r as DialogueOverlayCls.ChoiceRow)._selected:
				selected += 1
		_assert(selected == 1 and dlg._focused_choice_idx == 1, "%s: Down moves the single selection to row 2" % tag)

		# Every persona: role fits, and no line reaches the player with a long dash.
		var role_clipped: Array[String] = []
		var dashed: int = 0
		var lines_seen: int = 0
		for pid in profiles.keys():
			var prof: Dictionary = profiles[pid] as Dictionary
			dlg.open_for_npc({"trainer_id": String(pid)}, {}, false, false)
			await process_frame
			if not _label_fits(dlg._speaker_role_lbl, DS.Type.CAPTION):
				role_clipped.append(String(pid))
			for key in prof.keys():
				var val: Variant = prof[key]
				var lines: Array = (val as Array) if val is Array else ([val] if val is String else [])
				for line in lines:
					if not (line is String):
						continue
					dlg.set_dialogue_text(String(line))
					lines_seen += 1
					if dlg.get_dialogue_text().contains(long_dash):
						dashed += 1
		_assert(role_clipped.is_empty(), "%s: every speaker role fits on its line (%s)" % [tag, ", ".join(role_clipped)])
		_assert(lines_seen > 40 and dashed == 0, "%s: no persona line is shown with a long dash (%d of %d)" % [tag, dashed, lines_seen])

		_assert(dlg.trigger_choice_for_test("close") and not dlg.is_open() and closed_ids.size() == 1, "%s: Close hides the plate and reports the speaker once" % tag)
		root.remove_child(dlg)
		dlg.free()
	await process_frame


# -----------------------------------------------------------------------------
# 4. Live flow: [F] on Maya in Washington Square through MainController
# -----------------------------------------------------------------------------

func _test_live_maya_dialogue_flow() -> void:
	print("\n[4/4] Live MainController flow: [F] on Maya in Washington Square...")
	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	_assert(packed != null, "main.tscn loads cleanly")
	if packed == null:
		return
	var main := packed.instantiate() as MainCtrlCls
	root.add_child(main)
	main.set_process_unhandled_input(false)
	if main.progression_store != null:
		main.progression_store.save_path = ""
		main.progression_store.reset_to_defaults(false)
	main.switch_active_city("nyc_manhattan_lower")
	if main.map_intro_screen != null:
		main.map_intro_screen.deactivate(true)
	main.set_ui_screen(MainCtrlCls.SCREEN_PLAY, false)
	await _physics_frames(10)

	var pc: PlayerCtrlCls = main.player
	_assert(pc != null and main.npc_trainers != null and main.npc_dialogue_overlay != null, "MainController mounts player, NPC trainers and dialogue overlay")
	if pc == null or main.npc_trainers == null or main.npc_dialogue_overlay == null:
		root.remove_child(main)
		main.free()
		return
	var cam := pc.get_camera()
	var tip := _spring_tip(pc)
	_assert(tip != null and cam != null and cam.get_parent() == pc, "Live rig: MainCamera under PlayerController, CameraSpringTip under the spring arm")

	var maya: Dictionary = main.npc_trainers.get_trainer_by_id("trainer_maya")
	_assert(not maya.is_empty(), "Maya is spawned in Washington Square")
	var maya_pos: Vector3 = maya.get("pos", Vector3.ZERO) as Vector3
	var ply_pos: Vector3 = maya_pos + Vector3(1.9, 0.0, 2.3)
	var face: float = atan2(maya_pos.x - ply_pos.x, maya_pos.z - ply_pos.z)
	pc.global_position = ply_pos
	pc._facing_yaw = face
	main._relocate_trainer_and_squad(ply_pos, face)
	await _physics_frames(12)

	main._trigger_nearby_npc_interaction()
	_assert(main.npc_dialogue_overlay.is_open(), "[F] opens the dialogue overlay")
	_assert(main.npc_dialogue_overlay.get_current_npc_id() == "trainer_maya", "Dialogue speaker is Maya (got %s)" % main.npc_dialogue_overlay.get_current_npc_id())
	_assert(pc.is_interaction_focus_active(), "[F] starts the interaction focus pull")
	await _physics_frames(48)
	_assert(pc.get_interaction_focus_blend() > 0.985, "Live pull settles on Maya (blend %.3f)" % pc.get_interaction_focus_blend())

	var maya_now: Dictionary = main.npc_trainers.get_trainer_by_id("trainer_maya")
	var maya_live_pos: Vector3 = maya_now.get("pos", maya_pos) as Vector3
	_assert(maya_live_pos.distance_to(maya_pos) < 0.6, "Maya holds her mark while talking (moved %.2f m)" % maya_live_pos.distance_to(maya_pos))
	if cam != null:
		var held: Transform3D = cam.global_transform
		var worst_drift: float = 0.0
		for _i in range(12):
			await physics_frame
			worst_drift = maxf(worst_drift, _xform_delta(cam.global_transform, held))
		_assert(worst_drift < 0.02, "Live close-up holds across 12 physics frames (drift %.5f)" % worst_drift)
		# The live flow must hand the camera Maya's real height, so her real head is what gets framed.
		var maya_h: float = float(main.npc_trainers.get_nearest_interactable_trainer(pc.global_position, 9.0).get("height_m", 0.0))
		_assert(maya_h >= 1.5 and maya_h <= 2.0, "Trainer interact info reports Maya's real height (%.2f m)" % maya_h)
		_assert_framing(cam, maya_live_pos, main.npc_dialogue_overlay, "Maya live", maya_h)
		_assert(absf(cam.global_position.y - (maya_live_pos.y + maya_h * PlayerCtrlCls.FOCUS_LENS_HEIGHT_RATIO)) < 0.05, "Live lens height follows Maya's real height (lens y %.2f, height %.2f)" % [cam.global_position.y, maya_h])
		_assert_dof_on(cam, maya_live_pos + Vector3(0.0, maya_h * 0.72, 0.0), "Maya live")

		# Nothing solid sits between the lens and Maya's face.
		var world_3d := pc.get_world_3d()
		if world_3d != null:
			var head: Vector3 = maya_live_pos + Vector3(0.0, maya_h * 0.92, 0.0)
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, head, 1 | 2)
			q.exclude = [pc.get_rid()]
			var hit: Dictionary = world_3d.direct_space_state.intersect_ray(q)
			_assert(hit.is_empty(), "Live close-up: clear line of sight from lens to Maya's face")

	main.npc_dialogue_overlay.close_dialogue()
	_assert(not pc.is_interaction_focus_active(), "Closing the dialogue exits the interaction focus")
	await _physics_frames(44)
	_assert(is_zero_approx(pc.get_interaction_focus_blend()), "Live exit: blend returns to zero (%.4f)" % pc.get_interaction_focus_blend())
	if cam != null and tip != null:
		_assert(_xform_delta(cam.global_transform, tip.global_transform) < 0.002, "Live exit: camera tracks the spring tip again (delta %.4f)" % _xform_delta(cam.global_transform, tip.global_transform))
		_assert_dof_off(cam, "Live exit")

	root.remove_child(main)
	main.free()
	await process_frame
	await process_frame
