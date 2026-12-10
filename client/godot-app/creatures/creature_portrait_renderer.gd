class_name CreaturePortraitRenderer
extends Node
## Real-Time Studio 3D Portrait Renderer for ALL Scanmon Species (including Live First-Discovery Scans!).
##
## Architecture (v5 Zero-Leak Baker):
##   - Uses at most 2 shared reusable `SubViewport` bakers with `PhysicsServer3D.space_set_active(..., false)`
##     so ZERO Jolt Physics worlds are stepped for UI portraits (eliminates 24-world Jolt job overflow!).
##   - Each portrait immediately returns a stable `ImageTexture` cached in LRU order; once the baker
##     finishes rendering (2 frames for BoneAttachment3D sync + Metal draw), it copies the image into the
##     `ImageTexture`, immediately frees the temporary rig (0 idle `RigDriver._process` nodes!), and sets
##     `SubViewport.UPDATE_DISABLED` + `set_process(false)` when the queue drains.
##   - Headless-safe: returns a valid sized `ImageTexture` immediately with zero GPU readbacks or orphans.
##
## Simple UI API (safe to call from any `Control._draw()` or `TextureRect`):
##   var tex: Texture2D = CreaturePortraitRenderer.get_portrait_texture(blueprint, 128)
##   CreaturePortraitRenderer.invalidate_species_portrait(species_id)  # on live shell hot-swap

const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")

const DEFAULT_PORTRAIT_SIZE: int = 128
const MAX_CACHED_PORTRAITS: int = 32
const BAKER_SLOTS: int = 2
const SETTLE_FRAMES: int = 3

signal portrait_baked(cache_key: String)

static var _host: Node = null
static var _textures: Dictionary = {}  # cache_key -> ImageTexture
static var _lru_order: Array[String] = []
static var _pending_queue: Array[Dictionary] = []  # {"key", "blueprint", "size_px", "tex"}
static var _pending_keys: Dictionary = {}  # cache_key -> true
static var bake_generation: int = 0

var _bakers: Array[Dictionary] = []  # [{"vp", "cam", "rig", "job", "frames_left"}]


static func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


static func _ensure_host() -> Node:
	if _host != null and is_instance_valid(_host):
		return _host
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var tree := ml as SceneTree
		if tree.root != null:
			var existing := tree.root.get_node_or_null("CreaturePortraitRendererHost")
			if existing != null:
				_host = existing
				return _host
			var script_res := load("res://creatures/creature_portrait_renderer.gd") as GDScript
			var h: Node = script_res.new() as Node
			h.name = "CreaturePortraitRendererHost"
			_host = h
			Callable(CreaturePortraitRenderer, "_deferred_attach_host").call_deferred()
			return _host
	return null


static func _deferred_attach_host() -> void:
	if _host == null or not is_instance_valid(_host) or _host.get_parent() != null:
		return
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var tree := ml as SceneTree
		if tree.root != null:
			tree.root.add_child(_host)


func _ready() -> void:
	set_process(not _is_headless() and not _pending_queue.is_empty())


func _enter_tree() -> void:
	if not _is_headless() and not _pending_queue.is_empty():
		set_process(true)


static func has_pending_bakes() -> bool:
	if not _pending_queue.is_empty():
		return true
	if _host != null and is_instance_valid(_host):
		for b in _host._bakers:
			if int(b.get("frames_left", 0)) > 0:
				return true
	return false


static func get_host() -> Node:
	return _ensure_host()


