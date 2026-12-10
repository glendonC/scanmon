# ui-system: unified
extends Node3D
## The stage a scanned creature is revealed on (scan flow, emergence screen).
##
## A wall of light behind the creature, a floor with a square grid, a column of light around it,
## and a field of small squares. Everything follows from one number, the reveal's time cursor, so
## any moment can be held, skipped to or captured, and nothing here runs a `_process` of its own.
##
## The order of things, by beat of the reveal:
##   silhouette  the stage wakes in neutral light: the column, squares spiralling in
##   rarity      the colour arrives: the column and the squares take the rarity colour and the
##               floor lights one square mark per tier, one after another
##   entrance    the column tightens while the line passes up the creature, then one held breath
##   impact      a short hit-stop, a flash, a square wave across the floor, the squares burst out in
##               the creature's own colours, the creature pops and the camera kicks
##   name        the marks flash once as the name lands
##   discovery   (new species only) the column returns in white, squares rain down, a second wave
##   afterwards  the room keeps the creature's own colour, its marks and a few drifting squares
## A rarer creature gets more marks, a wider column, more squares, a longer hit-stop and a bigger
## kick. All colour comes from the caller: the design system's neutrals, the game's rarity colour
## and the creature's own palette.

const DS = preload("res://ui/design_system.gd")
const BACKDROP_SHADER: Shader = preload("res://ui/scan_reveal_backdrop.gdshader")
const GROUND_SHADER: Shader = preload("res://ui/scan_reveal_ground.gdshader")
const BEAM_SHADER: Shader = preload("res://ui/scan_reveal_beam.gdshader")
const MOTES_SHADER: Shader = preload("res://ui/scan_reveal_motes.gdshader")

## Indexes into the beat start times handed to `set_beats` (the emergence screen's Beat enum).
const B_RARITY: int = 1
const B_ENTRANCE: int = 2
const B_IMPACT: int = 3
const B_NAME: int = 4
const B_DISCOVERY: int = 5
const B_STATS: int = 6
const B_DONE: int = 8

const MOTE_MAX: int = 192
const MOTE_BASE: int = 72
const MOTE_PER_RANK: int = 30
const GROUND_EXTENT_M: float = 10.0
const BEAM_HEIGHT_M: float = 7.0
const BACKDROP_DIST_M: float = 30.0
const KEY_ENERGY: float = 1.6
const HITSTOP_BASE_S: float = 0.06
const HITSTOP_PER_RANK_S: float = 0.02
const CATCH_UP_S: float = 0.35
const SHOCK_S: float = 0.9
const MARK_STEP_S: float = 0.14
const MARK_RISE_S: float = 0.08
## The tell: how many rings run in along the floor before the rarity is shown, each quicker
## than the one before.
const TELL_PULSES: float = 3.0
const TELL_QUICKEN: float = 1.6
## How fast the gathering squares turn while the scan waits, against 1 in the reveal.
const IDLE_CLOCK_RATE: float = 0.6
## The longest the waiting stage keeps its squares turning without a new report (seconds).
const IDLE_CLOCK_MAX_S: float = 600.0
## How far back the camera stands when the reveal starts (1 is its resting distance). The
## waiting stage is seen from the same place, so nothing jumps when the reveal begins.
const APPROACH_FAR: float = 1.12

var _cam: Camera3D = null
var _key: DirectionalLight3D = null
var _env: Environment = null
var _env_glow_was: bool = false
var _backdrop: MeshInstance3D = null
var _ground: MeshInstance3D = null
var _beam: MeshInstance3D = null
var _motes: MultiMeshInstance3D = null
var _backdrop_mat: ShaderMaterial = null
var _ground_mat: ShaderMaterial = null
var _beam_mat: ShaderMaterial = null
var _motes_mat: ShaderMaterial = null

var _start: PackedFloat32Array = PackedFloat32Array()
var _rank: int = 0
var _first: bool = false
var _prebuilt: float = 0.0
## The gathering squares' own clock while the scan waits, and the tween that runs it.
var _idle_clock: float = 0.0
var _idle_tween: Tween = null
## How much of the rarity the room may show yet: 0 before the rarity beat, the rank after it.
var _rank_shown: float = 0.0
var _tier_color: Color = DS.INK_2
var _own_color: Color = DS.INK_2
var _foot_y: float = 0.0
var _height_m: float = 1.0
var _extent_m: float = 1.0

