shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded;

// Scanmon NYC Tactical 3D Map Architectural Reveal Overlay (Godot 4.7.2 Mobile / Metal 4).
// Inspired by @XRarchitect spatial lattice reveals + Tom Clancy's The Division 2 3D Manhattan map.
// Applied non-destructively as `material_overlay` on live 64m NYC building sub-chunks.
// Pure ALU fragment-only unshaded spatial math - zero custom lighting passes, zero 3D textures.

uniform float u_overlay_alpha : hint_range(0.0, 1.0) = 1.0;
uniform vec3 u_reveal_origin = vec3(0.0, 0.0, 0.0);
uniform float u_reveal_radius : hint_range(0.0, 600.0) = 0.0;
uniform float u_wave_width : hint_range(1.0, 16.0) = 3.5;
uniform float u_contour_step : hint_range(2.0, 24.0) = 8.0;
uniform float u_lattice_freq : hint_range(0.5, 4.0) = 1.4;

uniform vec3 u_lattice_color : source_color = vec3(0.72, 0.94, 1.0);
uniform vec3 u_wave_amber : source_color = vec3(1.0, 0.56, 0.22);
uniform vec3 u_wave_cyan : source_color = vec3(0.24, 0.88, 1.0);
uniform vec3 u_contour_color : source_color = vec3(0.32, 0.84, 1.0);
uniform vec3 u_rim_color : source_color = vec3(0.86, 0.96, 1.0);
uniform float u_time_override = -1.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world_pos = wp.xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	if (u_overlay_alpha <= 0.002) {
		ALBEDO = vec3(0.0);
		ALPHA = 0.0;
	} else {
		float t = (u_time_override >= 0.0) ? u_time_override : TIME;
		vec3 wn = normalize(v_world_normal);

		// Horizontal radial distance outward from Washington Square Fountain origin
		vec2 rel_xz = v_world_pos.xz - u_reveal_origin.xz;
		float dist_xz = length(rel_xz);
		float delta_r = dist_xz - u_reveal_radius;

		// Smooth spatial region masks relative to the sweeping wavefront
		float behind_mask = 1.0 - smoothstep(-u_wave_width * 0.72, u_wave_width * 0.32, delta_r);
		float ahead_mask = smoothstep(-u_wave_width * 0.22, u_wave_width * 0.88, delta_r);
		float wave_band = exp(-(delta_r * delta_r) / max(u_wave_width * u_wave_width * 0.44, 0.25));
		float wave_core = smoothstep(1.35, 0.0, abs(delta_r));

		// View-space Fresnel + screen-space normal discontinuity for crisp architectural silhouettes & cornices
		float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		float fresnel = pow(1.0 - ndotv, 2.3);
		float crease_edge = clamp(length(fwidth(wn)) * 1.65, 0.0, 1.0);
		float wall_mask = 1.0 - smoothstep(0.62, 0.88, abs(wn.y));
		float roof_mask = smoothstep(0.65, 0.92, wn.y);

		// 1. Ahead of wavefront: dark-blueprint holographic shell + crisp luminous white/cyan 3D point-cloud stipple
		vec3 lattice_cell = fract(v_world_pos * u_lattice_freq) - vec3(0.5);
		float dot_dist = length(lattice_cell);
		float dot_fw = max(fwidth(dot_dist), 0.02);
		float stipple_dots = 1.0 - smoothstep(0.12 - dot_fw, 0.19 + dot_fw, dot_dist);

		// Subtle architectural floor ribs ahead of wavefront
		float pre_rib_coord = v_world_pos.y * 0.25;
		float pre_rib_frac = abs(fract(pre_rib_coord) - 0.5) * 2.0;
		float pre_rib_fw = max(fwidth(pre_rib_coord) * 1.4, 0.022);
		float pre_rib = smoothstep(1.0 - pre_rib_fw * 1.8 - 0.025, 1.0 - pre_rib_fw * 0.3, pre_rib_frac) * wall_mask;

		float ahead_shimmer = 0.85 + 0.15 * sin(dist_xz * 0.12 - t * 2.2);
		vec3 holo_slate = vec3(0.05, 0.13, 0.22);
		vec3 ahead_col = mix(
			holo_slate,
			u_lattice_color * 1.55,
			clamp(stipple_dots * 0.92 + crease_edge * 0.65 + pre_rib * 0.42 + fresnel * 0.40, 0.0, 1.0)
		);
		float ahead_alpha = ahead_mask * clamp(0.46 + stipple_dots * 0.44 * ahead_shimmer + pre_rib * 0.18 + crease_edge * 0.34 + fresnel * 0.28, 0.0, 0.88);

		// 2. Wavefront edge (+/-3.5m): crisp glowing warm-amber / sky-cyan HDR scan band
		float wave_side = smoothstep(-u_wave_width * 0.55, u_wave_width * 0.55, delta_r);
		float wave_pulse = 0.88 + 0.12 * sin(v_world_pos.y * 1.3 - t * 5.6);
		vec3 wave_tint = mix(u_wave_amber, u_wave_cyan, wave_side);
		vec3 wave_col = mix(wave_tint * 2.15, vec3(2.25, 2.05, 1.72), wave_core * 0.72) * wave_pulse;
		float wave_alpha = clamp(wave_band * 0.86 + wave_core * 0.48, 0.0, 0.98);

		// 3. Behind wavefront: crisp 8.0m horizontal architectural elevation contour lines + fwidth Fresnel rim
		float elev_coord = v_world_pos.y / u_contour_step;
		float elev_frac = abs(fract(elev_coord) - 0.5) * 2.0;
		float elev_fw = max(fwidth(elev_coord) * 1.4, 0.018);
		float contour_line = smoothstep(1.0 - elev_fw * 2.3 - 0.032, 1.0 - elev_fw * 0.35, elev_frac);
		contour_line *= wall_mask * smoothstep(1.0, 2.0, v_world_pos.y);

		// Crisp parapet/cornice architectural rim highlight via fwidth(world_normal) + Fresnel
		float arch_rim = clamp(fresnel * 0.54 + crease_edge * 0.78 + roof_mask * crease_edge * 0.50, 0.0, 1.0);
		vec3 behind_col = mix(u_contour_color * 1.45, u_rim_color * 1.40, clamp(arch_rim * 0.60, 0.0, 1.0));
		behind_col = mix(behind_col, u_wave_amber * 1.35, contour_line * 0.32);
		float behind_alpha = behind_mask * clamp(contour_line * 0.76 + arch_rim * 0.40, 0.0, 0.82);

		// Composite layers cleanly while keeping revealed building interiors translucent so PBR facades shine
		float base_alpha = clamp(behind_alpha + ahead_alpha, 0.0, 0.90);
		vec3 base_col = (behind_col * behind_alpha + ahead_col * ahead_alpha) / max(base_alpha, 0.001);

		// Blend HDR wavefront band crisply on top
		vec3 final_col = mix(base_col, wave_col, clamp(wave_alpha * 1.15, 0.0, 1.0));
		float final_alpha = clamp(max(base_alpha, wave_alpha), 0.0, 0.98) * u_overlay_alpha;

		// Soft distance fade beyond extreme Manhattan horizon (440m -> 600m)
		float horizon_fade = 1.0 - smoothstep(440.0, 600.0, dist_xz);
		ALBEDO = final_col;
		ALPHA = final_alpha * horizon_fade;
	}
}
