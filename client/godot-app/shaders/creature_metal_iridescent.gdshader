shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Direction A Mobile-Safe Stylized PBR - Insulated Chassis Armor & Satin-Brushed Copper Coils
// Fragment-only ALU (zero custom light); 4-channel COLOR_0:
//   R=curvature (machined edge-wear), G=cavity AO, B=volt-brass accents,
//   A=selective metallic coil mask (0.0 matte insulated chassis armor, 1.0 satin brushed copper coils!).

uniform vec3 albedo_primary : source_color = vec3(0.823, 0.512, 0.327);
uniform vec3 albedo_secondary : source_color = vec3(0.479, 0.674, 0.803);
uniform vec3 accent_color : source_color = vec3(0.807, 0.824, 0.439);
uniform vec3 rim_tint : source_color = vec3(0.812, 0.902, 1.0);

uniform float roughness_base : hint_range(0.05, 0.98) = 0.199;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.973;
uniform float rim_strength : hint_range(0.1, 0.5) = 0.366;
uniform float sheen_weight : hint_range(0.0, 1.0) = 0.033;
uniform float iridescence_weight : hint_range(0.0, 1.0) = 0.774;
uniform float sss_weight : hint_range(0.0, 1.0) = 0.12;
uniform float patina_wear : hint_range(0.0, 1.0) = 0.24;
uniform int pattern_kind : hint_range(0, 5) = 4; // 4:brushed_coil_bands
uniform float pattern_scale : hint_range(0.5, 12.0) = 8.13;

uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 status_tint : source_color = vec3(0.25, 0.82, 1.0);
uniform float status_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float shell_host_suppress_glaze : hint_range(0.0, 1.0) = 0.0;
uniform float dynamic_shell_mode : hint_range(0.0, 1.0) = 0.0;

float eval_machined_grain(vec2 uv, int kind, float scale) {
	vec2 p = uv * scale;
	if (kind == 4) {
		// Crisp fine lathe-brushed anodized coil grooves (NO blurry wavy stripes!)
		float fine_turn = 0.5 + 0.5 * sin(p.y * 28.0);
		float micro_brush = 0.5 + 0.5 * sin(p.x * 54.0 + p.y * 6.0);
		return mix(fine_turn, micro_brush, 0.45);
	} else if (kind == 1) {
		return smoothstep(0.35, 0.65, 0.5 + 0.5 * sin(p.y * 9.42477));
	} else if (kind == 5) {
		vec2 q = abs(fract(p * 2.0) - 0.5);
		return smoothstep(0.18, 0.46, max(q.x, q.y));
	}
	return 0.5 + 0.5 * sin(p.x * 38.0);
}

