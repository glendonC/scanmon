extends SceneTree
## Towering 12-13 m Kaiju Community Raid & Event Controller Verification Suite (Godot 4.7.2).
##
## Verifies:
##   1. All 4 Towering 12.0-13.0 m Sculpted Kaiju GLB Bosses at native 1.0x (`Vector3.ONE`) scale:
##      - NYC (`nyc_manhattan_lower`) -> `BOILER-HYDRANT LEVIATHAN` (`boss_nyc_boiler_hydrant`, 12.0 m, [0,0,8])
##      - Tokyo (`tokyo_shibuya`) -> `JIHANKI-REX` (`boss_tokyo_jihanki_rex`, 13.0 m, [0,0,6])
##      - London (`london_soho`) -> `CHRONO-BOX SOVEREIGN` (`boss_london_chrono_box`, 12.2 m, [0,0,4])
##      - Seoul (`seoul_hongdae`) -> `AMPSTACK-KAIJU` (`boss_seoul_ampstack_kaiju`, 12.2 m, [0,0,6])
##      Verifies real bounding-box height >= 11.0 m, all 5 NLA animations (`Idle_Loom`, `Telegraph_Slam`,
##      `Shockwave_Roar`, `Stagger_Reeling`, `Weakpoint_Break`), both named weakpoint meshes located inside
##      each GLB, grounded contact shadow disc, towering halo, and ZERO raw Godot primitives!
##   2. Targetable & Destructible Weakpoints (select/cycle/auto-target, HP deduction, shatter -> immediate
##      2x Break Stagger, `Weakpoint_Break` anim, `boss_weakpoint_broken` signal, milestone increment).
##   3. Co-Op Chain Synergy (+25%), Poise Break Stagger (2x stacking), 3.5 s 9.5 m Shockwave Slam cycle &
##      Perfect Dodge Witch-Time window, Victory (+150 XP, Rare Patina, `SNAP RAID GROUP PHOTO` CTA!).
##   4. Full 3-Phase `CommunityEventController` lifecycle:
##      - Phase 1 (`RALLY`): Storm/aurora `WorldEnvironment` shift + 140 m vertical `ArrayMesh` Light Pillar
##        + 20 s countdown + ally rally & audio phase 1 + ZERO raw primitives!
##      - Phase 2 (`ACTIVE_RAID`): Pillar collapse + Kaiju spawn + weakpoint shatter VFX + audio phase 2 -> 3!
##      - Phase 3 (`CELEBRATION`): Golden `ArrayMesh` confetti shower + `group_photo_mode_requested` +
##        bit-exact `WorldEnvironment` restoration!
##   5. Network sync (`room_snapshot`, `boss_state_event`, `boss_weakpoint_broken_event`, `boss_defeated_event`),
## pre-accept WS auth rejection, Design System v2 Raid HUD non-overlap audit at
##      1280x800 & 1206x556 (y = 114..196), and ZERO orphan node leaks!
##
## Run via:
##   /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_coop_boss_raid.gd

const CoopBossCls = preload("res://combat/coop_boss_controller.gd")
const CommunityEventCls = preload("res://combat/community_event_controller.gd")
const AudioEngineCls = preload("res://audio/scanmon_audio_engine.gd")
const RoomClientCls = preload("res://net/room_sync_client.gd")
const RoomLobbyCls = preload("res://ui/room_lobby_overlay.gd")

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
	print("Towering Kaiju Community Raid & Event Test Suite")
	print("=================================================================")

	_test_four_city_kaiju_glbs_weakpoints_and_zero_primitives()
	_test_weakpoint_shatter_coop_chain_stagger_shockwave_and_victory()
	_test_community_event_three_phase_lifecycle_and_sky_restore()
	_test_network_synced_kaiju_flow_and_p2_6_auth_rejection()
	_test_design_system_v2_hud_non_overlap_and_allies_badge()

	# Clear static PackedScene cache cleanly and verify ZERO orphan node leaks!
	CoopBossCls.clear_asset_caches()
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(orphans == 0, "ZERO orphan node leaks at suite exit (got %d)" % orphans)

	var elapsed_ms: float = float(Time.get_ticks_usec() - t0_us) / 1000.0
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _total, elapsed_ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures, 0 orphan leaks)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for fl in _failures:
			print("  - ", fl)
		quit(1)


# -----------------------------------------------------------------------------
# Helpers: Zero Raw Primitive Mesh Audit & Synchronous Cleanup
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


static func _audit_meshes_recursive(node: Node) -> Dictionary:
	var total: int = 0
	var raw_prims: int = 0
	var array_meshes: int = 0
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				total += 1
				if _is_raw_primitive_mesh(mi.mesh):
					raw_prims += 1
				elif mi.mesh is ArrayMesh:
					array_meshes += 1
		for child in cur.get_children():
			stack.append(child)
	return {"total": total, "raw_primitives": raw_prims, "array_meshes": array_meshes}


