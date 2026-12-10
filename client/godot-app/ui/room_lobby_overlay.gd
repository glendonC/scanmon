class_name RoomLobbyOverlay
extends Control
# ui-system: unified
## Fireteam (social multiplayer) on the unified UI system.
##
## One panel, the same chrome everywhere: standalone (`[L]`) it sits over the world on `DS.SCRIM`
## with a screen header; embedded in the `[TAB]` overlay (`DirectorOverlay.get_fireteam_panel`) it is
## the same panel without the scrim or a second header.
## Front surface, player first: the 4-letter party code, the QR invite (`ScanmonDS.QRCodeView`), the
## live roster with portraits and per-peer actions. Gateway URL and LAN token live in the Advanced
## Network drawer, collapsed by default, so no raw socket address shows up front.

const DS = preload("res://ui/design_system.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")

signal join_room_requested(server_url: String, room_code: String, player_name: String)
signal leave_room_requested
signal close_requested
signal challenge_pvp_requested(peer_id: String, peer_name: String)
signal summon_raid_requested(peer_id: String, peer_name: String)
signal warp_to_peer_requested(peer_id: String, peer_name: String)

const DEFAULT_PORT: int = 8787
const PANEL_W: float = 960.0
const LEFT_COL_W: float = 360.0
const QR_PX: float = 116.0
const COPY_FEEDBACK_S: float = 1.8
const AUTH_DEFAULT: String = "Auth Failed: Check LAN Token"
const HUD_REASON: StringName = &"room_lobby"


## Status mark beside the inline connection line: a square pip or a stroke glyph, never a colored dot.
class StatusMark extends Control:
	var kind: String = "pip"
	var tint: Color = DS.INK_3

	func _init() -> void:
		custom_minimum_size = Vector2(16.0, 16.0)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_mark(p_kind: String, p_tint: Color) -> void:
		kind = p_kind
		tint = p_tint
		queue_redraw()

	func _draw() -> void:
		if kind == "pip":
			DS.draw_pip(self, size * 0.5, 6.0, tint)
		else:
			DS.draw_glyph(self, kind, Rect2(Vector2.ZERO, size), tint)


var _embedded_mode: bool = false
var _is_connected: bool = false
var _is_connecting: bool = false
var _status_text: String = "READY"
var _detected_host: String = "127.0.0.1"
var _using_cloud_env: bool = false
var _peers: Array = []
var _advanced_open: bool = false
var _hud_hidden: bool = false

# Chrome
var _backdrop: ColorRect = null
var _panel: PanelContainer = null
var _header: DS.DSScreenHeader = null
var _btn_close: DS.DSButton = null
var _left_v: VBoxContainer = null
var _left_scroll: DS.FadedScroll = null
var _party_card: Control = null
var _qr_card: Control = null
var _adv_card: Control = null
var _qr_fold_spacer: Control = null

# Party card
var _hero_code: DS.DSCodeDisplay = null
var _status_mark: StatusMark = null
var _inline_status_lbl: Label = null
var _player_input: LineEdit = null
var _room_input: LineEdit = null
var _btn_join: DS.DSButton = null
var _btn_copy: DS.DSButton = null
var _btn_new_code: DS.DSButton = null
var _btn_leave: DS.DSButton = null

# QR invite
var _qr_view: DS.QRCodeView = null
var _qr_sub_lbl: Label = null
var _btn_copy_link: DS.DSButton = null

# Advanced network drawer
var _btn_adv_toggle: DS.DSButton = null
var _adv_drawer: VBoxContainer = null
var _server_input: LineEdit = null
var _token_input: LineEdit = null
var _auth_error_panel: PanelContainer = null
var _auth_error_lbl: Label = null

# Roster
var _roster_count_lbl: Label = null
var _roster_list: VBoxContainer = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE if _embedded_mode else Control.MOUSE_FILTER_STOP
	_detect_smart_gateway_defaults()
	_build_ui()
	_apply_embedded_chrome()
	_refresh_party_visuals()
	_rebuild_peer_roster()
	resized.connect(_layout_panel)
	_layout_panel.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_play_hud()
		if visible:
			_layout_panel.call_deferred()
	elif what == NOTIFICATION_EXIT_TREE:
		if _hud_hidden:
			_set_play_hud_hidden(false)


