# ui-system: unified
class_name OpticalCompanion3D
extends Node3D
## Lumi in the world: the same character as the 2D widget (`ui/optical_companion_widget.gd`).
## One azure body in the signal color with one dark outline, two ink eyes, and a small crest that
## tells her five forms apart. Mood changes her eyes and her pulse, never her hue.
## She floats over the trainer's left shoulder, turns to the nearest point of interest, and glides
## forward when the navigator opens. Pure ArrayMesh: zero raw primitives.

const DS = preload("res://ui/design_system.gd")

const BODY_RADIUS: float = 0.16
const OUTLINE_SCALE: float = 1.075
const EYE_OFFSET: Vector3 = Vector3(0.054, 0.012, 0.148)

var _body_pivot: Node3D = null
var _shell_mi: MeshInstance3D = null
var _outline_mi: MeshInstance3D = null
var _crest_mi: MeshInstance3D = null
var _crest_outline_mi: MeshInstance3D = null
var _eye_l_mi: MeshInstance3D = null
var _eye_r_mi: MeshInstance3D = null
var _body_mat: StandardMaterial3D = null
var _outline_mat: StandardMaterial3D = null
var _eye_mat: StandardMaterial3D = null

var _form_id: String = "halftone_bust"
var _mood_id: String = "calm"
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

	# One body material for every form: the signal color, lit a little from inside so she reads the
	# same azure at noon and at night.
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = DS.SIGNAL
	_body_mat.roughness = 0.55
	_body_mat.metallic = 0.0
	_body_mat.emission_enabled = true
	_body_mat.emission = DS.SIGNAL
	_body_mat.emission_energy_multiplier = 0.28

	# The 2D outline, in 3D: a slightly larger hull drawn inside out in the plate color.
	_outline_mat = StandardMaterial3D.new()
	_outline_mat.albedo_color = DS.PLATE
	_outline_mat.albedo_color.a = 1.0
	_outline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_outline_mat.cull_mode = BaseMaterial3D.CULL_FRONT

	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = DS.INK_ON_SIGNAL
	_eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var body_mesh: ArrayMesh = _build_uv_sphere_mesh(BODY_RADIUS, 20, 14)
	_outline_mi = _add_part("LumiOutline", body_mesh, _outline_mat)
	_outline_mi.scale = Vector3.ONE * OUTLINE_SCALE
	_shell_mi = _add_part("LumiShell", body_mesh, _body_mat)
	_crest_outline_mi = _add_part("LumiCrestOutline", null, _outline_mat)
	_crest_mi = _add_part("LumiCrest", null, _body_mat)

	var eye_mesh: ArrayMesh = _build_uv_sphere_mesh(0.024, 10, 8, Vector3(1.0, 1.0, 0.5))
	_eye_l_mi = _add_part("LumiEyeL", eye_mesh, _eye_mat)
	_eye_l_mi.position = Vector3(-EYE_OFFSET.x, EYE_OFFSET.y, EYE_OFFSET.z)
	_eye_r_mi = _add_part("LumiEyeR", eye_mesh, _eye_mat)
	_eye_r_mi.position = EYE_OFFSET
	_apply_crest()
	_apply_mood_face()


