class_name WorldCitySwitcher
extends Node3D
## Multi-City World Renderer & City Switcher (Lane W3-5 - Tokyo: Shibuya Scramble & Cat Street).
##
## Proves Scanmon's `scanmon.world_chunk.v1` contract + Tier A 6x9 Reaction Graph scale
## seamlessly beyond Manhattan to completely different global cities. Loads and renders
## **Tokyo - Shibuya Scramble & Cat Street** inside child `TokyoWorldRoot` with:
##  - 5-way Shibuya Scramble diagonal zebra crosswalk plaza, wet-sheen Japanese tarmac,
##    raised pale-granite tactile sidewalks (`tenji` braille blocks), Hachiko Meeting Plaza,
##    Cat Street Boutique Promenade, and tranquil Pocket Shinto Shrine Courtyard;
##  - 38 multi-surface 64m sub-chunked PBR Shibuya glass/concrete & Cat Street cedar-concrete
##    buildings with stepped setbacks, flagship LED corner marquees, 20 vertical glowing
##    Tokyo neon blade signs (`tokyo_neon_sign_tower.glb`), and exact rotated colliders
##    (0 walkable-zone overlaps!);
##  - 42 `MultiMeshInstance3D` sculpted branching pink cherry-blossom trees
##    (`tokyo_sakura_tree.glb`) + 48 pre-allocated gently drifting pink sakura petals;
##  - 33 interactive `WorldProp` Tokyo props synced 1:1 with Tier A `ReactionGraph.PropNode`
##    (10 glowing beverage vending machines, 2 vermilion Torii gates with hanging bronze
##    Suzu bells, 1 Hachiko bronze Shiba statue on granite pedestal, 8 glass neon display
##    kiosks, 6 Japanese street hydrants, and 6 Tokyo Scramble utility/signal poles);
##  - 6 cruising glossy black/teal Tokyo Crown taxis (`tokyo_kei_taxi.glb`) & 12 strolling
##    rigged 3D Tokyo pedestrians (`PedestrianCrowd`);
##  - Dynamic `apply_time_of_day()` presets including **Electric Shibuya Neon Twilight**!

