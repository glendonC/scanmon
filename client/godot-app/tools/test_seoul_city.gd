extends SceneTree
## Comprehensive Headless Verification Suite (Godot 4.7.2):
## 1. Seoul - Hongdae Neon Alley & Hanok Courtyard (`SeoulCityBuilder`):
##      - 36..42 convex buildings (0 walkable overlaps, 0 legacy box colliders)
##      - 0 NavMesh edge warnings (`over_shared_edges == 0`, stitched polygons > 0)
##      - 0 raw prop primitives across all interactive props, gingko trees, and orange taxis!
##      - 4 distinct Hongdae storefront signage facades, 6 cruising orange taxis, 56 falling
##        gingko leaves, 12 rigged animated pedestrians receiving (combat_center, combat_active),
##        and Daylight Golden-Hour (`day`) + Hongdae Neon Evening (`twilight`) presets!
##   2. 4-City Switching (`NYC -> Tokyo -> London -> Seoul -> NYC`) via `WorldCitySwitcher`:
##      - 0 inactive-city colliders enabled at EVERY transition across all 4 cities!
##      - Player world bounds update cleanly & `env.glow_enabled == false` reset on sunlit NYC!
## Tokyo polish: 4 distinct LED billboards & Twilight asphalt roughness >= 0.24!
## London polish: honed warm Yorkstone rings Color(0.70, 0.68, 0.64) &
##        4 distinct storefront fascias (THE CROWN SOHO PUB, WARDOUR ST. BOOKS, CHINATOWN TEA HOUSE, SOHO VINYL & BRASS)!
##   3. Live Seoul Hongdae Trainer Duels (`GlobalCityTrainers` + `TrainerDuelController`):
##      - Minjun + Voltcoil (Hongdae Indie Synth Tech near Busking Stage)
##      - Sora + Strumhollow (Acoustic Guitarist near Hanok Pavilion)
##      - Full Telegraph -> Perfect Dodge -> Coherence Break -> 1.5x Stagger -> Victory -> ★ Rematch!
##
## Run via:
##   godot --headless --path client/godot-app --script res://tools/test_seoul_city.gd

