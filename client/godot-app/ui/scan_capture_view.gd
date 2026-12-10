# ui-system: unified
class_name ScanCaptureView
extends Control
## The camera stage of the scan screen: the live picture and everything that shows the lock.
##
## One light does all the telling. While the camera searches, two short azure runs circle the
## edge of the picture, the edge marks rise as they pass, and the brackets rest on the frame. When an object is shown the brackets close
## on it and the run circles the object. While it is held steady the run grows into a ring that
## fills around the object, and the picture outside the ring dims. Marks along the four edges
## rise where the camera sees change, so the edges react to what is really in front of the lens.
## The middle of the picture is never drawn over.
##
## The scan screen feeds this view from ScanCaptureSignal every frame (`show_signal`) and calls
## `step(dt)`. Nothing here decides anything: it draws what the signal measured.

const DS = preload("res://ui/design_system.gd")
const SignalCls = preload("res://platform/scan_capture_signal.gd")

enum Phase { STARTING, SEARCHING, FOUND, LOCKING, CAPTURED }

## Room kept under the picture for the row of mode buttons.
const BOTTOM_RESERVE: float = float(DS.SPACE_XL + DS.BTN_H_SM + DS.SPACE_MD)
const SIDE_MIN: float = 180.0
const SIDE_MAX: float = 640.0
## How far inside the picture the brackets rest while searching, and how far they breathe.
const REST_INSET: float = 20.0
const BREATH_PX: float = 6.0
const BREATH_S: float = 2.8
## Seconds for the run to circle the frame while searching, and the object once found.
const RUN_LAP_SEARCH_S: float = 3.2
const RUN_LAP_FOUND_S: float = 1.3
const RUN_LEN: float = 0.12
## How far from a run (in laps) the edge marks still rise to meet it.
const RIPPLE_REACH: float = 0.06
## Where on the box the ring starts to fill (0 is the top left corner, 0.125 the top middle).
const RING_START: float = 0.125
## How quickly the brackets follow their target (per second), and the edge marks theirs.
const BOX_RATE: float = 13.0
const MARK_RATE: float = 14.0
const DIM_FOUND: float = 0.30
const DIM_LOCKED: float = 0.52
const TAG_H: float = 24.0
const PROMPT_H: float = 32.0

var phase: int = Phase.STARTING
var picture: Texture2D = null
var mirrored: bool = true
var lock_progress: float = 0.0
## A problem prompt (too dark, moving) shows the amber pip instead of the signal one.
var prompt_is_problem: bool = false
## How long the last draw of this overlay took, in microseconds (for the cost measurement).
var last_draw_usec: int = 0

var _subject: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)
var _box: Rect2 = Rect2()
var _box_ready: bool = false
var _dim: float = 0.0
var _run: float = 0.0
var _clock: float = 0.0
var _flash: float = 0.0
var _snap: float = 0.0
var _col_marks: PackedFloat32Array = PackedFloat32Array()
var _row_marks: PackedFloat32Array = PackedFloat32Array()
var _col_target: PackedFloat32Array = PackedFloat32Array()
var _row_target: PackedFloat32Array = PackedFloat32Array()
var _tag: String = ""
var _tag_w: float = 0.0
var _prompt: String = ""
var _prompt_w: float = 0.0
var _pct_shown: int = -1


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var n: int = SignalCls.GRID
	_col_marks.resize(n)
	_row_marks.resize(n)
	_col_target.resize(n)
	_row_target.resize(n)


# =============================================================================
# Layout
# =============================================================================
func get_live_rect() -> Rect2:
	## The square the live picture fills, in this control's coordinates.
	return live_rect_for(size)


static func live_rect_for(region: Vector2) -> Rect2:
	var m: float = float(DS.MARGIN)
	var side: float = clampf(minf(region.x - m * 2.0, region.y - m - BOTTOM_RESERVE), SIDE_MIN, SIDE_MAX)
	side = floorf(side / 4.0) * 4.0
	return Rect2(roundf(region.x * 0.5 - side * 0.5), m, side, side)


func get_box_rect() -> Rect2:
	## Where the brackets are right now, in this control's coordinates.
	return _box if _box_ready else _rest_box(get_live_rect())


func get_subject_px() -> Rect2:
	## The box the signal reports around the object, as drawn (mirrored like the picture).
	return _subject_px(get_live_rect())


