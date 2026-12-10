shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Direction A Mobile-Safe Stylized PBR - Cut-Glass Optical Desk Prism & Frosted Bezel
// Fragment-only ALU (zero custom light); 4-channel COLOR_0:
//   R=curvature (razor bevel dispersion catchlight), G=refraction cavity AO,
//   B=luminous prism core & shard tips, A=optical glass vs frosted quartz bezel!

uniform vec3 albedo_primary : source_color = vec3(0.43, 0.50, 0.95);
uniform vec3 albedo_secondary : source_color = vec3(0.85, 0.88, 1.0);
uniform vec3 accent_color : source_color = vec3(0.56, 0.83, 0.91);
uniform vec3 rim_tint : source_color = vec3(0.812, 0.902, 1.0);

uniform float roughness_base : hint_range(0.05, 0.98) = 0.14;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.12;
uniform float rim_strength : hint_range(0.1, 0.5) = 0.44;
uniform float sheen_weight : hint_range(0.0, 1.0) = 0.12;
uniform float iridescence_weight : hint_range(0.0, 1.0) = 0.88;
uniform float sss_weight : hint_range(0.0, 1.0) = 0.34;
uniform float patina_wear : hint_range(0.0, 1.0) = 0.08;
uniform int pattern_kind : hint_range(0, 5) = 5; // 5:angular dichroic facet planes
uniform float pattern_scale : hint_range(0.5, 12.0) = 5.4;

uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 status_tint : source_color = vec3(0.35, 0.88, 1.0);
uniform float status_intensity : hint_range(0.0, 1.0) = 0.0;

float eval_prism_facets(vec2 uv, int kind, float scale) {
	vec2 p = uv * scale;
	if (kind == 5) {
		// Sharp angular triangular / rhombic optical facet planes (NO blurry grid dots!)
		float tri_a = fract(p.x * 1.15 + p.y * 0.66);
		float tri_b = fract(p.x * 1.15 - p.y * 0.66);
		float facet_step = step(0.5, tri_a) * 0.55 + step(0.5, tri_b) * 0.45;
		float seam = min(min(tri_a, 1.0 - tri_a), min(tri_b, 1.0 - tri_b));
		float bevel_line = smoothstep(0.09, 0.015, seam);
		return clamp(facet_step * 0.65 + bevel_line * 0.55, 0.0, 1.0);
	} else if (kind == 4) {
		return smoothstep(0.35, 0.65, 0.5 + 0.5 * sin(p.x * 12.56636));
	} else if (kind == 1) {
		return smoothstep(0.35, 0.65, 0.5 + 0.5 * sin(p.y * 6.28318));
	}
	return 0.35;
}

