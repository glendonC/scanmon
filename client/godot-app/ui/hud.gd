# ui-system: unified
class_name ScanmonHUD
extends CanvasLayer
## Play HUD: one layer, five zones, laid out by hand so every rect is known the moment it changes.
## Every pixel is drawn through ScanmonDS.
##
##  - Top-left      : squad only (three squad cards, then one chip row: reserve, party).
##  - Top-center    : exactly one occupant, by priority: encounter header (Kaiju boss, then duel
##                    rival), then a single alert, then compass plus tracked objective.
##  - Bottom-left   : one ticker line (where you are, or the latest event).
##  - Bottom-center : one action dock. Combat actions and the mode switch are tiles of one family.
##  - Bottom-right  : the companion plus one contextual prompt, never closer than 24 px to the dock.

const DS = preload("res://ui/design_system.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")
const CompanionWidgetCls = preload("res://ui/optical_companion_widget.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")

# --- Core Play HUD signals ---
signal strike_pressed
signal dash_pressed
signal ability_1_pressed
signal ability_2_pressed
signal ability_core_2_pressed
signal pet_pressed
signal inspect_pressed
signal specimen_selected(idx: int)
signal gateway_scan_pressed
signal open_inspect_screen_pressed
signal open_scan_screen_pressed
signal open_map_screen_pressed
signal open_room_lobby_pressed
signal cycle_time_of_day_pressed

# --- Squad, trainer and photo signals ---
signal open_trainer_creator_pressed
signal open_photo_mode_pressed
signal toggle_control_mode_pressed
signal squad_deploy_toggled(slot_idx: int)
signal squad_command_pressed(command_kind: String)
signal summon_raid_event_pressed
signal companion_whisper_action(action_id: String)
signal open_species_tree_pressed

# --- Navigation overlay and alert signals ---
signal open_director_pressed(initial_tab: String)
signal priority_banner_action(banner_id: String, action_slot: String, payload: Dictionary)

# --- Unified HUD signals ---
signal boss_weakpoint_selected(weakpoint_id: String)
signal layout_changed

# --- Layout metrics. Component sizes come from ScanmonDS; these are the gaps between them. ---
const ZONE_GAP: float = 24.0
const DOCK_COMPANION_MIN_GAP: float = 24.0
const BOSS_HEADER_MAX_H: float = 88.0
const RESERVE_VISIBLE_ROWS: int = 4
const DRAWER_PAD: float = 4.0
const STAMINA_SIZE: Vector2 = Vector2(168.0, 12.0)
const STAMINA_GAP: float = 8.0
const COMPANION_GAP: float = 8.0
const PROMPT_MIN_W: float = 176.0
const PROMPT_PAD: float = 12.0
const TICKER_MIN_W: float = 120.0
const TOUCH_DOCK_BOTTOM: float = 16.0
const TOUCH_TICKER_BOTTOM: float = 148.0
const SWATCH_SIZE: Vector2 = Vector2(304.0, 152.0)
const ELLIPSIS: String = "…"
const DOCK_GLYPHS: Array[String] = ["target", "recall", "arrow_up", "team", "swap"]


static func safe_margin_x(vp_w: float) -> float:
	## Ultrawide inset: edge-anchored zones move inward so they stay in the focal field.
	return DS.compute_safe_margin_x(vp_w)


static func fit_text(text: String, role: int, max_w: float) -> String:
	## The text itself when it fits max_w, else the longest prefix that fits with an ellipsis.
	## A label never ends mid-letter at a plate edge.
	if text.is_empty() or max_w < 12.0:
		return ""
	var f: Font = DS.type_font(role)
	var px: int = DS.type_size(role)
	if f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_w:
		return text
	var lo: int = 0
	var hi: int = text.length() - 1
	while lo < hi:
		var mid: int = (lo + hi + 1) >> 1
		var cand: String = text.left(mid).strip_edges(false, true) + ELLIPSIS
		if f.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_w:
			lo = mid
		else:
			hi = mid - 1
	return text.left(lo).strip_edges(false, true) + ELLIPSIS


static func clamp_lines(text: String, role: int, width: float, max_lines: int) -> String:
	## Wrapped text cut to max_lines, ending in an ellipsis when words had to go.
	if text.is_empty() or width < 24.0:
		return text
	var f: Font = DS.type_font(role)
	var px: int = DS.type_size(role)
	var limit: float = f.get_height(px) * float(max_lines) + 1.0
	if f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, px).y <= limit:
		return text
	var words: PackedStringArray = text.split(" ", false)
	while words.size() > 1:
		words.remove_at(words.size() - 1)
		var cand: String = " ".join(words) + ELLIPSIS
		if f.get_multiline_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, width, px).y <= limit:
			return cand
	return fit_text(text, role, width)


static func snap4(v: float) -> float:
	return ceilf(v / 4.0) * 4.0


# =============================================================================
# Top-left: squad card (three, one geometry; state shown by styling, never by fading)
# =============================================================================
class SquadCard extends Control:
	signal pressed

	const NAME_MAX_W: float = 164.0

	var slot_idx: int = 0
	var roster_idx: int = 0
	var species_id: String = "species_kilnmug"
	var species_name: String = "Kilnmug"
	var rarity_tier: String = "common"
	var evolution_stage: int = 1
	var portrait_tex: Texture2D = null
	var coherence: float = 75.0
	var coherence_max: float = 75.0
	var poise: float = 74.0
	var poise_max: float = 74.0
	var is_active: bool = true
	var is_lead: bool = false
	var show_hotkey: bool = true

	var _name_text: String = "Kilnmug"
	var _hp_text: String = "75/75"
	var _ghost: float = -1.0
	var _ghost_hold: float = 0.0
	var _ghost_rate: float = 1.0
	var _hovered: bool = false
	var _pressed_down: bool = false
	var _settle_frames: int = 0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		set_process(false)
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			_pressed_down = false
			queue_redraw()
		)

	func configure_card(
		p_slot: int,
		p_roster_idx: int,
		p_species_id: String,
		p_name: String,
		p_coh: float,
		p_coh_max: float,
		p_poi: float,
		p_poi_max: float,
		p_active: bool,
		p_lead: bool,
		p_portrait: Texture2D = null,
		p_rarity: String = "common",
		p_stage: int = 1
	) -> void:
		var stage_c: int = clampi(p_stage, 1, 3)
		var changed: bool = (
			slot_idx != p_slot or roster_idx != p_roster_idx or species_id != p_species_id
			or species_name != p_name or is_active != p_active or is_lead != p_lead
			or portrait_tex != p_portrait or rarity_tier != p_rarity or evolution_stage != stage_c
		)
		slot_idx = p_slot
		roster_idx = p_roster_idx
		species_id = p_species_id
		species_name = p_name
		rarity_tier = p_rarity.strip_edges().to_lower()
		evolution_stage = stage_c
		if portrait_tex != p_portrait and p_portrait != null:
			# A fresh portrait viewport needs a few frames before its first image lands.
			_settle_frames = 18
			set_process(true)
		portrait_tex = p_portrait
		is_active = p_active
		is_lead = p_lead
		if changed:
			var full_name: String = species_name
			if evolution_stage >= 2:
				full_name = "%s %s" % [species_name, "III" if evolution_stage >= 3 else "II"]
			_name_text = ScanmonHUD.fit_text(full_name, DS.Type.LABEL, NAME_MAX_W)
			tooltip_text = species_name
			queue_redraw()
		set_stats(p_coh, p_coh_max, p_poi, p_poi_max)

	func set_stats(p_coh: float, p_coh_max: float, p_poi: float, p_poi_max: float) -> void:
		var n_coh_max: float = maxf(p_coh_max, 1.0)
		var n_coh: float = clampf(p_coh, 0.0, n_coh_max)
		var n_poi_max: float = maxf(p_poi_max, 1.0)
		var n_poi: float = clampf(p_poi, 0.0, n_poi_max)
		if is_equal_approx(n_coh, coherence) and is_equal_approx(n_coh_max, coherence_max) and is_equal_approx(n_poi, poise) and is_equal_approx(n_poi_max, poise_max):
			return
		var prev_r: float = clampf(coherence / maxf(coherence_max, 1.0), 0.0, 1.0)
		coherence_max = n_coh_max
		coherence = n_coh
		poise_max = n_poi_max
		poise = n_poi
		_hp_text = "%d/%d" % [int(round(coherence)), int(round(coherence_max))]
		var new_r: float = coherence / coherence_max
		if new_r < prev_r and is_inside_tree():
			# HP loss leaves a ghost: it holds, then closes in T_SLOW.
			_ghost = maxf(_ghost, prev_r)
			_ghost_hold = DS.T_GHOST_HOLD
			_ghost_rate = maxf(0.05, (_ghost - new_r) / DS.T_SLOW)
			set_process(true)
		elif new_r >= _ghost:
			_ghost = -1.0
		queue_redraw()

	func set_show_hotkey(show: bool) -> void:
		if show_hotkey != show:
			show_hotkey = show
			queue_redraw()

	func get_squad_state() -> int:
		if coherence <= 0.0:
			return DS.SquadState.DOWN
		return DS.SquadState.ACTIVE if is_active else DS.SquadState.BENCHED

	func _process(delta: float) -> void:
		var busy: bool = false
		if _settle_frames > 0:
			_settle_frames -= 1
			busy = true
			queue_redraw()
		if _ghost >= 0.0:
			var target_r: float = clampf(coherence / maxf(coherence_max, 1.0), 0.0, 1.0)
			if _ghost_hold > 0.0:
				_ghost_hold -= delta
				busy = true
			elif _ghost > target_r + 0.002:
				_ghost = maxf(target_r, _ghost - delta * _ghost_rate)
				busy = true
				queue_redraw()
			else:
				_ghost = -1.0
				queue_redraw()
		if not busy:
			set_process(false)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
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
		if size.x < 100.0 or size.y < 24.0:
			return
		var r := Rect2(Vector2.ZERO, size)
		var state: int = get_squad_state()
		var hp_r: float = clampf(coherence / maxf(coherence_max, 1.0), 0.0, 1.0)
		var poi_r: float = clampf(poise / maxf(poise_max, 1.0), 0.0, 1.0)
		var key_s: String = str(slot_idx + 1) if show_hotkey else ""
		DS.draw_squad_card(self, r, _name_text, key_s, hp_r, _hp_text, poi_r, state, portrait_tex, _ghost)
		if portrait_tex == null:
			# Species silhouette as content inside the portrait tile until a live portrait exists.
			UIKit.draw_species_silhouette(self, species_id, Vector2(24.0, 24.0), 11.0, DS.INK_2 if state == DS.SquadState.ACTIVE else DS.INK_3)
		if _hovered or _pressed_down:
			DS.draw_plate(self, r, DS.CLEAR, DS.HAIRLINE_HI)


# =============================================================================
# Top-left: one chip (reserve count, party status). Label in caption, value in numerals.
# =============================================================================
class SquadChip extends Control:
	signal pressed

	var label_text: String = ""
	var value_text: String = ""
	var glyph_kind: String = ""
	var lit: bool = false
	var _hovered: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			queue_redraw()
		)

	func configure_chip(p_label: String, p_value: String, p_glyph: String = "", p_lit: bool = false) -> void:
		var n_label: String = p_label.strip_edges().to_upper()
		if n_label == label_text and p_value == value_text and p_glyph == glyph_kind and p_lit == lit:
			return
		label_text = n_label
		value_text = p_value
		glyph_kind = p_glyph
		lit = p_lit
		queue_redraw()

	func get_wanted_width() -> float:
		var w: float = 8.0 + DS.text_size(label_text, DS.Type.CAPTION).x + 8.0
		if not value_text.is_empty():
			w += DS.text_size(value_text, DS.Type.NUM).x + 8.0
		if not glyph_kind.is_empty():
			w += 16.0
		return ScanmonHUD.snap4(w)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				pressed.emit()
				accept_event()

	func _draw() -> void:
		if size.x < 24.0:
			return
		var r := Rect2(Vector2.ZERO, size)
		var hot: bool = lit or _hovered
		DS.draw_plate(self, r, DS.PLATE_HI if hot else DS.PLATE, DS.HAIRLINE_HI if hot else DS.HAIRLINE)
		var x: float = 8.0
		var lw: float = DS.text_size(label_text, DS.Type.CAPTION).x
		DS.draw_text(self, Rect2(x, 0.0, lw + 2.0, size.y), label_text, DS.Type.CAPTION, DS.INK_3)
		x += lw + 8.0
		if not value_text.is_empty():
			var vw: float = DS.text_size(value_text, DS.Type.NUM).x
			DS.draw_text(self, Rect2(x, 0.0, vw + 2.0, size.y), value_text, DS.Type.NUM, DS.INK)
			x += vw + 8.0
		if not glyph_kind.is_empty():
			DS.draw_glyph(self, glyph_kind, Rect2(x - 2.0, (size.y - 12.0) * 0.5, 12.0, 12.0), DS.INK_2)


