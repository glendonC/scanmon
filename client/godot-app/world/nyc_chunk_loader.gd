class_name NYCChunkLoader
extends Node3D
## Pure-NYC Open Data World Chunk Loader.
##
## Loads real `scanmon.world_chunk.v1` JSON (`nyc_wash_sq_0_0.world_chunk.v1.json`,
## `nyc_soho_north_0_1.world_chunk.v1.json` - single or seamlessly multi-chunk!),
## builds multi-surface 64 m x 64 m architectural building sub-chunks with proper
## world-space UVs, tangents, real CC0 PBR facade/roof textures, projecting cornices,
## parapets, and classic NYC rooftop water towers; builds exact rotated Manhattan
## Convex/Concave building colliders (0 m² blocked sidewalks); renders textured
## asphalt streets, crosswalks, raised granite sidewalks, park lawns, Washington Square
## Plaza & sculpted Washington Square Fountain (`washington_square_fountain.glb` +
## shimmering `vfx_puddle_water.gdshader`); instances real branching leafy street trees
## (`nyc_leafy_tree_a/b.glb` via MultiMesh); spawns cruising NYC yellow cabs
## (`nyc_yellow_cab.glb`) along verified clear Manhattan streets; and constructs a
## stitched shared-vertex `NavigationRegion3D` strictly from `walkable_zones`.

const RG = preload("res://sim_core/reaction_graph.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const HorizonRingCls = preload("res://world/city_horizon_ring.gd")
const PainterlyAtmoCls = preload("res://world/painterly_atmosphere.gd")

const CITY_MANIFEST_PATH: String = "res://assets/world/city_manifest.v1.json"
const CHUNK_WASH_SQ_PATH: String = "res://assets/world/nyc_wash_sq_0_0.world_chunk.v1.json"
const CHUNK_SOHO_PATH: String = "res://assets/world/nyc_soho_north_0_1.world_chunk.v1.json"
const CHUNK_WEST_VILLAGE_PATH: String = "res://assets/world/nyc_west_village_-1_0.world_chunk.v1.json"
const CHUNK_ASTOR_PLACE_PATH: String = "res://assets/world/nyc_astor_place_1_0.world_chunk.v1.json"
const SOHO_CHUNK_OFFSET: Vector3 = Vector3(0.0, 0.0, 256.0)
const WEST_VILLAGE_CHUNK_OFFSET: Vector3 = Vector3(-256.0, 0.0, 0.0)
const ASTOR_PLACE_CHUNK_OFFSET: Vector3 = Vector3(256.0, 0.0, 0.0)

const TIME_OF_DAY_PRESETS: Array[String] = ["noon", "morning", "sunset", "twilight"]
const PIGEON_FLOCK_COUNT: int = 12

const TEXTURE_DIR: String = "res://assets/world/textures/"
const PROP_GLB_DIR: String = "res://assets/world/props/"
const WATER_SHADER_PATH: String = "res://shaders/stylized_caustic_water.gdshader"

# Real Manhattan BIN 1088400 (Washington Square Arch) orientation along Wash Sq North / Fifth Ave
const ARCH_REAL_YAW_RAD: float = -0.5718  # -32.76 degrees

# Muted sunlit NYC architectural fallbacks (strictly OKLCH C <= 0.08, mid-luminance so nothing blows out under ACES)
const STYLE_COLORS: Dictionary = {
	"village_brownstone": Color("#8B6B5C"),
	"limestone_civic": Color("#A9A093"),
	"soho_cast_iron": Color("#757B82"),
	"modern_midrise": Color("#869098"),
	"landmark_override": Color("#B6ADA0"),
}

const STYLE_CORNICE_COLORS: Dictionary = {
	"village_brownstone": Color("#A89584"),
	"limestone_civic": Color("#BDB5A8"),
	"soho_cast_iron": Color("#8D939A"),
	"modern_midrise": Color("#7A848C"),
	"landmark_override": Color("#C2B9AC"),
}

const STYLE_TEXTURE_STEMS: Dictionary = {
	"village_brownstone": "brownstone_facade",
	"soho_cast_iron": "soho_cast_iron_facade",
	"limestone_civic": "limestone_civic_facade",
	"modern_midrise": "modern_midrise_facade",
	"landmark_override": "limestone_civic_facade",
}

const STYLE_TEXTURE_TINTS: Dictionary = {
	"village_brownstone": Color(0.80, 0.77, 0.75),
	"soho_cast_iron": Color(0.72, 0.74, 0.76),
	"limestone_civic": Color(0.70, 0.69, 0.66),
	"modern_midrise": Color(0.74, 0.76, 0.79),
	"landmark_override": Color(0.74, 0.73, 0.70),
}

# Verified 3m-margin building-free & park-free real Manhattan street routes for NYC cabs
const WSP_CAB_ROUTES: Array[Dictionary] = [
	{"name": "WashSqNorth_EB", "a": Vector2(-62.4, -121.1), "b": Vector2(120.9, -3.0), "speed": 7.6, "phase": 0.15, "green": false},
	{"name": "WashSqNorth_WB", "a": Vector2(121.4, -7.4), "b": Vector2(-55.1, -121.2), "speed": 7.2, "phase": 0.58, "green": false},
	{"name": "WashSqSouth_EB", "a": Vector2(-120.7, 17.4), "b": Vector2(40.7, 121.4), "speed": 7.4, "phase": 0.32, "green": false},
	{"name": "WashSqSouth_WB", "a": Vector2(33.5, 121.5), "b": Vector2(-121.2, 21.9), "speed": 6.9, "phase": 0.76, "green": true},
	{"name": "FifthAve_SB", "a": Vector2(72.5, -119.8), "b": Vector2(32.4, -57.6), "speed": 5.8, "phase": 0.25, "green": false},
	{"name": "FifthAve_NB", "a": Vector2(25.7, -62.0), "b": Vector2(63.6, -120.8), "speed": 6.2, "phase": 0.68, "green": false},
]

const SOHO_CAB_ROUTES: Array[Dictionary] = [
	{"name": "Houston_EB", "a": Vector2(-91.7, -116.2), "b": Vector2(121.8, 21.4), "speed": 8.2, "phase": 0.20, "green": false},
	{"name": "Houston_WB", "a": Vector2(120.6, 15.9), "b": Vector2(-89.5, -119.5), "speed": 7.8, "phase": 0.62, "green": false},
	{"name": "WestBroadway_SB", "a": Vector2(-21.9, -121.2), "b": Vector2(-121.5, 33.5), "speed": 7.0, "phase": 0.44, "green": true},
	{"name": "Mercer_NB", "a": Vector2(12.9, -27.4), "b": Vector2(72.5, -119.8), "speed": 6.4, "phase": 0.80, "green": false},
]

const WEST_VILLAGE_CAB_ROUTES: Array[Dictionary] = [
	{"name": "West4th_EB", "a": Vector2(-71.6, -110.4), "b": Vector2(121.7, 14.2), "speed": 7.4, "phase": 0.12, "green": false},
	{"name": "West4th_WB", "a": Vector2(120.5, 8.7), "b": Vector2(-69.4, -113.8), "speed": 7.0, "phase": 0.56, "green": false},
	{"name": "MacDougal_NB", "a": Vector2(-33.1, 121.5), "b": Vector2(96.9, -80.3), "speed": 6.8, "phase": 0.34, "green": true},
	{"name": "SixthAve_NB", "a": Vector2(-121.3, 70.8), "b": Vector2(-35.9, -121.1), "speed": 8.4, "phase": 0.72, "green": false},
	{"name": "Bleecker_EB", "a": Vector2(-97.7, -36.8), "b": Vector2(89.0, 83.5), "speed": 6.5, "phase": 0.48, "green": false},
]

const ASTOR_PLACE_CAB_ROUTES: Array[Dictionary] = [
	{"name": "AstorWaverly_EB", "a": Vector2(-68.3, -108.2), "b": Vector2(118.4, 12.0), "speed": 7.6, "phase": 0.18, "green": false},
	{"name": "AstorWaverly_WB", "a": Vector2(120.8, 1.7), "b": Vector2(-75.9, -109.6), "speed": 7.2, "phase": 0.64, "green": false},
	{"name": "East4th_EB", "a": Vector2(-121.5, 0.2), "b": Vector2(65.1, 120.5), "speed": 7.0, "phase": 0.30, "green": false},
	{"name": "East4th_WB", "a": Vector2(59.6, 121.7), "b": Vector2(-122.0, 4.7), "speed": 6.8, "phase": 0.78, "green": true},
	{"name": "University_NB", "a": Vector2(-121.0, 29.1), "b": Vector2(-24.6, -120.6), "speed": 7.5, "phase": 0.42, "green": false},
	{"name": "Lafayette_NB", "a": Vector2(14.1, 110.7), "b": Vector2(86.8, -20.5), "speed": 7.9, "phase": 0.85, "green": false},
]

# Verified building-clear & park-clear NYC street-life dressing placements per district (local XZ)
const DISTRICT_STREET_DRESSING: Dictionary = {
	"nyc_wash_sq_0_0": [
		{"kind": "subway_entrance", "pos": Vector2(-82.0, 44.0), "yaw_deg": 32.8},
		{"kind": "subway_entrance", "pos": Vector2(78.0, -26.0), "yaw_deg": -147.2},
		{"kind": "cafe_awning_set", "pos": Vector2(-40.0, 78.0), "yaw_deg": -32.8},
		{"kind": "cafe_awning_set", "pos": Vector2(-14.0, 98.0), "yaw_deg": -32.8},
		{"kind": "traffic_signal", "pos": Vector2(46.0, -70.0), "yaw_deg": 32.8},
		{"kind": "traffic_signal", "pos": Vector2(-76.0, 78.0), "yaw_deg": -57.2},
		{"kind": "traffic_signal", "pos": Vector2(82.0, 108.0), "yaw_deg": 122.8},
	],
	"nyc_soho_north_0_1": [
		{"kind": "subway_entrance", "pos": Vector2(100.0, -92.0), "yaw_deg": -57.2},
		{"kind": "cafe_awning_set", "pos": Vector2(64.0, -26.0), "yaw_deg": 122.8},
		{"kind": "cafe_awning_set", "pos": Vector2(-34.0, -92.0), "yaw_deg": -32.8},
		{"kind": "traffic_signal", "pos": Vector2(32.0, -68.0), "yaw_deg": 32.8},
		{"kind": "traffic_signal", "pos": Vector2(-80.0, -112.0), "yaw_deg": -57.2},
		{"kind": "traffic_signal", "pos": Vector2(-98.0, 108.0), "yaw_deg": 32.8},
	],
	"nyc_west_village_-1_0": [
		{"kind": "subway_entrance", "pos": Vector2(60.0, -34.0), "yaw_deg": 32.8},
		{"kind": "cafe_awning_set", "pos": Vector2(30.0, 36.0), "yaw_deg": -32.8},
		{"kind": "cafe_awning_set", "pos": Vector2(64.0, 74.0), "yaw_deg": 147.2},
		{"kind": "cafe_awning_set", "pos": Vector2(-12.0, 92.0), "yaw_deg": -32.8},
		{"kind": "traffic_signal", "pos": Vector2(10.0, -62.0), "yaw_deg": 32.8},
		{"kind": "traffic_signal", "pos": Vector2(86.0, -56.0), "yaw_deg": -57.2},
		{"kind": "traffic_signal", "pos": Vector2(90.0, 90.0), "yaw_deg": 122.8},
	],
	"nyc_astor_place_1_0": [
		{"kind": "subway_entrance", "pos": Vector2(28.0, 0.0), "yaw_deg": -147.2},
		{"kind": "subway_entrance", "pos": Vector2(-8.0, -68.0), "yaw_deg": 32.8},
		{"kind": "cafe_awning_set", "pos": Vector2(-26.0, 18.0), "yaw_deg": 57.2},
		{"kind": "cafe_awning_set", "pos": Vector2(10.0, 86.0), "yaw_deg": -32.8},
		{"kind": "traffic_signal", "pos": Vector2(28.0, -46.0), "yaw_deg": 32.8},
		{"kind": "traffic_signal", "pos": Vector2(-64.0, 40.0), "yaw_deg": -57.2},
		{"kind": "traffic_signal", "pos": Vector2(-72.0, -104.0), "yaw_deg": 122.8},
	],
}

static var _tex_cache: Dictionary = {}  # res_path -> ImageTexture (or null)
static var _mat_cache: Dictionary = {}  # key -> StandardMaterial3D
static var _glb_cache: Dictionary = {}  # res_path -> PackedScene (or null)
static var _window_emission_tex_cache: Dictionary = {}  # style_str -> ImageTexture
static var _water_shader_cache: Shader = null

var chunk_id: String = ""
var district: String = ""
var chunk_stats: Dictionary = {}
var loaded_chunks: Dictionary = {}  # chunk_id -> stats Dictionary
var chunk_roots: Dictionary = {}  # chunk_id -> Node3D
var nav_regions: Dictionary = {}  # chunk_id -> NavigationRegion3D
var world_props: Dictionary = {}  # prop_id -> WorldProp
var tree_sim_nodes: Array[RG.PropNode] = []
var walkable_zone_rects: Array[Rect2] = []
var subchunk_nodes: Dictionary = {}  # "<chunk_id>_<sx>_<sy>" -> MeshInstance3D
var nav_region: NavigationRegion3D = null

var auto_step_traffic: bool = true
var max_loaded_chunks: int = 6
var city_manifest: Dictionary = {}

var _manifest_chunks_by_id: Dictionary = {}  # chunk_id -> manifest entry Dictionary
var _chunk_records: Dictionary = {}  # chunk_id -> per-chunk owned arrays/counters for clean LRU unload
var _chunk_lru_ticks: Dictionary = {}  # chunk_id -> monotonic int access tick
var _lru_counter: int = 0
var _stream_theme: Dictionary = {}
var _stream_include_standpipe: bool = true

var _obstacle_circles: Array[Dictionary] = []  # {"id", "center_xz", "radius_m", "kind"}
var _building_footprints_world: Array[PackedVector2Array] = []
var _collider_convex_count: int = 0
var _collider_concave_count: int = 0
var _collider_box_count: int = 0
var _nav_unique_vertices: int = 0
var _nav_stitched_edges: int = 0
var _nav_total_polygons: int = 0
var _cabs: Array[Dictionary] = []

# Circling Washington Square Pigeons MultiMesh flock
var _pigeon_flock_mmi: MultiMeshInstance3D = null
var _pigeon_flock_params: Array[Dictionary] = []
var _pigeon_time: float = 0.0

# NYC Steaming Cast-Iron Manhole Grates (4 grates + 36 pre-allocated low-poly steam puffs!)
var _manhole_steam_mmi: MultiMeshInstance3D = null
var _manhole_steam_puffs: Array[Dictionary] = []
var _manhole_grate_count: int = 0
var _manhole_steam_time: float = 0.0

# Dynamic Time-of-Day atmosphere & night-glow handles
var _current_time_of_day: String = "noon"
var _tod_lamp_glows: Array[Dictionary] = []  # {"chunk_id", "orb", "mat", "lamp_mats"}
var _tod_subway_glows: Array[Dictionary] = []  # {"chunk_id", "mats", "orbs"}
var _tod_cab_headlights: Array[Dictionary] = []  # {"chunk_id", "cones", "lens_mat"}
var _tod_fountain_water_mat: ShaderMaterial = null
var _tod_fountain_rainbow_mi: MeshInstance3D = null
var _tod_lamp_halo_mat: StandardMaterial3D = null
var _tod_subway_halo_mat: StandardMaterial3D = null
var _tod_headlight_cone_mat: StandardMaterial3D = null
var _tod_headlight_lens_mat: StandardMaterial3D = null


static func clear_asset_caches() -> void:
	_tex_cache.clear()
	_mat_cache.clear()
	_glb_cache.clear()
	_window_emission_tex_cache.clear()
	_water_shader_cache = null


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
	metallic: float = 0.04,
	use_vertex_color: bool = false,
	double_sided: bool = false
) -> StandardMaterial3D:
	if _mat_cache.has(cache_key):
		return _mat_cache[cache_key] as StandardMaterial3D

	var mat := StandardMaterial3D.new()
	mat.metallic = metallic
	mat.uv1_scale = uv_scale
	mat.vertex_color_use_as_albedo = use_vertex_color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED if double_sided else BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	var alb_tex := _load_texture("%s%s_albedo.png" % [TEXTURE_DIR, tex_stem])
	var nrm_tex := _load_texture("%s%s_normal.png" % [TEXTURE_DIR, tex_stem])
	var rgh_tex := _load_texture("%s%s_roughness.png" % [TEXTURE_DIR, tex_stem])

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
		push_warning("NYCChunkLoader: GLTF load failed for %s (err=%d)" % [res_path, err])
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


static func _get_water_shader() -> Shader:
	if _water_shader_cache != null:
		return _water_shader_cache
	if ResourceLoader.exists(WATER_SHADER_PATH):
		_water_shader_cache = ResourceLoader.load(WATER_SHADER_PATH) as Shader
	return _water_shader_cache


func _process(delta: float) -> void:
	if not visible:
		return
	if auto_step_traffic and not _cabs.is_empty():
		step_traffic(delta)


func set_world_active(enabled: bool) -> void:
	## Toggle NYC visibility, ambient traffic stepping, AND all StaticBody3D colliders
	## cleanly so zero NYC physics shapes remain active when warped to Tokyo or London ().
	visible = enabled
	auto_step_traffic = enabled
	set_process(enabled)
	_set_collision_shapes_enabled_recursive(self, enabled)


static func _set_collision_shapes_enabled_recursive(node: Node, enabled: bool) -> void:
	if node is StaticBody3D:
		var sb := node as StaticBody3D
		if not sb.has_meta("_orig_col_layer"):
			sb.set_meta("_orig_col_layer", sb.collision_layer)
		sb.collision_layer = int(sb.get_meta("_orig_col_layer")) if enabled else 0
	elif node is CollisionShape3D:
		(node as CollisionShape3D).disabled = not enabled
	elif node is NavigationRegion3D:
		(node as NavigationRegion3D).enabled = enabled
	for child in node.get_children():
		_set_collision_shapes_enabled_recursive(child, enabled)


func load_city_manifest(manifest_path: String = CITY_MANIFEST_PATH) -> Dictionary:
	## Load scalable multi-city manifest (`scanmon.city_manifest.v1`) declaring chunk grid,
	## world offsets, spawns, and district metadata for any city (e.g. `nyc_manhattan_lower`,
	## future `tokyo_shibuya`, `london_soho`).
	var raw_text := FileAccess.get_file_as_string(manifest_path)
	if raw_text.is_empty():
		push_warning("NYCChunkLoader: Missing city manifest at %s" % manifest_path)
		return {}
	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("NYCChunkLoader: Invalid JSON in city manifest %s" % manifest_path)
		return {}
	city_manifest = parsed as Dictionary
	_manifest_chunks_by_id.clear()
	var chunks_arr: Array = city_manifest.get("chunks", [])
	for item in chunks_arr:
		if typeof(item) == TYPE_DICTIONARY:
			var cid: String = String((item as Dictionary).get("chunk_id", ""))
			if not cid.is_empty():
				_manifest_chunks_by_id[cid] = item
	return city_manifest


func _ensure_manifest_loaded() -> void:
	if _manifest_chunks_by_id.is_empty():
		load_city_manifest(CITY_MANIFEST_PATH)


func get_manifest_districts() -> Array[Dictionary]:
	## Return all districts declared in the active city manifest with live `is_loaded` status.
	_ensure_manifest_loaded()
	var out: Array[Dictionary] = []
	var chunks_arr: Array = city_manifest.get("chunks", [])
	for item in chunks_arr:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = (item as Dictionary).duplicate(true)
		var cid: String = String(entry.get("chunk_id", ""))
		entry["is_loaded"] = loaded_chunks.has(cid)
		out.append(entry)
	return out


