class_name ScanmonHUD
extends CanvasLayer
## Play HUD: one layer, five zones, laid out by hand so every rect is known the moment it changes.
##
##  - Top-left      : squad only (trainer strip, three uniform squad cards, reserve chip and drawer).
##  - Top-center    : exactly one occupant, by priority: encounter header (Kaiju boss, then duel
##                    rival), then a single alert, then compass plus tracked objective.
##  - Bottom-left   : one event ticker.
##  - Bottom-center : one action dock. Combat actions and the mode switch are tiles of one geometry.
##  - Bottom-right  : the companion plus one contextual prompt, never closer than 24 px to the dock.
##
## Structure pass: every plate below is a neutral placeholder drawn through the ph_* helpers.
## The skin pass replaces those helpers with the unified design system and deletes them.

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

# --- Layout metrics (structure pass values; the skin pass reads them from the design system) ---
const EDGE_MARGIN_X: float = 22.0
const EDGE_MARGIN_Y: float = 14.0
const SQUAD_W: float = 264.0
const SQUAD_HEADER_H: float = 24.0
const SQUAD_CARD_H: float = 44.0
const SQUAD_GAP: float = 4.0
const RESERVE_CHIP_H: float = 24.0
const RESERVE_ROW_H: float = 32.0
const RESERVE_VISIBLE_ROWS: int = 4
const TOP_SLOT_Y: float = 10.0
const BOSS_HEADER_MAX_H: float = 84.0
const BOSS_HEADER_H: float = 72.0
const RIVAL_HEADER_H: float = 54.0
const ALERT_H: float = 50.0
const COMPASS_H: float = 50.0
const DOCK_TILE_SIZE: Vector2 = Vector2(84.0, 68.0)
const DOCK_TILE_MIN_W: float = 60.0
const DOCK_GAP: float = 8.0
const DOCK_COMPANION_MIN_GAP: float = 24.0
const ZONE_GAP: float = 24.0
const STAMINA_SIZE: Vector2 = Vector2(168.0, 12.0)
const COMPANION_SIZE: float = 78.0
const PROMPT_MIN_W: float = 200.0
const PROMPT_MAX_W: float = 360.0
const PROMPT_LINE_H: float = 18.0
const TICKER_H: float = 26.0
const TICKER_MAX_W: float = 390.0
const TICKER_MIN_W: float = 160.0
const SWATCH_SIZE: Vector2 = Vector2(300.0, 150.0)

# --- Structure pass neutral placeholder kit (deleted by the skin pass) ---
const PH_PLATE: Color = Color(0.06, 0.07, 0.09, 0.78)
const PH_PLATE_LIT: Color = Color(0.17, 0.19, 0.22, 0.90)
const PH_INK: Color = Color(0.97, 0.97, 0.96, 1.0)
const PH_INK_DIM: Color = Color(0.97, 0.97, 0.96, 0.64)
const PH_INK_DARK: Color = Color(0.06, 0.07, 0.09, 1.0)
const PH_TRACK: Color = Color(1.0, 1.0, 1.0, 0.18)
const PH_FS_SMALL: int = 11
const PH_FS_BODY: int = 13
const PH_FS_TITLE: int = 15


static func ph_plate(ci: CanvasItem, r: Rect2, lit: bool = false, alpha: float = 1.0) -> void:
	var c: Color = PH_PLATE_LIT if lit else PH_PLATE
	c.a *= alpha
	ci.draw_rect(r, c, true)


static func ph_text(ci: CanvasItem, left_center: Vector2, text: String, fs: int, dim: bool = false, max_w: float = -1.0, alpha: float = 1.0, mono: bool = false) -> float:
	## Draws one line vertically centered on left_center.y. Returns the drawn width.
	var f: Font = UIKit.font_mono_med() if mono else UIKit.font_medium()
	var c: Color = PH_INK_DIM if dim else PH_INK
	c.a *= alpha
	var by: float = left_center.y + (f.get_ascent(fs) - f.get_descent(fs)) * 0.5
	ci.draw_string(f, Vector2(left_center.x, by), text, HORIZONTAL_ALIGNMENT_LEFT, max_w, fs, c)
	var w: float = f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	return minf(w, max_w) if max_w > 0.0 else w


static func ph_text_w(text: String, fs: int, mono: bool = false) -> float:
	var f: Font = UIKit.font_mono_med() if mono else UIKit.font_medium()
	return f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


static func ph_text_right(ci: CanvasItem, right_center: Vector2, text: String, fs: int, dim: bool = false, alpha: float = 1.0, mono: bool = false) -> float:
	var w: float = ph_text_w(text, fs, mono)
	ph_text(ci, Vector2(right_center.x - w, right_center.y), text, fs, dim, -1.0, alpha, mono)
	return w


static func ph_bar(ci: CanvasItem, r: Rect2, ratio: float, alpha: float = 1.0, trail: float = -1.0) -> void:
	var track: Color = PH_TRACK
	track.a *= alpha
	ci.draw_rect(r, track, true)
	if trail > ratio + 0.004:
		var tc: Color = PH_INK_DIM
		tc.a *= alpha * 0.6
		ci.draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(trail, 0.0, 1.0), r.size.y)), tc, true)
	if ratio > 0.004:
		var fc: Color = PH_INK
		fc.a *= alpha
		ci.draw_rect(Rect2(r.position, Vector2(maxf(1.0, r.size.x * clampf(ratio, 0.0, 1.0)), r.size.y)), fc, true)


static func ph_keycap(ci: CanvasItem, r: Rect2, key: String, alpha: float = 1.0) -> void:
	var c: Color = PH_INK
	c.a *= alpha
	ci.draw_rect(r, c, true)
	var f: Font = UIKit.font_mono_med()
	var dc: Color = PH_INK_DARK
	dc.a *= alpha
	var by: float = r.get_center().y + (f.get_ascent(PH_FS_SMALL) - f.get_descent(PH_FS_SMALL)) * 0.5
	ci.draw_string(f, Vector2(r.position.x, by), key, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, PH_FS_SMALL, dc)


static func ph_keycap_w(key: String) -> float:
	return maxf(22.0, ph_text_w(key, PH_FS_SMALL, true) + 10.0)


static func safe_margin_x(vp_w: float) -> float:
	## Ultrawide inset: edge-anchored zones move inward past 1440 px so they stay in the focal field.
	if vp_w <= 1440.0:
		return EDGE_MARGIN_X
	return clampf(EDGE_MARGIN_X + (vp_w - 1440.0) * 0.085, EDGE_MARGIN_X, 84.0)


# =============================================================================
# Top-left: trainer strip
# =============================================================================
class SquadHeader extends Control:
	signal party_pressed

	var callsign: String = "KAI"
	var status_text: String = "SQUAD 1"
	var party_text: String = ""
	var _party_rect: Rect2 = Rect2()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func configure(p_callsign: String, p_status: String, p_party: String) -> void:
		if p_callsign == callsign and p_status == status_text and p_party == party_text:
			return
		callsign = p_callsign
		status_text = p_status
		party_text = p_party
		mouse_filter = Control.MOUSE_FILTER_IGNORE if party_text.is_empty() else Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_ARROW if party_text.is_empty() else Control.CURSOR_POINTING_HAND
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if party_text.is_empty():
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				party_pressed.emit()
				accept_event()

	func _draw() -> void:
		if size.x < 80.0:
			return
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size))
		var cy: float = size.y * 0.5
		var right_txt: String = party_text if not party_text.is_empty() else status_text
		var rw: float = ScanmonHUD.ph_text_right(self, Vector2(size.x - 8.0, cy), right_txt, ScanmonHUD.PH_FS_SMALL, party_text.is_empty())
		_party_rect = Rect2(size.x - rw - 12.0, 0.0, rw + 12.0, size.y)
		ScanmonHUD.ph_text(self, Vector2(8.0, cy), callsign, ScanmonHUD.PH_FS_BODY, false, size.x - rw - 28.0)


