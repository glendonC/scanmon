shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// The floor a scanned creature is revealed on (scan flow, reveal stage). A dark plate that fades
// into the room, a square grid, a pool of light under the creature, the square marks that tell
// its rarity (one more square per tier, lit one after another), and the square wave that leaves
// it at the impact. Squares, not circles: the game's own shape. Every value is set from the
// reveal's time cursor.

uniform vec3 u_floor : source_color = vec3(0.030, 0.038, 0.052);
uniform vec3 u_line : source_color = vec3(0.79, 0.81, 0.84);
uniform vec3 u_tint : source_color = vec3(0.79, 0.81, 0.84);
uniform vec3 u_mark_color : source_color = vec3(0.79, 0.81, 0.84);
uniform vec3 u_shock_color : source_color = vec3(0.95, 0.94, 0.91);
uniform float u_extent : hint_range(1.0, 20.0) = 9.0;
uniform float u_grid : hint_range(0.0, 1.0) = 0.25;
uniform float u_pool : hint_range(0.0, 3.0) = 0.3;
uniform float u_pool_size : hint_range(0.2, 6.0) = 1.2;
uniform float u_mark_first : hint_range(0.2, 6.0) = 0.9;
uniform float u_mark_gap : hint_range(0.05, 2.0) = 0.32;
uniform float u_marks : hint_range(0.0, 5.0) = 0.0;
uniform float u_mark_gain : hint_range(0.0, 4.0) = 1.0;
uniform float u_shock = -1.0;
uniform float u_shock_reach : hint_range(1.0, 12.0) = 6.0;
uniform float u_shock2 = -1.0;
// The tell, before anything is known: a ring that runs in along the grid, 0 at the edge to 1
// at the middle. Under 0 is off. It is drawn in the grid's own neutral colour.
uniform float u_pulse = -1.0;
uniform float u_pulse_reach : hint_range(0.5, 12.0) = 3.2;

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float square_line(float d, float at, float half_w) {
	return 1.0 - smoothstep(half_w * 0.5, half_w, abs(d - at));
}

float wave(float d, float k, float reach) {
	// A band that travels outward and thins as it goes: k runs 0 to 1, under 0 is off.
	float on = step(0.0, k) * step(k, 1.0);
	float at = k * reach;
	float w = mix(0.08, 0.26, k);
	float band = exp(-pow((d - at) / w, 2.0));
	float tail = smoothstep(at - 1.2, at, d) * step(d, at) * 0.14;
	return (band + tail) * (1.0 - k) * (1.0 - k) * on;
}

void fragment() {
	vec2 p = v_world.xz;
	float r = length(p);
	float d = max(abs(p.x), abs(p.y));
	float fade = 1.0 - smoothstep(u_extent * 0.35, u_extent, r);

	vec3 col = u_floor;
	float a = 0.92 * fade;

	// Grid of half metre squares, fine lines, stronger near the creature.
	vec2 fw = fwidth(p * 2.0);
	vec2 g = abs(fract(p * 2.0 + 0.5) - 0.5) / fw;
	float grid = (1.0 - clamp(min(g.x, g.y), 0.0, 1.0)) * exp(-r * 0.42);
	// Far away the lines are thinner than a pixel: let them go instead of shimmering.
	grid *= 1.0 - smoothstep(0.10, 0.45, max(fw.x, fw.y));
	col += u_line * grid * u_grid * 0.5;
	float pulse_on = step(0.0, u_pulse) * step(u_pulse, 1.0);
	float pulse_at = (1.0 - u_pulse) * u_pulse_reach;
	float pulse = exp(-pow((d - pulse_at) / 0.34, 2.0)) * sin(u_pulse * 3.1416) * pulse_on;
	col += u_line * (grid * 2.1 + 0.045) * pulse;

	// The pool of light the creature stands in.
	float pool = exp(-(r * r) / (u_pool_size * u_pool_size));
	col += u_tint * pool * u_pool * 0.42;

	// Rarity marks: square outlines, lit from the inside out.
	float marks = 0.0;
	float px = fwidth(d);
	for (int i = 0; i < 5; i++) {
		float lit = clamp(u_marks - float(i), 0.0, 1.0);
		float at = u_mark_first + float(i) * u_mark_gap;
		float edge = square_line(d, at, max(0.018, px * 1.5));
		float glow = exp(-pow((d - at) / 0.11, 2.0)) * 0.35;
		marks += (edge + glow) * lit;
	}
	// The marks keep the rarity colour whatever light they lie in.
	col = mix(col, u_mark_color * u_mark_gain, clamp(marks, 0.0, 1.0));

	// The wave of the impact, and a second one for a new species.
	float shock = wave(d, u_shock, u_shock_reach) + wave(d, u_shock2, u_shock_reach * 1.25) * 0.8;
	col += u_shock_color * shock * 1.15;

	ALBEDO = col;
	ALPHA = clamp(a + (marks * u_mark_gain + shock) * fade, 0.0, 1.0) * step(0.001, fade);
}
