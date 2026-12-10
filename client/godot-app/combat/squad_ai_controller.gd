class_name SquadAIController
extends Node3D
## Autonomous 1-3 Simultaneously Deployed Scanmon Squad AI Controller ().
##
## Manages up to 3 simultaneously deployed Pipeline 3B Scanmon (`MAX_SQUAD_SLOTS = 3`) with
## grounded ArrayMesh contact shadows & optical aperture deploy rings (0 raw primitives!):
##   - Dynamic out-of-combat V/triangle formation around the Human Trainer with obstacle
##     avoidance, inter-squad separation, and curious interactive prop inspection.
##   - Real Tier A integer `AbilityDAGExecutor`-powered combat AI with angular flanking
##     (`0 deg`, `+115 deg`, `-115 deg`), telegraph dodging, and intentional environmental
##     reaction combo chaining (hydrant rupture -> wet puddle -> Electric Arc / Steam Quench!).
##   - Live Trainer Tactical Orders: `FOCUS` (`[Q]`), `BURST` (`[E]` staggered 0.16s signature
##     cadence), and `RECALL` (`[R]` protective regroup + boosted poise recovery).
##   - Seamless `set_synchro_override_slot()` so in Direct Synchro Mode (`[V]`) the player
##     controls the lead Scanmon while the other 1-2 deployed Scanmon KEEP FIGHTING AUTONOMOUSLY!

const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const DAGExecutor = preload("res://sim_core/ability_dag_executor.gd")
const TrainerCtrl = preload("res://combat/trainer_controller.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")
const RG = preload("res://sim_core/reaction_graph.gd")

const MAX_SQUAD_SLOTS: int = 3
const FLANK_ANGLES_RAD: PackedFloat32Array = [0.0, 2.0071286, -2.0071286]  # 0°, +115°, -115°
const BURST_STAGGER_S: float = 0.16
const INTER_SQUAD_MIN_SEP_M: float = 1.45
const TRAINER_MIN_SEP_M: float = 1.25
const COMBAT_ENGAGE_RANGE_M: float = 24.0
const PROP_CURIOSITY_SEARCH_M: float = 9.5
const PROP_CURIOSITY_STOP_M: float = 1.32
const TELEGRAPH_DODGE_RANGE_M: float = 7.6
const TELEGRAPH_DODGE_DURATION_S: float = 0.28
const TELEGRAPH_DODGE_COOLDOWN_S: float = 1.75
const RECALL_HOLD_DURATION_S: float = 2.60

signal squad_ability_fired(
	slot_idx: int,
	species_name: String,
	origin: Vector3,
	forward: Vector3,
	channel: String,
	damage_milli: int,
	poise_milli: int,
	range_m: float,
	radius_m: float,
	ability_name: String,
	target_node: Node3D
)
signal squad_unit_deployed(slot_idx: int, species_id: String, world_pos: Vector3)
signal squad_unit_recalled(slot_idx: int, species_id: String)
signal squad_order_issued(order_kind: String, active_count: int)
signal squad_prop_curiosity(species_name: String, prop_id: String)
signal squad_state_changed(entries: Array)
signal squad_combo_chain_triggered(chain_kind: String, primer_species: String, detonator_species: String, target_pos: Vector3)


class SquadUnit extends RefCounted:
	var slot_idx: int = 0
	var roster_idx: int = 0
	var species_id: String = ""
	var display_name: String = "Scanmon"
	var dominant_material: String = "ceramic_mineral"
	var accent_color: Color = Color("#D95232")
	var blueprint: Dictionary = {}
	var deployed: bool = false
	var synchro_hidden: bool = false

	var root_node: Node3D = null
	var height_m: float = 0.0  # measured once at deploy, for the overhead tag anchor
	var rig_driver: RigDriver = null
	var contact_shadow: MeshInstance3D = null
	var ally_ring: MeshInstance3D = null
	var ally_pips_mesh: MeshInstance3D = null
	var aperture_ring: MeshInstance3D = null
	var aperture_mat: StandardMaterial3D = null
	var aperture_timer: float = 0.0
	var aperture_duration: float = 0.52
	var deploy_arc: MeshInstance3D = null
	var deploy_arc_mat: StandardMaterial3D = null
	var deploy_arc_timer: float = 0.0
	var deploy_arc_duration: float = 0.48
	var deploy_arc_origin: Vector3 = Vector3.ZERO
	var deploy_arc_color: Color = Color("#39D99B")

	var dag_executor: DAGExecutor = null
	var coherence_max: float = 75.0
	var coherence: float = 75.0
	var poise_max: float = 74.0
	var poise: float = 74.0
	var move_speed: float = 5.8

	var world_pos: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO
	var facing_yaw: float = 0.0
	var ai_mode: String = "formation"  # formation | curious | combat | dodge | recall | burst | photo

	# Out-of-combat prop curiosity state
	var curiosity_cooldown: float = 5.0
	var curiosity_timer: float = 0.0
	var curious_prop_id: String = ""
	var curious_prop_pos: Vector3 = Vector3.ZERO
	var curious_hop_fired: bool = false

	# Combat / Dodge / Burst state
	var dodge_timer: float = 0.0
	var dodge_dir: Vector3 = Vector3.RIGHT
	var dodge_cd: float = 0.0
	var burst_pending: bool = false
	var burst_delay: float = 0.0
	var focus_surge_timer: float = 0.0
	var recall_timer: float = 0.0
	var attack_think_cd: float = 0.0
	var tick_accum: float = 0.0
	var pending_target: Node3D = null
	var pending_aim_override: Vector3 = Vector3.ZERO
	var has_pending_aim_override: bool = false
	var last_reaction_combo: String = ""


var theme_rim_tint: Color = Color(0.812, 0.902, 1.0)

var _units: Array[SquadUnit] = []
var _synchro_override_slot: int = -1
var _focus_target: Node3D = null
var _photo_mode_active: bool = false
var _last_trainer_pos: Vector3 = Vector3.ZERO
var _last_trainer_yaw: float = 0.0
var _last_combat_targets: Array[Node3D] = []
var _last_world_props: Array[Dictionary] = []
var _hud_sync_accum: float = 0.0

# Shared Elemental Priming Board for smarter inter-squad combo chaining!
# Tracks recent squadmate priming (`wet`, `thermal`, `electric`, `brittle`) so teammates
# deliberately chain Wet -> Electric (Arc Chain!) and Thermal <-> Fluid (Steam Quench!).
var _squad_priming_board: Dictionary = {}
var _combo_chain_history: Array[Dictionary] = []
var _sim_clock_s: float = 0.0


# =============================================================================
# Public Roster, Deployment & Synchro Override API
# =============================================================================

func configure_roster(
	blueprints: Array,
	initial_deploy_count: int = 3,
	trainer_pos: Vector3 = Vector3.ZERO,
	trainer_yaw: float = 0.0,
	rim_tint: Color = Color(0.812, 0.902, 1.0)
) -> int:
	theme_rim_tint = rim_tint
	_last_trainer_pos = trainer_pos
	_last_trainer_yaw = trainer_yaw
	_focus_target = null
	_photo_mode_active = false
	_synchro_override_slot = -1
	_clear_all_units()

	var slot_limit: int = mini(MAX_SQUAD_SLOTS, blueprints.size())
	var deploy_target: int = clampi(initial_deploy_count, 0, slot_limit)

	for i in range(slot_limit):
		var raw_bp: Variant = blueprints[i]
		if typeof(raw_bp) != TYPE_DICTIONARY:
			continue
		var bp: Dictionary = (raw_bp as Dictionary).duplicate(true)
		var unit := _create_unit(i, i, bp)
		if unit == null:
			continue
		_units.append(unit)

	for i in range(_units.size()):
		var u: SquadUnit = _units[i]
		if i < deploy_target:
			_deploy_unit_internal(u, trainer_pos, trainer_yaw, deploy_target, true)
		else:
			u.deployed = false
			u.root_node.visible = false

	_emit_squad_state()
	return get_deployed_count()


func toggle_deploy_slot(slot_idx: int, trainer_pos: Vector3, trainer_yaw: float) -> bool:
	if slot_idx < 0 or slot_idx >= _units.size():
		return false
	_last_trainer_pos = trainer_pos
	_last_trainer_yaw = trainer_yaw
	var u: SquadUnit = _units[slot_idx]
	if u.deployed:
		_recall_unit_internal(u, true)
		_emit_squad_state()
		return false
	var next_count: int = get_deployed_count() + 1
	_deploy_unit_internal(u, trainer_pos, trainer_yaw, next_count, true)
	_emit_squad_state()
	return true


func set_deployed_count(count: int, trainer_pos: Vector3, trainer_yaw: float) -> int:
	_last_trainer_pos = trainer_pos
	_last_trainer_yaw = trainer_yaw
	var clamped: int = clampi(count, 0, _units.size())
	for i in range(_units.size()):
		var u: SquadUnit = _units[i]
		if i < clamped:
			if not u.deployed:
				_deploy_unit_internal(u, trainer_pos, trainer_yaw, clamped, true)
		else:
			if u.deployed:
				_recall_unit_internal(u, true)
	_emit_squad_state()
	return get_deployed_count()


func get_deployed_count() -> int:
	var n: int = 0
	for u in _units:
		if u.deployed:
			n += 1
	return n


func get_active_squad_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var lead_idx: int = _resolve_lead_slot_index()
	for u in _units:
		entries.append({
			"slot_idx": u.slot_idx,
			"roster_idx": u.roster_idx,
			"species_id": u.species_id,
			"display_name": u.display_name,
			"dominant_material": u.dominant_material,
			"accent_color": u.accent_color,
			"coherence": u.coherence,
			"coherence_max": u.coherence_max,
			"poise": u.poise,
			"poise_max": u.poise_max,
			"active": u.deployed,
			"is_lead": (u.slot_idx == lead_idx),
			"ai_mode": u.ai_mode,
		})
	return entries


func get_deployed_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for u in _units:
		if u.deployed:
			out.append(u.world_pos)
	return out


func get_lead_deployed_node() -> Node3D:
	for u in _units:
		if u.deployed and not u.synchro_hidden and u.root_node != null and is_instance_valid(u.root_node):
			return u.root_node
	for u in _units:
		if u.deployed and u.root_node != null and is_instance_valid(u.root_node):
			return u.root_node
	return null