var _cam_gain: float = 1.0
var _cam_roll: float = 0.0
var _cam_pitch: float = 0.0
var _pop: float = 1.0
var _visual_t: float = 0.0
var _marks: float = 0.0


# =============================================================================
# The shape of the reveal, as plain functions of time (tested on their own)
# =============================================================================
static func hitstop_s(rank: int) -> float:
	## How long the picture holds at the impact. Rarer holds longer.
	return HITSTOP_BASE_S + HITSTOP_PER_RANK_S * float(clampi(rank, 0, 4))


static func visual_time(t: float, impact_t: float, hold_s: float) -> float:
	## The clock the picture follows. It stops at the impact for `hold_s`, then runs fast until it
	## has caught up, so the reveal as a whole takes exactly as long as it did without the hold.
	if t <= impact_t:
		return t
	if t <= impact_t + hold_s:
		return impact_t
	if t >= impact_t + CATCH_UP_S:
		return t
	return impact_t + (t - impact_t - hold_s) * CATCH_UP_S / (CATCH_UP_S - hold_s)


static func mark_count(rank: int) -> int:
	## One square mark on the floor for a common creature, one more for each tier above it.
	return clampi(rank, 0, 4) + 1


static func marks_lit(t: float, rarity_t: float, rarity_len_s: float, rank: int) -> float:
	## How many marks are lit at time `t`, as a number that grows mark by mark. All of them are
	## lit before the rarity beat is over, however short the beat.
	var count: int = mark_count(rank)
	var step: float = minf(MARK_STEP_S, maxf(0.02, rarity_len_s * 0.7 / float(count)))
	var lit: float = 0.0
	for i in range(count):
		lit += clampf((t - rarity_t - step * float(i)) / MARK_RISE_S, 0.0, 1.0)
	return lit


static func pop_scale(since_impact_s: float, rank: int) -> float:
	## The creature's size around the impact: it lands big, dips, and settles at 1.
	if since_impact_s < 0.0:
		return 1.0
	var amp: float = 0.10 + 0.025 * float(clampi(rank, 0, 4))
	return 1.0 + amp * exp(-7.0 * since_impact_s) * cos(17.0 * since_impact_s)


static func kick_gain(since_impact_s: float, rank: int) -> float:
	## How much closer the camera stands after the impact (1 is its resting distance).
	if since_impact_s < 0.0:
		return 1.0
	return 1.0 - (0.06 + 0.02 * float(clampi(rank, 0, 4))) * exp(-5.5 * since_impact_s)


static func mote_count(rank: int) -> int:
	return mini(MOTE_MAX, MOTE_BASE + MOTE_PER_RANK * clampi(rank, 0, 4))


static func vivid(col: Color) -> Color:
	## A colour of the creature made fit to light a room: same hue, never grey, never dark.
	return Color.from_hsv(col.h, clampf(col.s * 1.2, 0.22, 0.85), 0.95)


static func own_tint(palette: Array[Color]) -> Color:
	## The colour the room takes from the creature: its main colour, the first of its palette.
	## A main colour that is nearly grey gives way to the first of the others that is not.
	if palette.is_empty():
		return DS.INK_2
	var best: Color = palette[0]
	if best.s < 0.12:
		for c in palette:
			if c.s >= 0.12:
				best = c
				break
	return vivid(best)


static func _bump(t: float, from: float, rise: float, to: float, fall: float) -> float:
	## 0 before `from`, 1 after `from + rise`, back to 0 over `fall` ending at `to`.
	return smoothstep(from, from + rise, t) * (1.0 - smoothstep(to - fall, to, t))


static func _decay(since: float, tau: float) -> float:
	return exp(-since / tau) if since >= 0.0 else 0.0


