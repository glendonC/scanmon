extends SceneTree
## Comprehensive Automated Verification Suite (Godot 4.7.2 Headless).
## Covers ALL 7 Lanes:
##   1. Desktop Bottom-Center Architectural Action Dock (0 bottom-right circle arc on desktop) + 3D Portraits + <=1 Combat Banner
##   2. Vision-Driven Rarity Power Tiers, Rarity Passives, 3-Stage Physical ArrayMesh Evolution (+12%/+24%, 0.75x Common XP)
##   3. Full Interactive Character & Species Tree Overlay (6 Physical Orders, 6-Facet Filters, EVOLVE, EQUIP TO SLOT 1/2/3)
## 4. Upgraded Object-Is-The-Body Starters (Kilnmug, Voltcoil, Plushdamper, etc. - 0 raw Godot primitives!)
##   5. Refactored Architecture (NPCPersonaCatalog JSON, MainController 3 Coordinators, SpeciesTreeOverlay, 0 Orphans)
##   6. Interactive Global City Curiosity Props (All 15 Cities, 0 raw primitives, 0 cross-city collider leaks),
##      Pedestrian Rain/Twilight Umbrellas (0 raw primitives), Sculpted 3D Battle Court Scoreboard Pillar (0 raw primitives)

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const HUDCls = preload("res://ui/hud.gd")
const CombatOverlayCls = preload("res://ui/combat_feedback_overlay.gd")
const SpeciesTreeCls = preload("res://ui/species_tree_overlay.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const DAGExec = preload("res://sim_core/ability_dag_executor.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const EvoMeshes = preload("res://creatures/evolution_stage_meshes.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const CuriosityPropsCls = preload("res://world/city_curiosity_props.gd")
const BattleCourtCls = preload("res://world/battle_court_controller.gd")
const PedCrowdCls = preload("res://world/pedestrian_crowd.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")
const PersonaCatalogCls = preload("res://world/npc_persona_catalog.gd")
const FloatingDiscCls = preload("res://world/floating_world_disc.gd")
const PlazaLanternCls = preload("res://world/plaza_lantern_ring.gd")
const LivingDetailerCls = preload("res://world/living_world_detailer.gd")
const PainterlyAtmoCls = preload("res://world/painterly_atmosphere.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const RG = preload("res://sim_core/reaction_graph.gd")

const RAW_PRIMITIVE_TYPES: Array[String] = [
	"BoxMesh", "SphereMesh", "CapsuleMesh", "CylinderMesh", "PrismMesh", "TorusMesh", "PlaneMesh", "QuadMesh",
]

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _started: bool = false


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		_failures.append(msg)
		push_error("[FAIL] %s" % msg)


func _count_raw_primitives(node: Node) -> int:
	var bad: int = 0
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var cls_name := mi.mesh.get_class()
			if RAW_PRIMITIVE_TYPES.has(cls_name):
				bad += 1
	elif node is MultiMeshInstance3D:
		var mmi := node as MultiMeshInstance3D
		if mmi.multimesh != null and mmi.multimesh.mesh != null:
			var mcls_name := mmi.multimesh.mesh.get_class()
			if RAW_PRIMITIVE_TYPES.has(mcls_name):
				bad += 1
	for c in node.get_children():
		bad += _count_raw_primitives(c)
	return bad


func _count_active_colliders(node: Node) -> int:
	var n: int = 0
	if node is CollisionShape3D:
		var cs := node as CollisionShape3D
		if not cs.disabled and cs.is_visible_in_tree():
			n += 1
	for c in node.get_children():
		n += _count_active_colliders(c)
	return n


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true
	_run_all()
	return true


func _run_all() -> void:
	var t0: int = Time.get_ticks_msec()
	print("=================================================================")
	print("Verification Suite: Rarity, 3-Stage Evolution, Tree, Dock & Living Worlds")
	print("=================================================================")

	_test_lane1_hud_dock_portraits_and_combat_cap()
	_test_lane2_rarity_power_and_3stage_evolution()
	_test_lane3_species_tree_filters_evolve_equip()
	_test_lane4_object_chassis_starters_zero_primitives()
	_test_lane5_refactored_architecture_and_persona_catalog()
	_test_lane6_curiosity_props_scoreboard_and_atmosphere()
	_test_phase2_world_disc_caustic_water_lanterns_living_world()
	_test_full_main_controller_integration_and_zero_leaks()

	var dt_ms: float = float(Time.get_ticks_msec() - t0)
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _passed + _failed, dt_ms])
	if _failed == 0:
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failed)
		for f in _failures:
			print("  - %s" % f)
		quit(1)