# =============================================================================
# Top-left: squad card (three, one geometry for lead, active and resting)
# =============================================================================
class SquadCard extends Control:
	signal pressed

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

	var _coh_trail: float = 1.0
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
			tooltip_text = "[%d] %s" % [slot_idx + 1, species_name]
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
		var new_r: float = coherence / coherence_max
		if new_r < prev_r:
			_coh_trail = maxf(_coh_trail, prev_r)
			set_process(true)
		elif new_r > _coh_trail:
			_coh_trail = new_r
		queue_redraw()

	func set_show_hotkey(show: bool) -> void:
		if show_hotkey != show:
			show_hotkey = show
			queue_redraw()

	func _process(delta: float) -> void:
		var busy: bool = false
		if _settle_frames > 0:
			_settle_frames -= 1
			busy = true
		var target_r: float = clampf(coherence / maxf(coherence_max, 1.0), 0.0, 1.0)
		if _coh_trail > target_r + 0.003:
			_coh_trail = maxf(target_r, _coh_trail - delta * 0.45)
			busy = true
		if busy:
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
		if size.x < 100.0 or size.y < 24.0:
			return
		var a: float = 1.0 if is_active else 0.62
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size), is_lead or _hovered or _pressed_down, a)
		var cy: float = size.y * 0.5

		# Live portrait, or the species silhouette until one exists.
		var p_sz: float = size.y - 12.0
		var p_rect := Rect2(6.0, 6.0, p_sz, p_sz)
		ScanmonHUD.ph_plate(self, p_rect, false, a)
		if portrait_tex != null:
			draw_texture_rect(portrait_tex, p_rect, false, Color(1.0, 1.0, 1.0, a))
		else:
			var sil: Color = ScanmonHUD.PH_INK
			sil.a = a
			UIKit.draw_species_silhouette(self, species_id, p_rect.get_center(), p_sz * 0.32, sil)

		var x0: float = p_rect.end.x + 8.0
		var x1: float = size.x - 8.0
		var tag: String = ("[%d]" % (slot_idx + 1)) if (show_hotkey and is_active) else ("OUT" if is_active else "REST")
		var tag_w: float = ScanmonHUD.ph_text_right(self, Vector2(x1, cy - 9.0), tag, ScanmonHUD.PH_FS_SMALL, true, a, true)
		var name_s: String = species_name
		if evolution_stage >= 2:
			name_s = "%s %s" % [species_name, "III" if evolution_stage >= 3 else "II"]
		ScanmonHUD.ph_text(self, Vector2(x0, cy - 9.0), name_s, ScanmonHUD.PH_FS_BODY, false, x1 - x0 - tag_w - 8.0, a)

		var hp_str: String = "%d/%d" % [int(round(coherence)), int(round(coherence_max))]
		var hp_w: float = ScanmonHUD.ph_text_right(self, Vector2(x1, cy + 9.0), hp_str, ScanmonHUD.PH_FS_SMALL, true, a, true)
		var bar_w: float = maxf(40.0, x1 - x0 - hp_w - 8.0)
		var coh_r: float = clampf(coherence / maxf(coherence_max, 1.0), 0.0, 1.0)
		var poi_r: float = clampf(poise / maxf(poise_max, 1.0), 0.0, 1.0)
		ScanmonHUD.ph_bar(self, Rect2(x0, cy + 4.0, bar_w, 5.0), coh_r, a, _coh_trail)
		ScanmonHUD.ph_bar(self, Rect2(x0, cy + 11.0, bar_w, 2.0), poi_r, a * 0.8)


# =============================================================================
# Top-left: reserve chip and reserve row
# =============================================================================
class ReserveChip extends Control:
	signal pressed

	var reserve_count: int = 0
	var is_open: bool = false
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

	func configure_reserve(count: int, open_state: bool) -> void:
		reserve_count = maxi(0, count)
		is_open = open_state
		visible = reserve_count > 0
		queue_redraw()

	func get_caption() -> String:
		return ("RESERVE %d  CLOSE" % reserve_count) if is_open else ("+%d RESERVE" % reserve_count)

	func get_wanted_width() -> float:
		return ceilf(ScanmonHUD.ph_text_w(get_caption(), ScanmonHUD.PH_FS_SMALL) + 20.0)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				pressed.emit()
				accept_event()

	func _draw() -> void:
		if size.x < 30.0:
			return
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size), is_open or _hovered)
		ScanmonHUD.ph_text(self, Vector2(10.0, size.y * 0.5), get_caption(), ScanmonHUD.PH_FS_SMALL)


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
		custom_minimum_size = Vector2(ScanmonHUD.SQUAD_W - 12.0, ScanmonHUD.RESERVE_ROW_H)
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
		if is_selected or _hovered:
			ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size), true)
		var cy: float = size.y * 0.5
		var thumb := Rect2(4.0, cy - 12.0, 24.0, 24.0)
		ScanmonHUD.ph_plate(self, thumb)
		if portrait_tex != null:
			draw_texture_rect(portrait_tex, thumb, false)
		else:
			UIKit.draw_species_silhouette(self, species_id, thumb.get_center(), 7.5, ScanmonHUD.PH_INK)
		var tag: String = "DEPLOYED" if is_selected else "SWAP"
		var tw: float = ScanmonHUD.ph_text_right(self, Vector2(size.x - 8.0, cy), tag, ScanmonHUD.PH_FS_SMALL, not is_selected)
		ScanmonHUD.ph_text(self, Vector2(36.0, cy), species_name, ScanmonHUD.PH_FS_BODY, false, size.x - tw - 52.0)


class PlatePanel extends Control:
	## Plain backing plate for the reserve drawer.
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size))


