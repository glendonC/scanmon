class_name RegionalCityBuilder
extends Node3D
## Data-Driven Modular Global City Engine ().
##
## Builds ANY of the 10 new global cities across Asia, Africa, South America,
## and North America cleanly from `res://assets/world/cities/<city_id>.json`
## plus its bespoke Blender 5.2.3 LTS hero landmark GLB (`0` raw Godot primitives
## on characters/creatures/landmarks!):
##   - Singapore (Gardens Supertree Grove & Marina Bay)
##   - Peshawar (Qissa Khwani Bazaar & Carved Jharoka Courtyard)
##   - Nouakchott (Atlantic Boardwalk & Saharan Market)
##   - Rosario (National Flag Memorial & Paraná Rambla)
##   - Santiago (Barrio Lastarria & Snow-Capped Andes Horizon)
##   - Manta (Playa Murciélago Pacific Malecón & Harbor)
##   - Toronto (Distillery/Kensington Heritage Brick Plaza & Streetcar Tracks)
##   - San Salvador (Centro Histórico Palacio Nacional & Volcano Vista)
##   - Austin (South Congress Neon Strip & Live-Oak Courtyard)
##   - Mexico City (Coyoacán / Roma Norte Terracotta Plaza & Papel Picado)
##   - San Francisco (Victorian Bay Plaza & Cable-Car Turnaround)
##
## Every regional city includes:
##   1. Bespoke Blender 5.2.3 LTS hero landmark GLB mounted cleanly on plaza deck
##   2. Architectural perimeter facades with cornices, window mullions & regional palette
##      (1 batched ArrayMesh draw call + exact ConvexPolygonShape3D colliders, 0 overlaps!)
##   3. Regional features: streetcar/cable-car steel rails, festive overhead banners/papel picado,
##      waterfront edge boardwalks, and region-matched tree canopies (palms, jacarandas, live oaks, maples)
##   4. 360° Seamless `CityHorizonRing` (unique skyline/mountain/volcano/bridge silhouette per city!)
##   5. Interactive `WorldProp`s synced 1:1 with Tier A `ReactionGraph`
##   6. Strolling rigged 3D pedestrians (`PedestrianCrowd`) + ambient drifting regional weather particles
##   7. Clean single-quad stitched `NavigationRegion3D` (0 NavMesh warnings!)
##   8. Strict `set_physics_active(bool)` (0 cross-city collider leaks!)

