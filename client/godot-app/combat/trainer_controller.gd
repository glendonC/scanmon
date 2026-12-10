class_name TrainerController
extends Node3D
## Playable Custom Human Hero Trainer Avatar & Third-Person / Synchro Controller ().
##
## Mounts the verified sculpted `hero_trainer.glb` rig (1.72 m tall, grounded at y = 0.000 m,
## facing +Z, 15 meshes, 12 materials, 7 NLA animations) with ZERO raw Godot primitives:
##   - Static reusable `apply_trainer_appearance(rig_root, profile)` cloning materials per
##     instance so local Trainer, Trainer Creator 3D Studio, and RemotePeerAvatar never cross-mutate.
##   - 5 Hair/Headgear styles, 5 Outfit silhouettes, 5 Editorial City Colorways, 4 Skin Tones,
##     and 3 Leica Scanner finishes.
##   - Grounded vertex-feathered `ArrayMesh` contact shadow + expanding `ArrayMesh` optical
##     aperture deploy arc ring VFX.
##   - Smooth animation state machine (`Idle` <-> `Walk` <-> `Sprint` + `Toss_Deploy`,
##     `Command_Point`, `Camera_Aim`, `Cheer`) with rhythmic `footstep_triggered` signal.
##   - Seamless Trainer Command Mode (default) <-> Direct Synchro Mode (`[V]`) management
##     alongside `PlayerController`.

const HERO_TRAINER_GLB_PATH: String = "res://assets/creatures/trainer/hero_trainer.glb"

const CONTROL_TRAINER: String = "trainer"
const CONTROL_SYNCHRO: String = "synchro"

const TRAINER_HEIGHT_M: float = 1.72
const TRAINER_CAMERA_TARGET_Y: float = 1.48
const TRAINER_CAMERA_SPRING_LEN: float = 5.4
const SYNCHRO_CAMERA_TARGET_Y: float = 1.05
const SYNCHRO_CAMERA_SPRING_LEN: float = 6.2

const HAIR_ORDER: PackedStringArray = ["beanie", "cap", "bob", "waves", "ponytail"]
const HAIR_MESH_MAP: Dictionary = {
	"beanie": "Hair_Beanie",
	"cap": "Hair_Cap",
	"bob": "Hair_Bob",
	"waves": "Hair_Waves",
	"ponytail": "Hair_Ponytail",
}
const HAIR_LABELS: Dictionary = {
	"beanie": "BEANIE",
	"cap": "CAP",
	"bob": "BOB",
	"waves": "WAVES",
	"ponytail": "PONYTAIL",
}

const OUTFIT_ORDER: PackedStringArray = ["parka", "bomber", "trench", "tech_vest", "varsity"]
const OUTFIT_MESH_MAP: Dictionary = {
	"parka": "Outfit_Parka",
	"bomber": "Outfit_Bomber",
	"trench": "Outfit_Trench",
	"tech_vest": "Outfit_TechVest",
	"varsity": "Outfit_Varsity",
}
const OUTFIT_LABELS: Dictionary = {
	"parka": "PARKA",
	"bomber": "BOMBER",
	"trench": "TRENCH",
	"tech_vest": "TECH VEST",
	"varsity": "VARSITY",
}

const COLORWAY_ORDER: PackedStringArray = [
	"soho_terracotta",
	"shibuya_indigo",
	"mayfair_trench",
	"hongdae_charcoal",
	"chelsea_emerald",
]

const COLORWAYS: Dictionary = {
	"soho_terracotta": {
		"id": "soho_terracotta",
		"label": "SoHo Terracotta",
		"short": "SOHO",
		"jacket_primary": Color("#C85A3A"),
		"jacket_accent": Color("#EDE6DA"),
		"pants": Color("#2B364A"),
		"shoes": Color("#B85035"),
		"shoe_sole": Color("#EFEAE1"),
		"hair": Color("#2B1F1B"),
		"stage_top": Color("#D97A5B"),
		"stage_bot": Color("#B7573A"),
	},
	"shibuya_indigo": {
		"id": "shibuya_indigo",
		"label": "Shibuya Indigo",
		"short": "SHIBUYA",
		"jacket_primary": Color("#274F9E"),
		"jacket_accent": Color("#7ED4F8"),
		"pants": Color("#1F242E"),
		"shoes": Color("#E9ECF2"),
		"shoe_sole": Color("#2D3545"),
		"hair": Color("#151821"),
		"stage_top": Color("#446CC0"),
		"stage_bot": Color("#25458E"),
	},
	"mayfair_trench": {
		"id": "mayfair_trench",
		"label": "Mayfair Trench",
		"short": "MAYFAIR",
		"jacket_primary": Color("#B88B4E"),
		"jacket_accent": Color("#7E2532"),
		"pants": Color("#222B3D"),
		"shoes": Color("#5C232A"),
		"shoe_sole": Color("#2A1D1B"),
		"hair": Color("#543627"),
		"stage_top": Color("#C89F66"),
		"stage_bot": Color("#9B723E"),
	},
	"hongdae_charcoal": {
		"id": "hongdae_charcoal",
		"label": "Hongdae Charcoal",
		"short": "HONGDAE",
		"jacket_primary": Color("#242834"),
		"jacket_accent": Color("#E5A436"),
		"pants": Color("#373D4A"),
		"shoes": Color("#B82B3A"),
		"shoe_sole": Color("#E7E3DC"),
		"hair": Color("#4A4458"),
		"stage_top": Color("#484E5E"),
		"stage_bot": Color("#282C38"),
	},
	"chelsea_emerald": {
		"id": "chelsea_emerald",
		"label": "Chelsea Emerald",
		"short": "CHELSEA",
		"jacket_primary": Color("#2B7A68"),
		"jacket_accent": Color("#F1ECE1"),
		"pants": Color("#263042"),
		"shoes": Color("#C76130"),
		"shoe_sole": Color("#EDE8DD"),
		"hair": Color("#543627"),
		"stage_top": Color("#3D927E"),
		"stage_bot": Color("#226455"),
	},
}

