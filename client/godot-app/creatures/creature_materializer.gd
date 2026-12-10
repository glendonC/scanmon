class_name CreatureMaterializer
extends Node3D
## Multi-Stage 3D Creature Materializer - "How a Creature Takes Shape" (Godot 4.7.2 Mobile / Metal 4).
##
## Attaches non-destructively to any live Pipeline 3B `CreatureRigDriver` in Studio Inspection
## OR sunlit NYC Play, projecting a crisp Spider-Man 2 / Destiny 2 Floor Projection Reticle
## with 48 pre-allocated rising micro-spark diamonds (single MultiMeshInstance3D, zero runtime
## allocations) and sweeping `res://shaders/creature_holo_lattice.gdshader` over Body, Eyes &
## modular socket parts through 4 distinct theatrical stages:
##   - Stage 0 (0.00–0.35s): Floor reticle snaps open (BACK_OUT overshoot), sparks rise.
##   - Stage 1 (0.20–1.05s): 3D point-cloud lattice condenses upward (`u_build_progress: 0 -> 1`).
##   - Stage 2 (0.95–1.60s): Real PBR body solidifies cleanly (`u_solid_progress: 0 -> 1`) with
##                           upward Harmonic Energy Pulse (`u_pulse_y`) & expanding 1px scan ring.
##   - Stage 3 (1.55–2.10s): Triggers `rig_driver.trigger_squash_impulse(0.84)` elastic
##                           "First-Breath" squash & stretch, retracts VFX, and clears
##                           `material_overlay = null` so normal PBR shading is untouched.

const LATTICE_SHADER_PATH: String = "res://shaders/creature_holo_lattice.gdshader"

const SPARK_COUNT: int = 48
const DEFAULT_DURATION_S: float = 2.1

# Reference timeline anchors (seconds within 2.1s canonical duration)
const STAGE0_END_S: float = 0.35
const STAGE1_START_S: float = 0.20
const STAGE1_END_S: float = 1.05
const STAGE2_START_S: float = 0.95
const STAGE2_END_S: float = 1.60
const STAGE3_START_S: float = 1.55

signal materialization_started(rig_driver: Node3D)
signal stage_changed(stage_index: int, stage_name: String)
signal materialization_completed(rig_driver: Node3D)

var _vfx_built: bool = false
var _lattice_shader: Shader = null
var _lattice_mat: ShaderMaterial = null

# Target rig & tracked MeshInstance3D references (non-destructive material_overlay)
var _target_rig: Node3D = null
var _tracked_meshes: Array[MeshInstance3D] = []
var _creature_height_m: float = 1.2

# Playback state
var _playing: bool = false
var _elapsed_s: float = 0.0
var _duration_s: float = DEFAULT_DURATION_S
var _progress_01: float = 0.0
var _current_stage: int = -1
var _first_breath_fired: bool = false
var _accent_color: Color = Color("#DE7A56")
var _secondary_color: Color = Color("#5CD8FF")

# Floor Projection Reticle nodes (pre-allocated once, zero runtime allocations!)
var _reticle_root: Node3D = null
var _outer_ring_mi: MeshInstance3D = null
var _inner_ring_mi: MeshInstance3D = null
var _diamond_mi: MeshInstance3D = null
var _floor_glow_mi: MeshInstance3D = null
var _scan_ring_mi: MeshInstance3D = null

var _outer_ring_mat: StandardMaterial3D = null
var _inner_ring_mat: StandardMaterial3D = null
var _diamond_mat: StandardMaterial3D = null
var _floor_glow_mat: ShaderMaterial = null
var _scan_ring_mat: StandardMaterial3D = null

# 48 pooled rising micro-spark diamonds (single draw call via MultiMeshInstance3D)
var _spark_mmi: MultiMeshInstance3D = null
var _spark_mm: MultiMesh = null
var _spark_mat: StandardMaterial3D = null
var _spark_seeds: Array[Dictionary] = []


func _ready() -> void:
	_ensure_vfx_built()
	_set_vfx_visible(false)


func _exit_tree() -> void:
	_clear_tracked_overlays()