const RG = preload("res://sim_core/reaction_graph.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const PedCrowdCls = preload("res://world/pedestrian_crowd.gd")
const LondonBuilderCls = preload("res://world/london_city_builder.gd")
const SeoulBuilderCls = preload("res://world/seoul_city_builder.gd")
const HorizonRingCls = preload("res://world/city_horizon_ring.gd")
const PainterlyAtmoCls = preload("res://world/painterly_atmosphere.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")
const RegionalBuilderCls = preload("res://world/regional_city_builder.gd")

const CITY_NYC: String = "nyc_manhattan_lower"
const CITY_TOKYO: String = "tokyo_shibuya"
const CITY_LONDON: String = "london_soho"
const CITY_SEOUL: String = "seoul_hongdae"

const TOKYO_CHUNK_PATH: String = "res://assets/world/tokyo/tokyo_shibuya_0_0.world_chunk.v1.json"
const TOKYO_MANIFEST_PATH: String = "res://assets/world/tokyo/tokyo_manifest.v1.json"
const TOKYO_TEXTURE_DIR: String = "res://assets/world/tokyo/textures/"
const TOKYO_PROP_DIR: String = "res://assets/world/tokyo/props/"
const LONDON_CHUNK_PATH: String = "res://assets/world/london/london_soho_0_0.world_chunk.v1.json"
const SEOUL_CHUNK_PATH: String = "res://assets/world/seoul/seoul_hongdae_0_0.world_chunk.v1.json"

# 4 distinct Shibuya LED billboard graphics (ZERO adjacent pink-circle duplicates!)
const TOKYO_BILLBOARD_FILES: Array[String] = [
	"shibuya_led_billboard.png",
	"shibuya_led_billboard_02.png",
	"shibuya_led_billboard_03.png",
	"shibuya_led_billboard_04.png",
]
const TOKYO_MARQUEE_VARIANT_MAP: Dictionary = {
	"shibuya_qfront_flagship": 0,
	"shibuya_109_flagship": 1,
	"shibuya_magnet_corner": 2,
	"shibuya_mark_city_north": 3,
	"shibuya_centergai_east_01": 2,
	"shibuya_centergai_west_01": 3,
	"shibuya_modi_tower": 1,
	"shibuya_tower_records_hall": 0,
	"shibuya_station_west_annex": 1,
	"shibuya_scramble_square_east": 3,
}
const TOKYO_ASPHALT_TEX_ROUGHNESS_FLOOR: float = 0.40
const TOKYO_TWILIGHT_ASPHALT_ROUGHNESS_MULT: float = 0.68  # 0.40 * 0.68 = 0.272 >= 0.24 (kills sparkle noise!)

const SAKURA_PETAL_COUNT: int = 96

# Stylish Tokyo Shibuya pedestrian streetwear palette (muted editorial tones so Scanmon pop!)
const TOKYO_COAT_PALETTE: Array[Color] = [
	Color("#252D3D"),  # Shibuya midnight navy blazer
	Color("#C8BFA8"),  # Aoyama cream trench
	Color("#32363C"),  # Harajuku charcoal overshirt
	Color("#6A3D4B"),  # Daikanyama muted wine coat
	Color("#4B5F55"),  # Cat Street sage jacket
	Color("#887562"),  # Omotesando camel wool
	Color("#3D4B5E"),  # Indigo denim jacket
	Color("#5A5662"),  # Slate violet mac
]

static var _tex_cache: Dictionary = {}  # res_path -> ImageTexture
static var _mat_cache: Dictionary = {}  # cache_key -> StandardMaterial3D
static var _glb_cache: Dictionary = {}  # res_path -> PackedScene

var active_city_id: String = CITY_NYC
var active_time_of_day: String = "afternoon"
var auto_step_ambient: bool = true

var tokyo_world_root: Node3D = null
var tokyo_pedestrians: PedCrowdCls = null
var london_builder: LondonBuilderCls = null
var seoul_builder: SeoulBuilderCls = null
var regional_builders: Dictionary = {}  # city_id -> RegionalCityBuilder
var nav_region: NavigationRegion3D = null
var _tokyo_horizon_ring: HorizonRingCls = null

var world_props: Dictionary = {}  # prop_id -> WorldProp
var tree_sim_nodes: Array[RG.PropNode] = []
var walkable_zone_rects: Array[Rect2] = []
var subchunk_nodes: Dictionary = {}  # "sx_sy" -> MeshInstance3D
var load_stats: Dictionary = {}

var _spawn_position: Vector3 = Vector3(-12.5, 0.0, 15.5)
var _obstacle_circles: Array[Dictionary] = []
var _building_footprints_world: Array[PackedVector2Array] = []
var _collider_convex_count: int = 0
var _collider_concave_count: int = 0
var _collider_box_count: int = 0
var _distinct_marquee_variants_used: int = 0
var _asphalt_min_effective_roughness: float = 0.72

# Ambient animation & Time-of-Day dynamic visual state
var _taxis: Array[Dictionary] = []
var _petal_mmi: MultiMeshInstance3D = null
var _petal_states: Array[Dictionary] = []
var _petal_bounds: Rect2 = Rect2(-62.0, -68.0, 128.0, 126.0)
var _ambient_clock: float = 0.0

var _emissive_targets: Array[Dictionary] = []  # {"mat": StandardMaterial3D, "day": float, "sunset": float, "twilight": float, "pulse": float}
var _asphalt_mats: Array[StandardMaterial3D] = []
var _twilight_lights: Array[OmniLight3D] = []
var _sakura_canopy_mats: Array[StandardMaterial3D] = []


static func clear_asset_caches() -> void:
	_tex_cache.clear()
	_mat_cache.clear()
	_glb_cache.clear()


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		_set_owner_recursive(child, owner_root)


static func _load_texture(res_path: String) -> ImageTexture:
	if _tex_cache.has(res_path):
		return _tex_cache[res_path] as ImageTexture
	if not FileAccess.file_exists(res_path):
		return null
	var bytes := FileAccess.get_file_as_bytes(res_path)
	if bytes.is_empty():
		return null
	var img := Image.new()
	var err: Error = ERR_FILE_UNRECOGNIZED
	var low := res_path.to_lower()
	if low.ends_with(".png"):
		err = img.load_png_from_buffer(bytes)
	elif low.ends_with(".jpg") or low.ends_with(".jpeg"):
		err = img.load_jpg_from_buffer(bytes)
	elif low.ends_with(".webp"):
		err = img.load_webp_from_buffer(bytes)
	if err != OK:
		return null
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[res_path] = tex
	return tex


static func _load_pbr_material(
	cache_key: String,
	tex_stem: String,
	fallback_albedo: Color,
	fallback_roughness: float,
	tex_tint: Color = Color.WHITE,
	uv_scale: Vector3 = Vector3.ONE,
	normal_scale: float = 0.85,
	metallic: float = 0.05,
	use_emissive_map: bool = false,
	double_sided: bool = false
) -> StandardMaterial3D:
	if _mat_cache.has(cache_key):
		return _mat_cache[cache_key] as StandardMaterial3D

	var mat := StandardMaterial3D.new()
	mat.metallic = metallic
	mat.uv1_scale = uv_scale
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED if double_sided else BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	var alb_tex := _load_texture("%s%s_albedo.png" % [TOKYO_TEXTURE_DIR, tex_stem])
	var nrm_tex := _load_texture("%s%s_normal.png" % [TOKYO_TEXTURE_DIR, tex_stem])
	var rgh_tex := _load_texture("%s%s_roughness.png" % [TOKYO_TEXTURE_DIR, tex_stem])

	if alb_tex != null:
		mat.albedo_texture = alb_tex
		mat.albedo_color = tex_tint
	else:
		mat.albedo_color = fallback_albedo

	if nrm_tex != null:
		mat.normal_enabled = true
		mat.normal_texture = nrm_tex
		mat.normal_scale = normal_scale

	if rgh_tex != null:
		mat.roughness_texture = rgh_tex
		mat.roughness = 1.0
	else:
		mat.roughness = fallback_roughness

	if use_emissive_map:
		var emi_tex := _load_texture("%s%s_emissive.png" % [TOKYO_TEXTURE_DIR, tex_stem])
		if emi_tex != null:
			mat.emission_enabled = true
			mat.emission_texture = emi_tex
			mat.emission = Color.WHITE
			mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			mat.emission_energy_multiplier = 0.28

	_mat_cache[cache_key] = mat
	return mat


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
		var abs_path := ProjectSettings.globalize_path(res_path)
		err = doc.append_from_file(abs_path, state)
	if err != OK:
		push_warning("WorldCitySwitcher: GLTF load failed for %s (err=%d)" % [res_path, err])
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


static func _load_clamped_roughness_texture(res_path: String, min_roughness: float = TOKYO_ASPHALT_TEX_ROUGHNESS_FLOOR) -> ImageTexture:
	## Smooth & floor asphalt roughness maps so Twilight wet asphalt
	## keeps silky neon sheen without noisy 0.06 mirror-sparkle pixels!
	var cache_key := "%s#smooth_floor_%.2f" % [res_path, min_roughness]
	if _tex_cache.has(cache_key):
		return _tex_cache[cache_key] as ImageTexture
	if not FileAccess.file_exists(res_path):
		return null
	var bytes := FileAccess.get_file_as_bytes(res_path)
	if bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(bytes) != OK:
		return null
	# Downsample to 256x256 with bilinear filtering to kill high-frequency specular sparkle noise
	img.resize(256, 256, Image.INTERPOLATE_BILINEAR)
	if img.get_format() != Image.FORMAT_RGB8:
		img.convert(Image.FORMAT_RGB8)
	var data := img.get_data()
	var floor_u8: int = clampi(int(round(min_roughness * 255.0)), 64, 240)
	for i in range(0, data.size(), 3):
		var v: int = maxi(int(data[i]), floor_u8)
		data[i] = v
		data[i + 1] = v
		data[i + 2] = v
	var clean_img := Image.create_from_data(256, 256, false, Image.FORMAT_RGB8, data)
	clean_img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(clean_img)
	_tex_cache[cache_key] = tex
	return tex


func _process(delta: float) -> void:
	if not auto_step_ambient:
		return
	if active_city_id == CITY_TOKYO and tokyo_world_root != null and is_instance_valid(tokyo_world_root) and tokyo_world_root.visible:
		step_ambient(delta)
	elif active_city_id == CITY_LONDON and london_builder != null and is_instance_valid(london_builder) and london_builder.visible:
		step_ambient(delta)
	elif active_city_id == CITY_SEOUL and seoul_builder != null and is_instance_valid(seoul_builder) and seoul_builder.visible:
		step_ambient(delta)
	elif regional_builders.has(active_city_id):
		var rb: RegionalBuilderCls = regional_builders[active_city_id]
		if rb != null and is_instance_valid(rb) and rb.visible:
			step_ambient(delta)


func set_tokyo_physics_active(enabled: bool) -> void:
	## Toggle Tokyo visibility & all Tokyo StaticBody3D colliders cleanly ().
	if tokyo_world_root != null and is_instance_valid(tokyo_world_root):
		tokyo_world_root.visible = enabled
		_set_collision_shapes_enabled_recursive(tokyo_world_root, enabled)


func set_london_physics_active(enabled: bool) -> void:
	if london_builder != null and is_instance_valid(london_builder):
		london_builder.set_london_physics_active(enabled)


func set_seoul_physics_active(enabled: bool) -> void:
	if seoul_builder != null and is_instance_valid(seoul_builder):
		seoul_builder.set_seoul_physics_active(enabled)


func set_regional_physics_active(active_regional_id: String) -> void:
	for cid in regional_builders.keys():
		var rb: RegionalBuilderCls = regional_builders[cid]
		if rb != null and is_instance_valid(rb):
			rb.set_physics_active(String(cid) == active_regional_id)


func load_regional_city(target_city_id: String) -> Dictionary:
	var norm: String = normalize_city_id(target_city_id)
	var rb: RegionalBuilderCls = regional_builders.get(norm, null) as RegionalBuilderCls
	if rb == null or not is_instance_valid(rb):
		rb = RegionalBuilderCls.new()
		rb.name = "RegionalCity_%s" % norm
		rb.auto_step_world = false
		add_child(rb)
		regional_builders[norm] = rb
	if rb.get_world_props().is_empty():
		return rb.build_city(norm)
	return rb.get_summary()


func get_regional_builder(target_city_id: String) -> RegionalBuilderCls:
	var norm: String = normalize_city_id(target_city_id)
	return regional_builders.get(norm, null) as RegionalBuilderCls


func get_active_regional_builder() -> RegionalBuilderCls:
	return regional_builders.get(active_city_id, null) as RegionalBuilderCls


func count_inactive_city_colliders(nyc_loader: Node = null) -> int:
	## Gate Helper: Counts enabled CollisionShape3D across EVERY inactive city (MUST BE 0!).
	var leaked: int = 0
	if active_city_id != CITY_NYC and nyc_loader != null and is_instance_valid(nyc_loader):
		leaked += count_enabled_collision_shapes(nyc_loader)
	if active_city_id != CITY_TOKYO and tokyo_world_root != null and is_instance_valid(tokyo_world_root):
		leaked += count_enabled_collision_shapes(tokyo_world_root)
	if active_city_id != CITY_LONDON and london_builder != null and is_instance_valid(london_builder):
		leaked += count_enabled_collision_shapes(london_builder)
	if active_city_id != CITY_SEOUL and seoul_builder != null and is_instance_valid(seoul_builder):
		leaked += count_enabled_collision_shapes(seoul_builder)
	for cid in regional_builders.keys():
		if String(cid) != active_city_id:
			var rb: RegionalBuilderCls = regional_builders[cid]
			if rb != null and is_instance_valid(rb):
				leaked += count_enabled_collision_shapes(rb)
	return leaked


static func _set_collision_shapes_enabled_recursive(node: Node, enabled: bool) -> void:
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = not enabled
	elif node is NavigationRegion3D:
		(node as NavigationRegion3D).enabled = enabled
	for child in node.get_children():
		_set_collision_shapes_enabled_recursive(child, enabled)


static func count_enabled_collision_shapes(node: Node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	var count: int = 0
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is CollisionShape3D and not (cur as CollisionShape3D).disabled:
			count += 1
		for ch in cur.get_children():
			stack.append(ch)
	return count


static func normalize_city_id(raw_city_id: String) -> String:
	return CityRegistryCls.normalize_city_id(raw_city_id)


func load_london_soho() -> Dictionary:
	if london_builder == null or not is_instance_valid(london_builder):
		london_builder = LondonBuilderCls.new()
		london_builder.name = "LondonCityBuilder"
		london_builder.auto_step_world = false
		add_child(london_builder)
	if london_builder.get_world_props().is_empty():
		return london_builder.build_london_world(LONDON_CHUNK_PATH)
	return london_builder.get_summary()


func load_seoul_hongdae() -> Dictionary:
	if seoul_builder == null or not is_instance_valid(seoul_builder):
		seoul_builder = SeoulBuilderCls.new()
		seoul_builder.name = "SeoulCityBuilder"
		seoul_builder.auto_step_world = false
		add_child(seoul_builder)
	if seoul_builder.get_world_props().is_empty():
		return seoul_builder.build_seoul_world(SEOUL_CHUNK_PATH)
	return seoul_builder.get_summary()


func switch_city(city_id: String, ctx: Dictionary = {}) -> Dictionary:
	## Unified 4-city switcher (NYC, Tokyo Shibuya, London Soho, Seoul Hongdae) with
	## strict collider isolation (0 inactive colliders across all 4 cities!), player world
	## bounds updates, single-stepped ambient, and env.glow_enabled=false reset on sunlit NYC!
	var target: String = normalize_city_id(city_id)
	var nyc_loader: Node = ctx.get("nyc_loader", null)
	var ext_london: Node = ctx.get("london_builder", null)
	if ext_london is LondonBuilderCls:
		london_builder = ext_london as LondonBuilderCls
	var ext_seoul: Node = ctx.get("seoul_builder", null)
	if ext_seoul is SeoulBuilderCls:
		seoul_builder = ext_seoul as SeoulBuilderCls
	var player: Node = ctx.get("player", null)
	var world_env: WorldEnvironment = ctx.get("world_env", null) as WorldEnvironment
	var sun: DirectionalLight3D = ctx.get("sun", null) as DirectionalLight3D
	var tod: String = String(ctx.get("time_of_day", active_time_of_day))
	var theme_data: Dictionary = ctx.get("theme_data", {}) as Dictionary

	# Enforce single-stepped ambient (P1-7)
	auto_step_ambient = false
	if london_builder != null and is_instance_valid(london_builder):
		london_builder.auto_step_world = false
	if seoul_builder != null and is_instance_valid(seoul_builder):
		seoul_builder.auto_step_world = false

	# Ensure target global city is built before toggling physics
	var summary: Dictionary = {}
	var is_regional: bool = CityRegistryCls.is_regional_city(target)
	if target == CITY_TOKYO:
		if world_props.is_empty():
			summary = load_tokyo_shibuya(theme_data)
		else:
			summary = load_stats
	elif target == CITY_LONDON:
		summary = load_london_soho()
	elif target == CITY_SEOUL:
		summary = load_seoul_hongdae()
	elif is_regional:
		summary = load_regional_city(target)

	# Strict 15-city collider isolation: disable EVERY inactive city (0 cross-city collider leaks!)
	if nyc_loader != null and is_instance_valid(nyc_loader) and nyc_loader.has_method("set_world_active"):
		nyc_loader.call("set_world_active", target == CITY_NYC)
	set_tokyo_physics_active(target == CITY_TOKYO)
	set_london_physics_active(target == CITY_LONDON)
	set_seoul_physics_active(target == CITY_SEOUL)
	set_regional_physics_active(target if is_regional else "")
	visible = (target != CITY_NYC)
	active_city_id = target

	# Update player world bounds & spawn point cleanly
	var spawn_pos := Vector3(0.0, 0.0, 14.0)
	if target == CITY_TOKYO:
		spawn_pos = _spawn_position
	elif target == CITY_LONDON and london_builder != null:
		spawn_pos = london_builder.get_spawn_point()
	elif target == CITY_SEOUL and seoul_builder != null:
		spawn_pos = seoul_builder.get_spawn_point()
	elif is_regional and regional_builders.has(target):
		spawn_pos = (regional_builders[target] as RegionalBuilderCls).get_spawn_point()

	if player != null and is_instance_valid(player):
		if target == CITY_NYC:
			if player.has_method("reset_world_bounds"):
				player.call("reset_world_bounds")
			elif player.has_method("set_world_bounds"):
				player.call("set_world_bounds", -380.0, 380.0, -380.0, 380.0)
		else:
			if player.has_method("set_world_bounds"):
				player.call("set_world_bounds", -124.0, 124.0, -124.0, 124.0)
		if player is Node3D:
			(player as Node3D).global_position = spawn_pos + Vector3(0.0, 0.05, 0.0)

	# Apply city-appropriate lighting & reset env.glow_enabled = false on sunlit NYC return!
	if world_env != null or sun != null:
		if target == CITY_NYC:
			if nyc_loader != null and nyc_loader.has_method("apply_time_of_day"):
				nyc_loader.call("apply_time_of_day", tod, world_env, sun)
			if world_env != null and world_env.environment != null:
				var low_tod := tod.strip_edges().to_lower()
				if low_tod in ["", "day", "noon", "afternoon", "morning"]:
					world_env.environment.glow_enabled = false
		else:
			apply_time_of_day(tod, world_env, sun)

	return {
		"city_id": active_city_id,
		"spawn_position": spawn_pos,
		"summary": summary,
	}


# ---------------------------------------------------------------------------
# Public Multi-City Catalog & Query API
# ---------------------------------------------------------------------------

func get_available_cities(include_bonus_tokyo: bool = true) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spec in CityRegistryCls.get_all_cities(include_bonus_tokyo):
		var cid: String = String(spec.get("city_id", ""))
		var sp: Vector3 = _spawn_position if cid == CITY_TOKYO else (spec.get("spawn_pos", Vector3(0.0, 0.0, 14.0)) as Vector3)
		out.append({
			"city_id": cid,
			"name": String(spec.get("display_title", spec.get("name", cid))),
			"short_name": String(spec.get("name", cid)),
			"subtitle": String(spec.get("subtitle", "")),
			"district": cid,
			"country": String(spec.get("country", "")),
			"continent": String(spec.get("continent", "")),
			"flag": String(spec.get("flag", "")),
			"is_base_14": bool(spec.get("is_base_14", true)),
			"origin_wgs84": spec.get("origin_wgs84", {}),
			"spawn_position": sp,
			"default_time_of_day": String(spec.get("default_tod", "afternoon")),
			"accent_hex": String(spec.get("accent_hex", "#D9A736")),
			"chunk_path": String(spec.get("config_json", "")),
			"splat_path": String(spec.get("splat_path", "")),
		})
	return out


func get_cities_by_continent(include_bonus_tokyo: bool = true) -> Dictionary:
	return CityRegistryCls.get_cities_by_continent(include_bonus_tokyo)


func get_tokyo_polish_audit() -> Dictionary:
	return {
		"distinct_billboards_used": _distinct_marquee_variants_used,
		"asphalt_tex_roughness_floor": TOKYO_ASPHALT_TEX_ROUGHNESS_FLOOR,
		"twilight_asphalt_roughness_mult": TOKYO_TWILIGHT_ASPHALT_ROUGHNESS_MULT,
		"twilight_effective_roughness_floor": TOKYO_ASPHALT_TEX_ROUGHNESS_FLOOR * TOKYO_TWILIGHT_ASPHALT_ROUGHNESS_MULT,
		"current_min_effective_roughness": _asphalt_min_effective_roughness,
	}


func get_city_info(city_id: String) -> Dictionary:
	for c in get_available_cities():
		if String(c.get("city_id", "")) == city_id:
			return c
	return {}


func get_active_city_id() -> String:
	return active_city_id


func get_active_time_of_day() -> String:
	return active_time_of_day


func get_spawn_position() -> Vector3:
	return _spawn_position


func get_all_sim_props() -> Array[RG.PropNode]:
	var out: Array[RG.PropNode] = []
	for pid in world_props.keys():
		var wp: WorldPropCls = world_props[pid]
		if is_instance_valid(wp) and wp.sim_node != null:
			out.append(wp.sim_node.clone())
	for tn in tree_sim_nodes:
		out.append(tn.clone())
	return out


func get_world_props() -> Dictionary:
	return world_props


func get_obstacle_circles() -> Array[Dictionary]:
	return _obstacle_circles.duplicate(true)


func get_building_footprints_world() -> Array[PackedVector2Array]:
	return _building_footprints_world.duplicate()


func count_walkable_collider_overlaps() -> int:
	var overlaps: int = _collider_box_count
	for r in walkable_zone_rects:
		var inset_x: float = minf(0.15, r.size.x * 0.25)
		var inset_y: float = minf(0.15, r.size.y * 0.25)
		var samples: Array[Vector2] = [
			r.get_center(),
			Vector2(r.position.x + inset_x, r.position.y + inset_y),
			Vector2(r.end.x - inset_x, r.position.y + inset_y),
			Vector2(r.end.x - inset_x, r.end.y - inset_y),
			Vector2(r.position.x + inset_x, r.end.y - inset_y),
		]
		var hit := false
		for ring in _building_footprints_world:
			for pt in samples:
				if Geometry2D.is_point_in_polygon(pt, ring):
					hit = true
					break
			if hit:
				break
		if hit:
			overlaps += 1
	return overlaps


func get_collider_audit() -> Dictionary:
	return {
		"exact_convex_count": _collider_convex_count,
		"exact_concave_count": _collider_concave_count,
		"legacy_box_count": _collider_box_count,
		"walkable_overlaps": count_walkable_collider_overlaps(),
	}


func spawn_puddle_prop(puddle_node: RG.PropNode) -> WorldPropCls:
	if world_props.has(puddle_node.id):
		var existing: WorldPropCls = world_props[puddle_node.id]
		if is_instance_valid(existing):
			existing.sync_from_sim(puddle_node)
			return existing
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
	var parent_n: Node3D = tokyo_world_root if (tokyo_world_root != null and is_instance_valid(tokyo_world_root)) else self
	parent_n.add_child(wp)
	world_props[puddle_node.id] = wp
	return wp


func unload_tokyo_shibuya() -> void:
	if tokyo_world_root != null and is_instance_valid(tokyo_world_root):
		if tokyo_world_root.get_parent() == self:
			remove_child(tokyo_world_root)
		tokyo_world_root.queue_free()
	tokyo_world_root = null
	tokyo_pedestrians = null
	nav_region = null
	world_props.clear()
	tree_sim_nodes.clear()
	walkable_zone_rects.clear()
	subchunk_nodes.clear()
	_obstacle_circles.clear()
	_building_footprints_world.clear()
	_taxis.clear()
	_petal_mmi = null
	_petal_states.clear()
	_emissive_targets.clear()
	_asphalt_mats.clear()
	_twilight_lights.clear()
	_sakura_canopy_mats.clear()
	_collider_convex_count = 0
	_collider_concave_count = 0
	_collider_box_count = 0
	active_city_id = CITY_NYC


# ---------------------------------------------------------------------------
# Main Tokyo - Shibuya Scramble & Cat Street World Builder
# ---------------------------------------------------------------------------

func load_tokyo_shibuya(theme_data: Dictionary = {}) -> Dictionary:
	unload_tokyo_shibuya()

	var chunk_text := FileAccess.get_file_as_string(TOKYO_CHUNK_PATH)
	if chunk_text.is_empty():
		push_error("WorldCitySwitcher: Failed to read Tokyo chunk JSON at %s" % TOKYO_CHUNK_PATH)
		return {}
	var parsed_chunk: Variant = JSON.parse_string(chunk_text)
	if typeof(parsed_chunk) != TYPE_DICTIONARY:
		push_error("WorldCitySwitcher: Invalid Tokyo chunk JSON dictionary at %s" % TOKYO_CHUNK_PATH)
		return {}
	var chunk_data: Dictionary = parsed_chunk

	var manifest_data: Dictionary = {}
	var manifest_text := FileAccess.get_file_as_string(TOKYO_MANIFEST_PATH)
	if not manifest_text.is_empty():
		var parsed_m: Variant = JSON.parse_string(manifest_text)
		if typeof(parsed_m) == TYPE_DICTIONARY:
			manifest_data = parsed_m

	var sp_arr: Array = manifest_data.get("spawn_position", [-12.5, 0.0, 15.5])
	if sp_arr.size() >= 3:
		_spawn_position = Vector3(float(sp_arr[0]), float(sp_arr[1]), float(sp_arr[2]))

	var pb_arr: Array = manifest_data.get("sakura_petal_bounds_xz", [-62.0, -68.0, 66.0, 58.0])
	if pb_arr.size() >= 4:
		_petal_bounds = Rect2(
			float(pb_arr[0]),
			float(pb_arr[1]),
			float(pb_arr[2]) - float(pb_arr[0]),
			float(pb_arr[3]) - float(pb_arr[1])
		)

	tokyo_world_root = Node3D.new()
	tokyo_world_root.name = "TokyoWorldRoot"
	add_child(tokyo_world_root)

	var chunk_size_m: float = float(chunk_data.get("chunk_size_m", 256))
	var buildings: Array = chunk_data.get("buildings", [])
	var parks: Array = chunk_data.get("parks", [])
	var props_arr: Array = chunk_data.get("props", [])
	var zones_arr: Array = chunk_data.get("walkable_zones", [])
	var building_meta: Dictionary = manifest_data.get("building_meta", {})
	var prop_meta: Dictionary = manifest_data.get("prop_meta", {})

	# 1. Shibuya Scramble 5-Way Diagonal Crosswalk Plaza, Wet Tarmac, Tactile Sidewalks, Hachiko & Shrine
	_build_shibuya_ground_and_plazas(tokyo_world_root, chunk_size_m, buildings, parks, theme_data)

	# 2. 38 Multi-Surface 64m PBR Building Sub-Chunks, Architectural Setbacks, LED Marquees & Exact Colliders
	var subchunk_count: int = _build_tokyo_building_subchunks(tokyo_world_root, buildings, building_meta)

	# 3. 20 Glowing Vertical Tokyo Architectural Blade Signs mounted flush on Shibuya corner facades
	var neon_signs_spec: Array = manifest_data.get("facade_neon_signs", [])
	var mounted_signs_count: int = _build_facade_neon_signs(tokyo_world_root, neon_signs_spec)

	# 4. Interactive Physical-Reaction Tokyo WorldProps + 42 MultiMesh Sculpted Sakura Cherry Trees
	var prop_counts: Dictionary = _build_tokyo_props_and_sakura(tokyo_world_root, props_arr, prop_meta)

	# 5. 48 Pre-Allocated Gently Drifting Pink Sakura Petals (MultiMeshInstance3D)
	_build_drifting_sakura_petals(tokyo_world_root)

	# 6. 6 Cruising Glossy Black/Teal Tokyo Crown Taxis (`tokyo_kei_taxi.glb`)
	var taxi_routes: Array = manifest_data.get("taxi_routes", [])
	var taxis_spawned: int = _build_tokyo_taxis(tokyo_world_root, taxi_routes)

	# 7. Stitched Shared-Vertex NavigationRegion3D strictly from walkable_zones
	var nav_info: Dictionary = _build_walkable_navigation(tokyo_world_root, zones_arr)

	# 8. 12 Strolling Rigged 3D Tokyo Pedestrians (`PedestrianCrowd` steered around Tokyo obstacles!)
	var peds_spawned: int = _build_tokyo_pedestrians(tokyo_world_root)

	# 9. Distant Atmospheric Tokyo Skyline Backdrop Ring (Tokyo Skytree, Tokyo Tower, Mt. Fuji + 360° apron!)
	_build_distant_tokyo_skyline(tokyo_world_root)
	var tokyo_horizon := HorizonRingCls.new()
	tokyo_horizon.name = "TokyoHorizonRing"
	tokyo_world_root.add_child(tokyo_horizon)
	tokyo_horizon.build_for_city(CITY_TOKYO, 142.0)
	_tokyo_horizon_ring = tokyo_horizon

	# 10. Atmospheric Shibuya Corner Twilight Lights (disabled in sunlit daytime, ignite in Sunset/Twilight!)
	_build_twilight_accent_lights(tokyo_world_root)

	active_city_id = CITY_TOKYO
	load_stats = {
		"city_id": CITY_TOKYO,
		"chunk_id": String(chunk_data.get("chunk_id", "tokyo_shibuya_0_0")),
		"district": String(chunk_data.get("district", "tokyo_shibuya_scramble_cat_street")),
		"buildings_count": buildings.size(),
		"subchunk_meshes_count": subchunk_count,
		"facade_neon_signs_count": mounted_signs_count,
		"interactive_props_count": world_props.size(),
		"sakura_trees_count": tree_sim_nodes.size(),
		"sakura_petals_count": SAKURA_PETAL_COUNT,
		"taxis_spawned": taxis_spawned,
		"pedestrians_spawned": peds_spawned,
		"prop_breakdown": prop_counts,
		"nav_polygons_built": int(nav_info.get("polygons", 0)),
		"nav_stitched_edges": int(nav_info.get("stitched_edges", 0)),
		"walkable_collider_overlaps": count_walkable_collider_overlaps(),
		"spawn_position": [_spawn_position.x, _spawn_position.y, _spawn_position.z],
	}
	return load_stats


# ---------------------------------------------------------------------------
# Time-of-Day & Electric Shibuya Neon Twilight System
# ---------------------------------------------------------------------------

func apply_time_of_day(preset: String, world_env: WorldEnvironment, sun: DirectionalLight3D) -> void:
	if active_city_id == CITY_LONDON and london_builder != null and is_instance_valid(london_builder):
		london_builder.apply_lighting(preset, world_env, sun)
		active_time_of_day = london_builder.active_lighting_preset
		return
	if active_city_id == CITY_SEOUL and seoul_builder != null and is_instance_valid(seoul_builder):
		seoul_builder.apply_lighting(preset, world_env, sun)
		active_time_of_day = seoul_builder.active_lighting_preset
		return
	if regional_builders.has(active_city_id):
		var rb: RegionalBuilderCls = regional_builders[active_city_id]
		if rb != null and is_instance_valid(rb):
			rb.apply_lighting(preset, world_env, sun)
			active_time_of_day = rb.active_tod
			return

	var key := preset.strip_edges().to_lower()
	var mode: String = "afternoon"
	if key in ["morning", "tokyo_morning", "dawn"]:
		mode = "morning"
	elif key in ["sunset", "golden_sunset", "dusk", "golden"]:
		mode = "sunset"
	elif key in ["twilight", "shibuya_twilight", "neon_twilight", "night", "electric_twilight"]:
		mode = "twilight"
	else:
		mode = "afternoon"
	active_time_of_day = mode

	var env: Environment = null
	if world_env != null:
		if world_env.environment == null:
			world_env.environment = Environment.new()
		env = world_env.environment

	var sky_mat: ProceduralSkyMaterial = null
	if env != null:
		if env.sky == null:
			env.sky = Sky.new()
		if env.sky.sky_material is ProceduralSkyMaterial:
			sky_mat = env.sky.sky_material as ProceduralSkyMaterial
		else:
			sky_mat = ProceduralSkyMaterial.new()
			env.sky.sky_material = sky_mat
		env.background_mode = Environment.BG_SKY
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.tonemap_mode = Environment.TONE_MAPPER_ACES

	match mode:
		"morning":
			if sun != null:
				sun.light_color = Color("#FFEFD6")
				sun.light_energy = 1.12
				sun.rotation_degrees = Vector3(-28.0, 58.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#548CD0")
				sky_mat.sky_horizon_color = Color("#E0D6E2")
				sky_mat.sky_curve = 0.22
				sky_mat.ground_bottom_color = Color("#646872")
				sky_mat.ground_horizon_color = Color("#BAC0CE")
			if env != null:
				env.ambient_light_color = Color("#92AACB")
				env.ambient_light_energy = 0.46
				env.tonemap_exposure = 0.95
				env.fog_enabled = true
				env.fog_light_color = Color("#D8D2DD")
				env.fog_density = 0.0012
				env.glow_enabled = false
			_apply_tokyo_surface_mood("day", 0.74, 0.0)

		"afternoon":
			if sun != null:
				sun.light_color = Color("#FFF4E4")
				sun.light_energy = 1.20
				sun.rotation_degrees = Vector3(-44.0, 32.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#397DC8")
				sky_mat.sky_horizon_color = Color("#C0D6EA")
				sky_mat.sky_curve = 0.20
				sky_mat.ground_bottom_color = Color("#686C74")
				sky_mat.ground_horizon_color = Color("#AEBECE")
			if env != null:
				env.ambient_light_color = Color("#7E9CC0")
				env.ambient_light_energy = 0.45
				env.tonemap_exposure = 0.94
				env.fog_enabled = true
				env.fog_light_color = Color("#BED6EA")
				env.fog_density = 0.00095
				env.glow_enabled = true
				env.glow_intensity = 0.16
				env.glow_strength = 0.36
				env.glow_bloom = 0.05
				env.glow_hdr_threshold = 1.28
			_apply_tokyo_surface_mood("day", 0.80, 0.0)

		"sunset":
			if sun != null:
				sun.light_color = Color("#FFA868")
				sun.light_energy = 1.18
				sun.rotation_degrees = Vector3(-16.0, -48.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#364A88")
				sky_mat.sky_horizon_color = Color("#E88E6C")
				sky_mat.sky_curve = 0.26
				sky_mat.ground_bottom_color = Color("#423A4A")
				sky_mat.ground_horizon_color = Color("#B57468")
			if env != null:
				env.ambient_light_color = Color("#947490")
				env.ambient_light_energy = 0.46
				env.tonemap_exposure = 0.97
				env.fog_enabled = true
				env.fog_light_color = Color("#D08878")
				env.fog_density = 0.0014
				env.glow_enabled = true
				env.glow_intensity = 0.44
				env.glow_strength = 0.68
				env.glow_bloom = 0.14
				env.glow_hdr_threshold = 0.98
			_apply_tokyo_surface_mood("sunset", 0.68, 0.55)

		"twilight":
			# Electric Shibuya Neon Twilight: deep Tokyo indigo sky + vivid glowing neon & wet asphalt!
			if sun != null:
				sun.light_color = Color("#82A6F2")
				sun.light_energy = 0.48
				sun.rotation_degrees = Vector3(-34.0, -24.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#0C1230")
				sky_mat.sky_horizon_color = Color("#2C2258")
				sky_mat.sky_curve = 0.24
				sky_mat.ground_bottom_color = Color("#121426")
				sky_mat.ground_horizon_color = Color("#282048")
			if env != null:
				env.ambient_light_color = Color("#4A5C98")
				env.ambient_light_energy = 0.48
				env.tonemap_exposure = 1.05
				env.fog_enabled = true
				env.fog_light_color = Color("#242048")
				env.fog_density = 0.0022
				env.glow_enabled = true
				env.glow_intensity = 0.72
				env.glow_strength = 0.92
				env.glow_bloom = 0.24
				env.glow_hdr_threshold = 0.88
			_apply_tokyo_surface_mood("twilight", TOKYO_TWILIGHT_ASPHALT_ROUGHNESS_MULT, 1.0)

	if env != null and sky_mat != null:
		PainterlyAtmoCls.apply_painterly_sky(env, mode, sky_mat.sky_top_color, sky_mat.sky_horizon_color, sky_mat.ground_bottom_color, sky_mat.ground_horizon_color, env.fog_light_color)
	if _tokyo_horizon_ring != null and is_instance_valid(_tokyo_horizon_ring):
		_tokyo_horizon_ring.apply_time_of_day(mode, null)


func _apply_tokyo_surface_mood(bucket: String, asphalt_rough: float, light_factor: float) -> void:
	for item in _emissive_targets:
		var mat: StandardMaterial3D = item["mat"]
		if not is_instance_valid(mat):
			continue
		var energy: float = float(item.get(bucket, item.get("day", 0.5)))
		mat.emission_enabled = energy > 0.01
		mat.emission_energy_multiplier = energy
		item["active_base"] = energy

	# Keep wet-asphalt effective roughness >= 0.24 & soften normal_scale in Twilight
	# to kill specular mirror-sparkle noise while keeping smooth neon sheen!
	var clamped_mult: float = maxf(asphalt_rough, TOKYO_TWILIGHT_ASPHALT_ROUGHNESS_MULT)
	_asphalt_min_effective_roughness = clamped_mult * TOKYO_ASPHALT_TEX_ROUGHNESS_FLOOR
	for amat in _asphalt_mats:
		if is_instance_valid(amat):
			amat.roughness = clamped_mult
			amat.normal_scale = 0.34 if bucket == "twilight" else 0.78
			amat.clearcoat_enabled = (bucket == "twilight")
			amat.clearcoat = 0.24 if (bucket == "twilight") else 0.0
			amat.clearcoat_roughness = 0.28

	for smat in _sakura_canopy_mats:
		if is_instance_valid(smat):
			if bucket == "twilight":
				# Subtle luminous pink sakura night-blossom (`yozakura`) uplight glow!
				smat.emission_enabled = true
				smat.emission = Color("#FF98BC")
				smat.emission_energy_multiplier = 0.28
			elif bucket == "sunset":
				smat.emission_enabled = true
				smat.emission = Color("#FFB0C4")
				smat.emission_energy_multiplier = 0.12
			else:
				smat.emission_enabled = false

	for light in _twilight_lights:
		if is_instance_valid(light):
			light.visible = light_factor > 0.05
			var base_e: float = float(light.get_meta("base_energy", 6.0))
			light.light_energy = base_e * light_factor


# ---------------------------------------------------------------------------
# Ambient World Animation (Drifting Sakura Petals, Cruising Taxis, Pedestrians)
# ---------------------------------------------------------------------------

func step_ambient(delta: float, combat_center: Vector3 = Vector3.ZERO, combat_active: bool = false) -> void:
	if delta <= 0.0:
		return
	if active_city_id == CITY_LONDON and london_builder != null and is_instance_valid(london_builder) and london_builder.visible:
		london_builder.step_world(delta, 0, london_builder.get_spawn_point(), combat_center, combat_active)
		return
	if active_city_id == CITY_SEOUL and seoul_builder != null and is_instance_valid(seoul_builder) and seoul_builder.visible:
		seoul_builder.step_world(delta, 0, seoul_builder.get_spawn_point(), combat_center, combat_active)
		return
	if regional_builders.has(active_city_id):
		var rb: RegionalBuilderCls = regional_builders[active_city_id]
		if rb != null and is_instance_valid(rb) and rb.visible:
			rb.step_world(delta, rb.get_spawn_point(), combat_center, combat_active)
			return
	_ambient_clock += delta

	# 1. Cruising Tokyo Crown Taxis along verified clear Shibuya avenues
	for taxi in _taxis:
		var node: Node3D = taxi["node"]
		if not is_instance_valid(node):
			continue
		var a: Vector2 = taxi["a"]
		var b: Vector2 = taxi["b"]
		var dist_len: float = maxf(float(taxi["length"]), 1.0)
		var spd: float = float(taxi["speed"])
		var t: float = fmod(float(taxi["t"]) + (spd * delta) / dist_len, 1.0)
		taxi["t"] = t
		var p: Vector2 = a.lerp(b, t)
		node.position = Vector3(p.x, 0.0, p.y)
		var visual: Node3D = taxi.get("visual", null)
		if visual != null and is_instance_valid(visual):
			visual.position.y = float(taxi["base_y"]) + sin(t * dist_len * 0.7) * 0.010

	# 2. 96 Pre-Allocated Swirling Sakura Blossom Gusts across Shibuya Scramble & Hachiko Plaza!
	if _petal_mmi != null and is_instance_valid(_petal_mmi) and _petal_mmi.multimesh != null:
		var mm := _petal_mmi.multimesh
		var min_x: float = _petal_bounds.position.x
		var max_x: float = _petal_bounds.end.x
		var min_z: float = _petal_bounds.position.y
		var max_z: float = _petal_bounds.end.y
		# Sweeping spring Shibuya wind gust wave (lively periodic diagonal blossom curtains!)
		var gust_wave: float = 0.5 + 0.5 * sin(_ambient_clock * 0.72)
		var gust_boost: float = 1.0 + 2.35 * pow(gust_wave, 2.2)
		var gust_lift: float = 0.55 * pow(gust_wave, 2.4)

		for i in range(_petal_states.size()):
			var ps: Dictionary = _petal_states[i]
			var pos: Vector3 = ps["pos"]
			var phase: float = float(ps["phase"]) + delta * float(ps["flutter_hz"]) * (0.85 + 0.35 * gust_wave)
			ps["phase"] = phase

			# Sweeping Shibuya spring sakura gust drifting diagonally across Scramble & Hachiko
			pos.x += (float(ps["drift_x"]) * gust_boost + sin(phase * 1.1) * 0.78) * delta
			pos.z += (float(ps["drift_z"]) * gust_boost + cos(phase * 0.9) * 0.65) * delta
			pos.y -= maxf(0.10, float(ps["fall_spd"]) - gust_lift * (0.5 + 0.5 * sin(phase))) * delta

			if pos.y < 0.08:
				pos.y = float(ps["respawn_y"])
				pos.x = min_x + fposmod(pos.x - min_x + 17.3 * float(i + 1), maxf(max_x - min_x, 1.0))
				pos.z = min_z + fposmod(pos.z - min_z + 11.7 * float(i + 1), maxf(max_z - min_z, 1.0))
			if pos.x > max_x:
				pos.x = min_x
			elif pos.x < min_x:
				pos.x = max_x
			if pos.z > max_z:
				pos.z = min_z
			elif pos.z < min_z:
				pos.z = max_z
			ps["pos"] = pos

			var rot_b := Basis.from_euler(Vector3(
				sin(phase * 1.6) * 0.95,
				phase * 0.85 + float(i) * 0.5,
				cos(phase * 1.3) * 0.85
			))
			var sc: float = float(ps["scale"])
			mm.set_instance_transform(i, Transform3D(rot_b.scaled(Vector3.ONE * sc), pos))

	# 3. Subtle Neon Pulse Shimmer in Electric Shibuya Twilight
	if active_time_of_day == "twilight":
		for idx in range(_emissive_targets.size()):
			var item: Dictionary = _emissive_targets[idx]
			var pulse_amp: float = float(item.get("pulse", 0.0))
			if pulse_amp > 0.001:
				var mat: StandardMaterial3D = item["mat"]
				if is_instance_valid(mat):
					var base_e: float = float(item.get("active_base", 2.0))
					mat.emission_energy_multiplier = base_e * (1.0 + pulse_amp * sin(_ambient_clock * 2.4 + float(idx) * 1.3))

	# 4. Strolling Rigged 3D Tokyo Pedestrians (react & clear active combat zones -)
	if tokyo_pedestrians != null and is_instance_valid(tokyo_pedestrians):
		tokyo_pedestrians.step_crowd(delta, combat_center, combat_active)


# ---------------------------------------------------------------------------
# 1. Shibuya Ground, 5-Way Diagonal Scramble Plaza, Sidewalks & Pocket Shrine
# ---------------------------------------------------------------------------

func _build_shibuya_ground_and_plazas(
	parent: Node3D,
	chunk_size_m: float,
	buildings: Array,
	parks: Array,
	_theme_data: Dictionary
) -> void:
	# 1A. Rich Dark Wet-Look Japanese Urban Asphalt Roadway (outer avenues & intersection base)
	var ground_mi := MeshInstance3D.new()
	ground_mi.name = "ShibuyaRoadTarmacPlane"
	var pmesh := PlaneMesh.new()
	pmesh.size = Vector2(chunk_size_m, chunk_size_m)
	ground_mi.mesh = pmesh
	var road_mat := _load_pbr_material(
		"tokyo_road_tarmac",
		"shibuya_road_tarmac",
		Color("#2A2E36"),
		0.72,
		Color(0.82, 0.84, 0.88),
		Vector3(chunk_size_m / 8.0, chunk_size_m / 8.0, 1.0),
		0.78,
		0.04
	).duplicate() as StandardMaterial3D
	var road_smooth_rgh := _load_clamped_roughness_texture(TOKYO_TEXTURE_DIR + "shibuya_road_tarmac_roughness.png", TOKYO_ASPHALT_TEX_ROUGHNESS_FLOOR)
	if road_smooth_rgh != null:
		road_mat.roughness_texture = road_smooth_rgh
	road_mat.roughness = 0.80
	ground_mi.material_override = road_mat
	_asphalt_mats.append(road_mat)
	parent.add_child(ground_mi)

	var ground_sb := StaticBody3D.new()
	ground_sb.name = "ShibuyaGroundCollider"
	ground_sb.collision_layer = 1
	var gcs := CollisionShape3D.new()
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(chunk_size_m, 0.5, chunk_size_m)
	gcs.shape = gbox
	gcs.position = Vector3(0.0, -0.25, 0.0)
	ground_sb.add_child(gcs)
	parent.add_child(ground_sb)

	# 1B. Iconic Shibuya Scramble Diagonal Crosswalk Deck using `shibuya_scramble_asphalt` PBR
	#     + Razor-Sharp Geometric 5-Way White Japanese Zebra Crosswalks & Stop Bars!
	_build_shibuya_scramble_crosswalks(parent)

	# 1C. Raised Pale-Granite Tactile Sidewalks (`tokyo_granite_paver` PBR with yellow braille strip!)
	_build_tokyo_sidewalks(parent, buildings)

	# 1D. Hachiko Sakura Meeting Plaza (SW), Cat Street Promenade (NE), and Pocket Shrine Courtyard (SE)
	_build_tokyo_plazas_and_shrine(parent, parks)


func _build_shibuya_scramble_crosswalks(parent: Node3D) -> void:
	# Central Scramble Diagonal Crosswalk Strips mapped 1:1 to baked `shibuya_scramble_asphalt` PBR
	# (wet-look Japanese tarmac + raised thermoplastic white zebra bars with ZERO cross-hatching!)
	var diag_mat := _load_pbr_material(
		"tokyo_scramble_asphalt_diag",
		"shibuya_scramble_asphalt",
		Color("#3A3F48"),
		0.62,
		Color(0.95, 0.96, 0.98),
		Vector3.ONE,
		0.78,
		0.03
	).duplicate() as StandardMaterial3D
	var diag_smooth_rgh := _load_clamped_roughness_texture(TOKYO_TEXTURE_DIR + "shibuya_scramble_asphalt_roughness.png", TOKYO_ASPHALT_TEX_ROUGHNESS_FLOOR)
	if diag_smooth_rgh != null:
		diag_mat.roughness_texture = diag_smooth_rgh
	diag_mat.roughness = 0.80
	_asphalt_mats.append(diag_mat)

	var diag_st := SurfaceTool.new()
	diag_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Diagonal #1 (SW Hachiko <-> NE Magnet) & Diagonal #2 (NW QFRONT <-> SE Shrine) using exact 45-deg aligned PBR UVs!
	_emit_scramble_textured_strip(diag_st, Vector2(-15.8,  13.8), Vector2(15.8, -13.8), 4.6, 0.016)
	_emit_scramble_textured_strip(diag_st, Vector2(-15.8, -13.8), Vector2(15.8,  13.8), 4.6, 0.020)
	diag_st.generate_tangents()
	var diag_mi := MeshInstance3D.new()
	diag_mi.name = "ShibuyaScrambleDiagonalPBR"
	diag_mi.mesh = diag_st.commit()
	diag_mi.material_override = diag_mat
	parent.add_child(diag_mi)

	# Crisp Painted Japanese Thermoplastic Zebra Crosswalk Bars for the 4 Scramble Perimeter Crossings & Stop Bars!
	var mark_st := SurfaceTool.new()
	mark_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white_paint := Color("#DCDAD4")
	var yellow_paint := Color("#C99E36")

	# 1. North Perimeter Crosswalk (QFRONT <-> MAGNET)
	_emit_zebra_crosswalk(mark_st, Vector2(-13.8, -16.4), Vector2(13.8, -16.4), 4.2, 0.54, 1.10, 0.021, white_paint)
	# 2. South Perimeter Crosswalk (Hachiko <-> Pocket Shrine)
	_emit_zebra_crosswalk(mark_st, Vector2(-13.8,  16.4), Vector2(13.8,  16.4), 4.2, 0.54, 1.10, 0.021, white_paint)
	# 3. West Perimeter Crosswalk (Dogenzaka / 109)
	_emit_zebra_crosswalk(mark_st, Vector2(-18.2, -11.4), Vector2(-18.2,  11.4), 4.2, 0.54, 1.10, 0.021, white_paint)
	# 4. East Perimeter Crosswalk (Miyamasuzaka / Cat Street Approach)
	_emit_zebra_crosswalk(mark_st, Vector2( 18.2, -11.4), Vector2( 18.2,  11.4), 4.2, 0.54, 1.10, 0.021, white_paint)

	# Secondary mid-block zebra crosswalks further down Dogenzaka, Miyamasuzaka, Koen-dori, Station Blvd
	_emit_zebra_crosswalk(mark_st, Vector2(-50.0, -11.0), Vector2(-50.0,  11.0), 3.6, 0.50, 1.10, 0.019, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2( 50.0, -11.0), Vector2( 50.0,  11.0), 3.6, 0.50, 1.10, 0.019, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2(-11.0, -52.0), Vector2( 11.0, -52.0), 3.6, 0.50, 1.10, 0.019, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2(-11.0,  52.0), Vector2( 11.0,  52.0), 3.6, 0.50, 1.10, 0.019, white_paint)

	# Japanese white stop lines (`teishi-sen`) bordering all 4 Scramble approaches
	_emit_flat_strip(mark_st, Vector2(-21.8, -11.5), Vector2(-21.8, 11.5), 0.45, 0.019, white_paint)
	_emit_flat_strip(mark_st, Vector2( 21.8, -11.5), Vector2( 21.8, 11.5), 0.45, 0.019, white_paint)
	_emit_flat_strip(mark_st, Vector2(-11.5, -20.0), Vector2( 11.5,-20.0), 0.45, 0.019, white_paint)
	_emit_flat_strip(mark_st, Vector2(-11.5,  20.0), Vector2( 11.5, 20.0), 0.45, 0.019, white_paint)

	# Japanese amber-yellow solid median lines & dashed white lane dividers on all 4 avenues
	for x_seg in [[-118.0, -23.5], [23.5, 118.0]]:
		var xa: float = float(x_seg[0])
		var xb: float = float(x_seg[1])
		_emit_flat_strip(mark_st, Vector2(xa, -0.22), Vector2(xb, -0.22), 0.16, 0.017, yellow_paint)
		_emit_flat_strip(mark_st, Vector2(xa,  0.22), Vector2(xb,  0.22), 0.16, 0.017, yellow_paint)
		var sx: float = xa + 4.0
		while sx + 3.4 < xb - 4.0:
			_emit_flat_strip(mark_st, Vector2(sx, -5.8), Vector2(sx + 3.4, -5.8), 0.14, 0.017, white_paint)
			_emit_flat_strip(mark_st, Vector2(sx,  5.8), Vector2(sx + 3.4,  5.8), 0.14, 0.017, white_paint)
			sx += 8.6

	for z_seg in [[-118.0, -21.5], [21.5, 118.0]]:
		var za: float = float(z_seg[0])
		var zb: float = float(z_seg[1])
		_emit_flat_strip(mark_st, Vector2(-0.22, za), Vector2(-0.22, zb), 0.16, 0.017, yellow_paint)
		_emit_flat_strip(mark_st, Vector2( 0.22, za), Vector2( 0.22, zb), 0.16, 0.017, yellow_paint)
		var sz: float = za + 4.0
		while sz + 3.4 < zb - 4.0:
			_emit_flat_strip(mark_st, Vector2(-5.4, sz), Vector2(-5.4, sz + 3.4), 0.14, 0.017, white_paint)
			_emit_flat_strip(mark_st, Vector2( 5.4, sz), Vector2( 5.4, sz + 3.4), 0.14, 0.017, white_paint)
			sz += 8.6

	var mark_mi := MeshInstance3D.new()
	mark_mi.name = "ShibuyaScrambleZebraMarkings"
	mark_mi.mesh = mark_st.commit()
	var mark_mat := StandardMaterial3D.new()
	mark_mat.vertex_color_use_as_albedo = true
	mark_mat.roughness = 0.62
	mark_mi.material_override = mark_mat
	parent.add_child(mark_mi)


func _emit_scramble_textured_strip(
	st: SurfaceTool,
	pa: Vector2,
	pb: Vector2,
	width_m: float,
	y_pos: float
) -> void:
	var dir := (pb - pa).normalized()
	var perp := Vector2(-dir.y, dir.x)
	var hw: float = width_m * 0.5
	var len_m: float = pa.distance_to(pb)
	var v0 := pa - perp * hw
	var v1 := pb - perp * hw
	var v2 := pb + perp * hw
	var v3 := pa + perp * hw
	# Exact 45-degree UV mapping: u+v advances purely along crossing length (1.15m zebra pitch),
	# while u-v stays inside [0.12, 0.88] across the strip width for razor-sharp Japanese zebra bars!
	var t_len: float = len_m / 4.6
	var w_lo: float = 0.12
	var w_hi: float = 0.88
	var uv0 := Vector2(0.5 * (0.0 + w_lo), 0.5 * (0.0 - w_lo))
	var uv1 := Vector2(0.5 * (t_len + w_lo), 0.5 * (t_len - w_lo))
	var uv2 := Vector2(0.5 * (t_len + w_hi), 0.5 * (t_len - w_hi))
	var uv3 := Vector2(0.5 * (0.0 + w_hi), 0.5 * (0.0 - w_hi))
	_emit_quad_uv(
		st,
		Vector3(v0.x, y_pos, v0.y),
		Vector3(v1.x, y_pos, v1.y),
		Vector3(v2.x, y_pos, v2.y),
		Vector3(v3.x, y_pos, v3.y),
		uv0, uv1, uv2, uv3,
		Vector3.UP,
		Color.WHITE
	)


func _emit_zebra_crosswalk(
	st: SurfaceTool,
	pa: Vector2,
	pb: Vector2,
	band_width_m: float,
	bar_thickness_m: float,
	bar_pitch_m: float,
	y_pos: float,
	col: Color
) -> void:
	var diff := pb - pa
	var total_len: float = diff.length()
	if total_len < 1.0:
		return
	var dir := diff / total_len
	var perp := Vector2(-dir.y, dir.x)
	var half_w: float = band_width_m * 0.5
	var half_t: float = bar_thickness_m * 0.5
	var s: float = bar_pitch_m * 0.5
	while s < total_len - bar_pitch_m * 0.35:
		var c := pa + dir * s
		var p0 := c - dir * half_t - perp * half_w
		var p1 := c + dir * half_t - perp * half_w
		var p2 := c + dir * half_t + perp * half_w
		var p3 := c - dir * half_t + perp * half_w
		_emit_quad_uv(
			st,
			Vector3(p0.x, y_pos, p0.y),
			Vector3(p1.x, y_pos, p1.y),
			Vector3(p2.x, y_pos, p2.y),
			Vector3(p3.x, y_pos, p3.y),
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
			Vector3.UP,
			col
		)
		s += bar_pitch_m


func _emit_flat_strip(
	st: SurfaceTool,
	pa: Vector2,
	pb: Vector2,
	width_m: float,
	y_pos: float,
	col: Color
) -> void:
	var diff := pb - pa
	if diff.length_squared() < 0.001:
		return
	var dir := diff.normalized()
	var perp := Vector2(-dir.y, dir.x) * (width_m * 0.5)
	var v0 := pa - perp
	var v1 := pb - perp
	var v2 := pb + perp
	var v3 := pa + perp
	_emit_quad_uv(
		st,
		Vector3(v0.x, y_pos, v0.y),
		Vector3(v1.x, y_pos, v1.y),
		Vector3(v2.x, y_pos, v2.y),
		Vector3(v3.x, y_pos, v3.y),
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
		Vector3.UP,
		col
	)


func _build_tokyo_sidewalks(parent: Node3D, buildings: Array) -> void:
	var sw_st := SurfaceTool.new()
	sw_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_sw := false
	var sw_width: float = 3.4
	var sw_h: float = 0.095

	for b in buildings:
		if String(b.get("id", "")) == "shibuya_shrine_honden":
			continue  # Shrine sits cleanly inside its own dedicated temple courtyard
		var fp_raw: Array = b.get("footprint_xz", [])
		if fp_raw.size() < 3:
			continue
		var pts := PackedVector2Array()
		for pt in fp_raw:
			pts.append(Vector2(float(pt[0]), float(pt[1])))
		var n: int = pts.size()
		var s_area: float = _polygon_signed_area_2d(pts)
		if absf(s_area) < 4.0:
			continue

		var edge_nrms: Array[Vector2] = []
		edge_nrms.resize(n)
		for i in range(n):
			var edge := pts[(i + 1) % n] - pts[i]
			edge_nrms[i] = _outward_normal_2d(edge, s_area) if edge.length_squared() > 0.0001 else Vector2.ZERO

		var outer := PackedVector2Array()
		outer.resize(n)
		for i in range(n):
			var n_prev: Vector2 = edge_nrms[(i - 1 + n) % n]
			var n_next: Vector2 = edge_nrms[i]
			var m: Vector2 = n_prev + n_next
			var miter_vec: Vector2 = n_next * sw_width
			if m.length_squared() > 0.04:
				m = m.normalized()
				var denom: float = maxf(m.dot(n_next), 0.55)
				miter_vec = m * (sw_width * clampf(1.0 / denom, 1.0, 1.50))
			outer[i] = pts[i] + miter_vec

		for i in range(n):
			var p0 := pts[i]
			var p1 := pts[(i + 1) % n]
			if p0.distance_squared_to(p1) < 0.09:
				continue
			var o0 := outer[i]
			var o1 := outer[(i + 1) % n]
			var en: Vector2 = edge_nrms[i]
			var edge_len: float = p0.distance_to(p1)
			# Align U along sidewalk edge and V perpendicular so the yellow tenji tactile strip runs neatly parallel to the curb!
			_emit_quad_uv(
				sw_st,
				Vector3(p0.x, sw_h, p0.y),
				Vector3(p1.x, sw_h, p1.y),
				Vector3(o1.x, sw_h, o1.y),
				Vector3(o0.x, sw_h, o0.y),
				Vector2(0.0, 0.05),
				Vector2(edge_len / 4.2, 0.05),
				Vector2(edge_len / 4.2, 0.96),
				Vector2(0.0, 0.96),
				Vector3.UP,
				Color.WHITE
			)
			# Crisp Japanese granite curb vertical drop
			_emit_quad_uv(
				sw_st,
				Vector3(o0.x, 0.0, o0.y),
				Vector3(o1.x, 0.0, o1.y),
				Vector3(o1.x, sw_h, o1.y),
				Vector3(o0.x, sw_h, o0.y),
				Vector2(0.0, 0.25), Vector2(edge_len / 3.0, 0.25),
				Vector2(edge_len / 3.0, 0.0), Vector2(0.0, 0.0),
				Vector3(en.x, 0.0, en.y),
				Color.WHITE
			)
			has_sw = true

	if has_sw:
		sw_st.generate_tangents()
		var sw_mi := MeshInstance3D.new()
		sw_mi.name = "TokyoTactileSidewalks"
		sw_mi.mesh = sw_st.commit()
		sw_mi.material_override = _load_pbr_material(
			"tokyo_granite_paver",
			"tokyo_granite_paver",
			Color("#9EA0A4"),
			0.78,
			Color(0.86, 0.86, 0.88),
			Vector3.ONE,
			0.80,
			0.03
		)
		parent.add_child(sw_mi)


func _build_tokyo_plazas_and_shrine(parent: Node3D, parks: Array) -> void:
	var granite_mat := _load_pbr_material(
		"tokyo_granite_paver",
		"tokyo_granite_paver",
		Color("#9EA0A4"),
		0.78,
		Color(0.86, 0.86, 0.88),
		Vector3.ONE,
		0.80,
		0.03
	)

	var plaza_st := SurfaceTool.new()
	plaza_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shrine_st := SurfaceTool.new()
	shrine_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var accent_st := SurfaceTool.new()
	accent_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var has_plaza := false
	var has_shrine := false

	for park in parks:
		var pid: String = String(park.get("id", ""))
		var poly_raw: Array = park.get("polygon_xz", [])
		if poly_raw.size() < 3:
			continue
		var pts2d := PackedVector2Array()
		for pt in poly_raw:
			pts2d.append(Vector2(float(pt[0]), float(pt[1])))
		var indices := Geometry2D.triangulate_polygon(pts2d)

		var target_st: SurfaceTool = shrine_st if pid == "shibuya_shrine_courtyard" else plaza_st
		var deck_y: float = 0.098 if pid == "shibuya_shrine_courtyard" else 0.096
		var uv_div: float = 6.0 if pid == "shibuya_shrine_courtyard" else 5.2

		var ti: int = 0
		while ti + 2 < indices.size():
			var a := pts2d[indices[ti]]
			var b := pts2d[indices[ti + 1]]
			var c := pts2d[indices[ti + 2]]
			_emit_tri_uv(
				target_st,
				Vector3(a.x, deck_y, a.y),
				Vector3(b.x, deck_y, b.y),
				Vector3(c.x, deck_y, c.y),
				Vector2(a.x / uv_div, a.y / uv_div),
				Vector2(b.x / uv_div, b.y / uv_div),
				Vector2(c.x / uv_div, c.y / uv_div),
				Vector3.UP,
				Color.WHITE
			)
			if pid == "shibuya_shrine_courtyard":
				has_shrine = true
			else:
				has_plaza = true
			ti += 3

		# Raised perimeter stone curb border framing each Tokyo square cleanly
		var s_area: float = _polygon_signed_area_2d(pts2d)
		var n: int = pts2d.size()
		for i in range(n):
			var p0 := pts2d[i]
			var p1 := pts2d[(i + 1) % n]
			var edge := p1 - p0
			if edge.length() < 0.5:
				continue
			var out_n2 := _outward_normal_2d(edge, s_area)
			var cw: float = 0.36
			var ch: float = 0.125
			var q2 := p1 + out_n2 * cw
			var q3 := p0 + out_n2 * cw
			var curb_col := Color("#50545C") if pid == "shibuya_shrine_courtyard" else Color("#6A6E74")
			_emit_quad_uv(
				accent_st,
				Vector3(p0.x, ch, p0.y), Vector3(p1.x, ch, p1.y),
				Vector3(q2.x, ch, q2.y), Vector3(q3.x, ch, q3.y),
				Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
				Vector3.UP, curb_col
			)
			_emit_quad_uv(
				accent_st,
				Vector3(q3.x, 0.0, q3.y), Vector3(q2.x, 0.0, q2.y),
				Vector3(q2.x, ch, q2.y), Vector3(q3.x, ch, q3.y),
				Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
				Vector3(out_n2.x, 0.0, out_n2.y), curb_col.darkened(0.15)
			)

	# Ceremonial Stone Shrine Path (`Sandō`) leading from Scramble SE corner through Torii Gate to Honden!
	_emit_flat_strip(accent_st, Vector2(21.5, 21.5), Vector2(45.5, 45.5), 3.6, 0.112, Color("#686A70"))
	_emit_flat_strip(accent_st, Vector2(21.5, 21.5), Vector2(45.5, 45.5), 2.8, 0.116, Color("#B2AEA6"))

	# Subtle Dark Granite Ring Framing Hachiko Statue Pedestal at (-24.0, 26.5)
	var h_center := Vector2(-24.0, 26.5)
	var segs: int = 24
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var i0 := h_center + Vector2(cos(a0), sin(a0)) * 2.2
		var i1 := h_center + Vector2(cos(a1), sin(a1)) * 2.2
		var o1 := h_center + Vector2(cos(a1), sin(a1)) * 3.1
		var o0 := h_center + Vector2(cos(a0), sin(a0)) * 3.1
		_emit_quad_uv(
			accent_st,
			Vector3(i0.x, 0.106, i0.y), Vector3(i1.x, 0.106, i1.y),
			Vector3(o1.x, 0.106, o1.y), Vector3(o0.x, 0.106, o0.y),
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
			Vector3.UP, Color("#4D525B")
		)

	if has_plaza:
		plaza_st.generate_tangents()
		var p_mi := MeshInstance3D.new()
		p_mi.name = "HachikoAndCatStreetPlazas"
		p_mi.mesh = plaza_st.commit()
		p_mi.material_override = granite_mat
		parent.add_child(p_mi)

	if has_shrine:
		shrine_st.generate_tangents()
		var s_mi := MeshInstance3D.new()
		s_mi.name = "PocketShrineCourtyardDeck"
		s_mi.mesh = shrine_st.commit()
		var shrine_mat := StandardMaterial3D.new()
		# Serene pale Japanese raked gravel & mossy temple stone tone
		shrine_mat.albedo_color = Color("#B5B2A8")
		shrine_mat.roughness = 0.90
		var nrm_tex := _load_texture(TOKYO_TEXTURE_DIR + "tokyo_granite_paver_normal.png")
		if nrm_tex != null:
			shrine_mat.normal_enabled = true
			shrine_mat.normal_texture = nrm_tex
			shrine_mat.normal_scale = 0.50
		s_mi.material_override = shrine_mat
		parent.add_child(s_mi)

	var acc_mi := MeshInstance3D.new()
	acc_mi.name = "TokyoPlazaArchitecturalInlays"
	acc_mi.mesh = accent_st.commit()
	var acc_mat := StandardMaterial3D.new()
	acc_mat.vertex_color_use_as_albedo = true
	acc_mat.roughness = 0.78
	acc_mi.material_override = acc_mat
	parent.add_child(acc_mi)


# ---------------------------------------------------------------------------
# 2. Multi-Surface 64m Tokyo Building Sub-Chunks, Setbacks, LED Marquees & Colliders
# ---------------------------------------------------------------------------

func _build_tokyo_building_subchunks(
	parent: Node3D,
	buildings: Array,
	building_meta: Dictionary
) -> int:
	var grouped: Dictionary = {}
	for b in buildings:
		var sc: Array = b.get("subchunk_xy", [0, 0])
		var key: String = "%d_%d" % [int(sc[0]), int(sc[1])]
		if not grouped.has(key):
			grouped[key] = []
		(grouped[key] as Array).append(b)

	# Dedicated PBR Tokyo architectural facade materials (tracked for Twilight window glow!)
	var mat_commercial := _make_tracked_facade_mat(
		"tokyo_facade_commercial",
		"shibuya_commercial_facade",
		Color("#7B8898"),
		Color(0.88, 0.90, 0.94),
		0.18,
		0.22, 0.95, 2.10
	)
	var mat_neon_arcade := _make_tracked_facade_mat(
		"tokyo_facade_neon_arcade",
		"shibuya_commercial_facade",
		Color("#68768C"),
		Color(0.76, 0.82, 0.92),
		0.22,
		0.32, 1.15, 2.45
	)
	var mat_cat_street := _make_tracked_facade_mat(
		"tokyo_facade_cat_street",
		"cat_street_boutique_facade",
		Color("#B29E88"),
		Color(0.94, 0.92, 0.89),
		0.06,
		0.20, 0.90, 1.95
	)
	var mat_civic := _make_tracked_facade_mat(
		"tokyo_facade_civic",
		"shibuya_commercial_facade",
		Color("#989C9E"),
		Color(0.95, 0.93, 0.88),
		0.12,
		0.18, 0.80, 1.75
	)
	var mat_shrine_wall := StandardMaterial3D.new()
	mat_shrine_wall.albedo_color = Color("#DFD6C5")  # Traditional warm Japanese shikkui temple plaster
	mat_shrine_wall.roughness = 0.86

	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = Color("#464B54")
	roof_mat.roughness = 0.86
	roof_mat.metallic = 0.08

	var trim_mat := StandardMaterial3D.new()
	trim_mat.vertex_color_use_as_albedo = true
	trim_mat.roughness = 0.62
	trim_mat.metallic = 0.24

	# 4 Distinct Stylized Shibuya Flagship LED Media Billboards (ZERO repeated side-by-side pink circles!)
	var marquee_mats: Array[StandardMaterial3D] = []
	for bi in range(TOKYO_BILLBOARD_FILES.size()):
		var bill_tex := _load_texture(TOKYO_TEXTURE_DIR + TOKYO_BILLBOARD_FILES[bi])
		var m_mat := StandardMaterial3D.new()
		m_mat.roughness = 0.18
		m_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if bill_tex != null:
			m_mat.albedo_texture = bill_tex
			m_mat.albedo_color = Color.WHITE
			m_mat.emission_enabled = true
			m_mat.emission_texture = bill_tex
			m_mat.emission = Color.WHITE
			m_mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			m_mat.emission_energy_multiplier = 0.55
		else:
			m_mat.albedo_color = Color("#1894D8")
			m_mat.emission_enabled = true
			m_mat.emission = Color("#1894D8")
			m_mat.emission_energy_multiplier = 0.70
		_emissive_targets.append({
			"mat": m_mat,
			"day": 0.48,
			"sunset": 1.15,
			"twilight": 1.75,
			"pulse": 0.05 if (bi % 2 == 0) else 0.03,
			"active_base": 0.48,
		})
		marquee_mats.append(m_mat)
	var used_marquee_variants: Dictionary = {}

	# Dedicated textured glass-mullion street-level shopfront (zero blank strips!)
	var comm_tex := _load_texture(TOKYO_TEXTURE_DIR + "shibuya_commercial_facade_albedo.png")
	var shop_glow_mat := StandardMaterial3D.new()
	shop_glow_mat.albedo_color = Color("#EAD0A8")
	if comm_tex != null:
		shop_glow_mat.albedo_texture = comm_tex
		shop_glow_mat.uv1_scale = Vector3(2.2, 0.85, 1.0)
	shop_glow_mat.roughness = 0.24
	shop_glow_mat.emission_enabled = true
	shop_glow_mat.emission = Color("#E8AE68")
	if comm_tex != null:
		shop_glow_mat.emission_texture = comm_tex
		shop_glow_mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	shop_glow_mat.emission_energy_multiplier = 0.28
	_emissive_targets.append({
		"mat": shop_glow_mat,
		"day": 0.16,
		"sunset": 0.65,
		"twilight": 1.15,
		"pulse": 0.0,
		"active_base": 0.16,
	})

	var crown_neon_mat := StandardMaterial3D.new()
	crown_neon_mat.albedo_color = Color("#FF4678")
	crown_neon_mat.roughness = 0.20
	crown_neon_mat.emission_enabled = true
	crown_neon_mat.emission = Color("#FF3B6B")
	crown_neon_mat.emission_energy_multiplier = 0.75
	_emissive_targets.append({
		"mat": crown_neon_mat,
		"day": 0.65,
		"sunset": 1.55,
		"twilight": 2.40,
		"pulse": 0.06,
		"active_base": 0.65,
	})

	var style_mats: Dictionary = {
		"commercial": mat_commercial,
		"neon_arcade": mat_neon_arcade,
		"cat_street": mat_cat_street,
		"civic": mat_civic,
		"shrine_wall": mat_shrine_wall,
	}

	var subchunks_root := Node3D.new()
	subchunks_root.name = "BuildingSubChunks_64m"
	parent.add_child(subchunks_root)

	var collider_sb := StaticBody3D.new()
	collider_sb.name = "TokyoBuildingColliders"
	collider_sb.collision_layer = 2
	parent.add_child(collider_sb)

	for key in grouped.keys():
		var group_list: Array = grouped[key]
		var bucket_tools: Dictionary = {}
		var roof_st := SurfaceTool.new()
		roof_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_roof := false
		var trim_st := SurfaceTool.new()
		trim_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_trim := false
		var marquee_sts: Dictionary = {}
		var shop_st := SurfaceTool.new()
		shop_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_shop := false
		var crown_st := SurfaceTool.new()
		crown_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_crown := false

		for b in group_list:
			var bid: String = String(b.get("id", "bldg"))
			var fp_raw: Array = b.get("footprint_xz", [])
			if fp_raw.size() < 3:
				continue
			var h: float = float(b.get("height_m", 24.0))
			var style_v1: String = String(b.get("style_archetype", "modern_midrise"))
			var bmeta: Dictionary = building_meta.get(bid, {})
			var subtype: String = String(bmeta.get("tokyo_subtype", "shibuya_commercial"))

			var mat_bucket: String = "commercial"
			if subtype == "shrine_pavilion":
				mat_bucket = "shrine_wall"
			elif subtype == "cat_street_boutique" or style_v1 == "village_brownstone":
				mat_bucket = "cat_street"
			elif subtype == "shibuya_neon_arcade" or subtype == "qfront_media_tower" or subtype == "shibuya_109_drum":
				mat_bucket = "neon_arcade"
			elif subtype == "shibuya_station_civic" or style_v1 == "limestone_civic":
				mat_bucket = "civic"

			var pts := PackedVector2Array()
			for pt in fp_raw:
				pts.append(Vector2(float(pt[0]), float(pt[1])))
			var s_area: float = _polygon_signed_area_2d(pts)
			if absf(s_area) < 1.0:
				continue
			_building_footprints_world.append(pts)

			if not bucket_tools.has(mat_bucket):
				var nst := SurfaceTool.new()
				nst.begin(Mesh.PRIMITIVE_TRIANGLES)
				bucket_tools[mat_bucket] = nst
			var wall_st: SurfaceTool = bucket_tools[mat_bucket]

				# Authentic Pocket Shinto Shrine Honden Pavilion with sweeping dark-slate irimoya roof & glowing shoji!
			if subtype == "shrine_pavilion":
				_emit_shrine_pavilion(wall_st, trim_st, shop_st, pts, h, s_area)
				has_trim = true
				has_shop = true
				var r_idx_sh := Geometry2D.triangulate_polygon(pts)
				_add_exact_building_collider(collider_sb, pts, h, r_idx_sh)
				continue

			# Standard Shibuya Commercial / Cat Street Boutique extrusion with architectural setbacks & LED marquees
			var setback_ratio: float = float(bmeta.get("setback_ratio", 0.0))
			var main_h: float = h * (1.0 - setback_ratio) if setback_ratio > 0.05 else h
			var uv_tile_m: float = 11.5 if mat_bucket == "cat_street" else 13.5
			var parapet_h: float = 1.15 if h >= 30.0 else 0.75
			var trim_col := Color("#4A5260") if mat_bucket != "cat_street" else Color("#7A593C")

			var n: int = pts.size()
			var running_u: float = 0.0
			var wants_marquee: bool = bool(bmeta.get("has_marquee", false))
			var mq_col := Color(String(bmeta.get("marquee_color", "#00E5FF")))

			for i in range(n):
				var p0 := pts[i]
				var p1 := pts[(i + 1) % n]
				var edge := p1 - p0
				var elen: float = edge.length()
				if elen < 0.05:
					continue
				var out_n2 := _outward_normal_2d(edge, s_area)
				var nrm := Vector3(out_n2.x, 0.0, out_n2.y)
				var u0: float = running_u / uv_tile_m
				var u1: float = (running_u + elen) / uv_tile_m
				# Anchor V=1.0 cleanly at street level so the luminous ground-floor retail shopfront sits at y=0..3.4m!
				var v_bot: float = 1.0
				var v_top: float = 1.0 - (main_h / uv_tile_m)

				_emit_quad_uv(
					wall_st,
					Vector3(p0.x, 0.0, p0.y),
					Vector3(p1.x, 0.0, p1.y),
					Vector3(p1.x, main_h, p1.y),
					Vector3(p0.x, main_h, p0.y),
					Vector2(u0, v_bot), Vector2(u1, v_bot),
					Vector2(u1, v_top), Vector2(u0, v_top),
					nrm, Color.WHITE
				)

				# Crisp Japanese architectural roof fascia / parapet cap
				var c_proj: float = 0.28
				var c0 := p0 + out_n2 * c_proj
				var c1 := p1 + out_n2 * c_proj
				_emit_quad_uv(
					trim_st,
					Vector3(c0.x, main_h - 0.35, c0.y),
					Vector3(c1.x, main_h - 0.35, c1.y),
					Vector3(c1.x, main_h + parapet_h, c1.y),
					Vector3(c0.x, main_h + parapet_h, c0.y),
					Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
					nrm, trim_col
				)
				_emit_quad_uv(
					trim_st,
					Vector3(p0.x, main_h + parapet_h, p0.y),
					Vector3(p1.x, main_h + parapet_h, p1.y),
					Vector3(c1.x, main_h + parapet_h, c1.y),
					Vector3(c0.x, main_h + parapet_h, c0.y),
					Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
					Vector3.UP, trim_col.darkened(0.14)
				)

				# Ground-floor projecting shop canopy awning (y=3.6..4.0m) + warm luminous Tokyo retail showcase window!
				if elen >= 3.5:
					var aw_proj: float = 0.72 if mat_bucket == "cat_street" else 0.45
					var a0 := p0 + out_n2 * aw_proj
					var a1 := p1 + out_n2 * aw_proj
					var aw_col := Color("#8A5B36") if mat_bucket == "cat_street" else Color("#242A36")
					_emit_quad_uv(
						trim_st,
						Vector3(p0.x, 3.85, p0.y), Vector3(p1.x, 3.85, p1.y),
						Vector3(a1.x, 3.68, a1.y), Vector3(a0.x, 3.68, a0.y),
						Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
						Vector3.UP, aw_col
					)
					_emit_quad_uv(
						trim_st,
						Vector3(a0.x, 3.52, a0.y), Vector3(a1.x, 3.52, a1.y),
						Vector3(a1.x, 3.68, a1.y), Vector3(a0.x, 3.68, a0.y),
						Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
						nrm, aw_col.darkened(0.20)
					)
					# Street-level mullioned warm Tokyo shopfront bays (ONLY on ground story y=0.35..3.25m!)
					if mat_bucket != "cat_street":
						var bay_count: int = maxi(1, int(floor(elen / 3.8)))
						for bi in range(bay_count):
							var t0: float = (float(bi) + 0.08) / float(bay_count)
							var t1: float = (float(bi) + 0.92) / float(bay_count)
							var sg0 := p0.lerp(p1, t0) + out_n2 * 0.06
							var sg1 := p0.lerp(p1, t1) + out_n2 * 0.06
							_emit_quad_uv(
								shop_st,
								Vector3(sg0.x, 0.45, sg0.y), Vector3(sg1.x, 0.45, sg1.y),
								Vector3(sg1.x, 3.20, sg1.y), Vector3(sg0.x, 3.20, sg0.y),
								Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
								nrm, Color.WHITE
							)
							has_shop = true

				# Glowing Shibuya Corner LED Media Screen / Marquee Band facing Shibuya Scramble (0,0)!
				if wants_marquee and elen >= 4.2:
					var mid2 := 0.5 * (p0 + p1)
					var to_origin := (-mid2).normalized()
					if out_n2.dot(to_origin) > 0.35:
						var m_proj: float = 0.24
						var m0 := p0.lerp(p1, 0.08) + out_n2 * m_proj
						var m1 := p0.lerp(p1, 0.92) + out_n2 * m_proj
						# Crisp dark steel media frame + textured Shibuya QFRONT/109 LED billboard (y=5.4..11.1m)
						_emit_quad_uv(
							trim_st,
							Vector3(m0.x, 5.1, m0.y), Vector3(m1.x, 5.1, m1.y),
							Vector3(m1.x, 11.4, m1.y), Vector3(m0.x, 11.4, m0.y),
							Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
							nrm, Color("#151922")
						)
						var ms0 := m0 + out_n2 * 0.05
						var ms1 := m1 + out_n2 * 0.05
						var m_var: int = (int(TOKYO_MARQUEE_VARIANT_MAP.get(bid, abs(bid.hash()) % marquee_mats.size())) + i) % marquee_mats.size()
						if not marquee_sts.has(m_var):
							var mst := SurfaceTool.new()
							mst.begin(Mesh.PRIMITIVE_TRIANGLES)
							marquee_sts[m_var] = mst
						var active_mq_st: SurfaceTool = marquee_sts[m_var] as SurfaceTool
						_emit_quad_uv(
							active_mq_st,
							Vector3(ms0.x, 5.4, ms0.y), Vector3(ms1.x, 5.4, ms1.y),
							Vector3(ms1.x, 11.1, ms1.y), Vector3(ms0.x, 11.1, ms0.y),
							Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
							nrm, Color.WHITE
						)
						used_marquee_variants[m_var] = true
						# Upper rooftop coral-crimson Tokyo skyline neon accent bar on flagship towers!
						if main_h >= 34.0:
							_emit_quad_uv(
								crown_st,
								Vector3(ms0.x, main_h - 1.4, ms0.y), Vector3(ms1.x, main_h - 1.4, ms1.y),
								Vector3(ms1.x, main_h - 0.55, ms1.y), Vector3(ms0.x, main_h - 0.55, ms0.y),
								Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
								nrm, Color.WHITE
							)
							has_crown = true

				has_trim = true
				running_u += elen

			# Roof cap triangulation
			var r_idx := Geometry2D.triangulate_polygon(pts)
			var ti: int = 0
			while ti + 2 < r_idx.size():
				var a := pts[r_idx[ti]]
				var b2 := pts[r_idx[ti + 1]]
				var c := pts[r_idx[ti + 2]]
				_emit_tri_uv(
					roof_st,
					Vector3(a.x, main_h, a.y),
					Vector3(b2.x, main_h, b2.y),
					Vector3(c.x, main_h, c.y),
					Vector2(a.x / 8.0, a.y / 8.0),
					Vector2(b2.x / 8.0, b2.y / 8.0),
					Vector2(c.x / 8.0, c.y / 8.0),
					Vector3.UP, Color.WHITE
				)
				has_roof = true
				ti += 3

			# Stepped Architectural Upper Setback Crown on Tall Shibuya Skyscrapers!
			if setback_ratio > 0.05 and h > main_h + 2.0:
				var centroid := _polygon_centroid_2d(pts)
				var upper_pts := PackedVector2Array()
				for p in pts:
					upper_pts.append(centroid.lerp(p, 0.72))
				var u_area: float = _polygon_signed_area_2d(upper_pts)
				var u_run: float = 0.0
				for i in range(upper_pts.size()):
					var up0 := upper_pts[i]
					var up1 := upper_pts[(i + 1) % upper_pts.size()]
					var ue := up1 - up0
					var ulen: float = ue.length()
					if ulen < 0.05:
						continue
					var un2 := _outward_normal_2d(ue, u_area)
					var unrm := Vector3(un2.x, 0.0, un2.y)
					_emit_quad_uv(
						wall_st,
						Vector3(up0.x, main_h, up0.y),
						Vector3(up1.x, main_h, up1.y),
						Vector3(up1.x, h, up1.y),
						Vector3(up0.x, h, up0.y),
						Vector2(u_run / uv_tile_m, 0.72),
						Vector2((u_run + ulen) / uv_tile_m, 0.72),
						Vector2((u_run + ulen) / uv_tile_m, 0.72 - ((h - main_h) / uv_tile_m)),
						Vector2(u_run / uv_tile_m, 0.72 - ((h - main_h) / uv_tile_m)),
						unrm, Color.WHITE
					)
					u_run += ulen
				var ur_idx := Geometry2D.triangulate_polygon(upper_pts)
				var uti: int = 0
				while uti + 2 < ur_idx.size():
					var ua := upper_pts[ur_idx[uti]]
					var ub := upper_pts[ur_idx[uti + 1]]
					var uc := upper_pts[ur_idx[uti + 2]]
					_emit_tri_uv(
						roof_st,
						Vector3(ua.x, h, ua.y), Vector3(ub.x, h, ub.y), Vector3(uc.x, h, uc.y),
						Vector2(ua.x / 8.0, ua.y / 8.0), Vector2(ub.x / 8.0, ub.y / 8.0), Vector2(uc.x / 8.0, uc.y / 8.0),
						Vector3.UP, Color.WHITE
					)
					uti += 3
				# Rooftop skyline beacon/crown frame atop tallest towers
				_emit_box_uv(trim_st, Vector3(centroid.x, h + 1.4, centroid.y), Vector3(4.8, 2.8, 4.8), Color("#2B313C"))
				if h >= 58.0:
					_emit_box_uv(crown_st, Vector3(centroid.x, h + 3.0, centroid.y), Vector3(4.95, 0.35, 4.95), Color.WHITE)
					has_crown = true

			# Exact Rotated Building Collider (ConvexPolygonShape3D / ConcavePolygonShape3D - 0 sidewalk overlaps!)
			_add_exact_building_collider(collider_sb, pts, h, r_idx)

		var sc_mesh := ArrayMesh.new()
		var surf_idx: int = 0

		for b_key in bucket_tools.keys():
			var b_st: SurfaceTool = bucket_tools[b_key]
			b_st.generate_tangents()
			b_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, style_mats.get(String(b_key), mat_commercial))
			surf_idx += 1

		if has_roof:
			roof_st.generate_tangents()
			roof_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, roof_mat)
			surf_idx += 1

		if has_trim:
			trim_st.generate_tangents()
			trim_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, trim_mat)
			surf_idx += 1

		for mq_var_key in marquee_sts.keys():
			var mq_st: SurfaceTool = marquee_sts[mq_var_key] as SurfaceTool
			mq_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, marquee_mats[int(mq_var_key) % marquee_mats.size()])
			surf_idx += 1

		if has_shop:
			shop_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, shop_glow_mat)
			surf_idx += 1

		if has_crown:
			crown_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, crown_neon_mat)
			surf_idx += 1

		var sc_mi := MeshInstance3D.new()
		sc_mi.name = "TokyoSubChunk_%s" % key
		sc_mi.mesh = sc_mesh
		subchunks_root.add_child(sc_mi)
		subchunk_nodes[key] = sc_mi

	_distinct_marquee_variants_used = used_marquee_variants.size()
	return grouped.size()


