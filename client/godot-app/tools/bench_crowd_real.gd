extends SceneTree
## Real SceneTree + Jolt Physics Crowd & Rival Benchmark (Resolves / Gate 2B).
##
## Replaces toy flat-array microbenchmarks by instantiating REAL Godot SceneTree actors:
##   1. Real `PedestrianCrowd` (`Node3D` actors with `MeshInstance3D` limbs, `Array[Dictionary]`
##      state machines, and live `Node3D.position` / `Node3D.rotation.y` writes each tick).
##   2. Real Jolt `CharacterBody3D` actors (`RivalCreatureAI` assembled via Pipeline 3B with
##      Blender 5.2 `.glb` rigs, `AnimationPlayer`, `CapsuleShape3D` colliders, `move_and_slide()`,
##      plus additional Jolt `CharacterBody3D` capsule walkers so EVERY tier exercises real
##      Jolt broadphase + narrowphase collision & sliding against ground + Washington Sq obstacles).
##   3. Periodic Tier A integer `ReactionGraph` ticks every 15 physics frames.
##
## Steps across 180 REAL `_physics_process` frames per tier (16 / 50 / 100 total agents)
## and reports exact per-tick CPU milliseconds (mean, p50, p95, p99, max).
##
## Run headless on Mac:
##   /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/bench_crowd_real.gd

