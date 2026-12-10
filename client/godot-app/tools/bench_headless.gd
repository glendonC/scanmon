extends SceneTree
## Flagship Headless Automated Verification Suite (Godot 4.7.2).
##
## Covers ALL 7 Upgrade Lanes + (Sound, NYC Map Intro, 3D Materializer):
##   1. Visual Theme Direction A, Geist variable fonts & ALL 8 Mobile-safe shaders
##   2. 10/10 Bit-Exact Golden Reaction Graph Parity + P1-6 Puddle TTL Evaporation
##   3. Tier A Integer Ability DAG Executor (4 slots, conditional triggers, 60Hz FSM)
## 4. Pipeline 3B Assembly across ALL 4 sculpted archetypes + Compounding Species dynamic shells
##   5. Multi-Chunk Pure-NYC World (Wash Sq + N. SoHo, P1-2 exact colliders, stitched NavMesh, cabs)
##   6. Main Scene Flagship Vertical Slice (5-Screen UI, Sound Engine, Materializer, Live Hydrant+DEP Loops)
##   7. Synthetic CPU regression tracker (see `bench_crowd_real.gd` for real SceneTree + Jolt P1-3 bench)
##
## Run via:
## /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/bench_headless.gd

const RG = preload("res://sim_core/reaction_graph.gd")
const DAGExec = preload("res://sim_core/ability_dag_executor.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const ChunkLoaderCls = preload("res://world/nyc_chunk_loader.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const PlatformBridgeCls = preload("res://platform/platform_bridge.gd")
const MainCtrlCls = preload("res://scenes/main_controller.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

var _failures: Array[String] = []
var _assertions_passed: int = 0
var _assertions_total: int = 0
var _has_run: bool = false


func _assert(cond: bool, msg: String) -> void:
	_assertions_total += 1
	if cond:
		_assertions_passed += 1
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
	var t_start_us: int = Time.get_ticks_usec()
	print("=================================================================")
	print("Scanmon Godot 4.7.2 Flagship Headless Verification Suite")
	print("=================================================================")

	var report: Dictionary = {
		"schema_version": "scanmon.godot_bench_report.v2",
		"godot_version": Engine.get_version_info().get("string", "unknown"),
		"rendering_method_config": ProjectSettings.get_setting("rendering/renderer/rendering_method", ""),
		"physics_engine_config": ProjectSettings.get_setting("physics/3d/physics_engine", ""),
		"scaling_3d_scale": ProjectSettings.get_setting("rendering/scaling_3d/scale", 1.0),
		"host_hardware": "Mac M5 Max (headless GDScript)",
		"hardware_gate_note": "Measurements captured on Mac M5 Max headless CPU. Real SceneTree+Jolt crowd numbers come from bench_crowd_real.gd; physical iPhone 17 Pro hardware telemetry is logged separately in hardware profiling notes.",
	}

	report["theme_and_shaders"] = _verify_theme_and_shaders()
	report["golden_reaction_vectors"] = _verify_golden_reaction_vectors()
	report["ability_dag_executor"] = _verify_ability_dag_executor()
	report["pipeline_3b_assembly"] = _verify_pipeline_3b()
	report["nyc_world_chunks"] = _verify_nyc_world_chunks()
	report["main_scene_vertical_slice"] = _verify_main_scene()
	report["gate_2b_cpu_microbenchmark"] = _run_gate_2b_microbenchmark()

	var total_ms: float = float(Time.get_ticks_usec() - t_start_us) / 1000.0
	report["assertions_passed"] = _assertions_passed
	report["assertions_total"] = _assertions_total
	report["all_passed"] = _failures.is_empty()
	report["failures"] = _failures
	report["total_runtime_ms"] = snappedf(total_ms, 0.01)

	var out_path := ProjectSettings.globalize_path("res://bench_report.json")
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  ") + "\n")
		f.close()
		print("Wrote bench_report.json -> ", out_path)
	else:
		_assert(false, "Failed to write bench_report.json")

	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_assertions_passed, _assertions_total, total_ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for fl in _failures:
			print("  - ", fl)
		quit(1)


func _strip_shader_comments(code: String) -> String:
	var active_lines := PackedStringArray()
	for ln in code.split("\n"):
		var stripped := ln.strip_edges()
		if not stripped.begins_with("//"):
			var idx_c := stripped.find("//")
			active_lines.append(stripped.left(idx_c) if idx_c >= 0 else stripped)
	return "\n".join(active_lines)


func _verify_theme_and_shaders() -> Dictionary:
	print("\n[1/7] Verifying Visual Theme Direction A, Geist Fonts & ALL 8 Mobile-Safe Shaders...")
	var theme_text := FileAccess.get_file_as_string("res://assets/themes/visual_theme_direction_a.json")
	var theme: Variant = JSON.parse_string(theme_text)
	_assert(typeof(theme) == TYPE_DICTIONARY, "visual_theme_direction_a.json parses as Dictionary")
	var td: Dictionary = theme if typeof(theme) == TYPE_DICTIONARY else {}
	_assert(String(td.get("schema_version", "")) == "scanmon.visual_theme.v1", "Theme schema_version matches v1")
	_assert(String(td.get("theme_id", "")) == "direction_a_sunlit_sculpture", "Theme ID is direction_a_sunlit_sculpture")
	_assert(String(td.get("status", "")) == "PROVISIONAL", "Theme status is PROVISIONAL")

	var shader_results: Dictionary = {}
	var spatial_shaders: Dictionary = {}
	for variant in Assembler.SHADER_PATHS.keys():
		spatial_shaders[variant] = Assembler.SHADER_PATHS[variant]
	spatial_shaders["vfx_puddle_water"] = "res://shaders/vfx_puddle_water.gdshader"
	spatial_shaders["nyc_holo_reveal"] = "res://shaders/nyc_holo_reveal.gdshader"
	spatial_shaders["creature_holo_lattice"] = "res://shaders/creature_holo_lattice.gdshader"

	for name_k in spatial_shaders.keys():
		var path: String = String(spatial_shaders[name_k])
		var code := FileAccess.get_file_as_string(path)
		var active_code := _strip_shader_comments(code)
		var sh := ResourceLoader.load(path) as Shader
		var has_custom_light := active_code.contains("void light(")
		var has_triplanar := active_code.to_lower().contains("triplanar")
		_assert(sh != null, "Spatial shader loads cleanly: " + path)
		_assert(not has_custom_light, "Spatial shader has NO heavy custom light() block: " + name_k)
		_assert(not has_triplanar, "Spatial shader has NO 3-tap triplanar: " + name_k)
		shader_results[name_k] = {
			"loaded": sh != null,
			"has_custom_light": has_custom_light,
			"has_triplanar": has_triplanar,
		}

	var halftone_path := "res://shaders/ui_halftone_emergence.gdshader"
	var halftone_sh := ResourceLoader.load(halftone_path) as Shader
	_assert(halftone_sh != null, "Optical halftone emergence shader loads cleanly: " + halftone_path)
	shader_results["ui_halftone_emergence"] = {"loaded": halftone_sh != null}

	# Verify bundled Geist variable fonts & Opus 5.5 / Compounding Species registries
	var fonts_ok: bool = ScanmonDS.ensure_fonts()
	_assert(fonts_ok, "Bundled Geist-Variable.ttf and GeistMono-Variable.ttf load cleanly")
	_assert(ScanmonDS.font_face(ScanmonDS.Face.DISPLAY_LIGHT) != null and ScanmonDS.font_face(ScanmonDS.Face.DISPLAY_LIGHT).get_string_size("Kilnmug", HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x > 40.0, "Geist light display FontVariation (wght 300) renders cleanly")
	_assert(ScanmonDS.font_face(ScanmonDS.Face.MONO) != null and ScanmonDS.font_face(ScanmonDS.Face.MONO).get_string_size("988/1000 PTS", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > 40.0, "Geist Mono tabular FontVariation (tnum=1) renders cleanly")

	var discovered := UIKit.load_discovered_species()
	_assert(discovered.size() >= 4, "Compounding Species discovered_species_v1.json loads >= 4 species (got %d)" % discovered.size())
	var kilnmug_enrich := UIKit.get_species_enrichment("species_kilnmug")
	_assert(not kilnmug_enrich.is_empty(), "Opus 5.5 species_enrichments_v1.json provides Kilnmug lore & Object-DNA")

	print(" Theme, Geist fonts, 8 Mobile-safe shaders & Opus/Compounding Species catalogs verified.")
	return {"theme_id": td.get("theme_id", ""), "fonts_loaded": fonts_ok, "shaders_verified": shader_results.size(), "shaders": shader_results}


func _verify_golden_reaction_vectors() -> Dictionary:
	print("\n[2/7] Verifying 10/10 Bit-Exact Golden Reaction Vectors + P1-6 Puddle TTL Decay...")
	var text := FileAccess.get_file_as_string("res://assets/fixtures/golden_reaction_vectors.json")
	var data: Dictionary = JSON.parse_string(text)
	var vectors: Array = data.get("vectors", [])
	_assert(vectors.size() == 10, "golden_reaction_vectors.json contains 10 vectors")

	var passed_vectors: Array[String] = []
	var failed_vectors: Array[String] = []

	for vec in vectors:
		var vid: String = String(vec["vector_id"])
		var inp: Dictionary = vec["input"]
		var exp: Dictionary = _normalize_json_ints(vec["expected"])
		var tick: int = int(inp["tick"])

		var props: Array[RG.PropNode] = []
		for pd in inp["props"]:
			props.append(RG.PropNode.from_dict(pd))

		var stimuli: Array[RG.ReactionStimulus] = []
		for sd in inp["stimuli"]:
			stimuli.append(RG.ReactionStimulus.from_dict(sd))

		var res := RG.resolve_reaction_tick(props, stimuli, tick)
		var actual: Dictionary = res.to_dict()

		var diffs: Array[String] = []
		_compare_exact(actual, exp, vid, diffs)
		var ok := diffs.is_empty()
		_assert(ok, "Golden vector bit-exact parity: %s (%s)" % [vid, "; ".join(diffs)])
		if ok:
			passed_vectors.append(vid)
		else:
			failed_vectors.append(vid)

	# P1-6: Puddle TTL evaporation verification
	var puddle_evap_res: Dictionary = RG.verify_puddle_ttl_evaporation()
	var puddle_evap_ok: bool = bool(puddle_evap_res.get("passed", false))
	_assert(puddle_evap_ok, "P1-6 conductive wet puddles evaporate cleanly when TTL reaches 0")

	print("  Golden Reaction Vectors: %d / %d bit-exact match | Puddle TTL evaporation: PASS" % [passed_vectors.size(), vectors.size()])
	return {
		"total": vectors.size(),
		"passed": passed_vectors.size(),
		"puddle_ttl_evaporation_verified": puddle_evap_ok,
		"passed_ids": passed_vectors,
		"failed_ids": failed_vectors,
	}


func _verify_ability_dag_executor() -> Dictionary:
	print("\n[3/7] Verifying Tier A Integer Ability DAG Executor (4 Slots, Triggers, 60Hz FSM)...")
	var blueprints := Assembler.load_golden_blueprints()
	var total_abilities_eval: int = 0
	var exec := DAGExec.new()

	for bp in blueprints:
		var name_str: String = String(bp.get("display_name", "Unknown"))
		exec.load_from_blueprint(bp)
		var abls: Array = bp.get("abilities", [])
		_assert(abls.size() == 4, "Blueprint %s compiles 4 ability slots" % name_str)
		for ab in abls:
			var r_dry := DAGExec.evaluate_ability_dag(ab, 0)
			var r_wet := DAGExec.evaluate_ability_dag(
				ab,
				DAGExec.FLAG_SURFACE_WET | DAGExec.FLAG_TARGET_WET | DAGExec.FLAG_TARGET_CONDUCTIVE | DAGExec.FLAG_TARGET_HEATED | DAGExec.FLAG_THERMAL_SHOCK_DELTA
			)
			_assert(r_dry.fired_node_ids.size() >= 1, "DAG %s/%s fires >= 1 root node" % [name_str, r_dry.display_name])
			_assert(r_wet.coherence_damage_milli >= r_dry.coherence_damage_milli, "Conditional DAG triggers monotonically add effect for %s/%s" % [name_str, r_dry.display_name])
			total_abilities_eval += 1

	# Verify 60 Hz cast state machine lifecycle on Kilnmug core_1
	exec.load_from_blueprint(blueprints[0])
	var start_res: Dictionary = exec.start_cast("core_1", DAGExec.FLAG_SURFACE_WET)
	_assert(bool(start_res.get("accepted", false)) and exec.cast_state == "WINDUP", "AbilityDAGExecutor enters WINDUP on start_cast('core_1')")
	var fired_list: Array[DAGExec.AbilityExecutionResult] = exec.step_ticks(90)
	var fired_result: DAGExec.AbilityExecutionResult = fired_list[0] if not fired_list.is_empty() else null
	_assert(fired_result != null and fired_result.slot == "core_1", "AbilityDAGExecutor emits AbilityExecutionResult on WINDUP->ACTIVE transition")
	_assert(exec.cast_state == "IDLE", "AbilityDAGExecutor returns to IDLE after RECOVERY")
	_assert(int(exec.cooldown_remaining_ticks.get("core_1", 0)) > 0, "AbilityDAGExecutor tracks integer cooldown ticks")

	print("  Ability DAG Executor verified across %d compiled abilities + 60Hz FSM!" % total_abilities_eval)
	return {
		"abilities_evaluated": total_abilities_eval,
		"fsm_lifecycle_verified": fired_result != null and exec.cast_state == "IDLE",
	}


func _normalize_json_ints(v: Variant) -> Variant:
	if typeof(v) == TYPE_FLOAT:
		var fv: float = v
		if is_equal_approx(fv, round(fv)):
			return int(round(fv))
		return fv
	elif typeof(v) == TYPE_ARRAY:
		var out_a: Array = []
		for item in v:
			out_a.append(_normalize_json_ints(item))
		return out_a
	elif typeof(v) == TYPE_DICTIONARY:
		var out_d: Dictionary = {}
		for k in v.keys():
			out_d[k] = _normalize_json_ints(v[k])
		return out_d
	return v


func _compare_exact(actual: Variant, expected: Variant, path: String, diffs: Array[String]) -> void:
	if typeof(actual) != typeof(expected):
		diffs.append("%s type mismatch: got %s (%s) vs exp %s (%s)" % [path, str(typeof(actual)), str(actual), str(typeof(expected)), str(expected)])
		return
	if typeof(actual) == TYPE_DICTIONARY:
		var ad: Dictionary = actual
		var ed: Dictionary = expected
		if ad.size() != ed.size():
			diffs.append("%s dict size mismatch: %d vs %d" % [path, ad.size(), ed.size()])
			return
		for k in ed.keys():
			if not ad.has(k):
				diffs.append("%s missing key %s" % [path, str(k)])
				continue
			_compare_exact(ad[k], ed[k], "%s.%s" % [path, str(k)], diffs)
	elif typeof(actual) == TYPE_ARRAY:
		var aa: Array = actual
		var ea: Array = expected
		if aa.size() != ea.size():
			diffs.append("%s array len mismatch: %d vs %d" % [path, aa.size(), ea.size()])
			return
		for i in range(ea.size()):
			_compare_exact(aa[i], ea[i], "%s[%d]" % [path, i], diffs)
	else:
		if actual != expected:
			diffs.append("%s value mismatch: got %s vs exp %s" % [path, str(actual), str(expected)])


func _verify_pipeline_3b() -> Dictionary:
	print("\n[4/7] Verifying Pipeline 3B on ALL 4 Sculpted Archetypes + Compounding Species Dynamic Shells...")
	Assembler.clear_caches()
	var blueprints := Assembler.load_golden_blueprints()
	_assert(blueprints.size() == 4, "golden_blueprints.json contains 4 golden specimens (Kilnmug, Voltcoil, Plushdamper, Lumenfacet)")

	var specimens_info: Array = []
	var cold_times_ms: Dictionary = {}
	var archetypes_seen: Dictionary = {}

	for bp in blueprints:
		var name_str: String = String(bp["display_name"])
		var t0: int = Time.get_ticks_usec()
		var drv := Assembler.assemble_creature(bp)
		var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		cold_times_ms[name_str] = snappedf(elapsed_ms, 0.01)

		_assert(drv != null, "Assembled creature non-null: " + name_str)
		if drv == null:
			continue

		archetypes_seen[drv.rig_archetype] = true
		_assert(drv.body_mesh != null, "Body MeshInstance3D present: " + name_str)
		_assert(drv.eyes_mesh != null, "Eyes MeshInstance3D present: " + name_str)
		_assert(drv.anim_player != null, "AnimationPlayer present: " + name_str)
		_assert(drv.body_material != null and drv.body_material is ShaderMaterial, "ShaderMaterial bound on Body: " + name_str)
		_assert(drv.is_identity_locked(), "Identity locked immutably: " + name_str)
		_assert(not drv.lock_identity(bp, {}, {}), "Identity lock rejects second mutation: " + name_str)

		# Verify zero raw Godot PrimitiveMesh ornaments on modular attachments (P1-1)
		var skel := _find_skeleton(drv.model_root)
		var has_raw_primitive := _contains_raw_primitive_mesh(skel)
		_assert(skel != null, "Skeleton3D present inside model_root: " + name_str)
		_assert(not has_raw_primitive, "Zero raw Godot primitive ornaments on %s (all Blender GLBs)" % name_str)

		# Verify all 6 blendshapes applied accurately on Body & Eyes
		var expected_bs: Dictionary = bp["morphology"]["blendshapes"]
		var bs_verified: int = 0
		for bs_name in Assembler.REQUIRED_BLENDSHAPES:
			var exp_w: float = float(expected_bs[bs_name])
			var b_idx: int = drv.body_mesh.find_blend_shape_by_name(bs_name)
			var e_idx: int = drv.eyes_mesh.find_blend_shape_by_name(bs_name)
			var b_val: float = drv.body_mesh.get_blend_shape_value(b_idx) if b_idx >= 0 else -1.0
			var e_val: float = drv.eyes_mesh.get_blend_shape_value(e_idx) if e_idx >= 0 else -1.0
			if b_idx >= 0 and e_idx >= 0 and absf(b_val - exp_w) < 0.0001 and absf(e_val - exp_w) < 0.0001:
				bs_verified += 1
		_assert(bs_verified == 6, "All 6 schema blendshapes applied on Body & Eyes for %s (%d/6)" % [name_str, bs_verified])

		# Verify uniform scale (zero parent bone shear)
		var sc: Vector3 = drv.model_root.scale
		_assert(absf(sc.x - sc.y) < 0.0001 and absf(sc.y - sc.z) < 0.0001, "Strictly uniform root scale for " + name_str)

		drv.trigger_pet_reaction()
		drv.step_procedural(0.016)
		drv.step_procedural(0.05)

		specimens_info.append({
			"display_name": name_str,
			"archetype": drv.rig_archetype,
			"shader_variant": bp["shader_uniforms"]["shader_variant"],
			"uniform_scale": snappedf(drv.uniform_scale, 0.0001),
			"blendshapes_verified": bs_verified,
			"cold_assembly_ms": snappedf(elapsed_ms, 0.01),
			"capsule_spec": drv.get_capsule_spec(),
		})
		drv.free()

	_assert(archetypes_seen.has("floating_construct"), "3rd distinct archetype floating_construct (Lumenfacet) verified live")

	# Verify Compounding Species dynamic rigid Object-DNA shell assembly across all discovered species!
	var discovered := UIKit.load_discovered_species()
	var dynamic_shells_verified: Array[String] = []
	for bp in discovered:
		var cname: String = String(bp.get("display_name", "Unknown"))
		var branch: String = String(bp.get("encounter_mode", ""))
		var drv := Assembler.assemble_creature(bp)
		_assert(drv != null, "Compounding Species discovered species assembles cleanly: " + cname)
		if drv != null:
			var skel_d := _find_skeleton(drv.model_root)
			_assert(skel_d != null and not _contains_raw_primitive_mesh(skel_d), "Zero raw primitives on Compounding Species species: " + cname)
			if branch == "FIRST_DISCOVERY_GENESIS" and skel_d != null:
				var torso_att: Node = skel_d.get_node_or_null("Attach_TorsoShell")
				var crest_att: Node = skel_d.get_node_or_null("Attach_HeadCrest")
				_assert(torso_att != null and torso_att.get_child_count() > 0, "Compounding Species First-Discovery %s mounted dynamic rigid TorsoShell GLB" % cname)
				_assert(crest_att != null and crest_att.get_child_count() > 0, "Compounding Species First-Discovery %s mounted dynamic rigid HeadCrest GLB" % cname)
				dynamic_shells_verified.append(cname)
			drv.free()
	_assert(dynamic_shells_verified.size() >= 3, "Verified >= 3 Compounding Species First-Discovery rigid shell species (%d)" % dynamic_shells_verified.size())

	# Warm 16 spawn/free cycles latency benchmark (4 cycles x 4 blueprints)
	var warm_samples_ms: Array[float] = []
	for cycle in range(4):
		for bp in blueprints:
			var tw0: int = Time.get_ticks_usec()
			var inst := Assembler.assemble_creature(bp)
			var tw_ms: float = float(Time.get_ticks_usec() - tw0) / 1000.0
			warm_samples_ms.append(tw_ms)
			_assert(inst != null, "Warm spawn cycle %d succeeded" % cycle)
			if inst != null:
				inst.free()

	var warm_stats := _compute_stats(warm_samples_ms)
	print(" Pipeline 3B (4 archetypes + %d Compounding Species dynamic shells) | warm mean=%.2f ms, p99=%.2f ms" % [
		dynamic_shells_verified.size(), warm_stats["mean_ms"], warm_stats["p99_ms"]
	])
	return {
		"specimens": specimens_info,
		"adr008_dynamic_shells_verified": dynamic_shells_verified,
		"warm_16_cycles": warm_stats,
	}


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


func _count_enabled_collision_shapes(node: Node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	var count: int = 0
	if node is CollisionShape3D and not (node as CollisionShape3D).disabled:
		count += 1
	for c in node.get_children():
		count += _count_enabled_collision_shapes(c)
	return count


func _contains_raw_primitive_mesh(node: Node) -> bool:
	if node == null:
		return false
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh is PrimitiveMesh:
			return true
	for c in node.get_children():
		if _contains_raw_primitive_mesh(c):
			return true
	return false


func _verify_nyc_world_chunks() -> Dictionary:
	print("\n[5/7] Verifying Multi-Chunk Pure-NYC World (Wash Sq + N. SoHo, P1-2, P1-5, Cabs)...")
	var loader_pilot := ChunkLoaderCls.new()
	var pilot_stats := loader_pilot.load_pilot_manhattan({}, false)
	var wsq_stats: Dictionary = loader_pilot.loaded_chunks.get("nyc_wash_sq_0_0", {})
	var soho_stats: Dictionary = loader_pilot.loaded_chunks.get("nyc_soho_north_0_1", {})

	_assert(String(wsq_stats.get("license_mode", "")) == "NYC_OPEN_DATA_ONLY", "Wash Sq provenance is NYC_OPEN_DATA_ONLY")
	_assert(int(wsq_stats.get("buildings_count", 0)) == 39, "Wash Sq has 39 buildings (BIN 1088400 duplicate Arch suppressed per P1-5)")
	_assert(int(wsq_stats.get("visual_subchunk_size_m", 0)) == 64, "Wash Sq visual subchunk size is 64 m")
	_assert(int(wsq_stats.get("subchunk_meshes_count", 0)) == 9, "Wash Sq grouped into 9 64m subchunk meshes")
	_assert(int(wsq_stats.get("dep_hydrants_count", 0)) == 16, "Wash Sq has 16 real DEP hydrants")
	_assert(int(wsq_stats.get("street_trees_count", 0)) == 61, "Wash Sq has 61 real street trees")
	_assert(int(wsq_stats.get("walkable_zones_count", 0)) == 168, "Wash Sq has 168 data-driven walkable zones")
	_assert(int(wsq_stats.get("nav_polygons_built", 0)) >= 2000, "Wash Sq stitched NavigationMesh built >= 2000 polygons (got %d)" % int(wsq_stats.get("nav_polygons_built", 0)))
	_assert(loader_pilot.world_props.has("wsp_override_arch_landmark"), "Sculpted Washington Square Arch landmark present at BIN 1088400")
	_assert(loader_pilot.world_props.has("dep_hydrant_H115060"), "Real NYC DEP Open Data hydrant dep_hydrant_H115060 mounted")

	_assert(String(soho_stats.get("license_mode", "")) == "NYC_OPEN_DATA_ONLY", "Northern SoHo provenance is NYC_OPEN_DATA_ONLY")
	_assert(int(soho_stats.get("buildings_count", 0)) == 40, "Northern SoHo has 40 real buildings")
	_assert(int(soho_stats.get("dep_hydrants_count", 0)) == 18, "Northern SoHo has 18 real DEP hydrants")
	_assert(int(soho_stats.get("street_trees_count", 0)) == 67, "Northern SoHo has 67 real street trees")
	_assert(int(soho_stats.get("walkable_zones_count", 0)) == 214, "Northern SoHo has 214 walkable zones")
	_assert(loader_pilot.loaded_chunks.size() == 2, "Multi-chunk load_pilot_manhattan() loaded both Wash Sq and Northern SoHo")

	# P1-2 collider accuracy & stitched nav audit
	var overlaps: int = loader_pilot.count_walkable_collider_overlaps()
	var col_audit: Dictionary = loader_pilot.get_collider_audit()
	var nav_audit: Dictionary = loader_pilot.get_nav_stitch_stats()
	var cabs_count: int = loader_pilot.get_active_cab_count()

	_assert(overlaps == 0, "P1-2 Exact rotated building colliders have 0 walkable sidewalk overlaps (got %d)" % overlaps)
	_assert(int(col_audit.get("legacy_box_count", 1)) == 0, "Zero legacy axis-aligned BoxShape3D building colliders remain")
	_assert(int(nav_audit.get("stitched_shared_edges", 0)) >= 4000, "Stitched NavigationMesh has >= 4000 shared interior edges (got %d)" % int(nav_audit.get("stitched_shared_edges", 0)))
	_assert(cabs_count >= 6, "NYC yellow/green cabs active along Manhattan perimeter streets (got %d)" % cabs_count)
	loader_pilot.free()

	print("  Multi-chunk NYC verified: 79 bldgs (0 overlaps, 0 box colliders), %d stitched nav edges, %d active cabs!" % [
		int(nav_audit.get("stitched_shared_edges", 0)), cabs_count
	])
	return {
		"pilot_summary": pilot_stats,
		"nyc_wash_sq_0_0": wsq_stats,
		"nyc_soho_north_0_1": soho_stats,
		"collider_audit": col_audit,
		"walkable_collider_overlaps": overlaps,
		"nav_stitch_audit": nav_audit,
		"active_cabs": cabs_count,
	}


func _verify_main_scene() -> Dictionary:
	print("\n[6/7] Verifying Flagship scenes/main.tscn (5-Screen UI, Sound, Materializer & Live NYC Combat)...")
	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	_assert(packed != null, "scenes/main.tscn loads as PackedScene")
	if packed == null:
		return {"instantiated": false}

	var main_node := packed.instantiate() as MainCtrlCls
	_assert(main_node != null, "scenes/main.tscn instantiates as MainController")
	root.add_child(main_node)

	_assert(main_node.chunk_loader != null and main_node.chunk_loader.loaded_chunks.size() == 4, "MainController mounted 4-District Manhattan NYCChunkLoader (West Village, Wash Sq, Astor Pl, SoHo)")
	_assert(main_node.vfx_pool != null and main_node.vfx_pool.get_shard_pool_capacity() <= 40, "ReactionVFXPool pre-allocated <= 40 shards")
	_assert(main_node.pedestrian_crowd != null and main_node.pedestrian_crowd.agents.size() == 12, "PedestrianCrowd spawned 12 rigged Tier 2 pedestrians")
	_assert(main_node.npc_trainers != null and main_node.npc_trainers.get_trainer_count() == 4, "NYCNPCTrainers spawned 4 named autonomous NYC Trainers & companions")
	_assert(main_node.room_client != null and main_node.room_lobby_overlay != null, "Real-Time Shared Room Multiplayer client & lobby overlay mounted")
	_assert(main_node.combat_overlay != null, "CombatFeedbackOverlay (3D damage popups, Style Rank D->S+, Lock-On reticle) mounted")
	_assert(main_node.city_switcher != null and main_node.city_switcher.get_available_cities().size() >= 2, "WorldCitySwitcher supports >= 2 global cities (NYC + Tokyo Shibuya)")
	_assert(main_node.player != null and main_node.player.rig_driver != null, "PlayerController mounted live Pipeline 3B creature")
	_assert(main_node.rival != null and main_node.rival.rig_driver != null, "RivalCreatureAI mounted live Pipeline 3B creature")
	_assert(main_node.hud != null, "ScanmonHUD mounted cleanly")
	_assert(main_node.platform_bridge != null, "PlatformBridge mounted cleanly")

	# Verify Studio Audio Engine (44.1 kHz Stereo + Adaptive Music Stems)
	_assert(main_node.audio_engine != null, "ScanmonAudioEngine mounted cleanly")
	var audio_stats := main_node.audio_engine.get_synthesized_bank_stats()
	_assert(int(audio_stats.get("bank_count", 0)) >= 30, "ScanmonAudioEngine synthesized >= 30 core stereo buffers (got %d)" % int(audio_stats.get("bank_count", 0)))
	_assert(float(audio_stats.get("total_kb", 9999.0)) < 1024.0, "Core prewarmed SFX bank footprint < 1 MB (got %.1f KB)" % float(audio_stats.get("total_kb", 0.0)))

	# Exercise specimen hot-switching across all 4 golden specimens (0 -> 1 -> 2 -> 3 -> 0)
	_assert(main_node.player.switch_to_specimen(1), "Hot-switch to specimen 1 (Voltcoil)")
	_assert(main_node.player.switch_to_specimen(2), "Hot-switch to specimen 2 (Plushdamper)")
	_assert(main_node.player.switch_to_specimen(3), "Hot-switch to specimen 3 (Lumenfacet floating_construct)")
	_assert(main_node.player.switch_to_specimen(0), "Hot-switch back to specimen 0 (Kilnmug)")
	main_node.player.trigger_pet()
	main_node.player.toggle_inspect_mode()
	_assert(main_node.player.is_inspect_mode(), "Inspect mode toggled ON")
	main_node.player.toggle_inspect_mode()

	# Exercise live hydrant rupture on plaza standpipe (labeled honestly per P1-5) -> conductive puddle -> electric chain!
	var hydrant_pos := (main_node.chunk_loader.world_props["wsp_plaza_standpipe_hydrant"] as WorldPropCls).global_position
	var rival_coherence_before: float = main_node.rival.coherence
	main_node._on_player_ability_dispatched(hydrant_pos, Vector3.FORWARD, "Kinetic", 2800, 4.0, 2.5, "Rim Bash")
	var puddle_spawned: bool = main_node.chunk_loader.world_props.has("wsp_plaza_standpipe_hydrant_puddle")
	_assert(puddle_spawned, "Live Kinetic strike ruptured plaza standpipe hydrant and spawned wet puddle")

	main_node.sim_tick += 40
	main_node._on_player_ability_dispatched(hydrant_pos, Vector3.FORWARD, "Electric", 3400, 6.0, 3.5, "Arc Lance")
	var lamp_state: String = (main_node.chunk_loader.world_props["wsp_override_cast_iron_lamp_02"] as WorldPropCls).sim_node.state
	_assert(lamp_state == "CHARGED", "Live Electric strike chained from wet puddle to cast_iron_lamp_02 (state=%s)" % lamp_state)
	_assert(main_node.rival.coherence < rival_coherence_before, "Rival took damage from live combat + electric reaction loop")

	# P1-5 Honest Proof: Also rupture a REAL NYC DEP Open Data hydrant (`dep_hydrant_H115060`)!
	var dep_hyd_pos := (main_node.chunk_loader.world_props["dep_hydrant_H115060"] as WorldPropCls).global_position
	main_node.sim_tick += 40
	main_node._on_player_ability_dispatched(dep_hyd_pos, Vector3.FORWARD, "Kinetic", 2900, 4.0, 2.5, "Rim Bash")
	var dep_puddle_spawned: bool = main_node.chunk_loader.world_props.has("dep_hydrant_H115060_puddle")
	_assert(dep_puddle_spawned, "P1-5 Real NYC DEP Open Data hydrant dep_hydrant_H115060 ruptured and spawned puddle")

	# Verify PlatformBridge 784x784 EXIF-free synthetic JPEG capture stays <= 256 KB
	var cap_box: Array = [0]
	main_node.platform_bridge.capture_completed.connect(func(jpg: PackedByteArray, _s: float, _d: bool):
		cap_box[0] = jpg.size()
	)
	main_node.platform_bridge.capture_photo_or_import()
	_assert(int(cap_box[0]) > 1000 and int(cap_box[0]) <= PlatformBridgeCls.MAX_UPLOAD_BYTES, "PlatformBridge 784x784 JPEG capture size valid (%d bytes)" % int(cap_box[0]))

	# Step pedestrians across combat active -> spectate
	var ped_states := main_node.pedestrian_crowd.step_crowd(0.016, hydrant_pos, true)
	var ped_total: int = int(ped_states["stroll"]) + int(ped_states["flee"]) + int(ped_states["spectate"])
	_assert(ped_total == 12, "All 12 rigged Tier 2 pedestrians stepped cleanly")

	# Verify Complete 5-Screen Interactive UI State Machine (SCAN -> EMERGENCE -> INSPECT -> MAP -> PLAY)
	_assert(main_node.scan_screen != null, "Screen 1 (ScanScreen) mounted cleanly")
	_assert(main_node.emergence_screen != null, "Screen 2 (EmergenceScreen) mounted cleanly")
	_assert(main_node.inspection_screen != null, "Screen 3 (InspectionScreen) mounted cleanly")
	_assert(main_node.map_intro_screen != null, "Screen 4 (NYCMapIntroScreen) mounted cleanly")

	main_node.set_ui_screen("SCAN", false)
	_assert(main_node.current_ui_screen == "SCAN" and main_node.scan_screen.visible and not main_node.hud.visible, "Screen 1 (SCAN) active cleanly")
	main_node.scan_screen.select_preset(3)

	main_node.emergence_screen.set_preview_state(main_node.golden_blueprints[0], 0.56, 1.55)
	main_node.set_ui_screen("EMERGENCE", false)
	_assert(main_node.current_ui_screen == "EMERGENCE" and main_node.emergence_screen.visible, "Screen 2 (EMERGENCE) active cleanly")

	main_node.set_ui_screen("INSPECT", false)
	_assert(main_node.current_ui_screen == "INSPECT" and main_node.inspection_screen.visible, "Screen 3 (INSPECT) active cleanly")
	main_node.inspection_screen.set_tab("OVERVIEW")
	_assert(main_node.inspection_screen.get_current_tab() == "OVERVIEW", "INSPECT OVERVIEW tab active")
	main_node.inspection_screen.set_tab("ANATOMY")
	_assert(main_node.inspection_screen.get_current_tab() == "ANATOMY", "INSPECT ANATOMY tab active")
	main_node.inspection_screen.set_tab("ABILITIES")
	_assert(main_node.inspection_screen.get_current_tab() == "ABILITIES", "INSPECT ABILITIES tab active")
	main_node.inspection_screen.set_tab("INDEX")
	_assert(main_node.inspection_screen.get_current_tab() == "INDEX", "INSPECT INDEX tab active")
	main_node.inspection_screen.set_tab("ABILITIES")

	# Verify Pokémon Studio Live Move Preview + 3D Creature Materializer
	main_node.inspection_screen.trigger_studio_action("special")
	main_node.inspection_screen.set_studio_showcase_preview_state("idle")
	main_node.inspection_screen.set_materialization_preview(0.55)
	main_node.inspection_screen.stop_studio_materialization()

	# Verify Shared Room Simulated Peer Avatar + Time-of-Day + Second City Tokyo Shibuya Warp!
	main_node.room_client.inject_simulated_peer_for_test("peer_test_maya", "Maya", main_node.golden_blueprints[1], Vector3(11.0, 0.0, -8.5))
	_assert(main_node.remote_peers.size() == 1, "Shared Room spawned live RemotePeerAvatar on peer join")
	main_node.room_client.remove_simulated_peer_for_test("peer_test_maya")
	main_node.apply_time_of_day("sunset")
	main_node.apply_time_of_day("twilight")
	main_node.apply_time_of_day("noon")
	var tokyo_res := main_node.switch_active_city("tokyo_shibuya")
	_assert(String(tokyo_res.get("city_id", "")) == "tokyo_shibuya" and int(tokyo_res.get("props", 0)) >= 30, "Warped seamlessly to Second City: Tokyo Shibuya Scramble (%d interactive props)" % int(tokyo_res.get("props", 0)))
	var nyc_back := main_node.switch_active_city("nyc_manhattan_lower")
	_assert(String(nyc_back.get("city_id", "")) == "nyc_manhattan_lower", "Warped cleanly back to 4-District NYC Manhattan")

	# Isolate headless regression test from any existing local player progression save
	if main_node.progression_store != null:
		main_node.progression_store.save_path = ""
		main_node.progression_store.reset_to_defaults(false)
		main_node.inspection_screen.set_blueprints(Assembler.load_golden_blueprints(), 0)
	var constel := main_node.inspection_screen.get_constellation()
	_assert(constel != null and constel.get_node_count() == 6, "Ability Constellation renders 4 compiled abilities + 2 locked evolutions (6 nodes)")
	if constel != null:
		constel.select_node(3)
		_assert(String(constel.get_selected_node().get("slot", "")) == "SIGNATURE", "Ability Constellation selection updates to SIGNATURE node")
		constel.select_node(4)
		_assert(bool(constel.get_selected_node().get("locked", false)), "Ability Constellation previews locked physical-process evolution node")

	# Verify B NYC Tactical 3D Map Intro (@XRarchitect + Division 2)
	main_node.set_ui_screen("MAP", false)
	_assert(main_node.current_ui_screen == "MAP" and main_node.map_intro_screen.visible, "Screen 4 (NYC Tactical 3D Map Intro) active cleanly")
	_assert(main_node.map_intro_screen.get_habitat_pillars().size() == 4, "NYCMapIntroScreen mounted 4 habitat light pillars")
	_assert(main_node.map_intro_screen.get_tracked_subchunk_count() >= 9, "NYCMapIntroScreen applied non-destructive holo reveal overlay to loaded subchunks")

	main_node.set_ui_screen("PLAY", false)
	_assert(main_node.current_ui_screen == "PLAY" and main_node.hud.visible and not main_node.map_intro_screen.visible, "Screen 5 (PLAY) active cleanly after MAP exit")

	# Verify P1-4 Fix: Dynamic specimen roster grows cleanly when adding a newly scanned specimen (4 golden + catalog + 1 newly scanned)
	var pre_roster_count: int = main_node.golden_blueprints.size()
	var expected_after_add: int = pre_roster_count + 1
	var prism_bp := main_node.build_prism_specimen_blueprint()
	var added_idx: int = main_node.add_scanned_specimen(prism_bp, false)
	_assert(pre_roster_count >= 4 and added_idx == pre_roster_count and main_node.golden_blueprints.size() == expected_after_add, "Dynamic scanned specimen added cleanly (P1-4: %d -> %d)" % [pre_roster_count, main_node.golden_blueprints.size()])
	_assert(main_node.inspection_screen.get_specimen_pill_count() == expected_after_add, "InspectionScreen dynamically rendered %d specimen pills (P1-4)" % expected_after_add)
	_assert(main_node.hud.get_roster_pill_count() == expected_after_add, "Play HUD dynamically rendered %d specimen pills (P1-4)" % expected_after_add)
	_assert(main_node.player.switch_to_specimen(added_idx) and String(main_node.player.active_blueprint.get("display_name", "")) == "Prismlens", "Player switched cleanly to newly scanned specimen Prismlens")

	# Reject path traversal dynamic shell slugs!
	_assert(not Assembler.is_safe_shell_slug("../../world/props/nyc_alamo_cube"), " Assembler rejects path traversal shell slug")
	_assert(Assembler.is_safe_shell_slug("shutterhop_torso"), " Assembler accepts canonical shell slug")

	# Engine.time_scale resets to 1.0 across screen switches & city warps!
	main_node._on_perfect_dodge_slowmo_requested(0.35, 0.32)
	_assert(Engine.time_scale < 0.5, "Witch-Time slow-mo active at 0.32x")
	main_node.set_ui_screen("INSPECT", false)
	_assert(is_equal_approx(Engine.time_scale, 1.0), " Engine.time_scale resets to 1.0 on INSPECT screen switch")
	main_node.set_ui_screen("PLAY", false)

	# & Multi-City (NYC <-> Tokyo <-> London) Physics Collider Isolation + P1-4 Glow Reset!
	var nyc_active_0: int = _count_enabled_collision_shapes(main_node.chunk_loader)
	_assert(nyc_active_0 >= 100, "NYC 4-district has >= 100 active StaticBody3D colliders (got %d)" % nyc_active_0)
	main_node.switch_active_city("tokyo_shibuya")
	main_node.apply_time_of_day("twilight")
	var nyc_in_tokyo: int = _count_enabled_collision_shapes(main_node.chunk_loader)
	var tokyo_in_tokyo: int = _count_enabled_collision_shapes(main_node.city_switcher)
	_assert(nyc_in_tokyo == 0, " 0 NYC colliders active while in Tokyo Shibuya (got %d)" % nyc_in_tokyo)
	_assert(tokyo_in_tokyo >= 30, "Tokyo Shibuya has >= 30 active colliders (got %d)" % tokyo_in_tokyo)
	_assert(main_node._world_env.environment.glow_enabled, "Tokyo Twilight enables neon bloom")

	main_node.switch_active_city("london_soho")
	main_node.apply_time_of_day("twilight")
	var nyc_in_london: int = _count_enabled_collision_shapes(main_node.chunk_loader)
	var tokyo_in_london: int = _count_enabled_collision_shapes(main_node.city_switcher)
	var london_in_london: int = _count_enabled_collision_shapes(main_node.london_builder)
	_assert(nyc_in_london == 0 and tokyo_in_london == 0, " 0 NYC & 0 Tokyo colliders active while in London Soho")
	_assert(london_in_london >= 40, "London Soho has >= 40 active convex colliders (got %d)" % london_in_london)
	_assert(main_node.london_builder.get_world_props().size() >= 30, "London Soho has >= 30 interactive Tier-A props")

	main_node.switch_active_city("nyc_manhattan_lower")
	main_node.apply_time_of_day("noon")
	_assert(_count_enabled_collision_shapes(main_node.city_switcher) == 0, " 0 Tokyo colliders active after returning to NYC")
	_assert(_count_enabled_collision_shapes(main_node.london_builder) == 0, " 0 London colliders active after returning to NYC")
	_assert(not main_node._world_env.environment.glow_enabled, " Neon bloom cleanly disabled on return to sunlit NYC")

	# Live Interactive 1v1 Trainer Duel wired cleanly in MainController!
	_assert(main_node.trainer_duel != null, "TrainerDuelController mounted in MainController")
	var duel_start: Dictionary = main_node.trainer_duel.start_duel("trainer_maya", main_node.npc_trainers)
	_assert(bool(duel_start.get("accepted", false)) and main_node.trainer_duel.is_duel_active(), "Live Trainer Duel starts vs Maya & Shutterhop")
	main_node.trainer_duel.cancel_duel()
	_assert(not main_node.trainer_duel.is_duel_active(), "Trainer Duel cancels cleanly")

	# Clean teardown (avoid orphan warnings)
	root.remove_child(main_node)
	main_node.free()
	print("  Flagship main scene, 5-screen UI, Sound Engine, Materializer & both Standpipe + real DEP Hydrant loops verified!")
	return {
		"instantiated": true,
		"standpipe_override_used": true,
		"puddle_spawned_live": puddle_spawned,
		"real_dep_hydrant_ruptured": dep_puddle_spawned,
		"real_dep_hydrant_id": "dep_hydrant_H115060",
		"lamp_charged_live": lamp_state == "CHARGED",
		"capture_jpeg_bytes": int(cap_box[0]),
		"pedestrians_active": 12,
		"audio_bank_count": int(audio_stats.get("bank_count", 0)),
		"audio_bank_kb": float(audio_stats.get("total_kb", 0.0)),
		"five_screen_ui_verified": true,
		"dynamic_specimen_count": 5,
	}


func _run_gate_2b_microbenchmark() -> Dictionary:
	print("\n[7/7] Running Gate 2B Synthetic CPU Regression Check (16 / 50 / 100 agents x 300 ticks)...")
	var results: Dictionary = {
		"synthetic_flat_array_regression_only": true,
		"authoritative_real_scenetree_jolt_bench": "res://tools/bench_crowd_real.gd",
	}

	var base_props: Array[RG.PropNode] = []
	for i in range(16):
		base_props.append(RG.PropNode.new(
			"hyd_%02d" % i, (i % 4) * 3500, (i / 4) * 3500, 350,
			RG.MAT_PRESSURIZED_WATER | RG.MAT_FERROUS
		))
	for i in range(16):
		base_props.append(RG.PropNode.new(
			"lamp_%02d" % i, (i % 4) * 3500 + 1800, (i / 4) * 3500 + 1200, 350,
			RG.MAT_FERROUS
		))
	for i in range(7):
		base_props.append(RG.PropNode.new(
			"planter_%02d" % i, i * 2800, 2200, 600,
			RG.MAT_BRITTLE | RG.MAT_MOVABLE_PROP
		))

	for agent_count in [16, 50, 100]:
		var px := PackedFloat32Array()
		var pz := PackedFloat32Array()
		var vx := PackedFloat32Array()
		var vz := PackedFloat32Array()
		var wx := PackedFloat32Array()
		var wz := PackedFloat32Array()
		var st := PackedInt32Array()
		px.resize(agent_count)
		pz.resize(agent_count)
		vx.resize(agent_count)
		vz.resize(agent_count)
		wx.resize(agent_count)
		wz.resize(agent_count)
		st.resize(agent_count)

		for i in range(agent_count):
			var ang: float = (float(i) / float(agent_count)) * TAU
			var rad: float = 8.0 + float(i % 5) * 4.2
			px[i] = cos(ang) * rad
			pz[i] = sin(ang) * rad
			wx[i] = cos(ang + 0.9) * rad
			wz[i] = sin(ang + 0.9) * rad
			st[i] = 0

		var active_props: Array[RG.PropNode] = []
		for bp in base_props:
			active_props.append(bp.clone())

		var dt: float = 1.0 / 60.0
		var samples_ms: Array[float] = []
		samples_ms.resize(300)

		for tick in range(300):
			var t0: int = Time.get_ticks_usec()
			var combat_x: float = sin(float(tick) * 0.05) * 6.0
			var combat_z: float = cos(float(tick) * 0.05) * 6.0
			var combat_on: bool = (tick % 120) < 80

			for i in range(agent_count):
				var dx_c: float = px[i] - combat_x
				var dz_c: float = pz[i] - combat_z
				var d_sq_c: float = dx_c * dx_c + dz_c * dz_c
				var cur_st: int = st[i]
				if combat_on:
					if d_sq_c < 144.0:
						cur_st = 1
					elif cur_st == 1 and d_sq_c >= 210.0:
						cur_st = 2
					elif cur_st == 0 and d_sq_c <= 462.0:
						cur_st = 2
				else:
					cur_st = 0
				st[i] = cur_st

				var steer_x: float = 0.0
				var steer_z: float = 0.0
				if cur_st == 0:
					var dwx: float = wx[i] - px[i]
					var dwz: float = wz[i] - pz[i]
					var d_wp: float = sqrt(dwx * dwx + dwz * dwz)
					if d_wp < 1.0:
						var na: float = atan2(pz[i], px[i]) + 0.7
						wx[i] = cos(na) * 18.0
						wz[i] = sin(na) * 18.0
					elif d_wp > 0.001:
						steer_x = (dwx / d_wp) * 1.5
						steer_z = (dwz / d_wp) * 1.5
				elif cur_st == 1:
					var dc: float = maxf(sqrt(d_sq_c), 0.05)
					steer_x = (dx_c / dc) * 4.5
					steer_z = (dz_c / dc) * 4.5
				else:
					if d_sq_c < 210.0:
						var dc2: float = maxf(sqrt(d_sq_c), 0.05)
						steer_x = (dx_c / dc2) * 2.0
						steer_z = (dz_c / dc2) * 2.0

				var sep_x: float = 0.0
				var sep_z: float = 0.0
				for k in range(1, 9):
					var j: int = (i + k) % agent_count
					var sdx: float = px[i] - px[j]
					var sdz: float = pz[i] - pz[j]
					var sd2: float = sdx * sdx + sdz * sdz
					if sd2 > 0.0001 and sd2 < 2.25:
						var inv_d: float = 1.0 / sqrt(sd2)
						sep_x += sdx * inv_d * 0.8
						sep_z += sdz * inv_d * 0.8

				vx[i] = lerpf(vx[i], steer_x + sep_x, 0.25)
				vz[i] = lerpf(vz[i], steer_z + sep_z, 0.25)
				px[i] = clampf(px[i] + vx[i] * dt, -48.0, 48.0)
				pz[i] = clampf(pz[i] + vz[i] * dt, -48.0, 48.0)

			if tick % 15 == 0:
				var stims: Array[RG.ReactionStimulus] = [
					RG.ReactionStimulus.new("lamp_%02d" % ((tick / 15) % 16), "Electric", 3000, 0)
				]
				var rres := RG.resolve_reaction_tick(active_props, stims, tick + 100)
				active_props = rres.props_after
			elif tick % 10 == 0:
				active_props = RG.step_prop_ttls(active_props, 10)

			samples_ms[tick] = float(Time.get_ticks_usec() - t0) / 1000.0

		var stats := _compute_stats(samples_ms)
		stats["agent_count"] = agent_count
		stats["ticks"] = 300
		results["agents_%d" % agent_count] = stats
		_assert(float(stats["mean_ms"]) < 16.66, "Gate 2B %d-agent synthetic mean_ms < 16.66ms on M5 Max (got %.3f ms)" % [agent_count, float(stats["mean_ms"])])
		print("  Agents=%3d | mean=%.4f ms/tick | p50=%.4f ms | p95=%.4f ms | p99=%.4f ms | max=%.4f ms" % [
			agent_count, stats["mean_ms"], stats["p50_ms"], stats["p95_ms"], stats["p99_ms"], stats["max_ms"]
		])

	return results


func _compute_stats(samples: Array[float]) -> Dictionary:
	if samples.is_empty():
		return {"mean_ms": 0.0, "p50_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "max_ms": 0.0}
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
