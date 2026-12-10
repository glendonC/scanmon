# ui-system: unified
class_name MobileTouchControls
extends Control
## Touch controls for phones and tablets, in the same square family as the desktop action dock.
##
## - Shown on touch devices (`auto_show_on_mobile`) or on request (`set_force_visible`, for previews).
## - Bottom left: a square virtual stick (`DS.draw_touch_stick`) that tracks one finger by touch index,
##   with a mouse fallback for desktop previews.
## - Bottom right, one row above the Play HUD touch dock: interact, lock, dodge and strike as 64 px
##   `DSTouchTile`s. They fire on release inside the tile, exactly as before.
## - The interact tile shows only the verb. The world cue already names the target, so the touch layer
##   never repeats the prompt and never shows a keyboard keycap.
## - Top right, clear of the squad and top-center zones: city, event and photo buttons (`DSButton`, 48 px).
## - `get_zone_rects()` reports the visible controls by Play HUD zone (contract C2 touch layer).

const DS = preload("res://ui/design_system.gd")

const CITY_NYC: String = "nyc_manhattan_lower"
const CITY_TOKYO: String = "tokyo_shibuya"
const CITY_LONDON: String = "london_soho"
const CITY_SEOUL: String = "seoul_hongdae"

## Height kept free above the bottom edge for the Play HUD touch dock (18 px margin plus its 68 px tiles).
const HUD_TOUCH_DOCK_BAND: float = 86.0
## Action tiles match the Play HUD touch dock tiles (hud.gd, touch mode) so the two rows form one column grid.
const ACTION_TILE: Vector2 = Vector2(84.0, 68.0)
## Horizontal margin base shared with the Play HUD (ScanmonDS.compute_safe_margin_x with 22 px).
const EDGE_MARGIN: float = 22.0
const TILE_GAP: float = 8.0
const STRIP_BTN_W: float = 96.0
const STRIP_BTN_H: float = 48.0
const DUEL_VERBS: PackedStringArray = ["SPAR", "DUEL", "BATTLE", "FIGHT", "CHALLENGE", "RAID"]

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
# Virtual stick: square well, square knob, one finger by touch index
# =============================================================================
class OpticalThumbstick extends Control:
	signal move_vector_changed(vec: Vector2)

	const MAX_TRAVEL: float = 44.0
	const PAD_SIZE: float = 128.0
	const HIT_GROW: float = 16.0

	var accent_color: Color = DS.SIGNAL

	var _active_touch_index: int = -1
	var _mouse_dragging: bool = false
	var _target_offset: Vector2 = Vector2.ZERO
	var _visual_offset: Vector2 = Vector2.ZERO
	var _move_vector: Vector2 = Vector2.ZERO

	func _ready() -> void:
		custom_minimum_size = Vector2(PAD_SIZE, PAD_SIZE)
		size = Vector2(PAD_SIZE, PAD_SIZE)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		set_process(false)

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
		_wake()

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
		# Desktop preview mouse fallback (touch-to-mouse emulation is skipped to avoid double handling).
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
		return get_global_rect().grow(HIT_GROW).has_point(global_pt)

	func _update_from_global_point(global_pt: Vector2) -> void:
		_update_from_local_point(global_pt - get_global_rect().position)

	func _update_from_local_point(local_pt: Vector2) -> void:
		var delta := local_pt - size * 0.5
		var dist := delta.length()
		var clamped := delta.limit_length(MAX_TRAVEL)
		_target_offset = clamped
		var norm := clamped / MAX_TRAVEL
		# 8 percent inner deadzone.
		if dist < MAX_TRAVEL * 0.08:
			norm = Vector2.ZERO
		norm = norm.limit_length(1.0)
		if norm.distance_squared_to(_move_vector) > 0.00002 or (norm == Vector2.ZERO and _move_vector != Vector2.ZERO):
			_move_vector = norm
			move_vector_changed.emit(_move_vector)
		_wake()

	func _wake() -> void:
		set_process(true)
		queue_redraw()

	func _process(delta: float) -> void:
		# Knob spring: runs only until the knob settles, then sleeps.
		var rate: float = 24.0 if is_dragging() else 15.0
		if _visual_offset.distance_squared_to(_target_offset) > 0.04:
			_visual_offset = _visual_offset.lerp(_target_offset, clampf(delta * rate, 0.0, 1.0))
		else:
			_visual_offset = _target_offset
			set_process(false)
		queue_redraw()

	func _draw() -> void:
		DS.draw_touch_stick(self, Rect2(Vector2.ZERO, size), _visual_offset / MAX_TRAVEL, is_dragging())


