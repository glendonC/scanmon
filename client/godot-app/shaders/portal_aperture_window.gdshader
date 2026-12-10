shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, unshaded;

// Leica-Aperture Live Head-Tracked 3D Gaussian Splat Portal Window Shader ()
// Displays the live SubViewport 3D Gaussian Splat diorama of the destination city
// with optical aperture vignette, subtle chromatic edge dispersion, Fresnel glass rim,
// and dramatic radial chromatic Gaussian-dissolve on walk-through warp!

uniform sampler2D u_portal_tex : source_color, filter_linear;
uniform vec3 u_accent_color = vec3(0.28, 0.88, 1.0);
uniform float u_time = 0.0;
uniform float u_dissolve_progress : hint_range(0.0, 1.0) = 0.0;
uniform vec2 u_parallax_uv_shift = vec2(0.0);

void fragment() {
	vec2 centered = (UV - vec2(0.5)) * 2.0;
	float r = length(centered);
	if (r > 1.0) {
		discard;
	}

	// Subtle optical lens pincushion + chromatic dispersion near the Leica aperture rim
	float edge_t = smoothstep(0.62, 1.0, r);
	float disp = (0.008 * edge_t) + (0.032 * u_dissolve_progress);
	vec2 dir = (r > 0.001) ? (centered / r) : vec2(0.0);
	vec2 base_uv = clamp(UV + u_parallax_uv_shift * 0.04, vec2(0.01), vec2(0.99));

	// Swirl UV gently during walk-through chromatic Gaussian-dissolve
	if (u_dissolve_progress > 0.005) {
		float ang = u_dissolve_progress * 3.8 * (1.0 - r * 0.45);
		float ca = cos(ang);
		float sa = sin(ang);
		vec2 d_c = base_uv - vec2(0.5);
		base_uv = vec2(0.5) + vec2(d_c.x * ca - d_c.y * sa, d_c.x * sa + d_c.y * ca);
	}

	float col_r = texture(u_portal_tex, clamp(base_uv + dir * disp, vec2(0.005), vec2(0.995))).r;
	float col_g = texture(u_portal_tex, clamp(base_uv, vec2(0.005), vec2(0.995))).g;
	float col_b = texture(u_portal_tex, clamp(base_uv - dir * disp, vec2(0.005), vec2(0.995))).b;
	vec3 portal_rgb = vec3(col_r, col_g, col_b);

	// Crisp Leica inner optical ring shimmer + pulse wave
	float rim_glow = smoothstep(0.88, 0.99, r);
	float pulse = 0.80 + 0.20 * sin(u_time * 3.2 - r * 8.0);
	vec3 col = portal_rgb * 0.92 + u_accent_color * (rim_glow * 0.58 * pulse);

	// Bright chromatic flash at peak dissolve transition
	if (u_dissolve_progress > 0.01) {
		float flash = sin(u_dissolve_progress * 3.14159);
		col = mix(col, u_accent_color * 1.65 + vec3(0.45), flash * 0.65);
	}

	ALBEDO = col;
	ALPHA = 1.0 - smoothstep(0.975, 1.0, r);
}