# =============================================================================
# Top-center occupant 3: compass plus tracked objective
# =============================================================================
class CompassObjective extends Control:
	const CARDINALS: Dictionary = {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}

	var yaw_rad: float = 0.0
	var location_text: String = "WASHINGTON SQUARE"
	var quest_title: String = ""
	var tracked_active: bool = false
	var tracked_title: String = ""
	var tracked_mode: String = "quest"
	var tracked_bearing_deg: float = 0.0
	var tracked_distance_m: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_yaw(p_yaw: float) -> void:
		if absf(p_yaw - yaw_rad) > 0.002:
			yaw_rad = p_yaw
			if visible:
				queue_redraw()

	func set_location(loc: String) -> void:
		var clean := loc.strip_edges().to_upper()
		if not clean.is_empty() and clean != location_text:
			location_text = clean
			queue_redraw()

	func set_tracked_objective(title: String, mode_kind: String, bearing_deg: float, distance_m: float, active: bool) -> void:
		var n_active: bool = active and not title.strip_edges().is_empty()
		var n_title: String = title.strip_edges().to_upper()
		var n_dist: float = maxf(0.0, distance_m)
		if n_active == tracked_active and n_title == tracked_title and absf(bearing_deg - tracked_bearing_deg) < 0.25 and absf(n_dist - tracked_distance_m) < 0.5:
			return
		tracked_active = n_active
		tracked_title = n_title
		tracked_mode = mode_kind.strip_edges().to_lower()
		tracked_bearing_deg = bearing_deg
		tracked_distance_m = n_dist
		if visible:
			queue_redraw()

	func set_quest(title: String) -> void:
		var clean := title.strip_edges().to_upper()
		if clean != quest_title:
			quest_title = clean
			queue_redraw()

	func get_caption() -> String:
		## One objective line: the tracked waypoint, else the active quest, else where you are.
		if tracked_active:
			var dist_s: String = ("%dm" % int(round(tracked_distance_m))) if tracked_distance_m >= 1.0 else "HERE"
			return "%s  ·  %s" % [tracked_title.left(34), dist_s]
		if not quest_title.is_empty():
			return quest_title.left(44)
		return location_text

	func _draw() -> void:
		if size.x < 180.0:
			return
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size))
		var cx: float = size.x * 0.5
		var ruler_y: float = 20.0
		var half_span: float = size.x * 0.5 - 16.0
		draw_line(Vector2(cx - half_span, ruler_y), Vector2(cx + half_span, ruler_y), ScanmonHUD.PH_INK_DIM, 1.0)

		var heading_deg: float = fposmod(-rad_to_deg(yaw_rad), 360.0)
		var px_per_deg: float = half_span / 65.0
		var center_step: int = int(floor(heading_deg / 15.0))
		for k in range(center_step - 5, center_step + 6):
			var deg_mod: int = posmod(k * 15, 360)
			var diff: float = wrapf(float(deg_mod) - heading_deg, -180.0, 180.0)
			if absf(diff) > 62.0:
				continue
			var tx: float = cx + diff * px_per_deg
			var fade: float = clampf(1.0 - pow(absf(diff) / 62.0, 2.2), 0.0, 1.0)
			var is_major: bool = (deg_mod % 45) == 0
			var tick: Color = ScanmonHUD.PH_INK
			tick.a = (0.9 if is_major else 0.45) * fade
			draw_line(Vector2(tx, ruler_y - (5.0 if is_major else 3.0)), Vector2(tx, ruler_y), tick, 1.0)
			if CARDINALS.has(deg_mod):
				var lbl: String = String(CARDINALS[deg_mod])
				var lw: float = ScanmonHUD.ph_text_w(lbl, ScanmonHUD.PH_FS_SMALL, true)
				ScanmonHUD.ph_text(self, Vector2(tx - lw * 0.5, ruler_y - 11.0), lbl, ScanmonHUD.PH_FS_SMALL, false, -1.0, fade, true)

		# Tracked objective pin on the ruler, clamped to the visible arc.
		if tracked_active:
			var rel: float = wrapf(tracked_bearing_deg - heading_deg, -180.0, 180.0)
			var wx: float = cx + clampf(rel, -62.0, 62.0) * px_per_deg
			draw_rect(Rect2(wx - 3.0, ruler_y - 3.0, 6.0, 6.0), ScanmonHUD.PH_INK, true)

		# Heading caret.
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - 4.0, ruler_y + 1.0), Vector2(cx + 4.0, ruler_y + 1.0), Vector2(cx, ruler_y + 6.0),
		]), ScanmonHUD.PH_INK)

		var cap: String = get_caption()
		var cw: float = minf(ScanmonHUD.ph_text_w(cap, ScanmonHUD.PH_FS_BODY), size.x - 24.0)
		ScanmonHUD.ph_text(self, Vector2(cx - cw * 0.5, size.y - 13.0), cap, ScanmonHUD.PH_FS_BODY, false, size.x - 24.0)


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
	var fade_alpha: float = 1.0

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
		fade_alpha = 1.0
		queue_redraw()

	func clear_banner() -> void:
		banner_id = ""
		title_text = ""
		payload = {}
		queue_redraw()

	func get_action_line() -> String:
		var parts := PackedStringArray()
		if not primary_label.is_empty():
			parts.append(("[%s] %s" % [primary_key, primary_label]) if not primary_key.is_empty() else primary_label)
		if not secondary_label.is_empty():
			parts.append(("[%s] %s" % [secondary_key, secondary_label]) if not secondary_key.is_empty() else secondary_label)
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

	func _draw_action(right_x: float, key: String, label: String, hovered: bool, a: float) -> Rect2:
		var kw: float = ScanmonHUD.ph_keycap_w(key) if not key.is_empty() else 0.0
		var lw: float = ScanmonHUD.ph_text_w(label, ScanmonHUD.PH_FS_SMALL)
		var w: float = kw + lw + (18.0 if kw > 0.0 else 12.0)
		var r := Rect2(right_x - w, (size.y - 26.0) * 0.5, w, 26.0)
		ScanmonHUD.ph_plate(self, r, true, a * (1.0 if hovered else 0.8))
		var tx: float = r.position.x + 6.0
		if kw > 0.0:
			ScanmonHUD.ph_keycap(self, Rect2(tx, r.position.y + 4.0, kw, 18.0), key, a)
			tx += kw + 6.0
		ScanmonHUD.ph_text(self, Vector2(tx, r.get_center().y), label, ScanmonHUD.PH_FS_SMALL, false, -1.0, a)
		return r

	func _draw() -> void:
		if not is_active() or size.x < 160.0:
			return
		var a: float = clampf(fade_alpha, 0.0, 1.0)
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size), false, a)
		_prim_rect = Rect2()
		_sec_rect = Rect2()
		var right_x: float = size.x - 10.0
		if not secondary_label.is_empty():
			_sec_rect = _draw_action(right_x, secondary_key, secondary_label, _hov_sec, a)
			right_x = _sec_rect.position.x - 6.0
		if not primary_label.is_empty():
			_prim_rect = _draw_action(right_x, primary_key, primary_label, _hov_prim, a)
			right_x = _prim_rect.position.x - 10.0
		var max_tw: float = maxf(80.0, right_x - 14.0)
		if subtitle_text.is_empty():
			ScanmonHUD.ph_text(self, Vector2(14.0, size.y * 0.5), title_text, ScanmonHUD.PH_FS_TITLE, false, max_tw, a)
		else:
			ScanmonHUD.ph_text(self, Vector2(14.0, size.y * 0.5 - 9.0), title_text, ScanmonHUD.PH_FS_TITLE, false, max_tw, a)
			ScanmonHUD.ph_text(self, Vector2(14.0, size.y * 0.5 + 10.0), subtitle_text, ScanmonHUD.PH_FS_SMALL, true, max_tw, a)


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

	var _hp_trail: float = 1.0
	var _wp_rects: Array[Rect2] = []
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
		_hp_trail = clampf(hp / maxf(hp_max, 1.0), 0.0, 1.0)
		set_process(false)

	func _set_hp(n_hp: float, n_max: float, snap: bool) -> void:
		var prev_r: float = clampf(hp / maxf(hp_max, 1.0), 0.0, 1.0)
		hp_max = maxf(n_max, 1.0)
		hp = clampf(n_hp, 0.0, hp_max)
		var new_r: float = hp / hp_max
		if snap or not visible:
			# A new subject, or a hidden header: no damage trail to play.
			_hp_trail = new_r
			set_process(false)
		elif new_r < prev_r:
			_hp_trail = maxf(_hp_trail, prev_r)
			set_process(true)
		elif new_r > _hp_trail:
			_hp_trail = new_r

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
		queue_redraw()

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
		queue_redraw()

	func set_status_tags(tags: Array) -> void:
		status_tags.clear()
		for t in tags:
			var ts := String(t).strip_edges().to_upper()
			if not ts.is_empty():
				status_tags.append(ts)
		queue_redraw()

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
			state_s = ("BREAK 2× %.1fs" % stagger_remaining_s) if kind == "boss" else "STAGGERED"
		return {
			"name": display_name,
			"hp": "%d/%d" % [int(round(hp)), int(round(hp_max))],
			"allies": ("%d %s" % [allies_on_field, "ALLY" if allies_on_field == 1 else "ALLIES"]) if allies_on_field > 0 else "",
			"chain": ("CHAIN ×%d" % chain_count) if chain_count > 0 else "",
			"state": state_s,
			"subtitle": subtitle,
		}

	func _process(delta: float) -> void:
		var target_r: float = clampf(hp / maxf(hp_max, 1.0), 0.0, 1.0)
		if _hp_trail > target_r + 0.002:
			_hp_trail = maxf(target_r, _hp_trail - delta * 0.48)
			queue_redraw()
		else:
			set_process(false)

	func _gui_input(event: InputEvent) -> void:
		if kind != "boss" or _wp_rects.is_empty():
			return
		if event is InputEventMouseMotion:
			var pt := (event as InputEventMouseMotion).position
			var hov: int = -1
			for i in range(_wp_rects.size()):
				if _wp_rects[i].has_point(pt):
					hov = i
			if hov != _hover_wp:
				_hover_wp = hov
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hov >= 0 else Control.CURSOR_ARROW
				queue_redraw()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				for i in range(_wp_rects.size()):
					if _wp_rects[i].has_point(mb.position):
						press_weakpoint(i)
						accept_event()
						return

	func _draw() -> void:
		if size.x < 200.0 or display_name.is_empty():
			return
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size))
		var strs: Dictionary = get_display_strings()
		var pad: float = 12.0
		var x0: float = pad
		var x1: float = size.x - pad
		var row1: float = 17.0

		# Row 1: name, quiet context, state, HP numbers.
		var hp_w: float = ScanmonHUD.ph_text_right(self, Vector2(x1, row1), String(strs["hp"]), ScanmonHUD.PH_FS_BODY, false, 1.0, true)
		var right_x: float = x1 - hp_w - 10.0
		if not String(strs["state"]).is_empty():
			var sw: float = ScanmonHUD.ph_text_w(String(strs["state"]), ScanmonHUD.PH_FS_SMALL) + 12.0
			var sr := Rect2(right_x - sw, row1 - 9.0, sw, 18.0)
			draw_rect(sr, ScanmonHUD.PH_INK, true)
			var f: Font = UIKit.font_medium()
			var sby: float = sr.get_center().y + (f.get_ascent(ScanmonHUD.PH_FS_SMALL) - f.get_descent(ScanmonHUD.PH_FS_SMALL)) * 0.5
			draw_string(f, Vector2(sr.position.x + 6.0, sby), String(strs["state"]), HORIZONTAL_ALIGNMENT_LEFT, -1, ScanmonHUD.PH_FS_SMALL, ScanmonHUD.PH_INK_DARK)
			right_x = sr.position.x - 10.0
		var ctx := PackedStringArray()
		for key in ["subtitle", "allies", "chain"]:
			if not String(strs[key]).is_empty():
				ctx.append(String(strs[key]))
		for tg in status_tags:
			if ctx.size() < 4:
				ctx.append(tg)
		var ctx_s: String = " · ".join(ctx)
		var ctx_w: float = ScanmonHUD.ph_text_w(ctx_s, ScanmonHUD.PH_FS_SMALL) if not ctx_s.is_empty() else 0.0
		var name_max: float = maxf(80.0, right_x - x0 - (ctx_w + 12.0 if ctx_w > 0.0 else 0.0))
		var nw: float = ScanmonHUD.ph_text(self, Vector2(x0, row1), display_name, ScanmonHUD.PH_FS_TITLE, false, name_max)
		if ctx_w > 0.0:
			ScanmonHUD.ph_text(self, Vector2(x0 + nw + 12.0, row1 + 1.0), ctx_s, ScanmonHUD.PH_FS_SMALL, true, maxf(20.0, right_x - (x0 + nw + 12.0)))

		# Row 2: HP bar with damage trail, then the break gauge.
		var hp_r: float = clampf(hp / maxf(hp_max, 1.0), 0.0, 1.0)
		ScanmonHUD.ph_bar(self, Rect2(x0, 31.0, x1 - x0, 8.0), hp_r, 1.0, _hp_trail)
		var brk_r: float = clampf(poise / maxf(poise_max, 1.0), 0.0, 1.0)
		if staggered and kind == "boss":
			brk_r = clampf(stagger_remaining_s / stagger_total_s, 0.0, 1.0)
		ScanmonHUD.ph_bar(self, Rect2(x0, 42.0, x1 - x0, 3.0), brk_r, 0.85)

		# Row 3 (boss only): weakpoints as equal segments.
		_wp_rects.clear()
		if kind != "boss" or weakpoints.is_empty():
			return
		var seg_gap: float = 8.0
		var seg_w: float = ((x1 - x0) - seg_gap * float(weakpoints.size() - 1)) / float(weakpoints.size())
		for i in range(weakpoints.size()):
			var wp: Dictionary = weakpoints[i]
			var r := Rect2(x0 + float(i) * (seg_w + seg_gap), 50.0, seg_w, 16.0)
			_wp_rects.append(r)
			var is_broken: bool = bool(wp["broken"])
			var is_target: bool = (not is_broken) and String(wp["id"]) == active_weakpoint_id
			ScanmonHUD.ph_plate(self, r, is_target or _hover_wp == i, 0.55 if is_broken else 1.0)
			var right_s: String = "BROKEN" if is_broken else "%d/%d" % [int(wp["hp"]), int(wp["max_hp"])]
			var rw: float = ScanmonHUD.ph_text_right(self, Vector2(r.end.x - 6.0, r.get_center().y), right_s, ScanmonHUD.PH_FS_SMALL, true, 1.0, true)
			ScanmonHUD.ph_text(self, Vector2(r.position.x + 6.0, r.get_center().y), String(wp["label"]), ScanmonHUD.PH_FS_SMALL, is_broken or not is_target, r.size.x - rw - 18.0)
			if not is_broken:
				ScanmonHUD.ph_bar(self, Rect2(r.position.x, r.end.y - 2.0, r.size.x, 2.0), float(wp["hp"]) / float(wp["max_hp"]))


