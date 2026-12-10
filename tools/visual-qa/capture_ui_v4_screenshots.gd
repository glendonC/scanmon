extends SceneTree
## Live Metal 4.0 GPU Screenshot Capture Harness for SCANMON UI Design System v4 Audit.
##
## Captures both 1280x800 desktop AND 1206x556 iPhone 17 Pro screenshots covering EVERY UI screen:
##   Desktop (1280x800):
##     godot --path client/godot-app --script res://tools/capture_ui_v4_screenshots.gd -- --mode=desktop
##   iPhone 17 Pro (1206x556):
##     godot --path client/godot-app --script res://tools/capture_ui_v4_screenshots.gd -- --mode=iphone

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

var _main: MainCtrlCls = null
var _mode: String = "desktop"
var _target_size: Vector2i = Vector2i(1280, 800)
var _out_dir: String = ""
var _stage: int = 0
var _frame_wait: int = 0
var _shutterhop_idx: int = -1


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--mode=iphone" or arg == "iphone":
			_mode = "iphone"
		elif arg == "--mode=desktop" or arg == "desktop":
			_mode = "desktop"

	_target_size = Vector2i(1206, 556) if _mode == "iphone" else Vector2i(1280, 800)
	_out_dir = ProjectSettings.globalize_path("res://../../outputs/visual-qa/ui_v4")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	DisplayServer.window_set_size(_target_size)
	root.size = _target_size
	root.content_scale_size = _target_size

	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("capture_ui_v4_screenshots: Failed to load res://scenes/main.tscn")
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

	if _mode == "desktop":
		return _step_desktop()
	return _step_iphone()


func _prep_common() -> void:
	if _main.progression_store != null:
		_main.progression_store.save_path = ""
		_main.progression_store.reset_to_defaults(false)
	var discovered := UIKit.load_discovered_species()
	for bp in discovered:
		if String(bp.get("species_id", "")) == "species_shutterhop" and _shutterhop_idx < 0:
			_shutterhop_idx = _main.add_scanned_specimen(bp, false)
	if _main.vfx_pool != null:
		_main.vfx_pool._process(10.0)
	if _main.rival != null:
		_main.rival.global_position = Vector3(-28.0, 0.05, -24.0)


