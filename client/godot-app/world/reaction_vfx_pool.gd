class_name ReactionVFXPool
extends Node3D
## Strictly pre-allocated Spellbreak / Anime Cel-Cutout Combat VFX Pool (Inspired by @goodgood3d).
##
## Architecture:
##   - Hard-edged `stylized_cel_vfx.gdshader` (`ALPHA_SCISSOR_THRESHOLD = 0.5`, `step()` erosion,
##     UV-scrolled 2D Noise + Voronoi + Linear-Light warp, steep ease-out `0..0.45s` bursts).
##   - High-contrast 4-layer stack: ink-black outer silhouette/crown (casts crisp directional
##     ground shadows!) + bold single-hue emissive swirl/vortex + concentric ground brim ring
##     + tiny warm/cool contrast sparks.
##   - Strictly 0 raw Godot primitives (100% UV-mapped sculpted ArrayMeshes), <= 40 pooled shards
##     (36 pre-allocated), 0 per-hit heap allocations, and automatic `_process(false)` sleep when idle!

const CEL_SHADER_PATH: String = "res://shaders/stylized_cel_vfx.gdshader"

const MAX_POOLED_SHARDS: int = 36
const MAX_POOLED_CEL_BURSTS: int = 10
const MAX_POOLED_ARCS: int = 8
const ARC_SEGMENTS: int = 6
const MAX_POOLED_STEAM: int = 10
const MAX_POOLED_RINGS: int = 12
const MAX_POOLED_GEYSERS: int = 3
const MAX_POOLED_OPTICAL_BEAMS: int = 6
const MAX_POOLED_HIT_BURSTS: int = 10
const MAX_POOLED_SLASHES: int = 6
const MAX_POOLED_BREAK_BURSTS: int = 4
const MAX_POOLED_SHUTTER_FLASHES: int = 4
const MAX_POOLED_ORBS: int = 8
const MAX_POOLED_CONES: int = 4
const MAX_POOLED_ORBITS: int = 4
const MAX_POOLED_WIND_RIBBONS: int = 6

# Bespoke @goodgood3d high-contrast single-hue elemental profiles:
#   ink: near-black outer silhouette crown | core: bold single-hue swirl
#   hot: blazing inner core | spark: complementary tiny contrast flecks!
const CEL_CHANNEL_PROFILES: Dictionary = {
	"Thermal": {
		"ink": Color("#09080E"),
		"core": Color("#FF4316"),
		"hot": Color("#FFE97A"),
		"spark": Color("#9CF4FF"),
		"voronoi": 0.22,
		"twist": 2.4,
		"scroll": Vector2(0.95, -2.05),
		"scale": Vector2(4.4, 3.4),
		"warp": 0.30,
	},
	"Electric": {
		"ink": Color("#060A15"),
		"core": Color("#14DEFF"),
		"hot": Color("#F0FDFF"),
		"spark": Color("#FFBD42"),
		"voronoi": 0.88,
		"twist": 3.1,
		"scroll": Vector2(2.2, -2.8),
		"scale": Vector2(5.2, 4.2),
		"warp": 0.34,
	},
	"Fluid": {
		"ink": Color("#060E19"),
		"core": Color("#0E9CFF"),
		"hot": Color("#DCFAFF"),
		"spark": Color("#FFC46B"),
		"voronoi": 0.30,
		"twist": 2.8,
		"scroll": Vector2(1.55, -1.65),
		"scale": Vector2(4.0, 3.0),
		"warp": 0.28,
	},
	"Acoustic": {
		"ink": Color("#0D0A07"),
		"core": Color("#FFB61E"),
		"hot": Color("#FFF9CC"),
		"spark": Color("#A98BFF"),
		"voronoi": 0.16,
		"twist": 1.15,
		"scroll": Vector2(0.45, -2.35),
		"scale": Vector2(5.4, 2.8),
		"warp": 0.20,
	},
	"Optical": {
		"ink": Color("#0B0718"),
		"core": Color("#9564FF"),
		"hot": Color("#FFFFFF"),
		"spark": Color("#FFE05E"),
		"voronoi": 0.74,
		"twist": 2.1,
		"scroll": Vector2(-1.65, -1.85),
		"scale": Vector2(5.0, 3.8),
		"warp": 0.24,
	},
	"Kinetic": {
		"ink": Color("#0A090E"),
		"core": Color("#F26629"),
		"hot": Color("#FFF5DE"),
		"spark": Color("#FFD65E"),
		"voronoi": 0.44,
		"twist": 1.9,
		"scroll": Vector2(1.25, -2.45),
		"scale": Vector2(4.6, 3.6),
		"warp": 0.28,
	},
}

static var _cel_shader_cache: Shader = null

var _shards: Array[Dictionary] = []
var _shard_cursor: int = 0
var _cel_bursts: Array[Dictionary] = []
var _cel_burst_cursor: int = 0
var _thermal_waves: Array[Dictionary]:
	get:
		return _cel_bursts
var _arcs: Array[Dictionary] = []
var _arc_cursor: int = 0
var _steams: Array[Dictionary] = []
var _steam_cursor: int = 0
var _rings: Array[Dictionary] = []
var _ring_cursor: int = 0
var _geysers: Array[Dictionary] = []
var _geyser_cursor: int = 0
var _optical_beams: Array[Dictionary] = []
var _optical_cursor: int = 0
var _hit_bursts: Array[Dictionary] = []
var _hit_burst_cursor: int = 0
var _slashes: Array[Dictionary] = []
var _slash_cursor: int = 0
var _break_bursts: Array[Dictionary] = []
var _break_burst_cursor: int = 0
var _shutter_flashes: Array[Dictionary] = []
var _shutter_cursor: int = 0
var _orbs: Array[Dictionary] = []
var _orb_cursor: int = 0
var _cones: Array[Dictionary] = []
var _cone_cursor: int = 0
var _orbits: Array[Dictionary] = []
var _orbit_cursor: int = 0
var _wind_ribbons: Array[Dictionary] = []
var _wind_ribbon_cursor: int = 0

var _last_vfx_recipe_profile: String = ""
var _last_vfx_recipe_hit_stop_ms: int = 0

# BDO / ZZZ Combat VFX Clarity & Camera-Proximity Fade Controls
const NEAR_CAMERA_FADE_DIST_M: float = 2.6
const NEAR_CAMERA_RAMP_OUTER_M: float = 4.2
const NEAR_CAMERA_MAX_ALPHA: float = 0.12
const COMBAT_VEIL_MAX_ALPHA: float = 0.52

var vfx_opacity: float = 0.88
var ally_vfx_scale: float = 0.68
var combat_clarity_mode: bool = true
var camera_override: Camera3D = null
var _ally_vfx_next: bool = false
var _ally_scope_depth: int = 0
var _active_spawn_is_ally: bool = false
var _pools_ready: bool = false


static func _get_cel_shader() -> Shader:
	if _cel_shader_cache != null:
		return _cel_shader_cache
	if ResourceLoader.exists(CEL_SHADER_PATH):
		_cel_shader_cache = ResourceLoader.load(CEL_SHADER_PATH) as Shader
	return _cel_shader_cache


static func _make_cel_material(
	style_mode: int,
	core_col: Color,
	hot_col: Color,
	ink_col: Color = Color("#080A12"),
	emissive_boost: float = 2.6,
	voronoi_mix: float = 0.35,
	swirl_twist: float = 1.8,
	uv_scroll: Vector2 = Vector2(0.9, -1.8)
) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	var sh := _get_cel_shader()
	if sh != null:
		mat.shader = sh
	mat.set_shader_parameter("style_mode", style_mode)
	mat.set_shader_parameter("core_color", core_col)
	mat.set_shader_parameter("hot_color", hot_col)
	mat.set_shader_parameter("ink_color", ink_col)
	mat.set_shader_parameter("emissive_boost", emissive_boost)
	mat.set_shader_parameter("voronoi_mix", voronoi_mix)
	mat.set_shader_parameter("swirl_twist", swirl_twist)
	mat.set_shader_parameter("uv_scroll", uv_scroll)
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("erode_bias", 0.0)
	return mat


static func _get_channel_profile(channel: String) -> Dictionary:
	if CEL_CHANNEL_PROFILES.has(channel):
		return CEL_CHANNEL_PROFILES[channel] as Dictionary
	return CEL_CHANNEL_PROFILES["Kinetic"] as Dictionary


func set_camera(cam: Camera3D) -> void:
	camera_override = cam


func set_clarity_options(opacity: float = 0.88, ally_scale: float = 0.68, clarity_on: bool = true) -> void:
	vfx_opacity = clampf(opacity, 0.15, 1.0)
	ally_vfx_scale = clampf(ally_scale, 0.25, 1.0)
	combat_clarity_mode = clarity_on


func mark_next_spawn_as_ally(is_ally: bool = true) -> void:
	_ally_vfx_next = is_ally


func _begin_ally_scope() -> void:
	if _ally_scope_depth == 0:
		_active_spawn_is_ally = _ally_vfx_next
		_ally_vfx_next = false
	_ally_scope_depth += 1
	set_process(true)


func _end_ally_scope() -> void:
	_ally_scope_depth = maxi(0, _ally_scope_depth - 1)
	if _ally_scope_depth == 0:
		_active_spawn_is_ally = false


func _resolve_vfx_camera() -> Camera3D:
	if camera_override != null and is_instance_valid(camera_override):
		return camera_override
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			return vp.get_camera_3d()
	return null


func compute_bdo_effective_alpha(
	base_alpha: float,
	vfx_world_pos: Vector3,
	is_ground_telegraph: bool = false,
	is_ally_vfx: bool = false
) -> float:
	var a: float = clampf(base_alpha, 0.0, 1.0) * clampf(vfx_opacity, 0.15, 1.0)
	if combat_clarity_mode and not is_ground_telegraph:
		a = minf(a, COMBAT_VEIL_MAX_ALPHA)
	if is_ally_vfx:
		a *= clampf(ally_vfx_scale, 0.25, 1.0)

	var cam := _resolve_vfx_camera()
	if cam != null:
		var dist: float = cam.global_position.distance_to(vfx_world_pos)
		if dist <= NEAR_CAMERA_FADE_DIST_M:
			var near_t: float = clampf((dist - 0.6) / maxf(NEAR_CAMERA_FADE_DIST_M - 0.6, 0.1), 0.0, 1.0)
			a = minf(a, lerpf(0.04, NEAR_CAMERA_MAX_ALPHA, near_t))
		elif dist < NEAR_CAMERA_RAMP_OUTER_M:
			var ramp_t: float = clampf((dist - NEAR_CAMERA_FADE_DIST_M) / (NEAR_CAMERA_RAMP_OUTER_M - NEAR_CAMERA_FADE_DIST_M), 0.0, 1.0)
			a *= lerpf(NEAR_CAMERA_MAX_ALPHA / maxf(a, 0.001), 1.0, ramp_t)
	return clampf(a, 0.0, 1.0)


func _compute_cel_camera_erode_bias(world_pos: Vector3, is_ally: bool = false) -> float:
	var bias: float = 0.06 if is_ally else 0.0
	var cam := _resolve_vfx_camera()
	if cam != null:
		var dist: float = cam.global_position.distance_to(world_pos)
		if dist < NEAR_CAMERA_FADE_DIST_M:
			bias += lerpf(0.85, 0.25, clampf((dist - 0.6) / maxf(NEAR_CAMERA_FADE_DIST_M - 0.6, 0.1), 0.0, 1.0))
	return bias


func _ready() -> void:
	_init_pools()
	set_process(false)


func get_shard_pool_capacity() -> int:
	return MAX_POOLED_SHARDS


func has_raw_primitives() -> bool:
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh is PrimitiveMesh:
			return true
		for ch in cur.get_children():
			stack.append(ch)
	return false


