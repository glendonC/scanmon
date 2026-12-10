class_name SeoulCityBuilder
extends Node3D
## Fourth Global City World Builder: SEOUL - HONGDAE NEON ALLEY & HANOK COURTYARD (`seoul_hongdae`).
##
## Global City Scaling - mirrors LondonCityBuilder's clean, zero-greybox,
## mobile-lean architecture (0 NavMesh edge warnings, 0 building/walkable overlaps,
## 0 raw prop primitives, strict Tier-A Reaction Graph parity):
##  - Wide ±24 m pedestrian **Hongdae Cultural Walking Plaza** & **Hanok Heritage Courtyard**
##    paved in Jeju basalt & speckled Korean terrazzo (`seoul_hongdae_paver` PBR), framed
##    North by curved giwa-tiled **Hanok Courtyard Pavilions** (`seoul_hanok_pavilion.glb`),
##    West by the **Hongdae Busking Stage** w/ twin Marshall stacks (`seoul_busking_stage.glb`),
##    East by glowing orange-tarp **Pocha Street-Food Stalls** (`seoul_pocha_cart.glb`),
##    and bordered South by **Yanghwa-ro Boulevard** with Korean crosswalks;
##  - 40 multi-surface 64 m sub-chunked PBR Hongdae brick boutiques & K-indie concrete studios
##    with 4 distinct stylized Hongdae café/record/studio signage facades (ZERO repeated
##    identical signs on neighboring buildings!) and exact convex colliders (0 overlaps!);
##  - 32 interactive Tier-A `WorldProp`s synced 1:1 with `ReactionGraph.PropNode` + 20 golden-
##    amber autumn **Gingko Trees** (`nyc_leafy_tree_a/b.glb` via MultiMesh) + 56 drifting
##    fan-shaped golden gingko leaves;
##  - 6 cruising **Seoul Haechi Orange Taxis** (`seoul_orange_taxi.glb`) on perimeter avenues;
##  - 12 strolling rigged 3D Seoulites (`PedestrianCrowd` using `nyc_pedestrian.glb`) receiving
##    live `(combat_center, combat_active)` awareness;
##  - Dynamic `apply_lighting()` presets: **Daylight Golden-Hour (`day`)** and **Vibrant
##    Hongdae Neon Evening (`twilight`)** with crisp golden/violet rim light, warm fairy
##    string lights, glowing pocha lanterns, and sparkle-free wet-evening asphalt!

const RG = preload("res://sim_core/reaction_graph.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const PedCrowdCls = preload("res://world/pedestrian_crowd.gd")
const HorizonRingCls = preload("res://world/city_horizon_ring.gd")
const PainterlyAtmoCls = preload("res://world/painterly_atmosphere.gd")

const CITY_ID: String = "seoul_hongdae"
const SEOUL_CHUNK_PATH: String = "res://assets/world/seoul/seoul_hongdae_0_0.world_chunk.v1.json"
const SEOUL_MANIFEST_PATH: String = "res://assets/world/seoul/seoul_manifest.v1.json"
const SEOUL_TEXTURE_DIR: String = "res://assets/world/seoul/textures/"
const SEOUL_PROP_DIR: String = "res://assets/world/seoul/props/"

const GINGKO_LEAF_COUNT: int = 56
const PEDESTRIAN_COUNT: int = 12
const SEOUL_SIGN_FILES: Array[String] = [
	"seoul_sign_cafe.png",
	"seoul_sign_vinyl.png",
	"seoul_sign_studio.png",
	"seoul_sign_bakery.png",
]

# Stylish Seoul Hongdae streetwear wardrobe (editorial muted neutrals + soft Korean pastels)
const SEOUL_COAT_PALETTE: Array[Color] = [
	Color("#20242C"),  # Hongdae matte charcoal oversized trench
	Color("#D2C4B0"),  # Yeonnam oat-cream wool coat
	Color("#4B5B6E"),  # Seongsu slate-denim jacket
	Color("#7D4E4A"),  # Mapo muted terracotta overshirt
	Color("#5B7065"),  # Korean celadon-sage parka
	Color("#332E3C"),  # Midnight plum studio bomber
	Color("#A68D74"),  # Warm latte knit cardigan
	Color("#2C3B4E"),  # Crisp Seoul navy mac
]

static var _tex_cache: Dictionary = {}  # res_path -> ImageTexture
static var _mat_cache: Dictionary = {}  # cache_key -> StandardMaterial3D
static var _glb_cache: Dictionary = {}  # res_path -> PackedScene

var active_lighting_preset: String = "day"
var auto_step_world: bool = false

var seoul_root: Node3D = null
var seoul_pedestrians: PedCrowdCls = null
var nav_region: NavigationRegion3D = null
var _horizon_ring: HorizonRingCls = null

var world_props: Dictionary = {}  # prop_id -> WorldProp
var tree_sim_nodes: Array[RG.PropNode] = []
var walkable_zone_rects: Array[Rect2] = []
var subchunk_nodes: Dictionary = {}  # "sx_sy" -> MeshInstance3D

var _spawn_point: Vector3 = Vector3(0.0, 0.0, 12.0)
var _rival_spawn_point: Vector3 = Vector3(6.5, 0.0, 4.0)
var _obstacle_circles: Array[Dictionary] = []
var _building_footprints_world: Array[PackedVector2Array] = []
var _collider_convex_count: int = 0
var _collider_concave_count: int = 0
var _collider_box_count: int = 0
var _summary: Dictionary = {}

# Dynamic traffic, falling gingko leaves, fairy lights & lighting state
var _taxis: Array[Dictionary] = []
var _leaf_mmi: MultiMeshInstance3D = null
var _leaf_states: Array[Dictionary] = []
var _string_light_pivots: Array[Dictionary] = []
var _neon_lantern_pivots: Array[Dictionary] = []  # swaying Hongdae hanging neon lanterns
var _ambient_clock: float = 0.0

var _emissive_targets: Array[Dictionary] = []
var _asphalt_mats: Array[StandardMaterial3D] = []
var _basalt_stone_mats: Array[StandardMaterial3D] = []
var _gingko_canopy_mats: Array[StandardMaterial3D] = []
var _evening_lights: Array[OmniLight3D] = []
var _walkway_lantern_lights: Array[OmniLight3D] = []
var _distinct_sign_mats_used: int = 0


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
	normal_scale: float = 0.80,
	metallic: float = 0.04,
	emissive_tex_name: String = "",
	double_sided: bool = false
) -> StandardMaterial3D:
	if _mat_cache.has(cache_key):
		return _mat_cache[cache_key] as StandardMaterial3D

	var mat := StandardMaterial3D.new()
	mat.metallic = metallic
	mat.uv1_scale = uv_scale
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED if double_sided else BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	var alb_tex := _load_texture("%s%s_albedo.png" % [SEOUL_TEXTURE_DIR, tex_stem])
	var nrm_tex := _load_texture("%s%s_normal.png" % [SEOUL_TEXTURE_DIR, tex_stem])
	var rgh_tex := _load_texture("%s%s_roughness.png" % [SEOUL_TEXTURE_DIR, tex_stem])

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

	if not emissive_tex_name.is_empty():
		var emi_tex := _load_texture("%s%s" % [SEOUL_TEXTURE_DIR, emissive_tex_name])
		if emi_tex != null:
			mat.emission_enabled = true
			mat.emission_texture = emi_tex
			mat.emission = Color.WHITE
			mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			mat.emission_energy_multiplier = 0.24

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
		push_warning("SeoulCityBuilder: GLTF load failed for %s (err=%d)" % [res_path, err])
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


func _process(delta: float) -> void:
	if auto_step_world and seoul_root != null and is_instance_valid(seoul_root) and seoul_root.visible:
		step_world(delta, 0, _spawn_point)


# ---------------------------------------------------------------------------
# Public Query, Physics Isolation & Collision API
# ---------------------------------------------------------------------------

func get_spawn_point() -> Vector3:
	return _spawn_point


func get_rival_spawn_point() -> Vector3:
	return _rival_spawn_point


func get_world_props() -> Dictionary:
	return world_props


func get_all_sim_props() -> Array[RG.PropNode]:
	var out: Array[RG.PropNode] = []
	for pid in world_props.keys():
		var wp: WorldPropCls = world_props[pid]
		if is_instance_valid(wp) and wp.sim_node != null:
			out.append(wp.sim_node.clone())
	for tn in tree_sim_nodes:
		out.append(tn.clone())
	return out


func get_obstacle_circles() -> Array[Dictionary]:
	return _obstacle_circles.duplicate(true)


func get_building_footprints_world() -> Array[PackedVector2Array]:
	return _building_footprints_world.duplicate()


func get_summary() -> Dictionary:
	return _summary.duplicate(true)


func get_district_label(pos: Vector3) -> String:
	var x: float = pos.x
	var z: float = pos.z
	if z < -22.0 and absf(x) <= 22.0:
		return "SEOUL · HANOK COURTYARD"
	if x < -12.0 and absf(z) <= 18.0:
		return "SEOUL · HONGDAE BUSKING"
	if x > 14.0 and absf(z) <= 18.0:
		return "SEOUL · HONGDAE POCHA ALLEY"
	if z >= 24.0 and z <= 48.0:
		return "SEOUL · YANGHWA-RO BLVD"
	if x < -46.0:
		return "SEOUL · YEONNAM-DONG"
	if x > 46.0:
		return "SEOUL · DONGGYO-DONG"
	return "SEOUL · HONGDAE NEON ALLEY"


func is_point_blocked(pos_xz: Vector2, radius: float) -> bool:
	var pad: float = maxf(radius, 0.0)
	for ring in _building_footprints_world:
		if Geometry2D.is_point_in_polygon(pos_xz, ring):
			return true
		if pad > 0.001 and _dist_to_polygon_edges(pos_xz, ring) < pad:
			return true
	for obs in _obstacle_circles:
		var c: Vector2 = obs["center_xz"]
		var r: float = float(obs["radius_m"]) + pad
		if pos_xz.distance_squared_to(c) < r * r:
			return true
	return false


func push_out_of_buildings(pos_xz: Vector2, radius: float) -> Vector2:
	var p: Vector2 = pos_xz
	var pad: float = maxf(radius, 0.05) + 0.04
	for _iter in range(3):
		var moved := false
		for ring in _building_footprints_world:
			var inside: bool = Geometry2D.is_point_in_polygon(p, ring)
			var info: Dictionary = _closest_point_on_polygon(p, ring)
			var closest: Vector2 = info["point"]
			var out_n: Vector2 = info["normal"]
			var dist: float = p.distance_to(closest)
			if inside:
				p = closest + out_n * pad
				moved = true
			elif dist < pad:
				var push_dir: Vector2 = (p - closest).normalized() if dist > 0.0001 else out_n
				p = closest + push_dir * pad
				moved = true
		for obs in _obstacle_circles:
			var c: Vector2 = obs["center_xz"]
			var min_r: float = float(obs["radius_m"]) + maxf(radius, 0.05)
			var diff: Vector2 = p - c
			var d: float = diff.length()
			if d < min_r:
				var dir: Vector2 = (diff / d) if d > 0.0001 else Vector2(1.0, 0.0)
				p = c + dir * (min_r + 0.03)
				moved = true
		if not moved:
			break
	return p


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
	var parent_n: Node3D = seoul_root if (seoul_root != null and is_instance_valid(seoul_root)) else self
	parent_n.add_child(wp)
	world_props[puddle_node.id] = wp
	return wp


func set_seoul_physics_active(active: bool) -> void:
	## Toggle Seoul visibility & ALL Seoul CollisionShape3D nodes recursively (P0-2 compliant!).
	visible = active
	if seoul_root != null and is_instance_valid(seoul_root):
		seoul_root.visible = active
		_set_collision_shapes_enabled_recursive(seoul_root, active)


static func _set_collision_shapes_enabled_recursive(node: Node, enabled: bool) -> void:
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = not enabled
	elif node is NavigationRegion3D:
		(node as NavigationRegion3D).enabled = enabled
	for child in node.get_children():
		_set_collision_shapes_enabled_recursive(child, enabled)


func unload_seoul_world() -> void:
	if seoul_root != null and is_instance_valid(seoul_root):
		if seoul_root.get_parent() == self:
			remove_child(seoul_root)
		seoul_root.queue_free()
	seoul_root = null
	seoul_pedestrians = null
	nav_region = null
	world_props.clear()
	tree_sim_nodes.clear()
	walkable_zone_rects.clear()
	subchunk_nodes.clear()
	_obstacle_circles.clear()
	_building_footprints_world.clear()
	_taxis.clear()
	_leaf_mmi = null
	_leaf_states.clear()
	_string_light_pivots.clear()
	_neon_lantern_pivots.clear()
	_emissive_targets.clear()
	_asphalt_mats.clear()
	_basalt_stone_mats.clear()
	_gingko_canopy_mats.clear()
	_evening_lights.clear()
	_walkway_lantern_lights.clear()
	_collider_convex_count = 0
	_collider_concave_count = 0
	_collider_box_count = 0
	_distinct_sign_mats_used = 0
	_summary.clear()


# ---------------------------------------------------------------------------
# Main Seoul - Hongdae Neon Alley & Hanok Courtyard World Builder
# ---------------------------------------------------------------------------