func _process(delta: float) -> void:
	if not _playing:
		return
	if _target_rig == null or not is_instance_valid(_target_rig):
		stop_and_cleanup()
		return

	_elapsed_s += delta
	var norm_p: float = clampf(_elapsed_s / maxf(_duration_s, 0.1), 0.0, 1.0)
	_evaluate_at_progress(norm_p, false)

	if norm_p >= 1.0:
		var finished_rig := _target_rig
		_playing = false
		_clear_tracked_overlays()
		_set_vfx_visible(false)
		materialization_completed.emit(finished_rig)


# -----------------------------------------------------------------------------
# Public API
# -----------------------------------------------------------------------------

func play_materialization(
	rig_driver: Node3D,
	accent_color: Color = Color("#DE7A56"),
	secondary_color: Color = Color("#5CD8FF"),
	duration_s: float = DEFAULT_DURATION_S
) -> void:
	if rig_driver == null or not is_instance_valid(rig_driver):
		return
	_ensure_vfx_built()
	_clear_tracked_overlays()

	_target_rig = rig_driver
	_accent_color = accent_color
	_secondary_color = secondary_color
	_duration_s = maxf(duration_s, 0.25)
	_elapsed_s = 0.0
	_progress_01 = 0.0
	_current_stage = -1
	_first_breath_fired = false
	_playing = true

	_bind_rig_meshes(rig_driver)
	_configure_palette_colors()
	if _lattice_mat != null:
		_lattice_mat.set_shader_parameter("u_time_override", -1.0)

	_set_vfx_visible(true)
	_evaluate_at_progress(0.0, false)
	materialization_started.emit(rig_driver)


func set_preview_progress(
	rig_driver: Node3D,
	progress_01: float,
	accent_color: Color = Color("#DE7A56"),
	secondary_color: Color = Color("#5CD8FF")
) -> void:
	## Deterministic non-realtime preview evaluator for Metal 4 screenshot capture
	## (e.g. `progress_01 = 0.55` captures half solid PBR / half 3D point-cloud lattice
	## with rotating Floor Projection Reticle, rising micro-sparks & glowing scanline!).
	if rig_driver == null or not is_instance_valid(rig_driver):
		return
	_ensure_vfx_built()

	var rebind_needed: bool = (_target_rig != rig_driver) or _tracked_meshes.is_empty()
	if rebind_needed:
		_clear_tracked_overlays()
		_target_rig = rig_driver
		_bind_rig_meshes(rig_driver)

	_accent_color = accent_color
	_secondary_color = secondary_color
	_duration_s = DEFAULT_DURATION_S
	_playing = false
	_first_breath_fired = false

	var p: float = clampf(progress_01, 0.0, 1.0)
	_elapsed_s = p * _duration_s
	_configure_palette_colors()
	if _lattice_mat != null:
		_lattice_mat.set_shader_parameter("u_time_override", p * DEFAULT_DURATION_S)

	if p >= 0.999:
		_evaluate_at_progress(1.0, true)
		_clear_tracked_overlays()
		_set_vfx_visible(false)
	else:
		_reapply_tracked_overlays()
		_set_vfx_visible(true)
		_evaluate_at_progress(p, true)


func stop_and_cleanup() -> void:
	_playing = false
	_progress_01 = 0.0
	_current_stage = -1
	_first_breath_fired = false
	_clear_tracked_overlays()
	_set_vfx_visible(false)
	_target_rig = null


func is_playing() -> bool:
	return _playing


func get_progress() -> float:
	return _progress_01


func get_current_stage() -> int:
	return _current_stage


func get_lattice_material() -> ShaderMaterial:
	_ensure_vfx_built()
	return _lattice_mat


func get_spark_count() -> int:
	return SPARK_COUNT


func get_tracked_mesh_count() -> int:
	return _tracked_meshes.size()


# -----------------------------------------------------------------------------
# Timeline Evaluation (4 Theatrical Stages)
# -----------------------------------------------------------------------------

