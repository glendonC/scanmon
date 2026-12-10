# ui-system: unified
class_name NPCDialogueOverlay
extends Control
## NPC dialogue plate (CONTRACTS C6: open_for_npc).
##
## The focus camera makes the 3D speaker the portrait: sharp, centered, above this plate. So the
## plate repeats no face, dims nothing and draws nothing on the world behind it.
##  - One docked panel, bottom center: speaker name and role, dialogue text, one status footer.
##  - Four option rows built from one component (keycap, verb, state tag). A finished option keeps
##    the same shape and gains a check, so state never changes the color language of a row.
##  - Keys 1 to 4, Up, Down, Enter, Esc. Click outside the plate closes it.
##  - Draws only from ScanmonDS. No per-frame work: the toast and the entrance run on tweens.

const DS = preload("res://ui/design_system.gd")
const PersonaCatalog = preload("res://world/npc_persona_catalog.gd")

signal duel_requested(trainer_id: String, squad_size: int)
signal quest_action_requested(trainer_id: String, quest_id: String, action: String)
signal recruit_raid_ally_requested(trainer_id: String)
signal dialogue_closed(trainer_id: String)

const PLATE_W: float = 720.0
const PLATE_H: float = 224.0
const CHOICES_W: float = 256.0
const TOAST_HOLD_S: float = 3.2
const FOOTER_MAX_LINES: int = 2
const CHOICE_IDS: Array[String] = ["duel", "quest", "recruit", "rumor"]


# =============================================================================
# Option row: the one selectable row of the dialogue
# =============================================================================
class GlyphMark extends Control:
	## A fixed slot at the end of a row, so state tags line up whether or not the mark shows.
	var kind: String = "check"
	var shown: bool = false

	func _init() -> void:
		custom_minimum_size = Vector2(DS.SPACE_LG, DS.SPACE_LG)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_shown(val: bool) -> void:
		if shown != val:
			shown = val
			queue_redraw()

	func _draw() -> void:
		if shown:
			DS.draw_glyph(self, kind, Rect2(Vector2.ZERO, size), DS.INK_2)


class ChoiceRow extends DS.DSListRow:
	signal triggered(choice_id: String)

	var choice_id: String = ""
	var is_done: bool = false
	var _keycap: DS.DSKeycap = null
	var _title: Label = null
	var _tag: Label = null
	var _check: GlyphMark = null

	func _init() -> void:
		configure_row()
		_keycap = DS.make_keycap("1")
		hbox.add_child(_keycap)
		_title = DS.make_label("", DS.Type.LABEL, DS.INK)
		_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_title.clip_text = true
		_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		hbox.add_child(_title)
		_tag = DS.make_label("", DS.Type.CAPTION, DS.INK_3)
		_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hbox.add_child(_tag)
		_check = GlyphMark.new()
		hbox.add_child(_check)
		pressed.connect(_emit_triggered)

	func set_choice(p_id: String, p_key: String, p_title: String, p_tag: String, p_done: bool = false) -> void:
		choice_id = p_id
		is_done = p_done
		_keycap.configure(p_key)
		_title.text = p_title
		_title.add_theme_color_override("font_color", DS.INK_2 if p_done else DS.INK)
		_tag.text = p_tag
		_check.set_shown(p_done)

	func get_title() -> String:
		return _title.text

	func get_tag() -> String:
		return _tag.text

	func set_keyboard_focused(val: bool) -> void:
		set_selected(val)

	func _emit_triggered() -> void:
		triggered.emit(choice_id)


# =============================================================================
# State
# =============================================================================
var _ui_built: bool = false
var _is_open: bool = false
var _current_npc_id: String = ""
var _current_npc_info: Dictionary = {}
var _current_profile: Dictionary = {}
var _current_quest_info: Dictionary = {}
var _is_recruited: bool = false
var _raid_active: bool = false
var _squad_size: int = 2
var _rumor_cursor: int = 0
var _focused_choice_idx: int = 0
var _toast_text: String = ""
var _toast_tone: int = DS.Tone.NEUTRAL
var _toast_tween: Tween = null
var _enter_tween: Tween = null
var _plate_rect: Rect2 = Rect2()

