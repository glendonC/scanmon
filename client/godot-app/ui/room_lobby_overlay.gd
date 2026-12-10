class_name RoomLobbyOverlay
extends Control
## Player-First Social / Fireteam Screen (UI Design System v6 - Destiny 2 + Mirror's Edge Catalyst).
##
## Front surface shows ONLY effortless player-facing multiplayer controls:
##   - Giant 4-letter Party Code (`NYC1`) + 1-click Copy / New Code / Create & Join Party
##   - Instant Scannable QR Invite / Phone Companion card (shared `ScanmonDS.QRCodeView`)
##   - Live Fireteam Member Cards with 3D Scanmon Portraits (`CreaturePortraitRenderer`)
##     and direct `CHALLENGE PvP`, `SUMMON TO RAID`, and `WARP TO FRIEND` actions
##   - Clean inline connection status & instant reconnect (ZERO raw `ws://127.0.0.1` clutter!)
##   - Collapsed `Advanced Network ⚙` drawer holding Gateway URL & optional LAN Bearer Token
##     with smart auto-discovery of `SCANMON_GATEWAY_URL` vs local LAN IPv4.
##
## Works both as a standalone modal (`[L]`) AND embedded seamlessly inside `DirectorOverlay` Tab 4!

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")

signal join_room_requested(server_url: String, room_code: String, player_name: String)
signal leave_room_requested
signal close_requested
signal challenge_pvp_requested(peer_id: String, peer_name: String)
signal summon_raid_requested(peer_id: String, peer_name: String)
signal warp_to_peer_requested(peer_id: String, peer_name: String)

const DEFAULT_PORT: int = 8787

var _embedded_mode: bool = false
var _is_connected: bool = false
var _is_connecting: bool = false
var _status_text: String = "READY"
var _status_detail: String = "Local gateway ready · Share your 4-letter party code or QR invite."
var _detected_host: String = "127.0.0.1"
var _using_cloud_env: bool = false
var _peers: Array = []
var _advanced_open: bool = false

# UI Nodes
var _backdrop: ColorRect = null
var _modal_center: Control = null
var _outer_shell: PanelContainer = null
var _header_row: HBoxContainer = null
var _header_divider: ColorRect = null
var _status_pill: PanelContainer = null
var _status_lbl: Label = null
var _btn_close: Button = null

var _hero_code_lbl: Label = null
var _inline_status_dot: ColorRect = null
var _inline_status_lbl: Label = null
var _player_input: LineEdit = null
var _room_input: LineEdit = null
var _btn_join: DS.DSButton = null
var _btn_copy: DS.DSButton = null
var _btn_new_code: DS.DSButton = null
var _btn_leave: DS.DSButton = null

var _qr_view: DS.QRCodeView = null
var _qr_sub_lbl: Label = null
var _btn_copy_link: DS.DSButton = null

var _btn_adv_toggle: DS.DSButton = null
var _adv_drawer: VBoxContainer = null
var _server_input: LineEdit = null
var _token_input: LineEdit = null
var _auth_error_panel: PanelContainer = null
var _auth_error_lbl: Label = null

var _roster_count_lbl: Label = null
var _roster_list: VBoxContainer = null
var _copy_feedback_timer: float = 0.0
var _copy_link_feedback_timer: float = 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_detect_smart_gateway_defaults()
	_build_ui()
	_apply_embedded_chrome()
	_refresh_party_visuals()
	_rebuild_peer_roster()
	set_process(false)


func set_embedded_mode(embedded: bool) -> void:
	_embedded_mode = embedded
	if is_inside_tree() or _outer_shell != null:
		_apply_embedded_chrome()


