shader_type spatial;
// Stylized Spellbreak / Anime Cel-Cutout Combat VFX Shader (Inspired by @goodgood3d).
// Hard-edged ALPHA_SCISSOR_THRESHOLD + step() erosion, UV-scrolled 2D Noise/Voronoi
// with Linear-Light warp, ink-black outer silhouette crowns, bold single-hue emissive
// swirls, and real directional alpha-scissored ground shadows on Metal 4.0 Mobile/Forward+.
render_mode cull_disabled, unshaded, depth_draw_opaque;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform int style_mode = 1; // 0=InkCrown, 1=EmissiveSwirl, 2=GroundBrimRing, 3=SparkSlashBarrier
uniform vec4 core_color : source_color = vec4(1.0, 0.34, 0.12, 1.0);
uniform vec4 hot_color : source_color = vec4(1.0, 0.94, 0.68, 1.0);
uniform vec4 ink_color : source_color = vec4(0.035, 0.042, 0.068, 1.0);
uniform vec2 uv_scroll = vec2(0.75, -1.45);
uniform vec2 noise_scale = vec2(4.2, 3.2);
uniform float warp_strength = 0.26;
uniform float voronoi_mix : hint_range(0.0, 1.0) = 0.35;
uniform float swirl_twist = 1.6;
uniform float ink_edge_width : hint_range(0.0, 0.35) = 0.12;
uniform float emissive_boost = 2.6;
uniform float erode_bias : hint_range(-0.5, 1.2) = 0.0;
uniform float v_fade_power = 1.25;
uniform float vertex_displace = 0.04;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
	float v = value_noise(p) * 0.65;
	v += value_noise(p * 2.07 + vec2(7.3, 3.1)) * 0.35;
	return v;
}

// Fast 2D Voronoi cellular pattern (F1 distance + F2-F1 sharp crackle ridges)
vec2 voronoi2d(vec2 x) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	float md1 = 8.0;
	float md2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash22(n + g);
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < md1) {
				md2 = md1;
				md1 = d;
			} else if (d < md2) {
				md2 = d;
			}
		}
	}
	return vec2(sqrt(md1), sqrt(md2) - sqrt(md1));
}

void vertex() {
	if (vertex_displace > 0.0001) {
		float wave = sin(UV.x * 12.566 + TIME * 11.0 - UV.y * 5.0) * 0.5 + 0.5;
		float env = sin(clamp(UV.y, 0.0, 1.0) * 3.14159);
		VERTEX += NORMAL * (wave - 0.35) * vertex_displace * env * (1.0 - progress * 0.5);
	}
}

