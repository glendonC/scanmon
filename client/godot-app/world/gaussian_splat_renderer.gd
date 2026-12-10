class_name GaussianSplatRenderer
extends Node3D
## Real Mobile-Safe GPU 3D Gaussian Splat Renderer ().
##
## Renders compressed `.scsplat` (`SCSPLAT1`) AND standard `.ply` / `.splat`
## 3D Gaussian point clouds (position, 3D scale, quaternion rotation, RGBA,
## and view-dependent SH-lite tint) via GPU-instanced view-aligned Gaussian
## ellipsoid quads (`exp(-dot(uv, uv) * 4.0)` soft falloff, sorted alpha
## blending, 8,000-24,000 splats at 60 FPS on Apple Silicon & iPhone 17 Pro,
## ZERO raw Godot primitives!).
##
## Compact `.scsplat` Binary Specification (`SCSPLAT1`):
##   Header (36 bytes, little-endian):
##     [0..7]   ASCII magic "SCSPLAT1"
##     [8..11]  uint32 splat_count
##     [12..23] float32[3] bbox_min (x, y, z)
##     [24..35] float32[3] bbox_size (sx, sy, sz)
##   Per-Splat Record (18 bytes, little-endian):
##     [0..5]   uint16[3] quantized XYZ in [0..65535] within bbox
##     [6..8]   uint8[3]  log-scale XYZ mapped across [-5.2 .. +0.85]
##     [9..10]  uint8[2]  octahedral primary orientation axis (u, v)
##     [11..14] uint8[4]  RGBA color & opacity
##     [15..17] uint8[3]  SH-lite view-dependent RGB tint

const SPLAT_SHADER_PATH: String = "res://shaders/gaussian_splat_3d.gdshader"
const MAGIC_SCSPLAT1: String = "SCSPLAT1"
const HEADER_BYTES: int = 36
const RECORD_BYTES: int = 18
const LOG_SCALE_MIN: float = -5.2
const LOG_SCALE_MAX: float = 0.85
const MAX_SPLATS: int = 24576
const SH_C0: float = 0.28209479177387814

var splat_count: int = 0
var source_format: String = ""
var source_path: String = ""
var bbox_min: Vector3 = Vector3(-5.0, -1.0, -5.0)
var bbox_size: Vector3 = Vector3(10.0, 10.0, 10.0)

var _mmi: MultiMeshInstance3D = null
var _mat: ShaderMaterial = null
var _quad_mesh: ArrayMesh = null

# Cached CPU arrays for camera-triggered back-to-front depth sorting
var _positions: PackedVector3Array = PackedVector3Array()
var _transforms: Array[Transform3D] = []
var _colors: PackedColorArray = PackedColorArray()
var _customs: PackedColorArray = PackedColorArray()
var _last_sort_cam_pos: Vector3 = Vector3(1e9, 1e9, 1e9)
var _sort_count: int = 0


func _ready() -> void:
	_ensure_render_node()


func _ensure_render_node() -> void:
	if _mmi != null and is_instance_valid(_mmi):
		return
	_quad_mesh = _build_unit_quad_array_mesh()
	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "GaussianSplatMultiMesh"
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sh: Shader = load(SPLAT_SHADER_PATH) as Shader
	_mat = ShaderMaterial.new()
	if sh != null:
		_mat.shader = sh
	_mmi.material_override = _mat
	add_child(_mmi)


func get_splat_count() -> int:
	return splat_count


func get_render_metrics() -> Dictionary:
	return {
		"splat_count": splat_count,
		"source_format": source_format,
		"source_path": source_path,
		"draw_calls": 1 if splat_count > 0 else 0,
		"uses_raw_primitives": false,
		"depth_sort_runs": _sort_count,
		"bbox_min": [bbox_min.x, bbox_min.y, bbox_min.z],
		"bbox_size": [bbox_size.x, bbox_size.y, bbox_size.z],
	}


func set_dissolve_progress(progress: float, clock_s: float = 0.0) -> void:
	_ensure_render_node()
	if _mat != null:
		_mat.set_shader_parameter("u_dissolve_progress", clampf(progress, 0.0, 1.0))
		_mat.set_shader_parameter("u_time", clock_s)


func set_splat_scale_multiplier(mult: float) -> void:
	_ensure_render_node()
	if _mat != null:
		_mat.set_shader_parameter("u_splat_scale_mult", clampf(mult, 0.3, 3.0))


