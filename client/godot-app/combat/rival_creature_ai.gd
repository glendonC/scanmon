class_name RivalCreatureAI
extends CharacterBody3D
## Active Wild / Rival Creature assembled live via Pipeline 3B.
## Runs an exciting, ultra-readable 3-pattern action-RPG combat state machine:
##   PATROL -> STALK_CIRCLE -> [EVADE_STEP] -> TELEGRAPH_WINDUP -> LUNGE_STRIKE -> RECOVER
##   + Dramatic STAGGERED Coherence Break (recoil launch, visible slump, fractured gold-cyan
##     aura, orbiting stun halo, and 3.5s 1.5x bonus damage window!)
##
## 3 Distinct Telegraphed Attack Patterns:
##   1. SPARK_LUNGE  (0.55s): Fast linear forward dash with glowing directional lane strip
##   2. VOLT_NOVA    (0.72s): Circular AoE charge-up with concentric expanding warning ring
##   3. ARC_BARRAGE  (0.58s): Evasive backstep (especially out of wet/thermal hazards!) then
##                            telegraphed medium-range bolt
##
## Tracks active Tier A status tags (is_wet, is_heated, is_conductive, is_brittle, is_primed)
## so player Ability DAG trigger_condition nodes chain genuine combos!

const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const DAGExecutor = preload("res://sim_core/ability_dag_executor.gd")

# Preserved existing signals (100% backward-compatible with MainController & bench_headless.gd)
signal rival_stats_changed(display_name: String, coherence: float, coherence_max: float, poise: float, poise_max: float, staggered: bool)
signal rival_telegraph_started(display_name: String, attack_kind: String, target_center: Vector3, radius_m: float, duration_s: float)
signal rival_attacked_player(damage_coherence: float, damage_poise: float, knockback: Vector3)
signal rival_staggered(display_name: String)
signal rival_status_changed(display_name: String, active_tags: Array)

# AAA Combat extension signals (Lane W3-7)
signal rival_bolt_fired(from_pos: Vector3, to_pos: Vector3, channel: String)
signal rival_stagger_recovered(display_name: String)
signal rival_knocked_out(display_name: String, world_pos: Vector3)

enum CombatState {
	PATROL,
	STALK_CIRCLE,
	TELEGRAPH_WINDUP,
	LUNGE_STRIKE,
	RECOVER,
	STAGGERED,
	EVADE_STEP,
}

const SPARK_LUNGE_WINDUP_S: float = 0.55
const VOLT_NOVA_WINDUP_S: float = 0.72
const ARC_BARRAGE_WINDUP_S: float = 0.58
const EVADE_STEP_DURATION_S: float = 0.24
const TELEGRAPH_DURATION_S: float = 0.55
const LUNGE_DURATION_S: float = 0.22
const RECOVER_DURATION_S: float = 0.68
const STAGGER_DURATION_S: float = 3.5
const STAGGER_DAMAGE_MULT: float = 1.5
const DEFAULT_STATUS_DURATION_S: float = 7.0

var blueprint: Dictionary = {}
var rig_driver: RigDriver = null
var display_name: String = "Wild Voltcoil"

var coherence_max: float = 95.0
var coherence: float = 95.0
var poise_max: float = 60.0
var poise: float = 60.0
var is_staggered: bool = false

# Active status tags consumed by Tier A Ability DAG trigger_condition predicates
var is_wet: bool = false
var is_heated: bool = false
var is_conductive: bool = false
var is_brittle: bool = false
var is_primed: bool = false
var _innate_conductive: bool = false
var _hazard_underfoot: bool = false
var _status_timers: Dictionary = {
	"wet": 0.0,
	"heated": 0.0,
	"conductive": 0.0,
	"brittle": 0.0,
	"primed": 0.0,
}

# Combat state machine
var ai_state: CombatState = CombatState.PATROL
var peaceful_until_engaged: bool = false
var _player_engaged: bool = false
var home_position: Vector3 = Vector3(13.2, 0.0, -11.2)
var _state_timer: float = 0.0
var _active_telegraph_duration: float = SPARK_LUNGE_WINDUP_S
var _stagger_timer: float = 0.0
var _stagger_slump_blend: float = 0.0
var _attack_cd: float = 1.8
var _patrol_angle: float = 0.0
var _strafe_sign: float = 1.0
var _strafe_flip_timer: float = 2.4
var _facing_yaw: float = -2.2
var _attack_counter: int = 0
var _consecutive_barrage_count: int = 0
var _pending_attack_kind: String = "SPARK_LUNGE"
var _lunge_dir: Vector3 = Vector3.FORWARD
var _lunge_speed: float = 14.0
var _lunge_length: float = 4.2
var _evade_dir: Vector3 = Vector3.BACK
var _telegraph_world_center: Vector3 = Vector3.ZERO
var _telegraph_radius: float = 2.4
var _bolt_origin: Vector3 = Vector3.ZERO
var _bolt_target: Vector3 = Vector3.ZERO
var _bolt_anim_timer: float = 0.0
var _strike_hit_applied: bool = false
var _last_hit_knockback: Vector3 = Vector3.ZERO

var _collider: CollisionShape3D = null

# Pre-allocated glowing ground telegraph visuals (Ring + Concentric Warning Ring + Directional Lane Strip)
var _telegraph_mesh: MeshInstance3D = null
var _telegraph_ring_mat: StandardMaterial3D = null
var _telegraph_inner_ring: MeshInstance3D = null
var _telegraph_inner_ring_mat: StandardMaterial3D = null
var _telegraph_fill_mesh: MeshInstance3D = null
var _telegraph_fill_mat: StandardMaterial3D = null
var _telegraph_arrow_mesh: MeshInstance3D = null
var _telegraph_arrow_mat: StandardMaterial3D = null

var _telegraph_lane_root: Node3D = null
var _telegraph_lane_strip: MeshInstance3D = null
var _telegraph_lane_mat: StandardMaterial3D = null
var _telegraph_lane_rails: Array[MeshInstance3D] = []
var _telegraph_lane_chevrons: Array[MeshInstance3D] = []
var _telegraph_lane_edge_mat: StandardMaterial3D = null

# Pre-allocated Arc Barrage projectile bolt visual
var _barrage_bolt_root: Node3D = null
var _barrage_bolt_core: MeshInstance3D = null
var _barrage_bolt_mat: StandardMaterial3D = null

# Pre-allocated Coherence Break orbiting stun halo + glowing fractured gold-cyan aura
var _stun_halo_root: Node3D = null
var _stun_stars: Array[MeshInstance3D] = []
var _stun_halo_angle: float = 0.0

var _fracture_aura_root: Node3D = null
var _fracture_shards: Array[MeshInstance3D] = []
var _fracture_ground_ring: MeshInstance3D = null
var _fracture_gold_mat: StandardMaterial3D = null
var _fracture_cyan_mat: StandardMaterial3D = null


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1 | 2 | 4
	_collider = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 0.95
	_collider.shape = cap
	_collider.position = Vector3(0.0, 0.48, 0.0)
	add_child(_collider)
	_build_telegraph_visual()
	_build_barrage_bolt_visual()
	_build_stun_halo_visual()
	_build_fracture_aura_visual()