func get_tag_text() -> String:
	return _tag


func get_prompt_text() -> String:
	return _prompt


func get_tag_rect() -> Rect2:
	if _tag.is_empty():
		return Rect2()
	var live := get_live_rect()
	return Rect2(roundf(live.get_center().x - _tag_w * 0.5), live.position.y + float(DS.SPACE_MD), _tag_w, TAG_H)


func get_prompt_rect() -> Rect2:
	if _prompt.is_empty():
		return Rect2()
	var live := get_live_rect()
	return Rect2(roundf(live.get_center().x - _prompt_w * 0.5), live.end.y - float(DS.SPACE_MD) - PROMPT_H, _prompt_w, PROMPT_H)


# =============================================================================
# Feeding
# =============================================================================
func show_signal(sig: SignalCls) -> void:
	## Copies what the signal measured. Called every frame while the camera is live.
	lock_progress = sig.lock_progress
	_subject = sig.subject
	match sig.state:
		SignalCls.State.FOUND:
			phase = Phase.FOUND
		SignalCls.State.LOCKING:
			phase = Phase.LOCKING
		_:
			phase = Phase.SEARCHING
	var n: int = SignalCls.GRID
	for i in range(n):
		_col_target[i] = sig.col_marks[i]
		_row_target[i] = sig.row_marks[i]
	prompt_is_problem = sig.hint == SignalCls.Hint.MORE_LIGHT or (sig.state == SignalCls.State.FOUND and sig.lock_progress > 0.02)
	_set_prompt(sig.hint_text())
	match phase:
		Phase.FOUND:
			_set_tag("FOUND")
		Phase.LOCKING:
			var pct: int = int(sig.lock_progress * 20.0) * 5
			if pct != _pct_shown or not _tag.begins_with("LOCKING"):
				_pct_shown = pct
				_set_tag("LOCKING %d%%" % pct)
		_:
			_set_tag("TOO DARK" if sig.hint == SignalCls.Hint.MORE_LIGHT else "SEARCHING")


func show_starting() -> void:
	## No picture yet: the frame is already alive, the run circles it.
	phase = Phase.STARTING
	lock_progress = 0.0
	_subject = Rect2(0.0, 0.0, 1.0, 1.0)
	_col_target.fill(0.0)
	_row_target.fill(0.0)
	prompt_is_problem = false
	_set_tag("")
	_set_prompt("")


func show_captured(subject: Rect2) -> void:
	## The photo is taken: the brackets shut on the object and the ring is whole.
	phase = Phase.CAPTURED
	lock_progress = 1.0
	_subject = subject
	_snap = 1.0
	prompt_is_problem = false
	_set_tag("CAPTURED")
	_set_prompt("")


func set_flash(a: float) -> void:
	_flash = a
	queue_redraw()


func reset_motion() -> void:
	## Puts the brackets back on the frame at once (the stage has just opened).
	_box_ready = false
	_dim = 0.0
	_snap = 0.0
	_flash = 0.0
	_col_marks.fill(0.0)
	_row_marks.fill(0.0)


func step(dt: float) -> void:
	## Moves everything that eases: the brackets, the dim, the run, the edge marks.
	_clock += dt
	var live := get_live_rect()
	var target: Rect2 = _target_box(live)
	if not _box_ready:
		_box = target
		_box_ready = true
	else:
		var k: float = 1.0 - exp(-dt * BOX_RATE)
		_box = Rect2(_box.position.lerp(target.position, k), _box.size.lerp(target.size, k))
	var dim_target: float = 0.0
	if phase == Phase.FOUND:
		dim_target = DIM_FOUND
	elif phase == Phase.LOCKING or phase == Phase.CAPTURED:
		dim_target = lerpf(DIM_FOUND, DIM_LOCKED, lock_progress)
	_dim = lerpf(_dim, dim_target, 1.0 - exp(-dt * 10.0))
	_snap = maxf(0.0, _snap - dt / DS.T_SLOW)
	var lap: float = RUN_LAP_FOUND_S if phase == Phase.FOUND else RUN_LAP_SEARCH_S
	_run = fposmod(_run + dt / lap, 1.0)
	var mk: float = 1.0 - exp(-dt * MARK_RATE)
	for i in range(_col_marks.size()):
		_col_marks[i] = lerpf(_col_marks[i], _col_target[i], mk)
		_row_marks[i] = lerpf(_row_marks[i], _row_target[i], mk)
	queue_redraw()


