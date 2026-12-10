# ui-system: unified
class_name ScanCaptureHandoff
extends CanvasLayer
## Carries the frozen photo from the camera stage to the place the next stage shows it.
##
## The game switches to the next screen in the same call that sends the photo, so the camera
## screen is already hidden when the first frame after the shutter is drawn. This layer sits
## above both screens and outlives that switch: it shows the shutter flash, holds the frozen
## photo where the camera showed it, then moves it onto the next stage's photo and lets go.
## The photo never disappears, so there is no cut.
##
## The capture is made to be seen from across a room: a white flash, two shutter blades that
## shut and open over the photo, the ring closing with a pulse that runs once around it while
## the brackets snap shut, a shock line that leaves the object, and a CAPTURED stamp.
##
## Timeline, counted from the first frame drawn after the photo was sent:
##   0.00 s  flash at full, photo frozen at the camera rect, ring closed around the object
##   0.07 s  the shutter blades meet (SHUTTER_SHUT_S), then open again by 0.17 s
##   0.14 s  the photo starts to move (HOLD_S); the pulse has gone once around the ring
##   0.20 s  flash gone (FLASH_S)
##   0.50 s  the photo is at rest on the target rect (HOLD_S + MOVE_S)
##   0.56 s  the layer hides and `finished` fires (TOTAL_S)
## The target is asked for every frame, so a target that moves is followed. Where the target
## says the next stage already shows the photo under the layer ("under"), the layer dissolves
## over the last 0.06 s, so whatever that stage has drawn on its photo by then (a scan line, a
## band of light) fades in instead of appearing in one frame.

signal finished

const DS = preload("res://ui/design_system.gd")
const ViewCls = preload("res://ui/scan_capture_view.gd")

const FLASH_S: float = 0.20
const FLASH_PEAK: float = 0.92
const HOLD_S: float = 0.14
const MOVE_S: float = 0.36
const SETTLE_S: float = 0.06
const TOTAL_S: float = HOLD_S + MOVE_S + SETTLE_S
## The shutter: seconds for the two blades to meet, and to be fully open again.
const SHUTTER_SHUT_S: float = 0.07
const SHUTTER_OPEN_S: float = 0.17
## The shock line that leaves the object: how far it travels and for how long.
const SHOCK_PX: float = 44.0
const SHOCK_S: float = 0.30
const STAMP_TEXT: String = "CAPTURED"
const STAMP_H: float = 64.0
## Above the scan flow screens (layer 10), below nothing that matters during a scan.
const LAYER: int = 11