func initialize(bp: Dictionary, spawn_pos: Vector3, rim_tint: Color = Color(0.812, 0.902, 1.0)) -> bool:
	blueprint = bp
	home_position = spawn_pos
	global_position = spawn_pos
	display_name = "Wild %s" % String(bp.get("display_name", "Voltcoil"))

	if rig_driver != null and is_instance_valid(rig_driver):
		rig_driver.queue_free()
	rig_driver = Assembler.assemble_creature(bp, rim_tint)
	if rig_driver == null:
		return false
	add_child(rig_driver)

	var stats: Dictionary = bp.get("combat_budget", {}).get("stats", {})
	coherence_max = float(stats.get("coherence_max", 63)) * 1.5
	poise_max = float(stats.get("poise_max", 60))
	coherence = coherence_max
	poise = poise_max
	is_staggered = false
	_stagger_slump_blend = 0.0
	ai_state = CombatState.PATROL
	_attack_cd = 1.6
	_attack_counter = 0
	_consecutive_barrage_count = 0

	# Metallic species (e.g., Wild Voltcoil) carry innate conductivity
	var dom_mat: String = String(bp.get("taxonomy", {}).get("dominant_material", ""))
	_innate_conductive = (dom_mat == "metal_alloy")
	clear_status_tags()

	_set_telegraph_visible(false)
	_set_stun_halo_visible(false)
	_set_fracture_aura_visible(false)
	if _barrage_bolt_root != null:
		_barrage_bolt_root.visible = false
	rival_stats_changed.emit(display_name, coherence, coherence_max, poise, poise_max, is_staggered)
	return true


# -----------------------------------------------------------------------------
# Public Combat Queries (for Lock-On Camera, Perfect Dodge & Feedback Overlay)
# -----------------------------------------------------------------------------

func set_peaceful_habitat_mode(enabled: bool) -> void:
	## Peaceful City Exploration Default: Wild creature peacefully inhabits its habitat pocket
	## and NEVER ambushes the main plaza until provoked by an attack or explicit engagement!
	peaceful_until_engaged = enabled
	if enabled:
		_player_engaged = false
		ai_state = CombatState.PATROL
		_set_telegraph_visible(false)


func is_actively_hostile() -> bool:
	return (not peaceful_until_engaged) or _player_engaged


func get_lock_on_world_pos() -> Vector3:
	return global_position + Vector3(0.0, 0.78, 0.0)


func is_telegraphing_attack() -> bool:
	return ai_state == CombatState.TELEGRAPH_WINDUP


func get_telegraph_time_remaining() -> float:
	if ai_state == CombatState.TELEGRAPH_WINDUP:
		return maxf(0.0, _state_timer)
	return 0.0


func get_telegraph_duration() -> float:
	return _active_telegraph_duration


func get_pending_attack_kind() -> String:
	return _pending_attack_kind


func get_incoming_attack_info() -> Dictionary:
	var active: bool = (ai_state == CombatState.TELEGRAPH_WINDUP) or (ai_state == CombatState.LUNGE_STRIKE and not _strike_hit_applied)
	return {
		"active": active,
		"attack_kind": _pending_attack_kind,
		"origin": _telegraph_world_center,
		"radius": _telegraph_radius,
		"time_remaining": get_telegraph_time_remaining(),
	}


func set_hazard_underfoot(in_hazard: bool) -> void:
	_hazard_underfoot = in_hazard


func force_telegraph_pattern(pattern_name: String, player_pos: Vector3) -> void:
	## Forces a specific attack pattern (SPARK_LUNGE / VOLT_NOVA / ARC_BARRAGE) for testing or showcases.
	var to_p: Vector3 = player_pos - global_position
	to_p.y = 0.0
	var dir: Vector3 = to_p.normalized() if to_p.length_squared() > 0.01 else Vector3.FORWARD
	var norm: String = pattern_name.strip_edges().to_upper()
	if norm == "ARC_BARRAGE":
		_begin_evade_for_barrage(player_pos, dir)
	elif norm == "VOLT_NOVA":
		_enter_telegraph_windup(player_pos, dir, "VOLT_NOVA")
	else:
		_enter_telegraph_windup(player_pos, dir, "SPARK_LUNGE")


func get_ai_state_name() -> String:
	match ai_state:
		CombatState.PATROL:
			return "PATROL"
		CombatState.STALK_CIRCLE:
			return "STALK_CIRCLE"
		CombatState.EVADE_STEP:
			return "EVADE_STEP"
		CombatState.TELEGRAPH_WINDUP:
			return "TELEGRAPH_WINDUP"
		CombatState.LUNGE_STRIKE:
			return "LUNGE_STRIKE"
		CombatState.RECOVER:
			return "RECOVER"
		CombatState.STAGGERED:
			return "STAGGERED"
	return "PATROL"


func clear_status_tags() -> void:
	is_wet = false
	is_heated = false
	is_conductive = _innate_conductive
	is_brittle = false
	is_primed = false
	for k in _status_timers.keys():
		_status_timers[k] = 0.0
	rival_status_changed.emit(display_name, get_active_status_tags())


func apply_status_tag(tag_name: String, duration_s: float = DEFAULT_STATUS_DURATION_S) -> void:
	var norm: String = tag_name.strip_edges().to_lower()
	var dur: float = maxf(0.5, duration_s)
	var changed: bool = false
	match norm:
		"wet", "soaked":
			if not is_wet:
				changed = true
			is_wet = true
			_status_timers["wet"] = maxf(float(_status_timers["wet"]), dur)
			if not is_conductive:
				changed = true
			is_conductive = true
			_status_timers["conductive"] = maxf(float(_status_timers["conductive"]), dur)
		"heated", "superheated", "burning":
			if not is_heated:
				changed = true
			is_heated = true
			_status_timers["heated"] = maxf(float(_status_timers["heated"]), dur)
		"conductive", "electrified", "charged":
			if not is_conductive:
				changed = true
			is_conductive = true
			_status_timers["conductive"] = maxf(float(_status_timers["conductive"]), dur)
		"brittle", "cracked":
			if not is_brittle:
				changed = true
			is_brittle = true
			_status_timers["brittle"] = maxf(float(_status_timers["brittle"]), dur)
		"primed", "reflective", "lowfriction":
			if not is_primed:
				changed = true
			is_primed = true
			_status_timers["primed"] = maxf(float(_status_timers["primed"]), dur)
	if changed:
		rival_status_changed.emit(display_name, get_active_status_tags())


func apply_channel_status(channel: String, surface_tags: Array = []) -> void:
	match channel:
		"Fluid":
			apply_status_tag("wet", DEFAULT_STATUS_DURATION_S)
		"Thermal":
			apply_status_tag("heated", DEFAULT_STATUS_DURATION_S)
		"Electric":
			apply_status_tag("conductive", DEFAULT_STATUS_DURATION_S)
			if is_wet:
				apply_status_tag("primed", DEFAULT_STATUS_DURATION_S)
		"Optical":
			apply_status_tag("primed", DEFAULT_STATUS_DURATION_S)
		"Acoustic":
			apply_status_tag("brittle", DEFAULT_STATUS_DURATION_S)
		"Kinetic":
			if is_staggered or poise <= poise_max * 0.55:
				apply_status_tag("brittle", DEFAULT_STATUS_DURATION_S)

	for st in surface_tags:
		if st != null:
			apply_status_tag(String(st), DEFAULT_STATUS_DURATION_S)


