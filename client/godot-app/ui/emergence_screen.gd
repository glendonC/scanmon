class_name EmergenceScreen
extends Control
## Screen 2 - @Inmerson-Inspired Optical Halftone Emergence inside Tonal Halo (Godot 4.7.2).
##
## Centers the dark feathered rounded-square optical card (#06080C) driven by
## `res://shaders/ui_halftone_emergence.gdshader` inside a luminous radial tonal halo
## tinted softly by the emerging specimen's Material-Family palette.
## Displays crisp QOVES thin two-tone emergence title, chamfered 988-pt OVR budget badge,
## Compounding Species First-Discovery Pioneer / Material Form Variant badges, and 4 CIELAB swatch pills.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const PillBtnCls = preload("res://ui/scanmon_pill_button.gd")
const HALFTONE_SHADER_PATH: String = "res://shaders/ui_halftone_emergence.gdshader"

signal reveal_specimen_pressed(blueprint: Dictionary)
signal rescan_pressed

const EMERGENCE_DURATION_S: float = 3.2

var _blueprint: Dictionary = {}
var _discovery_meta: Dictionary = {}
var _mat_palette: Dictionary = {}
var _progress: float = 0.0
var _auto_running: bool = false
var _completed_emitted: bool = false

var _bg_rect: ColorRect = null
var _bg_halo_mat: ShaderMaterial = null
var _top_bar_panel: PanelContainer = null
var _top_divider: ColorRect = null
var _brand_rtl: RichTextLabel = null
var _card_wrap: Control = null
var _main_col: VBoxContainer = null
var _card_rect: ColorRect = null
var _shader_mat: ShaderMaterial = null
var _top_pct_lbl: Label = null
var _card_phase_lbl: Label = null
var _discovery_badge_row: HBoxContainer = null
var _title_rtl: RichTextLabel = null
var _ovr_badge_panel: PanelContainer = null
var _ovr_badge_lbl: Label = null
var _mat_pill_panel: PanelContainer = null
var _mat_pill_lbl: Label = null
var _swatch_row: HBoxContainer = null
var _rail_bg: ColorRect = null
var _rail_fill: ColorRect = null
var _rail_track: Control = null
var _btn_reveal: PillBtnCls = null
var _btn_rescan: PillBtnCls = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_apply_responsive_layout()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _card_wrap != null:
		_apply_responsive_layout()


func _apply_responsive_layout() -> void:
	if _card_wrap == null:
		return
	var vh: float = size.y if size.y > 100.0 else 800.0
	var compact: bool = vh <= 620.0
	var side: float = clampf(floorf(vh * 0.44), 216.0, 384.0) if compact else 384.0
	var card_sz := Vector2(side, side)
	_card_wrap.custom_minimum_size = card_sz
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("card_size", card_sz)
	if _main_col != null:
		_main_col.add_theme_constant_override("separation", 9 if compact else 14)


func start_emergence(bp: Dictionary, auto_advance: bool = true, discovery_meta: Dictionary = {}) -> void:
	_blueprint = bp
	_discovery_meta = discovery_meta.duplicate()
	_apply_blueprint_visuals(bp)
	_progress = 0.0
	_completed_emitted = false
	_auto_running = auto_advance
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("time_override", -1.0)
	_sync_progress_ui()


func set_preview_state(bp: Dictionary, progress: float, shader_time: float = 1.65, discovery_meta: Dictionary = {}) -> void:
	_blueprint = bp
	_discovery_meta = discovery_meta.duplicate()
	_apply_blueprint_visuals(bp)
	_auto_running = false
	_progress = clampf(progress, 0.0, 1.0)
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("time_override", shader_time)
	_sync_progress_ui()


func get_shader_material() -> ShaderMaterial:
	return _shader_mat


