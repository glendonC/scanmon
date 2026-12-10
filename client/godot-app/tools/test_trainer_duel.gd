extends SceneTree
## Comprehensive Headless Verification Suite (Godot 4.7.2):
##   1. Interactive Trainer Duel System (Maya+Shutterhop full 1v1 combat loop,
##      telegraphed Optical moves, Perfect Dodge Witch-Time window, Coherence Break
##      stagger 1.5x integer math, duel_victory, `[F] REMATCH` + `★` nametag,
##      plus Devon, Marcus Bolster Guard + punish window, and Clara!)
##   2. CombatFeedbackOverlay (tiered vertical clamping non-overlap between reaction
##      pills & counter/crit headlines, 3.2s Victory Banner, 0.45s ZZZ Tag-In Flash)
##   3. ScanmonAudioEngine (3rd City `music_london_explore` 8.000s 32 kHz stereo stem,
##      `set_music_context`, 44.1 kHz stereo `duel_victory_fanfare` & `tag_in_assist`,
##      100% stereo 16-bit PCM, <= 0.94 peak, 0 clipping, <= 1024 KB core prewarm!)
##
## Run via:
## /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_trainer_duel.gd

const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")
const NPCTrainersCls = preload("res://world/nyc_npc_trainers.gd")
const TrainerDuelCls = preload("res://combat/trainer_duel_controller.gd")
const PlayerCtrlCls = preload("res://combat/player_controller.gd")
const CombatOverlayCls = preload("res://ui/combat_feedback_overlay.gd")
const AudioEngineCls = preload("res://audio/scanmon_audio_engine.gd")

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
	print("Trainer Duels, Tag-In Overlay & 3rd-City Audio Test Suite")
	print("=================================================================")

	_test_trainer_duel_system()
	_test_combat_feedback_overlay()
	_test_audio_engine_london_and_sfx()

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