func get_active_status_tags() -> Array[String]:
	var out: Array[String] = []
	if is_wet:
		out.append("WET")
	if is_heated:
		out.append("HEATED")
	if is_conductive:
		out.append("CONDUCTIVE")
	if is_brittle:
		out.append("BRITTLE")
	if is_primed:
		out.append("PRIMED")
	return out


func get_ability_context_flags(surface_flags: int = 0) -> int:
	var flags: int = surface_flags
	if is_brittle:
		flags |= DAGExecutor.FLAG_TARGET_BRITTLE
	if is_conductive:
		flags |= DAGExecutor.FLAG_TARGET_CONDUCTIVE
	if is_wet:
		flags |= DAGExecutor.FLAG_TARGET_WET
	if is_heated:
		flags |= DAGExecutor.FLAG_TARGET_HEATED
	if is_primed:
		flags |= DAGExecutor.FLAG_TARGET_PRIMED
	if is_heated and (is_wet or (surface_flags & DAGExecutor.FLAG_SURFACE_WET) != 0):
		flags |= DAGExecutor.FLAG_THERMAL_SHOCK_DELTA
	return flags


func apply_dag_hit(
	coherence_damage_milli: int,
	poise_damage_milli: int,
	knockback: Vector3 = Vector3.ZERO,
	channel: String = "Kinetic",
	surface_tags: Array = [],
	tint: Color = Color(0.35, 0.88, 1.0)
) -> void:
	apply_channel_status(channel, surface_tags)
	var coh_dmg: float = float(coherence_damage_milli) / 1000.0
	var poi_dmg: float = float(poise_damage_milli) / 1000.0
	apply_hit(coh_dmg, poi_dmg, knockback, tint)


func apply_hit(
	coherence_dmg: float,
	poise_dmg: float,
	knockback: Vector3 = Vector3.ZERO,
	tint: Color = Color(0.35, 0.88, 1.0)
) -> void:
	_player_engaged = true
	var dmg_mult: float = STAGGER_DAMAGE_MULT if is_staggered else 1.0
	_last_hit_knockback = knockback
	coherence = maxf(0.0, coherence - coherence_dmg * dmg_mult)
	if not is_staggered:
		poise = maxf(0.0, poise - poise_dmg)
		if poise <= 0.0:
			_enter_staggered()
	velocity += knockback
	if rig_driver != null:
		rig_driver.trigger_hit_react(tint)
		if is_staggered:
			rig_driver.trigger_status_glow(Color(1.0, 0.86, 0.30), 1.0)

	# Auto-recover after brief knock-out so vertical slice sandbox stays endlessly playable
	if coherence <= 0.0:
		rival_knocked_out.emit(display_name, global_position)
		coherence = coherence_max
		poise = poise_max
		is_staggered = false
		_stagger_slump_blend = 0.0
		ai_state = CombatState.RECOVER
		_state_timer = 0.85
		_set_telegraph_visible(false)
		_set_stun_halo_visible(false)
		_set_fracture_aura_visible(false)
		clear_status_tags()
		if rig_driver != null:
			rig_driver.position.y = 0.0
			rig_driver.rotation.x = 0.0
			rig_driver.rotation.z = 0.0
			rig_driver.trigger_squash_impulse(1.28)

	rival_stats_changed.emit(display_name, coherence, coherence_max, poise, poise_max, is_staggered)


