class_name WorldProp
extends Node3D
## Interactive NYC environmental prop synced 1:1 with a Tier A `ReactionGraph.PropNode`.
## Loads real sculpted & PBR-textured `.glb` assets from `res://assets/world/props/`
## via mobile-safe `GLTFDocument` buffer caching (with sculpted procedural fallbacks),
## renders animated shimmering reflective water for `conductive_puddle` via
## `stylized_caustic_water.gdshader`, and visualizes live Reaction Graph states
## (`NORMAL`, `CHARGED`, `HEATED`, `CRACKED`, `SHATTERED`, wet sheen).

const RG = preload("res://sim_core/reaction_graph.gd")
const PUDDLE_SHADER_PATH: String = "res://shaders/stylized_caustic_water.gdshader"

const PROP_GLB_PATHS: Dictionary = {
	"arch_landmark": "res://assets/world/props/washington_square_arch.glb",
	"dep_hydrant": "res://assets/world/props/nyc_dep_hydrant.glb",
	"cast_iron_lamp": "res://assets/world/props/nyc_cast_iron_lamp.glb",
	"park_bench": "res://assets/world/props/nyc_park_bench.glb",
	"stone_planter": "res://assets/world/props/nyc_stone_planter.glb",
	"bronze_bell_pylon": "res://assets/world/props/nyc_bronze_bell_pylon.glb",
}

static var _glb_cache: Dictionary = {}  # prop_kind -> PackedScene (or null if absent)
static var _puddle_shader_cache: Shader = null
static var _marble_mat_cache: StandardMaterial3D = null

var prop_id: String = ""
var prop_kind: String = "dep_hydrant"
var radius_m: float = 0.4
var height_m: float = 1.0
var is_chunk_source: bool = true
var world_offset_xz: Vector2 = Vector2.ZERO

var sim_node: RG.PropNode = null

var _visual_root: Node3D = null
var _primary_mat: StandardMaterial3D = null
var _accent_mat: StandardMaterial3D = null
var _state_overlay_mat: StandardMaterial3D = null
var _puddle_shader_mat: ShaderMaterial = null
var _glb_meshes: Array[MeshInstance3D] = []
var _uses_glb: bool = false
var _base_color: Color = Color(0.65, 0.65, 0.65)
var _pulse_time: float = 0.0
var _wobble_t: float = 0.0


static func clear_caches() -> void:
	_glb_cache.clear()
	_puddle_shader_cache = null
	_marble_mat_cache = null


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		_set_owner_recursive(child, owner_root)


static func _get_prop_packed_scene(kind: String) -> PackedScene:
	if _glb_cache.has(kind):
		return _glb_cache[kind] as PackedScene
	if not PROP_GLB_PATHS.has(kind):
		_glb_cache[kind] = null
		return null
	var res_path: String = String(PROP_GLB_PATHS[kind])
	if not FileAccess.file_exists(res_path):
		return null

	var bytes := FileAccess.get_file_as_bytes(res_path)
	if bytes.is_empty():
		return null

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_buffer(bytes, "", state)
	if err != OK:
		var abs_path := ProjectSettings.globalize_path(res_path)
		err = doc.append_from_file(abs_path, state)
	if err != OK:
		push_warning("WorldProp: GLTF load failed for %s (err=%d)" % [res_path, err])
		return null

	var root_node := doc.generate_scene(state)
	if root_node == null:
		return null

	_set_owner_recursive(root_node, root_node)
	var packed := PackedScene.new()
	if packed.pack(root_node) != OK:
		root_node.free()
		return null
	root_node.free()
	_glb_cache[kind] = packed
	return packed


static func _get_puddle_shader() -> Shader:
	if _puddle_shader_cache != null:
		return _puddle_shader_cache
	if ResourceLoader.exists(PUDDLE_SHADER_PATH):
		_puddle_shader_cache = ResourceLoader.load(PUDDLE_SHADER_PATH) as Shader
	return _puddle_shader_cache


static func _get_marble_material() -> StandardMaterial3D:
	if _marble_mat_cache != null:
		return _marble_mat_cache
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#CEC4B4")
	mat.roughness = 0.76
	var alb_path := "res://assets/world/textures/limestone_marble_albedo.png"
	if FileAccess.file_exists(alb_path):
		var alb_bytes := FileAccess.get_file_as_bytes(alb_path)
		var img := Image.new()
		if not alb_bytes.is_empty() and img.load_png_from_buffer(alb_bytes) == OK:
			img.generate_mipmaps()
			mat.albedo_texture = ImageTexture.create_from_image(img)
			mat.albedo_color = Color(0.86, 0.84, 0.80)
			mat.uv1_triplanar = false
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var nrm_path := "res://assets/world/textures/limestone_marble_normal.png"
	if FileAccess.file_exists(nrm_path):
		var nrm_bytes := FileAccess.get_file_as_bytes(nrm_path)
		var nimg := Image.new()
		if not nrm_bytes.is_empty() and nimg.load_png_from_buffer(nrm_bytes) == OK:
			nimg.generate_mipmaps()
			mat.normal_enabled = true
			mat.normal_texture = ImageTexture.create_from_image(nimg)
			mat.normal_scale = 0.65
	_marble_mat_cache = mat
	return mat


