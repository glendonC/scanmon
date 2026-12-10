class_name AbilityDAGExecutor
extends RefCounted
## Tier A Integer-Deterministic Ability DAG Executor (scanmon.ability.v1).
##
## Zero SceneTree dependency. Pure integer 60 Hz tick state machine & milli-unit
## DAG evaluator with zero float combat math.
## Bit-for-bit parity with `services/scanmon-gateway/src/scanmon_gateway/domain/ability_executor.py`.

const ABILITY_SLOTS: Array[String] = ["basic", "core_1", "core_2", "signature"]

# Closed typed-enum trigger_condition context bitmask flags (zero string DSL)
const FLAG_TARGET_BRITTLE: int = 1          # 1 << 0
const FLAG_TARGET_CONDUCTIVE: int = 2       # 1 << 1
const FLAG_TARGET_WET: int = 4              # 1 << 2
const FLAG_TARGET_HEATED: int = 8           # 1 << 3
const FLAG_TARGET_PRIMED: int = 16          # 1 << 4
const FLAG_SURFACE_WET: int = 32            # 1 << 5
const FLAG_SURFACE_METALLIC: int = 64       # 1 << 6
const FLAG_THERMAL_SHOCK_DELTA: int = 128   # 1 << 7

const CONTEXT_FLAG_BITS: Dictionary = {
	"TARGET_BRITTLE": FLAG_TARGET_BRITTLE,
	"TARGET_CONDUCTIVE": FLAG_TARGET_CONDUCTIVE,
	"TARGET_WET": FLAG_TARGET_WET,
	"TARGET_HEATED": FLAG_TARGET_HEATED,
	"TARGET_PRIMED": FLAG_TARGET_PRIMED,
	"SURFACE_WET": FLAG_SURFACE_WET,
	"SURFACE_METALLIC": FLAG_SURFACE_METALLIC,
	"THERMAL_SHOCK_DELTA": FLAG_THERMAL_SHOCK_DELTA,
}

# Pure integer per-mille weights by AbilityPrimitive (zero channel bias => exact sidegrade parity)
const PRIMITIVE_COHERENCE_WEIGHT: Dictionary = {
	"Impulse": 3500,
	"Projectile": 3400,
	"FieldZone": 3200,
	"SurfaceAlter": 1800,
	"DashMod": 1200,
	"Redirect": 2400,
	"Absorb": 1000,
	"Transfer": 2200,
	"ObjectManipulate": 2600,
	"StateShift": 1500,
	"Barrier": 800,
	"TriggerReaction": 2800,
}

const PRIMITIVE_POISE_WEIGHT: Dictionary = {
	"Impulse": 5000,
	"Projectile": 4200,
	"FieldZone": 4500,
	"SurfaceAlter": 2400,
	"DashMod": 2000,
	"Redirect": 4000,
	"Absorb": 1500,
	"Transfer": 3000,
	"ObjectManipulate": 4400,
	"StateShift": 2000,
	"Barrier": 1800,
	"TriggerReaction": 4800,
}

const HARD_CC_POISE_BONUS_MILLI: int = 8000


class EmittedStimulus extends RefCounted:
	var node_id: String
	var primitive: String
	var channel: String
	var magnitude_milli: int
	var surface_tag: Variant  # String or null

	func _init(
		p_node_id: String = "",
		p_primitive: String = "Impulse",
		p_channel: String = "Kinetic",
		p_magnitude_milli: int = 0,
		p_surface_tag: Variant = null
	) -> void:
		node_id = p_node_id
		primitive = p_primitive
		channel = p_channel
		magnitude_milli = p_magnitude_milli
		surface_tag = p_surface_tag

	func to_dict() -> Dictionary:
		return {
			"channel": channel,
			"magnitude_milli": magnitude_milli,
			"surface_tag": surface_tag,
			"primitive": primitive,
			"node_id": node_id,
		}