class ReserveRow extends Control:
	signal pressed

	var roster_idx: int = 3
	var species_id: String = "species_lumenfacet"
	var species_name: String = "Lumenfacet"
	var portrait_tex: Texture2D = null
	var rarity_tier: String = "common"
	var is_selected: bool = false
	var _hovered: bool = false

	func configure_row(idx: int, sid: String, sname: String, selected: bool, p_portrait: Texture2D = null, p_rarity: String = "common") -> void:
		roster_idx = idx
		species_id = sid
		species_name = sname
		portrait_tex = p_portrait
		rarity_tier = p_rarity.strip_edges().to_lower()
		is_selected = selected
		custom_minimum_size = Vector2(DS.SQUAD_CARD.x - ScanmonHUD.DRAWER_PAD * 2.0, float(DS.ROW_H))
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		queue_redraw()

	func _ready() -> void:
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			queue_redraw()
		)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				pressed.emit()
				accept_event()

	func _draw() -> void:
		if size.x < 60.0:
			return
		var r := Rect2(Vector2.ZERO, size)
		if is_selected:
			draw_rect(r, DS.SIGNAL_WASH, true)
			DS.draw_underline(self, r)
		elif _hovered:
			draw_rect(r, DS.PLATE_HI, true)
		else:
			DS.draw_hairline(self, Vector2(0.0, size.y - 1.0), Vector2(size.x, size.y - 1.0))
		var cy: float = size.y * 0.5
		var thumb := Rect2(8.0, cy - 14.0, 28.0, 28.0)
		DS.draw_icon_tile(self, thumb)
		if portrait_tex != null:
			draw_texture_rect(portrait_tex, thumb.grow(-1.0), false)
		else:
			UIKit.draw_species_silhouette(self, species_id, thumb.get_center(), 8.0, DS.INK_2)
		var tag: String = "ACTIVE" if is_selected else "SWAP"
		var tw: float = DS.text_size(tag, DS.Type.CAPTION).x
		DS.draw_text(self, Rect2(size.x - 8.0 - tw, 0.0, tw + 2.0, size.y), tag, DS.Type.CAPTION, DS.INK if is_selected else DS.INK_3)
		DS.draw_text(self, Rect2(thumb.end.x + 8.0, 0.0, size.x - thumb.end.x - tw - 24.0, size.y), species_name, DS.Type.LABEL, DS.INK)


class PlatePanel extends Control:
	## Backing panel for the reserve drawer.
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		DS.draw_plate(self, Rect2(Vector2.ZERO, size), DS.PANEL)


# =============================================================================
# Top-center occupant 3: compass plus the objective line
# =============================================================================
class CompassObjective extends Control:
	const OBJECTIVE_MAX_W: float = 232.0

	var yaw_rad: float = 0.0
	var quest_title: String = ""
	var tracked_active: bool = false
	var tracked_title: String = ""
	var tracked_mode: String = "quest"
	var tracked_bearing_deg: float = 0.0
	var tracked_distance_m: float = 0.0

	var _objective_text: String = ""
	var _distance_text: String = ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_yaw(p_yaw: float) -> void:
		if absf(p_yaw - yaw_rad) > 0.002:
			yaw_rad = p_yaw
			if visible:
				queue_redraw()

	func set_tracked_objective(title: String, mode_kind: String, bearing_deg: float, distance_m: float, active: bool) -> void:
		var n_active: bool = active and not title.strip_edges().is_empty()
		var n_title: String = title.strip_edges()
		var n_dist: float = maxf(0.0, distance_m)
		if n_active == tracked_active and n_title == tracked_title and absf(bearing_deg - tracked_bearing_deg) < 0.25 and absf(n_dist - tracked_distance_m) < 0.5:
			return
		var text_changed: bool = n_active != tracked_active or n_title != tracked_title
		tracked_active = n_active
		tracked_title = n_title
		tracked_mode = mode_kind.strip_edges().to_lower()
		tracked_bearing_deg = bearing_deg
		tracked_distance_m = n_dist
		_distance_text = ("%d m" % int(round(n_dist))) if n_dist >= 1.0 else "HERE"
		if text_changed:
			_refit()
		if visible:
			queue_redraw()

	func set_quest(title: String) -> void:
		var clean := title.strip_edges()
		if clean != quest_title:
			quest_title = clean
			_refit()
			queue_redraw()

	func has_objective() -> bool:
		return tracked_active or not quest_title.is_empty()

	func get_caption() -> String:
		## The objective line: the tracked waypoint with its distance, else the active quest.
		if tracked_active:
			return "%s · %s" % [tracked_title, _distance_text]
		return quest_title

	func get_wanted_size() -> Vector2:
		return DS.COMPASS if has_objective() else DS.COMPASS_BARE

	func _refit() -> void:
		_objective_text = ScanmonHUD.fit_text(tracked_title if tracked_active else quest_title, DS.Type.LABEL, OBJECTIVE_MAX_W)

	func _draw() -> void:
		if size.x < 180.0:
			return
		var r := Rect2(Vector2.ZERO, size)
		# Screen-right is clockwise on the ruler; the camera yaw turns the other way.
		var heading: float = -yaw_rad
		if tracked_active:
			DS.draw_compass(self, r, heading, _objective_text, _distance_text, deg_to_rad(tracked_bearing_deg))
			return
		DS.draw_compass(self, r, heading)
		if quest_title.is_empty() or size.y < DS.COMPASS.y:
			return
		# An untracked quest has no bearing, so it gets the same row without the signal marks.
		var row_y: float = DS.COMPASS_BARE.y
		DS.draw_hairline(self, Vector2(1.0, row_y), Vector2(size.x - 1.0, row_y))
		var row := Rect2(12.0, row_y + 1.0, size.x - 24.0, size.y - row_y - 1.0)
		DS.draw_pip(self, Vector2(row.position.x + 4.0, row.get_center().y), 8.0, DS.INK_3)
		DS.draw_text(self, Rect2(row.position.x + 18.0, row.position.y, row.size.x - 18.0, row.size.y), _objective_text, DS.Type.LABEL, DS.INK)


# =============================================================================
# Top-center occupant 2: single alert (world event, invite, raid result)
# =============================================================================
class AlertBanner extends Control:
	signal action_clicked(banner_id: String, action_slot: String, payload: Dictionary)

	var banner_id: String = ""
	var mode_kind: String = "raid"
	var title_text: String = ""
	var subtitle_text: String = ""
	var primary_key: String = ""
	var primary_label: String = ""
	var secondary_key: String = ""
	var secondary_label: String = ""
	var payload: Dictionary = {}

	var _prim_rect: Rect2 = Rect2()
	var _sec_rect: Rect2 = Rect2()
	var _hov_prim: bool = false
	var _hov_sec: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS
		mouse_exited.connect(func():
			_hov_prim = false
			_hov_sec = false
			mouse_default_cursor_shape = Control.CURSOR_ARROW
			queue_redraw()
		)

	func is_active() -> bool:
		return not title_text.is_empty()

	func configure_banner(p_id: String, p_mode: String, p_title: String, p_sub: String, p_pkey: String, p_plbl: String, p_skey: String, p_slbl: String, p_payload: Dictionary) -> void:
		banner_id = p_id
		mode_kind = p_mode.strip_edges().to_lower()
		title_text = p_title.strip_edges().to_upper()
		subtitle_text = p_sub.strip_edges()
		primary_key = p_pkey.strip_edges().to_upper()
		primary_label = p_plbl.strip_edges().to_upper()
		secondary_key = p_skey.strip_edges().to_upper()
		secondary_label = p_slbl.strip_edges().to_upper()
		payload = p_payload.duplicate(true)
		modulate.a = 1.0
		queue_redraw()

	func clear_banner() -> void:
		banner_id = ""
		title_text = ""
		payload = {}
		queue_redraw()

	func get_tone() -> int:
		## Danger for a threat, signal for something you can accept, ally for a win.
		match mode_kind:
			"raid", "danger", "boss":
				return DS.Tone.DANGER
			"victory", "reward":
				return DS.Tone.ALLY
			"pvp", "court", "invite", "quest", "city":
				return DS.Tone.SIGNAL
			_:
				return DS.Tone.NEUTRAL

	func get_glyph() -> String:
		match mode_kind:
			"victory", "reward":
				return "check"
			"pvp", "court", "invite":
				return "target"
			"quest", "city":
				return "arrow_up"
			_:
				return "alert"

	func get_action_line() -> String:
		## Plain words for the ticker echo: label then key, no bracket text.
		var parts := PackedStringArray()
		if not primary_label.is_empty():
			parts.append(("%s %s" % [primary_key, primary_label]).strip_edges())
		if not secondary_label.is_empty():
			parts.append(("%s %s" % [secondary_key, secondary_label]).strip_edges())
		return " · ".join(parts)

	func _gui_input(event: InputEvent) -> void:
		if not is_active():
			return
		if event is InputEventMouseMotion:
			var pt := (event as InputEventMouseMotion).position
			var hp := _prim_rect.has_point(pt)
			var hs := _sec_rect.has_point(pt)
			if hp != _hov_prim or hs != _hov_sec:
				_hov_prim = hp
				_hov_sec = hs
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if (hp or hs) else Control.CURSOR_ARROW
				queue_redraw()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				if _prim_rect.has_point(mb.position):
					action_clicked.emit(banner_id, "primary", payload)
					accept_event()
				elif _sec_rect.has_point(mb.position):
					action_clicked.emit(banner_id, "secondary", payload)
					accept_event()

	func _draw_action(right_x: float, key: String, label: String, hovered: bool, primary: bool) -> Rect2:
		## Keycap plus verb, right aligned. Returns its hit rect.
		var key_sz: Vector2 = DS.keycap_size(key) if not key.is_empty() else Vector2.ZERO
		var lw: float = DS.text_size(label, DS.Type.LABEL).x
		var w: float = 8.0 + key_sz.x + (8.0 if key_sz.x > 0.0 else 0.0) + lw + 8.0
		var r := Rect2(right_x - w, 8.0, w, size.y - 16.0)
		if hovered:
			DS.draw_plate(self, r, DS.PLATE_HI, DS.HAIRLINE_HI)
		var x: float = r.position.x + 8.0
		if key_sz.x > 0.0:
			DS.draw_keycap(self, Rect2(x, (size.y - key_sz.y) * 0.5, key_sz.x, key_sz.y), key, DS.Tone.SIGNAL if primary else DS.Tone.NEUTRAL)
			x += key_sz.x + 8.0
		DS.draw_text(self, Rect2(x, r.position.y, lw + 2.0, r.size.y), label, DS.Type.LABEL, DS.INK)
		return r

	func _draw() -> void:
		if not is_active() or size.x < 160.0:
			return
		var r := Rect2(Vector2.ZERO, size)
		DS.draw_plate(self, r)
		var tile := Rect2(8.0, 8.0, 32.0, 32.0)
		DS.draw_plate(self, tile, DS.tone_color(get_tone()), DS.CLEAR)
		DS.draw_glyph(self, get_glyph(), tile, DS.INK_ON_SIGNAL, 2.0)
		_prim_rect = Rect2()
		_sec_rect = Rect2()
		var right_x: float = size.x - 4.0
		if not secondary_label.is_empty():
			_sec_rect = _draw_action(right_x, secondary_key, secondary_label, _hov_sec, false)
			right_x = _sec_rect.position.x
		if not primary_label.is_empty():
			_prim_rect = _draw_action(right_x, primary_key, primary_label, _hov_prim, true)
			right_x = _prim_rect.position.x
		var x0: float = tile.end.x + 12.0
		var text_w: float = maxf(60.0, right_x - 8.0 - x0)
		if subtitle_text.is_empty():
			DS.draw_text(self, Rect2(x0, 0.0, text_w, size.y), ScanmonHUD.fit_text(title_text, DS.Type.LABEL, text_w), DS.Type.LABEL, DS.INK)
		else:
			DS.draw_text(self, Rect2(x0, 6.0, text_w, 18.0), ScanmonHUD.fit_text(title_text, DS.Type.LABEL, text_w), DS.Type.LABEL, DS.INK)
			DS.draw_text(self, Rect2(x0, 24.0, text_w, 18.0), ScanmonHUD.fit_text(subtitle_text, DS.Type.BODY, text_w), DS.Type.BODY, DS.INK_2)


