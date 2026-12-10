extends SceneTree
## Comprehensive Headless Verification Suite (Godot 4.7.2):
##   1. ProgressionStore: Resonance XP earning (+80 Trainer Duel, +40 S/S+ Combo,
##      +60 First Discovery), Rank Titles (FIELD SCOUT -> APEX ARCHITECT), Trainer
##      defeats, 3-City Stamps, and isolated JSON save/reload round-trip.
##   2. Balanced 1000-Pt Horizontal Sidegrade Catalog: ALL 4 golden starters +
## ALL Compounding Species discovered species + dynamic fallback, strict 4-Law
##      Counterplay validation, exact integer cost parity (975..1000 total pts,
##      ZERO stat inflation), AbilityDAGExecutor evaluation, & FREE re-equip/revert!
##   3. Interactive AbilityConstellation + InspectionScreen: Live XP pill, clicking
##      sidegrade -> live attunement -> specimen_evolved signal -> MOVES list refresh
##      -> 3D Studio Metamorphosis Celebration VFX + emissive rim pulse!
##   4. ScanmonAudioEngine: 44.1 kHz stereo `evolution_attune` SFX (~1.35s, peak <= 0.90,
##      0 clipping, true stereo decorrelation) while keeping core prewarm <= 1024 KB (30 buffers)!
##
## Run via:
## /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_evolution_progression.gd

const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const DAGExec = preload("res://sim_core/ability_dag_executor.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")
const InspectionScreenCls = preload("res://ui/inspection_screen.gd")
const AudioEngineCls = preload("res://audio/scanmon_audio_engine.gd")

const TMP_SAVE_PATH: String = "user://test_evolution_progression_tmp.json"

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


func _cleanup_tmp_save() -> void:
	var abs_p: String = ProjectSettings.globalize_path(TMP_SAVE_PATH)
	if FileAccess.file_exists(abs_p):
		DirAccess.remove_absolute(abs_p)


func _process(_delta: float) -> bool:
	if _has_run:
		return true
	_has_run = true
	_run_all()
	return true


func _run_all() -> void:
	var t0_us: int = Time.get_ticks_usec()
	print("=================================================================")
	print("Live Evolution Sidegrades, Progression & Audio Suite")
	print("=================================================================")

	_cleanup_tmp_save()
	_test_progression_store_xp_ranks_and_persistence()
	_test_sidegrade_catalog_budget_parity_and_free_swap()
	_test_constellation_and_inspection_metamorphosis_ui()
	_test_evolution_attune_audio_audit()
	_cleanup_tmp_save()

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