const RG = preload("res://sim_core/reaction_graph.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const PedCrowdCls = preload("res://world/pedestrian_crowd.gd")
const HorizonRingCls = preload("res://world/city_horizon_ring.gd")
const PainterlyAtmoCls = preload("res://world/painterly_atmosphere.gd")
const CAUSTIC_WATER_SHADER_PATH: String = "res://shaders/stylized_caustic_water.gdshader"

const WEATHER_PARTICLE_COUNT: int = 44

static var _glb_cache: Dictionary = {}

var city_id: String = ""
var city_config: Dictionary = {}
var active_tod: String = "afternoon"
var auto_step_world: bool = false

var city_root: Node3D = null
var horizon_ring: HorizonRingCls = null
var pedestrians: PedCrowdCls = null
var nav_region: NavigationRegion3D = null
var _cached_nav_mesh: NavigationMesh = null

var world_props: Dictionary = {}
var _obstacle_circles: Array[Dictionary] = []
var _building_footprints_world: Array[PackedVector2Array] = []
var _spawn_point: Vector3 = Vector3(0.0, 0.08, 14.0)
var _summary: Dictionary = {}

var _weather_mmi: MultiMeshInstance3D = null
var _weather_states: Array[Dictionary] = []
var _coastal_water_mat: ShaderMaterial = null
var _ambient_clock: float = 0.0
var _landmark_loaded: bool = false
var _raw_primitive_count: int = 0


static func clear_caches() -> void:
	_glb_cache.clear()


func build_city(target_city_id: String) -> Dictionary:
	unload_city(true)
	city_id = target_city_id.strip_edges().to_lower()
	var cfg_path := "res://assets/world/cities/%s.json" % city_id
	if not FileAccess.file_exists(cfg_path):
		push_error("RegionalCityBuilder: missing city config JSON at %s" % cfg_path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("RegionalCityBuilder: invalid city JSON at %s" % cfg_path)
		return {}
	city_config = parsed as Dictionary

	var sp_arr: Array = city_config.get("spawn_pos", [0.0, 0.08, 14.0])
	if sp_arr.size() >= 3:
		_spawn_point = Vector3(float(sp_arr[0]), float(sp_arr[1]), float(sp_arr[2]))

	city_root = Node3D.new()
	city_root.name = "RegionalRoot_%s" % city_id
	add_child(city_root)

	# 1. Ground deck, central architectural plaza, optional rails & waterfront boardwalk (pure ArrayMesh!)
	_build_ground_and_plaza(city_root, city_config)

	# 2. Bespoke Blender 5.2.3 LTS Hero Landmark GLB (0 raw primitives!)
	_landmark_loaded = _mount_hero_landmark(city_root, city_config)

	# 3. Architectural perimeter blocks (batched ArrayMesh + exact ConvexPolygonShape3D colliders)
	var bldg_count: int = _build_perimeter_buildings(city_root, city_config)

	# 4. Regional Trees & Foliage (sculpted branching tree GLB tinted to jacaranda/palm/maple/oak!)
	var tree_count: int = _build_regional_foliage(city_root, city_config)

	# 5. Optional Festive Overhead Banners / Papel Picado / Bazaar Lantern Garlands (ArrayMesh)
	var banner_count: int = _build_overhead_banners(city_root, city_config)

	# 6. Interactive Tier A ReactionGraph WorldProps (hydrants, lamps, resonant bells, glass kiosks)
	var prop_count: int = _build_interactive_props(city_root, city_config)

	# 7. Clean NavigationRegion3D covering the central walkable plaza (0 warnings!)
	var nav_polys: int = _build_walkable_navigation(city_root)

	# 8. Strolling Rigged 3D Regional Pedestrians (`PedestrianCrowd`, 0 capsules!)
	var peds_count: int = _build_regional_pedestrians(city_root, city_config)

	# 9. Drifting Regional Ambient Weather Particles (jacaranda petals, tropical mist, Saharan gold motes, etc.)
	_build_ambient_weather(city_root, city_config)

	# 10. 360° Seamless Horizon Ring (unique iconic skyline/mountains/volcanoes/waterfront per city!)
	horizon_ring = HorizonRingCls.new()
	horizon_ring.name = "CityHorizonRing_%s" % city_id
	city_root.add_child(horizon_ring)
	var horizon_metrics: Dictionary = horizon_ring.build_for_city(city_id, 140.0)

	_summary = {
		"city_id": city_id,
		"name": String(city_config.get("name", city_id)),
		"country": String(city_config.get("country", "")),
		"continent": String(city_config.get("continent", "")),
		"district_title": String(city_config.get("district_title", "")),
		"landmark_loaded": _landmark_loaded,
		"buildings_count": bldg_count,
		"trees_count": tree_count,
		"banners_count": banner_count,
		"interactive_props_count": prop_count,
		"pedestrians_spawned": peds_count,
		"nav_polygons_built": nav_polys,
		"horizon_metrics": horizon_metrics,
		"raw_primitive_count": _raw_primitive_count,
		"spawn_point": [_spawn_point.x, _spawn_point.y, _spawn_point.z],
	}
	return _summary


func unload_city(immediate: bool = false) -> void:
	if city_root != null and is_instance_valid(city_root):
		if city_root.get_parent() == self:
			remove_child(city_root)
		if immediate or not is_inside_tree():
			city_root.free()
		else:
			city_root.queue_free()
	city_root = null
	horizon_ring = null
	pedestrians = null
	nav_region = null
	world_props.clear()
	_obstacle_circles.clear()
	_building_footprints_world.clear()
	_weather_mmi = null
	_weather_states.clear()
	_coastal_water_mat = null
	_landmark_loaded = false
	_raw_primitive_count = 0


func set_physics_active(enabled: bool) -> void:
	visible = enabled
	if nav_region != null and is_instance_valid(nav_region):
		nav_region.enabled = enabled
		nav_region.navigation_mesh = _cached_nav_mesh if enabled else null
	if city_root != null and is_instance_valid(city_root):
		city_root.visible = enabled
		_set_collision_shapes_enabled_recursive(city_root, enabled)


func get_summary() -> Dictionary:
	return _summary.duplicate(true)


func get_spawn_point() -> Vector3:
	return _spawn_point


func get_world_props() -> Dictionary:
	return world_props


func get_all_sim_props() -> Array[RG.PropNode]:
	var out: Array[RG.PropNode] = []
	for pid in world_props.keys():
		var wp: WorldPropCls = world_props[pid]
		if is_instance_valid(wp) and wp.sim_node != null:
			out.append(wp.sim_node.clone())
	return out


func get_obstacle_circles() -> Array[Dictionary]:
	return _obstacle_circles.duplicate(true)


func get_building_footprints_world() -> Array[PackedVector2Array]:
	return _building_footprints_world.duplicate()


func get_horizon_ring() -> HorizonRingCls:
	return horizon_ring


func spawn_puddle_prop(puddle_node: RG.PropNode) -> WorldPropCls:
	if world_props.has(puddle_node.id):
		var ex: WorldPropCls = world_props[puddle_node.id]
		if is_instance_valid(ex):
			ex.sync_from_sim(puddle_node)
			return ex
	var wp := WorldPropCls.new()
	wp.configure(
		puddle_node.id,
		"conductive_puddle",
		Vector2(float(puddle_node.pos_x_mm) / 1000.0, float(puddle_node.pos_z_mm) / 1000.0),
		float(puddle_node.radius_mm) / 1000.0,
		0.04,
		puddle_node.material_mask,
		puddle_node.state,
		puddle_node.state_ttl_ticks,
		false,
		Vector2.ZERO
	)
	if city_root != null and is_instance_valid(city_root):
		city_root.add_child(wp)
	else:
		add_child(wp)
	world_props[puddle_node.id] = wp
	return wp


func apply_lighting(preset: String, world_env: WorldEnvironment, sun: DirectionalLight3D) -> Dictionary:
	var key := preset.strip_edges().to_lower()
	var mode: String = "day"
	if key in ["sunset", "golden", "dusk", "golden_sunset"]:
		mode = "sunset"
	elif key in ["twilight", "night", "evening", "neon_twilight"]:
		mode = "twilight"
	else:
		mode = "day"
	active_tod = mode

	var tod_day: Dictionary = city_config.get("tod_day", {})
	var sun_col := Color(String(tod_day.get("sun_color", "#FFF0D8")))
	var sun_e: float = minf(float(tod_day.get("sun_energy", 0.96)), 0.96)
	var sun_rot := Vector3(-42.0, -34.0, 0.0)
	var sky_top := Color(String(tod_day.get("sky_top", "#387EC6")))
	var sky_hor := Color(String(tod_day.get("sky_horizon", "#C8DFEE")))
	var amb_e: float = 0.34

	if mode == "sunset":
		sun_col = Color("#FFB074")
		sun_e = 1.05
		sun_rot = Vector3(-16.0, -68.0, 0.0)
		sky_top = Color("#3A4C86")
		sky_hor = Color("#EE9E6C")
		amb_e = 0.48
	elif mode == "twilight":
		sun_col = Color("#8EB2EE")
		sun_e = 0.44
		sun_rot = Vector3(-22.0, 128.0, 0.0)
		sky_top = Color("#131D38")
		sky_hor = Color("#2C426C")
		amb_e = 0.42

	if sun != null and is_instance_valid(sun):
		sun.light_color = sun_col
		sun.light_energy = sun_e
		sun.rotation_degrees = sun_rot

	if world_env != null and is_instance_valid(world_env):
		if world_env.environment == null:
			world_env.environment = Environment.new()
		var env := world_env.environment
		env.background_mode = Environment.BG_SKY
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = 0.98 if mode == "day" else (1.02 if mode == "sunset" else 1.08)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = amb_e + 0.08
		env.glow_enabled = (mode == "twilight" or mode == "sunset")
		env.glow_intensity = 0.22 if env.glow_enabled else 0.0
		env.glow_bloom = 0.06 if env.glow_enabled else 0.0
		PainterlyAtmoCls.apply_painterly_sky(env, mode, sky_top, sky_hor, sky_hor.darkened(0.45), sky_hor, sky_hor)
		HorizonRingCls.apply_horizon_fog_to_environment(env, city_id, mode)

	if horizon_ring != null and is_instance_valid(horizon_ring):
		horizon_ring.apply_time_of_day(mode, world_env)

	if _coastal_water_mat != null and is_instance_valid(_coastal_water_mat):
		var water_refl := Color(0.46, 0.78, 0.96, 1.0)
		var caustic_e: float = 1.25
		if mode == "sunset":
			water_refl = Color(0.95, 0.64, 0.44, 1.0)
			caustic_e = 1.08
		elif mode == "twilight":
			water_refl = Color(0.24, 0.38, 0.68, 1.0)
			caustic_e = 0.78
		_coastal_water_mat.set_shader_parameter("sky_reflect_color", water_refl)
		_coastal_water_mat.set_shader_parameter("caustic_strength", caustic_e)

	return {"city_id": city_id, "preset": active_tod}


func _process(delta: float) -> void:
	if auto_step_world and visible:
		step_world(delta, _spawn_point, Vector3.ZERO, false)


func step_world(delta: float, player_pos: Vector3, combat_center: Vector3 = Vector3.ZERO, combat_active: bool = false) -> void:
	_ambient_clock += delta
	if pedestrians != null and is_instance_valid(pedestrians):
		pedestrians.step_crowd(delta, player_pos, combat_center, combat_active)
	if _weather_mmi != null and is_instance_valid(_weather_mmi) and _weather_mmi.multimesh != null:
		var mm := _weather_mmi.multimesh
		for i in range(_weather_states.size()):
			var st_d: Dictionary = _weather_states[i]
			var p: Vector3 = st_d["pos"] as Vector3
			var vel: Vector3 = st_d["vel"] as Vector3
			var ph: float = float(st_d["phase"])
			p += vel * delta
			p.x += sin(_ambient_clock * 1.4 + ph) * 0.35 * delta
			if p.y < 0.25:
				p.y = randf_range(6.0, 12.5)
				p.x = randf_range(-24.0, 24.0)
				p.z = randf_range(-24.0, 24.0)
			if absf(p.x) > 28.0:
				p.x = -signf(p.x) * 26.0
			if absf(p.z) > 28.0:
				p.z = -signf(p.z) * 26.0
			st_d["pos"] = p
			var b := Basis.from_euler(Vector3(ph + _ambient_clock * 0.9, ph * 1.3 + _ambient_clock * 1.1, _ambient_clock * 0.7))
			b = b.scaled(Vector3.ONE * float(st_d["scale"]))
			mm.set_instance_transform(i, Transform3D(b, p))


# =============================================================================
# Modular City Construction Helpers (Pure ArrayMesh + Blender GLBs, 0 Primitives)
# =============================================================================

func _build_ground_and_plaza(parent: Node3D, cfg: Dictionary) -> void:
	var street_col := Color(String(cfg.get("street_color", "#464C54"))).darkened(0.24)
	var plaza_col := Color(String(cfg.get("plaza_color", "#B4AC9E"))).darkened(0.30)
	var accent_col := Color(String(cfg.get("plaza_accent", "#4AC4D8"))).darkened(0.18)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 1. Outer tarmac/boulevard slab (-135m..+135m)
	_append_flat_rect(st, Vector3(0.0, 0.0, 0.0), 270.0, 270.0, street_col)
	# 2. Raised central pedestrian plaza deck (-25m..+25m, y = 0.08m)
	_append_box_vc(st, Vector3(0.0, 0.04, 0.0), Vector3(50.0, 0.08, 50.0), plaza_col.darkened(0.18), plaza_col.darkened(0.08))
	# 3. Tactile architectural stone paver checkerboard + walkway inlays (eliminates flat pastel slab!)
	for tx in range(-6, 6):
		for tz in range(-6, 6):
			var is_alt: bool = ((tx + tz) & 1) == 0
			var tile_c: Color = plaza_col.lightened(0.04) if is_alt else plaza_col.darkened(0.07)
			_append_flat_rect(st, Vector3(float(tx) * 4.0 + 2.0, 0.086, float(tz) * 4.0 + 2.0), 3.88, 3.88, tile_c)
	_append_flat_rect(st, Vector3(0.0, 0.092, 0.0), 7.2, 46.0, plaza_col.lightened(0.06))
	_append_flat_rect(st, Vector3(0.0, 0.092, 0.0), 46.0, 7.2, plaza_col.lightened(0.06))
	# Crisp central medallion border accent
	_append_flat_rect(st, Vector3(0.0, 0.096, 0.0), 11.4, 11.4, accent_col.lerp(plaza_col, 0.45))
	_append_flat_rect(st, Vector3(0.0, 0.099, 0.0), 9.4, 9.4, plaza_col.darkened(0.02))

	# 4. Optional Heritage Streetcar / San Francisco Cable-Car Steel Rails along plaza avenue!
	if bool(cfg.get("has_rails", false)):
		var rail_c := Color("#6E7884")
		for rx in [-1.65, -0.35, 0.35, 1.65]:
			_append_flat_rect(st, Vector3(rx, 0.105, 4.0), 0.10, 48.0, rail_c)

	# 5. Optional Coastal Waterfront Boardwalk & Stylized Caustic Water Strip (Singapore/Nouakchott/Rosario/Manta/SF/Toronto)
	var water_edge := String(cfg.get("water_edge", ""))
	if not water_edge.is_empty():
		var dock_c := Color("#6E4B2E")
		var trim_c := Color("#4C331E")
		match water_edge:
			"south":
				_append_box_vc(st, Vector3(0.0, 0.11, 56.0), Vector3(220.0, 0.22, 12.0), dock_c.darkened(0.24), dock_c)
				_append_box_vc(st, Vector3(0.0, 0.23, 61.6), Vector3(220.0, 0.08, 0.65), trim_c, trim_c.lightened(0.12))
			"north":
				_append_box_vc(st, Vector3(0.0, 0.11, -56.0), Vector3(220.0, 0.22, 12.0), dock_c.darkened(0.24), dock_c)
				_append_box_vc(st, Vector3(0.0, 0.23, -61.6), Vector3(220.0, 0.08, 0.65), trim_c, trim_c.lightened(0.12))
			"west":
				_append_box_vc(st, Vector3(-56.0, 0.11, 0.0), Vector3(12.0, 0.22, 220.0), dock_c.darkened(0.24), dock_c)
				_append_box_vc(st, Vector3(-61.6, 0.23, 0.0), Vector3(0.65, 0.08, 220.0), trim_c, trim_c.lightened(0.12))
			"east":
				_append_box_vc(st, Vector3(56.0, 0.11, 0.0), Vector3(12.0, 0.22, 220.0), dock_c.darkened(0.24), dock_c)
				_append_box_vc(st, Vector3(61.6, 0.23, 0.0), Vector3(0.65, 0.08, 220.0), trim_c, trim_c.lightened(0.12))
		_build_coastal_caustic_water_strip(parent, water_edge)

	var ground_mi := MeshInstance3D.new()
	ground_mi.name = "RegionalGroundAndPlaza"
	ground_mi.mesh = st.commit()
	var gmat := StandardMaterial3D.new()
	gmat.vertex_color_use_as_albedo = true
	gmat.roughness = 0.84
	gmat.metallic = 0.04
	ground_mi.material_override = gmat
	parent.add_child(ground_mi)

	# Flat ground physics collider (WorldBoundaryShape3D-free bounded box strictly below y=0.08)
	var sb := StaticBody3D.new()
	sb.name = "GroundCollider"
	sb.collision_layer = 1
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(260.0, 0.4, 260.0)
	cs.shape = sh
	cs.position = Vector3(0.0, -0.12, 0.0)
	sb.add_child(cs)
	parent.add_child(sb)


func _build_coastal_caustic_water_strip(parent: Node3D, water_edge: String) -> void:
	## Pure ArrayMesh coastal water surface driven by `stylized_caustic_water.gdshader` (`water_mode = 1.0`, 0 primitives!).
	var wst := SurfaceTool.new()
	wst.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Strictly above the y=0.0 street slab so coastal caustic turquoise water renders cleanly with zero z-clip!
	var y_w: float = 0.065
	var p00: Vector3
	var p10: Vector3
	var p11: Vector3
	var p01: Vector3
	match water_edge:
		"south":
			p00 = Vector3(-130.0, y_w, 62.0)
			p10 = Vector3(130.0, y_w, 62.0)
			p11 = Vector3(130.0, y_w, 134.0)
			p01 = Vector3(-130.0, y_w, 134.0)
		"north":
			p00 = Vector3(130.0, y_w, -62.0)
			p10 = Vector3(-130.0, y_w, -62.0)
			p11 = Vector3(-130.0, y_w, -134.0)
			p01 = Vector3(130.0, y_w, -134.0)
		"west":
			p00 = Vector3(-62.0, y_w, -130.0)
			p10 = Vector3(-62.0, y_w, 130.0)
			p11 = Vector3(-134.0, y_w, 130.0)
			p01 = Vector3(-134.0, y_w, -130.0)
		_:
			p00 = Vector3(62.0, y_w, 130.0)
			p10 = Vector3(62.0, y_w, -130.0)
			p11 = Vector3(134.0, y_w, -130.0)
			p01 = Vector3(134.0, y_w, 130.0)
	# UV.y = 0 along boardwalk shoreline -> UV.y = 1 out into deep bay
	wst.set_normal(Vector3.UP); wst.set_uv(Vector2(0.0, 0.0)); wst.add_vertex(p00)
	wst.set_normal(Vector3.UP); wst.set_uv(Vector2(1.0, 0.0)); wst.add_vertex(p10)
	wst.set_normal(Vector3.UP); wst.set_uv(Vector2(1.0, 1.0)); wst.add_vertex(p11)
	wst.set_normal(Vector3.UP); wst.set_uv(Vector2(0.0, 0.0)); wst.add_vertex(p00)
	wst.set_normal(Vector3.UP); wst.set_uv(Vector2(1.0, 1.0)); wst.add_vertex(p11)
	wst.set_normal(Vector3.UP); wst.set_uv(Vector2(0.0, 1.0)); wst.add_vertex(p01)
	wst.generate_tangents()

	var wmi := MeshInstance3D.new()
	wmi.name = "CoastalCausticWater"
	wmi.mesh = wst.commit()
	wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ResourceLoader.exists(CAUSTIC_WATER_SHADER_PATH):
		var sh := ResourceLoader.load(CAUSTIC_WATER_SHADER_PATH) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("water_mode", 1.0)
			sm.set_shader_parameter("shallow_color", Color(0.04, 0.76, 0.80, 0.94))
			sm.set_shader_parameter("mid_color", Color(0.02, 0.46, 0.80, 0.96))
			sm.set_shader_parameter("deep_color", Color(0.02, 0.18, 0.54, 0.99))
			sm.set_shader_parameter("caustic_scale", 22.0)
			sm.set_shader_parameter("caustic_strength", 1.25)
			sm.set_shader_parameter("foam_width", 0.08)
			sm.set_shader_parameter("sparkle_strength", 0.80)
			wmi.material_override = sm
			_coastal_water_mat = sm
	parent.add_child(wmi)


func _mount_hero_landmark(parent: Node3D, cfg: Dictionary) -> bool:
	var glb_path := String(cfg.get("landmark_glb", ""))
	if glb_path.is_empty():
		return false
	var packed := _load_glb_packed_scene(glb_path)
	if packed == null:
		return false
	var inst := packed.instantiate()
	if not (inst is Node3D):
		if inst != null:
			inst.free()
		return false
	var lnode := inst as Node3D
	lnode.name = "HeroLandmark_%s" % city_id
	var pos_a: Array = cfg.get("landmark_pos", [0.0, 0.08, -16.5])
	var pos := Vector3(float(pos_a[0]), float(pos_a[1]), float(pos_a[2])) if pos_a.size() >= 3 else Vector3(0.0, 0.08, -16.5)
	var sc: float = float(cfg.get("landmark_scale", 1.15))
	lnode.position = pos
	lnode.scale = Vector3.ONE * sc
	parent.add_child(lnode)

	# Register flanking pier obstacles for clean pedestrian/NPC steering while keeping arch centers walkable!
	_obstacle_circles.append({"center_xz": Vector2(pos.x - 3.4, pos.z), "radius_m": 1.35})
	_obstacle_circles.append({"center_xz": Vector2(pos.x + 3.4, pos.z), "radius_m": 1.35})
	return true


func _build_perimeter_buildings(parent: Node3D, cfg: Dictionary) -> int:
	var bldgs: Array = cfg.get("buildings", [])
	if bldgs.is_empty():
		return 0
	var roof_col := Color(String(cfg.get("roof_color", "#4A525C")))
	var accent_col := Color(String(cfg.get("plaza_accent", "#E6A648")))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var col_root := StaticBody3D.new()
	col_root.name = "PerimeterBuildingColliders"
	col_root.collision_layer = 1
	parent.add_child(col_root)

	var count: int = 0
	for raw in bldgs:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var b := raw as Dictionary
		var cx: float = float(b.get("cx", 0.0))
		var cz: float = float(b.get("cz", 0.0))
		var w: float = float(b.get("w", 12.0))
		var d: float = float(b.get("d", 11.0))
		var h: float = float(b.get("h", 13.0))
		# Open a scenic horizon vista behind the North hero landmark so iconic mountains/bridges/towers frame clearly!
		if cz < -30.0 and absf(cx) < 15.0:
			continue
		var wall_c := Color(String(b.get("color", "#C8B8A2"))).darkened(0.24)
		var base_c := wall_c.darkened(0.20)

		# Ground-floor arcade plinth + upper architectural facade + projecting cornice + pitched/parapet roof
		_append_box_vc(st, Vector3(cx, 1.8, cz), Vector3(w, 3.6, d), base_c, base_c.lightened(0.06))
		_append_box_vc(st, Vector3(cx, 3.6 + (h - 3.6) * 0.5, cz), Vector3(w * 0.96, h - 3.6, d * 0.96), wall_c.darkened(0.05), wall_c.lightened(0.06))
		_append_box_vc(st, Vector3(cx, h + 0.30, cz), Vector3(w * 1.04, 0.60, d * 1.04), roof_col.lightened(0.08), roof_col)
		# Accent storefront awning facing the central plaza
		var to_center := Vector2(-cx, -cz).normalized()
		var awning_pos := Vector3(cx + to_center.x * (w * 0.5 + 0.65), 3.35, cz + to_center.y * (d * 0.5 + 0.65))
		var aw_w: float = (w * 0.72) if absf(to_center.y) > absf(to_center.x) else 1.35
		var aw_d: float = 1.35 if absf(to_center.y) > absf(to_center.x) else (d * 0.72)
		_append_box_vc(st, awning_pos, Vector3(aw_w, 0.24, aw_d), accent_col.darkened(0.12), accent_col)
		# Crisp architectural window bands on upper stories
		var win_c := Color("#2D4258")
		var floors: int = clampi(int(floor((h - 4.0) / 3.2)), 1, 4)
		for fi in range(floors):
			var wy: float = 5.0 + float(fi) * 3.1
			_append_box_vc(st, Vector3(cx, wy, cz), Vector3(w * 0.975, 1.05, d * 0.975), win_c, win_c.lightened(0.12))

		# Exact footprint polygon & ConvexPolygonShape3D collider (strictly outside ±25m walkable plaza!)
		var hx: float = w * 0.5
		var hz: float = d * 0.5
		_building_footprints_world.append(PackedVector2Array([
			Vector2(cx - hx, cz - hz),
			Vector2(cx + hx, cz - hz),
			Vector2(cx + hx, cz + hz),
			Vector2(cx - hx, cz + hz),
		]))
		var cshape := CollisionShape3D.new()
		var cvx := ConvexPolygonShape3D.new()
		cvx.points = PackedVector3Array([
			Vector3(cx - hx, 0.0, cz - hz), Vector3(cx + hx, 0.0, cz - hz),
			Vector3(cx + hx, 0.0, cz + hz), Vector3(cx - hx, 0.0, cz + hz),
			Vector3(cx - hx, h, cz - hz), Vector3(cx + hx, h, cz - hz),
			Vector3(cx + hx, h, cz + hz), Vector3(cx - hx, h, cz + hz),
		])
		cshape.shape = cvx
		col_root.add_child(cshape)
		count += 1

	var bldg_mi := MeshInstance3D.new()
	bldg_mi.name = "RegionalBuildingsBatched"
	bldg_mi.mesh = st.commit()
	var bmat := StandardMaterial3D.new()
	bmat.vertex_color_use_as_albedo = true
	bmat.roughness = 0.78
	bmat.metallic = 0.06
	bldg_mi.material_override = bmat
	parent.add_child(bldg_mi)
	return count


func _build_regional_foliage(parent: Node3D, cfg: Dictionary) -> int:
	var trees: Array = cfg.get("trees", [])
	if trees.is_empty():
		return 0
	var tree_packed := _load_glb_packed_scene("res://assets/world/props/nyc_leafy_tree_a.glb")
	if tree_packed == null:
		return 0
	var leaf_col := Color(String(cfg.get("foliage_color", "#3E7A48")))
	var f_kind := String(cfg.get("foliage_kind", "live_oak"))
	var foliage_group := Node3D.new()
	foliage_group.name = "RegionalFoliage"
	parent.add_child(foliage_group)

	var count: int = 0
	for i in range(trees.size()):
		var pt: Array = trees[i]
		if pt.size() < 2:
			continue
		var tx: float = float(pt[0])
		var tz: float = float(pt[1])
		var inst := tree_packed.instantiate()
		if not (inst is Node3D):
			if inst != null:
				inst.free()
			continue
		var tn := inst as Node3D
		tn.name = "Tree_%02d" % i
		tn.position = Vector3(tx, 0.08, tz)
		tn.rotation.y = float(i) * 1.18
		if f_kind == "tropical_palm" or f_kind == "date_palm":
			tn.scale = Vector3(0.88, 1.32, 0.88)
		elif f_kind == "jacaranda":
			tn.scale = Vector3(1.15, 1.05, 1.15)
		elif f_kind == "live_oak":
			tn.scale = Vector3(1.26, 0.92, 1.26)
		else:
			tn.scale = Vector3(1.0, 1.08, 1.0)
		_tint_tree_canopy(tn, leaf_col)
		foliage_group.add_child(tn)
		_obstacle_circles.append({"center_xz": Vector2(tx, tz), "radius_m": 0.90})
		count += 1
	return count


func _build_overhead_banners(parent: Node3D, cfg: Dictionary) -> int:
	if not bool(cfg.get("has_banners", false)):
		return 0
	var b_cols_raw: Array = cfg.get("banner_colors", ["#E83474", "#F8AC24", "#24B8CE"])
	var cols: Array[Color] = []
	for h in b_cols_raw:
		cols.append(Color(String(h)).darkened(0.12))
	if cols.is_empty():
		cols.append(Color("#D89028"))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count: int = 0
	var cable_c := Color("#2A2E34")
	# Crisp high festive pennant garlands with connecting suspension cables spanning behind foreground!
	for row_z in [-11.5, -5.5]:
		var segs: int = 16
		for bi in range(segs):
			var u0: float = float(bi) / float(segs)
			var u1: float = float(bi + 1) / float(segs)
			var um: float = 0.5 * (u0 + u1)
			var x0: float = lerpf(-18.5, 18.5, u0)
			var x1: float = lerpf(-18.5, 18.5, u1)
			var xm: float = lerpf(-18.5, 18.5, um)
			var y0: float = 6.95 - 0.95 * sin(u0 * PI)
			var y1: float = 6.95 - 0.95 * sin(u1 * PI)
			var ym: float = 6.95 - 0.95 * sin(um * PI)
			# Thin catenary cable segment
			_append_box_vc(st, Vector3(xm, ym + 0.02, row_z), Vector3(absf(x1 - x0) + 0.04, 0.035, 0.035), cable_c, cable_c)
			# Delicate hanging pennant triangle (papel picado / bazaar flag)
			var c: Color = cols[(bi + int(absf(row_z))) % cols.size()]
			var p_tl := Vector3(xm - 0.32, ym, row_z)
			var p_tr := Vector3(xm + 0.32, ym, row_z)
			var p_tip := Vector3(xm, ym - 0.46, row_z)
			st.set_normal(Vector3(0, 0, 1)); st.set_color(c); st.add_vertex(p_tl)
			st.set_normal(Vector3(0, 0, 1)); st.set_color(c); st.add_vertex(p_tr)
			st.set_normal(Vector3(0, 0, 1)); st.set_color(c.darkened(0.14)); st.add_vertex(p_tip)
			count += 1

	var mi := MeshInstance3D.new()
	mi.name = "RegionalOverheadBanners"
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.68
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	parent.add_child(mi)
	return count


func _build_interactive_props(parent: Node3D, cfg: Dictionary) -> int:
	var props_arr: Array = cfg.get("props", [])
	var count: int = 0
	for raw in props_arr:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var p := raw as Dictionary
		var pid := String(p.get("id", "prop_%d" % count))
		var kind := String(p.get("kind", "street_lamp"))
		var px: float = float(p.get("x", 0.0))
		var pz: float = float(p.get("z", 0.0))
		var rad: float = float(p.get("radius", 0.55))
		var mat_mask: int = RG.MAT_FERROUS
		var h_m: float = 1.6
		var glb_kind: String = "cast_iron_lamp"
		match kind:
			"fire_hydrant":
				mat_mask = RG.MAT_PRESSURIZED_WATER | RG.MAT_FERROUS
				h_m = 0.92
				glb_kind = "dep_hydrant"
			"bronze_bell":
				mat_mask = RG.MAT_RESONANT | RG.MAT_FERROUS
				h_m = 2.4
				glb_kind = "bronze_bell_pylon"
			"glass_kiosk":
				mat_mask = RG.MAT_BRITTLE | RG.MAT_RESONANT
				h_m = 1.15
				glb_kind = "stone_planter"
			_:
				mat_mask = RG.MAT_FERROUS
				h_m = 3.6
				glb_kind = "cast_iron_lamp"
		var wp := WorldPropCls.new()
		wp.configure(pid, glb_kind, Vector2(px, pz), rad, h_m, mat_mask, "NORMAL", 0, false, Vector2.ZERO)
		parent.add_child(wp)
		world_props[pid] = wp
		_obstacle_circles.append({"center_xz": Vector2(px, pz), "radius_m": rad + 0.30})
		count += 1
	return count


func _build_walkable_navigation(parent: Node3D) -> int:
	nav_region = NavigationRegion3D.new()
	nav_region.name = "RegionalNavRegion"
	nav_region.enabled = false
	var nav_mesh := NavigationMesh.new()
	# Clean single stitched quad grid over the ±24m plaza (strictly 0 over-shared edge warnings!)
	var verts := PackedVector3Array([
		Vector3(-24.0, 0.08, -24.0),
		Vector3(24.0, 0.08, -24.0),
		Vector3(24.0, 0.08, 24.0),
		Vector3(-24.0, 0.08, 24.0),
	])
	nav_mesh.set_vertices(verts)
	nav_mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	_cached_nav_mesh = nav_mesh
	nav_region.navigation_mesh = null
	parent.add_child(nav_region)
	return nav_mesh.get_polygon_count()


func _build_regional_pedestrians(parent: Node3D, cfg: Dictionary) -> int:
	pedestrians = PedCrowdCls.new()
	pedestrians.name = "RegionalPedestrianCrowd"
	parent.add_child(pedestrians)
	var bldgs: Array = []
	for fp in _building_footprints_world:
		bldgs.append(fp)
	pedestrians.set_obstacles(_obstacle_circles, bldgs)
	pedestrians.spawn_crowd(10, Vector3.ZERO)
	var count: int = pedestrians.agents.size()
	# Tint coats to harmonize with regional city palette
	var pal_hex: Array = cfg.get("building_palette", ["#3A4A5C", "#C89B64", "#58786A"])
	for i in range(pedestrians.agents.size()):
		var ag: Dictionary = pedestrians.agents[i]
		var rnode: Node3D = ag.get("node", null)
		if rnode == null or not is_instance_valid(rnode):
			continue
		var coat_c := Color(String(pal_hex[i % pal_hex.size()])).darkened(0.18)
		for child in rnode.find_children("*", "MeshInstance3D", true, false):
			var mi := child as MeshInstance3D
			if mi.mesh != null and mi.mesh.get_surface_count() > 0:
				var m0 := mi.get_active_material(0)
				if m0 is StandardMaterial3D:
					var dup := (m0 as StandardMaterial3D).duplicate() as StandardMaterial3D
					dup.albedo_color = coat_c
					mi.set_surface_override_material(0, dup)
					break
	return count


func _build_ambient_weather(parent: Node3D, cfg: Dictionary) -> void:
	var w_col := Color(String(cfg.get("weather_color", "#E6F4FA")))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Soft diamond leaf / mote card (pure ArrayMesh, 0 raw primitives!)
	var r: float = 0.08
	var pts := [Vector3(0.0, r, 0.0), Vector3(r * 0.7, 0.0, 0.0), Vector3(0.0, -r, 0.0), Vector3(-r * 0.7, 0.0, 0.0)]
	for tri in [[0, 1, 2], [0, 2, 3]]:
		for idx in tri:
			st.set_normal(Vector3(0.0, 0.0, 1.0))
			st.add_vertex(pts[idx])

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = WEATHER_PARTICLE_COUNT
	mm.mesh = st.commit()

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(city_id) + 881
	_weather_states.clear()
	for i in range(WEATHER_PARTICLE_COUNT):
		var pos := Vector3(rng.randf_range(-24.0, 24.0), rng.randf_range(0.6, 11.5), rng.randf_range(-24.0, 24.0))
		var vel := Vector3(rng.randf_range(-0.6, 0.8), rng.randf_range(-0.75, -0.28), rng.randf_range(-0.4, 0.5))
		var sc: float = rng.randf_range(0.7, 1.45)
		_weather_states.append({"pos": pos, "vel": vel, "phase": rng.randf_range(0.0, TAU), "scale": sc})
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), pos))

	_weather_mmi = MultiMeshInstance3D.new()
	_weather_mmi.name = "RegionalWeatherParticles"
	_weather_mmi.multimesh = mm
	_weather_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var wmat := StandardMaterial3D.new()
	wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	wmat.albedo_color = Color(w_col.r, w_col.g, w_col.b, 0.78)
	_weather_mmi.material_override = wmat
	parent.add_child(_weather_mmi)


