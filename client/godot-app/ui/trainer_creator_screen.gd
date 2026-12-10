class_name TrainerCreatorScreen
extends Control
## Sleek Editorial Leica Character Creator Screen ().
##
## Matches the UI design system & Studio's 64% / 36% editorial split:
##   - Left 64%: Live sunlit tonal 3D SubViewport studio turntable (`ArrayMesh` disc, ZERO
##     raw primitives!) displaying your live `hero_trainer.glb` Scout standing beside your
##     lead partner Scanmon (`Pipeline3BAssembler.assemble_creature()`), drag-to-orbit camera,
##     and 1-click pose previews (`IDLE`, `TOSS`, `CAMERA`, `CHEER`).
##   - Right 36%: Warm `#F6F3EC` alabaster parchment editorial drawer with QOVES two-tone
##     header (`Scout Identity`), hairline Callsign field, 5 Hair styles, 5 Outfit silhouettes,
##     5 City Editorial Colorways with color dot chips, 4 Skin Tone circles, 3 Leica Scanner
##     finishes, and pinned `BACK` / `DONE · ENTER WORLD` Signal Terracotta CTA.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const TrainerCtrl = preload("res://combat/trainer_controller.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")

signal profile_confirmed(profile: Dictionary)
signal profile_changed(profile: Dictionary)
signal back_pressed


# =============================================================================
# Inner Control 1: Unified v6 Swiss-Architectural Selector Chip
# =============================================================================
class EditorialChip extends Control:
	signal chip_selected(key: String)

	var chip_key: String = ""
	var label_text: String = ""
	var selected: bool = false
	var has_swatch: bool = false
	var primary_swatch: Color = Color("#C85A3A")
	var accent_swatch: Color = Color("#EDE6DA")
	var dark_style: bool = false
	var cta_style: bool = false

	var _hovered: bool = false
	var _pressed: bool = false

	func configure_chip(
		p_key: String,
		p_label: String,
		p_has_swatch: bool = false,
		p_prim: Color = Color.WHITE,
		p_acc: Color = Color.WHITE,
		p_dark: bool = false,
		p_cta: bool = false
	) -> void:
		chip_key = p_key
		label_text = p_label
		has_swatch = p_has_swatch
		primary_swatch = p_prim
		accent_swatch = p_acc
		dark_style = p_dark
		cta_style = p_cta
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var mono := UIKit.font_mono_med()
		var tw: float = mono.get_string_size(label_text.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var min_w: float = tw + (36.0 if has_swatch else 22.0)
		custom_minimum_size = Vector2(maxf(min_w, 60.0), 30.0 if not cta_style else 36.0)
		queue_redraw()

	func set_selected(is_sel: bool) -> void:
		if selected != is_sel:
			selected = is_sel
			queue_redraw()

	func _ready() -> void:
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			_pressed = false
			queue_redraw()
		)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_pressed = true
					queue_redraw()
					accept_event()
				else:
					var fire := _pressed and Rect2(Vector2.ZERO, size).has_point(mb.position)
					_pressed = false
					queue_redraw()
					if fire:
						chip_selected.emit(chip_key)
					accept_event()

	func _draw() -> void:
		if size.x < 24.0 or size.y < 16.0:
			return
		var inset: float = 1.0 if _pressed else 0.0
		var r := Rect2(Vector2(inset, inset), size - Vector2(inset * 2.0, inset * 2.0))

		var bg: Color
		var border: Color
		var fg: Color

		if cta_style:
			bg = Color.WHITE if _hovered else DS.INK_PRIMARY
			border = bg
			fg = DS.BG_CANVAS
		elif dark_style:
			if selected:
				bg = DS.INK_PRIMARY
				border = DS.INK_PRIMARY
				fg = DS.BG_CANVAS
			else:
				bg = DS.SURFACE_HI if _hovered else Color(0, 0, 0, 0)
				border = DS.HAIRLINE if _hovered else Color(0, 0, 0, 0)
				fg = DS.INK_PRIMARY if _hovered else DS.INK_SECONDARY
		else:
			if selected:
				bg = DS.INK_PRIMARY
				border = DS.INK_PRIMARY
				fg = DS.BG_CANVAS
			else:
				bg = DS.SURFACE_HI if _hovered else DS.SURFACE
				border = DS.HAIRLINE_HI if _hovered else DS.HAIRLINE
				fg = DS.INK_PRIMARY if _hovered else DS.INK_SECONDARY

		DS.draw_plate(self, r, bg, border, DS.RADIUS_SHARP, 1.0)

		var mono := UIKit.font_mono_med()
		var txt := label_text.to_upper()
		var font_sz: int = 10 if not cta_style else 11
		var tw: float = mono.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, font_sz).x
		var cy: float = r.position.y + r.size.y * 0.5
		var base_y: float = cy + (mono.get_ascent(font_sz) - mono.get_descent(font_sz)) * 0.5 - 0.5

		if has_swatch:
			var total_w: float = 14.0 + 7.0 + tw
			var start_x: float = r.position.x + maxf(8.0, (r.size.x - total_w) * 0.5)
			var dot_c := Vector2(start_x + 6.5, cy)
			draw_circle(dot_c, 5.5, primary_swatch)
			draw_circle(dot_c + Vector2(2.0, 2.0), 2.2, accent_swatch)
			draw_arc(dot_c, 5.8, 0.0, TAU, 20, Color(0.05, 0.06, 0.08, 0.45) if selected else Color(1.0, 1.0, 1.0, 0.30), 1.0, true)
			draw_string(mono, Vector2(start_x + 19.0, base_y), txt, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 24.0, font_sz, fg)
		else:
			var tx: float = r.position.x + (r.size.x - tw) * 0.5
			draw_string(mono, Vector2(tx, base_y), txt, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 14.0, font_sz, fg)


