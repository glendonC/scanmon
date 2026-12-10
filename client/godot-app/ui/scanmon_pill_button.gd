# ui-system: unified
# ds-legacy: begin
class_name ScanmonPillButton
extends Control
## Legacy shim (delete in ds-03). The pill button is retired: this wraps one ScanmonDS.DSButton so
## the three screens that still construct it keep working and already show the unified square button.
## New code calls ScanmonDS.make_button(caption, kind, accent, hotkey, height, chevron).

const DSRef = preload("res://ui/design_system.gd")

signal pressed

enum VariantStyle {
	LIGHT,
	DARK,
	ACCENT,
	FROSTED_ON_COLOR,
	CHIP_COMPACT,
	DARK_GLASS,
}

var caption: String = "":
	set(v):
		caption = v
		_sync()
var glyph_kind: String = ""
var show_arrow: bool = true:
	set(v):
		show_arrow = v
		_sync()
var variant: VariantStyle = VariantStyle.DARK:
	set(v):
		variant = v
		_sync()
var accent_color: Color = DSRef.SIGNAL
var hotkey_badge: String = "":
	set(v):
		hotkey_badge = v
		_sync()
var is_active_chip: bool = false:
	set(v):
		is_active_chip = v
		if _btn != null:
			_btn.set_active(v)
var is_disabled_btn: bool = false:
	set(v):
		is_disabled_btn = v
		if _btn != null:
			_btn.set_disabled(v)

var _btn: DSRef.DSButton = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_btn = DSRef.DSButton.new()
	_btn.name = "Button"
	add_child(_btn)
	_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_btn.pressed.connect(_on_button_pressed)
	_sync()


func configure(
	p_caption: String,
	p_glyph_kind: String = "",
	p_variant: VariantStyle = VariantStyle.DARK,
	p_accent: Color = DSRef.SIGNAL,
	p_show_arrow: bool = true,
	p_hotkey: String = ""
) -> void:
	caption = p_caption
	glyph_kind = p_glyph_kind
	variant = p_variant
	accent_color = p_accent
	show_arrow = p_show_arrow
	hotkey_badge = p_hotkey


func set_tonal_palette(_pal: Dictionary) -> void:
	pass


func set_accent_color(col: Color) -> void:
	accent_color = col


func set_caption(text_val: String) -> void:
	caption = text_val


func set_active(active: bool) -> void:
	is_active_chip = active


func set_variant(p_variant: VariantStyle) -> void:
	variant = p_variant


func _on_button_pressed() -> void:
	pressed.emit()


func _sync() -> void:
	if _btn == null:
		return
	var compact: bool = variant == VariantStyle.CHIP_COMPACT or variant == VariantStyle.DARK_GLASS or variant == VariantStyle.FROSTED_ON_COLOR
	var kind: int = DSRef.DSButton.Kind.PRIMARY if variant == VariantStyle.LIGHT else DSRef.DSButton.Kind.SECONDARY
	_btn.configure(caption, kind, DSRef.SIGNAL, hotkey_badge, float(DSRef.BTN_H_SM if compact else DSRef.BTN_H), show_arrow and not compact)
	_btn.set_active(is_active_chip)
	_btn.set_disabled(is_disabled_btn)
	custom_minimum_size = Vector2(maxf(custom_minimum_size.x, _btn.custom_minimum_size.x), maxf(custom_minimum_size.y, _btn.custom_minimum_size.y))
# ds-legacy: end
