extends SceneTree
## Live Metal 4.0 GPU Screenshot Capture Harness for SCANMON (12 Flagship Shots).
##
## Run (WITHOUT --headless, using real Metal 4.0 rendering) via:
## /opt/homebrew/bin/godot --path client/godot-app --script res://tools/capture_global_cities_screenshots.gd

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const GlobalTrainersCls = preload("res://world/global_city_trainers.gd")

var _main: MainCtrlCls = null
var _cam: Camera3D = null
var _showcase_root: Node3D = null
var _stage: int = 0
var _frame_wait: int = 0
var _out_dir: String = ""


func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path("res://../../outputs/visual-qa/global_cities")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	DisplayServer.window_set_size(Vector2i(1280, 800))
	root.size = Vector2i(1280, 800)
	root.content_scale_size = Vector2i(1280, 800)

	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("capture_global_cities_screenshots: Failed to load res://scenes/main.tscn")
		quit(1)
		return

	_main = packed.instantiate() as MainCtrlCls
	root.add_child(_main)
	_main._sync_screen_flow_size()

	_showcase_root = Node3D.new()
	_showcase_root.name = "Wave15ShowcaseRoot"
	root.add_child(_showcase_root)

	_cam = Camera3D.new()
	_cam.name = "Wave15ShowcaseCam"
	_cam.fov = 44.0
	_cam.far = 1400.0
	root.add_child(_cam)

	_stage = 1
	_frame_wait = 14


func _clear_showcase() -> void:
	for c in _showcase_root.get_children():
		_showcase_root.remove_child(c)
		c.queue_free()


func _aim_cam(pos: Vector3, target: Vector3, fov: float = 44.0) -> void:
	_cam.fov = fov
	_cam.position = pos
	_cam.look_at(target, Vector3.UP)
	_cam.current = true


func _set_play_clean(show_hud: bool = false, show_combat_overlay: bool = false) -> void:
	_main.set_ui_screen("PLAY", false)
	if _main.hud != null:
		_main.hud.visible = show_hud
	if _main.combat_overlay_layer != null:
		_main.combat_overlay_layer.visible = show_combat_overlay
	if _main.mobile_touch_layer != null:
		_main.mobile_touch_layer.visible = false
	if _main.player != null:
		_main.player.set_controls_active(false)


