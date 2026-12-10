extends SceneTree
## Live Metal 4.0 GPU Screenshot Capture Harness for SCANMON Phase 2 ("World-Class Look, Feel & Spectacle").
## Captures 4 flagship 1280x800 Metal 4.0 screenshots into outputs/visual-qa/:
##   07_floating_14city_world_disc.png
##   08_luminous_washington_sq_caustic_living.png
##   09_cosmic_twilight_global_city.png
##   10_coastal_caustic_water_singapore.png
##
## Run (WITHOUT --headless, real Metal 4.0 GPU) via:
## /opt/homebrew/bin/godot --rendering-driver metal --path client/godot-app --script ../../tools/visual-qa/capture_world_disc_screenshots.gd

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")

var _main: MainCtrlCls = null
var _cam: Camera3D = null
var _stage: int = 0
var _frame_wait: int = 0
var _out_dir: String = ""


func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path("res://../../outputs/visual-qa/rarity_evolution")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	DisplayServer.window_set_size(Vector2i(1280, 800))
	root.size = Vector2i(1280, 800)
	root.content_scale_size = Vector2i(1280, 800)

	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("capture_wave19_phase2: Failed to load res://scenes/main.tscn")
		quit(1)
		return

	_main = packed.instantiate() as MainCtrlCls
	root.add_child(_main)
	_main.set_process_unhandled_input(false)
	_main._sync_screen_flow_size()

	_cam = Camera3D.new()
	_cam.name = "Phase2ShowcaseCam"
	_cam.fov = 44.0
	_cam.far = 1600.0
	root.add_child(_cam)

	if not _main.golden_blueprints.is_empty():
		_main.golden_blueprints[0] = ProgressionStoreCls.apply_evolution_stage_to_blueprint(_main.golden_blueprints[0], 2)
		if _main.progression_store != null:
			var sid0: String = String((_main.golden_blueprints[0] as Dictionary).get("species_id", "")).to_lower()
			_main.progression_store.species_evolution_stages[sid0] = 2
	PortraitRendererCls.warm_portraits_for_blueprints(_main.golden_blueprints, 96)

	_stage = 1
	_frame_wait = 24


