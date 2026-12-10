# ui-system: unified
extends Control
## What happens on the photo while the server reads it.
##
## Three things, all taken from the photo itself or from the server's reading of it:
##   - a band of light that trails the scan line, so the part just read stays lit for a moment;
##   - a framed square at the place in the photo where each of the server's colours was found;
##   - those colours lifted out of the photo, one after another, to their row in the fact list.
##
## It draws over the photo and over the fact plate, and it runs no script of its own each frame:
## the scan line's own tween moves the band, and one short tween carries the colours across.

const DS = preload("res://ui/design_system.gd")

## The photo is read on a grid this many cells across to find where a colour sits.
const GRID: int = 24
## How long one colour takes from the photo to its row, and the gap between two colours.
const LIFT_S: float = 0.36
const LIFT_GAP_S: float = 0.08
const MARK_PX: float = 14.0
const CHIP_PX: float = 8.0
const BAND_PX: float = 72.0
const BAND_STEPS: int = 9

## The photo: a control with `get_crop_rect()`, the square the picture is drawn in.
var photo: Control = null
## The fact list the colours land in: a control with `get_swatch_center(row, index)`.
var list: Control = null
var row: int = -1
## The scan line: 0 top, 1 bottom, under 0 off. `band_dir` is the way it is moving.
var band: float = -1.0
var band_dir: float = 1.0
## Where each colour sits in the photo, as 0..1 across and down, and the colours themselves.
var uvs: Array[Vector2] = []
var colors: Array[Color] = []
## Seconds since the colours started to lift. Under 0: they have not started.
var lift_t: float = -1.0
var _tween: Tween = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# =============================================================================
# Plain functions (tested on their own)
# =============================================================================
static func locate_colors(img: Image, wanted: Array[Color]) -> Array[Vector2]:
	## For each colour, the place in the picture that is closest to it, as 0..1 across and down.
	## The picture is read on a small grid, and two colours never share a neighbourhood, so the
	## marks do not sit on top of each other.
	var out: Array[Vector2] = []
	if img == null or img.is_empty() or wanted.is_empty():
		return out
	var small: Image = img.duplicate() as Image
	if small.is_compressed() and small.decompress() != OK:
		return out
	small.resize(GRID, GRID, Image.INTERPOLATE_BILINEAR)
	var taken: Array[Vector2i] = []
	for want in wanted:
		var best := Vector2i(GRID / 2, GRID / 2)
		var best_d: float = INF
		# The outermost ring of cells is left out: a mark there would hang over the photo's edge.
		for y in range(1, GRID - 1):
			for x in range(1, GRID - 1):
				var c: Color = small.get_pixel(x, y)
				var d: float = (c.r - want.r) * (c.r - want.r) + (c.g - want.g) * (c.g - want.g) + (c.b - want.b) * (c.b - want.b)
				for t in taken:
					if absi(t.x - x) <= 3 and absi(t.y - y) <= 3:
						d += 10.0
				if d < best_d:
					best_d = d
					best = Vector2i(x, y)
		taken.append(best)
		out.append(Vector2((float(best.x) + 0.5) / float(GRID), (float(best.y) + 0.5) / float(GRID)))
	return out


static func lift_k(t: float, index: int) -> float:
	## How far colour `index` is on its way at `t` seconds: under 0 not started, 1 landed.
	if t < 0.0:
		return -1.0
	var k: float = (t - LIFT_GAP_S * float(index)) / LIFT_S
	return -1.0 if k < 0.0 else minf(1.0, k)


static func lift_total_s(count: int) -> float:
	return LIFT_S + LIFT_GAP_S * float(maxi(0, count - 1)) if count > 0 else 0.0


# =============================================================================
# What the screen tells it
# =============================================================================
func set_band(v: float) -> void:
	if v >= 0.0 and band >= 0.0 and not is_equal_approx(v, band):
		band_dir = 1.0 if v > band else -1.0
	band = v
	queue_redraw()


func lift(p_colors: Array[Color], p_uvs: Array[Vector2], p_row: int) -> void:
	## The colours leave the photo for row `p_row` of the list, one after another.
	_kill()
	colors = p_colors
	uvs = p_uvs
	row = p_row
	var total: float = lift_total_s(mini(colors.size(), uvs.size()))
	if total <= 0.0 or not is_inside_tree() or not is_visible_in_tree():
		_set_lift(total)
		return
	_set_lift(0.0)
	_tween = create_tween()
	_tween.tween_method(_set_lift, 0.0, total, total)


