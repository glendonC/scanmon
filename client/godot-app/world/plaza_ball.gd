class_name PlazaBall
extends Node3D
## Plaza Ball: one big ball and two goals on the city Battle Court. Not combat: everyone just kicks it.
##
## The ball is NOT a physics body. It is a small fixed-step simulation (position, velocity, drag,
## bounce off the ground and off the court ring), so every client computes the same path from the
## same kick and only kicks travel over the network. Simulation positions are relative to the pitch
## centre, which keeps the gateway free of map data.
##
## Geometry is pure `ArrayMesh` (0 raw Godot primitives) and the node has no always-on `_process`:
## the owner calls `step_ball(delta)` from its physics step.

signal ball_kicked(rel_pos: Vector3, vel: Vector3, strength_01: float)
signal goal_entered(side: String)
signal wall_bounced(world_pos: Vector3, speed_mps: float)

const STEP_S: float = 1.0 / 60.0
const MAX_STEPS_PER_CALL: int = 8
const MAX_CATCH_UP_S: float = 8.0

const BALL_RADIUS_M: float = 0.6
const GRAVITY: float = 15.0
const GROUND_RESTITUTION: float = 0.58
const GROUND_STOP_SPEED: float = 1.1
const ROLL_DECEL: float = 3.0
const ROLL_DRAG: float = 0.6
const AIR_DRAG: float = 0.10
const WALL_RESTITUTION: float = 0.72
const OBSTACLE_RESTITUTION: float = 0.6
const MAX_OBSTACLES: int = 12
const MAX_SPEED: float = 24.0

const GOAL_HALF_WIDTH_M: float = 2.4
const GOAL_HEIGHT_M: float = 2.7
const GOAL_DEPTH_M: float = 1.7
const GOAL_POST_M: float = 0.16
const SIDE_WEST: String = "west"
const SIDE_EAST: String = "east"

const KICK_REACH_M: float = 0.55
const KICK_COOLDOWN_S: float = 0.13
const BODY_HEIGHT_M: float = 1.8
const BODY_RESTITUTION: float = 0.1
const DASH_LIFT: float = 5.2
const DASH_BOOST: float = 5.0

const BURST_COUNT: int = 40
const BURST_DURATION_S: float = 1.5
const GOAL_FLASH_S: float = 1.2
const POP_IN_S: float = 0.25
const VISUAL_CATCH_RATE: float = 16.0
const VISUAL_SNAP_DIST_M: float = 7.0

const BALL_COLOR_A: Color = Color("#F2EADB")
const BALL_COLOR_B: Color = Color("#E8873A")
const BALL_COLOR_CAP: Color = Color("#2C3440")
const FRAME_COLOR: Color = Color("#EFE9DC")
const FRAME_GLOW: Color = Color("#F5B841")
const BURST_COLORS: Array[Color] = [
	Color("#F5B841"), Color("#F2EADB"), Color("#46C8E8"), Color("#E8603A"), Color("#7BD88F"),
]

var pitch_center: Vector3 = Vector3(17.5, 0.05, 9.5)
var pitch_radius_m: float = 9.5

## Sequence number of the kick the current path started from (set by the owner or the network).
var seq: int = 0

var _rel_pos: Vector3 = Vector3(0.0, BALL_RADIUS_M, 0.0)
var _vel: Vector3 = Vector3.ZERO
var _in_goal_side: String = ""
var _suspended: bool = false
var _accum: float = 0.0
var _kick_cooldown: float = 0.0
var _replaying: bool = false
var _obstacles: Array[Dictionary] = []

var _reset_timer: float = -1.0
var _reset_seq: int = -1
var _pop_t: float = 0.0
var _visual_offset: Vector3 = Vector3.ZERO
var _roll_basis: Basis = Basis.IDENTITY