var _catcher: Control = null
var _panel: PanelContainer = null
var _status_chip: DS.DSStatChip = null
var _speaker_name_lbl: Label = null
var _speaker_role_lbl: Label = null
var _close_btn: DS.DSButton = null
var _dialogue_scroll: DS.FadedScroll = null
var _dialogue_lbl: Label = null
var _footer_pip: ColorRect = null
var _footer_lbl: Label = null
var _choice_buttons: Array = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_ui_built()
	visible = _is_open
	_layout_stage()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _ui_built:
		_layout_stage()


func _input(event: InputEvent) -> void:
	if not _is_open or not visible:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		var handled: bool = true
		match ke.keycode:
			KEY_ESCAPE:
				close_dialogue()
			KEY_1:
				_handle_choice_triggered("duel")
			KEY_2:
				_handle_choice_triggered("quest")
			KEY_3:
				_handle_choice_triggered("recruit")
			KEY_4:
				_handle_choice_triggered("rumor")
			KEY_UP:
				_move_keyboard_focus(-1)
			KEY_DOWN:
				_move_keyboard_focus(1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if _focused_choice_idx >= 0 and _focused_choice_idx < _choice_buttons.size():
					var row := _choice_buttons[_focused_choice_idx] as ChoiceRow
					_handle_choice_triggered(row.choice_id)
			_:
				handled = false
		if handled and is_inside_tree():
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


# =============================================================================
# Public API
# =============================================================================
func open_for_npc(
	npc_info: Dictionary,
	quest_info: Dictionary = {},
	is_recruited: bool = false,
	raid_active: bool = false
) -> void:
	_ensure_ui_built()

	var raw_id: String = String(npc_info.get("trainer_id", npc_info.get("id", "trainer_maya"))).strip_edges().to_lower()
	if raw_id.is_empty():
		raw_id = "trainer_maya"

	_current_npc_id = raw_id
	_current_npc_info = npc_info.duplicate(true)
	_current_profile = _resolve_npc_profile(raw_id, npc_info)
	_current_quest_info = quest_info.duplicate(true)
	_is_recruited = is_recruited
	_raid_active = raid_active
	_rumor_cursor = 0
	_clear_toast()

	var defeated: bool = bool(npc_info.get("defeated", false))
	var req_squad: int = int(npc_info.get("squad_size", 3 if defeated else 2))
	_squad_size = clampi(req_squad, 2, 3)

	var npc_name: String = String(npc_info.get("trainer_name", npc_info.get("name", _current_profile["name"])))
	_speaker_name_lbl.text = npc_name
	_speaker_role_lbl.text = _clean_copy(String(_current_profile["role"]))

	_refresh_status_chips()
	set_dialogue_text(_pick_opening_dialogue_line(defeated))
	_refresh_choice_ribbons()
	_refresh_footer_strip()
	_set_keyboard_focus(0)

	_is_open = true
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_layout_stage()
	_play_entrance()


func close_dialogue() -> void:
	var was_open: bool = _is_open
	var prev_id: String = _current_npc_id
	_is_open = false
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_kill_tween(_enter_tween)
	_kill_tween(_toast_tween)
	if was_open:
		dialogue_closed.emit(prev_id)


func is_open() -> bool:
	return _is_open


func get_current_npc_id() -> String:
	return _current_npc_id


func get_plate_rect() -> Rect2:
	## Screen rect the dialogue plate rests on, in viewport pixels (its resting place, not the
	## entrance slide). The focus camera keeps the speaker's head and chest above this rect.
	_ensure_ui_built()
	_layout_stage()
	return Rect2(position + _plate_rect.position, _plate_rect.size)


func get_choice_buttons() -> Array:
	_ensure_ui_built()
	return _choice_buttons.duplicate()


func get_dialogue_text() -> String:
	return _dialogue_lbl.text if _dialogue_lbl != null else ""


func get_footer_text() -> String:
	return _footer_lbl.text if _footer_lbl != null else ""


func trigger_choice_for_test(choice_id: String) -> bool:
	_ensure_ui_built()
	var key: String = choice_id.strip_edges().to_lower()
	match key:
		"1", "duel", "squad_duel":
			_handle_choice_triggered("duel")
			return true
		"2", "quest", "field_scan_quest":
			_handle_choice_triggered("quest")
			return true
		"3", "recruit", "recruit_for_raid":
			_handle_choice_triggered("recruit")
			return true
		"4", "rumor", "city_rumor":
			_handle_choice_triggered("rumor")
			return true
		"close", "esc", "escape":
			close_dialogue()
			return true
		_:
			return false


func set_dialogue_text(line: String) -> void:
	_ensure_ui_built()
	if _dialogue_lbl != null:
		_dialogue_lbl.text = _clean_copy(line)
	if _dialogue_scroll != null:
		_dialogue_scroll.scroll_vertical = 0


# =============================================================================
# Construction and layout
# =============================================================================
func _ensure_ui_built() -> void:
	if _ui_built:
		return
	_ui_built = true
	DS.ensure_fonts()

	# Nothing is drawn behind the plate: this only turns a click on the world into "close".
	_catcher = Control.new()
	_catcher.name = "DialogueClickCatcher"
	_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_catcher.gui_input.connect(_on_catcher_input)
	add_child(_catcher)

	_panel = DS.make_panel()
	_panel.name = "DialoguePlate"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	var cols := DS.make_row(DS.SPACE_LG)
	_panel.add_child(cols)

	# --- Left: who is speaking, what they say, one status line ---
	var left := DS.make_col(DS.SPACE_SM)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left)

	var head := DS.make_col(DS.SPACE_XS)
	left.add_child(head)

	var name_row := DS.make_row(DS.SPACE_SM)
	head.add_child(name_row)

	_speaker_name_lbl = DS.make_label("", DS.Type.HEADING, DS.INK)
	_speaker_name_lbl.name = "SpeakerNameLabel"
	_speaker_name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_row.add_child(_speaker_name_lbl)

	_status_chip = DS.make_stat_chip("Ally")
	_status_chip.name = "StatusChip"
	_status_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_chip.visible = false
	name_row.add_child(_status_chip)

	var name_gap := Control.new()
	name_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(name_gap)

	_close_btn = DS.make_button("Close", DS.DSButton.Kind.GHOST, DS.SIGNAL, "ESC", DS.BTN_H_SM)
	_close_btn.name = "CloseDialogueButton"
	_close_btn.pressed.connect(close_dialogue)
	name_row.add_child(_close_btn)

	_speaker_role_lbl = DS.make_label("", DS.Type.CAPTION, DS.INK_3)
	_speaker_role_lbl.name = "SpeakerRoleLabel"
	_speaker_role_lbl.clip_text = true
	_speaker_role_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_speaker_role_lbl)

	_dialogue_scroll = DS.make_faded_scroll()
	_dialogue_scroll.name = "DialogueBodyScroll"
	_dialogue_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_dialogue_scroll)

	_dialogue_lbl = DS.make_label("", DS.Type.BODY, DS.INK)
	_dialogue_lbl.name = "DialogueBodyLabel"
	_dialogue_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dialogue_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialogue_scroll.add_content(_dialogue_lbl)

	var footer := DS.make_row(DS.SPACE_SM)
	footer.name = "FooterRow"
	left.add_child(footer)

	# The pip sits in a slot one caption line tall, so it stays level with the first line of text.
	var pip_slot := Control.new()
	pip_slot.custom_minimum_size = Vector2(DS.GRID, DS.SPACE_LG)
	pip_slot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	pip_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(pip_slot)

	_footer_pip = ColorRect.new()
	_footer_pip.name = "FooterPip"
	_footer_pip.position = Vector2(0.0, DS.SPACE_XS + 1.0)
	_footer_pip.size = Vector2(DS.GRID, DS.GRID)
	_footer_pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer_pip.color = DS.INK_3
	pip_slot.add_child(_footer_pip)

	_footer_lbl = DS.make_label("", DS.Type.CAPTION, DS.INK_2)
	_footer_lbl.name = "FooterLabel"
	_footer_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_lbl.custom_minimum_size = Vector2(120.0, 0.0)
	_footer_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_footer_lbl.max_lines_visible = FOOTER_MAX_LINES
	_footer_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	footer.add_child(_footer_lbl)

	cols.add_child(DS.make_hairline(false))

	# --- Right: the four options, one row component ---
	var rows := DS.make_col(DS.SQUARE)
	rows.name = "ChoiceRows"
	rows.custom_minimum_size = Vector2(CHOICES_W, 0.0)
	cols.add_child(rows)

	_choice_buttons.clear()
	for i in range(CHOICE_IDS.size()):
		var row := ChoiceRow.new()
		row.name = "ChoiceRow_%s" % CHOICE_IDS[i].capitalize()
		row.set_choice(CHOICE_IDS[i], str(i + 1), "", "")
		row.triggered.connect(_handle_choice_triggered)
		rows.add_child(row)
		_choice_buttons.append(row)
	_refresh_choice_ribbons()


