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
##   8. Lumi (unified system): one color for every form and mood in 2D and 3D, the prompt is one system
##      plate, `get_zone_rects()` stays inside the bottom-right budget and 24 px clear of the dock.
##   9. Navigator (TAB): four plates and the open world, every key written on the overlay, no key that
##      is not written, no backdrop, no form picker, Play HUD hidden through the C4 call.
##  10. Trainer tags: no 3D nametag, descriptors for the one 2D marker pass (state, faction, distance,
##      tier), no key hint or symbol in any string, and no tag on the trainer holding the interact cue.
##
## Run via:
##   /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_dialogue_focus_camera.gd

const PlayerCtrlCls = preload("res://combat/player_controller.gd")
const MainCtrlCls = preload("res://scenes/main_controller.gd")
const DialogueOverlayCls = preload("res://ui/npc_dialogue_overlay.gd")
const DS = preload("res://ui/design_system.gd")
const PersonaCatalogCls = preload("res://world/npc_persona_catalog.gd")
const LumiWidgetCls = preload("res://ui/optical_companion_widget.gd")
const Lumi3DCls = preload("res://creatures/optical_companion_3d.gd")
const NavigatorCls = preload("res://ui/director_overlay.gd")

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
	await _test_lumi_one_language()
	await _test_navigator_overlay()
	await _test_raid_framing()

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
	print("\n[1/7] Rig topology, spring-tip tracking, zoom, orbit and occlusion...")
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
	print("\n[2/7] Focus blend, close-up hold across physics frames, framing and DOF...")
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
	print("\n[3/7] Dialogue plate: one row component, no portrait, nothing behind the plate, clean copy...")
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

class FakeBoss extends RefCounted:
	var active: bool = false
	var pos: Vector3 = Vector3.ZERO
	var height_m: float = 12.0
	func is_boss_active() -> bool:
		return active
	func get_boss_world_position() -> Vector3:
		return pos
	func get_boss_height_m() -> float:
		return height_m