const SKIN_TONES: Array[Dictionary] = [
	{"id": "warm_ivory", "label": "Warm Ivory", "color": Color("#EAC5AA")},
	{"id": "golden_honey", "label": "Golden Honey", "color": Color("#D59F76")},
	{"id": "rich_caramel", "label": "Rich Caramel", "color": Color("#A66E49")},
	{"id": "deep_espresso", "label": "Deep Espresso", "color": Color("#6B422B")},
]

const SCANNER_ORDER: PackedStringArray = ["leica_silver", "matte_black", "brass_heritage"]
const SCANNER_FINISHES: Dictionary = {
	"leica_silver": {
		"id": "leica_silver",
		"label": "Leica Silver",
		"short": "SILVER",
		"body_color": Color("#D4D8DF"),
		"metallic": 0.85,
		"roughness": 0.24,
		"accent_color": Color("#191C22"),
		"accent_metallic": 0.16,
		"accent_roughness": 0.62,
		"amber_color": Color("#E8A838"),
	},
	"matte_black": {
		"id": "matte_black",
		"label": "Matte Black",
		"short": "MATTE BLACK",
		"body_color": Color("#1D2129"),
		"metallic": 0.45,
		"roughness": 0.42,
		"accent_color": Color("#D95232"),
		"accent_metallic": 0.20,
		"accent_roughness": 0.36,
		"amber_color": Color("#E65C39"),
	},
	"brass_heritage": {
		"id": "brass_heritage",
		"label": "Brass Heritage",
		"short": "BRASS",
		"body_color": Color("#C69B4B"),
		"metallic": 0.88,
		"roughness": 0.26,
		"accent_color": Color("#3B261C"),
		"accent_metallic": 0.12,
		"accent_roughness": 0.68,
		"amber_color": Color("#F5C362"),
	},
}

const DEFAULT_PROFILE: Dictionary = {
	"callsign": "GLENDON",
	"hair_style": "waves",
	"outfit_style": "parka",
	"colorway_id": "soho_terracotta",
	"skin_tone_idx": 1,
	"scanner_finish": "leica_silver",
}

const LOOPING_CLIPS: PackedStringArray = ["Idle", "Walk", "Sprint", "Camera_Aim"]
const CANONICAL_ANIMATIONS: PackedStringArray = [
	"Idle",
	"Walk",
	"Sprint",
	"Toss_Deploy",
	"Command_Point",
	"Camera_Aim",
	"Cheer",
]

signal footstep_triggered(surface_kind: String)
signal control_mode_changed(new_mode: String)
signal profile_updated(profile: Dictionary)
signal action_triggered(clip_name: String)

static var _packed_trainer_cache: PackedScene = null

var _profile: Dictionary = DEFAULT_PROFILE.duplicate(true)
var _control_mode: String = CONTROL_TRAINER
var _surface_kind: String = "stone"

var _rig_root: Node3D = null
var _anim_player: AnimationPlayer = null
var _contact_shadow: MeshInstance3D = null

# Expanding optical aperture arc ring VFX (100% ArrayMesh, 0 raw primitives!)
var _deploy_arc_ring: MeshInstance3D = null
var _deploy_arc_mat: StandardMaterial3D = null
var _deploy_arc_active: bool = false
var _deploy_arc_elapsed: float = 0.0
var _deploy_arc_duration: float = 0.56
var _deploy_arc_start_world: Vector3 = Vector3.ZERO
var _deploy_arc_end_world: Vector3 = Vector3.ZERO

# Locomotion & Action State Machine
var _current_clip: String = ""
var _action_timer: float = 0.0
var _action_clip: String = ""
var _camera_aim_active: bool = false
var _visual_yaw: float = 0.0
var _prev_visual_yaw: float = 0.0
var _bank_roll: float = 0.0
var _punch_anim_timer: float = 0.0
var _punch_anim_duration: float = 0.24
var _punch_combo_step: int = 1
var _footstep_accum: float = 0.65
var _synchro_sideline_world: Vector3 = Vector3.ZERO
var _has_synchro_sideline: bool = false

# Phase 2 Wind-Whipped Flowing 6-Link Secondary-Motion Trainer Scarf (Pure ArrayMesh, 0 Primitives!)
var _scarf_root: Node3D = null
var _scarf_links: Array[Node3D] = []
var _scarf_mat: StandardMaterial3D = null
var _scarf_phase: float = 0.0
var _scarf_smooth_speed: float = 0.0
var _scarf_smooth_turn: float = 0.0
var _scarf_smooth_vy: float = 0.0

# Optional weak binding to PlayerController for zero-breakage mode sync
var _bound_player: Node3D = null


static func clear_caches() -> void:
	_packed_trainer_cache = null


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		_set_owner_recursive(child, owner_root)


static func _find_animation_player(node: Node) -> AnimationPlayer:
	if node == null:
		return null
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


static func _get_packed_trainer_scene() -> PackedScene:
	if _packed_trainer_cache != null:
		return _packed_trainer_cache

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = ERR_FILE_NOT_FOUND

	var bytes := FileAccess.get_file_as_bytes(HERO_TRAINER_GLB_PATH)
	if not bytes.is_empty():
		err = doc.append_from_buffer(bytes, "", state)
	if err != OK:
		var abs_path := ProjectSettings.globalize_path(HERO_TRAINER_GLB_PATH)
		if FileAccess.file_exists(abs_path):
			err = doc.append_from_file(abs_path, state)
	if err != OK:
		push_error("TrainerController: Failed to load %s (err=%d)" % [HERO_TRAINER_GLB_PATH, err])
		return null

	var generated := doc.generate_scene(state)
	if generated == null:
		push_error("TrainerController: GLTFDocument.generate_scene failed for %s" % HERO_TRAINER_GLB_PATH)
		return null

	var ap := _find_animation_player(generated)
	if ap != null:
		for clip_name in ap.get_animation_list():
			var anim: Animation = ap.get_animation(clip_name)
			if anim != null:
				if LOOPING_CLIPS.has(String(clip_name)):
					anim.loop_mode = Animation.LOOP_LINEAR
				else:
					anim.loop_mode = Animation.LOOP_NONE

	_set_owner_recursive(generated, generated)
	var packed := PackedScene.new()
	var pack_err := packed.pack(generated)
	generated.free()
	if pack_err != OK:
		push_error("TrainerController: Failed to pack hero_trainer.glb scene (err=%d)" % pack_err)
		return null

	_packed_trainer_cache = packed
	return _packed_trainer_cache


