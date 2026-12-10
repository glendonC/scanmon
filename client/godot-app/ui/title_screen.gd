class_name ScanmonTitleScreen
extends Control
# ui-system: unified
## Title screen over the live 3D world.
##
## The world behind stays the star: the chrome is two ink plates in one left column and nothing
## else. The brand plate holds the city overline, the SCANMON wordmark, the tagline and the live
## stats line. The action plate holds one primary action (ENTER WORLD) and four secondary actions
## from the same DSButton family. No scrim, no gradient, no full-screen box.
##
## Public API kept for MainController and the suites: the five action signals,
## `set_stats_subtitle`, `get_stats_subtitle`, `dismiss_animated`, `present_animated`,
## `is_dismissing`, `get_action_buttons`, `get_customize_scout_button`, `_layout_editorial_column`,
## `_on_viewport_size_changed`.

const DS = preload("res://ui/design_system.gd")

signal play_world_requested
signal scan_object_requested
signal join_room_requested
signal open_studio_requested
signal customize_scout_requested

const DISMISS_DURATION_S: float = 0.35
const COLUMN_W: float = 360.0
const EMBLEM_PX: float = 40.0


# =============================================================================
# Brand emblem: a square ink tile with one signal square, from the plate family.
# =============================================================================
class ScanmonApertureEmblem extends Control:
	func _ready() -> void:
		custom_minimum_size = Vector2(EMBLEM_PX, EMBLEM_PX)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		DS.draw_plate(self, r, DS.PLATE_HI, DS.HAIRLINE_HI)
		DS.draw_pip(self, r.get_center(), roundf(size.x * 0.3), DS.SIGNAL)


# =============================================================================
# State
# =============================================================================
var _is_dismissing: bool = false
var _dismiss_tween: Tween = null
var _species_count: int = 11
var _cities_count: int = 3
var _defeated_trainers: int = 0

var _editorial_column: VBoxContainer = null
var _brand_plate: PanelContainer = null
var _actions_plate: PanelContainer = null
var _eyebrow_lbl: Label = null
var _emblem: ScanmonApertureEmblem = null
var _wordmark_rtl: RichTextLabel = null
var _stats_badge_lbl: Label = null
var _tagline_lbl: Label = null

var _btn_play_world: DS.DSButton = null
var _btn_scan_object: DS.DSButton = null
var _btn_join_room: DS.DSButton = null
var _btn_open_studio: DS.DSButton = null
var _btn_customize_scout: DS.DSButton = null


func _ready() -> void:
	name = "ScanmonTitleScreen"
	DS.ensure_fonts()
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	_build_ui()
	set_stats_subtitle(_species_count, _cities_count, _defeated_trainers)
	if not resized.is_connected(_layout_editorial_column):
		resized.connect(_layout_editorial_column)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)
	_on_viewport_size_changed()


func _exit_tree() -> void:
	if _dismiss_tween != null and _dismiss_tween.is_valid():
		_dismiss_tween.kill()
	_dismiss_tween = null
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.disconnect(_on_viewport_size_changed)


func _unhandled_key_input(event: InputEvent) -> void:
	## ENTER starts the primary action, as its keycap says.
	if not is_visible_in_tree() or _is_dismissing:
		return
	var ke := event as InputEventKey
	if ke != null and ke.pressed and not ke.echo and (ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER):
		play_world_requested.emit()
		get_viewport().set_input_as_handled()


func _on_viewport_size_changed() -> void:
	var vp := get_viewport()
	if vp != null:
		var vp_sz := vp.get_visible_rect().size
		if vp_sz.x > 10.0 and vp_sz.y > 10.0:
			position = Vector2.ZERO
			size = vp_sz
	_layout_editorial_column()