func _test_raid_framing() -> void:
	print("\n[6/7] Raid framing: the boss's head stays below the boss header, the player stays in frame...")
	var world := Node3D.new()
	world.name = "RaidFramingWorld"
	root.add_child(world)
	_make_floor(world)
	var pc := PlayerCtrlCls.new()
	pc.name = "RaidFramingPlayer"
	world.add_child(pc)
	pc.global_position = Vector3(0.0, 0.05, 0.0)
	pc.set_controls_active(true)
	var cam := pc.get_camera()
	var tip := _spring_tip(pc)
	await _physics_frames(30)
	var boss := FakeBoss.new()
	pc.set_raid_framing_subject(boss)
	await _physics_frames(30)
	var idle: Dictionary = pc.get_raid_framing_state()
	_assert(not bool(idle["active"]) and is_zero_approx(float(idle["tilt_rad"])) and is_zero_approx(float(idle["fov_add"])) and _xform_delta(cam.global_transform, tip.global_transform) < 0.0005, "with no boss up the camera is the chase camera, untouched")

	var sizes: Array[Vector2] = [Vector2(1280.0, 800.0), Vector2(1720.0, 720.0)]
	var root_size_before: Vector2i = root.size
	var fwd: Vector3 = -cam.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	# The capture suite's fight: a 12 m boss 18 m ahead. Default pitch first, then the look-up
	# pitch a player takes to see the boss, then a boss 9 m ahead.
	var cases: Array = [["default pitch, 18 m", 18.1, 0.0], ["looking up, 18 m", 18.1, 0.27], ["default pitch, 9 m", 9.0, -0.27]]
	for vp in sizes:
		root.size = Vector2i(vp)
		await _physics_frames(4)
		var limit: float = ((DS.hud_zone_rects(vp)["top_center"] as Rect2).end.y + 16.0) / vp.y
		_assert(root.get_visible_rect().size.is_equal_approx(vp), "the viewport is %dx%d for this pass" % [int(vp.x), int(vp.y)])
		for c in cases:
			boss.pos = pc.global_position + fwd * float(c[1])
			boss.pos.y = 0.0
			boss.active = true
			if not is_zero_approx(float(c[2])):
				pc.apply_manual_camera_orbit(0.0, float(c[2]))
			await _physics_frames(110)
			var head_world: Vector3 = boss.pos + Vector3(0.0, boss.height_m, 0.0)
			var st: Dictionary = pc.get_raid_framing_state()
			var head_scr: Vector3 = _project(cam, head_world, vp)
			var feet_scr: Vector3 = _project(cam, pc.global_position, vp)
			var crown_scr: Vector3 = _project(cam, pc.global_position + Vector3(0.0, 1.7, 0.0), vp)
			var tag: String = "%s at %dx%d" % [String(c[0]), int(vp.x), int(vp.y)]
			_assert(head_scr.z > 0.0 and head_scr.y >= limit and head_scr.y < 0.6, "%s: the boss's head projects below the header plus 16 px (%.0f px, limit %.0f px)" % [tag, head_scr.y * vp.y, limit * vp.y])
			_assert(feet_scr.z > 0.0 and feet_scr.y <= 0.97 and crown_scr.y > limit and feet_scr.x > 0.1 and feet_scr.x < 0.9, "%s: the player stays in frame (feet at %.0f%%, head at %.0f%%)" % [tag, feet_scr.y * 100.0, crown_scr.y * 100.0])
			_assert(bool(st["active"]) and float(st["tilt_rad"]) > 0.0 and float(st["head_limit_frac"]) >= limit and cam.fov <= PlayerCtrlCls.RAID_FOV_MAX + 0.5, "%s: the camera looks up %.1f degrees with a %.1f degree lens" % [tag, rad_to_deg(float(st["tilt_rad"])), cam.fov])

		# A boss at the player's shoulder cannot be framed: the player still never leaves the frame.
		boss.pos = pc.global_position + fwd * 3.0
		boss.pos.y = 0.0
		await _physics_frames(110)
		var feet_close: Vector3 = _project(cam, pc.global_position, vp)
		_assert(feet_close.z > 0.0 and feet_close.y <= 0.97, "boss 3 m ahead at %dx%d: the player keeps the frame (feet at %.0f%%)" % [int(vp.x), int(vp.y), feet_close.y * 100.0])
	root.size = root_size_before

	boss.active = false
	await _physics_frames(150)
	var after: Dictionary = pc.get_raid_framing_state()
	_assert(not bool(after["active"]) and is_zero_approx(float(after["tilt_rad"])) and is_zero_approx(float(after["fov_add"])) and is_zero_approx(float(after["arm_add_m"])) and _xform_delta(cam.global_transform, tip.global_transform) < 0.0005 and absf(cam.fov - PlayerCtrlCls.CAMERA_BASE_FOV) < 0.2, "when the boss falls the camera returns to the chase camera and the base lens")
	pc.set_raid_framing_subject(null)
	root.remove_child(world)
	world.free()


class FakeHudOwner extends Node:
	## Stands in for MainController: records the C4 call.
	var calls: Array = []

	func set_play_hud_visible(shown: bool, reason: StringName = &"overlay") -> void:
		calls.append("%s:%s" % [str(shown), String(reason)])