func _test_progression_store_xp_ranks_and_persistence() -> void:
	print("\n[1/4] Testing ProgressionStore XP, Ranks, Trainer/City Stamps & JSON Save/Reload...")
	_cleanup_tmp_save()

	var store := ProgressionStoreCls.new(TMP_SAVE_PATH, false)
	var promoted_events: Array = []
	store.rank_promoted.connect(func(new_rank: String, total_xp: int):
		promoted_events.append({"rank": new_rank, "xp": total_xp})
	)

	# Fresh defaults
	_assert(store.resonance_xp == 150, "Fresh ProgressionStore starts at 150 Resonance XP (got %d)" % store.resonance_xp)
	_assert(store.player_rank_title == "FIELD SCOUT", "Initial rank title is FIELD SCOUT (got '%s')" % store.player_rank_title)
	_assert(store.has_visited_city("nyc_manhattan_lower"), "NYC Manhattan Lower stamped by default")
	_assert(store.defeated_trainers.is_empty(), "Defeated trainers starts empty")

	# Trainer Duel win (+80 XP -> 230)
	var duel_res := store.record_trainer_victory("trainer_maya", "S+")
	_assert(int(duel_res["xp_gained"]) == 80 and store.resonance_xp == 230, "Trainer Duel win awards +80 XP (150 -> 230, got %d)" % store.resonance_xp)
	_assert(bool(duel_res["first_clear"]) and store.is_trainer_defeated("trainer_maya"), "trainer_maya recorded in defeated_trainers")

	# Non-S combo awards 0 XP
	var a_combo := store.record_combat_combo("A", "LIGHT")
	_assert(not bool(a_combo["awarded"]) and int(a_combo["xp_gained"]) == 0 and store.resonance_xp == 230, "Non-S rank combo awards 0 XP")

	# S combo awards +40 XP (230 -> 270 -> promotes to RESONANCE KEEPER!)
	var s_combo := store.record_combat_combo("S", "HYDRANT ARC")
	_assert(bool(s_combo["awarded"]) and int(s_combo["xp_gained"]) == 40 and store.resonance_xp == 270, "S-rank combo awards +40 XP (230 -> 270, got %d)" % store.resonance_xp)
	_assert(store.player_rank_title == "RESONANCE KEEPER", "270 XP promotes player rank to RESONANCE KEEPER (got '%s')" % store.player_rank_title)
	_assert(promoted_events.size() == 1 and String(promoted_events[0]["rank"]) == "RESONANCE KEEPER", "rank_promoted signal fired cleanly on RESONANCE KEEPER")

	# S+ combo awards +40 XP (270 -> 310)
	var sp_combo := store.record_combat_combo("S+", "COUNTER SHATTER")
	_assert(bool(sp_combo["awarded"]) and store.resonance_xp == 310, "S+ combo awards +40 XP (270 -> 310, got %d)" % store.resonance_xp)

	# First Discovery awards +60 XP (310 -> 370), duplicate is idempotent (0 XP)
	var disc1 := store.record_first_discovery("species_shutterhop")
	_assert(bool(disc1["newly_discovered"]) and int(disc1["xp_gained"]) == 60 and store.resonance_xp == 370, "First Discovery awards +60 XP (310 -> 370, got %d)" % store.resonance_xp)
	_assert(store.is_species_discovered("species_shutterhop"), "species_shutterhop stored in discovered_species_ids")
	var disc_dup := store.record_first_discovery("species_shutterhop")
	_assert(not bool(disc_dup["newly_discovered"]) and int(disc_dup["xp_gained"]) == 0 and store.resonance_xp == 370, "Duplicate First Discovery is idempotent (0 XP)")

	# Global 3-City Stamps
	var c_tok := store.record_city_visited("tokyo_shibuya")
	var c_lon := store.record_city_visited("london")
	var c_nyc := store.record_city_visited("nyc_manhattan_lower")
	_assert(bool(c_tok["newly_visited"]) and bool(c_lon["newly_visited"]) and not bool(c_nyc["newly_visited"]), "Tokyo & London newly stamped, NYC already stamped")
	_assert(store.visited_cities.size() == 3 and store.has_visited_city("tokyo_shibuya") and store.has_visited_city("london_soho"), "All 3 global cities recorded cleanly")

	# Additional trainer defeats (Kenji, Arthur) & rank progression check across all 4 tiers!
	store.record_trainer_victory("trainer_kenji", "S")
	store.record_trainer_victory("trainer_arthur", "S+")
	_assert(store.resonance_xp == 530 and store.player_rank_title == "MATERIAL SAVANT", "530 XP promotes cleanly to MATERIAL SAVANT (got '%s')" % store.player_rank_title)
	_assert(store.defeated_trainers.size() == 3 and store.is_trainer_defeated("trainer_kenji") and store.is_trainer_defeated("trainer_arthur"), "All 3 trainer defeats tracked (maya, kenji, arthur)")
	_assert(ProgressionStoreCls.compute_rank_for_xp(0) == "FIELD SCOUT", "Rank 0 XP == FIELD SCOUT")
	_assert(ProgressionStoreCls.compute_rank_for_xp(250) == "RESONANCE KEEPER", "Rank 250 XP == RESONANCE KEEPER")
	_assert(ProgressionStoreCls.compute_rank_for_xp(500) == "MATERIAL SAVANT", "Rank 500 XP == MATERIAL SAVANT")
	_assert(ProgressionStoreCls.compute_rank_for_xp(900) == "APEX ARCHITECT", "Rank 900 XP == APEX ARCHITECT")

	# Save/Reload JSON round-trip on isolated temp file!
	_assert(store.save_to_disk(), "save_to_disk() succeeded on temp path")
	var reloaded := ProgressionStoreCls.new(TMP_SAVE_PATH, true)
	_assert(reloaded.resonance_xp == store.resonance_xp, "Reloaded resonance_xp matches exactly (%d == %d)" % [reloaded.resonance_xp, store.resonance_xp])
	_assert(reloaded.lifetime_xp == store.lifetime_xp, "Reloaded lifetime_xp matches exactly (%d == %d)" % [reloaded.lifetime_xp, store.lifetime_xp])
	_assert(reloaded.player_rank_title == "MATERIAL SAVANT", "Reloaded rank title preserved (MATERIAL SAVANT)")
	_assert(reloaded.defeated_trainers.size() == 3 and reloaded.is_trainer_defeated("trainer_maya"), "Reloaded defeated_trainers preserved")
	_assert(reloaded.visited_cities.size() == 3 and reloaded.has_visited_city("london_soho"), "Reloaded visited_cities preserved")
	_assert(reloaded.discovered_species_ids.size() == 1 and reloaded.is_species_discovered("species_shutterhop"), "Reloaded discovered_species_ids preserved")

	print("  XP awards, 4 rank tiers, trainer/city/discovery stamps & JSON save/reload round-trip PASS!")