void fragment() {
	// 1. UV-scroll + Linear-Light noise warp (@goodgood3d Mapping Location technique)
	vec2 uv = UV;
	uv.x += uv.y * swirl_twist * 0.25;
	vec2 scroll_off = uv_scroll * TIME;
	float warp_a = value_noise(uv * (noise_scale * 0.72) + scroll_off * 0.65);
	float warp_b = value_noise(uv * (noise_scale * 0.72) - scroll_off * 0.52 + vec2(4.1, 9.7));
	// Linear Light UV warp: uv + (2 * noise - 1) * strength
	vec2 warped_uv = uv * noise_scale + scroll_off + (2.0 * vec2(warp_a, warp_b) - 1.0) * warp_strength;

	float n_val = fbm2(warped_uv);
	vec2 vor = voronoi2d(warped_uv * 1.15);
	float vor_pattern = clamp(1.0 - vor.x * 0.82 + smoothstep(0.20, 0.02, vor.y) * 0.45, 0.0, 1.0);
	float tex_mask = mix(n_val, vor_pattern, voronoi_mix);

	// 2. Shape silhouette envelope by style_mode (generous open cutouts like @goodgood3d / Spellbreak!)
	float shape_env = 1.0;
	if (style_mode == 2) {
		// Concentric flat ground brim / shockwave ring: crisp outer band + trailing flame teeth
		float radial_band = sin(clamp(UV.y, 0.0, 1.0) * 3.14159);
		shape_env = pow(radial_band, 1.15);
	} else if (style_mode == 3) {
		// Crescent slash / barrier / spark energy envelope
		float u_arch = sin(clamp(UV.x, 0.0, 1.0) * 3.14159);
		float v_arch = sin(clamp(UV.y, 0.0, 1.0) * 3.14159);
		shape_env = pow(max(u_arch * 0.65 + 0.35, 0.0) * max(v_arch, 0.05), 0.85);
	} else {
		// Dome / vortex crown: sculpted wispy tongues opening upward with airy negative space
		float v_grad = 1.0 - clamp(UV.y, 0.0, 1.0);
		shape_env = pow(clamp(v_grad * 1.12, 0.0, 1.0), v_fade_power + 0.35);
	}

	float combined_mask = clamp(shape_env * 0.48 + tex_mask * 0.68, 0.0, 1.25);

	// 3. Steep ease-out burst lifecycle erosion (open stylized cutouts from frame 1, crisp carve-out 0..1)
	float p = clamp(progress, 0.0, 1.0);
	float erode_curve = smoothstep(0.04, 1.0, p);
	float base_thresh = (style_mode == 0) ? 0.56 : ((style_mode == 2) ? 0.52 : 0.44);
	float threshold = mix(base_thresh, 1.18, erode_curve) + erode_bias;

	// Hard-edged step() cutout -> ALPHA_SCISSOR_THRESHOLD = 0.5 (ZERO soft muddy fade!)
	float cutout = step(threshold, combined_mask);
	ALPHA = cutout;
	ALPHA_SCISSOR_THRESHOLD = 0.5;

	// 4. Stepped Anime / Spellbreak Cel Banding (Razor Ink Crown + Bold Single-Hue Swirl + Hot Core)
	float edge_band = combined_mask - threshold;
	float fresnel = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.6);

	vec3 final_col = core_color.rgb;
	vec3 final_emit = vec3(0.0);

	if (style_mode == 0) {
		// Ink-Black Outer Silhouette / Crown: sharp graphic flame licks + crisp accent kiss on inner cutout lip
		float rim_kiss = step(edge_band, ink_edge_width * 0.55) * (1.0 - step(0.86, p));
		final_col = mix(ink_color.rgb, core_color.rgb, rim_kiss * 0.85);
		final_emit = core_color.rgb * (rim_kiss * 1.35);
	} else if (style_mode == 1) {
		// Bold single-hue emissive swirl/vortex + white-hot interior + crisp thin ink lip
		float is_ink_lip = step(edge_band, ink_edge_width * 0.68);
		float is_hot_core = step(0.26, edge_band) * step(0.48, tex_mask);
		float is_fresnel_ink = step(0.76, fresnel) * step(edge_band, 0.18);
		float ink_mask = clamp(max(is_ink_lip, is_fresnel_ink), 0.0, 1.0);
		vec3 swirl_col = mix(core_color.rgb, hot_color.rgb, is_hot_core);
		final_col = mix(swirl_col, ink_color.rgb, ink_mask);
		final_emit = mix(swirl_col * emissive_boost * (1.0 + is_hot_core * 0.55), vec3(0.0), ink_mask);
	} else if (style_mode == 2) {
		// Concentric flat ground ring: sleek ink-black outer rim + single-hue glowing inner wave
		float is_outer_ink = step(0.76, UV.y) + step(edge_band, ink_edge_width * 0.60);
		is_outer_ink = clamp(is_outer_ink, 0.0, 1.0);
		float is_hot = step(0.24, edge_band) * step(UV.y, 0.45);
		vec3 band_col = mix(core_color.rgb, hot_color.rgb, is_hot);
		final_col = mix(band_col, ink_color.rgb, is_outer_ink);
		final_emit = mix(band_col * (emissive_boost * 0.86), vec3(0.0), is_outer_ink);
	} else {
		// High-contrast Slash / Spark / Voronoi Barrier Rune
		float is_ink_trim = step(edge_band, ink_edge_width * 0.65);
		float is_hot_blade = step(0.24, edge_band);
		vec3 blade_col = mix(core_color.rgb, hot_color.rgb, is_hot_blade);
		final_col = mix(blade_col, ink_color.rgb, is_ink_trim);
		final_emit = mix(blade_col * (emissive_boost * 1.15), vec3(0.0), is_ink_trim);
	}

	ALBEDO = final_col;
	EMISSION = final_emit;
}