func _apply_embedded_chrome() -> void:
	if _backdrop != null:
		_backdrop.visible = not _embedded_mode
	if _header_row != null:
		_header_row.visible = not _embedded_mode
	if _header_divider != null:
		_header_divider.visible = not _embedded_mode
	if _outer_shell != null:
		if _embedded_mode:
			_outer_shell.custom_minimum_size = Vector2.ZERO
			_outer_shell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_outer_shell.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_outer_shell.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		else:
			_outer_shell.custom_minimum_size = Vector2(960.0, 590.0)
			_outer_shell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			_outer_shell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_outer_shell.add_theme_stylebox_override(
				"panel",
				UIKit.make_box(DS.BG_CANVAS, DS.HAIRLINE_HI, 1, DS.RADIUS_CARD, 24, 20)
			)
	if _modal_center != null and _modal_center is MarginContainer:
		var mc := _modal_center as MarginContainer
		var pad: int = 0 if _embedded_mode else 24
		mc.add_theme_constant_override("margin_left", pad)
		mc.add_theme_constant_override("margin_right", pad)
		mc.add_theme_constant_override("margin_top", pad)
		mc.add_theme_constant_override("margin_bottom", pad)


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


func _build_ui() -> void:
	UIKit.ensure_fonts()

	# 1. Dimmed click-outside backdrop (hidden when embedded in Director Tab 4)
	_backdrop = ColorRect.new()
	_backdrop.name = "ModalBackdrop"
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.02, 0.03, 0.05, 0.72)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(func(ev: InputEvent):
		if not _embedded_mode and ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			close_requested.emit()
	)
	add_child(_backdrop)

	var margin_wrap := MarginContainer.new()
	margin_wrap.name = "FireteamCenterWrap"
	margin_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin_wrap)
	_modal_center = margin_wrap

	_outer_shell = PanelContainer.new()
	_outer_shell.name = "RoomLobbyCard"
	_outer_shell.custom_minimum_size = Vector2(960.0, 590.0)
	_outer_shell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_outer_shell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_outer_shell.mouse_filter = Control.MOUSE_FILTER_STOP
	_outer_shell.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(DS.BG_CANVAS, DS.HAIRLINE_HI, 1, DS.RADIUS_CARD, 24, 20)
	)
	margin_wrap.add_child(_outer_shell)

	var root_v := VBoxContainer.new()
	root_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_theme_constant_override("separation", 16)
	_outer_shell.add_child(root_v)

	# --- Standalone Header Bar (Hidden when embedded in Director) ---
	_header_row = HBoxContainer.new()
	_header_row.add_theme_constant_override("separation", 12)
	root_v.add_child(_header_row)

	var accent_bar := ColorRect.new()
	accent_bar.custom_minimum_size = Vector2(3.0, 26.0)
	accent_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	accent_bar.color = DS.MODE_QUEST
	_header_row.add_child(accent_bar)

	var title_rtl := UIKit.make_two_tone_title("Social", "Fireteam", 24, true)
	title_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_rtl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_row.add_child(title_rtl)

	_status_pill = PanelContainer.new()
	_status_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_pill.add_theme_stylebox_override("panel", UIKit.make_box(DS.SURFACE, DS.HAIRLINE, 1, DS.RADIUS_BADGE, 10, 4))
	_status_lbl = UIKit.make_mono_label("READY · SOLO", 9, DS.INK_SECONDARY, true)
	_status_pill.add_child(_status_lbl)
	_header_row.add_child(_status_pill)

	_btn_close = DS.make_close_button("CloseLobbyButton")
	_btn_close.pressed.connect(func(): close_requested.emit())
	_header_row.add_child(_btn_close)

	_header_divider = UIKit.make_hairline(true, DS.HAIRLINE)
	root_v.add_child(_header_divider)

	# --- Main 2-Column Architectural Split ---
	var body_h := HBoxContainer.new()
	body_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_h.add_theme_constant_override("separation", 20)
	root_v.add_child(body_h)

	# =========================================================================
	# LEFT COLUMN (384px): Party Code Hero + QR Invite + Collapsed Advanced Network
	# =========================================================================
	var left_scroll := DS.make_faded_scroll(DS.BG_CANVAS, 20.0)
	left_scroll.name = "FireteamLeftScroll"
	left_scroll.custom_minimum_size = Vector2(384.0, 0.0)
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_h.add_child(left_scroll)

	var left_v := VBoxContainer.new()
	left_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_v.add_theme_constant_override("separation", 12)
	left_scroll.add_content(left_v)

	# 1. Hero 4-Letter Party Code Card (ZERO raw ws:// clutter!)
	var party_card := DS.DSCard.new().configure_card(DS.MODE_QUEST, false, 16, 14)
	party_card.name = "PartyCodeHeroCard"
	left_v.add_child(party_card)

	var pc_top := HBoxContainer.new()
	pc_top.add_theme_constant_override("separation", 8)
	party_card.body.add_child(pc_top)

	var pc_title_col := VBoxContainer.new()
	pc_title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc_title_col.add_theme_constant_override("separation", 2)
	pc_top.add_child(pc_title_col)

	pc_title_col.add_child(UIKit.make_mono_label("PARTY CODE", 9, DS.INK_MUTED, true))
	_hero_code_lbl = UIKit.make_mono_label("NYC1", 32, DS.INK_PRIMARY, true)
	pc_title_col.add_child(_hero_code_lbl)

	var pc_btn_col := VBoxContainer.new()
	pc_btn_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pc_btn_col.add_theme_constant_override("separation", 6)
	pc_top.add_child(pc_btn_col)

	_btn_copy = DS.make_button("COPY CODE", DS.DSButton.Kind.SECONDARY, DS.MODE_QUEST, "", 30.0)
	_btn_copy.pressed.connect(_on_copy_code_pressed)
	pc_btn_col.add_child(_btn_copy)

	_btn_new_code = DS.make_button("NEW CODE", DS.DSButton.Kind.GHOST, DS.INK_PRIMARY, "", 28.0)
	_btn_new_code.pressed.connect(_generate_new_room_code)
	pc_btn_col.add_child(_btn_new_code)

	# Clean Player Callsign + Join-By-Code Row
	var inputs_h := HBoxContainer.new()
	inputs_h.add_theme_constant_override("separation", 10)
	party_card.body.add_child(inputs_h)

	var call_col := VBoxContainer.new()
	call_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	call_col.add_theme_constant_override("separation", 4)
	inputs_h.add_child(call_col)
	call_col.add_child(UIKit.make_mono_label("CALLSIGN", 8, DS.INK_MUTED, true))
	_player_input = DS.make_input("Glendon", "Trainer name", 18, false, 34.0)
	call_col.add_child(_player_input)

	var code_col := VBoxContainer.new()
	code_col.custom_minimum_size = Vector2(118.0, 0.0)
	code_col.add_theme_constant_override("separation", 4)
	inputs_h.add_child(code_col)
	code_col.add_child(UIKit.make_mono_label("JOIN CODE", 8, DS.INK_MUTED, true))
	_room_input = DS.make_input("NYC1", "NYC1", 4, false, 34.0)
	_room_input.text_changed.connect(_on_room_code_changed)
	code_col.add_child(_room_input)

	# 1-Click Create / Join Party CTA Row
	var act_h := HBoxContainer.new()
	act_h.add_theme_constant_override("separation", 8)
	party_card.body.add_child(act_h)

	_btn_join = DS.make_button("CREATE / JOIN PARTY", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "", 40.0, true, true)
	_btn_join.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_join.pressed.connect(_on_join_pressed)
	act_h.add_child(_btn_join)

	_btn_leave = DS.make_button("LEAVE", DS.DSButton.Kind.DANGER, DS.SEM_DANGER, "", 40.0)
	_btn_leave.visible = false
	_btn_leave.pressed.connect(func(): leave_room_requested.emit())
	act_h.add_child(_btn_leave)

	# Helpful Inline Connection Status Row
	var st_row := HBoxContainer.new()
	st_row.add_theme_constant_override("separation", 8)
	party_card.body.add_child(st_row)

	_inline_status_dot = ColorRect.new()
	_inline_status_dot.custom_minimum_size = Vector2(7.0, 7.0)
	_inline_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_inline_status_dot.color = DS.MODE_CITY
	st_row.add_child(_inline_status_dot)

	_inline_status_lbl = UIKit.make_body_label(_status_detail, 11, DS.INK_SECONDARY, "regular")
	_inline_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inline_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st_row.add_child(_inline_status_lbl)

	# 2. Scannable QR Invite & Phone Companion Card
	var qr_card := DS.DSCard.new().configure_card(DS.MODE_CITY, false, 16, 14)
	qr_card.name = "QRInviteCompanionCard"
	left_v.add_child(qr_card)

	var qr_h := HBoxContainer.new()
	qr_h.add_theme_constant_override("separation", 14)
	qr_card.body.add_child(qr_h)

	_qr_view = DS.QRCodeView.new()
	_qr_view.name = "FireteamQRCode"
	_qr_view.custom_minimum_size = Vector2(108.0, 108.0)
	_qr_view.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	qr_h.add_child(_qr_view)

	var qr_info := VBoxContainer.new()
	qr_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qr_info.add_theme_constant_override("separation", 6)
	qr_h.add_child(qr_info)

	qr_info.add_child(UIKit.make_mono_label("QR INVITE · PHONE COMPANION", 9, DS.MODE_CITY, true))
	var qr_head := UIKit.make_body_label("Scan with iPhone camera", 14, DS.INK_PRIMARY, "medium")
	qr_info.add_child(qr_head)
	_qr_sub_lbl = UIKit.make_body_label(
		"Friends can join Party NYC1 instantly on their phone and snap real objects straight into your city.",
		11,
		DS.INK_SECONDARY,
		"regular"
	)
	_qr_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	qr_info.add_child(_qr_sub_lbl)

	_btn_copy_link = DS.make_button("COPY INVITE LINK", DS.DSButton.Kind.SECONDARY, DS.MODE_CITY, "", 30.0)
	_btn_copy_link.pressed.connect(_on_copy_invite_link_pressed)
	qr_info.add_child(_btn_copy_link)

	# 3. Collapsed Advanced Network ⚙ Drawer (Hidden by Default - Zero Dev Clutter!)
	var adv_card := DS.DSCard.new().configure_card(Color(0, 0, 0, 0), false, 12, 10)
	adv_card.name = "AdvancedNetworkDrawerCard"
	left_v.add_child(adv_card)

	_btn_adv_toggle = DS.make_button("ADVANCED NETWORK ⚙  ▸", DS.DSButton.Kind.GHOST, DS.INK_SECONDARY, "", 30.0)
	_btn_adv_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_adv_toggle.pressed.connect(_toggle_advanced_drawer)
	adv_card.body.add_child(_btn_adv_toggle)

	_adv_drawer = VBoxContainer.new()
	_adv_drawer.name = "AdvancedNetworkContent"
	_adv_drawer.visible = false
	_adv_drawer.add_theme_constant_override("separation", 8)
	adv_card.body.add_child(_adv_drawer)

	var srv_lbl := UIKit.make_mono_label("GATEWAY SERVER URL (AUTO-DISCOVERED)", 8, DS.INK_MUTED, true)
	_adv_drawer.add_child(srv_lbl)
	_server_input = DS.make_input(_detected_host, "ws://192.168.1.x:8787 or wss://...", 128, false, 34.0)
	_server_input.text_changed.connect(func(_t: String): _refresh_party_visuals())
	_adv_drawer.add_child(_server_input)

	var tok_lbl := UIKit.make_mono_label("LAN ACCESS TOKEN (OPTIONAL)", 8, DS.INK_MUTED, true)
	_adv_drawer.add_child(tok_lbl)
	_token_input = DS.make_input("", "Blank on localhost / open LAN", 128, true, 34.0)
	_token_input.text_changed.connect(func(_t: String): clear_auth_error())
	_adv_drawer.add_child(_token_input)

	# Dedicated Auth Rejection Error Strip (Auto-expands drawer if auth fails!)
	_auth_error_panel = PanelContainer.new()
	_auth_error_panel.name = "AuthErrorBanner"
	_auth_error_panel.visible = false
	_auth_error_panel.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(Color(0.32, 0.08, 0.10, 0.90), DS.SEM_DANGER, 1, DS.RADIUS_SHARP, 10, 7)
	)
	_auth_error_lbl = UIKit.make_mono_label("Auth Failed — Check LAN Token", 10, Color("#FECACA"), true)
	_auth_error_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_auth_error_panel.add_child(_auth_error_lbl)
	_adv_drawer.add_child(_auth_error_panel)

	# =========================================================================
	# RIGHT COLUMN (Expanding): Live Fireteam Member Cards (Destiny Emblem Plates)
	# =========================================================================
	var right_v := VBoxContainer.new()
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_v.add_theme_constant_override("separation", 12)
	body_h.add_child(right_v)

	var r_head_h := HBoxContainer.new()
	r_head_h.add_theme_constant_override("separation", 10)
	right_v.add_child(r_head_h)

	var r_title := UIKit.make_mono_label("FIRETEAM ROSTER", 11, DS.INK_PRIMARY, true)
	r_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r_head_h.add_child(r_title)

	_roster_count_lbl = UIKit.make_mono_label("1 / 4 IN PARTY", 9, DS.MODE_QUEST, true)
	_roster_count_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r_head_h.add_child(_roster_count_lbl)

	right_v.add_child(UIKit.make_hairline(true, DS.HAIRLINE))

	var roster_scroll := DS.make_faded_scroll(DS.BG_CANVAS, 24.0)
	roster_scroll.name = "LobbyRosterFadedScroll"
	roster_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_v.add_child(roster_scroll)

	_roster_list = VBoxContainer.new()
	_roster_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_list.add_theme_constant_override("separation", 10)
	roster_scroll.add_content(_roster_list)