func _test_sidegrade_catalog_budget_parity_and_free_swap() -> void:
	print("\n[2/4] Testing Balanced 1000-Pt Horizontal Sidegrades, 4-Law Validation & Free Re-Equip...")
	_cleanup_tmp_save()

	var golden_bps := Assembler.load_golden_blueprints()
	var discovered_bps := UIKit.load_discovered_species()
	_assert(golden_bps.size() == 4, "Loaded 4 golden blueprints")
	_assert(discovered_bps.size() >= 4, "Loaded >= 4 Compounding Species discovered blueprints")

	# Include a synthetic future Opus-discovered wood_lignin species to test dynamic fallback!
	var synthetic_opus_bp: Dictionary = (golden_bps[0] as Dictionary).duplicate(true)
	synthetic_opus_bp["species_id"] = "species_cedarbell_opus"
	synthetic_opus_bp["specimen_id"] = "spc_opus_cedarbell_0099"
	synthetic_opus_bp["display_name"] = "Cedarbell"
	(synthetic_opus_bp["taxonomy"] as Dictionary)["dominant_material"] = "wood_lignin"

	var all_bps: Array = []
	for g in golden_bps:
		all_bps.append(g)
	for d in discovered_bps:
		all_bps.append(d)
	all_bps.append(synthetic_opus_bp)

	# 1. Audit EVERY curated & dynamic sidegrade across ALL 9 blueprints!
	var store_audit := ProgressionStoreCls.new(TMP_SAVE_PATH, false)
	store_audit.add_resonance_xp(3000, "test_budget", false)

	var expected_curated := {
		"species_kilnmug": ["Kiln Steam Vent", "Glaze Temper Nova"],
		"species_voltcoil": ["Induction Snare", "Faraday Overdrive"],
		"species_plushdamper": ["Baffle Ward", "Capillary Surge"],
		"species_lumenfacet": ["Refraction Halo", "Chromatic Bell Chorus"],
	}

	var total_sidegrades_audited: int = 0
	for bp_v in all_bps:
		var bp: Dictionary = bp_v
		var sp_id: String = String(bp.get("species_id", ""))
		var sp_name: String = String(bp.get("display_name", sp_id))
		var orig_total: int = int(bp.get("combat_budget", {}).get("total_pts", 0))
		var sidegrades := store_audit.get_evolution_sidegrades_for_species(bp)
		_assert(sidegrades.size() == 2, "%s provides 2 horizontal sidegrades (got %d)" % [sp_name, sidegrades.size()])

		if expected_curated.has(sp_id):
			var exp_names: Array = expected_curated[sp_id]
			var got_names: Array[String] = []
			for sg in sidegrades:
				got_names.append(String(sg["display_name"]))
			for en in exp_names:
				_assert(got_names.has(en), "Curated sidegrade '%s' present for %s" % [en, sp_id])

		for sg in sidegrades:
			total_sidegrades_audited += 1
			var ab: Dictionary = sg["ability"]
			var sg_name: String = String(sg["display_name"])
			var sg_id: String = String(sg["sidegrade_id"])
			var audit := ProgressionStoreCls.validate_ability_dag(ab)
			_assert(String(audit["status"]) == "APPROVED" and (audit["violations"] as Array).is_empty(), "4-Law APPROVED for %s / %s (violations=%s)" % [sp_name, sg_name, str(audit["violations"])])

			# Verify Tier A AbilityDAGExecutor runs cleanly on every sidegrade!
			var dag_res := DAGExec.evaluate_ability_dag(
				ab,
				DAGExec.FLAG_SURFACE_WET | DAGExec.FLAG_SURFACE_METALLIC | DAGExec.FLAG_TARGET_BRITTLE | DAGExec.FLAG_TARGET_HEATED | DAGExec.FLAG_TARGET_PRIMED
			)
			_assert(dag_res.fired_node_ids.size() >= 1 and dag_res.coherence_damage_milli > 0, "AbilityDAGExecutor evaluates %s / %s cleanly (nodes=%d, coh=%d)" % [sp_name, sg_name, dag_res.fired_node_ids.size(), dag_res.coherence_damage_milli])

			# Verify live attunement preserves EXACT integer combat_budget.total_pts (ZERO stat inflation!)
			var att_res := store_audit.attune_sidegrade(bp, sg_id, 100)
			_assert(bool(att_res["ok"]), "attune_sidegrade succeeded for %s / %s" % [sp_name, sg_name])
			var new_total: int = int(att_res.get("total_pts", 0))
			_assert(new_total >= ProgressionStoreCls.MIN_BUDGET_TOTAL_PTS and new_total <= ProgressionStoreCls.MAX_BUDGET_TOTAL_PTS, "%s / %s stays strictly within rarity budget 840..1560 (got %d)" % [sp_name, sg_name, new_total])
			_assert(new_total == orig_total, "%s / %s exact 0-pt budget parity (%d == %d, ZERO stat inflation!)" % [sp_name, sg_name, new_total, orig_total])

	# 2. Verify XP spend, insufficient XP guard, free revert, FREE re-equip & startup persistence restore!
	_cleanup_tmp_save()
	var player_store := ProgressionStoreCls.new(TMP_SAVE_PATH, false)
	var kilnmug_bp: Dictionary = (golden_bps[0] as Dictionary).duplicate(true)
	_assert(player_store.resonance_xp == 150, "Fresh player store starts at 150 XP for live attunement test")

	# Attune Kiln Steam Vent (150 -> 50 XP)
	var r1 := player_store.attune_sidegrade(kilnmug_bp, "abl_evo_kilnmug_steam_vent", 100)
	_assert(bool(r1["ok"]) and int(r1["xp_spent"]) == 100 and player_store.resonance_xp == 50, "First attunement deducts 100 XP (150 -> 50)")
	_assert(String(r1["slot"]) == "core_1" and String(r1["ability_name"]) == "Kiln Steam Vent", "Attunement returns slot='core_1' & ability_name='Kiln Steam Vent'")
	var km_expected_pts: int = int(kilnmug_bp["combat_budget"]["total_pts"])
	var evolved_km: Dictionary = r1["blueprint"]
	_assert(String((evolved_km["abilities"][1] as Dictionary)["display_name"]) == "Kiln Steam Vent", "Updated blueprint core_1 swapped to Kiln Steam Vent")
	_assert(int(evolved_km["combat_budget"]["total_pts"]) == km_expected_pts, "Kilnmug total_pts conserved at exact %d" % km_expected_pts)
	_assert(String((kilnmug_bp["abilities"][1] as Dictionary)["display_name"]) == "Scald Pour", "Original input blueprint was cleanly cloned (not mutated)")

	# Second locked sidegrade fails cleanly with only 50 XP remaining
	var r_poor := player_store.attune_sidegrade(evolved_km, "abl_evo_kilnmug_glaze_temper_nova", 100)
	_assert(not bool(r_poor["ok"]) and String(r_poor["reason"]) == "INSUFFICIENT_XP" and player_store.resonance_xp == 50, "Insufficient XP blocks locked attunement without deducting XP")

	# Revert core_1 back to Scald Pour for 0 XP (FREE!)
	var r_rev := player_store.revert_slot_to_default(evolved_km, "core_1")
	_assert(bool(r_rev["ok"]) and int(r_rev["xp_spent"]) == 0 and player_store.resonance_xp == 50, "Reverting to base move costs 0 XP")
	var reverted_km: Dictionary = r_rev["blueprint"]
	_assert(String((reverted_km["abilities"][1] as Dictionary)["display_name"]) == "Scald Pour", "Base move Scald Pour restored cleanly")
	_assert(int(reverted_km["combat_budget"]["total_pts"]) == km_expected_pts, "Reverted blueprint total_pts exact %d" % km_expected_pts)
	_assert(player_store.is_sidegrade_unlocked("species_kilnmug", "abl_evo_kilnmug_steam_vent"), "Kiln Steam Vent remains unlocked after reverting to base")

	# Re-equip unlocked Kiln Steam Vent for 0 XP (FREE!)
	var r_free := player_store.attune_sidegrade(reverted_km, "abl_evo_kilnmug_steam_vent", 100)
	_assert(bool(r_free["ok"]) and bool(r_free["was_already_unlocked"]) and int(r_free["xp_spent"]) == 0 and player_store.resonance_xp == 50, "Re-equipping unlocked sidegrade is FREE (0 XP spent, 50 XP remaining)")
	_assert(String((r_free["blueprint"]["abilities"][1] as Dictionary)["display_name"]) == "Kiln Steam Vent", "Free re-equip restored Kiln Steam Vent")

	# Reload from disk and apply persisted sidegrades onto fresh Kilnmug blueprint!
	var reloaded := ProgressionStoreCls.new(TMP_SAVE_PATH, true)
	var restored_bp := reloaded.apply_saved_sidegrades_to_blueprint(golden_bps[0])
	_assert(String((restored_bp["abilities"][1] as Dictionary)["display_name"]) == "Kiln Steam Vent", "apply_saved_sidegrades_to_blueprint() restores persisted Kiln Steam Vent on startup")
	_assert(int(restored_bp["combat_budget"]["total_pts"]) == km_expected_pts, "Restored startup blueprint preserves exact %d-pt budget" % km_expected_pts)

	print("  Audited %d sidegrades across %d species (100%% 4-Law APPROVED, exact 0-pt parity, FREE re-equip)!" % [total_sidegrades_audited, all_bps.size()])


