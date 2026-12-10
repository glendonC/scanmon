class_name ScanCaptureSignal
extends RefCounted
## What the camera really shows, measured on a small probe of the frame.
##
## There is no object detector on the device. This class reads a GRID x GRID copy of the camera
## frame (one colour per cell, about ten times a second) and answers three plain questions:
##
##   1. Is something new being shown? Cells in the middle of the frame are compared with the
##      scene as it looked before (a slow reference). Enough changed cells means an object is
##      being held up, and the changed cells give the box drawn around it.
##   2. Is it held steady? The mean change of brightness between two probes.
##   3. Is there enough light? The mean brightness of the middle of the frame.
##
## `advance()` turns the answers into the lock: it fills while an object is shown, steady and
## lit, and drains when any of the three is lost. Nothing here draws and nothing allocates per
## probe: every working array is made once.
##
## A photo taken on its own costs a scan, so the lock fails safe. It cannot start unless the
## changed cells form one filled shape in the middle (scattered noise and the thin outline of a
## head that moved are refused), the edge of the frame has not changed with it (a bumped camera,
## a lamp), and the object has been found for FOUND_MIN_S.
##
## The numbers below were tuned on the synthetic feed. A real laptop camera has not been in
## front of this code (no session can answer the macOS camera prompt), so they are the first
## thing to adjust after trying a real object.

enum State { SEARCHING, FOUND, LOCKING }
enum Hint { SHOW_OBJECT, HOLD_STEADY, MORE_LIGHT }

## Cells per side of the probe.
const GRID: int = 24
## Seconds between two probes.
const SAMPLE_INTERVAL_S: float = 0.1
## The middle window that decides whether an object is shown: cells WIN_LO to WIN_HI - 1.
const WIN_LO: int = 5
const WIN_HI: int = 19
## A cell counts as changed when its colour is this far from the reference (0..255, mean of
## the three channels, after the whole-frame exposure gain is taken out).
const CHANGED_MIN: float = 26.0
## Share of the middle window that must have changed for an object to count as shown, and the
## lower share at which it counts as gone again.
const PRESENT_ENTER: float = 0.16
const PRESENT_EXIT: float = 0.09
## Mean brightness change between two probes (0..255): steady under the first, moving over the
## second. Between them the last answer stands.
const STEADY_MAX: float = 2.2
const MOVING_MIN: float = 3.6
## A cell's brightness change under this many levels is sensor noise and counts as no motion.
const MOTION_FLOOR: float = 4.0
## Mean brightness of the middle window (0..255): too dark under the first, lit again over the
## second.
const DARK_MAX: float = 44.0
const LIT_MIN: float = 54.0
## Seconds after a reset in which the reference simply follows the camera (exposure settles).
const WARMUP_S: float = 0.6
## While nothing is shown the reference drifts toward the camera with this time constant, so
## slow changes (light, the player shifting in the chair) never count as an object.
const REFERENCE_TAU_S: float = 3.0
## Seconds a steady, lit object must be held for the lock to complete, and how fast it drains.
const LOCK_S: float = 1.0
const DRAIN_MOVING_S: float = 0.5
const DRAIN_LOST_S: float = 0.25
## The box never gets smaller than this share of the frame.
const BOX_MIN: float = 0.3
## An object must have been found for this long before the lock may start to fill.
const FOUND_MIN_S: float = 0.3
## The changed cells must fill at least this share of their own box to count as an object.
## Sensor noise is scattered and the outline of a head that moved is thin: both fill little.
const FILL_MIN: float = 0.4
## The whole scene changed, not an object held up: this share of the outermost ring of cells
## changed, or (before anything is found) the ring changed nearly as much as the middle.
const SCENE_CHANGE_MIN: float = 0.4
const SCENE_RING_MIN: float = 0.2
const SCENE_RING_RATIO: float = 0.8
## After a scene change the reference learns the new scene with this time constant.
const RELEARN_TAU_S: float = 0.4