func _test_trainer_duel_system() -> void:
	print("\n[1/3] Testing Full Interactive Trainer Duel System (Maya + All 4 NYC Trainers)...")
	var world_root := Node3D.new()
	world_root.name = "DuelTestWorld"
	root.add_child(world_root)

	var golden_bps := Assembler.load_golden_blueprints()
	var discovered_bps := UIKit.load_discovered_species()

	var trainers := NPCTrainersCls.new()
	trainers.name = "NYCNPCTrainers"
	world_root.add_child(trainers)
	var spawned_n: int = trainers.spawn_trainers(golden_bps, discovered_bps)
	_assert(spawned_n == 4, "Spawned all 4 NYC NPC Trainers (got %d)" % spawned_n)

	var maya_rec := trainers.get_trainer_by_id("trainer_maya")
	_assert(not maya_rec.is_empty() and String(maya_rec.get("species_name", "")) == "Shutterhop", "get_trainer_by_id('trainer_maya') returns Maya + Shutterhop")
	var maya_comp := trainers.get_trainer_companion_node("trainer_maya")
	_assert(maya_comp != null, "get_trainer_companion_node('trainer_maya') returns live Node3D")

	# Verify initial [F] prompt near Maya
	var maya_pos: Vector3 = maya_rec["pos"] as Vector3
	var near_before := trainers.get_nearest_interactable_trainer(maya_pos + Vector3(2.2, 0.0, 0.0), 8.5)
	_assert(String(near_before.get("trainer_id", "")) == "trainer_maya", "Nearest interactable near Maya resolves trainer_maya")
	_assert(not bool(near_before.get("defeated", true)), "Maya starts undefeated")
	_assert(String(near_before.get("prompt_text", "")).contains("MAYA") and String(near_before.get("prompt_text", "")).contains("SHUTTERHOP"), "Initial prompt names Maya & Shutterhop: %s" % String(near_before.get("prompt_text", "")))

	# Mount PlayerController for real Lock-On + Perfect Dodge Witch-Time check!
	var player := PlayerCtrlCls.new()
	player.name = "TestPlayer"
	world_root.add_child(player)
	player.initialize(golden_bps, {})
	player.global_position = maya_pos + Vector3(3.4, 0.0, 0.0)

	var duel := TrainerDuelCls.new()
	duel.name = "TrainerDuelController"
	world_root.add_child(duel)
	duel.bind_npc_trainers(trainers)

	# Capture all 7 duel signals
	var sig_started: Array = []
	var sig_stats: Array = []
	var sig_telegraphs: Array = []
	var sig_executes: Array = []
	var sig_breaks: Array = []
	var sig_victories: Array = []
	var sig_ended: Array = []
	var player_perfect_dodges: Array = []

	duel.duel_started.connect(func(tid: String, title: String, c: int, cmax: int, p: int, pmax: int):
		sig_started.append({"id": tid, "title": title, "c": c, "cmax": cmax, "p": p, "pmax": pmax})
	)
	duel.duel_stats_updated.connect(func(title: String, c: int, cmax: int, p: int, pmax: int, stag: bool, tags: Array):
		sig_stats.append({"title": title, "c": c, "cmax": cmax, "p": p, "pmax": pmax, "stag": stag, "tags": tags})
	)
	duel.duel_attack_telegraph.connect(func(orig: Vector3, dir: Vector3, pat: String, ch: String, rad: float):
		sig_telegraphs.append({"origin": orig, "dir": dir, "pattern": pat, "channel": ch, "radius": rad})
	)
	duel.duel_attack_execute.connect(func(orig: Vector3, tgt: Vector3, ch: String, dmg_bp: int, rad: float, mv: String):
		sig_executes.append({"origin": orig, "target": tgt, "channel": ch, "damage_bp": dmg_bp, "radius": rad, "move": mv})
	)
	duel.duel_coherence_break.connect(func(tid: String, wpos: Vector3):
		sig_breaks.append({"id": tid, "pos": wpos})
	)
	duel.duel_victory.connect(func(tid: String, tname: String, sname: String, dur_s: float, rank: String):
		sig_victories.append({"id": tid, "trainer": tname, "species": sname, "dur": dur_s, "rank": rank})
	)
	duel.duel_ended.connect(func(tid: String, won: bool):
		sig_ended.append({"id": tid, "won": won})
	)
	player.perfect_dodge_triggered.connect(func(wpos: Vector3):
		player_perfect_dodges.append(wpos)
	)

	# 1. Start live 1v1 duel with Maya & Shutterhop
	var start_res := duel.start_duel("trainer_maya", trainers, player.global_position)
	_assert(bool(start_res.get("accepted", false)), "start_duel('trainer_maya') accepted")
	_assert(duel.is_duel_active(), "is_duel_active() == true during Maya duel")
	_assert(duel.get_active_trainer_id() == "trainer_maya", "get_active_trainer_id() == 'trainer_maya'")
	_assert(duel.get_opponent_node() == maya_comp, "get_opponent_node() returns Maya's live Shutterhop anchor Node3D")
	_assert(duel.coherence_max >= 80 and duel.coherence_max <= 95, "Shutterhop Coherence scaled cleanly in 80..95 (got %d)" % duel.coherence_max)
	_assert(duel.poise_max >= 70 and duel.poise_max <= 85, "Shutterhop Poise scaled cleanly in 70..85 (got %d)" % duel.poise_max)
	_assert(sig_started.size() == 1, "duel_started signal emitted once")

	# Verify Lock-On works directly onto Maya's live Shutterhop node!
	player.set_lock_on_target(duel.get_opponent_node())
	_assert(player.is_locked_on() and player.get_lock_on_target() == maya_comp, "PlayerController Lock-On attaches directly to Maya's Shutterhop")

	# Verify Maya entered DUEL_SIDELINE and cheers during step_trainers
	trainers.step_trainers(0.05, player.global_position)
	var maya_during := trainers.get_trainer_by_id("trainer_maya")
	_assert(bool(maya_during.get("duel_active", false)), "Maya marked duel_active == true in NYCNPCTrainers")
	_assert(int(maya_during.get("state", -1)) == NPCTrainersCls.TrainerState.DUEL_SIDELINE, "Maya entered DUEL_SIDELINE cheering state")

	# 2. Step duel until Flashbulb Glare Optical telegraph -> Perfect Dodge window -> Execute!
	var saw_telegraph: bool = false
	var saw_pd_window: bool = false
	var tested_player_pd: bool = false
	var dt: float = 1.0 / 60.0
	for _step in range(540):
		var opp_pos: Vector3 = duel.get_opponent_node().position
		player.global_position = opp_pos + Vector3(3.2, 0.0, 0.0)
		duel.step_duel(dt, player.global_position, player)
		trainers.step_trainers(dt, player.global_position)
		if duel.is_telegraphing_attack():
			saw_telegraph = true
			_assert(maya_comp.call("is_telegraphing_attack") == true, "Opponent anchor mirrors is_telegraphing_attack() == true")
		if duel.is_in_perfect_dodge_window():
			saw_pd_window = true
			if not tested_player_pd:
				tested_player_pd = true
				player.cd_dash = 0.0
				player.trigger_dash()
		if sig_executes.size() >= 3:
			break

	_assert(saw_telegraph and sig_telegraphs.size() >= 3, "Maya's Shutterhop telegraphed >= 3 attacks (got %d)" % sig_telegraphs.size())
	_assert(saw_pd_window, "is_in_perfect_dodge_window() activated cleanly during telegraphed windup")
	_assert(player_perfect_dodges.size() >= 1, "Perfect Dodge Witch-Time triggered seamlessly against Trainer attack (count=%d)" % player_perfect_dodges.size())
	_assert(sig_executes.size() >= 3, "Maya's Shutterhop executed all 3 bespoke moves (got %d)" % sig_executes.size())

	var seen_moves: Array[String] = []
	for ex in sig_executes:
		seen_moves.append(String(ex["move"]))
	_assert(seen_moves.has("Flashbulb Glare"), "Maya executed 'Flashbulb Glare' (Optical beam cone)")
	_assert(seen_moves.has("Shutter Snap"), "Maya executed 'Shutter Snap' (Kinetic lunge)")
	_assert(seen_moves.has("Full Exposure"), "Maya executed 'Full Exposure' (Optical ring burst)")
	_assert(String(sig_telegraphs[0]["channel"]) == "Optical", "First Maya telegraph channel is Optical")

	# 3. Apply deterministic integer player hits -> status tags -> Coherence Break -> 1.5x Stagger -> Victory!
	duel.record_style_rank("S+")
	var coh_before: int = duel.coherence
	var hit1 := duel.apply_player_hit(14000, 38000, Vector3(2.0, 0.0, 0.0), "Fluid", [], Color("#38C4FF"))
	_assert(bool(hit1.get("accepted", false)) and duel.coherence == coh_before - 14, "Exact integer Coherence hit: %d -> %d" % [coh_before, duel.coherence])
	_assert(duel.status_tags.has("WET") and duel.status_tags.has("CONDUCTIVE"), "Fluid hit applied WET + CONDUCTIVE status tags")

	var hit2 := duel.apply_player_hit(16000, 52000, Vector3(3.0, 0.0, 0.0), "Electric", [], Color("#3CE8FF"))
	_assert(bool(hit2.get("triggered_break", false)) and duel.is_staggered, "Poise depleted cleanly -> Coherence Break STAGGERED triggered!")
	_assert(sig_breaks.size() == 1, "duel_coherence_break signal emitted once")
	_assert(bool(maya_comp.get("is_staggered")), "Opponent anchor mirrors is_staggered == true for Lock-On Reticle")

	# Verify exact 1.5x integer stagger damage amplification: 20000 -> 30000 (30 Coherence)!
	var coh_stag_before: int = duel.coherence
	var hit3 := duel.apply_player_hit(20000, 15000, Vector3(4.0, 0.0, 0.0), "Kinetic", [], Color("#FFD454"))
	_assert(int(hit3.get("damage_milli", 0)) == 30000 and duel.coherence == maxi(0, coh_stag_before - 30), "Staggered hit applies exact 1.5x integer bonus (20 -> 30 dmg)")

	# Finishing Counter-Shatter blows to complete duel victory!
	var finisher := duel.apply_player_hit(50000, 20000, Vector3(5.0, 0.0, 0.0), "Thermal", [], Color("#5CF6FF"))
	_assert(bool(finisher.get("victory", false)), "Finisher reduced Shutterhop Coherence to 0 -> victory!")
	_assert(not duel.is_duel_active(), "is_duel_active() == false after victory")
	_assert(sig_victories.size() == 1, "duel_victory emitted once")
	_assert(String(sig_victories[0]["id"]) == "trainer_maya" and String(sig_victories[0]["rank"]) == "S+", "duel_victory carries trainer_maya & S+ rank")
	_assert(sig_ended.size() == 1 and bool(sig_ended[0]["won"]), "duel_ended emitted with player_won == true")
	_assert(duel.get_defeated_trainer_ids().has("trainer_maya"), "get_defeated_trainer_ids() records trainer_maya")

	# 4. Verify Maya's post-victory `[F] REMATCH` prompt & `★` nametag badge!
	var maya_after := trainers.get_trainer_by_id("trainer_maya")
	var tag_main: Label3D = maya_after.get("nametag_main", null)
	_assert(tag_main != null and not tag_main.visible and bool(maya_after.get("defeated", false)) and String(maya_after.get("tag_status", "")) == "DEFEATED", "Maya's defeat is a state on her record (status '%s'), no symbol and no 3D tag" % String(maya_after.get("tag_status", "")))
	var near_after := trainers.get_nearest_interactable_trainer((maya_after["pos"] as Vector3) + Vector3(2.0, 0.0, 0.0), 8.5)
	_assert(String(near_after.get("prompt_text", "")) == "REMATCH MAYA & SHUTTERHOP" and String(near_after.get("action_key", "")) == "F", "Post-victory prompt updates to 'REMATCH MAYA & SHUTTERHOP' with its key apart (got '%s')" % String(near_after.get("prompt_text", "")))
	_assert(bool(near_after.get("defeated", false)), "Nearest interactable reports defeated == true")

	# 5. Verify Devon (Lacelope), Marcus (Plushdamper + Bolster Guard), and Clara (Verdelume) kits & cancel_duel()
	for tid in ["trainer_devon", "trainer_marcus", "trainer_clara"]:
		var tr_r := trainers.get_trainer_by_id(tid)
		var tpos: Vector3 = tr_r["pos"] as Vector3
		var res_t := duel.start_duel(tid, trainers, tpos + Vector3(3.0, 0.0, 0.0))
		_assert(bool(res_t.get("accepted", false)), "Started duel cleanly with %s" % tid)
		_assert(duel.coherence_max >= 80 and duel.coherence_max <= 95, "%s Coherence in 80..95 (%d)" % [tid, duel.coherence_max])
		_assert(duel.poise_max >= 70 and duel.poise_max <= 85, "%s Poise in 70..85 (%d)" % [tid, duel.poise_max])

		var move_names_t: Array[String] = []
		var saw_punish: bool = false
		for _s in range(600):
			var op_p: Vector3 = duel.get_opponent_node().position
			duel.step_duel(dt, op_p + Vector3(2.6, 0.0, 0.0), null)
			var mv_info := duel.get_current_move_info()
			var mn := String(mv_info.get("move_name", ""))
			if not mn.is_empty() and not move_names_t.has(mn):
				move_names_t.append(mn)
			if duel.is_in_punish_window():
				saw_punish = true
			if move_names_t.size() >= 3 and (tid != "trainer_marcus" or saw_punish):
				break

		_assert(move_names_t.size() == 3, "%s cycled all 3 bespoke species moves (%s)" % [tid, ", ".join(move_names_t)])
		if tid == "trainer_marcus":
			_assert(move_names_t.has("Quilt Tremor") and move_names_t.has("Bolster Guard") and move_names_t.has("Cushion Slam"), "Marcus kit matches Quilt Tremor / Bolster Guard / Cushion Slam")
			_assert(saw_punish, "Marcus's Bolster Guard opens explicit punish window")
		elif tid == "trainer_devon":
			_assert(move_names_t.has("Heel-Counter Kick") and move_names_t.has("Fresh-Tread Slick") and move_names_t.has("Apex Stride"), "Devon kit matches Heel-Counter Kick / Fresh-Tread Slick / Apex Stride")
		elif tid == "trainer_clara":
			_assert(move_names_t.has("Brass Filament Beam") and move_names_t.has("Shade Pulse") and move_names_t.has("Kiln Flare"), "Clara kit matches Brass Filament Beam / Shade Pulse / Kiln Flare")

		duel.cancel_duel()
		_assert(not duel.is_duel_active(), "cancel_duel() cleanly exited duel with %s" % tid)

	root.remove_child(world_root)
	world_root.free()
	print("  All 4 NYC Trainer Duel AIs, Perfect Dodge, Coherence Break, Victory & Rematch verified!")