func configure(
	p_id: String,
	p_kind: String,
	p_pos_xz: Vector2,
	p_radius_m: float,
	p_height_m: float,
	p_material_mask: int,
	p_initial_state: String = "NORMAL",
	p_state_ttl_ticks: int = 0,
	p_is_chunk_source: bool = true,
	p_world_offset_xz: Vector2 = Vector2.ZERO,
	p_yaw_rad: float = 0.0
) -> void:
	prop_id = p_id
	prop_kind = p_kind
	radius_m = p_radius_m
	height_m = p_height_m
	is_chunk_source = p_is_chunk_source
	world_offset_xz = p_world_offset_xz
	name = p_id
	position = Vector3(p_pos_xz.x, 0.0, p_pos_xz.y)
	rotation.y = p_yaw_rad

	# Unified world ENU millimeters for multi-chunk Reaction Graph compatibility
	var world_x_mm: int = int(round((p_pos_xz.x + p_world_offset_xz.x) * 1000.0))
	var world_z_mm: int = int(round((p_pos_xz.y + p_world_offset_xz.y) * 1000.0))
	sim_node = RG.PropNode.new(
		p_id,
		world_x_mm,
		world_z_mm,
		int(round(p_radius_m * 1000.0)),
		p_material_mask,
		p_initial_state,
		-1000,
		p_state_ttl_ticks
	)
	_build_visual()
	sync_from_sim(sim_node)
	set_process(sim_node != null and sim_node.state == "CHARGED")


func _ready() -> void:
	set_process(_wobble_t > 0.0 or (sim_node != null and sim_node.state == "CHARGED"))


func sync_from_sim(updated: RG.PropNode) -> void:
	sim_node = updated.clone()

	# Pure evaporated puddle hides itself cleanly
	if prop_kind == "conductive_puddle" and sim_node.material_mask == 0:
		visible = false
		return
	visible = true

	# Shimmering reflective puddle shader path
	if prop_kind == "conductive_puddle" and _puddle_shader_mat != null:
		match sim_node.state:
			"CHARGED":
				_puddle_shader_mat.set_shader_parameter("charged_intensity", 1.35)
				_puddle_shader_mat.set_shader_parameter("heated_intensity", 0.0)
			"HEATED":
				_puddle_shader_mat.set_shader_parameter("charged_intensity", 0.0)
				_puddle_shader_mat.set_shader_parameter("heated_intensity", 1.15)
			_:
				_puddle_shader_mat.set_shader_parameter("charged_intensity", 0.0)
				_puddle_shader_mat.set_shader_parameter("heated_intensity", 0.0)
		set_process(sim_node.state == "CHARGED" or _wobble_t > 0.0)
		return

	var is_wet: bool = (sim_node.material_mask & RG.MAT_CONDUCTIVE_WET) != 0

	# GLB-backed props preserve their real PBR textures via non-destructive material_overlay!
	if _uses_glb:
		_sync_glb_state_visuals(is_wet)
		set_process(sim_node.state == "CHARGED" or _wobble_t > 0.0)
		return

	if _primary_mat == null:
		return

	_primary_mat.albedo_color = _base_color
	_primary_mat.roughness = 0.14 if is_wet else _default_roughness()
	_primary_mat.emission_enabled = false
	_primary_mat.emission = Color.BLACK

	match sim_node.state:
		"CHARGED":
			_primary_mat.emission_enabled = true
			_primary_mat.emission = Color(0.28, 0.85, 1.0)
			_primary_mat.emission_energy_multiplier = 1.65
		"HEATED":
			_primary_mat.emission_enabled = true
			_primary_mat.emission = Color(1.0, 0.42, 0.14)
			_primary_mat.emission_energy_multiplier = 1.35
		"CRACKED":
			_primary_mat.albedo_color = _base_color.darkened(0.22)
		"SHATTERED":
			if prop_kind == "dep_hydrant":
				if _visual_root != null:
					_visual_root.rotation_degrees.z = 16.0
				_primary_mat.emission_enabled = true
				_primary_mat.emission = Color(0.25, 0.65, 0.95)
				_primary_mat.emission_energy_multiplier = 0.45
			else:
				if _visual_root != null:
					_visual_root.scale = Vector3(1.12, 0.35, 1.12)
				_primary_mat.albedo_color = _base_color.darkened(0.32)
		"NORMAL":
			if _visual_root != null:
				_visual_root.rotation_degrees = Vector3.ZERO
				_visual_root.scale = Vector3.ONE
	set_process(sim_node.state == "CHARGED" or _wobble_t > 0.0)


