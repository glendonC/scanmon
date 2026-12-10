class_name LondonCityBuilder
extends Node3D
## Third Global City World Builder: LONDON - SOHO & CHINATOWN COURTYARD (`london_soho`).
##
## Global City Scaling - mirrors Tokyo Shibuya's clean, mobile-lean architecture
## so `WorldCitySwitcher` can drop London in cleanly with zero greybox and strict Tier-A
## Reaction Graph parity:
##  - Wide ±24 m pedestrian **Soho & Chinatown Courtyard** paved in wet-sheen granite setts
##    (`london_cobblestone` PBR), framed North by the ornate crimson/jade/gold **Chinatown
##    Paifang Gate** leading up lantern-draped **Gerrard Street**, flanked East/West by
##    glowing **Victorian Corner Pubs** & **Georgian Soho Townhouses**, and bordered South
##    by **Shaftesbury Avenue** with crisp British `"LOOK RIGHT"` crossings & Belisha beacons;
##  - 40 multi-surface 64 m sub-chunked London buildings (Victorian pubs with mahogany/brass
##    ground floors + Georgian red/ochre brick upper floors + Welsh slate mansard roofs &
##    chimney stacks, Chinatown shophouses, and West End Portland stone theatres) with exact
##    convex colliders (ZERO walkable-zone overlaps!);
##  - 34 interactive `WorldProp`s synced 1:1 with `ReactionGraph.PropNode`:
##      * 2 Chinatown Paifang Gates (`MAT_RESONANT`, open walkable 5.1 m central span)
##      * 6 Iconic K6 Red Telephone Boxes (`MAT_FERROUS | MAT_BRITTLE`, warm amber interior)
##      * 6 Soho Pressurized Fire Standpipes (`MAT_PRESSURIZED_WATER | MAT_FERROUS`)
##      * 12 Fluted Victorian Cast-Iron Streetlamps (`MAT_FERROUS`)
##      * 8 Oak & Cast-Iron Pub Planter-Benches w/ Red Geraniums (`MAT_BRITTLE`)
##  - 4 cruising Red **London Double-Decker Buses** (`london_double_decker_bus.glb`) +
##    6 cruising **London Black Hackney Cabs** (`london_black_cab.glb`) on UK left-hand lanes;
##  - 45 gently swaying overhead Gerrard St red Chinese silk lanterns;
##  - 12 strolling rigged 3D Londoners (`PedestrianCrowd` using `nyc_pedestrian.glb`, ZERO capsules!)
##    dressed in tailored trenchcoat/navy/burgundy/tweed/racing-green London outerwear;
##  - Dynamic `apply_lighting()` presets (`noon`, `morning`, `sunset`, `twilight`) featuring
##    **Magical Rainy London Pub-Glow Twilight**: luminous misty indigo blue-hour sky (never
##    pitch black!), glowing pub & flat windows, crimson Chinatown lantern halos, slick wet
##    cobblestone reflections, and a mobile-safe MultiMesh of 160 crisp diagonal raindrops!

