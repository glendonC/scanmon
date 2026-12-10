class_name DirectorOverlay
extends Control
## LUMI Ghost Navigation Mode (`[TAB]`) - Destiny 2 Nav Mode × Mirror's Edge Catalyst.
##
## Replaces heavy opaque dark-card dashboards with a live, unobstructed spatial Ghost HUD:
##   - Default `ACTIVITIES` (NAV MODE) floats transparently right over the live 3D city with
##     soft lateral edge vignettes ONLY (~45%+ center viewport completely open!), Destiny 2
##     horizontal fading gradient objective headers, unboxed Mirror's Edge Catalyst typographic
##     command lists (ZERO hidden shortcuts!), and zero colored card outlines or vertical bars.
##   - Clean unboxed Destiny-style floating top tabs (`NAV MODE`, `SQUAD`, `SPECIES`, `FIRETEAM`)
##     with crisp 2px active bottom underlines.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const CompanionWidgetCls = preload("res://ui/optical_companion_widget.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const RoomLobbyCls = preload("res://ui/room_lobby_overlay.gd")

signal close_requested
signal companion_form_changed(form_id: String)
signal track_activity_requested(waypoint: Dictionary)
signal clear_tracking_requested
signal travel_city_requested(city_id: String)
signal open_world_map_requested
signal deploy_court_duel_requested(trainer_id: String, squad_size: int)
signal deploy_kaiju_raid_requested
signal open_studio_requested(specimen_idx: int)
signal open_scan_studio_requested
signal open_species_atlas_requested
signal open_trainer_creator_requested
signal open_photo_mode_requested
signal cycle_time_of_day_requested
signal squad_swap_requested(roster_idx: int)
signal quest_accept_requested(quest_id: String)
signal challenge_pvp_requested(peer_id: String, peer_name: String)
signal summon_raid_requested(peer_id: String, peer_name: String)
signal warp_to_peer_requested(peer_id: String, peer_name: String)
signal join_room_requested(server_url: String, room_code: String, player_name: String)
signal leave_room_requested

const TAB_ACTIVITIES: String = "activities"
const TAB_SQUAD: String = "squad"
const TAB_ATLAS: String = "atlas"
const TAB_SOCIAL: String = "social"


# =============================================================================
# 1. Atmospheric Edge-Only Scrim Canvas (Center 3D World Stays Live & Open!)
# =============================================================================
class GhostNavBackdrop extends Control:
	signal empty_center_clicked
	var full_studio_mode: bool = false

	func _ready() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(event: InputEvent) -> void:
		if not full_studio_mode and event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				# Clicking the open 3D center dismisses Nav Mode cleanly!
				if mb.position.x > size.x * 0.30 and mb.position.x < size.x * 0.72 and mb.position.y > 76.0:
					empty_center_clicked.emit()
					accept_event()

	func _draw() -> void:
		if size.x < 40.0 or size.y < 40.0:
			return
		if full_studio_mode:
			# Warm architectural charcoal studio wash (Destiny 2 Character/Clan style)
			draw_rect(Rect2(Vector2.ZERO, size), Color(0.068, 0.074, 0.088, 0.90), true)
			return
		# NAV MODE: Keep the center 3D city completely unobstructed! Only feather soft lateral & top/bottom vignettes.
		var lw: float = minf(size.x * 0.40, 480.0)
		var rw: float = minf(size.x * 0.34, 400.0)
		# Left soft shadow wash for crisp white typography over sunlit plazas
		DS.draw_fading_strip(self, Rect2(0.0, 0.0, lw, size.y), Color(0.03, 0.04, 0.06, 0.76), Color(0.03, 0.04, 0.06, 0.0))
		# Right soft shadow wash
		DS.draw_fading_strip(self, Rect2(size.x - rw, 0.0, rw, size.y), Color(0.03, 0.04, 0.06, 0.0), Color(0.03, 0.04, 0.06, 0.78))
		# Top gentle sky vignette for floating tab navigation
		draw_polygon(
			PackedVector2Array([Vector2(0.0, 0.0), Vector2(size.x, 0.0), Vector2(size.x, 96.0), Vector2(0.0, 96.0)]),
			PackedColorArray([
				Color(0.03, 0.04, 0.06, 0.74), Color(0.03, 0.04, 0.06, 0.74),
				Color(0.03, 0.04, 0.06, 0.0), Color(0.03, 0.04, 0.06, 0.0),
			])
		)
		# Bottom gentle hint vignette
		draw_polygon(
			PackedVector2Array([Vector2(0.0, size.y - 68.0), Vector2(size.x, size.y - 68.0), Vector2(size.x, size.y), Vector2(0.0, size.y)]),
			PackedColorArray([
				Color(0.03, 0.04, 0.06, 0.0), Color(0.03, 0.04, 0.06, 0.0),
				Color(0.03, 0.04, 0.06, 0.68), Color(0.03, 0.04, 0.06, 0.68),
			])
		)