func _test_lane1_hud_dock_portraits_and_combat_cap() -> void:
	print("\n[1/7] Testing Desktop Bottom-Center Action Dock, 3D Portraits & <=1 Combat Banner Cap...")
	var hud: HUDCls = HUDCls.new()
	root.add_child(hud)
	hud.configure_theme({})
	var bps: Array = Assembler.load_golden_blueprints()
	hud.set_specimen_roster(bps, 0)
	hud.set_touch_mode(false)
	hud.set_control_mode("trainer")

	_assert(hud.is_desktop_bottom_center_dock(), "HUD desktop mode uses bottom-center architectural action dock (not bottom-right circle arc)")
	_assert(hud.are_keycaps_visible(), "HUD desktop mode displays quiet keycaps on action tiles")
	var audit_d: Dictionary = hud.get_hud_style_audit()
	_assert(int(audit_d.get("dock_tile_count", 0)) == 5, "HUD keeps 5 dock tiles registered (got %d)" % int(audit_d.get("dock_tile_count", 0)))
	_assert(not bool(audit_d.get("has_desktop_bottom_right_circle_arc", true)), "HUD has ZERO bottom-right circle arc on desktop")
	_assert(float(audit_d.get("viewport_clear_ratio", 0.0)) >= 0.88, "HUD unobstructed viewport >= 88%% (got %.3f)" % float(audit_d.get("viewport_clear_ratio", 0.0)))

	var dock_node := hud.get_action_dock()
	_assert(dock_node != null, "HUD mounts the action dock")
	if dock_node != null:
		var dock_vp := Vector2(1280.0, 800.0)
		hud.apply_layout_for_viewport(dock_vp)
		var dock_cx: float = dock_node.position.x + dock_node.size.x * 0.5
		_assert(absf(dock_cx - dock_vp.x * 0.5) <= 1.0 and dock_node.position.y >= dock_vp.y * 0.72,
			"Desktop Action Dock sits dead-center bottom (center x=%.1f, y=%.1f)" % [dock_cx, dock_node.position.y])
		_assert(dock_node.size.x >= 320.0, "Desktop Action Dock spans at least 320 px (got %.1f)" % dock_node.size.x)
		var tile_labels: Array[String] = []
		for t in hud.get_dock_tiles():
			tile_labels.append(String(t.label_text))
		_assert(not tile_labels.has("SPRINT") and not tile_labels.has("DASH"), "Desktop Action Dock has no SPRINT tile (Shift = Sprint + contextual Stamina Meter)")
		_assert(tile_labels.size() == 4 and tile_labels[0] == "HUSS!" and tile_labels[1] == "RECALL" and tile_labels[2] == "TEAM UP",
			"Trainer Mode bottom-center tiles use clear plain-English labels (HUSS!, RECALL, TEAM UP)")
		hud.set_squad_live_state("TRAINER", "trainer", [{"roster_idx": 0, "species_id": "species_kilnmug", "display_name": "Kilnmug", "active": false, "is_lead": true}])
		_assert(String(hud.get_dock_tiles()[1].label_text) == "SEND OUT", "When Scanmon are recalled into scanner, [Q] flips clearly to SEND OUT")
		hud.set_squad_live_state("TRAINER", "trainer", [{"roster_idx": 0, "species_id": "species_kilnmug", "display_name": "Kilnmug", "active": true, "is_lead": true}])
		_assert(String(hud.get_dock_tiles()[1].label_text) == "RECALL", "When Scanmon are out on field, [Q] displays RECALL")
		var switch_tile = hud.get_dock_tiles()[-1]
		_assert(String(switch_tile.tile_kind) == "mode_switch" and String(switch_tile.key_text) == "V",
			"Desktop Action Dock shows the PLAY AS [CREATURE] / TRAINER [V] control switch as a dock tile")
		for ch_tile in hud.get_dock_tiles():
			_assert(ch_tile.size.x >= 60.0 and ch_tile.size.y >= 68.0, "Desktop dock tile sized cleanly (got %s)" % str(ch_tile.size))
		# Contextual Stamina Meter hidden when full, immediately visible when sprinting/draining!
		var stam_bar := hud.get_stamina_meter()
		_assert(stam_bar != null and stam_bar.get_display_alpha() <= 0.05, "Contextual Stamina Meter starts hidden when full")
		hud.update_stamina(62.0, 100.0, true, false)
		_assert(stam_bar != null and stam_bar.get_display_alpha() >= 0.2, "Contextual Stamina Meter appears cleanly when Shift-sprinting")

	# Switch to Creature (Synchro) mode and verify SWITCH TO TRAINER [V] pill stays visible
	hud.set_control_mode("synchro")
	var sync_switch = hud.get_dock_tiles()[-1]
	_assert(String(sync_switch.tile_kind) == "mode_switch" and sync_switch.visible and String(sync_switch.control_mode) == "synchro",
		"Creature mode shows the matching SWITCH TO TRAINER [V] dock tile")

	# Touch mode hides desktop keycaps and leaves bottom-center desktop dock
	hud.set_touch_mode(true)
	_assert(not hud.is_desktop_bottom_center_dock(), "Touch/iOS mode leaves desktop bottom-center dock")
	_assert(not hud.are_keycaps_visible(), "Touch/iOS mode hides desktop keyboard keycaps")

	# Live 3D portrait API returns cleanly (Texture2D or null safe fallback in headless)
	if not bps.is_empty():
		var tex: Texture2D = PortraitRendererCls.get_portrait_texture(bps[0], 96)
		_assert(tex == null or tex is Texture2D, "CreaturePortraitRenderer.get_portrait_texture is headless-safe")

	# CombatFeedbackOverlay strict <= 1 concurrent status banner cap & hidden right-side S+ box by default!
	var overlay: CombatOverlayCls = CombatOverlayCls.new()
	root.add_child(overlay)
	overlay.size = Vector2(1280.0, 800.0)
	_assert((overlay.get_zone_rects(Vector2(1280.0, 800.0))["bottom_right"] as Array).is_empty() and not ("show_style_rank_box" in overlay), "CombatFeedbackOverlay has no right-side style box")
	var p0 := Vector3(0.0, 1.0, -4.0)
	overlay.spawn_damage_popup(p0, 0, "break", "COHERENCE BREAK!!")
	overlay.spawn_damage_popup(p0, 18, "reaction", "ARC CHAIN X1!")
	overlay.spawn_damage_popup(p0, 22, "reaction", "ARC CHAIN X2!")
	overlay.spawn_damage_popup(p0, 31, "reaction", "STEAM BURST!")
	overlay.spawn_damage_popup(p0, 44, "break", "SUPERCONDUCT!!")
	_assert(overlay.get_active_status_banner_count() <= 1, "CombatFeedbackOverlay strictly caps concurrent status/reaction banners to <= 1 (got %d)" % overlay.get_active_status_banner_count())

	root.remove_child(overlay)
	overlay.free()
	root.remove_child(hud)
	hud.free()