static func instantiate_trainer_rig() -> Node3D:
	var packed := _get_packed_trainer_scene()
	if packed == null:
		return null
	var rig := packed.instantiate() as Node3D
	if rig == null:
		return null
	rig.name = "HeroTrainerRig"
	return rig


static func _resolve_hair_id(raw_id: String) -> String:
	var key := raw_id.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
	if HAIR_MESH_MAP.has(key):
		return key
	match key:
		"high_ponytail", "pony":
			return "ponytail"
		"layered_waves", "classic_short", "short":
			return "waves"
		"architectural_bob":
			return "bob"
		"knit_beanie":
			return "beanie"
		"baseball_cap", "field_cap":
			return "cap"
		_:
			return "waves"


static func _resolve_outfit_id(raw_id: String) -> String:
	var key := raw_id.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
	if OUTFIT_MESH_MAP.has(key):
		return key
	match key:
		"field_parka", "street_jacket", "jacket":
			return "parka"
		"flight_bomber":
			return "bomber"
		"soho_trench", "coat":
			return "trench"
		"techvest", "tokyo_tech_vest", "vest":
			return "tech_vest"
		"hongdae_varsity":
			return "varsity"
		_:
			return "parka"


static func _resolve_colorway_id(raw_id: String) -> String:
	var key := raw_id.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
	if COLORWAYS.has(key):
		return key
	match key:
		"soho", "terracotta":
			return "soho_terracotta"
		"shibuya", "indigo", "soho_navy", "cobalt":
			return "shibuya_indigo"
		"mayfair", "trench", "camel":
			return "mayfair_trench"
		"hongdae", "charcoal", "obsidian":
			return "hongdae_charcoal"
		"chelsea", "emerald", "teal":
			return "chelsea_emerald"
		_:
			return "soho_terracotta"


static func _resolve_scanner_id(raw_id: String) -> String:
	var key := raw_id.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
	if SCANNER_FINISHES.has(key):
		return key
	match key:
		"silver":
			return "leica_silver"
		"leica_matte_black", "black":
			return "matte_black"
		"brass", "heritage_brass":
			return "brass_heritage"
		_:
			return "leica_silver"


static func sanitize_profile(profile: Dictionary) -> Dictionary:
	var clean: Dictionary = DEFAULT_PROFILE.duplicate(true)
	if profile.is_empty():
		return clean
	var cs: String = String(profile.get("callsign", clean["callsign"])).strip_edges()
	if not cs.is_empty():
		clean["callsign"] = cs.left(20)
	clean["hair_style"] = _resolve_hair_id(String(profile.get("hair_style", clean["hair_style"])))
	clean["outfit_style"] = _resolve_outfit_id(String(profile.get("outfit_style", clean["outfit_style"])))
	clean["colorway_id"] = _resolve_colorway_id(String(profile.get("colorway_id", clean["colorway_id"])))
	clean["skin_tone_idx"] = clampi(int(profile.get("skin_tone_idx", clean["skin_tone_idx"])), 0, SKIN_TONES.size() - 1)
	clean["scanner_finish"] = _resolve_scanner_id(String(profile.get("scanner_finish", clean["scanner_finish"])))
	return clean


static func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node == null:
		return
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_meshes(child, out)