# =============================================================================
# Top-center occupant 1: encounter header (Kaiju boss, or the duel rival)
# One band: name, HP, break gauge, and for a boss its weakpoints.
# =============================================================================
class EncounterHeader extends Control:
	signal weakpoint_pressed(weakpoint_id: String)

	var kind: String = "boss"  # "boss" | "rival"
	var display_name: String = ""
	var subtitle: String = ""
	var hp: float = 0.0
	var hp_max: float = 1.0
	var poise: float = 0.0
	var poise_max: float = 1.0
	var staggered: bool = false
	var stagger_remaining_s: float = 0.0
	var stagger_total_s: float = 4.5
	var allies_on_field: int = 0
	var chain_count: int = 0
	var weakpoints: Array[Dictionary] = []
	var active_weakpoint_id: String = ""
	var status_tags: Array[String] = []

	var _hp_text: String = ""
	var _name_text: String = ""
	var _tag_text: String = ""
	var _part_names: PackedStringArray = PackedStringArray()
	var _part_ratios: PackedFloat32Array = PackedFloat32Array()
	var _exposed_mask: int = 0
	var _selected_part: int = -1
	var _ghost: float = -1.0
	var _ghost_hold: float = 0.0
	var _ghost_rate: float = 1.0
	var _hover_wp: int = -1

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS
		set_process(false)
		mouse_exited.connect(func():
			if _hover_wp != -1:
				_hover_wp = -1
				mouse_default_cursor_shape = Control.CURSOR_ARROW
				queue_redraw()
		)

	func stop_animation() -> void:
		_ghost = -1.0
		set_process(false)

	func has_parts() -> bool:
		return kind == "boss" and not weakpoints.is_empty()

	func get_wanted_size() -> Vector2:
		return DS.BOSS_HEADER if has_parts() else DS.BOSS_HEADER_BARE

	func _set_hp(n_hp: float, n_max: float, snap: bool) -> void:
		var prev_r: float = clampf(hp / maxf(hp_max, 1.0), 0.0, 1.0)
		hp_max = maxf(n_max, 1.0)
		hp = clampf(n_hp, 0.0, hp_max)
		_hp_text = "%d/%d" % [int(round(hp)), int(round(hp_max))]
		var new_r: float = hp / hp_max
		if snap or not visible:
			# A new subject, or a hidden header: no damage ghost to play.
			stop_animation()
		elif new_r < prev_r:
			_ghost = maxf(_ghost, prev_r)
			_ghost_hold = DS.T_GHOST_HOLD
			_ghost_rate = maxf(0.05, (_ghost - new_r) / DS.T_SLOW)
			set_process(true)
		elif new_r >= _ghost:
			_ghost = -1.0

	func set_boss_state(state: Dictionary) -> void:
		var name_n: String = String(state.get("display_name", "")).to_upper()
		var is_new: bool = kind != "boss" or name_n != display_name
		kind = "boss"
		display_name = name_n
		subtitle = ""
		_set_hp(float(state.get("hp", 0)), float(state.get("max_hp", 1)), is_new)
		poise_max = maxf(float(state.get("max_poise", 1)), 1.0)
		poise = clampf(float(state.get("poise", 0)), 0.0, poise_max)
		staggered = bool(state.get("staggered", false))
		stagger_remaining_s = float(state.get("stagger_remaining_s", 0.0))
		stagger_total_s = maxf(float(state.get("stagger_total_s", 4.5)), 0.1)
		allies_on_field = int(state.get("allies_on_field", 0))
		chain_count = int(state.get("coop_chain_count", 0))
		active_weakpoint_id = String(state.get("active_weakpoint_id", ""))
		weakpoints.clear()
		var raw: Variant = state.get("weakpoints", [])
		if typeof(raw) == TYPE_ARRAY:
			for wp_v in (raw as Array):
				if typeof(wp_v) == TYPE_DICTIONARY:
					var wp: Dictionary = wp_v
					weakpoints.append({
						"id": String(wp.get("id", "")),
						"label": String(wp.get("short_label", wp.get("label", "PART"))).to_upper(),
						"hp": int(wp.get("hp", 0)),
						"max_hp": maxi(1, int(wp.get("max_hp", 1))),
						"broken": bool(wp.get("broken", false)),
					})
		status_tags.clear()
		_compose()

	func set_rival_state(r_name: String, r_sub: String, coh: float, coh_max: float, poi: float, poi_max: float, stag: bool) -> void:
		var name_n: String = r_name.strip_edges().to_upper()
		var is_new: bool = kind != "rival" or name_n != display_name
		kind = "rival"
		display_name = name_n
		subtitle = r_sub.strip_edges().to_upper()
		_set_hp(coh, coh_max, is_new)
		poise_max = maxf(poi_max, 1.0)
		poise = clampf(poi, 0.0, poise_max)
		staggered = stag
		stagger_remaining_s = 0.0
		allies_on_field = 0
		chain_count = 0
		weakpoints.clear()
		active_weakpoint_id = ""
		_compose()

	func set_status_tags(tags: Array) -> void:
		status_tags.clear()
		for t in tags:
			var ts := String(t).strip_edges().to_upper()
			if not ts.is_empty():
				status_tags.append(ts)
		_compose()

	func get_weakpoint_ids() -> Array:
		var out: Array = []
		for wp in weakpoints:
			out.append(String(wp["id"]))
		return out

	func press_weakpoint(idx: int) -> void:
		if idx < 0 or idx >= weakpoints.size():
			return
		var wp: Dictionary = weakpoints[idx]
		if bool(wp["broken"]) or String(wp["id"]).is_empty():
			return
		weakpoint_pressed.emit(String(wp["id"]))

	func get_display_strings() -> Dictionary:
		var state_s: String = ""
		if staggered:
			state_s = ("BREAK 2X %.1f S" % stagger_remaining_s) if kind == "boss" else "STAGGERED"
		return {
			"name": display_name,
			"hp": _hp_text,
			"allies": ("%d %s" % [allies_on_field, "ALLY" if allies_on_field == 1 else "ALLIES"]) if allies_on_field > 0 else "",
			"chain": ("CHAIN %d" % chain_count) if chain_count > 0 else "",
			"state": state_s,
			"subtitle": subtitle,
			"tag": _tag_text,
		}

	func _compose() -> void:
		## Everything _draw needs, built once per state change.
		var strs: Dictionary = get_display_strings()
		var ctx := PackedStringArray()
		for key in ["state", "subtitle", "allies", "chain"]:
			if not String(strs[key]).is_empty():
				ctx.append(String(strs[key]))
		for tg in status_tags:
			if ctx.size() < 3:
				ctx.append(tg)
		if ctx.is_empty() and kind == "boss":
			ctx.append("KAIJU RAID")
		# Name first, then as many context words as the row holds: whole items, never half a word.
		var row_w: float = DS.BOSS_HEADER.x - 24.0 - DS.text_size(_hp_text, DS.Type.NUM).x - 12.0
		_name_text = ScanmonHUD.fit_text(display_name, DS.Type.LABEL, row_w)
		var tag_w: float = row_w - DS.text_size(_name_text, DS.Type.LABEL).x - 12.0
		_tag_text = " · ".join(ctx)
		while ctx.size() > 1 and DS.text_size(_tag_text, DS.Type.CAPTION).x > tag_w:
			ctx.remove_at(ctx.size() - 1)
			_tag_text = " · ".join(ctx)
		_tag_text = ScanmonHUD.fit_text(_tag_text, DS.Type.CAPTION, tag_w)
		_part_names = PackedStringArray()
		_part_ratios = PackedFloat32Array()
		_exposed_mask = 0
		_selected_part = -1
		if has_parts():
			for i in range(weakpoints.size()):
				var wp: Dictionary = weakpoints[i]
				var broken: bool = bool(wp["broken"])
				_part_names.append(String(wp["label"]))
				_part_ratios.append(0.0 if broken else clampf(float(wp["hp"]) / float(wp["max_hp"]), 0.0, 1.0))
				if not broken and staggered:
					# The break window exposes every part that still stands.
					_exposed_mask |= (1 << i)
				if not broken and String(wp["id"]) == active_weakpoint_id:
					_selected_part = i
		queue_redraw()

	func _part_rect(idx: int) -> Rect2:
		## Hit and label area of one weakpoint: its segment plus the name under it.
		var seg: Rect2 = DS.segment_rect(Rect2(12.0, 58.0, size.x - 24.0, 6.0), idx, weakpoints.size())
		return Rect2(seg.position.x, 54.0, seg.size.x, 30.0)

	func _part_at(pt: Vector2) -> int:
		if not has_parts() or size.y < DS.BOSS_HEADER.y:
			return -1
		for i in range(weakpoints.size()):
			if _part_rect(i).has_point(pt):
				return i
		return -1

	func _process(delta: float) -> void:
		if _ghost < 0.0:
			set_process(false)
			return
		var target_r: float = clampf(hp / maxf(hp_max, 1.0), 0.0, 1.0)
		if _ghost_hold > 0.0:
			_ghost_hold -= delta
		elif _ghost > target_r + 0.002:
			_ghost = maxf(target_r, _ghost - delta * _ghost_rate)
			queue_redraw()
		else:
			_ghost = -1.0
			queue_redraw()
			set_process(false)

	func _gui_input(event: InputEvent) -> void:
		if not has_parts():
			return
		if event is InputEventMouseMotion:
			var hov: int = _part_at((event as InputEventMouseMotion).position)
			if hov != _hover_wp:
				_hover_wp = hov
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hov >= 0 else Control.CURSOR_ARROW
				queue_redraw()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				var hit: int = _part_at(mb.position)
				if hit >= 0:
					press_weakpoint(hit)
					accept_event()

	func _draw() -> void:
		if size.x < 200.0 or display_name.is_empty():
			return
		var r := Rect2(Vector2.ZERO, size)
		var hp_r: float = clampf(hp / maxf(hp_max, 1.0), 0.0, 1.0)
		var brk_r: float = clampf(poise / maxf(poise_max, 1.0), 0.0, 1.0)
		if staggered and kind == "boss":
			brk_r = clampf(stagger_remaining_s / stagger_total_s, 0.0, 1.0)
		DS.draw_boss_header(self, r, _name_text, _tag_text, hp_r, _hp_text, brk_r, _part_names, _part_ratios, _exposed_mask, _ghost)
		if not has_parts() or size.y < DS.BOSS_HEADER.y:
			return
		# Selection is a signal underline under the targeted part. Hover only lifts the hairline.
		if _selected_part >= 0:
			DS.draw_underline(self, _part_rect(_selected_part))
		if _hover_wp >= 0 and _hover_wp != _selected_part:
			DS.draw_underline(self, _part_rect(_hover_wp), DS.HAIRLINE_HI, 1.0)


# =============================================================================
# Bottom-left: the one ticker line (where you are, or the latest event)
# =============================================================================
class EventTicker extends Control:
	var message: String = ""
	var value_text: String = ""
	var location_text: String = ""
	var _line: String = ""
	var _is_event: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func set_location(loc: String) -> void:
		var clean := loc.strip_edges().to_upper()
		if clean == location_text:
			return
		location_text = clean
		if not _is_event:
			_compose()

	func show_message(msg: String, value: String = "") -> void:
		message = msg.strip_edges().to_upper()
		value_text = value.strip_edges().to_upper()
		_is_event = not message.is_empty()
		modulate.a = 1.0
		_compose()

	func clear_message() -> void:
		message = ""
		value_text = ""
		_is_event = false
		modulate.a = 1.0
		_compose()

	func is_event() -> bool:
		return _is_event

	func get_line() -> String:
		return _line

	func _compose() -> void:
		var raw: String = location_text
		if _is_event:
			raw = message if value_text.is_empty() else "%s · %s" % [message, value_text]
		_line = ScanmonHUD.fit_text(raw, DS.Type.CAPTION, DS.TICKER_MAX.x - 36.0)
		visible = not _line.is_empty()
		queue_redraw()

	func get_wanted_width() -> float:
		return minf(DS.TICKER_MAX.x, ScanmonHUD.snap4(DS.text_size(_line, DS.Type.CAPTION).x + 36.0))

	func _draw() -> void:
		if _line.is_empty() or size.x < 40.0:
			return
		DS.draw_plate(self, Rect2(Vector2.ZERO, size))
		DS.draw_pip(self, Vector2(13.0, size.y * 0.5), 6.0, DS.INK if _is_event else DS.INK_3)
		DS.draw_text(self, Rect2(24.0, 0.0, size.x - 34.0, size.y), _line, DS.Type.CAPTION, DS.INK if _is_event else DS.INK_2)