func build_seoul_world(chunk_path: String = SEOUL_CHUNK_PATH) -> Dictionary:
	unload_seoul_world()

	var chunk_text := FileAccess.get_file_as_string(chunk_path)
	if chunk_text.is_empty():
		push_error("SeoulCityBuilder: Failed to read Seoul chunk JSON at %s" % chunk_path)
		return {}
	var parsed_chunk: Variant = JSON.parse_string(chunk_text)
	if typeof(parsed_chunk) != TYPE_DICTIONARY:
		push_error("SeoulCityBuilder: Invalid Seoul chunk JSON at %s" % chunk_path)
		return {}
	var chunk_data: Dictionary = parsed_chunk

	var manifest_data: Dictionary = {}
	var manifest_text := FileAccess.get_file_as_string(SEOUL_MANIFEST_PATH)
	if not manifest_text.is_empty():
		var parsed_m: Variant = JSON.parse_string(manifest_text)
		if typeof(parsed_m) == TYPE_DICTIONARY:
			manifest_data = parsed_m

	var sp_arr: Array = manifest_data.get("spawn_position", [0.0, 0.0, 12.0])
	if sp_arr.size() >= 3:
		_spawn_point = Vector3(float(sp_arr[0]), float(sp_arr[1]), float(sp_arr[2]))
	var rsp_arr: Array = manifest_data.get("rival_spawn_position", [6.5, 0.0, 4.0])
	if rsp_arr.size() >= 3:
		_rival_spawn_point = Vector3(float(rsp_arr[0]), float(rsp_arr[1]), float(rsp_arr[2]))

	seoul_root = Node3D.new()
	seoul_root.name = "SeoulHongdaeRoot"
	add_child(seoul_root)

	var chunk_size_m: float = float(chunk_data.get("chunk_size_m", 256))
	var buildings: Array = chunk_data.get("buildings", [])
	var parks: Array = chunk_data.get("parks", [])
	var props_arr: Array = chunk_data.get("props", [])
	var zones_arr: Array = chunk_data.get("walkable_zones", [])
	var building_meta: Dictionary = manifest_data.get("building_meta", {})
	var prop_meta: Dictionary = manifest_data.get("prop_meta", {})

	# 1. Seoul Street Asphalt, Korean Crosswalks, Hongdae Basalt-Terrazzo Promenade & Hanok Courtyard
	_build_seoul_ground_and_promenade(seoul_root, chunk_size_m, buildings, parks)

	# 2. 40 Multi-Surface 64 m Sub-Chunked Hongdae Brick & K-Indie Buildings + 4 Distinct Signage Facades
	var subchunk_count: int = _build_seoul_building_subchunks(seoul_root, buildings, building_meta)

	# 3. Warm Overhead Hongdae Fairy String Lights (built as ArrayMesh - ZERO raw primitives!)
	var string_spans: Array = manifest_data.get("string_light_spans", [])
	var string_bulbs_count: int = _build_hongdae_string_lights(seoul_root, string_spans)

	# 4. 32 Interactive Tier-A Seoul WorldProps + 20 Autumn Golden-Amber Gingko Trees (MultiMesh GLB)
	var prop_counts: Dictionary = _build_seoul_props_and_gingko(seoul_root, props_arr, prop_meta)

	# 5. 56 Pre-Allocated Subtle Falling Golden Gingko Leaves (MultiMesh ArrayMesh)
	_build_falling_gingko_leaves(seoul_root)

	# 6. 6 Cruising Seoul Haechi Orange Taxis (`seoul_orange_taxi.glb`)
	var taxi_routes: Array = manifest_data.get("taxi_routes", [])
	var taxis_spawned: int = _build_seoul_taxis(seoul_root, taxi_routes)

	# 7. Unified Quantized-Grid NavigationRegion3D strictly from walkable_zones (0 edge warnings!)
	var nav_info: Dictionary = _build_walkable_navigation(seoul_root, zones_arr)

	# 8. 12 Strolling Rigged 3D Seoul Pedestrians (`PedestrianCrowd` w/ live combat awareness!)
	var peds_spawned: int = _build_seoul_pedestrians(seoul_root)

	# 9. Distant Atmospheric Seoul Namsan / Mapo Skyline Ring (Namsan Tower + Bukhansan + 360° apron!)
	_build_distant_seoul_skyline(seoul_root)
	var seoul_horizon := HorizonRingCls.new()
	seoul_horizon.name = "SeoulHorizonRing"
	seoul_root.add_child(seoul_horizon)
	seoul_horizon.build_for_city(CITY_ID, 142.0)
	_horizon_ring = seoul_horizon

	# 9B. Swaying Hongdae & Hanok Hanging Neon Silk Lanterns (12 sculpted ArrayMesh lanterns!)
	var neon_lanterns_count: int = _build_seoul_neon_lanterns(seoul_root)

	# 10. Vibrant Hongdae Neon Evening Accent Light Pools (disabled in Daylight Golden-Hour!)
	_build_evening_accent_lights(seoul_root)

	_summary = {
		"city_id": CITY_ID,
		"chunk_id": String(chunk_data.get("chunk_id", "seoul_hongdae_0_0")),
		"district": String(chunk_data.get("district", "seoul_hongdae_hanok")),
		"license_mode": String((chunk_data.get("provenance", {}) as Dictionary).get("license_mode", "")),
		"buildings_count": buildings.size(),
		"subchunk_meshes_count": subchunk_count,
		"distinct_storefront_signs": _distinct_sign_mats_used,
		"interactive_props_count": world_props.size(),
		"gingko_trees_count": tree_sim_nodes.size(),
		"gingko_leaves_count": GINGKO_LEAF_COUNT,
		"string_light_bulbs_count": string_bulbs_count,
		"swaying_neon_lanterns_count": neon_lanterns_count,
		"prop_breakdown": prop_counts,
		"taxis_spawned": taxis_spawned,
		"pedestrians_spawned": peds_spawned,
		"nav_polygons_built": int(nav_info.get("polygons", 0)),
		"nav_stitched_edges": int(nav_info.get("stitched_edges", 0)),
		"nav_over_shared_edges": int(nav_info.get("over_shared_edges", 0)),
		"walkable_collider_overlaps": count_walkable_collider_overlaps(),
		"exact_convex_colliders": _collider_convex_count,
		"spawn_point": [_spawn_point.x, _spawn_point.y, _spawn_point.z],
		"rival_spawn_point": [_rival_spawn_point.x, _rival_spawn_point.y, _rival_spawn_point.z],
	}
	return _summary


# ---------------------------------------------------------------------------
# Atmospheric Presets: Daylight Golden-Hour (`day`) & Hongdae Neon Evening (`twilight`)
# ---------------------------------------------------------------------------

