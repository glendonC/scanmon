extends SceneTree
## Live Metal 4.0 GPU Exhaustive 22-Shot Multi-Resolution Visual Verification Suite (SCANMON v7).
## Captures 1280x800 (16:10) AND 1720x720 (21.5:9 Ultrawide logical equivalent of 3440x1440!) into outputs/visual-qa/:
##   01_play_hud_lumi_1280x800.png
##   02_play_hud_lumi_ultrawide_1720x720.png
##   03_lumi_companion_hub_activities.png
##   04_lumi_thinking_orb_and_ghost_form.png
##   05_npc_dialogue_focus_pull_dof.png
##   06_world_atlas_rebuilt_1280x800.png
##   07_world_atlas_tokyo_focus.png
##   08_world_atlas_ultrawide_1720x720.png
##   09_local_tactical_map.png
##   10_kaiju_boss_raid_hud.png
##   11_combat_cel_vfx_clean_dock.png
##   12_social_fireteam_v7.png
##   13_studio_inspection_v7.png
##   14_scan_studio_lumi_thinking.png
##   15_emergence_halftone_v7.png
##   16_species_atlas_constellation_v7.png
##   17_photo_mode_v7.png
##   18_trainer_creator_v7.png
##   19_title_screen_ultrawide_1720x720.png
##   20_tokyo_shibuya_play_lumi.png
##   21_london_soho_play_lumi.png
##   22_seoul_hongdae_play_lumi.png
##
## Run (WITHOUT --headless, real Metal 4.0 GPU) via:
## /opt/homebrew/bin/godot --rendering-driver metal --path client/godot-app --script ../../tools/visual-qa/capture_ultrawide_verification.gd

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")

var _main: MainCtrlCls = null
var _cam: Camera3D = null
var _stage: int = 0
var _frame_wait: int = 0
var _out_dir: String = ""
var _portrait_wait_budget: int = 120


func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path("res://../../outputs/visual-qa/v7").simplify_path()
	DirAccess.make_dir_recursive_absolute(_out_dir)

	_set_resolution(Vector2i(1280, 800))

	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("capture_v7: Failed to load res://scenes/main.tscn")
		quit(1)
		return

	_main = packed.instantiate() as MainCtrlCls
	root.add_child(_main)
	_main.set_process_unhandled_input(false)
	_main._sync_screen_flow_size()

	_cam = Camera3D.new()
	_cam.name = "V7ShowcaseCam"
	_cam.fov = 46.0
	_cam.far = 1600.0
	root.add_child(_cam)

	PortraitRendererCls.warm_portraits_for_blueprints(_main.golden_blueprints, 96)
	var disc_list: Array = _main.inspection_screen._discovered_catalog if _main.inspection_screen != null else []
	if not disc_list.is_empty():
		PortraitRendererCls.warm_portraits_for_blueprints(disc_list, 96)

	_stage = 1
	_frame_wait = 16


func _set_resolution(sz: Vector2i) -> void:
	DisplayServer.window_set_size(sz)
	root.size = sz
	root.content_scale_size = sz
	if _main != null:
		_main._sync_screen_flow_size()
		if _main.hud != null and _main.hud.has_method("_sync_ultrawide_margins"):
			_main.hud._sync_ultrawide_margins()
		if _main.map_intro_screen != null and _main.map_intro_screen.has_method("_sync_ultrawide_map_layout"):
			_main.map_intro_screen._sync_ultrawide_map_layout()
		if _main.title_screen != null and _main.title_screen.has_method("_on_viewport_size_changed"):
			_main.title_screen._on_viewport_size_changed()