func _test_combat_feedback_overlay() -> void:
	print("\n[2/3] Testing CombatFeedbackOverlay Popup Non-Overlap, Victory Banner & Tag-In Flash...")
	var overlay := CombatOverlayCls.new()
	overlay.name = "TestCombatFeedbackOverlay"
	root.add_child(overlay)
	overlay.size = Vector2(1280.0, 720.0)

	# 1. Spawn simultaneous reaction pills + counter/crit headlines at same world spot and push them to top clamp!
	var same_spot := Vector3(12.0, 0.0, -10.0)
	overlay.spawn_damage_popup(same_spot, 0, "reaction", "HYDRANT RUPTURE!")
	overlay.spawn_damage_popup(same_spot, 0, "reaction", "ARC CHAIN x2!")
	overlay.spawn_damage_popup(same_spot, 48, "counter", "COUNTER SHATTER!")
	overlay.spawn_damage_popup(same_spot, 34, "crit", "FINISHER")

	# Force offsets way upward to stress-test the exact top-edge clamping collision from 09_play_wash_sq_combat_vfx.png!
	for p in overlay._popups:
		if bool(p["active"]):
			p["offset_xy"] = Vector2(0.0, -420.0)

	var rects := overlay.get_popup_screen_rects(Vector2(1280.0, 720.0))
	_assert(rects.size() == 3, "strict <=1 status banner cap + 2 damage numbers laid out cleanly (got %d)" % rects.size())
	_assert(overlay.get_active_status_banner_count() == 1, "At most 1 concurrent status/reaction banner active at a time (got %d)" % overlay.get_active_status_banner_count())

	var pill_rects: Array[Dictionary] = []
	var headline_rects: Array[Dictionary] = []
	for rinfo in rects:
		var sp: Vector2 = rinfo["screen_pos"] as Vector2
		if bool(rinfo["is_pill"]):
			pill_rects.append(rinfo)
			_assert(sp.y >= 104.0 - 0.01, "Reaction pill '%s' clamps at y >= 104.0 (got %.1f)" % [String(rinfo["text"]), sp.y])
		else:
			headline_rects.append(rinfo)
			_assert(sp.y >= 152.0 - 0.01, "Counter/Crit headline '%s' clamps at y >= 152.0 (got %.1f)" % [String(rinfo["text"]), sp.y])

	var overlap_count: int = 0
	for pr in pill_rects:
		var r_p: Rect2 = pr["rect"] as Rect2
		for hr in headline_rects:
			var r_h: Rect2 = hr["rect"] as Rect2
			if r_p.intersects(r_h):
				overlap_count += 1
	_assert(overlap_count == 0, "ZERO overlap between reaction pills and COUNTER/CRIT headlines (overlaps=%d)" % overlap_count)

	# Also verify two headlines don't overlap each other!
	var headline_self_overlap: int = 0
	for i in range(headline_rects.size()):
		for j in range(i + 1, headline_rects.size()):
			if (headline_rects[i]["rect"] as Rect2).intersects(headline_rects[j]["rect"] as Rect2):
				headline_self_overlap += 1
	_assert(headline_self_overlap == 0, "ZERO overlap between stacked COUNTER & CRIT headlines (overlaps=%d)" % headline_self_overlap)

	# 2. Verify Celebratory Duel Victory Banner (3.2s, zero extra Control nodes!)
	var child_count_before: int = overlay.get_child_count()
	overlay.trigger_victory_banner("DUEL VICTORY", "MAYA & SHUTTERHOP DEFEATED · 14.2S", "S+")
	_assert(overlay.is_victory_banner_active(), "trigger_victory_banner() activates banner cleanly")
	_assert(overlay.get_child_count() == child_count_before, "Victory banner adds ZERO extra Control nodes")
	var v_st := overlay.get_victory_banner_state()
	_assert(String(v_st["title"]) == "DUEL VICTORY" and String(v_st["rank"]) == "S+", "Victory banner stores title & S+ rank")
	overlay.step_overlay(1.6)
	_assert(overlay.is_victory_banner_active(), "Victory banner still active mid-display at 1.6s")
	overlay.step_overlay(1.7)
	_assert(not overlay.is_victory_banner_active(), "Victory banner fades cleanly after 3.2s")

	# 3. Verify ZZZ-Style Quick-Assist Tag-In Flash (0.45s, zero extra Control nodes!)
	overlay.trigger_tag_in_flash("Voltcoil", Color("#3CE8FF"))
	_assert(overlay.is_tag_in_flash_active(), "trigger_tag_in_flash() activates flash cleanly")
	_assert(overlay.get_child_count() == child_count_before, "Tag-in flash adds ZERO extra Control nodes")
	var t_st := overlay.get_tag_in_flash_state()
	_assert(String(t_st["species_name"]) == "VOLTCOIL", "Tag-in flash stores species name VOLTCOIL")
	overlay.step_overlay(0.20)
	_assert(overlay.is_tag_in_flash_active(), "Tag-in flash still active at 0.20s")
	overlay.step_overlay(0.30)
	_assert(not overlay.is_tag_in_flash_active(), "Tag-in flash clears cleanly after 0.45s")

	root.remove_child(overlay)
	overlay.free()
	print("  Popup vertical separation (0 overlaps), 3.2s Victory Banner & 0.45s Tag-In Flash verified!")