func get_squad_unit_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for u in _units:
		if u.root_node != null and is_instance_valid(u.root_node):
			out.append(u.root_node)
	return out


static func measure_body_height_m(body: Node3D) -> float:
	## Top of a creature's visible meshes above its origin, in metres. 0.0 when it cannot be measured.
	if body == null or not is_instance_valid(body) or not body.is_inside_tree():
		return 0.0
	var h: float = _mesh_top_y(body, body, -INF) - body.global_position.y
	return h if (h > 0.05 and h < 6.0) else 0.0


static func _mesh_top_y(node: Node, root: Node, top: float) -> float:
	if node != root and node is Node3D and not (node as Node3D).visible:
		return top
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		var box: AABB = mi.mesh.get_aabb()
		var xf: Transform3D = mi.global_transform
		for i in 8:
			top = maxf(top, (xf * box.get_endpoint(i)).y)
	for child in node.get_children():
		top = _mesh_top_y(child, root, top)
	return top


func get_ally_combatant_markers() -> Array[Dictionary]:
	## Returns live world-space overhead marker descriptors for every visible deployed squad member.
	var out: Array[Dictionary] = []
	for u in _units:
		if not u.deployed or u.synchro_hidden:
			continue
		if u.root_node == null or not is_instance_valid(u.root_node) or not u.root_node.visible:
			continue
		var wpos: Vector3 = u.root_node.global_position if u.root_node.is_inside_tree() else u.world_pos
		out.append({
			"id": "ally_slot_%d" % u.slot_idx,
			"faction": "ally",
			"slot_num": u.slot_idx + 1,
			"name": u.display_name,
			"world_pos": wpos if u.height_m > 0.0 else wpos + Vector3(0.0, 1.38, 0.0),
			"height_m": u.height_m,
			"hp_ratio": clampf(u.coherence / maxf(1.0, u.coherence_max), 0.0, 1.0),
			"poise_ratio": clampf(u.poise / maxf(1.0, u.poise_max), 0.0, 1.0),
			"ai_mode": u.ai_mode,
		})
	return out


func trigger_team_up_arcs(trainer_pos: Vector3, col: Color = Color("#FFD466")) -> void:
	## Fires crisp brief energy link arcs from Trainer to all active deployed squad members on [E] Team Up!
	for u in _get_autonomous_active_units():
		_trigger_unit_deploy_arc(u, trainer_pos, col)


func set_synchro_override_slot(slot_idx: int) -> void:
	_synchro_override_slot = slot_idx if (slot_idx >= 0 and slot_idx < _units.size()) else -1
	for u in _units:
		u.synchro_hidden = (u.slot_idx == _synchro_override_slot)
		if u.root_node != null and is_instance_valid(u.root_node):
			u.root_node.visible = u.deployed and not u.synchro_hidden
	_emit_squad_state()


func get_synchro_override_slot() -> int:
	return _synchro_override_slot


func get_unit_last_reaction_combo(slot_idx: int) -> String:
	if slot_idx >= 0 and slot_idx < _units.size():
		return _units[slot_idx].last_reaction_combo
	return ""


func get_combo_chain_history() -> Array[Dictionary]:
	return _combo_chain_history.duplicate(true)


func register_external_elemental_prime(channel: String, source_species: String = "Player", ttl_s: float = 4.5) -> void:
	## Allow Trainer / World reactions to prime the Squad Combo Board (e.g. Wet -> Electric!).
	var ch := channel.strip_edges().to_lower()
	if ch == "fluid" or ch == "wet":
		_squad_priming_board["wet"] = {"until": _sim_clock_s + ttl_s, "source": source_species, "slot": -1}
	elif ch == "thermal" or ch == "superheated":
		_squad_priming_board["thermal"] = {"until": _sim_clock_s + ttl_s, "source": source_species, "slot": -1}
	elif ch == "electric" or ch == "electrified":
		_squad_priming_board["electric"] = {"until": _sim_clock_s + ttl_s, "source": source_species, "slot": -1}
	elif ch == "acoustic" or ch == "brittle":
		_squad_priming_board["brittle"] = {"until": _sim_clock_s + ttl_s, "source": source_species, "slot": -1}


func hot_swap_species_shells(
	species_id: String,
	torso_spec: String,
	crest_spec: String,
	torso_sha256: String = "",
	crest_sha256: String = ""
) -> int:
	var swapped: int = 0
	for u in _units:
		if u.species_id == species_id and u.rig_driver != null and is_instance_valid(u.rig_driver):
			if Assembler.hot_swap_creature_shells(u.rig_driver, torso_spec, crest_spec, torso_sha256, crest_sha256):
				u.blueprint = u.rig_driver._locked_blueprint.duplicate(true)
				_trigger_unit_aperture_pulse(u, Color("#5CD8FF"))
				swapped += 1
	return swapped


func get_species_world_position(species_id: String) -> Vector3:
	for u in _units:
		if u.species_id == species_id and u.root_node != null and is_instance_valid(u.root_node):
			return u.root_node.global_position
	return Vector3.INF


func get_unit_vfx_recipe(slot_idx: int, ability_name: String) -> Dictionary:
	if slot_idx < 0 or slot_idx >= _units.size():
		return {}
	var abls: Variant = _units[slot_idx].blueprint.get("abilities", [])
	if typeof(abls) == TYPE_ARRAY:
		for ab_v in (abls as Array):
			if typeof(ab_v) == TYPE_DICTIONARY and String((ab_v as Dictionary).get("display_name", "")) == ability_name:
				var rec: Variant = (ab_v as Dictionary).get("vfx_recipe", null)
				if typeof(rec) == TYPE_DICTIONARY:
					return (rec as Dictionary).duplicate(true)
	return {}


func apply_damage_to_slot(slot_idx: int, coh_dmg: float, poise_dmg: float) -> void:
	if slot_idx < 0 or slot_idx >= _units.size():
		return
	var u: SquadUnit = _units[slot_idx]
	u.coherence = maxf(8.0, u.coherence - maxf(0.0, coh_dmg))
	u.poise = maxf(0.0, u.poise - maxf(0.0, poise_dmg))
	if u.rig_driver != null and is_instance_valid(u.rig_driver):
		u.rig_driver.trigger_hit_react(Color(1.0, 0.56, 0.36))
	_emit_squad_state()


func has_raw_primitives() -> bool:
	return TrainerCtrl.subtree_has_raw_primitives(self)


# =============================================================================
# Live Trainer Tactical Orders (`FOCUS`, `BURST`, `RECALL`) & Group Photo Pose
# =============================================================================

func issue_order(order_kind: String, focus_target: Node3D = null) -> int:
	var norm := order_kind.strip_edges().to_lower()
	_photo_mode_active = false
	var active_units: Array[SquadUnit] = _get_autonomous_active_units()
	var active_count: int = active_units.size()

	match norm:
		"focus":
			if focus_target != null and is_instance_valid(focus_target):
				_focus_target = focus_target
			elif not _last_combat_targets.is_empty():
				_focus_target = _pick_nearest_target(_last_trainer_pos, _last_combat_targets)
			for u in active_units:
				u.recall_timer = 0.0
				u.curiosity_timer = 0.0
				u.curious_prop_id = ""
				u.focus_surge_timer = 3.2
				u.ai_mode = "combat"
				var tgt := _resolve_unit_target(u, _last_combat_targets)
				if tgt != null:
					_face_unit_toward(u, _get_node_world_pos(tgt))
				if u.rig_driver != null and is_instance_valid(u.rig_driver):
					u.rig_driver.trigger_squash_impulse(0.80)
					u.rig_driver.trigger_status_glow(Color("#D95232"), 0.72)
				# Immediately fire highest-ready core_1 / core_2 (or fallback basic)
				_try_cast_preferred_focus_slot(u, tgt, _last_world_props)

		"burst":
			if focus_target != null and is_instance_valid(focus_target):
				_focus_target = focus_target
			elif not _last_combat_targets.is_empty():
				_focus_target = _pick_nearest_target(_last_trainer_pos, _last_combat_targets)
			for idx in range(active_units.size()):
				var u: SquadUnit = active_units[idx]
				u.recall_timer = 0.0
				u.curiosity_timer = 0.0
				u.curious_prop_id = ""
				u.ai_mode = "burst"
				u.burst_pending = true
				u.burst_delay = float(idx) * BURST_STAGGER_S
				# Reset busy recovery so coordinated squad burst fires crisply on cinema cadence
				if u.dag_executor.cast_state != "IDLE":
					u.dag_executor.cast_state = "IDLE"
					u.dag_executor.active_slot = ""
					u.dag_executor.phase_ticks_remaining = 0
					u.dag_executor.active_has_fired = false
				if u.rig_driver != null and is_instance_valid(u.rig_driver):
					u.rig_driver.trigger_squash_impulse(0.74)
					u.rig_driver.trigger_status_glow(Color("#F2B138"), 0.88)
				_trigger_unit_deploy_arc(u, _last_trainer_pos, Color("#FFD466"))

		"recall":
			_focus_target = null
			for u in active_units:
				u.burst_pending = false
				u.burst_delay = 0.0
				u.focus_surge_timer = 0.0
				u.curiosity_timer = 0.0
				u.curious_prop_id = ""
				u.recall_timer = RECALL_HOLD_DURATION_S
				u.ai_mode = "recall"
				u.dag_executor.cast_state = "IDLE"
				u.dag_executor.active_slot = ""
				u.dag_executor.phase_ticks_remaining = 0
				u.dag_executor.active_has_fired = false
				if u.rig_driver != null and is_instance_valid(u.rig_driver):
					u.rig_driver.trigger_squash_impulse(1.18)
					u.rig_driver.trigger_status_glow(Color("#32C88E"), 0.65)
				_trigger_unit_aperture_pulse(u, Color("#32C88E"))

		_:
			return 0

	squad_order_issued.emit(norm, active_count)
	_emit_squad_state()
	return active_count