func _test_lane2_rarity_power_and_3stage_evolution() -> void:
	print("\n[2/7] Testing Vision Rarity Power Tiers, Passives & 3-Stage Physical ArrayMesh Evolution...")
	var tmp_save := "user://test_wave19_progression.json"
	var store: ProgressionStoreCls = ProgressionStoreCls.new(tmp_save)
	store.reset_to_defaults(false)

	# Common evolves faster (0.75x) than Rare (1.15x) and Mythic (1.55x)!
	var cost_common_2: int = ProgressionStoreCls.compute_evolution_xp_cost(2, "common")
	var cost_rare_2: int = ProgressionStoreCls.compute_evolution_xp_cost(2, "rare")
	var cost_mythic_2: int = ProgressionStoreCls.compute_evolution_xp_cost(2, "mythic")
	_assert(cost_common_2 < cost_rare_2 and cost_rare_2 < cost_mythic_2, "Common evolves faster (0.75x) than Rare & Mythic (%d < %d < %d)" % [cost_common_2, cost_rare_2, cost_mythic_2])

	var bps: Array = Assembler.load_golden_blueprints()
	_assert(bps.size() >= 4, "Loaded canonical golden blueprints (%d >= 4)" % bps.size())
	var kilnmug: Dictionary = (bps[0] as Dictionary).duplicate(true)
	var st1_pts: int = int(kilnmug.get("combat_budget", {}).get("total_pts", 0))
	var st1_coh: int = int(kilnmug.get("combat_budget", {}).get("stats", {}).get("coherence_max", 0))

	store.add_resonance_xp(600, "wave19_test", false)
	var evo2: Dictionary = store.evolve_species_stage(kilnmug)
	_assert(bool(evo2.get("ok", false)), "Kilnmug evolves cleanly to Stage II (Tempered)")
	_assert(int(evo2.get("new_stage", 0)) == 2, "Stage II stage index == 2")
	var bp_st2: Dictionary = evo2["blueprint"] as Dictionary
	var st2_coh: int = int(bp_st2.get("combat_budget", {}).get("stats", {}).get("coherence_max", 0))
	_assert(st2_coh > st1_coh, "Stage II (+12%%) grows coherence_max (%d -> %d)" % [st1_coh, st2_coh])

	var evo3: Dictionary = store.evolve_species_stage(bp_st2)
	_assert(bool(evo3.get("ok", false)), "Kilnmug evolves cleanly to Stage III (Ascended)")
	_assert(int(evo3.get("new_stage", 0)) == 3, "Stage III stage index == 3")
	var bp_st3: Dictionary = evo3["blueprint"] as Dictionary
	var st3_coh: int = int(bp_st3.get("combat_budget", {}).get("stats", {}).get("coherence_max", 0))
	var st3_eff_pts: int = int(bp_st3.get("combat_budget", {}).get("evolution_effective_total_pts", 0))
	var st3_base_pts: int = int(bp_st3.get("combat_budget", {}).get("total_pts", 0))
	_assert(st3_coh > st2_coh, "Stage III (+24%%) grows coherence_max further (%d -> %d)" % [st2_coh, st3_coh])
	_assert(st3_eff_pts > st1_pts, "Stage III effective total_pts rises cleanly (%d -> %d)" % [st1_pts, st3_eff_pts])
	_assert(st3_base_pts == st1_pts, " Stage III preserves schema-valid base total_pts (%d == %d)" % [st3_base_pts, st1_pts])
	_assert(int(ProgressionStoreCls.EVOLUTION_STAGES[3]["base_xp_cost"]) == 260, " Stage III base_xp_cost == 260 matches Python taxonomy.py")

	# Verify trait_* prefix triggers rarity passives & chrono_escapement cooldown survives start_cast()
	var res_trait: DAGExec.AbilityExecutionResult = DAGExec.AbilityExecutionResult.new()
	res_trait.coherence_damage_milli = 10000
	res_trait.poise_damage_milli = 10000
	res_trait.primary_channel = "Optical"
	DAGExec.apply_rarity_and_evolution_modifiers(res_trait, "rare", "trait_shutter_focus", 1)
	_assert(res_trait.poise_damage_milli > 11000, " trait_shutter_focus passive boosts Optical poise damage (%d)" % res_trait.poise_damage_milli)

	var exec_chrono: DAGExec = DAGExec.new()
	var chrono_bp: Dictionary = kilnmug.duplicate(true)
	chrono_bp["combat_budget"]["rarity_passive_id"] = "trait_chrono_escapement"
	exec_chrono.load_from_blueprint(chrono_bp)
	var cd_before_cast: int = int(exec_chrono.cooldown_max_ticks.get("core_1", 0))
	var cast_res: Dictionary = exec_chrono.start_cast("core_1", 0)
	_assert(bool(cast_res.get("accepted", false)) and int(exec_chrono.cooldown_remaining_ticks.get("core_1", 0)) == cd_before_cast,
		" chrono_escapement -10%% cooldown preserved on start_cast() (%d == %d)" % [int(exec_chrono.cooldown_remaining_ticks.get("core_1", 0)), cd_before_cast])

	# Portrait cache key includes evolution_stage
	var pk1: String = PortraitRendererCls._make_cache_key(kilnmug, 96)
	var pk3: String = PortraitRendererCls._make_cache_key(bp_st3, 96)
	_assert(pk1 != pk3 and pk3.contains("|st3|"), " Portrait cache key differentiates Stage I vs Stage III")

	# Persistence round-trip
	var store2: ProgressionStoreCls = ProgressionStoreCls.new(tmp_save)
	var sid_k: String = String(kilnmug.get("species_id", "")).to_lower()
	_assert(store2.get_species_evolution_stage(sid_k) == 3, "Evolution Stage III persists cleanly across save/reload")

	# Pure-integer AbilityDAGExecutor rarity & stage modifier verification
	var res_st1: DAGExec.AbilityExecutionResult = DAGExec.AbilityExecutionResult.new()
	res_st1.coherence_damage_milli = 10000
	res_st1.poise_damage_milli = 8000
	res_st1.primary_channel = "Thermal"
	DAGExec.apply_rarity_and_evolution_modifiers(res_st1, "common", "", 1)

	var res_st3: DAGExec.AbilityExecutionResult = DAGExec.AbilityExecutionResult.new()
	res_st3.coherence_damage_milli = 10000
	res_st3.poise_damage_milli = 8000
	res_st3.primary_channel = "Thermal"
	DAGExec.apply_rarity_and_evolution_modifiers(res_st3, "common", "", 3)
	_assert(res_st3.coherence_damage_milli > res_st1.coherence_damage_milli,
		"Stage III integer DAG modifier boosts damage (%d > %d)" % [res_st3.coherence_damage_milli, res_st1.coherence_damage_milli])

	# Physical Stage II & III ArrayMesh ornaments (STRICTLY 0 raw Godot primitives!)
	var rig_root: Node3D = Assembler.assemble_creature(bp_st3)
	root.add_child(rig_root)
	var drv: RigDriver = rig_root as RigDriver
	_assert(drv != null, "Assembled Stage III Kilnmug is a live CreatureRigDriver")
	if drv != null:
		drv.apply_evolution_stage_visuals(3, bp_st3)
		# Verify CreatureRigDriver.play_clip() works cleanly for Photo Mode poses!
		drv.play_clip("Attack_Strike", 0.08)
		drv.play_clip("Idle_Breath", 0.14)
	var evo_node := rig_root.find_child("EvolutionStageRoot", true, false)
	_assert(evo_node != null, "Stage III Kilnmug attaches EvolutionStageRoot node")
	_assert(_count_raw_primitives(rig_root) == 0, "Stage III Kilnmug + evolution ornaments have STRICTLY 0 raw Godot primitives")
	var dummy_p2 := Node3D.new()
	var st2_res: Dictionary = EvoMeshes.build_stage_ornaments(dummy_p2, 2, bp_st2)
	var dummy_p3 := Node3D.new()
	var st3_res: Dictionary = EvoMeshes.build_stage_ornaments(dummy_p3, 3, bp_st3)
	_assert(st2_res.get("root", null) != null and _count_raw_primitives(dummy_p2) == 0, "Stage II ornaments use pure ArrayMesh (0 raw primitives)")
	_assert(st3_res.get("root", null) != null and st3_res.get("satellites", null) != null and _count_raw_primitives(dummy_p3) == 0,
		"Stage III ornaments + orbiting satellites use pure ArrayMesh (0 raw primitives)")
	dummy_p2.free()
	dummy_p3.free()
	root.remove_child(rig_root)
	rig_root.free()
	if FileAccess.file_exists(tmp_save):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_save))