func _sync_glb_state_visuals(is_wet: bool) -> void:
	if _visual_root != null:
		match sim_node.state:
			"SHATTERED":
				if prop_kind == "dep_hydrant":
					_visual_root.rotation_degrees.z = 16.0
					_visual_root.scale = Vector3.ONE
				else:
					_visual_root.rotation_degrees = Vector3.ZERO
					_visual_root.scale = Vector3(1.10, 0.38, 1.10)
			_:
				_visual_root.rotation_degrees = Vector3.ZERO
				_visual_root.scale = Vector3.ONE

	var needs_overlay: bool = (sim_node.state != "NORMAL") or is_wet
	if not needs_overlay:
		for mi in _glb_meshes:
			if is_instance_valid(mi):
				mi.material_overlay = null
		return

	if _state_overlay_mat == null:
		_state_overlay_mat = StandardMaterial3D.new()
		_state_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_state_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		_state_overlay_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	_state_overlay_mat.emission_enabled = false
	_state_overlay_mat.emission = Color.BLACK
	_state_overlay_mat.roughness = 0.12 if is_wet else 0.42
	_state_overlay_mat.clearcoat_enabled = is_wet
	_state_overlay_mat.clearcoat = 0.9 if is_wet else 0.0

	match sim_node.state:
		"CHARGED":
			_state_overlay_mat.albedo_color = Color(0.25, 0.85, 1.0, 0.32)
			_state_overlay_mat.emission_enabled = true
			_state_overlay_mat.emission = Color(0.28, 0.88, 1.0)
			_state_overlay_mat.emission_energy_multiplier = 1.55
		"HEATED":
			_state_overlay_mat.albedo_color = Color(1.0, 0.45, 0.16, 0.30)
			_state_overlay_mat.emission_enabled = true
			_state_overlay_mat.emission = Color(1.0, 0.42, 0.14)
			_state_overlay_mat.emission_energy_multiplier = 1.25
		"CRACKED":
			_state_overlay_mat.albedo_color = Color(0.12, 0.10, 0.09, 0.28)
		"SHATTERED":
			if prop_kind == "dep_hydrant":
				_state_overlay_mat.albedo_color = Color(0.22, 0.62, 0.88, 0.28)
				_state_overlay_mat.emission_enabled = true
				_state_overlay_mat.emission = Color(0.25, 0.65, 0.95)
				_state_overlay_mat.emission_energy_multiplier = 0.45
			else:
				_state_overlay_mat.albedo_color = Color(0.14, 0.12, 0.10, 0.38)
		_:
			# Wet sheen only
			_state_overlay_mat.albedo_color = Color(0.45, 0.68, 0.82, 0.16)

	for mi in _glb_meshes:
		if is_instance_valid(mi):
			mi.material_overlay = _state_overlay_mat


func trigger_reaction_jolt() -> void:
	_wobble_t = 0.45
	set_process(true)