const RG = preload("res://sim_core/reaction_graph.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const PedCrowdCls = preload("res://world/pedestrian_crowd.gd")
const RivalAICls = preload("res://combat/rival_creature_ai.gd")

const TIERS: Array[int] = [16, 50, 100]
const WARMUP_TICKS: int = 10
const MEASURE_TICKS: int = 180

enum Phase { INIT, SETUP_TIER, WARMUP, MEASURE, FINISH }

var _phase: int = Phase.INIT
var _tier_index: int = 0
var _tick_in_phase: int = 0

var _arena: Node3D = null
var _ped_crowd: PedCrowdCls = null
var _rivals: Array[RivalAICls] = []
var _jolt_walkers: Array[CharacterBody3D] = []
var _walker_dirs: Array[Vector3] = []
var _blueprints: Array = []
var _active_props: Array[RG.PropNode] = []

var _samples_total_ms: Array[float] = []
var _samples_ped_ms: Array[float] = []
var _samples_jolt_ms: Array[float] = []
var _samples_rg_ms: Array[float] = []

var _tier_reports: Dictionary = {}
var _bench_start_us: int = 0
var _sim_tick: int = 0


func _initialize() -> void:
	_bench_start_us = Time.get_ticks_usec()
	print("=========================================================================")
	print("Scanmon Real SceneTree + Jolt Physics Crowd Benchmark (P1-3 / Gate 2B)")
	print("=========================================================================")
	print("Godot: %s | Physics: %s | Renderer: %s | OS: %s (%s)" % [
		Engine.get_version_info().get("string", "unknown"),
		ProjectSettings.get_setting("physics/3d/physics_engine", "unknown"),
		ProjectSettings.get_setting("rendering/renderer/rendering_method", "unknown"),
		OS.get_name(),
		OS.get_processor_name(),
	])
	_blueprints = Assembler.load_golden_blueprints()
	if _blueprints.is_empty():
		push_error("Failed to load golden blueprints for bench_crowd_real.gd")
		quit(1)
		return
	_phase = Phase.SETUP_TIER


func _physics_process(delta: float) -> bool:
	match _phase:
		Phase.SETUP_TIER:
			if _tier_index >= TIERS.size():
				_phase = Phase.FINISH
				return false
			_setup_tier(TIERS[_tier_index])
			_tick_in_phase = 0
			_phase = Phase.WARMUP
			return false

		Phase.WARMUP:
			_step_simulation(delta, false)
			_tick_in_phase += 1
			if _tick_in_phase >= WARMUP_TICKS:
				_tick_in_phase = 0
				_samples_total_ms.clear()
				_samples_ped_ms.clear()
				_samples_jolt_ms.clear()
				_samples_rg_ms.clear()
				_phase = Phase.MEASURE
			return false

		Phase.MEASURE:
			_step_simulation(delta, true)
			_tick_in_phase += 1
			if _tick_in_phase >= MEASURE_TICKS:
				_finalize_current_tier()
				_teardown_tier()
				_tier_index += 1
				_phase = Phase.SETUP_TIER if _tier_index < TIERS.size() else Phase.FINISH
			return false

		Phase.FINISH:
			_emit_final_report()
			quit(0)
			return true

	return false


func _setup_tier(total_agents: int) -> void:
	_teardown_tier()

	_arena = Node3D.new()
	_arena.name = "BenchArena_%d" % total_agents
	root.add_child(_arena)

	# 1. Real Jolt StaticBody3D ground plane + Washington Square Arch / planter obstacles
	var ground := StaticBody3D.new()
	ground.name = "GroundBody"
	ground.collision_layer = 1
	ground.collision_mask = 0
	var gshape := CollisionShape3D.new()
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(140.0, 1.0, 140.0)
	gshape.shape = gbox
	gshape.position = Vector3(0.0, -0.5, 0.0)
	ground.add_child(gshape)
	_arena.add_child(ground)

	# Static plaza piers / planters on layer 2 so CharacterBody3D.move_and_slide() resolves real obstacle contacts
	var obstacle_positions: Array[Vector3] = [
		Vector3(-6.0, 1.5, -18.0),
		Vector3(6.0, 1.5, -18.0),
		Vector3(-14.0, 0.8, 4.0),
		Vector3(14.0, 0.8, 4.0),
		Vector3(0.0, 0.7, 12.0),
	]
	for idx in range(obstacle_positions.size()):
		var obs := StaticBody3D.new()
		obs.name = "PlazaObstacle_%d" % idx
		obs.collision_layer = 2
		obs.collision_mask = 0
		var oshape := CollisionShape3D.new()
		var obox := BoxShape3D.new()
		obox.size = Vector3(3.2, 3.0, 3.2)
		oshape.shape = obox
		obs.position = obstacle_positions[idx]
		obs.add_child(oshape)
		_arena.add_child(obs)

	# 2. Agent breakdown for this tier:
	#    - Pipeline 3B RivalCreatureAI (Jolt CharacterBody3D + Blender GLB skeletal rig): 4 / 8 / 12
	#    - Additional Jolt CharacterBody3D capsule walkers calling move_and_slide(): ~35% of remaining
	#    - Real PedestrianCrowd Node3D actors (MeshInstance3D + Array[Dictionary] FSM): remainder
	var rival_count: int = 4 if total_agents <= 16 else (8 if total_agents <= 50 else 12)
	var jolt_walker_count: int = int(floor(float(total_agents - rival_count) * 0.35))
	var ped_count: int = total_agents - rival_count - jolt_walker_count

	# Mount real PedestrianCrowd in SceneTree (P1-F: ignore_m1_cap=true so 50 & 100 tiers are unclamped!)
	_ped_crowd = PedCrowdCls.new()
	_ped_crowd.name = "PedestrianCrowd"
	_arena.add_child(_ped_crowd)
	_ped_crowd.spawn_crowd(ped_count, Vector3.ZERO, true)

	# Mount real Pipeline 3B RivalCreatureAI CharacterBody3D actors in SceneTree
	_rivals.clear()
	for i in range(rival_count):
		var rival := RivalAICls.new()
		rival.name = "RivalAI_%02d" % i
		_arena.add_child(rival)
		var ang: float = (float(i) / float(maxi(rival_count, 1))) * TAU
		var rad: float = 9.5 + float(i % 3) * 3.5
		var spawn_pos := Vector3(cos(ang) * rad, 0.05, sin(ang) * rad)
		var bp: Dictionary = _blueprints[i % _blueprints.size()]
		rival.initialize(bp, spawn_pos)
		_rivals.append(rival)

	# Mount additional Jolt CharacterBody3D capsule bodies calling move_and_slide()
	_jolt_walkers.clear()
	_walker_dirs.clear()
	var shared_cap := CapsuleShape3D.new()
	shared_cap.radius = 0.28
	shared_cap.height = 1.65
	var shared_mesh := CapsuleMesh.new()
	shared_mesh.radius = 0.28
	shared_mesh.height = 1.65
	shared_mesh.radial_segments = 8
	shared_mesh.rings = 4

	for i in range(jolt_walker_count):
		var body := CharacterBody3D.new()
		body.name = "JoltWalker_%02d" % i
		body.collision_layer = 4
		body.collision_mask = 1 | 2 | 4 | 8

		var col := CollisionShape3D.new()
		col.shape = shared_cap
		col.position = Vector3(0.0, 0.85, 0.0)
		body.add_child(col)

		var mi := MeshInstance3D.new()
		mi.mesh = shared_mesh
		mi.position = Vector3(0.0, 0.85, 0.0)
		body.add_child(mi)

		var ang: float = (float(i) / float(maxi(jolt_walker_count, 1))) * TAU + 0.31
		var rad: float = 15.0 + float(i % 4) * 3.8
		body.position = Vector3(cos(ang) * rad, 0.05, sin(ang) * rad)
		_arena.add_child(body)
		_jolt_walkers.append(body)
		_walker_dirs.append(Vector3(-sin(ang), 0.0, cos(ang)).normalized())

	# 3. Deterministic Tier A Reaction Graph prop set (39 props matching Wash Sq arena)
	_active_props.clear()
	for i in range(16):
		_active_props.append(RG.PropNode.new(
			"hyd_%02d" % i, (i % 4) * 3500, (i / 4) * 3500, 350,
			RG.MAT_PRESSURIZED_WATER | RG.MAT_FERROUS
		))
	for i in range(16):
		_active_props.append(RG.PropNode.new(
			"lamp_%02d" % i, (i % 4) * 3500 + 1800, (i / 4) * 3500 + 1200, 350,
			RG.MAT_FERROUS
		))
	for i in range(7):
		_active_props.append(RG.PropNode.new(
			"planter_%02d" % i, i * 2800, 2200, 600,
			RG.MAT_BRITTLE | RG.MAT_MOVABLE_PROP
		))


func _step_simulation(delta: float, record: bool) -> void:
	var dt: float = delta if delta > 0.0001 else (1.0 / 60.0)
	_sim_tick += 1

	var combat_origin := Vector3(sin(float(_sim_tick) * 0.04) * 6.5, 0.0, cos(float(_sim_tick) * 0.04) * 6.5)
	var combat_active: bool = (_sim_tick % 120) < 85

	var t_total_0: int = Time.get_ticks_usec()

	# 1. Real PedestrianCrowd SceneTree Node3D step
	var t_ped_0: int = Time.get_ticks_usec()
	if _ped_crowd != null:
		_ped_crowd.step_crowd(dt, combat_origin, combat_active)
	var ped_ms: float = float(Time.get_ticks_usec() - t_ped_0) / 1000.0

	# 2. Real Jolt CharacterBody3D RivalCreatureAI + Jolt walkers move_and_slide() + RigDriver procedural step
	var t_jolt_0: int = Time.get_ticks_usec()
	for r in _rivals:
		r.step_ai(dt, combat_origin)
		if r.rig_driver != null:
			r.rig_driver.step_procedural(dt)

	for i in range(_jolt_walkers.size()):
		var walker: CharacterBody3D = _jolt_walkers[i]
		var to_combat: Vector3 = walker.global_position - combat_origin
		to_combat.y = 0.0
		var dist: float = to_combat.length()
		var desired: Vector3 = _walker_dirs[i] * 2.1
		if combat_active and dist < 12.0 and dist > 0.05:
			desired = to_combat.normalized() * 4.2
		elif walker.global_position.length() > 36.0:
			desired = (-walker.global_position).normalized() * 2.4
			desired.y = 0.0
			_walker_dirs[i] = desired.normalized()

		walker.velocity.x = lerpf(walker.velocity.x, desired.x, clampf(dt * 6.0, 0.0, 1.0))
		walker.velocity.z = lerpf(walker.velocity.z, desired.z, clampf(dt * 6.0, 0.0, 1.0))
		if not walker.is_on_floor():
			walker.velocity.y -= 18.0 * dt
		else:
			walker.velocity.y = 0.0
		walker.move_and_slide()
		if walker.is_on_wall():
			_walker_dirs[i] = _walker_dirs[i].rotated(Vector3.UP, 1.15).normalized()
	var jolt_ms: float = float(Time.get_ticks_usec() - t_jolt_0) / 1000.0

	# 3. Tier A integer Reaction Graph tick every 15 physics frames
	var t_rg_0: int = Time.get_ticks_usec()
	if _sim_tick % 15 == 0:
		var stims: Array[RG.ReactionStimulus] = [
			RG.ReactionStimulus.new("lamp_%02d" % ((_sim_tick / 15) % 16), "Electric", 3000, 0)
		]
		var rres := RG.resolve_reaction_tick(_active_props, stims, _sim_tick + 100)
		_active_props = rres.props_after
	elif _sim_tick % 10 == 0:
		_active_props = RG.step_prop_ttls(_active_props, 10)
	var rg_ms: float = float(Time.get_ticks_usec() - t_rg_0) / 1000.0

	var total_ms: float = float(Time.get_ticks_usec() - t_total_0) / 1000.0

	if record:
		_samples_total_ms.append(total_ms)
		_samples_ped_ms.append(ped_ms)
		_samples_jolt_ms.append(jolt_ms)
		_samples_rg_ms.append(rg_ms)


func _finalize_current_tier() -> void:
	var total_agents: int = TIERS[_tier_index]
	var ped_count: int = _ped_crowd.agents.size() if _ped_crowd != null else 0
	var rival_count: int = _rivals.size()
	var walker_count: int = _jolt_walkers.size()
	var actual_total: int = ped_count + rival_count + walker_count
	if actual_total != total_agents:
		push_error("bench_crowd_real: Requested %d agents but spawned %d!" % [total_agents, actual_total])
		quit(1)
		return
	var jolt_body_count: int = rival_count + walker_count

	var total_stats := _compute_stats(_samples_total_ms)
	var ped_stats := _compute_stats(_samples_ped_ms)
	var jolt_stats := _compute_stats(_samples_jolt_ms)
	var rg_stats := _compute_stats(_samples_rg_ms)

	var tier_entry: Dictionary = {
		"total_agents": total_agents,
		"pedestrian_node3d_count": ped_count,
		"rival_creature_ai_count": rival_count,
		"jolt_walker_body_count": walker_count,
		"total_jolt_character_bodies": jolt_body_count,
		"ticks_measured": _samples_total_ms.size(),
		"total_tick_ms": total_stats,
		"pedestrian_crowd_ms": ped_stats,
		"jolt_and_rivals_ms": jolt_stats,
		"reaction_graph_ms": rg_stats,
	}
	_tier_reports["agents_%d" % total_agents] = tier_entry

	print("  Agents=%3d (PedNode3D=%2d + Rival3B=%2d + JoltCapsule=%2d) | mean=%.4f ms | p50=%.4f ms | p95=%.4f ms | p99=%.4f ms | max=%.4f ms  [ped=%.4f, jolt+rivals=%.4f]" % [
		total_agents,
		ped_count,
		rival_count,
		walker_count,
		total_stats["mean_ms"],
		total_stats["p50_ms"],
		total_stats["p95_ms"],
		total_stats["p99_ms"],
		total_stats["max_ms"],
		ped_stats["mean_ms"],
		jolt_stats["mean_ms"],
	])


func _teardown_tier() -> void:
	_rivals.clear()
	_jolt_walkers.clear()
	_walker_dirs.clear()
	_ped_crowd = null
	if _arena != null and is_instance_valid(_arena):
		root.remove_child(_arena)
		_arena.free()
	_arena = null


func _emit_final_report() -> void:
	var runtime_ms: float = float(Time.get_ticks_usec() - _bench_start_us) / 1000.0
	var report: Dictionary = {
		"schema_version": "scanmon.crowd_real_bench.v1",
		"godot_version": Engine.get_version_info().get("string", "unknown"),
		"physics_engine": ProjectSettings.get_setting("physics/3d/physics_engine", "unknown"),
		"rendering_method": ProjectSettings.get_setting("rendering/renderer/rendering_method", "unknown"),
		"host_os": OS.get_name(),
		"host_processor": OS.get_processor_name(),
		"warmup_ticks": WARMUP_TICKS,
		"measure_ticks": MEASURE_TICKS,
		"total_runtime_ms": snappedf(runtime_ms, 0.01),
		"tiers": _tier_reports,
		"methodology_note": "Real SceneTree Node3D PedestrianCrowd + Pipeline 3B RivalCreatureAI + Jolt CharacterBody3D move_and_slide() stepped over live _physics_process ticks.",
	}

	var out_path := "user://bench_crowd_real_report.json"
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  ") + "\n")
		f.close()

	print("-------------------------------------------------------------------------")
	print("JSON_REPORT_BEGIN")
	print(JSON.stringify(report, "  "))
	print("JSON_REPORT_END")
	print("Real SceneTree + Jolt Crowd Benchmark COMPLETE (%.1f ms)." % runtime_ms)


func _compute_stats(samples: Array[float]) -> Dictionary:
	if samples.is_empty():
		return {"samples": 0, "mean_ms": 0.0, "p50_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "max_ms": 0.0}
	var sorted_s: Array[float] = samples.duplicate()
	sorted_s.sort()
	var total: float = 0.0
	for v in sorted_s:
		total += v
	var n: int = sorted_s.size()
	return {
		"samples": n,
		"mean_ms": snappedf(total / float(n), 0.0001),
		"p50_ms": snappedf(sorted_s[int(floor((n - 1) * 0.50))], 0.0001),
		"p95_ms": snappedf(sorted_s[int(floor((n - 1) * 0.95))], 0.0001),
		"p99_ms": snappedf(sorted_s[int(floor((n - 1) * 0.99))], 0.0001),
		"max_ms": snappedf(sorted_s[n - 1], 0.0001),
	}