func _make_tracked_facade_mat(
	cache_key: String,
	tex_stem: String,
	fallback_col: Color,
	tint: Color,
	metallic: float,
	day_emi: float,
	sunset_emi: float,
	twilight_emi: float
) -> StandardMaterial3D:
	var mat := _load_pbr_material(
		cache_key,
		tex_stem,
		fallback_col,
		0.72,
		tint,
		Vector3.ONE,
		0.85,
		metallic,
		true
	).duplicate() as StandardMaterial3D
	mat.emission_energy_multiplier = day_emi
	_emissive_targets.append({
		"mat": mat,
		"day": day_emi,
		"sunset": sunset_emi,
		"twilight": twilight_emi,
		"pulse": 0.0,
		"active_base": day_emi,
	})
	return mat


func _emit_shrine_pavilion(
	wall_st: SurfaceTool,
	trim_st: SurfaceTool,
	shop_st: SurfaceTool,
	pts: PackedVector2Array,
	total_h: float,
	s_area: float
) -> void:
	# Authentic Japanese Pocket Shrine Honden Pavilion: stepped granite sanctuary base, warm plaster walls,
	# vermilion pillars, glowing warm shoji lattice doorway, and a true sweeping sloped Japanese hipped/gabled roof!
	var c := _polygon_centroid_2d(pts)
	var min_x: float = 1e9
	var max_x: float = -1e9
	var min_z: float = 1e9
	var max_z: float = -1e9
	for p in pts:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_z = minf(min_z, p.y)
		max_z = maxf(max_z, p.y)
	var sx: float = max_x - min_x
	var sz: float = max_z - min_z
	var eave_h: float = total_h * 0.50

	# Stepped stone sanctuary plinth + wooden veranda porch (`engawa`)
	_emit_box_uv(trim_st, Vector3(c.x, 0.38, c.y), Vector3(sx + 1.4, 0.76, sz + 1.4), Color("#6E7075"))
	_emit_box_uv(trim_st, Vector3(c.x, 0.86, c.y), Vector3(sx + 0.8, 0.22, sz + 0.8), Color("#6E482C"))

	for i in range(pts.size()):
		var p0 := pts[i]
		var p1 := pts[(i + 1) % pts.size()]
		var edge := p1 - p0
		if edge.length() < 0.05:
			continue
		var out_n2 := _outward_normal_2d(edge, s_area)
		var nrm := Vector3(out_n2.x, 0.0, out_n2.y)
		_emit_quad_uv(
			wall_st,
			Vector3(p0.x, 0.96, p0.y), Vector3(p1.x, 0.96, p1.y),
			Vector3(p1.x, eave_h, p1.y), Vector3(p0.x, eave_h, p0.y),
			Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
			nrm, Color.WHITE
		)
		# Warm glowing shoji sanctuary screen inset centered on each shrine wall!
		var sw0 := p0.lerp(p1, 0.28) + out_n2 * 0.08
		var sw1 := p0.lerp(p1, 0.72) + out_n2 * 0.08
		_emit_quad_uv(
			shop_st,
			Vector3(sw0.x, 1.35, sw0.y), Vector3(sw1.x, 1.35, sw1.y),
			Vector3(sw1.x, eave_h - 1.15, sw1.y), Vector3(sw0.x, eave_h - 1.15, sw0.y),
			Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
			nrm, Color.WHITE
		)

	# Vermilion wooden corner pillars, eave tie-beams, and bracket rafters (`tokyō`)
	var vermilion := Color("#B82B22")
	var cedar := Color("#744A2B")
	var slate_roof := Color("#232B34")
	var slate_light := Color("#2E3844")
	var gold_ridge := Color("#D6AC42")

	for p in pts:
		_emit_box_uv(trim_st, Vector3(p.x, eave_h * 0.52, p.y), Vector3(0.46, eave_h - 0.6, 0.46), vermilion)
	_emit_box_uv(trim_st, Vector3(c.x, eave_h - 0.15, c.y), Vector3(sx + 0.9, 0.36, sz + 0.9), vermilion)
	_emit_box_uv(trim_st, Vector3(c.x, eave_h + 0.16, c.y), Vector3(sx + 2.4, 0.24, sz + 2.4), cedar)

	# True Sweeping Sloped Japanese Hipped/Gabled (`Irimoya`) Roof Planes!
	var hx_eave: float = sx * 0.5 + 1.85
	var hz_eave: float = sz * 0.5 + 1.85
	var hx_mid: float = sx * 0.5 + 0.45
	var hz_mid: float = sz * 0.5 + 0.45
	var hx_ridge: float = sx * 0.34
	var y_eave: float = eave_h + 0.24
	var y_mid: float = eave_h + (total_h - eave_h) * 0.34
	var y_ridge: float = total_h

	# Lower flared eave skirt (4 sloped trapezoidal planes sweeping outward!)
	var e_nw := Vector3(c.x - hx_eave, y_eave, c.y - hz_eave)
	var e_ne := Vector3(c.x + hx_eave, y_eave, c.y - hz_eave)
	var e_se := Vector3(c.x + hx_eave, y_eave, c.y + hz_eave)
	var e_sw := Vector3(c.x - hx_eave, y_eave, c.y + hz_eave)
	var m_nw := Vector3(c.x - hx_mid, y_mid, c.y - hz_mid)
	var m_ne := Vector3(c.x + hx_mid, y_mid, c.y - hz_mid)
	var m_se := Vector3(c.x + hx_mid, y_mid, c.y + hz_mid)
	var m_sw := Vector3(c.x - hx_mid, y_mid, c.y + hz_mid)
	var r_w := Vector3(c.x - hx_ridge, y_ridge, c.y)
	var r_e := Vector3(c.x + hx_ridge, y_ridge, c.y)

	# Lower gentle curved skirt
	_emit_quad_uv(trim_st, e_nw, e_ne, m_ne, m_nw, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector3(0, 0.85, -0.52).normalized(), slate_roof)
	_emit_quad_uv(trim_st, e_se, e_sw, m_sw, m_se, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector3(0, 0.85, 0.52).normalized(), slate_roof)
	_emit_quad_uv(trim_st, e_sw, e_nw, m_nw, m_sw, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector3(-0.52, 0.85, 0).normalized(), slate_roof)
	_emit_quad_uv(trim_st, e_ne, e_se, m_se, m_ne, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector3(0.52, 0.85, 0).normalized(), slate_roof)

	# Upper steeper main hipped roof slopes meeting cleanly at central ridge!
	_emit_quad_uv(trim_st, m_nw, m_ne, r_e, r_w, Vector2(0, 1), Vector2(1, 1), Vector2(0.8, 0), Vector2(0.2, 0), Vector3(0, 0.65, -0.76).normalized(), slate_light)
	_emit_quad_uv(trim_st, m_se, m_sw, r_w, r_e, Vector2(0, 1), Vector2(1, 1), Vector2(0.8, 0), Vector2(0.2, 0), Vector3(0, 0.65, 0.76).normalized(), slate_light)
	_emit_tri_uv(trim_st, m_sw, m_nw, r_w, Vector2(0, 1), Vector2(1, 1), Vector2(0.5, 0), Vector3(-0.76, 0.65, 0).normalized(), slate_roof)
	_emit_tri_uv(trim_st, m_ne, m_se, r_e, Vector2(0, 1), Vector2(1, 1), Vector2(0.5, 0), Vector3(0.76, 0.65, 0).normalized(), slate_roof)

	# Ornate gilded temple ridge beam (`mune`) + twin upturned roof end ornaments (`shachihoko` finials)!
	_emit_box_uv(trim_st, Vector3(c.x, y_ridge + 0.24, c.y), Vector3(hx_ridge * 2.15, 0.44, 0.52), gold_ridge)
	_emit_box_uv(trim_st, Vector3(c.x - hx_ridge * 1.05, y_ridge + 0.62, c.y), Vector3(0.32, 0.72, 0.44), gold_ridge)
	_emit_box_uv(trim_st, Vector3(c.x + hx_ridge * 1.05, y_ridge + 0.62, c.y), Vector3(0.32, 0.72, 0.44), gold_ridge)


