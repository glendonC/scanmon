class_name ReactionGraph
extends RefCounted
## Tier A Integer-Deterministic 6-Channel x 9-Material-Tag Reaction Engine.
##
## Zero SceneTree dependency. Pure integer millimeter coordinates, integer mm^2
## distances, integer milli-unit magnitudes, and 60 Hz integer tick timing.
## Bit-for-bit parity with `services/scanmon-gateway/src/scanmon_gateway/domain/reaction_graph.py`.

# Canonical 9-Bit Semantic Material Tag Mask (matches schemas/world_chunk.v1.json)
const MAT_FERROUS: int = 1
const MAT_CONDUCTIVE_WET: int = 2
const MAT_BRITTLE: int = 4
const MAT_ELASTIC_TENSION: int = 8
const MAT_RESONANT: int = 16
const MAT_THERMAL_IGNITABLE: int = 32
const MAT_MOVABLE_PROP: int = 64
const MAT_CLIMBABLE_LAUNCH: int = 128
const MAT_PRESSURIZED_WATER: int = 256

# Hard propagation invariants
const MAX_CHAIN_HOPS: int = 3
const MAX_PROP_EVALS_PER_TICK: int = 8
const PROP_REENTRY_COOLDOWN_TICKS: int = 30  # 0.5 s @ 60 Hz

const MATERIAL_TAG_BITS: Dictionary = {
	"MAT_FERROUS": MAT_FERROUS,
	"MAT_CONDUCTIVE_WET": MAT_CONDUCTIVE_WET,
	"MAT_BRITTLE": MAT_BRITTLE,
	"MAT_ELASTIC_TENSION": MAT_ELASTIC_TENSION,
	"MAT_RESONANT": MAT_RESONANT,
	"MAT_THERMAL_IGNITABLE": MAT_THERMAL_IGNITABLE,
	"MAT_MOVABLE_PROP": MAT_MOVABLE_PROP,
	"MAT_CLIMBABLE_LAUNCH": MAT_CLIMBABLE_LAUNCH,
	"MAT_PRESSURIZED_WATER": MAT_PRESSURIZED_WATER,
}


class PropNode extends RefCounted:
	var id: String
	var pos_x_mm: int
	var pos_z_mm: int
	var radius_mm: int
	var material_mask: int
	var state: String
	var last_reacted_tick: int
	var state_ttl_ticks: int

	func _init(
		p_id: String = "",
		p_x_mm: int = 0,
		p_z_mm: int = 0,
		p_radius_mm: int = 400,
		p_mask: int = 0,
		p_state: String = "NORMAL",
		p_last_tick: int = -1000,
		p_ttl: int = 0
	) -> void:
		id = p_id
		pos_x_mm = p_x_mm
		pos_z_mm = p_z_mm
		radius_mm = p_radius_mm
		material_mask = p_mask
		state = p_state
		last_reacted_tick = p_last_tick
		state_ttl_ticks = p_ttl

	func clone() -> PropNode:
		return PropNode.new(
			id,
			pos_x_mm,
			pos_z_mm,
			radius_mm,
			material_mask,
			state,
			last_reacted_tick,
			state_ttl_ticks
		)

	func to_dict() -> Dictionary:
		return {
			"id": id,
			"pos_mm": [pos_x_mm, pos_z_mm],
			"radius_mm": radius_mm,
			"material_mask": material_mask,
			"state": state,
			"last_reacted_tick": last_reacted_tick,
			"state_ttl_ticks": state_ttl_ticks,
		}

	static func from_dict(d: Dictionary) -> PropNode:
		var pos: Array = d["pos_mm"]
		return PropNode.new(
			String(d["id"]),
			int(pos[0]),
			int(pos[1]),
			int(d["radius_mm"]),
			int(d["material_mask"]),
			String(d.get("state", "NORMAL")),
			int(d.get("last_reacted_tick", -1000)),
			int(d.get("state_ttl_ticks", 0))
		)


