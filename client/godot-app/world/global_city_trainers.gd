class_name GlobalCityTrainers
extends "res://world/nyc_npc_trainers.gd"
## Living Autonomous Global City NPC Trainers (Tokyo Shibuya & London Soho).
##
## Extends `NYCNPCTrainers` (which extends `Node3D`) so `GlobalCityTrainers` satisfies
## `TrainerDuelController` (`bind_npc_trainers`, `start_duel`, `TrainerCompanionAnchor`
## Lock-On, Perfect Dodge Witch-Time, Coherence Break, Victory & Rematch) 100% OUT OF THE BOX
## across ALL THREE GLOBAL CITIES: NYC, Tokyo Shibuya, and London Soho!
##
## Populates Tokyo, London & Seoul with flagship 22-bone rigged `hero_trainer.glb` Trainers
## paired with 6 bespoke city-native district accessory kits (`trainer_kenji_kit.glb`,
## `trainer_hana_kit.glb`, `trainer_arthur_kit.glb`, `trainer_priya_kit.glb`,
## `trainer_minjun_kit.glb`, `trainer_sora_kit.glb` - ZERO recycled pedestrians & ZERO raw
## primitives!) and live Pipeline 3B Scanmon companions assembled from `wave5_discovered_species.json`
## + `discovered_species_v1.json` + `golden_blueprints.json`:
##
## Tokyo - Shibuya Scramble (`city_id == "tokyo_shibuya"`):
## 1. Kenji + Sonacush -
##        Harajuku indigo/crimson streetwear jacket strolling Shibuya Scramble West Edge!
## 2. Hana + Lumenfacet (or Shutterhop fallback) -
##        Aoyama cream/rose coat near Hachiko Plaza & Sakura grove!
##
## London - Soho & Chinatown Courtyard (`city_id == "london_soho"`):
## 1. Arthur + Tockwind -
##        Classic British Savile Row navy/tweed trenchcoat near Chinatown Paifang & K6 Phone Box!
## 2. Priya + Strumhollow -
##        Burgundy/emerald Soho musician jacket outside "THE CROWN" Victorian pub!

const WAVE5_DISCOVERED_PATH: String = "res://assets/fixtures/wave5_discovered_species.json"
const WAVE11_DISCOVERED_PATH: String = "res://assets/fixtures/wave11_discovered_species.json"
const CityRegistryCls = preload("res://world/global_city_registry.gd")

const CITY_NYC: String = "nyc_manhattan_lower"
const CITY_TOKYO: String = "tokyo_shibuya"
const CITY_LONDON: String = "london_soho"
const CITY_SEOUL: String = "seoul_hongdae"

var active_city_id: String = CITY_TOKYO


# -----------------------------------------------------------------------------
# Fixture Loaders
# -----------------------------------------------------------------------------

static func load_wave5_discovered_species(path: String = WAVE5_DISCOVERED_PATH) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return []
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) == TYPE_DICTIONARY and (parsed as Dictionary).has("blueprints"):
		var arr: Variant = (parsed as Dictionary)["blueprints"]
		if typeof(arr) == TYPE_ARRAY:
			return arr as Array
	return []