func _layout_stage() -> void:
	if not _ui_built or _panel == null:
		return
	var vp_size: Vector2 = size
	if vp_size.x < 100.0 or vp_size.y < 100.0:
		vp_size = Vector2(1280.0, 800.0)
	var min_sz: Vector2 = _panel.get_combined_minimum_size()
	var plate_w: float = maxf(minf(PLATE_W, vp_size.x - float(DS.SPACE_XXL)), min_sz.x)
	var plate_h: float = maxf(PLATE_H, min_sz.y)
	var plate_pos := Vector2(roundf((vp_size.x - plate_w) * 0.5), roundf(vp_size.y - float(DS.MARGIN) - plate_h))
	_plate_rect = Rect2(plate_pos, Vector2(plate_w, plate_h))
	_panel.size = _plate_rect.size
	if _enter_tween == null or not _enter_tween.is_running():
		_panel.position = _plate_rect.position
	if _dialogue_lbl != null and _dialogue_scroll != null:
		_dialogue_lbl.custom_minimum_size = Vector2(maxf(120.0, _dialogue_scroll.size.x - float(DS.SPACE_SM)), 0.0)


func _play_entrance() -> void:
	_kill_tween(_enter_tween)
	_panel.modulate.a = 1.0
	_panel.position = _plate_rect.position
	if not is_inside_tree():
		return
	_panel.modulate.a = 0.0
	_panel.position = _plate_rect.position + Vector2(0.0, DS.GRID)
	_enter_tween = create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_enter_tween.tween_property(_panel, "modulate:a", 1.0, DS.T_SLOW)
	_enter_tween.tween_property(_panel, "position", _plate_rect.position, DS.T_SLOW)


