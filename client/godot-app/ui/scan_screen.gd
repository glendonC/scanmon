# ui-system: unified
class_name ScanScreen
extends Control
## Screen 1 of the scan flow: the optical scan studio.
##
## The scanned subject stands on a full-bleed 3D stage (its own SubViewport, physics space off,
## rendering stopped while the screen is hidden). Chrome frames it: the shared flow header on top
## (also used by EmergenceScreen), one docked 400 px panel on the right for photo import, the phone
## companion QR and the hatch actions, and Lumi with her one prompt plate. Everything is drawn from
## ScanmonDS.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const CompanionWidgetCls = preload("res://ui/optical_companion_widget.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")

signal capture_subject_requested(preset_id: String, use_live_gateway: bool)
signal photo_file_scan_requested(image_path: String)
signal back_to_inspect_pressed
signal jump_to_play_pressed

## Shared scan flow chrome: one header height, one panel width, one step list for both screens.
const TOP_BAR_H: float = 58.0
## The flow chrome keeps the screen margin like every other screen: the header bar sits 24 px in
## from the top and sides, and everything under it starts at FLOW_TOP.
const FLOW_MARGIN: float = float(DS.MARGIN)
const FLOW_TOP: float = FLOW_MARGIN + TOP_BAR_H + float(DS.SPACE_SM)
const PANEL_W: float = 400.0
const FLOW_STEPS: PackedStringArray = ["scan", "emerge", "meet"]
const STAGE_FOV: float = 31.0
const STAGE_PITCH: float = -0.14

const SUBJECT_PRESETS: Array[Dictionary] = [
	{
		"id": "ceramic_mug",
		"label": "Kilnmug",
		"origin": "Glazed terracotta stoneware mug",
		"material": "ceramic_mineral",
		"species_id": "species_kilnmug",
	},
	{
		"id": "copper_spring",
		"label": "Voltcoil",
		"origin": "Coiled copper-steel spring",
		"material": "metal_alloy",
		"species_id": "species_voltcoil",
	},
	{
		"id": "wool_bolster",
		"label": "Plushdamper",
		"origin": "Quilted sage wool cushion",
		"material": "organic_fibrous",
		"species_id": "species_plushdamper",
	},
	{
		"id": "optical_prism",
		"label": "Lumenfacet",
		"origin": "Faceted borosilicate glass prism",
		"material": "glass_crystalline",
		"species_id": "species_lumenfacet",
	},
]


# =============================================================================
# Shared scan flow helpers (also used by EmergenceScreen)
# =============================================================================
static func make_flow_header(active_step: String, title: String, overline: String = "Optical scan") -> DS.DSScreenHeader:
	## The one header of the scan flow: overline, title, the step strip, then any actions.
	var hdr := DS.make_screen_header(title, overline, "")
	hdr.name = "FlowHeader"
	var steps := DS.DSProgressSteps.new()
	steps.name = "FlowSteps"
	steps.set_steps(FLOW_STEPS)
	steps.set_progress(maxi(0, FLOW_STEPS.find(active_step)), 1.0 if active_step == "scan" else 0.0)
	steps.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.actions.add_child(steps)
	return hdr


static func make_top_bar(header: Control) -> PanelContainer:
	var bar := DS.make_plate(DS.PANEL, DS.SPACE_XL, 0)
	bar.name = "FlowTopBar"
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = FLOW_MARGIN
	bar.offset_right = -FLOW_MARGIN
	bar.offset_top = FLOW_MARGIN
	bar.offset_bottom = FLOW_MARGIN + TOP_BAR_H
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.add_child(header)
	return bar


static func build_stage(sv: SubViewport) -> Dictionary:
	## Neutral studio for one creature: soft sky gradient from the ink family, warm key, azure rim.
	var root3d := Node3D.new()
	root3d.name = "StageWorldRoot"
	sv.add_child(root3d)

	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(DS.INPUT, 1.0)
	sky_mat.sky_horizon_color = Color(DS.PLATE_HI, 1.0)
	sky_mat.ground_horizon_color = Color(DS.PLATE_HI, 1.0)
	sky_mat.ground_bottom_color = Color(DS.INPUT, 1.0)
	sky_mat.sky_curve = 0.18
	sky_mat.ground_curve = 0.12
	sky_mat.sun_angle_max = 0.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = DS.INK_2
	env.ambient_light_energy = 0.82
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.06
	var we := WorldEnvironment.new()
	we.environment = env
	root3d.add_child(we)

	var key_l := DirectionalLight3D.new()
	key_l.light_color = DS.INK
	key_l.light_energy = 1.6
	key_l.shadow_enabled = false
	key_l.rotation_degrees = Vector3(-34.0, 28.0, 0.0)
	root3d.add_child(key_l)

	var rim_l := DirectionalLight3D.new()
	rim_l.light_color = DS.SIGNAL
	rim_l.light_energy = 0.7
	rim_l.shadow_enabled = false
	rim_l.rotation_degrees = Vector3(-16.0, -142.0, 0.0)
	root3d.add_child(rim_l)

	var pivot := Node3D.new()
	pivot.name = "StageTurntable"
	pivot.position = Vector3(0.0, 0.42, 0.0)
	pivot.rotation = Vector3(STAGE_PITCH, 0.58, 0.0)
	root3d.add_child(pivot)

	var cam := Camera3D.new()
	cam.fov = STAGE_FOV
	cam.near = 0.05
	cam.far = 40.0
	cam.position = Vector3(0.0, 0.0, 2.75)
	cam.current = true
	pivot.add_child(cam)
	return {"root": root3d, "pivot": pivot, "cam": cam}