# =============================================================================
# 2. Destiny 2 Horizontal Fading Gradient Objective Header Strip
# =============================================================================
class FadingObjectiveStrip extends Control:
	var title_text: String = "BOILER HYDRANT KAIJU"
	var strip_color: Color = DS.SIGNAL
	var show_diamond: bool = true

	func _ready() -> void:
		custom_minimum_size = Vector2(280.0, 28.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x < 20.0:
			return
		var left_c := Color(strip_color.r, strip_color.g, strip_color.b, 0.88)
		var right_c := Color(strip_color.r, strip_color.g, strip_color.b, 0.0)
		DS.draw_fading_strip(self, Rect2(Vector2.ZERO, size), left_c, right_c)
		# Crisp 1px top-left highlight accent (Destiny 2 Tracked Pursuits touch)
		draw_line(Vector2(0.0, 0.5), Vector2(minf(size.x * 0.42, 120.0), 0.5), Color(1.0, 1.0, 1.0, 0.70), 1.0)
		var tx: float = 10.0
		if show_diamond:
			DS.draw_diamond(self, Vector2(14.0, size.y * 0.5), 4.5, Color.WHITE)
			tx = 26.0
		var fnt := UIKit.font_medium()
		var fsz: int = 11
		var ty: float = size.y * 0.5 + (fnt.get_ascent(fsz) - fnt.get_descent(fsz)) * 0.5 - 0.5
		draw_string(fnt, Vector2(tx, ty), title_text.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 8.0, fsz, Color.WHITE)


# =============================================================================
# 3. Clean Unboxed Mirror's Edge Catalyst / Destiny Typographic Action Row
#    (ZERO boxed card, ZERO colored border, ZERO rainbow dot!)
# =============================================================================
class UnboxedNavRow extends Control:
	signal pressed

	var key_text: String = ""
	var label_text: String = ""
	var right_tag: String = ""
	var is_accent_active: bool = false
	var _hovered: bool = false

	func configure_row(p_label: String, p_key: String = "", p_right: String = "", p_accent: bool = false) -> UnboxedNavRow:
		label_text = p_label.to_upper()
		key_text = p_key.to_upper()
		right_tag = p_right.to_upper()
		is_accent_active = p_accent
		custom_minimum_size = Vector2(220.0, 32.0)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		queue_redraw()
		return self

	func _ready() -> void:
		mouse_entered.connect(func(): _hovered = true; queue_redraw())
		mouse_exited.connect(func(): _hovered = false; queue_redraw())

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				pressed.emit()
				accept_event()

	func _draw() -> void:
		if size.x < 40.0:
			return
		var cy: float = size.y * 0.5
		# Flat subtle hover sweep (zero box at rest - exact Mirror's Edge Catalyst Missions list!)
		if _hovered:
			DS.draw_fading_strip(
				self,
				Rect2(Vector2.ZERO, size),
				Color(0.85, 0.08, 0.12, 0.86) if is_accent_active else Color(1.0, 1.0, 1.0, 0.16),
				Color(1.0, 1.0, 1.0, 0.0)
			)
		elif is_accent_active:
			DS.draw_fading_strip(self, Rect2(Vector2.ZERO, size), Color(1.0, 1.0, 1.0, 0.07), Color(1.0, 1.0, 1.0, 0.0))

		var x_cur: float = 6.0
		var mono := UIKit.font_mono_med()
		var med := UIKit.font_medium()

		if not key_text.is_empty():
			var kw: float = maxf(20.0, mono.get_string_size(key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 10.0)
			var kr := Rect2(x_cur, cy - 9.0, kw, 18.0)
			if _hovered:
				draw_rect(kr, Color.WHITE, true)
				var kty: float = cy + (mono.get_ascent(9) - mono.get_descent(9)) * 0.5 - 0.5
				draw_string(mono, Vector2(kr.position.x, kty), key_text, HORIZONTAL_ALIGNMENT_CENTER, kr.size.x, 9, DS.INK_ON_LIGHT)
			else:
				draw_rect(kr, Color(1.0, 1.0, 1.0, 0.55), false, 1.0)
				var kty: float = cy + (mono.get_ascent(9) - mono.get_descent(9)) * 0.5 - 0.5
				draw_string(mono, Vector2(kr.position.x, kty), key_text, HORIZONTAL_ALIGNMENT_CENTER, kr.size.x, 9, Color(1.0, 1.0, 1.0, 0.92))
			x_cur += kw + 10.0
		else:
			# Keep Swiss vertical column alignment identical even on rows without a dedicated shortcut key!
			draw_circle(Vector2(x_cur + 10.0, cy), 2.0, Color(1.0, 1.0, 1.0, 0.42))
			x_cur += 30.0

		var fg: Color = Color.WHITE if _hovered else Color(0.96, 0.96, 0.95, 0.90)
		var fsz: int = 12
		var ty: float = cy + (med.get_ascent(fsz) - med.get_descent(fsz)) * 0.5 - 0.5
		# Soft legibility shadow over bright sunlit city!
		draw_string(med, Vector2(x_cur + 1.0, ty + 1.0), label_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - x_cur - 74.0, fsz, Color(0.0, 0.0, 0.0, 0.65))
		draw_string(med, Vector2(x_cur, ty), label_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - x_cur - 74.0, fsz, fg)

		if not right_tag.is_empty():
			var r_col: Color = Color.WHITE if _hovered else Color(0.85, 0.88, 0.93, 0.62)
			var rty: float = cy + (mono.get_ascent(9) - mono.get_descent(9)) * 0.5 - 0.5
			draw_string(mono, Vector2(size.x - 86.0, rty), right_tag, HORIZONTAL_ALIGNMENT_RIGHT, 80.0, 9, r_col)


# =============================================================================
# DirectorOverlay State
# =============================================================================
var _active_tab: String = TAB_ACTIVITIES
var _active_category: String = "all"
var _context: Dictionary = {}

var _backdrop: GhostNavBackdrop = null
var _top_margin: MarginContainer = null
var _body_margin: MarginContainer = null
var _foot_margin: MarginContainer = null
var _city_title_lbl: Label = null
var _tab_buttons: Dictionary = {}
var _btn_tod: Button = null
var _btn_photo: Button = null
var _tab_pages: Dictionary = {}

# Left Nav Mode Objective & Activity List (100% Unboxed!)
var _obj_strip: FadingObjectiveStrip = null
var _obj_desc_lbl: Label = null
var _obj_track_btn: Button = null
var _obj_deploy_btn: Button = null
var _city_activities_list: VBoxContainer = null
var _tracked_summary_lbl: Label = null
var _btn_clear_track: Button = null

# Living Lumi Presence (Unboxed floating right-bottom!)
var _lumi_hero: CompanionWidgetCls = null
var _lumi_speech_lbl: Label = null
var _lumi_form_buttons: Dictionary = {}
var _lumi_think_btn: Button = null
var _lumi_form_id: String = "halftone_bust"
var _lumi_thinking_preview: bool = false

# Sub-Tab Views (Clean Studio Layouts)
var _squad_cards_row: HBoxContainer = null
var _reserve_grid: GridContainer = null
var _atlas_stats_lbl: Label = null
var _atlas_grid: GridContainer = null
var fireteam_panel: RoomLobbyCls = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	resized.connect(_sync_ultrawide_margins)
	set_active_tab(TAB_ACTIVITIES)
	_sync_ultrawide_margins()


func set_companion_form(form_id: String) -> void:
	var norm := form_id.strip_edges().to_lower()
	if not CompanionWidgetCls.FORM_LABELS.has(norm):
		norm = "halftone_bust"
	_lumi_form_id = norm
	if _lumi_hero != null:
		_lumi_hero.set_form(norm)
	_refresh_shell_button_styles()


func get_companion_widget() -> CompanionWidgetCls:
	return _lumi_hero


func _sync_lumi_commentary() -> void:
	if _lumi_hero == null or _lumi_speech_lbl == null:
		return
	if _lumi_thinking_preview:
		_lumi_hero.set_mood("thinking")
		_lumi_speech_lbl.text = "Scanning local resonance wavelengths…"
		return
	match _active_tab:
		TAB_SQUAD:
			_lumi_hero.set_mood("proud")
			_lumi_speech_lbl.text = "Select any Scanmon to swap lead or open 3D Studio."
		TAB_ATLAS:
			_lumi_hero.set_mood("curious")
			_lumi_speech_lbl.text = "Browse 6 Physical Orders or launch the infinite constellation."
		TAB_SOCIAL:
			_lumi_hero.set_mood("excited")
			_lumi_speech_lbl.text = "Share your 4-letter party code or QR invite."
		_:
			_lumi_hero.set_mood("listening")
			_lumi_speech_lbl.text = "Standing by — pick a destination or city encounter."


func _sync_ultrawide_margins() -> void:
	var vp_w: float = size.x if size.x > 100.0 else 1280.0
	var pad_x: int = int(roundf(DS.compute_safe_margin_x(vp_w, 34.0)))
	if _top_margin != null:
		_top_margin.add_theme_constant_override("margin_left", pad_x)
		_top_margin.add_theme_constant_override("margin_right", pad_x)
	if _body_margin != null:
		_body_margin.add_theme_constant_override("margin_left", pad_x)
		_body_margin.add_theme_constant_override("margin_right", pad_x)
	if _foot_margin != null:
		_foot_margin.add_theme_constant_override("margin_left", pad_x)
		_foot_margin.add_theme_constant_override("margin_right", pad_x)


func is_open() -> bool:
	return visible


func open_director(context_data: Dictionary, initial_tab: String = TAB_ACTIVITIES) -> void:
	_context = context_data.duplicate(true)
	_lumi_thinking_preview = false
	visible = true
	_sync_ultrawide_margins()
	_refresh_header_context()
	set_active_tab(initial_tab if not initial_tab.is_empty() else TAB_ACTIVITIES)
	_rebuild_active_tab()
	_sync_lumi_commentary()
	_refresh_shell_button_styles()


func close_director() -> void:
	visible = false
	close_requested.emit()


func set_active_tab(tab_id: String) -> void:
	var norm := tab_id.strip_edges().to_lower()
	if not _tab_pages.has(norm):
		norm = TAB_ACTIVITIES
	_active_tab = norm
	if _backdrop != null:
		_backdrop.full_studio_mode = (norm != TAB_ACTIVITIES)
		_backdrop.queue_redraw()
	for k in _tab_pages.keys():
		var page: Control = _tab_pages[k]
		if page != null:
			page.visible = (k == norm)
	_refresh_tab_styles()
	_rebuild_active_tab()
	_sync_lumi_commentary()


func get_active_tab() -> String:
	return _active_tab


func set_activity_category(cat_id: String) -> void:
	_active_category = cat_id.strip_edges().to_lower()
	_rebuild_activities_deck()


func get_fireteam_panel() -> RoomLobbyCls:
	return fireteam_panel


func _make_bare_text_button(caption: String, font_size: int = 11) -> Button:
	var b := Button.new()
	b.text = caption
	b.flat = true
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", UIKit.font_medium())
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", Color(0.96, 0.96, 0.95, 0.72))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


func _refresh_tab_styles() -> void:
	for tid in _tab_buttons.keys():
		var b: Button = _tab_buttons[tid]
		if b == null:
			continue
		var active: bool = (String(tid) == _active_tab)
		b.add_theme_color_override("font_color", Color.WHITE if active else Color(0.95, 0.95, 0.94, 0.56))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1.0, 1.0, 1.0, 0.08 if active else 0.0)
		sb.border_width_bottom = 2 if active else 0
		sb.border_color = Color.WHITE
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		b.add_theme_stylebox_override("normal", sb)
		var hsb := sb.duplicate() as StyleBoxFlat
		hsb.bg_color = Color(1.0, 1.0, 1.0, 0.12)
		b.add_theme_stylebox_override("hover", hsb)


func _refresh_shell_button_styles() -> void:
	for fid in _lumi_form_buttons.keys():
		var b: Button = _lumi_form_buttons[fid]
		if b == null:
			continue
		var active: bool = (String(fid) == _lumi_form_id and not _lumi_thinking_preview)
		b.add_theme_color_override("font_color", Color.WHITE if active else Color(0.95, 0.95, 0.94, 0.50))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0)
		sb.border_width_bottom = 2 if active else 0
		sb.border_color = Color.WHITE
		sb.content_margin_left = 4
		sb.content_margin_right = 4
		sb.content_margin_bottom = 2
		b.add_theme_stylebox_override("normal", sb)
	if _lumi_think_btn != null:
		var act_o: bool = _lumi_thinking_preview
		_lumi_think_btn.add_theme_color_override("font_color", Color.WHITE if act_o else Color(0.95, 0.95, 0.94, 0.50))
		var sb2 := StyleBoxFlat.new()
		sb2.bg_color = Color(0, 0, 0, 0)
		sb2.border_width_bottom = 2 if act_o else 0
		sb2.border_color = DS.SIGNAL
		sb2.content_margin_left = 4
		sb2.content_margin_right = 4
		sb2.content_margin_bottom = 2
		_lumi_think_btn.add_theme_stylebox_override("normal", sb2)


