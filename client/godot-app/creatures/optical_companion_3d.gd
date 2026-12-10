class_name OpticalCompanion3D
extends Node3D
## LUMI 3D - Diegetic Floating Shoulder Optical Companion (Pure ArrayMesh, 0 Raw Primitives!).
##
## Orbits organically over the Trainer's left shoulder in the 3D city like Destiny's Ghost /
## Cortana, with two self-illuminated expressive eyes that literally turn toward the nearest
## NPC, Portal, Wild Scanmon, or Tracked Objective, and a subtle mood-tinted orbital halo ring.
## Glides gracefully forward when Lumi's [TAB] Command Hub is summoned and sleeps automatically
## whenever non-world screens are active.

const MOOD_COLORS: Dictionary = {
	"calm": Color("#7BE89A"),
	"curious": Color("#5ED7F8"),
	"listening": Color("#78A6FF"),
	"excited": Color("#FFD65A"),
	"alert": Color("#FF5A4E"),
	"proud": Color("#39D99B"),
	"thinking": Color("#FF4FA6"),
	"sleeping": Color("#8E9CB8"),
	"combat": Color("#FF6A3D"),
	"guide": Color("#3CC8F0"),
}

var _body_pivot: Node3D = null
var _shell_mi: MeshInstance3D = null
var _ring_mi: MeshInstance3D = null
var _eye_l_mi: MeshInstance3D = null
var _eye_r_mi: MeshInstance3D = null
var _shell_mat: StandardMaterial3D = null
var _ring_mat: StandardMaterial3D = null
var _eye_mat: StandardMaterial3D = null

var _form_id: String = "halftone_bust"
var _mood_id: String = "calm"
var _mood_col: Color = Color("#7BE89A")
var _clock: float = 0.0
var _summoned_t: float = 0.0
var _is_summoned: bool = false
var _look_target_world: Vector3 = Vector3.ZERO
var _has_look_target: bool = false
var _built: bool = false


func _ready() -> void:
	name = "OpticalCompanion3D"
	_ensure_built()


func _ensure_built() -> void:
	if _built:
		return
	_built = true

	_body_pivot = Node3D.new()
	_body_pivot.name = "LumiPivot"
	add_child(_body_pivot)

	_shell_mat = StandardMaterial3D.new()
	_shell_mat.albedo_color = Color("#F4F2EC")
	_shell_mat.roughness = 0.28
	_shell_mat.metallic = 0.14
	_shell_mat.emission_enabled = true
	_shell_mat.emission = _mood_col
	_shell_mat.emission_energy_multiplier = 0.55

	_shell_mi = MeshInstance3D.new()
	_shell_mi.name = "LumiShell"
	_shell_mi.mesh = _build_sculpted_shell_mesh(_form_id)
	_shell_mi.material_override = _shell_mat
	_shell_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body_pivot.add_child(_shell_mi)

	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = _mood_col
	_ring_mat.emission_enabled = true
	_ring_mat.emission = _mood_col
	_ring_mat.emission_energy_multiplier = 1.65
	_ring_mat.roughness = 0.2
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color.a = 0.85

	_ring_mi = MeshInstance3D.new()
	_ring_mi.name = "LumiHaloRing"
	_ring_mi.mesh = _build_torus_ring_mesh(0.24, 0.016, 24, 8)
	_ring_mi.material_override = _ring_mat
	_ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body_pivot.add_child(_ring_mi)

	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = Color.WHITE
	_eye_mat.emission_enabled = true
	_eye_mat.emission = Color.WHITE
	_eye_mat.emission_energy_multiplier = 2.4
	_eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var eye_mesh := _build_uv_sphere_mesh(0.030, 10, 8, Vector3(0.85, 1.35, 0.65))
	_eye_l_mi = MeshInstance3D.new()
	_eye_l_mi.name = "LumiEyeL"
	_eye_l_mi.mesh = eye_mesh
	_eye_l_mi.material_override = _eye_mat
	_eye_l_mi.position = Vector3(-0.056, 0.018, 0.145)
	_eye_l_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body_pivot.add_child(_eye_l_mi)

	_eye_r_mi = MeshInstance3D.new()
	_eye_r_mi.name = "LumiEyeR"
	_eye_r_mi.mesh = eye_mesh
	_eye_r_mi.material_override = _eye_mat
	_eye_r_mi.position = Vector3(0.056, 0.018, 0.145)
	_eye_r_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body_pivot.add_child(_eye_r_mi)


