class_name CreatureRigDriver
extends Node3D
## Drives procedural breathing, squash-and-stretch impulse, periodic eye blink
## (`face_blink`), fierce combat expression (`face_fierce`), temperament idle
## motion, floating_construct levitation hover sway, GLB AnimationPlayer playback,
## and Pokémon-style live studio showcase animations & autonomous idle quirks.

const EvoMeshes = preload("res://creatures/evolution_stage_meshes.gd")

var specimen_id: String = ""
var display_name: String = ""
var rig_archetype: String = ""
var template_archetype: String = ""
var temperament: String = "curious"
var uniform_scale: float = 1.0

## When true (enabled on the Studio Turntable), drives autonomous Pokémon-style
## life quirks (curious tilts, mini-hops, stretches, attentive double-blinks).
var studio_alive_mode: bool = false

var model_root: Node3D = null
var body_mesh: MeshInstance3D = null
var eyes_mesh: MeshInstance3D = null
var anim_player: AnimationPlayer = null
var body_material: ShaderMaterial = null

# Object-Is-The-Body architecture state
var body_mode: String = "host_rig"
var face_archetype: String = ""
var limb_kit: String = ""
var is_floating_chassis: bool = false
var object_chassis_node: Node3D = null
var object_face_node: Node3D = null
var orbit_parts_root: Node3D = null

# 3-Stage Physical Evolution state (Stage I Awakened / II Tempered / III Ascended)
var evolution_stage: int = 1
var _base_uniform_scale: float = 1.0
var _evo_root: Node3D = null
var _evo_collar: Node3D = null
var _evo_crown: Node3D = null
var _evo_satellites: Node3D = null
var _evo_crown_base_y: float = 1.0
var _evo_collar_base_y: float = 0.42

var _face_nodes_cached: bool = false
var _face_eye_l: Node3D = null
var _face_eye_r: Node3D = null
var _face_pupil_l: Node3D = null
var _face_pupil_r: Node3D = null
var _face_lid_l: Node3D = null
var _face_lid_r: Node3D = null
var _face_happy_l: Node3D = null
var _face_happy_r: Node3D = null
var _face_lid_l_rest_y: float = 0.0
var _face_lid_r_rest_y: float = 0.0
var _face_pupil_l_rest_pos: Vector3 = Vector3.ZERO
var _face_pupil_r_rest_pos: Vector3 = Vector3.ZERO
var _face_blink_val: float = 0.0
var _stagger_expr_timer: float = 0.0
var _pet_happy_expr_timer: float = 0.0
var _last_expression_state: String = "neutral"

var _identity_locked: bool = false
var _locked_blueprint: Dictionary = {}
var _applied_blendshapes: Dictionary = {}
var _capsule_spec: Dictionary = {}

# Procedural animation state
var _time: float = 0.0
var _blink_timer: float = 2.2
var _blink_phase: float = 0.0
var _is_blinking: bool = false
var _double_blink_queued: bool = false
var _fierce_weight: float = 0.0
var _fierce_target: float = 0.0

var _squash_y: float = 1.0
var _squash_vel: float = 0.0
var _happy_bounce_t: float = 0.0
var _hit_flash_val: float = 0.0
var _status_intensity: float = 0.0
var _status_tint: Color = Color(0.25, 0.82, 1.0)
var _current_locomotion: String = "Idle_Breath"
var _action_lock_timer: float = 0.0

# Pokémon-style Studio Showcase Action State
var _showcase_kind: String = ""
var _showcase_elapsed: float = 0.0
var _showcase_duration: float = 0.0
var _showcase_phase_fired: bool = false
var _showcase_accent: Color = Color(1.0, 0.86, 0.56)
var _showcase_frozen: bool = false

# Autonomous Studio Idle Quirks State
var _quirk_cooldown: float = 3.8
var _quirk_kind: String = ""
var _quirk_elapsed: float = 0.0
var _quirk_duration: float = 0.0
var _quirk_dir: float = 1.0
var _last_quirk_idx: int = -1

# Cached Skeleton3D & Bone Indices for expressive subtle ear/head/tail accents
var _skeleton_cached: bool = false
var _skeleton: Skeleton3D = null
var _bone_head: int = -1
var _bone_ear_l: int = -1
var _bone_ear_r: int = -1
var _bone_tail_1: int = -1
var _bone_tail_2: int = -1
var _bone_wing_l: int = -1
var _bone_wing_r: int = -1
var _bone_rest_rots: Dictionary = {}
var _bones_accent_dirty: bool = false

# Phase 2 Tactile Secondary Motion & Wind Trail Sway
var _wind_speed_smooth: float = 0.0
var _wind_turn_smooth: float = 0.0
var _wind_vy_smooth: float = 0.0


func lock_identity(
	blueprint: Dictionary,
	applied_blendshapes: Dictionary,
	capsule_spec: Dictionary
) -> bool:
	if _identity_locked:
		return false
	_locked_blueprint = blueprint.duplicate(true)
	_applied_blendshapes = applied_blendshapes.duplicate(true)
	_capsule_spec = capsule_spec.duplicate(true)
	specimen_id = String(blueprint.get("specimen_id", ""))
	display_name = String(blueprint.get("display_name", ""))
	var tax: Dictionary = blueprint.get("taxonomy", {})
	rig_archetype = String(tax.get("rig_archetype", "biped_hopper"))
	if template_archetype.is_empty():
		template_archetype = String(capsule_spec.get("archetype", rig_archetype))
	var identity: Dictionary = blueprint.get("personal_identity", {})
	temperament = String(identity.get("temperament", "curious"))
	_identity_locked = true
	return true


func is_identity_locked() -> bool:
	return _identity_locked