func pose_squad_for_photo(center_pos: Vector3, facing_pos: Vector3) -> void:
	## Places all deployed Scanmon cleanly beside the Trainer striking victory poses for Group Photos!
	_photo_mode_active = true
	var to_cam := Vector3(facing_pos.x - center_pos.x, 0.0, facing_pos.z - center_pos.z)
	var fwd := to_cam.normalized() if to_cam.length_squared() > 0.01 else Vector3.FORWARD
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var face_yaw := atan2(fwd.x, fwd.z)

	var deployed_units: Array[SquadUnit] = []
	for u in _units:
		if u.deployed:
			deployed_units.append(u)

	var n: int = deployed_units.size()
	for i in range(n):
		var u: SquadUnit = deployed_units[i]
		u.ai_mode = "photo"
		u.velocity = Vector3.ZERO
		u.synchro_hidden = false
		if u.root_node != null and is_instance_valid(u.root_node):
			u.root_node.visible = true

		# Fan deployed Scanmon cleanly to the left/right of Trainer in a balanced arc
		var lateral: float = 1.35 if n == 1 else (lerpf(-1.65, 1.65, float(i) / float(maxi(1, n - 1))))
		if absf(lateral) < 0.55:
			lateral = 1.45
		var depth: float = 0.55 + (0.28 if (i % 2 == 1) else 0.0)
		var slot_pos := Vector3(center_pos.x, center_pos.y, center_pos.z) + right * lateral + fwd * depth
		u.world_pos = slot_pos
		u.facing_yaw = face_yaw
		_sync_unit_transform(u)
		if u.rig_driver != null and is_instance_valid(u.rig_driver):
			u.rig_driver.set_locomotion_speed(0.0)
			u.rig_driver.trigger_pet_reaction()
			u.rig_driver.trigger_squash_impulse(1.14)


func exit_photo_pose() -> void:
	_photo_mode_active = false
	for u in _units:
		if u.ai_mode == "photo":
			u.ai_mode = "formation"
		if u.root_node != null and is_instance_valid(u.root_node):
			u.root_node.visible = u.deployed and not u.synchro_hidden


# =============================================================================
# Main Frame Step (`step_squad`)
# =============================================================================

func step_squad(
	delta: float,
	trainer_pos: Vector3,
	trainer_yaw: float,
	combat_targets: Array = [],
	world_props: Array = [],
	obstacle_circles: Array = []
) -> void:
	if delta <= 0.0:
		return
	_sim_clock_s += delta

	_last_trainer_pos = trainer_pos
	_last_trainer_yaw = trainer_yaw
	_last_combat_targets = _filter_valid_targets(combat_targets, trainer_pos)
	_last_world_props = _normalize_world_props(world_props)

	if _focus_target != null and (not is_instance_valid(_focus_target) or not _is_target_alive(_focus_target)):
		_focus_target = null

	var active_units: Array[SquadUnit] = _get_autonomous_active_units()
	var total_visible_deployed: int = active_units.size()
	var has_curious_unit: bool = false
	for u in active_units:
		if u.ai_mode == "curious":
			has_curious_unit = true
			break

	var stats_dirty: bool = false

	for idx in range(active_units.size()):
		var u: SquadUnit = active_units[idx]

		# Update aperture deploy ring & parabolic deploy/team-up arc VFX
		_step_unit_aperture_ring(u, delta)
		_step_unit_deploy_arc(u, delta)

		# Passive recovery (boosted cleanly during RECALL order!)
		var in_recall: bool = u.recall_timer > 0.0
		var poise_regen: float = 18.0 if in_recall else 6.0
		var coh_regen: float = 4.5 if in_recall else 1.4
		if u.poise < u.poise_max:
			u.poise = minf(u.poise_max, u.poise + poise_regen * delta)
			stats_dirty = true
		if u.coherence < u.coherence_max:
			u.coherence = minf(u.coherence_max, u.coherence + coh_regen * delta)
			stats_dirty = true

		# Photo pose lock: keep smiling & posed cleanly
		if _photo_mode_active:
			_step_unit_rig(u, delta, 0.0)
			continue

		if u.dodge_cd > 0.0:
			u.dodge_cd = maxf(0.0, u.dodge_cd - delta)
		if u.focus_surge_timer > 0.0:
			u.focus_surge_timer = maxf(0.0, u.focus_surge_timer - delta)
		if u.attack_think_cd > 0.0:
			u.attack_think_cd = maxf(0.0, u.attack_think_cd - delta)

		# Step Tier A 60 Hz AbilityDAGExecutor deterministically
		_step_unit_dag(u, delta)

		# 1. Coordinated Squad Signature BURST cadence (0.16s staggered)
		if u.burst_pending:
			u.burst_delay -= delta
			var btgt := _resolve_unit_target(u, _last_combat_targets)
			if btgt != null:
				_face_unit_toward(u, _get_node_world_pos(btgt))
			if u.burst_delay <= 0.0:
				u.burst_pending = false
				_execute_burst_signature(u, btgt, _last_world_props)

		# 2. Active Telegraph Dodge Sidestep
		if u.dodge_timer > 0.0:
			u.dodge_timer = maxf(0.0, u.dodge_timer - delta)
			u.ai_mode = "dodge"
			u.velocity = u.dodge_dir * (u.move_speed * 2.35)
			u.world_pos += u.velocity * delta
			u.facing_yaw = lerp_angle(u.facing_yaw, atan2(u.dodge_dir.x, u.dodge_dir.z), clampf(delta * 14.0, 0.0, 1.0))
			_apply_avoidance_and_separation(u, trainer_pos, active_units, obstacle_circles)
			_sync_unit_transform(u)
			_step_unit_rig(u, delta, Vector2(u.velocity.x, u.velocity.z).length())
			continue

		# 3. Active RECALL Order (dash swiftly into protective Trainer formation)
		if u.recall_timer > 0.0:
			u.recall_timer = maxf(0.0, u.recall_timer - delta)
			u.ai_mode = "recall"
			var form_pt := _compute_formation_slot_pos(idx, total_visible_deployed, trainer_pos, trainer_yaw)
			_steer_unit_toward(u, form_pt, u.move_speed * 1.48, delta, trainer_yaw)
			_apply_avoidance_and_separation(u, trainer_pos, active_units, obstacle_circles)
			_sync_unit_transform(u)
			_step_unit_rig(u, delta, Vector2(u.velocity.x, u.velocity.z).length())
			if u.recall_timer <= 0.0:
				u.ai_mode = "formation"
			continue

		# 4. In-Combat Autonomous Tactical AI (Flanking + Reaction Combos + Telegraph Dodging)
		var target_node := _resolve_unit_target(u, _last_combat_targets)
		if target_node != null:
			u.ai_mode = "burst" if u.burst_pending else "combat"
			u.curiosity_timer = 0.0
			u.curious_prop_id = ""
			_step_unit_combat_ai(u, idx, target_node, trainer_pos, _last_world_props, delta)
			_apply_avoidance_and_separation(u, trainer_pos, active_units, obstacle_circles)
			_sync_unit_transform(u)
			_step_unit_rig(u, delta, Vector2(u.velocity.x, u.velocity.z).length())
			continue

		# 5. Out-of-Combat Curious Prop Inspection + V/Triangle Formation Following
		if u.ai_mode == "curious":
			_step_unit_prop_curiosity(u, trainer_pos, delta)
		else:
			u.ai_mode = "formation"
			var form_goal := _compute_formation_slot_pos(idx, total_visible_deployed, trainer_pos, trainer_yaw)
			var dist_form := Vector2(form_goal.x - u.world_pos.x, form_goal.z - u.world_pos.z).length()
			var follow_spd: float = u.move_speed * (1.38 if dist_form > 5.5 else 1.04)
			_steer_unit_toward(u, form_goal, follow_spd, delta, trainer_yaw)

			# Periodically notice nearby interactive props (1 unit at a time for living cadence!)
			if not has_curious_unit and not _last_world_props.is_empty():
				u.curiosity_cooldown -= delta
				if u.curiosity_cooldown <= 0.0:
					var prop_choice := _find_curious_prop(u.world_pos, trainer_pos, _last_world_props)
					if not prop_choice.is_empty():
						u.ai_mode = "curious"
						u.curious_prop_id = String(prop_choice["prop_id"])
						u.curious_prop_pos = prop_choice["position"] as Vector3
						u.curiosity_timer = 2.8
						u.curious_hop_fired = false
						has_curious_unit = true
					else:
						u.curiosity_cooldown = randf_range(4.0, 7.0)

		_apply_avoidance_and_separation(u, trainer_pos, active_units, obstacle_circles)
		_sync_unit_transform(u)
		_step_unit_rig(u, delta, Vector2(u.velocity.x, u.velocity.z).length())

	if stats_dirty:
		_hud_sync_accum += delta
		if _hud_sync_accum >= 0.25:
			_hud_sync_accum = 0.0
			_emit_squad_state()


# =============================================================================
# Combat AI: Flanking, Telegraph Dodging & Reaction Combo Chaining
# =============================================================================