var _ball_mi: MeshInstance3D = null
var _goal_roots: Dictionary = {}       # side -> Node3D
var _goal_frame_mats: Dictionary = {}  # side -> StandardMaterial3D
var _goal_flash: Dictionary = {SIDE_WEST: 0.0, SIDE_EAST: 0.0}
var _burst_mmi: MultiMeshInstance3D = null
var _burst_t: float = -1.0
var _burst_origin: Vector3 = Vector3.ZERO
var _burst_dir: Vector3 = Vector3.RIGHT


func _ready() -> void:
	_ensure_built()
	_sync_visuals(0.0)


# =============================================================================
# Pitch and lifecycle
# =============================================================================

func configure_pitch(center: Vector3, radius_m: float) -> void:
	## Moves the pitch. The ball returns to the centre spot when the pitch itself moved.
	_ensure_built()
	var moved: bool = center.distance_to(pitch_center) > 0.01 or absf(radius_m - pitch_radius_m) > 0.01
	pitch_center = center
	pitch_radius_m = maxf(6.0, radius_m)
	for side in _goal_roots.keys():
		var root := _goal_roots[side] as Node3D
		var sx: float = -1.0 if side == SIDE_WEST else 1.0
		root.position = Vector3(pitch_center.x + sx * pitch_radius_m, pitch_center.y, pitch_center.z)
		root.rotation.y = 0.0 if sx > 0.0 else PI
	if moved:
		place_at_centre()
	_sync_visuals(0.0)


func set_obstacles(world_circles: Array) -> void:
	## Street props standing on the pitch (a lamp post, a planter). The ball bounces off them. Each entry:
	## {"id": String, "pos": Vector3 (world), "radius_m": float, "height_m": float}. Sorted by id so every
	## client checks them in the same order.
	var sorted: Array = world_circles.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.get("id", "")) < String(b.get("id", "")))
	_obstacles.clear()
	for item in sorted:
		if _obstacles.size() >= MAX_OBSTACLES:
			break
		var wp: Vector3 = item.get("pos", Vector3.ZERO) as Vector3
		_obstacles.append({
			"xz": Vector2(snappedf(wp.x - pitch_center.x, 0.001), snappedf(wp.z - pitch_center.z, 0.001)),
			"r": maxf(0.05, float(item.get("radius_m", 0.4))),
			"h": maxf(0.1, float(item.get("height_m", 1.0))),
		})


func get_obstacle_count() -> int:
	return _obstacles.size()


func set_suspended(suspended: bool) -> void:
	## Hides the ball and the goals and freezes the simulation (a duel owns the court, or a raid is on).
	if suspended == _suspended:
		return
	_suspended = suspended
	_ensure_built()
	_ball_mi.visible = not suspended
	for side in _goal_roots.keys():
		(_goal_roots[side] as Node3D).visible = not suspended
	if suspended and _burst_mmi != null:
		_burst_mmi.visible = false
		_burst_t = -1.0


func is_suspended() -> bool:
	return _suspended


func place_at_centre() -> void:
	_rel_pos = Vector3(0.0, BALL_RADIUS_M, 0.0)
	_vel = Vector3.ZERO
	_in_goal_side = ""
	_reset_timer = -1.0
	_reset_seq = -1
	_visual_offset = Vector3.ZERO
	_pop_t = POP_IN_S


func schedule_centre_reset(new_seq: int, delay_s: float) -> void:
	## After a goal: the ball rests in the net for `delay_s`, then pops back onto the centre spot.
	_reset_seq = new_seq
	_reset_timer = maxf(0.0, delay_s)


# =============================================================================
# State access
# =============================================================================

func get_rel_pos() -> Vector3:
	return _rel_pos


func get_velocity() -> Vector3:
	return _vel


func get_world_pos() -> Vector3:
	return pitch_center + _rel_pos


func get_in_goal_side() -> String:
	return _in_goal_side


func is_in_goal() -> bool:
	return not _in_goal_side.is_empty()


func is_moving() -> bool:
	return _vel.length_squared() > 0.0004 or _rel_pos.y > BALL_RADIUS_M + 0.001