func set_form(p_form: String) -> void:
	_ensure_built()
	var norm := p_form.strip_edges().to_lower()
	if norm == _form_id:
		return
	_form_id = norm
	if _shell_mi != null:
		_shell_mi.mesh = _build_sculpted_shell_mesh(_form_id)
	if _shell_mat != null:
		match _form_id:
			"plush_ghost":
				_shell_mat.albedo_color = Color("#ECEFF6")
				_shell_mat.roughness = 0.78
				_shell_mat.metallic = 0.02
			"vinyl_mech":
				_shell_mat.albedo_color = Color("#7494F8")
				_shell_mat.roughness = 0.18
				_shell_mat.metallic = 0.25
			"star_charm":
				_shell_mat.albedo_color = Color("#FFD954")
				_shell_mat.roughness = 0.22
				_shell_mat.metallic = 0.18
			"clover_sprite":
				_shell_mat.albedo_color = Color("#4CC9F0")
				_shell_mat.roughness = 0.65
				_shell_mat.metallic = 0.04
			_:
				_shell_mat.albedo_color = Color("#F4F2EC")
				_shell_mat.roughness = 0.28
				_shell_mat.metallic = 0.14


func set_mood(p_mood: String) -> void:
	_ensure_built()
	var norm := p_mood.strip_edges().to_lower()
	_mood_id = norm
	var target_c: Color = MOOD_COLORS.get(norm, MOOD_COLORS["calm"])
	_mood_col = target_c
	if _shell_mat != null:
		_shell_mat.emission = _mood_col
		_shell_mat.emission_energy_multiplier = 1.15 if (norm == "thinking" or norm == "alert") else 0.50
	if _ring_mat != null:
		_ring_mat.albedo_color = Color(_mood_col.r, _mood_col.g, _mood_col.b, 0.85)
		_ring_mat.emission = _mood_col


func set_summoned(summoned: bool) -> void:
	_is_summoned = summoned


func set_look_target(world_pos: Vector3, active: bool = true) -> void:
	_look_target_world = world_pos
	_has_look_target = active


func clear_look_target() -> void:
	_has_look_target = false


func get_form() -> String:
	return _form_id


func get_mood() -> String:
	return _mood_id


func step_companion(delta: float, anchor_pos: Vector3, anchor_yaw: float) -> void:
	if not visible:
		return
	_ensure_built()
	_clock += delta
	_summoned_t = lerpf(_summoned_t, 1.0 if _is_summoned else 0.0, clampf(delta * 6.5, 0.0, 1.0))

	# Float gracefully over the Trainer's left shoulder, gliding slightly forward when summoned!
	var right_v := Vector3(cos(anchor_yaw), 0.0, -sin(anchor_yaw))
	var fwd_v := Vector3(sin(anchor_yaw), 0.0, cos(anchor_yaw))
	var bob_y: float = sin(_clock * 2.6) * 0.085
	var shoulder_offset := -right_v * lerpf(0.68, 0.42, _summoned_t) + fwd_v * lerpf(-0.12, 0.72, _summoned_t) + Vector3(0.0, lerpf(1.62, 1.54, _summoned_t) + bob_y, 0.0)
	var desired_pos := anchor_pos + shoulder_offset

	if global_position.distance_squared_to(desired_pos) > 36.0:
		global_position = desired_pos
	else:
		global_position = global_position.lerp(desired_pos, clampf(delta * 6.8, 0.0, 1.0))

	# Face nearby interactable / NPC / Portal, or face Trainer's forward direction
	var look_dir: Vector3 = fwd_v
	if _has_look_target:
		var d: Vector3 = _look_target_world - global_position
		d.y = clampf(d.y, -1.2, 1.2)
		if d.length_squared() > 0.04:
			look_dir = d.normalized()
	var target_yaw: float = atan2(look_dir.x, look_dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * 7.5, 0.0, 1.0))

	if _ring_mi != null:
		var spin_s: float = 3.2 if _mood_id == "thinking" else 0.95
		_ring_mi.rotation.z = _clock * spin_s
		_ring_mi.rotation.x = 0.52 + sin(_clock * 1.4) * 0.22
	if _body_pivot != null:
		var pulse_sc: float = 1.0 + (0.08 * sin(_clock * 6.5) if _mood_id == "thinking" else 0.025 * sin(_clock * 2.6))
		_body_pivot.scale = Vector3.ONE * pulse_sc


func count_raw_primitives() -> int:
	var n: int = 0
	for ch in find_children("*", "MeshInstance3D", true, false):
		var mi := ch as MeshInstance3D
		if mi != null and mi.mesh is PrimitiveMesh:
			n += 1
	return n