func _step_unit_combat_ai(
	u: SquadUnit,
	active_idx: int,
	target_node: Node3D,
	trainer_pos: Vector3,
	props: Array[Dictionary],
	delta: float
) -> void:
	var tgt_pos := _get_target_focus_pos(target_node)
	var to_tgt := Vector3(tgt_pos.x - u.world_pos.x, 0.0, tgt_pos.z - u.world_pos.z)
	var dist_to_tgt: float = to_tgt.length()

	# A. Autonomous Telegraph Sidestep Dodge!
	if u.dodge_cd <= 0.0 and _is_target_telegraphing(target_node) and dist_to_tgt <= TELEGRAPH_DODGE_RANGE_M:
		var out_dir: Vector3 = (-to_tgt / maxf(dist_to_tgt, 0.01)) if dist_to_tgt > 0.1 else Vector3.BACK
		var side_sign: float = 1.0 if (u.slot_idx % 2 == 0) else -1.0
		var tangent := Vector3(-out_dir.z * side_sign, 0.0, out_dir.x * side_sign)
		u.dodge_dir = (out_dir * 0.72 + tangent * 0.68).normalized()
		u.dodge_timer = TELEGRAPH_DODGE_DURATION_S
		u.dodge_cd = TELEGRAPH_DODGE_COOLDOWN_S
		u.ai_mode = "dodge"
		if u.rig_driver != null and is_instance_valid(u.rig_driver):
			u.rig_driver.trigger_squash_impulse(1.24)
		return

	# B. Angular Sector Flanking (0°, +115°, -115° around enemy/boss so squad NEVER clumps!)
	var base_from_tgt := Vector3(trainer_pos.x - tgt_pos.x, 0.0, trainer_pos.z - tgt_pos.z)
	var base_angle: float = atan2(base_from_tgt.x, base_from_tgt.z) if base_from_tgt.length_squared() > 0.04 else 0.0
	var sector_offset: float = FLANK_ANGLES_RAD[active_idx % FLANK_ANGLES_RAD.size()]
	var flank_angle: float = base_angle + sector_offset

	var is_kaiju: bool = target_node.has_method("get_boss_world_position") or target_node.has_method("get_boss_hud_state")
	var desired_range: float = 5.6 if is_kaiju else (2.7 + float(u.slot_idx) * 0.45)
	var flank_pos := Vector3(
		tgt_pos.x + sin(flank_angle) * desired_range,
		tgt_pos.y,
		tgt_pos.z + cos(flank_angle) * desired_range
	)

	var combat_speed: float = u.move_speed * (1.28 if u.focus_surge_timer > 0.0 else 1.08)
	var aim_yaw: float = atan2(to_tgt.x, to_tgt.z) if dist_to_tgt > 0.05 else u.facing_yaw
	_steer_unit_toward(u, flank_pos, combat_speed, delta, aim_yaw)
	# Keep eyes locked on enemy while flanking
	u.facing_yaw = lerp_angle(u.facing_yaw, aim_yaw, clampf(delta * 12.0, 0.0, 1.0))

	# C. Evaluate Environmental Reaction Opportunities & Cast Optimal Ability DAG Slot!
	if u.dag_executor.cast_state == "IDLE" and u.attack_think_cd <= 0.0:
		var plan := _select_best_combat_cast(u, target_node, tgt_pos, dist_to_tgt, props)
		if not plan.is_empty():
			var slot_name: String = String(plan["slot"])
			var ctx_flags: int = int(plan["context_flags"])
			var combo_tag: String = String(plan.get("reaction_combo", ""))
			var aim_pt: Vector3 = plan.get("aim_pos", tgt_pos) as Vector3
			var use_override: bool = bool(plan.get("use_aim_override", false))
			var start_res: Dictionary = u.dag_executor.start_cast(slot_name, ctx_flags)
			if bool(start_res.get("accepted", false)):
				u.pending_target = target_node
				u.pending_aim_override = aim_pt
				u.has_pending_aim_override = use_override
				u.last_reaction_combo = combo_tag
				u.attack_think_cd = 1.15
				_face_unit_toward(u, aim_pt)
				if u.rig_driver != null and is_instance_valid(u.rig_driver):
					u.rig_driver.trigger_squash_impulse(0.82)


func _select_best_combat_cast(
	u: SquadUnit,
	target_node: Node3D,
	tgt_pos: Vector3,
	dist_to_tgt: float,
	props: Array[Dictionary]
) -> Dictionary:
	var env_info := _analyze_combat_environment(target_node, tgt_pos, props)
	var ctx_flags: int = int(env_info["context_flags"])
	var squad_wet_prime: Dictionary = _squad_priming_board.get("wet", {})
	var squad_thermal_prime: Dictionary = _squad_priming_board.get("thermal", {})
	var has_teammate_wet: bool = (not squad_wet_prime.is_empty() and float(squad_wet_prime.get("until", -1.0)) > _sim_clock_s and int(squad_wet_prime.get("slot", -1)) != u.slot_idx)
	var has_teammate_thermal: bool = (not squad_thermal_prime.is_empty() and float(squad_thermal_prime.get("until", -1.0)) > _sim_clock_s and int(squad_thermal_prime.get("slot", -1)) != u.slot_idx)
	var target_or_surface_wet: bool = bool(env_info["wet_opportunity"]) or has_teammate_wet
	var target_heated: bool = bool(env_info["heated_opportunity"]) or has_teammate_thermal
	if has_teammate_wet:
		ctx_flags |= DAGExecutor.FLAG_TARGET_WET
	if has_teammate_thermal:
		ctx_flags |= DAGExecutor.FLAG_TARGET_HEATED
	var hydrant_pos: Vector3 = env_info["hydrant_pos"] as Vector3
	var has_intact_hydrant: bool = bool(env_info["has_intact_hydrant"])
	var puddle_pos: Vector3 = env_info["puddle_pos"] as Vector3
	var has_puddle: bool = bool(env_info["has_puddle"])

	var best_slot: String = ""
	var best_score: float = -1.0
	var best_combo: String = ""
	var best_aim: Vector3 = tgt_pos
	var best_use_override: bool = false

	for slot_name in DAGExecutor.ABILITY_SLOTS:
		if not u.dag_executor.can_cast(slot_name):
			continue
		var ab: Dictionary = u.dag_executor.get_ability(slot_name)
		if ab.is_empty():
			continue

		var ab_range: float = clampf(float(ab.get("envelope", {}).get("targeting", {}).get("range_mm", 2800)) / 1000.0, 2.2, 12.0)
		var max_engage: float = maxf(ab_range + 1.8, 4.2)
		var channels: Array[String] = _extract_ability_channels(ab)

		var score: float = 10.0
		var combo_label: String = ""
		var aim_pt: Vector3 = tgt_pos
		var use_ov: bool = false

		match slot_name:
			"signature":
				score = 26.0
			"core_1":
				score = 22.0
			"core_2":
				score = 20.0
			"basic":
				score = 14.0

		# Intentional Reaction Combo 1: Electric Arc across Wet Puddle or Teammate Wet Prime!
		if channels.has("Electric") and target_or_surface_wet:
			score += 72.0 if has_teammate_wet else 62.0
			combo_label = "SQUAD_WET_TO_ELECTRIC_CHAIN" if has_teammate_wet else "ELECTRIC_WET_ARC"
			if has_puddle and u.world_pos.distance_to(puddle_pos) <= max_engage + 2.0:
				aim_pt = tgt_pos.lerp(puddle_pos, 0.35)
				use_ov = true

		# Intentional Reaction Combo 2: Thermal Steam Quench on Wet Target / Teammate Wet Prime!
		elif channels.has("Thermal") and target_or_surface_wet:
			score += 64.0 if has_teammate_wet else 56.0
			combo_label = "SQUAD_WET_TO_STEAM_CHAIN" if has_teammate_wet else "THERMAL_STEAM_QUENCH"

		# Intentional Reaction Combo 2B: Fluid Quench on Teammate Thermal Prime!
		elif channels.has("Fluid") and target_heated:
			score += 68.0 if has_teammate_thermal else 44.0
			combo_label = "SQUAD_THERMAL_TO_STEAM_CHAIN" if has_teammate_thermal else "STEAM_QUENCH_FLUID"

		# Intentional Reaction Combo 3: Rupture intact Pressurized Hydrant with Kinetic/Thermal!
		elif has_intact_hydrant and (channels.has("Kinetic") or channels.has("Thermal")):
			var d_hyd: float = Vector2(hydrant_pos.x - u.world_pos.x, hydrant_pos.z - u.world_pos.z).length()
			if d_hyd <= max_engage + 2.4:
				score += 48.0
				combo_label = "HYDRANT_RUPTURE_SETUP"
				aim_pt = hydrant_pos
				use_ov = true

		# Intentional Reaction Combo 4: Fluid Soak to prime Electric/Thermal teammates!
		elif channels.has("Fluid") and not target_or_surface_wet:
			score += 28.0
			combo_label = "FLUID_WET_PRIME"

		# Intentional Reaction Combo 5: Acoustic / Optical resonance on metallic/brittle targets!
		elif (channels.has("Acoustic") or channels.has("Optical")) and ((ctx_flags & (DAGExecutor.FLAG_TARGET_BRITTLE | DAGExecutor.FLAG_SURFACE_METALLIC)) != 0):
			score += 34.0
			combo_label = "RESONANCE_SHATTER"

		# Range check (against either target or chosen hydrant setup prop)
		var eff_dist: float = Vector2(aim_pt.x - u.world_pos.x, aim_pt.z - u.world_pos.z).length()
		if eff_dist > max_engage:
			continue

		if score > best_score:
			best_score = score
			best_slot = slot_name
			best_combo = combo_label
			best_aim = aim_pt
			best_use_override = use_ov

	if best_slot.is_empty():
		return {}

	return {
		"slot": best_slot,
		"context_flags": ctx_flags,
		"reaction_combo": best_combo,
		"aim_pos": best_aim,
		"use_aim_override": best_use_override,
	}


func _try_cast_preferred_focus_slot(u: SquadUnit, target_node: Node3D, props: Array[Dictionary]) -> void:
	if u.dag_executor.cast_state != "IDLE":
		return
	var tgt_pos: Vector3 = _get_target_focus_pos(target_node) if target_node != null else (u.world_pos + Vector3(sin(u.facing_yaw), 0.0, cos(u.facing_yaw)) * 3.0)
	var env_info := _analyze_combat_environment(target_node, tgt_pos, props)
	var ctx_flags: int = int(env_info["context_flags"])

	for candidate in ["core_1", "core_2", "basic", "signature"]:
		if u.dag_executor.can_cast(candidate):
			var res := u.dag_executor.start_cast(candidate, ctx_flags)
			if bool(res.get("accepted", false)):
				u.pending_target = target_node
				u.has_pending_aim_override = false
				return


func _execute_burst_signature(u: SquadUnit, target_node: Node3D, props: Array[Dictionary]) -> void:
	var tgt_pos: Vector3 = _get_target_focus_pos(target_node) if target_node != null else (u.world_pos + Vector3(sin(u.facing_yaw), 0.0, cos(u.facing_yaw)) * 3.5)
	_face_unit_toward(u, tgt_pos)
	var env_info := _analyze_combat_environment(target_node, tgt_pos, props)
	var ctx_flags: int = int(env_info["context_flags"])

	# Coordinated Squad Signature Burst: ensure signature fires crisply!
	var slot_to_use: String = "signature" if u.dag_executor.equipped_abilities.has("signature") else "core_1"
	if not u.dag_executor.equipped_abilities.has(slot_to_use):
		slot_to_use = "basic"
	u.dag_executor.cooldown_remaining_ticks[slot_to_use] = 0
	u.dag_executor.cast_state = "IDLE"
	u.dag_executor.active_slot = ""
	u.dag_executor.phase_ticks_remaining = 0
	u.dag_executor.active_has_fired = false

	var res := u.dag_executor.start_cast(slot_to_use, ctx_flags)
	if bool(res.get("accepted", false)):
		u.pending_target = target_node
		u.has_pending_aim_override = false
		if u.rig_driver != null and is_instance_valid(u.rig_driver):
			u.rig_driver.trigger_squash_impulse(0.68)
			u.rig_driver.trigger_attack_pose(0.55)
			u.rig_driver.trigger_status_glow(u.accent_color.lightened(0.25), 0.96)
		_trigger_unit_aperture_pulse(u, Color("#F2B138"))


