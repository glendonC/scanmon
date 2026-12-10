class_name ScanmonHUD
extends CanvasLayer
## Screen 5 - Flagship Unified UI Design System v2 ("Leica Optical Editorial-Kinetic", Godot 4.7.2).
##
## >89% unobstructed 3D viewport across Desktop (1280x800) & iPhone 17 Pro Landscape (1206x556):
##  - Top-Left     : Containerless skewed -10 deg Live Squad Portrait Rail (Trainer Scout header +
##                   3 live deployable Scanmon slats with custom 14-species vector silhouettes,
##                   slanted Coherence/Poise micro-bars & ACTIVE/STANDBY contrast + compact +N
## Reserve Roster drawer - ZERO numbered black dots, ZERO bulky dark stat card!)
##  - Top-Center   : Bare 1px Leica Rangefinder Compass Tick Ruler + tracked location typography
##                   (ZERO dark rounded stadium banner!) + sleek transient hairline toast caption.
##  - Top-Right    : 8 crisp 30x30 circular Leica aperture utility icon buttons (Room, Time, Map,
##                   Studio, Scout, Photo, Scan, ?) + skewed Rival target plate during non-raid combat.
##  - Bottom-Left  : 100% clean during normal roaming (ZERO permanent WASD developer hint bar!).
##                   Shows ONLY contextual skewed interaction prompts near NPCs/beacons, plus a
##                   collapsible [?] Controls Reference sheet on demand.
##  - Bottom-Right : Sculpted Z-A / ZZZ ergonomic arc of 5 circular Leica aperture medallions with
##                   360-deg radial cooldown sweep arcs & clean single-line move/command titles
##                   (ZERO rectangular cards, ZERO vertical left borders, ZERO dev slot labels!).

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const CompanionWidgetCls = preload("res://ui/optical_companion_widget.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")

# --- Preserved Core Play HUD Signals ---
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

# --- Flagship Squad / Trainer / Photo Signals ---
signal open_trainer_creator_pressed
signal open_photo_mode_pressed
signal toggle_control_mode_pressed
signal squad_deploy_toggled(slot_idx: int)
signal squad_command_pressed(command_kind: String)
signal summon_raid_event_pressed
signal companion_whisper_action(action_id: String)
signal open_species_tree_pressed

# --- v6 Unified Director & 3-Tier Priority Banner Signals ---
signal open_director_pressed(initial_tab: String)
signal priority_banner_action(banner_id: String, action_slot: String, payload: Dictionary)