func get_district_for_position(world_pos: Vector3) -> Dictionary:
	## Resolve the exact Manhattan/city district (`{chunk_id, district_name, grid_xy, ...}`)
	## containing `world_pos` (falls back to nearest declared district if outside city grid).
	_ensure_manifest_loaded()
	var half_m: float = float(city_manifest.get("chunk_size_m", 256)) * 0.5
	var best_entry: Dictionary = {}
	var best_dist_sq: float = INF
	var px: float = world_pos.x
	var pz: float = world_pos.z

	for item in city_manifest.get("chunks", []):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = item as Dictionary
		var off: Array = d.get("world_offset_xz", [0.0, 0.0])
		var cx: float = float(off[0]) if off.size() >= 1 else 0.0
		var cz: float = float(off[1]) if off.size() >= 2 else 0.0
		if absf(px - cx) <= half_m and absf(pz - cz) <= half_m:
			return _format_district_info(d)
		var dsq: float = (px - cx) * (px - cx) + (pz - cz) * (pz - cz)
		if dsq < best_dist_sq:
			best_dist_sq = dsq
			best_entry = d

	if not best_entry.is_empty():
		return _format_district_info(best_entry)
	return {
		"chunk_id": chunk_id if not chunk_id.is_empty() else "nyc_wash_sq_0_0",
		"district": district if not district.is_empty() else "washington_square_village",
		"district_name": "Washington Square Park",
		"grid_xy": [0, 0],
		"world_offset_xz": [0.0, 0.0],
		"spawn_xz": [8.5, -9.0],
		"theme_accent_hex": "#E47C5B",
		"is_loaded": loaded_chunks.has("nyc_wash_sq_0_0"),
	}


func _format_district_info(entry: Dictionary) -> Dictionary:
	var cid: String = String(entry.get("chunk_id", ""))
	return {
		"chunk_id": cid,
		"district": String(entry.get("district", "")),
		"district_name": String(entry.get("district_name", cid)),
		"grid_xy": (entry.get("grid_xy", [0, 0]) as Array).duplicate(),
		"world_offset_xz": (entry.get("world_offset_xz", [0.0, 0.0]) as Array).duplicate(),
		"spawn_xz": (entry.get("spawn_xz", [0.0, 0.0]) as Array).duplicate(),
		"theme_accent_hex": String(entry.get("theme_accent_hex", "#E47C5B")),
		"is_loaded": loaded_chunks.has(cid),
	}


func load_pilot_manhattan(
	theme: Dictionary = {},
	include_plaza_standpipe_hydrant: bool = true
) -> Dictionary:
	## Backward-compatible 2-chunk pilot loader: loads `city_manifest.v1.json` and mounts
	## Washington Square Park `(0, 0)` + Northern SoHo `(0, 1)` seamlessly.
	_stream_theme = theme
	_stream_include_standpipe = include_plaza_standpipe_hydrant
	_ensure_manifest_loaded()
	var wsp := load_chunk(CHUNK_WASH_SQ_PATH, Vector3.ZERO, theme, include_plaza_standpipe_hydrant)
	var soho := load_chunk(CHUNK_SOHO_PATH, SOHO_CHUNK_OFFSET, theme, false)
	_ensure_nyc_horizon_ring(260.0)
	return {
		"chunks_loaded": loaded_chunks.size(),
		"nyc_wash_sq_0_0": wsp,
		"nyc_soho_north_0_1": soho,
		"total_buildings": int(wsp.get("buildings_count", 0)) + int(soho.get("buildings_count", 0)),
		"total_interactive_props": world_props.size(),
		"total_trees": tree_sim_nodes.size(),
		"active_cabs": _cabs.size(),
		"active_pigeons": get_active_pigeon_count(),
		"walkable_collider_overlaps": count_walkable_collider_overlaps(),
	}


func load_manhattan_4_districts(
	theme: Dictionary = {},
	include_plaza_standpipe_hydrant: bool = true
) -> Dictionary:
	## Load ALL 4 Pure-NYC Open Data districts via `city_manifest.v1.json`:
	##   ( 0, 0) Washington Square Park
	##   ( 0, 1) Northern SoHo
	##   (-1, 0) West Village / Bleecker St
	##   (+1, 0) Astor Place / Cooper Sq (Alamo Cube Plaza)
	_stream_theme = theme
	_stream_include_standpipe = include_plaza_standpipe_hydrant
	load_city_manifest(CITY_MANIFEST_PATH)

	var total_bldgs: int = 0
	var total_hydrants: int = 0
	var per_chunk: Dictionary = {}
	var manifest_chunks: Array = city_manifest.get("chunks", [])
	if manifest_chunks.is_empty():
		var fallback_specs: Array[Dictionary] = [
			{"chunk_id": "nyc_wash_sq_0_0", "file_path": CHUNK_WASH_SQ_PATH, "world_offset_xz": [0.0, 0.0]},
			{"chunk_id": "nyc_soho_north_0_1", "file_path": CHUNK_SOHO_PATH, "world_offset_xz": [0.0, 256.0]},
			{"chunk_id": "nyc_west_village_-1_0", "file_path": CHUNK_WEST_VILLAGE_PATH, "world_offset_xz": [-256.0, 0.0]},
			{"chunk_id": "nyc_astor_place_1_0", "file_path": CHUNK_ASTOR_PLACE_PATH, "world_offset_xz": [256.0, 0.0]},
		]
		manifest_chunks = fallback_specs

	for item in manifest_chunks:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = item as Dictionary
		var cid: String = String(entry.get("chunk_id", ""))
		var fpath: String = String(entry.get("file_path", ""))
		var off: Array = entry.get("world_offset_xz", [0.0, 0.0])
		var offset_v := Vector3(float(off[0]), 0.0, float(off[1]))
		var use_standpipe: bool = include_plaza_standpipe_hydrant and (cid == "nyc_wash_sq_0_0")
		var st := load_chunk(fpath, offset_v, theme, use_standpipe)
		per_chunk[cid] = st
		total_bldgs += int(st.get("buildings_count", 0))
		total_hydrants += int(st.get("dep_hydrants_count", 0))

	_ensure_nyc_horizon_ring(310.0)

	var out: Dictionary = {
		"city_id": String(city_manifest.get("city_id", "nyc_manhattan_lower")),
		"chunks_loaded": loaded_chunks.size(),
		"total_buildings": total_bldgs,
		"total_dep_hydrants": total_hydrants,
		"total_trees": tree_sim_nodes.size(),
		"total_interactive_props": world_props.size(),
		"active_cabs": _cabs.size(),
		"active_pigeons": get_active_pigeon_count(),
		"walkable_collider_overlaps": count_walkable_collider_overlaps(),
	}
	for cid in per_chunk.keys():
		out[cid] = per_chunk[cid]
	return out


func update_streaming_focus(world_pos: Vector3, load_radius_m: float = 360.0) -> Dictionary:
	## True radius-based LRU chunk streamer: loads chunks within `load_radius_m`, unloads
	## distant chunks beyond `load_radius_m + 140 m` (hysteresis), and enforces `max_loaded_chunks`
	## LRU cap so even a 100-chunk city remains strictly bounded in mobile RAM.
	_ensure_manifest_loaded()
	var focus_xz := Vector2(world_pos.x, world_pos.z)
	var unload_radius_m: float = load_radius_m + 140.0
	var loaded_now: Array[String] = []
	var unloaded_now: Array[String] = []

	# 1. Measure distances to all manifest chunks
	var candidates: Array[Dictionary] = []
	var dist_by_id: Dictionary = {}
	for item in city_manifest.get("chunks", []):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = item as Dictionary
		var cid: String = String(entry.get("chunk_id", ""))
		var off: Array = entry.get("world_offset_xz", [0.0, 0.0])
		var center_xz := Vector2(float(off[0]), float(off[1]))
		var dist_m: float = focus_xz.distance_to(center_xz)
		dist_by_id[cid] = dist_m
		candidates.append({"cid": cid, "dist": dist_m, "entry": entry})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"])
	)

	# 2. Load nearby chunks within load_radius_m (nearest-first, bounded by hard mobile RAM cap!)
	var cap: int = maxi(1, max_loaded_chunks)
	var protected_ids: Dictionary = {}
	for c in candidates:
		if protected_ids.size() >= cap:
			break
		var cid: String = String(c["cid"])
		var dist_m: float = float(c["dist"])
		if dist_m <= load_radius_m:
			protected_ids[cid] = true
			if loaded_chunks.has(cid):
				_touch_chunk_lru(cid)
			else:
				var entry: Dictionary = c["entry"]
				var off: Array = entry.get("world_offset_xz", [0.0, 0.0])
				var offset_v := Vector3(float(off[0]), 0.0, float(off[1]))
				var fpath: String = String(entry.get("file_path", ""))
				var use_standpipe: bool = _stream_include_standpipe and (cid == "nyc_wash_sq_0_0")
				var res := load_chunk(fpath, offset_v, _stream_theme, use_standpipe)
				if not res.is_empty():
					loaded_now.append(cid)

	# 3. Unload chunks beyond hysteresis radius (load_radius_m + 140 m)
	var loaded_keys: Array = loaded_chunks.keys()
	for cid_v in loaded_keys:
		var cid: String = String(cid_v)
		if protected_ids.has(cid):
			continue
		var dist_m: float = float(dist_by_id.get(cid, INF))
		if dist_m > unload_radius_m:
			if unload_chunk(cid):
				unloaded_now.append(cid)

	# 4. Enforce hard mobile RAM LRU cap (`max_loaded_chunks`)
	while loaded_chunks.size() > cap:
		var evict_id: String = ""
		var oldest_lru: int = 2147483647
		var farthest_d: float = -1.0
		for cid_v in loaded_chunks.keys():
			var cid: String = String(cid_v)
			if protected_ids.has(cid):
				continue
			var lru_t: int = int(_chunk_lru_ticks.get(cid, 0))
			var d_m: float = float(dist_by_id.get(cid, 0.0))
			if lru_t < oldest_lru or (lru_t == oldest_lru and d_m > farthest_d):
				oldest_lru = lru_t
				farthest_d = d_m
				evict_id = cid
		if evict_id.is_empty():
			break
		if unload_chunk(evict_id):
			unloaded_now.append(evict_id)
		else:
			break

	var active_ids: Array[String] = []
	for k in loaded_chunks.keys():
		active_ids.append(String(k))
	active_ids.sort()

	return {
		"focus_xz": [focus_xz.x, focus_xz.y],
		"load_radius_m": load_radius_m,
		"unload_radius_m": unload_radius_m,
		"max_loaded_chunks": cap,
		"loaded_now": loaded_now,
		"unloaded_now": unloaded_now,
		"active_chunks": active_ids,
		"loaded_count": active_ids.size(),
		"current_district": get_district_for_position(world_pos),
	}


func unload_chunk(target_chunk_id: String) -> bool:
	## Cleanly unload a previously loaded chunk, freeing all scene nodes, colliders,
	## props, navigation regions, cabs, and ToD handles with zero memory leaks.
	if not loaded_chunks.has(target_chunk_id):
		return false

	# 1. Free chunk root Node3D synchronously (zero orphan nodes in both live & headless!)
	if chunk_roots.has(target_chunk_id):
		var root_n: Node3D = chunk_roots[target_chunk_id]
		chunk_roots.erase(target_chunk_id)
		if is_instance_valid(root_n):
			if root_n.get_parent() != null:
				root_n.get_parent().remove_child(root_n)
			root_n.free()

	# 2. Remove chunk-owned lookup entries
	var rec: Dictionary = _chunk_records.get(target_chunk_id, {})
	for pid in rec.get("prop_ids", []):
		world_props.erase(String(pid))
	for sc_k in rec.get("subchunk_keys", []):
		subchunk_nodes.erase(String(sc_k))

	if target_chunk_id == "nyc_wash_sq_0_0":
		_pigeon_flock_mmi = null
		_pigeon_flock_params.clear()
		_manhole_steam_mmi = null
		_manhole_steam_puffs.clear()
		_manhole_grate_count = 0
		_tod_fountain_water_mat = null

	nav_regions.erase(target_chunk_id)
	loaded_chunks.erase(target_chunk_id)
	_chunk_lru_ticks.erase(target_chunk_id)
	_chunk_records.erase(target_chunk_id)

	# 3. Filter active cabs & ToD glow arrays cleanly
	var kept_cabs: Array[Dictionary] = []
	for cab in _cabs:
		if String(cab.get("chunk_id", "")) != target_chunk_id and is_instance_valid(cab.get("node", null)):
			kept_cabs.append(cab)
	_cabs = kept_cabs

	var kept_lamps: Array[Dictionary] = []
	for lg in _tod_lamp_glows:
		if String(lg.get("chunk_id", "")) != target_chunk_id:
			kept_lamps.append(lg)
	_tod_lamp_glows = kept_lamps

	var kept_subways: Array[Dictionary] = []
	for sg in _tod_subway_glows:
		if String(sg.get("chunk_id", "")) != target_chunk_id:
			kept_subways.append(sg)
	_tod_subway_glows = kept_subways

	var kept_hl: Array[Dictionary] = []
	for hl in _tod_cab_headlights:
		if String(hl.get("chunk_id", "")) != target_chunk_id:
			kept_hl.append(hl)
	_tod_cab_headlights = kept_hl

	# 4. Rebuild unified spatial aggregates & counters from remaining loaded chunks
	_rebuild_chunk_aggregates()
	return true


func _touch_chunk_lru(cid: String) -> void:
	_lru_counter += 1
	_chunk_lru_ticks[cid] = _lru_counter


func _rebuild_chunk_aggregates() -> void:
	tree_sim_nodes.clear()
	walkable_zone_rects.clear()
	_obstacle_circles.clear()
	_building_footprints_world.clear()
	_collider_convex_count = 0
	_collider_concave_count = 0
	_collider_box_count = 0
	_nav_unique_vertices = 0
	_nav_stitched_edges = 0
	_nav_total_polygons = 0

	for cid in _chunk_records.keys():
		var rec: Dictionary = _chunk_records[cid]
		for tn in rec.get("tree_sim_nodes", []):
			tree_sim_nodes.append(tn)
		for wr in rec.get("walkable_zone_rects", []):
			walkable_zone_rects.append(wr)
		for obs in rec.get("obstacle_circles", []):
			_obstacle_circles.append(obs)
		for fp in rec.get("building_footprints", []):
			_building_footprints_world.append(fp)
		_collider_convex_count += int(rec.get("collider_convex", 0))
		_collider_concave_count += int(rec.get("collider_concave", 0))
		_collider_box_count += int(rec.get("collider_box", 0))
		_nav_unique_vertices += int(rec.get("nav_unique_vertices", 0))
		_nav_stitched_edges += int(rec.get("nav_stitched_edges", 0))
		_nav_total_polygons += int(rec.get("nav_polygons", 0))

	if nav_regions.has("nyc_wash_sq_0_0"):
		nav_region = nav_regions["nyc_wash_sq_0_0"]
	elif not nav_regions.is_empty():
		nav_region = nav_regions.values()[0]
	else:
		nav_region = null


func load_chunk(
	chunk_path: String = CHUNK_WASH_SQ_PATH,
	chunk_offset: Vector3 = Vector3.ZERO,
	theme: Dictionary = {},
	include_plaza_standpipe_hydrant: bool = true
) -> Dictionary:
	var raw_text := FileAccess.get_file_as_string(chunk_path)
	if raw_text.is_empty():
		push_error("NYCChunkLoader: Failed to read chunk JSON at %s" % chunk_path)
		return {}
	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("NYCChunkLoader: Invalid JSON dictionary in %s" % chunk_path)
		return {}
	var data: Dictionary = parsed

	var this_chunk_id: String = String(data.get("chunk_id", "nyc_chunk"))
	# Idempotent guard: if chunk is already mounted, refresh LRU and return its stats!
	if loaded_chunks.has(this_chunk_id):
		_touch_chunk_lru(this_chunk_id)
		return loaded_chunks[this_chunk_id]

	var this_district: String = String(data.get("district", "manhattan"))
	if chunk_id.is_empty() or this_chunk_id == "nyc_wash_sq_0_0":
		chunk_id = this_chunk_id
		district = this_district

	var chunk_size_m: float = float(data.get("chunk_size_m", 256))
	var palette: Dictionary = theme.get("palette", {})
	var foliage_col := Color(String(palette.get("world_foliage_hex", "#58744F")))
	var offset_xz := Vector2(chunk_offset.x, chunk_offset.z)

	# Snapshot flat-array offsets so `unload_chunk()` can tear down this chunk cleanly
	var obs_start: int = _obstacle_circles.size()
	var fp_start: int = _building_footprints_world.size()
	var tree_start: int = tree_sim_nodes.size()
	var wz_start: int = walkable_zone_rects.size()
	var props_before: Dictionary = {}
	for k in world_props.keys():
		props_before[k] = true
	var subchunks_before: Dictionary = {}
	for k in subchunk_nodes.keys():
		subchunks_before[k] = true
	var conv_before: int = _collider_convex_count
	var conc_before: int = _collider_concave_count
	var box_before: int = _collider_box_count

	var chunk_root := Node3D.new()
	chunk_root.name = "Chunk_%s" % this_chunk_id
	chunk_root.position = chunk_offset
	add_child(chunk_root)
	chunk_roots[this_chunk_id] = chunk_root

	var zones_arr: Array = data.get("walkable_zones", [])
	var parks_arr: Array = data.get("parks", [])
	var buildings: Array = data.get("buildings", [])

	# 1. Ground asphalt, true rotated Manhattan sidewalks, crosswalks, park lawns, & Landmark Plazas
	_build_ground_and_parks(
		chunk_root,
		this_chunk_id,
		chunk_size_m,
		parks_arr,
		buildings,
		foliage_col,
		offset_xz
	)

	# 2. Buildings grouped strictly into 64 m x 64 m multi-surface PBR sub-chunks + exact rotated colliders (P1-1 / P1-2)
	var subchunk_count: int = _build_building_subchunks(chunk_root, this_chunk_id, buildings, offset_xz)

	# 3. Props: real branching leafy street trees via MultiMesh, real sculpted `.glb` interactive props (incl. Alamo Cube!)
	var props_arr: Array = data.get("props", [])
	var prop_counts: Dictionary = _build_props(chunk_root, this_chunk_id, props_arr, foliage_col, chunk_offset)

	# Optional immediate plaza standpipe hydrant next to cast_iron_lamp_02 for 3-second combat loop
	# (kept clearly tagged is_chunk_source=false so real NYC Open Data counts remain exact!)
	if include_plaza_standpipe_hydrant and this_chunk_id == "nyc_wash_sq_0_0":
		var demo_h := WorldPropCls.new()
		demo_h.configure(
			"wsp_plaza_standpipe_hydrant",
			"dep_hydrant",
			Vector2(15.2, -12.8),
			0.35,
			0.85,
			RG.MAT_PRESSURIZED_WATER | RG.MAT_FERROUS,
			"NORMAL",
			0,
			false,
			offset_xz
		)
		chunk_root.add_child(demo_h)
		world_props[demo_h.prop_id] = demo_h
		_obstacle_circles.append({
			"id": demo_h.prop_id,
			"center_xz": Vector2(15.2, -12.8) + offset_xz,
			"radius_m": 0.7,
			"kind": "dep_hydrant",
		})

	# 3B. Sculpted Manhattan street-life dressing (subway entrances, Village cafe awnings, NYC traffic signals)
	var extra_props_count: int = _build_street_life_dressing(chunk_root, this_chunk_id, offset_xz)

	# 3C. Circling Manhattan Pigeons & Steaming Cast-Iron NYC Manhole Grates (100% ArrayMesh/MultiMesh!)
	var pigeons_spawned: int = 0
	if this_chunk_id == "nyc_wash_sq_0_0":
		pigeons_spawned = _build_washington_square_pigeons(chunk_root)
		_build_nyc_steaming_manholes(chunk_root)

	# 4. Iconic NYC Yellow & Boro-Green Cabs cruising strictly on verified clear Manhattan streets
	var cabs_spawned: int = _build_nyc_cabs(chunk_root, this_chunk_id)

	# 5. True stitched shared-vertex NavigationRegion3D strictly from walkable_zones (P1-2)
	var nav_info: Dictionary = _build_walkable_navigation(chunk_root, this_chunk_id, zones_arr, offset_xz)

	# Record exact per-chunk ownership for leak-free LRU unloading
	var owned_props: Array[String] = []
	for k in world_props.keys():
		if not props_before.has(k):
			owned_props.append(String(k))
	var owned_subchunks: Array[String] = []
	for k in subchunk_nodes.keys():
		if not subchunks_before.has(k):
			owned_subchunks.append(String(k))

	_chunk_records[this_chunk_id] = {
		"prop_ids": owned_props,
		"subchunk_keys": owned_subchunks,
		"obstacle_circles": _obstacle_circles.slice(obs_start),
		"building_footprints": _building_footprints_world.slice(fp_start),
		"tree_sim_nodes": tree_sim_nodes.slice(tree_start),
		"walkable_zone_rects": walkable_zone_rects.slice(wz_start),
		"collider_convex": _collider_convex_count - conv_before,
		"collider_concave": _collider_concave_count - conc_before,
		"collider_box": _collider_box_count - box_before,
		"nav_unique_vertices": int(nav_info.get("unique_vertices", 0)),
		"nav_stitched_edges": int(nav_info.get("stitched_edges", 0)),
		"nav_polygons": int(nav_info.get("polygons", 0)),
	}
	_touch_chunk_lru(this_chunk_id)

	# Keep facade windows, streetlamps, subway globes & cab headlights synchronized with active Time-of-Day
	_sync_tod_materials_to_state()

	var this_stats: Dictionary = {
		"chunk_id": this_chunk_id,
		"district": this_district,
		"chunk_offset": [chunk_offset.x, chunk_offset.y, chunk_offset.z],
		"license_mode": String(data.get("provenance", {}).get("license_mode", "")),
		"chunk_size_m": int(chunk_size_m),
		"visual_subchunk_size_m": int(data.get("visual_subchunk_size_m", 64)),
		"buildings_count": buildings.size(),
		"subchunk_meshes_count": subchunk_count,
		"dep_hydrants_count": int(prop_counts.get("dep_hydrant", 0)),
		"street_trees_count": int(prop_counts.get("street_tree", 0)),
		"interactive_props_count": world_props.size(),
		"street_life_props_count": extra_props_count,
		"pigeons_spawned": pigeons_spawned,
		"walkable_zones_count": zones_arr.size(),
		"nav_polygons_built": int(nav_info.get("polygons", 0)),
		"nav_unique_vertices": int(nav_info.get("unique_vertices", 0)),
		"nav_stitched_edges": int(nav_info.get("stitched_edges", 0)),
		"cabs_spawned": cabs_spawned,
	}
	loaded_chunks[this_chunk_id] = this_stats
	chunk_stats = this_stats
	return this_stats