# =============================================================================
# Building and freeing
# =============================================================================
func setup(cam: Camera3D, key: DirectionalLight3D, env: Environment) -> void:
	## Builds the stage once. `cam` carries the backdrop, `key` is spiked at the impact, and `env`
	## gets bloom for as long as the stage exists.
	_cam = cam
	_key = key
	_env = env
	if _env != null:
		_env_glow_was = _env.glow_enabled
		_env.glow_enabled = true
		_env.glow_intensity = 0.42
		_env.glow_strength = 1.0
		_env.glow_bloom = 0.02
		_env.glow_hdr_threshold = 1.0
		_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE

	_backdrop_mat = ShaderMaterial.new()
	_backdrop_mat.shader = BACKDROP_SHADER
	_backdrop_mat.set_shader_parameter("u_top", Color(DS.INPUT, 1.0))
	_backdrop_mat.set_shader_parameter("u_bottom", Color(DS.PLATE_HI, 1.0))
	_backdrop_mat.set_shader_parameter("u_flash_color", DS.INK)
	var wall := QuadMesh.new()
	wall.size = Vector2(BACKDROP_DIST_M * 6.0, BACKDROP_DIST_M * 3.0)
	_backdrop = _mesh_node("RevealBackdrop", wall, _backdrop_mat)
	if _cam != null:
		_cam.add_child(_backdrop)
		_backdrop.position = Vector3(0.0, 0.0, -BACKDROP_DIST_M)

	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = GROUND_SHADER
	_ground_mat.set_shader_parameter("u_floor", Color(DS.INPUT, 1.0))
	_ground_mat.set_shader_parameter("u_line", DS.INK_2)
	_ground_mat.set_shader_parameter("u_extent", GROUND_EXTENT_M)
	var plane := PlaneMesh.new()
	plane.size = Vector2(GROUND_EXTENT_M * 2.0, GROUND_EXTENT_M * 2.0)
	_ground = _mesh_node("RevealGround", plane, _ground_mat)
	add_child(_ground)

	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = BEAM_SHADER
	var tube := CylinderMesh.new()
	tube.top_radius = 1.0
	tube.bottom_radius = 1.0
	tube.height = 1.0
	tube.radial_segments = 32
	tube.rings = 1
	tube.cap_top = false
	tube.cap_bottom = false
	_beam = _mesh_node("RevealBeam", tube, _beam_mat)
	add_child(_beam)

	_motes_mat = ShaderMaterial.new()
	_motes_mat.shader = MOTES_SHADER
	_motes_mat.set_shader_parameter("u_neutral", DS.INK_2)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = MOTE_MAX
	for i in range(MOTE_MAX):
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		# Seeds are spread evenly and the palette pick is shuffled against them.
		mm.set_instance_custom_data(i, Color((float(i) + 0.5) / float(MOTE_MAX), fmod(float(i) * 0.6180339, 1.0), 0.0, 0.0))
	_motes = MultiMeshInstance3D.new()
	_motes.name = "RevealMotes"
	_motes.multimesh = mm
	_motes.material_override = _motes_mat
	_motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_motes.custom_aabb = AABB(Vector3(-GROUND_EXTENT_M, -2.0, -GROUND_EXTENT_M), Vector3(GROUND_EXTENT_M, 8.0, GROUND_EXTENT_M) * 2.0)
	add_child(_motes)

	set_subject(0.0, 1.0, 1.0)
	set_look([], DS.INK_2, 0, false)
	set_idle(0.0)


func teardown() -> void:
	## Puts back what the stage borrowed. The caller frees the node.
	if _env != null:
		_env.glow_enabled = _env_glow_was
	if _key != null and is_instance_valid(_key):
		_key.light_energy = KEY_ENERGY
	if _backdrop != null and is_instance_valid(_backdrop):
		if _backdrop.get_parent() != null:
			_backdrop.get_parent().remove_child(_backdrop)
		_backdrop.free()
	_backdrop = null
	_cam = null
	_key = null
	_env = null


func _mesh_node(node_name: String, mesh: Mesh, mat: ShaderMaterial) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 64.0
	return mi


