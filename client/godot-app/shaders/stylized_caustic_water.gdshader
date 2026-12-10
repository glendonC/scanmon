shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// SCANMON Phase 2 - Stylized GameCube / Super Mario Sunshine Caustic Water Shader (ACES Grazing-Safe!)
// Native Godot 4.7.2 Forward Mobile (.gdshader) - zero screen-texture grabs, zero grazing whiteout, <0.25 ms GPU.
// Features:
//   1. Razor-crisp dual-layer animated Voronoi underwater caustic web lines
//   2. Scrolling dual-direction normal-ripple distortion + organic caustic-intersection sparkles
//   3. Rich saturated shallow-turquoise -> cerulean -> deep-cobalt depth absorption all the way to the horizon
//   4. Animated scalloped white shoreline / fountain-rim / jet contact foam rings
//   5. Full Reaction Graph CHARGED (electric arc) & HEATED (steam shimmer) support

uniform vec4 shallow_color : source_color = vec4(0.03, 0.66, 0.74, 0.92);
uniform vec4 mid_color : source_color = vec4(0.02, 0.38, 0.74, 0.96);
uniform vec4 deep_color : source_color = vec4(0.02, 0.16, 0.48, 0.99);
uniform vec4 sky_reflect_color : source_color = vec4(0.32, 0.64, 0.88, 1.0);
uniform vec4 caustic_color : source_color = vec4(0.46, 0.94, 0.99, 1.0);
uniform vec4 rim_foam_color : source_color = vec4(0.90, 0.96, 0.99, 1.0);

// water_mode: 0.0 = circular radial basin/puddle, 1.0 = linear shoreline strip (UV.y = 0 shore -> 1 deep), 2.0 = pie-wedge diorama bay
uniform float water_mode : hint_range(0.0, 2.0) = 0.0;
uniform float ripple_speed : hint_range(0.0, 5.0) = 1.60;
uniform float ripple_scale : hint_range(1.0, 32.0) = 14.0;
uniform float caustic_scale : hint_range(2.0, 48.0) = 14.0;
uniform float caustic_strength : hint_range(0.0, 2.0) = 1.15;
uniform float foam_width : hint_range(0.01, 0.35) = 0.09;
uniform float edge_softness : hint_range(0.005, 0.40) = 0.02;
uniform float edge_wobble : hint_range(0.0, 0.25) = 0.0;
uniform float fountain_jet_mode : hint_range(0.0, 1.0) = 0.0;
uniform float sparkle_strength : hint_range(0.0, 2.5) = 0.65;
uniform float time_override : hint_range(-1.0, 1000.0) = -1.0;

uniform float charged_intensity : hint_range(0.0, 2.0) = 0.0;
uniform vec3 electric_color : source_color = vec3(0.28, 0.92, 1.0);
uniform float heated_intensity : hint_range(0.0, 2.0) = 0.0;
uniform vec3 heat_color : source_color = vec3(1.0, 0.58, 0.24);

varying vec3 v_world_pos;