static func _make_cache_key(blueprint: Dictionary, size_px: int) -> String:
	var sid: String = String(blueprint.get("species_id", "")).strip_edges().to_lower()
	if sid.is_empty():
		sid = String(blueprint.get("display_name", "scanmon")).strip_edges().to_lower()
	var morph: Variant = blueprint.get("morphology", {})
	var shell_tag: String = ""
	if typeof(morph) == TYPE_DICTIONARY:
		var md := morph as Dictionary
		var parts: Variant = md.get("modular_parts", {})
		if typeof(parts) == TYPE_DICTIONARY:
			shell_tag = String((parts as Dictionary).get("back_shell", ""))
		var face_t: String = String(md.get("face_archetype", ""))
		var body_m: String = String(md.get("body_mode", ""))
		shell_tag += "|%s|%s" % [body_m, face_t]
	var evo_stage: int = 1
	var tax: Variant = blueprint.get("taxonomy", {})
	if typeof(tax) == TYPE_DICTIONARY:
		evo_stage = clampi(int((tax as Dictionary).get("evolution_stage", 1)), 1, 3)
	return "%s|%s|st%d|%d" % [sid, shell_tag, evo_stage, clampi(size_px, 64, 256)]


static func get_portrait_texture(blueprint: Dictionary, size_px: int = DEFAULT_PORTRAIT_SIZE) -> Texture2D:
	## Returns a crisp transparent-background 3D studio portrait Texture2D for any creature blueprint.
	## Works immediately on frame 1 (returns stable ImageTexture that fills once baked, then uses 0 GPU/Jolt!).
	if blueprint.is_empty():
		return null
	var host := _ensure_host()
	if host == null:
		return null

	var clean_sz: int = clampi(size_px, 64, 256)
	var key: String = _make_cache_key(blueprint, clean_sz)
	if _textures.has(key):
		var existing_tex := _textures[key] as ImageTexture
		if existing_tex != null:
			_touch_lru(key)
			return existing_tex
		_textures.erase(key)

	_evict_if_full()
	var placeholder_img := Image.create(clean_sz, clean_sz, false, Image.FORMAT_RGBA8)
	placeholder_img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var img_tex := ImageTexture.create_from_image(placeholder_img)
	_textures[key] = img_tex
	_touch_lru(key)

	if not _is_headless() and not _pending_keys.has(key):
		_pending_keys[key] = true
		_pending_queue.append({
			"key": key,
			"blueprint": blueprint.duplicate(true),
			"size_px": clean_sz,
			"tex": img_tex,
		})
		if host.is_inside_tree():
			host.set_process(true)
	return img_tex


static func invalidate_species_portrait(species_id: String) -> void:
	## Call when a species's 3D `.glb` shell hot-swaps in live so its 3D portrait re-renders!
	var prefix: String = species_id.strip_edges().to_lower() + "|"
	var to_drop: Array[String] = []
	for k in _textures.keys():
		if String(k).begins_with(prefix):
			to_drop.append(String(k))
	for k in to_drop:
		_free_entry(k)


static func warm_portraits_for_blueprints(blueprints: Array, size_px: int = DEFAULT_PORTRAIT_SIZE) -> int:
	var count: int = 0
	for bp_v in blueprints:
		if typeof(bp_v) == TYPE_DICTIONARY and not (bp_v as Dictionary).is_empty():
			if get_portrait_texture(bp_v as Dictionary, size_px) != null:
				count += 1
	return count


static func clear_all_portraits() -> void:
	_textures.clear()
	_lru_order.clear()
	_pending_queue.clear()
	_pending_keys.clear()
	var h := _host
	_host = null
	if h != null and is_instance_valid(h):
		if h.has_method("_cleanup_bakers"):
			h.call("_cleanup_bakers")
		var p := h.get_parent()
		if p != null:
			p.remove_child(h)
		if is_instance_valid(h):
			h.free()


static func _touch_lru(key: String) -> void:
	var idx := _lru_order.find(key)
	if idx >= 0:
		_lru_order.remove_at(idx)
	_lru_order.append(key)


static func _evict_if_full() -> void:
	while _lru_order.size() >= MAX_CACHED_PORTRAITS:
		var oldest: String = _lru_order[0]
		_free_entry(oldest)


static func _free_entry(key: String) -> void:
	_textures.erase(key)
	_pending_keys.erase(key)
	var idx := _lru_order.find(key)
	if idx >= 0:
		_lru_order.remove_at(idx)