func _step_unit_dag(u: SquadUnit, delta: float) -> void:
	u.tick_accum += delta * 60.0
	var ticks: int = int(floorf(u.tick_accum))
	if ticks <= 0:
		return
	u.tick_accum -= float(ticks)
	var fired := u.dag_executor.step_ticks(ticks)
	for exec_res in fired:
		_dispatch_unit_ability(u, exec_res)


func _dispatch_unit_ability(u: SquadUnit, exec_res: DAGExecutor.AbilityExecutionResult) -> void:
	var target_node: Node3D = u.pending_target if (u.pending_target != null and is_instance_valid(u.pending_target)) else null
	var aim_pos: Vector3
	if u.has_pending_aim_override:
		aim_pos = u.pending_aim_override
	elif target_node != null:
		aim_pos = _get_target_focus_pos(target_node)
	else:
		aim_pos = u.world_pos + Vector3(sin(u.facing_yaw), 0.0, cos(u.facing_yaw)) * 3.0

	var to_aim := Vector3(aim_pos.x - u.world_pos.x, 0.0, aim_pos.z - u.world_pos.z)
	var fwd: Vector3 = to_aim.normalized() if to_aim.length_squared() > 0.001 else Vector3(sin(u.facing_yaw), 0.0, cos(u.facing_yaw)).normalized()
	u.facing_yaw = atan2(fwd.x, fwd.z)

	var range_m: float = clampf(float(exec_res.range_mm) / 1000.0, 2.0, 12.0)
	var radius_m: float = clampf(float(exec_res.radius_mm) / 1000.0, 1.0, 6.0)
	var origin: Vector3 = u.world_pos + fwd * minf(range_m * 0.48, 3.2)
	if u.has_pending_aim_override:
		origin = u.pending_aim_override
	elif target_node != null and to_aim.length() <= range_m + 1.5:
		origin = aim_pos

	if u.rig_driver != null and is_instance_valid(u.rig_driver):
		u.rig_driver.trigger_attack_pose(0.42)
		u.rig_driver.trigger_status_glow(UIKit.get_channel_color(exec_res.primary_channel), 0.85)

	u.has_pending_aim_override = false

	# Update shared Squad Priming Board & detect coordinated elemental chains!
	var ch_out: String = exec_res.primary_channel
	var wet_p: Dictionary = _squad_priming_board.get("wet", {})
	var thm_p: Dictionary = _squad_priming_board.get("thermal", {})
	if ch_out == "Electric" and not wet_p.is_empty() and float(wet_p.get("until", -1.0)) > _sim_clock_s and int(wet_p.get("slot", -1)) != u.slot_idx:
		var primer_sp := String(wet_p.get("source", "Squadmate"))
		_squad_priming_board.erase("wet")
		u.last_reaction_combo = "SQUAD_WET_TO_ELECTRIC_CHAIN"
		_combo_chain_history.append({"chain": "WET_TO_ELECTRIC", "primer": primer_sp, "detonator": u.display_name, "time_s": _sim_clock_s})
		squad_combo_chain_triggered.emit("WET_TO_ELECTRIC", primer_sp, u.display_name, origin)
	elif ch_out == "Thermal" and not wet_p.is_empty() and float(wet_p.get("until", -1.0)) > _sim_clock_s and int(wet_p.get("slot", -1)) != u.slot_idx:
		var primer_sp2 := String(wet_p.get("source", "Squadmate"))
		_squad_priming_board.erase("wet")
		u.last_reaction_combo = "SQUAD_WET_TO_STEAM_CHAIN"
		_combo_chain_history.append({"chain": "WET_TO_STEAM", "primer": primer_sp2, "detonator": u.display_name, "time_s": _sim_clock_s})
		squad_combo_chain_triggered.emit("WET_TO_STEAM", primer_sp2, u.display_name, origin)
	elif ch_out == "Fluid" and not thm_p.is_empty() and float(thm_p.get("until", -1.0)) > _sim_clock_s and int(thm_p.get("slot", -1)) != u.slot_idx:
		var primer_sp3 := String(thm_p.get("source", "Squadmate"))
		_squad_priming_board.erase("thermal")
		u.last_reaction_combo = "SQUAD_THERMAL_TO_STEAM_CHAIN"
		_combo_chain_history.append({"chain": "THERMAL_TO_STEAM", "primer": primer_sp3, "detonator": u.display_name, "time_s": _sim_clock_s})
		squad_combo_chain_triggered.emit("THERMAL_TO_STEAM", primer_sp3, u.display_name, origin)

	if ch_out == "Fluid" or exec_res.applied_surface_tags.has("Wet"):
		_squad_priming_board["wet"] = {"until": _sim_clock_s + 4.8, "source": u.display_name, "slot": u.slot_idx}
	elif ch_out == "Thermal" or exec_res.applied_surface_tags.has("Superheated"):
		_squad_priming_board["thermal"] = {"until": _sim_clock_s + 4.8, "source": u.display_name, "slot": u.slot_idx}

	squad_ability_fired.emit(
		u.slot_idx,
		u.display_name,
		origin,
		fwd,
		exec_res.primary_channel,
		exec_res.coherence_damage_milli,
		exec_res.poise_damage_milli,
		range_m,
		radius_m,
		exec_res.display_name,
		target_node
	)


# =============================================================================
# Out-of-Combat Curious Prop Inspection & Steering Helpers
# =============================================================================

func _step_unit_prop_curiosity(u: SquadUnit, trainer_pos: Vector3, delta: float) -> void:
	# Abort curiosity smoothly if Trainer walks far away
	if Vector2(u.world_pos.x - trainer_pos.x, u.world_pos.z - trainer_pos.z).length() > 11.5:
		u.ai_mode = "formation"
		u.curious_prop_id = ""
		u.curiosity_cooldown = randf_range(4.5, 8.0)
		return

	var to_prop := Vector3(u.curious_prop_pos.x - u.world_pos.x, 0.0, u.curious_prop_pos.z - u.world_pos.z)
	var dist_p: float = to_prop.length()
	var prop_yaw: float = atan2(to_prop.x, to_prop.z) if dist_p > 0.05 else u.facing_yaw

	if dist_p > PROP_CURIOSITY_STOP_M + 0.22:
		var approach_pt: Vector3 = u.curious_prop_pos - (to_prop / maxf(dist_p, 0.01)) * maxf(0.85, PROP_CURIOSITY_STOP_M - 0.18)
		_steer_unit_toward(u, approach_pt, u.move_speed * 0.86, delta, prop_yaw)
	else:
		u.velocity = u.velocity.lerp(Vector3.ZERO, clampf(delta * 10.0, 0.0, 1.0))
		u.facing_yaw = lerp_angle(u.facing_yaw, prop_yaw, clampf(delta * 10.0, 0.0, 1.0))
		if not u.curious_hop_fired:
			u.curious_hop_fired = true
			if u.rig_driver != null and is_instance_valid(u.rig_driver):
				u.rig_driver.trigger_pet_reaction()
				u.rig_driver.trigger_squash_impulse(1.14)
			squad_prop_curiosity.emit(u.display_name, u.curious_prop_id)
		u.curiosity_timer -= delta
		if u.curiosity_timer <= 0.0:
			u.ai_mode = "formation"
			u.curious_prop_id = ""
			u.curious_hop_fired = false
			u.curiosity_cooldown = randf_range(4.5, 8.0)


func _find_curious_prop(unit_pos: Vector3, trainer_pos: Vector3, props: Array[Dictionary]) -> Dictionary:
	var best: Dictionary = {}
	var best_d_sq: float = PROP_CURIOSITY_SEARCH_M * PROP_CURIOSITY_SEARCH_M
	for p in props:
		var pkind: String = String(p.get("prop_kind", "")).to_lower()
		var pid: String = String(p.get("prop_id", ""))
		if pid.is_empty() or pkind == "conductive_puddle" or pkind == "arch_landmark":
			continue
		var ppos: Vector3 = p.get("position", Vector3.ZERO) as Vector3
		var d_trainer_sq: float = Vector2(ppos.x - trainer_pos.x, ppos.z - trainer_pos.z).length_squared()
		if d_trainer_sq > PROP_CURIOSITY_SEARCH_M * PROP_CURIOSITY_SEARCH_M:
			continue
		var d_unit_sq: float = Vector2(ppos.x - unit_pos.x, ppos.z - unit_pos.z).length_squared()
		if d_unit_sq < best_d_sq:
			best_d_sq = d_unit_sq
			best = p
	return best


func _compute_formation_slot_pos(
	active_idx: int,
	total_active: int,
	trainer_pos: Vector3,
	trainer_yaw: float
) -> Vector3:
	var fwd := Vector3(sin(trainer_yaw), 0.0, cos(trainer_yaw))
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var local_off: Vector3
	if total_active <= 1:
		local_off = Vector3(1.55, 0.0, 1.45)
	elif total_active == 2:
		local_off = Vector3(-1.75, 0.0, 1.45) if active_idx == 0 else Vector3(1.75, 0.0, 1.45)
	else:
		match active_idx % 3:
			0:
				local_off = Vector3(1.65, 0.0, 1.65)
			1:
				local_off = Vector3(-1.95, 0.0, 1.15)
			_:
				local_off = Vector3(2.45, 0.0, -1.15)
	return Vector3(trainer_pos.x, trainer_pos.y, trainer_pos.z) + right * local_off.x + fwd * local_off.z


func _steer_unit_toward(
	u: SquadUnit,
	goal_pos: Vector3,
	max_speed: float,
	delta: float,
	idle_yaw: float
) -> void:
	var to_goal := Vector3(goal_pos.x - u.world_pos.x, 0.0, goal_pos.z - u.world_pos.z)
	var dist: float = to_goal.length()
	if dist > 0.24:
		var arrive_factor: float = clampf(dist / 1.1, 0.25, 1.0)
		var desired_vel: Vector3 = (to_goal / dist) * (max_speed * arrive_factor)
		u.velocity = u.velocity.lerp(desired_vel, clampf(delta * 9.5, 0.0, 1.0))
		u.world_pos += u.velocity * delta
		var move_yaw: float = atan2(to_goal.x, to_goal.z)
		u.facing_yaw = lerp_angle(u.facing_yaw, move_yaw, clampf(delta * 11.0, 0.0, 1.0))
	else:
		u.velocity = u.velocity.lerp(Vector3.ZERO, clampf(delta * 11.0, 0.0, 1.0))
		u.facing_yaw = lerp_angle(u.facing_yaw, idle_yaw, clampf(delta * 6.5, 0.0, 1.0))


