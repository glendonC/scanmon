class_name ScanmonDS
extends RefCounted
## SCANMON UI Design System v6 - "Director Swiss-Architectural" (Godot 4.7.2).
##
## Grounded in Destiny 2 (Director, clear PvE / Co-op Raid / PvP taxonomy, Fireteam
## emblem plates, spatial waypoints, World Event banners) + Mirror's Edge Catalyst
## (Swiss architectural minimalism, crisp 2px/4px geometry, high-contrast focus
## inversion, vertical title bars, zero cluttered icon walls).
##
## ONE strict, scalable component library shared across EVERY screen:
##   - DSButton        : ONE button family (PRIMARY / SECONDARY / ACCENT / GHOST / DANGER)
##   - DSTabBar        : ONE horizontal tab bar with 2px active underline & optional keycaps
##   - DSCard          : ONE card shell with optional mode accent edge & crisp hover border
##   - DSListRow       : ONE selectable list row with hairline separation & focus inversion
##   - DSInput         : ONE inset input field with focus/error states
##   - DSModalShell    : ONE modal/drawer shell with dimmed backdrop, 32x32 close & footer
##   - QRCodeView      : ONE ISO/IEC 18004 pure-GDScript QR code renderer
##   - FadedScroll     : Re-exported UIKit.FadedScrollContainer

const UIKit = preload("res://ui/ui_theme_kit.gd")

# =============================================================================
# Canonical v6 Color Tokens (90% Cool Obsidian Architecture · 10% Mode Signal)
# =============================================================================
const BG_CANVAS: Color = Color("#0A0D12")
const BG_ELEVATED: Color = Color("#111620")
const BG_GLASS: Color = Color(0.043, 0.055, 0.078, 0.90)
const BG_GLASS_SUBTLE: Color = Color(0.055, 0.071, 0.102, 0.76)
const SURFACE: Color = Color("#171D29")
const SURFACE_HI: Color = Color("#21293A")
const INPUT_BG: Color = Color("#0C1018")

const HAIRLINE: Color = Color(0.957, 0.949, 0.925, 0.12)
const HAIRLINE_SOFT: Color = Color(0.957, 0.949, 0.925, 0.07)
const HAIRLINE_HI: Color = Color(0.957, 0.949, 0.925, 0.36)

const INK_PRIMARY: Color = Color("#F4F2EC")
const INK_SECONDARY: Color = Color("#B4BDCB")
const INK_MUTED: Color = Color("#737D8E")
const INK_ON_LIGHT: Color = Color("#0A0D12")

const SIGNAL: Color = Color("#D9141E")       # Mirror's Edge Catalyst exact vivid crimson red
const MODE_CITY: Color = Color("#3CC8F0")    # Explore Cities / Portals
const MODE_COURT: Color = Color("#F2B138")   # Battle Courts (PvE 1v1-3v3) & Poise
const MODE_RAID: Color = Color("#D9141E")    # Kaiju Raids (Co-op Bosses) & Danger
const MODE_PVP: Color = Color("#6384FF")     # Live PvP Duels
const MODE_QUEST: Color = Color("#39D99B")   # Field Quests, Ally Jade, Good status

# High-key Mirror's Edge Catalyst Frosted Light Glass tokens (for sunlit World Atlas / Maps)
const LIGHT_GLASS: Color = Color(0.975, 0.968, 0.955, 0.86)
const LIGHT_GLASS_HI: Color = Color(0.992, 0.988, 0.980, 0.95)
const LIGHT_INK: Color = Color("#141923")
const LIGHT_INK_SUB: Color = Color("#465062")
const LIGHT_HAIRLINE: Color = Color(0.08, 0.10, 0.14, 0.16)
const LIGHT_HAIRLINE_HI: Color = Color(0.08, 0.10, 0.14, 0.36)

const SEM_GOOD: Color = MODE_QUEST
const SEM_WARN: Color = MODE_COURT
const SEM_DANGER: Color = MODE_RAID

# =============================================================================
# Strict Sharp Architectural Geometry & Spacing Scale (4px grid)
# =============================================================================
const RADIUS_SHARP: int = 2
const RADIUS_CARD: int = 4
const RADIUS_BADGE: int = 2

const SPACE_XS: int = 4
const SPACE_SM: int = 8
const SPACE_MD: int = 12
const SPACE_LG: int = 16
const SPACE_XL: int = 24


static func compute_safe_margin_x(vp_w: float, base_margin: float = 22.0) -> float:
	## Responsive ultrawide horizontal safe inset: keeps edge-anchored HUD & Atlas chrome
	## comfortably inside the focal field of view on 21:9 / 3440x1440 monitors without ever clipping.
	if vp_w <= 1440.0:
		return base_margin
	return clampf(base_margin + (vp_w - 1440.0) * 0.085, base_margin, 84.0)


static func get_mode_color(mode_kind: String) -> Color:
	match mode_kind.strip_edges().to_lower():
		"city", "cities", "portal", "explore":
			return MODE_CITY
		"court", "duel", "pve", "battle_court":
			return MODE_COURT
		"raid", "kaiju", "boss", "coop":
			return MODE_RAID
		"pvp", "live_pvp", "versus":
			return MODE_PVP
		"quest", "field_quest", "ally", "discovery":
			return MODE_QUEST
		_:
			return SIGNAL


static func make_panel_style(
	bg: Color = SURFACE,
	border: Color = HAIRLINE,
	radius: int = 0,
	pad_h: int = SPACE_LG,
	pad_v: int = SPACE_MD,
	_left_accent: Color = Color(0, 0, 0, 0),
	_left_accent_w: int = 0
) -> StyleBoxFlat:
	## Clean neutral architectural panel - NEVER slaps colored neon borders on cards!
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	var bw: int = 1 if border.a > 0.005 else 0
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.anti_aliasing = true
	return sb