class Canvas extends Control:
	var photo: Texture2D = null
	var rect: Rect2 = Rect2()
	var mirrored: bool = false
	## The ring around the object, as a share of the photo (already in drawn orientation).
	var ring: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)
	var ring_alpha: float = 0.0
	var frame_alpha: float = 0.0
	var flash: float = 0.0
	## 0 open, 1 the two blades meet in the middle of the photo.
	var shutter: float = 0.0
	## Where the pulse is on its one lap around the ring (0..1), and how far the brackets
	## have snapped shut (0 corners only, 1 they meet).
	var pulse: float = 1.0
	var snap: float = 0.0
	## The shock line: 0 on the ring, 1 gone.
	var shock: float = 1.0
	## How much of the room outside the ring is still dimmed, as the camera stage left it.
	var dim: float = 0.0
	var stamp_alpha: float = 0.0
	var stamp_w: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if photo == null or rect.size.x < 2.0:
			return
		var r := Rect2(rect.position.round(), rect.size.round())
		var w: float = -r.size.x if mirrored else r.size.x
		draw_texture_rect(photo, Rect2(r.position, Vector2(w, r.size.y)), false)
		var box := Rect2(r.position + ring.position * r.size, ring.size * r.size)
		box = Rect2(box.position.round(), box.size.round())
		var key: Color = DS.alpha(DS.INK_ON_SIGNAL, 0.6 * ring_alpha)
		if dim > 0.004:
			DS.draw_letterbox(self, r, box, DS.alpha(DS.INK_ON_SIGNAL, dim))
		if ring_alpha > 0.004:
			# The closed ring, thick and glowing as the camera stage drew it.
			ViewCls.draw_span(self, box, 0.0, 1.0, key, ViewCls.STROKE_PX + 2.0)
			ViewCls.draw_glow_span(self, box, 0.0, 1.0, DS.SIGNAL, ViewCls.STROKE_PX, ring_alpha)
			if pulse < 1.0:
				# The closing: one bright pulse runs once around the ring.
				var head: float = ViewCls.RING_START + pulse
				ViewCls.draw_glow_span(self, box, head - 0.18, head, DS.INK, ViewCls.STROKE_PX + 4.0, ring_alpha)
			var side: float = minf(box.size.x, box.size.y)
			var leg: float = lerpf(clampf(side * 0.16, 24.0, 56.0), side * 0.5, snap)
			ViewCls.draw_brackets(self, box, leg, DS.alpha(DS.INK, ring_alpha), key, 6.0)
		if shock < 1.0:
			# The shock line leaves the object and fades.
			var out: Rect2 = box.grow(SHOCK_PX * (1.0 - (1.0 - shock) * (1.0 - shock)))
			ViewCls.draw_glow_span(self, out, 0.0, 1.0, DS.SIGNAL_HI, 4.0, (1.0 - shock) * 0.9)
		if frame_alpha > 0.004:
			# The same corner brackets the next stage draws around its photo, arriving with it.
			DS.draw_viewfinder(self, r, false, 24.0, DS.alpha(DS.INK, frame_alpha))
		if flash > 0.004:
			draw_rect(r, DS.alpha(DS.INK, flash), true)
		if shutter > 0.004:
			# Two blades shut over the photo from above and below, then open: the shutter.
			var blade: float = roundf(r.size.y * 0.5 * shutter)
			draw_rect(Rect2(r.position.x, r.position.y, r.size.x, blade), DS.INK_ON_SIGNAL, true)
			draw_rect(Rect2(r.position.x, r.end.y - blade, r.size.x, blade), DS.INK_ON_SIGNAL, true)
			draw_rect(Rect2(r.position.x, r.position.y + blade - 3.0, r.size.x, 3.0), DS.SIGNAL, true)
			draw_rect(Rect2(r.position.x, r.end.y - blade, r.size.x, 3.0), DS.SIGNAL, true)
		if stamp_alpha > 0.004 and stamp_w > 0.0 and r.size.x >= stamp_w + 16.0:
			# The stamp rides the bottom of the photo: signal plate, dark display type.
			var sr := Rect2(roundf(r.get_center().x - stamp_w * 0.5), roundf(r.end.y - STAMP_H - float(DS.SPACE_XL)), stamp_w, STAMP_H)
			draw_rect(sr.grow(3.0), DS.alpha(DS.INK_ON_SIGNAL, 0.7 * stamp_alpha), true)
			draw_rect(sr, DS.alpha(DS.SIGNAL, stamp_alpha), true)
			DS.draw_text(self, sr, STAMP_TEXT, DS.Type.DISPLAY, DS.alpha(DS.INK_ON_SIGNAL, stamp_alpha), HORIZONTAL_ALIGNMENT_CENTER)


var _canvas: Canvas = null
var _from: Rect2 = Rect2()
var _target: Callable = Callable()
var _t: float = 0.0
var _fresh: bool = false
var _with_flash: bool = true
var _active: bool = false
var _subject: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)
var _last_target: Rect2 = Rect2()


func _init() -> void:
	layer = LAYER
	visible = false
	set_process(false)
	_canvas = Canvas.new()
	_canvas.name = "HandoffCanvas"
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_canvas)


func begin(photo: Texture2D, from: Rect2, subject: Rect2, target: Callable, with_flash: bool = true) -> void:
	## `from` is where the camera showed the picture and `subject` the box around the object as
	## a share of the frame (camera orientation, not mirrored). `target` returns a Dictionary
	## with "rect" (where the next stage shows the photo) and "mirrored" (how it shows it).
	_canvas.photo = photo
	if _canvas.stamp_w <= 0.0:
		_canvas.stamp_w = ceilf(DS.text_size(STAMP_TEXT, DS.Type.DISPLAY).x + float(DS.SPACE_XXL) * 2.0)
	_from = from
	_subject = subject
	_target = target
	_with_flash = with_flash
	_canvas.modulate.a = 1.0
	_t = 0.0
	_fresh = true
	_active = true
	visible = true
	set_process(true)
	_apply()


