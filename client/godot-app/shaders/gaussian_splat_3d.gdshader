shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Mobile-Safe GPU-Instanced 3D Gaussian Splatting Shader ()
// Renders 8,000-24,000 oriented 3D Gaussian ellipsoids via view-aligned MultiMesh quads:
//   - MODEL_MATRIX basis encodes oriented 3D ellipsoid scale + rotation
//   - COLOR encodes base Gaussian RGBA opacity
//   - INSTANCE_CUSTOM.rgb encodes view-dependent SH-lite directional rim/specular tint
//   - Fragment evaluates true Gaussian radial falloff exp(-dot(uv, uv) * 4.0)
//   - Supports live portal dissolve & chromatic dispersion during walk-through warps!

uniform float u_splat_scale_mult : hint_range(0.3, 3.0) = 0.68;
uniform float u_opacity_mult : hint_range(0.0, 2.0) = 0.88;
uniform float u_dissolve_progress : hint_range(0.0, 1.0) = 0.0;
uniform float u_time = 0.0;
uniform bool u_portal_clip_enabled = false;
uniform vec3 u_portal_center_world = vec3(0.0);
uniform float u_portal_radius = 1.48;

varying vec2 v_gauss_uv;
varying vec4 v_splat_color;
varying vec3 v_sh_tint;
varying float v_dissolve_chroma;
varying vec3 v_world_pos;

void vertex() {
	// Unit quad corners in [-1, 1] x [-1, 1] encoded in UV * 2 - 1
	vec2 corner = (UV - vec2(0.5)) * 2.0;
	v_gauss_uv = corner;

	// Extract world-space splat center & 3D ellipsoid axes from MODEL_MATRIX
	vec3 center_w = MODEL_MATRIX[3].xyz;
	vec3 axis_x = MODEL_MATRIX[0].xyz;
	vec3 axis_y = MODEL_MATRIX[1].xyz;
	vec3 axis_z = MODEL_MATRIX[2].xyz;

	// Chromatic Gaussian-dissolve swirl when player walks through a 3D portal!
	float d_prog = clamp(u_dissolve_progress, 0.0, 1.0);
	v_dissolve_chroma = d_prog;
	if (d_prog > 0.001) {
		float seed_h = fract(sin(dot(center_w.xz, vec2(12.9898, 78.233))) * 43758.5453);
		float swirl_a = d_prog * 5.2 + seed_h * 6.28318;
		float rad_push = d_prog * (0.45 + seed_h * 1.45);
		center_w += vec3(cos(swirl_a) * rad_push, sin(swirl_a * 1.3) * d_prog * 0.65, sin(swirl_a) * rad_push);
	}

	// Project 3D ellipsoid extent onto view-aligned billboard right/up axes
	vec3 cam_right = normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 cam_up = normalize(INV_VIEW_MATRIX[1].xyz);
	vec3 cam_fwd = normalize(-INV_VIEW_MATRIX[2].xyz);

	// Effective projected semi-axes along camera right & camera up (covariant projection)
	float rx = length(vec3(dot(axis_x, cam_right), dot(axis_y, cam_right), dot(axis_z, cam_right)));
	float ry = length(vec3(dot(axis_x, cam_up), dot(axis_y, cam_up), dot(axis_z, cam_up)));
	float size_boost = u_splat_scale_mult * (1.0 + d_prog * 0.55);
	rx = clamp(rx * size_boost, 0.012, 1.65);
	ry = clamp(ry * size_boost, 0.012, 1.65);

	// 2D ellipse tilt angle derived from dominant ellipsoid axis projected into screen plane
	vec2 dom_proj = vec2(dot(axis_x, cam_right), dot(axis_x, cam_up));
	float tilt = (length(dom_proj) > 0.0001) ? atan(dom_proj.y, dom_proj.x) : 0.0;
	float ct = cos(tilt);
	float st = sin(tilt);
	vec2 local_p = vec2(corner.x * rx, corner.y * ry);
	vec2 rot_p = vec2(local_p.x * ct - local_p.y * st, local_p.x * st + local_p.y * ct);

	vec3 world_v = center_w + cam_right * rot_p.x + cam_up * rot_p.y;
	v_world_pos = world_v;

	// SH-lite view-dependent iridescence / atmospheric glint (restrained to prevent ACES whiteout)
	vec3 view_dir = normalize(INV_VIEW_MATRIX[3].xyz - center_w);
	float rim = pow(clamp(1.0 - abs(dot(view_dir, normalize(axis_y + vec3(0.0001)))), 0.0, 1.0), 1.8);
	v_sh_tint = INSTANCE_CUSTOM.rgb * (0.08 + 0.16 * rim);
	v_splat_color = COLOR;

	// Output final clip-space position directly from world-space billboard quad
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world_v, 1.0);
}

void fragment() {
	if (u_portal_clip_enabled) {
		float dist_c = length(v_world_pos.xy - u_portal_center_world.xy);
		if (dist_c > u_portal_radius) {
			discard;
		}
	}

	// True 2D Gaussian radial kernel exp(-r^2 * 4.0)
	float r2 = dot(v_gauss_uv, v_gauss_uv);
	if (r2 > 1.0) {
		discard;
	}
	float gauss = exp(-r2 * 4.5);
	float fade_dissolve = 1.0 - smoothstep(0.55, 1.0, v_dissolve_chroma);
	float alpha = clamp(v_splat_color.a * gauss * u_opacity_mult * fade_dissolve, 0.0, 0.90);
	if (alpha < 0.018) {
		discard;
	}

	vec3 col = clamp(v_splat_color.rgb * 0.86 + v_sh_tint * (0.22 * gauss), vec3(0.0), vec3(0.95));
	if (v_dissolve_chroma > 0.02) {
		vec3 prism = vec3(
			0.5 + 0.5 * sin(u_time * 8.0 + v_gauss_uv.x * 4.0),
			0.5 + 0.5 * sin(u_time * 8.0 + 2.09 + v_gauss_uv.y * 4.0),
			0.5 + 0.5 * sin(u_time * 8.0 + 4.18)
		);
		col = mix(col, prism * 1.45, v_dissolve_chroma * 0.65);
	}

	ALBEDO = col;
	ALPHA = alpha;
}