func step_traffic(delta: float) -> void:
	for cab in _cabs:
		var node: Node3D = cab["node"]
		if not is_instance_valid(node):
			continue
		var a: Vector2 = cab["a"]
		var b: Vector2 = cab["b"]
		var dist_len: float = maxf(float(cab["length"]), 1.0)
		var spd: float = float(cab["speed"])
		var t: float = fmod(float(cab["t"]) + (spd * delta) / dist_len, 1.0)
		cab["t"] = t
		var p: Vector2 = a.lerp(b, t)
		node.position = Vector3(p.x, 0.0, p.y)
		# Gentle suspension pitch sway while cruising Manhattan asphalt
		var visual: Node3D = cab.get("visual", null)
		if visual != null and is_instance_valid(visual):
			visual.position.y = float(cab["base_y"]) + sin(t * dist_len * 0.75) * 0.012


func get_active_cab_count() -> int:
	return _cabs.size()


func get_all_sim_props() -> Array[RG.PropNode]:
	var out: Array[RG.PropNode] = []
	for pid in world_props.keys():
		var wp: WorldPropCls = world_props[pid]
		if wp.sim_node != null:
			out.append(wp.sim_node.clone())
	for tn in tree_sim_nodes:
		out.append(tn.clone())
	return out


func get_obstacle_circles() -> Array[Dictionary]:
	return _obstacle_circles.duplicate(true)


func get_building_footprints_world() -> Array[PackedVector2Array]:
	return _building_footprints_world.duplicate()


func is_point_walkable(pos_xz: Vector2) -> bool:
	var inside_zone := false
	for r in walkable_zone_rects:
		if r.has_point(pos_xz):
			inside_zone = true
			break
	if not inside_zone:
		return false
	for obs in _obstacle_circles:
		var c: Vector2 = obs["center_xz"]
		var rad: float = float(obs["radius_m"])
		if pos_xz.distance_squared_to(c) < rad * rad:
			return false
	for ring in _building_footprints_world:
		if Geometry2D.is_point_in_polygon(pos_xz, ring):
			return false
	return true


func count_walkable_collider_overlaps() -> int:
	## Verification helper (P1-2): proves exact rotated building colliders cause 0 blocked sidewalks!
	## Counts any walkable zone whose interior overlaps a compiled building footprint OR any legacy AABB BoxShape3D.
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


func get_nav_stitch_stats() -> Dictionary:
	return {
		"chunks_loaded": loaded_chunks.size(),
		"unique_vertices": _nav_unique_vertices,
		"stitched_shared_edges": _nav_stitched_edges,
		"polygon_count": _nav_total_polygons,
	}


func spawn_puddle_prop(puddle_node: RG.PropNode) -> WorldPropCls:
	if world_props.has(puddle_node.id):
		var existing: WorldPropCls = world_props[puddle_node.id]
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
	add_child(wp)
	world_props[puddle_node.id] = wp
	return wp


# ---------------------------------------------------------------------------
# 1. Ground Asphalt, Sidewalks, Crosswalks, Parks & Washington Square Fountain
# ---------------------------------------------------------------------------

func _build_ground_and_parks(
	parent: Node3D,
	this_chunk_id: String,
	chunk_size_m: float,
	parks: Array,
	buildings: Array,
	foliage_col: Color,
	offset_xz: Vector2
) -> void:
	# 1A. Real PBR Manhattan Asphalt Street Plane (rich deep charcoal-slate, never washed out under ACES)
	var ground_mi := MeshInstance3D.new()
	ground_mi.name = "StreetGroundPlane"
	var pmesh := PlaneMesh.new()
	pmesh.size = Vector2(chunk_size_m, chunk_size_m)
	ground_mi.mesh = pmesh
	var asphalt_mat := _load_pbr_material(
		"nyc_asphalt",
		"nyc_asphalt",
		Color("#444952"),
		0.90,
		Color(0.56, 0.58, 0.62),
		Vector3(chunk_size_m / 6.5, chunk_size_m / 6.5, 1.0),
		0.85,
		0.02
	)
	ground_mi.material_override = asphalt_mat
	parent.add_child(ground_mi)

	var ground_sb := StaticBody3D.new()
	ground_sb.name = "GroundCollider"
	ground_sb.collision_layer = 1
	ground_sb.collision_mask = 0
	var gcs := CollisionShape3D.new()
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(chunk_size_m, 0.5, chunk_size_m)
	gcs.shape = gbox
	gcs.position = Vector3(0.0, -0.25, 0.0)
	ground_sb.add_child(gcs)
	parent.add_child(ground_sb)

	# 1B. True Rotated Manhattan Sidewalk Aprons (hugging exact building facades!) + Crisp Crosswalks
	_build_sidewalks_and_crosswalks(parent, this_chunk_id, buildings)

	# 1C. Real NYC Park Lawns with world-space UVs & PBR Grass + Granite Perimeter Curb
	if not parks.is_empty():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var curb_st := SurfaceTool.new()
		curb_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_lawn := false
		var has_curb := false

		for park in parks:
			var poly_raw: Array = park.get("polygon_xz", [])
			if poly_raw.size() < 3:
				continue
			var pts2d := PackedVector2Array()
			for pt in poly_raw:
				pts2d.append(Vector2(float(pt[0]), float(pt[1])))
			var indices := Geometry2D.triangulate_polygon(pts2d)
			var tri_i: int = 0
			while tri_i + 2 < indices.size():
				var a := pts2d[indices[tri_i]]
				var b := pts2d[indices[tri_i + 1]]
				var c := pts2d[indices[tri_i + 2]]
				_emit_tri_uv(
					st,
					Vector3(a.x, 0.026, a.y),
					Vector3(b.x, 0.026, b.y),
					Vector3(c.x, 0.026, c.y),
					Vector2(a.x / 5.5, a.y / 5.5),
					Vector2(b.x / 5.5, b.y / 5.5),
					Vector2(c.x / 5.5, c.y / 5.5),
					Vector3.UP,
					Color.WHITE
				)
				has_lawn = true
				tri_i += 3

			# Low granite curb edging along real NYC park boundaries
			var s_area: float = _polygon_signed_area_2d(pts2d)
			var n: int = pts2d.size()
			var curb_dist: float = 0.0
			for i in range(n):
				var p0 := pts2d[i]
				var p1 := pts2d[(i + 1) % n]
				# Skip edges sitting directly on chunk clip borders (+/-128)
				if (absf(p0.x) > 127.5 and absf(p1.x) > 127.5) or (absf(p0.y) > 127.5 and absf(p1.y) > 127.5):
					continue
				var edge := p1 - p0
				var elen: float = edge.length()
				if elen < 0.5:
					continue
				var out_n2 := _outward_normal_2d(edge, s_area)
				var cw: float = 0.42
				var ch: float = 0.14
				var q0 := p0
				var q1 := p1
				var q2 := p1 + out_n2 * cw
				var q3 := p0 + out_n2 * cw
				_emit_quad_uv(
					curb_st,
					Vector3(q0.x, ch, q0.y),
					Vector3(q1.x, ch, q1.y),
					Vector3(q2.x, ch, q2.y),
					Vector3(q3.x, ch, q3.y),
					Vector2(curb_dist / 3.0, 0.0),
					Vector2((curb_dist + elen) / 3.0, 0.0),
					Vector2((curb_dist + elen) / 3.0, 0.25),
					Vector2(curb_dist / 3.0, 0.25),
					Vector3.UP,
					Color.WHITE
				)
				_emit_quad_uv(
					curb_st,
					Vector3(q3.x, 0.0, q3.y),
					Vector3(q2.x, 0.0, q2.y),
					Vector3(q2.x, ch, q2.y),
					Vector3(q3.x, ch, q3.y),
					Vector2(curb_dist / 3.0, 0.25),
					Vector2((curb_dist + elen) / 3.0, 0.25),
					Vector2((curb_dist + elen) / 3.0, 0.0),
					Vector2(curb_dist / 3.0, 0.0),
					Vector3(out_n2.x, 0.0, out_n2.y),
					Color.WHITE
				)
				curb_dist += elen
				has_curb = true

		if has_lawn:
			st.generate_tangents()
			var park_mi := MeshInstance3D.new()
			park_mi.name = "ParkLawnMesh"
			park_mi.mesh = st.commit()
			# Phase 2 Warm sunlit meadow grass base (eliminates dull grey-green turf!)
			var grass_mat := _load_pbr_material(
				"park_grass",
				"park_grass",
				Color("#529E44"),
				0.90,
				Color(0.68, 0.86, 0.56),
				Vector3.ONE,
				0.78,
				0.0
			)
			park_mi.material_override = grass_mat
			parent.add_child(park_mi)

		if has_curb:
			curb_st.generate_tangents()
			var curb_mi := MeshInstance3D.new()
			curb_mi.name = "ParkGraniteCurb"
			curb_mi.mesh = curb_st.commit()
			curb_mi.material_override = _load_pbr_material(
				"sidewalk_concrete",
				"sidewalk_concrete",
				Color("#847E74"),
				0.88,
				Color(0.64, 0.62, 0.59),
				Vector3.ONE,
				0.75,
				0.02
			)
			parent.add_child(curb_mi)

	# 1D. Landmark Plazas strictly gated by district chunk ID (P1-2!)
	if this_chunk_id == "nyc_wash_sq_0_0":
		_build_washington_square_plaza_and_fountain(parent, offset_xz)
	elif this_chunk_id == "nyc_astor_place_1_0":
		_build_astor_place_plaza(parent)


func _build_sidewalks_and_crosswalks(
	parent: Node3D,
	this_chunk_id: String,
	buildings: Array
) -> void:
	# Build true rotated Manhattan sidewalk aprons aligned seamlessly to each building's real
	# diagonal street frontage (3.2m sidewalk width + crisp granite curb drop, ZERO stair-stepping!)
	var sw_st := SurfaceTool.new()
	sw_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_sw := false
	var sw_width: float = 3.2
	var sw_h: float = 0.095

	for b in buildings:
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

		# Compute outward edge normals & mitered outer sidewalk perimeter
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
				miter_vec = m * (sw_width * clampf(1.0 / denom, 1.0, 1.55))
			outer[i] = pts[i] + miter_vec

		for i in range(n):
			var p0 := pts[i]
			var p1 := pts[(i + 1) % n]
			# Skip building cut edges on chunk clip borders (+/-128)
			if (absf(p0.x) > 127.6 and absf(p1.x) > 127.6) or (absf(p0.y) > 127.6 and absf(p1.y) > 127.6):
				continue
			if p0.distance_squared_to(p1) < 0.09:
				continue
			var o0 := outer[i]
			var o1 := outer[(i + 1) % n]
			var en: Vector2 = edge_nrms[i]
			# Top granite sidewalk deck
			_emit_quad_uv(
				sw_st,
				Vector3(p0.x, sw_h, p0.y),
				Vector3(p1.x, sw_h, p1.y),
				Vector3(o1.x, sw_h, o1.y),
				Vector3(o0.x, sw_h, o0.y),
				Vector2(p0.x / 5.5, p0.y / 5.5),
				Vector2(p1.x / 5.5, p1.y / 5.5),
				Vector2(o1.x / 5.5, o1.y / 5.5),
				Vector2(o0.x / 5.5, o0.y / 5.5),
				Vector3.UP,
				Color.WHITE
			)
			# Crisp outer curb drop down to Manhattan asphalt
			_emit_quad_uv(
				sw_st,
				Vector3(o0.x, 0.0, o0.y),
				Vector3(o1.x, 0.0, o1.y),
				Vector3(o1.x, sw_h, o1.y),
				Vector3(o0.x, sw_h, o0.y),
				Vector2(0.0, 0.25), Vector2(1.0, 0.25), Vector2(1.0, 0.0), Vector2(0.0, 0.0),
				Vector3(en.x, 0.0, en.y),
				Color.WHITE
			)
			has_sw = true

	if has_sw:
		sw_st.generate_tangents()
		var sw_mi := MeshInstance3D.new()
		sw_mi.name = "SidewalkApronsMesh"
		sw_mi.mesh = sw_st.commit()
		sw_mi.material_override = _load_pbr_material(
			"sidewalk_concrete",
			"sidewalk_concrete",
			Color("#847E74"),
			0.88,
			Color(0.64, 0.62, 0.59),
			Vector3.ONE,
			0.75,
			0.02
		)
		parent.add_child(sw_mi)

	# Crisp NYC painted zebra crosswalk stripes + subtle road lane markings along verified streets
	var mark_st := SurfaceTool.new()
	mark_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_marks := false
	var routes: Array[Dictionary] = _get_cab_routes_for_chunk(this_chunk_id)
	var white_paint := Color("#C5C1B9")  # Sunlit weathered NYC road paint (not clipped pure white)
	var yellow_paint := Color("#B89543")  # Classic muted NYC double-yellow centerline

	for r_idx in range(routes.size()):
		var rt: Dictionary = routes[r_idx]
		var pa: Vector2 = rt["a"]
		var pb: Vector2 = rt["b"]
		var dir: Vector2 = (pb - pa).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var rlen: float = pa.distance_to(pb)

		# Subtle dashed lane marking along street corridor
		var s: float = 10.0
		while s + 3.2 < rlen - 10.0:
			var c0: Vector2 = pa + dir * s + perp * 1.9
			var c1: Vector2 = pa + dir * (s + 3.2) + perp * 1.9
			var hw: float = 0.11
			var col_lane: Color = yellow_paint if (r_idx % 2 == 0) else white_paint
			_emit_quad_uv(
				mark_st,
				Vector3(c0.x - perp.x * hw, 0.015, c0.y - perp.y * hw),
				Vector3(c1.x - perp.x * hw, 0.015, c1.y - perp.y * hw),
				Vector3(c1.x + perp.x * hw, 0.015, c1.y + perp.y * hw),
				Vector3(c0.x + perp.x * hw, 0.015, c0.y + perp.y * hw),
				Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
				Vector3.UP,
				col_lane
			)
			has_marks = true
			s += 9.5

		# Crisp NYC zebra crosswalk bars at strategic crossing intervals along street
		if r_idx % 2 == 0 and rlen > 70.0:
			for frac in [0.22, 0.50, 0.78]:
				var cx_center: Vector2 = pa.lerp(pb, frac)
				for bar_i in range(-3, 4):
					var b_mid: Vector2 = cx_center + perp * (float(bar_i) * 1.15)
					var b0: Vector2 = b_mid - dir * 1.55
					var b1: Vector2 = b_mid + dir * 1.55
					var bh: float = 0.30
					_emit_quad_uv(
						mark_st,
						Vector3(b0.x - perp.x * bh, 0.016, b0.y - perp.y * bh),
						Vector3(b1.x - perp.x * bh, 0.016, b1.y - perp.y * bh),
						Vector3(b1.x + perp.x * bh, 0.016, b1.y + perp.y * bh),
						Vector3(b0.x + perp.x * bh, 0.016, b0.y + perp.y * bh),
						Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
						Vector3.UP,
						white_paint
					)
					has_marks = true

	if has_marks:
		var mark_mi := MeshInstance3D.new()
		mark_mi.name = "NYCStreetMarkings"
		mark_mi.mesh = mark_st.commit()
		var mark_mat := StandardMaterial3D.new()
		mark_mat.vertex_color_use_as_albedo = true
		mark_mat.roughness = 0.86
		mark_mi.material_override = mark_mat
		parent.add_child(mark_mi)