func _add_exact_building_collider(
	collider_sb: StaticBody3D,
	pts: PackedVector2Array,
	h: float,
	roof_indices: PackedInt32Array
) -> void:
	var n: int = pts.size()
	if n < 3:
		return
	if _is_polygon_convex_2d(pts) and n <= 16:
		var hull_pts := PackedVector3Array()
		hull_pts.resize(n * 2)
		for i in range(n):
			var p := pts[i]
			hull_pts[i] = Vector3(p.x, 0.0, p.y)
			hull_pts[n + i] = Vector3(p.x, h, p.y)
		var shape := ConvexPolygonShape3D.new()
		shape.points = hull_pts
		var cs := CollisionShape3D.new()
		cs.shape = shape
		collider_sb.add_child(cs)
		_collider_convex_count += 1
		return

	var faces := PackedVector3Array()
	for i in range(n):
		var p0 := pts[i]
		var p1 := pts[(i + 1) % n]
		if p0.distance_squared_to(p1) < 0.0001:
			continue
		var v0 := Vector3(p0.x, 0.0, p0.y)
		var v1 := Vector3(p1.x, 0.0, p1.y)
		var v2 := Vector3(p1.x, h, p1.y)
		var v3 := Vector3(p0.x, h, p0.y)
		faces.append_array([v0, v1, v2, v0, v2, v3])
	var ti: int = 0
	while ti + 2 < roof_indices.size():
		var a := pts[roof_indices[ti]]
		var b := pts[roof_indices[ti + 1]]
		var c := pts[roof_indices[ti + 2]]
		faces.append_array([Vector3(a.x, h, a.y), Vector3(b.x, h, b.y), Vector3(c.x, h, c.y)])
		ti += 3
	if faces.size() >= 3:
		var cshape := ConcavePolygonShape3D.new()
		cshape.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.shape = cshape
		collider_sb.add_child(cs)
		_collider_concave_count += 1