func _evaluate_at_progress(progress_01: float, is_preview: bool) -> void:
	_progress_01 = clampf(progress_01, 0.0, 1.0)
	var t_ref: float = _progress_01 * DEFAULT_DURATION_S

	# Keep aligned cleanly with live creature root (whether child or sibling!)
	_sync_anchor_transform()

	# Determine discrete stage & emit transitions
	var next_stage: int = 0
	var next_stage_name: String = "RETICLE_LOCK"
	if t_ref >= STAGE3_START_S:
		next_stage = 3
		next_stage_name = "FIRST_BREATH"
	elif t_ref >= STAGE2_START_S:
		next_stage = 2
		next_stage_name = "HARMONIC_SOLIDIFY"
	elif t_ref >= STAGE1_START_S:
		next_stage = 1
		next_stage_name = "LATTICE_CONDENSE"

	if next_stage != _current_stage:
		_current_stage = next_stage
		if not is_preview:
			stage_changed.emit(_current_stage, next_stage_name)

	# Stage 0 (0.00–0.35s): Floor reticle snaps open with BACK_OUT overshoot
	var open_t: float = clampf(t_ref / STAGE0_END_S, 0.0, 1.0)
	var close_t: float = clampf((t_ref - STAGE3_START_S) / (DEFAULT_DURATION_S - STAGE3_START_S), 0.0, 1.0)
	var reticle_scale_in: float = _ease_out_back(open_t)
	var reticle_fade_out: float = 1.0 - _ease_in_cubic(close_t)
	var reticle_scale: float = maxf(0.001, reticle_scale_in * lerpf(1.0, 0.72, close_t))
	var reticle_alpha: float = clampf(smoothstep(0.0, 0.12, open_t) * reticle_fade_out, 0.0, 1.0)

	# Stage 1 (0.20–1.05s): Vertical lattice build sweep u_build_progress: 0 -> 1
	var build_raw: float = clampf((t_ref - STAGE1_START_S) / (STAGE1_END_S - STAGE1_START_S), 0.0, 1.0)
	var u_build: float = _ease_in_out_sine(build_raw)

	# Stage 2 (0.95–1.60s): Solidification sweep u_solid_progress: 0 -> 1 + upward Harmonic Pulse
	# Tuned so at progress_01 = 0.55 (t_ref = 1.155s), u_solid ~= 0.50 -> exact half-solid / half-lattice!
	var solid_raw: float = clampf((t_ref - STAGE2_START_S) / (STAGE2_END_S - STAGE2_START_S), 0.0, 1.0)
	var u_solid: float = 1.0 - pow(1.0 - solid_raw, 1.85) if solid_raw > 0.0 else 0.0
	var pulse_y: float = lerpf(-0.25, 1.38, u_solid) if solid_raw > 0.0 else -0.35
	var pulse_env: float = sin(solid_raw * PI) if (solid_raw > 0.0 and solid_raw < 1.0) else 0.0
	var u_pulse_str: float = pulse_env * 1.18

	# Stage 3 (1.55–2.10s): Elastic "First-Breath" squash & stretch impulse on rig_driver!
	if not is_preview and not _first_breath_fired and t_ref >= STAGE3_START_S:
		_first_breath_fired = true
		if _target_rig != null and is_instance_valid(_target_rig) and _target_rig.has_method("trigger_squash_impulse"):
			_target_rig.call("trigger_squash_impulse", 0.84)

	# Update creature lattice ShaderMaterial uniforms
	if _lattice_mat != null:
		var origin_w: Vector3 = _get_rig_world_origin()
		_lattice_mat.set_shader_parameter("u_origin_pos", origin_w)
		_lattice_mat.set_shader_parameter("u_height_m", _creature_height_m)
		_lattice_mat.set_shader_parameter("u_build_progress", u_build)
		_lattice_mat.set_shader_parameter("u_solid_progress", u_solid)
		_lattice_mat.set_shader_parameter("u_pulse_y", pulse_y)
		_lattice_mat.set_shader_parameter("u_pulse_strength", u_pulse_str)

	# Animate Floor Projection Reticle
	if _reticle_root != null:
		_reticle_root.scale = Vector3(reticle_scale, 1.0, reticle_scale)
		if _outer_ring_mi != null:
			_outer_ring_mi.rotation.y = t_ref * 0.58
		if _inner_ring_mi != null:
			_inner_ring_mi.rotation.y = -t_ref * 0.94
		if _diamond_mi != null:
			_diamond_mi.rotation.y = t_ref * 0.28 + PI * 0.25

	if _outer_ring_mat != null:
		var oc: Color = _accent_color.lerp(Color.WHITE, 0.36)
		_outer_ring_mat.albedo_color = Color(oc.r, oc.g, oc.b, 0.92 * reticle_alpha)
	if _inner_ring_mat != null:
		var ic: Color = _secondary_color.lerp(Color.WHITE, 0.32)
		_inner_ring_mat.albedo_color = Color(ic.r, ic.g, ic.b, 0.96 * reticle_alpha)
	if _diamond_mat != null:
		var dc: Color = Color.WHITE.lerp(_secondary_color, 0.25)
		_diamond_mat.albedo_color = Color(dc.r, dc.g, dc.b, 0.88 * reticle_alpha)
	if _floor_glow_mat != null:
		_floor_glow_mat.set_shader_parameter("u_alpha", reticle_alpha * 0.68)
		_floor_glow_mat.set_shader_parameter("u_pulse", 0.5 + 0.5 * sin(t_ref * 5.2))

	# Expanding 1px ground scan ring during Stage 2
	if _scan_ring_mi != null and _scan_ring_mat != null:
		var ring_active: bool = solid_raw > 0.005 and solid_raw < 0.995
		_scan_ring_mi.visible = ring_active
		if ring_active:
			var ring_ease: float = 1.0 - pow(1.0 - solid_raw, 2.2)
			var ring_r: float = lerpf(0.32, 1.52, ring_ease)
			_scan_ring_mi.scale = Vector3(ring_r, 1.0, ring_r)
			var ring_a: float = sin(solid_raw * PI) * 0.94
			var rc: Color = _secondary_color.lightened(0.35)
			_scan_ring_mat.albedo_color = Color(rc.r, rc.g, rc.b, ring_a)

	# Step all 48 pooled rising micro-spark diamonds deterministically (zero allocations!)
	_update_pooled_sparks(t_ref, reticle_alpha, u_build, u_solid)


