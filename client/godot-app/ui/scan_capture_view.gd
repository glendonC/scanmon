# ui-system: unified
class_name ScanCaptureView
extends Control
## The camera stage of the scan screen: the live picture and everything that shows the lock.
##
## Built to be read from across a room, with the middle of the picture never drawn over.
##   Searching  two thick glowing runs circle the edge of the picture, the edge marks rise as
##              they pass, and big brackets breathe on the frame.
##   Found      the brackets fly in from the frame to the object, overshoot once and settle;
##              the room outside them dims and the edges show where the object is.
##   Locking    a thick glowing ring fills around the object, the room drops further, and the
##              percentage counts in large numerals beside the box.
##   Captured   the ring is whole (the flash, the shutter and the stamp are drawn by the
##              hand-off layer, which outlives this screen).
## The edge marks are an instrument: one per probe column and row, standing tall where the
## camera really sees change, with a bar on each edge spanning the object.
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
## They rest near the frame so that finding an object makes them fly in from the edges.
const REST_INSET: float = 36.0
const BREATH_PX: float = 12.0
const BREATH_S: float = 2.4
## Seconds for the runs to circle the frame while searching, and the object once found.
const RUN_LAP_SEARCH_S: float = 2.8
const RUN_LAP_FOUND_S: float = 1.1
const RUN_LEN: float = 0.14
## How far from a run (in laps) the edge marks still rise to meet it.
const RIPPLE_REACH: float = 0.07
## Where on the box the ring starts to fill (0 is the top left corner, 0.125 the top middle).
const RING_START: float = 0.125
## Stroke of the ring and of the runs, and the two wider, fainter strokes that make the glow.
const STROKE_PX: float = 10.0
const GLOW_NEAR_PX: float = 20.0
const GLOW_FAR_PX: float = 32.0
const GLOW_NEAR_A: float = 0.24
const GLOW_FAR_A: float = 0.10
## The catch: seconds for the brackets to fly from the frame to the object, and how hard they
## overshoot (the "back" ease: 2.4 goes about a sixth past the object before settling).
const CATCH_S: float = 0.34
const CATCH_BACK: float = 2.4
## How quickly the brackets follow the object after the catch (per second), how quickly they
## let go, and how quickly the edge marks move.
const BOX_RATE: float = 18.0
const RELEASE_RATE: float = 9.0
const MARK_RATE: float = 14.0
## How much of the room's light is taken away outside the box: found, and at a full ring.
const DIM_FOUND: float = 0.30
const DIM_LOCKED: float = 0.72
## Edge marks: height at rest and the extra height at full strength.
const MARK_REST: float = 8.0
const MARK_RISE: float = 22.0
const TAG_H: float = 52.0
const PROMPT_H: float = 40.0
const PCT_H: float = 52.0
## The two plates stand this far inside the picture, clear of the edge marks at full height.
## The resting brackets share their rows, so the bracket legs are kept short enough to stop
## LEG_GAP before a plate (see `get_rest_leg`).
const PLATE_INSET: float = MARK_REST + MARK_RISE + 8.0
const LEG_MAX: float = 56.0
const LEG_MIN: float = 20.0
const LEG_GAP: float = 12.0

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
var _catch_from: Rect2 = Rect2()
var _catch_t: float = CATCH_S
var _caught: float = 0.0
var _dark: bool = false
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
var _pct: int = 0
var _pct_w: float = 0.0
## "0%" to "100%", made once so the numerals never build a string while the ring fills.
static var _pct_texts: PackedStringArray = PackedStringArray()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var n: int = SignalCls.GRID
	_col_marks.resize(n)
	_row_marks.resize(n)
	_col_target.resize(n)
	_row_target.resize(n)
	if _pct_texts.is_empty():
		for i in range(101):
			_pct_texts.append("%d%%" % i)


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


func get_rest_rect() -> Rect2:
	## Where the brackets rest while searching, before they breathe inward by BREATH_PX.
	return _rest_box(get_live_rect())


func get_rest_leg() -> float:
	## The length of a resting bracket leg: as long as fits beside the wider of the two plates.
	var live := get_live_rect()
	var room: float = (live.size.x - 2.0 * (REST_INSET + BREATH_PX) - maxf(_tag_w, _prompt_w)) * 0.5 - LEG_GAP
	return clampf(room, LEG_MIN, LEG_MAX)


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


