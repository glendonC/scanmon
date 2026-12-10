shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Direction A Mobile-Safe Stylized PBR - 100% Matte Knitted Wool & Quilted Bolster Plush
// Fragment-only ALU (zero custom light); 4-channel COLOR_0:
//   R=curvature (piped seam highlight), G=tuft dimple AO, B=piped seams & tuft buttons,
//   A=selective satin button mask (0.0 pure matte wool fabric, 0.85 tiny stitched tuft buttons ONLY!).

uniform vec3 albedo_primary : source_color = vec3(0.527, 0.691, 0.534);
uniform vec3 albedo_secondary : source_color = vec3(0.940, 0.824, 0.712);
uniform vec3 accent_color : source_color = vec3(0.776, 0.457, 0.443);
uniform vec3 rim_tint : source_color = vec3(0.812, 0.902, 1.0);

uniform float roughness_base : hint_range(0.05, 0.98) = 0.907;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.006;
uniform float rim_strength : hint_range(0.1, 0.5) = 0.177;
uniform float sheen_weight : hint_range(0.0, 1.0) = 0.89;
uniform float iridescence_weight : hint_range(0.0, 1.0) = 0.006;
uniform float sss_weight : hint_range(0.0, 1.0) = 0.65;
uniform float patina_wear : hint_range(0.0, 1.0) = 0.15;
uniform int pattern_kind : hint_range(0, 5) = 3; // 3:woven knit crosshatch
uniform float pattern_scale : hint_range(0.5, 12.0) = 7.96;

uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 status_tint : source_color = vec3(0.25, 0.82, 1.0);
uniform float status_intensity : hint_range(0.0, 1.0) = 0.0;

float eval_knit_crosshatch(vec2 uv, int kind, float scale) {
	vec2 p = uv * scale;
	if (kind == 3) {
		// Tactile fine woven knit-crosshatch herringbone weave
		float diag_a = 0.5 + 0.5 * sin((p.x + p.y) * 22.0);
		float diag_b = 0.5 + 0.5 * sin((p.x - p.y) * 22.0);
		float stitch = 0.5 + 0.5 * sin(p.x * 14.0 + sin(p.y * 7.0) * 1.1);
		return clamp(0.40 * diag_a + 0.35 * diag_b + 0.25 * stitch, 0.0, 1.0);
	} else if (kind == 1) {
		return smoothstep(0.35, 0.65, 0.5 + 0.5 * sin(p.y * 9.42477));
	} else if (kind == 4) {
		return 0.5 + 0.5 * sin(p.x * 16.0);
	} else if (kind == 2) {
		float h = fract(sin(dot(floor(p * 12.0), vec2(12.9898, 78.233))) * 43758.5453);
		return step(0.82, h) * 0.45;
	}
	return 0.5;
}

void fragment() {
	float curvature = COLOR.r;
	float baked_ao = clamp(COLOR.g, 0.14, 1.0);
	float seam_accent = COLOR.b;
	float button_spec = COLOR.a;

	float weave = eval_knit_crosshatch(UV, pattern_kind, pattern_scale);
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float velvet_grazing = smoothstep(0.24, 0.86, 1.0 - ndotv);
	float rim_band = smoothstep(0.48, 0.90, 1.0 - ndotv);

	// Tactile woven sage wool + warm oatmeal stitch micro-contrast
	vec3 fabric_col = mix(albedo_primary * 0.93, mix(albedo_primary, albedo_secondary, 0.42), weave * 0.55);
	// Subtle soft nap lift on plump quilted ridges & piped edges
	fabric_col = mix(fabric_col, mix(albedo_primary, albedo_secondary, 0.52), smoothstep(0.54, 0.84, curvature) * 0.22);
	// Crisp terracotta-rose piped seam welts, floppy ear tips & tuft buttons
	vec3 col = mix(fabric_col, accent_color, clamp(seam_accent * 0.78, 0.0, 1.0));
	// Cozy velvet wool peach-fuzz sheen at grazing angles (ONLY on matte fabric, not buttons!)
	vec3 fuzz_col = mix(albedo_secondary, rim_tint, 0.24);
	col = mix(col, fuzz_col, clamp(velvet_grazing * sheen_weight * 0.34 * (1.0 - button_spec), 0.0, 0.40));

	// Painterly warm moss-umber crevice AO inside tuft dimples & seam folds (NEVER muddy grey!)
	vec3 shadow_tint = mix(albedo_primary * vec3(0.42, 0.48, 0.44), accent_color * vec3(0.46, 0.28, 0.28), seam_accent);
	float ao_t = smoothstep(0.14, 0.90, baked_ao);
	col = mix(col * 0.46 + shadow_tint * 0.38, col * 1.02, ao_t);

	float sky_top_bias = mix(0.62, 1.24, smoothstep(-0.25, 0.65, NORMAL.y));
	vec3 rim_emit = mix(albedo_secondary, rim_tint, 0.45) * (rim_band * (rim_strength + 0.12) * 0.44 * sky_top_bias);
	vec3 status_emit = status_tint * (status_intensity * (0.28 + 0.72 * velvet_grazing));
	vec3 flash_emit = vec3(0.95, 0.92, 0.86) * hit_flash;

	// 100% MATTE knitted wool (0.88-0.96, SPECULAR=0.10, ZERO plastic shine!);
	// ONLY tiny stitched upholstery tuft-buttons carry selective satin finish (0.28)!
	float fabric_rough = clamp(max(roughness_base, 0.86) - weave * 0.06, 0.82, 0.97);
	float button_rough = 0.28;

	ALBEDO = mix(col, vec3(0.97, 0.95, 0.91), hit_flash * 0.55);
	METALLIC = 0.0;
	ROUGHNESS = mix(fabric_rough, button_rough, button_spec);
	SPECULAR = mix(0.10, 0.46, button_spec);
	CLEARCOAT = 0.0;
	AO = baked_ao;
	AO_LIGHT_AFFECT = 0.44;
	// Soft warm wool-fiber subsurface bounce along backlit pillow edges
	BACKLIGHT = mix(albedo_primary, albedo_secondary, 0.48) * (0.28 + sss_weight * 0.38);
	EMISSION = rim_emit + status_emit + flash_emit;
}