func _set_tag(text: String) -> void:
	if text == _tag:
		return
	_tag = text
	_tag_w = 0.0 if text.is_empty() else ceilf(DS.text_size(text, DS.Type.CAPTION).x + float(DS.SPACE_MD) * 2.0)


func _set_prompt(text: String) -> void:
	if text == _prompt:
		return
	_prompt = text
	_prompt_w = 0.0 if text.is_empty() else ceilf(DS.text_size(text, DS.Type.LABEL).x + float(DS.SPACE_MD) * 2.0 + float(DS.SPACE_LG))


func _rest_box(live: Rect2) -> Rect2:
	return live.grow(-REST_INSET)


func _subject_px(live: Rect2) -> Rect2:
	var s: Rect2 = _subject
	var x: float = (1.0 - s.position.x - s.size.x) if mirrored else s.position.x
	var px := Rect2(live.position + Vector2(x, s.position.y) * live.size, s.size * live.size)
	# Kept a little inside the picture so the ring never rides the frame line.
	var inner: Rect2 = live.grow(-float(DS.SPACE_SM))
	return px.intersection(inner) if px.intersects(inner) else inner


func _target_box(live: Rect2) -> Rect2:
	match phase:
		Phase.FOUND:
			return _subject_px(live)
		Phase.LOCKING:
			return _subject_px(live).grow(-6.0 * lock_progress)
		Phase.CAPTURED:
			return _subject_px(live).grow(-6.0)
		_:
			var breath: float = 0.5 - 0.5 * cos(_clock * TAU / BREATH_S)
			return _rest_box(live).grow(-BREATH_PX * breath)


# =============================================================================
# Drawing
# =============================================================================
func _draw() -> void:
	var t0: int = Time.get_ticks_usec()
	_paint()
	last_draw_usec = Time.get_ticks_usec() - t0


func _paint() -> void:
	if size.x < 120.0 or size.y < 160.0:
		return
	var live := get_live_rect()
	var box: Rect2 = get_box_rect()
	box = Rect2(box.position.round(), box.size.round())

	# 1. The picture, mirrored like a mirror. A plate until the first frame arrives.
	if picture != null:
		var w: float = -live.size.x if mirrored else live.size.x
		draw_texture_rect(picture, Rect2(live.position, Vector2(w, live.size.y)), false)
	else:
		DS.draw_plate(self, live, DS.PLATE_HI)

	# 2. Everything outside the box recedes once an object is found.
	if _dim > 0.004:
		DS.draw_letterbox(self, live, box, DS.alpha(DS.INK_ON_SIGNAL, _dim))

	# 3. Edge marks: one per probe column and row, rising where the camera sees change.
	_draw_marks(live, phase == Phase.STARTING or phase == Phase.SEARCHING)

	# 4. The light: a run on the frame, a run on the object, then the ring.
	var key: Color = DS.alpha(DS.INK_ON_SIGNAL, 0.55)
	if phase == Phase.STARTING or phase == Phase.SEARCHING:
		_draw_run(live.grow(-2.0), _run, 1.0, key)
		_draw_run(live.grow(-2.0), _run + 0.5, 1.0, key)
	elif phase == Phase.FOUND:
		_draw_span(box, 0.0, 1.0, DS.alpha(DS.INK, 0.30), 1.0)
		_draw_run(box, _run, 1.0 - lock_progress, key)
		if lock_progress > 0.004:
			_draw_ring(box, lock_progress, key)
	else:
		_draw_span(box, 0.0, 1.0, DS.alpha(DS.INK, 0.30), 1.0)
		_draw_ring(box, lock_progress, key)

	# 5. Brackets: neutral while searching, bright once they hold the object.
	var holding: bool = phase == Phase.FOUND or phase == Phase.LOCKING or phase == Phase.CAPTURED
	var leg: float = clampf(minf(box.size.x, box.size.y) * 0.12, 16.0, 36.0)
	if phase == Phase.CAPTURED:
		leg = lerpf(leg, minf(box.size.x, box.size.y) * 0.5, 1.0 - _snap)
	_draw_brackets(box, leg, DS.INK if holding else DS.alpha(DS.INK, 0.72), key)

	# 6. The shutter flash, then the two plates.
	if _flash > 0.004:
		draw_rect(live, DS.alpha(DS.INK, _flash), true)
	if not _tag.is_empty():
		var tr := get_tag_rect()
		DS.draw_plate(self, tr)
		DS.draw_text(self, tr, _tag, DS.Type.CAPTION, DS.SIGNAL if holding else DS.INK_2, HORIZONTAL_ALIGNMENT_CENTER)
	if not _prompt.is_empty():
		var pr := get_prompt_rect()
		DS.draw_plate(self, pr)
		var pip: Color = DS.SEM_BREAK if prompt_is_problem else (DS.SIGNAL if holding else DS.INK_3)
		DS.draw_pip(self, Vector2(pr.position.x + float(DS.SPACE_MD) + 4.0, pr.get_center().y), 8.0, pip)
		var text_rect := Rect2(pr.position.x + float(DS.SPACE_MD) + float(DS.SPACE_LG), pr.position.y, pr.size.x - float(DS.SPACE_MD) * 2.0 - float(DS.SPACE_LG), pr.size.y)
		DS.draw_text(self, text_rect, _prompt, DS.Type.LABEL, DS.INK)


