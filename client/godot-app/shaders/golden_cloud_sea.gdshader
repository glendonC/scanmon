shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, unshaded;

// SCANMON Phase 2 () - Sunlit Golden-Peach & Lavender Cumulus Cloud Sea Shader
// Inspired by floating diorama worlds hovering above warm golden-hour cloud decks.
// Mobile-safe analytical FBM billow ridges, zero texture fetches, <0.2 ms GPU.

uniform vec3 u_sun_crest_color : source_color = vec3(1.0, 0.91, 0.78);
uniform vec3 u_warm_mid_color : source_color = vec3(0.95, 0.72, 0.62);
uniform vec3 u_trough_shadow_color : source_color = vec3(0.50, 0.53, 0.76);
uniform vec3 u_horizon_glow_color : source_color = vec3(0.96, 0.80, 0.68);
uniform vec3 u_sun_dir = vec3(0.62, 0.48, -0.62);
uniform float u_drift_speed : hint_range(0.0, 1.0) = 0.08;
uniform float u_time_override : hint_range(-1.0, 1000.0) = -1.0;

varying vec3 v_local_pos;
varying float v_radial_t;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float cloud_fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.52;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += amp * noise2(p);
		p = rot * p * 2.06 + vec2(1.7, 3.2);
		amp *= 0.50;
	}
	return v;
}

void vertex() {
	float t = (u_time_override >= 0.0 ? u_time_override : TIME) * u_drift_speed;
	vec2 wp = VERTEX.xz * 0.018 + vec2(t * 1.4, -t * 0.85);
	float h = cloud_fbm(wp);
	float billow = smoothstep(0.24, 0.86, h);
	// Undulate puffy cloud billows vertically so the cloud sea reads with rich 3D depth
	VERTEX.y += (billow - 0.35) * 9.5;
	v_local_pos = VERTEX;
	v_radial_t = clamp(UV.y, 0.0, 1.0);
}

void fragment() {
	float t = (u_time_override >= 0.0 ? u_time_override : TIME) * u_drift_speed;
	vec2 p = v_local_pos.xz * 0.022 + vec2(t * 1.4, -t * 0.85);
	float h0 = cloud_fbm(p);
	float h_detail = cloud_fbm(p * 2.45 - vec2(t * 0.9, t * 0.6));
	float puff = clamp(h0 * 0.72 + h_detail * 0.36, 0.0, 1.0);

	// Directional sunlight slope estimate along sun vector for crisp golden-lit cloud tops
	vec2 sdir = normalize(u_sun_dir.xz);
	float h_sun = cloud_fbm(p + sdir * 0.24);
	float slope_lit = clamp((h0 - h_sun) * 3.8 + 0.52, 0.0, 1.0);

	// Soft cool periwinkle shadow under the floating diorama disc itself (r < 42m)
	float r_xz = length(v_local_pos.xz);
	float disc_shadow = smoothstep(26.0, 56.0, r_xz);

	vec3 col = mix(u_trough_shadow_color, u_warm_mid_color, smoothstep(0.28, 0.66, puff));
	float crest_factor = smoothstep(0.46, 0.86, puff * 0.62 + slope_lit * 0.52) * mix(0.52, 1.0, disc_shadow);
	col = mix(col, u_sun_crest_color, crest_factor);

	// Warm golden rim-haze near the far outer cloud horizon
	float horizon_mix = smoothstep(0.62, 0.98, v_radial_t);
	col = mix(col, u_horizon_glow_color, horizon_mix * 0.72);

	ALBEDO = col;
	ALPHA = 1.0 - smoothstep(0.86, 1.0, v_radial_t);
}