void fragment() {
	float curvature = COLOR.r;
	float baked_ao = clamp(COLOR.g, 0.14, 1.0);
	float accent_mask = COLOR.b * (1.0 - shell_host_suppress_glaze);
	float coil_metal_mask = COLOR.a * (1.0 - shell_host_suppress_glaze * 0.72);

	float grain = eval_machined_grain(UV, pattern_kind, pattern_scale);
	float edge_wear = smoothstep(0.56, 0.86, curvature);

	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim_band = smoothstep(0.42, 0.88, 1.0 - ndotv);
	float fresnel = pow(1.0 - ndotv, 2.6);

	// Zone 1 (A=0): True rich matte dark vulcanized-rubber chassis & shock-boots (high contrast against copper coils!)
	vec3 insulated_chassis = mix(vec3(0.085, 0.105, 0.145), albedo_secondary * 0.24, 0.30);
	// Crisp subtle edge highlight along molded rubber bevels
	insulated_chassis = mix(insulated_chassis, vec3(0.24, 0.29, 0.37), edge_wear * (0.28 + patina_wear * 0.28));

	// Zone 2 (A=1): Rich satin-brushed copper helical tension-spring coils!
	float phase = (1.0 - ndotv) * 2.4 + curvature * 1.1;
	vec3 rich_copper = albedo_primary * vec3(1.06, 0.78, 0.56);
	vec3 subtle_anodize = mix(rich_copper, albedo_secondary * 0.82, 0.16 + 0.12 * cos(phase));
	vec3 copper_coil = mix(rich_copper, subtle_anodize, clamp(iridescence_weight * 0.22 * fresnel, 0.0, 0.28));
	copper_coil *= mix(0.88, 1.10, grain * 0.55 + edge_wear * 0.45);
	// Bright brushed specular catch along helical coil ridges
	copper_coil = mix(copper_coil, mix(rich_copper, accent_color, 0.45) * 1.14, edge_wear * 0.30);

	vec3 base_col = mix(insulated_chassis, copper_coil, coil_metal_mask);
	// Zone 3 (B=1): Bright porcelain-ivory collar & volt-brass spark-prong electrodes
	base_col = mix(base_col, mix(accent_color, vec3(0.95, 0.90, 0.72), 0.38), clamp(accent_mask * 0.88, 0.0, 1.0));

	// Compounding Species / Object-Chassis 3-zone COLOR_0 mapping (B=0 primary housing, B=0.5 secondary trim, B=1.0 hero accent!)
	if (dynamic_shell_mode > 0.5) {
		float b_raw = COLOR.b;
		float is_trim = smoothstep(0.22, 0.44, b_raw) * (1.0 - smoothstep(0.62, 0.84, b_raw));
		float is_hero = smoothstep(0.70, 0.92, b_raw);
		vec3 housing_c = albedo_primary;
		vec3 trim_c = albedo_secondary;
		vec3 hero_c = accent_color;
		vec3 shell_c = mix(housing_c, trim_c, is_trim);
		shell_c = mix(shell_c, hero_c, is_hero);
		shell_c = mix(shell_c, shell_c * 1.15 + vec3(0.05), edge_wear * 0.36);
		base_col = shell_c;
	}

	// Painterly warm shadow-crevice AO (warm indigo-bronze, NEVER black mud!)
	vec3 crevice_tint = mix(vec3(0.14, 0.18, 0.30), albedo_primary * vec3(0.42, 0.24, 0.16), coil_metal_mask);
	float ao_t = smoothstep(0.16, 0.92, baked_ao);
	base_col = mix(base_col * 0.45 + crevice_tint * 0.28, base_col * 1.04, ao_t);

	// Crisp sky-volt stylized Fresnel rim separating dark armor & copper coils cleanly off 4-city backgrounds
	float sky_top_bias = mix(0.65, 1.22, smoothstep(-0.25, 0.65, NORMAL.y));
	vec3 rim_col = mix(rim_tint, accent_color, 0.42 * coil_metal_mask);
	vec3 rim_emit = rim_col * (rim_band * rim_strength * 0.44 * sky_top_bias);
	vec3 status_emit = status_tint * (status_intensity * (0.08 + 0.58 * fresnel));
	vec3 flash_emit = vec3(0.95, 0.95, 0.98) * hit_flash;

	// Cap METALLIC safely at 0.56-0.68 on copper/brass coils (and 0.16 on matte insulated armor!)
	// so Voltcoil NEVER turns into black chrome in Studio Inspection without sky IBL!
	float coil_metallic = clamp(metallic_base * 0.64, 0.48, 0.68);
	float chassis_metallic = 0.16;
	float eff_metallic = mix(chassis_metallic, coil_metallic, max(coil_metal_mask, accent_mask * 0.85));

	// Matte insulated armor (0.68-0.78) vs crisp satin-brushed copper coils (0.24-0.32)!
	float chassis_rough = clamp(0.74 - edge_wear * 0.12 + patina_wear * 0.08, 0.60, 0.84);
	float coil_rough = clamp(max(roughness_base, 0.20) + 0.06 + (1.0 - grain) * 0.08 - edge_wear * 0.06, 0.18, 0.38);

	ALBEDO = mix(base_col, vec3(0.98), hit_flash * 0.5);
	METALLIC = eff_metallic;
	ROUGHNESS = mix(chassis_rough, coil_rough, max(coil_metal_mask, accent_mask * 0.85));
	SPECULAR = mix(0.28, 0.68, max(coil_metal_mask, accent_mask * 0.85));
	AO = baked_ao;
	AO_LIGHT_AFFECT = 0.44;
	// Warm copper/anodized bounce keeps shadows rich and illustrative in every lighting rig
	BACKLIGHT = mix(albedo_secondary * 0.22, albedo_primary * 0.36, coil_metal_mask);
	EMISSION = rim_emit + status_emit + flash_emit;
}
