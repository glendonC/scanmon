shader_type sky;

// SCANMON Phase 2 () - Painterly Ghibli Daylight + Golden Cumulus + Seamless Cosmic Twilight Sky
// Mobile-safe Godot 4.7.2 Sky Shader (100% seamless 3D-projected coordinates - ZERO North UV seam!):
//   - Day: Vivid cerulean zenith -> luminous warm ivory-gold horizon + crisp chunky cumulus clouds
//   - Sunset: Deep cobalt-indigo zenith -> rich apricot-coral horizon + peach-lit cumulus silhouettes
//   - Twilight: Deep cosmic indigo zenith + isotropic 3D-cell twinkling starfield + seamless Milky Way nebula

uniform vec3 sky_top_color : source_color = vec3(0.14, 0.44, 0.86);
uniform vec3 sky_mid_color : source_color = vec3(0.44, 0.73, 0.98);
uniform vec3 sky_horizon_color : source_color = vec3(0.98, 0.94, 0.84);
uniform vec3 ground_horizon_color : source_color = vec3(0.68, 0.77, 0.92);
uniform vec3 ground_bottom_color : source_color = vec3(0.36, 0.42, 0.56);

uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.82);
uniform vec3 cloud_lit_color : source_color = vec3(1.0, 0.99, 0.96);
uniform vec3 cloud_shadow_color : source_color = vec3(0.66, 0.78, 0.95);
uniform float cloud_density : hint_range(0.0, 1.2) = 0.72;
uniform float cloud_speed : hint_range(0.0, 0.2) = 0.012;

uniform float star_intensity : hint_range(0.0, 1.5) = 0.0;
uniform float nebula_intensity : hint_range(0.0, 1.5) = 0.0;
uniform float sky_curve : hint_range(0.05, 1.0) = 0.24;

float hash31(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

// 100% seamless 3D value noise on unit sphere direction - zero atan() seam anywhere across 360°!
float vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
		mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y),
		u.z
	);
}

