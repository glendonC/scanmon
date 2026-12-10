class_name ScanmonPillButton
extends Control
## Tactile Full-Pill Action Control (Harmonized Tonal Material-Family & Game HUD System).
##
## Supports deep tonal ink (`DARK`), harmonized tonal light (`LIGHT`), vivid material
## accent (`ACCENT`), frosted white-on-color (`FROSTED_ON_COLOR`), compact chip
## (`CHIP_COMPACT`), and translucent dark-glass game HUD pill (`DARK_GLASS`).
## Lead geometric specimen glyph & trailing directional arrow glide smoothly on hover/press.

const UIKit = preload("res://ui/ui_theme_kit.gd")

signal pressed

enum VariantStyle {
	LIGHT,
	DARK,
	ACCENT,
	FROSTED_ON_COLOR,
	CHIP_COMPACT,
	DARK_GLASS,
}

var caption: String = "STEP INTO NYC"
var glyph_kind: String = "diamond"   # "diamond" | "circle" | "hex" | "triangle"
var show_arrow: bool = true
var variant: VariantStyle = VariantStyle.DARK
var accent_color: Color = Color("#C85631")
var hotkey_badge: String = ""
var is_active_chip: bool = false
var is_disabled_btn: bool = false

# Optional harmonious material-family tonal overrides (zero clashing stark-white!)
var _has_tonal: bool = false
var _tonal_elevated: Color = UIKit.PAPER_ELEVATED
var _tonal_inset: Color = UIKit.PAPER_INSET
var _tonal_hairline: Color = UIKit.HAIRLINE
var _tonal_ink: Color = UIKit.INK_PRIMARY
var _tonal_ink_sec: Color = UIKit.INK_SECONDARY

var _hovered: bool = false
var _pressed_down: bool = false
var _hover_t: float = 0.0
var _press_t: float = 0.0
var _tween: Tween = null


func configure(
	p_caption: String,
	p_glyph_kind: String = "diamond",
	p_variant: VariantStyle = VariantStyle.DARK,
	p_accent: Color = Color("#C85631"),
	p_show_arrow: bool = true,
	p_hotkey: String = ""
) -> void:
	caption = p_caption
	glyph_kind = p_glyph_kind
	variant = p_variant
	accent_color = p_accent
	show_arrow = p_show_arrow
	hotkey_badge = p_hotkey
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_update_min_size()
	queue_redraw()


func set_tonal_palette(pal: Dictionary) -> void:
	if pal.is_empty():
		_has_tonal = false
		queue_redraw()
		return
	_has_tonal = true
	_tonal_elevated = pal.get("drawer_elevated", UIKit.PAPER_ELEVATED)
	_tonal_inset = pal.get("drawer_inset", UIKit.PAPER_INSET)
	_tonal_hairline = pal.get("hairline", UIKit.HAIRLINE)
	_tonal_ink = pal.get("ink_primary", UIKit.INK_PRIMARY)
	_tonal_ink_sec = pal.get("ink_secondary", UIKit.INK_SECONDARY)
	queue_redraw()


func set_accent_color(col: Color) -> void:
	accent_color = col
	queue_redraw()


func set_caption(text_val: String) -> void:
	caption = text_val
	_update_min_size()
	queue_redraw()


func set_active(active: bool) -> void:
	is_active_chip = active
	queue_redraw()


func set_variant(p_variant: VariantStyle) -> void:
	variant = p_variant
	_update_min_size()
	queue_redraw()


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	_update_min_size()


