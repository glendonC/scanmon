class_name MobileTouchControls
extends Control
## iOS / Mobile Touch Controls Overlay (Zenless Zone Zero / Leica Optical Craft).
##
## Designed for effortless two-thumb play on physical iPhone 17 Pro (zero keyboard needed!)
## while keeping >90% of sunlit NYC / Tokyo / London unobstructed:
##   - Auto-visible on mobile/touch devices (`auto_show_on_mobile`), plus `set_force_visible()`
##     for desktop preview & Metal 4.0 verification captures.
##   - Left Floating Optical Virtual Thumbstick (`r = 64 px` aperture ring, 4 cardinal Leica ticks,
##     `r = 24 px` geometric diamond nub with smooth spring-back) tracking multi-touch `touch_index`
##     via `InputEventScreenTouch`/`InputEventScreenDrag` + mouse fallback in preview mode.
##   - Right Ergonomic Action Arc positioned cleanly ABOVE `ScanmonHUD`'s `CombatPillDock`
##     (ZERO overlap at both `1280x800` and iPhone 17 Pro landscape `1206x556`):
##       * STRIKE medallion (`r = 34 px`, terracotta/specimen accent)
##       * DODGE medallion (`r = 26 px`, optical cyan accent + cooldown ring)
##       * LOCK-ON medallion (`r = 22 px`, Leica reticle + active target glow)
##       * Context-sensitive glowing DUEL / INTERACT pill (hidden when label is empty)
##   - Compact Top-Center 1-Tap Global City Switcher (`NYC` | `TOKYO` | `LONDON`) & Leica `PHOTO`
##     Mode shutter strip cleanly docked below the HUD toast with zero HUD collisions.

const UIKit = preload("res://ui/ui_theme_kit.gd")

const CITY_NYC: String = "nyc_manhattan_lower"
const CITY_TOKYO: String = "tokyo_shibuya"
const CITY_LONDON: String = "london_soho"
const CITY_SEOUL: String = "seoul_hongdae"

signal move_vector_changed(vec: Vector2)
signal strike_pressed
signal dodge_pressed
signal lock_on_pressed
signal interact_pressed
signal city_warp_requested(city_id: String)
signal raid_boss_pressed
signal photo_mode_toggled(enabled: bool)
signal touch_mode_changed(enabled: bool)


