class_name Pipeline3BAssembler
extends RefCounted
## Real On-Device Pipeline 3B Creature Assembler.
##
## Loads verified canonical Blender 5.2 Object-DNA archetype GLBs (`biped_hopper_template.glb`,
## `biped_neutral_template.glb`, `quadruped_template.glb`, `quadruped_damper_template.glb`,
## `floating_construct_template.glb`),
## applies all 6 schema blendshapes (ZERO parent bone shear), applies uniform height_m scale,
## binds one of the 4 static Mobile-safe stylized PBR shaders with exact blueprint shader_uniforms,
## mounts sculpted Blender-compiled `.glb` modular socket parts (ZERO raw Godot primitives!) plus
## Compounding Species dynamic `"shell:<slug>"` Object-DNA rigid shells on `Socket_Torso_Shell` / `Socket_Head_Crest`,
## attaches colliders.json root capsule specs, and locks specimen identity immutably.

const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const EvoMeshes = preload("res://creatures/evolution_stage_meshes.gd")

const REQUIRED_BLENDSHAPES: PackedStringArray = [
	"torso_roundness",
	"torso_elongation",
	"limb_length_ratio",
	"head_scale_ratio",
	"crest_prominence",
	"tail_volume",
]

const PATTERN_KIND_TO_INT: Dictionary = {
	"solid": 0,
	"banded": 1,
	"speckled": 2,
	"woven": 3,
	"ribbed": 4,
	"faceted": 5,
}

const ARCHETYPE_GLB_PATHS: Dictionary = {
	"biped_hopper": "res://assets/creatures/biped_hopper_template.glb",
	"biped_neutral": "res://assets/creatures/biped_neutral_template.glb",
	"quadruped": "res://assets/creatures/quadruped_template.glb",
	"quadruped_damper": "res://assets/creatures/quadruped_damper_template.glb",
	"floating_construct": "res://assets/creatures/floating_construct_template.glb",
}

const MODULAR_PART_GLB_PATHS: Dictionary = {
	# Head crests
	"crest_glaze_rim": "res://assets/creatures/parts/crest_glaze_rim.glb",
	"crest_copper_antenna": "res://assets/creatures/parts/crest_copper_antenna.glb",
	"crest_plush_tuft": "res://assets/creatures/parts/crest_plush_tuft.glb",
	"crest_facet_crown": "res://assets/creatures/parts/crest_facet_crown.glb",
	# Back shells
	"shell_vessel_handle": "res://assets/creatures/parts/shell_vessel_handle.glb",
	"shell_helical_coil": "res://assets/creatures/parts/shell_helical_coil.glb",
	"shell_quilted_bolster": "res://assets/creatures/parts/shell_quilted_bolster.glb",
	"shell_prism_fin": "res://assets/creatures/parts/shell_prism_fin.glb",
	# Tail tips
	"tail_glaze_plume": "res://assets/creatures/parts/tail_glaze_plume.glb",
	"tail_spark_prong": "res://assets/creatures/parts/tail_spark_prong.glb",
	"tail_crystal_spike": "res://assets/creatures/parts/tail_crystal_spike.glb",
}

# Object-Is-The-Body: 8 Object-Integrated Expressive Face Assemblies
const FACE_ARCHETYPE_GLB_PATHS: Dictionary = {
	"aperture_lens_iris": "res://assets/creatures/parts/face_aperture_lens_iris.glb",
	"led_pixel_visor": "res://assets/creatures/parts/face_led_pixel_visor.glb",
	"glowing_slot_eyes": "res://assets/creatures/parts/face_glowing_slot_eyes.glb",
	"acoustic_fhole_eyes": "res://assets/creatures/parts/face_acoustic_fhole_eyes.glb",
	"carved_ceramic_eyes": "res://assets/creatures/parts/face_carved_ceramic_eyes.glb",
	"watch_dial_eyes": "res://assets/creatures/parts/face_watch_dial_eyes.glb",
	"button_stitch_eyes": "res://assets/creatures/parts/face_button_stitch_eyes.glb",
	"sticker_decal_eyes": "res://assets/creatures/parts/face_sticker_decal_eyes.glb",
}

# Object-Is-The-Body: 5 Object-Matched Modular Limb Kits
const LIMB_KIT_GLB_PATHS: Dictionary = {
	"stubby_mechanical_foot": "res://assets/creatures/parts/limb_stubby_mechanical_foot.glb",
	"wheel_truck_leg": "res://assets/creatures/parts/limb_wheel_truck_leg.glb",
	"braided_cord_leg": "res://assets/creatures/parts/limb_braided_cord_leg.glb",
	"braided_cord_arm": "res://assets/creatures/parts/limb_braided_cord_arm.glb",
	"ceramic_pot_foot": "res://assets/creatures/parts/limb_ceramic_pot_foot.glb",
	"floating_orbit_bow": "res://assets/creatures/parts/limb_floating_orbit_bow.glb",
	"floating_orbit_ring": "res://assets/creatures/parts/limb_floating_orbit_ring.glb",
}