func step_ai(delta: float, player_pos: Vector3) -> void:
	_step_status_timers(delta)
	_step_stun_halo_animation(delta)
	_step_fracture_aura_animation(delta)
	_step_barrage_bolt_visual(delta)

	var to_player: Vector3 = player_pos - global_position
	to_player.y = 0.0
	var dist: float = to_player.length()
	var dir_to_player: Vector3 = to_player.normalized() if dist > 0.05 else Vector3.FORWARD

	match ai_state:
		CombatState.STAGGERED:
			_stagger_timer -= delta
			_stagger_slump_blend = minf(1.0, _stagger_slump_blend + delta * 6.5)
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 5.2, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 5.2, 0.0, 1.0))
			# Keep fractured gold-cyan aura glowing rhythmically throughout the 3.5s window
			if rig_driver != null:
				var glow_pulse: float = 0.72 + 0.25 * sin(_stun_halo_angle * 2.2)
				var glow_col: Color = Color(1.0, 0.84, 0.26).lerp(Color(0.38, 0.94, 1.0), 0.5 + 0.5 * sin(_stun_halo_angle * 1.4))
				rig_driver.trigger_status_glow(glow_col, glow_pulse)
			if _stagger_timer <= 0.0:
				_exit_staggered(dist)

		CombatState.PATROL:
			_attack_cd = maxf(0.0, _attack_cd - delta)
			var can_aggro: bool = (not peaceful_until_engaged and dist < 16.5) or (_player_engaged and dist < 18.0)
			if can_aggro:
				ai_state = CombatState.STALK_CIRCLE
			else:
				if peaceful_until_engaged and dist > 20.0:
					_player_engaged = false
				_patrol_angle += delta * 0.55
				var target := home_position + Vector3(cos(_patrol_angle) * 3.4, 0.0, sin(_patrol_angle) * 3.4)
				var to_patrol: Vector3 = target - global_position
				to_patrol.y = 0.0
				if to_patrol.length() > 0.35:
					var pdir := to_patrol.normalized()
					velocity.x = lerpf(velocity.x, pdir.x * 2.2, clampf(delta * 5.0, 0.0, 1.0))
					velocity.z = lerpf(velocity.z, pdir.z * 2.2, clampf(delta * 5.0, 0.0, 1.0))
					_facing_yaw = lerp_angle(_facing_yaw, atan2(pdir.x, pdir.z), clampf(delta * 6.0, 0.0, 1.0))

		CombatState.STALK_CIRCLE:
			_attack_cd = maxf(0.0, _attack_cd - delta)
			_strafe_flip_timer -= delta
			if _strafe_flip_timer <= 0.0:
				_strafe_sign = -_strafe_sign
				_strafe_flip_timer = 2.2

			if dist > 19.0:
				ai_state = CombatState.PATROL
			else:
				_facing_yaw = lerp_angle(_facing_yaw, atan2(dir_to_player.x, dir_to_player.z), clampf(delta * 8.5, 0.0, 1.0))
				var tangent := Vector3(-dir_to_player.z, 0.0, dir_to_player.x) * _strafe_sign
				var desired_vel := Vector3.ZERO
				var close_range: float = 3.8 if _attack_cd <= 0.6 else 4.8
				if dist > close_range:
					desired_vel = (dir_to_player * 4.1) + (tangent * 1.4)
				elif dist < 2.3:
					desired_vel = (-dir_to_player * 1.6) + (tangent * 2.6)
				else:
					desired_vel = tangent * 3.0
				velocity.x = lerpf(velocity.x, desired_vel.x, clampf(delta * 6.5, 0.0, 1.0))
				velocity.z = lerpf(velocity.z, desired_vel.z, clampf(delta * 6.5, 0.0, 1.0))

				if _attack_cd <= 0.0 and dist <= 9.8:
					var chosen := _choose_next_attack_pattern(dist)
					if chosen == "ARC_BARRAGE":
						_begin_evade_for_barrage(player_pos, dir_to_player)
					elif dist <= 5.2:
						_enter_telegraph_windup(player_pos, dir_to_player, chosen)

		CombatState.EVADE_STEP:
			# Nimble backstep out of puddles/flames before firing ARC_BARRAGE!
			_state_timer -= delta
			velocity.x = _evade_dir.x * 9.5
			velocity.z = _evade_dir.z * 9.5
			_facing_yaw = lerp_angle(_facing_yaw, atan2(dir_to_player.x, dir_to_player.z), clampf(delta * 12.0, 0.0, 1.0))
			if _state_timer <= 0.0:
				_enter_telegraph_windup(player_pos, dir_to_player, "ARC_BARRAGE")

		CombatState.TELEGRAPH_WINDUP:
			_state_timer -= delta
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 12.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 12.0, 0.0, 1.0))
			var dur: float = maxf(_active_telegraph_duration, 0.1)
			var progress: float = clampf(1.0 - (_state_timer / dur), 0.0, 1.0)

			# ARC_BARRAGE tracks softly for the first 55% of windup, then locks cleanly for Perfect Dodge!
			if _pending_attack_kind == "ARC_BARRAGE" and progress < 0.55 and dist > 0.25:
				_lunge_dir = _lunge_dir.lerp(dir_to_player, clampf(delta * 6.5, 0.0, 1.0)).normalized()
				_lunge_length = clampf(dist + 0.8, 3.8, 9.6)
				_telegraph_world_center = global_position + _lunge_dir * minf(dist, _lunge_length)

			_facing_yaw = lerp_angle(_facing_yaw, atan2(_lunge_dir.x, _lunge_dir.z), clampf(delta * 10.0, 0.0, 1.0))
			_update_telegraph_visual(progress)
			if _state_timer <= 0.0:
				_enter_lunge_strike()

		CombatState.LUNGE_STRIKE:
			_state_timer -= delta
			if _pending_attack_kind == "SPARK_LUNGE":
				velocity.x = _lunge_dir.x * _lunge_speed
				velocity.z = _lunge_dir.z * _lunge_speed
			else:
				velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 10.0, 0.0, 1.0))
				velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 10.0, 0.0, 1.0))

			# Evaluate crisp dodgeable hit check once during active strike window!
			if not _strike_hit_applied:
				var landed: bool = _check_active_strike_hit(player_pos)
				if landed:
					_strike_hit_applied = true
					var hit_origin: Vector3 = global_position if _pending_attack_kind == "SPARK_LUNGE" else _telegraph_world_center
					var kb_dir: Vector3 = (player_pos - hit_origin)
					kb_dir.y = 0.0
					kb_dir = kb_dir.normalized() if kb_dir.length_squared() > 0.01 else _lunge_dir
					match _pending_attack_kind:
						"VOLT_NOVA":
							rival_attacked_player.emit(12.0, 22.0, kb_dir * 5.6)
						"ARC_BARRAGE":
							rival_attacked_player.emit(10.0, 14.0, _lunge_dir * 4.2)
						_:
							rival_attacked_player.emit(9.0, 16.0, kb_dir * 4.8)

			if _state_timer <= 0.0:
				ai_state = CombatState.RECOVER
				_state_timer = RECOVER_DURATION_S
				_attack_cd = 1.85

		CombatState.RECOVER:
			_state_timer -= delta
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 9.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 9.0, 0.0, 1.0))
			if _state_timer <= 0.0:
				_strafe_sign = -_strafe_sign
				ai_state = CombatState.STALK_CIRCLE if dist < 16.5 else CombatState.PATROL

	if not is_on_floor():
		velocity.y -= 18.0 * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0
	move_and_slide()

	if rig_driver != null:
		rig_driver.rotation.y = _facing_yaw
		# Dramatic slump pose when Coherence Broken vs crisp upright stance otherwise
		if is_staggered:
			var wobble: float = sin(_stun_halo_angle * 2.8) * 0.045
			rig_driver.rotation.x = lerpf(0.0, 0.34, _stagger_slump_blend) + wobble
			rig_driver.rotation.z = lerpf(0.0, 0.16, _stagger_slump_blend) - wobble * 0.8
			rig_driver.position.y = lerpf(0.0, -0.13, _stagger_slump_blend)
		else:
			if _stagger_slump_blend > 0.0:
				_stagger_slump_blend = maxf(0.0, _stagger_slump_blend - delta * 7.5)
				rig_driver.rotation.x = lerpf(0.0, 0.34, _stagger_slump_blend)
				rig_driver.rotation.z = lerpf(0.0, 0.16, _stagger_slump_blend)
				rig_driver.position.y = lerpf(0.0, -0.13, _stagger_slump_blend)
		rig_driver.set_locomotion_speed(Vector2(velocity.x, velocity.z).length())


# -----------------------------------------------------------------------------
# 3-Pattern Selection & Telegraph Orchestration
# -----------------------------------------------------------------------------

func _choose_next_attack_pattern(dist_p: float) -> String:
	# Smart situational awareness: step back & fire ARC_BARRAGE when standing in wet puddle / thermal heat!
	if (is_wet or is_heated or _hazard_underfoot) and _consecutive_barrage_count < 1:
		return "ARC_BARRAGE"
	if dist_p > 5.0:
		return "ARC_BARRAGE"

	var cycle: int = _attack_counter % 3
	match cycle:
		0:
			return "SPARK_LUNGE"
		1:
			return "VOLT_NOVA" if dist_p <= 4.6 else "SPARK_LUNGE"
		_:
			return "ARC_BARRAGE"


func _begin_evade_for_barrage(player_pos: Vector3, dir_to_player: Vector3) -> void:
	ai_state = CombatState.EVADE_STEP
	_state_timer = EVADE_STEP_DURATION_S
	_pending_attack_kind = "ARC_BARRAGE"
	var lateral := Vector3(-dir_to_player.z, 0.0, dir_to_player.x) * _strafe_sign
	_evade_dir = (-dir_to_player * 0.86 + lateral * 0.51).normalized()
	_facing_yaw = atan2(dir_to_player.x, dir_to_player.z)
	if is_on_floor():
		velocity.y = 3.2
	if rig_driver != null:
		rig_driver.trigger_squash_impulse(1.22)
		rig_driver.trigger_status_glow(Color(0.55, 0.88, 1.0), 0.72)
	# Pre-set target center so queries during evade remain sensible
	_telegraph_world_center = player_pos