static func apply_trainer_appearance(rig_root: Node3D, profile: Dictionary) -> void:
	## Static reusable appearance applier for local Trainer, Trainer Creator Studio & RemotePeerAvatar.
	## Toggles exactly 1 hair mesh + 1 outfit mesh and clones materials per rig instance so tinting
	## one trainer NEVER mutates another!
	if rig_root == null or not is_instance_valid(rig_root):
		return

	var clean := sanitize_profile(profile)
	var target_hair_node: String = String(HAIR_MESH_MAP[clean["hair_style"]])
	var target_outfit_node: String = String(OUTFIT_MESH_MAP[clean["outfit_style"]])
	var cw: Dictionary = COLORWAYS[clean["colorway_id"]]
	var skin_col: Color = SKIN_TONES[int(clean["skin_tone_idx"])]["color"]
	var sc: Dictionary = SCANNER_FINISHES[clean["scanner_finish"]]

	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(rig_root, meshes)

	var mat_map: Dictionary = {}
	if rig_root.has_meta("_trainer_inst_materials"):
		var existing: Variant = rig_root.get_meta("_trainer_inst_materials")
		if typeof(existing) == TYPE_DICTIONARY:
			mat_map = existing as Dictionary

	for mi in meshes:
		var mname: String = String(mi.name)
		if mname.begins_with("Scarf"):
			continue
		if mname.begins_with("Hair_"):
			mi.visible = (mname == target_hair_node)
		elif mname.begins_with("Outfit_"):
			mi.visible = (mname == target_outfit_node)
		else:
			mi.visible = true

		if mi.mesh == null:
			continue
		var surf_count: int = mi.mesh.get_surface_count()
		for s_idx in range(surf_count):
			var base_mat: Material = mi.mesh.surface_get_material(s_idx)
			if base_mat == null:
				base_mat = mi.get_active_material(s_idx)
			if base_mat == null:
				continue
			var mat_key: String = String(base_mat.resource_name)
			if mat_key.is_empty():
				mat_key = "%s_surf_%d" % [mname, s_idx]

			var inst_mat: StandardMaterial3D = null
			if mat_map.has(mat_key) and mat_map[mat_key] is StandardMaterial3D:
				inst_mat = mat_map[mat_key] as StandardMaterial3D
			else:
				if base_mat is StandardMaterial3D:
					inst_mat = (base_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				else:
					inst_mat = StandardMaterial3D.new()
				inst_mat.resource_name = mat_key
				mat_map[mat_key] = inst_mat

			mi.set_surface_override_material(s_idx, inst_mat)

	# Apply curated editorial palette + crisp stylized Fresnel rim lighting onto cloned instance materials
	if mat_map.has("Mat_Trainer_Skin"):
		var m := mat_map["Mat_Trainer_Skin"] as StandardMaterial3D
		m.albedo_color = skin_col
		m.roughness = 0.62
		m.metallic = 0.0
		m.rim_enabled = true
		m.rim = 0.24
		m.rim_tint = 0.55
	if mat_map.has("Mat_Trainer_Hair"):
		var m := mat_map["Mat_Trainer_Hair"] as StandardMaterial3D
		m.albedo_color = cw["hair"]
		m.roughness = 0.52
		m.metallic = 0.04
		m.rim_enabled = true
		m.rim = 0.30
		m.rim_tint = 0.45
	if mat_map.has("Mat_Trainer_Jacket_Primary"):
		var m := mat_map["Mat_Trainer_Jacket_Primary"] as StandardMaterial3D
		m.albedo_color = cw["jacket_primary"]
		m.roughness = 0.66
		m.metallic = 0.04
		m.rim_enabled = true
		m.rim = 0.28
		m.rim_tint = 0.52
	if mat_map.has("Mat_Trainer_Jacket_Accent"):
		var m := mat_map["Mat_Trainer_Jacket_Accent"] as StandardMaterial3D
		m.albedo_color = cw["jacket_accent"]
		m.roughness = 0.58
		m.metallic = 0.05
		m.rim_enabled = true
		m.rim = 0.24
		m.rim_tint = 0.50
	if mat_map.has("Mat_Trainer_Pants"):
		var m := mat_map["Mat_Trainer_Pants"] as StandardMaterial3D
		m.albedo_color = cw["pants"]
		m.roughness = 0.74
		m.metallic = 0.02
		m.rim_enabled = true
		m.rim = 0.22
		m.rim_tint = 0.48
	if mat_map.has("Mat_Trainer_Shoes"):
		var m := mat_map["Mat_Trainer_Shoes"] as StandardMaterial3D
		m.albedo_color = cw["shoes"]
		m.roughness = 0.52
		m.metallic = 0.05
		m.rim_enabled = true
		m.rim = 0.20
		m.rim_tint = 0.45
	if mat_map.has("Mat_Trainer_ShoeSole"):
		var m := mat_map["Mat_Trainer_ShoeSole"] as StandardMaterial3D
		m.albedo_color = cw["shoe_sole"]
		m.roughness = 0.72
		m.metallic = 0.0
	if mat_map.has("Mat_Trainer_Eyes"):
		var m := mat_map["Mat_Trainer_Eyes"] as StandardMaterial3D
		m.roughness = 0.12
		m.clearcoat_enabled = true
		m.clearcoat = 0.85
		m.clearcoat_roughness = 0.06
	if mat_map.has("Mat_Scanner_Body"):
		var m := mat_map["Mat_Scanner_Body"] as StandardMaterial3D
		m.albedo_color = sc["body_color"]
		m.metallic = float(sc["metallic"])
		m.roughness = float(sc["roughness"])
	if mat_map.has("Mat_Scanner_Accent"):
		var m := mat_map["Mat_Scanner_Accent"] as StandardMaterial3D
		m.albedo_color = sc["accent_color"]
		m.metallic = float(sc["accent_metallic"])
		m.roughness = float(sc["accent_roughness"])
	if mat_map.has("Mat_Scanner_Lens"):
		var m := mat_map["Mat_Scanner_Lens"] as StandardMaterial3D
		m.albedo_color = Color("#121A26")
		m.metallic = 0.28
		m.roughness = 0.06
		m.clearcoat_enabled = true
		m.clearcoat = 0.95
		m.clearcoat_roughness = 0.04
	if mat_map.has("Mat_Scanner_Amber"):
		var m := mat_map["Mat_Scanner_Amber"] as StandardMaterial3D
		var amb_col: Color = sc["amber_color"]
		m.albedo_color = amb_col
		m.emission_enabled = true
		m.emission = amb_col
		m.emission_energy_multiplier = 0.95

	rig_root.set_meta("_trainer_inst_materials", mat_map)
	rig_root.set_meta("_trainer_profile", clean)


# =============================================================================
# Reusable Procedural ArrayMesh Builders (ZERO Raw Godot Primitives!)
# =============================================================================

static func build_contact_shadow_mesh(
	radius_x: float = 0.44,
	radius_z: float = 0.36,
	segments: int = 24
) -> ArrayMesh:
	## Soft concentric dark oval contact shadow built strictly with ArrayMesh + vertex alpha falloff.
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	var center_col := Color(0.03, 0.04, 0.06, 0.44)
	var mid_col := Color(0.03, 0.04, 0.06, 0.22)
	var edge_col := Color(0.03, 0.04, 0.06, 0.0)

	# Vertex 0: center
	verts.append(Vector3.ZERO)
	norms.append(Vector3.UP)
	colors.append(center_col)

	var step: float = TAU / float(segments)
	# Ring 1 (inner-mid: 55% radius) -> indices 1..segments
	for i in range(segments):
		var a: float = float(i) * step
		verts.append(Vector3(cos(a) * radius_x * 0.55, 0.0, sin(a) * radius_z * 0.55))
		norms.append(Vector3.UP)
		colors.append(mid_col)

	# Ring 2 (outer feathered edge: 100% radius) -> indices (segments+1)..(2*segments)
	for i in range(segments):
		var a: float = float(i) * step
		verts.append(Vector3(cos(a) * radius_x, 0.0, sin(a) * radius_z))
		norms.append(Vector3.UP)
		colors.append(edge_col)

	# Inner fan triangles
	for i in range(segments):
		var n_i: int = (i + 1) % segments
		indices.append(0)
		indices.append(1 + n_i)
		indices.append(1 + i)

	# Outer feathered quad strip
	for i in range(segments):
		var n_i: int = (i + 1) % segments
		var r1_a: int = 1 + i
		var r1_b: int = 1 + n_i
		var r2_a: int = 1 + segments + i
		var r2_b: int = 1 + segments + n_i
		indices.append(r1_a)
		indices.append(r1_b)
		indices.append(r2_b)
		indices.append(r1_a)
		indices.append(r2_b)
		indices.append(r2_a)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func build_contact_shadow_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


static func build_aperture_ring_mesh(
	inner_radius: float = 0.42,
	outer_radius: float = 0.50,
	segments: int = 36,
	band_height: float = 0.015
) -> ArrayMesh:
	## Precision Leica optical aperture ring (100% procedural ArrayMesh, zero TorusMesh!).
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var indices := PackedInt32Array()

	var step: float = TAU / float(segments)
	for i in range(segments + 1):
		var a: float = float(i) * step
		var ca: float = cos(a)
		var sa: float = sin(a)
		verts.append(Vector3(ca * inner_radius, band_height * 0.5, sa * inner_radius))
		norms.append(Vector3.UP)
		verts.append(Vector3(ca * outer_radius, -band_height * 0.5, sa * outer_radius))
		norms.append(Vector3.UP)

	for i in range(segments):
		var b: int = i * 2
		indices.append(b)
		indices.append(b + 2)
		indices.append(b + 1)
		indices.append(b + 1)
		indices.append(b + 2)
		indices.append(b + 3)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func is_raw_primitive_mesh(m: Mesh) -> bool:
	return (
		m is BoxMesh
		or m is SphereMesh
		or m is CylinderMesh
		or m is CapsuleMesh
		or m is PrismMesh
		or m is TorusMesh
		or m is PlaneMesh
		or m is QuadMesh
	)


static func subtree_has_raw_primitives(node: Node) -> bool:
	if node == null:
		return false
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null and is_raw_primitive_mesh(mi.mesh):
				return true
		for child in cur.get_children():
			stack.append(child)
	return false


# =============================================================================
# Instance Lifecycle & Initialization
# =============================================================================

func initialize(profile: Dictionary = {}) -> bool:
	_profile = sanitize_profile(profile)
	_build_or_reset_visuals()
	if _rig_root == null:
		return false
	apply_trainer_appearance(_rig_root, _profile)
	_play_clip("Idle", 0.0, 1.0)
	profile_updated.emit(get_trainer_profile())
	return true


func _build_or_reset_visuals() -> void:
	if _rig_root != null and is_instance_valid(_rig_root):
		if _rig_root.get_parent() != null:
			_rig_root.get_parent().remove_child(_rig_root)
		_rig_root.free()
		_rig_root = null
		_anim_player = null

	_rig_root = instantiate_trainer_rig()
	if _rig_root != null:
		add_child(_rig_root)
		_anim_player = _find_animation_player(_rig_root)
		_build_wind_scarf(_rig_root)

	if _contact_shadow == null or not is_instance_valid(_contact_shadow):
		_contact_shadow = MeshInstance3D.new()
		_contact_shadow.name = "TrainerContactShadow"
		_contact_shadow.mesh = build_contact_shadow_mesh(0.44, 0.36, 24)
		_contact_shadow.material_override = build_contact_shadow_material()
		_contact_shadow.position = Vector3(0.0, 0.012, 0.0)
		_contact_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_contact_shadow)

	if _deploy_arc_ring == null or not is_instance_valid(_deploy_arc_ring):
		_deploy_arc_ring = MeshInstance3D.new()
		_deploy_arc_ring.name = "OpticalApertureDeployRing"
		_deploy_arc_ring.mesh = build_aperture_ring_mesh(0.40, 0.48, 36, 0.016)
		_deploy_arc_mat = StandardMaterial3D.new()
		_deploy_arc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_deploy_arc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_deploy_arc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_deploy_arc_mat.albedo_color = Color(0.851, 0.322, 0.196, 0.0)
		_deploy_arc_mat.emission_enabled = true
		_deploy_arc_mat.emission = Color("#D95232")
		_deploy_arc_mat.emission_energy_multiplier = 2.6
		_deploy_arc_ring.material_override = _deploy_arc_mat
		_deploy_arc_ring.visible = false
		_deploy_arc_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_deploy_arc_ring)