# =============================================================================
# Pure ArrayMesh Builders (STRICTLY 0 Godot PrimitiveMesh!)
# =============================================================================
static func _build_sculpted_shell_mesh(p_form: String) -> ArrayMesh:
	match p_form:
		"vinyl_mech":
			return _build_rounded_box_mesh(Vector3(0.28, 0.24, 0.24))
		"star_charm":
			return _build_octa_star_mesh(0.20)
		"plush_ghost":
			return _build_uv_sphere_mesh(0.16, 14, 12, Vector3(0.95, 1.16, 0.95))
		"clover_sprite":
			return _build_uv_sphere_mesh(0.17, 14, 10, Vector3(1.12, 1.04, 0.86))
		_:
			# Sleek iridescent teardrop/dome optical prism core
			return _build_uv_sphere_mesh(0.155, 16, 12, Vector3(0.96, 1.12, 0.96))


static func _build_uv_sphere_mesh(radius: float, segs: int, rings: int, scale_v: Vector3 = Vector3.ONE) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in range(rings):
		var v0: float = float(r) / float(rings)
		var v1: float = float(r + 1) / float(rings)
		var phi0: float = v0 * PI
		var phi1: float = v1 * PI
		for s in range(segs):
			var u0: float = float(s) / float(segs)
			var u1: float = float(s + 1) / float(segs)
			var th0: float = u0 * TAU
			var th1: float = u1 * TAU
			var p00 := Vector3(sin(phi0) * cos(th0), cos(phi0), sin(phi0) * sin(th0)) * radius * scale_v
			var p10 := Vector3(sin(phi0) * cos(th1), cos(phi0), sin(phi0) * sin(th1)) * radius * scale_v
			var p11 := Vector3(sin(phi1) * cos(th1), cos(phi1), sin(phi1) * sin(th1)) * radius * scale_v
			var p01 := Vector3(sin(phi1) * cos(th0), cos(phi1), sin(phi1) * sin(th0)) * radius * scale_v
			if r > 0:
				st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
			if r < rings - 1:
				st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()


static func _build_rounded_box_mesh(ext: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hx := ext.x * 0.5
	var hy := ext.y * 0.5
	var hz := ext.z * 0.5
	var faces := [
		[Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz)],
		[Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)],
		[Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz)],
		[Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz)],
		[Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz)],
	]
	for f in faces:
		st.add_vertex(f[0]); st.add_vertex(f[1]); st.add_vertex(f[2])
		st.add_vertex(f[0]); st.add_vertex(f[2]); st.add_vertex(f[3])
	st.generate_normals()
	return st.commit()


static func _build_octa_star_mesh(r: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[Vector3] = []
	for i in range(10):
		var a: float = float(i) * (TAU / 10.0) - PI * 0.5
		var rad: float = r if (i % 2 == 0) else (r * 0.54)
		pts.append(Vector3(cos(a) * rad, sin(a) * rad, 0.0))
	var f_tip := Vector3(0.0, 0.0, r * 0.42)
	var b_tip := Vector3(0.0, 0.0, -r * 0.42)
	for i in range(10):
		var p0 := pts[i]
		var p1 := pts[(i + 1) % 10]
		st.add_vertex(f_tip); st.add_vertex(p0); st.add_vertex(p1)
		st.add_vertex(b_tip); st.add_vertex(p1); st.add_vertex(p0)
	st.generate_normals()
	return st.commit()


static func _build_torus_ring_mesh(major_r: float, minor_r: float, maj_segs: int, min_segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(maj_segs):
		var a0: float = (float(i) / float(maj_segs)) * TAU
		var a1: float = (float(i + 1) / float(maj_segs)) * TAU
		for j in range(min_segs):
			var b0: float = (float(j) / float(min_segs)) * TAU
			var b1: float = (float(j + 1) / float(min_segs)) * TAU
			var p00 := Vector3((major_r + minor_r * cos(b0)) * cos(a0), minor_r * sin(b0), (major_r + minor_r * cos(b0)) * sin(a0))
			var p10 := Vector3((major_r + minor_r * cos(b0)) * cos(a1), minor_r * sin(b0), (major_r + minor_r * cos(b0)) * sin(a1))
			var p11 := Vector3((major_r + minor_r * cos(b1)) * cos(a1), minor_r * sin(b1), (major_r + minor_r * cos(b1)) * sin(a1))
			var p01 := Vector3((major_r + minor_r * cos(b1)) * cos(a0), minor_r * sin(b1), (major_r + minor_r * cos(b1)) * sin(a0))
			st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
			st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()
