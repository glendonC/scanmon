class_name TrainerCreatorScreen
extends Control
# ui-system: unified
## Trainer Studio on the unified UI system.
##
## The live 3D trainer and partner stand on a full-bleed colorway stage and stay the star. One docked
## `DS.PANEL` on the right holds the screen header, the callsign input (`DS.make_input`) and one option
## tile family for hair, outfit, colors, skin tone and camera finish: a neutral square tile, the color
## (when there is one) shown as content inside it, and selection as the signal wash plus underline.
## Pose previews are a compact DS tab bar in the stage caption plate at the top left, clear of the
## characters. Footer: Back and Save & play as DS buttons.

const DS = preload("res://ui/design_system.gd")
const TrainerCtrl = preload("res://combat/trainer_controller.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")

signal profile_confirmed(profile: Dictionary)
signal profile_changed(profile: Dictionary)
signal back_pressed

const PANEL_W: float = 472.0
const COMPACT_H: float = 760.0
const BASE_ORBIT_DIST: float = 3.96
const TEXT_TILE_H: float = 40.0
const SWATCH_TILE_H: float = 64.0
const SWATCH_TILE_H_COMPACT: float = 56.0
const SWATCH_PX: float = 24.0
const HUD_REASON: StringName = &"trainer_creator"
const POSES: Array = [["idle", "Idle"], ["toss", "Toss"], ["camera", "Camera"], ["cheer", "Cheer"]]
const STUDIO_3D: Dictionary = {"ambient": Color("#F5F2EC"), "key": Color("#FFF9F0"), "fill": Color("#DCEBFF"), "rim": Color("#FFFFFF"), "disc": Color("#EAE4D8"), "bezel": Color("#C69B4B"), "assemble": Color("#E4F1FF"), "toss": Color("#D95232"), "cheer": Color("#F2B138")}  # ds-allow: 3D studio lighting and material content