func get_goal_mouth_world_pos(side: String) -> Vector3:
	var sx: float = -1.0 if side == SIDE_WEST else 1.0
	return pitch_center + Vector3(sx * pitch_radius_m, GOAL_HEIGHT_M * 0.5, 0.0)


func count_raw_primitives() -> int:
	return _count_raw(self)


# =============================================================================
# Kicks and network state
# =============================================================================

func try_body_contact(body_world_pos: Vector3, body_vel: Vector3, dashing: bool, reach_m: float = KICK_REACH_M) -> bool:
	## A local body (the player's trainer or creature) touches the ball. Returns true when the touch
	## changed the ball's path; `ball_kicked` then carries the new state to send to the room.
	if _suspended or is_in_goal() or _reset_timer >= 0.0 or _kick_cooldown > 0.0:
		return false
	var feet_y: float = body_world_pos.y - pitch_center.y
	if _rel_pos.y - BALL_RADIUS_M > feet_y + BODY_HEIGHT_M or _rel_pos.y + BALL_RADIUS_M < feet_y:
		return false
	var body_xz := Vector2(body_world_pos.x - pitch_center.x, body_world_pos.z - pitch_center.z)
	var to_ball := Vector2(_rel_pos.x, _rel_pos.z) - body_xz
	var contact_dist: float = BALL_RADIUS_M + maxf(0.1, reach_m)
	var dist: float = to_ball.length()
	if dist > contact_dist:
		return false
	var body_h := Vector2(body_vel.x, body_vel.z)
	var body_speed: float = body_h.length()
	var n: Vector2 = to_ball / dist if dist > 0.001 else (body_h / body_speed if body_speed > 0.01 else Vector2.RIGHT)
	var ball_h := Vector2(_vel.x, _vel.z)
	var approach: float = -(ball_h - body_h).dot(n)
	if approach <= 0.05:
		# Not closing in. A body standing inside a resting ball still eases it out of the way.
		if dist > contact_dist * 0.8 or is_moving():
			return false
		approach = 1.2
	var out_h: Vector2 = ball_h + n * (1.0 + BODY_RESTITUTION) * approach
	var out_y: float = _vel.y
	if body_speed > 0.5:
		var aim: Vector2 = (n * 0.65 + (body_h / body_speed) * 0.35).normalized()
		if dashing:
			out_h += aim * (DASH_BOOST + body_speed * 0.10)
			out_y = maxf(out_y, DASH_LIFT)
		else:
			out_h += aim * (0.3 + body_speed * 0.08)
			out_y = maxf(out_y, 0.8 + body_speed * 0.12)
	var out_speed: float = out_h.length()
	if out_speed > MAX_SPEED:
		out_h *= MAX_SPEED / out_speed
		out_speed = MAX_SPEED
	var new_xz: Vector2 = body_xz + n * (contact_dist + 0.02)
	var limit: float = pitch_radius_m - BALL_RADIUS_M
	if new_xz.length() > limit:
		new_xz = new_xz.normalized() * limit
	# Snap to the precision the network carries, so the kicker and the room start from equal numbers.
	_rel_pos = Vector3(snappedf(new_xz.x, 0.001), snappedf(_rel_pos.y, 0.001), snappedf(new_xz.y, 0.001))
	_vel = Vector3(snappedf(out_h.x, 0.001), snappedf(out_y, 0.001), snappedf(out_h.y, 0.001))
	_kick_cooldown = KICK_COOLDOWN_S
	_accum = 0.0
	ball_kicked.emit(_rel_pos, _vel, clampf(out_speed / MAX_SPEED, 0.0, 1.0))
	return true