# =============================================================================
# Bottom-center: dock tile. Actions are 64 x 72; the PLAY AS swap is the wide tile of the family.
# =============================================================================
class DockTile extends Control:
	signal pressed

	var tile_kind: String = "action"  # "action" | "mode_switch"
	var label_text: String = ""
	var key_text: String = ""
	var kicker_text: String = ""
	var title_text: String = ""
	var icon_kind: String = ""
	var portrait_tex: Texture2D = null
	var wide: bool = false
	var recommended: bool = false
	var cooldown_ratio: float = 0.0
	var cooldown_text: String = ""
	var show_keycap: bool = true
	var control_mode: String = "trainer"

	var _band_text: String = ""
	var _hovered: bool = false
	var _pressed_down: bool = false
	var _settle_frames: int = 0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		set_process(false)
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			_pressed_down = false
			queue_redraw()
		)

	func get_shape_id() -> String:
		return "tile"

	func get_wanted_size() -> Vector2:
		return DS.DOCK_SWAP_TILE if wide else DS.DOCK_TILE

	func get_band_text() -> String:
		## The caption as drawn (label_text keeps the full name).
		return title_text if wide else _band_text

	func configure_tile(p_kind: String, p_label: String, p_key: String, p_icon: String, p_kicker: String = "", p_portrait: Texture2D = null, p_wide: bool = false, p_title: String = "", p_tip: String = "") -> void:
		var n_label: String = p_label.strip_edges().to_upper()
		var n_key: String = p_key.strip_edges().to_upper()
		if p_kind == tile_kind and n_label == label_text and n_key == key_text and p_icon == icon_kind and p_kicker == kicker_text and p_portrait == portrait_tex and p_wide == wide and p_title == title_text:
			return
		tile_kind = p_kind
		label_text = n_label
		key_text = n_key
		icon_kind = p_icon
		kicker_text = p_kicker
		title_text = p_title
		wide = p_wide
		_band_text = ScanmonHUD.dock_label(label_text)
		if p_portrait != portrait_tex and p_portrait != null:
			_settle_frames = 18
			set_process(true)
		portrait_tex = p_portrait
		tooltip_text = p_tip if not p_tip.is_empty() else ("%s %s" % [kicker_text, label_text]).strip_edges()
		queue_redraw()

	func set_cooldown_ratio(r: float, seconds_left: float = -1.0) -> void:
		var clamped := clampf(r, 0.0, 1.0)
		var n_text: String = ""
		if clamped > 0.002 and seconds_left >= 0.05:
			n_text = str(int(ceilf(seconds_left)))
		if absf(clamped - cooldown_ratio) > 0.002 or n_text != cooldown_text:
			cooldown_ratio = clamped
			cooldown_text = n_text
			queue_redraw()

	func set_recommended(on: bool) -> void:
		if recommended != on:
			recommended = on
			queue_redraw()

	func set_show_keycap(show: bool) -> void:
		if show_keycap != show:
			show_keycap = show
			queue_redraw()

	func get_state() -> int:
		var s: int = 0
		if recommended:
			s |= DS.DOCK_ACTIVE
		if _hovered:
			s |= DS.DOCK_HOVER
		if _pressed_down:
			s |= DS.DOCK_PRESSED
		return s

	func _process(_delta: float) -> void:
		if _settle_frames > 0:
			_settle_frames -= 1
			queue_redraw()
		else:
			set_process(false)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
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
		if size.x < 32.0 or size.y < 32.0:
			return
		var r := Rect2(Vector2.ZERO, size)
		var state: int = get_state()
		var key_s: String = key_text if show_keycap else ""
		if wide:
			DS.draw_dock_swap_tile(self, r, key_s, kicker_text, title_text, portrait_tex, state)
			if portrait_tex == null:
				DS.draw_glyph(self, "swap", Rect2(24.0, 24.0, 24.0, 24.0), DS.INK_2, 2.0)
			return
		DS.draw_dock_tile(self, r, key_s, _band_text, state, cooldown_ratio, cooldown_text)
		var icon_rect: Rect2 = DS.dock_tile_icon_rect(r)
		var col: Color = DS.dock_icon_color(state, cooldown_ratio)
		if ScanmonHUD.DOCK_GLYPHS.has(icon_kind):
			DS.draw_glyph(self, icon_kind, icon_rect, col, 2.0)
		elif not icon_kind.is_empty():
			# A move's channel mark is content drawn inside the tile.
			UIKit.draw_channel_icon(self, icon_kind, icon_rect.get_center(), 9.0, col)


class ActionDock extends Control:
	## Holds the dock tiles. Layout is done by the HUD; this only tracks mode and keycaps.
	var tiles: Array[DockTile] = []
	var _touch_mode: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_touch_mode(enabled: bool) -> void:
		_touch_mode = enabled
		for t in tiles:
			t.set_show_keycap(not enabled)

	func is_touch_mode() -> bool:
		return _touch_mode

	func is_desktop_bottom_center_dock() -> bool:
		return not _touch_mode

	func are_keycaps_visible() -> bool:
		for t in tiles:
			if t.show_keycap:
				return true
		return false

	func get_visible_tiles() -> Array:
		var out: Array = []
		for t in tiles:
			if t.visible:
				out.append(t)
		return out

	func get_wanted_width() -> float:
		var w: float = 0.0
		var n: int = 0
		for t in tiles:
			if t.visible:
				w += t.get_wanted_size().x
				n += 1
		return w + float(maxi(0, n - 1)) * float(DS.DOCK_GAP)


# =============================================================================
# Bottom-center: sprint stamina gauge (shown only while draining or recharging)
# =============================================================================
class StaminaMeter extends Control:
	var stamina_ratio: float = 1.0
	var is_sprinting: bool = false
	var is_exhausted: bool = false
	var _display_alpha: float = 0.0
	var _hold_timer: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		modulate.a = 0.0
		set_process(false)

	func set_stamina_state(current: float, max_val: float, sprinting: bool, exhausted: bool) -> void:
		var n_ratio: float = clampf(current / maxf(max_val, 1.0), 0.0, 1.0)
		var changed: bool = absf(n_ratio - stamina_ratio) > 0.002 or sprinting != is_sprinting or exhausted != is_exhausted
		stamina_ratio = n_ratio
		is_sprinting = sprinting
		is_exhausted = exhausted
		if is_sprinting or is_exhausted or stamina_ratio < 0.995:
			_hold_timer = 0.45
			if _display_alpha < 0.05:
				_display_alpha = 0.25
				modulate.a = _display_alpha
			set_process(true)
		if changed:
			queue_redraw()

	func get_display_alpha() -> float:
		return _display_alpha

	func is_showing() -> bool:
		return _display_alpha > 0.015

	func _process(delta: float) -> void:
		var draining: bool = is_sprinting or is_exhausted or stamina_ratio < 0.995
		if not draining and _hold_timer > 0.0:
			_hold_timer = maxf(0.0, _hold_timer - delta)
		var target_a: float = 1.0 if (draining or _hold_timer > 0.0) else 0.0
		if absf(_display_alpha - target_a) > 0.005:
			_display_alpha = move_toward(_display_alpha, target_a, delta / DS.T_BASE)
			modulate.a = _display_alpha
		elif target_a <= 0.0:
			_display_alpha = 0.0
			modulate.a = 0.0
			set_process(false)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		DS.draw_plate(self, r)
		DS.draw_bar(self, Rect2(4.0, 4.0, size.x - 8.0, size.y - 8.0), stamina_ratio, DS.SEM_BREAK if is_exhausted else DS.INK)


# =============================================================================
# Bottom-right: the one contextual prompt, beside the companion
# =============================================================================
class ContextPrompt extends Control:
	signal prompt_clicked(action_id: String)

	const SPEAKER_H: float = 16.0

	var prompt_text: String = ""
	var keycap_text: String = ""
	var action_id: String = ""
	var speaker_text: String = ""
	var _shown_text: String = ""
	var _text_w: float = 0.0
	var _lines: int = 1
	var _hovered: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		visible = false
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			queue_redraw()
		)

	func configure_prompt(p_text: String, p_keycap: String, p_action: String, p_speaker: String = "") -> void:
		prompt_text = p_text.strip_edges()
		keycap_text = p_keycap.strip_edges().to_upper()
		action_id = p_action
		speaker_text = p_speaker.strip_edges().to_upper()
		modulate.a = 1.0
		queue_redraw()

	func get_text_left() -> float:
		if keycap_text.is_empty():
			return ScanmonHUD.PROMPT_PAD
		return ScanmonHUD.PROMPT_PAD + DS.keycap_size(keycap_text).x + ScanmonHUD.PROMPT_PAD

	func measure(max_w: float) -> Vector2:
		## Wanted size within max_w: one line when it fits, else wrapped to two lines at most.
		var f: Font = DS.type_font(DS.Type.LABEL)
		var line_h: float = ceilf(f.get_height(DS.type_size(DS.Type.LABEL)))
		var left: float = get_text_left()
		var avail: float = maxf(40.0, max_w - left - ScanmonHUD.PROMPT_PAD)
		var one_w: float = DS.text_size(prompt_text, DS.Type.LABEL).x
		_lines = 1 if one_w <= avail else 2
		_text_w = minf(one_w, avail) if _lines == 1 else avail
		_shown_text = prompt_text if _lines == 1 else ScanmonHUD.clamp_lines(prompt_text, DS.Type.LABEL, _text_w, 2)
		var h: float = 16.0 + float(_lines) * line_h + (SPEAKER_H if not speaker_text.is_empty() else 0.0)
		return Vector2(ScanmonHUD.snap4(left + _text_w + ScanmonHUD.PROMPT_PAD), minf(DS.PROMPT_MAX.y, ScanmonHUD.snap4(maxf(h, 36.0))))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				prompt_clicked.emit(action_id)
				accept_event()

	func _draw() -> void:
		if prompt_text.is_empty() or size.x < 60.0:
			return
		var r := Rect2(Vector2.ZERO, size)
		DS.draw_plate(self, r, DS.PLATE_HI if _hovered else DS.PLATE, DS.HAIRLINE_HI if _hovered else DS.HAIRLINE)
		if not keycap_text.is_empty():
			var key_sz: Vector2 = DS.keycap_size(keycap_text)
			DS.draw_keycap(self, Rect2(ScanmonHUD.PROMPT_PAD, (size.y - key_sz.y) * 0.5, key_sz.x, key_sz.y), keycap_text)
		var left: float = get_text_left()
		var f: Font = DS.type_font(DS.Type.LABEL)
		var px: int = DS.type_size(DS.Type.LABEL)
		var line_h: float = ceilf(f.get_height(px))
		var block_h: float = float(_lines) * line_h + (SPEAKER_H if not speaker_text.is_empty() else 0.0)
		var y: float = roundf((size.y - block_h) * 0.5)
		if not speaker_text.is_empty():
			DS.draw_text(self, Rect2(left, y, size.x - left - ScanmonHUD.PROMPT_PAD, SPEAKER_H), speaker_text, DS.Type.CAPTION, DS.SIGNAL)
			y += SPEAKER_H
		if _lines == 1:
			DS.draw_text(self, Rect2(left, y, size.x - left - ScanmonHUD.PROMPT_PAD + 2.0, line_h), _shown_text, DS.Type.LABEL, DS.INK)
		else:
			draw_multiline_string(f, Vector2(left, y + f.get_ascent(px)), _shown_text, HORIZONTAL_ALIGNMENT_LEFT, _text_w + 2.0, px, 2, DS.INK)


# =============================================================================
# On-demand panel: origin swatch card (inspect toggle)
# =============================================================================
class OriginSwatchPanel extends Control:
	var origin_text: String = ""
	var material_text: String = ""
	var quirk_text: String = ""
	var swatches: Array[Color] = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func configure(p_origin: String, p_material: String, p_quirk: String, p_swatches: Array[Color]) -> void:
		origin_text = p_origin
		material_text = p_material.to_upper()
		quirk_text = p_quirk
		swatches = p_swatches
		queue_redraw()

	func _draw() -> void:
		var pad: float = float(DS.SPACE_LG)
		var w: float = size.x - pad * 2.0
		DS.draw_plate(self, Rect2(Vector2.ZERO, size), DS.PANEL)
		DS.draw_text(self, Rect2(pad, 12.0, w, 16.0), "MATERIAL ORIGIN", DS.Type.CAPTION, DS.INK_3)
		DS.draw_text(self, Rect2(pad, 30.0, w, 24.0), ScanmonHUD.fit_text(origin_text, DS.Type.HEADING, w), DS.Type.HEADING, DS.INK)
		# The scanned object's own pigments, as content swatches.
		var n: int = mini(swatches.size(), 4)
		for i in range(n):
			draw_rect(Rect2(pad + float(i) * 12.0, 64.0, 8.0, 8.0), swatches[i], true)
		var mat_x: float = pad + float(n) * 12.0 + (8.0 if n > 0 else 0.0)
		DS.draw_text(self, Rect2(mat_x, 58.0, size.x - pad - mat_x, 20.0), material_text, DS.Type.CAPTION, DS.INK_2)
		if not quirk_text.is_empty():
			var f: Font = DS.type_font(DS.Type.BODY)
			var px: int = DS.type_size(DS.Type.BODY)
			draw_multiline_string(f, Vector2(pad, 88.0 + f.get_ascent(px)), ScanmonHUD.clamp_lines(quirk_text, DS.Type.BODY, w, 2), HORIZONTAL_ALIGNMENT_LEFT, w, px, 2, DS.INK_2)