# =============================================================================
# Bottom-left: the one event ticker
# =============================================================================
class EventTicker extends Control:
	var message: String = ""
	var value_text: String = ""
	var fade_alpha: float = 1.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func show_message(msg: String, value: String = "") -> void:
		message = msg.strip_edges().to_upper()
		value_text = value.strip_edges().to_upper()
		fade_alpha = 1.0
		visible = not message.is_empty()
		queue_redraw()

	func get_wanted_width() -> float:
		var w: float = ScanmonHUD.ph_text_w(message, ScanmonHUD.PH_FS_SMALL) + 20.0
		if not value_text.is_empty():
			w += ScanmonHUD.ph_text_w(value_text, ScanmonHUD.PH_FS_SMALL, true) + 12.0
		return ceilf(w)

	func set_fade_alpha(a: float) -> void:
		fade_alpha = clampf(a, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		if message.is_empty() or size.x < 40.0:
			return
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size), false, fade_alpha)
		var vw: float = 0.0
		if not value_text.is_empty():
			vw = ScanmonHUD.ph_text_right(self, Vector2(size.x - 10.0, size.y * 0.5), value_text, ScanmonHUD.PH_FS_SMALL, true, fade_alpha, true) + 12.0
		ScanmonHUD.ph_text(self, Vector2(10.0, size.y * 0.5), message, ScanmonHUD.PH_FS_SMALL, false, size.x - vw - 20.0, fade_alpha)