func _build_ui() -> void:
	UIKit.ensure_fonts()

	# 1. Edge-feathered Ghost Nav backdrop (center stays open over live 3D city!)
	_backdrop = GhostNavBackdrop.new()
	_backdrop.name = "GhostNavBackdrop"
	_backdrop.empty_center_clicked.connect(close_director)
	add_child(_backdrop)

	var root_v := VBoxContainer.new()
	root_v.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_v.add_theme_constant_override("separation", 0)
	add_child(root_v)

	# =========================================================================
	# TOP FLOATING DESTINY-STYLE NAVIGATION (ZERO DARK HEADER BOX!)
	# =========================================================================
	_top_margin = MarginContainer.new()
	_top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_margin.add_theme_constant_override("margin_left", 34)
	_top_margin.add_theme_constant_override("margin_right", 34)
	_top_margin.add_theme_constant_override("margin_top", 20)
	_top_margin.add_theme_constant_override("margin_bottom", 8)
	root_v.add_child(_top_margin)

	var top_h := HBoxContainer.new()
	top_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_h.add_theme_constant_override("separation", 16)
	_top_margin.add_child(top_h)

	# Top-Left: Unboxed wide-tracked sector location + 1px white underline
	var loc_v := VBoxContainer.new()
	loc_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	loc_v.add_theme_constant_override("separation", 4)
	top_h.add_child(loc_v)

	_city_title_lbl = Label.new()
	_city_title_lbl.text = "W A S H I N G T O N   S Q U A R E"
	_city_title_lbl.add_theme_font_override("font", UIKit.font_display_light())
	_city_title_lbl.add_theme_font_size_override("font_size", 14)
	_city_title_lbl.add_theme_color_override("font_color", Color.WHITE)
	_city_title_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	_city_title_lbl.add_theme_constant_override("shadow_offset_y", 1)
	loc_v.add_child(_city_title_lbl)

	var loc_rule := ColorRect.new()
	loc_rule.custom_minimum_size = Vector2(210.0, 1.0)
	loc_rule.color = Color(1.0, 1.0, 1.0, 0.34)
	loc_v.add_child(loc_rule)

	# Top-Center: Bare Floating Destiny 2 Tabs (`NAV MODE · SQUAD · SPECIES · FIRETEAM`)
	var tab_wrap := CenterContainer.new()
	tab_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_h.add_child(tab_wrap)

	var tab_h := HBoxContainer.new()
	tab_h.add_theme_constant_override("separation", 8)
	tab_wrap.add_child(tab_h)

	var tab_defs: Array[Array] = [
		[TAB_ACTIVITIES, "NAV MODE"],
		[TAB_SQUAD, "SQUAD"],
		[TAB_ATLAS, "SPECIES"],
		[TAB_SOCIAL, "FIRETEAM"],
	]
	_tab_buttons.clear()
	for td in tab_defs:
		var tid: String = String(td[0])
		var tb := _make_bare_text_button(String(td[1]), 11)
		tb.name = "GhostTab_%s" % tid
		var cap_tid: String = tid
		tb.pressed.connect(func(): set_active_tab(cap_tid))
		tab_h.add_child(tb)
		_tab_buttons[tid] = tb

	# Top-Right: Bare Destiny 2 `N A V   M O D E` Badge + Sky/Photo/Close
	var right_h := HBoxContainer.new()
	right_h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right_h.add_theme_constant_override("separation", 14)
	top_h.add_child(right_h)

	_btn_tod = _make_bare_text_button("[T] NOON", 10)
	_btn_tod.pressed.connect(func(): cycle_time_of_day_requested.emit())
	right_h.add_child(_btn_tod)

	_btn_photo = _make_bare_text_button("[P] PHOTO", 10)
	_btn_photo.pressed.connect(func():
		close_director()
		open_photo_mode_requested.emit()
	)
	right_h.add_child(_btn_photo)

	var btn_close := _make_bare_text_button("[TAB] DISMISS", 10)
	btn_close.name = "CloseDirectorButton"
	btn_close.add_theme_color_override("font_color", Color.WHITE)
	btn_close.pressed.connect(close_director)
	right_h.add_child(btn_close)

	# =========================================================================
	# MAIN FLOATING VIEWPORT BODY
	# =========================================================================
	_body_margin = MarginContainer.new()
	_body_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body_margin.add_theme_constant_override("margin_left", 34)
	_body_margin.add_theme_constant_override("margin_right", 34)
	_body_margin.add_theme_constant_override("margin_top", 22)
	_body_margin.add_theme_constant_override("margin_bottom", 16)
	root_v.add_child(_body_margin)

	var content_stack := Control.new()
	content_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body_margin.add_child(content_stack)

	_tab_pages[TAB_ACTIVITIES] = _build_ghost_nav_page()
	_tab_pages[TAB_SQUAD] = _build_squad_page()
	_tab_pages[TAB_ATLAS] = _build_atlas_page()
	_tab_pages[TAB_SOCIAL] = _build_social_page()

	for k in _tab_pages.keys():
		var p: Control = _tab_pages[k]
		p.set_anchors_preset(Control.PRESET_FULL_RECT)
		p.visible = (k == TAB_ACTIVITIES)
		content_stack.add_child(p)

	# =========================================================================
	# BOTTOM UNBOXED CONTROLS FOOTER (Exact Destiny 2 / Mirror's Edge Catalyst!)
	# =========================================================================
	_foot_margin = MarginContainer.new()
	_foot_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_foot_margin.add_theme_constant_override("margin_left", 34)
	_foot_margin.add_theme_constant_override("margin_right", 34)
	_foot_margin.add_theme_constant_override("margin_bottom", 18)
	root_v.add_child(_foot_margin)

	var foot_h := HBoxContainer.new()
	foot_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot_h.add_theme_constant_override("separation", 16)
	_foot_margin.add_child(foot_h)

	_tracked_summary_lbl = Label.new()
	_tracked_summary_lbl.text = ""
	_tracked_summary_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tracked_summary_lbl.add_theme_font_override("font", UIKit.font_mono())
	_tracked_summary_lbl.add_theme_font_size_override("font_size", 10)
	_tracked_summary_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.72))
	_tracked_summary_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.75))
	_tracked_summary_lbl.add_theme_constant_override("shadow_offset_y", 1)
	foot_h.add_child(_tracked_summary_lbl)

	_btn_clear_track = _make_bare_text_button("CLEAR WAYPOINT", 10)
	_btn_clear_track.visible = false
	_btn_clear_track.pressed.connect(func():
		clear_tracking_requested.emit()
		_context["tracked_waypoint"] = {}
		_refresh_tracked_footer()
	)
	foot_h.add_child(_btn_clear_track)

	var hint_lbl := Label.new()
	hint_lbl.text = "[Q/E] SWITCH VIEW   ·   [M] WORLD ATLAS   ·   [TAB / ESC] DISMISS"
	hint_lbl.add_theme_font_override("font", UIKit.font_mono())
	hint_lbl.add_theme_font_size_override("font_size", 10)
	hint_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.68))
	hint_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.78))
	hint_lbl.add_theme_constant_override("shadow_offset_y", 1)
	foot_h.add_child(hint_lbl)