var state: int = State.SEARCHING
var hint: int = Hint.SHOW_OBJECT
## 0 empty, 1 complete.
var lock_progress: float = 0.0
## True from the moment the lock completes until `reset()`.
var lock_complete: bool = false
var present: bool = false
var steady: bool = false
var dark: bool = false
## Last measurements, for tests, tuning and the note.
var motion: float = 0.0
var light: float = 0.0
var changed_share: float = 0.0
## Share of the outermost ring of cells that changed, how much of their own box the changed
## cells fill, and whether the last probe was read as the whole scene changing.
var ring_share: float = 0.0
var fill: float = 0.0
var scene_changed: bool = false
## Seconds the object has been found without a break.
var found_s: float = 0.0
## The box around the changed cells, in frame coordinates 0..1 (not mirrored). The whole frame
## while nothing is shown.
var subject: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)
## Changed cells per column and per row as a share of the grid, for the edge marks.
var col_marks: PackedFloat32Array = PackedFloat32Array()
var row_marks: PackedFloat32Array = PackedFloat32Array()
var samples: int = 0

var _ref: PackedFloat32Array = PackedFloat32Array()
var _prev_luma: PackedFloat32Array = PackedFloat32Array()
var _delta: PackedFloat32Array = PackedFloat32Array()
var _col_hist: PackedInt32Array = PackedInt32Array()
var _row_hist: PackedInt32Array = PackedInt32Array()
var _has_prev: bool = false
var _age_s: float = 0.0
var _scene_run: int = 0


func _init() -> void:
	var n: int = GRID * GRID
	_ref.resize(n * 3)
	_prev_luma.resize(n)
	_delta.resize(n)
	_col_hist.resize(GRID)
	_row_hist.resize(GRID)
	col_marks.resize(GRID)
	row_marks.resize(GRID)
	reset()


func reset() -> void:
	## Forgets the scene. Called when the camera stage opens and after every capture.
	state = State.SEARCHING
	hint = Hint.SHOW_OBJECT
	lock_progress = 0.0
	lock_complete = false
	present = false
	steady = false
	dark = false
	motion = 0.0
	light = 0.0
	changed_share = 0.0
	ring_share = 0.0
	fill = 0.0
	scene_changed = false
	found_s = 0.0
	subject = Rect2(0.0, 0.0, 1.0, 1.0)
	samples = 0
	_has_prev = false
	_age_s = 0.0
	_scene_run = 0
	col_marks.fill(0.0)
	row_marks.fill(0.0)