func _test_lumi_one_language() -> void:
	print("\n[4/7] Lumi: one color in 2D and 3D, one prompt plate, zone rects inside the budget...")
	var one_color: bool = true
	for mood in LumiWidgetCls.MOOD_PALETTES.keys():
		var pal: Dictionary = LumiWidgetCls.MOOD_PALETTES[mood]
		one_color = one_color and (pal["mid"] as Color).is_equal_approx(DS.SIGNAL) and (pal["rim"] as Color).is_equal_approx(DS.SIGNAL)
	_assert(one_color and LumiWidgetCls.MOOD_PALETTES.size() == 10, "Lumi 2D: every mood is the one signal color (10 moods)")

	for vp in RESOLUTIONS:
		var tag: String = "%dx%d" % [int(vp.x), int(vp.y)]
		var budget: Dictionary = DS.hud_zone_rects(vp)
		var zone: Rect2 = budget["bottom_right"]
		var dock_zone: Rect2 = budget["bottom_center"]
		for slot_px in [78.0, float(DS.LUMI_SIZE)]:
			var holder := Control.new()
			holder.set_anchors_preset(Control.PRESET_TOP_LEFT)
			holder.size = vp
			root.add_child(holder)
			var lumi := LumiWidgetCls.new()
			holder.add_child(lumi)
			lumi.position = zone.end - Vector2(slot_px, slot_px)
			lumi.size = Vector2(slot_px, slot_px)
			lumi.set_prompt({"text": "Hongdae busker stage is humming with resonance. Open the navigator to track it.", "keycap": "TAB"})
			await process_frame
			await process_frame
			var rects: Dictionary = lumi.get_zone_rects()
			var keys_ok: bool = rects.size() == 6
			for k in ["top_left", "top_center", "bottom_left", "bottom_center", "bottom_right", "world"]:
				keys_ok = keys_ok and rects.has(k) and typeof(rects[k]) == TYPE_ARRAY
			_assert(keys_ok, "%s slot %d: get_zone_rects() reports the six C2 keys as arrays" % [tag, int(slot_px)])
			var mine: Array = rects.get("bottom_right", [])
			_assert(mine.size() == 2, "%s slot %d: Lumi plus exactly one prompt plate (%d rects)" % [tag, int(slot_px), mine.size()])
			var body: Rect2 = lumi.get_lumi_rect()
			var prompt: Rect2 = lumi.get_prompt_rect()
			_assert(body.size.is_equal_approx(Vector2(DS.LUMI_SIZE, DS.LUMI_SIZE)), "%s slot %d: Lumi is LUMI_SIZE square (%s)" % [tag, int(slot_px), str(body.size)])
			_assert(prompt.size.x <= 280.5 and prompt.size.y <= DS.PROMPT_MAX.y + 0.5, "%s slot %d: prompt plate within 280 x 72 (%s)" % [tag, int(slot_px), str(prompt.size)])
			_assert(zone.grow(0.5).encloses(body) and zone.grow(0.5).encloses(prompt), "%s slot %d: Lumi and her prompt stay inside the bottom-right budget" % [tag, int(slot_px)])
			_assert(not prompt.intersects(body) and prompt.end.x <= body.position.x, "%s slot %d: the prompt sits left of Lumi without touching her" % [tag, int(slot_px)])
			_assert(prompt.position.x - dock_zone.end.x >= 24.0, "%s slot %d: at least 24 px between the dock budget and Lumi's zone (%.0f)" % [tag, int(slot_px), prompt.position.x - dock_zone.end.x])
			var prompt_plate := lumi.find_child("LumiPromptPlate", true, false)
			_assert(prompt_plate is DS.DSPromptPlate, "%s slot %d: the prompt is the system prompt plate" % [tag, int(slot_px)])
			var labels: Array[Label] = []
			_collect_labels(lumi, labels)
			var clipped: int = 0
			for lbl in labels:
				if lbl.get_line_count() > lbl.get_visible_line_count() and lbl.max_lines_visible < 0:
					clipped += 1
			_assert(clipped == 0 and not lumi.is_processing(), "%s slot %d: no clipped prompt text and no per-frame processing" % [tag, int(slot_px)])
			lumi.set_prompt({})
			_assert((lumi.get_zone_rects()["bottom_right"] as Array).size() == 1 and not lumi.has_prompt(), "%s slot %d: an empty prompt clears the plate" % [tag, int(slot_px)])
			lumi.visible = false
			_assert((lumi.get_zone_rects()["bottom_right"] as Array).is_empty(), "%s slot %d: a hidden companion reports no rects" % [tag, int(slot_px)])
			root.remove_child(holder)
			holder.free()

	var world := Node3D.new()
	root.add_child(world)
	var lumi3d := Lumi3DCls.new()
	world.add_child(lumi3d)
	var body_mat := (lumi3d.find_child("LumiShell", true, false) as MeshInstance3D).material_override as StandardMaterial3D
	var eye_mat := (lumi3d.find_child("LumiEyeL", true, false) as MeshInstance3D).material_override as StandardMaterial3D
	var crest := lumi3d.find_child("LumiCrest", true, false) as MeshInstance3D
	var same_color: bool = true
	var crests: int = 0
	for form in LumiWidgetCls.FORM_ORDER:
		lumi3d.set_form(form)
		for mood in LumiWidgetCls.MOOD_LABELS.keys():
			lumi3d.set_mood(String(mood))
			same_color = same_color and body_mat.albedo_color.is_equal_approx(DS.SIGNAL) and body_mat.emission.is_equal_approx(DS.SIGNAL)
		if crest.mesh != null and crest.visible:
			crests += 1
	_assert(same_color, "Lumi 3D: the body is the signal color for every form and mood")
	_assert(eye_mat.albedo_color.is_equal_approx(DS.INK_ON_SIGNAL), "Lumi 3D: eyes are the same ink the 2D widget draws")
	_assert(crests == LumiWidgetCls.FORM_ORDER.size() - 1, "Lumi 3D: forms differ only by a crest (%d of 5 forms carry one)" % crests)
	_assert(lumi3d.find_child("LumiOutline", true, false) != null and lumi3d.find_child("LumiHaloRing", true, false) == null, "Lumi 3D: one outline hull, no halo ring")
	_assert(lumi3d.count_raw_primitives() == 0, "Lumi 3D: zero raw primitives")
	root.remove_child(world)
	world.free()