func apply_lighting(preset: String, world_env: WorldEnvironment, sun: DirectionalLight3D) -> Dictionary:
	var key := preset.strip_edges().to_lower()
	var mode: String = "day"
	if key in ["twilight", "evening", "neon", "night", "hongdae_twilight", "hongdae_evening"]:
		mode = "twilight"
	elif key in ["sunset", "dusk", "amber"]:
		mode = "sunset"
	else:
		mode = "day"
	active_lighting_preset = mode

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

	var asphalt_rough: float = 0.86
	var basalt_rough: float = 0.80
	var light_factor: float = 0.0
	var mood_bucket: String = "day"

	match mode:
		"day":
			# Daylight Autumn Golden-Hour over Seoul Hongdae & Hanok Courtyard (calibrated ACES, zero blowout!)
			if sun != null:
				sun.light_color = Color("#FFE8C8")
				sun.light_energy = 1.18
				sun.rotation_degrees = Vector3(-32.0, 38.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#427CC2")
				sky_mat.sky_horizon_color = Color("#E0D0C0")
				sky_mat.sky_curve = 0.22
				sky_mat.ground_bottom_color = Color("#545258")
				sky_mat.ground_horizon_color = Color("#B8ACA2")
			if env != null:
				env.ambient_light_color = Color("#90A6C2")
				env.ambient_light_energy = 0.45
				env.tonemap_exposure = 0.94
				env.fog_enabled = true
				env.fog_light_color = Color("#D4CDC8")
				env.fog_density = 0.00095
				env.glow_enabled = true
				env.glow_intensity = 0.14
				env.glow_strength = 0.34
				env.glow_bloom = 0.05
				env.glow_hdr_threshold = 1.32
			mood_bucket = "day"
			asphalt_rough = 0.88
			basalt_rough = 0.80
			light_factor = 0.0

		"sunset":
			# Warm Amber-Rose Seoul Sunset with Crisp Golden Rim Light!
			if sun != null:
				sun.light_color = Color("#FFA460")
				sun.light_energy = 1.16
				sun.rotation_degrees = Vector3(-16.0, -44.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#364886")
				sky_mat.sky_horizon_color = Color("#EA8C6E")
				sky_mat.sky_curve = 0.26
				sky_mat.ground_bottom_color = Color("#40364A")
				sky_mat.ground_horizon_color = Color("#B6726C")
			if env != null:
				env.ambient_light_color = Color("#A07A9C")
				env.ambient_light_energy = 0.46
				env.tonemap_exposure = 0.97
				env.fog_enabled = true
				env.fog_light_color = Color("#CE8880")
				env.fog_density = 0.00135
				env.glow_enabled = true
				env.glow_intensity = 0.42
				env.glow_strength = 0.66
				env.glow_bloom = 0.14
				env.glow_hdr_threshold = 0.98
			mood_bucket = "sunset"
			asphalt_rough = 0.78
			basalt_rough = 0.68
			light_factor = 0.58

		"twilight":
			# Vibrant Hongdae Neon Evening: crisp violet-indigo Seoul sky + golden/violet rim light,
			# warm Hanok courtyard walkway lantern pools, glowing orange pocha lanterns & sparkle-free wet sheen!
			if sun != null:
				sun.light_color = Color("#B298FC")  # Crisp golden/violet evening rim light!
				sun.light_energy = 0.54
				sun.rotation_degrees = Vector3(-28.0, -32.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#13163B")
				sky_mat.sky_horizon_color = Color("#4A2B6B")
				sky_mat.sky_curve = 0.25
				sky_mat.ground_bottom_color = Color("#16152B")
				sky_mat.ground_horizon_color = Color("#3A2854")
			if env != null:
				env.ambient_light_color = Color("#7064A4")
				env.ambient_light_energy = 0.54
				env.tonemap_exposure = 1.05
				env.fog_enabled = true
				env.fog_light_color = Color("#342454")
				env.fog_density = 0.0020
				env.glow_enabled = true
				env.glow_intensity = 0.68
				env.glow_strength = 0.88
				env.glow_bloom = 0.22
				env.glow_hdr_threshold = 0.88
			mood_bucket = "twilight"
			asphalt_rough = 0.76  # Combined with >=0.36 map floor -> effective roughness >= 0.27 (zero sparkle!)
			basalt_rough = 0.42
			light_factor = 1.0

	if env != null and sky_mat != null:
		PainterlyAtmoCls.apply_painterly_sky(env, mode, sky_mat.sky_top_color, sky_mat.sky_horizon_color, sky_mat.ground_bottom_color, sky_mat.ground_horizon_color, env.fog_light_color)
	var active_emissives: int = 0
	for item in _emissive_targets:
		var mat: StandardMaterial3D = item["mat"]
		if not is_instance_valid(mat):
			continue
		var energy: float = float(item.get(mood_bucket, item.get("day", 0.35)))
		mat.emission_enabled = energy > 0.01
		mat.emission_energy_multiplier = energy
		item["active_base"] = energy
		if mat.emission_enabled:
			active_emissives += 1

	for amat in _asphalt_mats:
		if is_instance_valid(amat):
			amat.roughness = asphalt_rough
			amat.normal_scale = 0.38 if mode == "twilight" else 0.72
			amat.clearcoat_enabled = (mode == "twilight")
			amat.clearcoat = 0.26 if (mode == "twilight") else 0.0
			amat.clearcoat_roughness = 0.28

	for bmat in _basalt_stone_mats:
		if is_instance_valid(bmat):
			bmat.roughness = basalt_rough
			bmat.clearcoat_enabled = (mode == "twilight")
			bmat.clearcoat = 0.36 if (mode == "twilight") else 0.0
			bmat.clearcoat_roughness = 0.22

	for gmat in _gingko_canopy_mats:
		if is_instance_valid(gmat):
			if mode == "twilight":
				gmat.emission_enabled = true
				gmat.emission = Color("#FFB844")
				gmat.emission_energy_multiplier = 0.24
			elif mode == "sunset":
				gmat.emission_enabled = true
				gmat.emission = Color("#FFBE48")
				gmat.emission_energy_multiplier = 0.14
			else:
				gmat.emission_enabled = false

	if _horizon_ring != null and is_instance_valid(_horizon_ring):
		_horizon_ring.apply_time_of_day(mode, null)

	var active_lights: int = 0
	for light in _evening_lights:
		if is_instance_valid(light):
			light.visible = light_factor > 0.05
			var base_e: float = float(light.get_meta("base_energy", 9.0))
			light.light_energy = base_e * light_factor
			if light.visible:
				active_lights += 1

	var active_walkway_lights: int = 0
	for wlight in _walkway_lantern_lights:
		if is_instance_valid(wlight):
			wlight.visible = light_factor > 0.05
			var wbase_e: float = float(wlight.get_meta("base_energy", 11.0))
			wlight.light_energy = wbase_e * light_factor
			if wlight.visible:
				active_walkway_lights += 1

	return {
		"preset": mode,
		"emissive_count": active_emissives,
		"active_lights": active_lights,
		"walkway_lantern_lights": active_walkway_lights,
		"asphalt_roughness": asphalt_rough,
	}


# ---------------------------------------------------------------------------
# Per-Frame World Animation (Taxis, Falling Gingko Leaves, Fairy Lights, Crowd)
# ---------------------------------------------------------------------------

func step_world(
	delta: float,
	_sim_tick: int,
	player_pos: Vector3,
	combat_center: Vector3 = Vector3.ZERO,
	combat_active: bool = false
) -> void:
	if delta <= 0.0:
		return
	_ambient_clock += delta

	# 1. Cruising Seoul Haechi Orange Taxis along perimeter avenues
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

	# 2. Gentle sway on overhead Hongdae fairy string-light strands & hanging neon silk lanterns!
	for item in _string_light_pivots:
		var piv: Node3D = item["pivot"]
		if is_instance_valid(piv):
			piv.rotation.x = sin(_ambient_clock * 1.25 + float(item["phase"])) * 0.045
	for l_item in _neon_lantern_pivots:
		var lpiv: Node3D = l_item["pivot"]
		if is_instance_valid(lpiv):
			var ph: float = float(l_item["phase"])
			var amp: float = float(l_item["amp"])
			lpiv.rotation.x = sin(_ambient_clock * 1.65 + ph) * amp + sin(_ambient_clock * 0.73 + ph * 1.7) * (amp * 0.45)
			lpiv.rotation.z = cos(_ambient_clock * 1.38 + ph * 0.85) * (amp * 0.82)

	# 3. 56 Pre-Allocated Subtle Falling Golden Gingko Leaves (small & camera/Minjun-safe!)
	if _leaf_mmi != null and is_instance_valid(_leaf_mmi) and _leaf_mmi.multimesh != null:
		var mm := _leaf_mmi.multimesh
		var minjun_xz := Vector2(-10.2, 4.2)
		var player_xz := Vector2(player_pos.x, player_pos.z)
		var cam_est_xz := Vector2(player_pos.x, player_pos.z + 4.4)
		for i in range(_leaf_states.size()):
			var ls: Dictionary = _leaf_states[i]
			var pos: Vector3 = ls["pos"]
			var phase: float = float(ls["phase"]) + delta * float(ls["flutter_hz"])
			ls["phase"] = phase
			pos.x += (float(ls["drift_x"]) + sin(phase * 1.2) * 0.42) * delta
			pos.z += (float(ls["drift_z"]) + cos(phase * 0.9) * 0.35) * delta
			pos.y -= float(ls["fall_spd"]) * delta

			if pos.y < 0.08:
				var resp := _pick_safe_gingko_leaf_xz(
					fposmod(0.17 * float(i + 1) + _ambient_clock * 0.03, 1.0),
					fposmod(0.29 * float(i + 1) + _ambient_clock * 0.02, 1.0),
					i
				)
				pos = Vector3(resp.x, float(ls["respawn_y"]), resp.y)
			ls["pos"] = pos

			# shrink smoothly if a drifting leaf ever nears camera/player/Minjun so
			# no oversized leaf ever clips the camera lens or crowds Minjun's portrait!
			var pos2 := Vector2(pos.x, pos.z)
			var d_cam: float = minf(pos2.distance_to(player_xz), pos2.distance_to(cam_est_xz))
			var d_minjun: float = pos2.distance_to(minjun_xz)
			var safe_fade: float = clampf((minf(d_cam, d_minjun) - 2.6) / 2.2, 0.0, 1.0)
			var rot_b := Basis.from_euler(Vector3(
				sin(phase * 1.5) * 0.85,
				phase * 0.75 + float(i) * 0.4,
				cos(phase * 1.1) * 0.75
			))
			var sc: float = float(ls["scale"]) * safe_fade
			mm.set_instance_transform(i, Transform3D(rot_b.scaled(Vector3.ONE * sc), pos))

	# 4. Subtle Hongdae Neon Evening Pulse Shimmer
	if active_lighting_preset == "twilight":
		for idx in range(_emissive_targets.size()):
			var em: Dictionary = _emissive_targets[idx]
			var pulse_amp: float = float(em.get("pulse", 0.0))
			if pulse_amp > 0.001:
				var mat: StandardMaterial3D = em["mat"]
				if is_instance_valid(mat):
					var base_e: float = float(em.get("active_base", 2.0))
					mat.emission_energy_multiplier = base_e * (1.0 + pulse_amp * sin(_ambient_clock * 2.5 + float(idx) * 1.3))

	# 5. Strolling Rigged 3D Seoul Pedestrians receiving live (combat_center, combat_active)!
	if seoul_pedestrians != null and is_instance_valid(seoul_pedestrians):
		var focus := combat_center if combat_active else player_pos
		seoul_pedestrians.step_crowd(delta, focus, combat_active)


# ---------------------------------------------------------------------------
# 1. Seoul Street Asphalt, Korean Crosswalks & Hongdae Basalt-Terrazzo Promenade
# ---------------------------------------------------------------------------

func _build_seoul_ground_and_promenade(
	parent: Node3D,
	chunk_size_m: float,
	buildings: Array,
	parks: Array
) -> void:
	# 1A. Sparkle-Free Seoul Urban Asphalt Base (ArrayMesh via SurfaceTool -> 0 raw primitives!)
	var half_c: float = chunk_size_m * 0.5
	var g_st := SurfaceTool.new()
	g_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiles: float = chunk_size_m / 10.0
	_emit_quad_uv(
		g_st,
		Vector3(-half_c, 0.0, -half_c), Vector3(half_c, 0.0, -half_c),
		Vector3(half_c, 0.0, half_c), Vector3(-half_c, 0.0, half_c),
		Vector2(0.0, 0.0), Vector2(tiles, 0.0), Vector2(tiles, tiles), Vector2(0.0, tiles),
		Vector3.UP, Color.WHITE
	)
	g_st.generate_tangents()
	var ground_mi := MeshInstance3D.new()
	ground_mi.name = "SeoulStreetAsphaltDeck"
	ground_mi.mesh = g_st.commit()
	var road_mat := _load_pbr_material(
		"seoul_street_asphalt",
		"seoul_street_asphalt",
		Color("#2A2D34"),
		0.84,
		Color(0.86, 0.88, 0.92),
		Vector3.ONE,
		0.72,
		0.03
	).duplicate() as StandardMaterial3D
	ground_mi.material_override = road_mat
	_asphalt_mats.append(road_mat)
	parent.add_child(ground_mi)

	var ground_sb := StaticBody3D.new()
	ground_sb.name = "SeoulGroundCollider"
	ground_sb.collision_layer = 1
	var gcs := CollisionShape3D.new()
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(chunk_size_m, 0.5, chunk_size_m)
	gcs.shape = gbox
	gcs.position = Vector3(0.0, -0.25, 0.0)
	ground_sb.add_child(gcs)
	parent.add_child(ground_sb)

	# 1B. Crisp Korean Crosswalks, Yellow Double Centerlines & Bus Lane Accents on Perimeter Avenues
	_build_seoul_road_markings(parent)

	# 1C. Hongdae Cultural Basalt-and-Terrazzo Pedestrian Promenade + Hanok Courtyard Plaza!
	var paver_mat := _load_pbr_material(
		"seoul_hongdae_paver",
		"seoul_hongdae_paver",
		Color("#54565C"),
		0.78,
		Color(0.84, 0.83, 0.81),
		Vector3.ONE,
		0.84,
		0.03
	).duplicate() as StandardMaterial3D
	_asphalt_mats.append(paver_mat)

	var plaza_st := SurfaceTool.new()
	plaza_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inlay_st := SurfaceTool.new()
	inlay_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for park in parks:
		var poly_raw: Array = park.get("polygon_xz", [])
		if poly_raw.size() < 3:
			continue
		var pts2d := PackedVector2Array()
		for pt in poly_raw:
			pts2d.append(Vector2(float(pt[0]), float(pt[1])))
		var indices := Geometry2D.triangulate_polygon(pts2d)
		var deck_y: float = 0.090
		var uv_div: float = 4.2
		var ti: int = 0
		while ti + 2 < indices.size():
			var a := pts2d[indices[ti]]
			var b := pts2d[indices[ti + 1]]
			var c := pts2d[indices[ti + 2]]
			_emit_tri_uv(
				plaza_st,
				Vector3(a.x, deck_y, a.y), Vector3(b.x, deck_y, b.y), Vector3(c.x, deck_y, c.y),
				Vector2(a.x / uv_div, a.y / uv_div), Vector2(b.x / uv_div, b.y / uv_div), Vector2(c.x / uv_div, c.y / uv_div),
				Vector3.UP, Color.WHITE
			)
			ti += 3

		# Raised honed Jeju granite curb framing each Hongdae cultural square
		var s_area: float = _polygon_signed_area_2d(pts2d)
		var n: int = pts2d.size()
		for i in range(n):
			var p0 := pts2d[i]
			var p1 := pts2d[(i + 1) % n]
			var edge := p1 - p0
			if edge.length() < 0.5:
				continue
			var out_n2 := _outward_normal_2d(edge, s_area)
			var cw: float = 0.34
			var ch: float = 0.112
			var q2 := p1 + out_n2 * cw
			var q3 := p0 + out_n2 * cw
			_emit_quad_uv(
				inlay_st,
				Vector3(p0.x, ch, p0.y), Vector3(p1.x, ch, p1.y),
				Vector3(q2.x, ch, q2.y), Vector3(q3.x, ch, q3.y),
				Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
				Vector3.UP, Color("#7A7874")
			)
			_emit_quad_uv(
				inlay_st,
				Vector3(q3.x, 0.0, q3.y), Vector3(q2.x, 0.0, q2.y),
				Vector3(q2.x, ch, q2.y), Vector3(q3.x, ch, q3.y),
				Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
				Vector3(out_n2.x, 0.0, out_n2.y), Color("#585755")
			)

	# Raised granite sidewalk aprons around outer perimeter buildings
	_append_seoul_sidewalk_aprons(plaza_st, buildings, 2.2, 0.086)

	# COMPLETELY REPLACE flat pale runner strip & white ring with segmented
	# dark-warm Jeju basalt & brushed granite stepping slabs, recessed charcoal-iron drainage grates,
	# subtle stone curbing borders & basalt hanji garden walkway lanterns (0 raw primitives!).
	_build_hongdae_basalt_walkway_and_medallion(parent)

	plaza_st.generate_tangents()
	var plaza_mi := MeshInstance3D.new()
	plaza_mi.name = "HongdaeBasaltTerrazzoDeck"
	plaza_mi.mesh = plaza_st.commit()
	plaza_mi.material_override = paver_mat
	parent.add_child(plaza_mi)

	var inlay_mi := MeshInstance3D.new()
	inlay_mi.name = "HongdaeGraniteCurbsAndInlays"
	inlay_mi.mesh = inlay_st.commit()
	var inlay_mat := StandardMaterial3D.new()
	inlay_mat.vertex_color_use_as_albedo = true
	inlay_mat.roughness = 0.86
	inlay_mat.metallic_specular = 0.20
	var curb_nrm := _load_texture(SEOUL_TEXTURE_DIR + "seoul_hongdae_paver_normal.png")
	if curb_nrm != null:
		inlay_mat.normal_enabled = true
		inlay_mat.normal_texture = curb_nrm
		inlay_mat.normal_scale = 0.45
	inlay_mi.material_override = inlay_mat
	parent.add_child(inlay_mi)


func _build_hongdae_basalt_walkway_and_medallion(parent: Node3D) -> void:
	## Segmented dark-warm Jeju basalt & brushed granite stepping slabs separated by recessed
	## charcoal-iron drainage grates and subtle dressed stone curbing borders (pure ArrayMesh,
	## zero flat uniform cream/white highway stripe!).
	var stone_st := SurfaceTool.new()
	stone_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grate_st := SurfaceTool.new()
	grate_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var basalt_palette: Array[Color] = [
		Color(0.36, 0.35, 0.34),  # Deep Jeju volcanic basalt
		Color(0.44, 0.41, 0.38),  # Dark-warm brushed Korean granite
		Color(0.39, 0.38, 0.39),  # Charcoal slate stepping slab
		Color(0.47, 0.44, 0.40),  # Warm weathered Hongdae granite
		Color(0.34, 0.34, 0.36),  # Wet-toned dark basalt
	]
	var curb_top_col := Color(0.35, 0.36, 0.38)
	var curb_side_col := Color(0.24, 0.25, 0.27)
	var trench_col := Color(0.16, 0.17, 0.20)
	var grate_bar_col := Color(0.28, 0.30, 0.34)

	# 1. Dark recessed basalt sub-bed along central Hongdae -> Hanok Courtyard spine (z = 18.0 .. -68.0)
	_emit_flat_strip(grate_st, Vector2(0.0, 18.0), Vector2(0.0, -68.0), 3.68, 0.093, trench_col)

	# 2. Segmented Stepping Slabs + Recessed Charcoal-Iron Drainage Grates + Stone Curbing Borders
	var z_cur: float = 17.85
	var idx: int = 0
	var pitch_z: float = 1.72
	while z_cur > -67.8:
		var z_next: float = maxf(z_cur - pitch_z, -68.0)
		var slab_z0: float = z_cur - 0.06
		var slab_z1: float = z_next + 0.18
		if slab_z0 > slab_z1 + 0.35:
			# Subtle dressed stone curbing borders flanking left & right edges (x = ±1.48 .. ±1.82)
			for side_sign in [-1.0, 1.0]:
				var c_in: float = side_sign * 1.46
				var c_out: float = side_sign * 1.82
				var x_lo: float = minf(c_in, c_out)
				var x_hi: float = maxf(c_in, c_out)
				var c_jitter: float = 0.94 + 0.10 * float(idx % 3) * 0.5
				var c_col := Color(curb_top_col.r * c_jitter, curb_top_col.g * c_jitter, curb_top_col.b * c_jitter)
				_emit_beveled_slab_uv(
					stone_st,
					x_lo, x_hi, slab_z1 - 0.06, slab_z0 + 0.03,
					0.093, 0.106, 0.04,
					c_col, curb_side_col
				)

			# Segmented asymmetric pair of Jeju basalt & brushed granite stepping slabs (zero uniform stripe!)
			var split_x: float = 0.28 if (idx % 2 == 0) else -0.28
			var col_a: Color = basalt_palette[(idx * 2) % basalt_palette.size()]
			var col_b: Color = basalt_palette[(idx * 2 + 2) % basalt_palette.size()]
			_emit_beveled_slab_uv(
				stone_st,
				-1.36, split_x - 0.045, slab_z1, slab_z0,
				0.093, 0.103, 0.035,
				col_a, curb_side_col
			)
			_emit_beveled_slab_uv(
				stone_st,
				split_x + 0.045, 1.36, slab_z1, slab_z0,
				0.093, 0.103, 0.035,
				col_b, curb_side_col
			)

			# Recessed charcoal-iron transverse drainage grate separating each stepping-slab bay!
			var gz0: float = slab_z1 - 0.14
			var gz1: float = slab_z1 - 0.02
			if gz0 > -67.9:
				# Outer iron grate rails
				_emit_quad_uv(
					grate_st,
					Vector3(-1.38, 0.0965, gz0), Vector3(1.38, 0.0965, gz0),
					Vector3(1.38, 0.0965, gz0 + 0.022), Vector3(-1.38, 0.0965, gz0 + 0.022),
					Vector2(0, 0), Vector2(4, 0), Vector2(4, 0.1), Vector2(0, 0.1),
					Vector3.UP, grate_bar_col
				)
				_emit_quad_uv(
					grate_st,
					Vector3(-1.38, 0.0965, gz1 - 0.022), Vector3(1.38, 0.0965, gz1 - 0.022),
					Vector3(1.38, 0.0965, gz1), Vector3(-1.38, 0.0965, gz1),
					Vector2(0, 0), Vector2(4, 0), Vector2(4, 0.1), Vector2(0, 0.1),
					Vector3.UP, grate_bar_col
				)
				# Fine slotted iron grate slats across the drainage channel
				var slat_count: int = 11
				for si in range(slat_count):
					var sx: float = lerpf(-1.26, 1.26, float(si) / float(slat_count - 1))
					_emit_quad_uv(
						grate_st,
						Vector3(sx - 0.028, 0.0968, gz0), Vector3(sx + 0.028, 0.0968, gz0),
						Vector3(sx + 0.028, 0.0968, gz1), Vector3(sx - 0.028, 0.0968, gz1),
						Vector2(0, 0), Vector2(0.1, 0), Vector2(0.1, 0.2), Vector2(0, 0.2),
						Vector3.UP, grate_bar_col
					)

		z_cur = z_next
		idx += 1

	# 3. Segmented Dark Jeju Basalt & Recessed Iron Drainage Ring framing Hongdae Performance Court
	#    (skips x in [-1.85, +1.85] so it cleanly butts into the stepping-slab curbs with zero Z-fighting!)
	for rspec in [
		{"r_in": 4.28, "r_out": 4.82, "segs": 36, "is_grate": false},
		{"r_in": 4.84, "r_out": 5.02, "segs": 40, "is_grate": true},
		{"r_in": 8.95, "r_out": 9.52, "segs": 48, "is_grate": false},
	]:
		var rin: float = float(rspec["r_in"])
		var rout: float = float(rspec["r_out"])
		var segs: int = int(rspec["segs"])
		var is_grate: bool = bool(rspec["is_grate"])
		var gap_a: float = (0.045 / rin) if not is_grate else (0.015 / rin)
		for si in range(segs):
			var a0: float = (float(si) / float(segs)) * TAU + gap_a * 0.5
			var a1: float = (float(si + 1) / float(segs)) * TAU - gap_a * 0.5
			var amid: float = 0.5 * (a0 + a1)
			var mid_x: float = cos(amid) * (0.5 * (rin + rout))
			if absf(mid_x) < 1.92:
				continue
			var i0 := Vector2(cos(a0), sin(a0)) * rin
			var i1 := Vector2(cos(a1), sin(a1)) * rin
			var o1 := Vector2(cos(a1), sin(a1)) * rout
			var o0 := Vector2(cos(a0), sin(a0)) * rout
			if is_grate:
				_emit_quad_uv(
					grate_st,
					Vector3(i0.x, 0.0955, i0.y), Vector3(i1.x, 0.0955, i1.y),
					Vector3(o1.x, 0.0955, o1.y), Vector3(o0.x, 0.0955, o0.y),
					Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.2), Vector2(0, 0.2),
					Vector3.UP, grate_bar_col
				)
			else:
				var scol: Color = basalt_palette[(si * 3) % basalt_palette.size()]
				_emit_quad_uv(
					stone_st,
					Vector3(i0.x, 0.100, i0.y), Vector3(i1.x, 0.100, i1.y),
					Vector3(o1.x, 0.100, o1.y), Vector3(o0.x, 0.100, o0.y),
					Vector2(i0.x / 3.4, i0.y / 3.4), Vector2(i1.x / 3.4, i1.y / 3.4),
					Vector2(o1.x / 3.4, o1.y / 3.4), Vector2(o0.x / 3.4, o0.y / 3.4),
					Vector3.UP, scol
				)

	stone_st.generate_tangents()
	grate_st.generate_tangents()
	var walkway_mesh := ArrayMesh.new()
	stone_st.commit(walkway_mesh)
	grate_st.commit(walkway_mesh)

	var basalt_mat := StandardMaterial3D.new()
	basalt_mat.vertex_color_use_as_albedo = true
	basalt_mat.albedo_color = Color(0.92, 0.90, 0.87)
	basalt_mat.roughness = 0.80
	basalt_mat.metallic = 0.02
	basalt_mat.metallic_specular = 0.22
	basalt_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var b_alb := _load_texture("res://assets/world/textures/plaza_granite_albedo.png")
	var b_nrm := _load_texture("res://assets/world/textures/plaza_granite_normal.png")
	var b_rgh := _load_texture("res://assets/world/textures/plaza_granite_roughness.png")
	if b_alb == null:
		b_alb = _load_texture(SEOUL_TEXTURE_DIR + "seoul_hongdae_paver_albedo.png")
	if b_nrm == null:
		b_nrm = _load_texture(SEOUL_TEXTURE_DIR + "seoul_hongdae_paver_normal.png")
	if b_alb != null:
		basalt_mat.albedo_texture = b_alb
	if b_nrm != null:
		basalt_mat.normal_enabled = true
		basalt_mat.normal_texture = b_nrm
		basalt_mat.normal_scale = 0.92
	if b_rgh != null:
		basalt_mat.roughness_texture = b_rgh
		basalt_mat.roughness = 0.80
	_basalt_stone_mats.append(basalt_mat)

	var iron_mat := StandardMaterial3D.new()
	iron_mat.vertex_color_use_as_albedo = true
	iron_mat.albedo_color = Color("#2C3038")
	iron_mat.metallic = 0.56
	iron_mat.roughness = 0.46
	iron_mat.metallic_specular = 0.35

	walkway_mesh.surface_set_material(0, basalt_mat)
	walkway_mesh.surface_set_material(1, iron_mat)

	var walkway_mi := MeshInstance3D.new()
	walkway_mi.name = "HongdaeBasaltSteppingSlabs"
	walkway_mi.mesh = walkway_mesh
	parent.add_child(walkway_mi)

	# 4. Compact Sculpted Basalt Hanji Garden Walkway Lanterns framing the courtyard spine (pure ArrayMesh!)
	_build_walkway_basalt_lanterns(parent)


func _build_walkway_basalt_lanterns(parent: Node3D) -> void:
	## 6 sculpted Jeju basalt hanji garden walkway bollards lining the courtyard stepping spine
	## (pure ArrayMesh, 0 raw primitives; warm amber glow ignites cleanly at sunset/twilight!).
	var base_st := SurfaceTool.new()
	base_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow_st := SurfaceTool.new()
	glow_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var lantern_positions: Array[Vector3] = [
		Vector3(-2.35, 0.09,  10.5),
		Vector3( 2.35, 0.09,  10.5),
		Vector3(-2.35, 0.09,  -1.5),
		Vector3( 2.35, 0.09,  -1.5),
		Vector3(-2.35, 0.09, -13.5),
		Vector3( 2.35, 0.09, -13.5),
	]
	var basalt_col := Color("#35373C")
	var cap_col := Color("#2B2D32")
	for lp in lantern_positions:
		# Plinth + shaft + overhanging hanok-inspired stone cap
		_emit_box_uv(base_st, lp + Vector3(0.0, 0.14, 0.0), Vector3(0.32, 0.28, 0.32), basalt_col)
		_emit_box_uv(base_st, lp + Vector3(0.0, 0.38, 0.0), Vector3(0.24, 0.22, 0.24), basalt_col)
		_emit_box_uv(base_st, lp + Vector3(0.0, 0.78, 0.0), Vector3(0.38, 0.09, 0.38), cap_col)
		# Warm hanji paper recessed lantern firebox
		_emit_box_uv(glow_st, lp + Vector3(0.0, 0.60, 0.0), Vector3(0.20, 0.26, 0.20), Color("#FFE2A8"))

	var stone_mat := StandardMaterial3D.new()
	stone_mat.vertex_color_use_as_albedo = true
	stone_mat.roughness = 0.84
	stone_mat.metallic = 0.04

	var hanji_mat := StandardMaterial3D.new()
	hanji_mat.albedo_color = Color("#FFE2A8")
	hanji_mat.roughness = 0.28
	hanji_mat.emission_enabled = true
	hanji_mat.emission = Color("#FFB048")
	hanji_mat.emission_energy_multiplier = 0.18
	_emissive_targets.append({
		"mat": hanji_mat,
		"day": 0.14,
		"sunset": 1.65,
		"twilight": 3.10,
		"pulse": 0.04,
		"active_base": 0.14,
	})

	var lan_mesh := ArrayMesh.new()
	base_st.commit(lan_mesh)
	lan_mesh.surface_set_material(0, stone_mat)
	glow_st.commit(lan_mesh)
	lan_mesh.surface_set_material(1, hanji_mat)

	var lan_mi := MeshInstance3D.new()
	lan_mi.name = "SeoulWalkwayBasaltLanterns"
	lan_mi.mesh = lan_mesh
	parent.add_child(lan_mi)


func _emit_beveled_slab_uv(
	st: SurfaceTool,
	x0: float, x1: float, z0: float, z1: float,
	y_bot: float, y_top: float, bevel: float,
	top_col: Color, side_col: Color
) -> void:
	var bx: float = minf(bevel, (x1 - x0) * 0.25)
	var bz: float = minf(bevel, (z1 - z0) * 0.25)
	var ix0: float = x0 + bx
	var ix1: float = x1 - bx
	var iz0: float = z0 + bz
	var iz1: float = z1 - bz
	var uv_div: float = 3.2
	# Top honed stone surface
	_emit_quad_uv(
		st,
		Vector3(ix0, y_top, iz0), Vector3(ix1, y_top, iz0),
		Vector3(ix1, y_top, iz1), Vector3(ix0, y_top, iz1),
		Vector2(ix0 / uv_div, iz0 / uv_div), Vector2(ix1 / uv_div, iz0 / uv_div),
		Vector2(ix1 / uv_div, iz1 / uv_div), Vector2(ix0 / uv_div, iz1 / uv_div),
		Vector3.UP, top_col
	)
	# Subtle beveled chamfer aprons on all 4 slab edges
	_emit_quad_uv(
		st,
		Vector3(x0, y_bot, z0), Vector3(x1, y_bot, z0),
		Vector3(ix1, y_top, iz0), Vector3(ix0, y_top, iz0),
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.1), Vector2(0, 0.1),
		Vector3(0.0, 0.72, -0.69), side_col
	)
	_emit_quad_uv(
		st,
		Vector3(x1, y_bot, z1), Vector3(x0, y_bot, z1),
		Vector3(ix0, y_top, iz1), Vector3(ix1, y_top, iz1),
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.1), Vector2(0, 0.1),
		Vector3(0.0, 0.72, 0.69), side_col
	)
	_emit_quad_uv(
		st,
		Vector3(x0, y_bot, z1), Vector3(x0, y_bot, z0),
		Vector3(ix0, y_top, iz0), Vector3(ix0, y_top, iz1),
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.1), Vector2(0, 0.1),
		Vector3(-0.69, 0.72, 0.0), side_col
	)
	_emit_quad_uv(
		st,
		Vector3(x1, y_bot, z0), Vector3(x1, y_bot, z1),
		Vector3(ix1, y_top, iz1), Vector3(ix1, y_top, iz0),
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.1), Vector2(0, 0.1),
		Vector3(0.69, 0.72, 0.0), side_col
	)