func push_sample(bytes: PackedByteArray, stride: int, dt: float) -> bool:
	## One probe: GRID x GRID cells, `stride` bytes per cell (3 for RGB, 4 for RGBA), top row
	## first. `dt` is the time since the probe before it. Returns false for a probe of the
	## wrong size.
	var n: int = GRID * GRID
	if stride < 3 or bytes.size() < n * stride:
		return false
	_age_s += maxf(0.0, dt)
	samples += 1

	# The exposure gain: how much brighter or darker the outer ring of the frame is than the
	# reference. The ring is mostly background, so a camera that brightens or darkens the whole
	# picture (or a lamp going off) does not make every cell look changed. Each side of the
	# ring is measured on its own and the two middle answers are used, so an arm coming in
	# over one side does not skew it.
	var warm: bool = _age_s < WARMUP_S or not _has_prev
	var gain: float = 1.0
	if not warm:
		var lo: float = INF
		var hi: float = -INF
		var total: float = 0.0
		for side in range(4):
			var now_sum: float = 0.0
			var ref_sum: float = 0.0
			for i in range(GRID):
				var cell: int = i
				if side == 1:
					cell = (GRID - 1) * GRID + i
				elif side == 2:
					cell = i * GRID
				elif side == 3:
					cell = i * GRID + GRID - 1
				var b: int = cell * stride
				var r3: int = cell * 3
				now_sum += 0.299 * float(bytes[b]) + 0.587 * float(bytes[b + 1]) + 0.114 * float(bytes[b + 2])
				ref_sum += 0.299 * _ref[r3] + 0.587 * _ref[r3 + 1] + 0.114 * _ref[r3 + 2]
			var ratio: float = now_sum / maxf(1.0, ref_sum)
			lo = minf(lo, ratio)
			hi = maxf(hi, ratio)
			total += ratio
		gain = clampf((total - lo - hi) * 0.5, 0.05, 20.0)

	_col_hist.fill(0)
	_row_hist.fill(0)
	var sum_d: float = 0.0
	var win_light: float = 0.0
	var win_cells: int = 0
	var win_changed: int = 0
	var changed: int = 0
	var ring_changed: int = 0
	var follow: float = 1.0 if warm else 0.0
	if not warm and state == State.SEARCHING and not present and not dark:
		# Two scene changes in a row: learn the new scene quickly.
		follow = clampf(dt / (RELEARN_TAU_S if _scene_run >= 2 else REFERENCE_TAU_S), 0.0, 1.0)
	for y in range(GRID):
		var in_win_y: bool = y >= WIN_LO and y < WIN_HI
		for x in range(GRID):
			var cell: int = y * GRID + x
			var b: int = cell * stride
			var r: float = float(bytes[b])
			var g: float = float(bytes[b + 1])
			var bl: float = float(bytes[b + 2])
			var luma: float = 0.299 * r + 0.587 * g + 0.114 * bl
			var d: float = luma - _prev_luma[cell] if _has_prev else 0.0
			_delta[cell] = d
			sum_d += d
			_prev_luma[cell] = luma
			var in_win: bool = in_win_y and x >= WIN_LO and x < WIN_HI
			if in_win:
				win_light += luma
				win_cells += 1
			var r3: int = cell * 3
			if not warm:
				var dist: float = (absf(r - _ref[r3] * gain) + absf(g - _ref[r3 + 1] * gain) + absf(bl - _ref[r3 + 2] * gain)) / 3.0
				if dist > CHANGED_MIN:
					changed += 1
					_col_hist[x] += 1
					_row_hist[y] += 1
					if in_win:
						win_changed += 1
					elif x == 0 or y == 0 or x == GRID - 1 or y == GRID - 1:
						ring_changed += 1
			if follow > 0.0:
				_ref[r3] += (r - _ref[r3]) * follow
				_ref[r3 + 1] += (g - _ref[r3 + 1]) * follow
				_ref[r3 + 2] += (bl - _ref[r3 + 2]) * follow

	# Motion: how far each cell's change is from the change of the whole frame, so an exposure
	# step (every cell brighter by the same amount) is not read as a moving object. Changes
	# under MOTION_FLOOR are sensor noise and add nothing.
	var raw_motion: float = 0.0
	if _has_prev:
		var mean_d: float = sum_d / float(n)
		var dev: float = 0.0
		for cell in range(n):
			dev += maxf(0.0, absf(_delta[cell] - mean_d) - MOTION_FLOOR)
		raw_motion = dev / float(n)
	motion = raw_motion if samples <= 2 else lerpf(motion, raw_motion, 0.6)
	_has_prev = true
	light = win_light / float(maxi(1, win_cells))
	changed_share = float(win_changed) / float(maxi(1, win_cells))

	if dark:
		dark = light < LIT_MIN
	else:
		dark = light < DARK_MAX
	if steady:
		steady = motion < MOVING_MIN
	else:
		steady = motion < STEADY_MAX
	# The box of the changed cells and how much of it they fill.
	ring_share = float(ring_changed) / float(4 * GRID - 4)
	fill = 0.0
	var x0: int = 0
	var x1: int = GRID - 1
	var y0: int = 0
	var y1: int = GRID - 1
	if changed > 0:
		var trim: int = int(float(changed) * 0.02)
		x0 = _trim_from(_col_hist, trim, false)
		x1 = _trim_from(_col_hist, trim, true)
		y0 = _trim_from(_row_hist, trim, false)
		y1 = _trim_from(_row_hist, trim, true)
		var in_cols: int = 0
		for x in range(x0, x1 + 1):
			in_cols += _col_hist[x]
		var in_rows: int = 0
		for y in range(y0, y1 + 1):
			in_rows += _row_hist[y]
		fill = float(mini(in_cols, in_rows)) / float(maxi(1, (x1 - x0 + 1) * (y1 - y0 + 1)))

	# The whole scene changing is never an object. Once an object is found only a change of
	# most of the ring ends it, so the arm and shoulders behind it do not.
	scene_changed = not warm and not dark and (ring_share >= SCENE_CHANGE_MIN or (not present and ring_share >= SCENE_RING_MIN and ring_share >= SCENE_RING_RATIO * changed_share))
	_scene_run = _scene_run + 1 if scene_changed else 0
	if warm or dark or scene_changed:
		present = false
	elif present:
		present = changed_share >= PRESENT_EXIT
	else:
		present = changed_share >= PRESENT_ENTER and fill >= FILL_MIN

	# In the dark nothing can be told apart, so the edge marks stay down.
	for i in range(GRID):
		col_marks[i] = 0.0 if dark else float(_col_hist[i]) / float(GRID)
		row_marks[i] = 0.0 if dark else float(_row_hist[i]) / float(GRID)
	subject = _box_from_cells(x0, x1, y0, y1) if present else Rect2(0.0, 0.0, 1.0, 1.0)
	return true