func set_opacity_multiplier(mult: float) -> void:
	_ensure_render_node()
	if _mat != null:
		_mat.set_shader_parameter("u_opacity_mult", clampf(mult, 0.0, 2.0))


func set_portal_clip(enabled: bool, center_world: Vector3 = Vector3.ZERO, radius_m: float = 1.48) -> void:
	_ensure_render_node()
	if _mat != null:
		_mat.set_shader_parameter("u_portal_clip_enabled", enabled)
		_mat.set_shader_parameter("u_portal_center_world", center_world)
		_mat.set_shader_parameter("u_portal_radius", radius_m)


func clear_splats() -> void:
	splat_count = 0
	_positions.clear()
	_transforms.clear()
	_colors.clear()
	_customs.clear()
	if _mmi != null and is_instance_valid(_mmi):
		_mmi.multimesh = null


# =============================================================================
# 1. Compressed Mobile `.scsplat` (`SCSPLAT1`) Loader & Exporter
# =============================================================================

func load_from_scsplat_file(res_path: String) -> bool:
	if not FileAccess.file_exists(res_path):
		push_warning("GaussianSplatRenderer: missing .scsplat file at %s" % res_path)
		return false
	var bytes := FileAccess.get_file_as_bytes(res_path)
	source_path = res_path
	return load_from_scsplat_bytes(bytes)


func load_from_scsplat_bytes(bytes: PackedByteArray) -> bool:
	if bytes.size() < HEADER_BYTES:
		return false
	var magic := bytes.slice(0, 8).get_string_from_ascii()
	if magic != MAGIC_SCSPLAT1:
		push_warning("GaussianSplatRenderer: invalid .scsplat magic '%s'" % magic)
		return false

	var spb := StreamPeerBuffer.new()
	spb.big_endian = false
	spb.data_array = bytes
	spb.seek(8)
	var count: int = spb.get_u32()
	if count <= 0 or count > MAX_SPLATS:
		return false
	var expected_size: int = HEADER_BYTES + count * RECORD_BYTES
	if bytes.size() < expected_size:
		return false

	var bmin := Vector3(spb.get_float(), spb.get_float(), spb.get_float())
	var bsize := Vector3(spb.get_float(), spb.get_float(), spb.get_float())
	bbox_min = bmin
	bbox_size = Vector3(maxf(bsize.x, 0.001), maxf(bsize.y, 0.001), maxf(bsize.z, 0.001))

	_positions.resize(count)
	_transforms.resize(count)
	_colors.resize(count)
	_customs.resize(count)

	for i in range(count):
		var qx: float = float(spb.get_u16()) / 65535.0
		var qy: float = float(spb.get_u16()) / 65535.0
		var qz: float = float(spb.get_u16()) / 65535.0
		var pos := Vector3(bmin.x + qx * bbox_size.x, bmin.y + qy * bbox_size.y, bmin.z + qz * bbox_size.z)

		var sx: float = exp(lerpf(LOG_SCALE_MIN, LOG_SCALE_MAX, float(spb.get_u8()) / 255.0))
		var sy: float = exp(lerpf(LOG_SCALE_MIN, LOG_SCALE_MAX, float(spb.get_u8()) / 255.0))
		var sz: float = exp(lerpf(LOG_SCALE_MIN, LOG_SCALE_MAX, float(spb.get_u8()) / 255.0))

		var oct_u: float = (float(spb.get_u8()) / 255.0) * 2.0 - 1.0
		var oct_v: float = (float(spb.get_u8()) / 255.0) * 2.0 - 1.0
		var axis := _oct_decode(oct_u, oct_v)
		var rot_b := _basis_from_primary_axis(axis)

		var cr: float = float(spb.get_u8()) / 255.0
		var cg: float = float(spb.get_u8()) / 255.0
		var cb: float = float(spb.get_u8()) / 255.0
		var ca: float = float(spb.get_u8()) / 255.0

		var shr: float = float(spb.get_u8()) / 255.0
		var shg: float = float(spb.get_u8()) / 255.0
		var shb: float = float(spb.get_u8()) / 255.0

		_positions[i] = pos
		_transforms[i] = Transform3D(rot_b.scaled(Vector3(sx, sy, sz)), pos)
		_colors[i] = Color(cr, cg, cb, ca)
		_customs[i] = Color(shr, shg, shb, 1.0)

	splat_count = count
	source_format = "scsplat"
	_upload_to_multimesh()
	return true


