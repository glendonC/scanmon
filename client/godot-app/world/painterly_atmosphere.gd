class_name PainterlyAtmosphere
extends RefCounted
## SCANMON Phase 2 () - Painterly Ghibli-Luminous Sky, Periwinkle Depth Haze & Cosmic Twilight.
##
## Replaces flat cool-grey daylight across NYC & all 14+1 global cities with:
##   - Vivid cerulean zenith -> luminous warm ivory-gold horizon & chunky cumulus clouds in Day/Morning
##   - Rich apricot-coral sunset glow + warm amber rim lighting at Golden Hour
##   - Deep indigo cosmic sky + crisp twinkling starfield + sweeping Milky Way nebula at Twilight
##   - Cool periwinkle-lavender atmospheric perspective haze (zero muddy grey fog!)

const PAINTERLY_SKY_SHADER_PATH: String = "res://shaders/painterly_sky.gdshader"

static var _sky_shader_cache: Shader = null


static func clear_caches() -> void:
	_sky_shader_cache = null


static func get_sky_shader() -> Shader:
	if _sky_shader_cache != null:
		return _sky_shader_cache
	if ResourceLoader.exists(PAINTERLY_SKY_SHADER_PATH):
		_sky_shader_cache = ResourceLoader.load(PAINTERLY_SKY_SHADER_PATH) as Shader
	return _sky_shader_cache


static func apply_painterly_sky(
	env: Environment,
	preset: String,
	sky_top: Color,
	sky_horizon: Color,
	ground_bottom: Color,
	ground_horizon: Color,
	fog_color: Color
) -> void:
	## Applies `painterly_sky.gdshader` onto `env.sky.sky_material` while preserving
	## clean fallback to `ProceduralSkyMaterial` if the shader file is absent.
	if env == null:
		return
	if env.sky == null:
		env.sky = Sky.new()

	var norm := preset.strip_edges().to_lower()
	var is_twilight: bool = norm in ["twilight", "night", "neon_twilight", "shibuya_twilight", "evening"]
	var is_sunset: bool = norm in ["sunset", "golden", "dusk", "golden_sunset"]
	var is_morning: bool = norm in ["morning", "dawn"]

	var sh := get_sky_shader()
	if sh == null:
		var sm: ProceduralSkyMaterial = env.sky.sky_material as ProceduralSkyMaterial
		if sm == null:
			sm = ProceduralSkyMaterial.new()
			env.sky.sky_material = sm
		sm.sky_top_color = sky_top
		sm.sky_horizon_color = sky_horizon
		sm.ground_bottom_color = ground_bottom
		sm.ground_horizon_color = ground_horizon
		return

	var mat: ShaderMaterial = env.sky.sky_material as ShaderMaterial
	if mat == null or mat.shader != sh or bool(mat.get_meta("is_atlas_sky", false)):
		mat = ShaderMaterial.new()
		mat.shader = sh
		env.sky.sky_material = mat

	var mid_col: Color = sky_top.lerp(sky_horizon, 0.50)
	var sun_col := Color("#FFF5DC")
	var cloud_lit := Color("#FFFDF6")
	var cloud_shad := Color("#9BB8EA")
	var cloud_dens: float = 0.78
	var star_int: float = 0.0
	var neb_int: float = 0.0

	if is_twilight:
		# Dramatic Cosmic Twilight (Ref 3): deep royal indigo zenith + crisp stars + vivid Milky Way nebula!
		sky_top = Color("#05081E")
		mid_col = Color("#111D4C")
		sky_horizon = Color("#243A74")
		sun_col = Color("#9EC2FF")
		cloud_lit = Color("#4A64A0")
		cloud_shad = Color("#141E44")
		cloud_dens = 0.34
		star_int = 1.32
		neb_int = 1.24
	elif is_sunset:
		# Radiant Ghibli Golden Hour: deep cobalt zenith -> peach-coral horizon + warm golden clouds
		sky_top = Color("#263D86")
		mid_col = Color("#7A70B8")
		sky_horizon = Color("#FFAE6C")
		sun_col = Color("#FFC67C")
		cloud_lit = Color("#FFE4BE")
		cloud_shad = Color("#8D7BB2")
		cloud_dens = 0.84
		star_int = 0.14
		neb_int = 0.12
	elif is_morning:
		sky_top = Color("#2A72D4")
		mid_col = Color("#6FB8FA")
		sky_horizon = Color("#FFE9C8")
		sun_col = Color("#FFF0CC")
		cloud_lit = Color("#FFF9EE")
		cloud_shad = Color("#A8BBE6")
		cloud_dens = 0.74
	else:
		# Luminous Sunlit Painterly Day (Refs 2 & 4): vivid cerulean sky + warm ivory horizon + puffy white cumulus!
		sky_top = Color("#1F62D4")
		mid_col = Color("#60B4FC")
		sky_horizon = Color("#FDF2D8")
		sun_col = Color("#FFF8E4")
		cloud_lit = Color("#FFFFFF")
		cloud_shad = Color("#9CBBE8")
		cloud_dens = 0.80

	mat.set_shader_parameter("sky_top_color", sky_top)
	mat.set_shader_parameter("sky_mid_color", mid_col)
	mat.set_shader_parameter("sky_horizon_color", sky_horizon)
	mat.set_shader_parameter("ground_horizon_color", fog_color.lerp(sky_horizon, 0.40))
	mat.set_shader_parameter("ground_bottom_color", ground_bottom)
	mat.set_shader_parameter("sun_color", sun_col)
	mat.set_shader_parameter("cloud_lit_color", cloud_lit)
	mat.set_shader_parameter("cloud_shadow_color", cloud_shad)
	mat.set_shader_parameter("cloud_density", cloud_dens)
	mat.set_shader_parameter("star_intensity", star_int)
	mat.set_shader_parameter("nebula_intensity", neb_int)
	mat.set_shader_parameter("sky_curve", 0.24)