# =============================================================================
# Build
# =============================================================================
func _build_ui() -> void:
	_editorial_column = DS.make_col(DS.SPACE_LG)
	_editorial_column.name = "EditorialColumn"
	_editorial_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_editorial_column)

	# 1. Brand plate: overline, wordmark, tagline, stats
	_brand_plate = DS.make_plate(DS.PANEL, DS.SPACE_XL, DS.SPACE_LG)
	_brand_plate.name = "BrandPlate"
	_brand_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editorial_column.add_child(_brand_plate)

	var brand_col := DS.make_col(DS.SPACE_SM)
	brand_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_brand_plate.add_child(brand_col)

	_eyebrow_lbl = DS.make_label("NEW YORK · TOKYO · LONDON · SEOUL", DS.Type.CAPTION, DS.INK_3)
	_eyebrow_lbl.name = "EyebrowTicker"
	brand_col.add_child(_eyebrow_lbl)

	var wordmark_row := DS.make_row(DS.SPACE_MD)
	wordmark_row.name = "WordmarkRow"
	wordmark_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand_col.add_child(wordmark_row)

	_emblem = ScanmonApertureEmblem.new()
	_emblem.name = "ApertureEmblem"
	wordmark_row.add_child(_emblem)

	_wordmark_rtl = RichTextLabel.new()
	_wordmark_rtl.name = "ScanmonWordmark"
	_wordmark_rtl.bbcode_enabled = true
	_wordmark_rtl.fit_content = true
	_wordmark_rtl.scroll_active = false
	_wordmark_rtl.autowrap_mode = TextServer.AUTOWRAP_OFF
	_wordmark_rtl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_wordmark_rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wordmark_rtl.add_theme_font_override("normal_font", DS.type_font(DS.Type.DISPLAY))
	_wordmark_rtl.add_theme_font_size_override("normal_font_size", DS.type_size(DS.Type.DISPLAY))
	_wordmark_rtl.text = "[color=#%s]SCAN[/color][color=#%s]MON[/color]" % [DS.INK.to_html(false), DS.INK_2.to_html(false)]
	_wordmark_rtl.custom_minimum_size = Vector2(ceilf(DS.text_size("SCANMON", DS.Type.DISPLAY).x) + float(DS.SPACE_SM), 0.0)
	wordmark_row.add_child(_wordmark_rtl)

	_tagline_lbl = DS.make_label(
		"Snap any real object. Hatch living creatures shaped by real materials.",
		DS.Type.BODY,
		DS.INK_2
	)
	_tagline_lbl.name = "EditorialTagline"
	_tagline_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tagline_lbl.custom_minimum_size = Vector2(COLUMN_W - float(DS.SPACE_XL) * 2.0, 0.0)
	brand_col.add_child(_tagline_lbl)

	brand_col.add_child(DS.make_hairline(true))

	_stats_badge_lbl = DS.make_label("11 SPECIES  ·  3 GLOBAL CITIES  ·  SHARED ROOMS", DS.Type.CAPTION, DS.INK_2)
	_stats_badge_lbl.name = "StatsSubtitleLabel"
	brand_col.add_child(_stats_badge_lbl)

	# 2. Open space between the plates: the world shows through
	var spacer := Control.new()
	spacer.name = "EditorialSpacer"
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.custom_minimum_size = Vector2(0.0, float(DS.SPACE_LG))
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editorial_column.add_child(spacer)

	# 3. Action plate: one primary, four secondary, one button family
	_actions_plate = DS.make_plate(DS.PANEL, DS.SPACE_LG, DS.SPACE_LG)
	_actions_plate.name = "ActionPlate"
	_actions_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editorial_column.add_child(_actions_plate)

	var action_stack := DS.make_col(DS.SPACE_SM)
	action_stack.name = "TitleActionStack"
	action_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions_plate.add_child(action_stack)

	_btn_play_world = _make_action("Enter world", DS.DSButton.Kind.PRIMARY, "ENTER", float(DS.BTN_H_LG), "EnterWorldPill")
	_btn_play_world.pressed.connect(func():
		if not _is_dismissing:
			play_world_requested.emit()
	)
	action_stack.add_child(_btn_play_world)

	_btn_scan_object = _make_action("Scan real object", DS.DSButton.Kind.SECONDARY, "", float(DS.BTN_H), "ScanRealObjectPill")
	_btn_scan_object.pressed.connect(func():
		if not _is_dismissing:
			scan_object_requested.emit()
	)
	action_stack.add_child(_btn_scan_object)

	_btn_join_room = _make_action("Social and fireteam", DS.DSButton.Kind.SECONDARY, "", float(DS.BTN_H), "JoinSharedRoomPill")
	_btn_join_room.pressed.connect(func():
		if not _is_dismissing:
			join_room_requested.emit()
	)
	action_stack.add_child(_btn_join_room)

	_btn_open_studio = _make_action("Studio and species atlas", DS.DSButton.Kind.SECONDARY, "", float(DS.BTN_H), "StudioFieldGuidePill")
	_btn_open_studio.pressed.connect(func():
		if not _is_dismissing:
			open_studio_requested.emit()
	)
	action_stack.add_child(_btn_open_studio)

	_btn_customize_scout = _make_action("Customize trainer", DS.DSButton.Kind.SECONDARY, "", float(DS.BTN_H), "CustomizeScoutBadge")
	_btn_customize_scout.pressed.connect(func():
		if not _is_dismissing:
			customize_scout_requested.emit()
	)
	action_stack.add_child(_btn_customize_scout)