func _enter_telegraph_windup(player_pos: Vector3, dir_to_player: Vector3, forced_kind: String = "") -> void:
	ai_state = CombatState.TELEGRAPH_WINDUP
	_strike_hit_applied = false
	_lunge_dir = dir_to_player
	_attack_counter += 1

	var dist_p: float = Vector2(player_pos.x - global_position.x, player_pos.z - global_position.z).length()
	_pending_attack_kind = forced_kind if not forced_kind.is_empty() else _choose_next_attack_pattern(dist_p)
	if _pending_attack_kind == "ARC_BARRAGE":
		_consecutive_barrage_count += 1
	else:
		_consecutive_barrage_count = 0

	var tele_col: Color
	match _pending_attack_kind:
		"VOLT_NOVA":
			_active_telegraph_duration = VOLT_NOVA_WINDUP_S
			_telegraph_radius = 3.65
			_lunge_length = 0.0
			_telegraph_world_center = global_position
			tele_col = Color(0.28, 0.90, 1.0)
			if rig_driver != null:
				rig_driver.trigger_squash_impulse(0.70)
				rig_driver.trigger_status_glow(tele_col, 1.0)
		"ARC_BARRAGE":
			_active_telegraph_duration = ARC_BARRAGE_WINDUP_S
			_telegraph_radius = 1.45
			_lunge_length = clampf(dist_p + 0.8, 3.8, 9.6)
			_telegraph_world_center = global_position + _lunge_dir * minf(dist_p, _lunge_length)
			tele_col = Color(0.62, 0.76, 1.0)
			if rig_driver != null:
				rig_driver.trigger_squash_impulse(0.82)
				rig_driver.trigger_status_glow(tele_col, 0.92)
		_:
			_pending_attack_kind = "SPARK_LUNGE"
			_active_telegraph_duration = SPARK_LUNGE_WINDUP_S
			_telegraph_radius = 1.95
			_lunge_length = clampf(dist_p + 1.25, 3.2, 5.2)
			_lunge_speed = clampf(_lunge_length / LUNGE_DURATION_S, 12.5, 20.5)
			_telegraph_world_center = global_position + _lunge_dir * _lunge_length
			tele_col = Color(1.0, 0.70, 0.16)
			if rig_driver != null:
				rig_driver.trigger_squash_impulse(0.74)
				rig_driver.trigger_status_glow(tele_col, 0.96)

	_state_timer = _active_telegraph_duration
	_configure_telegraph_colors(tele_col)
	_set_telegraph_visible(true)
	_update_telegraph_visual(0.04)

	rival_telegraph_started.emit(
		display_name,
		_pending_attack_kind,
		_telegraph_world_center,
		_telegraph_radius,
		_active_telegraph_duration
	)


func _enter_lunge_strike() -> void:
	ai_state = CombatState.LUNGE_STRIKE
	_state_timer = LUNGE_DURATION_S
	_set_telegraph_visible(false)
	if rig_driver != null:
		rig_driver.trigger_attack_pose(0.45)

	if _pending_attack_kind == "ARC_BARRAGE":
		_bolt_origin = global_position + Vector3(0.0, 0.72, 0.0)
		_bolt_target = _telegraph_world_center + Vector3(0.0, 0.65, 0.0)
		_bolt_anim_timer = 0.24
		if _barrage_bolt_root != null:
			_barrage_bolt_root.visible = true
		rival_bolt_fired.emit(_bolt_origin, _bolt_target, _primary_attack_channel())


func _check_active_strike_hit(player_pos: Vector3) -> bool:
	var d_body: float = Vector2(player_pos.x - global_position.x, player_pos.z - global_position.z).length()
	var d_zone: float = Vector2(player_pos.x - _telegraph_world_center.x, player_pos.z - _telegraph_world_center.z).length()

	match _pending_attack_kind:
		"VOLT_NOVA":
			return d_zone <= _telegraph_radius
		"ARC_BARRAGE":
			if d_zone <= _telegraph_radius:
				return true
			# Check perpendicular distance along the telegraphed bolt line segment
			var a := Vector2(_bolt_origin.x, _bolt_origin.z)
			var b := Vector2(_bolt_target.x, _bolt_target.z)
			var p := Vector2(player_pos.x, player_pos.z)
			var ab := b - a
			var len_sq: float = ab.length_squared()
			if len_sq > 0.01:
				var t: float = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
				var closest := a + ab * t
				return p.distance_to(closest) <= 0.95
			return false
		_:
			# SPARK_LUNGE
			return (d_body <= 1.85) or (_state_timer <= LUNGE_DURATION_S * 0.55 and d_zone <= _telegraph_radius)


func _enter_staggered() -> void:
	is_staggered = true
	ai_state = CombatState.STAGGERED
	_stagger_timer = STAGGER_DURATION_S
	_stagger_slump_blend = 0.0
	_set_telegraph_visible(false)
	_set_stun_halo_visible(true)
	_set_fracture_aura_visible(true)

	# Dramatic stagger launch recoil with sparks!
	var recoil_dir: Vector3 = _last_hit_knockback
	recoil_dir.y = 0.0
	if recoil_dir.length_squared() > 0.04:
		recoil_dir = recoil_dir.normalized()
	else:
		recoil_dir = Vector3(-sin(_facing_yaw), 0.0, -cos(_facing_yaw)).normalized()
	velocity = recoil_dir * 6.4 + Vector3(0.0, 3.2, 0.0)

	if rig_driver != null:
		rig_driver.trigger_squash_impulse(0.68)
		rig_driver.trigger_status_glow(Color(1.0, 0.86, 0.28), 1.0)

	rival_staggered.emit(display_name)


func _exit_staggered(dist_to_player: float) -> void:
	is_staggered = false
	poise = poise_max
	ai_state = CombatState.STALK_CIRCLE if dist_to_player < 16.5 else CombatState.PATROL
	_attack_cd = 1.25
	_set_stun_halo_visible(false)
	_set_fracture_aura_visible(false)
	if rig_driver != null:
		rig_driver.trigger_squash_impulse(1.18)
	rival_stagger_recovered.emit(display_name)
	rival_stats_changed.emit(display_name, coherence, coherence_max, poise, poise_max, is_staggered)


func _primary_attack_channel() -> String:
	var abls: Array = blueprint.get("abilities", [])
	if not abls.is_empty() and typeof(abls[0]) == TYPE_DICTIONARY:
		var tags: Array = (abls[0] as Dictionary).get("channel_tags", [])
		if not tags.is_empty():
			return String(tags[0])
	return "Electric"


func _step_status_timers(delta: float) -> void:
	var changed: bool = false
	for k in ["wet", "heated", "conductive", "brittle", "primed"]:
		var t: float = float(_status_timers[k])
		if t > 0.0:
			t = maxf(0.0, t - delta)
			_status_timers[k] = t
			if t <= 0.0:
				match k:
					"wet":
						if is_wet:
							is_wet = false
							changed = true
					"heated":
						if is_heated:
							is_heated = false
							changed = true
					"conductive":
						if is_conductive and not _innate_conductive:
							is_conductive = false
							changed = true
					"brittle":
						if is_brittle:
							is_brittle = false
							changed = true
					"primed":
						if is_primed:
							is_primed = false
							changed = true
	if changed:
		rival_status_changed.emit(display_name, get_active_status_tags())


