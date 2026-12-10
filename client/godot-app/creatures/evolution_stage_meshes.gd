class_name EvolutionStageMeshes
extends RefCounted
## Pure Procedural ArrayMesh 3-Stage Physical Evolution Upgrades ().
##
## ZERO raw Godot primitives (`BoxMesh`, `SphereMesh`, `CapsuleMesh`, `CylinderMesh`,
## `PrismMesh`, `TorusMesh` are strictly forbidden!). Every Stage II Tempered collar/fin
## and Stage III Ascended crown/halo + orbiting harmonic satellite is generated as a
## clean triangulated `ArrayMesh` with smooth outward normals and material-matched PBR!

static var _collar_mesh_cache: ArrayMesh = null
static var _fin_mesh_cache: ArrayMesh = null
static var _crown_mesh_cache: ArrayMesh = null
static var _satellite_mesh_cache: ArrayMesh = null


static func clear_caches() -> void:
	_collar_mesh_cache = null
	_fin_mesh_cache = null
	_crown_mesh_cache = null
	_satellite_mesh_cache = null


static func _append_tri(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	ua: Vector2 = Vector2(0.0, 0.0),
	ub: Vector2 = Vector2(1.0, 0.0),
	uc: Vector2 = Vector2(0.5, 1.0)
) -> void:
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	verts.append(a)
	verts.append(b)
	verts.append(c)
	norms.append(n)
	norms.append(n)
	norms.append(n)
	uvs.append(ua)
	uvs.append(ub)
	uvs.append(uc)


static func _build_beveled_ring_mesh(major_r: float, tube_rx: float, tube_ry: float, seg_u: int = 24, seg_v: int = 8) -> ArrayMesh:
	## Pure ArrayMesh faceted torus-like collar/halo (ZERO TorusMesh!).
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	for iu in range(seg_u):
		var u0: float = float(iu) / float(seg_u) * TAU
		var u1: float = float(iu + 1) / float(seg_u) * TAU
		var cu0 := cos(u0); var su0 := sin(u0)
		var cu1 := cos(u1); var su1 := sin(u1)
		for iv in range(seg_v):
			var v0: float = float(iv) / float(seg_v) * TAU
			var v1: float = float(iv + 1) / float(seg_v) * TAU
			var r00: float = major_r + cos(v0) * tube_rx
			var r01: float = major_r + cos(v1) * tube_rx
			var y0: float = sin(v0) * tube_ry
			var y1: float = sin(v1) * tube_ry
			var p00 := Vector3(cu0 * r00, y0, su0 * r00)
			var p10 := Vector3(cu1 * r00, y0, su1 * r00)
			var p11 := Vector3(cu1 * r01, y1, su1 * r01)
			var p01 := Vector3(cu0 * r01, y1, su0 * r01)
			_append_tri(verts, norms, uvs, p00, p10, p11)
			_append_tri(verts, norms, uvs, p00, p11, p01)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


static func _build_swept_fin_mesh() -> ArrayMesh:
	## Pure ArrayMesh sculpted diamond-swept wing/steam fin (ZERO BoxMesh/PrismMesh!).
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var root_f := Vector3(0.0, 0.0, 0.055)
	var root_b := Vector3(0.0, 0.0, -0.055)
	var root_t := Vector3(0.0, 0.042, 0.0)
	var root_d := Vector3(0.0, -0.042, 0.0)
	var mid_out := Vector3(0.16, 0.07, -0.045)
	var mid_t := Vector3(0.14, 0.115, -0.02)
	var mid_d := Vector3(0.13, 0.02, -0.03)
	var tip := Vector3(0.30, 0.17, -0.11)

	# Upper-front & upper-back facets
	_append_tri(verts, norms, uvs, root_f, mid_out, root_t)
	_append_tri(verts, norms, uvs, root_t, mid_out, mid_t)
	_append_tri(verts, norms, uvs, root_t, mid_t, root_b)
	_append_tri(verts, norms, uvs, root_b, mid_t, mid_out)
	# Lower facets
	_append_tri(verts, norms, uvs, root_d, mid_out, root_f)
	_append_tri(verts, norms, uvs, root_d, mid_d, mid_out)
	_append_tri(verts, norms, uvs, root_b, mid_d, root_d)
	_append_tri(verts, norms, uvs, root_b, mid_out, mid_d)
	# Tapered outer blade to tip
	_append_tri(verts, norms, uvs, mid_t, mid_out, tip)
	_append_tri(verts, norms, uvs, mid_out, mid_d, tip)
	_append_tri(verts, norms, uvs, mid_d, mid_t, tip)
	# Root cap
	_append_tri(verts, norms, uvs, root_f, root_t, root_d)
	_append_tri(verts, norms, uvs, root_b, root_d, root_t)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