func _update_pooled_sparks(t_ref: float, env_alpha: float, u_build: float, u_solid: float) -> void:
	if _spark_mm == null or _spark_seeds.is_empty():
		return
	var h_m: float = maxf(_creature_height_m, 0.65)
	var base_rad: float = clampf(h_m * 0.44, 0.36, 0.68)
	var active_band_y: float = lerpf(0.05, h_m, u_build) if u_solid <= 0.01 else lerpf(0.08, h_m, u_solid)

	for i in range(SPARK_COUNT):
		var sd: Dictionary = _spark_seeds[i]
		var spd: float = float(sd["speed"])
		var phase: float = float(sd["phase"])
		var cycle: float = fmod(t_ref * spd + phase, 1.0)
		var life_env: float = sin(cycle * PI) * env_alpha
		if life_env <= 0.01:
			_spark_mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0.0, -10.0, 0.0)))
			_spark_mm.set_instance_color(i, Color(1.0, 1.0, 1.0, 0.0))
			continue

		var angle: float = float(sd["angle"]) + t_ref * float(sd["orbit_vel"]) + cycle * 1.15
		var rad_j: float = base_rad * float(sd["rad_mult"]) * (1.0 - cycle * 0.16)
		var y_pos: float = cycle * (h_m * 1.24) + 0.03

		# Gently pull nearby sparks toward the active laser scanline seam without clipping inside face
		var seam_pull: float = exp(-pow((y_pos - active_band_y) / 0.20, 2.0))
		rad_j *= lerpf(1.0, 0.90, seam_pull * 0.35)

		var pos := Vector3(cos(angle) * rad_j, y_pos, sin(angle) * rad_j)
		var sz: float = float(sd["size"]) * (0.65 + 0.45 * life_env + seam_pull * 0.28)
		var rot_y: float = angle + t_ref * 2.4
		var b := Basis(Vector3.UP, rot_y).scaled(Vector3(sz * 0.62, sz * 1.28, sz * 0.62))
		_spark_mm.set_instance_transform(i, Transform3D(b, pos))

		var col: Color = _accent_color.lerp(_secondary_color, float(sd["col_mix"]))
		col = col.lerp(Color.WHITE, 0.30 + seam_pull * 0.45)
		col.a = clampf(life_env * 0.92, 0.0, 0.96)
		_spark_mm.set_instance_color(i, col)