func _apply_blueprint_visuals(bp: Dictionary) -> void:
	var tax: Dictionary = bp.get("taxonomy", {})
	var dom_mat: String = String(tax.get("dominant_material", "ceramic_mineral"))
	_mat_palette = UIKit.get_material_palette(dom_mat)

	var field_col: Color = _mat_palette["field"]
	var accent: Color = UIKit.V4_ACCENT
	var accents := UIKit.extract_accent_colors(bp)

	# Unified v4 calm dark obsidian backdrop with subtle material warmth behind the halftone card
	if _bg_halo_mat != null:
		var base_dark := UIKit.V4_BG_SOLID
		var halo_warm := field_col.lerp(base_dark, 0.55)
		_bg_halo_mat.set_shader_parameter("base_col", Vector3(base_dark.r, base_dark.g, base_dark.b))
		_bg_halo_mat.set_shader_parameter("halo_col", Vector3(halo_warm.r, halo_warm.g, halo_warm.b))
	if _top_bar_panel != null:
		_top_bar_panel.add_theme_stylebox_override("panel", UIKit.make_box(UIKit.V4_BG_SOLID, Color(0, 0, 0, 0), 0, 0, 28, 14))
	if _top_divider != null:
		_top_divider.color = UIKit.V4_HAIRLINE
	UIKit.set_two_tone_text_colored(_brand_rtl, "Scanmon", "awakening", UIKit.V4_INK_PRIMARY, UIKit.V4_INK_MUTED)
	if _top_pct_lbl != null:
		_top_pct_lbl.add_theme_color_override("font_color", UIKit.V4_INK_SECONDARY)

	if _shader_mat != null:
		_shader_mat.set_shader_parameter("accent_primary", accents[0].lerp(field_col, 0.42))
		_shader_mat.set_shader_parameter("accent_secondary", accents[1])

	# First Discovery / Form Variant badge (v4 4px clean tags)
	for c in _discovery_badge_row.get_children():
		c.queue_free()
	var disc_info: Dictionary = UIKit.detect_discovery_badge(bp, _discovery_meta)
	var disc_kind: String = String(disc_info.get("kind", "canonical"))
	if disc_kind == "pioneer":
		_discovery_badge_row.visible = true
		_discovery_badge_row.add_child(UIKit.make_pill_tag(
			"FIRST DISCOVERY",
			Color("#3B2809"),
			Color("#FDE6A8"),
			Color("#D8A236"),
			9
		))
	elif disc_kind == "variant":
		_discovery_badge_row.visible = true
		_discovery_badge_row.add_child(UIKit.make_pill_tag(
			"FORM VARIANT",
			UIKit.V4_SURFACE,
			UIKit.V4_INK_PRIMARY,
			UIKit.V4_HAIRLINE_HI,
			9
		))
	else:
		_discovery_badge_row.visible = false

	var origin_short: String = UIKit.short_origin_descriptor(bp)
	UIKit.set_two_tone_text_colored(
		_title_rtl,
		String(bp.get("display_name", "Scanmon")),
		"from %s" % origin_short,
		UIKit.V4_INK_PRIMARY,
		UIKit.V4_INK_MUTED
	)

	if _ovr_badge_panel != null:
		_ovr_badge_panel.visible = false

	_mat_pill_panel.add_theme_stylebox_override("panel", UIKit.make_box(UIKit.V4_SURFACE, UIKit.V4_HAIRLINE, 1, UIKit.V4_RADIUS_SM, 10, 4))
	_mat_pill_lbl.text = String(_mat_palette["label"])
	_mat_pill_lbl.add_theme_color_override("font_color", UIKit.V4_INK_SECONDARY)

	# Clean 14px circular pigment dots (NO raw #HEX text pills!)
	for c in _swatch_row.get_children():
		c.queue_free()
	var four_hex := UIKit.extract_four_swatches(bp)
	for hx in four_hex:
		var col := Color(hx)
		var dot := PanelContainer.new()
		dot.custom_minimum_size = Vector2(16, 16)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.add_theme_stylebox_override("panel", UIKit.make_box(col, Color(1, 1, 1, 0.24), 1, 8, 0, 0))
		_swatch_row.add_child(dot)

	if _rail_bg != null:
		_rail_bg.color = DS.HAIRLINE
	_rail_fill.color = DS.SIGNAL
	_btn_reveal.set_accent_color(accent)
	_btn_rescan.set_accent_color(accent)


func _process(delta: float) -> void:
	if not visible or not _auto_running:
		return
	_progress = minf(1.0, _progress + delta / EMERGENCE_DURATION_S)
	_sync_progress_ui()
	if _progress >= 1.0 and not _completed_emitted:
		_completed_emitted = true
		_auto_running = false
		reveal_specimen_pressed.emit(_blueprint)