func set_embedded_mode(embedded: bool) -> void:
	_embedded_mode = embedded
	if embedded:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _panel != null:
		_apply_embedded_chrome()


func _apply_embedded_chrome() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE if _embedded_mode else Control.MOUSE_FILTER_STOP
	if _backdrop != null:
		_backdrop.visible = not _embedded_mode
	if _header != null:
		_header.visible = not _embedded_mode
	_layout_panel()


func _layout_panel() -> void:
	## One panel: centered over the scrim when standalone, filling the [TAB] page when embedded.
	if _panel == null or size.x < 64.0 or size.y < 64.0:
		return
	## The panel is as tall as its content (measured after wrap), capped by the space it has.
	var w: float = minf(PANEL_W, size.x - (0.0 if _embedded_mode else float(DS.MARGIN) * 2.0))
	var content_h: float = 0.0
	if _left_v != null:
		content_h = _left_v.get_combined_minimum_size().y
	if _roster_list != null:
		content_h = maxf(content_h, _roster_list.get_combined_minimum_size().y + float(DS.HEADER_H))
	var want: float = float(DS.SPACE_XL) * 2.0 + maxf(content_h, 360.0)
	if not _embedded_mode:
		want += float(DS.HEADER_H) + float(DS.SPACE_LG)
	var cap: float = size.y if _embedded_mode else size.y - float(DS.SPACE_XXXL) * 2.0
	var h: float = minf(ceilf(want), cap)
	_panel.size = Vector2(w, h)
	_panel.position = Vector2(floorf((size.x - w) * 0.5), 0.0 if _embedded_mode else floorf((size.y - h) * 0.5))
	_fit_qr_fold.call_deferred()


# =============================================================================
# Play HUD: the standalone lobby hides the HUD while it is up
# =============================================================================
func _sync_play_hud() -> void:
	var want_hidden: bool = visible and not _embedded_mode and is_inside_tree()
	if want_hidden != _hud_hidden:
		_set_play_hud_hidden(want_hidden)


func _set_play_hud_hidden(hidden: bool) -> void:
	_hud_hidden = hidden
	var owner_node: Node = get_parent()
	while owner_node != null and not owner_node.has_method("set_play_hud_visible"):
		owner_node = owner_node.get_parent()
	if owner_node != null:
		owner_node.call("set_play_hud_visible", not hidden, HUD_REASON)


func _detect_smart_gateway_defaults() -> void:
	var env_gw := OS.get_environment("SCANMON_GATEWAY_URL").strip_edges()
	if not env_gw.is_empty():
		_using_cloud_env = true
		_detected_host = _normalize_base_ws_url(env_gw)
		return
	_using_cloud_env = false
	var lan_ip := _detect_lan_ipv4()
	_detected_host = "ws://%s:%d" % [lan_ip, DEFAULT_PORT]


func _detect_lan_ipv4() -> String:
	var addrs := IP.get_local_addresses()
	for a in addrs:
		var s := String(a)
		if s.begins_with("192.168.") or s.begins_with("10.") or s.begins_with("172."):
			return s
	return "127.0.0.1"


# =============================================================================
# Build
# =============================================================================
func _build_ui() -> void:
	DS.ensure_fonts()

	_backdrop = DS.make_scrim()
	_backdrop.name = "ModalBackdrop"
	_backdrop.gui_input.connect(_on_backdrop_input)
	add_child(_backdrop)

	_panel = DS.make_panel(DS.SPACE_XL)
	_panel.name = "FireteamPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	var root_v := DS.make_col(DS.SPACE_LG)
	root_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(root_v)

	_header = DS.make_screen_header("Fireteam", "Social", "ESC")
	_header.name = "FireteamHeader"
	_header.close_requested.connect(func(): close_requested.emit())
	_btn_close = _header.close_button
	if _btn_close != null:
		_btn_close.name = "CloseLobbyButton"
		_btn_close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	root_v.add_child(_header)

	var body_h := DS.make_row(DS.SPACE_XL)
	body_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(body_h)

	var left_scroll := DS.make_faded_scroll(DS.PANEL, float(DS.SPACE_XL))
	left_scroll.name = "FireteamLeftScroll"
	left_scroll.custom_minimum_size = Vector2(LEFT_COL_W, 0.0)
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_scroll.bottom_inset_px = float(DS.SPACE_LG)
	body_h.add_child(left_scroll)
	_left_scroll = left_scroll

	_left_v = DS.make_col(DS.SPACE_MD)
	_left_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.add_content(_left_v)

	_build_party_card(_left_v)
	_build_qr_card(_left_v)
	_build_advanced_card(_left_v)
	_qr_fold_spacer = Control.new()
	_qr_fold_spacer.name = "QRFoldSpacer"
	_qr_fold_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_qr_fold_spacer.visible = false
	_left_v.add_child(_qr_fold_spacer)
	left_scroll.resized.connect(_fit_qr_fold)
	_build_roster_column(body_h)
	_left_v.minimum_size_changed.connect(_queue_layout)
	_roster_list.minimum_size_changed.connect(_queue_layout)


