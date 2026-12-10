class_name FloatingWorldDisc
extends Node3D
## SCANMON Phase 2 () - Floating 14-City Diorama World Disc Above a Golden Cloud Sea.
##
## Directly inspired by floating pie-sliced diorama worlds suspended above sunlit cumulus clouds:
##   - Thick sculpted geological cross-section rim (ArrayMesh stratified travertine, terracotta,
## ochre sandstone, sienna shale & volcanic basalt keel - 0 raw Godot primitives).
##   - 14 distinct radial pie-wedge miniature city dioramas (all 14 GlobalCityRegistry base cities
##     across 5 continents) separated by raised marble radial divider ribs + central Leica nexus,
##     PLUS a floating Tokyo Shibuya satellite lantern-island orb as the bonus 15th portal!
##   - Coastal/riverfront wedges render animated turquoise Voronoi caustic bays via
##     `stylized_caustic_water.gdshader` (`water_mode = 2.0`).
##   - Sunlit golden-peach & lavender cumulus cloud sea (`golden_cloud_sea.gdshader` radial bed +
##     64 batched sculpted multi-lobe puffy cumulus ArrayMesh clouds via 1 MultiMeshInstance3D).
##   - Hovering any wedge smoothly spring-elevates & illuminates that wedge; clicking triggers a
##     0.9 s cinematic dive straight through the clouds into that city's live street plaza!

const CityRegistryCls = preload("res://world/global_city_registry.gd")
const CAUSTIC_WATER_SHADER_PATH: String = "res://shaders/stylized_caustic_water.gdshader"
const CLOUD_SEA_SHADER_PATH: String = "res://shaders/golden_cloud_sea.gdshader"

const DISC_RADIUS_M: float = 36.0
const HUB_RADIUS_M: float = 3.4
const RIM_DEPTH_M: float = 5.6
const WEDGE_COUNT: int = 14
const CLOUD_PUFF_COUNT: int = 64
const HOVER_LIFT_M: float = 0.85

static var _caustic_shader_cache: Shader = null
static var _cloud_sea_shader_cache: Shader = null

var _built: bool = false
var _disc_root: Node3D = null
var _cloud_sea_mi: MeshInstance3D = null
var _cloud_sea_mat: ShaderMaterial = null
var _cloud_puffs_mmi: MultiMeshInstance3D = null
var _cloud_puff_states: Array[Dictionary] = []

var _wedges: Dictionary = {}  # city_id -> {root, highlight_mi, highlight_mat, mid_angle, lift_y, target_lift_y, spec, has_water}
var _wedge_order: Array[String] = []
var _water_mats: Array[ShaderMaterial] = []
var _tokyo_orb_root: Node3D = null
var _tokyo_orb_pos: Vector3 = Vector3.ZERO
var _orbital_ring_mi: MeshInstance3D = null
var _hub_crystal_mi: MeshInstance3D = null
var _flight_arcs_mi: MeshInstance3D = null
var _flight_arcs_mat: StandardMaterial3D = null
var _hovered_city_id: String = ""
var _selected_city_id: String = ""
var _clock: float = 0.0
var _peer_counts_by_city: Dictionary = {}  # city_id -> int
var _water_wedges_count: int = 0


static func clear_caches() -> void:
	_caustic_shader_cache = null
	_cloud_sea_shader_cache = null


static func _get_caustic_shader() -> Shader:
	if _caustic_shader_cache != null:
		return _caustic_shader_cache
	if ResourceLoader.exists(CAUSTIC_WATER_SHADER_PATH):
		_caustic_shader_cache = ResourceLoader.load(CAUSTIC_WATER_SHADER_PATH) as Shader
	return _caustic_shader_cache


static func _get_cloud_sea_shader() -> Shader:
	if _cloud_sea_shader_cache != null:
		return _cloud_sea_shader_cache
	if ResourceLoader.exists(CLOUD_SEA_SHADER_PATH):
		_cloud_sea_shader_cache = ResourceLoader.load(CLOUD_SEA_SHADER_PATH) as Shader
	return _cloud_sea_shader_cache


func ensure_built() -> void:
	if _built:
		return
	_built = true
	_water_mats.clear()
	_wedges.clear()
	_wedge_order.clear()
	_cloud_puff_states.clear()
	_water_wedges_count = 0

	_disc_root = Node3D.new()
	_disc_root.name = "FloatingDiscAssembly"
	add_child(_disc_root)

	# 1. Geological Cross-Section Rim & Tapered Basalt Underbelly (pure ArrayMesh!)
	_build_geological_rim(_disc_root)

	# 2. Central Leica Nexus Medallion & 14 Radial Stone Divider Spokes
	_build_central_hub_and_spokes(_disc_root)

	# 3. All 14 Base Global City Pie-Slice Miniature Dioramas
	var base_ids: Array[String] = CityRegistryCls.BASE_14_CITY_IDS
	var angle_step: float = TAU / float(WEDGE_COUNT)
	for i in range(mini(WEDGE_COUNT, base_ids.size())):
		var cid: String = base_ids[i]
		var a0: float = float(i) * angle_step - PI * 0.5
		var a1: float = a0 + angle_step
		_build_city_wedge(_disc_root, i, cid, a0, a1)
		_wedge_order.append(cid)

	# 4. Bonus 15th Portal: Floating Tokyo Shibuya Lantern-Island Satellite
	_build_tokyo_satellite(_disc_root)

	# 4B. v7 Floating Brass Orbital Astrolabe Halo & Luminous Global Flight-Path Arcs
	_build_orbital_astrolabe_ring(_disc_root)
	_build_global_flight_arcs(_disc_root)

	# 5. Sunlit Golden-Peach & Lavender Cumulus Cloud Sea Below + 64 Drifting 3D Cumulus Puffs
	_build_golden_cloud_sea(self)


func set_peer_counts(counts: Dictionary) -> void:
	_peer_counts_by_city = counts.duplicate(true)


func get_peer_count_for_city(city_id: String) -> int:
	return int(_peer_counts_by_city.get(city_id, 0))


func set_hovered_city(city_id: String) -> void:
	var norm := city_id.strip_edges().to_lower()
	if norm == _hovered_city_id:
		return
	_hovered_city_id = norm
	for cid in _wedges.keys():
		var w: Dictionary = _wedges[cid]
		var is_focus: bool = (String(cid) == _hovered_city_id or String(cid) == _selected_city_id)
		w["target_lift_y"] = HOVER_LIFT_M if is_focus else 0.0


func get_hovered_city() -> String:
	return _hovered_city_id


func set_selected_city(city_id: String) -> void:
	_selected_city_id = city_id.strip_edges().to_lower()
	for cid in _wedges.keys():
		var w: Dictionary = _wedges[cid]
		var is_focus: bool = (String(cid) == _hovered_city_id or String(cid) == _selected_city_id)
		w["target_lift_y"] = HOVER_LIFT_M if is_focus else 0.0


func get_wedge_order() -> Array[String]:
	return _wedge_order.duplicate()


func get_wedge_mid_angle(city_id: String) -> float:
	var norm := city_id.strip_edges().to_lower()
	if norm == "tokyo_shibuya" and _tokyo_orb_root != null:
		return atan2(_tokyo_orb_pos.z, _tokyo_orb_pos.x)
	if _wedges.has(norm):
		return float((_wedges[norm] as Dictionary).get("mid_angle", 0.0))
	return 0.0


func get_city_label_anchor(city_id: String, radius_m: float = 26.0) -> Vector3:
	var norm := city_id.strip_edges().to_lower()
	if norm == "tokyo_shibuya" and _tokyo_orb_root != null:
		return global_position + _tokyo_orb_root.position + Vector3(0.0, 4.4, 0.0)
	if not _wedges.has(norm):
		return global_position + Vector3(0.0, 5.0, 0.0)
	var w: Dictionary = _wedges[norm]
	var amid: float = float(w["mid_angle"])
	var lift: float = float(w["lift_y"])
	return global_position + Vector3(cos(amid) * radius_m, 4.2 + lift, sin(amid) * radius_m)


func get_wedge_dive_target(city_id: String) -> Vector3:
	return get_city_label_anchor(city_id, 21.5) - Vector3(0.0, 2.2, 0.0)


func get_city_hover_summary(city_id: String) -> Dictionary:
	var norm := city_id.strip_edges().to_lower()
	var spec: Dictionary = CityRegistryCls.get_city_spec(norm)
	if spec.is_empty():
		return {}
	var w_kind: String = String(spec.get("weather_kind", "sunlit")).replace("_", " ").capitalize()
	return {
		"city_id": norm,
		"name": String(spec.get("name", norm)),
		"display_title": String(spec.get("display_title", norm)),
		"country": String(spec.get("country", "")),
		"continent": String(spec.get("continent", "")),
		"weather": w_kind,
		"peer_count": get_peer_count_for_city(norm),
		"accent_hex": String(spec.get("accent_hex", "#E8A838")),
		"subtitle": String(spec.get("subtitle", "")),
	}


func pick_city_from_ray(ray_origin: Vector3, ray_dir: Vector3) -> String:
	## Exact analytical ray-plane intersection against the disc deck (accounting for levitation y)
	## plus bounding-sphere check on the floating Tokyo Shibuya satellite island.
	if ray_dir.length_squared() < 0.000001:
		return ""
	var rdir: Vector3 = ray_dir.normalized()
	if absf(rdir.y) < 0.0001:
		return ""
	var disc_y_off: float = _disc_root.position.y if (_disc_root != null and is_instance_valid(_disc_root)) else 0.0
	# 1. Check Tokyo Shibuya floating satellite orb first
	if _tokyo_orb_root != null and is_instance_valid(_tokyo_orb_root):
		var orb_world: Vector3 = global_position + Vector3(0.0, disc_y_off, 0.0) + _tokyo_orb_root.position + Vector3(0.0, 1.2, 0.0)
		var to_orb: Vector3 = orb_world - ray_origin
		var proj: float = to_orb.dot(rdir)
		if proj > 0.0:
			var perp_sq: float = to_orb.length_squared() - proj * proj
			if perp_sq <= 5.6 * 5.6:
				return "tokyo_shibuya"

	# 2. Intersect main circular disc plane
	var plane_y: float = global_position.y + disc_y_off + 0.65
	var t_hit: float = (plane_y - ray_origin.y) / rdir.y
	if t_hit <= 0.0:
		return ""
	var hit_world: Vector3 = ray_origin + rdir * t_hit
	var local_xz := Vector2(hit_world.x - global_position.x, hit_world.z - global_position.z)
	var dist_r: float = local_xz.length()
	if dist_r < HUB_RADIUS_M * 0.85 or dist_r > DISC_RADIUS_M * 1.06:
		return ""

	var ang: float = atan2(local_xz.y, local_xz.x)
	var shifted: float = fposmod(ang + PI * 0.5, TAU)
	var idx: int = clampi(int(floor(shifted / (TAU / float(WEDGE_COUNT)))), 0, WEDGE_COUNT - 1)
	if idx < _wedge_order.size():
		return _wedge_order[idx]
	return ""