# =============================================================================
# ScanmonHUD root state
# =============================================================================
var _control_mode: String = "trainer"  # "trainer" | "synchro"
var _active_district_label: String = "WASHINGTON SQUARE · NYC"
var _room_peer_count: int = 0
var _room_code_label: String = ""
var _time_label: String = "NOON"
var _desktop_hints_allowed: bool = true
var _touch_mode: bool = false
var _reserve_open: bool = false

var _roster_blueprints: Array = []
var _active_roster_idx: int = 0
var _squad_entries: Array[Dictionary] = []

var _cached_synchro_moves: Array[Dictionary] = [
	{"name": "RIM BASH", "channel": "Kinetic"},
	{"name": "SCALD POUR", "channel": "Fluid"},
	{"name": "HANDLE VAULT", "channel": "Kinetic"},
	{"name": "KILN SURGE", "channel": "Thermal"},
]

var _hud_root: Control = null
var _vp_override: Vector2 = Vector2.ZERO
var _zone_rects: Dictionary = {}

# Top-left
var _squad_cards: Array[SquadCard] = []
var _reserve_chip: SquadChip = null
var _reserve_drawer: PlatePanel = null
var _reserve_scroll: ScrollContainer = null
var _reserve_list: VBoxContainer = null

# Top-center (exactly one visible)
var _encounter: EncounterHeader = null
var _alert: AlertBanner = null
var _compass: CompassObjective = null
var _top_occupant: String = "compass"
var _boss_active: bool = false
var _rival_visible: bool = false
var _alert_timer: float = 0.0
var _rival_cache: Dictionary = {"name": "", "sub": "", "coh": 1.0, "coh_max": 1.0, "poi": 1.0, "poi_max": 1.0, "stag": false}
var _rival_tags: Array = []

# Bottom-left
var _ticker: EventTicker = null
var _ticker_timer: float = 0.0

# Bottom-center
var _dock: ActionDock = null
var _tile_basic: DockTile = null
var _tile_core1: DockTile = null
var _tile_core2: DockTile = null
var _tile_sig: DockTile = null
var _tile_switch: DockTile = null
var _stamina_meter: StaminaMeter = null
var _stamina_was_showing: bool = false
var _combat_engaged: bool = false

# Bottom-right
var _companion_zone: Control = null
var _lumi_widget: CompanionWidgetCls = null
var _prompt: ContextPrompt = null
var _prompt_interact: Dictionary = {}
var _prompt_interact_raw: String = ""
var _prompt_lumi: Dictionary = {}
var _prompt_lumi_timer: float = 0.0
var _interact_focus_active: bool = false

# On-demand panel
var _swatch_panel: OriginSwatchPanel = null


func configure_theme(_theme: Dictionary) -> void:
	_build_ui()


func _free_children_sync(parent: Node) -> void:
	if parent == null:
		return
	while parent.get_child_count() > 0:
		var ch := parent.get_child(0)
		parent.remove_child(ch)
		ch.free()


func _build_ui() -> void:
	UIKit.ensure_fonts()
	_free_children_sync(self)
	_squad_cards.clear()

	var root := Control.new()
	root.name = "HUDRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_hud_root = root
	root.resized.connect(_relayout)

	# --- Top-left: squad ---
	for i in range(3):
		var card := SquadCard.new()
		card.name = "SquadCard_%d" % (i + 1)
		var s_idx: int = i
		card.pressed.connect(func(): _on_squad_card_clicked(s_idx))
		root.add_child(card)
		_squad_cards.append(card)

	_reserve_chip = SquadChip.new()
	_reserve_chip.name = "ReserveChip"
	_reserve_chip.pressed.connect(_on_reserve_chip_pressed)
	root.add_child(_reserve_chip)

	_reserve_drawer = PlatePanel.new()
	_reserve_drawer.name = "ReserveDrawer"
	_reserve_drawer.visible = false
	root.add_child(_reserve_drawer)

	_reserve_scroll = ScrollContainer.new()
	_reserve_scroll.name = "ReserveScroll"
	_reserve_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_reserve_drawer.add_child(_reserve_scroll)

	_reserve_list = VBoxContainer.new()
	_reserve_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reserve_list.add_theme_constant_override("separation", 0)
	_reserve_scroll.add_child(_reserve_list)

	# --- Top-center: one slot, three possible occupants ---
	_compass = CompassObjective.new()
	_compass.name = "CompassObjective"
	root.add_child(_compass)

	_alert = AlertBanner.new()
	_alert.name = "AlertBanner"
	_alert.visible = false
	_alert.action_clicked.connect(func(bid: String, slot_s: String, pl: Dictionary):
		priority_banner_action.emit(bid, slot_s, pl)
	)
	root.add_child(_alert)

	_encounter = EncounterHeader.new()
	_encounter.name = "EncounterHeader"
	_encounter.visible = false
	_encounter.weakpoint_pressed.connect(func(wid: String): boss_weakpoint_selected.emit(wid))
	root.add_child(_encounter)

	# --- Bottom-left: ticker ---
	_ticker = EventTicker.new()
	_ticker.name = "EventTicker"
	root.add_child(_ticker)

	# --- Bottom-center: action dock ---
	_dock = ActionDock.new()
	_dock.name = "ActionDock"
	root.add_child(_dock)

	_tile_basic = _make_tile("DockTileBasic", _on_tile_basic_pressed)
	_tile_core1 = _make_tile("DockTileCore1", _on_tile_core1_pressed)
	_tile_core2 = _make_tile("DockTileCore2", _on_tile_core2_pressed)
	_tile_sig = _make_tile("DockTileSignature", _on_tile_sig_pressed)
	_tile_switch = _make_tile("DockTileModeSwitch", func(): toggle_control_mode_pressed.emit())
	_dock.tiles = [_tile_basic, _tile_core1, _tile_core2, _tile_sig, _tile_switch]

	_stamina_meter = StaminaMeter.new()
	_stamina_meter.name = "StaminaMeter"
	root.add_child(_stamina_meter)

	# --- Bottom-right: companion plus one contextual prompt ---
	_companion_zone = Control.new()
	_companion_zone.name = "CompanionZone"
	_companion_zone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_companion_zone)

	_prompt = ContextPrompt.new()
	_prompt.name = "ContextPrompt"
	_prompt.prompt_clicked.connect(func(aid: String):
		if not aid.is_empty():
			companion_whisper_action.emit(aid)
		else:
			open_director_pressed.emit("activities")
	)
	_companion_zone.add_child(_prompt)

	_lumi_widget = CompanionWidgetCls.new()
	_lumi_widget.name = "LumiOpticalCompanion"
	_lumi_widget.companion_clicked.connect(func(): open_director_pressed.emit("activities"))
	_companion_zone.add_child(_lumi_widget)

	# --- On-demand: origin swatch card ---
	_swatch_panel = OriginSwatchPanel.new()
	_swatch_panel.name = "OriginSwatchPanel"
	root.add_child(_swatch_panel)

	set_process(false)
	_refresh_ticker_location()
	_rebuild_squad_from_roster()
	_apply_control_mode_tiles()
	set_touch_mode(_touch_mode)


func _make_tile(tile_name: String, on_pressed: Callable) -> DockTile:
	var t := DockTile.new()
	t.name = tile_name
	t.pressed.connect(on_pressed)
	_dock.add_child(t)
	return t


# =============================================================================
# Layout: every zone rect is computed here, by hand, inside ScanmonDS.hud_zone_rects
# =============================================================================

func _vp_size() -> Vector2:
	if _vp_override.x > 100.0 and _vp_override.y > 100.0:
		return _vp_override
	if _hud_root != null and _hud_root.size.x > 100.0 and _hud_root.size.y > 100.0:
		return _hud_root.size
	if is_inside_tree() and get_viewport() != null:
		var live := get_viewport().get_visible_rect().size
		if live.x > 100.0 and live.y > 100.0:
			return live
	return Vector2(1280.0, 800.0)


func apply_layout_for_viewport(vp_size: Vector2) -> void:
	## Lays the HUD out for an explicit viewport size. Vector2.ZERO returns to the live viewport.
	_vp_override = vp_size
	_relayout()


static func _place(ctrl: Control, r: Rect2) -> void:
	ctrl.position = r.position
	ctrl.size = r.size


func _relayout() -> void:
	if _hud_root == null or _dock == null:
		return
	var vp: Vector2 = _vp_size()
	var mx: float = safe_margin_x(vp.x)
	var my: float = float(DS.MARGIN)
	var zones: Dictionary = {
		"top_left": [], "top_center": [], "bottom_left": [], "bottom_center": [], "bottom_right": [], "world": [], "panels": [],
	}

	# --- Top-left: squad cards, then the reserve chip ---
	var y: float = my
	for card in _squad_cards:
		if not card.visible:
			continue
		var r_card := Rect2(mx, y, DS.SQUAD_CARD.x, DS.SQUAD_CARD.y)
		_place(card, r_card)
		zones["top_left"].append(r_card)
		y += DS.SQUAD_CARD.y + float(DS.SQUAD_GAP)
	if _reserve_chip.visible:
		var r_chip := Rect2(mx, y, minf(DS.SQUAD_CARD.x, _reserve_chip.get_wanted_width()), float(DS.CHIP_H))
		_place(_reserve_chip, r_chip)
		zones["top_left"].append(r_chip)
		y += float(DS.CHIP_H) + float(DS.SQUAD_GAP)
	if _reserve_drawer.visible:
		var rows: int = clampi(_reserve_list.get_child_count(), 1, RESERVE_VISIBLE_ROWS)
		var r_drawer := Rect2(mx, y, DS.SQUAD_CARD.x, float(rows) * float(DS.ROW_H) + DRAWER_PAD * 2.0)
		_place(_reserve_drawer, r_drawer)
		_place(_reserve_scroll, Rect2(DRAWER_PAD, DRAWER_PAD, r_drawer.size.x - DRAWER_PAD * 2.0, r_drawer.size.y - DRAWER_PAD * 2.0))
		zones["top_left"].append(r_drawer)

	# --- Top-center: the single occupant ---
	var occ_ctrl: Control = _compass
	var occ_size: Vector2 = _compass.get_wanted_size()
	match _top_occupant:
		"boss", "rival":
			occ_ctrl = _encounter
			occ_size = _encounter.get_wanted_size()
		"alert":
			occ_ctrl = _alert
			occ_size = DS.ALERT
	var slot_w: float = maxf(240.0, vp.x - 2.0 * (mx + DS.SQUAD_CARD.x + ZONE_GAP))
	occ_size.x = minf(occ_size.x, slot_w)
	var r_top := Rect2(roundf((vp.x - occ_size.x) * 0.5), my, occ_size.x, occ_size.y)
	_place(occ_ctrl, r_top)
	zones["top_center"].append(r_top)

	# --- Bottom row: ticker, dock, companion ---
	var tiles: Array = _dock.get_visible_tiles()
	var dock_w: float = _dock.get_wanted_width()
	var bottom: Dictionary = compute_bottom_layout(vp, dock_w, _touch_mode, _wanted_prompt_size(vp, dock_w))
	var r_dock: Rect2 = bottom["dock"]
	_place(_dock, r_dock)
	var tile_x: float = 0.0
	for t_v in tiles:
		var tile: DockTile = t_v
		var t_size: Vector2 = tile.get_wanted_size()
		_place(tile, Rect2(tile_x, 0.0, t_size.x, t_size.y))
		tile_x += t_size.x + float(DS.DOCK_GAP)
	if not tiles.is_empty():
		zones["bottom_center"].append(r_dock)
	var r_stam := Rect2(roundf(r_dock.get_center().x - STAMINA_SIZE.x * 0.5), r_dock.position.y - STAMINA_SIZE.y - STAMINA_GAP, STAMINA_SIZE.x, STAMINA_SIZE.y)
	_place(_stamina_meter, r_stam)
	_stamina_meter.visible = not _touch_mode
	if _stamina_meter.visible and _stamina_meter.is_showing():
		zones["bottom_center"].append(r_stam)

	_companion_zone.visible = not _touch_mode
	_place(_companion_zone, Rect2(Vector2.ZERO, vp))
	var r_comp: Rect2 = bottom["companion"]
	_place(_lumi_widget, r_comp)
	if _companion_zone.visible:
		zones["bottom_right"].append_array(_get_companion_rects(r_comp))
		var r_prompt: Rect2 = bottom["prompt"]
		if _prompt.visible and r_prompt.size.x > 1.0:
			_place(_prompt, r_prompt)
			zones["bottom_right"].append(r_prompt)
		else:
			# No room for a plate at this width: it draws nothing rather than crowd the dock.
			_place(_prompt, Rect2(r_comp.position, Vector2.ZERO))

	var r_ticker: Rect2 = bottom["ticker"]
	if _ticker.visible and r_ticker.size.x >= TICKER_MIN_W:
		r_ticker.size.x = minf(_ticker.get_wanted_width(), r_ticker.size.x)
		_place(_ticker, r_ticker)
		zones["bottom_left"].append(r_ticker)

	# --- On-demand panel ---
	var r_swatch := Rect2(vp.x - mx - SWATCH_SIZE.x, roundf((vp.y - SWATCH_SIZE.y) * 0.5), SWATCH_SIZE.x, SWATCH_SIZE.y)
	_place(_swatch_panel, r_swatch)
	if _swatch_panel.visible:
		zones["panels"].append(r_swatch)

	_zone_rects = zones
	layout_changed.emit()