func _update_min_size() -> void:
	var compact: bool = (variant == VariantStyle.CHIP_COMPACT or variant == VariantStyle.DARK_GLASS)
	var font := UIKit.font_mono_med() if compact else UIKit.font_medium()
	var fsize: int = 10 if compact else 12
	var label_str := caption.to_upper()
	var text_w: float = font.get_string_size(label_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var left_pad: float = 24.0 if compact else (26.0 if not show_arrow else 32.0)
	var right_pad: float = (28.0 if show_arrow else 14.0) if compact else (18.0 if not show_arrow else 36.0)
	if not hotkey_badge.is_empty():
		var hk_font := UIKit.font_mono_med()
		var hk_w: float = maxf(hk_font.get_string_size(hotkey_badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 12.0, 20.0)
		right_pad += hk_w + 8.0
	var h: float = 30.0 if compact else (34.0 if variant == VariantStyle.FROSTED_ON_COLOR else 40.0)
	var min_floor: float = 64.0 if (compact or variant == VariantStyle.FROSTED_ON_COLOR) else 136.0
	var min_w: float = maxf(text_w + left_pad + right_pad, min_floor)
	custom_minimum_size = Vector2(ceilf(min_w), h)


func _on_mouse_entered() -> void:
	if is_disabled_btn:
		return
	_hovered = true
	_animate_state(1.0, 0.0)


func _on_mouse_exited() -> void:
	_hovered = false
	_pressed_down = false
	_animate_state(0.0, 0.0)


func _gui_input(event: InputEvent) -> void:
	if is_disabled_btn:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_pressed_down = true
				_animate_state(1.0 if _hovered else 0.6, 1.0)
				accept_event()
			else:
				var was_down := _pressed_down
				_pressed_down = false
				_animate_state(1.0 if _hovered else 0.0, 0.0)
				if was_down and Rect2(Vector2.ZERO, size).has_point(mb.position):
					pressed.emit()
				accept_event()
	elif event is InputEventKey and has_focus():
		var k := event as InputEventKey
		if k.pressed and (k.keycode == KEY_ENTER or k.keycode == KEY_SPACE):
			pressed.emit()
			accept_event()


func _animate_state(target_hover: float, target_press: float) -> void:
	if not is_inside_tree():
		_hover_t = target_hover
		_press_t = target_press
		queue_redraw()
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.set_trans(Tween.TRANS_EXPO)
	_tween.set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_hover_t, _hover_t, target_hover, 0.18)
	_tween.tween_method(_set_press_t, _press_t, target_press, 0.10)


func _set_hover_t(v: float) -> void:
	_hover_t = v
	queue_redraw()


func _set_press_t(v: float) -> void:
	_press_t = v
	queue_redraw()


func _draw() -> void:
	if size.x <= 4.0 or size.y <= 4.0:
		return
	var press_inset: float = _press_t * 0.9
	var rect := Rect2(Vector2(press_inset, press_inset), size - Vector2(press_inset * 2.0, press_inset * 2.0))
	var compact: bool = (variant == VariantStyle.CHIP_COMPACT or variant == VariantStyle.DARK_GLASS)
	# Strictly enforce SCANMON v6 Swiss-Architectural sharp corners (2px everywhere!)
	var radius: int = UIKit.V4_RADIUS_SM

	var bg: Color
	var border: Color
	var fg: Color
	var glyph_col: Color
	var arrow_fg: Color

	match variant:
		VariantStyle.LIGHT:
			# Swiss-Architectural Warm Ivory Hero CTA inversion (Mirror's Edge Catalyst + Destiny 2)
			bg = UIKit.V4_INK_PRIMARY.lerp(Color.WHITE, _hover_t * 0.72)
			border = bg
			fg = UIKit.V4_BG_SOLID
			glyph_col = UIKit.V4_ACCENT
			arrow_fg = UIKit.V4_BG_SOLID
		VariantStyle.ACCENT:
			var acc := accent_color if accent_color.a > 0.01 else UIKit.V4_ACCENT
			bg = acc.lerp(acc.lightened(0.10), _hover_t)
			border = Color(1.0, 1.0, 1.0, 0.24 + 0.18 * _hover_t)
			fg = UIKit.V4_INK_PRIMARY
			glyph_col = UIKit.V4_INK_PRIMARY
			arrow_fg = UIKit.V4_INK_PRIMARY
		VariantStyle.FROSTED_ON_COLOR:
			if is_active_chip:
				bg = UIKit.V4_INK_PRIMARY
				border = UIKit.V4_INK_PRIMARY
				fg = UIKit.V4_BG_SOLID
				glyph_col = UIKit.V4_ACCENT
				arrow_fg = UIKit.V4_BG_SOLID
			else:
				bg = UIKit.V4_GLASS.lerp(UIKit.V4_SURFACE_HI, _hover_t)
				border = UIKit.V4_HAIRLINE.lerp(UIKit.V4_HAIRLINE_HI, _hover_t)
				fg = UIKit.V4_INK_PRIMARY
				glyph_col = UIKit.V4_INK_SECONDARY.lerp(UIKit.V4_INK_PRIMARY, _hover_t)
				arrow_fg = fg
		VariantStyle.DARK_GLASS, VariantStyle.CHIP_COMPACT:
			if is_active_chip:
				bg = UIKit.V4_INK_PRIMARY
				border = UIKit.V4_INK_PRIMARY
				fg = UIKit.V4_BG_SOLID
				glyph_col = UIKit.V4_ACCENT
			else:
				bg = UIKit.V4_GLASS.lerp(UIKit.V4_SURFACE_HI, _hover_t)
				border = UIKit.V4_HAIRLINE.lerp(UIKit.V4_HAIRLINE_HI, _hover_t)
				fg = UIKit.V4_INK_PRIMARY
				glyph_col = UIKit.V4_INK_MUTED.lerp(UIKit.V4_INK_PRIMARY, _hover_t)
			arrow_fg = fg
		_:
			# DARK: restrained neutral obsidian button
			bg = UIKit.V4_SURFACE.lerp(UIKit.V4_SURFACE_HI, _hover_t)
			border = UIKit.V4_HAIRLINE.lerp(UIKit.V4_HAIRLINE_HI, _hover_t)
			fg = UIKit.V4_INK_PRIMARY
			glyph_col = UIKit.V4_INK_MUTED.lerp(UIKit.V4_INK_PRIMARY, _hover_t)
			arrow_fg = UIKit.V4_INK_SECONDARY.lerp(UIKit.V4_INK_PRIMARY, _hover_t)

	UIKit.draw_v4_plate(self, rect, radius, bg, border, 1.0, 0.0)

	var cy: float = rect.position.y + rect.size.y * 0.5

	# 1. Lead quiet geometric specimen glyph
	var glyph_x: float = rect.position.x + (11.0 if compact else 15.0) + _hover_t * 1.5
	var glyph_r: float = 3.2 if compact else 4.2
	UIKit.draw_specimen_glyph(
		self,
		glyph_kind,
		Vector2(glyph_x, cy),
		glyph_r,
		glyph_col,
		1.3,
		0.0,
		is_active_chip
	)

	# 2. Crisp tracked label
	var font := UIKit.font_mono_med() if compact else UIKit.font_medium()
	var fsize: int = 10 if compact else 12
	var label_str := caption.to_upper()
	var ascent: float = font.get_ascent(fsize)
	var descent: float = font.get_descent(fsize)
	var baseline_y: float = cy + (ascent - descent) * 0.5 - 0.5
	var text_x: float = glyph_x + glyph_r + (6.0 if compact else 9.0)
	draw_string(font, Vector2(text_x, baseline_y), label_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, fg)

	# 3. Optional right hotkey keycap (4px architectural radius, never 99px pill!)
	if not hotkey_badge.is_empty():
		var hk_font := UIKit.font_mono_med()
		var hk_sz := hk_font.get_string_size(hotkey_badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 9)
		var hk_w: float = maxf(hk_sz.x + 10.0, 18.0)
		var hk_h: float = 17.0
		var hk_x: float = rect.position.x + rect.size.x - hk_w - (28.0 if show_arrow else 8.0)
		var is_light_fill: bool = (variant == VariantStyle.LIGHT or is_active_chip)
		var hk_bg := Color(0.05, 0.06, 0.09, 0.12) if is_light_fill else Color(1.0, 1.0, 1.0, 0.08)
		var hk_bd := Color(0.05, 0.06, 0.09, 0.24) if is_light_fill else UIKit.V4_HAIRLINE
		UIKit.draw_v4_plate(self, Rect2(Vector2(hk_x, cy - hk_h * 0.5), Vector2(hk_w, hk_h)), UIKit.V4_RADIUS_SM, hk_bg, hk_bd, 1.0)
		var hk_base_y: float = cy + (hk_font.get_ascent(9) - hk_font.get_descent(9)) * 0.5
		var hk_tx_x: float = hk_x + (hk_w - hk_sz.x) * 0.5
		var hk_fg: Color = UIKit.V4_BG_SOLID if is_light_fill else UIKit.V4_INK_SECONDARY
		draw_string(hk_font, Vector2(hk_tx_x, hk_base_y), hotkey_badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, hk_fg)

	# 4. Minimal inline directional chevron -> (no nested circular bubble!)
	if show_arrow:
		var badge_cx: float = rect.position.x + rect.size.x - 16.0 + _hover_t * 2.0
		var ax0: float = badge_cx - 4.0
		var ax1: float = badge_cx + 4.0
		draw_line(Vector2(ax0, cy), Vector2(ax1, cy), arrow_fg, 1.35, true)
		draw_line(Vector2(ax1 - 3.0, cy - 3.0), Vector2(ax1, cy), arrow_fg, 1.35, true)
		draw_line(Vector2(ax1 - 3.0, cy + 3.0), Vector2(ax1, cy), arrow_fg, 1.35, true)
