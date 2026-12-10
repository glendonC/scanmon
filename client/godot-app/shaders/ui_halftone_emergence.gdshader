shader_type canvas_item;

// Scanmon @Inmerson-Inspired Optical Halftone Emergence Shader
// Renders a feathered dark optical rounded-square card (#06080C) swept by a continuous
// diagonal wave of chromatic RGB subpixel micro-dots that progressively tint toward
// the scanned specimen's extracted CIELAB material palette.

uniform vec2 card_size = vec2(420.0, 420.0);
uniform float corner_radius : hint_range(8.0, 96.0) = 38.0;
uniform float grid_density : hint_range(24.0, 72.0) = 44.0;
uniform float wave_speed : hint_range(0.1, 3.0) = 0.72;
uniform float chroma_sep : hint_range(0.0, 0.14) = 0.048;
uniform float emergence_progress : hint_range(0.0, 1.0) = 0.52;
uniform vec3 accent_primary : source_color = vec3(0.894, 0.486, 0.357);
uniform vec3 accent_secondary : source_color = vec3(0.953, 0.816, 0.722);
uniform float time_override = -1.0;

float sd_rounded_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + vec2(r);
	return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

// Evaluates the diagonal optical wave envelope at a given scalar coordinate
float eval_wave(float diag_coord, float t, float phase_offset) {
	float travel = diag_coord - fract(t * 0.34) * 2.4 + 0.72 + phase_offset;
	// Wrap seamlessly into [-1.2, 1.2]
	travel = mod(travel + 1.2, 2.4) - 1.2;
	float primary_band = exp(-pow(travel * 4.6, 2.0));
	// Gentle harmonic ripple trailing the main optical wave
	float harmonic = exp(-pow((travel + 0.34) * 6.4, 2.0)) * 0.34;
	float subtle_sweep = 0.5 + 0.5 * sin(diag_coord * 5.6 - t * 2.0 + phase_offset * 8.0);
	return clamp(primary_band + harmonic + subtle_sweep * 0.06, 0.0, 1.0);
}