func _sync_progress_ui() -> void:
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("emergence_progress", _progress)
	var pct: int = int(round(_progress * 100.0))
	if _top_pct_lbl != null:
		_top_pct_lbl.text = "%d%%" % pct
	if _card_phase_lbl != null:
		if _progress < 0.30:
			_card_phase_lbl.text = "Reading shape and color..."
		elif _progress < 0.65:
			_card_phase_lbl.text = "Shaping your companion..."
		elif _progress < 0.92:
			_card_phase_lbl.text = "Waking up..."
		else:
			_card_phase_lbl.text = "Ready to meet"
	if _rail_fill != null and _rail_track != null:
		_rail_fill.size = Vector2(_rail_track.size.x * _progress, 2.5)


func _build_ui() -> void:
	# Soft radial tonal halo backdrop tinted gently by the emerging creature's material family
	_bg_rect = ColorRect.new()
	_bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_rect.color = Color.WHITE
	var halo_sh := Shader.new()
	halo_sh.code = """shader_type canvas_item;
uniform vec3 base_col : source_color = vec3(0.965, 0.902, 0.863);
uniform vec3 halo_col : source_color = vec3(0.871, 0.478, 0.337);
void fragment() {
	vec2 d = (UV - vec2(0.50, 0.44)) * vec2(1.42, 1.0);
	float r = length(d);
	float bloom = exp(-r * r * 3.8) * 0.34;
	float ring = exp(-pow((r - 0.33) * 10.0, 2.0)) * 0.08;
	vec3 col = mix(base_col, halo_col, clamp(bloom + ring, 0.0, 0.44));
	COLOR = vec4(col, 1.0);
}
"""
	_bg_halo_mat = ShaderMaterial.new()
	_bg_halo_mat.shader = halo_sh
	_bg_rect.material = _bg_halo_mat
	add_child(_bg_rect)

	var root_v := VBoxContainer.new()
	root_v.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_v.add_theme_constant_override("separation", 0)
	add_child(root_v)

	# --- Top Minimal Dark Bar ---
	_top_bar_panel = PanelContainer.new()
	_top_bar_panel.add_theme_stylebox_override("panel", UIKit.make_box(UIKit.V4_BG_SOLID, Color(0, 0, 0, 0), 0, 0, 28, 14))
	root_v.add_child(_top_bar_panel)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 12)
	_top_bar_panel.add_child(top_h)

	_brand_rtl = UIKit.make_two_tone_title("Scanmon", "awakening", 20, true)
	_brand_rtl.custom_minimum_size = Vector2(280, 0)
	top_h.add_child(_brand_rtl)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(sp)

	_top_pct_lbl = UIKit.make_mono_label("56%", 11, UIKit.V4_INK_SECONDARY, true)
	top_h.add_child(_top_pct_lbl)

	_top_divider = UIKit.make_hairline(true, UIKit.V4_HAIRLINE)
	root_v.add_child(_top_divider)

	# --- Centered Luminous Emergence Composition ---
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(center)

	_main_col = VBoxContainer.new()
	_main_col.alignment = BoxContainer.ALIGNMENT_CENTER
	_main_col.add_theme_constant_override("separation", 14)
	center.add_child(_main_col)
	var col := _main_col

	# Hero Dark Rounded-Square Optical Halftone Card (#06080C) gleaming inside tonal halo
	var card_holder := CenterContainer.new()
	col.add_child(card_holder)

	var card_size := Vector2(384, 384)
	_card_wrap = Control.new()
	_card_wrap.custom_minimum_size = card_size
	card_holder.add_child(_card_wrap)
	var card_wrap := _card_wrap

	_card_rect = ColorRect.new()
	_card_rect.name = "HalftoneOpticalCard"
	_card_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card_rect.color = Color.WHITE
	var sh := ResourceLoader.load(HALFTONE_SHADER_PATH) as Shader
	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = sh
	_shader_mat.set_shader_parameter("card_size", card_size)
	_shader_mat.set_shader_parameter("corner_radius", float(DS.RADIUS_CARD))
	_shader_mat.set_shader_parameter("grid_density", 46.0)
	_shader_mat.set_shader_parameter("wave_speed", 0.72)
	_shader_mat.set_shader_parameter("chroma_sep", 0.052)
	_shader_mat.set_shader_parameter("emergence_progress", 0.56)
	_card_rect.material = _shader_mat
	card_wrap.add_child(_card_rect)

	var phase_pill := PanelContainer.new()
	phase_pill.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	phase_pill.offset_left = 24
	phase_pill.offset_right = -24
	phase_pill.offset_top = -44
	phase_pill.offset_bottom = -16
	phase_pill.add_theme_stylebox_override("panel", UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE_HI, UIKit.V4_RADIUS_MD, 14, 5))
	card_wrap.add_child(phase_pill)

	_card_phase_lbl = UIKit.make_body_label("Shaping your companion...", 11, UIKit.V4_INK_PRIMARY, "medium")
	_card_phase_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	phase_pill.add_child(_card_phase_lbl)

	# Compounding Species Pioneer / Material Form Variant Prestige Badge row (visible when applicable)
	var disc_center := CenterContainer.new()
	col.add_child(disc_center)
	_discovery_badge_row = HBoxContainer.new()
	_discovery_badge_row.add_theme_constant_override("separation", 8)
	_discovery_badge_row.visible = false
	disc_center.add_child(_discovery_badge_row)

	# Below Optical Card: QOVES Two-Tone Thin Title
	var title_center := CenterContainer.new()
	col.add_child(title_center)
	_title_rtl = UIKit.make_two_tone_title("Kilnmug", "emerging from ceramic mug", 28, false)
	_title_rtl.custom_minimum_size = Vector2(580, 0)
	_title_rtl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_center.add_child(_title_rtl)

	# OVR Budget Badge + Material Family Chip + Extracted 4-Swatch Pigment Pills
	var sw_center := CenterContainer.new()
	col.add_child(sw_center)

	var sw_outer := HBoxContainer.new()
	sw_outer.add_theme_constant_override("separation", 7)
	sw_center.add_child(sw_outer)

	_ovr_badge_panel = PanelContainer.new()
	_ovr_badge_panel.add_theme_stylebox_override("panel", DS.make_panel_style(DS.SURFACE, DS.SIGNAL, DS.RADIUS_SHARP, 10, 4))
	_ovr_badge_lbl = UIKit.make_mono_label("988 / 1000 PT", 9, DS.INK_PRIMARY, true)
	_ovr_badge_panel.add_child(_ovr_badge_lbl)
	sw_outer.add_child(_ovr_badge_panel)

	_mat_pill_panel = PanelContainer.new()
	_mat_pill_lbl = UIKit.make_mono_label("CERAMIC MINERAL", 9, DS.INK_SECONDARY, true)
	_mat_pill_panel.add_child(_mat_pill_lbl)
	sw_outer.add_child(_mat_pill_panel)

	_swatch_row = HBoxContainer.new()
	_swatch_row.add_theme_constant_override("separation", 5)
	sw_outer.add_child(_swatch_row)

	# Razor-thin 2.5px tonal progress rail
	var rail_center := CenterContainer.new()
	col.add_child(rail_center)

	_rail_track = Control.new()
	_rail_track.custom_minimum_size = Vector2(384, 2.5)
	rail_center.add_child(_rail_track)

	_rail_bg = ColorRect.new()
	_rail_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rail_bg.color = DS.HAIRLINE
	_rail_track.add_child(_rail_bg)

	_rail_fill = ColorRect.new()
	_rail_fill.position = Vector2.ZERO
	_rail_fill.size = Vector2(215, 2.5)
	_rail_fill.color = DS.SIGNAL
	_rail_track.add_child(_rail_fill)

	# Tactile Tonal Pill Action Row
	var btn_center := CenterContainer.new()
	col.add_child(btn_center)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_center.add_child(btn_row)

	_btn_reveal = PillBtnCls.new()
	_btn_reveal.configure("MEET COMPANION", "diamond", PillBtnCls.VariantStyle.LIGHT, UIKit.V4_ACCENT, true)
	_btn_reveal.custom_minimum_size = Vector2(216, 40)
	_btn_reveal.pressed.connect(func():
		_auto_running = false
		reveal_specimen_pressed.emit(_blueprint)
	)
	btn_row.add_child(_btn_reveal)

	_btn_rescan = PillBtnCls.new()
	_btn_rescan.configure("RESCAN", "circle", PillBtnCls.VariantStyle.DARK, UIKit.V4_ACCENT, false)
	_btn_rescan.custom_minimum_size = Vector2(132, 40)
	_btn_rescan.pressed.connect(func():
		_auto_running = false
		rescan_pressed.emit()
	)
	btn_row.add_child(_btn_rescan)
