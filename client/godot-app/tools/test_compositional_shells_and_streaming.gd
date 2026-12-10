extends SceneTree
## Automated Verification Suite - SCANMON Flagship Engine, Runtime Streaming,
## Dynamic VFX/Audio, Cloud World Sync, 10 Named NPCs, 4-City Weather & Combat Juice.
##
## Run headless:
## /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_compositional_shells_and_streaming.gd

const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const VFXPoolCls = preload("res://world/reaction_vfx_pool.gd")
const AudioEngineCls = preload("res://audio/scanmon_audio_engine.gd")
const RoomSyncCls = preload("res://net/room_sync_client.gd")
const QuestStoreCls = preload("res://sim_core/quest_store.gd")
const ProgStoreCls = preload("res://sim_core/progression_store.gd")
const GlobalTrainersCls = preload("res://world/global_city_trainers.gd")
const NYCLoaderCls = preload("res://world/nyc_chunk_loader.gd")
const CitySwitcherCls = preload("res://world/world_city_switcher.gd")
const LondonBuilderCls = preload("res://world/london_city_builder.gd")
const SeoulBuilderCls = preload("res://world/seoul_city_builder.gd")
const PlayerCtrlCls = preload("res://combat/player_controller.gd")
const SquadAICls = preload("res://combat/squad_ai_controller.gd")
const TrainerCtrlCls = preload("res://combat/trainer_controller.gd")

var _passed: int = 0
var _failed: int = 0
var _done: bool = false
var _t0_ms: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("[FAIL] %s" % msg)
		print("  FAIL: %s" % msg)


func _count_raw_primitives(node: Node) -> int:
	var count := 0
	if node is MeshInstance3D:
		var m: Mesh = (node as MeshInstance3D).mesh
		if m is PrimitiveMesh:
			count += 1
	for c in node.get_children():
		count += _count_raw_primitives(c)
	return count


func _initialize() -> void:
	_t0_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	_run_all()
	var elapsed_ms: int = Time.get_ticks_msec() - _t0_ms
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%d ms)" % [_passed, _passed + _failed, elapsed_ms])
	print("STATUS: %s (%d failures)" % ["PASS" if _failed == 0 else "FAIL", _failed])
	quit(0 if _failed == 0 else 1)
	return true


func _run_all() -> void:
	print("=================================================================")
	print("SCANMON Flagship Verification Suite")
	print("=================================================================")
	_test_lane1_5_weird_compositional_species()
	_test_lane2_runtime_shell_cache_and_hotswap()
	_test_lane3_dynamic_vfx_and_audio_timbre()
	_test_lane4_gateway_quests_and_zero_creep_evolutions()
	_test_lane5_10_named_npcs_4city_weather_and_combat_juice()
	# Clean static caches so headless exit reports 0 leaks
	Assembler.clear_caches()
	GlobalTrainersCls.clear_caches()
	TrainerCtrlCls.clear_caches()
	NYCLoaderCls.clear_asset_caches()
	CitySwitcherCls.clear_asset_caches()
	LondonBuilderCls.clear_asset_caches()
	SeoulBuilderCls.clear_asset_caches()


func _test_lane1_5_weird_compositional_species() -> void:
	print("\n[1/5] Live Opus 5.5 Compositional Species & Contact Shadows...")
	var bps: Array = Assembler.load_wave11_discovered_species()
	_assert(bps.size() == 5, "Loaded all 5 live Opus 5.5 weird compositional species (got %d)" % bps.size())

	var expected_names: Array[String] = ["Crustspring", "Grindply", "Scrollquaver", "Thumbstrider", "Glazebough"]
	var found_names: Array[String] = []
	for item in bps:
		var bp: Dictionary = item as Dictionary
		var dname: String = String(bp.get("display_name", ""))
		found_names.append(dname)
		var cb: Dictionary = bp.get("combat_budget", {})
		var tot_pts: int = int(cb.get("total_pts", 0))
		var stats_p: int = int(cb.get("stats_pts", 0))
		_assert(tot_pts >= 840 and tot_pts <= 1560, "%s rarity-tiered combat budget within 840..1560 (%d)" % [dname, tot_pts])
		_assert(stats_p >= 280 and stats_p <= 620, "%s stats_pts within rarity range (%d)" % [dname, stats_p])

		var drv := Assembler.assemble_creature(bp, Color("#CFE6FF"), true)
		_assert(drv != null, "%s assembled cleanly onto canonical living rig" % dname)
		if drv != null:
			_assert(_count_raw_primitives(drv) == 0, "%s uses 0 raw Godot primitives" % dname)
			var sh := drv.find_child("CreatureContactShadow", true, false)
			_assert(sh != null and sh is MeshInstance3D, "%s has grounded ArrayMesh CreatureContactShadow" % dname)
			drv.free()

	for req in expected_names:
		_assert(found_names.has(req), "catalog includes %s" % req)
	print("  PASS: All 5 live compositional species assemble cleanly with 0 raw primitives & grounded shadows.")