func _draw_marks(live: Rect2, ripple: bool) -> void:
	## One mark per probe column and row on each of the four edges. A mark rises where the
	## signal reports change in its column or row, and, while searching, as a run passes it.
	var n: int = _col_marks.size()
	if n <= 0:
		return
	var key: Color = DS.alpha(DS.INK_ON_SIGNAL, 0.40)
	var idle: Color = DS.alpha(DS.INK, 0.34)
	for i in range(n):
		var u: float = (float(i) + 0.5) / float(n)
		var cm: float = clampf(_col_marks[(n - 1 - i) if mirrored else i] * 2.2, 0.0, 1.0)
		var rm: float = clampf(_row_marks[i] * 2.2, 0.0, 1.0)
		var along: float = roundf(u * live.size.x)
		var x: float = live.position.x + along
		var y: float = live.position.y + along
		var half: float = 1.0
		# Top, right, bottom, left: where each mark sits on the lap the runs travel.
		var top: float = maxf(cm, _ripple(u * 0.25) if ripple else 0.0)
		var right: float = maxf(rm, _ripple(0.25 + u * 0.25) if ripple else 0.0)
		var bottom: float = maxf(cm, _ripple(0.5 + (1.0 - u) * 0.25) if ripple else 0.0)
		var left: float = maxf(rm, _ripple(0.75 + (1.0 - u) * 0.25) if ripple else 0.0)
		var t_len: float = 4.0 + roundf(10.0 * top)
		var r_len: float = 4.0 + roundf(10.0 * right)
		var b_len: float = 4.0 + roundf(10.0 * bottom)
		var l_len: float = 4.0 + roundf(10.0 * left)
		draw_rect(Rect2(x - half - 1.0, live.position.y, 4.0, t_len + 1.0), key, true)
		draw_rect(Rect2(x - half, live.position.y, 2.0, t_len), idle.lerp(DS.SIGNAL, top), true)
		draw_rect(Rect2(x - half - 1.0, live.end.y - b_len - 1.0, 4.0, b_len + 1.0), key, true)
		draw_rect(Rect2(x - half, live.end.y - b_len, 2.0, b_len), idle.lerp(DS.SIGNAL, bottom), true)
		draw_rect(Rect2(live.position.x, y - half - 1.0, l_len + 1.0, 4.0), key, true)
		draw_rect(Rect2(live.position.x, y - half, l_len, 2.0), idle.lerp(DS.SIGNAL, left), true)
		draw_rect(Rect2(live.end.x - r_len - 1.0, y - half - 1.0, r_len + 1.0, 4.0), key, true)
		draw_rect(Rect2(live.end.x - r_len, y - half, r_len, 2.0), idle.lerp(DS.SIGNAL, right), true)


func _ripple(lap: float) -> float:
	## How strongly a mark at `lap` answers the nearest of the two runs: 1 under it, 0 beyond
	## RIPPLE_REACH. The marks just behind the head rise, the ones ahead stay down.
	var d: float = fposmod(_run - lap, 0.5)
	if d > RUN_LEN + RIPPLE_REACH:
		return 0.0
	if d <= RUN_LEN:
		return 0.85
	return 0.85 * (1.0 - (d - RUN_LEN) / RIPPLE_REACH)