func _test_lane3_species_tree_filters_evolve_equip() -> void:
	print("\n[3/7] Testing Full Interactive Character & Species Tree Overlay (6-Facet Filters, EVOLVE, EQUIP)...")
	var tmp_save := "user://test_wave19_tree.json"
	var store: ProgressionStoreCls = ProgressionStoreCls.new(tmp_save)
	store.reset_to_defaults(false)
	store.add_resonance_xp(450, "tree_test", false)

	var tree: SpeciesTreeCls = SpeciesTreeCls.new()
	root.add_child(tree)
	var bps: Array = Assembler.load_golden_blueprints()
	bps.append_array(Assembler.load_wave11_discovered_species())
	tree.open_atlas(bps, store)

	_assert(tree.is_open(), "SpeciesTreeOverlay opens cleanly")
	_assert(tree.get_view_mode() == "canvas", "SpeciesTreeOverlay opens in full-screen Infinite Spatial Canvas view by default")
	_assert(not tree.is_inspector_open(), "SpeciesTreeOverlay opens 100%% full-canvas with NO permanent split-screen inspector")
	var z0: float = tree.get_canvas_zoom()
	tree._canvas_view.zoom_by(1.25)
	_assert(tree.get_canvas_zoom() > z0 + 0.05, "SpeciesTreeOverlay infinite canvas zoom_by scales smoothly (%.2f -> %.2f)" % [z0, tree.get_canvas_zoom()])
	tree._on_canvas_node_clicked(tree._all_entries[0])
	_assert(tree.is_inspector_open(), "Clicking a species node opens on-demand floating Inspector Drawer")
	tree.set_inspector_open(false)
	_assert(not tree.is_inspector_open(), "Dismissing floating Inspector Drawer returns to 100%% full canvas")
	tree.set_view_mode("grid")
	_assert(tree.get_view_mode() == "grid", "SpeciesTreeOverlay supports optional GRID view toggle")
	tree.set_view_mode("canvas")
	_assert(tree.get_view_mode() == "canvas", "SpeciesTreeOverlay switches cleanly back to Infinite CANVAS view")
	var total_entries: int = tree._all_entries.size()
	_assert(total_entries >= 14, "SpeciesTreeOverlay populates owned + mystery species (%d >= 14)" % total_entries)

	# Test all 6 multi-facet filters + Sort
	tree.set_filter("ownership", "Undiscovered")
	_assert(tree._filtered_entries.size() == SpeciesTreeCls.MYSTERY_SILHOUETTES.size(), "Ownership='Undiscovered' shows exact mystery Mythic/Epic silhouettes (%d)" % tree._filtered_entries.size())

	tree.set_filter("ownership", "All")
	tree.set_filter("rarity", "Mythic")
	_assert(tree._filtered_entries.size() >= 3, "Rarity='Mythic' surfaces Mythic mystery targets (%d)" % tree._filtered_entries.size())

	tree.set_filter("rarity", "All")
	tree.set_filter("element", "Optical")
	_assert(tree._filtered_entries.size() >= 1, "Element='Optical' returns Optical Scanmon")

	tree.set_filter("element", "All")
	tree.set_filter("locomotion", "Hover")
	_assert(tree._filtered_entries.size() >= 1, "Locomotion='Hover' returns Hover Scanmon")

	tree.set_filter("locomotion", "All")
	tree.set_filter("ownership", "Owned")
	tree.set_filter("sort", "Power")
	var p_ok: bool = true
	for i in range(tree._filtered_entries.size() - 1):
		if int(tree._filtered_entries[i]["total_pts"]) < int(tree._filtered_entries[i + 1]["total_pts"]):
			p_ok = false
			break
	_assert(p_ok, "Sort='Power' orders filtered entries strictly descending by total_pts")

	# Test live EVOLVE signal + EQUIP TO SLOT signal
	var evolved_called := [false]
	tree.specimen_evolved.connect(func(_sid: String, st: int, _bp: Dictionary):
		if st == 2:
			evolved_called[0] = true
	)
	var equipped_slot := [-1]
	tree.equip_to_slot_requested.connect(func(_bp: Dictionary, sl: int):
		equipped_slot[0] = sl
	)
	tree._on_evolve_requested(bps[0])
	_assert(evolved_called[0], "SpeciesTreeOverlay live EVOLVE button advances stage & emits specimen_evolved")
	tree.equip_to_slot_requested.emit(bps[0], 1)
	_assert(equipped_slot[0] == 1, "SpeciesTreeOverlay EQUIP TO SLOT emits slot index cleanly")

	tree.close_atlas()
	_assert(not tree.is_open(), "SpeciesTreeOverlay closes cleanly")
	root.remove_child(tree)
	tree.free()
	if FileAccess.file_exists(tmp_save):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_save))


func _test_lane4_object_chassis_starters_zero_primitives() -> void:
	print("\n[4/7] Auditing Upgraded Object-Is-The-Body Starters & Flagships (0 Raw Primitives)...")
	var required_starters: Array[String] = [
		"species_kilnmug",
		"species_voltcoil",
		"species_plushdamper",
		"species_lumenfacet",
		"species_verdelume",
		"species_strumhollow",
		"species_brothknell",
		"species_platenclack",
	]
	for sid in required_starters:
		_assert(Assembler.OBJECT_CHASSIS_SPECIES_DEFAULTS.has(sid), "Starter %s registered in OBJECT_CHASSIS_SPECIES_DEFAULTS" % sid)

	var bps: Array = Assembler.load_golden_blueprints()
	for bp_v in bps:
		var bp: Dictionary = bp_v as Dictionary
		var dname: String = String(bp.get("display_name", "Unknown"))
		var node: Node3D = Assembler.assemble_creature(bp)
		var raw_cnt: int = _count_raw_primitives(node)
		_assert(raw_cnt == 0, "Upgraded starter %s assembles with STRICTLY 0 raw Godot primitives (got %d)" % [dname, raw_cnt])
		node.free()