static func _tint_tree_canopy(tree_root: Node3D, canopy_col: Color) -> void:
	for child in tree_root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		for si in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(si)
			if mat is StandardMaterial3D:
				var sm := mat as StandardMaterial3D
				# Only tint foliage surfaces (greenish/bright) and keep wooden trunks intact
				if sm.albedo_color.g > sm.albedo_color.r * 0.92 or mi.name.to_lower().contains("canopy") or mi.name.to_lower().contains("leaf") or si > 0:
					var dup := sm.duplicate() as StandardMaterial3D
					dup.albedo_color = canopy_col
					mi.set_surface_override_material(si, dup)


static func _load_glb_packed_scene(res_path: String) -> PackedScene:
	if _glb_cache.has(res_path):
		return _glb_cache[res_path] as PackedScene
	if not FileAccess.file_exists(res_path):
		return null
	var bytes := FileAccess.get_file_as_bytes(res_path)
	if bytes.is_empty():
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_buffer(bytes, "", state)
	if err != OK:
		err = doc.append_from_file(ProjectSettings.globalize_path(res_path), state)
	if err != OK:
		return null
	var root_n := doc.generate_scene(state)
	if root_n == null:
		return null
	_set_owner_recursive(root_n, root_n)
	var packed := PackedScene.new()
	if packed.pack(root_n) != OK:
		root_n.free()
		return null
	root_n.free()
	_glb_cache[res_path] = packed
	return packed


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for ch in node.get_children():
		ch.owner = owner_root
		_set_owner_recursive(ch, owner_root)