func _cleanup_bakers() -> void:
	for b in _bakers:
		var rig: Node = b.get("rig", null)
		if rig != null and is_instance_valid(rig):
			var rp := rig.get_parent()
			if rp != null:
				rp.remove_child(rig)
			rig.free()
		var vp: SubViewport = b.get("vp", null)
		if vp != null and is_instance_valid(vp):
			var par := vp.get_parent()
			if par != null:
				par.remove_child(vp)
			vp.free()
	_bakers.clear()


func _exit_tree() -> void:
	_cleanup_bakers()
	_textures.clear()
	_lru_order.clear()
	_pending_queue.clear()
	_pending_keys.clear()
	if _host == self:
		_host = null


func _ensure_bakers() -> void:
	if not _bakers.is_empty():
		return
	for i in range(BAKER_SLOTS):
		var vp := SubViewport.new()
		vp.name = "SharedPortraitBakerVP_%d" % i
		vp.size = Vector2i(DEFAULT_PORTRAIT_SIZE, DEFAULT_PORTRAIT_SIZE)
		vp.own_world_3d = true
		vp.transparent_bg = true
		vp.msaa_3d = Viewport.MSAA_2X
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(vp)
		# CRITICAL: Deactivate isolated Jolt PhysicsSpace3D - portraits never simulate physics!
		if vp.world_3d != null:
			PhysicsServer3D.space_set_active(vp.world_3d.space, false)

		var world_env := WorldEnvironment.new()
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.0, 0.0, 0.0, 0.0)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.90, 0.93, 0.98, 1.0)
		env.ambient_light_energy = 0.92
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = 1.08
		world_env.environment = env
		vp.add_child(world_env)

		var key_light := DirectionalLight3D.new()
		key_light.light_color = Color(1.0, 0.97, 0.92)
		key_light.light_energy = 1.65
		key_light.shadow_enabled = false
		key_light.rotation_degrees = Vector3(-28.0, 24.0, 0.0)
		vp.add_child(key_light)

		var rim_light := DirectionalLight3D.new()
		rim_light.light_color = Color(0.76, 0.88, 1.0)
		rim_light.light_energy = 0.80
		rim_light.shadow_enabled = false
		rim_light.rotation_degrees = Vector3(-18.0, -142.0, 0.0)
		vp.add_child(rim_light)

		var cam := Camera3D.new()
		cam.fov = 28.0
		cam.near = 0.05
		cam.far = 24.0
		cam.current = true
		vp.add_child(cam)

		_bakers.append({
			"vp": vp,
			"cam": cam,
			"rig": null,
			"job": {},
			"frames_left": 0,
			"reframed": false,
		})