func get_percent_text() -> String:
	## The large numerals beside the box, or "" while the ring is empty.
	return _pct_texts[_pct] if _shows_percent() else ""


func is_catching() -> bool:
	## True while the brackets are still flying in to an object that was just found.
	return _catch_t < CATCH_S


func get_tag_rect() -> Rect2:
	if _tag.is_empty():
		return Rect2()
	var live := get_live_rect()
	return Rect2(roundf(live.get_center().x - _tag_w * 0.5), live.position.y + PLATE_INSET, _tag_w, TAG_H)


func get_prompt_rect() -> Rect2:
	if _prompt.is_empty():
		return Rect2()
	var live := get_live_rect()
	return Rect2(roundf(live.get_center().x - _prompt_w * 0.5), live.end.y - PLATE_INSET - PROMPT_H, _prompt_w, PROMPT_H)


func get_percent_rect() -> Rect2:
	## The numerals sit outside the box so they never cover the object: under its right corner,
	## else over it, else beside it, wherever they clear the two plates and stay in the picture.
	## When the object leaves no room around it they stand next to the state plate.
	if not _shows_percent():
		return Rect2()
	var live := get_live_rect()
	var box: Rect2 = _target_box(live)
	var gap: float = float(DS.SPACE_MD)
	var w: float = _percent_width()
	var inner: Rect2 = live.grow(-float(DS.SPACE_SM))
	var x: float = clampf(box.end.x - w, inner.position.x, inner.end.x - w)
	var tag := get_tag_rect().grow(gap * 0.5)
	var prompt := get_prompt_rect().grow(gap * 0.5)
	var under := Rect2(x, box.end.y + gap, w, PCT_H)
	if inner.encloses(under) and not under.intersects(prompt) and not under.intersects(tag):
		return under
	var over := Rect2(x, box.position.y - gap - PCT_H, w, PCT_H)
	if inner.encloses(over) and not over.intersects(tag) and not over.intersects(prompt):
		return over
	var y: float = clampf(box.end.y - PCT_H, tag.end.y, prompt.position.y - PCT_H)
	var beside := Rect2(box.end.x + gap, y, w, PCT_H)
	if inner.encloses(beside):
		return beside
	beside.position.x = box.position.x - gap - w
	if inner.encloses(beside):
		return beside
	# No room around the box: next to the state plate at the top of the picture.
	var plate := get_tag_rect()
	return Rect2(minf(plate.end.x + gap, inner.end.x - w), plate.position.y, w, PCT_H)


# =============================================================================
# Feeding
# =============================================================================
func show_signal(sig: SignalCls) -> void:
	## Copies what the signal measured. Called every frame while the camera is live.
	var was_holding: bool = phase == Phase.FOUND or phase == Phase.LOCKING
	lock_progress = sig.lock_progress
	_subject = sig.subject
	match sig.state:
		SignalCls.State.FOUND:
			phase = Phase.FOUND
		SignalCls.State.LOCKING:
			phase = Phase.LOCKING
		_:
			phase = Phase.SEARCHING
	if (phase == Phase.FOUND or phase == Phase.LOCKING) and not was_holding:
		_begin_catch()
	var n: int = SignalCls.GRID
	for i in range(n):
		_col_target[i] = sig.col_marks[i]
		_row_target[i] = sig.row_marks[i]
	_dark = sig.hint == SignalCls.Hint.MORE_LIGHT
	prompt_is_problem = _dark or (sig.state == SignalCls.State.FOUND and sig.lock_progress > 0.02)
	_pct = clampi(int(sig.lock_progress * 100.0), 0, 100)
	_set_prompt(sig.hint_text())
	match phase:
		Phase.FOUND:
			_set_tag("FOUND")
		Phase.LOCKING:
			_set_tag("LOCKING")
		_:
			_set_tag("TOO DARK" if _dark else "SEARCHING")


func show_starting() -> void:
	## No picture yet: the frame is already alive, the runs circle it.
	phase = Phase.STARTING
	lock_progress = 0.0
	_pct = 0
	_dark = false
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
	_pct = 100
	_dark = false
	_subject = subject
	_snap = 1.0
	_catch_t = CATCH_S
	prompt_is_problem = false
	_set_tag("CAPTURED")
	_set_prompt("")


func set_flash(a: float) -> void:
	_flash = a
	queue_redraw()


