# ui-system: unified
class_name OpticalCompanionWidget
extends Control
## Lumi, the companion. She is the one round form on screen (spec section 2) and she is drawn one way:
## an azure body in the signal color with one ink outline, two ink eyes, and a small crest that tells
## her five forms apart. Mood changes her eyes, never her hue. Her label and her one prompt are plates.
##
## Play HUD companion: `set_prompt(dict)` shows the one contextual prompt on a
## `DSPromptPlate` to her left, and `get_zone_rects()` reports her visible rects. Both stay inside the
## bottom-right zone budget, so she never comes closer than 24 px to the action dock.
## Nothing runs per frame: she redraws when her form, mood, gaze, hover or prompt changes.

const DS = preload("res://ui/design_system.gd")

signal companion_clicked
signal companion_hovered(is_hover: bool)
signal prompt_activated(action_id: String)

const FORM_ORDER: Array[String] = [
	"halftone_bust",
	"plush_ghost",
	"vinyl_mech",
	"star_charm",
	"clover_sprite",
]

const FORM_LABELS: Dictionary = {
	"halftone_bust": "PRISM",
	"plush_ghost": "GHOST",
	"vinyl_mech": "MECH",
	"star_charm": "STAR",
	"clover_sprite": "CLOVER",
}

const MOOD_LABELS: Dictionary = {
	"calm": "CALM",
	"curious": "CURIOUS",
	"listening": "LISTENING",
	"excited": "EXCITED",
	"alert": "ALERT",
	"proud": "PROUD",
	"thinking": "THINKING",
	"sleeping": "RESTING",
	"combat": "COMBAT",
	"guide": "GUIDING",
}

## Kept for callers that read a mood color: every mood is the one signal color now.
const MOOD_PALETTES: Dictionary = {
	"calm": {"core": DS.SIGNAL_HI, "mid": DS.SIGNAL, "rim": DS.SIGNAL, "label": "CALM"},
	"curious": {"core": DS.SIGNAL_HI, "mid": DS.SIGNAL, "rim": DS.SIGNAL, "label": "CURIOUS"},
	"listening": {"core": DS.SIGNAL_HI, "mid": DS.SIGNAL, "rim": DS.SIGNAL, "label": "LISTENING"},
	"excited": {"core": DS.SIGNAL_HI, "mid": DS.SIGNAL, "rim": DS.SIGNAL, "label": "EXCITED"},
	"alert": {"core": DS.SIGNAL_HI, "mid": DS.SIGNAL, "rim": DS.SIGNAL, "label": "ALERT"},
	"proud": {"core": DS.SIGNAL_HI, "mid": DS.SIGNAL, "rim": DS.SIGNAL, "label": "PROUD"},
	"thinking": {"core": DS.SIGNAL_HI, "mid": DS.SIGNAL, "rim": DS.SIGNAL, "label": "THINKING"},
	"sleeping": {"core": DS.SIGNAL_HI, "mid": DS.SIGNAL, "rim": DS.SIGNAL, "label": "RESTING"},
	"combat": {"core": DS.SIGNAL_HI, "mid": DS.SIGNAL, "rim": DS.SIGNAL, "label": "COMBAT"},
	"guide": {"core": DS.SIGNAL_HI, "mid": DS.SIGNAL, "rim": DS.SIGNAL, "label": "GUIDING"},
}

const ZONE_KEYS: Array[String] = ["top_left", "top_center", "bottom_left", "bottom_center", "bottom_right", "world"]
## Bottom-right budget is 344 x 72: Lumi (56) plus one gap (8) leaves this much for the prompt plate.
const PROMPT_GAP: float = 8.0
const PROMPT_MAX_W: float = 280.0
const GAZE_REDRAW_STEP: float = 0.02


class LumiPrompt extends DS.DSPromptPlate:
	## The system prompt plate, held to the width the bottom-right zone leaves beside Lumi.
	func fit_width(max_w: float) -> void:
		var sb: StyleBox = get_theme_stylebox("panel")
		var chrome: float = sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT)
		if _keycap.visible:
			chrome += _keycap.custom_minimum_size.x + float(DS.SPACE_MD)
		var one_line_w: float = DS.text_size(_text.text, DS.Type.LABEL).x + 2.0
		_text.custom_minimum_size = Vector2(minf(max_w - chrome, one_line_w), 0.0)
		reset_size()