# -----------------------------------------------------------------------------
# Pre-Allocated Ground Telegraphs (Directional Lane + Concentric Nova + Beam)
# -----------------------------------------------------------------------------

func _build_telegraph_visual() -> void:
	# 1. Outer crisp glowing ground ring (VOLT_NOVA boundary / ARC_BARRAGE impact reticle)
	_telegraph_mesh = MeshInstance3D.new()
	_telegraph_mesh.name = "GroundTelegraphRing"
	var outer_torus := TorusMesh.new()
	outer_torus.inner_radius = 0.90
	outer_torus.outer_radius = 1.0
	outer_torus.rings = 28
	outer_torus.ring_segments = 6
	_telegraph_mesh.mesh = outer_torus
	_telegraph_ring_mat = StandardMaterial3D.new()
	_telegraph_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_ring_mat.albedo_color = Color(1.0, 0.70, 0.16, 0.92)
	_telegraph_ring_mat.emission_enabled = true
	_telegraph_ring_mat.emission = Color(1.0, 0.72, 0.18)
	_telegraph_ring_mat.emission_energy_multiplier = 2.6
	_telegraph_mesh.material_override = _telegraph_ring_mat
	_telegraph_mesh.position = Vector3(0.0, 0.08, 0.0)
	_telegraph_mesh.visible = false
	add_child(_telegraph_mesh)

	# Concentric inner expanding warning ring (converges outward to meet outer edge at exact impact!)
	_telegraph_inner_ring = MeshInstance3D.new()
	_telegraph_inner_ring.name = "TelegraphConcentricRing"
	var inner_torus := TorusMesh.new()
	inner_torus.inner_radius = 0.86
	inner_torus.outer_radius = 0.96
	inner_torus.rings = 24
	inner_torus.ring_segments = 6
	_telegraph_inner_ring.mesh = inner_torus
	_telegraph_inner_ring_mat = StandardMaterial3D.new()
	_telegraph_inner_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_inner_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_inner_ring_mat.albedo_color = Color(0.85, 0.96, 1.0, 0.94)
	_telegraph_inner_ring_mat.emission_enabled = true
	_telegraph_inner_ring_mat.emission = Color(0.50, 0.94, 1.0)
	_telegraph_inner_ring_mat.emission_energy_multiplier = 3.2
	_telegraph_inner_ring.material_override = _telegraph_inner_ring_mat
	_telegraph_mesh.add_child(_telegraph_inner_ring)

	# Expanding translucent inner fill disc
	_telegraph_fill_mesh = MeshInstance3D.new()
	_telegraph_fill_mesh.name = "TelegraphProgressDisc"
	var disc := CylinderMesh.new()
	disc.top_radius = 0.92
	disc.bottom_radius = 0.92
	disc.height = 0.02
	disc.radial_segments = 24
	_telegraph_fill_mesh.mesh = disc
	_telegraph_fill_mat = StandardMaterial3D.new()
	_telegraph_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_fill_mat.albedo_color = Color(1.0, 0.64, 0.14, 0.28)
	_telegraph_fill_mesh.material_override = _telegraph_fill_mat
	_telegraph_mesh.add_child(_telegraph_fill_mesh)

	# Forward directional chevron wedge
	_telegraph_arrow_mesh = MeshInstance3D.new()
	_telegraph_arrow_mesh.name = "TelegraphLungeArrow"
	var wedge := PrismMesh.new()
	wedge.size = Vector3(0.72, 0.04, 0.95)
	_telegraph_arrow_mesh.mesh = wedge
	_telegraph_arrow_mat = StandardMaterial3D.new()
	_telegraph_arrow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_arrow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_arrow_mat.albedo_color = Color(1.0, 0.85, 0.35, 0.88)
	_telegraph_arrow_mesh.material_override = _telegraph_arrow_mat
	_telegraph_arrow_mesh.position = Vector3(0.0, 0.02, 0.65)
	_telegraph_mesh.add_child(_telegraph_arrow_mesh)

	# 2. Directional Glowing Ground Lane Strip (for SPARK_LUNGE & ARC_BARRAGE line!)
	_telegraph_lane_root = Node3D.new()
	_telegraph_lane_root.name = "GroundTelegraphLaneStrip"
	_telegraph_lane_root.position = Vector3(0.0, 0.085, 0.0)
	_telegraph_lane_root.visible = false
	add_child(_telegraph_lane_root)

	_telegraph_lane_mat = StandardMaterial3D.new()
	_telegraph_lane_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_lane_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_lane_mat.albedo_color = Color(1.0, 0.70, 0.16, 0.26)
	_telegraph_lane_mat.emission_enabled = true
	_telegraph_lane_mat.emission = Color(1.0, 0.72, 0.18)
	_telegraph_lane_mat.emission_energy_multiplier = 2.0

	_telegraph_lane_edge_mat = StandardMaterial3D.new()
	_telegraph_lane_edge_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_lane_edge_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_lane_edge_mat.albedo_color = Color(1.0, 0.86, 0.36, 0.92)
	_telegraph_lane_edge_mat.emission_enabled = true
	_telegraph_lane_edge_mat.emission = Color(1.0, 0.84, 0.32)
	_telegraph_lane_edge_mat.emission_energy_multiplier = 3.0

	var strip_box := BoxMesh.new()
	strip_box.size = Vector3(1.0, 0.02, 1.0)
	_telegraph_lane_strip = MeshInstance3D.new()
	_telegraph_lane_strip.name = "LaneFillStrip"
	_telegraph_lane_strip.mesh = strip_box
	_telegraph_lane_strip.material_override = _telegraph_lane_mat
	_telegraph_lane_root.add_child(_telegraph_lane_strip)

	# Left & Right glowing lane boundary rails
	var rail_box := BoxMesh.new()
	rail_box.size = Vector3(0.075, 0.03, 1.0)
	for side in [-1.0, 1.0]:
		var rail := MeshInstance3D.new()
		rail.mesh = rail_box
		rail.material_override = _telegraph_lane_edge_mat
		rail.position = Vector3(side * 0.5, 0.01, 0.5)
		_telegraph_lane_root.add_child(rail)
		_telegraph_lane_rails.append(rail)

	# 3 Animated marching directional chevrons along the lunge lane
	var chev_mesh := PrismMesh.new()
	chev_mesh.size = Vector3(0.62, 0.035, 0.42)
	for i in range(3):
		var chev := MeshInstance3D.new()
		chev.mesh = chev_mesh
		chev.material_override = _telegraph_lane_edge_mat
		chev.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		_telegraph_lane_root.add_child(chev)
		_telegraph_lane_chevrons.append(chev)