func _build_washington_square_plaza_and_fountain(parent: Node3D, offset_xz: Vector2) -> void:
	# 1. Sunlit Washington Square Granite Plaza Disc (35m radius) + Fifth Ave Promenade to the Arch!
	var plaza_st := SurfaceTool.new()
	plaza_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var plaza_r: float = 35.0
	var plaza_y: float = 0.042
	var segs: int = 48
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p1 := Vector2(cos(a0) * plaza_r, sin(a0) * plaza_r)
		var p2 := Vector2(cos(a1) * plaza_r, sin(a1) * plaza_r)
		_emit_tri_uv(
			plaza_st,
			Vector3(0.0, plaza_y, 0.0),
			Vector3(p1.x, plaza_y, p1.y),
			Vector3(p2.x, plaza_y, p2.y),
			Vector2(0.0, 0.0),
			Vector2(p1.x / 4.5, p1.y / 4.5),
			Vector2(p2.x / 4.5, p2.y / 4.5),
			Vector3.UP,
			Color.WHITE
		)

	# Four iconic park promenade walkways aligned to the real Manhattan park axis (-32.76°)
	# Fifth Ave NNE promenade leads directly from Fountain (0, 0) through the Washington Square Arch (19.73, -46.14)!
	var prom_dirs: Array[Dictionary] = [
		{"to": Vector2(26.0, -60.5), "half_w": 7.6},   # Grand Fifth Ave Arch Promenade
		{"to": Vector2(-24.0, 56.0), "half_w": 6.4},   # South Promenade
		{"to": Vector2(68.0, 42.0), "half_w": 5.6},    # East Promenade
		{"to": Vector2(-68.0, -42.0), "half_w": 5.6},  # West Promenade
	]
	for pd in prom_dirs:
		var end_v: Vector2 = pd["to"]
		var d: Vector2 = end_v.normalized()
		var n2 := Vector2(-d.y, d.x)
		var hw: float = float(pd["half_w"])
		var start_v: Vector2 = d * 28.0
		var v0 := start_v - n2 * hw
		var v1 := end_v - n2 * hw
		var v2 := end_v + n2 * hw
		var v3 := start_v + n2 * hw
		_emit_quad_uv(
			plaza_st,
			Vector3(v0.x, plaza_y - 0.002, v0.y),
			Vector3(v1.x, plaza_y - 0.002, v1.y),
			Vector3(v2.x, plaza_y - 0.002, v2.y),
			Vector3(v3.x, plaza_y - 0.002, v3.y),
			Vector2(v0.x / 4.5, v0.y / 4.5),
			Vector2(v1.x / 4.5, v1.y / 4.5),
			Vector2(v2.x / 4.5, v2.y / 4.5),
			Vector2(v3.x / 4.5, v3.y / 4.5),
			Vector3.UP,
			Color.WHITE
		)

	plaza_st.generate_tangents()
	var plaza_mi := MeshInstance3D.new()
	plaza_mi.name = "WashingtonSquarePlaza"
	plaza_mi.mesh = plaza_st.commit()
	plaza_mi.material_override = _load_pbr_material(
		"plaza_granite",
		"plaza_granite",
		Color("#68645E"),
		0.86,
		Color(0.68, 0.66, 0.63),
		Vector3.ONE,
		0.88,
		0.03
	)
	parent.add_child(plaza_mi)

	# 2. Concentric light-granite architectural inlay rings around the Fountain & Plaza perimeter
	var inlay_st := SurfaceTool.new()
	inlay_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring_spec in [[6.4, 7.6], [19.4, 20.6], [33.6, 35.1]]:
		var r_in: float = float(ring_spec[0])
		var r_out: float = float(ring_spec[1])
		for i in range(segs):
			var a0: float = (float(i) / float(segs)) * TAU
			var a1: float = (float(i + 1) / float(segs)) * TAU
			var i0 := Vector2(cos(a0) * r_in, sin(a0) * r_in)
			var i1 := Vector2(cos(a1) * r_in, sin(a1) * r_in)
			var o1 := Vector2(cos(a1) * r_out, sin(a1) * r_out)
			var o0 := Vector2(cos(a0) * r_out, sin(a0) * r_out)
			_emit_quad_uv(
				inlay_st,
				Vector3(i0.x, plaza_y + 0.006, i0.y),
				Vector3(i1.x, plaza_y + 0.006, i1.y),
				Vector3(o1.x, plaza_y + 0.006, o1.y),
				Vector3(o0.x, plaza_y + 0.006, o0.y),
				Vector2(i0.x / 4.0, i0.y / 4.0),
				Vector2(i1.x / 4.0, i1.y / 4.0),
				Vector2(o1.x / 4.0, o1.y / 4.0),
				Vector2(o0.x / 4.0, o0.y / 4.0),
				Vector3.UP,
				Color.WHITE
			)
	inlay_st.generate_tangents()
	var inlay_mi := MeshInstance3D.new()
	inlay_mi.name = "WashingtonSquarePlazaInlay"
	inlay_mi.mesh = inlay_st.commit()
	inlay_mi.material_override = _load_pbr_material(
		"plaza_inlay_granite",
		"sidewalk_concrete",
		Color("#7E7870"),
		0.86,
		Color(0.62, 0.60, 0.57),
		Vector3.ONE,
		0.78,
		0.02
	)
	parent.add_child(inlay_mi)

	# 3. Sculpted Washington Square Fountain at (0, 0) + animated reflective water basin!
	var fountain_root := Node3D.new()
	fountain_root.name = "WashingtonSquareFountain"
	fountain_root.position = Vector3.ZERO
	parent.add_child(fountain_root)

	var fountain_radius: float = 5.55
	var water_y: float = 0.59
	var water_r: float = 4.35

	var glb_fountain := _load_glb_packed_scene(PROP_GLB_DIR + "washington_square_fountain.glb")
	if glb_fountain != null:
		var finst := glb_fountain.instantiate() as Node3D
		if finst != null:
			finst.name = "FountainGLB"
			fountain_root.add_child(finst)
			var fmeshes: Array[MeshInstance3D] = []
			_collect_meshes_recursive(finst, fmeshes)
			var fb := _compute_local_aabb(finst, fmeshes)
			if fb.size.x > 0.1:
				var cur_diam: float = maxf(fb.size.x, fb.size.z)
				# Scale cleanly to ~11.0m outer step diameter so the sculpted fountain anchors
				# the center plaza while keeping a generous 7m promenade ring to the stone planters
				var target_diam: float = 11.0
				var sf: float = target_diam / cur_diam
				finst.scale = Vector3.ONE * sf
				finst.position.y = -fb.position.y * sf
				fountain_radius = target_diam * 0.5
				# Tuck water disc snugly into the 5.12*sf inner limestone coping wall
				# and elevate cleanly (+3.0 cm) above the GLB's y=0.70*sf inner basin bed so ZERO
				# crescent gap, z-fighting, or tangentless normal-map black artifact ever appears!
				water_r = 5.14 * sf
				water_y = 0.735 * sf
				# Replace tangentless near-mirror GLB FountainWater surface with a clean deep underwater
				# basin bed material (eliminates left-rim pure-black crescent reflection artifact!).
				var basin_bed_mat := StandardMaterial3D.new()
				basin_bed_mat.albedo_color = Color("#18485A")
				basin_bed_mat.roughness = 0.42
				basin_bed_mat.metallic = 0.02
				basin_bed_mat.cull_mode = BaseMaterial3D.CULL_BACK
				for fm in fmeshes:
					if fm.mesh == null:
						continue
					for si in range(fm.mesh.get_surface_count()):
						var sm := fm.get_active_material(si)
						if sm != null and sm.resource_name.to_lower().contains("water"):
							fm.set_surface_override_material(si, basin_bed_mat)
	else:
		_build_fallback_fountain_mesh(fountain_root, fountain_radius, water_r, water_y)

	# Shimmering animated reflective water basin surface (pure 48-seg tangent-generated ArrayMesh disc,
	# zero raw PlaneMesh, cast_shadow OFF, cleanly nested into the limestone basin coping!)
	var w_st := SurfaceTool.new()
	w_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w_segs: int = 48
	for wi in range(w_segs):
		var a0: float = (float(wi) / float(w_segs)) * TAU
		var a1: float = (float(wi + 1) / float(w_segs)) * TAU
		var c0 := Vector2(cos(a0), sin(a0))
		var c1 := Vector2(cos(a1), sin(a1))
		_emit_tri_uv(
			w_st,
			Vector3(0.0, 0.0, 0.0),
			Vector3(c0.x * water_r, 0.0, c0.y * water_r),
			Vector3(c1.x * water_r, 0.0, c1.y * water_r),
			Vector2(0.5, 0.5),
			Vector2(0.5 + c0.x * 0.5, 0.5 + c0.y * 0.5),
			Vector2(0.5 + c1.x * 0.5, 0.5 + c1.y * 0.5),
			Vector3.UP,
			Color.WHITE
		)
	w_st.generate_tangents()
	var water_mi := MeshInstance3D.new()
	water_mi.name = "FountainWaterSurface"
	water_mi.mesh = w_st.commit()
	water_mi.position = Vector3(0.0, water_y, 0.0)
	water_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var wsh := _get_water_shader()
	if wsh != null:
		var wmat := ShaderMaterial.new()
		wmat.shader = wsh
		wmat.set_shader_parameter("water_mode", 0.0)
		wmat.set_shader_parameter("shallow_color", Color(0.04, 0.72, 0.76, 0.94))
		wmat.set_shader_parameter("mid_color", Color(0.02, 0.44, 0.78, 0.96))
		wmat.set_shader_parameter("deep_color", Color(0.02, 0.18, 0.52, 0.99))
		wmat.set_shader_parameter("sky_reflect_color", Color(0.44, 0.76, 0.96, 1.0))
		wmat.set_shader_parameter("caustic_color", Color(0.56, 0.97, 1.0, 1.0))
		wmat.set_shader_parameter("caustic_scale", 15.0)
		wmat.set_shader_parameter("caustic_strength", 1.24)
		wmat.set_shader_parameter("foam_width", 0.10)
		wmat.set_shader_parameter("ripple_speed", 1.95)
		wmat.set_shader_parameter("ripple_scale", 15.0)
		wmat.set_shader_parameter("edge_wobble", 0.0)
		wmat.set_shader_parameter("edge_softness", 0.015)
		wmat.set_shader_parameter("fountain_jet_mode", 1.0)
		wmat.set_shader_parameter("sparkle_strength", 0.72)
		water_mi.material_override = wmat
		_tod_fountain_water_mat = wmat
	else:
		var fb_wmat := StandardMaterial3D.new()
		fb_wmat.albedo_color = Color(0.18, 0.72, 0.84, 0.92)
		fb_wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fb_wmat.roughness = 0.08
		fb_wmat.clearcoat_enabled = true
		fb_wmat.clearcoat = 0.90
		water_mi.material_override = fb_wmat
	fountain_root.add_child(water_mi)

	# Phase 2 Luminous Fountain Spray Plume, Soft Mist Halo & Subtle Painterly Rainbow Arc (0 primitives!)
	_build_fountain_mist_and_rainbow(fountain_root, water_y, water_r)

	# Fountain StaticBody3D collider strictly on collision_layer = 2 so actors walk cleanly around rim
	var f_sb := StaticBody3D.new()
	f_sb.name = "FountainCollider"
	f_sb.collision_layer = 2
	f_sb.collision_mask = 0
	var f_cs := CollisionShape3D.new()
	var f_cyl := CylinderShape3D.new()
	f_cyl.radius = fountain_radius + 0.15
	f_cyl.height = 1.4
	f_cs.shape = f_cyl
	f_cs.position = Vector3(0.0, 0.7, 0.0)
	f_sb.add_child(f_cs)
	fountain_root.add_child(f_sb)

	_obstacle_circles.append({
		"id": "washington_square_fountain",
		"center_xz": offset_xz,
		"radius_m": fountain_radius + 0.45,
		"kind": "fountain",
	})


func _build_fountain_mist_and_rainbow(fountain_root: Node3D, water_y: float, water_r: float) -> void:
	## Pure ArrayMesh sunlit fountain mist spray crown & subtle Ghibli prism rainbow arc (0 raw primitives!).
	var mist_root := Node3D.new()
	mist_root.name = "FountainMistAndRainbow"
	mist_root.position = Vector3(0.0, water_y, 0.0)
	fountain_root.add_child(mist_root)

	# 1. Slender sparkling parabolic water streams arcing from central nozzle (graceful airy spray!)
	var jet_st := SurfaceTool.new()
	jet_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stream_count: int = 8
	var seg_steps: int = 8
	for si in range(stream_count):
		var a: float = (float(si) / float(stream_count)) * TAU
		var dir := Vector3(cos(a), 0.0, sin(a))
		var perp := Vector3(-dir.z, 0.0, dir.x)
		for k in range(seg_steps):
			var t0: float = float(k) / float(seg_steps)
			var t1: float = float(k + 1) / float(seg_steps)
			var r0: float = lerpf(0.14, 1.85, t0)
			var r1: float = lerpf(0.14, 1.85, t1)
			var y0: float = 0.25 + sin(t0 * PI) * 2.55
			var y1: float = 0.25 + sin(t1 * PI) * 2.55
			var w0: float = lerpf(0.055, 0.09, t0)
			var w1: float = lerpf(0.055, 0.09, t1)
			var c0 := Color(0.76, 0.96, 1.0, sin(t0 * PI) * 0.42 + 0.08)
			var c1 := Color(0.76, 0.96, 1.0, sin(t1 * PI) * 0.42 + 0.08)
			var p00 := dir * r0 + Vector3(0, y0, 0) - perp * w0
			var p10 := dir * r0 + Vector3(0, y0, 0) + perp * w0
			var p11 := dir * r1 + Vector3(0, y1, 0) + perp * w1
			var p01 := dir * r1 + Vector3(0, y1, 0) - perp * w1
			jet_st.set_color(c0); jet_st.add_vertex(p00)
			jet_st.set_color(c0); jet_st.add_vertex(p10)
			jet_st.set_color(c1); jet_st.add_vertex(p11)
			jet_st.set_color(c0); jet_st.add_vertex(p00)
			jet_st.set_color(c1); jet_st.add_vertex(p11)
			jet_st.set_color(c1); jet_st.add_vertex(p01)
	var jet_mi := MeshInstance3D.new()
	jet_mi.name = "FountainSprayMistPlume"
	jet_mi.mesh = jet_st.commit()
	jet_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var jet_mat := StandardMaterial3D.new()
	jet_mat.vertex_color_use_as_albedo = true
	jet_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	jet_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	jet_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	jet_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	jet_mi.material_override = jet_mat
	mist_root.add_child(jet_mi)

	# 2. Delicate Sunlit Painterly Rainbow Arc refracting through the fountain mist!
	var rb_st := SurfaceTool.new()
	rb_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rb_bands: Array[Color] = [
		Color(1.0, 0.38, 0.36, 0.22),
		Color(1.0, 0.72, 0.28, 0.24),
		Color(0.98, 0.96, 0.42, 0.22),
		Color(0.38, 0.94, 0.62, 0.22),
		Color(0.34, 0.78, 1.0, 0.22),
		Color(0.68, 0.48, 1.0, 0.18),
	]
	var arc_segs: int = 20
	var base_rad: float = minf(water_r * 0.78, 3.15)
	var band_w: float = 0.14
	for bi in range(rb_bands.size()):
		var r0: float = base_rad + float(bi) * band_w
		var r1: float = r0 + band_w
		var col: Color = rb_bands[bi]
		for si in range(arc_segs):
			var t0: float = float(si) / float(arc_segs)
			var t1: float = float(si + 1) / float(arc_segs)
			var ang0: float = lerpf(0.18, PI - 0.18, t0)
			var ang1: float = lerpf(0.18, PI - 0.18, t1)
			var fade0: float = sin(t0 * PI)
			var fade1: float = sin(t1 * PI)
			var c0 := Color(col.r, col.g, col.b, col.a * fade0)
			var c1 := Color(col.r, col.g, col.b, col.a * fade1)
			var v00 := Vector3(cos(ang0) * r0, sin(ang0) * r0 + 0.35, 0.0)
			var v10 := Vector3(cos(ang0) * r1, sin(ang0) * r1 + 0.35, 0.0)
			var v11 := Vector3(cos(ang1) * r1, sin(ang1) * r1 + 0.35, 0.0)
			var v01 := Vector3(cos(ang1) * r0, sin(ang1) * r0 + 0.35, 0.0)
			rb_st.set_color(c0); rb_st.add_vertex(v00)
			rb_st.set_color(c0); rb_st.add_vertex(v10)
			rb_st.set_color(c1); rb_st.add_vertex(v11)
			rb_st.set_color(c0); rb_st.add_vertex(v00)
			rb_st.set_color(c1); rb_st.add_vertex(v11)
			rb_st.set_color(c1); rb_st.add_vertex(v01)

	var rb_mi := MeshInstance3D.new()
	rb_mi.name = "FountainRainbowArc"
	rb_mi.mesh = rb_st.commit()
	rb_mi.rotation.y = 0.62
	rb_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rb_mat := StandardMaterial3D.new()
	rb_mat.vertex_color_use_as_albedo = true
	rb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rb_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rb_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	rb_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	rb_mi.material_override = rb_mat
	rb_mi.visible = (_current_time_of_day != "twilight")
	_tod_fountain_rainbow_mi = rb_mi
	mist_root.add_child(rb_mi)


func _build_astor_place_plaza(parent: Node3D) -> void:
	## Sculpted Astor Place Alamo Plaza granite island centered at local (-10, -4)
	## (verified >= 9.2m clear of every real NYC OTI building footprint).
	var center_xz := Vector2(-10.0, -4.0)
	var plaza_r: float = 6.8
	var plaza_y: float = 0.044
	var segs: int = 36

	var plaza_st := SurfaceTool.new()
	plaza_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p1 := center_xz + Vector2(cos(a0) * plaza_r, sin(a0) * plaza_r)
		var p2 := center_xz + Vector2(cos(a1) * plaza_r, sin(a1) * plaza_r)
		_emit_tri_uv(
			plaza_st,
			Vector3(center_xz.x, plaza_y, center_xz.y),
			Vector3(p1.x, plaza_y, p1.y),
			Vector3(p2.x, plaza_y, p2.y),
			Vector2(0.0, 0.0),
			Vector2((p1.x - center_xz.x) / 4.2, (p1.y - center_xz.y) / 4.2),
			Vector2((p2.x - center_xz.x) / 4.2, (p2.y - center_xz.y) / 4.2),
			Vector3.UP,
			Color.WHITE
		)
	plaza_st.generate_tangents()
	var plaza_mi := MeshInstance3D.new()
	plaza_mi.name = "AstorPlaceAlamoPlaza"
	plaza_mi.mesh = plaza_st.commit()
	plaza_mi.material_override = _load_pbr_material(
		"plaza_granite",
		"plaza_granite",
		Color("#68645E"),
		0.86,
		Color(0.68, 0.66, 0.63),
		Vector3.ONE,
		0.88,
		0.03
	)
	parent.add_child(plaza_mi)

	# Concentric light-granite plaza inlay ring framing the Alamo Cube pedestal
	var inlay_st := SurfaceTool.new()
	inlay_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring_spec in [[2.4, 3.0], [6.0, 6.85]]:
		var r_in: float = float(ring_spec[0])
		var r_out: float = float(ring_spec[1])
		for i in range(segs):
			var a0: float = (float(i) / float(segs)) * TAU
			var a1: float = (float(i + 1) / float(segs)) * TAU
			var i0 := center_xz + Vector2(cos(a0) * r_in, sin(a0) * r_in)
			var i1 := center_xz + Vector2(cos(a1) * r_in, sin(a1) * r_in)
			var o1 := center_xz + Vector2(cos(a1) * r_out, sin(a1) * r_out)
			var o0 := center_xz + Vector2(cos(a0) * r_out, sin(a0) * r_out)
			_emit_quad_uv(
				inlay_st,
				Vector3(i0.x, plaza_y + 0.006, i0.y),
				Vector3(i1.x, plaza_y + 0.006, i1.y),
				Vector3(o1.x, plaza_y + 0.006, o1.y),
				Vector3(o0.x, plaza_y + 0.006, o0.y),
				Vector2(i0.x / 4.0, i0.y / 4.0),
				Vector2(i1.x / 4.0, i1.y / 4.0),
				Vector2(o1.x / 4.0, o1.y / 4.0),
				Vector2(o0.x / 4.0, o0.y / 4.0),
				Vector3.UP,
				Color.WHITE
			)
	inlay_st.generate_tangents()
	var inlay_mi := MeshInstance3D.new()
	inlay_mi.name = "AstorPlacePlazaInlay"
	inlay_mi.mesh = inlay_st.commit()
	inlay_mi.material_override = _load_pbr_material(
		"plaza_inlay_granite",
		"sidewalk_concrete",
		Color("#7E7870"),
		0.86,
		Color(0.62, 0.60, 0.57),
		Vector3.ONE,
		0.78,
		0.02
	)
	parent.add_child(inlay_mi)