# =============================================================================
# Option tile: one family for every picker
# =============================================================================
class OptionTile extends Control:
	signal picked(key: String)

	var key: String = ""
	var caption: String = ""
	var has_swatch: bool = false
	var swatch_main: Color = DS.CLEAR
	var swatch_trim: Color = DS.CLEAR
	var selected: bool = false
	var _hovered: bool = false

	func configure_tile(p_key: String, p_caption: String, p_height: float, p_swatch: bool = false, p_main: Color = DS.CLEAR, p_trim: Color = DS.CLEAR) -> OptionTile:
		key = p_key
		caption = p_caption
		has_swatch = p_swatch
		swatch_main = p_main
		swatch_trim = p_trim
		custom_minimum_size = Vector2(48.0, p_height)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		focus_mode = Control.FOCUS_ALL
		tooltip_text = p_caption
		queue_redraw()
		return self

	func _ready() -> void:
		mouse_entered.connect(_set_hovered.bind(true))
		mouse_exited.connect(_set_hovered.bind(false))
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func set_selected(p_selected: bool) -> void:
		if selected != p_selected:
			selected = p_selected
			queue_redraw()

	func _set_hovered(h: bool) -> void:
		_hovered = h
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				picked.emit(key)
				accept_event()
		elif event.is_action_pressed("ui_accept"):
			picked.emit(key)
			accept_event()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var fill: Color = DS.mix_over(DS.PLATE_HI, DS.SIGNAL_WASH) if selected else DS.PLATE_HI
		var edge: Color = DS.HAIRLINE_HI if (selected or _hovered or has_focus()) else DS.HAIRLINE
		DS.draw_plate(self, r, fill, edge)
		var ink: Color = DS.INK if selected else DS.INK_2
		var text_w: float = maxf(8.0, size.x - 8.0)
		var shown := TrainerCreatorScreen.fit_text(caption, text_w)
		if has_swatch:
			# Label band at the bottom; the color square is centred in the space above it
			var band_y: float = size.y - 24.0
			var side: float = clampf(band_y - 12.0, 12.0, SWATCH_PX)
			var sq := Rect2(roundf((size.x - side) * 0.5), roundf(8.0 + (band_y - 12.0 - side) * 0.5), side, side)
			draw_rect(sq, swatch_main, true)
			if swatch_trim != swatch_main and swatch_trim.a > 0.0:
				var trim_h: float = roundf(side * 0.25)
				draw_rect(Rect2(sq.position.x, sq.end.y - trim_h, sq.size.x, trim_h), swatch_trim, true)
			draw_rect(sq, DS.HAIRLINE_HI, false, 1.0)
			DS.draw_text(self, Rect2(4.0, band_y, text_w, 20.0), shown, DS.Type.LABEL, ink, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			DS.draw_text(self, Rect2(4.0, 0.0, text_w, size.y), shown, DS.Type.LABEL, ink, HORIZONTAL_ALIGNMENT_CENTER)
		if selected:
			DS.draw_underline(self, r)


static func fit_text(text: String, max_w: float) -> String:
	## Trims a tile caption with "..." so it never runs past its tile.
	if DS.text_size(text, DS.Type.LABEL).x <= max_w:
		return text
	var t := text
	while t.length() > 1 and DS.text_size(t + "...", DS.Type.LABEL).x > max_w:
		t = t.left(t.length() - 1)
	return t.strip_edges() + "..."


static func nice_label(raw: String) -> String:
	return raw.to_lower().capitalize()


# =============================================================================
# State and node references
# =============================================================================

var _profile: Dictionary = TrainerCtrl.DEFAULT_PROFILE.duplicate(true)
var _partner_blueprint: Dictionary = {}
var _active_pose: String = "idle"
var _suppress_callsign_cb: bool = false
var _hud_hidden: bool = false

# Stage
var _stage_bg: ColorRect = null
var _stage_mat: ShaderMaterial = null
var _sub_container: SubViewportContainer = null
var _sub_viewport: SubViewport = null
var _studio_root: Node3D = null
var _turntable_root: Node3D = null
var _cam_pivot: Node3D = null
var _studio_camera: Camera3D = null
var _trainer_rig: Node3D = null
var _trainer_anim: AnimationPlayer = null
var _partner_driver: RigDriver = null
var _partner_shadow: MeshInstance3D = null
var _stage_plate: PanelContainer = null
var _stage_caption_lbl: Label = null
var _pose_tabs: DS.DSTabBar = null

# Orbit camera state
var _orbit_yaw: float = 0.26
var _orbit_pitch: float = -0.09
var _orbit_dist: float = 3.96
var _dragging_orbit: bool = false
var _pose_return_timer: float = 0.0

# Customizer panel
var _panel: PanelContainer = null
var _header: DS.DSScreenHeader = null
var _customizer_scroll: DS.FadedScroll = null
var _callsign_edit: LineEdit = null
var _hair_chips: Dictionary = {}
var _outfit_chips: Dictionary = {}
var _colorway_chips: Dictionary = {}
var _skin_swatches: Array[OptionTile] = []
var _scanner_chips: Dictionary = {}
var _btn_back: DS.DSButton = null
var _btn_done: DS.DSButton = null
var _panel_v: VBoxContainer = null
var _form_v: VBoxContainer = null
var _section_boxes: Array[VBoxContainer] = []
var _swatch_tiles: Array[OptionTile] = []

var _ui_built: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_ensure_ui_built()
	_sync_all_ui_and_3d(false)
	_apply_responsive_layout()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _ui_built:
		_apply_responsive_layout()
	elif what == NOTIFICATION_VISIBILITY_CHANGED:
		if _ui_built:
			_sync_creator_active_state()
		_sync_play_hud()
	elif what == NOTIFICATION_EXIT_TREE and _hud_hidden:
		_set_play_hud_hidden(false)


func _sync_creator_active_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	set_process(active)
	if _sub_viewport != null and is_instance_valid(_sub_viewport):
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _partner_driver != null and is_instance_valid(_partner_driver):
		_partner_driver.set_process(active)


func _apply_responsive_layout() -> void:
	## Short windows tighten the form so every picker fits without scrolling. A narrow stage pulls the
	## camera back so the pair stays clear of the caption plate.
	if not _ui_built:
		return
	var compact: bool = size.y > 100.0 and size.y < COMPACT_H
	if _panel_v != null:
		_panel_v.add_theme_constant_override("separation", DS.SPACE_MD if compact else DS.SPACE_LG)
	if _form_v != null:
		_form_v.add_theme_constant_override("separation", DS.SPACE_MD if compact else DS.SPACE_LG)
	for sec in _section_boxes:
		sec.add_theme_constant_override("separation", DS.SPACE_XS if compact else DS.SPACE_SM)
	for t in _swatch_tiles:
		t.custom_minimum_size.y = SWATCH_TILE_H_COMPACT if compact else SWATCH_TILE_H
	if size.y > 100.0:
		var stage_w: float = maxf(1.0, size.x - PANEL_W - float(DS.MARGIN))
		_orbit_dist = BASE_ORBIT_DIST * clampf(1.3 / (stage_w / size.y), 1.0, 1.3)
		_sync_camera_transform()


func _sync_play_hud() -> void:
	## CONTRACTS C4: the studio is a full screen, so the Play HUD steps away while it is up.
	var want_hidden: bool = visible and is_inside_tree()
	if want_hidden != _hud_hidden:
		_set_play_hud_hidden(want_hidden)


func _set_play_hud_hidden(hidden: bool) -> void:
	_hud_hidden = hidden
	var owner_node: Node = get_parent()
	while owner_node != null and not owner_node.has_method("set_play_hud_visible"):
		owner_node = owner_node.get_parent()
	if owner_node != null:
		owner_node.call("set_play_hud_visible", not hidden, HUD_REASON)


func _process(delta: float) -> void:
	if not visible:
		return
	if _pose_return_timer > 0.0:
		_pose_return_timer = maxf(0.0, _pose_return_timer - delta)
		if _pose_return_timer <= 0.0 and _active_pose != "camera":
			_play_trainer_pose_clip("Idle", 0.20)
			_set_active_pose_chip("idle")


# =============================================================================
# Public API
# =============================================================================

func open_creator(profile: Dictionary = {}, partner_blueprint: Dictionary = {}) -> void:
	_ensure_ui_built()
	_profile = TrainerCtrl.sanitize_profile(profile)
	if not partner_blueprint.is_empty():
		_partner_blueprint = partner_blueprint.duplicate(true)
	elif _partner_blueprint.is_empty():
		var defaults := Assembler.load_golden_blueprints()
		if not defaults.is_empty():
			_partner_blueprint = (defaults[0] as Dictionary).duplicate(true)

	_mount_partner_scanmon(_partner_blueprint)
	_sync_all_ui_and_3d(false)
	preview_pose("idle")
	visible = true


func get_current_profile() -> Dictionary:
	return _profile.duplicate(true)


func select_hair(id: String) -> void:
	_ensure_ui_built()
	_profile["hair_style"] = TrainerCtrl._resolve_hair_id(id)
	_sync_all_ui_and_3d(true)


func select_outfit(id: String) -> void:
	_ensure_ui_built()
	_profile["outfit_style"] = TrainerCtrl._resolve_outfit_id(id)
	_sync_all_ui_and_3d(true)


func select_colorway(id: String) -> void:
	_ensure_ui_built()
	_profile["colorway_id"] = TrainerCtrl._resolve_colorway_id(id)
	_sync_all_ui_and_3d(true)


func select_skin_tone(idx: int) -> void:
	_ensure_ui_built()
	_profile["skin_tone_idx"] = clampi(idx, 0, TrainerCtrl.SKIN_TONES.size() - 1)
	_sync_all_ui_and_3d(true)


func select_scanner_finish(id: String) -> void:
	_ensure_ui_built()
	_profile["scanner_finish"] = TrainerCtrl._resolve_scanner_id(id)
	_sync_all_ui_and_3d(true)


func set_callsign(text: String) -> void:
	_ensure_ui_built()
	var cleaned: String = text.strip_edges().left(20)
	if cleaned.is_empty():
		cleaned = "GLENDON"
	_profile["callsign"] = cleaned
	if _callsign_edit != null and _callsign_edit.text != cleaned:
		_suppress_callsign_cb = true
		_callsign_edit.text = cleaned
		_suppress_callsign_cb = false
	_refresh_stage_caption()
	profile_changed.emit(get_current_profile())


func set_studio_orbit(yaw: float, pitch: float) -> void:
	_ensure_ui_built()
	_orbit_yaw = yaw
	_orbit_pitch = clampf(pitch, -0.45, 0.18)
	_sync_camera_transform()


func get_studio_orbit() -> Vector2:
	return Vector2(_orbit_yaw, _orbit_pitch)


func preview_pose(pose_key: String) -> void:
	_ensure_ui_built()
	var norm := pose_key.strip_edges().to_lower()
	_set_active_pose_chip(norm)
	match norm:
		"toss":
			_play_trainer_pose_clip("Toss_Deploy", 0.08, true)
			_pose_return_timer = 1.45
			if _partner_driver != null and is_instance_valid(_partner_driver):
				_partner_driver.trigger_studio_showcase("pet", STUDIO_3D["toss"] as Color)
		"camera":
			_play_trainer_pose_clip("Camera_Aim", 0.12, false)
			_pose_return_timer = 0.0
		"cheer":
			_play_trainer_pose_clip("Cheer", 0.08, true)
			_pose_return_timer = 1.75
			if _partner_driver != null and is_instance_valid(_partner_driver):
				_partner_driver.trigger_studio_showcase("pet", STUDIO_3D["cheer"] as Color)
		_:
			_play_trainer_pose_clip("Idle", 0.14, false)
			_pose_return_timer = 0.0


func has_raw_primitives() -> bool:
	return TrainerCtrl.subtree_has_raw_primitives(self)


# =============================================================================
# UI construction: full-bleed stage, docked customizer panel
# =============================================================================

func _ensure_ui_built() -> void:
	if _ui_built:
		return
	_ui_built = true
	DS.ensure_fonts()

	# Full-bleed colorway stage behind everything
	_stage_bg = ColorRect.new()
	_stage_bg.name = "StageTonalBackdrop"
	_stage_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grad_sh := Shader.new()
	grad_sh.code = """shader_type canvas_item;
uniform vec3 col_top : source_color;
uniform vec3 col_bot : source_color;
uniform float stage_frac = 0.64;
void fragment() {
	vec3 grad = mix(col_top, col_bot, smoothstep(0.0, 1.0, UV.y));
	vec2 d = (UV - vec2(stage_frac * 0.5, 0.42)) * vec2(1.6, 1.0);
	float r = length(d);
	float key_glow = exp(-r * r * 3.1) * 0.14;
	float edge_vig = smoothstep(0.46, 1.25, r) * 0.12;
	COLOR = vec4(grad + vec3(key_glow) - vec3(edge_vig), 1.0);
}
"""
	_stage_mat = ShaderMaterial.new()
	_stage_mat.shader = grad_sh
	_stage_bg.material = _stage_mat
	add_child(_stage_bg)

	# 3D studio fills the stage area left of the panel so the pair stays centred in view
	_sub_container = SubViewportContainer.new()
	_sub_container.name = "TrainerStudioViewportContainer"
	_sub_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sub_container.offset_right = -(PANEL_W + float(DS.MARGIN))
	_sub_container.stretch = true
	_sub_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_sub_container.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_sub_container.gui_input.connect(_on_stage_gui_input)
	add_child(_sub_container)

	_sub_viewport = SubViewport.new()
	_sub_viewport.name = "TrainerStudioSubViewport"
	_sub_viewport.own_world_3d = true
	_sub_viewport.transparent_bg = true
	_sub_viewport.msaa_3d = Viewport.MSAA_4X
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	_sub_container.add_child(_sub_viewport)
	if _sub_viewport.world_3d != null:
		PhysicsServer3D.space_set_active(_sub_viewport.world_3d.space, false)

	_setup_studio_world()

	# Stage caption plate (top left): who and which colorway, pose previews, the drag hint
	_stage_plate = DS.make_plate(DS.PANEL, DS.SPACE_LG, DS.SPACE_MD)
	_stage_plate.name = "StageTopCaption"
	_stage_plate.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_stage_plate.position = Vector2(float(DS.MARGIN), float(DS.MARGIN))
	add_child(_stage_plate)
	var cap_v := DS.make_col(DS.SPACE_SM)
	_stage_plate.add_child(cap_v)
	cap_v.add_child(DS.make_label("Preview", DS.Type.CAPTION, DS.INK_3))
	_stage_caption_lbl = DS.make_label("GLENDON · SoHo Terracotta", DS.Type.HEADING, DS.INK)
	_stage_caption_lbl.name = "StageCaptionLabel"
	cap_v.add_child(_stage_caption_lbl)
	var pose_tabs_def: Array[Dictionary] = []
	for pose_pair in POSES:
		pose_tabs_def.append({"id": String(pose_pair[0]), "label": String(pose_pair[1])})
	_pose_tabs = DS.DSTabBar.new().configure_tabs(pose_tabs_def, "idle", DS.SIGNAL, true)
	_pose_tabs.name = "PosePreviewTabs"
	_pose_tabs.tab_selected.connect(preview_pose)
	cap_v.add_child(_pose_tabs)
	cap_v.add_child(DS.make_label("Drag the stage to rotate", DS.Type.CAPTION, DS.INK_3))

	# Docked customizer panel
	_panel = DS.make_panel(DS.SPACE_XL)
	_panel.name = "CreatorCustomizerPanel"
	_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_panel.offset_left = -float(DS.MARGIN) - PANEL_W
	_panel.offset_right = -float(DS.MARGIN)
	_panel.offset_top = float(DS.MARGIN)
	_panel.offset_bottom = -float(DS.MARGIN)
	add_child(_panel)

	var panel_v := DS.make_col(DS.SPACE_LG)
	panel_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(panel_v)
	_panel_v = panel_v

	_header = DS.make_screen_header("Trainer Studio", "Appearance", "")
	_header.name = "TrainerStudioHeader"
	panel_v.add_child(_header)

	_customizer_scroll = DS.make_faded_scroll(DS.PANEL, float(DS.SPACE_XL))
	_customizer_scroll.name = "CustomizerScroll"
	_customizer_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_customizer_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel_v.add_child(_customizer_scroll)

	var form_v := DS.make_col(DS.SPACE_LG)
	form_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_customizer_scroll.add_content(form_v)
	_form_v = form_v

	var cs_sec := _make_section_box(form_v, "Callsign")
	_callsign_edit = DS.make_input("", "Enter callsign", 20, false)
	_callsign_edit.name = "CallsignLineEdit"
	_callsign_edit.text_changed.connect(_on_callsign_text_changed)
	cs_sec.add_child(_callsign_edit)

	var hair_grid := _make_tile_grid(_make_section_box(form_v, "Hair"), 5)
	for h_id in TrainerCtrl.HAIR_ORDER:
		var tile := OptionTile.new().configure_tile(h_id, nice_label(String(TrainerCtrl.HAIR_LABELS[h_id])), TEXT_TILE_H)
		tile.name = "HairChip_%s" % h_id
		tile.picked.connect(select_hair)
		hair_grid.add_child(tile)
		_hair_chips[h_id] = tile

	var outfit_grid := _make_tile_grid(_make_section_box(form_v, "Outfit"), 5)
	for o_id in TrainerCtrl.OUTFIT_ORDER:
		var tile := OptionTile.new().configure_tile(o_id, nice_label(String(TrainerCtrl.OUTFIT_LABELS[o_id])), TEXT_TILE_H)
		tile.name = "OutfitChip_%s" % o_id
		tile.picked.connect(select_outfit)
		outfit_grid.add_child(tile)
		_outfit_chips[o_id] = tile

	var cw_grid := _make_tile_grid(_make_section_box(form_v, "Colors"), 5)
	for cw_id in TrainerCtrl.COLORWAY_ORDER:
		var cw: Dictionary = TrainerCtrl.COLORWAYS[cw_id]
		var tile := OptionTile.new().configure_tile(cw_id, nice_label(String(cw["short"])), SWATCH_TILE_H, true,
			cw["jacket_primary"] as Color, cw["jacket_accent"] as Color)
		tile.tooltip_text = String(cw["label"])
		tile.name = "ColorwayChip_%s" % cw_id
		tile.picked.connect(select_colorway)
		cw_grid.add_child(tile)
		_colorway_chips[cw_id] = tile
		_swatch_tiles.append(tile)

	var skin_grid := _make_tile_grid(_make_section_box(form_v, "Skin tone"), 4)
	for s_idx in range(TrainerCtrl.SKIN_TONES.size()):
		var st: Dictionary = TrainerCtrl.SKIN_TONES[s_idx]
		var words := String(st["label"]).split(" ")
		var tile := OptionTile.new().configure_tile(str(s_idx), words[words.size() - 1], SWATCH_TILE_H, true,
			st["color"] as Color, st["color"] as Color)
		tile.tooltip_text = String(st["label"])
		tile.name = "SkinSwatch_%d" % s_idx
		var idx_cap: int = s_idx
		tile.picked.connect(func(_k: String): select_skin_tone(idx_cap))
		skin_grid.add_child(tile)
		_skin_swatches.append(tile)
		_swatch_tiles.append(tile)

	var sc_grid := _make_tile_grid(_make_section_box(form_v, "Camera finish"), 3)
	for sc_id in TrainerCtrl.SCANNER_ORDER:
		var sc: Dictionary = TrainerCtrl.SCANNER_FINISHES[sc_id]
		var tile := OptionTile.new().configure_tile(sc_id, nice_label(String(sc["short"])), SWATCH_TILE_H, true,
			sc["body_color"] as Color, sc["accent_color"] as Color)
		tile.tooltip_text = String(sc["label"])
		tile.name = "ScannerChip_%s" % sc_id
		tile.picked.connect(select_scanner_finish)
		sc_grid.add_child(tile)
		_scanner_chips[sc_id] = tile
		_swatch_tiles.append(tile)

	panel_v.add_child(DS.make_hairline(true))
	var btn_row := DS.make_row(DS.SPACE_SM)
	btn_row.name = "CreatorActionBar"
	panel_v.add_child(btn_row)
	_btn_back = DS.make_button("Back", DS.DSButton.Kind.SECONDARY)
	_btn_back.name = "BtnCreatorBack"
	_btn_back.custom_minimum_size.x = 112.0
	_btn_back.pressed.connect(func(): back_pressed.emit())
	btn_row.add_child(_btn_back)
	_btn_done = DS.make_button("Save & play", DS.DSButton.Kind.PRIMARY)
	_btn_done.name = "BtnCreatorDone"
	_btn_done.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_done.pressed.connect(func(): profile_confirmed.emit(get_current_profile()))
	btn_row.add_child(_btn_done)


func _make_section_box(parent: Control, heading: String) -> VBoxContainer:
	var sec := DS.make_col(DS.SPACE_SM)
	sec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sec.add_child(DS.make_label(heading, DS.Type.CAPTION, DS.INK_3))
	parent.add_child(sec)
	_section_boxes.append(sec)
	return sec


func _make_tile_grid(parent: Control, columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", DS.SPACE_SM)
	grid.add_theme_constant_override("v_separation", DS.SPACE_SM)
	parent.add_child(grid)
	return grid


# =============================================================================
# Isolated 3D SubViewport studio world (no raw Godot primitives)
# =============================================================================

func _setup_studio_world() -> void:
	_studio_root = Node3D.new()
	_studio_root.name = "TrainerCreator3DRoot"
	_sub_viewport.add_child(_studio_root)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = DS.CLEAR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = STUDIO_3D["ambient"] as Color
	env.ambient_light_energy = 0.78
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	_studio_root.add_child(we)

	var key_light := DirectionalLight3D.new()
	key_light.name = "StudioKeyLight"
	key_light.light_color = STUDIO_3D["key"] as Color
	key_light.light_energy = 1.65
	key_light.shadow_enabled = true
	key_light.rotation_degrees = Vector3(-34.0, 36.0, 0.0)
	_studio_root.add_child(key_light)

	var fill_light := DirectionalLight3D.new()
	fill_light.name = "StudioFillLight"
	fill_light.light_color = STUDIO_3D["fill"] as Color
	fill_light.light_energy = 0.56
	fill_light.rotation_degrees = Vector3(-16.0, -110.0, 0.0)
	_studio_root.add_child(fill_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.name = "StudioRimLight"
	rim_light.light_color = STUDIO_3D["rim"] as Color
	rim_light.light_energy = 1.15
	rim_light.rotation_degrees = Vector3(-18.0, 155.0, 0.0)
	_studio_root.add_child(rim_light)

	_turntable_root = Node3D.new()
	_turntable_root.name = "ArchitecturalTurntable"
	_studio_root.add_child(_turntable_root)

	# Clean architectural turntable disc (100% procedural ArrayMesh, 0 raw primitives!)
	var disc_mi := MeshInstance3D.new()
	disc_mi.name = "TurntableDiscMesh"
	disc_mi.mesh = _build_turntable_disc_mesh(1.38, 0.065, 48)
	var disc_mat := StandardMaterial3D.new()
	disc_mat.albedo_color = STUDIO_3D["disc"] as Color
	disc_mat.roughness = 0.55
	disc_mat.metallic = 0.04
	disc_mi.material_override = disc_mat
	disc_mi.position = Vector3(0.0, -0.065, 0.0)
	_turntable_root.add_child(disc_mi)

	# Outer hairline Leica brass calibration bezel around turntable
	var bezel_mi := MeshInstance3D.new()
	bezel_mi.name = "TurntableBrassBezel"
	bezel_mi.mesh = TrainerCtrl.build_aperture_ring_mesh(1.34, 1.39, 48, 0.012)
	var bezel_mat := StandardMaterial3D.new()
	bezel_mat.albedo_color = STUDIO_3D["bezel"] as Color
	bezel_mat.metallic = 0.78
	bezel_mat.roughness = 0.28
	bezel_mi.material_override = bezel_mat
	bezel_mi.position = Vector3(0.0, 0.004, 0.0)
	_turntable_root.add_child(bezel_mi)

	# Grounded soft contact shadow under Trainer
	var trainer_shadow := MeshInstance3D.new()
	trainer_shadow.name = "TrainerStudioContactShadow"
	trainer_shadow.mesh = TrainerCtrl.build_contact_shadow_mesh(0.46, 0.38, 24)
	trainer_shadow.material_override = TrainerCtrl.build_contact_shadow_material()
	trainer_shadow.position = Vector3(-0.32, 0.008, 0.0)
	trainer_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_turntable_root.add_child(trainer_shadow)

	# Live Hero Trainer GLB
	_trainer_rig = TrainerCtrl.instantiate_trainer_rig()
	if _trainer_rig != null:
		_trainer_rig.position = Vector3(-0.32, 0.0, 0.0)
		_trainer_rig.rotation.y = 0.16
		_turntable_root.add_child(_trainer_rig)
		_trainer_anim = TrainerCtrl._find_animation_player(_trainer_rig)
		_play_trainer_pose_clip("Idle", 0.0, false)

	# Partner Scanmon Contact Shadow
	_partner_shadow = MeshInstance3D.new()
	_partner_shadow.name = "PartnerStudioContactShadow"
	_partner_shadow.mesh = TrainerCtrl.build_contact_shadow_mesh(0.42, 0.38, 22)
	_partner_shadow.material_override = TrainerCtrl.build_contact_shadow_material()
	_partner_shadow.position = Vector3(0.64, 0.008, 0.14)
	_partner_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_partner_shadow.visible = false
	_turntable_root.add_child(_partner_shadow)

	# Orbit Camera Rig framing both 1.72m Trainer and partner Scanmon
	_cam_pivot = Node3D.new()
	_cam_pivot.name = "CreatorCameraPivot"
	_cam_pivot.position = Vector3(0.06, 0.90, 0.0)
	_studio_root.add_child(_cam_pivot)

	_studio_camera = Camera3D.new()
	_studio_camera.name = "CreatorStudioCamera"
	_studio_camera.fov = 34.0
	_studio_camera.near = 0.05
	_studio_camera.far = 30.0
	_studio_camera.position = Vector3(0.0, 0.0, _orbit_dist)
	_studio_camera.current = true
	_cam_pivot.add_child(_studio_camera)
	_sync_camera_transform()


static func _build_turntable_disc_mesh(radius: float, height: float, segments: int = 48) -> ArrayMesh:
	## Clean beveled architectural disc (100% ArrayMesh, ZERO CylinderMesh/BoxMesh primitives!).
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var indices := PackedInt32Array()

	var step: float = TAU / float(segments)

	# Top cap center (index 0)
	verts.append(Vector3(0.0, height, 0.0))
	norms.append(Vector3.UP)
	# Top cap ring (indices 1..segments)
	for i in range(segments):
		var a: float = float(i) * step
		verts.append(Vector3(cos(a) * radius, height, sin(a) * radius))
		norms.append(Vector3.UP)
	for i in range(segments):
		var n_i: int = (i + 1) % segments
		indices.append(0)
		indices.append(1 + i)
		indices.append(1 + n_i)

	# Side bevel wall
	var side_base: int = verts.size()
	for i in range(segments + 1):
		var a: float = float(i % segments) * step
		var ca: float = cos(a)
		var sa: float = sin(a)
		var nrm := Vector3(ca, 0.12, sa).normalized()
		verts.append(Vector3(ca * radius, height, sa * radius))
		norms.append(nrm)
		verts.append(Vector3(ca * (radius * 1.02), 0.0, sa * (radius * 1.02)))
		norms.append(nrm)

	for i in range(segments):
		var b: int = side_base + i * 2
		indices.append(b)
		indices.append(b + 1)
		indices.append(b + 2)
		indices.append(b + 1)
		indices.append(b + 3)
		indices.append(b + 2)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _mount_partner_scanmon(bp: Dictionary) -> void:
	if _partner_driver != null and is_instance_valid(_partner_driver):
		if _partner_driver.get_parent() != null:
			_partner_driver.get_parent().remove_child(_partner_driver)
		_partner_driver.free()
		_partner_driver = null

	if bp.is_empty() or _turntable_root == null:
		if _partner_shadow != null:
			_partner_shadow.visible = false
		return

	var drv := Assembler.assemble_creature(bp, STUDIO_3D["assemble"] as Color)
	if drv == null:
		if _partner_shadow != null:
			_partner_shadow.visible = false
		return

	_partner_driver = drv
	_partner_driver.studio_alive_mode = true
	_partner_driver.position = Vector3(0.64, 0.0, 0.14)
	_partner_driver.rotation.y = -0.22
	_turntable_root.add_child(_partner_driver)
	if _partner_shadow != null:
		_partner_shadow.visible = true


# =============================================================================
# Sync helpers and input handlers
# =============================================================================

func _sync_all_ui_and_3d(emit_change: bool) -> void:
	var hair_id: String = String(_profile.get("hair_style", "waves"))
	var outfit_id: String = String(_profile.get("outfit_style", "parka"))
	var cw_id: String = String(_profile.get("colorway_id", "soho_terracotta"))
	var skin_idx: int = int(_profile.get("skin_tone_idx", 1))
	var sc_id: String = String(_profile.get("scanner_finish", "leica_silver"))
	var callsign_str: String = String(_profile.get("callsign", "GLENDON"))

	if _callsign_edit != null and _callsign_edit.text != callsign_str:
		_suppress_callsign_cb = true
		_callsign_edit.text = callsign_str
		_suppress_callsign_cb = false

	for k in _hair_chips.keys():
		(_hair_chips[k] as OptionTile).set_selected(String(k) == hair_id)
	for k in _outfit_chips.keys():
		(_outfit_chips[k] as OptionTile).set_selected(String(k) == outfit_id)
	for k in _colorway_chips.keys():
		(_colorway_chips[k] as OptionTile).set_selected(String(k) == cw_id)
	for i in range(_skin_swatches.size()):
		_skin_swatches[i].set_selected(i == skin_idx)
	for k in _scanner_chips.keys():
		(_scanner_chips[k] as OptionTile).set_selected(String(k) == sc_id)

	if _trainer_rig != null and is_instance_valid(_trainer_rig):
		TrainerCtrl.apply_trainer_appearance(_trainer_rig, _profile)

	if _stage_mat != null and TrainerCtrl.COLORWAYS.has(cw_id):
		var cw: Dictionary = TrainerCtrl.COLORWAYS[cw_id]
		_stage_mat.set_shader_parameter("col_top", cw["stage_top"] as Color)
		_stage_mat.set_shader_parameter("col_bot", cw["stage_bot"] as Color)

	_refresh_stage_caption()

	if emit_change:
		profile_changed.emit(get_current_profile())


func _refresh_stage_caption() -> void:
	if _stage_caption_lbl == null:
		return
	var cs: String = String(_profile.get("callsign", "GLENDON")).to_upper()
	var cw_id: String = String(_profile.get("colorway_id", "soho_terracotta"))
	var cw_lbl: String = String(TrainerCtrl.COLORWAYS.get(cw_id, {}).get("label", "SoHo Terracotta"))
	_stage_caption_lbl.text = "%s · %s" % [cs, cw_lbl]


func _set_active_pose_chip(pose_key: String) -> void:
	_active_pose = pose_key
	if _pose_tabs != null:
		_pose_tabs.set_active_tab(pose_key)


func _play_trainer_pose_clip(clip_name: String, blend_s: float = 0.12, force_restart: bool = false) -> void:
	if _trainer_anim == null or not is_instance_valid(_trainer_anim):
		return
	if not _trainer_anim.has_animation(clip_name):
		return
	if force_restart:
		_trainer_anim.stop()
	_trainer_anim.play(clip_name, blend_s)


func _sync_camera_transform() -> void:
	if _cam_pivot == null or _studio_camera == null:
		return
	_cam_pivot.rotation = Vector3(_orbit_pitch, _orbit_yaw, 0.0)
	_studio_camera.position = Vector3(0.0, 0.0, _orbit_dist)


func _on_callsign_text_changed(new_text: String) -> void:
	if _suppress_callsign_cb:
		return
	var cleaned := new_text.strip_edges().left(20)
	if not cleaned.is_empty():
		_profile["callsign"] = cleaned
		_refresh_stage_caption()
		profile_changed.emit(get_current_profile())


func _on_stage_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging_orbit = mb.pressed
			accept_event()
	elif event is InputEventMouseMotion and _dragging_orbit:
		var mm := event as InputEventMouseMotion
		_orbit_yaw -= mm.relative.x * 0.0085
		_orbit_pitch = clampf(_orbit_pitch - mm.relative.y * 0.0055, -0.45, 0.18)
		_sync_camera_transform()
		accept_event()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_orbit_yaw -= sd.relative.x * 0.0085
		_orbit_pitch = clampf(_orbit_pitch - sd.relative.y * 0.0055, -0.45, 0.18)
		_sync_camera_transform()
		accept_event()
