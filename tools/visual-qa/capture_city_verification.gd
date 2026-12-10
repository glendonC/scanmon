extends SceneTree
## Live Metal 4.0 GPU 1280x800 Visual Verification Suite for SCANMON.
## Captures 6 crisp 1280x800 Metal 4.0 screenshots into outputs/visual-qa/:
##   01_combat_cel_vfx_and_ally_indicators.png
##   02_desktop_optical_scan_studio.png
##   02b_scan_studio_photo_crop.png
##   03_studio_anatomy_kilnmug_and_faded_scroll.png
##   03b_species_tree_faded_scroll.png
##   04_nyc_play_preserved_fidelity.png
##
## Run (WITHOUT --headless, real Metal 4.0 GPU) via:
## /opt/homebrew/bin/godot --rendering-driver metal --path client/godot-app --script ../../tools/visual-qa/capture_city_verification.gd

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")

var _main: MainCtrlCls = null
var _cam: Camera3D = null
var _stage: int = 0
var _frame_wait: int = 0
var _out_dir: String = ""
var _sample_photo_path: String = ""
var _portrait_wait_budget: int = 90


func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path("res://../../outputs/visual-qa/v5").simplify_path()
	DirAccess.make_dir_recursive_absolute(_out_dir)

	DisplayServer.window_set_size(Vector2i(1280, 800))
	root.size = Vector2i(1280, 800)
	root.content_scale_size = Vector2i(1280, 800)

	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("capture_v5: Failed to load res://scenes/main.tscn")
		quit(1)
		return

	_main = packed.instantiate() as MainCtrlCls
	root.add_child(_main)
	_main.set_process_unhandled_input(false)
	_main._sync_screen_flow_size()

	_cam = Camera3D.new()
	_cam.name = "V5ShowcaseCam"
	_cam.fov = 46.0
	_cam.far = 1600.0
	root.add_child(_cam)

	# Keep Kilnmug at Stage 1 base form for crisp Studio Anatomy verification on canonical vessel/handle/feet,
	# while warming portraits for the whole roster!
	PortraitRendererCls.warm_portraits_for_blueprints(_main.golden_blueprints, 96)

	# Prepare a clean sample terracotta mug photo on disk to verify Photo Drop / Crop Reticle mode in Scan Studio
	_sample_photo_path = ProjectSettings.globalize_path("user://v5_sample_mug.png")
	if _main.platform_bridge != null and _main.platform_bridge.has_method("_build_synthetic_784_card_image"):
		var s_img: Image = _main.platform_bridge._build_synthetic_784_card_image()
		if s_img != null:
			var save_err := s_img.save_png(_sample_photo_path)
			print("[CAPTURE V5] Sample mug photo saved -> %s (err=%d)" % [_sample_photo_path, save_err])

	# Warm portraits for all discovered species too so Species Tree Grid has crisp 3D portraits!
	var disc_list: Array = _main.inspection_screen._discovered_catalog if _main.inspection_screen != null else []
	if not disc_list.is_empty():
		PortraitRendererCls.warm_portraits_for_blueprints(disc_list, 96)

	_stage = 1
	_frame_wait = 16


