class_name CityHorizonRing
extends Node3D
## 360° Seamless Horizon Skylines & Surrounding City LOD Ring ().
##
## Eliminates every "floating slab over empty blue grid" edge across NYC and ALL
## 14 global cities (+ Tokyo) in strictly 2 batched ArrayMesh draw calls (0 raw
## Godot primitives, 0 colliders, mobile-safe for Apple Silicon & iPhone 17 Pro):
## 1. `OuterGroundApron` - seamless 360° street / park / waterfront apron (inner..960m)
##                            with smooth radial alpha/fog blending into the horizon sky.
## 2. `HorizonSkylineLOD` - 360° low-poly outer city block ring (140m–850m) PLUS
##                            distinct iconic skyline silhouettes & geological backdrops
##                            (Empire State / One WTC, Namsan Tower, Marina Bay Sands,
##                            Hindu Kush, Saharan dunes & Atlantic, Shard / St Paul's,
##                            Paraná riverfront, snow-capped Andes, Pacific headland,
##                            CN Tower, Volcán de San Salvador, Frost Bank Tower,
##                            Popocatépetl, Golden Gate Bridge & Transamerica Pyramid,
##                            Tokyo Skytree & Mt. Fuji!).

var city_id: String = "nyc_manhattan_lower"
var inner_radius_m: float = 140.0
var outer_radius_m: float = 850.0
var active_tod: String = "afternoon"

var _apron_mi: MeshInstance3D = null
var _skyline_mi: MeshInstance3D = null
var _apron_mat: ShaderMaterial = null
var _skyline_mat: StandardMaterial3D = null
var _metrics: Dictionary = {}