func _test_constellation_and_inspection_metamorphosis_ui() -> void:
	print("\n[3/4] Testing Interactive AbilityConstellation + InspectionScreen Metamorphosis Celebration...")
	_cleanup_tmp_save()

	var golden_bps := Assembler.load_golden_blueprints()
	var store := ProgressionStoreCls.new(TMP_SAVE_PATH, false)

	var inspect := InspectionScreenCls.new()
	inspect.name = "TestInspectionScreenEvo"
	root.add_child(inspect)
	inspect.set_anchors_preset(Control.PRESET_TOP_LEFT)
	inspect.size = Vector2(1280.0, 720.0)
	inspect.set_blueprints(golden_bps, 0)
	inspect.set_progression_store(store)
	inspect.set_tab("MOVES")
	inspect.set_moves_view_mode(true)

	var evolved_events: Array = []
	inspect.specimen_evolved.connect(func(spec_idx: int, updated_bp: Dictionary, ab_name: String):
		evolved_events.append({"idx": spec_idx, "bp": updated_bp, "name": ab_name})
	)

	var constel := inspect.get_constellation()
	_assert(constel != null and constel.get_node_count() == 6, "Constellation mounted with 6 nodes (4 abilities + 2 sidegrades)")

	# Select node 4 (Kiln Steam Vent) -> verify locked state & interactive ATTUNE EVOLUTION (100 XP) button!
	constel.select_node(4, false)
	var nd4 := constel.get_selected_node()
	_assert(String(nd4.get("name", "")) == "Kiln Steam Vent", "Node 4 resolves Kiln Steam Vent")
	_assert(bool(nd4.get("locked", false)) and not bool(nd4.get("equipped", true)), "Node 4 starts locked before attunement")
	var btn := constel.get_attune_button()
	_assert(btn != null and btn.visible, "Interactive Attune Evolution pill button becomes visible when selecting node 4")
	_assert(btn != null and btn.caption.contains("ATTUNE EVOLUTION") and btn.caption.contains("100 XP"), "Button shows 'ATTUNE EVOLUTION (100 XP)' (got '%s')" % (btn.caption if btn != null else ""))

	# Click the Attune Evolution pill button -> live attunement + MOVES refresh + 3D Studio Metamorphosis Celebration!
	btn.pressed.emit()
	_assert(evolved_events.size() == 1, "specimen_evolved signal emitted once on live attunement")
	_assert(int(evolved_events[0]["idx"]) == 0 and String(evolved_events[0]["name"]) == "Kiln Steam Vent", "specimen_evolved carries specimen_index=0 & ability_name='Kiln Steam Vent'")
	_assert(store.resonance_xp == 50, "Store deducted 100 XP (150 -> 50)")
	_assert(inspect._move_rows[1].move_name == "Kiln Steam Vent" and inspect._move_rows[1].is_evolved, "MOVES list row 1 refreshed immediately to 'Kiln Steam Vent' with evolved marker")
	_assert(inspect._studio_vfx != null and inspect._studio_vfx._active and inspect._studio_vfx._action_kind == "metamorphosis", "3D Studio Metamorphosis Celebration VFX active!")
	_assert(inspect._metamorphosis_rim_timer > 0.5, "Studio creature emissive rim pulse triggered cleanly")

	# Verify node 4 flipped to ATTUNED & button now offers FREE base restore!
	var nd4_after := constel.get_selected_node()
	_assert(bool(nd4_after.get("equipped", false)) and not bool(nd4_after.get("locked", true)), "Node 4 highlights as attuned & unlocked")
	_assert(btn.caption.contains("ATTUNED") and btn.caption.contains("FREE"), "Attuned button updates to free restore state (got '%s')" % btn.caption)

	# Step InspectionScreen._process() across celebration duration -> rim pulse decays cleanly to baseline!
	for _f in range(120):
		inspect._process(0.02)
	_assert(inspect._metamorphosis_rim_timer <= 0.001, "Emissive rim pulse decays cleanly back to baseline")

	# Click button to revert to Scald Pour (FREE), then click again to re-equip Kiln Steam Vent (FREE)!
	btn.pressed.emit()
	_assert(evolved_events.size() == 2 and String(evolved_events[1]["name"]) == "Scald Pour", "Free revert restored Scald Pour & emitted specimen_evolved")
	_assert(inspect._move_rows[1].move_name == "Scald Pour" and not inspect._move_rows[1].is_evolved, "MOVES list refreshed immediately to base Scald Pour")
	_assert(btn.caption.contains("EQUIP SIDEGRADE") and btn.caption.contains("FREE"), "Unlocked unequipped button displays 'EQUIP SIDEGRADE (FREE)' (got '%s')" % btn.caption)

	btn.pressed.emit()
	_assert(evolved_events.size() == 3 and String(evolved_events[2]["name"]) == "Kiln Steam Vent" and store.resonance_xp == 50, "Free re-equip restored Kiln Steam Vent at 0 XP!")

	root.remove_child(inspect)
	inspect.free()
	print("  Constellation XP pill, live attunement, MOVES refresh, free toggle & 3D Metamorphosis Celebration PASS!")