# =============================================================================
# Inner Control 1: Left Floating Optical Virtual Thumbstick (Multi-Touch + Spring)
# =============================================================================
class OpticalThumbstick extends Control:
	signal move_vector_changed(vec: Vector2)

	const OUTER_RADIUS: float = 64.0
	const KNOB_RADIUS: float = 24.0
	const MAX_TRAVEL: float = 44.0
	const PAD_SIZE: float = 140.0

	var accent_color: Color = UIKit.SIGNAL_TERRACOTTA

	var _active_touch_index: int = -1
	var _mouse_dragging: bool = false
	var _target_offset: Vector2 = Vector2.ZERO
	var _visual_offset: Vector2 = Vector2.ZERO
	var _move_vector: Vector2 = Vector2.ZERO
	var _active_t: float = 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(PAD_SIZE, PAD_SIZE)
		size = Vector2(PAD_SIZE, PAD_SIZE)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func get_move_vector() -> Vector2:
		return _move_vector

	func is_dragging() -> bool:
		return _active_touch_index >= 0 or _mouse_dragging

	func reset_stick(emit_sig: bool = true) -> void:
		var had_input: bool = _move_vector.length_squared() > 0.0001
		_active_touch_index = -1
		_mouse_dragging = false
		_target_offset = Vector2.ZERO
		_move_vector = Vector2.ZERO
		if emit_sig and had_input:
			move_vector_changed.emit(Vector2.ZERO)
		queue_redraw()

	func _input(event: InputEvent) -> void:
		if not is_visible_in_tree():
			return
		if event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed:
				if _active_touch_index == -1 and _point_hits_activation(st.position):
					_active_touch_index = st.index
					_update_from_global_point(st.position)
					var vp := get_viewport()
					if vp != null:
						vp.set_input_as_handled()
			elif st.index == _active_touch_index:
				reset_stick(true)
				var vp := get_viewport()
				if vp != null:
					vp.set_input_as_handled()
		elif event is InputEventScreenDrag:
			var sd := event as InputEventScreenDrag
			if sd.index == _active_touch_index:
				_update_from_global_point(sd.position)
				var vp := get_viewport()
				if vp != null:
					vp.set_input_as_handled()
		elif _mouse_dragging and event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				reset_stick(true)
		elif _mouse_dragging and event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			_update_from_global_point(mm.position)

	func _gui_input(event: InputEvent) -> void:
		if not is_visible_in_tree():
			return
		# Desktop preview mouse fallback (skip synthetic touch-to-mouse emulation to avoid double handling)
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.device == InputEvent.DEVICE_ID_EMULATION:
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_mouse_dragging = true
					_update_from_local_point(mb.position)
					accept_event()
				elif _mouse_dragging:
					reset_stick(true)
					accept_event()
		elif event is InputEventMouseMotion and _mouse_dragging:
			var mm := event as InputEventMouseMotion
			if mm.device == InputEvent.DEVICE_ID_EMULATION:
				return
			_update_from_local_point(mm.position)
			accept_event()

	func _point_hits_activation(global_pt: Vector2) -> bool:
		var rect := get_global_rect()
		var center := rect.position + rect.size * 0.5
		return center.distance_to(global_pt) <= OUTER_RADIUS + 18.0

	func _update_from_global_point(global_pt: Vector2) -> void:
		var local_pt := global_pt - get_global_rect().position
		_update_from_local_point(local_pt)

	func _update_from_local_point(local_pt: Vector2) -> void:
		var center := size * 0.5
		var delta := local_pt - center
		var dist := delta.length()
		var clamped := delta.limit_length(MAX_TRAVEL)
		_target_offset = clamped
		var norm := clamped / MAX_TRAVEL
		# Tiny 8% inner deadzone for crisp optical zeroing
		if dist < MAX_TRAVEL * 0.08:
			norm = Vector2.ZERO
		norm = norm.limit_length(1.0)
		if norm.distance_squared_to(_move_vector) > 0.00002 or (norm == Vector2.ZERO and _move_vector != Vector2.ZERO):
			_move_vector = norm
			move_vector_changed.emit(_move_vector)
		queue_redraw()

	func _process(delta: float) -> void:
		var target_act: float = 1.0 if is_dragging() else 0.0
		var need_redraw: bool = false
		if absf(_active_t - target_act) > 0.005:
			_active_t = lerpf(_active_t, target_act, clampf(delta * 14.0, 0.0, 1.0))
			need_redraw = true
		var rate: float = 24.0 if is_dragging() else 15.0
		if _visual_offset.distance_squared_to(_target_offset) > 0.04:
			_visual_offset = _visual_offset.lerp(_target_offset, clampf(delta * rate, 0.0, 1.0))
			need_redraw = true
		elif _visual_offset != _target_offset:
			_visual_offset = _target_offset
			need_redraw = true
		if need_redraw:
			queue_redraw()

	func _draw() -> void:
		if size.x < 40.0 or size.y < 40.0:
			return
		var center := size * 0.5
		var knob_pos := center + _visual_offset
		var mag := clampf(_visual_offset.length() / MAX_TRAVEL, 0.0, 1.0)

		# 1. Translucent Frosted Obsidian Halo (1:1 parity with Screen 1 Genshin-inspired thumbstick!)
		var disc_bg := Color(0.05, 0.06, 0.08, 0.34 + 0.22 * _active_t)
		draw_circle(center, OUTER_RADIUS, disc_bg)

		# 2. Crisp 1px Warm Ivory aperture hairline ring (r = 64 px)
		var ring_col := Color(UIKit.V3_IVORY.r, UIKit.V3_IVORY.g, UIKit.V3_IVORY.b, 0.32 + 0.36 * _active_t)
		draw_arc(center, OUTER_RADIUS, 0.0, TAU, 64, ring_col, 1.2, true)

		# 3. 4 minimal cardinal hairlines (zero noisy double-ring clutter)
		var tick_col := Color(UIKit.V3_IVORY.r, UIKit.V3_IVORY.g, UIKit.V3_IVORY.b, 0.50 + 0.32 * _active_t)
		for i in range(4):
			var ang: float = float(i) * (PI * 0.5)
			var dir := Vector2(cos(ang), sin(ang))
			draw_line(center + dir * (OUTER_RADIUS - 7.0), center + dir * OUTER_RADIUS, tick_col, 1.15, true)

		# 4. Directional Ember arc when tilted
		if mag > 0.06:
			var aim_ang: float = atan2(_visual_offset.y, _visual_offset.x)
			var arc_col := UIKit.V3_EMBER.lightened(0.12)
			arc_col.a = 0.50 + 0.50 * mag
			draw_arc(center, OUTER_RADIUS, aim_ang - 0.50, aim_ang + 0.50, 20, arc_col, 2.4, true)
			draw_circle(center, 2.2, UIKit.V3_HAIRLINE_HI)

		# 5. Sleek luminous Warm Ivory spring-back thumb nub (r = 24 px, matches Screen 1!)
		var nub_r: float = KNOB_RADIUS - _active_t * 1.2
		draw_circle(knob_pos + Vector2(0.0, 3.0), nub_r, Color(0.01, 0.015, 0.025, 0.42))
		var nub_fill := Color(UIKit.V3_IVORY.r, UIKit.V3_IVORY.g, UIKit.V3_IVORY.b, 0.86 + 0.12 * _active_t)
		draw_circle(knob_pos, nub_r, nub_fill)
		draw_arc(knob_pos, nub_r, 0.0, TAU, 36, Color(1.0, 1.0, 1.0, 0.90), 1.2, true)
		draw_circle(knob_pos, 3.2, UIKit.V3_EMBER if _active_t > 0.25 else Color(0.06, 0.07, 0.10, 0.28))