func _toggle_advanced_drawer() -> void:
	set_advanced_drawer_open(not _advanced_open)


func set_advanced_drawer_open(open_state: bool) -> void:
	_advanced_open = open_state
	if _adv_drawer != null:
		_adv_drawer.visible = _advanced_open
	if _btn_adv_toggle != null:
		_btn_adv_toggle.set_caption("ADVANCED NETWORK ⚙  ▾" if _advanced_open else "ADVANCED NETWORK ⚙  ▸")


func is_advanced_drawer_open() -> bool:
	return _advanced_open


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
	if _hero_code_lbl != null:
		_hero_code_lbl.text = code
	var invite_url := get_companion_invite_url()
	if _qr_view != null:
		_qr_view.set_payload(invite_url)
	if _qr_sub_lbl != null:
		_qr_sub_lbl.text = "Friends can join Party %s instantly on their phone and snap real objects straight into your city." % code
	if not _is_connected and not _is_connecting and _inline_status_lbl != null:
		if _using_cloud_env:
			_inline_status_lbl.text = "Cloud Gateway configured · Click Create / Join Party to go live."
		else:
			_inline_status_lbl.text = "Auto-discovered local network · Share code %s or scan QR to play together." % code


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
		_btn_copy.set_caption("COPIED %s" % code)
	_copy_feedback_timer = 1.8
	set_process(true)