func _kill_tween(tw: Tween) -> void:
	if tw != null and tw.is_valid():
		tw.kill()


func _on_catcher_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close_dialogue()
			_catcher.accept_event()


# =============================================================================
# Choices, persona lines and status
# =============================================================================
func _handle_choice_triggered(choice_id: String) -> void:
	if not _is_open:
		return
	match choice_id:
		"duel":
			_set_keyboard_focus(0)
			duel_requested.emit(_current_npc_id, _squad_size)
		"quest":
			_set_keyboard_focus(1)
			var qid: String = String(_current_quest_info.get("quest_id", _current_quest_info.get("id", "")))
			var q_state: String = String(_current_quest_info.get("state", "none" if qid.is_empty() else "available")).to_lower()
			if qid.is_empty():
				set_dialogue_text(String(_current_profile.get("quest_accept_line", "Open the camera to scan nearby everyday objects.")))
				_show_footer_toast("Camera ready", DS.Tone.NEUTRAL)
				quest_action_requested.emit(_current_npc_id, "", "open_scanner")
			elif q_state == "available":
				_current_quest_info["state"] = "active"
				set_dialogue_text(String(_current_profile.get("quest_accept_line", "Field quest accepted! Scan a matching real-world object.")))
				_show_footer_toast("Quest accepted · %s" % String(_current_quest_info.get("title", "Field quest")), DS.Tone.SIGNAL)
				_refresh_choice_ribbons()
				quest_action_requested.emit(_current_npc_id, qid, "accept")
			elif q_state == "active":
				_show_footer_toast("Opening camera", DS.Tone.NEUTRAL)
				quest_action_requested.emit(_current_npc_id, qid, "open_scanner")
			else:
				set_dialogue_text(String(_current_profile.get("greeting_quest_done", "Field quest already completed. Outstanding specimen!")))
				_show_footer_toast("Quest complete · Reward unlocked", DS.Tone.NEUTRAL)
				quest_action_requested.emit(_current_npc_id, qid, "inspect_completed")
		"recruit":
			_set_keyboard_focus(2)
			var newly_recruited: bool = not _is_recruited
			_is_recruited = true
			var npc_name: String = String(_current_npc_info.get("trainer_name", _current_npc_info.get("name", _current_profile["name"])))
			var sp_name: String = String(_current_npc_info.get("species_name", _current_profile["species_name"]))
			set_dialogue_text(String(_current_profile.get("recruit_line", "We'll rally to your side on the next Kaiju Raid!")))
			_show_footer_toast(
				("%s & %s joined the raid squad" if newly_recruited else "%s & %s standing by for the raid") % [npc_name, sp_name],
				DS.Tone.NEUTRAL
			)
			_refresh_status_chips()
			_refresh_choice_ribbons()
			recruit_raid_ally_requested.emit(_current_npc_id)
		"rumor":
			_set_keyboard_focus(3)
			var rumors: Array = _current_profile.get("rumors", [])
			if not rumors.is_empty():
				var line: String = String(rumors[_rumor_cursor % rumors.size()])
				_rumor_cursor += 1
				set_dialogue_text(line)
				_show_footer_toast("City tip %d / %d" % [((_rumor_cursor - 1) % rumors.size()) + 1, rumors.size()], DS.Tone.NEUTRAL)
			else:
				set_dialogue_text("Keep watching how street props react: wet stone, iron lamps and bronze chime together in chain combos.")