static func frame_stage(cam: Camera3D, subject_m: float, region: Rect2, vp_size: Vector2, fill: float = 0.70) -> void:
	## Distance and lens shift so a subject of `subject_m` fills `fill` of `region`, centered in it.
	if cam == null or vp_size.y < 10.0 or region.size.y < 10.0:
		return
	var half_tan: float = tan(deg_to_rad(cam.fov) * 0.5)
	var target_px: float = maxf(80.0, minf(region.size.x, region.size.y) * fill)
	var dist: float = clampf(subject_m * vp_size.y / (2.0 * half_tan * target_px), 1.4, 12.0)
	cam.position = Vector3(0.0, 0.0, dist)
	var m_per_px: float = 2.0 * dist * half_tan / vp_size.y
	var c: Vector2 = region.get_center()
	cam.h_offset = (vp_size.x * 0.5 - c.x) * m_per_px
	cam.v_offset = (c.y - vp_size.y * 0.5) * m_per_px


static func subject_extent_m(drv: Node) -> float:
	## Largest of height and footprint of an assembled creature, for framing.
	if drv == null or not drv.has_method("get_capsule_spec"):
		return 1.0
	var spec: Dictionary = drv.call("get_capsule_spec")
	var h_m: float = float(spec.get("height_m", 0.9))
	var r_m: float = float(spec.get("radius_m", h_m * 0.5))
	return clampf(maxf(h_m, r_m * 2.0) * 1.18, 0.5, 2.4)


static func clean_copy(text: String) -> String:
	## Player-facing strings from other systems may still carry em dashes: show a colon instead.
	return text.replace(" %s " % char(0x2014), ": ").replace(char(0x2014), ": ")