func _build_fallback_fountain_mesh(
	parent: Node3D,
	outer_r: float,
	inner_r: float,
	water_y: float
) -> void:
	var stone_mat := _load_pbr_material(
		"limestone_marble",
		"limestone_marble",
		Color("#BEB5A6"),
		0.76,
		Color(0.88, 0.86, 0.82),
		Vector3(2.0, 2.0, 1.0),
		0.70,
		0.02
	)
	var bronze_mat := StandardMaterial3D.new()
	bronze_mat.albedo_color = Color("#59665B")
	bronze_mat.metallic = 0.82
	bronze_mat.roughness = 0.36

	# Circular stepped limestone basin rim built cleanly via SurfaceTool ring
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 36
	var rim_h: float = water_y + 0.22
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var c0 := Vector2(cos(a0), sin(a0))
		var c1 := Vector2(cos(a1), sin(a1))
		var u0: float = float(i) / float(segs) * 6.0
		var u1: float = float(i + 1) / float(segs) * 6.0
		# Outer vertical coping wall
		_emit_quad_uv(
			st,
			Vector3(c0.x * outer_r, 0.0, c0.y * outer_r),
			Vector3(c1.x * outer_r, 0.0, c1.y * outer_r),
			Vector3(c1.x * outer_r, rim_h, c1.y * outer_r),
			Vector3(c0.x * outer_r, rim_h, c0.y * outer_r),
			Vector2(u0, 1.0), Vector2(u1, 1.0), Vector2(u1, 0.0), Vector2(u0, 0.0),
			Vector3((c0.x + c1.x) * 0.5, 0.0, (c0.y + c1.y) * 0.5).normalized(),
			Color.WHITE
		)
		# Top wide seating coping ledge
		_emit_quad_uv(
			st,
			Vector3(c0.x * inner_r, rim_h, c0.y * inner_r),
			Vector3(c1.x * inner_r, rim_h, c1.y * inner_r),
			Vector3(c1.x * outer_r, rim_h, c1.y * outer_r),
			Vector3(c0.x * outer_r, rim_h, c0.y * outer_r),
			Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 0.4), Vector2(u0, 0.4),
			Vector3.UP,
			Color.WHITE
		)
		# Inner wall down to basin floor
		_emit_quad_uv(
			st,
			Vector3(c1.x * inner_r, 0.12, c1.y * inner_r),
			Vector3(c0.x * inner_r, 0.12, c0.y * inner_r),
			Vector3(c0.x * inner_r, rim_h, c0.y * inner_r),
			Vector3(c1.x * inner_r, rim_h, c1.y * inner_r),
			Vector2(u1, 1.0), Vector2(u0, 1.0), Vector2(u0, 0.0), Vector2(u1, 0.0),
			-Vector3((c0.x + c1.x) * 0.5, 0.0, (c0.y + c1.y) * 0.5).normalized(),
			Color.WHITE
		)
	st.generate_tangents()
	var rim_mi := MeshInstance3D.new()
	rim_mi.name = "FountainCoping"
	rim_mi.mesh = st.commit()
	rim_mi.material_override = stone_mat
	parent.add_child(rim_mi)

	# Tiered central bronze pedestal + water jet column
	var ped_mi := MeshInstance3D.new()
	var pcyl := CylinderMesh.new()
	pcyl.top_radius = 0.52
	pcyl.bottom_radius = 0.92
	pcyl.height = 1.45
	pcyl.radial_segments = 16
	ped_mi.mesh = pcyl
	ped_mi.position = Vector3(0.0, 0.78, 0.0)
	ped_mi.material_override = stone_mat
	parent.add_child(ped_mi)

	var bowl_mi := MeshInstance3D.new()
	var bcyl := CylinderMesh.new()
	bcyl.top_radius = 1.25
	bcyl.bottom_radius = 0.45
	bcyl.height = 0.34
	bcyl.radial_segments = 16
	bowl_mi.mesh = bcyl
	bowl_mi.position = Vector3(0.0, 1.56, 0.0)
	bowl_mi.material_override = bronze_mat
	parent.add_child(bowl_mi)

	var jet_mi := MeshInstance3D.new()
	var jcyl := CylinderMesh.new()
	jcyl.top_radius = 0.06
	jcyl.bottom_radius = 0.24
	jcyl.height = 1.95
	jcyl.radial_segments = 10
	jet_mi.mesh = jcyl
	jet_mi.position = Vector3(0.0, 2.55, 0.0)
	var jet_mat := StandardMaterial3D.new()
	jet_mat.albedo_color = Color(0.84, 0.93, 0.98, 0.62)
	jet_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	jet_mat.roughness = 0.08
	jet_mat.emission_enabled = true
	jet_mat.emission = Color(0.75, 0.88, 0.95)
	jet_mat.emission_energy_multiplier = 0.22
	jet_mi.material_override = jet_mat
	parent.add_child(jet_mi)


# ---------------------------------------------------------------------------
# 2. Multi-Surface 64m PBR Building Sub-Chunks & Exact Rotated Colliders (P1-2)
# ---------------------------------------------------------------------------

func _build_building_subchunks(
	parent: Node3D,
	this_chunk_id: String,
	buildings: Array,
	offset_xz: Vector2
) -> int:
	var grouped: Dictionary = {}  # "sx_sy" -> Array[Dictionary]
	for b in buildings:
		var sc: Array = b.get("subchunk_xy", [0, 0])
		var key: String = "%d_%d" % [int(sc[0]), int(sc[1])]
		if not grouped.has(key):
			grouped[key] = []
		(grouped[key] as Array).append(b)

	var roof_mat := _load_pbr_material(
		"roof_tar_gravel",
		"roof_tar_gravel",
		Color("#5A5D62"),
		0.92,
		Color(0.86, 0.86, 0.88),
		Vector3.ONE,
		0.75,
		0.02
	)
	var trim_mat := _load_pbr_material(
		"architectural_trim_vc",
		"limestone_marble",
		Color("#BDB5A8"),
		0.78,
		Color(0.92, 0.90, 0.88),
		Vector3.ONE,
		0.55,
		0.05,
		true
	)

	var subchunks_root := Node3D.new()
	subchunks_root.name = "BuildingSubChunks_64m"
	parent.add_child(subchunks_root)

	# Partition building colliders into 1 StaticBody3D per 64m sub-chunk (avoids 142-shape mega compound!)
	var collider_root := Node3D.new()
	collider_root.name = "BuildingColliders"
	parent.add_child(collider_root)

	for key in grouped.keys():
		var group_list: Array = grouped[key]
		var collider_sb := StaticBody3D.new()
		collider_sb.name = "SubChunkColliders_%s" % key
		collider_sb.collision_layer = 2
		collider_sb.collision_mask = 0
		collider_root.add_child(collider_sb)
		# Separate SurfaceTool per style archetype + roof + trim (batched into 1 multi-surface ArrayMesh per 64m sub-chunk!)
		var style_tools: Dictionary = {}  # style_str -> SurfaceTool
		var roof_st := SurfaceTool.new()
		roof_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_roof := false
		var trim_st := SurfaceTool.new()
		trim_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_trim := false

		for b in group_list:
			var fp_raw: Array = b.get("footprint_xz", [])
			if fp_raw.size() < 3:
				continue
			var h: float = float(b.get("height_m", 14.0))
			var style: String = String(b.get("style_archetype", "limestone_civic"))
			if not STYLE_TEXTURE_STEMS.has(style):
				style = "limestone_civic"
			var cornice_col: Color = STYLE_CORNICE_COLORS.get(style, Color("#BDB5A8"))

			var pts := PackedVector2Array()
			var world_pts := PackedVector2Array()
			for pt in fp_raw:
				var vx: float = float(pt[0])
				var vz: float = float(pt[1])
				pts.append(Vector2(vx, vz))
				world_pts.append(Vector2(vx + offset_xz.x, vz + offset_xz.y))

			var s_area: float = _polygon_signed_area_2d(pts)
			var area_m2: float = absf(s_area)
			if area_m2 < 1.0:
				continue
			_building_footprints_world.append(world_pts)

			if not style_tools.has(style):
				var new_st := SurfaceTool.new()
				new_st.begin(Mesh.PRIMITIVE_TRIANGLES)
				style_tools[style] = new_st
			var wall_st: SurfaceTool = style_tools[style]

			var cornice_h: float = clampf(h * 0.08, 0.55, 1.35)
			var wall_top: float = maxf(1.0, h - cornice_h)
			var parapet_h: float = clampf(h * 0.035, 0.45, 0.95)
			var uv_tile_m: float = 12.0

			# Extruded textured architectural facades + projecting cornice + ground-floor belt course
			var n: int = pts.size()
			var running_u_m: float = 0.0
			for i in range(n):
				var p0 := pts[i]
				var p1 := pts[(i + 1) % n]
				var edge := p1 - p0
				var elen: float = edge.length()
				if elen < 0.02:
					continue
				var out_n2 := _outward_normal_2d(edge, s_area)
				var nrm := Vector3(out_n2.x, 0.0, out_n2.y)
				var u0: float = running_u_m / uv_tile_m
				var u1: float = (running_u_m + elen) / uv_tile_m
				var v_bottom: float = wall_top / uv_tile_m
				var v_top: float = 0.0

				# Main PBR-textured facade wall (V=v_bottom at street -> V=0 at top so windows are right-side up!)
				_emit_quad_uv(
					wall_st,
					Vector3(p0.x, 0.0, p0.y),
					Vector3(p1.x, 0.0, p1.y),
					Vector3(p1.x, wall_top, p1.y),
					Vector3(p0.x, wall_top, p0.y),
					Vector2(u0, v_bottom),
					Vector2(u1, v_bottom),
					Vector2(u1, v_top),
					Vector2(u0, v_top),
					nrm,
					Color.WHITE
				)

				# Projecting stepped NYC architectural cornice overhang at roofline
				var c_proj: float = 0.34 if (style == "soho_cast_iron" or style == "village_brownstone") else 0.24
				var c0 := p0 + out_n2 * c_proj
				var c1 := p1 + out_n2 * c_proj
				_emit_quad_uv(
					trim_st,
					Vector3(c0.x, wall_top, c0.y),
					Vector3(c1.x, wall_top, c1.y),
					Vector3(c1.x, h + parapet_h, c1.y),
					Vector3(c0.x, h + parapet_h, c0.y),
					Vector2(u0, 0.3), Vector2(u1, 0.3), Vector2(u1, 0.0), Vector2(u0, 0.0),
					nrm,
					cornice_col
				)
				# Cornice underside soffit & top parapet cap
				_emit_quad_uv(
					trim_st,
					Vector3(p0.x, wall_top, p0.y),
					Vector3(p1.x, wall_top, p1.y),
					Vector3(c1.x, wall_top, c1.y),
					Vector3(c0.x, wall_top, c0.y),
					Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 0.1), Vector2(u0, 0.1),
					Vector3.DOWN,
					cornice_col.darkened(0.22)
				)
				_emit_quad_uv(
					trim_st,
					Vector3(p0.x, h + parapet_h, p0.y),
					Vector3(p1.x, h + parapet_h, p1.y),
					Vector3(c1.x, h + parapet_h, c1.y),
					Vector3(c0.x, h + parapet_h, c0.y),
					Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 0.1), Vector2(u0, 0.1),
					Vector3.UP,
					cornice_col.darkened(0.08)
				)

				# Ground-floor storefront belt course molding (y = 3.6..4.0m on buildings >= 8m)
				if h >= 8.0 and elen >= 2.0:
					var b_proj: float = 0.16
					var bp0 := p0 + out_n2 * b_proj
					var bp1 := p1 + out_n2 * b_proj
					_emit_quad_uv(
						trim_st,
						Vector3(bp0.x, 3.55, bp0.y),
						Vector3(bp1.x, 3.55, bp1.y),
						Vector3(bp1.x, 3.92, bp1.y),
						Vector3(bp0.x, 3.92, bp0.y),
						Vector2(u0, 0.2), Vector2(u1, 0.2), Vector2(u1, 0.0), Vector2(u0, 0.0),
						nrm,
						cornice_col.darkened(0.08)
					)
				has_trim = true
				running_u_m += elen

			# Roof cap via Geometry2D.triangulate_polygon with world-space UVs for roof_tar_gravel PBR!
			var r_idx := Geometry2D.triangulate_polygon(pts)
			var ti: int = 0
			while ti + 2 < r_idx.size():
				var a := pts[r_idx[ti]]
				var b2 := pts[r_idx[ti + 1]]
				var c := pts[r_idx[ti + 2]]
				_emit_tri_uv(
					roof_st,
					Vector3(a.x, h, a.y),
					Vector3(b2.x, h, b2.y),
					Vector3(c.x, h, c.y),
					Vector2(a.x / 7.5, a.y / 7.5),
					Vector2(b2.x / 7.5, b2.y / 7.5),
					Vector2(c.x / 7.5, c.y / 7.5),
					Vector3.UP,
					Color.WHITE
				)
				has_roof = true
				ti += 3

			# Classic NYC Rooftop Water Towers (brownstones/SoHo lofts >= 18m) & Penthouses (modern >= 24m)
			if area_m2 >= 120.0:
				var centroid := _polygon_centroid_2d(pts)
				if Geometry2D.is_point_in_polygon(centroid, pts):
					if h >= 18.0 and (style == "village_brownstone" or style == "soho_cast_iron"):
						_emit_nyc_water_tower(trim_st, Vector3(centroid.x, h, centroid.y))
						has_trim = true
					elif h >= 24.0 and style == "modern_midrise":
						_emit_rooftop_penthouse(trim_st, Vector3(centroid.x, h, centroid.y), cornice_col.darkened(0.12))
						has_trim = true

			# Exact Rotated Building Collider (ConvexPolygonShape3D or ConcavePolygonShape3D - ZERO AABB overhang!)
			_add_exact_building_collider(collider_sb, pts, h, r_idx)

		# Commit all material buckets into ONE multi-surface ArrayMesh per 64m sub-chunk!
		var sc_mesh := ArrayMesh.new()
		var surf_idx: int = 0

		for style_key in style_tools.keys():
			var st_style: SurfaceTool = style_tools[style_key]
			st_style.generate_tangents()
			st_style.commit(sc_mesh)
			var mat_style := _get_facade_material(String(style_key))
			sc_mesh.surface_set_material(surf_idx, mat_style)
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

		var sc_mi := MeshInstance3D.new()
		sc_mi.name = "SubChunk_%s_%s" % [this_chunk_id, key]
		sc_mi.mesh = sc_mesh
		subchunks_root.add_child(sc_mi)
		subchunk_nodes["%s_%s" % [this_chunk_id, key]] = sc_mi

	return grouped.size()


func _get_facade_material(style: String) -> StandardMaterial3D:
	var stem: String = String(STYLE_TEXTURE_STEMS.get(style, "limestone_civic_facade"))
	var fallback: Color = STYLE_COLORS.get(style, Color("#A9A093"))
	var tint: Color = STYLE_TEXTURE_TINTS.get(style, Color(0.90, 0.90, 0.90))
	var metal: float = 0.18 if style == "soho_cast_iron" else (0.14 if style == "modern_midrise" else 0.04)
	return _load_pbr_material(
		"facade_" + style,
		stem,
		fallback,
		0.82,
		tint,
		Vector3.ONE,
		0.85,
		metal
	)


func _emit_nyc_water_tower(st: SurfaceTool, base_pos: Vector3) -> void:
	# Batched classic Manhattan wooden cedar rooftop water tower (4 steel legs + tank + conical roof)
	var leg_col := Color("#3E434A")
	var cedar_col := Color("#7A5C47")
	var roof_col := Color("#4B4F54")
	var leg_h: float = 2.6
	var tank_r: float = 1.45
	var tank_h: float = 3.1
	var cone_h: float = 1.15

	# 4 steel trestle legs
	for lx in [-0.85, 0.85]:
		for lz in [-0.85, 0.85]:
			_emit_box_uv(
				st,
				base_pos + Vector3(lx, leg_h * 0.5, lz),
				Vector3(0.22, leg_h, 0.22),
				leg_col
			)

	# 8-sided cedar barrel tank + conical roof
	var segs: int = 8
	var y0: float = base_pos.y + leg_h
	var y1: float = y0 + tank_h
	var apex := Vector3(base_pos.x, y1 + cone_h, base_pos.z)
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var c0 := Vector2(cos(a0), sin(a0))
		var c1 := Vector2(cos(a1), sin(a1))
		var p0 := Vector3(base_pos.x + c0.x * tank_r, y0, base_pos.z + c0.y * tank_r)
		var p1 := Vector3(base_pos.x + c1.x * tank_r, y0, base_pos.z + c1.y * tank_r)
		var p2 := Vector3(base_pos.x + c1.x * tank_r, y1, base_pos.z + c1.y * tank_r)
		var p3 := Vector3(base_pos.x + c0.x * tank_r, y1, base_pos.z + c0.y * tank_r)
		var nrm := Vector3((c0.x + c1.x) * 0.5, 0.0, (c0.y + c1.y) * 0.5).normalized()
		_emit_quad_uv(
			st, p0, p1, p2, p3,
			Vector2(0, 1), Vector2(0.5, 1), Vector2(0.5, 0), Vector2(0, 0),
			nrm, cedar_col
		)
		var cnrm := Vector3(nrm.x, 0.65, nrm.z).normalized()
		_emit_tri_uv(
			st, p3, p2, apex,
			Vector2(0, 1), Vector2(0.5, 1), Vector2(0.25, 0),
			cnrm, roof_col
		)


func _emit_rooftop_penthouse(st: SurfaceTool, base_pos: Vector3, col: Color) -> void:
	_emit_box_uv(st, base_pos + Vector3(0.0, 1.8, 0.0), Vector3(5.6, 3.6, 4.8), col)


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

	# Exact ConcavePolygonShape3D prism trimesh matching every concave Manhattan building recess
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
		faces.append(v0)
		faces.append(v1)
		faces.append(v2)
		faces.append(v0)
		faces.append(v2)
		faces.append(v3)

	var ti: int = 0
	while ti + 2 < roof_indices.size():
		var a := pts[roof_indices[ti]]
		var b := pts[roof_indices[ti + 1]]
		var c := pts[roof_indices[ti + 2]]
		faces.append(Vector3(a.x, h, a.y))
		faces.append(Vector3(b.x, h, b.y))
		faces.append(Vector3(c.x, h, c.y))
		ti += 3

	if faces.size() >= 3:
		var cshape := ConcavePolygonShape3D.new()
		cshape.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.shape = cshape
		collider_sb.add_child(cs)
		_collider_concave_count += 1


# ---------------------------------------------------------------------------
# 3. Real Sculpted GLB Props & Real Branching Leafy Street Trees (MultiMesh)
# ---------------------------------------------------------------------------

func _build_props(
	parent: Node3D,
	this_chunk_id: String,
	props_arr: Array,
	foliage_col: Color,
	chunk_offset: Vector3
) -> Dictionary:
	var counts: Dictionary = {}
	var trees: Array = []
	var offset_xz := Vector2(chunk_offset.x, chunk_offset.z)
	_ensure_tod_shared_materials()

	var props_root := Node3D.new()
	props_root.name = "InteractiveProps"
	parent.add_child(props_root)

	for p in props_arr:
		var kind: String = String(p.get("kind", "stone_planter"))
		counts[kind] = int(counts.get(kind, 0)) + 1
		var pos_arr: Array = p.get("pos_xz", [0.0, 0.0])
		var pos_xz := Vector2(float(pos_arr[0]), float(pos_arr[1]))
		var rad: float = float(p.get("radius_m", 0.4))
		var h: float = float(p.get("height_m", 1.0))
		var mask: int = int(p.get("material_mask", 1))
		var init_state: String = String(p.get("initial_state", "NORMAL"))
		var pid: String = String(p.get("id", "prop"))

		if kind == "street_tree":
			trees.append({"pos": pos_xz, "rad": rad, "h": h})
			tree_sim_nodes.append(
				RG.PropNode.new(
					pid,
					int(round((pos_xz.x + offset_xz.x) * 1000.0)),
					int(round((pos_xz.y + offset_xz.y) * 1000.0)),
					int(round(rad * 1000.0)),
					mask,
					init_state,
					-1000,
					0
				)
			)
			_obstacle_circles.append({
				"id": pid,
				"center_xz": pos_xz + offset_xz,
				"radius_m": 0.45,
				"kind": "street_tree",
			})
		else:
			var yaw_rad: float = ARCH_REAL_YAW_RAD if kind == "arch_landmark" else 0.0
			var wp := WorldPropCls.new()
			wp.configure(pid, kind, pos_xz, rad, h, mask, init_state, 0, true, offset_xz, yaw_rad)
			props_root.add_child(wp)
			world_props[pid] = wp

			# Mount iconic weathered-bronze Astor Place Alamo Cube GLB onto its resonant bronze WorldProp
			if pid == "astor_override_alamo_cube":
				_mount_custom_glb_on_world_prop(wp, PROP_GLB_DIR + "nyc_alamo_cube.glb", h)

			# Attach mobile-safe warm sodium/LED glow orb to every cast-iron streetlamp for Sunset/Twilight!
			if kind == "cast_iron_lamp":
				_attach_streetlamp_tod_glow(wp, this_chunk_id, h)

			if kind == "arch_landmark":
				# Register TWO exact rotated Arch pier obstacles matched to washington_square_arch.glb
				# so actors walk freely THROUGH the central 8.4m Fifth Ave Arch span!
				var world_arch_center := pos_xz + offset_xz
				var span_half: float = 6.9
				var cos_y: float = cos(yaw_rad)
				var sin_y: float = sin(yaw_rad)
				for side in [-1.0, 1.0]:
					var lx: float = side * span_half
					var pier_w := Vector2(
						world_arch_center.x + lx * cos_y,
						world_arch_center.y - lx * sin_y
					)
					_obstacle_circles.append({
						"id": "%s_pier_%s" % [pid, "L" if side < 0.0 else "R"],
						"center_xz": pier_w,
						"radius_m": 3.8,
						"kind": "arch_pier",
					})
			else:
				_obstacle_circles.append({
					"id": pid,
					"center_xz": pos_xz + offset_xz,
					"radius_m": maxf(rad, 0.45) + 0.35,
					"kind": "alamo_cube" if pid == "astor_override_alamo_cube" else kind,
				})

	# Batch all street trees via real branching `.glb` MultiMeshes (ZERO spheres-on-sticks!)
	if not trees.is_empty():
		_build_leafy_street_trees(parent, trees, foliage_col, this_chunk_id == "nyc_wash_sq_0_0")

	return counts


