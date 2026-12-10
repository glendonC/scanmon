class_name ScanmonTitleScreen
extends Control
## Museum-Grade Live 3D Animated Title Overlay (QOVES / Leica Optical Editorial).
##
## Floats gracefully OVER the live orbiting 3D Manhattan / Studio scene (never an opaque splash):
##   - Smooth GPU-interpolated editorial vignette scrim on left + bottom leaving center-right
##     sunlit skyline & living Scanmon creature unobstructed.
##   - Animated Leica optical crosshair aperture ring, counter-rotating terracotta/cobalt focus
##     arcs, and rotating 5° compass degree ticks drawn directly in `_draw()`.
##   - Crisp QOVES/Leica typography:
##       * Eyebrow mono ticker: `NEW YORK  ·  TOKYO  ·  LONDON  ·  OPTICAL CREATURE COMPILER`
##       * Two-tone `SCANMON` wordmark (`Geist Light 58pt`) + terracotta/cobalt aperture emblem
##       * Live counter badge (`11 SPECIES · 3 GLOBAL CITIES · SHARED ROOMS`, updatable via
##         `set_stats_subtitle(species_count, cities_count, defeated_trainers)`)
##       * Editorial tagline + 4 touch-friendly 44pt tactile action pills on bottom-left
##   - Smooth 0.35s fade-out `dismiss_animated(on_done: Callable)` with zero orphan leaks.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")

signal play_world_requested
signal scan_object_requested
signal join_room_requested
signal open_studio_requested
signal customize_scout_requested

const COLOR_TERRACOTTA: Color = Color("#FF5630")
const COLOR_TERRACOTTA_DEEP: Color = Color("#E04422")
const COLOR_COBALT: Color = Color("#3B82F6")
const COLOR_EMERALD: Color = Color("#34D399")
const DISMISS_DURATION_S: float = 0.35


# =============================================================================
# Inner Control 1: Bespoke Scanmon v3 Leica Aperture Emblem
# =============================================================================
class ScanmonApertureEmblem extends Control:
	var phase: float = 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(50.0, 50.0)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(false)

	func _draw() -> void:
		var c := size * 0.5
		var half: float = minf(size.x, size.y) * 0.42
		var frame := Rect2(c - Vector2(half, half), Vector2(half * 2.0, half * 2.0))
		# Clean v6 Swiss-Architectural brand emblem: sharp 2px obsidian square + Signal Vermilion diamond core
		DS.draw_plate(self, frame, DS.BG_ELEVATED, DS.INK_PRIMARY, DS.RADIUS_SHARP, 1.6)
		DS.draw_diamond(self, c, half * 0.42, DS.SIGNAL, Color.WHITE, 1.0)