# Per-species top-crest attachment offsets & automatic object_chassis registry
# (Ensures both fixture AND inline NPC partner blueprints like Maya's Shutterhop & Arthur's Tockwind
# automatically render in full Object-Is-The-Body mode - ZERO recycled animal mascots!)
const OBJECT_CHASSIS_SPECIES_DEFAULTS: Dictionary = {
	"species_crustspring": {
		"face_archetype": "glowing_slot_eyes",
		"face_mount": {"offset": [0.0, 0.032, 0.128], "scale": 0.96, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "stubby_mechanical_feet",
		"chassis_scale": 2.48,
		"crest_offset": Vector3(0.0, 0.170, 0.0),
		"crest_scale": 1.08,
		"albedo_override": [Color(0.82, 0.85, 0.89), Color(0.16, 0.18, 0.22), Color(0.92, 0.62, 0.22)],
	},
	"species_grindply": {
		"face_archetype": "sticker_decal_eyes",
		"face_mount": {"offset": [0.0, 0.068, 0.172], "scale": 0.88, "rot_deg": [-26.0, 0.0, 0.0]},
		"limb_kit": "wheel_truck_legs",
		"chassis_scale": 2.45,
		"crest_offset": Vector3(0.0, 0.062, -0.155),
		"crest_scale": 0.78,
	},
	"species_scrollquaver": {
		"face_archetype": "acoustic_fhole_eyes",
		"face_mount": {"offset": [0.0, 0.015, 0.052], "scale": 0.92, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "floating_orbit_parts",
		"chassis_scale": 2.65,
		"crest_offset": Vector3(0.0, 0.252, 0.0),
		"crest_scale": 0.92,
	},
	"species_thumbstrider": {
		"face_archetype": "led_pixel_visor",
		"face_mount": {"offset": [0.0, 0.026, 0.074], "scale": 0.76, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "braided_cord_limbs",
		"chassis_scale": 2.48,
		"crest_offset": Vector3(0.0, 0.138, 0.0),
		"crest_scale": 0.76,
	},
	"species_glazebough": {
		"face_archetype": "carved_ceramic_eyes",
		"face_mount": {"offset": [0.0, 0.004, 0.156], "scale": 0.92, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "ceramic_pot_feet",
		"chassis_scale": 2.50,
		"crest_offset": Vector3(0.0, 0.112, 0.0),
		"crest_scale": 1.40,
	},
	"species_shutterhop": {
		"face_archetype": "aperture_lens_iris",
		"face_mount": {"offset": [0.0, -0.010, 0.118], "scale": 1.02, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "stubby_mechanical_feet",
		"chassis_scale": 2.48,
		"crest_offset": Vector3(0.0, 0.140, 0.0),
		"crest_scale": 0.92,
		"albedo_override": [Color(0.16, 0.18, 0.22), Color(0.86, 0.88, 0.92), Color(0.88, 0.26, 0.18)],
	},
	"species_tockwind": {
		"face_archetype": "watch_dial_eyes",
		"face_mount": {"offset": [0.0, 0.005, 0.086], "scale": 1.00, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "floating_orbit_parts",
		"chassis_scale": 2.55,
		"crest_offset": Vector3(0.0, 0.132, 0.0),
		"crest_scale": 0.90,
		"albedo_override": [Color(0.88, 0.68, 0.26), Color(0.96, 0.93, 0.85), Color(0.18, 0.36, 0.72)],
	},
	"species_percolark": {
		"face_archetype": "glowing_slot_eyes",
		"face_mount": {"offset": [0.0, 0.055, 0.122], "scale": 0.86, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "stubby_mechanical_feet",
		"chassis_scale": 2.52,
		"crest_offset": Vector3(0.0, 0.200, 0.0),
		"crest_scale": 0.92,
		"albedo_override": [Color(0.84, 0.86, 0.90), Color(0.14, 0.15, 0.18), Color(0.88, 0.46, 0.18)],
	},
	"species_lacelope": {
		"face_archetype": "button_stitch_eyes",
		"face_mount": {"offset": [0.0, 0.048, 0.162], "scale": 0.88, "rot_deg": [-18.0, 0.0, 0.0]},
		"limb_kit": "stubby_mechanical_feet",
		"chassis_scale": 2.40,
		"crest_offset": Vector3(0.0, 0.122, -0.04),
		"crest_scale": 0.85,
	},
	"species_kilnmug": {
		"face_archetype": "carved_ceramic_eyes",
		"face_mount": {"offset": [0.0, 0.018, 0.148], "scale": 1.04, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "ceramic_pot_feet",
		"chassis_scale": 2.48,
		"crest_offset": Vector3(0.0, 0.155, 0.0),
		"crest_scale": 0.96,
		"albedo_override": [Color(0.79, 0.43, 0.28), Color(0.92, 0.85, 0.76), Color(0.45, 0.29, 0.20)],
	},
	"species_kilnmug_metal_alloy": {
		"face_archetype": "glowing_slot_eyes",
		"face_mount": {"offset": [0.0, 0.018, 0.148], "scale": 1.00, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "stubby_mechanical_feet",
		"chassis_scale": 2.48,
		"crest_offset": Vector3(0.0, 0.155, 0.0),
		"crest_scale": 0.96,
		"albedo_override": [Color(0.76, 0.80, 0.85), Color(0.24, 0.28, 0.34), Color(0.32, 0.78, 0.96)],
	},
	"species_voltcoil": {
		"face_archetype": "glowing_slot_eyes",
		"face_mount": {"offset": [0.0, 0.016, 0.138], "scale": 0.96, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "floating_orbit_parts",
		"chassis_scale": 2.52,
		"crest_offset": Vector3(0.0, 0.175, 0.0),
		"crest_scale": 0.96,
		"albedo_override": [Color(0.20, 0.46, 0.78), Color(0.84, 0.48, 0.24), Color(0.35, 0.92, 1.0)],
	},
	"species_plushdamper": {
		"face_archetype": "button_stitch_eyes",
		"face_mount": {"offset": [0.0, 0.022, 0.132], "scale": 1.02, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "braided_cord_limbs",
		"chassis_scale": 2.44,
		"crest_offset": Vector3(0.0, 0.138, 0.0),
		"crest_scale": 0.92,
		"albedo_override": [Color(0.45, 0.74, 0.62), Color(0.92, 0.88, 0.80), Color(0.86, 0.46, 0.28)],
	},
	"species_lumenfacet": {
		"face_archetype": "aperture_lens_iris",
		"face_mount": {"offset": [0.0, 0.008, 0.120], "scale": 0.98, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "floating_orbit_parts",
		"chassis_scale": 2.58,
		"crest_offset": Vector3(0.0, 0.195, 0.0),
		"crest_scale": 0.94,
		"albedo_override": [Color(0.48, 0.64, 0.96), Color(0.90, 0.94, 1.0), Color(0.92, 0.74, 0.34)],
	},
	"species_verdelume": {
		"face_archetype": "aperture_lens_iris",
		"face_mount": {"offset": [0.0, 0.018, 0.136], "scale": 0.92, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "braided_cord_limbs",
		"chassis_scale": 2.44,
		"crest_offset": Vector3(0.0, 0.165, 0.0),
		"crest_scale": 0.90,
		"albedo_override": [Color(0.18, 0.58, 0.38), Color(0.76, 0.58, 0.24), Color(0.95, 0.84, 0.44)],
	},
	"species_strumhollow": {
		"face_archetype": "acoustic_fhole_eyes",
		"face_mount": {"offset": [0.0, -0.004, 0.088], "scale": 0.92, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "floating_orbit_parts",
		"chassis_scale": 2.52,
		"crest_offset": Vector3(0.0, 0.228, 0.0),
		"crest_scale": 0.92,
		"albedo_override": [Color(0.78, 0.52, 0.30), Color(0.32, 0.20, 0.13), Color(0.92, 0.78, 0.44)],
	},
	"species_sonacush": {
		"face_archetype": "led_pixel_visor",
		"face_mount": {"offset": [0.0, 0.018, 0.126], "scale": 0.90, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "floating_orbit_parts",
		"chassis_scale": 2.48,
		"crest_offset": Vector3(0.0, 0.175, 0.0),
		"crest_scale": 0.90,
		"albedo_override": [Color(0.24, 0.28, 0.34), Color(0.82, 0.85, 0.89), Color(0.94, 0.44, 0.22)],
	},
	"species_brothknell": {
		"face_archetype": "carved_ceramic_eyes",
		"face_mount": {"offset": [0.0, -0.002, 0.146], "scale": 0.94, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "ceramic_pot_feet",
		"chassis_scale": 2.45,
		"crest_offset": Vector3(0.0, 0.142, 0.0),
		"crest_scale": 0.95,
		"albedo_override": [Color(0.68, 0.20, 0.16), Color(0.92, 0.86, 0.72), Color(0.96, 0.64, 0.22)],
	},
	"species_platenclack": {
		"face_archetype": "glowing_slot_eyes",
		"face_mount": {"offset": [0.0, 0.032, 0.146], "scale": 0.92, "rot_deg": [0.0, 0.0, 0.0]},
		"limb_kit": "stubby_mechanical_feet",
		"chassis_scale": 2.44,
		"crest_offset": Vector3(0.0, 0.155, 0.0),
		"crest_scale": 0.92,
		"albedo_override": [Color(0.14, 0.16, 0.20), Color(0.88, 0.86, 0.80), Color(0.86, 0.68, 0.26)],
	},
}

const SHADER_PATHS: Dictionary = {
	"ceramic_mineral": "res://shaders/creature_ceramic_mineral.gdshader",
	"metal_iridescent": "res://shaders/creature_metal_iridescent.gdshader",
	"organic_fibrous": "res://shaders/creature_organic_fibrous.gdshader",
	"glass_resonant": "res://shaders/creature_glass_resonant.gdshader",
}

const COLLIDERS_PATH: String = "res://assets/creatures/colliders.json"
const SHELL_CACHE_DIR: String = "user://shells"
const SHELL_CACHE_MAX_BYTES: int = 24 * 1024 * 1024  # 24 MB bounded LRU disk cache
const MAX_SHELL_GLB_BYTES: int = 400_000             # 400 KB mobile shell binary cap

static var _packed_template_cache: Dictionary = {}
static var _packed_part_cache: Dictionary = {}
static var _shader_cache: Dictionary = {}
static var _colliders_cache: Dictionary = {}
static var _creature_shadow_mesh_cache: ArrayMesh = null
static var _creature_shadow_mat_cache: StandardMaterial3D = null


static func clear_caches() -> void:
	_packed_template_cache.clear()
	_packed_part_cache.clear()
	_shader_cache.clear()
	_colliders_cache.clear()
	_creature_shadow_mesh_cache = null
	_creature_shadow_mat_cache = null
	EvoMeshes.clear_caches()


static func load_colliders_db() -> Dictionary:
	if not _colliders_cache.is_empty():
		return _colliders_cache
	var text := FileAccess.get_file_as_string(COLLIDERS_PATH)
	if text.is_empty():
		push_error("Pipeline3BAssembler: Could not read %s" % COLLIDERS_PATH)
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) == TYPE_DICTIONARY:
		_colliders_cache = parsed
	return _colliders_cache


static func load_golden_blueprints(path: String = "res://assets/fixtures/golden_blueprints.json") -> Array:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Pipeline3BAssembler: Could not read %s" % path)
		return []
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) == TYPE_DICTIONARY and parsed.has("blueprints"):
		return parsed["blueprints"]
	return []


static func load_wave11_discovered_species(path: String = "res://assets/fixtures/wave11_discovered_species.json") -> Array:
	if not FileAccess.file_exists(path):
		return []
	return load_golden_blueprints(path)


static func _load_shader(variant: String) -> Shader:
	var key: String = variant if SHADER_PATHS.has(variant) else "ceramic_mineral"
	if _shader_cache.has(key):
		return _shader_cache[key] as Shader
	var sh := ResourceLoader.load(SHADER_PATHS[key]) as Shader
	if sh == null:
		push_error("Pipeline3BAssembler: Failed to load shader %s" % SHADER_PATHS[key])
		return null
	_shader_cache[key] = sh
	return sh


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		_set_owner_recursive(child, owner_root)


static func resolve_m1_rig(archetype: String) -> String:
	if ARCHETYPE_GLB_PATHS.has(archetype):
		return archetype
	if archetype == "avian_winged":
		return "biped_hopper"
	return "quadruped"


static func resolve_template_archetype(
	taxonomy: Dictionary,
	modular_parts: Dictionary = {},
	anatomy_slots: Dictionary = {}
) -> String:
	var raw_arch: String = String(taxonomy.get("rig_archetype", "quadruped"))
	var chassis: String = String(taxonomy.get("chassis_form", "")).to_upper()
	var dom_mat: String = String(taxonomy.get("dominant_material", ""))
	var base_rig: String = resolve_m1_rig(raw_arch)

	# Compounding Species dynamic rigid Object-DNA shells always honor their compiled living rig archetype!
	# Custom-shell bipeds (Shutterhop, Tockwind, Strumhollow, Verdelume, etc.) route to the
	# clean collarless/handleless `biped_neutral` chassis, while Kilnmug & Steel-Kilnmug
	# stay on `biped_hopper` to keep their iconic stoneware mug collar & C-handle!
	var has_dynamic_shell: bool = (
		String(modular_parts.get("back_shell", "")).begins_with("shell:")
		or String(modular_parts.get("head_crest", "")).begins_with("shell:")
		or String(anatomy_slots.get("back", "")).begins_with("shell:")
		or String(anatomy_slots.get("crest", "")).begins_with("shell:")
	)
	if has_dynamic_shell:
		if base_rig == "biped_hopper":
			return "biped_neutral"
		return base_rig

	# Route quilted cushion / fibrous damper quadrupeds to the dedicated Object-DNA damper template
	if base_rig == "quadruped" and (chassis == "DAMPER" or dom_mat == "organic_fibrous"):
		return "quadruped_damper"
	# Route cut-glass optical prism specimens (Prismlens / Lumenfacet) to the dedicated floating_construct template
	if chassis == "PRISM" or dom_mat == "glass_crystalline":
		return "floating_construct"
	return base_rig


static func _is_safe_glb_res_path(res_path: String) -> bool:
	var p := res_path.strip_edges()
	if p.is_empty() or p.contains("..") or p.contains("\\"):
		return false
	if not p.ends_with(".glb"):
		return false
	return (
		p.begins_with("res://assets/creatures/")
		or p.begins_with("user://shells/")
		or p.begins_with("user://test_shells")
	)


static func is_safe_shell_slug(slug: String) -> bool:
	if slug.is_empty() or slug.length() > 64:
		return false
	for i in range(slug.length()):
		var c: int = slug.unicode_at(i)
		var is_lower: bool = (c >= 97 and c <= 122)
		var is_digit: bool = (c >= 48 and c <= 57)
		var is_under: bool = (c == 95)
		if not (is_lower or is_digit or is_under):
			return false
	return true


static func is_valid_sha256_hex(digest: String) -> bool:
	if digest.length() != 64:
		return false
	for i in range(64):
		var c: int = digest.unicode_at(i)
		var is_hex: bool = (c >= 48 and c <= 57) or (c >= 97 and c <= 102)
		if not is_hex:
			return false
	return true


static func compute_sha256_hex(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode().to_lower()


static func _has_glb_magic(data: PackedByteArray) -> bool:
	if data.size() < 8:
		return false
	return (
		data[0] == 0x67 and data[1] == 0x6C and data[2] == 0x54 and data[3] == 0x46
		and data[4] == 0x02 and data[5] == 0x00 and data[6] == 0x00 and data[7] == 0x00
	)


static func _lru_index_path(cache_dir: String = SHELL_CACHE_DIR) -> String:
	return "%s/lru_index.json" % cache_dir.trim_suffix("/")


static func _load_shell_lru_index(cache_dir: String = SHELL_CACHE_DIR) -> Dictionary:
	var idx_path := _lru_index_path(cache_dir)
	if not FileAccess.file_exists(idx_path):
		return {"entries": {}, "slug_to_sha": {}}
	var raw := FileAccess.get_file_as_string(idx_path)
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) == TYPE_DICTIONARY:
		var d := parsed as Dictionary
		if typeof(d.get("entries", null)) != TYPE_DICTIONARY:
			d["entries"] = {}
		if typeof(d.get("slug_to_sha", null)) != TYPE_DICTIONARY:
			d["slug_to_sha"] = {}
		return d
	return {"entries": {}, "slug_to_sha": {}}


static func _save_shell_lru_index(index_data: Dictionary, cache_dir: String = SHELL_CACHE_DIR) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(cache_dir))
	var f := FileAccess.open(_lru_index_path(cache_dir), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(index_data, "  "))
		f.close()


static func store_verified_shell_glb(
	slug: String,
	glb_bytes: PackedByteArray,
	expected_sha256: String,
	cache_dir: String = SHELL_CACHE_DIR,
	max_cache_bytes: int = SHELL_CACHE_MAX_BYTES
) -> Dictionary:
	## Verify glTF 2.0 magic, <= 400 KB mobile cap, and exact SHA-256 BEFORE saving into
	## the bounded `user://shells/` LRU disk cache!
	var clean_slug := slug.strip_edges().to_lower()
	var clean_sha := expected_sha256.strip_edges().to_lower()
	if not is_safe_shell_slug(clean_slug):
		return {"ok": false, "reason": "INVALID_SLUG"}
	if not is_valid_sha256_hex(clean_sha):
		return {"ok": false, "reason": "INVALID_SHA256"}
	if glb_bytes.is_empty() or glb_bytes.size() > MAX_SHELL_GLB_BYTES:
		return {"ok": false, "reason": "EXCEEDS_SIZE_CAP", "byte_size": glb_bytes.size()}
	if not _has_glb_magic(glb_bytes):
		return {"ok": false, "reason": "INVALID_GLB_MAGIC"}
	var actual_sha := compute_sha256_hex(glb_bytes)
	if actual_sha != clean_sha:
		return {"ok": false, "reason": "SHA256_MISMATCH", "expected": clean_sha, "actual": actual_sha}

	var norm_dir := cache_dir.trim_suffix("/")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(norm_dir))
	var target_path := "%s/%s.glb" % [norm_dir, clean_slug]
	var tmp_path := "%s/.tmp_%s_%d.glb" % [norm_dir, clean_slug, Time.get_ticks_usec()]
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "reason": "DISK_WRITE_FAILED"}
	f.store_buffer(glb_bytes)
	f.flush()
	f.close()

	var abs_tmp := ProjectSettings.globalize_path(tmp_path)
	var abs_target := ProjectSettings.globalize_path(target_path)
	var rename_err := DirAccess.rename_absolute(abs_tmp, abs_target)
	if rename_err != OK:
		# Fallback overwrite if target already exists on strict filesystems
		var f2 := FileAccess.open(target_path, FileAccess.WRITE)
		if f2 == null:
			DirAccess.remove_absolute(abs_tmp)
			return {"ok": false, "reason": "DISK_RENAME_FAILED"}
		f2.store_buffer(glb_bytes)
		f2.flush()
		f2.close()
		DirAccess.remove_absolute(abs_tmp)

	var index_data := _load_shell_lru_index(norm_dir)
	var entries: Dictionary = index_data["entries"]
	var slug_map: Dictionary = index_data["slug_to_sha"]
	var now_ms: int = int(Time.get_unix_time_from_system() * 1000.0)
	entries[clean_sha] = {
		"sha256": clean_sha,
		"slug": clean_slug,
		"path": target_path,
		"byte_size": glb_bytes.size(),
		"last_access_ms": now_ms,
	}
	slug_map[clean_slug] = clean_sha

	# Bounded LRU eviction when total cached shell bytes exceed max_cache_bytes
	var evicted: Array[String] = []
	var total_bytes: int = 0
	for k in entries.keys():
		total_bytes += int((entries[k] as Dictionary).get("byte_size", 0))
	while total_bytes > max_cache_bytes and entries.size() > 1:
		var oldest_sha: String = ""
		var oldest_ts: int = 9223372036854775807
		for k in entries.keys():
			if String(k) == clean_sha:
				continue
			var ts: int = int((entries[k] as Dictionary).get("last_access_ms", 0))
			if ts < oldest_ts:
				oldest_ts = ts
				oldest_sha = String(k)
		if oldest_sha.is_empty():
			break
		var ev_entry: Dictionary = entries[oldest_sha]
		var ev_path := String(ev_entry.get("path", ""))
		var ev_slug := String(ev_entry.get("slug", ""))
		total_bytes -= int(ev_entry.get("byte_size", 0))
		entries.erase(oldest_sha)
		if String(slug_map.get(ev_slug, "")) == oldest_sha:
			slug_map.erase(ev_slug)
		if not ev_path.is_empty():
			_packed_part_cache.erase(ev_path)
			DirAccess.remove_absolute(ProjectSettings.globalize_path(ev_path))
		evicted.append(oldest_sha)

	index_data["entries"] = entries
	index_data["slug_to_sha"] = slug_map
	_save_shell_lru_index(index_data, norm_dir)
	_packed_part_cache.erase(target_path)

	return {
		"ok": true,
		"slug": clean_slug,
		"sha256": clean_sha,
		"path": target_path,
		"byte_size": glb_bytes.size(),
		"total_cache_bytes": total_bytes,
		"evicted_shas": evicted,
	}


static func get_verified_cached_shell_path(
	part_spec: String,
	expected_sha256: String = "",
	cache_dir: String = SHELL_CACHE_DIR
) -> String:
	## Resolve a `shell:<slug>` path from bundled res:// OR user://shells/ LRU cache,
	## enforcing strict SHA-256 verification before load whenever `expected_sha256` is known!
	if not part_spec.begins_with("shell:"):
		return ""
	var slug := part_spec.substr(6).strip_edges().to_lower()
	if not is_safe_shell_slug(slug):
		return ""
	var clean_sha := expected_sha256.strip_edges().to_lower()
	var verify_sha: bool = not clean_sha.is_empty()
	if verify_sha and not is_valid_sha256_hex(clean_sha):
		return ""

	var norm_dir := cache_dir.trim_suffix("/")
	var candidates: Array[String] = [
		"res://assets/creatures/shells/%s.glb" % slug,
		"%s/%s.glb" % [norm_dir, slug],
	]
	for cand in candidates:
		if not FileAccess.file_exists(cand):
			continue
		if not verify_sha:
			return cand
		var bytes := FileAccess.get_file_as_bytes(cand)
		if bytes.size() <= MAX_SHELL_GLB_BYTES and _has_glb_magic(bytes) and compute_sha256_hex(bytes) == clean_sha:
			if cand.begins_with(norm_dir):
				var idx := _load_shell_lru_index(norm_dir)
				var entries: Dictionary = idx["entries"]
				if entries.has(clean_sha):
					(entries[clean_sha] as Dictionary)["last_access_ms"] = int(Time.get_unix_time_from_system() * 1000.0)
					_save_shell_lru_index(idx, norm_dir)
			return cand
		push_warning("Pipeline3BAssembler: SHA-256 verification failed for cached shell %s; refusing load" % cand)
	return ""


static func hot_swap_creature_shells(
	driver: RigDriver,
	torso_shell_spec: String,
	crest_shell_spec: String,
	torso_sha256: String = "",
	crest_sha256: String = "",
	cache_dir: String = SHELL_CACHE_DIR
) -> bool:
	## Live hot-swap newly downloaded / matured rigid Object-DNA `.glb` shells onto an
	## already-spawned creature in the 3D world with zero scene reload!
	if driver == null or driver.model_root == null:
		return false
	var skeleton := _find_skeleton(driver.model_root)
	if skeleton == null:
		return false

	var torso_path := get_verified_cached_shell_path(torso_shell_spec, torso_sha256, cache_dir)
	var crest_path := get_verified_cached_shell_path(crest_shell_spec, crest_sha256, cache_dir)
	if torso_path.is_empty() and crest_path.is_empty():
		return false

	var body_mat: ShaderMaterial = driver.body_material
	var dyn_shell_mat: ShaderMaterial = null
	if body_mat != null:
		if driver.template_archetype == "biped_hopper" or driver.template_archetype == "biped_neutral":
			body_mat.set_shader_parameter("shell_host_suppress_glaze", 1.0)
		dyn_shell_mat = body_mat.duplicate() as ShaderMaterial
		if dyn_shell_mat != null:
			dyn_shell_mat.set_shader_parameter("shell_host_suppress_glaze", 0.0)
			dyn_shell_mat.set_shader_parameter("dynamic_shell_mode", 1.0)

	var mat_use: Material = dyn_shell_mat if dyn_shell_mat != null else body_mat
	var swapped_any := false

	if not torso_path.is_empty():
		if driver.body_mode == "object_chassis" and driver.object_chassis_node != null and is_instance_valid(driver.object_chassis_node):
			var old_hero := driver.object_chassis_node.get_node_or_null("HeroObjectBodyMesh")
			var new_packed := _get_part_packed_scene(torso_path, true)
			if new_packed != null:
				var new_inst := new_packed.instantiate() as Node3D
				if new_inst != null:
					new_inst.name = "HeroObjectBodyMesh"
					if mat_use != null:
						_apply_material_recursive(new_inst, mat_use)
					if old_hero != null:
						driver.object_chassis_node.remove_child(old_hero)
						old_hero.queue_free()
					driver.object_chassis_node.add_child(new_inst)
					swapped_any = true
		else:
			for old_name in ["Attach_TorsoShell", "Attach_BackShell"]:
				var old_node := skeleton.get_node_or_null(old_name)
				if old_node != null:
					skeleton.remove_child(old_node)
					old_node.queue_free()
			var target_bone := "Socket_Torso_Shell" if skeleton.find_bone("Socket_Torso_Shell") >= 0 else "Socket_Back_Shell"
			var mount_cfg: Dictionary = _get_dynamic_torso_shell_mount(driver.template_archetype)
			var shell_offset: Vector3 = mount_cfg["offset"]
			var shell_scale: float = float(mount_cfg["scale"])
			if _mount_glb_part_on_bone(skeleton, target_bone, "Attach_TorsoShell", torso_path, mat_use, shell_scale, true, shell_offset, Vector3.ZERO):
				swapped_any = true

	if not crest_path.is_empty():
		var old_crest := skeleton.get_node_or_null("Attach_HeadCrest")
		if old_crest != null:
			skeleton.remove_child(old_crest)
			old_crest.queue_free()
		if _mount_glb_part_on_bone(skeleton, "Socket_Head_Crest", "Attach_HeadCrest", crest_path, mat_use, 1.30, true):
			swapped_any = true

	if swapped_any:
		# Sync driver's locked blueprint shell metadata & play juicy squash-and-stretch crystallization pop!
		if typeof(driver._locked_blueprint) == TYPE_DICTIONARY and not driver._locked_blueprint.is_empty():
			var morph: Dictionary = driver._locked_blueprint.get("morphology", {})
			var mparts: Dictionary = morph.get("modular_parts", {})
			if not torso_path.is_empty():
				mparts["back_shell"] = torso_shell_spec
			if not crest_path.is_empty():
				mparts["head_crest"] = crest_shell_spec
			morph["modular_parts"] = mparts
			if not torso_sha256.is_empty() or not crest_sha256.is_empty():
				var existing_hashes: Dictionary = morph.get("shell_hashes", {}) if typeof(morph.get("shell_hashes", null)) == TYPE_DICTIONARY else {}
				var merged_hashes: Dictionary = existing_hashes.duplicate(true)
				if not torso_sha256.is_empty():
					merged_hashes["torso_sha256"] = torso_sha256
				if not crest_sha256.is_empty():
					merged_hashes["crest_sha256"] = crest_sha256
				morph["shell_hashes"] = merged_hashes
			driver._locked_blueprint["morphology"] = morph
		if driver.has_method("trigger_squash_impulse"):
			driver.trigger_squash_impulse(0.24)
	return swapped_any


static func _load_glb_as_packed_scene(res_path: String, configure_loops: bool = false) -> PackedScene:
	if not _is_safe_glb_res_path(res_path):
		push_warning("Pipeline3BAssembler: rejected unsafe GLB path: %s" % res_path)
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = ERR_FILE_NOT_FOUND

	# Prefer buffer load so it works inside mobile .pck exports, user:// shells, AND desktop filesystems
	var bytes := FileAccess.get_file_as_bytes(res_path)
	if not bytes.is_empty():
		err = doc.append_from_buffer(bytes, "", state)
	if err != OK:
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			err = doc.append_from_file(abs_path, state)
	if err != OK:
		return null

	var generated_root := doc.generate_scene(state)
	if generated_root == null:
		return null

	if configure_loops:
		var ap := _find_animation_player(generated_root)
		if ap != null:
			for loop_anim in ["Idle_Breath", "Walk_Cycle"]:
				if ap.has_animation(loop_anim):
					var anim: Animation = ap.get_animation(loop_anim)
					if anim != null:
						anim.loop_mode = Animation.LOOP_LINEAR

	_set_owner_recursive(generated_root, generated_root)
	var packed := PackedScene.new()
	var pack_err := packed.pack(generated_root)
	generated_root.free()
	if pack_err != OK:
		return null
	return packed


static func _get_archetype_packed_scene(archetype: String, bypass_cache: bool = false) -> PackedScene:
	var resolved_arch: String = resolve_m1_rig(archetype)
	if not bypass_cache and _packed_template_cache.has(resolved_arch):
		return _packed_template_cache[resolved_arch] as PackedScene

	var res_path: String = ARCHETYPE_GLB_PATHS[resolved_arch]
	var packed := _load_glb_as_packed_scene(res_path, true)
	if packed == null and resolved_arch == "biped_neutral":
		push_warning("Pipeline3BAssembler: biped_neutral_template.glb absent at %s; falling back to biped_hopper_template.glb" % res_path)
		return _get_archetype_packed_scene("biped_hopper", bypass_cache)
	if packed == null:
		push_error("Pipeline3BAssembler: GLTF load failed for %s" % res_path)
		return null

	if not bypass_cache:
		_packed_template_cache[resolved_arch] = packed
	return packed


static func _get_part_packed_scene(res_path: String, bypass_cache: bool = false) -> PackedScene:
	if res_path.is_empty():
		return null
	if not bypass_cache and _packed_part_cache.has(res_path):
		return _packed_part_cache[res_path] as PackedScene

	var packed := _load_glb_as_packed_scene(res_path, false)
	if packed != null and not bypass_cache:
		_packed_part_cache[res_path] = packed
	return packed


static func _resolve_dynamic_shell_path(part_spec: String) -> String:
	if not part_spec.begins_with("shell:"):
		return ""
	var slug := part_spec.substr(6).strip_edges()
	if not is_safe_shell_slug(slug):
		push_warning("Pipeline3BAssembler: rejected invalid dynamic shell slug: %s" % slug)
		return ""
	var res_candidate := "res://assets/creatures/shells/%s.glb" % slug
	if FileAccess.file_exists(res_candidate):
		return res_candidate
	var user_candidate := "user://shells/%s.glb" % slug
	if FileAccess.file_exists(user_candidate):
		return user_candidate
	return ""


static func assemble_creature(
	blueprint: Dictionary,
	theme_rim_tint: Color = Color(0.812, 0.902, 1.0),
	bypass_template_cache: bool = false
) -> RigDriver:
	var taxonomy: Dictionary = blueprint.get("taxonomy", {})
	var morphology: Dictionary = blueprint.get("morphology", {})
	var uniforms: Dictionary = blueprint.get("shader_uniforms", {})
	var anatomy_slots: Dictionary = blueprint.get("anatomy_slots", {})
	var template_arch: String = resolve_template_archetype(taxonomy, morphology.get("modular_parts", {}), anatomy_slots)

	var packed := _get_archetype_packed_scene(template_arch, bypass_template_cache)
	if packed == null:
		return null

	var model_root := packed.instantiate() as Node3D
	if model_root == null:
		return null
	model_root.name = "ModelRoot"

	var driver := RigDriver.new()
	driver.name = String(blueprint.get("display_name", "ScanmonCreature"))
	driver.template_archetype = template_arch
	driver.add_child(model_root)
	driver.model_root = model_root

	# Discover Skeleton3D, Body, Eyes, AnimationPlayer
	var skeleton := _find_skeleton(model_root)
	var body_mesh := _find_mesh_by_name(model_root, "Body")
	var eyes_mesh := _find_mesh_by_name(model_root, "Eyes")
	var anim_player := _find_animation_player(model_root)

	driver.body_mesh = body_mesh
	driver.eyes_mesh = eyes_mesh
	driver.anim_player = anim_player

	# 1. Apply all 6 morphology blendshapes to both Body and Eyes (ZERO parent bone shear!)
	var bs_dict: Dictionary = morphology.get("blendshapes", {})
	var applied_bs: Dictionary = {}
	for bs_name in REQUIRED_BLENDSHAPES:
		var weight: float = clampf(float(bs_dict.get(bs_name, 0.0)), 0.0, 1.0)
		applied_bs[bs_name] = weight
		if body_mesh != null:
			var b_idx: int = body_mesh.find_blend_shape_by_name(bs_name)
			if b_idx >= 0:
				body_mesh.set_blend_shape_value(b_idx, weight)
		if eyes_mesh != null:
			var e_idx: int = eyes_mesh.find_blend_shape_by_name(bs_name)
			if e_idx >= 0:
				eyes_mesh.set_blend_shape_value(e_idx, weight)

	# 2. Uniform root scale matching blueprint height_m against colliders.json template rest height
	var colliders_db := load_colliders_db()
	var arch_col: Dictionary = colliders_db.get("archetypes", {}).get(template_arch, {})
	if arch_col.is_empty():
		arch_col = colliders_db.get("archetypes", {}).get(resolve_m1_rig(String(taxonomy.get("rig_archetype", "quadruped"))), {})
	var root_cap: Dictionary = arch_col.get("root_capsule", {})
	var rest_height_m: float = float(root_cap.get("height_m", 1.0))
	var target_height_m: float = clampf(float(morphology.get("height_m", rest_height_m)), 0.4, 2.4)
	var uniform_scale: float = target_height_m / maxf(rest_height_m, 0.1)
	driver.uniform_scale = uniform_scale
	model_root.scale = Vector3.ONE * uniform_scale

	# 3. Bind static Mobile-safe stylized PBR shader with exact blueprint shader_uniforms (+ Mythic/Epic iridescence!)
	var shader_variant: String = String(uniforms.get("shader_variant", "ceramic_mineral"))
	var effective_uniforms: Dictionary = uniforms
	var effective_rim_tint: Color = theme_rim_tint
	var bp_rarity_tier: String = String(taxonomy.get("rarity_tier", blueprint.get("combat_budget", {}).get("rarity_tier", "common"))).strip_edges().to_lower()
	if bp_rarity_tier == "mythic":
		effective_uniforms = uniforms.duplicate(true)
		effective_uniforms["iridescence_weight"] = maxf(float(uniforms.get("iridescence_weight", 0.0)), 0.88)
		effective_uniforms["rim_strength"] = maxf(float(uniforms.get("rim_strength", 0.28)), 0.56)
		effective_rim_tint = Color("#FFE394")
	elif bp_rarity_tier == "epic":
		effective_uniforms = uniforms.duplicate(true)
		effective_uniforms["iridescence_weight"] = maxf(float(uniforms.get("iridescence_weight", 0.0)), 0.42)
		effective_uniforms["rim_strength"] = maxf(float(uniforms.get("rim_strength", 0.28)), 0.44)
		effective_rim_tint = theme_rim_tint.lerp(Color("#D8B4FE"), 0.45)
	var body_mat := build_creature_shader_material(effective_uniforms, effective_rim_tint)
	driver.body_material = body_mat
	if body_mesh != null and body_mat != null:
		body_mesh.material_override = body_mat

	# Preserve packed 256x256 stylized glossy iris/pupil/dual-catchlight texture from Blender GLB
	# with gentle self-illumination so expressive eyes never go dull in studio shadow
	if eyes_mesh != null:
		var modular: Dictionary = morphology.get("modular_parts", {})
		var eye_style: String = String(modular.get("eye_style", "eyes_warm_bead"))
		var has_packed_eye_tex := false
		if eyes_mesh.mesh != null and eyes_mesh.mesh.get_surface_count() > 0:
			var base_mat := eyes_mesh.get_active_material(0)
			if base_mat is BaseMaterial3D and (base_mat as BaseMaterial3D).albedo_texture != null:
				has_packed_eye_tex = true
				var dup := (base_mat as BaseMaterial3D).duplicate() as BaseMaterial3D
				dup.roughness = 0.06
				dup.clearcoat_enabled = true
				dup.clearcoat = 0.88
				dup.clearcoat_roughness = 0.04
				dup.emission_enabled = true
				dup.emission_texture = dup.albedo_texture
				dup.emission = Color.WHITE
				var is_optic_glow: bool = (template_arch == "floating_construct" or eye_style.contains("visor"))
				dup.emission_energy_multiplier = 0.36 if is_optic_glow else 0.14
				eyes_mesh.material_override = dup
		if not has_packed_eye_tex:
			eyes_mesh.material_override = _build_eye_material(eye_style, uniforms)

	# 4. Mount Blender-compiled sculpted `.glb` modular parts OR Object-Is-The-Body Chassis!
	var species_id_lower: String = String(blueprint.get("species_id", "")).strip_edges().to_lower()
	var body_mode_str: String = String(morphology.get("body_mode", "")).strip_edges().to_lower()
	if body_mode_str.is_empty():
		body_mode_str = "object_chassis" if OBJECT_CHASSIS_SPECIES_DEFAULTS.has(species_id_lower) else "host_rig"
	var modular_parts: Dictionary = morphology.get("modular_parts", {})
	var shell_hashes: Dictionary = morphology.get("shell_hashes", {}) if typeof(morphology.get("shell_hashes", null)) == TYPE_DICTIONARY else {}
	var has_dyn_shell: bool = (
		String(modular_parts.get("back_shell", "")).begins_with("shell:")
		or String(modular_parts.get("head_crest", "")).begins_with("shell:")
		or String(anatomy_slots.get("back", "")).begins_with("shell:")
		or String(anatomy_slots.get("crest", "")).begins_with("shell:")
	)
	var use_object_chassis: bool = (body_mode_str == "object_chassis" and has_dyn_shell and skeleton != null)
	if use_object_chassis:
		var mounted_ok := _assemble_object_chassis_body(
			driver,
			skeleton,
			blueprint,
			morphology,
			modular_parts,
			shell_hashes,
			body_mat,
			template_arch,
			bypass_template_cache
		)
		if mounted_ok:
			# Suppress generic host torso & head 100% - the Scanned Object IS the Body!
			if body_mesh != null:
				body_mesh.visible = false
			if eyes_mesh != null:
				eyes_mesh.visible = false
			driver.body_mode = "object_chassis"
		else:
			use_object_chassis = false

	if not use_object_chassis and skeleton != null and body_mat != null:
		if has_dyn_shell and (template_arch == "biped_hopper" or template_arch == "biped_neutral"):
			body_mat.set_shader_parameter("shell_host_suppress_glaze", 1.0)
		_attach_modular_socket_parts(skeleton, modular_parts, body_mat, template_arch, bypass_template_cache, shell_hashes)

	# 5. Build root capsule specification & attach non-sheared reference collider
	var cap_center_arr: Array = root_cap.get("center_m", [0.0, rest_height_m * 0.5, 0.0])
	var scaled_radius: float = float(root_cap.get("radius_m", 0.3)) * uniform_scale
	var scaled_height: float = maxf(rest_height_m * uniform_scale, scaled_radius * 2.0 + 0.02)
	var scaled_center := Vector3(
		float(cap_center_arr[0]) * uniform_scale,
		float(cap_center_arr[1]) * uniform_scale,
		float(cap_center_arr[2]) * uniform_scale
	)
	var capsule_spec: Dictionary = {
		"archetype": template_arch,
		"uniform_scale": uniform_scale,
		"radius_m": scaled_radius,
		"height_m": scaled_height,
		"center_m": [scaled_center.x, scaled_center.y, scaled_center.z],
		"shader_variant": shader_variant,
	}

	# Note: `capsule_spec` carries exact collision capsule metrics for controllers
	# without spawning unused per-creature `Area3D` Jolt hurtboxes (saves 24-30+ Jolt areas).

	# 5b. Grounded soft vertex-feathered ArrayMesh contact shadow (ZERO raw primitives!)
	var c_shadow := _make_creature_contact_shadow(clampf(scaled_radius * 1.48, 0.34, 0.78))
	if c_shadow != null:
		driver.add_child(c_shadow)

	# 5c. True 3-Stage Physical Evolution ArrayMesh Upgrades (Stage II Tempered / Stage III Ascended, 0 raw primitives!)
	driver.set_base_uniform_scale(uniform_scale)
	var evo_stage: int = clampi(int(taxonomy.get("evolution_stage", blueprint.get("combat_budget", {}).get("evolution_stage", 1))), 1, 3)
	driver.apply_evolution_stage_visuals(evo_stage, blueprint)

	# 6. Lock identity immutably
	driver.lock_identity(blueprint, applied_bs, capsule_spec)
	return driver


static func _make_creature_contact_shadow(radius_m: float) -> MeshInstance3D:
	if _creature_shadow_mesh_cache == null:
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		var colors := PackedColorArray()
		var indices := PackedInt32Array()
		var segs := 20
		verts.append(Vector3.ZERO)
		norms.append(Vector3.UP)
		colors.append(Color(0.03, 0.04, 0.07, 0.42))
		var step: float = TAU / float(segs)
		for i in range(segs):
			var a: float = float(i) * step
			verts.append(Vector3(cos(a) * 0.56, 0.0, sin(a) * 0.56))
			norms.append(Vector3.UP)
			colors.append(Color(0.03, 0.04, 0.07, 0.20))
		for i in range(segs):
			var a: float = float(i) * step
			verts.append(Vector3(cos(a), 0.0, sin(a)))
			norms.append(Vector3.UP)
			colors.append(Color(0.03, 0.04, 0.07, 0.0))
		for i in range(segs):
			var ni: int = (i + 1) % segs
			indices.append(0)
			indices.append(1 + ni)
			indices.append(1 + i)
			var r1a: int = 1 + i
			var r1b: int = 1 + ni
			var r2a: int = 1 + segs + i
			var r2b: int = 1 + segs + ni
			indices.append(r1a)
			indices.append(r1b)
			indices.append(r2b)
			indices.append(r1a)
			indices.append(r2b)
			indices.append(r2a)
		var arrs: Array = []
		arrs.resize(Mesh.ARRAY_MAX)
		arrs[Mesh.ARRAY_VERTEX] = verts
		arrs[Mesh.ARRAY_NORMAL] = norms
		arrs[Mesh.ARRAY_COLOR] = colors
		arrs[Mesh.ARRAY_INDEX] = indices
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs)
		_creature_shadow_mesh_cache = am

	if _creature_shadow_mat_cache == null:
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		_creature_shadow_mat_cache = sm

	var mi := MeshInstance3D.new()
	mi.name = "CreatureContactShadow"
	mi.mesh = _creature_shadow_mesh_cache
	mi.material_override = _creature_shadow_mat_cache
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0.0, 0.012, 0.0)
	mi.scale = Vector3(radius_m, 1.0, radius_m)
	return mi


static func build_creature_shader_material(
	uniforms: Dictionary,
	theme_rim_tint: Color = Color(0.812, 0.902, 1.0)
) -> ShaderMaterial:
	var variant: String = String(uniforms.get("shader_variant", "ceramic_mineral"))
	var sh := _load_shader(variant)
	if sh == null:
		return null

	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("albedo_primary", _rgb_array_to_color(uniforms.get("albedo_primary_rgb", [0.7, 0.5, 0.4])))
	mat.set_shader_parameter("albedo_secondary", _rgb_array_to_color(uniforms.get("albedo_secondary_rgb", [0.85, 0.8, 0.72])))
	mat.set_shader_parameter("accent_color", _rgb_array_to_color(uniforms.get("accent_rgb", [0.5, 0.35, 0.25])))
	mat.set_shader_parameter("rim_tint", theme_rim_tint)
	mat.set_shader_parameter("roughness_base", float(uniforms.get("roughness", 0.5)))
	mat.set_shader_parameter("metallic_base", float(uniforms.get("metallic", 0.0)))
	mat.set_shader_parameter("rim_strength", float(uniforms.get("rim_strength", 0.28)))
	mat.set_shader_parameter("sheen_weight", float(uniforms.get("sheen_weight", 0.1)))
	mat.set_shader_parameter("iridescence_weight", float(uniforms.get("iridescence_weight", 0.0)))
	mat.set_shader_parameter("sss_weight", float(uniforms.get("sss_weight", 0.12)))
	mat.set_shader_parameter("patina_wear", float(uniforms.get("patina_wear", 0.2)))
	var pat_str: String = String(uniforms.get("pattern_kind", "solid"))
	mat.set_shader_parameter("pattern_kind", int(PATTERN_KIND_TO_INT.get(pat_str, 0)))
	mat.set_shader_parameter("pattern_scale", float(uniforms.get("pattern_scale", 4.0)))
	return mat


static func _build_eye_material(eye_style: String, uniforms: Dictionary) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.08
	mat.metallic = 0.05
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.9
	mat.clearcoat_roughness = 0.05
	match eye_style:
		"eyes_amber_visor":
			mat.albedo_color = Color(0.16, 0.14, 0.12)
			mat.emission_enabled = true
			mat.emission = Color(0.95, 0.72, 0.24)
			mat.emission_energy_multiplier = 0.85
		"eyes_button_warm":
			mat.albedo_color = Color(0.14, 0.11, 0.10)
			mat.roughness = 0.28
		_:
			var accent := _rgb_array_to_color(uniforms.get("accent_rgb", [0.25, 0.18, 0.14]))
			mat.albedo_color = accent.darkened(0.68)
	return mat


static func _apply_material_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for c in node.get_children():
		_apply_material_recursive(c, mat)


static func _mount_glb_part_on_bone(
	skeleton: Skeleton3D,
	bone_name: String,
	attach_name: String,
	glb_path: String,
	part_mat: Material,
	part_scale: float = 1.0,
	bypass_cache: bool = false,
	local_offset: Vector3 = Vector3.ZERO,
	local_rot_deg: Vector3 = Vector3.ZERO
) -> bool:
	if skeleton.find_bone(bone_name) < 0 or glb_path.is_empty():
		return false
	var packed := _get_part_packed_scene(glb_path, bypass_cache)
	if packed == null:
		return false
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return false
	inst.position = local_offset
	inst.rotation_degrees = local_rot_deg
	inst.scale = Vector3.ONE * part_scale
	if part_mat != null:
		_apply_material_recursive(inst, part_mat)

	var attach := BoneAttachment3D.new()
	attach.name = attach_name
	attach.bone_name = bone_name
	attach.add_child(inst)
	skeleton.add_child(attach)
	return true


static func _resolve_head_crest_glb(crest_name: String, expected_sha256: String = "") -> String:
	var dyn := get_verified_cached_shell_path(crest_name, expected_sha256)
	if not dyn.is_empty():
		return dyn
	if MODULAR_PART_GLB_PATHS.has(crest_name):
		return MODULAR_PART_GLB_PATHS[crest_name]
	if crest_name.contains("antenna") or crest_name.contains("coil") or crest_name.contains("copper"):
		return MODULAR_PART_GLB_PATHS["crest_copper_antenna"]
	if crest_name.contains("tuft") or crest_name.contains("stitch") or crest_name.contains("plush"):
		return MODULAR_PART_GLB_PATHS["crest_plush_tuft"]
	if crest_name.contains("facet") or crest_name.contains("crown") or crest_name.contains("prism"):
		return MODULAR_PART_GLB_PATHS["crest_facet_crown"]
	return MODULAR_PART_GLB_PATHS["crest_glaze_rim"]


static func _resolve_back_shell_glb(shell_name: String, expected_sha256: String = "") -> String:
	var dyn := get_verified_cached_shell_path(shell_name, expected_sha256)
	if not dyn.is_empty():
		return dyn
	if MODULAR_PART_GLB_PATHS.has(shell_name):
		return MODULAR_PART_GLB_PATHS[shell_name]
	if shell_name.contains("coil") or shell_name.contains("helical"):
		return MODULAR_PART_GLB_PATHS["shell_helical_coil"]
	if shell_name.contains("quilted") or shell_name.contains("bolster") or shell_name.contains("plush"):
		return MODULAR_PART_GLB_PATHS["shell_quilted_bolster"]
	if shell_name.contains("prism") or shell_name.contains("fin") or shell_name.contains("facet") or shell_name.contains("crystal"):
		return MODULAR_PART_GLB_PATHS["shell_prism_fin"]
	return MODULAR_PART_GLB_PATHS["shell_vessel_handle"]


static func _resolve_tail_tip_glb(tail_name: String) -> String:
	var dyn := get_verified_cached_shell_path(tail_name, "")
	if not dyn.is_empty():
		return dyn
	if MODULAR_PART_GLB_PATHS.has(tail_name):
		return MODULAR_PART_GLB_PATHS[tail_name]
	if tail_name.contains("crystal") or tail_name.contains("spike") or tail_name.contains("prism") or tail_name.contains("lens") or tail_name.contains("pendulum"):
		return MODULAR_PART_GLB_PATHS["tail_crystal_spike"]
	if tail_name.contains("spark") or tail_name.contains("prong") or tail_name.contains("coil"):
		return MODULAR_PART_GLB_PATHS["tail_spark_prong"]
	return MODULAR_PART_GLB_PATHS["tail_glaze_plume"]


static func _attach_modular_socket_parts(
	skeleton: Skeleton3D,
	modular_parts: Dictionary,
	body_mat: ShaderMaterial,
	template_arch: String,
	bypass_cache: bool = false,
	shell_hashes: Dictionary = {}
) -> void:
	# Build dedicated 3-zone ShaderMaterial for Compounding Species dynamic `"shell:"` parts (reading baked COLOR_0 RGBA!)
	var dyn_shell_mat: ShaderMaterial = null
	var any_dyn_shell: bool = (
		String(modular_parts.get("head_crest", "")).begins_with("shell:")
		or String(modular_parts.get("back_shell", "")).begins_with("shell:")
	)
	if any_dyn_shell and body_mat != null:
		dyn_shell_mat = body_mat.duplicate() as ShaderMaterial
		if dyn_shell_mat != null:
			dyn_shell_mat.set_shader_parameter("shell_host_suppress_glaze", 0.0)
			dyn_shell_mat.set_shader_parameter("dynamic_shell_mode", 1.0)

	# 1. Head Crest (sculpted Blender GLB or Compounding Species dynamic `"shell:<slug>"`)
	var crest_name: String = String(modular_parts.get("head_crest", ""))
	if not crest_name.is_empty():
		var crest_is_dyn := crest_name.begins_with("shell:")
		var crest_sha: String = String(shell_hashes.get("crest_sha256", "")) if crest_is_dyn else ""
		var crest_glb := _resolve_head_crest_glb(crest_name, crest_sha)
		var crest_mat: Material = dyn_shell_mat if (crest_is_dyn and dyn_shell_mat != null) else body_mat
		_mount_glb_part_on_bone(skeleton, "Socket_Head_Crest", "Attach_HeadCrest", crest_glb, crest_mat, 1.30 if crest_is_dyn else 0.92, bypass_cache)

	# 2. Back / Torso Shell
	var shell_name: String = String(modular_parts.get("back_shell", ""))
	if not shell_name.is_empty():
		var is_dynamic_shell := shell_name.begins_with("shell:")
		var torso_sha: String = String(shell_hashes.get("torso_sha256", "")) if is_dynamic_shell else ""
		var shell_glb := _resolve_back_shell_glb(shell_name, torso_sha)
		if is_dynamic_shell:
			var target_bone := "Socket_Torso_Shell" if skeleton.find_bone("Socket_Torso_Shell") >= 0 else "Socket_Back_Shell"
			var mount_cfg: Dictionary = _get_dynamic_torso_shell_mount(template_arch)
			var shell_offset: Vector3 = mount_cfg["offset"]
			var shell_scale: float = float(mount_cfg["scale"])
			var shell_mat: Material = dyn_shell_mat if dyn_shell_mat != null else body_mat
			_mount_glb_part_on_bone(skeleton, target_bone, "Attach_TorsoShell", shell_glb, shell_mat, shell_scale, bypass_cache, shell_offset, Vector3.ZERO)
		else:
			# Subtle refined scale on biped_hopper so Kilnmug's integrated open ceramic mug handle stays hero!
			var shell_sc: float = 0.82 if template_arch == "biped_hopper" else 0.95
			_mount_glb_part_on_bone(skeleton, "Socket_Back_Shell", "Attach_BackShell", shell_glb, body_mat, shell_sc, bypass_cache)

	# 3. Tail Tip (sculpted Blender GLB or Compounding Species dynamic `"shell:<slug>"`)
	var tail_name: String = String(modular_parts.get("tail_tip", ""))
	if not tail_name.is_empty():
		var tail_glb := _resolve_tail_tip_glb(tail_name)
		_mount_glb_part_on_bone(skeleton, "Socket_Tail_Tip", "Attach_TailTip", tail_glb, body_mat, 0.92, bypass_cache)


static func _get_dynamic_torso_shell_mount(template_arch: String) -> Dictionary:
	## Tuned per-archetype torso shell clearance so compositional shells NEVER bury
	## inside the host torso (especially quadruped's Y=0.682 spine above Socket Y=0.471).
	match template_arch:
		"biped_neutral":
			return {"offset": Vector3(0.0, 0.10, -0.17), "scale": 1.48}
		"biped_hopper":
			return {"offset": Vector3(0.0, 0.14, -0.24), "scale": 1.48}
		"quadruped":
			return {"offset": Vector3(0.0, 0.28, 0.02), "scale": 1.72}
		_:
			return {"offset": Vector3(0.0, 0.16, 0.0), "scale": 1.48}


# =============================================================================
# "Object-Is-The-Body" Assembler (Hero Object Chassis + 8 Faces + 5 Limbs)
# =============================================================================

static func _attach_model_space_part_to_bone(
	skeleton: Skeleton3D,
	bone_name: String,
	attach_name: String,
	part_node: Node3D,
	desired_model_xform: Transform3D
) -> BoneAttachment3D:
	## Mounts `part_node` onto `bone_name` such that at skeleton rest pose it lands at the
	## EXACT upright `desired_model_xform` in ModelRoot space (ground y=0, +Y up, +Z forward!),
	## while smoothly following all skeletal animations (`Idle_Breath`, `Walk_Cycle`, `Attack_Strike`).
	var b_idx: int = skeleton.find_bone(bone_name)
	var resolved_bone: String = bone_name
	if b_idx < 0:
		for fb in ["Pelvis", "Spine", "Socket_Torso_Shell", "Root"]:
			var fb_idx: int = skeleton.find_bone(fb)
			if fb_idx >= 0:
				b_idx = fb_idx
				resolved_bone = fb
				break
	if b_idx < 0 and skeleton.get_bone_count() > 0:
		b_idx = 0
		resolved_bone = skeleton.get_bone_name(0)
	if b_idx < 0:
		part_node.free()
		return null
	var rest_global: Transform3D = skeleton.get_bone_global_rest(b_idx)
	part_node.transform = rest_global.affine_inverse() * desired_model_xform
	var attach := BoneAttachment3D.new()
	attach.name = attach_name
	attach.bone_name = resolved_bone
	attach.add_child(part_node)
	skeleton.add_child(attach)
	return attach


static func _assemble_object_chassis_body(
	driver: RigDriver,
	skeleton: Skeleton3D,
	blueprint: Dictionary,
	morphology: Dictionary,
	modular_parts: Dictionary,
	shell_hashes: Dictionary,
	body_mat: ShaderMaterial,
	template_arch: String,
	bypass_cache: bool = false
) -> bool:
	var back_spec: String = String(modular_parts.get("back_shell", ""))
	var crest_spec: String = String(modular_parts.get("head_crest", ""))
	var torso_sha: String = String(shell_hashes.get("torso_sha256", "")) if back_spec.begins_with("shell:") else ""
	var crest_sha: String = String(shell_hashes.get("crest_sha256", "")) if crest_spec.begins_with("shell:") else ""
	var torso_path: String = _resolve_back_shell_glb(back_spec, torso_sha)
	if torso_path.is_empty():
		return false

	var torso_packed := _get_part_packed_scene(torso_path, bypass_cache)
	if torso_packed == null:
		return false
	var torso_inst := torso_packed.instantiate() as Node3D
	if torso_inst == null:
		return false
	torso_inst.name = "HeroObjectBodyMesh"

	var species_id: String = String(blueprint.get("species_id", "")).to_lower()
	var sp_def: Dictionary = OBJECT_CHASSIS_SPECIES_DEFAULTS.get(species_id, {})

	# Keep crisp authored 3-zone palette on our upgraded Object-Chassis hero species
	var dyn_shell_mat: ShaderMaterial = null
	if body_mat != null:
		dyn_shell_mat = body_mat.duplicate() as ShaderMaterial
		if dyn_shell_mat != null:
			dyn_shell_mat.set_shader_parameter("shell_host_suppress_glaze", 0.0)
			dyn_shell_mat.set_shader_parameter("dynamic_shell_mode", 1.0)
			if sp_def.has("albedo_override"):
				var pal: Array = sp_def["albedo_override"]
				if pal.size() >= 3:
					dyn_shell_mat.set_shader_parameter("albedo_primary", pal[0])
					dyn_shell_mat.set_shader_parameter("albedo_secondary", pal[1])
					dyn_shell_mat.set_shader_parameter("accent_color", pal[2])
			_apply_material_recursive(torso_inst, dyn_shell_mat)

	var face_arch: String = String(morphology.get("face_archetype", sp_def.get("face_archetype", "glowing_slot_eyes"))).strip_edges().to_lower()
	if not FACE_ARCHETYPE_GLB_PATHS.has(face_arch):
		face_arch = "glowing_slot_eyes"
	var limb_kit: String = String(morphology.get("limb_kit", sp_def.get("limb_kit", "stubby_mechanical_feet"))).strip_edges().to_lower()
	var chassis_scale: float = clampf(float(morphology.get("chassis_scale", sp_def.get("chassis_scale", 2.45))), 1.4, 3.2)

	# Compute exact centerpiece vertical height above ground (y=0) matched to the limb kit!
	var chassis_y: float = 0.48
	match limb_kit:
		"floating_orbit_parts":
			chassis_y = 0.58
			driver.is_floating_chassis = true
		"wheel_truck_legs":
			chassis_y = 0.34
		"ceramic_pot_feet":
			chassis_y = 0.36
		"braided_cord_limbs":
			chassis_y = 0.46
		_:
			chassis_y = 0.45

	# Mount Hero Object Body container onto Spine_Core (`Socket_Torso_Shell` -> fallback `Spine`)
	var spine_bone: String = "Socket_Torso_Shell"
	if skeleton.find_bone(spine_bone) < 0:
		spine_bone = "Spine"
	var chassis_pivot := Node3D.new()
	chassis_pivot.name = "ObjectChassisRoot"
	chassis_pivot.add_child(torso_inst)

	# 1. Mount Top Crest via `Attach_HeadCrest` on the same `Spine_Core` bone (100% locked to the Hero Object Body
	#    so toast pops from toaster & bonsai tree grows from pot, while preserving legacy `Attach_HeadCrest` contract!)
	var crest_inst_for_attach: Node3D = null
	var crest_model_xform := Transform3D.IDENTITY
	if not crest_spec.is_empty():
		var crest_path := _resolve_head_crest_glb(crest_spec, crest_sha)
		if not crest_path.is_empty():
			var crest_packed := _get_part_packed_scene(crest_path, bypass_cache)
			if crest_packed != null:
				var crest_inst := crest_packed.instantiate() as Node3D
				if crest_inst != null:
					crest_inst.name = "ObjectChassisCrest"
					var c_off: Vector3 = sp_def.get("crest_offset", Vector3(0.0, 0.18, 0.0))
					var c_sc: float = float(sp_def.get("crest_scale", 0.95))
					if dyn_shell_mat != null:
						_apply_material_recursive(crest_inst, dyn_shell_mat)
					crest_inst_for_attach = crest_inst
					crest_model_xform = Transform3D(
						Basis.from_scale(Vector3.ONE * (chassis_scale * c_sc)),
						Vector3(c_off.x * chassis_scale, chassis_y + c_off.y * chassis_scale, c_off.z * chassis_scale)
					)

	# 2. Mount Object-Integrated Expressive Face directly onto the front (+Z) of the Hero Object Body!
	var face_path: String = FACE_ARCHETYPE_GLB_PATHS[face_arch]
	var face_packed := _get_part_packed_scene(face_path, bypass_cache)
	if face_packed != null:
		var face_inst := face_packed.instantiate() as Node3D
		if face_inst != null:
			face_inst.name = "Attach_ObjectFace"
			var fm: Variant = sp_def.get("face_mount", morphology.get("face_mount", null))
			var f_off := Vector3(0.0, 0.03, 0.13)
			var f_rot := Vector3.ZERO
			var f_sc: float = 0.94
			if typeof(fm) == TYPE_DICTIONARY:
				var fm_d := fm as Dictionary
				var off_arr: Array = fm_d.get("offset", [0.0, 0.03, 0.13])
				if off_arr.size() >= 3:
					f_off = Vector3(float(off_arr[0]), float(off_arr[1]), float(off_arr[2]))
				var rot_arr: Array = fm_d.get("rot_deg", [0.0, 0.0, 0.0])
				if rot_arr.size() >= 3:
					f_rot = Vector3(float(rot_arr[0]), float(rot_arr[1]), float(rot_arr[2]))
				f_sc = clampf(float(fm_d.get("scale", 0.94)), 0.4, 2.2)
			face_inst.position = f_off
			face_inst.rotation_degrees = f_rot
			face_inst.scale = Vector3.ONE * f_sc
			chassis_pivot.add_child(face_inst)
			driver.object_face_node = face_inst

	# 3. Mount Floating Orbit Companion Parts if `floating_orbit_parts` (ZERO legs!)
	if limb_kit == "floating_orbit_parts":
		var orbit_root := Node3D.new()
		orbit_root.name = "OrbitPartsRoot"
		chassis_pivot.add_child(orbit_root)
		driver.orbit_parts_root = orbit_root
		var is_instrument: bool = (face_arch == "acoustic_fhole_eyes" or species_id.contains("scroll") or species_id.contains("strum"))
		if is_instrument:
			var bow_packed := _get_part_packed_scene(LIMB_KIT_GLB_PATHS["floating_orbit_bow"], bypass_cache)
			if bow_packed != null:
				var bow_inst := bow_packed.instantiate() as Node3D
				if bow_inst != null:
					bow_inst.name = "OrbitViolinBow"
					bow_inst.scale = Vector3.ONE * 0.62
					orbit_root.add_child(bow_inst)
		else:
			var ring_packed := _get_part_packed_scene(LIMB_KIT_GLB_PATHS["floating_orbit_ring"], bypass_cache)
			if ring_packed != null:
				for oi in range(2):
					var ring_inst := ring_packed.instantiate() as Node3D
					if ring_inst != null:
						ring_inst.name = "OrbitHorologyRing_%d" % oi
						ring_inst.scale = Vector3.ONE * 0.56
						orbit_root.add_child(ring_inst)

	var desired_chassis_xform := Transform3D(Basis.from_scale(Vector3.ONE * chassis_scale), Vector3(0.0, chassis_y, 0.0))
	var attach_body := _attach_model_space_part_to_bone(skeleton, spine_bone, "Attach_TorsoShell", chassis_pivot, desired_chassis_xform)
	if attach_body == null:
		chassis_pivot.queue_free()
		if crest_inst_for_attach != null:
			crest_inst_for_attach.queue_free()
		return false
	if crest_inst_for_attach != null:
		_attach_model_space_part_to_bone(skeleton, spine_bone, "Attach_HeadCrest", crest_inst_for_attach, crest_model_xform)

	driver.object_chassis_node = chassis_pivot
	driver.face_archetype = face_arch
	driver.limb_kit = limb_kit

	# 4. Mount Object-Matched Modular Limb Kit onto skeleton leg/arm bones (SKIP if floating_orbit_parts -> ZERO legs!)
	if limb_kit != "floating_orbit_parts":
		_attach_object_chassis_limbs(skeleton, limb_kit, template_arch, bypass_cache)

	return true


static func _attach_object_chassis_limbs(
	skeleton: Skeleton3D,
	limb_kit: String,
	template_arch: String,
	bypass_cache: bool = false
) -> void:
	var has_quad_bones: bool = (skeleton.find_bone("Leg_FL_Lower") >= 0 and skeleton.find_bone("Leg_BR_Lower") >= 0)
	var has_biped_bones: bool = (skeleton.find_bone("Leg_L_Lower") >= 0 and skeleton.find_bone("Leg_R_Lower") >= 0)

	match limb_kit:
		"wheel_truck_legs":
			var p_truck := _get_part_packed_scene(LIMB_KIT_GLB_PATHS["wheel_truck_leg"], bypass_cache)
			if p_truck == null:
				return
			var leg_l_fallback: String = "Leg_L_Lower" if has_biped_bones else "Pelvis"
			var leg_r_fallback: String = "Leg_R_Lower" if has_biped_bones else "Pelvis"
			var placements: Array = [
				{"bone": "Leg_FL_Lower" if has_quad_bones else leg_l_fallback, "name": "Attach_TruckLeg_FL", "pos": Vector3(-0.19, 0.0, 0.24)},
				{"bone": "Leg_FR_Lower" if has_quad_bones else leg_r_fallback, "name": "Attach_TruckLeg_FR", "pos": Vector3(0.19, 0.0, 0.24)},
				{"bone": "Leg_BL_Lower" if has_quad_bones else leg_l_fallback, "name": "Attach_TruckLeg_BL", "pos": Vector3(-0.19, 0.0, -0.24)},
				{"bone": "Leg_BR_Lower" if has_quad_bones else leg_r_fallback, "name": "Attach_TruckLeg_BR", "pos": Vector3(0.19, 0.0, -0.24)},
			]
			for pl in placements:
				var inst := p_truck.instantiate() as Node3D
				if inst != null:
					_attach_model_space_part_to_bone(skeleton, pl["bone"], pl["name"], inst, Transform3D(Basis.from_scale(Vector3.ONE * 1.15), pl["pos"]))

		"ceramic_pot_feet":
			var p_pot := _get_part_packed_scene(LIMB_KIT_GLB_PATHS["ceramic_pot_foot"], bypass_cache)
			if p_pot == null:
				return
			var pot_l_fb: String = "Leg_L_Lower" if has_biped_bones else "Pelvis"
			var pot_r_fb: String = "Leg_R_Lower" if has_biped_bones else "Pelvis"
			var placements_pot: Array = [
				{"bone": "Leg_FL_Lower" if has_quad_bones else pot_l_fb, "name": "Attach_PotFoot_FL", "pos": Vector3(-0.22, 0.0, 0.18)},
				{"bone": "Leg_FR_Lower" if has_quad_bones else pot_r_fb, "name": "Attach_PotFoot_FR", "pos": Vector3(0.22, 0.0, 0.18)},
				{"bone": "Leg_BL_Lower" if has_quad_bones else pot_l_fb, "name": "Attach_PotFoot_BL", "pos": Vector3(-0.22, 0.0, -0.18)},
				{"bone": "Leg_BR_Lower" if has_quad_bones else pot_r_fb, "name": "Attach_PotFoot_BR", "pos": Vector3(0.22, 0.0, -0.18)},
			]
			for pl in placements_pot:
				var inst := p_pot.instantiate() as Node3D
				if inst != null:
					_attach_model_space_part_to_bone(skeleton, pl["bone"], pl["name"], inst, Transform3D(Basis.from_scale(Vector3.ONE * 1.25), pl["pos"]))

		"braided_cord_limbs":
			var p_leg := _get_part_packed_scene(LIMB_KIT_GLB_PATHS["braided_cord_leg"], bypass_cache)
			var p_arm := _get_part_packed_scene(LIMB_KIT_GLB_PATHS["braided_cord_arm"], bypass_cache)
			if p_leg != null:
				var leg_l_bone: String = "Leg_L_Lower" if has_biped_bones else "Leg_FL_Lower"
				var leg_r_bone: String = "Leg_R_Lower" if has_biped_bones else "Leg_FR_Lower"
				var ll := p_leg.instantiate() as Node3D
				var lr := p_leg.instantiate() as Node3D
				if ll != null:
					_attach_model_space_part_to_bone(skeleton, leg_l_bone, "Attach_CordLeg_L", ll, Transform3D(Basis.from_scale(Vector3.ONE * 1.24), Vector3(-0.14, 0.0, 0.0)))
				if lr != null:
					_attach_model_space_part_to_bone(skeleton, leg_r_bone, "Attach_CordLeg_R", lr, Transform3D(Basis.from_scale(Vector3.ONE * 1.24), Vector3(0.14, 0.0, 0.0)))
			if p_arm != null:
				var arm_l_bone: String = "Arm_L_Lower" if skeleton.find_bone("Arm_L_Lower") >= 0 else ("Socket_Torso_Shell" if skeleton.find_bone("Socket_Torso_Shell") >= 0 else "Spine")
				var arm_r_bone: String = "Arm_R_Lower" if skeleton.find_bone("Arm_R_Lower") >= 0 else arm_l_bone
				var al := p_arm.instantiate() as Node3D
				var ar := p_arm.instantiate() as Node3D
				if al != null:
					var bl := Basis.from_euler(Vector3(0.0, PI * 0.85, 0.0)).scaled(Vector3.ONE * 1.05)
					_attach_model_space_part_to_bone(skeleton, arm_l_bone, "Attach_CordArm_L", al, Transform3D(bl, Vector3(-0.22, 0.44, 0.03)))
				if ar != null:
					var br := Basis.from_euler(Vector3(0.0, -PI * 0.15, 0.0)).scaled(Vector3.ONE * 1.05)
					_attach_model_space_part_to_bone(skeleton, arm_r_bone, "Attach_CordArm_R", ar, Transform3D(br, Vector3(0.22, 0.44, 0.03)))

		_:
			# stubby_mechanical_feet (2 sturdy feet for upright bipeds, 2 wider for stout quadrupeds)
			var p_mech := _get_part_packed_scene(LIMB_KIT_GLB_PATHS["stubby_mechanical_foot"], bypass_cache)
			if p_mech == null:
				return
			var leg_l_b: String = "Leg_L_Lower" if has_biped_bones else ("Leg_FL_Lower" if has_quad_bones else "Pelvis")
			var leg_r_b: String = "Leg_R_Lower" if has_biped_bones else ("Leg_FR_Lower" if has_quad_bones else "Pelvis")
			var fl := p_mech.instantiate() as Node3D
			var fr := p_mech.instantiate() as Node3D
			var sc: float = 1.28 if template_arch != "quadruped" else 1.22
			if fl != null:
				_attach_model_space_part_to_bone(skeleton, leg_l_b, "Attach_MechFoot_L", fl, Transform3D(Basis.from_scale(Vector3.ONE * sc), Vector3(-0.15, 0.0, 0.0)))
			if fr != null:
				_attach_model_space_part_to_bone(skeleton, leg_r_b, "Attach_MechFoot_R", fr, Transform3D(Basis.from_scale(Vector3.ONE * sc), Vector3(0.15, 0.0, 0.0)))


static func _rgb_array_to_color(arr: Array) -> Color:
	if arr.size() < 3:
		return Color(0.7, 0.7, 0.7)
	return Color(float(arr[0]), float(arr[1]), float(arr[2]), 1.0)


static func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for c in node.get_children():
		var found := _find_skeleton(c)
		if found != null:
			return found
	return null


static func _find_mesh_by_name(node: Node, target_name: String) -> MeshInstance3D:
	if node is MeshInstance3D and node.name == target_name:
		return node as MeshInstance3D
	for c in node.get_children():
		var found := _find_mesh_by_name(c, target_name)
		if found != null:
			return found
	return null


static func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c in node.get_children():
		var found := _find_animation_player(c)
		if found != null:
			return found
	return null