func _init_pools() -> void:
	if _pools_ready:
		return
	_pools_ready = true

	var icosphere_mesh := _build_faceted_icosphere_mesh(1.0)
	var octa_mesh := _build_octahedron_mesh(1.0)
	var uv_dome_mesh := _build_uv_dome_mesh(1.0, 18, 8)
	var uv_crown_mesh := _build_uv_vortex_crown_mesh(0.55, 1.26, 1.25, 20, 1.15)
	var uv_ring_mesh := _build_uv_ring_ribbon_mesh(0.68, 1.04, 28)
	var uv_tube_core := _build_uv_tube_mesh(0.044, 0.044, 1.0, 8)
	var uv_tube_ink := _build_uv_tube_mesh(0.095, 0.095, 1.0, 8)
	var cross_flash_mesh := _build_starburst_cross_mesh(1.0)
	var crescent_outer_mesh := _build_uv_crescent_slash_mesh(1.0, 0.46, 2.72, 18)
	var crescent_ink_mesh := _build_uv_crescent_slash_mesh(1.06, 0.54, 2.86, 18)
	var geyser_plume_mesh := _build_geyser_plume_mesh()
	var radial_spokes_a := _build_radial_spokes_mesh(1.45, 4, 0.0)
	var radial_spokes_b := _build_radial_spokes_mesh(1.18, 4, PI * 0.25)
	var hex_ring_mesh := _build_hex_ring_mesh(1.0, 0.84, 0.05)
	var shutter_blade_mesh := _build_shutter_blade_mesh()
	var cone_wedge_mesh := _build_uv_cone_wedge_mesh(1.0, 1.38, 14)

	# -------------------------------------------------------------------------
	# 1. Pre-allocate 36 pooled sculpted shards / warm contrast sparks (<= 40 cap)
	# -------------------------------------------------------------------------
	var shard_mesh := _build_octahedron_mesh(0.11)
	for i in range(MAX_POOLED_SHARDS):
		var mi := MeshInstance3D.new()
		mi.name = "PooledShard_%02d" % i
		mi.mesh = shard_mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.roughness = 0.25
		mat.albedo_color = Color(1.0, 0.88, 0.52)
		mi.material_override = mat
		mi.visible = false
		add_child(mi)
		_shards.append({
			"node": mi,
			"mat": mat,
			"vel": Vector3.ZERO,
			"ang_vel": Vector3.ZERO,
			"base_scale": Vector3.ONE,
			"stretch_vel": false,
			"gravity": 13.5,
			"ttl": 0.0,
			"max_ttl": 1.0,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 1B. Pre-allocate 10 Flagship @goodgood3d Layered Cel-Cutout Elemental Bursts
	#     Layer 1: Ink-black twisted outer silhouette crown (casts crisp shadow!)
	#     Layer 2: Bold single-hue emissive swirl dome (casts crisp shadow!)
	#     Layer 3: Concentric flat ground brim ring (ink rim + emissive wave)
	#     Layer 4: Counter-spinning inner energy vortex ribbon
	# -------------------------------------------------------------------------
	for i in range(MAX_POOLED_CEL_BURSTS):
		var cb_root := Node3D.new()
		cb_root.name = "PooledCelBurst_%02d" % i
		cb_root.visible = false
		add_child(cb_root)

		var ink_mat := _make_cel_material(0, Color("#FF4316"), Color("#FFE97A"), Color("#080A12"), 1.2, 0.35, 2.2, Vector2(0.85, -1.75))
		ink_mat.set_shader_parameter("vertex_displace", 0.06)
		var dome_mat := _make_cel_material(1, Color("#FF4316"), Color("#FFE97A"), Color("#080A12"), 2.8, 0.35, 2.4, Vector2(-1.1, -2.1))
		dome_mat.set_shader_parameter("vertex_displace", 0.04)
		var brim_mat := _make_cel_material(2, Color("#FF4316"), Color("#FFE97A"), Color("#080A12"), 2.2, 0.30, 1.5, Vector2(1.4, -0.8))
		brim_mat.set_shader_parameter("vertex_displace", 0.0)
		var vortex_mat := _make_cel_material(3, Color("#FF4316"), Color("#FFE97A"), Color("#080A12"), 3.1, 0.55, 3.0, Vector2(1.8, -2.4))
		vortex_mat.set_shader_parameter("vertex_displace", 0.03)

		var ink_crown := MeshInstance3D.new()
		ink_crown.name = "CelInkCrown"
		ink_crown.mesh = uv_crown_mesh
		ink_crown.material_override = ink_mat
		ink_crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		cb_root.add_child(ink_crown)

		var emissive_dome := MeshInstance3D.new()
		emissive_dome.name = "CelEmissiveDome"
		emissive_dome.mesh = uv_dome_mesh
		emissive_dome.material_override = dome_mat
		emissive_dome.scale = Vector3(0.84, 0.88, 0.84)
		emissive_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		cb_root.add_child(emissive_dome)

		var brim_ring := MeshInstance3D.new()
		brim_ring.name = "CelGroundBrim"
		brim_ring.mesh = uv_ring_mesh
		brim_ring.material_override = brim_mat
		brim_ring.position.y = 0.07
		brim_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cb_root.add_child(brim_ring)

		var inner_vortex := MeshInstance3D.new()
		inner_vortex.name = "CelInnerVortex"
		inner_vortex.mesh = uv_crown_mesh
		inner_vortex.material_override = vortex_mat
		inner_vortex.scale = Vector3(0.66, 0.78, 0.66)
		inner_vortex.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cb_root.add_child(inner_vortex)

		_cel_bursts.append({
			"root": cb_root,
			"ink_crown": ink_crown,
			"emissive_dome": emissive_dome,
			"brim_ring": brim_ring,
			"inner_vortex": inner_vortex,
			"ink_mat": ink_mat,
			"dome_mat": dome_mat,
			"brim_mat": brim_mat,
			"vortex_mat": vortex_mat,
			"max_radius": 2.4,
			"height_mult": 1.0,
			"ttl": 0.0,
			"max_ttl": 0.44,
			"is_ally": false,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 2. Pre-allocate 8 stepped ink-rimmed cel-cutout lightning ribbons (0 primitives!)
	# -------------------------------------------------------------------------
	for i in range(MAX_POOLED_ARCS):
		var arc_root := Node3D.new()
		arc_root.name = "PooledLightningRibbon_%02d" % i
		arc_root.visible = false
		add_child(arc_root)

		var core_mat := _make_cel_material(3, Color("#14DEFF"), Color("#F2FEFF"), Color("#060A15"), 3.6, 0.88, 2.2, Vector2(0.4, -4.5))
		core_mat.set_shader_parameter("ink_edge_width", 0.08)
		var ink_sheath_mat := _make_cel_material(0, Color("#14DEFF"), Color("#F2FEFF"), Color("#060A15"), 1.0, 0.85, 2.8, Vector2(-0.8, -5.0))

		var core_segs: Array[MeshInstance3D] = []
		var halo_segs: Array[MeshInstance3D] = []
		for s in range(ARC_SEGMENTS):
			var cm := MeshInstance3D.new()
			cm.mesh = uv_tube_core
			cm.material_override = core_mat
			cm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			arc_root.add_child(cm)
			core_segs.append(cm)

			var hm := MeshInstance3D.new()
			hm.mesh = uv_tube_ink
			hm.material_override = ink_sheath_mat
			hm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			arc_root.add_child(hm)
			halo_segs.append(hm)

		var pts: PackedVector3Array = PackedVector3Array()
		pts.resize(ARC_SEGMENTS + 1)

		_arcs.append({
			"root": arc_root,
			"core_segs": core_segs,
			"halo_segs": halo_segs,
			"core_mat": core_mat,
			"halo_mat": ink_sheath_mat,
			"points": pts,
			"from_pos": Vector3.ZERO,
			"to_pos": Vector3.FORWARD,
			"jitter_cd": 0.0,
			"ttl": 0.0,
			"max_ttl": 0.42,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 3. Pre-allocate 10 cel-cutout ink-rimmed stylized steam puffs
	# -------------------------------------------------------------------------
	var lobe_offsets: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.36, 0.14, 0.18),
		Vector3(-0.30, -0.06, -0.24),
	]
	var lobe_scales: Array[float] = [0.54, 0.39, 0.34]
	for i in range(MAX_POOLED_STEAM):
		var cloud_root := Node3D.new()
		cloud_root.name = "PooledToonSteam_%02d" % i
		cloud_root.visible = false
		add_child(cloud_root)

		var mat_s := _make_cel_material(1, Color("#ECEAE2"), Color("#FFFFFF"), Color("#181A22"), 0.55, 0.20, 1.0, Vector2(0.4, -0.9))
		mat_s.set_shader_parameter("ink_edge_width", 0.10)
		mat_s.set_shader_parameter("v_fade_power", 0.55)

		for l in range(3):
			var lobe := MeshInstance3D.new()
			lobe.mesh = icosphere_mesh
			lobe.material_override = mat_s
			lobe.position = lobe_offsets[l]
			lobe.scale = Vector3.ONE * lobe_scales[l]
			lobe.rotation = Vector3(float(l) * 0.9, float(l) * 1.4, float(l) * 0.6)
			lobe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			cloud_root.add_child(lobe)

		_steams.append({
			"node": cloud_root,
			"mat": mat_s,
			"vel": Vector3.ZERO,
			"ang_vel": Vector3.ZERO,
			"base_scale": 1.0,
			"ttl": 0.0,
			"max_ttl": 1.25,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 4. Pre-allocate 12 cel-cutout ink-rimmed ground shockwave / acoustic / ripple rings
	# -------------------------------------------------------------------------
	for i in range(MAX_POOLED_RINGS):
		var mi_r := MeshInstance3D.new()
		mi_r.name = "PooledRing_%02d" % i
		mi_r.mesh = uv_ring_mesh
		var mat_r := _make_cel_material(2, Color("#FFB833"), Color("#FFF7D6"), Color("#090A10"), 2.3, 0.28, 1.4, Vector2(1.5, -0.7))
		mi_r.material_override = mat_r
		mi_r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi_r.visible = false
		add_child(mi_r)
		_rings.append({
			"node": mi_r,
			"mat": mat_r,
			"origin": Vector3.ZERO,
			"max_radius": 4.0,
			"ripple_amp": 0.0,
			"delay": 0.0,
			"ttl": 0.0,
			"max_ttl": 0.45,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 5. Pre-allocate 3 Pressurized Cel-Cutout Hydrant Geysers (0 primitives!)
	# -------------------------------------------------------------------------
	var col_outer_mesh := _build_uv_tube_mesh(0.16, 0.36, 1.0, 10)
	var col_core_mesh := _build_uv_tube_mesh(0.08, 0.17, 1.0, 8)
	var collar_ring_mesh := _build_uv_ring_ribbon_mesh(0.24, 0.42, 16)

	for i in range(MAX_POOLED_GEYSERS):
		var g_root := Node3D.new()
		g_root.name = "PooledHydrantGeyser_%02d" % i
		g_root.visible = false
		add_child(g_root)

		var outer_mat := _make_cel_material(1, Color("#0FA6FF"), Color("#DCFBFF"), Color("#06101C"), 2.0, 0.28, 2.4, Vector2(0.8, -3.2))
		var core_mat := _make_cel_material(3, Color("#60D6FF"), Color("#FFFFFF"), Color("#06101C"), 2.8, 0.22, 1.6, Vector2(-0.5, -4.0))
		var foam_mat := _make_cel_material(2, Color("#7EE6FF"), Color("#FFFFFF"), Color("#06101C"), 1.9, 0.35, 1.8, Vector2(1.4, -1.2))
		var plume_ink_mat := _make_cel_material(0, Color("#0FA6FF"), Color("#DCFBFF"), Color("#06101C"), 1.1, 0.32, 1.6, Vector2(0.6, -2.5))

		var outer_col := MeshInstance3D.new()
		outer_col.mesh = col_outer_mesh
		outer_col.material_override = outer_mat
		outer_col.position = Vector3(0.0, 0.5, 0.0)
		outer_col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		g_root.add_child(outer_col)

		var inner_col := MeshInstance3D.new()
		inner_col.mesh = col_core_mesh
		inner_col.material_override = core_mat
		inner_col.position = Vector3(0.0, 0.5, 0.0)
		inner_col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g_root.add_child(inner_col)

		var collars: Array[MeshInstance3D] = []
		for c in range(3):
			var cr := MeshInstance3D.new()
			cr.mesh = collar_ring_mesh
			cr.material_override = foam_mat
			cr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			g_root.add_child(cr)
			collars.append(cr)

		var crown_root := Node3D.new()
		g_root.add_child(crown_root)
		var crown_plumes: Array[MeshInstance3D] = []
		for k in range(6):
			var ang: float = (float(k) / 6.0) * TAU
			var plume_outer := MeshInstance3D.new()
			plume_outer.mesh = geyser_plume_mesh
			plume_outer.material_override = plume_ink_mat if (k % 2 == 0) else outer_mat
			plume_outer.rotation.y = ang
			plume_outer.scale = Vector3(1.08, 1.0, 1.0)
			plume_outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			crown_root.add_child(plume_outer)
			crown_plumes.append(plume_outer)

			var plume_foam := MeshInstance3D.new()
			plume_foam.mesh = geyser_plume_mesh
			plume_foam.material_override = core_mat
			plume_foam.rotation.y = ang + (PI / 6.0)
			plume_foam.position.y = 0.08
			plume_foam.scale = Vector3(0.76, 0.82, 0.82)
			plume_foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			crown_root.add_child(plume_foam)
			crown_plumes.append(plume_foam)

		_geysers.append({
			"root": g_root,
			"outer_col": outer_col,
			"inner_col": inner_col,
			"outer_mat": outer_mat,
			"core_mat": core_mat,
			"foam_mat": foam_mat,
			"plume_ink_mat": plume_ink_mat,
			"collars": collars,
			"crown_root": crown_root,
			"crown_plumes": crown_plumes,
			"elapsed": 0.0,
			"ttl": 0.0,
			"max_ttl": 2.4,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 6. Pre-allocate 6 Prismatic Optical Cel-Cutout Lances (0 primitives!)
	# -------------------------------------------------------------------------
	var opt_core_mesh := _build_uv_tube_mesh(0.052, 0.052, 1.0, 6)
	var opt_ink_mesh := _build_uv_tube_mesh(0.145, 0.145, 1.0, 6)
	for i in range(MAX_POOLED_OPTICAL_BEAMS):
		var o_root := Node3D.new()
		o_root.name = "PooledOpticalLance_%02d" % i
		o_root.visible = false
		add_child(o_root)

		var beam_pivot := Node3D.new()
		o_root.add_child(beam_pivot)

		var core_m_mat := _make_cel_material(3, Color("#9564FF"), Color("#FFFFFF"), Color("#0B0718"), 3.8, 0.72, 1.8, Vector2(0.6, -4.2))
		var ink_m_mat := _make_cel_material(0, Color("#9564FF"), Color("#FFFFFF"), Color("#0B0718"), 1.4, 0.70, 2.6, Vector2(-1.2, -3.5))

		var core_m := MeshInstance3D.new()
		core_m.mesh = opt_core_mesh
		core_m.material_override = core_m_mat
		core_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam_pivot.add_child(core_m)

		var sheath_a := MeshInstance3D.new()
		sheath_a.mesh = opt_ink_mesh
		sheath_a.material_override = ink_m_mat
		sheath_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		beam_pivot.add_child(sheath_a)

		var flare_root := Node3D.new()
		o_root.add_child(flare_root)

		var diamond_m := MeshInstance3D.new()
		diamond_m.mesh = octa_mesh
		diamond_m.material_override = core_m_mat
		diamond_m.scale = Vector3(0.32, 0.46, 0.32)
		diamond_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flare_root.add_child(diamond_m)

		var cross_m := MeshInstance3D.new()
		cross_m.mesh = cross_flash_mesh
		cross_m.material_override = core_m_mat
		cross_m.scale = Vector3.ONE * 0.95
		cross_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flare_root.add_child(cross_m)

		_optical_beams.append({
			"root": o_root,
			"beam_pivot": beam_pivot,
			"sheath_a": sheath_a,
			"flare_root": flare_root,
			"core_mat": core_m_mat,
			"ink_mat": ink_m_mat,
			"length": 1.0,
			"ttl": 0.0,
			"max_ttl": 0.44,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 7. Pre-allocate 10 Anime Cel-Cutout Cross-Flash Hit Starbursts
	# -------------------------------------------------------------------------
	for i in range(MAX_POOLED_HIT_BURSTS):
		var hb_root := Node3D.new()
		hb_root.name = "PooledHitStarburst_%02d" % i
		hb_root.visible = false
		add_child(hb_root)

		var flash_mat := _make_cel_material(3, Color("#FF7B32"), Color("#FFF7DC"), Color("#0A090E"), 3.6, 0.35, 1.2, Vector2(1.4, -2.0))
		var ink_ring_mat := _make_cel_material(0, Color("#FF7B32"), Color("#FFF7DC"), Color("#0A090E"), 1.2, 0.40, 2.0, Vector2(-1.2, 1.6))

		var cross_outer := MeshInstance3D.new()
		cross_outer.mesh = cross_flash_mesh
		cross_outer.material_override = flash_mat
		cross_outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		hb_root.add_child(cross_outer)

		var slash_ring := MeshInstance3D.new()
		slash_ring.mesh = uv_ring_mesh
		slash_ring.material_override = ink_ring_mat
		slash_ring.scale = Vector3(0.58, 0.58, 0.58)
		slash_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		hb_root.add_child(slash_ring)

		_hit_bursts.append({
			"root": hb_root,
			"cross_outer": cross_outer,
			"slash_ring": slash_ring,
			"flash_mat": flash_mat,
			"ink_mat": ink_ring_mat,
			"scale_mult": 1.0,
			"ttl": 0.0,
			"max_ttl": 0.28,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 8. Pre-allocate 6 Cel-Cutout Manga Crescent Melee & HUSS! Slash Arcs
	# -------------------------------------------------------------------------
	for i in range(MAX_POOLED_SLASHES):
		var s_root := Node3D.new()
		s_root.name = "PooledCrescentSlash_%02d" % i
		s_root.visible = false
		add_child(s_root)

		var tilt_pivot := Node3D.new()
		s_root.add_child(tilt_pivot)
		var sweep_pivot := Node3D.new()
		tilt_pivot.add_child(sweep_pivot)

		var ink_sl_mat := _make_cel_material(0, Color("#FF6A2B"), Color("#FFF4D8"), Color("#0A090E"), 1.1, 0.35, 1.6, Vector2(2.6, -1.2))
		var blade_sl_mat := _make_cel_material(3, Color("#FF6A2B"), Color("#FFF4D8"), Color("#0A090E"), 3.4, 0.30, 1.2, Vector2(3.2, -1.6))

		var ink_m := MeshInstance3D.new()
		ink_m.mesh = crescent_ink_mesh
		ink_m.material_override = ink_sl_mat
		ink_m.position.y = -0.02
		ink_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		sweep_pivot.add_child(ink_m)

		var blade_m := MeshInstance3D.new()
		blade_m.mesh = crescent_outer_mesh
		blade_m.material_override = blade_sl_mat
		blade_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sweep_pivot.add_child(blade_m)

		_slashes.append({
			"root": s_root,
			"tilt_pivot": tilt_pivot,
			"sweep_pivot": sweep_pivot,
			"ink_mat": ink_sl_mat,
			"blade_mat": blade_sl_mat,
			"sweep_start": -1.0,
			"sweep_end": 0.9,
			"base_scale": 1.65,
			"ttl": 0.0,
			"max_ttl": 0.28,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 9. Pre-allocate 4 Coherence Break / Counter-Strike Cel-Cutout Starbursts
	# -------------------------------------------------------------------------
	for i in range(MAX_POOLED_BREAK_BURSTS):
		var bb_root := Node3D.new()
		bb_root.name = "PooledCoherenceBreak_%02d" % i
		bb_root.visible = false
		add_child(bb_root)

		var gold_mat := _make_cel_material(3, Color("#FFB828"), Color("#FFFCE0"), Color("#09080E"), 3.8, 0.45, 2.0, Vector2(1.8, -2.5))
		var ink_bb_mat := _make_cel_material(0, Color("#18E4FF"), Color("#FFFFFF"), Color("#060A14"), 1.4, 0.65, 2.6, Vector2(-2.0, -2.0))

		var spokes_gold := MeshInstance3D.new()
		spokes_gold.mesh = radial_spokes_a
		spokes_gold.material_override = gold_mat
		spokes_gold.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bb_root.add_child(spokes_gold)

		var spokes_ink := MeshInstance3D.new()
		spokes_ink.mesh = radial_spokes_b
		spokes_ink.material_override = ink_bb_mat
		spokes_ink.rotation_degrees = Vector3(24.0, 18.0, -20.0)
		spokes_ink.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		bb_root.add_child(spokes_ink)

		var canted_ring := MeshInstance3D.new()
		canted_ring.mesh = uv_ring_mesh
		canted_ring.material_override = gold_mat
		canted_ring.rotation_degrees = Vector3(32.0, 0.0, -24.0)
		canted_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bb_root.add_child(canted_ring)

		_break_bursts.append({
			"root": bb_root,
			"spokes_gold": spokes_gold,
			"spokes_ink": spokes_ink,
			"canted_ring": canted_ring,
			"gold_mat": gold_mat,
			"ink_mat": ink_bb_mat,
			"ttl": 0.0,
			"max_ttl": 0.45,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 10. Pre-allocate 4 Hexagonal Optical Shutter Aperture Cutouts
	# -------------------------------------------------------------------------
	for i in range(MAX_POOLED_SHUTTER_FLASHES):
		var sh_root := Node3D.new()
		sh_root.name = "PooledShutterFlash_%02d" % i
		sh_root.visible = false
		add_child(sh_root)

		var hex_mat := _make_cel_material(0, Color("#9564FF"), Color("#FFFFFF"), Color("#0B0718"), 2.0, 0.65, 1.0, Vector2(0.8, -1.6))
		var blade_mat := _make_cel_material(3, Color("#9564FF"), Color("#FFFFFF"), Color("#0B0718"), 3.2, 0.55, 1.0, Vector2(-1.0, -1.4))

		var hex_outer := MeshInstance3D.new()
		hex_outer.mesh = hex_ring_mesh
		hex_outer.material_override = hex_mat
		hex_outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		sh_root.add_child(hex_outer)

		var iris_root := Node3D.new()
		sh_root.add_child(iris_root)
		var blades: Array[MeshInstance3D] = []
		for b in range(6):
			var bl := MeshInstance3D.new()
			bl.mesh = shutter_blade_mesh
			bl.material_override = blade_mat
			bl.rotation.z = (float(b) / 6.0) * TAU
			bl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			iris_root.add_child(bl)
			blades.append(bl)

		var glint := MeshInstance3D.new()
		glint.mesh = cross_flash_mesh
		glint.material_override = blade_mat
		glint.scale = Vector3.ONE * 0.65
		glint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sh_root.add_child(glint)

		_shutter_flashes.append({
			"root": sh_root,
			"hex_outer": hex_outer,
			"iris_root": iris_root,
			"blades": blades,
			"glint": glint,
			"hex_mat": hex_mat,
			"blade_mat": blade_mat,
			"ttl": 0.0,
			"max_ttl": 0.38,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 11. Data-Driven VFX Recipe Pools (`orb_volley`, `cone_sweep`, `orbit_shards`)
	# -------------------------------------------------------------------------
	for i in range(MAX_POOLED_ORBS):
		var orb_root := Node3D.new()
		orb_root.name = "PooledRecipeOrb_%02d" % i
		orb_root.visible = false
		add_child(orb_root)
		var orb_mat := _make_cel_material(1, Color("#14DEFF"), Color("#F0FDFF"), Color("#060A15"), 3.2, 0.45, 2.2, Vector2(1.4, -2.0))
		var orb_ink_mat := _make_cel_material(0, Color("#14DEFF"), Color("#F0FDFF"), Color("#060A15"), 1.0, 0.50, 2.4, Vector2(-1.2, -1.8))
		var core_m_orb := MeshInstance3D.new()
		core_m_orb.mesh = icosphere_mesh
		core_m_orb.material_override = orb_mat
		core_m_orb.scale = Vector3.ONE * 0.26
		core_m_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		orb_root.add_child(core_m_orb)
		var halo_m_orb := MeshInstance3D.new()
		halo_m_orb.mesh = octa_mesh
		halo_m_orb.material_override = orb_ink_mat
		halo_m_orb.scale = Vector3(0.38, 0.38, 0.64)
		halo_m_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		orb_root.add_child(halo_m_orb)
		_orbs.append({
			"root": orb_root,
			"mat": orb_mat,
			"ink_mat": orb_ink_mat,
			"start_pos": Vector3.ZERO,
			"end_pos": Vector3.FORWARD,
			"arc_height": 0.65,
			"side_arc": 0.0,
			"base_scale": 1.0,
			"ttl": 0.0,
			"max_ttl": 0.45,
			"active": false,
		})

	for i in range(MAX_POOLED_CONES):
		var c_root := Node3D.new()
		c_root.name = "PooledRecipeCone_%02d" % i
		c_root.visible = false
		add_child(c_root)
		var c_mat := _make_cel_material(3, Color("#FF6A2B"), Color("#FFF4D8"), Color("#0A090E"), 2.9, 0.35, 1.5, Vector2(0.6, -2.8))
		var c_ink_mat := _make_cel_material(0, Color("#FF6A2B"), Color("#FFF4D8"), Color("#0A090E"), 1.0, 0.40, 1.8, Vector2(-0.5, -2.4))
		var c_mi := MeshInstance3D.new()
		c_mi.mesh = cone_wedge_mesh
		c_mi.material_override = c_mat
		c_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c_root.add_child(c_mi)
		var c_ink := MeshInstance3D.new()
		c_ink.mesh = cone_wedge_mesh
		c_ink.material_override = c_ink_mat
		c_ink.scale = Vector3(1.08, 1.0, 1.08)
		c_ink.position.y = -0.02
		c_ink.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		c_root.add_child(c_ink)
		_cones.append({
			"root": c_root,
			"mat": c_mat,
			"ink_mat": c_ink_mat,
			"max_scale": 3.0,
			"ttl": 0.0,
			"max_ttl": 0.40,
			"active": false,
		})

	for i in range(MAX_POOLED_ORBITS):
		var ob_root := Node3D.new()
		ob_root.name = "PooledRecipeOrbit_%02d" % i
		ob_root.visible = false
		add_child(ob_root)
		var ob_mat := _make_cel_material(3, Color("#14DEFF"), Color("#F0FDFF"), Color("#060A15"), 3.0, 0.50, 2.0, Vector2(1.2, -2.0))
		var sat_nodes: Array[MeshInstance3D] = []
		for k in range(4):
			var sat := MeshInstance3D.new()
			sat.mesh = octa_mesh
			sat.material_override = ob_mat
			sat.scale = Vector3(0.18, 0.38, 0.18)
			sat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			ob_root.add_child(sat)
			sat_nodes.append(sat)
		_orbits.append({
			"root": ob_root,
			"sats": sat_nodes,
			"mat": ob_mat,
			"radius": 1.6,
			"spin_speed": 7.5,
			"ttl": 0.0,
			"max_ttl": 0.60,
			"active": false,
		})

	# -------------------------------------------------------------------------
	# 12. Pre-allocated 6 Curved Cel-Cutout Wind-Streak Ribbons (0 Primitives!)
	# -------------------------------------------------------------------------
	var ribbon_mesh := _build_wind_ribbon_mesh()
	for i in range(MAX_POOLED_WIND_RIBBONS):
		var wr_root := Node3D.new()
		wr_root.name = "PooledWindRibbon_%02d" % i
		wr_root.visible = false
		add_child(wr_root)
		var wr_mat := _make_cel_material(3, Color("#E4F7FF"), Color("#FFFFFF"), Color("#16212E"), 1.6, 0.18, 0.6, Vector2(2.6, 0.0))
		wr_mat.set_shader_parameter("ink_edge_width", 0.06)
		var wr_mi := MeshInstance3D.new()
		wr_mi.mesh = ribbon_mesh
		wr_mi.material_override = wr_mat
		wr_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wr_root.add_child(wr_mi)
		_wind_ribbons.append({
			"root": wr_root,
			"mat": wr_mat,
			"vel": Vector3.ZERO,
			"ttl": 0.0,
			"max_ttl": 0.38,
			"active": false,
		})


# =============================================================================
# Public Spawn API (All Existing Signatures Preserved + @goodgood3d Cel-Cutout Hero API!)
# =============================================================================

func spawn_cel_elemental_burst(
	channel: String,
	origin: Vector3,
	radius: float = 2.6,
	duration: float = 0.44
) -> void:
	## Flagship @goodgood3d Spellbreak/anime layered cel-cutout burst:
	## Ink-black outer crown (shadow caster!) + bold single-hue emissive swirl dome
	## + concentric ground brim ring + complementary tiny warm/cool contrast sparks!
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	var prof := _get_channel_profile(channel)
	var ink_c: Color = prof["ink"] as Color
	var core_c: Color = prof["core"] as Color
	var hot_c: Color = prof["hot"] as Color
	var spark_c: Color = prof["spark"] as Color
	var vor_m: float = float(prof["voronoi"])
	var twist_v: float = float(prof["twist"])
	var scroll_v: Vector2 = prof["scroll"] as Vector2
	var scale_v: Vector2 = prof["scale"] as Vector2
	var warp_v: float = float(prof["warp"])

	var slot: Dictionary = _cel_bursts[_cel_burst_cursor]
	_cel_burst_cursor = (_cel_burst_cursor + 1) % MAX_POOLED_CEL_BURSTS
	var cb_root: Node3D = slot["root"]
	cb_root.global_position = origin + Vector3(0.0, 0.04, 0.0)
	cb_root.rotation = Vector3(0.0, randf() * TAU, 0.0)
	cb_root.scale = Vector3.ONE * 0.25
	cb_root.visible = true

	var eff_rad: float = clampf(radius, 1.1, 4.8) * (0.78 if _active_spawn_is_ally else 1.0)
	var dur: float = clampf(duration, 0.24, 0.56)
	slot["max_radius"] = eff_rad
	slot["height_mult"] = 1.25 if channel == "Fluid" else (0.72 if channel == "Acoustic" else 0.96)
	slot["ttl"] = dur
	slot["max_ttl"] = dur
	slot["is_ally"] = _active_spawn_is_ally
	slot["active"] = true

	var bias := _compute_cel_camera_erode_bias(cb_root.global_position, _active_spawn_is_ally)
	for m_key in ["ink_mat", "dome_mat", "brim_mat", "vortex_mat"]:
		var m := slot[m_key] as ShaderMaterial
		m.set_shader_parameter("core_color", core_c)
		m.set_shader_parameter("hot_color", hot_c)
		m.set_shader_parameter("ink_color", ink_c)
		m.set_shader_parameter("voronoi_mix", vor_m)
		m.set_shader_parameter("swirl_twist", twist_v)
		m.set_shader_parameter("uv_scroll", scroll_v)
		m.set_shader_parameter("noise_scale", scale_v)
		m.set_shader_parameter("warp_strength", warp_v)
		m.set_shader_parameter("progress", 0.0)
		m.set_shader_parameter("erode_bias", bias)

	# Tiny high-contrast warm/cool sparks bursting outward from the crown!
	_spawn_shards_internal(origin + Vector3(0.0, 0.42, 0.0), spark_c, 5, 5.4, true, 10.5, 0.22, 0.44)
	_spawn_shards_internal(origin + Vector3(0.0, 0.30, 0.0), ink_c, 3, 4.0, false, 14.0, 0.20, 0.38)
	_end_ally_scope()


func spawn_trainer_huss_shockwave(
	origin: Vector3,
	forward: Vector3,
	combo_step: int = 1
) -> void:
	## Bespoke Trainer `HUSS!` martial-arts cel-cutout punch shockwave:
	## Snappy ink-black + ivory-vermilion manga crescent punch + shock cone + ground brim + sparks!
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	var step := clampi(combo_step, 1, 3)
	var fwd := Vector3(forward.x, 0.0, forward.z)
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
	var col := Color("#FF5A24") if step == 3 else Color("#FFB942")
	var hot := Color("#FFF9E6")
	spawn_slash_arc(origin - Vector3(0.0, 0.35, 0.0), fwd, col, step)
	_spawn_hit_starburst_only(origin, col, 0.92 + float(step) * 0.24)
	if step >= 2:
		# Forward directional cel-cutout shock cone
		var c_slot: Dictionary = _cones[_cone_cursor]
		_cone_cursor = (_cone_cursor + 1) % MAX_POOLED_CONES
		var c_root: Node3D = c_slot["root"]
		c_root.global_position = Vector3(origin.x, 0.14, origin.z)
		c_root.rotation = Vector3(0.0, atan2(fwd.x, fwd.z), 0.0)
		c_root.scale = Vector3.ONE * 0.4
		c_root.visible = true
		var c_mat := c_slot["mat"] as ShaderMaterial
		var c_ink := c_slot["ink_mat"] as ShaderMaterial
		c_mat.set_shader_parameter("core_color", col)
		c_mat.set_shader_parameter("hot_color", hot)
		c_mat.set_shader_parameter("progress", 0.0)
		c_ink.set_shader_parameter("core_color", col)
		c_ink.set_shader_parameter("progress", 0.0)
		c_slot["max_scale"] = 2.1 if step == 2 else 3.1
		c_slot["ttl"] = 0.28 if step == 2 else 0.38
		c_slot["max_ttl"] = c_slot["ttl"]
		c_slot["is_ally"] = true
		c_slot["active"] = true
	if step == 3:
		spawn_cel_elemental_burst("Kinetic", Vector3(origin.x, 0.06, origin.z) + fwd * 0.4, 2.35, 0.40)
	else:
		_spawn_ring_internal(Vector3(origin.x, 0.06, origin.z), col, 1.85, 0.28, 0.0, 0.0)
		_spawn_shards_internal(origin, Color("#9CF4FF"), 4, 4.2, true, 9.5, 0.18, 0.32)
	_end_ally_scope()


func spawn_reaction_burst(reaction_kind: String, origin: Vector3) -> void:
	## Bespoke cel-cutout elemental reaction spectacles!
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	var key := reaction_kind.strip_edges().to_upper()
	match key:
		"SUPERCONDUCT", "ELECTRIFIED":
			spawn_cel_elemental_burst("Electric", origin, 3.2, 0.45)
			_spawn_ring_internal(origin, Color("#14DEFF"), 4.6, 0.42, 0.0, 0.0)
			_spawn_ring_internal(origin, Color("#FFBD42"), 5.4, 0.46, 0.08, 0.0)
		"STEAM_QUENCH", "VAPORIZE":
			spawn_cel_elemental_burst("Fluid", origin, 2.8, 0.44)
			spawn_steam_plume(origin, 5)
		"THERMAL_SHOCK", "SHATTER":
			spawn_cel_elemental_burst("Thermal", origin, 3.1, 0.44)
			spawn_coherence_break_burst(origin, Color("#FF5A24"))
		"ACOUSTIC_SHATTER", "RESONANCE":
			spawn_cel_elemental_burst("Acoustic", origin, 3.3, 0.45)
			spawn_acoustic_rings(origin, 5.2)
		"OPTICAL_IGNITE", "PRISM_FLASH":
			spawn_cel_elemental_burst("Optical", origin, 3.0, 0.44)
			spawn_shutter_flash(origin + Vector3(0.0, 0.85, 0.0), Vector3.FORWARD, Color("#9564FF"))
		_:
			spawn_cel_elemental_burst("Kinetic", origin, 2.8, 0.42)
	_end_ally_scope()


func spawn_burst(origin: Vector3, color: Color, count: int = 8, upward: float = 4.6) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	_spawn_shards_internal(origin, color, count, upward, false, 13.5, 0.45, 0.85)
	_end_ally_scope()


func spawn_water_spray(origin: Vector3, count: int = 12) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	spawn_cel_elemental_burst("Fluid", origin, 2.6, 0.45)
	_spawn_water_droplets(origin, mini(count, 8))
	_spawn_ring_internal(origin, Color("#0E9CFF"), 3.6, 0.44, 0.0, 0.0)
	_spawn_ring_internal(origin, Color("#DCFAFF"), 4.3, 0.48, 0.10, 0.0)
	if count >= 10:
		_activate_geyser_column(origin, 2.2)
	_end_ally_scope()


func spawn_hydrant_geyser(origin: Vector3, duration: float = 2.4) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	_activate_geyser_column(origin, duration)
	spawn_cel_elemental_burst("Fluid", origin, 3.0, 0.46)
	_spawn_ring_internal(origin, Color("#0E9CFF"), 3.8, 0.46, 0.0, 0.0)
	_spawn_ring_internal(origin, Color("#DCFAFF"), 4.7, 0.52, 0.12, 0.0)
	_spawn_water_droplets(origin + Vector3(0.0, 0.35, 0.0), 10)
	_end_ally_scope()


func spawn_electric_arc(from_pos: Vector3, to_pos: Vector3, duration: float = 0.42) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	var slot: Dictionary = _arcs[_arc_cursor]
	_arc_cursor = (_arc_cursor + 1) % MAX_POOLED_ARCS
	slot["from_pos"] = from_pos
	slot["to_pos"] = to_pos
	slot["ttl"] = maxf(0.14, duration)
	slot["max_ttl"] = slot["ttl"]
	slot["jitter_cd"] = 0.0
	slot["is_ally"] = _active_spawn_is_ally
	slot["active"] = true
	(slot["core_mat"] as ShaderMaterial).set_shader_parameter("progress", 0.0)
	(slot["halo_mat"] as ShaderMaterial).set_shader_parameter("progress", 0.0)
	(slot["root"] as Node3D).visible = true
	_rebuild_lightning_ribbon(slot, 1.0)
	_spawn_hit_starburst_only(from_pos, Color("#14DEFF"), 0.72)
	spawn_cel_elemental_burst("Electric", Vector3(to_pos.x, 0.05, to_pos.z), 2.1, 0.40)
	_end_ally_scope()


func spawn_thermal_wave(origin: Vector3, radius: float = 3.8, duration: float = 0.45) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	spawn_cel_elemental_burst("Thermal", origin, maxf(radius * 0.85, 2.2), clampf(duration, 0.32, 0.52))
	_spawn_ring_internal(origin, Color("#FF4316"), radius * 1.08, clampf(duration, 0.32, 0.52), 0.0, 0.0)
	_end_ally_scope()


func spawn_steam_plume(origin: Vector3, count: int = 5) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	var n: int = clampi(count, 1, MAX_POOLED_STEAM)
	for i in range(n):
		var slot: Dictionary = _steams[_steam_cursor]
		_steam_cursor = (_steam_cursor + 1) % MAX_POOLED_STEAM
		var cloud: Node3D = slot["node"]
		var mat_s: ShaderMaterial = slot["mat"]
		var ang: float = (float(i) / float(n)) * TAU + randf_range(-0.35, 0.35)
		var r_off: float = randf_range(0.25, 1.20)
		cloud.global_position = origin + Vector3(cos(ang) * r_off, 0.32 + randf_range(0.0, 0.40), sin(ang) * r_off)
		cloud.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		cloud.scale = Vector3.ONE * 0.35
		cloud.visible = true
		mat_s.set_shader_parameter("progress", 0.0)
		mat_s.set_shader_parameter("erode_bias", _compute_cel_camera_erode_bias(cloud.global_position, _active_spawn_is_ally))
		slot["vel"] = Vector3(cos(ang) * randf_range(0.35, 0.85), randf_range(1.6, 2.4), sin(ang) * randf_range(0.35, 0.85))
		slot["ang_vel"] = Vector3(randf_range(-1.4, 1.4), randf_range(-1.8, 1.8), randf_range(-1.4, 1.4))
		slot["base_scale"] = randf_range(0.56, 0.86)
		slot["ttl"] = randf_range(0.95, 1.45)
		slot["max_ttl"] = slot["ttl"]
		slot["is_ally"] = _active_spawn_is_ally
		slot["active"] = true
	_end_ally_scope()


func spawn_optical_beam(from_pos: Vector3, to_pos: Vector3, duration: float = 0.44) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	var slot: Dictionary = _optical_beams[_optical_cursor]
	_optical_cursor = (_optical_cursor + 1) % MAX_POOLED_OPTICAL_BEAMS
	var root_n: Node3D = slot["root"]
	var beam_pivot: Node3D = slot["beam_pivot"]
	var flare_root: Node3D = slot["flare_root"]

	var diff: Vector3 = to_pos - from_pos
	var dist: float = maxf(diff.length(), 0.2)
	var dir: Vector3 = diff / dist
	var up_ref: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var basis := Basis.looking_at(dir, up_ref) * Basis(Vector3.RIGHT, PI * 0.5)

	root_n.global_position = Vector3.ZERO
	beam_pivot.global_position = (from_pos + to_pos) * 0.5
	beam_pivot.basis = basis
	beam_pivot.scale = Vector3(1.0, dist, 1.0)
	flare_root.global_position = to_pos
	flare_root.scale = Vector3.ONE
	root_n.visible = true

	var c_mat := slot["core_mat"] as ShaderMaterial
	var i_mat := slot["ink_mat"] as ShaderMaterial
	c_mat.set_shader_parameter("core_color", Color("#9564FF"))
	c_mat.set_shader_parameter("hot_color", Color("#FFFFFF"))
	c_mat.set_shader_parameter("progress", 0.0)
	i_mat.set_shader_parameter("core_color", Color("#9564FF"))
	i_mat.set_shader_parameter("progress", 0.0)

	slot["length"] = dist
	slot["ttl"] = maxf(0.18, duration)
	slot["max_ttl"] = slot["ttl"]
	slot["is_ally"] = _active_spawn_is_ally
	slot["active"] = true
	spawn_cel_elemental_burst("Optical", Vector3(to_pos.x, 0.05, to_pos.z), 2.1, 0.42)
	_end_ally_scope()


func spawn_acoustic_rings(origin: Vector3, max_radius: float = 5.5) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	spawn_cel_elemental_burst("Acoustic", origin, clampf(max_radius * 0.55, 2.0, 3.4), 0.45)
	_spawn_ring_internal(origin, Color("#FFB61E"), max_radius, 0.45, 0.0, 0.18)
	_spawn_ring_internal(origin, Color("#FFDC5C"), max_radius * 0.90, 0.44, 0.09, 0.22)
	_spawn_ring_internal(origin, Color("#FFF7C4"), max_radius * 0.78, 0.42, 0.18, 0.14)
	_end_ally_scope()


func spawn_hit_burst(origin: Vector3, color: Color = Color(1.0, 0.92, 0.55)) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	_spawn_hit_starburst_only(origin, color, 1.15)
	_spawn_shards_internal(origin, color, 5, 4.0, true, 8.8, 0.20, 0.38)
	_end_ally_scope()


func spawn_shockwave_ring(origin: Vector3, color: Color, max_radius: float = 4.2, duration: float = 0.42) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	_spawn_ring_internal(origin, color, max_radius, duration, 0.0, 0.0)
	_end_ally_scope()


func spawn_slash_arc(
	origin: Vector3,
	forward: Vector3,
	color: Color = Color(1.0, 0.55, 0.22),
	combo_step: int = 1
) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	var slot: Dictionary = _slashes[_slash_cursor]
	_slash_cursor = (_slash_cursor + 1) % MAX_POOLED_SLASHES

	var s_root: Node3D = slot["root"]
	var tilt_pivot: Node3D = slot["tilt_pivot"]
	var sweep_pivot: Node3D = slot["sweep_pivot"]
	var ink_mat: ShaderMaterial = slot["ink_mat"]
	var blade_mat: ShaderMaterial = slot["blade_mat"]

	var fwd := Vector3(forward.x, 0.0, forward.z)
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
	var yaw: float = atan2(fwd.x, fwd.z)
	s_root.global_position = origin + Vector3(0.0, 0.72, 0.0)
	s_root.rotation = Vector3(0.0, yaw, 0.0)

	var step: int = clampi(combo_step, 1, 3)
	match step:
		1:
			tilt_pivot.rotation = Vector3(0.08, 0.0, -0.24)
			slot["sweep_start"] = -1.04
			slot["sweep_end"] = 0.88
			slot["base_scale"] = 1.65
			slot["max_ttl"] = 0.24
		2:
			tilt_pivot.rotation = Vector3(-0.08, 0.0, 0.62)
			slot["sweep_start"] = 1.12
			slot["sweep_end"] = -1.04
			slot["base_scale"] = 2.08
			slot["max_ttl"] = 0.28
			_spawn_shards_internal(origin + fwd * 0.65 + Vector3(0.0, 0.65, 0.0), color, 4, 3.6, true, 9.0, 0.18, 0.34)
		_:
			tilt_pivot.rotation = Vector3(0.18, 0.0, 1.50)
			slot["sweep_start"] = -1.10
			slot["sweep_end"] = 0.96
			slot["base_scale"] = 2.40
			slot["max_ttl"] = 0.32
			_spawn_ring_internal(origin + fwd * 0.5, color, 4.0, 0.40, 0.0, 0.0)
			_spawn_hit_starburst_only(origin + fwd * 0.75 + Vector3(0.0, 0.70, 0.0), color, 1.32)
			_spawn_shards_internal(origin + fwd * 0.55 + Vector3(0.0, 0.55, 0.0), Color("#FFF3C2"), 6, 4.8, true, 10.0, 0.22, 0.42)

	var bias := _compute_cel_camera_erode_bias(s_root.global_position, _active_spawn_is_ally)
	ink_mat.set_shader_parameter("core_color", color)
	ink_mat.set_shader_parameter("progress", 0.0)
	ink_mat.set_shader_parameter("erode_bias", bias)
	blade_mat.set_shader_parameter("core_color", color)
	blade_mat.set_shader_parameter("hot_color", color.lerp(Color.WHITE, 0.72))
	blade_mat.set_shader_parameter("progress", 0.0)
	blade_mat.set_shader_parameter("erode_bias", bias)

	sweep_pivot.rotation = Vector3(0.0, float(slot["sweep_start"]), 0.0)
	s_root.scale = Vector3.ONE * (float(slot["base_scale"]) * 0.55)
	s_root.visible = true
	slot["ttl"] = float(slot["max_ttl"])
	slot["is_ally"] = _active_spawn_is_ally
	slot["active"] = true
	_end_ally_scope()


func spawn_coherence_break_burst(origin: Vector3, color: Color = Color(1.0, 0.80, 0.24)) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	var slot: Dictionary = _break_bursts[_break_burst_cursor]
	_break_burst_cursor = (_break_burst_cursor + 1) % MAX_POOLED_BREAK_BURSTS

	var bb_root: Node3D = slot["root"]
	bb_root.global_position = origin + Vector3(0.0, 0.72, 0.0)
	bb_root.rotation = Vector3(0.0, randf() * TAU, 0.0)
	bb_root.scale = Vector3.ONE * 0.35
	bb_root.visible = true

	var gold_mat := slot["gold_mat"] as ShaderMaterial
	var ink_mat := slot["ink_mat"] as ShaderMaterial
	var bias := _compute_cel_camera_erode_bias(bb_root.global_position, _active_spawn_is_ally)
	gold_mat.set_shader_parameter("core_color", color)
	gold_mat.set_shader_parameter("progress", 0.0)
	gold_mat.set_shader_parameter("erode_bias", bias)
	ink_mat.set_shader_parameter("core_color", Color("#18E4FF"))
	ink_mat.set_shader_parameter("progress", 0.0)
	ink_mat.set_shader_parameter("erode_bias", bias)

	slot["ttl"] = 0.45
	slot["max_ttl"] = 0.45
	slot["is_ally"] = _active_spawn_is_ally
	slot["active"] = true

	spawn_cel_elemental_burst("Acoustic", origin, 3.0, 0.44)
	_spawn_ring_internal(origin, color, 4.6, 0.44, 0.0, 0.0)
	_spawn_ring_internal(origin, Color("#18E4FF"), 5.5, 0.48, 0.08, 0.0)
	_spawn_shards_internal(origin + Vector3(0.0, 0.55, 0.0), color, 5, 5.4, true, 8.8, 0.26, 0.46)
	_spawn_shards_internal(origin + Vector3(0.0, 0.65, 0.0), Color("#18E4FF"), 4, 4.8, true, 8.2, 0.24, 0.44)
	_end_ally_scope()


func spawn_shutter_flash(
	origin: Vector3,
	forward: Vector3 = Vector3.FORWARD,
	color: Color = Color("#9564FF")
) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	var slot: Dictionary = _shutter_flashes[_shutter_cursor]
	_shutter_cursor = (_shutter_cursor + 1) % MAX_POOLED_SHUTTER_FLASHES

	var sh_root: Node3D = slot["root"]
	var dir := forward.normalized() if forward.length_squared() > 0.001 else Vector3.FORWARD
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	sh_root.global_position = origin + dir * 0.55
	sh_root.basis = Basis.looking_at(dir, up_ref)
	sh_root.scale = Vector3.ONE * 0.72
	sh_root.visible = true

	var hex_mat := slot["hex_mat"] as ShaderMaterial
	var blade_mat := slot["blade_mat"] as ShaderMaterial
	var bias := _compute_cel_camera_erode_bias(sh_root.global_position, _active_spawn_is_ally)
	hex_mat.set_shader_parameter("core_color", color)
	hex_mat.set_shader_parameter("progress", 0.0)
	hex_mat.set_shader_parameter("erode_bias", bias)
	blade_mat.set_shader_parameter("core_color", color)
	blade_mat.set_shader_parameter("hot_color", Color.WHITE)
	blade_mat.set_shader_parameter("progress", 0.0)
	blade_mat.set_shader_parameter("erode_bias", bias)

	slot["ttl"] = 0.38
	slot["max_ttl"] = 0.38
	slot["is_ally"] = _active_spawn_is_ally
	slot["active"] = true
	_end_ally_scope()


func spawn_channel_ability_vfx(
	channel: String,
	caster_pos: Vector3,
	target_origin: Vector3,
	radius_m: float = 3.0,
	vfx_recipe: Dictionary = {}
) -> void:
	_begin_ally_scope()
	if not vfx_recipe.is_empty():
		var dir_v := target_origin - caster_pos
		if dir_v.length_squared() < 0.001:
			dir_v = Vector3.FORWARD
		spawn_from_vfx_recipe(caster_pos, dir_v.normalized(), target_origin, vfx_recipe, channel)
		_end_ally_scope()
		return
	match channel:
		"Electric":
			spawn_electric_arc(caster_pos + Vector3(0.0, 0.75, 0.0), target_origin + Vector3(0.0, 0.65, 0.0), 0.40)
			spawn_shockwave_ring(target_origin, Color("#14DEFF"), radius_m, 0.38)
		"Thermal":
			spawn_thermal_wave(target_origin, maxf(radius_m, 2.4), 0.45)
		"Fluid":
			spawn_water_spray(target_origin, 8)
		"Optical":
			var dir: Vector3 = target_origin - caster_pos
			spawn_shutter_flash(caster_pos + Vector3(0.0, 0.78, 0.0), dir, Color("#9564FF"))
			spawn_optical_beam(caster_pos + Vector3(0.0, 0.78, 0.0), target_origin + Vector3(0.0, 0.65, 0.0), 0.44)
		"Acoustic":
			spawn_acoustic_rings(target_origin, maxf(radius_m * 1.25, 4.2))
		_:
			spawn_cel_elemental_burst("Kinetic", target_origin, maxf(radius_m * 0.85, 2.2), 0.42)
			spawn_hit_burst(target_origin + Vector3(0.0, 0.55, 0.0), Color("#F26629"))
	_end_ally_scope()


static func _parse_recipe_palette(recipe: Dictionary, fallback_channel: String) -> Array[Color]:
	var colors: Array[Color] = []
	var raw_pal: Variant = recipe.get("palette_hex", null)
	if typeof(raw_pal) == TYPE_ARRAY:
		for hex_v in (raw_pal as Array):
			var hs := String(hex_v).strip_edges()
			if Color.html_is_valid(hs):
				colors.append(Color.html(hs))
	if colors.is_empty():
		var prof := _get_channel_profile(fallback_channel)
		colors = [prof["core"] as Color, prof["hot"] as Color, prof["spark"] as Color]
	while colors.size() < 3:
		colors.append(colors[colors.size() - 1].lightened(0.28))
	return colors


func spawn_from_vfx_recipe(
	origin: Vector3,
	forward: Vector3,
	target_pos: Vector3,
	recipe: Dictionary,
	fallback_channel: String = "Kinetic"
) -> Dictionary:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()

	var profile: String = String(recipe.get("profile", "shock_ring")).strip_edges().to_lower()
	var valid_profiles := ["beam", "orb_volley", "cone_sweep", "ground_geyser", "shock_ring", "orbit_shards"]
	if not valid_profiles.has(profile):
		profile = "shock_ring"

	var pal: Array[Color] = _parse_recipe_palette(recipe, fallback_channel)
	var col_primary: Color = pal[0]
	var col_secondary: Color = pal[1]
	var col_highlight: Color = pal[2]
	var vfx_scale: float = clampf(float(recipe.get("scale", 1.15)), 0.5, 2.5)
	var trail_density: float = clampf(float(recipe.get("trail_density", 0.55)), 0.1, 1.0)
	var hit_stop_ms: int = clampi(int(recipe.get("hit_stop_ms", 36)), 0, 140)
	var spark_count: int = clampi(int(round(lerpf(3.0, 9.0, trail_density))), 2, 9)

	var dir: Vector3 = forward.normalized() if forward.length_squared() > 0.001 else Vector3.FORWARD
	var end_p: Vector3 = target_pos
	if (end_p - origin).length_squared() < 0.25:
		end_p = origin + dir * (4.2 * vfx_scale)

	match profile:
		"beam":
			var slot_b: Dictionary = _optical_beams[_optical_cursor]
			_optical_cursor = (_optical_cursor + 1) % MAX_POOLED_OPTICAL_BEAMS
			var o_root: Node3D = slot_b["root"]
			var from_b := origin + Vector3(0.0, 0.78, 0.0)
			var to_b := end_p + Vector3(0.0, 0.65, 0.0)
			var b_diff := to_b - from_b
			var b_len := maxf(b_diff.length(), 1.2)
			var b_dir := b_diff / b_len
			var b_up := Vector3.UP if absf(b_dir.dot(Vector3.UP)) < 0.94 else Vector3.RIGHT
			var b_pivot: Node3D = slot_b["beam_pivot"]
			b_pivot.global_position = (from_b + to_b) * 0.5
			b_pivot.basis = Basis.looking_at(b_dir, b_up) * Basis(Vector3.RIGHT, PI * 0.5)
			b_pivot.scale = Vector3(vfx_scale, b_len, vfx_scale)
			(slot_b["core_mat"] as ShaderMaterial).set_shader_parameter("core_color", col_primary)
			(slot_b["core_mat"] as ShaderMaterial).set_shader_parameter("hot_color", col_highlight)
			(slot_b["core_mat"] as ShaderMaterial).set_shader_parameter("progress", 0.0)
			(slot_b["ink_mat"] as ShaderMaterial).set_shader_parameter("core_color", col_primary)
			(slot_b["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", 0.0)
			(slot_b["flare_root"] as Node3D).global_position = to_b
			o_root.visible = true
			slot_b["length"] = b_len
			slot_b["ttl"] = 0.44
			slot_b["max_ttl"] = 0.44
			slot_b["is_ally"] = _active_spawn_is_ally
			slot_b["active"] = true
			spawn_shutter_flash(from_b, b_dir, col_primary)
			spawn_cel_elemental_burst(fallback_channel, Vector3(end_p.x, 0.05, end_p.z), 2.1 * vfx_scale, 0.42)

		"orb_volley":
			var orb_count: int = clampi(int(round(lerpf(2.0, 5.0, trail_density))), 2, 5)
			for k in range(orb_count):
				var o_slot: Dictionary = _orbs[_orb_cursor]
				_orb_cursor = (_orb_cursor + 1) % MAX_POOLED_ORBS
				var orb_n: Node3D = o_slot["root"]
				var col_k: Color = col_primary if (k % 2 == 0) else col_secondary
				var spread: float = (float(k) - float(orb_count - 1) * 0.5) * 0.85 * vfx_scale
				o_slot["start_pos"] = origin + Vector3(0.0, 0.82, 0.0)
				o_slot["end_pos"] = end_p + Vector3(0.0, 0.55, 0.0)
				o_slot["arc_height"] = (0.75 + 0.25 * float(k % 3)) * vfx_scale
				o_slot["side_arc"] = spread
				o_slot["base_scale"] = 0.78 * vfx_scale
				o_slot["ttl"] = 0.44 + float(k) * 0.03
				o_slot["max_ttl"] = o_slot["ttl"]
				o_slot["is_ally"] = _active_spawn_is_ally
				o_slot["active"] = true
				orb_n.global_position = o_slot["start_pos"]
				(o_slot["mat"] as ShaderMaterial).set_shader_parameter("core_color", col_k)
				(o_slot["mat"] as ShaderMaterial).set_shader_parameter("hot_color", col_highlight)
				(o_slot["mat"] as ShaderMaterial).set_shader_parameter("progress", 0.0)
				(o_slot["ink_mat"] as ShaderMaterial).set_shader_parameter("core_color", col_k)
				(o_slot["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", 0.0)
				orb_n.visible = true
			spawn_cel_elemental_burst(fallback_channel, Vector3(end_p.x, 0.05, end_p.z), 1.9 * vfx_scale, 0.40)

		"cone_sweep":
			var c_slot: Dictionary = _cones[_cone_cursor]
			_cone_cursor = (_cone_cursor + 1) % MAX_POOLED_CONES
			var c_root: Node3D = c_slot["root"]
			var flat_dir := Vector3(dir.x, 0.0, dir.z)
			if flat_dir.length_squared() < 0.001:
				flat_dir = Vector3.FORWARD
			c_root.global_position = origin + Vector3(0.0, 0.14, 0.0)
			c_root.rotation = Vector3(0.0, atan2(flat_dir.x, flat_dir.z), 0.0)
			c_root.scale = Vector3.ONE * 0.45
			c_root.visible = true
			(c_slot["mat"] as ShaderMaterial).set_shader_parameter("core_color", col_primary)
			(c_slot["mat"] as ShaderMaterial).set_shader_parameter("hot_color", col_highlight)
			(c_slot["mat"] as ShaderMaterial).set_shader_parameter("progress", 0.0)
			(c_slot["ink_mat"] as ShaderMaterial).set_shader_parameter("core_color", col_primary)
			(c_slot["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", 0.0)
			c_slot["max_scale"] = 2.8 * vfx_scale
			c_slot["ttl"] = 0.40
			c_slot["max_ttl"] = 0.40
			c_slot["is_ally"] = _active_spawn_is_ally
			c_slot["active"] = true
			spawn_slash_arc(origin + Vector3(0.0, 0.62, 0.0), flat_dir, col_primary, 1)
			_spawn_shards_internal(origin + flat_dir * (1.8 * vfx_scale), col_highlight, spark_count, 3.6, true, 10.5, 0.22, 0.40)

		"ground_geyser":
			spawn_cel_elemental_burst(fallback_channel, end_p, 2.7 * vfx_scale, 0.45)
			_spawn_ring_internal(end_p, col_primary, 3.6 * vfx_scale, 0.44, 0.0, 0.12)
			_spawn_shards_internal(end_p + Vector3(0.0, 0.35, 0.0), col_highlight, spark_count, 6.4, true, 13.0, 0.28, 0.48)

		"orbit_shards":
			var ob_slot: Dictionary = _orbits[_orbit_cursor]
			_orbit_cursor = (_orbit_cursor + 1) % MAX_POOLED_ORBITS
			var ob_root: Node3D = ob_slot["root"]
			ob_root.global_position = origin + Vector3(0.0, 0.85, 0.0)
			ob_root.visible = true
			(ob_slot["mat"] as ShaderMaterial).set_shader_parameter("core_color", col_primary)
			(ob_slot["mat"] as ShaderMaterial).set_shader_parameter("hot_color", col_highlight)
			(ob_slot["mat"] as ShaderMaterial).set_shader_parameter("progress", 0.0)
			ob_slot["radius"] = 1.35 * vfx_scale
			ob_slot["spin_speed"] = 7.5 + 3.0 * trail_density
			ob_slot["ttl"] = 0.56
			ob_slot["max_ttl"] = 0.56
			ob_slot["is_ally"] = _active_spawn_is_ally
			ob_slot["active"] = true
			_spawn_ring_internal(origin, col_primary, 2.6 * vfx_scale, 0.40, 0.0, 0.06)
			_spawn_shards_internal(origin + Vector3(0.0, 0.72, 0.0), col_highlight, mini(6, spark_count), 3.2, true, 7.5, 0.24, 0.44)

		_:  # "shock_ring"
			spawn_cel_elemental_burst(fallback_channel, end_p, 2.5 * vfx_scale, 0.44)
			_spawn_ring_internal(end_p, col_primary, 3.8 * vfx_scale, 0.42, 0.0, 0.08)
			_spawn_ring_internal(end_p, col_secondary, 4.5 * vfx_scale, 0.45, 0.08, 0.14)

	_end_ally_scope()
	_last_vfx_recipe_profile = profile
	_last_vfx_recipe_hit_stop_ms = hit_stop_ms
	return {
		"profile": profile,
		"hit_stop_ms": hit_stop_ms,
		"scale": vfx_scale,
		"trail_density": trail_density,
		"palette": pal,
	}


func get_last_vfx_recipe_telemetry() -> Dictionary:
	return {
		"profile": _last_vfx_recipe_profile,
		"hit_stop_ms": _last_vfx_recipe_hit_stop_ms,
	}


func spawn_kaiju_armor_shatter(origin: Vector3, armor_color: Color = Color(0.88, 0.72, 0.34)) -> void:
	if not _pools_ready:
		_init_pools()
	_begin_ally_scope()
	spawn_coherence_break_burst(origin, Color(1.0, 0.84, 0.28))
	_spawn_shards_internal(origin + Vector3(0.0, 1.15, 0.0), armor_color, 10, 7.6, false, 15.5, 0.65, 1.15)
	_spawn_shards_internal(origin + Vector3(0.0, 1.35, 0.0), Color(0.95, 0.98, 1.0), 6, 8.2, true, 12.0, 0.35, 0.60)
	_spawn_ring_internal(origin + Vector3(0.0, 0.35, 0.0), armor_color.lightened(0.25), 6.8, 0.50, 0.04, 0.14)
	_end_ally_scope()


func spawn_wind_streak_ribbon(origin: Vector3, dir: Vector3, tint: Color = Color("#E4F7FF")) -> void:
	if not _pools_ready:
		_init_pools()
	if _wind_ribbons.is_empty():
		return
	set_process(true)
	var slot: Dictionary = _wind_ribbons[_wind_ribbon_cursor]
	_wind_ribbon_cursor = (_wind_ribbon_cursor + 1) % MAX_POOLED_WIND_RIBBONS
	var wr_root: Node3D = slot["root"]
	var wr_mat: ShaderMaterial = slot["mat"]
	var flat_dir := Vector3(dir.x, 0.0, dir.z)
	flat_dir = flat_dir.normalized() if flat_dir.length_squared() > 0.001 else Vector3.FORWARD
	wr_root.global_position = origin + Vector3(0.0, 0.78, 0.0)
	wr_root.rotation = Vector3(0.0, atan2(flat_dir.x, flat_dir.z), randf_range(-0.22, 0.22))
	wr_root.scale = Vector3(0.85, 0.85, 0.55)
	wr_root.visible = true
	wr_mat.set_shader_parameter("core_color", tint)
	wr_mat.set_shader_parameter("progress", 0.0)
	wr_mat.set_shader_parameter("erode_bias", _compute_cel_camera_erode_bias(wr_root.global_position, true))
	slot["vel"] = flat_dir * 4.5 + Vector3(0.0, 0.45, 0.0)
	slot["ttl"] = 0.38
	slot["max_ttl"] = 0.38
	slot["active"] = true


# =============================================================================
# Internal Zero-Allocation Pool Activation Helpers
# =============================================================================

func _spawn_shards_internal(
	origin: Vector3,
	color: Color,
	count: int,
	upward: float,
	stretch_vel: bool,
	gravity: float,
	min_ttl: float,
	max_ttl: float
) -> void:
	var n: int = clampi(count, 1, 14)
	for i in range(n):
		var slot: Dictionary = _shards[_shard_cursor]
		_shard_cursor = (_shard_cursor + 1) % MAX_POOLED_SHARDS
		var mi: MeshInstance3D = slot["node"]
		var mat: StandardMaterial3D = slot["mat"]
		mat.albedo_color = color
		mat.emission_enabled = stretch_vel
		if stretch_vel:
			mat.emission = color
			mat.emission_energy_multiplier = 3.2
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		else:
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.global_position = origin + Vector3(randf_range(-0.24, 0.24), randf_range(0.12, 0.48), randf_range(-0.24, 0.24))
		var s_val: float = randf_range(0.65, 1.25) * (ally_vfx_scale if _active_spawn_is_ally else 1.0)
		var b_scale: Vector3 = Vector3(0.40, 0.40, 2.3) * s_val if stretch_vel else Vector3.ONE * s_val
		mi.scale = b_scale
		mi.visible = true
		var angle: float = randf() * TAU
		var spd: float = randf_range(4.2, 8.2) if stretch_vel else randf_range(2.4, 5.6)
		slot["vel"] = Vector3(cos(angle) * spd, randf_range(upward * 0.62, upward * 1.25), sin(angle) * spd)
		slot["ang_vel"] = Vector3(randf_range(-8.0, 8.0), randf_range(-8.0, 8.0), randf_range(-8.0, 8.0))
		slot["base_scale"] = b_scale
		slot["stretch_vel"] = stretch_vel
		slot["gravity"] = gravity
		slot["ttl"] = randf_range(min_ttl, max_ttl)
		slot["max_ttl"] = slot["ttl"]
		slot["is_ally"] = _active_spawn_is_ally
		slot["active"] = true


func _spawn_water_droplets(origin: Vector3, count: int) -> void:
	var n: int = clampi(count, 1, 14)
	for i in range(n):
		var col := Color("#FFC46B") if i % 4 == 0 else (Color("#DCFAFF") if i % 2 == 0 else Color("#0E9CFF"))
		_spawn_shards_internal(origin, col, 1, 7.0, true, 15.5, 0.45, 0.85)


func _activate_geyser_column(origin: Vector3, duration: float) -> void:
	var slot: Dictionary = _geysers[_geyser_cursor]
	_geyser_cursor = (_geyser_cursor + 1) % MAX_POOLED_GEYSERS
	var g_root: Node3D = slot["root"]
	g_root.global_position = origin
	g_root.visible = true
	slot["elapsed"] = 0.0
	slot["ttl"] = maxf(0.6, duration)
	slot["max_ttl"] = slot["ttl"]
	slot["is_ally"] = _active_spawn_is_ally
	slot["active"] = true


func _spawn_ring_internal(
	origin: Vector3,
	color: Color,
	max_radius: float,
	duration: float,
	delay: float,
	ripple_amp: float
) -> void:
	var slot: Dictionary = _rings[_ring_cursor]
	_ring_cursor = (_ring_cursor + 1) % MAX_POOLED_RINGS
	var mi_r: MeshInstance3D = slot["node"]
	var mat_r: ShaderMaterial = slot["mat"]
	var pos_r: Vector3 = origin + Vector3(0.0, 0.11, 0.0)
	mat_r.set_shader_parameter("core_color", color)
	mat_r.set_shader_parameter("hot_color", color.lerp(Color.WHITE, 0.65))
	mat_r.set_shader_parameter("progress", 0.0)
	mat_r.set_shader_parameter("erode_bias", 0.0)
	mi_r.global_position = pos_r
	mi_r.scale = Vector3(0.35, 1.0, 0.35)
	mi_r.visible = (delay <= 0.0)
	slot["origin"] = pos_r
	slot["max_radius"] = maxf(0.8, max_radius)
	slot["ripple_amp"] = ripple_amp
	slot["delay"] = maxf(0.0, delay)
	slot["ttl"] = maxf(0.15, duration)
	slot["max_ttl"] = slot["ttl"]
	slot["is_ally"] = _active_spawn_is_ally
	slot["active"] = true


func _spawn_hit_starburst_only(origin: Vector3, color: Color, scale_mult: float = 1.0) -> void:
	var slot: Dictionary = _hit_bursts[_hit_burst_cursor]
	_hit_burst_cursor = (_hit_burst_cursor + 1) % MAX_POOLED_HIT_BURSTS
	var hb_root: Node3D = slot["root"]
	var flash_mat: ShaderMaterial = slot["flash_mat"]
	var ink_mat: ShaderMaterial = slot["ink_mat"]
	var is_ally: bool = _active_spawn_is_ally
	if _ally_scope_depth == 0 and _ally_vfx_next:
		is_ally = true
		_ally_vfx_next = false
	var eff_sm: float = scale_mult * (ally_vfx_scale if is_ally else 1.0) * (0.82 if combat_clarity_mode else 1.0)
	var bias := _compute_cel_camera_erode_bias(origin, is_ally)
	flash_mat.set_shader_parameter("core_color", color)
	flash_mat.set_shader_parameter("hot_color", color.lerp(Color.WHITE, 0.72))
	flash_mat.set_shader_parameter("progress", 0.0)
	flash_mat.set_shader_parameter("erode_bias", bias)
	ink_mat.set_shader_parameter("core_color", color)
	ink_mat.set_shader_parameter("progress", 0.0)
	ink_mat.set_shader_parameter("erode_bias", bias)
	hb_root.global_position = origin
	hb_root.rotation = Vector3(randf_range(-0.4, 0.4), randf() * TAU, randf_range(-0.4, 0.4))
	hb_root.scale = Vector3.ONE * (0.38 * eff_sm)
	hb_root.visible = true
	slot["scale_mult"] = eff_sm
	slot["is_ally"] = is_ally
	slot["ttl"] = 0.28
	slot["max_ttl"] = 0.28
	slot["active"] = true


func _rebuild_lightning_ribbon(slot: Dictionary, width_scale: float) -> void:
	var from_p: Vector3 = slot["from_pos"]
	var to_p: Vector3 = slot["to_pos"]
	var diff: Vector3 = to_p - from_p
	var total_dist: float = maxf(diff.length(), 0.2)
	var axis: Vector3 = diff / total_dist
	var up_ref: Vector3 = Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var right_v: Vector3 = axis.cross(up_ref).normalized()
	var up_v: Vector3 = right_v.cross(axis).normalized()

	var pts: PackedVector3Array = slot["points"]
	pts[0] = from_p
	pts[ARC_SEGMENTS] = to_p

	var jitter_amp: float = clampf(total_dist * 0.12, 0.18, 0.62)
	for i in range(1, ARC_SEGMENTS):
		var frac: float = float(i) / float(ARC_SEGMENTS)
		var env: float = sin(frac * PI)
		var base_p: Vector3 = from_p.lerp(to_p, frac)
		var sign_flip: float = 1.0 if (i % 2 == 1) else -1.0
		var r_off: float = (sign_flip * 0.58 + randf_range(-0.55, 0.55)) * jitter_amp * env
		var u_off: float = randf_range(-0.75, 0.75) * jitter_amp * env
		pts[i] = base_p + right_v * r_off + up_v * u_off
	slot["points"] = pts

	var core_segs: Array = slot["core_segs"]
	var halo_segs: Array = slot["halo_segs"]
	for s in range(ARC_SEGMENTS):
		var a: Vector3 = pts[s]
		var b: Vector3 = pts[s + 1]
		var seg_d: Vector3 = b - a
		var seg_len_raw: float = seg_d.length()
		var seg_len: float = maxf(seg_len_raw, 0.05)
		var seg_dir: Vector3 = (seg_d / seg_len_raw) if seg_len_raw > 0.001 else Vector3.FORWARD
		var seg_up: Vector3 = Vector3.UP if absf(seg_dir.dot(Vector3.UP)) < 0.90 else Vector3.RIGHT
		var seg_basis := Basis.looking_at(seg_dir, seg_up) * Basis(Vector3.RIGHT, PI * 0.5)
		var mid: Vector3 = (a + b) * 0.5

		var cm: MeshInstance3D = core_segs[s]
		cm.global_position = mid
		cm.basis = seg_basis
		cm.scale = Vector3(width_scale, seg_len * 1.04, width_scale)

		var hm: MeshInstance3D = halo_segs[s]
		hm.global_position = mid
		hm.basis = seg_basis
		hm.scale = Vector3(width_scale * 1.25, seg_len * 1.06, width_scale * 1.25)


# =============================================================================
# Per-Frame Zero-Allocation Animation Loop (Auto-Sleeps When 0 Active VFX!)
# =============================================================================

func _process(delta: float) -> void:
	var any_active := false

	# 1. Shards & contrast sparks
	for slot in _shards:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var mi: MeshInstance3D = slot["node"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			mi.visible = false
			continue
		any_active = true
		var vel: Vector3 = slot["vel"]
		vel.y -= float(slot["gravity"]) * delta
		slot["vel"] = vel
		mi.global_position += vel * delta
		if mi.global_position.y < 0.08:
			mi.global_position.y = 0.08
			vel.y = absf(vel.y) * 0.30
			vel.x *= 0.72
			vel.z *= 0.72
			slot["vel"] = vel
		var ratio: float = clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		var fade_scale: float = clampf(ratio / 0.28, 0.05, 1.0)
		if bool(slot["stretch_vel"]) and vel.length_squared() > 0.2:
			var vdir := vel.normalized()
			var up_r := Vector3.UP if absf(vdir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
			mi.basis = Basis.looking_at(vdir, up_r)
			mi.scale = (slot["base_scale"] as Vector3) * fade_scale
		else:
			mi.rotation += (slot["ang_vel"] as Vector3) * delta
			mi.scale = (slot["base_scale"] as Vector3) * fade_scale

	# 1B. Flagship @goodgood3d Layered Cel-Cutout Elemental Bursts (Steep Ease-Out 0..0.45s!)
	for slot in _cel_bursts:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var cb_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			cb_root.visible = false
			continue
		any_active = true
		var p: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		# Steep ease-out burst curve: explosive initial snap (0..0.22) then crisp erosion!
		var ease_out: float = 1.0 - pow(1.0 - p, 4.0)
		var max_r: float = float(slot["max_radius"])
		var h_mult: float = float(slot["height_mult"])
		var cur_r: float = lerpf(0.24, max_r * 0.56, ease_out)
		var cur_h: float = lerpf(0.32, max_r * 0.68 * h_mult, ease_out) * lerpf(1.12, 0.74, p * p)
		cb_root.scale = Vector3(cur_r, cur_h, cur_r)

		# Counter-rotate ink crown vs emissive swirl dome + concentric ground brim
		(slot["ink_crown"] as MeshInstance3D).rotation.y += delta * 2.4
		(slot["emissive_dome"] as MeshInstance3D).rotation.y -= delta * 3.8
		(slot["brim_ring"] as MeshInstance3D).rotation.y += delta * 4.5
		(slot["brim_ring"] as MeshInstance3D).scale = Vector3.ONE * lerpf(0.58, 0.96, ease_out)
		(slot["inner_vortex"] as MeshInstance3D).rotation.y -= delta * 6.2

		var bias := _compute_cel_camera_erode_bias(cb_root.global_position, bool(slot["is_ally"]))
		(slot["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", clampf(p * 1.04, 0.0, 1.0))
		(slot["ink_mat"] as ShaderMaterial).set_shader_parameter("erode_bias", bias)
		(slot["dome_mat"] as ShaderMaterial).set_shader_parameter("progress", p)
		(slot["dome_mat"] as ShaderMaterial).set_shader_parameter("erode_bias", bias)
		(slot["brim_mat"] as ShaderMaterial).set_shader_parameter("progress", clampf(p * 1.08, 0.0, 1.0))
		(slot["brim_mat"] as ShaderMaterial).set_shader_parameter("erode_bias", 0.0)
		(slot["vortex_mat"] as ShaderMaterial).set_shader_parameter("progress", clampf(p * 1.12, 0.0, 1.0))
		(slot["vortex_mat"] as ShaderMaterial).set_shader_parameter("erode_bias", bias)

	# 2. Stepped ink-rimmed lightning ribbons
	for slot in _arcs:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var root_a: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			root_a.visible = false
			continue
		any_active = true
		var p_a: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		var width_s: float = 0.40 + 1.05 * (1.0 - p_a)
		slot["jitter_cd"] -= delta
		if slot["jitter_cd"] <= 0.0:
			slot["jitter_cd"] = 0.042
			_rebuild_lightning_ribbon(slot, width_s)
		(slot["core_mat"] as ShaderMaterial).set_shader_parameter("progress", p_a)
		(slot["halo_mat"] as ShaderMaterial).set_shader_parameter("progress", clampf(p_a * 1.1, 0.0, 1.0))

	# 3. Cel-cutout ink-rimmed steam puffs
	for slot in _steams:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var cloud: Node3D = slot["node"]
		var mat_s: ShaderMaterial = slot["mat"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			cloud.visible = false
			continue
		any_active = true
		var progress: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		cloud.global_position += (slot["vel"] as Vector3) * delta
		cloud.rotation += (slot["ang_vel"] as Vector3) * delta
		var s_curve: float = lerpf(0.32, 1.35, 1.0 - pow(1.0 - clampf(progress / 0.35, 0.0, 1.0), 3.0))
		cloud.scale = Vector3.ONE * (float(slot["base_scale"]) * s_curve)
		mat_s.set_shader_parameter("progress", progress)

	# 4. Cel-cutout ground shockwave / acoustic / ripple rings
	for slot in _rings:
		if not slot["active"]:
			continue
		if float(slot["delay"]) > 0.0:
			slot["delay"] -= delta
			any_active = true
			if float(slot["delay"]) <= 0.0:
				(slot["node"] as MeshInstance3D).visible = true
			continue
		slot["ttl"] -= delta
		var mi_r: MeshInstance3D = slot["node"]
		var mat_r: ShaderMaterial = slot["mat"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			mi_r.visible = false
			continue
		any_active = true
		var prog: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		var ease_p: float = 1.0 - pow(1.0 - prog, 3.2)
		var rad: float = lerpf(0.35, float(slot["max_radius"]), ease_p)
		var ripple_amp: float = float(slot["ripple_amp"])
		var y_wave: float = sin(prog * PI * 3.0) * ripple_amp * (1.0 - prog) if ripple_amp > 0.0 else 0.0
		mi_r.global_position = (slot["origin"] as Vector3) + Vector3(0.0, y_wave, 0.0)
		mi_r.rotation.y += delta * 2.8
		mi_r.scale = Vector3(rad, 1.0, rad)
		mat_r.set_shader_parameter("progress", prog)

	# 5. Pressurized cel-cutout hydrant geysers
	for slot in _geysers:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		slot["elapsed"] += delta
		var g_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			g_root.visible = false
			continue
		any_active = true
		var elapsed: float = float(slot["elapsed"])
		var max_ttl: float = maxf(float(slot["max_ttl"]), 0.1)
		var rem_ratio: float = clampf(slot["ttl"] / max_ttl, 0.0, 1.0)
		var rise_t: float = clampf(elapsed / 0.22, 0.0, 1.0)
		var fall_t: float = clampf(rem_ratio / 0.24, 0.0, 1.0)
		var jet_h: float = maxf(0.15, 4.5 * (1.0 - pow(1.0 - rise_t, 3.0)) * fall_t + sin(elapsed * 22.0) * 0.16 * fall_t)
		var pulse_w: float = (0.88 + 0.16 * sin(elapsed * 18.0)) * fall_t
		var outer_col: MeshInstance3D = slot["outer_col"]
		var inner_col: MeshInstance3D = slot["inner_col"]
		outer_col.scale = Vector3(pulse_w, jet_h, pulse_w)
		outer_col.position.y = jet_h * 0.5
		outer_col.rotation.y += delta * 5.2
		inner_col.scale = Vector3(pulse_w * 0.95, jet_h * 1.03, pulse_w * 0.95)
		inner_col.position.y = jet_h * 0.515
		inner_col.rotation.y -= delta * 7.8
		var end_erode: float = 1.0 - fall_t
		var g_bias: float = _compute_cel_camera_erode_bias(g_root.global_position, bool(slot.get("is_ally", false)))
		(slot["outer_mat"] as ShaderMaterial).set_shader_parameter("progress", end_erode * 0.7)
		(slot["outer_mat"] as ShaderMaterial).set_shader_parameter("erode_bias", g_bias)
		(slot["core_mat"] as ShaderMaterial).set_shader_parameter("progress", end_erode * 0.7)
		(slot["core_mat"] as ShaderMaterial).set_shader_parameter("erode_bias", g_bias)
		(slot["foam_mat"] as ShaderMaterial).set_shader_parameter("progress", end_erode * 0.7)
		(slot["foam_mat"] as ShaderMaterial).set_shader_parameter("erode_bias", g_bias)
		(slot["plume_ink_mat"] as ShaderMaterial).set_shader_parameter("progress", end_erode * 0.75)
		(slot["plume_ink_mat"] as ShaderMaterial).set_shader_parameter("erode_bias", g_bias)

		var collars: Array = slot["collars"]
		for c in range(collars.size()):
			var phase: float = fmod(elapsed * 2.1 + float(c) / float(collars.size()), 1.0)
			var cr: MeshInstance3D = collars[c]
			cr.position.y = phase * jet_h
			var cs: float = lerpf(0.65, 1.55, phase) * fall_t
			cr.scale = Vector3(cs, 1.0, cs)

		var crown_root: Node3D = slot["crown_root"]
		crown_root.position.y = jet_h
		crown_root.rotation.y += delta * 3.4
		crown_root.scale = Vector3.ONE * ((0.90 + 0.18 * sin(elapsed * 13.0)) * fall_t)

	# 6. Prismatic optical cel-cutout lances
	for slot in _optical_beams:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var o_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			o_root.visible = false
			continue
		any_active = true
		var p_o: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		var w_o: float = 0.24 + 0.95 * sin((1.0 - p_o) * PI * 0.5)
		var beam_pivot: Node3D = slot["beam_pivot"]
		beam_pivot.scale = Vector3(w_o, float(slot["length"]), w_o)
		(slot["sheath_a"] as MeshInstance3D).rotation.y += delta * 9.5
		var flare_root: Node3D = slot["flare_root"]
		flare_root.rotation.y += delta * 8.0
		flare_root.scale = Vector3.ONE * (0.4 + 1.15 * (1.0 - p_o))
		(slot["core_mat"] as ShaderMaterial).set_shader_parameter("progress", p_o)
		(slot["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", clampf(p_o * 1.1, 0.0, 1.0))

	# 7. Cross-flash hit starbursts
	for slot in _hit_bursts:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var hb_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			hb_root.visible = false
			continue
		any_active = true
		var prog_h: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		var ease_h: float = 1.0 - pow(1.0 - prog_h, 3.5)
		var sm: float = float(slot.get("scale_mult", 1.0))
		hb_root.scale = Vector3.ONE * (lerpf(0.32, 1.15, ease_h) * sm)
		(slot["slash_ring"] as MeshInstance3D).scale = Vector3.ONE * lerpf(0.42, 1.48, ease_h)
		(slot["flash_mat"] as ShaderMaterial).set_shader_parameter("progress", prog_h)
		(slot["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", clampf(prog_h * 1.1, 0.0, 1.0))

	# 8. Crescent melee & HUSS! slash arcs
	for slot in _slashes:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var s_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			s_root.visible = false
			continue
		any_active = true
		var prog_sl: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		var ease_sl: float = 1.0 - pow(1.0 - prog_sl, 3.5)
		(slot["sweep_pivot"] as Node3D).rotation.y = lerpf(float(slot["sweep_start"]), float(slot["sweep_end"]), ease_sl)
		var bs: float = float(slot["base_scale"]) * (0.85 if combat_clarity_mode else 1.0)
		var pop_s: float = lerpf(0.58, 1.10, ease_sl)
		s_root.scale = Vector3(bs * pop_s, bs * lerpf(1.0, 0.45, prog_sl), bs * pop_s)
		(slot["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", clampf(prog_sl * 1.08, 0.0, 1.0))
		(slot["blade_mat"] as ShaderMaterial).set_shader_parameter("progress", prog_sl)

	# 9. Coherence break starbursts
	for slot in _break_bursts:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var bb_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			bb_root.visible = false
			continue
		any_active = true
		var prog_b: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		var ease_b: float = 1.0 - pow(1.0 - prog_b, 3.5)
		bb_root.scale = Vector3.ONE * lerpf(0.32, 1.35, ease_b)
		(slot["spokes_gold"] as MeshInstance3D).rotation.y += delta * 4.5
		(slot["spokes_ink"] as MeshInstance3D).rotation.y -= delta * 6.0
		(slot["canted_ring"] as MeshInstance3D).scale = Vector3.ONE * lerpf(0.45, 1.65, ease_b)
		(slot["gold_mat"] as ShaderMaterial).set_shader_parameter("progress", prog_b)
		(slot["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", clampf(prog_b * 1.1, 0.0, 1.0))

	# 10. Hexagonal optical shutters
	for slot in _shutter_flashes:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var sh_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			sh_root.visible = false
			continue
		any_active = true
		var prog_s: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		var hex_outer: MeshInstance3D = slot["hex_outer"]
		var iris_root: Node3D = slot["iris_root"]
		var glint: MeshInstance3D = slot["glint"]
		var blades: Array = slot["blades"]
		var ease_s: float = 1.0 - pow(1.0 - prog_s, 3.0)
		sh_root.scale = Vector3.ONE * lerpf(0.75, 1.75, ease_s)
		hex_outer.rotation.z = lerpf(0.0, 0.85, ease_s)
		iris_root.rotation.z = lerpf(0.0, -0.45, ease_s)
		var blade_out: float = lerpf(0.32, 1.10, ease_s)
		for b_i in range(blades.size()):
			var bl: MeshInstance3D = blades[b_i]
			var ang_b: float = (float(b_i) / 6.0) * TAU
			bl.position = Vector3(cos(ang_b) * blade_out, sin(ang_b) * blade_out, 0.0)
		glint.scale = Vector3.ONE * lerpf(1.35, 0.12, prog_s)
		(slot["hex_mat"] as ShaderMaterial).set_shader_parameter("progress", prog_s)
		(slot["blade_mat"] as ShaderMaterial).set_shader_parameter("progress", clampf(prog_s * 1.08, 0.0, 1.0))

	# 11. Data-driven VFX recipe pools (`orb_volley`, `cone_sweep`, `orbit_shards`)
	for slot in _orbs:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var orb_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			orb_root.visible = false
			continue
		any_active = true
		var prog_o: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		var sp_o: Vector3 = slot["start_pos"]
		var ep_o: Vector3 = slot["end_pos"]
		var arc_p := sin(prog_o * PI)
		var fwd_o := (ep_o - sp_o).normalized()
		var side_o := fwd_o.cross(Vector3.UP).normalized()
		orb_root.global_position = sp_o.lerp(ep_o, prog_o) + Vector3(0.0, float(slot["arc_height"]) * arc_p, 0.0) + side_o * (float(slot["side_arc"]) * arc_p)
		orb_root.rotation.y += delta * 10.0
		orb_root.scale = Vector3.ONE * float(slot["base_scale"]) * lerpf(0.75, 1.25, arc_p)
		var o_bias: float = _compute_cel_camera_erode_bias(orb_root.global_position, bool(slot.get("is_ally", false)))
		(slot["mat"] as ShaderMaterial).set_shader_parameter("progress", maxf(0.0, (prog_o - 0.55) / 0.45))
		(slot["mat"] as ShaderMaterial).set_shader_parameter("erode_bias", o_bias)
		(slot["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", maxf(0.0, (prog_o - 0.50) / 0.50))
		(slot["ink_mat"] as ShaderMaterial).set_shader_parameter("erode_bias", o_bias)

	for slot in _cones:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var c_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			c_root.visible = false
			continue
		any_active = true
		var prog_c: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		var ease_c: float = 1.0 - pow(1.0 - prog_c, 3.2)
		var sc_c: float = lerpf(0.35, float(slot["max_scale"]), ease_c)
		c_root.scale = Vector3(sc_c, 1.0, sc_c)
		(slot["mat"] as ShaderMaterial).set_shader_parameter("progress", prog_c)
		(slot["ink_mat"] as ShaderMaterial).set_shader_parameter("progress", clampf(prog_c * 1.08, 0.0, 1.0))

	for slot in _orbits:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var ob_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			ob_root.visible = false
			continue
		any_active = true
		var prog_ob: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		ob_root.rotation.y += delta * float(slot["spin_speed"])
		var cur_r: float = lerpf(0.45, float(slot["radius"]), 1.0 - pow(1.0 - prog_ob, 2.5))
		var sats: Array = slot["sats"]
		for k in range(sats.size()):
			var ang_k: float = (float(k) / float(sats.size())) * TAU
			var sat: MeshInstance3D = sats[k]
			sat.position = Vector3(cos(ang_k) * cur_r, sin(prog_ob * PI * 2.0 + float(k)) * 0.22, sin(ang_k) * cur_r)
			sat.rotation.x += delta * 6.0
		var ob_bias: float = _compute_cel_camera_erode_bias(ob_root.global_position, bool(slot.get("is_ally", false)))
		(slot["mat"] as ShaderMaterial).set_shader_parameter("progress", maxf(0.0, (prog_ob - 0.50) / 0.50))
		(slot["mat"] as ShaderMaterial).set_shader_parameter("erode_bias", ob_bias)

	for slot in _wind_ribbons:
		if not slot["active"]:
			continue
		slot["ttl"] -= delta
		var wr_root: Node3D = slot["root"]
		if slot["ttl"] <= 0.0:
			slot["active"] = false
			wr_root.visible = false
			continue
		any_active = true
		var prog_w: float = 1.0 - clampf(slot["ttl"] / maxf(slot["max_ttl"], 0.01), 0.0, 1.0)
		wr_root.global_position += (slot["vel"] as Vector3) * delta
		wr_root.scale = Vector3(lerpf(0.85, 1.25, prog_w), lerpf(0.85, 0.55, prog_w), lerpf(0.55, 1.85, prog_w))
		(slot["mat"] as ShaderMaterial).set_shader_parameter("progress", prog_w)

	if not any_active:
		set_process(false)


# =============================================================================
# One-Time UV-Mapped Sculpted ArrayMesh Builders (0 Raw Godot Primitives!)
# =============================================================================

static func _emit_uv_quad(
	st: SurfaceTool,
	p00: Vector3, p10: Vector3, p11: Vector3, p01: Vector3,
	uv00: Vector2, uv10: Vector2, uv11: Vector2, uv01: Vector2
) -> void:
	var n: Vector3 = (p10 - p00).cross(p01 - p00)
	n = n.normalized() if n.length_squared() > 1e-6 else Vector3.UP
	st.set_normal(n); st.set_uv(uv00); st.add_vertex(p00)
	st.set_normal(n); st.set_uv(uv10); st.add_vertex(p10)
	st.set_normal(n); st.set_uv(uv11); st.add_vertex(p11)
	st.set_normal(n); st.set_uv(uv00); st.add_vertex(p00)
	st.set_normal(n); st.set_uv(uv11); st.add_vertex(p11)
	st.set_normal(n); st.set_uv(uv01); st.add_vertex(p01)


static func _build_uv_dome_mesh(radius: float, segs: int = 18, rings: int = 8) -> ArrayMesh:
	## Smooth UV-mapped hemisphere dome (`U = azimuth`, `V = elevation`) for @goodgood3d cel-cutout swirls!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in range(rings):
		var v0: float = float(r) / float(rings)
		var v1: float = float(r + 1) / float(rings)
		var ph0: float = v0 * PI * 0.5
		var ph1: float = v1 * PI * 0.5
		var r0: float = cos(ph0) * radius
		var y0: float = sin(ph0) * radius
		var r1: float = cos(ph1) * radius
		var y1: float = sin(ph1) * radius
		for s in range(segs):
			var u0: float = float(s) / float(segs)
			var u1: float = float(s + 1) / float(segs)
			var a0: float = u0 * TAU
			var a1: float = u1 * TAU
			var p00 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
			var p10 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
			var p11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
			var p01 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
			_emit_uv_quad(st, p00, p10, p11, p01, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1))
	st.generate_normals()
	return st.commit()


static func _build_uv_vortex_crown_mesh(
	base_r: float,
	top_r: float,
	height: float,
	segs: int = 20,
	twist_rad: float = 1.15
) -> ArrayMesh:
	## Flared & twisted cel-cutout vortex crown skirt (`U = wrap`, `V = height`) for ink-black Spellbreak crowns!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows: int = 6
	for r in range(rows):
		var v0: float = float(r) / float(rows)
		var v1: float = float(r + 1) / float(rows)
		var rad0: float = lerpf(base_r, top_r, sin(v0 * PI * 0.65))
		var rad1: float = lerpf(base_r, top_r, sin(v1 * PI * 0.65))
		var y0: float = v0 * height
		var y1: float = v1 * height
		var tw0: float = v0 * twist_rad
		var tw1: float = v1 * twist_rad
		for s in range(segs):
			var u0: float = float(s) / float(segs)
			var u1: float = float(s + 1) / float(segs)
			var a0: float = u0 * TAU
			var a1: float = u1 * TAU
			var p00 := Vector3(cos(a0 + tw0) * rad0, y0, sin(a0 + tw0) * rad0)
			var p10 := Vector3(cos(a1 + tw0) * rad0, y0, sin(a1 + tw0) * rad0)
			var p11 := Vector3(cos(a1 + tw1) * rad1, y1, sin(a1 + tw1) * rad1)
			var p01 := Vector3(cos(a0 + tw1) * rad1, y1, sin(a0 + tw1) * rad1)
			_emit_uv_quad(st, p00, p10, p11, p01, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1))
	st.generate_normals()
	return st.commit()


static func _build_uv_ring_ribbon_mesh(r_in: float, r_out: float, segs: int = 28) -> ArrayMesh:
	## Flat concentric @goodgood3d ground brim ring (`U = angle`, `V = inner..outer`).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)
		var a0: float = u0 * TAU
		var a1: float = u1 * TAU
		var p00 := Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
		var p10 := Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
		var p11 := Vector3(cos(a1) * r_out, 0.02, sin(a1) * r_out)
		var p01 := Vector3(cos(a0) * r_out, 0.02, sin(a0) * r_out)
		_emit_uv_quad(st, p00, p10, p11, p01, Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0))
	st.generate_normals()
	return st.commit()


static func _build_uv_tube_mesh(r_bot: float, r_top: float, height: float, segs: int = 8) -> ArrayMesh:
	## Pure UV-mapped ArrayMesh tapered tube (replaces raw CylinderMesh with 0 primitives!).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hy: float = height * 0.5
	for i in range(segs):
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)
		var a0: float = u0 * TAU
		var a1: float = u1 * TAU
		var p00 := Vector3(cos(a0) * r_bot, -hy, sin(a0) * r_bot)
		var p10 := Vector3(cos(a1) * r_bot, -hy, sin(a1) * r_bot)
		var p11 := Vector3(cos(a1) * r_top, hy, sin(a1) * r_top)
		var p01 := Vector3(cos(a0) * r_top, hy, sin(a0) * r_top)
		_emit_uv_quad(st, p00, p10, p11, p01, Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0))
	st.generate_normals()
	return st.commit()


static func _build_uv_crescent_slash_mesh(
	outer_r: float,
	max_thickness: float,
	arc_span_rad: float,
	segs: int
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_span: float = arc_span_rad * 0.5
	for i in range(segs):
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)
		var a0: float = lerpf(-half_span, half_span, u0)
		var a1: float = lerpf(-half_span, half_span, u1)
		var env0: float = pow(sin(u0 * PI), 1.15)
		var env1: float = pow(sin(u1 * PI), 1.15)
		var r_in0: float = maxf(0.12, outer_r - max_thickness * env0)
		var r_in1: float = maxf(0.12, outer_r - max_thickness * env1)
		var lift0: float = 0.06 * env0
		var lift1: float = 0.06 * env1
		var in0 := Vector3(sin(a0) * r_in0, -lift0 * 0.4, cos(a0) * r_in0)
		var in1 := Vector3(sin(a1) * r_in1, -lift1 * 0.4, cos(a1) * r_in1)
		var out0 := Vector3(sin(a0) * outer_r, lift0, cos(a0) * outer_r)
		var out1 := Vector3(sin(a1) * outer_r, lift1, cos(a1) * outer_r)
		_emit_uv_quad(st, in0, in1, out1, out0, Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0))
	st.generate_normals()
	return st.commit()


static func _build_uv_cone_wedge_mesh(radius: float, arc_rad: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_a: float = arc_rad * 0.5
	for i in range(segs):
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)
		var a0: float = lerpf(-half_a, half_a, u0)
		var a1: float = lerpf(-half_a, half_a, u1)
		var inner0 := Vector3(sin(a0) * 0.22, 0.04, cos(a0) * 0.22)
		var inner1 := Vector3(sin(a1) * 0.22, 0.04, cos(a1) * 0.22)
		var outer0 := Vector3(sin(a0) * radius, 0.14, cos(a0) * radius)
		var outer1 := Vector3(sin(a1) * radius, 0.14, cos(a1) * radius)
		_emit_uv_quad(st, inner0, inner1, outer1, outer0, Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0))
	st.generate_normals()
	return st.commit()


static func _build_wind_ribbon_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 10
	for i in range(segs):
		var t0: float = float(i) / float(segs)
		var t1: float = float(i + 1) / float(segs)
		var z0: float = lerpf(-1.6, 0.6, t0)
		var z1: float = lerpf(-1.6, 0.6, t1)
		var x0: float = sin(t0 * PI * 1.6) * 0.38
		var x1: float = sin(t1 * PI * 1.6) * 0.38
		var y0: float = sin(t0 * PI) * 0.24
		var y1: float = sin(t1 * PI) * 0.24
		var w0: float = sin(t0 * PI) * 0.15
		var w1: float = sin(t1 * PI) * 0.15
		_emit_uv_quad(
			st,
			Vector3(x0, y0 - w0, z0), Vector3(x1, y1 - w1, z1),
			Vector3(x1, y1 + w1, z1), Vector3(x0, y0 + w0, z0),
			Vector2(t0, 0.0), Vector2(t1, 0.0), Vector2(t1, 1.0), Vector2(t0, 1.0)
		)
	st.generate_normals()
	return st.commit()


static func _build_geyser_plume_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps: int = 8
	for i in range(steps):
		var t0: float = float(i) / float(steps)
		var t1: float = float(i + 1) / float(steps)
		var r0: float = lerpf(0.14, 1.20, t0)
		var r1: float = lerpf(0.14, 1.20, t1)
		var y0: float = sin(t0 * PI * 0.85) * 0.64 - t0 * t0 * 0.42
		var y1: float = sin(t1 * PI * 0.85) * 0.64 - t1 * t1 * 0.42
		var w0: float = 0.26 * sin(clampf(t0 * 0.92 + 0.08, 0.0, 1.0) * PI)
		var w1: float = 0.26 * sin(clampf(t1 * 0.92 + 0.08, 0.0, 1.0) * PI)
		_emit_uv_quad(
			st,
			Vector3(r0, y0, -w0), Vector3(r0, y0, w0),
			Vector3(r1, y1, w1), Vector3(r1, y1, -w1),
			Vector2(0.0, t0), Vector2(1.0, t0), Vector2(1.0, t1), Vector2(0.0, t1)
		)
	st.generate_normals()
	return st.commit()


static func _add_outward_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var center: Vector3 = (a + b + c) / 3.0
	var n: Vector3 = (c - a).cross(b - a)
	if n.dot(center) < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	n = n.normalized()
	st.set_normal(n); st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(a)
	st.set_normal(n); st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(b)
	st.set_normal(n); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(c)


static func _build_radial_spokes_mesh(radius: float, spoke_count: int, angle_offset: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w: float = radius * 0.095
	for i in range(spoke_count):
		var ang: float = angle_offset + (float(i) / float(spoke_count)) * TAU
		var elev: float = 0.26 if (i % 2 == 0) else -0.22
		var dir := Vector3(cos(ang) * cos(elev), sin(elev), sin(ang) * cos(elev)).normalized()
		var up_r := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		var u: Vector3 = dir.cross(up_r).normalized() * w
		var v: Vector3 = u.cross(dir).normalized() * w
		var tip: Vector3 = dir * radius
		var base_c: Vector3 = dir * (radius * 0.14)
		for sign_s in [1.0, -1.0]:
			var t_v: Vector3 = tip * sign_s
			var b_v: Vector3 = base_c * sign_s
			_add_outward_tri(st, t_v, b_v + u, b_v + v)
			_add_outward_tri(st, t_v, b_v + v, b_v - u)
			_add_outward_tri(st, t_v, b_v - u, b_v - v)
			_add_outward_tri(st, t_v, b_v - v, b_v + u)
	return st.commit()


static func _build_hex_ring_mesh(outer_r: float, inner_r: float, half_depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(6):
		var u0: float = float(i) / 6.0
		var u1: float = float(i + 1) / 6.0
		var a0: float = u0 * TAU
		var a1: float = u1 * TAU
		var o0 := Vector3(cos(a0) * outer_r, sin(a0) * outer_r, half_depth)
		var o1 := Vector3(cos(a1) * outer_r, sin(a1) * outer_r, half_depth)
		var i0 := Vector3(cos(a0) * inner_r, sin(a0) * inner_r, -half_depth)
		var i1 := Vector3(cos(a1) * inner_r, sin(a1) * inner_r, -half_depth)
		_emit_uv_quad(st, i0, o0, o1, i1, Vector2(u0, 0.0), Vector2(u0, 1.0), Vector2(u1, 1.0), Vector2(u1, 0.0))
	st.generate_normals()
	return st.commit()


static func _build_shutter_blade_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_emit_uv_quad(
		st,
		Vector3(-0.24, -0.08, 0.0), Vector3(0.32, -0.05, 0.0),
		Vector3(0.18, 0.14, 0.0), Vector3(-0.28, 0.10, 0.0),
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)
	)
	return st.commit()


static func _build_faceted_icosphere_mesh(radius: float) -> ArrayMesh:
	var phi: float = (1.0 + sqrt(5.0)) * 0.5
	var raw_verts: Array[Vector3] = [
		Vector3(-1, phi, 0), Vector3(1, phi, 0), Vector3(-1, -phi, 0), Vector3(1, -phi, 0),
		Vector3(0, -1, phi), Vector3(0, 1, phi), Vector3(0, -1, -phi), Vector3(0, 1, -phi),
		Vector3(phi, 0, -1), Vector3(phi, 0, 1), Vector3(-phi, 0, -1), Vector3(-phi, 0, 1),
	]
	var verts: Array[Vector3] = []
	for v in raw_verts:
		verts.append(v.normalized() * radius)
	var faces: Array = [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
		[1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in faces:
		var a: Vector3 = verts[f[0]]
		var b: Vector3 = verts[f[1]]
		var c: Vector3 = verts[f[2]]
		var n: Vector3 = (b - a).cross(c - a).normalized()
		for p in [a, b, c]:
			var u: float = atan2(p.z, p.x) / TAU + 0.5
			var v_c: float = clampf(p.y / maxf(radius, 0.01) * 0.5 + 0.5, 0.0, 1.0)
			st.set_normal(n)
			st.set_uv(Vector2(u, v_c))
			st.add_vertex(p)
	return st.commit()


static func _build_octahedron_mesh(radius: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0, radius, 0)
	var bot := Vector3(0, -radius, 0)
	var ring := [Vector3(radius, 0, 0), Vector3(0, 0, radius), Vector3(-radius, 0, 0), Vector3(0, 0, -radius)]
	for i in range(4):
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		_add_outward_tri(st, top, b, a)
		_add_outward_tri(st, bot, a, b)
	return st.commit()


static func _build_starburst_cross_mesh(radius: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w: float = radius * 0.16
	var axes: Array[Array] = [
		[Vector3.RIGHT, Vector3.UP],
		[Vector3.UP, Vector3.FORWARD],
		[Vector3.FORWARD, Vector3.RIGHT],
	]
	for pair in axes:
		var ax: Vector3 = pair[0]
		var perp: Vector3 = pair[1]
		_emit_uv_quad(
			st,
			-ax * radius, perp * w, ax * radius, -perp * w,
			Vector2(0.0, 0.5), Vector2(0.5, 1.0), Vector2(1.0, 0.5), Vector2(0.5, 0.0)
		)
	return st.commit()