# =============================================================================
# Inner Control 2: Editorial 44pt Tactile Action Pill (Touch + Mouse + Keyboard)
# =============================================================================
class TitleActionPill extends Control:
	signal pressed

	enum PillKind {
		PRIMARY_TERRACOTTA,
		DARK_GLASS,
		DARK_GLASS_EMERALD,
		SUBTLE_GHOST,
	}

	var caption: String = "ENTER WORLD"
	var glyph_kind: String = "diamond"
	var kind: PillKind = PillKind.PRIMARY_TERRACOTTA
	var accent_color: Color = COLOR_TERRACOTTA_DEEP
	var disabled: bool = false

	var _touch_index: int = -1
	var _hovered: bool = false
	var _pressed_down: bool = false
	var _hover_t: float = 0.0
	var _press_t: float = 0.0
	var _tween: Tween = null

	func configure_pill(p_caption: String, p_glyph: String, p_kind: PillKind, p_accent: Color) -> void:
		caption = p_caption.to_upper()
		glyph_kind = p_glyph
		kind = p_kind
		accent_color = p_accent
		custom_minimum_size = Vector2(292.0, 44.0)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		focus_mode = Control.FOCUS_ALL
		queue_redraw()

	func _ready() -> void:
		mouse_entered.connect(_on_mouse_entered)
		mouse_exited.connect(_on_mouse_exited)

	func _exit_tree() -> void:
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_tween = null

	func _on_mouse_entered() -> void:
		if disabled:
			return
		_hovered = true
		_animate(1.0, 0.0)

	func _on_mouse_exited() -> void:
		_hovered = false
		if _touch_index == -1:
			_pressed_down = false
		_animate(0.0, 0.0)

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
		if disabled or not is_visible_in_tree():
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

	func _animate(target_hover: float, target_press: float) -> void:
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
		_tween.tween_method(func(v: float):
			_hover_t = v
			queue_redraw()
		, _hover_t, target_hover, 0.18)
		_tween.tween_method(func(v: float):
			_press_t = v
			queue_redraw()
		, _press_t, target_press, 0.10)

	func _draw() -> void:
		if size.x < 40.0 or size.y < 16.0:
			return
		var inset: float = _press_t * 1.0
		var r := Rect2(Vector2(inset, inset), size - Vector2(inset * 2.0, inset * 2.0))
		var cy: float = r.position.y + r.size.y * 0.5

		# Unified v6 Director Swiss-Architectural button hierarchy: Warm Ivory Hero CTA + Obsidian secondary plates
		var is_hero: bool = (kind == PillKind.PRIMARY_TERRACOTTA)
		var bg: Color
		var border: Color
		var fg: Color
		var arrow_fg: Color

		if is_hero:
			bg = DS.INK_PRIMARY.lerp(Color.WHITE, 0.65 * _hover_t)
			border = DS.INK_PRIMARY
			fg = DS.BG_CANVAS
			arrow_fg = DS.BG_CANVAS
		else:
			bg = DS.BG_GLASS.lerp(DS.SURFACE_HI, _hover_t)
			border = DS.HAIRLINE.lerp(DS.HAIRLINE_HI, _hover_t)
			fg = DS.INK_PRIMARY
			arrow_fg = DS.INK_MUTED.lerp(DS.INK_PRIMARY, _hover_t)

		DS.draw_plate(self, r, bg, border, DS.RADIUS_SHARP, 1.0)

		var font := UIKit.font_medium()
		var fsize: int = 12
		var base_y: float = cy + (font.get_ascent(fsize) - font.get_descent(fsize)) * 0.5 - 0.5
		var text_x: float = r.position.x + 18.0 + _hover_t * 2.5
		if is_hero:
			DS.draw_diamond(self, Vector2(text_x + 3.0, cy), 4.0, DS.SIGNAL)
			text_x += 15.0
		draw_string(font, Vector2(text_x, base_y), caption, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 56.0, fsize, fg)

		# Quiet right chevron
		var ax: float = r.position.x + r.size.x - 18.0 + _hover_t * 2.5
		draw_line(Vector2(ax - 4.0, cy - 4.0), Vector2(ax, cy), arrow_fg, 1.4, true)
		draw_line(Vector2(ax - 4.0, cy + 4.0), Vector2(ax, cy), arrow_fg, 1.4, true)


# =============================================================================
# Inner Control 3: Compact Leica Mitered CUSTOMIZE SCOUT Action Badge
# =============================================================================
class CustomizeScoutBadge extends Control:
	signal pressed

	var disabled: bool = false
	var _touch_index: int = -1
	var _hovered: bool = false
	var _pressed_down: bool = false

	func _ready() -> void:
		custom_minimum_size = Vector2(154.0, 26.0)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func():
			if not disabled:
				_hovered = true
				queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			if _touch_index == -1:
				_pressed_down = false
			queue_redraw()
		)

	func _input(event: InputEvent) -> void:
		if disabled or not is_visible_in_tree():
			return
		if event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed:
				if _touch_index == -1 and get_global_rect().has_point(st.position):
					_touch_index = st.index
					_pressed_down = true
					queue_redraw()
					var vp := get_viewport()
					if vp != null:
						vp.set_input_as_handled()
			elif st.index == _touch_index:
				var fire := get_global_rect().grow(6.0).has_point(st.position)
				_touch_index = -1
				_pressed_down = false
				queue_redraw()
				if fire:
					pressed.emit()
				var vp := get_viewport()
				if vp != null:
					vp.set_input_as_handled()

	func _gui_input(event: InputEvent) -> void:
		if disabled or not is_visible_in_tree():
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.device == InputEvent.DEVICE_ID_EMULATION:
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_pressed_down = true
					queue_redraw()
					accept_event()
				else:
					var fire := _pressed_down and Rect2(Vector2.ZERO, size).has_point(mb.position)
					_pressed_down = false
					queue_redraw()
					if fire:
						pressed.emit()
					accept_event()

	func _draw() -> void:
		if size.x < 60.0 or size.y < 16.0:
			return
		var inset: float = 0.8 if _pressed_down else 0.0
		var r := Rect2(Vector2(inset, inset), size - Vector2(inset * 2.0, inset * 2.0))
		var fill := DS.INK_PRIMARY if _hovered else DS.BG_GLASS
		var rim := DS.INK_PRIMARY if _hovered else DS.HAIRLINE
		var fg := DS.BG_CANVAS if _hovered else DS.INK_PRIMARY
		DS.draw_plate(self, r, fill, rim, DS.RADIUS_SHARP, 1.0)

		var cy: float = r.position.y + r.size.y * 0.5
		var ic := Vector2(r.position.x + 15.0, cy)
		UIKit.draw_optical_utility_icon(self, "scout", ic, 5.6, fg)

		var med := UIKit.font_medium()
		var by: float = cy + (med.get_ascent(10) - med.get_descent(10)) * 0.5 - 0.5
		draw_string(med, Vector2(ic.x + 11.0, by), "Customize Trainer", HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 28.0, 10, fg)


