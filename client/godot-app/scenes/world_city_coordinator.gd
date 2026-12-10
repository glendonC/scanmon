class_name WorldCityCoordinator
extends RefCounted
## Global City Switching, Atmosphere, Map District Drops, Portal & Photo Mode Coordinator ().
##
## Extracted from `MainController` to keep world-state orchestration cohesive while
## preserving every public delegate method and property on `MainController`.

const CitySwitcherCls = preload("res://world/world_city_switcher.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")
const ChunkLoaderCls = preload("res://world/nyc_chunk_loader.gd")
const LondonBuilderCls = preload("res://world/london_city_builder.gd")
const SeoulBuilderCls = preload("res://world/seoul_city_builder.gd")
const CityPortalRingCls = preload("res://world/city_portal_ring.gd")
const PedCrowdCls = preload("res://world/pedestrian_crowd.gd")
const BattleCourtCls = preload("res://world/battle_court_controller.gd")
const GlobalCityTrainersCls = preload("res://world/global_city_trainers.gd")
const NPCTrainersCls = preload("res://world/nyc_npc_trainers.gd")
const PainterlyAtmoCls = preload("res://world/painterly_atmosphere.gd")
const RG = preload("res://sim_core/reaction_graph.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

const CITY_LONDON: String = "london_soho"
const CITY_SEOUL: String = "seoul_hongdae"

var mc: Node = null


func _init(controller: Node) -> void:
	mc = controller


func dispose() -> void:
	mc = null


func setup_sunlit_environment() -> void:
	var lighting: Dictionary = mc.theme_data.get("lighting", {})
	var sun_col := Color(String(lighting.get("sun_tint_hex", "#FFF5DE")))
	var fill_col := Color("#88A4DE")
	var fog_col := Color("#A8C4F2")

	mc._sun_light = DirectionalLight3D.new()
	mc._sun_light.name = "DirectionA_SunLight"
	mc._sun_light.light_color = sun_col
	mc._sun_light.light_energy = 1.28
	mc._sun_light.shadow_enabled = true
	mc._sun_light.shadow_bias = 0.06
	mc._sun_light.shadow_normal_bias = 1.4
	mc._sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	mc._sun_light.directional_shadow_max_distance = 85.0
	mc._sun_light.directional_shadow_split_1 = 0.28
	mc._sun_light.directional_shadow_blend_splits = true
	mc._sun_light.rotation_degrees = Vector3(-42.0, 34.0, 0.0)
	mc.add_child(mc._sun_light)

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = fill_col
	env.ambient_light_energy = 0.52
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.98
	env.fog_enabled = true
	env.fog_light_color = fog_col
	env.fog_density = 0.00092
	env.fog_aerial_perspective = 0.62
	PainterlyAtmoCls.apply_painterly_sky(env, "noon", Color("#1F62D4"), Color("#FDF2D8"), Color("#5B6E8C"), fog_col, fog_col)

	mc._world_env = WorldEnvironment.new()
	mc._world_env.name = "DirectionA_WorldEnv"
	mc._world_env.environment = env
	mc.add_child(mc._world_env)


func setup_world_builders_and_crowds() -> void:
	mc.chunk_loader = ChunkLoaderCls.new()
	mc.chunk_loader.name = "NYCChunkLoader"
	mc.add_child(mc.chunk_loader)
	mc.chunk_loader.load_manhattan_4_districts(mc.theme_data, true)

	mc.city_switcher = CitySwitcherCls.new()
	mc.city_switcher.name = "WorldCitySwitcher"
	mc.city_switcher.visible = false
	mc.city_switcher.set_process(false)
	mc.add_child(mc.city_switcher)

	mc.london_builder = LondonBuilderCls.new()
	mc.london_builder.name = "LondonCityBuilder"
	mc.london_builder.visible = false
	mc.london_builder.set_process(false)
	mc.add_child(mc.london_builder)

	mc.seoul_builder = SeoulBuilderCls.new()
	mc.seoul_builder.name = "SeoulCityBuilder"
	mc.seoul_builder.visible = false
	mc.seoul_builder.set_process(false)
	mc.add_child(mc.seoul_builder)

	mc.city_portal_ring = CityPortalRingCls.new()
	mc.city_portal_ring.name = "CityPortalRing"
	mc.city_portal_ring.position = Vector3(-6.8, 0.044, -4.5)
	mc.city_portal_ring.rotation.y = 0.42
	mc.add_child(mc.city_portal_ring)
	mc.city_portal_ring.configure_for_home_city(CitySwitcherCls.CITY_NYC, "singapore_marina")
	mc.city_portal_ring.portal_warp_completed.connect(func(dest_city: String):
		if mc != null:
			mc.switch_active_city(dest_city)
	)
	mc.city_portal_ring.portal_destination_changed.connect(func(_cid: String, title_s: String, _sc: int):
		if mc != null and mc.combat_overlay != null:
			var short_city: String = title_s.split("—")[0].split("-")[0].strip_edges()
			mc.combat_overlay.push_side_event_feed("Portal · %s" % short_city.left(18), "Optical", "READY")
	)

	mc.pedestrian_crowd = PedCrowdCls.new()
	mc.pedestrian_crowd.name = "PedestrianCrowd"
	mc.add_child(mc.pedestrian_crowd)
	mc.pedestrian_crowd.set_obstacles(
		mc.chunk_loader.get_obstacle_circles(),
		mc.chunk_loader.get_building_footprints_world(),
		Vector3.ZERO
	)
	mc.pedestrian_crowd.spawn_crowd(12, Vector3.ZERO)

	mc.battle_court = BattleCourtCls.new()
	mc.battle_court.name = "CityBattleCourt"
	mc.add_child(mc.battle_court)
	mc.battle_court.configure_for_city(CitySwitcherCls.CITY_NYC)

	mc.npc_trainers = NPCTrainersCls.new()
	mc.npc_trainers.name = "NYCNPCTrainers"
	mc.add_child(mc.npc_trainers)
	mc.npc_trainers.spawn_trainers(
		mc.golden_blueprints,
		UIKit.load_discovered_species(),
		mc.chunk_loader.get_obstacle_circles(),
		mc.chunk_loader.get_building_footprints_world()
	)
	mc.npc_trainers.set_city_battle_court(mc.battle_court.court_center, mc.battle_court.court_radius_m)
	if mc.pedestrian_crowd != null:
		mc.pedestrian_crowd.set_busker_spots(mc.npc_trainers.get_busker_positions())


func wire_world_signals() -> void:
	if mc == null:
		return
	# Interactive Leica Photo Mode Signals
	if mc.photo_mode_ctrl != null:
		mc.photo_mode_ctrl.pose_requested.connect(func(pose_name: String):
			if mc == null or mc.player == null:
				return
			match pose_name.to_lower():
				"happy":
					mc.player.trigger_pet()
				"roar":
					if mc.player.rig_driver != null:
						mc.player.rig_driver.play_clip("Attack_Strike", 0.08)
					if mc.audio_engine != null:
						mc.audio_engine.play_creature_voice_for_blueprint(mc.player.active_blueprint, "discover")
				"ability":
					var ppos: Vector3 = mc.player.global_position
					var fwd := Vector3(sin(mc.player._facing_yaw), 0.0, cos(mc.player._facing_yaw))
					var ch: String = "Thermal"
					var abls: Array = mc.player.active_blueprint.get("abilities", [])
					if abls.size() > 1 and typeof(abls[1]) == TYPE_DICTIONARY:
						var tags: Array = (abls[1] as Dictionary).get("channel_tags", [])
						if not tags.is_empty():
							ch = String(tags[0])
					if mc.vfx_pool != null:
						mc.vfx_pool.spawn_channel_ability_vfx(ch, ppos, ppos + fwd * 3.0, 2.2)
					if mc.player.rig_driver != null:
						mc.player.rig_driver.play_clip("Attack_Strike", 0.08)
				_:
					if mc.player.rig_driver != null:
						mc.player.rig_driver.play_clip("Idle_Breath", 0.14)
		)
		mc.photo_mode_ctrl.camera_orbit_requested.connect(func(yaw_d: float, pitch_d: float, zoom_d: float):
			if mc == null or mc.player == null:
				return
			mc.player._cam_yaw += yaw_d
			mc.player._cam_pitch = clampf(mc.player._cam_pitch + pitch_d, -0.78, 0.25)
			if mc.player._cam_spring != null:
				mc.player._cam_spring.spring_length = clampf(mc.player._cam_spring.spring_length + zoom_d, 2.8, 12.5)
		)
		mc.photo_mode_ctrl.shutter_triggered.connect(func():
			if mc == null:
				return
			if mc.audio_engine != null:
				mc.audio_engine.play_camera_shutter_click()
			if mc.platform_bridge != null:
				mc.platform_bridge.trigger_haptic("light")
		)
		mc.photo_mode_ctrl.photo_mode_closed.connect(func():
			if mc == null:
				return
			mc.photo_mode_active = false
			if mc.mobile_touch_controls != null:
				mc.mobile_touch_controls.set_photo_mode(false, false)
			if mc.hud != null:
				mc.hud.visible = (mc.current_ui_screen == mc.SCREEN_PLAY)
			if mc.combat_overlay_layer != null:
				mc.combat_overlay_layer.visible = (mc.current_ui_screen == mc.SCREEN_PLAY)
		)

	# 4-District NYC Map Intro + Global City Warp + Time-of-Day
	if mc.map_intro_screen != null:
		mc.map_intro_screen.map_pulse_triggered.connect(func():
			if mc != null and mc.audio_engine != null:
				mc.audio_engine.play_ui_sfx("map_pulse")
		)
		mc.map_intro_screen.back_to_inspect_pressed.connect(func():
			if mc == null:
				return
			if mc.audio_engine != null:
				mc.audio_engine.play_ui_sfx("ui_tap")
			mc.set_ui_screen(mc.SCREEN_INSPECT)
		)
		if mc.map_intro_screen.has_signal("close_map_pressed"):
			mc.map_intro_screen.close_map_pressed.connect(func():
				if mc == null:
					return
				if mc.audio_engine != null:
					mc.audio_engine.play_ui_sfx("ui_tap")
				mc.set_ui_screen(mc.SCREEN_PLAY)
			)
		mc.map_intro_screen.drop_into_district_requested.connect(on_map_drop_into_district)
		mc.map_intro_screen.time_of_day_requested.connect(apply_time_of_day)
		mc.map_intro_screen.warp_city_requested.connect(func(cid: String):
			if mc == null:
				return
			switch_active_city(cid)
			mc.set_ui_screen(mc.SCREEN_PLAY, false)
		)


func get_active_city_trainers() -> NPCTrainersCls:
	if mc == null:
		return null
	if mc.active_city_id == CitySwitcherCls.CITY_TOKYO and mc.tokyo_trainers != null:
		return mc.tokyo_trainers
	if mc.active_city_id == CITY_LONDON and mc.london_trainers != null:
		return mc.london_trainers
	if mc.active_city_id == CITY_SEOUL and mc.seoul_trainers != null:
		return mc.seoul_trainers
	if mc.regional_trainers.has(mc.active_city_id):
		return mc.regional_trainers[mc.active_city_id] as NPCTrainersCls
	return mc.npc_trainers


func get_active_sim_props() -> Array[RG.PropNode]:
	if mc == null:
		return []
	if mc.active_city_id == CitySwitcherCls.CITY_TOKYO and mc.city_switcher != null:
		return mc.city_switcher.get_all_sim_props()
	if mc.active_city_id == CITY_LONDON and mc.london_builder != null:
		return mc.london_builder.get_all_sim_props()
	if mc.active_city_id == CITY_SEOUL and mc.seoul_builder != null:
		return mc.seoul_builder.get_all_sim_props()
	if mc.city_switcher != null and mc.city_switcher.get_regional_builder(mc.active_city_id) != null:
		return mc.city_switcher.get_regional_builder(mc.active_city_id).get_all_sim_props()
	if mc.chunk_loader != null:
		return mc.chunk_loader.get_all_sim_props()
	return []


func get_active_world_props_dict() -> Dictionary:
	if mc == null:
		return {}
	if mc.active_city_id == CitySwitcherCls.CITY_TOKYO and mc.city_switcher != null:
		return mc.city_switcher.get_world_props()
	if mc.active_city_id == CITY_LONDON and mc.london_builder != null:
		return mc.london_builder.get_world_props()
	if mc.active_city_id == CITY_SEOUL and mc.seoul_builder != null:
		return mc.seoul_builder.get_world_props()
	if mc.city_switcher != null and mc.city_switcher.get_regional_builder(mc.active_city_id) != null:
		return mc.city_switcher.get_regional_builder(mc.active_city_id).get_world_props()
	if mc.chunk_loader != null:
		return mc.chunk_loader.world_props
	return {}


func spawn_active_puddle(sp: RG.PropNode) -> void:
	if mc == null:
		return
	if mc.active_city_id == CitySwitcherCls.CITY_TOKYO and mc.city_switcher != null:
		mc.city_switcher.spawn_puddle_prop(sp)
	elif mc.active_city_id == CITY_LONDON and mc.london_builder != null:
		mc.london_builder.spawn_puddle_prop(sp)
	elif mc.active_city_id == CITY_SEOUL and mc.seoul_builder != null:
		mc.seoul_builder.spawn_puddle_prop(sp)
	elif mc.city_switcher != null and mc.city_switcher.get_regional_builder(mc.active_city_id) != null:
		mc.city_switcher.get_regional_builder(mc.active_city_id).spawn_puddle_prop(sp)
	elif mc.chunk_loader != null:
		mc.chunk_loader.spawn_puddle_prop(sp)


func get_prop_world_pos(pid: String) -> Vector3:
	if mc == null:
		return Vector3.ZERO
	var props_dict := get_active_world_props_dict()
	if props_dict.has(pid):
		return (props_dict[pid] as WorldPropCls).global_position
	if mc.active_city_id == CitySwitcherCls.CITY_NYC and mc.chunk_loader != null:
		for tn in mc.chunk_loader.tree_sim_nodes:
			if tn.id == pid:
				return Vector3(float(tn.pos_x_mm) / 1000.0, 0.0, float(tn.pos_z_mm) / 1000.0)
	return mc.player.global_position if mc.player != null else Vector3.ZERO


func switch_active_city(city_id: String) -> Dictionary:
	mc._reset_time_scale()
	if mc.vfx_pool != null:
		mc.vfx_pool._process(10.0)
	if mc.trainer_duel != null and mc.trainer_duel.is_duel_active():
		mc.trainer_duel.cancel_duel()
	if mc.npc_dialogue_overlay != null and mc.npc_dialogue_overlay.is_open():
		mc.npc_dialogue_overlay.close_dialogue()
	if mc.community_event != null and mc.community_event.is_event_active():
		mc.community_event.cancel_event()
	var prev_t := get_active_city_trainers()
	if prev_t != null:
		prev_t.end_raid_ally_rally()
	if mc.coop_boss != null and mc.coop_boss.is_boss_active():
		mc.coop_boss.despawn_boss()
		if mc.mobile_touch_controls != null:
			mc.mobile_touch_controls.set_raid_active(false)
	if mc.hud != null:
		mc.hud.clear_priority_banner("kaiju_raid")
	var target_city := CityRegistryCls.normalize_city_id(city_id)
	mc.active_city_id = target_city
	if mc.room_client != null and mc.room_client.is_connected_to_room():
		mc._sync_gateway_world_content(target_city)

	for rcid in mc.regional_trainers.keys():
		var rtr: GlobalCityTrainersCls = mc.regional_trainers[rcid]
		if rtr != null and is_instance_valid(rtr):
			rtr.visible = (String(rcid) == target_city)

	if CityRegistryCls.is_regional_city(target_city):
		var rb_summary: Dictionary = mc.city_switcher.load_regional_city(target_city)
		var rb: Node3D = mc.city_switcher.get_regional_builder(target_city)
		if not mc.regional_trainers.has(target_city):
			var r_tr := GlobalCityTrainersCls.new()
			r_tr.name = "RegionalTrainers_%s" % target_city
			mc.add_child(r_tr)
			r_tr.spawn_for_city(
				target_city,
				mc.golden_blueprints,
				UIKit.load_discovered_species(),
				rb.get_obstacle_circles() if rb != null else [],
				rb.get_building_footprints_world() if rb != null else []
			)
			mc._wire_city_trainers_raid_signals(r_tr)
			mc.regional_trainers[target_city] = r_tr
		var active_rtr: GlobalCityTrainersCls = mc.regional_trainers[target_city]
		mc.chunk_loader.set_world_active(false)
		mc.city_switcher.set_tokyo_physics_active(false)
		if mc.london_builder != null:
			mc.london_builder.set_london_physics_active(false)
		if mc.london_trainers != null:
			mc.london_trainers.visible = false
		if mc.seoul_builder != null:
			mc.seoul_builder.set_seoul_physics_active(false)
		if mc.seoul_trainers != null:
			mc.seoul_trainers.visible = false
		if mc.tokyo_trainers != null:
			mc.tokyo_trainers.visible = false
		mc.pedestrian_crowd.visible = false
		mc.npc_trainers.visible = false
		mc.city_switcher.visible = true
		mc.city_switcher.active_city_id = target_city
		mc.city_switcher.set_regional_physics_active(target_city)
		active_rtr.visible = true
		if mc.trainer_duel != null:
			mc.trainer_duel.bind_npc_trainers(active_rtr)
		mc.player.set_world_bounds(-124.0, 124.0, -124.0, 124.0)
		var spawn_r: Vector3 = rb.get_spawn_point() if rb != null else Vector3(0.0, 0.08, 14.0)
		mc.player.global_position = spawn_r + Vector3(0.0, 0.05, 0.0)
		mc.player._facing_yaw = -3.08
		mc.player._cam_yaw = 0.08
		mc.player._cam_pitch = -0.14
		if mc.rival != null:
			mc.rival.global_position = Vector3(6.5, 0.12, 2.5)
		apply_time_of_day(mc.current_time_of_day)
		if mc.progression_store != null:
			mc.progression_store.record_city_visited(target_city)
		if mc.mobile_touch_controls != null:
			mc.mobile_touch_controls.set_active_city(target_city)
		if mc.audio_engine != null:
			mc.audio_engine.set_city_soundscape(target_city)
		mc._relocate_trainer_and_squad(mc.player.global_position, mc.player._facing_yaw)
		if mc.quest_store != null:
			mc.quest_store.set_active_city(target_city)
			mc._sync_hud_quest_tracker()
		var spec_d := CityRegistryCls.get_city_spec(target_city)
		reposition_portal_for_city(target_city)
		if mc.hud != null:
			mc.hud.set_rival_panel_visible(false)
			mc.hud.set_district_label(String(spec_d.get("display_title", target_city)).to_upper())
			mc.hud.show_toast("%s  ·  %s" % [String(spec_d.get("display_title", target_city)).to_upper(), String(spec_d.get("country", "")).to_upper()], 3.6)
		return {
			"city_id": mc.active_city_id,
			"props": rb.get_world_props().size() if rb != null else 0,
			"trainers": active_rtr.get_trainer_count(),
			"summary": rb_summary,
		}

	mc.city_switcher.set_regional_physics_active("")

	if target_city == CitySwitcherCls.CITY_TOKYO:
		if mc.city_switcher.get_world_props().is_empty():
			mc.city_switcher.load_tokyo_shibuya(mc.theme_data)
		if mc.tokyo_trainers == null:
			mc.tokyo_trainers = GlobalCityTrainersCls.new()
			mc.tokyo_trainers.name = "TokyoNPCTrainers"
			mc.add_child(mc.tokyo_trainers)
			mc.tokyo_trainers.spawn_for_city(CitySwitcherCls.CITY_TOKYO, mc.golden_blueprints, UIKit.load_discovered_species(), [], [])
			mc._wire_city_trainers_raid_signals(mc.tokyo_trainers)
		mc.city_switcher.auto_step_ambient = false
		mc.chunk_loader.set_world_active(false)
		if mc.london_builder != null:
			mc.london_builder.set_london_physics_active(false)
		if mc.london_trainers != null:
			mc.london_trainers.visible = false
		if mc.seoul_builder != null:
			mc.seoul_builder.set_seoul_physics_active(false)
		if mc.seoul_trainers != null:
			mc.seoul_trainers.visible = false
		mc.pedestrian_crowd.visible = false
		mc.npc_trainers.visible = false
		mc.tokyo_trainers.visible = true
		if mc.trainer_duel != null:
			mc.trainer_duel.bind_npc_trainers(mc.tokyo_trainers)
		mc.city_switcher.visible = true
		mc.city_switcher.set_tokyo_physics_active(true)
		mc.player.set_world_bounds(-124.0, 124.0, -124.0, 124.0)
		var spawn_t: Vector3 = mc.city_switcher.get_spawn_position()
		mc.player.global_position = spawn_t + Vector3(0.0, 0.05, 0.0)
		mc.player._facing_yaw = -0.65
		mc.player._cam_yaw = 2.45
		mc.player._cam_pitch = -0.15
		if mc.rival != null:
			mc.rival.global_position = spawn_t + Vector3(7.2, 0.05, -5.0)
		apply_time_of_day(mc.current_time_of_day)
		if mc.progression_store != null:
			mc.progression_store.record_city_visited(CitySwitcherCls.CITY_TOKYO)
		if mc.mobile_touch_controls != null:
			mc.mobile_touch_controls.set_active_city(CitySwitcherCls.CITY_TOKYO)
		if mc.audio_engine != null:
			mc.audio_engine.set_city_soundscape(CitySwitcherCls.CITY_TOKYO)
		mc._relocate_trainer_and_squad(mc.player.global_position, mc.player._facing_yaw)
		if mc.quest_store != null:
			mc.quest_store.set_active_city(CitySwitcherCls.CITY_TOKYO)
			mc._sync_hud_quest_tracker()
		if mc.hud != null:
			mc.hud.set_rival_panel_visible(false)
			mc.hud.set_district_label("TOKYO · SHIBUYA SCRAMBLE")
			mc.hud.show_toast("TOKYO — SHIBUYA SCRAMBLE  ·  TALK TO KENJI & HANA [F]", 3.8)
		reposition_portal_for_city(CitySwitcherCls.CITY_TOKYO)
		return {"city_id": mc.active_city_id, "props": mc.city_switcher.get_world_props().size(), "trainers": mc.tokyo_trainers.get_trainer_count()}

	if target_city == CITY_LONDON:
		if mc.london_builder.get_world_props().is_empty():
			mc.london_builder.build_london_world()
		if mc.london_trainers == null:
			mc.london_trainers = GlobalCityTrainersCls.new()
			mc.london_trainers.name = "LondonNPCTrainers"
			mc.add_child(mc.london_trainers)
			mc.london_trainers.spawn_for_city(CITY_LONDON, mc.golden_blueprints, UIKit.load_discovered_species(), [], [])
			mc._wire_city_trainers_raid_signals(mc.london_trainers)
		mc.chunk_loader.set_world_active(false)
		mc.city_switcher.set_tokyo_physics_active(false)
		mc.city_switcher.visible = false
		if mc.tokyo_trainers != null:
			mc.tokyo_trainers.visible = false
		if mc.seoul_builder != null:
			mc.seoul_builder.set_seoul_physics_active(false)
		if mc.seoul_trainers != null:
			mc.seoul_trainers.visible = false
		mc.pedestrian_crowd.visible = false
		mc.npc_trainers.visible = false
		mc.london_trainers.visible = true
		if mc.trainer_duel != null:
			mc.trainer_duel.bind_npc_trainers(mc.london_trainers)
		mc.london_builder.set_london_physics_active(true)
		mc.player.set_world_bounds(-124.0, 124.0, -124.0, 124.0)
		var spawn_l: Vector3 = mc.london_builder.get_spawn_point()
		mc.player.global_position = spawn_l + Vector3(0.0, 0.05, 0.0)
		mc.player._facing_yaw = -3.05
		mc.player._cam_yaw = 0.08
		mc.player._cam_pitch = -0.14
		if mc.rival != null:
			mc.rival.global_position = mc.london_builder.get_rival_spawn_point() + Vector3(0.0, 0.05, 0.0)
		apply_time_of_day(mc.current_time_of_day)
		if mc.progression_store != null:
			mc.progression_store.record_city_visited(CITY_LONDON)
		if mc.mobile_touch_controls != null:
			mc.mobile_touch_controls.set_active_city(CITY_LONDON)
		if mc.audio_engine != null:
			mc.audio_engine.set_city_soundscape(CITY_LONDON)
		mc._relocate_trainer_and_squad(mc.player.global_position, mc.player._facing_yaw)
		if mc.quest_store != null:
			mc.quest_store.set_active_city(CITY_LONDON)
			mc._sync_hud_quest_tracker()
		if mc.hud != null:
			mc.hud.set_rival_panel_visible(false)
			mc.hud.set_district_label("LONDON · SOHO & CHINATOWN")
			mc.hud.show_toast("LONDON — SOHO & CHINATOWN  ·  TALK TO ARTHUR & PRIYA [F]", 3.8)
		reposition_portal_for_city(CITY_LONDON)
		return {"city_id": mc.active_city_id, "props": mc.london_builder.get_world_props().size(), "trainers": mc.london_trainers.get_trainer_count()}

	if target_city == CITY_SEOUL:
		if mc.seoul_builder.get_world_props().is_empty():
			mc.seoul_builder.build_seoul_world()
		if mc.seoul_trainers == null:
			mc.seoul_trainers = GlobalCityTrainersCls.new()
			mc.seoul_trainers.name = "SeoulNPCTrainers"
			mc.add_child(mc.seoul_trainers)
			mc.seoul_trainers.spawn_for_city(CITY_SEOUL, mc.golden_blueprints, UIKit.load_discovered_species(), [], [])
			mc._wire_city_trainers_raid_signals(mc.seoul_trainers)
		mc.chunk_loader.set_world_active(false)
		mc.city_switcher.set_tokyo_physics_active(false)
		mc.city_switcher.visible = false
		if mc.tokyo_trainers != null:
			mc.tokyo_trainers.visible = false
		if mc.london_builder != null:
			mc.london_builder.set_london_physics_active(false)
		if mc.london_trainers != null:
			mc.london_trainers.visible = false
		mc.pedestrian_crowd.visible = false
		mc.npc_trainers.visible = false
		mc.seoul_trainers.visible = true
		if mc.trainer_duel != null:
			mc.trainer_duel.bind_npc_trainers(mc.seoul_trainers)
		mc.seoul_builder.set_seoul_physics_active(true)
		mc.player.set_world_bounds(-124.0, 124.0, -124.0, 124.0)
		var spawn_s: Vector3 = mc.seoul_builder.get_spawn_point()
		mc.player.global_position = spawn_s + Vector3(0.0, 0.05, 0.0)
		mc.player._facing_yaw = -3.08
		mc.player._cam_yaw = 0.10
		mc.player._cam_pitch = -0.14
		if mc.rival != null:
			mc.rival.global_position = mc.seoul_builder.get_rival_spawn_point() + Vector3(0.0, 0.05, 0.0)
		apply_time_of_day(mc.current_time_of_day)
		if mc.progression_store != null:
			mc.progression_store.record_city_visited(CITY_SEOUL)
		if mc.mobile_touch_controls != null:
			mc.mobile_touch_controls.set_active_city(CITY_SEOUL)
		if mc.audio_engine != null:
			mc.audio_engine.set_city_soundscape(CITY_SEOUL)
		mc._relocate_trainer_and_squad(mc.player.global_position, mc.player._facing_yaw)
		if mc.quest_store != null:
			mc.quest_store.set_active_city(CITY_SEOUL)
			mc._sync_hud_quest_tracker()
		if mc.hud != null:
			mc.hud.set_rival_panel_visible(false)
			mc.hud.set_district_label("SEOUL · HONGDAE & HANOK")
			mc.hud.show_toast("SEOUL — HONGDAE & HANOK  ·  TALK TO MINJUN & SORA [F]", 3.8)
		reposition_portal_for_city(CITY_SEOUL)
		return {"city_id": mc.active_city_id, "props": mc.seoul_builder.get_world_props().size(), "trainers": mc.seoul_trainers.get_trainer_count()}

	# Restore 4-District New York City Manhattan (disable ALL Tokyo, London & Seoul StaticBody3Ds!)
	mc.city_switcher.set_tokyo_physics_active(false)
	mc.city_switcher.visible = false
	if mc.tokyo_trainers != null:
		mc.tokyo_trainers.visible = false
	if mc.london_builder != null:
		mc.london_builder.set_london_physics_active(false)
	if mc.london_trainers != null:
		mc.london_trainers.visible = false
	if mc.seoul_builder != null:
		mc.seoul_builder.set_seoul_physics_active(false)
	if mc.seoul_trainers != null:
		mc.seoul_trainers.visible = false
	mc.chunk_loader.set_world_active(true)
	mc.pedestrian_crowd.visible = true
	mc.npc_trainers.visible = true
	if mc.trainer_duel != null:
		mc.trainer_duel.bind_npc_trainers(mc.npc_trainers)
	if mc.progression_store != null:
		mc.progression_store.record_city_visited(CitySwitcherCls.CITY_NYC)
	if mc.mobile_touch_controls != null:
		mc.mobile_touch_controls.set_active_city(CitySwitcherCls.CITY_NYC)
	mc.player.reset_world_bounds()
	mc.player.global_position = Vector3(8.5, 0.05, -9.0)
	mc.player._facing_yaw = -2.42
	mc.player._cam_yaw = 2.48
	mc.player._cam_pitch = -0.16
	if mc.rival != null:
		mc.rival.global_position = Vector3(13.8, 0.05, -11.2)
	apply_time_of_day(mc.current_time_of_day)
	if mc.audio_engine != null:
		mc.audio_engine.set_city_soundscape(CitySwitcherCls.CITY_NYC)
	mc._relocate_trainer_and_squad(mc.player.global_position, mc.player._facing_yaw)
	if mc.quest_store != null:
		mc.quest_store.set_active_city(CitySwitcherCls.CITY_NYC)
		mc._sync_hud_quest_tracker()
	if mc.hud != null:
		mc.hud.set_district_label("WASHINGTON SQ.")
		mc.hud.show_toast("NEW YORK · LOWER MANHATTAN", 3.0)
	reposition_portal_for_city(CitySwitcherCls.CITY_NYC)
	return {"city_id": mc.active_city_id, "chunks": mc.chunk_loader.loaded_chunks.size()}


func reposition_portal_for_city(cid: String) -> void:
	var norm := CityRegistryCls.normalize_city_id(cid)
	if mc.spatial_sim != null:
		mc.spatial_sim.clear_all_spatial_effects()
	if mc.rival != null and is_instance_valid(mc.rival):
		mc.rival.set_peaceful_habitat_mode(true)
	if mc.battle_court != null and is_instance_valid(mc.battle_court):
		mc.battle_court.configure_for_city(norm)
		var active_t := get_active_city_trainers()
		if active_t != null:
			active_t.set_city_battle_court(mc.battle_court.court_center, mc.battle_court.court_radius_m)
			if mc.pedestrian_crowd != null and norm == CitySwitcherCls.CITY_NYC:
				mc.pedestrian_crowd.set_busker_spots(active_t.get_busker_positions())
	if mc.has_method("_configure_curiosity_props_for_city"):
		mc.call("_configure_curiosity_props_for_city", norm)
	if mc.city_portal_ring == null or not is_instance_valid(mc.city_portal_ring):
		return
	if norm == CitySwitcherCls.CITY_NYC:
		mc.city_portal_ring.position = Vector3(-6.8, 0.044, -4.5)
		mc.city_portal_ring.rotation.y = 0.42
	elif norm == CitySwitcherCls.CITY_TOKYO:
		mc.city_portal_ring.position = Vector3(-16.0, 0.0, 6.2)
		mc.city_portal_ring.rotation.y = 0.25
	elif norm == CITY_LONDON:
		mc.city_portal_ring.position = Vector3(-8.2, 0.094, 4.2)
		mc.city_portal_ring.rotation.y = 0.35
	elif norm == CITY_SEOUL:
		mc.city_portal_ring.position = Vector3(8.5, 0.092, 4.0)
		mc.city_portal_ring.rotation.y = -0.35
	else:
		mc.city_portal_ring.position = Vector3(-9.0, 0.082, 4.5)
		mc.city_portal_ring.rotation.y = 0.32
	mc.city_portal_ring.configure_for_home_city(norm)


func apply_time_of_day(preset: String) -> void:
	var norm := preset.strip_edges().to_lower()
	if norm == "afternoon":
		norm = "noon"
	if norm != "noon" and norm != "morning" and norm != "sunset" and norm != "twilight":
		norm = "noon"
	mc.current_time_of_day = norm
	if mc.active_city_id == CitySwitcherCls.CITY_TOKYO and mc.city_switcher != null:
		var tokyo_preset := "afternoon" if norm == "noon" else norm
		mc.city_switcher.apply_time_of_day(tokyo_preset, mc._world_env, mc._sun_light)
	elif mc.active_city_id == CITY_LONDON and mc.london_builder != null:
		mc.london_builder.apply_lighting(norm, mc._world_env, mc._sun_light)
	elif mc.active_city_id == CITY_SEOUL and mc.seoul_builder != null:
		mc.seoul_builder.apply_lighting(norm, mc._world_env, mc._sun_light)
	elif mc.city_switcher != null and mc.city_switcher.get_regional_builder(mc.active_city_id) != null:
		mc.city_switcher.get_regional_builder(mc.active_city_id).apply_lighting(norm, mc._world_env, mc._sun_light)
	elif mc.chunk_loader != null:
		mc.chunk_loader.apply_time_of_day(norm, mc._world_env, mc._sun_light)
	if mc.pedestrian_crowd != null and mc.pedestrian_crowd.has_method("set_atmosphere_mood"):
		mc.pedestrian_crowd.set_atmosphere_mood(norm, mc.active_city_id == CITY_LONDON)
	if mc.city_curiosity_props != null and is_instance_valid(mc.city_curiosity_props):
		mc.city_curiosity_props.set_time_of_day_warmth(norm)
	if mc.plaza_lanterns != null and is_instance_valid(mc.plaza_lanterns):
		mc.plaza_lanterns.set_time_of_day_warmth(norm)
	if mc.living_detailer != null and is_instance_valid(mc.living_detailer):
		mc.living_detailer.set_time_of_day_mood(norm)
	if mc.hud != null:
		var lbl := "GOLDEN" if norm == "sunset" else norm.to_upper()
		mc.hud.set_time_of_day_label(lbl)
	if mc.map_intro_screen != null:
		var map_p := "noon" if norm == "morning" else norm
		mc.map_intro_screen.set_time_of_day_preset(map_p, false)
		mc.map_intro_screen.refresh_saved_world_environment()


func cycle_time_of_day() -> String:
	var order := ["noon", "sunset", "twilight", "morning"]
	var idx := order.find(mc.current_time_of_day)
	var next_p: String = order[(idx + 1) % order.size()]
	apply_time_of_day(next_p)
	if mc.audio_engine != null:
		mc.audio_engine.play_ui_sfx("ui_tab")
	if mc.hud != null:
		mc.hud.show_toast("ATMOSPHERE: %s" % next_p.to_upper(), 2.2)
	return next_p


func on_map_drop_into_district(district_id: String, spawn_pos: Vector3) -> void:
	mc._has_seen_nyc_map_intro = true
	if mc.active_city_id != CitySwitcherCls.CITY_NYC:
		switch_active_city(CitySwitcherCls.CITY_NYC)
	if mc.player != null:
		mc.player.global_position = spawn_pos
		if district_id == "northern_soho":
			mc.player._facing_yaw = 1.95
			mc.player._cam_yaw = 1.28
		elif district_id == "west_village":
			mc.player._facing_yaw = 0.45
			mc.player._cam_yaw = -2.65
		elif district_id == "astor_place":
			mc.player._facing_yaw = -0.35
			mc.player._cam_yaw = 2.75
		else:
			mc.player._facing_yaw = -2.42
			mc.player._cam_yaw = 2.48
	if mc.npc_trainers != null:
		mc.npc_trainers.set_active_district(district_id)
	var label_map := {
		"west_village": "WEST VILLAGE · BLEECKER ST",
		"washington_sq": "WASHINGTON SQ.",
		"astor_place": "ASTOR PLACE · ALAMO CUBE",
		"northern_soho": "NORTHERN SOHO CAST-IRON",
	}
	var nice_lbl: String = String(label_map.get(district_id, "WASHINGTON SQ."))
	if mc.map_intro_screen != null and mc.is_inside_tree():
		mc.map_intro_screen.begin_fly_down(spawn_pos, func():
			if mc == null:
				return
			mc.set_ui_screen(mc.SCREEN_PLAY, false)
			if mc.hud != null:
				mc.hud.set_district_label(nice_lbl)
				mc.hud.show_toast(nice_lbl, 3.4)
		)
	else:
		mc.set_ui_screen(mc.SCREEN_PLAY, false)
		if mc.hud != null:
			mc.hud.set_district_label(nice_lbl)


func on_splat_postcard_shared(ev: Dictionary) -> void:
	var sha: String = String(ev.get("sha256", "")).strip_edges().to_lower()
	var cid: String = String(ev.get("city_id", mc.active_city_id))
	var title_s: String = String(ev.get("title", "3D Splat Postcard"))
	var url_s: String = String(ev.get("url", ""))
	var sender: String = String(ev.get("player_name", "PEER")).to_upper()
	if mc.hud != null:
		mc.hud.show_toast("POSTCARD FROM %s · %s" % [sender, title_s.to_upper()], 3.2)
	if mc.room_client != null and not sha.is_empty():
		mc.room_client.request_splat_download(sha, cid, title_s, url_s)


func on_splat_postcard_downloaded(scsplat_bytes: PackedByteArray, title: String, city_id: String, sha256_hex: String) -> void:
	if mc.city_portal_ring != null and is_instance_valid(mc.city_portal_ring):
		if mc.city_portal_ring.load_custom_splat_postcard(scsplat_bytes, title, city_id, sha256_hex):
			if mc.hud != null:
				mc.hud.show_toast("PORTAL READY · %s" % title.to_upper(), 3.0)


func set_photo_mode_active(enabled: bool) -> void:
	mc.photo_mode_active = enabled
	mc._sync_player_controls_for_modals()
	if enabled and mc.vfx_pool != null:
		mc.vfx_pool._process(10.0)
	if mc.trainer_ctrl != null:
		mc.trainer_ctrl.trigger_camera_aim(enabled)
	if not enabled:
		if mc.squad_ai != null:
			mc.squad_ai.exit_photo_pose()
		var active_t := get_active_city_trainers()
		if active_t != null:
			active_t.clear_group_photo_pose()
	if mc.hud != null:
		mc.hud.visible = (not enabled) and (mc.current_ui_screen == mc.SCREEN_PLAY)
	if mc.combat_overlay_layer != null:
		mc.combat_overlay_layer.visible = (not enabled) and (mc.current_ui_screen == mc.SCREEN_PLAY)
	if mc.mobile_touch_controls != null:
		mc.mobile_touch_controls.set_photo_mode(enabled, false)
	if mc.photo_mode_ctrl != null:
		if enabled:
			var c_spec: Dictionary = CityRegistryCls.get_city_spec(mc.active_city_id)
			var city_lbl: String = "%s · %s" % [
				String(c_spec.get("name", "NYC")).to_upper(),
				String(c_spec.get("district", "WASHINGTON SQ")).to_upper(),
			]
			var sp_name: String = String(mc.player.active_blueprint.get("display_name", "Kilnmug")) if mc.player != null else "Kilnmug"
			mc.photo_mode_ctrl.open_photo_mode(mc._world_env, city_lbl, sp_name)
		elif mc.photo_mode_ctrl.is_photo_mode_open():
			mc.photo_mode_ctrl.close_photo_mode()


func enter_raid_group_photo_mode() -> void:
	if mc.player == null:
		return
	var center: Vector3 = mc.player.global_position
	var cam_dir := Vector3(sin(mc.player._cam_yaw), 0.0, cos(mc.player._cam_yaw))
	var facing_pt: Vector3 = center + cam_dir * 6.0
	if mc.squad_ai != null:
		mc.squad_ai.pose_squad_for_photo(center, facing_pt)
	var active_t := get_active_city_trainers()
	if active_t != null:
		active_t.pose_allies_for_group_photo(center, facing_pt)
	if mc.trainer_ctrl != null:
		mc.trainer_ctrl.trigger_cheer()
	set_photo_mode_active(true)