class AbilityExecutionResult extends RefCounted:
	var ability_id: String = ""
	var slot: String = "basic"
	var display_name: String = "Ability"
	var targeting_mode: String = "melee_arc"
	var range_mm: int = 2500
	var radius_mm: int = 1200
	var arc_deg: int = 120
	var stamina_cost: int = 0
	var bypass_channels: Array[String] = []
	var context_flags: int = 0
	var coherence_damage_milli: int = 0
	var poise_damage_milli: int = 0
	var knockback_mm: int = 0
	var dash_displacement_mm: int = 0
	var emitted_stimuli: Array[EmittedStimulus] = []
	var applied_surface_tags: Array[String] = []
	var fired_node_ids: Array[String] = []
	var total_windup_ticks: int = 10
	var total_active_ticks: int = 6
	var total_recovery_ticks: int = 12
	var cooldown_ticks: int = 45
	var applies_hard_cc: bool = false
	var hard_cc_duration_ticks: int = 0
	var primary_channel: String = "Kinetic"
	var max_magnitude_milli: int = 0

	func to_dict() -> Dictionary:
		var stims_arr: Array = []
		for s in emitted_stimuli:
			stims_arr.append(s.to_dict())
		var bypass_arr: Array = []
		for b in bypass_channels:
			bypass_arr.append(b)
		var tags_arr: Array = []
		for t in applied_surface_tags:
			tags_arr.append(t)
		var fired_arr: Array = []
		for f in fired_node_ids:
			fired_arr.append(f)
		return {
			"ability_id": ability_id,
			"slot": slot,
			"display_name": display_name,
			"targeting_mode": targeting_mode,
			"range_mm": range_mm,
			"radius_mm": radius_mm,
			"arc_deg": arc_deg,
			"stamina_cost": stamina_cost,
			"bypass_channels": bypass_arr,
			"context_flags": context_flags,
			"coherence_damage_milli": coherence_damage_milli,
			"poise_damage_milli": poise_damage_milli,
			"knockback_mm": knockback_mm,
			"dash_displacement_mm": dash_displacement_mm,
			"emitted_stimuli": stims_arr,
			"applied_surface_tags": tags_arr,
			"fired_node_ids": fired_arr,
			"total_windup_ticks": total_windup_ticks,
			"total_active_ticks": total_active_ticks,
			"total_recovery_ticks": total_recovery_ticks,
			"cooldown_ticks": cooldown_ticks,
			"applies_hard_cc": applies_hard_cc,
			"hard_cc_duration_ticks": hard_cc_duration_ticks,
			"primary_channel": primary_channel,
			"max_magnitude_milli": max_magnitude_milli,
		}


# Stateful Cast State Machine & Cooldown Tracker fields
var equipped_abilities: Dictionary = {}
var cooldown_remaining_ticks: Dictionary = {
	"basic": 0,
	"core_1": 0,
	"core_2": 0,
	"signature": 0,
}
var cooldown_max_ticks: Dictionary = {
	"basic": 45,
	"core_1": 150,
	"core_2": 150,
	"signature": 270,
}
var cast_state: String = "IDLE"  # IDLE -> WINDUP -> ACTIVE -> RECOVERY -> IDLE
var active_slot: String = ""
var active_ability_id: String = ""
var phase_ticks_remaining: int = 0
var pending_windup_ticks: int = 0
var pending_active_ticks: int = 0
var pending_recovery_ticks: int = 0
var pending_context_flags: int = 0
var active_has_fired: bool = false
var current_tick: int = 0
var last_execution: AbilityExecutionResult = null

# Vision-Driven Rarity Tier, Passive Trait & 3-Stage Evolution Modifiers (Pure Integer Per-Mille!)
var loaded_rarity_tier: String = "common"
var loaded_rarity_passive_id: String = ""
var loaded_evolution_stage: int = 1

const EVOLUTION_STAGE_PERMILLE: Dictionary = {
	1: 1000,
	2: 1120,
	3: 1240,
}

const RARITY_POWER_PERMILLE: Dictionary = {
	"common": 1000,
	"uncommon": 1030,
	"rare": 1080,
	"epic": 1140,
	"mythic": 1220,
}


