extends SceneTree
## Live Metal 4.0 GPU 1280x800 Visual Verification Suite for SCANMON v6 Redesign.
## Captures 10 crisp 1280x800 Metal 4.0 screenshots into outputs/visual-qa/:
##   01_play_hud_compass_waypoint_banner.png
##   02_director_activities.png
##   03_social_fireteam.png
##   04_combat_cel_vfx_factions.png
##   05_studio_inspection_anatomy.png
##   06_scan_studio_qr_companion.png
##   07_species_atlas_v6.png
##   08_npc_dialogue_v6.png
##   09_trainer_creator_v6.png
##   10_title_screen_v6.png
##
## Run (WITHOUT --headless, real Metal 4.0 GPU) via:
## /opt/homebrew/bin/godot --rendering-driver metal --path client/godot-app --script ../../tools/visual-qa/capture_gameplay_verification.gd

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")

var _main: MainCtrlCls = null
var _cam: Camera3D = null
var _stage: int = 0
var _frame_wait: int = 0
var _out_dir: String = ""
var _portrait_wait_budget: int = 110


func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path("res://../../outputs/visual-qa/v6").simplify_path()
	DirAccess.make_dir_recursive_absolute(_out_dir)

	DisplayServer.window_set_size(Vector2i(1280, 800))
	root.size = Vector2i(1280, 800)
	root.content_scale_size = Vector2i(1280, 800)

	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("capture_v6: Failed to load res://scenes/main.tscn")
		quit(1)
		return

	_main = packed.instantiate() as MainCtrlCls
	root.add_child(_main)
	_main.set_process_unhandled_input(false)
	_main._sync_screen_flow_size()

	_cam = Camera3D.new()
	_cam.name = "V6ShowcaseCam"
	_cam.fov = 46.0
	_cam.far = 1600.0
	root.add_child(_cam)

	# Warm 3D portraits for the full roster + discovered species
	PortraitRendererCls.warm_portraits_for_blueprints(_main.golden_blueprints, 96)
	var disc_list: Array = _main.inspection_screen._discovered_catalog if _main.inspection_screen != null else []
	if not disc_list.is_empty():
		PortraitRendererCls.warm_portraits_for_blueprints(disc_list, 96)

	_stage = 1
	_frame_wait = 16