class ReactionStimulus extends RefCounted:
	var target_prop_id: String
	var channel: String
	var magnitude_milli: int
	var hop: int

	func _init(
		p_target_prop_id: String = "",
		p_channel: String = "Kinetic",
		p_magnitude_milli: int = 0,
		p_hop: int = 0
	) -> void:
		target_prop_id = p_target_prop_id
		channel = p_channel
		magnitude_milli = p_magnitude_milli
		hop = p_hop

	func to_dict() -> Dictionary:
		return {
			"target_prop_id": target_prop_id,
			"channel": channel,
			"magnitude_milli": magnitude_milli,
			"hop": hop,
		}

	static func from_dict(d: Dictionary) -> ReactionStimulus:
		return ReactionStimulus.new(
			String(d["target_prop_id"]),
			String(d["channel"]),
			int(d["magnitude_milli"]),
			int(d.get("hop", 0))
		)


class ReactionEvent extends RefCounted:
	var tick: int
	var hop: int
	var prop_id: String
	var channel: String
	var reaction_kind: String
	var old_state: String
	var new_state: String
	var old_mask: int
	var new_mask: int
	var damage_bonus_milli: int
	var knockback_milli: int
	var spawned_prop_id: Variant  # String or null

	func _init(
		p_tick: int = 0,
		p_hop: int = 0,
		p_prop_id: String = "",
		p_channel: String = "",
		p_reaction_kind: String = "",
		p_old_state: String = "NORMAL",
		p_new_state: String = "NORMAL",
		p_old_mask: int = 0,
		p_new_mask: int = 0,
		p_damage_bonus_milli: int = 0,
		p_knockback_milli: int = 0,
		p_spawned_prop_id: Variant = null
	) -> void:
		tick = p_tick
		hop = p_hop
		prop_id = p_prop_id
		channel = p_channel
		reaction_kind = p_reaction_kind
		old_state = p_old_state
		new_state = p_new_state
		old_mask = p_old_mask
		new_mask = p_new_mask
		damage_bonus_milli = p_damage_bonus_milli
		knockback_milli = p_knockback_milli
		spawned_prop_id = p_spawned_prop_id

	func to_dict() -> Dictionary:
		return {
			"tick": tick,
			"hop": hop,
			"prop_id": prop_id,
			"channel": channel,
			"reaction_kind": reaction_kind,
			"old_state": old_state,
			"new_state": new_state,
			"old_mask": old_mask,
			"new_mask": new_mask,
			"damage_bonus_milli": damage_bonus_milli,
			"knockback_milli": knockback_milli,
			"spawned_prop_id": spawned_prop_id,
		}


class ReactionTickResult extends RefCounted:
	var tick: int
	var evaluations_used: int
	var max_hop_reached: int
	var events: Array[ReactionEvent] = []
	var spawned_props: Array[PropNode] = []
	var props_after: Array[PropNode] = []
	var skipped_cooldown_count: int = 0
	var skipped_hop_cap_count: int = 0
	var skipped_eval_cap_count: int = 0

	func _init(p_tick: int = 0) -> void:
		tick = p_tick

	func to_dict() -> Dictionary:
		var ev_arr: Array = []
		for e in events:
			ev_arr.append(e.to_dict())
		var sp_arr: Array = []
		for p in spawned_props:
			sp_arr.append(p.to_dict())
		var pa_arr: Array = []
		for p in props_after:
			pa_arr.append(p.to_dict())
		return {
			"tick": tick,
			"evaluations_used": evaluations_used,
			"max_hop_reached": max_hop_reached,
			"events": ev_arr,
			"spawned_props": sp_arr,
			"props_after": pa_arr,
			"skipped_cooldown_count": skipped_cooldown_count,
			"skipped_hop_cap_count": skipped_hop_cap_count,
			"skipped_eval_cap_count": skipped_eval_cap_count,
		}


static func _dist_sq_mm(ax: int, az: int, bx: int, bz: int) -> int:
	var dx: int = ax - bx
	var dz: int = az - bz
	return dx * dx + dz * dz


@warning_ignore("integer_division")
static func _floor_div(a: int, b: int) -> int:
	var q: int = a / b
	var r: int = a % b
	if r != 0 and ((a < 0) != (b < 0)):
		q -= 1
	return q