func _save_shot(filename: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		push_error("capture_v5: null image for %s" % filename)
		return
	var full_path := _out_dir.path_join(filename)
	var err := img.save_png(full_path)
	if err != OK:
		push_error("capture_v5: save failed %s (err=%d)" % [full_path, err])
	else:
		print("[CAPTURE V5] Saved %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])


func _aim_cam(pos: Vector3, target: Vector3, fov: float = 46.0) -> void:
	_cam.fov = fov
	_cam.position = pos
	_cam.look_at(target, Vector3.UP)
	_cam.current = true
	if _main != null and _main.combat_overlay != null:
		_main.combat_overlay.set_camera(_cam)
	if _main != null and _main.vfx_pool != null:
		_main.vfx_pool.set_camera(_cam)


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
		# SHOT 01: Combat with @goodgood3d Cel-Cutout VFX + Unmistakable Ally / Enemy / Wild Indicators!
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
				_main.hud.hide_interact_prompt()
				if _main.hud._toast_strip != null:
					_main.hud._toast_strip.visible = false
			if _main.combat_overlay_layer != null:
				_main.combat_overlay_layer.visible = true
			if _main.mobile_touch_layer != null:
				_main.mobile_touch_layer.visible = false
			if _main.player != null:
				_main.player.set_controls_active(false)
				_main.player.global_position = Vector3(-3.8, 0.05, 11.4)
				_main.player._facing_yaw = 1.65
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			# Start live 3v3 Trainer Duel against Maya's squad cleanly on the open south-east granite plaza!
			if _main.trainer_duel != null and _main.npc_trainers != null:
				_main.trainer_duel.start_squad_duel("trainer_maya", _main.npc_trainers, 3, [], Vector3(2.8, 0.05, 9.6))
			# Place Wild Voltcoil cleanly on the far right edge so all 3 faction colors read simultaneously!
			if _main.rival != null and is_instance_valid(_main.rival):
				_main.rival.visible = true
				_main.rival.global_position = Vector3(7.6, 0.05, 12.2)
			if _main.hud != null:
				_main._sync_hud_squad_state()
				_main.hud.set_control_mode("trainer")
			_aim_cam(Vector3(0.4, 5.4, 18.8), Vector3(0.6, 0.85, 8.6), 46.0)
			_stage = 2
			_frame_wait = 6

		2:
			# Lock clean showcase combat formation on open granite plaza (outside fountain basin!) right before capture!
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
				# Fire crisp Jade/Gold [E] Team-Up energy arcs from Trainer chest to all 3 Allies!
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
			# Bring Wild Voltcoil cleanly into right-foreground frame so Ally Jade + Enemy Coral + Wild Amber all shine!
			if _main.rival != null and is_instance_valid(_main.rival):
				_main.rival.visible = true
				_main.rival.global_position = Vector3(6.8, 0.05, 11.4)
			if _main.vfx_pool != null:
				# 1. Thermal cel-cutout burst on Enemy 1 (Razor Ink Crown + Vermilion Swirl + Crisp Ground Shadow!)
				_main.vfx_pool.spawn_cel_elemental_burst("Thermal", Vector3(2.4, 0.08, 8.2), 2.15, 0.46)
				# 2. Electric cel-cutout burst on Enemy 2 + stepped ink-rimmed lightning ribbon from Ally 2!
				_main.vfx_pool.spawn_cel_elemental_burst("Electric", Vector3(4.6, 0.08, 9.8), 2.05, 0.44)
				_main.vfx_pool.spawn_electric_arc(Vector3(-1.5, 0.85, 9.6), Vector3(4.4, 0.85, 9.8), 0.45)
				# 3. Trainer HUSS! punch impact burst right ahead of Trainer!
				_main.vfx_pool.spawn_trainer_huss_shockwave(Vector3(-2.5, 1.0, 10.9), Vector3(0.95, 0.0, -0.30).normalized(), 3)
				# Step into peak crisp cutout phase (t ~ 0.14s)
				for _vi in range(7):
					_main.vfx_pool._process(0.02)
			# Sync overhead combatant markers & force crisp HUD portrait redraw
			if _main.hud != null:
				_main._sync_hud_squad_state()
			if _main.combat_overlay != null:
				_main.combat_overlay.set_camera(_cam)
				_main.combat_overlay.set_combatant_markers(_main._collect_combatant_markers(), _cam.global_position)
				_main.combat_overlay.step_overlay(0.016)
			_stage = 3
			_frame_wait = 1

		3:
			_save_shot("01_combat_cel_vfx_and_ally_indicators.png")
			# End duel cleanly before transitioning to UI screens
			if _main.trainer_duel != null and _main.trainer_duel.is_duel_active():
				_main.trainer_duel.cancel_duel()
			# -----------------------------------------------------------------
			# SHOT 02: Rebuilt Leica/Halide Desktop Optical Scan Studio (3D Preview + QR Phone Companion!)
			# -----------------------------------------------------------------
			_cam.current = false
			_main.set_ui_screen("SCAN", false)
			if _main.scan_screen != null:
				_main.scan_screen.clear_imported_photo()
				_main.scan_screen.select_preset(0)
				_main.scan_screen.set_companion_link("http://192.168.1.42:8787", "NYC1", "")
			_stage = 4
			_frame_wait = 16

		4:
			_save_shot("02_desktop_optical_scan_studio.png")
			# -----------------------------------------------------------------
			# SHOT 02b: Desktop Scan Studio with Staged Real Photo in 1:1 Optical Crop Reticle!
			# -----------------------------------------------------------------
			if _main.scan_screen != null:
				if not FileAccess.file_exists(_sample_photo_path) and _main.platform_bridge != null:
					var s_img2: Image = _main.platform_bridge._build_synthetic_784_card_image()
					if s_img2 != null:
						s_img2.save_png(_sample_photo_path)
				_main.scan_screen.load_photo_from_path(_sample_photo_path)
			_stage = 5
			_frame_wait = 10

		5:
			_save_shot("02b_scan_studio_photo_crop.png")
			if _main.scan_screen != null:
				_main.scan_screen.clear_imported_photo()
			# -----------------------------------------------------------------
			# SHOT 03: Studio InspectionScreen on Kilnmug - 3D Mesh-Anchored Anatomy Callouts + DEX FadedScrollContainer!
			# -----------------------------------------------------------------
			_main.set_ui_screen("INSPECT", false)
			if _main.inspection_screen != null:
				_main.inspection_screen.show_specimen(0, false)
				_main.inspection_screen.set_tab("DEX")
				_main.inspection_screen.set_anatomy_overlay_enabled(true)
			_stage = 6
			_frame_wait = 20

		6:
			# Scroll Studio DEX list mid-way so top & bottom FadedScrollContainer alpha fades are visibly verified!
			if _main.inspection_screen != null:
				var dex_scroll = _main.inspection_screen.find_child("DrawerTabScroll", true, false)
				if dex_scroll != null and dex_scroll.has_method("get_scroll_container"):
					var dsc: ScrollContainer = dex_scroll.get_scroll_container()
					if dsc != null:
						dsc.scroll_vertical = 135
					if dex_scroll.has_method("_update_fade"):
						dex_scroll._update_fade()
			_stage = 60
			_frame_wait = 4

		60:
			_save_shot("03_studio_anatomy_kilnmug_and_faded_scroll.png")
			# -----------------------------------------------------------------
			# SHOT 03b: Species Tree Overlay in GRID Mode - All 3D Portraits + FadedScrollContainer!
			# -----------------------------------------------------------------
			_main.open_species_tree()
			if _main.species_tree_overlay != null:
				_main.species_tree_overlay.set_view_mode("grid")
			_stage = 7
			_frame_wait = 10

		7:
			_save_shot("03b_species_tree_faded_scroll.png")
			if _main.species_tree_overlay != null and _main.species_tree_overlay.is_open():
				_main.species_tree_overlay.close_atlas()
			# -----------------------------------------------------------------
			# SHOT 04: Sunlit Washington Square Park - Preserved 100% Visual Fidelity + Ally Ground Rings!
			# -----------------------------------------------------------------
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			_main.set_ui_screen("PLAY", false)
			if _main.combat_overlay != null:
				_main.combat_overlay.reset_combat_state()
			if _main.hud != null:
				_main.hud.visible = true
				_main.hud.set_touch_mode(false)
				_main.hud.hide_interact_prompt()
				if _main.hud._toast_strip != null:
					_main.hud._toast_strip.visible = false
			if _main.combat_overlay_layer != null:
				_main.combat_overlay_layer.visible = true
			if _main.mobile_touch_layer != null:
				_main.mobile_touch_layer.visible = false
			if _main.player != null:
				_main.player.set_controls_active(false)
				_main.player.global_position = Vector3(6.6, 0.05, 9.8)
				_main.player._facing_yaw = -2.45
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.squad_ai != null:
				_main.squad_ai.set_deployed_count(3, Vector3(6.6, 0.05, 9.8), -2.45)
			if _main.trainer_ctrl != null:
				for _si in range(16):
					_main.trainer_ctrl.step_trainer(0.03, Vector3(-4.5, 0.0, -4.8), -2.45, true)
			if _main.hud != null:
				_main._sync_hud_squad_state()
				_main.hud.set_control_mode("trainer")
			_aim_cam(Vector3(12.2, 4.4, 16.6), Vector3(-0.4, 1.5, -3.2), 48.0)
			if _main.combat_overlay != null:
				_main.combat_overlay.set_camera(_cam)
				_main.combat_overlay.set_combatant_markers(_main._collect_combatant_markers(), _cam.global_position)
			_stage = 8
			_frame_wait = 18

		8:
			_save_shot("04_nyc_play_preserved_fidelity.png")
			# Clean up temp sample mug file
			if not _sample_photo_path.is_empty() and FileAccess.file_exists(_sample_photo_path):
				DirAccess.remove_absolute(_sample_photo_path)
			PortraitRendererCls.clear_all_portraits()
			quit(0)
			return true

	return false
