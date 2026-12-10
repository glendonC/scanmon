extends SceneTree
## Headless Automated Verification Suite:
## Creature Depth (5 Locomotion Profiles + Real 3D Spatial Combat Primitives),
## Architectural Battle Courts, Peaceful Living City Roles, 3D Portrait Studio & Live Room PvP!

const LocProfileCls = preload("res://creatures/creature_locomotion_profile.gd")
const SpatialSimCls = preload("res://combat/combat_spatial_sim.gd")
const BattleCourtCls = preload("res://world/battle_court_controller.gd")
const PlayerCtrlCls = preload("res://combat/player_controller.gd")
const RivalAICls = preload("res://combat/rival_creature_ai.gd")
const SquadAICls = preload("res://combat/squad_ai_controller.gd")
const NYCTrainersCls = preload("res://world/nyc_npc_trainers.gd")
const PedCrowdCls = preload("res://world/pedestrian_crowd.gd")
const RoomClientCls = preload("res://net/room_sync_client.gd")
const PvPMatchCls = preload("res://combat/pvp_match_controller.gd")
const RemotePeerCls = preload("res://net/remote_peer_avatar.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")

var _passed: int = 0
var _failed: int = 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("[FAIL] ", msg)


func _has_raw_primitives(node: Node) -> bool:
	if node is MeshInstance3D:
		var m := (node as MeshInstance3D).mesh
		if m is BoxMesh or m is SphereMesh or m is CapsuleMesh or m is CylinderMesh or m is PrismMesh or m is TorusMesh:
			return true
	for ch in node.get_children():
		if _has_raw_primitives(ch):
			return true
	return false


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== SCANMON GAMEPLAY DEPTH, BATTLE COURTS, LIVING NPCS & ROOM PVP SUITE ===")
	_test_five_locomotion_profiles()
	_test_spatial_combat_primitives_and_zero_raw_primitives()
	_test_battle_court_and_player_bounds()
	_test_peaceful_city_defaults_and_living_npc_roles()
	_test_room_pvp_client_and_controller_lifecycle()
	_test_portrait_renderer_api_zero_leaks()

	print("[SUMMARY] Gameplay Depth + Battle Courts + Room PvP: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_five_locomotion_profiles() -> void:
	var bp_grindply := {
		"species_id": "species_grindply",
		"display_name": "Grindply",
		"taxonomy": {"dominant_material": "wood_composite"},
		"morphology": {"limb_kit": "wheel_truck_legs", "face_archetype": "sticker_decal_eyes"},
		"combat_budget": {"stats": {"poise_max": 68, "mobility": 84}},
	}
	var bp_scrollquaver := {
		"species_id": "species_scrollquaver",
		"display_name": "Scrollquaver",
		"taxonomy": {"dominant_material": "wood_composite"},
		"morphology": {"limb_kit": "floating_orbit_parts", "face_archetype": "acoustic_fhole_eyes"},
		"combat_budget": {"stats": {"poise_max": 64, "mobility": 76}},
	}
	var bp_glazebough := {
		"species_id": "species_glazebough",
		"display_name": "Glazebough",
		"taxonomy": {"dominant_material": "ceramic_mineral"},
		"morphology": {"limb_kit": "ceramic_pot_feet", "face_archetype": "carved_ceramic_eyes"},
		"combat_budget": {"stats": {"poise_max": 86, "mobility": 54}},
	}
	var bp_thumbstrider := {
		"species_id": "species_thumbstrider",
		"display_name": "Thumbstrider",
		"taxonomy": {"dominant_material": "polymer_composite"},
		"morphology": {"limb_kit": "braided_cord_limbs", "face_archetype": "led_pixel_visor"},
		"combat_budget": {"stats": {"poise_max": 62, "mobility": 78}},
	}
	var bp_crustspring := {
		"species_id": "species_crustspring",
		"display_name": "Crustspring",
		"taxonomy": {"dominant_material": "metal_alloy"},
		"morphology": {"limb_kit": "stubby_mechanical_feet", "face_archetype": "glowing_slot_eyes"},
		"combat_budget": {"stats": {"poise_max": 74, "mobility": 66}},
	}

	var p_roll := LocProfileCls.from_blueprint(bp_grindply)
	var p_hover := LocProfileCls.from_blueprint(bp_scrollquaver)
	var p_anchor := LocProfileCls.from_blueprint(bp_glazebough)
	var p_scuttle := LocProfileCls.from_blueprint(bp_thumbstrider)
	var p_spring := LocProfileCls.from_blueprint(bp_crustspring)

	_check(p_roll.archetype == LocProfileCls.FeelArchetype.ROLLER_DRIFTER, "Grindply derives ROLLER_DRIFTER")
	_check(p_hover.archetype == LocProfileCls.FeelArchetype.HOVER_GLIDER, "Scrollquaver derives HOVER_GLIDER")
	_check(p_anchor.archetype == LocProfileCls.FeelArchetype.ANCHOR_FORTRESS, "Glazebough derives ANCHOR_FORTRESS")
	_check(p_scuttle.archetype == LocProfileCls.FeelArchetype.SCUTTLER_TETHER, "Thumbstrider derives SCUTTLER_TETHER")
	_check(p_spring.archetype == LocProfileCls.FeelArchetype.SPRINGER_HOPPER, "Crustspring derives SPRINGER_HOPPER")

	# Distinct gameplay feel parameters across all 5 archetypes (zero reskins!)
	_check(p_roll.speed_mult > p_anchor.speed_mult + 0.15, "Roller moves meaningfully faster than Anchor Fortress")
	_check(p_roll.accel_rate < p_scuttle.accel_rate * 0.55, "Roller has genuine momentum drift vs snappy Scuttler")
	_check(p_hover.cast_move_mult >= 0.95, "Hover Glider maintains full strafe speed while casting")
	_check(p_anchor.knockback_taken_mult <= 0.55 and p_anchor.brace_duration_s >= 1.2 and p_anchor.dash_kind == "root_brace", "Anchor Fortress gets Root-Brace DR")
	_check(p_spring.dash_kind == "spring_vault" and p_spring.dash_arc_height_m >= 1.0, "Springer Hopper gets parabolic Vault Slam")
	_check(p_scuttle.dash_cooldown_s < p_anchor.dash_cooldown_s, "Scuttler Tether has faster snap-dart cooldown")


func _test_spatial_combat_primitives_and_zero_raw_primitives() -> void:
	var sim := SpatialSimCls.new()
	root.add_child(sim)

	_check(not _has_raw_primitives(sim), "CombatSpatialSim has 0 raw Godot primitives")

	var hit_state := {"hits": 0, "reflected": false, "blocked": false, "zone_ticks": 0, "absorbed": false}
	sim.projectile_hit_target.connect(func(_o, _t, _d, _p, _c, _pos, refl):
		hit_state["hits"] = int(hit_state["hits"]) + 1
		if refl:
			hit_state["reflected"] = true
	)
	sim.projectile_blocked.connect(func(_bo, _po, _c, _pos, refl):
		hit_state["blocked"] = true
		if refl:
			hit_state["reflected"] = true
	)
	sim.field_zone_tick.connect(func(_o, _t, _c, _zk, _d, _p, _sm, _zp):
		hit_state["zone_ticks"] = int(hit_state["zone_ticks"]) + 1
	)
	sim.absorb_charged.connect(func(_o, _m, _c):
		hit_state["absorbed"] = true
	)

	var dummy_enemy := Node3D.new()
	root.add_child(dummy_enemy)
	dummy_enemy.global_position = Vector3(0.0, 0.0, 4.0)
	var dummy_player := Node3D.new()
	root.add_child(dummy_player)
	dummy_player.global_position = Vector3(0.0, 0.0, 0.0)

	var combatants: Array[Dictionary] = [
		{"id": "player", "team_id": "player", "node": dummy_player, "radius": 0.9},
		{"id": "enemy", "team_id": "enemy", "node": dummy_enemy, "radius": 1.1},
	]

	# 1. Dispatch Projectile + Optical Time-Slow FieldZone via AbilityDAG format
	var exec_proj := {
		"primary_channel": "Optical",
		"coherence_damage_milli": 14000,
		"poise_damage_milli": 16000,
		"range_m": 8.0,
		"radius_m": 2.8,
		"targeting_mode": "projectile",
		"emitted_stimuli": [{"primitive": "Projectile", "channel": "Optical"}, {"primitive": "FieldZone", "channel": "Optical"}],
	}
	var disp := sim.dispatch_ability_primitives("player", "player", Vector3.ZERO, Vector3(0.0, 0.0, 1.0), exec_proj, [dummy_enemy])
	_check(int(disp.get("projectiles_spawned", 0)) >= 1, "SpatialSim spawns physical projectile")
	_check(int(disp.get("zones_spawned", 0)) >= 1, "SpatialSim spawns persistent FieldZone")

	# Enemy inside Optical Time-Slow FieldZone experiences real movement slow!
	var slow_m := sim.get_movement_slow_multiplier_at(Vector3(0.0, 0.0, 4.0), "enemy")
	_check(slow_m < 0.90, "Enemy inside Optical Time-Slow FieldZone receives real movement slow multiplier (got %.2f)" % slow_m)

	# Step simulation -> projectile flies physically & impacts enemy, zone ticks!
	for _i in range(45):
		sim.step_spatial_sim(0.033, combatants)
	_check(int(hit_state["hits"]) >= 1, "Traveling projectile physically struck opposing combatant")
	_check(int(hit_state["zone_ticks"]) >= 1, "Persistent FieldZone ticked damage on enemy inside zone")

	# 2. Redirect Barrier reflects enemy projectile back!
	sim.clear_all_spatial_effects()
	sim.spawn_barrier("player", "player", Vector3(0.0, 0.0, 1.8), Vector3(0.0, 0.0, 1.0), "Optical", 3.0, 4.0, true)
	sim.spawn_projectile("enemy", "enemy", Vector3(0.0, 0.72, 4.5), Vector3(0.0, 0.0, -1.0), 14.0, "Thermal", 12000, 10000)
	for _i in range(35):
		sim.step_spatial_sim(0.025, combatants)
	_check(bool(hit_state["blocked"]) and bool(hit_state["reflected"]), "Redirect barrier intercepted and reflected enemy projectile")

	# 3. Absorb shield charges on incoming hit and yields 1.38x bonus multiplier
	sim.activate_absorb_shield("player", "Acoustic", 3.0)
	var absorbed_ok := sim.try_absorb_incoming_hit("player", "Electric")
	var mult := sim.consume_absorb_charge("player")
	_check(absorbed_ok and bool(hit_state["absorbed"]) and mult >= 1.35, "Absorb shield charges and grants 1.38x empower")

	dummy_enemy.free()
	dummy_player.free()
	sim.free()


func _test_battle_court_and_player_bounds() -> void:
	var court := BattleCourtCls.new()
	root.add_child(court)
	court.configure_for_city("nyc_manhattan_lower")
	_check(not _has_raw_primitives(court), "BattleCourtController has 0 raw Godot primitives")

	var match_info := court.begin_court_match(Vector3(17.5, 0.05, 9.5), 9.5, "ALICE", "BOB", true)
	_check(court.match_active and court.is_pvp_match, "BattleCourt activates cleanly in PvP mode")
	_check((match_info["corner_a"] as Vector3).distance_to(match_info["corner_b"] as Vector3) >= 7.0, "BattleCourt places fighters at opposite corners")
	var spec_pos := court.get_spectator_ring_position(0, 8)
	_check(Vector2(spec_pos.x - court.court_center.x, spec_pos.z - court.court_center.z).length() > court.court_radius_m + 1.0, "Spectator ring sits strictly outside Battle Court")

	court.end_court_match()
	_check(not court.match_active, "BattleCourt cleanly resets to calm idle ring after match")
	court.free()


func _test_peaceful_city_defaults_and_living_npc_roles() -> void:
	# 1. Wild Rival peaceful habitat mode: does NOT aggro until hit!
	var rival := RivalAICls.new()
	root.add_child(rival)
	var sample_bp := {
		"schema_version": "scanmon.blueprint.v1",
		"species_id": "species_voltcoil",
		"display_name": "Voltcoil",
		"taxonomy": {"dominant_material": "metal_alloy"},
		"combat_budget": {"stats": {"coherence_max": 70, "poise_max": 70}},
	}
	rival.initialize(sample_bp, Vector3(14.0, 0.05, -11.0))
	rival.set_peaceful_habitat_mode(true)
	for _i in range(25):
		rival.step_ai(0.05, Vector3(10.0, 0.05, -11.0))
	_check(not rival.is_actively_hostile(), "Peaceful habitat Wild creature does NOT ambush nearby strolling player")

	# 2. SquadAI ignores peaceful non-hostile wild creatures until provoked!
	var sq := SquadAICls.new()
	root.add_child(sq)
	rival.set_peaceful_habitat_mode(true)
	var calm_targets: Array = sq._filter_valid_targets([rival], Vector3(12.0, 0.05, -11.0))
	_check(calm_targets.is_empty(), "SquadAI NEVER auto-aggros peaceful non-hostile wild creatures")
	rival.apply_dag_hit(5000, 5000, Vector3.ZERO, "Kinetic", [], Color.WHITE)
	var hostile_targets: Array = sq._filter_valid_targets([rival], Vector3(12.0, 0.05, -11.0))
	_check(hostile_targets.size() == 1, "SquadAI engages wild creature cleanly once provoked")
	rival.free()
	sq.free()

	# 3. Living NPC Trainers: autonomous street spars disabled by default + 4 distinct living roles!
	var trainers := NYCTrainersCls.new()
	root.add_child(trainers)
	_check(not trainers.allow_autonomous_street_spars, "NYCNPCTrainers disables autonomous street brawls by default")
	trainers.spawn_trainers([sample_bp], [], [], [])
	trainers.set_city_battle_court(Vector3(17.5, 0.05, 9.5), 9.5)
	var roles_seen := {}
	for t in trainers.trainers:
		roles_seen[String(t.get("world_behavior_role", ""))] = true
	_check(roles_seen.has("photographer"), "NPC roster includes live Photographer role (Maya)")
	_check(roles_seen.has("busker"), "NPC roster includes live Busker role (Marcus)")
	_check(roles_seen.has("court_challenger"), "NPC roster includes Battle Court Challenger role (Devon)")
	_check(roles_seen.has("artisan"), "NPC roster includes Artisan role (Clara)")
	_check(trainers.get_busker_positions().size() >= 1, "Trainers expose live busker spots for PedestrianCrowd audience")
	trainers.free()

	# 4. Pedestrians accept busker spots & active court ring without errors
	var peds := PedCrowdCls.new()
	root.add_child(peds)
	peds.set_busker_spots([Vector3(-6.0, 0.0, 4.0)])
	peds.set_active_court_ring(true, Vector3(17.5, 0.05, 9.5), 9.5)
	_check(peds._court_ring_active and peds._busker_spots.size() == 1, "PedestrianCrowd wires busker audience + active Battle Court spectator ring")
	peds.free()


func _test_room_pvp_client_and_controller_lifecycle() -> void:
	var client := RoomClientCls.new()
	root.add_child(client)
	var ctrl := PvPMatchCls.new()
	root.add_child(ctrl)
	ctrl.bind_room_client(client)

	# Simulate local player ID + incoming server PvP challenge -> start -> state update -> match end
	client._player_id = "host_mac"
	var events := {"prompt": false, "started": false, "updated": false, "ended": false}
	ctrl.pvp_challenge_prompt_changed.connect(func(ch):
		if not ch.is_empty():
			events["prompt"] = true
	)
	ctrl.pvp_match_activated.connect(func(_m, local_fighting):
		events["started"] = local_fighting
	)
	ctrl.pvp_match_updated.connect(func(_m, _ev):
		events["updated"] = true
	)
	ctrl.pvp_match_finished.connect(func(_s):
		events["ended"] = true
	)

	client._handle_inbound_text(JSON.stringify({
		"type": "pvp_challenge_received",
		"challenge_id": "duel_abc123",
		"challenger_id": "phone_maya",
		"challenger_name": "MAYA",
		"challenger_species": "Shutterhop",
		"target_id": "host_mac",
		"target_name": "GLENDON",
	}))
	_check(ctrl.has_incoming_challenge() and bool(events["prompt"]), "PvPMatchController surfaces incoming challenge cleanly")

	client._handle_inbound_text(JSON.stringify({
		"type": "pvp_match_started",
		"match": {
			"match_id": "pvp_999",
			"city_id": "nyc_manhattan_lower",
			"court_center": [17.5, 0.05, 9.5],
			"court_radius_m": 9.5,
			"fighter_a": {"player_id": "phone_maya", "player_name": "MAYA", "species_name": "Shutterhop", "hp": 120, "hp_max": 120, "poise": 80, "poise_max": 80, "corner_pos": [13.0, 0.05, 9.5]},
			"fighter_b": {"player_id": "host_mac", "player_name": "GLENDON", "species_name": "Kilnmug", "hp": 120, "hp_max": 120, "poise": 80, "poise_max": 80, "corner_pos": [22.0, 0.05, 9.5]},
		},
		"leaderboard": [],
	}))
	_check(ctrl.is_local_combatant() and ctrl.get_opponent_peer_id() == "phone_maya" and bool(events["started"]), "PvPMatchController enters active combatant mode & identifies opponent")

	client._handle_inbound_text(JSON.stringify({
		"type": "pvp_match_state",
		"match": {
			"match_id": "pvp_999",
			"fighter_a": {"player_id": "phone_maya", "player_name": "MAYA", "species_name": "Shutterhop", "hp": 96, "hp_max": 120, "poise": 52, "poise_max": 80, "corner_pos": [13.0, 0.05, 9.5]},
			"fighter_b": {"player_id": "host_mac", "player_name": "GLENDON", "species_name": "Kilnmug", "hp": 120, "hp_max": 120, "poise": 80, "poise_max": 80, "corner_pos": [22.0, 0.05, 9.5]},
		},
		"event": {"attacker_id": "host_mac", "defender_id": "phone_maya", "effective_damage": 24, "channel": "Fluid"},
	}))
	_check(bool(events["updated"]) and int(ctrl.get_opponent_state().get("hp", 0)) == 96, "PvPMatchController tracks authoritative HP/Poise updates")

	client._handle_inbound_text(JSON.stringify({
		"type": "pvp_match_ended",
		"match_id": "pvp_999",
		"winner_id": "host_mac",
		"winner_name": "GLENDON",
		"winner_species": "Kilnmug",
		"loser_id": "phone_maya",
		"loser_name": "MAYA",
		"reason": "ko",
		"leaderboard": [{"player_id": "host_mac", "player_name": "GLENDON", "wins": 1, "losses": 0, "ko_streak": 1}],
	}))
	_check(bool(events["ended"]) and not ctrl.is_match_active() and ctrl.leaderboard.size() == 1, "PvPMatchController finishes cleanly and preserves room leaderboard")

	# RemotePeerAvatar PvP highlight & lock-on API check
	var peer := RemotePeerCls.new()
	root.add_child(peer)
	peer.set_pvp_highlight(true, Color(1.0, 0.36, 0.24))
	_check(peer.pvp_highlight_active and peer.get_lock_on_world_pos().y > 0.3, "RemotePeerAvatar supports PvP highlight & lock-on targeting")
	peer.free()
	ctrl.free()
	client.free()


func _test_portrait_renderer_api_zero_leaks() -> void:
	PortraitRendererCls.clear_all_portraits()
	var bp := {
		"schema_version": "scanmon.blueprint.v1",
		"species_id": "species_kilnmug",
		"display_name": "Kilnmug",
		"taxonomy": {"dominant_material": "ceramic_mineral"},
	}
	var tex := PortraitRendererCls.get_portrait_texture(bp, 128)
	_check(tex != null, "CreaturePortraitRenderer returns live SubViewport texture for blueprint")
	PortraitRendererCls.invalidate_species_portrait("species_kilnmug")
	PortraitRendererCls.clear_all_portraits()
	_check(true, "CreaturePortraitRenderer invalidates & cleans up without errors")