func _build_seoul_road_markings(parent: Node3D) -> void:
	var mark_st := SurfaceTool.new()
	mark_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white_paint := Color("#DCDCD6")
	var kr_yellow := Color("#DAA428")

	# Wide Korean Zebra Crosswalks on Yanghwa-ro (South) & Sinchon-ro (North) & Flanking Avenues
	_emit_zebra_crosswalk(mark_st, Vector2(-3.2, 26.0), Vector2(-3.2, 42.5), 4.0, 0.52, 1.05, 0.019, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2( 3.2, 26.0), Vector2( 3.2, 42.5), 4.0, 0.52, 1.05, 0.019, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2( 0.0,-75.5), Vector2( 0.0,-90.5), 4.2, 0.52, 1.05, 0.019, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2(-62.5, 0.0), Vector2(-49.5, 0.0), 3.8, 0.50, 1.05, 0.019, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2( 49.5, 0.0), Vector2( 62.5, 0.0), 3.8, 0.50, 1.05, 0.019, white_paint)

	# Korean Double Yellow Centerlines along Yanghwa-ro (z=34.0) & Sinchon-ro (z=-83.0)
	for x_seg in [[-118.0, -10.0], [10.0, 118.0]]:
		var xa: float = float(x_seg[0])
		var xb: float = float(x_seg[1])
		_emit_flat_strip(mark_st, Vector2(xa, 33.82), Vector2(xb, 33.82), 0.14, 0.017, kr_yellow)
		_emit_flat_strip(mark_st, Vector2(xa, 34.18), Vector2(xb, 34.18), 0.14, 0.017, kr_yellow)
		_emit_flat_strip(mark_st, Vector2(xa, -83.18), Vector2(xb, -83.18), 0.14, 0.017, kr_yellow)
		_emit_flat_strip(mark_st, Vector2(xa, -82.82), Vector2(xb, -82.82), 0.14, 0.017, kr_yellow)

	# Wausan-ro (x=-56.0) & Eoulmadang-ro (x=+56.0) Yellow Centerlines
	for ax_x in [-56.0, 56.0]:
		_emit_flat_strip(mark_st, Vector2(ax_x - 0.16, -114.0), Vector2(ax_x - 0.16, -6.0), 0.14, 0.017, kr_yellow)
		_emit_flat_strip(mark_st, Vector2(ax_x + 0.16, -114.0), Vector2(ax_x + 0.16, -6.0), 0.14, 0.017, kr_yellow)
		_emit_flat_strip(mark_st, Vector2(ax_x - 0.16, 6.0), Vector2(ax_x - 0.16, 23.0), 0.14, 0.017, kr_yellow)
		_emit_flat_strip(mark_st, Vector2(ax_x + 0.16, 6.0), Vector2(ax_x + 0.16, 23.0), 0.14, 0.017, kr_yellow)
		_emit_flat_strip(mark_st, Vector2(ax_x - 0.16, 46.0), Vector2(ax_x - 0.16, 114.0), 0.14, 0.017, kr_yellow)
		_emit_flat_strip(mark_st, Vector2(ax_x + 0.16, 46.0), Vector2(ax_x + 0.16, 114.0), 0.14, 0.017, kr_yellow)

	var mark_mi := MeshInstance3D.new()
	mark_mi.name = "SeoulRoadMarkings"
	mark_mi.mesh = mark_st.commit()
	var mark_mat := StandardMaterial3D.new()
	mark_mat.vertex_color_use_as_albedo = true
	mark_mat.roughness = 0.68
	mark_mi.material_override = mark_mat
	parent.add_child(mark_mi)


