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
## Timeline, counted from the first frame drawn after the photo was sent:
##   0.00 s  flash at full, photo frozen at the camera rect, ring closed around the object
##   0.20 s  flash gone (FLASH_S)
##   0.14 s  the photo starts to move (HOLD_S)
##   0.50 s  the photo is at rest on the target rect (HOLD_S + MOVE_S)
##   0.56 s  the layer hides and `finished` fires (TOTAL_S)
## The target is asked for every frame, so a target that moves is followed.

signal finished

const DS = preload("res://ui/design_system.gd")

const FLASH_S: float = 0.20
const FLASH_PEAK: float = 0.92
const HOLD_S: float = 0.14
const MOVE_S: float = 0.36
const SETTLE_S: float = 0.06
const TOTAL_S: float = HOLD_S + MOVE_S + SETTLE_S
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

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if photo == null or rect.size.x < 2.0:
			return
		var r := Rect2(rect.position.round(), rect.size.round())
		var w: float = -r.size.x if mirrored else r.size.x
		draw_texture_rect(photo, Rect2(r.position, Vector2(w, r.size.y)), false)
		if ring_alpha > 0.004:
			var box := Rect2(r.position + ring.position * r.size, ring.size * r.size)
			box = Rect2(box.position.round(), box.size.round())
			var key: Color = DS.alpha(DS.INK_ON_SIGNAL, 0.55 * ring_alpha)
			var col: Color = DS.alpha(DS.SIGNAL, ring_alpha)
			for pass_i in range(2):
				var c: Color = key if pass_i == 0 else col
				var px: float = 5.0 if pass_i == 0 else 3.0
				var half: float = px * 0.5
				draw_rect(Rect2(box.position.x - half, box.position.y - half, box.size.x + px, px), c, true)
				draw_rect(Rect2(box.position.x - half, box.end.y - half, box.size.x + px, px), c, true)
				draw_rect(Rect2(box.position.x - half, box.position.y - half, px, box.size.y + px), c, true)
				draw_rect(Rect2(box.end.x - half, box.position.y - half, px, box.size.y + px), c, true)
		if frame_alpha > 0.004:
			# The same corner brackets the next stage draws around its photo, arriving with it.
			DS.draw_viewfinder(self, r, false, 24.0, DS.alpha(DS.INK, frame_alpha))
		if flash > 0.004:
			draw_rect(r, DS.alpha(DS.INK, flash), true)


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
	_from = from
	_subject = subject
	_target = target
	_with_flash = with_flash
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
	_canvas.queue_redraw()