@warning_ignore("integer_division")
static func _floor_div(a: int, b: int) -> int:
	var q: int = a / b
	var r: int = a % b
	if r != 0 and ((a < 0) != (b < 0)):
		q -= 1
	return q


static func _to_int(v: Variant, default_val: int = 0) -> int:
	if v == null:
		return default_val
	return int(v)


static func make_context_flags(
	target_brittle: bool = false,
	target_conductive: bool = false,
	target_wet: bool = false,
	target_heated: bool = false,
	target_primed: bool = false,
	surface_wet: bool = false,
	surface_metallic: bool = false,
	thermal_shock_delta: bool = false
) -> int:
	var mask: int = 0
	if target_brittle:
		mask |= FLAG_TARGET_BRITTLE
	if target_conductive:
		mask |= FLAG_TARGET_CONDUCTIVE
	if target_wet:
		mask |= FLAG_TARGET_WET
	if target_heated:
		mask |= FLAG_TARGET_HEATED
	if target_primed:
		mask |= FLAG_TARGET_PRIMED
	if surface_wet:
		mask |= FLAG_SURFACE_WET
	if surface_metallic:
		mask |= FLAG_SURFACE_METALLIC
	if thermal_shock_delta:
		mask |= FLAG_THERMAL_SHOCK_DELTA
	return mask


static func evaluate_trigger_condition(trigger_condition: Variant, context_flags: int) -> bool:
	if trigger_condition == null:
		return true
	var cond: String = String(trigger_condition)
	if cond.is_empty() or cond == "ALWAYS":
		return true
	match cond:
		"TARGET_BRITTLE":
			return (context_flags & FLAG_TARGET_BRITTLE) != 0
		"TARGET_CONDUCTIVE":
			return (context_flags & FLAG_TARGET_CONDUCTIVE) != 0
		"TARGET_WET":
			return (context_flags & FLAG_TARGET_WET) != 0
		"TARGET_HEATED":
			return (context_flags & FLAG_TARGET_HEATED) != 0
		"TARGET_PRIMED":
			return (context_flags & FLAG_TARGET_PRIMED) != 0
		"SURFACE_WET":
			return (context_flags & FLAG_SURFACE_WET) != 0
		"SURFACE_METALLIC":
			return (context_flags & FLAG_SURFACE_METALLIC) != 0
		"THERMAL_SHOCK_DELTA":
			if (context_flags & FLAG_THERMAL_SHOCK_DELTA) != 0:
				return true
			return (
				(context_flags & FLAG_TARGET_HEATED) != 0
				and (context_flags & (FLAG_TARGET_WET | FLAG_SURFACE_WET)) != 0
			)
		_:
			return false