# =============================================================================
# PAGE 1: LIVE GHOST NAV MODE (Left Unboxed Objectives · Open 3D Center · Right Navigate + Lumi)
# =============================================================================
func _build_ghost_nav_page() -> Control:
	var row := HBoxContainer.new()
	row.name = "GhostNavPage"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 24)

	# --- LEFT FLOATING COLUMN (340px, 100% UNBOXED - Destiny 2 Objective + Mirror's Edge List) ---
	var left_v := VBoxContainer.new()
	left_v.custom_minimum_size = Vector2(340.0, 0.0)
	left_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_v.add_theme_constant_override("separation", 10)
	row.add_child(left_v)

	# Top breathing space so it floats organically mid-left like Destiny 2's HOMECOMING!
	var top_air := Control.new()
	top_air.custom_minimum_size = Vector2(0.0, 18.0)
	top_air.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_v.add_child(top_air)

	_obj_strip = FadingObjectiveStrip.new()
	_obj_strip.title_text = "BOILER HYDRANT KAIJU"
	_obj_strip.strip_color = DS.SIGNAL
	left_v.add_child(_obj_strip)

	_obj_desc_lbl = Label.new()
	_obj_desc_lbl.text = "12m co-op anomaly stirring in the main plaza — rally city Scouts or deploy solo."
	_obj_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_obj_desc_lbl.add_theme_font_override("font", UIKit.font_regular())
	_obj_desc_lbl.add_theme_font_size_override("font_size", 12)
	_obj_desc_lbl.add_theme_color_override("font_color", Color(0.97, 0.97, 0.96, 0.90))
	_obj_desc_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.80))
	_obj_desc_lbl.add_theme_constant_override("shadow_offset_y", 1)
	left_v.add_child(_obj_desc_lbl)

	var obj_actions := HBoxContainer.new()
	obj_actions.add_theme_constant_override("separation", 18)
	left_v.add_child(obj_actions)

	_obj_deploy_btn = _make_bare_text_button("DEPLOY ANOMALY  →", 11)
	_obj_deploy_btn.add_theme_color_override("font_color", Color.WHITE)
	_obj_deploy_btn.pressed.connect(func():
		close_director()
		deploy_kaiju_raid_requested.emit()
	)
	obj_actions.add_child(_obj_deploy_btn)

	_obj_track_btn = _make_bare_text_button("PIN WAYPOINT", 11)
	_obj_track_btn.pressed.connect(func():
		var raid: Dictionary = _context.get("raid_activity", {})
		track_activity_requested.emit({
			"id": "kaiju_raid",
			"title": String(raid.get("title", "KAIJU ANOMALY")),
			"mode_kind": "raid",
			"world_pos": raid.get("world_pos", Vector3(0.0, 0.0, -4.0)),
		})
		close_director()
	)
	obj_actions.add_child(_obj_track_btn)

	var mid_gap := Control.new()
	mid_gap.custom_minimum_size = Vector2(0.0, 22.0)
	mid_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_v.add_child(mid_gap)

	# Nearby City Encounters (Unboxed Mirror's Edge Catalyst list!)
	var near_hdr := Label.new()
	near_hdr.text = "I N   T H I S   C I T Y"
	near_hdr.add_theme_font_override("font", UIKit.font_display_light())
	near_hdr.add_theme_font_size_override("font_size", 12)
	near_hdr.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.86))
	near_hdr.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.78))
	near_hdr.add_theme_constant_override("shadow_offset_y", 1)
	left_v.add_child(near_hdr)

	var near_rule := ColorRect.new()
	near_rule.custom_minimum_size = Vector2(0.0, 1.0)
	near_rule.color = Color(1.0, 1.0, 1.0, 0.24)
	left_v.add_child(near_rule)

	_city_activities_list = VBoxContainer.new()
	_city_activities_list.name = "UnboxedCityActivitiesList"
	_city_activities_list.add_theme_constant_override("separation", 3)
	left_v.add_child(_city_activities_list)

	# --- CENTER OPEN 3D VIEWPORT (~45% COMPLETELY UNOBSTRUCTED!) ---
	var center_open := Control.new()
	center_open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_open.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(center_open)

	# --- RIGHT FLOATING COLUMN (275px, 100% UNBOXED - All Commands Visible + Floating Lumi!) ---
	var right_v := VBoxContainer.new()
	right_v.custom_minimum_size = Vector2(275.0, 0.0)
	right_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_v.add_theme_constant_override("separation", 8)
	row.add_child(right_v)

	var top_air_r := Control.new()
	top_air_r.custom_minimum_size = Vector2(0.0, 18.0)
	top_air_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_v.add_child(top_air_r)

	var nav_hdr := Label.new()
	nav_hdr.text = "N A V I G A T E"
	nav_hdr.add_theme_font_override("font", UIKit.font_display_light())
	nav_hdr.add_theme_font_size_override("font_size", 12)
	nav_hdr.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.86))
	nav_hdr.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.78))
	nav_hdr.add_theme_constant_override("shadow_offset_y", 1)
	right_v.add_child(nav_hdr)

	var nav_rule := ColorRect.new()
	nav_rule.custom_minimum_size = Vector2(0.0, 1.0)
	nav_rule.color = Color(1.0, 1.0, 1.0, 0.24)
	right_v.add_child(nav_rule)

	# Every major screen & command right here - ZERO hidden shortcuts, ZERO boxes!
	var quick_cmds: Array[Dictionary] = [
		{"label": "WORLD ATLAS", "key": "M", "tag": "15 CITIES", "cb": func(): close_director(); open_world_map_requested.emit()},
		{"label": "OPTICAL SCANNER", "key": "C", "tag": "CAMERA", "cb": func(): close_director(); open_scan_studio_requested.emit()},
		{"label": "3D STUDIO", "key": "I", "tag": "INSPECT", "cb": func(): close_director(); open_studio_requested.emit(int(_context.get("active_roster_idx", 0)))},
		{"label": "SPECIES ATLAS", "key": "K", "tag": "TREE", "cb": func(): close_director(); open_species_atlas_requested.emit()},
		{"label": "FIRETEAM PARTY", "key": "R", "tag": "CO-OP", "cb": func(): set_active_tab(TAB_SOCIAL)},
		{"label": "TRAINER LOOK", "key": "", "tag": "STYLE", "cb": func(): close_director(); open_trainer_creator_requested.emit()},
		{"label": "PHOTO MODE", "key": "P", "tag": "LEICA", "cb": func(): close_director(); open_photo_mode_requested.emit()},
	]
	for qc in quick_cmds:
		var qrow := UnboxedNavRow.new().configure_row(String(qc["label"]), String(qc["key"]), String(qc["tag"]), false)
		qrow.pressed.connect(qc["cb"] as Callable)
		right_v.add_child(qrow)

	var push_lumi := Control.new()
	push_lumi.size_flags_vertical = Control.SIZE_EXPAND_FILL
	push_lumi.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_v.add_child(push_lumi)

	# Floating Unboxed LUMI Companion Anchor (ZERO dark card box behind Lumi!)
	var lumi_row := HBoxContainer.new()
	lumi_row.add_theme_constant_override("separation", 12)
	lumi_row.alignment = BoxContainer.ALIGNMENT_CENTER
	right_v.add_child(lumi_row)

	_lumi_hero = CompanionWidgetCls.new()
	_lumi_hero.name = "LumiHubPortrait"
	_lumi_hero.custom_minimum_size = Vector2(68.0, 68.0)
	_lumi_hero.show_backdrop_plate = false
	_lumi_hero.companion_clicked.connect(func():
		var next_f := _lumi_hero.cycle_form()
		set_companion_form(next_f)
		companion_form_changed.emit(next_f)
	)
	lumi_row.add_child(_lumi_hero)

	var lumi_txt_v := VBoxContainer.new()
	lumi_txt_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lumi_txt_v.add_theme_constant_override("separation", 4)
	lumi_row.add_child(lumi_txt_v)

	var lumi_name := Label.new()
	lumi_name.text = "L U M I"
	lumi_name.add_theme_font_override("font", UIKit.font_display_light())
	lumi_name.add_theme_font_size_override("font_size", 12)
	lumi_name.add_theme_color_override("font_color", Color.WHITE)
	lumi_txt_v.add_child(lumi_name)

	_lumi_speech_lbl = Label.new()
	_lumi_speech_lbl.text = "Standing by — pick a destination or city encounter."
	_lumi_speech_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lumi_speech_lbl.add_theme_font_override("font", UIKit.font_regular())
	_lumi_speech_lbl.add_theme_font_size_override("font_size", 11)
	_lumi_speech_lbl.add_theme_color_override("font_color", Color(0.95, 0.95, 0.94, 0.78))
	_lumi_speech_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.80))
	_lumi_speech_lbl.add_theme_constant_override("shadow_offset_y", 1)
	lumi_txt_v.add_child(_lumi_speech_lbl)

	# Bare inline shell toggle strip (`PRISM · GHOST · MECH · STAR · CLOVER · ORB`)
	var shell_h := HBoxContainer.new()
	shell_h.add_theme_constant_override("separation", 6)
	right_v.add_child(shell_h)

	_lumi_form_buttons.clear()
	for fid in CompanionWidgetCls.FORM_ORDER:
		var fb := _make_bare_text_button(String(CompanionWidgetCls.FORM_LABELS[fid]), 9)
		var cap_fid: String = fid
		fb.pressed.connect(func():
			_lumi_thinking_preview = false
			set_companion_form(cap_fid)
			companion_form_changed.emit(cap_fid)
			_sync_lumi_commentary()
		)
		shell_h.add_child(fb)
		_lumi_form_buttons[fid] = fb

	_lumi_think_btn = _make_bare_text_button("ORB", 9)
	_lumi_think_btn.pressed.connect(func():
		_lumi_thinking_preview = not _lumi_thinking_preview
		_refresh_shell_button_styles()
		_sync_lumi_commentary()
	)
	shell_h.add_child(_lumi_think_btn)

	return row