const CITY_HORIZON_PROFILES: Dictionary = {
	"nyc_manhattan_lower": {
		"inner_r": 295.0,
		"outer_r": 860.0,
		"ground_col": Color("#4A4F57"),
		"water_col": Color("#2E5372"),
		"water_sectors": [Vector2(2.65, 3.85), Vector2(-0.55, 0.55)],  # Hudson (W) & East River (E)
		"block_base": Color("#646E7D"),
		"block_top": Color("#9BA8B8"),
		"accent_col": Color("#B8C8DC"),
		"fog_day": Color("#C6DCED"),
		"fog_sunset": Color("#E8A87C"),
		"fog_twilight": Color("#263A5E"),
		"silhouette": "nyc",
		"density": 118,
		"height_scale": 1.35,
	},
	"seoul_hongdae": {
		"inner_r": 140.0,
		"outer_r": 840.0,
		"ground_col": Color("#4E535C"),
		"water_col": Color("#325878"),
		"water_sectors": [Vector2(1.15, 2.05)],  # Han River South
		"block_base": Color("#6C7484"),
		"block_top": Color("#A4B0C2"),
		"accent_col": Color("#D96B44"),
		"fog_day": Color("#CADCF0"),
		"fog_sunset": Color("#ECA482"),
		"fog_twilight": Color("#222F52"),
		"silhouette": "seoul",
		"density": 106,
		"height_scale": 1.15,
	},
	"singapore_marina": {
		"inner_r": 140.0,
		"outer_r": 840.0,
		"ground_col": Color("#46584E"),
		"water_col": Color("#206E86"),
		"water_sectors": [Vector2(0.75, 2.55)],  # Marina Bay & Singapore Strait
		"block_base": Color("#5D7482"),
		"block_top": Color("#9EC2D0"),
		"accent_col": Color("#4BD4B8"),
		"fog_day": Color("#C2E4EC"),
		"fog_sunset": Color("#F0AE78"),
		"fog_twilight": Color("#19304E"),
		"silhouette": "singapore",
		"density": 102,
		"height_scale": 1.28,
	},
	"peshawar_bazaar": {
		"inner_r": 140.0,
		"outer_r": 850.0,
		"ground_col": Color("#8A7157"),
		"water_col": Color("#6E5D49"),
		"water_sectors": [],
		"block_base": Color("#9A7B5C"),
		"block_top": Color("#D2B28B"),
		"accent_col": Color("#D89E52"),
		"fog_day": Color("#E4D2BA"),
		"fog_sunset": Color("#E89B63"),
		"fog_twilight": Color("#342B42"),
		"silhouette": "peshawar",
		"density": 88,
		"height_scale": 0.65,
	},
	"nouakchott_atlantic": {
		"inner_r": 140.0,
		"outer_r": 850.0,
		"ground_col": Color("#C6A476"),
		"water_col": Color("#1E6A8E"),
		"water_sectors": [Vector2(2.10, 4.20)],  # Atlantic Ocean West
		"block_base": Color("#B8966C"),
		"block_top": Color("#E2C69C"),
		"accent_col": Color("#E6A84C"),
		"fog_day": Color("#E8DCC4"),
		"fog_sunset": Color("#EE9E64"),
		"fog_twilight": Color("#2A3656"),
		"silhouette": "nouakchott",
		"density": 72,
		"height_scale": 0.52,
	},
	"london_soho": {
		"inner_r": 140.0,
		"outer_r": 840.0,
		"ground_col": Color("#4D5157"),
		"water_col": Color("#395264"),
		"water_sectors": [Vector2(1.25, 1.95)],  # River Thames South
		"block_base": Color("#686C73"),
		"block_top": Color("#9BA2AC"),
		"accent_col": Color("#C8A882"),
		"fog_day": Color("#BCCAD4"),
		"fog_sunset": Color("#D69E7E"),
		"fog_twilight": Color("#23304A"),
		"silhouette": "london",
		"density": 110,
		"height_scale": 1.05,
	},
	"rosario_parana": {
		"inner_r": 140.0,
		"outer_r": 840.0,
		"ground_col": Color("#5D635B"),
		"water_col": Color("#3E6A7C"),
		"water_sectors": [Vector2(-0.80, 0.90)],  # Río Paraná East
		"block_base": Color("#7A8088"),
		"block_top": Color("#B8BDC4"),
		"accent_col": Color("#88C8E8"),
		"fog_day": Color("#C8DFEE"),
		"fog_sunset": Color("#ECA878"),
		"fog_twilight": Color("#243658"),
		"silhouette": "rosario",
		"density": 94,
		"height_scale": 0.92,
	},
	"santiago_lastarria": {
		"inner_r": 140.0,
		"outer_r": 860.0,
		"ground_col": Color("#64615A"),
		"water_col": Color("#556A78"),
		"water_sectors": [],
		"block_base": Color("#747882"),
		"block_top": Color("#B2B8C4"),
		"accent_col": Color("#DCE8F4"),
		"fog_day": Color("#C8DEF2"),
		"fog_sunset": Color("#E69C7C"),
		"fog_twilight": Color("#273356"),
		"silhouette": "santiago",
		"density": 96,
		"height_scale": 1.05,
	},
	"manta_malecon": {
		"inner_r": 140.0,
		"outer_r": 850.0,
		"ground_col": Color("#9A8E74"),
		"water_col": Color("#1B7094"),
		"water_sectors": [Vector2(3.40, 6.05)],  # Pacific Ocean North/Northwest
		"block_base": Color("#848E96"),
		"block_top": Color("#C4CDD4"),
		"accent_col": Color("#4AC4D8"),
		"fog_day": Color("#C4E4F2"),
		"fog_sunset": Color("#F2A66E"),
		"fog_twilight": Color("#1D3354"),
		"silhouette": "manta",
		"density": 78,
		"height_scale": 0.72,
	},
	"toronto_distillery": {
		"inner_r": 140.0,
		"outer_r": 850.0,
		"ground_col": Color("#555250"),
		"water_col": Color("#2C5D82"),
		"water_sectors": [Vector2(0.85, 2.35)],  # Lake Ontario South
		"block_base": Color("#6A7482"),
		"block_top": Color("#A8B6C6"),
		"accent_col": Color("#D46854"),
		"fog_day": Color("#C2DAF0"),
		"fog_sunset": Color("#E8A476"),
		"fog_twilight": Color("#223458"),
		"silhouette": "toronto",
		"density": 108,
		"height_scale": 1.25,
	},
	"san_salvador_centro": {
		"inner_r": 140.0,
		"outer_r": 850.0,
		"ground_col": Color("#5A6854"),
		"water_col": Color("#386472"),
		"water_sectors": [],
		"block_base": Color("#7E7A72"),
		"block_top": Color("#BEB8AA"),
		"accent_col": Color("#68A874"),
		"fog_day": Color("#CBE0EC"),
		"fog_sunset": Color("#EC9E6C"),
		"fog_twilight": Color("#253052"),
		"silhouette": "san_salvador",
		"density": 86,
		"height_scale": 0.76,
	},
	"austin_soco": {
		"inner_r": 140.0,
		"outer_r": 840.0,
		"ground_col": Color("#646855"),
		"water_col": Color("#346E78"),
		"water_sectors": [Vector2(-1.85, -1.25)],  # Lady Bird Lake North
		"block_base": Color("#727C88"),
		"block_top": Color("#B4C2D0"),
		"accent_col": Color("#5AC2D8"),
		"fog_day": Color("#CDE2F2"),
		"fog_sunset": Color("#F0A46C"),
		"fog_twilight": Color("#262D52"),
		"silhouette": "austin",
		"density": 96,
		"height_scale": 1.10,
	},
	"mexico_city_coyoacan": {
		"inner_r": 140.0,
		"outer_r": 850.0,
		"ground_col": Color("#686058"),
		"water_col": Color("#466470"),
		"water_sectors": [],
		"block_base": Color("#8A7468"),
		"block_top": Color("#C8B2A2"),
		"accent_col": Color("#E07452"),
		"fog_day": Color("#D4DFEC"),
		"fog_sunset": Color("#EE9E72"),
		"fog_twilight": Color("#2B2C52"),
		"silhouette": "mexico_city",
		"density": 100,
		"height_scale": 0.96,
	},
	"san_francisco_bay": {
		"inner_r": 140.0,
		"outer_r": 860.0,
		"ground_col": Color("#58605C"),
		"water_col": Color("#276080"),
		"water_sectors": [Vector2(3.60, 5.85), Vector2(-0.55, 0.50)],  # SF Bay North & East
		"block_base": Color("#707A86"),
		"block_top": Color("#B2BECB"),
		"accent_col": Color("#C84632"),
		"fog_day": Color("#C6DCEC"),
		"fog_sunset": Color("#ECA478"),
		"fog_twilight": Color("#223456"),
		"silhouette": "san_francisco",
		"density": 104,
		"height_scale": 1.12,
	},
	"tokyo_shibuya": {
		"inner_r": 140.0,
		"outer_r": 850.0,
		"ground_col": Color("#4A4F5A"),
		"water_col": Color("#2E5270"),
		"water_sectors": [],
		"block_base": Color("#626C7E"),
		"block_top": Color("#9CA8BE"),
		"accent_col": Color("#FF5A7E"),
		"fog_day": Color("#C4D8EE"),
		"fog_sunset": Color("#EA9A7E"),
		"fog_twilight": Color("#1D284C"),
		"silhouette": "tokyo",
		"density": 116,
		"height_scale": 1.24,
	},
}