static func _build_ascended_crown_mesh() -> ArrayMesh:
	## Pure ArrayMesh floating geometric halo crown with 6 radiant spires!
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var ring_r: float = 0.24
	var thick: float = 0.022
	var segs: int = 24
	for i in range(segs):
		var a0: float = float(i) / float(segs) * TAU
		var a1: float = float(i + 1) / float(segs) * TAU
		var ca0 := cos(a0); var sa0 := sin(a0)
		var ca1 := cos(a1); var sa1 := sin(a1)
		var p_in0 := Vector3(ca0 * (ring_r - thick), 0.0, sa0 * (ring_r - thick))
		var p_in1 := Vector3(ca1 * (ring_r - thick), 0.0, sa1 * (ring_r - thick))
		var p_out0 := Vector3(ca0 * (ring_r + thick), 0.0, sa0 * (ring_r + thick))
		var p_out1 := Vector3(ca1 * (ring_r + thick), 0.0, sa1 * (ring_r + thick))
		var p_top0 := Vector3(ca0 * ring_r, thick * 1.4, sa0 * ring_r)
		var p_top1 := Vector3(ca1 * ring_r, thick * 1.4, sa1 * ring_r)
		var p_bot0 := Vector3(ca0 * ring_r, -thick * 1.1, sa0 * ring_r)
		var p_bot1 := Vector3(ca1 * ring_r, -thick * 1.1, sa1 * ring_r)
		_append_tri(verts, norms, uvs, p_out0, p_out1, p_top1)
		_append_tri(verts, norms, uvs, p_out0, p_top1, p_top0)
		_append_tri(verts, norms, uvs, p_top0, p_top1, p_in1)
		_append_tri(verts, norms, uvs, p_top0, p_in1, p_in0)
		_append_tri(verts, norms, uvs, p_in0, p_in1, p_bot1)
		_append_tri(verts, norms, uvs, p_in0, p_bot1, p_bot0)
		_append_tri(verts, norms, uvs, p_bot0, p_bot1, p_out1)
		_append_tri(verts, norms, uvs, p_bot0, p_out1, p_out0)

	# 6 sculpted ascending chevron spires around the crown ring
	var n_spires: int = 6
	for k in range(n_spires):
		var ang: float = float(k) / float(n_spires) * TAU
		var ca := cos(ang); var sa := sin(ang)
		var tx := -sa; var tz := ca
		var base_c := Vector3(ca * ring_r, 0.015, sa * ring_r)
		var b_l := base_c + Vector3(tx * 0.036, 0.0, tz * 0.036)
		var b_r := base_c - Vector3(tx * 0.036, 0.0, tz * 0.036)
		var b_out := base_c + Vector3(ca * 0.028, 0.0, sa * 0.028)
		var b_in := base_c - Vector3(ca * 0.024, 0.0, sa * 0.024)
		var apex_h: float = 0.145 if (k % 2 == 0) else 0.095
		var apex := base_c + Vector3(ca * 0.022, apex_h, sa * 0.022)
		_append_tri(verts, norms, uvs, b_l, b_out, apex)
		_append_tri(verts, norms, uvs, b_out, b_r, apex)
		_append_tri(verts, norms, uvs, b_r, b_in, apex)
		_append_tri(verts, norms, uvs, b_in, b_l, apex)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