func set_motion_wind_vector(world_vel: Vector3, turn_rate: float = 0.0, vertical_vel: float = 0.0) -> void:
	## Drives live secondary spring motion on creature ears, tails, wings, and Stage II/III ornaments!
	var h_spd: float = Vector2(world_vel.x, world_vel.z).length()
	_wind_speed_smooth = lerpf(_wind_speed_smooth, clampf(h_spd, 0.0, 14.0), 0.25)
	_wind_turn_smooth = lerpf(_wind_turn_smooth, clampf(turn_rate, -7.0, 7.0), 0.25)
	_wind_vy_smooth = lerpf(_wind_vy_smooth, clampf(vertical_vel, -10.0, 10.0), 0.25)


func get_blueprint() -> Dictionary:
	return _locked_blueprint.duplicate(true)


func get_applied_blendshapes() -> Dictionary:
	return _applied_blendshapes.duplicate(true)


func get_capsule_spec() -> Dictionary:
	return _capsule_spec.duplicate(true)


func _is_floating_construct() -> bool:
	return is_floating_chassis or template_archetype == "floating_construct" or rig_archetype == "floating_construct"


func get_face_expression_state() -> String:
	return _last_expression_state


func set_base_uniform_scale(sc: float) -> void:
	_base_uniform_scale = maxf(sc, 0.25)
	uniform_scale = _base_uniform_scale


func get_evolution_stage() -> int:
	return evolution_stage


func apply_evolution_stage_visuals(stage: int, blueprint: Dictionary = {}) -> void:
	## Applies sculpted pure-ArrayMesh Stage I / II / III physical evolution upgrades live!
	var st: int = clampi(stage, 1, 3)
	var prev_stage: int = evolution_stage
	evolution_stage = st
	var bp_ref: Dictionary = blueprint if not blueprint.is_empty() else _locked_blueprint
	if _base_uniform_scale <= 0.01:
		_base_uniform_scale = maxf(uniform_scale, 0.25)

	# Heroic stature growth: Stage I = 1.00x, Stage II = 1.06x, Stage III = 1.12x
	var stage_scale_mult: float = 1.0 if st == 1 else (1.06 if st == 2 else 1.12)
	uniform_scale = _base_uniform_scale * stage_scale_mult

	var mount_parent: Node3D = model_root if model_root != null else self
	var h_m: float = clampf(float(bp_ref.get("morphology", {}).get("height_m", 0.92)), 0.55, 1.45)
	var handles: Dictionary = EvoMeshes.build_stage_ornaments(mount_parent, st, bp_ref, h_m)
	_evo_root = handles.get("root", null) as Node3D
	_evo_collar = handles.get("collar", null) as Node3D
	_evo_crown = handles.get("crown", null) as Node3D
	_evo_satellites = handles.get("satellites", null) as Node3D
	if _evo_crown != null:
		_evo_crown_base_y = _evo_crown.position.y
	if _evo_collar != null:
		_evo_collar_base_y = _evo_collar.position.y

	if not _locked_blueprint.is_empty():
		var tax: Dictionary = _locked_blueprint.get("taxonomy", {}) as Dictionary
		tax["evolution_stage"] = st
		_locked_blueprint["taxonomy"] = tax

	if st > prev_stage and prev_stage >= 1:
		trigger_pet_reaction()
		_hit_flash_val = 0.65
		_status_tint = Color("#FFE394") if st == 3 else Color("#6EE7B7")
		_status_intensity = 0.85


func set_face_expression_preview(expr: String) -> void:
	## Deterministic expression trigger for Studio showcase & automated verification tests.
	match expr.strip_edges().to_lower():
		"happy", "pet_happy":
			_pet_happy_expr_timer = 1.2
			_stagger_expr_timer = 0.0
			_fierce_weight = 0.0
			_fierce_target = 0.0
			_face_blink_val = 0.0
		"squint", "windup", "fierce":
			_pet_happy_expr_timer = 0.0
			_stagger_expr_timer = 0.0
			_fierce_weight = 1.0
			_fierce_target = 1.0
			_face_blink_val = 0.0
		"stagger", "hit":
			_pet_happy_expr_timer = 0.0
			_stagger_expr_timer = 0.65
			_fierce_weight = 0.0
			_face_blink_val = 0.0
		"blink":
			_pet_happy_expr_timer = 0.0
			_stagger_expr_timer = 0.0
			_face_blink_val = 1.0
		_:
			_pet_happy_expr_timer = 0.0
			_stagger_expr_timer = 0.0
			_fierce_weight = 0.0
			_fierce_target = 0.0
			_face_blink_val = 0.0
	_update_object_face_expressions(0.0)


func _ready() -> void:
	process_priority = 10
	if anim_player != null and anim_player.has_animation("Idle_Breath"):
		anim_player.play("Idle_Breath")
	_blink_timer = randf_range(1.6, 3.6)
	_quirk_cooldown = randf_range(3.2, 5.4)


func _process(delta: float) -> void:
	if is_inside_tree() and not is_visible_in_tree():
		return
	step_procedural(delta)


func _ensure_skeleton_cache() -> void:
	if _skeleton_cached or model_root == null:
		return
	_skeleton_cached = true
	_skeleton = _find_skeleton(model_root)
	if _skeleton == null:
		return
	_bone_head = _skeleton.find_bone("Head")
	_bone_ear_l = _skeleton.find_bone("Ear_L")
	_bone_ear_r = _skeleton.find_bone("Ear_R")
	_bone_tail_1 = _skeleton.find_bone("Tail_01")
	_bone_tail_2 = _skeleton.find_bone("Tail_02")
	_bone_wing_l = _skeleton.find_bone("Wing_L_Upper")
	_bone_wing_r = _skeleton.find_bone("Wing_R_Upper")
	for bidx in [_bone_head, _bone_ear_l, _bone_ear_r, _bone_tail_1, _bone_tail_2, _bone_wing_l, _bone_wing_r]:
		if bidx >= 0:
			_bone_rest_rots[bidx] = _skeleton.get_bone_rest(bidx).basis.get_rotation_quaternion()