func _test_lane2_runtime_shell_cache_and_hotswap() -> void:
	print("\n[2/5] Runtime .glb Shell LRU Cache, SHA-256 Verification & Live Hot-Swap...")
	var test_cache := "user://test_shells_w11"
	var abs_cache := ProjectSettings.globalize_path(test_cache)
	DirAccess.make_dir_recursive_absolute(abs_cache)

	var sample_shell_path := "res://assets/creatures/shells/crustspring_torso.glb"
	_assert(FileAccess.file_exists(sample_shell_path), "Sample compositional shell exists at %s" % sample_shell_path)
	var sample_bytes := FileAccess.get_file_as_bytes(sample_shell_path)
	var real_sha := Assembler.compute_sha256_hex(sample_bytes)
	_assert(Assembler.is_valid_sha256_hex(real_sha), "Computed valid 64-hex SHA-256 digest")

	# 1. Store verified shell into isolated LRU cache
	var st_ok := Assembler.store_verified_shell_glb("live_toaster_test", sample_bytes, real_sha, test_cache, 200_000)
	_assert(bool(st_ok.get("ok", false)), "store_verified_shell_glb accepted valid GLB + exact SHA-256")
	var resolved := Assembler.get_verified_cached_shell_path("shell:live_toaster_test", real_sha, test_cache)
	_assert(resolved == "%s/live_toaster_test.glb" % test_cache, "get_verified_cached_shell_path resolved cached shell")

	# 2. Tamper & security rejections
	var bad_sha := "0".repeat(64)
	var st_bad_sha := Assembler.store_verified_shell_glb("tampered_shell", sample_bytes, bad_sha, test_cache, 200_000)
	_assert(not bool(st_bad_sha.get("ok", true)), "store_verified_shell_glb rejected mismatched SHA-256")
	var st_bad_magic := Assembler.store_verified_shell_glb("bad_magic", "NOT_A_GLB_FILE".to_utf8_buffer(), Assembler.compute_sha256_hex("NOT_A_GLB_FILE".to_utf8_buffer()), test_cache, 200_000)
	_assert(not bool(st_bad_magic.get("ok", true)), "store_verified_shell_glb rejected non-GLB magic bytes")
	_assert(Assembler.get_verified_cached_shell_path("shell:live_toaster_test", bad_sha, test_cache) == "", "get_verified_cached_shell_path blocked load when expected SHA mismatches")

	# 3. Bounded LRU eviction when adding a second shell that exceeds small tight test cap
	var second_bytes := FileAccess.get_file_as_bytes("res://assets/creatures/shells/grindply_torso.glb")
	var second_sha := Assembler.compute_sha256_hex(second_bytes)
	var tiny_cap: int = maxi(sample_bytes.size(), second_bytes.size()) + 1024
	var st_ev := Assembler.store_verified_shell_glb("live_board_test", second_bytes, second_sha, test_cache, tiny_cap)
	_assert(bool(st_ev.get("ok", false)), "Second shell stored cleanly under tight LRU cap")
	var ev_arr: Array = st_ev.get("evicted_shas", [])
	_assert(ev_arr.size() >= 1, "Bounded LRU evicted oldest shell when cache cap exceeded")

	# 4. Live hot-swap onto a creature currently on canonical modular parts + sequential hash merge (P1-2)!
	var crest_bytes := FileAccess.get_file_as_bytes("res://assets/creatures/shells/crustspring_crest.glb")
	var crest_sha := Assembler.compute_sha256_hex(crest_bytes)
	Assembler.store_verified_shell_glb("live_crest_test", crest_bytes, crest_sha, test_cache, 500_000)
	# Also ensure quadruped shell mount height elevates shells above quadruped torso peak (P1-5)
	var quad_mount: Dictionary = Assembler._get_dynamic_torso_shell_mount("quadruped")
	_assert((quad_mount["offset"] as Vector3).y >= 0.26 and float(quad_mount["scale"]) >= 1.65, "P1-5: Quadruped torso shell mount elevated cleanly above torso peak (y=%.2f, scale=%.2f)" % [(quad_mount["offset"] as Vector3).y, float(quad_mount["scale"])])

	var goldens := Assembler.load_golden_blueprints()
	var base_bp: Dictionary = (goldens[0] as Dictionary).duplicate(true)
	var drv := Assembler.assemble_creature(base_bp, Color("#CFE6FF"), true)
	_assert(drv != null, "Assembled base creature for live hot-swap test")
	var swap_ok := Assembler.hot_swap_creature_shells(
		drv,
		"shell:live_board_test",
		"",
		second_sha,
		"",
		test_cache
	)
	_assert(swap_ok, "Pipeline3BAssembler.hot_swap_creature_shells hot-swapped torso shell seamlessly")
	var swap_crest_ok := Assembler.hot_swap_creature_shells(
		drv,
		"",
		"shell:live_crest_test",
		"",
		crest_sha,
		test_cache
	)
	_assert(swap_crest_ok, "Sequential crest hot-swap succeeded cleanly")
	var merged_hashes: Dictionary = drv._locked_blueprint.get("morphology", {}).get("shell_hashes", {})
	_assert(String(merged_hashes.get("torso_sha256", "")) == second_sha and String(merged_hashes.get("crest_sha256", "")) == crest_sha, "P1-2: Sequential torso + crest hot-swaps preserved BOTH shell_hashes non-destructively")
	if drv != null:
		drv.free()

	# 5. RoomSyncClient handles inbound species_shell_ready WS frame & enforces same-origin Bearer guard (P2-2)
	var rsc := RoomSyncCls.new()
	root.add_child(rsc)
	rsc.set_gateway_http_base_url("http://127.0.0.1:8787", "secret_lan_token")
	var failed_reasons: Array = []
	rsc.shell_download_failed.connect(func(_sl: String, _sh: String, reason: String) -> void: failed_reasons.append(reason))
	var evil_ok := rsc.request_shell_download("evil_shell", bad_sha, "https://attacker.example/v1/shells/%s.glb" % bad_sha, "species_evil")
	_assert(not evil_ok and failed_reasons.has("UNTRUSTED_SHELL_ORIGIN"), "P2-2: RoomSyncClient blocked cross-origin shell URL to protect Bearer token")
	var traversal_ok := rsc.request_shell_download("evil_path", bad_sha, "/v1/shells/../../etc/passwd", "species_evil")
	_assert(not traversal_ok and failed_reasons.has("UNTRUSTED_SHELL_PATH"), "P2-2: RoomSyncClient blocked non-canonical shell path")
	var got_ready: Array = []
	rsc.species_shell_ready.connect(func(p: Dictionary) -> void: got_ready.append(p))
	rsc._handle_inbound_text(JSON.stringify({
		"type": "species_shell_ready",
		"species_id": "species_live_test",
		"display_name": "LiveTest",
		"modular_parts": {"back_shell": "shell:crustspring_torso"},
		"shell_hashes": {"back_shell": real_sha},
	}))
	_assert(got_ready.size() == 1 and String((got_ready[0] as Dictionary).get("species_id", "")) == "species_live_test", "RoomSyncClient emitted species_shell_ready signal on WS push")
	root.remove_child(rsc)
	rsc.free()

	# Cleanup temporary test shell cache directory
	var d_clean := DirAccess.open(abs_cache)
	if d_clean != null:
		d_clean.list_dir_begin()
		var fname := d_clean.get_next()
		while not fname.is_empty():
			if not d_clean.current_is_dir():
				d_clean.remove(fname)
			fname = d_clean.get_next()
		d_clean.list_dir_end()
	DirAccess.remove_absolute(abs_cache)
	print("  PASS: LRU disk cache, SHA-256 tamper guard, eviction, live hot-swap & WS push verified.")