# -----------------------------------------------------------------------------
# Rig Binding & Non-Destructive Overlay Management
# -----------------------------------------------------------------------------

func _bind_rig_meshes(rig_driver: Node3D) -> void:
	_tracked_meshes.clear()
	_creature_height_m = 1.2

	if rig_driver.has_method("get_capsule_spec"):
		var cap_var: Variant = rig_driver.call("get_capsule_spec")
		if typeof(cap_var) == TYPE_DICTIONARY:
			var cap_dict: Dictionary = cap_var
			if cap_dict.has("height_m"):
				_creature_height_m = clampf(float(cap_dict["height_m"]) * 1.12, 0.65, 2.4)

	var seen: Dictionary = {}
	_collect_meshes_recursive(rig_driver, seen)

	# Explicitly include rig_driver.body_mesh and eyes_mesh if present
	if "body_mesh" in rig_driver:
		var bm: Variant = rig_driver.get("body_mesh")
		if bm is MeshInstance3D and not seen.has(bm.get_instance_id()):
			seen[bm.get_instance_id()] = true
			_tracked_meshes.append(bm as MeshInstance3D)
	if "eyes_mesh" in rig_driver:
		var em: Variant = rig_driver.get("eyes_mesh")
		if em is MeshInstance3D and not seen.has(em.get_instance_id()):
			seen[em.get_instance_id()] = true
			_tracked_meshes.append(em as MeshInstance3D)

	_reapply_tracked_overlays()


func _collect_meshes_recursive(node: Node, seen: Dictionary) -> void:
	if node == self:
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var iid: int = mi.get_instance_id()
		if not seen.has(iid):
			seen[iid] = true
			_tracked_meshes.append(mi)
	for child in node.get_children():
		_collect_meshes_recursive(child, seen)


func _reapply_tracked_overlays() -> void:
	if _lattice_mat == null:
		return
	for mi in _tracked_meshes:
		if is_instance_valid(mi):
			mi.material_overlay = _lattice_mat


func _clear_tracked_overlays() -> void:
	for mi in _tracked_meshes:
		if is_instance_valid(mi) and mi.material_overlay == _lattice_mat:
			mi.material_overlay = null
	_tracked_meshes.clear()


func _sync_anchor_transform() -> void:
	if _target_rig == null or not is_instance_valid(_target_rig):
		return
	if get_parent() == _target_rig:
		position = Vector3.ZERO
	elif is_inside_tree() and _target_rig.is_inside_tree():
		global_position = _target_rig.global_position
	else:
		position = _target_rig.position


func _get_rig_world_origin() -> Vector3:
	if _target_rig == null or not is_instance_valid(_target_rig):
		return global_position if is_inside_tree() else position
	if _target_rig.is_inside_tree():
		return _target_rig.global_position
	return _target_rig.position


func _configure_palette_colors() -> void:
	if _lattice_mat != null:
		_lattice_mat.set_shader_parameter("u_primary_color", _accent_color)
		_lattice_mat.set_shader_parameter("u_secondary_color", _secondary_color)
	if _floor_glow_mat != null:
		_floor_glow_mat.set_shader_parameter("u_primary", Vector3(_accent_color.r, _accent_color.g, _accent_color.b))
		_floor_glow_mat.set_shader_parameter("u_secondary", Vector3(_secondary_color.r, _secondary_color.g, _secondary_color.b))