# =============================================================================
# PAGE 2: SQUAD & STUDIO (Clean High-Negative-Space Destiny Character Aesthetic)
# =============================================================================
func _build_squad_page() -> Control:
	var scroll := DS.make_faded_scroll(Color(0.068, 0.074, 0.088, 0.0), 18.0)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 20)
	scroll.add_content(v)

	v.add_child(DS.make_section_header("ACTIVE 3-SCANMON SQUAD", "Select any slot to inspect in 3D Studio or deploy in the city"))

	_squad_cards_row = HBoxContainer.new()
	_squad_cards_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_squad_cards_row.add_theme_constant_override("separation", 16)
	v.add_child(_squad_cards_row)

	var tools_row := HBoxContainer.new()
	tools_row.add_theme_constant_override("separation", 12)
	v.add_child(tools_row)

	var btn_scan := DS.make_button("OPTICAL SCAN STUDIO", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "C", 38.0, true)
	btn_scan.pressed.connect(func():
		close_director()
		open_scan_studio_requested.emit()
	)
	tools_row.add_child(btn_scan)

	var btn_studio := DS.make_button("3D ANATOMY STUDIO", DS.DSButton.Kind.SECONDARY, DS.INK_PRIMARY, "I", 38.0)
	btn_studio.pressed.connect(func():
		close_director()
		open_studio_requested.emit(int(_context.get("active_roster_idx", 0)))
	)
	tools_row.add_child(btn_studio)

	var btn_creator := DS.make_button("TRAINER LOOK", DS.DSButton.Kind.SECONDARY, DS.INK_PRIMARY, "", 38.0)
	btn_creator.pressed.connect(func():
		close_director()
		open_trainer_creator_requested.emit()
	)
	tools_row.add_child(btn_creator)

	v.add_child(DS.make_section_header("RESERVE ROSTER", "Click any specimen to tag in immediately"))

	_reserve_grid = GridContainer.new()
	_reserve_grid.columns = 4
	_reserve_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reserve_grid.add_theme_constant_override("h_separation", 12)
	_reserve_grid.add_theme_constant_override("v_separation", 12)
	v.add_child(_reserve_grid)

	return scroll