func _append_seoul_sidewalk_aprons(st: SurfaceTool, buildings: Array, sw_w: float, sw_h: float) -> void:
	for b in buildings:
		var fp_raw: Array = b.get("footprint_xz", [])
		if fp_raw.size() < 3:
			continue
		var pts := PackedVector2Array()
		for pt in fp_raw:
			pts.append(Vector2(float(pt[0]), float(pt[1])))
		var s_area: float = _polygon_signed_area_2d(pts)
		if absf(s_area) < 4.0:
			continue
		var n: int = pts.size()
		for i in range(n):
			var p0 := pts[i]
			var p1 := pts[(i + 1) % n]
			var edge := p1 - p0
			var elen: float = edge.length()
			if elen < 0.5:
				continue
			var out_n2 := _outward_normal_2d(edge, s_area)
			var o0 := p0 + out_n2 * sw_w
			var o1 := p1 + out_n2 * sw_w
			_emit_quad_uv(
				st,
				Vector3(p0.x, sw_h, p0.y), Vector3(p1.x, sw_h, p1.y),
				Vector3(o1.x, sw_h, o1.y), Vector3(o0.x, sw_h, o0.y),
				Vector2(0, 0), Vector2(elen / 4.2, 0),
				Vector2(elen / 4.2, sw_w / 4.2), Vector2(0, sw_w / 4.2),
				Vector3.UP, Color.WHITE
			)


# ---------------------------------------------------------------------------
# 2. 40 Multi-Surface 64 m Hongdae Buildings + 4 Distinct Signage Facades
# ---------------------------------------------------------------------------

func _build_seoul_building_subchunks(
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

	var mat_brick := _make_tracked_facade_mat(
		"seoul_facade_brick",
		"seoul_brick_boutique",
		"seoul_brick_boutique_emissive.png",
		Color("#7D736C"),
		Color(0.98, 0.96, 0.94),
		0.05,
		0.18, 0.90, 2.25
	)
	var mat_indie := _make_tracked_facade_mat(
		"seoul_facade_indie",
		"seoul_indie_concrete",
		"seoul_indie_concrete_emissive.png",
		Color("#B8B4AE"),
		Color(0.98, 0.97, 0.96),
		0.06,
		0.22, 1.00, 2.40
	)
	var mat_modern := _make_tracked_facade_mat(
		"seoul_facade_modern",
		"seoul_indie_concrete",
		"seoul_indie_concrete_emissive.png",
		Color("#8E96A4"),
		Color(0.84, 0.88, 0.96),
		0.14,
		0.18, 0.85, 2.05
	)

	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = Color("#3F444D")
	roof_mat.roughness = 0.84
	roof_mat.metallic = 0.06

	var trim_mat := StandardMaterial3D.new()
	trim_mat.vertex_color_use_as_albedo = true
	trim_mat.roughness = 0.60
	trim_mat.metallic = 0.22

	# 4 Distinct Stylized Hongdae Café/Record/Studio Storefront Signage Materials!
	var sign_mats: Array[StandardMaterial3D] = []
	for si in range(SEOUL_SIGN_FILES.size()):
		var stex := _load_texture(SEOUL_TEXTURE_DIR + SEOUL_SIGN_FILES[si])
		var smat := StandardMaterial3D.new()
		smat.roughness = 0.22
		smat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if stex != null:
			smat.albedo_texture = stex
			smat.albedo_color = Color.WHITE
			smat.emission_enabled = true
			smat.emission_texture = stex
			smat.emission = Color.WHITE
			smat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			smat.emission_energy_multiplier = 0.36
		else:
			smat.albedo_color = Color("#343844")
		_emissive_targets.append({
			"mat": smat,
			"day": 0.36,
			"sunset": 1.15,
			"twilight": 2.05,
			"pulse": 0.04 if (si == 1 or si == 2) else 0.0,
			"active_base": 0.36,
		})
		sign_mats.append(smat)

	var style_mats: Dictionary = {
		"brick_boutique": mat_brick,
		"indie_concrete": mat_indie,
		"modern_tower": mat_modern,
	}

	var subchunks_root := Node3D.new()
	subchunks_root.name = "SeoulBuildingSubChunks_64m"
	parent.add_child(subchunks_root)

	var collider_sb := StaticBody3D.new()
	collider_sb.name = "SeoulBuildingColliders"
	collider_sb.collision_layer = 2
	parent.add_child(collider_sb)

	var used_sign_variants: Dictionary = {}

	for key in grouped.keys():
		var group_list: Array = grouped[key]
		var bucket_tools: Dictionary = {}
		var sign_tools: Dictionary = {}
		var roof_st := SurfaceTool.new()
		roof_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_roof := false
		var trim_st := SurfaceTool.new()
		trim_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_trim := false

		for b_idx in range(group_list.size()):
			var b: Dictionary = group_list[b_idx]
			var bid: String = String(b.get("id", "seoul_bldg"))
			var fp_raw: Array = b.get("footprint_xz", [])
			if fp_raw.size() < 3:
				continue
			var h: float = float(b.get("height_m", 16.0))
			var bmeta: Dictionary = building_meta.get(bid, {})
			var subtype: String = String(bmeta.get("seoul_subtype", "brick_boutique"))
			var sign_var: int = int(bmeta.get("sign_variant", b_idx % 4)) % SEOUL_SIGN_FILES.size()
			var has_canopy: bool = bool(bmeta.get("has_canopy", true))

			var pts := PackedVector2Array()
			for pt in fp_raw:
				pts.append(Vector2(float(pt[0]), float(pt[1])))
			var s_area: float = _polygon_signed_area_2d(pts)
			if absf(s_area) < 1.0:
				continue
			_building_footprints_world.append(pts)

			var wall_st: SurfaceTool = _ensure_bucket_st(bucket_tools, subtype if style_mats.has(subtype) else "brick_boutique")
			var main_h: float = h * 0.82 if (subtype == "modern_tower" and h >= 26.0) else h
			var uv_tile_m: float = 9.2
			var n: int = pts.size()
			var running_u: float = 0.0
			var trim_col := Color("#30343E") if subtype != "brick_boutique" else Color("#4A3E36")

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
				var v_bot: float = 1.0
				var v_top: float = 1.0 - (main_h / uv_tile_m)

				_emit_quad_uv(
					wall_st,
					Vector3(p0.x, 0.0, p0.y), Vector3(p1.x, 0.0, p1.y),
					Vector3(p1.x, main_h, p1.y), Vector3(p0.x, main_h, p0.y),
					Vector2(u0, v_bot), Vector2(u1, v_bot), Vector2(u1, v_top), Vector2(u0, v_top),
					nrm, Color.WHITE
				)

				# Crisp architectural roof parapet cap
				var c_proj: float = 0.26
				var c0 := p0 + out_n2 * c_proj
				var c1 := p1 + out_n2 * c_proj
				_emit_quad_uv(
					trim_st,
					Vector3(c0.x, main_h - 0.28, c0.y), Vector3(c1.x, main_h - 0.28, c1.y),
					Vector3(c1.x, main_h + 0.62, c1.y), Vector3(c0.x, main_h + 0.62, c0.y),
					Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
					nrm, trim_col
				)
				has_trim = true

				# Ground-floor Hongdae café awning + crisp stylized storefront fascia signboard!
				if has_canopy and elen >= 6.0:
					var mid2 := 0.5 * (p0 + p1)
					var faces_plaza := (absf(mid2.x) <= 50.0 and mid2.y >= -74.0 and mid2.y <= 54.0)
					if faces_plaza:
						var aw_proj: float = 0.65
						var a0 := p0 + out_n2 * aw_proj
						var a1 := p1 + out_n2 * aw_proj
						var aw_col := Color("#262A34") if (sign_var % 2 == 0) else Color("#3E5B52")
						_emit_quad_uv(
							trim_st,
							Vector3(p0.x, 3.72, p0.y), Vector3(p1.x, 3.72, p1.y),
							Vector3(a1.x, 3.52, a1.y), Vector3(a0.x, 3.52, a0.y),
							Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
							Vector3.UP, aw_col
						)
						# Mount distinct Hongdae café/record/studio fascia sign centered on the shopfront!
						var s_w: float = minf(elen * 0.72, 6.2)
						var t_half: float = (s_w * 0.5) / elen
						var sg0 := p0.lerp(p1, 0.5 - t_half) + out_n2 * 0.14
						var sg1 := p0.lerp(p1, 0.5 + t_half) + out_n2 * 0.14
						var s_st: SurfaceTool = _ensure_bucket_st(sign_tools, "sign_%d" % sign_var)
						_emit_quad_uv(
							s_st,
							Vector3(sg0.x, 3.78, sg0.y), Vector3(sg1.x, 3.78, sg1.y),
							Vector3(sg1.x, 5.18, sg1.y), Vector3(sg0.x, 5.18, sg0.y),
							Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0),
							nrm, Color.WHITE
						)
						used_sign_variants[sign_var] = true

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
					Vector3(a.x, main_h, a.y), Vector3(b2.x, main_h, b2.y), Vector3(c.x, main_h, c.y),
					Vector2(a.x / 8.0, a.y / 8.0), Vector2(b2.x / 8.0, b2.y / 8.0), Vector2(c.x / 8.0, c.y / 8.0),
					Vector3.UP, Color.WHITE
				)
				has_roof = true
				ti += 3

			# Stepped upper crown for modern Seoul towers
			if h > main_h + 1.5:
				var centroid := _polygon_centroid_2d(pts)
				var upper_pts := PackedVector2Array()
				for p in pts:
					upper_pts.append(centroid.lerp(p, 0.74))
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
					_emit_quad_uv(
						wall_st,
						Vector3(up0.x, main_h, up0.y), Vector3(up1.x, main_h, up1.y),
						Vector3(up1.x, h, up1.y), Vector3(up0.x, h, up0.y),
						Vector2(u_run / uv_tile_m, 1.0), Vector2((u_run + ulen) / uv_tile_m, 1.0),
						Vector2((u_run + ulen) / uv_tile_m, 1.0 - (h - main_h) / uv_tile_m),
						Vector2(u_run / uv_tile_m, 1.0 - (h - main_h) / uv_tile_m),
						Vector3(un2.x, 0.0, un2.y), Color.WHITE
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

			# Exact ConvexPolygonShape3D Building Collider (0 walkable overlaps!)
			_add_exact_building_collider(collider_sb, pts, h, r_idx)

		var sc_mesh := ArrayMesh.new()
		var surf_idx: int = 0
		for b_key in bucket_tools.keys():
			var b_st: SurfaceTool = bucket_tools[b_key]
			b_st.generate_tangents()
			b_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, style_mats.get(String(b_key), mat_brick))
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
		for skey in sign_tools.keys():
			var s_st: SurfaceTool = sign_tools[skey]
			s_st.commit(sc_mesh)
			var s_idx: int = int(String(skey).replace("sign_", ""))
			sc_mesh.surface_set_material(surf_idx, sign_mats[s_idx % sign_mats.size()])
			surf_idx += 1

		var sc_mi := MeshInstance3D.new()
		sc_mi.name = "SeoulSubChunk_%s" % key
		sc_mi.mesh = sc_mesh
		subchunks_root.add_child(sc_mi)
		subchunk_nodes[key] = sc_mi

	_distinct_sign_mats_used = used_sign_variants.size()
	return grouped.size()


func _ensure_bucket_st(bucket_tools: Dictionary, key: String) -> SurfaceTool:
	if not bucket_tools.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		bucket_tools[key] = st
	return bucket_tools[key] as SurfaceTool