static func _build_harmonic_satellite_mesh() -> ArrayMesh:
	## Pure ArrayMesh faceted octa-crystal harmonic satellite!
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var r: float = 0.056
	var h: float = 0.092
	var top := Vector3(0.0, h, 0.0)
	var bot := Vector3(0.0, -h, 0.0)
	var ring: Array[Vector3] = [
		Vector3(r, 0.0, 0.0),
		Vector3(0.0, 0.0, r),
		Vector3(-r, 0.0, 0.0),
		Vector3(0.0, 0.0, -r),
	]
	for i in range(4):
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		_append_tri(verts, norms, uvs, a, top, b)
		_append_tri(verts, norms, uvs, b, bot, a)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


static func _get_collar_mesh() -> ArrayMesh:
	if _collar_mesh_cache == null:
		_collar_mesh_cache = _build_beveled_ring_mesh(0.42, 0.028, 0.022, 24, 8)
	return _collar_mesh_cache


static func _get_fin_mesh() -> ArrayMesh:
	if _fin_mesh_cache == null:
		_fin_mesh_cache = _build_swept_fin_mesh()
	return _fin_mesh_cache


static func _get_crown_mesh() -> ArrayMesh:
	if _crown_mesh_cache == null:
		_crown_mesh_cache = _build_ascended_crown_mesh()
	return _crown_mesh_cache


static func _get_satellite_mesh() -> ArrayMesh:
	if _satellite_mesh_cache == null:
		_satellite_mesh_cache = _build_harmonic_satellite_mesh()
	return _satellite_mesh_cache


static func _resolve_evolution_colors(blueprint: Dictionary) -> Dictionary:
	var tax: Dictionary = blueprint.get("taxonomy", {}) as Dictionary
	var dom_mat: String = String(tax.get("dominant_material", "ceramic_mineral")).to_lower()
	var rarity: String = String(tax.get("rarity_tier", blueprint.get("combat_budget", {}).get("rarity_tier", "common"))).to_lower()
	var primary_metal := Color("#E8B949")  # Gilded warm bronze-gold
	var glow_col := Color("#5CE1E6")       # Luminous cyan resonance

	match dom_mat:
		"ceramic_mineral":
			primary_metal = Color("#F0C264")  # Kintsugi porcelain gold
			glow_col = Color("#FF884D")       # Kiln ember steam
		"metal_alloy":
			primary_metal = Color("#D98A4E")  # Burnished copper/brass
			glow_col = Color("#4FE8FF")       # Electric arc cyan
		"glass_crystalline":
			primary_metal = Color("#DCE8FF")  # Specular silver-crystal
			glow_col = Color("#9B8CFF")       # Prismatic violet-cyan
		"organic_fibrous":
			primary_metal = Color("#D9A85B")  # Warm lute brass / amber thread
			glow_col = Color("#5CE0A0")       # Living botanical jade
		"polymer_plastic":
			primary_metal = Color("#E5E9F0")  # Anodized matte alloy
			glow_col = Color("#FF7852")       # Kinetic coral spark

	if rarity == "mythic":
		primary_metal = Color("#FFD466")
		glow_col = Color("#FFF0A6")
	elif rarity == "epic":
		glow_col = glow_col.lerp(Color("#C084FC"), 0.45)

	return {"metal": primary_metal, "glow": glow_col, "rarity": rarity}