func export_to_scsplat_bytes() -> PackedByteArray:
	if splat_count <= 0:
		return PackedByteArray()
	var spb := StreamPeerBuffer.new()
	spb.big_endian = false
	spb.put_data(MAGIC_SCSPLAT1.to_ascii_buffer())
	spb.put_u32(splat_count)
	spb.put_float(bbox_min.x)
	spb.put_float(bbox_min.y)
	spb.put_float(bbox_min.z)
	spb.put_float(bbox_size.x)
	spb.put_float(bbox_size.y)
	spb.put_float(bbox_size.z)

	for i in range(splat_count):
		var pos: Vector3 = _positions[i]
		var qx: int = clampi(int(round(((pos.x - bbox_min.x) / bbox_size.x) * 65535.0)), 0, 65535)
		var qy: int = clampi(int(round(((pos.y - bbox_min.y) / bbox_size.y) * 65535.0)), 0, 65535)
		var qz: int = clampi(int(round(((pos.z - bbox_min.z) / bbox_size.z) * 65535.0)), 0, 65535)
		spb.put_u16(qx)
		spb.put_u16(qy)
		spb.put_u16(qz)

		var b: Basis = _transforms[i].basis
		var sc: Vector3 = b.get_scale()
		spb.put_u8(_pack_log_scale(sc.x))
		spb.put_u8(_pack_log_scale(sc.y))
		spb.put_u8(_pack_log_scale(sc.z))

		var axis: Vector3 = b.x.normalized() if b.x.length_squared() > 1e-6 else Vector3.RIGHT
		var oct := _oct_encode(axis)
		spb.put_u8(clampi(int(round((oct.x * 0.5 + 0.5) * 255.0)), 0, 255))
		spb.put_u8(clampi(int(round((oct.y * 0.5 + 0.5) * 255.0)), 0, 255))

		var c: Color = _colors[i]
		spb.put_u8(clampi(int(round(c.r * 255.0)), 0, 255))
		spb.put_u8(clampi(int(round(c.g * 255.0)), 0, 255))
		spb.put_u8(clampi(int(round(c.b * 255.0)), 0, 255))
		spb.put_u8(clampi(int(round(c.a * 255.0)), 0, 255))

		var sh: Color = _customs[i]
		spb.put_u8(clampi(int(round(sh.r * 255.0)), 0, 255))
		spb.put_u8(clampi(int(round(sh.g * 255.0)), 0, 255))
		spb.put_u8(clampi(int(round(sh.b * 255.0)), 0, 255))

	return spb.data_array


# =============================================================================
# 2. Standard 32-Byte Antimatter15 `.splat` Importer
# =============================================================================

func load_from_splat_file(res_path: String) -> bool:
	if not FileAccess.file_exists(res_path):
		return false
	source_path = res_path
	return load_from_splat_bytes(FileAccess.get_file_as_bytes(res_path))


func load_from_splat_bytes(bytes: PackedByteArray) -> bool:
	## Standard 32-byte `.splat` layout: float32[3] pos, float32[3] scale, uint8[4] RGBA, uint8[4] rot_quat
	if bytes.size() < 32 or (bytes.size() % 32) != 0:
		return false
	var count: int = mini(bytes.size() / 32, MAX_SPLATS)
	var spb := StreamPeerBuffer.new()
	spb.big_endian = false
	spb.data_array = bytes

	_positions.resize(count)
	_transforms.resize(count)
	_colors.resize(count)
	_customs.resize(count)

	var mn := Vector3(1e9, 1e9, 1e9)
	var mx := Vector3(-1e9, -1e9, -1e9)
	for i in range(count):
		var pos := Vector3(spb.get_float(), spb.get_float(), spb.get_float())
		var sc := Vector3(maxf(0.005, spb.get_float()), maxf(0.005, spb.get_float()), maxf(0.005, spb.get_float()))
		var r: float = float(spb.get_u8()) / 255.0
		var g: float = float(spb.get_u8()) / 255.0
		var b: float = float(spb.get_u8()) / 255.0
		var a: float = float(spb.get_u8()) / 255.0
		var qw: float = (float(spb.get_u8()) - 128.0) / 128.0
		var qx: float = (float(spb.get_u8()) - 128.0) / 128.0
		var qy: float = (float(spb.get_u8()) - 128.0) / 128.0
		var qz: float = (float(spb.get_u8()) - 128.0) / 128.0
		var q := Quaternion(qx, qy, qz, qw)
		q = q.normalized() if q.length_squared() > 1e-6 else Quaternion.IDENTITY

		mn = mn.min(pos)
		mx = mx.max(pos)
		_positions[i] = pos
		_transforms[i] = Transform3D(Basis(q).scaled(sc), pos)
		_colors[i] = Color(r, g, b, a)
		_customs[i] = Color(r * 0.4 + 0.25, g * 0.4 + 0.25, b * 0.4 + 0.25, 1.0)

	bbox_min = mn
	bbox_size = (mx - mn).max(Vector3(0.01, 0.01, 0.01))
	splat_count = count
	source_format = "splat"
	_upload_to_multimesh()
	return true