func build_for_city(target_city_id: String, custom_inner_r: float = -1.0) -> Dictionary:
	city_id = target_city_id.strip_edges().to_lower()
	var profile: Dictionary = CITY_HORIZON_PROFILES.get(city_id, CITY_HORIZON_PROFILES["nyc_manhattan_lower"])
	inner_radius_m = custom_inner_r if custom_inner_r > 40.0 else float(profile.get("inner_r", 140.0))
	outer_radius_m = float(profile.get("outer_r", 850.0))

	_clear_children()

	# 1. Seamless 360° Outer Ground & Waterfront Apron (Draw Call #1)
	_apron_mi = MeshInstance3D.new()
	_apron_mi.name = "OuterGroundApron"
	_apron_mi.mesh = _build_outer_ground_apron_mesh(inner_radius_m * 0.86, outer_radius_m + 130.0, profile)
	_apron_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_apron_mi.position = Vector3(0.0, -0.18, 0.0)
	_apron_mat = _build_apron_shader_material(profile)
	_apron_mi.material_override = _apron_mat
	add_child(_apron_mi)

	# 2. Single Batched 360° Outer City Blocks + Iconic Landmarks + Mountain/Volcano Ridges (Draw Call #2)
	var build_res: Dictionary = _build_horizon_skyline_mesh(inner_radius_m, outer_radius_m, profile)
	_skyline_mi = MeshInstance3D.new()
	_skyline_mi.name = "HorizonSkylineLOD"
	_skyline_mi.mesh = build_res["mesh"] as ArrayMesh
	_skyline_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_skyline_mat = StandardMaterial3D.new()
	_skyline_mat.vertex_color_use_as_albedo = true
	_skyline_mat.roughness = 0.86
	_skyline_mat.metallic = 0.08
	_skyline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_skyline_mi.material_override = _skyline_mat
	add_child(_skyline_mi)

	_metrics = {
		"city_id": city_id,
		"draw_calls": 2,
		"inner_radius_m": inner_radius_m,
		"outer_radius_m": outer_radius_m,
		"outer_blocks_count": int(build_res["blocks"]),
		"iconic_landmarks_count": int(build_res["landmarks"]),
		"octants_covered": int(build_res["octants_covered"]),
		"uses_raw_primitives": false,
		"silhouette": String(profile.get("silhouette", "nyc")),
	}
	return _metrics


func get_horizon_metrics() -> Dictionary:
	return _metrics.duplicate(true)


func apply_time_of_day(tod: String, world_env: WorldEnvironment = null) -> void:
	active_tod = tod.strip_edges().to_lower()
	var profile: Dictionary = CITY_HORIZON_PROFILES.get(city_id, CITY_HORIZON_PROFILES["nyc_manhattan_lower"])
	var fog_col: Color = profile.get("fog_day", Color("#C6DCED")) as Color
	var tint := Color.WHITE
	var emi_e: float = 0.0
	var emi_col := Color("#FFC67A")

	if active_tod in ["sunset", "dusk", "golden", "golden_sunset"]:
		fog_col = profile.get("fog_sunset", Color("#E8A87C")) as Color
		tint = Color("#F5D8C0")
		emi_e = 0.14
		emi_col = Color("#FFB064")
	elif active_tod in ["twilight", "night", "neon_twilight", "shibuya_twilight"]:
		fog_col = profile.get("fog_twilight", Color("#263A5E")) as Color
		tint = Color("#6C7D9C")
		emi_e = 0.28
		emi_col = Color("#7098D8")

	if _apron_mat != null:
		_apron_mat.set_shader_parameter("u_fog_color", Vector3(fog_col.r, fog_col.g, fog_col.b))
		_apron_mat.set_shader_parameter("u_tint", Vector3(tint.r, tint.g, tint.b))
	if _skyline_mat != null:
		_skyline_mat.albedo_color = tint
		_skyline_mat.emission_enabled = emi_e > 0.01
		_skyline_mat.emission = emi_col
		_skyline_mat.emission_energy_multiplier = emi_e

	if world_env != null and world_env.environment != null:
		apply_horizon_fog_to_environment(world_env.environment, city_id, active_tod)


static func apply_horizon_fog_to_environment(env: Environment, target_city_id: String, tod: String = "afternoon") -> void:
	if env == null:
		return
	var profile: Dictionary = CITY_HORIZON_PROFILES.get(target_city_id.strip_edges().to_lower(), CITY_HORIZON_PROFILES["nyc_manhattan_lower"])
	var key := tod.strip_edges().to_lower()
	# Phase 2 Luminous periwinkle-lavender atmospheric perspective (replaces dull cool-grey fog!)
	var raw_day_fog: Color = profile.get("fog_day", Color("#A8C4F2")) as Color
	var fog_col: Color = raw_day_fog.lerp(Color("#A8C4F4"), 0.52)
	var dens: float = 0.00084
	if key in ["sunset", "dusk", "golden", "golden_sunset"]:
		fog_col = (profile.get("fog_sunset", Color("#F0AA84")) as Color).lerp(Color("#F6B288"), 0.45)
		dens = 0.00102
	elif key in ["twilight", "night", "neon_twilight", "shibuya_twilight"]:
		fog_col = (profile.get("fog_twilight", Color("#223668")) as Color).lerp(Color("#253D78"), 0.45)
		dens = 0.00116

	env.fog_enabled = true
	env.fog_light_color = fog_col
	env.fog_density = dens
	env.fog_aerial_perspective = 0.64
	env.fog_sky_affect = 0.32
	if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
		var sm := env.sky.sky_material as ProceduralSkyMaterial
		sm.ground_horizon_color = fog_col.lerp(sm.sky_horizon_color, 0.45)
	elif env.sky != null and env.sky.sky_material is ShaderMaterial:
		var shm := env.sky.sky_material as ShaderMaterial
		shm.set_shader_parameter("ground_horizon_color", fog_col)


