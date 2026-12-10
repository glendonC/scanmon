shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

// The square motes of the reveal stage (scan flow). One small square per instance, always facing
// the camera, placed by this shader alone from the instance's seed and the reveal's time cursor:
// nothing is simulated, so any moment of the reveal can be held, skipped to or captured.
//   before the impact  the squares spiral in toward the creature (neutral, then the rarity colour)
//   at the impact      they burst outward in the creature's own colours and fall
//   afterwards         a few of them drift slowly around it
//   for a new species  they also rain down from above for a while
// INSTANCE_CUSTOM.x is the seed (0..1), .y picks one of the four palette colours.

uniform float u_t = 0.0;
uniform float u_impact_t = 99.0;
// Where the gathering spiral already was when the reveal began: the waiting stage turns it on
// its own clock, and the reveal carries on from there.
uniform float u_clock = 0.0;
// 1 while no reveal is on the stage (the squares only drift), 0 once the stage is awake.
uniform float u_idle : hint_range(0.0, 1.0) = 0.0;
uniform float u_gather : hint_range(0.0, 1.0) = 0.0;
uniform float u_pull : hint_range(0.2, 4.0) = 1.0;
uniform float u_rain : hint_range(0.0, 1.0) = 0.0;
uniform float u_drift : hint_range(0.0, 1.0) = 0.0;
uniform float u_burst_speed : hint_range(0.5, 12.0) = 4.0;
uniform float u_reach : hint_range(0.5, 6.0) = 2.8;
uniform float u_height : hint_range(0.2, 4.0) = 1.2;
uniform float u_origin_y = 0.0;
uniform float u_size : hint_range(0.005, 0.2) = 0.045;
uniform float u_gain : hint_range(0.0, 4.0) = 1.0;
uniform float u_tier_k : hint_range(0.0, 1.0) = 0.0;
uniform vec3 u_neutral : source_color = vec3(0.79, 0.81, 0.84);
uniform vec3 u_tier : source_color = vec3(0.58, 0.64, 0.72);
uniform vec3 u_col_a : source_color = vec3(0.9, 0.9, 0.9);
uniform vec3 u_col_b : source_color = vec3(0.9, 0.9, 0.9);
uniform vec3 u_col_c : source_color = vec3(0.9, 0.9, 0.9);
uniform vec3 u_col_d : source_color = vec3(0.9, 0.9, 0.9);

varying vec4 v_tint;