# =============================================================================
# Inner Control 3: Circular Skin Tone Swatch Button
# =============================================================================
class SkinToneSwatch extends Control:
	signal tone_selected(idx: int)

	var tone_idx: int = 0
	var tone_color: Color = Color("#D59F76")
	var tone_label: String = "Golden Honey"
	var selected: bool = false
	var _hovered: bool = false

	func configure_tone(p_idx: int, p_color: Color, p_label: String) -> void:
		tone_idx = p_idx
		tone_color = p_color
		tone_label = p_label
		tooltip_text = p_label
		custom_minimum_size = Vector2(32.0, 32.0)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		queue_redraw()

	func set_selected(is_sel: bool) -> void:
		if selected != is_sel:
			selected = is_sel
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
				tone_selected.emit(tone_idx)
				accept_event()

	func _draw() -> void:
		var c := size * 0.5
		var r: float = minf(size.x, size.y) * 0.36
		if selected:
			draw_arc(c, r + 4.0, 0.0, TAU, 28, UIKit.V4_INK_PRIMARY, 2.0, true)
		elif _hovered:
			draw_arc(c, r + 3.4, 0.0, TAU, 28, UIKit.V4_HAIRLINE_HI, 1.3, true)
		draw_circle(c, r, tone_color)
		draw_arc(c, r, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.26), 1.0, true)


# =============================================================================
# State & Node References
# =============================================================================

var _profile: Dictionary = TrainerCtrl.DEFAULT_PROFILE.duplicate(true)
var _partner_blueprint: Dictionary = {}
var _active_pose: String = "idle"
var _suppress_callsign_cb: bool = false

# Left 64% Studio Stage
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
var _stage_caption_lbl: Label = null
var _pose_chips: Dictionary = {}

# Orbit Camera State
var _orbit_yaw: float = 0.26
var _orbit_pitch: float = -0.09
var _orbit_dist: float = 3.96
var _dragging_orbit: bool = false
var _pose_return_timer: float = 0.0