func _clear_children() -> void:
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	_apron_mi = null
	_skyline_mi = null


static func _angle_in_sectors(ang: float, sectors: Array) -> bool:
	var a: float = fposmod(ang, TAU)
	for s in sectors:
		if not (s is Vector2):
			continue
		var v := s as Vector2
		var lo: float = fposmod(v.x, TAU)
		var hi: float = fposmod(v.y, TAU)
		if lo <= hi:
			if a >= lo and a <= hi:
				return true
		else:
			if a >= lo or a <= hi:
				return true
	return false


static func _build_outer_ground_apron_mesh(r_in: float, r_out: float, profile: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs: int = 72
	var rings: Array[float] = [r_in, lerpf(r_in, r_out, 0.30), lerpf(r_in, r_out, 0.68), r_out]
	var ground_col: Color = profile.get("ground_col", Color("#525860")) as Color
	var water_col: Color = profile.get("water_col", Color("#2A5878")) as Color
	var water_sectors: Array = profile.get("water_sectors", [])

	for ri in range(rings.size() - 1):
		var r0: float = rings[ri]
		var r1: float = rings[ri + 1]
		var t0: float = float(ri) / float(rings.size() - 1)
		var t1: float = float(ri + 1) / float(rings.size() - 1)
		for si in range(segs):
			var a0: float = (float(si) / float(segs)) * TAU
			var a1: float = (float(si + 1) / float(segs)) * TAU
			var amid: float = 0.5 * (a0 + a1)
			var is_water: bool = _angle_in_sectors(amid, water_sectors)
			var base_c: Color = water_col if is_water else ground_col
			var c0 := Color(base_c.r, base_c.g, base_c.b, 1.0 - t0 * 0.25)
			var c1 := Color(base_c.r, base_c.g, base_c.b, 1.0 - t1 * 0.85)
			var y0: float = -0.35 if is_water else -0.05
			var y1: float = -0.35 if is_water else -0.22

			var p00 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
			var p10 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
			var p11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
			var p01 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)

			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(a0 / TAU, t0))
			st.set_color(c0)
			st.add_vertex(p00)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(a1 / TAU, t0))
			st.set_color(c0)
			st.add_vertex(p10)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(a1 / TAU, t1))
			st.set_color(c1)
			st.add_vertex(p11)

			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(a0 / TAU, t0))
			st.set_color(c0)
			st.add_vertex(p00)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(a1 / TAU, t1))
			st.set_color(c1)
			st.add_vertex(p11)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(a0 / TAU, t1))
			st.set_color(c1)
			st.add_vertex(p01)

	return st.commit()


static func _build_apron_shader_material(profile: Dictionary) -> ShaderMaterial:
	var fog_col: Color = profile.get("fog_day", Color("#C6DCED")) as Color
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, unshaded;
uniform vec3 u_fog_color = vec3(0.78, 0.86, 0.93);
uniform vec3 u_tint = vec3(1.0, 1.0, 1.0);
varying vec3 v_wp;
void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float r_t = clamp(UV.y, 0.0, 1.0);
	vec2 grid = abs(fract(v_wp.xz / 42.0) - 0.5) * 2.0;
	float street_line = max(smoothstep(0.93, 0.99, grid.x), smoothstep(0.93, 0.99, grid.y));
	vec3 base_c = COLOR.rgb * u_tint * (1.0 - street_line * 0.14 * (1.0 - r_t));
	float horizon_mix = smoothstep(0.32, 0.96, r_t);
	ALBEDO = mix(base_c, u_fog_color, horizon_mix);
	ALPHA = 1.0 - smoothstep(0.84, 1.0, r_t);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("u_fog_color", Vector3(fog_col.r, fog_col.g, fog_col.b))
	mat.set_shader_parameter("u_tint", Vector3.ONE)
	return mat


static func _build_horizon_skyline_mesh(r_in: float, r_out: float, profile: Dictionary) -> Dictionary:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(profile.get("silhouette", "nyc"))) + 4099

	var base_col: Color = profile.get("block_base", Color("#687280")) as Color
	var top_col: Color = profile.get("block_top", Color("#A4B0C0")) as Color
	var acc_col: Color = profile.get("accent_col", Color("#C4D4E4")) as Color
	var water_sectors: Array = profile.get("water_sectors", [])
	var density: int = int(profile.get("density", 96))
	var h_scale: float = float(profile.get("height_scale", 1.0))

	var octant_flags: Array[bool] = [false, false, false, false, false, false, false, false]
	var blocks_added: int = 0

	# 1. 360° Surrounding Low-Poly Outer City Blocks (guaranteed coverage across all 8 octants!)
	for i in range(density):
		var frac: float = float(i) / float(maxi(1, density))
		var ang: float = frac * TAU + rng.randf_range(-0.025, 0.025)
		var is_water: bool = _angle_in_sectors(ang, water_sectors)
		# Over water sectors, push skyline blocks across the river/bay onto the far shore!
		var dist: float = rng.randf_range(lerpf(r_in, r_out, 0.56), r_out * 0.94) if is_water else rng.randf_range(r_in + 18.0, r_out * 0.82)
		var w: float = rng.randf_range(16.0, 40.0)
		var d: float = rng.randf_range(16.0, 38.0)
		var tier_mult: float = 1.35 if (i % 5 == 0) else 0.85
		var h: float = rng.randf_range(18.0, 74.0) * h_scale * tier_mult
		var cx: float = cos(ang) * dist
		var cz: float = sin(ang) * dist
		var yaw: float = -ang + rng.randf_range(-0.22, 0.22)
		var shade_mix: float = rng.randf_range(0.0, 0.45)
		var c_bot: Color = base_col.lerp(acc_col, shade_mix * 0.25).darkened(rng.randf_range(0.0, 0.14))
		var c_top: Color = top_col.lerp(acc_col, shade_mix * 0.35)
		_append_prism(st, Vector3(cx, -0.2, cz), Vector3(w, h, d), yaw, c_bot, c_top)
		if h > 54.0:
			# Stepped architectural crown setback
			_append_prism(st, Vector3(cx, h - 0.5, cz), Vector3(w * 0.62, h * 0.24, d * 0.62), yaw, c_top.darkened(0.08), c_top.lightened(0.08))
		octant_flags[clampi(int(floor(fposmod(ang, TAU) / (TAU / 8.0))), 0, 7)] = true
		blocks_added += 1

	# 2. City-Specific Iconic Skyline Landmarks & Geological Features (Mountains / Volcanoes / Bridges / Towers)
	var landmarks_added: int = _append_city_iconic_silhouettes(
		st,
		String(profile.get("silhouette", "nyc")),
		r_in,
		r_out,
		base_col,
		top_col,
		acc_col
	)

	var octs: int = 0
	for f in octant_flags:
		if f:
			octs += 1

	return {
		"mesh": st.commit(),
		"blocks": blocks_added,
		"landmarks": landmarks_added,
		"octants_covered": octs,
	}