# =============================================================================
# Stage overlay: neutral viewfinder brackets, photo crop, plated captions
# =============================================================================
class StageOverlay extends Control:
	var photo_mode: bool = false
	var photo_texture: Texture2D = null
	var photo_caption: String = ""
	var subject_label: String = "Kilnmug"
	var origin_text: String = "Glazed terracotta stoneware mug"
	var material_text: String = "CERAMIC MINERAL"
	var swatch_colors: Array[Color] = []
	var drag_hover: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func get_crop_rect() -> Rect2:
		var w: float = size.x
		var h: float = size.y
		var side: float = clampf(minf(w - 108.0, h - 200.0), 180.0, 460.0)
		return Rect2(roundf(w * 0.5 - side * 0.5), roundf(h * 0.45 - side * 0.5), side, side)

	func get_caption_rect() -> Rect2:
		var crop := get_crop_rect()
		var text := _caption_text()
		var tw: float = DS.text_size(text, DS.Type.LABEL).x + float(DS.SPACE_MD) * 2.0 + _swatch_band_w()
		tw = minf(tw, size.x - float(DS.SPACE_XL) * 2.0)
		return Rect2(roundf(size.x * 0.5 - tw * 0.5), crop.end.y + float(DS.SPACE_MD), ceilf(tw), 28.0)

	func _swatch_band_w() -> float:
		var n: int = mini(4, swatch_colors.size())
		return 0.0 if n == 0 else float(n) * 14.0 + float(DS.SPACE_SM)

	func _caption_text() -> String:
		if photo_mode and not photo_caption.is_empty():
			return photo_caption
		return "%s · %s" % [subject_label, origin_text]

	func _draw() -> void:
		if size.x < 120.0 or size.y < 160.0:
			return
		var crop := get_crop_rect()
		if photo_mode and photo_texture != null:
			DS.draw_scrim(self, Rect2(Vector2.ZERO, size), DS.INPUT)
			draw_texture_rect(photo_texture, crop, false)
			for k in [1, 2]:
				var gx: float = crop.position.x + crop.size.x * (float(k) / 3.0)
				var gy: float = crop.position.y + crop.size.y * (float(k) / 3.0)
				DS.draw_hairline(self, Vector2(gx, crop.position.y), Vector2(gx, crop.end.y))
				DS.draw_hairline(self, Vector2(crop.position.x, gy), Vector2(crop.end.x, gy))

		# Viewfinder corner brackets: 1 px, neutral; signal only while a file hovers over the window.
		var col: Color = DS.SIGNAL if drag_hover else DS.HAIRLINE_HI
		var arm: float = 24.0
		var x0: float = crop.position.x
		var y0: float = crop.position.y
		var x1: float = crop.end.x
		var y1: float = crop.end.y
		DS.draw_hairline(self, Vector2(x0, y0), Vector2(x0 + arm, y0), col)
		DS.draw_hairline(self, Vector2(x0, y0), Vector2(x0, y0 + arm), col)
		DS.draw_hairline(self, Vector2(x1 - arm, y0), Vector2(x1, y0), col)
		DS.draw_hairline(self, Vector2(x1, y0), Vector2(x1, y0 + arm), col)
		DS.draw_hairline(self, Vector2(x0, y1), Vector2(x0 + arm, y1), col)
		DS.draw_hairline(self, Vector2(x0, y1 - arm), Vector2(x0, y1), col)
		DS.draw_hairline(self, Vector2(x1 - arm, y1), Vector2(x1, y1), col)
		DS.draw_hairline(self, Vector2(x1, y1 - arm), Vector2(x1, y1), col)

		# Mode tag top-left on its own plate.
		var tag: String = "PHOTO CROP · 784 x 784" if photo_mode else "%s · DRAG TO ORBIT" % material_text
		var tag_w: float = DS.text_size(tag, DS.Type.CAPTION).x + float(DS.SPACE_MD) * 2.0
		var tag_rect := Rect2(float(DS.SPACE_XL), float(DS.SPACE_XL), ceilf(tag_w), 24.0)
		DS.draw_plate(self, tag_rect)
		DS.draw_text(self, tag_rect, tag, DS.Type.CAPTION, DS.INK_2, HORIZONTAL_ALIGNMENT_CENTER)

		# Subject caption under the crop, on a plate.
		var cap_rect := get_caption_rect()
		DS.draw_plate(self, cap_rect)
		var band: float = _swatch_band_w()
		var text_rect := Rect2(cap_rect.position.x + float(DS.SPACE_MD), cap_rect.position.y, cap_rect.size.x - float(DS.SPACE_MD) * 2.0 - band, cap_rect.size.y)
		DS.draw_text(self, text_rect, _caption_text(), DS.Type.LABEL, DS.INK)
		for i in range(mini(4, swatch_colors.size())):
			var px: float = cap_rect.end.x - float(DS.SPACE_MD) - band + float(DS.SPACE_SM) + 4.0 + float(i) * 14.0
			DS.draw_pip(self, Vector2(px, cap_rect.get_center().y), 8.0, swatch_colors[i])