static func load_wave5_fixture_data(path: String = WAVE5_DISCOVERED_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed as Dictionary
	return {}


static func normalize_city_id(raw_city_id: String) -> String:
	return CityRegistryCls.normalize_city_id(raw_city_id)


static func _load_regional_trainer_specs(city_id: String) -> Array[Dictionary]:
	var cfg_path := "res://assets/world/cities/%s.json" % city_id
	if not FileAccess.file_exists(cfg_path):
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var trainers_raw: Array = (parsed as Dictionary).get("trainers", [])
	var out: Array[Dictionary] = []
	for i in range(trainers_raw.size()):
		if typeof(trainers_raw[i]) != TYPE_DICTIONARY:
			continue
		var td: Dictionary = trainers_raw[i] as Dictionary
		var sp_a: Array = td.get("spawn_pos", [-9.0 if i == 0 else 9.0, 0.08, -6.0])
		var sp := Vector3(float(sp_a[0]), 0.0, float(sp_a[2])) if sp_a.size() >= 3 else Vector3(-9.0, 0.0, -6.0)
		var sign_x: float = -1.0 if i == 0 else 1.0
		out.append({
			"id": String(td.get("id", "trainer_%s_%d" % [city_id, i])),
			"name": String(td.get("name", "Scout")),
			"city_id": city_id,
			"role": String(td.get("role", "REGIONAL FIELD SCOUT")),
			"species_id": String(td.get("species_id", "species_glazebough")),
			"species_name": String(td.get("species_name", "Glazebough")),
			"fallback_species_id": "species_shutterhop",
			"fallback_species_name": "Shutterhop",
			"home_district": city_id,
			"secondary_district": "",
			"spawn_pos": sp,
			"walk_speed": 1.44 + float(i) * 0.08,
			"is_jogger": false,
			"height_m": 1.72 if i == 0 else 1.68,
			"beacon_color": Color(String(td.get("beacon_color", "#F5A642"))),
			"social_period_s": 13.2 + float(i) * 1.4,
			"initial_spar_cd": 4.5,
			"outfit": {
				"coat": Color(String(td.get("coat", "#2E5468"))),
				"scarf": Color(String(td.get("scarf", "#E6B24C"))),
				"trousers": Color(String(td.get("trousers", "#262C34"))),
				"shoes": Color("#342A24"),
				"skin": Color(String(td.get("skin", "#C89B7A"))),
				"hair": Color(String(td.get("hair", "#1E1918"))),
				"bag": Color(String(td.get("scarf", "#8C5A34"))).darkened(0.22),
			},
			"primary_waypoints": [
				sp,
				Vector3(sign_x * 6.5, 0.0, -10.5),
				Vector3(sign_x * 13.0, 0.0, -4.0),
				Vector3(sign_x * 9.5, 0.0, 5.5),
				Vector3(sign_x * 5.2, 0.0, 2.0),
			],
			"secondary_waypoints": [],
			"fallback_abilities": [
				{"channel": "Kinetic", "label": "Chassis Slam"},
				{"channel": "Optical", "label": "Aperture Glint"},
				{"channel": "Acoustic", "label": "Resonant Pulse"},
			],
		})
	return out


# -----------------------------------------------------------------------------
# Public Global City Spawning & Telemetry API
# -----------------------------------------------------------------------------

func get_active_city_id() -> String:
	return active_city_id


func spawn_for_city(
	city_id: String,
	blueprints: Array = [],
	discovered_bps: Array = [],
	obstacles: Array = [],
	bldg_polys: Array = []
) -> int:
	var norm_city: String = normalize_city_id(city_id)
	active_city_id = norm_city
	clear_trainers(true)

	# Delegate cleanly to base NYC ecosystem when requested for Manhattan!
	if norm_city == CITY_NYC:
		return spawn_trainers(blueprints, discovered_bps, obstacles, bldg_polys)

	var specs: Array[Dictionary] = []
	var rim_tint := Color("#CFE6FF")
	if norm_city == CITY_TOKYO:
		specs = PersonaCatalog.get_city_trainer_specs(CITY_TOKYO)
		rim_tint = Color("#FFD6E6")
	elif norm_city == CITY_LONDON:
		specs = PersonaCatalog.get_city_trainer_specs(CITY_LONDON)
		rim_tint = Color("#FFE7C4")
	elif norm_city == CITY_SEOUL:
		specs = PersonaCatalog.get_city_trainer_specs(CITY_SEOUL)
		rim_tint = Color("#FFDCA8")
	elif CityRegistryCls.is_regional_city(norm_city):
		specs = _load_regional_trainer_specs(norm_city)
		rim_tint = Color("#FFE6C8")
	else:
		push_warning("GlobalCityTrainers: unknown city_id '%s', no trainers spawned" % city_id)
		return 0

	if not obstacles.is_empty() or not bldg_polys.is_empty():
		set_obstacles(obstacles, bldg_polys)
	else:
		_obstacles_synced = false
		_ensure_obstacles_loaded()

	# Merge Opus-5.5 blueprints + caller discovered_bps + caller blueprints + base fixtures
	var catalog: Array = _build_merged_catalog(blueprints, discovered_bps)
	_cached_catalog = catalog.duplicate()
	var packed_human := _load_trainer_packed_scene()

	for idx in range(specs.size()):
		var spec: Dictionary = specs[idx]
		var tr_id: String = String(spec["id"])
		var tr_name: String = String(spec["name"])
		var sp_id: String = String(spec["species_id"])
		var sp_name: String = String(spec["species_name"])
		var fb_id: String = String(spec.get("fallback_species_id", ""))
		var fb_name: String = String(spec.get("fallback_species_name", ""))
		var beacon_col: Color = spec["beacon_color"] as Color
		var target_h: float = float(spec["height_m"])

		var bp: Dictionary = _find_blueprint(catalog, sp_id, sp_name)
		if bp.is_empty() and not fb_id.is_empty():
			bp = _find_blueprint(catalog, fb_id, fb_name)
		if bp.is_empty() and not catalog.is_empty():
			bp = catalog[idx % catalog.size()] as Dictionary

		var resolved_species_id: String = String(bp.get("species_id", sp_id)) if not bp.is_empty() else sp_id
		var resolved_species_name: String = String(bp.get("display_name", sp_name)) if not bp.is_empty() else sp_name

		var primary_wps: Array[Vector3] = _copy_waypoints(spec["primary_waypoints"])
		var secondary_wps: Array[Vector3] = _copy_waypoints(spec["secondary_waypoints"])
		var spawn_pt: Vector3 = spec["spawn_pos"] as Vector3
		var anchor_xz := Vector2(spawn_pt.x, spawn_pt.z)
		var start_pos: Vector3 = _resolve_clear_position(spawn_pt, anchor_xz)
		var next_wp: Vector3 = primary_wps[1 % primary_wps.size()] if primary_wps.size() > 1 else start_pos
		var init_dir: Vector3 = next_wp - start_pos
		init_dir.y = 0.0
		var init_fwd: Vector3 = init_dir.normalized() if init_dir.length_squared() > 0.001 else Vector3(0.0, 0.0, 1.0)
		var init_yaw: float = atan2(init_fwd.x, init_fwd.z)

		# 1. Trainer Root & Flagship 22-Bone Rigged NPC Avatar (`hero_trainer.glb` + bespoke district kit, ZERO primitives!)
		var trainer_root := Node3D.new()
		trainer_root.name = "Trainer_%s" % tr_name
		var tr_ground_y: float = get_city_ground_elevation_y(norm_city, start_pos)
		trainer_root.position = Vector3(start_pos.x, tr_ground_y, start_pos.z)
		trainer_root.rotation.y = init_yaw
		add_child(trainer_root)

		var human_info := _build_trainer_human_visual(
			trainer_root,
			idx,
			packed_human,
			target_h,
			spec["outfit"] as Dictionary,
			tr_id
		)

		# 2. Crisp Overhead 3D Nametag (`KENJI · SONACUSH`, `ARTHUR · TOCKWIND`, etc.)
		var tag_nodes := _build_overhead_nametag(trainer_root, tr_name, resolved_species_name, beacon_col, target_h)

		# 3. Live Pipeline 3B Scanmon Companion wrapped in TrainerCompanionAnchor
		#    so TrainerDuelController Lock-On & Perfect Dodge work identically!
		var comp_container := TrainerCompanionAnchor.new()
		comp_container.name = "Companion_%s_%s" % [tr_name, resolved_species_name]
		comp_container.trainer_id = tr_id
		comp_container.species_name = resolved_species_name
		var init_right := Vector3(init_fwd.z, 0.0, -init_fwd.x)
		var comp_start := _resolve_clear_position(
			start_pos - init_fwd * 1.55 + init_right * 0.92,
			anchor_xz
		)
		var comp_ground_y: float = get_city_ground_elevation_y(norm_city, comp_start)
		comp_container.position = Vector3(comp_start.x, comp_ground_y, comp_start.z)
		comp_container.rotation.y = init_yaw
		add_child(comp_container)

		var comp_driver: RigDriver = null
		if not bp.is_empty():
			comp_driver = Assembler.assemble_creature(bp, rim_tint)
			if comp_driver != null:
				comp_driver.name = "Pipeline3B_%s" % resolved_species_name
				comp_container.add_child(comp_driver)

		var emote_lbl := _build_floating_emote_label(comp_container, beacon_col)
		var abilities: Array[Dictionary] = _extract_blueprint_abilities(bp, spec["fallback_abilities"])

		var persona_d: Dictionary = PersonaCatalog.get_trainer_persona(tr_id)
		var bp_dom_mat: String = String(bp.get("taxonomy", {}).get("dominant_material", String(persona_d.get("dominant_material", "metal_alloy"))))

		var rec: Dictionary = {
			"id": tr_id,
			"name": tr_name,
			"city_id": norm_city,
			"role": String(spec.get("role", String(persona_d.get("role", "GLOBAL FIELD TRAINER")))),
			"species_id": resolved_species_id,
			"species_name": resolved_species_name,
			"dominant_material": bp_dom_mat,
			"default_squad_size": int(persona_d.get("default_squad_size", 2)),
			"recruited": _recruited_trainer_ids.has(tr_id),
			"blueprint": bp.duplicate(true),
			"home_district": String(spec["home_district"]),
			"secondary_district": String(spec["secondary_district"]),
			"on_secondary_route": false,
			"away_visit_timer": 0.0,
			"visit_return_timer": 0.0,
			"beacon_color": beacon_col,
			"walk_speed": float(spec["walk_speed"]),
			"is_jogger": bool(spec["is_jogger"]),
			"state": TrainerState.PATROL,
			"state_timer": 0.0,
			"social_timer": float(spec["social_period_s"]) - float(idx) * 1.4,
			"spar_cooldown": float(spec["initial_spar_cd"]),
			"spar_partner_idx": -1,
			"spar_is_leader": false,
			"spar_turn_timer": 0.0,
			"spar_turn_idx": 0,
			"spar_telegraph_sent": false,
			"spar_focus_pos": start_pos,
			"challenge_target_pos": start_pos,
			"pos": Vector3(start_pos.x, 0.0, start_pos.z),
			"vel": init_fwd * float(spec["walk_speed"]),
			"yaw": init_yaw,
			"comp_pos": Vector3(comp_start.x, 0.0, comp_start.z),
			"comp_vel": Vector3.ZERO,
			"comp_yaw": init_yaw,
			"comp_hop_timer": 2.2 + float(idx) * 0.65,
			"primary_waypoints": primary_wps,
			"secondary_waypoints": secondary_wps,
			"wp_index": 1 % maxi(primary_wps.size(), 1),
			"phase": float(idx) * 1.27,
			"abilities": abilities,
			"ability_cursor": 0,
			"trainer_node": trainer_root,
			"companion_container": comp_container,
			"companion_driver": comp_driver,
			"nametag_main": tag_nodes["main"],
			"nametag_accent": tag_nodes["accent"],
			"nametag_backdrop": tag_nodes["backdrop"],
			"nametag_backdrop_mat": tag_nodes["backdrop_mat"],
			"emote_label": emote_lbl,
			"emote_timer": 0.0,
			"emote_duration": 1.15,
			"emote_base_y": 1.32,
			"active_clip": String((human_info.get("clips", {}) as Dictionary).get("walk", "")),
			"anim_player": human_info.get("anim_player", null),
			"clips": human_info.get("clips", {}),
			"skeleton": human_info.get("skeleton", null),
			"bone_indices": human_info.get("bone_indices", {}),
			"uses_glb": bool(human_info.get("uses_glb", false)),
			"uses_hero_rig": bool(human_info.get("uses_hero_rig", false)),
			"npc_kit_loaded": bool(human_info.get("npc_kit_loaded", false)),
			"npc_kit_path": String(human_info.get("npc_kit_path", "")),
			"defeated": false,
			"duel_active": false,
			"duel_cheer_timer": 1.6,
			"duel_sideline_pos": Vector3(start_pos.x, 0.0, start_pos.z),
			"duel_cheer_phase": float(idx) * 0.92,
		}
		trainers.append(rec)

	return trainers.size()


func get_live_beacon_telemetry() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for tr in trainers:
		var t_name: String = String(tr["name"])
		var s_name: String = String(tr["species_name"])
		var defeated: bool = bool(tr.get("defeated", false))
		var prefix: String = "★ " if defeated else ""
		out.append({
			"id": String(tr["id"]),
			"city_id": String(tr.get("city_id", active_city_id)),
			"label": "%s%s · %s" % [prefix, t_name.to_upper(), s_name.to_upper()],
			"trainer_name": t_name,
			"species_id": String(tr.get("species_id", "")),
			"species_name": s_name,
			"pos": tr["pos"] as Vector3,
			"comp_pos": tr["comp_pos"] as Vector3,
			"color": Color("#FFD654") if defeated else (tr["beacon_color"] as Color),
			"state": _state_to_string(int(tr["state"])),
			"defeated": defeated,
			"duel_active": bool(tr.get("duel_active", false)),
			"kind": "trainer",
		})
	return out


func get_trainer_map_beacons() -> Array[Dictionary]:
	return get_live_beacon_telemetry()


# -----------------------------------------------------------------------------
# City-Aware Overrides (Keep Tokyo & London Obstacles & Patrols Clean!)
# -----------------------------------------------------------------------------

func _update_dynamic_district_visits(dt: float, player_pos: Vector3) -> void:
	if active_city_id == CITY_NYC and not _raid_rally_active and not _group_photo_active:
		super._update_dynamic_district_visits(dt, player_pos)


func _ensure_obstacles_loaded() -> void:
	if _obstacles_synced:
		return
	var p := get_parent()
	if p != null:
		var loader_name := (
			"WorldCitySwitcher" if active_city_id == CITY_TOKYO
			else "LondonCityBuilder" if active_city_id == CITY_LONDON
			else "SeoulCityBuilder" if active_city_id == CITY_SEOUL
			else "NYCChunkLoader"
		)
		var loader := p.get_node_or_null(loader_name)
		if loader != null and loader.has_method("get_obstacle_circles"):
			var circles: Array = loader.call("get_obstacle_circles")
			var bldgs: Array = loader.call("get_building_footprints_world") if loader.has_method("get_building_footprints_world") else []
			if not circles.is_empty() or not bldgs.is_empty():
				set_obstacles(circles, bldgs)
				return

	# Clean landmark-grounded fallback obstacles when run standalone/headless
	if active_city_id == CITY_TOKYO:
		_obstacles = [
			{"center_xz": Vector2(-24.0, 26.5), "radius_m": 1.35},   # Hachiko pedestal
			{"center_xz": Vector2(-17.5, 19.5), "radius_m": 0.90},   # Vending machine 01
			{"center_xz": Vector2(-19.5, 29.0), "radius_m": 0.85},   # Sakura tree 01
			{"center_xz": Vector2(-28.5, 29.5), "radius_m": 0.85},   # Sakura tree 02
		]
	elif active_city_id == CITY_LONDON:
		_obstacles = [
			{"center_xz": Vector2(-3.2, -21.5), "radius_m": 1.15},   # Chinatown Paifang west pillar
			{"center_xz": Vector2(3.2, -21.5), "radius_m": 1.15},    # Chinatown Paifang east pillar
			{"center_xz": Vector2(18.5, -17.5), "radius_m": 0.95},   # NE K6 Red Telephone Box
			{"center_xz": Vector2(-18.5, -17.5), "radius_m": 0.95},  # NW K6 Red Telephone Box
			{"center_xz": Vector2(-21.5, -14.5), "radius_m": 1.10},  # Pub planter bench west
		]
	elif active_city_id == CITY_SEOUL:
		_obstacles = [
			{"center_xz": Vector2(-3.1, -20.05), "radius_m": 0.65},  # Hanok Pavilion SW column
			{"center_xz": Vector2(3.1, -20.05), "radius_m": 0.65},   # Hanok Pavilion SE column
			{"center_xz": Vector2(-3.1, -22.95), "radius_m": 0.65},  # Hanok Pavilion NW column
			{"center_xz": Vector2(3.1, -22.95), "radius_m": 0.65},   # Hanok Pavilion NE column
			{"center_xz": Vector2(-16.2, 3.5), "radius_m": 2.05},    # Hongdae Busking Stage
			{"center_xz": Vector2(18.2, 2.5), "radius_m": 1.45},     # Pocha street-food cart
		]
	else:
		super._ensure_obstacles_loaded()
		return
	_obstacles_synced = true


static func _build_merged_catalog(blueprints: Array, discovered_bps: Array) -> Array:
	var catalog: Array = []
	var seen_ids: Dictionary = {}

	var append_unique := func(arr: Array) -> void:
		for item in arr:
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var d := item as Dictionary
			var sid: String = String(d.get("species_id", "")).to_lower()
			if not sid.is_empty() and seen_ids.has(sid):
				continue
			if not sid.is_empty():
				seen_ids[sid] = true
			catalog.append(d)

	# Priority 1: Caller-supplied discovered & base blueprints
	append_unique.call(discovered_bps)
	append_unique.call(blueprints)
	# Priority 2: Always guarantee Object-Chassis species, Opus 5.5 species, discovered & golden blueprints
	append_unique.call(load_wave5_discovered_species(WAVE11_DISCOVERED_PATH))
	append_unique.call(load_wave5_discovered_species())
	append_unique.call(UIKit.load_discovered_species())
	append_unique.call(Assembler.load_golden_blueprints())
	return catalog