func _wanted_prompt_size(vp: Vector2, dock_w: float) -> Vector2:
	if _prompt == null or not _prompt.visible:
		return Vector2.ZERO
	var avail: float = float(compute_bottom_layout(vp, dock_w, _touch_mode, Vector2.ZERO)["prompt_max_w"])
	if avail < PROMPT_MIN_W:
		return Vector2.ZERO
	return _prompt.measure(avail)


static func compute_bottom_layout(vp: Vector2, dock_w: float, touch: bool, prompt_size: Vector2) -> Dictionary:
	## Pure geometry for the bottom row. The dock is always centered on the viewport; the prompt
	## plate takes what is left between the dock (plus DOCK_COMPANION_MIN_GAP) and the companion,
	## and wraps or steps aside when that is too narrow. All three sit on one baseline.
	var mx: float = safe_margin_x(vp.x)
	var my: float = float(DS.MARGIN)
	var band_h: float = DS.DOCK_TILE.y
	var base_y: float = vp.y - my
	if touch:
		# Touch: the same tiles sit in the bottom-right slot the touch controls leave free.
		var r_touch := Rect2(vp.x - mx - dock_w, vp.y - TOUCH_DOCK_BOTTOM - band_h, dock_w, band_h)
		return {
			"dock": r_touch, "companion": Rect2(vp.x - mx, base_y, 0.0, 0.0),
			"prompt": Rect2(), "prompt_max_w": 0.0,
			"ticker": Rect2(mx, vp.y - TOUCH_TICKER_BOTTOM, maxf(0.0, minf(DS.TICKER_MAX.x, r_touch.position.x - ZONE_GAP - mx)), DS.TICKER_MAX.y),
		}

	var lumi: float = float(DS.LUMI_SIZE)
	var r_dock := Rect2(roundf((vp.x - dock_w) * 0.5), base_y - band_h, dock_w, band_h)
	var r_comp := Rect2(vp.x - mx - lumi, base_y - lumi, lumi, lumi)
	var prompt_right: float = r_comp.position.x - COMPANION_GAP
	var zone_w: float = float(DS.hud_zone_rects(vp)["bottom_right"].size.x)
	var prompt_max_w: float = clampf(prompt_right - (r_dock.end.x + DOCK_COMPANION_MIN_GAP), 0.0, minf(DS.PROMPT_MAX.x, zone_w - lumi - COMPANION_GAP))
	var r_prompt := Rect2()
	if prompt_size.x > 1.0 and prompt_max_w >= PROMPT_MIN_W:
		var pw: float = minf(prompt_size.x, prompt_max_w)
		var ph: float = minf(prompt_size.y, band_h)
		r_prompt = Rect2(prompt_right - pw, base_y - ph, pw, ph)
	return {
		"dock": r_dock, "companion": r_comp, "prompt": r_prompt, "prompt_max_w": prompt_max_w,
		"ticker": Rect2(mx, base_y - DS.TICKER_MAX.y, maxf(0.0, minf(DS.TICKER_MAX.x, r_dock.position.x - ZONE_GAP - mx)), DS.TICKER_MAX.y),
	}


func _get_companion_rects(r_comp: Rect2) -> Array:
	## The companion widget reports its own visible parts when it can; else its mounted rect.
	if _lumi_widget != null and _lumi_widget.has_method("get_zone_rects"):
		var raw: Variant = _lumi_widget.call("get_zone_rects")
		if typeof(raw) == TYPE_DICTIONARY and (raw as Dictionary).has("bottom_right"):
			return ((raw as Dictionary)["bottom_right"] as Array).duplicate()
	return [r_comp]


func get_zone_rects() -> Dictionary:
	## Visible widget rects in viewport pixels, keyed by zone. Empty while the HUD is hidden.
	var out: Dictionary = {}
	for k in ["top_left", "top_center", "bottom_left", "bottom_center", "bottom_right", "world", "panels"]:
		out[k] = ((_zone_rects.get(k, []) as Array).duplicate()) if visible else []
	return out


func get_keepout_rects() -> Array[Rect2]:
	## Every HUD rect world markers must stay clear of.
	var out: Array[Rect2] = []
	if not visible:
		return out
	for k in _zone_rects.keys():
		for r_v in _zone_rects[k]:
			out.append(r_v as Rect2)
	return out


# =============================================================================
# Top-center arbiter
# =============================================================================

func _arbitrate_top_center() -> void:
	var occ: String = "compass"
	if _boss_active:
		occ = "boss"
	elif _rival_visible:
		occ = "rival"
	elif _alert != null and _alert.is_active():
		occ = "alert"
	_top_occupant = occ
	if _encounter == null:
		return
	_encounter.visible = (occ == "boss" or occ == "rival")
	if not _encounter.visible:
		_encounter.stop_animation()
	_alert.visible = (occ == "alert")
	_compass.visible = (occ == "compass")
	_relayout()


func get_top_center_occupant() -> String:
	return _top_occupant


func get_encounter_header() -> EncounterHeader:
	return _encounter


func set_boss_header_state(state: Dictionary) -> void:
	## Feeds the single boss header. {"active": false} releases the slot.
	var was_active: bool = _boss_active
	_boss_active = bool(state.get("active", false))
	if _encounter == null:
		return
	if _boss_active:
		var had_parts: bool = _encounter.has_parts()
		_encounter.set_boss_state(state)
		if was_active and had_parts != _encounter.has_parts():
			_relayout()
	elif was_active and _rival_visible:
		_restore_rival_header()
	if was_active != _boss_active:
		_arbitrate_top_center()


func _restore_rival_header() -> void:
	_encounter.set_rival_state(String(_rival_cache["name"]), String(_rival_cache["sub"]), float(_rival_cache["coh"]), float(_rival_cache["coh_max"]), float(_rival_cache["poi"]), float(_rival_cache["poi_max"]), bool(_rival_cache["stag"]))
	_encounter.set_status_tags(_rival_tags)


func set_rival_panel_visible(show: bool) -> void:
	if show == _rival_visible:
		return
	_rival_visible = show
	if show and not _boss_active and _encounter != null:
		_restore_rival_header()
	_arbitrate_top_center()


func update_rival_stats(r_name: String, coherence: float, coherence_max: float, poise: float, poise_max: float, staggered: bool) -> void:
	var clean_name := r_name.replace("Wild ", "")
	var sub := "TRAINER DUEL" if (clean_name.contains("'s ") or clean_name.contains("·")) else "WILD RIVAL"
	_rival_cache = {"name": clean_name, "sub": sub, "coh": coherence, "coh_max": coherence_max, "poi": poise, "poi_max": poise_max, "stag": staggered}
	if _encounter != null and _rival_visible and not _boss_active:
		_encounter.set_rival_state(clean_name, sub, coherence, coherence_max, poise, poise_max, staggered)


func update_rival_status_tags(tags: Array) -> void:
	_rival_tags = tags.duplicate()
	if _encounter != null and _rival_visible and not _boss_active:
		_encounter.set_status_tags(_rival_tags)


func show_priority_banner(
	banner_id: String,
	mode_kind: String,
	title: String,
	subtitle: String,
	primary_key: String = "G",
	primary_label: String = "TRACK",
	secondary_key: String = "",
	secondary_label: String = "",
	duration_s: float = 12.0,
	payload: Dictionary = {}
) -> void:
	if _alert == null:
		return
	_alert.configure_banner(banner_id, mode_kind, title, subtitle, primary_key, primary_label, secondary_key, secondary_label, payload)
	_alert_timer = duration_s
	set_process(true)
	_arbitrate_top_center()
	# An alert that loses the slot to an encounter header is echoed once on the ticker,
	# so its keys stay discoverable. A raid alert under its own boss header says nothing new.
	if _top_occupant != "alert" and _alert.is_active() and not (_boss_active and banner_id == "kaiju_raid"):
		push_ticker_event(_alert.title_text, _alert.get_action_line(), 4.0)


func clear_priority_banner(banner_id: String = "") -> void:
	if _alert == null or not _alert.is_active():
		return
	if banner_id.is_empty() or _alert.banner_id == banner_id:
		_alert.clear_banner()
		_alert_timer = 0.0
		_arbitrate_top_center()


func get_active_priority_banner() -> Dictionary:
	## The live alert, whether it holds the slot or waits behind an encounter header.
	if _alert == null or not _alert.is_active():
		return {}
	return {
		"id": _alert.banner_id,
		"mode_kind": _alert.mode_kind,
		"title": _alert.title_text,
		"primary_key": _alert.primary_key,
		"secondary_key": _alert.secondary_key,
		"payload": _alert.payload,
	}


func set_compass_yaw(yaw_rad: float) -> void:
	if _compass != null:
		_compass.set_yaw(yaw_rad)


func set_tracked_objective(title: String, mode_kind: String, bearing_deg: float, distance_m: float, active: bool = true) -> void:
	if _compass == null:
		return
	var had: bool = _compass.has_objective()
	_compass.set_tracked_objective(title, mode_kind, bearing_deg, distance_m, active)
	if had != _compass.has_objective() and _top_occupant == "compass":
		_relayout()


func set_active_quest_tracker(title: String, _hint: String = "") -> void:
	## Top-left stays squad only: the active quest is the compass objective line.
	if _compass == null:
		return
	var had: bool = _compass.has_objective()
	_compass.set_quest(title)
	if had != _compass.has_objective() and _top_occupant == "compass":
		_relayout()


func set_district_label(district_name: String) -> void:
	var norm := district_name.strip_edges().to_upper()
	if norm.is_empty() or norm == _active_district_label:
		return
	_active_district_label = norm
	_refresh_ticker_location()


# =============================================================================
# Dock input routing (trainer commands or direct creature moves)
# =============================================================================

func _on_tile_basic_pressed() -> void:
	if _control_mode == "trainer":
		squad_command_pressed.emit("focus")
		if squad_command_pressed.get_connections().is_empty():
			strike_pressed.emit()
	else:
		strike_pressed.emit()


func _on_tile_core1_pressed() -> void:
	if _control_mode == "trainer":
		toggle_control_mode_pressed.emit()
		if toggle_control_mode_pressed.get_connections().is_empty():
			ability_1_pressed.emit()
	else:
		ability_1_pressed.emit()


func _on_tile_core2_pressed() -> void:
	if _control_mode == "trainer":
		squad_command_pressed.emit("recall")
		if squad_command_pressed.get_connections().is_empty():
			ability_core_2_pressed.emit()
	else:
		ability_core_2_pressed.emit()


func _on_tile_sig_pressed() -> void:
	if _control_mode == "trainer":
		squad_command_pressed.emit("burst")
		if squad_command_pressed.get_connections().is_empty():
			ability_2_pressed.emit()
	else:
		ability_2_pressed.emit()


func _on_squad_card_clicked(slot_idx: int) -> void:
	squad_deploy_toggled.emit(slot_idx)
	var target_roster_idx: int = slot_idx
	if slot_idx < _squad_entries.size():
		target_roster_idx = int(_squad_entries[slot_idx].get("roster_idx", slot_idx))
	specimen_selected.emit(target_roster_idx)


func _on_reserve_chip_pressed() -> void:
	_set_reserve_open(not _reserve_open)


func _set_reserve_open(open: bool) -> void:
	var reserve_cnt: int = maxi(0, get_roster_pill_count() - 3)
	_reserve_open = open and reserve_cnt > 0
	_reserve_drawer.visible = _reserve_open
	_reserve_chip.visible = reserve_cnt > 0
	_reserve_chip.configure_chip("RESERVE", "+%d" % reserve_cnt, "chevron_up" if _reserve_open else "chevron_down", _reserve_open)
	_relayout()


# =============================================================================
# Public API
# =============================================================================

func set_control_mode(mode: String) -> void:
	var norm := "synchro" if mode.strip_edges().to_lower() == "synchro" else "trainer"
	_control_mode = norm
	_apply_control_mode_tiles()


func get_control_mode() -> String:
	return _control_mode