# =============================================================================
# What the caller sets
# =============================================================================
func set_subject(foot_y: float, height_m: float, extent_m: float) -> void:
	## Where the creature stands and how big it is, so the stage is cut to fit it.
	_foot_y = foot_y
	_height_m = maxf(0.25, height_m)
	_extent_m = maxf(0.4, extent_m)
	if _ground != null:
		_ground.position = Vector3(0.0, _foot_y - 0.004, 0.0)
		_ground_mat.set_shader_parameter("u_mark_first", maxf(0.5, _extent_m * 0.62))
		_ground_mat.set_shader_parameter("u_mark_gap", maxf(0.12, _extent_m * 0.13))
		_ground_mat.set_shader_parameter("u_pool_size", maxf(0.7, _extent_m * 1.05))
		_ground_mat.set_shader_parameter("u_shock_reach", maxf(3.0, _extent_m * 4.2))
		_ground_mat.set_shader_parameter("u_pulse_reach", maxf(1.8, _extent_m * 2.4))
	if _motes_mat != null:
		_motes_mat.set_shader_parameter("u_origin_y", _foot_y)
		_motes_mat.set_shader_parameter("u_height", _height_m)
		_motes_mat.set_shader_parameter("u_reach", maxf(1.5, _extent_m * 2.1))
		_motes_mat.set_shader_parameter("u_size", 0.026 + _extent_m * 0.014)


func set_look(palette: Array[Color], tier_color: Color, rank: int, first_discovery: bool) -> void:
	## The creature's own colours, the game's colour for its rarity, and how rare it is.
	_rank = clampi(rank, 0, 4)
	_first = first_discovery
	_tier_color = tier_color
	_own_color = own_tint(palette)
	if _motes_mat != null:
		var names: PackedStringArray = ["u_col_a", "u_col_b", "u_col_c", "u_col_d"]
		for i in range(4):
			var c: Color = vivid(palette[i % palette.size()]) if not palette.is_empty() else DS.INK
			_motes_mat.set_shader_parameter(names[i], c)
		_motes_mat.set_shader_parameter("u_tier", _tier_color)
		_motes_mat.set_shader_parameter("u_burst_speed", 3.2 + 0.9 * float(_rank))
	if _motes != null:
		_motes.multimesh.visible_instance_count = mote_count(_rank)
	if _ground_mat != null:
		_ground_mat.set_shader_parameter("u_mark_color", _tier_color)


func set_beats(start: PackedFloat32Array) -> void:
	## When each beat of the reveal starts (the emergence screen's beat table).
	_start = start


func set_screen(center_uv: Vector2, aspect: float, horizon_uv: float) -> void:
	## Where the creature and the far edge of the floor sit on screen, for the wall behind them.
	if _backdrop_mat == null:
		return
	_backdrop_mat.set_shader_parameter("u_center", center_uv)
	_backdrop_mat.set_shader_parameter("u_aspect", aspect)
	_backdrop_mat.set_shader_parameter("u_horizon", horizon_uv)


func set_prebuilt(build_up: float) -> void:
	## How awake the stage already was when the reveal began (0..1). A reveal that follows a
	## build-up starts from it instead of waking the stage a second time.
	_prebuilt = clampf(build_up, 0.0, 1.0)


