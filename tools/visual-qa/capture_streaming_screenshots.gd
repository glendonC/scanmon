extends SceneTree
## Live Metal 4.0 GPU Screenshot Capture Harness for SCANMON (7 Flagship Shots).
##
## Run (WITHOUT --headless, using real Metal 4.0 rendering) via:
## /opt/homebrew/bin/godot --path client/godot-app --script res://tools/capture_streaming_screenshots.gd

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const GlobalTrainersCls = preload("res://world/global_city_trainers.gd")

var _main: MainCtrlCls = null
var _cam: Camera3D = null
var _showcase_root: Node3D = null
var _stage: int = 0
var _frame_wait: int = 0
var _out_dir: String = ""
var _pinned_nodes: Array[Dictionary] = []


func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path("res://../../outputs/visual-qa/streaming")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	DisplayServer.window_set_size(Vector2i(1280, 800))
	root.size = Vector2i(1280, 800)
	root.content_scale_size = Vector2i(1280, 800)

	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("capture_streaming_screenshots: Failed to load res://scenes/main.tscn")
		quit(1)
		return

	_main = packed.instantiate() as MainCtrlCls
	root.add_child(_main)
	_main._sync_screen_flow_size()

	_showcase_root = Node3D.new()
	_showcase_root.name = "Wave11ShowcaseRoot"
	root.add_child(_showcase_root)

	_cam = Camera3D.new()
	_cam.name = "Wave11ShowcaseCam"
	_cam.fov = 44.0
	_cam.far = 360.0
	root.add_child(_cam)

	_stage = 1
	_frame_wait = 14


func _clear_showcase() -> void:
	_pinned_nodes.clear()
	for c in _showcase_root.get_children():
		_showcase_root.remove_child(c)
		c.queue_free()


func _pin_node(node: Node3D, pos: Vector3, yaw: float) -> void:
	if node == null or not is_instance_valid(node):
		return
	node.position = pos
	node.rotation.y = yaw
	_pinned_nodes.append({"node": node, "pos": pos, "yaw": yaw})


func _aim_cam(pos: Vector3, target: Vector3, fov: float = 44.0) -> void:
	_cam.fov = fov
	_cam.position = pos
	_cam.look_at(target, Vector3.UP)
	_cam.current = true


func _hide_ui_overlays() -> void:
	_main.set_ui_screen("PLAY", false)
	if _main.hud != null:
		_main.hud.visible = false
	if _main.combat_overlay != null:
		_main.combat_overlay.visible = false
	if _main.mobile_touch_layer != null:
		_main.mobile_touch_layer.visible = false