func apply_network_state(rel_pos: Vector3, vel: Vector3, new_seq: int, age_s: float = 0.0) -> void:
	## Adopts a kick ordered by the room and replays the time that has passed since it happened.
	var before: Vector3 = _rel_pos + _visual_offset
	seq = new_seq
	_rel_pos = Vector3(rel_pos.x, maxf(BALL_RADIUS_M, rel_pos.y), rel_pos.z)
	_vel = vel
	_in_goal_side = ""
	_reset_timer = -1.0
	_reset_seq = -1
	_accum = 0.0
	var steps: int = int(round(clampf(age_s, 0.0, MAX_CATCH_UP_S) / STEP_S))
	_replaying = true
	for _i in range(steps):
		_sim_step()
		if is_in_goal():
			break
	_replaying = false
	var jump: Vector3 = before - _rel_pos
	_visual_offset = jump if jump.length() <= VISUAL_SNAP_DIST_M else Vector3.ZERO
	_sync_visuals(0.0)


func force_into_goal(side: String) -> void:
	## The room says this shot scored: show the ball in that net even if the local path lags behind.
	if _in_goal_side == side:
		return
	var before: Vector3 = _rel_pos + _visual_offset
	var sx: float = -1.0 if side == SIDE_WEST else 1.0
	_in_goal_side = side
	_rel_pos = Vector3(sx * (pitch_radius_m + GOAL_DEPTH_M * 0.55), BALL_RADIUS_M, clampf(_rel_pos.z, -1.2, 1.2))
	_vel = Vector3.ZERO
	var jump: Vector3 = before - _rel_pos
	_visual_offset = jump if jump.length() <= VISUAL_SNAP_DIST_M else Vector3.ZERO


func play_goal_burst(side: String) -> void:
	_ensure_built()
	var sx: float = -1.0 if side == SIDE_WEST else 1.0
	_burst_origin = pitch_center + Vector3(sx * (pitch_radius_m + 0.4), 0.3, 0.0)
	_burst_dir = Vector3(-sx, 0.0, 0.0)
	_burst_t = 0.0
	_goal_flash[side] = GOAL_FLASH_S
	if _burst_mmi != null and not _suspended:
		_burst_mmi.visible = true
		_sync_burst()


func is_goal_burst_active() -> bool:
	return _burst_t >= 0.0


# =============================================================================
# Stepping
# =============================================================================

func step_ball(delta: float) -> void:
	if _suspended:
		return
	_kick_cooldown = maxf(0.0, _kick_cooldown - delta)
	if _reset_timer >= 0.0:
		_reset_timer -= delta
		if _reset_timer < 0.0:
			if _reset_seq >= 0:
				seq = _reset_seq
			place_at_centre()
	_accum += delta
	var steps: int = 0
	while _accum >= STEP_S and steps < MAX_STEPS_PER_CALL:
		_accum -= STEP_S
		steps += 1
		_sim_step()
	if steps == MAX_STEPS_PER_CALL:
		_accum = 0.0
	_sync_visuals(delta)


