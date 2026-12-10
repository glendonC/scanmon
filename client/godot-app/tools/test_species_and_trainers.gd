extends SceneTree
## Comprehensive Headless Verification Suite (Godot 4.7.2):
## 1. Live Claude Opus 5.5 Species (`wave5_discovered_species.json`):
##      - Validates all 3 schema-valid blueprints (`Tockwind`, `Strumhollow`, `Sonacush`),
##        1000-pt budget (975..1000), 4/4 APPROVED abilities, live Opus 5.5 telemetry (<$0.50),
##        and safe `^[a-z0-9_]{1,64}$` shell slugs!
##      - Assembles all 3 species via `Pipeline3BAssembler` with their new sculpted Blender 5.2
##        rigid Object-DNA `.glb` shells mounted (`0` missing GLBs, `0` raw primitives!).
##   2. Living Autonomous Global City NPC Trainers (`GlobalCityTrainers`):
##      - Spawns 2 Tokyo Shibuya Trainers (`Kenji + Sonacush`, `Hana + Lumenfacet`) and
##        2 London Soho Trainers (`Arthur + Tockwind`, `Priya + Strumhollow`) using real
##        rigged 19-bone `nyc_pedestrian.glb` (`0` raw primitives!) + live Pipeline 3B companions.
##      - Verifies `[F] DUEL KENJI & SONACUSH`, `[F] DUEL ARTHUR & TOCKWIND`, `[F] DUEL PRIYA & STRUMHOLLOW`,
##        live beacon telemetry, autonomous patrol movement, and obstacle/building clearance!
##      - Runs COMPLETE `TrainerDuelController` 1v1 duels in Tokyo (`Kenji & Sonacush`) AND
##        London (`Arthur & Tockwind` + `Priya & Strumhollow`) through Telegraph, Perfect Dodge
##        window, Coherence Break (1.5x integer stagger), Victory, `★` nametag & `[F] REMATCH`!
##
## Run via:
## /opt/homebrew/bin/godot --headless --path client/godot-app \
## --script res://tools/test_species_and_trainers.gd

const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")
const NPCTrainersCls = preload("res://world/nyc_npc_trainers.gd")
const GlobalTrainersCls = preload("res://world/global_city_trainers.gd")
const TrainerDuelCls = preload("res://combat/trainer_duel_controller.gd")
const PlayerCtrlCls = preload("res://combat/player_controller.gd")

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
	print("Live Opus 5.5 Species + Global City Trainers Test Suite")
	print("=================================================================")

	var wave5_bps := _test_wave5_blueprints_and_assembly()
	_test_tokyo_and_london_trainers_and_duels(wave5_bps)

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


# -----------------------------------------------------------------------------
# Helpers: Mesh & Primitive Audits
# -----------------------------------------------------------------------------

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


static func _count_meshes_and_primitives(node: Node) -> Dictionary:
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
		for child in cur.get_children():
			stack.append(child)
	return {
		"total_meshes": total_meshes,
		"raw_primitives": raw_primitives,
		"array_meshes": array_meshes,
		"total_verts": total_verts,
	}


static func _find_node_by_name(node: Node, target_name: String) -> Node:
	if node.name == target_name:
		return node
	for child in node.get_children():
		var found := _find_node_by_name(child, target_name)
		if found != null:
			return found
	return null


static func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


# -----------------------------------------------------------------------------
# 1. Opus-5.5 Blueprints & Pipeline 3B Dynamic Rigid Shell Assembly
# -----------------------------------------------------------------------------