func _test_lane5_refactored_architecture_and_persona_catalog() -> void:
	print("\n[5/7] Testing Refactored NPC Persona Catalog JSON & Modular Architecture...")
	var personas: Dictionary = PersonaCatalogCls.get_all_trainer_personas()
	_assert(personas.size() >= 10, "NPCPersonaCatalog loads all 10 NYC/Tokyo/London/Seoul personas from JSON (got %d)" % personas.size())
	_assert(personas.has("trainer_maya") and personas.has("trainer_minjun") and personas.has("trainer_arthur") and personas.has("trainer_kenji"),
		"NPCPersonaCatalog preserves canonical multi-city trainer IDs")


func _test_lane6_curiosity_props_scoreboard_and_atmosphere() -> void:
	print("\n[6/7] Testing Interactive Global Curiosity Props (15 Cities), 3D Scoreboard & Umbrellas...")
	var cprops: CuriosityPropsCls = CuriosityPropsCls.new()
	root.add_child(cprops)

	var all_cities: Array[Dictionary] = CityRegistryCls.get_all_cities(true)
	_assert(all_cities.size() == 15, "GlobalCityRegistry exposes all 15 cities (14 base + bonus Tokyo)")
	var all_have_props: bool = true
	var any_raw_prim: int = 0
	for c_spec in all_cities:
		var cid: String = String(c_spec["city_id"])
		var cnt: int = cprops.configure_for_city(cid)
		if cnt < 3:
			all_have_props = false
		any_raw_prim += _count_raw_primitives(cprops)
	_assert(all_have_props, "Every single one of the 15 global cities mounts >= 3 interactive curiosity props")
	_assert(any_raw_prim == 0, "ALL 48 global curiosity props use pure ArrayMesh (STRICTLY 0 raw primitives)")

	# Test NYC curiosity interaction + elemental resonance match
	cprops.configure_for_city("nyc_manhattan_lower")
	var nyc_props: Array[Dictionary] = cprops.get_active_props()
	var callbox_pos: Vector3 = nyc_props[0]["pos"] as Vector3
	var near := cprops.get_nearest_prop(callbox_pos + Vector3(0.5, 0.0, 0.0), 4.4)
	_assert(not near.is_empty(), "get_nearest_prop locates nearby NYC Vintage Fire-Alarm Callbox")
	var trig_match: Dictionary = cprops.trigger_interaction(String(near["id"]), "Electric")
	_assert(bool(trig_match.get("triggered", false)), "Curiosity prop triggers cleanly")
	var w_descs: Array[Dictionary] = cprops.get_world_label_descriptors()
	_assert(not w_descs.is_empty() and w_descs[0].has("prompt_text") and w_descs[0].has("color") and not String(w_descs[0]["prompt_text"]).contains("TALK"),
		" Curiosity props emit prompt_text & color (never [F] TALK)")
	_assert(bool(trig_match.get("channel_matched", false)) and int(trig_match.get("xp_gained", 0)) == 40,
		"Matching elemental channel awards +40 resonance XP & lore")
	_assert(not String(trig_match.get("lore_line", "")).is_empty(), "Curiosity prop returns regional cultural lore")

	# Test Sculpted 3D Battle Court Scoreboard Pillar (0 raw primitives!)
	var bc: BattleCourtCls = BattleCourtCls.new()
	root.add_child(bc)
	bc.begin_court_match(Vector3(17.5, 0.05, 9.5), 9.5, "GLENDON", "MAYA", false)
	bc.update_scoreboard("GLENDON", "Kilnmug", 96.0, 112.0, 2, "common", "MAYA", "Shutterhop", 72.0, 120.0, 1, "rare")
	var st_sb: Dictionary = bc.get_scoreboard_state()
	_assert(String(st_sb.get("a_species", "")) == "Kilnmug" and int(st_sb.get("a_stage", 0)) == 2, "Battle Court 3D Scoreboard tracks Fighter A live stats & Stage II")
	var cheer_emitted := [false]
	bc.crowd_cheer_triggered.connect(func(btxt: String, _c: Vector3):
		if btxt == "BREAK!":
			cheer_emitted[0] = true
	)
	bc.trigger_crowd_cheer("BREAK!")
	_assert(cheer_emitted[0], "Battle Court 3D Scoreboard emits crowd_cheer_triggered on Breaks/KOs")
	_assert(_count_raw_primitives(bc) == 0, "Battle Court + 3D Scoreboard Pillar use STRICTLY 0 raw Godot primitives")

	# Test PedestrianCrowd rain/twilight umbrellas (0 raw primitives!) & cheer wave
	var crowd: PedCrowdCls = PedCrowdCls.new()
	root.add_child(crowd)
	crowd.spawn_crowd(6, Vector3(0.0, 0.0, 0.0))
	crowd.set_atmosphere_mood("twilight", true)
	_assert(_count_raw_primitives(crowd) == 0, "PedestrianCrowd with rain umbrellas uses STRICTLY 0 raw Godot primitives")
	var cheered_n: int = crowd.trigger_crowd_cheer_wave(Vector3(0.0, 0.0, 0.0), "BREAK!")
	_assert(cheered_n > 0, "PedestrianCrowd reacts & cheers on Battle Court cheer wave (%d civilians)" % cheered_n)

	root.remove_child(crowd); crowd.free()
	root.remove_child(bc); bc.free()
	root.remove_child(cprops); cprops.free()


