shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// The wall of light behind a scanned creature (scan flow, reveal stage). A large quad that rides
// with the camera, drawn in screen space: a deep vertical gradient, a halo behind the creature,
// the column of light that tells its rarity before it is seen, slow rays for the rarest tiers, and
// the flash of the impact. Every value is set from the reveal's time cursor.

uniform vec3 u_top : source_color = vec3(0.012, 0.016, 0.024);
uniform vec3 u_bottom : source_color = vec3(0.045, 0.055, 0.075);
uniform vec3 u_tint : source_color = vec3(0.79, 0.81, 0.84);
uniform vec3 u_beam_color : source_color = vec3(0.79, 0.81, 0.84);
uniform vec3 u_flash_color : source_color = vec3(0.95, 0.94, 0.91);
uniform vec3 u_ray_color : source_color = vec3(0.79, 0.81, 0.84);
uniform vec2 u_center = vec2(0.5, 0.5);
uniform float u_aspect = 1.6;
uniform float u_horizon = 0.62;
uniform float u_halo : hint_range(0.0, 2.0) = 0.0;
uniform float u_halo_size : hint_range(0.05, 1.5) = 0.42;
uniform float u_beam : hint_range(0.0, 3.0) = 0.0;
uniform float u_beam_width : hint_range(0.005, 0.6) = 0.08;
uniform float u_rays : hint_range(0.0, 1.0) = 0.0;
uniform float u_flash : hint_range(0.0, 2.0) = 0.0;
uniform float u_wash : hint_range(0.0, 1.0) = 0.0;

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

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 p = vec2((uv.x - u_center.x) * u_aspect, uv.y - u_center.y);
	float r = length(p);

	// The room: darker above, a lift of light where the floor meets the wall, dark again below.
	float above = smoothstep(u_horizon + 0.02, 0.0, uv.y);
	float band = exp(-pow((uv.y - u_horizon) / 0.16, 2.0));
	vec3 col = mix(u_bottom, u_top, above);
	col += u_bottom * band * 0.55;
	col = mix(col, col + u_tint * 0.10, u_wash * band);

	// The halo behind the creature.
	float halo = exp(-(r * r) / (u_halo_size * u_halo_size));
	col += u_tint * halo * u_halo * 0.55;
	col += u_tint * exp(-(r * r) / (u_halo_size * u_halo_size * 6.0)) * u_halo * 0.10;

	// The column of light, with slow streaks inside it.
	float bx = abs(p.x) / u_beam_width;
	float column = exp(-bx * bx) + 0.22 * exp(-bx * bx * 0.08);
	float streak = 0.78 + 0.22 * soft_noise(p.x * 30.0 + TIME * 0.4) * soft_noise(uv.y * 7.0 - TIME * 1.1);
	float lift = smoothstep(u_horizon + 0.10, u_horizon - 0.25, uv.y);
	col += u_beam_color * column * streak * u_beam * mix(0.35, 1.0, lift);

	// Slow rays behind the rarest creatures.
	float ang = atan(p.y, p.x);
	float rays = soft_noise(ang * 5.0 + TIME * 0.10) * soft_noise(ang * 11.0 - TIME * 0.07);
	rays = smoothstep(0.18, 0.75, rays) * smoothstep(0.02, 0.35, r) * exp(-r * 1.4);
	col += u_ray_color * rays * u_rays * 0.9;

	// The impact: a burst of light from where the creature stands.
	float burst = exp(-r * r / 0.07) + 0.30 * exp(-r * 3.0);
	col += u_flash_color * burst * u_flash;

	// A soft frame so the eye stays on the creature.
	vec2 q = uv - 0.5;
	col *= 1.0 - 0.55 * smoothstep(0.35, 0.95, length(q * vec2(1.0, 1.25)) * 1.25);

	ALBEDO = col;
}