func _find_skeleton(node: Node) -> Skeleton3D:
	if node == null:
		return null
	if node is Skeleton3D:
		return node as Skeleton3D
	for c in node.get_children():
		var found := _find_skeleton(c)
		if found != null:
			return found
	return null


func play_clip(clip_name: String, blend: float = 0.10, speed: float = 1.0) -> void:
	## Public animation clip trigger (used by Photo Mode poses & cinematics).
	var clean_name := clip_name.strip_edges()
	if clean_name.is_empty():
		_return_to_idle()
		return
	_play_first_available_anim([clean_name, "Idle_Breath"], blend, speed)
	if clean_name.to_lower().contains("attack") or clean_name.to_lower().contains("strike"):
		_squash_y = 0.86
		_squash_vel = 3.2
		_fierce_target = 1.0
	elif clean_name.to_lower().contains("idle"):
		_fierce_target = 0.0


func _play_first_available_anim(candidates: Array[String], blend: float = 0.08, speed: float = 1.0) -> void:
	if anim_player == null:
		return
	for clip in candidates:
		if anim_player.has_animation(clip):
			anim_player.speed_scale = speed
			anim_player.play(clip, blend)
			_current_locomotion = clip
			return


func _return_to_idle() -> void:
	if anim_player != null and anim_player.has_animation("Idle_Breath"):
		if _current_locomotion != "Idle_Breath":
			anim_player.speed_scale = 1.0
			anim_player.play("Idle_Breath", 0.18)
			_current_locomotion = "Idle_Breath"


func trigger_studio_showcase(kind: String, accent_color: Color = Color(1.0, 0.86, 0.56)) -> void:
	var norm := kind.strip_edges().to_lower()
	_showcase_frozen = false
	_showcase_kind = norm
	_showcase_elapsed = 0.0
	_showcase_phase_fired = false
	_showcase_accent = accent_color
	_quirk_kind = ""
	_quirk_elapsed = 0.0

	match norm:
		"pet", "cry":
			_showcase_kind = "pet"
			_showcase_duration = 1.05
			_action_lock_timer = 0.95
			_fierce_target = 0.0
			_pet_happy_expr_timer = 1.15
			_is_blinking = true
			_blink_phase = 0.0
			_double_blink_queued = true
			trigger_squash_impulse(0.78)
			trigger_status_glow(accent_color, 0.52)
			_play_first_available_anim(["Idle_Breath"], 0.12, 1.35)
		"strike":
			_showcase_duration = 0.82
			_action_lock_timer = 0.78
			_fierce_target = 1.0
			trigger_squash_impulse(0.84)
			trigger_status_glow(accent_color, 0.62)
			_play_first_available_anim(["Stress_Squat", "Attack_Light", "Attack_Strike"], 0.06, 1.55)
		"special":
			_showcase_duration = 1.12
			_action_lock_timer = 1.08
			_fierce_target = 1.0
			trigger_squash_impulse(0.76)
			trigger_status_glow(accent_color, 0.84)
			_play_first_available_anim(["Stress_Squat", "Ability_Cast", "Attack_Strike"], 0.07, 1.25)
		"ultimate":
			_showcase_duration = 1.42
			_action_lock_timer = 1.38
			_fierce_target = 1.0
			trigger_squash_impulse(0.72)
			trigger_status_glow(accent_color, 0.95)
			_play_first_available_anim(["Stress_Squat"], 0.08, 1.05)
		"spin_dizzy":
			_showcase_duration = 1.08
			_action_lock_timer = 0.95
			_fierce_target = 0.0
			_is_blinking = true
			_blink_phase = 0.0
			_double_blink_queued = true
			trigger_squash_impulse(0.88)
			_play_first_available_anim(["Hit_React", "Idle_Breath"], 0.08, 1.15)
		_:
			_showcase_kind = ""
			_showcase_duration = 0.0


## Deterministic studio pose snap (used for crisp mid-action Metal 4.0 renders!).
func set_studio_showcase_pose_at(
	kind: String,
	normalized_t: float,
	accent_color: Color = Color(0.35, 0.88, 1.0)
) -> void:
	trigger_studio_showcase(kind, accent_color)
	if _showcase_duration <= 0.0:
		return
	var target_t: float = clampf(normalized_t, 0.0, 0.98) * _showcase_duration
	_showcase_elapsed = target_t
	_showcase_phase_fired = (normalized_t >= 0.25)
	_showcase_frozen = true

	if kind == "strike" or kind == "special" or kind == "ultimate":
		_fierce_target = 1.0
		_fierce_weight = 1.0
		_set_expression_blendshape("face_fierce", 1.0)
		_set_expression_blendshape("face_blink", 0.0)
		_is_blinking = false
		_status_tint = accent_color
		_status_intensity = 0.72 if kind == "strike" else (0.86 if kind == "special" else 0.96)
		_hit_flash_val = 0.22 if kind == "ultimate" else 0.08
		if anim_player != null:
			var clip_name: String = "Ability_Cast" if anim_player.has_animation("Ability_Cast") else "Attack_Strike"
			if anim_player.has_animation(clip_name):
				anim_player.play(clip_name, 0.0)
				var anim_len: float = anim_player.get_animation(clip_name).length
				anim_player.seek(anim_len * 0.44, true)
				anim_player.pause()
				_current_locomotion = clip_name
	elif kind == "pet" or kind == "cry":
		_fierce_target = 0.0
		_fierce_weight = 0.0
		_pet_happy_expr_timer = 1.0
		_set_expression_blendshape("face_fierce", 0.0)
		_set_expression_blendshape("face_blink", 0.72)
		_status_tint = accent_color
		_status_intensity = 0.48
	step_procedural(0.0)


func clear_studio_showcase_freeze() -> void:
	_showcase_frozen = false
	if anim_player != null and anim_player.has_animation("Idle_Breath"):
		anim_player.play("Idle_Breath", 0.14)
		_current_locomotion = "Idle_Breath"