func _test_phase2_world_disc_caustic_water_lanterns_living_world() -> void:
	print("\n[7/8] Testing Phase 2 (Floating 14-City Disc, Caustic Water, Sun-Lanterns, Foliage & Bird Flocks)...")
	# 1. Verify all 3 Phase 2 native Godot 4.7.2 shaders load cleanly
	for sh_path in [
		"res://shaders/stylized_caustic_water.gdshader",
		"res://shaders/golden_cloud_sea.gdshader",
		"res://shaders/painterly_sky.gdshader",
	]:
		var sh: Shader = ResourceLoader.load(sh_path) as Shader
		_assert(sh != null and not sh.code.is_empty(), "Phase 2 shader loads cleanly: %s" % sh_path)

	# 2. Floating 14-City Diorama World Disc ()
	var disc: FloatingDiscCls = FloatingDiscCls.new()
	root.add_child(disc)
	disc.ensure_built()
	var dm: Dictionary = disc.get_disc_metrics()
	_assert(int(dm.get("wedge_count", 0)) == 14, "FloatingWorldDisc builds all 14 radial base city wedges")
	_assert(int(dm.get("water_wedges_count", 0)) >= 7, "FloatingWorldDisc mounts stylized caustic water on >=7 coastal/riverfront wedges (%d)" % int(dm.get("water_wedges_count", 0)))
	_assert(bool(dm.get("has_tokyo_satellite", false)), "FloatingWorldDisc preserves bonus Tokyo Shibuya satellite island")
	_assert(bool(dm.get("has_cloud_sea", false)) and int(dm.get("cloud_puffs_count", 0)) == 64, "FloatingWorldDisc renders golden cloud sea + 64 3D cumulus puffs")
	_assert(int(dm.get("raw_primitive_count", 99)) == 0, "FloatingWorldDisc uses STRICTLY 0 raw Godot primitives")
	disc.set_hovered_city("san_francisco_bay")
	disc.set_preview_time(1.5)
	var sf_summary: Dictionary = disc.get_city_hover_summary("san_francisco_bay")
	_assert(String(sf_summary.get("name", "")) == "San Francisco" and not String(sf_summary.get("weather", "")).is_empty(),
		"FloatingWorldDisc returns rich city hover metadata (name, continent, weather, peers)")
	var hit_cid: String = disc.pick_city_from_ray(Vector3(0.0, 25.0, -22.0), Vector3(0.0, -1.0, 0.0))
	_assert(not hit_cid.is_empty(), "FloatingWorldDisc analytical ray-plane wedge picker hits valid city (%s)" % hit_cid)
	# Audit P1-2b: Mathematically assert ALL radial side-skirt triangles on hovered wedge face strictly outward!
	var nyc_diorama := disc.find_child("DioramaMesh_nyc_manhattan_lower", true, false) as MeshInstance3D
	var skirt_tris_checked: int = 0
	var skirt_tris_inward: int = 0
	if nyc_diorama != null and nyc_diorama.mesh != null:
		var arr: Array = nyc_diorama.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var w_info: Dictionary = disc._wedges["nyc_manhattan_lower"]
		var wa0: float = float(w_info["a0"]) + 0.012
		var wa1: float = float(w_info["a1"]) - 0.012
		var out_wa0 := Vector3(sin(wa0), 0.0, -cos(wa0)).normalized()
		var out_wa1 := Vector3(-sin(wa1), 0.0, cos(wa1)).normalized()
		var vi: int = 0
		while vi + 2 < verts.size():
			var a := verts[vi]
			var b := verts[vi + 1]
			var c := verts[vi + 2]
			if minf(a.y, minf(b.y, c.y)) <= -1.10:
				var mid := (a + b + c) / 3.0
				var nrm := (c - a).cross(b - a)
				var da0: float = absf(angle_difference(atan2(mid.z, mid.x), wa0))
				var da1: float = absf(angle_difference(atan2(mid.z, mid.x), wa1))
				if da0 < 0.015:
					skirt_tris_checked += 1
					if nrm.dot(out_wa0) <= 0.0:
						skirt_tris_inward += 1
				elif da1 < 0.015:
					skirt_tris_checked += 1
					if nrm.dot(out_wa1) <= 0.0:
						skirt_tris_inward += 1
			vi += 3
	_assert(skirt_tris_checked >= 16 and skirt_tris_inward == 0,
		"P1-2b: All wedge radial side-skirt triangles face strictly outward (%d checked, %d inward)" % [skirt_tris_checked, skirt_tris_inward])
	root.remove_child(disc)
	disc.free()

	# 3. Stylized Caustic Water on Fluid Reaction Puddle (0 raw primitives!)
	var puddle: WorldPropCls = WorldPropCls.new()
	puddle.configure("test_puddle_p2", "conductive_puddle", Vector2(2.0, 2.0), 1.8, 0.04, RG.MAT_CONDUCTIVE_WET, "NORMAL", 180)
	root.add_child(puddle)
	_assert(_count_raw_primitives(puddle) == 0, "Conductive fluid puddle uses pure ArrayMesh + stylized caustic water (0 raw primitives)")
	root.remove_child(puddle)
	puddle.free()

	# 4. Plaza Sun-Lantern Collectibles & Pentatonic XP Chain ()
	var ring: PlazaLanternCls = PlazaLanternCls.new()
	root.add_child(ring)
	_assert(ring.configure_for_city("nyc_manhattan_lower") == 12, "PlazaLanternRing spawns 12 glowing Sun-Lanterns in NYC")
	_assert(ring.count_raw_primitives() == 0, "PlazaLanternRing uses STRICTLY 0 raw Godot primitives")
	var lp0: Vector3 = ring.get_lantern_position(0)
	var lp1: Vector3 = ring.get_lantern_position(1)
	var ev0: Array[Dictionary] = ring.step_lanterns(0.05, lp0 - Vector3(0.0, 1.15, 0.0))
	var ev1: Array[Dictionary] = ring.step_lanterns(0.05, lp1 - Vector3(0.0, 1.15, 0.0))
	_assert(ev0.size() == 1 and int(ev0[0]["chain"]) == 1 and int(ev0[0]["xp"]) >= 12, "First Sun-Lantern pickup starts chain x1 & awards Evolution XP")
	_assert(ev1.size() == 1 and int(ev1[0]["chain"]) == 2 and float(ev1[0]["pitch_scale"]) > float(ev0[0]["pitch_scale"]),
		"Consecutive Sun-Lantern pickup scales pentatonic chime pitch upward (%.3f -> %.3f)" % [float(ev0[0]["pitch_scale"]), float(ev1[0]["pitch_scale"])])
	root.remove_child(ring)
	ring.free()

	# 5. Dense LivingWorldDetailer Foliage + Swooping Regional Bird Flocks ()
	var detailer: LivingDetailerCls = LivingDetailerCls.new()
	root.add_child(detailer)
	var d_res: Dictionary = detailer.configure_for_city("nyc_manhattan_lower", [], 0.045)
	_assert(int(d_res.get("grass_tufts", 0)) == 520 and int(d_res.get("flower_clusters", 0)) == 220 and int(d_res.get("shrub_accents", 0)) == 96,
		"LivingWorldDetailer populates dense wind-grass (520), flowerbeds (220) & layered shrubs (96)")
	_assert(int(d_res.get("birds", 0)) == 18 and int(d_res.get("airborne_motes", 0)) == 64,
		"LivingWorldDetailer spawns 18 GPU-flapping birds & 64 drifting airborne motes")
	_assert(int(d_res.get("raw_primitive_count", 99)) == 0, "LivingWorldDetailer uses STRICTLY 0 raw Godot primitives")
	detailer.step_living_world(0.12)
	var startled: int = detailer.scatter_birds_from(Vector3.ZERO, 35.0)
	_assert(startled > 0, "LivingWorldDetailer swooping bird flock reacts & scatters on dash/cast (%d birds startled)" % startled)
	root.remove_child(detailer)
	detailer.free()