func _free_node_sync(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	node.free()


# -----------------------------------------------------------------------------
# 1. All 4 Towering 12-13 m Sculpted Kaiju GLB Bosses + Weakpoint Meshes + Zero Primitives
# -----------------------------------------------------------------------------

func _test_four_city_kaiju_glbs_weakpoints_and_zero_primitives() -> void:
	print("\n[1/5] Verifying 4-City 12-13 m Sculpted Kaiju GLBs, Animations, Weakpoints & Zero Primitives...")

	var boss := CoopBossCls.new()
	boss.name = "TestKaijuCities"
	root.add_child(boss)

	var cases: Array[Dictionary] = [
		{
			"city": "nyc_manhattan_lower",
			"name": "BOILER-HYDRANT LEVIATHAN",
			"species": "boss_nyc_boiler_hydrant",
			"mat": "metal_alloy",
			"pos": Vector3(0.0, 0.0, 8.0),
			"wp1": "steam_valve",
			"wp2": "boiler_core",
			"mesh1": "Weakpoint_1_SteamValve",
			"mesh2": "Weakpoint_2_BoilerCore",
		},
		{
			"city": "tokyo_shibuya",
			"name": "JIHANKI-REX",
			"species": "boss_tokyo_jihanki_rex",
			"mat": "metal_alloy",
			"pos": Vector3(0.0, 0.0, 6.0),
			"wp1": "drink_bay",
			"wp2": "coin_core",
			"mesh1": "Weakpoint_1_DrinkBay",
			"mesh2": "Weakpoint_2_CoinCore",
		},
		{
			"city": "london_soho",
			"name": "CHRONO-BOX SOVEREIGN",
			"species": "boss_london_chrono_box",
			"mat": "metal_alloy",
			"pos": Vector3(0.0, 0.0, 4.0),
			"wp1": "opal_crown",
			"wp2": "clock_core",
			"mesh1": "Weakpoint_1_OpalCrown",
			"mesh2": "Weakpoint_2_ClockCore",
		},
		{
			"city": "seoul_hongdae",
			"name": "AMPSTACK-KAIJU",
			"species": "boss_seoul_ampstack_kaiju",
			"mat": "metal_alloy",
			"pos": Vector3(0.0, 0.0, 6.0),
			"wp1": "subwoofer",
			"wp2": "cassette_core",
			"mesh1": "Weakpoint_1_Subwoofer",
			"mesh2": "Weakpoint_2_CassetteCore",
		},
	]

	var required_anims := PackedStringArray([
		"Idle_Loom",
		"Telegraph_Slam",
		"Shockwave_Roar",
		"Stagger_Reeling",
		"Weakpoint_Break",
	])

	for c in cases:
		var cid: String = String(c["city"])
		var snap: Dictionary = boss.spawn_boss_for_city(cid, false)
		_assert(boss.is_boss_active(), "%s: Kaiju boss active after spawn" % cid)
		_assert(String(snap.get("display_name", "")) == String(c["name"]), "%s: display_name == %s" % [cid, c["name"]])
		_assert(String(snap.get("species_id", "")) == String(c["species"]), "%s: species_id == %s" % [cid, c["species"]])
		_assert(String(snap.get("material_family", "")) == String(c["mat"]), "%s: material_family == %s" % [cid, c["mat"]])
		_assert(boss.get_boss_world_position().is_equal_approx(c["pos"] as Vector3), "%s: world position matches plaza" % cid)
		_assert(int(snap.get("hp", 0)) == 1200 and int(snap.get("max_hp", 0)) == 1200, "%s: solo max_hp == 1200" % cid)
		_assert(int(snap.get("poise", 0)) == 400 and int(snap.get("max_poise", 0)) == 400, "%s: poise == 400" % cid)
		_assert(int(snap.get("reward_xp", 0)) == 150, "%s: reward_xp == 150" % cid)

		var rig := boss.get_boss_rig()
		_assert(rig != null, "%s: 12-13 m Kaiju GLB instantiated cleanly" % cid)
		if rig != null:
			_assert(rig.scale.is_equal_approx(Vector3.ONE), "%s: native 1.0x Kaiju scale (Vector3.ONE)" % cid)
			var measured_h: float = boss.get_boss_height_m()
			print("  - %s (%s): measured height = %.2f m, scale = %s" % [c["name"], cid, measured_h, rig.scale])
			_assert(measured_h >= 11.0 and measured_h <= 14.5, "%s: measured Kaiju height >= 11.0 m (got %.2f m)" % [cid, measured_h])

			var avail_anims: PackedStringArray = boss.get_available_animations()
			for anim_name in required_anims:
				_assert(avail_anims.has(anim_name), "%s: GLB AnimationPlayer contains '%s'" % [cid, anim_name])
			_assert(boss.get_current_animation() == "Idle_Loom", "%s: starts in Idle_Loom animation" % cid)

		# Verify both named emissive Weakpoints are bound to real GLB MeshInstance3D nodes
		var wps: Array[Dictionary] = boss.get_weakpoints()
		_assert(wps.size() == 2, "%s: exposes exactly 2 destructible weakpoints" % cid)
		if wps.size() == 2:
			_assert(String(wps[0]["id"]) == String(c["wp1"]) and String(wps[0]["mesh_name"]) == String(c["mesh1"]), "%s: weakpoint 1 matches %s / %s" % [cid, c["wp1"], c["mesh1"]])
			_assert(String(wps[1]["id"]) == String(c["wp2"]) and String(wps[1]["mesh_name"]) == String(c["mesh2"]), "%s: weakpoint 2 matches %s / %s" % [cid, c["wp2"], c["mesh2"]])
			_assert(bool(wps[0]["mesh_found"]) and bool(wps[1]["mesh_found"]), "%s: both weakpoint MeshInstance3D nodes located inside GLB" % cid)
			_assert(int(wps[0]["max_hp"]) == 420 and int(wps[1]["max_hp"]) == 420, "%s: both weakpoints initialize at 420 HP" % cid)
			_assert((wps[0]["world_pos"] as Vector3).y > 4.0 and (wps[1]["world_pos"] as Vector3).y > 4.0, "%s: weakpoint world_pos elevated at Kaiju scale" % cid)

		# Verify Contact Shadow Disc & Elevated Resonance Halo & ZERO Raw Primitives across ENTIRE controller!
		var shadow_mi := boss.find_child("KaijuContactShadowDisc", true, false) as MeshInstance3D
		var halo_root := boss.find_child("ResonanceHaloRoot", true, false) as Node3D
		_assert(shadow_mi != null and shadow_mi.visible and shadow_mi.mesh is ArrayMesh, "%s: grounded ArrayMesh Contact Shadow Disc present" % cid)
		_assert(halo_root != null and halo_root.position.y >= 12.5, "%s: Resonance Halo crowns Kaiju at y >= 12.5 m (got %.2f)" % [cid, halo_root.position.y if halo_root != null else 0.0])

		var full_audit := _audit_meshes_recursive(boss)
		_assert(int(full_audit["raw_primitives"]) == 0, "%s: ZERO raw Godot primitives across entire CoopBossController subtree" % cid)
		_assert(int(full_audit["array_meshes"]) >= 8, "%s: sculpted Kaiju GLB + ArrayMesh shadow/halo/telegraph/reticle present (got %d)" % [cid, full_audit["array_meshes"]])

	boss.despawn_boss()
	_assert(not boss.is_boss_active(), "despawn_boss sets active=false cleanly")
	_assert(boss.get_boss_rig() == null, "despawn_boss frees Kaiju rig cleanly")
	_free_node_sync(boss)


# -----------------------------------------------------------------------------
# 2. Weakpoint Shatter, Co-Op Chain (+25%), Stagger (2x), 9.5 m Shockwave & Victory
# -----------------------------------------------------------------------------

func _test_weakpoint_shatter_coop_chain_stagger_shockwave_and_victory() -> void:
	print("\n[2/5] Testing Weakpoint Targeting & Shatter, Co-Op Chain (+25%), 2x Stagger, Shockwave & Victory...")

	var boss := CoopBossCls.new()
	boss.name = "TestKaijuCombat"
	root.add_child(boss)

	var telegraph_count := [0]
	var telegraph_radius := [0.0]
	var shockwave_count := [0]
	var stagger_count := [0]
	var wp_broken_events: Array[Dictionary] = []
	var victory_summaries: Array[Dictionary] = []
	var photo_requests := [0]

	boss.boss_telegraph_started.connect(func(_o: Vector3, r: float, _w: float, _ch: String):
		telegraph_count[0] += 1
		telegraph_radius[0] = r
	)
	boss.boss_shockwave_executed.connect(func(_o: Vector3, _r: float, _d: float, _p: float, _ch: String): shockwave_count[0] += 1)
	boss.boss_staggered.connect(func(_st: Dictionary): stagger_count[0] += 1)
	boss.boss_weakpoint_broken.connect(func(wp: Dictionary, _st: Dictionary): wp_broken_events.append(wp))
	boss.boss_defeated.connect(func(sum: Dictionary): victory_summaries.append(sum))
	boss.raid_group_photo_requested.connect(func(): photo_requests[0] += 1)

	boss.spawn_boss_for_city("nyc_manhattan_lower", false)
	_assert(boss.get_active_weakpoint_id() == "steam_valve", "Auto-targets 1st intact weakpoint ('steam_valve')")
	_assert(boss.select_weakpoint("boiler_core"), "select_weakpoint('boiler_core') succeeds")
	_assert(boss.get_active_weakpoint_id() == "boiler_core", "Active weakpoint switched to 'boiler_core'")
	_assert(boss.cycle_weakpoint() == "steam_valve", "cycle_weakpoint() rotates back to 'steam_valve'")

	# Step 3.5 s Shockwave Slam cycle deterministically: 2.15 s idle -> 1.10 s telegraph -> 0.25 s execute
	var saw_telegraph := false
	var saw_perfect_dodge := false
	var saw_telegraph_anim := false
	var saw_roar_anim := false
	for _step in range(42):
		boss.step_combat(0.1)
		if boss.is_telegraphing_attack():
			saw_telegraph = true
			if boss.get_current_animation() == "Telegraph_Slam":
				saw_telegraph_anim = true
		if boss.is_in_perfect_dodge_window():
			saw_perfect_dodge = true
		if boss.get_current_animation() == "Shockwave_Roar":
			saw_roar_anim = true
	_assert(saw_telegraph and telegraph_count[0] >= 1, "3.5 s shockwave cycle entered telegraph state")
	_assert(is_equal_approx(telegraph_radius[0], 9.5), "Kaiju shockwave telegraph radius == 9.5 m")
	_assert(saw_telegraph_anim and saw_roar_anim, "Shockwave cycle drives Telegraph_Slam -> Shockwave_Roar GLB anims")
	_assert(saw_perfect_dodge, "Shockwave telegraph exposes Perfect Dodge Witch-Time window")
	_assert(shockwave_count[0] >= 1, "3.5 s shockwave cycle executed shockwave slam")

	# Hit 1 (ALEX) on 'steam_valve': 100 dmg, 60 poise -> NO Co-Op Chain bonus
	var r1: Dictionary = boss.apply_local_hit(100, 60, "Electric", "ALEX", "steam_valve")
	_assert(bool(r1["applied"]) and bool(r1["accepted"]), "Hit 1 applied & accepted")
	_assert(int(r1["effective_damage"]) == 100, "Solo hit deals exact base damage (100)")
	_assert(not bool(r1["coop_chain_triggered"]), "Solo hit does not trigger Co-Op Chain")
	_assert(int(r1["hp"]) == 1100 and int(r1["weakpoint_hp"]) == 320, "Boss HP 1100, steam_valve HP 320 after Hit 1")

	# Hit 2 (MAYA within 3.0 s) on 'steam_valve': 100 * 1.25 = 125 dmg! Co-Op Chain x1!
	boss.step_combat(0.4)
	var r2: Dictionary = boss.apply_local_hit(100, 60, "Optical", "MAYA", "steam_valve")
	_assert(bool(r2["coop_chain_triggered"]), "Different attacker within 3.0 s triggers Co-Op Chain")
	_assert(int(r2["effective_damage"]) == 125, "Co-Op Chain applies +25% bonus (100 -> 125)")
	_assert(int(r2["coop_chain_count"]) == 1, "Co-Op Chain count == 1")
	_assert(int(r2["hp"]) == 975 and int(r2["weakpoint_hp"]) == 195, "Boss HP 975, steam_valve HP 195 after Hit 2")

	# Hit 3 (MAYA again): same attacker -> NO +25% bonus (80 dmg -> steam_valve HP 115)
	boss.step_combat(0.2)
	var r3: Dictionary = boss.apply_local_hit(80, 40, "Kinetic", "MAYA", "steam_valve")
	_assert(not bool(r3["coop_chain_triggered"]) and int(r3["effective_damage"]) == 80, "Same attacker deals base 80 damage")
	_assert(int(r3["weakpoint_hp"]) == 115, "steam_valve HP 115 after Hit 3")

	# Hit 4 (ALEX): 100 * 1.25 = 125 dmg >= 115 -> SHATTERS 'steam_valve' -> IMMEDIATE 2x Break Stagger + Weakpoint_Break anim!
	var r4: Dictionary = boss.apply_local_hit(100, 20, "Thermal", "ALEX", "steam_valve")
	_assert(bool(r4["weakpoint_broken"]), "Hit 4 shatters 'steam_valve' weakpoint cleanly")
	_assert(bool(r4["stagger_triggered"]), "Weakpoint shatter immediately triggers 2x Break Stagger")
	_assert(wp_broken_events.size() == 1 and String(wp_broken_events[0]["weakpoint_id"]) == "steam_valve", "boss_weakpoint_broken emitted for 'steam_valve'")
	_assert(boss.get_current_animation() == "Weakpoint_Break", "Weakpoint shatter triggers 'Weakpoint_Break' GLB animation")
	_assert(boss.get_active_weakpoint_id() == "boiler_core", "Active target auto-advances to remaining intact 'boiler_core'")
	var ms1: Dictionary = boss.get_community_milestone()
	_assert(int(ms1.get("weakpoints_broken", 0)) == 1, "Community milestone weakpoints_broken incremented to 1")
	_assert(int(ms1.get("total_damage", 0)) >= 430 + 250, "Community milestone includes shatter bonus credit (+250)")

	# Hit 5 (MAYA while staggered + Co-Op Chain): 100 * 1.25 * 2 = 250 damage!!
	var hp_pre := int(boss.get_boss_hud_state()["hp"])
	var r5: Dictionary = boss.apply_local_hit(100, 40, "Electric", "MAYA")
	_assert(bool(r5["was_staggered"]) and bool(r5["coop_chain_triggered"]), "Hit 5 stacks 2x Break Stagger + Co-Op Chain")
	_assert(int(r5["effective_damage"]) == 250, "Stacked Stagger 2x + Co-Op Chain +25% deals exact 250 damage")
	_assert(int(r5["hp"]) == hp_pre - 250, "Boss HP reduced by exact 250")
	_assert(String(r5["weakpoint_id"]) == "boiler_core" and int(r5["weakpoint_hp"]) == 170, "Auto-targeted boiler_core took 250 damage (420 -> 170)")

	# Step past Weakpoint_Break hold (~0.9 s) -> blends cleanly into Stagger_Reeling while staggered!
	for _s in range(6):
		boss.step_combat(0.2)
	_assert(boss.get_current_animation() == "Stagger_Reeling", "Blends cleanly from Weakpoint_Break into Stagger_Reeling")

	# Advance past remaining 4.5 s stagger window -> recovers cleanly to 400 poise and chain expires
	for _s in range(22):
		boss.step_combat(0.2)
	var st_rec := boss.get_boss_hud_state()
	_assert(not bool(st_rec["staggered"]), "Boss exits stagger cleanly after 4.5 s")
	_assert(int(st_rec["poise"]) == 400, "Boss poise restores cleanly to 400 after stagger")
	_assert(int(st_rec["coop_chain_count"]) == 0, "Co-Op Chain expires cleanly after >3.0 s idle")

	# Finish boss off -> shatters 2nd weakpoint & triggers Victory Overlay (+150 XP + Group Photo CTA!)
	var guard: int = 0
	while boss.is_boss_active() and guard < 20:
		boss.apply_local_hit(140, 20, "Electric", "ALEX" if guard % 2 == 0 else "MAYA")
		guard += 1

	_assert(not boss.is_boss_active(), "Boss deactivated cleanly on HP == 0")
	_assert(wp_broken_events.size() == 2, "Both weakpoints shattered before/on boss defeat")
	_assert(victory_summaries.size() == 1, "boss_defeated emitted exactly once")
	if not victory_summaries.is_empty():
		var vs: Dictionary = victory_summaries[0]
		_assert(int(vs.get("reward_xp", 0)) == 150, "Victory summary grants exact +150 XP")
		_assert(String(vs.get("display_name", "")) == "BOILER-HYDRANT LEVIATHAN", "Victory summary names BOILER-HYDRANT LEVIATHAN")
		var top: Array = vs.get("top_contributors", [])
		_assert(top.size() == 2, "Top contributors leaderboard lists both raiders")

	var vic_panel: Control = boss.get_victory_panel()
	var photo_btn: Button = boss.get_group_photo_button()
	_assert(vic_panel != null and vic_panel.visible, "Post-Raid Victory Overlay becomes visible on defeat")
	_assert(photo_btn != null and photo_btn.text == "SNAP RAID GROUP PHOTO", "SNAP RAID GROUP PHOTO button present on Victory Overlay")
	if photo_btn != null:
		photo_btn.pressed.emit()
	_assert(photo_requests[0] == 1, "Clicking SNAP RAID GROUP PHOTO emits raid_group_photo_requested")

	_free_node_sync(boss)


# -----------------------------------------------------------------------------
# 3. Full 3-Phase CommunityEventController Lifecycle + Bit-Exact WorldEnvironment Restore
# -----------------------------------------------------------------------------

func _test_community_event_three_phase_lifecycle_and_sky_restore() -> void:
	print("\n[3/5] Testing 3-Phase CommunityEventController (Rally Pillar -> Raid -> Celebration -> Sky Restore)...")

	# Build a canonical sunlit WorldEnvironment matching MainController
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#4B86C9")
	sky_mat.sky_horizon_color = Color("#C4DAEC")
	sky_mat.sky_curve = 0.20
	sky_mat.ground_bottom_color = Color("#88827A")
	sky_mat.ground_horizon_color = Color("#B5C4D0")
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.background_color = Color("#4B86C9")
	env.sky = sky
	env.ambient_light_color = Color("#7690AE")
	env.ambient_light_energy = 0.46
	env.tonemap_exposure = 0.96
	env.fog_enabled = true
	env.fog_light_color = Color("#C4DAEC")
	env.fog_density = 0.00105
	env.glow_enabled = false
	env.glow_intensity = 0.0
	env.glow_bloom = 0.0

	var world_env := WorldEnvironment.new()
	world_env.name = "TestCommunityWorldEnv"
	world_env.environment = env
	root.add_child(world_env)

	# Record exact baseline values for bit-exact restoration check!
	var orig_bg := env.background_color
	var orig_amb_col := env.ambient_light_color
	var orig_amb_e := env.ambient_light_energy
	var orig_fog_on := env.fog_enabled
	var orig_fog_col := env.fog_light_color
	var orig_fog_den := env.fog_density
	var orig_exp := env.tonemap_exposure
	var orig_glow_on := env.glow_enabled
	var orig_glow_int := env.glow_intensity
	var orig_glow_blm := env.glow_bloom
	var orig_sky_top := sky_mat.sky_top_color
	var orig_sky_hor := sky_mat.sky_horizon_color
	var orig_gnd_bot := sky_mat.ground_bottom_color
	var orig_gnd_hor := sky_mat.ground_horizon_color
	var orig_sky_crv := sky_mat.sky_curve

	var boss := CoopBossCls.new()
	boss.name = "TestEventBoss"
	root.add_child(boss)

	var audio := AudioEngineCls.new()
	audio.name = "TestCommunityAudio"
	root.add_child(audio)

	var ev_ctrl := CommunityEventCls.new()
	ev_ctrl.name = "TestCommunityEvent"
	root.add_child(ev_ctrl)
	ev_ctrl.bind_controllers(boss, world_env, audio)

	var phases_seen: Array[String] = []
	var rally_events: Array[Dictionary] = []
	var audio_phases: Array[int] = []
	var alarm_horns := [0]
	var group_photo_centers: Array[Vector3] = []
	var completed_events := [0]

	ev_ctrl.event_phase_changed.connect(func(pname: String, _cid: String, _bname: String): phases_seen.append(pname))
	ev_ctrl.rally_allies_requested.connect(func(bpos: Vector3, cid: String): rally_events.append({"pos": bpos, "city": cid}))
	ev_ctrl.raid_audio_phase_requested.connect(func(ph: int): audio_phases.append(ph))
	ev_ctrl.raid_alarm_horn_requested.connect(func(): alarm_horns[0] += 1)
	ev_ctrl.group_photo_mode_requested.connect(func(cpos: Vector3): group_photo_centers.append(cpos))
	ev_ctrl.event_completed.connect(func(_sum: Dictionary): completed_events[0] += 1)

	# --- Phase 1: City-Wide Anomaly Alert & 20 s Rally ---
	ev_ctrl.start_community_event("tokyo_shibuya", false, false)
	_assert(ev_ctrl.get_phase() == CommunityEventCls.EventPhase.RALLY, "Phase 1 enters RALLY cleanly")
	_assert(ev_ctrl.get_phase_name() == "RALLY" and ev_ctrl.is_event_active(), "get_phase_name() == 'RALLY' and active")
	_assert(ev_ctrl.has_sky_pillar(), "Phase 1 spawns Colossal Vertical Resonance Light Pillar")
	_assert(ev_ctrl.get_sky_pillar_height_m() >= 139.0, "Sky Light Pillar reaches 140 m (got %.1f m)" % ev_ctrl.get_sky_pillar_height_m())
	_assert(ev_ctrl.get_rally_remaining_s() >= 19.9, "Rally timer initializes at 20.0 s")
	_assert(rally_events.size() == 1 and String(rally_events[0]["city"]) == "tokyo_shibuya", "rally_allies_requested emitted for Tokyo")
	_assert(alarm_horns[0] == 1 and audio_phases.has(1), "Phase 1 requests raid alarm horn + raid music phase 1")
	_assert(audio.get_raid_music_phase() == 1, "AudioEngine raid music phase == 1 during Rally")
	_assert(sky_mat.sky_top_color != orig_sky_top and env.fog_density != orig_fog_den, "Phase 1 shifts WorldEnvironment sky & fog into storm anomaly")

	# Audit ZERO raw primitives across entire CommunityEventController subtree (pillar + rings + shatter + 48 confetti!)
	var ev_audit := _audit_meshes_recursive(ev_ctrl)
	_assert(int(ev_audit["raw_primitives"]) == 0, "ZERO raw Godot primitives in CommunityEventController VFX tree")
	_assert(int(ev_audit["array_meshes"]) >= 70, "Pillar + beacon rings + shatter pool + 48 confetti ArrayMeshes built (got %d)" % ev_audit["array_meshes"])

	# Step rally 2.0 s and confirm countdown advances cleanly
	for _i in range(10):
		ev_ctrl.step_event(0.2)
	_assert(ev_ctrl.get_rally_remaining_s() <= 18.1 and ev_ctrl.get_rally_remaining_s() >= 17.8, "Rally countdown ticks deterministically (got %.2f s)" % ev_ctrl.get_rally_remaining_s())

	# --- Phase 2: Towering Kaiju Emergence & Weakpoint Raid ---
	ev_ctrl.trigger_raid_now(false)
	_assert(ev_ctrl.get_phase() == CommunityEventCls.EventPhase.ACTIVE_RAID, "Phase 2 enters ACTIVE_RAID cleanly")
	_assert(boss.is_boss_active() and String(boss.get_boss_hud_state()["display_name"]) == "JIHANKI-REX", "Phase 2 spawns towering JIHANKI-REX")
	_assert(audio_phases.has(2), "Phase 2 escalates raid music to phase 2")
	_assert(audio.get_raid_music_phase() == 2, "AudioEngine raid music phase == 2 during Active Raid")

	# Step past pillar collapse (0.55 s) -> pillar collapses & hides cleanly
	for _i in range(5):
		ev_ctrl.step_event(0.2)
	_assert(not ev_ctrl.has_sky_pillar(), "Sky pillar collapses & hides cleanly once Kaiju emerges")

	# Shatter a weakpoint -> bursts shatter shards AND escalates audio to phase 3 (Overdrive!)
	boss.apply_local_hit(140, 20, "Optical", "ALEX", "drink_bay")
	boss.apply_local_hit(140, 20, "Electric", "MAYA", "drink_bay")
	boss.apply_local_hit(140, 20, "Thermal", "ALEX", "drink_bay")
	_assert(audio_phases.has(3), "Weakpoint shatter escalates raid music to phase 3 (Overdrive!)")
	_assert(audio.get_raid_music_phase() == 3, "AudioEngine raid music phase == 3 (Overdrive) on weakpoint shatter")
	var vfx_mid := ev_ctrl.get_active_vfx_counts()
	_assert(int(vfx_mid["shatter_shards_active"]) > 0, "Weakpoint shatter bursts pooled ArrayMesh energy shards")

	# --- Phase 3: Defeat -> Celebration + Golden Confetti + Bit-Exact WorldEnvironment Restore ---
	var guard: int = 0
	while boss.is_boss_active() and guard < 20:
		boss.apply_local_hit(140, 20, "Optical", "ALEX" if guard % 2 == 0 else "MAYA")
		guard += 1

	_assert(ev_ctrl.get_phase() == CommunityEventCls.EventPhase.CELEBRATION, "Boss defeat transitions CommunityEventController to CELEBRATION")
	var vfx_cel := ev_ctrl.get_active_vfx_counts()
	_assert(int(vfx_cel["confetti_active"]) == 48, "Phase 3 activates all 48 pooled golden ArrayMesh confetti shards")

	# Bit-exact WorldEnvironment restoration verification!
	_assert(env.background_color == orig_bg, "WorldEnvironment background_color restored bit-exactly")
	_assert(env.ambient_light_color == orig_amb_col, "WorldEnvironment ambient_light_color restored bit-exactly")
	_assert(env.ambient_light_energy == orig_amb_e, "WorldEnvironment ambient_light_energy restored bit-exactly")
	_assert(env.fog_enabled == orig_fog_on, "WorldEnvironment fog_enabled restored bit-exactly")
	_assert(env.fog_light_color == orig_fog_col, "WorldEnvironment fog_light_color restored bit-exactly")
	_assert(env.fog_density == orig_fog_den, "WorldEnvironment fog_density restored bit-exactly")
	_assert(env.tonemap_exposure == orig_exp, "WorldEnvironment tonemap_exposure restored bit-exactly")
	_assert(env.glow_enabled == orig_glow_on, "WorldEnvironment glow_enabled restored bit-exactly")
	_assert(env.glow_intensity == orig_glow_int, "WorldEnvironment glow_intensity restored bit-exactly")
	_assert(env.glow_bloom == orig_glow_blm, "WorldEnvironment glow_bloom restored bit-exactly")
	_assert(sky_mat.sky_top_color == orig_sky_top, "ProceduralSkyMaterial sky_top_color restored bit-exactly")
	_assert(sky_mat.sky_horizon_color == orig_sky_hor, "ProceduralSkyMaterial sky_horizon_color restored bit-exactly")
	_assert(sky_mat.ground_bottom_color == orig_gnd_bot, "ProceduralSkyMaterial ground_bottom_color restored bit-exactly")
	_assert(sky_mat.ground_horizon_color == orig_gnd_hor, "ProceduralSkyMaterial ground_horizon_color restored bit-exactly")
	_assert(sky_mat.sky_curve == orig_sky_crv, "ProceduralSkyMaterial sky_curve restored bit-exactly")

	# Clicking SNAP RAID GROUP PHOTO routes cleanly through CommunityEventController.group_photo_mode_requested(center_pos)
	boss.request_raid_group_photo()
	_assert(group_photo_centers.size() == 1 and group_photo_centers[0].is_equal_approx(Vector3(0.0, 0.0, 6.0)), "SNAP RAID GROUP PHOTO emits group_photo_mode_requested(Tokyo plaza center)")

	# Step celebration to completion -> IDLE + event_completed emitted
	for _i in range(65):
		ev_ctrl.step_event(0.2)
	_assert(ev_ctrl.get_phase() == CommunityEventCls.EventPhase.IDLE and not ev_ctrl.is_event_active(), "Celebration finishes cleanly back to IDLE")
	_assert(completed_events[0] == 1, "event_completed emitted once after celebration")

	# Also verify instant_skip_rally = true AND mid-event cancel_event() restoring WorldEnvironment bit-exactly!
	ev_ctrl.start_community_event("london_soho", true, false)
	_assert(ev_ctrl.get_phase() == CommunityEventCls.EventPhase.ACTIVE_RAID, "instant_skip_rally=true jumps directly into ACTIVE_RAID")
	_assert(boss.is_boss_active() and String(boss.get_boss_hud_state()["display_name"]) == "CHRONO-BOX SOVEREIGN", "instant_skip_rally spawns CHRONO-BOX SOVEREIGN")
	ev_ctrl.cancel_event()
	_assert(ev_ctrl.get_phase() == CommunityEventCls.EventPhase.IDLE and not boss.is_boss_active(), "cancel_event during raid cleans up boss and resets to IDLE")
	_assert(audio.get_raid_music_phase() == 0, "cancel_event resets AudioEngine raid music phase to 0")
	_assert(sky_mat.sky_top_color == orig_sky_top and env.ambient_light_energy == orig_amb_e, "cancel_event after instant raid restores WorldEnvironment bit-exactly")

	ev_ctrl.start_community_event("seoul_hongdae", false, false)
	_assert(sky_mat.sky_top_color != orig_sky_top, "Rally event shifts sky into storm anomaly")
	ev_ctrl.cancel_event()
	_assert(ev_ctrl.get_phase() == CommunityEventCls.EventPhase.IDLE and not ev_ctrl.has_sky_pillar(), "cancel_event during rally resets to IDLE & hides pillar")
	_assert(sky_mat.sky_top_color == orig_sky_top and env.ambient_light_energy == orig_amb_e, "cancel_event during rally restores WorldEnvironment bit-exactly")

	_free_node_sync(ev_ctrl)
	_free_node_sync(audio)
	_free_node_sync(boss)
	_free_node_sync(world_env)


# -----------------------------------------------------------------------------
# 4. Network-Synced RoomSyncClient -> CoopBossController + Weakpoint Events + P2-6 Auth
# -----------------------------------------------------------------------------

func _test_network_synced_kaiju_flow_and_p2_6_auth_rejection() -> void:
	print("\n[4/5] Testing Network Sync (room_snapshot, boss_state, weakpoint_broken, boss_defeated) & P2-6 Auth...")

	var sync_client := RoomClientCls.new()
	sync_client.name = "TestRoomSyncClient"
	root.add_child(sync_client)

	var boss := CoopBossCls.new()
	boss.name = "TestCoopBossNetwork"
	root.add_child(boss)
	boss.bind_room_sync_client(sync_client)

	var net_wp_broken: Array[Dictionary] = []
	var net_defeated: Array[Dictionary] = []
	boss.boss_weakpoint_broken.connect(func(wp: Dictionary, _st: Dictionary): net_wp_broken.append(wp))
	boss.boss_defeated.connect(func(sum: Dictionary): net_defeated.append(sum))

	# Simulate room_snapshot with an active London Soho CHRONO-BOX SOVEREIGN raid underway!
	var snap_json := JSON.stringify({
		"type": "room_snapshot",
		"room_code": "NYC1",
		"district": "london_soho",
		"self_player_id": "mac_host",
		"player_count": 2,
		"peers": [],
		"world_prop_overrides": {},
		"boss": {
			"active": true,
			"boss_id": "boss_london_soho_live1",
			"city_id": "london_soho",
			"species_id": "boss_london_chrono_box",
			"display_name": "CHRONO-BOX SOVEREIGN",
			"material_family": "metal_alloy",
			"height_m": 12.2,
			"position": [0.0, 0.0, 4.0],
			"hp": 1400,
			"max_hp": 1650,
			"poise": 300,
			"max_poise": 400,
			"staggered": false,
			"stagger_remaining_s": 0.0,
			"weakpoints": [
				{"id": "opal_crown", "label": "Illuminated Opal Crown", "hp": 350, "max_hp": 495, "broken": false},
				{"id": "clock_core", "label": "Westminster Gear Core", "hp": 578, "max_hp": 578, "broken": false},
			],
			"community_milestone": {"total_damage": 250, "weakpoints_broken": 0, "raids_cleared": 0, "allies_count": 4},
			"contributors": {"PHONE_MAYA": 250},
			"coop_chain_count": 2,
			"defeated_count": 0,
			"reward_xp": 150,
		},
	})
	sync_client._handle_inbound_text(snap_json)

	_assert(boss.is_boss_active(), "Network room_snapshot auto-spawns active Kaiju boss")
	var st1 := boss.get_boss_hud_state()
	_assert(String(st1["display_name"]) == "CHRONO-BOX SOVEREIGN", "Network boss name synced == CHRONO-BOX SOVEREIGN")
	_assert(int(st1["hp"]) == 1400 and int(st1["max_hp"]) == 1650, "Network boss HP synced (1400/1650)")
	_assert(int(st1["coop_chain_count"]) == 2, "Network Co-Op Chain synced == 2")
	_assert(boss.get_boss_rig() != null and boss.get_boss_height_m() >= 11.0, "Network boss mounted 12.2 m sculpted Kaiju GLB")

	# Simulate boss_weakpoint_broken_event (send twice to confirm clean deduplication!)
	var wp_ev := {
		"type": "boss_weakpoint_broken_event",
		"room_code": "NYC1",
		"boss_id": "boss_london_soho_live1",
		"city_id": "london_soho",
		"species_id": "boss_london_chrono_box",
		"display_name": "CHRONO-BOX SOVEREIGN",
		"weakpoint_id": "opal_crown",
		"weakpoint_label": "Illuminated Opal Crown",
		"broken_by_name": "PHONE_MAYA",
		"stagger_triggered": true,
		"stagger_duration_s": 4.5,
		"bonus_milestone_credit": 250,
		"weakpoints": [
			{"id": "opal_crown", "label": "Illuminated Opal Crown", "hp": 0, "max_hp": 495, "broken": true},
			{"id": "clock_core", "label": "Westminster Gear Core", "hp": 578, "max_hp": 578, "broken": false},
		],
		"community_milestone": {"total_damage": 850, "weakpoints_broken": 1, "raids_cleared": 0, "allies_count": 4},
	}
	boss.apply_network_weakpoint_broken(wp_ev)
	boss.apply_network_weakpoint_broken(wp_ev)
	_assert(net_wp_broken.size() == 1, "Network boss_weakpoint_broken_event deduplicated to single emission")
	_assert(bool(boss.get_boss_hud_state()["staggered"]), "Network weakpoint break activates 2x Break Stagger")
	_assert(boss.get_active_weakpoint_id() == "clock_core", "Active weakpoint shifts to intact 'clock_core'")

	# Simulate remote peer hit via boss_state_event
	var hit_json := JSON.stringify({
		"type": "boss_state_event",
		"room_code": "NYC1",
		"boss": {
			"active": true,
			"boss_id": "boss_london_soho_live1",
			"city_id": "london_soho",
			"species_id": "boss_london_chrono_box",
			"display_name": "CHRONO-BOX SOVEREIGN",
			"material_family": "metal_alloy",
			"height_m": 12.2,
			"position": [0.0, 0.0, 4.0],
			"hp": 900,
			"max_hp": 1650,
			"poise": 0,
			"max_poise": 400,
			"staggered": true,
			"stagger_remaining_s": 4.2,
			"weakpoints": [
				{"id": "opal_crown", "label": "Illuminated Opal Crown", "hp": 0, "max_hp": 495, "broken": true},
				{"id": "clock_core", "label": "Westminster Gear Core", "hp": 328, "max_hp": 578, "broken": false},
			],
			"community_milestone": {"total_damage": 1100, "weakpoints_broken": 1, "raids_cleared": 0, "allies_count": 4},
			"contributors": {"PHONE_MAYA": 500, "MAC_HOST": 250},
			"coop_chain_count": 3,
			"defeated_count": 0,
			"reward_xp": 150,
		},
		"last_hit": {"channel": "Kinetic", "coop_chain_triggered": true, "stagger_triggered": false},
	})
	sync_client._handle_inbound_text(hit_json)
	var st2 := boss.get_boss_hud_state()
	_assert(int(st2["hp"]) == 900 and bool(st2["staggered"]), "Network boss_state_event synced HP=900 & stagger")
	_assert(int(st2["coop_chain_count"]) == 3, "Network Co-Op Chain updated to x3")

	# Simulate boss_defeated_event (send twice to verify clean deduplication!)
	var def_json := JSON.stringify({
		"type": "boss_defeated_event",
		"room_code": "NYC1",
		"boss_id": "boss_london_soho_live1",
		"city_id": "london_soho",
		"species_id": "boss_london_chrono_box",
		"display_name": "CHRONO-BOX SOVEREIGN",
		"material_family": "metal_alloy",
		"defeated_by_name": "PHONE_MAYA",
		"defeated_count": 1,
		"reward_xp": 150,
		"coop_chain_count": 4,
		"community_milestone": {"total_damage": 2000, "weakpoints_broken": 2, "raids_cleared": 1, "allies_count": 4},
		"contributors": {"PHONE_MAYA": 1100, "MAC_HOST": 550},
		"top_contributors": [
			{"callsign": "PHONE_MAYA", "damage": 1100},
			{"callsign": "MAC_HOST", "damage": 550},
		],
	})
	sync_client._handle_inbound_text(def_json)
	sync_client._handle_inbound_text(def_json)
	_assert(not boss.is_boss_active(), "Network boss_defeated_event deactivates boss")
	_assert(net_defeated.size() == 1, "Network boss_defeated deduplicated to single Victory emission")
	if not net_defeated.is_empty():
		_assert(int(net_defeated[0].get("reward_xp", 0)) == 150, "Network boss defeat carries +150 XP")

	# Pre-accept WS auth rejection (consecutive fast code 1006 closes with LAN token)
	var auth_reasons: Array[String] = []
	sync_client.auth_rejected.connect(func(r: String): auth_reasons.append(r))

	var lobby := RoomLobbyCls.new()
	lobby.name = "TestRoomLobbyAuth"
	root.add_child(lobby)
	sync_client.auth_rejected.connect(lobby.show_auth_error)

	sync_client.simulate_preaccept_close_for_test(1006, 95, "wrong_lan_token_xyz")
	_assert(auth_reasons.is_empty(), "Single fast close does not falsely trigger auth_rejected")

	sync_client.simulate_preaccept_close_for_test(1006, 110, "wrong_lan_token_xyz")
	_assert(auth_reasons.size() == 1 and auth_reasons[0] == "Auth Failed - Check LAN Token", "Consecutive fast pre-accept closes emit exact Auth Failed message")
	_assert(lobby.get_auth_error_text() == "Auth Failed - Check LAN Token", "RoomLobbyOverlay surfaces Auth Failed banner cleanly")
	lobby.clear_auth_error()
	_assert(lobby.get_auth_error_text().is_empty(), "RoomLobbyOverlay clears auth error cleanly")

	_free_node_sync(lobby)
	_free_node_sync(boss)
	_free_node_sync(sync_client)


# -----------------------------------------------------------------------------
# 5. Design System v2 Raid HUD Non-Overlap Audit (1280x800 & 1206x556)
# -----------------------------------------------------------------------------

func _test_design_system_v2_hud_non_overlap_and_allies_badge() -> void:
	print("\n[5/5] Auditing Design System v2 Kaiju Raid HUD Non-Overlap (1280x800 & 1206x556)...")

	var boss := CoopBossCls.new()
	boss.name = "TestCoopBossHUDv2"
	root.add_child(boss)
	boss.spawn_boss_for_city("seoul_hongdae", false)
	boss.set_allies_on_field_count(10)

	var hud_panel := boss.find_child("CoopBossHUDPanel", true, false) as Control
	_assert(hud_panel != null, "CoopBossHUDPanel exists inside CanvasLayer")
	if hud_panel != null:
		_assert(hud_panel.visible, "CoopBossHUDPanel visible while Kaiju active")
		_assert(is_equal_approx(hud_panel.offset_top, 114.0), "CoopBossHUDPanel offset_top == 114.0")
		_assert(is_equal_approx(hud_panel.offset_bottom, 196.0), "CoopBossHUDPanel offset_bottom == 196.0")
		_assert(is_equal_approx(hud_panel.anchor_left, 0.5) and is_equal_approx(hud_panel.anchor_right, 0.5), "CoopBossHUDPanel horizontally center-anchored")

	var allies_badge := boss.find_child("AlliesOnFieldBadge", true, false) as PanelContainer
	_assert(allies_badge != null and allies_badge.get_child_count() > 0, "AlliesOnFieldBadge exists in Raid HUD")
	if allies_badge != null and allies_badge.get_child_count() > 0:
		var lbl := allies_badge.get_child(0) as Label
		_assert(lbl != null and lbl.text == "10 ALLIES ON FIELD", "AlliesOnFieldBadge reads '10 ALLIES ON FIELD'")

	var wp_chips := boss.get_weakpoint_chip_buttons()
	_assert(wp_chips.size() == 2 and wp_chips[0].visible and wp_chips[1].visible, "Both interactive WeakpointChipButton widgets rendered")
	if wp_chips.size() == 2:
		wp_chips[1].chip_pressed.emit(wp_chips[1].weakpoint_id)
		_assert(boss.get_active_weakpoint_id() == "cassette_core", "Clicking 2nd Weakpoint Chip selects 'cassette_core'")

	# Strict non-overlap audit at Desktop 1280x800 AND iPhone 17 Pro Landscape 1206x556
	for vp in [Vector2(1280.0, 800.0), Vector2(1206.0, 556.0)]:
		var boss_rect: Rect2 = boss.get_hud_panel_rect(vp)
		_assert(
			is_equal_approx(boss_rect.position.y, 114.0) and is_equal_approx(boss_rect.end.y, 196.0),
			"Viewport %s: Raid HUD bounded to y=114..196 (got %.1f..%.1f)" % [vp, boss_rect.position.y, boss_rect.end.y]
		)
		var center_x: float = boss_rect.position.x + boss_rect.size.x * 0.5
		_assert(absf(center_x - vp.x * 0.5) <= 1.0, "Viewport %s: Raid HUD horizontally centered" % [vp])

		# Design System v2 canonical HUD rects:
		# 1. Top-Left Squad Portrait Rail (x: 18..296, y: 14..176)
		var squad_rail_rect := Rect2(Vector2(18.0, 14.0), Vector2(278.0, 162.0))
		# 2. Top-Center Leica Compass & Toast (x: center +/- 200, y: 10..70)
		var compass_toast_rect := Rect2(Vector2(vp.x * 0.5 - 200.0, 10.0), Vector2(400.0, 60.0))
		# 3. Top-Center Mobile City/Event Strip (y: 56..88)
		var mobile_strip_rect := Rect2(Vector2(vp.x * 0.5 - 165.0, 56.0), Vector2(330.0, 32.0))
		# 4. Top-Right Optical Icon Cluster (x: w - 296..w - 16, y: 14..48; Rival card hidden during Raid!)
		var top_right_icons_rect := Rect2(Vector2(vp.x - 296.0, 14.0), Vector2(280.0, 34.0))
		# 5. CombatFeedbackOverlay Headline Popup Band (POPUP_HEADLINE_MIN_Y = 204.0)
		var popup_band_rect := Rect2(Vector2(vp.x * 0.5 - 220.0, 204.0), Vector2(440.0, 48.0))

		_assert(not boss_rect.intersects(squad_rail_rect), "Viewport %s: ZERO overlap with Top-Left Squad Portrait Rail" % [vp])
		_assert(not boss_rect.intersects(compass_toast_rect), "Viewport %s: ZERO overlap with Top-Center Compass & Toast" % [vp])
		_assert(not boss_rect.intersects(mobile_strip_rect), "Viewport %s: ZERO overlap with Top-Center Mobile City/Event Strip" % [vp])
		_assert(not boss_rect.intersects(top_right_icons_rect), "Viewport %s: ZERO overlap with Top-Right Optical Icon Cluster" % [vp])
		_assert(not boss_rect.intersects(popup_band_rect), "Viewport %s: ZERO overlap with CombatFeedbackOverlay Popups (y >= 204)" % [vp])

	boss.despawn_boss()
	_free_node_sync(boss)