# =============================================================================
# ScanmonTitleScreen State & Lifecycle
# =============================================================================
var _anim_clock: float = 0.0
var _is_dismissing: bool = false
var _dismiss_tween: Tween = null
var _species_count: int = 11
var _cities_count: int = 3
var _defeated_trainers: int = 0

var _editorial_column: VBoxContainer = null
var _eyebrow_lbl: Label = null
var _emblem: ScanmonApertureEmblem = null
var _wordmark_rtl: RichTextLabel = null
var _stats_badge_lbl: Label = null
var _tagline_lbl: Label = null

var _btn_play_world: TitleActionPill = null
var _btn_scan_object: TitleActionPill = null
var _btn_join_room: TitleActionPill = null
var _btn_open_studio: TitleActionPill = null
var _btn_customize_scout: CustomizeScoutBadge = null


func _ready() -> void:
	name = "ScanmonTitleScreen"
	UIKit.ensure_fonts()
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


func _on_viewport_size_changed() -> void:
	var vp := get_viewport()
	if vp != null:
		var vp_sz := vp.get_visible_rect().size
		if vp_sz.x > 10.0 and vp_sz.y > 10.0:
			position = Vector2.ZERO
			size = vp_sz
	_layout_editorial_column()
	queue_redraw()


func _build_ui() -> void:
	_editorial_column = VBoxContainer.new()
	_editorial_column.name = "EditorialColumn"
	_editorial_column.add_theme_constant_override("separation", 12)
	_editorial_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_editorial_column)

	# 1. Top Eyebrow Mono Ticker (zero dev jargon)
	_eyebrow_lbl = UIKit.make_mono_label(
		"NEW YORK  ·  TOKYO  ·  LONDON  ·  SEOUL",
		10,
		Color(0.98, 0.97, 0.96, 0.88),
		true
	)
	_eyebrow_lbl.name = "EyebrowTicker"
	_eyebrow_lbl.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.78))
	_eyebrow_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_eyebrow_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editorial_column.add_child(_eyebrow_lbl)

	# Subtle editorial hairline rule under eyebrow
	var rule := ColorRect.new()
	rule.name = "EyebrowRule"
	rule.color = Color(1.0, 1.0, 1.0, 0.16)
	rule.custom_minimum_size = Vector2(292.0, 1.0)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editorial_column.add_child(rule)

	# 2. Bold Clean Two-Tone Wordmark (`SCANMON`, Geist Light 58pt) + Leica Aperture Emblem
	var wordmark_row := HBoxContainer.new()
	wordmark_row.name = "WordmarkRow"
	wordmark_row.add_theme_constant_override("separation", 14)
	wordmark_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editorial_column.add_child(wordmark_row)

	_emblem = ScanmonApertureEmblem.new()
	_emblem.name = "ApertureEmblem"
	wordmark_row.add_child(_emblem)

	_wordmark_rtl = RichTextLabel.new()
	_wordmark_rtl.name = "ScanmonWordmark"
	_wordmark_rtl.bbcode_enabled = true
	_wordmark_rtl.fit_content = true
	_wordmark_rtl.scroll_active = false
	_wordmark_rtl.autowrap_mode = TextServer.AUTOWRAP_OFF
	_wordmark_rtl.custom_minimum_size = Vector2(320.0, 66.0)
	_wordmark_rtl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_wordmark_rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wordmark_rtl.add_theme_font_override("normal_font", UIKit.font_display_light())
	_wordmark_rtl.add_theme_font_size_override("normal_font_size", 58)
	_wordmark_rtl.text = "[color=#FAF8F5]SCAN[/color][color=#B8C4D4]MON[/color]"
	wordmark_row.add_child(_wordmark_rtl)

	# 3. Live Species Counter Strip + 1-Click CUSTOMIZE SCOUT Hardware Trigger
	var badge_strip := HBoxContainer.new()
	badge_strip.name = "BadgeAndScoutRow"
	badge_strip.add_theme_constant_override("separation", 8)
	badge_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editorial_column.add_child(badge_strip)

	var badge_panel := PanelContainer.new()
	badge_panel.name = "StatsCounterBadge"
	badge_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	badge_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_panel.add_theme_stylebox_override(
		"panel",
		UIKit.make_v4_panel(UIKit.V4_GLASS, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_SM, 10, 4)
	)
	badge_strip.add_child(badge_panel)

	var badge_row := HBoxContainer.new()
	badge_row.add_theme_constant_override("separation", 8)
	badge_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_panel.add_child(badge_row)

	_stats_badge_lbl = UIKit.make_mono_label("11 SPECIES  ·  3 GLOBAL CITIES  ·  SHARED ROOMS", 10, UIKit.V4_INK_PRIMARY, true)
	_stats_badge_lbl.name = "StatsSubtitleLabel"
	_stats_badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_row.add_child(_stats_badge_lbl)

	_btn_customize_scout = CustomizeScoutBadge.new()
	_btn_customize_scout.name = "CustomizeScoutBadge"
	_btn_customize_scout.pressed.connect(func():
		if not _is_dismissing:
			customize_scout_requested.emit()
	)
	badge_strip.add_child(_btn_customize_scout)

	# 4. Crisp Player-Facing Tagline (zero technical jargon)
	_tagline_lbl = UIKit.make_body_label(
		"Snap any real object. Hatch living creatures shaped by real materials.",
		14,
		Color(0.96, 0.95, 0.93, 0.86),
		"light"
	)
	_tagline_lbl.name = "EditorialTagline"
	_tagline_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tagline_lbl.custom_minimum_size = Vector2(416.0, 0.0)
	_tagline_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editorial_column.add_child(_tagline_lbl)

	# Flexible spacer pushes the 4 tactile action pills gracefully into bottom-left editorial zone
	var spacer := Control.new()
	spacer.name = "EditorialSpacer"
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.custom_minimum_size = Vector2(0.0, 14.0)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editorial_column.add_child(spacer)

	# 5. 4 Clean Tactile Action Pills (Vertical Editorial Stack on Bottom-Left)
	var action_stack := VBoxContainer.new()
	action_stack.name = "TitleActionStack"
	action_stack.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	action_stack.add_theme_constant_override("separation", 9)
	action_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editorial_column.add_child(action_stack)

	_btn_play_world = TitleActionPill.new()
	_btn_play_world.name = "EnterWorldPill"
	_btn_play_world.configure_pill("ENTER WORLD", "diamond", TitleActionPill.PillKind.PRIMARY_TERRACOTTA, COLOR_TERRACOTTA_DEEP)
	_btn_play_world.pressed.connect(func():
		if not _is_dismissing:
			play_world_requested.emit()
	)
	action_stack.add_child(_btn_play_world)

	_btn_scan_object = TitleActionPill.new()
	_btn_scan_object.name = "ScanRealObjectPill"
	_btn_scan_object.configure_pill("SCAN REAL OBJECT", "circle", TitleActionPill.PillKind.DARK_GLASS, COLOR_COBALT)
	_btn_scan_object.pressed.connect(func():
		if not _is_dismissing:
			scan_object_requested.emit()
	)
	action_stack.add_child(_btn_scan_object)

	_btn_join_room = TitleActionPill.new()
	_btn_join_room.name = "JoinSharedRoomPill"
	_btn_join_room.configure_pill("SOCIAL & FIRETEAM", "hex", TitleActionPill.PillKind.DARK_GLASS_EMERALD, DS.MODE_QUEST)
	_btn_join_room.pressed.connect(func():
		if not _is_dismissing:
			join_room_requested.emit()
	)
	action_stack.add_child(_btn_join_room)

	_btn_open_studio = TitleActionPill.new()
	_btn_open_studio.name = "StudioFieldGuidePill"
	_btn_open_studio.configure_pill("STUDIO & SPECIES ATLAS", "triangle", TitleActionPill.PillKind.SUBTLE_GHOST, DS.MODE_CITY)
	_btn_open_studio.pressed.connect(func():
		if not _is_dismissing:
			open_studio_requested.emit()
	)
	action_stack.add_child(_btn_open_studio)