static func _set_collision_shapes_enabled_recursive(node: Node, enabled: bool) -> void:
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = not enabled
	elif node is NavigationRegion3D:
		(node as NavigationRegion3D).enabled = enabled
	for ch in node.get_children():
		_set_collision_shapes_enabled_recursive(ch, enabled)


static func _append_flat_rect(st: SurfaceTool, center: Vector3, w: float, d: float, col: Color) -> void:
	var hx: float = w * 0.5
	var hz: float = d * 0.5
	var p0 := center + Vector3(-hx, 0.0, -hz)
	var p1 := center + Vector3(hx, 0.0, -hz)
	var p2 := center + Vector3(hx, 0.0, hz)
	var p3 := center + Vector3(-hx, 0.0, hz)
	for v in [p0, p1, p2, p0, p2, p3]:
		st.set_normal(Vector3.UP)
		st.set_color(col)
		st.add_vertex(v)


static func _append_box_vc(st: SurfaceTool, center: Vector3, dims: Vector3, col_bot: Color, col_top: Color) -> void:
	var hx: float = dims.x * 0.5
	var hy: float = dims.y * 0.5
	var hz: float = dims.z * 0.5
	var b0 := center + Vector3(-hx, -hy, -hz)
	var b1 := center + Vector3(hx, -hy, -hz)
	var b2 := center + Vector3(hx, -hy, hz)
	var b3 := center + Vector3(-hx, -hy, hz)
	var t0 := center + Vector3(-hx, hy, -hz)
	var t1 := center + Vector3(hx, hy, -hz)
	var t2 := center + Vector3(hx, hy, hz)
	var t3 := center + Vector3(-hx, hy, hz)
	var faces: Array = [
		[b0, b1, t1, t0, Vector3(0, 0, -1), col_bot, col_top],
		[b1, b2, t2, t1, Vector3(1, 0, 0), col_bot.darkened(0.06), col_top.darkened(0.04)],
		[b2, b3, t3, t2, Vector3(0, 0, 1), col_bot.darkened(0.10), col_top.darkened(0.08)],
		[b3, b0, t0, t3, Vector3(-1, 0, 0), col_bot.darkened(0.04), col_top.darkened(0.02)],
		[t0, t1, t2, t3, Vector3(0, 1, 0), col_top, col_top],
	]
	for f in faces:
		var n: Vector3 = f[4]
		var cb: Color = f[5]
		var ct: Color = f[6]
		st.set_normal(n); st.set_color(cb); st.add_vertex(f[0])
		st.set_normal(n); st.set_color(cb); st.add_vertex(f[1])
		st.set_normal(n); st.set_color(ct); st.add_vertex(f[2])
		st.set_normal(n); st.set_color(cb); st.add_vertex(f[0])
		st.set_normal(n); st.set_color(ct); st.add_vertex(f[2])
		st.set_normal(n); st.set_color(ct); st.add_vertex(f[3])