const RG = preload("res://sim_core/reaction_graph.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const PedCrowdCls = preload("res://world/pedestrian_crowd.gd")
const HorizonRingCls = preload("res://world/city_horizon_ring.gd")
const PainterlyAtmoCls = preload("res://world/painterly_atmosphere.gd")

const CITY_ID: String = "london_soho"
const LONDON_CHUNK_PATH: String = "res://assets/world/london/london_soho_0_0.world_chunk.v1.json"
const LONDON_MANIFEST_PATH: String = "res://assets/world/london/london_manifest.v1.json"
const LONDON_TEXTURE_DIR: String = "res://assets/world/london/textures/"
const LONDON_PROP_DIR: String = "res://assets/world/london/props/"

const DRIZZLE_DROP_COUNT: int = 160
const PEDESTRIAN_COUNT: int = 12

# Honed warm Yorkstone paving ring tones (low-contrast matte, never flat-white!)
const YORKSTONE_RING_COLOR: Color = Color(0.70, 0.68, 0.64)
const YORKSTONE_OUTER_RING_COLOR: Color = Color(0.64, 0.62, 0.58)

# 4 Distinct London Soho Storefront Fascias (ZERO neighboring duplicate pub signs!)
const LONDON_FASCIA_NAMES: Array[String] = [
	"THE CROWN SOHO PUB",
	"WARDOUR ST. BOOKS",
	"CHINATOWN TEA HOUSE",
	"SOHO VINYL & BRASS",
]
const LONDON_FASCIA_FILES: Array[String] = [
	"london_fascia_crown_pub.png",
	"london_fascia_wardour_books.png",
	"london_fascia_chinatown_tea.png",
	"london_fascia_soho_vinyl.png",
]
const LONDON_FASCIA_MAP: Dictionary = {
	"soho_crown_pub_west_n": 0,     # THE CROWN SOHO PUB (matches Priya's home pub!)
	"soho_french_house_pub_sw": 1,  # WARDOUR ST. BOOKS
	"chinatown_corner_pub_nw": 2,   # CHINATOWN TEA HOUSE
	"chinatown_corner_pub_ne": 1,   # WARDOUR ST. BOOKS
	"soho_coach_horses_pub_en": 3,  # SOHO VINYL & BRASS
	"soho_dog_duck_pub_se": 2,      # CHINATOWN TEA HOUSE
	"chinatown_shophouse_w1": 3,    # SOHO VINYL & BRASS
	"chinatown_shophouse_e1": 2,    # CHINATOWN TEA HOUSE
}

# Tailored London Soho pedestrian wardrobe (Burberry trench, Savile Row navy, burgundy, Harris tweed)
const LONDON_COAT_PALETTE: Array[Color] = [
	Color("#C2AE8C"),  # Classic London camel trenchcoat
	Color("#222D40"),  # Savile Row midnight navy overcoat
	Color("#6A2832"),  # Soho deep burgundy wool coat
	Color("#5B4E3E"),  # Harris tweed warm herringbone brown
	Color("#243B2E"),  # Heritage British racing-green waxed jacket
	Color("#34383E"),  # West End charcoal Crombie coat
	Color("#7D6952"),  # Regent Street stone mac
	Color("#4B3B47"),  # Covent Garden muted plum coat
]

static var _tex_cache: Dictionary = {}  # res_path -> ImageTexture
static var _mat_cache: Dictionary = {}  # cache_key -> StandardMaterial3D
static var _glb_cache: Dictionary = {}  # res_path -> PackedScene

var active_lighting_preset: String = "noon"
var auto_step_world: bool = false

var london_root: Node3D = null
var london_pedestrians: PedCrowdCls = null
var nav_region: NavigationRegion3D = null
var _horizon_ring: HorizonRingCls = null

var world_props: Dictionary = {}  # prop_id -> WorldProp
var walkable_zone_rects: Array[Rect2] = []
var subchunk_nodes: Dictionary = {}  # "sx_sy" -> MeshInstance3D

var _spawn_point: Vector3 = Vector3(0.0, 0.0, 12.0)
var _rival_spawn_point: Vector3 = Vector3(6.5, 0.0, -4.0)
var _obstacle_circles: Array[Dictionary] = []
var _building_footprints_world: Array[PackedVector2Array] = []
var _collider_convex_count: int = 0
var _collider_concave_count: int = 0
var _collider_box_count: int = 0
var _summary: Dictionary = {}

# Dynamic traffic, lanterns, lighting & London drizzle state
var _buses: Array[Dictionary] = []
var _cabs: Array[Dictionary] = []
var _hanging_lanterns: Array[Dictionary] = []  # {"pivot": Node3D, "phase": float, "amp": float}
var _drizzle_mmi: MultiMeshInstance3D = null
var _drizzle_states: Array[Dictionary] = []
var _drizzle_active: bool = false
var _drizzle_origin_xz: Vector2 = Vector2.ZERO
var _ambient_clock: float = 0.0

var _emissive_targets: Array[Dictionary] = []  # {"mat": StandardMaterial3D, "day": f, "sunset": f, "twilight": f, "pulse": f}
var _wet_ground_mats: Array[StandardMaterial3D] = []
var _yorkstone_mats: Array[StandardMaterial3D] = []
var _twilight_lights: Array[OmniLight3D] = []
var _distinct_fascias_used: int = 0
var _yorkstone_ring_color_applied: Color = YORKSTONE_RING_COLOR
var _nametag_pill_mesh: ArrayMesh = null
var _nametag_pill_records: Array[Dictionary] = []  # {"main": Label3D, "accent": Label3D, "pill": MeshInstance3D, "mat": StandardMaterial3D}
var _rain_puddle_count: int = 0
var _umbrella_ped_count: int = 0
static var _london_umbrella_mesh_cache: ArrayMesh = null


static func clear_asset_caches() -> void:
	_tex_cache.clear()
	_mat_cache.clear()
	_glb_cache.clear()
	_london_umbrella_mesh_cache = null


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

	var alb_tex := _load_texture("%s%s_albedo.png" % [LONDON_TEXTURE_DIR, tex_stem])
	var nrm_tex := _load_texture("%s%s_normal.png" % [LONDON_TEXTURE_DIR, tex_stem])
	var rgh_tex := _load_texture("%s%s_roughness.png" % [LONDON_TEXTURE_DIR, tex_stem])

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
		var emi_tex := _load_texture("%s%s" % [LONDON_TEXTURE_DIR, emissive_tex_name])
		if emi_tex != null:
			mat.emission_enabled = true
			mat.emission_texture = emi_tex
			mat.emission = Color.WHITE
			mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			mat.emission_energy_multiplier = 0.22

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
		push_warning("LondonCityBuilder: GLTF load failed for %s (err=%d)" % [res_path, err])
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
	if auto_step_world and london_root != null and is_instance_valid(london_root) and london_root.visible:
		step_world(delta, 0, _spawn_point)


# ---------------------------------------------------------------------------
# Public Query & Collision API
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
	return out


func get_obstacle_circles() -> Array[Dictionary]:
	return _obstacle_circles.duplicate(true)


func get_building_footprints_world() -> Array[PackedVector2Array]:
	return _building_footprints_world.duplicate()


func get_summary() -> Dictionary:
	return _summary.duplicate(true)


func get_london_polish_audit() -> Dictionary:
	return {
		"yorkstone_ring_color": _yorkstone_ring_color_applied,
		"yorkstone_radial_flagstones": true,
		"yorkstone_noon_roughness": 0.78,
		"distinct_fascias_used": _distinct_fascias_used,
		"fascia_names": LONDON_FASCIA_NAMES.duplicate(),
	}


func get_district_label(pos: Vector3) -> String:
	var x: float = pos.x
	var z: float = pos.z
	if z < -23.0 and absf(x) <= 24.0:
		return "LONDON · CHINATOWN GERRARD ST"
	if z >= 24.0 and z <= 46.0:
		return "LONDON · SHAFTESBURY AVE"
	if x < -46.0:
		return "LONDON · REGENT STREET"
	if x > 46.0:
		return "LONDON · CHARING CROSS RD"
	if absf(z) <= 10.0 and x < -24.0:
		return "LONDON · WARDOUR STREET"
	if absf(z) <= 10.0 and x > 24.0:
		return "LONDON · OLD COMPTON ST"
	if z < -70.0:
		return "LONDON · BREWER STREET SOHO"
	return "LONDON · SOHO & CHINATOWN"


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
	var parent_n: Node3D = london_root if (london_root != null and is_instance_valid(london_root)) else self
	parent_n.add_child(wp)
	world_props[puddle_node.id] = wp
	return wp


func set_london_physics_active(enabled: bool) -> void:
	## Toggle London visibility & all London StaticBody3D colliders cleanly ().
	visible = enabled
	if london_root != null and is_instance_valid(london_root):
		london_root.visible = enabled
		_set_collision_shapes_enabled_recursive(london_root, enabled)
	if enabled:
		_enhance_london_trainer_nametags()


static func _set_collision_shapes_enabled_recursive(node: Node, enabled: bool) -> void:
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = not enabled
	elif node is NavigationRegion3D:
		(node as NavigationRegion3D).enabled = enabled
	for child in node.get_children():
		_set_collision_shapes_enabled_recursive(child, enabled)


func unload_london_world() -> void:
	if london_root != null and is_instance_valid(london_root):
		if london_root.get_parent() == self:
			remove_child(london_root)
		london_root.queue_free()
	london_root = null
	london_pedestrians = null
	nav_region = null
	world_props.clear()
	walkable_zone_rects.clear()
	subchunk_nodes.clear()
	_obstacle_circles.clear()
	_building_footprints_world.clear()
	_buses.clear()
	_cabs.clear()
	_hanging_lanterns.clear()
	_drizzle_mmi = null
	_drizzle_states.clear()
	_drizzle_active = false
	_rain_puddle_count = 0
	_umbrella_ped_count = 0
	_emissive_targets.clear()
	_wet_ground_mats.clear()
	_yorkstone_mats.clear()
	_twilight_lights.clear()
	_nametag_pill_records.clear()
	_collider_convex_count = 0
	_collider_concave_count = 0
	_collider_box_count = 0
	_summary.clear()


# ---------------------------------------------------------------------------
# Main London - Soho & Chinatown Courtyard World Builder
# ---------------------------------------------------------------------------

func build_london_world(chunk_path: String = LONDON_CHUNK_PATH) -> Dictionary:
	unload_london_world()

	var chunk_text := FileAccess.get_file_as_string(chunk_path)
	if chunk_text.is_empty():
		push_error("LondonCityBuilder: Failed to read London chunk JSON at %s" % chunk_path)
		return {}
	var parsed_chunk: Variant = JSON.parse_string(chunk_text)
	if typeof(parsed_chunk) != TYPE_DICTIONARY:
		push_error("LondonCityBuilder: Invalid London chunk JSON at %s" % chunk_path)
		return {}
	var chunk_data: Dictionary = parsed_chunk

	var manifest_data: Dictionary = {}
	var manifest_text := FileAccess.get_file_as_string(LONDON_MANIFEST_PATH)
	if not manifest_text.is_empty():
		var parsed_m: Variant = JSON.parse_string(manifest_text)
		if typeof(parsed_m) == TYPE_DICTIONARY:
			manifest_data = parsed_m

	var sp_arr: Array = manifest_data.get("spawn_position", [0.0, 0.0, 12.0])
	if sp_arr.size() >= 3:
		_spawn_point = Vector3(float(sp_arr[0]), float(sp_arr[1]), float(sp_arr[2]))
	var rsp_arr: Array = manifest_data.get("rival_spawn_position", [6.5, 0.0, -4.0])
	if rsp_arr.size() >= 3:
		_rival_spawn_point = Vector3(float(rsp_arr[0]), float(rsp_arr[1]), float(rsp_arr[2]))

	london_root = Node3D.new()
	london_root.name = "LondonSohoRoot"
	add_child(london_root)

	var chunk_size_m: float = float(chunk_data.get("chunk_size_m", 256))
	var buildings: Array = chunk_data.get("buildings", [])
	var parks: Array = chunk_data.get("parks", [])
	var props_arr: Array = chunk_data.get("props", [])
	var zones_arr: Array = chunk_data.get("walkable_zones", [])
	var building_meta: Dictionary = manifest_data.get("building_meta", {})
	var prop_meta: Dictionary = manifest_data.get("prop_meta", {})

	# 1. London Tarmac Avenues, "LOOK RIGHT" Crossings, Belisha Beacons & Wet Soho Cobblestones
	_build_london_ground_and_cobbles(london_root, chunk_size_m, buildings, parks)

	# 2. 40 Multi-Surface 64 m Sub-Chunked Georgian Townhouses, Victorian Pubs, Chinatown & Theatres
	var subchunk_count: int = _build_london_building_subchunks(london_root, buildings, building_meta)

	# 3. 45 Gently Swaying Overhead Gerrard Street Chinese Silk Lanterns
	var lantern_spans: Array = manifest_data.get("lantern_spans", [])
	var lanterns_count: int = _build_chinatown_hanging_lanterns(london_root, lantern_spans)

	# 4. 34 Interactive Tier-A London WorldProps (K6 Phone Boxes, Paifang Arch, Standpipes, Lamps, Benches)
	var prop_counts: Dictionary = _build_london_props(london_root, props_arr, prop_meta)

	# 5. Cruising Red Double-Decker Buses (4) & London Black Hackney Cabs (6)
	var bus_routes: Array = manifest_data.get("bus_routes", [])
	var cab_routes: Array = manifest_data.get("cab_routes", [])
	var buses_spawned: int = _build_london_buses(london_root, bus_routes)
	var cabs_spawned: int = _build_london_cabs(london_root, cab_routes)

	# 6. Mobile-Safe MultiMesh Gentle Diagonal London Drizzle (160 translucent rain streaks!)
	_build_london_drizzle_multimesh(london_root)
	# 6B. Glossy Wet Specular Soho Rain Puddles (pure organic ArrayMesh discs with vfx_puddle_water shader!)
	_build_london_rain_puddles(london_root)

	# 7. Stitched Shared-Vertex NavigationRegion3D strictly from walkable_zones
	var nav_info: Dictionary = _build_walkable_navigation(london_root, zones_arr)

	# 8. 12 Strolling Rigged 3D Londoners (`PedestrianCrowd` using `nyc_pedestrian.glb`, ZERO capsules!)
	var peds_spawned: int = _build_london_pedestrians(london_root)

	# 9. Distant Atmospheric London West End Skyline Ring (Shard, Gherkin, St Paul's, Thames + 360° apron!)
	_build_distant_london_skyline(london_root)
	var london_horizon := HorizonRingCls.new()
	london_horizon.name = "LondonHorizonRing"
	london_root.add_child(london_horizon)
	london_horizon.build_for_city(CITY_ID, 142.0)
	_horizon_ring = london_horizon

	# 10. Mobile-Safe Unshadowed Twilight Pub-Glow, Crimson Lantern & K6 Phone-Box Light Pools
	_build_twilight_accent_lights(london_root)

	_summary = {
		"city_id": CITY_ID,
		"chunk_id": String(chunk_data.get("chunk_id", "london_soho_0_0")),
		"district": String(chunk_data.get("district", "london_soho_chinatown")),
		"license_mode": String((chunk_data.get("provenance", {}) as Dictionary).get("license_mode", "")),
		"buildings_count": buildings.size(),
		"subchunk_meshes_count": subchunk_count,
		"interactive_props_count": world_props.size(),
		"prop_breakdown": prop_counts,
		"hanging_lanterns_count": lanterns_count,
		"buses_spawned": buses_spawned,
		"cabs_spawned": cabs_spawned,
		"pedestrians_spawned": peds_spawned,
		"umbrella_pedestrians_count": _umbrella_ped_count,
		"rain_puddles_count": _rain_puddle_count,
		"drizzle_drops_count": DRIZZLE_DROP_COUNT,
		"nav_polygons_built": int(nav_info.get("polygons", 0)),
		"nav_stitched_edges": int(nav_info.get("stitched_edges", 0)),
		"walkable_collider_overlaps": count_walkable_collider_overlaps(),
		"exact_convex_colliders": _collider_convex_count,
		"spawn_point": [_spawn_point.x, _spawn_point.y, _spawn_point.z],
		"rival_spawn_point": [_rival_spawn_point.x, _rival_spawn_point.y, _rival_spawn_point.z],
	}
	return _summary


# ---------------------------------------------------------------------------
# Dynamic Lighting & Magical Rainy London Pub-Glow Twilight
# ---------------------------------------------------------------------------

func apply_lighting(preset: String, world_env: WorldEnvironment, sun: DirectionalLight3D) -> Dictionary:
	var key := preset.strip_edges().to_lower()
	var mode: String = "noon"
	if key in ["morning", "dawn", "london_morning"]:
		mode = "morning"
	elif key in ["sunset", "golden", "dusk", "amber"]:
		mode = "sunset"
	elif key in ["twilight", "rain", "rainy_twilight", "pub_twilight", "night", "london_twilight"]:
		mode = "twilight"
	else:
		mode = "noon"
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

	var cobble_rough: float = 0.76
	var yorkstone_rough: float = 0.78
	var light_factor: float = 0.0
	var mood_bucket: String = "day"
	_drizzle_active = false

	match mode:
		"morning":
			# Soft misty Thames morning light over warm Soho Georgian brick
			if sun != null:
				sun.light_color = Color("#FFEED4")
				sun.light_energy = 1.10
				sun.rotation_degrees = Vector3(-26.0, 56.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#5C8AC0")
				sky_mat.sky_horizon_color = Color("#D8D8E2")
				sky_mat.sky_curve = 0.24
				sky_mat.ground_bottom_color = Color("#545A66")
				sky_mat.ground_horizon_color = Color("#B0BAC8")
			if env != null:
				env.ambient_light_color = Color("#94A9C6")
				env.ambient_light_energy = 0.48
				env.tonemap_exposure = 0.95
				env.fog_enabled = true
				env.fog_light_color = Color("#D0D6E0")
				env.fog_density = 0.0014
				env.glow_enabled = false
			mood_bucket = "day"
			cobble_rough = 0.70
			yorkstone_rough = 0.76
			light_factor = 0.0

		"noon":
			# Crisp London sunny break with cool slate-cerulean sky, grounded contact shadows & zero blowout!
			if sun != null:
				sun.light_color = Color("#FFF4E4")
				sun.light_energy = 1.18
				sun.rotation_degrees = Vector3(-42.0, 34.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#4276B4")
				sky_mat.sky_horizon_color = Color("#C2D2E2")
				sky_mat.sky_curve = 0.22
				sky_mat.ground_bottom_color = Color("#585E68")
				sky_mat.ground_horizon_color = Color("#A8B6C6")
			if env != null:
				env.ambient_light_color = Color("#829AB8")
				env.ambient_light_energy = 0.44
				env.tonemap_exposure = 0.94
				env.fog_enabled = true
				env.fog_light_color = Color("#BCCCE0")
				env.fog_density = 0.00105
				env.glow_enabled = true
				env.glow_intensity = 0.14
				env.glow_strength = 0.34
				env.glow_bloom = 0.04
				env.glow_hdr_threshold = 1.32
			mood_bucket = "day"
			cobble_rough = 0.76
			yorkstone_rough = 0.78
			light_factor = 0.0

		"sunset":
			# Golden Amber London Hour bathing Soho brick & igniting cozy Victorian pubs!
			if sun != null:
				sun.light_color = Color("#FFA45E")
				sun.light_energy = 1.16
				sun.rotation_degrees = Vector3(-16.0, -46.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#3A5088")
				sky_mat.sky_horizon_color = Color("#E68E64")
				sky_mat.sky_curve = 0.26
				sky_mat.ground_bottom_color = Color("#443B48")
				sky_mat.ground_horizon_color = Color("#B07462")
			if env != null:
				env.ambient_light_color = Color("#9B7A8C")
				env.ambient_light_energy = 0.46
				env.tonemap_exposure = 0.97
				env.fog_enabled = true
				env.fog_light_color = Color("#D08C74")
				env.fog_density = 0.00145
				env.glow_enabled = true
				env.glow_intensity = 0.42
				env.glow_strength = 0.66
				env.glow_bloom = 0.12
				env.glow_hdr_threshold = 0.98
			mood_bucket = "sunset"
			cobble_rough = 0.56
			yorkstone_rough = 0.64
			light_factor = 0.52

		"twilight":
			# Magical Rainy London Pub-Glow Twilight:
			# Luminous misty indigo blue-hour sky (NEVER pitch black!), warm golden pub & flat
			# windows, crimson Chinatown lantern halos, glowing red K6 boxes, slick wet reflective
			# cobblestones & Yorkstone flagstones, and gentle diagonal London drizzle!
			if sun != null:
				sun.light_color = Color("#84A4EC")
				sun.light_energy = 0.52
				sun.rotation_degrees = Vector3(-32.0, -26.0, 0.0)
			if sky_mat != null:
				sky_mat.sky_top_color = Color("#18264E")
				sky_mat.sky_horizon_color = Color("#425282")
				sky_mat.sky_curve = 0.25
				sky_mat.ground_bottom_color = Color("#1A2034")
				sky_mat.ground_horizon_color = Color("#344064")
			if env != null:
				env.ambient_light_color = Color("#6078B0")
				env.ambient_light_energy = 0.58
				env.tonemap_exposure = 1.06
				env.fog_enabled = true
				env.fog_light_color = Color("#303E68")
				env.fog_density = 0.0022
				env.glow_enabled = true
				env.glow_intensity = 0.70
				env.glow_strength = 0.90
				env.glow_bloom = 0.22
				env.glow_hdr_threshold = 0.88
			mood_bucket = "twilight"
			cobble_rough = 0.26
			yorkstone_rough = 0.28
			light_factor = 1.0
			_drizzle_active = true

	if env != null and sky_mat != null:
		PainterlyAtmoCls.apply_painterly_sky(env, mode, sky_mat.sky_top_color, sky_mat.sky_horizon_color, sky_mat.ground_bottom_color, sky_mat.ground_horizon_color, env.fog_light_color)
	var active_emissives: int = 0
	for item in _emissive_targets:
		var mat: StandardMaterial3D = item["mat"]
		if not is_instance_valid(mat):
			continue
		var energy: float = float(item.get(mood_bucket, item.get("day", 0.3)))
		mat.emission_enabled = energy > 0.01
		mat.emission_energy_multiplier = energy
		item["active_base"] = energy
		if mat.emission_enabled:
			active_emissives += 1

	for gmat in _wet_ground_mats:
		if is_instance_valid(gmat):
			gmat.roughness = cobble_rough
			gmat.clearcoat_enabled = (mode == "twilight")
			gmat.clearcoat = 0.58 if (mode == "twilight") else 0.0
			gmat.clearcoat_roughness = 0.14

	for ymat in _yorkstone_mats:
		if is_instance_valid(ymat):
			ymat.roughness = yorkstone_rough
			ymat.clearcoat_enabled = (mode == "twilight")
			ymat.clearcoat = 0.62 if (mode == "twilight") else 0.0
			ymat.clearcoat_roughness = 0.13

	_enhance_london_trainer_nametags()
	if _horizon_ring != null and is_instance_valid(_horizon_ring):
		_horizon_ring.apply_time_of_day(mode, null)

	var active_lights: int = 0
	for light in _twilight_lights:
		if is_instance_valid(light):
			light.visible = light_factor > 0.05
			var base_e: float = float(light.get_meta("base_energy", 8.0))
			light.light_energy = base_e * light_factor
			if light.visible:
				active_lights += 1

	if _drizzle_mmi != null and is_instance_valid(_drizzle_mmi):
		_drizzle_mmi.visible = _drizzle_active

	return {
		"preset": mode,
		"drizzle_active": _drizzle_active,
		"emissive_count": active_emissives,
		"active_lights": active_lights,
		"cobble_roughness": cobble_rough,
	}


# ---------------------------------------------------------------------------
# Per-Frame World Animation (Buses, Black Cabs, Londoners, Drizzle, Lanterns)
# ---------------------------------------------------------------------------

func step_world(delta: float, _sim_tick: int, player_pos: Vector3, combat_focus: Vector3 = Vector3.ZERO, combat_active: bool = false) -> void:
	if delta <= 0.0:
		return
	_ambient_clock += delta

	# 1. Cruising Red Double-Decker Buses (gentle authentic bus chassis sway!)
	for bus in _buses:
		var node: Node3D = bus["node"]
		if not is_instance_valid(node):
			continue
		var a: Vector2 = bus["a"]
		var b: Vector2 = bus["b"]
		var dist_len: float = maxf(float(bus["length"]), 1.0)
		var spd: float = float(bus["speed"])
		var t: float = fmod(float(bus["t"]) + (spd * delta) / dist_len, 1.0)
		bus["t"] = t
		var p: Vector2 = a.lerp(b, t)
		node.position = Vector3(p.x, 0.0, p.y)
		var visual: Node3D = bus.get("visual", null)
		if visual != null and is_instance_valid(visual):
			visual.position.y = float(bus["base_y"]) + sin(t * dist_len * 0.45) * 0.014
			visual.rotation.z = sin(t * dist_len * 0.30) * 0.009

	# 2. Cruising London Black Hackney Cabs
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
		var visual: Node3D = cab.get("visual", null)
		if visual != null and is_instance_valid(visual):
			visual.position.y = float(cab["base_y"]) + sin(t * dist_len * 0.72) * 0.010

	# 3. Gently Swaying Gerrard Street Red Chinese Silk Lanterns!
	for item in _hanging_lanterns:
		var piv: Node3D = item["pivot"]
		if not is_instance_valid(piv):
			continue
		var ph: float = float(item["phase"])
		var amp: float = float(item["amp"])
		piv.rotation.z = sin(_ambient_clock * 1.45 + ph) * amp
		piv.rotation.x = cos(_ambient_clock * 1.05 + ph * 0.7) * (amp * 0.55)

	# 4. Subtle Warm Gas-Lamp & Lantern Breath Shimmer in Rainy London Twilight
	if active_lighting_preset == "twilight":
		for idx in range(_emissive_targets.size()):
			var em: Dictionary = _emissive_targets[idx]
			var pulse_amp: float = float(em.get("pulse", 0.0))
			if pulse_amp > 0.001:
				var mat: StandardMaterial3D = em["mat"]
				if is_instance_valid(mat):
					var base_e: float = float(em.get("active_base", 1.8))
					mat.emission_energy_multiplier = base_e * (1.0 + pulse_amp * sin(_ambient_clock * 3.1 + float(idx) * 1.7))

	# 5. Mobile-Safe MultiMesh Gentle Diagonal London Drizzle (160 translucent rain streaks!)
	if _drizzle_active and _drizzle_mmi != null and is_instance_valid(_drizzle_mmi) and _drizzle_mmi.multimesh != null:
		var mm := _drizzle_mmi.multimesh
		var cx: float = player_pos.x
		var cz: float = player_pos.z
		_drizzle_origin_xz = Vector2(cx, cz)
		var half_span: float = 24.0
		var tilt_basis := Basis.from_euler(Vector3(0.06, 0.0, 0.16))  # gentle diagonal Soho breeze!

		for i in range(_drizzle_states.size()):
			var ds: Dictionary = _drizzle_states[i]
			var pos: Vector3 = ds["pos"]
			var fall_spd: float = float(ds["fall_spd"])
			pos.x -= float(ds["wind_x"]) * delta
			pos.z += float(ds["wind_z"]) * delta
			pos.y -= fall_spd * delta

			if pos.y < 0.05:
				pos.y = float(ds["respawn_y"])
			# Wrap smoothly around active player neighborhood so drizzle never thins out!
			if pos.x < cx - half_span:
				pos.x += half_span * 2.0
			elif pos.x > cx + half_span:
				pos.x -= half_span * 2.0
			if pos.z < cz - half_span:
				pos.z += half_span * 2.0
			elif pos.z > cz + half_span:
				pos.z -= half_span * 2.0
			ds["pos"] = pos
			var sc_y: float = float(ds["streak_len"])
			mm.set_instance_transform(i, Transform3D(tilt_basis.scaled(Vector3(1.0, sc_y, 1.0)), pos))

	# 6. Strolling Rigged 3D London Pedestrians (using real nyc_pedestrian.glb with live combat awareness!)
	if london_pedestrians != null and is_instance_valid(london_pedestrians):
		var focus := combat_focus if combat_active else player_pos
		london_pedestrians.step_crowd(delta, focus, combat_active)

	# 7. Sync London floating trainer nametag pill backdrops so ARTHUR · TOCKWIND & PRIYA read crisply!
	_sync_london_trainer_nametag_pills()


# ---------------------------------------------------------------------------
# 1. London Tarmac Avenues, "LOOK RIGHT" Crossings, Belisha Beacons & Soho Cobbles
# ---------------------------------------------------------------------------

func _build_london_ground_and_cobbles(
	parent: Node3D,
	chunk_size_m: float,
	buildings: Array,
	parks: Array
) -> void:
	# 1A. Wet-Sheen London Dark Tarmac Roadway Base (Pure ArrayMesh - 0 raw primitives!)
	var half_c: float = chunk_size_m * 0.5
	var road_tiles: float = chunk_size_m / 9.0
	var road_st := SurfaceTool.new()
	road_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_emit_quad_uv(
		road_st,
		Vector3(-half_c, 0.0, -half_c), Vector3(half_c, 0.0, -half_c),
		Vector3(half_c, 0.0, half_c), Vector3(-half_c, 0.0, half_c),
		Vector2(0.0, 0.0), Vector2(road_tiles, 0.0), Vector2(road_tiles, road_tiles), Vector2(0.0, road_tiles),
		Vector3.UP, Color.WHITE
	)
	road_st.generate_tangents()
	var ground_mi := MeshInstance3D.new()
	ground_mi.name = "LondonRoadTarmacPlane"
	ground_mi.mesh = road_st.commit()
	var road_mat := _load_pbr_material(
		"london_tarmac_plain",
		"london_tarmac_plain",
		Color("#272B32"),
		0.76,
		Color(0.82, 0.84, 0.88),
		Vector3.ONE,
		0.80,
		0.04
	).duplicate() as StandardMaterial3D
	ground_mi.material_override = road_mat
	_wet_ground_mats.append(road_mat)
	parent.add_child(ground_mi)

	var ground_sb := StaticBody3D.new()
	ground_sb.name = "LondonGroundCollider"
	ground_sb.collision_layer = 1
	var gcs := CollisionShape3D.new()
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(chunk_size_m, 0.5, chunk_size_m)
	gcs.shape = gbox
	gcs.position = Vector3(0.0, -0.25, 0.0)
	ground_sb.add_child(gcs)
	parent.add_child(ground_sb)

	# 1B. Crisp British "LOOK RIGHT" Asphalt Pedestrian Crossing Panels + Double-Yellow Curbs + Zebra Bars!
	_build_london_road_markings(parent)

	# 1C. Wet-Sheen Soho Granite Sett Cobblestones (Central ±24m Courtyard, Gerrard St, Pub Lanes!)
	var cobble_mat := _load_pbr_material(
		"london_cobblestone",
		"london_cobblestone",
		Color("#5E6066"),
		0.68,
		Color(0.92, 0.92, 0.94),
		Vector3.ONE,
		0.92,
		0.04
	).duplicate() as StandardMaterial3D
	_wet_ground_mats.append(cobble_mat)

	var plaza_st := SurfaceTool.new()
	plaza_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var curb_st := SurfaceTool.new()
	curb_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for park in parks:
		var poly_raw: Array = park.get("polygon_xz", [])
		if poly_raw.size() < 3:
			continue
		var pts2d := PackedVector2Array()
		for pt in poly_raw:
			pts2d.append(Vector2(float(pt[0]), float(pt[1])))
		var indices := Geometry2D.triangulate_polygon(pts2d)
		var deck_y: float = 0.092
		var uv_div: float = 3.8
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

		# Raised Portland granite curb apron framing Soho Courtyard & Chinatown walks
		var s_area: float = _polygon_signed_area_2d(pts2d)
		var n: int = pts2d.size()
		for i in range(n):
			var p0 := pts2d[i]
			var p1 := pts2d[(i + 1) % n]
			var edge := p1 - p0
			if edge.length() < 0.5:
				continue
			var out_n2 := _outward_normal_2d(edge, s_area)
			var cw: float = 0.28
			var ch: float = 0.052
			var q2 := p1 + out_n2 * cw
			var q3 := p0 + out_n2 * cw
			_emit_quad_uv(
				curb_st,
				Vector3(p0.x, ch, p0.y), Vector3(p1.x, ch, p1.y),
				Vector3(q2.x, ch, q2.y), Vector3(q3.x, ch, q3.y),
				Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
				Vector3.UP, Color("#35373B")
			)
			_emit_quad_uv(
				curb_st,
				Vector3(q3.x, 0.0, q3.y), Vector3(q2.x, 0.0, q2.y),
				Vector3(q2.x, ch, q2.y), Vector3(q3.x, ch, q3.y),
				Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
				Vector3(out_n2.x, 0.0, out_n2.y), Color("#3B3C3F")
			)

	# Raised London granite flagstone sidewalks hugging outer perimeter buildings
	_append_london_sidewalk_aprons(plaza_st, buildings, 2.2, 0.088)

	# Replace flat untextured white rings & strip with weathered multi-tone
	# Yorkstone radial flagstone paving, dark recessed granite curbing bevels & Chinatown porphyry flagstones!
	_yorkstone_ring_color_applied = YORKSTONE_RING_COLOR
	_build_london_yorkstone_radial_medallion(parent)

	plaza_st.generate_tangents()
	var cobble_mi := MeshInstance3D.new()
	cobble_mi.name = "SohoChinatownCobblestoneDeck"
	cobble_mi.mesh = plaza_st.commit()
	cobble_mi.material_override = cobble_mat
	parent.add_child(cobble_mi)

	var curb_mi := MeshInstance3D.new()
	curb_mi.name = "SohoGraniteCurbsAndInlays"
	curb_mi.mesh = curb_st.commit()
	var curb_mat := StandardMaterial3D.new()
	curb_mat.vertex_color_use_as_albedo = true
	curb_mat.roughness = 0.82
	curb_mat.metallic = 0.02
	curb_mat.metallic_specular = 0.22
	var curb_nrm := _load_texture(LONDON_TEXTURE_DIR + "london_cobblestone_normal.png")
	if curb_nrm != null:
		curb_mat.normal_enabled = true
		curb_mat.normal_texture = curb_nrm
		curb_mat.normal_scale = 0.45
	curb_mi.material_override = curb_mat
	parent.add_child(curb_mi)


func _build_london_yorkstone_radial_medallion(parent: Node3D) -> void:
	## Weathered multi-tone Yorkstone radial flagstone plaza medallion + recessed granite curbing bevels
	## + segmented Gerrard St Chinatown porphyry walkway (100% textured/normal-mapped ArrayMesh,
	## zero flat-white rings, roughness 0.78 in noon & silky wet reflections in twilight!).
	var york_st := SurfaceTool.new()
	york_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 1. Dark recessed mortar/grout bed beneath the circular Yorkstone medallion (gives crisp dark stone joints!)
	var bed_segs: int = 40
	var bed_r: float = 8.92
	var bed_y: float = 0.0945
	var grout_col := Color(0.24, 0.23, 0.22)
	for i in range(bed_segs):
		var a0: float = (float(i) / float(bed_segs)) * TAU
		var a1: float = (float(i + 1) / float(bed_segs)) * TAU
		var p1 := Vector2(cos(a0) * bed_r, sin(a0) * bed_r)
		var p2 := Vector2(cos(a1) * bed_r, sin(a1) * bed_r)
		_emit_tri_uv(
			york_st,
			Vector3(0.0, bed_y, 0.0), Vector3(p1.x, bed_y, p1.y), Vector3(p2.x, bed_y, p2.y),
			Vector2(0.0, 0.0), Vector2(p1.x / 3.2, p1.y / 3.2), Vector2(p2.x / 3.2, p2.y / 3.2),
			Vector3.UP, grout_col
		)

	# 2. Central weathered dark hearth-slate octagonal compass keystone (r = 0..0.82 m)
	var key_segs: int = 8
	var key_r: float = 0.82
	var key_y: float = 0.102
	var key_col := Color(0.42, 0.40, 0.37)
	for i in range(key_segs):
		var a0: float = (float(i) / float(key_segs)) * TAU + PI / 8.0
		var a1: float = (float(i + 1) / float(key_segs)) * TAU + PI / 8.0
		var p1 := Vector2(cos(a0) * key_r, sin(a0) * key_r)
		var p2 := Vector2(cos(a1) * key_r, sin(a1) * key_r)
		_emit_tri_uv(
			york_st,
			Vector3(0.0, key_y, 0.0), Vector3(p1.x, key_y, p1.y), Vector3(p2.x, key_y, p2.y),
			Vector2(0.0, 0.0), Vector2(p1.x / 2.6, p1.y / 2.6), Vector2(p2.x / 2.6, p2.y / 2.6),
			Vector3.UP, key_col
		)

	# Multi-tone weathered Yorkstone palette (multiplied with plaza_granite_albedo.png -> rich umber/slate/ochre!)
	var york_palette: Array[Color] = [
		Color(0.50, 0.46, 0.40),  # Warm charcoal-umber Yorkstone
		Color(0.60, 0.54, 0.46),  # Weathered slate-ochre flagstone
		Color(0.45, 0.44, 0.42),  # Damp Soho hearth-slate
		Color(0.56, 0.50, 0.43),  # Aged London sandstone-taupe
		Color(0.48, 0.45, 0.40),  # Burnished umber sett
		Color(0.54, 0.51, 0.46),  # Muted Cotswold-grey Yorkstone
	]

	# 3. Staggered radial Yorkstone flagstone courses across the entire medallion!
	var courses: Array[Dictionary] = [
		{"r_in": 0.90, "r_out": 2.18, "segs": 12, "phase": 0.0,  "y": 0.100},
		{"r_in": 2.26, "r_out": 3.52, "segs": 18, "phase": 0.17, "y": 0.100},
		{"r_in": 4.02, "r_out": 5.42, "segs": 26, "phase": 0.06, "y": 0.099},
		{"r_in": 5.50, "r_out": 6.92, "segs": 32, "phase": 0.12, "y": 0.099},
		{"r_in": 7.00, "r_out": 8.40, "segs": 38, "phase": 0.04, "y": 0.099},
	]
	for ci in range(courses.size()):
		var c: Dictionary = courses[ci]
		var r_in: float = float(c["r_in"])
		var r_out: float = float(c["r_out"])
		var segs: int = int(c["segs"])
		var ph: float = float(c["phase"])
		var top_y: float = float(c["y"])
		var mid_r: float = 0.5 * (r_in + r_out)
		var gap_ang: float = 0.055 / maxf(mid_r, 0.6)
		for si in range(segs):
			var a0: float = (float(si) / float(segs)) * TAU + ph + gap_ang * 0.5
			var a1: float = (float(si + 1) / float(segs)) * TAU + ph - gap_ang * 0.5
			if a1 <= a0:
				continue
			var tone_idx: int = (si * 5 + ci * 3 + ((si * ci) % 4)) % york_palette.size()
			var base_col: Color = york_palette[tone_idx]
			# Subtle warm-to-cool radial weathering variation per tile
			var jitter: float = 0.94 + 0.12 * fposmod(sin(float(si * 17 + ci * 31) * 12.9898) * 43758.5453, 1.0)
			var tile_col := Color(
				clampf(base_col.r * jitter, 0.34, 0.66),
				clampf(base_col.g * jitter, 0.32, 0.61),
				clampf(base_col.b * jitter, 0.30, 0.54)
			)
			var i0 := Vector2(cos(a0), sin(a0)) * r_in
			var i1 := Vector2(cos(a1), sin(a1)) * r_in
			var o1 := Vector2(cos(a1), sin(a1)) * r_out
			var o0 := Vector2(cos(a0), sin(a0)) * r_out
			_emit_quad_uv(
				york_st,
				Vector3(i0.x, top_y, i0.y), Vector3(i1.x, top_y, i1.y),
				Vector3(o1.x, top_y, o1.y), Vector3(o0.x, top_y, o0.y),
				Vector2(i0.x / 3.4, i0.y / 3.4), Vector2(i1.x / 3.4, i1.y / 3.4),
				Vector2(o1.x / 3.4, o1.y / 3.4), Vector2(o0.x / 3.4, o0.y / 3.4),
				Vector3.UP, tile_col
			)

	# 4. Recessed Dark Aberdeen Granite Curbing Bevel Rings (replaces stark white rings!)
	for kspec in [
		{"r_in": 3.58, "r_out": 3.95, "segs": 32, "y_top": 0.105, "y_base": 0.0945},
		{"r_in": 8.46, "r_out": 8.86, "segs": 48, "y_top": 0.105, "y_base": 0.0945},
	]:
		var kr_in: float = float(kspec["r_in"])
		var kr_out: float = float(kspec["r_out"])
		var kr_mid_in: float = kr_in + 0.045
		var kr_mid_out: float = kr_out - 0.045
		var ksegs: int = int(kspec["segs"])
		var ky_top: float = float(kspec["y_top"])
		var ky_base: float = float(kspec["y_base"])
		var kgap: float = 0.032 / maxf(kr_in, 1.0)
		for ki in range(ksegs):
			var a0: float = (float(ki) / float(ksegs)) * TAU + kgap * 0.5
			var a1: float = (float(ki + 1) / float(ksegs)) * TAU - kgap * 0.5
			var kshade: float = 0.35 + 0.06 * float(ki % 3)
			var kcap_col := Color(kshade, kshade * 0.99, kshade * 1.01)
			var kbev_col := Color(kshade * 0.72, kshade * 0.71, kshade * 0.73)
			var d0 := Vector2(cos(a0), sin(a0))
			var d1 := Vector2(cos(a1), sin(a1))
			var mid_dir := (d0 + d1).normalized()
			var n_in := Vector3(-mid_dir.x * 0.55, 0.835, -mid_dir.y * 0.55).normalized()
			var n_out := Vector3(mid_dir.x * 0.55, 0.835, mid_dir.y * 0.55).normalized()
			# Inner recessed bevel face
			_emit_quad_uv(
				york_st,
				Vector3(d0.x * kr_in, ky_base, d0.y * kr_in),
				Vector3(d1.x * kr_in, ky_base, d1.y * kr_in),
				Vector3(d1.x * kr_mid_in, ky_top, d1.y * kr_mid_in),
				Vector3(d0.x * kr_mid_in, ky_top, d0.y * kr_mid_in),
				Vector2(0, 0), Vector2(0.4, 0), Vector2(0.4, 0.1), Vector2(0, 0.1),
				n_in, kbev_col
			)
			# Honed granite kerb top face
			_emit_quad_uv(
				york_st,
				Vector3(d0.x * kr_mid_in, ky_top, d0.y * kr_mid_in),
				Vector3(d1.x * kr_mid_in, ky_top, d1.y * kr_mid_in),
				Vector3(d1.x * kr_mid_out, ky_top, d1.y * kr_mid_out),
				Vector3(d0.x * kr_mid_out, ky_top, d0.y * kr_mid_out),
				Vector2(d0.x * kr_mid_in / 3.0, d0.y * kr_mid_in / 3.0),
				Vector2(d1.x * kr_mid_in / 3.0, d1.y * kr_mid_in / 3.0),
				Vector2(d1.x * kr_mid_out / 3.0, d1.y * kr_mid_out / 3.0),
				Vector2(d0.x * kr_mid_out / 3.0, d0.y * kr_mid_out / 3.0),
				Vector3.UP, kcap_col
			)
			# Outer recessed bevel face
			_emit_quad_uv(
				york_st,
				Vector3(d0.x * kr_mid_out, ky_top, d0.y * kr_mid_out),
				Vector3(d1.x * kr_mid_out, ky_top, d1.y * kr_mid_out),
				Vector3(d1.x * kr_out, ky_base, d1.y * kr_out),
				Vector3(d0.x * kr_out, ky_base, d0.y * kr_out),
				Vector2(0, 0), Vector2(0.4, 0), Vector2(0.4, 0.1), Vector2(0, 0.1),
				n_out, kbev_col
			)

	# 5. Segmented Gerrard St Chinatown Porphyry & Weathered Yorkstone Flagstone Walkway (z = -8.92 .. -68.0)
	_emit_flat_strip(york_st, Vector2(0.0, -8.92), Vector2(0.0, -68.0), 3.46, 0.0945, grout_col)
	var z_cur: float = -9.05
	var row_i: int = 0
	while z_cur > -67.8:
		var z_next: float = maxf(z_cur - 1.38, -68.0)
		var z0: float = z_cur - 0.04
		var z1: float = z_next + 0.04
		if z0 > z1 + 0.12:
			# Deep weathered crimson-porphyry side edging curbs
			var por_shade: float = 0.92 + 0.14 * float(row_i % 3) * 0.5
			var por_col := Color(0.48 * por_shade, 0.25 * por_shade, 0.24 * por_shade)
			for side_x in [[-1.70, -1.36], [1.36, 1.70]]:
				var xa: float = float(side_x[0])
				var xb: float = float(side_x[1])
				_emit_quad_uv(
					york_st,
					Vector3(xa, 0.102, z0), Vector3(xb, 0.102, z0),
					Vector3(xb, 0.102, z1), Vector3(xa, 0.102, z1),
					Vector2(xa / 3.2, z0 / 3.2), Vector2(xb / 3.2, z0 / 3.2),
					Vector2(xb / 3.2, z1 / 3.2), Vector2(xa / 3.2, z1 / 3.2),
					Vector3.UP, por_col
				)
			# Staggered dual weathered Yorkstone central flagstones
			var split_x: float = 0.22 if (row_i % 2 == 0) else -0.22
			var col_l: Color = york_palette[(row_i * 2) % york_palette.size()]
			var col_r: Color = york_palette[(row_i * 2 + 3) % york_palette.size()]
			_emit_quad_uv(
				york_st,
				Vector3(-1.30, 0.100, z0), Vector3(split_x - 0.03, 0.100, z0),
				Vector3(split_x - 0.03, 0.100, z1), Vector3(-1.30, 0.100, z1),
				Vector2(-1.30 / 3.2, z0 / 3.2), Vector2(split_x / 3.2, z0 / 3.2),
				Vector2(split_x / 3.2, z1 / 3.2), Vector2(-1.30 / 3.2, z1 / 3.2),
				Vector3.UP, col_l
			)
			_emit_quad_uv(
				york_st,
				Vector3(split_x + 0.03, 0.100, z0), Vector3(1.30, 0.100, z0),
				Vector3(1.30, 0.100, z1), Vector3(split_x + 0.03, 0.100, z1),
				Vector2(split_x / 3.2, z0 / 3.2), Vector2(1.30 / 3.2, z0 / 3.2),
				Vector2(1.30 / 3.2, z1 / 3.2), Vector2(split_x / 3.2, z1 / 3.2),
				Vector3.UP, col_r
			)
		z_cur = z_next
		row_i += 1

	york_st.generate_tangents()
	var york_mi := MeshInstance3D.new()
	york_mi.name = "SohoYorkstoneRadialMedallion"
	york_mi.mesh = york_st.commit()

	var york_mat := StandardMaterial3D.new()
	york_mat.vertex_color_use_as_albedo = true
	york_mat.albedo_color = Color(0.95, 0.93, 0.89)
	york_mat.roughness = 0.78
	york_mat.metallic = 0.0
	york_mat.metallic_specular = 0.24
	york_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	var stone_alb := _load_texture("res://assets/world/textures/plaza_granite_albedo.png")
	var stone_nrm := _load_texture("res://assets/world/textures/plaza_granite_normal.png")
	var stone_rgh := _load_texture("res://assets/world/textures/plaza_granite_roughness.png")
	if stone_alb == null:
		stone_alb = _load_texture(LONDON_TEXTURE_DIR + "london_cobblestone_albedo.png")
	if stone_nrm == null:
		stone_nrm = _load_texture(LONDON_TEXTURE_DIR + "london_cobblestone_normal.png")
	if stone_alb != null:
		york_mat.albedo_texture = stone_alb
	if stone_nrm != null:
		york_mat.normal_enabled = true
		york_mat.normal_texture = stone_nrm
		york_mat.normal_scale = 0.92
	if stone_rgh != null:
		york_mat.roughness_texture = stone_rgh
		york_mat.roughness = 0.78

	york_mi.material_override = york_mat
	_yorkstone_mats.append(york_mat)
	parent.add_child(york_mi)


func _build_london_road_markings(parent: Node3D) -> void:
	# 1. Crisp Baked "LOOK RIGHT" British Pedestrian Crossing Panels (`london_asphalt` PBR!)
	var look_mat := _load_pbr_material(
		"london_asphalt_look_right",
		"london_asphalt",
		Color("#343840"),
		0.64,
		Color(0.95, 0.96, 0.98),
		Vector3.ONE,
		0.82,
		0.03
	).duplicate() as StandardMaterial3D
	_wet_ground_mats.append(look_mat)

	var lr_st := SurfaceTool.new()
	lr_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Place iconic "LOOK RIGHT" panels right on the Shaftesbury Ave crossings south of Soho Courtyard!
	var look_centers: Array[Vector2] = [
		Vector2(-7.5, 27.6),
		Vector2( 7.5, 27.6),
		Vector2(-7.5, 42.4),
		Vector2( 7.5, 42.4),
	]
	for lc in look_centers:
		var hw: float = 2.6
		var hd: float = 2.2
		_emit_quad_uv(
			lr_st,
			Vector3(lc.x - hw, 0.018, lc.y - hd), Vector3(lc.x + hw, 0.018, lc.y - hd),
			Vector3(lc.x + hw, 0.018, lc.y + hd), Vector3(lc.x - hw, 0.018, lc.y + hd),
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
			Vector3.UP, Color.WHITE
		)
	lr_st.generate_tangents()
	var lr_mi := MeshInstance3D.new()
	lr_mi.name = "LondonLookRightCrossings"
	lr_mi.mesh = lr_st.commit()
	lr_mi.material_override = look_mat
	parent.add_child(lr_mi)

	# 2. British White Zebra Crosswalk Bars, Dashed Centerlines & London Double-Yellow Curbs!
	var mark_st := SurfaceTool.new()
	mark_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white_paint := Color("#DDDCD6")
	var uk_yellow := Color("#D8A628")

	# Main Shaftesbury Ave British Zebra Crossings (Center & Flanks)
	_emit_zebra_crosswalk(mark_st, Vector2(-2.2, 26.5), Vector2(-2.2, 43.5), 3.6, 0.50, 1.05, 0.020, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2( 2.2, 26.5), Vector2( 2.2, 43.5), 3.6, 0.50, 1.05, 0.020, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2(-36.0, 26.5), Vector2(-36.0, 43.5), 3.4, 0.50, 1.05, 0.020, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2( 36.0, 26.5), Vector2( 36.0, 43.5), 3.4, 0.50, 1.05, 0.020, white_paint)
	# Regent St & Charing Cross Rd Crossings
	_emit_zebra_crosswalk(mark_st, Vector2(-63.5, 0.0), Vector2(-48.5, 0.0), 3.6, 0.50, 1.05, 0.020, white_paint)
	_emit_zebra_crosswalk(mark_st, Vector2( 48.5, 0.0), Vector2( 63.5, 0.0), 3.6, 0.50, 1.05, 0.020, white_paint)

	# Shaftesbury Avenue (z=35.0 centerline + double-yellow curb lines at z=25.6 & z=44.4!)
	for x_seg in [[-118.0, -40.0], [-32.0, -11.0], [11.0, 32.0], [40.0, 118.0]]:
		var xa: float = float(x_seg[0])
		var xb: float = float(x_seg[1])
		_emit_flat_strip(mark_st, Vector2(xa, 25.5), Vector2(xb, 25.5), 0.14, 0.017, uk_yellow)
		_emit_flat_strip(mark_st, Vector2(xa, 25.8), Vector2(xb, 25.8), 0.14, 0.017, uk_yellow)
		_emit_flat_strip(mark_st, Vector2(xa, 44.2), Vector2(xb, 44.2), 0.14, 0.017, uk_yellow)
		_emit_flat_strip(mark_st, Vector2(xa, 44.5), Vector2(xb, 44.5), 0.14, 0.017, uk_yellow)
		var sx: float = xa + 2.0
		while sx + 3.0 < xb - 2.0:
			_emit_flat_strip(mark_st, Vector2(sx, 35.0), Vector2(sx + 3.0, 35.0), 0.16, 0.017, white_paint)
			sx += 7.4

	# Regent St (x=-56.0) & Charing Cross Rd (x=+56.0) Dashed UK Centerlines
	for ax_x in [-56.0, 56.0]:
		var sz: float = -114.0
		while sz + 3.0 < 114.0:
			if absf(sz) > 6.0 and (sz < 23.0 or sz > 47.0):
				_emit_flat_strip(mark_st, Vector2(ax_x, sz), Vector2(ax_x, sz + 3.0), 0.16, 0.017, white_paint)
			sz += 7.6

	var mark_mi := MeshInstance3D.new()
	mark_mi.name = "LondonCarriagewayMarkings"
	mark_mi.mesh = mark_st.commit()
	var mark_mat := StandardMaterial3D.new()
	mark_mat.vertex_color_use_as_albedo = true
	mark_mat.roughness = 0.60
	mark_mi.material_override = mark_mat
	parent.add_child(mark_mi)

	# 3. Iconic British Belisha Beacons (black-and-white striped poles w/ glowing amber globes!)
	_build_belisha_beacons(parent, [
		Vector3(-4.5, 0.0, 24.8),
		Vector3( 4.5, 0.0, 24.8),
		Vector3(-4.5, 0.0, 45.2),
		Vector3( 4.5, 0.0, 45.2),
	])


func _build_belisha_beacons(parent: Node3D, positions: Array[Vector3]) -> void:
	var root_b := Node3D.new()
	root_b.name = "LondonBelishaBeacons"
	parent.add_child(root_b)

	var blk_mat := StandardMaterial3D.new()
	blk_mat.albedo_color = Color("#16181C")
	blk_mat.roughness = 0.42
	var wht_mat := StandardMaterial3D.new()
	wht_mat.albedo_color = Color("#ECEAE4")
	wht_mat.roughness = 0.44
	var globe_mat := StandardMaterial3D.new()
	globe_mat.albedo_color = Color("#FFAE24")
	globe_mat.roughness = 0.18
	globe_mat.emission_enabled = true
	globe_mat.emission = Color("#FF9E18")
	globe_mat.emission_energy_multiplier = 1.25
	_emissive_targets.append({
		"mat": globe_mat,
		"day": 0.95,
		"sunset": 1.85,
		"twilight": 3.00,
		"pulse": 0.22,
		"active_base": 0.95,
	})

	# Build shared ArrayMesh geometries for Belisha Beacons (ZERO raw Godot primitives!)
	var blk_st := SurfaceTool.new()
	blk_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wht_st := SurfaceTool.new()
	wht_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for seg in range(7):
		var y_center: float = 0.175 + float(seg) * 0.35
		_emit_cylinder_uv(blk_st if (seg % 2 == 0) else wht_st, Vector3(0.0, y_center, 0.0), 0.055, 0.055, 0.35, 8, Color.WHITE)
	var globe_st := SurfaceTool.new()
	globe_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_emit_uv_sphere(globe_st, Vector3(0.0, 2.58, 0.0), 0.175, 0.175, 10, 6, Color.WHITE)

	var beacon_mesh := ArrayMesh.new()
	blk_st.commit(beacon_mesh)
	beacon_mesh.surface_set_material(0, blk_mat)
	wht_st.commit(beacon_mesh)
	beacon_mesh.surface_set_material(1, wht_mat)
	globe_st.commit(beacon_mesh)
	beacon_mesh.surface_set_material(2, globe_mat)

	for idx in range(positions.size()):
		var bn := MeshInstance3D.new()
		bn.name = "BelishaBeacon_%02d" % idx
		bn.position = positions[idx]
		bn.mesh = beacon_mesh
		root_b.add_child(bn)


func _append_london_sidewalk_aprons(st: SurfaceTool, buildings: Array, sw_w: float, sw_h: float) -> void:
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
				Vector2(0, 0), Vector2(elen / 3.8, 0),
				Vector2(elen / 3.8, sw_w / 3.8), Vector2(0, sw_w / 3.8),
				Vector3.UP, Color.WHITE
			)


# ---------------------------------------------------------------------------
# 2. 40 Multi-Surface 64 m Sub-Chunked Georgian, Victorian Pub & Chinatown Buildings
# ---------------------------------------------------------------------------

func _build_london_building_subchunks(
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

	# Tracked London PBR architectural facade materials (windows ignite warmly in Sunset & Twilight!)
	var mat_georgian := _make_tracked_facade_mat(
		"london_facade_georgian",
		"london_georgian_brick",
		"london_window_emission.png",
		Color("#8E5846"),
		Color(0.98, 0.96, 0.94),
		0.03,
		0.14, 0.85, 2.20
	)
	var mat_georgian_ochre := _make_tracked_facade_mat(
		"london_facade_georgian_ochre",
		"london_georgian_brick",
		"london_window_emission.png",
		Color("#A68868"),
		Color(1.00, 0.95, 0.86),
		0.03,
		0.14, 0.85, 2.10
	)
	var mat_portland_theatre := _make_tracked_facade_mat(
		"london_facade_theatre_stone",
		"london_georgian_brick",
		"london_window_emission.png",
		Color("#CFC6B4"),
		Color(1.00, 0.98, 0.92),
		0.04,
		0.18, 0.95, 2.00
	)
	# Tint Portland limestone civic/theatres brighter & warmer cream-limestone
	mat_portland_theatre.albedo_color = Color(1.0, 0.97, 0.90)

	var mat_pub_burgundy := _make_tracked_facade_mat(
		"london_facade_pub_burgundy",
		"london_pub_facade",
		"london_pub_emission.png",
		Color("#4C181C"),
		Color(0.96, 0.92, 0.90),
		0.14,
		0.14, 1.15, 2.65
	)
	var mat_pub_green := _make_tracked_facade_mat(
		"london_facade_pub_green",
		"london_pub_facade",
		"london_pub_emission.png",
		Color("#163824"),
		Color(0.74, 0.96, 0.82),
		0.14,
		0.14, 1.15, 2.65
	)

	var slate_roof_mat := StandardMaterial3D.new()
	slate_roof_mat.albedo_color = Color("#343A44")  # Welsh dark blue-slate roofs!
	slate_roof_mat.roughness = 0.72
	slate_roof_mat.metallic = 0.08
	_wet_ground_mats.append(slate_roof_mat)

	var trim_mat := StandardMaterial3D.new()
	trim_mat.vertex_color_use_as_albedo = true
	trim_mat.roughness = 0.64
	trim_mat.metallic = 0.16

	var shop_glow_mat := StandardMaterial3D.new()
	shop_glow_mat.albedo_color = Color("#E8C484")
	shop_glow_mat.roughness = 0.18
	shop_glow_mat.emission_enabled = true
	shop_glow_mat.emission = Color("#FFB858")
	shop_glow_mat.emission_energy_multiplier = 0.14
	_emissive_targets.append({
		"mat": shop_glow_mat,
		"day": 0.14,
		"sunset": 1.10,
		"twilight": 2.35,
		"pulse": 0.0,
		"active_base": 0.14,
	})

	var style_mats: Dictionary = {
		"georgian": mat_georgian,
		"georgian_ochre": mat_georgian_ochre,
		"theatre": mat_portland_theatre,
		"pub_burgundy": mat_pub_burgundy,
		"pub_green": mat_pub_green,
	}

	# 4 Distinct London Storefront Fascia Materials (ZERO duplicate neighboring pub signs!)
	var fascia_mats: Array[StandardMaterial3D] = []
	for fi in range(LONDON_FASCIA_FILES.size()):
		var ftex := _load_texture(LONDON_TEXTURE_DIR + LONDON_FASCIA_FILES[fi])
		var fmat := StandardMaterial3D.new()
		fmat.roughness = 0.34
		fmat.metallic = 0.12
		fmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if ftex != null:
			fmat.albedo_texture = ftex
			fmat.albedo_color = Color.WHITE
			fmat.emission_enabled = true
			fmat.emission_texture = ftex
			fmat.emission = Color("#FFE2A8")
			fmat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			fmat.emission_energy_multiplier = 0.18
		else:
			fmat.albedo_color = Color("#183824")
		_emissive_targets.append({
			"mat": fmat,
			"day": 0.16,
			"sunset": 0.85,
			"twilight": 1.65,
			"pulse": 0.0,
			"active_base": 0.16,
		})
		fascia_mats.append(fmat)
	var used_fascia_variants: Dictionary = {}

	var subchunks_root := Node3D.new()
	subchunks_root.name = "LondonBuildingSubChunks_64m"
	parent.add_child(subchunks_root)

	var collider_sb := StaticBody3D.new()
	collider_sb.name = "LondonBuildingColliders"
	collider_sb.collision_layer = 2
	parent.add_child(collider_sb)

	for key in grouped.keys():
		var group_list: Array = grouped[key]
		var bucket_tools: Dictionary = {}
		var fascia_tools: Dictionary = {}
		var roof_st := SurfaceTool.new()
		roof_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_roof := false
		var trim_st := SurfaceTool.new()
		trim_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_trim := false
		var shop_st := SurfaceTool.new()
		shop_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_shop := false

		for b_idx in range(group_list.size()):
			var b: Dictionary = group_list[b_idx]
			var bid: String = String(b.get("id", "london_bldg"))
			var fp_raw: Array = b.get("footprint_xz", [])
			if fp_raw.size() < 3:
				continue
			var h: float = float(b.get("height_m", 18.0))
			var bmeta: Dictionary = building_meta.get(bid, {})
			var subtype: String = String(bmeta.get("london_subtype", "georgian_townhouse"))
			var pub_col: String = String(bmeta.get("pub_color", "burgundy"))
			var has_mansard: bool = bool(bmeta.get("has_mansard", true))

			var pts := PackedVector2Array()
			for pt in fp_raw:
				pts.append(Vector2(float(pt[0]), float(pt[1])))
			var s_area: float = _polygon_signed_area_2d(pts)
			if absf(s_area) < 1.0:
				continue
			_building_footprints_world.append(pts)

			var upper_bucket: String = "georgian"
			if subtype == "west_end_theatre":
				upper_bucket = "theatre"
			elif b_idx % 2 == 1 and subtype != "chinatown_shophouse":
				upper_bucket = "georgian_ochre"

			var upper_st: SurfaceTool = _ensure_bucket_st(bucket_tools, upper_bucket)
			var ground_h: float = 4.35 if subtype == "victorian_pub" else (3.85 if subtype == "chinatown_shophouse" else 0.0)
			var pub_st: SurfaceTool = null
			if subtype == "victorian_pub":
				pub_st = _ensure_bucket_st(bucket_tools, "pub_green" if pub_col == "forest_green" else "pub_burgundy")

			var eave_h: float = (h - 2.6) if (has_mansard and h >= 14.0) else h
			var uv_tile_m: float = 10.6
			var n: int = pts.size()
			var running_u: float = 0.0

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

				# 1. Ground-floor Victorian Pub Frontage (`london_pub_facade` PBR!) or Chinatown Shopfront!
				if subtype == "victorian_pub" and pub_st != null:
					var pu0: float = running_u / 7.8
					var pu1: float = (running_u + elen) / 7.8
					_emit_quad_uv(
						pub_st,
						Vector3(p0.x, 0.0, p0.y), Vector3(p1.x, 0.0, p1.y),
						Vector3(p1.x, ground_h, p1.y), Vector3(p0.x, ground_h, p0.y),
						Vector2(pu0, 1.0), Vector2(pu1, 1.0), Vector2(pu1, 0.0), Vector2(pu0, 0.0),
						nrm, Color.WHITE
					)
					# Projecting Victorian pub brass-trimmed cornice hood above ground floor
					var c0 := p0 + out_n2 * 0.42
					var c1 := p1 + out_n2 * 0.42
					var hood_col := Color("#163824") if pub_col == "forest_green" else Color("#46161B")
					_emit_quad_uv(
						trim_st,
						Vector3(p0.x, ground_h + 0.14, p0.y), Vector3(p1.x, ground_h + 0.14, p1.y),
						Vector3(c1.x, ground_h - 0.02, c1.y), Vector3(c0.x, ground_h - 0.02, c0.y),
						Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
						Vector3.UP, hood_col
					)
					# Flush storefront fascia signboard replacing the repeated frieze name!
					if elen >= 4.0:
						var f_var: int = int(LONDON_FASCIA_MAP.get(bid, b_idx % fascia_mats.size())) % fascia_mats.size()
						var f_st: SurfaceTool = _ensure_bucket_st(fascia_tools, "fascia_%d" % f_var)
						var fn0 := p0 + out_n2 * 0.045
						var fn1 := p1 + out_n2 * 0.045
						var f_rep: float = maxf(1.0, round(elen / 7.8))
						_emit_quad_uv(
							f_st,
							Vector3(fn0.x, ground_h - 0.80, fn0.y), Vector3(fn1.x, ground_h - 0.80, fn1.y),
							Vector3(fn1.x, ground_h - 0.08, fn1.y), Vector3(fn0.x, ground_h - 0.08, fn0.y),
							Vector2(0.0, 1.0), Vector2(f_rep, 1.0), Vector2(f_rep, 0.0), Vector2(0.0, 0.0),
							nrm, Color.WHITE
						)
						used_fascia_variants[f_var] = true
					has_trim = true
				elif subtype == "chinatown_shophouse":
					# Crimson & Jade-Green London Chinatown Shophouse Ground Band + Glowing Dim Sum Shop Bays!
					var f_col := Color("#7C1618") if (b_idx % 2 == 0) else Color("#144B34")
					_emit_quad_uv(
						trim_st,
						Vector3(p0.x, 0.0, p0.y), Vector3(p1.x, 0.0, p1.y),
						Vector3(p1.x, ground_h, p1.y), Vector3(p0.x, ground_h, p0.y),
						Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
						nrm, f_col
					)
					# Gold-trimmed upturned Chinatown shop awning
					var a0 := p0 + out_n2 * 0.65
					var a1 := p1 + out_n2 * 0.65
					_emit_quad_uv(
						trim_st,
						Vector3(p0.x, ground_h + 0.18, p0.y), Vector3(p1.x, ground_h + 0.18, p1.y),
						Vector3(a1.x, ground_h - 0.12, a1.y), Vector3(a0.x, ground_h - 0.12, a0.y),
						Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
						Vector3.UP, Color("#155A3E")
					)
					_emit_quad_uv(
						trim_st,
						Vector3(a0.x, ground_h - 0.24, a0.y), Vector3(a1.x, ground_h - 0.24, a1.y),
						Vector3(a1.x, ground_h - 0.10, a1.y), Vector3(a0.x, ground_h - 0.10, a0.y),
						Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
						nrm, Color("#D8A632")
					)
					# Glowing warm Chinatown restaurant window bays
					if elen >= 3.2:
						var bays: int = maxi(1, int(floor(elen / 3.6)))
						for bi in range(bays):
							var t0: float = (float(bi) + 0.10) / float(bays)
							var t1: float = (float(bi) + 0.90) / float(bays)
							var sg0 := p0.lerp(p1, t0) + out_n2 * 0.06
							var sg1 := p0.lerp(p1, t1) + out_n2 * 0.06
							_emit_quad_uv(
								shop_st,
								Vector3(sg0.x, 0.55, sg0.y), Vector3(sg1.x, 0.55, sg1.y),
								Vector3(sg1.x, ground_h - 0.55, sg1.y), Vector3(sg0.x, ground_h - 0.55, sg0.y),
								Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
								nrm, Color.WHITE
							)
							has_shop = true
					has_trim = true

				# 2. Upper Georgian Brick / Portland Stone Stories (`y = ground_h .. eave_h`)
				var wall_y0: float = ground_h
				var wall_h: float = maxf(eave_h - wall_y0, 2.0)
				var v_bot: float = 1.0
				var v_top: float = 1.0 - (wall_h / uv_tile_m)
				_emit_quad_uv(
					upper_st,
					Vector3(p0.x, wall_y0, p0.y), Vector3(p1.x, wall_y0, p1.y),
					Vector3(p1.x, eave_h, p1.y), Vector3(p0.x, eave_h, p0.y),
					Vector2(u0, v_bot), Vector2(u1, v_bot), Vector2(u1, v_top), Vector2(u0, v_top),
					nrm, Color.WHITE
				)

				# Classic Cream Portland Stone Roof Cornice Band
				var corn_proj: float = 0.34
				var cp0 := p0 + out_n2 * corn_proj
				var cp1 := p1 + out_n2 * corn_proj
				_emit_quad_uv(
					trim_st,
					Vector3(cp0.x, eave_h - 0.26, cp0.y), Vector3(cp1.x, eave_h - 0.26, cp1.y),
					Vector3(cp1.x, eave_h + 0.34, cp1.y), Vector3(cp0.x, eave_h + 0.34, cp0.y),
					Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
					nrm, Color("#D6CFC2")
				)
				has_trim = true

				# Illuminated Golden West End Theatre Marquee Canopy facing Shaftesbury Ave / Regent St!
				if subtype == "west_end_theatre" and elen >= 8.0 and (out_n2.y < -0.5 or out_n2.x > 0.5 or out_n2.x < -0.5):
					var m0 := p0.lerp(p1, 0.12) + out_n2 * 1.45
					var m1 := p0.lerp(p1, 0.88) + out_n2 * 1.45
					var b0 := p0.lerp(p1, 0.12)
					var b1 := p0.lerp(p1, 0.88)
					_emit_quad_uv(
						trim_st,
						Vector3(b0.x, 4.4, b0.y), Vector3(b1.x, 4.4, b1.y),
						Vector3(m1.x, 4.4, m1.y), Vector3(m0.x, 4.4, m0.y),
						Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
						Vector3.UP, Color("#242834")
					)
					_emit_quad_uv(
						shop_st,
						Vector3(m0.x, 3.85, m0.y), Vector3(m1.x, 3.85, m1.y),
						Vector3(m1.x, 4.55, m1.y), Vector3(m0.x, 4.55, m0.y),
						Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
						nrm, Color.WHITE
					)
					has_shop = true

				running_u += elen

			# 3. Sloped Welsh Slate Mansard Roof + Authentic London Brick Chimney Stacks & Terracotta Pots!
			var r_idx := Geometry2D.triangulate_polygon(pts)
			var centroid := _polygon_centroid_2d(pts)
			if has_mansard and h > eave_h + 0.5:
				var top_pts := PackedVector2Array()
				for pt in pts:
					top_pts.append(centroid.lerp(pt, 0.84))
				for i in range(n):
					var b0 := pts[i]
					var b1 := pts[(i + 1) % n]
					var t0 := top_pts[i]
					var t1 := top_pts[(i + 1) % n]
					var edge := b1 - b0
					var out_n2 := _outward_normal_2d(edge, s_area)
					var slope_n := Vector3(out_n2.x * 0.72, 0.69, out_n2.y * 0.72).normalized()
					_emit_quad_uv(
						roof_st,
						Vector3(b0.x, eave_h + 0.25, b0.y), Vector3(b1.x, eave_h + 0.25, b1.y),
						Vector3(t1.x, h, t1.y), Vector3(t0.x, h, t0.y),
						Vector2(0, 1), Vector2(edge.length() / 4.0, 1),
						Vector2(edge.length() / 4.0, 0), Vector2(0, 0),
						slope_n, Color.WHITE
					)
					has_roof = true
				var top_idx := Geometry2D.triangulate_polygon(top_pts)
				var ti: int = 0
				while ti + 2 < top_idx.size():
					var ta := top_pts[top_idx[ti]]
					var tb := top_pts[top_idx[ti + 1]]
					var tc := top_pts[top_idx[ti + 2]]
					_emit_tri_uv(
						roof_st,
						Vector3(ta.x, h, ta.y), Vector3(tb.x, h, tb.y), Vector3(tc.x, h, tc.y),
						Vector2(ta.x / 6.0, ta.y / 6.0), Vector2(tb.x / 6.0, tb.y / 6.0), Vector2(tc.x / 6.0, tc.y / 6.0),
						Vector3.UP, Color.WHITE
					)
					ti += 3
				# Iconic London Brick Chimney Stack + 3 Terracotta Chimney Pots on Georgian roofs!
				_emit_box_uv(trim_st, Vector3(centroid.x + 2.2, h + 1.1, centroid.y - 1.4), Vector3(1.9, 2.2, 0.9), Color("#7D4438"))
				for pot_i in [-0.52, 0.0, 0.52]:
					_emit_box_uv(trim_st, Vector3(centroid.x + 2.2 + pot_i, h + 2.45, centroid.y - 1.4), Vector3(0.24, 0.55, 0.24), Color("#B86242"))
				has_trim = true
			else:
				var ti2: int = 0
				while ti2 + 2 < r_idx.size():
					var a := pts[r_idx[ti2]]
					var b2 := pts[r_idx[ti2 + 1]]
					var c := pts[r_idx[ti2 + 2]]
					_emit_tri_uv(
						roof_st,
						Vector3(a.x, h, a.y), Vector3(b2.x, h, b2.y), Vector3(c.x, h, c.y),
						Vector2(a.x / 8.0, a.y / 8.0), Vector2(b2.x / 8.0, b2.y / 8.0), Vector2(c.x / 8.0, c.y / 8.0),
						Vector3.UP, Color.WHITE
					)
					has_roof = true
					ti2 += 3

			# Exact ConvexPolygonShape3D Building Collider (0 walkable-zone overlaps!)
			_add_exact_building_collider(collider_sb, pts, h, r_idx)

		var sc_mesh := ArrayMesh.new()
		var surf_idx: int = 0
		for b_key in bucket_tools.keys():
			var b_st: SurfaceTool = bucket_tools[b_key]
			b_st.generate_tangents()
			b_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, style_mats.get(String(b_key), mat_georgian))
			surf_idx += 1
		if has_roof:
			roof_st.generate_tangents()
			roof_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, slate_roof_mat)
			surf_idx += 1
		if has_trim:
			trim_st.generate_tangents()
			trim_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, trim_mat)
			surf_idx += 1
		if has_shop:
			shop_st.commit(sc_mesh)
			sc_mesh.surface_set_material(surf_idx, shop_glow_mat)
			surf_idx += 1
		for fkey in fascia_tools.keys():
			var f_st: SurfaceTool = fascia_tools[fkey]
			f_st.commit(sc_mesh)
			var f_idx: int = int(String(fkey).replace("fascia_", ""))
			sc_mesh.surface_set_material(surf_idx, fascia_mats[f_idx % fascia_mats.size()])
			surf_idx += 1

		var sc_mi := MeshInstance3D.new()
		sc_mi.name = "LondonSubChunk_%s" % key
		sc_mi.mesh = sc_mesh
		subchunks_root.add_child(sc_mi)
		subchunk_nodes[key] = sc_mi

	_distinct_fascias_used = used_fascia_variants.size()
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
		0.85,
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
# 3. 45 Gently Swaying Overhead Gerrard Street Red Chinese Silk Lanterns
# ---------------------------------------------------------------------------

func _build_chinatown_hanging_lanterns(parent: Node3D, spans: Array) -> int:
	if spans.is_empty():
		return 0

	var root_l := Node3D.new()
	root_l.name = "GerrardStChinatownLanterns"
	parent.add_child(root_l)

	var wire_mat := StandardMaterial3D.new()
	wire_mat.albedo_color = Color("#181A1F")
	wire_mat.roughness = 0.72

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color("#E0B238")
	gold_mat.metallic = 0.85
	gold_mat.roughness = 0.26

	var silk_mat := StandardMaterial3D.new()
	silk_mat.albedo_color = Color("#E6241C")
	silk_mat.roughness = 0.24
	silk_mat.emission_enabled = true
	silk_mat.emission = Color("#FF3418")
	silk_mat.emission_energy_multiplier = 0.85
	_emissive_targets.append({
		"mat": silk_mat,
		"day": 0.75,
		"sunset": 1.85,
		"twilight": 3.40,
		"pulse": 0.08,
		"active_base": 0.75,
	})

	# Shared pure-ArrayMesh silk lantern (orb + gold end-caps + tassel - ZERO raw Godot primitives!)
	var l_silk_st := SurfaceTool.new()
	l_silk_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_emit_uv_sphere(l_silk_st, Vector3(0.0, -0.34, 0.0), 0.28, 0.22, 10, 6, Color.WHITE)
	_emit_cylinder_uv(l_silk_st, Vector3(0.0, -0.71, 0.0), 0.035, 0.015, 0.26, 6, Color.WHITE)

	var l_gold_st := SurfaceTool.new()
	l_gold_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_emit_cylinder_uv(l_gold_st, Vector3(0.0, -0.12, 0.0), 0.13, 0.13, 0.06, 8, Color.WHITE)
	_emit_cylinder_uv(l_gold_st, Vector3(0.0, -0.56, 0.0), 0.13, 0.13, 0.06, 8, Color.WHITE)

	var lantern_mesh := ArrayMesh.new()
	l_silk_st.commit(lantern_mesh)
	lantern_mesh.surface_set_material(0, silk_mat)
	l_gold_st.commit(lantern_mesh)
	lantern_mesh.surface_set_material(1, gold_mat)

	var total_lanterns: int = 0

	for sp_i in range(spans.size()):
		var sp: Dictionary = spans[sp_i]
		var z_pos: float = float(sp.get("z", -30.0))
		var x0: float = float(sp.get("x0", -10.5))
		var x1: float = float(sp.get("x1", 10.5))
		var y_base: float = float(sp.get("y", 5.8))
		var cnt: int = int(sp.get("count", 7))
		var span_w: float = absf(x1 - x0)

		# Overhead catenary cable bar (pure ArrayMesh!)
		var w_st := SurfaceTool.new()
		w_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_emit_box_uv(w_st, Vector3.ZERO, Vector3(span_w, 0.035, 0.035), Color.WHITE)
		var wire_mi := MeshInstance3D.new()
		wire_mi.name = "ChinatownLanternWire_%02d" % sp_i
		wire_mi.mesh = w_st.commit()
		wire_mi.position = Vector3(0.5 * (x0 + x1), y_base - 0.15, z_pos)
		wire_mi.material_override = wire_mat
		wire_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wire_mi.visibility_range_end = 95.0
		root_l.add_child(wire_mi)

		for li in range(cnt):
			var u: float = (float(li) + 0.5) / float(maxi(cnt, 1))
			var lx: float = lerpf(x0, x1, u)
			var sag: float = 0.55 * (1.0 - pow(u * 2.0 - 1.0, 2.0))
			var ly: float = y_base - sag

			var piv := MeshInstance3D.new()
			piv.name = "ChinatownLantern_%02d_%02d" % [sp_i, li]
			piv.position = Vector3(lx, ly, z_pos)
			piv.mesh = lantern_mesh
			piv.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			piv.visibility_range_end = 95.0
			root_l.add_child(piv)

			_hanging_lanterns.append({
				"pivot": piv,
				"phase": float(sp_i) * 1.15 + float(li) * 0.62,
				"amp": 0.085 + float(li % 3) * 0.018,
			})
			total_lanterns += 1

	return total_lanterns


# ---------------------------------------------------------------------------
# 4. 34 Interactive Tier-A Physical-Reaction London WorldProps
# ---------------------------------------------------------------------------

func _build_london_props(
	parent: Node3D,
	props_arr: Array,
	prop_meta: Dictionary
) -> Dictionary:
	var counts: Dictionary = {}
	var props_root := Node3D.new()
	props_root.name = "InteractiveLondonProps"
	parent.add_child(props_root)

	var shared_emissive_mats: Dictionary = {}

	for p in props_arr:
		var pid: String = String(p.get("id", "london_prop"))
		var v1_kind: String = String(p.get("kind", "stone_planter"))
		var pmeta: Dictionary = prop_meta.get(pid, {})
		var london_kind: String = String(pmeta.get("london_kind", v1_kind))
		counts[london_kind] = int(counts.get(london_kind, 0)) + 1

		var pos_arr: Array = p.get("pos_xz", [0.0, 0.0])
		var pos_xz := Vector2(float(pos_arr[0]), float(pos_arr[1]))
		var rad: float = float(p.get("radius_m", 0.5))
		var h: float = float(p.get("height_m", 1.8))
		var mask: int = int(p.get("material_mask", 1))
		var init_state: String = String(p.get("initial_state", "NORMAL"))
		var yaw_rad: float = deg_to_rad(float(pmeta.get("yaw_deg", 0.0)))

		var wp := WorldPropCls.new()
		wp.configure(pid, v1_kind, pos_xz, rad, h, mask, init_state, 0, true, Vector2.ZERO, yaw_rad)
		props_root.add_child(wp)

		_apply_london_prop_visual(wp, london_kind, h, shared_emissive_mats)
		world_props[pid] = wp

		# Obstacle registration (4 pillar circles for open walkable Chinatown Paifang Gate!)
		if london_kind == "london_chinatown_arch":
			var cos_y: float = cos(yaw_rad)
			var sin_y: float = sin(yaw_rad)
			for lx in [-5.0, -2.85, 2.85, 5.0]:
				var pier := Vector2(pos_xz.x + float(lx) * cos_y, pos_xz.y - float(lx) * sin_y)
				_obstacle_circles.append({
					"id": "%s_pillar_%.1f" % [pid, float(lx)],
					"center_xz": pier,
					"radius_m": 0.62,
					"kind": "london_paifang_pillar",
				})
		else:
			_obstacle_circles.append({
				"id": pid,
				"center_xz": pos_xz,
				"radius_m": maxf(rad, 0.45) + 0.22,
				"kind": london_kind,
			})

	return counts


func _apply_london_prop_visual(
	wp: WorldPropCls,
	london_kind: String,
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

	# Replace default arch collider on Chinatown Paifang Gate with exact 4 pillar colliders so central 5.1m stays OPEN!
	if london_kind == "london_chinatown_arch":
		for ch in wp.get_children():
			if ch is StaticBody3D:
				wp.remove_child(ch)
				ch.free()
		for lx in [-5.0, -2.85, 2.85, 5.0]:
			var sb := StaticBody3D.new()
			sb.name = "PaifangPillarCol_%.1f" % float(lx)
			sb.collision_layer = 2
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = 0.42
			cyl.height = 5.4
			cs.shape = cyl
			cs.position = Vector3(float(lx), 2.7, 0.0)
			sb.add_child(cs)
			wp.add_child(sb)

	var glb_file: String = ""
	match london_kind:
		"london_red_phone_box":
			glb_file = "london_red_phone_box.glb"
		"london_chinatown_arch":
			glb_file = "london_chinatown_arch.glb"
		"london_victorian_lamp":
			glb_file = "london_victorian_lamp.glb"
		"london_pub_planter_bench":
			glb_file = "london_pub_planter_bench.glb"

	var mounted_meshes: Array[MeshInstance3D] = []
	if not glb_file.is_empty():
		var packed := _load_glb_packed_scene(LONDON_PROP_DIR + glb_file)
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				inst.name = "LondonGLBModel"
				vis_root.add_child(inst)
				_collect_meshes_recursive(inst, mounted_meshes)
				var bounds := _compute_local_aabb(inst, mounted_meshes)
				if bounds.size.y > 0.05:
					var sf: float = 1.0
					if bounds.size.y < target_h * 0.72 or bounds.size.y > target_h * 1.35:
						sf = target_h / bounds.size.y
					inst.scale = Vector3.ONE * sf
					inst.position.y = -bounds.position.y * sf

				if london_kind == "london_red_phone_box":
					_register_glb_emissive_materials(inst, shared_emissive_mats, 0.48, 1.45, 2.75, 0.03)
				elif london_kind == "london_chinatown_arch":
					_register_glb_emissive_materials(inst, shared_emissive_mats, 0.80, 1.80, 3.25, 0.07)
				elif london_kind == "london_victorian_lamp":
					_register_glb_emissive_materials(inst, shared_emissive_mats, 0.55, 1.75, 3.15, 0.04)

	if mounted_meshes.is_empty():
		_build_london_fire_standpipe_visual(vis_root, mounted_meshes)

	wp._glb_meshes = mounted_meshes
	wp._uses_glb = true
	wp.sync_from_sim(wp.sim_node)


func _build_london_fire_standpipe_visual(vis_root: Node3D, out_meshes: Array[MeshInstance3D]) -> void:
	# Authentic Sculpted Victorian London Crimson-and-Brass Fire Hydrant using Blender GLB (ZERO raw primitives!)
	var packed := _load_glb_packed_scene("res://assets/world/props/nyc_dep_hydrant.glb")
	if packed != null:
		var inst := packed.instantiate() as Node3D
		if inst != null:
			vis_root.add_child(inst)
			inst.scale = Vector3(0.95, 1.04, 0.95)
			var crimson_mat := StandardMaterial3D.new()
			crimson_mat.albedo_color = Color("#B01C24")
			crimson_mat.metallic = 0.50
			crimson_mat.roughness = 0.30
			var stack: Array[Node] = [inst]
			while not stack.is_empty():
				var n: Node = stack.pop_back()
				if n is MeshInstance3D:
					var mi := n as MeshInstance3D
					mi.material_override = crimson_mat
					out_meshes.append(mi)
				for ch in n.get_children():
					stack.append(ch)
			return


# ---------------------------------------------------------------------------
# 5. Cruising Red London Double-Decker Buses & Black Hackney Cabs
# ---------------------------------------------------------------------------

func _build_london_buses(parent: Node3D, routes: Array) -> int:
	if routes.is_empty():
		return 0
	var packed := _load_glb_packed_scene(LONDON_PROP_DIR + "london_double_decker_bus.glb")
	if packed == null:
		return 0

	var root_v := Node3D.new()
	root_v.name = "LondonDoubleDeckerBuses"
	parent.add_child(root_v)

	var shared_emi: Dictionary = {}
	var spawned: int = 0
	for i in range(routes.size()):
		var rt: Dictionary = routes[i]
		var a_arr: Array = rt.get("a", [-100.0, 31.2])
		var b_arr: Array = rt.get("b", [100.0, 31.2])
		var a := Vector2(float(a_arr[0]), float(a_arr[1]))
		var b := Vector2(float(b_arr[0]), float(b_arr[1]))
		var t0: float = float(rt.get("phase", 0.35))
		var p: Vector2 = a.lerp(b, t0)
		var dir2: Vector2 = (b - a).normalized()
		var yaw: float = atan2(dir2.x, dir2.y)

		var bus_root := Node3D.new()
		bus_root.name = "LondonBus_%02d" % i
		bus_root.position = Vector3(p.x, 0.0, p.y)
		bus_root.rotation.y = yaw
		root_v.add_child(bus_root)

		var inst := packed.instantiate() as Node3D
		if inst == null:
			continue
		inst.name = "LondonBusGLB"
		bus_root.add_child(inst)

		var meshes: Array[MeshInstance3D] = []
		_collect_meshes_recursive(inst, meshes)
		var tb := _compute_local_aabb(inst, meshes)
		var base_y: float = 0.0
		if tb.size.length() > 0.1:
			var long_axis: float = maxf(tb.size.x, tb.size.z)
			var sf: float = 1.0
			if long_axis < 7.5 or long_axis > 11.5:
				sf = 9.5 / maxf(long_axis, 0.1)
			inst.scale = Vector3.ONE * sf
			if tb.size.x > tb.size.z * 1.2:
				inst.rotation.y = PI * 0.5
			base_y = -tb.position.y * sf
			inst.position.y = base_y

		_register_glb_emissive_materials(inst, shared_emi, 0.48, 1.35, 2.45, 0.0)
		_buses.append({
			"node": bus_root,
			"visual": inst,
			"base_y": base_y,
			"a": a,
			"b": b,
			"length": a.distance_to(b),
			"speed": float(rt.get("speed", 6.2)),
			"t": t0,
		})
		spawned += 1

	return spawned


func _build_london_cabs(parent: Node3D, routes: Array) -> int:
	if routes.is_empty():
		return 0
	var packed := _load_glb_packed_scene(LONDON_PROP_DIR + "london_black_cab.glb")
	if packed == null:
		return 0

	var root_v := Node3D.new()
	root_v.name = "LondonBlackCabs"
	parent.add_child(root_v)

	var shared_emi: Dictionary = {}
	var spawned: int = 0
	for i in range(routes.size()):
		var rt: Dictionary = routes[i]
		var a_arr: Array = rt.get("a", [-100.0, 33.6])
		var b_arr: Array = rt.get("b", [100.0, 33.6])
		var a := Vector2(float(a_arr[0]), float(a_arr[1]))
		var b := Vector2(float(b_arr[0]), float(b_arr[1]))
		var t0: float = float(rt.get("phase", 0.25))
		var p: Vector2 = a.lerp(b, t0)
		var dir2: Vector2 = (b - a).normalized()
		var yaw: float = atan2(dir2.x, dir2.y)

		var cab_root := Node3D.new()
		cab_root.name = "LondonBlackCab_%02d" % i
		cab_root.position = Vector3(p.x, 0.0, p.y)
		cab_root.rotation.y = yaw
		root_v.add_child(cab_root)

		var inst := packed.instantiate() as Node3D
		if inst == null:
			continue
		inst.name = "LondonBlackCabGLB"
		cab_root.add_child(inst)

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
		_cabs.append({
			"node": cab_root,
			"visual": inst,
			"base_y": base_y,
			"a": a,
			"b": b,
			"length": a.distance_to(b),
			"speed": float(rt.get("speed", 7.8)),
			"t": t0,
		})
		spawned += 1

	return spawned


# ---------------------------------------------------------------------------
# 6. Mobile-Safe MultiMesh Gentle Diagonal London Drizzle (160 Raindrops!)
# ---------------------------------------------------------------------------

func _build_london_drizzle_multimesh(parent: Node3D) -> void:
	# Ultra-lean 4-tri crossed translucent raindrop streak mesh (visible from all 360-deg camera angles!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = 0.011
	var hh: float = 0.28
	var col := Color(0.80, 0.89, 1.0, 0.36)
	# Plane 1 (XY)
	_emit_quad_uv(
		st,
		Vector3(-hw, -hh, 0.0), Vector3(hw, -hh, 0.0), Vector3(hw, hh, 0.0), Vector3(-hw, hh, 0.0),
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
		Vector3.BACK, col
	)
	# Plane 2 (ZY)
	_emit_quad_uv(
		st,
		Vector3(0.0, -hh, -hw), Vector3(0.0, -hh, hw), Vector3(0.0, hh, hw), Vector3(0.0, hh, -hw),
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
		Vector3.RIGHT, col
	)
	var drop_mesh := st.commit()

	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.80, 0.89, 1.0, 0.34)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	dmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	_drizzle_mmi = MultiMeshInstance3D.new()
	_drizzle_mmi.name = "LondonGentleDrizzle_MM"
	_drizzle_mmi.material_override = dmat
	_drizzle_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drizzle_mmi.visible = false  # Ignites automatically in Rainy London Twilight!

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = drop_mesh
	mm.instance_count = DRIZZLE_DROP_COUNT
	_drizzle_mmi.multimesh = mm

	_drizzle_states.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 18881109
	var tilt_b := Basis.from_euler(Vector3(0.06, 0.0, 0.16))
	for i in range(DRIZZLE_DROP_COUNT):
		var px: float = rng.randf_range(-24.0, 24.0)
		var py: float = rng.randf_range(0.5, 18.0)
		var pz: float = rng.randf_range(-24.0, 24.0)
		var slen: float = rng.randf_range(0.75, 1.35)
		var ds: Dictionary = {
			"pos": Vector3(px, py, pz),
			"fall_spd": rng.randf_range(9.5, 13.5),
			"wind_x": rng.randf_range(1.4, 2.1),
			"wind_z": rng.randf_range(0.4, 0.9),
			"streak_len": slen,
			"respawn_y": rng.randf_range(14.5, 19.5),
		}
		_drizzle_states.append(ds)
		mm.set_instance_transform(i, Transform3D(tilt_b.scaled(Vector3(1.0, slen, 1.0)), ds["pos"]))

	parent.add_child(_drizzle_mmi)


# ---------------------------------------------------------------------------
# 7. Stitched NavigationRegion3D & 8. Rigged 3D London Pedestrians
# ---------------------------------------------------------------------------

func _build_walkable_navigation(parent: Node3D, zones_arr: Array) -> Dictionary:
	var region := NavigationRegion3D.new()
	region.name = "LondonWalkableNavRegion"
	var nav_mesh := NavigationMesh.new()

	# Unified 0.5 m quantized coordinate-grid decomposition across ALL walkable_zones:
	# - Collects every zone boundary + 2.0 m grid line into a single sorted X/Z lattice;
	# - Deduplicates occupied (xi, zi) cells BEFORE emitting any NavigationMesh quad;
	# - Guarantees strictly disjoint polygons, ZERO overlapping slivers, ZERO T-junctions,
	#   and every shared edge owned by at most 2 polygons -> 0 Godot NavigationRegion3D warnings!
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


func _build_london_pedestrians(parent: Node3D) -> int:
	london_pedestrians = PedCrowdCls.new()
	london_pedestrians.name = "LondonPedestrianCrowd"
	parent.add_child(london_pedestrians)
	london_pedestrians.set_obstacles(_obstacle_circles, _building_footprints_world, Vector3.ZERO)
	london_pedestrians.spawn_crowd(PEDESTRIAN_COUNT, Vector3.ZERO)

	# Dress strolling Soho Londoners in tailored trenchcoats, navy, burgundy & tweed + classic British rain umbrellas!
	_umbrella_ped_count = 0
	var umbrella_colors: Array[Color] = [
		Color("#161A22"),  # Classic Savile Row obsidian umbrella
		Color("#1E4534"),  # British racing green umbrella
		Color("#5E1E2B"),  # Soho oxblood burgundy umbrella
		Color("#213452"),  # Mayfair navy umbrella
	]
	for i in range(london_pedestrians.agents.size()):
		var ag: Dictionary = london_pedestrians.agents[i]
		var n: Node3D = ag.get("node", null)
		if n == null or not is_instance_valid(n):
			continue
		var coat_col: Color = LONDON_COAT_PALETTE[i % LONDON_COAT_PALETTE.size()]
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
		# Equip 7 of 12 strolling Londoners with sculpted ArrayMesh domed rain umbrellas (ZERO raw primitives!)
		if i % 2 == 0 or i == 1:
			_attach_london_umbrella(n, umbrella_colors[i % umbrella_colors.size()])
			_umbrella_ped_count += 1
	return london_pedestrians.agents.size()


func get_london_rain_puddle_count() -> int:
	return _rain_puddle_count


func get_umbrella_pedestrian_count() -> int:
	return _umbrella_ped_count


func _build_london_rain_puddles(parent: Node3D) -> void:
	## London Atmosphere: 7 glossy wet specular rain puddles across Soho/Chinatown cobbles
	## built strictly as organic irregular ArrayMesh discs (ZERO raw PlaneMesh/CylinderMesh!).
	## Positioned at y = 0.106 (above Soho Courtyard deck_y = 0.092 & Yorkstone medallion y = 0.100).
	var specs: Array[Dictionary] = [
		{"pos": Vector3(3.4, 0.106, -6.8), "rx": 2.35, "rz": 1.62, "seed": 1.1},
		{"pos": Vector3(-7.8, 0.106, -4.2), "rx": 1.95, "rz": 1.48, "seed": 2.4},
		{"pos": Vector3(11.2, 0.106, -10.5), "rx": 2.10, "rz": 1.35, "seed": 3.7},
		{"pos": Vector3(-11.4, 0.106, -13.2), "rx": 2.25, "rz": 1.55, "seed": 4.9},
		{"pos": Vector3(1.2, 0.106, 4.6), "rx": 2.45, "rz": 1.72, "seed": 6.2},
		{"pos": Vector3(-5.6, 0.106, 9.8), "rx": 1.85, "rz": 1.40, "seed": 7.5},
		{"pos": Vector3(14.5, 0.106, 3.2), "rx": 2.05, "rz": 1.45, "seed": 8.8},
	]
	# Mirror-slick dark wet Soho rainwater puddle material (reflects pub glow & Chinatown lanterns naturally!)
	var std := StandardMaterial3D.new()
	std.resource_name = "LondonSpecularRainPuddleMat"
	std.albedo_color = Color(0.05, 0.09, 0.16, 0.72)
	std.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	std.roughness = 0.02
	std.metallic = 0.52
	std.clearcoat_enabled = true
	std.clearcoat = 1.0
	std.clearcoat_roughness = 0.02
	std.rim_enabled = true
	std.rim = 0.45
	std.rim_tint = 0.78
	std.cull_mode = BaseMaterial3D.CULL_DISABLED
	var puddle_mat: Material = std

	var p_root := Node3D.new()
	p_root.name = "LondonSpecularRainPuddles"
	parent.add_child(p_root)

	var segs := 20
	for pi in range(specs.size()):
		var sp: Dictionary = specs[pi]
		var rx: float = float(sp["rx"])
		var rz: float = float(sp["rz"])
		var sd: float = float(sp["seed"])
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var ring: Array[Vector3] = []
		var uvs: Array[Vector2] = []
		for k in range(segs):
			var a: float = float(k) * TAU / float(segs)
			var wobble: float = 1.0 + 0.14 * sin(a * 3.0 + sd) + 0.08 * cos(a * 5.0 - sd * 1.4)
			var px: float = cos(a) * rx * wobble
			var pz: float = sin(a) * rz * wobble
			ring.append(Vector3(px, 0.0, pz))
			uvs.append(Vector2(0.5 + (px / (rx * 2.4)), 0.5 + (pz / (rz * 2.4))))
		for k in range(segs):
			var nk: int = (k + 1) % segs
			# Front-facing clockwise winding from +Y above so top surface is NEVER back-face culled!
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0.5, 0.5))
			st.add_vertex(Vector3.ZERO)
			st.set_normal(Vector3.UP)
			st.set_uv(uvs[k])
			st.add_vertex(ring[k])
			st.set_normal(Vector3.UP)
			st.set_uv(uvs[nk])
			st.add_vertex(ring[nk])
		var pmi := MeshInstance3D.new()
		pmi.name = "LondonRainPuddle_%02d" % pi
		pmi.mesh = st.commit()
		pmi.material_override = puddle_mat
		pmi.position = sp["pos"] as Vector3
		pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p_root.add_child(pmi)
	_rain_puddle_count = specs.size()