# =============================================================================
# Inner Control 2: Tactile Circular Optical Action Medallion (STRIKE/DODGE/LOCK)
# =============================================================================
class OpticalActionMedallion extends Control:
	signal pressed

	var icon_kind: String = "strike"  # "strike" | "focus" | "dodge" | "lock_on"
	var label_text: String = "STRIKE"
	var radius: float = 34.0
	var accent_color: Color = UIKit.SIGNAL_TERRACOTTA
	var is_primary: bool = false
	var is_active_toggle: bool = false
	var cooldown_ratio: float = 0.0

	var _touch_index: int = -1
	var _hovered: bool = false
	var _pressed_down: bool = false
	var _press_t: float = 0.0
	var _ripple_t: float = 1.0

	func configure_medallion(
		p_icon_kind: String,
		p_label: String,
		p_radius: float,
		p_accent: Color,
		p_primary: bool = false
	) -> void:
		icon_kind = p_icon_kind
		label_text = p_label
		radius = p_radius
		accent_color = p_accent
		is_primary = p_primary
		var d: float = radius * 2.0
		custom_minimum_size = Vector2(d, d)
		size = Vector2(d, d)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		queue_redraw()

	func set_accent_color(col: Color) -> void:
		accent_color = col
		queue_redraw()

	func set_mode_appearance(p_icon_kind: String, p_label: String) -> void:
		icon_kind = p_icon_kind
		label_text = p_label.to_upper()
		queue_redraw()

	func set_active_toggle(active: bool) -> void:
		if is_active_toggle != active:
			is_active_toggle = active
			queue_redraw()

	func set_cooldown_ratio(r: float) -> void:
		var clamped := clampf(r, 0.0, 1.0)
		if absf(clamped - cooldown_ratio) > 0.005:
			cooldown_ratio = clamped
			queue_redraw()

	func _ready() -> void:
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			if _touch_index == -1:
				_pressed_down = false
			queue_redraw()
		)

	func _trigger_tap() -> void:
		_ripple_t = 0.0
		pressed.emit()
		queue_redraw()

	func _point_inside_circle(global_pt: Vector2) -> bool:
		var rect := get_global_rect()
		var center := rect.position + rect.size * 0.5
		return center.distance_to(global_pt) <= radius + 6.0

	func _input(event: InputEvent) -> void:
		if not is_visible_in_tree():
			return
		if event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed:
				if _touch_index == -1 and _point_inside_circle(st.position):
					_touch_index = st.index
					_pressed_down = true
					queue_redraw()
					var vp := get_viewport()
					if vp != null:
						vp.set_input_as_handled()
			elif st.index == _touch_index:
				var fire := _point_inside_circle(st.position)
				_touch_index = -1
				_pressed_down = false
				if fire:
					_trigger_tap()
				else:
					queue_redraw()
				var vp := get_viewport()
				if vp != null:
					vp.set_input_as_handled()

	func _gui_input(event: InputEvent) -> void:
		if not is_visible_in_tree():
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
					if fire:
						_trigger_tap()
					else:
						queue_redraw()
					accept_event()

	func _process(delta: float) -> void:
		var target_p: float = 1.0 if _pressed_down else 0.0
		var need_redraw: bool = false
		if absf(_press_t - target_p) > 0.005:
			_press_t = lerpf(_press_t, target_p, clampf(delta * 22.0, 0.0, 1.0))
			need_redraw = true
		if _ripple_t < 1.0:
			_ripple_t = minf(1.0, _ripple_t + delta * 3.4)
			need_redraw = true
		if need_redraw:
			queue_redraw()

	func _draw() -> void:
		if size.x < 16.0 or size.y < 16.0:
			return
		var center := size * 0.5
		var r: float = minf(size.x, size.y) * 0.5 - 1.5 - _press_t * 2.0

		# Clean single-ring circular action button (matching desktop HUD restraint)
		var base_bg: Color
		if is_primary:
			base_bg = Color(UIKit.V4_ACCENT.r, UIKit.V4_ACCENT.g, UIKit.V4_ACCENT.b, 0.92 if _hovered else 0.86)
		elif is_active_toggle:
			base_bg = UIKit.V4_INK_PRIMARY
		else:
			base_bg = UIKit.V4_SURFACE_HI if _hovered else UIKit.V4_GLASS

		var rim_col: Color = Color(1.0, 1.0, 1.0, 0.35) if is_primary else (UIKit.V4_INK_PRIMARY if is_active_toggle else (UIKit.V4_HAIRLINE_HI if (_hovered or _pressed_down) else UIKit.V4_HAIRLINE))
		UIKit.draw_anodized_medallion(self, center, r, base_bg, rim_col, Color(0, 0, 0, 0), 1.25)

		# Live 360-degree Leica radial cooldown sweep arc
		if cooldown_ratio > 0.01:
			draw_circle(center, r - 1.0, Color(0.02, 0.03, 0.06, 0.48))
			UIKit.draw_radial_cooldown_arc(self, center, r - 2.0, cooldown_ratio, accent_color.lightened(0.35), 2.4)

		# Tactile tap ripple wave
		if _ripple_t < 1.0:
			var rip_r: float = lerpf(r * 0.65, r + 3.0, _ripple_t)
			var rip_col := accent_color.lightened(0.40)
			rip_col.a = (1.0 - _ripple_t) * 0.65
			draw_arc(center, rip_r, 0.0, TAU, 36, rip_col, 1.5, true)

		# Bespoke crisp vector iconography + compact tracked mono caption
		var fg_alpha: float = 0.50 if cooldown_ratio > 0.01 else 1.0
		var icon_col := Color(0.98, 0.97, 0.94, 0.96 * fg_alpha)
		var accent_fg := accent_color.lightened(0.34)
		accent_fg.a = 0.95 * fg_alpha

		var mono_med := UIKit.font_mono_med()
		match icon_kind:
			"focus":
				var ic := center + Vector2(0.0, -6.5)
				UIKit.draw_optical_utility_icon(self, "focus", ic, 10.5, icon_col)
				var fs: int = 8
				var tw: float = mono_med.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				draw_string(mono_med, Vector2(center.x - tw * 0.5, center.y + 16.5), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, icon_col)
			"strike":
				var ic := center + Vector2(0.0, -6.5)
				# Dynamic ZZZ / optical slash + diamond kinetic core
				draw_line(ic + Vector2(-9.5, 6.5), ic + Vector2(9.5, -7.0), icon_col, 2.2, true)
				draw_line(ic + Vector2(-5.5, 8.5), ic + Vector2(10.0, -2.5), accent_fg, 1.4, true)
				UIKit.draw_specimen_glyph(self, "diamond", ic + Vector2(-1.0, -1.0), 4.6, icon_col, 1.2, 0.0, true)
				var fs: int = 8
				var tw: float = mono_med.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				draw_string(mono_med, Vector2(center.x - tw * 0.5, center.y + 16.5), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, icon_col)
			"dodge":
				var ic := center + Vector2(0.0, -5.0)
				UIKit.draw_optical_utility_icon(self, "dodge", ic, 8.8, icon_col)
				var fs: int = 7
				var tw: float = mono_med.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				draw_string(mono_med, Vector2(center.x - tw * 0.5, center.y + 13.5), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, icon_col)
			_:
				# Lock-On: precision Leica 4-corner optical reticle + center target diamond
				var ic := center
				var br: float = 8.5
				var bl: float = 4.0
				var lc := accent_fg if is_active_toggle else icon_col
				draw_line(ic + Vector2(-br, -br), ic + Vector2(-br + bl, -br), lc, 1.5, true)
				draw_line(ic + Vector2(-br, -br), ic + Vector2(-br, -br + bl), lc, 1.5, true)
				draw_line(ic + Vector2(br, -br), ic + Vector2(br - bl, -br), lc, 1.5, true)
				draw_line(ic + Vector2(br, -br), ic + Vector2(br, -br + bl), lc, 1.5, true)
				draw_line(ic + Vector2(-br, br), ic + Vector2(-br + bl, br), lc, 1.5, true)
				draw_line(ic + Vector2(-br, br), ic + Vector2(-br, br - bl), lc, 1.5, true)
				draw_line(ic + Vector2(br, br), ic + Vector2(br - bl, br), lc, 1.5, true)
				draw_line(ic + Vector2(br, br), ic + Vector2(br, br - bl), lc, 1.5, true)
				UIKit.draw_specimen_glyph(self, "diamond", ic, 3.6, lc, 1.2, 0.0, is_active_toggle)


