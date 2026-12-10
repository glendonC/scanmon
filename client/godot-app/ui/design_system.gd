class_name ScanmonDS
extends RefCounted
# ui-system: unified
## SCANMON unified UI system: the single source of truth for every screen.
## Guard: tools/test_ui_unified_system.gd.
##
## One geometry family (square plates, one 2 px radius, 1 px neutral hairlines, 8 px grid), one surface
## family (deep ink plates), one signal color (Lumi's azure) and three gameplay semantics.
## Everything here is either a token, a draw helper for use inside _draw(), or a node factory.
## Draw helpers allocate nothing per call. No file outside this one styles locally.

const GEIST_VAR_PATH: String = "res://assets/fonts/Geist-Variable.ttf"
const GEIST_MONO_PATH: String = "res://assets/fonts/GeistMono-Variable.ttf"

# ds-tokens: begin
# --- Geometry ---
const RADIUS: int = 2
const SQUARE: int = 0
const GRID: int = 8
const HALF: int = 4
const SPACE_XS: int = 4
const SPACE_SM: int = 8
const SPACE_MD: int = 12
const SPACE_LG: int = 16
const SPACE_XL: int = 24
const SPACE_XXL: int = 32
const SPACE_XXXL: int = 48
const MARGIN: int = 24

# --- Component sizes (logical px at 1280x800) ---
const KEYCAP: int = 20
const BTN_H: int = 40
const BTN_H_SM: int = 32
const BTN_H_LG: int = 48
const ROW_H: int = 44
const ROW_H_TALL: int = 52
const TAB_H: int = 40
const INPUT_H: int = 40
const CHIP_H: int = 24
const HEADER_H: int = 56
const INTERACT_H: int = 24
const LUMI_SIZE: int = 56
const DOCK_GAP: int = 8
const SQUAD_GAP: int = 4
const DOCK_TILE: Vector2 = Vector2(64, 72)
const DOCK_SWAP_TILE: Vector2 = Vector2(168, 72)
const SQUAD_CARD: Vector2 = Vector2(256, 48)
const BOSS_HEADER: Vector2 = Vector2(480, 88)
const BOSS_HEADER_BARE: Vector2 = Vector2(480, 56)
const ALERT: Vector2 = Vector2(480, 48)
const COMPASS: Vector2 = Vector2(360, 56)
const COMPASS_BARE: Vector2 = Vector2(360, 24)
const PROMPT_MAX: Vector2 = Vector2(320, 72)
const TICKER_MAX: Vector2 = Vector2(320, 28)
const TOOLTIP_MAX_W: float = 280.0
const TOUCH_MIN: int = 44
const TOUCH_TILE: int = 64
const TOUCH_STICK: int = 128
const TOUCH_KNOB: int = 48
const MARKER_TILE: int = 20
const STEPS_H: int = 28
const CITY_CARD: Vector2 = Vector2(280, 88)
const CODE_CELL: Vector2 = Vector2(48, 56)
const RADAR_MIN: Vector2 = Vector2(280, 220)

# --- World-space nametag LOD ---
const TAG_H_NEAR: int = 36
const TAG_H_MID: int = 20
const TAG_PIP: int = 12
const TAG_CAP_NEAR: int = 3
const TAG_CAP_MID: int = 5
const TAG_CAP_FAR: int = 8
const TAG_RANGE_NEAR: float = 12.0
const TAG_RANGE_MID: float = 30.0
const TAG_RANGE_FAR: float = 60.0

# --- Motion ---
const T_FAST: float = 0.09
const T_BASE: float = 0.16
const T_SLOW: float = 0.24
const T_GHOST_HOLD: float = 0.4

# --- Neutrals: one surface family ---
const CLEAR: Color = Color(0.0, 0.0, 0.0, 0.0)
const PLATE: Color = Color(0.035, 0.043, 0.059, 0.90)
const PLATE_HI: Color = Color(0.086, 0.102, 0.133, 0.96)
const PANEL: Color = Color(0.035, 0.043, 0.059, 0.94)
const INPUT: Color = Color(0.020, 0.027, 0.039, 0.96)
const SCRIM: Color = Color(0.020, 0.027, 0.039, 0.56)
const TRACK: Color = Color(0.953, 0.941, 0.914, 0.16)
const HAIRLINE: Color = Color(0.953, 0.941, 0.914, 0.16)
const HAIRLINE_HI: Color = Color(0.953, 0.941, 0.914, 0.34)
const INK: Color = Color("#F3F0E9")
const INK_2: Color = Color("#C9CED7")
const INK_3: Color = Color("#A9B0BC")
const INK_OFF: Color = Color(0.953, 0.941, 0.914, 0.38)

# --- Signal: exactly one (focus, primary action, selection, tracked objective) ---
const SIGNAL: Color = Color("#45C8FF")
const SIGNAL_HI: Color = Color("#8ADCFF")
const SIGNAL_WASH: Color = Color(0.271, 0.784, 1.0, 0.16)
const INK_ON_SIGNAL: Color = Color("#06090D")

# --- Semantics: gameplay meaning only ---
const SEM_ALLY: Color = Color("#52D273")
const SEM_DANGER: Color = Color("#FF4D4D")
const SEM_BREAK: Color = Color("#FFB020")
const SEM_DANGER_TEXT: Color = Color("#FF958C")

# --- The one light surface: QR modules ---
const QR_LIGHT: Color = Color("#F8F7F4")
const QR_DARK: Color = Color("#0A0D12")

# --- Type scale (base px per Type role) ---
const TYPE_BASE: Array[int] = [40, 22, 16, 14, 13, 12, 13, 20, 32]
const TYPE_FLOOR: int = 12
const TYPE_FLOOR_HUD: int = 13
# ds-tokens: end

const ELLIPSIS: String = "\u2026"
const EXPOSED_WORD: String = "EXPOSED"
const TOOLTIP_NODE: String = "DSTooltip"

## Every kind draw_glyph knows. Anything else draws a square pip.
const GLYPH_KINDS: Array[String] = [
	"close", "chevron_right", "chevron_left", "chevron_down", "chevron_up", "check", "plus", "minus", "alert",
	"arrow_up", "target", "recall", "team", "swap", "lock", "map", "scan", "studio", "photo", "atlas", "time",
	"night", "help", "burst", "dodge", "person", "strike",
]

enum Type { DISPLAY, TITLE, HEADING, BODY, LABEL, CAPTION, NUM, NUM_LG, NUM_XL }
enum Face { DISPLAY_LIGHT, LIGHT, REGULAR, MEDIUM, MONO, MONO_MEDIUM }
enum Tone { NEUTRAL, SIGNAL, DANGER, BREAK, ALLY, OFF }
enum Faction { NEUTRAL, ALLY, ENEMY }
enum TagTier { NEAR, MID, FAR }
enum BarKind { HP_ALLY, HP_ENEMY, BREAK }
enum SquadState { ACTIVE, BENCHED, DOWN }
enum MarkerState { IDLE, CURRENT, SELECTED, LOCKED }

## State flags for draw_city_card and draw_roster_row.
const ITEM_SELECTED: int = 1
const ITEM_LOCKED: int = 2
const ITEM_HOVER: int = 4
const ITEM_CURRENT: int = 8
const ITEM_DONE: int = 16
const ITEM_EMPTY: int = 32

const DOCK_ACTIVE: int = 1
const DOCK_DISABLED: int = 2
const DOCK_HOVER: int = 4
const DOCK_PRESSED: int = 8

const COMPASS_MARKS: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

static var _faces: Array[Font] = []
static var _base_geist: FontFile = null
static var _base_mono: FontFile = null
static var _sb: StyleBoxFlat = null
static var _poly: PackedVector2Array = PackedVector2Array()


# =============================================================================
# Type
# =============================================================================
static func ensure_fonts() -> bool:
	if _faces.size() == Face.size():
		return true
	var geist_bytes := FileAccess.get_file_as_bytes(GEIST_VAR_PATH)
	var mono_bytes := FileAccess.get_file_as_bytes(GEIST_MONO_PATH)
	if geist_bytes.is_empty() or mono_bytes.is_empty():
		push_error("ScanmonDS: missing bundled Geist variable fonts in res://assets/fonts/")
		return false
	_base_geist = FontFile.new()
	_base_geist.data = geist_bytes
	_base_geist.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	_base_geist.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	_base_mono = FontFile.new()
	_base_mono.data = mono_bytes
	_base_mono.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	_base_mono.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	_faces = [
		_variation(_base_geist, 300, false, -1),
		_variation(_base_geist, 300, false, 0),
		_variation(_base_geist, 400, false, 0),
		_variation(_base_geist, 500, false, 1),
		_variation(_base_mono, 400, true, 1),
		_variation(_base_mono, 500, true, 1),
	]
	return true


static func _variation(base: FontFile, weight: int, tabular: bool, spacing: int) -> FontVariation:
	var ts := TextServerManager.get_primary_interface()
	var tag_wght: int = ts.name_to_tag("wght") if ts != null else 2003265652
	var tag_tnum: int = ts.name_to_tag("tnum") if ts != null else 1953396077
	var fv := FontVariation.new()
	fv.base_font = base
	fv.variation_opentype = {tag_wght: weight}
	if tabular:
		fv.opentype_features = {tag_tnum: 1}
	fv.spacing_glyph = spacing
	return fv


static func font_face(face: int) -> Font:
	if not ensure_fonts():
		return ThemeDB.fallback_font
	return _faces[clampi(face, 0, _faces.size() - 1)]


static func ui_scale(vp_size: Vector2) -> float:
	## The one scale rule. 1.0 at 1280x800 and 1720x720; grows in 1/8 steps, capped at 2.0.
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return 1.0
	return clampf(floorf(minf(vp_size.x / 1280.0, vp_size.y / 720.0) * 8.0) / 8.0, 1.0, 2.0)


static func type_font(role: int) -> Font:
	match role:
		Type.DISPLAY:
			return font_face(Face.DISPLAY_LIGHT)
		Type.BODY:
			return font_face(Face.REGULAR)
		Type.CAPTION, Type.NUM, Type.NUM_LG, Type.NUM_XL:
			return font_face(Face.MONO_MEDIUM)
		_:
			return font_face(Face.MEDIUM)


static func type_size(role: int, vp_size: Vector2 = Vector2.ZERO) -> int:
	var base: int = TYPE_BASE[clampi(role, 0, TYPE_BASE.size() - 1)]
	return int(roundf(float(base) * ui_scale(vp_size)))


static func text_size(text: String, role: int = Type.BODY, vp_size: Vector2 = Vector2.ZERO) -> Vector2:
	var px: int = type_size(role, vp_size)
	return type_font(role).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)


static func style_label(lbl: Label, role: int = Type.BODY, color: Color = INK, vp_size: Vector2 = Vector2.ZERO) -> void:
	if lbl == null:
		return
	lbl.add_theme_font_override("font", type_font(role))
	lbl.add_theme_font_size_override("font_size", type_size(role, vp_size))
	lbl.add_theme_color_override("font_color", color)
	lbl.uppercase = (role == Type.CAPTION)


static func make_label(text: String, role: int = Type.BODY, color: Color = INK, vp_size: Vector2 = Vector2.ZERO) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	style_label(lbl, role, color, vp_size)
	return lbl


static func draw_text(
	ci: CanvasItem,
	rect: Rect2,
	text: String,
	role: int = Type.BODY,
	color: Color = INK,
	align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT,
	vp_size: Vector2 = Vector2.ZERO
) -> void:
	## One line of text, vertically centered in rect and clipped to its width.
	if ci == null or text.is_empty() or rect.size.x < 2.0:
		return
	var f := type_font(role)
	var px: int = type_size(role, vp_size)
	var by: float = rect.position.y + rect.size.y * 0.5 + (f.get_ascent(px) - f.get_descent(px)) * 0.5
	ci.draw_string(f, Vector2(rect.position.x, roundf(by)), text, align, rect.size.x, px, color)