func step_procedural(delta: float) -> void:
	_ensure_skeleton_cache()
	if not _showcase_frozen:
		_time += delta

	# 1. Periodic eye blink via face_blink blendshape on both Body and Eyes
	if not _showcase_frozen:
		if _is_blinking:
			var blink_speed: float = 15.5 if (_showcase_kind == "pet" or _showcase_kind == "spin_dizzy") else 11.2
			_blink_phase += delta * blink_speed
			var blink_w: float = sin(minf(_blink_phase, PI))
			_set_expression_blendshape("face_blink", clampf(blink_w, 0.0, 1.0))
			if _blink_phase >= PI:
				_set_expression_blendshape("face_blink", 0.0)
				if _double_blink_queued:
					_double_blink_queued = false
					_blink_phase = 0.0
					_is_blinking = true
				else:
					_is_blinking = false
					_blink_phase = 0.0
					_blink_timer = randf_range(2.4, 4.8)
		else:
			_blink_timer -= delta
			if _blink_timer <= 0.0 and _fierce_weight < 0.35:
				_is_blinking = true
				_blink_phase = 0.0

	# 2. Smooth fierce combat expression
	if not _showcase_frozen:
		_fierce_weight = lerpf(_fierce_weight, _fierce_target, clampf(delta * 11.0, 0.0, 1.0))
	_set_expression_blendshape("face_fierce", _fierce_weight)
	if not _showcase_frozen and _action_lock_timer > 0.0:
		_action_lock_timer = maxf(0.0, _action_lock_timer - delta)
		if _action_lock_timer <= 0.0:
			_fierce_target = 0.0
			_return_to_idle()

	# 3. Spring-damped squash-and-stretch impulse + breathing + temperament idle sway
	if not _showcase_frozen:
		var spring_k: float = 165.0
		var damping: float = 13.5
		var force: float = (1.0 - _squash_y) * spring_k - _squash_vel * damping
		_squash_vel += force * delta
		_squash_y = clampf(_squash_y + _squash_vel * delta, 0.66, 1.40)

	var breath_speed: float = 2.6
	var sway_amp: float = 0.024
	match temperament:
		"curious":
			breath_speed = 3.0
			sway_amp = 0.040
		"vigilant":
			breath_speed = 3.6
			sway_amp = 0.020
		"bold":
			breath_speed = 2.4
			sway_amp = 0.028
		"mischievous":
			breath_speed = 3.8
			sway_amp = 0.048
		"serene":
			breath_speed = 1.9
			sway_amp = 0.018

	var breath: float = sin(_time * breath_speed) * 0.020
	var extra_pos := Vector3.ZERO
	var extra_rot := Vector3.ZERO
	var extra_sy: float = 0.0
	var head_rot_offset := Vector3.ZERO
	var ear_perk: float = 0.0
	var tail_wag: float = 0.0

	# Legacy pet hop compatibility
	if _happy_bounce_t > 0.0 and not _showcase_frozen:
		_happy_bounce_t = maxf(0.0, _happy_bounce_t - delta)
		extra_pos.y += absf(sin(_happy_bounce_t * PI * 3.0)) * 0.22 * (_happy_bounce_t / 0.75)

	# 3B. Pokémon-Style Studio Showcase Choreography
	if not _showcase_kind.is_empty():
		if not _showcase_frozen:
			_showcase_elapsed += delta
		var t: float = clampf(_showcase_elapsed / maxf(_showcase_duration, 0.01), 0.0, 1.0)

		match _showcase_kind:
			"pet":
				# Playful double-hop + delighted head wiggle + wagging tail & perking ears!
				var hop1: float = sin(clampf(t / 0.42, 0.0, 1.0) * PI) * 0.24
				var hop2: float = sin(clampf((t - 0.36) / 0.42, 0.0, 1.0) * PI) * 0.17
				var fade: float = 1.0 - smoothstep(0.78, 1.0, t)
				extra_pos.y += (hop1 + hop2) * uniform_scale
				extra_rot.z += sin(t * PI * 4.0) * 0.14 * fade
				extra_rot.y += sin(t * PI * 2.0) * 0.16 * fade
				extra_sy += (hop1 * 0.55 - sin(clampf(t / 0.12, 0.0, 1.0) * PI) * 0.14)
				head_rot_offset = Vector3(-0.10 * fade, sin(t * PI * 4.0) * 0.20 * fade, sin(t * PI * 4.0) * 0.22 * fade)
				ear_perk = sin(t * PI * 5.0) * 0.34 * fade
				tail_wag = sin(t * PI * 8.0) * 0.55 * fade

			"strike":
				# Snappy coil -> forward lunge -> fierce recovery!
				if t < 0.20:
					var c: float = t / 0.20
					extra_pos.z -= sin(c * PI * 0.5) * 0.14 * uniform_scale
					extra_sy -= sin(c * PI * 0.5) * 0.16
					extra_rot.x += 0.12 * c
				elif t < 0.52:
					if not _showcase_phase_fired:
						_showcase_phase_fired = true
						trigger_squash_impulse(1.20)
						_play_first_available_anim(["Attack_Light", "Attack_Strike"], 0.04, 1.45)
					var l: float = (t - 0.20) / 0.32
					var punch: float = sin(l * PI)
					extra_pos.z += punch * 0.36 * uniform_scale
					extra_pos.y += punch * 0.12 * uniform_scale
					extra_rot.x -= punch * 0.26
					extra_rot.y += sin(l * PI) * 0.12
					extra_sy += punch * 0.14
					head_rot_offset = Vector3(0.14 * punch, 0.0, 0.0)
					ear_perk = -0.28 * punch
				else:
					var r: float = (t - 0.52) / 0.48
					var damp: float = (1.0 - r)
					extra_pos.z += damp * 0.06 * uniform_scale
					extra_rot.x -= damp * 0.08

			"special":
				# Windup crouch -> heroic forward elemental burst -> fierce recoil settle!
				if t < 0.26:
					var w: float = t / 0.26
					extra_sy -= sin(w * PI * 0.5) * 0.16
					extra_rot.x += 0.12 * w
					extra_pos.z -= 0.08 * w * uniform_scale
					extra_pos.x += sin(t * 95.0) * 0.012 * w
				elif t < 0.66:
					if not _showcase_phase_fired:
						_showcase_phase_fired = true
						_hit_flash_val = 0.28
						trigger_squash_impulse(1.18)
						trigger_status_glow(_showcase_accent, 0.82)
						_play_first_available_anim(["Ability_Cast", "Attack_Strike"], 0.05, 1.22)
					var b: float = (t - 0.26) / 0.40
					var surge: float = sin(b * PI)
					extra_pos.y += surge * 0.08 * uniform_scale
					extra_pos.z += surge * 0.16 * uniform_scale
					extra_rot.x -= surge * 0.08
					extra_rot.y += surge * 0.08
					extra_sy += surge * 0.10
					head_rot_offset = Vector3(0.06 * surge, -0.08 * surge, 0.0)
					ear_perk = 0.30 * surge
					tail_wag = sin(b * PI * 5.0) * 0.28
				else:
					var rec: float = (t - 0.66) / 0.34
					var env: float = 1.0 - rec
					extra_pos.y += sin(rec * PI) * 0.03 * env
					extra_rot.x -= 0.04 * env

			"ultimate":
				# Dramatic theatrical charge-up -> explosive leap burst -> proud heroic settle!
				if t < 0.32:
					var ch: float = t / 0.32
					extra_sy -= sin(ch * PI * 0.5) * 0.20
					extra_pos.y += ch * 0.04 * uniform_scale
					extra_pos.x += sin(t * 120.0) * 0.016 * ch
					extra_pos.z += cos(t * 110.0) * 0.014 * ch
					extra_rot.x += 0.15 * ch
					_status_intensity = maxf(_status_intensity, 0.45 + 0.48 * ch)
					ear_perk = -0.26 * ch
				elif t < 0.72:
					if not _showcase_phase_fired:
						_showcase_phase_fired = true
						_hit_flash_val = 0.75
						trigger_squash_impulse(1.24)
						trigger_status_glow(_showcase_accent, 0.94)
						_play_first_available_anim(["Ability_Cast", "Attack_Strike"], 0.04, 1.15)
					var u: float = (t - 0.32) / 0.40
					var apex: float = sin(u * PI)
					extra_pos.y += apex * 0.16 * uniform_scale
					extra_pos.z += apex * 0.22 * uniform_scale
					extra_rot.x -= apex * 0.13
					extra_sy += apex * 0.14
					head_rot_offset = Vector3(0.04 * apex, -0.06 * apex, 0.0)
					ear_perk = 0.38 * apex
					tail_wag = sin(u * PI * 6.0) * 0.38
				else:
					var settle: float = (t - 0.72) / 0.28
					var hero: float = sin(settle * PI)
					extra_sy -= hero * 0.06
					extra_rot.x -= (1.0 - settle) * 0.06

			"spin_dizzy":
				# Playful wobble when user whips turntable fast!
				var env_d: float = sin(t * PI)
				extra_rot.z += sin(t * PI * 6.0) * 0.22 * env_d
				extra_rot.x += cos(t * PI * 6.0) * 0.14 * env_d
				extra_pos.x += sin(t * PI * 6.0) * 0.05 * env_d
				head_rot_offset = Vector3(cos(t * PI * 6.0) * 0.18 * env_d, 0.0, sin(t * PI * 6.0) * 0.28 * env_d)
				ear_perk = sin(t * PI * 7.0) * 0.28 * env_d

		if not _showcase_frozen and _showcase_elapsed >= _showcase_duration:
			_showcase_kind = ""
			_showcase_elapsed = 0.0
			_fierce_target = 0.0
			_return_to_idle()
			_quirk_cooldown = randf_range(4.2, 6.8)

	# 3C. Autonomous Pokémon Studio Idle Quirks (curious tilt, mini-hop, stretch, double-blink)
	elif studio_alive_mode and not _showcase_frozen and _action_lock_timer <= 0.0:
		if _quirk_kind.is_empty():
			_quirk_cooldown -= delta
			if _quirk_cooldown <= 0.0:
				_start_random_studio_quirk()
		else:
			_quirk_elapsed += delta
			var qt: float = clampf(_quirk_elapsed / maxf(_quirk_duration, 0.01), 0.0, 1.0)
			var qenv: float = sin(qt * PI)
			match _quirk_kind:
				"curious_tilt":
					# Curious head tilt & slight body lean toward viewer
					var hold_env: float = smoothstep(0.0, 0.24, qt) * (1.0 - smoothstep(0.74, 1.0, qt))
					extra_rot.z += 0.095 * _quirk_dir * hold_env
					extra_rot.y += 0.12 * _quirk_dir * hold_env
					head_rot_offset = Vector3(-0.08 * hold_env, 0.18 * _quirk_dir * hold_env, 0.24 * _quirk_dir * hold_env)
					ear_perk = 0.22 * hold_env
					tail_wag = sin(qt * PI * 4.0) * 0.24 * hold_env
				"mini_hop":
					# Playful Pokémon mini-bounce + happy tail flick
					var b_hop: float = sin(clampf((qt - 0.12) / 0.65, 0.0, 1.0) * PI)
					extra_pos.y += b_hop * 0.12 * uniform_scale
					extra_sy += b_hop * 0.09 - sin(clampf(qt / 0.14, 0.0, 1.0) * PI) * 0.08
					tail_wag = sin(qt * PI * 6.0) * 0.36 * qenv
					ear_perk = b_hop * 0.26
				"stretch":
					# Satisfied gentle vertical stretch & settle
					extra_sy += qenv * 0.085
					extra_rot.x -= qenv * 0.08
					head_rot_offset = Vector3(-0.14 * qenv, 0.0, 0.0)
					ear_perk = 0.18 * qenv
				"double_blink":
					# Attentive subtle nod + double blink
					extra_rot.x += sin(qt * PI * 2.0) * 0.055 * qenv
					head_rot_offset = Vector3(sin(qt * PI * 2.0) * 0.11 * qenv, 0.0, 0.0)
					tail_wag = sin(qt * PI * 3.0) * 0.18 * qenv
			if _quirk_elapsed >= _quirk_duration:
				_quirk_kind = ""
				_quirk_elapsed = 0.0
				_quirk_cooldown = randf_range(4.5, 7.5)

	if model_root != null:
		var sy: float = clampf(_squash_y + breath + extra_sy, 0.68, 1.38)
		var inv_xz: float = 1.0 / sqrt(maxf(sy, 0.5))
		model_root.scale = Vector3(
			uniform_scale * inv_xz,
			uniform_scale * sy,
			uniform_scale * inv_xz
		)
		if _is_floating_construct():
			var hover_lift: float = (0.045 + sin(_time * 2.15) * 0.028) * uniform_scale
			model_root.position = Vector3(extra_pos.x, hover_lift + extra_pos.y, extra_pos.z)
			model_root.rotation = Vector3(
				sin(_time * 1.45) * 0.038 + extra_rot.x,
				extra_rot.y,
				cos(_time * 1.15) * (sway_amp + 0.024) + extra_rot.z
			)
		else:
			model_root.position = Vector3(extra_pos.x, extra_pos.y, extra_pos.z)
			model_root.rotation = Vector3(
				sin(_time * breath_speed * 0.50) * 0.014 + extra_rot.x,
				extra_rot.y,
				sin(_time * breath_speed * 0.65) * sway_amp + extra_rot.z
			)

	# Subtle live skeletal bone accents in studio mode AND live exploration wind secondary sway!
	if _skeleton != null and is_instance_valid(_skeleton):
		var wind_t: float = clampf(_wind_speed_smooth / 8.0, 0.0, 1.3)
		var wind_ear_back: float = -wind_t * 0.28 + sin(_time * 8.5) * wind_t * 0.08
		var wind_tail_sway: float = clampf(-_wind_turn_smooth * 0.14, -0.45, 0.45) + sin(_time * 6.8) * (0.06 + wind_t * 0.22)
		var wind_pitch_lag: float = clampf(-_wind_vy_smooth * 0.035, -0.24, 0.24)
		var has_bone_fx: bool = (
			studio_alive_mode and (
				head_rot_offset.length_squared() > 0.0001
				or absf(ear_perk) > 0.001
				or absf(tail_wag) > 0.001
			)
		) or (wind_t > 0.04 or absf(_wind_turn_smooth) > 0.12 or absf(_wind_vy_smooth) > 0.15)
		if has_bone_fx:
			_bones_accent_dirty = true
			_apply_bone_euler_accent(_bone_head, head_rot_offset + Vector3(wind_pitch_lag * 0.45, 0.0, clampf(-_wind_turn_smooth * 0.04, -0.18, 0.18)))
			_apply_bone_euler_accent(_bone_ear_l, Vector3(ear_perk * 0.45 + wind_ear_back, 0.0, ear_perk * 0.75 + wind_pitch_lag))
			_apply_bone_euler_accent(_bone_ear_r, Vector3(ear_perk * 0.45 + wind_ear_back, 0.0, -ear_perk * 0.75 - wind_pitch_lag))
			_apply_bone_euler_accent(_bone_wing_l, Vector3(wind_ear_back * 0.5, 0.0, ear_perk * 0.65 + sin(_time * 9.0) * wind_t * 0.14))
			_apply_bone_euler_accent(_bone_wing_r, Vector3(wind_ear_back * 0.5, 0.0, -ear_perk * 0.65 - sin(_time * 9.0) * wind_t * 0.14))
			_apply_bone_euler_accent(_bone_tail_1, Vector3(wind_pitch_lag * 0.6, tail_wag * 0.55 + wind_tail_sway * 0.65, 0.0))
			_apply_bone_euler_accent(_bone_tail_2, Vector3(wind_pitch_lag * 0.9, tail_wag * 0.72 + wind_tail_sway, 0.0))
		elif _bones_accent_dirty:
			_bones_accent_dirty = false
			for bidx in _bone_rest_rots.keys():
				_skeleton.set_bone_pose_rotation(int(bidx), _bone_rest_rots[bidx])

	# 4. Shader hit flash & status tint decay
	if not _showcase_frozen:
		if _hit_flash_val > 0.0:
			_hit_flash_val = maxf(0.0, _hit_flash_val - delta * 4.5)
		if _status_intensity > 0.0:
			_status_intensity = maxf(0.0, _status_intensity - delta * 0.55)
		if _stagger_expr_timer > 0.0:
			_stagger_expr_timer = maxf(0.0, _stagger_expr_timer - delta)
		if _pet_happy_expr_timer > 0.0:
			_pet_happy_expr_timer = maxf(0.0, _pet_happy_expr_timer - delta)
	if body_material != null:
		body_material.set_shader_parameter("hit_flash", _hit_flash_val)
		body_material.set_shader_parameter("status_intensity", _status_intensity)
		body_material.set_shader_parameter("status_tint", _status_tint)

	# 5. Object-Integrated Live Facial Expressions & Floating Orbit Parts
	_update_object_face_expressions(delta)
	_update_floating_orbit_parts(delta)

	# 6. Stage II / III Physical Evolution Ornament Animation (Collar shimmer, Crown levitation, Harmonic Satellites)
	if _evo_collar != null and is_instance_valid(_evo_collar):
		_evo_collar.position.y = _evo_collar_base_y + sin(_time * 2.4) * 0.012
		_evo_collar.rotation.y = sin(_time * 0.9) * 0.10
		_evo_collar.rotation.x = clampf(-_wind_speed_smooth * 0.024, -0.22, 0.0)
	if _evo_crown != null and is_instance_valid(_evo_crown):
		_evo_crown.position.y = _evo_crown_base_y + sin(_time * 2.1 + 0.6) * 0.028
		_evo_crown.rotation.y = fmod(_time * 0.65, TAU)
		_evo_crown.rotation.z = clampf(-_wind_turn_smooth * 0.05, -0.22, 0.22)
	if _evo_satellites != null and is_instance_valid(_evo_satellites):
		_evo_satellites.rotation.y = fmod(-_time * (1.35 + _wind_speed_smooth * 0.14), TAU)
		for si in range(_evo_satellites.get_child_count()):
			var sat := _evo_satellites.get_child(si) as Node3D
			if sat != null:
				sat.rotation.y = fmod(_time * 2.2 + float(si) * 1.4, TAU)
				sat.rotation.x = sin(_time * 1.8 + float(si)) * 0.25