static func _get_london_umbrella_mesh() -> ArrayMesh:
	if _london_umbrella_mesh_cache != null:
		return _london_umbrella_mesh_cache
	var mesh := ArrayMesh.new()
	# Surface 0: Sculpted 8-panel scalloped rain canopy dome (pure ArrayMesh!)
	var cst := SurfaceTool.new()
	cst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ribs := 8
	var r_mid := 0.34
	var r_rim := 0.58
	var y_apex := 1.05
	var y_mid := 0.96
	var y_rim := 0.78
	for k in range(ribs):
		var a0: float = float(k) * TAU / float(ribs)
		var a1: float = float((k + 1) % ribs) * TAU / float(ribs)
		var apex := Vector3(0.0, y_apex, 0.0)
		var m0 := Vector3(cos(a0) * r_mid, y_mid, sin(a0) * r_mid)
		var m1 := Vector3(cos(a1) * r_mid, y_mid, sin(a1) * r_mid)
		var e0 := Vector3(cos(a0) * r_rim, y_rim, sin(a0) * r_rim)
		var e1 := Vector3(cos(a1) * r_rim, y_rim, sin(a1) * r_rim)
		var n_top := (m0 - apex).cross(m1 - apex).normalized()
		cst.set_normal(n_top)
		cst.add_vertex(apex)
		cst.add_vertex(m1)
		cst.add_vertex(m0)
		var n_sk := (e0 - m0).cross(m1 - m0).normalized()
		cst.set_normal(n_sk)
		cst.add_vertex(m0)
		cst.add_vertex(m1)
		cst.add_vertex(e1)
		cst.add_vertex(m0)
		cst.add_vertex(e1)
		cst.add_vertex(e0)
	cst.commit(mesh)

	# Surface 1: Slender umbrella shaft, brass tip ferrule & wooden J-hook handle (pure ArrayMesh!)
	var sst := SurfaceTool.new()
	sst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sh_segs := 6
	var r_sh := 0.014
	for k in range(sh_segs):
		var a0: float = float(k) * TAU / float(sh_segs)
		var a1: float = float((k + 1) % sh_segs) * TAU / float(sh_segs)
		var b0 := Vector3(cos(a0) * r_sh, 0.0, sin(a0) * r_sh)
		var b1 := Vector3(cos(a1) * r_sh, 0.0, sin(a1) * r_sh)
		var t0 := Vector3(cos(a0) * r_sh, y_apex + 0.09, sin(a0) * r_sh)
		var t1 := Vector3(cos(a1) * r_sh, y_apex + 0.09, sin(a1) * r_sh)
		var n := Vector3(cos(0.5 * (a0 + a1)), 0.0, sin(0.5 * (a0 + a1))).normalized()
		sst.set_normal(n)
		sst.add_vertex(b0)
		sst.add_vertex(b1)
		sst.add_vertex(t1)
		sst.add_vertex(b0)
		sst.add_vertex(t1)
		sst.add_vertex(t0)
	sst.commit(mesh)
	_london_umbrella_mesh_cache = mesh
	return mesh