const NYCChunkLoaderCls = preload("res://world/nyc_chunk_loader.gd")
const CitySwitcherCls = preload("res://world/world_city_switcher.gd")
const LondonBuilderCls = preload("res://world/london_city_builder.gd")
const SeoulBuilderCls = preload("res://world/seoul_city_builder.gd")
const NPCTrainersCls = preload("res://world/nyc_npc_trainers.gd")
const GlobalTrainersCls = preload("res://world/global_city_trainers.gd")
const TrainerDuelCls = preload("res://combat/trainer_duel_controller.gd")
const PlayerCtrlCls = preload("res://combat/player_controller.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []
var _has_run: bool = false


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		push_error("[FAIL] " + msg)


func _process(_delta: float) -> bool:
	if _has_run:
		return true
	_has_run = true
	_run_all()
	return true


func _run_all() -> void:
	var t0_us: int = Time.get_ticks_usec()
	print("=================================================================")
	print("Seoul Hongdae + 4-City Switching + Test Suite")
	print("=================================================================")

	_test_seoul_city_build_and_atmosphere()
	_test_four_city_switching_and_visual_polish()
	_test_seoul_trainers_and_live_duels()

	var elapsed_ms: float = float(Time.get_ticks_usec() - t0_us) / 1000.0
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _total, elapsed_ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for fl in _failures:
			print("  - ", fl)
		quit(1)


# ---------------------------------------------------------------------------
# Helpers: Primitive & Collider Audits
# ---------------------------------------------------------------------------

static func _is_raw_primitive_mesh(m: Mesh) -> bool:
	return (
		m is BoxMesh
		or m is SphereMesh
		or m is CylinderMesh
		or m is CapsuleMesh
		or m is PrismMesh
		or m is TorusMesh
		or m is PlaneMesh
	)


static func _audit_meshes(node: Node) -> Dictionary:
	var total_meshes: int = 0
	var raw_primitives: int = 0
	var array_meshes: int = 0
	var total_verts: int = 0
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				total_meshes += 1
				if _is_raw_primitive_mesh(mi.mesh):
					raw_primitives += 1
				elif mi.mesh is ArrayMesh:
					array_meshes += 1
					var am := mi.mesh as ArrayMesh
					for si in range(am.get_surface_count()):
						var arrays := am.surface_get_arrays(si)
						if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
							total_verts += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		for ch in cur.get_children():
			stack.append(ch)
	return {
		"total_meshes": total_meshes,
		"raw_primitives": raw_primitives,
		"array_meshes": array_meshes,
		"total_verts": total_verts,
	}


# ---------------------------------------------------------------------------
# 1. Seoul Hongdae Build, Zero NavMesh Edge Warnings & Zero Raw Prop Primitives
# ---------------------------------------------------------------------------

func _test_seoul_city_build_and_atmosphere() -> void:
	print("\n[1/3] Testing SeoulCityBuilder (Hongdae Neon Alley & Hanok Courtyard)...")

	var stage := Node3D.new()
	stage.name = "SeoulStandaloneStage"
	root.add_child(stage)

	var world_env := WorldEnvironment.new()
	world_env.environment = Environment.new()
	stage.add_child(world_env)

	var sun := DirectionalLight3D.new()
	stage.add_child(sun)

	var seoul := SeoulBuilderCls.new()
	seoul.name = "SeoulCityBuilder"
	stage.add_child(seoul)

	_assert(seoul.auto_step_world == false, "SeoulCityBuilder defaults to auto_step_world == false (P1-7 single-stepped)")

	var summary := seoul.build_seoul_world()
	_assert(not summary.is_empty(), "SeoulCityBuilder.build_seoul_world() succeeded")
	_assert(String(summary.get("city_id", "")) == "seoul_hongdae", "city_id == 'seoul_hongdae'")
	_assert(String(summary.get("license_mode", "")) == "CURATED_GLOBAL_CITY_PILOT", "Honest license_mode == CURATED_GLOBAL_CITY_PILOT")

	var bldg_count: int = int(summary.get("buildings_count", 0))
	_assert(bldg_count >= 36 and bldg_count <= 42, "Seoul built 36..42 convex buildings (got %d)" % bldg_count)
	_assert(int(summary.get("exact_convex_colliders", 0)) == bldg_count, "All %d Seoul buildings use exact ConvexPolygonShape3D colliders" % bldg_count)
	_assert(int(summary.get("walkable_collider_overlaps", -1)) == 0, "Seoul has 0 walkable collider overlaps (got %d)" % int(summary.get("walkable_collider_overlaps", -1)))

	var props_count: int = int(summary.get("interactive_props_count", 0))
	var gingko_count: int = int(summary.get("gingko_trees_count", 0))
	_assert(props_count >= 30, "Seoul spawned >= 30 interactive Tier-A props (got %d)" % props_count)
	_assert(gingko_count >= 16, "Seoul spawned >= 16 golden-amber autumn gingko trees (got %d)" % gingko_count)
	_assert(int(summary.get("distinct_storefront_signs", 0)) == 4, "Seoul mounted all 4 distinct Hongdae café/record/studio signage facades")
	_assert(int(summary.get("taxis_spawned", 0)) == 6, "Seoul spawned 6 cruising Haechi orange taxis")
	_assert(int(summary.get("pedestrians_spawned", 0)) == 12, "Seoul spawned 12 rigged animated pedestrians")
	_assert(int(summary.get("gingko_leaves_count", 0)) >= 40, "Seoul pre-allocated falling gingko leaves MultiMesh")

	# NavMesh edge integrity check: 0 over-shared edges -> 0 Godot NavigationRegion3D edge warnings!
	_assert(int(summary.get("nav_polygons_built", 0)) > 100, "Seoul built > 100 stitched NavMesh polygons (got %d)" % int(summary.get("nav_polygons_built", 0)))
	_assert(int(summary.get("nav_stitched_edges", 0)) > 100, "Seoul NavMesh has stitched internal edges")
	_assert(int(summary.get("nav_over_shared_edges", -1)) == 0, "Seoul NavMesh has 0 edge merge warnings (over_shared_edges == 0)")

	# Zero raw prop primitives audit across ALL interactive props, taxis, string lights & whole Seoul world!
	var props_node := seoul.seoul_root.get_node_or_null("InteractiveSeoulProps")
	_assert(props_node != null, "InteractiveSeoulProps container mounted")
	var props_audit := _audit_meshes(props_node)
	_assert(int(props_audit["raw_primitives"]) == 0, "InteractiveSeoulProps has 0 raw prop primitives (got %d)" % int(props_audit["raw_primitives"]))
	_assert(int(props_audit["array_meshes"]) >= props_count, "Every interactive Seoul prop mounts sculpted GLB ArrayMesh geometry")

	var full_seoul_audit := _audit_meshes(seoul.seoul_root)
	_assert(int(full_seoul_audit["raw_primitives"]) == 0, "Entire SeoulWorldRoot has 0 raw primitives (got %d)" % int(full_seoul_audit["raw_primitives"]))

	# Verify spawn point is strictly unblocked
	var sp := seoul.get_spawn_point()
	_assert(not seoul.is_point_blocked(Vector2(sp.x, sp.z), 0.45), "Seoul spawn point (%.1f, %.1f) is completely clear of buildings & props" % [sp.x, sp.z])

	# Test Daylight Golden-Hour (`day`) & Vibrant Hongdae Neon Evening (`twilight`) presets
	var day_res := seoul.apply_lighting("day", world_env, sun)
	_assert(String(day_res.get("preset", "")) == "day" and int(day_res.get("active_lights", -1)) == 0, "Seoul Daylight Golden-Hour applies cleanly with 0 evening point lights")

	var twi_res := seoul.apply_lighting("twilight", world_env, sun)
	_assert(String(twi_res.get("preset", "")) == "twilight" and int(twi_res.get("active_lights", 0)) == 6, "Seoul Hongdae Neon Evening ignites all 6 evening accent pools")
	_assert(float(twi_res.get("asphalt_roughness", 0.0)) >= 0.68, "Seoul evening asphalt roughness stays sparkle-free (>= 0.68 mult)")

	# Step animation (taxis cruise, gingko leaves fall, pedestrians react to live combat_center!)
	var taxi0_pos0: Vector3 = (seoul._taxis[0]["node"] as Node3D).position
	var leaf0_pos0: Vector3 = seoul._leaf_states[0]["pos"] as Vector3
	for _k in range(15):
		seoul.step_world(1.0 / 30.0, _k, sp, Vector3(0.0, 0.0, 2.0), true)
	var taxi0_pos1: Vector3 = (seoul._taxis[0]["node"] as Node3D).position
	var leaf0_pos1: Vector3 = seoul._leaf_states[0]["pos"] as Vector3
	_assert(taxi0_pos0.distance_to(taxi0_pos1) > 1.0, "Seoul orange taxis cruise smoothly during step_world()")
	_assert(leaf0_pos0.distance_to(leaf0_pos1) > 0.1, "Seoul falling gingko leaves drift smoothly during step_world()")

	# Recursive physics disable check (P0-2)
	var enabled_on: int = CitySwitcherCls.count_enabled_collision_shapes(seoul.seoul_root)
	_assert(enabled_on >= bldg_count, "Seoul active physics has >= %d enabled CollisionShape3Ds (got %d)" % [bldg_count, enabled_on])
	seoul.set_seoul_physics_active(false)
	var enabled_off: int = CitySwitcherCls.count_enabled_collision_shapes(seoul.seoul_root)
	_assert(enabled_off == 0 and not seoul.visible, "set_seoul_physics_active(false) disables ALL %d Seoul CollisionShape3Ds" % enabled_on)

	print("  PASS Seoul Hongdae: %d buildings | %d props + %d gingko | 0 NavMesh warnings | 0 raw primitives | %d colliders cleanly isolated!" % [
		bldg_count, props_count, gingko_count, enabled_on
	])

	root.remove_child(stage)
	stage.free()


# ---------------------------------------------------------------------------
# 2. 4-City Switching (NYC -> Tokyo -> London -> Seoul -> NYC) & Polish
# ---------------------------------------------------------------------------

func _test_four_city_switching_and_visual_polish() -> void:
	print("\n[2/3] Testing 4-City Switching Collider Isolation & Polish...")

	var stage := Node3D.new()
	stage.name = "FourCitySwitchStage"
	root.add_child(stage)

	var world_env := WorldEnvironment.new()
	world_env.environment = Environment.new()
	stage.add_child(world_env)

	var sun := DirectionalLight3D.new()
	stage.add_child(sun)

	var nyc := NYCChunkLoaderCls.new()
	nyc.name = "NYCChunkLoader"
	stage.add_child(nyc)
	nyc.load_chunk("res://assets/world/nyc_wash_sq_0_0.world_chunk.v1.json")

	var switcher := CitySwitcherCls.new()
	switcher.name = "WorldCitySwitcher"
	stage.add_child(switcher)

	var player := PlayerCtrlCls.new()
	player.name = "SwitchTestPlayer"
	stage.add_child(player)
	player.initialize(Assembler.load_golden_blueprints(), {})

	var cities := switcher.get_available_cities()
	_assert(cities.size() >= 4, "WorldCitySwitcher lists at least the 4 flagship global cities (got %d)" % cities.size())
	var city_ids: Array[String] = []
	for c in cities:
		city_ids.append(String(c.get("city_id", "")))
	_assert(
		city_ids.has(CitySwitcherCls.CITY_NYC)
		and city_ids.has(CitySwitcherCls.CITY_TOKYO)
		and city_ids.has(CitySwitcherCls.CITY_LONDON)
		and city_ids.has(CitySwitcherCls.CITY_SEOUL),
		"All 4 cities registered: NYC, Tokyo, London, Seoul"
	)

	var ctx: Dictionary = {
		"nyc_loader": nyc,
		"player": player,
		"world_env": world_env,
		"sun": sun,
		"time_of_day": "twilight",
	}

	var transitions: Array[Dictionary] = [
		{"city": CitySwitcherCls.CITY_TOKYO,  "tod": "twilight", "label": "NYC -> Tokyo"},
		{"city": CitySwitcherCls.CITY_LONDON, "tod": "noon",     "label": "Tokyo -> London"},
		{"city": CitySwitcherCls.CITY_SEOUL,  "tod": "twilight", "label": "London -> Seoul"},
		{"city": CitySwitcherCls.CITY_NYC,    "tod": "noon",     "label": "Seoul -> NYC"},
	]

	for tr in transitions:
		var target: String = String(tr["city"])
		var label: String = String(tr["label"])
		ctx["time_of_day"] = String(tr["tod"])
		var res := switcher.switch_city(target, ctx)
		_assert(String(res.get("city_id", "")) == target, "[%s] Active city == '%s'" % [label, target])

		var c_nyc: int = CitySwitcherCls.count_enabled_collision_shapes(nyc)
		var c_tokyo: int = CitySwitcherCls.count_enabled_collision_shapes(switcher.tokyo_world_root)
		var c_london: int = CitySwitcherCls.count_enabled_collision_shapes(switcher.london_builder)
		var c_seoul: int = CitySwitcherCls.count_enabled_collision_shapes(switcher.seoul_builder)

		var inactive_total: int = 0
		var active_count: int = 0
		if target == CitySwitcherCls.CITY_NYC:
			active_count = c_nyc
			inactive_total = c_tokyo + c_london + c_seoul
		elif target == CitySwitcherCls.CITY_TOKYO:
			active_count = c_tokyo
			inactive_total = c_nyc + c_london + c_seoul
		elif target == CitySwitcherCls.CITY_LONDON:
			active_count = c_london
			inactive_total = c_nyc + c_tokyo + c_seoul
		elif target == CitySwitcherCls.CITY_SEOUL:
			active_count = c_seoul
			inactive_total = c_nyc + c_tokyo + c_london

		_assert(active_count > 0, "[%s] Active city has > 0 enabled colliders (got %d)" % [label, active_count])
		_assert(inactive_total == 0, "[%s] ZERO inactive-city colliders enabled across all 3 inactive cities (got %d: nyc=%d tokyo=%d london=%d seoul=%d)" % [
			label, inactive_total, c_nyc, c_tokyo, c_london, c_seoul
		])
		_assert(not switcher.auto_step_ambient, "[%s] WorldCitySwitcher single-stepped (auto_step_ambient == false)" % label)

		# Verify Tokyo polish while in Tokyo Twilight!
		if target == CitySwitcherCls.CITY_TOKYO:
			var t_audit := switcher.get_tokyo_polish_audit()
			_assert(int(t_audit.get("distinct_billboards_used", 0)) == 4,
				" Tokyo uses 4 distinct stylized LED billboards (got %d)" % int(t_audit.get("distinct_billboards_used", 0)))
			_assert(float(t_audit.get("current_min_effective_roughness", 0.0)) >= 0.24,
				" Tokyo Twilight wet-asphalt effective roughness floor >= 0.24 (got %.3f)" % float(t_audit.get("current_min_effective_roughness", 0.0)))

		# Verify London polish while in London!
		if target == CitySwitcherCls.CITY_LONDON:
			var l_audit := switcher.london_builder.get_london_polish_audit()
			var ycol: Color = l_audit.get("yorkstone_ring_color", Color.WHITE) as Color
			_assert(ycol.is_equal_approx(Color(0.70, 0.68, 0.64)),
				" London plaza rings use honed warm Yorkstone Color(0.70, 0.68, 0.64)")
			_assert(int(l_audit.get("distinct_fascias_used", 0)) == 4,
				" London storefront fascias vary across all 4 distinct names (got %d)" % int(l_audit.get("distinct_fascias_used", 0)))

		# Verify sunlit NYC glow reset!
		if target == CitySwitcherCls.CITY_NYC:
			_assert(world_env.environment.glow_enabled == false, "[%s] env.glow_enabled reset to false on return to sunlit NYC" % label)

		print("  PASS [%s] active_colliders=%d | inactive_colliders=0" % [label, active_count])

	root.remove_child(stage)
	stage.free()


# ---------------------------------------------------------------------------
# 3. Live Seoul Hongdae Trainers (Minjun + Voltcoil, Sora + Strumhollow) & Duels
# ---------------------------------------------------------------------------

func _test_seoul_trainers_and_live_duels() -> void:
	print("\n[3/3] Testing Seoul Hongdae Trainers (Minjun + Voltcoil & Sora + Strumhollow) & Full Live Duels...")

	var stage := Node3D.new()
	stage.name = "SeoulDuelStage"
	root.add_child(stage)

	var seoul := SeoulBuilderCls.new()
	seoul.name = "SeoulCityBuilder"
	stage.add_child(seoul)
	seoul.build_seoul_world()

	var golden_bps := Assembler.load_golden_blueprints()
	var wave5_bps := GlobalTrainersCls.load_wave5_discovered_species()
	var discovered_v1 := UIKit.load_discovered_species()
	var all_discovered: Array = []
	for bp in wave5_bps:
		all_discovered.append(bp)
	for bp in discovered_v1:
		all_discovered.append(bp)

	var trainers := GlobalTrainersCls.new()
	trainers.name = "SeoulNPCTrainers"
	stage.add_child(trainers)

	var player := PlayerCtrlCls.new()
	player.name = "SeoulDuelPlayer"
	stage.add_child(player)
	player.initialize(golden_bps, {})

	var duel := TrainerDuelCls.new()
	duel.name = "TrainerDuelController"
	stage.add_child(duel)
	duel.bind_npc_trainers(trainers)

	var spawned: int = trainers.spawn_for_city(
		"seoul_hongdae",
		golden_bps,
		all_discovered,
		seoul.get_obstacle_circles(),
		seoul.get_building_footprints_world()
	)
	_assert(spawned == 2, "Seoul Hongdae spawned exactly 2 Global City Trainers (got %d)" % spawned)
	_assert(trainers.get_active_city_id() == "seoul_hongdae", "GlobalCityTrainers active_city_id == 'seoul_hongdae'")

	var minjun_rec := trainers.get_trainer_by_id("trainer_minjun")
	var sora_rec := trainers.get_trainer_by_id("trainer_sora")
	_assert(not minjun_rec.is_empty() and String(minjun_rec.get("species_name", "")) == "Voltcoil",
		"Minjun paired with Voltcoil (got '%s')" % String(minjun_rec.get("species_name", "")))
	_assert(not sora_rec.is_empty() and String(sora_rec.get("species_name", "")) == "Strumhollow",
		"Sora paired with Strumhollow (got '%s')" % String(sora_rec.get("species_name", "")))

	# Verify rigged 19-bone GLB humans & 0 raw primitives on BOTH Seoul Trainers + Companions!
	for tid in ["trainer_minjun", "trainer_sora"]:
		var tr_d := trainers.get_trainer_by_id(tid)
		_assert(bool(tr_d.get("uses_glb", false)), "%s uses real rigged nyc_pedestrian.glb" % tid)
		var skel: Skeleton3D = tr_d.get("skeleton", null)
		_assert(skel != null and skel.get_bone_count() >= 19, "%s skeleton has >= 19 bones" % tid)
		var tr_audit := _audit_meshes(tr_d.get("trainer_node", null))
		_assert(int(tr_audit["raw_primitives"]) == 0, "%s trainer visual has 0 raw primitives" % tid)
		var comp_node: Node3D = trainers.get_trainer_companion_node(tid)
		_assert(comp_node != null, "%s companion anchor exists" % tid)
		var comp_audit := _audit_meshes(comp_node)
		_assert(int(comp_audit["raw_primitives"]) == 0 and int(comp_audit["array_meshes"]) >= 1,
			"%s companion assembled cleanly with 0 raw primitives" % tid)

	var beacons := trainers.get_live_beacon_telemetry()
	_assert(beacons.size() == 2 and String(beacons[0].get("city_id", "")) == "seoul_hongdae",
		"Seoul get_live_beacon_telemetry() returns 2 seoul_hongdae beacons")

	var minjun_pos0: Vector3 = minjun_rec["pos"] as Vector3
	var sora_pos0: Vector3 = sora_rec["pos"] as Vector3
	var near_minjun := trainers.get_nearest_interactable_trainer(minjun_pos0 + Vector3(1.8, 0.0, 0.0), 8.5)
	_assert(String(near_minjun.get("prompt_text", "")) == "DUEL MINJUN & VOLTCOIL" and String(near_minjun.get("action_key", "")) == "F",
		"Minjun prompt reads 'DUEL MINJUN & VOLTCOIL' with its key apart (got '%s')" % String(near_minjun.get("prompt_text", "")))
	var near_sora := trainers.get_nearest_interactable_trainer(sora_pos0 + Vector3(1.8, 0.0, 0.0), 8.5)
	_assert(String(near_sora.get("prompt_text", "")) == "DUEL SORA & STRUMHOLLOW" and String(near_sora.get("action_key", "")) == "F",
		"Sora prompt reads 'DUEL SORA & STRUMHOLLOW' with its key apart (got '%s')" % String(near_sora.get("prompt_text", "")))

	# Step autonomous patrol & verify grounded feet
	for _k in range(30):
		trainers.step_trainers(1.0 / 30.0, seoul.get_spawn_point())
	var minjun_pos1: Vector3 = trainers.get_trainer_by_id("trainer_minjun")["pos"] as Vector3
	_assert(Vector2(minjun_pos1.x - minjun_pos0.x, minjun_pos1.z - minjun_pos0.z).length() > 0.30,
		"Minjun patrols smoothly near the Hongdae Busking Stage")
	_assert(absf(minjun_pos1.y) < 0.001, "Minjun stays planted at y == 0.0")

	# Run COMPLETE 1v1 Live Duels against BOTH Minjun & Voltcoil AND Sora & Strumhollow!
	_run_full_trainer_duel_check(duel, trainers, player, "trainer_minjun", "Minjun", "Voltcoil", "Seoul Hongdae")
	_run_full_trainer_duel_check(duel, trainers, player, "trainer_sora", "Sora", "Strumhollow", "Seoul Hongdae")

	root.remove_child(stage)
	stage.free()


func _run_full_trainer_duel_check(
	duel: TrainerDuelCls,
	trainers: GlobalTrainersCls,
	player: PlayerCtrlCls,
	trainer_id: String,
	trainer_name: String,
	species_name: String,
	city_label: String
) -> void:
	var tr_rec := trainers.get_trainer_by_id(trainer_id)
	var tr_pos: Vector3 = tr_rec["pos"] as Vector3
	player.global_position = tr_pos + Vector3(3.2, 0.0, 0.0)

	var sig_breaks: Array = []
	var sig_victories: Array = []
	var sig_ended: Array = []
	var sig_telegraphs: Array = []
	var sig_executes: Array = []

	var on_break := func(tid: String, wpos: Vector3): sig_breaks.append({"id": tid, "pos": wpos})
	var on_vic := func(tid: String, tname: String, sname: String, dur_s: float, rank: String):
		sig_victories.append({"id": tid, "trainer": tname, "species": sname, "dur": dur_s, "rank": rank})
	var on_end := func(tid: String, won: bool): sig_ended.append({"id": tid, "won": won})
	var on_tel := func(_o: Vector3, _d: Vector3, pat: String, ch: String, _r: float): sig_telegraphs.append({"pat": pat, "ch": ch})
	var on_exe := func(_o: Vector3, _t: Vector3, ch: String, _dmg: int, _r: float, mv: String): sig_executes.append({"ch": ch, "mv": mv})

	duel.duel_coherence_break.connect(on_break)
	duel.duel_victory.connect(on_vic)
	duel.duel_ended.connect(on_end)
	duel.duel_attack_telegraph.connect(on_tel)
	duel.duel_attack_execute.connect(on_exe)

	var start_res := duel.start_duel(trainer_id, trainers, player.global_position)
	_assert(bool(start_res.get("accepted", false)), "[%s] start_duel('%s') accepted" % [city_label, trainer_id])
	_assert(duel.is_duel_active() and duel.get_active_trainer_id() == trainer_id,
		"[%s] Duel active against %s & %s" % [city_label, trainer_name, species_name])

	var opp_node := duel.get_opponent_node()
	_assert(opp_node != null and opp_node == trainers.get_trainer_companion_node(trainer_id),
		"[%s] get_opponent_node() matches %s's live companion anchor" % [city_label, trainer_name])
	player.set_lock_on_target(opp_node)
	_assert(player.is_locked_on() and player.get_lock_on_target() == opp_node,
		"[%s] PlayerController Lock-On attaches directly to %s's %s" % [city_label, trainer_name, species_name])

	var saw_pd_win: bool = false
	var dt: float = 1.0 / 60.0
	for _step in range(240):
		var op_pos: Vector3 = duel.get_opponent_node().position
		player.global_position = op_pos + Vector3(3.1, 0.0, 0.0)
		duel.step_duel(dt, player.global_position, player)
		trainers.step_trainers(dt, player.global_position)
		if duel.is_in_perfect_dodge_window():
			saw_pd_win = true
		if sig_executes.size() >= 1 and saw_pd_win:
			break

	_assert(sig_telegraphs.size() >= 1 and sig_executes.size() >= 1,
		"[%s] %s telegraphed & executed attack cleanly" % [city_label, species_name])
	_assert(saw_pd_win, "[%s] Perfect Dodge Witch-Time window opened during %s attack" % [city_label, species_name])
	_assert(int(trainers.get_trainer_by_id(trainer_id).get("state", -1)) == NPCTrainersCls.TrainerState.DUEL_SIDELINE,
		"[%s] %s entered DUEL_SIDELINE cheering state" % [city_label, trainer_name])

	duel.record_style_rank("S")
	var hit1 := duel.apply_player_hit(14000, 42000, Vector3(2.0, 0.0, 0.0), "Fluid", [], Color("#38C4FF"))
	_assert(bool(hit1.get("accepted", false)), "[%s] Opening hit landed on %s" % [city_label, species_name])

	var hit2 := duel.apply_player_hit(16000, 56000, Vector3(3.0, 0.0, 0.0), "Acoustic", [], Color("#FFD454"))
	_assert(bool(hit2.get("triggered_break", false)) and duel.is_staggered,
		"[%s] Poise depleted -> Coherence Break STAGGERED on %s!" % [city_label, species_name])
	_assert(sig_breaks.size() == 1, "[%s] duel_coherence_break emitted once for %s" % [city_label, trainer_id])

	var coh_before_stag: int = duel.coherence
	var hit3 := duel.apply_player_hit(20000, 12000, Vector3(4.0, 0.0, 0.0), "Kinetic", [], Color("#FF9640"))
	_assert(int(hit3.get("damage_milli", 0)) == 30000 and duel.coherence == maxi(0, coh_before_stag - 30),
		"[%s] Staggered hit applied exact 1.5x integer bonus (20 -> 30 Coherence)" % city_label)

	var finisher := duel.apply_player_hit(60000, 20000, Vector3(5.0, 0.0, 0.0), "Electric", [], Color("#5CF6FF"))
	_assert(bool(finisher.get("victory", false)), "[%s] Finisher defeated %s & %s!" % [city_label, trainer_name, species_name])
	_assert(not duel.is_duel_active(), "[%s] Duel exited cleanly on victory" % city_label)
	_assert(sig_victories.size() == 1 and String(sig_victories[0]["id"]) == trainer_id and String(sig_victories[0]["species"]) == species_name,
		"[%s] duel_victory emitted cleanly for %s & %s" % [city_label, trainer_name, species_name])
	_assert(sig_ended.size() == 1 and bool(sig_ended[0]["won"]), "[%s] duel_ended emitted with player_won == true" % city_label)

	var after_rec := trainers.get_trainer_by_id(trainer_id)
	var main_lbl: Label3D = after_rec.get("nametag_main", null)
	_assert(main_lbl != null and not main_lbl.visible and bool(after_rec.get("defeated", false)) and String(after_rec.get("tag_status", "")) == "DEFEATED",
		"[%s] Post-victory: defeat is a state on the trainer record (status '%s'), no symbol and no 3D tag" % [city_label, String(after_rec.get("tag_status", ""))])
	var near_after := trainers.get_nearest_interactable_trainer((after_rec["pos"] as Vector3) + Vector3(1.5, 0.0, 0.0), 8.5)
	var expected_rematch := "REMATCH %s & %s" % [trainer_name.to_upper(), species_name.to_upper()]
	_assert(String(near_after.get("prompt_text", "")) == expected_rematch,
		"[%s] Post-victory prompt updates to '%s'" % [city_label, expected_rematch])

	duel.duel_coherence_break.disconnect(on_break)
	duel.duel_victory.disconnect(on_vic)
	duel.duel_ended.disconnect(on_end)
	duel.duel_attack_telegraph.disconnect(on_tel)
	duel.duel_attack_execute.disconnect(on_exe)

	print("  PASS [%s] Full Duel %s & %s -> Telegraph -> Coherence Break -> Victory -> Rematch!" % [city_label, trainer_name, species_name])
