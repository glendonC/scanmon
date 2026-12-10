shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded;

// The shell a scanned creature wears until it is revealed (scan flow, emergence screen).
// Laid over the creature's own materials as `material_overlay`, so nothing of the creature is changed.
// Above the reveal line the creature is a dark shape with a lit edge; the line travels from the feet
// to the head and leaves the real creature below it. A second, thinner line can pass over the revealed
// creature when a new species is registered.

uniform vec3 u_body_color : source_color = vec3(0.02, 0.027, 0.039);
uniform vec3 u_rim_color : source_color = vec3(0.79, 0.81, 0.84);
uniform float u_rim_gain : hint_range(0.0, 2.0) = 1.0;
uniform float u_reveal : hint_range(0.0, 1.0) = 0.0;
uniform float u_origin_y = 0.0;
uniform float u_height_m : hint_range(0.25, 3.0) = 1.2;
uniform float u_sweep = -1.0;

varying float v_rel_y;

void vertex() {
	v_rel_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y - u_origin_y;
}

void fragment() {
	float h_m = max(u_height_m, 0.25);
	float line_y = mix(-0.10, h_m + 0.10, u_reveal);
	float dy = v_rel_y - line_y;
	float shell = smoothstep(-0.006, 0.006, dy);
	float line_on = step(0.002, u_reveal) * step(u_reveal, 0.998);
	float band = exp(-(dy * dy) / (0.020 * 0.020)) * line_on;

	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = clamp(pow(1.0 - ndotv, 2.8) * u_rim_gain, 0.0, 1.0);
	vec3 shell_col = mix(u_body_color, u_rim_color, rim);
	vec3 line_col = u_rim_color * 1.5 + vec3(0.30);

	float sweep_y = mix(-0.06, h_m + 0.06, clamp(u_sweep, 0.0, 1.0));
	float ds = v_rel_y - sweep_y;
	float sweep = exp(-(ds * ds) / (0.014 * 0.014)) * step(0.0, u_sweep) * step(u_sweep, 1.0);

	vec3 col = mix(shell_col, line_col, clamp(band, 0.0, 1.0));
	float a = max(shell, band);
	col = mix(col, vec3(1.0), sweep * (1.0 - shell));
	a = max(a, sweep * 0.92);

	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