var form_id: String = "halftone_bust"
var mood_id: String = "calm"
var interactive: bool = true
var show_backdrop_plate: bool = false

var _gaze_cur: Vector2 = Vector2.ZERO
var _morph_t: float = 0.0
var _hovered: bool = false
var _hud_docked: bool = false
var _gaze_timer: Timer = null
var _prompt: LumiPrompt = null
var _prompt_action: String = ""


func _init() -> void:
	custom_minimum_size = Vector2(DS.LUMI_SIZE, DS.LUMI_SIZE)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE
	if interactive:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))
	resized.connect(_place_prompt)


func _set_hovered(val: bool) -> void:
	if _hovered != val:
		_hovered = val
		companion_hovered.emit(val)
		queue_redraw()


# =============================================================================
# Form, mood, gaze
# =============================================================================
func set_form(p_form: String) -> void:
	var norm := p_form.strip_edges().to_lower()
	if not FORM_LABELS.has(norm):
		norm = "halftone_bust"
	if form_id != norm:
		form_id = norm
		queue_redraw()


func cycle_form() -> String:
	var idx: int = FORM_ORDER.find(form_id)
	var nxt: String = FORM_ORDER[(idx + 1) % FORM_ORDER.size()]
	set_form(nxt)
	return nxt


func set_mood(p_mood: String) -> void:
	var norm := p_mood.strip_edges().to_lower()
	if not MOOD_LABELS.has(norm):
		norm = "calm"
	if mood_id != norm:
		mood_id = norm
		queue_redraw()


func get_mood_label() -> String:
	return String(MOOD_LABELS.get(mood_id, "CALM"))


func set_world_target_screen_pos(screen_pt: Vector2, hold_s: float = 0.55) -> void:
	## Lumi looks at a point on screen for hold_s, then looks ahead again. Safe to call every frame:
	## it restarts one timer and only redraws when the gaze really moves.
	if not is_inside_tree():
		return
	var d: Vector2 = screen_pt - get_lumi_rect().get_center()
	if d.length_squared() <= 4.0:
		return
	_set_gaze((d / maxf(180.0, d.length())).limit_length(1.0))
	if _gaze_timer == null:
		_gaze_timer = Timer.new()
		_gaze_timer.one_shot = true
		_gaze_timer.timeout.connect(_set_gaze.bind(Vector2.ZERO))
		add_child(_gaze_timer)
	_gaze_timer.start(maxf(hold_s, 0.05))


func _set_gaze(gaze: Vector2) -> void:
	if _gaze_cur.distance_to(gaze) >= GAZE_REDRAW_STEP or (gaze == Vector2.ZERO and _gaze_cur != Vector2.ZERO):
		_gaze_cur = gaze
		queue_redraw()


func set_preview_state(p_form: String, p_mood: String, p_gaze: Vector2 = Vector2(-0.18, -0.06), _p_clock: float = 1.2) -> void:
	set_form(p_form)
	set_mood(p_mood)
	_gaze_cur = p_gaze.limit_length(1.0)
	_morph_t = 1.0 if mood_id == "thinking" else 0.0
	queue_redraw()


# =============================================================================
# Play HUD companion: one prompt plate and zone rects
# =============================================================================
func set_prompt(prompt: Dictionary) -> void:
	## Keys: `text`, `key` (or `keycap`), `speaker` (default LUMI), `action_id`. An empty dict or an
	## empty text clears the prompt. There is never more than one.
	_hud_docked = true
	# The key rides in the keycap, so a bracket hint left in the words is dropped here.
	var text: String = String(prompt.get("text", "")).replace(String.chr(0x5B), "").replace(String.chr(0x5D), "").strip_edges()
	if text.is_empty():
		_prompt_action = ""
		if _prompt != null and _prompt.visible:
			_prompt.visible = false
		return
	if _prompt == null:
		_prompt = LumiPrompt.new()
		_prompt.name = "LumiPromptPlate"
		_prompt.mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE
		_prompt.gui_input.connect(_on_prompt_input)
		_prompt.resized.connect(_place_prompt)
		_prompt.minimum_size_changed.connect(_place_prompt)
		add_child(_prompt)
	var key: String = String(prompt.get("key", prompt.get("keycap", ""))).strip_edges().to_upper()
	var speaker: String = String(prompt.get("speaker", "LUMI")).strip_edges()
	_prompt_action = String(prompt.get("action_id", ""))
	_prompt.set_prompt(text, key, speaker)
	_prompt.fit_width(PROMPT_MAX_W)
	_prompt.visible = true
	_place_prompt()
	queue_redraw()