func _apply_avoidance_and_separation(
	u: SquadUnit,
	trainer_pos: Vector3,
	peers: Array[SquadUnit],
	obstacle_circles: Array
) -> void:
	# 1. Gentle personal-space buffer around Human Trainer
	var dt := Vector2(u.world_pos.x - trainer_pos.x, u.world_pos.z - trainer_pos.z)
	var dt_len: float = dt.length()
	if dt_len < TRAINER_MIN_SEP_M:
		var push_t: Vector2 = (dt / dt_len) if dt_len > 0.01 else Vector2(cos(float(u.slot_idx) * 2.1), sin(float(u.slot_idx) * 2.1))
		var corr_t: Vector2 = push_t * (TRAINER_MIN_SEP_M - dt_len)
		u.world_pos.x += corr_t.x
		u.world_pos.z += corr_t.y

	# 2. Gentle inter-squad separation so creatures NEVER stack or clip!
	for other in peers:
		if other == u:
			continue
		var diff := Vector2(u.world_pos.x - other.world_pos.x, u.world_pos.z - other.world_pos.z)
		var d: float = diff.length()
		if d < INTER_SQUAD_MIN_SEP_M:
			var push_dir: Vector2 = (diff / d) if d > 0.01 else Vector2(cos(float(u.slot_idx) * 1.9 + 0.5), sin(float(u.slot_idx) * 1.9 + 0.5))
			var shift: float = (INTER_SQUAD_MIN_SEP_M - d) * 0.52
			u.world_pos.x += push_dir.x * shift
			u.world_pos.z += push_dir.y * shift

	# 3. Obstacle circle avoidance
	for obs in obstacle_circles:
		var oc_xz := Vector2.ZERO
		var oc_r: float = 0.0
		if obs is Vector3:
			var v3 := obs as Vector3
			oc_xz = Vector2(v3.x, v3.y)
			oc_r = v3.z
		elif typeof(obs) == TYPE_DICTIONARY:
			var od := obs as Dictionary
			var c_val: Variant = od.get("center", Vector2.ZERO)
			if c_val is Vector2:
				oc_xz = c_val as Vector2
			elif c_val is Vector3:
				var cv3 := c_val as Vector3
				oc_xz = Vector2(cv3.x, cv3.z)
			elif od.has("x") and od.has("z"):
				oc_xz = Vector2(float(od["x"]), float(od["z"]))
			oc_r = float(od.get("radius", od.get("radius_m", 0.0)))
		if oc_r <= 0.01:
			continue
		var min_d: float = oc_r + 0.62
		var diff_o := Vector2(u.world_pos.x - oc_xz.x, u.world_pos.z - oc_xz.y)
		var do_len: float = diff_o.length()
		if do_len < min_d:
			var push_o: Vector2 = (diff_o / do_len) if do_len > 0.01 else Vector2(1.0, 0.0)
			u.world_pos.x = oc_xz.x + push_o.x * min_d
			u.world_pos.z = oc_xz.y + push_o.y * min_d


# =============================================================================
# Internal Unit Lifecycle, Environment Sensing & Visual Sync
# =============================================================================

func _create_unit(slot_idx: int, roster_idx: int, bp: Dictionary) -> SquadUnit:
	var assembled: RigDriver = Assembler.assemble_creature(bp, theme_rim_tint)
	if assembled == null:
		return null

	var u := SquadUnit.new()
	u.slot_idx = slot_idx
	u.roster_idx = roster_idx
	u.blueprint = bp
	u.species_id = String(bp.get("species_id", "species_kilnmug"))
	u.display_name = String(bp.get("display_name", "Scanmon"))
	u.dominant_material = String(bp.get("taxonomy", {}).get("dominant_material", "ceramic_mineral"))
	var pal := UIKit.get_material_palette(u.dominant_material)
	u.accent_color = pal.get("field", Color("#D95232"))

	var stats: Dictionary = bp.get("combat_budget", {}).get("stats", {})
	u.coherence_max = maxf(60.0, float(stats.get("coherence_max", 75.0)))
	u.poise_max = maxf(55.0, float(stats.get("poise_max", 74.0)))
	u.coherence = u.coherence_max
	u.poise = u.poise_max
	var speed_rating: float = float(stats.get("speed_rating", 65.0))
	u.move_speed = 5.2 + (speed_rating - 50.0) * 0.042
	u.curiosity_cooldown = 4.2 + float(slot_idx) * 2.1

	u.dag_executor = DAGExecutor.new()
	u.dag_executor.load_from_blueprint(bp)

	var unit_root := Node3D.new()
	unit_root.name = "SquadUnit_%d_%s" % [slot_idx, u.display_name.replace(" ", "_")]
	add_child(unit_root)
	u.root_node = unit_root

	u.rig_driver = assembled
	unit_root.add_child(assembled)

	# Grounded ArrayMesh contact shadow (0 raw primitives!)
	var shadow := MeshInstance3D.new()
	shadow.name = "SquadContactShadow"
	shadow.mesh = TrainerCtrl.build_contact_shadow_mesh(0.46, 0.42, 22)
	shadow.material_override = TrainerCtrl.build_contact_shadow_material()
	shadow.position = Vector3(0.0, 0.014, 0.0)
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	unit_root.add_child(shadow)
	u.contact_shadow = shadow

	# Persistent Ally Identification Ground Ring (subtle Jade breathing annulus, pure ArrayMesh!)
	var ally_ring := MeshInstance3D.new()
	ally_ring.name = "AllyGroundRing"
	ally_ring.mesh = _build_ally_ground_ring_mesh(0.45, 0.525, 36)
	ally_ring.material_override = _build_ally_ring_shader_material(UIKit.V5_ALLY_JADE, float(slot_idx) * 1.15)
	ally_ring.position = Vector3(0.0, 0.042, 0.0)
	ally_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ally_ring.visibility_range_end = 54.0
	ally_ring.visibility_range_end_margin = 6.0
	unit_root.add_child(ally_ring)
	u.ally_ring = ally_ring

	# Crisp Ivory/Jade Slot Pips (1, 2, or 3 luminous diamond markers along ring rim, pure ArrayMesh!)
	var ally_pips := MeshInstance3D.new()
	ally_pips.name = "AllySlotPips_%d" % (slot_idx + 1)
	ally_pips.mesh = _build_slot_pips_mesh(slot_idx + 1, 0.585, 0.058)
	var pip_mat := StandardMaterial3D.new()
	pip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pip_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	pip_mat.albedo_color = Color(UIKit.V5_ALLY_IVORY.r, UIKit.V5_ALLY_IVORY.g, UIKit.V5_ALLY_IVORY.b, 0.96)
	pip_mat.emission_enabled = true
	pip_mat.emission = UIKit.V5_ALLY_JADE.lerp(UIKit.V5_ALLY_IVORY, 0.62)
	pip_mat.emission_energy_multiplier = 1.65
	ally_pips.material_override = pip_mat
	ally_pips.position = Vector3(0.0, 0.052, 0.0)
	ally_pips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ally_pips.visibility_range_end = 54.0
	unit_root.add_child(ally_pips)
	u.ally_pips_mesh = ally_pips

	# Pre-allocated Parabolic Deploy / Team-Up Arc Ribbon (world space under SquadAIController, 0 raw primitives!)
	var d_arc := MeshInstance3D.new()
	d_arc.name = "DeployArcRibbon_%d" % slot_idx
	var d_mat := StandardMaterial3D.new()
	d_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	d_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	d_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	d_mat.albedo_color = Color(UIKit.V5_ALLY_JADE.r, UIKit.V5_ALLY_JADE.g, UIKit.V5_ALLY_JADE.b, 0.0)
	d_mat.emission_enabled = true
	d_mat.emission = UIKit.V5_ALLY_JADE
	d_mat.emission_energy_multiplier = 2.6
	d_arc.material_override = d_mat
	d_arc.visible = false
	d_arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(d_arc)
	u.deploy_arc = d_arc
	u.deploy_arc_mat = d_mat

	# Optical deploy/recall aperture ring (0 raw primitives!)
	var ring := MeshInstance3D.new()
	ring.name = "SquadApertureRing"
	ring.mesh = TrainerCtrl.build_aperture_ring_mesh(0.42, 0.50, 32, 0.015)
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	rmat.albedo_color = Color(u.accent_color.r, u.accent_color.g, u.accent_color.b, 0.0)
	rmat.emission_enabled = true
	rmat.emission = u.accent_color
	rmat.emission_energy_multiplier = 2.4
	ring.material_override = rmat
	ring.visible = false
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	unit_root.add_child(ring)
	u.aperture_ring = ring
	u.aperture_mat = rmat

	return u


func _clear_all_units() -> void:
	for u in _units:
		if u.deploy_arc != null and is_instance_valid(u.deploy_arc):
			if u.deploy_arc.get_parent() != null:
				u.deploy_arc.get_parent().remove_child(u.deploy_arc)
			u.deploy_arc.free()
		u.deploy_arc = null
		if u.root_node != null and is_instance_valid(u.root_node):
			if u.root_node.get_parent() != null:
				u.root_node.get_parent().remove_child(u.root_node)
			u.root_node.free()
		u.root_node = null
	_units.clear()


func _deploy_unit_internal(
	u: SquadUnit,
	trainer_pos: Vector3,
	trainer_yaw: float,
	total_count: int,
	emit_signal_flag: bool
) -> void:
	u.deployed = true
	u.ai_mode = "formation"
	u.recall_timer = 0.0
	u.burst_pending = false
	u.world_pos = _compute_formation_slot_pos(u.slot_idx, maxi(1, total_count), trainer_pos, trainer_yaw)
	u.facing_yaw = trainer_yaw
	u.velocity = Vector3.ZERO
	if u.root_node != null and is_instance_valid(u.root_node):
		u.root_node.visible = not u.synchro_hidden
	_sync_unit_transform(u)
	if u.rig_driver != null and is_instance_valid(u.rig_driver):
		u.height_m = measure_body_height_m(u.rig_driver)
		u.rig_driver.trigger_squash_impulse(0.76)
		u.rig_driver.trigger_status_glow(u.accent_color.lightened(0.22), 0.78)
	_trigger_unit_aperture_pulse(u, UIKit.V5_ALLY_JADE)
	_trigger_unit_deploy_arc(u, trainer_pos, UIKit.V5_ALLY_JADE)
	if emit_signal_flag:
		squad_unit_deployed.emit(u.slot_idx, u.species_id, u.world_pos)


