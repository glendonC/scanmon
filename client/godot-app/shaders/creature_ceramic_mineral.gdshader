shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Direction A Mobile-Safe Stylized PBR - Hand-Thrown Stoneware & Dipped Ceramic Glaze
// Fragment-only ALU (zero custom light); 4-channel COLOR_0 (R=curvature, G=AO, B=glaze mask, A=spec zone).

uniform vec3 albedo_primary : source_color = vec3(0.793, 0.426, 0.287);
uniform vec3 albedo_secondary : source_color = vec3(0.893, 0.808, 0.719);
uniform vec3 accent_color : source_color = vec3(0.449, 0.296, 0.206);
uniform vec3 rim_tint : source_color = vec3(0.812, 0.902, 1.0);

uniform float roughness_base : hint_range(0.05, 0.98) = 0.415;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.018;
uniform float rim_strength : hint_range(0.1, 0.5) = 0.285;
uniform float sheen_weight : hint_range(0.0, 1.0) = 0.057;
uniform float iridescence_weight : hint_range(0.0, 1.0) = 0.042;
uniform float sss_weight : hint_range(0.0, 1.0) = 0.12;
uniform float patina_wear : hint_range(0.0, 1.0) = 0.28;
uniform int pattern_kind : hint_range(0, 5) = 2; // 0:solid 1:banded 2:stoneware_fleck 3:woven 4:ribbed 5:faceted
uniform float pattern_scale : hint_range(0.5, 12.0) = 6.77;

uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 status_tint : source_color = vec3(0.2, 0.75, 1.0);
uniform float status_intensity : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.53);
	return fract(p.x * p.y);
}

float eval_ceramic_motif(vec2 uv, int kind, float scale) {
	vec2 p = uv * scale;
	if (kind == 1) {
		// Subtle wheel-thrown stoneware mineral bands
		return smoothstep(0.32, 0.68, 0.5 + 0.5 * sin(p.y * 6.28318)) * 0.35;
	} else if (kind == 2) {
		// Fine artisan stoneware kiln-iron micro-flecks (crisp mineral grains, ZERO blurry polka dots!)
		vec2 g1 = floor(p * 11.0);
		vec2 f1 = fract(p * 11.0) - 0.5;
		float rnd1 = hash21(g1);
		float fleck1 = smoothstep(0.22, 0.06, length(f1)) * step(0.84, rnd1);
		vec2 g2 = floor(p * 23.0 + 7.3);
		float fleck2 = step(0.91, hash21(g2)) * 0.65;
		return clamp(fleck1 + fleck2, 0.0, 1.0);
	} else if (kind == 3) {
		float gx = abs(sin(p.x * 12.56636));
		float gy = abs(sin(p.y * 12.56636));
		return clamp(0.5 * (gx + gy), 0.0, 1.0) * 0.28;
	} else if (kind == 4) {
		// Wheel-thrown pottery turning grooves
		return (0.5 + 0.5 * sin(p.y * 18.84955)) * 0.25;
	} else if (kind == 5) {
		vec2 q = abs(fract(p * 2.2) - 0.5);
		return smoothstep(0.22, 0.46, max(q.x, q.y)) * 0.32;
	}
	return 0.0;
}

void fragment() {
	float curvature = COLOR.r;
	float baked_ao = clamp(COLOR.g, 0.14, 1.0);
	float glaze_mask = COLOR.b;
	float spec_zone = COLOR.a;

	float motif = eval_ceramic_motif(UV, pattern_kind, pattern_scale);
	float edge_highlight = smoothstep(0.54, 0.86, curvature);
	float rim_drip_band = smoothstep(0.22, 0.52, glaze_mask) * smoothstep(0.86, 0.52, glaze_mask);

	// Strong material separation: raw unglazed matte terracotta clay vs hand-dipped creamy satin glaze
	vec3 clay_col = albedo_primary;
	// Subtle fine dark kiln-iron stoneware mineral flecks baked into both clay and glaze
	vec3 fleck_col = mix(accent_color * 0.72, albedo_primary * 0.58, 0.45);
	clay_col = mix(clay_col, fleck_col, motif * 0.36);
	// Warm sun-baked edge wear along stoneware bevels & rim chip
	clay_col = mix(clay_col, mix(albedo_primary, albedo_secondary, 0.45), edge_highlight * patina_wear * 0.42);

	vec3 glaze_col = mix(albedo_secondary * 0.78, fleck_col, motif * 0.24);
	// Warm toasted kiln pooling right along the wavy glaze drip-line!
	vec3 col = mix(clay_col, glaze_col, smoothstep(0.18, 0.78, glaze_mask));
	col = mix(col, mix(accent_color, albedo_primary, 0.35), rim_drip_band * 0.52);
	// Crisp porcelain edge catchlight on dipped glaze lips & ridges (bounded to preserve rim-chip relief!)
	col = mix(col, min(col * 1.05 + vec3(0.02, 0.015, 0.01), vec3(0.86)), edge_highlight * spec_zone * 0.20);

	// Painterly warm shadow-terminator crevice AO (saturated warm terracotta-umber, NEVER grey!)
	vec3 warm_shadow_tint = mix(albedo_primary * vec3(0.42, 0.21, 0.14), accent_color * 0.48, 0.55);
	float ao_t = smoothstep(0.14, 0.90, baked_ao);
	col = mix(col * (0.40 + warm_shadow_tint * 0.62), col * 0.96, ao_t);

	// Crisp stylized sky-tinted Fresnel silhouette rim (top-biased HoYoverse readability!)
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim_band = smoothstep(0.46, 0.88, 1.0 - ndotv);
	float fresnel = pow(1.0 - ndotv, 2.8);
	float sky_top_bias = mix(0.62, 1.25, smoothstep(-0.25, 0.65, NORMAL.y));

	vec3 rim_emit = mix(rim_tint, albedo_secondary, 0.24) * (rim_band * rim_strength * 0.34 * sky_top_bias);
	vec3 status_emit = status_tint * (status_intensity * (0.28 + 0.72 * fresnel));
	vec3 flash_emit = vec3(0.94, 0.90, 0.82) * hit_flash;

	// Controlled satin/matte stoneware body (0.76-0.86) vs selective satin dipped glaze & claws (0.24-0.34)!
	float matte_clay_rough = clamp(max(roughness_base + 0.36, 0.76) - edge_highlight * 0.05, 0.66, 0.88);
	float dipped_glaze_rough = clamp(0.26 + patina_wear * 0.08 - edge_highlight * 0.04, 0.20, 0.36);

	ALBEDO = mix(col, vec3(0.96, 0.94, 0.90), hit_flash * 0.55);
	METALLIC = clamp(metallic_base * 0.5, 0.0, 0.08);
	ROUGHNESS = mix(matte_clay_rough, dipped_glaze_rough, spec_zone);
	SPECULAR = mix(0.20, 0.50, spec_zone);
	CLEARCOAT = spec_zone * 0.26;
	CLEARCOAT_ROUGHNESS = 0.22;
	AO = baked_ao;
	AO_LIGHT_AFFECT = 0.68;
	// Painterly warm subsurface bounce along shadow terminator
	BACKLIGHT = mix(albedo_primary, vec3(0.92, 0.48, 0.24), 0.35) * (0.18 + sss_weight * 0.32);
	EMISSION = rim_emit + status_emit + flash_emit;
}