func _make_tracked_facade_mat(
	cache_key: String,
	tex_stem: String,
	emi_filename: String,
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
		0.76,
		tint,
		Vector3.ONE,
		0.80,
		metallic,
		emi_filename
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
# 3. Warm Overhead Hongdae Fairy String Lights (Pure ArrayMesh - 0 Primitives!)
# ---------------------------------------------------------------------------

func _build_hongdae_string_lights(parent: Node3D, spans: Array) -> int:
	if spans.is_empty():
		return 0

	var root_s := Node3D.new()
	root_s.name = "HongdaeFairyStringLights"
	parent.add_child(root_s)

	var wire_mat := StandardMaterial3D.new()
	wire_mat.albedo_color = Color("#181A20")
	wire_mat.roughness = 0.72

	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color("#FFE6A6")
	bulb_mat.roughness = 0.16
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color("#FFB84C")
	bulb_mat.emission_energy_multiplier = 0.75
	_emissive_targets.append({
		"mat": bulb_mat,
		"day": 0.65,
		"sunset": 1.85,
		"twilight": 3.45,
		"pulse": 0.06,
		"active_base": 0.65,
	})

	var total_bulbs: int = 0
	for sp_i in range(spans.size()):
		var sp: Dictionary = spans[sp_i]
		var z_pos: float = float(sp.get("z", -28.0))
		var x0: float = float(sp.get("x0", -15.0))
		var x1: float = float(sp.get("x1", 15.0))
		var y_base: float = float(sp.get("y", 5.6))
		var cnt: int = int(sp.get("count", 9))
		var mid_x: float = 0.5 * (x0 + x1)

		var piv := Node3D.new()
		piv.name = "HongdaeStringSpan_%02d" % sp_i
		piv.position = Vector3(mid_x, y_base, z_pos)
		root_s.add_child(piv)

		var w_st := SurfaceTool.new()
		w_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var b_st := SurfaceTool.new()
		b_st.begin(Mesh.PRIMITIVE_TRIANGLES)

		var prev_pt := Vector3(x0 - mid_x, 0.0, 0.0)
		for bi in range(cnt + 1):
			var u: float = float(bi) / float(maxi(cnt, 1))
			var lx: float = lerpf(x0, x1, u) - mid_x
			var sag: float = 0.62 * (1.0 - pow(u * 2.0 - 1.0, 2.0))
			var pt := Vector3(lx, -sag, 0.0)
			if bi > 0:
				var seg_mid := 0.5 * (prev_pt + pt)
				var seg_len: float = prev_pt.distance_to(pt)
				_emit_box_uv(w_st, seg_mid, Vector3(seg_len, 0.032, 0.032), Color.WHITE)
			if bi < cnt:
				var bu: float = (float(bi) + 0.5) / float(maxi(cnt, 1))
				var bx: float = lerpf(x0, x1, bu) - mid_x
				var bsag: float = 0.62 * (1.0 - pow(bu * 2.0 - 1.0, 2.0))
				# Sculpted low-poly faceted Edison-bulb octahedron (ArrayMesh, zero SphereMesh!)
				_emit_octahedron_bulb(b_st, Vector3(bx, -bsag - 0.16, 0.0), 0.11, 0.16)
				total_bulbs += 1
			prev_pt = pt

		var span_mesh := ArrayMesh.new()
		w_st.commit(span_mesh)
		span_mesh.surface_set_material(0, wire_mat)
		b_st.commit(span_mesh)
		span_mesh.surface_set_material(1, bulb_mat)

		var span_mi := MeshInstance3D.new()
		span_mi.name = "StringLightMesh_%02d" % sp_i
		span_mi.mesh = span_mesh
		piv.add_child(span_mi)

		_string_light_pivots.append({
			"pivot": piv,
			"phase": float(sp_i) * 1.37,
		})

	return total_bulbs


func get_swaying_neon_lantern_count() -> int:
	return _neon_lantern_pivots.size()


func _build_seoul_neon_lanterns(parent: Node3D) -> int:
	## Seoul Atmosphere: 12 sculpted Korean hanging neon silk lanterns (pure ArrayMesh,
	## ZERO raw primitives!) swaying gracefully above Hongdae busking alley & Hanok pavilion.
	var lantern_specs: Array[Dictionary] = [
		{"pos": Vector3(-11.8, 4.95, 7.6), "col": Color("#FF4D7A"), "phase": 0.2, "amp": 0.085},
		{"pos": Vector3(-7.6, 5.10, 8.2), "col": Color("#2AD8FF"), "phase": 0.9, "amp": 0.092},
		{"pos": Vector3(-3.2, 4.95, 7.4), "col": Color("#FFB238"), "phase": 1.6, "amp": 0.080},
		{"pos": Vector3(3.4, 5.05, 7.8), "col": Color("#FF4D7A"), "phase": 2.3, "amp": 0.088},
		{"pos": Vector3(8.2, 4.90, 7.2), "col": Color("#2AD8FF"), "phase": 3.0, "amp": 0.095},
		{"pos": Vector3(12.6, 5.05, 6.8), "col": Color("#FFB238"), "phase": 3.7, "amp": 0.082},
		{"pos": Vector3(-11.4, 4.85, -3.6), "col": Color("#2AD8FF"), "phase": 4.4, "amp": 0.090},
		{"pos": Vector3(-5.8, 4.95, -4.4), "col": Color("#FFB238"), "phase": 5.1, "amp": 0.084},
		{"pos": Vector3(5.6, 4.95, -4.2), "col": Color("#FF4D7A"), "phase": 5.8, "amp": 0.088},
		{"pos": Vector3(11.4, 4.85, -3.5), "col": Color("#2AD8FF"), "phase": 0.6, "amp": 0.092},
		{"pos": Vector3(-4.4, 4.70, -13.6), "col": Color("#FFB238"), "phase": 1.9, "amp": 0.078},
		{"pos": Vector3(4.4, 4.70, -13.6), "col": Color("#FF4D7A"), "phase": 2.8, "amp": 0.078},
	]

	# Shared sculpted octagonal Korean lantern body + wooden caps + tassel (100% ArrayMesh!)
	var lmesh := ArrayMesh.new()
	var body_st := SurfaceTool.new()
	body_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cap_st := SurfaceTool.new()
	cap_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 8
	var profile: Array[Array] = [
		[-0.30, 0.12],
		[-0.44, 0.24],
		[-0.64, 0.26],
		[-0.84, 0.24],
		[-0.96, 0.12],
	]
	for ri in range(profile.size() - 1):
		var y0: float = float(profile[ri][0])
		var r0: float = float(profile[ri][1])
		var y1: float = float(profile[ri + 1][0])
		var r1: float = float(profile[ri + 1][1])
		for k in range(segs):
			var a0: float = float(k) * TAU / float(segs)
			var a1: float = float((k + 1) % segs) * TAU / float(segs)
			var p00 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
			var p01 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
			var p10 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
			var p11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
			var n := Vector3(cos(0.5 * (a0 + a1)), 0.0, sin(0.5 * (a0 + a1))).normalized()
			body_st.set_normal(n)
			body_st.add_vertex(p00)
			body_st.add_vertex(p01)
			body_st.add_vertex(p11)
			body_st.add_vertex(p00)
			body_st.add_vertex(p11)
			body_st.add_vertex(p10)
	body_st.commit(lmesh)

	# Suspension cord, dark top/bottom octagonal wood caps & hanging tassel
	_emit_box_uv(cap_st, Vector3(0.0, -0.15, 0.0), Vector3(0.022, 0.30, 0.022), Color.WHITE)
	_emit_box_uv(cap_st, Vector3(0.0, -0.29, 0.0), Vector3(0.26, 0.045, 0.26), Color.WHITE)
	_emit_box_uv(cap_st, Vector3(0.0, -0.97, 0.0), Vector3(0.24, 0.045, 0.24), Color.WHITE)
	_emit_box_uv(cap_st, Vector3(0.0, -1.14, 0.0), Vector3(0.042, 0.30, 0.042), Color.WHITE)
	cap_st.commit(lmesh)

	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = Color("#1E1A22")
	cap_mat.roughness = 0.55

	var root_l := Node3D.new()
	root_l.name = "SeoulSwayingNeonLanterns"
	parent.add_child(root_l)

	var mat_by_hex: Dictionary = {}
	for i in range(lantern_specs.size()):
		var sp: Dictionary = lantern_specs[i]
		var col: Color = sp["col"] as Color
		var hex_k: String = col.to_html(false)
		var lmat: StandardMaterial3D = null
		if mat_by_hex.has(hex_k):
			lmat = mat_by_hex[hex_k] as StandardMaterial3D
		else:
			lmat = StandardMaterial3D.new()
			lmat.resource_name = "SeoulNeonLantern_%s" % hex_k
			lmat.albedo_color = col.lightened(0.22)
			lmat.roughness = 0.42
			lmat.emission_enabled = true
			lmat.emission = col
			lmat.emission_energy_multiplier = 0.95
			mat_by_hex[hex_k] = lmat
			_emissive_targets.append({
				"mat": lmat,
				"day": 0.65,
				"sunset": 1.55,
				"twilight": 2.45,
				"pulse": 0.14,
				"active_base": 0.65,
			})

		var piv := Node3D.new()
		piv.name = "NeonLanternPivot_%02d" % i
		piv.position = sp["pos"] as Vector3
		root_l.add_child(piv)

		var lmi := MeshInstance3D.new()
		lmi.name = "NeonLanternMesh_%02d" % i
		lmi.mesh = lmesh
		lmi.set_surface_override_material(0, lmat)
		lmi.set_surface_override_material(1, cap_mat)
		lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piv.add_child(lmi)

		_neon_lantern_pivots.append({
			"pivot": piv,
			"phase": float(sp["phase"]),
			"amp": float(sp["amp"]),
		})

	return _neon_lantern_pivots.size()


# ---------------------------------------------------------------------------
# 4. 32 Interactive Tier-A Seoul WorldProps + 20 Autumn Gingko Trees
# ---------------------------------------------------------------------------

func _build_seoul_props_and_gingko(
	parent: Node3D,
	props_arr: Array,
	prop_meta: Dictionary
) -> Dictionary:
	var counts: Dictionary = {}
	var trees: Array = []

	var props_root := Node3D.new()
	props_root.name = "InteractiveSeoulProps"
	parent.add_child(props_root)

	var shared_emissive_mats: Dictionary = {}

	for p in props_arr:
		var pid: String = String(p.get("id", "seoul_prop"))
		var v1_kind: String = String(p.get("kind", "stone_planter"))
		var pmeta: Dictionary = prop_meta.get(pid, {})
		var seoul_kind: String = String(pmeta.get("seoul_kind", v1_kind))
		counts[seoul_kind] = int(counts.get(seoul_kind, 0)) + 1

		var pos_arr: Array = p.get("pos_xz", [0.0, 0.0])
		var pos_xz := Vector2(float(pos_arr[0]), float(pos_arr[1]))
		var rad: float = float(p.get("radius_m", 0.5))
		var h: float = float(p.get("height_m", 1.8))
		var mask: int = int(p.get("material_mask", 1))
		var init_state: String = String(p.get("initial_state", "NORMAL"))
		var yaw_rad: float = deg_to_rad(float(pmeta.get("yaw_deg", 0.0)))

		if v1_kind == "street_tree" or seoul_kind == "seoul_gingko_tree":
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
				"kind": "seoul_gingko_tree",
			})
			continue

		var wp := WorldPropCls.new()
		wp.configure(pid, v1_kind, pos_xz, rad, h, mask, init_state, 0, true, Vector2.ZERO, yaw_rad)
		props_root.add_child(wp)

		_apply_seoul_prop_visual(wp, seoul_kind, h, shared_emissive_mats)
		world_props[pid] = wp

		# Obstacle registration (4 corner column circles for open walkable Hanok Pavilion!)
		if seoul_kind == "seoul_hanok_pavilion":
			var cos_y: float = cos(yaw_rad)
			var sin_y: float = sin(yaw_rad)
			for lx in [-3.10, 3.10]:
				for lz in [-1.45, 1.45]:
					var wx: float = pos_xz.x + float(lx) * cos_y + float(lz) * sin_y
					var wz: float = pos_xz.y - float(lx) * sin_y + float(lz) * cos_y
					_obstacle_circles.append({
						"id": "%s_col_%.1f_%.1f" % [pid, float(lx), float(lz)],
						"center_xz": Vector2(wx, wz),
						"radius_m": 0.56,
						"kind": "seoul_hanok_column",
					})
		else:
			_obstacle_circles.append({
				"id": pid,
				"center_xz": pos_xz,
				"radius_m": maxf(rad, 0.45) + 0.22,
				"kind": seoul_kind,
			})

	# Batch all 20 Golden-Amber Autumn Gingko Trees via MultiMesh from sculpted GLB!
	if not trees.is_empty():
		_build_gingko_trees_multimesh(parent, trees)

	return counts