static func _append_city_iconic_silhouettes(
	st: SurfaceTool,
	sil: String,
	r_in: float,
	r_out: float,
	base_col: Color,
	top_col: Color,
	acc_col: Color
) -> int:
	var count: int = 0
	match sil:
		"nyc":
			# Empire State Building due North (-Z, Midtown)
			var esb := Vector3(12.0, 0.0, -510.0)
			_append_prism(st, esb, Vector3(44.0, 96.0, 32.0), 0.0, base_col, top_col)
			_append_prism(st, esb + Vector3(0.0, 96.0, 0.0), Vector3(28.0, 88.0, 22.0), 0.0, base_col.lightened(0.06), top_col.lightened(0.06))
			_append_prism(st, esb + Vector3(0.0, 184.0, 0.0), Vector3(16.0, 42.0, 14.0), 0.0, top_col, top_col.lightened(0.14))
			_append_tapered_spire(st, esb + Vector3(0.0, 226.0, 0.0), 6.0, 0.8, 56.0, Color("#D6E4F2"), Color("#F5FAFF"))
			count += 1
			# One World Trade Center due South (+Z, Lower Manhattan / FiDi)
			var wtc := Vector3(-68.0, 0.0, 560.0)
			_append_prism(st, wtc, Vector3(42.0, 48.0, 42.0), 0.2, Color("#607A96"), Color("#8EB2D4"))
			_append_tapered_spire(st, wtc + Vector3(0.0, 48.0, 0.0), 21.0, 12.5, 195.0, Color("#7CA2C4"), Color("#CBE2F6"))
			_append_tapered_spire(st, wtc + Vector3(0.0, 243.0, 0.0), 2.5, 0.5, 62.0, Color("#DCEBF8"), Color("#FFFFFF"))
			count += 1
			# Chrysler Building NE
			var chry := Vector3(165.0, 0.0, -545.0)
			_append_prism(st, chry, Vector3(30.0, 155.0, 28.0), 0.1, base_col, top_col)
			_append_tapered_spire(st, chry + Vector3(0.0, 155.0, 0.0), 14.0, 0.7, 68.0, Color("#C6D2DE"), Color("#F4F8FC"))
			count += 1
		"seoul":
			# Bukhansan & Namsan Mountain Ridges
			_append_mountain_ridge(st, -2.55, -0.55, 640.0, 138.0, Color("#4D5B6B"), Color("#7E90A4"), 14)
			_append_mountain_ridge(st, 0.35, 1.15, 510.0, 96.0, Color("#4B6058"), Color("#738C82"), 8)
			# Namsan Seoul Tower perched on Namsan ridge!
			var namsan := Vector3(240.0, 82.0, 290.0)
			_append_tapered_spire(st, namsan, 7.5, 5.2, 82.0, Color("#BAC6D4"), Color("#DCE6F2"))
			_append_prism(st, namsan + Vector3(0.0, 82.0, 0.0), Vector3(22.0, 16.0, 22.0), 0.0, Color("#D87250"), Color("#F4A480"))
			_append_tapered_spire(st, namsan + Vector3(0.0, 98.0, 0.0), 3.0, 0.6, 48.0, Color("#DCE6F2"), Color("#FFFFFF"))
			count += 3
		"singapore":
			# Iconic Marina Bay Sands 3 Towers + Cantilevered SkyPark Boat Deck!
			var mbs_center := Vector3(95.0, 0.0, 390.0)
			for ti in range(-1, 2):
				var tx: float = float(ti) * 44.0
				_append_prism(st, mbs_center + Vector3(tx, 0.0, 0.0), Vector3(24.0, 148.0, 18.0), 0.06, Color("#6C8A9C"), Color("#B4D4E4"))
			# Cantilevered SkyPark boat deck bridging all 3 towers
			_append_prism(st, mbs_center + Vector3(12.0, 148.0, 0.0), Vector3(156.0, 12.0, 28.0), 0.06, Color("#98C6D4"), Color("#E2F4FA"))
			# Distant Supertree Grove silhouettes flanking the bay
			for si in range(3):
				var sx: float = -155.0 + float(si) * 42.0
				_append_tapered_spire(st, Vector3(sx, 0.0, 330.0), 8.0, 4.0, 48.0, Color("#56486E"), Color("#825A8C"))
				_append_tapered_spire(st, Vector3(sx, 48.0, 330.0), 4.0, 18.0, 12.0, Color("#5A9E7E"), Color("#94DFB2"))
			count += 4
		"peshawar":
			# Majestic Hindu Kush layered mountain horizon encircling Peshawar valley
			_append_mountain_ridge(st, -3.14, 0.45, 660.0, 168.0, Color("#8A7058"), Color("#C8B296"), 18)
			_append_mountain_ridge(st, 0.45, 3.14, 710.0, 118.0, Color("#967A5E"), Color("#CEB696"), 14)
			# Bala Hisar historic sandstone fortress & slender bazaar minarets
			_append_prism(st, Vector3(-210.0, 0.0, -290.0), Vector3(96.0, 42.0, 58.0), 0.25, Color("#A47C56"), Color("#D2AE82"))
			for mi in range(2):
				var mx: float = 150.0 + float(mi) * 68.0
				_append_tapered_spire(st, Vector3(mx, 0.0, -275.0), 5.5, 2.2, 74.0, Color("#B48C62"), Color("#E6CAA2"))
			count += 4
		"nouakchott":
			# Golden ochre Saharan sand dune waves along East horizon
			_append_mountain_ridge(st, -1.20, 1.35, 580.0, 62.0, Color("#C69B66"), Color("#E8C894"), 12)
			# Coastal Mauritanian Mosque minaret + Atlantic harbor cranes
			_append_tapered_spire(st, Vector3(240.0, 0.0, -180.0), 7.0, 2.5, 66.0, Color("#C4A47C"), Color("#EFE0C4"))
			for ci in range(3):
				_append_prism(st, Vector3(-340.0, 0.0, -90.0 + float(ci) * 85.0), Vector3(8.0, 52.0, 8.0), 0.0, Color("#7A848E"), Color("#C67C46"))
			count += 3
		"london":
			# The Shard (SE)
			var shard := Vector3(210.0, 0.0, 420.0)
			_append_tapered_spire(st, shard, 28.0, 1.8, 224.0, Color("#6D8398"), Color("#C8DCF0"))
			# The Gherkin (East)
			var gherkin := Vector3(360.0, 0.0, 110.0)
			_append_tapered_spire(st, gherkin, 18.0, 23.0, 74.0, Color("#5A7082"), Color("#8DA6B8"))
			_append_tapered_spire(st, gherkin + Vector3(0.0, 74.0, 0.0), 23.0, 3.0, 76.0, Color("#8DA6B8"), Color("#C4D6E4"))
			# St Paul's Dome (ESE)
			var stp := Vector3(270.0, 0.0, 240.0)
			_append_prism(st, stp, Vector3(58.0, 44.0, 42.0), 0.15, Color("#8E887E"), Color("#C4BEB4"))
			_append_tapered_spire(st, stp + Vector3(0.0, 44.0, 0.0), 20.0, 2.5, 52.0, Color("#9EA6AA"), Color("#CFD8DC"))
			count += 3
		"rosario":
			# Distant National Flag Memorial sandstone obelisk & Paraná riverfront skyline
			var flag_m := Vector3(240.0, 0.0, -110.0)
			_append_prism(st, flag_m, Vector3(52.0, 28.0, 36.0), 0.1, Color("#AEA496"), Color("#DFD6C8"))
			_append_tapered_spire(st, flag_m + Vector3(0.0, 28.0, 0.0), 11.0, 4.2, 112.0, Color("#C4BAA8"), Color("#F2ECE0"))
			# Rosario-Victoria suspension bridge silhouette along NE Paraná River
			for pi in range(2):
				_append_tapered_spire(st, Vector3(440.0, 0.0, -340.0 + float(pi) * 140.0), 8.0, 2.8, 98.0, Color("#8A98A8"), Color("#C8D4E2"))
			count += 2
		"santiago":
			# Dramatic Snow-Capped Andes Cordillera rising towering along the entire East horizon!
			_append_mountain_ridge(st, -1.65, 1.55, 620.0, 265.0, Color("#5A6276"), Color("#F2F7FC"), 22, true)
			_append_mountain_ridge(st, -1.95, 1.85, 760.0, 215.0, Color("#6C768C"), Color("#E6EFF8"), 18, true)
			# Gran Torre Costanera (tallest spire in South America)
			var costanera := Vector3(220.0, 0.0, -250.0)
			_append_tapered_spire(st, costanera, 24.0, 11.0, 212.0, Color("#688098"), Color("#C6DCF0"))
			count += 3
		"manta":
			# Coastal Pacific hills to South/West & harbor skyline
			_append_mountain_ridge(st, 0.50, 2.85, 640.0, 118.0, Color("#567460"), Color("#8AA888"), 14)
			# Manta Port lighthouse & coastal twin beachfront towers
			_append_tapered_spire(st, Vector3(-260.0, 0.0, -310.0), 7.0, 3.0, 62.0, Color("#D4C8B4"), Color("#F6EFE2"))
			_append_prism(st, Vector3(190.0, 0.0, -290.0), Vector3(26.0, 88.0, 22.0), 0.2, Color("#7A94A6"), Color("#C2DCEB"))
			count += 3
		"toronto":
			# Unmistakable CN Tower due West/Southwest!
			var cn := Vector3(-240.0, 0.0, 210.0)
			_append_tapered_spire(st, cn, 16.0, 6.2, 168.0, Color("#8894A2"), Color("#C6D2DE"))
			# SkyPod main observation deck ring
			_append_prism(st, cn + Vector3(0.0, 162.0, 0.0), Vector3(34.0, 16.0, 34.0), 0.0, Color("#B4C2D0"), Color("#EDF4FA"))
			_append_tapered_spire(st, cn + Vector3(0.0, 178.0, 0.0), 5.0, 0.6, 108.0, Color("#C6D2DE"), Color("#FFFFFF"))
			count += 1
		"san_salvador":
			# Majestic Volcán de San Salvador (Quezaltepec) volcanic massif to NW!
			_append_mountain_ridge(st, 2.25, 4.45, 590.0, 228.0, Color("#3F5848"), Color("#6C8872"), 14)
			# Secondary volcanic ridge + modern Torre Futura skyline cluster
			_append_mountain_ridge(st, -0.55, 1.55, 680.0, 145.0, Color("#4D6658"), Color("#7E9886"), 12)
			_append_prism(st, Vector3(-210.0, 0.0, -170.0), Vector3(26.0, 96.0, 22.0), 0.18, Color("#6A8496"), Color("#B6D0E2"))
			count += 3
		"austin":
			# Texas Hill Country rolling hills to West
			_append_mountain_ridge(st, 1.95, 4.15, 650.0, 88.0, Color("#5E7058"), Color("#94A688"), 14)
			# Iconic Frost Bank Tower (stepped owl-crown glass peak) due North across Lady Bird Lake!
			var frost := Vector3(32.0, 0.0, -340.0)
			_append_prism(st, frost, Vector3(32.0, 118.0, 28.0), 0.05, Color("#64869E"), Color("#A8CEE4"))
			_append_tapered_spire(st, frost + Vector3(0.0, 118.0, 0.0), 18.0, 3.0, 48.0, Color("#98C6DE"), Color("#E6F6FF"))
			count += 2
		"mexico_city":
			# Valley of Mexico volcanic peaks (Popocatépetl & Iztaccíhuatl) to SE!
			_append_mountain_ridge(st, 0.15, 1.45, 680.0, 225.0, Color("#60647A"), Color("#ECF2F8"), 14, true)
			_append_mountain_ridge(st, 2.10, 4.60, 700.0, 142.0, Color("#666B76"), Color("#9EA6B2"), 14)
			# Torre Latinoamericana spire due North
			var latino := Vector3(-45.0, 0.0, -380.0)
			_append_prism(st, latino, Vector3(28.0, 128.0, 26.0), 0.0, Color("#6C8292"), Color("#AEC6D6"))
			_append_tapered_spire(st, latino + Vector3(0.0, 128.0, 0.0), 8.0, 0.8, 52.0, Color("#C4D6E4"), Color("#F6FAFF"))
			count += 3
		"san_francisco":
			# Marin Headlands hills across Golden Gate
			_append_mountain_ridge(st, 3.60, 5.20, 720.0, 134.0, Color("#5C6C5A"), Color("#8FA28A"), 14)
			# Iconic Golden Gate Bridge vermilion twin towers + suspension span!
			var gg_col := Color("#C84430")
			var gg_top := Color("#E86A50")
			var g1 := Vector3(-310.0, 0.0, -390.0)
			var g2 := Vector3(-170.0, 0.0, -455.0)
			_append_prism(st, g1, Vector3(16.0, 142.0, 12.0), 0.42, gg_col, gg_top)
			_append_prism(st, g2, Vector3(16.0, 142.0, 12.0), 0.42, gg_col, gg_top)
			_append_prism(st, 0.5 * (g1 + g2) + Vector3(0.0, 46.0, 0.0), Vector3(178.0, 6.0, 12.0), 0.42, gg_col, gg_top)
			# Transamerica Pyramid due East
			var trans := Vector3(260.0, 0.0, -180.0)
			_append_tapered_spire(st, trans, 24.0, 1.6, 194.0, Color("#B2BCC6"), Color("#F2F6FA"))
			count += 3
		"tokyo":
			# Tokyo Skytree NE + Tokyo Tower SE + distant Mt. Fuji West!
			var skytree := Vector3(290.0, 0.0, -360.0)
			_append_tapered_spire(st, skytree, 18.0, 2.0, 250.0, Color("#88A2BA"), Color("#E6F2FC"))
			var ttower := Vector3(260.0, 0.0, 240.0)
			_append_tapered_spire(st, ttower, 18.0, 1.4, 168.0, Color("#D64838"), Color("#F4E4DC"))
			# Iconic snow-capped Mt. Fuji silhouette to the West-Southwest
			_append_mountain_ridge(st, 2.35, 3.15, 760.0, 210.0, Color("#586882"), Color("#F4F8FC"), 8, true)
			count += 3
		_:
			# Generic tasteful civic spire fallback
			_append_tapered_spire(st, Vector3(0.0, 0.0, -lerpf(r_in, r_out, 0.65)), 18.0, 2.0, 140.0, base_col, acc_col)
			count += 1
	return count