func _test_lane3_dynamic_vfx_and_audio_timbre() -> void:
	print("\n[3/5] Data-Driven VFX Recipes (6 Profiles) & Parametric Audio Timbre...")
	var vfx := VFXPoolCls.new()
	root.add_child(vfx)
	_assert(VFXPoolCls.MAX_POOLED_SHARDS <= 40, "ReactionVFXPool pooled shard cap <= 40 (%d)" % VFXPoolCls.MAX_POOLED_SHARDS)

	var profiles: Array[String] = ["beam", "orb_volley", "cone_sweep", "ground_geyser", "shock_ring", "orbit_shards"]
	for prof in profiles:
		var vfx_res: Dictionary = vfx.spawn_from_vfx_recipe(
			Vector3(0.0, 0.7, 0.0),
			Vector3(0.0, 0.0, 1.0),
			Vector3(0.0, 0.7, 4.5),
			{
				"profile": prof,
				"palette_hex": ["#FF7A2F", "#FFD54A"],
				"scale": 1.15,
				"trail_density": 0.75,
				"hit_stop_ms": 45,
			},
			"Thermal"
		)
		_assert(String(vfx_res.get("profile", "")) == prof, "ReactionVFXPool.spawn_from_vfx_recipe rendered profile '%s'" % prof)
	vfx.spawn_kaiju_armor_shatter(Vector3(0.0, 4.5, 0.0), Color("#FF7A2F"))
	vfx._process(0.05)
	# Verify all recipe meshes (orb_volley, cone_sweep, orbit_shards) are pure ArrayMesh (0 raw primitives!)
	var w11_prim_count := 0
	for child in vfx.get_children():
		var cname: String = String(child.name)
		if cname.begins_with("VFXOrbVolley") or cname.begins_with("VFXConeSweep") or cname.begins_with("VFXOrbitShard"):
			w11_prim_count += _count_raw_primitives(child)
	_assert(w11_prim_count == 0, "VFX recipe pools use 100%% ArrayMesh (0 raw primitives)")
	root.remove_child(vfx)
	vfx.free()

	var audio := AudioEngineCls.new()
	root.add_child(audio)
	var pre_stats := audio.get_synthesized_bank_stats()
	var prewarm_kb: float = float(pre_stats.get("total_kb", 9999.0))
	_assert(prewarm_kb <= 1024.0, "ScanmonAudioEngine core prewarm stays <= 1024 KB (%.1f KB)" % prewarm_kb)

	var timbres: Array[Dictionary] = [
		{"base_freq_hz": 240.0, "harmonic_ratios": [1.0, 2.75, 4.1], "attack_ms": 8, "decay_ms": 340, "resonance_q": 3.5, "chirp_semitones": 4.0, "transient_kind": "metallic"},
		{"base_freq_hz": 440.0, "harmonic_ratios": [1.0, 2.0, 3.0, 4.0], "attack_ms": 42, "decay_ms": 520, "resonance_q": 2.0, "chirp_semitones": 7.0, "transient_kind": "bowed"},
		{"base_freq_hz": 175.0, "harmonic_ratios": [1.0, 1.5, 2.2], "attack_ms": 14, "decay_ms": 280, "resonance_q": 4.2, "chirp_semitones": -3.5, "transient_kind": "ceramic"},
	]
	for ti in range(timbres.size()):
		var wav := audio.synthesize_voice_from_timbre(timbres[ti], "happy")
		_assert(wav != null and wav.data.size() > 1000, "Synthesized dynamic voice PCM for timbre %d" % ti)
		var peak := _measure_pcm16_peak(wav.data)
		_assert(peak > 0.05 and peak <= 0.96, "Timbre %d PCM peak in (0.05..0.96] (peak=%.3f, 0 clips / 0 silence)" % [ti, peak])
		var played_wav := audio.play_species_voice_from_timbre(timbres[ti], "attack")
		_assert(played_wav != null, "play_species_voice_from_timbre played timbre %d" % ti)
	var post_stats := audio.get_synthesized_bank_stats()
	_assert(float(post_stats.get("total_kb", 9999.0)) <= 1024.0, "Core prewarm memory unchanged after dynamic timbre synthesis")
	_assert(audio.get_dynamic_timbre_cache_size() >= 3, "Dynamic timbre cache stores synthesized runtime voices separately")
	root.remove_child(audio)
	audio.free()
	print("  PASS: All 6 VFX profiles + Kaiju armor shatter + parametric audio timbre verified (<= 1024 KB, 0 clips).")