func _start_random_studio_quirk() -> void:
	var pool: Array[String] = ["curious_tilt", "mini_hop", "stretch", "double_blink"]
	var idx: int = randi() % pool.size()
	if idx == _last_quirk_idx:
		idx = (idx + 1) % pool.size()
	_last_quirk_idx = idx
	_quirk_kind = pool[idx]
	_quirk_elapsed = 0.0
	_quirk_dir = -1.0 if (randi() % 2 == 0) else 1.0
	match _quirk_kind:
		"curious_tilt":
			_quirk_duration = 1.65
			_is_blinking = true
			_blink_phase = 0.0
		"mini_hop":
			_quirk_duration = 0.72
		"stretch":
			_quirk_duration = 1.35
		_:
			_quirk_duration = 0.85
			_is_blinking = true
			_blink_phase = 0.0
			_double_blink_queued = true


func _apply_bone_euler_accent(bone_idx: int, euler_rad: Vector3) -> void:
	if bone_idx < 0 or _skeleton == null:
		return
	var base_q: Quaternion = _bone_rest_rots.get(bone_idx, Quaternion.IDENTITY)
	var delta_q := Quaternion.from_euler(euler_rad)
	_skeleton.set_bone_pose_rotation(bone_idx, (base_q * delta_q).normalized())