func _sim_step() -> void:
	var dt: float = STEP_S
	if is_in_goal():
		_step_in_net(dt)
		return
	if not is_moving():
		return
	_vel.y -= GRAVITY * dt
	_rel_pos += _vel * dt
	var on_ground: bool = false
	if _rel_pos.y <= BALL_RADIUS_M:
		_rel_pos.y = BALL_RADIUS_M
		if _vel.y < -GROUND_STOP_SPEED:
			_vel.y = -_vel.y * GROUND_RESTITUTION
		else:
			_vel.y = 0.0
			on_ground = true
	var h := Vector2(_vel.x, _vel.z)
	var sp: float = h.length()
	if sp > 0.0:
		var decel: float = (ROLL_DECEL + ROLL_DRAG * sp) if on_ground else (AIR_DRAG * sp)
		var next_sp: float = maxf(0.0, sp - decel * dt)
		h *= next_sp / sp
		_vel.x = h.x
		_vel.z = h.y

	for obs in _obstacles:
		if _rel_pos.y - BALL_RADIUS_M >= float(obs["h"]):
			continue
		var away := Vector2(_rel_pos.x, _rel_pos.z) - (obs["xz"] as Vector2)
		var reach: float = float(obs["r"]) + BALL_RADIUS_M
		var gap: float = away.length()
		if gap >= reach or gap < 0.0001:
			continue
		var on: Vector2 = away / gap
		var into: float = -Vector2(_vel.x, _vel.z).dot(on)
		if into > 0.0:
			_vel.x += on.x * (1.0 + OBSTACLE_RESTITUTION) * into
			_vel.z += on.y * (1.0 + OBSTACLE_RESTITUTION) * into
			if into > 1.5 and not _replaying:
				wall_bounced.emit(pitch_center + _rel_pos, into)
		var pushed: Vector2 = (obs["xz"] as Vector2) + on * reach
		_rel_pos.x = pushed.x
		_rel_pos.z = pushed.y

	var flat := Vector2(_rel_pos.x, _rel_pos.z)
	var dist: float = flat.length()
	var limit: float = pitch_radius_m - BALL_RADIUS_M
	if dist <= limit:
		return
	var n: Vector2 = flat / dist
	var out_speed: float = Vector2(_vel.x, _vel.z).dot(n)
	var mouth_half: float = GOAL_HALF_WIDTH_M - BALL_RADIUS_M * 0.5
	var under_bar: bool = _rel_pos.y <= GOAL_HEIGHT_M - BALL_RADIUS_M * 0.4
	if absf(_rel_pos.z) <= mouth_half and under_bar and absf(_rel_pos.x) > absf(_rel_pos.z):
		# Inside the goal mouth: the ball runs on until it is over the line.
		if dist >= pitch_radius_m + BALL_RADIUS_M * 0.25:
			_in_goal_side = SIDE_WEST if _rel_pos.x < 0.0 else SIDE_EAST
			goal_entered.emit(_in_goal_side)
		return
	if out_speed > 0.0:
		var bounce: Vector2 = n * (1.0 + WALL_RESTITUTION) * out_speed
		_vel.x -= bounce.x
		_vel.z -= bounce.y
		if out_speed > 1.5 and not _replaying:
			wall_bounced.emit(pitch_center + _rel_pos, out_speed)
	var back: Vector2 = n * limit
	_rel_pos.x = back.x
	_rel_pos.z = back.y


func _step_in_net(dt: float) -> void:
	## In the net the ball loses its speed quickly and settles on the ground behind the line.
	_vel.y -= GRAVITY * dt
	_vel.x *= 0.86
	_vel.z *= 0.86
	_rel_pos += _vel * dt
	if _rel_pos.y <= BALL_RADIUS_M:
		_rel_pos.y = BALL_RADIUS_M
		_vel.y = -_vel.y * 0.3 if _vel.y < -GROUND_STOP_SPEED else 0.0
	var sx: float = -1.0 if _in_goal_side == SIDE_WEST else 1.0
	var depth_max: float = pitch_radius_m + GOAL_DEPTH_M - BALL_RADIUS_M
	if absf(_rel_pos.x) > depth_max:
		_rel_pos.x = sx * depth_max
		_vel.x = 0.0
	var z_max: float = GOAL_HALF_WIDTH_M - BALL_RADIUS_M
	if absf(_rel_pos.z) > z_max:
		_rel_pos.z = clampf(_rel_pos.z, -z_max, z_max)
		_vel.z = 0.0


# =============================================================================
# Visuals
# =============================================================================