# =============================================================================
# Inner Control 3: Context-Sensitive Glowing Emerald DUEL / INTERACT Pill
# =============================================================================
class InteractActionPill extends Control:
	signal pressed

	const PILL_HEIGHT: float = 38.0
	const EMERALD: Color = Color("#34D399")

	var raw_label: String = ""
	var display_label: String = ""

	var _touch_index: int = -1
	var _hovered: bool = false
	var _pressed_down: bool = false
	var _pulse_clock: float = 0.0
	var _pop_t: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		visible = false

	func set_action_label(label: String) -> void:
		raw_label = label.strip_edges()
		if raw_label.is_empty():
			display_label = ""
			visible = false
			_touch_index = -1
			_pressed_down = false
			return
		var cleaned := raw_label
		# Cleanly strip ANY desktop "[F]" hotkey tag (leading or trailing) on touch pill while keeping informative text
		cleaned = cleaned.replace("[F]", "").replace("[f]", "").strip_edges()
		display_label = cleaned.to_upper()
		if display_label.length() > 28:
			display_label = display_label.left(27).strip_edges() + "…"
		var f := UIKit.font_mono_med()
		var tw: float = f.get_string_size(display_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var w: float = clampf(ceilf(tw + 44.0), 116.0, 256.0)
		custom_minimum_size = Vector2(w, PILL_HEIGHT)
		size = Vector2(w, PILL_HEIGHT)
		if not visible:
			_pop_t = 0.0
		visible = true
		queue_redraw()

	func _input(event: InputEvent) -> void:
		if not is_visible_in_tree():
			return
		if event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed:
				if _touch_index == -1 and get_global_rect().grow(5.0).has_point(st.position):
					_touch_index = st.index
					_pressed_down = true
					queue_redraw()
					var vp := get_viewport()
					if vp != null:
						vp.set_input_as_handled()
			elif st.index == _touch_index:
				var fire := get_global_rect().grow(8.0).has_point(st.position)
				_touch_index = -1
				_pressed_down = false
				queue_redraw()
				if fire:
					pressed.emit()
				var vp := get_viewport()
				if vp != null:
					vp.set_input_as_handled()

	func _gui_input(event: InputEvent) -> void:
		if not is_visible_in_tree():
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

	# Static v4 prompt pill - redraws only on input/label change (0 idle redraws!).

	func _draw() -> void:
		if not visible or size.x < 40.0 or size.y < 18.0:
			return
		var inset: float = 1.0 if _pressed_down else 0.0
		var r := Rect2(Vector2(inset, inset), size - Vector2(inset * 2.0, inset * 2.0))

		# Clean v4 Warm Ivory contextual prompt plate (zero neon mint border!)
		UIKit.draw_v4_plate(self, r, UIKit.V4_RADIUS_MD, UIKit.V4_INK_PRIMARY, UIKit.V4_INK_PRIMARY, 1.0, 0.24)

		var cy := r.position.y + r.size.y * 0.5
		var gx := r.position.x + 17.0
		draw_circle(Vector2(gx, cy), 3.4, UIKit.V4_ACCENT)

		var med := UIKit.font_medium()
		var base_y := cy + (med.get_ascent(11) - med.get_descent(11)) * 0.5 - 0.5
		draw_string(med, Vector2(gx + 11.0, base_y), display_label, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 38.0, 11, UIKit.V4_BG_SOLID)


# =============================================================================
# Inner Control 4: Sleek Compact City Switcher & Photo Shutter Mini-Pill
# =============================================================================
class StripMiniPill extends Control:
	signal pressed

	var caption: String = "NYC"
	var accent_color: Color = Color("#DE7A56")
	var is_active: bool = false
	var show_camera_icon: bool = false

	var _touch_index: int = -1
	var _hovered: bool = false
	var _pressed_down: bool = false

	func configure_pill(p_caption: String, p_accent: Color, p_active: bool = false, p_camera_icon: bool = false) -> void:
		caption = p_caption.to_upper()
		accent_color = p_accent
		is_active = p_active
		show_camera_icon = p_camera_icon
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var f := UIKit.font_mono_med()
		var tw: float = f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		var icon_w: float = 16.0 if show_camera_icon else 0.0
		var w: float = ceilf(maxf(44.0, tw + 18.0 + icon_w))
		custom_minimum_size = Vector2(w, 24.0)
		size = Vector2(w, 24.0)
		queue_redraw()

	func set_active(active: bool) -> void:
		if is_active != active:
			is_active = active
			queue_redraw()

	func _ready() -> void:
		mouse_entered.connect(func():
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
		if not is_visible_in_tree():
			return
		if event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed:
				if _touch_index == -1 and get_global_rect().grow(3.0).has_point(st.position):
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
		if not is_visible_in_tree():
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
		if size.x < 24.0 or size.y < 16.0:
			return
		var inset: float = 0.8 if _pressed_down else 0.0
		var r := Rect2(Vector2(inset, inset), size - Vector2(inset * 2.0, inset * 2.0))
		var cy := r.position.y + r.size.y * 0.5

		var bg: Color
		var border: Color
		var fg: Color
		if is_active:
			bg = UIKit.V4_INK_PRIMARY
			border = UIKit.V4_INK_PRIMARY
			fg = UIKit.V4_BG_SOLID
		else:
			bg = Color(1.0, 1.0, 1.0, 0.10) if _hovered else Color(1.0, 1.0, 1.0, 0.0)
			border = Color(0, 0, 0, 0)
			fg = UIKit.V4_INK_PRIMARY if _hovered else UIKit.V4_INK_SECONDARY

		UIKit.draw_v4_plate(self, r, UIKit.V4_RADIUS_SM, bg, border, 1.0 if border.a > 0.01 else 0.0)

		var f := UIKit.font_medium()
		var tw: float = f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		var base_y := cy + (f.get_ascent(9) - f.get_descent(9)) * 0.5 - 0.5

		if show_camera_icon:
			var total_w: float = 13.0 + 4.5 + tw
			var start_x: float = r.position.x + (r.size.x - total_w) * 0.5
			var cam_rect := Rect2(Vector2(start_x, cy - 3.8), Vector2(12.5, 8.2))
			draw_rect(cam_rect, fg, false, 1.2)
			draw_rect(Rect2(Vector2(start_x + 2.4, cy - 5.4), Vector2(4.0, 1.8)), fg, true)
			draw_arc(Vector2(start_x + 6.4, cy + 0.3), 2.3, 0.0, TAU, 14, fg, 1.2, true)
			draw_string(f, Vector2(start_x + 16.5, base_y), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, fg)
		else:
			var tx := r.position.x + (r.size.x - tw) * 0.5
			draw_string(f, Vector2(tx, base_y), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, fg)


# =============================================================================
# MobileTouchControls Root State & Lifecycle
# =============================================================================
var auto_show_on_mobile: bool = true
var _force_visible: bool = false
var _active_city_id: String = CITY_NYC
var _interact_label: String = ""
var _photo_mode: bool = false
var _control_mode: String = "synchro"
var _accent_color: Color = UIKit.SIGNAL_TERRACOTTA
var _bound_hud: Node = null

var _thumbstick: OpticalThumbstick = null
var _btn_strike: OpticalActionMedallion = null
var _btn_dodge: OpticalActionMedallion = null
var _btn_lock_on: OpticalActionMedallion = null
var _btn_interact: InteractActionPill = null

var _city_strip_panel: PanelContainer = null
var _btn_city_nyc: StripMiniPill = null
var _btn_city_tokyo: StripMiniPill = null
var _btn_city_london: StripMiniPill = null
var _btn_city_seoul: StripMiniPill = null
var _btn_raid: StripMiniPill = null
var _btn_photo: StripMiniPill = null


func _ready() -> void:
	name = "MobileTouchControls"
	UIKit.ensure_fonts()
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_controls()
	_refresh_visibility()
	if not resized.is_connected(_layout_controls):
		resized.connect(_layout_controls)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)
	_on_viewport_size_changed()


func _exit_tree() -> void:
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
	_layout_controls()


func _build_controls() -> void:
	# 1. Left Floating Optical Virtual Thumbstick
	_thumbstick = OpticalThumbstick.new()
	_thumbstick.name = "VirtualThumbstick"
	_thumbstick.accent_color = _accent_color
	_thumbstick.move_vector_changed.connect(func(v: Vector2): move_vector_changed.emit(v))
	add_child(_thumbstick)

	# 2. Right Ergonomic Action Arc (STRIKE, DODGE, LOCK-ON, Context-Sensitive DUEL/INTERACT)
	_btn_strike = OpticalActionMedallion.new()
	_btn_strike.name = "StrikeMedallion"
	_btn_strike.configure_medallion("strike", "STRIKE", 34.0, _accent_color, true)
	_btn_strike.pressed.connect(func(): strike_pressed.emit())
	add_child(_btn_strike)

	_btn_dodge = OpticalActionMedallion.new()
	_btn_dodge.name = "DodgeMedallion"
	_btn_dodge.configure_medallion("dodge", "DODGE", 26.0, Color("#3EC8FF"), false)
	_btn_dodge.pressed.connect(func(): dodge_pressed.emit())
	add_child(_btn_dodge)

	_btn_lock_on = OpticalActionMedallion.new()
	_btn_lock_on.name = "LockOnMedallion"
	_btn_lock_on.configure_medallion("lock_on", "LOCK", 22.0, Color("#7FA8FF"), false)
	_btn_lock_on.pressed.connect(func(): lock_on_pressed.emit())
	add_child(_btn_lock_on)

	_btn_interact = InteractActionPill.new()
	_btn_interact.name = "InteractActionPill"
	_btn_interact.pressed.connect(func(): interact_pressed.emit())
	add_child(_btn_interact)

	# 3. Compact Top-Center 1-Tap Global City Switcher & Leica PHOTO Mode Strip
	_city_strip_panel = PanelContainer.new()
	_city_strip_panel.name = "CityPhotoStrip"
	_city_strip_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_city_strip_panel.add_theme_stylebox_override(
		"panel",
		UIKit.make_v4_panel(UIKit.V4_GLASS, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_MD, 4, 4, 8)
	)
	add_child(_city_strip_panel)

	var strip_row := HBoxContainer.new()
	strip_row.name = "CityPhotoRow"
	strip_row.add_theme_constant_override("separation", 3)
	strip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_city_strip_panel.add_child(strip_row)

	_btn_city_nyc = StripMiniPill.new()
	_btn_city_nyc.name = "CityPillNYC"
	_btn_city_nyc.configure_pill("NYC", UIKit.SIGNAL_TERRACOTTA, true, false)
	_btn_city_nyc.pressed.connect(func(): _on_city_pill_tapped(CITY_NYC))
	strip_row.add_child(_btn_city_nyc)

	_btn_city_tokyo = StripMiniPill.new()
	_btn_city_tokyo.name = "CityPillTokyo"
	_btn_city_tokyo.configure_pill("TOKYO", Color("#E84A78"), false, false)
	_btn_city_tokyo.pressed.connect(func(): _on_city_pill_tapped(CITY_TOKYO))
	strip_row.add_child(_btn_city_tokyo)

	_btn_city_london = StripMiniPill.new()
	_btn_city_london.name = "CityPillLondon"
	_btn_city_london.configure_pill("LONDON", UIKit.OPTICAL_COBALT, false, false)
	_btn_city_london.pressed.connect(func(): _on_city_pill_tapped(CITY_LONDON))
	strip_row.add_child(_btn_city_london)

	_btn_city_seoul = StripMiniPill.new()
	_btn_city_seoul.name = "CityPillSeoul"
	_btn_city_seoul.configure_pill("SEOUL", UIKit.POISE_AMBER, false, false)
	_btn_city_seoul.pressed.connect(func(): _on_city_pill_tapped(CITY_SEOUL))
	strip_row.add_child(_btn_city_seoul)

	var divider := ColorRect.new()
	divider.name = "StripDivider"
	divider.color = UIKit.HAIRLINE_IVORY
	divider.custom_minimum_size = Vector2(1.0, 16.0)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip_row.add_child(divider)

	_btn_raid = StripMiniPill.new()
	_btn_raid.name = "RaidBossPill"
	_btn_raid.configure_pill("EVENT", UIKit.SHATTER_CRIMSON, false, false)
	_btn_raid.pressed.connect(func(): raid_boss_pressed.emit())
	strip_row.add_child(_btn_raid)

	_btn_photo = StripMiniPill.new()
	_btn_photo.name = "PhotoModePill"
	_btn_photo.configure_pill("PHOTO", UIKit.SIGNAL_TERRACOTTA, false, true)
	_btn_photo.pressed.connect(func(): set_photo_mode(not _photo_mode, true))
	strip_row.add_child(_btn_photo)

	set_active_city(_active_city_id)
	_layout_controls()


# =============================================================================
# Public API (Wired cleanly by MainController & verified headlessly)
# =============================================================================

func is_mobile_environment() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("ios") or DisplayServer.is_touchscreen_available()


func set_force_visible(enabled: bool) -> void:
	_force_visible = enabled
	_refresh_visibility()


func is_force_visible() -> bool:
	return _force_visible


func set_auto_show_on_mobile(enabled: bool) -> void:
	auto_show_on_mobile = enabled
	_refresh_visibility()


func bind_hud(hud_node: Node) -> void:
	## Optional direct helper to synchronize a ScanmonHUD / CombatPillDock with touch visibility.
	_bound_hud = hud_node
	if _bound_hud != null and _bound_hud.has_method("set_touch_mode"):
		_bound_hud.call("set_touch_mode", visible)
	if _bound_hud != null and _bound_hud.has_method("get_control_mode"):
		set_control_mode(String(_bound_hud.call("get_control_mode")))


func set_control_mode(mode: String) -> void:
	_control_mode = "trainer" if mode.strip_edges().to_lower() == "trainer" else "synchro"
	if _btn_strike != null:
		if _control_mode == "trainer":
			_btn_strike.set_mode_appearance("focus", "FOCUS")
		else:
			_btn_strike.set_mode_appearance("strike", "STRIKE")


func get_control_mode() -> String:
	return _control_mode


func _refresh_visibility() -> void:
	var should_show: bool = _force_visible or (auto_show_on_mobile and is_mobile_environment())
	var changed: bool = (visible != should_show)
	visible = should_show
	if not should_show and _thumbstick != null:
		_thumbstick.reset_stick(true)
	if _bound_hud != null and is_instance_valid(_bound_hud) and _bound_hud.has_method("set_touch_mode"):
		_bound_hud.call("set_touch_mode", should_show)
	if changed:
		touch_mode_changed.emit(should_show)


func set_accent_color(col: Color) -> void:
	_accent_color = col
	if _thumbstick != null:
		_thumbstick.accent_color = col
		_thumbstick.queue_redraw()
	if _btn_strike != null:
		_btn_strike.set_accent_color(col)


func set_interact_action(label: String) -> void:
	_interact_label = label.strip_edges()
	if _btn_interact != null:
		_btn_interact.set_action_label(_interact_label)
		_layout_controls()


func get_interact_label() -> String:
	return _interact_label


func set_lock_on_active(active: bool) -> void:
	if _btn_lock_on != null:
		_btn_lock_on.set_active_toggle(active)


func set_dodge_cooldown_ratio(ratio: float) -> void:
	if _btn_dodge != null:
		_btn_dodge.set_cooldown_ratio(ratio)


func set_active_city(city_id: String) -> void:
	var norm := _normalize_city_id(city_id)
	_active_city_id = norm
	if _btn_city_nyc != null:
		_btn_city_nyc.set_active(norm == CITY_NYC)
	if _btn_city_tokyo != null:
		_btn_city_tokyo.set_active(norm == CITY_TOKYO)
	if _btn_city_london != null:
		_btn_city_london.set_active(norm == CITY_LONDON)
	if _btn_city_seoul != null:
		_btn_city_seoul.set_active(norm == CITY_SEOUL)


func set_raid_active(active: bool) -> void:
	if _btn_raid != null:
		_btn_raid.set_active(active)


func get_active_city() -> String:
	return _active_city_id


func set_photo_mode(enabled: bool, emit_sig: bool = false) -> void:
	_photo_mode = enabled
	if _btn_photo != null:
		_btn_photo.set_active(_photo_mode)
	# Hide combat controls cleanly during Leica Photo Mode so the live 3D frame is pristine!
	var show_combat: bool = not _photo_mode
	if _thumbstick != null:
		if not show_combat:
			_thumbstick.reset_stick(true)
		_thumbstick.visible = show_combat
	if _btn_strike != null:
		_btn_strike.visible = show_combat
	if _btn_dodge != null:
		_btn_dodge.visible = show_combat
	if _btn_lock_on != null:
		_btn_lock_on.visible = show_combat
	if _btn_interact != null:
		_btn_interact.visible = show_combat and not _interact_label.is_empty()
	if emit_sig:
		photo_mode_toggled.emit(_photo_mode)


func is_photo_mode() -> bool:
	return _photo_mode


func get_move_vector() -> Vector2:
	return _thumbstick.get_move_vector() if _thumbstick != null else Vector2.ZERO


func get_control_rects() -> Dictionary:
	## Returns exact viewport-space Rect2 bounds for every interactive widget (layout & overlap audit).
	_layout_controls()
	var rects: Dictionary = {}
	if _thumbstick != null and _thumbstick.visible:
		rects["thumbstick"] = Rect2(_thumbstick.position, _thumbstick.size)
	if _btn_strike != null and _btn_strike.visible:
		rects["strike"] = Rect2(_btn_strike.position, _btn_strike.size)
	if _btn_dodge != null and _btn_dodge.visible:
		rects["dodge"] = Rect2(_btn_dodge.position, _btn_dodge.size)
	if _btn_lock_on != null and _btn_lock_on.visible:
		rects["lock_on"] = Rect2(_btn_lock_on.position, _btn_lock_on.size)
	if _btn_interact != null and _btn_interact.visible:
		rects["interact"] = Rect2(_btn_interact.position, _btn_interact.size)
	if _city_strip_panel != null and _city_strip_panel.visible:
		rects["city_strip"] = Rect2(_city_strip_panel.position, _city_strip_panel.size)
	return rects


# =============================================================================
# Internal Layout & City Normalization
# =============================================================================

func _on_city_pill_tapped(city_id: String) -> void:
	set_active_city(city_id)
	city_warp_requested.emit(city_id)


func _normalize_city_id(city_id: String) -> String:
	var low := city_id.strip_edges().to_lower()
	if low == CITY_TOKYO or low == "tokyo" or low.contains("shibuya"):
		return CITY_TOKYO
	if low == CITY_LONDON or low == "london" or low.contains("chinatown"):
		return CITY_LONDON
	if low == CITY_SEOUL or low == "seoul" or low.contains("hongdae"):
		return CITY_SEOUL
	return CITY_NYC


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
			top = clampf(float(safe_rect.position.y) * sy, 0.0, 40.0)
			right = clampf((win_size.x - float(safe_rect.end.x)) * sx, 0.0, 52.0)
			bottom = clampf((win_size.y - float(safe_rect.end.y)) * sy, 0.0, 28.0)
	return {"left": left, "right": right, "top": top, "bottom": bottom}


func _layout_controls() -> void:
	var vp_sz := size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		var vp := get_viewport()
		if vp != null:
			vp_sz = vp.get_visible_rect().size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		vp_sz = Vector2(1280.0, 720.0)

	var w: float = vp_sz.x
	var h: float = vp_sz.y
	var safe := _compute_safe_insets(vp_sz)
	var sl: float = float(safe["left"])
	var sr: float = float(safe["right"])
	var st: float = float(safe["top"])
	var sb: float = float(safe["bottom"])

	# 1. Left Floating Optical Virtual Thumbstick (bottom-left safe zone, clear of HUD hint pill & top card)
	if _thumbstick != null:
		var ts_sz := Vector2(OpticalThumbstick.PAD_SIZE, OpticalThumbstick.PAD_SIZE)
		_thumbstick.size = ts_sz
		_thumbstick.position = Vector2(
			28.0 + sl,
			clampf(h - 52.0 - sb - ts_sz.y, 168.0, h - ts_sz.y - 16.0)
		)

	# 2. Right Ergonomic Action Arc (strictly above ScanmonHUD CombatPillDock [y >= h - 114] & below Top-Right HUD [y <= 148])
	var dock_ceiling: float = h - sb - 128.0
	if _btn_strike != null:
		var sc := Vector2(w - sr - 62.0, dock_ceiling - 34.0)
		_btn_strike.size = Vector2(68.0, 68.0)
		_btn_strike.position = sc - Vector2(34.0, 34.0)

	if _btn_dodge != null:
		var dc := Vector2(w - sr - 138.0, dock_ceiling - 26.0)
		_btn_dodge.size = Vector2(52.0, 52.0)
		_btn_dodge.position = dc - Vector2(26.0, 26.0)

	if _btn_lock_on != null:
		var lc := Vector2(w - sr - 58.0, dock_ceiling - 106.0)
		_btn_lock_on.size = Vector2(44.0, 44.0)
		_btn_lock_on.position = lc - Vector2(22.0, 22.0)

	if _btn_interact != null:
		var iw: float = maxf(_btn_interact.size.x, _btn_interact.custom_minimum_size.x)
		if iw < 40.0:
			iw = 140.0
		var ih: float = InteractActionPill.PILL_HEIGHT
		_btn_interact.size = Vector2(iw, ih)
		_btn_interact.position = Vector2(
			w - sr - 108.0 - iw,
			dock_ceiling - 74.0 - ih
		)

	# 3. Compact Top-Center 1-Tap Global City Switcher & Leica PHOTO Mode Strip (docked cleanly below toast)
	if _city_strip_panel != null:
		var strip_min := _city_strip_panel.get_combined_minimum_size()
		var strip_w: float = maxf(strip_min.x, 232.0)
		var strip_h: float = maxf(strip_min.y, 32.0)
		_city_strip_panel.size = Vector2(strip_w, strip_h)
		var centered_x: float = roundf((w - strip_w) * 0.5)
		var min_clear_x: float = 354.0 + sl
		var max_clear_x: float = w - 426.0 - sr - strip_w
		if max_clear_x >= min_clear_x:
			centered_x = clampf(centered_x, min_clear_x, max_clear_x)
		_city_strip_panel.position = Vector2(centered_x, 56.0 + st)