func _nav_context() -> Dictionary:
	var dash: String = String.chr(0x2014)
	var blueprints: Array = []
	for nm in ["Kilnmug", "Voltcoil", "Plushdamper", "Lumenfacet", "Crustspring"]:
		blueprints.append({"display_name": nm, "taxonomy": {"dominant_material": "ceramic_mineral"}})
	return {
		"active_city_id": "nyc_manhattan_lower",
		"time_of_day": "noon",
		"tracked_waypoint": {"title": "Thermal Vessel Field Study", "active": true},
		"raid_activity": {"title": "BOILER HYDRANT %s KAIJU" % dash, "subtitle": "x", "is_active": false, "world_pos": Vector3(0.0, 0.0, -4.0)},
		"battle_courts": [
			{"trainer_id": "trainer_maya", "squad_size": 2, "name": "MAYA · SHUTTERHOP"},
			{"trainer_id": "trainer_devon", "squad_size": 2, "name": "DEVON · LACELOPE"},
			{"trainer_id": "trainer_marcus", "squad_size": 3, "name": "MARCUS · PLUSHDAMPER"},
		],
		"quests": [{"quest_id": "q_probe", "title": "Thermal Vessel Field Study", "world_pos": Vector3(-6.0, 0.0, 6.0)}],
		"blueprints": blueprints,
		"active_roster_idx": 0,
		"resonance_xp": 120,
	}