static func fit_text(text: String, role: int, max_w: float, vp_size: Vector2 = Vector2.ZERO) -> String:
	## The text itself when it fits max_w, otherwise its longest prefix plus an ellipsis. Call it on
	## redraw or on a setter, never per frame.
	if text.is_empty() or max_w <= 0.0:
		return text
	var f := type_font(role)
	var px: int = type_size(role, vp_size)
	if f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x <= max_w:
		return text
	var n: int = text.length() - 1
	while n > 1:
		var cut: String = text.substr(0, n).strip_edges(false, true) + ELLIPSIS
		if f.get_string_size(cut, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x <= max_w:
			return cut
		n -= 1
	return ELLIPSIS


# =============================================================================
# Color helpers
# =============================================================================
static func alpha(col: Color, a: float) -> Color:
	return Color(col.r, col.g, col.b, a)


static func mix_over(base: Color, wash: Color) -> Color:
	## wash composited over base, keeping the base alpha (used for the selected tint).
	return Color(
		lerpf(base.r, wash.r, wash.a), lerpf(base.g, wash.g, wash.a), lerpf(base.b, wash.b, wash.a), base.a)


static func tone_color(tone: int) -> Color:
	match tone:
		Tone.SIGNAL:
			return SIGNAL
		Tone.DANGER:
			return SEM_DANGER
		Tone.BREAK:
			return SEM_BREAK
		Tone.ALLY:
			return SEM_ALLY
		Tone.OFF:
			return INK_OFF
		_:
			return INK_2


static func faction_color(faction: int) -> Color:
	match faction:
		Faction.ALLY:
			return SEM_ALLY
		Faction.ENEMY:
			return SEM_DANGER
		_:
			return INK_2


static func bar_color(kind: int) -> Color:
	match kind:
		BarKind.HP_ENEMY:
			return SEM_DANGER
		BarKind.BREAK:
			return SEM_BREAK
		_:
			return SEM_ALLY


# =============================================================================
# Plates, scrims, rules
# =============================================================================
static func style_plate(
	fill: Color = PLATE,
	border: Color = HAIRLINE,
	pad_h: int = SPACE_MD,
	pad_v: int = SPACE_SM
) -> StyleBoxFlat:
	## The only StyleBoxFlat factory. Use for PanelContainer, Button and LineEdit overrides.
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(1 if border.a > 0.004 else 0)
	sb.set_corner_radius_all(RADIUS)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.anti_aliasing = true
	return sb


static func make_plate(fill: Color = PLATE, pad_h: int = SPACE_MD, pad_v: int = SPACE_SM) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", style_plate(fill, HAIRLINE, pad_h, pad_v))
	return pc


static func make_panel(pad: int = SPACE_XL) -> PanelContainer:
	return make_plate(PANEL, pad, pad)


static func make_scrim(color: Color = SCRIM) -> ColorRect:
	## Full-rect dim behind a modal. The world stays visible through it.
	var cr := ColorRect.new()
	cr.color = color
	cr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cr.mouse_filter = Control.MOUSE_FILTER_STOP
	return cr


static func make_hairline(horizontal: bool = true, color: Color = HAIRLINE) -> ColorRect:
	var line := ColorRect.new()
	line.color = color
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if horizontal:
		line.custom_minimum_size = Vector2(0.0, 1.0)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		line.custom_minimum_size = Vector2(1.0, 0.0)
		line.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return line


static func make_row(separation: int = SPACE_SM) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", separation)
	return hb


static func make_col(separation: int = SPACE_SM) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", separation)
	return vb


static func _scratch() -> StyleBoxFlat:
	if _sb == null:
		_sb = StyleBoxFlat.new()
		_sb.set_corner_radius_all(RADIUS)
		_sb.anti_aliasing = true
	return _sb


static func draw_plate(
	ci: CanvasItem,
	rect: Rect2,
	fill: Color = PLATE,
	border: Color = HAIRLINE,
	radius: int = RADIUS,
	border_w: float = 1.0,
	accent_edge_col: Color = CLEAR,
	accent_edge_side: String = "",
	_accent_edge_px: float = 0.0
) -> void:
	## The one plate. Any radius above zero becomes RADIUS; anything thinner than 8 px is square.
	## The last three arguments are legacy: only a "bottom" edge survives, as a selection underline.
	if ci == null or rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	var r := Rect2(rect.position.round(), rect.size.round())
	var has_border: bool = border.a > 0.004 and border_w > 0.0
	if radius <= 0 or minf(r.size.x, r.size.y) < 8.0:
		if fill.a > 0.004:
			ci.draw_rect(r, fill, true)
		if has_border:
			ci.draw_rect(r.grow(-0.5), border, false, 1.0)
	else:
		var sb := _scratch()
		sb.bg_color = fill
		sb.border_color = border
		sb.set_border_width_all(1 if has_border else 0)
		ci.draw_style_box(sb, r)
	if accent_edge_side == "bottom" and accent_edge_col.a > 0.01:
		draw_underline(ci, r, accent_edge_col)


static func draw_scrim(ci: CanvasItem, rect: Rect2, color: Color = SCRIM) -> void:
	if ci != null:
		ci.draw_rect(rect, color, true)


static func draw_hairline(ci: CanvasItem, from: Vector2, to: Vector2, color: Color = HAIRLINE) -> void:
	if ci == null:
		return
	if is_equal_approx(from.y, to.y):
		ci.draw_rect(Rect2(minf(from.x, to.x), roundf(from.y), absf(to.x - from.x), 1.0), color, true)
	elif is_equal_approx(from.x, to.x):
		ci.draw_rect(Rect2(roundf(from.x), minf(from.y, to.y), 1.0, absf(to.y - from.y)), color, true)
	else:
		ci.draw_line(from, to, color, 1.0, true)


static func draw_underline(ci: CanvasItem, rect: Rect2, color: Color = SIGNAL, px: float = 2.0) -> void:
	## Selection, focus and recommended-action mark: a square bar along the bottom edge of rect.
	if ci != null and rect.size.x >= 2.0:
		ci.draw_rect(Rect2(rect.position.x, rect.end.y - px, rect.size.x, px), color, true)


static func draw_icon_tile(ci: CanvasItem, rect: Rect2, fill: Color = PLATE_HI, border: Color = HAIRLINE) -> void:
	draw_plate(ci, rect, fill, border)


static func draw_pip(ci: CanvasItem, center: Vector2, size: float = 8.0, color: Color = SIGNAL) -> void:
	## The square marker of the family (replaces dots, diamonds and rings).
	if ci != null and size >= 1.0:
		var half: float = size * 0.5
		ci.draw_rect(Rect2(roundf(center.x - half), roundf(center.y - half), size, size), color, true)


static func draw_glyph(ci: CanvasItem, kind: String, rect: Rect2, color: Color = INK, weight: float = 1.5) -> void:
	## Chrome glyphs built from straight strokes and squares only.
	if ci == null or rect.size.x < 6.0 or rect.size.y < 6.0:
		return
	var c: Vector2 = rect.get_center()
	var r: float = minf(rect.size.x, rect.size.y) * 0.5 * 0.62
	match kind:
		"close":
			ci.draw_line(c + Vector2(-r, -r), c + Vector2(r, r), color, weight, true)
			ci.draw_line(c + Vector2(r, -r), c + Vector2(-r, r), color, weight, true)
		"chevron_right":
			ci.draw_line(c + Vector2(-r * 0.4, -r * 0.8), c + Vector2(r * 0.4, 0.0), color, weight, true)
			ci.draw_line(c + Vector2(-r * 0.4, r * 0.8), c + Vector2(r * 0.4, 0.0), color, weight, true)
		"chevron_left":
			ci.draw_line(c + Vector2(r * 0.4, -r * 0.8), c + Vector2(-r * 0.4, 0.0), color, weight, true)
			ci.draw_line(c + Vector2(r * 0.4, r * 0.8), c + Vector2(-r * 0.4, 0.0), color, weight, true)
		"chevron_down":
			ci.draw_line(c + Vector2(-r * 0.8, -r * 0.4), c + Vector2(0.0, r * 0.4), color, weight, true)
			ci.draw_line(c + Vector2(r * 0.8, -r * 0.4), c + Vector2(0.0, r * 0.4), color, weight, true)
		"chevron_up":
			ci.draw_line(c + Vector2(-r * 0.8, r * 0.4), c + Vector2(0.0, -r * 0.4), color, weight, true)
			ci.draw_line(c + Vector2(r * 0.8, r * 0.4), c + Vector2(0.0, -r * 0.4), color, weight, true)
		"check":
			ci.draw_line(c + Vector2(-r, 0.0), c + Vector2(-r * 0.3, r * 0.7), color, weight, true)
			ci.draw_line(c + Vector2(-r * 0.3, r * 0.7), c + Vector2(r, -r * 0.7), color, weight, true)
		"plus":
			ci.draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), color, weight, true)
			ci.draw_line(c + Vector2(0.0, -r), c + Vector2(0.0, r), color, weight, true)
		"minus":
			ci.draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), color, weight, true)
		"alert":
			var bar_w: float = maxf(2.0, roundf(r * 0.32))
			ci.draw_rect(Rect2(roundf(c.x - bar_w * 0.5), roundf(c.y - r), bar_w, roundf(r * 1.2)), color, true)
			ci.draw_rect(Rect2(roundf(c.x - bar_w * 0.5), roundf(c.y + r - bar_w), bar_w, bar_w), color, true)
		"arrow_up":
			ci.draw_line(c + Vector2(0.0, r), c + Vector2(0.0, -r), color, weight, true)
			ci.draw_line(c + Vector2(-r * 0.7, -r * 0.3), c + Vector2(0.0, -r), color, weight, true)
			ci.draw_line(c + Vector2(r * 0.7, -r * 0.3), c + Vector2(0.0, -r), color, weight, true)
		"target":
			var box: float = roundf(r * 1.1)
			ci.draw_rect(Rect2(roundf(c.x - box * 0.5) + 0.5, roundf(c.y - box * 0.5) + 0.5, box, box), color, false, weight)
			ci.draw_line(c + Vector2(0.0, -r * 1.25), c + Vector2(0.0, -r * 0.25), color, weight, true)
			ci.draw_line(c + Vector2(0.0, r * 0.25), c + Vector2(0.0, r * 1.25), color, weight, true)
			ci.draw_line(c + Vector2(-r * 1.25, 0.0), c + Vector2(-r * 0.25, 0.0), color, weight, true)
			ci.draw_line(c + Vector2(r * 0.25, 0.0), c + Vector2(r * 1.25, 0.0), color, weight, true)
		"recall":
			ci.draw_line(c + Vector2(r, -r * 0.9), c + Vector2(r, r * 0.4), color, weight, true)
			ci.draw_line(c + Vector2(r, r * 0.4), c + Vector2(-r, r * 0.4), color, weight, true)
			ci.draw_line(c + Vector2(-r, r * 0.4), c + Vector2(-r * 0.35, -r * 0.2), color, weight, true)
			ci.draw_line(c + Vector2(-r, r * 0.4), c + Vector2(-r * 0.35, r), color, weight, true)
		"team":
			var sq: float = maxf(3.0, roundf(r * 0.7))
			ci.draw_rect(Rect2(roundf(c.x - sq * 0.5), roundf(c.y - r), sq, sq), color, true)
			ci.draw_rect(Rect2(roundf(c.x - r), roundf(c.y + r - sq), sq, sq), color, true)
			ci.draw_rect(Rect2(roundf(c.x + r - sq), roundf(c.y + r - sq), sq, sq), color, true)
		"swap":
			ci.draw_line(c + Vector2(-r, -r * 0.45), c + Vector2(r, -r * 0.45), color, weight, true)
			ci.draw_line(c + Vector2(r * 0.4, -r), c + Vector2(r, -r * 0.45), color, weight, true)
			ci.draw_line(c + Vector2(r, r * 0.45), c + Vector2(-r, r * 0.45), color, weight, true)
			ci.draw_line(c + Vector2(-r * 0.4, r), c + Vector2(-r, r * 0.45), color, weight, true)
		"lock":
			ci.draw_rect(Rect2(roundf(c.x - r * 0.8), roundf(c.y - r * 0.1), roundf(r * 1.6), roundf(r * 1.1)), color, true)
			ci.draw_rect(Rect2(roundf(c.x - r * 0.45) + 0.5, roundf(c.y - r) + 0.5, roundf(r * 0.9), roundf(r)), color, false, weight)
		"map":
			var mw: float = roundf(r * 2.0)
			var mh: float = roundf(r * 1.5)
			var mo := Vector2(roundf(c.x - mw * 0.5) + 0.5, roundf(c.y - mh * 0.5) + 0.5)
			ci.draw_rect(Rect2(mo, Vector2(mw, mh)), color, false, weight)
			ci.draw_line(mo + Vector2(roundf(mw / 3.0), 0.0), mo + Vector2(roundf(mw / 3.0), mh), color, weight, true)
			ci.draw_line(mo + Vector2(roundf(mw * 2.0 / 3.0), 0.0), mo + Vector2(roundf(mw * 2.0 / 3.0), mh), color, weight, true)
		"scan":
			var k: float = r * 0.45
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					var corner := c + Vector2(sx * r, sy * r)
					ci.draw_line(corner, corner - Vector2(sx * k, 0.0), color, weight, true)
					ci.draw_line(corner, corner - Vector2(0.0, sy * k), color, weight, true)
			ci.draw_line(c + Vector2(-r * 0.55, 0.0), c + Vector2(r * 0.55, 0.0), color, weight, true)
		"studio":
			var sw: float = roundf(r * 1.1)
			ci.draw_rect(Rect2(roundf(c.x - sw * 0.5) + 0.5, roundf(c.y - r) + 0.5, sw, sw), color, false, weight)
			ci.draw_line(c + Vector2(-r, r), c + Vector2(r, r), color, weight, true)
			ci.draw_line(c + Vector2(0.0, r * 0.1), c + Vector2(0.0, r), color, weight, true)
		"photo":
			var pw: float = roundf(r * 2.0)
			var ph: float = roundf(r * 1.4)
			var po := Vector2(roundf(c.x - pw * 0.5) + 0.5, roundf(c.y - ph * 0.5 + r * 0.15) + 0.5)
			ci.draw_rect(Rect2(po, Vector2(pw, ph)), color, false, weight)
			ci.draw_rect(Rect2(roundf(c.x - r * 0.35), roundf(po.y - r * 0.3), roundf(r * 0.7), roundf(r * 0.3)), color, true)
			var lens: float = maxf(3.0, roundf(r * 0.6))
			ci.draw_rect(Rect2(roundf(c.x - lens * 0.5), roundf(po.y + ph * 0.5 - lens * 0.5), lens, lens), color, true)
		"atlas", "tree", "species_tree":
			var node: float = maxf(3.0, roundf(r * 0.5))
			var a0 := c + Vector2(-r, 0.0)
			var a1 := c + Vector2(r, -r * 0.7)
			var a2 := c + Vector2(r, r * 0.7)
			ci.draw_line(a0, c, color, weight, true)
			ci.draw_line(c, Vector2(c.x, a1.y), color, weight, true)
			ci.draw_line(c, Vector2(c.x, a2.y), color, weight, true)
			ci.draw_line(Vector2(c.x, a1.y), a1, color, weight, true)
			ci.draw_line(Vector2(c.x, a2.y), a2, color, weight, true)
			for an in [a0, a1, a2]:
				ci.draw_rect(Rect2(roundf(an.x - node * 0.5), roundf(an.y - node * 0.5), node, node), color, true)
		"time", "time_noon":
			var core: float = maxf(4.0, roundf(r * 0.8))
			ci.draw_rect(Rect2(roundf(c.x - core * 0.5), roundf(c.y - core * 0.5), core, core), color, true)
			for ray in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				ci.draw_line(c + ray * r * 0.75, c + ray * r * 1.15, color, weight, true)
		"night", "time_twilight", "time_night":
			var nb: float = roundf(r * 1.6)
			var no := Vector2(roundf(c.x - nb * 0.5), roundf(c.y - nb * 0.5))
			ci.draw_rect(Rect2(no + Vector2(0.5, 0.5), Vector2(nb, nb)), color, false, weight)
			ci.draw_rect(Rect2(no, Vector2(roundf(nb * 0.5), nb)), color, true)
		"help":
			ci.draw_line(c + Vector2(-r * 0.55, -r * 0.55), c + Vector2(-r * 0.55, -r), color, weight, true)
			ci.draw_line(c + Vector2(-r * 0.55, -r), c + Vector2(r * 0.55, -r), color, weight, true)
			ci.draw_line(c + Vector2(r * 0.55, -r), c + Vector2(r * 0.55, -r * 0.1), color, weight, true)
			ci.draw_line(c + Vector2(r * 0.55, -r * 0.1), c + Vector2(0.0, -r * 0.1), color, weight, true)
			ci.draw_line(c + Vector2(0.0, -r * 0.1), c + Vector2(0.0, r * 0.35), color, weight, true)
			var dot: float = maxf(2.0, roundf(r * 0.3))
			ci.draw_rect(Rect2(roundf(c.x - dot * 0.5), roundf(c.y + r - dot), dot, dot), color, true)
		"burst":
			for ray in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				ci.draw_line(c + ray * r * 0.35, c + ray * r * 1.1, color, weight, true)
			for dg in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
				ci.draw_line(c + dg * r * 0.3, c + dg * r * 0.7, color, weight, true)
		"dodge":
			for ox in [-r * 0.45, r * 0.35]:
				ci.draw_line(c + Vector2(ox - r * 0.4, -r * 0.8), c + Vector2(ox + r * 0.4, 0.0), color, weight, true)
				ci.draw_line(c + Vector2(ox - r * 0.4, r * 0.8), c + Vector2(ox + r * 0.4, 0.0), color, weight, true)
		"person", "scout":
			var head: float = maxf(3.0, roundf(r * 0.7))
			ci.draw_rect(Rect2(roundf(c.x - head * 0.5), roundf(c.y - r), head, head), color, true)
			ci.draw_rect(Rect2(roundf(c.x - r * 0.8), roundf(c.y + r * 0.05), roundf(r * 1.6), roundf(r * 0.95)), color, true)
		"strike":
			ci.draw_line(c + Vector2(-r, r), c + Vector2(r * 0.7, -r * 0.7), color, weight, true)
			ci.draw_line(c + Vector2(r * 0.15, -r), c + Vector2(r, -r * 0.15), color, weight, true)
			ci.draw_line(c + Vector2(-r * 0.75, r * 0.2), c + Vector2(-r * 0.2, r * 0.75), color, weight, true)
		"focus":
			draw_glyph(ci, "target", rect, color, weight)
		"room":
			draw_glyph(ci, "team", rect, color, weight)
		"sync":
			draw_glyph(ci, "swap", rect, color, weight)
		_:
			draw_pip(ci, c, maxf(4.0, roundf(r)), color)


# =============================================================================
# Bars (square, never rounded, never radial)
# =============================================================================
static func draw_bar(
	ci: CanvasItem,
	rect: Rect2,
	ratio: float,
	fill: Color = SEM_ALLY,
	ghost_ratio: float = -1.0,
	track: Color = TRACK
) -> void:
	if ci == null or rect.size.x < 2.0 or rect.size.y < 1.0:
		return
	var r := Rect2(rect.position.round(), rect.size.round())
	var k: float = clampf(ratio, 0.0, 1.0)
	ci.draw_rect(r, track, true)
	if ghost_ratio > k:
		ci.draw_rect(Rect2(r.position, Vector2(roundf(r.size.x * clampf(ghost_ratio, 0.0, 1.0)), r.size.y)), INK_3, true)
	if k > 0.0:
		ci.draw_rect(Rect2(r.position, Vector2(maxf(1.0, roundf(r.size.x * k)), r.size.y)), fill, true)


static func draw_hp_bar(ci: CanvasItem, rect: Rect2, ratio: float, hostile: bool = false, ghost_ratio: float = -1.0) -> void:
	draw_bar(ci, rect, ratio, SEM_DANGER if hostile else SEM_ALLY, ghost_ratio)


static func draw_break_bar(ci: CanvasItem, rect: Rect2, ratio: float) -> void:
	draw_bar(ci, rect, ratio, SEM_BREAK)


static func draw_segmented_bar(
	ci: CanvasItem,
	rect: Rect2,
	ratios: PackedFloat32Array,
	exposed_mask: int = 0,
	gap: float = 2.0
) -> void:
	## One segment per weakpoint part. Intact parts are neutral, exposed parts use SEM_BREAK.
	var n: int = ratios.size()
	if ci == null or n <= 0 or rect.size.x < float(n) * 4.0:
		return
	var seg_w: float = floorf((rect.size.x - gap * float(n - 1)) / float(n))
	for i in range(n):
		var seg := Rect2(rect.position.x + float(i) * (seg_w + gap), rect.position.y, seg_w, rect.size.y)
		draw_bar(ci, seg, ratios[i], SEM_BREAK if ((exposed_mask >> i) & 1) == 1 else INK_2)


static func segment_rect(rect: Rect2, index: int, count: int, gap: float = 2.0) -> Rect2:
	var seg_w: float = floorf((rect.size.x - gap * float(maxi(count, 1) - 1)) / float(maxi(count, 1)))
	return Rect2(rect.position.x + float(index) * (seg_w + gap), rect.position.y, seg_w, rect.size.y)


static func draw_cooldown_sweep(ci: CanvasItem, rect: Rect2, remaining_ratio: float) -> void:
	## Linear cooldown: a thin bar that fills left to right as the ability comes back. Never radial.
	var k: float = clampf(remaining_ratio, 0.0, 1.0)
	if ci == null or k <= 0.002:
		return
	draw_bar(ci, rect, 1.0 - k, INK_2)


# =============================================================================
# Keycap
# =============================================================================
static func keycap_size(text: String, height: float = KEYCAP, vp_size: Vector2 = Vector2.ZERO) -> Vector2:
	var tw: float = text_size(text, Type.CAPTION, vp_size).x
	return Vector2(maxf(height, ceilf((tw + 10.0) / 4.0) * 4.0), height)


static func draw_keycap(ci: CanvasItem, rect: Rect2, text: String, tone: int = Tone.NEUTRAL) -> void:
	if ci == null:
		return
	match tone:
		Tone.SIGNAL:
			draw_plate(ci, rect, SIGNAL, CLEAR)
			draw_text(ci, rect, text, Type.CAPTION, INK_ON_SIGNAL, HORIZONTAL_ALIGNMENT_CENTER)
		Tone.OFF:
			draw_plate(ci, rect, PLATE, HAIRLINE)
			draw_text(ci, rect, text, Type.CAPTION, INK_OFF, HORIZONTAL_ALIGNMENT_CENTER)
		_:
			draw_plate(ci, rect, PLATE_HI, HAIRLINE_HI)
			draw_text(ci, rect, text, Type.CAPTION, INK, HORIZONTAL_ALIGNMENT_CENTER)


# =============================================================================
# HUD draw helpers
# =============================================================================
static func dock_tile_icon_rect(rect: Rect2) -> Rect2:
	return Rect2(rect.position.x + 10.0, rect.position.y + 12.0, 24.0, 24.0)


static func dock_icon_color(state: int, cooldown_ratio: float = 0.0) -> Color:
	return INK_OFF if ((state & DOCK_DISABLED) != 0 or cooldown_ratio > 0.002) else INK


static func draw_dock_tile(
	ci: CanvasItem,
	rect: Rect2,
	key_text: String,
	label: String,
	state: int = 0,
	cooldown_ratio: float = 0.0,
	cooldown_text: String = ""
) -> void:
	## 64 x 72 action tile: icon area (the caller draws its icon in dock_tile_icon_rect), keycap,
	## label band (7 characters at most). On cooldown the icon dims, the keycap gives way to the
	## countdown and a 3 px linear sweep fills along the divider.
	if ci == null:
		return
	var off: bool = (state & DOCK_DISABLED) != 0
	var hot: bool = (state & (DOCK_HOVER | DOCK_PRESSED)) != 0 and not off
	var band_h: float = 24.0
	var top := Rect2(rect.position, Vector2(rect.size.x, rect.size.y - band_h))
	draw_plate(ci, rect, PLATE_HI if hot else PLATE, HAIRLINE_HI if hot else HAIRLINE)
	draw_hairline(ci, Vector2(rect.position.x + 1.0, top.end.y), Vector2(rect.end.x - 1.0, top.end.y))
	if cooldown_ratio > 0.002:
		draw_cooldown_sweep(ci, Rect2(rect.position.x + 1.0, top.end.y - 2.0, rect.size.x - 2.0, 3.0), cooldown_ratio)
	var key_sz: Vector2 = keycap_size(key_text)
	var key_rect := Rect2(rect.end.x - 6.0 - key_sz.x, top.position.y + (top.size.y - key_sz.y) * 0.5, key_sz.x, key_sz.y)
	if cooldown_ratio > 0.002 and not cooldown_text.is_empty():
		draw_text(ci, key_rect.grow_individual(8.0, 0.0, 0.0, 0.0), cooldown_text, Type.NUM, INK, HORIZONTAL_ALIGNMENT_RIGHT)
	elif not key_text.is_empty():
		draw_keycap(ci, key_rect, key_text, Tone.OFF if off else Tone.NEUTRAL)
	var band := Rect2(rect.position.x + 1.0, top.end.y, rect.size.x - 2.0, band_h)
	draw_text(ci, band, label, Type.CAPTION, INK_OFF if off else INK, HORIZONTAL_ALIGNMENT_CENTER)
	if (state & DOCK_ACTIVE) != 0 and not off:
		draw_underline(ci, rect)