func _configure_telegraph_colors(col: Color) -> void:
	if _telegraph_ring_mat != null:
		_telegraph_ring_mat.albedo_color = Color(col.r, col.g, col.b, 0.92)
		_telegraph_ring_mat.emission = col
	if _telegraph_inner_ring_mat != null:
		var hi := col.lightened(0.32)
		_telegraph_inner_ring_mat.albedo_color = Color(hi.r, hi.g, hi.b, 0.96)
		_telegraph_inner_ring_mat.emission = hi
	if _telegraph_fill_mat != null:
		_telegraph_fill_mat.albedo_color = Color(col.r, col.g, col.b, 0.26)
	if _telegraph_arrow_mat != null:
		var aw := col.lightened(0.22)
		_telegraph_arrow_mat.albedo_color = Color(aw.r, aw.g, aw.b, 0.92)
	if _telegraph_lane_mat != null:
		_telegraph_lane_mat.albedo_color = Color(col.r, col.g, col.b, 0.24)
		_telegraph_lane_mat.emission = col
	if _telegraph_lane_edge_mat != null:
		var ed := col.lightened(0.28)
		_telegraph_lane_edge_mat.albedo_color = Color(ed.r, ed.g, ed.b, 0.94)
		_telegraph_lane_edge_mat.emission = ed


func _set_telegraph_visible(vis: bool) -> void:
	if _telegraph_mesh != null:
		_telegraph_mesh.visible = vis
	if _telegraph_lane_root != null:
		_telegraph_lane_root.visible = vis and (_pending_attack_kind == "SPARK_LUNGE" or _pending_attack_kind == "ARC_BARRAGE")


func _update_telegraph_visual(progress: float) -> void:
	if _telegraph_mesh == null:
		return

	# Final 0.18s ZZZ "Dodge Glint": sharp high-energy white-gold flash cue!
	var dodge_cue_boost: float = 1.8 if _state_timer <= 0.18 else 0.0
	var yaw_dir: float = atan2(_lunge_dir.x, _lunge_dir.z)

	var local_offset: Vector3 = _telegraph_world_center - global_position
	local_offset.y = 0.08
	_telegraph_mesh.position = local_offset
	_telegraph_mesh.rotation.y = yaw_dir

	if _pending_attack_kind == "VOLT_NOVA":
		# Concentric expanding warning ring: fixed outer danger boundary + inner ring racing outward!
		var pulse: float = 1.0 + 0.04 * sin(progress * PI * 8.0)
		_telegraph_mesh.scale = Vector3(_telegraph_radius * pulse, 1.0, _telegraph_radius * pulse)
		if _telegraph_inner_ring != null:
			_telegraph_inner_ring.visible = true
			var c_s: float = clampf(0.14 + 0.86 * progress, 0.14, 1.0)
			_telegraph_inner_ring.scale = Vector3(c_s, 1.0, c_s)
		if _telegraph_fill_mesh != null:
			var f_s: float = clampf(0.14 + 0.86 * progress, 0.14, 1.0)
			_telegraph_fill_mesh.scale = Vector3(f_s, 1.0, f_s)
		if _telegraph_arrow_mesh != null:
			_telegraph_arrow_mesh.visible = false
		if _telegraph_lane_root != null:
			_telegraph_lane_root.visible = false
	else:
		# SPARK_LUNGE & ARC_BARRAGE: glowing directional lane strip + impact ring!
		var pulse_r: float = 1.0 + 0.07 * sin(progress * PI * 6.0)
		var outer_r: float = _telegraph_radius * (0.76 + 0.24 * progress) * pulse_r
		_telegraph_mesh.scale = Vector3(outer_r, 1.0, outer_r)
		if _telegraph_inner_ring != null:
			_telegraph_inner_ring.visible = true
			var i_s: float = clampf(0.22 + 0.78 * progress, 0.22, 1.0)
			_telegraph_inner_ring.scale = Vector3(i_s, 1.0, i_s)
		if _telegraph_fill_mesh != null:
			_telegraph_fill_mesh.scale = Vector3(clampf(0.20 + 0.80 * progress, 0.20, 1.0), 1.0, clampf(0.20 + 0.80 * progress, 0.20, 1.0))
		if _telegraph_arrow_mesh != null:
			_telegraph_arrow_mesh.visible = (_pending_attack_kind == "SPARK_LUNGE")

		if _telegraph_lane_root != null:
			_telegraph_lane_root.visible = true
			_telegraph_lane_root.position = Vector3(0.0, 0.085, 0.0)
			_telegraph_lane_root.rotation.y = yaw_dir
			var lane_w: float = 1.68 if _pending_attack_kind == "SPARK_LUNGE" else 0.54
			var lane_l: float = maxf(2.0, _lunge_length)
			if _telegraph_lane_strip != null:
				_telegraph_lane_strip.scale = Vector3(lane_w, 1.0, lane_l * clampf(0.28 + 0.72 * progress, 0.28, 1.0))
				_telegraph_lane_strip.position = Vector3(0.0, 0.0, _telegraph_lane_strip.scale.z * 0.5)
			for idx_r in range(_telegraph_lane_rails.size()):
				var side_s: float = -1.0 if idx_r == 0 else 1.0
				var rail: MeshInstance3D = _telegraph_lane_rails[idx_r]
				rail.scale = Vector3(1.0, 1.0, lane_l)
				rail.position = Vector3(side_s * (lane_w * 0.5), 0.012, lane_l * 0.5)
			for idx_c in range(_telegraph_lane_chevrons.size()):
				var chev: MeshInstance3D = _telegraph_lane_chevrons[idx_c]
				var phase: float = fmod(progress * 2.2 + float(idx_c) / float(_telegraph_lane_chevrons.size()), 1.0)
				chev.position = Vector3(0.0, 0.025, 0.35 + phase * (lane_l - 0.6))
				var cs: float = (lane_w * 0.56) * (0.75 + 0.25 * sin(phase * PI))
				chev.scale = Vector3(cs, 1.0, 0.9)

	if _telegraph_fill_mat != null:
		_telegraph_fill_mat.albedo_color.a = clampf(0.16 + 0.36 * progress, 0.16, 0.54)
	if _telegraph_ring_mat != null:
		_telegraph_ring_mat.emission_energy_multiplier = 2.2 + 2.4 * progress + dodge_cue_boost
	if _telegraph_lane_edge_mat != null:
		_telegraph_lane_edge_mat.emission_energy_multiplier = 2.4 + 2.2 * progress + dodge_cue_boost


func _build_barrage_bolt_visual() -> void:
	_barrage_bolt_root = Node3D.new()
	_barrage_bolt_root.name = "ArcBarrageBoltVisual"
	_barrage_bolt_root.visible = false
	add_child(_barrage_bolt_root)

	var bolt_mesh := CylinderMesh.new()
	bolt_mesh.top_radius = 0.06
	bolt_mesh.bottom_radius = 0.14
	bolt_mesh.height = 1.45
	bolt_mesh.radial_segments = 6

	_barrage_bolt_mat = StandardMaterial3D.new()
	_barrage_bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_barrage_bolt_mat.albedo_color = Color(0.84, 0.96, 1.0)
	_barrage_bolt_mat.emission_enabled = true
	_barrage_bolt_mat.emission = Color(0.42, 0.88, 1.0)
	_barrage_bolt_mat.emission_energy_multiplier = 4.0

	_barrage_bolt_core = MeshInstance3D.new()
	_barrage_bolt_core.mesh = bolt_mesh
	_barrage_bolt_core.material_override = _barrage_bolt_mat
	_barrage_bolt_core.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	_barrage_bolt_root.add_child(_barrage_bolt_core)