# ---------------------------------------------------------------------------
# 3. 20 Glowing Vertical Tokyo Architectural Blade Signs (`tokyo_neon_sign_tower.glb`)
# ---------------------------------------------------------------------------

func _build_facade_neon_signs(parent: Node3D, sign_specs: Array) -> int:
	if sign_specs.is_empty():
		return 0
	var packed := _load_glb_packed_scene(TOKYO_PROP_DIR + "tokyo_neon_sign_tower.glb")
	if packed == null:
		return 0

	var signs_root := Node3D.new()
	signs_root.name = "ShibuyaFacadeNeonSigns"
	parent.add_child(signs_root)

	# Clone shared emissive materials once so all 20 blade signs ignite together in Shibuya Twilight!
	var shared_override_mats: Dictionary = {}
	var mounted: int = 0

	for i in range(sign_specs.size()):
		var sp: Dictionary = sign_specs[i]
		var p_arr: Array = sp.get("pos", [0.0, 12.0, 0.0])
		var inst := packed.instantiate() as Node3D
		if inst == null:
			continue
		inst.name = "TokyoNeonBlade_%02d" % i
		inst.position = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		inst.rotation_degrees.y = float(sp.get("yaw_deg", 0.0))
		inst.scale = Vector3.ONE * float(sp.get("scale", 1.15))
		signs_root.add_child(inst)

		_register_glb_emissive_materials(inst, shared_override_mats, 0.85, 1.80, 3.15, 0.06)
		mounted += 1

	return mounted