func _add_part(part_name: String, mesh: ArrayMesh, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body_pivot.add_child(mi)
	return mi


func set_form(p_form: String) -> void:
	_ensure_built()
	var norm := p_form.strip_edges().to_lower()
	if norm == _form_id:
		return
	_form_id = norm
	_apply_crest()


func _apply_crest() -> void:
	## The crest is the only part that differs between forms: same color, same outline.
	var crest: ArrayMesh = _build_crest_mesh(_form_id, 0.0)
	_crest_mi.mesh = crest
	_crest_mi.visible = crest != null
	_crest_outline_mi.mesh = _build_crest_mesh(_form_id, BODY_RADIUS * (OUTLINE_SCALE - 1.0))
	_crest_outline_mi.visible = crest != null


func set_mood(p_mood: String) -> void:
	_ensure_built()
	var norm := p_mood.strip_edges().to_lower()
	if norm == _mood_id:
		return
	_mood_id = norm
	_apply_mood_face()


func _apply_mood_face() -> void:
	## Mood lives in the eyes (the same vocabulary the 2D widget draws), never in the body color.
	var eye_scale := Vector3.ONE
	match _mood_id:
		"sleeping":
			eye_scale = Vector3(1.3, 0.22, 1.0)
		"proud":
			eye_scale = Vector3(1.25, 0.5, 1.0)
		"alert", "combat":
			eye_scale = Vector3(1.3, 0.6, 1.0)
		"excited", "curious":
			eye_scale = Vector3(1.35, 1.35, 1.0)
		_:
			pass
	_eye_l_mi.scale = eye_scale
	_eye_r_mi.scale = eye_scale
	var tilt: float = 0.3 if (_mood_id == "alert" or _mood_id == "combat") else 0.0
	_eye_l_mi.rotation.z = -tilt
	_eye_r_mi.rotation.z = tilt
	var lift: float = 0.014 if _mood_id == "thinking" else 0.0
	_eye_l_mi.position.y = EYE_OFFSET.y + lift
	_eye_r_mi.position.y = EYE_OFFSET.y + lift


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

	if _body_pivot != null:
		var pulse_sc: float = 1.0 + (0.06 * sin(_clock * 6.5) if _mood_id == "thinking" else 0.02 * sin(_clock * 2.6))
		_body_pivot.scale = Vector3.ONE * pulse_sc


func count_raw_primitives() -> int:
	var n: int = 0
	for ch in find_children("*", "MeshInstance3D", true, false):
		var mi := ch as MeshInstance3D
		if mi != null and mi.mesh is PrimitiveMesh:
			n += 1
	return n


# =============================================================================
# Pure ArrayMesh builders (zero Godot PrimitiveMesh)
# =============================================================================
static func _build_crest_mesh(p_form: String, grow: float) -> ArrayMesh:
	## One small detail per form, all inside the same bounds. `grow` inflates it for the outline hull.
	var r: float = BODY_RADIUS
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match p_form:
		"plush_ghost":
			for sx in [-1.0, 1.0]:
				_append_uv_sphere(st, r * 0.30 + grow, 10, 8, Vector3.ONE, Vector3(sx * r * 0.70, r * 0.78, 0.0))
		"vinyl_mech":
			_append_box(st, Vector3(r * 0.10 + grow * 2.0, r * 0.42, r * 0.10 + grow * 2.0), Vector3(0.0, r * 1.14, 0.0))
			_append_box(st, Vector3.ONE * (r * 0.30 + grow * 2.0), Vector3(0.0, r * 1.44, 0.0))
		"star_charm":
			# Three studs along the top, a crown. Never four corners: that reads as a lock-on reticle.
			for ang in [0.32, 0.5, 0.68]:
				var dir := Vector3(cos(PI * ang), sin(PI * ang), 0.0)
				_append_box(st, Vector3.ONE * (r * 0.22 + grow * 2.0), dir * r * 1.16)
		"clover_sprite":
			for sx in [-1.0, 1.0]:
				_append_uv_sphere(st, r * 0.24 + grow, 10, 8, Vector3.ONE, Vector3(sx * r * 0.24, r * 1.04, 0.0))
		_:
			return null
	st.generate_normals()
	return st.commit()


static func _build_uv_sphere_mesh(radius: float, segs: int, rings: int, scale_v: Vector3 = Vector3.ONE) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_uv_sphere(st, radius, segs, rings, scale_v, Vector3.ZERO)
	st.generate_normals()
	return st.commit()


static func _append_uv_sphere(st: SurfaceTool, radius: float, segs: int, rings: int, scale_v: Vector3, offset: Vector3) -> void:
	## Clockwise seen from outside, so normals point out and the outline hull can cull its front.
	for r in range(rings):
		var phi0: float = (float(r) / float(rings)) * PI
		var phi1: float = (float(r + 1) / float(rings)) * PI
		for s in range(segs):
			var th0: float = (float(s) / float(segs)) * TAU
			var th1: float = (float(s + 1) / float(segs)) * TAU
			var p00 := Vector3(sin(phi0) * cos(th0), cos(phi0), sin(phi0) * sin(th0)) * radius * scale_v + offset
			var p10 := Vector3(sin(phi0) * cos(th1), cos(phi0), sin(phi0) * sin(th1)) * radius * scale_v + offset
			var p11 := Vector3(sin(phi1) * cos(th1), cos(phi1), sin(phi1) * sin(th1)) * radius * scale_v + offset
			var p01 := Vector3(sin(phi1) * cos(th0), cos(phi1), sin(phi1) * sin(th0)) * radius * scale_v + offset
			if r > 0:
				st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p10)
			if r < rings - 1:
				st.add_vertex(p00); st.add_vertex(p01); st.add_vertex(p11)


static func _append_box(st: SurfaceTool, ext: Vector3, offset: Vector3) -> void:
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
		st.add_vertex(f[0] + offset); st.add_vertex(f[2] + offset); st.add_vertex(f[1] + offset)
		st.add_vertex(f[0] + offset); st.add_vertex(f[3] + offset); st.add_vertex(f[2] + offset)
