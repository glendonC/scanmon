class_name CityPortalRing
extends Node3D
## Walk-Through Leica-Aperture 3D Gaussian Splat Optical Portal ().
##
## Mounted in every global city hub plaza (`0` raw Godot primitives!):
##   1. Sculpted Blender 5.2.3 LTS `leica_portal_ring.glb` anodized aperture frame
##   2. Dedicated `SubViewport` (512x512, own_world_3d = true) hosting a live
##      `GaussianSplatRenderer` loaded with the destination city's `.scsplat` diorama
##      (8,600-10,300 real GPU-instanced 3D Gaussian ellipsoids!)
##   3. Real-time head-tracked 3D parallax camera (`update_parallax(observer_cam)`)
##      so peering from different angles shifts true 3D depth inside the destination city!
##   4. Walk-through warp trigger (`step_portal(delta, player_pos, observer_cam)`) with
##      chromatic Gaussian-dissolve transition + `[N]` 14-city cycling + shared 3D Splat
##      Portal Postcard playback!

const SplatRendererCls = preload("res://world/gaussian_splat_renderer.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")

const RING_GLB_PATH: String = "res://assets/world/props/leica_portal_ring.glb"
const PORTAL_WINDOW_SHADER_PATH: String = "res://shaders/portal_aperture_window.gdshader"

const APERTURE_CENTER_Y: float = 1.88
const APERTURE_RADIUS_M: float = 1.50
const WALK_THROUGH_RADIUS_M: float = 1.42
const DISSOLVE_DURATION_S: float = 0.55

signal portal_destination_changed(city_id: String, display_title: String, splat_count: int)
signal portal_warp_started(destination_city_id: String)
signal portal_warp_completed(destination_city_id: String)

static var _ring_glb_cache: PackedScene = null

var home_city_id: String = "nyc_manhattan_lower"
var destination_city_id: String = "singapore_marina"
var custom_postcard_title: String = ""
var custom_postcard_sha256: String = ""

var _ring_visual: Node3D = null
var _window_mi: MeshInstance3D = null
var _window_mat: ShaderMaterial = null
var _sub_vp: SubViewport = null
var _vp_cam: Camera3D = null
var _splat_renderer: SplatRendererCls = null
var _vp_world_env: WorldEnvironment = null

var _clock: float = 0.0
var _warp_active: bool = false
var _warp_elapsed: float = 0.0
var _warp_cooldown: float = 0.0
var _prev_local_z: float = 2.0
var _last_parallax_offset: Vector3 = Vector3.ZERO
var _last_rendered_parallax: Vector3 = Vector3(1e6, 1e6, 1e6)
var _portal_render_enabled: bool = true
var _ring_glb_loaded: bool = false


func _ready() -> void:
	_ensure_built()


