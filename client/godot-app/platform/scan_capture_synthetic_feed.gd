class_name ScanCaptureSyntheticFeed
extends RefCounted
## A drawn camera picture with states, for tests and captures on a machine whose camera cannot
## be opened (no session can answer the macOS camera prompt).
##
## The picture is a desk against a wall and one mug. `scene` says what the mug does:
##   EMPTY   no object in view
##   MOVING  the object drifts around the middle of the frame
##   STEADY  the object comes to rest and stays still
##   DARK    the object rests, the room is too dark to scan
## `advance(dt)` moves it. `get_texture()` is the picture a LaptopCamera shows, `get_frame()` is
## the frame it captures, `get_probe_bytes()` is the small copy the lock reads when there is no
## GPU to read it back from (a headless test).

enum Scene { EMPTY, MOVING, STEADY, DARK }

const DIM: int = 784
## Side of the small picture the probe is averaged from (4 x 4 pixels per probe cell).
const LOW_DIM: int = 96
const PROBE_DIM: int = 24
const DARK_LEVEL: float = 0.13
## Object sprite, as a share of the frame.
const OBJ_W: float = 0.60
const OBJ_H: float = 0.56
## Where the object waits out of view, and how fast it follows its target (per second).
const OFFSCREEN_Y: float = 1.42
const FOLLOW_RATE: float = 9.0

var scene: int = Scene.EMPTY
## Where the object rests, as its centre in frame coordinates 0..1.
var rest: Vector2 = Vector2(0.50, 0.50)
## Side to side shake of a hand held object while it rests, in frame pixels. 0 is a tripod.
var tremor_px: float = 0.0
## What a real sensor adds, applied to the probe only (`get_probe_bytes()`), all off at 0:
## random noise per cell in levels of 255, auto exposure wandering by this share (a slow swing
## and a step every few seconds), mains flicker bands by this share, and white balance
## wandering between warm and cool by this share.
var noise_levels: float = 0.0
var exposure_drift: float = 0.0
var flicker: float = 0.0
var tint_drift: float = 0.0

var _pos: Vector2 = Vector2(0.50, OFFSCREEN_Y)
var _t: float = 0.0
var _dark: bool = false
var _dirty: bool = true
## The drawing is the same for every feed, so it is painted once per run.
static var _bg: Image = null
static var _bg_dark: Image = null
static var _obj: Image = null
static var _obj_dark: Image = null
static var _bg_low: Image = null
static var _bg_low_dark: Image = null
static var _obj_low: Image = null
static var _obj_low_dark: Image = null
var _frame: Image = null
var _low: Image = null
var _tex: ImageTexture = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	_build_art()
	_rng.seed = 20261210
	_pos = Vector2(rest.x, OFFSCREEN_Y)
	_frame = Image.create(DIM, DIM, false, Image.FORMAT_RGBA8)
	_low = Image.create(LOW_DIM, LOW_DIM, false, Image.FORMAT_RGBA8)
	_compose()
	_tex = ImageTexture.create_from_image(_frame)


func set_scene(next: int) -> void:
	scene = next
	var want_dark: bool = scene == Scene.DARK
	if want_dark != _dark:
		_dark = want_dark
		_dirty = true


func snap() -> void:
	## Puts the object where its scene wants it at once (no travel). For stills.
	_pos = _target()
	_dirty = true
	_refresh()


func advance(dt: float) -> bool:
	## Moves the object. Returns true when the picture changed.
	_t += dt
	var target: Vector2 = _target()
	var before: Vector2 = _pos
	if scene == Scene.MOVING:
		_pos = _pos.lerp(target, clampf(dt * FOLLOW_RATE * 1.6, 0.0, 1.0))
	elif _pos.distance_to(target) * float(DIM) < 0.5:
		_pos = target
	else:
		_pos = _pos.lerp(target, clampf(dt * FOLLOW_RATE, 0.0, 1.0))
	if not _pos.is_equal_approx(before):
		_dirty = true
	return _refresh()


func get_texture() -> ImageTexture:
	return _tex


func get_frame() -> Image:
	## The current picture as RGB8, the format a camera frame is captured in.
	var out: Image = _frame.duplicate() as Image
	out.convert(Image.FORMAT_RGB8)
	return out


