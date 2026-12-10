class_name PlayerController
extends CharacterBody3D
## Third-Person AAA Action Creature Controller (3-Hit Combo Chain + Perfect Dodge Counter +
## Lock-On Targeting + 4-Slot Tier A Integer Ability DAG + Pet + Hot-Switch).
## Mounts live Pipeline 3B creatures, drives spring-damped non-fighting camera orbit with
## heroic dual-framing Lock-On & FOV kicks, executes real `ability_dag.v1` JSON via Tier A
## integer `AbilityDAGExecutor`, and dispatches physical channel stimuli into ReactionGraph.

const DS = preload("res://ui/design_system.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const DAGExecutor = preload("res://sim_core/ability_dag_executor.gd")
const LocomotionProfileCls = preload("res://creatures/creature_locomotion_profile.gd")

# Preserved existing signals (100% backward-compatible with MainController & bench_headless.gd)
signal ability_dispatched(origin: Vector3, forward: Vector3, channel: String, magnitude_milli: int, range_m: float, radius_m: float, label: String)
signal ability_dag_executed(execution_dict: Dictionary)
signal ability_windup_started(slot: String, display_name: String, windup_ticks: int, primary_channel: String)
signal core_2_ability_swapped(new_ability_dict: Dictionary)
signal perfect_dodge_triggered(world_pos: Vector3)
signal creature_switched(blueprint: Dictionary)
signal creature_petted(display_name: String, quirk: String)
signal stats_changed(coherence: float, coherence_max: float, poise: float, poise_max: float)
signal inspect_toggled(is_inspecting: bool)

# AAA Action Combat signals (Lane W3-7)
signal combo_hit_landed(combo_step: int, is_counter: bool, world_pos: Vector3)
signal perfect_dodge_slowmo_requested(duration_s: float, time_scale: float)
signal counter_window_changed(active: bool, time_remaining: float)
signal lock_on_changed(target_node: Node3D, locked: bool)
signal dash_started(world_pos: Vector3, dash_dir: Vector3, is_perfect_dodge: bool)
signal dash_slam_landed(world_pos: Vector3, radius_m: float, dash_kind: String)
signal jump_started(world_pos: Vector3)
signal stamina_changed(current: float, max_val: float, is_sprinting: bool, exhausted: bool)
signal trainer_command_input(command_kind: String)
signal squad_slot_hotkey_pressed(slot_idx: int)

# Expanded world bounds for 4-District Manhattan (West Village -> Wash Sq -> Astor Place -> N. SoHo) & Tokyo
const NYC_MIN_X: float = -384.0
const NYC_MAX_X: float = 384.0
const NYC_MIN_Z: float = -132.0
const NYC_MAX_Z: float = 384.0

# AAA Action Combat feel tuning constants
const COMBO_RESET_WINDOW_S: float = 1.15
const COUNTER_WINDOW_S: float = 2.2
const PERFECT_DODGE_SLOWMO_DURATION_S: float = 0.34
const PERFECT_DODGE_SLOWMO_SCALE: float = 0.32
const PERFECT_DODGE_INCOMING_WINDOW_S: float = 0.30
const SOFT_ASSIST_RANGE_M: float = 11.0
const INPUT_BUFFER_WINDOW_S: float = 0.22
const CAMERA_BASE_FOV: float = 52.0
const CAMERA_SPRINT_FOV: float = 55.5
const CAMERA_PERFECT_DODGE_FOV: float = 58.0

# Dialogue interaction focus: portrait close-up shot and depth-of-field tuning
const FOCUS_PORTRAIT_FOV: float = 38.5
# Raid framing: while a boss encounter runs, the camera looks up (and widens if it must) until the
# boss's head sits below the boss header, and never so far that the player leaves the frame.
const RAID_HEAD_CLEAR_PX: float = 16.0
const RAID_HEAD_PAD_PX: float = 10.0
const RAID_FEET_MAX_FRAC: float = 0.93
const RAID_FOV_MAX: float = 72.0
const RAID_BLEND_RATE: float = 6.0
const RAID_POLL_TICKS: int = 15
const RAID_PULL_BACK_FROM_M: float = 16.0
const RAID_PULL_BACK_M: float = 4.0
const FOCUS_SHOT_DISTANCE_M: float = 2.45
const FOCUS_SHOT_MIN_DISTANCE_M: float = 1.7
const FOCUS_LOOK_HEIGHT_RATIO: float = 0.72
const FOCUS_LENS_HEIGHT_RATIO: float = 0.80
const FOCUS_SWING_RAD: float = 0.14
const FOCUS_PATH_CLEARANCE_M: float = 0.95
const FOCUS_CLEAR_PAD_MAX_M: float = 0.62
const FOCUS_CLEAR_PAD_MIN_M: float = 0.30
const FOCUS_PLAYER_BODY_RADIUS_M: float = 0.36
const CAMERA_NEAR_M: float = 0.05
const FOCUS_FILL_ENERGY: float = 0.85
const FOCUS_FILL_CONE_DEG: float = 24.0
const FOCUS_FILL_COLOR: Color = Color(1.0, 0.965, 0.91)
const FOCUS_PULL_IN_S: float = 0.6
const FOCUS_PULL_OUT_S: float = 0.5
const FOCUS_DOF_FAR_PAD_M: float = 0.6
const FOCUS_DOF_FAR_TRANSITION_M: float = 3.2
const FOCUS_DOF_NEAR_PAD_M: float = 0.9
const FOCUS_DOF_NEAR_TRANSITION_M: float = 0.7
const FOCUS_DOF_AMOUNT: float = 0.14

# Responsive Traversal Physics: Space = Jump, Shift = Sprint (+ Tap Evade) w/ Stamina Meter
const JUMP_VELOCITY: float = 7.6
const GRAVITY_RISE: float = 21.0
const GRAVITY_FALL: float = 26.5
const COYOTE_TIME_S: float = 0.11
const JUMP_BUFFER_S: float = 0.12
const SPRINT_SPEED_MULT: float = 1.56
const STAMINA_MAX_DEFAULT: float = 100.0
const STAMINA_SPRINT_DRAIN_PER_S: float = 22.0
const STAMINA_DODGE_COST: float = 18.0
const STAMINA_REGEN_PER_S: float = 30.0
const STAMINA_REGEN_DELAY_S: float = 0.55
const STAMINA_EXHAUST_RECOVERY_THRESHOLD: float = 25.0

# AAA Third-Person Camera Constants (BDO / Genshin / ZZZ Multi-Input)
const CAM_ZOOM_MIN_M: float = 3.4
const CAM_ZOOM_MAX_M: float = 11.5
const CAM_ZOOM_DEFAULT_M: float = 6.4
const CAM_PITCH_MIN_RAD: float = -1.05
const CAM_PITCH_MAX_RAD: float = -0.06
const CAM_AUTO_FOLLOW_PAUSE_S: float = 1.2
const CAM_AUTO_FOLLOW_RATE: float = 2.35
const CAM_ARROW_YAW_SPEED: float = 2.25
const CAM_ARROW_PITCH_SPEED: float = 1.55
const CAM_GAMEPAD_DEADZONE: float = 0.15
const CAM_GAMEPAD_YAW_SPEED: float = 2.65
const CAM_GAMEPAD_PITCH_SPEED: float = 1.85
const CAM_TRACKPAD_PAN_X: float = 0.0085
const CAM_TRACKPAD_PAN_Y: float = 0.0068
const CAM_WHEEL_ZOOM_STEP: float = 0.65

var golden_blueprints: Array = []
var active_index: int = 0
var active_blueprint: Dictionary = {}
var rig_driver: RigDriver = null
var dag_executor: DAGExecutor = DAGExecutor.new()
var locomotion_profile: RefCounted = null
var external_slow_mult: float = 1.0
var _brace_timer: float = 0.0
var _dash_duration_active: float = 0.24
var _dash_arc_active_h: float = 0.0
var _dash_pending_slam_r: float = 0.0
var _dash_active_kind: String = "spring_vault"
var _visual_bank_roll: float = 0.0
var _court_clamp_active: bool = false
var _court_center: Vector3 = Vector3.ZERO
var _court_radius_m: float = 11.5
var theme_rim_tint: Color = Color(0.812, 0.902, 1.0)
var camera_trauma_scale: float = 0.65

# Dynamic world clamp bounds (defaults to 4-district Manhattan bounds)
var _world_min_x: float = NYC_MIN_X
var _world_max_x: float = NYC_MAX_X
var _world_min_z: float = NYC_MIN_Z
var _world_max_z: float = NYC_MAX_Z

# Live Tier A integer context flags (set by orchestrator or dynamic provider callback)
var combat_context_flags: int = 0
var _context_flags_provider: Callable = Callable()

# Combat stats from blueprint.combat_budget.stats
var coherence_max: float = 75.0
var coherence: float = 75.0
var poise_max: float = 74.0
var poise: float = 74.0
var move_speed: float = 6.2

# Cooldowns (seconds - ability slots strictly synced from Tier A integer AbilityDAGExecutor ticks)
var cd_strike: float = 0.0
var cd_dash: float = 0.0
var cd_ab1: float = 0.0
var cd_core_2: float = 0.0
var cd_ab2: float = 0.0

# 3-Hit Kinetic Combo Chain & Input Buffer state
var _combo_step: int = 0
var _pending_combo_step: int = 0
var _pending_is_counter: bool = false
var _combo_reset_timer: float = 0.0
var _buffered_slot: String = ""
var _buffered_flags: int = -1
var _buffer_timer: float = 0.0
var _spin_accent_timer: float = 0.0
var _spin_accent_duration: float = 0.22
var _spin_accent_dir: float = 1.0

# Perfect Dodge "Witch Time" & Counter-Shatter Window state
var _counter_ready_timer: float = 0.0
var _perfect_dodge_guard_cd: float = 0.0
var _incoming_threat_active: bool = false
var _incoming_threat_origin: Vector3 = Vector3.ZERO
var _incoming_threat_radius: float = 2.5
var _incoming_threat_timer: float = 0.0

# Tactile Lock-On & Soft Target Assist state
var _lock_on_target: Node3D = null
var _soft_target: Node3D = null
var _is_locked_on: bool = false

# Dodge dash & Ability / Combo Lunge motion state
var _dash_timer: float = 0.0
var _dash_speed: float = 15.0
var _dash_dir: Vector3 = Vector3.FORWARD
var _dash_is_dodge_iframe: bool = false

# Jump, Shift-Sprint & Stamina state
var stamina_max: float = STAMINA_MAX_DEFAULT
var stamina: float = STAMINA_MAX_DEFAULT
var is_sprinting: bool = false
var stamina_exhausted: bool = false
var _stamina_regen_delay: float = 0.0
var _sprint_key_held: bool = false
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0

# Spring-damped non-fighting camera orbit + FOV kick + AAA Multi-Input Camera.
# Rig: CameraOrbitPivot -> CameraSpringArm -> CameraSpringTip. MainCamera is a sibling of the pivot on this
# node and copies the settled tip each physics tick, so SpringArm3D never owns the camera transform.
var _cam_pivot: Node3D = null
var _cam_spring: SpringArm3D = null
var _cam_tip: CameraSpringTip = null
var _camera: Camera3D = null
var _camera_attrs: CameraAttributesPractical = null
var _cam_yaw: float = -0.55
var _cam_rig_fov: float = CAMERA_BASE_FOV

# Dialogue interaction focus: blend from the spring tip to a portrait close-up with depth of field.
var _focus_active: bool = false
var _focus_blend: float = 0.0
var _raid_subject: Object = null
var _raid_subject_given: bool = false
var _raid_active: bool = false
var _raid_height_m: float = 0.0
var _raid_tick: int = 0
var _raid_tilt: float = 0.0
var _raid_fov_add: float = 0.0
var _raid_len_add: float = 0.0
var _raid_vp: Vector2 = Vector2.ZERO
var _raid_head_frac: float = 0.16
var _focus_subject_pos: Vector3 = Vector3.ZERO
var _focus_subject_height_m: float = 1.45
var _focus_target_fov: float = FOCUS_PORTRAIT_FOV
var _focus_cam_world_pos: Vector3 = Vector3.ZERO
var _focus_look_world_pos: Vector3 = Vector3.ZERO
var _focus_shot_player_pos: Vector3 = Vector3(1e6, 1e6, 1e6)
var _focus_distance_m: float = 0.0
var _focus_arc_offset: Vector3 = Vector3.ZERO
var _focus_near_m: float = CAMERA_NEAR_M
var _focus_fill: SpotLight3D = null
var _focus_dof_applied_t: float = -1.0
var _cam_pitch: float = -0.34
var _cam_zoom_distance: float = CAM_ZOOM_DEFAULT_M
var _cam_trauma: float = 0.0
var _cam_fov_target: float = CAMERA_BASE_FOV
var _cam_fov_kick_timer: float = 0.0
var _last_zoom_punch_fov: float = 0.0
var _directional_cam_nudge: Vector3 = Vector3.ZERO
var _dragging_cam: bool = false
var _inspect_mode: bool = false

var free_mouse_look_enabled: bool = false
var _free_mouse_look_captured: bool = false
var _alt_cursor_free_held: bool = false
var _manual_cam_pause_timer: float = 0.0
var _recenter_snap_timer: float = 0.0
var _cam_arrow_input: Vector2 = Vector2.ZERO
var _cam_gamepad_input: Vector2 = Vector2.ZERO
var _last_occluded_cam_dist: float = CAM_ZOOM_DEFAULT_M

var _collider_shape: CollisionShape3D = null
var _facing_yaw: float = 0.6
var controls_active: bool = true

# Third-Person Human Trainer + Squad Command Mode hooks (defaults off for legacy test parity)
var trainer_command_mode: bool = false
var _creature_rig_visible: bool = true
var camera_pivot_y_override: float = -1.0
var camera_spring_len_override: float = -1.0

# Virtual mobile touch thumbstick input & multi-touch camera orbit guard ()
var _virtual_move_input: Vector2 = Vector2.ZERO
var touch_controls_active: bool = false
var _blocked_cam_touch_indices: Dictionary = {}
var _allowed_cam_touch_indices: Dictionary = {}


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1 | 2 | 8
	touch_controls_active = OS.has_feature("mobile") or OS.has_feature("ios") or DisplayServer.is_touchscreen_available()
	_setup_camera_rig()
	_setup_collider()


func initialize(blueprints: Array, theme: Dictionary = {}) -> void:
	golden_blueprints = blueprints
	var lighting: Dictionary = theme.get("lighting", {})
	if lighting.has("rim_tint_hex"):
		theme_rim_tint = Color(String(lighting["rim_tint_hex"]))
	var feel: Dictionary = theme.get("combat_feel", {})
	camera_trauma_scale = float(feel.get("camera_trauma_scale", 0.65))
	if not golden_blueprints.is_empty():
		switch_to_specimen(0)


func set_world_bounds(min_x: float, max_x: float, min_z: float, max_z: float) -> void:
	_world_min_x = min_x
	_world_max_x = max_x
	_world_min_z = min_z
	_world_max_z = max_z


func reset_world_bounds() -> void:
	_world_min_x = NYC_MIN_X
	_world_max_x = NYC_MAX_X
	_world_min_z = NYC_MIN_Z
	_world_max_z = NYC_MAX_Z


func set_combat_context_flags(flags: int) -> void:
	combat_context_flags = flags


func set_context_flags_provider(cb: Callable) -> void:
	_context_flags_provider = cb


func get_dag_executor() -> DAGExecutor:
	return dag_executor


func get_camera() -> Camera3D:
	return _camera


func get_combo_step() -> int:
	return _combo_step


func is_counter_ready() -> bool:
	return _counter_ready_timer > 0.0


func get_counter_window_remaining() -> float:
	return maxf(0.0, _counter_ready_timer)


# -----------------------------------------------------------------------------
# Virtual Mobile Touch Movement API ()
# -----------------------------------------------------------------------------

func set_virtual_move_vector(vec: Vector2) -> void:
	## Sets camera-relative virtual thumbstick input (screen space: +x right, -y forward), clamped to length <= 1.0.
	if not vec.is_finite():
		_virtual_move_input = Vector2.ZERO
		return
	_virtual_move_input = vec.limit_length(1.0)


func clear_virtual_move_vector() -> void:
	_virtual_move_input = Vector2.ZERO


func get_virtual_move_vector() -> Vector2:
	return _virtual_move_input


func set_touch_controls_active(active: bool) -> void:
	touch_controls_active = active
	if not active:
		_blocked_cam_touch_indices.clear()
		_allowed_cam_touch_indices.clear()


func set_creature_rig_visible(vis: bool) -> void:
	_creature_rig_visible = vis
	if rig_driver != null and is_instance_valid(rig_driver):
		rig_driver.visible = vis


func set_camera_framing_override(pivot_y: float = -1.0, spring_len: float = -1.0) -> void:
	camera_pivot_y_override = pivot_y
	camera_spring_len_override = spring_len
	if spring_len > 0.0:
		_cam_zoom_distance = clampf(spring_len, CAM_ZOOM_MIN_M, CAM_ZOOM_MAX_M)


func set_controls_active(active: bool) -> void:
	controls_active = active
	if not active:
		_dragging_cam = false
		_sprint_key_held = false
		is_sprinting = false
		release_action_mouse_look()


func set_free_mouse_look(enabled: bool) -> void:
	## Enables or disables BDO/Genshin-style captured free action mouse-look.
	free_mouse_look_enabled = enabled
	if enabled and controls_active and not _alt_cursor_free_held and not touch_controls_active:
		_apply_mouse_capture_state(true)
	else:
		_apply_mouse_capture_state(false)


func release_action_mouse_look() -> void:
	free_mouse_look_enabled = false
	_apply_mouse_capture_state(false)


func is_action_mouse_look_captured() -> bool:
	return _free_mouse_look_captured and not _alt_cursor_free_held


func _apply_mouse_capture_state(capture: bool) -> void:
	_free_mouse_look_captured = capture
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if capture else Input.MOUSE_MODE_VISIBLE


func get_camera_zoom_distance() -> float:
	return _cam_zoom_distance


func set_camera_zoom_distance(dist_m: float) -> float:
	_cam_zoom_distance = clampf(dist_m, CAM_ZOOM_MIN_M, CAM_ZOOM_MAX_M)
	return _cam_zoom_distance


func get_manual_camera_pause_remaining() -> float:
	return maxf(0.0, _manual_cam_pause_timer)


func recenter_camera_behind_character() -> void:
	## [C] / Middle-Click instant recenter smoothly directly behind current facing direction.
	_cam_yaw = wrapf(_facing_yaw + PI, -PI, PI)
	_cam_pitch = -0.32
	_manual_cam_pause_timer = 0.0
	_recenter_snap_timer = 0.35


func apply_manual_camera_orbit(delta_yaw: float, delta_pitch: float) -> void:
	if absf(delta_yaw) <= 0.00001 and absf(delta_pitch) <= 0.00001:
		return
	_cam_yaw = wrapf(_cam_yaw + delta_yaw, -PI, PI)
	_cam_pitch = clampf(_cam_pitch + delta_pitch, CAM_PITCH_MIN_RAD, CAM_PITCH_MAX_RAD)
	_manual_cam_pause_timer = CAM_AUTO_FOLLOW_PAUSE_S


func set_synthetic_camera_axes(arrow_vec: Vector2 = Vector2.ZERO, gamepad_vec: Vector2 = Vector2.ZERO) -> void:
	## Helper for deterministic headless verification of keyboard arrow & gamepad right-stick orbit.
	_cam_arrow_input = arrow_vec
	_cam_gamepad_input = gamepad_vec


func get_camera_occlusion_distance() -> float:
	return _last_occluded_cam_dist


func compute_occluded_camera_distance(
	space_state: PhysicsDirectSpaceState3D,
	pivot_world: Vector3,
	cam_back_dir: Vector3,
	desired_dist: float
) -> float:
	if space_state == null or desired_dist <= 0.2:
		return desired_dist
	var dir_n := cam_back_dir.normalized()
	var query := PhysicsRayQueryParameters3D.create(pivot_world, pivot_world + dir_n * desired_dist, 1 | 2)
	query.exclude = [get_rid()]
	var hit: Dictionary = space_state.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit.get("position", pivot_world + dir_n * desired_dist)
		return clampf(pivot_world.distance_to(hit_pos) - 0.32, 1.35, desired_dist)
	return desired_dist


func is_touch_controls_active() -> bool:
	return touch_controls_active


# -----------------------------------------------------------------------------
# Tactile Lock-On & Soft Target Assist API
# -----------------------------------------------------------------------------

func set_combat_target(target_node: Node3D) -> void:
	## Registers primary combat target for soft-facing assist and [Tab] Lock-On toggle.
	_soft_target = target_node


func set_lock_on_target(target_node: Node3D) -> void:
	var valid: bool = (target_node != null and is_instance_valid(target_node))
	if valid:
		_soft_target = target_node
		_lock_on_target = target_node
		_is_locked_on = true
		var to_t: Vector3 = target_node.global_position - global_position
		to_t.y = 0.0
		if to_t.length_squared() > 0.02:
			_facing_yaw = atan2(to_t.x, to_t.z)
	else:
		_lock_on_target = null
		_is_locked_on = false
	lock_on_changed.emit(_lock_on_target, _is_locked_on)


func toggle_lock_on(target_node: Node3D = null) -> bool:
	var candidate: Node3D = target_node if (target_node != null and is_instance_valid(target_node)) else _resolve_best_lock_on_candidate()
	if is_locked_on() and (target_node == null or target_node == _lock_on_target):
		set_lock_on_target(null)
		return false
	if candidate != null:
		set_lock_on_target(candidate)
		return true
	set_lock_on_target(null)
	return false


func is_locked_on() -> bool:
	if not _is_locked_on:
		return false
	if _lock_on_target == null or not is_instance_valid(_lock_on_target):
		_is_locked_on = false
		_lock_on_target = null
		return false
	return true


func get_lock_on_target() -> Node3D:
	return _lock_on_target if is_locked_on() else null


# -----------------------------------------------------------------------------
# Rival Incoming Attack Notification (for ZZZ Perfect Dodge Detection)
# -----------------------------------------------------------------------------

func notify_rival_attack_incoming(origin: Vector3, radius: float, time_until_hit: float) -> void:
	_incoming_threat_origin = origin
	_incoming_threat_radius = maxf(1.5, radius)
	_incoming_threat_timer = maxf(0.0, time_until_hit)
	_incoming_threat_active = true


func switch_to_specimen(idx: int) -> bool:
	if golden_blueprints.is_empty():
		return false
	var clamped: int = clampi(idx, 0, golden_blueprints.size() - 1)
	var bp: Dictionary = golden_blueprints[clamped]
	var assembled := Assembler.assemble_creature(bp, theme_rim_tint)
	if assembled == null:
		return false

	if rig_driver != null and is_instance_valid(rig_driver):
		rig_driver.queue_free()

	active_index = clamped
	active_blueprint = bp
	rig_driver = assembled
	add_child(rig_driver)
	rig_driver.visible = _creature_rig_visible
	rig_driver.rotation.y = _facing_yaw
	rig_driver.trigger_squash_impulse(0.76)

	# Equip all 4 schema ability DAGs in Tier A integer AbilityDAGExecutor
	dag_executor.load_from_blueprint(bp)
	_sync_cooldown_mirrors()

	# Sync collider capsule strictly from colliders.json scaled spec
	var cap_spec: Dictionary = rig_driver.get_capsule_spec()
	if _collider_shape != null and not cap_spec.is_empty():
		var cap := CapsuleShape3D.new()
		cap.radius = float(cap_spec.get("radius_m", 0.3))
		cap.height = float(cap_spec.get("height_m", 0.9))
		_collider_shape.shape = cap
		var c_arr: Array = cap_spec.get("center_m", [0.0, cap.height * 0.5, 0.0])
		_collider_shape.position = Vector3(float(c_arr[0]), float(c_arr[1]), float(c_arr[2]))

	# Apply blueprint stats
	var stats: Dictionary = bp.get("combat_budget", {}).get("stats", {})
	coherence_max = float(stats.get("coherence_max", 75))
	poise_max = float(stats.get("poise_max", 70))
	coherence = coherence_max
	poise = poise_max
	var speed_rating: float = float(stats.get("speed_rating", 65))
	move_speed = 5.4 + (speed_rating - 50.0) * 0.045
	locomotion_profile = LocomotionProfileCls.from_blueprint(bp)
	_brace_timer = 0.0
	_visual_bank_roll = 0.0

	# Reset transient combo spin on hot-switch while keeping counter readiness intact for assist chains!
	_combo_step = 0
	_pending_combo_step = 0
	_combo_reset_timer = 0.0
	_spin_accent_timer = 0.0

	creature_switched.emit(bp)
	stats_changed.emit(coherence, coherence_max, poise, poise_max)
	return true


func swap_core_2_ability(new_ability_dict: Dictionary) -> bool:
	if new_ability_dict.is_empty():
		return false
	if not dag_executor.swap_core_2_ability(new_ability_dict):
		return false

	# Keep active_blueprint mirror synchronized so HUD / Inspect reflects the swapped sidegrade
	if not active_blueprint.is_empty():
		var abilities: Variant = active_blueprint.get("abilities", [])
		if typeof(abilities) == TYPE_ARRAY:
			var arr: Array = abilities
			var replaced: bool = false
			for i in range(arr.size()):
				if typeof(arr[i]) == TYPE_DICTIONARY and String((arr[i] as Dictionary).get("slot", "")) == "core_2":
					arr[i] = new_ability_dict.duplicate(true)
					replaced = true
					break
			if not replaced:
				arr.append(new_ability_dict.duplicate(true))

	_sync_cooldown_mirrors()
	core_2_ability_swapped.emit(new_ability_dict.duplicate(true))
	return true


func add_camera_trauma(amount: float) -> void:
	_cam_trauma = clampf(_cam_trauma + amount * camera_trauma_scale, 0.0, 1.0)


func trigger_camera_fov_kick(target_fov: float, duration_s: float = 0.24) -> void:
	_cam_fov_target = clampf(target_fov, 42.0, 66.0)
	_cam_fov_kick_timer = maxf(_cam_fov_kick_timer, duration_s)


func trigger_camera_zoom_punch(fov_delta: float = -7.5, duration_s: float = 0.28, trauma: float = 0.36) -> void:
	## Crisp Nintendo/HoYoverse dynamic camera zoom-punch + spring-back!
	var base_fov: float = _cam_rig_fov
	var punch_fov: float = clampf(base_fov + fov_delta, 40.0, 66.0)
	_last_zoom_punch_fov = punch_fov
	trigger_camera_fov_kick(punch_fov, maxf(0.14, duration_s))
	if trauma > 0.0:
		add_camera_trauma(trauma)


func get_last_zoom_punch_fov() -> float:
	return _last_zoom_punch_fov


func enter_interaction_focus(subject_world_pos: Vector3, subject_height_m: float = 1.48, portrait_fov: float = FOCUS_PORTRAIT_FOV) -> void:
	## Pulls the camera from the spring tip into a portrait close-up of the NPC / prop / portal,
	## subject dead-center and crisp, with depth of field melting everything behind it.
	_focus_active = true
	_focus_subject_pos = subject_world_pos
	_focus_subject_height_m = clampf(subject_height_m, 0.4, 3.2)
	_focus_target_fov = clampf(portrait_fov, 32.0, 50.0)
	_ensure_camera_dof_attributes()
	_solve_focus_shot()


func exit_interaction_focus() -> void:
	_focus_active = false


func is_interaction_focus_active() -> bool:
	return _focus_active


func get_interaction_focus_blend() -> float:
	return _focus_blend


func get_interaction_focus_distance() -> float:
	## Lens-to-subject focus distance in metres while the pull is engaged (0.0 when depth of field is off).
	return _focus_distance_m


func set_interaction_focus_instant_for_test(active: bool, subject_world_pos: Vector3 = Vector3.ZERO, subject_height_m: float = 1.48) -> void:
	if active:
		enter_interaction_focus(subject_world_pos, subject_height_m, FOCUS_PORTRAIT_FOV)
		_focus_blend = 1.0
		_sync_camera_to_rig()
	else:
		_focus_active = false
		_snap_interaction_focus_off()


func _snap_interaction_focus_off() -> void:
	_focus_blend = 0.0
	_disable_focus_dof()
	_sync_camera_to_rig()


func _ensure_camera_dof_attributes() -> void:
	if _camera == null or _camera_attrs != null:
		return
	_camera_attrs = CameraAttributesPractical.new()
	_camera_attrs.dof_blur_far_enabled = false
	_camera_attrs.dof_blur_near_enabled = false
	_camera_attrs.dof_blur_amount = 0.0
	_camera.attributes = _camera_attrs
	# Soft portrait fill riding on the lens: lifts a backlit face without flattening a sunlit one.
	_focus_fill = SpotLight3D.new()
	_focus_fill.name = "FocusPortraitFill"
	_focus_fill.light_color = FOCUS_FILL_COLOR
	_focus_fill.light_energy = 0.0
	_focus_fill.light_specular = 0.15
	_focus_fill.shadow_enabled = false
	_focus_fill.spot_angle = FOCUS_FILL_CONE_DEG
	_focus_fill.spot_angle_attenuation = 1.6
	_focus_fill.spot_attenuation = 0.8
	_focus_fill.position = Vector3(0.35, 0.3, 0.0)
	_focus_fill.visible = false
	_camera.add_child(_focus_fill)
	# Round, high-sample bokeh on desktop GPUs; phones keep the project default (hexagon, medium).
	if not touch_controls_active and DisplayServer.get_name() != "headless":
		RenderingServer.camera_attributes_set_dof_blur_bokeh_shape(RenderingServer.DOF_BOKEH_CIRCLE)
		RenderingServer.camera_attributes_set_dof_blur_quality(RenderingServer.DOF_BLUR_QUALITY_HIGH, false)


func _disable_focus_dof() -> void:
	_focus_distance_m = 0.0
	_focus_dof_applied_t = -1.0
	if _focus_fill != null:
		_focus_fill.visible = false
	if _camera_attrs != null:
		_camera_attrs.dof_blur_far_enabled = false
		_camera_attrs.dof_blur_near_enabled = false
		_camera_attrs.dof_blur_amount = 0.0


func _solve_focus_shot() -> void:
	## Solves the close-up once per focus (and again only if the player is displaced): a reverse single on
	## the subject from the player's side at portrait distance, a touch off-axis toward whichever side has
	## the clearer view. The near plane is pushed out to just in front of the subject, so the player's own
	## avatar, squad and companion can never stand between the lens and the face.
	_focus_shot_player_pos = global_position
	var to_subj := Vector3(_focus_subject_pos.x - global_position.x, 0.0, _focus_subject_pos.z - global_position.z)
	var player_dist: float = to_subj.length()
	var toward_player: Vector3
	if player_dist > 0.15:
		toward_player = -to_subj / player_dist
	else:
		toward_player = -Vector3(sin(_facing_yaw), 0.0, cos(_facing_yaw)).normalized()
	var look_anchor: Vector3 = _focus_subject_pos + Vector3(0.0, _focus_subject_height_m * FOCUS_LOOK_HEIGHT_RATIO, 0.0)
	var lens_rise: float = _focus_subject_height_m * (FOCUS_LENS_HEIGHT_RATIO - FOCUS_LOOK_HEIGHT_RATIO)
	var swing: float = FOCUS_SWING_RAD

	var world_3d := get_world_3d() if is_inside_tree() else null
	var best_pos: Vector3 = look_anchor + toward_player * FOCUS_SHOT_DISTANCE_M
	var best_dist: float = -1.0
	var best_side: float = 1.0
	for side: float in [1.0, -1.0]:
		var dir_h: Vector3 = toward_player.rotated(Vector3.UP, swing * side)
		var back_v: Vector3 = (dir_h * FOCUS_SHOT_DISTANCE_M + Vector3(0.0, lens_rise, 0.0))
		var want_d: float = back_v.length()
		var back_n: Vector3 = back_v / want_d
		var safe_d: float = want_d
		if world_3d != null:
			safe_d = compute_occluded_camera_distance(world_3d.direct_space_state, look_anchor, back_n, want_d)
		safe_d = maxf(FOCUS_SHOT_MIN_DISTANCE_M, safe_d)
		if safe_d > best_dist + 0.05:
			best_dist = safe_d
			best_pos = look_anchor + back_n * safe_d
			best_side = side
	_focus_cam_world_pos = best_pos
	_focus_look_world_pos = look_anchor
	# Clear zone: everything nearer than the subject's front is clipped. The pad tightens when the player
	# stands almost on top of the subject so their body is removed whole instead of being sliced.
	var clear_pad: float = clampf(player_dist - FOCUS_PLAYER_BODY_RADIUS_M, FOCUS_CLEAR_PAD_MIN_M, FOCUS_CLEAR_PAD_MAX_M)
	_focus_near_m = maxf(CAMERA_NEAR_M, best_dist - clear_pad)

	# Arc the travel path sideways when the straight line from the spring tip would cut through the player.
	_focus_arc_offset = Vector3.ZERO
	if _cam_tip != null and _cam_tip.is_inside_tree():
		var from_pos: Vector3 = _cam_tip.global_position
		var seg: Vector3 = best_pos - from_pos
		var seg_len_sq: float = seg.length_squared()
		if seg_len_sq > 0.01:
			var body_pt: Vector3 = global_position + Vector3(0.0, 1.1, 0.0)
			var t_seg: float = clampf((body_pt - from_pos).dot(seg) / seg_len_sq, 0.0, 1.0)
			var miss: float = body_pt.distance_to(from_pos + seg * t_seg)
			if miss < FOCUS_PATH_CLEARANCE_M:
				var side_dir: Vector3 = toward_player.rotated(Vector3.UP, PI * 0.5 * best_side)
				_focus_arc_offset = side_dir * (FOCUS_PATH_CLEARANCE_M - miss) + Vector3(0.0, 0.25, 0.0)
	_focus_dof_applied_t = -1.0


func _step_interaction_focus(delta: float) -> void:
	## Advances the pull on a fixed duration (eased in `_sync_camera_to_rig`), then shuts depth of field off.
	if _focus_active:
		if _focus_blend < 1.0:
			_focus_blend = minf(1.0, _focus_blend + delta / FOCUS_PULL_IN_S)
		if global_position.distance_squared_to(_focus_shot_player_pos) > 0.04:
			_solve_focus_shot()
	elif _focus_blend > 0.0:
		_focus_blend = maxf(0.0, _focus_blend - delta / FOCUS_PULL_OUT_S)
		if _focus_blend <= 0.0:
			_disable_focus_dof()


func set_raid_framing_subject(subject: Object) -> void:
	## The boss encounter to frame: anything with `is_boss_active()`, `get_boss_world_position()` and
	## `get_boss_height_m()`. Without a call, the host's `coop_boss` is used. Null returns to that.
	_raid_subject = subject
	_raid_subject_given = subject != null
	_raid_tick = -1


func get_raid_framing_state() -> Dictionary:
	return {
		"active": _raid_active,
		"tilt_rad": _raid_tilt,
		"fov_add": _raid_fov_add,
		"arm_add_m": _raid_len_add,
		"head_limit_frac": _raid_head_frac,
	}


func _poll_raid_subject() -> void:
	if _raid_subject != null and not is_instance_valid(_raid_subject):
		_raid_subject = null
		_raid_subject_given = false
	if _raid_subject == null and not _raid_subject_given:
		var host: Node = get_parent()
		if host != null and "coop_boss" in host:
			var boss: Variant = host.get("coop_boss")
			if boss is Object and is_instance_valid(boss) and (boss as Object).has_method("is_boss_active"):
				_raid_subject = boss
	_raid_active = _raid_subject != null and bool(_raid_subject.call("is_boss_active"))
	if not _raid_active:
		return
	_raid_height_m = float(_raid_subject.call("get_boss_height_m"))
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if not vp.is_equal_approx(_raid_vp) and vp.y > 1.0:
		_raid_vp = vp
		var header: Rect2 = DS.hud_zone_rects(vp)["top_center"]
		_raid_head_frac = (header.end.y + RAID_HEAD_CLEAR_PX + RAID_HEAD_PAD_PX) / vp.y


func _step_raid_framing(rest: Transform3D) -> void:
	## Runs once per physics tick. Costs one counter while no boss is up.
	_raid_tick += 1
	if _raid_tick % RAID_POLL_TICKS == 0:
		_poll_raid_subject()
	if not _raid_active and _raid_tilt <= 0.0 and _raid_fov_add <= 0.0 and _raid_len_add <= 0.0:
		return
	var want_tilt: float = 0.0
	var want_fov_add: float = 0.0
	var want_len_add: float = 0.0
	if _raid_active and not _inspect_mode and is_instance_valid(_raid_subject):
		var boss_pos: Vector3 = _raid_subject.call("get_boss_world_position")
		var inv: Transform3D = rest.affine_inverse()
		var head: Vector3 = inv * (boss_pos + Vector3(0.0, _raid_height_m, 0.0))
		var feet: Vector3 = inv * global_position
		var base_t: float = tan(deg_to_rad(_cam_rig_fov) * 0.5)
		# Only a boss that is in front of the camera and on screen sideways moves the camera.
		if head.z < -1.0 and feet.z < -0.2 and absf(head.x / -head.z) < base_t * (_raid_vp.x / maxf(_raid_vp.y, 1.0)) * 1.15:
			var n_top: float = 1.0 - 2.0 * _raid_head_frac
			var n_bot: float = 2.0 * RAID_FEET_MAX_FRAC - 1.0
			var elev: float = atan2(head.y, -head.z)
			var dep: float = atan2(-feet.y, -feet.z)
			# Close to the boss the arm lets out, so the lens does not have to do all the work.
			var flat: Vector3 = boss_pos - global_position
			flat.y = 0.0
			want_len_add = RAID_PULL_BACK_M * clampf((RAID_PULL_BACK_FROM_M - flat.length()) / (RAID_PULL_BACK_FROM_M * 0.5), 0.0, 1.0)
			if elev > atan(n_top * base_t):
				# The span from the player's feet to the boss's head has to fit between the header
				# and the bottom of the frame: widen the lens only as far as that needs.
				var t: float = base_t
				if atan(n_top * t) + atan(n_bot * t) < elev + dep:
					var lo: float = base_t
					var hi: float = tan(deg_to_rad(RAID_FOV_MAX) * 0.5)
					for _i in 10:
						var mid: float = (lo + hi) * 0.5
						if atan(n_top * mid) + atan(n_bot * mid) < elev + dep:
							lo = mid
						else:
							hi = mid
					t = hi
				want_fov_add = maxf(0.0, rad_to_deg(atan(t)) * 2.0 - _cam_rig_fov)
				# The player wins a tie: the camera never looks up past the point where they leave.
				want_tilt = clampf(elev - atan(n_top * t), 0.0, maxf(0.0, atan(n_bot * t) - dep))
	var k: float = 1.0 - exp(-RAID_BLEND_RATE * get_physics_process_delta_time())
	_raid_tilt = lerpf(_raid_tilt, want_tilt, k)
	_raid_fov_add = lerpf(_raid_fov_add, want_fov_add, k)
	_raid_len_add = lerpf(_raid_len_add, want_len_add, k)
	if want_len_add <= 0.0 and _raid_len_add < 0.005:
		_raid_len_add = 0.0
	if want_tilt <= 0.0 and _raid_tilt < 0.0005:
		_raid_tilt = 0.0
	if want_fov_add <= 0.0 and _raid_fov_add < 0.01:
		_raid_fov_add = 0.0


func _sync_camera_to_rig() -> void:
	## Single writer of the camera transform, FOV and near plane. Runs once per physics tick right after
	## SpringArm3D's internal pass (via CameraSpringTip), so the camera always shows the settled tip.
	if _camera == null or _cam_tip == null or not _camera.is_inside_tree():
		return
	var rest: Transform3D = _cam_tip.global_transform
	_step_raid_framing(rest)
	var rig_fov: float = _cam_rig_fov + _raid_fov_add
	if _raid_tilt > 0.0:
		rest.basis = rest.basis * Basis(Vector3.RIGHT, _raid_tilt)
	if _focus_blend <= 0.0:
		_camera.global_transform = rest
		_set_camera_lens(rig_fov, CAMERA_NEAR_M)
		return
	var ease_t: float = _focus_blend * _focus_blend * (3.0 - 2.0 * _focus_blend)
	var cam_pos: Vector3 = rest.origin.lerp(_focus_cam_world_pos, ease_t) + _focus_arc_offset * sin(PI * ease_t)
	var look_basis: Basis = rest.basis
	var to_look: Vector3 = _focus_look_world_pos - cam_pos
	if to_look.length_squared() > 0.01:
		var safe_up: Vector3 = Vector3.FORWARD if absf(to_look.normalized().dot(Vector3.UP)) > 0.96 else Vector3.UP
		look_basis = Basis.looking_at(to_look, safe_up)
	_camera.global_transform = Transform3D(rest.basis.orthonormalized().slerp(look_basis, ease_t), cam_pos)
	_set_camera_lens(lerpf(rig_fov, _focus_target_fov, ease_t), lerpf(CAMERA_NEAR_M, _focus_near_m, ease_t))
	if _camera_attrs != null and not is_equal_approx(ease_t, _focus_dof_applied_t):
		# Property writes hit the RenderingServer, so they stop once the pull has settled.
		_focus_dof_applied_t = ease_t
		_focus_distance_m = cam_pos.distance_to(_focus_look_world_pos)
		_camera_attrs.dof_blur_far_enabled = true
		_camera_attrs.dof_blur_far_distance = _focus_distance_m + FOCUS_DOF_FAR_PAD_M
		_camera_attrs.dof_blur_far_transition = FOCUS_DOF_FAR_TRANSITION_M
		_camera_attrs.dof_blur_near_enabled = true
		_camera_attrs.dof_blur_near_distance = maxf(0.25, _focus_distance_m - FOCUS_DOF_NEAR_PAD_M)
		_camera_attrs.dof_blur_near_transition = FOCUS_DOF_NEAR_TRANSITION_M
		_camera_attrs.dof_blur_amount = FOCUS_DOF_AMOUNT * ease_t
		if _focus_fill != null:
			_focus_fill.visible = true
			_focus_fill.spot_range = _focus_distance_m + 3.0
			_focus_fill.light_energy = FOCUS_FILL_ENERGY * ease_t


func _set_camera_lens(fov_deg: float, near_m: float) -> void:
	# Both setters rebuild the projection on the RenderingServer, so skip them while nothing changes.
	if not is_equal_approx(_camera.fov, fov_deg):
		_camera.fov = fov_deg
	if not is_equal_approx(_camera.near, near_m):
		_camera.near = near_m


class CameraSpringTip extends Node3D:
	## Marker at the end of the SpringArm3D. As a child of the arm its `_physics_process` runs right after
	## the arm's internal physics pass, which is the one moment the tip is settled for this tick.
	var settled: Callable = Callable()

	func _physics_process(_delta: float) -> void:
		if settled.is_valid():
			settled.call()


func trigger_directional_hit_nudge(direction_world: Vector3, strength: float = 0.16) -> void:
	var flat := Vector3(direction_world.x, 0.0, direction_world.z)
	if flat.length_squared() > 0.001:
		_directional_cam_nudge = flat.normalized() * clampf(strength, 0.0, 0.35)


func hot_swap_active_shells(
	species_id: String,
	torso_spec: String,
	crest_spec: String,
	torso_sha256: String = "",
	crest_sha256: String = ""
) -> bool:
	if rig_driver == null or active_blueprint.is_empty():
		return false
	if String(active_blueprint.get("species_id", "")) != species_id:
		return false
	var ok := Assembler.hot_swap_creature_shells(rig_driver, torso_spec, crest_spec, torso_sha256, crest_sha256)
	if ok:
		active_blueprint = rig_driver._locked_blueprint.duplicate(true)
	return ok


func set_battle_court_bounds(active: bool, center: Vector3 = Vector3.ZERO, radius_m: float = 11.5) -> void:
	_court_clamp_active = active
	_court_center = center
	_court_radius_m = maxf(6.0, radius_m)


func get_locomotion_profile_info() -> Dictionary:
	if locomotion_profile != null and locomotion_profile.has_method("to_dict"):
		return locomotion_profile.call("to_dict") as Dictionary
	return {}


func is_bracing_fortress() -> bool:
	return _brace_timer > 0.0


func is_invulnerable_dash() -> bool:
	return _dash_is_dodge_iframe and _dash_timer > 0.04


func take_damage(coherence_dmg: float, poise_dmg: float, knockback: Vector3 = Vector3.ZERO) -> bool:
	if is_invulnerable_dash():
		# Crisp dodge reward: evade telegraphed rival burst cleanly!
		_activate_perfect_dodge()
		return false
	var dr_mult: float = 0.55 if _brace_timer > 0.0 else 1.0
	var kb_mult: float = 0.15 if _brace_timer > 0.0 else (float(locomotion_profile.get("knockback_taken_mult")) if locomotion_profile != null else 1.0)
	coherence = maxf(10.0, coherence - coherence_dmg * dr_mult)
	poise = maxf(0.0, poise - poise_dmg * dr_mult)
	velocity += knockback * kb_mult
	if rig_driver != null:
		rig_driver.trigger_hit_react(Color(1.0, 0.55, 0.35))
	add_camera_trauma(0.35 * dr_mult)
	stats_changed.emit(coherence, coherence_max, poise, poise_max)
	return true


func trigger_strike() -> void:
	trigger_ability_slot("basic")


func trigger_ability_1() -> void:
	trigger_ability_slot("core_1")


func trigger_ability_core_2() -> void:
	trigger_ability_slot("core_2")


func trigger_ability_2() -> void:
	trigger_ability_slot("signature")


func trigger_ability_slot(slot: String, context_flags_override: int = -1) -> bool:
	if active_blueprint.is_empty():
		return false

	# Instant Counter-Cancel when unleashing [J] during an active Perfect Dodge Counter Window!
	var consuming_counter: bool = (slot == "basic" and _counter_ready_timer > 0.0)
	if consuming_counter:
		if dag_executor.cast_state == "RECOVERY" or dag_executor.cast_state == "IDLE":
			dag_executor.cast_state = "IDLE"
			dag_executor.active_slot = ""
			dag_executor.phase_ticks_remaining = 0
			dag_executor.active_has_fired = false
			dag_executor.cooldown_remaining_ticks["basic"] = 0

	# Soft Target Assist: snap facing cleanly toward nearby target within 11m before casting!
	_apply_soft_target_assist(SOFT_ASSIST_RANGE_M)

	var flags: int = context_flags_override if context_flags_override >= 0 else _resolve_context_flags(slot)
	var start_res: Dictionary = dag_executor.start_cast(slot, flags)
	if not bool(start_res.get("accepted", false)):
		# Input buffer for ultra-fluid ZZZ-style combo & ability chaining
		_buffered_slot = slot
		_buffered_flags = context_flags_override
		_buffer_timer = INPUT_BUFFER_WINDOW_S
		return false

	_buffered_slot = ""
	_buffer_timer = 0.0
	_sync_cooldown_mirrors()

	var ab: Dictionary = dag_executor.get_ability(slot)
	var primary_ch := _ability_primary_channel(ab)
	var windup_ticks: int = int(start_res.get("windup_ticks", 10))
	var fwd := _get_facing_forward()

	if slot == "basic":
		if consuming_counter:
			_counter_ready_timer = 0.0
			counter_window_changed.emit(false, 0.0)
			_combo_step = 3
			_pending_combo_step = 3
			_pending_is_counter = true
			_combo_reset_timer = COMBO_RESET_WINDOW_S
			_trigger_counter_gap_close()
			if rig_driver != null:
				rig_driver.trigger_squash_impulse(0.68)
				rig_driver.trigger_status_glow(Color(0.42, 0.96, 1.0), 1.0)
			trigger_camera_fov_kick(46.5, 0.28)
		else:
			if _combo_reset_timer <= 0.0:
				_combo_step = 1
			else:
				_combo_step = (_combo_step % 3) + 1
			_pending_combo_step = _combo_step
			_pending_is_counter = false
			_combo_reset_timer = COMBO_RESET_WINDOW_S
			_apply_basic_combo_motion(_combo_step, fwd, primary_ch)
	else:
		_pending_combo_step = 0
		_pending_is_counter = false
		if _combo_step > 0:
			_combo_reset_timer = maxf(_combo_reset_timer, 0.95)
		if rig_driver != null:
			match slot:
				"core_1", "core_2":
					rig_driver.trigger_squash_impulse(0.78)
					rig_driver.trigger_status_glow(_channel_tint(primary_ch), 0.65)
				"signature":
					rig_driver.trigger_squash_impulse(0.72)
					rig_driver.trigger_status_glow(_channel_tint(primary_ch), 0.95)

	ability_windup_started.emit(
		slot,
		String(start_res.get("display_name", "Ability")),
		windup_ticks,
		primary_ch
	)
	return true


func trigger_jump() -> bool:
	## Responsive Spacebar jump with coyote time & jump buffering (Space = Jump, Shift = Sprint/Evade!).
	if _inspect_mode:
		return false
	if is_on_floor() or _coyote_timer > 0.0:
		velocity.y = JUMP_VELOCITY
		_coyote_timer = 0.0
		_jump_buffer_timer = 0.0
		if rig_driver != null:
			rig_driver.trigger_squash_impulse(1.22)
		jump_started.emit(global_position)
		return true
	_jump_buffer_timer = JUMP_BUFFER_S
	return false


func get_stamina_ratio() -> float:
	return clampf(stamina / maxf(stamina_max, 1.0), 0.0, 1.0)


func trigger_dash() -> void:
	if cd_dash > 0.0:
		return
	if stamina_exhausted and not _is_perfect_dodge_window_active():
		return
	if stamina < STAMINA_DODGE_COST * 0.65 and not _is_perfect_dodge_window_active():
		return
	stamina = maxf(0.0, stamina - STAMINA_DODGE_COST)
	_stamina_regen_delay = STAMINA_REGEN_DELAY_S
	if stamina <= 0.5:
		stamina_exhausted = true
	stamina_changed.emit(stamina, stamina_max, is_sprinting, stamina_exhausted)

	# Crisp action-RPG Dodge Cancel out of windup/recovery frames
	if dag_executor.cast_state == "WINDUP" or dag_executor.cast_state == "RECOVERY":
		dag_executor.cast_state = "IDLE"
		dag_executor.active_slot = ""
		dag_executor.phase_ticks_remaining = 0
		dag_executor.active_has_fired = false

	var prof_cd: float = 0.95
	var prof_dur: float = 0.24
	var prof_spd_m: float = 2.65
	var prof_arc_h: float = 0.0
	var prof_slam_r: float = 0.0
	var prof_kind: String = "spring_vault"
	var prof_brace: float = 0.0
	if not trainer_command_mode and locomotion_profile != null:
		prof_cd = float(locomotion_profile.get("dash_cooldown_s"))
		prof_dur = float(locomotion_profile.get("dash_duration_s"))
		prof_spd_m = float(locomotion_profile.get("dash_speed_mult"))
		prof_arc_h = float(locomotion_profile.get("dash_arc_height_m"))
		prof_slam_r = float(locomotion_profile.get("dash_slam_radius_m"))
		prof_kind = String(locomotion_profile.get("dash_kind"))
		prof_brace = float(locomotion_profile.get("brace_duration_s"))

	cd_dash = prof_cd
	_dash_timer = prof_dur
	_dash_duration_active = maxf(0.10, prof_dur)
	_dash_speed = move_speed * prof_spd_m
	_dash_arc_active_h = prof_arc_h
	_dash_pending_slam_r = prof_slam_r
	_dash_active_kind = prof_kind
	_dash_is_dodge_iframe = true
	if prof_brace > 0.0:
		_brace_timer = prof_brace
		if rig_driver != null:
			rig_driver.trigger_status_glow(Color("#5CE6A0"), 0.85)

	var input_dir := _read_move_input_world()
	if input_dir.length_squared() > 0.04:
		_dash_dir = input_dir.normalized()
	elif is_locked_on() and _lock_on_target != null:
		# Nimble lateral sidestep around locked-on Rival when dashing without directional stick!
		var to_t: Vector3 = _lock_on_target.global_position - global_position
		to_t.y = 0.0
		if to_t.length_squared() > 0.05:
			var tdir := to_t.normalized()
			_dash_dir = Vector3(-tdir.z, 0.0, tdir.x)
		else:
			_dash_dir = _get_facing_forward()
	else:
		_dash_dir = _get_facing_forward()

	_facing_yaw = atan2(_dash_dir.x, _dash_dir.z)
	if rig_driver != null:
		rig_driver.trigger_squash_impulse(1.24)

	var triggered_pd: bool = false
	if _is_perfect_dodge_window_active():
		triggered_pd = _activate_perfect_dodge()

	dash_started.emit(global_position, _dash_dir, triggered_pd)


func trigger_pet() -> void:
	if rig_driver == null:
		return
	rig_driver.trigger_pet_reaction()
	var identity: Dictionary = active_blueprint.get("personal_identity", {})
	creature_petted.emit(
		String(active_blueprint.get("display_name", "Scanmon")),
		String(identity.get("origin_quirk", "Happy bounce!"))
	)


func toggle_inspect_mode() -> void:
	_inspect_mode = not _inspect_mode
	inspect_toggled.emit(_inspect_mode)


func is_inspect_mode() -> bool:
	return _inspect_mode


func get_cooldown_ratios() -> Dictionary:
	return {
		"strike": dag_executor.get_cooldown_ratio("basic"),
		"basic": dag_executor.get_cooldown_ratio("basic"),
		"dash": clampf(cd_dash / 0.95, 0.0, 1.0),
		"ab1": dag_executor.get_cooldown_ratio("core_1"),
		"core_1": dag_executor.get_cooldown_ratio("core_1"),
		"core_2": dag_executor.get_cooldown_ratio("core_2"),
		"ab2": dag_executor.get_cooldown_ratio("signature"),
		"signature": dag_executor.get_cooldown_ratio("signature"),
	}


func get_cast_state() -> String:
	return dag_executor.cast_state


func _unhandled_input(event: InputEvent) -> void:
	if not controls_active:
		if _free_mouse_look_captured:
			_apply_mouse_capture_state(false)
		return

	# AAA Camera keys: [Alt] hold frees cursor, [Esc] exits free mouse-look, [C] recenters, [Tab] lock-on
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.keycode == KEY_ALT or ke.physical_keycode == KEY_ALT:
			_alt_cursor_free_held = ke.pressed
			if free_mouse_look_enabled:
				_apply_mouse_capture_state(not _alt_cursor_free_held)
			return
		if ke.keycode == KEY_SHIFT or ke.physical_keycode == KEY_SHIFT:
			var was_held: bool = _sprint_key_held
			_sprint_key_held = ke.pressed
			if ke.pressed and not ke.echo and not was_held and not _inspect_mode:
				# Tap Shift evades in Creature mode OR during an incoming enemy attack telegraph (Perfect Dodge Witch-Time!).
				# Holding Shift flows smoothly into Sprint with the contextual Stamina Meter in BOTH modes!
				if (not trainer_command_mode) or _is_perfect_dodge_window_active():
					trigger_dash()
			return
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_SPACE or ke.physical_keycode == KEY_SPACE:
				if not _inspect_mode:
					trigger_jump()
					var vp_sp := get_viewport()
					if vp_sp != null:
						vp_sp.set_input_as_handled()
					return
			if ke.keycode == KEY_ESCAPE and free_mouse_look_enabled:
				release_action_mouse_look()
				var vp_esc := get_viewport()
				if vp_esc != null:
					vp_esc.set_input_as_handled()
				return
			if (ke.keycode == KEY_C or ke.physical_keycode == KEY_C) and not ke.shift_pressed and not _inspect_mode:
				recenter_camera_behind_character()
				var vp_c := get_viewport()
				if vp_c != null:
					vp_c.set_input_as_handled()
				return
			if ke.keycode == KEY_Z or ke.physical_keycode == KEY_Z:
				if not _inspect_mode:
					toggle_lock_on()
					var vp := get_viewport()
					if vp != null:
						vp.set_input_as_handled()
					return

	# macOS 2-Finger Trackpad Pan Orbit & Pinch-to-Zoom!
	if event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		apply_manual_camera_orbit(-pg.delta.x * CAM_TRACKPAD_PAN_X, -pg.delta.y * CAM_TRACKPAD_PAN_Y)
		var vp_pg := get_viewport()
		if vp_pg != null:
			vp_pg.set_input_as_handled()
		return
	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		if mg.factor > 0.01:
			set_camera_zoom_distance(_cam_zoom_distance / clampf(mg.factor, 0.75, 1.35))
		var vp_mg := get_viewport()
		if vp_mg != null:
			vp_mg.set_input_as_handled()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_cam = mb.pressed
			if mb.pressed:
				_manual_cam_pause_timer = CAM_AUTO_FOLLOW_PAUSE_S
		elif mb.button_index == MOUSE_BUTTON_MIDDLE and mb.pressed:
			recenter_camera_behind_character()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			set_camera_zoom_distance(_cam_zoom_distance - CAM_WHEEL_ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			set_camera_zoom_distance(_cam_zoom_distance + CAM_WHEEL_ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			# Prevent iOS touch-to-mouse emulation from firing unintended strikes when tapping/orbiting on mobile
			if touch_controls_active and mb.device == InputEvent.DEVICE_ID_EMULATION:
				pass
			elif _inspect_mode:
				trigger_pet()
			elif not _dragging_cam:
				# Clicking active 3D viewport on desktop smoothly engages Free Action Mouse-Look unless Alt held
				if not touch_controls_active and not _alt_cursor_free_held and not free_mouse_look_enabled:
					set_free_mouse_look(true)
				if trainer_command_mode:
					trainer_command_input.emit("focus")
				else:
					trigger_strike()
	elif event is InputEventMouseMotion and (_dragging_cam or is_action_mouse_look_captured()):
		var mm := event as InputEventMouseMotion
		apply_manual_camera_orbit(-mm.relative.x * 0.0052, -mm.relative.y * 0.0042)
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		var guard_left_zone: bool = touch_controls_active or _virtual_move_input.length_squared() > 0.001
		if st.pressed:
			if guard_left_zone and _is_in_virtual_thumbstick_zone(st.position):
				_blocked_cam_touch_indices[st.index] = true
				_allowed_cam_touch_indices.erase(st.index)
			else:
				_allowed_cam_touch_indices[st.index] = true
				_blocked_cam_touch_indices.erase(st.index)
		else:
			_blocked_cam_touch_indices.erase(st.index)
			_allowed_cam_touch_indices.erase(st.index)
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		var guard_left_zone: bool = touch_controls_active or _virtual_move_input.length_squared() > 0.001
		var ignore_drag: bool = false
		if guard_left_zone:
			if _blocked_cam_touch_indices.has(sd.index):
				ignore_drag = true
			elif not _allowed_cam_touch_indices.has(sd.index) and _is_in_virtual_thumbstick_zone(sd.position):
				ignore_drag = true
		if not ignore_drag:
			apply_manual_camera_orbit(-sd.relative.x * 0.005, -sd.relative.y * 0.004)

	if event.is_action_pressed("strike"):
		if trainer_command_mode:
			trainer_command_input.emit("focus")
		else:
			trigger_strike()
	elif event.is_action_pressed("jump"):
		trigger_jump()
	elif event.is_action_pressed("dash") and not (event is InputEventKey and ((event as InputEventKey).keycode == KEY_SHIFT or (event as InputEventKey).physical_keycode == KEY_SHIFT)):
		trigger_dash()
	elif event.is_action_pressed("ability_1"):
		if trainer_command_mode:
			trainer_command_input.emit("recall")
		else:
			trigger_ability_1()
	elif event.is_action_pressed("ability_core_2"):
		if trainer_command_mode:
			trainer_command_input.emit("recall")
		else:
			trigger_ability_core_2()
	elif event.is_action_pressed("ability_2"):
		if trainer_command_mode:
			trainer_command_input.emit("burst")
		else:
			trigger_ability_2()
	elif event.is_action_pressed("pet_creature"):
		trigger_pet()
	elif event.is_action_pressed("switch_1"):
		if trainer_command_mode:
			squad_slot_hotkey_pressed.emit(0)
		else:
			switch_to_specimen(0)
	elif event.is_action_pressed("switch_2"):
		if trainer_command_mode:
			squad_slot_hotkey_pressed.emit(1)
		else:
			switch_to_specimen(1)
	elif event.is_action_pressed("switch_3"):
		if trainer_command_mode:
			squad_slot_hotkey_pressed.emit(2)
		else:
			switch_to_specimen(2)
	elif event.is_action_pressed("toggle_inspect"):
		toggle_inspect_mode()


var _world_sim_active: bool = true
var _cam_raycast_tick: int = 0
var _last_cam_ray_pos: Vector3 = Vector3(1e6, 1e6, 1e6)
var _last_cam_ray_rot: Vector2 = Vector2(1e6, 1e6)


func set_world_simulation_active(active: bool) -> void:
	_world_sim_active = active
	set_physics_process(active)
	if not active and not _focus_active and _focus_blend > 0.0:
		# The pull-out cannot finish while paused: land it now so depth of field never lingers.
		_snap_interaction_focus_off()


func _physics_process(delta: float) -> void:
	if not _world_sim_active:
		return
	cd_dash = maxf(0.0, cd_dash - delta)
	if _perfect_dodge_guard_cd > 0.0:
		_perfect_dodge_guard_cd = maxf(0.0, _perfect_dodge_guard_cd - delta)

	# Decay 3-hit combo chain reset window (1.15s)
	if _combo_reset_timer > 0.0:
		_combo_reset_timer = maxf(0.0, _combo_reset_timer - delta)
		if _combo_reset_timer <= 0.0 and dag_executor.cast_state == "IDLE":
			_combo_step = 0

	# Decay Perfect Dodge Counter Window (2.2s)
	if _counter_ready_timer > 0.0:
		_counter_ready_timer = maxf(0.0, _counter_ready_timer - delta)
		if _counter_ready_timer <= 0.0:
			counter_window_changed.emit(false, 0.0)

	# Decay incoming Rival attack threat window
	if _incoming_threat_active:
		_incoming_threat_timer -= delta
		if _incoming_threat_timer <= -0.25:
			_incoming_threat_active = false

	# Step Tier A integer Ability DAG Executor at 60 Hz fixed physics ticks!
	var active_slot_now: String = dag_executor.active_slot
	var live_flags: int = -1
	if dag_executor.cast_state == "WINDUP" and dag_executor.phase_ticks_remaining <= 1:
		live_flags = _resolve_context_flags(active_slot_now)
	var fired_results := dag_executor.step_ticks(1, live_flags)
	_sync_cooldown_mirrors()
	for exec_res in fired_results:
		_dispatch_dag_execution(exec_res)

	# Flush input-buffered strike/ability on first ready tick for buttery ZZZ responsiveness
	if not _buffered_slot.is_empty():
		_buffer_timer = maxf(0.0, _buffer_timer - delta)
		if _buffer_timer <= 0.0:
			_buffered_slot = ""
		elif dag_executor.can_cast(_buffered_slot):
			var next_slot: String = _buffered_slot
			var next_flags: int = _buffered_flags
			_buffered_slot = ""
			_buffer_timer = 0.0
			trigger_ability_slot(next_slot, next_flags)

	# Passive Poise & gentle out-of-danger Coherence recovery
	if _brace_timer > 0.0:
		_brace_timer = maxf(0.0, _brace_timer - delta)
	var poise_regen_rate: float = 14.0 if _brace_timer > 0.0 else 6.5
	if poise < poise_max:
		poise = minf(poise_max, poise + poise_regen_rate * delta)
	if coherence < coherence_max:
		coherence = minf(coherence_max, coherence + 1.5 * delta)

	# Coyote time & buffered jump execution for crisp responsive jumping
	if is_on_floor():
		_coyote_timer = COYOTE_TIME_S
	else:
		_coyote_timer = maxf(0.0, _coyote_timer - delta)
	if _jump_buffer_timer > 0.0:
		_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - delta)
		if is_on_floor() or _coyote_timer > 0.0:
			trigger_jump()

	# Shift-to-Sprint + Stamina Drain / Smooth Regeneration
	var shift_down: bool = controls_active and not _inspect_mode and (_sprint_key_held or Input.is_key_pressed(KEY_SHIFT))
	var raw_move_now: Vector3 = _read_move_input_world() if (controls_active and not _inspect_mode) else Vector3.ZERO
	var wants_sprint: bool = shift_down and raw_move_now.length_squared() > 0.02 and _dash_timer <= 0.0
	if wants_sprint and not stamina_exhausted and stamina > 0.25:
		is_sprinting = true
		stamina = maxf(0.0, stamina - STAMINA_SPRINT_DRAIN_PER_S * delta)
		_stamina_regen_delay = STAMINA_REGEN_DELAY_S
		if stamina <= 0.25:
			stamina = 0.0
			stamina_exhausted = true
			is_sprinting = false
	else:
		is_sprinting = false
		if _stamina_regen_delay > 0.0:
			_stamina_regen_delay = maxf(0.0, _stamina_regen_delay - delta)
		elif stamina < stamina_max:
			stamina = minf(stamina_max, stamina + STAMINA_REGEN_PER_S * delta)
			if stamina_exhausted and stamina >= STAMINA_EXHAUST_RECOVERY_THRESHOLD:
				stamina_exhausted = false
	stamina_changed.emit(stamina, stamina_max, is_sprinting, stamina_exhausted)

	# Object-Driven Locomotion Feel (`ROLLER_DRIFTER`, `HOVER_GLIDER`, `SPRINGER_HOPPER`, `ANCHOR_FORTRESS`, `SCUTTLER_TETHER`)
	var use_obj_feel: bool = (not trainer_command_mode and locomotion_profile != null)
	var sprint_mult: float = SPRINT_SPEED_MULT if is_sprinting else 1.0
	var eff_speed_mult: float = (float(locomotion_profile.get("speed_mult")) if use_obj_feel else 1.0) * sprint_mult * clampf(external_slow_mult, 0.35, 1.35)
	var eff_accel: float = float(locomotion_profile.get("accel_rate")) if use_obj_feel else 12.0
	var eff_decel: float = float(locomotion_profile.get("decel_rate")) if use_obj_feel else 10.0
	var eff_turn: float = float(locomotion_profile.get("turn_rate")) if use_obj_feel else 11.0
	var eff_cast_mult: float = float(locomotion_profile.get("cast_move_mult")) if use_obj_feel else 0.45
	var eff_bank: float = float(locomotion_profile.get("bank_lean_rad")) if use_obj_feel else 0.0
	var dash_arc_y: float = 0.0
	var target_bank: float = 0.0

	# Movement, object-signature dash & Combo / DashMod ability lunge
	if _dash_timer > 0.0:
		_dash_timer = maxf(0.0, _dash_timer - delta)
		velocity.x = _dash_dir.x * _dash_speed * clampf(external_slow_mult, 0.55, 1.25)
		velocity.z = _dash_dir.z * _dash_speed * clampf(external_slow_mult, 0.55, 1.25)
		var dash_prog: float = 1.0 - clampf(_dash_timer / maxf(_dash_duration_active, 0.05), 0.0, 1.0)
		if _dash_arc_active_h > 0.01:
			dash_arc_y = sin(dash_prog * PI) * _dash_arc_active_h
		if _dash_timer <= 0.0:
			_dash_is_dodge_iframe = false
			if _dash_pending_slam_r > 0.1:
				var slam_r: float = _dash_pending_slam_r
				_dash_pending_slam_r = 0.0
				dash_slam_landed.emit(global_position, slam_r, _dash_active_kind)
	else:
		var move_dir := _read_move_input_world() if controls_active else Vector3.ZERO
		if _inspect_mode:
			move_dir = Vector3.ZERO
		var cast_speed_mult: float = eff_cast_mult if dag_executor.cast_state == "WINDUP" else 1.0
		if move_dir.length_squared() > 0.01:
			var tgt_vx: float = move_dir.x * move_speed * eff_speed_mult * cast_speed_mult
			var tgt_vz: float = move_dir.z * move_speed * eff_speed_mult * cast_speed_mult
			velocity.x = lerpf(velocity.x, tgt_vx, clampf(delta * eff_accel, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, tgt_vz, clampf(delta * eff_accel, 0.0, 1.0))
			var target_yaw: float = atan2(move_dir.x, move_dir.z)
			var yaw_diff: float = angle_difference(_facing_yaw, target_yaw)
			target_bank = clampf(-yaw_diff * eff_bank * 1.8, -eff_bank, eff_bank)
			_facing_yaw = lerp_angle(_facing_yaw, target_yaw, clampf(delta * eff_turn, 0.0, 1.0))
		else:
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * eff_decel, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * eff_decel, 0.0, 1.0))
			# While locked-on and standing ready, subtly keep facing the Rival!
			if is_locked_on() and _lock_on_target != null and not _inspect_mode:
				var to_t: Vector3 = _lock_on_target.global_position - global_position
				to_t.y = 0.0
				if to_t.length_squared() > 0.04:
					_facing_yaw = lerp_angle(_facing_yaw, atan2(to_t.x, to_t.z), clampf(delta * 9.0, 0.0, 1.0))

	if not is_on_floor():
		var grav: float = GRAVITY_RISE if velocity.y > 0.0 else GRAVITY_FALL
		velocity.y -= grav * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0

	move_and_slide()
	# Seamless 4-District Manhattan & Tokyo traversal without invisible walls!
	global_position.x = clampf(global_position.x, _world_min_x, _world_max_x)
	global_position.z = clampf(global_position.z, _world_min_z, _world_max_z)
	if _court_clamp_active:
		var rel_c := Vector2(global_position.x - _court_center.x, global_position.z - _court_center.z)
		if rel_c.length() > _court_radius_m:
			rel_c = rel_c.normalized() * _court_radius_m
			global_position.x = _court_center.x + rel_c.x
			global_position.z = _court_center.z + rel_c.y

	if rig_driver != null:
		var visual_yaw: float = _facing_yaw
		if _spin_accent_timer > 0.0:
			_spin_accent_timer = maxf(0.0, _spin_accent_timer - delta)
			var spin_p: float = 1.0 - (_spin_accent_timer / maxf(_spin_accent_duration, 0.01))
			var eased_spin: float = 1.0 - pow(1.0 - clampf(spin_p, 0.0, 1.0), 2.2)
			visual_yaw += TAU * eased_spin * _spin_accent_dir
		_visual_bank_roll = lerpf(_visual_bank_roll, target_bank, clampf(delta * 10.0, 0.0, 1.0))
		rig_driver.position.y = dash_arc_y
		rig_driver.rotation.y = visual_yaw
		rig_driver.rotation.z = _visual_bank_roll
		var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
		rig_driver.set_locomotion_speed(horiz_speed)
		if rig_driver.has_method("set_motion_wind_vector"):
			rig_driver.set_motion_wind_vector(velocity, _visual_bank_roll * 9.0, velocity.y + dash_arc_y * 4.5)

	_update_camera(delta)


# -----------------------------------------------------------------------------
# Internal AAA Combat Helpers (Combo Scaling, Perfect Dodge, Soft Target Assist)
# -----------------------------------------------------------------------------

func _is_perfect_dodge_window_active() -> bool:
	# 1. Explicit incoming attack timing window via notify_rival_attack_incoming()
	if _incoming_threat_active:
		if _incoming_threat_timer <= PERFECT_DODGE_INCOMING_WINDOW_S + 0.06 and _incoming_threat_timer >= -0.20:
			return true
		var horiz_d: float = Vector2(
			global_position.x - _incoming_threat_origin.x,
			global_position.z - _incoming_threat_origin.z
		).length()
		if _incoming_threat_timer <= 0.90 and horiz_d <= _incoming_threat_radius + 5.2:
			return true

	# 2. Live query on tracked Rival / Lock-On target's active telegraph!
	var tgt := _resolve_combat_target()
	if tgt != null and tgt.has_method("is_telegraphing_attack"):
		if bool(tgt.call("is_telegraphing_attack")):
			var dist_t: float = Vector2(
				tgt.global_position.x - global_position.x,
				tgt.global_position.z - global_position.z
			).length()
			if dist_t <= 12.5:
				return true
	return false


func _activate_perfect_dodge() -> bool:
	if _perfect_dodge_guard_cd > 0.0:
		return false
	_perfect_dodge_guard_cd = 0.48
	_counter_ready_timer = COUNTER_WINDOW_S
	_incoming_threat_active = false
	cd_dash = minf(cd_dash, 0.45)

	if rig_driver != null:
		rig_driver.trigger_status_glow(Color(0.42, 0.96, 1.0), 1.0)
		rig_driver.trigger_squash_impulse(1.28)

	add_camera_trauma(0.28)
	trigger_camera_fov_kick(CAMERA_PERFECT_DODGE_FOV, PERFECT_DODGE_SLOWMO_DURATION_S)

	perfect_dodge_triggered.emit(global_position)
	perfect_dodge_slowmo_requested.emit(PERFECT_DODGE_SLOWMO_DURATION_S, PERFECT_DODGE_SLOWMO_SCALE)
	counter_window_changed.emit(true, _counter_ready_timer)
	return true


func _apply_basic_combo_motion(step: int, fwd: Vector3, primary_ch: String) -> void:
	# Subtle magnetic gap-close if target is in melee lunge distance (1.7m - 5.2m)
	var tgt := _resolve_combat_target()
	var lunge_boost: float = 0.0
	if tgt != null:
		var d: float = Vector2(tgt.global_position.x - global_position.x, tgt.global_position.z - global_position.z).length()
		if d > 1.7 and d <= 5.4:
			lunge_boost = clampf((d - 1.35) * 1.65, 0.0, 5.2)

	match step:
		1:
			# Hit 1 - Quick Jab / Rim Tap: snappy forward hop!
			_trigger_attack_lunge(fwd, 4.8 + lunge_boost, 0.11, 2.3)
			if rig_driver != null:
				rig_driver.trigger_squash_impulse(0.86)
		2:
			# Hit 2 - Cross Sweep: crisp spinning arc lunge!
			_trigger_attack_lunge(fwd, 6.4 + lunge_boost, 0.14, 1.6)
			_spin_accent_duration = 0.22
			_spin_accent_timer = 0.22
			_spin_accent_dir = 1.0
			if rig_driver != null:
				rig_driver.trigger_squash_impulse(0.78)
				rig_driver.trigger_status_glow(_channel_tint(primary_ch), 0.65)
		_:
			# Hit 3 - Impact Finisher: dramatic leap/slam!
			_trigger_attack_lunge(fwd, 7.8 + lunge_boost, 0.18, 4.4)
			if rig_driver != null:
				rig_driver.trigger_squash_impulse(0.68)
				rig_driver.trigger_status_glow(_channel_tint(primary_ch), 0.92)


func _trigger_attack_lunge(dir: Vector3, speed: float, duration_s: float, hop_vy: float = 0.0) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length_squared() < 0.001:
		flat = _get_facing_forward()
	else:
		flat = flat.normalized()
	_dash_dir = flat
	_dash_speed = speed
	_dash_timer = duration_s
	_dash_is_dodge_iframe = false
	if hop_vy > 0.0 and is_on_floor():
		velocity.y = hop_vy


func _trigger_counter_gap_close() -> void:
	var tgt := _resolve_combat_target()
	var fwd := _get_facing_forward()
	if tgt != null:
		var to_t: Vector3 = tgt.global_position - global_position
		to_t.y = 0.0
		var dist: float = to_t.length()
		if dist > 0.2 and dist <= 10.5:
			fwd = to_t / dist
			_facing_yaw = atan2(fwd.x, fwd.z)
			var close_dist: float = maxf(1.2, dist - 1.25)
			var dur: float = 0.14
			_trigger_attack_lunge(fwd, clampf(close_dist / dur, 10.0, 32.0), dur, 2.8)
			return
	_trigger_attack_lunge(fwd, 13.5, 0.15, 2.8)


func _apply_soft_target_assist(max_range_m: float) -> void:
	var tgt := _resolve_combat_target()
	if tgt == null:
		return
	var to_t: Vector3 = tgt.global_position - global_position
	to_t.y = 0.0
	var dist: float = to_t.length()
	if dist > 0.12 and dist <= max_range_m:
		_facing_yaw = atan2(to_t.x, to_t.z)


func _resolve_combat_target() -> Node3D:
	if is_locked_on():
		return _lock_on_target
	if _soft_target != null and is_instance_valid(_soft_target):
		return _soft_target
	return _resolve_best_lock_on_candidate()


func _resolve_best_lock_on_candidate() -> Node3D:
	if _soft_target != null and is_instance_valid(_soft_target):
		return _soft_target
	var p := get_parent()
	if p == null:
		return null
	var best: Node3D = null
	var best_d_sq: float = 28.0 * 28.0
	for child in p.get_children():
		if child == self or not (child is Node3D):
			continue
		if child.has_method("get_lock_on_world_pos") or child.has_method("apply_dag_hit"):
			var c3 := child as Node3D
			var d_sq: float = Vector2(c3.global_position.x - global_position.x, c3.global_position.z - global_position.z).length_squared()
			if d_sq < best_d_sq:
				best_d_sq = d_sq
				best = c3
	if best != null:
		_soft_target = best
	return best


@warning_ignore("integer_division")
func _dispatch_dag_execution(exec_res: DAGExecutor.AbilityExecutionResult) -> void:
	# Final crisp soft-facing snap on impact frame so attacks connect cleanly
	_apply_soft_target_assist(SOFT_ASSIST_RANGE_M)

	var fwd := _get_facing_forward()
	var range_m: float = clampf(float(exec_res.range_mm) / 1000.0, 2.0, 12.0)
	var radius_m: float = clampf(float(exec_res.radius_mm) / 1000.0, 1.0, 6.0)
	var origin: Vector3 = _compute_targeting_origin(exec_res, fwd, range_m)

	var combo_step: int = _pending_combo_step if exec_res.slot == "basic" else 0
	var is_counter: bool = _pending_is_counter if exec_res.slot == "basic" else false
	_pending_is_counter = false

	# Deterministic Tier A integer scaling (per-mille) for 3-hit combo & Perfect Dodge Counter!
	var coh_mult_milli: int = 1000
	var poi_mult_milli: int = 1000
	var kb_mult_milli: int = 1000
	var radius_bonus_m: float = 0.0
	var hitstop_kind: String = "light"
	var combo_label: String = exec_res.display_name

	if is_counter:
		coh_mult_milli = 1750
		poi_mult_milli = 1750
		kb_mult_milli = 1450
		radius_bonus_m = 0.85
		hitstop_kind = "counter"
		combo_label = "COUNTER SHATTER!"
	elif exec_res.slot == "basic":
		match combo_step:
			1:
				coh_mult_milli = 1000
				poi_mult_milli = 1000
				kb_mult_milli = 1000
				radius_bonus_m = 0.0
				hitstop_kind = "light"
				combo_label = exec_res.display_name
			2:
				coh_mult_milli = 1080
				poi_mult_milli = 1150
				kb_mult_milli = 1120
				radius_bonus_m = 0.35
				hitstop_kind = "medium"
				combo_label = "CROSS SWEEP"
			_:
				coh_mult_milli = 1250
				poi_mult_milli = 1350
				kb_mult_milli = 1350
				radius_bonus_m = 0.65
				hitstop_kind = "heavy"
				combo_label = "IMPACT FINISHER!"
	elif exec_res.slot == "signature":
		hitstop_kind = "heavy"
	else:
		hitstop_kind = "medium"

	var scaled_coh_milli: int = (exec_res.coherence_damage_milli * coh_mult_milli) / 1000
	var scaled_poi_milli: int = (exec_res.poise_damage_milli * poi_mult_milli) / 1000
	var scaled_kb_mm: int = (exec_res.knockback_mm * kb_mult_milli) / 1000
	var final_radius_m: float = radius_m + radius_bonus_m

	# Execute authentic DashMod displacement impulse when present in the fired DAG!
	if exec_res.dash_displacement_mm > 0:
		var dash_dist_m: float = clampf(float(exec_res.dash_displacement_mm) / 1000.0, 1.0, 8.0)
		var dash_dur_s: float = clampf(float(exec_res.total_active_ticks) / 60.0, 0.14, 0.36)
		_dash_dir = fwd
		_dash_timer = dash_dur_s
		_dash_speed = dash_dist_m / dash_dur_s
		_dash_is_dodge_iframe = false

	# Pose, glow & camera zoom-punch scaled cleanly by ability slot / combo step
	var pose_dur: float = clampf(float(exec_res.total_active_ticks + exec_res.total_recovery_ticks) / 60.0, 0.28, 0.65)
	if rig_driver != null:
		rig_driver.trigger_attack_pose(pose_dur)
		var glow_col: Color = Color(0.45, 0.96, 1.0) if is_counter else _channel_tint(exec_res.primary_channel)
		rig_driver.trigger_status_glow(glow_col, 1.0 if (is_counter or combo_step == 3) else 0.72)

	if is_counter:
		add_camera_trauma(0.52)
		trigger_camera_fov_kick(46.2, 0.26)
		trigger_directional_hit_nudge(fwd, 0.24)
	else:
		match exec_res.slot:
			"basic":
				if combo_step == 3:
					add_camera_trauma(0.44)
					trigger_camera_fov_kick(47.2, 0.22)
					trigger_directional_hit_nudge(fwd, 0.18)
				elif combo_step == 2:
					add_camera_trauma(0.26)
					trigger_camera_fov_kick(54.4, 0.15)
				else:
					add_camera_trauma(0.18)
					trigger_camera_fov_kick(53.2, 0.11)
			"core_1":
				add_camera_trauma(0.28)
				trigger_camera_fov_kick(54.0, 0.16)
			"core_2":
				add_camera_trauma(0.26)
				trigger_camera_fov_kick(54.0, 0.16)
			"signature":
				add_camera_trauma(0.46)
				trigger_camera_fov_kick(48.2, 0.24)
				trigger_directional_hit_nudge(fwd, 0.22)

	var exec_dict: Dictionary = exec_res.to_dict()
	exec_dict["coherence_damage_milli"] = scaled_coh_milli
	exec_dict["poise_damage_milli"] = scaled_poi_milli
	exec_dict["knockback_mm"] = scaled_kb_mm
	exec_dict["origin"] = origin
	exec_dict["caster_position"] = global_position
	exec_dict["forward"] = fwd
	exec_dict["range_m"] = range_m
	exec_dict["radius_m"] = final_radius_m
	exec_dict["surface_tags"] = exec_dict["applied_surface_tags"]
	exec_dict["combo_step"] = combo_step
	exec_dict["is_counter_strike"] = is_counter
	exec_dict["combo_label"] = combo_label
	exec_dict["hitstop_kind"] = hitstop_kind

	ability_dag_executed.emit(exec_dict)

	if exec_res.slot == "basic" or is_counter:
		combo_hit_landed.emit(combo_step, is_counter, origin)

	# Backward-compatible signal for legacy listeners
	var compat_mag: int = maxi(exec_res.max_magnitude_milli, 1500)
	ability_dispatched.emit(
		origin,
		fwd,
		exec_res.primary_channel,
		compat_mag,
		range_m,
		final_radius_m,
		exec_res.display_name
	)


func _compute_targeting_origin(
	exec_res: DAGExecutor.AbilityExecutionResult,
	fwd: Vector3,
	range_m: float
) -> Vector3:
	match exec_res.targeting_mode:
		"self":
			return global_position
		"melee_arc":
			return global_position + fwd * minf(range_m * 0.58, 2.2)
		"dash_vector":
			var d_m: float = float(exec_res.dash_displacement_mm) / 1000.0
			return global_position + fwd * minf(maxf(d_m, 2.2), range_m)
		"line_projectile":
			return global_position + fwd * minf(range_m * 0.48, 4.4)
		"cone_ground":
			return global_position + fwd * minf(range_m * 0.52, 3.6)
		"point_aoe":
			return global_position + fwd * minf(range_m * 0.42, 2.8)
		_:
			return global_position + fwd * minf(range_m * 0.50, 3.0)


func _resolve_context_flags(slot: String) -> int:
	if _context_flags_provider.is_valid():
		var argc: int = _context_flags_provider.get_argument_count()
		if argc >= 3:
			return int(_context_flags_provider.call(global_position, _get_facing_forward(), slot))
		elif argc == 1:
			return int(_context_flags_provider.call(slot))
		return int(_context_flags_provider.call())
	return combat_context_flags


func _sync_cooldown_mirrors() -> void:
	cd_strike = float(dag_executor.get_cooldown_remaining_ticks("basic")) / 60.0
	cd_ab1 = float(dag_executor.get_cooldown_remaining_ticks("core_1")) / 60.0
	cd_core_2 = float(dag_executor.get_cooldown_remaining_ticks("core_2")) / 60.0
	cd_ab2 = float(dag_executor.get_cooldown_remaining_ticks("signature")) / 60.0


func _ability_primary_channel(ab: Dictionary) -> String:
	var nodes: Array = ab.get("dag", {}).get("nodes", [])
	if not nodes.is_empty() and typeof(nodes[0]) == TYPE_DICTIONARY:
		return String((nodes[0] as Dictionary).get("channel", "Kinetic"))
	var tags: Array = ab.get("channel_tags", ["Kinetic"])
	return String(tags[0]) if not tags.is_empty() else "Kinetic"


func _channel_tint(channel: String) -> Color:
	match channel:
		"Electric":
			return Color(0.35, 0.90, 1.0)
		"Thermal":
			return Color(1.0, 0.48, 0.22)
		"Fluid":
			return Color(0.35, 0.78, 1.0)
		"Acoustic":
			return Color(0.96, 0.80, 0.36)
		"Optical":
			return Color(0.76, 0.82, 1.0)
		_:
			return Color(0.94, 0.78, 0.56)


func _is_in_virtual_thumbstick_zone(screen_pos: Vector2) -> bool:
	var vp := get_viewport()
	var vp_size := vp.get_visible_rect().size if vp != null else Vector2(1280.0, 720.0)
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		vp_size = Vector2(1280.0, 720.0)
	return screen_pos.x < vp_size.x * 0.36 and screen_pos.y > vp_size.y * 0.45


func _read_move_input_world() -> Vector3:
	var raw: Vector2
	if _virtual_move_input.length_squared() > 0.01:
		raw = _virtual_move_input.limit_length(1.0)
	else:
		raw = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if raw.length_squared() < 0.01:
		return Vector3.ZERO
	var cam_basis := Basis(Vector3.UP, _cam_yaw)
	var fwd := -cam_basis.z
	var right := cam_basis.x
	var dir := (right * raw.x + fwd * (-raw.y))
	dir.y = 0.0
	if dir.length_squared() <= 0.0001:
		return Vector3.ZERO
	return dir.normalized() * clampf(raw.length(), 0.0, 1.0)


func _get_facing_forward() -> Vector3:
	return Vector3(sin(_facing_yaw), 0.0, cos(_facing_yaw)).normalized()


func _setup_collider() -> void:
	_collider_shape = CollisionShape3D.new()
	_collider_shape.name = "PlayerCapsuleCollider"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 0.92
	_collider_shape.shape = cap
	_collider_shape.position = Vector3(0.0, 0.46, 0.0)
	add_child(_collider_shape)


func _setup_camera_rig() -> void:
	_cam_pivot = Node3D.new()
	_cam_pivot.name = "CameraOrbitPivot"
	_cam_pivot.position = Vector3(0.0, 1.05, 0.0)
	add_child(_cam_pivot)

	_cam_spring = SpringArm3D.new()
	_cam_spring.name = "CameraSpringArm"
	_cam_spring.spring_length = _cam_zoom_distance
	_cam_spring.collision_mask = 1 | 2
	_cam_spring.margin = 0.22
	var cam_sphere := SphereShape3D.new()
	cam_sphere.radius = 0.24
	_cam_spring.shape = cam_sphere
	_cam_spring.add_excluded_object(get_rid())
	_cam_pivot.add_child(_cam_spring)

	_cam_tip = CameraSpringTip.new()
	_cam_tip.name = "CameraSpringTip"
	_cam_tip.settled = _sync_camera_to_rig
	_cam_spring.add_child(_cam_tip)

	_camera = Camera3D.new()
	_camera.name = "MainCamera"
	_camera.fov = CAMERA_BASE_FOV
	_camera.far = 1400.0
	_camera.current = true
	add_child(_camera)
	_camera.global_transform = _cam_tip.global_transform


func _sample_continuous_camera_orbit(delta: float) -> void:
	if not controls_active or _inspect_mode:
		return

	# 1. Keyboard Arrow-Key Camera Orbit ([<-]/[->] & [Up]/[Down])
	var arrow_x: float = _cam_arrow_input.x
	var arrow_y: float = _cam_arrow_input.y
	if absf(arrow_x) < 0.01 and absf(arrow_y) < 0.01:
		if Input.is_key_pressed(KEY_LEFT):
			arrow_x -= 1.0
		if Input.is_key_pressed(KEY_RIGHT):
			arrow_x += 1.0
		if Input.is_key_pressed(KEY_UP):
			arrow_y -= 1.0
		if Input.is_key_pressed(KEY_DOWN):
			arrow_y += 1.0
	if absf(arrow_x) > 0.01 or absf(arrow_y) > 0.01:
		apply_manual_camera_orbit(-arrow_x * CAM_ARROW_YAW_SPEED * delta, -arrow_y * CAM_ARROW_PITCH_SPEED * delta)

	# 2. Gamepad Right-Stick Camera Orbit (with smooth deadzone)
	var gp_x: float = _cam_gamepad_input.x
	var gp_y: float = _cam_gamepad_input.y
	if absf(gp_x) < 0.01 and absf(gp_y) < 0.01:
		var pads := Input.get_connected_joypads()
		if not pads.is_empty():
			var jid: int = int(pads[0])
			gp_x = Input.get_joy_axis(jid, JOY_AXIS_RIGHT_X)
			gp_y = Input.get_joy_axis(jid, JOY_AXIS_RIGHT_Y)
	var gp_vec := Vector2(gp_x, gp_y)
	if gp_vec.length() > CAM_GAMEPAD_DEADZONE:
		var norm_mag: float = clampf((gp_vec.length() - CAM_GAMEPAD_DEADZONE) / (1.0 - CAM_GAMEPAD_DEADZONE), 0.0, 1.0)
		var scaled := gp_vec.normalized() * norm_mag
		apply_manual_camera_orbit(-scaled.x * CAM_GAMEPAD_YAW_SPEED * delta, -scaled.y * CAM_GAMEPAD_PITCH_SPEED * delta)


func _update_camera(delta: float) -> void:
	if _cam_pivot == null or _cam_spring == null:
		return

	if _manual_cam_pause_timer > 0.0:
		_manual_cam_pause_timer = maxf(0.0, _manual_cam_pause_timer - delta)
	if _recenter_snap_timer > 0.0:
		_recenter_snap_timer = maxf(0.0, _recenter_snap_timer - delta)

	_sample_continuous_camera_orbit(delta)

	var target_len: float = 2.6 if _inspect_mode else clampf(_cam_zoom_distance + _raid_len_add, CAM_ZOOM_MIN_M, CAM_ZOOM_MAX_M)
	var target_pitch: float = -0.18 if _inspect_mode else _cam_pitch
	var pivot_bias: Vector3 = Vector3.ZERO

	if _inspect_mode:
		_cam_yaw += delta * 0.28
	elif is_locked_on() and _lock_on_target != null and not _dragging_cam and _manual_cam_pause_timer <= 0.0:
		# Heroic dual-framing Lock-On camera (ZZZ / Pokkén over-the-shoulder framing!)
		var target_pos: Vector3 = _lock_on_target.global_position
		if _lock_on_target.has_method("get_lock_on_world_pos"):
			target_pos = _lock_on_target.call("get_lock_on_world_pos")
		var to_tgt: Vector3 = target_pos - global_position
		var horiz := Vector3(to_tgt.x, 0.0, to_tgt.z)
		var dist: float = horiz.length()
		if dist > 0.4 and dist < 28.0:
			var desired_cam_yaw: float = atan2(-horiz.x, -horiz.z) + 0.16
			_cam_yaw = lerp_angle(_cam_yaw, desired_cam_yaw, 1.0 - exp(-6.2 * delta))
			target_len = clampf(5.7 + dist * 0.22, CAM_ZOOM_MIN_M, CAM_ZOOM_MAX_M)
			target_pitch = -0.28
			pivot_bias = horiz.normalized() * minf(dist * 0.16, 1.15)
		elif dist >= 28.0:
			set_lock_on_target(null)
	elif controls_active and not _dragging_cam and _manual_cam_pause_timer <= 0.0 and _recenter_snap_timer <= 0.0:
		# Smart Auto-Follow Turn Assist: gently glides camera behind heading when turning with A/D
		# (automatically paused for 1.2s after ANY manual camera input so it NEVER fights the player!)
		var raw_move: Vector2 = _virtual_move_input if _virtual_move_input.length_squared() > 0.01 else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
		if absf(raw_move.x) > 0.14 and horiz_speed > 0.4:
			var behind_yaw: float = wrapf(_facing_yaw + PI, -PI, PI)
			var follow_w: float = clampf(absf(raw_move.x), 0.2, 1.0)
			_cam_yaw = lerp_angle(_cam_yaw, behind_yaw, 1.0 - exp(-CAM_AUTO_FOLLOW_RATE * follow_w * delta))

	# Raycast occlusion safety supplement paired with SpringArm3D shape sweep (throttled when stationary!)
	var world_3d := get_world_3d()
	var effective_len: float = _last_occluded_cam_dist if _last_occluded_cam_dist > 0.1 else target_len
	if world_3d != null and not _inspect_mode:
		_cam_raycast_tick += 1
		var cur_rot := Vector2(_cam_pivot.rotation.x, _cam_pivot.rotation.y)
		var cam_moved: bool = (
			_cam_pivot.global_position.distance_squared_to(_last_cam_ray_pos) > 0.0025
			or cur_rot.distance_squared_to(_last_cam_ray_rot) > 0.0004
			or absf(target_len - _last_occluded_cam_dist) > 0.05
		)
		if cam_moved or (_cam_raycast_tick % 6 == 0):
			var back_dir := (Basis(Vector3.UP, _cam_pivot.rotation.y) * Basis(Vector3.RIGHT, _cam_pivot.rotation.x)).z
			effective_len = compute_occluded_camera_distance(
				world_3d.direct_space_state,
				_cam_pivot.global_position,
				back_dir,
				target_len
			)
			_last_cam_ray_pos = _cam_pivot.global_position
			_last_cam_ray_rot = cur_rot
	else:
		effective_len = target_len
	_last_occluded_cam_dist = effective_len

	# Frame-rate-independent smooth exponential damping (snappier when occluding inward or recentering!)
	var len_rate: float = 16.0 if effective_len < _cam_spring.spring_length else 8.0
	_cam_spring.spring_length = lerpf(_cam_spring.spring_length, effective_len, 1.0 - exp(-len_rate * delta))

	# Smooth dynamic FOV kick (Sprint 52 -> 55.5; Perfect Dodge 52 -> 58 -> 52; Finisher/Counter 52 -> 47 -> 52)
	if _cam_fov_kick_timer > 0.0:
		_cam_fov_kick_timer = maxf(0.0, _cam_fov_kick_timer - delta)
		_cam_rig_fov = lerpf(_cam_rig_fov, _cam_fov_target, 1.0 - exp(-18.0 * delta))
	else:
		var rest_fov: float = CAMERA_SPRINT_FOV if is_sprinting else CAMERA_BASE_FOV
		_cam_rig_fov = lerpf(_cam_rig_fov, rest_fov, 1.0 - exp(-8.5 * delta))

	_cam_trauma = maxf(0.0, _cam_trauma - delta * 2.2)
	var shake: float = _cam_trauma * _cam_trauma * 0.16
	var offset_shake := Vector3(
		randf_range(-shake, shake),
		randf_range(-shake, shake),
		0.0
	)
	_directional_cam_nudge = _directional_cam_nudge.lerp(Vector3.ZERO, 1.0 - exp(-14.0 * delta))
	var default_piv_y: float = camera_pivot_y_override if camera_pivot_y_override > 0.0 else 1.15
	var base_pivot := Vector3(0.0, 0.85 if _inspect_mode else default_piv_y, 0.0) + pivot_bias + _directional_cam_nudge
	var rot_damp: float = 16.5 if _recenter_snap_timer > 0.0 else 12.5
	_cam_pivot.position = _cam_pivot.position.lerp(base_pivot, 1.0 - exp(-10.0 * delta)) + offset_shake
	_cam_pivot.rotation.y = lerp_angle(_cam_pivot.rotation.y, _cam_yaw, 1.0 - exp(-rot_damp * delta))
	_cam_pivot.rotation.x = lerpf(_cam_pivot.rotation.x, target_pitch, 1.0 - exp(-rot_damp * delta))

	# The camera itself is written once per tick by `_sync_camera_to_rig`, after the spring arm settles.
	_step_interaction_focus(delta)