func step_disc(delta: float) -> void:
	if not _built:
		return
	_clock += delta

	# Gentle buoyant levitation on the disc assembly
	if _disc_root != null and is_instance_valid(_disc_root):
		_disc_root.position.y = sin(_clock * 0.85) * 0.42

	# Spring-animate hovered/selected wedge elevation + golden rim illumination
	for cid in _wedges.keys():
		var w: Dictionary = _wedges[cid]
		var target_y: float = float(w["target_lift_y"])
		var cur_y: float = float(w["lift_y"])
		cur_y = lerpf(cur_y, target_y, clampf(delta * 9.5, 0.0, 1.0))
		w["lift_y"] = cur_y
		var w_root: Node3D = w["root"] as Node3D
		if w_root != null and is_instance_valid(w_root):
			w_root.position.y = cur_y
		var hl_mi: MeshInstance3D = w["highlight_mi"] as MeshInstance3D
		var hl_mat: StandardMaterial3D = w["highlight_mat"] as StandardMaterial3D
		if hl_mi != null and hl_mat != null:
			var t_lit: float = clampf(cur_y / maxf(HOVER_LIFT_M, 0.1), 0.0, 1.0)
			hl_mi.visible = t_lit > 0.02
			var pulse: float = 0.88 + 0.12 * sin(_clock * 4.5)
			hl_mat.albedo_color.a = t_lit * 0.78 * pulse
			hl_mat.emission_energy_multiplier = 2.4 * t_lit * pulse

	# Float Tokyo satellite orb gently
	if _tokyo_orb_root != null and is_instance_valid(_tokyo_orb_root):
		var t_hover: float = 1.1 if (_hovered_city_id == "tokyo_shibuya" or _selected_city_id == "tokyo_shibuya") else 0.0
		_tokyo_orb_root.position = _tokyo_orb_pos + Vector3(0.0, sin(_clock * 1.45 + 1.2) * 0.55 + t_hover, 0.0)
		_tokyo_orb_root.rotation.y = _clock * 0.25

	# v7 Animate outer brass orbital astrolabe ring, central compass prism & glowing flight arcs
	if _orbital_ring_mi != null and is_instance_valid(_orbital_ring_mi):
		_orbital_ring_mi.rotation.y = -_clock * 0.045
	if _hub_crystal_mi != null and is_instance_valid(_hub_crystal_mi):
		_hub_crystal_mi.rotation.y = _clock * 0.65
		_hub_crystal_mi.position.y = 3.05 + sin(_clock * 1.8) * 0.24
	if _flight_arcs_mat != null:
		var pulse_arc: float = 0.72 + 0.28 * sin(_clock * 2.1)
		_flight_arcs_mat.emission_energy_multiplier = 1.65 * pulse_arc

	# Drift 64 volumetric-look 3D cumulus cloud puffs smoothly around the golden cloud sea
	_step_cloud_puffs(delta)


func set_preview_time(t: float) -> void:
	ensure_built()
	_clock = t
	if _cloud_sea_mat != null:
		_cloud_sea_mat.set_shader_parameter("u_time_override", t)
	for wm in _water_mats:
		if wm != null:
			wm.set_shader_parameter("time_override", t)
	# Snap hovered lift immediately for deterministic Metal 4 captures
	for cid in _wedges.keys():
		var w: Dictionary = _wedges[cid]
		var target_y: float = float(w["target_lift_y"])
		w["lift_y"] = target_y
		var w_root: Node3D = w["root"] as Node3D
		if w_root != null and is_instance_valid(w_root):
			w_root.position.y = target_y
		var hl_mi: MeshInstance3D = w["highlight_mi"] as MeshInstance3D
		var hl_mat: StandardMaterial3D = w["highlight_mat"] as StandardMaterial3D
		if hl_mi != null and hl_mat != null:
			var t_lit: float = clampf(target_y / maxf(HOVER_LIFT_M, 0.1), 0.0, 1.0)
			hl_mi.visible = t_lit > 0.02
			hl_mat.albedo_color.a = t_lit * 0.82
			hl_mat.emission_energy_multiplier = 2.5 * t_lit
	_step_cloud_puffs(0.0)


func get_disc_metrics() -> Dictionary:
	return {
		"built": _built,
		"wedge_count": _wedges.size(),
		"water_wedges_count": _water_wedges_count,
		"has_tokyo_satellite": _tokyo_orb_root != null and is_instance_valid(_tokyo_orb_root),
		"has_cloud_sea": _cloud_sea_mi != null and is_instance_valid(_cloud_sea_mi),
		"cloud_puffs_count": _cloud_puff_states.size(),
		"raw_primitive_count": count_raw_primitives(),
		"hovered_city_id": _hovered_city_id,
	}


func count_raw_primitives() -> int:
	var count: int = 0
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var m: Mesh = (n as MeshInstance3D).mesh
			if m is PrimitiveMesh:
				count += 1
		elif n is MultiMeshInstance3D:
			var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
			if mm != null and mm.mesh is PrimitiveMesh:
				count += 1
		for ch in n.get_children():
			stack.append(ch)
	return count


# =============================================================================
# 1. Sculpted Geological Cross-Section Rim & Underbelly (Pure ArrayMesh)
# =============================================================================