static func evaluate_ability_dag(ability: Dictionary, context_flags: int = 0) -> AbilityExecutionResult:
	var envelope: Dictionary = ability.get("envelope", {}) if typeof(ability.get("envelope", null)) == TYPE_DICTIONARY else {}
	var targeting: Dictionary = envelope.get("targeting", {}) if typeof(envelope.get("targeting", null)) == TYPE_DICTIONARY else {}
	var timing: Dictionary = envelope.get("timing_ticks", {}) if typeof(envelope.get("timing_ticks", null)) == TYPE_DICTIONARY else {}
	var dag: Dictionary = ability.get("dag", {}) if typeof(ability.get("dag", null)) == TYPE_DICTIONARY else {}

	var res := AbilityExecutionResult.new()
	res.ability_id = String(ability.get("ability_id", ""))
	res.slot = String(ability.get("slot", "basic"))
	res.display_name = String(ability.get("display_name", "Ability"))
	res.targeting_mode = String(targeting.get("mode", "melee_arc"))
	res.range_mm = _to_int(targeting.get("range_mm", 2500), 2500)
	res.radius_mm = _to_int(targeting.get("radius_mm", 1200), 1200)
	res.arc_deg = _to_int(targeting.get("arc_deg", 120), 120)
	res.stamina_cost = _to_int(envelope.get("stamina_cost", 0), 0)
	res.context_flags = context_flags

	var raw_bypass: Variant = envelope.get("bypass_channels", [])
	if typeof(raw_bypass) == TYPE_ARRAY:
		for b in raw_bypass:
			res.bypass_channels.append(String(b))

	var channel_tags: Array[String] = []
	var raw_tags: Variant = ability.get("channel_tags", ["Kinetic"])
	if typeof(raw_tags) == TYPE_ARRAY:
		for ct in raw_tags:
			channel_tags.append(String(ct))

	res.total_windup_ticks = _to_int(timing.get("windup", 10), 10)
	res.total_active_ticks = _to_int(timing.get("active", 6), 6)
	res.total_recovery_ticks = _to_int(timing.get("recovery", 12), 12)
	res.cooldown_ticks = _to_int(timing.get("cooldown", 45), 45)

	var raw_nodes: Array = dag.get("nodes", []) if typeof(dag.get("nodes", null)) == TYPE_ARRAY else []
	var node_by_id: Dictionary = {}
	var children_by_parent: Dictionary = {}

	for node_v in raw_nodes:
		if typeof(node_v) != TYPE_DICTIONARY:
			continue
		var node: Dictionary = node_v
		var nid: String = String(node.get("id", ""))
		if nid.is_empty():
			continue
		node_by_id[nid] = node
		if not children_by_parent.has(nid):
			children_by_parent[nid] = []

	for node_v in raw_nodes:
		if typeof(node_v) != TYPE_DICTIONARY:
			continue
		var node: Dictionary = node_v
		var nid: String = String(node.get("id", ""))
		var parent_raw: Variant = node.get("parent_id", null)
		if parent_raw != null:
			var pid: String = String(parent_raw)
			if not pid.is_empty() and children_by_parent.has(pid):
				var ch_list: Array = children_by_parent[pid]
				if not ch_list.has(nid):
					ch_list.append(nid)

	for pid in children_by_parent.keys():
		var ch_list: Array = children_by_parent[pid]
		ch_list.sort()

	var queue: Array[String] = []
	var queued_roots: Dictionary = {}
	var raw_roots: Array = dag.get("root_nodes", []) if typeof(dag.get("root_nodes", null)) == TYPE_ARRAY else []
	for rid_raw in raw_roots:
		var rid: String = String(rid_raw)
		if node_by_id.has(rid) and not queued_roots.has(rid):
			queue.append(rid)
			queued_roots[rid] = true

	var q_head: int = 0
	var visited: Dictionary = {}
	var fired_set: Dictionary = {}

	while q_head < queue.size():
		var nid: String = queue[q_head]
		q_head += 1
		if visited.has(nid):
			continue
		visited[nid] = true

		var node: Dictionary = node_by_id[nid]
		var parent_raw: Variant = node.get("parent_id", null)
		if parent_raw != null:
			var pid: String = String(parent_raw)
			if not pid.is_empty() and not fired_set.has(pid):
				continue

		var trig: Variant = node.get("trigger_condition", null)
		if not evaluate_trigger_condition(trig, context_flags):
			continue

		fired_set[nid] = true
		res.fired_node_ids.append(nid)

		var primitive: String = String(node.get("primitive", "Impulse"))
		var channel: String = String(node.get("channel", "Kinetic"))
		var mag: int = maxi(0, _to_int(node.get("magnitude_milli", 0), 0))
		var disp: int = maxi(0, _to_int(node.get("displacement_mm", 0), 0))
		var dur: int = maxi(0, _to_int(node.get("duration_ticks", 0), 0))
		var node_hard_cc: bool = bool(node.get("applies_hard_cc", false))
		var raw_stag: Variant = node.get("surface_tag", null)
		var surface_tag: Variant = null
		if raw_stag != null and not String(raw_stag).is_empty():
			surface_tag = String(raw_stag)

		var coh_w: int = int(PRIMITIVE_COHERENCE_WEIGHT.get(primitive, 2000))
		var poise_w: int = int(PRIMITIVE_POISE_WEIGHT.get(primitive, 3000))

		res.coherence_damage_milli += _floor_div(mag * coh_w, 1000)
		res.poise_damage_milli += _floor_div(mag * poise_w, 1000)

		if node_hard_cc:
			res.applies_hard_cc = true
			res.poise_damage_milli += HARD_CC_POISE_BONUS_MILLI
			if dur > res.hard_cc_duration_ticks:
				res.hard_cc_duration_ticks = dur

		if primitive == "DashMod":
			res.dash_displacement_mm += disp
		else:
			res.knockback_mm += disp

		if mag > res.max_magnitude_milli:
			res.max_magnitude_milli = mag

		if surface_tag != null:
			var stag_str: String = String(surface_tag)
			if not res.applied_surface_tags.has(stag_str):
				res.applied_surface_tags.append(stag_str)

		res.emitted_stimuli.append(
			EmittedStimulus.new(nid, primitive, channel, mag, surface_tag)
		)

		var ch_arr: Array = children_by_parent.get(nid, [])
		for cid_v in ch_arr:
			var cid: String = String(cid_v)
			if not visited.has(cid):
				queue.append(cid)

	if not res.emitted_stimuli.is_empty():
		res.primary_channel = res.emitted_stimuli[0].channel
	elif not channel_tags.is_empty():
		res.primary_channel = channel_tags[0]
	else:
		res.primary_channel = "Kinetic"

	return res