func _step_desktop() -> bool:
	match _stage:
		1:
			_prep_common()
			# 01: Title Screen
			_main.set_control_mode("trainer")
			_main.player.switch_to_specimen(0)
			_main.player.global_position = Vector3(6.0, 0.05, -13.0)
			_main.player._facing_yaw = 0.25
			_main.player._cam_yaw = -2.85
			_main.player._cam_pitch = -0.14
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			_main.set_ui_screen("TITLE", false)
			_stage = 2
			_frame_wait = 14
		2:
			_save_shot("01_desktop_title.png")
			# 02: Calm Play HUD (Washington Square, Trainer + 3 Squad)
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			_main.set_ui_screen("PLAY", false)
			_main.set_control_mode("trainer")
			_main.player.global_position = Vector3(4.2, 0.05, 12.6)
			_main.player._facing_yaw = -3.00
			_main.player._cam_yaw = 0.14
			_main.player._cam_pitch = -0.13
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			_main.hud.set_rival_panel_visible(false)
			_main.hud.set_district_label("WASHINGTON SQUARE · NYC")
			_main.hud.hide_interact_prompt()
			_main.combat_overlay.reset_combat_state()
			if _main.rival != null:
				_main.rival.global_position = Vector3(-42.0, 0.05, -34.0)
			_stage = 3
			_frame_wait = 16
		3:
			_main.hud.show_toast("", 0.01)
			_save_shot("02_desktop_play_hud.png")
			# 03: Combat HUD + Side Feed + Damage Numbers + Combo Card + Rival Bar
			_main.set_control_mode("synchro")
			_main.player.switch_to_specimen(0)
			var hyd_node := _main.chunk_loader.world_props.get("wsp_plaza_standpipe_hydrant", null) as WorldPropCls
			var hyd_pos := hyd_node.global_position if hyd_node != null else Vector3(15.2, 0.0, -12.8)
			_main.player.global_position = hyd_pos + Vector3(-2.1, 0.05, 4.4)
			_main.player._facing_yaw = -2.85
			_main.player._cam_yaw = -0.18
			_main.player._cam_pitch = -0.22
			if _main.rival != null:
				_main.rival.global_position = hyd_pos + Vector3(2.8, 0.05, -1.8)
				_main.player.set_lock_on_target(_main.rival)
				_main.hud.set_rival_panel_visible(true)
			_stage = 4
			_frame_wait = 14
		4:
			var hyd_node2 := _main.chunk_loader.world_props.get("wsp_plaza_standpipe_hydrant", null) as WorldPropCls
			var hyd_pos2 := hyd_node2.global_position if hyd_node2 != null else Vector3(15.2, 0.0, -12.8)
			_main._on_player_ability_dispatched(hyd_pos2, Vector3.FORWARD, "Kinetic", 2900, 4.0, 2.6, "Rim Bash")
			_main.sim_tick += 40
			_main._on_player_ability_dispatched(hyd_pos2, Vector3.FORWARD, "Electric", 3600, 6.5, 3.8, "Arc Lance")
			if _main.rival != null:
				_main.rival.apply_dag_hit(4000, 6000, Vector3.ZERO, "Electric", ["Wet", "Electrified"], Color(0.35, 0.88, 1.0))
				_main.combat_overlay.spawn_damage_popup(_main.rival.global_position + Vector3(0.0, 1.35, 0.0), 48, "counter", "COUNTER SHATTER")
				_main.combat_overlay.spawn_damage_popup(hyd_pos2 + Vector3(-0.4, 1.5, 0.0), 0, "reaction", "ARC CHAIN x2")
				for _h in range(6):
					_main.combat_overlay.register_combo_hit(24.0, 35.0, "COHERENCE BREAK")
			_stage = 5
			_frame_wait = 5
		5:
			_save_shot("03_desktop_combat.png")
			_main.player.set_lock_on_target(null)
			_main.combat_overlay.reset_combat_state()
			_main.hud.set_rival_panel_visible(false)
			# 04: 3D Map - Local District Overview (clean icon pins, zero permanent text boxes)
			_main.set_ui_screen("MAP", false)
			_main.map_intro_screen.set_map_mode("local")
			_main.map_intro_screen.select_pin("")
			_main.map_intro_screen.set_preview_state(320.0, -114.0)
			_stage = 6
			_frame_wait = 16
		6:
			_save_shot("04_desktop_map_local.png")
			# 05: 3D Map - Selected Pin (ONE focused bottom-left detail card + FAST TRAVEL)
			_main.map_intro_screen.select_pin("wsp_fountain")
			_stage = 7
			_frame_wait = 8
		7:
			_save_shot("05_desktop_map_pin_selected.png")
			# 06: 3D Map - World Atlas (5 Continents, clean left drawer, zero duplicate controls)
			_main.map_intro_screen.set_map_mode("atlas")
			_main.map_intro_screen.select_continent_tab("Asia", true)
			_stage = 8
			_frame_wait = 8
		8:
			_save_shot("06_desktop_map_world_atlas.png")
			_main.map_intro_screen.set_map_mode("local")
			# 07: Studio Inspection - Summary
			_main.set_ui_screen("INSPECT", false)
			_main.inspection_screen.show_specimen(0, false)
			_main.inspection_screen.set_tab("SUMMARY")
			_main.inspection_screen.set_anatomy_overlay_enabled(false)
			_main.inspection_screen.set_studio_showcase_preview_state("idle")
			_main.inspection_screen.set_studio_orbit(0.88, -0.14)
			_stage = 9
			_frame_wait = 16
		9:
			_save_shot("07_desktop_studio_summary.png")
			# 08: Studio Inspection - Moves
			_main.inspection_screen.show_specimen(1, false)
			_main.inspection_screen.set_tab("MOVES")
			_main.inspection_screen.set_moves_view_mode(false)
			_main.inspection_screen.set_studio_orbit(0.72, -0.12)
			_main.inspection_screen.set_studio_showcase_preview_state("special", 1)
			_stage = 10
			_frame_wait = 14
		10:
			_save_shot("08_desktop_studio_moves.png")
			_main.inspection_screen.set_studio_showcase_preview_state("idle")
			# 09: Studio Inspection - Evolution Graph
			_main.inspection_screen.show_specimen(0, false)
			_main.inspection_screen.set_tab("MOVES")
			_main.inspection_screen.set_moves_view_mode(true)
			_main.inspection_screen.set_studio_orbit(0.84, -0.10)
			if _main.inspection_screen.get_constellation() != null:
				_main.inspection_screen.get_constellation().select_node(4, false)
			_stage = 11
			_frame_wait = 14
		11:
			_save_shot("09_desktop_studio_evolution.png")
			# 10: Scan Screen
			_main.set_ui_screen("SCAN", false)
			_main.scan_screen.select_preset(0)
			_stage = 12
			_frame_wait = 12
		12:
			_save_shot("10_desktop_scan.png")
			# 11: Emergence Screen
			_main.emergence_screen.set_preview_state(_main.golden_blueprints[0], 0.56, 1.62)
			_main.set_ui_screen("EMERGENCE", false)
			_stage = 13
			_frame_wait = 12
		13:
			_save_shot("11_desktop_emergence.png")
			# 12: Trainer Creator Studio
			_main.set_control_mode("trainer")
			_main.open_trainer_creator()
			if _main.trainer_creator_screen != null:
				_main.trainer_creator_screen.select_hair("waves")
				_main.trainer_creator_screen.select_outfit("parka")
				_main.trainer_creator_screen.select_colorway("soho_terracotta")
				_main.trainer_creator_screen.select_scanner_finish("leica_silver")
				_main.trainer_creator_screen.set_callsign("GLENDON")
				_main.trainer_creator_screen.set_studio_orbit(0.38, -0.08)
			_stage = 14
			_frame_wait = 16
		14:
			_save_shot("12_desktop_trainer_creator.png")
			# 13: NPC Dialogue Overlay
			_main.set_ui_screen("PLAY", false)
			_main.set_control_mode("trainer")
			var maya_info: Dictionary = _main.npc_trainers.get_trainer_dialogue_info("trainer_maya") if _main.npc_trainers != null else {}
			var maya_pos: Vector3 = maya_info.get("position", Vector3(13.0, 0.0, -28.0)) as Vector3
			_main.player.global_position = maya_pos + Vector3(0.0, 0.05, 4.6)
			var to_maya := maya_pos - _main.player.global_position
			_main.player._facing_yaw = atan2(to_maya.x, to_maya.z)
			_main.player._cam_yaw = atan2(-to_maya.x, -to_maya.z) + 0.14
			_main.player._cam_pitch = -0.10
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.npc_dialogue_overlay != null and _main.npc_trainers != null:
				var maya_q: Dictionary = _main.quest_store.get_quest_for_npc("trainer_maya") if _main.quest_store != null else {}
				_main.hud.visible = false
				_main.combat_overlay_layer.visible = false
				_main.npc_dialogue_overlay.open_for_npc(maya_info, maya_q, false, false)
			_stage = 15
			_frame_wait = 14
		15:
			_save_shot("13_desktop_npc_dialogue.png")
			if _main.npc_dialogue_overlay != null:
				_main.npc_dialogue_overlay.close_dialogue()
			_main.hud.visible = true
			_main.combat_overlay_layer.visible = true
			# 14: Room Lobby Modal
			_main.open_room_lobby()
			if _main.room_lobby_overlay != null:
				_main.room_lobby_overlay.set_connection_state(true, "LIVE · ROOM NYC1 · 3 RAIDERS", "NYC1", "ws://192.168.1.42:8000")
				_main.room_lobby_overlay.set_room_peers([
					{"player_name": "Glendon", "species_name": "Kilnmug", "dominant_material": "ceramic_mineral", "is_first_discovery": false, "is_self": true, "ping_ms": 4, "status": "HOST"},
					{"player_name": "Maya (iPhone)", "species_name": "Shutterhop", "dominant_material": "metal_alloy", "is_first_discovery": true, "is_self": false, "ping_ms": 11, "status": "LIVE"},
					{"player_name": "Kenji (Web)", "species_name": "Percolark", "dominant_material": "metal_alloy", "is_first_discovery": true, "is_self": false, "ping_ms": 16, "status": "LIVE"},
				])
			_stage = 16
			_frame_wait = 12
		16:
			_save_shot("14_desktop_room_lobby.png")
			if _main.room_lobby_overlay != null:
				_main.room_lobby_overlay.close_overlay()
			# 15: Photo Mode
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
			_stage = 17
			_frame_wait = 14
		17:
			_save_shot("15_desktop_photo_mode.png")
			_main._set_photo_mode_active(false)
			print("[CAPTURE V4 DESKTOP] All 15 desktop screenshots saved to: ", _out_dir)
			quit(0)
			return true
	return false