func _set_vfx_visible(vis: bool) -> void:
	if _reticle_root != null:
		_reticle_root.visible = vis
	if _spark_mmi != null:
		_spark_mmi.visible = vis
	if _scan_ring_mi != null and not vis:
		_scan_ring_mi.visible = false


# -----------------------------------------------------------------------------
# Pre-Allocated Lightweight 3D Geometry Builders (Zero Runtime Allocations)
# -----------------------------------------------------------------------------

func _ensure_vfx_built() -> void:
	if _vfx_built:
		return
	_vfx_built = true

	if ResourceLoader.exists(LATTICE_SHADER_PATH):
		_lattice_shader = ResourceLoader.load(LATTICE_SHADER_PATH) as Shader
	if _lattice_shader != null:
		_lattice_mat = ShaderMaterial.new()
		_lattice_mat.shader = _lattice_shader

	_reticle_root = Node3D.new()
	_reticle_root.name = "FloorProjectionReticle"
	_reticle_root.position = Vector3(0.0, 0.008, 0.0)
	add_child(_reticle_root)

	# 1. Soft radial floor projection disc (Spider-Man 2 / Destiny 2 projector halo)
	_floor_glow_mi = MeshInstance3D.new()
	_floor_glow_mi.name = "ReticleFloorHalo"
	var halo_quad := QuadMesh.new()
	halo_quad.size = Vector2(1.65, 1.65)
	_floor_glow_mi.mesh = halo_quad
	_floor_glow_mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_floor_glow_mi.position = Vector3(0.0, 0.001, 0.0)
	var sh_halo := Shader.new()
	sh_halo.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