# Right 36% Editorial Drawer Controls
var _right_drawer: PanelContainer = null
var _drawer_v: VBoxContainer = null
var _customizer_scroll: UIKit.FadedScrollContainer = null
var _form_v: VBoxContainer = null
var _section_boxes: Array[VBoxContainer] = []
var _two_tone_hdr: RichTextLabel = null
var _callsign_edit: LineEdit = null
var _hair_chips: Dictionary = {}
var _outfit_chips: Dictionary = {}
var _colorway_chips: Dictionary = {}
var _skin_swatches: Array[SkinToneSwatch] = []
var _scanner_chips: Dictionary = {}
var _btn_back: EditorialChip = null
var _btn_done: EditorialChip = null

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
	elif what == NOTIFICATION_VISIBILITY_CHANGED and _ui_built:
		_sync_creator_active_state()


func _sync_creator_active_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	set_process(active)
	if _sub_viewport != null and is_instance_valid(_sub_viewport):
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _partner_driver != null and is_instance_valid(_partner_driver):
		_partner_driver.set_process(active)


func _apply_responsive_layout() -> void:
	if not _ui_built or _right_drawer == null:
		return
	var compact: bool = size.y > 100.0 and size.y <= 600.0
	_right_drawer.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(UIKit.V4_BG_SOLID, Color(0, 0, 0, 0), 0, 0, 20 if compact else 24, 12 if compact else 20)
	)
	if _drawer_v != null:
		_drawer_v.add_theme_constant_override("separation", 6 if compact else 10)
	if _form_v != null:
		_form_v.add_theme_constant_override("separation", 7 if compact else 12)
	for sec in _section_boxes:
		if sec != null and is_instance_valid(sec):
			sec.add_theme_constant_override("separation", 4 if compact else 6)
	if _two_tone_hdr != null:
		_two_tone_hdr.add_theme_font_size_override("normal_font_size", 22 if compact else 28)
	if _callsign_edit != null:
		_callsign_edit.custom_minimum_size = Vector2(0.0, 26.0 if compact else 34.0)
	var chip_h: float = 24.0 if compact else 30.0
	for dict_ref in [_hair_chips, _outfit_chips, _colorway_chips, _scanner_chips]:
		for k in dict_ref.keys():
			var ch: EditorialChip = dict_ref[k]
			if ch != null and is_instance_valid(ch):
				ch.custom_minimum_size = Vector2(ch.custom_minimum_size.x, chip_h)
	var sw_sz: float = 26.0 if compact else 32.0
	for sw in _skin_swatches:
		if sw != null and is_instance_valid(sw):
			sw.custom_minimum_size = Vector2(sw_sz, sw_sz)
	var cta_h: float = 34.0 if compact else 42.0
	if _btn_back != null:
		_btn_back.custom_minimum_size = Vector2(82.0, cta_h)
	if _btn_done != null:
		_btn_done.custom_minimum_size = Vector2(180.0, cta_h)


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
				_partner_driver.trigger_studio_showcase("pet", Color("#D95232"))
		"camera":
			_play_trainer_pose_clip("Camera_Aim", 0.12, false)
			_pose_return_timer = 0.0
		"cheer":
			_play_trainer_pose_clip("Cheer", 0.08, true)
			_pose_return_timer = 1.75
			if _partner_driver != null and is_instance_valid(_partner_driver):
				_partner_driver.trigger_studio_showcase("pet", Color("#F2B138"))
		_:
			_play_trainer_pose_clip("Idle", 0.14, false)
			_pose_return_timer = 0.0


func has_raw_primitives() -> bool:
	return TrainerCtrl.subtree_has_raw_primitives(self)


# =============================================================================
# UI Construction (64% Sunlit 3D Stage / 36% Alabaster Editorial Drawer)
# =============================================================================

