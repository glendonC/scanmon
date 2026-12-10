class_name PlazaLanternRing
extends Node3D
## SCANMON Phase 2 () - Joyful Plaza Traversal Collectibles (12 Glowing Sun-Lanterns / Aperture Orbs).
##
## Renders 12 floating golden Sun-Lanterns / Aperture Orbs per city in ONE batched
## `MultiMeshInstance3D` (pure sculpted ArrayMesh core + aperture halo, 0 raw primitives, 0 colliders!):
##   - Placed along each city's iconic arches, fountains, boardwalks, stairs, and park loops.
##   - Smooth magnetic pickup arc when the Trainer/Creature glides within 4.6 m.
##   - Musical pentatonic major chime pitch-scaling (C5 -> D5 -> E5 -> G5 -> A5 -> C6) as you chain
##     pickups within 7.5 s, awarding Evolution XP + a Circuit Complete bonus at 12/12!

signal lantern_collected(
	city_id: String,
	lantern_index: int,
	chain_count: int,
	xp_awarded: int,
	pitch_scale: float,
	world_pos: Vector3,
	circuit_completed: bool
)

const LANTERN_COUNT: int = 12
const MAGNET_RADIUS_M: float = 4.6
const COLLECT_RADIUS_M: float = 1.05
const CHAIN_WINDOW_S: float = 7.5
const RESPAWN_DELAY_S: float = 28.0
const PENTATONIC_RATIOS: Array[float] = [1.0, 1.1225, 1.2599, 1.4983, 1.6818, 2.0]

var active_city_id: String = "nyc_manhattan_lower"
var _mmi: MultiMeshInstance3D = null
var _mat: ShaderMaterial = null
var _lanterns: Array[Dictionary] = []  # {base_pos, pos, state, mag_t, respawn_t, phase}
var _clock: float = 0.0
var _chain_count: int = 0
var _chain_timer: float = 0.0
var _collected_in_circuit: int = 0
var _total_collected_session: int = 0
var _total_xp_awarded: int = 0

static var _lantern_shader_cache: Shader = null