static func _append_prism(
	st: SurfaceTool,
	base_center: Vector3,
	dims: Vector3,
	yaw: float,
	col_bottom: Color,
	col_top: Color
) -> void:
	var hx: float = dims.x * 0.5
	var hy: float = dims.y
	var hz: float = dims.z * 0.5
	var cy: float = cos(yaw)
	var sy: float = sin(yaw)
	var xform := func(lx: float, ly: float, lz: float) -> Vector3:
		return base_center + Vector3(lx * cy - lz * sy, ly, lx * sy + lz * cy)

	var b0: Vector3 = xform.call(-hx, 0.0, -hz)
	var b1: Vector3 = xform.call(hx, 0.0, -hz)
	var b2: Vector3 = xform.call(hx, 0.0, hz)
	var b3: Vector3 = xform.call(-hx, 0.0, hz)
	var t0: Vector3 = xform.call(-hx, hy, -hz)
	var t1: Vector3 = xform.call(hx, hy, -hz)
	var t2: Vector3 = xform.call(hx, hy, hz)
	var t3: Vector3 = xform.call(-hx, hy, hz)

	_add_quad_vc(st, b0, b1, t1, t0, col_bottom, col_top)
	_add_quad_vc(st, b1, b2, t2, t1, col_bottom.darkened(0.08), col_top.darkened(0.05))
	_add_quad_vc(st, b2, b3, t3, t2, col_bottom.darkened(0.14), col_top.darkened(0.10))
	_add_quad_vc(st, b3, b0, t0, t3, col_bottom.darkened(0.05), col_top.darkened(0.02))
	_add_quad_vc(st, t0, t1, t2, t3, col_top.lightened(0.06), col_top.lightened(0.06))