func _step_barrage_bolt_visual(delta: float) -> void:
	if _barrage_bolt_root == null or not _barrage_bolt_root.visible:
		return
	_bolt_anim_timer -= delta
	if _bolt_anim_timer <= 0.0:
		_barrage_bolt_root.visible = false
		return
	var prog: float = clampf(1.0 - (_bolt_anim_timer / 0.24), 0.0, 1.0)
	var world_p: Vector3 = _bolt_origin.lerp(_bolt_target, prog)
	_barrage_bolt_root.global_position = world_p
	var diff: Vector3 = _bolt_target - _bolt_origin
	if diff.length_squared() > 0.01:
		var dir: Vector3 = diff.normalized()
		var up_r := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		_barrage_bolt_root.basis = Basis.looking_at(dir, up_r)
	var s_val: float = 1.15 - 0.35 * prog
	_barrage_bolt_root.scale = Vector3(s_val, s_val, 1.35)


# -----------------------------------------------------------------------------
# Pre-Allocated Coherence Break Stun Halo & Fractured Gold-Cyan Aura
# -----------------------------------------------------------------------------

func _build_stun_halo_visual() -> void:
	_stun_halo_root = Node3D.new()
	_stun_halo_root.name = "CoherenceBreakStunHalo"
	_stun_halo_root.position = Vector3(0.0, 1.38, 0.0)
	_stun_halo_root.visible = false
	add_child(_stun_halo_root)

	# 4 sculpted low-poly diamond stun stars + 4 electric cyan accent sparks orbiting crown
	var star_mesh := BoxMesh.new()
	star_mesh.size = Vector3(0.14, 0.14, 0.14)
	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.055
	spark_mesh.height = 0.11
	spark_mesh.radial_segments = 6
	spark_mesh.rings = 4

	var gold_mat := StandardMaterial3D.new()
	gold_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold_mat.albedo_color = Color(1.0, 0.88, 0.30)
	gold_mat.emission_enabled = true
	gold_mat.emission = Color(1.0, 0.82, 0.22)
	gold_mat.emission_energy_multiplier = 2.6

	var cyan_mat := StandardMaterial3D.new()
	cyan_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cyan_mat.albedo_color = Color(0.42, 0.94, 1.0)
	cyan_mat.emission_enabled = true
	cyan_mat.emission = Color(0.35, 0.90, 1.0)
	cyan_mat.emission_energy_multiplier = 2.4

	for i in range(8):
		var mi := MeshInstance3D.new()
		mi.name = "StunPip_%d" % i
		if i % 2 == 0:
			mi.mesh = star_mesh
			mi.material_override = gold_mat
			mi.rotation_degrees = Vector3(45.0, 0.0, 45.0)
		else:
			mi.mesh = spark_mesh
			mi.material_override = cyan_mat
		_stun_halo_root.add_child(mi)
		_stun_stars.append(mi)


func _build_fracture_aura_visual() -> void:
	_fracture_aura_root = Node3D.new()
	_fracture_aura_root.name = "CoherenceFractureAura"
	_fracture_aura_root.position = Vector3(0.0, 0.62, 0.0)
	_fracture_aura_root.visible = false
	add_child(_fracture_aura_root)

	_fracture_gold_mat = StandardMaterial3D.new()
	_fracture_gold_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fracture_gold_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fracture_gold_mat.albedo_color = Color(1.0, 0.86, 0.28, 0.82)
	_fracture_gold_mat.emission_enabled = true
	_fracture_gold_mat.emission = Color(1.0, 0.82, 0.24)
	_fracture_gold_mat.emission_energy_multiplier = 2.8

	_fracture_cyan_mat = StandardMaterial3D.new()
	_fracture_cyan_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fracture_cyan_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fracture_cyan_mat.albedo_color = Color(0.38, 0.94, 1.0, 0.80)
	_fracture_cyan_mat.emission_enabled = true
	_fracture_cyan_mat.emission = Color(0.32, 0.92, 1.0)
	_fracture_cyan_mat.emission_energy_multiplier = 2.6

	# Fractured crystal ground aura ring
	var ring_m := TorusMesh.new()
	ring_m.inner_radius = 0.88
	ring_m.outer_radius = 1.02
	ring_m.rings = 16
	ring_m.ring_segments = 5
	_fracture_ground_ring = MeshInstance3D.new()
	_fracture_ground_ring.mesh = ring_m
	_fracture_ground_ring.material_override = _fracture_gold_mat
	_fracture_ground_ring.position = Vector3(0.0, -0.52, 0.0)
	_fracture_aura_root.add_child(_fracture_ground_ring)

	# 6 Hovering fractured gold-cyan diamond shards orbiting the broken Rival
	var shard_m := PrismMesh.new()
	shard_m.size = Vector3(0.16, 0.36, 0.07)
	for i in range(6):
		var sh := MeshInstance3D.new()
		sh.name = "FractureShard_%d" % i
		sh.mesh = shard_m
		sh.material_override = _fracture_gold_mat if i % 2 == 0 else _fracture_cyan_mat
		_fracture_aura_root.add_child(sh)
		_fracture_shards.append(sh)


func _set_stun_halo_visible(vis: bool) -> void:
	if _stun_halo_root != null:
		_stun_halo_root.visible = vis


func _set_fracture_aura_visible(vis: bool) -> void:
	if _fracture_aura_root != null:
		_fracture_aura_root.visible = vis


func _step_stun_halo_animation(delta: float) -> void:
	if _stun_halo_root == null or not _stun_halo_root.visible:
		return
	_stun_halo_angle += delta * 4.4
	var n: int = _stun_stars.size()
	for i in range(n):
		var ang: float = _stun_halo_angle + (float(i) / float(n)) * TAU
		var rad: float = 0.56 if i % 2 == 0 else 0.44
		var bob: float = sin(_stun_halo_angle * 2.0 + float(i) * 1.1) * 0.07
		var mi: MeshInstance3D = _stun_stars[i]
		mi.position = Vector3(cos(ang) * rad, bob, sin(ang) * rad)
		mi.rotation.y = -ang * 2.0


func _step_fracture_aura_animation(delta: float) -> void:
	if _fracture_aura_root == null or not _fracture_aura_root.visible:
		return
	var pulse: float = 1.0 + 0.10 * sin(_stun_halo_angle * 2.4)
	if _fracture_ground_ring != null:
		_fracture_ground_ring.rotation.y -= delta * 1.8
		_fracture_ground_ring.scale = Vector3(pulse, 1.0, pulse)
	var n: int = _fracture_shards.size()
	for i in range(n):
		var ang: float = -_stun_halo_angle * 0.72 + (float(i) / float(n)) * TAU
		var rad: float = 0.82 + 0.08 * sin(_stun_halo_angle * 1.8 + float(i))
		var y_off: float = sin(_stun_halo_angle * 1.6 + float(i) * 1.4) * 0.24
		var sh: MeshInstance3D = _fracture_shards[i]
		sh.position = Vector3(cos(ang) * rad, y_off, sin(ang) * rad)
		sh.rotation = Vector3(0.35 * sin(_stun_halo_angle + float(i)), -ang, 0.42)