uniform vec3 u_primary = vec3(0.87, 0.48, 0.34);
uniform vec3 u_secondary = vec3(0.36, 0.85, 1.0);
uniform float u_alpha = 0.5;
uniform float u_pulse = 0.5;
void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float core = exp(-r * r * 5.2) * 0.42;
	float ring1 = smoothstep(0.032, 0.0, abs(r - 0.56)) * 0.48;
	float ring2 = smoothstep(0.024, 0.0, abs(r - 0.86)) * 0.36;
	float grid = smoothstep(0.95, 0.99, max(abs(sin(p.x * 18.85)), abs(sin(p.y * 18.85)))) * smoothstep(0.92, 0.25, r) * 0.22;
	float m = clamp(core + ring1 + ring2 + grid, 0.0, 1.0) * (1.0 - smoothstep(0.88, 1.0, r));
	ALBEDO = mix(u_primary, u_secondary, clamp(r * 0.8 + u_pulse * 0.18, 0.0, 1.0)) * 1.35;
	ALPHA = m * u_alpha;
}
"""
	_floor_glow_mat = ShaderMaterial.new()
	_floor_glow_mat.shader = sh_halo
	_floor_glow_mi.material_override = _floor_glow_mat
	_reticle_root.add_child(_floor_glow_mi)

	# 2. Outer Rotating Hairline Ring + 12 Degree Ticks + 4 Cardinal Brackets
	_outer_ring_mi = MeshInstance3D.new()
	_outer_ring_mi.name = "OuterReticleRing"
	_outer_ring_mi.mesh = _build_outer_reticle_mesh(0.68, 0.704, 64)
	_outer_ring_mat = _make_unshaded_line_mat(Color(0.95, 0.62, 0.44, 0.86))
	_outer_ring_mi.material_override = _outer_ring_mat
	_outer_ring_mi.position = Vector3(0.0, 0.005, 0.0)
	_reticle_root.add_child(_outer_ring_mi)

	# 3. Inner Counter-Rotating Segmented Ring
	_inner_ring_mi = MeshInstance3D.new()
	_inner_ring_mi.name = "InnerReticleRing"
	_inner_ring_mi.mesh = _build_segmented_ring_mesh(0.45, 0.476, 6, 8)
	_inner_ring_mat = _make_unshaded_line_mat(Color(0.45, 0.90, 1.0, 0.92))
	_inner_ring_mi.material_override = _inner_ring_mat
	_inner_ring_mi.position = Vector3(0.0, 0.007, 0.0)
	_reticle_root.add_child(_inner_ring_mi)

	# 4. Diamond Anchor Quad Wireframe
	_diamond_mi = MeshInstance3D.new()
	_diamond_mi.name = "DiamondAnchorQuad"
	_diamond_mi.mesh = _build_diamond_frame_mesh(0.32, 0.018)
	_diamond_mat = _make_unshaded_line_mat(Color(0.92, 0.97, 1.0, 0.78))
	_diamond_mi.material_override = _diamond_mat
	_diamond_mi.position = Vector3(0.0, 0.009, 0.0)
	_reticle_root.add_child(_diamond_mi)

	# 5. Expanding 1px Ground Scan Ring (Stage 2 Harmonic Pulse expansion)
	_scan_ring_mi = MeshInstance3D.new()
	_scan_ring_mi.name = "GroundScanRing"
	_scan_ring_mi.mesh = _build_annulus_mesh(0.975, 1.0, 64)
	_scan_ring_mat = _make_unshaded_line_mat(Color(0.55, 0.94, 1.0, 0.92))
	_scan_ring_mi.material_override = _scan_ring_mat
	_scan_ring_mi.position = Vector3(0.0, 0.014, 0.0)
	_scan_ring_mi.visible = false
	add_child(_scan_ring_mi)

	# 6. 48 Pooled Rising Micro-Spark Diamonds (MultiMeshInstance3D - 1 draw call, zero allocs!)
	_spark_mm = MultiMesh.new()
	_spark_mm.transform_format = MultiMesh.TRANSFORM_3D
	_spark_mm.use_colors = true
	_spark_mm.mesh = _build_octahedron_spark_mesh()
	_spark_mm.instance_count = SPARK_COUNT

	_spark_mat = StandardMaterial3D.new()
	_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_mat.vertex_color_use_as_albedo = true
	_spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spark_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_spark_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_spark_mmi = MultiMeshInstance3D.new()
	_spark_mmi.name = "SparkMultiMesh"
	_spark_mmi.multimesh = _spark_mm
	_spark_mmi.material_override = _spark_mat
	add_child(_spark_mmi)

	# Deterministic golden-angle seed table so previews are 100% reproducible & balanced
	_spark_seeds.clear()
	for i in range(SPARK_COUNT):
		var fi: float = float(i)
		var h1: float = fmod(sin(fi * 12.9898 + 78.233) * 43758.5453, 1.0)
		h1 = absf(h1)
		var h2: float = absf(fmod(sin(fi * 93.989 + 17.42) * 28413.17, 1.0))
		var h3: float = absf(fmod(sin(fi * 45.164 + 61.81) * 19374.63, 1.0))
		_spark_seeds.append({
			"angle": fi * 2.39996323, # Golden angle distribution around circle
			"rad_mult": lerpf(0.98, 1.68, h1),
			"speed": lerpf(0.42, 0.92, h2),
			"phase": fmod(fi / float(SPARK_COUNT) + h3 * 0.25, 1.0),
			"orbit_vel": lerpf(-0.95, 0.95, h3),
			"size": lerpf(0.009, 0.019, h1 * 0.6 + h2 * 0.4),
			"col_mix": h2,
		})


static func _make_unshaded_line_mat(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


static func _emit_flat_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_normal(Vector3.UP)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)


static func _build_annulus_mesh(r_in: float, r_out: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p0 := Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
		var p1 := Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
		var p2 := Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out)
		var p3 := Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
		_emit_flat_quad(st, p0, p1, p2, p3)
	return st.commit()


static func _build_outer_reticle_mesh(r_in: float, r_out: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Continuous crisp hairline ring
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		_emit_flat_quad(
			st,
			Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in),
			Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in),
			Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out),
			Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
		)

	# 12 precision astrolabe graduation ticks
	for t_i in range(12):
		var a: float = float(t_i) * (TAU / 12.0)
		var major: bool = (t_i % 3 == 0)
		var r0: float = r_in - (0.065 if major else 0.032)
		var r1: float = r_out + (0.055 if major else 0.025)
		var hw: float = 0.011 if major else 0.006
		var dir := Vector3(cos(a), 0.0, sin(a))
		var perp := Vector3(-sin(a), 0.0, cos(a)) * hw
		_emit_flat_quad(st, dir * r0 - perp, dir * r1 - perp, dir * r1 + perp, dir * r0 + perp)

	# 4 outer tactical arc brackets
	var br_in: float = r_out + 0.075
	var br_out: float = br_in + 0.020
	for q in range(4):
		var center_a: float = float(q) * (PI * 0.5) + PI * 0.25
		var span: float = 0.34
		var sub_n: int = 8
		for s in range(sub_n):
			var a0: float = center_a - span * 0.5 + (float(s) / float(sub_n)) * span
			var a1: float = center_a - span * 0.5 + (float(s + 1) / float(sub_n)) * span
			_emit_flat_quad(
				st,
				Vector3(cos(a0) * br_in, 0.0, sin(a0) * br_in),
				Vector3(cos(a1) * br_in, 0.0, sin(a1) * br_in),
				Vector3(cos(a1) * br_out, 0.0, sin(a1) * br_out),
				Vector3(cos(a0) * br_out, 0.0, sin(a0) * br_out)
			)

	return st.commit()


static func _build_segmented_ring_mesh(r_in: float, r_out: float, arc_count: int, sub_segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step_a: float = TAU / float(arc_count)
	var fill_span: float = step_a * 0.64
	for k in range(arc_count):
		var start_a: float = float(k) * step_a
		for s in range(sub_segs):
			var a0: float = start_a + (float(s) / float(sub_segs)) * fill_span
			var a1: float = start_a + (float(s + 1) / float(sub_segs)) * fill_span
			_emit_flat_quad(
				st,
				Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in),
				Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in),
				Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out),
				Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
			)
	return st.commit()


static func _build_diamond_frame_mesh(radius: float, thickness: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners: Array[Vector3] = [
		Vector3(0.0, 0.0, -radius),
		Vector3(radius, 0.0, 0.0),
		Vector3(0.0, 0.0, radius),
		Vector3(-radius, 0.0, 0.0),
	]
	var inner_r: float = maxf(0.05, radius - thickness * 1.414)
	var inner: Array[Vector3] = [
		Vector3(0.0, 0.0, -inner_r),
		Vector3(inner_r, 0.0, 0.0),
		Vector3(0.0, 0.0, inner_r),
		Vector3(-inner_r, 0.0, 0.0),
	]
	for i in range(4):
		var ni: int = (i + 1) % 4
		_emit_flat_quad(st, inner[i], inner[ni], corners[ni], corners[i])
	return st.commit()


static func _build_octahedron_spark_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.0, 1.0, 0.0)
	var bot := Vector3(0.0, -1.0, 0.0)
	var ring: Array[Vector3] = [
		Vector3(0.72, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.72),
		Vector3(-0.72, 0.0, 0.0),
		Vector3(0.0, 0.0, -0.72),
	]
	for i in range(4):
		var a := ring[i]
		var b := ring[(i + 1) % 4]
		var n_top := (b - top).cross(a - top).normalized()
		st.set_normal(n_top)
		st.add_vertex(top)
		st.add_vertex(a)
		st.add_vertex(b)
		var n_bot := (a - bot).cross(b - bot).normalized()
		st.set_normal(n_bot)
		st.add_vertex(bot)
		st.add_vertex(b)
		st.add_vertex(a)
	return st.commit()


static func _ease_out_back(x: float) -> float:
	var c1: float = 1.70158
	var c3: float = c1 + 1.0
	var t: float = clampf(x, 0.0, 1.0)
	return 1.0 + c3 * pow(t - 1.0, 3.0) + c1 * pow(t - 1.0, 2.0)


static func _ease_in_cubic(x: float) -> float:
	var t: float = clampf(x, 0.0, 1.0)
	return t * t * t


static func _ease_in_out_sine(x: float) -> float:
	var t: float = clampf(x, 0.0, 1.0)
	return -(cos(PI * t) - 1.0) * 0.5