func _ensure_built() -> void:
	if _window_mi != null and is_instance_valid(_window_mi):
		return

	# 1. Sculpted Leica-Aperture Portal Frame GLB (0 raw Godot primitives!)
	var packed := _load_ring_glb()
	if packed != null:
		var inst := packed.instantiate()
		if inst is Node3D:
			_ring_visual = inst as Node3D
			_ring_visual.name = "LeicaPortalRingFrame"
			add_child(_ring_visual)
			_ring_glb_loaded = true

	# 2. Isolated SubViewport (own_world_3d = true) hosting live 3D Gaussian Splat Diorama!
	_sub_vp = SubViewport.new()
	_sub_vp.name = "PortalSplatViewport"
	_sub_vp.size = Vector2i(512, 512)
	_sub_vp.own_world_3d = true
	_sub_vp.transparent_bg = false
	_sub_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_sub_vp.msaa_3d = Viewport.MSAA_DISABLED
	add_child(_sub_vp)
	# Portal splat viewport never simulates 3D physics - deactivate Jolt PhysicsSpace3D!
	if _sub_vp.world_3d != null:
		PhysicsServer3D.space_set_active(_sub_vp.world_3d.space, false)

	# Rich deep optical sky backdrop inside portal SubViewport so 3D Gaussian splats POP with zero whiteout!
	_vp_world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0D1C30")
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.85
	_vp_world_env.environment = env
	_sub_vp.add_child(_vp_world_env)

	_vp_cam = Camera3D.new()
	_vp_cam.name = "PortalParallaxCamera"
	_vp_cam.fov = 48.0
	_vp_cam.near = 0.1
	_vp_cam.far = 64.0
	_vp_cam.position = Vector3(0.0, 2.05, 3.6)
	_vp_cam.look_at_from_position(_vp_cam.position, Vector3(0.0, 1.85, -3.2), Vector3.UP)
	_vp_cam.current = true
	_sub_vp.add_child(_vp_cam)

	_splat_renderer = SplatRendererCls.new()
	_splat_renderer.name = "DestinationGaussianSplats"
	_sub_vp.add_child(_splat_renderer)

	# 3. Circular Optical Aperture Disk (pure procedural ArrayMesh, 0 raw primitives!)
	_window_mi = MeshInstance3D.new()
	_window_mi.name = "PortalOpticalWindow"
	_window_mi.mesh = _build_disk_array_mesh(APERTURE_RADIUS_M, 40)
	_window_mi.position = Vector3(0.0, APERTURE_CENTER_Y, 0.0)
	_window_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sh: Shader = load(PORTAL_WINDOW_SHADER_PATH) as Shader
	_window_mat = ShaderMaterial.new()
	if sh != null:
		_window_mat.shader = sh
	_window_mat.set_shader_parameter("u_portal_tex", _sub_vp.get_texture())
	_window_mi.material_override = _window_mat
	add_child(_window_mi)

	set_destination_city(destination_city_id)


func configure_for_home_city(current_city_id: String, preferred_dest: String = "") -> void:
	_ensure_built()
	home_city_id = CityRegistryCls.normalize_city_id(current_city_id)
	var dest: String = CityRegistryCls.normalize_city_id(preferred_dest) if not preferred_dest.is_empty() else destination_city_id
	if dest == home_city_id:
		dest = CityRegistryCls.get_next_city_id(home_city_id, true)
	set_destination_city(dest)
	_warp_cooldown = 2.0


func set_destination_city(target_city_id: String) -> bool:
	_ensure_built()
	var norm: String = CityRegistryCls.normalize_city_id(target_city_id)
	destination_city_id = norm
	custom_postcard_title = ""
	custom_postcard_sha256 = ""
	var spec := CityRegistryCls.get_city_spec(norm)
	var splat_path: String = String(spec.get("splat_path", "res://assets/world/splats/singapore_marina.scsplat"))
	var ok: bool = _splat_renderer.load_from_scsplat_file(splat_path)
	if ok and _vp_cam != null:
		_splat_renderer.depth_sort_for_camera(_vp_cam, true)
	var acc := Color(String(spec.get("accent_hex", "#2EE0B8")))
	if _window_mat != null:
		_window_mat.set_shader_parameter("u_accent_color", Vector3(acc.r, acc.g, acc.b))
	if _vp_world_env != null and _vp_world_env.environment != null:
		_vp_world_env.environment.background_color = acc.darkened(0.82)
	_last_rendered_parallax = Vector3(1e6, 1e6, 1e6)
	if _sub_vp != null and _portal_render_enabled:
		_sub_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	portal_destination_changed.emit(norm, String(spec.get("display_title", norm)), get_loaded_splat_count())
	return ok


func cycle_destination_city(include_bonus_tokyo: bool = true) -> String:
	var nxt: String = CityRegistryCls.get_next_city_id(destination_city_id, include_bonus_tokyo)
	if nxt == home_city_id:
		nxt = CityRegistryCls.get_next_city_id(nxt, include_bonus_tokyo)
	set_destination_city(nxt)
	return nxt


func load_custom_splat_postcard(scsplat_bytes: PackedByteArray, title: String, city_id: String = "", sha256_hex: String = "") -> bool:
	_ensure_built()
	if not _splat_renderer.load_from_scsplat_bytes(scsplat_bytes):
		return false
	if not city_id.is_empty():
		destination_city_id = CityRegistryCls.normalize_city_id(city_id)
	custom_postcard_title = title.strip_edges()
	custom_postcard_sha256 = sha256_hex
	if _vp_cam != null:
		_splat_renderer.depth_sort_for_camera(_vp_cam, true)
	_last_rendered_parallax = Vector3(1e6, 1e6, 1e6)
	if _sub_vp != null and _portal_render_enabled:
		_sub_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	return true