func _build_geological_rim(parent: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs: int = 84
	# 6 vertical strata profile rings: [y, radius, color, cliff_undulation]
	# Stepped slightly outward along the upper terracotta/ochre bands so the warm geological
	# cross-section stripes read boldly from the elevated 3/4 World Atlas orbit camera!
	var strata: Array[Array] = [
		[0.36, DISC_RADIUS_M + 0.55, Color("#E8D6B4"), 0.06],   # Upper travertine lip
		[0.08, DISC_RADIUS_M + 0.92, Color("#CC8B52"), 0.14],   # Warm sandstone cornice
		[-1.35, DISC_RADIUS_M + 1.05, Color("#A84E2C"), 0.34],  # Rich burnt terracotta stratum
		[-2.95, DISC_RADIUS_M + 0.55, Color("#C47A38"), 0.44],  # Golden ochre sandstone band
		[-4.65, DISC_RADIUS_M - 1.15, Color("#623326"), 0.48],  # Deep sienna shale
		[-6.45, DISC_RADIUS_M - 5.80, Color("#333646"), 0.55],  # Dark volcanic basalt bevel
		[-8.80, 10.2, Color("#242738"), 0.40],                  # Sculpted rocky bowl taper
	]

	for ri in range(strata.size() - 1):
		var s0: Array = strata[ri]
		var s1: Array = strata[ri + 1]
		var y0: float = float(s0[0])
		var y1: float = float(s1[0])
		var r0: float = float(s0[1])
		var r1: float = float(s1[1])
		var c0: Color = s0[2] as Color
		var c1: Color = s1[2] as Color
		var u0: float = float(s0[3])
		var u1: float = float(s1[3])

		for si in range(segs):
			var a0: float = (float(si) / float(segs)) * TAU
			var a1: float = (float(si + 1) / float(segs)) * TAU
			var n0a: float = 1.0 + u0 * 0.018 * (sin(a0 * 14.0 + float(ri) * 1.7) + 0.5 * cos(a0 * 29.0))
			var n0b: float = 1.0 + u0 * 0.018 * (sin(a1 * 14.0 + float(ri) * 1.7) + 0.5 * cos(a1 * 29.0))
			var n1a: float = 1.0 + u1 * 0.018 * (sin(a0 * 14.0 + float(ri + 1) * 1.7) + 0.5 * cos(a0 * 29.0))
			var n1b: float = 1.0 + u1 * 0.018 * (sin(a1 * 14.0 + float(ri + 1) * 1.7) + 0.5 * cos(a1 * 29.0))

			var p00 := Vector3(cos(a0) * r0 * n0a, y0, sin(a0) * r0 * n0a)
			var p10 := Vector3(cos(a1) * r0 * n0b, y0, sin(a1) * r0 * n0b)
			var p11 := Vector3(cos(a1) * r1 * n1b, y1, sin(a1) * r1 * n1b)
			var p01 := Vector3(cos(a0) * r1 * n1a, y1, sin(a0) * r1 * n1a)
			# Audit P1-1: Strictly outward-facing clockwise winding (p00 -> p01 -> p11 -> p10) so ALL
			# terracotta/ochre/sienna/basalt geological strata face the camera cleanly!
			_emit_tri_vc(st, p00, p01, p11, c0, c1, c1)
			_emit_tri_vc(st, p00, p11, p10, c0, c1, c0)

	# Close rocky bottom keel to central spire at (0, -10.8, 0) with outward-downward winding!
	var keel_tip := Vector3(0.0, -10.8, 0.0)
	var last_r: float = float(strata[strata.size() - 1][1])
	var last_y: float = float(strata[strata.size() - 1][0])
	for si in range(segs):
		var a0: float = (float(si) / float(segs)) * TAU
		var a1: float = (float(si + 1) / float(segs)) * TAU
		var p0 := Vector3(cos(a0) * last_r, last_y, sin(a0) * last_r)
		var p1 := Vector3(cos(a1) * last_r, last_y, sin(a1) * last_r)
		_emit_tri_vc(st, p0, keel_tip, p1, Color("#2E3142"), Color("#1E2030"), Color("#2E3142"))

	# Top beveled dark-bronze & antique gold rim collar around circumference (replaces harsh chalk ring!)
	for si in range(segs):
		var a0: float = (float(si) / float(segs)) * TAU
		var a1: float = (float(si + 1) / float(segs)) * TAU
		var pi0 := Vector3(cos(a0) * (DISC_RADIUS_M - 0.15), 0.34, sin(a0) * (DISC_RADIUS_M - 0.15))
		var pi1 := Vector3(cos(a1) * (DISC_RADIUS_M - 0.15), 0.34, sin(a1) * (DISC_RADIUS_M - 0.15))
		var po1 := Vector3(cos(a1) * (DISC_RADIUS_M + 0.58), 0.32, sin(a1) * (DISC_RADIUS_M + 0.58))
		var po0 := Vector3(cos(a0) * (DISC_RADIUS_M + 0.58), 0.32, sin(a0) * (DISC_RADIUS_M + 0.58))
		_emit_quad_vc(st, pi0, po0, po1, pi1, Color("#C69A54"), Color("#8A6738"))

	st.generate_normals()
	var rim_mi := MeshInstance3D.new()
	rim_mi.name = "DiscGeologicalRim"
	rim_mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.86
	mat.metallic = 0.04
	rim_mi.material_override = mat
	parent.add_child(rim_mi)


func _build_central_hub_and_spokes(parent: Node3D) -> void:
	## v7 Chrono-Astrolabe Compass Nexus + ultra-fine sunken patinated bronze seam hairlines
	## (eliminates the thick white pizza-slice dividers so the 14 cities read as one sculpted diorama!).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Stepped obsidian-slate & brushed brass compass medallion at disc center
	_append_prism_ring(st, Vector3(0.0, 0.0, 0.0), HUB_RADIUS_M + 0.42, 0.44, 32, Color("#242938"), Color("#181C28"))
	_append_prism_ring(st, Vector3(0.0, 0.44, 0.0), HUB_RADIUS_M * 0.84, 0.24, 32, Color("#D8AE5C"), Color("#9E7734"))
	_append_prism_ring(st, Vector3(0.0, 0.68, 0.0), HUB_RADIUS_M * 0.52, 0.28, 24, Color("#2B3142"), Color("#1C202D"))
	_append_cone(st, Vector3(0.0, 0.96, 0.0), 0.92, 1.35, 16, Color("#E5BD6E"), Color("#FFF0C8"))

	# 4 Cardinal Brass Compass Rose Needles (N/E/S/W) around central pedestal
	for ci in range(4):
		var ca: float = float(ci) * PI * 0.5
		var cdir := Vector3(cos(ca), 0.0, sin(ca))
		var cperp := Vector3(-cdir.z, 0.0, cdir.x)
		var p_base_l := cdir * (HUB_RADIUS_M * 0.48) - cperp * 0.34 + Vector3(0.0, 0.72, 0.0)
		var p_base_r := cdir * (HUB_RADIUS_M * 0.48) + cperp * 0.34 + Vector3(0.0, 0.72, 0.0)
		var p_tip := cdir * (HUB_RADIUS_M + 0.95) + Vector3(0.0, 0.56, 0.0)
		var p_ridge := cdir * (HUB_RADIUS_M * 0.76) + Vector3(0.0, 0.92, 0.0)
		_emit_tri_vc(st, p_base_l, p_tip, p_ridge, Color("#E8C472"), Color("#FFF2CF"), Color("#F5D78E"))
		_emit_tri_vc(st, p_ridge, p_tip, p_base_r, Color("#F5D78E"), Color("#FFF2CF"), Color("#B98B3A"))

	# 14 Ultra-Fine Recessed Antique-Bronze Meridian Hairlines (flush with terrain - zero pizza slices!)
	var step: float = TAU / float(WEDGE_COUNT)
	for i in range(WEDGE_COUNT):
		var a: float = float(i) * step - PI * 0.5
		var dir := Vector3(cos(a), 0.0, sin(a))
		var perp := Vector3(-dir.z, 0.0, dir.x) * 0.055
		var p_in: Vector3 = dir * (HUB_RADIUS_M + 0.22)
		var p_out: Vector3 = dir * (DISC_RADIUS_M - 0.12)
		var y_top: float = 0.18
		var c_line := Color("#6D5944")
		var c_out := Color("#9A7B52")
		_emit_quad_vc(st, p_in - perp + Vector3(0, y_top, 0), p_out - perp + Vector3(0, y_top, 0), p_out + perp + Vector3(0, y_top, 0), p_in + perp + Vector3(0, y_top, 0), c_line, c_out)

	st.generate_normals()
	var hub_mi := MeshInstance3D.new()
	hub_mi.name = "DiscNexusAndSpokes"
	hub_mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.34
	mat.metallic = 0.52
	hub_mi.material_override = mat
	parent.add_child(hub_mi)

	# Levitating luminous octahedron prism above the central compass rose!
	var cst := SurfaceTool.new()
	cst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top_p := Vector3(0.0, 0.95, 0.0)
	var bot_p := Vector3(0.0, -0.78, 0.0)
	var cr: float = 0.56
	var ring_pts: Array[Vector3] = [
		Vector3(cr, 0.0, 0.0), Vector3(0.0, 0.0, cr),
		Vector3(-cr, 0.0, 0.0), Vector3(0.0, 0.0, -cr),
	]
	for ri in range(4):
		var a_p := ring_pts[ri]
		var b_p := ring_pts[(ri + 1) % 4]
		_emit_tri_vc(cst, a_p, b_p, top_p, Color("#FFE7A0"), Color("#FFD36B"), Color("#FFF9E5"))
		_emit_tri_vc(cst, b_p, a_p, bot_p, Color("#E68B3C"), Color("#FF5630"), Color("#FFE7A0"))
	cst.generate_normals()
	_hub_crystal_mi = MeshInstance3D.new()
	_hub_crystal_mi.name = "AstrolabeNexusCrystal"
	_hub_crystal_mi.mesh = cst.commit()
	_hub_crystal_mi.position = Vector3(0.0, 3.05, 0.0)
	var cmat := StandardMaterial3D.new()
	cmat.vertex_color_use_as_albedo = true
	cmat.roughness = 0.15
	cmat.metallic = 0.25
	cmat.emission_enabled = true
	cmat.emission = Color("#FFC966")
	cmat.emission_energy_multiplier = 1.35
	_hub_crystal_mi.material_override = cmat
	parent.add_child(_hub_crystal_mi)


func _build_orbital_astrolabe_ring(parent: Node3D) -> void:
	## Floating brushed-brass orbital latitude ring with 56 degree ticks framing the entire diorama!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 96
	var r_in: float = DISC_RADIUS_M + 2.30
	var r_out: float = DISC_RADIUS_M + 2.74
	var y_top: float = 0.42
	var y_bot: float = 0.16
	var c_brass_hi := Color("#E8C474")
	var c_brass_lo := Color("#9A7434")

	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var ca0 := cos(a0); var sa0 := sin(a0)
		var ca1 := cos(a1); var sa1 := sin(a1)
		var ti0 := Vector3(ca0 * r_in, y_top, sa0 * r_in)
		var ti1 := Vector3(ca1 * r_in, y_top, sa1 * r_in)
		var to1 := Vector3(ca1 * r_out, y_top, sa1 * r_out)
		var to0 := Vector3(ca0 * r_out, y_top, sa0 * r_out)
		var bo1 := Vector3(ca1 * r_out, y_bot, sa1 * r_out)
		var bo0 := Vector3(ca0 * r_out, y_bot, sa0 * r_out)
		var bi0 := Vector3(ca0 * r_in, y_bot, sa0 * r_in)
		var bi1 := Vector3(ca1 * r_in, y_bot, sa1 * r_in)
		_emit_quad_vc(st, ti0, to0, to1, ti1, c_brass_hi, c_brass_hi)
		_emit_quad_vc(st, to0, bo0, bo1, to1, c_brass_hi, c_brass_lo)
		_emit_quad_vc(st, ti1, bi1, bi0, ti0, c_brass_hi, c_brass_lo)

	# 56 radial compass tick finials around the brass orbital halo
	for ti in range(56):
		var ang: float = (float(ti) / 56.0) * TAU
		var is_major: bool = (ti % 14 == 0)
		var is_mid: bool = (ti % 7 == 0)
		var t_len: float = 1.55 if is_major else (0.95 if is_mid else 0.52)
		var t_w: float = 0.24 if is_major else 0.11
		var t_h: float = 0.42 if is_major else 0.20
		var center_r: float = r_out + t_len * 0.5 - 0.05
		var pos := Vector3(cos(ang) * center_r, y_top + t_h * 0.3, sin(ang) * center_r)
		_append_rotated_box(st, pos, Vector3(t_len, t_h, t_w), -ang, c_brass_lo, Color("#FFF0C2") if is_major else c_brass_hi)

	st.generate_normals()
	_orbital_ring_mi = MeshInstance3D.new()
	_orbital_ring_mi.name = "OuterBrassAstrolabeRing"
	_orbital_ring_mi.mesh = st.commit()
	var omat := StandardMaterial3D.new()
	omat.vertex_color_use_as_albedo = true
	omat.roughness = 0.28
	omat.metallic = 0.65
	omat.emission_enabled = true
	omat.emission = Color("#D9A54A")
	omat.emission_energy_multiplier = 0.22
	_orbital_ring_mi.material_override = omat
	_orbital_ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(_orbital_ring_mi)


func _build_global_flight_arcs(parent: Node3D) -> void:
	## Soaring luminous golden transit ribbons arching gently above the diorama linking continents!
	var routes: Array[Array] = [
		["nyc_manhattan_lower", "london_soho", 9.5],
		["london_soho", "tokyo_shibuya", 11.2],
		["tokyo_shibuya", "singapore_marina", 8.4],
		["nyc_manhattan_lower", "mexico_city_roma", 6.8],
		["mexico_city_roma", "santiago_lastarria", 8.2],
		["london_soho", "nouakchott_beach", 7.2],
		["seoul_hongdae", "tokyo_shibuya", 6.2],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps: int = 24
	var half_w: float = 0.14

	for rt in routes:
		var a_id: String = String(rt[0])
		var b_id: String = String(rt[1])
		var arc_h: float = float(rt[2])
		var p_a: Vector3 = _get_local_arc_anchor(a_id)
		var p_b: Vector3 = _get_local_arc_anchor(b_id)
		if p_a == Vector3.ZERO or p_b == Vector3.ZERO:
			continue
		var mid: Vector3 = (p_a + p_b) * 0.5 + Vector3(0.0, arc_h, 0.0)

		var prev_l := Vector3.ZERO
		var prev_r := Vector3.ZERO
		var prev_c := Color.WHITE
		for s in range(steps + 1):
			var t: float = float(s) / float(steps)
			var omt: float = 1.0 - t
			var pt: Vector3 = (omt * omt) * p_a + (2.0 * omt * t) * mid + (t * t) * p_b
			var tang: Vector3 = (2.0 * omt * (mid - p_a) + 2.0 * t * (p_b - mid)).normalized()
			var side: Vector3 = tang.cross(Vector3.UP)
			if side.length_squared() < 0.001:
				side = Vector3.RIGHT
			else:
				side = side.normalized()
			var edge_a: float = sin(t * PI)
			var cur_w: float = half_w * (0.45 + 0.85 * edge_a)
			var cur_l: Vector3 = pt - side * cur_w
			var cur_r: Vector3 = pt + side * cur_w
			var col := Color("#FFE6A8").lerp(Color("#FF9955"), absf(t - 0.5) * 1.4)
			col.a = clampf(0.18 + 0.78 * edge_a, 0.0, 0.96)
			if s > 0:
				_emit_quad_vc(st, prev_l, prev_r, cur_r, cur_l, prev_c, col)
			prev_l = cur_l
			prev_r = cur_r
			prev_c = col

	st.generate_normals()
	_flight_arcs_mi = MeshInstance3D.new()
	_flight_arcs_mi.name = "GlobalFlightArcs"
	_flight_arcs_mi.mesh = st.commit()
	_flight_arcs_mat = StandardMaterial3D.new()
	_flight_arcs_mat.vertex_color_use_as_albedo = true
	_flight_arcs_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flight_arcs_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flight_arcs_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_flight_arcs_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flight_arcs_mat.emission_enabled = true
	_flight_arcs_mat.emission = Color("#FFDC8A")
	_flight_arcs_mat.emission_energy_multiplier = 1.65
	_flight_arcs_mi.material_override = _flight_arcs_mat
	_flight_arcs_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(_flight_arcs_mi)


func _get_local_arc_anchor(city_id: String) -> Vector3:
	if city_id == "tokyo_shibuya" and _tokyo_orb_root != null:
		return _tokyo_orb_pos + Vector3(0.0, 2.2, 0.0)
	if _wedges.has(city_id):
		var amid: float = float((_wedges[city_id] as Dictionary).get("mid_angle", 0.0))
		return Vector3(cos(amid) * 20.5, 2.8, sin(amid) * 20.5)
	return Vector3.ZERO


# =============================================================================
# 2. 14 Individual Miniature City Diorama Wedges (Pure ArrayMesh + Caustic Bays)
# =============================================================================

func _build_city_wedge(parent: Node3D, idx: int, cid: String, a0: float, a1: float) -> void:
	var w_root := Node3D.new()
	w_root.name = "Wedge_%02d_%s" % [idx, cid]
	parent.add_child(w_root)

	var amid: float = 0.5 * (a0 + a1)
	var a_pad: float = 0.009  # Keep slight clearance inside divider spokes
	var wa0: float = a0 + a_pad
	var wa1: float = a1 - a_pad
	var spec: Dictionary = CityRegistryCls.get_city_spec(cid)
	var accent := Color(String(spec.get("accent_hex", "#E8A838")))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var biome: Dictionary = _get_city_diorama_profile(cid)
	var g_in: Color = biome["ground_inner"] as Color
	var g_out: Color = biome["ground_outer"] as Color
	var has_water: bool = bool(biome["has_water"])
	var water_r_start: float = float(biome.get("water_r_start", 25.0))

	# A. Sculpted Pie-Slice Terrain Deck (6 radial bands x 6 angular steps for organic hills/coves!)
	var r_steps: int = 6
	var a_steps: int = 6
	var r_min: float = HUB_RADIUS_M + 0.25
	var r_max: float = DISC_RADIUS_M - 0.20

	for ri in range(r_steps):
		var t0: float = float(ri) / float(r_steps)
		var t1: float = float(ri + 1) / float(r_steps)
		var r0: float = lerpf(r_min, r_max, t0)
		var r1: float = lerpf(r_min, r_max, t1)
		for ai in range(a_steps):
			var u0: float = float(ai) / float(a_steps)
			var u1: float = float(ai + 1) / float(a_steps)
			var ang0: float = lerpf(wa0, wa1, u0)
			var ang1: float = lerpf(wa0, wa1, u1)

			var h00: float = _wedge_terrain_height(cid, t0, u0)
			var h10: float = _wedge_terrain_height(cid, t0, u1)
			var h11: float = _wedge_terrain_height(cid, t1, u1)
			var h01: float = _wedge_terrain_height(cid, t1, u0)

			var c0: Color = g_in.lerp(g_out, t0)
			var c1: Color = g_in.lerp(g_out, t1)
			if h01 > 1.8:
				c1 = c1.lerp(biome.get("peak_color", Color("#EAEFF5")) as Color, clampf((h01 - 1.8) / 4.2, 0.0, 0.92))

			var p00 := Vector3(cos(ang0) * r0, h00, sin(ang0) * r0)
			var p10 := Vector3(cos(ang1) * r0, h10, sin(ang1) * r0)
			var p11 := Vector3(cos(ang1) * r1, h11, sin(ang1) * r1)
			var p01 := Vector3(cos(ang0) * r1, h01, sin(ang0) * r1)
			_emit_quad_vc(st, p00, p01, p11, p10, c0, c1)

	# B. Audit P1-2: Solid travertine/terracotta underside skirt around each wedge so hovered lift never exposes a void!
	var skirt_bot_y: float = -1.15
	for ai in range(a_steps):
		var u0: float = float(ai) / float(a_steps)
		var u1: float = float(ai + 1) / float(a_steps)
		var ang0: float = lerpf(wa0, wa1, u0)
		var ang1: float = lerpf(wa0, wa1, u1)
		var h0: float = _wedge_terrain_height(cid, 1.0, u0)
		var h1: float = _wedge_terrain_height(cid, 1.0, u1)
		var sp00 := Vector3(cos(ang0) * r_max, h0, sin(ang0) * r_max)
		var sp10 := Vector3(cos(ang1) * r_max, h1, sin(ang1) * r_max)
		var sp11 := Vector3(cos(ang1) * r_max, skirt_bot_y, sin(ang1) * r_max)
		var sp01 := Vector3(cos(ang0) * r_max, skirt_bot_y, sin(ang0) * r_max)
		_emit_tri_vc(st, sp00, sp01, sp11, Color("#E6D2B2"), Color("#B8623E"), Color("#B8623E"))
		_emit_tri_vc(st, sp00, sp11, sp10, Color("#E6D2B2"), Color("#B8623E"), Color("#E6D2B2"))
	for ri in range(r_steps):
		var t0: float = float(ri) / float(r_steps)
		var t1: float = float(ri + 1) / float(r_steps)
		var r0: float = lerpf(r_min, r_max, t0)
		var r1: float = lerpf(r_min, r_max, t1)
		var hl0: float = _wedge_terrain_height(cid, t0, 0.0)
		var hl1: float = _wedge_terrain_height(cid, t1, 0.0)
		# Audit P1-2b: Strictly outward-facing radial side-skirts (-theta on wa0, +theta on wa1) so lifted hover wedges never show open gaps!
		_emit_tri_vc(st, Vector3(cos(wa0) * r0, hl0, sin(wa0) * r0), Vector3(cos(wa0) * r1, skirt_bot_y, sin(wa0) * r1), Vector3(cos(wa0) * r1, hl1, sin(wa0) * r1), Color("#D8C6A8"), Color("#8F5A3E"), Color("#D8C6A8"))
		_emit_tri_vc(st, Vector3(cos(wa0) * r0, hl0, sin(wa0) * r0), Vector3(cos(wa0) * r0, skirt_bot_y, sin(wa0) * r0), Vector3(cos(wa0) * r1, skirt_bot_y, sin(wa0) * r1), Color("#D8C6A8"), Color("#8F5A3E"), Color("#8F5A3E"))
		var hr0: float = _wedge_terrain_height(cid, t0, 1.0)
		var hr1: float = _wedge_terrain_height(cid, t1, 1.0)
		_emit_tri_vc(st, Vector3(cos(wa1) * r1, hr1, sin(wa1) * r1), Vector3(cos(wa1) * r0, skirt_bot_y, sin(wa1) * r0), Vector3(cos(wa1) * r0, hr0, sin(wa1) * r0), Color("#D8C6A8"), Color("#8F5A3E"), Color("#D8C6A8"))
		_emit_tri_vc(st, Vector3(cos(wa1) * r1, hr1, sin(wa1) * r1), Vector3(cos(wa1) * r1, skirt_bot_y, sin(wa1) * r1), Vector3(cos(wa1) * r0, skirt_bot_y, sin(wa1) * r0), Color("#D8C6A8"), Color("#8F5A3E"), Color("#8F5A3E"))

	# C. City-Specific Iconic Miniature Architecture, Skyline Clusters, Bridges, Peaks & Foliage!
	_populate_wedge_landmarks(st, cid, wa0, wa1, amid, r_min, r_max, biome)

	st.generate_normals()
	var terrain_mi := MeshInstance3D.new()
	terrain_mi.name = "DioramaMesh_%s" % cid
	terrain_mi.mesh = st.commit()
	var t_mat := StandardMaterial3D.new()
	t_mat.vertex_color_use_as_albedo = true
	t_mat.albedo_color = Color(0.84, 0.80, 0.76)
	t_mat.roughness = 0.84
	t_mat.metallic = 0.04
	terrain_mi.material_override = t_mat
	w_root.add_child(terrain_mi)

	# C. Stylized Caustic Turquoise Bay / River Mesh (on all 7 coastal/riverfront cities!)
	if has_water:
		_water_wedges_count += 1
		var w_mi := _build_wedge_caustic_water(wa0 + 0.006, wa1 - 0.006, water_r_start, r_max - 0.15, cid)
		w_root.add_child(w_mi)

	# D. Audit P1-2: Sleek translucent golden edge-trim highlight hugging the outer stone curb (never blocking water!)
	var hl_st := SurfaceTool.new()
	hl_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h_segs: int = 12
	for hi in range(h_segs):
		var ha0: float = lerpf(wa0, wa1, float(hi) / float(h_segs))
		var ha1: float = lerpf(wa0, wa1, float(hi + 1) / float(h_segs))
		var p_in0 := Vector3(cos(ha0) * (r_max - 0.12), 0.52, sin(ha0) * (r_max - 0.12))
		var p_in1 := Vector3(cos(ha1) * (r_max - 0.12), 0.52, sin(ha1) * (r_max - 0.12))
		var p_out1 := Vector3(cos(ha1) * (r_max + 0.42), 0.54, sin(ha1) * (r_max + 0.42))
		var p_out0 := Vector3(cos(ha0) * (r_max + 0.42), 0.54, sin(ha0) * (r_max + 0.42))
		_emit_quad_vc(hl_st, p_in0, p_out0, p_out1, p_in1, accent, Color("#FFF0C0"))
	hl_st.generate_normals()
	var hl_mi := MeshInstance3D.new()
	hl_mi.name = "WedgeHighlight_%s" % cid
	hl_mi.mesh = hl_st.commit()
	hl_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var hl_mat := StandardMaterial3D.new()
	hl_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hl_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hl_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	hl_mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.0)
	hl_mat.emission_enabled = true
	hl_mat.emission = accent.lerp(Color("#FFE89A"), 0.55)
	hl_mat.emission_energy_multiplier = 0.0
	hl_mi.material_override = hl_mat
	hl_mi.visible = false
	w_root.add_child(hl_mi)

	_wedges[cid] = {
		"root": w_root,
		"highlight_mi": hl_mi,
		"highlight_mat": hl_mat,
		"mid_angle": amid,
		"a0": a0,
		"a1": a1,
		"lift_y": 0.0,
		"target_lift_y": 0.0,
		"spec": spec,
		"has_water": has_water,
	}


func _build_wedge_caustic_water(wa0: float, wa1: float, r_in: float, r_out: float, cid: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a_segs: int = 10
	var r_segs: int = 5
	var y_water: float = 0.32
	for ri in range(r_segs):
		var v0: float = float(ri) / float(r_segs)
		var v1: float = float(ri + 1) / float(r_segs)
		var r0: float = lerpf(r_in, r_out, v0)
		var r1: float = lerpf(r_in, r_out, v1)
		for ai in range(a_segs):
			var u0: float = float(ai) / float(a_segs)
			var u1: float = float(ai + 1) / float(a_segs)
			var a0: float = lerpf(wa0, wa1, u0)
			var a1: float = lerpf(wa0, wa1, u1)
			var p00 := Vector3(cos(a0) * r0, y_water, sin(a0) * r0)
			var p10 := Vector3(cos(a1) * r0, y_water, sin(a1) * r0)
			var p11 := Vector3(cos(a1) * r1, y_water, sin(a1) * r1)
			var p01 := Vector3(cos(a0) * r1, y_water, sin(a0) * r1)
			_emit_quad_uv(st, p00, p01, p11, p10, Vector2(u0, v0), Vector2(u0, v1), Vector2(u1, v1), Vector2(u1, v0), Vector3.UP)
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "WedgeWater_%s" % cid
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sh := _get_caustic_shader()
	if sh != null:
		var sm := ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter("water_mode", 2.0)
		sm.set_shader_parameter("shallow_color", Color(0.04, 0.72, 0.78, 0.94))
		sm.set_shader_parameter("mid_color", Color(0.02, 0.44, 0.78, 0.97))
		sm.set_shader_parameter("deep_color", Color(0.02, 0.18, 0.52, 0.99))
		sm.set_shader_parameter("caustic_scale", 15.0)
		sm.set_shader_parameter("caustic_strength", 1.18)
		sm.set_shader_parameter("foam_width", 0.11)
		sm.set_shader_parameter("sparkle_strength", 0.55)
		mi.material_override = sm
		_water_mats.append(sm)
	else:
		var fb := StandardMaterial3D.new()
		fb.albedo_color = Color("#22B8D8")
		fb.roughness = 0.08
		mi.material_override = fb
	return mi


func _get_city_diorama_profile(cid: String) -> Dictionary:
	match cid:
		"nyc_manhattan_lower":
			return {"ground_inner": Color("#4EA354"), "ground_outer": Color("#6E7B8C"), "bldg": Color("#C9B496"), "roof": Color("#7A8698"), "foliage": Color("#44B650"), "has_water": true, "water_r_start": 27.5}
		"singapore_marina":
			return {"ground_inner": Color("#38A86C"), "ground_outer": Color("#3A8C78"), "bldg": Color("#D4E4EA"), "roof": Color("#3CE4C0"), "foliage": Color("#2EC66E"), "has_water": true, "water_r_start": 23.0}
		"seoul_hongdae":
			return {"ground_inner": Color("#9A8E80"), "ground_outer": Color("#548F58"), "bldg": Color("#C28A6C"), "roof": Color("#424C60"), "foliage": Color("#F598B8"), "has_water": false, "peak_color": Color("#467C52")}
		"peshawar_bazaar":
			return {"ground_inner": Color("#D8A66E"), "ground_outer": Color("#B87A4A"), "bldg": Color("#DC985E"), "roof": Color("#A85A34"), "foliage": Color("#6A9E4A"), "has_water": false, "peak_color": Color("#C89B74")}
		"nouakchott_atlantic":
			return {"ground_inner": Color("#E8C07A"), "ground_outer": Color("#DCAA62"), "bldg": Color("#E2B06E"), "roof": Color("#C97840"), "foliage": Color("#66984A"), "has_water": true, "water_r_start": 22.5}
		"london_soho":
			return {"ground_inner": Color("#7E828A"), "ground_outer": Color("#4E8E5A"), "bldg": Color("#B87058"), "roof": Color("#4C5464"), "foliage": Color("#4BA056"), "has_water": true, "water_r_start": 28.0}
		"rosario_parana":
			return {"ground_inner": Color("#7EC068"), "ground_outer": Color("#B6B29E"), "bldg": Color("#E4DCCE"), "roof": Color("#6BC4EE"), "foliage": Color("#9C7CE8"), "has_water": true, "water_r_start": 25.0}
		"santiago_lastarria":
			return {"ground_inner": Color("#C8A888"), "ground_outer": Color("#8A7668"), "bldg": Color("#D89E72"), "roof": Color("#9A503C"), "foliage": Color("#5CA656"), "has_water": false, "peak_color": Color("#F4F8FF")}
		"manta_malecon":
			return {"ground_inner": Color("#ECD098"), "ground_outer": Color("#E6C484"), "bldg": Color("#F0EFE8"), "roof": Color("#38C8DC"), "foliage": Color("#46BA54"), "has_water": true, "water_r_start": 21.0}
		"toronto_distillery":
			return {"ground_inner": Color("#986A58"), "ground_outer": Color("#6A8A68"), "bldg": Color("#B85A46"), "roof": Color("#5A6878"), "foliage": Color("#E46838"), "has_water": true, "water_r_start": 26.5}
		"san_salvador_centro":
			return {"ground_inner": Color("#58A854"), "ground_outer": Color("#3B7A44"), "bldg": Color("#EFEAE0"), "roof": Color("#54B6E8"), "foliage": Color("#309C44"), "has_water": false, "peak_color": Color("#4E7A48")}
		"austin_soco":
			return {"ground_inner": Color("#94B25C"), "ground_outer": Color("#769850"), "bldg": Color("#E0B88A"), "roof": Color("#FF7A3C"), "foliage": Color("#5AA648"), "has_water": false, "peak_color": Color("#82A658")}
		"mexico_city_coyoacan":
			return {"ground_inner": Color("#D2825C"), "ground_outer": Color("#8A6E5C"), "bldg": Color("#E27248"), "roof": Color("#2E64B8"), "foliage": Color("#9A6CE8"), "has_water": false, "peak_color": Color("#F2F6FC")}
		"san_francisco_bay":
			return {"ground_inner": Color("#7AB66C"), "ground_outer": Color("#649C64"), "bldg": Color("#EEDAC6"), "roof": Color("#D84836"), "foliage": Color("#46A454"), "has_water": true, "water_r_start": 23.0}
		_:
			return {"ground_inner": Color("#6EA85C"), "ground_outer": Color("#8A8478"), "bldg": Color("#C8BEA8"), "roof": Color("#5A6878"), "foliage": Color("#4CA454"), "has_water": false}


func _wedge_terrain_height(cid: String, radial_t: float, ang_u: float) -> float:
	var h: float = 0.42
	# Audit P1-2: Smooth outer edge taper -> 0.0 at radial_t = 1.0 so NO mountain slab ever overhangs the disc rim!
	var rim_taper: float = smoothstep(1.0, 0.82, radial_t)
	var ang_taper: float = smoothstep(0.0, 0.14, ang_u) * smoothstep(1.0, 0.86, ang_u)
	match cid:
		"santiago_lastarria":
			# Dramatic snow-capped Andes foothills cresting cleanly inside the rim!
			if radial_t > 0.48:
				var ridge: float = sin(clampf((radial_t - 0.48) / 0.52, 0.0, 1.0) * PI) * 4.4
				h += ridge * (0.65 + 0.35 * sin(ang_u * PI * 2.4 + 0.4)) * rim_taper * ang_taper
		"san_salvador_centro":
			var d_vol: float = Vector2(radial_t - 0.70, (ang_u - 0.5) * 1.6).length()
			h += maxf(0.0, 1.0 - d_vol / 0.32) * 5.2 * rim_taper
		"mexico_city_coyoacan":
			var d_pop: float = Vector2(radial_t - 0.74, (ang_u - 0.52) * 1.5).length()
			h += maxf(0.0, 1.0 - d_pop / 0.28) * 4.4 * rim_taper
		"peshawar_bazaar":
			if radial_t > 0.56:
				h += sin(clampf((radial_t - 0.56) / 0.44, 0.0, 1.0) * PI) * 3.2 * (0.7 + 0.3 * sin(ang_u * PI * 3.0)) * rim_taper * ang_taper
		"seoul_hongdae":
			var d_nam: float = Vector2(radial_t - 0.68, (ang_u - 0.5) * 1.5).length()
			h += maxf(0.0, 1.0 - d_nam / 0.32) * 3.2 * rim_taper
		"san_francisco_bay":
			if radial_t < 0.60:
				h += sin(radial_t * PI / 0.60) * 1.65
			else:
				h = 0.16
		"nouakchott_atlantic":
			if radial_t < 0.58:
				h += (0.95 * sin(radial_t * 10.0 + ang_u * 4.0) * 0.5 + 0.65) * rim_taper
			else:
				h = 0.14
		"singapore_marina", "manta_malecon", "rosario_parana", "nyc_manhattan_lower", "toronto_distillery", "london_soho":
			var water_t: float = 0.66
			if cid == "manta_malecon" or cid == "singapore_marina":
				water_t = 0.58
			if radial_t > water_t:
				h = 0.14
	return h


func _populate_wedge_landmarks(
	st: SurfaceTool,
	cid: String,
	wa0: float,
	wa1: float,
	amid: float,
	r_min: float,
	r_max: float,
	biome: Dictionary
) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cid) + 19019

	var b_col: Color = biome["bldg"] as Color
	var r_col: Color = biome["roof"] as Color
	var f_col: Color = biome["foliage"] as Color
	var has_water: bool = bool(biome["has_water"])
	var build_max_r: float = float(biome.get("water_r_start", r_max - 2.0)) - 1.5 if has_water else (r_max - 3.5)

	# 1. Clustered miniature urban blocks + lush sunlit tree canopies filling the wedge cleanly
	for bi in range(12):
		var frac_r: float = rng.randf_range(0.14, 0.88)
		var r_pos: float = lerpf(r_min + 2.2, build_max_r, frac_r)
		var ang: float = lerpf(wa0 + 0.04, wa1 - 0.04, rng.randf_range(0.08, 0.92))
		var t_r: float = clampf((r_pos - r_min) / maxf(r_max - r_min, 1.0), 0.0, 1.0)
		var u_a: float = clampf((ang - wa0) / maxf(wa1 - wa0, 0.01), 0.0, 1.0)
		var base_y: float = _wedge_terrain_height(cid, t_r, u_a)
		var pos := Vector3(cos(ang) * r_pos, base_y, sin(ang) * r_pos)
		var bw: float = rng.randf_range(1.1, 2.2)
		var bd: float = rng.randf_range(1.1, 2.2)
		var bh: float = rng.randf_range(1.4, 3.8)
		if cid == "nyc_manhattan_lower" or cid == "singapore_marina" or cid == "toronto_distillery":
			bh *= 1.45
		elif cid == "nouakchott_atlantic" or cid == "manta_malecon":
			bh *= 0.65
		var shade_c: Color = b_col.lightened(rng.randf_range(-0.10, 0.12))
		_append_rotated_box(st, pos + Vector3(0.0, bh * 0.5, 0.0), Vector3(bw, bh, bd), ang, shade_c.darkened(0.14), shade_c)
		_append_rotated_box(st, pos + Vector3(0.0, bh + 0.14, 0.0), Vector3(bw * 1.06, 0.28, bd * 1.06), ang, r_col.darkened(0.12), r_col)

	# Miniature multi-hue lush tree clusters (zero barren gaps!)
	for ti in range(16):
		var r_pos: float = rng.randf_range(r_min + 2.0, build_max_r + 0.5)
		var ang: float = lerpf(wa0 + 0.03, wa1 - 0.03, rng.randf_range(0.05, 0.95))
		var t_r: float = clampf((r_pos - r_min) / maxf(r_max - r_min, 1.0), 0.0, 1.0)
		var u_a: float = clampf((ang - wa0) / maxf(wa1 - wa0, 0.01), 0.0, 1.0)
		var by: float = _wedge_terrain_height(cid, t_r, u_a)
		var tp := Vector3(cos(ang) * r_pos, by, sin(ang) * r_pos)
		var tc: Color = f_col.lightened(rng.randf_range(-0.12, 0.18))
		var tr: float = rng.randf_range(0.65, 1.25)
		_append_foliage_puff(st, tp + Vector3(0.0, tr * 0.85, 0.0), tr, tc)

	# 2. Unmistakable Hero Silhouette Landmark per City!
	var hero_r: float = lerpf(r_min + 4.5, build_max_r - 1.2, 0.55)
	var hero_p := Vector3(cos(amid) * hero_r, 0.44, sin(amid) * hero_r)
	var fwd := Vector3(cos(amid), 0.0, sin(amid))
	var side := Vector3(-fwd.z, 0.0, fwd.x)

	match cid:
		"nyc_manhattan_lower":
			# Marble Washington Square Arch + Empire State & One WTC stepped spires!
			_append_rotated_box(st, hero_p - side * 1.15 + Vector3(0, 1.6, 0), Vector3(0.85, 3.2, 1.0), amid, Color("#E4DAC8"), Color("#F6EFE2"))
			_append_rotated_box(st, hero_p + side * 1.15 + Vector3(0, 1.6, 0), Vector3(0.85, 3.2, 1.0), amid, Color("#E4DAC8"), Color("#F6EFE2"))
			_append_rotated_box(st, hero_p + Vector3(0, 3.45, 0), Vector3(3.3, 0.95, 1.15), amid, Color("#DDD1BC"), Color("#F8F2E8"))
			var esb_p := hero_p + fwd * 4.8 - side * 1.4
			_append_rotated_box(st, esb_p + Vector3(0, 4.2, 0), Vector3(2.2, 8.4, 2.2), amid, Color("#A8B4C6"), Color("#DCE6F2"))
			_append_cone(st, esb_p + Vector3(0, 8.4, 0), 0.72, 3.4, 8, Color("#DDE8F5"), Color("#FFF2C2"))
			var wtc_p := hero_p + fwd * 4.0 + side * 2.1
			_append_rotated_box(st, wtc_p + Vector3(0, 4.6, 0), Vector3(1.9, 9.2, 1.9), amid, Color("#6EA8DC"), Color("#BCE6FF"))
			_append_cone(st, wtc_p + Vector3(0, 9.2, 0), 0.35, 2.8, 8, Color("#D8EEFF"), Color("#FFFFFF"))
		"singapore_marina":
			# 3 Glowing Sculpted Supertrees + Marina Bay Sands 3-tower SkyPark!
			for s_off in [Vector3(-1.8, 0, -1.0), Vector3(0.0, 0, 0.5), Vector3(1.9, 0, -0.8)]:
				var sp: Vector3 = hero_p + side * s_off.x + fwd * s_off.z
				_append_prism_ring(st, sp, 0.42, 4.2, 8, Color("#964886"), Color("#562A58"))
				_append_cone(st, sp + Vector3(0, 4.0, 0), 2.1, -1.2, 10, Color("#3CE8C4"), Color("#EE5EA8"))
			var mbs_p := hero_p + fwd * 3.8
			for ti in [-1.8, 0.0, 1.8]:
				_append_rotated_box(st, mbs_p + side * ti + Vector3(0, 3.2, 0), Vector3(1.0, 6.4, 1.2), amid, Color("#A8C4D4"), Color("#E6F4FA"))
			_append_rotated_box(st, mbs_p + Vector3(0, 6.7, 0), Vector3(1.5, 0.65, 5.6), amid, Color("#DCEEF6"), Color("#54ECD0"))
		"seoul_hongdae":
			# Swept Hanok Pavilion + Namsan Hill with N-Seoul Tower!
			_append_rotated_box(st, hero_p + Vector3(0, 1.2, 0), Vector3(3.0, 2.4, 2.6), amid, Color("#B46B48"), Color("#D89A72"))
			_append_cone(st, hero_p + Vector3(0, 2.4, 0), 2.7, 1.45, 4, Color("#3C4658"), Color("#5C687C"))
			var nam_p := Vector3(cos(amid) * 27.0, 3.6, sin(amid) * 27.0)
			_append_prism_ring(st, nam_p, 0.38, 6.2, 8, Color("#E4E8EE"), Color("#C4CCD8"))
			_append_prism_ring(st, nam_p + Vector3(0, 4.4, 0), 1.15, 1.1, 10, Color("#FF6A38"), Color("#FFE09C"))
			_append_cone(st, nam_p + Vector3(0, 6.2, 0), 0.25, 2.2, 6, Color("#FFE8A0"), Color("#FFFFFF"))
		"peshawar_bazaar":
			# Carved Sandstone Terracotta Bazaar Arch & Golden Onion Dome
			_append_rotated_box(st, hero_p + Vector3(0, 1.8, 0), Vector3(3.4, 3.6, 2.8), amid, Color("#C67C46"), Color("#E6A86E"))
			_append_foliage_puff(st, hero_p + Vector3(0, 4.3, 0), 1.45, Color("#E8B458"))
			_append_cone(st, hero_p + Vector3(0, 5.3, 0), 0.55, 1.35, 8, Color("#FFE28A"), Color("#FFF6D0"))
		"nouakchott_atlantic":
			# Ochre Saharan Market Arch + Colorful Painted Pirogues on the Turquoise Cove!
			_append_rotated_box(st, hero_p + Vector3(0, 1.5, 0), Vector3(3.2, 3.0, 2.2), amid, Color("#D89448"), Color("#F2C47C"))
			for pi_v in [-1.6, 0.0, 1.7]:
				var pi_f: float = float(pi_v)
				var bp: Vector3 = Vector3(cos(amid) * 24.5, 0.52, sin(amid) * 24.5) + side * pi_f
				_append_rotated_box(st, bp, Vector3(2.1, 0.42, 0.68), amid + 0.3, Color("#E84A32"), Color("#F8C83E"))
		"london_soho":
			# Crimson K6 Box + St Paul's Dome + Tall Crystalline Shard Spire!
			_append_rotated_box(st, hero_p - side * 1.4 + Vector3(0, 1.2, 0), Vector3(0.9, 2.4, 0.9), amid, Color("#B81E28"), Color("#E8323E"))
			_append_foliage_puff(st, hero_p + Vector3(0, 2.8, 0), 1.65, Color("#B6C2CC"))
			var sh_p := hero_p + fwd * 3.8 + side * 1.5
			_append_cone(st, sh_p, 1.55, 9.6, 4, Color("#8CC2E8"), Color("#E6F6FF"))
		"rosario_parana":
			# Iconic Tall Ivory Flag Memorial Tower + Turquoise-White Flag Banner
			_append_rotated_box(st, hero_p + Vector3(0, 1.0, 0), Vector3(3.6, 2.0, 2.4), amid, Color("#D8D0C0"), Color("#F2ECE0"))
			_append_rotated_box(st, hero_p + Vector3(0, 4.8, 0), Vector3(1.15, 7.6, 1.15), amid, Color("#DDD6C8"), Color("#FAF6EC"))
			_append_rotated_box(st, hero_p + Vector3(0, 8.8, 0), Vector3(0.25, 1.1, 2.2), amid, Color("#5CC0F0"), Color("#FFFFFF"))
		"santiago_lastarria":
			# Neoclassical Terracotta Paseo + Dramatic Jagged Snow-Capped Andes Peaks
			_append_rotated_box(st, hero_p + Vector3(0, 1.7, 0), Vector3(3.2, 3.4, 2.6), amid, Color("#C67C54"), Color("#EAC098"))
			for ai_v in [-2.6, 0.0, 2.5]:
				var ai_f: float = float(ai_v)
				var mp: Vector3 = Vector3(cos(amid) * 29.0, 3.0, sin(amid) * 29.0) + side * ai_f
				_append_cone(st, mp, 3.1, 6.2 + absf(ai_f) * 0.4, 6, Color("#7A84A2"), Color("#F8FCFF"))
		"manta_malecon":
			# Crisp White Sculpted Sail Pavilion + Palm Grove on Pacific Beach
			_append_cone(st, hero_p + Vector3(0, 0.6, 0), 2.4, 4.6, 5, Color("#E4F2F8"), Color("#FFFFFF"))
			_append_cone(st, hero_p + side * 1.6 + Vector3(0, 0.5, 0), 1.8, 3.6, 5, Color("#56D8EC"), Color("#F4FCFF"))
		"toronto_distillery":
			# Heritage Brick Plaza + Towering Iconic CN Tower Needle & SkyPod!
			var cn_p := hero_p + fwd * 3.0
			_append_cone(st, cn_p, 1.35, 9.8, 8, Color("#C8D0DA"), Color("#EEF4FA"))
			_append_prism_ring(st, cn_p + Vector3(0, 6.8, 0), 1.55, 0.95, 12, Color("#E84A3A"), Color("#FFFFFF"))
			_append_cone(st, cn_p + Vector3(0, 9.8, 0), 0.25, 3.0, 6, Color("#F2F6FA"), Color("#FF6A4A"))
		"san_salvador_centro":
			# Colonnaded Ivory Palacio Nacional + Dramatic Green Volcanic Peak
			_append_rotated_box(st, hero_p + Vector3(0, 1.4, 0), Vector3(4.0, 2.8, 2.6), amid, Color("#DFD9CC"), Color("#FAF6EC"))
			_append_foliage_puff(st, hero_p + Vector3(0, 3.0, 0), 1.35, Color("#58B8EC"))
			var vp := Vector3(cos(amid) * 28.0, 2.6, sin(amid) * 28.0)
			_append_cone(st, vp, 4.4, 6.8, 8, Color("#347A42"), Color("#56A652"))
		"austin_soco":
			# Neon Coral South Congress Marquee + Crystalline Frost Bank Crown Tower!
			_append_rotated_box(st, hero_p + Vector3(0, 1.6, 0), Vector3(3.6, 1.8, 1.4), amid, Color("#D85830"), Color("#FFA458"))
			var ft_p := hero_p + fwd * 5.2
			_append_rotated_box(st, ft_p + Vector3(0, 3.8, 0), Vector3(2.1, 7.6, 2.1), amid, Color("#60A8CC"), Color("#B6ECFF"))
			_append_cone(st, ft_p + Vector3(0, 7.6, 0), 1.5, 2.4, 4, Color("#8CE0FF"), Color("#FFFFFF"))
		"mexico_city_coyoacan":
			# Coyoacán Domed Kiosco + Vivid Purple Jacaranda Clusters + Snow Peak
			_append_prism_ring(st, hero_p, 2.0, 1.8, 10, Color("#D86A42"), Color("#F2A872"))
			_append_foliage_puff(st, hero_p + Vector3(0, 2.6, 0), 1.75, Color("#2E68C8"))
			for ji in [-2.4, 2.3]:
				_append_foliage_puff(st, hero_p + side * ji + Vector3(0, 1.6, 0), 1.55, Color("#A46FF2"))
			var pp := Vector3(cos(amid) * 29.5, 2.4, sin(amid) * 29.5)
			_append_cone(st, pp, 3.8, 5.8, 7, Color("#78748C"), Color("#FAF8FF"))
		"san_francisco_bay":
			# Vermilion-Red Golden Gate Bridge Spanning the Turquoise Caustic Bay!
			var gg_p := Vector3(cos(amid) * 27.5, 0.35, sin(amid) * 27.5)
			var t_a := gg_p - side * 2.8
			var t_b := gg_p + side * 2.8
			_append_rotated_box(st, t_a + Vector3(0, 3.6, 0), Vector3(0.65, 7.2, 0.95), amid, Color("#B83222"), Color("#EE4B36"))
			_append_rotated_box(st, t_b + Vector3(0, 3.6, 0), Vector3(0.65, 7.2, 0.95), amid, Color("#B83222"), Color("#EE4B36"))
			# Bridge deck + iconic cross-braces
			_append_rotated_box(st, gg_p + Vector3(0, 2.1, 0), Vector3(0.85, 0.45, 7.4), amid, Color("#A82C1E"), Color("#E64834"))
			_append_rotated_box(st, gg_p + Vector3(0, 6.2, 0), Vector3(0.32, 0.32, 5.8), amid, Color("#D83C28"), Color("#FF6A4E"))


func _build_tokyo_satellite(parent: Node3D) -> void:
	## Bonus 15th Portal: Floating miniature Tokyo Shibuya cherry-blossom island orbiting off Asia!
	_tokyo_orb_root = Node3D.new()
	_tokyo_orb_root.name = "BonusSatellite_tokyo_shibuya"
	var tok_ang: float = -PI * 0.5 - 0.14
	_tokyo_orb_pos = Vector3(cos(tok_ang) * (DISC_RADIUS_M + 6.4), 1.8, sin(tok_ang) * (DISC_RADIUS_M + 6.4))
	_tokyo_orb_root.position = _tokyo_orb_pos
	parent.add_child(_tokyo_orb_root)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_prism_ring(st, Vector3(0, -0.6, 0), 3.6, 1.0, 18, Color("#E4D8C4"), Color("#B86644"))
	_append_cone(st, Vector3(0, -0.6, 0), 3.5, -3.4, 14, Color("#6C483C"), Color("#2E3244"))
	# Crimson Torii Gate + Sakura Canopy + Shibuya Skytree spire!
	_append_rotated_box(st, Vector3(-1.1, 1.5, 0.0), Vector3(0.35, 2.6, 0.35), 0.0, Color("#C62032"), Color("#FF3B5C"))
	_append_rotated_box(st, Vector3(1.1, 1.5, 0.0), Vector3(0.35, 2.6, 0.35), 0.0, Color("#C62032"), Color("#FF3B5C"))
	_append_rotated_box(st, Vector3(0.0, 2.8, 0.0), Vector3(3.1, 0.42, 0.55), 0.0, Color("#C62032"), Color("#FF3B5C"))
	_append_foliage_puff(st, Vector3(-1.6, 1.8, -1.2), 1.25, Color("#FFA2C4"))
	_append_foliage_puff(st, Vector3(1.6, 1.7, 1.0), 1.15, Color("#FFB8D2"))
	_append_cone(st, Vector3(0.6, 0.4, -1.3), 0.65, 5.4, 8, Color("#A2C4EC"), Color("#FFFFFF"))
	st.generate_normals()

	var mi := MeshInstance3D.new()
	mi.name = "TokyoSatelliteMesh"
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.68
	mi.material_override = mat
	_tokyo_orb_root.add_child(mi)


# =============================================================================
# 3. Sunlit Golden-Peach Volumetric-Look Cumulus Cloud Sea (0 Raw Primitives)
# =============================================================================

func _build_golden_cloud_sea(parent: Node3D) -> void:
	# A. Endless undulating radial cloud deck bed (`golden_cloud_sea.gdshader`)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r_rings: int = 16
	var a_segs: int = 64
	var max_r: float = 340.0
	for ri in range(r_rings):
		var t0: float = float(ri) / float(r_rings)
		var t1: float = float(ri + 1) / float(r_rings)
		var r0: float = pow(t0, 1.35) * max_r
		var r1: float = pow(t1, 1.35) * max_r
		for ai in range(a_segs):
			var a0: float = (float(ai) / float(a_segs)) * TAU
			var a1: float = (float(ai + 1) / float(a_segs)) * TAU
			var p00 := Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
			var p10 := Vector3(cos(a1) * r0, 0.0, sin(a1) * r0)
			var p11 := Vector3(cos(a1) * r1, 0.0, sin(a1) * r1)
			var p01 := Vector3(cos(a0) * r1, 0.0, sin(a0) * r1)
			_emit_quad_uv(st, p00, p01, p11, p10, Vector2(a0 / TAU, t0), Vector2(a0 / TAU, t1), Vector2(a1 / TAU, t1), Vector2(a1 / TAU, t0), Vector3.UP)
	st.generate_normals()

	_cloud_sea_mi = MeshInstance3D.new()
	_cloud_sea_mi.name = "GoldenCloudSeaBed"
	_cloud_sea_mi.mesh = st.commit()
	_cloud_sea_mi.position = Vector3(0.0, -14.0, 0.0)
	_cloud_sea_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var csh := _get_cloud_sea_shader()
	if csh != null:
		_cloud_sea_mat = ShaderMaterial.new()
		_cloud_sea_mat.shader = csh
		_cloud_sea_mi.material_override = _cloud_sea_mat
	else:
		var fb := StandardMaterial3D.new()
		fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb.albedo_color = Color("#F8D4B2")
		_cloud_sea_mi.material_override = fb
	parent.add_child(_cloud_sea_mi)

	# B. 64 Batched 3D Sculpted Multi-Lobe Cumulus Cloud Puffs (1 MultiMeshInstance3D, 0 Primitives!)
	var puff_mesh := _build_sculpted_cumulus_puff_mesh()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = puff_mesh
	mm.instance_count = CLOUD_PUFF_COUNT

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261209
	_cloud_puff_states.clear()
	for i in range(CLOUD_PUFF_COUNT):
		var ring_t: float = float(i) / float(CLOUD_PUFF_COUNT)
		var ang: float = ring_t * TAU * 3.0 + rng.randf_range(-0.18, 0.18)
		var dist: float = lerpf(32.0, 148.0, pow(rng.randf(), 0.85))
		var y_off: float = rng.randf_range(-13.5, -5.2)
		var sx: float = rng.randf_range(7.5, 18.0)
		var sy: float = rng.randf_range(3.2, 6.8)
		var sz: float = rng.randf_range(6.8, 15.5)
		var speed: float = rng.randf_range(0.008, 0.022)
		var tint: Color = Color("#F5D8BA").lerp(Color("#E6AE90"), rng.randf() * 0.58)
		if dist < 50.0 and y_off < -9.5:
			tint = tint.lerp(Color("#8E94C4"), 0.45)
		mm.set_instance_color(i, tint)
		_cloud_puff_states.append({
			"ang": ang,
			"dist": dist,
			"y": y_off,
			"scale": Vector3(sx, sy, sz),
			"yaw": rng.randf_range(0.0, TAU),
			"speed": speed,
			"phase": rng.randf_range(0.0, TAU),
		})

	_cloud_puffs_mmi = MultiMeshInstance3D.new()
	_cloud_puffs_mmi.name = "CumulusCloudPuffsMMI"
	_cloud_puffs_mmi.multimesh = mm
	_cloud_puffs_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pmat := StandardMaterial3D.new()
	pmat.vertex_color_use_as_albedo = true
	pmat.roughness = 0.96
	pmat.metallic = 0.0
	pmat.emission_enabled = true
	pmat.emission = Color("#F2C49A")
	pmat.emission_energy_multiplier = 0.08
	_cloud_puffs_mmi.material_override = pmat
	parent.add_child(_cloud_puffs_mmi)
	_step_cloud_puffs(0.0)


func _step_cloud_puffs(delta: float) -> void:
	if _cloud_puffs_mmi == null or not is_instance_valid(_cloud_puffs_mmi) or _cloud_puffs_mmi.multimesh == null:
		return
	var mm := _cloud_puffs_mmi.multimesh
	for i in range(_cloud_puff_states.size()):
		var st_d: Dictionary = _cloud_puff_states[i]
		var ang: float = float(st_d["ang"]) + _clock * float(st_d["speed"])
		var dist: float = float(st_d["dist"])
		var y_p: float = float(st_d["y"]) + sin(_clock * 0.55 + float(st_d["phase"])) * 0.75
		var pos := Vector3(cos(ang) * dist, y_p, sin(ang) * dist)
		var b := Basis.from_euler(Vector3(0.0, float(st_d["yaw"]) + delta * 0.0, 0.0)).scaled(st_d["scale"] as Vector3)
		mm.set_instance_transform(i, Transform3D(b, pos))


static func _build_sculpted_cumulus_puff_mesh() -> ArrayMesh:
	## Sculpted multi-lobe stylized cumulus cloud cluster (4 overlapping geodesic domes, 0 SphereMesh!).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lobes: Array[Array] = [
		[Vector3(0.0, 0.18, 0.0), Vector3(1.0, 0.78, 0.92)],
		[Vector3(-0.72, 0.04, 0.15), Vector3(0.76, 0.62, 0.74)],
		[Vector3(0.74, 0.08, -0.10), Vector3(0.78, 0.65, 0.72)],
		[Vector3(0.12, 0.02, 0.58), Vector3(0.68, 0.54, 0.65)],
	]
	for lobe in lobes:
		var c: Vector3 = lobe[0] as Vector3
		var s: Vector3 = lobe[1] as Vector3
		_append_cloud_lobe(st, c, s, Color("#FFF9EE"), Color("#9EA6CE"))
	st.generate_normals()
	return st.commit()