func _process(delta: float) -> bool:
	if _main == null:
		return false

	# Keep ambient city weather (manhole steam, sakura gusts, rain, swaying lanterns) smoothly animating!
	if _main.chunk_loader != null and _main.chunk_loader.visible:
		_main.chunk_loader.step_manhole_steam(delta)
	if _main.city_switcher != null and _main.active_city_id == "tokyo_shibuya":
		_main.city_switcher.step_ambient(delta, Vector3(-16.0, 0.0, 18.0), false)
	if _main.london_builder != null and _main.active_city_id == "london_soho":
		_main.london_builder.step_world(delta, 1, Vector3(0.0, 0.0, -6.0), Vector3.ZERO, false)
	if _main.seoul_builder != null and _main.active_city_id == "seoul_hongdae":
		_main.seoul_builder.step_world(delta, 1, Vector3(0.0, 0.0, 2.0), Vector3.ZERO, false)

	# Keep pinned portrait subjects at their exact showcase poses while city weather animates!
	for pin in _pinned_nodes:
		var pn: Node3D = pin["node"] as Node3D
		if pn != null and is_instance_valid(pn):
			pn.position = pin["pos"] as Vector3
			pn.rotation.y = float(pin["yaw"])

	if _frame_wait > 0:
		_frame_wait -= 1
		return false

	match _stage:
		1:
			# -----------------------------------------------------------------
			# Shot 01: All 5 Live Opus 5.5 Weird Compositional 3D Species in Sunlit NYC Wash Sq!
			# -----------------------------------------------------------------
			if _main.progression_store != null:
				_main.progression_store.save_path = ""
				_main.progression_store.reset_to_defaults(false)
			_hide_ui_overlays()
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			# Move default player/rival out of portrait backdrop
			if _main.player != null:
				_main.player.global_position = Vector3(-40.0, 0.05, 40.0)
				_main._relocate_trainer_and_squad(_main.player.global_position, 0.0)
			if _main.rival != null:
				_main.rival.global_position = Vector3(-45.0, 0.05, 45.0)

			_clear_showcase()
			var wave11_bps := Assembler.load_wave11_discovered_species()
			var base_center := Vector3(11.5, 0.044, -24.0)
			var offsets: Array[Vector3] = [
				Vector3(-3.3, 0.0, 0.45),
				Vector3(-1.65, 0.0, 0.08),
				Vector3( 0.0, 0.0, 0.0),
				Vector3( 1.65, 0.0, 0.08),
				Vector3( 3.3, 0.0, 0.45),
			]
			# Dramatic 3/4 profile angles showcasing BOTH expressive eyes AND unmistakable compositional object shells!
			var yaws: Array[float] = [0.95, 0.85, -0.88, 0.86, -0.92]
			for i in range(mini(wave11_bps.size(), 5)):
				var bp: Dictionary = wave11_bps[i] as Dictionary
				var drv := Assembler.assemble_creature(bp, Color("#CFE6FF"), true)
				if drv != null:
					drv.position = base_center + offsets[i]
					drv.rotation.y = yaws[i]
					_showcase_root.add_child(drv)
			_aim_cam(base_center + Vector3(0.0, 2.15, 7.1), base_center + Vector3(0.0, 0.68, 0.0), 44.0)
			_stage = 2
			_frame_wait = 14

		2:
			_save_shot("01_wave11_5_weird_species_showcase.png")
			# -----------------------------------------------------------------
			# Shot 02: Runtime Shell Hot-Swap Crystallization + Dynamic VFX Recipes!
			# -----------------------------------------------------------------
			var base_center := Vector3(11.5, 0.044, -24.0)
			# Fire live data-driven vfx_recipe bursts across the 5 species (beam, orb_volley, cone_sweep, orbit_shards, shock_ring!)
			if _main.vfx_pool != null:
				_main.vfx_pool.spawn_from_vfx_recipe(
					base_center + Vector3(-3.3, 0.72, 0.55), Vector3(0.0, 0.0, 1.0), base_center + Vector3(-2.6, 0.72, 3.6),
					{"profile": "orb_volley", "palette_hex": ["#FF7A2F", "#FFD54A"], "scale": 1.25, "trail_density": 0.9}, "Thermal"
				)
				_main.vfx_pool.spawn_from_vfx_recipe(
					base_center + Vector3(-1.65, 0.62, 0.12), Vector3(0.0, 0.0, 1.0), base_center + Vector3(-1.5, 0.62, 3.2),
					{"profile": "cone_sweep", "palette_hex": ["#46E0FF", "#9AF4FF"], "scale": 1.2, "trail_density": 0.85}, "Electric"
				)
				_main.vfx_pool.spawn_from_vfx_recipe(
					base_center + Vector3(0.0, 0.78, 0.0), Vector3(0.0, 0.0, 1.0), base_center + Vector3(0.0, 0.78, 3.5),
					{"profile": "orbit_shards", "palette_hex": ["#D88CFF", "#FFE885"], "scale": 1.35, "trail_density": 0.9}, "Acoustic"
				)
				_main.vfx_pool.spawn_from_vfx_recipe(
					base_center + Vector3(1.65, 0.72, 0.12), Vector3(0.0, 0.0, 1.0), base_center + Vector3(2.2, 0.72, 3.8),
					{"profile": "beam", "palette_hex": ["#32D8FF", "#B8F8FF"], "scale": 1.2, "trail_density": 0.85}, "Optical"
				)
				_main.vfx_pool.spawn_from_vfx_recipe(
					base_center + Vector3(3.3, 0.15, 0.55), Vector3(0.0, 0.0, 1.0), base_center + Vector3(3.3, 0.15, 0.55),
					{"profile": "shock_ring", "palette_hex": ["#56E88A", "#C8FFD8"], "scale": 1.3, "trail_density": 0.8}, "Fluid"
				)
				_main.vfx_pool.spawn_coherence_break_burst(base_center + Vector3(0.0, 0.85, 0.0), Color("#7CF5FF"))
			_aim_cam(base_center + Vector3(0.3, 2.25, 7.6), base_center + Vector3(0.0, 0.72, 1.1), 44.0)
			_stage = 3
			_frame_wait = 6

		3:
			_save_shot("02_runtime_shell_hotswap_and_vfx_recipes.png")
			# -----------------------------------------------------------------
			# Shot 03: Flagship Hero Trainer + 4 Distinct NYC Named NPCs (Maya, Devon, Marcus, Clara)!
			# -----------------------------------------------------------------
			_clear_showcase()
			if _main.vfx_pool != null:
				_main.vfx_pool._process(10.0)
			var npc_center := Vector3(14.0, 0.044, -28.0)
			# Stage Hero Trainer front-left facing 3/4 camera, and Maya/Devon/Marcus/Clara beside!
			if _main.player != null:
				_main.set_control_mode("trainer")
				_main.player.global_position = npc_center + Vector3(-2.6, 0.0, 0.2)
				_main.player._facing_yaw = 0.28
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.npc_trainers != null:
				_main.npc_trainers.set_process(false)
				var slots: Array[Vector3] = [
					npc_center + Vector3(-1.25, 0.0, 0.0),   # Maya (Beret + Ceramicist Apron!)
					npc_center + Vector3( 0.15, 0.0, 0.1),   # Devon (Headband + Dual-Flask Pack!)
					npc_center + Vector3( 1.55, 0.0, 0.0),   # Marcus (Waxed Rucksack + Tuning Fork!)
					npc_center + Vector3( 2.85, 0.0, 0.2),   # Clara (Gold Spectacles + Leather Folio!)
				]
				var nyaws: Array[float] = [0.18, -0.78, -0.82, -0.22]
				for idx in range(mini(_main.npc_trainers.trainers.size(), 4)):
					var tr: Dictionary = _main.npc_trainers.trainers[idx]
					tr["pos"] = slots[idx]
					tr["yaw"] = nyaws[idx]
					tr["vel"] = Vector3.ZERO
					var tn: Node3D = tr.get("trainer_node", null)
					_pin_node(tn, slots[idx], nyaws[idx])
					var ap_n: AnimationPlayer = tr.get("anim_player", null)
					if ap_n != null and ap_n.has_animation("Idle"):
						ap_n.play("Idle")
					var comp_n: Node3D = tr.get("companion_container", null)
					_pin_node(comp_n, slots[idx] + Vector3(0.0, 0.0, -1.7), nyaws[idx])
			_aim_cam(npc_center + Vector3(0.1, 1.52, 6.4), npc_center + Vector3(0.1, 1.05, 0.0), 42.0)
			_stage = 4
			_frame_wait = 10

		4:
			_save_shot("03_named_npcs_nyc_maya_and_hero.png")
			# -----------------------------------------------------------------
			# Shot 04: NYC Steaming Cast-Iron Manhole Grate + Coordinated Squad Combo Burst!
			# -----------------------------------------------------------------
			var grate_pos := Vector3(12.6, 0.046, -18.4)
			if _main.player != null:
				_main.set_control_mode("trainer")
				_main.player.global_position = grate_pos + Vector3(-2.6, 0.0, 0.6)
				_main.player._facing_yaw = 1.25
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.chunk_loader != null:
				for _k in range(18):
					_main.chunk_loader.step_manhole_steam(0.08)
			if _main.vfx_pool != null:
				# Offset combat burst cleanly to the right of the steaming cast-iron manhole grate so BOTH shine unobstructed!
				var burst_pos := grate_pos + Vector3(3.4, 0.0, -1.6)
				_main.vfx_pool.spawn_electric_arc(grate_pos + Vector3(1.2, 0.72, -0.3), burst_pos + Vector3(0.0, 0.72, 0.0), 0.78)
				_main.vfx_pool.spawn_kaiju_armor_shatter(burst_pos + Vector3(0.0, 0.1, 0.0), Color("#FF9C3B"))
				_main.vfx_pool.spawn_shockwave_ring(burst_pos + Vector3(0.0, 0.05, 0.0), Color("#46E0FF"), 1.6, 0.55)
			if _main.hud != null:
				_main.hud.visible = true
			_aim_cam(grate_pos + Vector3(0.8, 2.55, 5.2), grate_pos + Vector3(0.8, 0.55, -0.5), 46.0)
			_stage = 5
			_frame_wait = 6

		5:
			_save_shot("04_nyc_steaming_manholes_and_combat_juice.png")
			# -----------------------------------------------------------------
			# Shot 05: Tokyo Shibuya - 96 Swirling Sakura Gusts + Kenji (Headphones!) & Hana (Curator Hat!)
			# -----------------------------------------------------------------
			_hide_ui_overlays()
			_pinned_nodes.clear()
			if _main.vfx_pool != null:
				_main.vfx_pool._process(10.0)
			_main.switch_active_city("tokyo_shibuya")
			_main.apply_time_of_day("sunset")
			if _main.player != null:
				_main.player.global_position = Vector3(-48.0, 0.05, -48.0)
				_main._relocate_trainer_and_squad(_main.player.global_position, 0.0)
			# Wide clear Shibuya Scramble Crossing foreground (ZERO vending machine occlusion!)
			var t_center := Vector3(-4.5, 0.0, 10.5)
			if _main.tokyo_trainers != null:
				_main.tokyo_trainers.set_process(false)
				var t_slots: Array[Vector3] = [
					t_center + Vector3(-1.05, 0.0, 0.15),   # Kenji (Bold Crimson/Cyan Over-Ear Studio Headphones + Synth Rig!)
					t_center + Vector3( 1.05, 0.0, 0.10),   # Hana (Wide-Brim Aoyama Curator Hat + Crystal Prism!)
				]
				var tyaws: Array[float] = [0.28, -0.26]
				for idx in range(mini(_main.tokyo_trainers.trainers.size(), 2)):
					var tr: Dictionary = _main.tokyo_trainers.trainers[idx]
					tr["pos"] = t_slots[idx]
					tr["yaw"] = tyaws[idx]
					tr["vel"] = Vector3.ZERO
					var tn: Node3D = tr.get("trainer_node", null)
					_pin_node(tn, t_slots[idx], tyaws[idx])
					var ap_t: AnimationPlayer = tr.get("anim_player", null)
					if ap_t != null and ap_t.has_animation("Idle"):
						ap_t.play("Idle")
					var comp_n: Node3D = tr.get("companion_container", null)
					_pin_node(comp_n, t_slots[idx] + Vector3(0.95 if idx == 1 else -0.95, 0.0, 0.55), tyaws[idx])
			# Pump sakura petals right through the foreground wind gust!
			if _main.city_switcher != null:
				for _s in range(28):
					_main.city_switcher.step_ambient(0.08, t_center, false)
			_aim_cam(t_center + Vector3(0.0, 1.48, 4.6), t_center + Vector3(0.0, 1.12, -1.0), 42.0)
			_stage = 6
			_frame_wait = 10

		6:
			_save_shot("05_tokyo_shibuya_sakura_and_kenji_headphones.png")
			# -----------------------------------------------------------------
			# Shot 06: London Soho - Specular Rain Puddles, Umbrella Pedestrians + Arthur (Bowler!) & Priya!
			# -----------------------------------------------------------------
			_pinned_nodes.clear()
			_main.switch_active_city("london_soho")
			_main.apply_time_of_day("twilight")
			if _main.player != null:
				_main.player.global_position = Vector3(-48.0, 0.05, 48.0)
				_main._relocate_trainer_and_squad(_main.player.global_position, 0.0)
			var l_center := Vector3(3.4, 0.094, -6.8)  # Standing cleanly on Soho Courtyard deck_y = 0.092 beside mirror rain puddle!
			if _main.london_trainers != null:
				_main.london_trainers.set_process(false)
				var l_slots: Array[Vector3] = [
					l_center + Vector3(-1.35, 0.0, -1.05),  # Arthur (Savile Row Bowler Hat + Brass Pocket Watch!)
					l_center + Vector3( 1.35, 0.0, -0.95),  # Priya (Draped Emerald Musician Scarf + Capo Strap!)
				]
				var lyaws: Array[float] = [0.22, -0.25]
				for idx in range(mini(_main.london_trainers.trainers.size(), 2)):
					var tr: Dictionary = _main.london_trainers.trainers[idx]
					tr["pos"] = l_slots[idx]
					tr["yaw"] = lyaws[idx]
					tr["vel"] = Vector3.ZERO
					var tn: Node3D = tr.get("trainer_node", null)
					_pin_node(tn, l_slots[idx], lyaws[idx])
					var ap_l: AnimationPlayer = tr.get("anim_player", null)
					if ap_l != null and ap_l.has_animation("Idle"):
						ap_l.play("Idle")
					var comp_n: Node3D = tr.get("companion_container", null)
					_pin_node(comp_n, l_slots[idx] + Vector3(-1.05 if idx == 0 else 1.05, 0.0, 0.45), lyaws[idx])
			# Stage two rain-umbrella pedestrians strolling right behind Arthur & Priya on Soho courtyard deck!
			if _main.london_builder != null and _main.london_builder.london_pedestrians != null:
				var peds := _main.london_builder.london_pedestrians.agents
				var placed_u := 0
				for ag in peds:
					var pn: Node3D = ag.get("node", null)
					if pn != null and is_instance_valid(pn) and pn.find_child("LondonRainUmbrella", true, false) != null:
						if placed_u == 0:
							pn.position = l_center + Vector3(-2.6, 0.0, -2.6)
							pn.rotation.y = 0.65
						elif placed_u == 1:
							pn.position = l_center + Vector3(2.8, 0.0, -2.4)
							pn.rotation.y = -0.55
						placed_u += 1
						if placed_u >= 2:
							break
				for _l in range(8):
					_main.london_builder.step_world(0.05, _l, l_center, Vector3.ZERO, false)
			_aim_cam(l_center + Vector3(0.0, 1.85, 5.1), l_center + Vector3(0.0, 0.72, -1.0), 46.0)
			_stage = 7
			_frame_wait = 10

		7:
			_save_shot("06_london_soho_rain_umbrellas_puddles_arthur.png")
			# -----------------------------------------------------------------
			# Shot 07: Seoul Hongdae - 12 Swaying Neon Lanterns + Minjun (Guitar Case!) & Sora (Bucket Hat + Boom Mic!)
			# -----------------------------------------------------------------
			_pinned_nodes.clear()
			_main.switch_active_city("seoul_hongdae")
			_main.apply_time_of_day("twilight")
			if _main.player != null:
				_main.player.global_position = Vector3(48.0, 0.05, 48.0)
				_main._relocate_trainer_and_squad(_main.player.global_position, 0.0)
			var s_center := Vector3(0.0, 0.092, 4.2)  # Standing cleanly on Hongdae deck_y = 0.090 under swaying neon lanterns!
			if _main.seoul_trainers != null:
				_main.seoul_trainers.set_process(false)
				var s_slots: Array[Vector3] = [
					s_center + Vector3(-1.05, 0.0, 0.2),  # Minjun rotated 3/4 rear-side so iconic acoustic guitar case shines!
					s_center + Vector3( 1.15, 0.0, 0.1),  # Sora (Bucket Hat + Field Recorder & Shotgun Boom-Mic!)
				]
				var syaws: Array[float] = [2.42, -0.35]
				for idx in range(mini(_main.seoul_trainers.trainers.size(), 2)):
					var tr: Dictionary = _main.seoul_trainers.trainers[idx]
					tr["pos"] = s_slots[idx]
					tr["yaw"] = syaws[idx]
					tr["vel"] = Vector3.ZERO
					var tn: Node3D = tr.get("trainer_node", null)
					_pin_node(tn, s_slots[idx], syaws[idx])
					var ap_s: AnimationPlayer = tr.get("anim_player", null)
					if ap_s != null and ap_s.has_animation("Idle"):
						ap_s.play("Idle")
					var comp_n: Node3D = tr.get("companion_container", null)
					_pin_node(comp_n, s_slots[idx] + Vector3(-1.05 if idx == 0 else 1.05, 0.0, 0.60), 0.2 if idx == 0 else -0.2)
			if _main.seoul_builder != null:
				for _s in range(14):
					_main.seoul_builder.step_world(0.08, _s, s_center, Vector3.ZERO, false)
			# Low upward-tilted hero camera framing BOTH Minjun's guitar case + Sora AND glowing swaying neon lanterns!
			_aim_cam(s_center + Vector3(0.0, 1.42, 5.8), s_center + Vector3(0.0, 1.65, -1.0), 48.0)
			_stage = 8
			_frame_wait = 10

		8:
			_save_shot("07_seoul_hongdae_swaying_lanterns_minjun_guitar.png")
			print("All 7 Metal 4.0 screenshots captured cleanly in: ", _out_dir)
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