func _sync_visuals(delta: float) -> void:
	if _ball_mi == null:
		return
	if delta > 0.0:
		_visual_offset = _visual_offset.lerp(Vector3.ZERO, 1.0 - exp(-VISUAL_CATCH_RATE * delta))
		var h := Vector3(_vel.x, 0.0, _vel.z)
		var sp: float = h.length()
		if sp > 0.05:
			var axis: Vector3 = Vector3.UP.cross(h / sp)
			_roll_basis = (Basis(axis, (sp / BALL_RADIUS_M) * delta) * _roll_basis).orthonormalized()
		if _pop_t > 0.0:
			_pop_t = maxf(0.0, _pop_t - delta)
		for side in _goal_flash.keys():
			if float(_goal_flash[side]) > 0.0:
				_goal_flash[side] = maxf(0.0, float(_goal_flash[side]) - delta)
				var mat := _goal_frame_mats.get(side, null) as StandardMaterial3D
				if mat != null:
					mat.emission_energy_multiplier = 0.25 + 2.6 * (float(_goal_flash[side]) / GOAL_FLASH_S)
		if _burst_t >= 0.0:
			_burst_t += delta
			if _burst_t >= BURST_DURATION_S:
				_burst_t = -1.0
				if _burst_mmi != null:
					_burst_mmi.visible = false
			else:
				_sync_burst()
	var pop: float = 1.0 - (_pop_t / POP_IN_S) * 0.8 if _pop_t > 0.0 else 1.0
	_ball_mi.transform = Transform3D(_roll_basis.scaled(Vector3.ONE * pop), pitch_center + _rel_pos + _visual_offset)


func _sync_burst() -> void:
	if _burst_mmi == null:
		return
	var mm := _burst_mmi.multimesh
	var t: float = maxf(0.0, _burst_t)
	var fade: float = 1.0 - smoothstep(BURST_DURATION_S * 0.6, BURST_DURATION_S, t)
	var side_axis := Vector3(0.0, 0.0, 1.0)
	for i in range(BURST_COUNT):
		# Fixed per-piece seeds: the burst is the same shape every time and needs no random state.
		var u: float = fposmod(float(i) * 0.6180339887, 1.0)
		var w: float = fposmod(float(i) * 0.7548776662, 1.0)
		var v0: Vector3 = _burst_dir * (1.6 + 3.4 * u) + side_axis * ((w - 0.5) * 7.0) + Vector3.UP * (5.0 + 4.5 * fposmod(u + w, 1.0))
		var p: Vector3 = _burst_origin + v0 * t + Vector3.DOWN * (0.5 * 11.0 * t * t)
		p.y = maxf(p.y, pitch_center.y + 0.04)
		var spin := Basis(Vector3(u - 0.5, 0.6, w - 0.5).normalized(), t * (6.0 + 9.0 * u))
		mm.set_instance_transform(i, Transform3D(spin.scaled(Vector3.ONE * maxf(0.001, fade)), p))


func _ensure_built() -> void:
	if _ball_mi != null and is_instance_valid(_ball_mi):
		return
	top_level = true
	transform = Transform3D.IDENTITY

	var ball_mat := StandardMaterial3D.new()
	ball_mat.vertex_color_use_as_albedo = true
	ball_mat.vertex_color_is_srgb = true
	ball_mat.roughness = 0.42
	ball_mat.metallic = 0.0
	_ball_mi = MeshInstance3D.new()
	_ball_mi.name = "PlazaBallMesh"
	_ball_mi.mesh = _build_ball_mesh(BALL_RADIUS_M, 24, 14)
	_ball_mi.material_override = ball_mat
	add_child(_ball_mi)

	var frame_mesh: ArrayMesh = _build_goal_frame_mesh()
	var net_mesh: ArrayMesh = _build_goal_net_mesh()
	var net_mat := StandardMaterial3D.new()
	net_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	net_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	net_mat.albedo_color = Color(FRAME_COLOR.r, FRAME_COLOR.g, FRAME_COLOR.b, 0.42)
	for side in [SIDE_WEST, SIDE_EAST]:
		var root := Node3D.new()
		root.name = "PlazaGoal_%s" % side
		add_child(root)
		var frame_mat := StandardMaterial3D.new()
		frame_mat.albedo_color = FRAME_COLOR
		frame_mat.roughness = 0.5
		frame_mat.emission_enabled = true
		frame_mat.emission = FRAME_GLOW
		frame_mat.emission_energy_multiplier = 0.25
		var frame_mi := MeshInstance3D.new()
		frame_mi.name = "GoalFrame"
		frame_mi.mesh = frame_mesh
		frame_mi.material_override = frame_mat
		root.add_child(frame_mi)
		var net_mi := MeshInstance3D.new()
		net_mi.name = "GoalNet"
		net_mi.mesh = net_mesh
		net_mi.material_override = net_mat
		net_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(net_mi)
		_goal_roots[side] = root
		_goal_frame_mats[side] = frame_mat

	var burst_mat := StandardMaterial3D.new()
	burst_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	burst_mat.vertex_color_use_as_albedo = true
	burst_mat.vertex_color_is_srgb = true
	burst_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_burst_piece_mesh()
	mm.instance_count = BURST_COUNT
	for i in range(BURST_COUNT):
		mm.set_instance_color(i, BURST_COLORS[i % BURST_COLORS.size()])
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.001), Vector3.ZERO))
	_burst_mmi = MultiMeshInstance3D.new()
	_burst_mmi.name = "GoalBurst"
	_burst_mmi.multimesh = mm
	_burst_mmi.material_override = burst_mat
	_burst_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_burst_mmi.visible = false
	add_child(_burst_mmi)
	configure_pitch(pitch_center, pitch_radius_m)


