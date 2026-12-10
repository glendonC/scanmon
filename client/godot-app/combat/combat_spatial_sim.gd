class_name CombatSpatialSim
extends Node3D
## Real 3D Spatial Combat Primitives Simulation (Zero Fake Instant-Circle Damage!).
##
## Actually executes the `ability_dag.v1` physical verbs in 3D court space using pre-allocated
## sculpted ArrayMesh pools (0 raw Godot primitives, BDO-grade <=0.48 translucency):
##   1. REAL PROJECTILES (`Projectile`, `ObjectManipulate`): traveling 3D bolts/discs/arcs with
##      velocity, gravity bounce, dodgeable trajectories, and physical collision!
##   2. REAL PERSISTENT FIELD ZONES (`FieldZone`, `SurfaceAlter`, `Transfer`): 4.5-6.5s tactical
##      ground fields (Time-Dilation Slow, Scorched Thermal Floor, Conductive Puddle, Acoustic
##      Resonance Trip-Line, Sanctuary Poise Mist) that affect movement, projectiles & DoT!
##   3. REAL PHYSICAL BARRIERS & DEFLECTORS (`Barrier`, `Redirect`): curved 3D shield walls that
## physically intercept enemy projectiles - and REFLECT them back on `Redirect`!
##   4. REAL STATE VERBS (`Absorb`, `StateShift`): harmonic soak shields that charge the caster's
##      next attack on hit + magnetic/tether pulls into active Field Zones!

signal projectile_hit_target(owner_id: String, target_node: Node3D, damage_milli: int, poise_milli: int, channel: String, hit_pos: Vector3, was_reflected: bool)
signal projectile_blocked(barrier_owner_id: String, projectile_owner_id: String, channel: String, hit_pos: Vector3, reflected: bool)
signal field_zone_tick(owner_id: String, target_node: Node3D, channel: String, zone_kind: String, damage_milli: int, poise_milli: int, slow_mult: float, zone_pos: Vector3)
signal tether_pull_applied(owner_id: String, target_node: Node3D, impulse: Vector3, channel: String)
signal absorb_charged(owner_id: String, bonus_mult: float, channel: String)

const CEL_SHADER_PATH: String = "res://shaders/stylized_cel_vfx.gdshader"
const MAX_PROJECTILES: int = 24
const MAX_FIELD_ZONES: int = 10
const MAX_BARRIERS: int = 8

static var _cel_shader_cache: Shader = null


static func _get_cel_shader() -> Shader:
	if _cel_shader_cache != null:
		return _cel_shader_cache
	if ResourceLoader.exists(CEL_SHADER_PATH):
		_cel_shader_cache = ResourceLoader.load(CEL_SHADER_PATH) as Shader
	return _cel_shader_cache


static func _make_cel_mat(mode: int, col: Color, voronoi_m: float = 0.45, scroll: Vector2 = Vector2(1.1, -1.8)) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	var sh := _get_cel_shader()
	if sh != null:
		mat.shader = sh
	mat.set_shader_parameter("style_mode", mode)
	mat.set_shader_parameter("core_color", col)
	mat.set_shader_parameter("hot_color", col.lerp(Color.WHITE, 0.68))
	mat.set_shader_parameter("ink_color", Color("#080A12"))
	mat.set_shader_parameter("voronoi_mix", voronoi_m)
	mat.set_shader_parameter("uv_scroll", scroll)
	mat.set_shader_parameter("emissive_boost", 2.5 if mode != 0 else 1.1)
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("erode_bias", 0.0)
	return mat

var _projectiles: Array[Dictionary] = []
var _proj_cursor: int = 0
var _zones: Array[Dictionary] = []
var _zone_cursor: int = 0
var _barriers: Array[Dictionary] = []
var _barrier_cursor: int = 0
var _absorb_buffs: Dictionary = {}   # owner_id -> {"ttl": float, "charged": bool, "channel": String}
var _pools_ready: bool = false


func _ready() -> void:
	_init_pools()


func clear_all_spatial_effects() -> void:
	## Clean wipe when starting/ending a Battle Court match or switching cities!
	for p in _projectiles:
		p["active"] = false
		var n: Node3D = p.get("node", null)
		if n != null and is_instance_valid(n):
			n.visible = false
	for z in _zones:
		z["active"] = false
		var zn: Node3D = z.get("node", null)
		if zn != null and is_instance_valid(zn):
			zn.visible = false
	for b in _barriers:
		b["active"] = false
		var bn: Node3D = b.get("node", null)
		if bn != null and is_instance_valid(bn):
			bn.visible = false
	_absorb_buffs.clear()