func _save_shot(filename: String) -> void:
	if _main != null and _main.map_intro_screen != null:
		print("[DIAG %s] ui=%s map_vis=%s map_act=%s hud_vis=%s cam=%s" % [
			filename,
			_main.current_ui_screen,
			str(_main.map_intro_screen.visible),
			str(_main.map_intro_screen._is_active),
			str(_main.hud.visible if _main.hud != null else false),
			str(root.get_camera_3d().name if root.get_camera_3d() != null else "null"),
		])
	var img := root.get_texture().get_image()
	if img == null:
		push_error("capture_v7: null image for %s" % filename)
		return
	var full_path := _out_dir.path_join(filename)
	var err := img.save_png(full_path)
	if err != OK:
		push_error("capture_v7: save failed %s (err=%d)" % [full_path, err])
	else:
		print("[CAPTURE V7] Saved %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])


func _aim_cam(pos: Vector3, target: Vector3, fov: float = 46.0) -> void:
	_cam.fov = fov
	_cam.position = pos
	_cam.look_at(target, Vector3.UP)
	_cam.current = true
	if _main != null and _main.combat_overlay != null:
		_main.combat_overlay.set_camera(_cam)
	if _main != null and _main.vfx_pool != null:
		_main.vfx_pool.set_camera(_cam)


func _build_demo_fireteam_peers() -> Array:
	var bps: Array = _main.golden_blueprints
	var bp0: Dictionary = bps[0] if bps.size() > 0 else {}
	var bp1: Dictionary = bps[1] if bps.size() > 1 else bp0
	var bp2: Dictionary = bps[2] if bps.size() > 2 else bp0
	return [
		{
			"player_id": "ply_host",
			"player_name": "GLENDON",
			"species_name": String(bp0.get("display_name", "Kilnmug")),
			"district": "Washington Square",
			"is_self": true,
			"is_host": true,
			"blueprint": bp0,
		},
		{
			"player_id": "ply_maya",
			"player_name": "MAYA",
			"species_name": String(bp1.get("display_name", "Voltcoil")),
			"district": "Washington Square",
			"is_self": false,
			"is_host": false,
			"blueprint": bp1,
		},
		{
			"player_id": "ply_ren",
			"player_name": "REN",
			"species_name": String(bp2.get("display_name", "Plushdamper")),
			"district": "Shibuya Crossing",
			"is_self": false,
			"is_host": false,
			"blueprint": bp2,
		},
	]


func _step_play_scene_briefly(steps: int = 8) -> void:
	for _i in range(steps):
		if _main.trainer_ctrl != null and _main.player != null:
			_main.trainer_ctrl.step_trainer(0.03, Vector3.ZERO, _main.player._facing_yaw, false)
		if _main.optical_companion_3d != null and _main.player != null:
			_main.optical_companion_3d.step_companion(0.05, _main.player.global_position, _main.player._facing_yaw)


func _get_maya_world_pos() -> Vector3:
	if _main != null and _main.npc_trainers != null and not _main.npc_trainers.trainers.is_empty():
		var tr0: Dictionary = _main.npc_trainers.trainers[0]
		return tr0.get("pos", Vector3(2.2, 0.05, -8.0)) as Vector3
	return Vector3(2.2, 0.05, -8.0)


func _process(delta: float) -> bool:
	if _stage == 1 and PortraitRendererCls.has_pending_bakes() and _portrait_wait_budget > 0:
		_portrait_wait_budget -= 1
		return false
	if _frame_wait > 0:
		_frame_wait -= 1
		if _main != null and _main.living_detailer != null:
			_main.living_detailer.step_living_world(delta)
		return false

	match _stage:
		# ---------------------------------------------------------------------
		# SHOT 01: Play HUD 1280x800 - Clean Combat Dock, Bottom-Right LUMI + Whisper,
		#          3D Shoulder Lumi + Pre-Interaction Leica Optical Focus Bracket on Maya!
		# ---------------------------------------------------------------------
		1:
			_set_resolution(Vector2i(1280, 800))
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			if _main.map_intro_screen != null:
				_main.map_intro_screen.deactivate(true)
			_main.set_ui_screen("PLAY", false)
			_main.set_companion_form("halftone_bust")
			if _main.combat_overlay != null:
				_main.combat_overlay.reset_combat_state()
			if _main.hud != null:
				_main.hud.visible = true
				_main.hud.set_touch_mode(false)
			if _main.combat_overlay_layer != null:
				_main.combat_overlay_layer.visible = true
			if _main.mobile_touch_layer != null:
				_main.mobile_touch_layer.visible = false

			var maya_p := _get_maya_world_pos()
			var ply_p := maya_p + Vector3(3.2, 0.0, 3.8)
			var face_to_maya: float = atan2(maya_p.x - ply_p.x, maya_p.z - ply_p.z)
			if _main.npc_trainers != null and _main.npc_trainers.has_method("set_trainer_dialogue_focus"):
				maya_p = _main.npc_trainers.set_trainer_dialogue_focus("trainer_maya", true, ply_p)
			if _main.player != null:
				_main.player.set_controls_active(false)
				_main.player.global_position = ply_p
				_main.player._facing_yaw = face_to_maya
				_main._relocate_trainer_and_squad(ply_p, face_to_maya)
			if _main.squad_ai != null:
				_main.squad_ai.set_deployed_count(1, ply_p, face_to_maya)
			if _main.optical_companion_3d != null:
				_main.optical_companion_3d.visible = true
				_main.optical_companion_3d.set_mood("curious")
				_main.optical_companion_3d.set_look_target(maya_p + Vector3(0.0, 1.35, 0.0), true)
			_step_play_scene_briefly(16)

			var back_dir := Vector3(-sin(face_to_maya), 0.0, -cos(face_to_maya))
			var right_dir := Vector3(cos(face_to_maya), 0.0, -sin(face_to_maya))
			_aim_cam(ply_p + back_dir * 4.8 + right_dir * 0.8 + Vector3(0.0, 2.25, 0.0), maya_p + Vector3(0.0, 1.15, 0.0), 48.0)

			# Exact Mirror's Edge Catalyst Crimson Diamond + [F] TALK · MAYA floating right above Maya!
			if _main.combat_overlay != null:
				_main.combat_overlay.set_interact_focus_target({
					"id": "trainer_maya",
					"world_pos": maya_p,
					"height_m": 1.68,
					"title": "TALK · MAYA",
					"subtitle": "QUEST · DUEL",
					"action_key": "F",
					"accent": Color("#D9141E"),
				})
				_main.combat_overlay.step_overlay(0.35)
			if _main.hud != null:
				_main.hud.set_compass_yaw(face_to_maya)
				_main.hud.hide_interact_prompt()
				_main.hud.show_companion_whisper(
					"Press [F] to focus & talk to Maya - or [TAB] for Ghost Nav Mode.",
					"TAB",
					"curious",
					12.0,
					"open_director"
				)
				_main.hud.set_companion_world_gaze(_cam.unproject_position(maya_p + Vector3(0.0, 1.35, 0.0)))
			_stage = 2
			_frame_wait = 10

		2:
			_save_shot("01_play_hud_lumi_1280x800.png")
			# SHOT 02: Same Live Play Scene in 21.5:9 ULTRAWIDE (1720x720 - exact 3440x1440 ratio!)
			_set_resolution(Vector2i(1720, 720))
			if _main.hud != null:
				_main.hud.clear_priority_banner("kaiju_raid")
				_main.hud.show_companion_whisper(
					"Press [TAB] anytime for Lumi Hub - or [M] World Atlas · [C] Scanner · [R] Party.",
					"TAB",
					"guide",
					12.0,
					"open_director"
				)
			_stage = 3
			_frame_wait = 10

		3:
			_save_shot("02_play_hud_lumi_ultrawide_1720x720.png")
			# SHOT 03: [TAB] Lumi Companion Command Hub (1280x800) - ALL Commands & Keycaps Visible!
			_set_resolution(Vector2i(1280, 800))
			if _main.combat_overlay != null:
				_main.combat_overlay.clear_interact_focus_target()
			if _main.hud != null:
				_main.hud.hide_interact_prompt()
				_main.hud.clear_companion_whisper()
			_main.set_companion_form("halftone_bust")
			_main.open_director("activities")
			_stage = 4
			_frame_wait = 10

		4:
			_save_shot("03_lumi_companion_hub_activities.png")
			# SHOT 04: Lumi Ghost Nav Mode - Plush Ghost Form + Kinetic Thinking Orb Preview!
			_main.set_companion_form("plush_ghost")
			_main.open_director("activities")
			if _main.director_overlay != null:
				_main.director_overlay._lumi_thinking_preview = true
				_main.director_overlay._refresh_shell_button_styles()
				_main.director_overlay._sync_lumi_commentary()
				var lw := _main.director_overlay.get_companion_widget()
				if lw != null:
					lw.set_mood("thinking")
					lw._morph_t = 1.0
					lw.queue_redraw()
			_stage = 5
			_frame_wait = 10

		5:
			_save_shot("04_lumi_thinking_orb_and_ghost_form.png")
			# SHOT 05: Talking to Maya with REAL 3D Portrait Focus Pull + Metal 4.0 DOF Bokeh!
			_main.close_director()
			_main.set_companion_form("halftone_bust")
			var maya_p2 := _get_maya_world_pos()
			var ply_p2 := maya_p2 + Vector3(1.9, 0.0, 2.3)
			if _main.npc_trainers != null and _main.npc_trainers.has_method("set_trainer_dialogue_focus"):
				maya_p2 = _main.npc_trainers.set_trainer_dialogue_focus("trainer_maya", true, ply_p2)
			var face2: float = atan2(maya_p2.x - ply_p2.x, maya_p2.z - ply_p2.z)
			if _main.player != null:
				_main.player.global_position = ply_p2
				_main.player._facing_yaw = face2
				_main._relocate_trainer_and_squad(ply_p2, face2)
				var pcam := _main.player.get_camera()
				if pcam != null:
					pcam.current = true
				_main.player.set_interaction_focus_instant_for_test(true, maya_p2, 1.48)
			if _main.hud != null:
				_main.hud.visible = false
			if _main.combat_overlay_layer != null:
				_main.combat_overlay_layer.visible = false
			if _main.npc_dialogue_overlay != null and _main.npc_trainers != null:
				var maya_info := _main.npc_trainers.get_trainer_dialogue_info("trainer_maya")
				var qinfo := _main.quest_store.get_quest_for_npc("trainer_maya") if _main.quest_store != null else {}
				_main.npc_dialogue_overlay.open_for_npc(maya_info, qinfo, false, false)
			_stage = 6
			_frame_wait = 12

		6:
			_save_shot("05_npc_dialogue_focus_pull_dof.png")
			# Exit focus pull cleanly!
			if _main.npc_dialogue_overlay != null:
				_main.npc_dialogue_overlay.close_dialogue()
			if _main.npc_trainers != null and _main.npc_trainers.has_method("set_trainer_dialogue_focus"):
				_main.npc_trainers.set_trainer_dialogue_focus("trainer_maya", false)
			if _main.player != null:
				_main.player.set_interaction_focus_instant_for_test(false)
			# SHOT 06: Rebuilt 3D Chrono-Astrolabe World Atlas (1280x800, NYC Focused)
			_main.set_ui_screen("MAP", false)
			if _main.map_intro_screen != null:
				_main.map_intro_screen.set_atlas_preview_state(-36.0, "nyc_manhattan_lower", 2.2, false)
				_main.map_intro_screen.select_continent_tab("North America", true)
				_main.map_intro_screen.focus_atlas_city("nyc_manhattan_lower", false)
				_main.map_intro_screen._atlas_yaw_rad = deg_to_rad(-36.0)
				_main.map_intro_screen._position_atlas_camera(true)
				_main.map_intro_screen._update_callout_projections()
			_stage = 7
			_frame_wait = 12

		7:
			_save_shot("06_world_atlas_rebuilt_1280x800.png")
			# SHOT 07: World Atlas - Asia Tab + Tokyo Shibuya Focused!
			if _main.map_intro_screen != null:
				_main.map_intro_screen.select_continent_tab("Asia", true)
				_main.map_intro_screen.focus_atlas_city("tokyo_shibuya", false)
				_main.map_intro_screen._atlas_yaw_rad = _main.map_intro_screen._atlas_target_yaw_rad
				_main.map_intro_screen._position_atlas_camera(true)
				_main.map_intro_screen._update_callout_projections()
			_stage = 8
			_frame_wait = 10

		8:
			_save_shot("07_world_atlas_tokyo_focus.png")
			# SHOT 08: World Atlas - 21.5:9 ULTRAWIDE (1720x720)!
			_set_resolution(Vector2i(1720, 720))
			if _main.map_intro_screen != null:
				_main.map_intro_screen.select_continent_tab("North America", true)
				_main.map_intro_screen.focus_atlas_city("nyc_manhattan_lower", false)
				_main.map_intro_screen._atlas_yaw_rad = deg_to_rad(-34.0)
				_main.map_intro_screen._position_atlas_camera(true)
				_main.map_intro_screen._update_callout_projections()
			_stage = 9
			_frame_wait = 10

		9:
			_save_shot("08_world_atlas_ultrawide_1720x720.png")
			# SHOT 09: Local 3D Tactical Map (1280x800) with Wash Sq Fountain Selected
			_set_resolution(Vector2i(1280, 800))
			if _main.map_intro_screen != null:
				_main.map_intro_screen.set_preview_state(480.0, -38.0, 1.4)
				_main.map_intro_screen.select_pin("wsp_fountain")
			_stage = 10
			_frame_wait = 10

		10:
			_save_shot("09_local_tactical_map.png")
			# SHOT 10: Kaiju Boss Raid HUD + 12m Boiler Hydrant Boss + Lumi in ALERT state!
			_main.set_ui_screen("PLAY", false)
			_main.apply_time_of_day("sunset")
			if _main.hud != null:
				_main.hud.visible = true
				_main.hud.set_touch_mode(false)
			if _main.combat_overlay_layer != null:
				_main.combat_overlay_layer.visible = true
			if _main.coop_boss != null:
				_main.coop_boss.spawn_boss_for_city("nyc_manhattan_lower", true)
			var boss_pos: Vector3 = _main.coop_boss.get_boss_world_position() if _main.coop_boss != null else Vector3(0.0, 0.0, -4.0)
			var raid_ply := boss_pos + Vector3(7.2, 0.05, 11.4)
			var raid_yaw: float = atan2(boss_pos.x - raid_ply.x, boss_pos.z - raid_ply.z)
			if _main.player != null:
				_main.player.global_position = raid_ply
				_main.player._facing_yaw = raid_yaw
				_main._relocate_trainer_and_squad(raid_ply, raid_yaw)
			if _main.squad_ai != null:
				_main.squad_ai.set_deployed_count(3, raid_ply, raid_yaw)
			if _main.hud != null:
				_main.hud.set_companion_mood("alert")
				_main.hud.show_companion_whisper("Kaiju weakpoint exposed - press [J] or [E] Team Up!", "E", "alert", 10.0, "")
			if _main.optical_companion_3d != null:
				_main.optical_companion_3d.visible = true
				_main.optical_companion_3d.set_mood("alert")
			_step_play_scene_briefly(10)
			_aim_cam(raid_ply + Vector3(3.4, 3.8, 7.2), boss_pos + Vector3(0.0, 4.2, 0.0), 52.0)
			_stage = 11
			_frame_wait = 12

		11:
			_save_shot("10_kaiju_boss_raid_hud.png")
			# Clean up boss & raid alert banner before Combat shot
			if _main.coop_boss != null and _main.coop_boss.is_boss_active():
				_main.coop_boss.despawn_boss()
			if _main.hud != null:
				_main.hud.clear_priority_banner("kaiju_raid")
				_main.hud.clear_companion_whisper()
			# SHOT 11: 3v3 Combat with Cel-Cutout VFX + Clean Cohesive Action Dock + Lumi COMBAT state
			_main.apply_time_of_day("noon")
			if _main.player != null:
				_main.player.global_position = Vector3(4.5, 0.05, 8.6)
				_main.player._facing_yaw = -2.2
				_main._relocate_trainer_and_squad(_main.player.global_position, -2.2)
			if _main.squad_ai != null:
				_main.squad_ai.set_deployed_count(3, Vector3(4.5, 0.05, 8.6), -2.2)
			if _main.rival != null:
				_main.rival.global_position = Vector3(11.4, 0.05, 3.4)
				_main.rival.set_peaceful_habitat_mode(false)
			if _main.hud != null:
				_main.hud.set_rival_panel_visible(true)
				_main.hud.set_companion_mood("combat")
			_step_play_scene_briefly(8)
			_aim_cam(Vector3(1.2, 3.8, 16.2), Vector3(8.0, 1.0, 5.4), 48.0)
			if _main.vfx_pool != null:
				_main.vfx_pool.spawn_channel_ability_vfx("Thermal", Vector3(6.8, 0.7, 7.2), Vector3(11.4, 0.9, 3.4), 3.0)
				_main.vfx_pool.spawn_channel_ability_vfx("Electric", Vector3(8.5, 0.9, 6.2), Vector3(11.4, 0.8, 3.4), 2.8)
			if _main.combat_overlay != null:
				_main.combat_overlay.spawn_damage_popup(Vector3(11.4, 1.9, 3.4), 214, "reaction", "STEAM SHATTER!")
				_main.combat_overlay.register_combo_hit(214.0, 92.0, "THERMAL BREAK")
				_main.combat_overlay.set_combatant_markers(_main._collect_combatant_markers(), _main.player.global_position)
				_main.combat_overlay.step_overlay(0.06)
			_stage = 12
			_frame_wait = 8

		12:
			_save_shot("11_combat_cel_vfx_clean_dock.png")
			# SHOT 12: Social / Fireteam Screen inside Lumi Hub
			if _main.rival != null:
				_main.rival.set_peaceful_habitat_mode(true)
			if _main.combat_overlay != null:
				_main.combat_overlay.reset_combat_state()
			_main.open_director("social")
			var ft_panel := _main.director_overlay.get_fireteam_panel()
			if ft_panel != null:
				ft_panel.set_connection_state(true, "CONNECTED · 3 SCOUTS IN PARTY", "NYC1")
				ft_panel.set_room_peers(_build_demo_fireteam_peers())
			_stage = 13
			_frame_wait = 10

		13:
			_save_shot("12_social_fireteam_v7.png")
			# SHOT 13: Studio Inspection (3D Anatomy + Untruncated DEX + FadedScroll)
			_main.close_director()
			_main.set_ui_screen("INSPECT", false)
			if _main.inspection_screen != null:
				_main.inspection_screen.show_specimen(0, false)
			_stage = 14
			_frame_wait = 14

		14:
			_save_shot("13_studio_inspection_v7.png")
			# SHOT 14: Desktop Optical Scan Studio with Live Mini-Lumi in Spiky THINKING ORB State!
			_main.set_ui_screen("SCAN", false)
			if _main.scan_screen != null:
				_main.scan_screen.select_preset(0)
				_main.scan_screen.set_status_message("Analyzing optical frame with Scanmon Vision…")
				if _main.scan_screen._scan_lumi != null:
					_main.scan_screen._scan_lumi.set_mood("thinking")
					_main.scan_screen._scan_lumi._morph_t = 1.0
					_main.scan_screen._scan_lumi.queue_redraw()
			_stage = 15
			_frame_wait = 12

		15:
			_save_shot("14_scan_studio_lumi_thinking.png")
			# SHOT 15: Emergence Halftone Screen
			if _main.emergence_screen != null and not _main.golden_blueprints.is_empty():
				_main.emergence_screen.start_emergence(_main.golden_blueprints[0], true)
			_main.set_ui_screen("EMERGENCE", false)
			_stage = 16
			_frame_wait = 12

		16:
			_save_shot("15_emergence_halftone_v7.png")
			# SHOT 16: Species Atlas Constellation (verifying 0 overlapping mystery labels!)
			_main.set_ui_screen("PLAY", false)
			_main.open_species_tree()
			_stage = 17
			_frame_wait = 12

		17:
			_save_shot("16_species_atlas_constellation_v7.png")
			# SHOT 17: Leica Photo Mode Overlay on unified sharp ScanmonDS chrome!
			if _main.species_tree_overlay != null:
				_main.species_tree_overlay.close_atlas()
			_aim_cam(Vector3(3.0, 2.4, 14.5), Vector3(7.0, 1.0, 8.6), 46.0)
			_main._set_photo_mode_active(true)
			_stage = 18
			_frame_wait = 10

		18:
			_save_shot("17_photo_mode_v7.png")
			# SHOT 18: Trainer Creator Screen
			_main._set_photo_mode_active(false)
			_main.open_trainer_creator()
			_stage = 19
			_frame_wait = 12

		19:
			_save_shot("18_trainer_creator_v7.png")
			# SHOT 19: Title Screen in 21.5:9 ULTRAWIDE (1720x720)!
			_set_resolution(Vector2i(1720, 720))
			_main.set_ui_screen("TITLE", false)
			_aim_cam(Vector3(3.8, 3.2, 16.0), Vector3(1.5, 2.2, -16.0), 46.0)
			_stage = 20
			_frame_wait = 10

		20:
			_save_shot("19_title_screen_ultrawide_1720x720.png")
			# SHOT 20: Live Tokyo Shibuya with Lumi (1280x800)
			_set_resolution(Vector2i(1280, 800))
			_main.switch_active_city("tokyo_shibuya")
			_main.apply_time_of_day("sunset")
			_main.set_ui_screen("PLAY", false)
			_main.set_companion_form("star_charm")
			if _main.hud != null:
				_main.hud.visible = true
				_main.hud.set_touch_mode(false)
				_main.hud.show_companion_whisper("Welcome to Shibuya! Look for Jihanki Rex & neon curiosity props.", "TAB", "excited", 10.0, "open_director")
			if _main.player != null:
				_main.player.global_position = Vector3(2.0, 0.05, 8.0)
				_main.player._facing_yaw = PI
				_main._relocate_trainer_and_squad(_main.player.global_position, PI)
			if _main.optical_companion_3d != null:
				_main.optical_companion_3d.visible = true
				_main.optical_companion_3d.set_mood("excited")
			_step_play_scene_briefly(12)
			_aim_cam(Vector3(6.2, 3.0, 14.5), Vector3(0.0, 2.0, -4.0), 50.0)
			_stage = 21
			_frame_wait = 12

		21:
			_save_shot("20_tokyo_shibuya_play_lumi.png")
			# SHOT 21: Live London Soho (Twilight/Rain) with Vinyl Mech Lumi!
			_main.switch_active_city("london_soho")
			_main.apply_time_of_day("twilight")
			_main.set_companion_form("vinyl_mech")
			if _main.hud != null:
				_main.hud.show_companion_whisper("Soho rain boosts Electric chains - press [M] for World Atlas.", "M", "calm", 10.0, "open_map")
			if _main.player != null:
				_main.player.global_position = Vector3(2.0, 0.12, 9.0)
				_main.player._facing_yaw = PI
				_main._relocate_trainer_and_squad(_main.player.global_position, PI)
			if _main.optical_companion_3d != null:
				_main.optical_companion_3d.visible = true
				_main.optical_companion_3d.set_mood("calm")
			_step_play_scene_briefly(12)
			_aim_cam(Vector3(6.2, 3.0, 15.2), Vector3(0.0, 1.8, -3.5), 50.0)
			_stage = 22
			_frame_wait = 12

		22:
			_save_shot("21_london_soho_play_lumi.png")
			# SHOT 22: Live Seoul Hongdae with Clover Sprite Lumi!
			_main.switch_active_city("seoul_hongdae")
			_main.apply_time_of_day("sunset")
			_main.set_companion_form("clover_sprite")
			if _main.hud != null:
				_main.hud.show_companion_whisper("Hongdae busker stage is humming - press [TAB] for Nav Mode.", "TAB", "proud", 10.0, "open_director")
			if _main.player != null:
				_main.player.global_position = Vector3(2.0, 0.12, 9.0)
				_main.player._facing_yaw = PI
				_main._relocate_trainer_and_squad(_main.player.global_position, PI)
			if _main.optical_companion_3d != null:
				_main.optical_companion_3d.visible = true
				_main.optical_companion_3d.set_mood("proud")
			_step_play_scene_briefly(12)
			_aim_cam(Vector3(6.2, 3.0, 15.2), Vector3(0.0, 1.8, -3.5), 50.0)
			_stage = 23
			_frame_wait = 12

		23:
			_save_shot("22_seoul_hongdae_play_lumi.png")
			print("[CAPTURE V7] COMPLETE - 22 Metal 4.0 screenshots written to %s" % _out_dir)
			quit(0)
			return true

	return false