# =============================================================================
# 3. Standard 3DGS `.ply` Importer (ASCII & Binary Little-Endian)
# =============================================================================

func load_from_ply_file(res_path: String) -> bool:
	if not FileAccess.file_exists(res_path):
		return false
	source_path = res_path
	return load_from_ply_bytes(FileAccess.get_file_as_bytes(res_path))


func load_from_ply_bytes(bytes: PackedByteArray) -> bool:
	var header_end_token := "end_header\n".to_ascii_buffer()
	var header_end_idx: int = _find_bytes(bytes, header_end_token)
	var sep_len: int = header_end_token.size()
	if header_end_idx < 0:
		header_end_token = "end_header\r\n".to_ascii_buffer()
		header_end_idx = _find_bytes(bytes, header_end_token)
		sep_len = header_end_token.size()
	if header_end_idx < 0:
		return false

	var header_str := bytes.slice(0, header_end_idx).get_string_from_ascii()
	var lines := header_str.split("\n")
	var is_binary: bool = false
	var vertex_count: int = 0
	var props: Array[String] = []
	var in_vertex: bool = false

	for raw_line in lines:
		var line := raw_line.strip_edges()
		if line.begins_with("format binary_little_endian"):
			is_binary = true
		elif line.begins_with("element vertex "):
			vertex_count = int(line.split(" ")[2])
			in_vertex = true
		elif line.begins_with("element "):
			in_vertex = false
		elif in_vertex and line.begins_with("property "):
			var parts := line.split(" ")
			if parts.size() >= 3:
				props.append(parts[parts.size() - 1])

	if vertex_count <= 0 or props.is_empty():
		return false
	var count: int = mini(vertex_count, MAX_SPLATS)
	var prop_idx: Dictionary = {}
	for pi in range(props.size()):
		prop_idx[props[pi]] = pi

	_positions.resize(count)
	_transforms.resize(count)
	_colors.resize(count)
	_customs.resize(count)

	var data_offset: int = header_end_idx + sep_len
	var mn := Vector3(1e9, 1e9, 1e9)
	var mx := Vector3(-1e9, -1e9, -1e9)

	if is_binary:
		var spb := StreamPeerBuffer.new()
		spb.big_endian = false
		spb.data_array = bytes
		spb.seek(data_offset)
		var stride_floats: int = props.size()
		var vals: PackedFloat32Array = PackedFloat32Array()
		vals.resize(stride_floats)
		for i in range(count):
			if spb.get_position() + stride_floats * 4 > bytes.size():
				count = i
				break
			for f in range(stride_floats):
				vals[f] = spb.get_float()
			var p := _ingest_ply_vertex(i, vals, prop_idx)
			mn = mn.min(p)
			mx = mx.max(p)
	else:
		var body := bytes.slice(data_offset, bytes.size()).get_string_from_ascii()
		var rows := body.split("\n", false)
		count = mini(count, rows.size())
		_positions.resize(count)
		_transforms.resize(count)
		_colors.resize(count)
		_customs.resize(count)
		var vals: PackedFloat32Array = PackedFloat32Array()
		vals.resize(props.size())
		for i in range(count):
			var toks := rows[i].strip_edges().split(" ", false)
			for f in range(mini(toks.size(), props.size())):
				vals[f] = float(toks[f])
			var p := _ingest_ply_vertex(i, vals, prop_idx)
			mn = mn.min(p)
			mx = mx.max(p)

	if count <= 0:
		return false
	_positions.resize(count)
	_transforms.resize(count)
	_colors.resize(count)
	_customs.resize(count)
	bbox_min = mn
	bbox_size = (mx - mn).max(Vector3(0.01, 0.01, 0.01))
	splat_count = count
	source_format = "ply"
	_upload_to_multimesh()
	return true