static func draw_fading_strip(
	ci: CanvasItem,
	rect: Rect2,
	left_col: Color,
	right_col: Color = Color(0, 0, 0, 0)
) -> void:
	## Authentic Destiny 2 Nav Mode horizontal fading gradient strip (0px corners, zero border).
	if ci == null or rect.size.x < 4.0 or rect.size.y < 2.0:
		return
	var p0 := rect.position
	var p1 := Vector2(rect.end.x, rect.position.y)
	var p2 := rect.end
	var p3 := Vector2(rect.position.x, rect.end.y)
	ci.draw_polygon(
		PackedVector2Array([p0, p1, p2, p3]),
		PackedColorArray([left_col, right_col, right_col, left_col])
	)


static func draw_catalyst_chamfer(
	ci: CanvasItem,
	rect: Rect2,
	fill: Color,
	border: Color = Color(0, 0, 0, 0),
	chamfer_px: float = 6.0,
	border_w: float = 1.0
) -> void:
	## Authentic Mirror's Edge Catalyst asymmetric chamfered plate (top-left & bottom-right cut).
	if ci == null or rect.size.x < 8.0 or rect.size.y < 8.0:
		return
	var c: float = clampf(chamfer_px, 0.0, minf(rect.size.x, rect.size.y) * 0.4)
	var x0: float = rect.position.x
	var y0: float = rect.position.y
	var x1: float = rect.end.x
	var y1: float = rect.end.y
	var pts := PackedVector2Array([
		Vector2(x0 + c, y0),
		Vector2(x1, y0),
		Vector2(x1, y1 - c),
		Vector2(x1 - c, y1),
		Vector2(x0, y1),
		Vector2(x0, y0 + c),
	])
	if fill.a > 0.004:
		ci.draw_colored_polygon(pts, fill)
	if border.a > 0.004 and border_w > 0.0:
		var closed := pts.duplicate()
		closed.append(pts[0])
		ci.draw_polyline(closed, border, border_w, true)


static func draw_catalyst_diamond(
	ci: CanvasItem,
	center: Vector2,
	radius: float,
	fill: Color = SIGNAL
) -> void:
	## Exact Mirror's Edge Catalyst floating interactive 45-deg crimson diamond + inner white hollow diamond.
	if ci == null or radius < 4.0:
		return
	draw_diamond(ci, center, radius, fill)
	draw_diamond(ci, center, radius * 0.54, Color(0, 0, 0, 0), Color(1.0, 1.0, 1.0, 0.96), 1.5)


static func draw_plate(
	ci: CanvasItem,
	rect: Rect2,
	fill: Color,
	border: Color = HAIRLINE,
	radius: int = RADIUS_CARD,
	border_w: float = 1.0,
	accent_edge_col: Color = Color(0, 0, 0, 0),
	accent_edge_side: String = "left",
	accent_edge_px: float = 3.0
) -> void:
	if ci == null or rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	UIKit.draw_v4_plate(ci, rect, radius, fill, border, border_w, 0.0)
	if accent_edge_col.a > 0.01 and accent_edge_px > 0.5:
		match accent_edge_side:
			"bottom":
				ci.draw_rect(Rect2(rect.position.x, rect.end.y - accent_edge_px, rect.size.x, accent_edge_px), accent_edge_col, true)
			"top":
				ci.draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, accent_edge_px), accent_edge_col, true)
			"right":
				ci.draw_rect(Rect2(rect.end.x - accent_edge_px, rect.position.y, accent_edge_px, rect.size.y), accent_edge_col, true)
			_:
				ci.draw_rect(Rect2(rect.position.x, rect.position.y, accent_edge_px, rect.size.y), accent_edge_col, true)


static func draw_diamond(
	ci: CanvasItem,
	center: Vector2,
	radius: float,
	fill: Color,
	outline: Color = Color(0, 0, 0, 0),
	outline_w: float = 1.4
) -> void:
	## Crisp 45-degree rotated Destiny 2 / Mirror's Edge Catalyst waypoint diamond.
	if ci == null or radius < 1.5:
		return
	var pts := PackedVector2Array([
		center + Vector2(0.0, -radius),
		center + Vector2(radius, 0.0),
		center + Vector2(0.0, radius),
		center + Vector2(-radius, 0.0),
	])
	if fill.a > 0.004:
		ci.draw_colored_polygon(pts, fill)
	if outline.a > 0.004 and outline_w > 0.0:
		var closed := pts.duplicate()
		closed.append(pts[0])
		ci.draw_polyline(closed, outline, outline_w, true)


static func draw_mode_crest(
	ci: CanvasItem,
	mode_kind: String,
	center: Vector2,
	radius: float,
	col: Color
) -> void:
	## Clean geometric Destiny-style mode emblems for Activities & World Event banners.
	if ci == null or radius < 3.0:
		return
	var r: float = radius
	var sw: float = clampf(r * 0.18, 1.2, 2.0)
	match mode_kind.strip_edges().to_lower():
		"city", "cities", "portal", "explore":
			# Globe / Compass diamond with orbital ring
			ci.draw_arc(center, r * 0.86, 0.0, TAU, 24, col, sw, true)
			draw_diamond(ci, center, r * 0.44, col)
		"court", "duel", "pve", "battle_court":
			# Crossed arena chevrons inside sharp hex shield
			UIKit.draw_specimen_glyph(ci, "hex", center, r * 0.90, col, sw, 0.0, false)
			ci.draw_line(center + Vector2(-r * 0.36, -r * 0.36), center + Vector2(r * 0.36, r * 0.36), col, sw, true)
			ci.draw_line(center + Vector2(r * 0.36, -r * 0.36), center + Vector2(-r * 0.36, r * 0.36), col, sw, true)
		"raid", "kaiju", "boss", "coop":
			# Vanguard-style triple chevron / crown monolith
			var crown := PackedVector2Array([
				center + Vector2(0.0, -r * 0.95),
				center + Vector2(r * 0.82, r * 0.15),
				center + Vector2(r * 0.42, r * 0.15),
				center + Vector2(0.0, r * 0.88),
				center + Vector2(-r * 0.42, r * 0.15),
				center + Vector2(-r * 0.82, r * 0.15),
			])
			ci.draw_colored_polygon(crown, col)
		"pvp", "live_pvp", "versus":
			# Twin opposing blades / Crucible wings
			var left_w := PackedVector2Array([
				center + Vector2(-r * 0.88, -r * 0.56),
				center + Vector2(-r * 0.12, 0.0),
				center + Vector2(-r * 0.88, r * 0.56),
				center + Vector2(-r * 0.52, 0.0),
			])
			var right_w := PackedVector2Array([
				center + Vector2(r * 0.88, -r * 0.56),
				center + Vector2(r * 0.12, 0.0),
				center + Vector2(r * 0.88, r * 0.56),
				center + Vector2(r * 0.52, 0.0),
			])
			ci.draw_colored_polygon(left_w, col)
			ci.draw_colored_polygon(right_w, col)
		"quest", "field_quest", "discovery":
			# Optical diamond reticle with inner pip
			draw_diamond(ci, center, r * 0.84, Color(0, 0, 0, 0), col, sw)
			draw_diamond(ci, center, r * 0.34, col)
		_:
			draw_diamond(ci, center, r * 0.72, col)