func _step_iphone() -> bool:
	match _stage:
		1:
			_prep_common()
			# 16: iPhone Title Screen
			_main.set_control_mode("trainer")
			_main.player.switch_to_specimen(0)
			_main.player.global_position = Vector3(6.0, 0.05, -13.0)
			_main.player._facing_yaw = 0.25
			_main.player._cam_yaw = -2.85
			_main.player._cam_pitch = -0.14
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			_main.set_ui_screen("TITLE", false)
			_stage = 2
			_frame_wait = 14
		2:
			_save_shot("16_iphone_title.png")
			# 17: iPhone Play HUD + Touch Controls
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("sunset")
			_main.set_ui_screen("PLAY", false)
			_main.set_control_mode("trainer")
			_main.player.global_position = Vector3(4.2, 0.05, 12.6)
			_main.player._facing_yaw = -3.00
			_main.player._cam_yaw = 0.14
			_main.player._cam_pitch = -0.13
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			_main.hud.set_rival_panel_visible(false)
			_main.hud.set_desktop_hints_visible(false)
			_main.combat_overlay.reset_combat_state()
			if _main.rival != null:
				_main.rival.global_position = Vector3(-42.0, 0.05, -34.0)
			if _main.mobile_touch_controls != null:
				_main.mobile_touch_controls.set_force_visible(true)
			_stage = 3
			_frame_wait = 16
		3:
			if _main.mobile_touch_controls != null:
				_main.mobile_touch_controls.set_interact_action("TALK · MAYA & SHUTTERHOP")
			_main.hud.show_toast("", 0.01)
			_save_shot("17_iphone_play_touch.png")
			if _main.mobile_touch_controls != null:
				_main.mobile_touch_controls.set_force_visible(false)
				_main.mobile_touch_controls.set_interact_action("")
			# 18: iPhone 3D Map - Selected Pin
			_main.apply_time_of_day("noon")
			_main.set_ui_screen("MAP", false)
			_main.map_intro_screen.set_map_mode("local")
			_main.map_intro_screen.set_preview_state(320.0, -114.0)
			_main.map_intro_screen.select_pin("wsp_fountain")
			_stage = 4
			_frame_wait = 14
		4:
			_save_shot("18_iphone_map_pin.png")
			# 19: iPhone 3D Map - World Atlas
			_main.map_intro_screen.set_map_mode("atlas")
			_main.map_intro_screen.select_continent_tab("Asia", true)
			_stage = 5
			_frame_wait = 8
		5:
			_save_shot("19_iphone_map_atlas.png")
			_main.map_intro_screen.set_map_mode("local")
			# 20: iPhone NPC Dialogue
			_main.set_ui_screen("PLAY", false)
			var maya_info: Dictionary = _main.npc_trainers.get_trainer_dialogue_info("trainer_maya") if _main.npc_trainers != null else {}
			var maya_pos: Vector3 = maya_info.get("position", Vector3(13.0, 0.0, -28.0)) as Vector3
			_main.player.global_position = maya_pos + Vector3(0.0, 0.05, 4.6)
			var to_maya := maya_pos - _main.player.global_position
			_main.player._facing_yaw = atan2(to_maya.x, to_maya.z)
			_main.player._cam_yaw = atan2(-to_maya.x, -to_maya.z) + 0.14
			_main.player._cam_pitch = -0.10
			_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.npc_dialogue_overlay != null and _main.npc_trainers != null:
				var maya_q: Dictionary = _main.quest_store.get_quest_for_npc("trainer_maya") if _main.quest_store != null else {}
				_main.hud.visible = false
				_main.combat_overlay_layer.visible = false
				_main.npc_dialogue_overlay.open_for_npc(maya_info, maya_q, false, false)
			_stage = 6
			_frame_wait = 12
		6:
			_save_shot("20_iphone_npc_dialogue.png")
			if _main.npc_dialogue_overlay != null:
				_main.npc_dialogue_overlay.close_dialogue()
			_main.hud.visible = true
			_main.combat_overlay_layer.visible = true
			# 21: iPhone Trainer Creator
			_main.open_trainer_creator()
			if _main.trainer_creator_screen != null:
				_main.trainer_creator_screen.select_hair("waves")
				_main.trainer_creator_screen.select_outfit("parka")
				_main.trainer_creator_screen.select_colorway("soho_terracotta")
				_main.trainer_creator_screen.set_callsign("GLENDON")
				_main.trainer_creator_screen.set_studio_orbit(0.38, -0.08)
			_stage = 7
			_frame_wait = 14
		7:
			_save_shot("21_iphone_trainer_creator.png")
			# 22: iPhone Studio Inspection
			_main.set_ui_screen("INSPECT", false)
			_main.inspection_screen.show_specimen(0, false)
			_main.inspection_screen.set_tab("SUMMARY")
			_main.inspection_screen.set_anatomy_overlay_enabled(false)
			_main.inspection_screen.set_studio_orbit(0.88, -0.14)
			_stage = 8
			_frame_wait = 14
		8:
			_save_shot("22_iphone_studio_summary.png")
			# 23: iPhone Room Lobby
			_main.set_ui_screen("PLAY", false)
			_main.open_room_lobby()
			if _main.room_lobby_overlay != null:
				_main.room_lobby_overlay.set_connection_state(true, "LIVE · ROOM NYC1 · 2 PLAYERS", "NYC1", "ws://192.168.1.42:8000")
				_main.room_lobby_overlay.set_room_peers([
					{"player_name": "Glendon", "species_name": "Kilnmug", "dominant_material": "ceramic_mineral", "is_first_discovery": false, "is_self": true, "ping_ms": 4, "status": "HOST"},
					{"player_name": "Maya (iPhone)", "species_name": "Shutterhop", "dominant_material": "metal_alloy", "is_first_discovery": true, "is_self": false, "ping_ms": 11, "status": "LIVE"},
				])
			_stage = 9
			_frame_wait = 12
		9:
			_save_shot("23_iphone_room_lobby.png")
			if _main.room_lobby_overlay != null:
				_main.room_lobby_overlay.close_overlay()
			# 24: iPhone Photo Mode
			_main.apply_time_of_day("sunset")
			_main._set_photo_mode_active(true)
			if _main.photo_mode_ctrl != null:
				_main.photo_mode_ctrl.set_film_look("golden_400")
				_main.photo_mode_ctrl.set_grid_visible(true)
			_stage = 10
			_frame_wait = 12
		10:
			_save_shot("24_iphone_photo_mode.png")
			_main._set_photo_mode_active(false)
			# 25: iPhone Scan Screen (verify compact 1206x556 right deck!)
			_main.set_ui_screen("SCAN", false)
			_main.scan_screen.select_preset(0)
			_stage = 11
			_frame_wait = 10
		11:
			_save_shot("25_iphone_scan.png")
			# 26: iPhone Emergence Screen (verify responsive halftone card inside 556px height!)
			_main.emergence_screen.set_preview_state(_main.golden_blueprints[0], 0.56, 1.62)
			_main.set_ui_screen("EMERGENCE", false)
			_stage = 12
			_frame_wait = 10
		12:
			_save_shot("26_iphone_emergence.png")
			print("[CAPTURE V4 IPHONE] All 11 iPhone 17 Pro screenshots saved to: ", _out_dir)
			quit(0)
			return true
	return false


func _save_shot(filename: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		push_error("capture_ui_v4_screenshots: null viewport image for " + filename)
		return
	if img.get_width() != _target_size.x or img.get_height() != _target_size.y:
		img.resize(_target_size.x, _target_size.y, Image.INTERPOLATE_LANCZOS)
	var full_path := _out_dir.path_join(filename)
	var err := img.save_png(full_path)
	if err == OK:
		print("[CAPTURE V4] Saved ", full_path, " (%dx%d)" % [img.get_width(), img.get_height()])
	else:
		push_error("capture_ui_v4_screenshots: Failed to save PNG %s (err=%d)" % [full_path, err])