func _apply_seoul_prop_visual(
	wp: WorldPropCls,
	seoul_kind: String,
	target_h: float,
	shared_emissive_mats: Dictionary
) -> void:
	var vis_root: Node3D = wp.get_node_or_null("Visual") as Node3D
	if vis_root == null:
		return

	# Remove default NYC meshes inside WorldProp/Visual synchronously (zero orphan nodes!)
	for ch in vis_root.get_children():
		vis_root.remove_child(ch)
		ch.free()

	# Replace default collider on Hanok Pavilion with exact 4 corner column colliders so central 5.4m stays OPEN!
	if seoul_kind == "seoul_hanok_pavilion":
		for ch in wp.get_children():
			if ch is StaticBody3D:
				wp.remove_child(ch)
				ch.free()
		for lx in [-3.10, 3.10]:
			for lz in [-1.45, 1.45]:
				var sb := StaticBody3D.new()
				sb.name = "HanokCol_%.1f_%.1f" % [float(lx), float(lz)]
				sb.collision_layer = 2
				var cs := CollisionShape3D.new()
				var cyl := CylinderShape3D.new()
				cyl.radius = 0.34
				cyl.height = 3.6
				cs.shape = cyl
				cs.position = Vector3(float(lx), 1.8, float(lz))
				sb.add_child(cs)
				wp.add_child(sb)

	var glb_path: String = ""
	var tint_crimson_hydrant: bool = false
	match seoul_kind:
		"seoul_hanok_pavilion":
			glb_path = SEOUL_PROP_DIR + "seoul_hanok_pavilion.glb"
		"seoul_busking_stage":
			glb_path = SEOUL_PROP_DIR + "seoul_busking_stage.glb"
		"seoul_pocha_cart":
			glb_path = SEOUL_PROP_DIR + "seoul_pocha_cart.glb"
		"seoul_street_terrace":
			glb_path = SEOUL_PROP_DIR + "seoul_street_terrace.glb"
		"seoul_crimson_hydrant":
			glb_path = "res://assets/world/props/nyc_dep_hydrant.glb"
			tint_crimson_hydrant = true
		"seoul_bronze_gong":
			glb_path = "res://assets/world/props/nyc_bronze_bell_pylon.glb"
		"seoul_street_lamp":
			glb_path = "res://assets/world/props/nyc_cast_iron_lamp.glb"
		"seoul_glass_storefront":
			glb_path = "res://assets/world/props/nyc_cafe_awning_set.glb"
		_:
			glb_path = "res://assets/world/props/nyc_stone_planter.glb"

	var mounted_meshes: Array[MeshInstance3D] = []
	var packed := _load_glb_packed_scene(glb_path)
	if packed != null:
		var inst := packed.instantiate() as Node3D
		if inst != null:
			inst.name = "SeoulGLBModel"
			vis_root.add_child(inst)
			_collect_meshes_recursive(inst, mounted_meshes)
			var bounds := _compute_local_aabb(inst, mounted_meshes)
			if bounds.size.y > 0.05:
				var sf: float = 1.0
				if bounds.size.y < target_h * 0.72 or bounds.size.y > target_h * 1.35:
					sf = target_h / bounds.size.y
				inst.scale = Vector3.ONE * sf
				inst.position.y = -bounds.position.y * sf

			if tint_crimson_hydrant:
				var red_mat := StandardMaterial3D.new()
				red_mat.albedo_color = Color("#C8222B")
				red_mat.metallic = 0.48
				red_mat.roughness = 0.30
				for mi in mounted_meshes:
					mi.material_override = red_mat
			elif seoul_kind == "seoul_hanok_pavilion":
				_register_glb_emissive_materials(inst, shared_emissive_mats, 0.55, 1.55, 2.85, 0.04)
			elif seoul_kind == "seoul_busking_stage":
				_register_glb_emissive_materials(inst, shared_emissive_mats, 0.85, 1.85, 3.20, 0.07)
			elif seoul_kind == "seoul_pocha_cart":
				_register_glb_emissive_materials(inst, shared_emissive_mats, 0.75, 1.80, 3.10, 0.05)

	wp._glb_meshes = mounted_meshes
	wp._uses_glb = true
	wp.sync_from_sim(wp.sim_node)


func _build_gingko_trees_multimesh(parent: Node3D, trees: Array) -> void:
	# Reuse sculpted branching NYC tree GLBs tinted radiant Korean autumn golden-amber gingko!
	var packed_a := _load_glb_packed_scene("res://assets/world/props/nyc_leafy_tree_a.glb")
	var packed_b := _load_glb_packed_scene("res://assets/world/props/nyc_leafy_tree_b.glb")
	var variants: Array[PackedScene] = []
	if packed_a != null:
		variants.append(packed_a)
	if packed_b != null:
		variants.append(packed_b)
	if variants.is_empty():
		return

	var buckets: Array = []
	for _v in range(variants.size()):
		buckets.append([])
	for i in range(trees.size()):
		(buckets[i % variants.size()] as Array).append({"idx": i, "td": trees[i]})

	for v_idx in range(variants.size()):
		var b_trees: Array = buckets[v_idx]
		if b_trees.is_empty():
			continue
		var temp_inst := variants[v_idx].instantiate() as Node3D
		if temp_inst == null:
			continue

		var glb_meshes: Array[MeshInstance3D] = []
		_collect_meshes_recursive(temp_inst, glb_meshes)
		var bounds := _compute_local_aabb(temp_inst, glb_meshes)
		var glb_h: float = maxf(bounds.size.y, 1.0)
		var y_ground_off: float = -bounds.position.y

		var parts: Array[Dictionary] = []
		for mi in glb_meshes:
			if mi.mesh == null:
				continue
			var mesh_dup := mi.mesh.duplicate(false) as Mesh
			for si in range(mesh_dup.get_surface_count()):
				var sm := mesh_dup.surface_get_material(si)
				if sm is StandardMaterial3D:
					var smd := (sm as StandardMaterial3D).duplicate() as StandardMaterial3D
					var sname := smd.resource_name.to_lower()
					var is_bark := sname.contains("bark") or sname.contains("trunk") or sname.contains("wood")
					if (not is_bark) and (sname.contains("leaf") or sname.contains("canopy") or sname.contains("foliage") or si >= 1):
						# Radiant Seoul Autumn Golden-Amber Gingko Canopy Tint!
						smd.albedo_color = Color("#F5B82E") if (v_idx == 0) else Color("#E89E24")
						smd.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
						smd.alpha_scissor_threshold = 0.42
						smd.cull_mode = BaseMaterial3D.CULL_DISABLED
						smd.roughness = 0.58
						_gingko_canopy_mats.append(smd)
					mesh_dup.surface_set_material(si, smd)
			parts.append({
				"mesh": mesh_dup,
				"rel_xf": _relative_transform(temp_inst, mi),
			})
		temp_inst.free()

		for p_idx in range(parts.size()):
			var part: Dictionary = parts[p_idx]
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "SeoulGingkoTrees_V%d_Part%d_MM" % [v_idx, p_idx]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = part["mesh"] as Mesh
			mm.instance_count = b_trees.size()
			var rel_xf: Transform3D = part["rel_xf"]

			for k in range(b_trees.size()):
				var entry: Dictionary = b_trees[k]
				var td: Dictionary = entry["td"]
				var p2: Vector2 = td["pos"]
				var th: float = clampf(float(td["h"]), 5.8, 8.6)
				var sf: float = clampf(th / glb_h, 0.80, 1.25)
				var yaw: float = float(td.get("yaw", fmod(float(entry["idx"]) * 2.39996, TAU)))
				var tree_xf := Transform3D(
					Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sf),
					Vector3(p2.x, y_ground_off * sf, p2.y)
				)
				mm.set_instance_transform(k, tree_xf * rel_xf)

			mmi.multimesh = mm
			parent.add_child(mmi)


# ---------------------------------------------------------------------------
# 5. 56 Pre-Allocated Subtle Falling Golden Gingko Leaves (ArrayMesh MultiMesh)
# ---------------------------------------------------------------------------

func _pick_safe_gingko_leaf_xz(u_x: float, u_z: float, idx: int) -> Vector2:
	## Keep falling gingko leaves gracefully near the tree canopies & Hanok grove,
	## strictly clear of the foreground camera/player zone (0, 12..17) and Minjun (-10.2, 4.2)!
	var side: float = -1.0 if (idx % 2 == 0) else 1.0
	var px: float
	var pz: float
	if idx % 3 == 0:
		# Northern Hanok courtyard gingko canopy zone
		px = lerpf(-26.0, 26.0, u_x)
		pz = lerpf(-56.0, -14.0, u_z)
	else:
		# Flanking east/west Hongdae gingko boulevard trees
		px = side * lerpf(13.5, 33.0, u_x)
		pz = lerpf(-44.0, 18.0, u_z)
	var candidate := Vector2(px, pz)
	# Hard-keep clear of Minjun's portrait area (-10.2, 4.2) and spawn camera zone (0.0, 14.5)
	if candidate.distance_to(Vector2(-10.2, 4.2)) < 5.5:
		candidate.x = -17.5 - fposmod(float(idx) * 1.3, 6.0)
	if candidate.distance_to(Vector2(0.0, 14.5)) < 6.5:
		candidate.x = side * (14.5 + fposmod(float(idx) * 1.1, 8.0))
	return candidate


func _build_falling_gingko_leaves(parent: Node3D) -> void:
	# Compact realistic fan-shaped Korean gingko leaf (~3..4.5 cm, ArrayMesh, 0 raw primitives!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stem := Vector3(0.0, 0.0, -0.036)
	var fl := Vector3(-0.038, 0.005, 0.022)
	var fc_l := Vector3(-0.010, 0.007, 0.036)
	var notch := Vector3(0.0, 0.004, 0.024)
	var fc_r := Vector3(0.010, 0.007, 0.036)
	var fr := Vector3(0.038, 0.005, 0.022)
	var gold := Color("#F2B82C")
	_emit_tri_uv(st, stem, notch, fl, Vector2(0.5, 0), Vector2(0.5, 0.7), Vector2(0, 0.6), Vector3.UP, gold)
	_emit_tri_uv(st, stem, fr, notch, Vector2(0.5, 0), Vector2(1, 0.6), Vector2(0.5, 0.7), Vector3.UP, gold)
	_emit_tri_uv(st, fl, notch, fc_l, Vector2(0, 0.6), Vector2(0.5, 0.7), Vector2(0.3, 1), Vector3.UP, gold.lightened(0.08))
	_emit_tri_uv(st, notch, fr, fc_r, Vector2(0.5, 0.7), Vector2(1, 0.6), Vector2(0.7, 1), Vector3.UP, gold.lightened(0.08))
	var leaf_mesh := st.commit()

	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color("#F4BE34")
	lmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	lmat.roughness = 0.50
	lmat.emission_enabled = true
	lmat.emission = Color("#FFB838")
	lmat.emission_energy_multiplier = 0.16
	_emissive_targets.append({
		"mat": lmat,
		"day": 0.14,
		"sunset": 0.40,
		"twilight": 0.75,
		"pulse": 0.0,
		"active_base": 0.14,
	})

	_leaf_mmi = MultiMeshInstance3D.new()
	_leaf_mmi.name = "FallingGingkoLeaves_MM"
	_leaf_mmi.material_override = lmat
	_leaf_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = leaf_mesh
	mm.instance_count = GINGKO_LEAF_COUNT
	_leaf_mmi.multimesh = mm

	_leaf_states.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261018
	for i in range(GINGKO_LEAF_COUNT):
		var safe_xz := _pick_safe_gingko_leaf_xz(rng.randf(), rng.randf(), i)
		var py: float = rng.randf_range(2.6, 11.5)
		var ls: Dictionary = {
			"pos": Vector3(safe_xz.x, py, safe_xz.y),
			"drift_x": rng.randf_range(0.38, 1.05),
			"drift_z": rng.randf_range(-0.50, 0.50),
			"fall_spd": rng.randf_range(0.38, 0.78),
			"flutter_hz": rng.randf_range(1.5, 2.8),
			"phase": rng.randf_range(0.0, TAU),
			"scale": rng.randf_range(0.45, 0.72),
			"respawn_y": rng.randf_range(8.0, 12.2),
		}
		_leaf_states.append(ls)
		mm.set_instance_transform(
			i,
			Transform3D(Basis.from_euler(Vector3(0.35, float(i), 0.25)).scaled(Vector3.ONE * float(ls["scale"])), ls["pos"])
		)

	parent.add_child(_leaf_mmi)


# ---------------------------------------------------------------------------
# 6. 6 Cruising Seoul Haechi Orange Taxis (`seoul_orange_taxi.glb`)
# ---------------------------------------------------------------------------

func _build_seoul_taxis(parent: Node3D, routes: Array) -> int:
	if routes.is_empty():
		return 0
	var packed := _load_glb_packed_scene(SEOUL_PROP_DIR + "seoul_orange_taxi.glb")
	if packed == null:
		return 0

	var root_v := Node3D.new()
	root_v.name = "SeoulHaechiOrangeTaxis"
	parent.add_child(root_v)

	var shared_emi: Dictionary = {}
	var spawned: int = 0
	for i in range(routes.size()):
		var rt: Dictionary = routes[i]
		var a_arr: Array = rt.get("a", [-116.0, 37.8])
		var b_arr: Array = rt.get("b", [116.0, 37.8])
		var a := Vector2(float(a_arr[0]), float(a_arr[1]))
		var b := Vector2(float(b_arr[0]), float(b_arr[1]))
		var t0: float = float(rt.get("phase", 0.25))
		var p: Vector2 = a.lerp(b, t0)
		var dir2: Vector2 = (b - a).normalized()
		var yaw: float = atan2(dir2.x, dir2.y)

		var taxi_root := Node3D.new()
		taxi_root.name = "SeoulTaxi_%02d" % i
		taxi_root.position = Vector3(p.x, 0.0, p.y)
		taxi_root.rotation.y = yaw
		root_v.add_child(taxi_root)

		var inst := packed.instantiate() as Node3D
		if inst == null:
			continue
		inst.name = "SeoulOrangeTaxiGLB"
		taxi_root.add_child(inst)

		var meshes: Array[MeshInstance3D] = []
		_collect_meshes_recursive(inst, meshes)
		var tb := _compute_local_aabb(inst, meshes)
		var base_y: float = 0.0
		if tb.size.length() > 0.1:
			var long_axis: float = maxf(tb.size.x, tb.size.z)
			var sf: float = 1.0
			if long_axis < 3.4 or long_axis > 5.8:
				sf = 4.55 / maxf(long_axis, 0.1)
			inst.scale = Vector3.ONE * sf
			if tb.size.x > tb.size.z * 1.2:
				inst.rotation.y = PI * 0.5
			base_y = -tb.position.y * sf
			inst.position.y = base_y

		_register_glb_emissive_materials(inst, shared_emi, 1.05, 1.95, 3.10, 0.0)
		_taxis.append({
			"node": taxi_root,
			"visual": inst,
			"base_y": base_y,
			"a": a,
			"b": b,
			"length": a.distance_to(b),
			"speed": float(rt.get("speed", 8.0)),
			"t": t0,
		})
		spawned += 1

	return spawned


# ---------------------------------------------------------------------------
# 7. Unified Quantized-Grid NavigationRegion3D (0 Warnings!) & 8. Pedestrians
# ---------------------------------------------------------------------------