func bind_player_controller(player_node: Node3D) -> void:
	_bound_player = player_node
	_apply_player_binding_state()


func set_trainer_profile(profile: Dictionary) -> Dictionary:
	var merged: Dictionary = _profile.duplicate(true)
	for k in profile.keys():
		merged[k] = profile[k]
	_profile = sanitize_profile(merged)
	if _rig_root != null and is_instance_valid(_rig_root):
		apply_trainer_appearance(_rig_root, _profile)
		_sync_scarf_color_to_profile()
	var snap := get_trainer_profile()
	profile_updated.emit(snap)
	return snap


func get_trainer_profile() -> Dictionary:
	return _profile.duplicate(true)


func get_rig_root() -> Node3D:
	return _rig_root


func set_surface_kind(surface_kind: String) -> void:
	var norm := surface_kind.strip_edges().to_lower()
	if norm in ["stone", "wet_cobble", "grass"]:
		_surface_kind = norm
	else:
		_surface_kind = "stone"


func get_desired_camera_frame() -> Dictionary:
	if _control_mode == CONTROL_TRAINER:
		return {
			"target_y": TRAINER_CAMERA_TARGET_Y,
			"spring_len": TRAINER_CAMERA_SPRING_LEN,
		}
	return {
		"target_y": SYNCHRO_CAMERA_TARGET_Y,
		"spring_len": SYNCHRO_CAMERA_SPRING_LEN,
	}


func set_control_mode(mode: String) -> void:
	var norm: String = CONTROL_SYNCHRO if mode.strip_edges().to_lower() == CONTROL_SYNCHRO else CONTROL_TRAINER
	var changed: bool = (norm != _control_mode)
	_control_mode = norm

	if _control_mode == CONTROL_SYNCHRO:
		# Park human trainer cleanly on the sidewalk nearby watching & cheering/pointing!
		var base_pos := _get_world_pos()
		var fwd := Vector3(sin(_visual_yaw), 0.0, cos(_visual_yaw))
		var left := Vector3(-fwd.z, 0.0, fwd.x)
		_synchro_sideline_world = base_pos - fwd * 1.8 + left * 1.65
		_has_synchro_sideline = true
		if _action_timer <= 0.0:
			_play_clip("Idle", 0.14, 1.0)
	else:
		_has_synchro_sideline = false

	_apply_player_binding_state()
	if changed:
		control_mode_changed.emit(_control_mode)


func get_control_mode() -> String:
	return _control_mode