func advance(dt: float) -> void:
	## Called every frame: moves the lock and names the state from the last probe.
	if lock_complete:
		return
	found_s = found_s + dt if present and not dark else 0.0
	if dark:
		hint = Hint.MORE_LIGHT
		state = State.SEARCHING
		lock_progress = maxf(0.0, lock_progress - dt / DRAIN_LOST_S)
	elif not present:
		hint = Hint.SHOW_OBJECT
		state = State.SEARCHING
		lock_progress = maxf(0.0, lock_progress - dt / DRAIN_LOST_S)
	elif not steady:
		hint = Hint.HOLD_STEADY
		state = State.FOUND
		lock_progress = maxf(0.0, lock_progress - dt / DRAIN_MOVING_S)
	elif found_s < FOUND_MIN_S:
		# Found and steady, but not for long enough yet to start the lock.
		hint = Hint.HOLD_STEADY
		state = State.FOUND
	else:
		hint = Hint.HOLD_STEADY
		state = State.LOCKING
		lock_progress = minf(1.0, lock_progress + dt / LOCK_S)
		if lock_progress >= 1.0:
			lock_complete = true


func hint_text() -> String:
	return text_for_hint(hint)


static func text_for_hint(h: int) -> String:
	match h:
		Hint.HOLD_STEADY:
			return "Hold it steady"
		Hint.MORE_LIGHT:
			return "More light"
		_:
			return "Hold your object up to the camera"


func _box_from_cells(x0: int, x1: int, y0: int, y1: int) -> Rect2:
	## The box that holds the middle 96 percent of the changed cells on each axis, so a few
	## stray cells (an arm, a shadow) do not stretch it, with one cell of room around it. Never
	## smaller than BOX_MIN.
	var g: float = float(GRID)
	var pos := Vector2(float(x0) / g, float(y0) / g)
	var size := Vector2(float(x1 - x0 + 1) / g, float(y1 - y0 + 1) / g)
	var center: Vector2 = pos + size * 0.5
	size = Vector2(clampf(size.x + 2.0 / g, BOX_MIN, 1.0), clampf(size.y + 2.0 / g, BOX_MIN, 1.0))
	pos = center - size * 0.5
	pos.x = clampf(pos.x, 0.0, 1.0 - size.x)
	pos.y = clampf(pos.y, 0.0, 1.0 - size.y)
	return Rect2(pos, size)


static func _trim_from(hist: PackedInt32Array, trim: int, from_end: bool) -> int:
	## The first index, counted from one end, at which more than `trim` cells have been passed.
	var acc: int = 0
	var n: int = hist.size()
	for k in range(n):
		var i: int = n - 1 - k if from_end else k
		acc += hist[i]
		if acc > trim:
			return i
	return n - 1 if from_end else 0