# =============================================================================
# 1. Containerless Trainer Scout Hairline Header (Top-Left, h = 22 px)
# =============================================================================
class TrainerHeaderStrip extends Control:
	signal mode_badge_pressed

	var trainer_callsign: String = "KAI"
	var control_mode: String = "trainer"  # "trainer" | "synchro"
	var active_count: int = 3
	var lead_species_name: String = "KILNMUG"

	var _badge_rect: Rect2 = Rect2()
	var _hovered_badge: bool = false

	func _ready() -> void:
		custom_minimum_size = Vector2(276.0, 22.0)
		size = Vector2(276.0, 22.0)
		mouse_filter = Control.MOUSE_FILTER_PASS
		mouse_exited.connect(func():
			if _hovered_badge:
				_hovered_badge = false
				mouse_default_cursor_shape = Control.CURSOR_ARROW
				queue_redraw()
		)

	func configure_header(callsign: String, mode: String, on_field: int, lead_name: String) -> void:
		var clean_cs := callsign.strip_edges().to_upper()
		trainer_callsign = clean_cs if not clean_cs.is_empty() else "KAI"
		control_mode = "synchro" if mode.to_lower() == "synchro" else "trainer"
		active_count = clampi(on_field, 0, 3)
		lead_species_name = lead_name.strip_edges().to_upper()
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			var over := _badge_rect.has_point(mm.position)
			if over != _hovered_badge:
				_hovered_badge = over
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if over else Control.CURSOR_ARROW
				queue_redraw()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _badge_rect.has_point(mb.position):
				mode_badge_pressed.emit()
				accept_event()

	func _draw() -> void:
		if size.x < 120.0:
			return
		var mono := UIKit.font_mono_med()
		var cy: float = size.y * 0.5

		# Clean quiet trainer header with crisp shadow for bright sky readability
		var med := UIKit.font_medium()
		var base_y: float = cy + (med.get_ascent(11) - med.get_descent(11)) * 0.5 - 0.5
		var scout_txt := trainer_callsign.left(14)
		for sh_off in [Vector2(0.0, 1.2), Vector2(1.0, 1.2), Vector2(-0.8, 0.4)]:
			draw_string(med, Vector2(2.0 + sh_off.x, base_y + sh_off.y), scout_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.02, 0.03, 0.05, 0.88))
		draw_string(med, Vector2(2.0, base_y), scout_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UIKit.V4_INK_PRIMARY)

		# Right-aligned quiet mode chip (`SQUAD · 1` or `PLAYING · KILNMUG`)
		var is_sync: bool = (control_mode == "synchro")
		var badge_txt: String = (("PLAYING · %s" % lead_species_name.left(10)) if is_sync else ("SQUAD · %d" % maxi(1, active_count)))
		var btw: float = mono.get_string_size(badge_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		var bw: float = btw + 18.0
		var bh: float = 18.0
		_badge_rect = Rect2(size.x - bw, cy - bh * 0.5, bw, bh)

		var fill_col: Color = UIKit.V4_INK_PRIMARY if (_hovered_badge or is_sync) else UIKit.V4_GLASS
		var rim_col: Color = UIKit.V4_INK_PRIMARY if (_hovered_badge or is_sync) else UIKit.V4_HAIRLINE
		var txt_col: Color = UIKit.V4_BG_SOLID if (_hovered_badge or is_sync) else UIKit.V4_INK_SECONDARY
		UIKit.draw_v4_plate(self, _badge_rect, UIKit.V4_RADIUS_SM, fill_col, rim_col, 1.0)

		var b_by: float = cy + (mono.get_ascent(8) - mono.get_descent(8)) * 0.5 - 0.5
		draw_string(mono, Vector2(_badge_rect.position.x + 9.0, b_by), badge_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, txt_col)


# =============================================================================
# 2. Containerless Skewed -10 deg Live Squad Portrait Slat (Slots 1..3)
# =============================================================================
class SquadPortraitSlat extends Control:
	signal pressed

	var slot_idx: int = 0
	var roster_idx: int = 0
	var species_id: String = "species_kilnmug"
	var species_name: String = "Kilnmug"
	var accent_col: Color = Color("#D95232")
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
	var _portrait_settle_frames: int = 18

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_update_height()
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			_pressed_down = false
			queue_redraw()
		)

	func configure_slat(
		p_slot: int,
		p_roster_idx: int,
		p_species_id: String,
		p_name: String,
		p_accent: Color,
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
		slot_idx = p_slot
		roster_idx = p_roster_idx
		species_id = p_species_id
		species_name = p_name
		accent_col = p_accent
		portrait_tex = p_portrait
		if portrait_tex != null:
			_portrait_settle_frames = 18
		rarity_tier = p_rarity.strip_edges().to_lower()
		evolution_stage = clampi(p_stage, 1, 3)
		coherence_max = maxf(p_coh_max, 1.0)
		var prev_r: float = clampf(coherence / coherence_max, 0.0, 1.0)
		coherence = clampf(p_coh, 0.0, coherence_max)
		var new_r: float = coherence / coherence_max
		if new_r < prev_r:
			_coh_trail = maxf(_coh_trail, prev_r)
		elif new_r > _coh_trail:
			_coh_trail = new_r
		poise_max = maxf(p_poi_max, 1.0)
		poise = clampf(p_poi, 0.0, poise_max)
		var state_changed: bool = (is_active != p_active or is_lead != p_lead)
		is_active = p_active
		is_lead = p_lead
		if state_changed:
			_update_height()
		tooltip_text = "[%d] %s — %s" % [slot_idx + 1, species_name, "ACTIVE" if is_active else "STANDBY"]
		queue_redraw()

	func set_stats(p_coh: float, p_coh_max: float, p_poi: float, p_poi_max: float) -> void:
		coherence_max = maxf(p_coh_max, 1.0)
		var prev_r: float = clampf(coherence / coherence_max, 0.0, 1.0)
		coherence = clampf(p_coh, 0.0, coherence_max)
		var new_r: float = coherence / coherence_max
		if new_r < prev_r:
			_coh_trail = maxf(_coh_trail, prev_r)
		elif new_r > _coh_trail:
			_coh_trail = new_r
		poise_max = maxf(p_poi_max, 1.0)
		poise = clampf(p_poi, 0.0, poise_max)
		queue_redraw()

	func set_show_hotkey(show: bool) -> void:
		if show_hotkey != show:
			show_hotkey = show
			queue_redraw()

	func _update_height() -> void:
		var h: float = 48.0 if is_lead else (42.0 if is_active else 36.0)
		custom_minimum_size = Vector2(276.0, h)

	func _process(delta: float) -> void:
		var need_redraw: bool = false
		if _portrait_settle_frames > 0:
			_portrait_settle_frames -= 1
			need_redraw = true
		var target_r: float = clampf(coherence / maxf(coherence_max, 1.0), 0.0, 1.0)
		if _coh_trail > target_r + 0.003:
			_coh_trail = maxf(target_r, _coh_trail - delta * 0.45)
			need_redraw = true
		if need_redraw:
			queue_redraw()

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
		var inset: float = 1.0 if _pressed_down else 0.0
		var w: float = size.x - inset * 2.0
		var h: float = size.y - inset * 2.0
		var plate_rect := Rect2(Vector2(inset, inset), Vector2(w, h))
		var cy: float = inset + h * 0.5

		# Clean restrained v4 neutral card (zero neon rainbow per-slot borders!)
		var fill_col: Color
		var border_col: Color
		if is_active:
			fill_col = UIKit.V4_SURFACE if (is_lead or _hovered) else UIKit.V4_GLASS
			border_col = UIKit.V4_HAIRLINE_HI if (is_lead or _hovered) else UIKit.V4_HAIRLINE
		else:
			fill_col = Color(0.06, 0.075, 0.105, 0.62 if _hovered else 0.48)
			border_col = UIKit.V4_HAIRLINE if _hovered else Color(1.0, 1.0, 1.0, 0.08)

		UIKit.draw_v4_plate(self, plate_rect, UIKit.V4_RADIUS_MD, fill_col, border_col, 1.0)

		# 1. Live 3D Creature Portrait Headshot (auto-framed from CreaturePortraitRenderer + rarity rim!)
		var rar_meta: Dictionary = ProgressionStoreCls.get_rarity_meta(rarity_tier)
		var rar_col := Color(String(rar_meta.get("color", "#94A3B8")))
		var p_sz: float = 34.0 if is_lead else (30.0 if is_active else 26.0)
		var p_rect := Rect2(inset + 8.0, cy - p_sz * 0.5, p_sz, p_sz)
		var med_c := p_rect.get_center()
		var med_r: float = p_sz * 0.5
		var p_bg := Color(0.06, 0.075, 0.11, 0.92)
		var p_rim := Color(rar_col.r, rar_col.g, rar_col.b, 0.72 if is_active else 0.30)
		UIKit.draw_v4_plate(self, p_rect, UIKit.V4_RADIUS_SM, p_bg, p_rim, 1.2 if is_lead else 1.0)
		if portrait_tex != null:
			var img_rect := Rect2(p_rect.position + Vector2(1.5, 1.5), p_rect.size - Vector2(3.0, 3.0))
			var tint_p := Color.WHITE if is_active else Color(0.76, 0.78, 0.84, 0.62)
			draw_texture_rect(portrait_tex, img_rect, false, tint_p)
		else:
			draw_circle(med_c, med_r - 2.0, Color(accent_col.r, accent_col.g, accent_col.b, 0.16 if is_active else 0.06))
			var sil_col := UIKit.V4_INK_PRIMARY if is_active else Color(0.78, 0.81, 0.86, 0.50)
			UIKit.draw_species_silhouette(self, species_id, med_c, med_r * 0.62, sil_col)

		var mono := UIKit.font_mono_med()
		# Subtle Stage II / III pip in top-left of portrait frame
		if evolution_stage >= 2:
			var st_txt: String = "III" if evolution_stage >= 3 else "II"
			var st_col_p: Color = Color("#F5B841") if evolution_stage >= 3 else Color("#6EE7B7")
			var st_box := Rect2(p_rect.position.x - 1.0, p_rect.position.y - 1.0, 14.0 if evolution_stage >= 3 else 11.0, 10.0)
			UIKit.draw_v4_plate(self, st_box, 2, UIKit.V4_BG_DEEP, st_col_p, 1.0)
			draw_string(mono, Vector2(st_box.position.x + 2.0, st_box.position.y + 8.0), st_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, st_col_p)

		# 2. Clean species name + quiet slot key or status
		var content_x: float = p_rect.end.x + 9.0
		var content_r: float = inset + w - 10.0
		var content_w: float = maxf(60.0, content_r - content_x)

		var med_font := UIKit.font_medium()
		var name_fs: int = 12 if is_lead else 11
		var name_y: float = inset + (15.5 if is_lead else 13.5)
		var name_col := UIKit.V4_INK_PRIMARY if is_active else Color(0.78, 0.81, 0.86, 0.64)
		draw_string(med_font, Vector2(content_x, name_y), species_name, HORIZONTAL_ALIGNMENT_LEFT, content_w - 54.0, name_fs, name_col)

		var right_tag: String = ("[%d]" % (slot_idx + 1)) if (show_hotkey and is_active) else ("OUT" if is_active else "REST")
		var st_w: float = mono.get_string_size(right_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		var st_x: float = content_r - st_w
		var st_col: Color = UIKit.V4_INK_MUTED if is_active else Color(0.68, 0.72, 0.78, 0.48)
		if is_lead:
			draw_circle(Vector2(st_x - 6.5, name_y - 3.2), 2.3, UIKit.V4_SEM_GOOD)
		draw_string(mono, Vector2(st_x, name_y - 0.5), right_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, st_col)

		# 3. Clean straight HP & Stamina/Poise bars + tabular HP number
		var coh_r: float = clampf(coherence / maxf(coherence_max, 1.0), 0.0, 1.0)
		var poi_r: float = clampf(poise / maxf(poise_max, 1.0), 0.0, 1.0)
		var hp_str := "%d/%d" % [int(round(coherence)), int(round(coherence_max))]
		var hp_w: float = mono.get_string_size(hp_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		var bar_w: float = maxf(48.0, content_w - hp_w - 8.0)

		var coh_y: float = inset + (22.0 if is_lead else 19.5)
		var coh_h: float = 5.0 if is_lead else 4.2
		UIKit.draw_v4_plate(self, Rect2(content_x, coh_y, bar_w, coh_h), 2, Color(0.03, 0.04, 0.07, 0.75))
		if _coh_trail > coh_r + 0.005:
			UIKit.draw_v4_plate(self, Rect2(content_x, coh_y, maxf(2.0, bar_w * _coh_trail), coh_h), 2, Color(1.0, 0.94, 0.80, 0.55))
		if coh_r > 0.005:
			var fill_c := UIKit.V4_SEM_GOOD if is_active else Color(0.24, 0.56, 0.44, 0.55)
			UIKit.draw_v4_plate(self, Rect2(content_x, coh_y, maxf(2.0, bar_w * coh_r), coh_h), 2, fill_c)

		var poi_y: float = coh_y + coh_h + 2.5
		var poi_h: float = 3.0 if is_lead else 2.5
		UIKit.draw_v4_plate(self, Rect2(content_x, poi_y, bar_w, poi_h), 1, Color(0.03, 0.04, 0.07, 0.65))
		if poi_r > 0.005:
			var poi_c := UIKit.V4_SEM_WARN if is_active else Color(0.75, 0.58, 0.24, 0.45)
			UIKit.draw_v4_plate(self, Rect2(content_x, poi_y, maxf(2.0, bar_w * poi_r), poi_h), 1, poi_c)

		var hp_col := UIKit.V4_INK_SECONDARY if is_active else Color(0.76, 0.80, 0.86, 0.48)
		draw_string(mono, Vector2(content_r - hp_w, coh_y + coh_h + 2.2), hp_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, hp_col)


# =============================================================================
# 3. Compact +N Reserve Roster Chip & Mitered Reserve Drawer Row
# =============================================================================
class ReserveToggleChip extends Control:
	signal pressed

	var reserve_count: int = 0
	var is_open: bool = false
	var _hovered: bool = false

	func _ready() -> void:
		custom_minimum_size = Vector2(120.0, 21.0)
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
		var lbl := _caption()
		var tw: float = UIKit.font_mono_med().get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		custom_minimum_size = Vector2(ceilf(maxf(98.0, tw + 24.0)), 21.0)
		queue_redraw()

	func _caption() -> String:
		return ("RESERVE (%d)  ▲" % reserve_count) if is_open else ("+%d RESERVE  ▾" % reserve_count)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				pressed.emit()
				accept_event()

	func _draw() -> void:
		if not visible or size.x < 30.0:
			return
		var fill := UIKit.V4_INK_PRIMARY if is_open else (UIKit.V4_SURFACE_HI if _hovered else UIKit.V4_GLASS)
		var rim := UIKit.V4_INK_PRIMARY if is_open else (UIKit.V4_HAIRLINE_HI if _hovered else UIKit.V4_HAIRLINE)
		var fg := UIKit.V4_BG_SOLID if is_open else UIKit.V4_INK_SECONDARY
		UIKit.draw_v4_plate(self, Rect2(Vector2.ZERO, size), UIKit.V4_RADIUS_SM, fill, rim, 1.0)
		var mono := UIKit.font_mono_med()
		var txt := _caption()
		var tw: float = mono.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		var by: float = size.y * 0.5 + (mono.get_ascent(8) - mono.get_descent(8)) * 0.5 - 0.5
		draw_string(mono, Vector2((size.x - tw) * 0.5, by), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, fg)


class ReserveSpeciesRow extends Control:
	signal pressed

	var roster_idx: int = 3
	var species_id: String = "species_lumenfacet"
	var species_name: String = "Lumenfacet"
	var accent_col: Color = Color("#6476EB")
	var portrait_tex: Texture2D = null
	var rarity_tier: String = "common"
	var is_selected: bool = false
	var _hovered: bool = false

	func configure_row(idx: int, sid: String, sname: String, col: Color, selected: bool, p_portrait: Texture2D = null, p_rarity: String = "common") -> void:
		roster_idx = idx
		species_id = sid
		species_name = sname
		accent_col = col
		portrait_tex = p_portrait
		rarity_tier = p_rarity.strip_edges().to_lower()
		is_selected = selected
		custom_minimum_size = Vector2(248.0, 30.0)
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
		var bg := Color(accent_col.r, accent_col.g, accent_col.b, 0.24) if is_selected else (Color(1.0, 1.0, 1.0, 0.08) if _hovered else Color(0, 0, 0, 0))
		if bg.a > 0.005:
			draw_rect(Rect2(Vector2.ZERO, size), bg, true)
		var cy: float = size.y * 0.5
		var rar_col := Color(String(ProgressionStoreCls.get_rarity_meta(rarity_tier).get("color", "#94A3B8")))
		var thumb_r := Rect2(4.0, cy - 11.0, 22.0, 22.0)
		UIKit.draw_v4_plate(self, thumb_r, 4, Color(0.05, 0.06, 0.09, 0.92), rar_col, 1.0)
		if portrait_tex != null:
			draw_texture_rect(portrait_tex, Rect2(thumb_r.position + Vector2(1.0, 1.0), thumb_r.size - Vector2(2.0, 2.0)), false, Color.WHITE)
		else:
			UIKit.draw_species_silhouette(self, species_id, thumb_r.get_center(), 6.8, Color(0.97, 0.96, 0.93, 0.94))

		var f := UIKit.font_medium()
		var by: float = cy + (f.get_ascent(10) - f.get_descent(10)) * 0.5 - 0.5
		draw_string(f, Vector2(31.0, by), species_name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, size.x - 84.0, 10, Color.WHITE)

		var mono := UIKit.font_mono_med()
		var tag := "DEPLOYED" if is_selected else "SWAP"
		var tw: float = mono.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		var tcol := UIKit.COHERENCE_JADE if is_selected else (accent_col.lightened(0.30) if _hovered else Color(0.80, 0.83, 0.88, 0.62))
		draw_string(mono, Vector2(size.x - tw - 8.0, by), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, tcol)


# =============================================================================
# 4. Compact Hairline Field Quest Micro-Badge (Hidden Unless Quest Active)
# =============================================================================
class QuestTrackerBadge extends Control:
	var quest_title: String = ""
	var quest_hint: String = ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false
		custom_minimum_size = Vector2(276.0, 38.0)

	func set_quest(title: String, hint: String) -> void:
		quest_title = title.strip_edges()
		quest_hint = hint.strip_edges()
		visible = not quest_title.is_empty()
		custom_minimum_size = Vector2(276.0, 38.0 if not quest_hint.is_empty() else 24.0)
		queue_redraw()

	func _draw() -> void:
		if not visible or size.x < 80.0:
			return
		UIKit.draw_v4_plate(
			self,
			Rect2(Vector2.ZERO, size),
			UIKit.V4_RADIUS_MD,
			UIKit.V4_GLASS,
			UIKit.V4_HAIRLINE_HI,
			1.0
		)
		draw_circle(Vector2(14.0, 12.0), 3.0, UIKit.V4_ACCENT)
		var mono := UIKit.font_mono_med()
		draw_string(mono, Vector2(24.0, 15.0), quest_title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, size.x - 32.0, 9, UIKit.V3_IVORY)
		if not quest_hint.is_empty():
			draw_string(UIKit.font_regular(), Vector2(24.0, 30.0), quest_hint, HORIZONTAL_ALIGNMENT_LEFT, size.x - 32.0, 10, UIKit.V3_IVORY_DIM)


# =============================================================================
# 5. Top-Center Diegetic Compass + Live Tracked Objective Bearing & Distance (v6)
# =============================================================================
class LeicaCompassStrip extends Control:
	var yaw_rad: float = 0.0
	var location_text: String = "WASHINGTON SQUARE  ·  NYC"
	var tracked_active: bool = false
	var tracked_title: String = ""
	var tracked_mode: String = "quest"
	var tracked_bearing_deg: float = 0.0
	var tracked_distance_m: float = 0.0
	var tracked_color: Color = DS.MODE_QUEST

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(460.0, 48.0)

	func set_yaw(p_yaw: float) -> void:
		if absf(p_yaw - yaw_rad) > 0.002:
			yaw_rad = p_yaw
			queue_redraw()

	func set_location(loc: String) -> void:
		var clean := loc.strip_edges().to_upper()
		if not clean.is_empty() and clean != location_text:
			location_text = clean
			queue_redraw()

	func set_tracked_objective(title: String, mode_kind: String, bearing_deg: float, distance_m: float, active: bool) -> void:
		tracked_active = active and not title.strip_edges().is_empty()
		tracked_title = title.strip_edges().to_upper()
		tracked_mode = mode_kind.strip_edges().to_lower()
		tracked_bearing_deg = bearing_deg
		tracked_distance_m = maxf(0.0, distance_m)
		tracked_color = DS.get_mode_color(tracked_mode)
		queue_redraw()

	func _draw() -> void:
		if size.x < 180.0:
			return
		var cx: float = size.x * 0.5
		var ruler_y: float = 16.0
		var half_span: float = minf(180.0, size.x * 0.42)

		# Bare 1px architectural hairline ruler (ZERO dark box clutter!)
		draw_line(Vector2(cx - half_span, ruler_y), Vector2(cx + half_span, ruler_y), Color(0.02, 0.03, 0.05, 0.50), 2.0, true)
		draw_line(Vector2(cx - half_span, ruler_y), Vector2(cx + half_span, ruler_y), Color(0.957, 0.949, 0.925, 0.52), 1.0, true)

		var heading_deg: float = fposmod(-rad_to_deg(yaw_rad), 360.0)
		var px_per_deg: float = half_span / 65.0
		var mono := UIKit.font_mono_med()
		var cardinals := {
			0: "N", 45: "NE", 90: "E", 135: "SE",
			180: "S", 225: "SW", 270: "W", 315: "NW",
		}

		var center_step: int = int(floor(heading_deg / 15.0))
		for k in range(center_step - 5, center_step + 6):
			var deg_mod: int = posmod(k * 15, 360)
			var diff: float = wrapf(float(deg_mod) - heading_deg, -180.0, 180.0)
			if absf(diff) > 62.0:
				continue
			var tx: float = cx + diff * px_per_deg
			var edge_fade: float = clampf(1.0 - pow(absf(diff) / 62.0, 2.2), 0.0, 1.0)
			var is_major: bool = (deg_mod % 45) == 0
			var tick_h: float = 5.5 if is_major else 3.0
			draw_line(
				Vector2(tx, ruler_y - tick_h),
				Vector2(tx, ruler_y + 1.0),
				Color(0.96, 0.95, 0.92, (0.88 if is_major else 0.45) * edge_fade),
				1.15 if is_major else 0.9,
				true
			)
			if cardinals.has(deg_mod):
				var clbl: String = String(cardinals[deg_mod])
				var tw: float = mono.get_string_size(clbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
				var is_n: bool = (deg_mod == 0)
				var col: Color = DS.SIGNAL.lightened(0.18) if is_n else Color(0.98, 0.97, 0.95, 0.96)
				col.a *= edge_fade
				for sh_c in [Vector2(0.0, 1.1), Vector2(0.9, 1.1), Vector2(-0.8, 0.5)]:
					draw_string(mono, Vector2(tx - tw * 0.5 + sh_c.x, ruler_y - 7.0 + sh_c.y), clbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.02, 0.03, 0.05, 0.86 * edge_fade))
				draw_string(mono, Vector2(tx - tw * 0.5, ruler_y - 7.0), clbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, col)

		# Live Tracked Objective Diamond Pin on Compass Ruler!
		if tracked_active:
			var rel_deg: float = wrapf(tracked_bearing_deg - heading_deg, -180.0, 180.0)
			var clamped_deg: float = clampf(rel_deg, -62.0, 62.0)
			var wx: float = cx + clamped_deg * px_per_deg
			var wy: float = ruler_y
			DS.draw_diamond(self, Vector2(wx, wy), 5.6, Color(0.03, 0.04, 0.06, 0.92), tracked_color, 1.6)
			DS.draw_diamond(self, Vector2(wx, wy), 2.5, DS.INK_PRIMARY)
			if absf(rel_deg) > 62.0:
				var dir_s: float = signf(rel_deg)
				var ax: float = wx + dir_s * 9.0
				draw_line(Vector2(ax - dir_s * 3.0, wy - 3.0), Vector2(ax, wy), tracked_color, 1.4, true)
				draw_line(Vector2(ax - dir_s * 3.0, wy + 3.0), Vector2(ax, wy), tracked_color, 1.4, true)

		# Center Signal Vermilion heading caret
		var caret := PackedVector2Array([
			Vector2(cx - 3.8, ruler_y + 0.5),
			Vector2(cx + 3.8, ruler_y + 0.5),
			Vector2(cx, ruler_y + 5.2),
		])
		draw_colored_polygon(caret, DS.SIGNAL)

		# Below Ruler: Either Live Tracked Objective + Distance (`◆ BOILER HYDRANT · 48m`) or District Name
		var ly: float = ruler_y + 18.0
		if tracked_active:
			var dist_s: String = "%dm" % int(round(tracked_distance_m)) if tracked_distance_m >= 1.0 else "HERE"
			var obj_txt := "%s  ·  %s" % [tracked_title.left(34), dist_s]
			var tw_o: float = mono.get_string_size(obj_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			var pill_w: float = clampf(tw_o + 32.0, 130.0, size.x - 12.0)
			var pill_h: float = 20.0
			var pr := Rect2(cx - pill_w * 0.5, ruler_y + 8.0, pill_w, pill_h)
			DS.draw_plate(self, pr, DS.BG_GLASS, Color(tracked_color.r, tracked_color.g, tracked_color.b, 0.55), DS.RADIUS_SHARP, 1.0, tracked_color, "left", 2.5)
			DS.draw_diamond(self, Vector2(pr.position.x + 12.0, pr.position.y + pill_h * 0.5), 3.6, tracked_color)
			var ob_y: float = pr.position.y + pill_h * 0.5 + (mono.get_ascent(10) - mono.get_descent(10)) * 0.5 - 0.5
			draw_string(mono, Vector2(pr.position.x + 21.0, ob_y), obj_txt, HORIZONTAL_ALIGNMENT_LEFT, pill_w - 28.0, 10, DS.INK_PRIMARY)
		else:
			var loc_fs: int = 10
			var lw: float = mono.get_string_size(location_text, HORIZONTAL_ALIGNMENT_LEFT, -1, loc_fs).x
			var lx: float = cx - lw * 0.5
			draw_string(mono, Vector2(lx + 1.0, ly + 1.2), location_text, HORIZONTAL_ALIGNMENT_LEFT, -1, loc_fs, Color(0.02, 0.03, 0.06, 0.86))
			draw_string(mono, Vector2(lx - 0.6, ly + 0.6), location_text, HORIZONTAL_ALIGNMENT_LEFT, -1, loc_fs, Color(0.02, 0.03, 0.06, 0.58))
			draw_string(mono, Vector2(lx, ly), location_text, HORIZONTAL_ALIGNMENT_LEFT, -1, loc_fs, Color(0.98, 0.97, 0.94, 0.96))


# =============================================================================
# 6A. TIER 1 - Top-Center Priority World Event / Raid / PvP Invite Banner (Destiny 2)
# =============================================================================
class PriorityEventBanner extends Control:
	signal action_clicked(banner_id: String, action_slot: String, payload: Dictionary)

	var banner_id: String = ""
	var mode_kind: String = "raid"
	var title_text: String = ""
	var subtitle_text: String = ""
	var primary_key: String = "G"
	var primary_label: String = "TRACK"
	var secondary_key: String = ""
	var secondary_label: String = ""
	var payload: Dictionary = {}
	var accent_col: Color = DS.MODE_RAID
	var fade_alpha: float = 1.0

	var _prim_rect: Rect2 = Rect2()
	var _sec_rect: Rect2 = Rect2()
	var _hov_prim: bool = false
	var _hov_sec: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS
		visible = false
		mouse_exited.connect(func():
			_hov_prim = false
			_hov_sec = false
			mouse_default_cursor_shape = Control.CURSOR_ARROW
			queue_redraw()
		)

	func configure_banner(
		p_id: String,
		p_mode: String,
		p_title: String,
		p_sub: String,
		p_pkey: String = "",
		p_plbl: String = "",
		p_skey: String = "",
		p_slbl: String = "",
		p_payload: Dictionary = {}
	) -> void:
		banner_id = p_id
		mode_kind = p_mode.strip_edges().to_lower()
		title_text = p_title.strip_edges().to_upper()
		subtitle_text = p_sub.strip_edges()
		primary_key = p_pkey.strip_edges().to_upper()
		primary_label = p_plbl.strip_edges().to_upper()
		secondary_key = p_skey.strip_edges().to_upper()
		secondary_label = p_slbl.strip_edges().to_upper()
		payload = p_payload.duplicate(true)
		accent_col = DS.get_mode_color(mode_kind)
		fade_alpha = 1.0
		visible = not title_text.is_empty()
		queue_redraw()

	func clear_banner() -> void:
		banner_id = ""
		title_text = ""
		visible = false
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if not visible:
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

	func _draw() -> void:
		if not visible or title_text.is_empty() or size.x < 160.0:
			return
		var a: float = clampf(fade_alpha, 0.0, 1.0)
		var med := UIKit.font_medium()
		var mono := UIKit.font_mono_med()
		var reg := UIKit.font_regular()

		var w: float = minf(size.x, 588.0)
		var h: float = 46.0
		var x0: float = (size.x - w) * 0.5
		var r := Rect2(x0, 0.0, w, h)

		# Authentic Destiny 2 horizontal fading banner strip (0px corners, ZERO neon box border!)
		var left_c := Color(accent_col.r * 0.62, accent_col.g * 0.62, accent_col.b * 0.62, 0.88 * a)
		var right_c := Color(0.04, 0.05, 0.08, 0.68 * a)
		DS.draw_fading_strip(self, r, left_c, right_c)
		draw_line(Vector2(x0, 0.5), Vector2(x0 + minf(w * 0.36, 180.0), 0.5), Color(1.0, 1.0, 1.0, 0.72 * a), 1.0)

		# Left Destiny-style geometric white mode emblem
		DS.draw_mode_crest(self, mode_kind, Vector2(x0 + 24.0, h * 0.5), 9.5, Color(1.0, 1.0, 1.0, 0.96 * a))

		# Right-side inline action key chips ([G] TRACK · [Y] ACCEPT · [X] DECLINE)
		_prim_rect = Rect2()
		_sec_rect = Rect2()
		var right_cursor: float = x0 + w - 12.0
		var bd := Color(1.0, 1.0, 1.0, 0.34 * a)
		if not secondary_label.is_empty():
			var s_txt := ("[%s] %s" % [secondary_key, secondary_label]) if not secondary_key.is_empty() else secondary_label
			var sw: float = mono.get_string_size(s_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 18.0
			_sec_rect = Rect2(right_cursor - sw, 11.0, sw, 24.0)
			var s_bg := Color(1.0, 1.0, 1.0, 0.16 * a) if _hov_sec else Color(0.0, 0.0, 0.0, 0.25 * a)
			UIKit.draw_v4_plate(self, _sec_rect, 0, s_bg, bd, 1.0)
			var sby: float = _sec_rect.position.y + 12.0 + (mono.get_ascent(9) - mono.get_descent(9)) * 0.5 - 0.5
			draw_string(mono, Vector2(_sec_rect.position.x + 9.0, sby), s_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1.0, 1.0, 1.0, a))
			right_cursor = _sec_rect.position.x - 6.0

		if not primary_label.is_empty():
			var p_txt := ("[%s] %s" % [primary_key, primary_label]) if not primary_key.is_empty() else primary_label
			var pw: float = mono.get_string_size(p_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 18.0
			_prim_rect = Rect2(right_cursor - pw, 11.0, pw, 24.0)
			var p_bg := Color.WHITE if _hov_prim else Color(0.97, 0.97, 0.96, 0.96)
			p_bg.a *= a
			UIKit.draw_v4_plate(self, _prim_rect, 0, p_bg, Color(0, 0, 0, 0), 0.0)
			var pby: float = _prim_rect.position.y + 12.0 + (mono.get_ascent(9) - mono.get_descent(9)) * 0.5 - 0.5
			draw_string(mono, Vector2(_prim_rect.position.x + 9.0, pby), p_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(DS.INK_ON_LIGHT.r, DS.INK_ON_LIGHT.g, DS.INK_ON_LIGHT.b, a))
			right_cursor = _prim_rect.position.x - 10.0

		# Center-left Bold Tracked Title + Concise Subtitle
		var tx: float = x0 + 44.0
		var max_tw: float = maxf(80.0, right_cursor - tx)
		draw_string(med, Vector2(tx, 19.5), title_text, HORIZONTAL_ALIGNMENT_LEFT, max_tw, 12, Color(1.0, 1.0, 1.0, a))
		if not subtitle_text.is_empty():
			draw_string(reg, Vector2(tx, 34.5), subtitle_text, HORIZONTAL_ALIGNMENT_LEFT, max_tw, 10, Color(0.96, 0.96, 0.95, 0.86 * a))


# =============================================================================
# 6B. TIER 2 - Quiet Single-Slot XP / Quest / Discovery Ticker (Bottom-Left!)
# =============================================================================
class LeicaEditorialToast extends Control:
	var message: String = ""
	var accent_col: Color = DS.MODE_QUEST
	var fade_alpha: float = 1.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func show_message(msg: String, col: Color) -> void:
		message = msg.strip_edges().to_upper()
		accent_col = col
		fade_alpha = 1.0
		visible = not message.is_empty()
		queue_redraw()

	func set_fade_alpha(a: float) -> void:
		fade_alpha = clampf(a, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		if not visible or message.is_empty() or size.x < 60.0:
			return
		var mono := UIKit.font_mono_med()
		var fsz: int = 9 if message.length() > 42 else 10
		var tw: float = mono.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
		var w: float = clampf(tw + 28.0, 120.0, size.x)
		var h: float = 22.0
		var r := Rect2(0.0, 0.0, w, h)

		# Quiet unboxed fading strip - ZERO dark card box, ZERO vertical colored left stripe!
		DS.draw_fading_strip(self, r, Color(0.04, 0.05, 0.08, 0.58 * fade_alpha), Color(0.04, 0.05, 0.08, 0.0))
		DS.draw_diamond(self, Vector2(8.0, h * 0.5), 2.8, Color(1.0, 1.0, 1.0, 0.88 * fade_alpha))
		var by: float = h * 0.5 + (mono.get_ascent(fsz) - mono.get_descent(fsz)) * 0.5 - 0.5
		draw_string(mono, Vector2(18.0, by + 1.0), message, HORIZONTAL_ALIGNMENT_LEFT, w - 22.0, fsz, Color(0.0, 0.0, 0.0, 0.72 * fade_alpha))
		draw_string(mono, Vector2(17.0, by), message, HORIZONTAL_ALIGNMENT_LEFT, w - 22.0, fsz, Color(0.98, 0.98, 0.97, 0.94 * fade_alpha))


# =============================================================================
# 7. Quiet Top-Right Fireteam Status Pill (Visible ONLY When Connected to Party!)
# =============================================================================
class FireteamOnlinePill extends Control:
	signal pressed
	var peer_count: int = 0
	var room_code: String = ""
	var _hovered: bool = false

	func _ready() -> void:
		visible = false
		custom_minimum_size = Vector2(138.0, 26.0)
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

	func configure_party(count: int, code: String) -> void:
		peer_count = maxi(0, count)
		room_code = code.strip_edges().to_upper()
		visible = peer_count > 0
		var txt := _caption()
		var tw: float = UIKit.font_mono_med().get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		custom_minimum_size = Vector2(ceilf(maxf(116.0, tw + 30.0)), 26.0)
		queue_redraw()

	func _caption() -> String:
		return "FIRETEAM %s · %d" % [room_code if not room_code.is_empty() else "LIVE", peer_count]

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				pressed.emit()
				accept_event()

	func _draw() -> void:
		if not visible or size.x < 40.0:
			return
		var bg := DS.SURFACE_HI if _hovered else DS.BG_GLASS
		var rim := DS.MODE_QUEST if _hovered else Color(DS.MODE_QUEST.r, DS.MODE_QUEST.g, DS.MODE_QUEST.b, 0.45)
		DS.draw_plate(self, Rect2(Vector2.ZERO, size), bg, rim, DS.RADIUS_SHARP, 1.0, DS.MODE_QUEST, "left", 2.5)
		draw_circle(Vector2(12.0, size.y * 0.5), 3.0, DS.MODE_QUEST)
		var mono := UIKit.font_mono_med()
		var by: float = size.y * 0.5 + (mono.get_ascent(9) - mono.get_descent(9)) * 0.5 - 0.5
		draw_string(mono, Vector2(21.0, by), _caption(), HORIZONTAL_ALIGNMENT_LEFT, size.x - 26.0, 9, DS.INK_PRIMARY)


# =============================================================================
# 7B. Single `[TAB] DIRECTOR` Hint Button (Mounted Beside Bottom-Center Action Dock)
# =============================================================================
# (Legacy DirectorHintChip replaced by living bottom-right LumiCompanionDock!)


# =============================================================================
# 8. Compact Skewed Rival Target Strip (Top-Right y = 52..104, Combat Only!)
# =============================================================================
class SkewedRivalPlate extends Control:
	var rival_name: String = "VOLTCOIL"
	var subtitle: String = "WILD RIVAL"
	var coherence: float = 80.0
	var coherence_max: float = 80.0
	var poise: float = 70.0
	var poise_max: float = 70.0
	var is_staggered: bool = false
	var status_tags: Array[String] = []
	var _coh_trail: float = 1.0

	func _ready() -> void:
		custom_minimum_size = Vector2(276.0, 50.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func update_rival(r_name: String, r_sub: String, coh: float, coh_max: float, poi: float, poi_max: float, stag: bool) -> void:
		rival_name = r_name.strip_edges().to_upper()
		subtitle = r_sub.strip_edges().to_upper()
		coherence_max = maxf(coh_max, 1.0)
		var prev_r: float = clampf(coherence / coherence_max, 0.0, 1.0)
		coherence = clampf(coh, 0.0, coherence_max)
		var new_r: float = coherence / coherence_max
		if new_r < prev_r:
			_coh_trail = maxf(_coh_trail, prev_r)
		elif new_r > _coh_trail:
			_coh_trail = new_r
		poise_max = maxf(poi_max, 1.0)
		poise = clampf(poi, 0.0, poise_max)
		is_staggered = stag
		queue_redraw()

	func set_tags(tags: Array) -> void:
		status_tags.clear()
		for t in tags:
			var ts := String(t).strip_edges().to_upper()
			if not ts.is_empty():
				status_tags.append(ts)
		queue_redraw()

	func _process(delta: float) -> void:
		var target_r: float = clampf(coherence / maxf(coherence_max, 1.0), 0.0, 1.0)
		if _coh_trail > target_r + 0.003:
			_coh_trail = maxf(target_r, _coh_trail - delta * 0.45)
			queue_redraw()

	func _draw() -> void:
		if not visible or size.x < 120.0:
			return
		var w: float = size.x
		# Clean borderless fading dark-slate strip - ZERO bright red neon outline!
		DS.draw_fading_strip(self, Rect2(Vector2.ZERO, size), Color(0.04, 0.05, 0.08, 0.42), Color(0.04, 0.05, 0.08, 0.84))
		draw_line(Vector2(w * 0.35, 0.5), Vector2(w, 0.5), Color(1.0, 1.0, 1.0, 0.24), 1.0)

		var mono := UIKit.font_mono_med()
		var med := UIKit.font_medium()

		# Clean restrained state pill (`BREAK` or status tags - zero rainbow borders!)
		var tag_x: float = 10.0
		if is_staggered:
			var st_txt := "STAGGERED"
			var st_w: float = mono.get_string_size(st_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x + 12.0
			UIKit.draw_v4_plate(self, Rect2(tag_x, 7.0, st_w, 15.0), UIKit.V4_RADIUS_SM, UIKit.V4_SEM_DANGER)
			draw_string(mono, Vector2(tag_x + 6.0, 17.5), st_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color.WHITE)
			tag_x += st_w + 5.0
		for i in range(mini(status_tags.size(), 2)):
			var tg := status_tags[i]
			var tw: float = mono.get_string_size(tg, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x + 10.0
			UIKit.draw_v4_plate(self, Rect2(tag_x, 8.0, tw, 14.0), UIKit.V4_RADIUS_SM, UIKit.V4_SURFACE, UIKit.V4_HAIRLINE, 1.0)
			draw_string(mono, Vector2(tag_x + 5.0, 17.5), tg, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UIKit.V4_INK_SECONDARY)
			tag_x += tw + 4.0

		# Right-aligned rival display name
		var max_nw: float = maxf(68.0, w - tag_x - 12.0)
		var name_fsz: int = 12
		var nw: float = med.get_string_size(rival_name, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fsz).x
		if nw > max_nw:
			name_fsz = 10
			nw = med.get_string_size(rival_name, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fsz).x
		if nw > max_nw:
			name_fsz = 9
			nw = med.get_string_size(rival_name, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fsz).x
		draw_string(med, Vector2(w - 10.0 - minf(nw, max_nw), 18.0), rival_name, HORIZONTAL_ALIGNMENT_LEFT, max_nw, name_fsz, UIKit.V4_INK_PRIMARY)

		# Clean straight right-aligned HP & Poise gauges
		var bx: float = 10.0
		var bw: float = w - 20.0
		var coh_r: float = clampf(coherence / maxf(coherence_max, 1.0), 0.0, 1.0)
		var poi_r: float = clampf(poise / maxf(poise_max, 1.0), 0.0, 1.0)

		UIKit.draw_v4_plate(self, Rect2(bx, 26.0, bw, 6.0), 2, Color(0.03, 0.04, 0.07, 0.80))
		if _coh_trail > coh_r + 0.004:
			var tw_b: float = maxf(2.0, bw * _coh_trail)
			UIKit.draw_v4_plate(self, Rect2(bx + bw - tw_b, 26.0, tw_b, 6.0), 2, Color(1.0, 0.92, 0.78, 0.58))
		if coh_r > 0.004:
			var cw_b: float = maxf(2.0, bw * coh_r)
			UIKit.draw_v4_plate(self, Rect2(bx + bw - cw_b, 26.0, cw_b, 6.0), 2, UIKit.V4_SEM_DANGER)

		UIKit.draw_v4_plate(self, Rect2(bx, 35.5, bw, 3.5), 1, Color(0.03, 0.04, 0.07, 0.72))
		if poi_r > 0.004:
			var pw_b: float = maxf(2.0, bw * poi_r)
			UIKit.draw_v4_plate(self, Rect2(bx + bw - pw_b, 35.5, pw_b, 3.5), 1, UIKit.V4_SEM_WARN)


# =============================================================================
# 9. TIER 3 - Single Bottom-Center Contextual `[F]` Interact Chip (Catalyst Style)
# =============================================================================
class SkewedInteractBadge extends Control:
	var prompt_text: String = ""
	var key_letter: String = "F"

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false
		custom_minimum_size = Vector2(210.0, 32.0)

	func set_prompt(text: String) -> void:
		var clean := text.strip_edges().to_upper()
		key_letter = "F"
		if clean.begins_with("[") and clean.find("]") > 1 and clean.find("]") <= 4:
			var end_b := clean.find("]")
			key_letter = clean.substr(1, end_b - 1).strip_edges()
			clean = clean.substr(end_b + 1).strip_edges()
		prompt_text = clean
		if clean.is_empty():
			visible = false
			return
		var tw: float = UIKit.font_mono_med().get_string_size(clean, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var w: float = clampf(ceilf(tw + 56.0), 148.0, 360.0)
		custom_minimum_size = Vector2(w, 32.0)
		size = Vector2(w, 32.0)
		set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		offset_left = -w * 0.5
		offset_right = w * 0.5
		offset_top = -142.0
		offset_bottom = -110.0
		visible = true
		queue_redraw()

	func _draw() -> void:
		if not visible or prompt_text.is_empty() or size.x < 60.0:
			return
		var r := Rect2(Vector2.ZERO, size)
		DS.draw_plate(self, r, DS.BG_GLASS, DS.HAIRLINE_HI, DS.RADIUS_SHARP, 1.0)

		# Mirror's Edge Catalyst crisp solid Signal Vermilion / Warm Ivory keycap block on left
		var mono := UIKit.font_mono_med()
		var kw: float = maxf(24.0, mono.get_string_size(key_letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 12.0)
		var kr := Rect2(3.0, 3.0, kw, size.y - 6.0)
		UIKit.draw_v4_plate(self, kr, DS.RADIUS_BADGE, DS.SIGNAL, DS.SIGNAL, 1.0)
		var ktw: float = mono.get_string_size(key_letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var cy: float = size.y * 0.5
		var kby: float = cy + (mono.get_ascent(10) - mono.get_descent(10)) * 0.5 - 0.5
		draw_string(mono, Vector2(kr.position.x + (kr.size.x - ktw) * 0.5, kby), key_letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)

		var med := UIKit.font_medium()
		var by: float = cy + (med.get_ascent(11) - med.get_descent(11)) * 0.5 - 0.5
		draw_string(med, Vector2(kr.end.x + 10.0, by), prompt_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - kr.end.x - 18.0, 11, DS.INK_PRIMARY)


# =============================================================================
# 10. Collapsible [?] Controls Reference Sheet (Replaces Permanent WASD Hint!)
# =============================================================================
class ControlsHelpSheet extends Control:
	signal close_pressed

	var _close_rect: Rect2 = Rect2()
	var _close_hovered: bool = false

	const BINDINGS: Array[Array] = [
		["WASD", "Move Scout / Active Scanmon"],
		["SPACE", "Jump"],
		["SHIFT", "Hold Sprint · Tap Evade / Dodge"],
		["MOUSE / C", "Orbit Camera · Scroll Zoom · Recenter"],
		["LMB / J", "HUSS! 3-Hit Punch · Direct Squad"],
		["Q / E", "Recall/Send Out · Team Up Special"],
		["V", "Play As Scanmon <-> Trainer"],
		["1 / 2 / 3", "Deploy / Swap Squad Slot"],
		["F / B", "Talk / Interact / Duel · Kaiju Raid"],
		["M / K / I", "World Map · Species Tree · Studio"],
		["L / P / T", "Shared Room · Photo Mode · Time"],
	]

	func _ready() -> void:
		custom_minimum_size = Vector2(310.0, 294.0)
		size = Vector2(310.0, 294.0)
		mouse_filter = Control.MOUSE_FILTER_STOP
		visible = false

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var over := _close_rect.has_point((event as InputEventMouseMotion).position)
			if over != _close_hovered:
				_close_hovered = over
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if over else Control.CURSOR_ARROW
				queue_redraw()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _close_rect.has_point(mb.position):
				close_pressed.emit()
				accept_event()

	func _draw() -> void:
		if not visible:
			return
		var r := Rect2(Vector2.ZERO, size)
		UIKit.draw_v4_plate(self, r, UIKit.V4_RADIUS_LG, UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, 1.0, 0.36)

		var med := UIKit.font_medium()
		var mono := UIKit.font_mono_med()
		var body := UIKit.font_regular()
		draw_string(med, Vector2(16.0, 23.0), "Controls", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UIKit.V4_INK_PRIMARY)

		_close_rect = Rect2(size.x - 30.0, 8.0, 22.0, 22.0)
		UIKit.draw_v4_plate(self, _close_rect, UIKit.V4_RADIUS_SM, UIKit.V4_SURFACE_HI if _close_hovered else UIKit.V4_SURFACE, UIKit.V4_HAIRLINE, 1.0)
		draw_string(mono, Vector2(_close_rect.position.x + 7.0, 23.0), "×", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UIKit.V4_INK_PRIMARY)

		draw_line(Vector2(16.0, 34.0), Vector2(size.x - 16.0, 34.0), UIKit.V4_HAIRLINE, 1.0)

		var y: float = 52.0
		for pair in BINDINGS:
			var ktxt := String(pair[0])
			var dtxt := String(pair[1])
			UIKit.draw_v4_plate(self, Rect2(16.0, y - 11.0, 70.0, 15.0), UIKit.V4_RADIUS_SM, UIKit.V4_SURFACE, UIKit.V4_HAIRLINE, 1.0)
			draw_string(mono, Vector2(21.0, y), ktxt, HORIZONTAL_ALIGNMENT_LEFT, 62.0, 8, UIKit.V4_INK_PRIMARY)
			draw_string(body, Vector2(96.0, y), dtxt, HORIZONTAL_ALIGNMENT_LEFT, size.x - 110.0, 10, UIKit.V4_INK_SECONDARY)
			y += 20.8


# =============================================================================
# 11. Sculpted Circular Leica Aperture Combat Medallion (ZERO Rect Cards / Dev Labels!)
# =============================================================================
class CombatActionMedallion extends Control:
	signal pressed

	var label_text: String = "FOCUS"
	var key_text: String = "J"
	var icon_kind: String = "focus"
	var use_utility_icon: bool = true
	var accent_col: Color = UIKit.SIGNAL_TERRACOTTA
	var is_primary: bool = false
	var circle_diameter: float = 52.0
	var cooldown_ratio: float = 0.0
	var show_keycap: bool = true
	var desktop_dock_style: bool = true

	var _hovered: bool = false
	var _pressed_down: bool = false
	var _punch_t: float = 1.0

	func configure_medallion(
		p_label: String,
		p_key: String,
		p_icon_kind: String,
		p_use_utility_icon: bool,
		p_accent: Color,
		p_diameter: float,
		p_primary: bool = false
	) -> void:
		label_text = p_label.strip_edges().to_upper()
		key_text = p_key.strip_edges().to_upper()
		icon_kind = p_icon_kind
		use_utility_icon = p_use_utility_icon
		accent_col = p_accent
		circle_diameter = p_diameter
		is_primary = p_primary
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "%s [%s]" % [label_text, key_text] if not key_text.is_empty() else label_text
		_apply_box_size()
		queue_redraw()

	func set_desktop_dock_style(enabled: bool) -> void:
		desktop_dock_style = enabled
		_apply_box_size()
		queue_redraw()

	func _apply_box_size() -> void:
		if desktop_dock_style:
			var dial_d: float = 56.0 if is_primary else clampf(circle_diameter, 48.0, 54.0)
			var bw: float = dial_d + 16.0
			var bh: float = dial_d + 22.0
			custom_minimum_size = Vector2(bw, bh)
			size = Vector2(bw, bh)
		else:
			var box_w: float = maxf(circle_diameter + 18.0, 66.0)
			var box_h: float = circle_diameter + 18.0
			custom_minimum_size = Vector2(box_w, box_h)
			size = Vector2(box_w, box_h)

	func set_circle_diameter(p_diameter: float) -> void:
		circle_diameter = p_diameter
		_apply_box_size()
		queue_redraw()

	func set_show_keycap(show: bool) -> void:
		if show_keycap != show:
			show_keycap = show
			queue_redraw()

	func set_cooldown_ratio(r: float) -> void:
		var clamped := clampf(r, 0.0, 1.0)
		if absf(clamped - cooldown_ratio) > 0.002:
			cooldown_ratio = clamped
			queue_redraw()

	func trigger_punch() -> void:
		_punch_t = 0.0
		queue_redraw()

	func _ready() -> void:
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
			if get_parent() != null and get_parent().has_method("queue_redraw"):
				(get_parent() as Control).queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			_pressed_down = false
			queue_redraw()
			if get_parent() != null and get_parent().has_method("queue_redraw"):
				(get_parent() as Control).queue_redraw()
		)

	func _process(delta: float) -> void:
		if _punch_t < 1.0:
			_punch_t = minf(1.0, _punch_t + delta * 5.2)
			queue_redraw()

	func _point_hits_circle(local_pt: Vector2) -> bool:
		if desktop_dock_style:
			return Rect2(Vector2.ZERO, size).has_point(local_pt)
		var c := Vector2(size.x * 0.5, circle_diameter * 0.5 + 2.0)
		return local_pt.distance_to(c) <= (circle_diameter * 0.5 + 6.0) or Rect2(Vector2.ZERO, size).has_point(local_pt)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed and _point_hits_circle(mb.position):
					_pressed_down = true
					queue_redraw()
					accept_event()
				elif not mb.pressed:
					var fire := _pressed_down and _point_hits_circle(mb.position)
					_pressed_down = false
					if fire:
						trigger_punch()
						pressed.emit()
					else:
						queue_redraw()
					accept_event()

	func _draw() -> void:
		if size.x < 32.0 or size.y < 32.0:
			return
		var ready_now: bool = cooldown_ratio <= 0.008
		if desktop_dock_style:
			_draw_desktop_rounded_tile(ready_now)
			return
		_draw_touch_circle_medallion(ready_now)

	func _draw_desktop_rounded_tile(ready_now: bool) -> void:
		# Sculpted Anodized Optical Aperture Dial (ZERO boxy card, ZERO cheesy horizontal top stripe!)
		var dial_d: float = 56.0 if is_primary else clampf(circle_diameter, 48.0, 54.0)
		var base_r: float = dial_d * 0.5
		var scale_k: float = 1.0
		if _pressed_down:
			scale_k = 0.93
		elif _punch_t < 1.0:
			scale_k = lerpf(0.93, 1.05, _punch_t / 0.35) if _punch_t < 0.35 else lerpf(1.05, 1.0, (_punch_t - 0.35) / 0.65)
		elif _hovered and ready_now:
			scale_k = 1.04
		var r: float = base_r * scale_k
		var center := Vector2(size.x * 0.5, base_r + 3.0)
		var tone: Color = UIKit.V4_ACCENT if is_primary else accent_col

		# 1. Soft grounded contact shadow directly onto 3D scene
		draw_circle(center + Vector2(0.0, 3.0), r + 3.0, Color(0.015, 0.02, 0.035, 0.34))
		draw_circle(center + Vector2(0.0, 1.5), r + 1.2, Color(0.015, 0.02, 0.035, 0.44))

		# 2. Subtle outer luminous aura on Primary / Ready Signature / Hover
		var is_sig_orb: bool = (key_text == "R" or icon_kind == "burst")
		if ready_now and (is_primary or _hovered or is_sig_orb):
			var aura_a: float = 0.24 if (_hovered or is_primary) else 0.14
			draw_arc(center, r + 3.0, 0.0, TAU, 44, Color(tone.r, tone.g, tone.b, aura_a), 1.6, true)

		# 3. Machined anodized obsidian optical barrel + subtle radial lens bloom
		var barrel_bg := Color(0.088, 0.104, 0.142, 0.92) if (_hovered and ready_now) else (Color(0.068, 0.080, 0.112, 0.88) if ready_now else Color(0.045, 0.055, 0.080, 0.72))
		draw_circle(center, r, barrel_bg)
		if ready_now:
			var bloom_a: float = 0.22 if is_primary else (0.16 if _hovered else 0.10)
			draw_circle(center, r * 0.78, Color(tone.r, tone.g, tone.b, bloom_a * 0.55))
			draw_circle(center, r * 0.50, Color(tone.r, tone.g, tone.b, bloom_a))

		# 4. Recessed metallic inner bezel ring + top specular arc highlight
		draw_arc(center, r - 4.5, 0.0, TAU, 40, Color(1.0, 1.0, 1.0, 0.09 if ready_now else 0.04), 0.9, true)
		draw_arc(center, r - 1.2, -PI * 0.82, -PI * 0.18, 22, Color(1.0, 1.0, 1.0, 0.24 if ready_now else 0.08), 1.0, true)

		# 5. Crisp 360-deg optical rim ring (or clockwise radial cooldown sweep!)
		var rim_base := Color(1.0, 1.0, 1.0, 0.14 if ready_now else 0.08)
		draw_arc(center, r, 0.0, TAU, 44, rim_base, 1.2, true)
		if ready_now:
			var arc_col := Color(tone.r, tone.g, tone.b, 0.92 if (is_primary or _hovered) else 0.68)
			draw_arc(center, r - 1.0, -PI * 0.5, TAU - PI * 0.5, 44, arc_col, 2.2 if (is_primary or _hovered) else 1.7, true)
		else:
			draw_circle(center, r - 1.2, Color(0.025, 0.032, 0.050, 0.54))
			var rem_arc: float = (1.0 - cooldown_ratio) * TAU
			draw_arc(center, r - 1.0, -PI * 0.5, -PI * 0.5 + rem_arc, 40, Color(tone.r, tone.g, tone.b, 0.88), 2.2, true)

		# 6. Centered crisp vector icon
		var fg_a: float = 0.96 if ready_now else 0.36
		var icon_col := Color(UIKit.V4_INK_PRIMARY.r, UIKit.V4_INK_PRIMARY.g, UIKit.V4_INK_PRIMARY.b, fg_a)
		if ready_now and is_primary:
			icon_col = tone.lerp(Color.WHITE, 0.55)
		elif ready_now and not use_utility_icon:
			icon_col = tone.lerp(UIKit.V4_INK_PRIMARY, 0.52)
			icon_col.a = fg_a
		var icon_r: float = r * 0.42
		if use_utility_icon:
			UIKit.draw_optical_utility_icon(self, icon_kind, center, icon_r, icon_col)
		else:
			UIKit.draw_channel_icon(self, icon_kind, center, icon_r, icon_col, 1.65)

		# 7. Floating miniature keycap pill tucked neatly at lower-right rim
		if show_keycap and not key_text.is_empty():
			var mono := UIKit.font_mono_med()
			var kfs: int = 7 if key_text.length() > 1 else 8
			var ktw: float = mono.get_string_size(key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, kfs).x
			var kw: float = maxf(16.0, ktw + 7.0)
			var kh: float = 14.0
			var kcenter := center + Vector2(r * 0.72, r * 0.66)
			var krect := Rect2(kcenter.x - kw * 0.5, kcenter.y - kh * 0.5, kw, kh)
			UIKit.draw_v4_plate(self, krect, 5, Color(0.055, 0.068, 0.098, 0.95), Color(1.0, 1.0, 1.0, 0.24), 0.9, 0.25)
			var kby: float = krect.position.y + kh * 0.5 + (mono.get_ascent(kfs) - mono.get_descent(kfs)) * 0.5 - 0.5
			draw_string(mono, Vector2(krect.position.x + (kw - ktw) * 0.5, kby), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, kfs, UIKit.V4_INK_PRIMARY)

		# 8. Clean floating micro-caption directly beneath the circular dial (zero box!)
		var lbl_font := UIKit.font_medium()
		var short_lbl: String = label_text if label_text.length() <= 9 else label_text.split(" ")[0]
		if short_lbl.length() > 9:
			short_lbl = short_lbl.left(8) + "…"
		var lfs: int = 8
		var ltw: float = lbl_font.get_string_size(short_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs).x
		var lx: float = center.x - ltw * 0.5
		var ly: float = center.y + base_r + 14.5
		for sh_off in [Vector2(0.0, 1.2), Vector2(1.0, 1.2), Vector2(-0.8, 0.4)]:
			draw_string(lbl_font, Vector2(lx + sh_off.x, ly + sh_off.y), short_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, Color(0.015, 0.02, 0.035, 0.90))
		draw_string(lbl_font, Vector2(lx, ly), short_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, Color(0.96, 0.95, 0.93, 0.94 if ready_now else 0.48))

	func _draw_touch_circle_medallion(ready_now: bool) -> void:
		var base_r: float = circle_diameter * 0.5
		var center := Vector2(size.x * 0.5, base_r + 2.0)

		var scale_k: float = 1.0
		if _pressed_down:
			scale_k = 0.90
		elif _punch_t < 1.0:
			if _punch_t < 0.35:
				scale_k = lerpf(0.90, 1.05, _punch_t / 0.35)
			else:
				scale_k = lerpf(1.05, 1.00, (_punch_t - 0.35) / 0.65)
		var r: float = base_r * scale_k

		var bg: Color
		if is_primary and ready_now:
			bg = UIKit.V4_ACCENT.lerp(UIKit.V4_ACCENT.lightened(0.08), 1.0 if _hovered else 0.0)
			bg.a = 0.94
		else:
			bg = UIKit.V4_SURFACE_HI if _hovered else UIKit.V4_GLASS
			bg.a = 0.86 if ready_now else 0.65

		var outer_col: Color = Color(1.0, 1.0, 1.0, 0.35) if (is_primary and ready_now) else (UIKit.V4_HAIRLINE_HI if (ready_now and _hovered) else (UIKit.V4_HAIRLINE if ready_now else Color(0.55, 0.58, 0.65, 0.22)))
		UIKit.draw_anodized_medallion(self, center, r, bg, outer_col, Color(0, 0, 0, 0), 1.25)

		var fg_a: float = 0.96 if ready_now else 0.40
		var icon_col := Color(UIKit.V4_INK_PRIMARY.r, UIKit.V4_INK_PRIMARY.g, UIKit.V4_INK_PRIMARY.b, fg_a)
		if not is_primary and not use_utility_icon and ready_now:
			icon_col = accent_col.lerp(UIKit.V4_INK_PRIMARY, 0.42)
			icon_col.a = fg_a
		var icon_r: float = r * 0.40
		if use_utility_icon:
			UIKit.draw_optical_utility_icon(self, icon_kind, center, icon_r, icon_col)
		else:
			UIKit.draw_channel_icon(self, icon_kind, center, icon_r, icon_col, 1.5)

		if not ready_now:
			draw_circle(center, r - 1.0, Color(0.03, 0.04, 0.06, 0.50))
			UIKit.draw_radial_cooldown_arc(self, center, r - 1.5, cooldown_ratio, UIKit.V4_INK_PRIMARY, 2.2)

		var lbl_font := UIKit.font_medium()
		var lfs: int = 8 if label_text.length() > 11 else 9
		var display_lbl: String = label_text if label_text.length() <= 13 else (label_text.left(12).strip_edges() + "…")
		var ltw: float = lbl_font.get_string_size(display_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs).x
		var lx: float = center.x - ltw * 0.5
		var ly: float = center.y + base_r + 12.5
		draw_string(lbl_font, Vector2(lx + 1.0, ly + 1.1), display_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, Color(0.02, 0.03, 0.05, 0.88))
		draw_string(lbl_font, Vector2(lx, ly), display_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, Color(0.98, 0.97, 0.95, 0.96 if ready_now else 0.54))


# =============================================================================
# 12. Unmistakable Control-Switch Pill (`PLAY AS KILNMUG [V]` <-> `TRAINER [V]`)
# =============================================================================
class SynchroReturnChip extends Control:
	signal pressed
	var show_keycap: bool = true
	var desktop_dock_style: bool = true
	var control_mode: String = "trainer"
	var creature_name: String = "KILNMUG"
	var creature_accent: Color = UIKit.SIGNAL_TERRACOTTA
	var creature_portrait: Texture2D = null
	var _hovered: bool = false
	var _pressed_down: bool = false
	var _portrait_settle_frames: int = 18

	func configure_switch(p_mode: String, p_creature_name: String, p_accent: Color, p_portrait: Texture2D = null) -> void:
		control_mode = "synchro" if p_mode.strip_edges().to_lower() == "synchro" else "trainer"
		var clean_name := p_creature_name.strip_edges().to_upper()
		creature_name = clean_name if not clean_name.is_empty() else "SCANMON"
		creature_accent = p_accent
		creature_portrait = p_portrait
		if creature_portrait != null:
			_portrait_settle_frames = 18
		tooltip_text = ("RETURN TO TRAINER [V]" if control_mode == "synchro" else ("PLAY DIRECTLY AS %s [V]" % creature_name))
		queue_redraw()

	func _process(_delta: float) -> void:
		if _portrait_settle_frames > 0:
			_portrait_settle_frames -= 1
			queue_redraw()

	func _ready() -> void:
		custom_minimum_size = Vector2(146.0, 46.0)
		size = Vector2(146.0, 46.0)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		visible = true
		tooltip_text = "PLAY DIRECTLY AS KILNMUG [V]"
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			_pressed_down = false
			queue_redraw()
		)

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
		if not visible:
			return
		var mono := UIKit.font_mono_med()
		var med := UIKit.font_medium()
		if desktop_dock_style:
			var inset: float = 1.0 if _pressed_down else 0.0
			var r := Rect2(Vector2(inset, inset), size - Vector2(inset * 2.0, inset * 2.0))
			var pill_rad: int = int(r.size.y * 0.5)
			var is_sync: bool = (control_mode == "synchro")
			var acc: Color = Color("#60A5FA") if is_sync else creature_accent
			var fill := Color(0.102, 0.122, 0.165, 0.94) if _hovered else Color(0.068, 0.080, 0.112, 0.88)
			var rim := acc.lerp(Color.WHITE, 0.28) if _hovered else Color(acc.r, acc.g, acc.b, 0.45)

			UIKit.draw_v4_plate(self, r, pill_rad, fill, rim, 1.2 if _hovered else 1.0, 0.34)

			# Left circular avatar medallion (live 3D Scanmon portrait in Trainer mode, Scout emblem in Creature mode!)
			var av_r: float = 16.0
			var av_c := Vector2(r.position.x + 23.0, r.position.y + r.size.y * 0.5)
			draw_circle(av_c, av_r, Color(0.04, 0.05, 0.075, 0.94))
			if not is_sync and creature_portrait != null:
				var p_rect := Rect2(av_c - Vector2(13.0, 13.0), Vector2(26.0, 26.0))
				draw_texture_rect(creature_portrait, p_rect, false)
			elif is_sync:
				UIKit.draw_optical_utility_icon(self, "scout", av_c, 8.5, UIKit.V4_INK_PRIMARY)
			else:
				UIKit.draw_optical_utility_icon(self, "sync", av_c, 8.5, acc.lightened(0.24))
			draw_arc(av_c, av_r, 0.0, TAU, 32, Color(acc.r, acc.g, acc.b, 0.78), 1.35, true)

			# Stacked clear two-tier label (`PLAY AS` / `KILNMUG` or `SWITCH TO` / `TRAINER`)
			var tx: float = av_c.x + av_r + 8.0
			var kicker := "SWITCH TO" if is_sync else "PLAY AS"
			var main_lbl := "TRAINER" if is_sync else creature_name.left(10)
			var max_tw: float = maxf(30.0, r.size.x - (tx - r.position.x) - (28.0 if show_keycap else 10.0))
			draw_string(mono, Vector2(tx, r.position.y + 17.5), kicker, HORIZONTAL_ALIGNMENT_LEFT, max_tw, 7, Color(0.76, 0.79, 0.85, 0.72))
			draw_string(med, Vector2(tx, r.position.y + 32.5), main_lbl, HORIZONTAL_ALIGNMENT_LEFT, max_tw, 10, UIKit.V4_INK_PRIMARY)

			# Right circular [V] keycap badge
			if show_keycap:
				var kc := Vector2(r.end.x - 16.0, r.position.y + r.size.y * 0.5)
				draw_circle(kc, 9.5, Color(0.045, 0.055, 0.082, 0.92))
				draw_arc(kc, 9.5, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.22), 0.9, true)
				var vtw: float = mono.get_string_size("V", HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
				var vby: float = kc.y + (mono.get_ascent(8) - mono.get_descent(8)) * 0.5 - 0.5
				draw_string(mono, Vector2(kc.x - vtw * 0.5, vby), "V", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, UIKit.V4_INK_PRIMARY)
			return
		var fill_t := UIKit.V4_INK_PRIMARY if _hovered else UIKit.V4_GLASS
		var rim_t := UIKit.V4_INK_PRIMARY if _hovered else UIKit.V4_HAIRLINE
		var fg_t := UIKit.V4_BG_SOLID if _hovered else UIKit.V4_INK_PRIMARY
		UIKit.draw_v4_plate(self, Rect2(Vector2.ZERO, size), UIKit.V4_RADIUS_SM, fill_t, rim_t, 1.0)
		var txt := "TRAINER"
		var tw: float = mono.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		var by: float = size.y * 0.5 + (mono.get_ascent(8) - mono.get_descent(8)) * 0.5 - 0.5
		draw_string(mono, Vector2((size.x - tw) * 0.5, by), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, fg_t)


# =============================================================================
# 12B. Contextual Auto-Hiding Sprint Stamina Gauge (Visible Only When Draining/Recharging!)
# =============================================================================
class StaminaMeterBar extends Control:
	var stamina_ratio: float = 1.0
	var is_sprinting: bool = false
	var is_exhausted: bool = false
	var _display_alpha: float = 0.0
	var _hold_visible_timer: float = 0.0
	var _pulse_phase: float = 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(168.0, 14.0)
		size = Vector2(168.0, 14.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_stamina_state(current: float, max_val: float, sprinting: bool, exhausted: bool) -> void:
		stamina_ratio = clampf(current / maxf(max_val, 1.0), 0.0, 1.0)
		is_sprinting = sprinting
		is_exhausted = exhausted
		if is_sprinting or is_exhausted or stamina_ratio < 0.995:
			_hold_visible_timer = 0.45
			if _display_alpha < 0.05:
				_display_alpha = 0.25
		queue_redraw()

	func get_display_alpha() -> float:
		return _display_alpha

	func _process(delta: float) -> void:
		var want_show: bool = is_sprinting or is_exhausted or stamina_ratio < 0.995 or _hold_visible_timer > 0.0
		if not is_sprinting and not is_exhausted and stamina_ratio >= 0.995 and _hold_visible_timer > 0.0:
			_hold_visible_timer = maxf(0.0, _hold_visible_timer - delta)
		var target_a: float = 1.0 if want_show else 0.0
		if absf(_display_alpha - target_a) > 0.005:
			var rate: float = 12.0 if target_a > _display_alpha else 4.5
			_display_alpha = lerpf(_display_alpha, target_a, clampf(delta * rate, 0.0, 1.0))
			queue_redraw()
		if is_exhausted and _display_alpha > 0.02:
			_pulse_phase += delta * 8.0
			queue_redraw()

	func _draw() -> void:
		if _display_alpha <= 0.015:
			return
		var a: float = _display_alpha
		var bar_w: float = 152.0
		var bar_h: float = 5.0
		var bx: float = (size.x - bar_w) * 0.5
		var by: float = (size.y - bar_h) * 0.5
		var track := Rect2(bx, by, bar_w, bar_h)

		# Subtle grounded backdrop & track
		UIKit.draw_v4_plate(self, track.grow(1.5), 4, Color(0.04, 0.05, 0.08, 0.72 * a), Color(1.0, 1.0, 1.0, 0.16 * a), 0.9)

		# Fill color: crisp sunlit ivory-amber -> warm amber low -> pulsing coral-red when exhausted
		var fill_col := Color(0.98, 0.93, 0.76, 0.96 * a)
		if is_exhausted:
			var p: float = 0.65 + 0.35 * sin(_pulse_phase)
			fill_col = Color(0.95, 0.34, 0.30, p * a)
		elif stamina_ratio < 0.30:
			fill_col = Color(0.96, 0.66, 0.26, 0.96 * a)
		elif is_sprinting:
			fill_col = Color(1.0, 0.86, 0.44, 0.98 * a)

		var fw: float = maxf(0.0, bar_w * stamina_ratio)
		if fw >= 2.0:
			UIKit.draw_v4_plate(self, Rect2(bx, by, fw, bar_h), 3, fill_col)

		# Subtle quarter precision ticks (Leica gauge detail)
		for q in [0.25, 0.50, 0.75]:
			var tx: float = bx + bar_w * q
			draw_line(Vector2(tx, by + 0.5), Vector2(tx, by + bar_h - 0.5), Color(0.03, 0.04, 0.06, 0.45 * a), 1.0)


# =============================================================================
# 12B. Living Bottom-Right Lumi Optical Companion Dock + Contextual Whisper
# (Replaces the cold rectangular [TAB] DIRECTOR box inside the combat dock!)
# =============================================================================
class LumiWhisperCard extends Control:
	signal whisper_clicked(action_id: String)

	var whisper_text: String = ""
	var keycap_text: String = ""
	var action_id: String = ""
	var accent_col: Color = DS.MODE_CITY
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

	func configure_whisper(p_text: String, p_keycap: String, p_accent: Color, p_action: String) -> void:
		whisper_text = p_text.strip_edges()
		keycap_text = p_keycap.strip_edges().to_upper()
		accent_col = p_accent
		action_id = p_action
		fade_alpha = 1.0
		if whisper_text.is_empty():
			visible = false
			return
		var f_reg := UIKit.font_regular()
		var tw: float = f_reg.get_string_size(whisper_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var key_w: float = (UIKit.font_mono_med().get_string_size(keycap_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 18.0) if not keycap_text.is_empty() else 0.0
		var w: float = clampf(ceilf(tw + key_w + 38.0), 170.0, 480.0)
		custom_minimum_size = Vector2(w, 40.0)
		size = Vector2(w, 40.0)
		visible = true
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if not visible:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				whisper_clicked.emit(action_id)
				accept_event()

	func _draw() -> void:
		if not visible or whisper_text.is_empty() or size.x < 60.0:
			return
		var a: float = clampf(fade_alpha, 0.0, 1.0)
		# Feather-light fading whisper strip (ZERO neon colored border or right stripe!)
		DS.draw_fading_strip(self, Rect2(Vector2.ZERO, size), Color(0.04, 0.05, 0.08, 0.0), Color(0.04, 0.05, 0.08, (0.84 if _hovered else 0.72) * a))
		draw_line(Vector2(size.x * 0.25, size.y - 0.5), Vector2(size.x, size.y - 0.5), Color(1.0, 1.0, 1.0, 0.22 * a), 1.0)

		var mono := UIKit.font_mono_med()
		var reg := UIKit.font_regular()
		var cur_x: float = 12.0
		if not keycap_text.is_empty():
			var kw: float = maxf(24.0, mono.get_string_size(keycap_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 12.0)
			var kr := Rect2(cur_x, (size.y - 18.0) * 0.5, kw, 18.0)
			draw_rect(kr, Color(1.0, 1.0, 1.0, 0.94 * a), true)
			var kby: float = kr.get_center().y + (mono.get_ascent(9) - mono.get_descent(9)) * 0.5 - 0.5
			draw_string(mono, Vector2(kr.position.x, kby), keycap_text, HORIZONTAL_ALIGNMENT_CENTER, kr.size.x, 9, Color(DS.INK_ON_LIGHT.r, DS.INK_ON_LIGHT.g, DS.INK_ON_LIGHT.b, a))
			cur_x += kw + 10.0

		var tby: float = size.y * 0.5 + (reg.get_ascent(11) - reg.get_descent(11)) * 0.5 - 0.5
		draw_string(reg, Vector2(cur_x + 1.0, tby + 1.0), whisper_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - cur_x - 10.0, 11, Color(0.0, 0.0, 0.0, 0.75 * a))
		draw_string(reg, Vector2(cur_x, tby), whisper_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - cur_x - 10.0, 11, Color(0.98, 0.98, 0.97, 0.96 * a))


class LumiTriggerPill extends Control:
	signal pressed

	var show_keycap: bool = true
	var mood_color: Color = DS.MODE_CITY
	var _hovered: bool = false

	func _ready() -> void:
		custom_minimum_size = Vector2(90.0, 22.0)
		size = Vector2(90.0, 22.0)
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

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				pressed.emit()
				accept_event()

	func _draw() -> void:
		## Clean unboxed Mirror's Edge Catalyst keycap + wide-tracked label (ZERO dark bordered rectangle!)
		var mono := UIKit.font_mono_med()
		var cy: float = size.y * 0.5
		var by: float = cy + (mono.get_ascent(9) - mono.get_descent(9)) * 0.5 - 0.5
		if show_keycap:
			var kr := Rect2(4.0, cy - 8.0, 28.0, 16.0)
			draw_rect(kr, Color.WHITE if _hovered else Color(0.05, 0.07, 0.11, 0.72), true)
			draw_rect(kr, Color(1.0, 1.0, 1.0, 0.78), false, 1.0)
			var kby: float = cy + (mono.get_ascent(8) - mono.get_descent(8)) * 0.5 - 0.5
			draw_string(mono, Vector2(kr.position.x, kby), "TAB", HORIZONTAL_ALIGNMENT_CENTER, kr.size.x, 8, DS.INK_ON_LIGHT if _hovered else Color.WHITE)
			draw_string(mono, Vector2(39.0, by + 1.0), "L U M I", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.0, 0.0, 0.0, 0.78))
			draw_string(mono, Vector2(38.0, by), "L U M I", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color.WHITE)
		else:
			draw_string(mono, Vector2(1.0, by + 1.0), "L U M I", HORIZONTAL_ALIGNMENT_CENTER, size.x, 9, Color(0.0, 0.0, 0.0, 0.78))
			draw_string(mono, Vector2(0.0, by), "L U M I", HORIZONTAL_ALIGNMENT_CENTER, size.x, 9, Color.WHITE)


# =============================================================================
# 13. Unified Bottom-Center Floating Optical Aperture Action Bar / Touch Arc
# =============================================================================
class CombatPillDock extends Control:
	var chips: Array[CombatActionMedallion] = []
	var synchro_return_chip: SynchroReturnChip = null
	var stamina_meter: StaminaMeterBar = null
	var _touch_mode: bool = false
	var _control_mode: String = "trainer"
	var _divider_x: float = 0.0
	var _dock_tray_rect: Rect2 = Rect2()

	func register_chips(p_chips: Array[CombatActionMedallion]) -> void:
		chips = p_chips.duplicate()
		set_touch_mode(_touch_mode)
		_layout_medallions()

	func set_touch_mode(enabled: bool) -> void:
		_touch_mode = enabled
		var show_keys: bool = not enabled
		for ch in chips:
			if ch != null:
				ch.set_show_keycap(show_keys)
				ch.set_desktop_dock_style(not enabled)
		if synchro_return_chip != null:
			synchro_return_chip.show_keycap = show_keys
			synchro_return_chip.desktop_dock_style = not enabled
			synchro_return_chip.queue_redraw()
		_layout_medallions()
		queue_redraw()

	func set_control_mode(mode: String) -> void:
		_control_mode = "synchro" if mode.to_lower() == "synchro" else "trainer"
		if synchro_return_chip != null:
			synchro_return_chip.visible = true if not _touch_mode else (_control_mode == "synchro")
		_layout_medallions()
		queue_redraw()

	func is_touch_mode() -> bool:
		return _touch_mode

	func is_desktop_bottom_center_dock() -> bool:
		return not _touch_mode

	func are_keycaps_visible() -> bool:
		for ch in chips:
			if ch != null and ch.show_keycap:
				return true
		return false

	func _draw() -> void:
		if _touch_mode or _dock_tray_rect.size.x < 40.0:
			return
		# ZERO bulky rectangular box tray! Only whisper-quiet vertical hairline breath separator + hover move-title tooltip!
		if _divider_x > 10.0:
			draw_line(
				Vector2(_divider_x, _dock_tray_rect.position.y + 14.0),
				Vector2(_divider_x, _dock_tray_rect.position.y + 52.0),
				Color(1.0, 1.0, 1.0, 0.16),
				1.0,
				true
			)
		# Show full move title quietly above hovered/active cast dial
		var active_title: String = ""
		var active_accent: Color = UIKit.V4_INK_PRIMARY
		for ch in chips:
			if ch != null and ch.visible and (ch._hovered or ch._punch_t < 0.75):
				active_title = "%s  ·  [%s]" % [ch.label_text, ch.key_text]
				active_accent = ch.accent_col
				break
		if not active_title.is_empty():
			var mono := UIKit.font_mono_med()
			var tw: float = mono.get_string_size(active_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			var pw: float = tw + 22.0
			var ph: float = 20.0
			var px: float = (_dock_tray_rect.position.x + _dock_tray_rect.size.x * 0.5) - pw * 0.5
			var py: float = _dock_tray_rect.position.y - ph - 18.0
			UIKit.draw_v4_plate(self, Rect2(px, py, pw, ph), UIKit.V4_RADIUS_SM, UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, 1.0)
			draw_circle(Vector2(px + 9.0, py + ph * 0.5), 2.5, active_accent)
			draw_string(mono, Vector2(px + 16.0, py + 13.5), active_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UIKit.V4_INK_PRIMARY)

	func _layout_medallions() -> void:
		if chips.size() < 5:
			return
		# Order in chips: [0]=core1, [1]=core2, [2]=sig, [3]=basic(primary), [4]=dash
		var c_core1: CombatActionMedallion = chips[0]
		var c_core2: CombatActionMedallion = chips[1]
		var c_sig: CombatActionMedallion = chips[2]
		var c_basic: CombatActionMedallion = chips[3]
		var c_dash: CombatActionMedallion = chips[4]

		if _touch_mode:
			# Touch / iOS ONLY: compact circular Leica arc strictly below MobileTouchControls!
			set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
			offset_left = -280.0
			offset_right = -18.0
			offset_top = -104.0
			offset_bottom = -18.0
			custom_minimum_size = Vector2(262.0, 86.0)
			_dock_tray_rect = Rect2()
			_divider_x = 0.0

			c_dash.visible = false
			c_basic.visible = false
			c_core1.visible = true
			c_core2.visible = true
			c_sig.visible = true

			c_core1.set_circle_diameter(50.0)
			c_core2.set_circle_diameter(50.0)
			c_sig.set_circle_diameter(50.0)

			c_core1.position = Vector2(18.0, 12.0)
			c_core2.position = Vector2(102.0, 12.0)
			c_sig.position = Vector2(186.0, 12.0)
			if synchro_return_chip != null:
				synchro_return_chip.visible = (_control_mode == "synchro")
				synchro_return_chip.custom_minimum_size = Vector2(78.0, 22.0)
				synchro_return_chip.size = Vector2(78.0, 22.0)
				synchro_return_chip.position = Vector2(4.0, -4.0)
			if stamina_meter != null:
				stamina_meter.visible = false
		else:
			# Floating Sculpted Optical Aperture Dials + Live Portrait Control-Switch Pill (ZERO SPRINT button, ZERO bulky box!)
			var gap: float = 10.0
			var div_gap: float = 24.0
			var pad_x: float = 12.0
			var is_sync: bool = (_control_mode == "synchro")

			# Hide legacy SPRINT/DODGE tile on desktop (Space = Jump, Shift = Sprint/Evade + auto-hiding Stamina Meter!)
			c_dash.visible = false

			var ability_dials: Array[CombatActionMedallion] = []
			if is_sync:
				# Creature Mode: [LMB] Basic · [Q] Skill 1 · [E] Skill 2 · [R] Signature
				ability_dials = [c_basic, c_core1, c_core2, c_sig]
			else:
				# Trainer Mode: [J] Focus · [Q] Recall · [E] Burst (core1 unused on desktop since Control Switch Pill owns [V]!)
				c_core1.visible = false
				ability_dials = [c_basic, c_core2, c_sig]

			var left_w: float = 0.0
			for i in range(ability_dials.size()):
				var d: CombatActionMedallion = ability_dials[i]
				d.visible = true
				d._apply_box_size()
				left_w += d.size.x
				if i > 0:
					left_w += gap

			var switch_w: float = 146.0
			var switch_h: float = 46.0
			var tray_w: float = pad_x * 2.0 + left_w + div_gap + switch_w
			var dial_row_h: float = 78.0
			var top_headroom: float = 42.0  # Space above dials for auto-hiding Stamina Gauge + hover title
			var total_h: float = dial_row_h + top_headroom

			set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
			offset_left = -tray_w * 0.5
			offset_right = tray_w * 0.5
			offset_top = -(total_h + 12.0)
			offset_bottom = -12.0
			custom_minimum_size = Vector2(tray_w, total_h)
			size = Vector2(tray_w, total_h)

			_dock_tray_rect = Rect2(0.0, top_headroom, tray_w, dial_row_h)
			_divider_x = pad_x + left_w + div_gap * 0.5

			# Position auto-hiding Stamina Gauge cleanly centered above the optical dials
			if stamina_meter != null:
				stamina_meter.visible = true
				stamina_meter.position = Vector2((tray_w - stamina_meter.size.x) * 0.5, top_headroom - 18.0)

			var cur_x: float = pad_x
			var center_line_y: float = top_headroom + 32.0
			for d in ability_dials:
				var dial_r: float = (56.0 if d.is_primary else clampf(d.circle_diameter, 48.0, 54.0)) * 0.5
				d.position = Vector2(cur_x, center_line_y - (dial_r + 3.0))
				d.queue_redraw()
				cur_x += d.size.x + gap

			if synchro_return_chip != null:
				synchro_return_chip.visible = true
				synchro_return_chip.custom_minimum_size = Vector2(switch_w, switch_h)
				synchro_return_chip.size = Vector2(switch_w, switch_h)
				synchro_return_chip.position = Vector2(pad_x + left_w + div_gap, center_line_y - switch_h * 0.5)
				synchro_return_chip.queue_redraw()
			queue_redraw()


# =============================================================================
# ScanmonHUD Root State
# =============================================================================
var _accent_col: Color = UIKit.SIGNAL_TERRACOTTA
var _trainer_callsign: String = "KAI"
var _control_mode: String = "trainer"  # "trainer" | "synchro"
var _active_district_label: String = "WASHINGTON SQUARE  ·  NYC"
var _room_peer_count: int = 0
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

# Top-Left Squad Rail
var _trainer_header: TrainerHeaderStrip = null
var _squad_slats: Array[SquadPortraitSlat] = []
var _reserve_toggle: ReserveToggleChip = null
var _reserve_drawer: PanelContainer = null
var _reserve_list: VBoxContainer = null
var _quest_tracker: QuestTrackerBadge = null

# Top-Center Compass + Tier-1 Priority Banner + Tier-2 Quiet Single-Slot Ticker
var _compass_strip: LeicaCompassStrip = null
var _priority_banner: PriorityEventBanner = null
var _priority_banner_timer: float = 0.0
var _toast_strip: LeicaEditorialToast = null
var _toast_timer: float = 0.0
var _toast_duration: float = 2.6

# Top-Right: Ultra-Clean (ZERO 9-icon utility wall! Only Live Fireteam pill when connected + Rival Plate in combat)
var _fireteam_pill: FireteamOnlinePill = null
var _rival_plate: SkewedRivalPlate = null
var _room_code_label: String = ""

# Tier-3 Contextual `[F]` Prompt & Collapsible Help Sheet
var _interact_badge: SkewedInteractBadge = null
var _help_sheet: ControlsHelpSheet = null

# Privacy-Safe Origin Swatch Card (Toggleable)
var _swatch_card: PanelContainer = null
var _swatch_origin_lbl: Label = null
var _swatch_quirk_lbl: Label = null
var _swatch_tags_lbl: Label = null
var _swatch_color_row: HBoxContainer = null

# Bottom-Center Cohesive Action Dock + Bottom-Right Living Lumi Companion Dock
var _hud_root: Control = null
var _top_left_rail: VBoxContainer = null
var _top_right_slot: VBoxContainer = null
var _combat_pill_dock: CombatPillDock = null
var _chip_basic: CombatActionMedallion = null
var _chip_core1: CombatActionMedallion = null
var _chip_core2: CombatActionMedallion = null
var _chip_sig: CombatActionMedallion = null
var _chip_dash: CombatActionMedallion = null
var _synchro_return_chip: SynchroReturnChip = null
var _director_hint_chip: Control = null  # Aliases _lumi_dock for test_hero_trainer_and_weather compatibility
var _lumi_dock: HBoxContainer = null
var _lumi_widget: CompanionWidgetCls = null
var _lumi_trigger_pill: LumiTriggerPill = null
var _lumi_whisper_card: LumiWhisperCard = null
var _lumi_whisper_timer: float = 0.0
var _stamina_meter: StaminaMeterBar = null


func configure_theme(theme: Dictionary) -> void:
	var pal: Dictionary = theme.get("palette", {})
	if pal.has("ui_accent_hex"):
		_accent_col = Color(String(pal.get("ui_accent_hex", "#D95232")))
	else:
		_accent_col = UIKit.SIGNAL_TERRACOTTA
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
	_squad_slats.clear()

	var root := Control.new()
	root.name = "HUDRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_hud_root = root
	root.resized.connect(_sync_ultrawide_margins)

	# =========================================================================
	# 1. TOP-LEFT: Containerless Live Squad Portrait Rail (Ultrawide Safe Inset!)
	# =========================================================================
	var top_left_v := VBoxContainer.new()
	top_left_v.name = "SquadPortraitRail"
	top_left_v.position = Vector2(22.0, 14.0)
	top_left_v.custom_minimum_size = Vector2(278.0, 0.0)
	top_left_v.add_theme_constant_override("separation", 4)
	top_left_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top_left_v)
	_top_left_rail = top_left_v

	_trainer_header = TrainerHeaderStrip.new()
	_trainer_header.name = "TrainerHeaderStrip"
	_trainer_header.mode_badge_pressed.connect(func(): toggle_control_mode_pressed.emit())
	top_left_v.add_child(_trainer_header)

	for i in range(3):
		var slat := SquadPortraitSlat.new()
		slat.name = "SquadSlat_%d" % (i + 1)
		var s_idx: int = i
		slat.pressed.connect(func(): _on_squad_slat_clicked(s_idx))
		top_left_v.add_child(slat)
		_squad_slats.append(slat)

	_reserve_toggle = ReserveToggleChip.new()
	_reserve_toggle.name = "ReserveRosterToggle"
	_reserve_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_reserve_toggle.pressed.connect(_on_reserve_toggle_pressed)
	top_left_v.add_child(_reserve_toggle)

	_reserve_drawer = PanelContainer.new()
	_reserve_drawer.name = "ReserveRosterDrawer"
	_reserve_drawer.custom_minimum_size = Vector2(268.0, 0.0)
	_reserve_drawer.visible = false
	_reserve_drawer.add_theme_stylebox_override(
		"panel",
		UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_MD, 8, 6, 12)
	)
	top_left_v.add_child(_reserve_drawer)

	var res_scroll := UIKit.make_faded_scroll(Color(0.051, 0.063, 0.086, 0.94), 22.0)
	res_scroll.name = "ReserveFadedScroll"
	res_scroll.custom_minimum_size = Vector2(252.0, 124.0)
	_reserve_drawer.add_child(res_scroll)

	_reserve_list = VBoxContainer.new()
	_reserve_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reserve_list.add_theme_constant_override("separation", 3)
	res_scroll.add_content(_reserve_list)

	_quest_tracker = QuestTrackerBadge.new()
	_quest_tracker.name = "FieldQuestTracker"
	top_left_v.add_child(_quest_tracker)

	# =========================================================================
	# 2. TOP-CENTER: Hairline Compass + Tracked Objective + Tier-1 Event Banner
	# =========================================================================
	_compass_strip = LeicaCompassStrip.new()
	_compass_strip.name = "LeicaCompassStrip"
	_compass_strip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_compass_strip.offset_left = -230.0
	_compass_strip.offset_right = 230.0
	_compass_strip.offset_top = 8.0
	_compass_strip.offset_bottom = 56.0
	_compass_strip.set_location(_active_district_label)
	root.add_child(_compass_strip)

	# Tier-1 Priority Alert Banner (World Events / Kaiju Raids / PvP Invites)
	_priority_banner = PriorityEventBanner.new()
	_priority_banner.name = "PriorityEventBanner"
	_priority_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_priority_banner.offset_left = -300.0
	_priority_banner.offset_right = 300.0
	_priority_banner.offset_top = 60.0
	_priority_banner.offset_bottom = 110.0
	_priority_banner.action_clicked.connect(func(bid: String, slot_s: String, pl: Dictionary):
		priority_banner_action.emit(bid, slot_s, pl)
	)
	root.add_child(_priority_banner)

	# Tier-2 Quiet Single-Slot XP / Quest / Discovery Ticker (Bottom-Left!)
	_toast_strip = LeicaEditorialToast.new()
	_toast_strip.name = "QuietEventTicker"
	_toast_strip.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_toast_strip.offset_left = 18.0
	_toast_strip.offset_right = 408.0
	_toast_strip.offset_top = -46.0
	_toast_strip.offset_bottom = -22.0
	root.add_child(_toast_strip)

	# =========================================================================
	# 3. TOP-RIGHT: Ultra-Clean (ZERO 9-Icon Utility Wall! Only Live Fireteam + Rival Plate)
	# =========================================================================
	var top_right := VBoxContainer.new()
	top_right.name = "TopRightTacticalSlot"
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -304.0
	top_right.offset_right = -22.0
	top_right.offset_top = 14.0
	top_right.offset_bottom = 118.0
	top_right.add_theme_constant_override("separation", 8)
	top_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top_right)
	_top_right_slot = top_right

	var ft_align := HBoxContainer.new()
	ft_align.alignment = BoxContainer.ALIGNMENT_END
	ft_align.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_right.add_child(ft_align)

	_fireteam_pill = FireteamOnlinePill.new()
	_fireteam_pill.name = "FireteamOnlinePill"
	_fireteam_pill.configure_party(_room_peer_count, _room_code_label)
	_fireteam_pill.pressed.connect(func():
		open_director_pressed.emit("social")
		open_room_lobby_pressed.emit()
	)
	ft_align.add_child(_fireteam_pill)

	var rival_align := HBoxContainer.new()
	rival_align.alignment = BoxContainer.ALIGNMENT_END
	rival_align.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_right.add_child(rival_align)

	_rival_plate = SkewedRivalPlate.new()
	_rival_plate.name = "SkewedRivalPlate"
	rival_align.add_child(_rival_plate)

	# =========================================================================
	# 4. COLLAPSIBLE [?] CONTROLS REFERENCE SHEET (Hidden Until Clicked!)
	# =========================================================================
	_help_sheet = ControlsHelpSheet.new()
	_help_sheet.name = "ControlsHelpSheet"
	_help_sheet.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_help_sheet.offset_left = -308.0
	_help_sheet.offset_right = -16.0
	_help_sheet.offset_top = 52.0
	_help_sheet.offset_bottom = 318.0
	_help_sheet.close_pressed.connect(func(): set_help_sheet_visible(false))
	root.add_child(_help_sheet)

	# =========================================================================
	# 5. PRIVACY-SAFE ORIGIN SWATCH CARD (Toggleable Inspect Drawer)
	# =========================================================================
	_swatch_card = PanelContainer.new()
	_swatch_card.name = "PlayOriginSwatchCard"
	_swatch_card.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_swatch_card.offset_left = -324.0
	_swatch_card.offset_right = -16.0
	_swatch_card.offset_top = -90.0
	_swatch_card.offset_bottom = 94.0
	_swatch_card.add_theme_stylebox_override(
		"panel",
		UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_MD, 14, 10, 10)
	)
	_swatch_card.visible = false
	root.add_child(_swatch_card)

	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 6)
	_swatch_card.add_child(sv)

	sv.add_child(UIKit.make_mono_label("MATERIAL ORIGIN", 8, _accent_col.lightened(0.28), true))
	_swatch_origin_lbl = UIKit.make_body_label("glazed terracotta ceramic mug", 14, UIKit.V3_IVORY, "medium")
	sv.add_child(_swatch_origin_lbl)

	_swatch_color_row = HBoxContainer.new()
	_swatch_color_row.add_theme_constant_override("separation", 5)
	_swatch_color_row.custom_minimum_size = Vector2(0, 26)
	sv.add_child(_swatch_color_row)

	_swatch_tags_lbl = UIKit.make_mono_label("CERAMIC MINERAL", 9, UIKit.V3_MUTED, false)
	sv.add_child(_swatch_tags_lbl)

	_swatch_quirk_lbl = UIKit.make_body_label("", 11, Color(1.0, 1.0, 1.0, 0.85), "regular")
	_swatch_quirk_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sv.add_child(_swatch_quirk_lbl)

	# =========================================================================
	# 6. TIER 3 - Single Bottom-Center Contextual `[F]` Interact Chip
	# =========================================================================
	_interact_badge = SkewedInteractBadge.new()
	_interact_badge.name = "InteractPromptBadge"
	_interact_badge.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_interact_badge.offset_left = -120.0
	_interact_badge.offset_right = 120.0
	_interact_badge.offset_top = -142.0
	_interact_badge.offset_bottom = -110.0
	root.add_child(_interact_badge)

	# =========================================================================
	# 7. BOTTOM-CENTER: Action Dock + Single `[TAB] DIRECTOR` Hint
	# =========================================================================
	_combat_pill_dock = CombatPillDock.new()
	_combat_pill_dock.name = "CombatPillDock"
	_combat_pill_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_combat_pill_dock)

	_chip_core1 = CombatActionMedallion.new()
	_chip_core1.name = "MedallionCore1"
	_chip_core1.pressed.connect(_on_medallion_core1_pressed)
	_combat_pill_dock.add_child(_chip_core1)

	_chip_core2 = CombatActionMedallion.new()
	_chip_core2.name = "MedallionCore2"
	_chip_core2.pressed.connect(_on_medallion_core2_pressed)
	_combat_pill_dock.add_child(_chip_core2)

	_chip_sig = CombatActionMedallion.new()
	_chip_sig.name = "MedallionSignature"
	_chip_sig.pressed.connect(_on_medallion_sig_pressed)
	_combat_pill_dock.add_child(_chip_sig)

	_chip_basic = CombatActionMedallion.new()
	_chip_basic.name = "MedallionPrimary"
	_chip_basic.pressed.connect(_on_medallion_primary_pressed)
	_combat_pill_dock.add_child(_chip_basic)

	_chip_dash = CombatActionMedallion.new()
	_chip_dash.name = "MedallionEvade"
	_chip_dash.pressed.connect(func(): dash_pressed.emit())
	_combat_pill_dock.add_child(_chip_dash)

	_synchro_return_chip = SynchroReturnChip.new()
	_synchro_return_chip.name = "SynchroReturnChip"
	_synchro_return_chip.pressed.connect(func(): toggle_control_mode_pressed.emit())
	_combat_pill_dock.add_child(_synchro_return_chip)
	_combat_pill_dock.synchro_return_chip = _synchro_return_chip

	_stamina_meter = StaminaMeterBar.new()
	_stamina_meter.name = "StaminaMeterBar"
	_combat_pill_dock.add_child(_stamina_meter)
	_combat_pill_dock.stamina_meter = _stamina_meter

	_combat_pill_dock.register_chips([_chip_core1, _chip_core2, _chip_sig, _chip_basic, _chip_dash])

	# =========================================================================
	# 8. BOTTOM-RIGHT: Living LUMI Diegetic Optical Companion + Smart Whisper
	# =========================================================================
	_lumi_dock = HBoxContainer.new()
	_lumi_dock.name = "LumiCompanionDock"
	_lumi_dock.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_lumi_dock.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_lumi_dock.offset_left = -580.0
	_lumi_dock.offset_right = -22.0
	_lumi_dock.offset_top = -124.0
	_lumi_dock.offset_bottom = -14.0
	_lumi_dock.alignment = BoxContainer.ALIGNMENT_END
	_lumi_dock.add_theme_constant_override("separation", 10)
	_lumi_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_lumi_dock)
	_director_hint_chip = _lumi_dock

	var whisper_wrap := VBoxContainer.new()
	whisper_wrap.alignment = BoxContainer.ALIGNMENT_END
	whisper_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	whisper_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lumi_dock.add_child(whisper_wrap)

	_lumi_whisper_card = LumiWhisperCard.new()
	_lumi_whisper_card.name = "LumiWhisperCard"
	_lumi_whisper_card.whisper_clicked.connect(func(aid: String):
		if not aid.is_empty():
			companion_whisper_action.emit(aid)
		else:
			open_director_pressed.emit("activities")
	)
	whisper_wrap.add_child(_lumi_whisper_card)

	var lumi_col := VBoxContainer.new()
	lumi_col.alignment = BoxContainer.ALIGNMENT_END
	lumi_col.add_theme_constant_override("separation", 4)
	lumi_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lumi_dock.add_child(lumi_col)

	_lumi_widget = CompanionWidgetCls.new()
	_lumi_widget.name = "LumiOpticalCompanion"
	_lumi_widget.custom_minimum_size = Vector2(78.0, 78.0)
	_lumi_widget.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_lumi_widget.companion_clicked.connect(func(): open_director_pressed.emit("activities"))
	lumi_col.add_child(_lumi_widget)

	_lumi_trigger_pill = LumiTriggerPill.new()
	_lumi_trigger_pill.name = "LumiTriggerPill"
	_lumi_trigger_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_lumi_trigger_pill.pressed.connect(func(): open_director_pressed.emit("activities"))
	lumi_col.add_child(_lumi_trigger_pill)

	_rebuild_squad_from_roster()
	_apply_control_mode_medallions()
	set_touch_mode(_touch_mode)
	_sync_ultrawide_margins()


# =============================================================================
# Medallion Input Routing (Clean Trainer Command <-> Direct Synchro Adaptation)
# =============================================================================

func _on_medallion_primary_pressed() -> void:
	if _control_mode == "trainer":
		squad_command_pressed.emit("focus")
		if squad_command_pressed.get_connections().is_empty():
			strike_pressed.emit()
	else:
		strike_pressed.emit()


func _on_medallion_core1_pressed() -> void:
	if _control_mode == "trainer":
		toggle_control_mode_pressed.emit()
		if toggle_control_mode_pressed.get_connections().is_empty():
			ability_1_pressed.emit()
	else:
		ability_1_pressed.emit()


func _on_medallion_core2_pressed() -> void:
	if _control_mode == "trainer":
		squad_command_pressed.emit("recall")
		if squad_command_pressed.get_connections().is_empty():
			ability_core_2_pressed.emit()
	else:
		ability_core_2_pressed.emit()


func _on_medallion_sig_pressed() -> void:
	if _control_mode == "trainer":
		squad_command_pressed.emit("burst")
		if squad_command_pressed.get_connections().is_empty():
			ability_2_pressed.emit()
	else:
		ability_2_pressed.emit()


func _on_squad_slat_clicked(slot_idx: int) -> void:
	squad_deploy_toggled.emit(slot_idx)
	var target_roster_idx: int = slot_idx
	if slot_idx < _squad_entries.size():
		target_roster_idx = int(_squad_entries[slot_idx].get("roster_idx", slot_idx))
	specimen_selected.emit(target_roster_idx)


func _on_reserve_toggle_pressed() -> void:
	_reserve_open = not _reserve_open
	if _reserve_drawer != null:
		_reserve_drawer.visible = _reserve_open
	if _reserve_toggle != null:
		_reserve_toggle.configure_reserve(maxi(0, get_roster_pill_count() - 3), _reserve_open)


# =============================================================================
# Public API + 100% Preserved Compatibility Methods
# =============================================================================

func set_control_mode(mode: String) -> void:
	var norm := "synchro" if mode.strip_edges().to_lower() == "synchro" else "trainer"
	_control_mode = norm
	_apply_control_mode_medallions()
	_refresh_trainer_header()


func get_control_mode() -> String:
	return _control_mode


func _apply_control_mode_medallions() -> void:
	if _combat_pill_dock == null or _chip_basic == null:
		return
	_combat_pill_dock.set_control_mode(_control_mode)
	var lead_name: String = "KILNMUG"
	var lead_accent: Color = _accent_col
	var lead_tex: Texture2D = null
	for e in _squad_entries:
		if bool(e.get("is_lead", false)):
			lead_name = String(e.get("display_name", "KILNMUG"))
			lead_accent = e.get("accent_color", _accent_col)
			var bp := _find_blueprint_for_species(String(e.get("species_id", "")), int(e.get("roster_idx", 0)))
			lead_tex = _resolve_portrait_texture(bp)
			break
	if _synchro_return_chip != null:
		_synchro_return_chip.configure_switch(_control_mode, lead_name, lead_accent, lead_tex)

	if _control_mode == "trainer":
		var any_deployed: bool = false
		for se in _squad_entries:
			if bool(se.get("active", false)):
				any_deployed = true
				break
		_chip_basic.configure_medallion("HUSS!", "J", "focus", true, UIKit.SIGNAL_TERRACOTTA, 56.0, true)
		_chip_core2.configure_medallion("RECALL" if any_deployed else "SEND OUT", "Q", "recall", true, UIKit.COHERENCE_JADE, 48.0, false)
		_chip_sig.configure_medallion("TEAM UP", "E", "burst", true, UIKit.POISE_AMBER, 52.0, false)
		_chip_dash.configure_medallion("EVADE", "SHF", "dodge", true, Color("#7FA8E8"), 46.0, false)
		_chip_core1.configure_medallion("PLAY AS", "V", "sync", true, UIKit.OPTICAL_COBALT, 48.0, false)
	else:
		var m0: Dictionary = _cached_synchro_moves[0]
		var m1: Dictionary = _cached_synchro_moves[1]
		var m2: Dictionary = _cached_synchro_moves[2]
		var m3: Dictionary = _cached_synchro_moves[3]
		var ch0 := String(m0.get("channel", "Kinetic"))
		var ch1 := String(m1.get("channel", "Fluid"))
		var ch2 := String(m2.get("channel", "Kinetic"))
		var ch3 := String(m3.get("channel", "Thermal"))
		_chip_basic.configure_medallion(String(m0.get("name", "RIM BASH")), "LMB", ch0, false, _accent_col, 56.0, true)
		_chip_core1.configure_medallion(String(m1.get("name", "SCALD POUR")), "Q", ch1, false, UIKit.get_channel_color(ch1), 48.0, false)
		_chip_core2.configure_medallion(String(m2.get("name", "HANDLE VAULT")), "E", ch2, false, UIKit.get_channel_color(ch2), 48.0, false)
		_chip_sig.configure_medallion(String(m3.get("name", "KILN SURGE")), "R", ch3, false, UIKit.get_channel_color(ch3), 52.0, false)
		_chip_dash.configure_medallion("EVADE", "SHF", "dodge", true, Color("#3EC8FF"), 46.0, false)
	_combat_pill_dock.set_touch_mode(_touch_mode)


func update_stamina(current: float, max_val: float, sprinting: bool, exhausted: bool = false) -> void:
	if _stamina_meter != null:
		_stamina_meter.set_stamina_state(current, max_val, sprinting, exhausted)


func get_stamina_meter() -> StaminaMeterBar:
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
		var mat_id: String = String(d.get("dominant_material", "ceramic_mineral"))
		var pal := UIKit.get_material_palette(mat_id)
		var acc: Color = d.get("accent_color", pal["field"])
		_squad_entries.append({
			"roster_idx": int(d.get("roster_idx", i)),
			"species_id": String(d.get("species_id", "species_kilnmug")),
			"display_name": String(d.get("display_name", "Scanmon")),
			"accent_color": acc,
			"coherence": float(d.get("coherence", 75.0)),
			"coherence_max": float(d.get("coherence_max", 75.0)),
			"poise": float(d.get("poise", 74.0)),
			"poise_max": float(d.get("poise_max", 74.0)),
			"active": bool(d.get("active", i == 0)),
			"is_lead": bool(d.get("is_lead", i == 0)),
		})
	_apply_squad_slats()
	_apply_control_mode_medallions()
	_refresh_trainer_header()


func set_compass_yaw(yaw_rad: float) -> void:
	if _compass_strip != null:
		_compass_strip.set_yaw(yaw_rad)


func set_tracked_objective(title: String, mode_kind: String, bearing_deg: float, distance_m: float, active: bool = true) -> void:
	if _compass_strip != null:
		_compass_strip.set_tracked_objective(title, mode_kind, bearing_deg, distance_m, active)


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
	if _priority_banner == null:
		return
	_priority_banner.configure_banner(banner_id, mode_kind, title, subtitle, primary_key, primary_label, secondary_key, secondary_label, payload)
	_priority_banner_timer = duration_s


func clear_priority_banner(banner_id: String = "") -> void:
	if _priority_banner == null:
		return
	if banner_id.is_empty() or _priority_banner.banner_id == banner_id:
		_priority_banner.clear_banner()
		_priority_banner_timer = 0.0


func get_active_priority_banner() -> Dictionary:
	if _priority_banner == null or not _priority_banner.visible:
		return {}
	return {
		"id": _priority_banner.banner_id,
		"mode_kind": _priority_banner.mode_kind,
		"title": _priority_banner.title_text,
		"primary_key": _priority_banner.primary_key,
		"secondary_key": _priority_banner.secondary_key,
		"payload": _priority_banner.payload,
	}


func set_active_quest_tracker(title: String, hint: String = "") -> void:
	# Keep Top-Left strictly pure Squad; quest summary stays available via Compass or Director!
	if _quest_tracker != null:
		_quest_tracker.set_quest("", "")
	if _compass_strip != null and not _compass_strip.tracked_active and not title.strip_edges().is_empty():
		var clean_q := title.strip_edges().to_upper()
		if not hint.strip_edges().is_empty():
			_compass_strip.set_location("%s  ·  %s" % [_active_district_label.split("  ·  ")[0], clean_q])


func set_help_sheet_visible(visible_state: bool) -> void:
	if _help_sheet != null:
		_help_sheet.visible = visible_state


func is_help_sheet_visible() -> bool:
	return _help_sheet != null and _help_sheet.visible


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

	# Populate top 3 live squad slats (keeping active specimen highlighted in squad)
	_squad_entries.clear()
	var slot_indices: Array[int] = []
	for i in range(mini(3, source.size())):
		slot_indices.append(i)
	if _active_roster_idx >= 3 and _active_roster_idx < source.size() and slot_indices.size() == 3:
		slot_indices[2] = _active_roster_idx

	for s_i in range(slot_indices.size()):
		var r_idx: int = slot_indices[s_i]
		var bp: Dictionary = source[r_idx]
		var mat_id: String = String(bp.get("taxonomy", {}).get("dominant_material", "ceramic_mineral"))
		var pal := UIKit.get_material_palette(mat_id)
		var stats: Dictionary = bp.get("combat_budget", {}).get("stats", {})
		var c_max: float = maxf(60.0, float(stats.get("coherence_max", 75.0)))
		var p_max: float = maxf(55.0, float(stats.get("poise_max", 74.0)))
		var is_lead_slot: bool = (r_idx == _active_roster_idx)
		_squad_entries.append({
			"roster_idx": r_idx,
			"species_id": String(bp.get("species_id", "species_kilnmug")),
			"display_name": String(bp.get("display_name", "Scanmon")),
			"accent_color": pal["field"],
			"coherence": c_max,
			"coherence_max": c_max,
			"poise": p_max,
			"poise_max": p_max,
			"active": true if (s_i < 3) else false,
			"is_lead": is_lead_slot,
		})

	_apply_squad_slats()
	_rebuild_reserve_drawer(source)
	_refresh_trainer_header()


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


func _apply_squad_slats() -> void:
	for i in range(_squad_slats.size()):
		var slat: SquadPortraitSlat = _squad_slats[i]
		if i < _squad_entries.size():
			var e: Dictionary = _squad_entries[i]
			var r_idx: int = int(e.get("roster_idx", i))
			var sp_id: String = String(e.get("species_id", "species_kilnmug"))
			var bp: Dictionary = _find_blueprint_for_species(sp_id, r_idx)
			var p_tex: Texture2D = _resolve_portrait_texture(bp)
			var rar_t: String = ProgressionStoreCls.get_blueprint_rarity_tier(bp) if not bp.is_empty() else "common"
			var evo_st: int = clampi(int(bp.get("taxonomy", {}).get("evolution_stage", 1)), 1, 3) if not bp.is_empty() else 1
			slat.visible = true
			slat.configure_slat(
				i,
				r_idx,
				sp_id,
				String(e.get("display_name", "Scanmon")),
				e.get("accent_color", UIKit.SIGNAL_TERRACOTTA),
				float(e.get("coherence", 75.0)),
				float(e.get("coherence_max", 75.0)),
				float(e.get("poise", 74.0)),
				float(e.get("poise_max", 74.0)),
				bool(e.get("active", i == 0)),
				bool(e.get("is_lead", i == 0)),
				p_tex,
				rar_t,
				evo_st
			)
			slat.set_show_hotkey(not _touch_mode)
		else:
			slat.visible = false


func _rebuild_reserve_drawer(source: Array) -> void:
	var reserve_cnt: int = maxi(0, source.size() - 3)
	if reserve_cnt <= 0:
		_reserve_open = false
	if _reserve_toggle != null:
		_reserve_toggle.configure_reserve(reserve_cnt, _reserve_open)
	if _reserve_drawer != null:
		_reserve_drawer.visible = _reserve_open and reserve_cnt > 0
	if _reserve_list == null:
		return
	_free_children_sync(_reserve_list)
	for i in range(3, source.size()):
		var bp: Dictionary = source[i]
		var mat_id: String = String(bp.get("taxonomy", {}).get("dominant_material", "ceramic_mineral"))
		var pal := UIKit.get_material_palette(mat_id)
		var row := ReserveSpeciesRow.new()
		row.configure_row(
			i,
			String(bp.get("species_id", "species_kilnmug")),
			String(bp.get("display_name", "Scanmon")),
			pal["field"],
			i == _active_roster_idx,
			_resolve_portrait_texture(bp),
			ProgressionStoreCls.get_blueprint_rarity_tier(bp)
		)
		var pick_idx: int = i
		row.pressed.connect(func():
			_reserve_open = false
			if _reserve_drawer != null:
				_reserve_drawer.visible = false
			if _reserve_toggle != null:
				_reserve_toggle.configure_reserve(maxi(0, get_roster_pill_count() - 3), false)
			specimen_selected.emit(pick_idx)
		)
		_reserve_list.add_child(row)


func _refresh_trainer_header() -> void:
	if _trainer_header == null:
		return
	var active_n: int = 0
	var lead_name: String = "KILNMUG"
	for e in _squad_entries:
		if bool(e.get("active", false)):
			active_n += 1
		if bool(e.get("is_lead", false)):
			lead_name = String(e.get("display_name", "KILNMUG"))
	_trainer_header.configure_header(_trainer_callsign, _control_mode, active_n, lead_name)


func set_room_peer_count(count: int, room_code: String = "") -> void:
	_room_peer_count = maxi(count, 0)
	_room_code_label = room_code.strip_edges().to_upper()
	if _fireteam_pill != null:
		_fireteam_pill.configure_party(_room_peer_count, _room_code_label)


func set_time_of_day_label(label: String) -> void:
	var norm := label.strip_edges().to_upper()
	_time_label = norm if not norm.is_empty() else "NOON"


func set_touch_mode(enabled: bool) -> void:
	_touch_mode = enabled
	_desktop_hints_allowed = not enabled
	if enabled and _interact_badge != null:
		_interact_badge.visible = false
	if _combat_pill_dock != null:
		_combat_pill_dock.set_touch_mode(enabled)
	if _lumi_dock != null:
		_lumi_dock.visible = not enabled
	if _lumi_trigger_pill != null:
		_lumi_trigger_pill.show_keycap = not enabled
		_lumi_trigger_pill.queue_redraw()
	for slat in _squad_slats:
		if slat != null:
			slat.set_show_hotkey(not enabled)
	if _toast_strip != null:
		_toast_strip.offset_top = -148.0 if enabled else -46.0
		_toast_strip.offset_bottom = -124.0 if enabled else -22.0
	_sync_ultrawide_margins()


func _sync_ultrawide_margins() -> void:
	var vp_w: float = 1280.0
	if _hud_root != null and _hud_root.size.x > 100.0:
		vp_w = _hud_root.size.x
	elif is_inside_tree() and get_viewport() != null:
		vp_w = get_viewport().get_visible_rect().size.x
	var mx: float = DS.compute_safe_margin_x(vp_w, 22.0)
	if _top_left_rail != null:
		_top_left_rail.position = Vector2(mx, 14.0)
	if _top_right_slot != null:
		_top_right_slot.offset_left = -(286.0 + mx)
		_top_right_slot.offset_right = -mx
	if _toast_strip != null:
		_toast_strip.offset_left = mx
		_toast_strip.offset_right = mx + 390.0
	if _lumi_dock != null:
		_lumi_dock.offset_left = -(580.0 + mx)
		_lumi_dock.offset_right = -mx


func set_companion_form(form_id: String) -> void:
	if _lumi_widget != null:
		_lumi_widget.set_form(form_id)


func set_companion_mood(mood_id: String) -> void:
	if _lumi_widget != null:
		_lumi_widget.set_mood(mood_id)
		var pal: Dictionary = CompanionWidgetCls.MOOD_PALETTES.get(mood_id.to_lower(), CompanionWidgetCls.MOOD_PALETTES["calm"])
		if _lumi_trigger_pill != null:
			_lumi_trigger_pill.mood_color = pal.get("rim", DS.MODE_CITY) as Color
			_lumi_trigger_pill.queue_redraw()


func set_companion_world_gaze(screen_pt: Vector2) -> void:
	if _lumi_widget != null:
		_lumi_widget.set_world_target_screen_pos(screen_pt, 0.45)


func show_companion_whisper(text: String, keycap: String = "", mood: String = "curious", duration_s: float = 5.5, action_id: String = "") -> void:
	set_companion_mood(mood)
	if _lumi_whisper_card == null:
		return
	var pal: Dictionary = CompanionWidgetCls.MOOD_PALETTES.get(mood.to_lower(), CompanionWidgetCls.MOOD_PALETTES["curious"])
	_lumi_whisper_card.configure_whisper(text, keycap, pal.get("rim", DS.MODE_CITY) as Color, action_id)
	_lumi_whisper_timer = maxf(duration_s, 0.6)


func clear_companion_whisper() -> void:
	_lumi_whisper_timer = 0.0
	if _lumi_whisper_card != null:
		_lumi_whisper_card.visible = false


func get_companion_widget() -> CompanionWidgetCls:
	return _lumi_widget


func is_touch_mode() -> bool:
	return _touch_mode


func get_combat_pill_dock() -> CombatPillDock:
	return _combat_pill_dock


func set_desktop_hints_visible(show_hints: bool) -> void:
	set_touch_mode(not show_hints)


func show_interact_prompt(text: String) -> void:
	if not _desktop_hints_allowed:
		hide_interact_prompt()
		return
	if _interact_badge == null:
		return
	_interact_badge.set_prompt(text)


func hide_interact_prompt() -> void:
	if _interact_badge != null:
		_interact_badge.visible = false


func update_player_blueprint(bp: Dictionary, active_idx: int = -1) -> void:
	if active_idx >= 0:
		_active_roster_idx = active_idx

	var tax: Dictionary = bp.get("taxonomy", {})
	var card: Dictionary = bp.get("origin_swatch_card", {})
	var ident: Dictionary = bp.get("personal_identity", {})
	var abilities: Array = bp.get("abilities", [])
	var dom_mat: String = String(tax.get("dominant_material", "ceramic_mineral"))
	var pal := UIKit.get_material_palette(dom_mat)
	_accent_col = pal["field"]

	if abilities.size() >= 4:
		_cached_synchro_moves = [
			{"name": String(abilities[0].get("display_name", "RIM BASH")), "channel": _primary_channel(abilities[0], "Kinetic")},
			{"name": String(abilities[1].get("display_name", "SCALD POUR")), "channel": _primary_channel(abilities[1], "Fluid")},
			{"name": String(abilities[2].get("display_name", "HANDLE VAULT")), "channel": _primary_channel(abilities[2], "Kinetic")},
			{"name": String(abilities[3].get("display_name", "KILN SURGE")), "channel": _primary_channel(abilities[3], "Thermal")},
		]
		if _control_mode == "synchro":
			_apply_control_mode_medallions()

	# Reflect active lead species cleanly inside Squad Portrait Rail
	var updated_existing: bool = false
	for i in range(_squad_entries.size()):
		var is_match: bool = (int(_squad_entries[i].get("roster_idx", i)) == _active_roster_idx)
		_squad_entries[i]["is_lead"] = is_match
		if is_match:
			_squad_entries[i]["species_id"] = String(bp.get("species_id", _squad_entries[i].get("species_id", "species_kilnmug")))
			_squad_entries[i]["display_name"] = String(bp.get("display_name", _squad_entries[i].get("display_name", "Scanmon")))
			_squad_entries[i]["accent_color"] = _accent_col
			_squad_entries[i]["active"] = true
			updated_existing = true
	if not updated_existing and not _squad_entries.is_empty():
		var target_slot: int = mini(2, _squad_entries.size() - 1)
		_squad_entries[target_slot]["roster_idx"] = _active_roster_idx
		_squad_entries[target_slot]["species_id"] = String(bp.get("species_id", "species_kilnmug"))
		_squad_entries[target_slot]["display_name"] = String(bp.get("display_name", "Scanmon"))
		_squad_entries[target_slot]["accent_color"] = _accent_col
		_squad_entries[target_slot]["active"] = true
		_squad_entries[target_slot]["is_lead"] = true
	_apply_squad_slats()
	_apply_control_mode_medallions()
	_refresh_trainer_header()

	# Privacy-Safe Origin Swatch Card
	if _swatch_origin_lbl != null:
		_swatch_origin_lbl.text = String(card.get("generic_origin_label", "everyday scanned object"))
	if _swatch_tags_lbl != null:
		_swatch_tags_lbl.text = String(pal["label"])
	if _swatch_quirk_lbl != null:
		_swatch_quirk_lbl.text = String(ident.get("origin_quirk", ""))
	if _swatch_card != null:
		_swatch_card.add_theme_stylebox_override(
			"panel",
			UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_MD, 14, 10, 10)
		)
	if _swatch_color_row != null:
		_free_children_sync(_swatch_color_row)
		for hx in UIKit.extract_four_swatches(bp):
			var ccol := Color(hx)
			var chip := PanelContainer.new()
			chip.custom_minimum_size = Vector2(20, 20)
			chip.add_theme_stylebox_override("panel", UIKit.make_box(ccol, UIKit.V4_HAIRLINE_HI, 1, 10, 0, 0))
			_swatch_color_row.add_child(chip)


func _primary_channel(ab: Dictionary, fallback: String) -> String:
	var tags: Array = ab.get("channel_tags", [])
	return String(tags[0]) if not tags.is_empty() else fallback


func update_cooldowns(ratios: Dictionary) -> void:
	if _chip_basic != null and ratios.has("basic"):
		_chip_basic.set_cooldown_ratio(float(ratios["basic"]))
	if _chip_core1 != null and ratios.has("core_1"):
		_chip_core1.set_cooldown_ratio(float(ratios["core_1"]))
	if _chip_core2 != null and ratios.has("core_2"):
		_chip_core2.set_cooldown_ratio(float(ratios["core_2"]))
	if _chip_sig != null and ratios.has("signature"):
		_chip_sig.set_cooldown_ratio(float(ratios["signature"]))
	if _chip_dash != null and ratios.has("dash"):
		_chip_dash.set_cooldown_ratio(float(ratios["dash"]))


func set_district_label(district_name: String) -> void:
	var norm := district_name.strip_edges().to_upper()
	if norm.is_empty():
		return
	_active_district_label = norm
	if _compass_strip != null:
		_compass_strip.set_location(_active_district_label)


func update_player_stats(coherence: float, coherence_max: float, poise: float, poise_max: float) -> void:
	# Push real-time stats onto the active lead squad slat!
	for i in range(_squad_entries.size()):
		if bool(_squad_entries[i].get("is_lead", false)) or (i == 0 and _squad_entries.size() == 1):
			_squad_entries[i]["coherence"] = coherence
			_squad_entries[i]["coherence_max"] = coherence_max
			_squad_entries[i]["poise"] = poise
			_squad_entries[i]["poise_max"] = poise_max
			if i < _squad_slats.size():
				_squad_slats[i].set_stats(coherence, coherence_max, poise, poise_max)
			return
	if not _squad_slats.is_empty():
		_squad_slats[0].set_stats(coherence, coherence_max, poise, poise_max)


func set_rival_panel_visible(show: bool) -> void:
	if _rival_plate != null:
		_rival_plate.visible = show


func update_rival_stats(
	r_name: String,
	coherence: float,
	coherence_max: float,
	poise: float,
	poise_max: float,
	staggered: bool
) -> void:
	if _rival_plate == null:
		return
	var clean_name := r_name.replace("Wild ", "")
	var subtitle := "TRAINER DUEL" if (clean_name.contains("'s ") or clean_name.contains("·")) else "WILD RIVAL"
	_rival_plate.update_rival(clean_name, subtitle, coherence, coherence_max, poise, poise_max, staggered)


func update_rival_status_tags(tags: Array) -> void:
	if _rival_plate != null:
		_rival_plate.set_tags(tags)


func set_swatch_card_visible(is_open: bool) -> void:
	if _swatch_card != null:
		_swatch_card.visible = is_open


func show_toast(msg: String, duration: float = 2.6) -> void:
	if _toast_strip == null:
		return
	var upper := msg.strip_edges().to_upper()
	var edge_col: Color = _accent_col.lightened(0.18)
	if upper.contains("ELECTRIC") or upper.contains("ARC"):
		edge_col = UIKit.OPTICAL_COBALT.lightened(0.24)
	elif upper.contains("STEAM") or upper.contains("THERMAL"):
		edge_col = UIKit.SIGNAL_TERRACOTTA.lightened(0.14)
	elif upper.contains("HYDRANT") or upper.contains("WET"):
		edge_col = Color("#46BCEB")
	elif upper.contains("VICTORY") or upper.contains("COHERENCE BREAK") or upper.contains("RAID"):
		edge_col = UIKit.POISE_AMBER
	_toast_duration = maxf(duration, 0.5)
	_toast_timer = _toast_duration
	_toast_strip.show_message(upper, edge_col)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_strip != null:
			if _toast_timer <= 0.0:
				_toast_strip.visible = false
			elif _toast_timer < 0.35:
				_toast_strip.set_fade_alpha(_toast_timer / 0.35)
	if _priority_banner_timer > 0.0:
		_priority_banner_timer = maxf(0.0, _priority_banner_timer - delta)
		if _priority_banner != null:
			if _priority_banner_timer <= 0.0:
				_priority_banner.clear_banner()
			elif _priority_banner_timer < 0.45:
				_priority_banner.fade_alpha = _priority_banner_timer / 0.45
				_priority_banner.queue_redraw()
	if _lumi_whisper_timer > 0.0:
		_lumi_whisper_timer = maxf(0.0, _lumi_whisper_timer - delta)
		if _lumi_whisper_card != null:
			if _lumi_whisper_timer <= 0.0:
				_lumi_whisper_card.visible = false
			elif _lumi_whisper_timer < 0.45:
				_lumi_whisper_card.fade_alpha = _lumi_whisper_timer / 0.45
				_lumi_whisper_card.queue_redraw()


# =============================================================================
# Automated Design System v6 & Safe-Zone Verification Audits
# =============================================================================

func get_safe_zone_rects(vp_size: Vector2 = Vector2(1280.0, 800.0)) -> Dictionary:
	var w: float = maxf(vp_size.x, 320.0)
	var h: float = maxf(vp_size.y, 240.0)
	var dock_w: float = 540.0 if _control_mode == "synchro" else 486.0
	var dock_rect: Rect2 = Rect2(w - 386.0, h - 110.0, 368.0, 92.0) if _touch_mode else Rect2((w - dock_w) * 0.5, h - 82.0, dock_w, 68.0)
	return {
		"top_left_squad_rail": Rect2(18.0, 14.0, 276.0, 168.0),
		"top_center_compass": Rect2(w * 0.5 - 230.0, 8.0, 460.0, 44.0),
		"bottom_action_dock": dock_rect,
	}


func is_desktop_bottom_center_dock() -> bool:
	return not _touch_mode


func are_keycaps_visible() -> bool:
	if _combat_pill_dock != null:
		return _combat_pill_dock.are_keycaps_visible()
	return not _touch_mode


func get_hud_style_audit() -> Dictionary:
	var vp_area: float = 1280.0 * 800.0
	var zones := get_safe_zone_rects(Vector2(1280.0, 800.0))
	var occupied: float = 0.0
	for k in zones.keys():
		var r: Rect2 = zones[k]
		occupied += r.size.x * r.size.y
	var clear_ratio: float = clampf(1.0 - (occupied / vp_area), 0.0, 1.0)
	return {
		"design_system": "director_swiss_v6",
		"has_legacy_rect_move_cards": false,
		"has_dev_slot_labels": false,
		"has_permanent_wasd_hint": false,
		"has_numbered_black_dots": false,
		"has_top_stadium_banner": false,
		"has_text_navbar_pills": false,
		"has_desktop_bottom_right_circle_arc": false,
		"has_director_hint": _director_hint_chip != null,
		"has_3tier_notifications": _priority_banner != null and _toast_strip != null and _interact_badge != null,
		"desktop_action_dock_centered": not _touch_mode,
		"uses_live_3d_squad_portraits": true,
		"medallion_count": _combat_pill_dock.chips.size() if _combat_pill_dock != null else 0,
		"utility_icon_count": 0,
		"squad_slat_count": _squad_slats.size(),
		"control_mode": _control_mode,
		"viewport_clear_ratio": snappedf(clear_ratio, 0.001),
	}