func _draw_run(box: Rect2, head: float, strength: float, key: Color) -> void:
	## The travelling light: a bright head and a tail that thins out behind it.
	if strength <= 0.01:
		return
	_draw_span(box, head - RUN_LEN, head, DS.alpha(key, key.a * strength), 6.0)
	_draw_span(box, head - RUN_LEN, head - RUN_LEN * 0.6, DS.alpha(DS.SIGNAL, 0.30 * strength), 4.0)
	_draw_span(box, head - RUN_LEN * 0.6, head - RUN_LEN * 0.25, DS.alpha(DS.SIGNAL, 0.65 * strength), 4.0)
	_draw_span(box, head - RUN_LEN * 0.25, head, DS.alpha(DS.SIGNAL_HI, strength), 4.0)


func _draw_ring(box: Rect2, progress: float, key: Color) -> void:
	## The lock: a trace around the object that fills from the top middle, clockwise.
	var p: float = clampf(progress, 0.0, 1.0)
	if p <= 0.0:
		return
	_draw_span(box, RING_START, RING_START + p, key, 6.0)
	_draw_span(box, RING_START, RING_START + p, DS.SIGNAL, 4.0)
	if p < 1.0:
		var head: Vector2 = perimeter_point(box, RING_START + p)
		DS.draw_pip(self, head, 12.0, key)
		DS.draw_pip(self, head, 8.0, DS.SIGNAL_HI)


func _draw_span(box: Rect2, from: float, to: float, col: Color, px: float) -> void:
	## A stroke along the edge of box from `from` to `to`, both in laps (0 is the top left
	## corner, clockwise). Split at the corners into four straight rectangles at most.
	if to <= from or box.size.x < 2.0 or box.size.y < 2.0:
		return
	var a: float = from
	var b: float = minf(to, from + 1.0)
	var shift: float = floorf(a)
	a -= shift
	b -= shift
	var half: float = px * 0.5
	for lap in range(2):
		for side in range(4):
			var s0: float = float(lap) + float(side) * 0.25
			var lo: float = maxf(a, s0)
			var hi: float = minf(b, s0 + 0.25)
			if hi <= lo:
				continue
			var u0: float = (lo - s0) * 4.0
			var u1: float = (hi - s0) * 4.0
			match side:
				0:
					draw_rect(Rect2(box.position.x + box.size.x * u0 - half, box.position.y - half, box.size.x * (u1 - u0) + px, px), col, true)
				1:
					draw_rect(Rect2(box.end.x - half, box.position.y + box.size.y * u0 - half, px, box.size.y * (u1 - u0) + px), col, true)
				2:
					draw_rect(Rect2(box.end.x - box.size.x * u1 - half, box.end.y - half, box.size.x * (u1 - u0) + px, px), col, true)
				_:
					draw_rect(Rect2(box.position.x - half, box.end.y - box.size.y * u1 - half, px, box.size.y * (u1 - u0) + px), col, true)


static func perimeter_point(box: Rect2, laps: float) -> Vector2:
	## The point `laps` of the way around box, clockwise from its top left corner.
	var t: float = fposmod(laps, 1.0) * 4.0
	if t < 1.0:
		return Vector2(box.position.x + box.size.x * t, box.position.y)
	if t < 2.0:
		return Vector2(box.end.x, box.position.y + box.size.y * (t - 1.0))
	if t < 3.0:
		return Vector2(box.end.x - box.size.x * (t - 2.0), box.end.y)
	return Vector2(box.position.x, box.end.y - box.size.y * (t - 3.0))


func _draw_brackets(box: Rect2, leg: float, col: Color, key: Color) -> void:
	for pass_i in range(2):
		var c: Color = key if pass_i == 0 else col
		var w: float = 5.0 if pass_i == 0 else 3.0
		var ext: float = 1.0 if pass_i == 0 else 0.0
		var half: float = w * 0.5
		for sx in range(2):
			for sy in range(2):
				var cx: float = box.position.x + float(sx) * box.size.x
				var cy: float = box.position.y + float(sy) * box.size.y
				var hx: float = cx - half if sx == 0 else cx - leg - ext + half
				var vy: float = cy - half if sy == 0 else cy - leg - ext + half
				draw_rect(Rect2(hx, cy - half, leg + ext, w), c, true)
				draw_rect(Rect2(cx - half, vy, w, leg + ext), c, true)