func _apply_player_binding_state() -> void:
	if _bound_player == null or not is_instance_valid(_bound_player):
		return
	var p_rig: Variant = _bound_player.get("rig_driver")
	if p_rig is Node3D and is_instance_valid(p_rig):
		(p_rig as Node3D).visible = (_control_mode == CONTROL_SYNCHRO)


# =============================================================================
# Animation State Machine & Actions
# =============================================================================

func get_animation_names() -> PackedStringArray:
	if _anim_player != null and is_instance_valid(_anim_player):
		return _anim_player.get_animation_list()
	return PackedStringArray()


func get_current_animation() -> String:
	return _current_clip


func play_action(clip_name: String, duration_s: float = 0.85) -> bool:
	if _anim_player == null or not is_instance_valid(_anim_player):
		return false
	if not _anim_player.has_animation(clip_name):
		return false
	_action_clip = clip_name
	_action_timer = maxf(0.15, duration_s)
	_play_clip(clip_name, 0.08, 1.0, true)
	action_triggered.emit(clip_name)
	return true


func trigger_toss_deploy(target_world_pos: Vector3) -> void:
	_face_world_point(target_world_pos)
	play_action("Toss_Deploy", 0.85)
	_start_deploy_aperture_arc(target_world_pos)


func trigger_command_point(target_world_pos: Vector3) -> void:
	_face_world_point(target_world_pos)
	play_action("Command_Point", 0.78)


func trigger_human_punch(combo_step: int, target_world_pos: Vector3 = Vector3.ZERO) -> void:
	## Snappy 3-hit human martial-arts punch ("HUSS! HUSS! HUSS!!") with hip/shoulder torque snap & forward lean!
	if target_world_pos.length_squared() > 0.001:
		_face_world_point(target_world_pos)
	_punch_combo_step = clampi(combo_step, 1, 3)
	_punch_anim_duration = 0.28 if _punch_combo_step == 3 else 0.21
	_punch_anim_timer = _punch_anim_duration
	play_action("Command_Point" if _punch_combo_step < 3 else "Toss_Deploy", _punch_anim_duration)


func trigger_camera_aim(active: bool) -> void:
	_camera_aim_active = active
	if active:
		_action_timer = 0.0
		_action_clip = ""
		_play_clip("Camera_Aim", 0.12, 1.0)
		action_triggered.emit("Camera_Aim")
	else:
		if _action_timer <= 0.0:
			_play_clip("Idle", 0.14, 1.0)


func trigger_cheer() -> void:
	play_action("Cheer", 1.45)


func snap_facing_yaw(yaw: float) -> void:
	## Instantly aligns Trainer visual yaw & resets turn banking / scarf whip (used on city switch & teleports).
	_visual_yaw = yaw
	_prev_visual_yaw = yaw
	_bank_roll = 0.0
	_scarf_smooth_turn = 0.0
	_scarf_smooth_speed = 0.0
	_scarf_smooth_vy = 0.0
	if _rig_root != null and is_instance_valid(_rig_root):
		_rig_root.rotation.y = _visual_yaw
		_rig_root.rotation.z = 0.0


func step_trainer(
	delta: float,
	move_vel: Vector3,
	facing_yaw: float,
	is_sprinting: bool = false
) -> void:
	if delta <= 0.0:
		return

	# Sync transform when paired with a bound PlayerController
	if _bound_player != null and is_instance_valid(_bound_player):
		var p_pos: Vector3 = _bound_player.global_position if _bound_player.is_inside_tree() else _bound_player.position
		if _control_mode == CONTROL_TRAINER:
			_set_world_pos(p_pos)
		else:
			if not _has_synchro_sideline:
				_synchro_sideline_world = p_pos + Vector3(-1.8, 0.0, -1.6)
				_has_synchro_sideline = true
			_set_world_pos(_synchro_sideline_world)
			# Watch the player's synced Scanmon cleanly from the sidewalk
			var to_p := Vector3(p_pos.x - _synchro_sideline_world.x, 0.0, p_pos.z - _synchro_sideline_world.z)
			if to_p.length_squared() > 0.04:
				facing_yaw = atan2(to_p.x, to_p.z)
			move_vel = Vector3.ZERO
			is_sprinting = false

	# Smooth facing rotation + subtle sprint/turn banking lean on rig
	var prev_yaw: float = _visual_yaw
	if _action_timer <= 0.0:
		_visual_yaw = lerp_angle(_visual_yaw, facing_yaw, clampf(delta * 13.0, 0.0, 1.0))
	var yaw_rate: float = clampf(wrapf(_visual_yaw - prev_yaw, -PI, PI) / maxf(delta, 0.008), -7.5, 7.5)
	_prev_visual_yaw = _visual_yaw
	var h_spd_bank: float = Vector2(move_vel.x, move_vel.z).length()
	var target_bank: float = clampf(-yaw_rate * 0.028 * clampf(h_spd_bank / 5.5, 0.0, 1.25), -0.14, 0.14)
	_bank_roll = lerpf(_bank_roll, target_bank, clampf(delta * 10.0, 0.0, 1.0))
	if _rig_root != null and is_instance_valid(_rig_root):
		var punch_yaw_add: float = 0.0
		var punch_pitch_add: float = 0.0
		var punch_scale := Vector3.ONE
		if _punch_anim_timer > 0.0:
			_punch_anim_timer = maxf(0.0, _punch_anim_timer - delta)
			var p_t: float = 1.0 - (_punch_anim_timer / maxf(_punch_anim_duration, 0.05))
			var snap_env: float = sin(clampf(p_t, 0.0, 1.0) * PI)
			var side_sign: float = 1.0 if (_punch_combo_step % 2 == 1) else -1.0
			punch_yaw_add = side_sign * (0.48 if _punch_combo_step == 3 else 0.34) * snap_env
			punch_pitch_add = (0.20 if _punch_combo_step == 3 else 0.13) * snap_env
			var stretch: float = 1.0 + (0.08 if _punch_combo_step == 3 else 0.05) * snap_env
			punch_scale = Vector3(1.0 / sqrt(stretch), stretch, 1.0 / sqrt(stretch))
		_rig_root.rotation.x = punch_pitch_add
		_rig_root.rotation.y = _visual_yaw + punch_yaw_add
		_rig_root.rotation.z = _bank_roll
		_rig_root.scale = punch_scale

	# Step wind-whipped secondary spring scarf reacting live to sprint velocity, turn banking & jump arc!
	_step_wind_scarf(delta, move_vel, yaw_rate, is_sprinting)

	# Step action lock timer
	if _action_timer > 0.0:
		_action_timer = maxf(0.0, _action_timer - delta)
		if _action_timer <= 0.0:
			_action_clip = ""
			if _camera_aim_active:
				_play_clip("Camera_Aim", 0.14, 1.0)
	elif _camera_aim_active:
		if _current_clip != "Camera_Aim":
			_play_clip("Camera_Aim", 0.12, 1.0)
	else:
		# Locomotion state blending (`Idle` <-> `Walk` <-> `Sprint`) + rhythmic footsteps!
		var horiz_speed: float = Vector2(move_vel.x, move_vel.z).length()
		if horiz_speed > 0.35:
			var sprinting_now: bool = is_sprinting or horiz_speed > 6.4
			var target_clip: String = "Sprint" if sprinting_now else "Walk"
			var speed_sc: float = clampf(horiz_speed / 6.8, 0.90, 1.48) if sprinting_now else clampf(horiz_speed / 4.0, 0.78, 1.42)
			_play_clip(target_clip, 0.14, speed_sc)

			var step_rate_hz: float = 3.25 if sprinting_now else 2.20
			_footstep_accum += delta * step_rate_hz * clampf(speed_sc, 0.75, 1.45)
			if _footstep_accum >= 1.0:
				_footstep_accum = fmod(_footstep_accum, 1.0)
				footstep_triggered.emit(_surface_kind)
		else:
			_play_clip("Idle", 0.18, 1.0)
			_footstep_accum = lerpf(_footstep_accum, 0.72, clampf(delta * 4.0, 0.0, 1.0))

	# Step expanding optical aperture arc ring VFX
	_step_deploy_aperture_arc(delta)