static func _find_neighbors(
	source: PropNode,
	props_by_id: Dictionary,
	chain_radius_mm: int,
	required_any_mask: int,
	exclude_ids: Dictionary
) -> Array[PropNode]:
	var candidates: Array = []
	for pid in props_by_id.keys():
		if exclude_ids.has(pid):
			continue
		var other: PropNode = props_by_id[pid]
		if (other.material_mask & required_any_mask) == 0:
			continue
		var effective_radius: int = chain_radius_mm + source.radius_mm + other.radius_mm
		var d_sq: int = _dist_sq_mm(source.pos_x_mm, source.pos_z_mm, other.pos_x_mm, other.pos_z_mm)
		if d_sq <= effective_radius * effective_radius:
			candidates.append([d_sq, String(pid), other])

	candidates.sort_custom(func(a: Array, b: Array) -> bool:
		if int(a[0]) != int(b[0]):
			return int(a[0]) < int(b[0])
		return String(a[1]) < String(b[1])
	)

	var out: Array[PropNode] = []
	for item in candidates:
		out.append(item[2] as PropNode)
	return out


static func step_prop_ttls(props: Array[PropNode], delta_ticks: int) -> Array[PropNode]:
	var out: Array[PropNode] = []
	var step: int = maxi(0, delta_ticks)
	for prop in props:
		var p: PropNode = prop.clone()
		if p.state_ttl_ticks > 0:
			p.state_ttl_ticks = maxi(0, p.state_ttl_ticks - step)
			if p.state_ttl_ticks == 0:
				if p.state != "NORMAL":
					p.state = "NORMAL"
				if p.material_mask == MAT_CONDUCTIVE_WET:
					p.material_mask = 0
		out.append(p)
	return out


static func verify_puddle_ttl_evaporation() -> Dictionary:
	## Self-contained Tier A Godot unit test verifying P1-6 puddle TTL decay parity.
	var hydrant := PropNode.new("hydrant_ttl_test", 0, 0, 400, MAT_FERROUS | MAT_PRESSURIZED_WATER)
	var planter := PropNode.new("planter_ttl_test", 2200, 0, 600, MAT_BRITTLE)
	var res := resolve_reaction_tick(
		[hydrant, planter],
		[ReactionStimulus.new("hydrant_ttl_test", "Kinetic", 2400, 0)],
		100
	)
	var props_cur: Array[PropNode] = res.props_after
	var mid := step_prop_ttls(props_cur, 300)
	var after_600 := step_prop_ttls(mid, 300)
	var after_900 := step_prop_ttls(after_600, 300)

	var puddle_mid: PropNode = null
	var puddle_600: PropNode = null
	var hydrant_600: PropNode = null
	var hydrant_900: PropNode = null
	var planter_600: PropNode = null
	for p in mid:
		if p.id == "hydrant_ttl_test_puddle":
			puddle_mid = p
	for p in after_600:
		if p.id == "hydrant_ttl_test_puddle":
			puddle_600 = p
		elif p.id == "hydrant_ttl_test":
			hydrant_600 = p
		elif p.id == "planter_ttl_test":
			planter_600 = p
	for p in after_900:
		if p.id == "hydrant_ttl_test":
			hydrant_900 = p

	var passed: bool = (
		puddle_mid != null
		and puddle_mid.state == "NORMAL"
		and puddle_mid.state_ttl_ticks == 300
		and puddle_mid.material_mask == MAT_CONDUCTIVE_WET
		and puddle_600 != null
		and puddle_600.state == "NORMAL"
		and puddle_600.state_ttl_ticks == 0
		and puddle_600.material_mask == 0
		and hydrant_600 != null
		and hydrant_600.state == "SHATTERED"
		and hydrant_600.state_ttl_ticks == 300
		and hydrant_900 != null
		and hydrant_900.state == "NORMAL"
		and hydrant_900.state_ttl_ticks == 0
		and hydrant_900.material_mask == MAT_FERROUS
		and planter_600 != null
		and planter_600.material_mask == (MAT_BRITTLE | MAT_CONDUCTIVE_WET)
	)
	return {
		"passed": passed,
		"puddle_mid": puddle_mid.to_dict() if puddle_mid != null else {},
		"puddle_after_600": puddle_600.to_dict() if puddle_600 != null else {},
		"hydrant_after_900": hydrant_900.to_dict() if hydrant_900 != null else {},
		"planter_after_600": planter_600.to_dict() if planter_600 != null else {},
	}