static func draw_dock_swap_tile(
	ci: CanvasItem,
	rect: Rect2,
	key_text: String,
	caption: String,
	title: String,
	portrait: Texture2D = null,
	state: int = 0
) -> void:
	## 168 x 72 wide dock tile ("PLAY AS" swap): portrait tile, caption, name, keycap.
	if ci == null:
		return
	var hot: bool = (state & (DOCK_HOVER | DOCK_PRESSED)) != 0
	draw_plate(ci, rect, PLATE_HI if hot else PLATE, HAIRLINE_HI if hot else HAIRLINE)
	var tile := Rect2(rect.position.x + 12.0, rect.position.y + 12.0, 48.0, 48.0)
	draw_icon_tile(ci, tile)
	if portrait != null:
		ci.draw_texture_rect(portrait, tile.grow(-2.0), false)
	var key_sz: Vector2 = keycap_size(key_text)
	var tx: float = tile.end.x + 12.0
	var tw: float = rect.end.x - 12.0 - tx
	draw_text(ci, Rect2(tx, rect.position.y + 14.0, tw - key_sz.x - 4.0, 20.0), caption, Type.CAPTION, INK_3)
	draw_text(ci, Rect2(tx, rect.position.y + 36.0, tw, 22.0), title, Type.LABEL, INK)
	if not key_text.is_empty():
		draw_keycap(ci, Rect2(rect.end.x - 12.0 - key_sz.x, rect.position.y + 14.0, key_sz.x, key_sz.y), key_text)


static func draw_squad_card(
	ci: CanvasItem,
	rect: Rect2,
	member_name: String,
	slot_key: String,
	hp_ratio: float,
	hp_text: String,
	break_ratio: float = -1.0,
	state: int = SquadState.ACTIVE,
	portrait: Texture2D = null,
	ghost_ratio: float = -1.0
) -> void:
	## 256 x 48 squad card. Active shows the signal underline. Benched keeps the full plate and a
	## readable name (INK_2); only the portrait and the bars dim.
	if ci == null:
		return
	var benched: bool = state != SquadState.ACTIVE
	draw_plate(ci, rect)
	var tile := Rect2(rect.position.x + 6.0, rect.position.y + 6.0, 36.0, 36.0)
	draw_icon_tile(ci, tile)
	if portrait != null:
		ci.draw_texture_rect(portrait, tile.grow(-1.0), false, alpha(INK, 0.55) if benched else INK)
	var x0: float = tile.end.x + 10.0
	var x1: float = rect.end.x - 8.0
	var key_sz: Vector2 = keycap_size(slot_key)
	draw_text(ci, Rect2(x0, rect.position.y + 5.0, x1 - x0 - key_sz.x - 8.0, 20.0), member_name, Type.LABEL, INK_2 if benched else INK)
	if not slot_key.is_empty():
		draw_keycap(ci, Rect2(x1 - key_sz.x, rect.position.y + 5.0, key_sz.x, key_sz.y), slot_key, Tone.OFF if benched else Tone.NEUTRAL)
	var num_w: float = 60.0
	var bar_w: float = x1 - x0 - num_w
	if state == SquadState.DOWN:
		draw_text(ci, Rect2(x0, rect.position.y + 26.0, x1 - x0, 18.0), "DOWN", Type.CAPTION, SEM_DANGER_TEXT)
	else:
		var bar_dim: float = 0.5 if benched else 1.0
		draw_bar(ci, Rect2(x0, rect.position.y + 31.0, bar_w, 4.0), hp_ratio, alpha(SEM_ALLY, bar_dim), ghost_ratio)
		if break_ratio >= 0.0:
			draw_bar(ci, Rect2(x0, rect.position.y + 37.0, bar_w, 2.0), break_ratio, alpha(SEM_BREAK, bar_dim))
		draw_text(ci, Rect2(x1 - num_w, rect.position.y + 26.0, num_w, 18.0), hp_text, Type.NUM, INK_2, HORIZONTAL_ALIGNMENT_RIGHT)
	if state == SquadState.ACTIVE:
		draw_underline(ci, rect)