func _queue_layout() -> void:
	_layout_panel.call_deferred()


func _fit_qr_fold() -> void:
	## A scannable code is never cropped. When the left column is too short to show the whole QR card
	## under the party card, the card moves under the network row and a spacer pushes it just past the
	## fold, so at rest it is fully hidden and one scroll shows all of it.
	if _left_scroll == null or _left_v == null or _party_card == null or _qr_card == null or _adv_card == null or _qr_fold_spacer == null:
		return
	var view_h: float = _left_scroll.size.y
	if view_h < 8.0:
		return
	var gap: float = float(DS.SPACE_MD)
	var party_h: float = _party_card.get_combined_minimum_size().y
	var qr_h: float = _qr_card.get_combined_minimum_size().y
	var adv_h: float = _adv_card.get_combined_minimum_size().y
	var fits: bool = party_h + gap + qr_h <= view_h + 0.5
	var spacer_h: float = 0.0 if fits else view_h - (party_h + gap + adv_h) - gap * 2.0
	var want_qr_idx: int = 1 if fits else 3
	if _qr_card.get_index() != want_qr_idx:
		_left_v.move_child(_qr_card, want_qr_idx)
	var show_spacer: bool = spacer_h > 0.5
	if _qr_fold_spacer.visible != show_spacer:
		_qr_fold_spacer.visible = show_spacer
	var want_min := Vector2(0.0, maxf(0.0, floorf(spacer_h)))
	if _qr_fold_spacer.custom_minimum_size != want_min:
		_qr_fold_spacer.custom_minimum_size = want_min


func is_qr_cropped() -> bool:
	## True when the QR view is cut by the left scroll viewport (it must be whole or out of view).
	if _qr_view == null or _left_scroll == null or not _qr_view.is_visible_in_tree():
		return false
	var view: Rect2 = _left_scroll.get_global_rect()
	var qr: Rect2 = _qr_view.get_global_rect()
	return view.intersects(qr) and not view.grow(0.5).encloses(qr)


func _caption(text: String) -> Label:
	return DS.make_label(text, DS.Type.CAPTION, DS.INK_3)