func _process(delta: float) -> void:
	_pulse_time += delta
	var keep_active := false
	if _wobble_t > 0.0 and _visual_root != null:
		_wobble_t = maxf(0.0, _wobble_t - delta)
		var amp: float = (_wobble_t / 0.45) * 0.12
		_visual_root.rotation.x = sin(_pulse_time * 36.0) * amp
		keep_active = true
	elif _visual_root != null and absf(_visual_root.rotation.x) > 0.001:
		_visual_root.rotation.x = lerpf(_visual_root.rotation.x, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		if absf(_visual_root.rotation.x) <= 0.001:
			_visual_root.rotation.x = 0.0
		else:
			keep_active = true

	if sim_node != null and sim_node.state == "CHARGED":
		keep_active = true
		var pulse: float = 1.15 + 0.75 * absf(sin(_pulse_time * 12.0))
		if _puddle_shader_mat != null:
			_puddle_shader_mat.set_shader_parameter("charged_intensity", pulse)
		elif _uses_glb and _state_overlay_mat != null:
			_state_overlay_mat.emission_energy_multiplier = pulse
		elif _primary_mat != null:
			_primary_mat.emission_energy_multiplier = pulse

	if not keep_active:
		set_process(false)


func _default_roughness() -> float:
	match prop_kind:
		"conductive_puddle":
			return 0.06
		"cast_iron_lamp", "bronze_bell_pylon":
			return 0.34
		"dep_hydrant":
			return 0.38
		_:
			return 0.78


func _build_visual() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "Visual"
	add_child(_visual_root)

	# Special mobile-safe shimmering water shader for conductive puddles
	if prop_kind == "conductive_puddle":
		_build_conductive_puddle_visual()
		return

	# Attempt to mount real sculpted PBR `.glb` prop from first
	var packed := _get_prop_packed_scene(prop_kind)
	if packed != null:
		var inst := packed.instantiate() as Node3D
		if inst != null:
			_mount_glb_instance(inst)
			_add_prop_colliders()
			return

	# Sculpted procedural fallback (used only if `.glb` is not yet present on disk)
	_build_fallback_visual()
	_add_prop_colliders()


func _mount_glb_instance(inst: Node3D) -> void:
	_uses_glb = true
	inst.name = "GLBModel"
	_visual_root.add_child(inst)

	_glb_meshes.clear()
	_collect_meshes(inst, _glb_meshes)

	# Smart LOD & shadow discipline: hero Arch casts full monumental shadows & stays uncapped;
	# minor street furniture culls past 135m and skips directional shadow pass (zero visible loss!).
	var is_minor: bool = (prop_kind != "arch_landmark")
	for mi in _glb_meshes:
		if is_minor:
			mi.visibility_range_end = 135.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	# Compute local combined AABB to ground base cleanly at y = 0.0
	var bounds := _compute_local_aabb(inst, _glb_meshes)
	if bounds.size.y > 0.01:
		var glb_h: float = bounds.size.y
		var scale_factor: float = 1.0
		if height_m > 0.1 and (glb_h < height_m * 0.65 or glb_h > height_m * 1.45):
			scale_factor = height_m / glb_h
		inst.scale = Vector3.ONE * scale_factor
		inst.position.y = -bounds.position.y * scale_factor


func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_meshes(child, out)


func _compute_local_aabb(root_n: Node3D, meshes: Array[MeshInstance3D]) -> AABB:
	var has_box := false
	var combined := AABB()
	var root_inv := root_n.transform.affine_inverse()
	for mi in meshes:
		if mi.mesh == null:
			continue
		var xf := _relative_transform(root_n, mi)
		var local_aabb := mi.mesh.get_aabb()
		var corners: Array[Vector3] = [
			local_aabb.position,
			local_aabb.position + Vector3(local_aabb.size.x, 0, 0),
			local_aabb.position + Vector3(0, local_aabb.size.y, 0),
			local_aabb.position + Vector3(0, 0, local_aabb.size.z),
			local_aabb.position + Vector3(local_aabb.size.x, local_aabb.size.y, 0),
			local_aabb.position + Vector3(local_aabb.size.x, 0, local_aabb.size.z),
			local_aabb.position + Vector3(0, local_aabb.size.y, local_aabb.size.z),
			local_aabb.position + local_aabb.size,
		]
		for c in corners:
			var pt := root_inv * (xf * c)
			if not has_box:
				combined = AABB(pt, Vector3.ZERO)
				has_box = true
			else:
				combined = combined.expand(pt)
	return combined


func _relative_transform(ancestor: Node3D, descendant: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = descendant
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _build_conductive_puddle_visual() -> void:
	var sh := _get_puddle_shader()
	var disc := MeshInstance3D.new()
	disc.name = "PuddleSurface"
	# Pure tangent-generated ArrayMesh quad (0 raw PlaneMesh!)
	var half_s: float = radius_m * 1.075
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(-half_s, 0.0, -half_s))
	st.set_normal(Vector3.UP); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(Vector3(half_s, 0.0, -half_s))
	st.set_normal(Vector3.UP); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(half_s, 0.0, half_s))
	st.set_normal(Vector3.UP); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(-half_s, 0.0, -half_s))
	st.set_normal(Vector3.UP); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(half_s, 0.0, half_s))
	st.set_normal(Vector3.UP); st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(Vector3(-half_s, 0.0, half_s))
	st.generate_tangents()
	disc.mesh = st.commit()
	disc.position = Vector3(0.0, 0.062, 0.0)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if sh != null:
		_puddle_shader_mat = ShaderMaterial.new()
		_puddle_shader_mat.shader = sh
		_puddle_shader_mat.set_shader_parameter("water_mode", 0.0)
		_puddle_shader_mat.set_shader_parameter("shallow_color", Color(0.14, 0.88, 0.86, 0.84))
		_puddle_shader_mat.set_shader_parameter("mid_color", Color(0.08, 0.60, 0.88, 0.90))
		_puddle_shader_mat.set_shader_parameter("deep_color", Color(0.04, 0.28, 0.62, 0.94))
		_puddle_shader_mat.set_shader_parameter("sky_reflect_color", Color(0.72, 0.88, 1.0, 1.0))
		_puddle_shader_mat.set_shader_parameter("caustic_scale", 8.5)
		_puddle_shader_mat.set_shader_parameter("caustic_strength", 1.05)
		_puddle_shader_mat.set_shader_parameter("foam_width", 0.11)
		_puddle_shader_mat.set_shader_parameter("edge_wobble", 0.11)
		_puddle_shader_mat.set_shader_parameter("edge_softness", 0.16)
		_puddle_shader_mat.set_shader_parameter("fountain_jet_mode", 0.0)
		disc.material_override = _puddle_shader_mat
	else:
		_primary_mat = StandardMaterial3D.new()
		_base_color = Color(0.18, 0.44, 0.58, 0.76)
		_primary_mat.albedo_color = _base_color
		_primary_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_primary_mat.roughness = 0.06
		_primary_mat.clearcoat_enabled = true
		_primary_mat.clearcoat = 0.95
		disc.material_override = _primary_mat
	_visual_root.add_child(disc)