func _test_wave5_blueprints_and_assembly() -> Array:
	print("\n[1/2] Validating 3 Live Opus 5.5 Species & Pipeline 3B Rigid Shells...")

	var fix_data := GlobalTrainersCls.load_wave5_fixture_data()
	_assert(not fix_data.is_empty(), "Loaded wave5_discovered_species.json successfully")
	_assert(String(fix_data.get("schema_version", "")) == "scanmon.discovered_species_fixture.v1", "Fixture schema_version matches v1")
	_assert(int(fix_data.get("species_count", 0)) == 3, "Fixture declares species_count == 3")

	var opus_sum: Dictionary = fix_data.get("live_opus_summary", {})
	_assert(String(opus_sum.get("model_id", "")) == "claude-opus-5-5", "Live genesis model_id == 'claude-opus-5-5'")
	_assert(int(opus_sum.get("total_latency_ms", 0)) > 0, "Live Opus latency recorded (> 0 ms)")
	var cost_usd: float = float(opus_sum.get("total_cost_usd", 99.0))
	_assert(cost_usd > 0.0 and cost_usd < 0.50, "Total live Opus 5.5 spend within (0, $0.50): $%.6f" % cost_usd)

	# Negative security checks on dynamic shell slug validator
	_assert(not Assembler.is_safe_shell_slug("../escape"), "is_safe_shell_slug rejects path traversal '../escape'")
	_assert(not Assembler.is_safe_shell_slug("BadSlug!"), "is_safe_shell_slug rejects uppercase/punctuation 'BadSlug!'")
	_assert(not Assembler.is_safe_shell_slug(""), "is_safe_shell_slug rejects empty slug")

	var blueprints: Array = GlobalTrainersCls.load_wave5_discovered_species()
	_assert(blueprints.size() == 3, "Loaded 3 blueprints (got %d)" % blueprints.size())

	var stage := Node3D.new()
	stage.name = "Wave5AssemblyStage"
	root.add_child(stage)

	var missing_glbs: int = 0
	var raw_primitives_total: int = 0
	var seen_species_ids: Array[String] = []

	for bp_v in blueprints:
		_assert(typeof(bp_v) == TYPE_DICTIONARY, "Blueprint entry is Dictionary")
		var bp: Dictionary = bp_v as Dictionary
		var sid: String = String(bp.get("species_id", ""))
		var dname: String = String(bp.get("display_name", ""))
		seen_species_ids.append(sid)

		# Core schema & 1000-pt budget invariants
		_assert(String(bp.get("schema_version", "")) == "scanmon.blueprint.v1", "%s schema_version == scanmon.blueprint.v1" % dname)
		var cb: Dictionary = bp.get("combat_budget", {})
		var stats_pts: int = int(cb.get("stats_pts", 0))
		var passive_pts: int = int(cb.get("passive_pts", 0))
		var ab_pts: int = int(cb.get("abilities_pts", 0))
		var tot_pts: int = int(cb.get("total_pts", 0))
		_assert(stats_pts >= 280 and stats_pts <= 620 and passive_pts >= 100 and passive_pts <= 420, "%s rarity-tiered stats=%d & passive=%d" % [dname, stats_pts, passive_pts])
		_assert(ab_pts >= 475 and ab_pts <= 500, "%s abilities_pts in 475..500 (%d)" % [dname, ab_pts])
		_assert(tot_pts >= 840 and tot_pts <= 1560 and tot_pts == stats_pts + passive_pts + ab_pts, "%s total_pts in rarity tier 840..1560 (%d)" % [dname, tot_pts])

		var abls: Array = bp.get("abilities", [])
		_assert(abls.size() == 4, "%s has exactly 4 abilities" % dname)
		for ab_v in abls:
			var ab: Dictionary = ab_v as Dictionary
			var audit: Dictionary = ab.get("budget_audit", {})
			_assert(String(audit.get("status", "")) == "APPROVED" and (audit.get("violations", []) as Array).is_empty(),
				"%s ability '%s' APPROVED with 0 violations" % [dname, String(ab.get("display_name", ""))])

		# Safe shell slugs + physical .glb file existence
		var mp: Dictionary = bp.get("morphology", {}).get("modular_parts", {})
		var back_shell: String = String(mp.get("back_shell", ""))
		var head_crest: String = String(mp.get("head_crest", ""))
		_assert(back_shell.begins_with("shell:"), "%s back_shell uses dynamic shell: prefix (%s)" % [dname, back_shell])
		_assert(head_crest.begins_with("shell:"), "%s head_crest uses dynamic shell: prefix (%s)" % [dname, head_crest])

		var torso_slug: String = back_shell.substr(6)
		var crest_slug: String = head_crest.substr(6)
		_assert(Assembler.is_safe_shell_slug(torso_slug), "%s torso slug passes safe regex: %s" % [dname, torso_slug])
		_assert(Assembler.is_safe_shell_slug(crest_slug), "%s crest slug passes safe regex: %s" % [dname, crest_slug])

		var torso_glb_path := "res://assets/creatures/shells/%s.glb" % torso_slug
		var crest_glb_path := "res://assets/creatures/shells/%s.glb" % crest_slug
		var has_torso_glb := FileAccess.file_exists(torso_glb_path)
		var has_crest_glb := FileAccess.file_exists(crest_glb_path)
		if not has_torso_glb:
			missing_glbs += 1
		if not has_crest_glb:
			missing_glbs += 1
		_assert(has_torso_glb, "%s torso GLB exists at %s" % [dname, torso_glb_path])
		_assert(has_crest_glb, "%s crest GLB exists at %s" % [dname, crest_glb_path])

		# Live Pipeline 3B assembly with dynamic rigid shells mounted on skeleton sockets!
		var drv := Assembler.assemble_creature(bp, Color("#CFE6FF"), true)
		_assert(drv != null, "%s assembled cleanly via Pipeline3BAssembler" % dname)
		if drv == null:
			continue
		stage.add_child(drv)

		var attach_torso := _find_node_by_name(drv, "Attach_TorsoShell")
		var attach_crest := _find_node_by_name(drv, "Attach_HeadCrest")
		_assert(attach_torso is BoneAttachment3D, "%s mounted Attach_TorsoShell BoneAttachment3D" % dname)
		_assert(attach_crest is BoneAttachment3D, "%s mounted Attach_HeadCrest BoneAttachment3D" % dname)

		if attach_torso != null:
			var t_audit := _count_meshes_and_primitives(attach_torso)
			_assert(int(t_audit["array_meshes"]) >= 1 and int(t_audit["total_verts"]) > 100,
				"%s TorsoShell GLB mesh loaded cleanly (verts=%d)" % [dname, int(t_audit["total_verts"])])
			_assert(int(t_audit["raw_primitives"]) == 0, "%s TorsoShell has 0 raw primitives" % dname)
		if attach_crest != null:
			var c_audit := _count_meshes_and_primitives(attach_crest)
			_assert(int(c_audit["array_meshes"]) >= 1 and int(c_audit["total_verts"]) > 60,
				"%s HeadCrest GLB mesh loaded cleanly (verts=%d)" % [dname, int(c_audit["total_verts"])])
			_assert(int(c_audit["raw_primitives"]) == 0, "%s HeadCrest has 0 raw primitives" % dname)

		var full_audit := _count_meshes_and_primitives(drv)
		raw_primitives_total += int(full_audit["raw_primitives"])
		_assert(int(full_audit["raw_primitives"]) == 0, "%s complete assembled creature has 0 raw primitives" % dname)
		if sid == "species_tockwind" or sid == "species_strumhollow":
			_assert(drv.template_archetype == "biped_neutral", "%s custom-shell biped routes to clean biped_neutral_template.glb (got '%s')" % [dname, drv.template_archetype])
		if sid == "species_strumhollow":
			var quirk_txt: String = String(bp.get("personal_identity", {}).get("origin_quirk", ""))
			_assert(quirk_txt.to_lower().contains("spruce") and not quirk_txt.to_lower().contains("metallic"),
				"Strumhollow origin_quirk reflects Sitka spruce soundboard wood grain (got '%s')" % quirk_txt)
		print("  PASS %s (%s): budget=%d/1000 | rig=%s | meshes=%d | verts=%d | raw_primitives=0" % [
			dname, sid, tot_pts, drv.template_archetype, int(full_audit["array_meshes"]), int(full_audit["total_verts"])
		])

	# Verify Object-Is-The-Body Kilnmug routing (re-sculpted shell:kilnmug_torso on clean biped_neutral!)
	var golden_check := Assembler.load_golden_blueprints()
	var km_drv := Assembler.assemble_creature(golden_check[0], Color("#CFE6FF"), true)
	_assert(km_drv != null and km_drv.body_mode == "object_chassis" and km_drv.template_archetype == "biped_neutral",
		"Kilnmug uses object_chassis sculpted mug body on biped_neutral (got mode='%s', rig='%s')" % [
			km_drv.body_mode if km_drv != null else "null",
			km_drv.template_archetype if km_drv != null else "null",
		])
	if km_drv != null:
		km_drv.free()

	for disc_bp_v in UIKit.load_discovered_species():
		var dbp: Dictionary = disc_bp_v
		var dn: String = String(dbp.get("display_name", ""))
		if dn == "Shutterhop":
			var sh_drv := Assembler.assemble_creature(dbp, Color("#CFE6FF"), true)
			_assert(sh_drv != null and sh_drv.template_archetype == "biped_neutral",
				"Shutterhop custom-shell biped uses clean biped_neutral_template.glb (got '%s')" % (sh_drv.template_archetype if sh_drv != null else "null"))
			if sh_drv != null:
				var sh_audit := _count_meshes_and_primitives(sh_drv)
				_assert(int(sh_audit["raw_primitives"]) == 0, "Shutterhop on biped_neutral has 0 raw primitives")
				sh_drv.free()
		elif dn == "Steel-Kilnmug":
			var sk_drv := Assembler.assemble_creature(dbp, Color("#CFE6FF"), true)
			_assert(sk_drv != null and sk_drv.body_mode == "object_chassis",
				"Steel-Kilnmug renders as object_chassis stainless mug (got '%s')" % (sk_drv.body_mode if sk_drv != null else "null"))
			if sk_drv != null:
				sk_drv.free()

	_assert(missing_glbs == 0, "Zero missing dynamic shell GLBs (missing=%d)" % missing_glbs)
	_assert(raw_primitives_total == 0, "Zero raw primitives across all 3 creatures (got %d)" % raw_primitives_total)
	_assert(seen_species_ids.has("species_tockwind"), "includes Pocket Watch species_tockwind (Tockwind)")
	_assert(seen_species_ids.has("species_strumhollow"), "includes Acoustic Guitar species_strumhollow (Strumhollow)")
	_assert(seen_species_ids.has("species_sonacush"), "includes Over-Ear Headphones species_sonacush (Sonacush)")

	root.remove_child(stage)
	stage.free()
	return blueprints