func set_idle(build_up: float) -> void:
	## The stage with no reveal on it: a dim room and a few drifting squares. `build_up` (0..1)
	## wakes the neutral column and the gathering squares before a creature is ready. Fully
	## built up, it is exactly the reveal's own first frame, so the reveal can take over from it.
	if _backdrop_mat == null:
		return
	var k: float = clampf(build_up, 0.0, 1.0)
	_cam_gain = APPROACH_FAR
	_cam_roll = 0.0
	_cam_pitch = 0.0
	_pop = 1.0
	_visual_t = 0.0
	_marks = 0.0
	_rank_shown = 0.0
	_run_idle_clock(k > 0.001)
	_put_room(DS.INK_2, lerpf(0.10, 0.16, k), 0.0, 0.0, 0.0)
	_put_floor(DS.INK_2, 0.16 + 0.20 * k, lerpf(0.22, 0.20, k), 0.0, 1.0, -1.0, -1.0, DS.INK)
	_ground_mat.set_shader_parameter("u_pulse", -1.0)
	_put_beam(DS.INK_2, 0.42 * k, lerpf(1.3, 0.82, k))
	_motes_mat.set_shader_parameter("u_t", 0.0)
	_motes_mat.set_shader_parameter("u_impact_t", 99.0)
	_motes_mat.set_shader_parameter("u_clock", _idle_clock)
	_motes_mat.set_shader_parameter("u_idle", 1.0 - k)
	_motes_mat.set_shader_parameter("u_gather", 0.85 * k)
	_motes_mat.set_shader_parameter("u_pull", 1.0)
	_motes_mat.set_shader_parameter("u_rain", 0.0)
	_motes_mat.set_shader_parameter("u_drift", lerpf(0.45, 0.7, k))
	_motes_mat.set_shader_parameter("u_tier_k", 0.0)
	# Faint while nothing is being revealed: behind the photo they are air, not objects.
	_motes_mat.set_shader_parameter("u_gain", lerpf(0.42, 1.2, k))
	if _key != null:
		_key.light_energy = KEY_ENERGY


func _run_idle_clock(on: bool) -> void:
	## While the waiting stage is built up its squares keep spiralling in. A tween runs their
	## clock, only then; the reveal stops it and carries on from where it was.
	var running: bool = _idle_tween != null and _idle_tween.is_valid()
	if on == running:
		return
	if running:
		_idle_tween.kill()
	_idle_tween = null
	if on and is_inside_tree():
		_idle_tween = create_tween()
		_idle_tween.tween_method(_put_idle_clock, _idle_clock, _idle_clock + IDLE_CLOCK_MAX_S * IDLE_CLOCK_RATE, IDLE_CLOCK_MAX_S)


func _put_idle_clock(v: float) -> void:
	_idle_clock = v
	if _motes_mat != null:
		_motes_mat.set_shader_parameter("u_clock", v)


func is_idle_clock_running() -> bool:
	return _idle_tween != null and _idle_tween.is_valid()