func _build_walkable_navigation(parent: Node3D, zones_arr: Array) -> Dictionary:
	var region := NavigationRegion3D.new()
	region.name = "SeoulWalkableNavRegion"
	var nav_mesh := NavigationMesh.new()

	var cell_q: int = 4  # 2.0 m in 0.5 m quantized units
	var zone_qbounds: Array[Vector4i] = []
	var x_set: Dictionary = {}
	var z_set: Dictionary = {}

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

		var qx0: int = int(round(min_x * 2.0))
		var qz0: int = int(round(min_z * 2.0))
		var qx1: int = int(round(max_x * 2.0))
		var qz1: int = int(round(max_z * 2.0))
		if qx1 <= qx0 or qz1 <= qz0:
			continue
		zone_qbounds.append(Vector4i(qx0, qz0, qx1, qz1))

		x_set[qx0] = true
		x_set[qx1] = true
		var gx: int = int(floor(float(qx0) / float(cell_q))) * cell_q + cell_q
		while gx < qx1:
			x_set[gx] = true
			gx += cell_q

		z_set[qz0] = true
		z_set[qz1] = true
		var gz: int = int(floor(float(qz0) / float(cell_q))) * cell_q + cell_q
		while gz < qz1:
			z_set[gz] = true
			gz += cell_q

	var all_qx: Array[int] = []
	for k in x_set.keys():
		all_qx.append(int(k))
	all_qx.sort()

	var all_qz: Array[int] = []
	for k in z_set.keys():
		all_qz.append(int(k))
	all_qz.sort()

	var qx_to_idx: Dictionary = {}
	for i in range(all_qx.size()):
		qx_to_idx[all_qx[i]] = i
	var qz_to_idx: Dictionary = {}
	for i in range(all_qz.size()):
		qz_to_idx[all_qz[i]] = i

	var z_stride: int = all_qz.size() + 1
	var occupied_cells: Dictionary = {}
	for zb in zone_qbounds:
		var xi0: int = int(qx_to_idx[zb.x])
		var zi0: int = int(qz_to_idx[zb.y])
		var xi1: int = int(qx_to_idx[zb.z])
		var zi1: int = int(qz_to_idx[zb.w])
		for xi in range(xi0, xi1):
			var row_base: int = xi * z_stride
			for zi in range(zi0, zi1):
				occupied_cells[row_base + zi] = true

	var vert_map: Dictionary = {}
	var verts := PackedVector3Array()
	var polys: Array[PackedInt32Array] = []
	var edge_counts: Dictionary = {}
	var poly_count: int = 0

	for xi in range(all_qx.size() - 1):
		var x0: float = float(all_qx[xi]) * 0.5
		var x1: float = float(all_qx[xi + 1]) * 0.5
		var row_base: int = xi * z_stride
		for zi in range(all_qz.size() - 1):
			if not occupied_cells.has(row_base + zi):
				continue
			var z0: float = float(all_qz[zi]) * 0.5
			var z1: float = float(all_qz[zi + 1]) * 0.5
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
	var over_shared_edges: int = 0
	for cnt in edge_counts.values():
		var c: int = int(cnt)
		if c >= 2:
			stitched_edges += 1
		if c > 2:
			over_shared_edges += 1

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
		"over_shared_edges": over_shared_edges,
	}


func _build_seoul_pedestrians(parent: Node3D) -> int:
	seoul_pedestrians = PedCrowdCls.new()
	seoul_pedestrians.name = "SeoulPedestrianCrowd"
	parent.add_child(seoul_pedestrians)
	seoul_pedestrians.set_obstacles(_obstacle_circles, _building_footprints_world, Vector3.ZERO)
	seoul_pedestrians.spawn_crowd(PEDESTRIAN_COUNT, Vector3.ZERO)

	for i in range(seoul_pedestrians.agents.size()):
		var ag: Dictionary = seoul_pedestrians.agents[i]
		var n: Node3D = ag.get("node", null)
		if n == null or not is_instance_valid(n):
			continue
		var coat_col: Color = SEOUL_COAT_PALETTE[i % SEOUL_COAT_PALETTE.size()]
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
	return seoul_pedestrians.agents.size()


# ---------------------------------------------------------------------------
# 9. Distant Seoul Mapo / Namsan Tower Skyline Ring & 10. Evening Accent Lights
# ---------------------------------------------------------------------------

func _build_distant_seoul_skyline(parent: Node3D) -> void:
	# Horizon skirt built as ArrayMesh (zero raw PlaneMesh!)
	var sk_st := SurfaceTool.new()
	sk_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_emit_quad_uv(
		sk_st,
		Vector3(-280.0, -0.06, -280.0), Vector3(280.0, -0.06, -280.0),
		Vector3(280.0, -0.06, 280.0), Vector3(-280.0, -0.06, 280.0),
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
		Vector3.UP, Color.WHITE
	)
	var skirt_mi := MeshInstance3D.new()
	skirt_mi.name = "DistantSeoulHorizonSkirt"
	skirt_mi.mesh = sk_st.commit()
	skirt_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var skirt_mat := StandardMaterial3D.new()
	skirt_mat.albedo_color = Color("#2A2E38")
	skirt_mat.roughness = 0.88
	skirt_mi.material_override = skirt_mat
	parent.add_child(skirt_mi)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260920
	var ring_count: int = 30
	for i in range(ring_count):
		var a: float = (float(i) / float(ring_count)) * TAU
		var dist: float = rng.randf_range(150.0, 182.0)
		var cx: float = cos(a) * dist
		var cz: float = sin(a) * dist
		var bw: float = rng.randf_range(18.0, 32.0)
		var bd: float = rng.randf_range(16.0, 26.0)
		var bh: float = rng.randf_range(28.0, 74.0)
		var shade: float = rng.randf_range(0.50, 0.66)
		_emit_box_uv(st, Vector3(cx, bh * 0.5, cz), Vector3(bw, bh, bd), Color(shade * 0.94, shade * 0.96, shade * 1.04))

	# Iconic distant N Seoul Tower (Namsan) silhouette needle on the eastern horizon!
	_emit_box_uv(st, Vector3(168.0, 56.0, -28.0), Vector3(6.5, 112.0, 6.5), Color("#6C7484"))
	_emit_box_uv(st, Vector3(168.0, 102.0, -28.0), Vector3(15.0, 11.0, 15.0), Color("#7D8596"))
	_emit_box_uv(st, Vector3(168.0, 128.0, -28.0), Vector3(2.4, 34.0, 2.4), Color("#8E96A8"))
	st.generate_tangents()

	var sky_mi := MeshInstance3D.new()
	sky_mi.name = "DistantSeoulSkylineRing"
	sky_mi.mesh = st.commit()
	sky_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sky_mat := _make_tracked_facade_mat(
		"seoul_distant_skyline",
		"seoul_indie_concrete",
		"seoul_indie_concrete_emissive.png",
		Color("#5E667A"),
		Color(0.64, 0.68, 0.78),
		0.08,
		0.10, 0.62, 1.45
	)
	sky_mat.uv1_scale = Vector3(2.0, 3.0, 1.0)
	sky_mi.material_override = sky_mat
	parent.add_child(sky_mi)


func _build_evening_accent_lights(parent: Node3D) -> void:
	# 6 lightweight unshadowed OmniLight3D pools washing Hongdae in warm pocha amber,
	# Hanok lantern gold, and electric indie violet/cyan rim glow during Evening!
	var specs: Array[Dictionary] = [
		{"name": "SeoulPool_Hanok",    "pos": Vector3(  0.0, 5.4, -21.5), "col": Color("#FFB652"), "energy": 13.0, "range": 34.0},
		{"name": "SeoulPool_Busking",  "pos": Vector3(-16.0, 4.8,   3.5), "col": Color("#48D8FF"), "energy": 13.0, "range": 32.0},
		{"name": "SeoulPool_Pocha",    "pos": Vector3( 18.0, 4.4,   2.0), "col": Color("#FF7C2E"), "energy": 13.5, "range": 32.0},
		{"name": "SeoulPool_HanokN",   "pos": Vector3(  0.0, 5.4, -44.0), "col": Color("#FFC46B"), "energy": 11.0, "range": 32.0},
		{"name": "SeoulPool_Violet",   "pos": Vector3(  0.0, 8.2,   0.0), "col": Color("#A87CFF"), "energy":  9.5, "range": 38.0},
		{"name": "SeoulPool_Yanghwa",  "pos": Vector3(  0.0, 6.2,  22.0), "col": Color("#FF86A4"), "energy": 10.0, "range": 34.0},
	]
	var lights_root := Node3D.new()
	lights_root.name = "SeoulEveningLightPools"
	parent.add_child(lights_root)

	for sp in specs:
		var l := OmniLight3D.new()
		l.name = String(sp["name"])
		l.position = sp["pos"] as Vector3
		l.light_color = sp["col"] as Color
		l.light_energy = 0.0
		l.omni_range = float(sp["range"])
		l.omni_attenuation = 1.32
		l.shadow_enabled = false
		l.visible = false
		l.set_meta("base_energy", float(sp["energy"]))
		lights_root.add_child(l)
		_evening_lights.append(l)

	# Warm amber Korean lantern light pools stepping down the central Hongdae-Hanok
	# courtyard basalt walkway at night (kept distinct from primary 6 accent pools for test parity!).
	var walkway_specs: Array[Dictionary] = [
		{"name": "SeoulWalkwayLanternPool_01", "pos": Vector3(0.0, 3.1,  10.5), "col": Color("#FFB04A"), "energy": 11.5, "range": 18.5},
		{"name": "SeoulWalkwayLanternPool_02", "pos": Vector3(0.0, 3.1,  -1.5), "col": Color("#FFB652"), "energy": 11.5, "range": 18.5},
		{"name": "SeoulWalkwayLanternPool_03", "pos": Vector3(0.0, 3.1, -13.5), "col": Color("#FFAC42"), "energy": 12.0, "range": 19.0},
		{"name": "SeoulWalkwayLanternPool_04", "pos": Vector3(0.0, 3.3, -31.5), "col": Color("#FFBA58"), "energy": 11.0, "range": 19.0},
	]
	for wsp in walkway_specs:
		var wl := OmniLight3D.new()
		wl.name = String(wsp["name"])
		wl.position = wsp["pos"] as Vector3
		wl.light_color = wsp["col"] as Color
		wl.light_energy = 0.0
		wl.omni_range = float(wsp["range"])
		wl.omni_attenuation = 1.42
		wl.shadow_enabled = false
		wl.visible = false
		wl.set_meta("base_energy", float(wsp["energy"]))
		lights_root.add_child(wl)
		_walkway_lantern_lights.append(wl)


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
				if std.emission_enabled or rname.contains("emissive") or rname.contains("lantern") or rname.contains("neon") or rname.contains("headlight") or rname.contains("fairy") or rname.contains("sign"):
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
			Vector3(p0.x, y_pos, p0.y), Vector3(p1.x, y_pos, p1.y),
			Vector3(p2.x, y_pos, p2.y), Vector3(p3.x, y_pos, p3.y),
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
			Vector3.UP, col
		)
		s += bar_pitch_m


func _emit_flat_strip(st: SurfaceTool, pa: Vector2, pb: Vector2, width_m: float, y_pos: float, col: Color) -> void:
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
		Vector3(v0.x, y_pos, v0.y), Vector3(v1.x, y_pos, v1.y),
		Vector3(v2.x, y_pos, v2.y), Vector3(v3.x, y_pos, v3.y),
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
		Vector3.UP, col
	)


func _emit_octahedron_bulb(st: SurfaceTool, center: Vector3, rad: float, hh: float) -> void:
	var top := center + Vector3(0.0, hh, 0.0)
	var bot := center + Vector3(0.0, -hh, 0.0)
	var p0 := center + Vector3(rad, 0.0, 0.0)
	var p1 := center + Vector3(0.0, 0.0, rad)
	var p2 := center + Vector3(-rad, 0.0, 0.0)
	var p3 := center + Vector3(0.0, 0.0, -rad)
	var ring: Array[Vector3] = [p0, p1, p2, p3]
	for i in range(4):
		var a := ring[i]
		var b := ring[(i + 1) % 4]
		var n_up := ((a - center) + (b - center) + Vector3(0.0, hh, 0.0)).normalized()
		var n_dn := ((a - center) + (b - center) + Vector3(0.0, -hh, 0.0)).normalized()
		_emit_tri_uv(st, a, b, top, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 1), n_up, Color.WHITE)
		_emit_tri_uv(st, b, a, bot, Vector2(1, 0), Vector2(0, 0), Vector2(0.5, 1), n_dn, Color.WHITE)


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


static func _dist_to_polygon_edges(pt: Vector2, ring: PackedVector2Array) -> float:
	var best: float = 1e9
	var n: int = ring.size()
	for i in range(n):
		var a := ring[i]
		var b := ring[(i + 1) % n]
		var ab := b - a
		var l2: float = ab.length_squared()
		var t: float = clampf((pt - a).dot(ab) / l2, 0.0, 1.0) if l2 > 1e-6 else 0.0
		var proj := a + ab * t
		best = minf(best, pt.distance_to(proj))
	return best


static func _closest_point_on_polygon(pt: Vector2, ring: PackedVector2Array) -> Dictionary:
	var s_area: float = _polygon_signed_area_2d(ring)
	var best_d2: float = 1e18
	var best_pt := pt
	var best_n := Vector2(1.0, 0.0)
	var n: int = ring.size()
	for i in range(n):
		var a := ring[i]
		var b := ring[(i + 1) % n]
		var ab := b - a
		var l2: float = ab.length_squared()
		var t: float = clampf((pt - a).dot(ab) / l2, 0.0, 1.0) if l2 > 1e-6 else 0.0
		var proj := a + ab * t
		var d2: float = pt.distance_squared_to(proj)
		if d2 < best_d2:
			best_d2 = d2
			best_pt = proj
			best_n = _outward_normal_2d(ab, s_area) if l2 > 1e-6 else Vector2(1.0, 0.0)
	return {"point": best_pt, "normal": best_n}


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