# =============================================================================
# Action tile: DSTouchTile drawing, tap on release inside (unchanged gesture)
# =============================================================================
class TouchActionTile extends DS.DSTouchTile:
	var is_active_toggle: bool = false
	var accent_color: Color = DS.SIGNAL
	var raw_label: String = ""
	var display_label: String = ""

	func _ready() -> void:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func set_accent_color(col: Color) -> void:
		accent_color = col

	func set_mode_appearance(p_glyph: String, p_label: String) -> void:
		glyph = p_glyph
		label = p_label.to_upper()
		queue_redraw()

	func set_active_toggle(is_on: bool) -> void:
		is_active_toggle = is_on
		set_active(is_on)

	func set_cooldown_ratio(r: float) -> void:
		set_cooldown(r)

	func set_action_label(text: String) -> void:
		## Interact tile: keeps only the verb (the world cue names the target), never a keycap.
		raw_label = text.strip_edges()
		var cleaned := _strip_key_tags(raw_label)
		if cleaned.is_empty():
			display_label = ""
			visible = false
			_release_touch()
			return
		var verb := cleaned.get_slice(" ", 0).to_upper()
		display_label = verb.left(8)
		label = display_label
		glyph = "burst" if DUEL_VERBS.has(verb) else "person"
		visible = true
		queue_redraw()

	static func _strip_key_tags(text: String) -> String:
		## Drops desktop key tags (an open bracket, up to five characters, a close bracket).
		var out := text
		var open_at: int = out.find(char(91))
		while open_at >= 0:
			var close_at: int = out.find(char(93), open_at)
			if close_at < 0 or close_at - open_at > 6:
				break
			out = out.substr(0, open_at) + out.substr(close_at + 1)
			open_at = out.find(char(91))
		return out.strip_edges()

	func _hit(global_pt: Vector2, grow: float) -> bool:
		return get_global_rect().grow(grow).has_point(global_pt)

	func _release_touch() -> void:
		_touch_index = -1
		if _down:
			_down = false
			queue_redraw()

	func _input(event: InputEvent) -> void:
		if disabled or not is_visible_in_tree():
			return
		if event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed:
				if _touch_index == -1 and _hit(st.position, 6.0):
					_touch_index = st.index
					_down = true
					queue_redraw()
					var vp := get_viewport()
					if vp != null:
						vp.set_input_as_handled()
			elif st.index == _touch_index:
				var fire := _hit(st.position, 8.0)
				_release_touch()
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
					_down = true
					queue_redraw()
				else:
					var fire := _down and Rect2(Vector2.ZERO, size).has_point(mb.position)
					_down = false
					queue_redraw()
					if fire:
						pressed.emit()
				accept_event()


# =============================================================================
# Root state
# =============================================================================
var auto_show_on_mobile: bool = true
var _force_visible: bool = false
var _active_city_id: String = CITY_NYC
var _interact_label: String = ""
var _photo_mode: bool = false
var _control_mode: String = "synchro"
var _accent_color: Color = DS.SIGNAL
var _bound_hud: Node = null

var _thumbstick: OpticalThumbstick = null
var _btn_strike: TouchActionTile = null
var _btn_dodge: TouchActionTile = null
var _btn_lock_on: TouchActionTile = null
var _btn_interact: TouchActionTile = null

var _city_strip_panel: PanelContainer = null
var _btn_city_nyc: DS.DSButton = null
var _btn_city_tokyo: DS.DSButton = null
var _btn_city_london: DS.DSButton = null
var _btn_city_seoul: DS.DSButton = null
var _btn_raid: DS.DSButton = null
var _btn_photo: DS.DSButton = null


func _ready() -> void:
	name = "MobileTouchControls"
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


func _make_tile(node_name: String, glyph: String, caption: String) -> TouchActionTile:
	var t := TouchActionTile.new()
	t.name = node_name
	t.configure(glyph, caption, ACTION_TILE.y)
	t.custom_minimum_size = ACTION_TILE
	t.size = ACTION_TILE
	add_child(t)
	return t