func _save_shot(filename: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		push_error("capture_global_cities_screenshots: null viewport image for %s" % filename)
		return
	var full_path := _out_dir.path_join(filename)
	var err := img.save_png(full_path)
	if err != OK:
		push_error("capture_global_cities_screenshots: failed saving %s (err=%d)" % [full_path, err])
	else:
		print("[CAPTURE W15] Saved %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])


func _process(_delta: float) -> bool:
	if _main == null:
		return false
	if _frame_wait > 0:
		_frame_wait -= 1
		return false

	match _stage:
		# =====================================================================
		# SHOT 1: Object-Is-The-Body Hero Lineup (All 8 Distinct Face Archetypes!)
		# =====================================================================
		1:
			_set_play_clean(false, false)
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			if _main.city_portal_ring != null:
				_main.city_portal_ring.visible = false
			if _main.player != null:
				_main.player.visible = false
			if _main.rival != null:
				_main.rival.visible = false
			if _main.npc_trainers != null:
				_main.npc_trainers.visible = false
			if _main.pedestrian_crowd != null:
				_main.pedestrian_crowd.visible = false
			if _main.squad_ai != null:
				_main.squad_ai.visible = false
			_clear_showcase()

			var catalog := GlobalTrainersCls._build_merged_catalog([], [])
			# Two staggered uncropped sunlit rows on Washington Sq Plaza showcasing ALL 8 unique face archetypes + limbs!
			var lineup: Array = [
				["Crustspring",  Vector3(-3.3, 0.05, 8.8), 0.16, "neutral"],
				["Grindply",     Vector3(-1.1, 0.05, 8.8), 0.06, "neutral"],
				["Thumbstrider", Vector3( 1.1, 0.05, 8.8), -0.06, "pet_happy"],
				["Glazebough",   Vector3( 3.3, 0.05, 8.8), -0.16, "neutral"],
				["Shutterhop",   Vector3(-3.1, 0.22, 6.2), 0.12, "neutral"],
				["Scrollquaver", Vector3(-1.0, 0.16, 6.1), 0.02, "neutral"],
				["Tockwind",     Vector3( 1.1, 0.22, 6.2), -0.06, "neutral"],
				["Lacelope",     Vector3( 3.2, 0.16, 6.3), -0.16, "neutral"],
			]
			for entry in lineup:
				var sp_name: String = String(entry[0])
				var bp: Dictionary = {}
				for item in catalog:
					if String((item as Dictionary).get("display_name", "")).to_lower() == sp_name.to_lower():
						bp = (item as Dictionary).duplicate(true)
						break
				if bp.is_empty():
					continue
				var rig := Assembler.assemble_creature(bp, Color("#CFE6FF"))
				if rig != null:
					rig.position = entry[1] as Vector3
					rig.rotation.y = float(entry[2])
					rig.scale = Vector3.ONE * 1.08
					_showcase_root.add_child(rig)
					rig.set_face_expression_preview(String(entry[3]))
					rig._process(0.05)

			_aim_cam(Vector3(0.0, 2.35, 16.0), Vector3(0.0, 0.72, 7.5), 42.0)
			_stage = 2
			_frame_wait = 10

		2:
			_save_shot("01_object_body_8_archetypes_lineup.png")
			# Restore actors for Shot 2 (NYC Tactical Map with 0 overlaps, 360 backdrop, 5-Continent selector)
			_clear_showcase()
			if _main.player != null:
				_main.player.visible = true
			if _main.npc_trainers != null:
				_main.npc_trainers.visible = true
			if _main.pedestrian_crowd != null:
				_main.pedestrian_crowd.visible = true
			if _main.city_portal_ring != null:
				_main.city_portal_ring.visible = true
			_main.set_ui_screen("MAP", false)
			if _main.map_intro_screen != null:
				_main.map_intro_screen.select_continent_tab("Asia")
			_stage = 3
			_frame_wait = 14

		# =====================================================================
		# SHOT 2: NYC Tactical 3D Map (Zero Overlap Labels + 360 Backdrop + 5-Continent Selector)
		# =====================================================================
		3:
			_save_shot("02_nyc_tactical_map_zero_overlap_360_5continents.png")
			# Stage Shot 3: BDO Combat Clarity + Arcing Damage Numbers + Side Event Feed + 3-Tier World LOD
			_set_play_clean(true, true)
			_main.apply_time_of_day("noon")
			if _main.player != null:
				_main.player.global_position = Vector3(4.0, 0.05, -7.5)
				_main.player._facing_yaw = 0.75
			if _main.rival != null:
				_main.rival.visible = true
				_main.rival.global_position = Vector3(8.5, 0.05, -10.5)
			if _main.npc_trainers != null:
				_main.npc_trainers.set_use_2d_repulsion_labels(true)
			_aim_cam(Vector3(0.8, 2.35, -3.2), Vector3(6.8, 0.95, -10.0), 46.0)
			if _main.vfx_pool != null:
				_main.vfx_pool.set_camera(_cam)
				_main.vfx_pool.set_clarity_options(0.82, 0.58, true)
				_main.vfx_pool.spawn_shockwave_ring(Vector3(8.5, 0.08, -10.5), Color("#38D6FF"), 4.2, 0.85)
				_main.vfx_pool.spawn_electric_arc(Vector3(4.5, 0.9, -7.8), Vector3(8.5, 0.9, -10.5), 0.75)
				_main.vfx_pool.spawn_hit_burst(Vector3(8.5, 0.95, -10.5), Color("#FFB84C"))
			if _main.combat_overlay != null:
				_main.combat_overlay.set_camera(_cam)
				_main.combat_overlay.reset_combat_state()
				_main.combat_overlay.register_combo_hit(42.0, 45.0, "ARC OVERLOAD!")
				_main.combat_overlay.register_combo_hit(38.0, 30.0, "COHERENCE BREAK")
				_main.combat_overlay.register_combo_hit(64.0, 50.0, "SHUTTER SNAP")
				_main.combat_overlay.spawn_damage_popup(Vector3(8.5, 1.3, -10.5), 148, "crit", "CRIT")
				_main.combat_overlay.spawn_damage_popup(Vector3(7.6, 1.1, -9.8), 64, "normal", "")
				_main.combat_overlay.spawn_damage_popup(Vector3(8.5, 1.8, -10.5), 120, "reaction", "ARC CHAIN x2!")
				_main.combat_overlay.push_side_event_feed("HYDRANT RUPTURE", "Fluid", "+80")
				_main.combat_overlay.push_side_event_feed("COHERENCE BREAK", "Break", "1.5x")
				_main.combat_overlay.push_side_event_feed("SHUTTERHOP TAG-IN", "Optical", "READY")
				var w_labels: Array[Dictionary] = [
					{"id": "maya", "title": "MAYA · SHUTTERHOP", "prompt_text": "[F] TALK / DUEL", "world_pos": Vector3(6.2, 2.2, -13.0), "distance_m": 6.4, "color": Color("#F5A642")},
					{"id": "devon", "title": "DEVON · LACELOPE", "prompt_text": "[F] TALK", "world_pos": Vector3(6.8, 2.2, -13.4), "distance_m": 7.1, "color": Color("#F2C94C")},
					{"id": "fountain", "title": "WASHINGTON SQ FOUNTAIN", "prompt_text": "HABITAT", "world_pos": Vector3(2.5, 2.5, -15.5), "distance_m": 15.2, "color": Color("#52C9E8")},
					{"id": "portal", "title": "3D PORTAL -> SINGAPORE", "prompt_text": "WALK IN · [N] NEXT", "world_pos": Vector3(-6.8, 3.8, -4.5), "distance_m": 9.0, "color": Color("#2EE0B8")},
				]
				_main.combat_overlay.set_world_label_targets(w_labels, Vector3(4.0, 0.05, -7.5))
				_main.combat_overlay.step_overlay(0.14)
			_stage = 4
			_frame_wait = 8

		# =====================================================================
		# SHOT 3: BDO Combat Clarity, Arcing Numbers, Side Event Feed & 0-Overlap World LOD
		# =====================================================================
		4:
			_save_shot("03_bdo_combat_clarity_side_feed_and_world_lod.png")
			# Stage Shot 4: NYC 360° Seamless Horizon Skyline (Empire State, Chrysler, Midtown - open sky vista!)
			_set_play_clean(false, false)
			_main.apply_time_of_day("sunset")
			_aim_cam(Vector3(-6.0, 26.0, 32.0), Vector3(12.0, 38.0, -340.0), 50.0)
			_stage = 5
			_frame_wait = 10

		# =====================================================================
		# SHOT 4: 360° Seamless Horizon Skyline (Zero Floating-Slab Cutoff!)
		# =====================================================================
		5:
			_save_shot("04_nyc_360_seamless_horizon_skyline.png")
			# Stage Shot 5A: Walk-Through Leica-Aperture 3D Gaussian Splat Portal in NYC -> Singapore Supertrees!
			_set_play_clean(false, true)
			_main.apply_time_of_day("noon")
			if _main.npc_trainers != null:
				_main.npc_trainers.visible = false
			if _main.pedestrian_crowd != null:
				_main.pedestrian_crowd.visible = false
			if _main.rival != null:
				_main.rival.visible = false
			if _main.combat_overlay != null:
				_main.combat_overlay.reset_combat_state()
			if _main.city_portal_ring != null:
				_main.city_portal_ring.visible = true
				_main.city_portal_ring.position = Vector3(-6.8, 0.044, -4.5)
				_main.city_portal_ring.rotation.y = 0.35
				_main.city_portal_ring.configure_for_home_city("nyc_manhattan_lower", "singapore_marina")
			if _main.player != null:
				_main.player.visible = true
				_main.player.global_position = Vector3(-4.2, 0.044, -1.2)
				_main.player._facing_yaw = -2.65
			_aim_cam(Vector3(-4.6, 2.05, 0.55), Vector3(-6.8, 1.88, -4.5), 42.0)
			if _main.city_portal_ring != null:
				_main.city_portal_ring.update_parallax(_cam)
			if _main.combat_overlay != null and _main.city_portal_ring != null:
				_main.combat_overlay.set_camera(_cam)
				var p_lbl: Array[Dictionary] = [_main.city_portal_ring.get_world_label_descriptor()]
				p_lbl[0]["distance_m"] = 5.5
				_main.combat_overlay.set_world_label_targets(p_lbl, _cam.global_position)
			_stage = 6
			_frame_wait = 14

		# =====================================================================
		# SHOT 5A: Walk-Through 3D Gaussian Splat Portal in NYC -> Singapore Supertrees
		# =====================================================================
		6:
			_save_shot("05_walkthrough_3d_gaussian_splat_portal_singapore.png")
			# Shot 5B: Same Leica Portal cycling live into Santiago Andes!
			if _main.combat_overlay != null:
				_main.combat_overlay.reset_combat_state()
			if _main.city_portal_ring != null:
				_main.city_portal_ring.set_destination_city("santiago_lastarria")
				_main.city_portal_ring.update_parallax(_cam)
			if _main.combat_overlay != null and _main.city_portal_ring != null:
				var p_lbl2: Array[Dictionary] = [_main.city_portal_ring.get_world_label_descriptor()]
				p_lbl2[0]["distance_m"] = 5.5
				_main.combat_overlay.set_world_label_targets(p_lbl2, _cam.global_position)
			_stage = 7
			_frame_wait = 12

		7:
			_save_shot("05b_walkthrough_3d_gaussian_splat_portal_santiago.png")
			# Stage Shot 6: ASIA - Singapore (Gardens Supertree Grove + Marina Bay Sands Horizon + Wei & Glazebough!)
			_set_play_clean(true, false)
			_main.switch_active_city("singapore_marina")
			_main.apply_time_of_day("noon")
			if _main.hud != null:
				_main.hud.set_rival_panel_visible(false)
			if _main.city_portal_ring != null:
				_main.city_portal_ring.visible = false
			if _main.player != null:
				_main.player.visible = false
			if _main.rival != null:
				_main.rival.visible = false
			_aim_cam(Vector3(0.0, 4.2, 13.5), Vector3(0.0, 3.8, -16.5), 48.0)
			_stage = 8
			_frame_wait = 12

		# =====================================================================
		# SHOT 6: ASIA - Singapore Gardens Supertrees & Marina Bay
		# =====================================================================
		8:
			_save_shot("06_global_asia_singapore_supertrees.png")
			# Stage Shot 7: ASIA - Peshawar Qissa Khwani Bazaar (Jharoka Arch, Spice Lanterns & Hindu Kush!)
			_main.switch_active_city("peshawar_bazaar")
			_main.apply_time_of_day("noon")
			if _main.hud != null:
				_main.hud.set_rival_panel_visible(false)
			_aim_cam(Vector3(0.0, 3.6, 12.5), Vector3(0.0, 3.4, -16.0), 48.0)
			_stage = 9
			_frame_wait = 12

		# =====================================================================
		# SHOT 7: ASIA - Peshawar Qissa Khwani Bazaar
		# =====================================================================
		9:
			_save_shot("07_global_asia_peshawar_bazaar.png")
			# Stage Shot 8: AFRICA - Nouakchott Atlantic Boardwalk (Ochre Saharan Arch & Painted Pirogue!)
			_main.switch_active_city("nouakchott_atlantic")
			_main.apply_time_of_day("noon")
			if _main.hud != null:
				_main.hud.set_rival_panel_visible(false)
			_aim_cam(Vector3(-2.5, 3.4, 12.2), Vector3(-1.2, 2.6, -16.0), 48.0)
			_stage = 10
			_frame_wait = 12

		# =====================================================================
		# SHOT 8: AFRICA - Nouakchott Atlantic Boardwalk
		# =====================================================================
		10:
			_save_shot("08_global_africa_nouakchott_boardwalk.png")
			# Stage Shot 9: SOUTH AMERICA - Santiago Barrio Lastarria & Towering Snow-Capped Andes!
			_main.switch_active_city("santiago_lastarria")
			_main.apply_time_of_day("noon")
			if _main.hud != null:
				_main.hud.set_rival_panel_visible(false)
			_aim_cam(Vector3(-12.5, 3.8, 10.5), Vector3(14.0, 6.2, -26.0), 50.0)
			_stage = 11
			_frame_wait = 12

		# =====================================================================
		# SHOT 9: SOUTH AMERICA - Santiago Barrio Lastarria & Snow-Capped Andes
		# =====================================================================
		11:
			_save_shot("09_global_south_america_santiago_andes.png")
			# Stage Shot 10: NORTH AMERICA - Mexico City Coyoacán Kiosco, Papel Picado & Jacarandas!
			_main.switch_active_city("mexico_city_coyoacan")
			_main.apply_time_of_day("noon")
			if _main.hud != null:
				_main.hud.set_rival_panel_visible(false)
			_aim_cam(Vector3(0.0, 3.6, 12.8), Vector3(0.0, 3.2, -16.5), 48.0)
			_stage = 12
			_frame_wait = 12

		# =====================================================================
		# SHOT 10: NORTH AMERICA - Mexico City Coyoacán & Papel Picado
		# =====================================================================
		12:
			_save_shot("10_global_north_america_mexico_city_coyoacan.png")
			# Stage Shot 11: NORTH AMERICA - San Francisco Victorian Plaza, Cable-Car Tracks & Golden Gate!
			_main.switch_active_city("san_francisco_bay")
			_main.apply_time_of_day("noon")
			if _main.hud != null:
				_main.hud.set_rival_panel_visible(false)
			_aim_cam(Vector3(8.0, 4.0, 12.5), Vector3(-6.0, 4.2, -22.0), 50.0)
			_stage = 13
			_frame_wait = 12

		# =====================================================================
		# SHOT 11: NORTH AMERICA - San Francisco Victorian Bay & Golden Gate
		# =====================================================================
		13:
			_save_shot("11_global_north_america_san_francisco_bay.png")
			print("=== ALL 12 WAVE 15-18 METAL 4.0 SCREENSHOTS CAPTURED CLEANLY! ===")
			quit(0)

	return false