static func draw_boss_header(
	ci: CanvasItem,
	rect: Rect2,
	boss_name: String,
	tag: String,
	hp_ratio: float,
	hp_text: String,
	break_ratio: float,
	part_names: PackedStringArray,
	part_ratios: PackedFloat32Array,
	exposed_mask: int = 0,
	ghost_ratio: float = -1.0
) -> void:
	## 480 x 88 boss header (56 without parts): name, tag, HP, break, segmented weakpoints.
	## An exposed part is told apart from the break bar by shape and words, not by a new color: its
	## label gains a 12 px amber pip, switches to INK and carries the word EXPOSED when it fits.
	if ci == null:
		return
	draw_plate(ci, rect)
	var x0: float = rect.position.x + 12.0
	var x1: float = rect.end.x - 12.0
	var y: float = rect.position.y
	var name_w: float = text_size(boss_name, Type.LABEL).x
	var num_w: float = text_size(hp_text, Type.NUM).x
	draw_text(ci, Rect2(x0, y + 8.0, x1 - x0 - num_w - 12.0, 20.0), boss_name, Type.LABEL, INK)
	if not tag.is_empty():
		var tag_x: float = x0 + name_w + 12.0
		draw_text(ci, Rect2(tag_x, y + 8.0, maxf(0.0, x1 - num_w - 12.0 - tag_x), 20.0), tag, Type.CAPTION, INK_3)
	draw_text(ci, Rect2(x1 - num_w, y + 8.0, num_w, 20.0), hp_text, Type.NUM, INK, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_hp_bar(ci, Rect2(x0, y + 32.0, x1 - x0, 8.0), hp_ratio, true, ghost_ratio)
	draw_break_bar(ci, Rect2(x0, y + 44.0, x1 - x0, 4.0), break_ratio)
	var n: int = mini(part_names.size(), part_ratios.size())
	if n > 0 and rect.size.y >= BOSS_HEADER.y:
		var seg_row := Rect2(x0, y + 58.0, x1 - x0, 6.0)
		draw_segmented_bar(ci, seg_row, part_ratios, exposed_mask)
		for i in range(n):
			var seg: Rect2 = segment_rect(seg_row, i, n)
			var exposed: bool = ((exposed_mask >> i) & 1) == 1
			if not exposed:
				draw_text(ci, Rect2(seg.position.x, y + 66.0, seg.size.x, 16.0), part_names[i], Type.CAPTION, INK_3)
				continue
			draw_pip(ci, Vector2(seg.position.x + 6.0, y + 74.0), float(TAG_PIP), SEM_BREAK)
			var part_w: float = text_size(part_names[i], Type.CAPTION).x
			var word_w: float = text_size(EXPOSED_WORD, Type.CAPTION).x
			var label_x: float = seg.position.x + float(TAG_PIP) + 6.0
			if label_x + part_w + 12.0 + word_w <= seg.end.x:
				draw_text(ci, Rect2(label_x, y + 66.0, part_w + 2.0, 16.0), part_names[i], Type.CAPTION, INK)
				draw_text(ci, Rect2(seg.end.x - word_w - 2.0, y + 66.0, word_w + 2.0, 16.0), EXPOSED_WORD, Type.CAPTION, INK, HORIZONTAL_ALIGNMENT_RIGHT)
			else:
				draw_text(ci, Rect2(label_x, y + 66.0, seg.end.x - label_x, 16.0), part_names[i], Type.CAPTION, INK)


static func draw_alert(
	ci: CanvasItem,
	rect: Rect2,
	title: String,
	detail: String,
	tone: int = Tone.SIGNAL,
	key_text: String = "",
	key_label: String = "",
	glyph: String = "alert",
	key2_text: String = "",
	key2_label: String = ""
) -> void:
	## 480 x 48 single alert: tone tile with a glyph, title, detail, up to two keycap actions on the
	## right. Glyph by meaning: alert (raid, danger), check (victory, reward), target (duel, court),
	## arrow_up (quest, city). With two actions the first is the primary (signal keycap) and the
	## second sits to its right with a neutral keycap. One action alone keeps the neutral keycap.
	if ci == null:
		return
	draw_plate(ci, rect)
	var tile := Rect2(rect.position.x + 8.0, rect.position.y + 8.0, 32.0, 32.0)
	draw_plate(ci, tile, tone_color(tone), CLEAR)
	draw_glyph(ci, glyph, tile, INK_ON_SIGNAL, 2.0)
	var x0: float = tile.end.x + 12.0
	var x1: float = rect.end.x - 12.0
	var cy: float = rect.position.y + rect.size.y * 0.5
	var two: bool = not key_text.is_empty() and not key2_text.is_empty()
	if not key2_text.is_empty():
		x1 = _draw_alert_action(ci, x1, cy, key2_text, key2_label, Tone.NEUTRAL) - 16.0
	if not key_text.is_empty():
		x1 = _draw_alert_action(ci, x1, cy, key_text, key_label, Tone.SIGNAL if two else Tone.NEUTRAL) - 16.0
	if detail.is_empty():
		draw_text(ci, Rect2(x0, rect.position.y, x1 - x0, rect.size.y), title, Type.LABEL, INK)
	else:
		draw_text(ci, Rect2(x0, rect.position.y + 6.0, x1 - x0, 18.0), title, Type.LABEL, INK)
		draw_text(ci, Rect2(x0, rect.position.y + 24.0, x1 - x0, 18.0), detail, Type.BODY, INK_2)


static func _draw_alert_action(ci: CanvasItem, right_x: float, cy: float, key_text: String, key_label: String, tone: int) -> float:
	## Draws keycap plus label ending at right_x. Returns the x of its left edge.
	var key_sz: Vector2 = keycap_size(key_text)
	var lbl_w: float = 0.0 if key_label.is_empty() else text_size(key_label, Type.LABEL).x + 8.0
	if lbl_w > 0.0:
		draw_text(ci, Rect2(right_x - lbl_w + 8.0, cy - 10.0, lbl_w - 8.0, 20.0), key_label, Type.LABEL, INK)
	var left: float = right_x - lbl_w - key_sz.x
	draw_keycap(ci, Rect2(left, cy - key_sz.y * 0.5, key_sz.x, key_sz.y), key_text, tone)
	return left


static func draw_compass(
	ci: CanvasItem,
	rect: Rect2,
	yaw_rad: float,
	objective_text: String = "",
	distance_text: String = "",
	objective_bearing_rad: float = 0.0
) -> void:
	## 360 x 56 compass with tracked objective (360 x 24 without one). 180 degrees span the width.
	if ci == null:
		return
	draw_plate(ci, rect)
	var row_h: float = 24.0
	var cx: float = rect.position.x + rect.size.x * 0.5
	var px_per_rad: float = (rect.size.x - 24.0) / PI
	var x_min: float = rect.position.x + 12.0
	var x_max: float = rect.end.x - 12.0
	for i in range(24):
		var ang: float = float(i) * (TAU / 24.0)
		var x: float = roundf(cx + wrapf(ang - yaw_rad, -PI, PI) * px_per_rad)
		if x < x_min or x > x_max:
			continue
		if i % 3 == 0:
			var mark: String = COMPASS_MARKS[int(i / 3.0)]
			draw_text(ci, Rect2(x - 14.0, rect.position.y + 3.0, 28.0, row_h - 6.0), mark, Type.CAPTION,
				INK if i % 6 == 0 else INK_3, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			ci.draw_rect(Rect2(x, rect.position.y + 10.0, 1.0, 4.0), HAIRLINE_HI, true)
	ci.draw_rect(Rect2(roundf(cx) - 1.0, rect.position.y, 2.0, 4.0), INK, true)
	if objective_text.is_empty() or rect.size.y < COMPASS.y:
		return
	var ox: float = clampf(cx + wrapf(objective_bearing_rad - yaw_rad, -PI, PI) * px_per_rad, x_min, x_max)
	ci.draw_rect(Rect2(roundf(ox) - 3.0, rect.position.y + row_h - 5.0, 6.0, 4.0), SIGNAL, true)
	draw_hairline(ci, Vector2(rect.position.x + 1.0, rect.position.y + row_h), Vector2(rect.end.x - 1.0, rect.position.y + row_h))
	var row := Rect2(rect.position.x + 12.0, rect.position.y + row_h + 1.0, rect.size.x - 24.0, rect.size.y - row_h - 1.0)
	draw_pip(ci, Vector2(row.position.x + 4.0, row.get_center().y), 8.0, SIGNAL)
	var dist_w: float = text_size(distance_text, Type.NUM).x
	draw_text(ci, Rect2(row.position.x + 18.0, row.position.y, row.size.x - 18.0 - dist_w - 12.0, row.size.y), objective_text, Type.LABEL, INK)
	draw_text(ci, Rect2(row.end.x - dist_w, row.position.y, dist_w, row.size.y), distance_text, Type.NUM, INK_2, HORIZONTAL_ALIGNMENT_RIGHT)


static func tag_tier_for(distance_m: float, focused: bool = false) -> int:
	## Nametag LOD tier for a distance, or -1 when nothing may be drawn.
	if focused or distance_m <= TAG_RANGE_NEAR:
		return TagTier.NEAR
	if distance_m <= TAG_RANGE_MID:
		return TagTier.MID
	if distance_m <= TAG_RANGE_FAR:
		return TagTier.FAR
	return -1


static func tag_cap_for(tier: int) -> int:
	match tier:
		TagTier.NEAR:
			return TAG_CAP_NEAR
		TagTier.MID:
			return TAG_CAP_MID
		_:
			return TAG_CAP_FAR


static func nametag_size(tier: int, tag_name: String, has_hp: bool = true) -> Vector2:
	match tier:
		TagTier.NEAR:
			var w_near: float = ceilf((text_size(tag_name, Type.LABEL).x + 34.0) / 4.0) * 4.0
			return Vector2(clampf(w_near, 96.0, 200.0), float(TAG_H_NEAR) if has_hp else 24.0)
		TagTier.MID:
			var w_mid: float = ceilf((text_size(tag_name, Type.CAPTION).x + 28.0) / 4.0) * 4.0
			return Vector2(minf(w_mid, 160.0), float(TAG_H_MID))
		_:
			return Vector2(float(TAG_PIP), float(TAG_PIP))


static func draw_nametag(
	ci: CanvasItem,
	rect: Rect2,
	tier: int,
	tag_name: String,
	faction: int = Faction.NEUTRAL,
	hp_ratio: float = -1.0
) -> void:
	if ci == null:
		return
	var col: Color = faction_color(faction)
	match tier:
		TagTier.NEAR:
			draw_plate(ci, rect)
			draw_pip(ci, Vector2(rect.position.x + 12.0, rect.position.y + 12.0), 8.0, col)
			draw_text(ci, Rect2(rect.position.x + 22.0, rect.position.y + 2.0, rect.size.x - 30.0, 20.0), tag_name, Type.LABEL, INK)
			if hp_ratio >= 0.0 and rect.size.y >= float(TAG_H_NEAR):
				draw_bar(ci, Rect2(rect.position.x + 8.0, rect.position.y + 25.0, rect.size.x - 16.0, 4.0), hp_ratio,
					SEM_DANGER if faction == Faction.ENEMY else SEM_ALLY)
		TagTier.MID:
			draw_plate(ci, rect)
			draw_pip(ci, Vector2(rect.position.x + 10.0, rect.position.y + rect.size.y * 0.5), 6.0, col)
			draw_text(ci, Rect2(rect.position.x + 20.0, rect.position.y, rect.size.x - 26.0, rect.size.y), tag_name, Type.CAPTION, INK)
		_:
			var tile := Rect2(rect.position, Vector2(float(TAG_PIP), float(TAG_PIP)))
			draw_plate(ci, tile, PLATE, CLEAR)
			draw_pip(ci, tile.get_center(), 6.0, col)


static func draw_objective_marker(ci: CanvasItem, center: Vector2, distance_text: String = "") -> void:
	## The single tracked-objective world marker: signal square on an ink tile, distance on a plate.
	if ci == null:
		return
	var tile := Rect2(roundf(center.x) - 10.0, roundf(center.y) - 10.0, 20.0, 20.0)
	draw_plate(ci, tile, PLATE, HAIRLINE_HI)
	draw_pip(ci, tile.get_center(), 10.0, SIGNAL)
	if not distance_text.is_empty():
		var w: float = ceilf((text_size(distance_text, Type.NUM).x + 12.0) / 4.0) * 4.0
		var plate := Rect2(roundf(center.x - w * 0.5), tile.end.y + 4.0, w, 20.0)
		draw_plate(ci, plate)
		draw_text(ci, plate, distance_text, Type.NUM, INK, HORIZONTAL_ALIGNMENT_CENTER)


static func interact_chip_size(key_text: String, label: String) -> Vector2:
	var key_w: float = keycap_size(key_text, float(INTERACT_H)).x
	return Vector2(key_w + 2.0 + ceilf((text_size(label, Type.LABEL).x + 20.0) / 4.0) * 4.0, float(INTERACT_H))


static func draw_interact_chip(ci: CanvasItem, rect: Rect2, key_text: String, label: String) -> void:
	## The single [F] cue: signal keycap plus a verb plate.
	if ci == null:
		return
	var key_w: float = keycap_size(key_text, rect.size.y).x
	draw_keycap(ci, Rect2(rect.position, Vector2(key_w, rect.size.y)), key_text, Tone.SIGNAL)
	var plate := Rect2(rect.position.x + key_w + 2.0, rect.position.y, rect.size.x - key_w - 2.0, rect.size.y)
	draw_plate(ci, plate)
	draw_text(ci, plate.grow_individual(-10.0, 0.0, -8.0, 0.0), label, Type.LABEL, INK)


# =============================================================================
# Screen draw helpers: map, cards, touch, charts, viewfinder, steps, roster, code
# =============================================================================
static func map_marker_size(label: String, sub: String = "") -> Vector2:
	var w: float = float(MARKER_TILE)
	if not label.is_empty():
		w += 4.0 + 6.0 + text_size(label.to_upper(), Type.CAPTION).x + 6.0
		if not sub.is_empty():
			w += text_size(sub, Type.NUM).x + 8.0
	return Vector2(ceilf(w / 4.0) * 4.0, float(MARKER_TILE))


static func draw_map_marker(ci: CanvasItem, rect: Rect2, label: String, state: int = MarkerState.IDLE, sub: String = "") -> void:
	## Map or atlas marker: a 20 px ink tile holding a square pip (a lock when locked), then an optional
	## label plate. The map position is the centre of the tile: rect.position + Vector2(10, 10).
	if ci == null:
		return
	var tile := Rect2(rect.position.round(), Vector2(MARKER_TILE, MARKER_TILE))
	var lit: bool = state == MarkerState.CURRENT or state == MarkerState.SELECTED
	draw_plate(ci, tile, PLATE, HAIRLINE_HI if lit else HAIRLINE)
	if state == MarkerState.LOCKED:
		draw_glyph(ci, "lock", tile, INK_3)
	else:
		draw_pip(ci, tile.get_center(), 8.0, SIGNAL if lit else INK_2)
	if label.is_empty():
		return
	var plate := Rect2(tile.end.x + 4.0, tile.position.y, maxf(0.0, rect.size.x - float(MARKER_TILE) - 4.0), float(MARKER_TILE))
	draw_plate(ci, plate, PLATE)
	var sub_w: float = 0.0 if sub.is_empty() else text_size(sub, Type.NUM).x + 8.0
	draw_text(ci, Rect2(plate.position.x + 6.0, plate.position.y, plate.size.x - 12.0 - sub_w, plate.size.y), label.to_upper(), Type.CAPTION, INK_3 if state == MarkerState.LOCKED else INK)
	if not sub.is_empty():
		draw_text(ci, Rect2(plate.end.x - sub_w - 4.0, plate.position.y, sub_w, plate.size.y), sub, Type.NUM, INK_2, HORIZONTAL_ALIGNMENT_RIGHT)
	if state == MarkerState.SELECTED:
		draw_underline(ci, plate)


static func draw_city_card(
	ci: CanvasItem,
	rect: Rect2,
	title: String,
	overline: String = "",
	meta: String = "",
	thumb: Texture2D = null,
	state: int = 0
) -> void:
	## 280 x 88 city or destination card: 64 px thumbnail tile, overline, title, one meta line.
	if ci == null:
		return
	var locked: bool = (state & ITEM_LOCKED) != 0
	var selected: bool = (state & ITEM_SELECTED) != 0
	var fill: Color = PLATE_HI if (state & ITEM_HOVER) != 0 else PLATE
	draw_plate(ci, rect, mix_over(fill, SIGNAL_WASH) if selected else fill, HAIRLINE_HI if selected else HAIRLINE)
	var tile := Rect2(rect.position.x + 12.0, rect.position.y + 12.0, 64.0, 64.0)
	draw_icon_tile(ci, tile)
	if locked:
		draw_glyph(ci, "lock", tile.grow(-16.0), INK_3)
	elif thumb != null:
		ci.draw_texture_rect(thumb, tile.grow(-1.0), false)
	else:
		draw_glyph(ci, "map", tile.grow(-16.0), INK_2)
	var x0: float = tile.end.x + 12.0
	var x1: float = rect.end.x - 12.0
	var ox: float = x0
	if (state & ITEM_CURRENT) != 0:
		draw_pip(ci, Vector2(x0 + 4.0, rect.position.y + 20.0), 8.0, SIGNAL)
		ox += 14.0
	if not overline.is_empty():
		draw_text(ci, Rect2(ox, rect.position.y + 12.0, x1 - ox, 16.0), overline.to_upper(), Type.CAPTION, INK_3)
	draw_text(ci, Rect2(x0, rect.position.y + 30.0, x1 - x0, 24.0), title, Type.HEADING, INK_3 if locked else INK)
	if not meta.is_empty():
		draw_text(ci, Rect2(x0, rect.position.y + 58.0, x1 - x0, 18.0), meta, Type.LABEL, INK_3 if locked else INK_2)
	if selected:
		draw_underline(ci, rect)


static func draw_touch_tile(
	ci: CanvasItem,
	rect: Rect2,
	glyph: String,
	label: String = "",
	state: int = 0,
	cooldown_ratio: float = 0.0
) -> void:
	## Touch action tile. Same square family as the dock; the hit rect is never under TOUCH_MIN.
	## Uses the DOCK_* state flags. The label shows only on tiles at least 56 px tall.
	if ci == null:
		return
	var off: bool = (state & DOCK_DISABLED) != 0
	var down: bool = (state & DOCK_PRESSED) != 0
	draw_plate(ci, rect, PLATE_HI if down else PLATE, HAIRLINE_HI if down else HAIRLINE)
	var with_label: bool = not label.is_empty() and rect.size.y >= 56.0
	var side: float = roundf(minf(rect.size.x, rect.size.y) * 0.5)
	var gc := Vector2(rect.get_center().x, rect.get_center().y - (8.0 if with_label else 0.0))
	var col: Color = INK_OFF if off else (INK_3 if cooldown_ratio > 0.002 else INK)
	draw_glyph(ci, glyph, Rect2(gc - Vector2(side, side) * 0.5, Vector2(side, side)), col, 2.0)
	if with_label:
		draw_text(ci, Rect2(rect.position.x + 1.0, rect.end.y - 20.0, rect.size.x - 2.0, 16.0), label.to_upper(), Type.CAPTION, INK_OFF if off else INK_2, HORIZONTAL_ALIGNMENT_CENTER)
	if cooldown_ratio > 0.002:
		draw_cooldown_sweep(ci, Rect2(rect.position.x + 1.0, rect.end.y - 4.0, rect.size.x - 2.0, 3.0), cooldown_ratio)
	elif (state & DOCK_ACTIVE) != 0:
		draw_underline(ci, rect)


static func draw_touch_stick(ci: CanvasItem, rect: Rect2, knob: Vector2 = Vector2.ZERO, engaged: bool = false) -> void:
	## Virtual stick in the square family: a dim square well with corner ticks and a square knob.
	## knob is the stick vector, each axis in -1..1. The well carries no text, so it may stay translucent.
	if ci == null or rect.size.x < float(TOUCH_KNOB) or rect.size.y < float(TOUCH_KNOB):
		return
	var r := Rect2(rect.position.round(), rect.size.round())
	ci.draw_rect(r, alpha(PLATE, 0.45 if engaged else 0.3), true)
	ci.draw_rect(r.grow(-0.5), HAIRLINE_HI if engaged else HAIRLINE, false, 1.0)
	var tick: float = 12.0
	for sx in [0.0, 1.0]:
		for sy in [0.0, 1.0]:
			var corner := Vector2(r.position.x + sx * r.size.x, r.position.y + sy * r.size.y)
			var dx: float = tick if sx == 0.0 else -tick
			var dy: float = tick if sy == 0.0 else -tick
			ci.draw_line(corner, corner + Vector2(dx, 0.0), INK_2, 2.0)
			ci.draw_line(corner, corner + Vector2(0.0, dy), INK_2, 2.0)
	var travel: Vector2 = (r.size - Vector2(TOUCH_KNOB, TOUCH_KNOB)) * 0.5
	var kc: Vector2 = r.get_center() + Vector2(clampf(knob.x, -1.0, 1.0), clampf(knob.y, -1.0, 1.0)) * travel
	var kr := Rect2(kc - Vector2(TOUCH_KNOB, TOUCH_KNOB) * 0.5, Vector2(TOUCH_KNOB, TOUCH_KNOB))
	draw_plate(ci, kr, PLATE_HI, HAIRLINE_HI)
	draw_pip(ci, kc, 8.0, SIGNAL if engaged else INK_2)


static func draw_chart_frame(ci: CanvasItem, rect: Rect2, title: String, value_text: String = "") -> Rect2:
	## Plate with a caption row and a hairline. Returns the inner plot rect for draw_radar or bars.
	if ci == null:
		return rect
	draw_plate(ci, rect, PLATE)
	draw_text(ci, Rect2(rect.position.x + 12.0, rect.position.y + 6.0, rect.size.x - 24.0, 20.0), title.to_upper(), Type.CAPTION, INK_3)
	if not value_text.is_empty():
		draw_text(ci, Rect2(rect.position.x + 12.0, rect.position.y + 6.0, rect.size.x - 24.0, 20.0), value_text, Type.NUM, INK, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_hairline(ci, Vector2(rect.position.x + 1.0, rect.position.y + 32.0), Vector2(rect.end.x - 1.0, rect.position.y + 32.0))
	return Rect2(rect.position.x + 12.0, rect.position.y + 40.0, rect.size.x - 24.0, rect.size.y - 48.0)


static func _radar_point(c: Vector2, radius: float, index: int, count: int) -> Vector2:
	var a: float = -PI * 0.5 + float(index) * TAU / float(count)
	return c + Vector2(cos(a), sin(a)) * radius


static func draw_radar(
	ci: CanvasItem,
	rect: Rect2,
	values: PackedFloat32Array,
	labels: PackedStringArray,
	value_texts: PackedStringArray = PackedStringArray(),
	stroke: Color = INK,
	fill: Color = SIGNAL_WASH
) -> void:
	## Stat radar from straight strokes only: 3 neutral rings, spokes, one value polygon, square
	## vertex pips. values are 0..1. Draw it on a plate (draw_chart_frame). stroke and fill may carry
	## creature pigment: the polygon is content, the frame is chrome.
	var n: int = values.size()
	if ci == null or n < 3:
		return
	var c: Vector2 = rect.get_center()
	var radius: float = maxf(16.0, minf(rect.size.x * 0.5 - 72.0, rect.size.y * 0.5 - 22.0))
	for ring in range(1, 4):
		var rr: float = radius * float(ring) / 3.0
		for i in range(n):
			ci.draw_line(_radar_point(c, rr, i, n), _radar_point(c, rr, (i + 1) % n, n), HAIRLINE_HI if ring == 3 else HAIRLINE, 1.0, true)
	_poly.resize(n)
	for i in range(n):
		ci.draw_line(c, _radar_point(c, radius, i, n), HAIRLINE, 1.0, true)
		_poly[i] = _radar_point(c, radius * clampf(values[i], 0.04, 1.0), i, n)
	if fill.a > 0.004:
		ci.draw_colored_polygon(_poly, fill)
	for i in range(n):
		ci.draw_line(_poly[i], _poly[(i + 1) % n], stroke, 1.5, true)
	for i in range(n):
		draw_pip(ci, _poly[i], 4.0, stroke)
		var anchor: Vector2 = _radar_point(c, radius + 10.0, i, n)
		var dir: Vector2 = (anchor - c).normalized()
		var lab: String = labels[i].to_upper() if i < labels.size() else ""
		var val: String = value_texts[i] if i < value_texts.size() else ""
		var val_w: float = 0.0 if val.is_empty() else text_size(val, Type.NUM).x + 6.0
		var total: float = val_w + text_size(lab, Type.CAPTION).x
		var x: float = anchor.x - total * 0.5
		if dir.x > 0.3:
			x = anchor.x
		elif dir.x < -0.3:
			x = anchor.x - total
		var y: float = anchor.y - 8.0 + dir.y * 8.0
		if not val.is_empty():
			draw_text(ci, Rect2(x, y, val_w, 16.0), val, Type.NUM, INK)
		draw_text(ci, Rect2(x + val_w, y, total - val_w + 2.0, 16.0), lab, Type.CAPTION, INK_3)


static func draw_viewfinder(ci: CanvasItem, rect: Rect2, show_thirds: bool = false, leg: float = 24.0, color: Color = INK) -> void:
	## Photo frame: four 2 px corner brackets, a centre tick and optional rule-of-thirds lines.
	## It sits on the bare world, so every stroke rides a dark keyline and reads on sky and on night.
	if ci == null or rect.size.x < leg * 2.0 or rect.size.y < leg * 2.0:
		return
	var r := Rect2(rect.position.round(), rect.size.round())
	var key: Color = alpha(INK_ON_SIGNAL, 0.55)
	if show_thirds:
		var third: Color = alpha(color, 0.6)
		for k in [1.0, 2.0]:
			var vx: float = roundf(r.position.x + r.size.x * k / 3.0)
			var hy: float = roundf(r.position.y + r.size.y * k / 3.0)
			ci.draw_rect(Rect2(vx - 1.0, r.position.y, 3.0, r.size.y), alpha(key, 0.3), true)
			ci.draw_rect(Rect2(r.position.x, hy - 1.0, r.size.x, 3.0), alpha(key, 0.3), true)
			ci.draw_rect(Rect2(vx, r.position.y, 1.0, r.size.y), third, true)
			ci.draw_rect(Rect2(r.position.x, hy, r.size.x, 1.0), third, true)
	for pass_i in range(2):
		var col: Color = key if pass_i == 0 else color
		var w: float = 4.0 if pass_i == 0 else 2.0
		var ext: float = 1.0 if pass_i == 0 else 0.0
		for sx in [0.0, 1.0]:
			for sy in [0.0, 1.0]:
				var corner := Vector2(r.position.x + sx * r.size.x, r.position.y + sy * r.size.y)
				var hx: float = (leg + ext) if sx == 0.0 else -(leg + ext)
				var vy: float = (leg + ext) if sy == 0.0 else -(leg + ext)
				var bx: float = -ext if sx == 0.0 else ext
				var by: float = -ext if sy == 0.0 else ext
				ci.draw_line(corner + Vector2(bx, 0.0), corner + Vector2(hx, 0.0), col, w)
				ci.draw_line(corner + Vector2(0.0, by), corner + Vector2(0.0, vy), col, w)
		var c: Vector2 = r.get_center().round()
		ci.draw_line(c + Vector2(-6.0 - ext, 0.0), c + Vector2(6.0 + ext, 0.0), col, w - 1.0)
		ci.draw_line(c + Vector2(0.0, -6.0 - ext), c + Vector2(0.0, 6.0 + ext), col, w - 1.0)


static func draw_letterbox(ci: CanvasItem, outer: Rect2, inner: Rect2, color: Color = SCRIM) -> void:
	## Dims everything in outer that lies outside inner (photo crop, focus cutout).
	if ci == null:
		return
	ci.draw_rect(Rect2(outer.position.x, outer.position.y, outer.size.x, maxf(0.0, inner.position.y - outer.position.y)), color, true)
	ci.draw_rect(Rect2(outer.position.x, inner.end.y, outer.size.x, maxf(0.0, outer.end.y - inner.end.y)), color, true)
	ci.draw_rect(Rect2(outer.position.x, inner.position.y, maxf(0.0, inner.position.x - outer.position.x), inner.size.y), color, true)
	ci.draw_rect(Rect2(inner.end.x, inner.position.y, maxf(0.0, outer.end.x - inner.end.x), inner.size.y), color, true)


static func draw_progress_steps(ci: CanvasItem, rect: Rect2, labels: PackedStringArray, current: int, ratio: float = 0.0) -> void:
	## Step progress for scan and emergence: one 4 px segment per step with its label under it.
	## Done steps are neutral ink, the current step fills with SIGNAL, pending steps are empty track.
	var n: int = labels.size()
	if ci == null or n <= 0:
		return
	var gap: float = 4.0
	var seg_w: float = floorf((rect.size.x - gap * float(n - 1)) / float(n))
	for i in range(n):
		var x: float = rect.position.x + float(i) * (seg_w + gap)
		var bar := Rect2(x, rect.position.y, seg_w, 4.0)
		if i < current:
			draw_bar(ci, bar, 1.0, INK_2)
		elif i == current:
			draw_bar(ci, bar, clampf(ratio, 0.0, 1.0), SIGNAL)
		else:
			draw_bar(ci, bar, 0.0, SIGNAL)
		var col: Color = INK if i == current else (INK_2 if i < current else INK_3)
		draw_text(ci, Rect2(x, rect.position.y + 8.0, seg_w, 16.0), labels[i].to_upper(), Type.CAPTION, col)


static func draw_roster_row(
	ci: CanvasItem,
	rect: Rect2,
	member_name: String,
	sub: String = "",
	status: String = "",
	portrait: Texture2D = null,
	state: int = 0
) -> void:
	## 52 px roster row: 40 px portrait tile (any Texture2D, a live ViewportTexture included), name,
	## one sub line, status on the right. Done is INK plus a check glyph, never a green light.
	if ci == null:
		return
	var selected: bool = (state & ITEM_SELECTED) != 0
	var empty: bool = (state & ITEM_EMPTY) != 0
	if selected:
		ci.draw_rect(rect, mix_over(PLATE, SIGNAL_WASH), true)
	elif (state & ITEM_HOVER) != 0:
		ci.draw_rect(rect, PLATE_HI, true)
	var tile := Rect2(rect.position.x + 8.0, rect.position.y + roundf((rect.size.y - 40.0) * 0.5), 40.0, 40.0)
	draw_icon_tile(ci, tile)
	if empty:
		draw_glyph(ci, "plus", tile.grow(-8.0), INK_3)
	elif portrait != null:
		ci.draw_texture_rect(portrait, tile.grow(-1.0), false)
	else:
		draw_glyph(ci, "person", tile.grow(-8.0), INK_2)
	var x0: float = tile.end.x + 12.0
	var x1: float = rect.end.x - 12.0
	var status_w: float = 0.0
	if not status.is_empty():
		status_w = text_size(status.to_upper(), Type.CAPTION).x
		var done: bool = (state & ITEM_DONE) != 0
		draw_text(ci, Rect2(x1 - status_w, rect.position.y, status_w + 2.0, rect.size.y), status.to_upper(), Type.CAPTION, INK if done else INK_3)
		if done:
			draw_glyph(ci, "check", Rect2(x1 - status_w - 22.0, rect.get_center().y - 8.0, 16.0, 16.0), INK)
			status_w += 24.0
		status_w += 12.0
	var nx: float = x0
	if (state & ITEM_CURRENT) != 0:
		draw_pip(ci, Vector2(x0 + 4.0, rect.position.y + 18.0), 8.0, SIGNAL)
		nx += 14.0
	var one_line: bool = sub.is_empty()
	draw_text(ci, Rect2(nx, rect.position.y + (0.0 if one_line else 7.0), x1 - nx - status_w, rect.size.y if one_line else 22.0), fit_text(member_name, Type.LABEL, x1 - nx - status_w), Type.LABEL, INK_3 if empty else INK)
	if not one_line:
		draw_text(ci, Rect2(x0, rect.position.y + 28.0, x1 - x0 - status_w, 16.0), fit_text(sub.to_upper(), Type.CAPTION, x1 - x0 - status_w), Type.CAPTION, INK_3)
	draw_hairline(ci, Vector2(rect.position.x, rect.end.y - 1.0), Vector2(rect.end.x, rect.end.y - 1.0))
	if selected:
		draw_underline(ci, rect)


static func code_display_size(cells: int = 4) -> Vector2:
	var n: int = maxi(1, cells)
	return Vector2(float(n) * CODE_CELL.x + float(n - 1) * 4.0, CODE_CELL.y)


static func draw_code_display(ci: CanvasItem, rect: Rect2, code: String, cells: int = 4) -> void:
	## Big room code: one 48 x 56 tile per character in NUM_XL. Missing characters show a dim dash.
	if ci == null:
		return
	var n: int = maxi(1, cells)
	var text: String = code.strip_edges().to_upper()
	for i in range(n):
		var cell := Rect2(rect.position.x + float(i) * (CODE_CELL.x + 4.0), rect.position.y, CODE_CELL.x, CODE_CELL.y)
		draw_plate(ci, cell, PLATE_HI, HAIRLINE_HI)
		if i < text.length():
			draw_text(ci, cell, text[i], Type.NUM_XL, INK, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			draw_glyph(ci, "minus", cell, INK_OFF, 2.0)


# =============================================================================
# Layout: safe margin and the Play HUD zone budget
# =============================================================================
static func compute_safe_margin_x(vp_w: float, base_margin: float = MARGIN) -> float:
	## Ultrawide adds margin, never font size.
	if vp_w <= 1440.0:
		return base_margin
	return snappedf(clampf(base_margin + (vp_w - 1440.0) * 0.085, base_margin, 84.0), 4.0)


static func hud_zone_rects(vp_size: Vector2) -> Dictionary:
	## Budget rect per Play HUD zone in viewport pixels. Widgets stay inside their rect.
	var mx: float = compute_safe_margin_x(vp_size.x)
	var my: float = float(MARGIN)
	var w: float = vp_size.x
	var h: float = vp_size.y
	return {
		"top_left": Rect2(mx, my, SQUAD_CARD.x, 196.0),
		"top_center": Rect2(roundf((w - BOSS_HEADER.x) * 0.5), my, BOSS_HEADER.x, BOSS_HEADER.y),
		"bottom_left": Rect2(mx, h - my - TICKER_MAX.y, TICKER_MAX.x, TICKER_MAX.y),
		"bottom_center": Rect2(roundf((w - 416.0) * 0.5), h - my - DOCK_TILE.y, 416.0, DOCK_TILE.y),
		"bottom_right": Rect2(w - mx - 344.0, h - my - DOCK_TILE.y, 344.0, DOCK_TILE.y),
	}


# =============================================================================
# Node factories
# =============================================================================
static func make_button(
	caption: String,
	kind: int = DSButton.Kind.SECONDARY,
	accent: Color = SIGNAL,
	hotkey: String = "",
	height_px: float = BTN_H,
	chevron: bool = false,
	signal_dot: bool = false
) -> DSButton:
	var b := DSButton.new()
	b.configure(caption, kind, accent, hotkey, height_px, chevron, signal_dot)
	return b


static func make_close_button(btn_name: String = "CloseButton") -> Button:
	var btn := DSCloseButton.new()
	btn.name = btn_name
	return btn


static func make_bar(kind: int = BarKind.HP_ALLY, height: float = 6.0) -> DSBar:
	return DSBar.new().configure(kind, height)


static func make_keycap(text: String, tone: int = Tone.NEUTRAL) -> DSKeycap:
	return DSKeycap.new().configure(text, tone)


static func make_stat_chip(label: String, value: String = "", swatch: Color = CLEAR) -> DSStatChip:
	return DSStatChip.new().configure(label, value, swatch)


static func make_dock(tiles: Array = []) -> HBoxContainer:
	var hb := make_row(DOCK_GAP)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	for t in tiles:
		if t is Control:
			hb.add_child(t)
	return hb


static func make_tooltip(title: String, body: String = "") -> PanelContainer:
	## A detached tooltip plate. Prefer show_tooltip_at or attach_tooltip, which place it by code.
	var tip := DSTooltip.new()
	tip.set_content(title, body)
	return tip


static func show_tooltip_at(anchor: Variant, title: String, body: String = "", host: Control = null) -> PanelContainer:
	## Shows the one tooltip of a host next to an anchor: a Control (its global rect) or a Rect2 in
	## global canvas coordinates. The host defaults to the anchor Control. The tooltip is a child of the
	## host, so it hides and frees with it. It sits 4 px below the anchor, flips above when it would
	## leave the viewport, and is clamped to the safe margin. Returns the tooltip.
	var owner_ctl: Control = host
	var rect := Rect2()
	if anchor is Control:
		rect = (anchor as Control).get_global_rect()
		if owner_ctl == null:
			owner_ctl = anchor as Control
	elif anchor is Rect2:
		rect = anchor as Rect2
	if owner_ctl == null or not owner_ctl.is_inside_tree():
		return null
	var tip := owner_ctl.get_node_or_null(TOOLTIP_NODE) as DSTooltip
	if tip == null:
		tip = DSTooltip.new()
		tip.name = TOOLTIP_NODE
		tip.top_level = true
		tip.z_index = 100
		owner_ctl.add_child(tip)
	tip.set_content(title, body)
	tip.visible = true
	tip.reset_size()
	var vp: Vector2 = owner_ctl.get_viewport_rect().size
	var sz: Vector2 = tip.get_combined_minimum_size()
	var pos := Vector2(rect.position.x, rect.end.y + float(SPACE_XS))
	if pos.y + sz.y > vp.y - float(SPACE_SM):
		pos.y = rect.position.y - float(SPACE_XS) - sz.y
	pos.x = clampf(pos.x, float(SPACE_SM), maxf(float(SPACE_SM), vp.x - sz.x - float(SPACE_SM)))
	pos.y = maxf(float(SPACE_SM), pos.y)
	tip.global_position = pos.round()
	return tip


static func hide_tooltip(host: Control) -> void:
	if host == null:
		return
	var tip := host.get_node_or_null(TOOLTIP_NODE) as Control
	if tip != null:
		tip.visible = false


static func attach_tooltip(control: Control, title: String, body: String = "") -> void:
	## Hover and focus show the tooltip under the control; leaving hides it. Event driven, no polling.
	if control == null:
		return
	var show_it := func() -> void: ScanmonDS.show_tooltip_at(control, title, body)
	var hide_it := func() -> void: ScanmonDS.hide_tooltip(control)
	control.mouse_entered.connect(show_it)
	control.focus_entered.connect(show_it)
	control.mouse_exited.connect(hide_it)
	control.focus_exited.connect(hide_it)


static func make_input(
	initial_val: String = "",
	placeholder: String = "",
	max_len: int = 64,
	secret: bool = false,
	height_px: float = INPUT_H
) -> LineEdit:
	var le := LineEdit.new()
	le.text = initial_val
	le.placeholder_text = placeholder
	le.max_length = max_len
	le.secret = secret
	le.custom_minimum_size = Vector2(0.0, height_px)
	le.add_theme_font_override("font", type_font(Type.BODY))
	le.add_theme_font_size_override("font_size", type_size(Type.BODY))
	le.add_theme_color_override("font_color", INK)
	le.add_theme_color_override("font_placeholder_color", INK_3)
	le.add_theme_color_override("caret_color", SIGNAL)
	le.add_theme_color_override("selection_color", SIGNAL_WASH)
	le.add_theme_stylebox_override("normal", style_plate(INPUT, HAIRLINE, SPACE_MD, SPACE_SM))
	le.add_theme_stylebox_override("read_only", style_plate(INPUT, HAIRLINE, SPACE_MD, SPACE_SM))
	le.add_theme_stylebox_override("focus", _style_underlined(INPUT, SIGNAL))
	return le


static func _style_underlined(fill: Color, line: Color) -> StyleBoxFlat:
	var sb := style_plate(fill, line, SPACE_MD, SPACE_SM)
	sb.set_border_width_all(SQUARE)
	sb.border_width_bottom = 2
	return sb


static func set_input_error(le: LineEdit, is_error: bool) -> void:
	if le == null:
		return
	if is_error:
		le.add_theme_stylebox_override("normal", _style_underlined(INPUT, SEM_DANGER))
	else:
		le.add_theme_stylebox_override("normal", style_plate(INPUT, HAIRLINE, SPACE_MD, SPACE_SM))


static func make_section_header(
	title_text: String,
	subtitle_text: String = "",
	_accent_col: Color = SIGNAL,
	right_badge_text: String = ""
) -> VBoxContainer:
	## Plain type over one neutral hairline. No bar beside the heading. The accent argument is ignored.
	var box := make_col(SPACE_SM)
	var row := make_row(SPACE_MD)
	box.add_child(row)
	var col_t := make_col(SPACE_XS)
	col_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col_t)
	col_t.add_child(make_label(title_text, Type.HEADING, INK))
	if not subtitle_text.is_empty():
		col_t.add_child(make_label(subtitle_text, Type.BODY, INK_2))
	if not right_badge_text.is_empty():
		var badge := make_label(right_badge_text, Type.CAPTION, INK_3)
		badge.size_flags_vertical = Control.SIZE_SHRINK_END
		row.add_child(badge)
	box.add_child(make_hairline(true))
	return box


static func make_screen_header(title: String, overline: String = "", close_key: String = "ESC") -> DSScreenHeader:
	return DSScreenHeader.new().configure(title, overline, close_key)


static func make_modal_shell(title: String, overline: String = "", width: float = 720.0, close_key: String = "ESC") -> DSModalShell:
	return DSModalShell.new().configure(title, overline, width, close_key)


static func make_faded_scroll(fade_color: Color = PANEL, fade_px: float = SPACE_XL) -> FadedScroll:
	return FadedScroll.new(fade_color, fade_px)


# =============================================================================
# DSButton: the one button family
# =============================================================================
class DSTooltip extends PanelContainer:
	## The tooltip plate: title in LABEL, optional body in BODY wrapped at TOOLTIP_MAX_W.
	## Its size is computed from the text, so it is correct the moment set_content returns.
	var title: String = ""
	var body: String = ""
	var _content: Control = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_theme_stylebox_override("panel", ScanmonDS.style_plate(PANEL, HAIRLINE_HI, SPACE_MD, SPACE_SM))
		_content = Control.new()
		_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_content.draw.connect(_draw_content)
		add_child(_content)

	func set_content(p_title: String, p_body: String = "") -> void:
		title = p_title
		body = p_body
		var max_w: float = float(TOOLTIP_MAX_W) - float(SPACE_MD) * 2.0
		var w: float = minf(max_w, ScanmonDS.text_size(title, Type.LABEL).x + 2.0)
		var h: float = 20.0
		if not body.is_empty():
			var font: Font = ScanmonDS.type_font(Type.BODY)
			var px: int = ScanmonDS.type_size(Type.BODY)
			w = maxf(w, minf(max_w, font.get_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 2.0))
			h += float(SPACE_XS) + font.get_multiline_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, w, px).y
		_content.custom_minimum_size = Vector2(ceilf(w), ceilf(h))
		_content.queue_redraw()
		reset_size()

	func _draw_content() -> void:
		var w: float = _content.size.x
		ScanmonDS.draw_text(_content, Rect2(0.0, 0.0, w, 20.0), title, Type.LABEL, INK)
		if body.is_empty():
			return
		var font: Font = ScanmonDS.type_font(Type.BODY)
		var px: int = ScanmonDS.type_size(Type.BODY)
		_content.draw_multiline_string(font, Vector2(0.0, 20.0 + float(SPACE_XS) + font.get_ascent(px)), body, HORIZONTAL_ALIGNMENT_LEFT, w, px, -1, INK_2)


class DSButton extends Control:
	signal pressed

	enum Kind {
		PRIMARY,    # SIGNAL fill, INK_ON_SIGNAL text
		SECONDARY,  # PLATE_HI plus hairline
		ACCENT,     # legacy: same as PRIMARY
		GHOST,      # text only, plate on hover
		DANGER,     # danger text, fills SEM_DANGER on hover
	}

	var caption: String = "ACTION"
	var kind: Kind = Kind.SECONDARY
	var accent_color: Color = SIGNAL
	var hotkey_text: String = ""
	var show_chevron: bool = false
	var show_signal_dot: bool = false
	var is_active: bool = false
	var disabled: bool = false
	var height_px: float = BTN_H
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
		p_accent: Color = SIGNAL,
		p_hotkey: String = "",
		p_height: float = BTN_H,
		p_chevron: bool = false,
		p_signal_dot: bool = false
	) -> DSButton:
		caption = p_caption.strip_edges().to_upper()
		kind = p_kind
		accent_color = p_accent
		hotkey_text = p_hotkey.strip_edges().to_upper()
		height_px = maxf(24.0, p_height)
		compact_font = height_px <= float(BTN_H_SM)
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

	func _sync_min_size() -> void:
		var tw: float = ScanmonDS.text_size(caption, Type.LABEL).x
		var pad: float = 24.0 if compact_font else 32.0
		if show_signal_dot:
			pad += 12.0
		if show_chevron:
			pad += 16.0
		if not hotkey_text.is_empty():
			pad += ScanmonDS.keycap_size(hotkey_text).x + 8.0
		custom_minimum_size = Vector2(ceilf(maxf(tw + pad, 64.0 if compact_font else 96.0) / 4.0) * 4.0, height_px)

	func _ready() -> void:
		mouse_entered.connect(_on_enter)
		mouse_exited.connect(_on_exit)
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)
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
		_tween.set_trans(Tween.TRANS_CUBIC)
		_tween.set_ease(Tween.EASE_OUT)
		_tween.tween_method(_set_hover_t, _hover_t, th, T_FAST)
		_tween.tween_method(_set_press_t, _press_t, tp, T_FAST)

	func _set_hover_t(v: float) -> void:
		_hover_t = v
		queue_redraw()

	func _set_press_t(v: float) -> void:
		_press_t = v
		queue_redraw()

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
		var r := Rect2(Vector2.ZERO, size)
		var cy: float = size.y * 0.5
		var signal_fill: bool = (kind == Kind.PRIMARY or kind == Kind.ACCENT)
		var bg: Color
		var border: Color
		var fg: Color
		if disabled:
			bg = PLATE
			border = HAIRLINE
			fg = INK_OFF
		elif is_active:
			bg = ScanmonDS.mix_over(PLATE_HI, SIGNAL_WASH)
			border = HAIRLINE_HI
			fg = INK
		elif signal_fill:
			bg = SIGNAL.lerp(SIGNAL_HI, _hover_t)
			border = CLEAR
			fg = INK_ON_SIGNAL
		elif kind == Kind.DANGER:
			bg = PLATE_HI.lerp(SEM_DANGER, _hover_t)
			border = HAIRLINE.lerp(CLEAR, _hover_t)
			fg = SEM_DANGER_TEXT.lerp(INK_ON_SIGNAL, _hover_t)
		elif kind == Kind.GHOST:
			bg = ScanmonDS.alpha(PLATE_HI, PLATE_HI.a * _hover_t)
			border = ScanmonDS.alpha(HAIRLINE, HAIRLINE.a * _hover_t)
			fg = INK_2.lerp(INK, _hover_t)
		else:
			bg = PLATE_HI
			border = HAIRLINE.lerp(HAIRLINE_HI, _hover_t)
			fg = INK
		if _press_t > 0.01 and not disabled:
			bg = bg.darkened(0.12 * _press_t)
		ScanmonDS.draw_plate(self, r, bg, border)

		var tw: float = ScanmonDS.text_size(caption, Type.LABEL).x
		var right_reserve: float = 0.0
		var key_sz: Vector2 = ScanmonDS.keycap_size(hotkey_text) if not hotkey_text.is_empty() else Vector2.ZERO
		if show_chevron:
			right_reserve += 20.0
		if not hotkey_text.is_empty():
			right_reserve += key_sz.x + 10.0
		var content_w: float = tw + (12.0 if show_signal_dot else 0.0)
		var left_x: float
		if show_chevron or not hotkey_text.is_empty():
			left_x = 14.0
		else:
			left_x = maxf(10.0, (size.x - content_w) * 0.5)
		if show_signal_dot:
			ScanmonDS.draw_pip(self, Vector2(left_x + 3.0, cy), 6.0, fg)
			left_x += 12.0
		ScanmonDS.draw_text(self, Rect2(left_x, 0.0, maxf(24.0, size.x - left_x - right_reserve - 6.0), size.y), caption, Type.LABEL, fg)
		if not hotkey_text.is_empty():
			var kx: float = size.x - key_sz.x - (26.0 if show_chevron else 10.0)
			var key_rect := Rect2(kx, cy - key_sz.y * 0.5, key_sz.x, key_sz.y)
			if signal_fill and not disabled and not is_active:
				ScanmonDS.draw_plate(self, key_rect, ScanmonDS.alpha(INK_ON_SIGNAL, 0.16), CLEAR)
				ScanmonDS.draw_text(self, key_rect, hotkey_text, Type.CAPTION, INK_ON_SIGNAL, HORIZONTAL_ALIGNMENT_CENTER)
			else:
				ScanmonDS.draw_keycap(self, key_rect, hotkey_text, Tone.OFF if disabled else Tone.NEUTRAL)
		if show_chevron:
			ScanmonDS.draw_glyph(self, "chevron_right", Rect2(size.x - 22.0, cy - 8.0, 16.0, 16.0), fg)
		if is_active and not disabled:
			ScanmonDS.draw_underline(self, r)
		elif has_focus() and not disabled:
			ScanmonDS.draw_underline(self, r, INK if signal_fill else SIGNAL)