func _build_party_card(parent: Control) -> void:
	var card := DS.DSCard.new().configure_card(DS.CLEAR, false, DS.SPACE_LG, DS.SPACE_LG)
	card.name = "PartyCodeHeroCard"
	_party_card = card
	card.body.add_theme_constant_override("separation", DS.SPACE_MD)
	parent.add_child(card)

	var top := DS.make_row(DS.SPACE_MD)
	card.body.add_child(top)
	var code_col := DS.make_col(0)
	code_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(code_col)
	code_col.add_child(_caption("Party code"))
	code_col.add_theme_constant_override("separation", DS.SPACE_SM)
	_hero_code = DS.DSCodeDisplay.new().set_code("NYC1")
	_hero_code.name = "PartyCodeLabel"
	code_col.add_child(_hero_code)

	var code_btns := DS.make_col(DS.SPACE_XS)
	code_btns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(code_btns)
	_btn_copy = DS.make_button("Copy code", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", float(DS.BTN_H_SM))
	_btn_copy.name = "CopyCodeButton"
	_btn_copy.pressed.connect(_on_copy_code_pressed)
	code_btns.add_child(_btn_copy)
	_btn_new_code = DS.make_button("New code", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", float(DS.BTN_H_SM))
	_btn_new_code.name = "NewCodeButton"
	_btn_new_code.size_flags_horizontal = Control.SIZE_FILL
	_btn_new_code.pressed.connect(_generate_new_room_code)
	code_btns.add_child(_btn_new_code)

	var inputs := DS.make_row(DS.SPACE_SM)
	card.body.add_child(inputs)
	var call_col := DS.make_col(DS.SPACE_XS)
	call_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inputs.add_child(call_col)
	call_col.add_child(_caption("Callsign"))
	_player_input = DS.make_input("Glendon", "Trainer name", 18)
	_player_input.name = "CallsignInput"
	call_col.add_child(_player_input)
	var join_col := DS.make_col(DS.SPACE_XS)
	join_col.custom_minimum_size = Vector2(112.0, 0.0)
	inputs.add_child(join_col)
	join_col.add_child(_caption("Join code"))
	_room_input = DS.make_input("NYC1", "NYC1", 4)
	_room_input.name = "JoinCodeInput"
	_room_input.text_changed.connect(_on_room_code_changed)
	join_col.add_child(_room_input)

	var acts := DS.make_row(DS.SPACE_SM)
	card.body.add_child(acts)
	_btn_join = DS.make_button("Create / join party", DS.DSButton.Kind.PRIMARY)
	_btn_join.name = "JoinPartyButton"
	_btn_join.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_join.pressed.connect(_on_join_pressed)
	acts.add_child(_btn_join)
	_btn_leave = DS.make_button("Leave", DS.DSButton.Kind.DANGER)
	_btn_leave.name = "LeavePartyButton"
	_btn_leave.visible = false
	_btn_leave.pressed.connect(func(): leave_room_requested.emit())
	acts.add_child(_btn_leave)

	var st_row := DS.make_row(DS.SPACE_SM)
	card.body.add_child(st_row)
	_status_mark = StatusMark.new()
	st_row.add_child(_status_mark)
	_inline_status_lbl = DS.make_label("", DS.Type.BODY, DS.INK_2)
	_inline_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inline_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st_row.add_child(_inline_status_lbl)


func _build_qr_card(parent: Control) -> void:
	var card := DS.DSCard.new().configure_card(DS.CLEAR, false, DS.SPACE_LG, DS.SPACE_LG)
	card.name = "QRInviteCompanionCard"
	_qr_card = card
	parent.add_child(card)

	var row := DS.make_row(DS.SPACE_LG)
	card.body.add_child(row)
	_qr_view = DS.QRCodeView.new()
	_qr_view.name = "FireteamQRCode"
	_qr_view.custom_minimum_size = Vector2(QR_PX, QR_PX)
	_qr_view.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(_qr_view)

	var info := DS.make_col(DS.SPACE_XS)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	info.add_child(_caption("Phone invite"))
	info.add_child(DS.make_label("Scan to join", DS.Type.HEADING, DS.INK))
	_qr_sub_lbl = DS.make_label("", DS.Type.BODY, DS.INK_2)
	_qr_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_qr_sub_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info.add_child(_qr_sub_lbl)
	_btn_copy_link = DS.make_button("Copy link", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", float(DS.BTN_H_SM))
	_btn_copy_link.name = "CopyInviteLinkButton"
	_btn_copy_link.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_btn_copy_link.pressed.connect(_on_copy_invite_link_pressed)
	info.add_child(_btn_copy_link)


func _build_advanced_card(parent: Control) -> void:
	var card := DS.DSCard.new().configure_card(DS.CLEAR, false, DS.SPACE_SM, DS.SPACE_SM)
	card.name = "AdvancedNetworkDrawerCard"
	_adv_card = card
	parent.add_child(card)

	_btn_adv_toggle = DS.make_button("Advanced network", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", float(DS.BTN_H_SM), true)
	_btn_adv_toggle.name = "AdvancedNetworkToggle"
	_btn_adv_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_adv_toggle.pressed.connect(_toggle_advanced_drawer)
	card.body.add_child(_btn_adv_toggle)

	_adv_drawer = DS.make_col(DS.SPACE_SM)
	_adv_drawer.name = "AdvancedNetworkContent"
	_adv_drawer.visible = false
	card.body.add_child(_adv_drawer)

	_adv_drawer.add_child(_caption("Gateway server"))
	_server_input = DS.make_input(_detected_host, "ws://192.168.1.x:8787 or wss://...", 128)
	_server_input.name = "GatewayServerInput"
	_server_input.text_changed.connect(func(_t: String): _refresh_party_visuals())
	_adv_drawer.add_child(_server_input)

	_adv_drawer.add_child(_caption("LAN access token (optional)"))
	_token_input = DS.make_input("", "Blank on localhost or an open LAN", 128, true)
	_token_input.name = "LanTokenInput"
	_token_input.text_changed.connect(func(_t: String): clear_auth_error())
	_adv_drawer.add_child(_token_input)

	_auth_error_panel = DS.make_plate(DS.PLATE, DS.SPACE_MD, DS.SPACE_SM)
	_auth_error_panel.name = "AuthErrorBanner"
	_auth_error_panel.visible = false
	_adv_drawer.add_child(_auth_error_panel)
	var err_row := DS.make_row(DS.SPACE_SM)
	_auth_error_panel.add_child(err_row)
	var err_mark := StatusMark.new()
	err_mark.set_mark("alert", DS.SEM_DANGER_TEXT)
	err_row.add_child(err_mark)
	_auth_error_lbl = DS.make_label(AUTH_DEFAULT, DS.Type.BODY, DS.SEM_DANGER_TEXT)
	_auth_error_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_auth_error_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	err_row.add_child(_auth_error_lbl)


func _build_roster_column(parent: Control) -> void:
	var right_v := DS.make_col(DS.SPACE_MD)
	right_v.name = "FireteamRosterColumn"
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(right_v)

	var head := DS.make_row(DS.SPACE_MD)
	right_v.add_child(head)
	var title := DS.make_label("Roster", DS.Type.HEADING, DS.INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_roster_count_lbl = DS.make_label("1 / 4 local", DS.Type.CAPTION, DS.INK_3)
	_roster_count_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_roster_count_lbl)
	right_v.add_child(DS.make_hairline(true))

	var roster_scroll := DS.make_faded_scroll(DS.PANEL, float(DS.SPACE_XL))
	roster_scroll.name = "LobbyRosterFadedScroll"
	roster_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_v.add_child(roster_scroll)

	_roster_list = DS.make_col(DS.SPACE_SM)
	_roster_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_scroll.add_content(_roster_list)


func _on_backdrop_input(ev: InputEvent) -> void:
	if _embedded_mode:
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close_requested.emit()


# =============================================================================
# Advanced drawer
# =============================================================================
func _toggle_advanced_drawer() -> void:
	set_advanced_drawer_open(not _advanced_open)


func set_advanced_drawer_open(open_state: bool) -> void:
	_advanced_open = open_state
	if _adv_drawer != null:
		_adv_drawer.visible = _advanced_open
	if _btn_adv_toggle != null:
		_btn_adv_toggle.set_caption("Hide advanced network" if _advanced_open else "Advanced network")
		_btn_adv_toggle.set_active(_advanced_open)


func is_advanced_drawer_open() -> bool:
	return _advanced_open


# =============================================================================
# Party code, invite and join
# =============================================================================
func _on_room_code_changed(new_text: String) -> void:
	var clean := ""
	for ch in new_text.to_upper():
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
			clean += ch
	if clean != new_text and _room_input != null:
		var caret: int = _room_input.caret_column
		_room_input.text = clean
		_room_input.caret_column = mini(caret, clean.length())
	_refresh_party_visuals()


func _generate_new_room_code() -> void:
	const CHARS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	var code := ""
	for _i in range(4):
		code += CHARS[randi() % CHARS.length()]
	if _room_input != null:
		_room_input.text = code
	_refresh_party_visuals()


func _normalize_base_ws_url(raw: String) -> String:
	var s := raw.strip_edges().trim_suffix("/")
	if s.is_empty():
		return _detected_host if not _detected_host.is_empty() else ("ws://%s:%d" % [_detect_lan_ipv4(), DEFAULT_PORT])
	if s.begins_with("http://"):
		s = "ws://" + s.substr(7)
	elif s.begins_with("https://"):
		s = "wss://" + s.substr(8)
	elif not s.begins_with("ws://") and not s.begins_with("wss://"):
		s = "ws://" + s
	var v1_idx: int = s.find("/v1/rooms")
	if v1_idx > 0:
		s = s.left(v1_idx)
	return s


func get_companion_invite_url() -> String:
	var base_ws := _normalize_base_ws_url(_server_input.text if _server_input != null else _detected_host)
	var http_base := base_ws
	if http_base.begins_with("wss://"):
		http_base = "https://" + http_base.substr(6)
	elif http_base.begins_with("ws://"):
		http_base = "http://" + http_base.substr(5)
	if http_base.contains("127.0.0.1") or http_base.contains("localhost"):
		var lan_ip := _detect_lan_ipv4()
		if lan_ip != "127.0.0.1":
			http_base = http_base.replace("127.0.0.1", lan_ip).replace("localhost", lan_ip)
	return "%s/join/%s" % [http_base.trim_suffix("/"), get_room_code()]


func _refresh_party_visuals() -> void:
	var code := get_room_code()
	if _hero_code != null:
		_hero_code.set_code(code, maxi(4, code.length()))
	if _qr_view != null:
		_qr_view.set_payload(get_companion_invite_url())
	if _qr_sub_lbl != null:
		_qr_sub_lbl.text = "Point a phone camera here to join party %s." % code
	if not _is_connected and not _is_connecting and _inline_status_lbl != null:
		_set_status_mark("pip", DS.INK_3)
		if _using_cloud_env:
			_inline_status_lbl.text = "Cloud gateway ready. Create or join to go live."
		else:
			_inline_status_lbl.text = "Local network found. Share code %s or the QR invite." % code


func _set_status_mark(kind: String, tint: Color) -> void:
	if _status_mark != null:
		_status_mark.set_mark(kind, tint)


func _on_join_pressed() -> void:
	clear_auth_error()
	_is_connecting = true
	var code := get_room_code()
	var player_name := get_player_name()
	var base_ws := _normalize_base_ws_url(_server_input.text if _server_input != null else "")
	join_room_requested.emit(base_ws, code, player_name)


func _on_copy_code_pressed() -> void:
	var code := get_room_code()
	DisplayServer.clipboard_set(code)
	if _btn_copy != null:
		_btn_copy.set_caption("Copied")
	_restore_caption_later(_btn_copy, "Copy code")


func _on_copy_invite_link_pressed() -> void:
	DisplayServer.clipboard_set(get_companion_invite_url())
	if _btn_copy_link != null:
		_btn_copy_link.set_caption("Link copied")
	_restore_caption_later(_btn_copy_link, "Copy link")


func _restore_caption_later(btn: DS.DSButton, caption: String) -> void:
	## Event driven feedback: one timer, no per-frame process.
	if btn == null or not is_inside_tree():
		return
	get_tree().create_timer(COPY_FEEDBACK_S).timeout.connect(_restore_caption.bind(btn, caption))


func _restore_caption(btn: DS.DSButton, caption: String) -> void:
	if is_instance_valid(btn):
		btn.set_caption(caption)


func open_overlay(default_host: String = "", default_room: String = "", default_player: String = "") -> void:
	if not default_host.is_empty() and _server_input != null:
		var norm := _normalize_base_ws_url(default_host)
		# Upgrade bare localhost to the LAN IP on Wi-Fi so the QR code works on phones.
		if norm.contains("127.0.0.1") and not _using_cloud_env:
			var lan_ip := _detect_lan_ipv4()
			if lan_ip != "127.0.0.1":
				norm = norm.replace("127.0.0.1", lan_ip)
		_server_input.text = norm
	if not default_room.is_empty() and _room_input != null:
		_room_input.text = default_room.to_upper()
	if not default_player.is_empty() and _player_input != null:
		_player_input.text = default_player
	_refresh_party_visuals()
	visible = true


func close_overlay() -> void:
	visible = false


func get_room_code() -> String:
	var c := (_room_input.text if _room_input != null else "NYC1").strip_edges().to_upper()
	return c if not c.is_empty() else "NYC1"


func get_player_name() -> String:
	var n := (_player_input.text if _player_input != null else "Glendon").strip_edges()
	return n if not n.is_empty() else "Glendon"


func get_server_url() -> String:
	return _normalize_base_ws_url(_server_input.text if _server_input != null else _detected_host)


func get_lan_token() -> String:
	return _token_input.text.strip_edges() if _token_input != null else ""


# =============================================================================
# Connection state and auth
# =============================================================================
static func _clean_copy(text: String) -> String:
	## Player strings carry no em dash (spec 9.10): a dash between a label and its detail becomes a colon.
	var dash := char(0x2014)
	return text.replace(" " + dash + " ", ": ").replace(dash, ": ").strip_edges()


func show_auth_error(reason: String = AUTH_DEFAULT) -> void:
	var msg := _clean_copy(reason)
	if msg.is_empty():
		msg = AUTH_DEFAULT
	_is_connected = false
	_is_connecting = false
	_status_text = "AUTH FAILED"
	set_advanced_drawer_open(true)
	if _auth_error_lbl != null:
		_auth_error_lbl.text = msg
	if _auth_error_panel != null:
		_auth_error_panel.visible = true
	_set_status_mark("alert", DS.SEM_DANGER_TEXT)
	if _inline_status_lbl != null:
		_inline_status_lbl.text = "Access token required. Check Advanced network below."
	DS.set_input_error(_token_input, true)
	if _btn_leave != null:
		_btn_leave.visible = false
	if _btn_join != null:
		_btn_join.set_caption("Create / join party")


func clear_auth_error() -> void:
	if _auth_error_panel != null:
		_auth_error_panel.visible = false
	DS.set_input_error(_token_input, false)


func get_auth_error_text() -> String:
	if _auth_error_panel != null and _auth_error_panel.visible and _auth_error_lbl != null:
		return _auth_error_lbl.text
	return ""


func set_connection_state(connected: bool, status_text: String = "", room_code: String = "", server_url: String = "") -> void:
	_is_connected = connected
	var raw_low := status_text.to_lower()
	_is_connecting = (not connected) and raw_low.contains("connect")
	if not room_code.is_empty() and _room_input != null:
		_room_input.text = room_code.to_upper()
	if not server_url.is_empty() and _server_input != null:
		_server_input.text = _normalize_base_ws_url(server_url)
	_refresh_party_visuals()

	if not connected and (raw_low.contains("auth") or raw_low.contains("4401") or raw_low.contains("lan token")):
		show_auth_error(AUTH_DEFAULT)
		return

	if connected:
		clear_auth_error()

	var badge_txt := _clean_copy(status_text).to_upper()
	if badge_txt.is_empty():
		badge_txt = ("LIVE · %s" % get_room_code()) if connected else "READY · SOLO"
	_status_text = badge_txt

	if _inline_status_lbl != null:
		var code := get_room_code()
		if connected:
			_set_status_mark("check", DS.INK)
			_inline_status_lbl.text = "Live in party %s. Sync on." % code
		elif _is_connecting:
			_set_status_mark("pip", DS.SIGNAL)
			_inline_status_lbl.text = "Connecting to party %s." % code
		elif raw_low.contains("offline") or raw_low.contains("disconnect") or raw_low.contains("failed"):
			_set_status_mark("alert", DS.INK_2)
			_inline_status_lbl.text = "Gateway unreachable. Start the local server or set one in Advanced network."
		else:
			_set_status_mark("pip", DS.INK_3)
			_inline_status_lbl.text = "Ready. Create or join party %s." % code

	if _btn_leave != null:
		_btn_leave.visible = connected
	if _btn_join != null:
		_btn_join.set_caption("Reconnect party" if connected else "Create / join party")
	if _roster_count_lbl != null:
		_roster_count_lbl.text = "%d / 4 %s" % [_peers.size(), "live" if _is_connected else "local"]


# =============================================================================
# Roster
# =============================================================================
func set_room_peers(peers: Array) -> void:
	_peers = peers.duplicate(true)
	_rebuild_peer_roster()


func _resolve_portrait(bp: Dictionary) -> Texture2D:
	if bp.is_empty():
		return null
	if OS.has_feature("headless") or DisplayServer.get_name().to_lower() == "headless":
		return null
	return PortraitRendererCls.get_portrait_texture(bp, 96)


func _rebuild_peer_roster() -> void:
	if _roster_list == null:
		return
	for c in _roster_list.get_children():
		_roster_list.remove_child(c)
		c.queue_free()

	if _roster_count_lbl != null:
		_roster_count_lbl.text = "%d / 4 %s" % [_peers.size(), "live" if _is_connected else "local"]

	if _peers.is_empty():
		_roster_list.add_child(_make_note_card(
			"Your fireteam is ready. Share the code or the QR invite so friends can explore, duel in Battle Courts and join raids."))
		return

	var has_remote: bool = false
	for raw_p in _peers:
		var p: Dictionary = raw_p if typeof(raw_p) == TYPE_DICTIONARY else {}
		if not bool(p.get("is_self", false)):
			has_remote = true
		_roster_list.add_child(_make_member_card(p))

	if not has_remote:
		_roster_list.add_child(_make_note_card(
			"Waiting for friends. Anyone who joins with code %s or the QR invite appears here." % get_room_code()))


func _make_note_card(text: String) -> DS.DSCard:
	var card := DS.DSCard.new().configure_card(DS.CLEAR, false, DS.SPACE_LG, DS.SPACE_LG)
	var lbl := DS.make_label(text, DS.Type.BODY, DS.INK_2)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.body.add_child(lbl)
	return card


func _make_member_card(p: Dictionary) -> DS.DSCard:
	var peer_id: String = String(p.get("player_id", p.get("peer_id", "")))
	var pname: String = String(p.get("player_name", p.get("name", "Trainer")))
	var species: String = String(p.get("species_name", p.get("display_name", "Kilnmug")))
	var bp: Dictionary = p.get("blueprint", {}) if typeof(p.get("blueprint", null)) == TYPE_DICTIONARY else {}
	var is_first: bool = bool(p.get("is_first_discovery", false))
	var is_self: bool = bool(p.get("is_self", false))
	var ping_ms: int = int(p.get("ping_ms", 0 if is_self else 14))
	var district_s: String = String(p.get("district", "")).strip_edges()
	var status_s: String = String(p.get("status", "HOST" if is_self else "LIVE")).to_upper()
	var safe_name := pname.replace(" ", "_")

	var card := DS.DSCard.new().configure_card(DS.CLEAR, false, DS.SPACE_XS, DS.SPACE_XS)
	card.name = "FireteamMemberCard_%s" % safe_name
	card.body.add_theme_constant_override("separation", DS.SPACE_SM)

	# Identity: the DS roster row (portrait tile, name, partner line, status on the right)
	# One short line: the partner, plus the first discovery mark. The portrait already shows the
	# material, and the roster row ends the line with an ellipsis if a long name still overflows.
	var sub_parts: Array[String] = ["Partner %s" % species]
	if is_first:
		sub_parts.append("First find")
	var ping_txt: String = ("%d ms" % ping_ms) if ping_ms > 0 else status_s.capitalize()
	var status_txt: String
	if is_self:
		status_txt = "You · leader" if _is_connected else "You"
	elif not district_s.is_empty():
		status_txt = "%s · %s" % [district_s, ping_txt]
	else:
		status_txt = ping_txt
	var row := DS.DSRosterRow.new().set_member(pname, " · ".join(sub_parts), _resolve_portrait(bp))
	row.name = "MemberPortrait_%s" % safe_name
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_status(status_txt, is_self)
	row.set_local(is_self)
	card.body.add_child(row)

	if not is_self:
		var target_id: String = peer_id if not peer_id.is_empty() else pname.to_lower()
		var target_name: String = pname
		var acts_pad := MarginContainer.new()
		acts_pad.add_theme_constant_override("margin_left", DS.SPACE_SM)
		acts_pad.add_theme_constant_override("margin_right", DS.SPACE_SM)
		acts_pad.add_theme_constant_override("margin_bottom", DS.SPACE_SM)
		card.body.add_child(acts_pad)
		var acts := DS.make_row(DS.SPACE_SM)
		acts.name = "PeerActions"
		acts_pad.add_child(acts)
		var btn_pvp := DS.make_button("Challenge", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", float(DS.BTN_H_SM))
		btn_pvp.pressed.connect(func(): challenge_pvp_requested.emit(target_id, target_name))
		acts.add_child(btn_pvp)
		var btn_raid := DS.make_button("Summon to raid", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", float(DS.BTN_H_SM))
		btn_raid.pressed.connect(func(): summon_raid_requested.emit(target_id, target_name))
		acts.add_child(btn_raid)
		var btn_warp := DS.make_button("Warp to friend", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", float(DS.BTN_H_SM))
		btn_warp.pressed.connect(func(): warp_to_peer_requested.emit(target_id, target_name))
		acts.add_child(btn_warp)
	return card


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _embedded_mode:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			close_requested.emit()
			get_viewport().set_input_as_handled()