static func _attach_london_umbrella(ped_node: Node3D, canopy_col: Color) -> void:
	var umb := MeshInstance3D.new()
	umb.name = "LondonRainUmbrella"
	umb.mesh = _get_london_umbrella_mesh()
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = canopy_col
	cmat.roughness = 0.28
	cmat.clearcoat_enabled = true
	cmat.clearcoat = 0.72
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color("#2C221A")
	smat.roughness = 0.45
	smat.metallic = 0.35
	umb.set_surface_override_material(0, cmat)
	umb.set_surface_override_material(1, smat)
	# Held naturally at right shoulder height tilting slightly into the London rain!
	umb.position = Vector3(-0.24, 1.06, 0.14)
	umb.rotation_degrees = Vector3(11.0, 0.0, -7.0)
	ped_node.add_child(umb)


# ---------------------------------------------------------------------------
# 9. Distant London West End Skyline Ring & 10. Twilight Accent Light Pools
# ---------------------------------------------------------------------------

func _build_distant_london_skyline(parent: Node3D) -> void:
	# Horizon skirt built as pure ArrayMesh (ZERO raw PlaneMesh!)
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
	skirt_mi.name = "DistantLondonHorizonSkirt"
	skirt_mi.mesh = sk_st.commit()
	skirt_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var skirt_mat := StandardMaterial3D.new()
	skirt_mat.albedo_color = Color("#282D36")
	skirt_mat.roughness = 0.88
	skirt_mi.material_override = skirt_mat
	parent.add_child(skirt_mi)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 18590531
	var ring_count: int = 28
	for i in range(ring_count):
		var a: float = (float(i) / float(ring_count)) * TAU
		var dist: float = rng.randf_range(150.0, 182.0)
		var cx: float = cos(a) * dist
		var cz: float = sin(a) * dist
		var bw: float = rng.randf_range(18.0, 32.0)
		var bd: float = rng.randf_range(16.0, 26.0)
		var bh: float = rng.randf_range(24.0, 46.0)
		var shade: float = rng.randf_range(0.50, 0.66)
		_emit_box_uv(st, Vector3(cx, bh * 0.5, cz), Vector3(bw, bh, bd), Color(shade * 0.96, shade * 0.94, shade * 0.98))

	# Iconic distant Westminster Clock Tower silhouette spire on the southern horizon!
	_emit_box_uv(st, Vector3(28.0, 44.0, 168.0), Vector3(11.0, 88.0, 11.0), Color("#6A6862"))
	_emit_box_uv(st, Vector3(28.0, 94.0, 168.0), Vector3(6.5, 16.0, 6.5), Color("#464D58"))
	st.generate_tangents()

	var sky_mi := MeshInstance3D.new()
	sky_mi.name = "DistantLondonSkylineRing"
	sky_mi.mesh = st.commit()
	sky_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sky_mat := _make_tracked_facade_mat(
		"london_distant_skyline",
		"london_georgian_brick",
		"london_window_emission.png",
		Color("#5E5B62"),
		Color(0.62, 0.64, 0.72),
		0.05,
		0.08, 0.55, 1.30
	)
	sky_mat.uv1_scale = Vector3(2.0, 2.6, 1.0)
	sky_mi.material_override = sky_mat
	parent.add_child(sky_mi)