func set_portal_render_active(active: bool) -> void:
	_portal_render_enabled = active
	if _sub_vp != null and is_instance_valid(_sub_vp):
		if not active:
			_sub_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		else:
			_last_rendered_parallax = Vector3(1e6, 1e6, 1e6)
			_sub_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func export_current_splat_bytes() -> PackedByteArray:
	if _splat_renderer == null:
		return PackedByteArray()
	return _splat_renderer.export_to_scsplat_bytes()


func get_splat_renderer() -> SplatRendererCls:
	return _splat_renderer


func get_loaded_splat_count() -> int:
	return _splat_renderer.get_splat_count() if _splat_renderer != null else 0


func is_warping() -> bool:
	return _warp_active


func trigger_walk_through_warp() -> void:
	if _warp_active:
		return
	_warp_active = true
	_warp_elapsed = 0.0
	portal_warp_started.emit(destination_city_id)


func update_parallax(observer_cam: Camera3D) -> Vector3:
	## Head-tracked 3D optical parallax: tracks viewer position relative to the Leica portal
	## plane and shifts the internal 3D Gaussian Splat camera so peeking left/right/up/down
	## reveals genuine 3D perspective depth into the destination city!
	_ensure_built()
	if observer_cam == null or not is_instance_valid(observer_cam) or _vp_cam == null:
		return Vector3.ZERO
	var local_cam: Vector3 = to_local(observer_cam.global_position) if is_inside_tree() else observer_cam.global_position
	var px: float = clampf(local_cam.x * 0.28, -1.65, 1.65)
	var py: float = clampf((local_cam.y - APERTURE_CENTER_Y) * 0.22, -0.75, 0.95)
	var pz: float = clampf(local_cam.z * 0.16, -0.85, 1.25)
	_last_parallax_offset = Vector3(px, py, pz)

	var eye_pos := Vector3(px, 2.05 + py, 3.6 + pz)
	_vp_cam.look_at_from_position(eye_pos, Vector3(px * -0.18, 1.85 + py * 0.15, -3.2), Vector3.UP)
	if _window_mat != null:
		_window_mat.set_shader_parameter("u_parallax_uv_shift", Vector2(-px * 0.35, py * 0.35))
	var cam_dist_sq: float = local_cam.length_squared()
	var moved_enough: bool = _last_parallax_offset.distance_squared_to(_last_rendered_parallax) > 0.000036
	if _portal_render_enabled and visible and (_warp_active or (cam_dist_sq < 2304.0 and moved_enough)):
		if _splat_renderer != null:
			_splat_renderer.depth_sort_for_camera(_vp_cam, false)
		if _sub_vp != null:
			_sub_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		_last_rendered_parallax = _last_parallax_offset
	elif _sub_vp != null and not _warp_active and _sub_vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS:
		_sub_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return _last_parallax_offset


func step_portal(delta: float, player_pos: Vector3, observer_cam: Camera3D = null) -> Dictionary:
	_ensure_built()
	_clock += delta
	if _warp_cooldown > 0.0:
		_warp_cooldown = maxf(0.0, _warp_cooldown - delta)

	if observer_cam != null:
		update_parallax(observer_cam)

	if _window_mat != null:
		_window_mat.set_shader_parameter("u_time", _clock)

	# Animate chromatic Gaussian-dissolve warp
	if _warp_active:
		_warp_elapsed += delta
		var prog: float = clampf(_warp_elapsed / DISSOLVE_DURATION_S, 0.0, 1.0)
		if _window_mat != null:
			_window_mat.set_shader_parameter("u_dissolve_progress", prog)
		if _splat_renderer != null:
			_splat_renderer.set_dissolve_progress(prog, _clock)
		if _warp_elapsed >= DISSOLVE_DURATION_S:
			_warp_active = false
			_warp_elapsed = 0.0
			_warp_cooldown = 2.6
			if _window_mat != null:
				_window_mat.set_shader_parameter("u_dissolve_progress", 0.0)
			if _splat_renderer != null:
				_splat_renderer.set_dissolve_progress(0.0, _clock)
			portal_warp_completed.emit(destination_city_id)
			return {"warped": true, "destination_city_id": destination_city_id}
		return {"warped": false, "dissolve_progress": prog}

	# Check physical walk-through crossing across the portal aperture plane (local Z crossing 0 within aperture!)
	var local_p: Vector3 = to_local(player_pos) if is_inside_tree() else (player_pos - global_position)
	var horiz_r: float = absf(local_p.x)
	var crossed_plane: bool = (_prev_local_z * local_p.z <= 0.0 and absf(_prev_local_z - local_p.z) < 4.5) or absf(local_p.z) < 0.42
	_prev_local_z = local_p.z

	if _warp_cooldown <= 0.0 and horiz_r <= WALK_THROUGH_RADIUS_M and absf(local_p.z) < 0.68 and crossed_plane:
		trigger_walk_through_warp()
		return {"warped": false, "warp_triggered": true, "destination_city_id": destination_city_id}

	return {"warped": false, "distance_m": local_p.length()}