float fbm3d(vec3 p) {
	float v = 0.0;
	float a = 0.54;
	for (int i = 0; i < 3; i++) {
		v += a * vnoise3(p);
		p = p * 2.06 + vec3(3.1, 1.7, 2.5);
		a *= 0.48;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float elev = dir.y;
	vec3 col;

	if (elev >= 0.0) {
		// Smooth 3-stop painterly sky gradient
		float h_curve = pow(clamp(elev, 0.0, 1.0), sky_curve * 2.2);
		float mid_band = smoothstep(0.0, 0.34, elev);
		float top_band = smoothstep(0.22, 0.92, elev);
		col = mix(sky_horizon_color, sky_mid_color, mid_band);
		col = mix(col, sky_top_color, top_band * 0.88 + h_curve * 0.12);

		// Warm Mie sun halo & crisp solar disc from active DirectionalLight3D
		if (LIGHT0_ENABLED) {
			float sun_dot = max(dot(dir, normalize(LIGHT0_DIRECTION)), 0.0);
			float halo = pow(sun_dot, 6.0) * 0.24 + pow(sun_dot, 36.0) * 0.42;
			float disc = smoothstep(0.9988, 0.9995, sun_dot) * 1.45;
			col += sun_color * (halo + disc) * (1.0 - star_intensity * 0.78);
		}

		// Cosmic Twilight: 100% seamless 3D-projected Milky Way nebula + isotropic pinpoint stars!
		if (star_intensity > 0.01 || nebula_intensity > 0.01) {
			// Seamless tilted galactic plane via dot product with unit galactic normal (zero atan seam!)
			vec3 gal_normal = normalize(vec3(0.46, 0.78, -0.42));
			float gal_dist = abs(dot(dir, gal_normal) - 0.16);
			float band_mask = exp(-gal_dist * gal_dist * 14.0) * smoothstep(0.05, 0.26, elev);
			float neb_a = fbm3d(dir * 3.6 + vec3(1.2, -0.7, 2.3));
			float neb_b = fbm3d(dir * 6.8 + vec3(-1.8, 2.1, -0.9));
			vec3 neb_col = mix(vec3(0.28, 0.20, 0.72), vec3(0.22, 0.62, 0.94), neb_b);
			neb_col = mix(neb_col, vec3(0.94, 0.66, 0.88), smoothstep(0.54, 0.84, neb_a * neb_b * 1.85));
			col += neb_col * band_mask * (0.34 + 0.88 * neb_a) * nebula_intensity * 0.68;

			// Seamless isotropic 3D-voxel starfield (zero polar stretching, zero North seam!)
			vec3 sp1 = dir * 74.0;
			vec3 sc1 = floor(sp1);
			vec3 sf1 = fract(sp1) - 0.5;
			float r1 = hash31(sc1);
			if (r1 > 0.945) {
				vec3 jitter1 = vec3(hash31(sc1 + 1.3), hash31(sc1 + 2.7), hash31(sc1 + 4.1)) - 0.5;
				float d1 = length(sf1 - jitter1 * 0.45);
				float tw = 0.74 + 0.26 * sin(TIME * 2.4 + r1 * 80.0);
				float s_pt = smoothstep(0.22, 0.03, d1) * smoothstep(0.06, 0.26, elev);
				vec3 s_col = mix(vec3(0.84, 0.92, 1.0), vec3(1.0, 0.92, 0.76), fract(r1 * 43.1));
				col += s_col * s_pt * tw * star_intensity * 1.45;
			}
			vec3 sp2 = dir * 138.0;
			vec3 sc2 = floor(sp2);
			vec3 sf2 = fract(sp2) - 0.5;
			float r2 = hash31(sc2 + vec3(19.3, 7.1, 3.7));
			if (r2 > 0.962) {
				float d2 = length(sf2);
				float s_pt2 = smoothstep(0.22, 0.04, d2) * smoothstep(0.04, 0.20, elev);
				col += vec3(0.76, 0.88, 1.0) * s_pt2 * star_intensity * 0.78;
			}
		}

		// Stylized Ghibli / Sunshine Chunky Cumulus Clouds (100% seamless 3D dir-projected noise!)
		if (cloud_density > 0.01 && elev > 0.015 && elev < 0.58) {
			float drift = TIME * cloud_speed;
			// Rotate horizontal dir smoothly by drift angle so clouds drift seamlessly around 360°
			float cd = cos(drift * 0.35);
			float sd = sin(drift * 0.35);
			vec2 h_rot = vec2(dir.x * cd - dir.z * sd, dir.x * sd + dir.z * cd);
			vec3 bank_p = vec3(h_rot.x * 3.1, elev * 4.2, h_rot.y * 3.1);
			float lobe_a = fbm3d(bank_p);
			float lobe_b = fbm3d(bank_p * 2.15 + vec3(3.7, -1.2, 1.9));
			float bank_top = 0.08 + lobe_a * 0.22 + lobe_b * 0.08;
			float in_bank = smoothstep(0.025, 0.075, elev) * (1.0 - smoothstep(bank_top - 0.045, bank_top + 0.012, elev));

			// Higher drifting fair-weather cumulus puffs (seamless planar projection)
			vec2 hi_uv = dir.xz / max(elev + 0.14, 0.16) * 0.50 + vec2(drift * 1.4, -drift * 0.8);
			float hi_n = fbm3d(vec3(hi_uv.x * 1.7, 0.5, hi_uv.y * 1.7));
			float hi_cloud = smoothstep(0.56, 0.74, hi_n) * smoothstep(0.10, 0.24, elev) * (1.0 - smoothstep(0.42, 0.58, elev));

			float c_mask = clamp(max(in_bank * smoothstep(0.36, 0.62, lobe_a + lobe_b * 0.35), hi_cloud * 0.85) * cloud_density, 0.0, 0.95);
			float sun_lift = clamp((elev - 0.05) * 4.2 + lobe_b * 0.45, 0.0, 1.0);
			if (LIGHT0_ENABLED) {
				sun_lift = clamp(sun_lift + max(dot(dir, normalize(LIGHT0_DIRECTION)), 0.0) * 0.32, 0.0, 1.0);
			}
			vec3 c_col = mix(cloud_shadow_color, cloud_lit_color, smoothstep(0.24, 0.78, sun_lift));
			c_col *= mix(1.0, 0.32, clamp(star_intensity, 0.0, 1.0));
			col = mix(col, c_col, c_mask);
		}
	} else {
		float g_t = pow(clamp(-elev, 0.0, 1.0), 0.45);
		col = mix(ground_horizon_color, ground_bottom_color, g_t);
	}

	COLOR = col;
}