# =============================================================================
# Public API (Wired cleanly by MainController & verified headlessly)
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
		modulate = Color.WHITE
		_is_dismissing = false
		_set_buttons_disabled(false)
		if on_done.is_valid():
			on_done.call()
		return

	var base_col_x: float = _editorial_column.position.x if _editorial_column != null else 0.0
	_dismiss_tween = create_tween()
	_dismiss_tween.set_parallel(true)
	_dismiss_tween.set_trans(Tween.TRANS_CUBIC)
	_dismiss_tween.set_ease(Tween.EASE_OUT)
	_dismiss_tween.tween_property(self, "modulate:a", 0.0, DISMISS_DURATION_S)
	if _editorial_column != null:
		_dismiss_tween.tween_property(_editorial_column, "position:x", base_col_x - 18.0, DISMISS_DURATION_S)
	_dismiss_tween.chain().tween_callback(func():
		visible = false
		modulate = Color.WHITE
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
		modulate = Color.WHITE
		return
	modulate = Color(1.0, 1.0, 1.0, 0.0)
	_dismiss_tween = create_tween()
	_dismiss_tween.set_trans(Tween.TRANS_CUBIC)
	_dismiss_tween.set_ease(Tween.EASE_OUT)
	_dismiss_tween.tween_property(self, "modulate:a", 1.0, 0.30)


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


# =============================================================================
# Internal Layout & Live Animated Leica Optical Scrim / Crosshair Rendering
# =============================================================================

func _set_buttons_disabled(is_dis: bool) -> void:
	for btn in [_btn_play_world, _btn_scan_object, _btn_join_room, _btn_open_studio, _btn_customize_scout]:
		if btn != null:
			btn.disabled = is_dis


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
	var uw_inset: float = DS.compute_safe_margin_x(vp_sz.x, 44.0)
	var pad_l: float = maxf(uw_inset, 32.0 + float(safe["left"]))
	var pad_t: float = maxf(30.0, 22.0 + float(safe["top"]))
	var pad_b: float = maxf(30.0, 22.0 + float(safe["bottom"]))
	var compact_h: bool = vp_sz.y < 620.0
	if compact_h:
		pad_t = maxf(22.0, 16.0 + float(safe["top"]))
		pad_b = maxf(22.0, 16.0 + float(safe["bottom"]))
		_editorial_column.add_theme_constant_override("separation", 8)
	else:
		_editorial_column.add_theme_constant_override("separation", 12)

	var col_w: float = minf(448.0, vp_sz.x * 0.48)
	_editorial_column.position = Vector2(pad_l, pad_t)
	_editorial_column.size = Vector2(col_w, maxf(360.0, vp_sz.y - pad_t - pad_b))
	if _tagline_lbl != null:
		_tagline_lbl.custom_minimum_size = Vector2(minf(416.0, col_w - 8.0), 0.0)


# Static editorial vignette scrim - no per-frame queue_redraw() needed!


func _draw() -> void:
	if size.x < 80.0 or size.y < 80.0:
		return
	var w: float = size.x
	var h: float = size.y
	var safe := _compute_safe_insets(size)

	# -------------------------------------------------------------------------
	# 1. Subtle Editorial Left + Bottom Vignette Scrim (Center-Right 3D Shines!)
	# -------------------------------------------------------------------------
	var scrim_col := Color(0.028, 0.042, 0.068, 1.0)
	var x_mid: float = w * 0.34
	var x_end: float = w * 0.62

	# Smooth two-stage horizontal editorial scrim (0.78 -> 0.44 -> 0.0)
	draw_polygon(
		PackedVector2Array([Vector2(0.0, 0.0), Vector2(x_mid, 0.0), Vector2(x_mid, h), Vector2(0.0, h)]),
		PackedColorArray([
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.78),
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.42),
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.46),
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.82),
		])
	)
	draw_polygon(
		PackedVector2Array([Vector2(x_mid, 0.0), Vector2(x_end, 0.0), Vector2(x_end, h), Vector2(x_mid, h)]),
		PackedColorArray([
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.42),
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.0),
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.0),
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.46),
		])
	)

	# Soft bottom vignette for crisp button legibility (zero spinning aperture reticles or GPS noise!)
	var y_bot0: float = h * 0.72
	draw_polygon(
		PackedVector2Array([Vector2(0.0, y_bot0), Vector2(w, y_bot0), Vector2(w, h), Vector2(0.0, h)]),
		PackedColorArray([
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.0),
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.0),
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.36),
			Color(scrim_col.r, scrim_col.g, scrim_col.b, 0.36),
		])
	)