func _test_navigator_overlay() -> void:
	print("\n[5/7] Navigator: four plates on the open world, every key written, HUD hidden through C4...")
	var long_dash: String = String.chr(0x2014)
	for vp in RESOLUTIONS:
		var tag: String = "%dx%d" % [int(vp.x), int(vp.y)]
		var owner_node := FakeHudOwner.new()
		root.add_child(owner_node)
		var nav := NavigatorCls.new()
		owner_node.add_child(nav)
		nav.set_anchors_preset(Control.PRESET_TOP_LEFT)
		nav.size = vp
		var fired: Dictionary = {}
		var count := func(key: String): fired[key] = int(fired.get(key, 0)) + 1
		nav.close_requested.connect(count.bind("close"))
		nav.open_world_map_requested.connect(count.bind("M"))
		nav.open_scan_studio_requested.connect(count.bind("C"))
		nav.open_studio_requested.connect(func(_i: int): count.call("I"))
		nav.open_species_atlas_requested.connect(count.bind("K"))
		nav.open_trainer_creator_requested.connect(count.bind("L"))
		nav.open_photo_mode_requested.connect(count.bind("P"))
		nav.cycle_time_of_day_requested.connect(count.bind("T"))
		nav.clear_tracking_requested.connect(count.bind("X"))
		nav.deploy_kaiju_raid_requested.connect(count.bind("raid"))
		nav.companion_form_changed.connect(func(_f: String): count.call("form"))
		var duels: Array[String] = []
		nav.deploy_court_duel_requested.connect(func(tid: String, sz: int): duels.append("%s:%d" % [tid, sz]))

		nav.open_director(_nav_context(), "activities")
		await process_frame
		await process_frame
		_assert(nav.is_open() and owner_node.calls == ["false:nav"], "%s: opening hides the Play HUD through the C4 call (%s)" % [tag, str(owner_node.calls)])
		_assert(not nav.is_processing(), "%s: the navigator runs nothing per frame" % tag)

		# Structure: four plates, nothing behind them, no legacy pieces.
		var kids: Array[String] = []
		for ch in nav.get_children():
			kids.append(String(ch.name))
		_assert(kids == ["NavHeader", "NavListPlate", "NavCommandPlate", "NavLumi"], "%s: the overlay is header, list, commands and Lumi, nothing else (%s)" % [tag, str(kids)])
		var plates: Dictionary = nav.get_plate_rects()
		var screen := Rect2(Vector2.ZERO, vp)
		var covered: float = 0.0
		var inside: bool = true
		for k in plates.keys():
			var r: Rect2 = plates[k]
			covered += r.get_area()
			inside = inside and screen.grow(-float(DS.MARGIN) + 0.5).encloses(r)
		_assert(inside, "%s: every plate keeps the screen margin" % tag)
		_assert(covered / screen.get_area() <= 0.40, "%s: plates cover %.0f%% of the screen, the rest is the world" % [tag, 100.0 * covered / screen.get_area()])
		var open_world := Rect2(vp.x * 0.36, vp.y * 0.16, vp.x * 0.28, vp.y * 0.68)
		var blocked: bool = false
		for k in plates.keys():
			blocked = blocked or (plates[k] as Rect2).intersects(open_world)
		_assert(not blocked, "%s: the center of the screen is clear of every plate" % tag)
		_assert(not (plates["list"] as Rect2).intersects(plates["commands"] as Rect2) and not (plates["commands"] as Rect2).intersects(plates["prompt"] as Rect2) and not (plates["list"] as Rect2).intersects(plates["prompt"] as Rect2), "%s: list, commands and prompt do not overlap" % tag)

		# Lumi is the HUD widget with one prompt plate, inside the bottom-right budget. No form picker.
		var lumi: LumiWidgetCls = nav.get_companion_widget()
		var zone: Rect2 = DS.hud_zone_rects(vp)["bottom_right"]
		_assert(lumi != null and lumi.has_prompt() and zone.grow(0.5).encloses(lumi.get_lumi_rect()) and zone.grow(0.5).encloses(lumi.get_prompt_rect()), "%s: Lumi and her prompt sit in the bottom-right budget" % tag)
		_assert(not lumi.interactive, "%s: Lumi is not a form picker in the navigator" % tag)

		# Copy: type floor, no long dash, no bracket hints, nothing clipped.
		var labels: Array[Label] = []
		_collect_labels(nav, labels)
		var smallest: int = 999
		var bad_copy: Array[String] = []
		for lbl in labels:
			if not lbl.is_visible_in_tree():
				continue
			smallest = mini(smallest, lbl.get_theme_font_size("font_size"))
			if lbl.text.contains(long_dash) or lbl.text.contains("[") or lbl.text.contains("]"):
				bad_copy.append(lbl.text)
		_assert(smallest >= 12, "%s: every label meets the 12 px type floor (smallest %d)" % [tag, smallest])
		_assert(bad_copy.is_empty(), "%s: no long dash and no bracket text in any label (%s)" % [tag, str(bad_copy)])

		# Commands: all eight, each with a key, each once, each wired.
		var commands: Array = nav.get_command_rows()
		var keys: Array[String] = []
		var titles: Array[String] = []
		var cmd_clipped: int = 0
		for row in commands:
			if not keys.has(row.hotkey):
				keys.append(row.hotkey)
			if not titles.has(row.get_title()):
				titles.append(row.get_title())
			if row.is_title_clipped() or int(row.custom_minimum_size.y) != DS.ROW_H:
				cmd_clipped += 1
		_assert(commands.size() == 8 and keys.size() == 8 and titles.size() == 8 and not keys.has(""), "%s: eight commands, each written once with its own key (%s)" % [tag, str(keys)])
		_assert(cmd_clipped == 0, "%s: command rows are the list row height with unclipped names" % tag)
		_assert(titles.has("Trainer Look") and titles.has("Photo Mode") and titles.has("World Atlas"), "%s: Trainer Look, Photo Mode and World Atlas are commands with keys" % tag)

		# List rows: numbered in order, one selected, names fit.
		var rows: Array = nav.get_list_rows()
		var numbered_ok: bool = rows.size() >= 7
		var row_clipped: int = 0
		var selected: int = 0
		for i in range(rows.size()):
			var want_key: String = str(i + 1) if i < rows.size() - 1 else "X"
			numbered_ok = numbered_ok and rows[i].hotkey == want_key
			if rows[i].is_title_clipped():
				row_clipped += 1
			if rows[i]._selected:
				selected += 1
		_assert(numbered_ok, "%s: activity rows carry keys 1 to %d in order and Clear waypoint carries X" % [tag, rows.size() - 1])
		_assert(row_clipped == 0 and selected == 1, "%s: no clipped activity name and exactly one selected row" % tag)
		var hotkeys: Dictionary = nav.get_hotkeys()
		_assert(hotkeys.has("TAB") and hotkeys.has("Q") and hotkeys.has("E") and hotkeys.has("ENTER") and hotkeys.size() == 7 + 8 + rows.size(), "%s: the key list is the written keys and nothing else (%d)" % [tag, hotkeys.size()])
		_assert(not nav.handle_key(KEY_Z) and not nav.handle_key(KEY_G) and nav.is_open(), "%s: a key that is not written does nothing" % tag)

		# Keys do what their row says.
		nav.handle_key(KEY_DOWN)
		_assert(rows[1]._selected and not rows[0]._selected, "%s: Down moves the selection" % tag)
		nav.handle_key(KEY_T)
		_assert(int(fired.get("T", 0)) == 1 and nav.is_open(), "%s: T cycles the time of day and keeps the navigator open" % tag)
		nav.handle_key(KEY_X)
		await process_frame
		_assert(int(fired.get("X", 0)) == 1 and nav.get_list_rows().size() == rows.size() - 1, "%s: X clears the waypoint and its row leaves the list" % tag)
		nav.handle_key(KEY_E)
		_assert(nav.get_active_tab() == "squad" and nav.get_list_rows().size() == 5, "%s: E moves to Squad with one row per Scanmon" % tag)
		nav.handle_key(KEY_Q)
		nav.handle_key(KEY_Q)
		_assert(nav.get_active_tab() == "social", "%s: Q wraps around to Fireteam" % tag)
		nav.handle_key(KEY_E)
		nav.handle_key(KEY_R)
		await process_frame
		var lobby: Control = nav.get_fireteam_panel()
		_assert(nav.get_active_tab() == "social" and lobby != null and lobby.is_visible_in_tree(), "%s: R opens the Fireteam tab with the embedded lobby" % tag)
		var list_now: Rect2 = nav.get_plate_rects()["list"]
		var fire_plates: Dictionary = nav.get_plate_rects()
		_assert(not fire_plates.has("commands") and not (nav.find_child("NavCommandPlate", true, false) as Control).visible and not list_now.intersects(fire_plates["prompt"] as Rect2), "%s: on Fireteam the command plate steps aside and the lobby stops above Lumi's prompt" % tag)
		var fire_plate := nav.find_child("NavListPlate", true, false) as Control
		var lobby_panel := nav.get_fireteam_panel().find_child("FireteamPanel", true, false) as Control
		_assert(is_zero_approx(fire_plate.self_modulate.a) and lobby_panel != null and lobby_panel.is_visible_in_tree() and absf(lobby_panel.get_global_rect().position.x - (nav.find_child("NavHeader", true, false) as Control).get_global_rect().position.x) <= 2.0 and list_now.grow(1.0).encloses(lobby_panel.get_global_rect()), "%s: on Fireteam the lobby panel is the only frame and lines up with the header's left edge (x %.0f)" % [tag, lobby_panel.get_global_rect().position.x])
		_assert(not nav.handle_key(KEY_M) and not nav.get_hotkeys().has("M") and nav.is_open() and int(fired.get("M", 0)) == 0, "%s: on Fireteam a command key that is not on screen does nothing" % tag)
		var fire_area: float = 0.0
		for k in fire_plates.keys():
			fire_area += (fire_plates[k] as Rect2).get_area()
		_assert(fire_area / screen.get_area() <= 0.62 and list_now.end.x <= vp.x - float(DS.MARGIN) - 280.0, "%s: Fireteam leaves the right side of the world open (%.0f%% covered, plate ends at %.0f)" % [tag, 100.0 * fire_area / screen.get_area(), list_now.end.x])
		nav.set_active_tab("activities")
		_assert(nav.get_plate_rects().has("commands") and nav.get_hotkeys().has("M") and is_equal_approx(fire_plate.self_modulate.a, 1.0), "%s: the command plate, its keys and the list plate's frame return on the other tabs" % tag)
		nav.set_active_tab("activities")
		for combo in [[KEY_M, "M"], [KEY_C, "C"], [KEY_I, "I"], [KEY_K, "K"], [KEY_L, "L"], [KEY_P, "P"]]:
			nav.open_director(_nav_context(), "activities")
			nav.handle_key(combo[0])
			_assert(int(fired.get(String(combo[1]), 0)) == 1 and not nav.is_open(), "%s: %s runs its command and closes the navigator" % [tag, String(combo[1])])
		nav.open_director(_nav_context(), "activities")
		nav.handle_key(KEY_5)
		_assert(duels == ["trainer_marcus:3"] and not nav.is_open(), "%s: 5 deploys the court on row 5 (%s)" % [tag, str(duels)])
		nav.open_director(_nav_context(), "activities")
		nav.handle_key(KEY_ENTER)
		_assert(int(fired.get("raid", 0)) == 1 and not nav.is_open(), "%s: Enter runs the selected row" % tag)
		nav.open_director(_nav_context(), "activities")
		owner_node.calls.clear()
		fired["close"] = 0
		nav.handle_key(KEY_TAB)
		_assert(not nav.is_open() and int(fired["close"]) == 1 and owner_node.calls == ["true:nav"], "%s: TAB closes once and gives the Play HUD back (%s)" % [tag, str(owner_node.calls)])
		_assert(int(fired.get("form", 0)) == 0, "%s: nothing in the navigator changes Lumi's form" % tag)

		root.remove_child(owner_node)
		owner_node.free()
		await process_frame