func load_from_blueprint(blueprint: Dictionary) -> int:
	equipped_abilities.clear()
	reset_state()
	var tax: Dictionary = blueprint.get("taxonomy", {}) as Dictionary
	var cb: Dictionary = blueprint.get("combat_budget", {}) as Dictionary
	loaded_rarity_tier = String(tax.get("rarity_tier", cb.get("rarity_tier", "common"))).strip_edges().to_lower()
	if not RARITY_POWER_PERMILLE.has(loaded_rarity_tier):
		loaded_rarity_tier = "common"
	loaded_rarity_passive_id = String(cb.get("rarity_passive_id", "") if cb.get("rarity_passive_id", null) != null else "").strip_edges().to_lower()
	loaded_evolution_stage = clampi(int(tax.get("evolution_stage", cb.get("evolution_stage", 1))), 1, 3)

	var loaded: int = 0
	var abilities: Variant = blueprint.get("abilities", [])
	if typeof(abilities) == TYPE_ARRAY:
		for ab_v in abilities:
			if typeof(ab_v) != TYPE_DICTIONARY:
				continue
			var ab: Dictionary = ab_v
			var slot: String = String(ab.get("slot", ""))
			if ABILITY_SLOTS.has(slot):
				equipped_abilities[slot] = ab.duplicate(true)
				var timing: Dictionary = ab.get("envelope", {}).get("timing_ticks", {})
				cooldown_max_ticks[slot] = _effective_cooldown_ticks(_to_int(timing.get("cooldown", 45), 45))
				loaded += 1
	return loaded