func _ensure_ui_built() -> void:
	if _ui_built:
		return
	_ui_built = true
	UIKit.ensure_fonts()

	var split := HBoxContainer.new()
	split.name = "CreatorEditorialSplit"
	split.set_anchors_preset(Control.PRESET_FULL_RECT)
	split.add_theme_constant_override("separation", 0)
	add_child(split)

	# =========================================================================
	# LEFT 64%: Live Sunlit Tonal 3D Studio Stage
	# =========================================================================
	var left_stage := Control.new()
	left_stage.name = "LeftStudioStage"
	left_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_stage.size_flags_stretch_ratio = 0.64
	left_stage.clip_contents = true
	split.add_child(left_stage)

	_stage_bg = ColorRect.new()
	_stage_bg.name = "StageTonalBackdrop"
	_stage_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grad_sh := Shader.new()
	grad_sh.code = """shader_type canvas_item;
uniform vec3 col_top : source_color = vec3(0.851, 0.478, 0.357);
uniform vec3 col_bot : source_color = vec3(0.718, 0.341, 0.227);
uniform vec3 col_drawer : source_color = vec3(0.047, 0.055, 0.075);
void fragment() {
	vec3 grad = mix(col_top, col_bot, smoothstep(0.0, 1.0, UV.y));
	vec2 d = UV - vec2(0.46, 0.42);
	float r = length(d);
	float key_glow = exp(-r * r * 3.1) * 0.16;
	float edge_vig = smoothstep(0.46, 1.05, r) * 0.14;
	vec3 lit = grad + vec3(key_glow) - vec3(edge_vig * 0.65);
	float bridge = smoothstep(0.92, 1.0, UV.x) * 0.22;
	COLOR = vec4(mix(lit, col_drawer, bridge), 1.0);
}
"""
	_stage_mat = ShaderMaterial.new()
	_stage_mat.shader = grad_sh
	_stage_bg.material = _stage_mat
	left_stage.add_child(_stage_bg)

	_sub_container = SubViewportContainer.new()
	_sub_container.name = "TrainerStudioViewportContainer"
	_sub_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sub_container.stretch = true
	_sub_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_sub_container.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_sub_container.gui_input.connect(_on_stage_gui_input)
	left_stage.add_child(_sub_container)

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

	# Floating Top-Left Stage Metadata Header
	var top_caption := VBoxContainer.new()
	top_caption.name = "StageTopCaption"
	top_caption.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_caption.offset_left = 30.0
	top_caption.offset_top = 24.0
	top_caption.offset_right = 460.0
	top_caption.offset_bottom = 96.0
	top_caption.add_theme_constant_override("separation", 4)
	top_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_stage.add_child(top_caption)

	top_caption.add_child(UIKit.make_mono_label("TRAINER STUDIO", 10, Color(1.0, 1.0, 1.0, 0.80), true))
	_stage_caption_lbl = UIKit.make_body_label("GLENDON  ·  SOHO TERRACOTTA", 20, Color.WHITE, "light")
	top_caption.add_child(_stage_caption_lbl)
	top_caption.add_child(UIKit.make_mono_label("DRAG TO ROTATE", 9, Color(1.0, 1.0, 1.0, 0.66), false))

	# Floating Bottom-Center 1-Click Pose Preview Tray (dark glass backing for crisp contrast over sunlit floor!)
	var pose_anchor := CenterContainer.new()
	pose_anchor.name = "PosePreviewBarAnchor"
	pose_anchor.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	pose_anchor.offset_left = 20.0
	pose_anchor.offset_right = -20.0
	pose_anchor.offset_top = -66.0
	pose_anchor.offset_bottom = -18.0
	pose_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_stage.add_child(pose_anchor)

	var pose_tray := PanelContainer.new()
	pose_tray.name = "PosePreviewTray"
	pose_tray.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(UIKit.V4_GLASS, UIKit.V4_HAIRLINE_HI, 1, UIKit.V4_RADIUS_MD, 5, 4, 10, Color(0.0, 0.0, 0.0, 0.32))
	)
	pose_anchor.add_child(pose_tray)

	var pose_row := HBoxContainer.new()
	pose_row.name = "PosePreviewRow"
	pose_row.add_theme_constant_override("separation", 4)
	pose_tray.add_child(pose_row)

	for pose_pair in [["idle", "IDLE"], ["toss", "TOSS"], ["camera", "CAMERA"], ["cheer", "CHEER"]]:
		var p_key: String = pose_pair[0]
		var p_lbl: String = pose_pair[1]
		var p_chip := EditorialChip.new()
		p_chip.name = "PoseChip_%s" % p_lbl
		p_chip.configure_chip(p_key, p_lbl, false, Color.WHITE, Color.WHITE, true, false)
		p_chip.chip_selected.connect(preview_pose)
		pose_row.add_child(p_chip)
		_pose_chips[p_key] = p_chip

	# Crisp 1 px optical seam between 64% Sunlit Stage and 36% Obsidian Instrument Deck
	var seam := UIKit.make_hairline(false, UIKit.V3_HAIRLINE)
	split.add_child(seam)

	# =========================================================================
	# RIGHT 36%: Unified Scanmon v3 Optical Obsidian Instrument Deck
	# =========================================================================
	_right_drawer = PanelContainer.new()
	_right_drawer.name = "RightEditorialDrawer"
	_right_drawer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_drawer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_drawer.size_flags_stretch_ratio = 0.36
	_right_drawer.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(UIKit.V4_BG_SOLID, Color(0, 0, 0, 0), 0, 0, 24, 20)
	)
	split.add_child(_right_drawer)

	_drawer_v = VBoxContainer.new()
	_drawer_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_drawer_v.add_theme_constant_override("separation", 10)
	_right_drawer.add_child(_drawer_v)
	var drawer_v := _drawer_v

	# 1. Clean Two-Tone Editorial Header (`Trainer Studio` on Obsidian)
	var hdr_box := VBoxContainer.new()
	hdr_box.add_theme_constant_override("separation", 2)
	drawer_v.add_child(hdr_box)

	_two_tone_hdr = UIKit.make_two_tone_title("Trainer", "Studio", 28, true)
	_two_tone_hdr.name = "ScoutIdentityHeader"
	hdr_box.add_child(_two_tone_hdr)
	hdr_box.add_child(UIKit.make_mono_label("APPEARANCE", 9, UIKit.V4_INK_MUTED, false))
	drawer_v.add_child(UIKit.make_hairline(true, UIKit.V4_HAIRLINE))

	# 2. Smooth Alpha-Faded Scrollable Controls Column (v5 FadedScrollContainer!)
	_customizer_scroll = UIKit.make_faded_scroll(UIKit.V4_BG_SOLID, UIKit.V5_SCROLL_FADE_PX)
	_customizer_scroll.name = "CustomizerScroll"
	_customizer_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_customizer_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	drawer_v.add_child(_customizer_scroll)

	_form_v = VBoxContainer.new()
	_form_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_form_v.add_theme_constant_override("separation", 12)
	_customizer_scroll.add_content(_form_v)
	var form_v := _form_v
	_section_boxes.clear()

	# --- Name LineEdit (Unified ScanmonDS Input) ---
	var cs_sec := _make_section_box(form_v, "NAME")
	_callsign_edit = DS.make_input("", "Enter callsign...", 20, false, 36.0)
	_callsign_edit.name = "CallsignLineEdit"
	_callsign_edit.text_changed.connect(_on_callsign_text_changed)
	cs_sec.add_child(_callsign_edit)

	# --- Hair / Headgear (5 swatches) ---
	var hair_sec := _make_section_box(form_v, "HAIR")
	var hair_flow := HFlowContainer.new()
	hair_flow.add_theme_constant_override("h_separation", 6)
	hair_flow.add_theme_constant_override("v_separation", 6)
	hair_sec.add_child(hair_flow)
	for h_id in TrainerCtrl.HAIR_ORDER:
		var chip := EditorialChip.new()
		chip.name = "HairChip_%s" % h_id
		chip.configure_chip(h_id, String(TrainerCtrl.HAIR_LABELS[h_id]))
		chip.chip_selected.connect(select_hair)
		hair_flow.add_child(chip)
		_hair_chips[h_id] = chip

	# --- Outfit Silhouette (5) ---
	var outfit_sec := _make_section_box(form_v, "OUTFIT")
	var outfit_flow := HFlowContainer.new()
	outfit_flow.add_theme_constant_override("h_separation", 6)
	outfit_flow.add_theme_constant_override("v_separation", 6)
	outfit_sec.add_child(outfit_flow)
	for o_id in TrainerCtrl.OUTFIT_ORDER:
		var chip := EditorialChip.new()
		chip.name = "OutfitChip_%s" % o_id
		chip.configure_chip(o_id, String(TrainerCtrl.OUTFIT_LABELS[o_id]))
		chip.chip_selected.connect(select_outfit)
		outfit_flow.add_child(chip)
		_outfit_chips[o_id] = chip

	# --- City Editorial Colorway (5 color dot chips) ---
	var cw_sec := _make_section_box(form_v, "COLORS")
	var cw_flow := HFlowContainer.new()
	cw_flow.add_theme_constant_override("h_separation", 6)
	cw_flow.add_theme_constant_override("v_separation", 6)
	cw_sec.add_child(cw_flow)
	for cw_id in TrainerCtrl.COLORWAY_ORDER:
		var cw: Dictionary = TrainerCtrl.COLORWAYS[cw_id]
		var chip := EditorialChip.new()
		chip.name = "ColorwayChip_%s" % cw_id
		chip.configure_chip(
			cw_id,
			String(cw["short"]),
			true,
			cw["jacket_primary"] as Color,
			cw["jacket_accent"] as Color
		)
		chip.chip_selected.connect(select_colorway)
		cw_flow.add_child(chip)
		_colorway_chips[cw_id] = chip

	# --- Skin Tone (4 circular swatches) ---
	var skin_sec := _make_section_box(form_v, "SKIN TONE")
	var skin_row := HBoxContainer.new()
	skin_row.add_theme_constant_override("separation", 12)
	skin_sec.add_child(skin_row)
	for s_idx in range(TrainerCtrl.SKIN_TONES.size()):
		var st: Dictionary = TrainerCtrl.SKIN_TONES[s_idx]
		var sw := SkinToneSwatch.new()
		sw.name = "SkinSwatch_%d" % s_idx
		sw.configure_tone(s_idx, st["color"] as Color, String(st["label"]))
		sw.tone_selected.connect(select_skin_tone)
		skin_row.add_child(sw)
		_skin_swatches.append(sw)

	# --- Scanner Finish (3) ---
	var sc_sec := _make_section_box(form_v, "CAMERA")
	var sc_flow := HFlowContainer.new()
	sc_flow.add_theme_constant_override("h_separation", 6)
	sc_flow.add_theme_constant_override("v_separation", 6)
	sc_sec.add_child(sc_flow)
	for sc_id in TrainerCtrl.SCANNER_ORDER:
		var sc: Dictionary = TrainerCtrl.SCANNER_FINISHES[sc_id]
		var chip := EditorialChip.new()
		chip.name = "ScannerChip_%s" % sc_id
		chip.configure_chip(
			sc_id,
			String(sc["short"]),
			true,
			sc["body_color"] as Color,
			sc["accent_color"] as Color
		)
		chip.chip_selected.connect(select_scanner_finish)
		sc_flow.add_child(chip)
		_scanner_chips[sc_id] = chip

	# 3. Pinned Bottom Action Bar (`BACK` + Warm Ivory Hero Key `DONE · ENTER WORLD`)
	drawer_v.add_child(UIKit.make_hairline(true, UIKit.V3_HAIRLINE))

	var btn_row := HBoxContainer.new()
	btn_row.name = "CreatorActionBar"
	btn_row.add_theme_constant_override("separation", 8)
	drawer_v.add_child(btn_row)

	_btn_back = EditorialChip.new()
	_btn_back.name = "BtnCreatorBack"
	_btn_back.configure_chip("back", "BACK")
	_btn_back.custom_minimum_size = Vector2(82.0, 42.0)
	_btn_back.chip_selected.connect(func(_k: String): back_pressed.emit())
	btn_row.add_child(_btn_back)

	_btn_done = EditorialChip.new()
	_btn_done.name = "BtnCreatorDone"
	_btn_done.configure_chip("done", "SAVE & PLAY", false, Color.WHITE, Color.WHITE, false, true)
	_btn_done.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_done.custom_minimum_size = Vector2(180.0, 42.0)
	_btn_done.chip_selected.connect(func(_k: String): profile_confirmed.emit(get_current_profile()))
	btn_row.add_child(_btn_done)


