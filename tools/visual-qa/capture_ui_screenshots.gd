extends SceneTree
## Live Metal 4.0 GPU Screenshot Capture Harness for Scanmon Flagship Audit (14 Screens).
##
## Run (WITHOUT --headless, using real Metal 4.0 rendering) via:
## /opt/homebrew/bin/godot --path client/godot-app --script res://tools/capture_ui_screenshots.gd

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

var _main: MainCtrlCls = null
var _stage: int = 0
var _frame_wait: int = 0
var _out_dir: String = ""
var _shutterhop_idx: int = -1
var _tockwind_idx: int = -1
var _percolark_idx: int = -1


func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path("res://../../docs/screenshots")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	DisplayServer.window_set_size(Vector2i(1280, 800))
	root.size = Vector2i(1280, 800)
	root.content_scale_size = Vector2i(1280, 800)

	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("capture_ui_screenshots: Failed to load res://scenes/main.tscn")
		quit(1)
		return

	_main = packed.instantiate() as MainCtrlCls
	root.add_child(_main)
	_main._sync_screen_flow_size()
	_stage = 1
	_frame_wait = 14


func _process(_delta: float) -> bool:
	if _main == null:
		return false

	if _frame_wait > 0:
		_frame_wait -= 1
		return false

	match _stage:
		1:
			# Isolate screenshot capture from local player save file for 100% determinism
			if _main.progression_store != null:
				_main.progression_store.save_path = ""
				_main.progression_store.reset_to_defaults(false)
			# Register Compounding Species Shutterhop, Tockwind & Percolark cleanly after _ready()
			var discovered := UIKit.load_discovered_species()
			for bp in discovered:
				var sid := String(bp.get("species_id", ""))
				if sid == "species_shutterhop" and _shutterhop_idx < 0:
					_shutterhop_idx = _main.add_scanned_specimen(bp, false)
				elif sid == "species_tockwind" and _tockwind_idx < 0:
					_tockwind_idx = _main.add_scanned_specimen(bp, false)
				elif sid == "species_percolark" and _percolark_idx < 0:
					_percolark_idx = _main.add_scanned_specimen(bp, false)
			if _main.player != null:
				_main.set_control_mode("trainer")
				_main.player.switch_to_specimen(0)
				_main.player.global_position = Vector3(8.5, 0.05, -9.0)
				_main.player._facing_yaw = -2.42
				_main.player._cam_yaw = 2.48
				_main.player._cam_pitch = -0.15
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)

			# Shot 00: Live 3D Animated Editorial Title Screen over Sunlit Washington Square Park!
			if _main.vfx_pool != null:
				_main.vfx_pool._process(10.0)
			if _main.rival != null:
				_main.rival.global_position = Vector3(-28.0, 0.05, -24.0)
			if _main.player != null:
				_main.player.global_position = Vector3(6.0, 0.05, -13.0)
				_main.player._facing_yaw = 0.25
				_main.player._cam_yaw = -2.85
				_main.player._cam_pitch = -0.14
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			_main.set_ui_screen("TITLE", false)
			_stage = 100
			_frame_wait = 14
		100:
			_save_shot("00_title_live_3d.png")
			# Shot 01: Calm Optical Viewfinder
			_main.set_ui_screen("SCAN", false)
			_main.scan_screen.select_preset(0)
			_stage = 2
			_frame_wait = 12
		2:
			_save_shot("01_scan_viewfinder.png")
			# Shot 02: @Inmerson Halftone Wave
			_main.emergence_screen.set_preview_state(_main.golden_blueprints[0], 0.56, 1.62)
			_main.set_ui_screen("EMERGENCE", false)
			_stage = 3
			_frame_wait = 12
		3:
			_save_shot("02_emergence_halftone.png")
			# Shot 03: Radically Clean Studio UI - Kilnmug SUMMARY (68% breathing 3D stage, ZERO box clutter!)
			_main.set_ui_screen("INSPECT", false)
			_main.inspection_screen.show_specimen(0, false)
			_main.inspection_screen.set_tab("SUMMARY")
			_main.inspection_screen.set_anatomy_overlay_enabled(false)
			_main.inspection_screen.set_studio_showcase_preview_state("idle")
			_main.inspection_screen.set_studio_orbit(0.88, -0.14)
			_stage = 4
			_frame_wait = 18
		4:
			_save_shot("03_inspect_kilnmug_terracotta.png")
			# Shot 04: Pokémon-Style Live Studio Move Preview - Voltcoil firing Arc Lance with fierce eyes & sculpted Studio VFX!
			_main.inspection_screen.show_specimen(1, false)
			_main.inspection_screen.set_tab("MOVES")
			_main.inspection_screen.set_moves_view_mode(false)
			_main.inspection_screen.set_anatomy_overlay_enabled(false)
			_main.inspection_screen.set_studio_orbit(0.72, -0.12)
			_main.inspection_screen.set_studio_showcase_preview_state("special", 1)
			_stage = 5
			_frame_wait = 18
		5:
			_save_shot("04_inspect_voltcoil_abilities.png")
			_main.inspection_screen.set_studio_showcase_preview_state("idle")
			# Shot 05: Lumenfacet (3rd archetype floating_construct cut-glass prism!) + Clean ORIGIN tab & Bone Pins
			_main.inspection_screen.show_specimen(3, false)
			_main.inspection_screen.set_tab("ORIGIN")
			_main.inspection_screen.set_anatomy_overlay_enabled(true)
			_main.inspection_screen.set_studio_orbit(0.68, -0.10)
			_stage = 6
			_frame_wait = 18
		6:
			_save_shot("05_inspect_lumenfacet_prism.png")
			# Shot 06: Compounding Species First-Discovery Shutterhop (35mm film camera shell!) + Clean DEX Field Guide
			if _shutterhop_idx >= 0:
				_main.inspection_screen.show_specimen(_shutterhop_idx, false)
			_main.inspection_screen.set_tab("DEX")
			_main.inspection_screen.set_anatomy_overlay_enabled(false)
			_main.inspection_screen.set_studio_orbit(1.52, -0.10)
			_stage = 7
			_frame_wait = 18
		7:
			_save_shot("06_inspect_shutterhop_first_discovery.png")
			# Shot 07: B 3D Creature Materializer mid-sweep
			_main.inspection_screen.show_specimen(0, false)
			_main.inspection_screen.set_tab("SUMMARY")
			_main.inspection_screen.set_anatomy_overlay_enabled(false)
			_main.inspection_screen.set_studio_orbit(0.84, -0.14)
			_main.inspection_screen.set_materialization_preview(0.55)
			_stage = 8
			_frame_wait = 14
		8:
			_save_shot("07_creature_materializer_3d.png")
			_main.inspection_screen.stop_studio_materialization()
			# Shot 08: Expanded 4-District Lower Manhattan Tactical 3D Map + Live NPC Trainer & Peer Beacons!
			if _main.golden_blueprints.size() >= 4:
				_main.room_client.inject_simulated_peer_for_test("peer_alex", "Alex", _main.golden_blueprints[1], Vector3(-18.0, 0.0, 22.0))
				_main.room_client.inject_simulated_peer_for_test("peer_sam", "Sam", _main.golden_blueprints[3], Vector3(244.0, 0.0, 14.0))
			_main.set_ui_screen("MAP", false)
			_main.map_intro_screen.set_preview_state(320.0, -114.0)
			_stage = 9
			_frame_wait = 18
		9:
			_save_shot("08_nyc_tactical_map_intro.png")
			# Clean temporary distant peers before combat shot
			_main.room_client.remove_simulated_peer_for_test("peer_alex")
			_main.room_client.remove_simulated_peer_for_test("peer_sam")
			# Shot 09: Washington Square Park AAA Combat Juice (Direct Synchro Mode + Slash Arcs, Geyser, Arc Chains, S-Rank!)
			_main.set_control_mode("synchro")
			_main.player.switch_to_specimen(0)
			_main.apply_time_of_day("noon")
			_main.set_ui_screen("PLAY", false)
			var hyd_node := _main.chunk_loader.world_props.get("wsp_plaza_standpipe_hydrant", null) as WorldPropCls
			var hyd_pos := hyd_node.global_position if hyd_node != null else Vector3(15.2, 0.0, -12.8)
			_main.player.global_position = hyd_pos + Vector3(-2.1, 0.05, 4.4)
			_main.player._facing_yaw = -2.85
			_main.player._cam_yaw = -0.18
			_main.player._cam_pitch = -0.22
			if _main.rival != null:
				_main.rival.global_position = hyd_pos + Vector3(2.8, 0.05, -1.8)
				_main.player.set_lock_on_target(_main.rival)
			_stage = 10
			_frame_wait = 18
		10:
			var hyd_node2 := _main.chunk_loader.world_props.get("wsp_plaza_standpipe_hydrant", null) as WorldPropCls
			var hyd_pos2 := hyd_node2.global_position if hyd_node2 != null else Vector3(15.2, 0.0, -12.8)
			_main._on_player_ability_dispatched(hyd_pos2, Vector3.FORWARD, "Kinetic", 2900, 4.0, 2.6, "Rim Bash")
			_main.sim_tick += 40
			_main._on_player_ability_dispatched(hyd_pos2, Vector3.FORWARD, "Electric", 3600, 6.5, 3.8, "Arc Lance")
			_main.vfx_pool.spawn_slash_arc(_main.player.global_position + Vector3(0.0, 0.65, -0.6), Vector3(0.25, 0.0, -0.96), Color(1.0, 0.84, 0.44), 3)
			_main.vfx_pool.spawn_steam_plume(hyd_pos2 + Vector3(1.6, 0.15, -1.2), 4)
			if _main.rival != null:
				_main.rival.apply_dag_hit(4000, 6000, Vector3.ZERO, "Electric", ["Wet", "Electrified"], Color(0.35, 0.88, 1.0))
				_main.vfx_pool.spawn_electric_arc(hyd_pos2 + Vector3(0.0, 0.85, 0.0), _main.rival.global_position + Vector3(0.0, 0.72, 0.0), 0.65)
				_main.vfx_pool.spawn_coherence_break_burst(_main.rival.global_position, Color(1.0, 0.86, 0.30))
				_main.combat_overlay.spawn_damage_popup(_main.rival.global_position + Vector3(0.0, 1.35, 0.0), 48, "counter", "COUNTER SHATTER!")
				_main.combat_overlay.spawn_damage_popup(hyd_pos2 + Vector3(-0.4, 1.5, 0.0), 0, "reaction", "ARC CHAIN x2!")
				for _h in range(7):
					_main.combat_overlay.register_combo_hit(24.0, 35.0, "COHERENCE BREAK!")
			_main.hud.show_toast("HYDRANT RUPTURE -> WET PUDDLE • ELECTRIC ARC CHAIN • COHERENCE BREAK!", 4.5)
			_stage = 11
			_frame_wait = 4
		11:
			_save_shot("09_play_wash_sq_combat_vfx.png")
			# Shot 10: Shared Room Multiplayer + Living NPC Trainers + Human Trainer & 3 Squad in Washington Square!
			_main.set_control_mode("trainer")
			_main.player.set_lock_on_target(null)
			_main.combat_overlay.reset_combat_state()
			_main.player.global_position = Vector3(13.5, 0.05, -24.5)
			_main.player._facing_yaw = -2.95
			_main.player._cam_yaw = -0.15
			_main.player._cam_pitch = -0.18
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.golden_blueprints.size() >= 4:
				_main.room_client.inject_simulated_peer_for_test("peer_alex", "Alex", _main.golden_blueprints[1], Vector3(10.8, 0.0, -28.5))
				_main._on_room_peer_trainer_updated("peer_alex", {"hair_style": "beanie", "outfit_style": "bomber", "colorway_id": "shibuya_indigo", "skin_tone_idx": 2, "scanner_finish": "matte_black"}, "trainer")
				_main.room_client.inject_simulated_peer_for_test("peer_sam", "Sam", _main.golden_blueprints[3], Vector3(18.2, 0.0, -29.2))
				_main._on_room_peer_trainer_updated("peer_sam", {"hair_style": "ponytail", "outfit_style": "trench", "colorway_id": "mayfair_trench", "skin_tone_idx": 0, "scanner_finish": "brass_heritage"}, "trainer")
			_main.hud.set_rival_panel_visible(false)
			_main.hud.set_room_peer_count(3, "NYC1")
			_main.hud.show_interact_prompt("TALK · MAYA & SHUTTERHOP  [F]")
			_main.hud.show_toast("SHARED ROOM NYC1  ·  3 CUSTOM TRAINERS LIVE", 4.5)
			_stage = 12
			_frame_wait = 18
		12:
			_save_shot("10_play_multiplayer_and_npcs.png")
			_main.room_client.remove_simulated_peer_for_test("peer_alex")
			_main.room_client.remove_simulated_peer_for_test("peer_sam")
			_main.hud.set_room_peer_count(0, "")
			_main.hud.hide_interact_prompt()
			# Shot 11: NEW Astor Place Alamo Cube & Astor Plaza at Golden Hour Sunset!
			_main.apply_time_of_day("sunset")
			_main.player.switch_to_specimen(0)
			_main.player.global_position = Vector3(241.0, 0.05, 2.0)
			_main.player._facing_yaw = 2.45
			_main.player._cam_yaw = -0.69
			_main.player._cam_pitch = -0.14
			_main.hud.set_rival_panel_visible(false)
			_main.hud.set_district_label("ASTOR PLACE · ALAMO CUBE")
			_main.hud.show_toast("ASTOR PLACE · GOLDEN HOUR  ·  ALAMO CUBE", 4.5)
			_stage = 13
			_frame_wait = 20
		13:
			_save_shot("11_play_astor_place_sunset.png")
			# Shot 12: Northern SoHo Cast-Iron Blue-Hour Twilight + First-Discovery Shutterhop!
			if _shutterhop_idx >= 0:
				_main.player.switch_to_specimen(_shutterhop_idx)
			_main.apply_time_of_day("twilight")
			_main.player.global_position = Vector3(-73.5, 0.05, 221.0)
			_main.player._facing_yaw = 1.95
			_main.player._cam_yaw = 1.28
			_main.player._cam_pitch = -0.14
			if _main.rival != null:
				_main.rival.coherence = _main.rival.coherence_max
				_main.rival.poise = _main.rival.poise_max
				_main.rival.is_staggered = false
				_main.hud.update_rival_stats(_main.rival.display_name, _main.rival.coherence, _main.rival.coherence_max, _main.rival.poise, _main.rival.poise_max, false)
				_main.hud.update_rival_status_tags([])
			_main.hud.set_district_label("NORTHERN SOHO CAST-IRON")
			_main.hud.show_toast("NORTHERN SOHO · BLUE-HOUR TWILIGHT  ·  FIRST-DISCOVERY SHUTTERHOP", 4.5)
			_stage = 14
			_frame_wait = 20
		14:
			_save_shot("12_play_soho_twilight_shutterhop.png")
			# Shot 13: SECOND GLOBAL CITY WORLD - Tokyo Shibuya Scramble (Sunlit Day)!
			_main._combat_activity_timer = 0.0
			_main.combat_overlay.reset_combat_state()
			_main.switch_active_city("tokyo_shibuya")
			_main.apply_time_of_day("noon")
			_main.player.switch_to_specimen(0)
			_main.player.global_position = Vector3(-11.5, 0.05, 16.5)
			_main.player._facing_yaw = -2.65
			_main.player._cam_yaw = -0.52
			_main.player._cam_pitch = -0.16
			_main.hud.show_toast("TOKYO - SHIBUYA SCRAMBLE & CAT STREET · SECOND PLAYABLE GLOBAL CITY!", 4.5)
			_stage = 15
			_frame_wait = 22
		15:
			_save_shot("13_play_tokyo_shibuya_day.png")
			# Shot 14: ELECTRIC SHIBUYA NEON TWILIGHT + Live Vending Machine & Electric Arc VFX!
			_main.apply_time_of_day("twilight")
			_main.player.switch_to_specimen(1)
			_main.player.global_position = Vector3(-9.5, 0.05, 14.5)
			_main.player._facing_yaw = -2.55
			_main.player._cam_yaw = -0.48
			_main.player._cam_pitch = -0.16
			_main.vfx_pool.spawn_electric_arc(Vector3(-8.5, 0.9, 12.5), Vector3(-2.5, 1.1, 6.5), 0.7)
			_main.vfx_pool.spawn_shutter_flash(Vector3(-5.0, 1.0, 9.0), Vector3(0.4, 0.0, -0.9), Color(0.95, 0.52, 0.85))
			_main.hud.show_toast("TOKYO · SHIBUYA NEON TWILIGHT", 4.5)
			_stage = 16
			_frame_wait = 8
		16:
			_save_shot("14_play_tokyo_shibuya_neon_twilight.png")
			# Shot 15: Live Interactive 1v1 Trainer Duel vs Maya & Shutterhop + ZZZ Quick-Assist Flash!
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			_main.player.switch_to_specimen(0)
			var maya_pos := Vector3(14.0, 0.05, -26.0)
			_main.player.global_position = maya_pos
			_main.trainer_duel.start_duel("trainer_maya", _main.npc_trainers)
			var opp_node := _main.trainer_duel.get_opponent_node()
			var opp_pos := opp_node.global_position if opp_node != null else Vector3(16.0, 0.05, -31.5)
			var to_opp := opp_pos - maya_pos
			var duel_yaw := atan2(to_opp.x, to_opp.z)
			_main.player._facing_yaw = duel_yaw
			_main.player._cam_yaw = atan2(-to_opp.x, -to_opp.z) + 0.18
			_main.player._cam_pitch = -0.17
			_main.trainer_duel.apply_player_hit(24000, 32000, Vector3.ZERO, "Kinetic", ["Wet"], Color("#F59666"))
			_main.vfx_pool.spawn_shutter_flash(opp_pos + Vector3(0.0, 0.9, 0.0), -to_opp.normalized(), Color("#A6C4FF"))
			_main.vfx_pool.spawn_slash_arc(maya_pos + Vector3(0.0, 0.7, 0.0) + to_opp.normalized() * 1.4, to_opp.normalized(), Color("#FFD454"), 2)
			_main.combat_overlay.spawn_damage_popup(opp_pos + Vector3(0.0, 1.15, 0.0), 24, "crit", "RIM BASH!")
			_main.combat_overlay.register_combo_hit(24.0, 45.0, "TRAINER DUEL")
			_main.combat_overlay.trigger_tag_in_flash("Kilnmug", Color("#DE7A56"))
			_main.hud.show_toast("TRAINER DUEL  ·  MAYA & SHUTTERHOP", 4.5)
			_stage = 17
			_frame_wait = 6
		17:
			_save_shot("15_play_trainer_duel_maya.png")
			_main.trainer_duel.cancel_duel()
			_main._combat_activity_timer = 0.0
			_main.combat_overlay.reset_combat_state()
			# Shot 16: / 7-10 - London Soho & Chinatown (Weathered Yorkstone Paving, ZERO white rings, Human Trainer + 3 Squad!)
			_main.set_control_mode("trainer")
			_main.switch_active_city("london_soho")
			_main.apply_time_of_day("noon")
			_main.player.switch_to_specimen(0)
			_main.player.global_position = Vector3(-0.5, 0.05, 8.5)
			_main.player._facing_yaw = -3.02
			_main.player._cam_yaw = 0.08
			_main.player._cam_pitch = -0.14
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			_main.hud.set_rival_panel_visible(false)
			_main.hud.set_district_label("LONDON · SOHO & CHINATOWN")
			_stage = 18
			_frame_wait = 22
		18:
			_save_shot("16_play_london_soho_day.png")
			# Shot 17: RAINY LONDON PUB-GLOW TWILIGHT - Glowing Pubs, Red K6 Phone Boxes, Paifang Lanterns & Drizzle!
			_main.apply_time_of_day("twilight")
			_main._combat_activity_timer = 5.0
			_main.player.switch_to_specimen(1)
			_main.player.global_position = Vector3(-2.5, 0.05, 8.5)
			_main.player._facing_yaw = -2.92
			_main.player._cam_yaw = 0.22
			_main.player._cam_pitch = -0.15
			_main.hud.set_rival_panel_visible(true)
			_main.vfx_pool.spawn_electric_arc(Vector3(-1.5, 0.85, 6.5), Vector3(5.5, 1.1, -3.5), 0.7)
			_main.vfx_pool.spawn_channel_ability_vfx("Acoustic", Vector3(0.0, 0.4, -14.0), Vector3(0.0, 0.4, -18.0), 4.2)
			_main.hud.show_toast("LONDON  ·  RAINY PUB-GLOW TWILIGHT", 4.5)
			_stage = 19
			_frame_wait = 10
		19:
			_save_shot("17_play_london_soho_rainy_twilight.png")
			# Shot 18: Live Evolution Sidegrade Attunement & Studio Metamorphosis Celebration!
			_main.set_ui_screen("INSPECT", false)
			if _main.progression_store != null:
				var prev_save_path: String = _main.progression_store.save_path
				_main.progression_store.save_path = ""  # Preview attunement without mutating user save
				var att_res: Dictionary = _main.progression_store.attune_sidegrade(_main.golden_blueprints[0], "abl_evo_kilnmug_steam_vent", 100)
				if bool(att_res.get("ok", false)):
					_main.golden_blueprints[0] = att_res["blueprint"]
					_main.inspection_screen.set_blueprints(_main.golden_blueprints, 0)
				_main.progression_store.save_path = prev_save_path
			_main.inspection_screen.show_specimen(0, false)
			_main.inspection_screen.set_tab("MOVES")
			_main.inspection_screen.set_moves_view_mode(true)
			_main.inspection_screen.set_anatomy_overlay_enabled(false)
			_main.inspection_screen.set_studio_orbit(0.82, -0.05)
			_main.inspection_screen.play_studio_metamorphosis_celebration("Kiln Steam Vent", "Thermal", "CORE 1")
			_stage = 20
			_frame_wait = 16
		20:
			_save_shot("18_studio_evolution_attunement.png")
			# Shot 19: Live Claude Opus 5.5 Brand-New Species Tockwind (clean biped_neutral!) + 14-Species Field Guide!
			if _tockwind_idx >= 0:
				_main.inspection_screen.show_specimen(_tockwind_idx, false)
			_main.inspection_screen.set_tab("DEX")
			_main.inspection_screen.set_studio_showcase_preview_state("idle")
			_main.inspection_screen.set_studio_orbit(1.78, -0.10)
			_stage = 21
			_frame_wait = 18
		21:
			_save_shot("19_studio_tockwind_opus55.png")
			# Shot 20: / 6-A / 7-10 - Native iPhone 17 Pro Adaptive Touch Controls (0 desktop keycaps, 0 duplicate FOCUS!)
			_main._combat_activity_timer = 0.0
			_main.combat_overlay.reset_combat_state()
			_main.vfx_pool._process(10.0)
			_main.switch_active_city("london_soho")
			_main.apply_time_of_day("sunset")
			_main.set_ui_screen("PLAY", false)
			_main.set_control_mode("trainer")
			_main.player.switch_to_specimen(0)
			_main.player.global_position = Vector3(5.8, 0.05, -8.8)
			_main.player._facing_yaw = -2.65
			_main.player._cam_yaw = 0.45
			_main.player._cam_pitch = -0.15
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.rival != null:
				_main.rival.global_position = Vector3(-42.0, 0.05, -34.0)
			_main.combat_overlay.reset_combat_state()
			_main.vfx_pool._process(10.0)
			_main.hud.set_rival_panel_visible(false)
			if _main.mobile_touch_controls != null:
				_main.mobile_touch_controls.set_force_visible(true)
				_main.mobile_touch_controls.set_interact_action("TALK · ARTHUR & TOCKWIND")
			_main.hud.set_desktop_hints_visible(false)
			_stage = 22
			_frame_wait = 14
		22:
			_save_shot("20_ios_touch_controls_preview.png")
			# Restore desktop mode cleanly for Shots 21..26
			if _main.mobile_touch_controls != null:
				_main.mobile_touch_controls.set_force_visible(false)
				_main.mobile_touch_controls.set_interact_action("")
			_main.hud.set_desktop_hints_visible(true)
			# Shot 21: Shared Room Multiplayer Lobby Modal (NYC1 + LAN Token + 3 Live Room Peers, 32x32 X button!)
			_main.combat_overlay.reset_combat_state()
			_main.vfx_pool._process(10.0)
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			_main.set_ui_screen("PLAY", false)
			_main.open_room_lobby()
			if _main.room_lobby_overlay != null:
				_main.room_lobby_overlay.set_connection_state(true, "LIVE · ROOM NYC1 · 3 RAIDERS", "NYC1", "ws://192.168.1.42:8000")
				_main.room_lobby_overlay.set_room_peers([
					{"player_name": "Glendon", "species_name": "Kilnmug", "dominant_material": "ceramic_mineral", "is_first_discovery": false, "is_self": true, "ping_ms": 4, "status": "HOST"},
					{"player_name": "Maya (iPhone)", "species_name": "Shutterhop", "dominant_material": "metal_alloy", "is_first_discovery": true, "is_self": false, "ping_ms": 11, "status": "LIVE"},
					{"player_name": "Kenji (Web)", "species_name": "Percolark", "dominant_material": "metal_alloy", "is_first_discovery": true, "is_self": false, "ping_ms": 16, "status": "LIVE"},
				])
			_stage = 23
			_frame_wait = 14
		23:
			_save_shot("21_ui_room_lobby_modal.png")
			if _main.room_lobby_overlay != null:
				_main.room_lobby_overlay.close_overlay()
			# Shot 22: / 7-10 - Seoul Hongdae (Segmented Jeju Basalt Slabs, ZERO pale strip, Human Trainer + 3 Squad!)
			_main.combat_overlay.reset_combat_state()
			_main.vfx_pool._process(10.0)
			_main.set_control_mode("trainer")
			_main.switch_active_city("seoul_hongdae")
			_main.apply_time_of_day("noon")
			_main.player.switch_to_specimen(0)
			_main.player.global_position = Vector3(0.0, 0.05, 11.5)
			_main.player._facing_yaw = -3.08
			_main.player._cam_yaw = 0.12
			_main.player._cam_pitch = -0.15
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.rival != null:
				_main.rival.global_position = Vector3(-42.0, 0.05, -34.0)
			_main.hud.set_rival_panel_visible(false)
			_main.hud.set_district_label("SEOUL · HONGDAE & HANOK")
			_stage = 24
			_frame_wait = 22
		24:
			_save_shot("22_play_seoul_hongdae_day.png")
			# Shot 23: Seoul Hongdae Vibrant Neon Evening (Pocha Lanterns, Busking Stage, Fairy Lights & VFX!)
			_main.apply_time_of_day("twilight")
			_main._combat_activity_timer = 5.0
			_main.player.switch_to_specimen(1)
			_main.player.global_position = Vector3(-5.5, 0.05, 9.5)
			_main.player._facing_yaw = -2.75
			_main.player._cam_yaw = -0.30
			_main.player._cam_pitch = -0.15
			_main.hud.set_rival_panel_visible(true)
			_main.vfx_pool.spawn_electric_arc(Vector3(-4.5, 0.9, 7.5), Vector3(-11.0, 1.4, -2.0), 0.7)
			_main.vfx_pool.spawn_channel_ability_vfx("Acoustic", Vector3(-9.5, 0.6, -2.5), Vector3(-6.0, 0.6, 2.0), 4.0)
			_main.hud.show_toast("SEOUL  ·  HONGDAE NEON BUSKING NIGHT", 4.5)
			_stage = 25
			_frame_wait = 12
		25:
			_save_shot("23_play_seoul_hongdae_neon.png")
			# Shot 24: TOWERING 12.0m NYC KAIJU BOSS RAID (`BOILER-HYDRANT LEVIATHAN` FULL HEAD-TO-TOE BELOW HUD!)
			_main.combat_overlay.reset_combat_state()
			_main.vfx_pool._process(10.0)
			_main.set_control_mode("trainer")
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("sunset")
			_main.player.switch_to_specimen(0)
			_main.player.global_position = Vector3(2.4, 0.05, 29.5)
			_main.player._facing_yaw = -3.02
			_main.player._cam_yaw = 0.14
			_main.player._cam_pitch = -0.02
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			_main.hud.set_rival_panel_visible(false)
			if _main.community_event != null and _main.coop_boss != null:
				_main.community_event.start_community_event("nyc_manhattan_lower", true, false)
				_main.coop_boss.apply_local_hit(140, 65, "Thermal", "Maya (iPhone)", "steam_valve")
				_main.coop_boss.apply_local_hit(140, 75, "Fluid", "Glendon", "steam_valve")
				_main.coop_boss.apply_local_hit(140, 75, "Electric", "Kenji (Web)", "steam_valve")
				_main.coop_boss.apply_local_hit(120, 55, "Kinetic", "Glendon", "boiler_core")
				var bpos: Vector3 = _main.coop_boss.get_boss_world_position()
				_main.vfx_pool.spawn_electric_arc(Vector3(2.2, 1.0, 26.5), bpos + Vector3(0.0, 6.4, 2.2), 0.8)
				_main.vfx_pool.spawn_shockwave_ring(bpos, Color(1.0, 0.56, 0.22), 9.2, 0.7)
				_main.combat_overlay.spawn_damage_popup(bpos + Vector3(3.4, 5.2, 0.0), 250, "counter", "WEAKPOINT BREAK · 2X!")
				_main.combat_overlay.register_combo_hit(250.0, 140.0, "KAIJU RAID")
			_main.player.set_camera_framing_override(3.2, 12.0)
			_stage = 26
			_frame_wait = 16
		26:
			_save_shot("24_play_coop_world_boss_raid.png")
			if _main.community_event != null:
				_main.community_event.cancel_event()
			if _main.coop_boss != null:
				_main.coop_boss.despawn_boss()
			_main.npc_trainers.end_raid_ally_rally()
			_main._combat_activity_timer = 0.0
			_main.combat_overlay.reset_combat_state()
			# Shot 25: Live Claude Opus 5.5 Species `Percolark` (Italian Moka Pot on clean biped_neutral!) + 14-Species DEX!
			_main.set_ui_screen("INSPECT", false)
			if _percolark_idx >= 0:
				_main.inspection_screen.show_specimen(_percolark_idx, false)
			_main.inspection_screen.set_tab("DEX")
			_main.inspection_screen.set_studio_showcase_preview_state("idle")
			_main.inspection_screen.set_studio_orbit(1.88, -0.08)
			_stage = 27
			_frame_wait = 18
		27:
			_save_shot("25_studio_percolark_wave6_opus55.png")
			# Shot 26: Interactive Leica M-Style Photo Mode (`GOLDEN 400` + Rule-of-Thirds Grid over Washington Square Fountain - Rim Fixed!)
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("sunset")
			_main.set_ui_screen("PLAY", false)
			_main.set_control_mode("synchro")
			_main.player.switch_to_specimen(0)
			_main.player.global_position = Vector3(0.0, 0.05, 8.0)
			_main.player._facing_yaw = 0.35
			_main.player._cam_yaw = 0.16
			_main.player._cam_pitch = -0.10
			_main._set_photo_mode_active(true)
			if _main.photo_mode_ctrl != null:
				_main.photo_mode_ctrl.set_film_look("golden_400")
				_main.photo_mode_ctrl.set_grid_visible(true)
			_stage = 28
			_frame_wait = 14
		28:
			_save_shot("26_photo_mode_leica_viewfinder.png")
			_main._set_photo_mode_active(false)
			# Shot 27: Trainer Character Creator Studio (Live 3D Human Trainer + Partner Scanmon, Editorial Leica Split!)
			_main.set_control_mode("trainer")
			_main.open_trainer_creator()
			if _main.trainer_creator_screen != null:
				_main.trainer_creator_screen.select_hair("waves")
				_main.trainer_creator_screen.select_outfit("parka")
				_main.trainer_creator_screen.select_colorway("soho_terracotta")
				_main.trainer_creator_screen.select_scanner_finish("leica_silver")
				_main.trainer_creator_screen.set_callsign("GLENDON")
				_main.trainer_creator_screen.set_studio_orbit(0.38, -0.08)
			_stage = 29
			_frame_wait = 18
		29:
			_save_shot("27_trainer_creator_studio.png")
			# Shot 28: Third-Person Custom Human Trainer + 3 Simultaneously Deployed Autonomous Scanmon in NYC!
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			_main.set_ui_screen("PLAY", false)
			_main.set_control_mode("trainer")
			_main.player.global_position = Vector3(4.2, 0.05, 12.6)
			_main.player._facing_yaw = -3.00
			_main.player._cam_yaw = 0.14
			_main.player._cam_pitch = -0.13
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.quest_store != null:
				_main.quest_store.accept_quest("quest_nyc_thermal_vessel")
				_main._sync_hud_quest_tracker()
			_main.hud.set_rival_panel_visible(false)
			_main.hud.set_district_label("WASHINGTON SQUARE · NYC")
			_stage = 30
			_frame_wait = 22
		30:
			_save_shot("28_play_trainer_3squad_nyc.png")
			# Shot 29: Frame-Breaking Living NPC Dialogue Sheet & Real-World Object-Scan Field Quest (Maya visibly in frame!)
			_main.combat_overlay.reset_combat_state()
			_main.vfx_pool._process(10.0)
			var maya_info_29: Dictionary = _main.npc_trainers.get_trainer_dialogue_info("trainer_maya") if _main.npc_trainers != null else {}
			var maya_world_p: Vector3 = maya_info_29.get("position", Vector3(13.0, 0.0, -28.0)) as Vector3
			_main.player.global_position = maya_world_p + Vector3(0.0, 0.05, 4.6)
			var to_maya := maya_world_p - _main.player.global_position
			_main.player._facing_yaw = atan2(to_maya.x, to_maya.z)
			_main.player._cam_yaw = atan2(-to_maya.x, -to_maya.z) + 0.14
			_main.player._cam_pitch = -0.10
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.npc_dialogue_overlay != null and _main.npc_trainers != null:
				var maya_q: Dictionary = _main.quest_store.get_quest_for_npc("trainer_maya") if _main.quest_store != null else {}
				_main.hud.visible = false
				_main.combat_overlay_layer.visible = false
				_main.npc_dialogue_overlay.open_for_npc(maya_info_29, maya_q, false, false)
			_stage = 31
			_frame_wait = 14
		31:
			_save_shot("29_play_npc_dialogue_quest.png")
			if _main.npc_dialogue_overlay != null:
				_main.npc_dialogue_overlay.close_dialogue()
			_main.hud.visible = true
			_main.combat_overlay_layer.visible = true
			# Shot 30: Live 3v3 Multi-Scanmon Squad Battle vs Maya's 3-Creature Squad!
			var maya_info_30: Dictionary = _main.npc_trainers.get_trainer_dialogue_info("trainer_maya") if _main.npc_trainers != null else {}
			var maya_p30: Vector3 = maya_info_30.get("position", Vector3(13.0, 0.0, -28.0)) as Vector3
			_main.player.global_position = maya_p30 + Vector3(-1.6, 0.05, 8.2)
			_main._relocate_trainer_and_squad(_main.player.global_position, -3.05)
			_main.trainer_duel.start_squad_duel("trainer_maya", _main.npc_trainers, 3, _main.golden_blueprints, _main.player.global_position)
			var opp3 := _main.trainer_duel.get_opponent_node()
			var opp3_pos := opp3.global_position if opp3 != null else (maya_p30 + Vector3(0.0, 0.05, 1.8))
			var to3 := opp3_pos - _main.player.global_position
			_main.player._facing_yaw = atan2(to3.x, to3.z)
			_main.player._cam_yaw = atan2(-to3.x, -to3.z) + 0.14
			_main.player._cam_pitch = -0.14
			_main.squad_ai.issue_order("burst", opp3)
			_main.vfx_pool.spawn_electric_arc(_main.player.global_position + Vector3(1.5, 0.8, -1.6), opp3_pos + Vector3(0.0, 0.8, 0.0), 0.7)
			_main.vfx_pool.spawn_thermal_wave(opp3_pos, 3.2, 0.55)
			_main.combat_overlay.spawn_damage_popup(opp3_pos + Vector3(0.0, 1.4, 0.0), 42, "crit", "SQUAD BURST 3V3!")
			_main.combat_overlay.register_combo_hit(42.0, 85.0, "3V3 SQUAD DUEL")
			_stage = 32
			_frame_wait = 12
		32:
			_save_shot("30_play_squad_battle_3v3.png")
			_main.trainer_duel.cancel_duel()
			_main.combat_overlay.reset_combat_state()
			# Shot 31: Towering 13.0m `JIHANKI-REX` Kaiju Boss Raid in Tokyo Shibuya Scramble (FULL HEAD-TO-TOE!)
			_main.combat_overlay.reset_combat_state()
			_main.vfx_pool._process(10.0)
			_main.switch_active_city("tokyo_shibuya")
			_main.apply_time_of_day("twilight")
			_main.set_control_mode("trainer")
			_main.player.global_position = Vector3(-2.6, 0.05, 29.8)
			_main.player._facing_yaw = -3.02
			_main.player._cam_yaw = -0.12
			_main.player._cam_pitch = -0.01
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			_main.hud.set_rival_panel_visible(false)
			if _main.community_event != null and _main.coop_boss != null:
				_main.community_event.start_community_event("tokyo_shibuya", true, false)
				_main.coop_boss.apply_local_hit(140, 70, "Electric", "Kenji", "drink_bay")
				_main.coop_boss.apply_local_hit(140, 65, "Thermal", "Glendon", "drink_bay")
				var bpos_t: Vector3 = _main.coop_boss.get_boss_world_position()
				_main.vfx_pool.spawn_electric_arc(Vector3(-2.2, 1.0, 26.8), bpos_t + Vector3(0.0, 8.1, 1.5), 0.75)
				_main.vfx_pool.spawn_shockwave_ring(bpos_t, Color(0.28, 0.88, 1.0), 9.4, 0.7)
			_main.player.set_camera_framing_override(3.3, 12.2)
			_stage = 33
			_frame_wait = 18
		33:
			_save_shot("31_play_kaiju_tokyo_jihanki_rex.png")
			_main.community_event.cancel_event()
			_main.coop_boss.despawn_boss()
			# Shot 32: Towering 12.2m `CHRONO-BOX SOVEREIGN` Kaiju Boss Raid in London Soho Courtyard (FULL HEAD-TO-TOE!)
			_main.combat_overlay.reset_combat_state()
			_main.vfx_pool._process(10.0)
			_main.switch_active_city("london_soho")
			_main.apply_time_of_day("noon")
			_main.set_control_mode("trainer")
			_main.player.global_position = Vector3(-1.4, 0.05, 26.8)
			_main.player._facing_yaw = -3.06
			_main.player._cam_yaw = 0.08
			_main.player._cam_pitch = -0.01
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			_main.hud.set_rival_panel_visible(false)
			if _main.community_event != null and _main.coop_boss != null:
				_main.community_event.start_community_event("london_soho", true, false)
				_main.coop_boss.apply_local_hit(130, 60, "Acoustic", "Priya", "clock_core")
				_main.coop_boss.apply_local_hit(140, 75, "Kinetic", "Glendon", "clock_core")
				var bpos_l: Vector3 = _main.coop_boss.get_boss_world_position()
				_main.vfx_pool.spawn_acoustic_rings(bpos_l + Vector3(0.0, 6.7, 1.5), 6.2)
			_main.player.set_camera_framing_override(3.2, 12.0)
			_stage = 34
			_frame_wait = 18
		34:
			_save_shot("32_play_kaiju_london_chrono_box.png")
			_main.community_event.cancel_event()
			_main.coop_boss.despawn_boss()
			# Shot 33: Towering 12.2m `AMPSTACK-KAIJU` Kaiju Boss Raid in Seoul Hongdae Alley (FULL HEAD-TO-TOE!)
			_main.combat_overlay.reset_combat_state()
			_main.vfx_pool._process(10.0)
			_main.switch_active_city("seoul_hongdae")
			_main.apply_time_of_day("twilight")
			_main.set_control_mode("trainer")
			_main.player.global_position = Vector3(1.2, 0.05, 29.0)
			_main.player._facing_yaw = -3.08
			_main.player._cam_yaw = -0.06
			_main.player._cam_pitch = -0.01
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			_main.hud.set_rival_panel_visible(false)
			if _main.community_event != null and _main.coop_boss != null:
				_main.community_event.start_community_event("seoul_hongdae", true, false)
				_main.coop_boss.apply_local_hit(140, 70, "Electric", "Minjun", "subwoofer")
				_main.coop_boss.apply_local_hit(140, 70, "Acoustic", "Glendon", "subwoofer")
				var bpos_s: Vector3 = _main.coop_boss.get_boss_world_position()
				_main.vfx_pool.spawn_acoustic_rings(bpos_s + Vector3(0.0, 7.5, 1.5), 6.8)
				_main.vfx_pool.spawn_electric_arc(Vector3(1.0, 1.0, 26.2), bpos_s + Vector3(0.0, 5.5, 1.5), 0.75)
			_main.player.set_camera_framing_override(3.2, 12.0)
			_stage = 35
			_frame_wait = 18
		35:
			_save_shot("33_play_kaiju_seoul_ampstack.png")
			_main.community_event.cancel_event()
			_main.coop_boss.despawn_boss()
			print("All 34 Flagship Metal 4.0 screenshots captured successfully in: ", _out_dir)
			quit(0)
			return true
	return false


func _save_shot(filename: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		push_error("Failed to grab viewport image for " + filename)
		return
	if img.get_width() != 1280 or img.get_height() != 800:
		img.resize(1280, 800, Image.INTERPOLATE_LANCZOS)
	var full_path := _out_dir.path_join(filename)
	var err := img.save_png(full_path)
	if err == OK:
		print("Saved screenshot: ", full_path, " (%dx%d)" % [img.get_width(), img.get_height()])
	else:
		push_error("Failed to save PNG %s (err=%d)" % [full_path, err])