func _test_audio_engine_london_and_sfx() -> void:
	print("\n[3/3] Auditing ScanmonAudioEngine (London 32kHz Stem, Victory/Tag-In 44.1kHz HD, PCM/Peak/Budget)...")
	var audio := AudioEngineCls.new()
	audio.name = "TestScanmonAudioEngine"
	root.add_child(audio)

	# 1. Verify core prewarm budget strictly <= 1024 KB BEFORE lazy-loading extended/music stems!
	var prewarm_stats := audio.get_synthesized_bank_stats()
	var core_kb: float = float(prewarm_stats.get("total_kb", 9999.0))
	var core_count: int = int(prewarm_stats.get("bank_count", 0))
	_assert(core_count == 30, "Core prewarm synthesizes exactly 30 stereo SFX buffers (got %d)" % core_count)
	_assert(core_kb <= 1024.0, "Core prewarm SFX footprint <= 1024 KB (got %.2f KB)" % core_kb)

	# 2. Verify set_music_context() across NYC, Tokyo, and 3rd Global City London Soho!
	audio.set_music_context("london_soho", "explore", 0.0)
	var m_lon_exp := audio.get_music_state_info()
	_assert(String(m_lon_exp.get("city_id", "")) == "london_soho", "set_music_context('london_soho') sets city_id='london_soho'")
	_assert(String(m_lon_exp.get("explore_stem_key", "")) == "music_london_explore", "London explore routes to 'music_london_explore'")
	_assert(String(m_lon_exp.get("ambience_stem_key", "")) == "london_soho_ambience", "London ambience routes to 'london_soho_ambience'")
	_assert(float(m_lon_exp.get("combat_intensity", 1.0)) <= 0.001, "London explore sets combat_intensity == 0.0")

	audio.set_music_context("london", "combat", 0.85)
	var m_lon_cmb := audio.get_music_state_info()
	_assert(String(m_lon_cmb.get("city_id", "")) == "london_soho", "'london' alias resolves to 'london_soho'")
	_assert(String(m_lon_cmb.get("music_state", "")) == "combat", "set_music_context('london', 'combat', 0.85) sets combat mode")
	_assert(absf(float(m_lon_cmb.get("combat_intensity", 0.0)) - 0.85) < 0.01, "Combat intensity set to 0.85")

	audio.set_music_context("northern_soho", "explore", 0.0)
	_assert(String(audio.get_music_state_info().get("city_id", "")) == "nyc_manhattan_lower", "NYC 'northern_soho' still maps cleanly to nyc_manhattan_lower")

	audio.set_music_context("tokyo_shibuya", "explore", 0.0)
	_assert(String(audio.get_music_state_info().get("explore_stem_key", "")) == "music_tokyo_explore", "Tokyo maps cleanly to music_tokyo_explore")

	# 3. Verify convenience playback helpers
	audio.play_duel_victory_fanfare()
	_assert(String(audio.get_last_played_info().get("key", "")) == "duel_victory_fanfare", "play_duel_victory_fanfare() dispatches duel_victory_fanfare")
	audio.play_tag_in_assist()
	_assert(String(audio.get_last_played_info().get("key", "")) == "tag_in_assist", "play_tag_in_assist() dispatches tag_in_assist")

	# 4. Full PCM Stereo, Peak Amplitude (<= 0.94), Zero Clipping & Duration Audit across ALL keys!
	var all_keys := audio.get_all_bank_keys()
	_assert(all_keys.has("music_london_explore"), "ALL_BANK_KEYS includes music_london_explore")
	_assert(all_keys.has("duel_victory_fanfare"), "ALL_BANK_KEYS includes duel_victory_fanfare")
	_assert(all_keys.has("tag_in_assist"), "ALL_BANK_KEYS includes tag_in_assist")

	var max_peak_all: float = 0.0
	var total_clips: int = 0
	var stereo_16_count: int = 0
	var key_peaks: Dictionary = {}

	for k in all_keys:
		var wav := audio.get_stream(k)
		_assert(wav != null, "Stream synthesized non-null: %s" % k)
		if wav == null:
			continue
		var is_st16: bool = (wav.format == AudioStreamWAV.FORMAT_16_BITS and wav.stereo)
		_assert(is_st16, "Stream is 16-bit Stereo PCM: %s" % k)
		if is_st16:
			stereo_16_count += 1
		var pcm: PackedByteArray = wav.data
		var frames: int = pcm.size() / 4
		_assert(frames > 64 and (pcm.size() % 4) == 0, "Stream has valid interleaved stereo frames: %s (%d frames)" % [k, frames])

		var peak_i: int = 0
		var clip_i: int = 0
		var energy: float = 0.0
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
			energy += float(sl * sl + sr * sr)

		var peak_f: float = float(peak_i) / 32767.0
		if peak_f > max_peak_all:
			max_peak_all = peak_f
		total_clips += clip_i
		key_peaks[k] = snappedf(peak_f, 0.0001)
		_assert(peak_f > 0.05 and peak_f <= 0.94, "Stream peak in (0.05, 0.94]: %s (peak=%.4f)" % [k, peak_f])
		_assert(clip_i == 0, "Zero PCM clipping samples in %s (clips=%d)" % [k, clip_i])
		_assert(energy > 0.0, "Non-silent audio energy in %s" % k)

	# 5. Exact duration & phase-lock checks for new assets!
	var lon_wav := audio.get_stream("music_london_explore")
	var lon_frames: int = lon_wav.data.size() / 4
	var lon_dur_s: float = float(lon_frames) / float(lon_wav.mix_rate)
	_assert(lon_wav.mix_rate == 32000, "music_london_explore mix_rate == 32000 Hz (got %d)" % lon_wav.mix_rate)
	_assert(absf(lon_dur_s - 8.0) < 0.0005, "music_london_explore exact 8.000s loop duration (got %.4fs)" % lon_dur_s)
	_assert(lon_wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and lon_wav.loop_end == lon_frames, "music_london_explore LOOP_FORWARD exact phase lock")

	var cmb_wav := audio.get_stream("music_combat_layer")
	var cmb_dur_s: float = float(cmb_wav.data.size() / 4) / float(cmb_wav.mix_rate)
	_assert(absf(lon_dur_s - cmb_dur_s) < 0.0005, "music_london_explore (%.4fs) sample-accurate phase-locked to music_combat_layer (%.4fs)" % [lon_dur_s, cmb_dur_s])

	var fanfare_wav := audio.get_stream("duel_victory_fanfare")
	var fanfare_dur_s: float = float(fanfare_wav.data.size() / 4) / float(fanfare_wav.mix_rate)
	_assert(fanfare_wav.mix_rate == 44100, "duel_victory_fanfare mix_rate == 44100 Hz (got %d)" % fanfare_wav.mix_rate)
	_assert(fanfare_dur_s >= 1.20 and fanfare_dur_s <= 1.32, "duel_victory_fanfare duration ~1.25s (got %.3fs)" % fanfare_dur_s)

	var tag_wav := audio.get_stream("tag_in_assist")
	var tag_dur_s: float = float(tag_wav.data.size() / 4) / float(tag_wav.mix_rate)
	_assert(tag_wav.mix_rate == 44100, "tag_in_assist mix_rate == 44100 Hz (got %d)" % tag_wav.mix_rate)
	_assert(tag_dur_s >= 0.32 and tag_dur_s <= 0.40, "tag_in_assist duration ~0.36s (got %.3fs)" % tag_dur_s)

	var final_stats := audio.get_synthesized_bank_stats()
	print("  Audio Audit Summary:")
	print("    Core Prewarm SFX : %d buffers | %.2f KB (budget <= 1024.00 KB)" % [core_count, core_kb])
	print("    All SFX Loaded   : %d buffers | %.2f KB" % [int(final_stats["bank_count"]), float(final_stats["sfx_bank_kb"])])
	print("    Music & Ambience : %d stems   | %.2f KB" % [int(final_stats["music_stems"]), float(final_stats["music_stems_kb"])])
	print("    Stereo 16-bit PCM: %d / %d (100%%) | Max Peak: %.4f (<= 0.94) | Clips: %d" % [stereo_16_count, all_keys.size(), max_peak_all, total_clips])
	print("    New Asset Peaks  : music_london_explore=%.4f | duel_victory_fanfare=%.4f | tag_in_assist=%.4f" % [
		float(key_peaks.get("music_london_explore", 0.0)),
		float(key_peaks.get("duel_victory_fanfare", 0.0)),
		float(key_peaks.get("tag_in_assist", 0.0)),
	])

	root.remove_child(audio)
	audio.free()