func set_time(t: float) -> void:
	## Puts the whole stage at `t` seconds into the reveal.
	if _backdrop_mat == null or _start.size() <= B_DONE:
		return
	if _idle_tween != null:
		_run_idle_clock(false)
	var t_r: float = _start[B_RARITY]
	var t_e: float = _start[B_ENTRANCE]
	var t_i: float = _start[B_IMPACT]
	var t_n: float = _start[B_NAME]
	var t_d: float = _start[B_DISCOVERY]
	var t_s: float = _start[B_STATS]
	var rank_f: float = float(_rank)
	var tv: float = visual_time(t, t_i, hitstop_s(_rank))
	var dt: float = tv - t_i
	var after: float = 1.0 if t >= t_i else 0.0
	var wake: float = maxf(_prebuilt, smoothstep(0.0, minf(0.5, maxf(0.1, t_r)), t))
	var rarity_k: float = smoothstep(t_r, t_r + 0.18, t)
	# The tell: before anything is known the room draws in. The squares spiral faster, the
	# column tightens and brightens, and rings run in along the floor, each quicker than the
	# last. All of it neutral: it says something is coming, not what.
	var tell: float = smoothstep(0.0, maxf(0.1, t_r), t)
	var held: float = tell * (1.0 - rarity_k)
	var pulse: float = fposmod(TELL_PULSES * pow(clampf(t / maxf(0.1, t_r), 0.0, 1.0), TELL_QUICKEN), 1.0) if t >= 0.0 and t < t_r else -1.0
	var flare: float = _decay(t - t_r, 0.22)
	var entr: float = clampf((t - t_e) / maxf(0.01, t_i - t_e), 0.0, 1.0)
	var breath: float = smoothstep(t_i - 0.14, t_i - 0.02, t) * (1.0 - after)
	var settle: float = smoothstep(0.0, 0.9, dt)
	var name_hit: float = _decay(t - t_n, 0.16)
	var disc: float = _bump(t, t_d, 0.25, t_s, 0.45) if _first else 0.0
	var disc_hit: float = _decay(t - t_d, 0.2) if _first else 0.0
	_visual_t = tv
	_marks = marks_lit(t, t_r, t_e - t_r, _rank)
	# Nothing in the room may tell the rarity before its beat.
	_rank_shown = rank_f * rarity_k

	# The room: neutral, then the rarity colour, then the creature's own after the impact.
	var before_col: Color = DS.INK_2.lerp(_tier_color, rarity_k)
	var room_col: Color = before_col.lerp(_own_color, smoothstep(0.0, 0.15, dt)).lerp(DS.INK, disc * 0.3)
	var halo: float = lerpf(wake * 0.16 + rarity_k * 0.10 + flare * (0.40 + 0.1 * rank_f), 0.26 + 0.04 * rank_f + 0.55 * _decay(dt, 0.45), after) + disc * 0.4
	var rays: float = 0.0
	if _rank >= 3:
		rays = lerpf(rarity_k * (0.55 + 0.2 * float(_rank - 3)), 0.30 + 0.14 * float(_rank - 3), after)
	rays = clampf(rays + disc * 0.5, 0.0, 1.0)
	var flash: float = after * (0.50 + 0.06 * rank_f) * _decay(t - t_i, 0.10) + 0.06 * name_hit + 0.45 * disc_hit
	_put_room(room_col, halo, rays, flash, settle * 0.30)

	# The floor: the pool, the marks lit one by one, the wave.
	var pool: float = lerpf(wake * 0.20 + rarity_k * 0.25 + flare * 0.5, 0.42 + 0.9 * _decay(dt, 0.3), after) + disc * 0.4
	var mark_gain: float = lerpf(1.0 + flare * 0.9, 0.9 + 0.9 * _decay(dt, 0.25), after) + 0.9 * name_hit + 0.9 * disc_hit
	var shock: float = dt / SHOCK_S if dt >= 0.0 else -1.0
	var shock2: float = -1.0
	if _first and t >= t_d:
		shock2 = (t - t_d) / 1.1
	elif _rank >= 2 and dt >= 0.14:
		shock2 = (dt - 0.14) / 1.0
	_put_floor(room_col, lerpf(0.16 + 0.20 * wake, 0.28, after), pool, _marks, mark_gain, shock, shock2, DS.INK.lerp(_tier_color, 0.55))
	_ground_mat.set_shader_parameter("u_pulse", pulse)

	# The column: wakes neutral, flares with the rarity, tightens, holds its breath, then is gone.
	var beam_before: float = wake * (0.42 + 0.24 * held + (0.25 + 0.07 * rank_f) * rarity_k + 0.7 * flare + 0.45 * entr) * (1.0 - 0.65 * breath)
	var beam_gain: float = lerpf(beam_before, (0.5 + 0.1 * rank_f) * _decay(t - t_i, 0.05), after) + disc * 0.5
	var beam_width: float = (lerpf(1.3, 0.82, wake) * (1.0 - 0.40 * held) + 0.10 * _rank_shown) * (1.0 - 0.22 * entr) * (1.0 + after * dt * 14.0)
	if disc > 0.0:
		beam_width = 1.25
	_put_beam(before_col.lerp(DS.INK, maxf(after, disc)), beam_gain, beam_width)

	# The squares.
	_motes_mat.set_shader_parameter("u_t", tv)
	_motes_mat.set_shader_parameter("u_impact_t", t_i)
	_motes_mat.set_shader_parameter("u_clock", _idle_clock)
	_motes_mat.set_shader_parameter("u_idle", 1.0 - wake)
	_motes_mat.set_shader_parameter("u_gather", wake * (0.85 + 0.15 * tell))
	_motes_mat.set_shader_parameter("u_pull", 1.0 + 0.9 * tell + 1.6 * entr)
	_motes_mat.set_shader_parameter("u_tier_k", rarity_k)
	_motes_mat.set_shader_parameter("u_drift", lerpf(0.45, 0.7, wake))
	_motes_mat.set_shader_parameter("u_rain", (wake * 0.45 * (1.0 - after) + disc) if _first else 0.0)
	_motes_mat.set_shader_parameter("u_gain", lerpf(0.42, 1.2, wake) + 0.4 * _decay(dt, 0.2))

	if _key != null:
		_key.light_energy = KEY_ENERGY * (1.0 + 0.55 * after * _decay(t - t_i, 0.14))

	# What the caller applies to the camera and the creature.
	var approach: float = lerpf(APPROACH_FAR, 1.04, smoothstep(0.0, maxf(0.1, t_i), t))
	_cam_gain = (approach if t < t_i else kick_gain(dt, _rank)) * (1.0 - 0.10 * disc)
	_cam_roll = (0.010 + 0.004 * rank_f) * _decay(dt, 0.12) * sin(dt * 58.0) + 0.004 * name_hit * sin((t - t_n) * 70.0)
	_cam_pitch = 0.09 * disc
	_pop = pop_scale(dt, _rank) + (0.06 * _decay(t - t_d, 0.17) * cos((t - t_d) * 15.0) if _first else 0.0)


