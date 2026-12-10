shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded;

// Scanmon Multi-Stage 3D Creature Materializer Lattice Overlay (Godot 4.7.2 Mobile / Metal 4).
// Inspired by @XRarchitect spatial point-cloud condensation + Cyberpunk holographic wireframe sweeps.
// Applied non-destructively as `material_overlay` on live Pipeline 3B creature Body, Eyes & modular parts.
// Pure ALU fragment-only unshaded spatial math - zero custom lighting passes, zero 3D textures.

uniform float u_build_progress : hint_range(0.0, 1.0) = 0.0;
uniform float u_solid_progress : hint_range(0.0, 1.0) = 0.0;
uniform float u_pulse_y : hint_range(-0.35, 1.65) = -0.35;
uniform float u_pulse_strength : hint_range(0.0, 2.0) = 0.0;

uniform vec3 u_primary_color : source_color = vec3(0.87, 0.48, 0.34);
uniform vec3 u_secondary_color : source_color = vec3(0.36, 0.88, 1.0);
uniform vec3 u_origin_pos = vec3(0.0, 0.0, 0.0);
uniform float u_height_m : hint_range(0.25, 3.0) = 1.2;
uniform float u_lattice_density : hint_range(8.0, 48.0) = 26.0;
uniform float u_time_override = -1.0;

varying vec3 v_rel_pos;
varying vec3 v_world_normal;