class DSCloseButton extends Button:
	## 32 x 32 close control. A Button so existing callers keep their type; the glyph is drawn, not typed.
	func _init() -> void:
		custom_minimum_size = Vector2(32.0, 32.0)
		size_flags_horizontal = Control.SIZE_SHRINK_END
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Close"
		add_theme_stylebox_override("normal", ScanmonDS.style_plate(PLATE_HI, HAIRLINE, SQUARE, SQUARE))
		add_theme_stylebox_override("hover", ScanmonDS.style_plate(PLATE_HI, HAIRLINE_HI, SQUARE, SQUARE))
		add_theme_stylebox_override("pressed", ScanmonDS.style_plate(PLATE, HAIRLINE_HI, SQUARE, SQUARE))
		add_theme_stylebox_override("focus", ScanmonDS._style_underlined(PLATE_HI, SIGNAL))

	func _draw() -> void:
		ScanmonDS.draw_glyph(self, "close", Rect2(Vector2.ZERO, size).grow(-8.0), INK if is_hovered() else INK_2)


# =============================================================================
# DSTabBar: the one tab bar
# =============================================================================
class DSTabBar extends Control:
	signal tab_selected(tab_id: String)

	var _tabs: Array[Dictionary] = []   # [{id, label, badge}]
	var _active_id: String = ""
	var _hovered_idx: int = -1
	var _rects: Array[Rect2] = []
	var accent_color: Color = SIGNAL
	var bar_height: float = TAB_H
	var compact_mode: bool = false
	var prev_key: String = ""
	var next_key: String = ""

	func configure_tabs(tabs: Array[Dictionary], initial_id: String = "", p_accent: Color = SIGNAL, p_compact: bool = false) -> DSTabBar:
		_tabs = tabs.duplicate(true)
		accent_color = p_accent
		compact_mode = p_compact
		bar_height = float(BTN_H_SM) if compact_mode else float(TAB_H)
		if not initial_id.is_empty():
			_active_id = initial_id
		elif not _tabs.is_empty():
			_active_id = String(_tabs[0].get("id", ""))
		mouse_filter = Control.MOUSE_FILTER_STOP
		_recompute_layout()
		queue_redraw()
		return self

	func set_cycle_keys(p_prev: String, p_next: String) -> void:
		## Keycaps at both ends of the row (for example Q and E).
		prev_key = p_prev.to_upper()
		next_key = p_next.to_upper()
		_recompute_layout()
		queue_redraw()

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
		mouse_exited.connect(_on_mouse_exit)
		resized.connect(_recompute_layout)
		_recompute_layout()

	func _on_mouse_exit() -> void:
		if _hovered_idx != -1:
			_hovered_idx = -1
			mouse_default_cursor_shape = Control.CURSOR_ARROW
			queue_redraw()

	func _recompute_layout() -> void:
		_rects.clear()
		var pad_x: float = 12.0 if compact_mode else 16.0
		var cur_x: float = 0.0
		if not prev_key.is_empty():
			cur_x = ScanmonDS.keycap_size(prev_key).x + 12.0
		for t in _tabs:
			var lbl := String(t.get("label", "")).to_upper()
			var badge := String(t.get("badge", "")).to_upper()
			var tw: float = ScanmonDS.text_size(lbl, Type.LABEL).x
			var bw: float = 0.0
			if not badge.is_empty():
				bw = ScanmonDS.keycap_size(badge).x + 8.0
			var w: float = ceilf(tw + bw + pad_x * 2.0)
			_rects.append(Rect2(cur_x, 0.0, w, bar_height))
			cur_x += w + 4.0
		if not next_key.is_empty():
			cur_x += 8.0 + ScanmonDS.keycap_size(next_key).x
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
		ScanmonDS.draw_hairline(self, Vector2(0.0, size.y - 1.0), Vector2(size.x, size.y - 1.0))
		var cy: float = size.y * 0.5
		var pad_x: float = 12.0 if compact_mode else 16.0
		if not prev_key.is_empty():
			var pk: Vector2 = ScanmonDS.keycap_size(prev_key)
			ScanmonDS.draw_keycap(self, Rect2(0.0, cy - pk.y * 0.5, pk.x, pk.y), prev_key)
		if not next_key.is_empty() and not _rects.is_empty():
			var nk: Vector2 = ScanmonDS.keycap_size(next_key)
			ScanmonDS.draw_keycap(self, Rect2(_rects[_rects.size() - 1].end.x + 12.0, cy - nk.y * 0.5, nk.x, nk.y), next_key)
		for i in range(_tabs.size()):
			var t: Dictionary = _tabs[i]
			var r: Rect2 = _rects[i]
			var lbl := String(t.get("label", "")).to_upper()
			var badge := String(t.get("badge", "")).to_upper()
			var is_act: bool = (String(t.get("id", "")) == _active_id)
			var is_hov: bool = (i == _hovered_idx)
			if is_hov and not is_act:
				draw_rect(Rect2(r.position.x, 0.0, r.size.x, size.y - 1.0), ScanmonDS.alpha(PLATE_HI, 0.6), true)
			if is_act:
				ScanmonDS.draw_underline(self, Rect2(r.position.x, 0.0, r.size.x, size.y))
			var fg: Color = INK if is_act else (INK_2 if is_hov else INK_3)
			var tw: float = ScanmonDS.text_size(lbl, Type.LABEL).x
			ScanmonDS.draw_text(self, Rect2(r.position.x + pad_x, 0.0, tw + 2.0, size.y), lbl, Type.LABEL, fg)
			if not badge.is_empty():
				var bs: Vector2 = ScanmonDS.keycap_size(badge)
				ScanmonDS.draw_keycap(self, Rect2(r.position.x + pad_x + tw + 8.0, cy - bs.y * 0.5, bs.x, bs.y), badge,
					Tone.SIGNAL if is_act else Tone.NEUTRAL)