static func _append_tapered_spire(
	st: SurfaceTool,
	base_center: Vector3,
	r_bottom: float,
	r_top: float,
	height: float,
	col_bottom: Color,
	col_top: Color
) -> void:
	var sides: int = 8
	for i in range(sides):
		var a0: float = (float(i) / float(sides)) * TAU
		var a1: float = (float(i + 1) / float(sides)) * TAU
		var b0 := base_center + Vector3(cos(a0) * r_bottom, 0.0, sin(a0) * r_bottom)
		var b1 := base_center + Vector3(cos(a1) * r_bottom, 0.0, sin(a1) * r_bottom)
		var t0 := base_center + Vector3(cos(a0) * r_top, height, sin(a0) * r_top)
		var t1 := base_center + Vector3(cos(a1) * r_top, height, sin(a1) * r_top)
		var side_shade: float = 0.08 * (0.5 + 0.5 * sin(a0))
		_add_quad_vc(st, b0, b1, t1, t0, col_bottom.darkened(side_shade), col_top.darkened(side_shade * 0.5))


static func _append_mountain_ridge(
	st: SurfaceTool,
	ang_start: float,
	ang_end: float,
	radius_m: float,
	peak_h: float,
	base_col: Color,
	peak_col: Color,
	segments: int = 12,
	snow_capped: bool = false
) -> void:
	var n: int = maxi(4, segments)
	for i in range(n):
		var u0: float = float(i) / float(n)
		var u1: float = float(i + 1) / float(n)
		var a0: float = lerpf(ang_start, ang_end, u0)
		var a1: float = lerpf(ang_start, ang_end, u1)
		var env0: float = sin(u0 * PI)
		var env1: float = sin(u1 * PI)
		var env_m: float = sin(((u0 + u1) * 0.5) * PI)
		var jagged: float = 0.65 + 0.35 * absf(sin(float(i) * 2.15 + 0.6))
		var hm: float = peak_h * env_m * jagged
		var h0: float = peak_h * env0 * (0.45 + 0.25 * absf(cos(float(i) * 1.7)))
		var h1: float = peak_h * env1 * (0.45 + 0.25 * absf(cos(float(i + 1) * 1.7)))
		var am: float = 0.5 * (a0 + a1)

		var p_b0 := Vector3(cos(a0) * radius_m, -4.0, sin(a0) * radius_m)
		var p_b1 := Vector3(cos(a1) * radius_m, -4.0, sin(a1) * radius_m)
		var p_t0 := Vector3(cos(a0) * (radius_m + 24.0), h0, sin(a0) * (radius_m + 24.0))
		var p_t1 := Vector3(cos(a1) * (radius_m + 24.0), h1, sin(a1) * (radius_m + 24.0))
		var p_pk := Vector3(cos(am) * (radius_m + 42.0), hm, sin(am) * (radius_m + 42.0))

		var c_pk: Color = peak_col if (snow_capped and hm > peak_h * 0.52) else base_col.lerp(peak_col, clampf(hm / maxf(peak_h, 1.0), 0.2, 0.85))
		var c_t0: Color = base_col.lerp(peak_col, clampf(h0 / maxf(peak_h, 1.0), 0.1, 0.65))
		var c_t1: Color = base_col.lerp(peak_col, clampf(h1 / maxf(peak_h, 1.0), 0.1, 0.65))

		_add_tri_vc(st, p_b0, p_b1, p_pk, base_col, base_col.darkened(0.06), c_pk)
		_add_tri_vc(st, p_b0, p_pk, p_t0, base_col, c_pk, c_t0)
		_add_tri_vc(st, p_b1, p_t1, p_pk, base_col.darkened(0.06), c_t1, c_pk)


static func _add_quad_vc(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	c_bot: Color,
	c_top: Color
) -> void:
	var n: Vector3 = (p1 - p0).cross(p2 - p0)
	if n.length_squared() > 1e-6:
		n = n.normalized()
	else:
		n = Vector3.UP
	st.set_normal(n)
	st.set_color(c_bot)
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_color(c_bot)
	st.add_vertex(p1)
	st.set_normal(n)
	st.set_color(c_top)
	st.add_vertex(p2)

	st.set_normal(n)
	st.set_color(c_bot)
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_color(c_top)
	st.add_vertex(p2)
	st.set_normal(n)
	st.set_color(c_top)
	st.add_vertex(p3)


static func _add_tri_vc(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	c0: Color,
	c1: Color,
	c2: Color
) -> void:
	var n: Vector3 = (p1 - p0).cross(p2 - p0)
	if n.length_squared() > 1e-6:
		n = n.normalized()
	else:
		n = Vector3.UP
	st.set_normal(n)
	st.set_color(c0)
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_color(c1)
	st.add_vertex(p1)
	st.set_normal(n)
	st.set_color(c2)
	st.add_vertex(p2)