func _process(_delta: float) -> void:
	if _is_headless():
		set_process(false)
		return
	if _pending_queue.is_empty():
		var any_busy := false
		for b in _bakers:
			if int(b.get("frames_left", 0)) > 0:
				any_busy = true
				break
		if not any_busy:
			set_process(false)
			return

	_ensure_bakers()
	var any_active := false
	for b in _bakers:
		var vp: SubViewport = b["vp"] as SubViewport
		var cam: Camera3D = b["cam"] as Camera3D
		var left: int = int(b.get("frames_left", 0))

		if left > 0:
			var rig: RigDriver = b.get("rig", null) as RigDriver
			if not bool(b.get("reframed", false)) and rig != null and is_instance_valid(rig) and rig.is_inside_tree():
				_reframe_camera_for_rig(rig, cam)
				b["reframed"] = true
			left -= 1
			b["frames_left"] = left
			if left <= 0:
				var job: Dictionary = b.get("job", {})
				var target_tex := job.get("tex", null) as ImageTexture
				var key_s: String = String(job.get("key", ""))
				if target_tex != null and _textures.has(key_s):
					var vp_tex := vp.get_texture()
					if vp_tex != null:
						var img := vp_tex.get_image()
						if img != null and not img.is_empty():
							target_tex.set_image(img)
							bake_generation += 1
							portrait_baked.emit(key_s)
				if rig != null and is_instance_valid(rig):
					var rp := rig.get_parent()
					if rp != null:
						rp.remove_child(rig)
					rig.free()
				b["rig"] = null
				b["job"] = {}
				vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
			else:
				any_active = true

		# Pull next queued portrait if this baker slot is free
		if int(b.get("frames_left", 0)) <= 0 and not _pending_queue.is_empty():
			var next_job: Dictionary = _pending_queue.pop_front()
			var nkey: String = String(next_job.get("key", ""))
			_pending_keys.erase(nkey)
			if not _textures.has(nkey):
				continue
			var sz: int = int(next_job.get("size_px", DEFAULT_PORTRAIT_SIZE))
			if vp.size != Vector2i(sz, sz):
				vp.size = Vector2i(sz, sz)
			var rig_new: RigDriver = Assembler.assemble_creature(next_job["blueprint"] as Dictionary, Color("#DCEBFF"))
			if rig_new == null:
				continue
			rig_new.position = Vector3.ZERO
			rig_new.rotation = Vector3(0.0, 0.34, 0.0)
			vp.add_child(rig_new)
			if rig_new.has_method("set_face_expression_preview"):
				rig_new.set_face_expression_preview("neutral")
			rig_new._process(0.02)
			rig_new.set_process(false)
			_reframe_camera_for_rig(rig_new, cam)
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			b["rig"] = rig_new
			b["job"] = next_job
			b["reframed"] = false
			b["frames_left"] = SETTLE_FRAMES
			any_active = true

	if not any_active and _pending_queue.is_empty():
		set_process(false)


static func _reframe_camera_for_rig(rig: Node3D, cam: Camera3D) -> void:
	var aabb := _compute_visible_aabb(rig)
	var center := aabb.get_center()
	var max_extent: float = maxf(maxf(aabb.size.x, aabb.size.y), maxf(aabb.size.z, 0.45))
	var fov_deg: float = 28.0
	cam.fov = fov_deg
	var half_rad: float = deg_to_rad(fov_deg * 0.5)
	var dist: float = (max_extent * 0.62) / maxf(tan(half_rad), 0.15)
	dist = clampf(dist, 0.95, 4.2)
	var cam_pos := center + Vector3(0.0, max_extent * 0.06, dist)
	cam.look_at_from_position(cam_pos, center, Vector3.UP)


static func _compute_visible_aabb(root_node: Node3D) -> AABB:
	var has_box: bool = false
	var combined := AABB(Vector3(-0.35, 0.0, -0.35), Vector3(0.70, 0.85, 0.70))
	var stack: Array = [[root_node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var cur: Node = pair[0] as Node
		var acc_xf: Transform3D = pair[1] as Transform3D
		if cur is Node3D and cur != root_node:
			var n3 := cur as Node3D
			if not n3.visible:
				continue
			if n3 is BoneAttachment3D:
				var ba := n3 as BoneAttachment3D
				var par_skel := ba.get_parent() as Skeleton3D
				if par_skel != null and ba.bone_idx >= 0 and ba.bone_idx < par_skel.get_bone_count():
					acc_xf = acc_xf * par_skel.get_bone_global_pose(ba.bone_idx)
				else:
					acc_xf = acc_xf * n3.transform
			else:
				acc_xf = acc_xf * n3.transform
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null and not mi.name.to_lower().contains("shadow"):
				var local_aabb := mi.mesh.get_aabb()
				if local_aabb.size.length_squared() > 0.0001:
					var world_box := acc_xf * local_aabb
					if not has_box:
						combined = world_box
						has_box = true
					else:
						combined = combined.merge(world_box)
		for ch in cur.get_children():
			stack.append([ch, acc_xf])
	return combined