static func apply_rarity_and_evolution_modifiers(
	res: AbilityExecutionResult,
	rarity_tier: String,
	rarity_passive_id: String,
	evolution_stage: int
) -> void:
	## Pure integer per-mille scaling for Rarity Tiers, Rarity Passives & 3-Stage Evolution.
	if res == null:
		return
	var stage_pm: int = int(EVOLUTION_STAGE_PERMILLE.get(clampi(evolution_stage, 1, 3), 1000))
	var tier_pm: int = int(RARITY_POWER_PERMILLE.get(rarity_tier.to_lower(), 1000))
	var coh_pm: int = _floor_div(stage_pm * tier_pm, 1000)
	var poi_pm: int = coh_pm
	var ch_lo: String = res.primary_channel.to_lower()

	var pkey: String = _canonical_passive_key(rarity_passive_id)
	match pkey:
		"shutter_focus":
			if ch_lo == "optical" or ch_lo == "kinetic":
				poi_pm += 120
		"harmonic_resonance":
			if ch_lo == "acoustic":
				coh_pm += 100
				poi_pm += 120
		"rooted_sap":
			if ch_lo == "fluid" or ch_lo == "thermal":
				coh_pm += 100
		"chrono_escapement":
			poi_pm += 100
		"prismatic_synergy":
			if ch_lo == "optical" or ch_lo == "acoustic":
				coh_pm += 140
		"carriage_cascade":
			if ch_lo == "kinetic" or ch_lo == "acoustic":
				poi_pm += 140
		"heirloom_sovereignty", "mythic_radiance":
			coh_pm += 150
			poi_pm += 150

	if coh_pm != 1000:
		res.coherence_damage_milli = _floor_div(res.coherence_damage_milli * coh_pm, 1000)
	if poi_pm != 1000:
		res.poise_damage_milli = _floor_div(res.poise_damage_milli * poi_pm, 1000)


static func _canonical_passive_key(raw_id: String) -> String:
	var k := raw_id.strip_edges().to_lower()
	if k.begins_with("trait_"):
		return k.substr(6)
	if k.begins_with("rarity_"):
		return k.substr(7)
	return k


func _effective_cooldown_ticks(raw_cd: int) -> int:
	var cd: int = maxi(1, raw_cd)
	if _canonical_passive_key(loaded_rarity_passive_id) == "chrono_escapement":
		cd = maxi(15, _floor_div(cd * 900, 1000))
	return cd


func _load_ability_slot_cd(timing: Dictionary) -> int:
	return _effective_cooldown_ticks(_to_int(timing.get("cooldown", 45), 45))


func reset_state() -> void:
	for s in ABILITY_SLOTS:
		cooldown_remaining_ticks[s] = 0
	cast_state = "IDLE"
	active_slot = ""
	active_ability_id = ""
	phase_ticks_remaining = 0
	pending_windup_ticks = 0
	pending_active_ticks = 0
	pending_recovery_ticks = 0
	pending_context_flags = 0
	active_has_fired = false
	last_execution = null


func equip_ability(slot: String, ability: Dictionary) -> bool:
	if not ABILITY_SLOTS.has(slot):
		return false
	var ab_slot: String = String(ability.get("slot", slot))
	if ab_slot != slot:
		return false
	var audit: Variant = ability.get("budget_audit", {})
	if typeof(audit) == TYPE_DICTIONARY and String((audit as Dictionary).get("status", "APPROVED")) == "REJECTED":
		return false
	var timing: Dictionary = ability.get("envelope", {}).get("timing_ticks", {})
	var new_cd: int = maxi(1, _to_int(timing.get("cooldown", 45), 45))
	equipped_abilities[slot] = ability.duplicate(true)
	cooldown_max_ticks[slot] = new_cd
	cooldown_remaining_ticks[slot] = mini(int(cooldown_remaining_ticks.get(slot, 0)), new_cd)
	return true


func swap_core_2_ability(new_ability_dict: Dictionary) -> bool:
	return equip_ability("core_2", new_ability_dict)


func get_ability(slot: String) -> Dictionary:
	return equipped_abilities.get(slot, {})


func get_cooldown_remaining_ticks(slot: String) -> int:
	return int(cooldown_remaining_ticks.get(slot, 0))


func get_cooldown_max_ticks(slot: String) -> int:
	return int(cooldown_max_ticks.get(slot, 45))


func get_cooldown_ratio(slot: String) -> float:
	var rem: int = get_cooldown_remaining_ticks(slot)
	var mx: int = maxi(1, get_cooldown_max_ticks(slot))
	return clampf(float(rem) / float(mx), 0.0, 1.0)


func is_slot_ready(slot: String) -> bool:
	return equipped_abilities.has(slot) and int(cooldown_remaining_ticks.get(slot, 0)) == 0