func _save_shot(filename: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		push_error("capture_v6: null image for %s" % filename)
		return
	var full_path := _out_dir.path_join(filename)
	var err := img.save_png(full_path)
	if err != OK:
		push_error("capture_v6: save failed %s (err=%d)" % [full_path, err])
	else:
		print("[CAPTURE V6] Saved %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])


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
		# SHOT 01: Clean v6 Play HUD - 0 top-right icon squares, Compass + Tracked Waypoint + Tier 1/2/3 Notifications!
		# ---------------------------------------------------------------------
		1:
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			_main.set_ui_screen("PLAY", false)
			if _main.combat_overlay != null:
				_main.combat_overlay.reset_combat_state()
			if _main.hud != null:
				_main.hud.visible = true
				_main.hud.set_touch_mode(false)
			if _main.combat_overlay_layer != null:
				_main.combat_overlay_layer.visible = true
			if _main.mobile_touch_layer != null:
				_main.mobile_touch_layer.visible = false
			if _main.player != null:
				_main.player.set_controls_active(false)
				_main.player.global_position = Vector3(6.6, 0.05, 11.2)
				_main.player._facing_yaw = -2.45
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.squad_ai != null:
				_main.squad_ai.set_deployed_count(3, Vector3(6.6, 0.05, 11.2), -2.45)
			if _main.trainer_ctrl != null:
				for _si in range(12):
					_main.trainer_ctrl.step_trainer(0.03, Vector3(-4.0, 0.0, -4.5), -2.45, true)
			_aim_cam(Vector3(11.8, 4.3, 17.8), Vector3(-0.6, 1.8, -3.5), 48.0)

			# Activate Tracked Objective Waypoint (Kaiju Raid at Washington Square Fountain) + Tier 1/2/3 Notifications!
			var wp := {
				"id": "raid_nyc_boiler",
				"title": "BOILER HYDRANT KAIJU",
				"mode_kind": "raid",
				"world_pos": Vector3(-1.2, 2.8, -1.8),
			}
			_main.set_tracked_waypoint(wp)
			if _main.hud != null:
				_main._sync_hud_squad_state()
				_main.hud.set_control_mode("trainer")
				_main.hud.set_room_peer_count(3, "NYC1")
				_main.hud.set_tracked_objective("BOILER HYDRANT KAIJU", "raid", -12.0, 48.0, true)
				_main.hud.show_priority_banner(
					"raid_alert_demo",
					"raid",
					"KAIJU ANOMALY DETECTED - BOILER HYDRANT",
					"CO-OP WORLD BOSS · WASHINGTON SQUARE FOUNTAIN · +150 XP",
					"G",
					"TRACK",
					"Y",
					"DEPLOY",
					30.0
				)
				_main.hud.show_toast("+45 XP  ·  Discovered Kilnmug Habitat", 15.0)
			if _main.combat_overlay != null:
				_main.combat_overlay.set_camera(_cam)
				_main.combat_overlay.set_tracked_waypoint(wp, _cam.global_position)
				_main.combat_overlay.set_combatant_markers(_main._collect_combatant_markers(), _cam.global_position)
				_main.combat_overlay.step_overlay(0.016)
			_stage = 15
			_frame_wait = 13

		15:
			# Display Tier-3 bottom-center [F] contextual interact chip on final pre-capture frame
			if _main.hud != null:
				_main.hud.show_interact_prompt("[F] Talk to Maya · Shutterhop")
			_stage = 2
			_frame_wait = 1

		2:
			_save_shot("01_play_hud_compass_waypoint_banner.png")
			# -----------------------------------------------------------------
			# SHOT 02: Unified [TAB] Director - ACTIVITIES Tab (Cities, Battle Courts, Kaiju Raids, Live PvP, Quests)
			# -----------------------------------------------------------------
			if _main.hud != null:
				_main.hud.clear_priority_banner()
				_main.hud.hide_interact_prompt()
				if _main.hud._toast_strip != null:
					_main.hud._toast_strip.visible = false
			_main.open_director("activities")
			_stage = 3
			_frame_wait = 12

		3:
			_save_shot("02_director_activities.png")
			# -----------------------------------------------------------------
			# SHOT 03: [TAB] Director - SOCIAL / FIRETEAM Tab (Rebuilt Shared Room: NYC1, QR Invite, 3 Fireteam Cards, Collapsed Advanced Network)
			# -----------------------------------------------------------------
			_main.open_director("social")
			if _main.director_overlay != null:
				var ft = _main.director_overlay.get_fireteam_panel()
				if ft != null:
					ft.set_advanced_drawer_open(false)
					ft.set_connection_state(true, "FIRETEAM ONLINE · 3 SCOUTS IN NYC1", "NYC1", "ws://192.168.1.42:8787")
					ft.set_room_peers(_build_demo_fireteam_peers())
			_stage = 4
			_frame_wait = 14

		4:
			_save_shot("03_social_fireteam.png")
			_main.close_director()
			_main.clear_tracked_waypoint()
			# -----------------------------------------------------------------
			# SHOT 04: Combat with @goodgood3d Cel-Cutout VFX + Ally Jade / Enemy Coral / Wild Amber + Clean v6 Play HUD
			# -----------------------------------------------------------------
			_main.set_ui_screen("PLAY", false)
			if _main.combat_overlay != null:
				_main.combat_overlay.reset_combat_state()
			if _main.hud != null:
				_main.hud.visible = true
				_main.hud.set_touch_mode(false)
				_main.hud.hide_interact_prompt()
				_main.hud.clear_priority_banner()
				_main.hud.set_tracked_objective("", "court", 0.0, 0.0, false)
				if _main.hud._toast_strip != null:
					_main.hud._toast_strip.visible = false
			if _main.player != null:
				_main.player.set_controls_active(false)
				_main.player.global_position = Vector3(-3.8, 0.05, 11.4)
				_main.player._facing_yaw = 1.65
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.trainer_duel != null and _main.npc_trainers != null:
				_main.trainer_duel.start_squad_duel("trainer_maya", _main.npc_trainers, 3, [], Vector3(2.8, 0.05, 9.6))
			if _main.rival != null and is_instance_valid(_main.rival):
				_main.rival.visible = true
				_main.rival.global_position = Vector3(6.8, 0.05, 11.4)
			_aim_cam(Vector3(0.4, 5.4, 18.8), Vector3(0.6, 0.85, 8.6), 46.0)
			_stage = 5
			_frame_wait = 6

		5:
			if _main.combat_overlay != null:
				_main.combat_overlay.reset_combat_state()
			if _main.squad_ai != null:
				_main.squad_ai.set_deployed_count(3, Vector3(-3.8, 0.05, 11.4), 1.65)
				var ally_positions := [
					Vector3(-4.2, 0.05, 8.4),
					Vector3(-1.8, 0.05, 9.6),
					Vector3(-2.6, 0.05, 12.2),
				]
				for i in range(mini(3, _main.squad_ai._units.size())):
					var u = _main.squad_ai._units[i]
					u.world_pos = ally_positions[i]
					u.facing_yaw = 1.55
					_main.squad_ai._sync_unit_transform(u)
				_main.squad_ai.trigger_team_up_arcs(Vector3(-3.8, 0.05, 11.4), Color("#39D99B"))
			if _main.trainer_duel != null and _main.trainer_duel.is_duel_active():
				_main.trainer_duel._arena_center = Vector3(3.4, 0.05, 9.8)
				var enemy_positions := [
					Vector3(2.6, 0.05, 8.2),
					Vector3(4.8, 0.05, 9.8),
					Vector3(3.6, 0.05, 12.2),
				]
				for j in range(mini(3, _main.trainer_duel.opponent_squad.size())):
					var em: Dictionary = _main.trainer_duel.opponent_squad[j]
					em["pos"] = enemy_positions[j]
					em["home_pos"] = enemy_positions[j]
					em["anchor_pos"] = enemy_positions[j]
					var enode: Node3D = em.get("node", null)
					if enode != null and is_instance_valid(enode):
						enode.visible = true
						enode.global_position = enemy_positions[j]
						enode.rotation.y = -1.55
					if j == 0:
						em["coherence"] = int(float(em["coherence_max"]) * 0.62)
						em["poise"] = int(float(em["poise_max"]) * 0.35)
					elif j == 1:
						em["coherence"] = int(float(em["coherence_max"]) * 0.44)
						em["poise"] = 0
						em["is_staggered"] = true
					elif j == 2:
						em["coherence"] = int(float(em["coherence_max"]) * 0.85)
				if _main.trainer_duel.has_method("_sync_all_member_anchors"):
					_main.trainer_duel._sync_all_member_anchors()
			if _main.vfx_pool != null:
				_main.vfx_pool.spawn_cel_elemental_burst("Thermal", Vector3(2.4, 0.08, 8.2), 2.15, 0.46)
				_main.vfx_pool.spawn_cel_elemental_burst("Electric", Vector3(4.6, 0.08, 9.8), 2.05, 0.44)
				_main.vfx_pool.spawn_electric_arc(Vector3(-1.5, 0.85, 9.6), Vector3(4.4, 0.85, 9.8), 0.45)
				_main.vfx_pool.spawn_trainer_huss_shockwave(Vector3(-2.5, 1.0, 10.9), Vector3(0.95, 0.0, -0.30).normalized(), 3)
				for _vi in range(7):
					_main.vfx_pool._process(0.02)
			if _main.hud != null:
				_main._sync_hud_squad_state()
			if _main.combat_overlay != null:
				_main.combat_overlay.set_camera(_cam)
				_main.combat_overlay.set_combatant_markers(_main._collect_combatant_markers(), _cam.global_position)
				_main.combat_overlay.step_overlay(0.016)
			_stage = 6
			_frame_wait = 2

		6:
			_save_shot("04_combat_cel_vfx_factions.png")
			if _main.trainer_duel != null and _main.trainer_duel.is_duel_active():
				_main.trainer_duel.cancel_duel()
			# -----------------------------------------------------------------
			# SHOT 05: Studio Inspection - 3D Anatomy + FadedScrollContainer + Untruncated Single-Column DEX
			# -----------------------------------------------------------------
			_cam.current = false
			_main.set_ui_screen("INSPECT", false)
			if _main.inspection_screen != null:
				_main.inspection_screen.show_specimen(0, false)
				_main.inspection_screen.set_tab("DEX")
				_main.inspection_screen.set_anatomy_overlay_enabled(true)
			_stage = 7
			_frame_wait = 18

		7:
			if _main.inspection_screen != null:
				var dex_scroll = _main.inspection_screen.find_child("DexGridFadedScroll", true, false)
				if dex_scroll != null and dex_scroll.has_method("get_scroll_container"):
					var dsc: ScrollContainer = dex_scroll.get_scroll_container()
					if dsc != null:
						dsc.scroll_vertical = 110
					if dex_scroll.has_method("_update_fade"):
						dex_scroll._update_fade()
			_stage = 8
			_frame_wait = 4

		8:
			_save_shot("05_studio_inspection_anatomy.png")
			# -----------------------------------------------------------------
			# SHOT 06: Desktop Optical Scan Studio + Shared ScanmonDS.QRCodeView Phone Companion
			# -----------------------------------------------------------------
			_main.set_ui_screen("SCAN", false)
			if _main.scan_screen != null:
				_main.scan_screen.clear_imported_photo()
				_main.scan_screen.select_preset(0)
				_main.scan_screen.set_companion_link("http://192.168.1.42:8787", "NYC1", "")
			_stage = 9
			_frame_wait = 14

		9:
			_save_shot("06_scan_studio_qr_companion.png")
			# -----------------------------------------------------------------
			# SHOT 07: Species Atlas on Unified v6 Design System
			# -----------------------------------------------------------------
			_main.open_species_tree()
			if _main.species_tree_overlay != null:
				_main.species_tree_overlay.set_view_mode("canvas")
			_stage = 10
			_frame_wait = 12

		10:
			_save_shot("07_species_atlas_v6.png")
			if _main.species_tree_overlay != null and _main.species_tree_overlay.is_open():
				_main.species_tree_overlay.close_atlas()
			# -----------------------------------------------------------------
			# SHOT 08: NPC Dialogue Overlay (v6 Straight Architectural Plate & Catalyst Rows, Clean Uncluttered Background)
			# -----------------------------------------------------------------
			_main.set_ui_screen("PLAY", false)
			_main.clear_tracked_waypoint()
			if _main.hud != null:
				_main.hud.visible = false
			if _main.combat_overlay_layer != null:
				_main.combat_overlay_layer.visible = false
			_aim_cam(Vector3(9.6, 3.2, 13.8), Vector3(4.2, 1.4, 7.6), 44.0)
			if _main.npc_dialogue_overlay != null:
				var q_info: Dictionary = {}
				if _main.quest_store != null:
					var ql := _main.quest_store.get_quests_for_city("nyc_manhattan_lower")
					if not ql.is_empty():
						q_info = ql[0]
				_main.npc_dialogue_overlay.open_for_npc(
					{
						"trainer_id": "trainer_maya",
						"trainer_name": "Maya",
						"species_id": "species_shutterhop",
						"species_name": "Shutterhop",
						"squad_size": 3,
					},
					q_info,
					false,
					false
				)
			_stage = 11
			_frame_wait = 10

		11:
			_save_shot("08_npc_dialogue_v6.png")
			if _main.npc_dialogue_overlay != null and _main.npc_dialogue_overlay.is_open():
				_main.npc_dialogue_overlay.close_dialogue()
			# -----------------------------------------------------------------
			# SHOT 09: Trainer Creator Studio on Unified v6 Design System
			# -----------------------------------------------------------------
			_cam.current = false
			_main.open_trainer_creator()
			_stage = 12
			_frame_wait = 16

		12:
			_save_shot("09_trainer_creator_v6.png")
			# -----------------------------------------------------------------
			# SHOT 10: Live 3D Title Screen on Unified v6 Design System (Clear combat arcs first!)
			# -----------------------------------------------------------------
			if _main.squad_ai != null:
				for u in _main.squad_ai._units:
					u.deploy_arc_timer = 0.0
					if u.deploy_arc != null and is_instance_valid(u.deploy_arc):
						u.deploy_arc.visible = false
			_main.set_ui_screen("TITLE", false)
			_stage = 13
			_frame_wait = 16

		13:
			_save_shot("10_title_screen_v6.png")
			PortraitRendererCls.clear_all_portraits()
			quit(0)
			return true

	return false