func _recall_unit_internal(u: SquadUnit, emit_signal_flag: bool) -> void:
	u.deployed = false
	u.ai_mode = "standby"
	u.burst_pending = false
	u.recall_timer = 0.0
	u.curiosity_timer = 0.0
	u.curious_prop_id = ""
	u.velocity = Vector3.ZERO
	if u.dag_executor != null:
		u.dag_executor.reset_state()
	if u.root_node != null and is_instance_valid(u.root_node):
		u.root_node.visible = false
	if u.deploy_arc != null and is_instance_valid(u.deploy_arc):
		u.deploy_arc.visible = false
	u.deploy_arc_timer = 0.0
	if emit_signal_flag:
		squad_unit_recalled.emit(u.slot_idx, u.species_id)


func _trigger_unit_aperture_pulse(u: SquadUnit, col: Color) -> void:
	if u.aperture_ring == null or u.aperture_mat == null:
		return
	u.aperture_timer = u.aperture_duration
	u.aperture_ring.visible = true
	u.aperture_ring.position = Vector3(0.0, 0.06, 0.0)
	u.aperture_ring.scale = Vector3(0.45, 1.0, 0.45)
	u.aperture_mat.emission = col
	u.aperture_mat.albedo_color = Color(col.r, col.g, col.b, 0.85)


func _step_unit_aperture_ring(u: SquadUnit, delta: float) -> void:
	if u.aperture_timer <= 0.0 or u.aperture_ring == null or u.aperture_mat == null:
		return
	u.aperture_timer = maxf(0.0, u.aperture_timer - delta)
	var t: float = 1.0 - (u.aperture_timer / maxf(u.aperture_duration, 0.05))
	var sc: float = lerpf(0.45, 2.25, 1.0 - pow(1.0 - t, 2.0))
	u.aperture_ring.scale = Vector3(sc, 1.0, sc)
	u.aperture_ring.position.y = lerpf(0.05, 0.55, t)
	var col := u.aperture_mat.emission
	u.aperture_mat.albedo_color = Color(col.r, col.g, col.b, (1.0 - t) * 0.85)
	if u.aperture_timer <= 0.0:
		u.aperture_ring.visible = false


func _trigger_unit_deploy_arc(u: SquadUnit, trainer_pos: Vector3, col: Color) -> void:
	if u.deploy_arc == null or not is_instance_valid(u.deploy_arc) or u.deploy_arc_mat == null:
		return
	var p0: Vector3 = trainer_pos + Vector3(0.0, 1.05, 0.0)
	var p2: Vector3 = u.world_pos + Vector3(0.0, 0.52, 0.0)
	if p0.distance_squared_to(p2) < 0.04:
		return
	u.deploy_arc_origin = p0
	u.deploy_arc_color = col
	u.deploy_arc_timer = u.deploy_arc_duration
	u.deploy_arc.mesh = _build_parabolic_arc_ribbon_mesh(p0, p2, 1.0, 0.065, 16)
	u.deploy_arc.visible = not u.synchro_hidden
	u.deploy_arc_mat.emission = col
	u.deploy_arc_mat.albedo_color = Color(col.r, col.g, col.b, 0.88)


func _step_unit_deploy_arc(u: SquadUnit, delta: float) -> void:
	if u.deploy_arc_timer <= 0.0 or u.deploy_arc == null or not is_instance_valid(u.deploy_arc) or u.deploy_arc_mat == null:
		return
	u.deploy_arc_timer = maxf(0.0, u.deploy_arc_timer - delta)
	var t: float = 1.0 - (u.deploy_arc_timer / maxf(0.05, u.deploy_arc_duration))
	var fade: float = sin(clampf(t, 0.0, 1.0) * PI)
	var col: Color = u.deploy_arc_color
	u.deploy_arc_mat.albedo_color = Color(col.r, col.g, col.b, clampf(fade * 0.90, 0.0, 0.90))
	# Refresh endpoints softly while unit moves so arc stays locked to Scanmon
	var p2: Vector3 = u.world_pos + Vector3(0.0, 0.52, 0.0)
	u.deploy_arc.mesh = _build_parabolic_arc_ribbon_mesh(u.deploy_arc_origin, p2, 1.0, lerpf(0.075, 0.025, t), 14)
	if u.deploy_arc_timer <= 0.0:
		u.deploy_arc.visible = false


static var _ally_ring_shader_cache: Shader = null