func get_prompt_text() -> String:
	return _prompt.get_prompt_text() if (_prompt != null and _prompt.visible) else ""


func has_prompt() -> bool:
	return _prompt != null and _prompt.visible


func get_lumi_rect() -> Rect2:
	## Lumi's own square in viewport pixels.
	var local: Rect2 = _lumi_local_rect()
	return Rect2(global_position + local.position, local.size)


func get_prompt_rect() -> Rect2:
	## The prompt plate in viewport pixels, or an empty rect when no prompt shows.
	if not has_prompt():
		return Rect2()
	return Rect2(global_position + _prompt.position, _prompt.size)


func get_zone_rects() -> Dictionary:
	## Visible parts keyed by Play HUD zone, each an Array[Rect2] in viewport pixels.
	_hud_docked = true
	var out: Dictionary = {}
	for k in ZONE_KEYS:
		var rects: Array[Rect2] = []
		out[k] = rects
	if not is_inside_tree() or not is_visible_in_tree():
		return out
	var mine: Array[Rect2] = out["bottom_right"]
	mine.append(get_lumi_rect())
	if has_prompt():
		mine.append(get_prompt_rect())
	return out


func _lumi_local_rect() -> Rect2:
	## Docked in the HUD she is LUMI_SIZE, in the bottom-right corner of her slot. Anywhere else she
	## fills her rect, centered.
	if _hud_docked:
		var d: float = minf(float(DS.LUMI_SIZE), minf(size.x, size.y))
		return Rect2(size.x - d, size.y - d, d, d)
	var side: float = minf(size.x, size.y)
	return Rect2((size.x - side) * 0.5, (size.y - side) * 0.5, side, side)


func _place_prompt() -> void:
	## The plate is always exactly its minimum size (a wrapped label settles one frame late), and it
	## sits left of Lumi on her baseline.
	if _prompt == null or not _prompt.visible:
		return
	var want_size: Vector2 = _prompt.get_combined_minimum_size()
	if not _prompt.size.is_equal_approx(want_size):
		_prompt.size = want_size
	var lumi: Rect2 = _lumi_local_rect()
	var want := Vector2(roundf(lumi.position.x - PROMPT_GAP - want_size.x), roundf(size.y - want_size.y))
	if not _prompt.position.is_equal_approx(want):
		_prompt.position = want


func _on_prompt_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			prompt_activated.emit(_prompt_action)
			_prompt.accept_event()


func _gui_input(event: InputEvent) -> void:
	if not interactive:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			companion_clicked.emit()
			accept_event()


# =============================================================================
# Drawing: one body, one outline, one pair of eyes, one crest per form
# =============================================================================
func _disc(center: Vector2, radius: float, col: Color) -> void:
	draw_circle(center, radius, col, true, -1.0, true)  # ds-allow: Lumi's body is the one sanctioned round form


func _arc(center: Vector2, radius: float, from_rad: float, to_rad: float, col: Color, width: float) -> void:
	draw_arc(center, radius, from_rad, to_rad, 28, col, width, true)  # ds-allow: Lumi's outline and closed eyes


func _draw() -> void:
	var box: Rect2 = _lumi_local_rect()
	var d: float = box.size.x
	if d < 12.0:
		return
	if show_backdrop_plate:
		DS.draw_plate(self, box)
	var c: Vector2 = box.get_center()
	var r: float = d * 0.34
	var stroke: float = maxf(1.5, d / 28.0)
	var ink: Color = DS.INK_ON_SIGNAL
	var outline: Color = DS.INK if _hovered else DS.PLATE

	_disc(c, d * 0.47, DS.SIGNAL_WASH)
	_draw_crest(c, r, d, stroke, outline)
	_disc(c, r + stroke, outline)
	_disc(c, r, DS.SIGNAL)
	_disc(c + Vector2(0.0, -r * 0.14), r * 0.70, DS.SIGNAL_HI)
	_draw_face(c + _gaze_cur * r * 0.26, r, stroke, ink)