func _build_twilight_accent_lights(parent: Node3D) -> void:
	# 6 lightweight mobile-safe unshadowed OmniLight3D pools washing Soho Courtyard
	# in warm Victorian pub amber, Chinatown crimson lantern glow & K6 scarlet-gold!
	var specs: Array[Dictionary] = [
		{"name": "LondonPool_Paifang",    "pos": Vector3(  0.0, 5.2, -21.5), "col": Color("#FF4628"), "energy": 14.0, "range": 34.0},
		{"name": "LondonPool_GerrardSt",  "pos": Vector3(  0.0, 5.0, -40.0), "col": Color("#FF3E22"), "energy": 12.0, "range": 32.0},
		{"name": "LondonPool_WestPubs",   "pos": Vector3(-20.5, 5.2,   0.0), "col": Color("#FFB652"), "energy": 13.0, "range": 34.0},
		{"name": "LondonPool_EastPubs",   "pos": Vector3( 20.5, 5.2,   0.0), "col": Color("#FFB652"), "energy": 13.0, "range": 34.0},
		{"name": "LondonPool_K6_South",   "pos": Vector3(  0.0, 6.0,  18.5), "col": Color("#FFC46E"), "energy": 11.0, "range": 34.0},
		{"name": "LondonPool_Courtyard",  "pos": Vector3(  0.0, 7.5,  -2.0), "col": Color("#FFD69A"), "energy":  9.5, "range": 36.0},
	]
	var lights_root := Node3D.new()
	lights_root.name = "LondonTwilightLightPools"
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
				if (
					std.emission_enabled
					or rname.contains("emissive")
					or rname.contains("lantern")
					or rname.contains("headlight")
					or rname.contains("transom")
					or rname.contains("taxisign")
					or rname.contains("destscroll")
				):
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
# Geometry, Polygon Distance, NavMesh & Transform Helpers
# ---------------------------------------------------------------------------