func _refresh_choice_ribbons() -> void:
	if _choice_buttons.size() < 4:
		return
	var duel_row := _choice_buttons[0] as ChoiceRow
	duel_row.set_choice("duel", "1", "Squad Duel", "%dv%d" % [_squad_size, _squad_size])

	# Quest: available reads Accept, active reads Active, finished keeps the row and gains a check.
	var quest_row := _choice_buttons[1] as ChoiceRow
	var qid: String = String(_current_quest_info.get("quest_id", _current_quest_info.get("id", "")))
	var q_state: String = String(_current_quest_info.get("state", "none" if qid.is_empty() else "available")).to_lower()
	if qid.is_empty():
		quest_row.set_choice("quest", "2", "Field Quest", "Scan")
	elif q_state == "completed":
		quest_row.set_choice("quest", "2", "Quest Complete", "Done", true)
	elif q_state == "active":
		quest_row.set_choice("quest", "2", "Open Scanner", "Active")
	else:
		quest_row.set_choice("quest", "2", "Field Quest", "Accept")

	var rec_row := _choice_buttons[2] as ChoiceRow
	if _is_recruited:
		rec_row.set_choice("recruit", "3", "Raid Ally Ready", "Ready", true)
	else:
		rec_row.set_choice("recruit", "3", "Recruit for Raid", "Ally")

	var rumor_row := _choice_buttons[3] as ChoiceRow
	rumor_row.set_choice("rumor", "4", "City Rumor", "Lore")


func _refresh_status_chips() -> void:
	## One chip at most, by priority: a live raid, then an ally, then a cleared duel.
	if _status_chip == null:
		return
	_status_chip.visible = true
	if _raid_active:
		_status_chip.configure("Kaiju live", "", DS.SEM_DANGER)
	elif _is_recruited:
		_status_chip.configure("Raid ally")
	elif bool(_current_npc_info.get("defeated", false)):
		_status_chip.configure("Duel cleared")
	else:
		_status_chip.visible = false


func _refresh_footer_strip() -> void:
	if _footer_lbl == null:
		return
	if not _toast_text.is_empty():
		_set_footer(_toast_text, _toast_tone)
		return

	var qid: String = String(_current_quest_info.get("quest_id", _current_quest_info.get("id", "")))
	if qid.is_empty():
		_set_footer("Up / Down select · Enter confirm", DS.Tone.NEUTRAL)
		return

	var q_state: String = String(_current_quest_info.get("state", "available")).to_lower()
	var objective: String = String(_current_quest_info.get("short_objective", _current_quest_info.get("title", "Field quest"))).strip_edges()
	var xp_val: int = int(_current_quest_info.get("reward_xp", 100))
	if q_state == "completed":
		var cos_lbl: String = String(_current_quest_info.get("reward_cosmetic_label", "Cosmetic unlocked"))
		_set_footer("Complete · +%d XP · %s" % [xp_val, cos_lbl], DS.Tone.NEUTRAL)
	elif q_state == "active":
		_set_footer("Active · %s · +%d XP" % [objective, xp_val], DS.Tone.SIGNAL)
	else:
		_set_footer("Quest · %s · +%d XP" % [objective, xp_val], DS.Tone.NEUTRAL)


func _set_footer(text: String, tone: int) -> void:
	_footer_lbl.text = _clean_copy(text)
	_footer_pip.color = DS.INK_3 if tone == DS.Tone.NEUTRAL else DS.tone_color(tone)