func _on_copy_invite_link_pressed() -> void:
	DisplayServer.clipboard_set(get_companion_invite_url())
	if _btn_copy_link != null:
		_btn_copy_link.set_caption("INVITE LINK COPIED")
	_copy_link_feedback_timer = 1.8
	set_process(true)


func open_overlay(default_host: String = "", default_room: String = "", default_player: String = "") -> void:
	if not default_host.is_empty() and _server_input != null:
		var norm := _normalize_base_ws_url(default_host)
		# Upgrade bare localhost to LAN IP automatically when on Wi-Fi so QR codes work on phones!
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


func show_auth_error(reason: String = "Auth Failed — Check LAN Token") -> void:
	var msg := reason.strip_edges()
	if msg.is_empty():
		msg = "Auth Failed — Check LAN Token"
	_is_connected = false
	_is_connecting = false
	_status_text = "AUTH FAILED"
	set_advanced_drawer_open(true)
	if _auth_error_lbl != null:
		_auth_error_lbl.text = msg
	if _auth_error_panel != null:
		_auth_error_panel.visible = true
	if _inline_status_dot != null:
		_inline_status_dot.color = DS.SEM_DANGER
	if _inline_status_lbl != null:
		_inline_status_lbl.text = "Access token required — check Advanced Network below."
	if _status_lbl != null and _status_pill != null:
		_status_lbl.text = "AUTH FAILED"
		_status_lbl.add_theme_color_override("font_color", Color("#FECACA"))
		_status_pill.add_theme_stylebox_override("panel", UIKit.make_box(Color(0.45, 0.10, 0.12, 0.88), DS.SEM_DANGER, 1, DS.RADIUS_BADGE, 10, 4))
	DS.set_input_error(_token_input, true)
	if _btn_leave != null:
		_btn_leave.visible = false
	if _btn_join != null:
		_btn_join.set_caption("CREATE / JOIN PARTY")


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
		show_auth_error("Auth Failed — Check LAN Token")
		return

	if connected:
		clear_auth_error()

	var badge_txt := status_text.strip_edges().to_upper()
	if badge_txt.is_empty():
		badge_txt = ("LIVE · %s" % get_room_code()) if connected else "READY · SOLO"
	_status_text = badge_txt

	if _status_lbl != null and _status_pill != null:
		_status_lbl.text = badge_txt
		if connected:
			_status_lbl.add_theme_color_override("font_color", DS.SEM_GOOD)
			_status_pill.add_theme_stylebox_override("panel", UIKit.make_box(Color(0.08, 0.22, 0.16, 0.88), Color(DS.SEM_GOOD.r, DS.SEM_GOOD.g, DS.SEM_GOOD.b, 0.50), 1, DS.RADIUS_BADGE, 10, 4))
		else:
			_status_lbl.add_theme_color_override("font_color", DS.INK_SECONDARY)
			_status_pill.add_theme_stylebox_override("panel", UIKit.make_box(DS.SURFACE, DS.HAIRLINE, 1, DS.RADIUS_BADGE, 10, 4))

	if _inline_status_dot != null and _inline_status_lbl != null:
		if connected:
			_inline_status_dot.color = DS.SEM_GOOD
			_inline_status_lbl.text = "Connected to Fireteam %s · Live world & companion sync active." % get_room_code()
		elif _is_connecting:
			_inline_status_dot.color = DS.MODE_COURT
			_inline_status_lbl.text = "Connecting to Fireteam %s..." % get_room_code()
		elif raw_low.contains("offline") or raw_low.contains("disconnect") or raw_low.contains("failed"):
			_inline_status_dot.color = DS.MODE_COURT
			_inline_status_lbl.text = "Gateway unreachable · Start local server or pick cloud endpoint in Advanced Network."
		else:
			_inline_status_dot.color = DS.MODE_CITY
			_inline_status_lbl.text = "Ready · Click Create / Join Party to open Fireteam %s." % get_room_code()

	if _btn_leave != null:
		_btn_leave.visible = connected
	if _btn_join != null:
		_btn_join.set_caption("RECONNECT PARTY" if connected else "CREATE / JOIN PARTY")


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
		c.queue_free()

	var total_n: int = _peers.size()
	if _roster_count_lbl != null:
		_roster_count_lbl.text = "%d / 4 %s" % [total_n, "LIVE" if _is_connected else "LOCAL"]

	if _peers.is_empty():
		var empty_card := DS.DSCard.new().configure_card(DS.HAIRLINE, false, 16, 16)
		var empty_l := UIKit.make_body_label(
			"Your Fireteam is ready. Share your 4-letter code or QR invite so friends can explore, duel in Battle Courts, and summon Kaiju Raids together.",
			12,
			DS.INK_SECONDARY,
			"regular"
		)
		empty_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_card.body.add_child(empty_l)
		_roster_list.add_child(empty_card)
		return

	var has_remote: bool = false
	for raw_p in _peers:
		var p: Dictionary = raw_p if typeof(raw_p) == TYPE_DICTIONARY else {}
		var peer_id: String = String(p.get("player_id", p.get("peer_id", "")))
		var pname: String = String(p.get("player_name", p.get("name", "Trainer")))
		var species: String = String(p.get("species_name", p.get("display_name", "Kilnmug")))
		var species_id: String = String(p.get("species_id", "species_" + species.to_lower().replace(" ", "_")))
		var bp: Dictionary = p.get("blueprint", {}) if typeof(p.get("blueprint", null)) == TYPE_DICTIONARY else {}
		var bp_tax: Dictionary = bp.get("taxonomy", {}) if typeof(bp.get("taxonomy", null)) == TYPE_DICTIONARY else {}
		var mat_id: String = String(p.get("dominant_material", bp_tax.get("dominant_material", "ceramic_mineral")))
		var is_first: bool = bool(p.get("is_first_discovery", false))
		var is_self: bool = bool(p.get("is_self", false))
		var ping_ms: int = int(p.get("ping_ms", 0 if is_self else 14))
		var district_s: String = String(p.get("district", "")).strip_edges().to_upper()
		var status_s: String = String(p.get("status", "HOST" if is_self else "LIVE")).to_upper()
		var pal := UIKit.get_material_palette(mat_id)
		var accent_col: Color = DS.MODE_QUEST if is_self else DS.MODE_PVP
		if not is_self:
			has_remote = true

		# Destiny 2 Emblem Nameplate Card
		var card := DS.DSCard.new().configure_card(accent_col, false, 14, 12)
		card.name = "FireteamMemberCard_%s" % pname.replace(" ", "_")
		_roster_list.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card.body.add_child(row)

		# 1. Framed 3D Scanmon Portrait Medallion
		var p_frame := PanelContainer.new()
		p_frame.custom_minimum_size = Vector2(52.0, 52.0)
		p_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var rar_tier := ProgressionStoreCls.get_blueprint_rarity_tier(bp) if not bp.is_empty() else "uncommon"
		var rar_col := Color(String(ProgressionStoreCls.get_rarity_meta(rar_tier).get("color", "#39D99B")))
		p_frame.add_theme_stylebox_override("panel", UIKit.make_box(DS.BG_CANVAS, rar_col, 1, DS.RADIUS_SHARP, 2, 2))
		row.add_child(p_frame)

		var p_tex: Texture2D = _resolve_portrait(bp)
		if p_tex != null:
			var tr := TextureRect.new()
			tr.texture = p_tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(46.0, 46.0)
			p_frame.add_child(tr)
		else:
			var sil_box := Control.new()
			sil_box.custom_minimum_size = Vector2(46.0, 46.0)
			var mat_c: Color = pal.get("field", DS.SIGNAL)
			sil_box.draw.connect(func():
				UIKit.draw_species_silhouette(sil_box, species_id, sil_box.size * 0.5, 14.0, mat_c.lightened(0.20))
			)
			p_frame.add_child(sil_box)

		# 2. Emblem Identity Column (Name, Role/First-Discovery, Active Scanmon, Ping)
		var info_v := VBoxContainer.new()
		info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info_v.add_theme_constant_override("separation", 4)
		row.add_child(info_v)

		var top_line := HBoxContainer.new()
		top_line.add_theme_constant_override("separation", 8)
		info_v.add_child(top_line)

		var name_lbl := UIKit.make_body_label(pname + ("  (YOU)" if is_self else ""), 14, DS.INK_PRIMARY, "medium")
		top_line.add_child(name_lbl)

		if is_self:
			top_line.add_child(DS.make_mode_badge("LEADER" if _is_connected else "LOCAL", DS.MODE_COURT, 8))
		elif is_first:
			top_line.add_child(DS.make_mode_badge("★ 1ST DISCOVERY", DS.MODE_COURT, 8))

		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_line.add_child(spacer)

		var ping_txt: String
		if is_self:
			ping_txt = ("%s  ·  HOST" % district_s) if not district_s.is_empty() else "HOST · ONLINE"
		elif not district_s.is_empty():
			ping_txt = "%s  ·  %d MS" % [district_s, ping_ms]
		else:
			ping_txt = ("%d MS · %s" % [ping_ms, status_s]) if ping_ms > 0 else status_s
		var ping_col := DS.SEM_GOOD if (status_s == "LIVE" or status_s == "HOST") else DS.INK_MUTED
		top_line.add_child(UIKit.make_mono_label(ping_txt, 9, ping_col, true))

		var sp_line := UIKit.make_mono_label(
			"PARTNER · %s  ·  %s" % [species.to_upper(), String(pal.get("label", "SCANMON"))],
			9,
			DS.INK_SECONDARY,
			false
		)
		info_v.add_child(sp_line)

		# 3. Direct Fireteam Actions on Remote Peer Cards (`CHALLENGE PvP`, `SUMMON TO RAID`, `WARP TO FRIEND`)
		if not is_self:
			var act_row := HBoxContainer.new()
			act_row.add_theme_constant_override("separation", 6)
			card.body.add_child(act_row)

			var target_id: String = peer_id if not peer_id.is_empty() else pname.to_lower()
			var target_name: String = pname

			var btn_pvp := DS.make_button("CHALLENGE PvP", DS.DSButton.Kind.ACCENT, DS.SIGNAL, "", 30.0)
			btn_pvp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn_pvp.pressed.connect(func(): challenge_pvp_requested.emit(target_id, target_name))
			act_row.add_child(btn_pvp)

			var btn_raid := DS.make_button("SUMMON TO RAID", DS.DSButton.Kind.SECONDARY, DS.MODE_RAID, "", 30.0)
			btn_raid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn_raid.pressed.connect(func(): summon_raid_requested.emit(target_id, target_name))
			act_row.add_child(btn_raid)

			var btn_warp := DS.make_button("WARP TO FRIEND", DS.DSButton.Kind.SECONDARY, DS.MODE_CITY, "", 30.0)
			btn_warp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn_warp.pressed.connect(func(): warp_to_peer_requested.emit(target_id, target_name))
			act_row.add_child(btn_warp)

	# Helpful invite callout underneath solo leader card
	if not has_remote:
		var invite_tip := DS.DSCard.new().configure_card(DS.HAIRLINE, false, 14, 12)
		var tip_h := HBoxContainer.new()
		tip_h.add_theme_constant_override("separation", 12)
		invite_tip.body.add_child(tip_h)
		var tip_l := UIKit.make_body_label(
			"Waiting for Fireteam members · Friends who join with code %s or the QR card appear here with 1-click PvP, Raid Summon & Warp." % get_room_code(),
			11,
			DS.INK_MUTED,
			"regular"
		)
		tip_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tip_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip_h.add_child(tip_l)
		_roster_list.add_child(invite_tip)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _embedded_mode:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			close_requested.emit()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _copy_feedback_timer > 0.0:
		_copy_feedback_timer = maxf(0.0, _copy_feedback_timer - delta)
		if _copy_feedback_timer <= 0.0 and _btn_copy != null:
			_btn_copy.set_caption("COPY CODE")
	if _copy_link_feedback_timer > 0.0:
		_copy_link_feedback_timer = maxf(0.0, _copy_link_feedback_timer - delta)
		if _copy_link_feedback_timer <= 0.0 and _btn_copy_link != null:
			_btn_copy_link.set_caption("COPY INVITE LINK")
	if _copy_feedback_timer <= 0.0 and _copy_link_feedback_timer <= 0.0:
		set_process(false)