# =============================================================================
# Bottom-center: dock tile. Combat actions and the mode switch share this one geometry.
# =============================================================================
class DockTile extends Control:
	signal pressed

	var tile_kind: String = "action"  # "action" | "mode_switch"
	var label_text: String = ""
	var key_text: String = ""
	var kicker_text: String = ""
	var icon_kind: String = ""
	var portrait_tex: Texture2D = null
	var cooldown_ratio: float = 0.0
	var show_keycap: bool = true
	var control_mode: String = "trainer"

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

	func configure_tile(p_kind: String, p_label: String, p_key: String, p_icon: String, p_kicker: String = "", p_portrait: Texture2D = null) -> void:
		var n_label: String = p_label.strip_edges().to_upper()
		var n_key: String = p_key.strip_edges().to_upper()
		if p_kind == tile_kind and n_label == label_text and n_key == key_text and p_icon == icon_kind and p_kicker == kicker_text and p_portrait == portrait_tex:
			return
		tile_kind = p_kind
		label_text = n_label
		key_text = n_key
		icon_kind = p_icon
		kicker_text = p_kicker
		if p_portrait != portrait_tex and p_portrait != null:
			_settle_frames = 18
			set_process(true)
		portrait_tex = p_portrait
		var full: String = ("%s %s" % [kicker_text, label_text]).strip_edges()
		tooltip_text = ("%s [%s]" % [full, key_text]) if not key_text.is_empty() else full
		queue_redraw()

	func set_cooldown_ratio(r: float) -> void:
		var clamped := clampf(r, 0.0, 1.0)
		if absf(clamped - cooldown_ratio) > 0.002:
			cooldown_ratio = clamped
			queue_redraw()

	func set_show_keycap(show: bool) -> void:
		if show_keycap != show:
			show_keycap = show
			queue_redraw()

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
		var ready_now: bool = cooldown_ratio <= 0.008
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size), _hovered or _pressed_down, 1.0 if ready_now else 0.7)
		var top_y: float = 17.0
		var tx: float = 7.0
		if show_keycap and not key_text.is_empty():
			var kw: float = ScanmonHUD.ph_keycap_w(key_text)
			ScanmonHUD.ph_keycap(self, Rect2(tx, top_y - 9.0, kw, 18.0), key_text, 1.0 if ready_now else 0.6)
			tx += kw + 6.0
		if portrait_tex != null:
			draw_texture_rect(portrait_tex, Rect2(size.x - 31.0, 5.0, 24.0, 24.0), false)
		elif not kicker_text.is_empty():
			ScanmonHUD.ph_text(self, Vector2(tx, top_y), kicker_text, ScanmonHUD.PH_FS_SMALL, true, size.x - tx - 6.0)
		var lw: float = minf(ScanmonHUD.ph_text_w(label_text, ScanmonHUD.PH_FS_SMALL), size.x - 10.0)
		ScanmonHUD.ph_text(self, Vector2((size.x - lw) * 0.5, size.y - 17.0), label_text, ScanmonHUD.PH_FS_SMALL, not ready_now, size.x - 10.0)
		if not ready_now:
			ScanmonHUD.ph_bar(self, Rect2(0.0, size.y - 3.0, size.x, 3.0), 1.0 - cooldown_ratio)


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
				changed = true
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
			var rate: float = 12.0 if target_a > _display_alpha else 4.5
			_display_alpha = lerpf(_display_alpha, target_a, clampf(delta * rate, 0.0, 1.0))
			queue_redraw()
		elif target_a <= 0.0:
			_display_alpha = 0.0
			queue_redraw()
			set_process(false)

	func _draw() -> void:
		if _display_alpha <= 0.015:
			return
		var a: float = _display_alpha
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size), false, a)
		ScanmonHUD.ph_bar(self, Rect2(3.0, 3.0, size.x - 6.0, size.y - 6.0), stamina_ratio, a * (0.6 if is_exhausted else 1.0))


# =============================================================================
# Bottom-right: the one contextual prompt (placeholder until the companion widget draws it)
# =============================================================================
class ContextPrompt extends Control:
	signal prompt_clicked(action_id: String)

	var prompt_text: String = ""
	var keycap_text: String = ""
	var action_id: String = ""
	var fade_alpha: float = 1.0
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

	func configure_prompt(p_text: String, p_keycap: String, p_action: String) -> void:
		prompt_text = p_text.strip_edges()
		keycap_text = p_keycap.strip_edges().to_upper()
		action_id = p_action
		fade_alpha = 1.0
		queue_redraw()

	func get_text_left() -> float:
		return (ScanmonHUD.ph_keycap_w(keycap_text) + 18.0) if not keycap_text.is_empty() else 10.0

	func measure(max_w: float) -> Vector2:
		## Wanted size within max_w: one line when it fits, else wrapped to at most two lines.
		var f: Font = UIKit.font_medium()
		var left: float = get_text_left()
		var one_w: float = f.get_string_size(prompt_text, HORIZONTAL_ALIGNMENT_LEFT, -1, ScanmonHUD.PH_FS_BODY).x
		if left + one_w + 10.0 <= max_w:
			return Vector2(ceilf(left + one_w + 10.0), ScanmonHUD.PROMPT_LINE_H + 18.0)
		return Vector2(max_w, ScanmonHUD.PROMPT_LINE_H * 2.0 + 18.0)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				prompt_clicked.emit(action_id)
				accept_event()

	func _draw() -> void:
		if prompt_text.is_empty() or size.x < 60.0:
			return
		var a: float = clampf(fade_alpha, 0.0, 1.0)
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size), _hovered, a)
		if not keycap_text.is_empty():
			ScanmonHUD.ph_keycap(self, Rect2(8.0, (size.y - 18.0) * 0.5, ScanmonHUD.ph_keycap_w(keycap_text), 18.0), keycap_text, a)
		var f: Font = UIKit.font_medium()
		var left: float = get_text_left()
		var c: Color = ScanmonHUD.PH_INK
		c.a = a
		var lines: int = 2 if size.y > ScanmonHUD.PROMPT_LINE_H + 20.0 else 1
		var first_by: float = (size.y - float(lines) * ScanmonHUD.PROMPT_LINE_H) * 0.5 + f.get_ascent(ScanmonHUD.PH_FS_BODY) + 1.0
		draw_multiline_string(f, Vector2(left, first_by), prompt_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - left - 10.0, ScanmonHUD.PH_FS_BODY, lines, c, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND, TextServer.JUSTIFICATION_NONE)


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
		material_text = p_material
		quirk_text = p_quirk
		swatches = p_swatches
		queue_redraw()

	func _draw() -> void:
		ScanmonHUD.ph_plate(self, Rect2(Vector2.ZERO, size))
		ScanmonHUD.ph_text(self, Vector2(14.0, 18.0), "MATERIAL ORIGIN", ScanmonHUD.PH_FS_SMALL, true)
		ScanmonHUD.ph_text(self, Vector2(14.0, 40.0), origin_text, ScanmonHUD.PH_FS_TITLE, false, size.x - 28.0)
		for i in range(mini(swatches.size(), 4)):
			draw_rect(Rect2(14.0 + float(i) * 26.0, 56.0, 20.0, 20.0), swatches[i], true)
		ScanmonHUD.ph_text(self, Vector2(14.0, 92.0), material_text, ScanmonHUD.PH_FS_SMALL, true, size.x - 28.0)
		if not quirk_text.is_empty():
			var f: Font = UIKit.font_regular()
			draw_multiline_string(f, Vector2(14.0, 104.0 + f.get_ascent(ScanmonHUD.PH_FS_SMALL)), quirk_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 28.0, ScanmonHUD.PH_FS_SMALL, 2, ScanmonHUD.PH_INK)