void vertex() {
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_rel_pos = wp.xyz - u_origin_pos;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float t = (u_time_override >= 0.0) ? u_time_override : TIME;
	float h_m = max(u_height_m, 0.25);
	float rel_y = v_rel_pos.y;
	float norm_y = clamp(rel_y / h_m, 0.0, 1.25);

	// 1. Vertical build sweep plane cut_y rising smoothly from feet (y=0) to crest (y=u_height_m)
	float cut_y = mix(-0.06, h_m + 0.06, u_build_progress);
	float dy_cut = rel_y - cut_y;
	float below_cut = 1.0 - smoothstep(-0.018, 0.022, dy_cut);

	// 2. Vertical solidification sweep rising behind the lattice to reveal real PBR Object-DNA body
	float solid_y = mix(-0.10, h_m + 0.12, u_solid_progress);
	float dy_solid = rel_y - solid_y;
	// Active lattice remains strictly above solid_y and below cut_y!
	float above_solid = smoothstep(-0.024, 0.026, dy_solid);
	float lattice_zone = below_cut * above_solid;

	// 3. Razor-sharp glowing HDR horizontal scanline laser seam (+/-0.05m envelope, crisp core)
	float build_seam_active = smoothstep(0.01, 0.08, u_build_progress) * (1.0 - smoothstep(0.94, 1.0, u_build_progress));
	float build_seam = exp(-(dy_cut * dy_cut) / (0.026 * 0.026)) * build_seam_active;
	float build_seam_core = smoothstep(0.010, 0.0, abs(dy_cut)) * build_seam_active;

	float solid_seam_active = smoothstep(0.01, 0.08, u_solid_progress) * (1.0 - smoothstep(0.93, 1.0, u_solid_progress));
	float solid_seam = exp(-(dy_solid * dy_solid) / (0.028 * 0.028)) * solid_seam_active;
	float solid_seam_core = smoothstep(0.011, 0.0, abs(dy_solid)) * solid_seam_active;

	// 4. Crisp upward Harmonic Energy Pulse ring (u_pulse_y in normalized creature height)
	float dy_pulse = (norm_y - u_pulse_y) * h_m;
	float harmonic_band = exp(-(dy_pulse * dy_pulse) / (0.036 * 0.036)) * u_pulse_strength;
	float harmonic_core = smoothstep(0.012, 0.0, abs(dy_pulse)) * u_pulse_strength;

	// 5. Quantized 3D luminous stipple/point-lattice + sculptural horizontal/vertical matrix ribs + Fresnel rim
	vec3 cell = fract(v_rel_pos * u_lattice_density) - vec3(0.5);
	float dot_r = length(cell);
	float dot_fw = max(fwidth(dot_r), 0.022);
	float point_node = 1.0 - smoothstep(0.15 - dot_fw, 0.24 + dot_fw, dot_r);

	// Secondary fine point-cloud dust rising slowly inside lattice volume
	vec3 cell_fine = fract(v_rel_pos * (u_lattice_density * 1.9) + vec3(0.25, -t * 0.35, 0.25)) - vec3(0.5);
	float fine_dot = 1.0 - smoothstep(0.11, 0.21, length(cell_fine));

	// Crisp horizontal contour scan ribs + subtle vertical meridian wireframe along creature silhouette
	float rib_coord = rel_y * 22.0;
	float rib_frac = abs(fract(rib_coord) - 0.5) * 2.0;
	float rib_fw = max(fwidth(rib_coord) * 1.4, 0.025);
	float scan_rib = smoothstep(1.0 - rib_fw * 2.0 - 0.035, 1.0 - rib_fw * 0.35, rib_frac);

	float mer_coord = (v_rel_pos.x - v_rel_pos.z) * 14.0;
	float mer_frac = abs(fract(mer_coord) - 0.5) * 2.0;
	float mer_fw = max(fwidth(mer_coord) * 1.4, 0.025);
	float meridian_line = smoothstep(1.0 - mer_fw * 1.8 - 0.03, 1.0 - mer_fw * 0.35, mer_frac) * 0.55;

	// Crisp Fresnel holographic rim + normal crease accent
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 1.95);
	float rim_edge = smoothstep(0.32, 0.88, 1.0 - ndotv);
	float crease = clamp(length(fwidth(normalize(v_world_normal))) * 0.90, 0.0, 1.0);

	// High-contrast holographic glass backing so point-cloud & wireframe POP sharply against solid PBR below!
	float shimmer = 0.88 + 0.12 * sin(rel_y * 28.0 - t * 7.2);
	vec3 holo_matrix_dark = mix(vec3(0.05, 0.10, 0.17), u_primary_color * 0.22, 0.30);
	vec3 holo_tint = mix(u_primary_color * 1.25, u_secondary_color * 1.35, clamp(0.42 + fresnel * 0.45 + point_node * 0.25, 0.0, 1.0));
	float bright_features = clamp(point_node * 0.95 + fine_dot * 0.35 + scan_rib * 0.46 + meridian_line * 0.34 + rim_edge * 0.72 + crease * 0.36, 0.0, 1.0);
	vec3 lattice_col = mix(holo_matrix_dark, holo_tint * 1.35 + vec3(0.24), bright_features) * shimmer;

	float lattice_alpha = lattice_zone * clamp(
		0.48 + point_node * 0.44 + scan_rib * 0.22 + meridian_line * 0.14 + fresnel * 0.42 + crease * 0.18,
		0.0,
		0.94
	);

	// Subtle translucent holo-shell shimmer right above cut_y during Stage 1 condensation
	float pre_ghost = (1.0 - below_cut) * build_seam_active * (fresnel * 0.28 + fine_dot * 0.14);
	vec3 pre_col = mix(u_secondary_color, u_primary_color, 0.45) * 0.95;

	// Intense razor-sharp HDR laser scanline seam + Harmonic Energy Pulse
	float seam_energy = clamp(build_seam + solid_seam, 0.0, 1.25);
	float seam_core = clamp(build_seam_core + solid_seam_core, 0.0, 1.0);
	vec3 seam_tint = mix(u_primary_color, u_secondary_color, 0.65);
	vec3 seam_col = mix(seam_tint * 1.85, vec3(2.15, 2.22, 2.30), seam_core * 0.85);

	vec3 pulse_col = mix(u_secondary_color * 1.75, vec3(2.05, 2.15, 2.28), clamp(harmonic_core * 0.78, 0.0, 1.0));
	float pulse_alpha = clamp(harmonic_band * (0.42 + 0.58 * fresnel) + harmonic_core * 0.55, 0.0, 0.92);

	// Combine layers cleanly
	float base_a = clamp(lattice_alpha + pre_ghost, 0.0, 0.95);
	vec3 base_c = (lattice_col * lattice_alpha + pre_col * pre_ghost) / max(base_a, 0.001);

	float fx_a = clamp(max(seam_energy * 0.92, pulse_alpha * 0.85), 0.0, 0.96);
	vec3 fx_c = (seam_col * seam_energy + pulse_col * pulse_alpha) / max(seam_energy + pulse_alpha, 0.001);

	vec3 out_col = mix(base_c, fx_c, clamp(fx_a * 1.05, 0.0, 1.0));
	float out_alpha = clamp(max(base_a, fx_a), 0.0, 0.97);

	// Clean zero fade at full completion
	float complete_fade = 1.0 - smoothstep(0.98, 1.0, u_solid_progress) * (1.0 - clamp(u_pulse_strength, 0.0, 1.0));
	ALBEDO = out_col;
	ALPHA = out_alpha * complete_fade;
}