func _make_action(caption: String, kind: int, hotkey: String, height_px: float, node_name: String) -> DS.DSButton:
	var b := DS.make_button(caption, kind, DS.SIGNAL, hotkey, height_px, true, false)
	b.name = node_name
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b


# =============================================================================
# Public API
# =============================================================================
func set_stats_subtitle(species_count: int, cities_count: int, defeated_trainers: int) -> void:
	_species_count = maxi(0, species_count)
	_cities_count = maxi(1, cities_count)
	_defeated_trainers = maxi(0, defeated_trainers)
	if _stats_badge_lbl == null:
		return
	if _defeated_trainers > 0:
		var t_noun := "TRAINER" if _defeated_trainers == 1 else "TRAINERS"
		_stats_badge_lbl.text = "%d SPECIES  ·  %d GLOBAL CITIES  ·  %d %s DEFEATED" % [
			_species_count,
			_cities_count,
			_defeated_trainers,
			t_noun,
		]
	else:
		_stats_badge_lbl.text = "%d SPECIES  ·  %d GLOBAL CITIES  ·  SHARED ROOMS" % [
			_species_count,
			_cities_count,
		]


func get_stats_subtitle() -> String:
	return _stats_badge_lbl.text if _stats_badge_lbl != null else ""


func dismiss_animated(on_done: Callable = Callable()) -> void:
	if _is_dismissing:
		return
	_is_dismissing = true
	_set_buttons_disabled(true)

	if _dismiss_tween != null and _dismiss_tween.is_valid():
		_dismiss_tween.kill()
		_dismiss_tween = null

	if not is_inside_tree():
		visible = false
		_restore_modulate()
		_is_dismissing = false
		_set_buttons_disabled(false)
		if on_done.is_valid():
			on_done.call()
		return

	var base_col_x: float = _editorial_column.position.x if _editorial_column != null else 0.0
	_dismiss_tween = create_tween()
	_dismiss_tween.set_parallel(true)
	_dismiss_tween.set_trans(Tween.TRANS_CUBIC)
	_dismiss_tween.set_ease(Tween.EASE_IN)
	_dismiss_tween.tween_property(self, "modulate:a", 0.0, DISMISS_DURATION_S)
	if _editorial_column != null:
		_dismiss_tween.tween_property(_editorial_column, "position:x", base_col_x - float(DS.SPACE_SM), DISMISS_DURATION_S)
	_dismiss_tween.chain().tween_callback(func():
		visible = false
		_restore_modulate()
		if _editorial_column != null:
			_editorial_column.position.x = base_col_x
		_is_dismissing = false
		_set_buttons_disabled(false)
		_dismiss_tween = null
		if on_done.is_valid():
			on_done.call()
	)


