shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// The column of light a scanned creature stands in before it is seen (scan flow, reveal stage).
// An open cylinder around the creature: brightest through its middle, fading toward its top,
// with streaks that climb it. Its colour is neutral first and takes the rarity colour late.

uniform vec3 u_color : source_color = vec3(0.79, 0.81, 0.84);
uniform float u_gain : hint_range(0.0, 4.0) = 0.0;
uniform float u_climb : hint_range(0.0, 6.0) = 1.2;

varying float v_h;
varying float v_turn;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float soft_noise(float x) {
	float i = floor(x);
	float f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(hash11(i), hash11(i + 1.0), f);
}

void vertex() {
	// The mesh is one unit tall around its middle: 0 at the floor, 1 at the top.
	v_h = VERTEX.y + 0.5;
	v_turn = atan(VERTEX.z, VERTEX.x) / 6.2831853 + 0.5;
}

void fragment() {
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float body = pow(ndv, 1.6);
	float foot = smoothstep(0.0, 0.03, v_h);
	float top = 1.0 - smoothstep(0.18, 0.95, v_h);
	// Soft threads of light that climb the column, never hard bars.
	float thread = soft_noise(v_turn * 36.0);
	float climb = soft_noise(v_h * 5.0 - TIME * u_climb * 0.8 + thread * 4.0);
	float streak = smoothstep(0.45, 0.95, thread) * smoothstep(0.30, 0.85, climb);
	float shade = body * (0.36 + streak * 0.7) * foot * top;
	ALBEDO = u_color * shade * u_gain;
	ALPHA = clamp(shade * u_gain, 0.0, 1.0);
}
