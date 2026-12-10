extends SceneTree
## Live Metal 4.0 GPU Screenshot Capture Harness for SCANMON (6 Flagship Shots).
##
## Run (WITHOUT --headless, using real Metal 4.0 rendering) via:
## /opt/homebrew/bin/godot --rendering-driver metal --path client/godot-app --script ../../tools/visual-qa/capture_rarity_evolution_screenshots.gd

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const GlobalTrainersCls = preload("res://world/global_city_trainers.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

var _main: MainCtrlCls = null
var _cam: Camera3D = null
var _showcase_root: Node3D = null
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
		push_error("capture_rarity_evolution_screenshots: Failed to load res://scenes/main.tscn")
		quit(1)
		return

	_main = packed.instantiate() as MainCtrlCls
	root.add_child(_main)
	# Block stray desktop keyboard events from interfering with deterministic visual captures!
	_main.set_process_unhandled_input(false)
	_main._sync_screen_flow_size()

	_showcase_root = Node3D.new()
	_showcase_root.name = "Wave19ShowcaseRoot"
	root.add_child(_showcase_root)

	_cam = Camera3D.new()
	_cam.name = "Wave19ShowcaseCam"
	_cam.fov = 44.0
	_cam.far = 1400.0
	root.add_child(_cam)

	# Pre-warm 3D portraits & set Kilnmug to Stage II in-memory for rich visual demonstration
	if _main.progression_store != null:
		_main.progression_store.add_resonance_xp(420, "wave19_capture_preview", false)
	if not _main.golden_blueprints.is_empty():
		_main.golden_blueprints[0] = ProgressionStoreCls.apply_evolution_stage_to_blueprint(_main.golden_blueprints[0], 2)
		if _main.progression_store != null:
			var sid0: String = String((_main.golden_blueprints[0] as Dictionary).get("species_id", "")).to_lower()
			_main.progression_store.species_evolution_stages[sid0] = 2
	PortraitRendererCls.warm_portraits_for_blueprints(_main.golden_blueprints, 96)

	_stage = 1
	_frame_wait = 24


func _clear_showcase() -> void:
	for c in _showcase_root.get_children():
		_showcase_root.remove_child(c)
		c.free()


func _aim_cam(pos: Vector3, target: Vector3, fov: float = 44.0) -> void:
	_cam.fov = fov
	_cam.position = pos
	_cam.look_at(target, Vector3.UP)
	_cam.current = true


func _use_player_cam() -> void:
	_cam.current = false
	if _main != null and _main.player != null and _main.player.get_camera() != null:
		_main.player.get_camera().current = true


func _set_play_clean(show_hud: bool = true, show_combat_overlay: bool = false) -> void:
	_main.set_ui_screen("PLAY", false)
	if _main.hud != null:
		_main.hud.visible = show_hud
		_main.hud.set_touch_mode(false)
		_main.hud.hide_interact_prompt()
		if _main.hud._toast_strip != null:
			_main.hud._toast_strip.visible = false
	if _main.combat_overlay_layer != null:
		_main.combat_overlay_layer.visible = show_combat_overlay
	if _main.mobile_touch_layer != null:
		_main.mobile_touch_layer.visible = false
	if _main.player != null:
		_main.player.set_controls_active(false)


func _save_shot(filename: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		push_error("capture_rarity_evolution_screenshots: null viewport image for %s" % filename)
		return
	var full_path := _out_dir.path_join(filename)
	var err := img.save_png(full_path)
	if err != OK:
		push_error("capture_rarity_evolution_screenshots: failed saving %s (err=%d)" % [full_path, err])
	else:
		print("[CAPTURE W19] Saved %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])


func _find_species_bp(catalog: Array, display_name: String) -> Dictionary:
	var want := display_name.strip_edges().to_lower()
	for item in catalog:
		if typeof(item) == TYPE_DICTIONARY:
			var d := item as Dictionary
			if String(d.get("display_name", "")).strip_edges().to_lower() == want:
				return d.duplicate(true)
	for bp_v in _main.golden_blueprints:
		if typeof(bp_v) == TYPE_DICTIONARY:
			var d2 := bp_v as Dictionary
			if String(d2.get("display_name", "")).strip_edges().to_lower() == want:
				return d2.duplicate(true)
	return {}


func _add_stage_label3d(parent: Node3D, text: String, pos: Vector3, col: Color, font_sz: int = 28) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = font_sz
	lbl.pixel_size = 0.0044
	lbl.modulate = col
	lbl.outline_size = 5
	lbl.outline_modulate = Color(0.03, 0.04, 0.07, 0.96)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = pos
	parent.add_child(lbl)


func _process(_delta: float) -> bool:
	if _main == null:
		return false
	if _frame_wait > 0:
		_frame_wait -= 1
		return false

	match _stage:
		# =====================================================================
		# SHOT 1: Calm Washington Sq Play HUD (New Bottom-Center Desktop Action Dock + Live 3D Squad Portraits!)
		# =====================================================================
		1:
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			_set_play_clean(true, false)
			_main.set_control_mode("trainer")
			if _main.player != null:
				_main.player.visible = true
				_main.player.global_position = Vector3(2.8, 0.05, 11.4)
				_main.player._facing_yaw = -3.05
				_main.player._cam_yaw = 0.14
				_main.player._cam_pitch = -0.14
			if _main.trainer_ctrl != null:
				_main.trainer_ctrl.global_position = Vector3(2.8, 0.05, 11.4)
				_main.trainer_ctrl.rotation.y = -3.05
			if _main.squad_ai != null:
				_main.squad_ai.configure_roster(_main.golden_blueprints, 3, Vector3(2.8, 0.05, 11.4), -3.05, Color("#CFE6FF"))
				_main.squad_ai.visible = true
			if _main.hud != null:
				_main.hud.set_specimen_roster(_main.golden_blueprints, 0)
				_main.hud.set_district_label("WASHINGTON SQ. · LOWER MANHATTAN")
				_main.hud.set_rival_panel_visible(false)
				if _main.hud._toast_strip != null:
					_main.hud._toast_strip.visible = false
				_main._sync_hud_squad_state()
			if _main.city_portal_ring != null:
				_main.city_portal_ring.visible = true
			if _main.battle_court != null:
				_main.battle_court.visible = true
			if _main.pedestrian_crowd != null:
				_main.pedestrian_crowd.visible = true
			if _main.npc_trainers != null:
				_main.npc_trainers.visible = true
			_use_player_cam()
			_stage = 2
			_frame_wait = 24

		2:
			_save_shot("01_desktop_play_hud_action_dock_3d_portraits.png")
			# =====================================================================
			# SHOT 2: Clean Combat Moment (<= 1 Status Banner, 0 Text Pile-Ups, Spatial Projectiles & Zones!)
			# =====================================================================
			_set_play_clean(true, true)
			_main.set_control_mode("synchro")
			var court_c := Vector3(17.5, 0.05, 9.5)
			if _main.battle_court != null:
				_main.battle_court.visible = true
				_main.battle_court.begin_court_match(court_c, 9.5, "GLENDON", "MAYA", false)
				_main.battle_court.update_scoreboard("GLENDON", "Kilnmug", 96.0, 112.0, 2, "common", "MAYA", "Shutterhop", 68.0, 120.0, 1, "rare")
			if _main.player != null:
				_main.player.global_position = court_c + Vector3(-3.8, 0.05, 1.4)
				_main.player._facing_yaw = 1.42
				_main.player.set_creature_rig_visible(true)
			if _main.rival != null:
				_main.rival.visible = true
				_main.rival.global_position = court_c + Vector3(3.4, 0.05, -0.6)
				_main.rival.look_at(court_c + Vector3(-3.8, 0.05, 1.4), Vector3.UP)
			if _main.hud != null:
				_main.hud.set_rival_panel_visible(true)
				_main.hud.update_rival_stats("MAYA · SHUTTERHOP", 68.0, 120.0, 26.0, 82.0, false)
				_main.hud.update_player_stats(96.0, 112.0, 74.0, 84.0)
				if _main.hud._toast_strip != null:
					_main.hud._toast_strip.visible = false
			if _main.spatial_sim != null:
				_main.spatial_sim.clear_all_spatial_effects()
				_main.spatial_sim.spawn_projectile("player", "player", court_c + Vector3(-2.0, 0.9, 1.0), Vector3(0.95, 0.0, -0.28).normalized(), 9.0, "Electric", 14000, 9000, false, 1, 3.0)
				_main.spatial_sim.spawn_field_zone("player", "player", court_c + Vector3(2.8, 0.08, -0.4), 2.8, "Thermal", "thermal_ember", 4500, 3000, 6.0)
				_main.spatial_sim.spawn_barrier("player", "player", court_c + Vector3(-1.4, 0.05, 1.8), Vector3(0.92, 0.0, -0.35).normalized(), "Optical", 2.6, 5.0, true)
			if _main.vfx_pool != null:
				_main.vfx_pool.spawn_electric_arc(court_c + Vector3(-2.6, 0.9, 1.1), court_c + Vector3(3.2, 0.85, -0.6), 1.8)
				_main.vfx_pool.spawn_hit_burst(court_c + Vector3(3.2, 0.95, -0.6), Color("#38BDF8"))
			_aim_cam(court_c + Vector3(-6.2, 3.8, 9.2), court_c + Vector3(0.6, 1.1, -0.2), 45.0)
			if _main.combat_overlay != null:
				_main.combat_overlay._side_feed.clear()
				_main.combat_overlay.set_camera(_cam)
				var rpos := court_c + Vector3(3.4, 1.45, -0.6)
				# Fire burst of 5 status callouts to PROVE strict <= 1 status banner cap (zero text pile-ups!)
				_main.combat_overlay.spawn_damage_popup(rpos, 0, "break", "COHERENCE BREAK!!")
				_main.combat_overlay.spawn_damage_popup(rpos, 24, "reaction", "ARC CHAIN X1!")
				_main.combat_overlay.spawn_damage_popup(rpos, 32, "reaction", "ARC CHAIN X2!")
				_main.combat_overlay.spawn_damage_popup(rpos, 46, "break", "SUPERCONDUCT BREAK!")
				_main.combat_overlay.spawn_damage_popup(rpos + Vector3(-0.6, 0.0, 0.0), 38, "crit", "")
				_main.combat_overlay.register_combo_hit(46.0, 65.0, "SUPERCONDUCT")
			_stage = 3
			_frame_wait = 10

		3:
			_save_shot("02_combat_clean_single_callout_spatial.png")
			# =====================================================================
			# SHOT 3: Full-Screen Character & Species Tree / Discovery Atlas
			# =====================================================================
			if _main.battle_court != null:
				_main.battle_court.end_court_match()
			if _main.spatial_sim != null:
				_main.spatial_sim.clear_all_spatial_effects()
			_set_play_clean(false, false)
			var full_bps: Array = _main.golden_blueprints.duplicate(true)
			var extra_bps: Array = UIKit.load_discovered_species()
			var seen_ids: Dictionary = {}
			for b0 in full_bps:
				seen_ids[String((b0 as Dictionary).get("species_id", ""))] = true
			for eb in extra_bps:
				var sid_e: String = String((eb as Dictionary).get("species_id", ""))
				if not sid_e.is_empty() and not seen_ids.has(sid_e):
					full_bps.append(eb)
					seen_ids[sid_e] = true
			PortraitRendererCls.warm_portraits_for_blueprints(full_bps, 96)
			if _main.species_tree_overlay != null:
				_main.species_tree_overlay.open_atlas(full_bps, _main.progression_store, "species_tockwind")
			_stage = 4
			_frame_wait = 24

		4:
			_save_shot("03_species_tree_atlas_filters.png")
			# =====================================================================
			# SHOT 4: Stage I -> Stage II -> Stage III 3D Evolution Showcase Side-by-Side
			# =====================================================================
			if _main.species_tree_overlay != null:
				_main.species_tree_overlay.close_atlas()
			_set_play_clean(false, false)
			if _main.player != null: _main.player.visible = false
			if _main.trainer_ctrl != null: _main.trainer_ctrl.visible = false
			if _main.squad_ai != null: _main.squad_ai.visible = false
			if _main.rival != null: _main.rival.visible = false
			if _main.npc_trainers != null: _main.npc_trainers.visible = false
			if _main.pedestrian_crowd != null: _main.pedestrian_crowd.visible = false
			if _main.city_portal_ring != null: _main.city_portal_ring.visible = false
			if _main.battle_court != null: _main.battle_court.visible = false
			if _main.city_curiosity_props != null: _main.city_curiosity_props.visible = false
			_clear_showcase()

			var base_kiln: Dictionary = (_main.golden_blueprints[0] as Dictionary).duplicate(true)
			var stages_info: Array = [
				[1, "STAGE I · AWAKENED\n1.00x BASE · 888 PTS", Vector3(-2.10, 0.05, 8.6), Color("#CBD5E1")],
				[2, "STAGE II · TEMPERED\n+12% STATS · GILDED COLLAR & FINS", Vector3(0.0, 0.05, 8.6), Color("#34D399")],
				[3, "STAGE III · ASCENDED\n+24% STATS · CROWN & SATELLITES", Vector3(2.10, 0.05, 8.6), Color("#F5B841")],
			]
			for st_item in stages_info:
				var st_n: int = int(st_item[0])
				var st_lbl: String = String(st_item[1])
				var st_pos: Vector3 = st_item[2] as Vector3
				var st_col: Color = st_item[3] as Color
				var bp_st := ProgressionStoreCls.apply_evolution_stage_to_blueprint(base_kiln, st_n)
				var rig := Assembler.assemble_creature(bp_st, Color("#CFE6FF"))
				if rig != null:
					rig.position = st_pos
					rig.rotation.y = 0.22 if st_n == 1 else (-0.22 if st_n == 3 else 0.0)
					_showcase_root.add_child(rig)
					_add_stage_label3d(_showcase_root, st_lbl, st_pos + Vector3(0.0, 0.20, 0.92), st_col, 22)
			_aim_cam(Vector3(0.0, 1.65, 15.2), Vector3(0.0, 0.92, 8.6), 40.0)
			_stage = 5
			_frame_wait = 14

		5:
			_save_shot("04_evolution_stage1_2_3_showcase.png")
			# =====================================================================
			# SHOT 5: Upgraded Object-Is-The-Body Starter & Flagship Lineup (All 9 Species!)
			# =====================================================================
			_clear_showcase()
			var catalog := GlobalTrainersCls._build_merged_catalog(_main.golden_blueprints, UIKit.load_discovered_species())
			# Clean uncropped framing with generous left/right margin!
			var lineup: Array = [
				["Kilnmug",      "COMMON",   Vector3(-3.2, 0.05, 9.6),  0.18, Color("#CBD5E1")],
				["Voltcoil",     "UNCOMMON", Vector3(-1.6, 0.05, 9.6),  0.08, Color("#34D399")],
				["Plushdamper",  "COMMON",   Vector3( 0.0, 0.05, 9.6),  0.00, Color("#CBD5E1")],
				["Shutterhop",   "RARE",     Vector3( 1.6, 0.05, 9.6), -0.08, Color("#38BDF8")],
				["Tockwind",     "EPIC",     Vector3( 3.2, 0.05, 9.6), -0.18, Color("#C084FC")],
				["Grindply",     "UNCOMMON", Vector3(-2.5, 0.05, 6.8),  0.12, Color("#34D399")],
				["Scrollquaver", "RARE",     Vector3(-0.85, 0.05, 6.8), 0.04, Color("#38BDF8")],
				["Crustspring",  "UNCOMMON", Vector3( 0.85, 0.05, 6.8),-0.04, Color("#34D399")],
				["Glazebough",   "RARE",     Vector3( 2.5, 0.05, 6.8), -0.12, Color("#38BDF8")],
			]
			for row in lineup:
				var sp_n: String = String(row[0])
				var r_tag: String = String(row[1])
				var pos_l: Vector3 = row[2] as Vector3
				var yaw_l: float = float(row[3])
				var col_l: Color = row[4] as Color
				var bp_l := _find_species_bp(catalog, sp_n)
				if bp_l.is_empty():
					continue
				bp_l = ProgressionStoreCls.apply_evolution_stage_to_blueprint(bp_l, 1)
				var rig_l := Assembler.assemble_creature(bp_l, Color("#CFE6FF"))
				if rig_l != null:
					rig_l.position = pos_l
					rig_l.rotation.y = yaw_l
					_showcase_root.add_child(rig_l)
					var lbl_pos: Vector3 = pos_l + (Vector3(0.0, 1.82, 0.0) if pos_l.z < 7.5 else Vector3(0.0, 0.22, 0.85))
					_add_stage_label3d(_showcase_root, "%s · %s" % [sp_n.to_upper(), r_tag], lbl_pos, col_l, 22)
			_aim_cam(Vector3(0.0, 2.55, 17.2), Vector3(0.0, 0.82, 8.2), 42.0)
			_stage = 6
			_frame_wait = 14

		6:
			_save_shot("05_object_body_starters_flagships_lineup.png")
			# =====================================================================
			# SHOT 6: Interactive Global City Moment (Curiosity Prop VFX + Close-Up Crisp 3D Scoreboard + Cheering Crowd!)
			# =====================================================================
			_clear_showcase()
			_set_play_clean(true, false)
			_main.apply_time_of_day("sunset")
			if _main.player != null:
				_main.player.visible = true
				_main.player.set_creature_rig_visible(true)
			if _main.trainer_ctrl != null:
				_main.trainer_ctrl.visible = true
			if _main.npc_trainers != null:
				_main.npc_trainers.visible = true
			if _main.pedestrian_crowd != null:
				_main.pedestrian_crowd.visible = true
			if _main.squad_ai != null:
				_main.squad_ai.visible = true
			if _main.city_curiosity_props != null:
				_main.city_curiosity_props.visible = true

			var court_pos := Vector3(10.5, 0.05, 1.5)
			if _main.battle_court != null:
				_main.battle_court.visible = true
				_main.battle_court.begin_court_match(court_pos, 7.2, "GLENDON", "MAYA", true)
				_main.battle_court.update_scoreboard(
					"GLENDON", "Kilnmug", 104.0, 112.0, 2, "common",
					"MAYA", "Tockwind", 76.0, 134.0, 2, "epic"
				)
				_main.battle_court.trigger_crowd_cheer("POISE BREAK!")
			if _main.player != null:
				_main.player.global_position = court_pos + Vector3(-2.6, 0.05, -2.0)
				_main.player._facing_yaw = 1.45
			if _main.trainer_ctrl != null:
				_main.trainer_ctrl.global_position = court_pos + Vector3(-3.8, 0.05, -1.6)
				_main.trainer_ctrl.rotation.y = 1.35
			if _main.rival != null:
				_main.rival.visible = true
				_main.rival.global_position = court_pos + Vector3(2.8, 0.05, -2.5)
				_main.rival.look_at(court_pos + Vector3(-2.6, 0.05, -2.0), Vector3.UP)
			# Position Vintage Fire-Alarm Callbox & Brass Hydrant right beside scoreboard for interactive moment!
			if _main.city_curiosity_props != null:
				var props := _main.city_curiosity_props.get_active_props()
				if props.size() >= 2:
					var p0_node: Node3D = props[0]["node"] as Node3D
					if p0_node != null:
						p0_node.position = court_pos + Vector3(-3.4, 0.05, -6.2)
						props[0]["pos"] = p0_node.position
					var p1_node: Node3D = props[1]["node"] as Node3D
					if p1_node != null:
						p1_node.position = court_pos + Vector3(3.4, 0.05, -6.2)
						props[1]["pos"] = p1_node.position
					_main.try_interact_nearest_curiosity_prop(p0_node.position, "Electric", 4.0)
					_main.try_interact_nearest_curiosity_prop(p1_node.position, "Fluid", 4.0)
			if _main.pedestrian_crowd != null:
				_main.pedestrian_crowd.set_active_court_ring(true, court_pos, 7.2)
				_main.pedestrian_crowd.step_crowd(0.25, court_pos, court_pos, true)
				_main.pedestrian_crowd.trigger_crowd_cheer_wave(court_pos, "POISE BREAK!")
			if _main.hud != null:
				_main.hud.set_rival_panel_visible(false)
			# Frame scoreboard razor-sharp at ~7.2m distance with sparking curiosity props + fighters + Arch!
			_aim_cam(court_pos + Vector3(0.0, 2.75, 0.6), court_pos + Vector3(0.0, 2.05, -8.6), 46.0)
			_stage = 7
			_frame_wait = 14

		7:
			_save_shot("06_global_city_curiosity_and_scoreboard.png")
			# Clean teardown so exit prints ZERO RID leaks!
			_clear_showcase()
			PortraitRendererCls.clear_all_portraits()
			if _main != null:
				root.remove_child(_main)
				_main.free()
				_main = null
			print("[CAPTURE W19] ALL 6 METAL 4.0 SCREENSHOTS SAVED SUCCESSFULLY!")
			quit(0)
			return true

	return false