static func resolve_reaction_tick(
	props: Array[PropNode],
	stimuli: Array[ReactionStimulus],
	current_tick: int
) -> ReactionTickResult:
	var props_by_id: Dictionary = {}
	for p in props:
		props_by_id[p.id] = p.clone()

	var queue: Array[ReactionStimulus] = []
	for s in stimuli:
		queue.append(s)
	var q_head: int = 0

	var result := ReactionTickResult.new(current_tick)
	var evaluations_used: int = 0
	var max_hop_reached: int = 0
	var skipped_cooldown: int = 0
	var skipped_hop_cap: int = 0
	var skipped_eval_cap: int = 0

	while q_head < queue.size():
		var stim: ReactionStimulus = queue[q_head]
		q_head += 1

		if stim.hop > MAX_CHAIN_HOPS:
			skipped_hop_cap += 1
			continue

		if not props_by_id.has(stim.target_prop_id):
			continue
		var prop: PropNode = props_by_id[stim.target_prop_id]

		# 0.5 s (30 ticks) per-prop re-entry cooldown check
		if prop.last_reacted_tick >= 0 and (current_tick - prop.last_reacted_tick) < PROP_REENTRY_COOLDOWN_TICKS:
			skipped_cooldown += 1
			continue

		if evaluations_used >= MAX_PROP_EVALS_PER_TICK:
			skipped_eval_cap += 1
			continue

		evaluations_used += 1
		if stim.hop > max_hop_reached:
			max_hop_reached = stim.hop

		var old_state: String = prop.state
		var old_mask: int = prop.material_mask
		var reaction_kind: Variant = null
		var damage_bonus_milli: int = 0
		var knockback_milli: int = 0
		var spawned_prop_id: Variant = null
		var propagate_channel: Variant = null
		var propagate_radius_mm: int = 0
		var propagate_magnitude: int = 0
		var propagate_mask: int = 0
		var exclude_ids: Dictionary = {prop.id: true}

		var ch: String = stim.channel
		var mag: int = stim.magnitude_milli
		var mask: int = prop.material_mask

		# -------------------------------------------------------------------
		# 6-Channel x 9-Material-Tag Deterministic State Transition Table
		# -------------------------------------------------------------------
		if ch == "Kinetic":
			if (mask & MAT_PRESSURIZED_WATER) != 0 and prop.state != "SHATTERED" and mag >= 1500:
				prop.state = "SHATTERED"
				prop.state_ttl_ticks = 900
				prop.material_mask = mask & (~MAT_PRESSURIZED_WATER)
				var puddle_id: String = "%s_puddle" % prop.id
				var puddle := PropNode.new(
					puddle_id,
					prop.pos_x_mm,
					prop.pos_z_mm,
					3500,
					MAT_CONDUCTIVE_WET,
					"NORMAL",
					-1000,
					600
				)
				props_by_id[puddle_id] = puddle
				result.spawned_props.append(puddle)
				spawned_prop_id = puddle_id
				exclude_ids[puddle_id] = true
				reaction_kind = "HYDRANT_RUPTURE"
				damage_bonus_milli = 1000
				knockback_milli = 2000
				propagate_channel = "Fluid"
				propagate_radius_mm = 3500
				propagate_magnitude = 2000
				propagate_mask = (
					MAT_FERROUS | MAT_BRITTLE | MAT_THERMAL_IGNITABLE | MAT_MOVABLE_PROP | MAT_RESONANT
				)
			elif (mask & MAT_BRITTLE) != 0 and prop.state != "SHATTERED":
				if prop.state == "CRACKED" or mag >= 3500:
					prop.state = "SHATTERED"
					prop.state_ttl_ticks = 600
					reaction_kind = "BRITTLE_SHATTER"
					damage_bonus_milli = 1800
				elif mag >= 1200:
					prop.state = "CRACKED"
					prop.state_ttl_ticks = 360
					reaction_kind = "BRITTLE_CRACK"
					damage_bonus_milli = 800
			elif (mask & MAT_RESONANT) != 0:
				reaction_kind = "RESONANT_STRIKE"
				damage_bonus_milli = 900
				propagate_channel = "Acoustic"
				propagate_radius_mm = 5000
				propagate_magnitude = _floor_div(mag * 850, 1000)
				propagate_mask = MAT_BRITTLE | MAT_RESONANT | MAT_PRESSURIZED_WATER
			elif (mask & MAT_ELASTIC_TENSION) != 0:
				reaction_kind = "ELASTIC_REBOUND"
				knockback_milli = _floor_div(mag * 1250, 1000)
			elif (mask & MAT_CLIMBABLE_LAUNCH) != 0:
				reaction_kind = "LAUNCH_IMPULSE"
				knockback_milli = 1500
			elif (mask & MAT_MOVABLE_PROP) != 0:
				reaction_kind = "PROP_DISPLACED"
				knockback_milli = mag

		elif ch == "Electric":
			if (mask & (MAT_FERROUS | MAT_CONDUCTIVE_WET)) != 0 and prop.state != "SHATTERED":
				prop.state = "CHARGED"
				prop.state_ttl_ticks = 180
				reaction_kind = "ELECTRIC_ARC_CHAIN"
				damage_bonus_milli = 1500 if (mask & MAT_CONDUCTIVE_WET) != 0 else 1000
				propagate_channel = "Electric"
				propagate_radius_mm = 4500
				propagate_magnitude = _floor_div(mag * 800, 1000)
				propagate_mask = MAT_FERROUS | MAT_CONDUCTIVE_WET
			elif (mask & MAT_THERMAL_IGNITABLE) != 0 and mag >= 2500:
				prop.state = "HEATED"
				prop.state_ttl_ticks = 240
				reaction_kind = "SPARK_IGNITE"
				damage_bonus_milli = 1100

		elif ch == "Thermal":
			if (mask & (MAT_CONDUCTIVE_WET | MAT_PRESSURIZED_WATER)) != 0:
				prop.state = "NORMAL"
				prop.state_ttl_ticks = 0
				if mask == MAT_CONDUCTIVE_WET:
					# Pure puddle evaporates on steam quench
					prop.material_mask = 0
				else:
					prop.material_mask = mask & (~MAT_CONDUCTIVE_WET)
				reaction_kind = "STEAM_QUENCH"
				damage_bonus_milli = 1200
			elif (mask & MAT_THERMAL_IGNITABLE) != 0:
				prop.state = "HEATED"
				prop.state_ttl_ticks = 300
				reaction_kind = "THERMAL_IGNITE"
				damage_bonus_milli = 1400
				propagate_channel = "Thermal"
				propagate_radius_mm = 3000
				propagate_magnitude = _floor_div(mag * 750, 1000)
				propagate_mask = MAT_THERMAL_IGNITABLE | MAT_FERROUS | MAT_CONDUCTIVE_WET
			elif (mask & MAT_BRITTLE) != 0 and prop.state != "SHATTERED":
				if prop.state == "CRACKED" or prop.state == "HEATED":
					prop.state = "SHATTERED"
					prop.state_ttl_ticks = 600
					reaction_kind = "THERMAL_SHOCK_SHATTER"
					damage_bonus_milli = 2200
				else:
					prop.state = "CRACKED"
					prop.state_ttl_ticks = 360
					reaction_kind = "THERMAL_STRESS_CRACK"
					damage_bonus_milli = 900
			elif (mask & MAT_FERROUS) != 0:
				prop.state = "HEATED"
				prop.state_ttl_ticks = 240
				reaction_kind = "THERMAL_CONDUCT"
				damage_bonus_milli = 800

		elif ch == "Fluid":
			if prop.state == "HEATED":
				prop.material_mask = mask | MAT_CONDUCTIVE_WET
				if (mask & MAT_BRITTLE) != 0:
					prop.state = "SHATTERED"
					prop.state_ttl_ticks = 600
					reaction_kind = "THERMAL_SHOCK_SHATTER"
					damage_bonus_milli = 2200
				else:
					prop.state = "NORMAL"
					prop.state_ttl_ticks = 0
					reaction_kind = "STEAM_QUENCH"
					damage_bonus_milli = 1200
			elif prop.state == "CHARGED":
				prop.material_mask = mask | MAT_CONDUCTIVE_WET
				reaction_kind = "WET_SHORT_CIRCUIT"
				damage_bonus_milli = 1600
				propagate_channel = "Electric"
				propagate_radius_mm = 4000
				propagate_magnitude = 1800
				propagate_mask = MAT_FERROUS | MAT_CONDUCTIVE_WET
			elif prop.state != "SHATTERED":
				prop.material_mask = mask | MAT_CONDUCTIVE_WET
				reaction_kind = "SURFACE_WETTED"

		elif ch == "Acoustic":
			if (mask & MAT_PRESSURIZED_WATER) != 0 and prop.state != "SHATTERED" and mag >= 2000:
				prop.state = "SHATTERED"
				prop.state_ttl_ticks = 900
				prop.material_mask = mask & (~MAT_PRESSURIZED_WATER)
				var puddle_id_a: String = "%s_puddle" % prop.id
				var puddle_a := PropNode.new(
					puddle_id_a,
					prop.pos_x_mm,
					prop.pos_z_mm,
					3500,
					MAT_CONDUCTIVE_WET,
					"NORMAL",
					-1000,
					600
				)
				props_by_id[puddle_id_a] = puddle_a
				result.spawned_props.append(puddle_a)
				spawned_prop_id = puddle_id_a
				exclude_ids[puddle_id_a] = true
				reaction_kind = "HYDRANT_RUPTURE"
				damage_bonus_milli = 1000
			elif (mask & MAT_ELASTIC_TENSION) != 0:
				reaction_kind = "ACOUSTIC_DAMPENED"
				damage_bonus_milli = -500
			elif (mask & MAT_RESONANT) != 0:
				reaction_kind = "ACOUSTIC_RESONATE"
				damage_bonus_milli = 1400
				propagate_channel = "Acoustic"
				propagate_radius_mm = 5500
				propagate_magnitude = mini(5000, _floor_div(mag * 1100, 1000))
				propagate_mask = MAT_RESONANT | MAT_BRITTLE
			elif (mask & MAT_BRITTLE) != 0 and prop.state != "SHATTERED":
				if prop.state == "CRACKED" or mag >= 2500:
					prop.state = "SHATTERED"
					prop.state_ttl_ticks = 600
					reaction_kind = "ACOUSTIC_SHATTER"
					damage_bonus_milli = 2000
				else:
					prop.state = "CRACKED"
					prop.state_ttl_ticks = 360
					reaction_kind = "ACOUSTIC_CRACK"
					damage_bonus_milli = 900

		elif ch == "Optical":
			if (mask & (MAT_BRITTLE | MAT_RESONANT)) != 0 and prop.state != "SHATTERED":
				reaction_kind = "OPTICAL_REFLECT"
				damage_bonus_milli = 800
				propagate_channel = "Optical"
				propagate_radius_mm = 6000
				propagate_magnitude = _floor_div(mag * 900, 1000)
				propagate_mask = MAT_BRITTLE | MAT_RESONANT | MAT_THERMAL_IGNITABLE | MAT_FERROUS
			elif (mask & MAT_THERMAL_IGNITABLE) != 0:
				prop.state = "HEATED"
				prop.state_ttl_ticks = 240
				reaction_kind = "OPTICAL_HEAT_IGNITE"
				damage_bonus_milli = 1300
			elif (mask & MAT_FERROUS) != 0:
				prop.state = "HEATED"
				prop.state_ttl_ticks = 180
				reaction_kind = "OPTICAL_HEAT_METAL"
				damage_bonus_milli = 700
			elif (mask & MAT_CONDUCTIVE_WET) != 0:
				reaction_kind = "OPTICAL_GLARE"
				damage_bonus_milli = 600

		if reaction_kind != null:
			prop.last_reacted_tick = current_tick
			result.events.append(
				ReactionEvent.new(
					current_tick,
					stim.hop,
					prop.id,
					ch,
					String(reaction_kind),
					old_state,
					prop.state,
					old_mask,
					prop.material_mask,
					damage_bonus_milli,
					knockback_milli,
					spawned_prop_id
				)
			)

			if propagate_channel != null and propagate_magnitude > 0:
				var next_hop: int = stim.hop + 1
				var neighbors: Array[PropNode] = _find_neighbors(
					prop,
					props_by_id,
					propagate_radius_mm,
					propagate_mask,
					exclude_ids
				)
				for nb in neighbors:
					queue.append(
						ReactionStimulus.new(
							nb.id,
							String(propagate_channel),
							propagate_magnitude,
							next_hop
						)
					)

	var sorted_ids: Array = props_by_id.keys()
	sorted_ids.sort()
	for pid in sorted_ids:
		result.props_after.append(props_by_id[pid] as PropNode)

	result.evaluations_used = evaluations_used
	result.max_hop_reached = max_hop_reached
	result.skipped_cooldown_count = skipped_cooldown
	result.skipped_hop_cap_count = skipped_hop_cap
	result.skipped_eval_cap_count = skipped_eval_cap
	return result