func settle() -> void:
	## Jumps to the end: every colour is in its row.
	_kill()
	_set_lift(lift_total_s(mini(colors.size(), uvs.size())))


func clear() -> void:
	_kill()
	colors = []
	uvs = []
	row = -1
	lift_t = -1.0
	band = -1.0
	queue_redraw()


func is_lifting() -> bool:
	return _tween != null and _tween.is_valid()


func landed_count() -> int:
	var n: int = 0
	for i in range(mini(colors.size(), uvs.size())):
		if lift_k(lift_t, i) >= 1.0:
			n += 1
	return n


func get_mark_point(index: int) -> Vector2:
	## Where colour `index` was found, in this control's own pixels.
	var crop: Rect2 = _crop()
	if index < 0 or index >= uvs.size():
		return crop.get_center()
	return crop.position + uvs[index] * crop.size


func get_target_point(index: int) -> Vector2:
	## Where colour `index` lands, in this control's own pixels.
	if list == null or not is_instance_valid(list) or row < 0:
		return get_mark_point(index)
	return list.get_global_position() + (list.call("get_swatch_center", row, index) as Vector2) - get_global_position()


func _set_lift(t: float) -> void:
	lift_t = t
	if list != null and is_instance_valid(list) and row >= 0:
		list.call("set_swatches_landed", landed_count())
	queue_redraw()


func _kill() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null


func _crop() -> Rect2:
	if photo == null or not is_instance_valid(photo):
		return Rect2()
	var r: Rect2 = photo.call("get_crop_rect")
	return Rect2(photo.get_global_position() - get_global_position() + r.position, r.size)


# =============================================================================
# Drawing
# =============================================================================
func _draw() -> void:
	var crop: Rect2 = _crop()
	if crop.size.x < 8.0:
		return
	if band >= 0.0:
		# The part of the photo the line has just read stays lit, fading away behind the line.
		var y: float = crop.position.y + crop.size.y * clampf(band, 0.0, 1.0)
		var step: float = BAND_PX / float(BAND_STEPS)
		for i in range(BAND_STEPS):
			var far: float = y - band_dir * step * float(i + 1)
			var near: float = y - band_dir * step * float(i)
			var top: float = maxf(crop.position.y, minf(far, near))
			var bottom: float = minf(crop.end.y, maxf(far, near))
			if bottom <= top:
				continue
			var fade: float = 1.0 - float(i) / float(BAND_STEPS)
			draw_rect(Rect2(crop.position.x, top, crop.size.x, bottom - top), DS.alpha(DS.SIGNAL, 0.22 * fade * fade), true)
	var n: int = mini(colors.size(), uvs.size())
	for i in range(n):
		var k: float = lift_k(lift_t, i)
		if k < 0.0:
			continue
		# Where the colour was found: a framed square that stays on the photo.
		var from: Vector2 = crop.position + uvs[i] * crop.size
		var grow: float = minf(1.0, k * 5.0)
		var side: float = roundf(MARK_PX * grow)
		if side >= 2.0:
			var half: float = side * 0.5
			draw_rect(Rect2(roundf(from.x - half) - 2.0, roundf(from.y - half) - 2.0, side + 4.0, side + 4.0), DS.INPUT, true)
			draw_rect(Rect2(roundf(from.x - half) - 1.0, roundf(from.y - half) - 1.0, side + 2.0, side + 2.0), DS.INK, true)
			DS.draw_pip(self, from, side, colors[i])
		if k >= 1.0:
			continue
		# On its way to the list: the square shrinks to the size of a chip, with a short trail.
		var to: Vector2 = get_target_point(i)
		var e: float = 1.0 - pow(1.0 - k, 3.0)
		var px: float = lerpf(MARK_PX, CHIP_PX, e)
		for s in range(3, 0, -1):
			var back: float = maxf(0.0, e - 0.07 * float(s))
			DS.draw_pip(self, from.lerp(to, back), px, DS.alpha(colors[i], 0.36 / float(s)))
		DS.draw_pip(self, from.lerp(to, e), px + 2.0, DS.INK)
		DS.draw_pip(self, from.lerp(to, e), px, colors[i])