# =============================================================================
# PAGE 3: SPECIES ATLAS OVERVIEW
# =============================================================================
func _build_atlas_page() -> Control:
	var scroll := DS.make_faded_scroll(Color(0.068, 0.074, 0.088, 0.0), 18.0)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 18)
	scroll.add_content(v)

	var top_r := HBoxContainer.new()
	top_r.add_theme_constant_override("separation", 14)
	v.add_child(top_r)

	var hdr_col := VBoxContainer.new()
	hdr_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_col.add_theme_constant_override("separation", 4)
	top_r.add_child(hdr_col)

	var h_lbl := Label.new()
	h_lbl.text = "S P E C I E S   A T L A S"
	h_lbl.add_theme_font_override("font", UIKit.font_display_light())
	h_lbl.add_theme_font_size_override("font_size", 22)
	h_lbl.add_theme_color_override("font_color", Color.WHITE)
	hdr_col.add_child(h_lbl)

	_atlas_stats_lbl = UIKit.make_mono_label("DISCOVERED SPECIMENS · 6 PHYSICAL ORDERS", 10, DS.INK_SECONDARY, true)
	hdr_col.add_child(_atlas_stats_lbl)

	var btn_full := DS.make_button("OPEN CONSTELLATION TREE", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "K", 38.0, true)
	btn_full.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn_full.pressed.connect(func():
		close_director()
		open_species_atlas_requested.emit()
	)
	top_r.add_child(btn_full)

	v.add_child(UIKit.make_hairline(true, Color(1.0, 1.0, 1.0, 0.16)))

	_atlas_grid = GridContainer.new()
	_atlas_grid.columns = 4
	_atlas_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_atlas_grid.add_theme_constant_override("h_separation", 12)
	_atlas_grid.add_theme_constant_override("v_separation", 12)
	v.add_child(_atlas_grid)

	return scroll