func has_raw_primitives() -> bool:
	return subtree_has_raw_primitives(self)


func is_deploy_arc_active() -> bool:
	return _deploy_arc_active


func has_wind_scarf() -> bool:
	return _scarf_root != null and is_instance_valid(_scarf_root) and _scarf_links.size() >= 6


func _build_wind_scarf(parent_rig: Node3D) -> void:
	## Sculpted 6-link trailing editorial wind scarf mounted at Trainer collar (pure ArrayMesh, 0 primitives!).
	_scarf_links.clear()
	_scarf_root = Node3D.new()
	_scarf_root.name = "TrainerWindScarf"
	_scarf_root.position = Vector3(0.0, 1.40, -0.18)
	parent_rig.add_child(_scarf_root)

	_scarf_mat = StandardMaterial3D.new()
	_scarf_mat.roughness = 0.72
	_scarf_mat.metallic = 0.04
	_scarf_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_sync_scarf_color_to_profile()

	# Collar wrap band
	var wrap_mi := MeshInstance3D.new()
	wrap_mi.name = "ScarfCollarWrap"
	wrap_mi.mesh = _build_scarf_segment_mesh(0.18, 0.18, 0.055, 0.12)
	wrap_mi.position = Vector3(0.0, -0.02, 0.08)
	wrap_mi.material_override = _scarf_mat
	_scarf_root.add_child(wrap_mi)

	var parent_link: Node3D = _scarf_root
	var seg_len: float = 0.145
	for i in range(6):
		var link := Node3D.new()
		link.name = "ScarfLink_%d" % i
		link.position = Vector3(0.0, 0.0, 0.0) if i == 0 else Vector3(0.0, 0.0, -seg_len)
		parent_link.add_child(link)
		var w0: float = lerpf(0.14, 0.09, float(i) / 6.0)
		var w1: float = lerpf(0.13, 0.06, float(i + 1) / 6.0)
		var mi := MeshInstance3D.new()
		mi.name = "ScarfMesh_%d" % i
		mi.mesh = _build_scarf_segment_mesh(w0, w1, 0.016, seg_len)
		mi.material_override = _scarf_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		link.add_child(mi)
		_scarf_links.append(link)
		parent_link = link


func _sync_scarf_color_to_profile() -> void:
	if _scarf_mat == null:
		return
	var cw_id: String = String(_profile.get("colorway_id", "soho_terracotta"))
	match cw_id:
		"shibuya_indigo":
			_scarf_mat.albedo_color = Color("#FF4655")
		"mayfair_trench":
			_scarf_mat.albedo_color = Color("#B82838")
		"hongdae_charcoal":
			_scarf_mat.albedo_color = Color("#F0A830")
		"chelsea_emerald":
			_scarf_mat.albedo_color = Color("#E85D35")
		_:
			_scarf_mat.albedo_color = Color("#E6422C")


func _step_wind_scarf(delta: float, move_vel: Vector3, yaw_rate: float, is_sprinting: bool) -> void:
	if _scarf_links.is_empty():
		return
	var h_spd: float = Vector2(move_vel.x, move_vel.z).length()
	_scarf_smooth_speed = lerpf(_scarf_smooth_speed, h_spd + (2.4 if is_sprinting else 0.0), clampf(delta * 8.5, 0.0, 1.0))
	_scarf_smooth_turn = lerpf(_scarf_smooth_turn, yaw_rate, clampf(delta * 9.0, 0.0, 1.0))
	_scarf_smooth_vy = lerpf(_scarf_smooth_vy, move_vel.y, clampf(delta * 10.0, 0.0, 1.0))

	var flutter_freq: float = lerpf(3.2, 13.5, clampf(_scarf_smooth_speed / 9.5, 0.0, 1.0))
	_scarf_phase += delta * flutter_freq
	var speed_t: float = clampf(_scarf_smooth_speed / 8.5, 0.0, 1.25)

	for i in range(_scarf_links.size()):
		var link: Node3D = _scarf_links[i]
		if not is_instance_valid(link):
			continue
		var frac: float = float(i + 1) / float(_scarf_links.size())
		# Gravity drape straight down back when idle -> horizontal wind-billow when sprinting -> whip on jump arc!
		var base_pitch: float = lerpf(-1.26, 0.08, clampf(speed_t, 0.0, 1.0)) if i == 0 else lerpf(-0.04, 0.05, clampf(speed_t, 0.0, 1.0))
		var wave_pitch: float = sin(_scarf_phase - float(i) * 0.85) * lerpf(0.03, 0.22, clampf(speed_t, 0.0, 1.0)) * frac
		var jump_pitch: float = clampf(-_scarf_smooth_vy * 0.045, -0.35, 0.35) * (0.6 if i == 0 else 0.25)
		var turn_yaw: float = clampf(-_scarf_smooth_turn * 0.14 * (0.45 + frac * 0.75), -0.45, 0.45)
		var wind_yaw: float = cos(_scarf_phase * 0.82 - float(i) * 0.75) * lerpf(0.02, 0.15, clampf(speed_t, 0.0, 1.0)) * frac
		link.rotation = Vector3(base_pitch + wave_pitch + jump_pitch, turn_yaw + wind_yaw, turn_yaw * 0.35)