func _add_prop_colliders() -> void:
	match prop_kind:
		"dep_hydrant":
			_add_cylinder_collider(0.28, 0.85)
		"cast_iron_lamp":
			_add_cylinder_collider(0.24, height_m)
		"stone_planter":
			_add_box_collider(Vector3(radius_m * 1.6, height_m, radius_m * 1.6))
		"bronze_bell_pylon":
			_add_cylinder_collider(0.45, height_m)
		"park_bench":
			_add_box_collider(Vector3(1.8, 0.85, 0.62))
		"arch_landmark":
			# Twin pier StaticBody3Ds strictly on collision_layer = 2 so CameraSpringArm
			# NEVER clips through Washington Square Arch, while keeping central Fifth Ave span OPEN!
			# Matched to washington_square_arch.glb (20.15m wide x 23.5m high x 8.04m deep)
			var pier_w: float = 5.4
			var pier_d: float = 7.4
			var pier_h: float = 15.2
			var span_half: float = 6.9
			for side in [-1.0, 1.0]:
				var sb := StaticBody3D.new()
				sb.name = "ArchPierCollider_%s" % ("L" if side < 0.0 else "R")
				sb.collision_layer = 2
				sb.collision_mask = 0
				var cs := CollisionShape3D.new()
				var bshape := BoxShape3D.new()
				bshape.size = Vector3(pier_w, pier_h, pier_d)
				cs.shape = bshape
				cs.position = Vector3(side * span_half, pier_h * 0.5, 0.0)
				sb.add_child(cs)
				add_child(sb)
		"conductive_puddle":
			pass
		_:
			_add_cylinder_collider(radius_m, height_m)