# =============================================================================
# PAGE 4: SOCIAL / FIRETEAM
# =============================================================================
func _build_social_page() -> Control:
	fireteam_panel = RoomLobbyCls.new()
	fireteam_panel.name = "EmbeddedFireteamPanel"
	fireteam_panel.set_embedded_mode(true)
	fireteam_panel.join_room_requested.connect(func(url: String, code: String, pname: String):
		join_room_requested.emit(url, code, pname)
	)
	fireteam_panel.leave_room_requested.connect(func(): leave_room_requested.emit())
	fireteam_panel.challenge_pvp_requested.connect(func(pid: String, pname: String):
		close_director()
		challenge_pvp_requested.emit(pid, pname)
	)
	fireteam_panel.summon_raid_requested.connect(func(pid: String, pname: String):
		close_director()
		summon_raid_requested.emit(pid, pname)
	)
	fireteam_panel.warp_to_peer_requested.connect(func(pid: String, pname: String):
		close_director()
		warp_to_peer_requested.emit(pid, pname)
	)
	return fireteam_panel


# =============================================================================
# DYNAMIC REBUILDERS
# =============================================================================
func _refresh_header_context() -> void:
	var cid: String = String(_context.get("active_city_id", "nyc_manhattan_lower"))
	var spec: Dictionary = CityRegistryCls.get_city_spec(cid)
	var cname: String = String(spec.get("name", "NEW YORK")).to_upper()
	if _city_title_lbl != null:
		var spaced: String = ""
		for i in range(cname.length()):
			spaced += cname[i] + (" " if i < cname.length() - 1 else "")
		_city_title_lbl.text = spaced
	if _btn_tod != null:
		_btn_tod.text = "[T] %s" % String(_context.get("time_of_day", "noon")).to_upper()
	_refresh_tracked_footer()


func _refresh_tracked_footer() -> void:
	var tw: Dictionary = _context.get("tracked_waypoint", {}) as Dictionary
	var has_wp: bool = not tw.is_empty() and bool(tw.get("active", true)) and not String(tw.get("title", "")).is_empty()
	if _tracked_summary_lbl != null:
		if has_wp:
			_tracked_summary_lbl.text = "TRACKING   ·   %s" % String(tw.get("title", "")).to_upper()
		else:
			_tracked_summary_lbl.text = ""
	if _btn_clear_track != null:
		_btn_clear_track.visible = has_wp


func _rebuild_active_tab() -> void:
	match _active_tab:
		TAB_ACTIVITIES:
			_rebuild_activities_deck()
		TAB_SQUAD:
			_rebuild_squad_page()
		TAB_ATLAS:
			_rebuild_atlas_page()


func _rebuild_activities_deck() -> void:
	var raid: Dictionary = _context.get("raid_activity", {})
	var raid_title: String = String(raid.get("title", "BOILER HYDRANT KAIJU"))
	var raid_active: bool = bool(raid.get("is_active", false))
	if _obj_strip != null:
		_obj_strip.title_text = raid_title
		_obj_strip.queue_redraw()
	if _obj_desc_lbl != null:
		_obj_desc_lbl.text = String(raid.get("subtitle", "Towering 12m city anomaly — coordinate 1-4 Scouts & shatter weakpoints."))
	if _obj_deploy_btn != null:
		_obj_deploy_btn.text = "DISMISS ANOMALY" if raid_active else "DEPLOY ANOMALY  →"

	if _city_activities_list == null:
		return
	for ch in _city_activities_list.get_children():
		_city_activities_list.remove_child(ch)
		ch.queue_free()

	# 1. City Battle Courts (unboxed clean rows)
	var courts: Array = _context.get("battle_courts", [])
	for i in range(mini(3, courts.size())):
		var ct: Dictionary = courts[i] as Dictionary
		var tid: String = String(ct.get("trainer_id", "trainer_maya"))
		var sq_sz: int = int(ct.get("squad_size", 2))
		var cname: String = String(ct.get("name", "CITY SCOUT"))
		var r := UnboxedNavRow.new().configure_row(cname, "%02d" % (i + 1), "%dV%d COURT" % [sq_sz, sq_sz], i == 0)
		r.pressed.connect(func():
			close_director()
			deploy_court_duel_requested.emit(tid, sq_sz)
		)
		_city_activities_list.add_child(r)

	# 2. Active District Quest
	var quests: Array = _context.get("quests", [])
	if not quests.is_empty():
		var q0: Dictionary = quests[0] as Dictionary
		var qid: String = String(q0.get("quest_id", ""))
		var qtitle: String = String(q0.get("title", "FIELD QUEST"))
		var qpos: Vector3 = q0.get("world_pos", Vector3(-6.0, 0.0, 6.0)) as Vector3
		var qr := UnboxedNavRow.new().configure_row(qtitle, "Q", "QUEST", false)
		qr.pressed.connect(func():
			quest_accept_requested.emit(qid)
			track_activity_requested.emit({"id": qid, "title": qtitle, "mode_kind": "quest", "world_pos": qpos})
			close_director()
		)
		_city_activities_list.add_child(qr)

	# 3. Quick Global City Travel shortcut
	var cid: String = String(_context.get("active_city_id", "nyc_manhattan_lower"))
	var next_city: String = "tokyo_shibuya" if cid == "nyc_manhattan_lower" else "nyc_manhattan_lower"
	var next_name: String = "TOKYO — SHIBUYA" if next_city == "tokyo_shibuya" else "NEW YORK CITY"
	var tr := UnboxedNavRow.new().configure_row("TRAVEL · %s" % next_name, "G", "PORTAL", false)
	tr.pressed.connect(func():
		close_director()
		travel_city_requested.emit(next_city)
	)
	_city_activities_list.add_child(tr)