static func dock_label(text: String) -> String:
	## Caption for a dock tile's label band. A move name too long for the band keeps its
	## leading words; a single word that is still too long is cut with an ellipsis.
	var up: String = text.strip_edges().to_upper()
	var max_w: float = DS.DOCK_TILE.x - 6.0
	if DS.text_size(up, DS.Type.CAPTION).x <= max_w:
		return up
	var words: PackedStringArray = up.split(" ", false)
	while words.size() > 1:
		words.remove_at(words.size() - 1)
		var cand: String = " ".join(words)
		if DS.text_size(cand, DS.Type.CAPTION).x <= max_w:
			return cand
	return fit_text(words[0] if not words.is_empty() else up, DS.Type.CAPTION, max_w)


func _apply_control_mode_tiles() -> void:
	if _dock == null or _tile_basic == null:
		return
	var lead_name: String = "Kilnmug"
	var lead_tex: Texture2D = null
	var any_deployed: bool = false
	for e in _squad_entries:
		if bool(e.get("active", false)):
			any_deployed = true
		if bool(e.get("is_lead", false)):
			lead_name = String(e.get("display_name", "Kilnmug"))
			var bp := _find_blueprint_for_species(String(e.get("species_id", "")), int(e.get("roster_idx", 0)))
			lead_tex = _resolve_portrait_texture(bp)

	var is_sync: bool = (_control_mode == "synchro")
	var prev_w: float = _dock.get_wanted_width()
	if not is_sync:
		_tile_basic.configure_tile("action", "HUSS!", "J", "target", "", null, false, "", "Huss: send the squad at your target")
		_tile_core2.configure_tile("action", "RECALL" if any_deployed else "SEND OUT", "Q", "recall", "", null, false, "", "Recall or send out the squad")
		_tile_sig.configure_tile("action", "TEAM UP", "E", "team", "", null, false, "", "Team up: one combined burst")
		_tile_switch.configure_tile("mode_switch", lead_name.to_upper(), "V", "swap", "PLAY AS", lead_tex, true, fit_text(lead_name, DS.Type.LABEL, 84.0), "Play as %s" % lead_name)
	else:
		var m: Array[Dictionary] = _cached_synchro_moves
		var slots: Array[DockTile] = [_tile_basic, _tile_core1, _tile_core2, _tile_sig]
		var keys: Array[String] = ["LMB", "Q", "E", "R"]
		for i in range(4):
			slots[i].configure_tile("action", String(m[i].get("name", "MOVE")), keys[i], String(m[i].get("channel", "Kinetic")), "", null, false, "", String(m[i].get("name", "")).capitalize())
		_tile_switch.configure_tile("mode_switch", "TRAINER", "V", "swap", "", null, false, "", "Switch back to the trainer")
	_tile_switch.control_mode = _control_mode
	# Touch: the touch arc already carries the basic strike, so the dock drops that tile.
	_tile_basic.visible = not _touch_mode
	_tile_core1.visible = is_sync
	_tile_core2.visible = true
	_tile_sig.visible = true
	_tile_switch.visible = true
	_apply_recommended_tile()
	if absf(_dock.get_wanted_width() - prev_w) > 0.5:
		_relayout()


func set_combat_engaged(engaged: bool) -> void:
	## While a fight is on, the dock underlines the recommended action (the basic attack).
	if engaged == _combat_engaged:
		return
	_combat_engaged = engaged
	_apply_recommended_tile()


func _apply_recommended_tile() -> void:
	if _tile_basic != null:
		_tile_basic.set_recommended(_combat_engaged)


func get_dock_tiles() -> Array:
	## Visible dock tiles, left to right.
	return _dock.get_visible_tiles() if _dock != null else []


func get_action_dock() -> ActionDock:
	return _dock


func update_cooldowns(ratios: Dictionary) -> void:
	## ratios: {basic, core_1, core_2, signature} in 0..1. Optional {<slot>_s} adds the seconds left.
	if _tile_basic == null:
		return
	if ratios.has("basic"):
		_tile_basic.set_cooldown_ratio(float(ratios["basic"]), float(ratios.get("basic_s", -1.0)))
	if ratios.has("core_1"):
		_tile_core1.set_cooldown_ratio(float(ratios["core_1"]), float(ratios.get("core_1_s", -1.0)))
	if ratios.has("core_2"):
		_tile_core2.set_cooldown_ratio(float(ratios["core_2"]), float(ratios.get("core_2_s", -1.0)))
	if ratios.has("signature"):
		_tile_sig.set_cooldown_ratio(float(ratios["signature"]), float(ratios.get("signature_s", -1.0)))


func update_stamina(current: float, max_val: float, sprinting: bool, exhausted: bool = false) -> void:
	if _stamina_meter == null:
		return
	_stamina_meter.set_stamina_state(current, max_val, sprinting, exhausted)
	var showing: bool = _stamina_meter.is_showing()
	if showing != _stamina_was_showing:
		_stamina_was_showing = showing
		_relayout()


func get_stamina_meter() -> StaminaMeter:
	return _stamina_meter


func set_squad_live_state(_trainer_callsign: String, control_mode: String, squad_entries: Array) -> void:
	if not control_mode.strip_edges().is_empty():
		_control_mode = "synchro" if control_mode.strip_edges().to_lower() == "synchro" else "trainer"
	_squad_entries.clear()
	for i in range(mini(3, squad_entries.size())):
		var raw: Variant = squad_entries[i]
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = raw
		_squad_entries.append({
			"roster_idx": int(d.get("roster_idx", i)),
			"species_id": String(d.get("species_id", "species_kilnmug")),
			"display_name": String(d.get("display_name", "Scanmon")),
			"coherence": float(d.get("coherence", 75.0)),
			"coherence_max": float(d.get("coherence_max", 75.0)),
			"poise": float(d.get("poise", 74.0)),
			"poise_max": float(d.get("poise_max", 74.0)),
			"active": bool(d.get("active", i == 0)),
			"is_lead": bool(d.get("is_lead", i == 0)),
		})
	_apply_squad_cards()
	_apply_control_mode_tiles()


func set_specimen_roster(blueprints: Array, active_idx: int = 0) -> void:
	_roster_blueprints = blueprints.duplicate()
	_active_roster_idx = clampi(active_idx, 0, maxi(0, _roster_blueprints.size() - 1))
	_rebuild_squad_from_roster()


func get_roster_pill_count() -> int:
	return _roster_blueprints.size() if not _roster_blueprints.is_empty() else 4


func _rebuild_squad_from_roster() -> void:
	var source: Array = _roster_blueprints
	if source.is_empty():
		source = [
			{"species_id": "species_kilnmug", "display_name": "Kilnmug", "taxonomy": {"dominant_material": "ceramic_mineral"}},
			{"species_id": "species_voltcoil", "display_name": "Voltcoil", "taxonomy": {"dominant_material": "metal_alloy"}},
			{"species_id": "species_plushdamper", "display_name": "Plushdamper", "taxonomy": {"dominant_material": "organic_fibrous"}},
			{"species_id": "species_lumenfacet", "display_name": "Lumenfacet", "taxonomy": {"dominant_material": "glass_crystalline"}},
		]

	# Top three slots, keeping the active specimen inside the squad.
	_squad_entries.clear()
	var slot_indices: Array[int] = []
	for i in range(mini(3, source.size())):
		slot_indices.append(i)
	if _active_roster_idx >= 3 and _active_roster_idx < source.size() and slot_indices.size() == 3:
		slot_indices[2] = _active_roster_idx

	for s_i in range(slot_indices.size()):
		var r_idx: int = slot_indices[s_i]
		var bp: Dictionary = source[r_idx]
		var stats: Dictionary = bp.get("combat_budget", {}).get("stats", {})
		var c_max: float = maxf(60.0, float(stats.get("coherence_max", 75.0)))
		var p_max: float = maxf(55.0, float(stats.get("poise_max", 74.0)))
		_squad_entries.append({
			"roster_idx": r_idx,
			"species_id": String(bp.get("species_id", "species_kilnmug")),
			"display_name": String(bp.get("display_name", "Scanmon")),
			"coherence": c_max,
			"coherence_max": c_max,
			"poise": p_max,
			"poise_max": p_max,
			"active": true,
			"is_lead": (r_idx == _active_roster_idx),
		})

	_apply_squad_cards()
	_rebuild_reserve_drawer(source)


func _find_blueprint_for_species(sid: String, roster_idx: int) -> Dictionary:
	if roster_idx >= 0 and roster_idx < _roster_blueprints.size():
		var cand: Variant = _roster_blueprints[roster_idx]
		if typeof(cand) == TYPE_DICTIONARY and String((cand as Dictionary).get("species_id", "")) == sid:
			return cand as Dictionary
	for bp_v in _roster_blueprints:
		if typeof(bp_v) == TYPE_DICTIONARY and String((bp_v as Dictionary).get("species_id", "")) == sid:
			return bp_v as Dictionary
	return {}


func _resolve_portrait_texture(bp: Dictionary) -> Texture2D:
	if bp.is_empty():
		return null
	var is_headless: bool = OS.has_feature("headless") or DisplayServer.get_name().to_lower() == "headless"
	if is_headless:
		return null
	return PortraitRendererCls.get_portrait_texture(bp, 96)


func _apply_squad_cards() -> void:
	var prev_visible: int = 0
	var now_visible: int = 0
	for i in range(_squad_cards.size()):
		var card: SquadCard = _squad_cards[i]
		if card.visible:
			prev_visible += 1
		if i < _squad_entries.size():
			var e: Dictionary = _squad_entries[i]
			var r_idx: int = int(e.get("roster_idx", i))
			var sp_id: String = String(e.get("species_id", "species_kilnmug"))
			var bp: Dictionary = _find_blueprint_for_species(sp_id, r_idx)
			var rar_t: String = ProgressionStoreCls.get_blueprint_rarity_tier(bp) if not bp.is_empty() else "common"
			var evo_st: int = clampi(int(bp.get("taxonomy", {}).get("evolution_stage", 1)), 1, 3) if not bp.is_empty() else 1
			card.visible = true
			now_visible += 1
			card.configure_card(
				i,
				r_idx,
				sp_id,
				String(e.get("display_name", "Scanmon")),
				float(e.get("coherence", 75.0)),
				float(e.get("coherence_max", 75.0)),
				float(e.get("poise", 74.0)),
				float(e.get("poise_max", 74.0)),
				bool(e.get("active", i == 0)),
				bool(e.get("is_lead", i == 0)),
				_resolve_portrait_texture(bp),
				rar_t,
				evo_st
			)
			card.set_show_hotkey(not _touch_mode)
		else:
			card.visible = false
	if now_visible != prev_visible:
		_relayout()


func _rebuild_reserve_drawer(source: Array) -> void:
	if _reserve_list == null:
		return
	_free_children_sync(_reserve_list)
	for i in range(3, source.size()):
		var bp: Dictionary = source[i]
		var row := ReserveRow.new()
		row.configure_row(
			i,
			String(bp.get("species_id", "species_kilnmug")),
			String(bp.get("display_name", "Scanmon")),
			i == _active_roster_idx,
			_resolve_portrait_texture(bp),
			ProgressionStoreCls.get_blueprint_rarity_tier(bp)
		)
		var pick_idx: int = i
		row.pressed.connect(func():
			_set_reserve_open(false)
			specimen_selected.emit(pick_idx)
		)
		_reserve_list.add_child(row)
	_set_reserve_open(_reserve_open)


func set_room_peer_count(count: int, room_code: String = "") -> void:
	var n_count: int = maxi(count, 0)
	var n_code: String = room_code.strip_edges().to_upper()
	if n_count == _room_peer_count and n_code == _room_code_label:
		return
	_room_peer_count = n_count
	_room_code_label = n_code
	_refresh_ticker_location()


func set_time_of_day_label(label: String) -> void:
	var norm := label.strip_edges().to_upper()
	_time_label = norm if not norm.is_empty() else "NOON"


func set_touch_mode(enabled: bool) -> void:
	_touch_mode = enabled
	_desktop_hints_allowed = not enabled
	if _dock != null:
		_dock.set_touch_mode(enabled)
	for card in _squad_cards:
		card.set_show_hotkey(not enabled)
	_apply_control_mode_tiles()
	_refresh_prompt()
	_relayout()


func set_desktop_hints_visible(show_hints: bool) -> void:
	set_touch_mode(not show_hints)


func is_touch_mode() -> bool:
	return _touch_mode


func is_desktop_bottom_center_dock() -> bool:
	return not _touch_mode


func are_keycaps_visible() -> bool:
	return _dock.are_keycaps_visible() if _dock != null else not _touch_mode


# =============================================================================
# Bottom-right: companion and the one contextual prompt
# =============================================================================

func set_companion_form(form_id: String) -> void:
	if _lumi_widget != null:
		_lumi_widget.set_form(form_id)