static func _count_raw(node: Node) -> int:
	var total: int = 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh is PrimitiveMesh:
		total += 1
	if node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null and (node as MultiMeshInstance3D).multimesh.mesh is PrimitiveMesh:
		total += 1
	for ch in node.get_children():
		total += _count_raw(ch)
	return total


static func _build_ball_mesh(radius: float, segs: int, rings: int) -> ArrayMesh:
	## A sphere in eight alternating gores with dark polar caps, so its roll reads from far away.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in range(rings):
		var v0: float = float(r) / float(rings)
		var v1: float = float(r + 1) / float(rings)
		var phi0: float = v0 * PI
		var phi1: float = v1 * PI
		for s in range(segs):
			var th0: float = (float(s) / float(segs)) * TAU
			var th1: float = (float(s + 1) / float(segs)) * TAU
			var col: Color = BALL_COLOR_A if (s * 8 / segs) % 2 == 0 else BALL_COLOR_B
			if v0 < 0.11 or v1 > 0.89:
				col = BALL_COLOR_CAP
			var p00 := _sphere_point(phi0, th0)
			var p01 := _sphere_point(phi0, th1)
			var p10 := _sphere_point(phi1, th0)
			var p11 := _sphere_point(phi1, th1)
			st.set_color(col)
			_add_tri(st, p00 * radius, p01 * radius, p11 * radius, p00 + p01 + p11, true)
			_add_tri(st, p00 * radius, p11 * radius, p10 * radius, p00 + p11 + p10, true)
	return st.commit()


static func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3, smooth: bool = false) -> void:
	## Adds one triangle facing `outward`. With `smooth` each vertex takes its own direction from the
	## origin as its normal (a sphere), else the flat outward normal.
	var pts: Array[Vector3] = [a, b, c]
	if (b - a).cross(c - a).dot(outward) > 0.0:
		pts = [a, c, b]
	var flat_n: Vector3 = outward.normalized()
	for p in pts:
		st.set_normal(p.normalized() if smooth else flat_n)
		st.add_vertex(p)


static func _sphere_point(phi: float, theta: float) -> Vector3:
	return Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))