static func build_stage_ornaments(
	parent_root: Node3D,
	stage: int,
	blueprint: Dictionary,
	creature_height_m: float = 0.92
) -> Dictionary:
	## Attaches pure-ArrayMesh Stage II Tempered & Stage III Ascended ornaments onto `parent_root`.
	## Returns handles for live animation in `CreatureRigDriver`.
	var st: int = clampi(stage, 1, 3)
	var existing := parent_root.get_node_or_null("EvolutionStageRoot")
	if existing != null:
		parent_root.remove_child(existing)
		existing.free()

	if st <= 1:
		return {"root": null, "crown": null, "satellites": null, "collar": null}

	var cols := _resolve_evolution_colors(blueprint)
	var metal_col: Color = cols["metal"] as Color
	var glow_col: Color = cols["glow"] as Color
	var h: float = clampf(creature_height_m, 0.55, 1.45)

	var metal_mat := StandardMaterial3D.new()
	metal_mat.albedo_color = metal_col
	metal_mat.metallic = 0.82
	metal_mat.roughness = 0.22
	metal_mat.rim_enabled = true
	metal_mat.rim = 0.36
	metal_mat.rim_tint = 0.55
	metal_mat.emission_enabled = true
	metal_mat.emission = metal_col.lerp(glow_col, 0.35)
	metal_mat.emission_energy_multiplier = 0.28 if st == 2 else 0.55

	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = glow_col.lightened(0.18)
	glow_mat.metallic = 0.28
	glow_mat.roughness = 0.14
	glow_mat.emission_enabled = true
	glow_mat.emission = glow_col
	glow_mat.emission_energy_multiplier = 1.15 if st == 2 else 1.65

	var evo_root := Node3D.new()
	evo_root.name = "EvolutionStageRoot"
	parent_root.add_child(evo_root)

	# --- STAGE II (TEMPERED): Gilded Collar Ring + Twin Swept Shoulder Fins ---
	var collar_mi := MeshInstance3D.new()
	collar_mi.name = "EvoStage2_ResonanceCollar"
	collar_mi.mesh = _get_collar_mesh()
	collar_mi.material_override = metal_mat
	collar_mi.position = Vector3(0.0, h * 0.44, 0.0)
	collar_mi.scale = Vector3.ONE * clampf(h / 0.88, 0.82, 1.25)
	collar_mi.rotation_degrees = Vector3(12.0, 0.0, 0.0)
	evo_root.add_child(collar_mi)

	var fin_scale: float = clampf(h / 0.88, 0.82, 1.25) * (1.0 if st == 2 else 1.22)
	var fin_l := MeshInstance3D.new()
	fin_l.name = "EvoStage2_Fin_L"
	fin_l.mesh = _get_fin_mesh()
	fin_l.material_override = metal_mat
	fin_l.position = Vector3(-0.26 * fin_scale, h * 0.62, -0.14 * fin_scale)
	fin_l.scale = Vector3(-fin_scale, fin_scale, fin_scale)
	fin_l.rotation_degrees = Vector3(8.0, 18.0, -10.0)
	evo_root.add_child(fin_l)

	var fin_r := MeshInstance3D.new()
	fin_r.name = "EvoStage2_Fin_R"
	fin_r.mesh = _get_fin_mesh()
	fin_r.material_override = metal_mat
	fin_r.position = Vector3(0.26 * fin_scale, h * 0.62, -0.14 * fin_scale)
	fin_r.scale = Vector3(fin_scale, fin_scale, fin_scale)
	fin_r.rotation_degrees = Vector3(8.0, -18.0, 10.0)
	evo_root.add_child(fin_r)

	var crown_mi: MeshInstance3D = null
	var sat_root: Node3D = null

	# --- STAGE III (ASCENDED): Floating Radiant Crown Crest + 3 Orbiting Harmonic Satellites ---
	if st >= 3:
		crown_mi = MeshInstance3D.new()
		crown_mi.name = "EvoStage3_AscendedCrown"
		crown_mi.mesh = _get_crown_mesh()
		crown_mi.material_override = metal_mat
		crown_mi.position = Vector3(0.0, h * 1.12, 0.0)
		crown_mi.scale = Vector3.ONE * clampf(h / 0.88, 0.88, 1.32)
		evo_root.add_child(crown_mi)

		sat_root = Node3D.new()
		sat_root.name = "EvoStage3_HarmonicSatellites"
		sat_root.position = Vector3(0.0, h * 0.66, 0.0)
		evo_root.add_child(sat_root)

		var orbit_r: float = 0.56 * clampf(h / 0.88, 0.88, 1.28)
		for si in range(3):
			var ang: float = float(si) / 3.0 * TAU
			var sat_mi := MeshInstance3D.new()
			sat_mi.name = "EvoStage3_Satellite_%d" % si
			sat_mi.mesh = _get_satellite_mesh()
			sat_mi.material_override = glow_mat
			sat_mi.position = Vector3(cos(ang) * orbit_r, sin(ang * 2.0) * 0.08, sin(ang) * orbit_r)
			sat_root.add_child(sat_mi)

	return {
		"root": evo_root,
		"collar": collar_mi,
		"crown": crown_mi,
		"satellites": sat_root,
	}