# ---------------------------------------------------------------------------
# 4. Interactive Physical-Reaction Tokyo WorldProps & 42 Sakura Cherry Trees
# ---------------------------------------------------------------------------

func _build_tokyo_props_and_sakura(
	parent: Node3D,
	props_arr: Array,
	prop_meta: Dictionary
) -> Dictionary:
	var counts: Dictionary = {}
	var trees: Array = []

	var props_root := Node3D.new()
	props_root.name = "InteractiveTokyoProps"
	parent.add_child(props_root)

	var shared_emissive_mats: Dictionary = {}

	for p in props_arr:
		var pid: String = String(p.get("id", "tokyo_prop"))
		var v1_kind: String = String(p.get("kind", "stone_planter"))
		var pmeta: Dictionary = prop_meta.get(pid, {})
		var tokyo_kind: String = String(pmeta.get("tokyo_kind", v1_kind))
		counts[tokyo_kind] = int(counts.get(tokyo_kind, 0)) + 1

		var pos_arr: Array = p.get("pos_xz", [0.0, 0.0])
		var pos_xz := Vector2(float(pos_arr[0]), float(pos_arr[1]))
		var rad: float = float(p.get("radius_m", 0.5))
		var h: float = float(p.get("height_m", 1.8))
		var mask: int = int(p.get("material_mask", 1))
		var init_state: String = String(p.get("initial_state", "NORMAL"))
		var yaw_rad: float = deg_to_rad(float(pmeta.get("yaw_deg", 0.0)))
		var accent_hex: String = String(pmeta.get("accent_hex", "#00E5FF"))

		if v1_kind == "street_tree" or tokyo_kind == "tokyo_sakura_tree":
			trees.append({"pos": pos_xz, "h": h, "yaw": yaw_rad})
			tree_sim_nodes.append(
				RG.PropNode.new(
					pid,
					int(round(pos_xz.x * 1000.0)),
					int(round(pos_xz.y * 1000.0)),
					int(round(rad * 1000.0)),
					mask,
					init_state,
					-1000,
					0
				)
			)
			_obstacle_circles.append({
				"id": pid,
				"center_xz": pos_xz,
				"radius_m": 0.48,
				"kind": "tokyo_sakura_tree",
			})
			continue

		# Instantiate real WorldProp synced 1:1 with Tier A ReactionGraph.PropNode
		var wp := WorldPropCls.new()
		wp.configure(pid, v1_kind, pos_xz, rad, h, mask, init_state, 0, true, Vector2.ZERO, yaw_rad)
		props_root.add_child(wp)

		# Swap WorldProp visual cleanly with bespoke sculpted Tokyo GLB / stylized Japanese street fixture!
		_apply_tokyo_prop_visual(wp, tokyo_kind, h, accent_hex, shared_emissive_mats)
		world_props[pid] = wp

		# Obstacle registration (twin pillars for open walkable Torii Gate!)
		if tokyo_kind == "tokyo_torii_bell":
			var cos_y: float = cos(yaw_rad)
			var sin_y: float = sin(yaw_rad)
			for side in [-1.0, 1.0]:
				var lx: float = side * 1.54
				var pier := Vector2(pos_xz.x + lx * cos_y, pos_xz.y - lx * sin_y)
				_obstacle_circles.append({
					"id": "%s_pillar_%s" % [pid, "L" if side < 0.0 else "R"],
					"center_xz": pier,
					"radius_m": 0.55,
					"kind": "tokyo_torii_pillar",
				})
		else:
			_obstacle_circles.append({
				"id": pid,
				"center_xz": pos_xz,
				"radius_m": maxf(rad, 0.50) + 0.30,
				"kind": tokyo_kind,
			})

	# Batch all 42 Sakura Cherry Trees via MultiMeshInstance3D from `tokyo_sakura_tree.glb`!
	if not trees.is_empty():
		_build_sakura_trees_multimesh(parent, trees)

	return counts