# =============================================================================
# DSCard and DSListRow
# =============================================================================
class DSCard extends PanelContainer:
	signal card_clicked

	var body: VBoxContainer = null
	var _interactive: bool = false
	var _hovered: bool = false
	var _selected: bool = false
	var _pad_h: int = SPACE_LG
	var _pad_v: int = SPACE_LG
	var _sb_idle: StyleBoxFlat = null
	var _sb_hover: StyleBoxFlat = null
	var _sb_selected: StyleBoxFlat = null

	func configure_card(
		_accent_col: Color = CLEAR,
		interactive: bool = false,
		pad_h: int = SPACE_LG,
		pad_v: int = SPACE_LG
	) -> DSCard:
		_interactive = interactive
		_pad_h = pad_h
		_pad_v = pad_v
		_sb_idle = ScanmonDS.style_plate(PLATE_HI, HAIRLINE, pad_h, pad_v)
		_sb_hover = ScanmonDS.style_plate(PLATE_HI, HAIRLINE_HI, pad_h, pad_v)
		_sb_selected = ScanmonDS.style_plate(ScanmonDS.mix_over(PLATE_HI, SIGNAL_WASH), HAIRLINE_HI, pad_h, pad_v)
		if interactive:
			mouse_filter = Control.MOUSE_FILTER_STOP
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		if body == null:
			body = VBoxContainer.new()
			body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			body.add_theme_constant_override("separation", SPACE_SM)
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
		mouse_entered.connect(_set_hovered.bind(true))
		mouse_exited.connect(_set_hovered.bind(false))

	func _set_hovered(h: bool) -> void:
		if _interactive and _hovered != h:
			_hovered = h
			_refresh_style()

	func _gui_input(event: InputEvent) -> void:
		if not _interactive:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				card_clicked.emit()
				accept_event()

	func _refresh_style() -> void:
		add_theme_stylebox_override("panel", _sb_selected if _selected else (_sb_hover if _hovered else _sb_idle))
		queue_redraw()

	func _draw() -> void:
		if _selected:
			ScanmonDS.draw_underline(self, Rect2(Vector2.ZERO, size))


class DSListRow extends PanelContainer:
	signal pressed

	var hbox: HBoxContainer = null
	var _selected: bool = false
	var _hovered: bool = false
	var _sb_idle: StyleBoxFlat = null
	var _sb_hover: StyleBoxFlat = null
	var _sb_selected: StyleBoxFlat = null

	func configure_row(_accent_col: Color = SIGNAL, min_height: float = ROW_H) -> DSListRow:
		custom_minimum_size = Vector2(0.0, min_height)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_sb_idle = _row_style(CLEAR)
		_sb_hover = _row_style(PLATE_HI)
		_sb_selected = _row_style(ScanmonDS.mix_over(PLATE_HI, SIGNAL_WASH))
		if hbox == null:
			hbox = HBoxContainer.new()
			hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hbox.add_theme_constant_override("separation", SPACE_MD)
			add_child(hbox)
		_refresh_style()
		return self

	static func _row_style(fill: Color) -> StyleBoxFlat:
		var sb := ScanmonDS.style_plate(fill, HAIRLINE, SPACE_MD, SPACE_SM)
		sb.set_border_width_all(SQUARE)
		sb.border_width_bottom = 1
		sb.set_corner_radius_all(SQUARE)
		return sb

	func set_selected(sel: bool) -> void:
		if _selected != sel:
			_selected = sel
			_refresh_style()

	func _ready() -> void:
		if hbox == null:
			configure_row()
		mouse_entered.connect(_set_hovered.bind(true))
		mouse_exited.connect(_set_hovered.bind(false))

	func _set_hovered(h: bool) -> void:
		if _hovered != h:
			_hovered = h
			_refresh_style()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				pressed.emit()
				accept_event()

	func _refresh_style() -> void:
		add_theme_stylebox_override("panel", _sb_selected if _selected else (_sb_hover if _hovered else _sb_idle))
		queue_redraw()

	func _draw() -> void:
		if _selected:
			ScanmonDS.draw_underline(self, Rect2(Vector2.ZERO, size))