class SwatchStrip extends Control:
	## Four 8 px content swatches of the subject's pigments (content, never chrome).
	var colors: Array[Color] = []

	func _ready() -> void:
		custom_minimum_size = Vector2(56.0, 16.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_colors(cols: Array[Color]) -> void:
		colors = cols
		queue_redraw()

	func _draw() -> void:
		for i in range(mini(4, colors.size())):
			DS.draw_pip(self, Vector2(4.0 + float(i) * 14.0, size.y * 0.5), 8.0, colors[i])


# =============================================================================
# State
# =============================================================================
var _selected_idx: int = 0
var _sub_container: SubViewportContainer = null
var _sub_viewport: SubViewport = null
var _stage_root: Node3D = null
var _turntable_pivot: Node3D = null
var _stage_cam: Camera3D = null
var _preview_driver: RigDriver = null
var _subject_m: float = 1.0
var _orbit_yaw: float = 0.58
var _sway_t: float = 0.0
var _orbit_dragging: bool = false

var _top_bar: PanelContainer = null
var _header: DS.DSScreenHeader = null
var _stage_region: Control = null
var _overlay: StageOverlay = null
var _side_panel: PanelContainer = null
var _preset_row: HBoxContainer = null
var _preset_buttons: Array[DS.DSButton] = []
var _btn_clear_photo: DS.DSButton = null

var _file_dialog: FileDialog = null
var _imported_photo_path: String = ""
var _imported_photo_tex: ImageTexture = null
var _imported_swatches: Array[Color] = []
var _photo_info_lbl: Label = null
var _status_lbl: Label = null
var _scan_lumi: CompanionWidgetCls = null
var _btn_capture: DS.DSButton = null
var _btn_gateway: DS.DSButton = null

var _qr_canvas: DS.QRCodeView = null
var _qr_url_lbl: Label = null
var _qr_room_chip: DS.DSStatChip = null
var _companion_url: String = ""
var _companion_room_code: String = "NYC1"
var _companion_server_url: String = "http://127.0.0.1:8787"
var _companion_lan_token: String = ""
var _golden_blueprints: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_load_calibration_blueprints()
	_build_layout()
	_refresh_companion_url()
	select_preset(0)
	visibility_changed.connect(_sync_scan_active_state)
	_sync_scan_active_state()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _stage_cam != null:
		_update_stage_framing()


func _enter_tree() -> void:
	var win := get_window()
	if win != null and not win.files_dropped.is_connected(_on_window_files_dropped):
		win.files_dropped.connect(_on_window_files_dropped)


func _exit_tree() -> void:
	var win := get_window()
	if win != null and win.files_dropped.is_connected(_on_window_files_dropped):
		win.files_dropped.disconnect(_on_window_files_dropped)
	if _preview_driver != null and is_instance_valid(_preview_driver):
		if _preview_driver.get_parent() != null:
			_preview_driver.get_parent().remove_child(_preview_driver)
		_preview_driver.free()
		_preview_driver = null


func _sync_scan_active_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	var show_3d: bool = active and _imported_photo_tex == null
	set_process(show_3d)
	if _sub_viewport != null and is_instance_valid(_sub_viewport):
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if show_3d else SubViewport.UPDATE_DISABLED
	if _preview_driver != null and is_instance_valid(_preview_driver):
		_preview_driver.set_process(show_3d)
	if _scan_lumi != null and is_instance_valid(_scan_lumi):
		_scan_lumi.set_process(active)


func _process(delta: float) -> void:
	if not visible or _imported_photo_tex != null:
		return
	# Idle: a slow sway around the three-quarter view, so the subject never turns its back.
	if not _orbit_dragging and _turntable_pivot != null:
		_sway_t += delta * 0.45
		_turntable_pivot.rotation = Vector3(STAGE_PITCH, _orbit_yaw + sin(_sway_t) * 0.5, 0.0)


# =============================================================================
# Public API
# =============================================================================
func set_companion_link(server_url: String, room_code: String = "NYC1", lan_token: String = "") -> void:
	_companion_server_url = server_url.strip_edges()
	_companion_room_code = room_code.strip_edges().to_upper()
	if _companion_room_code.is_empty():
		_companion_room_code = "NYC1"
	_companion_lan_token = lan_token.strip_edges()
	_refresh_companion_url()


func get_companion_url() -> String:
	return _companion_url


func get_imported_photo_path() -> String:
	return _imported_photo_path


func has_imported_photo() -> bool:
	return not _imported_photo_path.is_empty() and _imported_photo_tex != null


func get_subject_rect() -> Rect2:
	## The crop square that frames the subject, in this control's coordinates.
	if _overlay == null or _stage_region == null:
		return Rect2()
	var crop: Rect2 = _overlay.get_crop_rect()
	return Rect2(crop.position + _stage_region.position, crop.size)


func select_preset(idx: int) -> void:
	_selected_idx = clampi(idx, 0, SUBJECT_PRESETS.size() - 1)
	var p: Dictionary = SUBJECT_PRESETS[_selected_idx]
	if _overlay != null:
		_overlay.subject_label = String(p["label"])
		_overlay.queue_redraw()
	if _imported_photo_tex == null:
		var bp: Dictionary = _find_blueprint(String(p["species_id"]))
		_mount_calibration_specimen(bp)
		if _overlay != null:
			_overlay.material_text = String(p["material"]).replace("_", " ").to_upper()
			_overlay.origin_text = String(p["origin"])
			_overlay.swatch_colors = _swatch_colors_for(bp)
			_overlay.queue_redraw()
		if _status_lbl != null:
			_status_lbl.text = "Drop a photo, scan the code with your phone, or hatch this calibration model."
	for i in range(_preset_buttons.size()):
		_preset_buttons[i].set_active(i == _selected_idx and _imported_photo_tex == null)


func get_selected_preset() -> Dictionary:
	return SUBJECT_PRESETS[_selected_idx]


func set_status_message(msg: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = clean_copy(msg)
	if _scan_lumi != null:
		var low := msg.to_lower()
		if low.contains("staged") or low.contains("copied") or low.contains("complete"):
			_scan_lumi.set_mood("excited")
		else:
			_scan_lumi.set_mood("curious")


func set_companion_form(form_id: String) -> void:
	if _scan_lumi != null:
		_scan_lumi.set_form(form_id)


func set_companion_mood(mood_id: String) -> void:
	## Lumi keeps the Play HUD form here. The thinking state is told by her prompt text, not by
	## morphing into a different drawing.
	if _scan_lumi != null:
		_scan_lumi.set_mood("curious" if mood_id.to_lower() == "thinking" else mood_id)


func load_photo_from_path(path: String) -> bool:
	var clean_p := path.strip_edges()
	if clean_p.is_empty() or not FileAccess.file_exists(clean_p):
		set_status_message("Could not read that image file.")
		return false
	var img := Image.new()
	var err := img.load(clean_p)
	if err != OK or img.is_empty():
		set_status_message("Unsupported image format. Use JPG, PNG or WebP.")
		return false

	var orig_w: int = img.get_width()
	var orig_h: int = img.get_height()
	var side: int = mini(orig_w, orig_h)
	var crop_x: int = int((orig_w - side) / 2)
	var crop_y: int = int((orig_h - side) / 2)
	var sq := img.get_region(Rect2i(crop_x, crop_y, side, side))
	if sq.get_width() > 512:
		sq.resize(512, 512, Image.INTERPOLATE_LANCZOS)

	_imported_photo_path = clean_p
	_imported_photo_tex = ImageTexture.create_from_image(sq)
	_imported_swatches = _sample_image_swatches(sq)

	if _overlay != null:
		_overlay.photo_mode = true
		_overlay.photo_texture = _imported_photo_tex
		_overlay.photo_caption = "%s · %d x %d" % [clean_p.get_file(), orig_w, orig_h]
		_overlay.queue_redraw()
	if _sub_container != null:
		_sub_container.visible = false
	if _btn_clear_photo != null:
		_btn_clear_photo.visible = true
	if _photo_info_lbl != null:
		_photo_info_lbl.text = "%s is framed and ready to hatch." % clean_p.get_file()
	if _overlay != null and not _imported_swatches.is_empty():
		_overlay.swatch_colors = _imported_swatches.duplicate()
		_overlay.queue_redraw()
	if _btn_capture != null:
		_btn_capture.set_caption("HATCH PHOTO LIVE")
	for b in _preset_buttons:
		b.set_active(false)
	set_status_message("Photo framed and center cropped. Hatch it when you are ready.")
	_sync_scan_active_state()
	return true


func clear_imported_photo() -> void:
	_imported_photo_path = ""
	_imported_photo_tex = null
	_imported_swatches.clear()
	if _overlay != null:
		_overlay.photo_mode = false
		_overlay.photo_texture = null
		_overlay.photo_caption = ""
		_overlay.queue_redraw()
	if _sub_container != null:
		_sub_container.visible = true
	if _btn_clear_photo != null:
		_btn_clear_photo.visible = false
	if _photo_info_lbl != null:
		_photo_info_lbl.text = "Drag a JPG, PNG or WebP photo onto this window."
	if _btn_capture != null:
		_btn_capture.set_caption("HATCH THIS SPECIMEN")
	select_preset(_selected_idx)
	_sync_scan_active_state()


# =============================================================================
# Layout
# =============================================================================
func _build_layout() -> void:
	# 1. Full-bleed 3D stage (the subject is the star; chrome sits on its edges).
	_sub_container = SubViewportContainer.new()
	_sub_container.name = "ScanPreview3DContainer"
	_sub_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sub_container.stretch = true
	_sub_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_sub_container.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_sub_container.gui_input.connect(_on_stage_gui_input)
	add_child(_sub_container)

	_sub_viewport = SubViewport.new()
	_sub_viewport.name = "ScanPreviewSubViewport"
	_sub_viewport.own_world_3d = true
	_sub_viewport.msaa_3d = Viewport.MSAA_4X
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_sub_container.add_child(_sub_viewport)
	if _sub_viewport.world_3d != null:
		PhysicsServer3D.space_set_active(_sub_viewport.world_3d.space, false)
	var stage := build_stage(_sub_viewport)
	_stage_root = stage["root"]
	_turntable_pivot = stage["pivot"]
	_stage_cam = stage["cam"]

	# 2. Stage region (left of the panel, under the header): overlay, presets.
	_stage_region = Control.new()
	_stage_region.name = "StageRegion"
	_stage_region.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_region.anchor_right = 1.0
	_stage_region.anchor_bottom = 1.0
	_stage_region.offset_top = FLOW_TOP
	_stage_region.offset_right = -(PANEL_W + FLOW_MARGIN)
	add_child(_stage_region)

	_overlay = StageOverlay.new()
	_overlay.name = "StageOverlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage_region.add_child(_overlay)

	var preset_anchor := CenterContainer.new()
	preset_anchor.name = "PresetAnchor"
	preset_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preset_anchor.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	preset_anchor.offset_top = -float(DS.SPACE_XL + DS.BTN_H_SM)
	preset_anchor.offset_bottom = -float(DS.SPACE_XL)
	_stage_region.add_child(preset_anchor)

	_preset_row = DS.make_row(DS.SPACE_SM)
	_preset_row.name = "PresetRow"
	preset_anchor.add_child(_preset_row)
	_preset_buttons.clear()
	for i in range(SUBJECT_PRESETS.size()):
		var p: Dictionary = SUBJECT_PRESETS[i]
		var pb := DS.make_button(String(p["label"]), DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM)
		pb.name = "Preset_%s" % String(p["id"])
		var cap_i: int = i
		pb.pressed.connect(func():
			if _imported_photo_tex != null:
				clear_imported_photo()
			select_preset(cap_i)
		)
		_preset_row.add_child(pb)
		_preset_buttons.append(pb)
	_btn_clear_photo = DS.make_button("Clear photo", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", DS.BTN_H_SM)
	_btn_clear_photo.name = "ClearPhotoButton"
	_btn_clear_photo.visible = false
	_btn_clear_photo.pressed.connect(clear_imported_photo)
	_preset_row.add_child(_btn_clear_photo)

	# 3. Shared flow header.
	_header = make_flow_header("scan", "Scan a real object")
	var btn_back := DS.make_button("Studio", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM)
	btn_back.name = "BackToStudioButton"
	btn_back.pressed.connect(func(): back_to_inspect_pressed.emit())
	_header.actions.add_child(btn_back)
	var btn_world := DS.make_button("Enter world", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM, true)
	btn_world.name = "EnterWorldButton"
	btn_world.pressed.connect(func(): jump_to_play_pressed.emit())
	_header.actions.add_child(btn_world)
	_top_bar = make_top_bar(_header)
	add_child(_top_bar)

	# 4. Docked panel (right): import, phone companion, Lumi, actions.
	_side_panel = DS.make_panel(DS.SPACE_XL)
	_side_panel.name = "ScanDeckPanel"
	_side_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_side_panel.anchor_left = 1.0
	_side_panel.anchor_right = 1.0
	_side_panel.anchor_bottom = 1.0
	_side_panel.offset_left = -(PANEL_W + FLOW_MARGIN)
	_side_panel.offset_right = -FLOW_MARGIN
	_side_panel.offset_top = FLOW_TOP
	_side_panel.offset_bottom = -FLOW_MARGIN
	add_child(_side_panel)

	var outer := DS.make_col(DS.SPACE_LG)
	_side_panel.add_child(outer)

	var deck_scroll := DS.make_faded_scroll(DS.PANEL, float(DS.SPACE_XL))
	deck_scroll.name = "ScanDeckFadedScroll"
	deck_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	deck_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(deck_scroll)

	var col := DS.make_col(DS.SPACE_LG)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_scroll.add_content(col)

	# 4a. From your Mac
	var drop_card := DS.DSCard.new()
	drop_card.name = "PhotoDropCard"
	drop_card.configure_card(DS.SIGNAL, false, DS.SPACE_LG, DS.SPACE_MD)
	col.add_child(drop_card)
	drop_card.body.add_child(DS.make_label("FROM YOUR MAC", DS.Type.CAPTION, DS.INK_3))
	_photo_info_lbl = DS.make_label("Drag a JPG, PNG or WebP photo onto this window.", DS.Type.BODY, DS.INK_2)
	_photo_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	drop_card.body.add_child(_photo_info_lbl)
	var btn_pick := DS.make_button("Import photo", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM)
	btn_pick.name = "ImportPhotoButton"
	btn_pick.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	btn_pick.pressed.connect(_open_file_picker)
	drop_card.body.add_child(btn_pick)

	# 4b. From your phone
	var qr_card := DS.DSCard.new()
	qr_card.name = "QRPhoneCompanionCard"
	qr_card.configure_card(DS.SIGNAL, false, DS.SPACE_LG, DS.SPACE_MD)
	col.add_child(qr_card)
	qr_card.body.add_child(DS.make_label("FROM YOUR PHONE", DS.Type.CAPTION, DS.INK_3))
	var qr_row := DS.make_row(DS.SPACE_LG)
	qr_card.body.add_child(qr_row)
	_qr_canvas = DS.QRCodeView.new()
	_qr_canvas.name = "CompanionQRCode"
	_qr_canvas.custom_minimum_size = Vector2(116.0, 116.0)
	_qr_canvas.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	qr_row.add_child(_qr_canvas)
	var qr_col := DS.make_col(DS.SPACE_SM)
	qr_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qr_row.add_child(qr_col)
	qr_col.add_child(DS.make_label("Snap live on your phone", DS.Type.LABEL, DS.INK))
	var qr_desc := DS.make_label("Point the camera at the code, then photograph any object.", DS.Type.BODY, DS.INK_2)
	qr_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	qr_col.add_child(qr_desc)
	_qr_room_chip = DS.make_stat_chip("Room", "NYC1")
	_qr_room_chip.name = "RoomChip"
	_qr_room_chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	qr_col.add_child(_qr_room_chip)
	var link_row := DS.make_row(DS.SPACE_MD)
	qr_card.body.add_child(link_row)
	_qr_url_lbl = DS.make_label("http://127.0.0.1:8787/join/NYC1", DS.Type.NUM, DS.INK_3)
	_qr_url_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_qr_url_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_qr_url_lbl.clip_text = true
	link_row.add_child(_qr_url_lbl)
	var btn_copy := DS.make_button("Copy link", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM)
	btn_copy.name = "CopyPhoneLinkButton"
	btn_copy.pressed.connect(func():
		DisplayServer.clipboard_set(_companion_url)
		set_status_message("Copied the phone scanner link.")
	)
	link_row.add_child(btn_copy)

	# 4c. Pinned: Lumi with her one prompt plate, then the actions.
	var pinned := DS.make_col(DS.SPACE_SM)
	outer.add_child(pinned)
	var lumi_row := DS.make_row(DS.SPACE_MD)
	lumi_row.name = "LumiRow"
	pinned.add_child(lumi_row)
	_scan_lumi = CompanionWidgetCls.new()
	_scan_lumi.name = "ScanStudioLumi"
	_scan_lumi.interactive = false
	_scan_lumi.custom_minimum_size = Vector2(DS.LUMI_SIZE, DS.LUMI_SIZE)
	_scan_lumi.size_flags_vertical = Control.SIZE_SHRINK_END
	_scan_lumi.set_mood("curious")
	_scan_lumi.set_process(false)
	lumi_row.add_child(_scan_lumi)
	var prompt := DS.make_plate(DS.PLATE, DS.SPACE_MD, DS.SPACE_SM)
	prompt.name = "LumiPromptPlate"
	prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lumi_row.add_child(prompt)
	var prompt_col := DS.make_col(DS.SQUARE)
	prompt.add_child(prompt_col)
	prompt_col.add_child(DS.make_label("LUMI", DS.Type.CAPTION, DS.SIGNAL))
	_status_lbl = DS.make_label("", DS.Type.LABEL, DS.INK)
	_status_lbl.name = "LumiStatusLabel"
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_lbl.max_lines_visible = 2
	_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	prompt_col.add_child(_status_lbl)

	_btn_capture = DS.make_button("Hatch this specimen", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "", DS.BTN_H_LG, true)
	_btn_capture.name = "HatchButton"
	_btn_capture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_capture.pressed.connect(func():
		if has_imported_photo():
			photo_file_scan_requested.emit(_imported_photo_path)
		else:
			capture_subject_requested.emit(String(SUBJECT_PRESETS[_selected_idx]["id"]), false)
	)
	pinned.add_child(_btn_capture)

	_btn_gateway = DS.make_button("Live gateway scan", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H)
	_btn_gateway.name = "GatewayScanButton"
	_btn_gateway.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_gateway.pressed.connect(func():
		if has_imported_photo():
			photo_file_scan_requested.emit(_imported_photo_path)
		else:
			capture_subject_requested.emit(String(SUBJECT_PRESETS[_selected_idx]["id"]), true)
	)
	pinned.add_child(_btn_gateway)

	# Native FileDialog for desktop photo import.
	_file_dialog = FileDialog.new()
	_file_dialog.name = "PhotoImportDialog"
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.title = "Choose an Object Photo to Scan"
	_file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp ; Image Files"])
	_file_dialog.size = Vector2i(760, 520)
	_file_dialog.file_selected.connect(func(p: String): load_photo_from_path(p))
	add_child(_file_dialog)


func _update_stage_framing() -> void:
	if _stage_cam == null or _stage_region == null or _overlay == null:
		return
	var crop: Rect2 = get_subject_rect()
	if crop.size.x < 10.0:
		return
	frame_stage(_stage_cam, _subject_m, crop, size, 0.88)


# =============================================================================
# Calibration specimens
# =============================================================================
func _load_calibration_blueprints() -> void:
	_golden_blueprints.clear()
	var path := "res://assets/fixtures/golden_blueprints.json"
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) == TYPE_DICTIONARY and (parsed as Dictionary).has("blueprints"):
		_golden_blueprints = (parsed as Dictionary)["blueprints"] as Array
	elif typeof(parsed) == TYPE_ARRAY:
		_golden_blueprints = parsed as Array


func _find_blueprint(species_id: String) -> Dictionary:
	for bp_v in _golden_blueprints:
		if typeof(bp_v) == TYPE_DICTIONARY:
			var bp := bp_v as Dictionary
			if String(bp.get("species_id", "")).to_lower() == species_id.to_lower():
				return bp
	if not _golden_blueprints.is_empty() and typeof(_golden_blueprints[0]) == TYPE_DICTIONARY:
		return _golden_blueprints[0] as Dictionary
	return {}


static func _swatch_colors_for(bp: Dictionary) -> Array[Color]:
	var out: Array[Color] = []
	if bp.is_empty():
		return out
	for hx in UIKit.extract_four_swatches(bp):
		out.append(Color.html(String(hx)))
	return out


func _mount_calibration_specimen(bp: Dictionary) -> void:
	if _stage_root == null:
		return
	if _preview_driver != null and is_instance_valid(_preview_driver):
		if _preview_driver.get_parent() != null:
			_preview_driver.get_parent().remove_child(_preview_driver)
		_preview_driver.free()
		_preview_driver = null
	if bp.is_empty():
		return
	var drv := Assembler.assemble_creature(bp)
	if drv == null:
		return
	drv.studio_alive_mode = true
	_preview_driver = drv
	_stage_root.add_child(_preview_driver)
	_preview_driver.position = Vector3.ZERO
	_preview_driver._process(0.02)

	var cap_spec: Dictionary = drv.get_capsule_spec()
	var h_m: float = float(cap_spec.get("height_m", 0.90))
	_subject_m = subject_extent_m(drv)
	if _turntable_pivot != null:
		_turntable_pivot.position = Vector3(0.0, clampf(h_m * 0.52, 0.30, 0.70), 0.0)
	_update_stage_framing()
	_sync_scan_active_state()


func _on_stage_gui_input(event: InputEvent) -> void:
	if _imported_photo_tex != null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_orbit_dragging = mb.pressed
	elif event is InputEventMouseMotion and _orbit_dragging:
		var mm := event as InputEventMouseMotion
		_orbit_yaw -= mm.relative.x * 0.011
		if _turntable_pivot != null:
			_turntable_pivot.rotation = Vector3(STAGE_PITCH, _orbit_yaw + sin(_sway_t) * 0.5, 0.0)


func _open_file_picker() -> void:
	if _file_dialog != null:
		_file_dialog.popup_centered()


func _on_window_files_dropped(files: PackedStringArray) -> void:
	if not is_visible_in_tree() or files.is_empty():
		return
	for fp in files:
		var ext := fp.get_extension().to_lower()
		if ext in ["png", "jpg", "jpeg", "webp", "bmp"]:
			load_photo_from_path(fp)
			return
	set_status_message("Drop a JPG, PNG or WebP photo file.")


func _refresh_companion_url() -> void:
	var base := _companion_server_url
	if base.is_empty() or base.contains("127.0.0.1") or base.contains("localhost"):
		var lan_ip := _detect_lan_ipv4()
		if not lan_ip.is_empty():
			base = "http://%s:8787" % lan_ip
		elif base.is_empty():
			base = "http://127.0.0.1:8787"
	base = base.rstrip("/")
	if base.ends_with("/v1/scans"):
		base = base.substr(0, base.length() - 9)
	var url := "%s/join/%s" % [base, _companion_room_code]
	if not _companion_lan_token.is_empty():
		url += "#token=%s" % _companion_lan_token
	_companion_url = url
	if _qr_canvas != null:
		_qr_canvas.set_payload(_companion_url)
	if _qr_url_lbl != null:
		# Readable URL only: the bearer token is never printed on screen.
		_qr_url_lbl.text = "%s/join/%s" % [base, _companion_room_code]
	if _qr_room_chip != null:
		_qr_room_chip.set_value(_companion_room_code)


static func _detect_lan_ipv4() -> String:
	for addr in IP.get_local_addresses():
		var s := String(addr)
		if s.begins_with("192.168.") or s.begins_with("10.") or s.begins_with("172."):
			return s
	return ""


static func _sample_image_swatches(img: Image) -> Array[Color]:
	var out: Array[Color] = []
	var w: int = img.get_width()
	var h: int = img.get_height()
	if w < 4 or h < 4:
		return out
	var pts: Array[Vector2i] = [
		Vector2i(int(w * 0.50), int(h * 0.50)),
		Vector2i(int(w * 0.35), int(h * 0.38)),
		Vector2i(int(w * 0.65), int(h * 0.62)),
		Vector2i(int(w * 0.50), int(h * 0.25)),
	]
	for pt in pts:
		var col := img.get_pixel(clampi(pt.x, 0, w - 1), clampi(pt.y, 0, h - 1))
		col.a = 1.0
		out.append(col)
	return out