static func _get_lantern_gpu_shader() -> Shader:
	if _lantern_shader_cache != null:
		return _lantern_shader_cache
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform float emission_energy = 2.25;
varying float v_phase;
void vertex() {
	float ph = INSTANCE_CUSTOM.r;
	v_phase = ph;
	float is_idle = INSTANCE_CUSTOM.g; // 1.0 = GPU idle bob/spin/pulse, 0.0 = CPU magnet arc
	float pulse = 0.92 + 0.14 * sin(TIME * 3.4 + ph);
	float yaw = TIME * 1.7 + ph;
	float pitch = sin(TIME * 1.4 + ph) * 0.22;
	float cy = cos(yaw); float sy = sin(yaw);
	float cp = cos(pitch); float sp = sin(pitch);
	vec3 v = VERTEX * mix(1.0, pulse, is_idle);
	// Pitch then Yaw
	vec3 vp = vec3(v.x, v.y * cp - v.z * sp, v.y * sp + v.z * cp);
	vec3 vr = vec3(vp.x * cy + vp.z * sy, vp.y, -vp.x * sy + vp.z * cy);
	float bob_y = sin(TIME * 2.6 + ph) * 0.24 * is_idle;
	VERTEX = mix(VERTEX, vr, is_idle) + vec3(0.0, bob_y, 0.0);
}
void fragment() {
	float w = 0.5 + 0.5 * sin(v_phase + TIME * 1.8);
	vec3 tint = mix(vec3(0.98, 0.62, 0.08), vec3(1.0, 0.42, 0.04), w);
	ALBEDO = COLOR.rgb * tint;
	ROUGHNESS = 0.24;
	METALLIC = 0.24;
	EMISSION = vec3(1.0, 0.46, 0.05) * (emission_energy * 0.46);
}
"""
	_lantern_shader_cache = sh
	return sh


func _ready() -> void:
	_ensure_multimesh_built()


func configure_for_city(city_id: String) -> int:
	active_city_id = city_id.strip_edges().to_lower()
	_ensure_multimesh_built()
	_lanterns.clear()
	_chain_count = 0
	_chain_timer = 0.0
	_collected_in_circuit = 0

	var pts: Array[Vector3] = _get_city_lantern_positions(active_city_id)
	for i in range(LANTERN_COUNT):
		var bp: Vector3 = pts[i % pts.size()]
		_lanterns.append({
			"base_pos": bp,
			"pos": bp,
			"state": "active",  # "active" | "magnet" | "collected"
			"mag_t": 0.0,
			"mag_start": bp,
			"respawn_t": 0.0,
			"phase": float(i) * 0.68,
		})
	_sync_multimesh_transforms()
	return _lanterns.size()


func step_lanterns(delta: float, collector_pos: Vector3) -> Array[Dictionary]:
	## Steps bobbing/spinning glow, magnetic pickup arc, pentatonic chain & XP emission.
	var events: Array[Dictionary] = []
	if _lanterns.is_empty():
		return events

	_clock += delta
	if _chain_timer > 0.0:
		_chain_timer = maxf(0.0, _chain_timer - delta)
		if _chain_timer <= 0.0:
			_chain_count = 0

	var target_chest := collector_pos + Vector3(0.0, 1.15, 0.0)
	var dirty_indices: Array[int] = []
	for i in range(_lanterns.size()):
		var item: Dictionary = _lanterns[i]
		var st: String = String(item["state"])
		var bp: Vector3 = item["base_pos"] as Vector3
		var ph: float = float(item["phase"])

		if st == "collected":
			var rt: float = float(item["respawn_t"]) - delta
			item["respawn_t"] = rt
			if rt <= 0.0:
				item["state"] = "active"
				item["pos"] = bp
				dirty_indices.append(i)
			continue

		if st == "active":
			var bob_pos := bp + Vector3(0.0, sin(_clock * 2.6 + ph) * 0.24, 0.0)
			item["pos"] = bob_pos
			var dist_sq: float = bob_pos.distance_squared_to(target_chest)
			if dist_sq <= COLLECT_RADIUS_M * COLLECT_RADIUS_M:
				events.append(_complete_pickup(i, item, target_chest))
				dirty_indices.append(i)
			elif dist_sq <= MAGNET_RADIUS_M * MAGNET_RADIUS_M:
				item["state"] = "magnet"
				item["mag_t"] = 0.0
				item["mag_start"] = bob_pos
				dirty_indices.append(i)
		elif st == "magnet":
			var mt: float = clampf(float(item["mag_t"]) + delta / 0.24, 0.0, 1.0)
			item["mag_t"] = mt
			var eased: float = mt * mt * (3.0 - 2.0 * mt)
			var start_p: Vector3 = item["mag_start"] as Vector3
			var arc_p: Vector3 = start_p.lerp(target_chest, eased) + Vector3(0.0, sin(mt * PI) * 0.65, 0.0)
			item["pos"] = arc_p
			dirty_indices.append(i)
			if mt >= 1.0 or arc_p.distance_to(target_chest) <= COLLECT_RADIUS_M:
				events.append(_complete_pickup(i, item, target_chest))

	# Idle lantern bob/spin/shimmer runs 100% on GPU vertex shader - only touch MultiMesh on state change/magnet!
	if not dirty_indices.is_empty():
		_sync_multimesh_indices(dirty_indices)
	return events


func set_time_of_day_warmth(tod: String) -> void:
	if _mat == null:
		return
	var key := tod.strip_edges().to_lower()
	if key in ["twilight", "night", "neon_twilight"]:
		_mat.set_shader_parameter("emission_energy", 3.2)
	elif key in ["sunset", "golden", "dusk"]:
		_mat.set_shader_parameter("emission_energy", 2.65)
	else:
		_mat.set_shader_parameter("emission_energy", 2.15)


func get_lantern_count() -> int:
	return _lanterns.size()


func get_active_lantern_count() -> int:
	var n: int = 0
	for item in _lanterns:
		if String(item["state"]) != "collected":
			n += 1
	return n


func get_chain_count() -> int:
	return _chain_count


func get_total_collected() -> int:
	return _total_collected_session


func get_total_xp_awarded() -> int:
	return _total_xp_awarded


func get_lantern_position(idx: int) -> Vector3:
	if idx < 0 or idx >= _lanterns.size():
		return Vector3.ZERO
	return _lanterns[idx]["pos"] as Vector3


func count_raw_primitives() -> int:
	var count: int = 0
	for ch in get_children():
		if ch is MeshInstance3D and (ch as MeshInstance3D).mesh is PrimitiveMesh:
			count += 1
		elif ch is MultiMeshInstance3D:
			var mm := (ch as MultiMeshInstance3D).multimesh
			if mm != null and mm.mesh is PrimitiveMesh:
				count += 1
	return count


func _complete_pickup(idx: int, item: Dictionary, world_pos: Vector3) -> Dictionary:
	item["state"] = "collected"
	item["respawn_t"] = RESPAWN_DELAY_S
	_chain_count += 1
	_chain_timer = CHAIN_WINDOW_S
	_collected_in_circuit += 1
	_total_collected_session += 1

	var circuit_done: bool = (_collected_in_circuit >= LANTERN_COUNT)
	var xp: int = 12 + mini(_chain_count, 6) * 3 + (40 if circuit_done else 0)
	if circuit_done:
		_collected_in_circuit = 0
	_total_xp_awarded += xp

	var pitch_idx: int = (_chain_count - 1) % PENTATONIC_RATIOS.size()
	var pitch_scale: float = PENTATONIC_RATIOS[pitch_idx]

	lantern_collected.emit(active_city_id, idx, _chain_count, xp, pitch_scale, world_pos, circuit_done)
	return {
		"city_id": active_city_id,
		"index": idx,
		"chain": _chain_count,
		"xp": xp,
		"pitch_scale": pitch_scale,
		"world_pos": world_pos,
		"circuit_completed": circuit_done,
	}


func _ensure_multimesh_built() -> void:
	if _mmi != null and is_instance_valid(_mmi):
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _build_sun_lantern_orb_mesh()
	mm.instance_count = LANTERN_COUNT

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "PlazaSunLanternsMMI"
	_mmi.multimesh = mm
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.visibility_range_end = 95.0
	_mat = ShaderMaterial.new()
	_mat.shader = _get_lantern_gpu_shader()
	_mat.set_shader_parameter("emission_energy", 2.25)
	_mmi.material_override = _mat
	add_child(_mmi)


func _sync_multimesh_transforms() -> void:
	var all_idx: Array[int] = []
	for i in range(mini(LANTERN_COUNT, _lanterns.size())):
		all_idx.append(i)
	_sync_multimesh_indices(all_idx)


func _sync_multimesh_indices(indices: Array[int]) -> void:
	if _mmi == null or not is_instance_valid(_mmi) or _mmi.multimesh == null:
		return
	var mm := _mmi.multimesh
	var zero_xf := Transform3D(Basis.from_scale(Vector3(0.0001, 0.0001, 0.0001)), Vector3(0.0, -90.0, 0.0))
	for i in indices:
		if i < 0 or i >= _lanterns.size():
			continue
		var item: Dictionary = _lanterns[i]
		var st: String = String(item["state"])
		var ph: float = float(item["phase"])
		if st == "collected":
			mm.set_instance_transform(i, zero_xf)
			mm.set_instance_custom_data(i, Color(ph, 0.0, 0.0, 1.0))
			continue
		if st == "magnet":
			var p: Vector3 = item["pos"] as Vector3
			var pulse: float = lerpf(1.15, 0.45, float(item["mag_t"]))
			var b := Basis.from_euler(Vector3(sin(_clock * 1.4 + ph) * 0.22, _clock * 1.7 + ph, 0.0)).scaled(Vector3.ONE * pulse)
			mm.set_instance_transform(i, Transform3D(b, p))
			mm.set_instance_custom_data(i, Color(ph, 0.0, 0.0, 1.0))
			mm.set_instance_color(i, Color.WHITE)
		else:
			var bp: Vector3 = item["base_pos"] as Vector3
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, bp))
			mm.set_instance_custom_data(i, Color(ph, 1.0, 0.0, 1.0))
			mm.set_instance_color(i, Color.WHITE)


static func _get_city_lantern_positions(cid: String) -> Array[Vector3]:
	if cid == "nyc_manhattan_lower":
		# Scenic loop hugging Washington Square Fountain promenade, sunlit park paths & Arch approach!
		return [
			Vector3(8.4, 1.35, -3.2),
			Vector3(6.2, 1.45, 5.8),
			Vector3(0.0, 1.40, 9.2),
			Vector3(-6.4, 1.45, 5.6),
			Vector3(-8.8, 1.35, -1.8),
			Vector3(-4.2, 1.55, -8.8),
			Vector3(3.6, 1.50, -11.4),
			Vector3(9.8, 1.65, -18.5),
			Vector3(14.5, 1.85, -27.5),
			Vector3(18.2, 2.05, -36.0),
			Vector3(11.8, 1.40, 10.5),
			Vector3(-12.2, 1.40, 9.8),
		]
	if cid == "tokyo_shibuya":
		return [
			Vector3(-9.5, 1.35, 11.0), Vector3(-4.0, 1.45, 7.5), Vector3(2.5, 1.40, 8.8),
			Vector3(9.0, 1.45, 5.2), Vector3(11.5, 1.55, -2.5), Vector3(7.0, 1.50, -9.8),
			Vector3(0.0, 1.65, -13.0), Vector3(-7.2, 1.50, -10.5), Vector3(-12.8, 1.45, -3.2),
			Vector3(-14.2, 1.40, 4.8), Vector3(14.5, 1.45, 11.2), Vector3(-2.5, 1.55, -4.5),
		]
	# Scenic loop tailored cleanly around the central plaza & north landmark across all other 13 global cities
	return [
		Vector3(6.8, 1.35, 11.5),
		Vector3(11.2, 1.45, 5.2),
		Vector3(12.0, 1.40, -3.0),
		Vector3(8.5, 1.55, -10.8),
		Vector3(3.4, 1.70, -14.8),
		Vector3(-3.4, 1.70, -14.8),
		Vector3(-8.5, 1.55, -10.8),
		Vector3(-12.0, 1.40, -3.0),
		Vector3(-11.2, 1.45, 5.2),
		Vector3(-6.8, 1.35, 11.5),
		Vector3(0.0, 1.45, 16.5),
		Vector3(0.0, 1.65, -5.8),
	]


static func _build_sun_lantern_orb_mesh() -> ArrayMesh:
	## Sculpted faceted golden Sun-Lantern diamond core + tilted Leica optical aperture ring (0 primitives!).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 1. Inner faceted Sun-Lantern diamond core (octahedral prism)
	var top := Vector3(0.0, 0.34, 0.0)
	var bot := Vector3(0.0, -0.34, 0.0)
	var core_r: float = 0.24
	var segs: int = 8
	var c_core := Color("#FFF6CC")
	var c_mid := Color("#FFBE42")
	var c_bot := Color("#F07C28")
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p0 := Vector3(cos(a0) * core_r, 0.0, sin(a0) * core_r)
		var p1 := Vector3(cos(a1) * core_r, 0.0, sin(a1) * core_r)
		st.set_color(c_mid); st.add_vertex(p0)
		st.set_color(c_mid); st.add_vertex(p1)
		st.set_color(c_core); st.add_vertex(top)
		st.set_color(c_mid); st.add_vertex(p1)
		st.set_color(c_mid); st.add_vertex(p0)
		st.set_color(c_bot); st.add_vertex(bot)

	# 2. Outer tilted golden aperture halo ring (18-segment ribbon)
	var r_in: float = 0.36
	var r_out: float = 0.43
	var r_segs: int = 18
	var tilt := Basis.from_euler(Vector3(0.45, 0.0, 0.28))
	var c_ring := Color("#FFE89C")
	for i in range(r_segs):
		var a0: float = (float(i) / float(r_segs)) * TAU
		var a1: float = (float(i + 1) / float(r_segs)) * TAU
		var i0: Vector3 = tilt * Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
		var i1: Vector3 = tilt * Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
		var o0: Vector3 = tilt * Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
		var o1: Vector3 = tilt * Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out)
		st.set_color(c_ring); st.add_vertex(i0)
		st.set_color(c_ring); st.add_vertex(o0)
		st.set_color(c_ring); st.add_vertex(o1)
		st.set_color(c_ring); st.add_vertex(i0)
		st.set_color(c_ring); st.add_vertex(o1)
		st.set_color(c_ring); st.add_vertex(i1)

	st.generate_normals()
	return st.commit()