func get_world_label_descriptor() -> Dictionary:
	var spec := CityRegistryCls.get_city_spec(destination_city_id)
	var dest_name: String = custom_postcard_title if not custom_postcard_title.is_empty() else String(spec.get("name", destination_city_id)).to_upper()
	var country: String = String(spec.get("country", "")).to_upper()
	var title_s := "3D PORTAL -> %s" % dest_name if country.is_empty() else "3D PORTAL -> %s · %s" % [dest_name, country]
	return {
		"id": "city_splat_portal",
		"title": title_s,
		"prompt_text": "WALK IN TO WARP  ·  [N] NEXT CITY",
		"badge": "SPLAT PORTAL",
		"world_pos": global_position + Vector3(0.0, APERTURE_CENTER_Y + 2.08, 0.0),
		"color": Color(String(spec.get("accent_hex", "#2EE0B8"))),
	}


func get_portal_audit() -> Dictionary:
	return {
		"home_city_id": home_city_id,
		"destination_city_id": destination_city_id,
		"ring_glb_loaded": _ring_glb_loaded,
		"splat_count": get_loaded_splat_count(),
		"uses_raw_primitives": false,
		"last_parallax_offset": [_last_parallax_offset.x, _last_parallax_offset.y, _last_parallax_offset.z],
		"custom_postcard_sha256": custom_postcard_sha256,
	}


static func _load_ring_glb() -> PackedScene:
	if _ring_glb_cache != null:
		return _ring_glb_cache
	if not FileAccess.file_exists(RING_GLB_PATH):
		return null
	var bytes := FileAccess.get_file_as_bytes(RING_GLB_PATH)
	if bytes.is_empty():
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(bytes, "", state) != OK:
		return null
	var root_n := doc.generate_scene(state)
	if root_n == null:
		return null
	_set_owner_recursive(root_n, root_n)
	var packed := PackedScene.new()
	if packed.pack(root_n) != OK:
		root_n.free()
		return null
	root_n.free()
	_ring_glb_cache = packed
	return packed


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for ch in node.get_children():
		ch.owner = owner_root
		_set_owner_recursive(ch, owner_root)


static func _build_disk_array_mesh(radius: float, segments: int = 40) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = maxi(16, segments)
	for i in range(n):
		var a0: float = (float(i) / float(n)) * TAU
		var a1: float = (float(i + 1) / float(n)) * TAU
		var p1 := Vector3(cos(a0) * radius, sin(a0) * radius, 0.0)
		var p2 := Vector3(cos(a1) * radius, sin(a1) * radius, 0.0)
		var uv0 := Vector2(0.5, 0.5)
		var uv1 := Vector2(0.5 + 0.5 * cos(a0), 0.5 - 0.5 * sin(a0))
		var uv2 := Vector2(0.5 + 0.5 * cos(a1), 0.5 - 0.5 * sin(a1))

		st.set_normal(Vector3(0, 0, 1))
		st.set_uv(uv0)
		st.add_vertex(Vector3.ZERO)
		st.set_normal(Vector3(0, 0, 1))
		st.set_uv(uv1)
		st.add_vertex(p1)
		st.set_normal(Vector3(0, 0, 1))
		st.set_uv(uv2)
		st.add_vertex(p2)
	return st.commit()