void fragment() {
	float curvature = COLOR.r;
	float baked_ao = clamp(COLOR.g, 0.14, 1.0);
	float core_accent = COLOR.b;
	float glass_zone = COLOR.a;

	float facet = eval_prism_facets(UV, pattern_kind, pattern_scale);
	float bevel_catch = smoothstep(0.60, 0.90, curvature);
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim_band = smoothstep(0.40, 0.86, 1.0 - ndotv);
	float fresnel = pow(1.0 - ndotv, 2.8);

	// Crisp optical spectral dispersion across cut-glass prism angles
	vec3 prism_disp = 0.52 + 0.48 * cos(vec3(0.0, 2.094, 4.188) + (1.0 - ndotv) * 4.4 + facet * 1.8 + curvature * 1.4);

	// Zone 1 (A=0): Frosted sandblasted dark-indigo optical visor & collar bezel
	vec3 deep_tint = pow(clamp(albedo_primary, vec3(0.08), vec3(0.95)), vec3(1.55));
	vec3 sec_tint = pow(clamp(albedo_secondary, vec3(0.10), vec3(0.95)), vec3(1.45));
	vec3 frosted_bezel = mix(deep_tint * 0.42, vec3(0.10, 0.14, 0.28), 0.56);
	frosted_bezel = mix(frosted_bezel, sec_tint * 0.58, bevel_catch * 0.28);

	// Zone 2 (A=1): Rich jewel-toned cut-glass prism facets (ZERO blown-out white clipping!)
	// Sharply alternate darker sapphire-violet refractive faces vs bright aqua-quartz specular faces
	float facet_contrast = mix(0.46, 0.96, facet);
	vec3 glass_col = mix(deep_tint * 0.72, sec_tint * 0.88, clamp(facet * 0.48 + fresnel * 0.30, 0.0, 0.82)) * facet_contrast;
	glass_col = mix(glass_col, prism_disp * 0.82, clamp(iridescence_weight * (0.14 + 0.34 * fresnel), 0.0, 0.42));
	glass_col = mix(glass_col, accent_color * 0.76, clamp(core_accent * 0.42, 0.0, 0.75));
	// Crisp narrow prismatic chamfer highlight along razor bevel edges only
	float sharp_edge = smoothstep(0.76, 0.96, curvature);
	glass_col = mix(glass_col, mix(vec3(0.84, 0.92, 1.0), prism_disp * 0.92, 0.45), sharp_edge * 0.52);

	vec3 col = mix(frosted_bezel, glass_col, glass_zone);

	// Deep sapphire-violet internal optical refraction in concave seams (NEVER grey, NEVER washed white!)
	vec3 deep_refract = mix(deep_tint * vec3(0.24, 0.26, 0.62), vec3(0.10, 0.14, 0.38), 0.45);
	float ao_t = smoothstep(0.14, 0.90, baked_ao);
	col = mix(col * 0.38 + deep_refract * 0.52, col * 0.94, ao_t);

	// Restrained internal optical core shimmer + sky-biased spectral Fresnel rim (strictly capped under ACES!)
	float sky_top_bias = mix(0.68, 1.24, smoothstep(-0.25, 0.65, NORMAL.y));
	float core_glow = pow(ndotv, 2.2) * (0.04 + sss_weight * 0.08) * glass_zone * (0.35 + 0.65 * core_accent);
	vec3 rim_emit = mix(rim_tint, prism_disp, 0.58) * (rim_band * rim_strength * 0.26 * sky_top_bias * (0.45 + 0.55 * glass_zone));
	vec3 bevel_emit = mix(sec_tint, prism_disp, 0.50) * (sharp_edge * glass_zone * 0.09);
	vec3 core_emit = mix(deep_tint, accent_color * 0.75, 0.45) * core_glow;
	vec3 status_emit = status_tint * (status_intensity * (0.35 + 0.65 * fresnel));
	vec3 flash_emit = vec3(0.96, 0.98, 1.0) * hit_flash;

	// Dual-zone finish: frosted matte optical bezel (0.64) vs razor-glossy cut-glass facets (0.10-0.22)!
	float frosted_rough = clamp(0.64 - bevel_catch * 0.10, 0.52, 0.74);
	float glass_rough = clamp(roughness_base + patina_wear * 0.08 - sharp_edge * 0.04, 0.09, 0.24);

	ALBEDO = mix(col, vec3(0.96), hit_flash * 0.5);
	METALLIC = mix(0.20, clamp(metallic_base + 0.14, 0.12, 0.30), glass_zone);
	ROUGHNESS = mix(frosted_rough, glass_rough, glass_zone);
	SPECULAR = mix(0.28, 0.78, glass_zone);
	CLEARCOAT = glass_zone * 0.62;
	CLEARCOAT_ROUGHNESS = 0.08;
	AO = baked_ao;
	AO_LIGHT_AFFECT = 0.68;
	BACKLIGHT = mix(deep_tint, accent_color * 0.65, 0.45) * (0.08 + sss_weight * 0.12) * glass_zone;
	EMISSION = rim_emit + bevel_emit + core_emit + status_emit + flash_emit;
}