# =============================================================================
# ScanmonHUD root state
# =============================================================================
var _trainer_callsign: String = "KAI"
var _control_mode: String = "trainer"  # "trainer" | "synchro"
var _active_district_label: String = "WASHINGTON SQUARE  ·  NYC"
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
var _squad_header: SquadHeader = null
var _squad_cards: Array[SquadCard] = []
var _reserve_chip: ReserveChip = null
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
	_squad_header = SquadHeader.new()
	_squad_header.name = "SquadHeader"
	_squad_header.party_pressed.connect(func():
		open_director_pressed.emit("social")
		open_room_lobby_pressed.emit()
	)
	root.add_child(_squad_header)

	for i in range(3):
		var card := SquadCard.new()
		card.name = "SquadCard_%d" % (i + 1)
		var s_idx: int = i
		card.pressed.connect(func(): _on_squad_card_clicked(s_idx))
		root.add_child(card)
		_squad_cards.append(card)

	_reserve_chip = ReserveChip.new()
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
	_compass.set_location(_active_district_label)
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
# Layout: every zone rect is computed here, by hand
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
	var zones: Dictionary = {
		"top_left": [], "top_center": [], "bottom_left": [], "bottom_center": [], "bottom_right": [], "world": [], "panels": [],
	}

	# --- Top-left: squad stack ---
	var y: float = EDGE_MARGIN_Y
	var r_head := Rect2(mx, y, SQUAD_W, SQUAD_HEADER_H)
	_place(_squad_header, r_head)
	zones["top_left"].append(r_head)
	y += SQUAD_HEADER_H + SQUAD_GAP
	for card in _squad_cards:
		if not card.visible:
			continue
		var r_card := Rect2(mx, y, SQUAD_W, SQUAD_CARD_H)
		_place(card, r_card)
		zones["top_left"].append(r_card)
		y += SQUAD_CARD_H + SQUAD_GAP
	if _reserve_chip.visible:
		var r_chip := Rect2(mx, y, minf(SQUAD_W, _reserve_chip.get_wanted_width()), RESERVE_CHIP_H)
		_place(_reserve_chip, r_chip)
		zones["top_left"].append(r_chip)
		y += RESERVE_CHIP_H + SQUAD_GAP
	if _reserve_drawer.visible:
		var rows: int = clampi(_reserve_list.get_child_count(), 1, RESERVE_VISIBLE_ROWS)
		var r_drawer := Rect2(mx, y, SQUAD_W, float(rows) * RESERVE_ROW_H + 12.0)
		_place(_reserve_drawer, r_drawer)
		_place(_reserve_scroll, Rect2(6.0, 6.0, r_drawer.size.x - 12.0, r_drawer.size.y - 12.0))
		zones["top_left"].append(r_drawer)

	# --- Top-center: the single occupant ---
	var slot_w: float = clampf(vp.x * 0.40, 380.0, 560.0)
	slot_w = minf(slot_w, vp.x - 2.0 * (mx + SQUAD_W + ZONE_GAP))
	var occ_h: float = COMPASS_H
	var occ_w: float = minf(slot_w, 420.0)
	var occ_ctrl: Control = _compass
	match _top_occupant:
		"boss":
			occ_ctrl = _encounter
			occ_h = minf(BOSS_HEADER_H, BOSS_HEADER_MAX_H)
			occ_w = slot_w
		"rival":
			occ_ctrl = _encounter
			occ_h = RIVAL_HEADER_H
			occ_w = minf(slot_w, 460.0)
		"alert":
			occ_ctrl = _alert
			occ_h = ALERT_H
			occ_w = slot_w
	var r_top := Rect2(roundf((vp.x - occ_w) * 0.5), TOP_SLOT_Y, occ_w, occ_h)
	_place(occ_ctrl, r_top)
	zones["top_center"].append(r_top)

	# --- Bottom row: ticker, dock, companion ---
	var tiles: Array = _dock.get_visible_tiles()
	var bottom: Dictionary = compute_bottom_layout(vp, tiles.size(), _touch_mode, _wanted_prompt_size(vp, tiles.size()))
	var r_dock: Rect2 = bottom["dock"]
	var tile_w: float = float(bottom["tile_w"])
	_place(_dock, r_dock)
	for i in range(tiles.size()):
		_place(tiles[i] as Control, Rect2(float(i) * (tile_w + DOCK_GAP), 0.0, tile_w, DOCK_TILE_SIZE.y))
	if not tiles.is_empty():
		zones["bottom_center"].append(r_dock)
	var r_stam := Rect2(roundf(r_dock.get_center().x - STAMINA_SIZE.x * 0.5), r_dock.position.y - STAMINA_SIZE.y - 8.0, STAMINA_SIZE.x, STAMINA_SIZE.y)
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

	var r_ticker: Rect2 = bottom["ticker"]
	if _ticker.visible:
		r_ticker.size.x = clampf(_ticker.get_wanted_width(), minf(TICKER_MIN_W, r_ticker.size.x), r_ticker.size.x)
		_place(_ticker, r_ticker)
		zones["bottom_left"].append(r_ticker)

	# --- On-demand panel ---
	var r_swatch := Rect2(vp.x - mx - SWATCH_SIZE.x, roundf((vp.y - SWATCH_SIZE.y) * 0.5), SWATCH_SIZE.x, SWATCH_SIZE.y)
	_place(_swatch_panel, r_swatch)
	if _swatch_panel.visible:
		zones["panels"].append(r_swatch)

	_zone_rects = zones
	layout_changed.emit()


func _wanted_prompt_size(vp: Vector2, tile_count: int) -> Vector2:
	if _prompt == null or not _prompt.visible:
		return Vector2.ZERO
	var avail: float = compute_bottom_layout(vp, tile_count, _touch_mode, Vector2(PROMPT_MAX_W, 0.0))["prompt_max_w"]
	return _prompt.measure(avail)