func get_active_counts() -> Dictionary:
	var pc: int = 0
	for p in _projectiles:
		if bool(p["active"]):
			pc += 1
	var zc: int = 0
	for z in _zones:
		if bool(z["active"]):
			zc += 1
	var bc: int = 0
	for b in _barriers:
		if bool(b["active"]):
			bc += 1
	return {"projectiles": pc, "zones": zc, "barriers": bc, "absorbs": _absorb_buffs.size()}


# =============================================================================
# High-Level Dispatcher: Translates Real `AbilityDAGExecutor` Output Into 3D Verbs!
# =============================================================================

func dispatch_ability_primitives(
	owner_id: String,
	team_id: String,
	caster_pos: Vector3,
	forward: Vector3,
	exec_dict: Dictionary,
	targets: Array[Node3D] = []
) -> Dictionary:
	## Inspects the real `emitted_stimuli` primitives from `AbilityDAGExecutor` and spawns
	## genuine physical projectiles, persistent field zones, barriers, reflectors, tethers,
	## or absorb shields! Returns a telemetry summary (`has_spatial_delivery`, spawned counts).
	if not _pools_ready:
		_init_pools()

	var fwd := Vector3(forward.x, 0.0, forward.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3.FORWARD
	else:
		fwd = fwd.normalized()

	var channel: String = String(exec_dict.get("primary_channel", "Kinetic"))
	var coh_milli: int = maxi(4000, int(exec_dict.get("coherence_damage_milli", 10000)))
	var poi_milli: int = maxi(5000, int(exec_dict.get("poise_damage_milli", 14000)))
	var range_m: float = clampf(float(exec_dict.get("range_m", 6.5)), 2.8, 16.0)
	var radius_m: float = clampf(float(exec_dict.get("radius_m", 2.4)), 1.4, 4.8)
	var targeting_mode: String = String(exec_dict.get("targeting_mode", "melee_arc")).to_lower()
	var emitted: Array = exec_dict.get("emitted_stimuli", [])

	# Consume Absorb charge if caster previously soaked a hit!
	var mult: float = consume_absorb_charge(owner_id)
	coh_milli = int(round(float(coh_milli) * mult))
	poi_milli = int(round(float(poi_milli) * mult))

	var primitives: Array[String] = []
	for st in emitted:
		if typeof(st) == TYPE_DICTIONARY:
			var pr: String = String((st as Dictionary).get("primitive", ""))
			if not pr.is_empty() and not primitives.has(pr):
				primitives.append(pr)

	var spawned_proj: int = 0
	var spawned_zone: int = 0
	var spawned_barrier: int = 0
	var spawned_absorb: bool = false
	var applied_tether: bool = false

	# 1. Barriers & Projectile Reflectors
	if primitives.has("Barrier") or primitives.has("Redirect"):
		var is_refl: bool = primitives.has("Redirect")
		spawn_barrier(owner_id, team_id, caster_pos + fwd * 1.45, fwd, channel, 2.8, 4.2, is_refl)
		spawned_barrier += 1

	# 2. Absorb Harmonic Soak Buff
	if primitives.has("Absorb"):
		activate_absorb_shield(owner_id, channel, 2.8)
		spawned_absorb = true

	# 3. Persistent Field Zones (`FieldZone`, `SurfaceAlter`, `Transfer`, `StateShift`)
	if primitives.has("FieldZone") or primitives.has("SurfaceAlter") or primitives.has("Transfer") or primitives.has("StateShift") or targeting_mode.contains("zone") or targeting_mode.contains("area"):
		var z_center: Vector3 = caster_pos + fwd * minf(range_m * 0.58, 5.2)
		if targeting_mode.contains("self") or primitives.has("StateShift"):
			z_center = caster_pos
		var z_kind: String = _infer_zone_kind(channel, primitives)
		spawn_field_zone(owner_id, team_id, z_center, maxf(radius_m, 2.6), channel, z_kind, int(coh_milli * 0.34), int(poi_milli * 0.40), 5.5)
		spawned_zone += 1

	# 4. Real Physical Projectiles (`Projectile`, `ObjectManipulate`, ranged targeting)
	if primitives.has("Projectile") or primitives.has("ObjectManipulate") or targeting_mode.contains("projectile") or targeting_mode.contains("line") or targeting_mode.contains("beam") or targeting_mode.contains("ranged"):
		var lobbed: bool = primitives.has("ObjectManipulate") or channel in ["Thermal", "Fluid"]
		var spd: float = 12.5 if lobbed else 17.5
		var pierce: int = 2 if (channel == "Optical" or targeting_mode.contains("line")) else 1
		var count: int = 3 if (channel == "Optical" and targeting_mode.contains("cone")) else 1
		for i in range(count):
			var ang_off: float = (float(i) - float(count - 1) * 0.5) * 0.22
			var p_dir: Vector3 = fwd.rotated(Vector3.UP, ang_off)
			spawn_projectile(
				owner_id,
				team_id,
				caster_pos + Vector3(0.0, 0.72, 0.0) + p_dir * 0.65,
				p_dir,
				spd,
				channel,
				coh_milli / count,
				poi_milli / count,
				lobbed,
				pierce,
				range_m / maxf(spd, 4.0) + 0.35
			)
			spawned_proj += 1

	# 5. ObjectManipulate / Acoustic Tether Pull toward caster or active zone!
	if primitives.has("ObjectManipulate") and not targets.is_empty():
		for tgt in targets:
			if tgt == null or not is_instance_valid(tgt):
				continue
			var d_vec: Vector3 = caster_pos - tgt.global_position
			d_vec.y = 0.0
			var dist: float = d_vec.length()
			if dist > 1.8 and dist <= range_m + 1.5:
				var pull_imp: Vector3 = d_vec.normalized() * 5.2
				tether_pull_applied.emit(owner_id, tgt, pull_imp, channel)
				applied_tether = true

	return {
		"has_spatial_delivery": (spawned_proj > 0 or spawned_zone > 0 or spawned_barrier > 0 or spawned_absorb),
		"projectiles_spawned": spawned_proj,
		"zones_spawned": spawned_zone,
		"barriers_spawned": spawned_barrier,
		"absorb_activated": spawned_absorb,
		"tether_applied": applied_tether,
		"absorb_bonus_mult": mult,
	}


func spawn_projectile(
	owner_id: String,
	team_id: String,
	origin: Vector3,
	direction: Vector3,
	speed_mps: float,
	channel: String,
	damage_milli: int,
	poise_milli: int,
	lobbed_arc: bool = false,
	pierce_left: int = 1,
	max_ttl: float = 1.6
) -> Dictionary:
	if not _pools_ready:
		_init_pools()
	var slot: Dictionary = _projectiles[_proj_cursor]
	_proj_cursor = (_proj_cursor + 1) % MAX_PROJECTILES

	var dir := direction.normalized() if direction.length_squared() > 0.0001 else Vector3.FORWARD
	var vel := Vector3(dir.x * speed_mps, 4.4 if lobbed_arc else 0.0, dir.z * speed_mps)
	var col := _channel_color(channel)
	var node: Node3D = slot["node"]
	var mat: ShaderMaterial = slot["mat"]
	var ink_mat: ShaderMaterial = slot["ink_mat"]
	mat.set_shader_parameter("core_color", col)
	mat.set_shader_parameter("hot_color", col.lerp(Color.WHITE, 0.70))
	mat.set_shader_parameter("voronoi_mix", 0.85 if channel in ["Electric", "Optical"] else 0.30)
	mat.set_shader_parameter("progress", 0.0)
	ink_mat.set_shader_parameter("core_color", col)
	ink_mat.set_shader_parameter("progress", 0.0)
	node.global_position = origin
	node.rotation = Vector3(0.0, atan2(dir.x, dir.z), 0.0)
	node.scale = Vector3(1.15, 0.78, 1.35) if lobbed_arc else Vector3(0.82, 0.82, 2.05)
	node.visible = true

	slot["owner_id"] = owner_id
	slot["team_id"] = team_id
	slot["channel"] = channel
	slot["vel"] = vel
	slot["gravity"] = 12.8 if lobbed_arc else 0.0
	slot["bounces_left"] = 2 if lobbed_arc else 0
	slot["damage_milli"] = damage_milli
	slot["poise_milli"] = poise_milli
	slot["pierce_left"] = maxi(1, pierce_left)
	slot["hit_ids"] = {}
	slot["reflected"] = false
	slot["ttl"] = maxf(0.25, max_ttl)
	slot["radius"] = 0.48
	slot["active"] = true
	return slot


func spawn_field_zone(
	owner_id: String,
	team_id: String,
	center_pos: Vector3,
	radius_m: float,
	channel: String,
	zone_kind: String,
	tick_damage_milli: int,
	tick_poise_milli: int,
	duration_s: float = 5.5
) -> Dictionary:
	if not _pools_ready:
		_init_pools()
	var slot: Dictionary = _zones[_zone_cursor]
	_zone_cursor = (_zone_cursor + 1) % MAX_FIELD_ZONES

	var col := _zone_color(zone_kind, channel)
	var node: Node3D = slot["node"]
	var disc_mat: ShaderMaterial = slot["disc_mat"]
	var rim_mat: ShaderMaterial = slot["rim_mat"]
	var vor_z: float = 0.78 if zone_kind in ["surge_grid", "time_slow"] else 0.30
	disc_mat.set_shader_parameter("core_color", col)
	disc_mat.set_shader_parameter("hot_color", col.lerp(Color.WHITE, 0.55))
	disc_mat.set_shader_parameter("voronoi_mix", vor_z)
	disc_mat.set_shader_parameter("progress", 0.08)
	disc_mat.set_shader_parameter("erode_bias", 0.24)
	rim_mat.set_shader_parameter("core_color", col)
	rim_mat.set_shader_parameter("hot_color", col.lerp(Color.WHITE, 0.70))
	rim_mat.set_shader_parameter("voronoi_mix", vor_z)
	rim_mat.set_shader_parameter("progress", 0.0)
	node.global_position = Vector3(center_pos.x, center_pos.y + 0.07, center_pos.z)
	node.scale = Vector3(radius_m, 1.0, radius_m)
	node.visible = true

	slot["owner_id"] = owner_id
	slot["team_id"] = team_id
	slot["center"] = Vector3(center_pos.x, center_pos.y, center_pos.z)
	slot["radius"] = maxf(1.2, radius_m)
	slot["channel"] = channel
	slot["zone_kind"] = zone_kind
	slot["damage_milli"] = tick_damage_milli
	slot["poise_milli"] = tick_poise_milli
	slot["slow_mult"] = 0.45 if zone_kind == "time_slow" else (0.72 if zone_kind == "conductive_puddle" else 1.0)
	slot["tick_cd"] = 0.20
	slot["ttl"] = maxf(1.5, duration_s)
	slot["max_ttl"] = slot["ttl"]
	slot["active"] = true
	return slot


func spawn_barrier(
	owner_id: String,
	team_id: String,
	pos: Vector3,
	facing_dir: Vector3,
	channel: String,
	width_m: float = 2.8,
	duration_s: float = 4.2,
	is_reflector: bool = false
) -> Dictionary:
	if not _pools_ready:
		_init_pools()
	var slot: Dictionary = _barriers[_barrier_cursor]
	_barrier_cursor = (_barrier_cursor + 1) % MAX_BARRIERS

	var dir := Vector3(facing_dir.x, 0.0, facing_dir.z)
	dir = dir.normalized() if dir.length_squared() > 0.001 else Vector3.FORWARD
	var col: Color = Color("#18E4FF") if is_reflector else _channel_color(channel)
	var node: Node3D = slot["node"]
	var mat: ShaderMaterial = slot["mat"]
	var ink_mat: ShaderMaterial = slot["ink_mat"]
	mat.set_shader_parameter("core_color", col)
	mat.set_shader_parameter("hot_color", col.lerp(Color.WHITE, 0.72))
	mat.set_shader_parameter("voronoi_mix", 0.85)
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("erode_bias", 0.14)
	ink_mat.set_shader_parameter("core_color", col)
	ink_mat.set_shader_parameter("progress", 0.0)
	ink_mat.set_shader_parameter("erode_bias", 0.04)
	node.global_position = Vector3(pos.x, pos.y + 0.05, pos.z)
	node.rotation = Vector3(0.0, atan2(dir.x, dir.z), 0.0)
	node.scale = Vector3(width_m * 0.5, 1.38, 1.0)
	node.visible = true

	slot["owner_id"] = owner_id
	slot["team_id"] = team_id
	slot["center"] = Vector3(pos.x, pos.y, pos.z)
	slot["normal"] = dir
	slot["half_width"] = width_m * 0.5
	slot["channel"] = channel
	slot["is_reflector"] = is_reflector
	slot["ttl"] = maxf(1.2, duration_s)
	slot["max_ttl"] = slot["ttl"]
	slot["active"] = true
	return slot


func activate_absorb_shield(owner_id: String, channel: String, duration_s: float = 2.8) -> void:
	_absorb_buffs[owner_id] = {
		"ttl": maxf(0.8, duration_s),
		"charged": false,
		"channel": channel,
	}


func try_absorb_incoming_hit(owner_id: String, incoming_channel: String) -> bool:
	if not _absorb_buffs.has(owner_id):
		return false
	var rec: Dictionary = _absorb_buffs[owner_id]
	if float(rec.get("ttl", 0.0)) <= 0.0 or bool(rec.get("charged", false)):
		return false
	rec["charged"] = true
	rec["ttl"] = 4.5  # Keep Supercharge buff ready for next cast!
	rec["channel"] = incoming_channel
	absorb_charged.emit(owner_id, 1.38, incoming_channel)
	return true


func consume_absorb_charge(owner_id: String) -> float:
	if not _absorb_buffs.has(owner_id):
		return 1.0
	var rec: Dictionary = _absorb_buffs[owner_id]
	if bool(rec.get("charged", false)):
		_absorb_buffs.erase(owner_id)
		return 1.38
	return 1.0


func get_movement_slow_multiplier_at(world_pos: Vector3, mover_team_id: String) -> float:
	## Queries active opposing Field Zones (e.g. Tockwind's Time-Slow Bubble or Wet Puddles)
	## so creatures physically feel slower inside enemy control zones!
	var slow: float = 1.0
	for z in _zones:
		if not bool(z["active"]):
			continue
		if String(z["team_id"]) == mover_team_id:
			continue
		var c: Vector3 = z["center"] as Vector3
		var d2: float = Vector2(world_pos.x - c.x, world_pos.z - c.z).length()
		if d2 <= float(z["radius"]):
			slow = minf(slow, float(z["slow_mult"]))
	return slow


# =============================================================================
# 60 Hz Spatial Simulation Step (Projectiles vs Barriers vs Combatants + Zones)
# =============================================================================

func step_spatial_sim(delta: float, combatants: Array[Dictionary]) -> void:
	## `combatants` items: {"node": Node3D, "id": String, "team_id": String, "radius": float}
	if not _pools_ready or delta <= 0.0:
		return

	# 1. Decay Absorb shields
	var expired_abs: Array[String] = []
	for aid in _absorb_buffs.keys():
		var rec: Dictionary = _absorb_buffs[aid]
		rec["ttl"] = float(rec["ttl"]) - delta
		if float(rec["ttl"]) <= 0.0:
			expired_abs.append(String(aid))
	for aid in expired_abs:
		_absorb_buffs.erase(aid)

	# 2. Step Barriers
	for b in _barriers:
		if not bool(b["active"]):
			continue
		b["ttl"] = float(b["ttl"]) - delta
		var bn: Node3D = b["node"]
		if float(b["ttl"]) <= 0.0:
			b["active"] = false
			bn.visible = false
			continue
		var ratio: float = clampf(float(b["ttl"]) / maxf(float(b["max_ttl"]), 0.1), 0.0, 1.0)
		var end_erode: float = 1.0 - clampf(ratio / 0.28, 0.0, 1.0)
		(b["mat"] as ShaderMaterial).set_shader_parameter("progress", end_erode)
		(b["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", end_erode)

	# 3. Step Persistent Field Zones + periodic ticks on opposing combatants inside!
	for z in _zones:
		if not bool(z["active"]):
			continue
		z["ttl"] = float(z["ttl"]) - delta
		var zn: Node3D = z["node"]
		if float(z["ttl"]) <= 0.0:
			z["active"] = false
			zn.visible = false
			continue
		zn.rotation.y += delta * 0.65
		var rem: float = clampf(float(z["ttl"]) / maxf(float(z["max_ttl"]), 0.1), 0.0, 1.0)
		var fade_prog: float = 1.0 - clampf(rem / 0.25, 0.0, 1.0)
		(z["disc_mat"] as ShaderMaterial).set_shader_parameter("progress", 0.08 + fade_prog * 0.92)
		(z["rim_mat"] as ShaderMaterial).set_shader_parameter("progress", fade_prog)

		z["tick_cd"] = float(z["tick_cd"]) - delta
		if float(z["tick_cd"]) <= 0.0:
			z["tick_cd"] = 0.75
			var zc: Vector3 = z["center"] as Vector3
			var zr: float = float(z["radius"])
			var z_team: String = String(z["team_id"])
			for c in combatants:
				var cn: Node3D = c.get("node", null)
				if cn == null or not is_instance_valid(cn) or not cn.visible:
					continue
				if String(c.get("team_id", "")) == z_team:
					continue
				var dist: float = Vector2(cn.global_position.x - zc.x, cn.global_position.z - zc.z).length()
				if dist <= zr + float(c.get("radius", 0.5)):
					field_zone_tick.emit(
						String(z["owner_id"]),
						cn,
						String(z["channel"]),
						String(z["zone_kind"]),
						int(z["damage_milli"]),
						int(z["poise_milli"]),
						float(z["slow_mult"]),
						zc
					)

	# 4. Step Physical Projectiles (Time-Slow dilation + Barrier Block/Reflect + Combatant Hit!)
	for p in _projectiles:
		if not bool(p["active"]):
			continue
		p["ttl"] = float(p["ttl"]) - delta
		var pn: Node3D = p["node"]
		if float(p["ttl"]) <= 0.0:
			p["active"] = false
			pn.visible = false
			continue

		var pos: Vector3 = pn.global_position
		var vel: Vector3 = p["vel"] as Vector3
		var p_team: String = String(p["team_id"])
		var slow_m: float = get_movement_slow_multiplier_at(pos, p_team)

		var grav: float = float(p["gravity"])
		if grav > 0.0:
			vel.y -= grav * delta * slow_m
		pos += vel * (delta * slow_m)
		if pos.y < 0.24:
			pos.y = 0.24
			if int(p["bounces_left"]) > 0:
				p["bounces_left"] = int(p["bounces_left"]) - 1
				vel.y = absf(vel.y) * 0.58
			else:
				vel.y = 0.0
		p["vel"] = vel
		pn.global_position = pos
		if Vector2(vel.x, vel.z).length_squared() > 0.01:
			pn.rotation.y = atan2(vel.x, vel.z)
		if grav > 0.0:
			pn.rotation.x += delta * 7.5

		# A. Check Physical Barrier Interception / Deflection!
		var consumed_by_barrier: bool = false
		for b in _barriers:
			if not bool(b["active"]):
				continue
			if String(b["team_id"]) == p_team:
				continue
			var bc: Vector3 = b["center"] as Vector3
			var bnrm: Vector3 = b["normal"] as Vector3
			var rel: Vector3 = pos - bc
			var dist_plane: float = absf(rel.x * bnrm.x + rel.z * bnrm.z)
			var tangent := Vector3(-bnrm.z, 0.0, bnrm.x)
			var dist_side: float = absf(rel.x * tangent.x + rel.z * tangent.z)
			if dist_plane <= 0.65 and dist_side <= float(b["half_width"]) + 0.35:
				var is_refl: bool = bool(b["is_reflector"])
				projectile_blocked.emit(String(b["owner_id"]), String(p["owner_id"]), String(p["channel"]), pos, is_refl)
				if is_refl:
					p["owner_id"] = String(b["owner_id"])
					p["team_id"] = String(b["team_id"])
					p["vel"] = Vector3(-vel.x * 1.35, maxf(vel.y, 1.2), -vel.z * 1.35)
					p["damage_milli"] = int(round(float(p["damage_milli"]) * 1.25))
					p["reflected"] = true
					p["ttl"] = maxf(float(p["ttl"]), 1.2)
					(p["hit_ids"] as Dictionary).clear()
					p_team = String(p["team_id"])
				else:
					p["active"] = false
					pn.visible = false
					consumed_by_barrier = true
				break
		if consumed_by_barrier:
			continue

		# B. Check Opposing Combatant Collisions!
		var hit_ids: Dictionary = p["hit_ids"]
		for c in combatants:
			var cn: Node3D = c.get("node", null)
			if cn == null or not is_instance_valid(cn) or not cn.visible:
				continue
			if String(c.get("team_id", "")) == p_team:
				continue
			var cid: String = String(c.get("id", str(cn.get_instance_id())))
			if hit_ids.has(cid):
				continue
			var c_rad: float = float(c.get("radius", 0.65))
			var d_xz: float = Vector2(cn.global_position.x - pos.x, cn.global_position.z - pos.z).length()
			if d_xz <= c_rad + float(p["radius"]):
				hit_ids[cid] = true
				if try_absorb_incoming_hit(cid, String(p["channel"])):
					p["active"] = false
					pn.visible = false
					break
				projectile_hit_target.emit(
					String(p["owner_id"]),
					cn,
					int(p["damage_milli"]),
					int(p["poise_milli"]),
					String(p["channel"]),
					pos,
					bool(p["reflected"])
				)
				p["pierce_left"] = int(p["pierce_left"]) - 1
				if int(p["pierce_left"]) <= 0:
					p["active"] = false
					pn.visible = false
					break


# =============================================================================
# One-Time Sculpted ArrayMesh Pool Allocation (0 Raw Godot Primitives!)
# =============================================================================

func _init_pools() -> void:
	if _pools_ready:
		return
	_pools_ready = true

	var bolt_mesh := _build_sculpted_bolt_mesh()
	var disc_mesh := _build_disc_mesh(1.0, 28)
	var rim_mesh := _build_annulus_mesh(0.88, 1.0, 28)
	var shield_mesh := _build_curved_barrier_mesh()

	for i in range(MAX_PROJECTILES):
		var root_n := Node3D.new()
		root_n.name = "SpatialProj_%02d" % i
		root_n.visible = false
		add_child(root_n)
		var mat := _make_cel_mat(1, Color("#FF6B35"), 0.40, Vector2(0.8, -3.2))
		var ink_mat := _make_cel_mat(0, Color("#FF6B35"), 0.40, Vector2(-0.6, -2.8))
		var mi := MeshInstance3D.new()
		mi.mesh = bolt_mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root_n.add_child(mi)
		var mi_ink := MeshInstance3D.new()
		mi_ink.mesh = bolt_mesh
		mi_ink.material_override = ink_mat
		mi_ink.scale = Vector3(1.24, 1.24, 1.18)
		mi_ink.position.z = -0.06
		mi_ink.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root_n.add_child(mi_ink)
		_projectiles.append({
			"node": root_n, "mat": mat, "ink_mat": ink_mat, "active": false,
			"owner_id": "", "team_id": "", "channel": "Kinetic",
			"vel": Vector3.ZERO, "gravity": 0.0, "bounces_left": 0,
			"damage_milli": 0, "poise_milli": 0, "pierce_left": 1,
			"hit_ids": {}, "reflected": false, "ttl": 0.0, "radius": 0.48,
		})

	for i in range(MAX_FIELD_ZONES):
		var z_root := Node3D.new()
		z_root.name = "SpatialZone_%02d" % i
		z_root.visible = false
		add_child(z_root)
		var d_mat := _make_cel_mat(3, Color("#FF6428"), 0.55, Vector2(0.6, -0.8))
		var r_mat := _make_cel_mat(2, Color("#FF6428"), 0.35, Vector2(1.4, -0.6))
		var d_mi := MeshInstance3D.new()
		d_mi.mesh = disc_mesh
		d_mi.material_override = d_mat
		d_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		z_root.add_child(d_mi)
		var r_mi := MeshInstance3D.new()
		r_mi.mesh = rim_mesh
		r_mi.position.y = 0.02
		r_mi.material_override = r_mat
		r_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		z_root.add_child(r_mi)
		_zones.append({
			"node": z_root, "disc_mat": d_mat, "rim_mat": r_mat, "active": false,
			"owner_id": "", "team_id": "", "center": Vector3.ZERO, "radius": 2.5,
			"channel": "Kinetic", "zone_kind": "thermal_scorch",
			"damage_milli": 0, "poise_milli": 0, "slow_mult": 1.0,
			"tick_cd": 0.5, "ttl": 0.0, "max_ttl": 5.0,
		})

	for i in range(MAX_BARRIERS):
		var b_root := Node3D.new()
		b_root.name = "SpatialBarrier_%02d" % i
		b_root.visible = false
		add_child(b_root)
		var b_mat := _make_cel_mat(3, Color("#18E4FF"), 0.85, Vector2(0.5, -1.6))
		var b_ink_mat := _make_cel_mat(0, Color("#18E4FF"), 0.85, Vector2(-0.4, -1.3))
		var b_mi := MeshInstance3D.new()
		b_mi.mesh = shield_mesh
		b_mi.material_override = b_mat
		b_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		b_root.add_child(b_mi)
		var b_ink := MeshInstance3D.new()
		b_ink.mesh = shield_mesh
		b_ink.material_override = b_ink_mat
		b_ink.scale = Vector3(1.06, 1.07, 1.0)
		b_ink.position.z = -0.04
		b_ink.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		b_root.add_child(b_ink)
		_barriers.append({
			"node": b_root, "mat": b_mat, "ink_mat": b_ink_mat, "active": false,
			"owner_id": "", "team_id": "", "center": Vector3.ZERO,
			"normal": Vector3.FORWARD, "half_width": 1.4,
			"channel": "Optical", "is_reflector": false, "ttl": 0.0, "max_ttl": 4.0,
		})


static func _infer_zone_kind(channel: String, primitives: Array[String]) -> String:
	if primitives.has("StateShift") or channel == "Optical":
		return "time_slow"
	match channel:
		"Thermal":
			return "thermal_scorch"
		"Fluid":
			return "conductive_puddle"
		"Electric":
			return "surge_grid"
		"Acoustic":
			return "acoustic_chord"
		_:
			return "sanctuary_traction"


static func _channel_color(ch: String) -> Color:
	match ch:
		"Thermal": return Color("#FF6B35")
		"Electric": return Color("#3CE8FF")
		"Fluid": return Color("#2FB8FF")
		"Acoustic": return Color("#F5CA54")
		"Optical": return Color("#9CA8FF")
		_: return Color("#E89B4C")


static func _zone_color(z_kind: String, ch: String) -> Color:
	match z_kind:
		"time_slow": return Color("#8CB4FF")
		"thermal_scorch": return Color("#FF6428")
		"conductive_puddle": return Color("#2CA6F0")
		"surge_grid": return Color("#42F0FF")
		"acoustic_chord": return Color("#F7C948")
		_: return _channel_color(ch)


static func _build_sculpted_bolt_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip_f := Vector3(0.0, 0.0, 0.42)
	var tip_b := Vector3(0.0, 0.0, -0.32)
	var ring: Array[Vector3] = [
		Vector3(0.20, 0.0, 0.0),
		Vector3(0.0, 0.16, 0.0),
		Vector3(-0.20, 0.0, 0.0),
		Vector3(0.0, -0.16, 0.0),
	]
	for i in range(4):
		var u0: float = float(i) / 4.0
		var u1: float = float(i + 1) / 4.0
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(tip_f)
		st.set_uv(Vector2(u1, 0.5)); st.add_vertex(b)
		st.set_uv(Vector2(u0, 0.5)); st.add_vertex(a)
		st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(tip_b)
		st.set_uv(Vector2(u0, 0.5)); st.add_vertex(a)
		st.set_uv(Vector2(u1, 0.5)); st.add_vertex(b)
	st.generate_normals()
	return st.commit()


static func _build_disc_mesh(r: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := Vector3.ZERO
	for i in range(segs):
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)
		var a0: float = u0 * TAU
		var a1: float = u1 * TAU
		st.set_normal(Vector3.UP); st.set_uv(Vector2((u0 + u1) * 0.5, 0.0)); st.add_vertex(c)
		st.set_normal(Vector3.UP); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(Vector3(cos(a1) * r, 0.0, sin(a1) * r))
		st.set_normal(Vector3.UP); st.set_uv(Vector2(u0, 1.0)); st.add_vertex(Vector3(cos(a0) * r, 0.0, sin(a0) * r))
	return st.commit()


static func _build_annulus_mesh(r_in: float, r_out: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)
		var a0: float = u0 * TAU
		var a1: float = u1 * TAU
		var p0 := Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
		var p1 := Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
		var p2 := Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out)
		var p3 := Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
		st.set_normal(Vector3.UP); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(p0)
		st.set_normal(Vector3.UP); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(p2)
		st.set_normal(Vector3.UP); st.set_uv(Vector2(u1, 0.0)); st.add_vertex(p1)
		st.set_normal(Vector3.UP); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(p0)
		st.set_normal(Vector3.UP); st.set_uv(Vector2(u0, 1.0)); st.add_vertex(p3)
		st.set_normal(Vector3.UP); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(p2)
	return st.commit()


static func _build_curved_barrier_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 12
	for i in range(segs):
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)
		var t0: float = lerpf(-1.0, 1.0, u0)
		var t1: float = lerpf(-1.0, 1.0, u1)
		var z0: float = -0.26 * t0 * t0
		var z1: float = -0.26 * t1 * t1
		var b0 := Vector3(t0, 0.0, z0)
		var b1 := Vector3(t1, 0.0, z1)
		var u0v := Vector3(t0, 1.0, z0)
		var u1v := Vector3(t1, 1.0, z1)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(b0)
		st.set_uv(Vector2(u1, 0.0)); st.add_vertex(b1)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(u1v)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(b0)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(u1v)
		st.set_uv(Vector2(u0, 1.0)); st.add_vertex(u0v)
	st.generate_normals()
	return st.commit()