func _put_room(tint: Color, halo: float, rays: float, flash: float, wash: float) -> void:
	_backdrop_mat.set_shader_parameter("u_tint", tint)
	_backdrop_mat.set_shader_parameter("u_ray_color", _tier_color.lerp(DS.INK, 0.25))
	_backdrop_mat.set_shader_parameter("u_halo", halo)
	_backdrop_mat.set_shader_parameter("u_halo_size", 0.30 + 0.05 * _rank_shown)
	_backdrop_mat.set_shader_parameter("u_rays", rays)
	_backdrop_mat.set_shader_parameter("u_flash", flash)
	_backdrop_mat.set_shader_parameter("u_wash", wash)


func _put_floor(tint: Color, grid: float, pool: float, marks: float, mark_gain: float, shock: float, shock2: float, shock_col: Color) -> void:
	_ground_mat.set_shader_parameter("u_tint", tint)
	_ground_mat.set_shader_parameter("u_grid", grid)
	_ground_mat.set_shader_parameter("u_pool", pool)
	_ground_mat.set_shader_parameter("u_marks", marks)
	_ground_mat.set_shader_parameter("u_mark_gain", mark_gain)
	_ground_mat.set_shader_parameter("u_shock", shock)
	_ground_mat.set_shader_parameter("u_shock2", shock2)
	_ground_mat.set_shader_parameter("u_shock_color", shock_col)


func _put_beam(col: Color, gain: float, width: float) -> void:
	var r: float = maxf(0.3, _extent_m * 0.56) * width
	_beam.visible = gain > 0.004
	_beam.scale = Vector3(r, BEAM_HEIGHT_M, r)
	_beam.position = Vector3(0.0, _foot_y + BEAM_HEIGHT_M * 0.5, 0.0)
	_beam_mat.set_shader_parameter("u_color", col)
	_beam_mat.set_shader_parameter("u_gain", gain)
	_backdrop_mat.set_shader_parameter("u_beam_color", col)
	_backdrop_mat.set_shader_parameter("u_beam", gain * 0.42)
	_backdrop_mat.set_shader_parameter("u_beam_width", 0.05 * width * (1.0 + 0.15 * float(_rank)))


# =============================================================================
# What the caller reads back
# =============================================================================
func get_camera_gain() -> float:
	## The camera's distance, as a share of its resting distance.
	return _cam_gain


func get_camera_roll() -> float:
	return _cam_roll


func get_camera_pitch() -> float:
	return _cam_pitch


func get_pop_scale() -> float:
	return _pop


func get_visual_time() -> float:
	return _visual_t


func get_marks_lit() -> float:
	return _marks


func get_rank() -> int:
	return _rank


func get_own_color() -> Color:
	return _own_color


func get_param(material: String, param: String) -> Variant:
	## One value of one of the stage's four materials: "room", "floor", "beam" or "motes".
	var mat: ShaderMaterial = _backdrop_mat
	match material:
		"floor":
			mat = _ground_mat
		"beam":
			mat = _beam_mat
		"motes":
			mat = _motes_mat
	return mat.get_shader_parameter(param) if mat != null else null


func get_mote_count() -> int:
	return _motes.multimesh.visible_instance_count if _motes != null else 0