static func compute_bottom_layout(vp: Vector2, tile_count: int, touch: bool, prompt_size: Vector2) -> Dictionary:
	## Pure geometry for the bottom row. Guarantees at least DOCK_COMPANION_MIN_GAP between the
	## dock and the companion zone: the dock first slides left, then its tiles narrow.
	var mx: float = safe_margin_x(vp.x)
	var n: int = maxi(tile_count, 1)
	var tile_w: float = DOCK_TILE_SIZE.x
	var dock_w: float = float(n) * tile_w + float(n - 1) * DOCK_GAP
	var dock_y: float = vp.y - EDGE_MARGIN_Y - DOCK_TILE_SIZE.y
	if touch:
		# Touch: the same tiles sit in the bottom-right slot the touch controls leave free.
		var r_touch := Rect2(vp.x - mx - dock_w, vp.y - 18.0 - DOCK_TILE_SIZE.y, dock_w, DOCK_TILE_SIZE.y)
		return {
			"dock": r_touch, "tile_w": tile_w, "companion": Rect2(vp.x - mx, vp.y - EDGE_MARGIN_Y, 0.0, 0.0),
			"prompt": Rect2(), "prompt_max_w": 0.0,
			"ticker": Rect2(mx, vp.y - 148.0, minf(TICKER_MAX_W, r_touch.position.x - ZONE_GAP - mx), TICKER_H),
		}

	var r_comp := Rect2(vp.x - mx - COMPANION_SIZE, vp.y - EDGE_MARGIN_Y - COMPANION_SIZE, COMPANION_SIZE, COMPANION_SIZE)
	var prompt_right: float = r_comp.position.x - 10.0
	var dock_x: float = roundf((vp.x - dock_w) * 0.5)
	var need: float = maxf(PROMPT_MIN_W, minf(prompt_size.x, PROMPT_MAX_W))
	var avail: float = prompt_right - (dock_x + dock_w + DOCK_COMPANION_MIN_GAP)
	if avail < need:
		var min_dock_x: float = mx + TICKER_MIN_W + ZONE_GAP
		dock_x = maxf(min_dock_x, dock_x - (need - avail))
		avail = prompt_right - (dock_x + dock_w + DOCK_COMPANION_MIN_GAP)
	if avail < need:
		var fit_w: float = prompt_right - need - DOCK_COMPANION_MIN_GAP - dock_x
		tile_w = clampf(floorf((fit_w - float(n - 1) * DOCK_GAP) / float(n)), DOCK_TILE_MIN_W, DOCK_TILE_SIZE.x)
		dock_w = float(n) * tile_w + float(n - 1) * DOCK_GAP
		avail = prompt_right - (dock_x + dock_w + DOCK_COMPANION_MIN_GAP)
	var prompt_max_w: float = clampf(avail, 0.0, PROMPT_MAX_W)
	var r_prompt := Rect2()
	if prompt_size.x > 1.0 and prompt_max_w > 40.0:
		var pw: float = minf(prompt_size.x, prompt_max_w)
		r_prompt = Rect2(prompt_right - pw, r_comp.end.y - prompt_size.y, pw, prompt_size.y)
	var r_dock := Rect2(dock_x, dock_y, dock_w, DOCK_TILE_SIZE.y)
	return {
		"dock": r_dock, "tile_w": tile_w, "companion": r_comp, "prompt": r_prompt, "prompt_max_w": prompt_max_w,
		"ticker": Rect2(mx, vp.y - EDGE_MARGIN_Y - TICKER_H, maxf(0.0, minf(TICKER_MAX_W, dock_x - ZONE_GAP - mx)), TICKER_H),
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
		_encounter.set_boss_state(state)
	elif was_active and _rival_visible:
		_restore_rival_header()
	if was_active != _boss_active:
		_arbitrate_top_center()


var _rival_cache: Dictionary = {"name": "", "sub": "", "coh": 1.0, "coh_max": 1.0, "poi": 1.0, "poi_max": 1.0, "stag": false}
var _rival_tags: Array = []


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
		var keys: String = _alert.get_action_line()
		show_toast(("%s  ·  %s" % [_alert.title_text, keys]) if not keys.is_empty() else _alert.title_text, 4.0)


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
	if _compass != null:
		_compass.set_tracked_objective(title, mode_kind, bearing_deg, distance_m, active)


func set_active_quest_tracker(title: String, _hint: String = "") -> void:
	## Top-left stays squad only: the active quest is the compass objective line.
	if _compass != null:
		_compass.set_quest(title)


func set_district_label(district_name: String) -> void:
	var norm := district_name.strip_edges().to_upper()
	if norm.is_empty():
		return
	_active_district_label = norm
	if _compass != null:
		_compass.set_location(_active_district_label)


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
	_reserve_open = not _reserve_open
	_reserve_drawer.visible = _reserve_open
	_reserve_chip.configure_reserve(maxi(0, get_roster_pill_count() - 3), _reserve_open)
	_relayout()


# =============================================================================
# Public API
# =============================================================================

func set_control_mode(mode: String) -> void:
	var norm := "synchro" if mode.strip_edges().to_lower() == "synchro" else "trainer"
	_control_mode = norm
	_apply_control_mode_tiles()
	_refresh_squad_header()


func get_control_mode() -> String:
	return _control_mode


func _apply_control_mode_tiles() -> void:
	if _dock == null or _tile_basic == null:
		return
	var lead_name: String = "KILNMUG"
	var lead_tex: Texture2D = null
	var any_deployed: bool = false
	for e in _squad_entries:
		if bool(e.get("active", false)):
			any_deployed = true
		if bool(e.get("is_lead", false)):
			lead_name = String(e.get("display_name", "KILNMUG"))
			var bp := _find_blueprint_for_species(String(e.get("species_id", "")), int(e.get("roster_idx", 0)))
			lead_tex = _resolve_portrait_texture(bp)

	var is_sync: bool = (_control_mode == "synchro")
	var prev_visible: int = _dock.get_visible_tiles().size()
	if not is_sync:
		_tile_basic.configure_tile("action", "HUSS!", "J", "focus")
		_tile_core2.configure_tile("action", "RECALL" if any_deployed else "SEND OUT", "Q", "recall")
		_tile_sig.configure_tile("action", "TEAM UP", "E", "burst")
		_tile_switch.configure_tile("mode_switch", lead_name.left(10), "V", "sync", "PLAY AS", lead_tex)
	else:
		var m: Array[Dictionary] = _cached_synchro_moves
		_tile_basic.configure_tile("action", String(m[0].get("name", "RIM BASH")), "LMB", String(m[0].get("channel", "Kinetic")))
		_tile_core1.configure_tile("action", String(m[1].get("name", "SCALD POUR")), "Q", String(m[1].get("channel", "Fluid")))
		_tile_core2.configure_tile("action", String(m[2].get("name", "HANDLE VAULT")), "E", String(m[2].get("channel", "Kinetic")))
		_tile_sig.configure_tile("action", String(m[3].get("name", "KILN SURGE")), "R", String(m[3].get("channel", "Thermal")))
		_tile_switch.configure_tile("mode_switch", "TRAINER", "V", "scout", "SWITCH TO", null)
	_tile_switch.control_mode = _control_mode
	# Touch: the touch arc already carries the basic strike, so the dock drops that tile.
	_tile_basic.visible = not _touch_mode
	_tile_core1.visible = is_sync
	_tile_core2.visible = true
	_tile_sig.visible = true
	_tile_switch.visible = true
	if _dock.get_visible_tiles().size() != prev_visible:
		_relayout()


func get_dock_tiles() -> Array:
	## Visible dock tiles, left to right.
	return _dock.get_visible_tiles() if _dock != null else []


func get_action_dock() -> ActionDock:
	return _dock


func update_cooldowns(ratios: Dictionary) -> void:
	if _tile_basic == null:
		return
	if ratios.has("basic"):
		_tile_basic.set_cooldown_ratio(float(ratios["basic"]))
	if ratios.has("core_1"):
		_tile_core1.set_cooldown_ratio(float(ratios["core_1"]))
	if ratios.has("core_2"):
		_tile_core2.set_cooldown_ratio(float(ratios["core_2"]))
	if ratios.has("signature"):
		_tile_sig.set_cooldown_ratio(float(ratios["signature"]))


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


func set_squad_live_state(trainer_callsign: String, control_mode: String, squad_entries: Array) -> void:
	if not trainer_callsign.strip_edges().is_empty():
		_trainer_callsign = trainer_callsign.strip_edges().to_upper()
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
	_refresh_squad_header()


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
	_refresh_squad_header()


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
	var reserve_cnt: int = maxi(0, source.size() - 3)
	if reserve_cnt <= 0:
		_reserve_open = false
	if _reserve_chip != null:
		_reserve_chip.configure_reserve(reserve_cnt, _reserve_open)
	if _reserve_drawer != null:
		_reserve_drawer.visible = _reserve_open and reserve_cnt > 0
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
			_reserve_open = false
			_reserve_drawer.visible = false
			_reserve_chip.configure_reserve(maxi(0, get_roster_pill_count() - 3), false)
			_relayout()
			specimen_selected.emit(pick_idx)
		)
		_reserve_list.add_child(row)
	_relayout()