func _measure_pcm16_peak(pcm: PackedByteArray) -> float:
	var peak := 0.0
	var i := 0
	var n := pcm.size() - 1
	while i < n:
		var s: int = pcm[i] | (pcm[i + 1] << 8)
		if s >= 32768:
			s -= 65536
		var a := absf(float(s)) / 32768.0
		if a > peak:
			peak = a
		i += 2
	return peak


func _test_lane4_gateway_quests_and_zero_creep_evolutions() -> void:
	print("\n[4/5] Gateway Quests Hydrate/Fallback & 0-pt Evolution Guard...")
	var qstore := QuestStoreCls.new()
	var offline_count := qstore.get_all_quests().size()
	_assert(offline_count >= 8, "QuestStore has >= 8 offline fallback quests (%d)" % offline_count)

	# Hydrate gateway JSON quests cleanly
	var ok_load := qstore.load_catalog_from_gateway_json({
		"schema_version": "scanmon.world_quests.v1",
		"quests": [
			{
				"quest_id": "quest_gw_toaster",
				"city_id": "nyc_manhattan_lower",
				"npc_id": "trainer_maya",
				"title": "Toast & Glaze",
				"subtitle": "Scan a chrome appliance",
				"target_kind": "material",
				"target_value": "metal_alloy",
				"reward_xp": 220,
				"reward_badge": "CHROME_SCOUT",
			}
		]
	})
	_assert(ok_load and qstore.get_all_quests().size() == 1, "QuestStore hydrated gateway-served quest catalog")
	# Malformed/empty payload keeps existing valid catalog safely
	var bad_load := qstore.load_catalog_from_gateway_json({"schema_version": "scanmon.world_quests.v1", "quests": []})
	_assert(not bad_load and qstore.get_all_quests().size() == 1, "QuestStore rejected empty gateway payload without wiping quests")

	var pstore := ProgStoreCls.new()
	var wave11_bps := Assembler.load_wave11_discovered_species()
	var ref_bp: Dictionary = wave11_bps[0] as Dictionary
	var ref_ab: Dictionary = ((ref_bp.get("abilities", []) as Array)[1] as Dictionary).duplicate(true)
	var ref_audit := pstore.validate_ability_dag(ref_ab)
	var base_pts: int = int(ref_audit["computed_cost_pts"])
	var illegal_ab: Dictionary = ref_ab.duplicate(true)
	# Violate Counterplay Law 1 (zero telegraph!) + inflate magnitude_milli for power creep
	var ill_env: Dictionary = illegal_ab.get("envelope", {})
	if ill_env.has("telegraph"):
		(ill_env["telegraph"] as Dictionary)["min_telegraph_ticks"] = 0
	var ill_nodes: Array = illegal_ab.get("dag", {}).get("nodes", [])
	if not ill_nodes.is_empty():
		(ill_nodes[0] as Dictionary)["magnitude_milli"] = 9500
	var accepted := pstore.register_server_evolutions("species_crustspring", {
		"evolutions": [
			{
				"id": "evo_valid_sidegrade",
				"display_name": "Convection Overclock",
				"slot": String(ref_ab.get("slot", "core_1")),
				"base_slot_cost_pts": base_pts,
				"ability": ref_ab,
			},
			{
				"id": "evo_illegal_creep",
				"display_name": "Zero-Telegraph Power Creep",
				"slot": String(ref_ab.get("slot", "core_1")),
				"base_slot_cost_pts": base_pts,
				"ability": illegal_ab,
			},
		]
	}, ref_bp)
	_assert(accepted == 1 and pstore.has_server_evolutions("species_crustspring"), "ProgressionStore accepted strictly 1 valid 0-pt sidegrade and rejected illegal power-creep proposal (accepted=%d)" % accepted)
	print("  PASS: Gateway QuestStore hydration/fallback & strict 0-pt evolution sidegrade guard verified.")