func _make_strip_button(node_name: String, caption: String, glyph_dot: bool = false) -> DS.DSButton:
	var b := DS.make_button(caption, DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", STRIP_BTN_H, false, glyph_dot)
	b.name = node_name
	b.custom_minimum_size = Vector2(STRIP_BTN_W, STRIP_BTN_H)
	return b


func _build_controls() -> void:
	# 1. Virtual stick.
	_thumbstick = OpticalThumbstick.new()
	_thumbstick.name = "VirtualThumbstick"
	_thumbstick.accent_color = _accent_color
	_thumbstick.move_vector_changed.connect(func(v: Vector2): move_vector_changed.emit(v))
	add_child(_thumbstick)

	# 2. Action row: interact, lock, dodge, strike (strike sits under the right thumb).
	_btn_strike = _make_tile("StrikeTile", "strike", "STRIKE")
	_btn_strike.pressed.connect(func(): strike_pressed.emit())
	_btn_dodge = _make_tile("DodgeTile", "dodge", "DODGE")
	_btn_dodge.pressed.connect(func(): dodge_pressed.emit())
	_btn_lock_on = _make_tile("LockOnTile", "target", "LOCK")
	_btn_lock_on.pressed.connect(func(): lock_on_pressed.emit())
	_btn_interact = _make_tile("InteractTile", "person", "")
	_btn_interact.visible = false
	_btn_interact.pressed.connect(func(): interact_pressed.emit())

	# 3. City, event and photo buttons on one plate, top right.
	_city_strip_panel = DS.make_plate(DS.PLATE, DS.SPACE_SM, DS.SPACE_SM)
	_city_strip_panel.name = "CityPhotoStrip"
	_city_strip_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_city_strip_panel)
	var grid := GridContainer.new()
	grid.name = "CityPhotoGrid"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", int(TILE_GAP))
	grid.add_theme_constant_override("v_separation", int(TILE_GAP))
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_city_strip_panel.add_child(grid)

	_btn_city_nyc = _make_strip_button("CityNYC", "NYC")
	_btn_city_nyc.pressed.connect(func(): _on_city_pill_tapped(CITY_NYC))
	grid.add_child(_btn_city_nyc)
	_btn_city_tokyo = _make_strip_button("CityTokyo", "Tokyo")
	_btn_city_tokyo.pressed.connect(func(): _on_city_pill_tapped(CITY_TOKYO))
	grid.add_child(_btn_city_tokyo)
	_btn_city_london = _make_strip_button("CityLondon", "London")
	_btn_city_london.pressed.connect(func(): _on_city_pill_tapped(CITY_LONDON))
	grid.add_child(_btn_city_london)
	_btn_city_seoul = _make_strip_button("CitySeoul", "Seoul")
	_btn_city_seoul.pressed.connect(func(): _on_city_pill_tapped(CITY_SEOUL))
	grid.add_child(_btn_city_seoul)
	_btn_raid = _make_strip_button("RaidEvent", "Event")
	_btn_raid.pressed.connect(func(): raid_boss_pressed.emit())
	grid.add_child(_btn_raid)
	_btn_photo = _make_strip_button("PhotoMode", "Photo")
	_btn_photo.pressed.connect(func(): set_photo_mode(not _photo_mode, true))
	grid.add_child(_btn_photo)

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
			_btn_strike.set_mode_appearance("strike", "FOCUS")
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


func get_zone_rects() -> Dictionary:
	## Contract C2 touch layer: the visible touch controls in viewport pixels, by Play HUD zone.
	## The stick owns bottom-left, the action row bottom-right; the city plate sits top right
	## (its own `top_right` key, outside every Play HUD zone budget).
	var out: Dictionary = {
		"top_left": [] as Array[Rect2],
		"top_center": [] as Array[Rect2],
		"top_right": [] as Array[Rect2],
		"bottom_left": [] as Array[Rect2],
		"bottom_center": [] as Array[Rect2],
		"bottom_right": [] as Array[Rect2],
	}
	if not is_visible_in_tree():
		return out
	if _thumbstick != null and _thumbstick.visible:
		(out["bottom_left"] as Array).append(_thumbstick.get_global_rect())
	for t in [_btn_interact, _btn_lock_on, _btn_dodge, _btn_strike]:
		if t != null and (t as Control).visible:
			(out["bottom_right"] as Array).append((t as Control).get_global_rect())
	if _city_strip_panel != null and _city_strip_panel.visible:
		(out["top_right"] as Array).append(_city_strip_panel.get_global_rect())
	return out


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
	var mx: float = DS.compute_safe_margin_x(w, EDGE_MARGIN)
	var ml: float = mx + float(safe["left"])
	var mr: float = mx + float(safe["right"])
	var mt: float = float(DS.MARGIN) + float(safe["top"])
	var mb: float = float(DS.MARGIN) + float(safe["bottom"])

	# 1. Stick: bottom left, under the left thumb.
	if _thumbstick != null:
		var ts := Vector2(OpticalThumbstick.PAD_SIZE, OpticalThumbstick.PAD_SIZE)
		_thumbstick.size = ts
		_thumbstick.position = Vector2(roundf(ml), roundf(h - mb - ts.y))

	# 2. Action row, right aligned, one gap above the Play HUD touch dock band.
	var row_y: float = roundf(h - float(safe["bottom"]) - HUD_TOUCH_DOCK_BAND - float(DS.SPACE_MD) - ACTION_TILE.y)
	var x: float = roundf(w - mr - ACTION_TILE.x)
	for t in [_btn_strike, _btn_dodge, _btn_lock_on, _btn_interact]:
		if t == null:
			continue
		var c := t as Control
		c.size = ACTION_TILE
		c.position = Vector2(x, row_y)
		x -= ACTION_TILE.x + TILE_GAP

	# 3. City plate: top right, below the top margin, clear of the top-center zone.
	if _city_strip_panel != null:
		var strip_sz := _city_strip_panel.get_combined_minimum_size()
		_city_strip_panel.size = strip_sz
		_city_strip_panel.position = Vector2(roundf(w - mr - strip_sz.x), roundf(mt))