func _build_fallback_visual() -> void:
	_primary_mat = StandardMaterial3D.new()
	_primary_mat.roughness = _default_roughness()
	_accent_mat = StandardMaterial3D.new()
	_accent_mat.roughness = 0.42

	match prop_kind:
		"dep_hydrant":
			_base_color = Color("#464D54")
			_primary_mat.albedo_color = _base_color
			_primary_mat.metallic = 0.72
			_accent_mat.albedo_color = Color("#A84B3A")
			_accent_mat.metallic = 0.35

			var flange := MeshInstance3D.new()
			var fcyl := CylinderMesh.new()
			fcyl.top_radius = 0.23
			fcyl.bottom_radius = 0.26
			fcyl.height = 0.12
			fcyl.radial_segments = 10
			flange.mesh = fcyl
			flange.position = Vector3(0.0, 0.06, 0.0)
			flange.material_override = _primary_mat
			_visual_root.add_child(flange)

			var body := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.17
			cyl.bottom_radius = 0.20
			cyl.height = 0.66
			cyl.radial_segments = 12
			body.mesh = cyl
			body.position = Vector3(0.0, 0.42, 0.0)
			body.material_override = _primary_mat
			_visual_root.add_child(body)

			var bonnet := MeshInstance3D.new()
			var bcyl := CylinderMesh.new()
			bcyl.top_radius = 0.09
			bcyl.bottom_radius = 0.21
			bcyl.height = 0.18
			bcyl.radial_segments = 10
			bonnet.mesh = bcyl
			bonnet.position = Vector3(0.0, 0.79, 0.0)
			bonnet.material_override = _accent_mat
			_visual_root.add_child(bonnet)

			var nozzle := MeshInstance3D.new()
			var ncyl := CylinderMesh.new()
			ncyl.top_radius = 0.075
			ncyl.bottom_radius = 0.075
			ncyl.height = 0.48
			ncyl.radial_segments = 8
			nozzle.mesh = ncyl
			nozzle.rotation_degrees = Vector3(0.0, 0.0, 90.0)
			nozzle.position = Vector3(0.0, 0.56, 0.0)
			nozzle.material_override = _primary_mat
			_visual_root.add_child(nozzle)

		"cast_iron_lamp":
			_base_color = Color("#343A40")
			_primary_mat.albedo_color = _base_color
			_primary_mat.metallic = 0.80
			_accent_mat.albedo_color = Color("#F8E5B8")
			_accent_mat.emission_enabled = true
			_accent_mat.emission = Color("#FFE2A0")
			_accent_mat.emission_energy_multiplier = 0.90

			var base_ped := MeshInstance3D.new()
			var bpc := CylinderMesh.new()
			bpc.top_radius = 0.15
			bpc.bottom_radius = 0.24
			bpc.height = 0.95
			bpc.radial_segments = 8
			base_ped.mesh = bpc
			base_ped.position = Vector3(0.0, 0.475, 0.0)
			base_ped.material_override = _primary_mat
			_visual_root.add_child(base_ped)

			var pole := MeshInstance3D.new()
			var pcyl := CylinderMesh.new()
			pcyl.top_radius = 0.07
			pcyl.bottom_radius = 0.12
			pcyl.height = height_m - 1.35
			pcyl.radial_segments = 10
			pole.mesh = pcyl
			pole.position = Vector3(0.0, 0.95 + (height_m - 1.35) * 0.5, 0.0)
			pole.material_override = _primary_mat
			_visual_root.add_child(pole)

			# Classic Bishop's Crook neck & frosted lantern housing
			var collar := MeshInstance3D.new()
			var cc := CylinderMesh.new()
			cc.top_radius = 0.22
			cc.bottom_radius = 0.11
			cc.height = 0.14
			cc.radial_segments = 10
			collar.mesh = cc
			collar.position = Vector3(0.0, height_m - 0.52, 0.0)
			collar.material_override = _primary_mat
			_visual_root.add_child(collar)

			var lantern := MeshInstance3D.new()
			var lcyl := CylinderMesh.new()
			lcyl.top_radius = 0.21
			lcyl.bottom_radius = 0.15
			lcyl.height = 0.42
			lcyl.radial_segments = 8
			lantern.mesh = lcyl
			lantern.position = Vector3(0.0, height_m - 0.24, 0.0)
			lantern.material_override = _accent_mat
			_visual_root.add_child(lantern)

			var cap := MeshInstance3D.new()
			var capc := CylinderMesh.new()
			capc.top_radius = 0.04
			capc.bottom_radius = 0.25
			capc.height = 0.16
			capc.radial_segments = 8
			cap.mesh = capc
			cap.position = Vector3(0.0, height_m + 0.04, 0.0)
			cap.material_override = _primary_mat
			_visual_root.add_child(cap)

		"stone_planter":
			_base_color = Color("#ABA294")
			_primary_mat.albedo_color = _base_color
			_accent_mat.albedo_color = Color("#4F6A47")
			_accent_mat.roughness = 0.90

			var basin := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(radius_m * 1.55, height_m * 0.68, radius_m * 1.55)
			basin.mesh = box
			basin.position = Vector3(0.0, height_m * 0.34, 0.0)
			basin.material_override = _primary_mat
			_visual_root.add_child(basin)

			var rim := MeshInstance3D.new()
			var rbox := BoxMesh.new()
			rbox.size = Vector3(radius_m * 1.72, 0.12, radius_m * 1.72)
			rim.mesh = rbox
			rim.position = Vector3(0.0, height_m * 0.72, 0.0)
			rim.material_override = _primary_mat
			_visual_root.add_child(rim)

			# Layered faceted shrub cluster (avoiding single bare sphere!)
			var shrub_offsets: Array[Vector3] = [
				Vector3(0.0, height_m * 0.96, 0.0),
				Vector3(0.28, height_m * 0.88, 0.18),
				Vector3(-0.26, height_m * 0.86, -0.20),
				Vector3(0.18, height_m * 0.85, -0.24),
			]
			for idx in range(shrub_offsets.size()):
				var tuft := MeshInstance3D.new()
				var tb := BoxMesh.new()
				var s: float = radius_m * (0.68 if idx == 0 else 0.48)
				tb.size = Vector3(s, s * 0.72, s)
				tuft.mesh = tb
				tuft.position = shrub_offsets[idx]
				tuft.rotation_degrees = Vector3(12.0 * idx, 37.0 * idx, -8.0 * idx)
				tuft.material_override = _accent_mat
				_visual_root.add_child(tuft)

		"bronze_bell_pylon":
			_base_color = Color("#7A6347")
			_primary_mat.albedo_color = _base_color
			_primary_mat.metallic = 0.85
			_accent_mat.albedo_color = Color("#B5915C")
			_accent_mat.metallic = 0.88

			var plinth := MeshInstance3D.new()
			var pl := CylinderMesh.new()
			pl.top_radius = 0.32
			pl.bottom_radius = 0.44
			pl.height = height_m * 0.58
			pl.radial_segments = 10
			plinth.mesh = pl
			plinth.position = Vector3(0.0, height_m * 0.29, 0.0)
			plinth.material_override = _primary_mat
			_visual_root.add_child(plinth)

			var bell := MeshInstance3D.new()
			var bl := CylinderMesh.new()
			bl.top_radius = 0.15
			bl.bottom_radius = 0.38
			bl.height = height_m * 0.42
			bl.radial_segments = 12
			bell.mesh = bl
			bell.position = Vector3(0.0, height_m * 0.79, 0.0)
			bell.material_override = _accent_mat
			_visual_root.add_child(bell)

		"park_bench":
			# Authentic green-slatted NYC Parks bench + wrought-iron legs
			_base_color = Color("#4A634E")
			_primary_mat.albedo_color = _base_color
			_primary_mat.roughness = 0.76
			_accent_mat.albedo_color = Color("#343A40")
			_accent_mat.metallic = 0.78

			for slat_i in range(3):
				var seat_slat := MeshInstance3D.new()
				var sb_m := BoxMesh.new()
				sb_m.size = Vector3(1.82, 0.05, 0.15)
				seat_slat.mesh = sb_m
				seat_slat.position = Vector3(0.0, 0.45, -0.18 + slat_i * 0.18)
				seat_slat.material_override = _primary_mat
				_visual_root.add_child(seat_slat)

				var back_slat := MeshInstance3D.new()
				var bb_m := BoxMesh.new()
				bb_m.size = Vector3(1.82, 0.11, 0.05)
				back_slat.mesh = bb_m
				back_slat.position = Vector3(0.0, 0.60 + slat_i * 0.13, -0.26)
				back_slat.rotation_degrees.x = -10.0
				back_slat.material_override = _primary_mat
				_visual_root.add_child(back_slat)

			for lx in [-0.72, 0.0, 0.72]:
				var leg := MeshInstance3D.new()
				var lbox := BoxMesh.new()
				lbox.size = Vector3(0.08, 0.45, 0.56)
				leg.mesh = lbox
				leg.position = Vector3(lx, 0.225, 0.0)
				leg.material_override = _accent_mat
				_visual_root.add_child(leg)

		"arch_landmark":
			_build_sculpted_fallback_arch()

		_:
			_base_color = Color("#9B9388")
			_primary_mat.albedo_color = _base_color
			var fallback := MeshInstance3D.new()
			var fbox := BoxMesh.new()
			fbox.size = Vector3(radius_m * 1.8, height_m, radius_m * 1.8)
			fallback.mesh = fbox
			fallback.position = Vector3(0.0, height_m * 0.5, 0.0)
			fallback.material_override = _primary_mat
			_visual_root.add_child(fallback)