vec2 hash22(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float voronoi_caustic_edge(vec2 uv, float t) {
	vec2 n = floor(uv);
	vec2 f = fract(uv);
	float f1 = 8.0;
	float f2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash22(n + g);
			o = 0.5 + 0.42 * sin(t + 6.28318 * o);
			vec2 d = g + o - f;
			float dist = dot(d, d);
			if (dist < f1) {
				f2 = f1;
				f1 = dist;
			} else if (dist < f2) {
				f2 = dist;
			}
		}
	}
	float edge = sqrt(f2) - sqrt(f1);
	return 1.0 - smoothstep(0.010, 0.135, edge);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = (time_override >= 0.0 ? time_override : TIME) * ripple_speed;
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);

	float shape_mask = 1.0;
	float depth_t = 0.5;
	float shore_prox = 0.0;
	vec2 c_uv = v_world_pos.xz * 0.28;

	if (water_mode < 0.5) {
		float wobble = edge_wobble * (
			0.55 * sin(ang * 3.0 + 0.7)
			+ 0.30 * cos(ang * 5.0 - 1.3)
			+ 0.15 * sin(ang * 7.0 + 2.1)
		);
		float eff_r = r + wobble;
		shape_mask = 1.0 - smoothstep(1.0 - edge_softness, 1.0, eff_r);
		if (shape_mask < 0.01) {
			discard;
		}
		depth_t = clamp(1.0 - eff_r * 0.68, 0.0, 1.0);
		if (fountain_jet_mode > 0.5) {
			float mid_ring = 1.0 - abs(eff_r - 0.54) * 1.65;
			depth_t = clamp(mid_ring * 0.78 + 0.22, 0.0, 1.0);
		}
		float outer_foam = smoothstep(1.0 - foam_width, 0.985, eff_r) * (1.0 - smoothstep(0.985, 1.01, eff_r));
		float scallop = 0.65 + 0.35 * sin(ang * 16.0 + t * 2.4 + sin(ang * 5.0 - t * 1.7));
		shore_prox = outer_foam * scallop;
		c_uv = p * (caustic_scale * 0.45);
	} else if (water_mode < 1.5) {
		float shore_wave = 0.022 * sin(v_world_pos.x * 0.24 + v_world_pos.z * 0.24 + t * 2.0)
			+ 0.012 * cos(v_world_pos.x * 0.48 - v_world_pos.z * 0.48 - t * 1.6);
		float d_shore = max(0.0, UV.y + shore_wave);
		depth_t = smoothstep(0.0, 0.72, d_shore);
		float band_a = 1.0 - smoothstep(0.0, foam_width * 0.68, d_shore);
		float band_b = smoothstep(foam_width * 0.80, foam_width * 1.12, d_shore)
			* (1.0 - smoothstep(foam_width * 1.12, foam_width * 1.50, d_shore))
			* (0.55 + 0.45 * sin(UV.x * 48.0 - t * 2.8));
		shore_prox = clamp(band_a + band_b * 0.56, 0.0, 1.0);
		c_uv = v_world_pos.xz * (caustic_scale * 0.028);
	} else {
		float bay_wave = 0.028 * sin(UV.x * 20.0 + t * 2.2);
		float d_bay = clamp(UV.y + bay_wave, 0.0, 1.0);
		depth_t = smoothstep(0.04, 0.84, d_bay);
		float surf_a = 1.0 - smoothstep(0.0, foam_width * 1.12, d_bay);
		float surf_b = smoothstep(foam_width * 1.22, foam_width * 1.52, d_bay)
			* (1.0 - smoothstep(foam_width * 1.52, foam_width * 1.92, d_bay))
			* (0.6 + 0.4 * sin(UV.x * 26.0 + t * 2.2));
		shore_prox = clamp(surf_a + surf_b * 0.46, 0.0, 1.0);
		c_uv = UV * vec2(caustic_scale * 0.72, caustic_scale * 0.95);
	}

	// 1. Dual-layer counter-scrolling Voronoi underwater caustics (attenuated at grazing angles!)
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float grazing_damp = smoothstep(0.08, 0.48, ndotv);
	vec2 distort = vec2(
		sin(c_uv.y * 2.0 + t * 1.2),
		cos(c_uv.x * 1.9 - t * 1.0)
	) * 0.14;
	float c1 = voronoi_caustic_edge(c_uv + distort + vec2(t * 0.18, t * 0.12), t * 1.25);
	float c2 = voronoi_caustic_edge(c_uv * 1.58 - distort * 0.75 + vec2(-t * 0.15, t * 0.21), t * 1.55 + 2.1);
	float caustic_web = clamp(pow(c1, 1.35) * 0.72 + pow(c2, 1.55) * 0.48 + (c1 * c2) * 0.68, 0.0, 1.15);
	float caustic_vis = mix(1.0, 0.36, depth_t) * caustic_strength * mix(0.28, 1.0, grazing_damp);

	// 2. Dual-direction scrolling wave normal perturbation
	vec2 rp = (water_mode < 0.5) ? p * ripple_scale : c_uv * 2.4;
	float concentric = sin(r * ripple_scale * 2.4 - t * 3.0) * (1.0 - step(0.5, water_mode));
	vec2 grad = vec2(
		cos(rp.x * 1.45 + rp.y * 0.92 + t * 1.9) * 0.09 - sin(rp.x * 0.96 - rp.y * 1.54 - t * 2.1) * 0.07,
		cos(rp.x * 1.45 + rp.y * 0.92 + t * 1.9) * 0.06 + sin(rp.x * 0.96 - rp.y * 1.54 - t * 2.1) * 0.09
	);
	if (water_mode < 0.5) {
		vec2 rdir = r > 0.001 ? (p / r) : vec2(1.0, 0.0);
		grad += rdir * cos(r * ripple_scale * 2.4 - t * 3.0) * mix(0.06, 0.12, fountain_jet_mode);
	}
	vec3 n_pert = normalize(vec3(-grad.x, -grad.y, 1.0));
	NORMAL_MAP = n_pert * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(0.28, 0.42, fountain_jet_mode) * mix(0.35, 1.0, grazing_damp);

	// 3. Rich GameCube/Sunshine turquoise -> cerulean -> deep-cobalt absorption (ZERO ACES grazing whiteout!)
	vec3 water_col = mix(shallow_color.rgb, mid_color.rgb, smoothstep(0.0, 0.48, depth_t));
	water_col = mix(water_col, deep_color.rgb, smoothstep(0.42, 1.0, depth_t));

	float fresnel = pow(1.0 - ndotv, 3.6);
	water_col = mix(water_col, caustic_color.rgb, clamp(caustic_web * caustic_vis * 0.54, 0.0, 0.72));
	water_col = mix(water_col, sky_reflect_color.rgb, clamp(0.03 + fresnel * 0.18, 0.0, 0.22));

	// Organic caustic-intersection sparkles (attenuated at grazing angles)
	float sparkle = pow(clamp(c1 * c2 * 1.40, 0.0, 1.0), 2.8) * sparkle_strength * grazing_damp * (0.45 + 0.55 * (1.0 - depth_t));

	// 4. Crisp white shoreline / fountain-rim / central fountain-jet splash collar
	float jet_foam = 0.0;
	if (water_mode < 0.5 && fountain_jet_mode > 0.5) {
		float center_ring = smoothstep(0.28, 0.10, r) * (0.64 + 0.36 * sin(r * 28.0 - t * 5.0));
		float ripple_ring = smoothstep(0.54, 0.45, r) * smoothstep(0.32, 0.42, r) * 0.22 * (0.5 + 0.5 * concentric);
		jet_foam = center_ring + ripple_ring;
	}
	float foam_mask = clamp(shore_prox * 0.88 + jet_foam, 0.0, 0.92);
	water_col = mix(water_col, rim_foam_color.rgb, foam_mask);

	// Calibrated luminous caustic + sparkle emission (strictly bounded against ACES whiteout!)
	vec3 emit_col = caustic_color.rgb * caustic_web * caustic_vis * 0.08 + vec3(0.88, 0.97, 1.0) * sparkle * 0.20;
	if (charged_intensity > 0.001) {
		float bolt_wave = pow(0.5 + 0.5 * sin(r * 22.0 - t * 7.5 + sin(ang * 6.0 + t * 3.0) * 1.8), 4.0);
		float arc_ring = smoothstep(0.55, 0.95, bolt_wave) + shore_prox * 0.85;
		emit_col += electric_color * charged_intensity * (0.30 + 0.95 * arc_ring);
		water_col = mix(water_col, electric_color, clamp(charged_intensity * 0.35, 0.0, 0.52));
	}
	if (heated_intensity > 0.001) {
		float steam_shimmer = 0.5 + 0.5 * sin(p.x * 14.0 + t * 4.5) * cos(p.y * 14.0 - t * 4.0);
		emit_col += heat_color * heated_intensity * (0.24 + 0.45 * steam_shimmer);
	}

	ALBEDO = water_col;
	METALLIC = 0.0;
	ROUGHNESS = mix(0.26, 0.44, foam_mask);
	SPECULAR = 0.36;
	EMISSION = emit_col;
	float base_a = mix(shallow_color.a, deep_color.a, depth_t);
	ALPHA = clamp(mix(base_a, 0.98, fresnel * 0.20 + foam_mask * 0.42), 0.0, 0.99) * shape_mask;
}