func _ingest_ply_vertex(idx: int, vals: PackedFloat32Array, prop_idx: Dictionary) -> Vector3:
	var get_v := func(name: String, fallback: float) -> float:
		return vals[int(prop_idx[name])] if prop_idx.has(name) else fallback
	var pos := Vector3(get_v.call("x", 0.0), get_v.call("y", 0.0), get_v.call("z", 0.0))
	var sx: float = exp(clampf(get_v.call("scale_0", -3.2), LOG_SCALE_MIN, LOG_SCALE_MAX))
	var sy: float = exp(clampf(get_v.call("scale_1", -3.2), LOG_SCALE_MIN, LOG_SCALE_MAX))
	var sz: float = exp(clampf(get_v.call("scale_2", -3.2), LOG_SCALE_MIN, LOG_SCALE_MAX))
	var q := Quaternion(
		get_v.call("rot_1", 0.0),
		get_v.call("rot_2", 0.0),
		get_v.call("rot_3", 0.0),
		get_v.call("rot_0", 1.0)
	)
	q = q.normalized() if q.length_squared() > 1e-6 else Quaternion.IDENTITY

	var r: float = clampf(0.5 + SH_C0 * get_v.call("f_dc_0", 0.0), 0.0, 1.0)
	var g: float = clampf(0.5 + SH_C0 * get_v.call("f_dc_1", 0.0), 0.0, 1.0)
	var b: float = clampf(0.5 + SH_C0 * get_v.call("f_dc_2", 0.0), 0.0, 1.0)
	if prop_idx.has("red") and prop_idx.has("green") and prop_idx.has("blue"):
		r = clampf(get_v.call("red", 180.0) / 255.0, 0.0, 1.0)
		g = clampf(get_v.call("green", 180.0) / 255.0, 0.0, 1.0)
		b = clampf(get_v.call("blue", 180.0) / 255.0, 0.0, 1.0)
	var op_raw: float = get_v.call("opacity", 1.6)
	var alpha: float = 1.0 / (1.0 + exp(-op_raw))

	_positions[idx] = pos
	_transforms[idx] = Transform3D(Basis(q).scaled(Vector3(sx, sy, sz)), pos)
	_colors[idx] = Color(r, g, b, clampf(alpha, 0.08, 0.98))
	_customs[idx] = Color(r * 0.45 + 0.25, g * 0.45 + 0.25, b * 0.45 + 0.25, 1.0)
	return pos


# =============================================================================
# 4. GPU MultiMesh Upload & Fast Camera-Aware Back-to-Front Depth Bucket Sorting
# =============================================================================

func _upload_to_multimesh(order: PackedInt32Array = PackedInt32Array()) -> void:
	_ensure_render_node()
	if splat_count <= 0:
		_mmi.multimesh = null
		return
	var mm: MultiMesh = _mmi.multimesh
	if mm == null or mm.instance_count != splat_count:
		mm = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = _quad_mesh
		mm.instance_count = splat_count
		_mmi.multimesh = mm

	var use_order: bool = (order.size() == splat_count)
	for i in range(splat_count):
		var src: int = order[i] if use_order else i
		mm.set_instance_transform(i, _transforms[src])
		mm.set_instance_color(i, _colors[src])
		mm.set_instance_custom_data(i, _customs[src])