func present_animated() -> void:
	if _dismiss_tween != null and _dismiss_tween.is_valid():
		_dismiss_tween.kill()
		_dismiss_tween = null
	_is_dismissing = false
	_set_buttons_disabled(false)
	visible = true
	_layout_editorial_column()
	if not is_inside_tree():
		_restore_modulate()
		return
	modulate.a = 0.0
	_dismiss_tween = create_tween()
	_dismiss_tween.set_trans(Tween.TRANS_CUBIC)
	_dismiss_tween.set_ease(Tween.EASE_OUT)
	_dismiss_tween.tween_property(self, "modulate:a", 1.0, DS.T_SLOW)


func is_dismissing() -> bool:
	return _is_dismissing


func get_action_buttons() -> Dictionary:
	return {
		"enter_world": _btn_play_world,
		"scan_object": _btn_scan_object,
		"join_room": _btn_join_room,
		"open_studio": _btn_open_studio,
	}


func get_customize_scout_button() -> Control:
	return _btn_customize_scout


func get_chrome_plates() -> Array[Control]:
	return [_brand_plate, _actions_plate]


# =============================================================================
# Layout
# =============================================================================
func _restore_modulate() -> void:
	modulate.r = 1.0
	modulate.g = 1.0
	modulate.b = 1.0
	modulate.a = 1.0


func _set_buttons_disabled(is_dis: bool) -> void:
	for btn in [_btn_play_world, _btn_scan_object, _btn_join_room, _btn_open_studio, _btn_customize_scout]:
		if btn != null:
			(btn as DS.DSButton).set_disabled(is_dis)


func _compute_safe_insets(vp_size: Vector2) -> Dictionary:
	var left: float = 0.0
	var right: float = 0.0
	var top: float = 0.0
	var bottom: float = 0.0
	if OS.has_feature("ios") or OS.has_feature("android") or OS.has_feature("mobile"):
		var win_size := Vector2(DisplayServer.window_get_size())
		var safe_rect := DisplayServer.get_display_safe_area()
		if win_size.x > 10.0 and win_size.y > 10.0 and safe_rect.size.x > 10 and safe_rect.size.y > 10:
			var sx: float = vp_size.x / win_size.x
			var sy: float = vp_size.y / win_size.y
			left = clampf(float(safe_rect.position.x) * sx, 0.0, 52.0)
			top = clampf(float(safe_rect.position.y) * sy, 0.0, 36.0)
			right = clampf((win_size.x - float(safe_rect.end.x)) * sx, 0.0, 52.0)
			bottom = clampf((win_size.y - float(safe_rect.end.y)) * sy, 0.0, 28.0)
	return {"left": left, "right": right, "top": top, "bottom": bottom}


func _layout_editorial_column() -> void:
	if _editorial_column == null:
		return
	var vp_sz := size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		var vp := get_viewport()
		if vp != null:
			vp_sz = vp.get_visible_rect().size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		vp_sz = Vector2(1280.0, 720.0)

	var safe := _compute_safe_insets(vp_sz)
	var compact_h: bool = vp_sz.y < 620.0
	var edge: float = float(DS.SPACE_XL) if compact_h else float(DS.SPACE_XXXL)
	var pad_l: float = maxf(DS.compute_safe_margin_x(vp_sz.x, edge), edge + float(safe["left"]))
	var pad_t: float = edge + float(safe["top"])
	var pad_b: float = edge + float(safe["bottom"])
	_editorial_column.add_theme_constant_override("separation", DS.SPACE_SM if compact_h else DS.SPACE_LG)

	var col_w: float = minf(COLUMN_W, vp_sz.x - pad_l * 2.0)
	_editorial_column.position = Vector2(pad_l, pad_t)
	_editorial_column.size = Vector2(col_w, maxf(320.0, vp_sz.y - pad_t - pad_b))
	if _tagline_lbl != null:
		_tagline_lbl.custom_minimum_size = Vector2(col_w - float(DS.SPACE_XL) * 2.0, 0.0)