void fragment() {
	float t = (time_override >= 0.0) ? time_override : TIME;
	vec2 aspect = vec2(card_size.x / max(card_size.y, 1.0), 1.0);
	vec2 p_px = (UV - 0.5) * card_size;
	vec2 half_px = card_size * 0.5;
	float dist_edge = sd_rounded_box(p_px, half_px - vec2(1.5), corner_radius);

	// Feathered optical rounded-square mask
	float card_alpha = 1.0 - smoothstep(-1.0, 2.5, dist_edge);
	if (card_alpha <= 0.001) {
		discard;
	}

	// Soft interior optical aperture feather near card perimeter (strictly edge0 < edge1 for Metal SPIR-V)
	float inner_feather = 1.0 - smoothstep(-34.0, -2.0, dist_edge);

	// Deep obsidian optical card base (#06080C) with faint radial studio falloff
	vec2 centered = (UV - 0.5) * aspect;
	float radial = length(centered);
	vec3 base_col = vec3(0.024, 0.031, 0.047) + vec3(0.014, 0.018, 0.028) * exp(-radial * radial * 3.8);

	// Subpixel halftone micro-dot grid
	vec2 grid_uv = UV * vec2(grid_density * aspect.x, grid_density);
	vec2 cell_id = floor(grid_uv);
	vec2 cell_f = fract(grid_uv) - 0.5;
	vec2 cell_center_uv = (cell_id + 0.5) / vec2(grid_density * aspect.x, grid_density);

	// Subtle per-cell micro variation for authentic optical sensor grain
	float cell_noise = (hash21(cell_id) - 0.5) * 0.05;

	// Continuous diagonal wave projection (bottom-left -> top-right optical sweep)
	vec2 diag_dir = normalize(vec2(0.76, 0.65));
	float diag = dot(cell_center_uv - 0.5, diag_dir) + cell_noise;

	// Chromatic RGB subpixel dispersion: slight spatial/phase separation across R, G, B
	float w_r = eval_wave(diag, t * wave_speed,  chroma_sep);
	float w_g = eval_wave(diag, t * wave_speed,  0.0);
	float w_b = eval_wave(diag, t * wave_speed, -chroma_sep);

	// Emerging specimen focal contour ring in center (subtle, grows with emergence_progress)
	float ring_r = mix(0.30, 0.22, emergence_progress);
	float ring_band = exp(-pow((radial - ring_r) * 14.0, 2.0)) * (0.18 + 0.28 * emergence_progress);
	float core_aura = exp(-pow(radial * 4.4, 2.0)) * (0.06 + 0.16 * emergence_progress);

	// Subpixel horizontal micro-offset inside each dot cell (RGB phosphor feel)
	float sub_shift = 0.085;
	float d_r = length(cell_f - vec2(-sub_shift, 0.0));
	float d_g = length(cell_f);
	float d_b = length(cell_f - vec2( sub_shift, 0.0));

	// Halftone dot radii driven by wave intensity + focal contour
	float rad_r = mix(0.075, 0.365, clamp(w_r * 0.90 + ring_band * 0.42 + core_aura * 0.25, 0.0, 1.0));
	float rad_g = mix(0.075, 0.365, clamp(w_g * 0.90 + ring_band * 0.42 + core_aura * 0.25, 0.0, 1.0));
	float rad_b = mix(0.075, 0.365, clamp(w_b * 0.90 + ring_band * 0.42 + core_aura * 0.25, 0.0, 1.0));

	float aa = 0.065;
	float dot_r = 1.0 - smoothstep(rad_r - aa, rad_r + aa, d_r);
	float dot_g = 1.0 - smoothstep(rad_g - aa, rad_g + aa, d_g);
	float dot_b = 1.0 - smoothstep(rad_b - aa, rad_b + aa, d_b);

	// Ambient resting dot matrix (fine cool mineral gray) + bright optical wave luminance
	vec3 ambient_dots = vec3(dot_r, dot_g, dot_b) * vec3(0.11, 0.13, 0.16);
	vec3 wave_rgb = vec3(
		dot_r * (0.10 + 0.92 * pow(w_r, 1.35)),
		dot_g * (0.10 + 0.92 * pow(w_g, 1.35)),
		dot_b * (0.10 + 0.92 * pow(w_b, 1.35))
	);

	// Enhance chromatic fringes cleanly at wave edges (where R != B) while keeping crest crisp silver-white
	float crest_core = min(w_r, min(w_g, w_b));
	vec3 crisp_silver = vec3(0.95, 0.97, 1.0) * dot_g * pow(crest_core, 1.65) * 0.52;

	// Progressive CIELAB material accent tinting as emergence_progress advances
	vec3 material_tint = mix(accent_primary, accent_secondary, clamp(w_g * 0.65 + core_aura, 0.0, 1.0));
	float tint_mix = clamp(emergence_progress * 0.62, 0.08, 0.68);
	vec3 tinted_wave = mix(wave_rgb, wave_rgb * mix(vec3(1.0), material_tint * 1.42, 0.85), tint_mix);

	// Soft specimen focal halo in extracted CIELAB accent
	vec3 focal_glow = material_tint * (ring_band * 0.36 + core_aura * 0.22) * (0.35 + 0.65 * dot_g);

	vec3 final_col = base_col + (ambient_dots + tinted_wave * 0.88 + crisp_silver + focal_glow) * inner_feather;

	// Crisp 1px optical glass bezel hairline on perimeter tinted softly by emerging material
	float rim_line = 1.0 - smoothstep(0.5, 2.2, abs(dist_edge + 1.2));
	float rim_grad = mix(0.32, 0.12, UV.y);
	vec3 bezel_col = mix(vec3(0.86, 0.90, 0.96), mix(accent_primary, accent_secondary, 0.5), 0.32 + emergence_progress * 0.45);
	final_col = mix(final_col, bezel_col, rim_line * rim_grad);

	COLOR = vec4(final_col, card_alpha);
}