func set_locomotion_speed(speed_mps: float) -> void:
	if anim_player == null or _action_lock_timer > 0.0:
		return
	var target_anim: String = "Walk_Cycle" if speed_mps > 0.35 else "Idle_Breath"
	if target_anim != _current_locomotion and anim_player.has_animation(target_anim):
		_current_locomotion = target_anim
		anim_player.play(target_anim, 0.14)
	if target_anim == "Walk_Cycle":
		anim_player.speed_scale = clampf(speed_mps / 4.0, 0.75, 2.2)
	else:
		anim_player.speed_scale = 1.0


func trigger_squash_impulse(target_y: float = 0.78) -> void:
	_squash_y = clampf(target_y, 0.70, 1.32)
	_squash_vel = (1.0 - target_y) * 7.5


func trigger_attack_pose(duration: float = 0.42) -> void:
	_action_lock_timer = duration
	_fierce_target = 1.0
	trigger_squash_impulse(1.18)
	_play_first_available_anim(["Attack_Strike", "Attack_Light"], 0.06, 1.35)


func trigger_hit_react(tint: Color = Color(1.0, 0.85, 0.65)) -> void:
	_action_lock_timer = 0.36
	_stagger_expr_timer = 0.48
	_hit_flash_val = 1.0
	_status_tint = tint
	_status_intensity = 0.65
	trigger_squash_impulse(0.74)
	_play_first_available_anim(["Hit_React"], 0.05, 1.2)