func _mount_custom_glb_on_world_prop(wp: WorldPropCls, glb_path: String, target_h: float) -> void:
	var packed := _load_glb_packed_scene(glb_path)
	if packed == null or wp._visual_root == null:
		return
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return
	# Clear default visual children synchronously (zero orphan nodes!)
	for child in wp._visual_root.get_children():
		wp._visual_root.remove_child(child)
		child.free()
	inst.name = "CustomGLBModel"
	wp._visual_root.add_child(inst)
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes_recursive(inst, meshes)
	var bounds := _compute_local_aabb(inst, meshes)
	if bounds.size.y > 0.05:
		var sf: float = target_h / bounds.size.y if target_h > 0.1 else 1.0
		inst.scale = Vector3.ONE * sf
		inst.position.y = -bounds.position.y * sf
	wp._glb_meshes = meshes
	wp._uses_glb = true
	if wp.sim_node != null:
		wp.sync_from_sim(wp.sim_node)


static var _glow_orb_mesh_cache: ArrayMesh = null


static func _get_glow_orb_mesh() -> ArrayMesh:
	if _glow_orb_mesh_cache != null:
		return _glow_orb_mesh_cache
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var phi := (1.0 + sqrt(5.0)) * 0.5
	var raw_v: Array[Vector3] = [
		Vector3(-1, phi, 0), Vector3(1, phi, 0), Vector3(-1, -phi, 0), Vector3(1, -phi, 0),
		Vector3(0, -1, phi), Vector3(0, 1, phi), Vector3(0, -1, -phi), Vector3(0, 1, -phi),
		Vector3(phi, 0, -1), Vector3(phi, 0, 1), Vector3(-phi, 0, -1), Vector3(-phi, 0, 1),
	]
	var verts: Array[Vector3] = []
	for v in raw_v:
		verts.append(v.normalized())
	var faces := [
		[0,11,5],[0,5,1],[0,1,7],[0,7,10],[0,10,11],
		[1,5,9],[5,11,4],[11,10,2],[10,7,6],[7,1,8],
		[3,9,4],[3,4,2],[3,2,6],[3,6,8],[3,8,9],
		[4,9,5],[2,4,11],[6,2,10],[8,6,7],[9,8,1],
	]
	for f in faces:
		var a: Vector3 = verts[f[0]]
		var b: Vector3 = verts[f[1]]
		var c: Vector3 = verts[f[2]]
		st.set_normal(a); st.add_vertex(a)
		st.set_normal(b); st.add_vertex(b)
		st.set_normal(c); st.add_vertex(c)
	_glow_orb_mesh_cache = st.commit()
	return _glow_orb_mesh_cache


func _attach_streetlamp_tod_glow(wp: WorldPropCls, this_chunk_id: String, lamp_h: float) -> void:
	var orb := MeshInstance3D.new()
	orb.name = "LampTwilightGlowOrb"
	orb.mesh = _get_glow_orb_mesh()
	orb.scale = Vector3.ONE * 0.46
	orb.position = Vector3(0.0, maxf(lamp_h - 0.34, 3.65), 0.0)
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	orb.visibility_range_end = 135.0
	orb.material_override = _tod_lamp_halo_mat
	orb.visible = (_current_time_of_day == "sunset" or _current_time_of_day == "twilight")
	wp.add_child(orb)
	_tod_lamp_glows.append({
		"chunk_id": this_chunk_id,
		"orb": orb,
	})


func _build_street_life_dressing(
	parent: Node3D,
	this_chunk_id: String,
	offset_xz: Vector2
) -> int:
	## Mount sculpted Manhattan street-life `.glb` props along verified clear sidewalks:
	##   - `nyc_subway_entrance.glb` (with glowing green/white entrance globes!)
	##   - `nyc_cafe_awning_set.glb` (Greenwich Village & SoHo sidewalk bistros)
	##   - `nyc_traffic_signal.glb`  (yellow NYC mast arms with glowing R/A/G lenses)
	var placements: Array = DISTRICT_STREET_DRESSING.get(this_chunk_id, [])
	if placements.is_empty():
		return 0
	_ensure_tod_shared_materials()

	var dressing_root := Node3D.new()
	dressing_root.name = "NYCStreetLifeProps"
	parent.add_child(dressing_root)

	var glb_map: Dictionary = {
		"subway_entrance": PROP_GLB_DIR + "nyc_subway_entrance.glb",
		"cafe_awning_set": PROP_GLB_DIR + "nyc_cafe_awning_set.glb",
		"traffic_signal": PROP_GLB_DIR + "nyc_traffic_signal.glb",
	}
	var spawned: int = 0

	for idx in range(placements.size()):
		var spec: Dictionary = placements[idx]
		var kind: String = String(spec.get("kind", ""))
		var pos_xz: Vector2 = spec.get("pos", Vector2.ZERO)
		var yaw_rad: float = deg_to_rad(float(spec.get("yaw_deg", 0.0)))
		var glb_path: String = String(glb_map.get(kind, ""))
		if glb_path.is_empty():
			continue
		var packed := _load_glb_packed_scene(glb_path)
		if packed == null:
			continue
		var inst := packed.instantiate() as Node3D
		if inst == null:
			continue

		var holder := Node3D.new()
		holder.name = "StreetProp_%s_%02d" % [kind, idx]
		holder.position = Vector3(pos_xz.x, 0.0, pos_xz.y)
		holder.rotation.y = yaw_rad
		dressing_root.add_child(holder)

		inst.name = "GLBModel"
		holder.add_child(inst)
		var meshes: Array[MeshInstance3D] = []
		_collect_meshes_recursive(inst, meshes)
		var bounds := _compute_local_aabb(inst, meshes)
		if bounds.size.y > 0.05:
			inst.position.y = -bounds.position.y
		for smi in meshes:
			smi.visibility_range_end = 165.0
			smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# Attach glowing entrance globe halos on Subway Entrances for Dusk/Twilight NYC ambiance!
		if kind == "subway_entrance":
			var sub_orbs: Array[MeshInstance3D] = []
			for sx in [-0.96, 0.96]:
				var gorb := MeshInstance3D.new()
				gorb.name = "SubwayGlobeHalo"
				gorb.mesh = _get_glow_orb_mesh()
				gorb.scale = Vector3.ONE * 0.34
				# Front subway entrance globe lamps sit at local z = +1.56 (glTF +Z = Blender -Y), y = ~2.96m
				gorb.position = Vector3(sx, 2.96, 1.56)
				gorb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				gorb.visibility_range_end = 165.0
				gorb.material_override = _tod_subway_halo_mat
				gorb.visible = (_current_time_of_day == "sunset" or _current_time_of_day == "twilight")
				holder.add_child(gorb)
				sub_orbs.append(gorb)
			_tod_subway_glows.append({
				"chunk_id": this_chunk_id,
				"orbs": sub_orbs,
			})

		# Register clean obstacle circle so pedestrians steer gracefully around street furniture
		var obs_rad: float = 1.65 if kind == "subway_entrance" else (1.55 if kind == "cafe_awning_set" else 0.55)
		_obstacle_circles.append({
			"id": "%s_%s_%02d" % [this_chunk_id, kind, idx],
			"center_xz": pos_xz + offset_xz,
			"radius_m": obs_rad,
			"kind": kind,
		})
		spawned += 1

	return spawned


static var _pigeon_gpu_shader: Shader = null
static var _steam_gpu_shader: Shader = null


static func _get_pigeon_gpu_shader() -> Shader:
	if _pigeon_gpu_shader != null:
		return _pigeon_gpu_shader
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
void vertex() {
	float rx = INSTANCE_CUSTOM.r;
	float rz = INSTANCE_CUSTOM.g;
	float spd = INSTANCE_CUSTOM.b;
	float ph = INSTANCE_CUSTOM.a;
	float t = TIME * spd + ph;
	float dx = sin(t) * rx;
	float dz = sin(t * 2.0) * 0.55 * rz;
	float dy = sin(t * 1.7 + ph) * 0.85;
	float vx = cos(t) * rx * spd;
	float vz = cos(t * 2.0) * 1.10 * rz * spd;
	float yaw = atan(vx, vz);
	float cy = cos(yaw);
	float sy = sin(yaw);
	// Wing gentle flap on wingtips + turn bank
	vec3 v = VERTEX;
	float span = abs(v.x);
	v.y += span * sin(TIME * 7.8 + ph * 2.0) * 0.32;
	vec3 rv = vec3(v.x * cy + v.z * sy, v.y, -v.x * sy + v.z * cy);
	VERTEX = rv + vec3(dx, dy, dz);
	NORMAL = normalize(vec3(NORMAL.x * cy + NORMAL.z * sy, NORMAL.y, -NORMAL.x * sy + NORMAL.z * cy));
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.62;
	METALLIC = 0.04;
}
"""
	_pigeon_gpu_shader = sh
	return sh


static func _get_steam_gpu_shader() -> Shader:
	if _steam_gpu_shader != null:
		return _steam_gpu_shader
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, diffuse_burley;
void vertex() {
	float ph = INSTANCE_CUSTOM.r;
	float spd = INSTANCE_CUSTOM.g;
	float seed_v = INSTANCE_CUSTOM.b;
	float max_h = INSTANCE_CUSTOM.a;
	float t = fract(ph + TIME * spd);
	float wind_x = 0.58 + 0.22 * sin(TIME * 0.65);
	float wind_z = -0.34 + 0.18 * cos(TIME * 0.52);
	float rise_y = 0.24 + t * max_h;
	float drift_x = wind_x * (t * t * 1.45) + sin(t * 6.28318 + seed_v) * (0.14 + t * 0.26);
	float drift_z = wind_z * (t * t * 1.45) + cos(t * 6.28318 + seed_v * 1.3) * (0.14 + t * 0.24);
	float env = sin(clamp(t, 0.0, 1.0) * 3.14159);
	float sc = (0.19 + 0.62 * t) * max(env, 0.04);
	float ang = t * 2.4 + seed_v;
	float ca = cos(ang);
	float sa = sin(ang);
	vec3 v = VERTEX * sc;
	vec3 rv = vec3(v.x * ca + v.z * sa, v.y, -v.x * sa + v.z * ca);
	VERTEX = rv + vec3(drift_x, rise_y, drift_z);
}
void fragment() {
	ALBEDO = vec3(0.95, 0.96, 0.98);
	ALPHA = 0.25;
	ROUGHNESS = 0.95;
	EMISSION = vec3(0.92, 0.95, 0.99) * 0.14;
}
"""
	_steam_gpu_shader = sh
	return sh


func _build_washington_square_pigeons(parent: Node3D) -> int:
	## Mount 12 stylized Manhattan pigeons (`nyc_pigeon.glb`) in a single GPU MultiMeshInstance3D
	## gliding effortlessly in layered figure-8 thermals via GPU vertex shader (0 CPU per frame!).
	var pigeon_packed := _load_glb_packed_scene(PROP_GLB_DIR + "nyc_pigeon.glb")
	if pigeon_packed == null:
		return 0
	var temp := pigeon_packed.instantiate() as Node3D
	if temp == null:
		return 0
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes_recursive(temp, meshes)
	var pigeon_mesh: Mesh = null
	for mi in meshes:
		if mi.mesh != null:
			pigeon_mesh = mi.mesh
			break
	temp.free()
	if pigeon_mesh == null:
		return 0

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "WashingtonSquarePigeons_MM"
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 140.0
	var pmat := ShaderMaterial.new()
	pmat.shader = _get_pigeon_gpu_shader()
	mmi.material_override = pmat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = pigeon_mesh
	mm.instance_count = PIGEON_FLOCK_COUNT
	mmi.multimesh = mm
	mmi.custom_aabb = AABB(Vector3(-45.0, 4.0, -75.0), Vector3(95.0, 32.0, 95.0))
	parent.add_child(mmi)

	_pigeon_flock_mmi = mmi
	_pigeon_flock_params.clear()
	for i in range(PIGEON_FLOCK_COUNT):
		var frac: float = float(i) / float(PIGEON_FLOCK_COUNT)
		var around_arch: bool = (i % 2 == 0)
		var center_xz := Vector2(14.0, -34.0) if around_arch else Vector2(4.0, -10.0)
		var rx: float = 14.0 + float(i % 4) * 3.8
		var rz: float = 18.0 + float((i + 1) % 3) * 4.5
		var alt: float = 15.5 + float(i % 5) * 2.1
		var spd: float = 0.26 + float(i % 4) * 0.045
		var ph: float = frac * TAU
		var sc: float = 1.15 + float(i % 3) * 0.14
		_pigeon_flock_params.append({
			"center_xz": center_xz,
			"rx": rx, "rz": rz, "alt": alt,
			"bob_amp": 0.65 + float(i % 3) * 0.25,
			"speed": spd, "phase": ph, "scale": sc,
		})
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * sc), Vector3(center_xz.x, alt, center_xz.y)))
		mm.set_instance_custom_data(i, Color(rx / sc, rz / sc, spd, ph))
		var tone: float = 0.58 + float(i % 3) * 0.10
		mm.set_instance_color(i, Color(tone, tone * 1.03, tone * 1.08, 1.0))

	return PIGEON_FLOCK_COUNT


func step_pigeons(delta: float) -> void:
	# Motion is now 100% GPU vertex-shader driven via TIME + INSTANCE_CUSTOM (0 CPU cost!).
	_pigeon_time += delta


func get_active_pigeon_count() -> int:
	if _pigeon_flock_mmi == null or not is_instance_valid(_pigeon_flock_mmi):
		return 0
	return _pigeon_flock_params.size()


func get_steaming_manhole_count() -> int:
	return _manhole_grate_count


func _build_nyc_steaming_manholes(parent: Node3D) -> void:
	## NYC Atmosphere: 4 flush cast-iron manhole grates with rising animated toon steam plumes
	## built 100% with ArrayMesh + 1 MultiMeshInstance3D draw call (ZERO raw Godot primitives!).
	var manhole_positions: Array[Vector3] = [
		Vector3(12.6, 0.046, -18.4),   # Wash Sq Arch approach walkway edge (flush above plaza_y = 0.042..0.044)
		Vector3(-12.2, 0.046, -14.8),  # West plaza avenue edge
		Vector3(17.8, 0.046, 11.4),    # South-east park perimeter street
		Vector3(-16.5, 0.046, 15.2),   # South-west park perimeter street
	]

	# 1. Sculpted 16-gon cast-iron manhole cover & recessed drainage slot crossbars (ArrayMesh)
	var gst := SurfaceTool.new()
	gst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 16
	var r_outer := 0.56
	var r_inner := 0.44
	var h_rim := 0.024
	var iron_dark := Color(0.16, 0.17, 0.19)
	var iron_rim := Color(0.28, 0.30, 0.33)
	for i in range(segs):
		var a0: float = float(i) * TAU / float(segs)
		var a1: float = float((i + 1) % segs) * TAU / float(segs)
		var p0 := Vector3(cos(a0) * r_outer, h_rim, sin(a0) * r_outer)
		var p1 := Vector3(cos(a1) * r_outer, h_rim, sin(a1) * r_outer)
		var c0 := Vector3(cos(a0) * r_inner, h_rim * 0.65, sin(a0) * r_inner)
		var c1 := Vector3(cos(a1) * r_inner, h_rim * 0.65, sin(a1) * r_inner)
		var b0 := Vector3(cos(a0) * r_outer, 0.0, sin(a0) * r_outer)
		var b1 := Vector3(cos(a1) * r_outer, 0.0, sin(a1) * r_outer)
		# Inner recessed iron plate (clockwise from +Y above -> visible front-face!)
		gst.set_color(iron_dark)
		gst.set_normal(Vector3.UP)
		gst.add_vertex(Vector3(0.0, h_rim * 0.72, 0.0))
		gst.add_vertex(c0)
		gst.add_vertex(c1)
		# Outer raised iron collar ring (clockwise from +Y above!)
		gst.set_color(iron_rim)
		gst.set_normal(Vector3.UP)
		gst.add_vertex(c0)
		gst.add_vertex(p0)
		gst.add_vertex(p1)
		gst.add_vertex(c0)
		gst.add_vertex(p1)
		gst.add_vertex(c1)
		# Beveled side lip
		var n_out := Vector3(cos(0.5 * (a0 + a1)), 0.25, sin(0.5 * (a0 + a1))).normalized()
		gst.set_color(iron_dark)
		gst.set_normal(n_out)
		gst.add_vertex(p0)
		gst.add_vertex(b0)
		gst.add_vertex(b1)
		gst.add_vertex(p0)
		gst.add_vertex(b1)
		gst.add_vertex(p1)
	# Iconic NYC cross-ribbed iron grate bars across center plate
	for bar_i in range(-2, 3):
		var z_off: float = float(bar_i) * 0.14
		var half_x: float = sqrt(maxf(0.04, r_inner * r_inner - z_off * z_off)) * 0.92
		var bw: float = 0.032
		var by: float = h_rim + 0.005
		var v0 := Vector3(-half_x, by, z_off - bw)
		var v1 := Vector3( half_x, by, z_off - bw)
		var v2 := Vector3( half_x, by, z_off + bw)
		var v3 := Vector3(-half_x, by, z_off + bw)
		gst.set_color(iron_rim)
		gst.set_normal(Vector3.UP)
		gst.add_vertex(v0)
		gst.add_vertex(v1)
		gst.add_vertex(v2)
		gst.add_vertex(v0)
		gst.add_vertex(v2)
		gst.add_vertex(v3)
	var grate_mesh := gst.commit()
	var grate_mat := StandardMaterial3D.new()
	grate_mat.vertex_color_use_as_albedo = true
	grate_mat.metallic = 0.58
	grate_mat.roughness = 0.52
	grate_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var grates_root := Node3D.new()
	grates_root.name = "NYCSteamingManholes"
	parent.add_child(grates_root)
	for gi in range(manhole_positions.size()):
		var gmi := MeshInstance3D.new()
		gmi.name = "NYCManholeGrate_%02d" % gi
		gmi.mesh = grate_mesh
		gmi.material_override = grate_mat
		gmi.position = manhole_positions[gi]
		gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		grates_root.add_child(gmi)
	_manhole_grate_count = manhole_positions.size()

	# 2. Faceted matte low-poly toon steam puff ArrayMesh (octahedral diamond puff, ZERO SphereMesh!)
	var pst := SurfaceTool.new()
	pst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v_top := Vector3(0.0, 0.52, 0.0)
	var v_bot := Vector3(0.0, -0.44, 0.0)
	var ring_pts: Array[Vector3] = []
	for k in range(6):
		var ang: float = float(k) * TAU / 6.0
		var rad: float = 0.58 if (k % 2 == 0) else 0.48
		ring_pts.append(Vector3(cos(ang) * rad, 0.04 if (k % 2 == 0) else -0.04, sin(ang) * rad))
	for k in range(6):
		var a: Vector3 = ring_pts[k]
		var b: Vector3 = ring_pts[(k + 1) % 6]
		var nt := (b - v_top).cross(a - v_top).normalized()
		pst.set_normal(nt)
		pst.add_vertex(v_top)
		pst.add_vertex(a)
		pst.add_vertex(b)
		var nb := (a - v_bot).cross(b - v_bot).normalized()
		pst.set_normal(nb)
		pst.add_vertex(v_bot)
		pst.add_vertex(b)
		pst.add_vertex(a)
	var puff_mesh := pst.commit()

	var steam_mat := ShaderMaterial.new()
	steam_mat.shader = _get_steam_gpu_shader()

	var puffs_per_grate := 9
	var total_puffs: int = manhole_positions.size() * puffs_per_grate
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "NYCSteamPlumes_MM"
	mmi.material_override = steam_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 90.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = puff_mesh
	mm.instance_count = total_puffs
	mmi.multimesh = mm
	mmi.custom_aabb = AABB(Vector3(-25.0, 0.0, -25.0), Vector3(50.0, 8.0, 50.0))
	grates_root.add_child(mmi)

	_manhole_steam_mmi = mmi
	_manhole_steam_puffs.clear()
	var idx_pf: int = 0
	for gi in range(manhole_positions.size()):
		var origin: Vector3 = manhole_positions[gi]
		for pi in range(puffs_per_grate):
			var phase_v: float = float(pi) / float(puffs_per_grate) + float(gi) * 0.21
			var spd_v: float = 0.34 + float((gi + pi) % 3) * 0.06
			var seed_v: float = float(gi * 11 + pi) * 0.73
			var max_h_v: float = 2.45 + float(pi % 3) * 0.42
			_manhole_steam_puffs.append({
				"origin": origin,
				"phase": phase_v,
				"speed": spd_v,
				"swirl_seed": seed_v,
				"max_h": max_h_v,
			})
			mm.set_instance_transform(idx_pf, Transform3D(Basis.IDENTITY, origin))
			mm.set_instance_custom_data(idx_pf, Color(phase_v, spd_v, seed_v, max_h_v))
			idx_pf += 1