static func make_section_header(
	title_text: String,
	subtitle_text: String = "",
	_accent_col: Color = SIGNAL,
	right_badge_text: String = ""
) -> VBoxContainer:
	## Authentic Mirror's Edge Catalyst / Destiny 2 unboxed typographic header + single 1px hairline rule.
	## ZERO vertical colored bars!
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)

	var col_t := VBoxContainer.new()
	col_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_t.add_theme_constant_override("separation", 2)
	row.add_child(col_t)

	var t_lbl := Label.new()
	t_lbl.text = title_text.to_upper()
	t_lbl.add_theme_font_override("font", UIKit.font_medium())
	t_lbl.add_theme_font_size_override("font_size", 12)
	t_lbl.add_theme_color_override("font_color", INK_PRIMARY)
	col_t.add_child(t_lbl)
	if not subtitle_text.is_empty():
		var s_lbl := UIKit.make_body_label(subtitle_text, 11, INK_MUTED, "regular")
		col_t.add_child(s_lbl)

	if not right_badge_text.is_empty():
		var b_lbl := UIKit.make_mono_label(right_badge_text.to_upper(), 9, INK_SECONDARY, true)
		b_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(b_lbl)

	box.add_child(UIKit.make_hairline(true, Color(1.0, 1.0, 1.0, 0.16)))
	return box


static func make_mode_badge(text_val: String, accent_col: Color = SIGNAL, font_size: int = 9) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := Color(accent_col.r, accent_col.g, accent_col.b, 0.14)
	var bd := Color(accent_col.r, accent_col.g, accent_col.b, 0.52)
	pc.add_theme_stylebox_override("panel", UIKit.make_box(bg, bd, 1, RADIUS_BADGE, 7, 2))
	var lbl := UIKit.make_mono_label(text_val.to_upper(), font_size, accent_col.lightened(0.32), true)
	pc.add_child(lbl)
	return pc


static func make_keycap_badge(key_text: String, inverted: bool = false) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := INK_PRIMARY if inverted else Color(1.0, 1.0, 1.0, 0.08)
	var bd := INK_PRIMARY if inverted else HAIRLINE_HI
	var fg := INK_ON_LIGHT if inverted else INK_PRIMARY
	pc.add_theme_stylebox_override("panel", UIKit.make_box(bg, bd, 1, RADIUS_BADGE, 6, 2))
	var lbl := UIKit.make_mono_label(key_text.to_upper(), 9, fg, true)
	pc.add_child(lbl)
	return pc


static func make_faded_scroll(
	fade_color: Color = BG_CANVAS,
	fade_px: float = 28.0
) -> UIKit.FadedScrollContainer:
	return UIKit.make_faded_scroll(fade_color, fade_px)