func _show_footer_toast(msg: String, tone: int) -> void:
	_kill_tween(_toast_tween)
	_toast_text = msg
	_toast_tone = tone
	_refresh_footer_strip()
	if is_inside_tree():
		_toast_tween = create_tween()
		_toast_tween.tween_interval(TOAST_HOLD_S)
		_toast_tween.tween_callback(_expire_toast)


func _expire_toast() -> void:
	_toast_text = ""
	_refresh_footer_strip()


func _clear_toast() -> void:
	_kill_tween(_toast_tween)
	_toast_text = ""
	_toast_tone = DS.Tone.NEUTRAL


func _pick_opening_dialogue_line(defeated: bool) -> String:
	if _raid_active:
		return String(_current_profile.get("greeting_raid_alert", "Kaiju Anomaly detected! Rally your squad and shatter its weakpoints!"))
	var q_state: String = String(_current_quest_info.get("state", "")).to_lower()
	if q_state == "active":
		return String(_current_profile.get("greeting_quest_active", "Your Field Scan Quest is active. Scan a matching object!"))
	if q_state == "completed":
		return String(_current_profile.get("greeting_quest_done", "Thank you for completing my field commission!"))
	if _is_recruited:
		return String(_current_profile.get("greeting_recruited", "We're standing by for your next Kaiju Raid!"))
	if defeated:
		return String(_current_profile.get("greeting_rematch", "Ready for a rematch?"))
	return String(_current_profile.get("greeting_first", "Welcome, Scout! Care for a squad spar or field commission?"))


func _move_keyboard_focus(delta_idx: int) -> void:
	if _choice_buttons.is_empty():
		return
	var next_i: int = posmod(_focused_choice_idx + delta_idx, _choice_buttons.size())
	_set_keyboard_focus(next_i)


func _set_keyboard_focus(idx: int) -> void:
	_focused_choice_idx = clampi(idx, 0, maxi(0, _choice_buttons.size() - 1))
	for i in range(_choice_buttons.size()):
		var row := _choice_buttons[i] as ChoiceRow
		row.set_keyboard_focused(i == _focused_choice_idx)


static func _clean_copy(text: String) -> String:
	## Player-facing copy never carries a long dash. Persona lines come from data,
	## so they are cleaned where they are shown.
	var dash: String = String.chr(0x2014)
	return text.replace(" " + dash + " ", ": ").replace(dash, ", ")


func _resolve_npc_profile(npc_id: String, npc_info: Dictionary) -> Dictionary:
	if PersonaCatalog.has_dialogue_profile(npc_id):
		return PersonaCatalog.get_dialogue_profile(npc_id)
	var fallback_name: String = String(npc_info.get("trainer_name", npc_info.get("name", "Field Scout")))
	var fallback_sp_id: String = String(npc_info.get("species_id", "species_kilnmug"))
	var fallback_sp_name: String = String(npc_info.get("species_name", "Kilnmug"))
	return {
		"name": fallback_name,
		"role": "District Field Trainer",
		"city_id": String(npc_info.get("city_id", "nyc_manhattan_lower")),
		"district_tag": "Local Trainer",
		"species_id": fallback_sp_id,
		"species_name": fallback_sp_name,
		"species_material": "ceramic_mineral",
		"greeting_first": "%s and %s are on patrol! Ready for a quick squad duel or field scan?" % [fallback_name, fallback_sp_name],
		"greeting_rematch": "Always up for another squad round whenever you are!",
		"greeting_quest_active": "Keep scanning everyday objects to finish your active field commission.",
		"greeting_quest_done": "Brilliant field data. Your specimen catalog is growing fast!",
		"greeting_recruited": "%s and I are locked in for your next Kaiju Raid." % fallback_sp_name,
		"greeting_raid_alert": "Kaiju Anomaly on radar! Focus fire on its exposed weakpoints!",
		"quest_accept_line": "Commission active. Scan a matching everyday object with your optical viewfinder.",
		"recruit_line": "Locked in! %s and I will rally onto the plaza when the Kaiju arrives!" % fallback_sp_name,
		"rumors": [
			"Everyday objects become distinct Scanmon with authentic material chemistry. Try mugs, headphones, watches and prisms.",
			"Combine elemental channels with city street props to trigger Steam Quench, Electric Arc Chains and Resonant Pulses.",
		],
	}