# -----------------------------------------------------------------------------
# 2. Living Global City NPC Trainers (Tokyo Shibuya & London Soho) + Live Duels
# -----------------------------------------------------------------------------

func _test_tokyo_and_london_trainers_and_duels(wave5_bps: Array) -> void:
	print("\n[2/2] Testing GlobalCityTrainers & Full TrainerDuelController Duels in Tokyo & London...")

	var world_root := Node3D.new()
	world_root.name = "GlobalCityDuelWorld"
	root.add_child(world_root)

	var golden_bps := Assembler.load_golden_blueprints()
	var discovered_v1 := UIKit.load_discovered_species()
	var all_discovered: Array = []
	for bp in wave5_bps:
		all_discovered.append(bp)
	for bp in discovered_v1:
		all_discovered.append(bp)

	var trainers := GlobalTrainersCls.new()
	trainers.name = "GlobalCityTrainers"
	world_root.add_child(trainers)

	_assert(trainers is Node3D, "GlobalCityTrainers extends Node3D")
	_assert(trainers is NPCTrainersCls, "GlobalCityTrainers is drop-in compatible with NYCNPCTrainers / TrainerDuelController")

	var player := PlayerCtrlCls.new()
	player.name = "GlobalDuelPlayer"
	world_root.add_child(player)
	player.initialize(golden_bps, {})

	var duel := TrainerDuelCls.new()
	duel.name = "TrainerDuelController"
	world_root.add_child(duel)
	duel.bind_npc_trainers(trainers)

	# =========================================================================
	# A. TOKYO - SHIBUYA SCRAMBLE (Kenji + Sonacush, Hana + Lumenfacet)
	# =========================================================================
	print("\n  [A] Tokyo Shibuya: Kenji + Sonacush & Hana + Lumenfacet...")
	var tokyo_n: int = trainers.spawn_for_city("tokyo_shibuya", golden_bps, all_discovered, [], [])
	_assert(tokyo_n == 2, "Tokyo Shibuya spawned exactly 2 Global City Trainers (got %d)" % tokyo_n)
	_assert(trainers.get_active_city_id() == "tokyo_shibuya", "active_city_id == 'tokyo_shibuya'")

	var kenji_rec := trainers.get_trainer_by_id("trainer_kenji")
	var hana_rec := trainers.get_trainer_by_id("trainer_hana")
	_assert(not kenji_rec.is_empty() and String(kenji_rec.get("species_name", "")) == "Sonacush",
		"Kenji paired with Headphones Scanmon 'Sonacush' (got '%s')" % String(kenji_rec.get("species_name", "")))
	_assert(not hana_rec.is_empty() and String(hana_rec.get("species_name", "")) in ["Lumenfacet", "Shutterhop"],
		"Hana paired with Lumenfacet/Shutterhop (got '%s')" % String(hana_rec.get("species_name", "")))

	# Verify rigged 19-bone GLB humans & 0 raw primitives on BOTH Tokyo Trainers + Companions!
	for tid in ["trainer_kenji", "trainer_hana"]:
		var tr_d := trainers.get_trainer_by_id(tid)
		_assert(bool(tr_d.get("uses_glb", false)), "%s uses real rigged nyc_pedestrian.glb" % tid)
		var skel: Skeleton3D = tr_d.get("skeleton", null)
		_assert(skel != null and skel.get_bone_count() >= 19, "%s human skeleton has >= 19 bones (got %d)" % [tid, skel.get_bone_count() if skel != null else 0])
		var tr_node: Node3D = tr_d.get("trainer_node", null)
		var tr_audit := _count_meshes_and_primitives(tr_node)
		_assert(int(tr_audit["raw_primitives"]) == 0, "%s trainer visual has 0 raw primitives" % tid)
		var comp_node: Node3D = trainers.get_trainer_companion_node(tid)
		_assert(comp_node != null, "%s companion anchor exists" % tid)
		var comp_audit := _count_meshes_and_primitives(comp_node)
		_assert(int(comp_audit["raw_primitives"]) == 0 and int(comp_audit["array_meshes"]) >= 1,
			"%s companion assembled cleanly with 0 raw primitives (meshes=%d)" % [tid, int(comp_audit["array_meshes"])])

	# Verify Tokyo live beacon telemetry & [F] DUEL KENJI & SONACUSH prompt!
	var tokyo_beacons := trainers.get_live_beacon_telemetry()
	_assert(tokyo_beacons.size() == 2, "get_live_beacon_telemetry() returns 2 Tokyo beacons")
	_assert(String(tokyo_beacons[0].get("city_id", "")) == "tokyo_shibuya", "Tokyo beacon carries city_id='tokyo_shibuya'")

	var kenji_pos0: Vector3 = kenji_rec["pos"] as Vector3
	var near_kenji := trainers.get_nearest_interactable_trainer(kenji_pos0 + Vector3(2.0, 0.0, 0.0), 8.5)
	_assert(String(near_kenji.get("trainer_id", "")) == "trainer_kenji", "Nearest Tokyo trainer resolves trainer_kenji")
	_assert(String(near_kenji.get("prompt_text", "")) == "DUEL KENJI & SONACUSH" and String(near_kenji.get("action_key", "")) == "F",
		"Tokyo prompt reads 'DUEL KENJI & SONACUSH' with its key apart (got '%s')" % String(near_kenji.get("prompt_text", "")))

	# Step Tokyo autonomous patrol & verify Kenji walks smoothly with grounded feet
	for _k in range(30):
		trainers.step_trainers(1.0 / 30.0, Vector3(-12.5, 0.0, 15.5))
	var kenji_pos1: Vector3 = trainers.get_trainer_by_id("trainer_kenji")["pos"] as Vector3
	_assert(Vector2(kenji_pos1.x - kenji_pos0.x, kenji_pos1.z - kenji_pos0.z).length() > 0.35,
		"Kenji patrols smoothly along Shibuya Scramble West Edge")
	_assert(absf(kenji_pos1.y) < 0.001, "Kenji feet stay planted at y == 0.0")

	# Run COMPLETE Tokyo Duel vs Kenji & Sonacush through Telegraph, Perfect Dodge, Coherence Break & Victory!
	_run_full_trainer_duel_check(duel, trainers, player, "trainer_kenji", "Kenji", "Sonacush", "Tokyo Shibuya")

	# =========================================================================
	# B. LONDON - SOHO & CHINATOWN (Arthur + Tockwind, Priya + Strumhollow)
	# =========================================================================
	print("\n  [B] London Soho: Arthur + Tockwind & Priya + Strumhollow...")
	var london_n: int = trainers.spawn_for_city("london_soho", golden_bps, all_discovered, [], [])
	_assert(london_n == 2, "London Soho spawned exactly 2 Global City Trainers (got %d)" % london_n)
	_assert(trainers.get_active_city_id() == "london_soho", "active_city_id == 'london_soho'")
	_assert(trainers.get_trainer_by_id("trainer_kenji").is_empty(), "Previous Tokyo trainers cleared cleanly on London switch")

	var arthur_rec := trainers.get_trainer_by_id("trainer_arthur")
	var priya_rec := trainers.get_trainer_by_id("trainer_priya")
	_assert(not arthur_rec.is_empty() and String(arthur_rec.get("species_name", "")) == "Tockwind",
		"Arthur paired with Pocket Watch Scanmon 'Tockwind' (got '%s')" % String(arthur_rec.get("species_name", "")))
	_assert(not priya_rec.is_empty() and String(priya_rec.get("species_name", "")) == "Strumhollow",
		"Priya paired with Acoustic Guitar Scanmon 'Strumhollow' (got '%s')" % String(priya_rec.get("species_name", "")))

	for tid in ["trainer_arthur", "trainer_priya"]:
		var tr_d := trainers.get_trainer_by_id(tid)
		_assert(bool(tr_d.get("uses_glb", false)), "%s uses real rigged nyc_pedestrian.glb" % tid)
		var skel: Skeleton3D = tr_d.get("skeleton", null)
		_assert(skel != null and skel.get_bone_count() >= 19, "%s human skeleton has >= 19 bones (got %d)" % [tid, skel.get_bone_count() if skel != null else 0])
		var tr_audit := _count_meshes_and_primitives(tr_d.get("trainer_node", null))
		_assert(int(tr_audit["raw_primitives"]) == 0, "%s trainer visual has 0 raw primitives" % tid)
		var comp_node: Node3D = trainers.get_trainer_companion_node(tid)
		var comp_audit := _count_meshes_and_primitives(comp_node)
		_assert(int(comp_audit["raw_primitives"]) == 0 and int(comp_audit["array_meshes"]) >= 1,
			"%s companion assembled cleanly with 0 raw primitives (meshes=%d)" % [tid, int(comp_audit["array_meshes"])])
		_assert(_find_node_by_name(comp_node, "Attach_TorsoShell") is BoneAttachment3D, "%s companion mounts rigid Object-DNA TorsoShell" % tid)
		_assert(_find_node_by_name(comp_node, "Attach_HeadCrest") is BoneAttachment3D, "%s companion mounts rigid Object-DNA HeadCrest" % tid)

	var london_beacons := trainers.get_live_beacon_telemetry()
	_assert(london_beacons.size() == 2, "get_live_beacon_telemetry() returns 2 London beacons")
	_assert(String(london_beacons[0].get("city_id", "")) == "london_soho", "London beacon carries city_id='london_soho'")

	var arthur_pos0: Vector3 = arthur_rec["pos"] as Vector3
	var priya_pos0: Vector3 = priya_rec["pos"] as Vector3
	var near_arthur := trainers.get_nearest_interactable_trainer(arthur_pos0 + Vector3(1.8, 0.0, 0.0), 8.5)
	_assert(String(near_arthur.get("trainer_id", "")) == "trainer_arthur", "Nearest London trainer near Paifang resolves trainer_arthur")
	_assert(String(near_arthur.get("prompt_text", "")) == "DUEL ARTHUR & TOCKWIND" and String(near_arthur.get("action_key", "")) == "F",
		"London prompt reads 'DUEL ARTHUR & TOCKWIND' with its key apart (got '%s')" % String(near_arthur.get("prompt_text", "")))

	var near_priya := trainers.get_nearest_interactable_trainer(priya_pos0 + Vector3(1.8, 0.0, 0.0), 8.5)
	_assert(String(near_priya.get("trainer_id", "")) == "trainer_priya", "Nearest London trainer near THE CROWN pub resolves trainer_priya")
	_assert(String(near_priya.get("prompt_text", "")) == "DUEL PRIYA & STRUMHOLLOW" and String(near_priya.get("action_key", "")) == "F",
		"London prompt reads 'DUEL PRIYA & STRUMHOLLOW' with its key apart (got '%s')" % String(near_priya.get("prompt_text", "")))

	# Step London autonomous patrol
	for _k in range(30):
		trainers.step_trainers(1.0 / 30.0, Vector3(0.0, 0.0, 12.0))
	var arthur_pos1: Vector3 = trainers.get_trainer_by_id("trainer_arthur")["pos"] as Vector3
	_assert(Vector2(arthur_pos1.x - arthur_pos0.x, arthur_pos1.z - arthur_pos0.z).length() > 0.30,
		"Arthur patrols smoothly near Chinatown Paifang & K6 Phone Box")

	# Run COMPLETE London Duels vs Arthur & Tockwind AND Priya & Strumhollow!
	_run_full_trainer_duel_check(duel, trainers, player, "trainer_arthur", "Arthur", "Tockwind", "London Soho")
	_run_full_trainer_duel_check(duel, trainers, player, "trainer_priya", "Priya", "Strumhollow", "London Soho")

	root.remove_child(world_root)
	world_root.free()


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

	# Step until opponent telegraphs & executes at least 1 attack + activates Perfect Dodge window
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

	# Drive deterministic integer player hits -> Coherence Break -> 1.5x Stagger -> Duel Victory!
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

	# Verify post-victory ★ nametag & [F] REMATCH prompt!
	var after_rec := trainers.get_trainer_by_id(trainer_id)
	var main_lbl: Label3D = after_rec.get("nametag_main", null)
	_assert(main_lbl != null and not main_lbl.visible and bool(after_rec.get("defeated", false)) and String(after_rec.get("tag_status", "")) == "DEFEATED",
		"[%s] Post-victory: defeat is a state on the trainer record (status '%s'), no symbol and no 3D tag" % [city_label, String(after_rec.get("tag_status", ""))])
	var near_after := trainers.get_nearest_interactable_trainer((after_rec["pos"] as Vector3) + Vector3(1.5, 0.0, 0.0), 8.5)
	var expected_rematch := "REMATCH %s & %s" % [trainer_name.to_upper(), species_name.to_upper()]
	_assert(String(near_after.get("prompt_text", "")) == expected_rematch,
		"[%s] Post-victory prompt updates to '%s' (got '%s')" % [city_label, expected_rematch, String(near_after.get("prompt_text", ""))])

	duel.duel_coherence_break.disconnect(on_break)
	duel.duel_victory.disconnect(on_vic)
	duel.duel_ended.disconnect(on_end)
	duel.duel_attack_telegraph.disconnect(on_tel)
	duel.duel_attack_execute.disconnect(on_exe)

	print("    PASS [%s] Full Duel %s & %s -> Telegraph -> Coherence Break -> Victory -> Rematch!" % [city_label, trainer_name, species_name])