# =============================================================================
# 1. DSButton - ONE Unified Architectural Button Family
# =============================================================================
class DSButton extends Control:
	signal pressed

	enum Kind {
		PRIMARY,    # Solid Warm Ivory fill -> Pure White hover (Obsidian ink)
		SECONDARY,  # Obsidian Surface + 1px Hairline -> Elevated + Bright Hairline
		ACCENT,     # Mode-colored high-contrast action
		GHOST,      # Transparent -> Surface lift + Hairline
		DANGER,     # Muted Crimson outline -> Crimson fill on hover
	}

	var caption: String = "ACTION"
	var kind: Kind = Kind.SECONDARY
	var accent_color: Color = Color("#E04E2E")
	var hotkey_text: String = ""
	var show_chevron: bool = false
	var show_signal_dot: bool = false
	var is_active: bool = false
	var disabled: bool = false
	var height_px: float = 38.0
	var compact_font: bool = false

	var _hovered: bool = false
	var _pressed_down: bool = false
	var _touch_index: int = -1
	var _hover_t: float = 0.0
	var _press_t: float = 0.0
	var _tween: Tween = null

	func configure(
		p_caption: String,
		p_kind: Kind = Kind.SECONDARY,
		p_accent: Color = Color("#E04E2E"),
		p_hotkey: String = "",
		p_height: float = 38.0,
		p_chevron: bool = false,
		p_signal_dot: bool = false
	) -> DSButton:
		caption = p_caption.strip_edges().to_upper()
		kind = p_kind
		accent_color = p_accent
		hotkey_text = p_hotkey.strip_edges().to_upper()
		height_px = maxf(24.0, p_height)
		compact_font = height_px <= 32.0
		show_chevron = p_chevron
		show_signal_dot = p_signal_dot
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		focus_mode = Control.FOCUS_ALL
		_sync_min_size()
		queue_redraw()
		return self

	func set_caption(p_caption: String) -> void:
		caption = p_caption.strip_edges().to_upper()
		_sync_min_size()
		queue_redraw()

	func set_active(active: bool) -> void:
		if is_active != active:
			is_active = active
			queue_redraw()

	func set_disabled(is_dis: bool) -> void:
		disabled = is_dis
		mouse_default_cursor_shape = Control.CURSOR_ARROW if disabled else Control.CURSOR_POINTING_HAND
		queue_redraw()

	func set_accent(col: Color) -> void:
		accent_color = col
		queue_redraw()

	func _sync_min_size() -> void:
		var f := UIKit.font_mono_med() if compact_font else UIKit.font_medium()
		var fsz: int = 10 if compact_font else 11
		var tw: float = f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
		var pad: float = 24.0 if compact_font else 32.0
		if show_signal_dot:
			pad += 12.0
		if show_chevron:
			pad += 16.0
		if not hotkey_text.is_empty():
			var hkw: float = UIKit.font_mono_med().get_string_size(hotkey_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 14.0
			pad += maxf(22.0, hkw) + 6.0
		custom_minimum_size = Vector2(ceilf(maxf(tw + pad, 64.0 if compact_font else 96.0)), height_px)

	func _ready() -> void:
		mouse_entered.connect(_on_enter)
		mouse_exited.connect(_on_exit)
		_sync_min_size()

	func _exit_tree() -> void:
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_tween = null

	func _on_enter() -> void:
		if disabled:
			return
		_hovered = true
		_animate(1.0, 0.0)

	func _on_exit() -> void:
		_hovered = false
		if _touch_index == -1:
			_pressed_down = false
		_animate(0.0, 0.0)

	func _animate(th: float, tp: float) -> void:
		if not is_inside_tree():
			_hover_t = th
			_press_t = tp
			queue_redraw()
			return
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_tween = create_tween()
		_tween.set_parallel(true)
		_tween.set_trans(Tween.TRANS_EXPO)
		_tween.set_ease(Tween.EASE_OUT)
		_tween.tween_method(func(v: float):
			_hover_t = v
			queue_redraw()
		, _hover_t, th, 0.13)
		_tween.tween_method(func(v: float):
			_press_t = v
			queue_redraw()
		, _press_t, tp, 0.08)

	func _input(event: InputEvent) -> void:
		if disabled or not is_visible_in_tree():
			return
		if event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed:
				if _touch_index == -1 and get_global_rect().has_point(st.position):
					_touch_index = st.index
					_pressed_down = true
					_animate(0.8, 1.0)
					var vp := get_viewport()
					if vp != null:
						vp.set_input_as_handled()
			elif st.index == _touch_index:
				var fire := get_global_rect().grow(6.0).has_point(st.position)
				_touch_index = -1
				_pressed_down = false
				_animate(0.0, 0.0)
				if fire:
					pressed.emit()
				var vp := get_viewport()
				if vp != null:
					vp.set_input_as_handled()

	func _gui_input(event: InputEvent) -> void:
		if disabled:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.device == InputEvent.DEVICE_ID_EMULATION:
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_pressed_down = true
					_animate(1.0 if _hovered else 0.7, 1.0)
					accept_event()
				else:
					var fire := _pressed_down and Rect2(Vector2.ZERO, size).has_point(mb.position)
					_pressed_down = false
					_animate(1.0 if _hovered else 0.0, 0.0)
					if fire:
						pressed.emit()
					accept_event()
		elif event is InputEventKey and has_focus():
			var ke := event as InputEventKey
			if ke.pressed and not ke.echo and (ke.keycode == KEY_ENTER or ke.keycode == KEY_SPACE):
				pressed.emit()
				accept_event()

	func _draw() -> void:
		if size.x < 16.0 or size.y < 14.0:
			return
		var inset: float = _press_t * 1.0
		var r := Rect2(Vector2(inset, inset), size - Vector2(inset * 2.0, inset * 2.0))
		var cy: float = r.position.y + r.size.y * 0.5
		var alpha_m: float = 0.42 if disabled else 1.0

		var bg: Color
		var border: Color
		var fg: Color
		var is_inverted: bool = (kind == Kind.PRIMARY or is_active)

		if is_inverted:
			bg = Color("#F4F2EC").lerp(Color.WHITE, _hover_t * 0.75)
			border = bg
			fg = Color("#0A0D12")
		elif kind == Kind.ACCENT:
			bg = accent_color.lerp(accent_color.lightened(0.14), _hover_t)
			border = Color(1.0, 1.0, 1.0, 0.22 + 0.25 * _hover_t)
			fg = Color("#0A0D12") if bg.get_luminance() > 0.56 else Color("#F4F2EC")
		elif kind == Kind.DANGER:
			var d_base := Color(0.91, 0.28, 0.28, 0.14)
			var d_hov := Color("#E84848")
			bg = d_base.lerp(d_hov, _hover_t)
			border = Color(0.91, 0.28, 0.28, 0.55).lerp(Color("#FCA5A5"), _hover_t)
			fg = Color("#FECACA").lerp(Color("#0A0D12"), _hover_t)
		elif kind == Kind.GHOST:
			bg = Color(0.13, 0.16, 0.23, 0.0).lerp(Color("#21293A"), _hover_t)
			border = Color(0.957, 0.949, 0.925, 0.0).lerp(Color(0.957, 0.949, 0.925, 0.36), _hover_t)
			fg = Color("#B4BDCB").lerp(Color("#F4F2EC"), _hover_t)
		else:
			bg = Color("#171D29").lerp(Color("#21293A"), _hover_t)
			border = Color(0.957, 0.949, 0.925, 0.14).lerp(Color(0.957, 0.949, 0.925, 0.44), _hover_t)
			fg = Color("#F4F2EC")

		bg.a *= alpha_m
		border.a *= alpha_m
		fg.a *= alpha_m

		UIKit.draw_v4_plate(self, r, 0, bg, border, 1.0, 0.0)

		var f := UIKit.font_mono_med() if compact_font else UIKit.font_medium()
		var fsz: int = 10 if compact_font else 11
		var tw: float = f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
		var by: float = cy + (f.get_ascent(fsz) - f.get_descent(fsz)) * 0.5 - 0.5

		# Layout left-aligned when chevron/hotkey present, or centered when clean CTA
		var right_reserve: float = 0.0
		if show_chevron:
			right_reserve += 20.0
		if not hotkey_text.is_empty():
			var hkw: float = maxf(18.0, UIKit.font_mono_med().get_string_size(hotkey_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 10.0)
			right_reserve += hkw + 10.0

		var left_x: float
		if show_chevron or not hotkey_text.is_empty():
			left_x = r.position.x + 14.0 + (_hover_t * 1.5)
			if show_signal_dot:
				draw_circle(Vector2(left_x + 2.0, cy), 3.0, accent_color)
				left_x += 12.0
		else:
			var content_w: float = tw + (12.0 if show_signal_dot else 0.0)
			left_x = r.position.x + maxf(10.0, (r.size.x - content_w) * 0.5)
			if show_signal_dot:
				draw_circle(Vector2(left_x + 3.0, cy), 3.0, accent_color)
				left_x += 12.0

		var avail_w: float = maxf(24.0, r.end.x - left_x - right_reserve - 8.0)
		draw_string(f, Vector2(left_x, by), caption, HORIZONTAL_ALIGNMENT_LEFT, avail_w, fsz, fg)

		if not hotkey_text.is_empty():
			var mf := UIKit.font_mono_med()
			var hksz := mf.get_string_size(hotkey_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9)
			var hkw: float = maxf(18.0, hksz.x + 10.0)
			var hkh: float = 17.0
			var hkx: float = r.end.x - hkw - (24.0 if show_chevron else 10.0)
			var hk_bg := Color(0.04, 0.05, 0.07, 0.14) if is_inverted else Color(1.0, 1.0, 1.0, 0.08)
			var hk_bd := Color(0.04, 0.05, 0.07, 0.28) if is_inverted else Color(0.957, 0.949, 0.925, 0.22)
			UIKit.draw_v4_plate(self, Rect2(hkx, cy - hkh * 0.5, hkw, hkh), 2, hk_bg, hk_bd, 1.0)
			var hk_by: float = cy + (mf.get_ascent(9) - mf.get_descent(9)) * 0.5 - 0.5
			draw_string(mf, Vector2(hkx + (hkw - hksz.x) * 0.5, hk_by), hotkey_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, fg)

		if show_chevron:
			var ax: float = r.end.x - 14.0 + _hover_t * 2.0
			draw_line(Vector2(ax - 3.5, cy - 3.5), Vector2(ax, cy), fg, 1.35, true)
			draw_line(Vector2(ax - 3.5, cy + 3.5), Vector2(ax, cy), fg, 1.35, true)


# =============================================================================
# 2. DSTabBar - ONE Unified Horizontal Tab Bar (Destiny 2 + Catalyst Underline)
# =============================================================================
class DSTabBar extends Control:
	signal tab_selected(tab_id: String)

	var _tabs: Array[Dictionary] = []   # [{id, label, badge, accent}]
	var _active_id: String = ""
	var _hovered_idx: int = -1
	var _rects: Array[Rect2] = []
	var accent_color: Color = Color("#E04E2E")
	var bar_height: float = 40.0
	var compact_mode: bool = false

	func configure_tabs(tabs: Array[Dictionary], initial_id: String = "", p_accent: Color = Color("#E04E2E"), p_compact: bool = false) -> DSTabBar:
		_tabs = tabs.duplicate(true)
		accent_color = p_accent
		compact_mode = p_compact
		bar_height = 34.0 if compact_mode else 42.0
		if not initial_id.is_empty():
			_active_id = initial_id
		elif not _tabs.is_empty():
			_active_id = String(_tabs[0].get("id", ""))
		mouse_filter = Control.MOUSE_FILTER_STOP
		_recompute_layout()
		queue_redraw()
		return self

	func set_active_tab(tab_id: String, emit_sig: bool = false) -> void:
		if _active_id != tab_id:
			_active_id = tab_id
			queue_redraw()
		if emit_sig:
			tab_selected.emit(_active_id)

	func get_active_tab() -> String:
		return _active_id

	func set_tab_badge(tab_id: String, badge_text: String) -> void:
		for t in _tabs:
			if String(t.get("id", "")) == tab_id:
				t["badge"] = badge_text
				_recompute_layout()
				queue_redraw()
				return

	func _ready() -> void:
		mouse_exited.connect(func():
			if _hovered_idx != -1:
				_hovered_idx = -1
				mouse_default_cursor_shape = Control.CURSOR_ARROW
				queue_redraw()
		)
		resized.connect(_recompute_layout)
		_recompute_layout()

	func _recompute_layout() -> void:
		_rects.clear()
		var mono := UIKit.font_mono_med()
		var fsz: int = 10 if compact_mode else 11
		var pad_x: float = 12.0 if compact_mode else 18.0
		var cur_x: float = 0.0
		for t in _tabs:
			var lbl := String(t.get("label", "")).to_upper()
			var badge := String(t.get("badge", "")).to_upper()
			var tw: float = mono.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			var bw: float = 0.0
			if not badge.is_empty():
				bw = mono.get_string_size(badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x + 14.0
			var w: float = ceilf(tw + bw + pad_x * 2.0)
			_rects.append(Rect2(cur_x, 0.0, w, bar_height))
			cur_x += w + 4.0
		custom_minimum_size = Vector2(maxf(cur_x, 120.0), bar_height)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var pos := (event as InputEventMouseMotion).position
			var hit: int = -1
			for i in range(_rects.size()):
				if _rects[i].has_point(pos):
					hit = i
					break
			if hit != _hovered_idx:
				_hovered_idx = hit
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hit >= 0 else Control.CURSOR_ARROW
				queue_redraw()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				for i in range(_rects.size()):
					if _rects[i].has_point(mb.position):
						var tid := String(_tabs[i].get("id", ""))
						if not tid.is_empty():
							_active_id = tid
							queue_redraw()
							tab_selected.emit(tid)
						accept_event()
						return

	func _draw() -> void:
		if _rects.size() != _tabs.size():
			_recompute_layout()
		# Full-width quiet architectural bottom rule
		draw_line(Vector2(0.0, size.y - 1.0), Vector2(size.x, size.y - 1.0), Color(0.957, 0.949, 0.925, 0.12), 1.0)

		var mono := UIKit.font_mono_med()
		var fsz: int = 10 if compact_mode else 11
		var pad_x: float = 12.0 if compact_mode else 18.0
		for i in range(_tabs.size()):
			var t: Dictionary = _tabs[i]
			var r: Rect2 = _rects[i]
			var tid := String(t.get("id", ""))
			var lbl := String(t.get("label", "")).to_upper()
			var badge := String(t.get("badge", "")).to_upper()
			var is_act: bool = (tid == _active_id)
			var is_hov: bool = (i == _hovered_idx)
			var tab_acc: Color = t.get("accent", accent_color) if t.has("accent") else accent_color

			if is_act:
				draw_rect(Rect2(r.position.x, 0.0, r.size.x, size.y - 2.0), Color(1.0, 1.0, 1.0, 0.06), true)
				draw_rect(Rect2(r.position.x, size.y - 2.5, r.size.x, 2.5), tab_acc, true)
			elif is_hov:
				draw_rect(Rect2(r.position.x, 0.0, r.size.x, size.y - 1.0), Color(1.0, 1.0, 1.0, 0.03), true)

			var fg: Color = Color("#F4F2EC") if is_act else (Color("#D8DEE9") if is_hov else Color("#737D8E"))
			var cy: float = size.y * 0.5
			var by: float = cy + (mono.get_ascent(fsz) - mono.get_descent(fsz)) * 0.5 - 0.5
			draw_string(mono, Vector2(r.position.x + pad_x, by), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, fg)

			if not badge.is_empty():
				var tw: float = mono.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
				var bx: float = r.position.x + pad_x + tw + 7.0
				var btw: float = mono.get_string_size(badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
				var br := Rect2(bx, cy - 7.5, btw + 8.0, 15.0)
				var b_bg := tab_acc if is_act else Color(1.0, 1.0, 1.0, 0.10)
				var b_fg := Color("#0A0D12") if is_act else Color("#B4BDCB")
				UIKit.draw_v4_plate(self, br, 2, b_bg)
				var bby: float = cy + (mono.get_ascent(8) - mono.get_descent(8)) * 0.5 - 0.5
				draw_string(mono, Vector2(bx + 4.0, bby), badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, b_fg)


# =============================================================================
# 3. DSCard - ONE Unified Architectural Card Shell
# =============================================================================
class DSCard extends PanelContainer:
	signal card_clicked

	var body: VBoxContainer = null
	var _accent_col: Color = Color(0, 0, 0, 0)
	var _interactive: bool = false
	var _hovered: bool = false
	var _selected: bool = false
	var _pad_h: int = 16
	var _pad_v: int = 14

	func configure_card(
		accent_col: Color = Color(0, 0, 0, 0),
		interactive: bool = false,
		pad_h: int = 16,
		pad_v: int = 14
	) -> DSCard:
		_accent_col = accent_col
		_interactive = interactive
		_pad_h = pad_h
		_pad_v = pad_v
		if interactive:
			mouse_filter = Control.MOUSE_FILTER_STOP
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		if body == null:
			body = VBoxContainer.new()
			body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			body.add_theme_constant_override("separation", 8)
			add_child(body)
		_refresh_style()
		return self

	func set_selected(sel: bool) -> void:
		if _selected != sel:
			_selected = sel
			_refresh_style()

	func _ready() -> void:
		if body == null:
			configure_card()
		mouse_entered.connect(func():
			if _interactive:
				_hovered = true
				_refresh_style()
		)
		mouse_exited.connect(func():
			if _interactive:
				_hovered = false
				_refresh_style()
		)

	func _gui_input(event: InputEvent) -> void:
		if not _interactive:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				card_clicked.emit()
				accept_event()

	func _refresh_style() -> void:
		## Clean restrained flat surface - ZERO neon colored card outlines!
		var bg := Color(1.0, 1.0, 1.0, 0.08) if (_hovered or _selected) else Color(1.0, 1.0, 1.0, 0.035)
		var bd := Color(1.0, 1.0, 1.0, 0.34) if (_hovered or _selected) else Color(1.0, 1.0, 1.0, 0.11)
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = bd
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(0)
		sb.content_margin_left = _pad_h
		sb.content_margin_right = _pad_h
		sb.content_margin_top = _pad_v
		sb.content_margin_bottom = _pad_v
		sb.anti_aliasing = true
		add_theme_stylebox_override("panel", sb)


# =============================================================================
# 4. DSListRow - ONE Unified Selectable List Row
# =============================================================================
class DSListRow extends PanelContainer:
	signal pressed

	var hbox: HBoxContainer = null
	var _selected: bool = false
	var _hovered: bool = false
	var _accent_col: Color = Color("#E04E2E")

	func configure_row(accent_col: Color = Color("#E04E2E"), min_height: float = 42.0) -> DSListRow:
		_accent_col = accent_col
		custom_minimum_size = Vector2(0.0, min_height)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		if hbox == null:
			hbox = HBoxContainer.new()
			hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hbox.add_theme_constant_override("separation", 10)
			add_child(hbox)
		_refresh_style()
		return self

	func set_selected(sel: bool) -> void:
		if _selected != sel:
			_selected = sel
			_refresh_style()

	func _ready() -> void:
		if hbox == null:
			configure_row()
		mouse_entered.connect(func():
			_hovered = true
			_refresh_style()
		)
		mouse_exited.connect(func():
			_hovered = false
			_refresh_style()
		)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				pressed.emit()
				accept_event()

	func _refresh_style() -> void:
		var bg := Color("#21293A") if _selected else (Color("#1B2230") if _hovered else Color("#131823"))
		var bd := Color(0.957, 0.949, 0.925, 0.44) if _selected else (Color(0.957, 0.949, 0.925, 0.24) if _hovered else Color(0.957, 0.949, 0.925, 0.09))
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = bd
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(0)
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		sb.anti_aliasing = true
		add_theme_stylebox_override("panel", sb)


# =============================================================================
# 5. DSInput - ONE Unified Inset Input Field
# =============================================================================
static func make_input(
	initial_val: String = "",
	placeholder: String = "",
	max_len: int = 64,
	secret: bool = false,
	height_px: float = 38.0
) -> LineEdit:
	var le := LineEdit.new()
	le.text = initial_val
	le.placeholder_text = placeholder
	le.max_length = max_len
	le.secret = secret
	le.custom_minimum_size = Vector2(0.0, height_px)
	le.add_theme_font_override("font", UIKit.font_mono_med())
	le.add_theme_font_size_override("font_size", 12)
	le.add_theme_color_override("font_color", INK_PRIMARY)
	le.add_theme_color_override("font_placeholder_color", INK_MUTED)
	le.add_theme_color_override("caret_color", SIGNAL)
	le.add_theme_stylebox_override("normal", UIKit.make_box(INPUT_BG, HAIRLINE, 1, RADIUS_SHARP, 12, 8))
	le.add_theme_stylebox_override("focus", UIKit.make_box(Color("#121723"), INK_PRIMARY, 1, RADIUS_SHARP, 12, 8))
	le.add_theme_stylebox_override("read_only", UIKit.make_box(INPUT_BG, HAIRLINE_SOFT, 1, RADIUS_SHARP, 12, 8))
	return le


static func set_input_error(le: LineEdit, is_error: bool) -> void:
	if le == null:
		return
	if is_error:
		le.add_theme_stylebox_override("normal", UIKit.make_box(Color(0.28, 0.07, 0.09, 0.55), SEM_DANGER, 1, RADIUS_SHARP, 12, 8))
	else:
		le.add_theme_stylebox_override("normal", UIKit.make_box(INPUT_BG, HAIRLINE, 1, RADIUS_SHARP, 12, 8))


# =============================================================================
# 6. DSModalShell - ONE Unified Modal / Drawer Shell
# =============================================================================
static func make_close_button(btn_name: String = "CloseButton") -> Button:
	var btn := Button.new()
	btn.name = btn_name
	btn.text = "×"
	btn.custom_minimum_size = Vector2(32.0, 32.0)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", UIKit.font_mono_med())
	btn.add_theme_font_size_override("font_size", 15)
	btn.add_theme_color_override("font_color", INK_SECONDARY)
	btn.add_theme_color_override("font_hover_color", INK_ON_LIGHT)
	btn.add_theme_color_override("font_pressed_color", INK_ON_LIGHT)
	btn.add_theme_stylebox_override("normal", UIKit.make_box(SURFACE, HAIRLINE, 1, RADIUS_SHARP, 0, 0))
	btn.add_theme_stylebox_override("hover", UIKit.make_box(INK_PRIMARY, INK_PRIMARY, 1, RADIUS_SHARP, 0, 0))
	btn.add_theme_stylebox_override("pressed", UIKit.make_box(Color.WHITE, Color.WHITE, 1, RADIUS_SHARP, 0, 0))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn


static func make_button(
	caption: String,
	kind: int = DSButton.Kind.SECONDARY,
	accent: Color = SIGNAL,
	hotkey: String = "",
	height_px: float = 38.0,
	chevron: bool = false,
	signal_dot: bool = false
) -> DSButton:
	var b := DSButton.new()
	b.configure(caption, kind, accent, hotkey, height_px, chevron, signal_dot)
	return b


# =============================================================================
# 7. QRCodeView - Canonical ISO/IEC 18004 Pure-GDScript QR Code Renderer
#    Shared by Desktop Optical Scan Studio & Social / Fireteam (zero duplication!)
# =============================================================================
class QRCodeView extends Control:
	const VERSION_SPECS: Array[Dictionary] = [
		{"ver": 1, "size": 21, "data_cw": 19, "ec_cw": 7, "align": []},
		{"ver": 2, "size": 25, "data_cw": 34, "ec_cw": 10, "align": [6, 18]},
		{"ver": 3, "size": 29, "data_cw": 55, "ec_cw": 15, "align": [6, 22]},
		{"ver": 4, "size": 33, "data_cw": 80, "ec_cw": 20, "align": [6, 26]},
		{"ver": 5, "size": 37, "data_cw": 108, "ec_cw": 26, "align": [6, 30]},
		{"ver": 6, "size": 41, "data_cw": 136, "ec_cw": 36, "align": [6, 34]},
	]

	var payload_text: String = "http://127.0.0.1:8787/join/NYC1"
	var _grid_size: int = 25
	var _modules: PackedByteArray = PackedByteArray()

	func _ready() -> void:
		if custom_minimum_size.x < 40.0:
			custom_minimum_size = Vector2(116.0, 116.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_payload(payload_text)

	func set_payload(text: String) -> void:
		payload_text = text.strip_edges()
		if payload_text.is_empty():
			payload_text = "http://127.0.0.1:8787/join/NYC1"
		_encode_qr(payload_text)
		queue_redraw()

	func _encode_qr(text: String) -> void:
		var utf8 := text.to_utf8_buffer()
		var spec: Dictionary = VERSION_SPECS[VERSION_SPECS.size() - 1]
		for s in VERSION_SPECS:
			if utf8.size() + 2 <= int(s["data_cw"]):
				spec = s
				break
		var n: int = int(spec["size"])
		var data_cw: int = int(spec["data_cw"])
		var ec_cw: int = int(spec["ec_cw"])
		_grid_size = n

		var bits: Array[int] = []
		_push_bits(bits, 0b0100, 4)
		var take_len: int = mini(utf8.size(), data_cw - 2)
		_push_bits(bits, take_len, 8)
		for i in range(take_len):
			_push_bits(bits, int(utf8[i]), 8)
		var cap_bits: int = data_cw * 8
		var term: int = mini(4, cap_bits - bits.size())
		for _t in range(term):
			bits.append(0)
		while (bits.size() % 8) != 0:
			bits.append(0)

		var data_bytes: Array[int] = []
		for bi in range(0, bits.size(), 8):
			var v: int = 0
			for k in range(8):
				v = (v << 1) | bits[bi + k]
			data_bytes.append(v)
		var pad_toggle: int = 0
		while data_bytes.size() < data_cw:
			data_bytes.append(0xEC if (pad_toggle % 2 == 0) else 0x11)
			pad_toggle += 1

		var ec_bytes: Array[int] = _rs_compute(data_bytes, ec_cw)
		var all_cw: Array[int] = []
		all_cw.append_array(data_bytes)
		all_cw.append_array(ec_bytes)

		var mat := PackedByteArray()
		mat.resize(n * n)
		mat.fill(0)
		var is_func := PackedByteArray()
		is_func.resize(n * n)
		is_func.fill(0)

		_place_finder(mat, is_func, n, 0, 0)
		_place_finder(mat, is_func, n, n - 7, 0)
		_place_finder(mat, is_func, n, 0, n - 7)

		var align_coords: Array = spec["align"]
		for ay in align_coords:
			for ax in align_coords:
				var cx: int = int(ax)
				var cy: int = int(ay)
				if (cx <= 8 and cy <= 8) or (cx >= n - 9 and cy <= 8) or (cx <= 8 and cy >= n - 9):
					continue
				_place_alignment(mat, is_func, n, cx, cy)

		for i in range(8, n - 8):
			var dark: int = 1 if (i % 2 == 0) else 0
			_set_func(mat, is_func, n, i, 6, dark)
			_set_func(mat, is_func, n, 6, i, dark)

		_set_func(mat, is_func, n, 8, n - 8, 1)
		for i in range(9):
			if i != 6:
				is_func[8 * n + i] = 1
				is_func[i * n + 8] = 1
		for i in range(8):
			is_func[8 * n + (n - 1 - i)] = 1
			is_func[(n - 1 - i) * n + 8] = 1

		var bit_stream: Array[int] = []
		for cw in all_cw:
			for b in range(7, -1, -1):
				bit_stream.append((cw >> b) & 1)
		var b_idx: int = 0
		var x: int = n - 1
		var going_up: bool = true
		while x > 0:
			if x == 6:
				x -= 1
			for step_y in range(n):
				var y: int = (n - 1 - step_y) if going_up else step_y
				for dx in [0, -1]:
					var xx: int = x + dx
					var pos: int = y * n + xx
					if is_func[pos] == 0:
						var bit_v: int = bit_stream[b_idx] if b_idx < bit_stream.size() else 0
						b_idx += 1
						if ((y + xx) % 2) == 0:
							bit_v = 1 - bit_v
						mat[pos] = bit_v
			x -= 2
			going_up = not going_up

		var fmt_bits: int = _compute_format_bits(0b01, 0b000)
		for i in range(15):
			var bit_f: int = (fmt_bits >> i) & 1
			if i < 6:
				mat[i * n + 8] = bit_f
			elif i < 8:
				mat[(i + 1) * n + 8] = bit_f
			elif i == 8:
				mat[8 * n + 7] = bit_f
			else:
				mat[8 * n + (14 - i)] = bit_f
			if i < 8:
				mat[8 * n + (n - 1 - i)] = bit_f
			else:
				mat[(n - 15 + i) * n + 8] = bit_f
		_modules = mat

	static func _push_bits(out: Array[int], val: int, count: int) -> void:
		for i in range(count - 1, -1, -1):
			out.append((val >> i) & 1)

	static func _set_func(mat: PackedByteArray, is_func: PackedByteArray, n: int, x: int, y: int, dark: int) -> void:
		if x >= 0 and x < n and y >= 0 and y < n:
			mat[y * n + x] = dark
			is_func[y * n + x] = 1

	static func _place_finder(mat: PackedByteArray, is_func: PackedByteArray, n: int, ox: int, oy: int) -> void:
		for dy in range(-1, 8):
			for dx in range(-1, 8):
				var xx: int = ox + dx
				var yy: int = oy + dy
				if xx < 0 or xx >= n or yy < 0 or yy >= n:
					continue
				var in_b: bool = (dx >= 0 and dx <= 6 and dy >= 0 and dy <= 6)
				var dark: int = 0
				if in_b and (dx == 0 or dx == 6 or dy == 0 or dy == 6 or (dx >= 2 and dx <= 4 and dy >= 2 and dy <= 4)):
					dark = 1
				_set_func(mat, is_func, n, xx, yy, dark)

	static func _place_alignment(mat: PackedByteArray, is_func: PackedByteArray, n: int, cx: int, cy: int) -> void:
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var dark: int = 1 if (absi(dx) == 2 or absi(dy) == 2 or (dx == 0 and dy == 0)) else 0
				_set_func(mat, is_func, n, cx + dx, cy + dy, dark)

	static func _compute_format_bits(ec_bits: int, mask_bits: int) -> int:
		var data5: int = (ec_bits << 3) | mask_bits
		var rem: int = data5 << 10
		const POLY: int = 0b10100110111
		for i in range(4, -1, -1):
			if ((rem >> (i + 10)) & 1) != 0:
				rem ^= (POLY << i)
		return ((data5 << 10) | rem) ^ 0b101010000010010

	static func _gf_mul(a: int, b: int) -> int:
		var res: int = 0
		var aa: int = a
		var bb: int = b
		while bb > 0:
			if (bb & 1) != 0:
				res ^= aa
			aa <<= 1
			if (aa & 0x100) != 0:
				aa ^= 0x11D
			bb >>= 1
		return res

	static func _rs_compute(data: Array[int], degree: int) -> Array[int]:
		var gen: Array[int] = [1]
		var root: int = 1
		for _i in range(degree):
			var next_g: Array[int] = []
			next_g.resize(gen.size() + 1)
			next_g.fill(0)
			for j in range(gen.size()):
				next_g[j] ^= gen[j]
				next_g[j + 1] ^= _gf_mul(gen[j], root)
			gen = next_g
			root = _gf_mul(root, 2)
		var rem: Array[int] = []
		rem.resize(degree)
		rem.fill(0)
		for b in data:
			var factor: int = b ^ rem[0]
			rem.pop_front()
			rem.append(0)
			for j in range(degree):
				rem[j] ^= _gf_mul(gen[j + 1], factor)
		return rem

	func _draw() -> void:
		if _grid_size <= 0 or _modules.is_empty():
			return
		var side: float = minf(size.x, size.y)
		if side < 32.0:
			return
		var ox: float = (size.x - side) * 0.5
		var oy: float = (size.y - side) * 0.5
		UIKit.draw_v4_plate(self, Rect2(ox, oy, side, side), 2, Color("#F8F7F4"), Color(0.04, 0.05, 0.07, 0.20), 1.0)
		var quiet: int = 2
		var total_cells: float = float(_grid_size + quiet * 2)
		var cell: float = side / total_cells
		var dark_col := Color("#0A0D12")
		for y in range(_grid_size):
			for x in range(_grid_size):
				if _modules[y * _grid_size + x] != 0:
					var rx: float = ox + float(x + quiet) * cell
					var ry: float = oy + float(y + quiet) * cell
					draw_rect(Rect2(rx, ry, ceilf(cell), ceilf(cell)), dark_col, true)