func set_companion_mood(mood_id: String) -> void:
	if _lumi_widget != null:
		_lumi_widget.set_mood(mood_id)


func set_companion_world_gaze(screen_pt: Vector2) -> void:
	if _lumi_widget != null:
		_lumi_widget.set_world_target_screen_pos(screen_pt, 0.45)


func get_companion_widget() -> CompanionWidgetCls:
	return _lumi_widget


func get_companion_zone() -> Control:
	return _companion_zone


static func split_key_hint(text: String) -> Dictionary:
	## Splits a leading key written in square brackets off a line: returns {"key", "text"}.
	## Keys are always drawn as keycaps, so a caller's bracket notation never reaches the screen.
	var clean: String = text.strip_edges()
	var end_b: int = clean.find("]")
	if clean.begins_with("[") and end_b > 1 and end_b <= 6:
		return {"key": clean.substr(1, end_b - 1).strip_edges().to_upper(), "text": clean.substr(end_b + 1).strip_edges()}
	return {"key": "", "text": clean}


static func strip_key_brackets(text: String) -> String:
	## Removes square brackets around short key names inside a sentence, keeping the key word.
	var out: String = text
	var from: int = 0
	while true:
		var a: int = out.find("[", from)
		if a < 0:
			break
		var b: int = out.find("]", a)
		if b < 0:
			break
		if b - a <= 8:
			out = out.substr(0, a) + out.substr(a + 1, b - a - 1) + out.substr(b + 1)
			from = a
		else:
			from = b + 1
	return out


func show_companion_whisper(text: String, keycap: String = "", mood: String = "curious", duration_s: float = 5.5, action_id: String = "") -> void:
	set_companion_mood(mood)
	_prompt_lumi = {"text": strip_key_brackets(text.strip_edges()), "keycap": keycap.strip_edges().to_upper(), "action_id": action_id, "speaker": "LUMI"}
	_prompt_lumi_timer = maxf(duration_s, 0.6)
	set_process(true)
	_refresh_prompt()


func clear_companion_whisper() -> void:
	_prompt_lumi_timer = 0.0
	_prompt_lumi = {}
	_refresh_prompt()


func show_interact_prompt(text: String) -> void:
	## Contextual interaction line. It shares the single prompt slot and outranks Lumi lines.
	var clean := text.strip_edges()
	if clean == _prompt_interact_raw:
		return
	_prompt_interact_raw = clean
	var parts: Dictionary = split_key_hint(clean)
	var key: String = String(parts["key"]) if not String(parts["key"]).is_empty() else "F"
	var line: String = strip_key_brackets(String(parts["text"]))
	if line.is_empty():
		hide_interact_prompt()
		return
	_prompt_interact = {"text": line, "keycap": key, "action_id": "", "speaker": ""}
	_refresh_prompt()


func hide_interact_prompt() -> void:
	if _prompt_interact.is_empty():
		return
	_prompt_interact_raw = ""
	_prompt_interact = {}
	_refresh_prompt()


func set_interact_focus_active(active: bool) -> void:
	## True while a world target carries the one interact cue: the HUD then repeats no such line.
	if active == _interact_focus_active:
		return
	_interact_focus_active = active
	_refresh_prompt()


func _prompt_is_suppressed(p: Dictionary) -> bool:
	if p.is_empty() or String(p.get("text", "")).is_empty():
		return true
	if not _desktop_hints_allowed:
		return true
	return _interact_focus_active and String(p.get("keycap", "")) == "F"


func _refresh_prompt() -> void:
	if _prompt == null:
		return
	var pick: Dictionary = {}
	if not _prompt_is_suppressed(_prompt_interact):
		pick = _prompt_interact
	elif _prompt_lumi_timer > 0.0 and not _prompt_is_suppressed(_prompt_lumi):
		pick = _prompt_lumi
	var was_visible: bool = _prompt.visible
	var prev_text: String = _prompt.prompt_text
	_prompt.visible = not pick.is_empty()
	if not pick.is_empty():
		_prompt.configure_prompt(String(pick["text"]), String(pick.get("keycap", "")), String(pick.get("action_id", "")), String(pick.get("speaker", "")))
	else:
		_prompt.prompt_text = ""
	# When the companion widget draws the prompt itself, hand it the line and step aside.
	if _lumi_widget != null and _lumi_widget.has_method("set_prompt"):
		var handoff: Dictionary = {}
		if not pick.is_empty():
			handoff = {"key": String(pick.get("keycap", "")), "text": String(pick["text"]), "speaker": String(pick.get("speaker", ""))}
		_lumi_widget.call("set_prompt", handoff)
		_prompt.visible = false
	if was_visible != _prompt.visible or prev_text != _prompt.prompt_text:
		_relayout()


func get_contextual_prompt() -> Dictionary:
	## The one contextual prompt as shown right now.
	if _prompt == null or _prompt.prompt_text.is_empty():
		return {"visible": false, "text": "", "keycap": "", "action_id": "", "speaker": ""}
	return {"visible": true, "text": _prompt.prompt_text, "keycap": _prompt.keycap_text, "action_id": _prompt.action_id, "speaker": _prompt.speaker_text}


# =============================================================================
# Bottom-left: ticker (where you are; an event takes the line for a few seconds)
# =============================================================================

func _refresh_ticker_location() -> void:
	if _ticker == null:
		return
	var line: String = _active_district_label
	if _room_peer_count > 0:
		line = "%s · PARTY %d" % [line, _room_peer_count]
	var prev_w: float = _ticker.get_wanted_width()
	var was_visible: bool = _ticker.visible
	_ticker.set_location(line)
	if was_visible != _ticker.visible or absf(prev_w - _ticker.get_wanted_width()) > 0.5:
		_relayout()


func show_toast(msg: String, duration: float = 2.6) -> void:
	push_ticker_event(msg, "", duration)


func push_ticker_event(title: String, value: String = "", duration: float = 3.2) -> void:
	if _ticker == null or title.strip_edges().is_empty():
		return
	var was_visible: bool = _ticker.visible
	var prev_w: float = _ticker.get_wanted_width()
	_ticker.show_message(strip_key_brackets(title), strip_key_brackets(value))
	_ticker_timer = maxf(duration, 0.5)
	set_process(true)
	if not was_visible or absf(prev_w - _ticker.get_wanted_width()) > 0.5:
		_relayout()


func get_ticker_state() -> Dictionary:
	if _ticker == null:
		return {"visible": false, "message": "", "value": "", "line": "", "is_event": false}
	return {"visible": _ticker.visible, "message": _ticker.message, "value": _ticker.value_text, "line": _ticker.get_line(), "is_event": _ticker.is_event()}


# =============================================================================
# Player blueprint, stats and the origin swatch panel
# =============================================================================

func update_player_blueprint(bp: Dictionary, active_idx: int = -1) -> void:
	if active_idx >= 0:
		_active_roster_idx = active_idx

	var tax: Dictionary = bp.get("taxonomy", {})
	var card: Dictionary = bp.get("origin_swatch_card", {})
	var ident: Dictionary = bp.get("personal_identity", {})
	var abilities: Array = bp.get("abilities", [])
	var pal := UIKit.get_material_palette(String(tax.get("dominant_material", "ceramic_mineral")))

	if abilities.size() >= 4:
		var fallback_channels: Array[String] = ["Kinetic", "Fluid", "Kinetic", "Thermal"]
		var moves: Array[Dictionary] = []
		for i in range(4):
			var ab: Dictionary = abilities[i]
			moves.append({"name": String(ab.get("display_name", "MOVE")), "channel": _primary_channel(ab, fallback_channels[i])})
		_cached_synchro_moves = moves

	# Reflect the active lead inside the squad.
	var updated_existing: bool = false
	for i in range(_squad_entries.size()):
		var is_match: bool = (int(_squad_entries[i].get("roster_idx", i)) == _active_roster_idx)
		_squad_entries[i]["is_lead"] = is_match
		if is_match:
			_squad_entries[i]["species_id"] = String(bp.get("species_id", _squad_entries[i].get("species_id", "species_kilnmug")))
			_squad_entries[i]["display_name"] = String(bp.get("display_name", _squad_entries[i].get("display_name", "Scanmon")))
			_squad_entries[i]["active"] = true
			updated_existing = true
	if not updated_existing and not _squad_entries.is_empty():
		var target_slot: int = mini(2, _squad_entries.size() - 1)
		_squad_entries[target_slot]["roster_idx"] = _active_roster_idx
		_squad_entries[target_slot]["species_id"] = String(bp.get("species_id", "species_kilnmug"))
		_squad_entries[target_slot]["display_name"] = String(bp.get("display_name", "Scanmon"))
		_squad_entries[target_slot]["active"] = true
		_squad_entries[target_slot]["is_lead"] = true
	_apply_squad_cards()
	_apply_control_mode_tiles()

	if _swatch_panel != null:
		var cols: Array[Color] = []
		for hx in UIKit.extract_four_swatches(bp):
			cols.append(Color(hx))
		_swatch_panel.configure(
			String(card.get("generic_origin_label", "everyday scanned object")),
			String(pal["label"]),
			String(ident.get("origin_quirk", "")),
			cols
		)


func _primary_channel(ab: Dictionary, fallback: String) -> String:
	var tags: Array = ab.get("channel_tags", [])
	return String(tags[0]) if not tags.is_empty() else fallback


func update_player_stats(coherence: float, coherence_max: float, poise: float, poise_max: float) -> void:
	for i in range(_squad_entries.size()):
		if bool(_squad_entries[i].get("is_lead", false)) or (i == 0 and _squad_entries.size() == 1):
			_squad_entries[i]["coherence"] = coherence
			_squad_entries[i]["coherence_max"] = coherence_max
			_squad_entries[i]["poise"] = poise
			_squad_entries[i]["poise_max"] = poise_max
			if i < _squad_cards.size():
				_squad_cards[i].set_stats(coherence, coherence_max, poise, poise_max)
			return
	if not _squad_cards.is_empty():
		_squad_cards[0].set_stats(coherence, coherence_max, poise, poise_max)


func set_swatch_card_visible(is_open: bool) -> void:
	if _swatch_panel != null and _swatch_panel.visible != is_open:
		_swatch_panel.visible = is_open
		_relayout()


# =============================================================================
# Timers. The HUD only runs _process while a ticker, alert or prompt is counting down.
# =============================================================================

func _process(delta: float) -> void:
	var busy: bool = false
	if _ticker_timer > 0.0:
		_ticker_timer = maxf(0.0, _ticker_timer - delta)
		if _ticker_timer <= 0.0:
			# The event line gives the ticker back to the location.
			var prev_w: float = _ticker.get_wanted_width()
			_ticker.clear_message()
			if absf(prev_w - _ticker.get_wanted_width()) > 0.5 or not _ticker.visible:
				_relayout()
		else:
			busy = true
	if _alert_timer > 0.0:
		_alert_timer = maxf(0.0, _alert_timer - delta)
		if _alert_timer <= 0.0:
			_alert.clear_banner()
			_arbitrate_top_center()
		else:
			busy = true
			if _alert_timer < DS.T_SLOW and _alert.visible:
				_alert.modulate.a = _alert_timer / DS.T_SLOW
	if _prompt_lumi_timer > 0.0:
		_prompt_lumi_timer = maxf(0.0, _prompt_lumi_timer - delta)
		if _prompt_lumi_timer <= 0.0:
			_prompt_lumi = {}
			_refresh_prompt()
		else:
			busy = true
			if _prompt_lumi_timer < DS.T_SLOW and _prompt.visible and _prompt_interact.is_empty():
				_prompt.modulate.a = _prompt_lumi_timer / DS.T_SLOW
	if not busy:
		set_process(false)


# =============================================================================
# Audit
# =============================================================================

func get_hud_style_audit() -> Dictionary:
	var vp: Vector2 = _vp_size()
	var occupied: float = 0.0
	for k in _zone_rects.keys():
		for r_v in _zone_rects[k]:
			occupied += (r_v as Rect2).get_area()
	return {
		"design_system": "unified",
		"has_legacy_rect_move_cards": false,
		"has_dev_slot_labels": false,
		"has_permanent_wasd_hint": false,
		"has_desktop_bottom_right_circle_arc": false,
		"has_director_hint": _companion_zone != null,
		"has_3tier_notifications": _alert != null and _ticker != null and _prompt != null,
		"desktop_action_dock_centered": not _touch_mode,
		"uses_live_3d_squad_portraits": true,
		"dock_tile_count": _dock.tiles.size() if _dock != null else 0,
		"utility_icon_count": 0,
		"squad_slat_count": _squad_cards.size(),
		"top_center_occupant": _top_occupant,
		"control_mode": _control_mode,
		"viewport_clear_ratio": snappedf(clampf(1.0 - occupied / maxf(vp.x * vp.y, 1.0), 0.0, 1.0), 0.001),
	}