static func _add_box(st: SurfaceTool, lo: Vector3, hi: Vector3) -> void:
	var c: Array[Vector3] = [
		Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z),
		Vector3(lo.x, lo.y, hi.z), Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z),
	]
	var faces: Array = [
		[0, 3, 2, 1, Vector3(0, 0, -1)], [4, 5, 6, 7, Vector3(0, 0, 1)],
		[0, 4, 7, 3, Vector3(-1, 0, 0)], [1, 2, 6, 5, Vector3(1, 0, 0)],
		[3, 7, 6, 2, Vector3(0, 1, 0)], [0, 1, 5, 4, Vector3(0, -1, 0)],
	]
	for f in faces:
		_add_tri(st, c[int(f[0])], c[int(f[1])], c[int(f[2])], f[4])
		_add_tri(st, c[int(f[0])], c[int(f[2])], c[int(f[3])], f[4])


static func _build_goal_frame_mesh() -> ArrayMesh:
	## Goal frame in local space: the mouth sits on the ring at x = 0 and the net runs toward +x.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var t: float = GOAL_POST_M
	var w: float = GOAL_HALF_WIDTH_M
	var hgt: float = GOAL_HEIGHT_M
	var d: float = GOAL_DEPTH_M
	for sz in [-1.0, 1.0]:
		var z0: float = sz * w - t * 0.5
		_add_box(st, Vector3(-t * 0.5, 0.0, z0), Vector3(t * 0.5, hgt, z0 + t))           # front post
		_add_box(st, Vector3(d - t * 0.5, 0.0, z0), Vector3(d, hgt * 0.62, z0 + t))        # back post
		_add_box(st, Vector3(0.0, hgt * 0.62 - t * 0.5, z0), Vector3(d, hgt * 0.62, z0 + t))  # side rail
	_add_box(st, Vector3(-t * 0.5, hgt - t, -w - t * 0.5), Vector3(t * 0.5, hgt, w + t * 0.5))  # crossbar
	_add_box(st, Vector3(d - t * 0.5, hgt * 0.62 - t * 0.5, -w), Vector3(d, hgt * 0.62, w))     # back bar
	_add_box(st, Vector3(-0.06, 0.0, -w), Vector3(0.06, 0.012, w))                              # goal line
	return st.commit()


static func _build_goal_net_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var w: float = GOAL_HALF_WIDTH_M
	var d: float = GOAL_DEPTH_M
	var back_h: float = GOAL_HEIGHT_M * 0.62
	var cols: int = 12
	var rows: int = 5
	for i in range(cols + 1):
		var z: float = lerpf(-w, w, float(i) / float(cols))
		st.add_vertex(Vector3(d, 0.0, z)); st.add_vertex(Vector3(d, back_h, z))            # back wall
		st.add_vertex(Vector3(d, back_h, z)); st.add_vertex(Vector3(0.0, GOAL_HEIGHT_M, z))  # roof
	for j in range(rows + 1):
		var y: float = lerpf(0.0, back_h, float(j) / float(rows))
		st.add_vertex(Vector3(d, y, -w)); st.add_vertex(Vector3(d, y, w))
	for j in range(1, 4):
		var f: float = float(j) / 4.0
		st.add_vertex(Vector3(lerpf(0.0, d, f), lerpf(GOAL_HEIGHT_M, back_h, f), -w))
		st.add_vertex(Vector3(lerpf(0.0, d, f), lerpf(GOAL_HEIGHT_M, back_h, f), w))
	for sz in [-1.0, 1.0]:
		for j in range(1, 5):
			var fx: float = float(j) / 5.0
			st.add_vertex(Vector3(lerpf(0.0, d, fx), 0.0, sz * w))
			st.add_vertex(Vector3(lerpf(0.0, d, fx), lerpf(GOAL_HEIGHT_M, back_h, fx), sz * w))
	return st.commit()


static func _build_burst_piece_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := Vector3(-0.09, 0.0, -0.05)
	var b := Vector3(0.09, 0.0, -0.05)
	var c := Vector3(0.09, 0.0, 0.05)
	var d := Vector3(-0.09, 0.0, 0.05)
	for p in [a, b, c, a, c, d]:
		st.set_color(Color.WHITE)
		st.set_normal(Vector3.UP)
		st.add_vertex(p)
	return st.commit()