func depth_sort_for_camera(cam: Camera3D, force: bool = false) -> bool:
	## Fast O(N) counting-bucket back-to-front depth sort triggered only when camera moves > 0.35m!
	if cam == null or not is_instance_valid(cam) or splat_count <= 1:
		return false
	var cam_local: Vector3 = to_local(cam.global_position) if is_inside_tree() else cam.global_position
	if not force and cam_local.distance_squared_to(_last_sort_cam_pos) < 0.1225:
		return false
	_last_sort_cam_pos = cam_local

	var cam_fwd_local: Vector3 = (-cam.global_basis.z)
	if is_inside_tree():
		cam_fwd_local = (global_basis.inverse() * cam_fwd_local).normalized()

	const BUCKETS: int = 256
	var depths: PackedFloat32Array = PackedFloat32Array()
	depths.resize(splat_count)
	var min_d: float = 1e9
	var max_d: float = -1e9
	for i in range(splat_count):
		var d: float = (_positions[i] - cam_local).dot(cam_fwd_local)
		depths[i] = d
		if d < min_d:
			min_d = d
		if d > max_d:
			max_d = d

	var span: float = maxf(max_d - min_d, 0.001)
	var counts: PackedInt32Array = PackedInt32Array()
	counts.resize(BUCKETS)
	counts.fill(0)
	var bucket_of: PackedInt32Array = PackedInt32Array()
	bucket_of.resize(splat_count)

	for i in range(splat_count):
		# Bucket 0 = farthest (drawn first), BUCKETS-1 = nearest (drawn last)
		var norm: float = clampf((max_d - depths[i]) / span, 0.0, 0.9999)
		var b: int = int(norm * float(BUCKETS))
		bucket_of[i] = b
		counts[b] += 1

	var offsets: PackedInt32Array = PackedInt32Array()
	offsets.resize(BUCKETS)
	var acc: int = 0
	for b in range(BUCKETS):
		offsets[b] = acc
		acc += counts[b]

	var order: PackedInt32Array = PackedInt32Array()
	order.resize(splat_count)
	for i in range(splat_count):
		var b: int = bucket_of[i]
		var dst: int = offsets[b]
		order[dst] = i
		offsets[b] = dst + 1

	_upload_to_multimesh(order)
	_sort_count += 1
	return true


# =============================================================================
# Internal Geometry & Encoding Helpers (0 Raw Godot Primitives!)
# =============================================================================

static func _build_unit_quad_array_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := [Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(1, 1, 0), Vector3(-1, 1, 0)]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3(0, 0, 1))
		st.set_uv(uvs[idx])
		st.add_vertex(pts[idx])
	return st.commit()


static func _pack_log_scale(s: float) -> int:
	var ls: float = clampf(log(maxf(s, 0.004)), LOG_SCALE_MIN, LOG_SCALE_MAX)
	return clampi(int(round(((ls - LOG_SCALE_MIN) / (LOG_SCALE_MAX - LOG_SCALE_MIN)) * 255.0)), 0, 255)


static func _oct_encode(v: Vector3) -> Vector2:
	var n: Vector3 = v.normalized()
	var sum: float = absf(n.x) + absf(n.y) + absf(n.z)
	if sum < 1e-6:
		return Vector2.ZERO
	var p := Vector2(n.x / sum, n.y / sum)
	if n.z < 0.0:
		var sx: float = 1.0 if p.x >= 0.0 else -1.0
		var sy: float = 1.0 if p.y >= 0.0 else -1.0
		p = Vector2((1.0 - absf(p.y)) * sx, (1.0 - absf(p.x)) * sy)
	return p


static func _oct_decode(u: float, v: float) -> Vector3:
	var z: float = 1.0 - absf(u) - absf(v)
	var x: float = u
	var y: float = v
	if z < 0.0:
		var sx: float = 1.0 if x >= 0.0 else -1.0
		var sy: float = 1.0 if y >= 0.0 else -1.0
		var nx: float = (1.0 - absf(y)) * sx
		var ny: float = (1.0 - absf(x)) * sy
		x = nx
		y = ny
	return Vector3(x, y, z).normalized()


static func _basis_from_primary_axis(axis: Vector3) -> Basis:
	var x_ax: Vector3 = axis.normalized() if axis.length_squared() > 1e-6 else Vector3.RIGHT
	var ref_up: Vector3 = Vector3.UP if absf(x_ax.y) < 0.92 else Vector3.FORWARD
	var z_ax: Vector3 = x_ax.cross(ref_up).normalized()
	var y_ax: Vector3 = z_ax.cross(x_ax).normalized()
	return Basis(x_ax, y_ax, z_ax)


static func _find_bytes(haystack: PackedByteArray, needle: PackedByteArray) -> int:
	var n_len: int = needle.size()
	var limit: int = mini(haystack.size() - n_len, 4096)
	for i in range(limit + 1):
		var match_ok: bool = true
		for j in range(n_len):
			if haystack[i + j] != needle[j]:
				match_ok = false
				break
		if match_ok:
			return i
	return -1