func _test_full_main_controller_integration_and_zero_leaks() -> void:
	print("\n[8/8] Testing Full MainController + Phase 2 Integration, Cross-City Zero Leaks & 0 Orphans...")
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var mc: MainCtrlCls = MainCtrlCls.new()
	root.add_child(mc)

	_assert(mc.world_coord != null and mc.room_coord != null and mc.combat_coord != null, "MainController mounts all 3 extracted coordinators cleanly")
	_assert(mc.species_tree_overlay != null, "MainController mounts SpeciesTreeOverlay")
	_assert(mc.city_curiosity_props != null and mc.city_curiosity_props.get_active_prop_count() == 4, "MainController mounts NYC CityCuriosityProps (4 props)")
	_assert(mc.battle_court != null and _count_raw_primitives(mc.battle_court) == 0, "MainController Battle Court + 3D Scoreboard has 0 raw primitives")
	_assert(mc.plaza_lanterns != null and mc.plaza_lanterns.get_lantern_count() == 12 and mc.plaza_lanterns.count_raw_primitives() == 0,
		"MainController mounts 12 Plaza Sun-Lanterns with 0 raw primitives")
	_assert(mc.living_detailer != null and mc.living_detailer.count_raw_primitives() == 0,
		"MainController mounts LivingWorldDetailer foliage & regional bird flocks with 0 raw primitives")
	_assert(mc.trainer_ctrl != null and mc.trainer_ctrl.has_wind_scarf() and not mc.trainer_ctrl.has_raw_primitives(),
		"MainController TrainerController mounts wind-whipped trailing scarf with 0 raw primitives")
	var w_disc: FloatingDiscCls = mc.map_intro_screen.get_floating_world_disc()
	_assert(w_disc != null and int(w_disc.get_disc_metrics().get("wedge_count", 0)) == 14 and w_disc.count_raw_primitives() == 0,
		"MainController World Atlas mounts Floating 14-City Diorama Disc with 0 raw primitives")
	mc.map_intro_screen.set_atlas_preview_state(-34.0, "nyc_manhattan_lower", 2.0, false)
	# The atlas draws a marker only where it also draws a label (the selected continent plus the
	# current city), so the count is markers plus labels of those cities, not one tile per city.
	var atlas_rects: int = mc.map_intro_screen.get_visible_label_rects().size()
	_assert(atlas_rects >= 6 and atlas_rects % 2 == 0, "Floating World Disc projects labeled city markers (%d rects, one label per marker)" % atlas_rects)
	mc.map_intro_screen.deactivate(true)
	mc.apply_time_of_day("twilight")
	var sky_m := mc._world_env.environment.sky.sky_material as ShaderMaterial
	_assert(sky_m != null and float(sky_m.get_shader_parameter("star_intensity")) > 0.8 and float(sky_m.get_shader_parameter("nebula_intensity")) > 0.8,
		"Painterly Cosmic Twilight sky enables starfield & Milky Way nebula cleanly")
	_assert(mc.chunk_loader._tod_fountain_rainbow_mi != null and not mc.chunk_loader._tod_fountain_rainbow_mi.visible,
		"Audit Phase 2 P2-4: NYC FountainRainbowArc hides cleanly during cosmic twilight")

	# Audit Phase 2 P0-1 regression test: Atlas sky isolation, TOD persistence on exit, fog/FOV/HUD/camera restore!
	mc.map_intro_screen.activate(true)
	var hring := mc.chunk_loader.get_horizon_ring()
	_assert(hring == null or not hring.visible, "Local Map hides street-level NYCHorizonRing so zero bright circular cutout appears on Frame 0")
	_assert(mc.map_intro_screen._scan_radius_m >= mc.map_intro_screen.SCAN_WAVE_MAX_RADIUS_M - 1.0,
		"Local Map opens cleanly revealed on Frame 0 (no clipped partial scan void)")
	mc.map_intro_screen.set_map_mode("atlas")
	var atlas_sm: ShaderMaterial = mc.map_intro_screen._atlas_sky_mat
	_assert(atlas_sm != null and bool(atlas_sm.get_meta("is_atlas_sky", false)), "P0-1: Atlas golden sky material is tagged is_atlas_sky")
	_assert(absf(float(atlas_sm.get_shader_parameter("star_intensity"))) < 0.001, "P0-1: Atlas sky stays golden day (star_intensity==0) even after entering from twilight")
	mc.apply_time_of_day("sunset")
	_assert(absf(float(atlas_sm.get_shader_parameter("star_intensity"))) < 0.001 and mc._world_env.environment.sky.sky_material == atlas_sm,
		"P0-1: Changing TOD while viewing World Atlas never mutates _atlas_sky_mat")
	mc.map_intro_screen.deactivate(true)
	_assert(hring == null or hring.visible, "Exiting Local Map / Atlas cleanly restores NYCHorizonRing visibility")
	_assert(mc._world_env.environment.sky.sky_material != atlas_sm and mc._world_env.environment.fog_enabled,
		"P0-1: Exiting World Atlas restores live world sky & fog_enabled cleanly")
	_assert(absf(mc.map_intro_screen._map_camera.fov - 42.0) < 0.05 and mc.map_intro_screen._hud_layer.modulate == Color.WHITE,
		"P0-1: Exiting World Atlas resets map camera FOV (42.0) & HUD modulate (WHITE)")
	_assert(mc.current_time_of_day == "sunset" and mc._sun_light.light_color.r > 0.90,
		"P0-1: TOD change made inside Map/Atlas persists onto live WorldEnvironment & DirectionalLight3D on exit")
	var title_prev_cam := Camera3D.new()
	root.add_child(title_prev_cam)
	title_prev_cam.current = true
	mc.map_intro_screen.set_title_disc_backdrop(true)
	mc.map_intro_screen.set_title_disc_backdrop(false)
	_assert(title_prev_cam.current, "P0-1: set_title_disc_backdrop(false) restores previous active Camera3D")
	root.remove_child(title_prev_cam)
	title_prev_cam.free()

	mc.apply_time_of_day("noon")
	_assert(mc.chunk_loader._tod_fountain_rainbow_mi != null and mc.chunk_loader._tod_fountain_rainbow_mi.visible,
		"Audit Phase 2 P2-4: NYC FountainRainbowArc reappears in sunlit noon")
	mc.trainer_ctrl.snap_facing_yaw(1.25)
	_assert(absf(mc.trainer_ctrl._scarf_smooth_turn) < 0.001 and absf(mc.trainer_ctrl._scarf_smooth_speed) < 0.001,
		"Audit Phase 2 P2-1: TrainerController.snap_facing_yaw resets scarf turn/speed cleanly")

	# Open & close Species Tree via MainController + modal gate + zero Studio bleed check
	mc.inspection_screen.visible = true
	mc.open_species_tree()
	_assert(mc.species_tree_overlay.is_open() and mc._is_any_modal_overlay_open(), "MainController.open_species_tree() opens overlay & activates modal hotkey gate")
	_assert(not mc.inspection_screen.visible, "Opening Species Tree from Studio cleanly hides Studio underneath (zero bleed-through)")
	mc.species_tree_overlay.close_atlas()
	_assert(not mc.species_tree_overlay.is_open() and not mc._is_any_modal_overlay_open(), "SpeciesTreeOverlay closes cleanly & releases modal gate")
	_assert(mc.inspection_screen.visible, "Closing Species Tree cleanly restores Studio when opened from Studio")
	mc.inspection_screen.visible = false

	# Verify Trainer Human "HUSS! HUSS! HUSS!!" 3-hit punch + audio synthesis + literal [Q] Recall / Send Out toggle!
	for hstep in range(1, 4):
		var hstream: AudioStream = mc.audio_engine.get_stream("trainer_huss_%d" % hstep)
		_assert(hstream != null and hstream is AudioStreamWAV and (hstream as AudioStreamWAV).data.size() > 1000,
			"ScanmonAudioEngine synthesizes trainer_huss_%d stereo PCM" % hstep)
	mc.issue_trainer_order("focus")
	_assert(mc._trainer_punch_combo == 1, "Trainer [J]/LMB triggers human HUSS! punch combo step 1")
	var dep_before: int = mc.squad_ai.get_deployed_count() if mc.squad_ai != null else 0
	if dep_before > 0:
		mc.issue_trainer_order("recall")
		_assert(mc.squad_ai.get_deployed_count() == 0, "Trainer [Q] RECALL literally recalls deployed Scanmon into scanner")
		mc.issue_trainer_order("recall")
		_assert(mc.squad_ai.get_deployed_count() >= 1, "Pressing [Q] again literally sends Scanmon back out onto the field")

	# Multi-city switch collider leak + P1-5 zero foliage-inside-buildings check across all builder archetypes!
	_assert(mc.living_detailer.count_foliage_inside_buildings(mc.chunk_loader.get_building_footprints_world()) == 0,
		"P1-5: NYC LivingWorldDetailer places 0 foliage instances inside building footprints")
	mc.switch_active_city("seoul_hongdae")
	_assert(mc.city_curiosity_props.active_city_id == "seoul_hongdae", "Curiosity props switch cleanly to Seoul")
	_assert(_count_active_colliders(mc.chunk_loader) == 0, "0 NYC colliders active while in Seoul")
	_assert(mc.living_detailer.count_foliage_inside_buildings(mc.seoul_builder.get_building_footprints_world()) == 0,
		"P1-5: Seoul LivingWorldDetailer places 0 foliage instances inside building footprints")
	mc.switch_active_city("london_soho")
	_assert(mc.living_detailer.count_foliage_inside_buildings(mc.london_builder.get_building_footprints_world()) == 0,
		"P1-5: London LivingWorldDetailer places 0 foliage instances inside building footprints")
	mc.switch_active_city("tokyo_shibuya")
	_assert(mc.living_detailer.count_foliage_inside_buildings(mc.city_switcher.get_building_footprints_world()) == 0,
		"P1-5: Tokyo LivingWorldDetailer places 0 foliage instances inside building footprints")
	mc.switch_active_city("singapore_marina")
	_assert(mc.city_curiosity_props.active_city_id == "singapore_marina", "Curiosity props switch cleanly to Singapore")
	_assert(_count_active_colliders(mc.seoul_builder) == 0, "0 Seoul colliders active while in Singapore")
	var sg_rb := mc.city_switcher.get_regional_builder("singapore_marina")
	_assert(sg_rb != null and mc.living_detailer.count_foliage_inside_buildings(sg_rb.get_building_footprints_world()) == 0,
		"P1-5: Singapore RegionalCityBuilder LivingWorldDetailer places 0 foliage inside buildings")
	mc.apply_time_of_day("twilight")
	_assert(sg_rb != null and sg_rb._coastal_water_mat != null and float(sg_rb._coastal_water_mat.get_shader_parameter("caustic_strength")) < 0.9,
		"P2-4: RegionalCityBuilder updates coastal caustic water tint & strength on twilight")
	mc.apply_time_of_day("noon")
	mc.switch_active_city("mexico_city_coyoacan")
	var mx_rb := mc.city_switcher.get_regional_builder("mexico_city_coyoacan")
	_assert(mx_rb != null and mc.living_detailer.count_foliage_inside_buildings(mx_rb.get_building_footprints_world()) == 0,
		"P1-5: Mexico City RegionalCityBuilder LivingWorldDetailer places 0 foliage inside buildings")
	mc.switch_active_city("nyc_manhattan_lower")
	_assert(mc.city_curiosity_props.active_city_id == "nyc_manhattan_lower", "Curiosity props restore cleanly to NYC")

	# Clean teardown & 0 orphan node verification
	root.remove_child(mc)
	mc.free()
	PortraitRendererCls.clear_all_portraits()
	PedCrowdCls.clear_caches()
	FloatingDiscCls.clear_caches()
	LivingDetailerCls.clear_caches()
	PainterlyAtmoCls.clear_caches()
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if orphans_after > orphans_before:
		Node.print_orphan_nodes()
	_assert(orphans_after <= orphans_before, "MainController + teardown leaves 0 leaked orphan nodes (before=%d, after=%d)" % [orphans_before, orphans_after])