static func _append_cloud_lobe(st: SurfaceTool, center: Vector3, rad: Vector3, top_c: Color, bot_c: Color) -> void:
	var rings: int = 5
	var segs: int = 8
	for ri in range(rings):
		var p0: float = -PI * 0.42 + (float(ri) / float(rings)) * (PI * 0.92)
		var p1: float = -PI * 0.42 + (float(ri + 1) / float(rings)) * (PI * 0.92)
		var y0: float = sin(p0)
		var y1: float = sin(p1)
		var rr0: float = cos(p0)
		var rr1: float = cos(p1)
		var c0: Color = bot_c.lerp(top_c, clampf((y0 + 0.5) * 0.85, 0.0, 1.0))
		var c1: Color = bot_c.lerp(top_c, clampf((y1 + 0.5) * 0.85, 0.0, 1.0))
		for si in range(segs):
			var a0: float = (float(si) / float(segs)) * TAU
			var a1: float = (float(si + 1) / float(segs)) * TAU
			var v00 := center + Vector3(cos(a0) * rr0 * rad.x, y0 * rad.y, sin(a0) * rr0 * rad.z)
			var v10 := center + Vector3(cos(a1) * rr0 * rad.x, y0 * rad.y, sin(a1) * rr0 * rad.z)
			var v11 := center + Vector3(cos(a1) * rr1 * rad.x, y1 * rad.y, sin(a1) * rr1 * rad.z)
			var v01 := center + Vector3(cos(a0) * rr1 * rad.x, y1 * rad.y, sin(a0) * rr1 * rad.z)
			_emit_quad_vc(st, v00, v10, v11, v01, c0, c1)