func _rebuild_squad_page() -> void:
	if _squad_cards_row == null or _reserve_grid == null:
		return
	for ch in _squad_cards_row.get_children():
		_squad_cards_row.remove_child(ch)
		ch.queue_free()
	for ch in _reserve_grid.get_children():
		_reserve_grid.remove_child(ch)
		ch.queue_free()

	var bps: Array = _context.get("blueprints", [])
	var active_idx: int = int(_context.get("active_roster_idx", 0))

	for i in range(mini(3, bps.size())):
		var bp: Dictionary = bps[i] as Dictionary
		var is_lead: bool = (i == active_idx)
		var card := DS.DSCard.new().configure_card(Color(0, 0, 0, 0), true, 16, 14)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_i: int = i
		card.card_clicked.connect(func():
			close_director()
			open_studio_requested.emit(cap_i)
		)
		var hdr := HBoxContainer.new()
		hdr.add_theme_constant_override("separation", 12)
		card.body.add_child(hdr)

		var tex := PortraitRendererCls.get_portrait_texture(bp, 96)
		var tr := TextureRect.new()
		tr.custom_minimum_size = Vector2(64.0, 64.0)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture = tex
		hdr.add_child(tr)

		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_theme_constant_override("separation", 3)
		hdr.add_child(tv)
		tv.add_child(UIKit.make_mono_label("SLOT %d%s" % [i + 1, "  ·  LEAD" if is_lead else ""], 9, Color.WHITE if is_lead else DS.INK_MUTED, true))
		tv.add_child(UIKit.make_body_label(String(bp.get("display_name", "Scanmon")), 18, DS.INK_PRIMARY, "medium"))
		tv.add_child(UIKit.make_mono_label(String(bp.get("taxonomy", {}).get("dominant_material", "ceramic")).replace("_", " ").to_upper(), 9, DS.INK_SECONDARY, false))

		var b_insp := DS.make_button("INSPECT 3D STUDIO", DS.DSButton.Kind.PRIMARY if is_lead else DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", 32.0, true)
		b_insp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b_insp.pressed.connect(func():
			close_director()
			open_studio_requested.emit(cap_i)
		)
		card.body.add_child(b_insp)
		_squad_cards_row.add_child(card)

	for r_i in range(3, bps.size()):
		var bp: Dictionary = bps[r_i] as Dictionary
		var rc := DS.DSCard.new().configure_card(Color(0, 0, 0, 0), true, 12, 10)
		rc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_r: int = r_i
		rc.card_clicked.connect(func():
			squad_swap_requested.emit(cap_r)
			_context["active_roster_idx"] = cap_r
			_rebuild_squad_page()
		)
		var rh := HBoxContainer.new()
		rh.add_theme_constant_override("separation", 10)
		rc.body.add_child(rh)
		var rtr := TextureRect.new()
		rtr.custom_minimum_size = Vector2(40.0, 40.0)
		rtr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rtr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rtr.texture = PortraitRendererCls.get_portrait_texture(bp, 64)
		rh.add_child(rtr)
		var rv := VBoxContainer.new()
		rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rh.add_child(rv)
		rv.add_child(UIKit.make_body_label(String(bp.get("display_name", "Scanmon")), 13, DS.INK_PRIMARY, "medium"))
		rv.add_child(UIKit.make_mono_label("CLICK TO EQUIP", 8, DS.INK_MUTED, true))
		_reserve_grid.add_child(rc)


func _rebuild_atlas_page() -> void:
	if _atlas_grid == null:
		return
	for ch in _atlas_grid.get_children():
		_atlas_grid.remove_child(ch)
		ch.queue_free()

	var bps: Array = _context.get("blueprints", [])
	var discovered := UIKit.load_discovered_species()
	var total_cnt: int = bps.size() + discovered.size()
	if _atlas_stats_lbl != null:
		_atlas_stats_lbl.text = "%d REGISTERED SPECIES  ·  6 PHYSICAL ORDERS  ·  %d XP" % [total_cnt, int(_context.get("resonance_xp", 0))]

	var combined: Array = []
	for bp in bps:
		combined.append(bp)
	for dbp in discovered:
		if combined.size() >= 12:
			break
		combined.append(dbp)

	for i in range(combined.size()):
		var bp: Dictionary = combined[i] as Dictionary
		var c := DS.DSCard.new().configure_card(Color(0, 0, 0, 0), true, 12, 10)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_i: int = i
		c.card_clicked.connect(func():
			close_director()
			if cap_i < bps.size():
				open_studio_requested.emit(cap_i)
			else:
				open_species_atlas_requested.emit()
		)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		c.body.add_child(hb)
		var p_img := TextureRect.new()
		p_img.custom_minimum_size = Vector2(44.0, 44.0)
		p_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		p_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		p_img.texture = PortraitRendererCls.get_portrait_texture(bp, 64)
		hb.add_child(p_img)
		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(tv)
		tv.add_child(UIKit.make_body_label(String(bp.get("display_name", "Scanmon")), 13, DS.INK_PRIMARY, "medium"))
		tv.add_child(UIKit.make_mono_label(String(bp.get("taxonomy", {}).get("dominant_material", "ceramic")).replace("_", " ").to_upper(), 9, DS.INK_MUTED, false))
		_atlas_grid.add_child(c)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			var order: Array[String] = [TAB_ACTIVITIES, TAB_SQUAD, TAB_ATLAS, TAB_SOCIAL]
			var idx: int = order.find(_active_tab)
			if k.keycode == KEY_ESCAPE or k.keycode == KEY_TAB:
				close_director()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_Q:
				set_active_tab(order[posmod(idx - 1, order.size())])
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_E:
				set_active_tab(order[posmod(idx + 1, order.size())])
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_M:
				close_director()
				open_world_map_requested.emit()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_C:
				close_director()
				open_scan_studio_requested.emit()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_I:
				close_director()
				open_studio_requested.emit(int(_context.get("active_roster_idx", 0)))
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_K:
				close_director()
				open_species_atlas_requested.emit()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_P:
				close_director()
				open_photo_mode_requested.emit()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_T:
				cycle_time_of_day_requested.emit()
				get_viewport().set_input_as_handled()