func can_cast(slot: String) -> bool:
	return cast_state == "IDLE" and is_slot_ready(slot)


func start_cast(slot: String, context_flags: int = 0) -> Dictionary:
	if not equipped_abilities.has(slot):
		return {"accepted": false, "reason": "MISSING_SLOT", "slot": slot}
	if cast_state != "IDLE":
		return {
			"accepted": false,
			"reason": "BUSY",
			"slot": slot,
			"cast_state": cast_state,
			"active_slot": active_slot,
		}
	if int(cooldown_remaining_ticks.get(slot, 0)) > 0:
		return {
			"accepted": false,
			"reason": "COOLDOWN",
			"slot": slot,
			"cooldown_remaining_ticks": int(cooldown_remaining_ticks[slot]),
		}

	var ab: Dictionary = equipped_abilities[slot]
	var timing: Dictionary = ab.get("envelope", {}).get("timing_ticks", {})
	var windup: int = maxi(1, _to_int(timing.get("windup", 10), 10))
	var active: int = maxi(1, _to_int(timing.get("active", 6), 6))
	var recovery: int = maxi(1, _to_int(timing.get("recovery", 12), 12))
	var cooldown: int = _effective_cooldown_ticks(_to_int(timing.get("cooldown", 45), 45))

	cooldown_remaining_ticks[slot] = cooldown
	cooldown_max_ticks[slot] = cooldown
	cast_state = "WINDUP"
	active_slot = slot
	active_ability_id = String(ab.get("ability_id", ""))
	phase_ticks_remaining = windup
	pending_windup_ticks = windup
	pending_active_ticks = active
	pending_recovery_ticks = recovery
	pending_context_flags = context_flags
	active_has_fired = false

	return {
		"accepted": true,
		"reason": "OK",
		"slot": slot,
		"ability_id": active_ability_id,
		"display_name": String(ab.get("display_name", "Ability")),
		"cast_state": cast_state,
		"windup_ticks": windup,
		"active_ticks": active,
		"recovery_ticks": recovery,
		"cooldown_ticks": cooldown,
	}


func step_ticks(delta_ticks: int = 1, live_context_flags: int = -1) -> Array[AbilityExecutionResult]:
	var executions: Array[AbilityExecutionResult] = []
	var steps: int = maxi(0, delta_ticks)
	for _i in range(steps):
		current_tick += 1
		for s in ABILITY_SLOTS:
			var rem: int = int(cooldown_remaining_ticks.get(s, 0))
			if rem > 0:
				cooldown_remaining_ticks[s] = rem - 1

		if cast_state == "IDLE":
			continue

		if phase_ticks_remaining > 0:
			phase_ticks_remaining -= 1

		if phase_ticks_remaining == 0:
			if cast_state == "WINDUP":
				cast_state = "ACTIVE"
				phase_ticks_remaining = pending_active_ticks
				if equipped_abilities.has(active_slot) and not active_has_fired:
					var flags: int = live_context_flags if live_context_flags >= 0 else pending_context_flags
					var res := evaluate_ability_dag(equipped_abilities[active_slot], flags)
					apply_rarity_and_evolution_modifiers(res, loaded_rarity_tier, loaded_rarity_passive_id, loaded_evolution_stage)
					active_has_fired = true
					last_execution = res
					executions.append(res)
			elif cast_state == "ACTIVE":
				cast_state = "RECOVERY"
				phase_ticks_remaining = pending_recovery_ticks
			elif cast_state == "RECOVERY":
				cast_state = "IDLE"
				active_slot = ""
				active_ability_id = ""
				phase_ticks_remaining = 0
				active_has_fired = false

	return executions


func get_state_snapshot() -> Dictionary:
	return {
		"current_tick": current_tick,
		"cast_state": cast_state,
		"active_slot": active_slot,
		"active_ability_id": active_ability_id,
		"phase_ticks_remaining": phase_ticks_remaining,
		"cooldown_remaining_ticks": cooldown_remaining_ticks.duplicate(true),
	}