func trigger_status_glow(tint: Color, intensity: float = 0.85) -> void:
	_status_tint = tint
	_status_intensity = clampf(intensity, 0.0, 1.0)


func trigger_pet_reaction() -> void:
	_pet_happy_expr_timer = 1.15
	if studio_alive_mode:
		trigger_studio_showcase("pet", Color(1.0, 0.86, 0.56))
		return
	_happy_bounce_t = 0.75
	_is_blinking = true
	_blink_phase = 0.0
	_fierce_target = 0.0
	trigger_squash_impulse(0.80)
	trigger_status_glow(Color(1.0, 0.86, 0.56), 0.55)


func _set_expression_blendshape(shape_name: String, weight: float) -> void:
	if shape_name == "face_blink":
		_face_blink_val = clampf(weight, 0.0, 1.0)
	if body_mesh != null:
		var idx: int = body_mesh.find_blend_shape_by_name(shape_name)
		if idx >= 0:
			body_mesh.set_blend_shape_value(idx, weight)
	if eyes_mesh != null:
		var idx_e: int = eyes_mesh.find_blend_shape_by_name(shape_name)
		if idx_e >= 0:
			eyes_mesh.set_blend_shape_value(idx_e, weight)


func _find_node3d_recursive(root: Node, target_name: String) -> Node3D:
	if root == null:
		return null
	if root is Node3D and root.name == target_name:
		return root as Node3D
	for c in root.get_children():
		var found := _find_node3d_recursive(c, target_name)
		if found != null:
			return found
	return null


func _ensure_object_face_cache() -> void:
	if _face_nodes_cached or object_face_node == null or not is_instance_valid(object_face_node):
		return
	_face_nodes_cached = true
	_face_eye_l = _find_node3d_recursive(object_face_node, "EyeLeft")
	_face_eye_r = _find_node3d_recursive(object_face_node, "EyeRight")
	_face_pupil_l = _find_node3d_recursive(object_face_node, "PupilLeft")
	_face_pupil_r = _find_node3d_recursive(object_face_node, "PupilRight")
	_face_lid_l = _find_node3d_recursive(object_face_node, "LidLeft")
	_face_lid_r = _find_node3d_recursive(object_face_node, "LidRight")
	_face_happy_l = _find_node3d_recursive(object_face_node, "HappyArcLeft")
	_face_happy_r = _find_node3d_recursive(object_face_node, "HappyArcRight")
	if _face_lid_l != null:
		_face_lid_l_rest_y = _face_lid_l.position.y
	if _face_lid_r != null:
		_face_lid_r_rest_y = _face_lid_r.position.y
	if _face_pupil_l != null:
		_face_pupil_l_rest_pos = _face_pupil_l.position
	if _face_pupil_r != null:
		_face_pupil_r_rest_pos = _face_pupil_r.position