static func _build_scarf_segment_mesh(w0: float, w1: float, thick: float, seg_len: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw0: float = w0 * 0.5
	var hw1: float = w1 * 0.5
	var ht: float = thick * 0.5
	# Tapered cloth ribbon extending along -Z (trailing behind Trainer)
	var p0t := Vector3(-hw0, ht, 0.0)
	var p1t := Vector3(hw0, ht, 0.0)
	var p2t := Vector3(hw1, ht, -seg_len)
	var p3t := Vector3(-hw1, ht, -seg_len)
	var p0b := Vector3(-hw0, -ht, 0.0)
	var p1b := Vector3(hw0, -ht, 0.0)
	var p2b := Vector3(hw1, -ht, -seg_len)
	var p3b := Vector3(-hw1, -ht, -seg_len)
	# Top & bottom faces
	st.set_normal(Vector3.UP)
	st.add_vertex(p0t); st.add_vertex(p1t); st.add_vertex(p2t)
	st.add_vertex(p0t); st.add_vertex(p2t); st.add_vertex(p3t)
	st.set_normal(Vector3.DOWN)
	st.add_vertex(p0b); st.add_vertex(p2b); st.add_vertex(p1b)
	st.add_vertex(p0b); st.add_vertex(p3b); st.add_vertex(p2b)
	# Left & right cloth edges
	st.set_normal(Vector3.LEFT)
	st.add_vertex(p0b); st.add_vertex(p0t); st.add_vertex(p3t)
	st.add_vertex(p0b); st.add_vertex(p3t); st.add_vertex(p3b)
	st.set_normal(Vector3.RIGHT)
	st.add_vertex(p1t); st.add_vertex(p1b); st.add_vertex(p2b)
	st.add_vertex(p1t); st.add_vertex(p2b); st.add_vertex(p2t)
	return st.commit()


# =============================================================================
# Internal Helpers
# =============================================================================

func _play_clip(clip_name: String, blend_s: float = 0.14, speed_sc: float = 1.0, force_restart: bool = false) -> void:
	if _anim_player == null or not is_instance_valid(_anim_player):
		return
	if not _anim_player.has_animation(clip_name):
		return
	if force_restart or _current_clip != clip_name or not _anim_player.is_playing():
		_anim_player.play(clip_name, blend_s)
		_current_clip = clip_name
	_anim_player.speed_scale = speed_sc


func _face_world_point(target_world_pos: Vector3) -> void:
	var my_pos := _get_world_pos()
	var delta_xz := Vector2(target_world_pos.x - my_pos.x, target_world_pos.z - my_pos.z)
	if delta_xz.length_squared() > 0.02:
		_visual_yaw = atan2(delta_xz.x, delta_xz.y)
		if _rig_root != null and is_instance_valid(_rig_root):
			_rig_root.rotation.y = _visual_yaw


func _start_deploy_aperture_arc(target_world_pos: Vector3) -> void:
	if _deploy_arc_ring == null or _deploy_arc_mat == null:
		return
	var my_pos := _get_world_pos()
	var fwd := Vector3(sin(_visual_yaw), 0.0, cos(_visual_yaw))
	_deploy_arc_start_world = my_pos + Vector3(0.0, 1.18, 0.0) + fwd * 0.42
	_deploy_arc_end_world = Vector3(target_world_pos.x, maxf(0.04, target_world_pos.y + 0.04), target_world_pos.z)
	_deploy_arc_elapsed = 0.0
	_deploy_arc_active = true
	_deploy_arc_ring.visible = true
	_step_deploy_aperture_arc(0.0)


func _step_deploy_aperture_arc(delta: float) -> void:
	if not _deploy_arc_active or _deploy_arc_ring == null or _deploy_arc_mat == null:
		return
	_deploy_arc_elapsed += delta
	var t: float = clampf(_deploy_arc_elapsed / maxf(_deploy_arc_duration, 0.05), 0.0, 1.0)
	var eased: float = 1.0 - pow(1.0 - t, 2.2)

	var world_pt: Vector3 = _deploy_arc_start_world.lerp(_deploy_arc_end_world, eased)
	world_pt.y += sin(t * PI) * 0.92
	var local_pt: Vector3 = world_pt - _get_world_pos()
	_deploy_arc_ring.position = local_pt

	var ring_scale: float = lerpf(0.32, 2.15, eased)
	_deploy_arc_ring.scale = Vector3(ring_scale, 1.0, ring_scale)
	_deploy_arc_ring.rotation.y = t * TAU * 1.4
	_deploy_arc_ring.rotation.x = lerpf(0.72, 0.0, eased)

	var alpha: float = sin(t * PI) * 0.92
	var col: Color = Color("#D95232").lerp(Color("#7ED4F8"), t * 0.55)
	_deploy_arc_mat.albedo_color = Color(col.r, col.g, col.b, alpha)
	_deploy_arc_mat.emission = col
	_deploy_arc_mat.emission_energy_multiplier = 2.6 * (1.0 - t * 0.35)

	if t >= 1.0:
		_deploy_arc_active = false
		_deploy_arc_ring.visible = false


func _get_world_pos() -> Vector3:
	return global_position if is_inside_tree() else position


func _set_world_pos(p: Vector3) -> void:
	if is_inside_tree():
		global_position = p
	else:
		position = p