func get_probe_bytes() -> PackedByteArray:
	## PROBE_DIM x PROBE_DIM cells, 4 bytes each, every cell the mean of its part of the picture.
	var small: Image = _low.duplicate() as Image
	small.shrink_x2()
	small.shrink_x2()
	var out: PackedByteArray = small.get_data()
	if noise_levels > 0.0 or exposure_drift > 0.0 or flicker > 0.0 or tint_drift > 0.0:
		_trouble(out)
	return out


func _trouble(bytes: PackedByteArray) -> void:
	## Sensor trouble on the probe: see `noise_levels`, `exposure_drift`, `flicker`, `tint_drift`.
	var step: float = 1.0 if int(_t / 3.5) % 2 == 0 else -1.0
	var gain: float = 1.0 + exposure_drift * (0.6 * sin(_t * TAU / 5.0) + 0.4 * step)
	var warm: float = tint_drift * sin(_t * TAU / 7.0)
	for y in range(PROBE_DIM):
		var band: float = 1.0 + flicker * sin((float(y) / float(PROBE_DIM)) * TAU * 3.0 + _t * 11.0)
		for x in range(PROBE_DIM):
			var o: int = (y * PROBE_DIM + x) * 4
			bytes[o] = clampi(roundi(float(bytes[o]) * gain * band * (1.0 + warm) + _rng.randf_range(-noise_levels, noise_levels)), 0, 255)
			bytes[o + 1] = clampi(roundi(float(bytes[o + 1]) * gain * band + _rng.randf_range(-noise_levels, noise_levels)), 0, 255)
			bytes[o + 2] = clampi(roundi(float(bytes[o + 2]) * gain * band * (1.0 - warm) + _rng.randf_range(-noise_levels, noise_levels)), 0, 255)


func get_object_rect() -> Rect2:
	## Where the object (body and handle) is drawn right now, in frame coordinates 0..1. It may
	## lie outside the frame.
	return Rect2(_pos + Vector2(OBJ_W * (0.04 - 0.5), OBJ_H * (0.07 - 0.5)), Vector2(OBJ_W * 0.89, OBJ_H * 0.86))


func is_object_in_view() -> bool:
	return get_object_rect().intersects(Rect2(0.0, 0.0, 1.0, 1.0))


func _target() -> Vector2:
	match scene:
		Scene.MOVING:
			return rest + Vector2(0.15 * sin(_t * 2.9), 0.09 * sin(_t * 4.1 + 1.0))
		Scene.STEADY, Scene.DARK:
			if tremor_px > 0.0:
				return rest + Vector2(sin(_t * 31.0), cos(_t * 23.0)) * (tremor_px / float(DIM))
			return rest
		_:
			return Vector2(rest.x, OFFSCREEN_Y)


func _refresh() -> bool:
	if not _dirty:
		return false
	_compose()
	if _tex != null:
		_tex.update(_frame)
	return true


func _compose() -> void:
	_dirty = false
	_frame.blit_rect(_bg_dark if _dark else _bg, Rect2i(0, 0, DIM, DIM), Vector2i.ZERO)
	_low.blit_rect(_bg_low_dark if _dark else _bg_low, Rect2i(0, 0, LOW_DIM, LOW_DIM), Vector2i.ZERO)
	if _pos.y - OBJ_H * 0.5 >= 1.0:
		return
	var spr: Image = _obj_dark if _dark else _obj
	var at := Vector2i((_pos * float(DIM) - Vector2(spr.get_size()) * 0.5).round())
	_frame.blend_rect(spr, Rect2i(Vector2i.ZERO, spr.get_size()), at)
	var spr_low: Image = _obj_low_dark if _dark else _obj_low
	var at_low := Vector2i((_pos * float(LOW_DIM) - Vector2(spr_low.get_size()) * 0.5).round())
	_low.blend_rect(spr_low, Rect2i(Vector2i.ZERO, spr_low.get_size()), at_low)


# =============================================================================
# The drawing: built once, small, then scaled
# =============================================================================
static func _build_art() -> void:
	if _bg != null:
		return
	_bg = _paint(392, 392, false)
	_bg.resize(DIM, DIM, Image.INTERPOLATE_CUBIC)
	_bg_low = _paint(LOW_DIM, LOW_DIM, false)
	var ow: int = int(roundf(OBJ_W * float(DIM)))
	var oh: int = int(roundf(OBJ_H * float(DIM)))
	_obj = _paint(ow, oh, true)
	_obj_low = _paint(int(roundf(OBJ_W * float(LOW_DIM))), int(roundf(OBJ_H * float(LOW_DIM))), true)
	_bg_dark = _darkened(_bg)
	_bg_low_dark = _darkened(_bg_low)
	_obj_dark = _darkened(_obj)
	_obj_low_dark = _darkened(_obj_low)


