shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

// Direction A Mobile-Safe Reflective Water Shader (Conductive Wet Puddles & Washington Sq Fountain)
// Zero custom light(), zero triplanar, zero screen-texture grabs - safe for 60 FPS iOS Mobile & Metal 4.

uniform vec4 water_color : source_color = vec4(0.14, 0.34, 0.44, 0.84);
uniform vec4 deep_color : source_color = vec4(0.08, 0.21, 0.30, 0.90);
uniform vec4 sky_reflect_color : source_color = vec4(0.68, 0.82, 0.94, 1.0);
uniform vec4 rim_foam_color : source_color = vec4(0.86, 0.92, 0.96, 1.0);

uniform float ripple_speed : hint_range(0.0, 6.0) = 1.85;
uniform float ripple_scale : hint_range(1.0, 28.0) = 11.0;
uniform float edge_softness : hint_range(0.01, 0.45) = 0.16;
uniform float edge_wobble : hint_range(0.0, 0.25) = 0.10;
uniform float fountain_jet_mode : hint_range(0.0, 1.0) = 0.0;

uniform float charged_intensity : hint_range(0.0, 2.0) = 0.0;
uniform vec3 electric_color : source_color = vec3(0.28, 0.90, 1.0);
uniform float heated_intensity : hint_range(0.0, 2.0) = 0.0;
uniform vec3 heat_color : source_color = vec3(1.0, 0.56, 0.24);

void fragment() {
	// Centered radial coordinates in [-1, 1]
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);

	// Organic wavy perimeter for puddles; crisp circle when edge_wobble == 0 (fountain basin)
	float wobble = edge_wobble * (
		0.55 * sin(ang * 3.0 + 0.7)
		+ 0.30 * cos(ang * 5.0 - 1.3)
		+ 0.15 * sin(ang * 7.0 + 2.1)
	);
	float effective_r = r + wobble;
	float shape_mask = 1.0 - smoothstep(1.0 - edge_softness, 1.0, effective_r);
	if (shape_mask < 0.01) {
		discard;
	}

	float t = TIME * ripple_speed;

	// Layered concentric + cross-wave analytical ripples
	float concentric = sin(r * ripple_scale * 2.4 - t * 3.2);
	float wave_a = sin(p.x * ripple_scale * 1.3 + p.y * ripple_scale * 0.9 + t * 1.4);
	float wave_b = cos(p.x * ripple_scale * 0.8 - p.y * ripple_scale * 1.5 - t * 1.7);
	float ripple_h = mix(0.45 * concentric + 0.55 * (wave_a * 0.5 + wave_b * 0.5),
		0.72 * concentric + 0.28 * (wave_a * 0.5 + wave_b * 0.5),
		fountain_jet_mode);

	// Analytical tangent-space normal perturbation (mobile-cheap)
	vec2 radial_dir = r > 0.001 ? (p / r) : vec2(1.0, 0.0);
	float d_conc = cos(r * ripple_scale * 2.4 - t * 3.2) * 0.14;
	float d_wx = cos(p.x * ripple_scale * 1.3 + p.y * ripple_scale * 0.9 + t * 1.4) * 0.07;
	float d_wy = -sin(p.x * ripple_scale * 0.8 - p.y * ripple_scale * 1.5 - t * 1.7) * 0.07;
	vec3 n_pert = normalize(vec3(
		-(radial_dir.x * d_conc + d_wx),
		-(radial_dir.y * d_conc + d_wy),
		1.0
	));
	NORMAL_MAP = n_pert * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(0.42, 0.65, fountain_jet_mode);

	// Fresnel sky reflection for realistic sunlit sheen
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.8);

	// Base water depth gradient + sky reflection + shimmer caustic highlights
	vec3 base_col = mix(deep_color.rgb, water_color.rgb, clamp(r * 0.85 + 0.15, 0.0, 1.0));
	float caustic = smoothstep(0.38, 0.92, ripple_h * 0.5 + 0.5);
	base_col += sky_reflect_color.rgb * caustic * 0.12;
	vec3 col = mix(base_col, sky_reflect_color.rgb, clamp(0.18 + fresnel * 0.68, 0.0, 0.88));

	// Meniscus rim / fountain central jet splash foam
	float rim_band = smoothstep(0.80, 0.96, effective_r) * (1.0 - smoothstep(0.96, 1.0, effective_r));
	float jet_foam = fountain_jet_mode * (
		smoothstep(0.32, 0.08, r) * (0.65 + 0.35 * sin(r * 26.0 - t * 5.0))
		+ smoothstep(0.55, 0.42, r) * smoothstep(0.28, 0.40, r) * 0.25 * (0.5 + 0.5 * concentric)
	);
	float foam_mask = clamp(rim_band * mix(0.35, 0.55, fountain_jet_mode) + jet_foam, 0.0, 0.92);
	col = mix(col, rim_foam_color.rgb, foam_mask);

	// Interactive Reaction Graph states: CHARGED electric veins & HEATED steam shimmer
	vec3 emit_col = vec3(0.0);
	if (charged_intensity > 0.001) {
		float bolt_wave = pow(0.5 + 0.5 * sin(r * 22.0 - TIME * 12.0 + sin(ang * 6.0 + TIME * 4.0) * 1.8), 4.0);
		float arc_ring = smoothstep(0.55, 0.95, bolt_wave) + rim_band * 0.85;
		emit_col += electric_color * charged_intensity * (0.28 + 0.95 * arc_ring);
		col = mix(col, electric_color, clamp(charged_intensity * 0.35, 0.0, 0.5));
	}
	if (heated_intensity > 0.001) {
		float steam_shimmer = 0.5 + 0.5 * sin(p.x * 14.0 + TIME * 5.5) * cos(p.y * 14.0 - TIME * 4.8);
		emit_col += heat_color * heated_intensity * (0.22 + 0.45 * steam_shimmer);
	}

	ALBEDO = col;
	METALLIC = 0.08;
	ROUGHNESS = mix(0.05, 0.28, foam_mask);
	SPECULAR = 0.92;
	CLEARCOAT = 0.95;
	CLEARCOAT_ROUGHNESS = 0.04;
	EMISSION = emit_col;
	ALPHA = clamp(mix(water_color.a, 0.95, fresnel * 0.5 + foam_mask * 0.45), 0.0, 0.98) * shape_mask;
}