# =============================================================================
# Pure ArrayMesh Geometry Builders (0 Raw Godot Primitives!)
# =============================================================================

static func _emit_tri_vc(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_color(cc)
	st.add_vertex(c)


static func _emit_quad_vc(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, c0: Color, c1: Color) -> void:
	st.set_color(c0)
	st.add_vertex(a)
	st.set_color(c0)
	st.add_vertex(b)
	st.set_color(c1)
	st.add_vertex(c)
	st.set_color(c0)
	st.add_vertex(a)
	st.set_color(c1)
	st.add_vertex(c)
	st.set_color(c1)
	st.add_vertex(d)


static func _emit_quad_uv(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3, d: Vector3,
	uva: Vector2, uvb: Vector2, uvc: Vector2, uvd: Vector2,
	nrm: Vector3
) -> void:
	st.set_normal(nrm); st.set_uv(uva); st.add_vertex(a)
	st.set_normal(nrm); st.set_uv(uvb); st.add_vertex(b)
	st.set_normal(nrm); st.set_uv(uvc); st.add_vertex(c)
	st.set_normal(nrm); st.set_uv(uva); st.add_vertex(a)
	st.set_normal(nrm); st.set_uv(uvc); st.add_vertex(c)
	st.set_normal(nrm); st.set_uv(uvd); st.add_vertex(d)


static func _append_rotated_box(
	st: SurfaceTool,
	center: Vector3,
	dims: Vector3,
	yaw: float,
	bot_c: Color,
	top_c: Color
) -> void:
	var hx: float = dims.x * 0.5
	var hy: float = dims.y * 0.5
	var hz: float = dims.z * 0.5
	var b := Basis(Vector3.UP, yaw)
	var b0 := center + b * Vector3(-hx, -hy, -hz)
	var b1 := center + b * Vector3(hx, -hy, -hz)
	var b2 := center + b * Vector3(hx, -hy, hz)
	var b3 := center + b * Vector3(-hx, -hy, hz)
	var t0 := center + b * Vector3(-hx, hy, -hz)
	var t1 := center + b * Vector3(hx, hy, -hz)
	var t2 := center + b * Vector3(hx, hy, hz)
	var t3 := center + b * Vector3(-hx, hy, hz)
	_emit_quad_vc(st, t0, t1, t2, t3, top_c, top_c)
	_emit_quad_vc(st, b0, b1, t1, t0, bot_c, top_c)
	_emit_quad_vc(st, b1, b2, t2, t1, bot_c, top_c)
	_emit_quad_vc(st, b2, b3, t3, t2, bot_c, top_c)
	_emit_quad_vc(st, b3, b0, t0, t3, bot_c, top_c)


static func _append_prism_ring(st: SurfaceTool, base_center: Vector3, rad: float, h: float, segs: int, top_c: Color, side_c: Color) -> void:
	var top_center := base_center + Vector3(0.0, h, 0.0)
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p0 := base_center + Vector3(cos(a0) * rad, 0.0, sin(a0) * rad)
		var p1 := base_center + Vector3(cos(a1) * rad, 0.0, sin(a1) * rad)
		var t0 := p0 + Vector3(0.0, h, 0.0)
		var t1 := p1 + Vector3(0.0, h, 0.0)
		_emit_quad_vc(st, p0, p1, t1, t0, side_c, top_c)
		# Audit P1-1: Upward-facing (+Y) top cap winding (top_center -> t0 -> t1)!
		_emit_tri_vc(st, top_center, t0, t1, top_c, top_c, top_c)


static func _append_cone(st: SurfaceTool, base_center: Vector3, rad: float, h: float, segs: int, base_c: Color, tip_c: Color) -> void:
	var tip := base_center + Vector3(0.0, h, 0.0)
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p0 := base_center + Vector3(cos(a0) * rad, 0.0, sin(a0) * rad)
		var p1 := base_center + Vector3(cos(a1) * rad, 0.0, sin(a1) * rad)
		if h >= 0.0:
			_emit_tri_vc(st, p0, p1, tip, base_c, base_c, tip_c)
		else:
			_emit_tri_vc(st, p1, p0, tip, base_c, base_c, tip_c)


static func _append_foliage_puff(st: SurfaceTool, center: Vector3, rad: float, col: Color) -> void:
	# Faceted stylized crown (icosahedral diamond puff - 0 SphereMesh!)
	var top := center + Vector3(0.0, rad * 0.92, 0.0)
	var bot := center + Vector3(0.0, -rad * 0.55, 0.0)
	var segs: int = 6
	var hi_c: Color = col.lightened(0.18)
	var lo_c: Color = col.darkened(0.24)
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var m0 := center + Vector3(cos(a0) * rad, 0.0, sin(a0) * rad)
		var m1 := center + Vector3(cos(a1) * rad, 0.0, sin(a1) * rad)
		_emit_tri_vc(st, m0, m1, top, col, col, hi_c)
		_emit_tri_vc(st, m1, m0, bot, col, col, lo_c)