func reset_motion() -> void:
	## Puts the brackets back on the frame at once (the stage has just opened).
	_box_ready = false
	_catch_t = CATCH_S
	_caught = 0.0
	_dim = 0.0
	_snap = 0.0
	_flash = 0.0
	_col_marks.fill(0.0)
	_row_marks.fill(0.0)


func step(dt: float) -> void:
	## Moves everything that eases: the brackets, the dim, the runs, the edge marks.
	_clock += dt
	var live := get_live_rect()
	var target: Rect2 = _target_box(live)
	var holding: bool = phase == Phase.FOUND or phase == Phase.LOCKING or phase == Phase.CAPTURED
	if not _box_ready:
		_box = target
		_box_ready = true
	elif _catch_t < CATCH_S and holding:
		# The catch: from where the brackets were to the object, a sixth too far, then back.
		_catch_t = minf(CATCH_S, _catch_t + dt)
		var u: float = _catch_t / CATCH_S - 1.0
		var k: float = 1.0 + (CATCH_BACK + 1.0) * u * u * u + CATCH_BACK * u * u
		_box = Rect2(_catch_from.position.lerp(target.position, k), _catch_from.size.lerp(target.size, k))
	else:
		_catch_t = CATCH_S
		var k2: float = 1.0 - exp(-dt * (BOX_RATE if holding else RELEASE_RATE))
		_box = Rect2(_box.position.lerp(target.position, k2), _box.size.lerp(target.size, k2))
	var dim_target: float = 0.0
	if holding:
		dim_target = lerpf(DIM_FOUND, DIM_LOCKED, lock_progress)
	_dim = lerpf(_dim, dim_target, 1.0 - exp(-dt * 10.0))
	_snap = maxf(0.0, _snap - dt / DS.T_SLOW)
	_caught = maxf(0.0, _caught - dt / 0.45)
	var lap: float = RUN_LAP_FOUND_S if phase == Phase.FOUND else RUN_LAP_SEARCH_S
	_run = fposmod(_run + dt / lap, 1.0)
	var mk: float = 1.0 - exp(-dt * MARK_RATE)
	for i in range(_col_marks.size()):
		_col_marks[i] = lerpf(_col_marks[i], _col_target[i], mk)
		_row_marks[i] = lerpf(_row_marks[i], _row_target[i], mk)
	queue_redraw()


func _begin_catch() -> void:
	_catch_from = _box if _box_ready else _rest_box(get_live_rect())
	_catch_t = 0.0
	_caught = 1.0


func _shows_percent() -> bool:
	return phase == Phase.LOCKING or (phase == Phase.FOUND and lock_progress > 0.02)


func _percent_width() -> float:
	if _pct_w <= 0.0:
		_pct_w = ceilf(DS.text_size("100%", DS.Type.NUM_XL).x + float(DS.SPACE_LG) * 2.0)
	return _pct_w


func _set_tag(text: String) -> void:
	if text == _tag:
		return
	_tag = text
	_tag_w = 0.0 if text.is_empty() else ceilf(DS.text_size(text, DS.Type.TITLE).x + float(DS.SPACE_XL) * 2.0)


func _set_prompt(text: String) -> void:
	if text == _prompt:
		return
	_prompt = text
	_prompt_w = 0.0 if text.is_empty() else ceilf(DS.text_size(text, DS.Type.HEADING).x + float(DS.SPACE_LG) * 2.0 + float(DS.SPACE_XL))


func _rest_box(live: Rect2) -> Rect2:
	return live.grow(-REST_INSET)


func _subject_px(live: Rect2) -> Rect2:
	var s: Rect2 = _subject
	var x: float = (1.0 - s.position.x - s.size.x) if mirrored else s.position.x
	var px := Rect2(live.position + Vector2(x, s.position.y) * live.size, s.size * live.size)
	# Kept a little inside the picture so the ring never rides the frame line.
	var inner: Rect2 = live.grow(-float(DS.SPACE_LG))
	return px.intersection(inner) if px.intersects(inner) else inner


