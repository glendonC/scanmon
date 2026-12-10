# ui-system: unified
class_name DirectorOverlay
extends Control
## Navigator (TAB). A light overlay on the live world, built only from `ScanmonDS`.
##
## Nothing is drawn behind it: no scrim, no vignette, no gradient bar. It is four plates.
##   - Header: title, city, the four tabs (Q and E cycle them), Close with its key.
##   - List plate, left: the active tab's rows. Every row is the one list row: key, name, tag.
##   - Command plate, right: every command of the navigator with its key. There are no hidden keys
##     and no command is written twice. On the Fireteam tab the plate and its keys step aside.
##   - Lumi, bottom right, with her one prompt plate.
## The Play HUD is hidden while the navigator is open and returns on close.
## Nothing runs per frame: the overlay rebuilds on open, on a tab change and on resize.

const DS = preload("res://ui/design_system.gd")
const CompanionWidgetCls = preload("res://ui/optical_companion_widget.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const DiscoveredSpeciesCls = preload("res://ui/ui_theme_kit.gd")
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
const TAB_ORDER: Array[String] = [TAB_ACTIVITIES, TAB_SQUAD, TAB_ATLAS, TAB_SOCIAL]
const TAB_TITLES: Dictionary = {
	TAB_ACTIVITIES: "Activities",
	TAB_SQUAD: "Squad",
	TAB_ATLAS: "Species",
	TAB_SOCIAL: "Fireteam",
}
const LUMI_LINES: Dictionary = {
	TAB_ACTIVITIES: {"mood": "listening", "text": "Pick a destination or a city encounter."},
	TAB_SQUAD: {"mood": "proud", "text": "Open a Scanmon in the 3D Studio, or tag in a reserve."},
	TAB_ATLAS: {"mood": "curious", "text": "Your registered species. Open one, or browse the full atlas."},
	TAB_SOCIAL: {"mood": "excited", "text": "Share your party code to bring friends into this city."},
}

const LIST_W: float = 400.0
const LIST_W_FIRETEAM: float = 912.0
const COMMAND_W: float = 280.0
const ICON_PX: float = 28.0
const MAX_ROWS: int = 9
const HUD_HIDE_REASON: StringName = &"nav"


# =============================================================================
# The one row of the navigator: key, optional portrait, name, tag
# =============================================================================
class NavRow extends DS.DSListRow:
	var hotkey: String = ""
	var action: Callable = Callable()
	var _keycap: DS.DSKeycap = null
	var _icon: TextureRect = null
	var _title: Label = null
	var _tag: Label = null

	func _init() -> void:
		configure_row()
		_keycap = DS.make_keycap("1")
		hbox.add_child(_keycap)
		_icon = TextureRect.new()
		_icon.custom_minimum_size = Vector2(ICON_PX, ICON_PX)
		_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon.visible = false
		hbox.add_child(_icon)
		_title = DS.make_label("", DS.Type.LABEL, DS.INK)
		_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_title.clip_text = true
		_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		hbox.add_child(_title)
		_tag = DS.make_label("", DS.Type.CAPTION, DS.INK_3)
		_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hbox.add_child(_tag)
		pressed.connect(trigger)

	func set_row(p_key: String, p_title: String, p_tag: String, p_action: Callable, p_icon: Texture2D = null) -> NavRow:
		hotkey = p_key.to_upper()
		action = p_action
		# A row without a key keeps the key slot, so every name starts on the same line.
		_keycap.configure(hotkey if not hotkey.is_empty() else "0")
		_keycap.modulate.a = 0.0 if hotkey.is_empty() else 1.0
		_title.text = p_title
		_tag.text = p_tag
		_icon.texture = p_icon
		_icon.visible = p_icon != null
		return self

	func set_tag(p_tag: String) -> void:
		_tag.text = p_tag

	func get_title() -> String:
		return _title.text

	func get_tag() -> String:
		return _tag.text

	func is_title_clipped() -> bool:
		return _title.size.x + 0.5 < _title.get_minimum_size().x or DS.text_size(_title.text, DS.Type.LABEL).x > _title.size.x + 0.5

	func trigger() -> void:
		if action.is_valid():
			action.call()


# =============================================================================
# State
# =============================================================================
var _active_tab: String = TAB_ACTIVITIES
var _active_category: String = "all"
var _context: Dictionary = {}

var _header: PanelContainer = null
var _city_chip: DS.DSStatChip = null
var _tab_bar: DS.DSTabBar = null
var _close_btn: DS.DSButton = null
var _list_plate: PanelContainer = null
var _list_title: Label = null
var _list_note: Label = null
var _list_rule: Control = null
var _rows_scroll: DS.FadedScroll = null
var _rows_col: VBoxContainer = null
var _list_keys: HBoxContainer = null
var _command_plate: PanelContainer = null
var _command_rows: Array[NavRow] = []
var _time_row: NavRow = null
var _rows: Array[NavRow] = []
var _sel_idx: int = -1
var _enter_tween: Tween = null
var _rest_list: Rect2 = Rect2()
var _rest_commands: Rect2 = Rect2()

var _lumi_hero: CompanionWidgetCls = null
var _lumi_form_id: String = "halftone_bust"
var _lumi_thinking_preview: bool = false
var fireteam_panel: RoomLobbyCls = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	resized.connect(_layout)
	set_active_tab(TAB_ACTIVITIES)


# =============================================================================
# Public API
# =============================================================================
func is_open() -> bool:
	return visible


func open_director(context_data: Dictionary, initial_tab: String = TAB_ACTIVITIES) -> void:
	_context = context_data.duplicate(true)
	_lumi_thinking_preview = false
	visible = true
	_set_play_hud_hidden(true)
	_refresh_header_context()
	set_active_tab(initial_tab if not initial_tab.is_empty() else TAB_ACTIVITIES)
	_play_entrance()


func close_director() -> void:
	_kill_enter_tween()
	visible = false
	_set_play_hud_hidden(false)
	close_requested.emit()


func set_active_tab(tab_id: String) -> void:
	var norm := tab_id.strip_edges().to_lower()
	if not TAB_ORDER.has(norm):
		norm = TAB_ACTIVITIES
	_active_tab = norm
	if _tab_bar != null:
		_tab_bar.set_active_tab(norm)
	_rebuild_active_tab()
	_sync_lumi_commentary()
	# A tab change while the plates still slide in ends the slide: the new layout owns the positions.
	_kill_enter_tween()
	_layout()


func get_active_tab() -> String:
	return _active_tab


func set_activity_category(cat_id: String) -> void:
	_active_category = cat_id.strip_edges().to_lower()
	_rebuild_active_tab()


func get_fireteam_panel() -> RoomLobbyCls:
	return fireteam_panel


func set_companion_form(form_id: String) -> void:
	var norm := form_id.strip_edges().to_lower()
	if not CompanionWidgetCls.FORM_LABELS.has(norm):
		norm = "halftone_bust"
	_lumi_form_id = norm
	if _lumi_hero != null:
		_lumi_hero.set_form(norm)


func get_companion_widget() -> CompanionWidgetCls:
	return _lumi_hero


func get_command_rows() -> Array[NavRow]:
	return _command_rows.duplicate()


func get_list_rows() -> Array[NavRow]:
	return _rows.duplicate()


func get_plate_rects() -> Dictionary:
	## Every plate the navigator shows, in viewport pixels, at rest (not mid entrance). The rest of
	## the screen is the world.
	var out: Dictionary = {}
	if not visible:
		return out
	out["header"] = _header.get_global_rect()
	var list_rest: Rect2 = _rest_list.grow(-float(DS.SPACE_LG)) if _active_tab == TAB_SOCIAL else _rest_list
	out["list"] = Rect2(global_position + list_rest.position, list_rest.size)
	if _command_plate.visible:
		out["commands"] = Rect2(global_position + _rest_commands.position, _rest_commands.size)
	out["lumi"] = _lumi_hero.get_lumi_rect()
	if _lumi_hero.has_prompt():
		out["prompt"] = _lumi_hero.get_prompt_rect()
	return out


func get_hotkeys() -> Dictionary:
	## Key label to the thing it does, for every key the navigator answers to.
	var out: Dictionary = {"TAB": "Close", "ESC": "Close", "Q": "Previous tab", "E": "Next tab", "UP": "Select", "DOWN": "Select", "ENTER": "Open"}
	if _command_plate.visible:
		for row in _command_rows:
			out[row.hotkey] = row.get_title()
	for row in _rows:
		if not row.hotkey.is_empty():
			out[row.hotkey] = row.get_title()
	return out


func _refresh_shell_button_styles() -> void:
	## Kept for an older capture script. The form picker is gone, so there is nothing to restyle.
	pass


# =============================================================================
# Play HUD visibility
# =============================================================================
func _set_play_hud_hidden(hidden: bool) -> void:
	var n: Node = get_parent()
	while n != null:
		if n.has_method("set_play_hud_visible"):
			n.call("set_play_hud_visible", not hidden, HUD_HIDE_REASON)
			return
		n = n.get_parent()


# =============================================================================
# Build
# =============================================================================
func _build_ui() -> void:
	# Header plate: title, city, tabs, close.
	_header = DS.make_plate(DS.PLATE, DS.SPACE_LG, DS.SPACE_SM)
	_header.name = "NavHeader"
	add_child(_header)
	var head_row := DS.make_row(DS.SPACE_LG)
	_header.add_child(head_row)
	var title := DS.make_label("Navigator", DS.Type.HEADING, DS.INK)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head_row.add_child(title)
	_city_chip = DS.make_stat_chip("City", "New York")
	_city_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head_row.add_child(_city_chip)
	var tabs: Array[Dictionary] = []
	for tab_id in TAB_ORDER:
		tabs.append({"id": tab_id, "label": String(TAB_TITLES[tab_id])})
	_tab_bar = DS.DSTabBar.new().configure_tabs(tabs, TAB_ACTIVITIES)
	_tab_bar.name = "NavTabs"
	_tab_bar.set_cycle_keys("Q", "E")
	_tab_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_bar.tab_selected.connect(set_active_tab)
	head_row.add_child(_tab_bar)
	_close_btn = DS.make_button("Close", DS.DSButton.Kind.GHOST, DS.SIGNAL, "TAB", DS.BTN_H_SM)
	_close_btn.name = "NavCloseButton"
	_close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_close_btn.pressed.connect(close_director)
	head_row.add_child(_close_btn)

	# List plate: the active tab.
	_list_plate = DS.make_panel(DS.SPACE_LG)
	_list_plate.name = "NavListPlate"
	_list_plate.clip_contents = true
	add_child(_list_plate)
	var list_col := DS.make_col(DS.SPACE_SM)
	_list_plate.add_child(list_col)
	_list_title = DS.make_label("", DS.Type.CAPTION, DS.INK_2)
	list_col.add_child(_list_title)
	_list_note = DS.make_label("", DS.Type.CAPTION, DS.INK_3)
	_list_note.clip_text = true
	_list_note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	list_col.add_child(_list_note)
	_list_rule = DS.make_hairline(true)
	list_col.add_child(_list_rule)
	_rows_scroll = DS.make_faded_scroll()
	_rows_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_col.add_child(_rows_scroll)
	_rows_col = DS.make_col(0)
	_rows_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_scroll.add_content(_rows_col)
	_list_keys = DS.make_row(DS.SPACE_SM)
	_list_keys.name = "NavListKeys"
	for hint in [["UP", ""], ["DOWN", "Select"], ["ENTER", "Open"]]:
		_list_keys.add_child(DS.make_keycap(String(hint[0])))
		if not String(hint[1]).is_empty():
			var verb := DS.make_label(String(hint[1]), DS.Type.LABEL, DS.INK_2)
			verb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_list_keys.add_child(verb)
	list_col.add_child(_list_keys)
	fireteam_panel = _build_fireteam_panel()
	fireteam_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fireteam_panel.visible = false
	list_col.add_child(fireteam_panel)

	# Command plate: every command, each with its key, each written once.
	_command_plate = DS.make_panel(DS.SPACE_LG)
	_command_plate.name = "NavCommandPlate"
	add_child(_command_plate)
	var cmd_col := DS.make_col(0)
	_command_plate.add_child(cmd_col)
	var cmd_title := DS.make_label("Commands", DS.Type.CAPTION, DS.INK_2)
	cmd_col.add_child(cmd_title)
	var cmd_gap := Control.new()
	cmd_gap.custom_minimum_size = Vector2(0.0, DS.SPACE_SM)
	cmd_col.add_child(cmd_gap)
	cmd_col.add_child(DS.make_hairline(true))
	var commands: Array = [
		["M", "World Atlas", "Map", _cmd_world_map],
		["C", "Optical Scanner", "Scan", _cmd_scanner],
		["I", "3D Studio", "Inspect", _cmd_studio],
		["K", "Species Atlas", "Tree", _cmd_species_atlas],
		["R", "Fireteam", "Co-op", _cmd_fireteam],
		["L", "Trainer Look", "Style", _cmd_trainer_look],
		["P", "Photo Mode", "Camera", _cmd_photo],
		["T", "Time of Day", "Noon", _cmd_time_of_day],
	]
	for spec in commands:
		var row := NavRow.new().set_row(String(spec[0]), String(spec[1]), String(spec[2]), spec[3] as Callable)
		row.name = "Command_%s" % String(spec[0])
		cmd_col.add_child(row)
		_command_rows.append(row)
		if String(spec[0]) == "T":
			_time_row = row

	# Lumi: the same widget the Play HUD mounts, with her one prompt plate.
	_lumi_hero = CompanionWidgetCls.new()
	_lumi_hero.name = "NavLumi"
	_lumi_hero.interactive = false
	_lumi_hero.set_form(_lumi_form_id)
	add_child(_lumi_hero)


func _build_fireteam_panel() -> RoomLobbyCls:
	var panel := RoomLobbyCls.new()
	panel.name = "EmbeddedFireteamPanel"
	panel.set_embedded_mode(true)
	panel.join_room_requested.connect(func(url: String, code: String, pname: String):
		join_room_requested.emit(url, code, pname)
	)
	panel.leave_room_requested.connect(func(): leave_room_requested.emit())
	panel.challenge_pvp_requested.connect(func(pid: String, pname: String):
		close_director()
		challenge_pvp_requested.emit(pid, pname)
	)
	panel.summon_raid_requested.connect(func(pid: String, pname: String):
		close_director()
		summon_raid_requested.emit(pid, pname)
	)
	panel.warp_to_peer_requested.connect(func(pid: String, pname: String):
		close_director()
		warp_to_peer_requested.emit(pid, pname)
	)
	return panel


# =============================================================================
# Commands
# =============================================================================
func _cmd_world_map() -> void:
	close_director()
	open_world_map_requested.emit()


func _cmd_scanner() -> void:
	close_director()
	open_scan_studio_requested.emit()


func _cmd_studio() -> void:
	close_director()
	open_studio_requested.emit(int(_context.get("active_roster_idx", 0)))


func _cmd_species_atlas() -> void:
	close_director()
	open_species_atlas_requested.emit()


func _cmd_fireteam() -> void:
	set_active_tab(TAB_SOCIAL)


func _cmd_trainer_look() -> void:
	close_director()
	open_trainer_creator_requested.emit()


func _cmd_photo() -> void:
	close_director()
	open_photo_mode_requested.emit()


func _cmd_time_of_day() -> void:
	cycle_time_of_day_requested.emit()


# =============================================================================
# Layout: four plates, the world everywhere else
# =============================================================================
func _layout() -> void:
	if _header == null:
		return
	var vp: Vector2 = size
	if vp.x < 100.0 or vp.y < 100.0:
		vp = Vector2(1280.0, 800.0)
	var mx: float = DS.compute_safe_margin_x(vp.x)
	var my: float = float(DS.MARGIN)
	var gap: float = float(DS.SPACE_LG)

	var head_h: float = maxf(_header.get_combined_minimum_size().y, float(DS.HEADER_H))
	_place(_header, Rect2(mx, my, vp.x - mx * 2.0, head_h))
	var top: float = my + head_h + gap

	# Commands, right. Lumi and her prompt keep the bottom-right zone below them.
	var lumi_px: float = float(DS.LUMI_SIZE)
	var cmd_h: float = _command_plate.get_combined_minimum_size().y
	# The Fireteam lobby needs the width, so the command plate steps aside on that tab and its keys
	# rest with it: no key works that is not on screen.
	var is_fireteam: bool = _active_tab == TAB_SOCIAL
	_command_plate.visible = not is_fireteam
	_place(_command_plate, Rect2(vp.x - mx - COMMAND_W, top, COMMAND_W, cmd_h))
	_place(_lumi_hero, Rect2(vp.x - mx - lumi_px, vp.y - my - lumi_px, lumi_px, lumi_px))

	# List, left. It is as tall as its rows, never taller than the screen allows.
	var free_w: float = vp.x - mx * 2.0 - (0.0 if is_fireteam else COMMAND_W + float(DS.SPACE_XL))
	var list_w: float = minf(LIST_W_FIRETEAM if is_fireteam else LIST_W, free_w)
	var max_h: float = vp.y - my - top
	var chrome_h: float = _list_plate.get_combined_minimum_size().y - _rows_scroll.get_combined_minimum_size().y
	var rows_h: float = float(_rows.size()) * float(DS.ROW_H)
	if is_fireteam:
		# The wide lobby plate reaches under Lumi's prompt, so it stops above her zone.
		_rows_scroll.custom_minimum_size = Vector2.ZERO
		# The unframed plate grows by its own padding, so the lobby panel sits on the screen margin.
		_place(_list_plate, Rect2(mx, top, list_w, max_h - DS.PROMPT_MAX.y - gap).grow(float(DS.SPACE_LG)))
	else:
		_rows_scroll.custom_minimum_size = Vector2(0.0, minf(rows_h, maxf(float(DS.ROW_H), max_h - chrome_h)))
		_place(_list_plate, Rect2(mx, top, list_w, minf(max_h, chrome_h + _rows_scroll.custom_minimum_size.y)))


func _place(ctrl: Control, r: Rect2) -> void:
	ctrl.position = r.position.round()
	ctrl.size = r.size.round()
	if ctrl == _list_plate:
		_rest_list = Rect2(ctrl.position, ctrl.size)
	elif ctrl == _command_plate:
		_rest_commands = Rect2(ctrl.position, ctrl.size)


func _play_entrance() -> void:
	_kill_enter_tween()
	modulate.a = 1.0
	_layout()
	if not is_inside_tree():
		return
	modulate.a = 0.0
	var list_at: Vector2 = _rest_list.position
	var cmd_at: Vector2 = _rest_commands.position
	_list_plate.position = list_at + Vector2(-float(DS.GRID), 0.0)
	_command_plate.position = cmd_at + Vector2(float(DS.GRID), 0.0)
	_enter_tween = create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_enter_tween.tween_property(self, "modulate:a", 1.0, DS.T_BASE)
	_enter_tween.tween_property(_list_plate, "position", list_at, DS.T_BASE)
	_enter_tween.tween_property(_command_plate, "position", cmd_at, DS.T_BASE)


func _kill_enter_tween() -> void:
	if _enter_tween != null and _enter_tween.is_valid():
		_enter_tween.kill()
	_enter_tween = null
	modulate.a = 1.0


# =============================================================================
# Content
# =============================================================================
static func _clean(text: String) -> String:
	## Player-facing copy never carries a long dash, whatever the data holds.
	var dash: String = String.chr(0x2014)
	return text.replace(" " + dash + " ", ", ").replace(dash, ", ").strip_edges()


static func _title_case(text: String) -> String:
	return _clean(text).to_lower().capitalize()


func _refresh_header_context() -> void:
	var cid: String = String(_context.get("active_city_id", "nyc_manhattan_lower"))
	var spec: Dictionary = CityRegistryCls.get_city_spec(cid)
	if _city_chip != null:
		_city_chip.configure("City", _clean(String(spec.get("name", "New York"))))
	if _time_row != null:
		_time_row.set_tag(_clean(String(_context.get("time_of_day", "noon"))))


func _sync_lumi_commentary() -> void:
	if _lumi_hero == null:
		return
	var line: Dictionary = LUMI_LINES.get(_active_tab, LUMI_LINES[TAB_ACTIVITIES])
	if _lumi_thinking_preview:
		line = {"mood": "thinking", "text": "Scanning local resonance."}
	_lumi_hero.set_mood(String(line["mood"]))
	_lumi_hero.set_prompt({"text": String(line["text"]), "speaker": "LUMI"})


func _rebuild_active_tab() -> void:
	if _rows_col == null:
		return
	for row in _rows:
		_rows_col.remove_child(row)
		row.queue_free()
	_rows.clear()
	_sel_idx = -1
	var is_fireteam: bool = _active_tab == TAB_SOCIAL
	_rows_scroll.visible = not is_fireteam
	_list_keys.visible = not is_fireteam
	fireteam_panel.visible = is_fireteam
	# The lobby brings its own panel, so on that tab this plate draws no frame, title or rule:
	# one frame, never a frame in a frame.
	_list_plate.self_modulate.a = 0.0 if is_fireteam else 1.0
	_list_title.visible = not is_fireteam
	_list_rule.visible = not is_fireteam
	_list_title.text = String(TAB_TITLES[_active_tab])
	_list_note.text = ""
	match _active_tab:
		TAB_SQUAD:
			_fill_squad_rows()
		TAB_ATLAS:
			_fill_atlas_rows()
		TAB_SOCIAL:
			pass
		_:
			_fill_activity_rows()
	_list_note.visible = not _list_note.text.is_empty()
	if not _rows.is_empty():
		_select_row(0)


func _add_row(title: String, tag: String, action: Callable, icon: Texture2D = null, key: String = "") -> NavRow:
	## Rows are numbered 1 to 9 in order unless they bring their own key. A row past 9 has no key
	## and is reached with Up, Down and Enter, which the list plate spells out under the rows.
	var numbered: int = 0
	for r in _rows:
		if r.hotkey.is_valid_int():
			numbered += 1
	var use_key: String = key
	if use_key.is_empty() and numbered < MAX_ROWS:
		use_key = str(numbered + 1)
	var row := NavRow.new().set_row(use_key, _clean(title), _clean(tag), action, icon)
	_rows_col.add_child(row)
	_rows.append(row)
	return row


func _fill_activity_rows() -> void:
	_list_note.text = "Encounters and destinations in this city"
	var raid: Dictionary = _context.get("raid_activity", {})
	var raid_title: String = _title_case(String(raid.get("title", "Kaiju Anomaly")))
	var raid_live: bool = bool(raid.get("is_active", false))
	_add_row(raid_title, "Raid · dismiss" if raid_live else "Raid · deploy", _act_deploy_raid)
	_add_row("Track %s" % raid_title, "Waypoint", _act_track_raid)

	var courts: Array = _context.get("battle_courts", [])
	for i in range(mini(3, courts.size())):
		var court: Dictionary = courts[i] as Dictionary
		var squad_size: int = int(court.get("squad_size", 2))
		_add_row(
			_title_case(String(court.get("name", "City Scout"))),
			"%dv%d court" % [squad_size, squad_size],
			_act_court_duel.bind(String(court.get("trainer_id", "trainer_maya")), squad_size)
		)

	var quests: Array = _context.get("quests", [])
	if not quests.is_empty():
		var quest: Dictionary = quests[0] as Dictionary
		var quest_title: String = _clean(String(quest.get("title", "Field Quest")))
		_add_row(
			quest_title, "Quest",
			_act_quest.bind(String(quest.get("quest_id", "")), quest_title, quest.get("world_pos", Vector3(-6.0, 0.0, 6.0)) as Vector3)
		)

	var cid: String = String(_context.get("active_city_id", "nyc_manhattan_lower"))
	var next_city: String = "tokyo_shibuya" if cid == "nyc_manhattan_lower" else "nyc_manhattan_lower"
	var next_name: String = _title_case(String(CityRegistryCls.get_city_spec(next_city).get("name", next_city)))
	_add_row("Travel to %s" % next_name, "Portal", _act_travel.bind(next_city))

	var tracked: Dictionary = _context.get("tracked_waypoint", {}) as Dictionary
	var tracked_title: String = _clean(String(tracked.get("title", "")))
	if not tracked.is_empty() and bool(tracked.get("active", true)) and not tracked_title.is_empty():
		_add_row("Clear waypoint", "Tracking", _act_clear_tracking, null, "X")
		_list_note.text = "Tracking %s" % tracked_title


func _fill_squad_rows() -> void:
	_list_note.text = "Open in the 3D Studio, or tag in a reserve"
	var bps: Array = _context.get("blueprints", [])
	var active_idx: int = int(_context.get("active_roster_idx", 0))
	for i in range(bps.size()):
		var bp: Dictionary = bps[i] as Dictionary
		var slot: String = "Lead" if i == active_idx else ("Slot %d" % (i + 1) if i < 3 else "Reserve · tag in")
		var action: Callable = _act_open_studio.bind(i) if i < 3 else _act_tag_in.bind(i)
		_add_row(String(bp.get("display_name", "Scanmon")), slot, action, PortraitRendererCls.get_portrait_texture(bp, 64))


func _fill_atlas_rows() -> void:
	var bps: Array = _context.get("blueprints", [])
	var discovered: Array = DiscoveredSpeciesCls.load_discovered_species()
	_list_note.text = "%d species · 6 orders · %d XP" % [bps.size() + discovered.size(), int(_context.get("resonance_xp", 0))]
	var combined: Array = bps.duplicate()
	for found in discovered:
		if combined.size() >= 12:
			break
		combined.append(found)
	for i in range(combined.size()):
		var bp: Dictionary = combined[i] as Dictionary
		var material: String = String((bp.get("taxonomy", {}) as Dictionary).get("dominant_material", "ceramic")).replace("_", " ")
		var action: Callable = _act_open_studio.bind(i) if i < bps.size() else _cmd_species_atlas
		_add_row(String(bp.get("display_name", "Scanmon")), material, action, PortraitRendererCls.get_portrait_texture(bp, 64))


# --- Row actions ---
func _act_deploy_raid() -> void:
	close_director()
	deploy_kaiju_raid_requested.emit()


func _act_track_raid() -> void:
	var raid: Dictionary = _context.get("raid_activity", {})
	track_activity_requested.emit({
		"id": "kaiju_raid",
		"title": String(raid.get("title", "KAIJU ANOMALY")),
		"mode_kind": "raid",
		"world_pos": raid.get("world_pos", Vector3(0.0, 0.0, -4.0)),
	})
	close_director()


func _act_court_duel(trainer_id: String, squad_size: int) -> void:
	close_director()
	deploy_court_duel_requested.emit(trainer_id, squad_size)


func _act_quest(quest_id: String, quest_title: String, world_pos: Vector3) -> void:
	quest_accept_requested.emit(quest_id)
	track_activity_requested.emit({"id": quest_id, "title": quest_title, "mode_kind": "quest", "world_pos": world_pos})
	close_director()


func _act_travel(city_id: String) -> void:
	close_director()
	travel_city_requested.emit(city_id)


func _act_clear_tracking() -> void:
	clear_tracking_requested.emit()
	_context["tracked_waypoint"] = {}
	_rebuild_active_tab()
	_layout()


func _act_open_studio(roster_idx: int) -> void:
	close_director()
	open_studio_requested.emit(roster_idx)


func _act_tag_in(roster_idx: int) -> void:
	squad_swap_requested.emit(roster_idx)
	_context["active_roster_idx"] = roster_idx
	_rebuild_active_tab()
	_layout()


# =============================================================================
# Input: every key here is written on the overlay
# =============================================================================
func _select_row(idx: int) -> void:
	if _rows.is_empty():
		_sel_idx = -1
		return
	_sel_idx = posmod(idx, _rows.size())
	for i in range(_rows.size()):
		_rows[i].set_selected(i == _sel_idx)
	if _rows_scroll != null and is_inside_tree():
		_rows_scroll.scroll.ensure_control_visible(_rows[_sel_idx])


func _gui_input(event: InputEvent) -> void:
	# A click on the world, outside every plate, closes the navigator.
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close_director()
			accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if handle_key(k.keycode):
		get_viewport().set_input_as_handled()


func handle_key(keycode: Key) -> bool:
	## Runs the action bound to a key. Returns false when the navigator does not use that key.
	var tab_idx: int = TAB_ORDER.find(_active_tab)
	match keycode:
		KEY_ESCAPE, KEY_TAB:
			close_director()
		KEY_Q:
			set_active_tab(TAB_ORDER[posmod(tab_idx - 1, TAB_ORDER.size())])
		KEY_E:
			set_active_tab(TAB_ORDER[posmod(tab_idx + 1, TAB_ORDER.size())])
		KEY_UP:
			_select_row(_sel_idx - 1)
		KEY_DOWN:
			_select_row(_sel_idx + 1)
		KEY_ENTER, KEY_KP_ENTER:
			if _sel_idx < 0 or _sel_idx >= _rows.size():
				return false
			_rows[_sel_idx].trigger()
		_:
			var label: String = OS.get_keycode_string(keycode).to_upper()
			if _command_plate.visible:
				for row in _command_rows:
					if row.hotkey == label:
						row.trigger()
						return true
			for row in _rows:
				if row.hotkey == label:
					row.trigger()
					return true
			return false
	return true