func cancel() -> void:
	## Drops the photo at once without telling anyone (the camera stage opened again).
	_active = false
	visible = false
	set_process(false)
	_canvas.photo = null


func is_active() -> bool:
	return _active


func get_photo_rect() -> Rect2:
	## Where the photo is drawn right now.
	return _canvas.rect


func get_target_rect() -> Rect2:
	return _last_target


func get_photo_alpha() -> float:
	## How solid the layer is: 1 until the photo is at rest, then falling where it dissolves.
	return _canvas.modulate.a


func get_elapsed() -> float:
	return _t


func advance(dt: float) -> void:
	## One step of the timeline. `_process` calls it; tests call it with a fixed step.
	if not _active:
		return
	_t += dt
	_apply()
	if _t >= TOTAL_S:
		_active = false
		visible = false
		set_process(false)
		_canvas.photo = null
		finished.emit()


func _process(delta: float) -> void:
	# The frame after the shutter carries the whole stall of sending the photo in its delta.
	# The clock starts on that frame, so the flash is seen in full.
	if _fresh:
		_fresh = false
		_apply()
		return
	advance(delta)


func _apply() -> void:
	var goal: Dictionary = _target.call() if _target.is_valid() else {}
	var to: Rect2 = goal.get("rect", _from)
	if to.size.x < 2.0:
		to = _from
	_last_target = to
	var mirrored: bool = bool(goal.get("mirrored", true))
	var k: float = clampf((_t - HOLD_S) / MOVE_S, 0.0, 1.0)
	k = k * k * (3.0 - 2.0 * k)
	_canvas.rect = Rect2(_from.position.lerp(to.position, k), _from.size.lerp(to.size, k))
	_canvas.mirrored = mirrored
	var s: Rect2 = _subject
	_canvas.ring = Rect2(Vector2((1.0 - s.position.x - s.size.x) if mirrored else s.position.x, s.position.y), s.size)
	_canvas.ring_alpha = 1.0 - clampf((_t - HOLD_S) / (MOVE_S * 0.6), 0.0, 1.0)
	_canvas.frame_alpha = clampf((_t - HOLD_S - MOVE_S * 0.4) / (MOVE_S * 0.6), 0.0, 1.0)
	_canvas.flash = FLASH_PEAK * (1.0 - clampf(_t / FLASH_S, 0.0, 1.0)) if _with_flash else 0.0
	# The shutter shuts fast and opens a little slower; the pulse laps the ring during the hold.
	var shut: float = clampf(_t / SHUTTER_SHUT_S, 0.0, 1.0) if _t <= SHUTTER_SHUT_S else 1.0 - clampf((_t - SHUTTER_SHUT_S) / (SHUTTER_OPEN_S - SHUTTER_SHUT_S), 0.0, 1.0)
	_canvas.shutter = shut if _with_flash else 0.0
	_canvas.pulse = clampf(_t / HOLD_S, 0.0, 1.0)
	_canvas.snap = clampf(_t / (HOLD_S * 0.6), 0.0, 1.0)
	_canvas.shock = clampf(_t / SHOCK_S, 0.0, 1.0)
	_canvas.dim = ViewCls.DIM_LOCKED * (1.0 - clampf(_t / (HOLD_S + MOVE_S * 0.5), 0.0, 1.0))
	_canvas.stamp_alpha = clampf((_t - 0.03) / 0.04, 0.0, 1.0) * (1.0 - clampf((_t - HOLD_S - MOVE_S * 0.3) / (MOVE_S * 0.45), 0.0, 1.0))
	# At rest on a stage that shows the same photo underneath, the layer dissolves onto it.
	var settle: float = clampf((_t - HOLD_S - MOVE_S) / SETTLE_S, 0.0, 1.0)
	_canvas.modulate.a = (1.0 - settle) if bool(goal.get("under", false)) else 1.0
	_canvas.queue_redraw()