# =============================================================================
# Small HUD nodes (each draws itself with the static helpers above)
# =============================================================================
class DSBar extends Control:
	var kind: int = BarKind.HP_ALLY
	var ratio: float = 1.0
	var ghost: float = -1.0
	var _tween: Tween = null

	func configure(p_kind: int = BarKind.HP_ALLY, height: float = 6.0) -> DSBar:
		kind = p_kind
		custom_minimum_size = Vector2(32.0, height)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		queue_redraw()
		return self

	func _init() -> void:
		custom_minimum_size = Vector2(32.0, 6.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_ratio(r: float, animate: bool = true) -> void:
		var nr: float = clampf(r, 0.0, 1.0)
		if is_equal_approx(nr, ratio):
			return
		var old: float = ratio
		ratio = nr
		if animate and nr < old and is_inside_tree():
			ghost = maxf(ghost, old)
			if _tween != null and _tween.is_valid():
				_tween.kill()
			_tween = create_tween()
			_tween.tween_interval(T_GHOST_HOLD)
			_tween.tween_method(_set_ghost, ghost, nr, T_SLOW)
		else:
			ghost = -1.0
		queue_redraw()

	func _set_ghost(v: float) -> void:
		ghost = v
		queue_redraw()

	func _exit_tree() -> void:
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_tween = null

	func _draw() -> void:
		ScanmonDS.draw_bar(self, Rect2(Vector2.ZERO, size), ratio, ScanmonDS.bar_color(kind), ghost)


class DSKeycap extends Control:
	var text: String = ""
	var tone: int = Tone.NEUTRAL

	func _init() -> void:
		custom_minimum_size = Vector2(KEYCAP, KEYCAP)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func configure(p_text: String, p_tone: int = Tone.NEUTRAL) -> DSKeycap:
		text = p_text.to_upper()
		tone = p_tone
		custom_minimum_size = ScanmonDS.keycap_size(text)
		queue_redraw()
		return self

	func _draw() -> void:
		ScanmonDS.draw_keycap(self, Rect2(Vector2.ZERO, size), text, tone)


class DSStatChip extends Control:
	var label: String = ""
	var value: String = ""
	var swatch: Color = CLEAR

	func _init() -> void:
		custom_minimum_size = Vector2(CHIP_H, CHIP_H)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func configure(p_label: String, p_value: String = "", p_swatch: Color = CLEAR) -> DSStatChip:
		label = p_label.to_upper()
		value = p_value
		swatch = p_swatch
		_sync()
		return self

	func set_value(p_value: String) -> void:
		if value != p_value:
			value = p_value
			_sync()

	func _sync() -> void:
		var w: float = 16.0 + ScanmonDS.text_size(label, Type.CAPTION).x
		if swatch.a > 0.01:
			w += 14.0
		if not value.is_empty():
			w += ScanmonDS.text_size(value, Type.NUM).x + (8.0 if not label.is_empty() else 0.0)
		custom_minimum_size = Vector2(ceilf(w / 4.0) * 4.0, CHIP_H)
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		ScanmonDS.draw_plate(self, r)
		var x: float = 8.0
		if swatch.a > 0.01:
			ScanmonDS.draw_pip(self, Vector2(x + 4.0, size.y * 0.5), 8.0, swatch)
			x += 14.0
		var lw: float = ScanmonDS.text_size(label, Type.CAPTION).x
		ScanmonDS.draw_text(self, Rect2(x, 0.0, lw + 2.0, size.y), label, Type.CAPTION, INK_3)
		if not value.is_empty():
			ScanmonDS.draw_text(self, Rect2(x, 0.0, size.x - x - 8.0, size.y), value, Type.NUM, INK, HORIZONTAL_ALIGNMENT_RIGHT)


class DSDockTile extends Control:
	## Action dock tile (64 x 72) or the wide swap tile (168 x 72).
	signal pressed

	var key_text: String = ""
	var label: String = ""
	var glyph_kind: String = ""
	var icon_texture: Texture2D = null
	var icon_draw: Callable = Callable()   # func(ci: CanvasItem, rect: Rect2, color: Color)
	var wide: bool = false
	var wide_caption: String = ""
	var cooldown_ratio: float = 0.0
	var cooldown_text: String = ""
	var active: bool = false
	var disabled: bool = false
	var _hovered: bool = false
	var _down: bool = false

	func _init() -> void:
		custom_minimum_size = DOCK_TILE
		mouse_filter = Control.MOUSE_FILTER_STOP

	func configure(p_key: String, p_label: String, p_glyph: String = "") -> DSDockTile:
		key_text = p_key.to_upper()
		label = p_label.to_upper()
		glyph_kind = p_glyph
		wide = false
		custom_minimum_size = DOCK_TILE
		queue_redraw()
		return self

	func configure_swap(p_key: String, p_caption: String, p_name: String, p_portrait: Texture2D = null) -> DSDockTile:
		key_text = p_key.to_upper()
		wide_caption = p_caption.to_upper()
		label = p_name
		icon_texture = p_portrait
		wide = true
		custom_minimum_size = DOCK_SWAP_TILE
		queue_redraw()
		return self

	func set_cooldown(ratio: float, text: String = "") -> void:
		if not is_equal_approx(ratio, cooldown_ratio) or text != cooldown_text:
			cooldown_ratio = clampf(ratio, 0.0, 1.0)
			cooldown_text = text
			queue_redraw()

	func set_active(is_on: bool) -> void:
		if active != is_on:
			active = is_on
			queue_redraw()

	func set_disabled(is_off: bool) -> void:
		if disabled != is_off:
			disabled = is_off
			queue_redraw()

	func set_icon(tex: Texture2D) -> void:
		icon_texture = tex
		queue_redraw()

	func get_state() -> int:
		var s: int = 0
		if active:
			s |= DOCK_ACTIVE
		if disabled:
			s |= DOCK_DISABLED
		if _hovered:
			s |= DOCK_HOVER
		if _down:
			s |= DOCK_PRESSED
		return s

	func _ready() -> void:
		mouse_entered.connect(_set_hovered.bind(true))
		mouse_exited.connect(_set_hovered.bind(false))

	func _set_hovered(h: bool) -> void:
		_hovered = h
		if not h:
			_down = false
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if disabled:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_down = true
				else:
					var fire: bool = _down and Rect2(Vector2.ZERO, size).has_point(mb.position)
					_down = false
					if fire:
						pressed.emit()
				queue_redraw()
				accept_event()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var state: int = get_state()
		if wide:
			ScanmonDS.draw_dock_swap_tile(self, r, key_text, wide_caption, label, icon_texture, state)
			return
		ScanmonDS.draw_dock_tile(self, r, key_text, label, state, cooldown_ratio, cooldown_text)
		var icon_rect: Rect2 = ScanmonDS.dock_tile_icon_rect(r)
		var col: Color = ScanmonDS.dock_icon_color(state, cooldown_ratio)
		if icon_texture != null:
			draw_texture_rect(icon_texture, icon_rect, false, col)
		elif icon_draw.is_valid():
			icon_draw.call(self, icon_rect, col)
		elif not glyph_kind.is_empty():
			ScanmonDS.draw_glyph(self, glyph_kind, icon_rect, col, 2.0)


class DSSquadCard extends Control:
	var member_name: String = ""
	var slot_key: String = ""
	var hp_text: String = ""
	var hp_ratio: float = 1.0
	var break_ratio: float = -1.0
	var ghost: float = -1.0
	var state: int = SquadState.ACTIVE
	var portrait: Texture2D = null
	var _tween: Tween = null

	func _init() -> void:
		custom_minimum_size = SQUAD_CARD
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_member(p_name: String, p_slot_key: String = "", p_portrait: Texture2D = null) -> DSSquadCard:
		member_name = p_name
		slot_key = p_slot_key.to_upper()
		portrait = p_portrait
		queue_redraw()
		return self

	func set_vitals(hp: float, hp_max: float, p_break_ratio: float = -1.0) -> DSSquadCard:
		var nr: float = clampf(hp / maxf(hp_max, 1.0), 0.0, 1.0)
		if nr < hp_ratio and is_inside_tree():
			ghost = maxf(ghost, hp_ratio)
			if _tween != null and _tween.is_valid():
				_tween.kill()
			_tween = create_tween()
			_tween.tween_interval(T_GHOST_HOLD)
			_tween.tween_method(_set_ghost, ghost, nr, T_SLOW)
		hp_ratio = nr
		hp_text = "%d/%d" % [int(roundf(hp)), int(roundf(hp_max))]
		break_ratio = p_break_ratio
		queue_redraw()
		return self

	func set_state(p_state: int) -> DSSquadCard:
		if state != p_state:
			state = p_state
			queue_redraw()
		return self

	func _set_ghost(v: float) -> void:
		ghost = v
		queue_redraw()

	func _exit_tree() -> void:
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_tween = null

	func _draw() -> void:
		ScanmonDS.draw_squad_card(self, Rect2(Vector2.ZERO, size), member_name, slot_key, hp_ratio, hp_text,
			break_ratio, state, portrait, ghost)


class DSBossHeader extends Control:
	var boss_name: String = ""
	var tag: String = ""
	var hp_ratio: float = 1.0
	var hp_text: String = ""
	var break_ratio: float = 1.0
	var ghost: float = -1.0
	var part_names: PackedStringArray = PackedStringArray()
	var part_ratios: PackedFloat32Array = PackedFloat32Array()
	var exposed_mask: int = 0
	var _tween: Tween = null

	func _init() -> void:
		custom_minimum_size = BOSS_HEADER_BARE
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_boss(p_name: String, p_tag: String = "") -> DSBossHeader:
		boss_name = p_name.to_upper()
		tag = p_tag.to_upper()
		queue_redraw()
		return self

	func set_hp(cur: float, max_hp: float) -> DSBossHeader:
		var nr: float = clampf(cur / maxf(max_hp, 1.0), 0.0, 1.0)
		if nr < hp_ratio and is_inside_tree():
			ghost = maxf(ghost, hp_ratio)
			if _tween != null and _tween.is_valid():
				_tween.kill()
			_tween = create_tween()
			_tween.tween_interval(T_GHOST_HOLD)
			_tween.tween_method(_set_ghost, ghost, nr, T_SLOW)
		hp_ratio = nr
		hp_text = "%d/%d" % [int(roundf(cur)), int(roundf(max_hp))]
		queue_redraw()
		return self

	func set_break(ratio: float) -> DSBossHeader:
		break_ratio = clampf(ratio, 0.0, 1.0)
		queue_redraw()
		return self

	func set_parts(names: PackedStringArray, ratios: PackedFloat32Array, p_exposed_mask: int = 0) -> DSBossHeader:
		part_names = PackedStringArray()
		for n in names:
			part_names.append(n.to_upper())
		part_ratios = ratios
		exposed_mask = p_exposed_mask
		custom_minimum_size = BOSS_HEADER if part_names.size() > 0 else BOSS_HEADER_BARE
		queue_redraw()
		return self

	func _set_ghost(v: float) -> void:
		ghost = v
		queue_redraw()

	func _exit_tree() -> void:
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_tween = null

	func _draw() -> void:
		ScanmonDS.draw_boss_header(self, Rect2(Vector2.ZERO, size), boss_name, tag, hp_ratio, hp_text, break_ratio,
			part_names, part_ratios, exposed_mask, ghost)


class DSAlertBanner extends Control:
	var title: String = ""
	var detail: String = ""
	var tone: int = Tone.SIGNAL
	var key_text: String = ""
	var key_label: String = ""
	var glyph: String = "alert"
	var key2_text: String = ""
	var key2_label: String = ""

	func _init() -> void:
		custom_minimum_size = ALERT
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func show_alert(
		p_title: String,
		p_detail: String = "",
		p_tone: int = Tone.SIGNAL,
		p_key: String = "",
		p_key_label: String = "",
		p_glyph: String = "alert",
		p_key2: String = "",
		p_key2_label: String = ""
	) -> DSAlertBanner:
		title = p_title
		detail = p_detail
		tone = p_tone
		key_text = p_key.to_upper()
		key_label = p_key_label.to_upper()
		glyph = p_glyph
		key2_text = p_key2.to_upper()
		key2_label = p_key2_label.to_upper()
		visible = true
		queue_redraw()
		return self

	func clear_alert() -> void:
		visible = false

	func _draw() -> void:
		ScanmonDS.draw_alert(self, Rect2(Vector2.ZERO, size), title, detail, tone, key_text, key_label, glyph, key2_text, key2_label)


class DSCompassStrip extends Control:
	var yaw: float = 0.0
	var objective_text: String = ""
	var distance_text: String = ""
	var objective_bearing: float = 0.0

	func _init() -> void:
		custom_minimum_size = COMPASS_BARE
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_yaw(yaw_rad: float) -> void:
		if absf(yaw_rad - yaw) > 0.002:
			yaw = yaw_rad
			queue_redraw()

	func set_objective(text: String, distance_m: float, bearing_rad: float) -> void:
		var dist: String = "%d m" % int(roundf(distance_m))
		if text != objective_text or dist != distance_text or absf(bearing_rad - objective_bearing) > 0.002:
			objective_text = text
			distance_text = dist
			objective_bearing = bearing_rad
			custom_minimum_size = COMPASS
			queue_redraw()

	func clear_objective() -> void:
		objective_text = ""
		distance_text = ""
		custom_minimum_size = COMPASS_BARE
		queue_redraw()

	func _draw() -> void:
		ScanmonDS.draw_compass(self, Rect2(Vector2.ZERO, size), yaw, objective_text, distance_text, objective_bearing)


class DSNametag extends Control:
	var tag_name: String = ""
	var faction: int = Faction.NEUTRAL
	var tier: int = TagTier.NEAR
	var hp_ratio: float = -1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(96.0, TAG_H_NEAR)

	func set_tag(p_name: String, p_faction: int = Faction.NEUTRAL, p_tier: int = TagTier.NEAR, p_hp_ratio: float = -1.0) -> DSNametag:
		var size_changed: bool = (p_name != tag_name or p_tier != tier or (p_hp_ratio >= 0.0) != (hp_ratio >= 0.0))
		tag_name = p_name if p_tier == TagTier.NEAR else p_name.to_upper()
		faction = p_faction
		tier = p_tier
		hp_ratio = p_hp_ratio
		if size_changed:
			custom_minimum_size = ScanmonDS.nametag_size(tier, tag_name, hp_ratio >= 0.0)
			size = custom_minimum_size
		queue_redraw()
		return self

	func _draw() -> void:
		ScanmonDS.draw_nametag(self, Rect2(Vector2.ZERO, size), tier, tag_name, faction, hp_ratio)


class DSInteractChip extends Control:
	var key_text: String = "F"
	var label: String = ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(INTERACT_H, INTERACT_H)

	func set_prompt(p_key: String, p_label: String) -> DSInteractChip:
		key_text = p_key.to_upper()
		label = p_label
		custom_minimum_size = ScanmonDS.interact_chip_size(key_text, label)
		size = custom_minimum_size
		queue_redraw()
		return self

	func _draw() -> void:
		ScanmonDS.draw_interact_chip(self, Rect2(Vector2.ZERO, size), key_text, label)


class DSTicker extends Control:
	var text: String = ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(64.0, TICKER_MAX.y)

	func set_text(p_text: String) -> DSTicker:
		text = p_text.to_upper()
		var w: float = ceilf((ScanmonDS.text_size(text, Type.CAPTION).x + 36.0) / 4.0) * 4.0
		custom_minimum_size = Vector2(minf(w, TICKER_MAX.x), TICKER_MAX.y)
		size = custom_minimum_size
		queue_redraw()
		return self

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		ScanmonDS.draw_plate(self, r)
		ScanmonDS.draw_pip(self, Vector2(13.0, size.y * 0.5), 6.0, INK_2)
		ScanmonDS.draw_text(self, Rect2(24.0, 0.0, size.x - 34.0, size.y), text, Type.CAPTION, INK)


class DSPromptPlate extends PanelContainer:
	## Lumi's one contextual prompt: speaker caption, up to two lines of text, optional keycap.
	var _keycap: DSKeycap = null
	var _speaker: Label = null
	var _text: Label = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_theme_stylebox_override("panel", ScanmonDS.style_plate(PLATE, HAIRLINE, SPACE_MD, SPACE_SM))
		var row := ScanmonDS.make_row(SPACE_MD)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(row)
		_keycap = DSKeycap.new()
		_keycap.visible = false
		row.add_child(_keycap)
		var col := ScanmonDS.make_col(SQUARE)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(col)
		_speaker = ScanmonDS.make_label("LUMI", Type.CAPTION, SIGNAL)
		col.add_child(_speaker)
		_text = ScanmonDS.make_label("", Type.LABEL, INK)
		_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_text.max_lines_visible = 2
		_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		col.add_child(_text)

	func set_prompt(p_text: String, p_key: String = "", p_speaker: String = "LUMI") -> DSPromptPlate:
		_text.text = p_text
		_speaker.text = p_speaker
		_speaker.visible = not p_speaker.is_empty()
		_keycap.visible = not p_key.is_empty()
		var key_w: float = 0.0
		if not p_key.is_empty():
			_keycap.configure(p_key)
			key_w = _keycap.custom_minimum_size.x + float(SPACE_MD)
		var max_text_w: float = PROMPT_MAX.x - float(SPACE_MD) * 2.0 - key_w
		_text.custom_minimum_size = Vector2(minf(max_text_w, ScanmonDS.text_size(p_text, Type.LABEL).x + 2.0), 0.0)
		reset_size()
		return self

	func get_prompt_text() -> String:
		return _text.text


# =============================================================================
# Screen header and modal shell
# =============================================================================
class DSScreenHeader extends Control:
	## 56 px header: overline, title, right-side actions, close, one hairline under. No bar beside it.
	signal close_requested

	var title: String = ""
	var overline: String = ""
	var actions: HBoxContainer = null
	var close_button: DSButton = null

	func _init() -> void:
		custom_minimum_size = Vector2(240.0, HEADER_H)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions = ScanmonDS.make_row(SPACE_SM)
		actions.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		actions.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		actions.grow_vertical = Control.GROW_DIRECTION_BOTH
		actions.alignment = BoxContainer.ALIGNMENT_END
		add_child(actions)

	func configure(p_title: String, p_overline: String = "", close_key: String = "ESC") -> DSScreenHeader:
		title = p_title
		overline = p_overline.to_upper()
		if close_button == null and not close_key.is_empty():
			close_button = ScanmonDS.make_button("Close", DSButton.Kind.GHOST, SIGNAL, close_key, BTN_H_SM)
			close_button.name = "CloseButton"
			close_button.pressed.connect(_emit_close)
			actions.add_child(close_button)
		queue_redraw()
		return self

	func set_title(p_title: String, p_overline: String = "") -> void:
		title = p_title
		overline = p_overline.to_upper()
		queue_redraw()

	func _emit_close() -> void:
		close_requested.emit()

	func _draw() -> void:
		var w: float = size.x - (actions.size.x + float(SPACE_LG) if actions != null else 0.0)
		if overline.is_empty():
			ScanmonDS.draw_text(self, Rect2(0.0, 0.0, w, size.y - 1.0), title, Type.TITLE, INK)
		else:
			ScanmonDS.draw_text(self, Rect2(0.0, 4.0, w, 18.0), overline, Type.CAPTION, INK_3)
			ScanmonDS.draw_text(self, Rect2(0.0, 22.0, w, 30.0), title, Type.TITLE, INK)
		ScanmonDS.draw_hairline(self, Vector2(0.0, size.y - 1.0), Vector2(size.x, size.y - 1.0))


class DSModalShell extends Control:
	## Scrim (world stays visible) plus a centered panel: header, body, footer.
	signal close_requested

	var scrim: ColorRect = null
	var panel: PanelContainer = null
	var header: DSScreenHeader = null
	var body: VBoxContainer = null
	var footer: HBoxContainer = null

	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		scrim = ScanmonDS.make_scrim()
		add_child(scrim)
		var center := CenterContainer.new()
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(center)
		panel = ScanmonDS.make_panel()
		center.add_child(panel)
		var col := ScanmonDS.make_col(SPACE_LG)
		panel.add_child(col)
		header = DSScreenHeader.new()
		header.close_requested.connect(_emit_close)
		col.add_child(header)
		body = ScanmonDS.make_col(SPACE_MD)
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col.add_child(body)
		footer = ScanmonDS.make_row(SPACE_SM)
		footer.alignment = BoxContainer.ALIGNMENT_END
		col.add_child(footer)

	func configure(p_title: String, p_overline: String = "", width: float = 720.0, close_key: String = "ESC") -> DSModalShell:
		header.configure(p_title, p_overline, close_key)
		panel.custom_minimum_size = Vector2(width, 0.0)
		return self

	func _emit_close() -> void:
		close_requested.emit()


# =============================================================================
# Screen nodes (map, cards, touch, charts, viewfinder, steps, roster, code)
# =============================================================================
class DSMapMarker extends Control:
	## Clickable map or atlas marker. Place it with position = map_point - anchor_offset().
	signal pressed

	var label: String = ""
	var sub: String = ""
	var state: int = MarkerState.IDLE
	var _down: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = ScanmonDS.map_marker_size("")

	func set_marker(p_label: String, p_state: int = MarkerState.IDLE, p_sub: String = "") -> DSMapMarker:
		label = p_label
		sub = p_sub
		state = p_state
		custom_minimum_size = ScanmonDS.map_marker_size(label, sub)
		size = custom_minimum_size
		queue_redraw()
		return self

	func set_state(p_state: int) -> void:
		if state != p_state:
			state = p_state
			queue_redraw()

	func anchor_offset() -> Vector2:
		return Vector2(MARKER_TILE, MARKER_TILE) * 0.5

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := event as InputEventMouseButton
			if mb.pressed:
				_down = true
			else:
				if _down and state != MarkerState.LOCKED and Rect2(Vector2.ZERO, size).has_point(mb.position):
					pressed.emit()
				_down = false
			accept_event()

	func _draw() -> void:
		ScanmonDS.draw_map_marker(self, Rect2(Vector2.ZERO, size), label, state, sub)


class DSCityCard extends Control:
	## 280 x 88 city or destination card.
	signal pressed

	var title: String = ""
	var overline: String = ""
	var meta: String = ""
	var thumb: Texture2D = null
	var selected: bool = false
	var locked: bool = false
	var current: bool = false
	var _hovered: bool = false
	var _down: bool = false

	func _init() -> void:
		custom_minimum_size = CITY_CARD
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		focus_mode = Control.FOCUS_ALL

	func set_city(p_title: String, p_overline: String = "", p_meta: String = "", p_thumb: Texture2D = null) -> DSCityCard:
		title = p_title
		overline = p_overline
		meta = p_meta
		thumb = p_thumb
		queue_redraw()
		return self

	func set_selected(is_on: bool) -> void:
		if selected != is_on:
			selected = is_on
			queue_redraw()

	func set_locked(is_on: bool) -> void:
		if locked != is_on:
			locked = is_on
			queue_redraw()

	func set_current(is_on: bool) -> void:
		if current != is_on:
			current = is_on
			queue_redraw()

	func get_state() -> int:
		var st: int = 0
		if selected or has_focus():
			st |= ITEM_SELECTED
		if locked:
			st |= ITEM_LOCKED
		if _hovered:
			st |= ITEM_HOVER
		if current:
			st |= ITEM_CURRENT
		return st

	func _ready() -> void:
		mouse_entered.connect(_set_hovered.bind(true))
		mouse_exited.connect(_set_hovered.bind(false))
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func _set_hovered(h: bool) -> void:
		_hovered = h
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := event as InputEventMouseButton
			if mb.pressed:
				_down = true
			else:
				if _down and Rect2(Vector2.ZERO, size).has_point(mb.position):
					pressed.emit()
				_down = false
			accept_event()
		elif event.is_action_pressed("ui_accept"):
			pressed.emit()
			accept_event()

	func _draw() -> void:
		ScanmonDS.draw_city_card(self, Rect2(Vector2.ZERO, size), title, overline, meta, thumb, get_state())


class DSTouchTile extends Control:
	## Touch action tile: pressed on touch down, released on touch up, one finger per tile.
	signal pressed
	signal released

	var glyph: String = ""
	var label: String = ""
	var cooldown_ratio: float = 0.0
	var active: bool = false
	var disabled: bool = false
	var _touch_index: int = -1
	var _down: bool = false

	func _init() -> void:
		custom_minimum_size = Vector2(TOUCH_TILE, TOUCH_TILE)
		mouse_filter = Control.MOUSE_FILTER_STOP

	func configure(p_glyph: String, p_label: String = "", side: float = TOUCH_TILE) -> DSTouchTile:
		glyph = p_glyph
		label = p_label
		var s: float = maxf(float(TOUCH_MIN), side)
		custom_minimum_size = Vector2(s, s)
		queue_redraw()
		return self

	func set_cooldown(ratio: float) -> void:
		var k: float = clampf(ratio, 0.0, 1.0)
		if not is_equal_approx(k, cooldown_ratio):
			cooldown_ratio = k
			queue_redraw()

	func set_active(is_on: bool) -> void:
		if active != is_on:
			active = is_on
			queue_redraw()

	func set_disabled(is_off: bool) -> void:
		if disabled != is_off:
			disabled = is_off
			if disabled:
				_set_down(false)
			queue_redraw()

	func is_held() -> bool:
		return _down

	func _set_down(is_down: bool) -> void:
		if _down == is_down:
			return
		_down = is_down
		if _down:
			pressed.emit()
		else:
			_touch_index = -1
			released.emit()
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if disabled:
			return
		if event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed and _touch_index == -1:
				_touch_index = st.index
				_set_down(true)
				accept_event()
			elif not st.pressed and st.index == _touch_index:
				_set_down(false)
				accept_event()
		elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_set_down((event as InputEventMouseButton).pressed)
			accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree() and _down:
			_set_down(false)

	func _draw() -> void:
		var st: int = 0
		if active:
			st |= DOCK_ACTIVE
		if disabled:
			st |= DOCK_DISABLED
		if _down:
			st |= DOCK_PRESSED
		ScanmonDS.draw_touch_tile(self, Rect2(Vector2.ZERO, size), glyph, label, st, cooldown_ratio)


class DSRadar extends Control:
	## Stat radar. Sits on a plate; set_axes redraws, nothing runs per frame.
	var labels: PackedStringArray = PackedStringArray()
	var values: PackedFloat32Array = PackedFloat32Array()
	var value_texts: PackedStringArray = PackedStringArray()
	var stroke: Color = INK
	var fill: Color = SIGNAL_WASH

	func _init() -> void:
		custom_minimum_size = RADAR_MIN
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_axes(p_labels: PackedStringArray, p_values: PackedFloat32Array, p_value_texts: PackedStringArray = PackedStringArray()) -> DSRadar:
		labels = p_labels
		values = p_values
		value_texts = p_value_texts
		queue_redraw()
		return self

	func set_colors(p_stroke: Color, p_fill: Color) -> void:
		stroke = p_stroke
		fill = p_fill
		queue_redraw()

	func _draw() -> void:
		ScanmonDS.draw_radar(self, Rect2(Vector2.ZERO, size), values, labels, value_texts, stroke, fill)


class DSViewfinder extends Control:
	## Photo mode frame. Fills its rect; never blocks input.
	var show_thirds: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_thirds(is_on: bool) -> void:
		if show_thirds != is_on:
			show_thirds = is_on
			queue_redraw()

	func _draw() -> void:
		ScanmonDS.draw_viewfinder(self, Rect2(Vector2.ZERO, size), show_thirds)


class DSProgressSteps extends Control:
	## Step progress for scan and emergence flows.
	var labels: PackedStringArray = PackedStringArray()
	var current: int = 0
	var ratio: float = 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(240, STEPS_H)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_steps(p_labels: PackedStringArray) -> DSProgressSteps:
		labels = p_labels
		custom_minimum_size = Vector2(maxf(240.0, float(labels.size()) * 96.0), STEPS_H)
		queue_redraw()
		return self

	func set_progress(p_current: int, p_ratio: float = 0.0) -> void:
		var k: float = clampf(p_ratio, 0.0, 1.0)
		if p_current != current or absf(k - ratio) >= 0.004:
			current = p_current
			ratio = k
			queue_redraw()

	func _draw() -> void:
		ScanmonDS.draw_progress_steps(self, Rect2(Vector2.ZERO, size), labels, current, ratio)


class DSRosterRow extends Control:
	## 52 px roster row with a portrait tile that accepts any Texture2D, live viewports included.
	signal pressed

	var member_name: String = ""
	var sub: String = ""
	var status: String = ""
	var portrait: Texture2D = null
	var selected: bool = false
	var done: bool = false
	var local: bool = false
	var empty: bool = false
	var _hovered: bool = false
	var _down: bool = false

	func _init() -> void:
		custom_minimum_size = Vector2(240, ROW_H_TALL)
		mouse_filter = Control.MOUSE_FILTER_STOP

	func set_member(p_name: String, p_sub: String = "", p_portrait: Texture2D = null) -> DSRosterRow:
		member_name = p_name
		sub = p_sub
		portrait = p_portrait
		empty = false
		queue_redraw()
		return self

	func set_empty(p_label: String = "Open slot") -> DSRosterRow:
		member_name = p_label
		sub = ""
		status = ""
		portrait = null
		empty = true
		done = false
		queue_redraw()
		return self

	func set_status(p_status: String, is_done: bool = false) -> void:
		if status != p_status or done != is_done:
			status = p_status
			done = is_done
			queue_redraw()

	func set_selected(is_on: bool) -> void:
		if selected != is_on:
			selected = is_on
			queue_redraw()

	func set_local(is_on: bool) -> void:
		if local != is_on:
			local = is_on
			queue_redraw()

	func _ready() -> void:
		mouse_entered.connect(_set_hovered.bind(true))
		mouse_exited.connect(_set_hovered.bind(false))

	func _set_hovered(h: bool) -> void:
		_hovered = h
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := event as InputEventMouseButton
			if mb.pressed:
				_down = true
			else:
				if _down and Rect2(Vector2.ZERO, size).has_point(mb.position):
					pressed.emit()
				_down = false
			accept_event()

	func _draw() -> void:
		var st: int = 0
		if selected:
			st |= ITEM_SELECTED
		if _hovered:
			st |= ITEM_HOVER
		if local:
			st |= ITEM_CURRENT
		if done:
			st |= ITEM_DONE
		if empty:
			st |= ITEM_EMPTY
		ScanmonDS.draw_roster_row(self, Rect2(Vector2.ZERO, size), member_name, sub, status, portrait, st)


class DSCodeDisplay extends Control:
	## Big room code, one tile per character.
	var code: String = ""
	var cells: int = 4

	func _init() -> void:
		custom_minimum_size = ScanmonDS.code_display_size(cells)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_code(p_code: String, p_cells: int = 4) -> DSCodeDisplay:
		code = p_code
		cells = maxi(1, p_cells)
		custom_minimum_size = ScanmonDS.code_display_size(cells)
		queue_redraw()
		return self

	func _draw() -> void:
		ScanmonDS.draw_code_display(self, Rect2(Vector2.ZERO, size), code, cells)


# =============================================================================
# QRCodeView: ISO/IEC 18004 pure-GDScript QR renderer (the one light surface)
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
		ScanmonDS.draw_plate(self, Rect2(ox, oy, side, side), QR_LIGHT, HAIRLINE)
		var quiet: int = 2
		var total_cells: float = float(_grid_size + quiet * 2)
		var cell: float = side / total_cells
		var dark_col: Color = QR_DARK
		for y in range(_grid_size):
			for x in range(_grid_size):
				if _modules[y * _grid_size + x] != 0:
					var rx: float = ox + float(x + quiet) * cell
					var ry: float = oy + float(y + quiet) * cell
					draw_rect(Rect2(rx, ry, ceilf(cell), ceilf(cell)), dark_col, true)


# =============================================================================
# FadedScroll: scroll container with fade curtains and a square 4 px thumb
# =============================================================================
class _ScrollFadeCurtain extends Control:
	var fade_color: Color = PANEL
	var fade_height_px: float = 30.0
	var top_strength: float = 0.0
	var bottom_strength: float = 0.0
	var bottom_inset_px: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		if size.x < 8.0 or size.y < 16.0:
			return
		var fh: float = minf(fade_height_px, size.y * 0.34)
		const STEPS: int = 10
		if top_strength > 0.01:
			var strip_h: float = fh / float(STEPS)
			for i in range(STEPS):
				var t0: float = float(i) / float(STEPS)
				var a: float = pow(1.0 - t0, 1.9) * top_strength * fade_color.a
				draw_rect(Rect2(0.0, float(i) * strip_h, size.x, strip_h + 0.6), Color(fade_color.r, fade_color.g, fade_color.b, a), true)
		if bottom_strength > 0.01:
			var strip_h: float = fh / float(STEPS)
			var inset: float = minf(bottom_inset_px, size.y * 0.2)
			var y_start: float = size.y - inset - fh
			for i in range(STEPS):
				var t1: float = float(i + 1) / float(STEPS)
				var a: float = pow(t1, 1.9) * bottom_strength * fade_color.a
				draw_rect(Rect2(0.0, y_start + float(i) * strip_h, size.x, strip_h + 0.6), Color(fade_color.r, fade_color.g, fade_color.b, a), true)
			if inset > 0.0:
				# While more content waits below, the last rows dissolve above a quiet band, so a
				# half shown line never sits on the viewport edge.
				draw_rect(Rect2(0.0, size.y - inset, size.x, inset), Color(fade_color.r, fade_color.g, fade_color.b, bottom_strength), true)


class FadedScroll extends MarginContainer:
	var scroll: ScrollContainer = null
	var _curtain: _ScrollFadeCurtain = null
	var fade_color: Color = PANEL
	var fade_height_px: float = 30.0

	var scroll_vertical: int:
		get:
			return scroll.scroll_vertical if scroll != null else 0
		set(value):
			if scroll != null:
				scroll.scroll_vertical = value
				_update_fade()

	var horizontal_scroll_mode: ScrollContainer.ScrollMode:
		get:
			return scroll.horizontal_scroll_mode if scroll != null else ScrollContainer.SCROLL_MODE_DISABLED
		set(value):
			if scroll != null:
				scroll.horizontal_scroll_mode = value

	var vertical_scroll_mode: ScrollContainer.ScrollMode:
		get:
			return scroll.vertical_scroll_mode if scroll != null else ScrollContainer.SCROLL_MODE_AUTO
		set(value):
			if scroll != null:
				scroll.vertical_scroll_mode = value

	var follow_focus: bool:
		get:
			return scroll.follow_focus if scroll != null else false
		set(value):
			if scroll != null:
				scroll.follow_focus = value

	## Height of the quiet band kept under the bottom fade while more content waits below.
	var bottom_inset_px: float:
		get:
			return _curtain.bottom_inset_px if _curtain != null else 0.0
		set(value):
			if _curtain != null:
				_curtain.bottom_inset_px = maxf(0.0, value)
				_curtain.queue_redraw()

	func _init(p_fade_color: Color = PANEL, p_fade_px: float = 30.0) -> void:
		fade_color = p_fade_color
		fade_height_px = p_fade_px
		add_theme_constant_override("margin_left", 0)
		add_theme_constant_override("margin_right", 0)
		add_theme_constant_override("margin_top", 0)
		add_theme_constant_override("margin_bottom", 0)
		clip_contents = true

		scroll = ScrollContainer.new()
		scroll.name = "InnerScroll"
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		_style_scrollbar(scroll)
		super.add_child(scroll)

		_curtain = _ScrollFadeCurtain.new()
		_curtain.name = "ScrollFadeCurtain"
		_curtain.fade_color = fade_color
		_curtain.fade_height_px = fade_height_px
		_curtain.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_curtain.size_flags_vertical = Control.SIZE_EXPAND_FILL
		super.add_child(_curtain)

	static func _style_scrollbar(sc: ScrollContainer) -> void:
		var vbar := sc.get_v_scroll_bar()
		if vbar == null:
			return
		vbar.custom_minimum_size = Vector2(4.0, 0.0)
		var track := StyleBoxEmpty.new()
		var grab := StyleBoxFlat.new()
		grab.bg_color = HAIRLINE_HI
		grab.set_corner_radius_all(SQUARE)
		var grab_hi := grab.duplicate() as StyleBoxFlat
		grab_hi.bg_color = INK_3
		vbar.add_theme_stylebox_override("scroll", track)
		vbar.add_theme_stylebox_override("grabber", grab)
		vbar.add_theme_stylebox_override("grabber_highlight", grab_hi)
		vbar.add_theme_stylebox_override("grabber_pressed", grab_hi)

	func _ready() -> void:
		var vbar := scroll.get_v_scroll_bar()
		if vbar != null:
			if not vbar.value_changed.is_connected(_on_vbar_changed):
				vbar.value_changed.connect(_on_vbar_changed)
			if not vbar.changed.is_connected(_update_fade):
				vbar.changed.connect(_update_fade)
		if not resized.is_connected(_update_fade):
			resized.connect(_update_fade)
		call_deferred("_update_fade")

	func set_fade_color(col: Color) -> void:
		fade_color = col
		if _curtain != null:
			_curtain.fade_color = col
			_curtain.queue_redraw()

	func set_fade_height(px: float) -> void:
		fade_height_px = maxf(8.0, px)
		if _curtain != null:
			_curtain.fade_height_px = fade_height_px
			_curtain.queue_redraw()

	func add_content(node: Control) -> void:
		if scroll != null:
			scroll.add_child(node)
			call_deferred("_update_fade")

	func get_scroll_container() -> ScrollContainer:
		return scroll

	func get_v_scroll_bar() -> VScrollBar:
		return scroll.get_v_scroll_bar() if scroll != null else null

	func get_h_scroll_bar() -> HScrollBar:
		return scroll.get_h_scroll_bar() if scroll != null else null

	func _on_vbar_changed(_val: float) -> void:
		_update_fade()

	func _update_fade() -> void:
		if scroll == null or _curtain == null:
			return
		var vbar := scroll.get_v_scroll_bar()
		if vbar == null:
			return
		var max_scroll: float = maxf(0.0, vbar.max_value - vbar.page)
		if max_scroll <= 1.0:
			if _curtain.top_strength != 0.0 or _curtain.bottom_strength != 0.0:
				_curtain.top_strength = 0.0
				_curtain.bottom_strength = 0.0
				_curtain.queue_redraw()
			return
		var cur_v: float = clampf(vbar.value, 0.0, max_scroll)
		var new_top: float = clampf(cur_v / 26.0, 0.0, 1.0)
		var new_bot: float = clampf((max_scroll - cur_v) / 26.0, 0.0, 1.0)
		if absf(new_top - _curtain.top_strength) > 0.01 or absf(new_bot - _curtain.bottom_strength) > 0.01:
			_curtain.top_strength = new_top
			_curtain.bottom_strength = new_bot
			_curtain.queue_redraw()


# ds-legacy: begin
# =============================================================================
# LEGACY: everything below is retired. It keeps compiling so unmigrated files still load and is
# deleted. See the ScanmonDS style guide.
# =============================================================================
const RADIUS_SHARP: int = RADIUS
const RADIUS_CARD: int = RADIUS
const RADIUS_BADGE: int = RADIUS
const INK_PRIMARY: Color = INK
const INK_SECONDARY: Color = INK_2
const INK_MUTED: Color = INK_3
const INK_ON_LIGHT: Color = INK_ON_SIGNAL
const BG_CANVAS: Color = Color(0.035, 0.043, 0.059, 1.0)
const BG_ELEVATED: Color = Color(0.063, 0.075, 0.102, 1.0)
const BG_GLASS: Color = PLATE
const BG_GLASS_SUBTLE: Color = PLATE
const SURFACE: Color = Color(0.063, 0.075, 0.102, 1.0)
const SURFACE_HI: Color = Color(0.094, 0.110, 0.141, 1.0)
const INPUT_BG: Color = INPUT
const HAIRLINE_SOFT: Color = Color(0.953, 0.941, 0.914, 0.08)
const SEM_GOOD: Color = SEM_ALLY
const SEM_WARN: Color = SEM_BREAK
const MODE_CITY: Color = INK_2
const MODE_COURT: Color = SEM_BREAK
const MODE_RAID: Color = SEM_DANGER
const MODE_PVP: Color = INK_2
const MODE_QUEST: Color = SEM_ALLY
const LIGHT_GLASS: Color = Color(0.975, 0.968, 0.955, 0.86)
const LIGHT_GLASS_HI: Color = Color(0.992, 0.988, 0.980, 0.95)
const LIGHT_INK: Color = Color("#141923")
const LIGHT_INK_SUB: Color = Color("#465062")
const LIGHT_HAIRLINE: Color = Color(0.08, 0.10, 0.14, 0.16)
const LIGHT_HAIRLINE_HI: Color = Color(0.08, 0.10, 0.14, 0.36)


static func get_mode_color(mode_kind: String) -> Color:
	## LEGACY (delete in ds-03): modes are told apart by glyph and label, not hue.
	match mode_kind.strip_edges().to_lower():
		"court", "duel", "pve", "battle_court":
			return MODE_COURT
		"raid", "kaiju", "boss", "coop":
			return MODE_RAID
		"quest", "field_quest", "ally", "discovery":
			return MODE_QUEST
		_:
			return INK_2


static func make_panel_style(
	bg: Color = SURFACE,
	border: Color = HAIRLINE,
	_radius: int = 0,
	pad_h: int = SPACE_LG,
	pad_v: int = SPACE_MD,
	_left_accent: Color = CLEAR,
	_left_accent_w: int = 0
) -> StyleBoxFlat:
	## LEGACY (delete in ds-03): use style_plate.
	return style_plate(bg, border, pad_h, pad_v)


static func draw_fading_strip(ci: CanvasItem, rect: Rect2, left_col: Color, _right_col: Color = CLEAR) -> void:
	## LEGACY (delete in ds-03): gradients are retired; draws a flat strip. Use draw_plate.
	if ci != null and rect.size.x >= 4.0 and rect.size.y >= 2.0:
		ci.draw_rect(rect, left_col, true)


static func draw_catalyst_chamfer(
	ci: CanvasItem,
	rect: Rect2,
	fill: Color,
	border: Color = CLEAR,
	_chamfer_px: float = 6.0,
	border_w: float = 1.0
) -> void:
	## LEGACY (delete in ds-03): chamfers are retired; draws the unified plate.
	draw_plate(ci, rect, fill, border, RADIUS, border_w)


static func draw_diamond(
	ci: CanvasItem,
	center: Vector2,
	radius: float,
	fill: Color,
	outline: Color = CLEAR,
	outline_w: float = 1.4
) -> void:
	## LEGACY (delete in ds-03): diamonds are retired; draws the square pip of the family.
	if ci == null or radius < 1.5:
		return
	var side: float = maxf(3.0, roundf(radius * 1.5))
	if fill.a > 0.004:
		draw_pip(ci, center, side, fill)
	if outline.a > 0.004 and outline_w > 0.0:
		ci.draw_rect(Rect2(roundf(center.x - side * 0.5) + 0.5, roundf(center.y - side * 0.5) + 0.5, side - 1.0, side - 1.0), outline, false, 1.0)


static func draw_catalyst_diamond(ci: CanvasItem, center: Vector2, radius: float, fill: Color = SIGNAL) -> void:
	## LEGACY (delete in ds-03): use draw_pip or draw_objective_marker.
	draw_diamond(ci, center, radius, fill)


static func draw_mode_crest(ci: CanvasItem, _mode_kind: String, center: Vector2, radius: float, col: Color) -> void:
	## LEGACY (delete in ds-03): crests are retired; draws the square pip. Use draw_glyph.
	draw_pip(ci, center, maxf(4.0, roundf(radius * 1.2)), col)


static func make_mode_badge(text_val: String, _accent_col: Color = SIGNAL, _font_size: int = 12) -> PanelContainer:
	## LEGACY (delete in ds-03): use make_stat_chip.
	var pc := make_plate(PLATE_HI, SPACE_SM, SQUARE)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(make_label(text_val, Type.CAPTION, INK_2))
	return pc


static func make_keycap_badge(key_text: String, inverted: bool = false) -> DSKeycap:
	## LEGACY (delete in ds-03): use make_keycap.
	return make_keycap(key_text, Tone.SIGNAL if inverted else Tone.NEUTRAL)
# ds-legacy: end