func _assert_trainer_tags(trainers: Node, observer: Vector3) -> void:
	## Trainers draw no tag in 3D. They hand name, state and distance to the one 2D marker pass.
	await process_frame
	await process_frame
	var plain: Array[Dictionary] = trainers.get_world_label_descriptors()
	var near: Array[Dictionary] = trainers.get_world_label_descriptors(observer)
	_assert(plain.size() >= 3, "Trainer tags: every visible trainer is offered to the 2D marker pass (%d)" % plain.size())
	var shape_ok: bool = true
	var copy_ok: bool = true
	for d in plain:
		for key in ["id", "kind", "name", "species", "title", "state", "faction", "world_pos", "height_m"]:
			shape_ok = shape_ok and d.has(key)
		shape_ok = shape_ok and String(d.get("kind", "")) == "trainer" and ["idle", "dueling", "defeated", "ally"].has(String(d.get("state", "")))
		var title: String = String(d.get("title", ""))
		copy_ok = copy_ok and title == title.strip_edges() and not title.contains("[") and title.unicode_at(0) < 0x2000 and not d.has("prompt_text") and not d.has("color")
	_assert(shape_ok, "Trainer tags: each descriptor names kind, name, species, state, faction, position and height")
	_assert(copy_ok, "Trainer tags: titles carry no key hint, no symbol and no color of their own")
	var sorted_ok: bool = not near.is_empty()
	var last: float = -1.0
	for d in near:
		var dist: float = float(d.get("distance_m", -1.0))
		sorted_ok = sorted_ok and dist >= last and dist <= DS.TAG_RANGE_FAR and int(d.get("tier", -1)) == DS.tag_tier_for(dist)
		last = dist
	_assert(sorted_ok, "Trainer tags: with an observer they come nearest first with the spec tier, none past %d m" % int(DS.TAG_RANGE_FAR))
	_assert(trainers.get_world_label_descriptors(observer + Vector3(0.0, 0.0, 900.0)).is_empty(), "Trainer tags: nothing is offered from beyond the far range")
	var hidden_3d: bool = true
	for tr in trainers.trainers:
		for key in ["nametag_backdrop", "nametag_main", "nametag_accent"]:
			var n: Node3D = tr.get(key, null)
			hidden_3d = hidden_3d and (n == null or not n.visible)
	_assert(hidden_3d, "Trainer tags: no trainer draws a nametag in 3D")
	var cue: Dictionary = trainers.get_nearest_interactable_trainer(observer)
	var cue_id: String = String(cue.get("trainer_id", ""))
	var cue_prompt: String = String(cue.get("prompt_text", ""))
	_assert(cue_id == "trainer_maya" and String(cue.get("action_key", "")) == "F" and not cue_prompt.contains("[") and cue_prompt.begins_with(String(cue.get("action_verb", "?"))), "Interact cue: key and verb are fields, the words carry no bracket hint ('%s')" % cue_prompt)
	var still_tagged: bool = false
	for d in trainers.get_world_label_descriptors(observer):
		still_tagged = still_tagged or String(d.get("id", "")) == cue_id
	_assert(not still_tagged, "C3: the trainer holding the interact cue offers no nametag in the same frame")


func _test_live_maya_dialogue_flow() -> void:
	print("\n[7/7] Live MainController flow: [F] on Maya in Washington Square...")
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
	await _assert_trainer_tags(main.npc_trainers, ply_pos)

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