func _draw_crest(c: Vector2, r: float, d: float, stroke: float, outline: Color) -> void:
	## The crest is the only thing that differs between forms. Same color, same outline, same bounds.
	match form_id:
		"plush_ghost":
			for sx in [-1.0, 1.0]:
				var ear: Vector2 = c + Vector2(sx * r * 0.72, -r * 0.78)
				_disc(ear, r * 0.30 + stroke, outline)
				_disc(ear, r * 0.30, DS.SIGNAL)
		"vinyl_mech":
			var top: Vector2 = c + Vector2(0.0, -r - d * 0.10)
			draw_line(c + Vector2(0.0, -r), top, outline, stroke + 2.0)
			DS.draw_pip(self, top, maxf(4.0, d * 0.11) + 2.0, outline)
			DS.draw_pip(self, top, maxf(4.0, d * 0.11), DS.SIGNAL)
		"star_charm":
			# Three studs along the top, a crown. Never four corners: that reads as a lock-on reticle.
			for ang in [-0.68, -0.5, -0.32]:
				var p: Vector2 = c + Vector2.from_angle(PI * ang) * (r + d * 0.085)
				DS.draw_pip(self, p, maxf(3.0, d * 0.07) + 2.0, outline)
				DS.draw_pip(self, p, maxf(3.0, d * 0.07), DS.SIGNAL_HI)
		"clover_sprite":
			for sx in [-1.0, 1.0]:
				var leaf: Vector2 = c + Vector2(sx * r * 0.24, -r * 1.02)
				_disc(leaf, r * 0.24 + stroke, outline)
				_disc(leaf, r * 0.24, DS.SIGNAL)
		_:
			pass


func _draw_face(c: Vector2, r: float, stroke: float, ink: Color) -> void:
	var eye_dx: float = r * 0.34
	var eye_y: float = -r * 0.06
	var eye_r: float = r * 0.13
	var left: Vector2 = c + Vector2(-eye_dx, eye_y)
	var right: Vector2 = c + Vector2(eye_dx, eye_y)
	var line_w: float = maxf(1.5, stroke)
	var mood: String = "thinking" if _morph_t >= 0.5 else mood_id
	match mood:
		"proud":
			_arc(left, eye_r * 1.25, PI, TAU, ink, line_w)
			_arc(right, eye_r * 1.25, PI, TAU, ink, line_w)
		"sleeping":
			draw_line(left + Vector2(-eye_r * 1.2, 0.0), left + Vector2(eye_r * 1.2, 0.0), ink, line_w)
			draw_line(right + Vector2(-eye_r * 1.2, 0.0), right + Vector2(eye_r * 1.2, 0.0), ink, line_w)
		"alert", "combat":
			draw_line(left + Vector2(-eye_r * 1.2, -eye_r * 0.9), left + Vector2(eye_r * 1.2, eye_r * 0.3), ink, line_w + 0.5)
			draw_line(right + Vector2(eye_r * 1.2, -eye_r * 0.9), right + Vector2(-eye_r * 1.2, eye_r * 0.3), ink, line_w + 0.5)
		"excited":
			_disc(left, eye_r * 1.35, ink)
			_disc(right, eye_r * 1.35, ink)
		"curious":
			_disc(left, eye_r, ink)
			_disc(right + Vector2(0.0, -eye_r * 0.3), eye_r * 1.35, ink)
		"thinking":
			_disc(left + Vector2(0.0, -eye_r * 0.8), eye_r, ink)
			_disc(right + Vector2(0.0, -eye_r * 0.8), eye_r, ink)
			var pip: float = maxf(2.0, roundf(r * 0.12))
			for i in range(3):
				DS.draw_pip(self, c + Vector2((float(i) - 1.0) * pip * 2.0, r * 0.46), pip, ink)
		_:
			_disc(left, eye_r, ink)
			_disc(right, eye_r, ink)