func _apply_tokyo_prop_visual(
	wp: WorldPropCls,
	tokyo_kind: String,
	target_h: float,
	accent_hex: String,
	shared_emissive_mats: Dictionary
) -> void:
	var vis_root: Node3D = wp.get_node_or_null("Visual") as Node3D
	if vis_root == null:
		return

	# Clear default NYC visual children inside WorldProp/Visual synchronously (zero orphan nodes!)
	for ch in vis_root.get_children():
		vis_root.remove_child(ch)
		ch.free()

	# Also replace colliders on Torii Gate so central 3.0m span stays walkable!
	if tokyo_kind == "tokyo_torii_bell":
		for ch in wp.get_children():
			if ch is StaticBody3D:
				wp.remove_child(ch)
				ch.free()
		for side in [-1.0, 1.0]:
			var sb := StaticBody3D.new()
			sb.name = "ToriiPillarCol_%s" % ("L" if side < 0.0 else "R")
			sb.collision_layer = 2
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = 0.28
			cyl.height = 4.4
			cs.shape = cyl
			cs.position = Vector3(side * 1.54, 2.2, 0.0)
			sb.add_child(cs)
			wp.add_child(sb)

	var glb_file: String = ""
	match tokyo_kind:
		"tokyo_vending_machine":
			glb_file = "tokyo_vending_machine.glb"
		"tokyo_torii_bell":
			glb_file = "tokyo_torii_bell.glb"
		"tokyo_hachiko_pedestal":
			glb_file = "tokyo_hachiko_pedestal.glb"
		"tokyo_neon_kiosk":
			glb_file = "tokyo_neon_sign_tower.glb"

	var mounted_meshes: Array[MeshInstance3D] = []
	if not glb_file.is_empty():
		var packed := _load_glb_packed_scene(TOKYO_PROP_DIR + glb_file)
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				inst.name = "TokyoGLBModel"
				vis_root.add_child(inst)
				_collect_meshes_recursive(inst, mounted_meshes)
				var bounds := _compute_local_aabb(inst, mounted_meshes)
				if bounds.size.y > 0.05:
					var sf: float = 1.0
					if tokyo_kind == "tokyo_neon_kiosk":
						# Sleek pedestrian-scale 3.6m Glass Neon Information Kiosk!
						sf = target_h / bounds.size.y
					elif bounds.size.y < target_h * 0.72 or bounds.size.y > target_h * 1.35:
						sf = target_h / bounds.size.y
					inst.scale = Vector3.ONE * sf
					inst.position.y = -bounds.position.y * sf
				if tokyo_kind == "tokyo_vending_machine":
					_register_glb_emissive_materials(inst, shared_emissive_mats, 0.90, 1.65, 2.60, 0.0)
				elif tokyo_kind == "tokyo_neon_kiosk":
					_register_glb_emissive_materials(inst, shared_emissive_mats, 0.95, 1.85, 2.95, 0.08)
					# Grounded sleek glass-and-steel kiosk plinth collar
					var base_mi := MeshInstance3D.new()
					var bmesh := BoxMesh.new()
					bmesh.size = Vector3(0.88, 0.24, 0.62)
					base_mi.mesh = bmesh
					base_mi.position = Vector3(0.0, 0.12, 0.0)
					var bmat := StandardMaterial3D.new()
					bmat.albedo_color = Color("#1F242D")
					bmat.metallic = 0.65
					bmat.roughness = 0.35
					base_mi.material_override = bmat
					vis_root.add_child(base_mi)
					mounted_meshes.append(base_mi)

	if mounted_meshes.is_empty():
		if tokyo_kind == "tokyo_street_hydrant":
			_build_japanese_street_hydrant_visual(vis_root, mounted_meshes)
		elif tokyo_kind == "tokyo_utility_pole":
			_build_tokyo_scramble_signal_pole_visual(vis_root, target_h, accent_hex, mounted_meshes)
		else:
			_build_japanese_street_hydrant_visual(vis_root, mounted_meshes)

	wp._glb_meshes = mounted_meshes
	wp._uses_glb = true
	wp.sync_from_sim(wp.sim_node)


func _build_japanese_street_hydrant_visual(vis_root: Node3D, out_meshes: Array[MeshInstance3D]) -> void:
	# Authentic Japanese crimson/gold street standpipe fire hydrant using sculpted GLB (ZERO raw primitives -)
	var packed := _load_glb_packed_scene("res://assets/world/props/nyc_dep_hydrant.glb")
	if packed != null:
		var inst := packed.instantiate() as Node3D
		if inst != null:
			vis_root.add_child(inst)
			inst.scale = Vector3(0.96, 1.05, 0.96)
			var red_mat := StandardMaterial3D.new()
			red_mat.albedo_color = Color("#C8262C")
			red_mat.metallic = 0.48
			red_mat.roughness = 0.34
			var stack: Array[Node] = [inst]
			while not stack.is_empty():
				var n: Node = stack.pop_back()
				if n is MeshInstance3D:
					var mi := n as MeshInstance3D
					mi.material_override = red_mat
					out_meshes.append(mi)
				for ch in n.get_children():
					stack.append(ch)
			return


func _build_tokyo_scramble_signal_pole_visual(
	vis_root: Node3D,
	h: float,
	_accent_hex: String,
	out_meshes: Array[MeshInstance3D]
) -> void:
	# Sculpted Tokyo pedestrian scramble signal pole using Blender GLB (ZERO raw primitives -)
	var packed := _load_glb_packed_scene("res://assets/world/props/nyc_traffic_signal.glb")
	if packed != null:
		var inst := packed.instantiate() as Node3D
		if inst != null:
			vis_root.add_child(inst)
			var sc: float = clampf(h / 4.6, 0.72, 1.28)
			inst.scale = Vector3(sc, sc, sc)
			var stack: Array[Node] = [inst]
			while not stack.is_empty():
				var n: Node = stack.pop_back()
				if n is MeshInstance3D:
					out_meshes.append(n as MeshInstance3D)
				for ch in n.get_children():
					stack.append(ch)
			return


func _build_sakura_trees_multimesh(parent: Node3D, trees: Array) -> void:
	var packed := _load_glb_packed_scene(TOKYO_PROP_DIR + "tokyo_sakura_tree.glb")
	if packed == null:
		return
	var temp_inst := packed.instantiate() as Node3D
	if temp_inst == null:
		return

	var glb_meshes: Array[MeshInstance3D] = []
	_collect_meshes_recursive(temp_inst, glb_meshes)
	var bounds := _compute_local_aabb(temp_inst, glb_meshes)
	var glb_h: float = maxf(bounds.size.y, 1.0)
	var y_ground_off: float = -bounds.position.y

	var parts: Array[Dictionary] = []
	for mi in glb_meshes:
		if mi.mesh == null:
			continue
		# Duplicate mesh so we can cleanly tune double-sided alpha-scissor sakura canopy material
		var mesh_dup := mi.mesh.duplicate(false) as Mesh
		for si in range(mesh_dup.get_surface_count()):
			var sm := mesh_dup.surface_get_material(si)
			if sm is StandardMaterial3D:
				var smd := (sm as StandardMaterial3D).duplicate() as StandardMaterial3D
				var sname := smd.resource_name.to_lower()
				if (sname.contains("blossom") or sname.contains("canopy")) and not sname.contains("bark"):
					smd.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					smd.alpha_scissor_threshold = 0.42
					smd.cull_mode = BaseMaterial3D.CULL_DISABLED
					smd.roughness = 0.62
					_sakura_canopy_mats.append(smd)
				mesh_dup.surface_set_material(si, smd)
		parts.append({
			"mesh": mesh_dup,
			"rel_xf": _relative_transform(temp_inst, mi),
		})
	temp_inst.free()

	for p_idx in range(parts.size()):
		var part: Dictionary = parts[p_idx]
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "TokyoSakuraTrees_Part%d_MM" % p_idx
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = part["mesh"] as Mesh
		mm.instance_count = trees.size()
		var rel_xf: Transform3D = part["rel_xf"]

		for k in range(trees.size()):
			var td: Dictionary = trees[k]
			var p2: Vector2 = td["pos"]
			var th: float = clampf(float(td["h"]), 5.6, 8.6)
			var sf: float = clampf(th / glb_h, 0.85, 1.30)
			var yaw: float = float(td.get("yaw", fmod(float(k) * 2.39996, TAU)))
			var tree_xf := Transform3D(
				Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sf),
				Vector3(p2.x, y_ground_off * sf, p2.y)
			)
			mm.set_instance_transform(k, tree_xf * rel_xf)

		mmi.multimesh = mm
		parent.add_child(mmi)


# ---------------------------------------------------------------------------
# 5. 48 Pre-Allocated Gently Drifting Pink Sakura Petals (MultiMeshInstance3D)
# ---------------------------------------------------------------------------

func _build_drifting_sakura_petals(parent: Node3D) -> void:
	# Delicate cupped 4-tri notched cherry-blossom petal mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v_base := Vector3(0.0, 0.0, -0.09)
	var v_l := Vector3(-0.075, 0.018, 0.01)
	var v_r := Vector3(0.075, 0.018, 0.01)
	var v_tl := Vector3(-0.045, 0.004, 0.095)
	var v_tr := Vector3(0.045, 0.004, 0.095)
	var v_notch := Vector3(0.0, 0.012, 0.065)
	var col := Color("#FFB8D0")
	_emit_tri_uv(st, v_base, v_r, v_notch, Vector2(0.5, 0), Vector2(1, 0.5), Vector2(0.5, 0.8), Vector3.UP, col)
	_emit_tri_uv(st, v_base, v_notch, v_l, Vector2(0.5, 0), Vector2(0.5, 0.8), Vector2(0, 0.5), Vector3.UP, col)
	_emit_tri_uv(st, v_notch, v_r, v_tr, Vector2(0.5, 0.8), Vector2(1, 0.5), Vector2(0.8, 1), Vector3.UP, col.lightened(0.08))
	_emit_tri_uv(st, v_l, v_notch, v_tl, Vector2(0, 0.5), Vector2(0.5, 0.8), Vector2(0.2, 1), Vector3.UP, col.lightened(0.08))
	var petal_mesh := st.commit()

	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color("#FFC6DA")
	pmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	pmat.roughness = 0.48
	pmat.emission_enabled = true
	pmat.emission = Color("#FFA4C4")
	pmat.emission_energy_multiplier = 0.25
	_emissive_targets.append({
		"mat": pmat,
		"day": 0.18,
		"sunset": 0.45,
		"twilight": 0.95,
		"pulse": 0.0,
		"active_base": 0.18,
	})

	_petal_mmi = MultiMeshInstance3D.new()
	_petal_mmi.name = "DriftingSakuraPetals_MM"
	_petal_mmi.material_override = pmat
	_petal_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_petal_mmi.visibility_range_end = 90.0

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = petal_mesh
	mm.instance_count = SAKURA_PETAL_COUNT
	_petal_mmi.multimesh = mm

	_petal_states.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260405
	for i in range(SAKURA_PETAL_COUNT):
		# Concentrate half of petals right around the Scramble Crossing & Hachiko/Shrine hero views!
		var px: float
		var pz: float
		if i < 56:
			px = rng.randf_range(-34.0, 36.0)
			pz = rng.randf_range(-28.0, 36.0)
		else:
			px = rng.randf_range(_petal_bounds.position.x, _petal_bounds.end.x)
			pz = rng.randf_range(_petal_bounds.position.y, _petal_bounds.end.y)
		var py: float = rng.randf_range(0.8, 12.0)
		var ps: Dictionary = {
			"pos": Vector3(px, py, pz),
			"drift_x": rng.randf_range(0.8, 1.9),
			"drift_z": rng.randf_range(-0.9, 0.7),
			"fall_spd": rng.randf_range(0.45, 0.95),
			"flutter_hz": rng.randf_range(1.6, 3.2),
			"phase": rng.randf_range(0.0, TAU),
			"scale": rng.randf_range(0.95, 1.55),
			"respawn_y": rng.randf_range(8.5, 13.5),
		}
		_petal_states.append(ps)
		mm.set_instance_transform(
			i,
			Transform3D(Basis.from_euler(Vector3(0.4, float(i), 0.3)).scaled(Vector3.ONE * float(ps["scale"])), ps["pos"])
		)

	parent.add_child(_petal_mmi)


# ---------------------------------------------------------------------------
# 6. Cruising Sleek Black/Teal Tokyo Crown Taxis (`tokyo_kei_taxi.glb`)
# ---------------------------------------------------------------------------

func _build_tokyo_taxis(parent: Node3D, routes: Array) -> int:
	if routes.is_empty():
		return 0
	var packed := _load_glb_packed_scene(TOKYO_PROP_DIR + "tokyo_kei_taxi.glb")
	if packed == null:
		return 0

	var taxis_root := Node3D.new()
	taxis_root.name = "TokyoCrownTaxis"
	parent.add_child(taxis_root)

	var shared_emissive: Dictionary = {}
	var spawned: int = 0

	for i in range(routes.size()):
		var rt: Dictionary = routes[i]
		var a_arr: Array = rt.get("a", [-80.0, 4.5])
		var b_arr: Array = rt.get("b", [80.0, 4.5])
		var a := Vector2(float(a_arr[0]), float(a_arr[1]))
		var b := Vector2(float(b_arr[0]), float(b_arr[1]))
		var t0: float = float(rt.get("phase", 0.25))
		var p: Vector2 = a.lerp(b, t0)
		var dir2: Vector2 = (b - a).normalized()
		var yaw: float = atan2(dir2.x, dir2.y)

		var taxi_root := Node3D.new()
		taxi_root.name = "TokyoTaxi_%02d" % i
		taxi_root.position = Vector3(p.x, 0.0, p.y)
		taxi_root.rotation.y = yaw
		taxis_root.add_child(taxi_root)

		var inst := packed.instantiate() as Node3D
		if inst == null:
			continue
		inst.name = "TokyoTaxiGLB"
		taxi_root.add_child(inst)

		var tmeshes: Array[MeshInstance3D] = []
		_collect_meshes_recursive(inst, tmeshes)
		var tb := _compute_local_aabb(inst, tmeshes)
		var base_y: float = 0.0
		if tb.size.length() > 0.1:
			var long_axis: float = maxf(tb.size.x, tb.size.z)
			var sf: float = 1.0
			if long_axis < 3.2 or long_axis > 5.8:
				sf = 4.35 / maxf(long_axis, 0.1)
			inst.scale = Vector3.ONE * sf
			if tb.size.x > tb.size.z * 1.2:
				inst.rotation.y = PI * 0.5
			base_y = -tb.position.y * sf
			inst.position.y = base_y

		_register_glb_emissive_materials(inst, shared_emissive, 1.15, 2.00, 3.20, 0.0)

		_taxis.append({
			"node": taxi_root,
			"visual": inst,
			"base_y": base_y,
			"a": a,
			"b": b,
			"length": a.distance_to(b),
			"speed": float(rt.get("speed", 7.0)),
			"t": t0,
		})
		spawned += 1

	return spawned