func _test_lane5_10_named_npcs_4city_weather_and_combat_juice() -> void:
	print("\n[5/5] Distinct Named NPCs, 4-City Weather & Combat Juice...")
	# A. Verify ALL 10 Named City NPCs use flagship hero_trainer.glb + bespoke distinct <npc_id>_kit.glb!
	var gct := GlobalTrainersCls.new()
	root.add_child(gct)
	var seen_kits: Dictionary = {}
	var total_named_npcs := 0
	for city_id in ["nyc_manhattan_lower", "tokyo_shibuya", "london_soho", "seoul_hongdae"]:
		var n_sp := gct.spawn_for_city(city_id)
		_assert(n_sp >= 2, "City %s spawned %d named NPCs" % [city_id, n_sp])
		for tr in gct.trainers:
			var tid: String = String(tr["id"])
			var kit_path: String = String(tr.get("npc_kit_path", ""))
			_assert(bool(tr.get("uses_hero_rig", false)), "%s uses flagship hero_trainer.glb rig (0 recycled pedestrians)" % tid)
			_assert(bool(tr.get("npc_kit_loaded", false)), "%s mounted bespoke district accessory kit (%s)" % [tid, kit_path])
			_assert(not seen_kits.has(kit_path), "%s kit GLB is unique (%s)" % [tid, kit_path])
			seen_kits[kit_path] = tid
			var tnode: Node3D = tr.get("trainer_node", null)
			_assert(tnode != null and _count_raw_primitives(tnode) == 0, "%s visual hierarchy has 0 raw Godot primitives" % tid)
			_assert(tnode != null and tnode.find_child("NPCContactShadow", true, false) != null, "%s has grounded contact shadow" % tid)
			if city_id == "london_soho":
				_assert(tnode.position.y >= 0.092, "P1-4: London NPC %s stands on top of Soho deck_y=0.092 (y=%.3f)" % [tid, tnode.position.y])
			elif city_id == "seoul_hongdae":
				_assert(tnode.position.y >= 0.090, "P1-4: Seoul NPC %s stands on top of Hongdae deck_y=0.090 (y=%.3f)" % [tid, tnode.position.y])
			total_named_npcs += 1
	_assert(total_named_npcs == 10 and seen_kits.size() == 10, "All 10 named city NPCs verified with 10 distinct district kits (%d)" % seen_kits.size())
	gct.clear_trainers(true)
	root.remove_child(gct)
	gct.free()

	# B. Verify 4-City Dynamic Weather & Ambient Polish (0 raw primitives!)
	var nyc := NYCLoaderCls.new()
	root.add_child(nyc)
	nyc.load_chunk(NYCLoaderCls.CHUNK_WASH_SQ_PATH, Vector3.ZERO)
	_assert(nyc.get_steaming_manhole_count() == 4, "NYC Wash Sq built 4 steaming cast-iron manhole grates")
	nyc.step_manhole_steam(0.25)
	var mh_root := nyc.find_child("NYCSteamingManholes", true, false)
	_assert(mh_root != null and _count_raw_primitives(mh_root) == 0, "NYC steaming manholes use 0 raw Godot primitives")
	var mh0 := mh_root.find_child("NYCManholeGrate_00", true, false) as Node3D
	_assert(mh0 != null and mh0.position.y >= 0.044, "P1-4: NYC manhole grate sits flush above Wash Sq plaza deck (y=%.3f)" % (mh0.position.y if mh0 != null else -1.0))
	root.remove_child(nyc)
	nyc.free()

	var tokyo := CitySwitcherCls.new()
	root.add_child(tokyo)
	tokyo.load_tokyo_shibuya()
	_assert(CitySwitcherCls.SAKURA_PETAL_COUNT == 96, "Tokyo Shibuya upgraded to 96 swirling sakura gust petals")
	var petals_node := tokyo.find_child("DriftingSakuraPetals_MM", true, false)
	_assert(petals_node != null and _count_raw_primitives(petals_node) == 0, "Tokyo sakura gusts use 0 raw Godot primitives")
	tokyo.step_ambient(0.1, Vector3.ZERO, false)
	root.remove_child(tokyo)
	tokyo.free()

	var london := LondonBuilderCls.new()
	root.add_child(london)
	london.build_london_world()
	_assert(london.get_london_rain_puddle_count() >= 7, "London Soho built >= 7 glossy wet specular rain puddles (%d)" % london.get_london_rain_puddle_count())
	_assert(london.get_umbrella_pedestrian_count() >= 6, "London Soho equipped >= 6 pedestrians with sculpted rain umbrellas (%d)" % london.get_umbrella_pedestrian_count())
	var pud_root := london.find_child("LondonSpecularRainPuddles", true, false)
	_assert(pud_root != null and _count_raw_primitives(pud_root) == 0, "London rain puddles use 0 raw Godot primitives")
	var pud0 := pud_root.find_child("LondonRainPuddle_00", true, false) as Node3D
	_assert(pud0 != null and pud0.position.y > 0.092, "P1-4: London rain puddles sit visibly above Soho courtyard deck_y=0.092 (y=%.3f)" % (pud0.position.y if pud0 != null else -1.0))
	if london.london_pedestrians != null:
		_assert(_count_raw_primitives(london.london_pedestrians) == 0, "London rain-umbrella pedestrians use 0 raw Godot primitives")
	london.unload_london_world()
	root.remove_child(london)
	london.free()

	var seoul := SeoulBuilderCls.new()
	root.add_child(seoul)
	seoul.build_seoul_world()
	_assert(seoul.get_swaying_neon_lantern_count() == 12, "Seoul Hongdae built 12 swaying neon silk lanterns (%d)" % seoul.get_swaying_neon_lantern_count())
	seoul.step_world(0.5, 1, Vector3.ZERO, Vector3.ZERO, false)
	var lan_root := seoul.find_child("SeoulSwayingNeonLanterns", true, false)
	_assert(lan_root != null and _count_raw_primitives(lan_root) == 0, "Seoul swaying neon lanterns use 0 raw Godot primitives")
	seoul.unload_seoul_world()
	root.remove_child(seoul)
	seoul.free()

	# C. Combat Juice: Camera Zoom-Punch + Smarter Squad AI Combo Chaining
	var player := PlayerCtrlCls.new()
	root.add_child(player)
	player.trigger_camera_zoom_punch(-8.5, 0.30, 0.35)
	_assert(player.get_last_zoom_punch_fov() < 50.0, "PlayerController.trigger_camera_zoom_punch kicked FOV crisply (%.1f)" % player.get_last_zoom_punch_fov())
	player.trigger_directional_hit_nudge(Vector3(0.0, 0.0, 1.0), 0.25)
	player._update_camera(0.05)
	root.remove_child(player)
	player.free()

	var sq := SquadAICls.new()
	root.add_child(sq)
	var goldens := Assembler.load_golden_blueprints()
	sq.configure_roster([goldens[0], goldens[1], goldens[2]])
	sq.set_deployed_count(3, Vector3.ZERO, 0.0)
	var target_dummy := Node3D.new()
	target_dummy.position = Vector3(0.0, 0.0, 3.0)
	root.add_child(target_dummy)
	# Prime squad priming board with Wet and step Voltcoil (Electric) to trigger WET_TO_ELECTRIC chain!
	var chain_events: Array = []
	sq.squad_combo_chain_triggered.connect(func(kind: String, primer: String, det: String, _p: Vector3) -> void:
		chain_events.append({"kind": kind, "primer": primer, "det": det})
	)
	sq.register_external_elemental_prime("Fluid", "Dripdrop", 6.0)
	sq.issue_order("focus", target_dummy)
	for _step in range(48):
		sq.step_squad(0.1, Vector3.ZERO, 0.0, [target_dummy])
		if not chain_events.is_empty():
			break
	_assert(not chain_events.is_empty() and sq.get_combo_chain_history().size() >= 1, "Squad AI coordinated elemental combo chain (%d events)" % chain_events.size())
	sq.set_deployed_count(0, Vector3.ZERO, 0.0)
	root.remove_child(sq)
	sq.free()
	root.remove_child(target_dummy)
	target_dummy.free()

	print("  PASS: All 10 named city NPCs, 4-city weather & Nintendo/HoYoverse combat juice verified.")