func _target_box(live: Rect2) -> Rect2:
	match phase:
		Phase.FOUND:
			return _subject_px(live).grow(-8.0 * lock_progress)
		Phase.LOCKING:
			return _subject_px(live).grow(-8.0 * lock_progress)
		Phase.CAPTURED:
			return _subject_px(live).grow(-8.0)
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
	var holding: bool = phase == Phase.FOUND or phase == Phase.LOCKING or phase == Phase.CAPTURED
	var key: Color = DS.alpha(DS.INK_ON_SIGNAL, 0.6)
	var light: Color = DS.SEM_BREAK if _dark else DS.SIGNAL
	var light_hi: Color = DS.SEM_BREAK if _dark else DS.SIGNAL_HI

	# 1. The picture, mirrored like a mirror. A plate until the first frame arrives.
	if picture != null:
		var w: float = -live.size.x if mirrored else live.size.x
		draw_texture_rect(picture, Rect2(live.position, Vector2(w, live.size.y)), false)
	else:
		DS.draw_plate(self, live, DS.PLATE_HI)

	# 2. Everything outside the box recedes once an object is found.
	if _dim > 0.004:
		DS.draw_letterbox(self, live, box, DS.alpha(DS.INK_ON_SIGNAL, _dim))

	# 3. The edge instrument: marks that stand where the camera sees change, and a bar on each
	#    edge spanning the object once it is held.
	_draw_marks(live, not holding, light)
	if holding:
		_draw_extent(live, box, light, key)

	# 4. The light: runs on the frame while searching, then a run and the ring on the object.
	if not holding:
		# The runs travel just inside the edge, so all of their glow falls on the picture.
		var frame: Rect2 = live.grow(-GLOW_FAR_PX * 0.5)
		_draw_run(frame, _run, 1.0, light, light_hi, key)
		_draw_run(frame, _run + 0.5, 1.0, light, light_hi, key)
	else:
		draw_span(self, box, 0.0, 1.0, key, 4.0)
		draw_span(self, box, 0.0, 1.0, DS.alpha(DS.INK, 0.45), 2.0)
		if _caught > 0.004:
			# Caught: the whole box flares once as the brackets land.
			draw_glow_span(self, box, 0.0, 1.0, DS.SIGNAL_HI, STROKE_PX * 0.5, _caught)
		if phase == Phase.FOUND:
			_draw_run(box, _run, 1.0 - lock_progress, light, light_hi, key)
		if lock_progress > 0.004:
			_draw_ring(box, lock_progress, key)

	# 5. Brackets: big and calm on the frame, bright and heavy once they hold the object.
	var leg: float = clampf(minf(box.size.x, box.size.y) * 0.16, 24.0, LEG_MAX) if holding else get_rest_leg()
	if phase == Phase.CAPTURED:
		leg = lerpf(leg, minf(box.size.x, box.size.y) * 0.5, 1.0 - _snap)
	draw_brackets(self, box, leg, DS.INK if holding else DS.alpha(DS.INK, 0.82), key, 6.0 if holding else 4.0)

	# 6. The shutter flash, then the plates.
	if _flash > 0.004:
		draw_rect(live, DS.alpha(DS.INK, _flash), true)
	if not _tag.is_empty():
		var tr := get_tag_rect()
		var tag_col: Color = DS.SEM_BREAK if _dark else (DS.SIGNAL if holding else DS.INK)
		DS.draw_plate(self, tr)
		DS.draw_underline(self, tr, tag_col, 3.0)
		DS.draw_text(self, tr, _tag, DS.Type.TITLE, tag_col, HORIZONTAL_ALIGNMENT_CENTER)
	if not _prompt.is_empty():
		var pr := get_prompt_rect()
		DS.draw_plate(self, pr)
		var pip: Color = DS.SEM_BREAK if prompt_is_problem else (DS.SIGNAL if holding else DS.INK_3)
		DS.draw_pip(self, Vector2(pr.position.x + float(DS.SPACE_LG) + 5.0, pr.get_center().y), 10.0, pip)
		var text_rect := Rect2(pr.position.x + float(DS.SPACE_LG) + float(DS.SPACE_XL), pr.position.y, pr.size.x - float(DS.SPACE_LG) * 2.0 - float(DS.SPACE_XL), pr.size.y)
		DS.draw_text(self, text_rect, _prompt, DS.Type.HEADING, DS.INK)
	if _shows_percent():
		var cr := get_percent_rect()
		DS.draw_plate(self, cr)
		DS.draw_underline(self, cr, DS.SEM_BREAK if phase == Phase.FOUND else DS.SIGNAL, 3.0)
		DS.draw_text(self, cr, _pct_texts[_pct], DS.Type.NUM_XL, DS.INK if phase == Phase.FOUND else DS.SIGNAL_HI, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_marks(live: Rect2, ripple: bool, light: Color) -> void:
	## One mark per probe column and row on each of the four edges. A mark stands up where the
	## signal reports change in its column or row, and, while searching, as a run passes it.
	var n: int = _col_marks.size()
	if n <= 0:
		return
	var key: Color = DS.alpha(DS.INK_ON_SIGNAL, 0.5)
	var idle: Color = DS.alpha(DS.INK, 0.42)
	for i in range(n):
		var u: float = (float(i) + 0.5) / float(n)
		var cm: float = clampf(_col_marks[(n - 1 - i) if mirrored else i] * 2.4, 0.0, 1.0)
		var rm: float = clampf(_row_marks[i] * 2.4, 0.0, 1.0)
		var along: float = roundf(u * live.size.x)
		var x: float = live.position.x + along
		var y: float = live.position.y + along
		# Top, right, bottom, left: where each mark sits on the lap the runs travel.
		var top: float = maxf(cm, _ripple(u * 0.25) if ripple else 0.0)
		var right: float = maxf(rm, _ripple(0.25 + u * 0.25) if ripple else 0.0)
		var bottom: float = maxf(cm, _ripple(0.5 + (1.0 - u) * 0.25) if ripple else 0.0)
		var left: float = maxf(rm, _ripple(0.75 + (1.0 - u) * 0.25) if ripple else 0.0)
		var t_len: float = MARK_REST + roundf(MARK_RISE * top)
		var r_len: float = MARK_REST + roundf(MARK_RISE * right)
		var b_len: float = MARK_REST + roundf(MARK_RISE * bottom)
		var l_len: float = MARK_REST + roundf(MARK_RISE * left)
		draw_rect(Rect2(x - 3.0, live.position.y, 6.0, t_len + 1.0), key, true)
		draw_rect(Rect2(x - 2.0, live.position.y, 4.0, t_len), idle.lerp(light, top), true)
		draw_rect(Rect2(x - 3.0, live.end.y - b_len - 1.0, 6.0, b_len + 1.0), key, true)
		draw_rect(Rect2(x - 2.0, live.end.y - b_len, 4.0, b_len), idle.lerp(light, bottom), true)
		draw_rect(Rect2(live.position.x, y - 3.0, l_len + 1.0, 6.0), key, true)
		draw_rect(Rect2(live.position.x, y - 2.0, l_len, 4.0), idle.lerp(light, left), true)
		draw_rect(Rect2(live.end.x - r_len - 1.0, y - 3.0, r_len + 1.0, 6.0), key, true)
		draw_rect(Rect2(live.end.x - r_len, y - 2.0, r_len, 4.0), idle.lerp(light, right), true)


func _draw_extent(live: Rect2, box: Rect2, light: Color, key: Color) -> void:
	## A bar on each edge of the picture, as long as the box: where the object is, read off the
	## frame like a ruler.
	var px: float = 6.0
	var x0: float = clampf(box.position.x, live.position.x, live.end.x)
	var x1: float = clampf(box.end.x, live.position.x, live.end.x)
	var y0: float = clampf(box.position.y, live.position.y, live.end.y)
	var y1: float = clampf(box.end.y, live.position.y, live.end.y)
	if x1 - x0 < 2.0 or y1 - y0 < 2.0:
		return
	draw_rect(Rect2(x0 - 1.0, live.position.y, x1 - x0 + 2.0, px + 1.0), key, true)
	draw_rect(Rect2(x0 - 1.0, live.end.y - px - 1.0, x1 - x0 + 2.0, px + 1.0), key, true)
	draw_rect(Rect2(live.position.x, y0 - 1.0, px + 1.0, y1 - y0 + 2.0), key, true)
	draw_rect(Rect2(live.end.x - px - 1.0, y0 - 1.0, px + 1.0, y1 - y0 + 2.0), key, true)
	draw_rect(Rect2(x0, live.position.y, x1 - x0, px), light, true)
	draw_rect(Rect2(x0, live.end.y - px, x1 - x0, px), light, true)
	draw_rect(Rect2(live.position.x, y0, px, y1 - y0), light, true)
	draw_rect(Rect2(live.end.x - px, y0, px, y1 - y0), light, true)


func _ripple(lap: float) -> float:
	## How strongly a mark at `lap` answers the nearest of the two runs: full under it, 0 beyond
	## RIPPLE_REACH. The marks just behind the head rise, the ones ahead stay down.
	var d: float = fposmod(_run - lap, 0.5)
	if d > RUN_LEN + RIPPLE_REACH:
		return 0.0
	if d <= RUN_LEN:
		return 1.0 - 0.5 * d / RUN_LEN
	return 0.5 * (1.0 - (d - RUN_LEN) / RIPPLE_REACH)


func _draw_run(box: Rect2, head: float, strength: float, light: Color, light_hi: Color, key: Color) -> void:
	## The travelling light: a thick glowing head and a tail that thins out behind it.
	if strength <= 0.01:
		return
	draw_span(self, box, head - RUN_LEN, head, DS.alpha(key, key.a * strength), STROKE_PX + 2.0)
	draw_span(self, box, head - RUN_LEN, head - RUN_LEN * 0.6, DS.alpha(light, 0.35 * strength), STROKE_PX)
	draw_span(self, box, head - RUN_LEN * 0.6, head - RUN_LEN * 0.3, DS.alpha(light, 0.7 * strength), STROKE_PX)
	draw_glow_span(self, box, head - RUN_LEN * 0.3, head, light_hi, STROKE_PX, strength)


func _draw_ring(box: Rect2, progress: float, key: Color) -> void:
	## The lock: a thick glowing trace around the object that fills from the top middle,
	## clockwise, with a bright head.
	var p: float = clampf(progress, 0.0, 1.0)
	if p <= 0.0:
		return
	draw_span(self, box, RING_START, RING_START + p, key, STROKE_PX + 2.0)
	draw_glow_span(self, box, RING_START, RING_START + p, DS.SIGNAL, STROKE_PX, 1.0)
	draw_span(self, box, RING_START, RING_START + p, DS.SIGNAL_HI, 2.0)
	if p < 1.0:
		var head: Vector2 = perimeter_point(box, RING_START + p)
		DS.draw_pip(self, head, GLOW_FAR_PX, DS.alpha(DS.SIGNAL, 0.22))
		DS.draw_pip(self, head, 20.0, key)
		DS.draw_pip(self, head, 16.0, DS.SIGNAL_HI)


static func draw_glow_span(ci: CanvasItem, box: Rect2, from: float, to: float, col: Color, px: float, strength: float) -> void:
	## A stroke with light around it: two wider, fainter strokes under the stroke itself.
	if strength <= 0.004:
		return
	draw_span(ci, box, from, to, DS.alpha(col, GLOW_FAR_A * strength), GLOW_FAR_PX)
	draw_span(ci, box, from, to, DS.alpha(col, GLOW_NEAR_A * strength), GLOW_NEAR_PX)
	draw_span(ci, box, from, to, DS.alpha(col, strength), px)


static func draw_span(ci: CanvasItem, box: Rect2, from: float, to: float, col: Color, px: float) -> void:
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
					ci.draw_rect(Rect2(box.position.x + box.size.x * u0 - half, box.position.y - half, box.size.x * (u1 - u0) + px, px), col, true)
				1:
					ci.draw_rect(Rect2(box.end.x - half, box.position.y + box.size.y * u0 - half, px, box.size.y * (u1 - u0) + px), col, true)
				2:
					ci.draw_rect(Rect2(box.end.x - box.size.x * u1 - half, box.end.y - half, box.size.x * (u1 - u0) + px, px), col, true)
				_:
					ci.draw_rect(Rect2(box.position.x - half, box.end.y - box.size.y * u1 - half, px, box.size.y * (u1 - u0) + px), col, true)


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


static func draw_brackets(ci: CanvasItem, box: Rect2, leg: float, col: Color, key: Color, px: float) -> void:
	## Four corner brackets on box, each stroke on a dark keyline so it reads on any picture.
	for pass_i in range(2):
		var c: Color = key if pass_i == 0 else col
		var w: float = px + 2.0 if pass_i == 0 else px
		var ext: float = 1.0 if pass_i == 0 else 0.0
		var half: float = w * 0.5
		for sx in range(2):
			for sy in range(2):
				var cx: float = box.position.x + float(sx) * box.size.x
				var cy: float = box.position.y + float(sy) * box.size.y
				var hx: float = cx - half if sx == 0 else cx - leg - ext + half
				var vy: float = cy - half if sy == 0 else cy - leg - ext + half
				ci.draw_rect(Rect2(hx, cy - half, leg + ext, w), c, true)
				ci.draw_rect(Rect2(cx - half, vy, w, leg + ext), c, true)