func _save_shot(filename: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		push_error("capture_wave19_phase2: null image for %s" % filename)
		return
	var full_path := _out_dir.path_join(filename)
	var err := img.save_png(full_path)
	if err != OK:
		push_error("capture_wave19_phase2: save failed %s (err=%d)" % [full_path, err])
	else:
		print("[CAPTURE PHASE2] Saved %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])


func _set_play_clean(show_hud: bool = true) -> void:
	_main.set_ui_screen("PLAY", false)
	if _main.hud != null:
		_main.hud.visible = show_hud
		_main.hud.set_touch_mode(false)
		_main.hud.hide_interact_prompt()
		if _main.hud._toast_strip != null:
			_main.hud._toast_strip.visible = false
	if _main.combat_overlay_layer != null:
		_main.combat_overlay_layer.visible = false
	if _main.mobile_touch_layer != null:
		_main.mobile_touch_layer.visible = false
	if _main.player != null:
		_main.player.set_controls_active(false)


func _aim_cam(pos: Vector3, target: Vector3, fov: float = 46.0) -> void:
	_cam.fov = fov
	_cam.position = pos
	_cam.look_at(target, Vector3.UP)
	_cam.current = true


func _process(delta: float) -> bool:
	if _frame_wait > 0:
		_frame_wait -= 1
		if _main != null and _main.living_detailer != null:
			_main.living_detailer.step_living_world(delta)
		return false

	match _stage:
		# ---------------------------------------------------------------------
		# SHOT 07: Floating 14-City Diorama World Disc Above Golden Cloud Sea!
		# ---------------------------------------------------------------------
		1:
			_main.set_ui_screen("MAP", false)
			_cam.current = false
			if _main.map_intro_screen != null:
				_main.map_intro_screen.set_atlas_preview_state(-28.0, "nyc_manhattan_lower", 2.6, true)
			_stage = 2
			_frame_wait = 16

		2:
			_save_shot("07_floating_14city_world_disc.png")
			if _main.map_intro_screen != null:
				_main.map_intro_screen.deactivate(true)
			# -----------------------------------------------------------------
			# SHOT 08: Luminous Upgraded Washington Square Park
			# (Caustic Fountain Water + Rainbow Mist + Dense Grass & Flowerbeds +
			#  Glowing Sun-Lanterns + Swooping Birds + Trainer Wind Scarf + Bottom-Center Dock!)
			# -----------------------------------------------------------------
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			_set_play_clean(true)
			if _main.player != null:
				_main.player.global_position = Vector3(6.6, 0.05, 9.8)
				_main.player._facing_yaw = -2.45
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.trainer_ctrl != null:
				# Trigger sprint wind-whip on the flowing scarf so secondary motion is crisp!
				for _si in range(18):
					_main.trainer_ctrl.step_trainer(0.03, Vector3(-4.8, 0.0, -5.2), -2.45, true)
			if _main.vfx_pool != null:
				_main.vfx_pool.spawn_wind_streak_ribbon(Vector3(7.4, 0.1, 10.6), Vector3(-0.7, 0.0, -0.7), Color("#F6FDFF"))
			if _main.hud != null:
				_main._sync_hud_squad_state()
				_main.hud.set_control_mode("trainer")
			# Frame slightly elevated so deep turquoise Voronoi caustics inside Washington Sq Fountain,
			# graceful spray arcs + rainbow mist, glowing Sun-Lanterns, Trainer wind-scarf, soaring birds,
			# clean granite plaza, AND lush flower-blanketed park lawns behind the curb all shine!
			_aim_cam(Vector3(12.2, 4.4, 16.6), Vector3(-0.4, 1.5, -3.2), 48.0)
			_stage = 3
			_frame_wait = 24

		3:
			_save_shot("08_luminous_washington_sq_caustic_living.png")
			# -----------------------------------------------------------------
			# SHOT 09: Cosmic Twilight Global City (Mexico City - Coyoacán & Jacarandas)
			# Starry Milky Way Nebula Sky + Warm Glowing Lanterns + Dense Multi-Hue Foliage + Birds!
			# -----------------------------------------------------------------
			_main.switch_active_city("mexico_city_coyoacan")
			_main.apply_time_of_day("twilight")
			_set_play_clean(true)
			if _main.player != null:
				_main.player.global_position = Vector3(2.8, 0.08, 13.5)
				_main.player._facing_yaw = -2.95
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.hud != null:
				_main._sync_hud_squad_state()
			# Low hero angle looking across glowing Sun-Lanterns, jacaranda flowerbeds, Kiosco & sweeping Milky Way sky!
			_aim_cam(Vector3(9.2, 2.5, 19.6), Vector3(-1.2, 5.2, -14.0), 50.0)
			_stage = 4
			_frame_wait = 22

		4:
			_save_shot("09_cosmic_twilight_global_city.png")
			# -----------------------------------------------------------------
			# SHOT 10: Sunlit Coastal Caustic Water Showcase (Singapore - Marina & Supertrees!)
			# Turquoise Voronoi Caustic Bay + Shoreline Foam + Puffy Cumulus Sky + Lush Tropical Greenery!
			# -----------------------------------------------------------------
			_main.switch_active_city("singapore_marina")
			_main.apply_time_of_day("noon")
			_set_play_clean(false)
			# Dramatic sunlit coastal perspective right across Marina Bay's crystal-turquoise Voronoi caustic water,
			# weathered teak boardwalk & white shoreline foam looking straight up the open central promenade to the Supertree Grove!
			_aim_cam(Vector3(1.5, 13.5, 96.0), Vector3(0.0, 2.2, 26.0), 50.0)
			_stage = 5
			_frame_wait = 20

		5:
			_save_shot("10_coastal_caustic_water_singapore.png")
			PortraitRendererCls.clear_all_portraits()
			quit(0)
			return true

	return false