func step_manhole_steam(delta: float) -> void:
	# Motion is now 100% GPU vertex-shader driven via TIME + INSTANCE_CUSTOM (0 CPU cost!).
	_manhole_steam_time += maxf(delta, 0.0)


func _build_leafy_street_trees(parent: Node3D, trees: Array, foliage_col: Color, is_hero_chunk: bool = true) -> void:
	var tree_a_packed := _load_glb_packed_scene(PROP_GLB_DIR + "nyc_leafy_tree_a.glb")
	var tree_b_packed := _load_glb_packed_scene(PROP_GLB_DIR + "nyc_leafy_tree_b.glb")

	var variants: Array[PackedScene] = []
	if tree_a_packed != null:
		variants.append(tree_a_packed)
	if tree_b_packed != null:
		variants.append(tree_b_packed)

	if not variants.is_empty():
		# Extract MeshInstance3D sub-parts from each real tree GLB and instance via MultiMesh!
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
				parts.append({
					"mesh": mi.mesh,
					"rel_xf": _relative_transform(temp_inst, mi),
					"mat_override": mi.material_override,
				})
			temp_inst.free()

			for p_idx in range(parts.size()):
				var part: Dictionary = parts[p_idx]
				var mmi := MultiMeshInstance3D.new()
				mmi.name = "StreetTreeGLB_V%d_Part%d_MM" % [v_idx, p_idx]
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = part["mesh"] as Mesh
				mm.instance_count = b_trees.size()
				var rel_xf: Transform3D = part["rel_xf"]

				for k in range(b_trees.size()):
					var entry: Dictionary = b_trees[k]
					var t_orig_i: int = int(entry["idx"])
					var td: Dictionary = entry["td"]
					var p2: Vector2 = td["pos"]
					var th: float = clampf(float(td["h"]), 5.2, 11.5)
					var sf: float = clampf(th / glb_h, 0.72, 1.32)
					var yaw: float = fmod(float(t_orig_i) * 2.39996, TAU)
					var tree_xf := Transform3D(
						Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sf),
						Vector3(p2.x, y_ground_off * sf, p2.y)
					)
					mm.set_instance_transform(k, tree_xf * rel_xf)

				mmi.multimesh = mm
				mmi.visibility_range_end = 260.0
				if not is_hero_chunk:
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if part["mat_override"] != null:
					mmi.material_override = part["mat_override"] as Material
				parent.add_child(mmi)
		return

	# Non-sphere branching procedural fallback (used ONLY if tree GLBs are not yet on disk)
	var trunk_mesh := _build_branching_trunk_mesh()
	var canopy_mesh := _build_multilobe_foliage_mesh()

	var trunk_mmi := MultiMeshInstance3D.new()
	trunk_mmi.name = "StreetTreeTrunks_MM"
	var trunk_mm := MultiMesh.new()
	trunk_mm.transform_format = MultiMesh.TRANSFORM_3D
	trunk_mm.mesh = trunk_mesh
	trunk_mm.instance_count = trees.size()
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color("#59473A")
	tmat.roughness = 0.92
	trunk_mmi.material_override = tmat
	trunk_mmi.multimesh = trunk_mm
	parent.add_child(trunk_mmi)

	var crown_mmi := MultiMeshInstance3D.new()
	crown_mmi.name = "StreetTreeCrowns_MM"
	var crown_mm := MultiMesh.new()
	crown_mm.transform_format = MultiMesh.TRANSFORM_3D
	crown_mm.use_colors = true
	crown_mm.mesh = canopy_mesh
	crown_mm.instance_count = trees.size()
	var cmat := StandardMaterial3D.new()
	cmat.vertex_color_use_as_albedo = true
	cmat.roughness = 0.88
	crown_mmi.material_override = cmat
	crown_mmi.multimesh = crown_mm
	parent.add_child(crown_mmi)

	var leaf_shades: Array[Color] = [
		foliage_col.darkened(0.08),
		Color("#4C6644"),
		Color("#5D7450"),
		Color("#687B56"),
		Color("#50694A"),
	]
	for i in range(trees.size()):
		var td: Dictionary = trees[i]
		var p2: Vector2 = td["pos"]
		var th: float = clampf(float(td["h"]), 4.5, 13.5)
		var sf: float = th / 7.5
		var yaw: float = fmod(float(i) * 2.39996, TAU)
		var xf := Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sf),
			Vector3(p2.x, 0.0, p2.y)
		)
		trunk_mm.set_instance_transform(i, xf)
		crown_mm.set_instance_transform(i, xf)
		crown_mm.set_instance_color(i, leaf_shades[i % leaf_shades.size()])


func _build_branching_trunk_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Flared main trunk + 3 upward splayed boughs (0..4.2m height)
	_emit_tapered_limb(st, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 2.7, 0.0), 0.30, 0.18, 7)
	_emit_tapered_limb(st, Vector3(0.0, 2.3, 0.0), Vector3(1.15, 4.2, 0.55), 0.14, 0.06, 6)
	_emit_tapered_limb(st, Vector3(0.0, 2.4, 0.0), Vector3(-1.05, 4.3, 0.65), 0.13, 0.06, 6)
	_emit_tapered_limb(st, Vector3(0.0, 2.5, 0.0), Vector3(0.10, 4.5, -1.15), 0.13, 0.06, 6)
	return st.commit()


func _build_multilobe_foliage_mesh() -> ArrayMesh:
	# Multi-lobe faceted organic canopy cluster (STRICTLY ZERO SphereMesh!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lobes: Array[Dictionary] = [
		{"c": Vector3(0.0, 5.5, 0.0), "r": Vector3(1.75, 1.35, 1.75), "shade": 1.04},
		{"c": Vector3(1.35, 4.65, 0.65), "r": Vector3(1.35, 1.05, 1.30), "shade": 0.96},
		{"c": Vector3(-1.25, 4.75, 0.72), "r": Vector3(1.30, 1.05, 1.28), "shade": 0.94},
		{"c": Vector3(0.12, 4.85, -1.30), "r": Vector3(1.35, 1.05, 1.25), "shade": 0.90},
		{"c": Vector3(-0.35, 6.25, -0.15), "r": Vector3(1.15, 0.92, 1.12), "shade": 1.08},
	]
	for lb in lobes:
		var c: Vector3 = lb["c"]
		var r: Vector3 = lb["r"]
		var sh: float = float(lb["shade"])
		_emit_faceted_foliage_cluster(st, c, r, Color(sh, sh, sh))
	return st.commit()


func _emit_faceted_foliage_cluster(st: SurfaceTool, center: Vector3, radii: Vector3, col: Color) -> void:
	# Octahedral + beveled 12-face organic foliage tuft
	var top := center + Vector3(0.0, radii.y, 0.0)
	var bot := center - Vector3(0.0, radii.y * 0.75, 0.0)
	var ring_n: int = 7
	var ring: Array[Vector3] = []
	for i in range(ring_n):
		var a: float = (float(i) / float(ring_n)) * TAU
		var jitter: float = 0.88 + 0.22 * sin(float(i) * 2.4)
		ring.append(center + Vector3(cos(a) * radii.x * jitter, 0.08 * radii.y * cos(float(i) * 1.7), sin(a) * radii.z * jitter))
	for i in range(ring_n):
		var p0 := ring[i]
		var p1 := ring[(i + 1) % ring_n]
		var n_up := (p0 - top).cross(p1 - top).normalized()
		if n_up.y < 0.0:
			n_up = -n_up
		_emit_tri_uv(st, top, p1, p0, Vector2(0.5, 0), Vector2(1, 1), Vector2(0, 1), n_up, col)
		var n_dn := (p1 - bot).cross(p0 - bot).normalized()
		if n_dn.y > 0.0:
			n_dn = -n_dn
		_emit_tri_uv(st, bot, p0, p1, Vector2(0.5, 1), Vector2(0, 0), Vector2(1, 0), n_dn, col.darkened(0.14))


func _emit_tapered_limb(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	r0: float,
	r1: float,
	segs: int
) -> void:
	var axis := (p1 - p0).normalized()
	var up_ref := Vector3.RIGHT if absf(axis.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var t1 := axis.cross(up_ref).normalized()
	var t2 := axis.cross(t1).normalized()
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var d0 := t1 * cos(a0) + t2 * sin(a0)
		var d1 := t1 * cos(a1) + t2 * sin(a1)
		var v0 := p0 + d0 * r0
		var v1 := p0 + d1 * r0
		var v2 := p1 + d1 * r1
		var v3 := p1 + d0 * r1
		var nrm := (d0 + d1).normalized()
		_emit_quad_uv(st, v0, v1, v2, v3, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), nrm, Color.WHITE)


# ---------------------------------------------------------------------------
# 4. Iconic Stylized NYC Yellow & Boro-Green Cabs (`nyc_yellow_cab.glb`)
# ---------------------------------------------------------------------------

func _get_cab_routes_for_chunk(this_chunk_id: String) -> Array[Dictionary]:
	match this_chunk_id:
		"nyc_wash_sq_0_0":
			return WSP_CAB_ROUTES
		"nyc_soho_north_0_1":
			return SOHO_CAB_ROUTES
		"nyc_west_village_-1_0":
			return WEST_VILLAGE_CAB_ROUTES
		"nyc_astor_place_1_0":
			return ASTOR_PLACE_CAB_ROUTES
		_:
			return []


func _build_nyc_cabs(parent: Node3D, this_chunk_id: String) -> int:
	var routes: Array[Dictionary] = _get_cab_routes_for_chunk(this_chunk_id)
	if routes.is_empty():
		return 0
	_ensure_tod_shared_materials()

	var cabs_root := Node3D.new()
	cabs_root.name = "NYCYellowCabs"
	parent.add_child(cabs_root)

	var cab_packed := _load_glb_packed_scene(PROP_GLB_DIR + "nyc_yellow_cab.glb")
	var spawned: int = 0

	for i in range(routes.size()):
		var rt: Dictionary = routes[i]
		var a: Vector2 = rt["a"]
		var b: Vector2 = rt["b"]
		var t0: float = float(rt["phase"])
		var p: Vector2 = a.lerp(b, t0)
		var dir2: Vector2 = (b - a).normalized()
		var yaw: float = atan2(dir2.x, dir2.y)
		var is_green: bool = bool(rt.get("green", false))

		var cab_root := Node3D.new()
		cab_root.name = "NYCCab_%s_%02d" % [this_chunk_id, i]
		cab_root.position = Vector3(p.x, 0.0, p.y)
		cab_root.rotation.y = yaw
		cabs_root.add_child(cab_root)

		var visual_node: Node3D = null
		var base_y: float = 0.0
		if cab_packed != null:
			var inst := cab_packed.instantiate() as Node3D
			if inst != null:
				inst.name = "CabGLB"
				cab_root.add_child(inst)
				var cmeshes: Array[MeshInstance3D] = []
				_collect_meshes_recursive(inst, cmeshes)
				var cb := _compute_local_aabb(inst, cmeshes)
				if cb.size.length() > 0.1:
					var long_axis: float = maxf(cb.size.x, cb.size.z)
					var sf: float = 1.0
					if long_axis < 3.0 or long_axis > 6.2:
						sf = 4.4 / maxf(long_axis, 0.1)
					inst.scale = Vector3.ONE * sf
					# Align long axis along +Z if exported along +X
					if cb.size.x > cb.size.z * 1.2:
						inst.rotation.y = PI * 0.5
					base_y = -cb.position.y * sf
					inst.position.y = base_y
				var is_hero_cab: bool = (this_chunk_id == "nyc_wash_sq_0_0")
				for cmi in cmeshes:
					cmi.visibility_range_end = 210.0
					if not is_hero_cab:
						cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				# Tint select outer-borough Boro-Green cab cleanly on paint surface only
				if is_green:
					for cmi in cmeshes:
						if cmi.mesh == null:
							continue
						for si in range(cmi.mesh.get_surface_count()):
							var sm := cmi.get_active_material(si)
							if sm is StandardMaterial3D and sm.resource_name.to_lower().contains("yellow"):
								var gmat := (sm as StandardMaterial3D).duplicate() as StandardMaterial3D
								gmat.albedo_color = Color("#769A58")
								cmi.set_surface_override_material(si, gmat)
				visual_node = inst
		if visual_node == null:
			visual_node = _build_fallback_nyc_cab(cab_root, is_green)
			base_y = 0.0

		# Attach glowing twin warm-white headlights & asphalt light cones (illuminated in Sunset & Twilight!)
		var hl_nodes: Array[Node3D] = _attach_cab_headlights(cab_root)
		_tod_cab_headlights.append({
			"chunk_id": this_chunk_id,
			"nodes": hl_nodes,
		})

		_cabs.append({
			"chunk_id": this_chunk_id,
			"node": cab_root,
			"visual": visual_node,
			"base_y": base_y,
			"a": a,
			"b": b,
			"length": a.distance_to(b),
			"speed": float(rt["speed"]),
			"t": t0,
		})
		spawned += 1

	return spawned


func _attach_cab_headlights(cab_root: Node3D) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var active_now: bool = (_current_time_of_day == "sunset" or _current_time_of_day == "twilight")
	for sx in [-0.66, 0.66]:
		# Bright warm headlight lens bulb at front bumper (+Z = +2.32m)
		var lens := MeshInstance3D.new()
		lens.name = "CabHeadlightLens"
		var lsph := SphereMesh.new()
		lsph.radius = 0.14
		lsph.height = 0.24
		lsph.radial_segments = 8
		lsph.rings = 4
		lens.mesh = lsph
		lens.position = Vector3(sx, 0.62, 2.30)
		lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lens.material_override = _tod_headlight_lens_mat
		lens.visible = active_now
		cab_root.add_child(lens)
		out.append(lens)

		# Sleek subtle translucent asphalt headlight beam projecting 2.4m forward
		var cone := MeshInstance3D.new()
		cone.name = "CabHeadlightBeam"
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.08
		cyl.bottom_radius = 0.36
		cyl.height = 2.4
		cyl.radial_segments = 10
		cyl.cap_top = false
		cyl.cap_bottom = false
		cone.mesh = cyl
		cone.position = Vector3(sx, 0.38, 3.45)
		cone.rotation_degrees = Vector3(96.0, 0.0, 0.0)
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cone.material_override = _tod_headlight_cone_mat
		cone.visible = active_now
		cab_root.add_child(cone)
		out.append(cone)
	return out


func _build_fallback_nyc_cab(parent: Node3D, is_green: bool) -> Node3D:
	var vis := Node3D.new()
	vis.name = "CabFallback"
	parent.add_child(vis)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color("#749E62") if is_green else Color("#D9A736")
	body_mat.roughness = 0.34
	body_mat.metallic = 0.15
	body_mat.clearcoat_enabled = true
	body_mat.clearcoat = 0.65

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color("#2C3844")
	glass_mat.roughness = 0.12
	glass_mat.metallic = 0.35

	var wheel_mat := StandardMaterial3D.new()
	wheel_mat.albedo_color = Color("#24272B")
	wheel_mat.roughness = 0.85

	var sign_mat := StandardMaterial3D.new()
	sign_mat.albedo_color = Color("#FFF4CF")
	sign_mat.emission_enabled = true
	sign_mat.emission = Color("#FFE49C")
	sign_mat.emission_energy_multiplier = 0.9

	# Lower chassis
	var chassis := MeshInstance3D.new()
	var cbox := BoxMesh.new()
	cbox.size = Vector3(1.86, 0.66, 4.35)
	chassis.mesh = cbox
	chassis.position = Vector3(0.0, 0.58, 0.0)
	chassis.material_override = body_mat
	vis.add_child(chassis)

	# Upper greenhouse cabin + tinted glass band
	var cabin := MeshInstance3D.new()
	var gbox := BoxMesh.new()
	gbox.size = Vector3(1.68, 0.58, 2.25)
	cabin.mesh = gbox
	cabin.position = Vector3(0.0, 1.18, -0.12)
	cabin.material_override = glass_mat
	vis.add_child(cabin)

	var roof := MeshInstance3D.new()
	var rbox := BoxMesh.new()
	rbox.size = Vector3(1.62, 0.10, 2.05)
	roof.mesh = rbox
	roof.position = Vector3(0.0, 1.50, -0.12)
	roof.material_override = body_mat
	vis.add_child(roof)

	# Iconic NYC roof taxi medallion light
	var sign_mi := MeshInstance3D.new()
	var sbox := BoxMesh.new()
	sbox.size = Vector3(0.68, 0.22, 0.26)
	sign_mi.mesh = sbox
	sign_mi.position = Vector3(0.0, 1.66, -0.05)
	sign_mi.material_override = sign_mat
	vis.add_child(sign_mi)

	# 4 wheels grounded cleanly at y = 0.0
	for wx in [-0.90, 0.90]:
		for wz in [-1.32, 1.32]:
			var wh := MeshInstance3D.new()
			var wcyl := CylinderMesh.new()
			wcyl.top_radius = 0.34
			wcyl.bottom_radius = 0.34
			wcyl.height = 0.24
			wcyl.radial_segments = 12
			wh.mesh = wcyl
			wh.rotation_degrees = Vector3(0.0, 0.0, 90.0)
			wh.position = Vector3(wx, 0.34, wz)
			wh.material_override = wheel_mat
			vis.add_child(wh)

	return vis


# ---------------------------------------------------------------------------
# 5. True Stitched Shared-Vertex NavigationRegion3D (P1-2)
# ---------------------------------------------------------------------------