func _update_object_face_expressions(_delta: float) -> void:
	if object_face_node == null or not is_instance_valid(object_face_node):
		return
	_ensure_object_face_cache()

	var is_happy: bool = (_pet_happy_expr_timer > 0.0 or _happy_bounce_t > 0.0 or _showcase_kind == "pet")
	var is_stagger: bool = (_stagger_expr_timer > 0.0)
	var squint_w: float = clampf(_fierce_weight, 0.0, 1.0)
	var blink_w: float = clampf(_face_blink_val, 0.0, 1.0)

	if is_happy:
		_last_expression_state = "pet_happy"
	elif is_stagger:
		_last_expression_state = "hit_stagger"
	elif squint_w > 0.35:
		_last_expression_state = "windup_squint"
	elif blink_w > 0.35:
		_last_expression_state = "blink"
	else:
		_last_expression_state = "neutral"

	# Toggle ^ ^ happy arcs vs open eyes
	if _face_happy_l != null:
		_face_happy_l.visible = is_happy
	if _face_happy_r != null:
		_face_happy_r.visible = is_happy

	var show_eyes: bool = not is_happy
	for eye_n in [_face_eye_l, _face_eye_r]:
		if eye_n != null:
			eye_n.visible = show_eyes
			if show_eyes:
				var sy: float = 1.18 if is_stagger else maxf(0.14, 1.0 - blink_w * 0.85 - squint_w * 0.28)
				eye_n.scale = Vector3(1.0 + squint_w * 0.06, sy, 1.0)

	for pup_idx in range(2):
		var pup: Node3D = _face_pupil_l if pup_idx == 0 else _face_pupil_r
		if pup == null:
			continue
		pup.visible = show_eyes and blink_w < 0.72
		if pup.visible:
			var rest_p: Vector3 = _face_pupil_l_rest_pos if pup_idx == 0 else _face_pupil_r_rest_pos
			if is_stagger:
				var jit := sin(_time * 58.0 + float(pup_idx) * 2.1) * 0.008
				pup.position = rest_p + Vector3(jit, cos(_time * 48.0) * 0.005, 0.0)
				pup.scale = Vector3.ONE * 0.78
			elif face_archetype == "watch_dial_eyes":
				# Crisp ticking mechanical watch hands!
				var tick_angle: float = floorf(_time * 2.0) * (TAU / 12.0) * (1.0 if pup_idx == 0 else -1.5)
				pup.position = rest_p
				pup.rotation.z = tick_angle
				pup.scale = Vector3.ONE
			elif face_archetype == "aperture_lens_iris":
				var focus_s: float = 1.0 + sin(_time * 2.8) * 0.08 - squint_w * 0.22
				pup.position = rest_p
				pup.scale = Vector3(focus_s, focus_s, 1.0)
			else:
				var look_x: float = sin(_time * 1.45) * 0.004
				pup.position = rest_p + Vector3(look_x, 0.0, 0.0)
				pup.scale = Vector3.ONE * (0.90 if squint_w > 0.35 else 1.0)

	# Eyelid / mechanical shutter blade animation
	var is_aperture: bool = (face_archetype == "aperture_lens_iris")
	var close_amt: float = maxf(blink_w, squint_w * 0.58)
	if _face_lid_l != null:
		_face_lid_l.visible = show_eyes and (close_amt > 0.04)
		if _face_lid_l.visible:
			if is_aperture:
				_face_lid_l.position.y = lerpf(_face_lid_l_rest_y + 0.055, _face_lid_l_rest_y - 0.015, close_amt)
			else:
				_face_lid_l.position.y = lerpf(_face_lid_l_rest_y + 0.018, _face_lid_l_rest_y - 0.022, close_amt)
				_face_lid_l.rotation.z = -0.26 * squint_w
	if _face_lid_r != null:
		_face_lid_r.visible = show_eyes and (close_amt > 0.04)
		if _face_lid_r.visible:
			if is_aperture:
				_face_lid_r.position.y = lerpf(_face_lid_r_rest_y - 0.055, _face_lid_r_rest_y + 0.015, close_amt)
			else:
				_face_lid_r.position.y = lerpf(_face_lid_r_rest_y + 0.018, _face_lid_r_rest_y - 0.022, close_amt)
				_face_lid_r.rotation.z = 0.26 * squint_w


func _update_floating_orbit_parts(_delta: float) -> void:
	if orbit_parts_root == null or not is_instance_valid(orbit_parts_root):
		return
	var kids := orbit_parts_root.get_children()
	for i in range(kids.size()):
		var k := kids[i] as Node3D
		if k == null:
			continue
		if k.name.contains("Bow"):
			# Rhythmic violin bowing motion floating beside the violin soundbox!
			var bow_slide: float = sin(_time * 2.6) * 0.09
			k.position = Vector3(0.18 + sin(_time * 1.3) * 0.02, 0.01 + cos(_time * 2.6) * 0.03, 0.14 + bow_slide * 0.35)
			k.rotation = Vector3(0.18 * sin(_time * 2.6), -0.35 + sin(_time * 1.4) * 0.15, 0.62 + sin(_time * 2.6) * 0.18)
		else:
			var phase: float = _time * 1.5 + float(i) * PI
			var r: float = 0.26
			k.position = Vector3(cos(phase) * r, sin(phase * 1.4) * 0.06, sin(phase) * r * 0.65)
			k.rotation = Vector3(phase * 0.6, phase * 1.2, sin(phase) * 0.45)