static func _darkened(src: Image) -> Image:
	var out: Image = src.duplicate() as Image
	out.adjust_bcs(DARK_LEVEL, 1.0, 0.8)
	return out


static func _paint(w: int, h: int, object: bool) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var v: float = (float(y) + 0.5) / float(h)
		for x in range(w):
			var u: float = (float(x) + 0.5) / float(w)
			img.set_pixel(x, y, _object_color(u, v) if object else _room_color(u, v))
	return img


static func _room_color(u: float, v: float) -> Color:
	## A wall with soft window light from the upper left, a shelf on the right, a wooden desk.
	var wall := Color(0.74, 0.71, 0.66).lerp(Color(0.60, 0.57, 0.53), v)
	var glow: float = clampf(1.0 - Vector2(u - 0.16, (v - 0.14) * 1.3).length() / 0.62, 0.0, 1.0)
	wall = wall.lerp(Color(0.90, 0.87, 0.80), glow * glow * 0.55)
	if u > 0.80 and v > 0.20 and v < 0.26:
		wall = Color(0.33, 0.27, 0.22)
	elif u > 0.84 and u < 0.95 and v > 0.07 and v < 0.20:
		wall = Color(0.26, 0.38, 0.36).lerp(Color(0.20, 0.30, 0.29), (v - 0.07) / 0.13)
	var desk_top: float = 0.77
	if v > desk_top:
		var k: float = (v - desk_top) / (1.0 - desk_top)
		var wood := Color(0.47, 0.34, 0.24).lerp(Color(0.35, 0.25, 0.18), k)
		var grain: float = 0.03 * sin(u * 46.0 + sin(v * 31.0) * 1.7)
		return Color(wood.r + grain, wood.g + grain * 0.8, wood.b + grain * 0.6, 1.0)
	var shade: float = clampf((v - (desk_top - 0.05)) / 0.05, 0.0, 1.0)
	return wall.lerp(Color(0.44, 0.40, 0.36), shade * 0.5)


static func _object_color(u: float, v: float) -> Color:
	## A glazed mug: body, rim, inside, handle, one highlight, a soft shadow on the desk.
	var px: float = (u - 0.35) / 0.31
	var py: float = (v - 0.50) / 0.43
	var body_d: float = pow(absf(px), 5.0) + pow(absf(py), 5.0)
	var hx: float = (u - 0.72) / 0.21
	var hy: float = (v - 0.50) / 0.25
	var ring: float = hx * hx + hy * hy
	if body_d <= 1.0:
		var lit: float = 0.66 + 0.34 * (1.0 - clampf(absf(px + 0.32) * 1.1, 0.0, 1.0))
		var col := Color(0.80 * lit, 0.33 * lit, 0.22 * lit)
		if py < -0.80:
			# The rim and the dark inside of the mug.
			var rim: float = clampf((py + 1.0) / 0.2, 0.0, 1.0)
			col = Color(0.30, 0.13, 0.10).lerp(Color(0.88, 0.47, 0.34), rim)
		elif absf(px + 0.56) < 0.07 and py > -0.62 and py < 0.56:
			col = col.lerp(Color(1.0, 0.93, 0.88), 0.6)
		elif py > 0.72:
			col = col.darkened(0.22 * clampf((py - 0.72) / 0.28, 0.0, 1.0))
		var edge: float = clampf((1.0 - body_d) / 0.10, 0.0, 1.0)
		return Color(col.r, col.g, col.b, edge)
	if ring <= 1.0 and ring >= 0.40 and u > 0.60:
		var band: float = minf(1.0 - ring, ring - 0.40) / 0.08
		var hl: float = 0.80 + 0.20 * clampf(1.0 - absf(hy + 0.3), 0.0, 1.0)
		return Color(0.66 * hl, 0.27 * hl, 0.18 * hl, clampf(band, 0.0, 1.0))
	var sx: float = (u - 0.42) / 0.40
	var sy: float = (v - 0.945) / 0.05
	var sh: float = clampf(1.0 - (sx * sx + sy * sy), 0.0, 1.0)
	return Color(0.12, 0.09, 0.07, sh * 0.42)