func _build_walkable_navigation(
	parent: Node3D,
	this_chunk_id: String,
	zones_arr: Array,
	offset_xz: Vector2
) -> Dictionary:
	var region := NavigationRegion3D.new()
	region.name = "WalkableZonesNavRegion_%s" % this_chunk_id
	var nav_mesh := NavigationMesh.new()

	# Decompose 4m-grid walkable_zones into shared-vertex grid quads (ZERO T-junctions!)
	# Adjacent zones share EXACT vertex indices so NavigationServer3D stitches every border!
	var cell_m: float = 4.0
	var vert_map: Dictionary = {}  # "ix_iz" -> int vertex index
	var verts := PackedVector3Array()
	var polys: Array[PackedInt32Array] = []
	var edge_counts: Dictionary = {}  # "minV_maxV" -> int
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

		# Store unified world-space walkable rect for multi-chunk queries
		walkable_zone_rects.append(Rect2(min_x + offset_xz.x, min_z + offset_xz.y, max_x - min_x, max_z - min_z))

		# Split along exact 4m grid (or 0.5m quantized endpoints if non-4m-multiple)
		var xs := _grid_split_coords(min_x, max_x, cell_m)
		var zs := _grid_split_coords(min_z, max_z, cell_m)
		for xi in range(xs.size() - 1):
			var x0: float = xs[xi]
			var x1: float = xs[xi + 1]
			for zi in range(zs.size() - 1):
				var z0: float = zs[zi]
				var z1: float = zs[zi + 1]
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

	nav_regions[this_chunk_id] = region
	if nav_region == null or this_chunk_id == "nyc_wash_sq_0_0":
		nav_region = region

	_nav_unique_vertices += verts.size()
	_nav_stitched_edges += stitched_edges
	_nav_total_polygons += poly_count

	return {
		"polygons": poly_count,
		"unique_vertices": verts.size(),
		"stitched_edges": stitched_edges,
	}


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


func _get_or_add_nav_vertex(
	verts: PackedVector3Array,
	vert_map: Dictionary,
	x: float,
	z: float
) -> int:
	# Quantize to 0.5m integer keys so adjacent cells share identical indices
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


# ---------------------------------------------------------------------------
# Geometry & SurfaceTool Helpers (Verified Clockwise Front-Face Winding!)
# ---------------------------------------------------------------------------

func _emit_tri_uv(
	st: SurfaceTool,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	uv0: Vector2,
	uv1: Vector2,
	uv2: Vector2,
	nrm: Vector3,
	col: Color
) -> void:
	st.set_normal(nrm)
	st.set_color(col)
	# Godot 4 front-face winding has (v2 - v0).cross(v1 - v0) aligned with outward normal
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
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	v3: Vector3,
	uv0: Vector2,
	uv1: Vector2,
	uv2: Vector2,
	uv3: Vector2,
	nrm: Vector3,
	col: Color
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
	# When signed_area < 0 (canonical CCW top-down in X-east/Z-south), outward normal is (-dz, +dx).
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


# ---------------------------------------------------------------------------
# 6. Dynamic Manhattan Time-of-Day Atmosphere (Morning / Noon / Sunset / Twilight)
# ---------------------------------------------------------------------------

func get_time_of_day() -> String:
	return _current_time_of_day


func cycle_time_of_day(
	world_env: WorldEnvironment = null,
	sun: DirectionalLight3D = null
) -> String:
	## Advance cleanly through Manhattan Time-of-Day presets:
	##   noon -> morning -> sunset -> twilight -> noon
	var idx: int = TIME_OF_DAY_PRESETS.find(_current_time_of_day)
	var next_preset: String = TIME_OF_DAY_PRESETS[(idx + 1) % TIME_OF_DAY_PRESETS.size()]
	apply_time_of_day(next_preset, world_env, sun)
	return _current_time_of_day


func apply_time_of_day(
	preset: String,
	world_env: WorldEnvironment = null,
	sun: DirectionalLight3D = null
) -> Dictionary:
	## Apply one of 4 museum-grade Manhattan Time-of-Day lighting & emissive presets:
	##   - "noon":     Crisp sunlit Manhattan afternoon azure sky & ACES contrast
	##   - "morning":  Low eastern golden shafts with cool lavender shadows
	##   - "sunset":   Dramatic Manhattanhenge Golden Hour (#F0A474 horizon, long shadows, glowing lamps)
	##   - "twilight": Magical NYC Blue-Hour Twilight (#233A63 sky, warm glowing apartment windows,
	##                 lit streetlamp halos, glowing subway entrance globes & yellow cab headlights!)
	var norm: String = preset.strip_edges().to_lower()
	if not TIME_OF_DAY_PRESETS.has(norm):
		norm = "noon"
	_current_time_of_day = norm
	_ensure_tod_shared_materials()

	var cfg: Dictionary = _get_time_of_day_config(norm)

	# 1. Update DirectionalLight3D sun angle, tint & energy (if supplied)
	if sun != null and is_instance_valid(sun):
		sun.rotation_degrees = cfg["sun_rot_deg"]
		sun.light_color = cfg["sun_color"]
		sun.light_energy = float(cfg["sun_energy"])

	# 2. Update WorldEnvironment procedural sky, ambient fill, fog & ACES exposure (if supplied)
	if world_env != null and is_instance_valid(world_env) and world_env.environment != null:
		var env: Environment = world_env.environment
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_sky_contribution = float(cfg.get("sky_contrib", 0.46))
		env.ambient_light_color = cfg["ambient_color"]
		env.ambient_light_energy = float(cfg["ambient_energy"])
		env.tonemap_exposure = float(cfg["exposure"])
		env.fog_enabled = true
		env.fog_light_color = cfg["fog_color"]
		env.fog_density = float(cfg["fog_density"])
		# Keep clean calibrated bloom (subtle warm shimmer on Sunset/Twilight, crisp Day)
		var is_glow_tod: bool = (_current_time_of_day == "sunset" or _current_time_of_day == "twilight")
		env.glow_enabled = is_glow_tod
		env.glow_intensity = 0.22 if is_glow_tod else 0.0
		env.glow_bloom = 0.06 if is_glow_tod else 0.0
		env.glow_hdr_threshold = 1.24
		PainterlyAtmoCls.apply_painterly_sky(
			env,
			_current_time_of_day,
			cfg["sky_top"],
			cfg["sky_horizon"],
			cfg["ground_bottom"],
			cfg["ground_horizon"],
			cfg["fog_color"]
		)

	# 3. Synchronize apartment window emission, streetlamp halos, subway globes, cab headlights & fountain water!
	_sync_tod_materials_to_state()
	var h_ring := get_node_or_null("NYCHorizonRing")
	if h_ring != null and h_ring.has_method("apply_time_of_day"):
		h_ring.call("apply_time_of_day", _current_time_of_day, world_env)
	elif world_env != null and is_instance_valid(world_env) and world_env.environment != null:
		HorizonRingCls.apply_horizon_fog_to_environment(world_env.environment, "nyc_manhattan_lower", _current_time_of_day)

	return {
		"preset": _current_time_of_day,
		"label": String(cfg["label"]),
		"window_emission_energy": float(cfg["window_energy"]),
		"lamp_glow_active": bool(cfg["lamps_on"]),
		"cab_headlights_active": bool(cfg["headlights_on"]),
		"lamps_tracked": _tod_lamp_glows.size(),
		"subway_entrances_tracked": _tod_subway_glows.size(),
		"cabs_tracked": _tod_cab_headlights.size(),
	}


func _ensure_nyc_horizon_ring(inner_r: float = 310.0) -> void:
	## 360° Seamless Lower Manhattan Horizon Ring (Empire State, One WTC,
	## Chrysler, Hudson/East River waterfront aprons & outer NYC blocks in 2 batched draw calls!).
	var existing := get_node_or_null("NYCHorizonRing")
	if existing != null and is_instance_valid(existing):
		return
	var ring := HorizonRingCls.new()
	ring.name = "NYCHorizonRing"
	ring.position = Vector3(0.0, 0.0, 56.0)
	add_child(ring)
	ring.build_for_city("nyc_manhattan_lower", inner_r)
	ring.apply_time_of_day(_current_time_of_day, null)


func get_horizon_ring() -> Node3D:
	return get_node_or_null("NYCHorizonRing") as Node3D


func _get_time_of_day_config(preset: String) -> Dictionary:
	match preset:
		"morning":
			return {
				"label": "CRISP MORNING",
				"sun_rot_deg": Vector3(-24.0, -56.0, 0.0),
				"sun_color": Color("#FFE6C2"),
				"sun_energy": 1.12,
				"sky_top": Color("#558BC8"),
				"sky_horizon": Color("#E0D2C4"),
				"sky_curve": 0.18,
				"ground_bottom": Color("#74737D"),
				"ground_horizon": Color("#C0BAC4"),
				"ambient_color": Color("#888CB4"),
				"ambient_energy": 0.46,
				"exposure": 0.95,
				"fog_color": Color("#D8CFC6"),
				"fog_density": 0.00125,
				"window_energy": 0.0,
				"window_color": Color("#FFD699"),
				"lamps_on": false,
				"lamp_energy": 0.25,
				"subway_energy": 0.55,
				"headlights_on": false,
				"headlight_alpha": 0.0,
				"water_reflect": Color(0.66, 0.72, 0.80, 1.0),
			}
		"sunset":
			return {
				"label": "MANHATTANHENGE SUNSET",
				"sun_rot_deg": Vector3(-22.0, 128.0, 0.0),
				"sun_color": Color("#FFBC7E"),
				"sun_energy": 1.34,
				"sky_top": Color("#405896"),
				"sky_horizon": Color("#EEAA7A"),
				"sky_curve": 0.16,
				"ground_bottom": Color("#68565C"),
				"ground_horizon": Color("#CA927A"),
				"ambient_color": Color("#BA949E"),
				"ambient_energy": 0.62,
				"sky_contrib": 0.30,
				"exposure": 0.98,
				"fog_color": Color("#E2AA82"),
				"fog_density": 0.00120,
				"window_energy": 0.72,
				"window_color": Color("#FFC47A"),
				"lamps_on": true,
				"lamp_energy": 1.75,
				"subway_energy": 1.50,
				"headlights_on": true,
				"headlight_alpha": 0.055,
				"water_reflect": Color(0.82, 0.64, 0.52, 1.0),
			}
		"twilight":
			return {
				"label": "BLUE-HOUR TWILIGHT",
				"sun_rot_deg": Vector3(-42.0, 48.0, 0.0),
				"sun_color": Color("#A4C6F6"),
				"sun_energy": 0.88,
				"sky_top": Color("#1E3668"),
				"sky_horizon": Color("#456CA8"),
				"sky_curve": 0.22,
				"ground_bottom": Color("#2E4060"),
				"ground_horizon": Color("#4B648E"),
				"ambient_color": Color("#7EA2E6"),
				"ambient_energy": 0.92,
				"sky_contrib": 0.20,
				"exposure": 1.12,
				"fog_color": Color("#3F5E94"),
				"fog_density": 0.00120,
				"window_energy": 1.15,
				"window_color": Color("#FFC97A"),
				"lamps_on": true,
				"lamp_energy": 2.60,
				"subway_energy": 2.20,
				"headlights_on": true,
				"headlight_alpha": 0.085,
				"water_reflect": Color(0.32, 0.50, 0.78, 1.0),
			}
		_:
			return {
				"label": "CRISP NOON",
				"sun_rot_deg": Vector3(-42.0, 34.0, 0.0),
				"sun_color": Color("#FFF5DC"),
				"sun_energy": 1.28,
				"sky_top": Color("#1F62D4"),
				"sky_horizon": Color("#FDF2D8"),
				"sky_curve": 0.22,
				"ground_bottom": Color("#5C6C86"),
				"ground_horizon": Color("#A8C4F2"),
				"ambient_color": Color("#86A2DC"),
				"ambient_energy": 0.50,
				"exposure": 0.98,
				"fog_color": Color("#A8C4F2"),
				"fog_density": 0.00088,
				"window_energy": 0.0,
				"window_color": Color("#FFCC80"),
				"lamps_on": false,
				"lamp_energy": 0.15,
				"subway_energy": 0.45,
				"headlights_on": false,
				"headlight_alpha": 0.0,
				"water_reflect": Color(0.76, 0.91, 1.0, 1.0),
			}


func _ensure_tod_shared_materials() -> void:
	if _tod_lamp_halo_mat == null:
		_tod_lamp_halo_mat = StandardMaterial3D.new()
		_tod_lamp_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_tod_lamp_halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_tod_lamp_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tod_lamp_halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_tod_lamp_halo_mat.albedo_color = Color(1.0, 0.78, 0.42, 0.36)
		_tod_lamp_halo_mat.emission_enabled = true
		_tod_lamp_halo_mat.emission = Color("#FFCA74")
		_tod_lamp_halo_mat.emission_energy_multiplier = 2.0

	if _tod_subway_halo_mat == null:
		_tod_subway_halo_mat = StandardMaterial3D.new()
		_tod_subway_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_tod_subway_halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_tod_subway_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tod_subway_halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_tod_subway_halo_mat.albedo_color = Color(0.45, 0.98, 0.68, 0.32)
		_tod_subway_halo_mat.emission_enabled = true
		_tod_subway_halo_mat.emission = Color("#5CF29B")
		_tod_subway_halo_mat.emission_energy_multiplier = 1.8

	if _tod_headlight_lens_mat == null:
		_tod_headlight_lens_mat = StandardMaterial3D.new()
		_tod_headlight_lens_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tod_headlight_lens_mat.albedo_color = Color("#FFF4D4")
		_tod_headlight_lens_mat.emission_enabled = true
		_tod_headlight_lens_mat.emission = Color("#FFF0C2")
		_tod_headlight_lens_mat.emission_energy_multiplier = 3.2

	if _tod_headlight_cone_mat == null:
		_tod_headlight_cone_mat = StandardMaterial3D.new()
		_tod_headlight_cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_tod_headlight_cone_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_tod_headlight_cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tod_headlight_cone_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_tod_headlight_cone_mat.cull_mode = BaseMaterial3D.CULL_BACK
		_tod_headlight_cone_mat.albedo_color = Color(1.0, 0.93, 0.72, 0.085)


func _sync_tod_materials_to_state() -> void:
	_ensure_tod_shared_materials()
	var cfg: Dictionary = _get_time_of_day_config(_current_time_of_day)
	var win_energy: float = float(cfg["window_energy"])
	var win_col: Color = cfg["window_color"]
	var lamps_on: bool = bool(cfg["lamps_on"])
	var lamp_e: float = float(cfg["lamp_energy"])
	var sub_e: float = float(cfg["subway_energy"])
	var hl_on: bool = bool(cfg["headlights_on"])
	var hl_alpha: float = float(cfg["headlight_alpha"])

	# 1. Warm amber glowing apartment windows strictly on window glass panes of all NYC facade styles!
	for style_k in STYLE_TEXTURE_STEMS.keys():
		var mat_key: String = "facade_" + String(style_k)
		if not _mat_cache.has(mat_key):
			continue
		var fmat: StandardMaterial3D = _mat_cache[mat_key] as StandardMaterial3D
		if fmat == null:
			continue
		if win_energy > 0.01:
			var wtex := _get_or_build_window_emission_texture(String(style_k))
			fmat.emission_enabled = true
			fmat.emission = win_col
			fmat.emission_energy_multiplier = win_energy
			if wtex != null:
				fmat.emission_texture = wtex
				fmat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		else:
			fmat.emission_enabled = false
			fmat.emission_energy_multiplier = 0.0

	# 2. Streetlamp warm sodium/LED glow orbs
	_tod_lamp_halo_mat.albedo_color = Color(1.0, 0.78, 0.42, 0.42 if _current_time_of_day == "twilight" else 0.24)
	_tod_lamp_halo_mat.emission_energy_multiplier = lamp_e
	for lg in _tod_lamp_glows:
		var orb: Node3D = lg.get("orb", null)
		if orb != null and is_instance_valid(orb):
			orb.visible = lamps_on

	# 3. Subway entrance green/white globe glow halos
	_tod_subway_halo_mat.albedo_color = Color(0.45, 0.98, 0.68, 0.36 if _current_time_of_day == "twilight" else 0.20)
	_tod_subway_halo_mat.emission_energy_multiplier = sub_e
	for sg in _tod_subway_glows:
		var orbs: Array = sg.get("orbs", [])
		for gorb in orbs:
			if gorb != null and is_instance_valid(gorb):
				(gorb as Node3D).visible = lamps_on

	# 4. Yellow cab headlights & translucent beam cones
	_tod_headlight_cone_mat.albedo_color = Color(1.0, 0.93, 0.72, hl_alpha)
	_tod_headlight_lens_mat.emission_energy_multiplier = 3.4 if _current_time_of_day == "twilight" else 2.2
	for hl in _tod_cab_headlights:
		var hnodes: Array = hl.get("nodes", [])
		for hn in hnodes:
			if hn != null and is_instance_valid(hn):
				(hn as Node3D).visible = hl_on

	# 5. Washington Square Fountain water sky-reflection tint & sunlit rainbow visibility
	if _tod_fountain_water_mat != null and is_instance_valid(_tod_fountain_water_mat):
		_tod_fountain_water_mat.set_shader_parameter("sky_reflect_color", cfg["water_reflect"])
	if _tod_fountain_rainbow_mi != null and is_instance_valid(_tod_fountain_rainbow_mi):
		_tod_fountain_rainbow_mi.visible = (_current_time_of_day != "twilight")


static func _get_or_build_window_emission_texture(style: String) -> ImageTexture:
	## Synthesize a crisp apartment-window emission mask directly from each NYC facade's
	## baked PBR roughness map (glass panes have roughness 0.10..0.15 vs masonry 0.74..0.90!).
	## Deterministically lights ~64% of window bays in warm varied Manhattan tungsten/amber tones.
	if _window_emission_tex_cache.has(style):
		return _window_emission_tex_cache[style] as ImageTexture

	var stem: String = String(STYLE_TEXTURE_STEMS.get(style, "limestone_civic_facade"))
	var rgh_path: String = "%s%s_roughness.png" % [TEXTURE_DIR, stem]
	if not FileAccess.file_exists(rgh_path):
		return null
	var bytes := FileAccess.get_file_as_bytes(rgh_path)
	if bytes.is_empty():
		return null
	var rgh_img := Image.new()
	if rgh_img.load_png_from_buffer(bytes) != OK:
		return null

	var sz: int = 128
	rgh_img.resize(sz, sz, Image.INTERPOLATE_NEAREST)
	var em_img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var rows: int = 4 if style == "modern_midrise" else 3
	var cols: int = 4
	var style_seed: int = abs(style.hash()) % 997

	var warm_tones: Array[Color] = [
		Color(1.00, 0.78, 0.44),  # Warm tungsten lamp
		Color(1.00, 0.86, 0.58),  # Cozy living-room cream
		Color(0.96, 0.66, 0.34),  # Deep amber candlelight
		Color(0.92, 0.88, 0.74),  # Crisp warm-white studio
	]

	for y in range(sz):
		var cell_y: int = clampi((y * rows) / sz, 0, rows - 1)
		var local_v: float = fmod(float(y * rows) / float(sz), 1.0)
		# Subtle interior ceiling-to-floor vertical gradient inside each lit apartment window
		var v_grad: float = 0.78 + 0.22 * (1.0 - local_v)
		for x in range(sz):
			var r_val: float = rgh_img.get_pixel(x, y).r
			if r_val < 0.32:
				var cell_x: int = clampi((x * cols) / sz, 0, cols - 1)
				var h_key: int = ((cell_x + 1) * 73 + (cell_y + 1) * 151 + style_seed) % 100
				if h_key < 66:
					var tone: Color = warm_tones[h_key % warm_tones.size()]
					em_img.set_pixel(x, y, Color(tone.r * v_grad, tone.g * v_grad, tone.b * v_grad))
				else:
					em_img.set_pixel(x, y, Color(0.06, 0.08, 0.14))
			else:
				em_img.set_pixel(x, y, Color.BLACK)

	em_img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(em_img)
	_window_emission_tex_cache[style] = tex
	return tex