static func _build_ally_ring_shader_material(ring_col: Color, phase_offset: float) -> ShaderMaterial:
	if _ally_ring_shader_cache == null:
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform vec4 ring_color : source_color = vec4(0.224, 0.851, 0.608, 0.56);
uniform float phase_offset = 0.0;
void fragment() {
	float radial = abs(UV.y - 0.5) * 2.0;
	float edge = smoothstep(1.0, 0.35, radial);
	float breathe = 0.80 + 0.20 * sin(TIME * 2.6 + phase_offset);
	float sweep = 0.82 + 0.18 * sin(UV.x * 12.56637 - TIME * 2.2 + phase_offset);
	ALBEDO = ring_color.rgb * (1.28 * sweep);
	ALPHA = ring_color.a * edge * breathe;
}
"""
		_ally_ring_shader_cache = sh
	var sm := ShaderMaterial.new()
	sm.shader = _ally_ring_shader_cache
	sm.set_shader_parameter("ring_color", Color(ring_col.r, ring_col.g, ring_col.b, 0.62))
	sm.set_shader_parameter("phase_offset", phase_offset)
	return sm


static func _build_ally_ground_ring_mesh(r_in: float, r_out: float, segments: int = 36) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segments):
		var u0: float = float(i) / float(segments)
		var u1: float = float(i + 1) / float(segments)
		var a0: float = u0 * TAU
		var a1: float = u1 * TAU
		var p_in0 := Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
		var p_out0 := Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
		var p_in1 := Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
		var p_out1 := Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(p_in0)
		st.set_uv(Vector2(u0, 1.0)); st.add_vertex(p_out0)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(p_out1)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(p_in0)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(p_out1)
		st.set_uv(Vector2(u1, 0.0)); st.add_vertex(p_in1)
	return st.commit()


static func _build_slot_pips_mesh(pip_count: int, orbit_r: float, pip_r: float) -> ArrayMesh:
	## Pure ArrayMesh diamond slot pips (1, 2, or 3 crisp luminous pips along the ground ring!).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count: int = clampi(pip_count, 1, 3)
	var spacing_rad: float = 0.24
	for i in range(count):
		var offset_rad: float = (float(i) - float(count - 1) * 0.5) * spacing_rad
		var angle: float = PI * 0.5 + offset_rad
		var c := Vector3(cos(angle) * orbit_r, 0.0, sin(angle) * orbit_r)
		var rad_dir := Vector3(cos(angle), 0.0, sin(angle))
		var tan_dir := Vector3(-sin(angle), 0.0, cos(angle))
		var v_f := c + rad_dir * (pip_r * 1.35)
		var v_b := c - rad_dir * (pip_r * 0.95)
		var v_l := c - tan_dir * (pip_r * 0.78)
		var v_r := c + tan_dir * (pip_r * 0.78)
		st.set_normal(Vector3.UP)
		st.add_vertex(v_f); st.add_vertex(v_r); st.add_vertex(v_b)
		st.add_vertex(v_f); st.add_vertex(v_b); st.add_vertex(v_l)
	return st.commit()


static func _build_parabolic_arc_ribbon_mesh(p0: Vector3, p2: Vector3, lift_h: float, half_w: float, segs: int = 16) -> ArrayMesh:
	## Pure ArrayMesh vertical+horizontal crossed parabolic energy ribbon between Trainer & Scanmon.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid := (p0 + p2) * 0.5 + Vector3(0.0, maxf(0.55, p0.distance_to(p2) * 0.28 * lift_h), 0.0)
	var horiz := Vector3(p2.x - p0.x, 0.0, p2.z - p0.z)
	var side := Vector3(-horiz.z, 0.0, horiz.x).normalized() if horiz.length_squared() > 0.001 else Vector3.RIGHT
	for i in range(segs):
		var t0: float = float(i) / float(segs)
		var t1: float = float(i + 1) / float(segs)
		var q0: Vector3 = p0.lerp(mid, t0).lerp(mid.lerp(p2, t0), t0)
		var q1: Vector3 = p0.lerp(mid, t1).lerp(mid.lerp(p2, t1), t1)
		var w0: float = half_w * (0.35 + 0.65 * sin(t0 * PI))
		var w1: float = half_w * (0.35 + 0.65 * sin(t1 * PI))
		# Horizontal ribbon
		st.set_normal(Vector3.UP)
		st.add_vertex(q0 - side * w0); st.add_vertex(q0 + side * w0); st.add_vertex(q1 + side * w1)
		st.add_vertex(q0 - side * w0); st.add_vertex(q1 + side * w1); st.add_vertex(q1 - side * w1)
		# Vertical crossed ribbon so arc reads crisply from every camera angle!
		var up_v := Vector3(0.0, 1.0, 0.0)
		st.set_normal(side)
		st.add_vertex(q0 - up_v * w0); st.add_vertex(q0 + up_v * w0); st.add_vertex(q1 + up_v * w1)
		st.add_vertex(q0 - up_v * w0); st.add_vertex(q1 + up_v * w1); st.add_vertex(q1 - up_v * w1)
	return st.commit()


func _sync_unit_transform(u: SquadUnit) -> void:
	if u.root_node == null or not is_instance_valid(u.root_node):
		return
	if u.root_node.is_inside_tree():
		u.root_node.global_position = u.world_pos
	else:
		u.root_node.position = u.world_pos
	if u.rig_driver != null and is_instance_valid(u.rig_driver):
		u.rig_driver.rotation.y = u.facing_yaw


func _step_unit_rig(u: SquadUnit, delta: float, speed_mps: float) -> void:
	if u.rig_driver == null or not is_instance_valid(u.rig_driver):
		return
	u.rig_driver.set_locomotion_speed(speed_mps)
	if u.rig_driver.has_method("set_motion_wind_vector"):
		u.rig_driver.set_motion_wind_vector(Vector3(sin(u.facing_yaw), 0.0, cos(u.facing_yaw)) * speed_mps, 0.0, 0.0)
	if not u.rig_driver.is_inside_tree():
		u.rig_driver.step_procedural(delta)


func _face_unit_toward(u: SquadUnit, target_pos: Vector3) -> void:
	var dx := target_pos.x - u.world_pos.x
	var dz := target_pos.z - u.world_pos.z
	if dx * dx + dz * dz > 0.002:
		u.facing_yaw = atan2(dx, dz)


func _get_autonomous_active_units() -> Array[SquadUnit]:
	var out: Array[SquadUnit] = []
	for u in _units:
		if u.deployed and not u.synchro_hidden:
			out.append(u)
	return out


func _resolve_lead_slot_index() -> int:
	if _synchro_override_slot >= 0 and _synchro_override_slot < _units.size():
		return _synchro_override_slot
	for u in _units:
		if u.deployed:
			return u.slot_idx
	return 0


func _emit_squad_state() -> void:
	squad_state_changed.emit(get_active_squad_entries())


func _filter_valid_targets(raw_targets: Array, trainer_pos: Vector3) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for item in raw_targets:
		if item == null or not (item is Node3D) or not is_instance_valid(item):
			continue
		var n := item as Node3D
		if not _is_target_alive(n):
			continue
		# Peaceful city exploration: NEVER auto-attack a non-hostile wild habitat creature unless player explicitly focuses it!
		if n != _focus_target and n.has_method("is_actively_hostile") and not bool(n.call("is_actively_hostile")):
			continue
		var tpos := _get_target_focus_pos(n)
		var d: float = Vector2(tpos.x - trainer_pos.x, tpos.z - trainer_pos.z).length()
		if d <= COMBAT_ENGAGE_RANGE_M or n == _focus_target:
			out.append(n)
	return out


func _is_target_alive(n: Node3D) -> bool:
	if n.has_method("is_boss_active"):
		return bool(n.call("is_boss_active"))
	var coh_v: Variant = n.get("coherence")
	if typeof(coh_v) == TYPE_FLOAT or typeof(coh_v) == TYPE_INT:
		if float(coh_v) <= 0.0:
			return false
	return n.visible


func _is_target_telegraphing(n: Node3D) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	if n.has_method("is_telegraphing_attack"):
		return bool(n.call("is_telegraphing_attack"))
	var t1: Variant = n.get("telegraphing")
	if typeof(t1) == TYPE_BOOL and bool(t1):
		return true
	var t2: Variant = n.get("is_telegraphing")
	if typeof(t2) == TYPE_BOOL and bool(t2):
		return true
	return false


func _get_node_world_pos(n: Node3D) -> Vector3:
	if n == null or not is_instance_valid(n):
		return Vector3.ZERO
	if n.has_method("get_boss_world_position"):
		return n.call("get_boss_world_position") as Vector3
	return n.global_position if n.is_inside_tree() else n.position


func _get_target_focus_pos(n: Node3D) -> Vector3:
	if n == null or not is_instance_valid(n):
		return Vector3.ZERO
	if n.has_method("get_active_weakpoint_world_pos"):
		var wp_pos: Variant = n.call("get_active_weakpoint_world_pos")
		if wp_pos is Vector3 and (wp_pos as Vector3) != Vector3.ZERO:
			return wp_pos as Vector3
	return _get_node_world_pos(n)


func _resolve_unit_target(u: SquadUnit, targets: Array[Node3D]) -> Node3D:
	if _focus_target != null and is_instance_valid(_focus_target) and _is_target_alive(_focus_target):
		return _focus_target
	return _pick_nearest_target(u.world_pos, targets)


func _pick_nearest_target(ref_pos: Vector3, targets: Array[Node3D]) -> Node3D:
	var best: Node3D = null
	var best_d_sq: float = INF
	for t in targets:
		var tp := _get_target_focus_pos(t)
		var d_sq: float = Vector2(tp.x - ref_pos.x, tp.z - ref_pos.z).length_squared()
		if d_sq < best_d_sq:
			best_d_sq = d_sq
			best = t
	return best


func _normalize_world_props(raw_props: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in raw_props:
		if item == null:
			continue
		if typeof(item) == TYPE_DICTIONARY:
			var d := item as Dictionary
			var pid: String = String(d.get("prop_id", d.get("id", "")))
			if pid.is_empty():
				continue
			var pos_v: Variant = d.get("position", d.get("pos", Vector3.ZERO))
			var pos := pos_v as Vector3 if pos_v is Vector3 else Vector3.ZERO
			out.append({
				"prop_id": pid,
				"prop_kind": String(d.get("prop_kind", d.get("kind", "prop"))).to_lower(),
				"position": pos,
				"state": String(d.get("state", "NORMAL")).to_upper(),
				"is_wet": bool(d.get("is_wet", false)),
				"is_metallic": bool(d.get("is_metallic", false)),
			})
		elif item is Node3D and is_instance_valid(item):
			var n := item as Node3D
			if not n.visible:
				continue
			var pid: String = String(n.get("prop_id")) if n.get("prop_id") != null else String(n.name)
			var pkind: String = String(n.get("prop_kind")).to_lower() if n.get("prop_kind") != null else "prop"
			var state_s: String = "NORMAL"
			var is_wet: bool = (pkind == "conductive_puddle")
			var is_metal: bool = (pkind in ["cast_iron_lamp", "bronze_bell_pylon", "dep_hydrant", "vending_machine"])
			var sim: Variant = n.get("sim_node")
			if sim != null:
				state_s = String(sim.state).to_upper()
				if (int(sim.material_mask) & RG.MAT_CONDUCTIVE_WET) != 0:
					is_wet = true
				if (int(sim.material_mask) & RG.MAT_FERROUS) != 0:
					is_metal = true
				if (int(sim.material_mask) & RG.MAT_PRESSURIZED_WATER) != 0 and pkind.is_empty():
					pkind = "dep_hydrant"
			out.append({
				"prop_id": pid,
				"prop_kind": pkind,
				"position": n.global_position if n.is_inside_tree() else n.position,
				"state": state_s,
				"is_wet": is_wet,
				"is_metallic": is_metal,
			})
	return out


func _analyze_combat_environment(
	target_node: Node3D,
	tgt_pos: Vector3,
	props: Array[Dictionary]
) -> Dictionary:
	var flags: int = 0
	var wet_opp: bool = false
	var heated_opp: bool = false
	var has_hydrant: bool = false
	var hydrant_pos: Vector3 = Vector3.ZERO
	var best_hyd_d: float = 7.8
	var has_puddle: bool = false
	var puddle_pos: Vector3 = Vector3.ZERO
	var best_pud_d: float = 6.8

	# Inspect combat target live status tags (Object.get() returns null if property absent!)
	if target_node != null and is_instance_valid(target_node):
		var v_wet: Variant = target_node.get("is_wet")
		if typeof(v_wet) == TYPE_BOOL and v_wet:
			flags |= DAGExecutor.FLAG_TARGET_WET
			wet_opp = true
		var v_heat: Variant = target_node.get("is_heated")
		if typeof(v_heat) == TYPE_BOOL and v_heat:
			flags |= DAGExecutor.FLAG_TARGET_HEATED
			heated_opp = true
		var v_cond: Variant = target_node.get("is_conductive")
		if typeof(v_cond) == TYPE_BOOL and v_cond:
			flags |= DAGExecutor.FLAG_TARGET_CONDUCTIVE
		var v_brit: Variant = target_node.get("is_brittle")
		if typeof(v_brit) == TYPE_BOOL and v_brit:
			flags |= DAGExecutor.FLAG_TARGET_BRITTLE
		var v_prim: Variant = target_node.get("is_primed")
		if typeof(v_prim) == TYPE_BOOL and v_prim:
			flags |= DAGExecutor.FLAG_TARGET_PRIMED
		if target_node.has_method("get_ability_context_flags"):
			flags |= int(target_node.call("get_ability_context_flags", flags))

	# Inspect nearby interactive environmental props
	for p in props:
		var pkind: String = String(p.get("prop_kind", ""))
		var pstate: String = String(p.get("state", "NORMAL"))
		var ppos: Vector3 = p.get("position", Vector3.ZERO) as Vector3
		var d: float = Vector2(ppos.x - tgt_pos.x, ppos.z - tgt_pos.z).length()
		if d > 8.5:
			continue
		if pkind == "conductive_puddle" or bool(p.get("is_wet", false)):
			if d <= best_pud_d:
				best_pud_d = d
				puddle_pos = ppos
				has_puddle = true
				wet_opp = true
				flags |= DAGExecutor.FLAG_SURFACE_WET
		if pkind == "dep_hydrant" and pstate == "NORMAL":
			if d <= best_hyd_d:
				best_hyd_d = d
				hydrant_pos = ppos
				has_hydrant = true
		if bool(p.get("is_metallic", false)) and d <= 6.5:
			flags |= DAGExecutor.FLAG_SURFACE_METALLIC

	if ((flags & (DAGExecutor.FLAG_TARGET_WET | DAGExecutor.FLAG_SURFACE_WET)) != 0) and ((flags & DAGExecutor.FLAG_TARGET_HEATED) != 0):
		flags |= DAGExecutor.FLAG_THERMAL_SHOCK_DELTA

	return {
		"context_flags": flags,
		"wet_opportunity": wet_opp,
		"heated_opportunity": heated_opp,
		"has_intact_hydrant": has_hydrant,
		"hydrant_pos": hydrant_pos,
		"has_puddle": has_puddle,
		"puddle_pos": puddle_pos,
	}


static func _extract_ability_channels(ab: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var tags: Variant = ab.get("channel_tags", [])
	if typeof(tags) == TYPE_ARRAY:
		for t in (tags as Array):
			var ts := String(t)
			if not out.has(ts):
				out.append(ts)
	var nodes: Variant = ab.get("dag", {}).get("nodes", [])
	if typeof(nodes) == TYPE_ARRAY:
		for nd in (nodes as Array):
			if typeof(nd) == TYPE_DICTIONARY:
				var ch := String((nd as Dictionary).get("channel", ""))
				if not ch.is_empty() and not out.has(ch):
					out.append(ch)
	return out