float hash(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	float s = INSTANCE_CUSTOM.x;
	float h1 = hash(s * 91.7 + 1.3);
	float h2 = hash(s * 47.3 + 7.1);
	float h3 = hash(s * 13.9 + 3.7);
	float h4 = hash(s * 71.1 + 9.9);
	vec3 base = vec3(0.0, u_origin_y, 0.0);
	float dt = u_t - u_impact_t;

	// Gathering: a spiral that tightens and climbs, over and over, until the impact.
	float loop = fract((u_t * u_pull + u_clock) * (0.28 + h1 * 0.30) + s * 7.0);
	float g_r = mix(u_reach * (0.75 + h2 * 0.5), 0.10, loop * loop);
	float g_a = s * 6.2831 * 3.0 + loop * (2.2 + h3 * 2.0);
	vec3 gather_pos = base + vec3(cos(g_a) * g_r, mix(0.05 + h4 * 0.5, u_height * (0.35 + h3 * 0.6), loop), sin(g_a) * g_r);
	float gather_a = sin(loop * 3.1416) * u_gather * step(dt, 0.0);
	float gather_size = mix(1.25, 0.45, loop);

	// The burst: out from the creature's middle, slowed by the air, pulled down.
	float bt = max(dt, 0.0);
	float az = s * 6.2831 * 5.0 + h2 * 3.0;
	// Directions are spread evenly over the sphere from a little under level to straight up, and
	// each square starts at its own distance, already moving: the burst is wide from its first
	// frame instead of a bright clump over the creature.
	float el = asin(mix(-0.22, 0.97, h1));
	vec3 dir = normalize(vec3(cos(az) * cos(el), sin(el), sin(az) * cos(el)));
	float speed = u_burst_speed * (0.35 + h3 * 0.95);
	float travel = speed * (1.0 - exp(-3.2 * (bt + 0.06))) / 3.2;
	vec3 burst_pos = base + vec3(0.0, u_height * 0.5, 0.0) + dir * (u_height * (0.30 + 0.80 * h4) + travel) - vec3(0.0, 0.55 * bt * bt, 0.0);
	burst_pos.y = max(burst_pos.y, u_origin_y + 0.02);
	// Nothing flies while the picture holds at the impact: the burst starts as the hold lets go.
	float burst_a = smoothstep(0.0, 0.07, dt) * exp(-1.9 * bt) * (1.0 - u_rain * 0.5);
	float burst_size = mix(1.25, 0.55, clamp(bt * 1.2, 0.0, 1.0));

	// Drifting: a slow rise around the creature that never ends and never repeats in step.
	float d_loop = fract(TIME * (0.035 + h1 * 0.04) + s * 3.0);
	float d_r = u_reach * (0.30 + h2 * 0.75);
	float d_a = s * 6.2831 * 2.0 + TIME * (0.05 + h3 * 0.08);
	vec3 drift_pos = base + vec3(cos(d_a) * d_r, d_loop * u_height * 2.2, sin(d_a) * d_r);
	float drift_a = sin(d_loop * 3.1416) * u_drift * step(h4, 0.34) * max(smoothstep(0.9, 1.9, bt), u_idle);

	// Rain for a new species: straight down, slowly turning.
	float r_loop = fract(TIME * (0.16 + h1 * 0.12) + s * 5.0);
	float r_r = u_reach * (0.15 + h2 * 0.95);
	float r_a = s * 6.2831 * 4.0;
	vec3 rain_pos = base + vec3(cos(r_a) * r_r, mix(u_height * 2.6, 0.02, r_loop), sin(r_a) * r_r);
	float rain_a = smoothstep(0.0, 0.12, r_loop) * (1.0 - smoothstep(0.82, 1.0, r_loop)) * u_rain;

	// One place and one strength: the strongest of the four wins the square.
	vec3 pos = gather_pos;
	float alpha = gather_a;
	float size = gather_size;
	if (burst_a > alpha) { pos = burst_pos; alpha = burst_a; size = burst_size; }
	if (drift_a > alpha) { pos = drift_pos; alpha = drift_a; size = 0.8; }
	if (rain_a > alpha) { pos = rain_pos; alpha = rain_a; size = 0.9 + h3 * 0.5; }

	// Colour: neutral, then the rarity colour, then the creature's own colours after the impact.
	float pick = INSTANCE_CUSTOM.y;
	vec3 own = pick < 0.25 ? u_col_a : (pick < 0.5 ? u_col_b : (pick < 0.75 ? u_col_c : u_col_d));
	vec3 before = mix(u_neutral, u_tier, u_tier_k);
	vec3 after = mix(own, u_tier, step(0.8, h4) * 0.8);
	vec3 col = mix(before, after, max(step(0.0, dt), u_rain));
	v_tint = vec4(col, alpha);

	// A square that turns as it flies, facing the camera.
	float spin = s * 6.2831 + u_t * (1.2 + h2 * 2.4) + TIME * 0.2;
	vec2 corner = vec2(VERTEX.x * cos(spin) - VERTEX.y * sin(spin), VERTEX.x * sin(spin) + VERTEX.y * cos(spin));
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = pos + (right * corner.x + up * corner.y) * u_size * size * (0.6 + h4 * 0.9);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 q = abs(UV - 0.5) * 2.0;
	float edge = 1.0 - smoothstep(0.70, 1.0, max(q.x, q.y));
	ALBEDO = v_tint.rgb * u_gain * (0.75 + 0.5 * edge);
	ALPHA = clamp(v_tint.a * edge, 0.0, 1.0);
}