func _test_evolution_attune_audio_audit() -> void:
	print("\n[4/4] Auditing 44.1 kHz Stereo `evolution_attune` SFX & <= 1024 KB Core Prewarm Budget...")
	var audio := AudioEngineCls.new()
	audio.name = "TestEvolutionAudioEngine"
	root.add_child(audio)

	# 1. Core prewarm MUST remain strictly <= 1024 KB and 30 buffers BEFORE lazy-loading evolution_attune!
	var pre_stats := audio.get_synthesized_bank_stats()
	var core_count: int = int(pre_stats.get("bank_count", 0))
	var core_kb: float = float(pre_stats.get("total_kb", 9999.0))
	_assert(core_count == 30, "Core prewarm bank stays strictly 30 buffers (got %d)" % core_count)
	_assert(core_kb <= 1024.0, "Core prewarm SFX footprint <= 1024 KB (got %.2f KB)" % core_kb)
	_assert(not AudioEngineCls.PREWARM_CORE_KEYS.has("evolution_attune"), "evolution_attune is lazy-loaded (not in PREWARM_CORE_KEYS)")
	_assert(AudioEngineCls.EXTENDED_SFX_KEYS.has("evolution_attune"), "evolution_attune registered in EXTENDED_SFX_KEYS")
	_assert(AudioEngineCls.ALL_BANK_KEYS.has("evolution_attune"), "evolution_attune registered in ALL_BANK_KEYS")

	# 2. Trigger via play_evolution_attune() helper & UI alias
	audio.play_evolution_attune()
	_assert(String(audio.get_last_played_info().get("key", "")) == "evolution_attune", "play_evolution_attune() dispatches 'evolution_attune'")
	audio.play_ui_sfx("metamorphosis")
	_assert(String(audio.get_last_played_info().get("key", "")) == "evolution_attune", "play_ui_sfx('metamorphosis') routes to 'evolution_attune'")

	# 3. Full frame-by-frame 44.1 kHz 16-bit stereo PCM, peak <= 0.90, 0 clipping & stereo width audit!
	var wav := audio.get_stream("evolution_attune")
	_assert(wav != null, "evolution_attune stream synthesized non-null")
	if wav != null:
		_assert(wav.format == AudioStreamWAV.FORMAT_16_BITS and wav.stereo, "evolution_attune is 16-bit Stereo PCM")
		_assert(wav.mix_rate == 44100, "evolution_attune mix_rate == 44100 Hz (got %d)" % wav.mix_rate)
		var pcm: PackedByteArray = wav.data
		var frames: int = pcm.size() / 4
		var dur_s: float = float(frames) / float(wav.mix_rate)
		_assert((pcm.size() % 4) == 0 and dur_s >= 1.25 and dur_s <= 1.45, "evolution_attune duration ~1.35s (got %.3fs, %d frames)" % [dur_s, frames])

		var peak_i: int = 0
		var clip_i: int = 0
		var stereo_diff_accum: float = 0.0
		var energy: float = 0.0
		var tail_peak_i: int = 0
		for fi in range(frames):
			var off: int = fi * 4
			var sl: int = pcm.decode_s16(off)
			var sr: int = pcm.decode_s16(off + 2)
			var al: int = absi(sl)
			var ar: int = absi(sr)
			if al > peak_i:
				peak_i = al
			if ar > peak_i:
				peak_i = ar
			if al >= 32767 or ar >= 32767:
				clip_i += 1
			stereo_diff_accum += float(absi(sl - sr))
			energy += float(sl * sl + sr * sr)
			if fi >= frames - 32:
				tail_peak_i = maxi(tail_peak_i, maxi(al, ar))

		var peak_f: float = float(peak_i) / 32767.0
		var mean_stereo_diff: float = (stereo_diff_accum / float(maxi(1, frames))) / 32767.0
		var tail_peak_f: float = float(tail_peak_i) / 32767.0

		_assert(peak_f > 0.25 and peak_f <= 0.90, "evolution_attune peak strictly <= 0.90 (got %.4f)" % peak_f)
		_assert(clip_i == 0, "evolution_attune has ZERO PCM clipping samples (clips=%d)" % clip_i)
		_assert(energy > 0.0 and mean_stereo_diff > 0.01, "evolution_attune has rich stereo decorrelation (L-R diff=%.4f)" % mean_stereo_diff)
		_assert(tail_peak_f < 0.02, "evolution_attune ends with click-free fade-out tail (tail_peak=%.4f)" % tail_peak_f)
		print("  Audio Audit: core_prewarm=%d buffers (%.2f KB <= 1024 KB) | evolution_attune=%.3fs @ 44.1kHz stereo | peak=%.4f (<=0.90) | clips=%d | L-R=%.4f" % [
			core_count, core_kb, dur_s, peak_f, clip_i, mean_stereo_diff
		])

	root.remove_child(audio)
	audio.free()