func _dist_to_polygon_edges(pt: Vector2, ring: PackedVector2Array) -> float:
	var best: float = 1e9
	var n: int = ring.size()
	for i in range(n):
		var a := ring[i]
		var b := ring[(i + 1) % n]
		var c := Geometry2D.get_closest_point_to_segment(pt, a, b)
		best = minf(best, pt.distance_to(c))
	return best


func _closest_point_on_polygon(pt: Vector2, ring: PackedVector2Array) -> Dictionary:
	var s_area: float = _polygon_signed_area_2d(ring)
	var best_d2: float = 1e18
	var best_pt := pt
	var best_nrm := Vector2(1.0, 0.0)
	var n: int = ring.size()
	for i in range(n):
		var a := ring[i]
		var b := ring[(i + 1) % n]
		var c := Geometry2D.get_closest_point_to_segment(pt, a, b)
		var d2: float = pt.distance_squared_to(c)
		if d2 < best_d2:
			best_d2 = d2
			best_pt = c
			var edge := b - a
			if edge.length_squared() > 1e-6:
				best_nrm = _outward_normal_2d(edge, s_area)
	return {"point": best_pt, "normal": best_nrm}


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


func _emit_zebra_crosswalk(
	st: SurfaceTool,
	pa: Vector2, pb: Vector2,
	band_width_m: float, bar_thickness_m: float, bar_pitch_m: float,
	y_pos: float, col: Color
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


func _enhance_london_trainer_nametags() -> void:
	## Add a sleek dark translucent rounded-pill ArrayMesh backdrop behind London floating trainer
	## nametags + boost outline contrast so `ARTHUR · TOCKWIND` & `PRIYA · STRUMHOLLOW` read crisply
	## against sunlit Soho cream shop windows (0 raw Godot primitives!).
	var parent_n := get_parent()
	if parent_n == null:
		return
	var trainers_node: Node = parent_n.get_node_or_null("LondonNPCTrainers")
	if trainers_node == null:
		for sib in parent_n.get_children():
			if sib != self and sib.has_method("get_active_city_id") and String(sib.call("get_active_city_id")) == CITY_ID:
				trainers_node = sib
				break
	if trainers_node == null or not is_instance_valid(trainers_node):
		return

	for child in trainers_node.get_children():
		if not (child is Node3D) or not child.name.begins_with("Trainer_"):
			continue
		var tr_root := child as Node3D
		var main_lbl := tr_root.get_node_or_null("NametagMain") as Label3D
		var acc_lbl := tr_root.get_node_or_null("NametagAccent") as Label3D
		if main_lbl == null:
			continue

		# Strengthen contrast outlines on both floating 3D labels
		main_lbl.outline_size = 12
		main_lbl.outline_modulate = Color(0.03, 0.04, 0.08, 0.98)
		main_lbl.render_priority = 2
		if acc_lbl != null:
			acc_lbl.outline_size = 9
			acc_lbl.outline_modulate = Color(0.03, 0.04, 0.08, 0.96)
			acc_lbl.render_priority = 2

		if tr_root.get_node_or_null("NametagBackdropPill") != null:
			continue

		var pill_w: float = clampf(float(main_lbl.text.length()) * 0.062 + 0.28, 0.92, 1.62)
		var pill_h: float = 0.30
		var pill_mesh := _build_rounded_pill_array_mesh(pill_w, pill_h, 0.11, -0.018)
		var pill_mat := StandardMaterial3D.new()
		pill_mat.albedo_color = Color(0.05, 0.07, 0.11, 0.72)
		pill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pill_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		pill_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		pill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		pill_mat.render_priority = 1

		var pill_mi := MeshInstance3D.new()
		pill_mi.name = "NametagBackdropPill"
		pill_mi.mesh = pill_mesh
		pill_mi.material_override = pill_mat
		pill_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mid_y: float = main_lbl.position.y + (0.075 if acc_lbl != null else 0.0)
		pill_mi.position = Vector3(0.0, mid_y, 0.0)
		tr_root.add_child(pill_mi)

		_nametag_pill_records.append({
			"main": main_lbl,
			"accent": acc_lbl,
			"pill": pill_mi,
			"mat": pill_mat,
		})


func _sync_london_trainer_nametag_pills() -> void:
	if _nametag_pill_records.is_empty():
		_enhance_london_trainer_nametags()
	for rec in _nametag_pill_records:
		var main_lbl: Label3D = rec.get("main", null)
		var pill_mi: MeshInstance3D = rec.get("pill", null)
		var pill_mat: StandardMaterial3D = rec.get("mat", null)
		if main_lbl == null or not is_instance_valid(main_lbl) or pill_mi == null or not is_instance_valid(pill_mi):
			continue
		pill_mi.visible = main_lbl.visible
		if pill_mi.visible and pill_mat != null and is_instance_valid(pill_mat):
			var a: float = clampf(main_lbl.modulate.a, 0.0, 1.0)
			pill_mat.albedo_color = Color(0.05, 0.07, 0.11, 0.72 * a)
			main_lbl.outline_modulate = Color(0.03, 0.04, 0.08, 0.98 * a)


func _build_rounded_pill_array_mesh(width: float, height: float, corner_r: float, z_offset: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = width * 0.5
	var hh: float = height * 0.5
	var r: float = minf(corner_r, minf(hw * 0.95, hh * 0.95))
	var ring := PackedVector2Array()
	var corner_segs: int = 4
	var centers: Array[Vector2] = [
		Vector2(hw - r, hh - r),
		Vector2(-hw + r, hh - r),
		Vector2(-hw + r, -hh + r),
		Vector2(hw - r, -hh + r),
	]
	for ci in range(4):
		var a_start: float = float(ci) * (PI * 0.5)
		var ctr := centers[ci]
		for si in range(corner_segs + 1):
			var ang: float = a_start + (float(si) / float(corner_segs)) * (PI * 0.5)
			ring.append(ctr + Vector2(cos(ang) * r, sin(ang) * r))
	var center_v := Vector3(0.0, 0.0, z_offset)
	var n: int = ring.size()
	for i in range(n):
		var p0 := ring[i]
		var p1 := ring[(i + 1) % n]
		_emit_tri_uv(
			st,
			center_v,
			Vector3(p0.x, p0.y, z_offset),
			Vector3(p1.x, p1.y, z_offset),
			Vector2(0.5, 0.5),
			Vector2(0.5 + p0.x / maxf(width, 0.01), 0.5 - p0.y / maxf(height, 0.01)),
			Vector2(0.5 + p1.x / maxf(width, 0.01), 0.5 - p1.y / maxf(height, 0.01)),
			Vector3.BACK,
			Color.WHITE
		)
	return st.commit()


func _emit_cylinder_uv(
	st: SurfaceTool,
	center: Vector3,
	top_r: float,
	bot_r: float,
	height: float,
	segs: int,
	col: Color
) -> void:
	var hh: float = height * 0.5
	var y_bot: float = center.y - hh
	var y_top: float = center.y + hh
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var c0 := Vector2(cos(a0), sin(a0))
		var c1 := Vector2(cos(a1), sin(a1))
		var b0 := Vector3(center.x + c0.x * bot_r, y_bot, center.z + c0.y * bot_r)
		var b1 := Vector3(center.x + c1.x * bot_r, y_bot, center.z + c1.y * bot_r)
		var t1 := Vector3(center.x + c1.x * top_r, y_top, center.z + c1.y * top_r)
		var t0 := Vector3(center.x + c0.x * top_r, y_top, center.z + c0.y * top_r)
		var nrm := Vector3((c0.x + c1.x) * 0.5, 0.0, (c0.y + c1.y) * 0.5).normalized()
		_emit_quad_uv(st, b0, b1, t1, t0, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), nrm, col)
		_emit_tri_uv(st, Vector3(center.x, y_top, center.z), t0, t1, Vector2(0.5, 0.5), Vector2(0, 0), Vector2(1, 0), Vector3.UP, col)
		_emit_tri_uv(st, Vector3(center.x, y_bot, center.z), b1, b0, Vector2(0.5, 0.5), Vector2(1, 0), Vector2(0, 0), Vector3.DOWN, col)


func _emit_uv_sphere(
	st: SurfaceTool,
	center: Vector3,
	rx: float,
	ry: float,
	segs: int,
	rings: int,
	col: Color
) -> void:
	for r_i in range(rings):
		var v0: float = float(r_i) / float(rings)
		var v1: float = float(r_i + 1) / float(rings)
		var phi0: float = v0 * PI - PI * 0.5
		var phi1: float = v1 * PI - PI * 0.5
		var y0: float = center.y + sin(phi0) * ry
		var y1: float = center.y + sin(phi1) * ry
		var cr0: float = cos(phi0) * rx
		var cr1: float = cos(phi1) * rx
		for s_i in range(segs):
			var u0: float = float(s_i) / float(segs)
			var u1: float = float(s_i + 1) / float(segs)
			var th0: float = u0 * TAU
			var th1: float = u1 * TAU
			var p00 := Vector3(center.x + cos(th0) * cr0, y0, center.z + sin(th0) * cr0)
			var p10 := Vector3(center.x + cos(th1) * cr0, y0, center.z + sin(th1) * cr0)
			var p11 := Vector3(center.x + cos(th1) * cr1, y1, center.z + sin(th1) * cr1)
			var p01 := Vector3(center.x + cos(th0) * cr1, y1, center.z + sin(th0) * cr1)
			var mid_n := (((p00 + p10 + p11 + p01) * 0.25) - center).normalized()
			if mid_n.length_squared() < 0.0001:
				mid_n = Vector3.UP
			if r_i == 0:
				_emit_tri_uv(st, p00, p11, p01, Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1), mid_n, col)
			elif r_i == rings - 1:
				_emit_tri_uv(st, p00, p10, p11, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), mid_n, col)
			else:
				_emit_quad_uv(st, p00, p10, p11, p01, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1), mid_n, col)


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
	var sign_ref: float = 0.0
	for i in range(n):
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var c := pts[(i + 2) % n]
		var cross: float = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
		if absf(cross) < 1e-5:
			continue
		if sign_ref == 0.0:
			sign_ref = cross
		elif (cross > 0.0) != (sign_ref > 0.0):
			return false
	return true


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