func _refresh_squad_header() -> void:
	if _squad_header == null:
		return
	var active_n: int = 0
	var lead_name: String = "KILNMUG"
	for e in _squad_entries:
		if bool(e.get("active", false)):
			active_n += 1
		if bool(e.get("is_lead", false)):
			lead_name = String(e.get("display_name", "KILNMUG"))
	var status: String = ("PLAYING %s" % lead_name.to_upper().left(10)) if _control_mode == "synchro" else ("SQUAD %d" % maxi(1, active_n))
	var party: String = ""
	if _room_peer_count > 0:
		party = "PARTY %s · %d" % [_room_code_label if not _room_code_label.is_empty() else "LIVE", _room_peer_count]
	_squad_header.configure(_trainer_callsign, status, party)


func set_room_peer_count(count: int, room_code: String = "") -> void:
	_room_peer_count = maxi(count, 0)
	_room_code_label = room_code.strip_edges().to_upper()
	_refresh_squad_header()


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


func show_companion_whisper(text: String, keycap: String = "", mood: String = "curious", duration_s: float = 5.5, action_id: String = "") -> void:
	set_companion_mood(mood)
	_prompt_lumi = {"text": text.strip_edges(), "keycap": keycap.strip_edges().to_upper(), "action_id": action_id}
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
	var key: String = "F"
	if clean.begins_with("[") and clean.find("]") > 1 and clean.find("]") <= 4:
		var end_b := clean.find("]")
		key = clean.substr(1, end_b - 1).strip_edges().to_upper()
		clean = clean.substr(end_b + 1).strip_edges()
	if clean.is_empty():
		hide_interact_prompt()
		return
	_prompt_interact = {"text": clean, "keycap": key, "action_id": ""}
	_refresh_prompt()


func hide_interact_prompt() -> void:
	if _prompt_interact.is_empty():
		return
	_prompt_interact_raw = ""
	_prompt_interact = {}
	_refresh_prompt()


func set_interact_focus_active(active: bool) -> void:
	## True while a world target carries the one [F] focus cue: the HUD then repeats no [F] line.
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
		_prompt.configure_prompt(String(pick["text"]), String(pick.get("keycap", "")), String(pick.get("action_id", "")))
	else:
		_prompt.prompt_text = ""
	# When the companion widget draws the prompt itself, hand it the line and step aside.
	if _lumi_widget != null and _lumi_widget.has_method("set_prompt"):
		_lumi_widget.call("set_prompt", pick)
		_prompt.visible = false
	if was_visible != _prompt.visible or prev_text != _prompt.prompt_text:
		_relayout()


func get_contextual_prompt() -> Dictionary:
	## The one contextual prompt as shown right now.
	if _prompt == null or _prompt.prompt_text.is_empty():
		return {"visible": false, "text": "", "keycap": "", "action_id": ""}
	return {"visible": true, "text": _prompt.prompt_text, "keycap": _prompt.keycap_text, "action_id": _prompt.action_id}


# =============================================================================
# Bottom-left: ticker
# =============================================================================

func show_toast(msg: String, duration: float = 2.6) -> void:
	push_ticker_event(msg, "", duration)


func push_ticker_event(title: String, value: String = "", duration: float = 3.2) -> void:
	if _ticker == null or title.strip_edges().is_empty():
		return
	var was_visible: bool = _ticker.visible
	var prev_w: float = _ticker.get_wanted_width()
	_ticker.show_message(title, value)
	_ticker_timer = maxf(duration, 0.5)
	set_process(true)
	if not was_visible or absf(prev_w - _ticker.get_wanted_width()) > 0.5:
		_relayout()


func get_ticker_state() -> Dictionary:
	return {"visible": _ticker != null and _ticker.visible, "message": _ticker.message if _ticker != null else "", "value": _ticker.value_text if _ticker != null else ""}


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
		_cached_synchro_moves = [
			{"name": String(abilities[0].get("display_name", "RIM BASH")), "channel": _primary_channel(abilities[0], "Kinetic")},
			{"name": String(abilities[1].get("display_name", "SCALD POUR")), "channel": _primary_channel(abilities[1], "Fluid")},
			{"name": String(abilities[2].get("display_name", "HANDLE VAULT")), "channel": _primary_channel(abilities[2], "Kinetic")},
			{"name": String(abilities[3].get("display_name", "KILN SURGE")), "channel": _primary_channel(abilities[3], "Thermal")},
		]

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
	_refresh_squad_header()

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
			_ticker.visible = false
			_relayout()
		else:
			busy = true
			if _ticker_timer < 0.35:
				_ticker.set_fade_alpha(_ticker_timer / 0.35)
	if _alert_timer > 0.0:
		_alert_timer = maxf(0.0, _alert_timer - delta)
		if _alert_timer <= 0.0:
			_alert.clear_banner()
			_arbitrate_top_center()
		else:
			busy = true
			if _alert_timer < 0.45 and _alert.visible:
				_alert.fade_alpha = _alert_timer / 0.45
				_alert.queue_redraw()
	if _prompt_lumi_timer > 0.0:
		_prompt_lumi_timer = maxf(0.0, _prompt_lumi_timer - delta)
		if _prompt_lumi_timer <= 0.0:
			_prompt_lumi = {}
			_refresh_prompt()
		else:
			busy = true
			if _prompt_lumi_timer < 0.45 and _prompt.visible and _prompt_interact.is_empty():
				_prompt.fade_alpha = _prompt_lumi_timer / 0.45
				_prompt.queue_redraw()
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
		"design_system": "unified_structure_pass",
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