func _build_sculpted_fallback_arch() -> void:
	# Iconic Stanford White Washington Square Triumphal Marble Arch
	var marble := _get_marble_material()
	_base_color = Color("#CEC4B4")
	_primary_mat = marble.duplicate() as StandardMaterial3D
	_accent_mat = marble.duplicate() as StandardMaterial3D
	_accent_mat.albedo_color = _primary_mat.albedo_color.darkened(0.10)

	var pier_w: float = 4.6
	var pier_d: float = 4.4
	var pier_h: float = 13.8
	var span_half: float = 6.2
	var inner_r: float = span_half - pier_w * 0.5  # 3.9m clear semicircular arch radius

	for side in [-1.0, 1.0]:
		# Stepped base plinth
		for step_i in range(2):
			var ped := MeshInstance3D.new()
			var pbox := BoxMesh.new()
			var grow: float = 1.3 - step_i * 0.45
			pbox.size = Vector3(pier_w + grow, 1.05, pier_d + grow)
			ped.mesh = pbox
			ped.position = Vector3(side * span_half, 0.525 + step_i * 1.05, 0.0)
			ped.material_override = _accent_mat
			_visual_root.add_child(ped)

		# Main marble pier shaft
		var pier := MeshInstance3D.new()
		var shaft := BoxMesh.new()
		shaft.size = Vector3(pier_w, pier_h - 2.1, pier_d)
		pier.mesh = shaft
		pier.position = Vector3(side * span_half, 2.1 + (pier_h - 2.1) * 0.5, 0.0)
		pier.material_override = _primary_mat
		_visual_root.add_child(pier)

		# Twin front/back projecting fluted pilasters per pier
		for fz in [-1.0, 1.0]:
			for px_off in [-1.55, 1.55]:
				var pil := MeshInstance3D.new()
				var pilb := BoxMesh.new()
				pilb.size = Vector3(0.55, pier_h - 2.6, 0.42)
				pil.mesh = pilb
				pil.position = Vector3(side * span_half + px_off, 2.1 + (pier_h - 2.6) * 0.5, fz * (pier_d * 0.5 + 0.14))
				pil.material_override = _accent_mat
				_visual_root.add_child(pil)

		# Impost capital molding at arch springline
		var imp := MeshInstance3D.new()
		var ibox := BoxMesh.new()
		ibox.size = Vector3(pier_w + 0.75, 0.85, pier_d + 0.75)
		imp.mesh = ibox
		imp.position = Vector3(side * span_half, pier_h + 0.42, 0.0)
		imp.material_override = _accent_mat
		_visual_root.add_child(imp)

	# Curved semicircular segmented arch voussoirs + projecting keystone
	var arch_center_y: float = pier_h + 0.2
	var seg_count: int = 13
	for s in range(seg_count):
		var a0: float = PI * (float(s) / float(seg_count))
		var a1: float = PI * (float(s + 1) / float(seg_count))
		var amid: float = 0.5 * (a0 + a1)
		var is_keystone: bool = (s == seg_count / 2)
		var r_mid: float = inner_r + 0.85
		var vx: float = cos(amid) * r_mid
		var vy: float = arch_center_y + sin(amid) * r_mid
		var arc_len: float = (a1 - a0) * r_mid * 1.18
		var vmesh := MeshInstance3D.new()
		var vbox := BoxMesh.new()
		vbox.size = Vector3(arc_len, 1.95 if is_keystone else 1.55, pier_d + (0.48 if is_keystone else 0.12))
		vmesh.mesh = vbox
		vmesh.position = Vector3(vx, vy, 0.0)
		vmesh.rotation.z = amid - PI * 0.5
		vmesh.material_override = _accent_mat if is_keystone else _primary_mat
		_visual_root.add_child(vmesh)

	# Spandrel side walls above arch curve
	for side in [-1.0, 1.0]:
		var spandrel := MeshInstance3D.new()
		var sbox := BoxMesh.new()
		sbox.size = Vector3(pier_w + 1.8, 4.4, pier_d)
		spandrel.mesh = sbox
		spandrel.position = Vector3(side * (span_half - 0.7), pier_h + 2.5, 0.0)
		spandrel.material_override = _primary_mat
		_visual_root.add_child(spandrel)

	# Sculpted frieze + projecting cornice + triumphal attic parapet
	var frieze := MeshInstance3D.new()
	var fbox := BoxMesh.new()
	fbox.size = Vector3(17.4, 1.45, pier_d + 0.45)
	frieze.mesh = fbox
	frieze.position = Vector3(0.0, 18.7, 0.0)
	frieze.material_override = _accent_mat
	_visual_root.add_child(frieze)

	var cornice := MeshInstance3D.new()
	var cbox := BoxMesh.new()
	cbox.size = Vector3(18.8, 0.95, pier_d + 1.35)
	cornice.mesh = cbox
	cornice.position = Vector3(0.0, 19.9, 0.0)
	cornice.material_override = _accent_mat
	_visual_root.add_child(cornice)

	var attic := MeshInstance3D.new()
	var abox := BoxMesh.new()
	abox.size = Vector3(16.8, 2.75, pier_d + 0.15)
	attic.mesh = abox
	attic.position = Vector3(0.0, 21.75, 0.0)
	attic.material_override = _primary_mat
	_visual_root.add_child(attic)

	var crown := MeshInstance3D.new()
	var crbox := BoxMesh.new()
	crbox.size = Vector3(17.8, 0.65, pier_d + 0.85)
	crown.mesh = crbox
	crown.position = Vector3(0.0, 23.35, 0.0)
	crown.material_override = _accent_mat
	_visual_root.add_child(crown)


func _add_cylinder_collider(rad: float, h: float) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 2
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = rad
	shape.height = h
	cs.shape = shape
	cs.position = Vector3(0.0, h * 0.5, 0.0)
	sb.add_child(cs)
	add_child(sb)


func _add_box_collider(sz: Vector3) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 2
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = sz
	cs.shape = shape
	cs.position = Vector3(0.0, sz.y * 0.5, 0.0)
	sb.add_child(cs)
	add_child(sb)