func _make_section_box(parent: Control, heading: String) -> VBoxContainer:
	var sec := VBoxContainer.new()
	sec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sec.add_theme_constant_override("separation", 6)
	sec.add_child(UIKit.make_mono_label(heading, 9, UIKit.V4_INK_MUTED, true))
	parent.add_child(sec)
	_section_boxes.append(sec)
	return sec


# =============================================================================
# Isolated 3D SubViewport Studio World (ZERO Raw Godot Primitives!)
# =============================================================================

func _setup_studio_world() -> void:
	_studio_root = Node3D.new()
	_studio_root.name = "TrainerCreator3DRoot"
	_sub_viewport.add_child(_studio_root)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#F5F2EC")
	env.ambient_light_energy = 0.78
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	_studio_root.add_child(we)

	var key_light := DirectionalLight3D.new()
	key_light.name = "StudioKeyLight"
	key_light.light_color = Color("#FFF9F0")
	key_light.light_energy = 1.65
	key_light.shadow_enabled = true
	key_light.rotation_degrees = Vector3(-34.0, 36.0, 0.0)
	_studio_root.add_child(key_light)

	var fill_light := DirectionalLight3D.new()
	fill_light.name = "StudioFillLight"
	fill_light.light_color = Color("#DCEBFF")
	fill_light.light_energy = 0.56
	fill_light.rotation_degrees = Vector3(-16.0, -110.0, 0.0)
	_studio_root.add_child(fill_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.name = "StudioRimLight"
	rim_light.light_color = Color("#FFFFFF")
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
	disc_mat.albedo_color = Color("#EAE4D8")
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
	bezel_mat.albedo_color = Color("#C69B4B")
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

	var drv := Assembler.assemble_creature(bp, Color("#E4F1FF"))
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
# Sync Helpers & Input Handlers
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
		(_hair_chips[k] as EditorialChip).set_selected(String(k) == hair_id)
	for k in _outfit_chips.keys():
		(_outfit_chips[k] as EditorialChip).set_selected(String(k) == outfit_id)
	for k in _colorway_chips.keys():
		(_colorway_chips[k] as EditorialChip).set_selected(String(k) == cw_id)
	for i in range(_skin_swatches.size()):
		_skin_swatches[i].set_selected(i == skin_idx)
	for k in _scanner_chips.keys():
		(_scanner_chips[k] as EditorialChip).set_selected(String(k) == sc_id)

	if _trainer_rig != null and is_instance_valid(_trainer_rig):
		TrainerCtrl.apply_trainer_appearance(_trainer_rig, _profile)

	if _stage_mat != null and TrainerCtrl.COLORWAYS.has(cw_id):
		var cw: Dictionary = TrainerCtrl.COLORWAYS[cw_id]
		_stage_mat.set_shader_parameter("col_top", cw["stage_top"] as Color)
		_stage_mat.set_shader_parameter("col_bot", cw["stage_bot"] as Color)
		_stage_mat.set_shader_parameter("col_drawer", UIKit.V3_OBSIDIAN)

	_refresh_stage_caption()

	if emit_change:
		profile_changed.emit(get_current_profile())


func _refresh_stage_caption() -> void:
	if _stage_caption_lbl == null:
		return
	var cs: String = String(_profile.get("callsign", "GLENDON")).to_upper()
	var cw_id: String = String(_profile.get("colorway_id", "soho_terracotta"))
	var cw_lbl: String = String(TrainerCtrl.COLORWAYS.get(cw_id, {}).get("label", "SoHo Terracotta")).to_upper()
	_stage_caption_lbl.text = "%s  ·  %s" % [cs, cw_lbl]


func _set_active_pose_chip(pose_key: String) -> void:
	_active_pose = pose_key
	for k in _pose_chips.keys():
		(_pose_chips[k] as EditorialChip).set_selected(String(k) == pose_key)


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