# ---------------------------------------------------------------------------
# 7. Stitched Shared-Vertex NavigationRegion3D & 8. Strolling Tokyo Pedestrians
# ---------------------------------------------------------------------------

func _build_walkable_navigation(parent: Node3D, zones_arr: Array) -> Dictionary:
	var region := NavigationRegion3D.new()
	region.name = "TokyoWalkableNavRegion"
	var nav_mesh := NavigationMesh.new()

	var cell_m: float = 2.0
	var vert_map: Dictionary = {}
	var verts := PackedVector3Array()
	var polys: Array[PackedInt32Array] = []
	var seen_cells: Dictionary = {}  # Deduplicate overlapping walkable_zone grid cells (0 edge merge errors!)
	var edge_counts: Dictionary = {}
	var poly_count: int = 0

	for z in zones_arr:
		var b: Array = z.get("bounds_xz", [])
		if b.size() < 4:
			continue
		var min_x: float = float(b[0])
		var min_z: float = float(b[1])
		var max_x: float = float(b[2])
		var max_z: float = float(b[3])
		if max_x <= min_x or max_z <= min_z:
			continue
		walkable_zone_rects.append(Rect2(min_x, min_z, max_x - min_x, max_z - min_z))

		var xs := _grid_split_coords(min_x, max_x, cell_m)
		var zs := _grid_split_coords(min_z, max_z, cell_m)
		for xi in range(xs.size() - 1):
			var x0: float = xs[xi]
			var x1: float = xs[xi + 1]
			for zi in range(zs.size() - 1):
				var z0: float = zs[zi]
				var z1: float = zs[zi + 1]
				var cell_key := "%d_%d_%d_%d" % [
					int(round(x0 * 2.0)), int(round(z0 * 2.0)),
					int(round(x1 * 2.0)), int(round(z1 * 2.0)),
				]
				if seen_cells.has(cell_key):
					continue
				seen_cells[cell_key] = true
				var v0: int = _get_or_add_nav_vertex(verts, vert_map, x0, z0)
				var v1: int = _get_or_add_nav_vertex(verts, vert_map, x1, z0)
				var v2: int = _get_or_add_nav_vertex(verts, vert_map, x1, z1)
				var v3: int = _get_or_add_nav_vertex(verts, vert_map, x0, z1)
				polys.append(PackedInt32Array([v0, v1, v2, v3]))
				poly_count += 1
				_record_nav_edge(edge_counts, v0, v1)
				_record_nav_edge(edge_counts, v1, v2)
				_record_nav_edge(edge_counts, v2, v3)
				_record_nav_edge(edge_counts, v3, v0)

	var stitched_edges: int = 0
	for cnt in edge_counts.values():
		if int(cnt) >= 2:
			stitched_edges += 1

	nav_mesh.set_vertices(verts)
	for poly in polys:
		nav_mesh.add_polygon(poly)
	region.navigation_mesh = nav_mesh
	parent.add_child(region)
	nav_region = region

	return {
		"polygons": poly_count,
		"unique_vertices": verts.size(),
		"stitched_edges": stitched_edges,
	}


func _build_tokyo_pedestrians(parent: Node3D) -> int:
	tokyo_pedestrians = PedCrowdCls.new()
	tokyo_pedestrians.name = "TokyoPedestrianCrowd"
	parent.add_child(tokyo_pedestrians)
	tokyo_pedestrians.set_obstacles(_obstacle_circles, _building_footprints_world, Vector3.ZERO)
	tokyo_pedestrians.spawn_crowd(12, Vector3.ZERO)

	# Dress strolling Shibuya pedestrians in crisp Tokyo streetwear coat accents
	for i in range(tokyo_pedestrians.agents.size()):
		var ag: Dictionary = tokyo_pedestrians.agents[i]
		var n: Node3D = ag.get("node", null)
		if n == null or not is_instance_valid(n):
			continue
		var coat_col: Color = TOKYO_COAT_PALETTE[i % TOKYO_COAT_PALETTE.size()]
		var meshes: Array[MeshInstance3D] = []
		_collect_meshes_recursive(n, meshes)
		for mi in meshes:
			if mi.mesh == null:
				continue
			for si in range(mi.mesh.get_surface_count()):
				var sm := mi.get_active_material(si)
				if sm is StandardMaterial3D:
					var rname := sm.resource_name.to_lower()
					if rname.contains("coat") or rname.contains("jacket") or rname.contains("wool"):
						var dup := (sm as StandardMaterial3D).duplicate() as StandardMaterial3D
						dup.albedo_color = coat_col
						mi.set_surface_override_material(si, dup)
	return tokyo_pedestrians.agents.size()


func _build_distant_tokyo_skyline(parent: Node3D) -> void:
	# Grounded outer urban horizon skirt (560m x 560m at y=-0.06m) so distant Tokyo skyline towers never float!
	var skirt_mi := MeshInstance3D.new()
	skirt_mi.name = "DistantTokyoHorizonSkirt"
	var smesh := PlaneMesh.new()
	smesh.size = Vector2(560.0, 560.0)
	skirt_mi.mesh = smesh
	skirt_mi.position = Vector3(0.0, -0.06, 0.0)
	skirt_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var skirt_mat := StandardMaterial3D.new()
	skirt_mat.albedo_color = Color("#2C323C")
	skirt_mat.roughness = 0.86
	skirt_mi.material_override = skirt_mat
	parent.add_child(skirt_mi)

	# Distant atmospheric Tokyo skyline ring outside the 256m chunk so avenues recede into infinite Shibuya/Shinjuku!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260707
	var ring_count: int = 32
	for i in range(ring_count):
		var a: float = (float(i) / float(ring_count)) * TAU
		var dist: float = rng.randf_range(148.0, 178.0)
		var cx: float = cos(a) * dist
		var cz: float = sin(a) * dist
		var bw: float = rng.randf_range(18.0, 34.0)
		var bd: float = rng.randf_range(16.0, 28.0)
		var bh: float = rng.randf_range(34.0, 96.0)
		var shade: float = rng.randf_range(0.46, 0.62)
		_emit_box_uv(st, Vector3(cx, bh * 0.5, cz), Vector3(bw, bh, bd), Color(shade * 0.92, shade * 0.96, shade * 1.06))
	st.generate_tangents()

	var sky_mi := MeshInstance3D.new()
	sky_mi.name = "DistantTokyoSkylineRing"
	sky_mi.mesh = st.commit()
	sky_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sky_mat := _make_tracked_facade_mat(
		"tokyo_distant_skyline",
		"shibuya_commercial_facade",
		Color("#5C687A"),
		Color(0.62, 0.68, 0.78),
		0.12,
		0.14, 0.72, 1.55
	)
	sky_mat.uv1_scale = Vector3(1.8, 3.2, 1.0)
	sky_mi.material_override = sky_mat
	parent.add_child(sky_mi)


func _build_twilight_accent_lights(parent: Node3D) -> void:
	# 6 lightweight mobile-safe unshadowed OmniLight3D pools that wash Shibuya Scramble
	# & Pocket Shrine in coral, electric cyan, warm lantern gold, and vermilion glow at Twilight!
	var specs: Array[Dictionary] = [
		{"name": "NeonPool_QFRONT",  "pos": Vector3(-18.0, 9.5, -17.0), "col": Color("#20D8FF"), "energy": 14.0, "range": 38.0},
		{"name": "NeonPool_109",     "pos": Vector3(-42.0, 12.0,-16.0), "col": Color("#FF4678"), "energy": 14.0, "range": 42.0},
		{"name": "NeonPool_MAGNET",  "pos": Vector3( 18.0, 9.5, -17.0), "col": Color("#FF5288"), "energy": 14.0, "range": 38.0},
		{"name": "NeonPool_Hachiko", "pos": Vector3(-22.0, 6.5,  22.0), "col": Color("#FFD698"), "energy": 10.0, "range": 30.0},
		{"name": "NeonPool_Shrine",  "pos": Vector3( 31.5, 5.2,  31.5), "col": Color("#FF8852"), "energy": 10.0, "range": 28.0},
		{"name": "NeonPool_Center",  "pos": Vector3(  0.0, 8.0,   0.0), "col": Color("#62C8FF"), "energy":  9.0, "range": 36.0},
	]
	var lights_root := Node3D.new()
	lights_root.name = "ShibuyaTwilightLightPools"
	parent.add_child(lights_root)

	for sp in specs:
		var l := OmniLight3D.new()
		l.name = String(sp["name"])
		l.position = sp["pos"] as Vector3
		l.light_color = sp["col"] as Color
		l.light_energy = 0.0
		l.omni_range = float(sp["range"])
		l.omni_attenuation = 1.35
		l.shadow_enabled = false
		l.visible = false
		l.set_meta("base_energy", float(sp["energy"]))
		lights_root.add_child(l)
		_twilight_lights.append(l)


func _register_glb_emissive_materials(
	root_node: Node3D,
	shared_cache: Dictionary,
	day_e: float,
	sunset_e: float,
	twilight_e: float,
	pulse_amp: float
) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes_recursive(root_node, meshes)
	for mi in meshes:
		if mi.mesh == null:
			continue
		for si in range(mi.mesh.get_surface_count()):
			var sm := mi.get_active_material(si)
			if sm is StandardMaterial3D:
				var std := sm as StandardMaterial3D
				var rname := std.resource_name.to_lower()
				if std.emission_enabled or rname.contains("emissive") or rname.contains("neon") or rname.contains("lantern") or rname.contains("headlight"):
					var mkey := "%s_%d" % [std.resource_name, std.get_instance_id()]
					var tracked: StandardMaterial3D
					if shared_cache.has(mkey):
						tracked = shared_cache[mkey] as StandardMaterial3D
					else:
						tracked = std.duplicate() as StandardMaterial3D
						tracked.emission_enabled = true
						tracked.emission_energy_multiplier = day_e
						shared_cache[mkey] = tracked
						_emissive_targets.append({
							"mat": tracked,
							"day": day_e,
							"sunset": sunset_e,
							"twilight": twilight_e,
							"pulse": pulse_amp,
							"active_base": day_e,
						})
					mi.set_surface_override_material(si, tracked)


# ---------------------------------------------------------------------------
# Geometry, NavMesh & Transform Helpers
# ---------------------------------------------------------------------------

func _grid_split_coords(a: float, b: float, step: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var qa: float = snappedf(a, 0.5)
	var qb: float = snappedf(b, 0.5)
	out.append(qa)
	var next_g: float = floor(qa / step) * step + step
	while next_g < qb - 0.25:
		out.append(snappedf(next_g, 0.5))
		next_g += step
	out.append(qb)
	return out


func _get_or_add_nav_vertex(verts: PackedVector3Array, vert_map: Dictionary, x: float, z: float) -> int:
	var kx: int = int(round(x * 2.0))
	var kz: int = int(round(z * 2.0))
	var key: int = (kx + 100000) * 200000 + (kz + 100000)
	if vert_map.has(key):
		return int(vert_map[key])
	var idx: int = verts.size()
	verts.append(Vector3(float(kx) * 0.5, 0.05, float(kz) * 0.5))
	vert_map[key] = idx
	return idx


func _record_nav_edge(edge_counts: Dictionary, a: int, b: int) -> void:
	var lo: int = mini(a, b)
	var hi: int = maxi(a, b)
	var ekey: int = lo * 1000000 + hi
	edge_counts[ekey] = int(edge_counts.get(ekey, 0)) + 1


func _emit_tri_uv(
	st: SurfaceTool,
	v0: Vector3, v1: Vector3, v2: Vector3,
	uv0: Vector2, uv1: Vector2, uv2: Vector2,
	nrm: Vector3, col: Color
) -> void:
	st.set_normal(nrm)
	st.set_color(col)
	if (v2 - v0).cross(v1 - v0).dot(nrm) >= 0.0:
		st.set_uv(uv0)
		st.add_vertex(v0)
		st.set_uv(uv1)
		st.add_vertex(v1)
		st.set_uv(uv2)
		st.add_vertex(v2)
	else:
		st.set_uv(uv0)
		st.add_vertex(v0)
		st.set_uv(uv2)
		st.add_vertex(v2)
		st.set_uv(uv1)
		st.add_vertex(v1)


func _emit_quad_uv(
	st: SurfaceTool,
	v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3,
	uv0: Vector2, uv1: Vector2, uv2: Vector2, uv3: Vector2,
	nrm: Vector3, col: Color
) -> void:
	_emit_tri_uv(st, v0, v1, v2, uv0, uv1, uv2, nrm, col)
	_emit_tri_uv(st, v0, v2, v3, uv0, uv2, uv3, nrm, col)


func _emit_box_uv(st: SurfaceTool, center: Vector3, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	var p000 := center + Vector3(-h.x, -h.y, -h.z)
	var p100 := center + Vector3(h.x, -h.y, -h.z)
	var p110 := center + Vector3(h.x, h.y, -h.z)
	var p010 := center + Vector3(-h.x, h.y, -h.z)
	var p001 := center + Vector3(-h.x, -h.y, h.z)
	var p101 := center + Vector3(h.x, -h.y, h.z)
	var p111 := center + Vector3(h.x, h.y, h.z)
	var p011 := center + Vector3(-h.x, h.y, h.z)
	var u0 := Vector2(0, 1)
	var u1 := Vector2(1, 1)
	var u2 := Vector2(1, 0)
	var u3 := Vector2(0, 0)
	_emit_quad_uv(st, p001, p101, p111, p011, u0, u1, u2, u3, Vector3.BACK, col)
	_emit_quad_uv(st, p100, p000, p010, p110, u0, u1, u2, u3, Vector3.FORWARD, col)
	_emit_quad_uv(st, p101, p100, p110, p111, u0, u1, u2, u3, Vector3.RIGHT, col)
	_emit_quad_uv(st, p000, p001, p011, p010, u0, u1, u2, u3, Vector3.LEFT, col)
	_emit_quad_uv(st, p011, p111, p110, p010, u0, u1, u2, u3, Vector3.UP, col)


static func _polygon_signed_area_2d(pts: PackedVector2Array) -> float:
	var n: int = pts.size()
	if n < 3:
		return 0.0
	var acc: float = 0.0
	for i in range(n):
		var a := pts[i]
		var b := pts[(i + 1) % n]
		acc += a.x * b.y - b.x * a.y
	return 0.5 * acc


static func _polygon_centroid_2d(pts: PackedVector2Array) -> Vector2:
	var n: int = pts.size()
	if n == 0:
		return Vector2.ZERO
	var sa: float = _polygon_signed_area_2d(pts)
	if absf(sa) < 1e-5:
		var avg := Vector2.ZERO
		for p in pts:
			avg += p
		return avg / float(n)
	var cx: float = 0.0
	var cz: float = 0.0
	for i in range(n):
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var cr: float = a.x * b.y - b.x * a.y
		cx += (a.x + b.x) * cr
		cz += (a.y + b.y) * cr
	var fac: float = 1.0 / (6.0 * sa)
	return Vector2(cx * fac, cz * fac)


static func _outward_normal_2d(edge: Vector2, signed_area: float) -> Vector2:
	if signed_area < 0.0:
		return Vector2(-edge.y, edge.x).normalized()
	return Vector2(edge.y, -edge.x).normalized()


static func _is_polygon_convex_2d(pts: PackedVector2Array) -> bool:
	var n: int = pts.size()
	if n < 3:
		return false
	var sign_dir: float = 0.0
	for i in range(n):
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var c := pts[(i + 2) % n]
		var cr: float = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
		if absf(cr) < 1e-4:
			continue
		if sign_dir == 0.0:
			sign_dir = signf(cr)
		elif signf(cr) != sign_dir:
			return false
	return sign_dir != 0.0


static func _collect_meshes_recursive(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_meshes_recursive(child, out)


static func _relative_transform(ancestor: Node3D, descendant: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = descendant
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


static func _compute_local_aabb(root_n: Node3D, meshes: Array[MeshInstance3D]) -> AABB:
	var has_box := false
	var combined := AABB()
	var root_inv := root_n.transform.affine_inverse()
	for mi in meshes:
		if mi.mesh == null:
			continue
		var xf := _relative_transform(root_n, mi)
		var local_aabb := mi.mesh.get_aabb()
		var corners: Array[Vector3] = [
			local_aabb.position,
			local_aabb.position + Vector3(local_aabb.size.x, 0, 0),
			local_aabb.position + Vector3(0, local_aabb.size.y, 0),
			local_aabb.position + Vector3(0, 0, local_aabb.size.z),
			local_aabb.position + Vector3(local_aabb.size.x, local_aabb.size.y, 0),
			local_aabb.position + Vector3(local_aabb.size.x, 0, local_aabb.size.z),
			local_aabb.position + Vector3(0, local_aabb.size.y, local_aabb.size.z),
			local_aabb.position + local_aabb.size,
		]
		for c in corners:
			var pt := root_inv * (xf * c)
			if not has_box:
				combined = AABB(pt, Vector3.ZERO)
				has_box = true
			else:
				combined = combined.expand(pt)
	return combined
