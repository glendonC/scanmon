# ui-system: unified
class_name ScanScreen
extends Control
## Screen 1 of the scan flow: the optical scan studio.
##
## The stage on the left shows what will be scanned: the live laptop camera inside a square framing
## guide (the default on a computer with a camera), the photo that was just taken or imported, or a
## sample creature on a 3D turntable. Chrome frames it: the shared flow header on top (also used by
## EmergenceScreen), one docked 400 px panel on the right with the photo and phone fallbacks, Lumi
## with her one prompt plate and the one primary action. Everything is drawn from ScanmonDS.
##
## One press scans: the primary button takes the photo and it is sent at once. Setting
## `review_hold_s` above zero holds the frozen frame that long with a Retake button first.
##
## The camera stage takes the photo on its own as well. ScanCaptureSignal measures what the
## camera shows (something new in the middle of the frame, held steady, with enough light) and
## ScanCaptureView draws it: searching, found, the lock ring filling, captured. When the ring
## completes the photo is taken exactly as a press would take it. ScanCaptureHandoff then
## carries the frozen photo to where the next stage shows it. The shutter button works from the
## first frame and never waits for the lock.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const CompanionWidgetCls = preload("res://ui/optical_companion_widget.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const CameraCls = preload("res://platform/laptop_camera.gd")
const SignalCls = preload("res://platform/scan_capture_signal.gd")
const CaptureViewCls = preload("res://ui/scan_capture_view.gd")
const HandoffCls = preload("res://ui/scan_capture_handoff.gd")

signal capture_subject_requested(preset_id: String, use_live_gateway: bool)
signal photo_file_scan_requested(image_path: String)
signal camera_photo_scan_requested(image: Image)
signal shutter_fired
## The camera stage moved to another CaptureState.
signal capture_state_changed(state: int)
## A moment worth a sound: "found" (an object is shown), "lock_step" (the ring passed another
## quarter, pitch rises with it), "lost" (the ring drained), "locked" (the ring completed and
## the photo is being taken on its own). The screen plays nothing itself.
signal capture_cue(cue: String, pitch: float)
## The frozen photo has come to rest where the next stage shows it.
signal handoff_finished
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
## How long the frozen camera photo is shown before it is sent on its own.
const REVIEW_HOLD_S: float = 0.0
const AUTO_CAPTURE_ENV: String = "SCANMON_AUTO_CAPTURE"

## What the stage shows.
enum Mode { SAMPLE, CAMERA, REVIEW, PHOTO }
## The five states of the camera stage, and IDLE for everything else.
enum CaptureState { IDLE, SEARCHING, FOUND, LOCKING, CAPTURED, HANDOFF }

## The camera switches itself on when the screen opens. Screenshot tools set this to false.
static var camera_autostart: bool = true
## The photo is taken on its own when the lock completes. Off leaves only the shutter button.
## Starting the game with SCANMON_AUTO_CAPTURE=0 in the environment switches it off.
static var auto_capture: bool = auto_capture_from_env()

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
	return {"root": root3d, "pivot": pivot, "cam": cam, "key": key_l, "rim": rim_l}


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
# Stage overlay: framing guide, picture (camera, photo), plated captions
# =============================================================================
class StageOverlay extends Control:
	## picture_kind: 0 none (sample creature on the 3D stage), 1 live camera, 2 still photo.
	var picture_kind: int = 0
	var picture_texture: Texture2D = null
	var picture_mirrored: bool = false
	var tag_text: String = ""
	var caption_text: String = ""
	var swatch_colors: Array[Color] = []
	var drag_hover: bool = false
	var flash_alpha: float = 0.0
	## A note in the framing square when the camera has no picture (no camera, blocked, starting).
	var notice_title: String = ""
	var notice_body: String = ""
	## A line passing over the picture while the server studies it: 0 top, 1 bottom, under 0 off.
	var scan_pass: float = -1.0
	## The camera stage draws the picture itself (ScanCaptureView): only the note is drawn here.
	var picture_hidden: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_scan_pass(v: float) -> void:
		scan_pass = v
		queue_redraw()

	func get_notice_rect() -> Rect2:
		## The plate of the camera note, centered in the framing square. Empty with no note.
		if notice_title.is_empty():
			return Rect2()
		var crop := get_crop_rect()
		var pad: float = float(DS.SPACE_LG)
		var w: float = minf(crop.size.x - float(DS.SPACE_XL) * 2.0, 360.0)
		var body_h: float = 0.0
		if not notice_body.is_empty():
			body_h = DS.type_font(DS.Type.BODY).get_multiline_string_size(notice_body, HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2.0, DS.type_size(DS.Type.BODY)).y + float(DS.SPACE_SM)
		var h: float = ceilf((pad * 2.0 + 24.0 + body_h) / 4.0) * 4.0
		return Rect2((crop.get_center() - Vector2(w, h) * 0.5).round(), Vector2(w, h))

	func get_crop_rect() -> Rect2:
		var w: float = size.x
		var h: float = size.y
		var side: float = clampf(minf(w - 108.0, h - 200.0), 180.0, 460.0)
		return Rect2(roundf(w * 0.5 - side * 0.5), roundf(h * 0.45 - side * 0.5), side, side)

	func get_caption_rect() -> Rect2:
		var crop := get_crop_rect()
		var tw: float = DS.text_size(caption_text, DS.Type.LABEL).x + float(DS.SPACE_MD) * 2.0 + _swatch_band_w()
		tw = minf(tw, size.x - float(DS.SPACE_XL) * 2.0)
		return Rect2(roundf(size.x * 0.5 - tw * 0.5), crop.end.y + float(DS.SPACE_MD), ceilf(tw), 28.0)

	func _swatch_band_w() -> float:
		var n: int = mini(4, swatch_colors.size())
		return 0.0 if n == 0 else float(n) * 14.0 + float(DS.SPACE_SM)

	func set_flash(a: float) -> void:
		flash_alpha = a
		queue_redraw()

	func _draw() -> void:
		if size.x < 120.0 or size.y < 160.0:
			return
		var crop := get_crop_rect()
		if picture_kind != 0 and picture_hidden:
			_draw_notice()
		elif picture_kind != 0:
			if picture_texture != null:
				# A negative width mirrors the picture: the live camera reads like a mirror.
				var w: float = -crop.size.x if picture_mirrored else crop.size.x
				draw_texture_rect(picture_texture, Rect2(crop.position, Vector2(w, crop.size.y)), false)
			else:
				DS.draw_plate(self, crop, DS.PLATE_HI)
			DS.draw_viewfinder(self, crop, picture_kind == 1 and notice_title.is_empty())
			if scan_pass >= 0.0 and picture_texture != null:
				var py: float = roundf(crop.position.y + crop.size.y * clampf(scan_pass, 0.0, 1.0))
				draw_rect(Rect2(crop.position.x, py - 1.0, crop.size.x, 4.0), DS.alpha(DS.INK_ON_SIGNAL, 0.55), true)
				draw_rect(Rect2(crop.position.x, py, crop.size.x, 2.0), DS.SIGNAL, true)
			if flash_alpha > 0.001:
				draw_rect(crop, DS.alpha(DS.INK, flash_alpha), true)
			_draw_notice()
		else:
			# Sample creature: 1 px neutral corner brackets; signal only while a file hovers.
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
		if not tag_text.is_empty():
			var tag_w: float = DS.text_size(tag_text, DS.Type.CAPTION).x + float(DS.SPACE_MD) * 2.0
			var tag_rect := Rect2(float(DS.SPACE_XL), float(DS.SPACE_XL), ceilf(tag_w), 24.0)
			DS.draw_plate(self, tag_rect)
			DS.draw_text(self, tag_rect, tag_text, DS.Type.CAPTION, DS.INK_2, HORIZONTAL_ALIGNMENT_CENTER)

		# Subject caption under the crop, on a plate.
		if not caption_text.is_empty():
			var cap_rect := get_caption_rect()
			DS.draw_plate(self, cap_rect)
			var band: float = _swatch_band_w()
			var text_rect := Rect2(cap_rect.position.x + float(DS.SPACE_MD), cap_rect.position.y, cap_rect.size.x - float(DS.SPACE_MD) * 2.0 - band, cap_rect.size.y)
			DS.draw_text(self, text_rect, caption_text, DS.Type.LABEL, DS.INK)
			for i in range(mini(4, swatch_colors.size())):
				var px: float = cap_rect.end.x - float(DS.SPACE_MD) - band + float(DS.SPACE_SM) + 4.0 + float(i) * 14.0
				DS.draw_pip(self, Vector2(px, cap_rect.get_center().y), 8.0, swatch_colors[i])


	func _draw_notice() -> void:
		if notice_title.is_empty():
			return
		var nr := get_notice_rect()
		var pad: float = float(DS.SPACE_LG)
		DS.draw_plate(self, nr, DS.PANEL)
		DS.draw_text(self, Rect2(nr.position.x + pad, nr.position.y + pad, nr.size.x - pad * 2.0, 24.0), notice_title, DS.Type.HEADING, DS.INK)
		if not notice_body.is_empty():
			var font: Font = DS.type_font(DS.Type.BODY)
			var fsz: int = DS.type_size(DS.Type.BODY)
			var base := Vector2(nr.position.x + pad, nr.position.y + pad + 24.0 + float(DS.SPACE_SM) + font.get_ascent(fsz))
			draw_multiline_string(font, base, notice_body, HORIZONTAL_ALIGNMENT_LEFT, nr.size.x - pad * 2.0, fsz, -1, DS.INK_2)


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


class ProgressRail extends Control:
	## One 4 px linear bar. The scan flow uses it for timed holds and for progress.
	var ratio: float = 0.0
	var fill: Color = DS.INK

	func _ready() -> void:
		custom_minimum_size = Vector2(0.0, 4.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_ratio(r: float) -> void:
		var k: float = clampf(r, 0.0, 1.0)
		if not is_equal_approx(k, ratio):
			ratio = k
			queue_redraw()

	func _draw() -> void:
		DS.draw_bar(self, Rect2(Vector2.ZERO, size), ratio, fill)


# =============================================================================
# State
# =============================================================================
var _mode: int = Mode.SAMPLE
var _selected_idx: int = 0
var _was_active: bool = false
var _busy: bool = false
## True on a phone with the native capture plugin: the system camera sheet replaces the live preview.
var _native_capture: bool = false
## Seconds the frozen camera photo is held before it is sent. Tests shorten it.
var review_hold_s: float = REVIEW_HOLD_S
var _sub_container: SubViewportContainer = null
var _drop_card: Control = null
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
var _btn_camera_mode: DS.DSButton = null
var _btn_switch_camera: DS.DSButton = null
var _btn_clear_photo: DS.DSButton = null

var _camera: CameraCls = null
var _shot_image: Image = null
var _shot_tex: ImageTexture = null
var _review_tween: Tween = null
var _flash_tween: Tween = null

var _capture_view: CaptureViewCls = null
var _capture_signal: SignalCls = SignalCls.new()
var _capture_state: int = CaptureState.IDLE
var _handoff: HandoffCls = null
var _handoff_target: Callable = Callable()
var _handoff_done: bool = false
## True once the frozen photo has left the camera rect (the hand-off layer carries it).
var _photo_released: bool = false
var _had_lock: bool = false
var _handoff_peer: Control = null
var _shot_subject: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)
var _probe_wait_s: float = 0.0
var _probe_age_s: float = 0.0
var _probe_serial: int = 0
var _lock_step: int = 0
var _was_present: bool = false
## True when the last photo was taken by the lock, false for a press.
var _last_shot_was_auto: bool = false
var _review_rail: ProgressRail = null

var _file_dialog: FileDialog = null
var _imported_photo_path: String = ""
var _imported_photo_tex: ImageTexture = null
var _imported_swatches: Array[Color] = []
var _photo_info_lbl: Label = null
var _status_lbl: Label = null
var _scan_lumi: CompanionWidgetCls = null
var _btn_primary: DS.DSButton = null
var _btn_secondary: DS.DSButton = null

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
	_load_sample_blueprints()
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
	_cancel_review_hold()
	if _preview_driver != null and is_instance_valid(_preview_driver):
		if _preview_driver.get_parent() != null:
			_preview_driver.get_parent().remove_child(_preview_driver)
		_preview_driver.free()
		_preview_driver = null


func _sync_scan_active_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	var show_3d: bool = active and _mode == Mode.SAMPLE
	set_process(show_3d or (active and (_mode == Mode.CAMERA or _mode == Mode.REVIEW)))
	# Behind a camera picture or a photo the stage stays as an empty backdrop, drawn once.
	if _sub_container != null and is_instance_valid(_sub_container):
		_sub_container.mouse_default_cursor_shape = Control.CURSOR_DRAG if _mode == Mode.SAMPLE else Control.CURSOR_ARROW
	if _preview_driver != null and is_instance_valid(_preview_driver):
		_preview_driver.visible = _mode == Mode.SAMPLE
	if _sub_viewport != null and is_instance_valid(_sub_viewport):
		if show_3d:
			_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		else:
			_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if active else SubViewport.UPDATE_DISABLED
	if _preview_driver != null and is_instance_valid(_preview_driver):
		_preview_driver.set_process(show_3d)
	if _scan_lumi != null and is_instance_valid(_scan_lumi):
		_scan_lumi.set_process(active)
	if active and not _was_active:
		_was_active = true
		_on_screen_shown()
	elif not active and _was_active:
		_was_active = false
		_on_screen_hidden()


func _on_screen_shown() -> void:
	set_busy(false)
	if _handoff != null and _handoff.is_active():
		_handoff.cancel()
	if _mode == Mode.REVIEW:
		_shot_image = null
		_shot_tex = null
		_mode = Mode.SAMPLE
	if _can_autostart_camera() and _mode == Mode.SAMPLE:
		enter_camera_mode()
	else:
		_refresh_mode_ui()


func _on_screen_hidden() -> void:
	_cancel_review_hold()
	if _camera != null and is_instance_valid(_camera):
		_camera.stop()
	if _mode == Mode.CAMERA:
		_mode = Mode.SAMPLE


func _process(delta: float) -> void:
	if not visible:
		return
	if _mode == Mode.CAMERA:
		capture_tick(delta)
		return
	if _mode == Mode.REVIEW:
		if _capture_view != null and _capture_view.visible:
			_capture_view.step(delta)
		return
	if _mode != Mode.SAMPLE:
		return
	# Idle: a slow sway around the three-quarter view, so the subject never turns its back.
	if not _orbit_dragging and _turntable_pivot != null:
		_sway_t += delta * 0.45
		_turntable_pivot.rotation = Vector3(STAGE_PITCH, _orbit_yaw + sin(_sway_t) * 0.5, 0.0)


func _unhandled_key_input(event: InputEvent) -> void:
	## Space or Enter presses the primary action, so the shutter works without the mouse.
	if not is_visible_in_tree() or _btn_primary == null or _btn_primary.disabled:
		return
	var ke := event as InputEventKey
	if ke == null or not ke.pressed or ke.echo:
		return
	if ke.keycode == KEY_SPACE or ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER:
		get_viewport().set_input_as_handled()
		_on_primary_pressed()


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


func get_mode() -> int:
	return _mode


func get_camera() -> CameraCls:
	## The camera node, created on first use.
	if _camera == null or not is_instance_valid(_camera):
		_camera = CameraCls.new()
		_camera.name = "LaptopCamera"
		add_child(_camera)
		_camera.state_changed.connect(_on_camera_state_changed)
		_camera.feeds_changed.connect(_refresh_mode_ui)
	return _camera


func get_staged_photo_texture() -> Texture2D:
	## The still picture that is being sent (camera shot or imported photo), or null.
	if _mode == Mode.REVIEW:
		return _shot_tex
	if _mode == Mode.PHOTO:
		return _imported_photo_tex
	return null


func get_primary_caption() -> String:
	return _btn_primary.caption if _btn_primary != null else ""


func is_busy() -> bool:
	return _busy


func set_busy(busy: bool) -> void:
	## While a scan is in flight the actions are locked so one photo is sent once.
	_busy = busy
	_refresh_mode_ui()


func set_native_capture(available: bool) -> void:
	_native_capture = available
	_refresh_mode_ui()


func get_subject_rect() -> Rect2:
	## The crop square that frames the subject, in this control's coordinates.
	if _overlay == null or _stage_region == null:
		return Rect2()
	if _capture_view != null and (_mode == Mode.CAMERA or (_mode == Mode.REVIEW and not _photo_released)):
		var live: Rect2 = _capture_view.get_live_rect()
		return Rect2(live.position + _stage_region.position, live.size)
	var crop: Rect2 = _overlay.get_crop_rect()
	return Rect2(crop.position + _stage_region.position, crop.size)


func get_capture_state() -> int:
	return _capture_state


func get_capture_signal() -> SignalCls:
	return _capture_signal


func get_capture_view() -> CaptureViewCls:
	return _capture_view


func get_handoff() -> HandoffCls:
	## The layer that carries the frozen photo to the next stage, created on first use.
	if _handoff == null or not is_instance_valid(_handoff):
		_handoff = HandoffCls.new()
		_handoff.name = "ScanCaptureHandoff"
		add_child(_handoff)
		_handoff.finished.connect(_on_handoff_finished)
	return _handoff


func is_handoff_active() -> bool:
	return _handoff != null and is_instance_valid(_handoff) and _handoff.is_active()


func was_last_shot_auto() -> bool:
	return _last_shot_was_auto


func set_handoff_target(provider: Callable) -> void:
	## Where the frozen photo comes to rest. `provider` returns a Dictionary with "rect" (in
	## screen coordinates), "mirrored" (whether that stage shows the photo mirrored) and,
	## optionally, "under" (true when that stage already shows the photo there, so the hand-off
	## may dissolve onto it instead of cutting). With no provider the photo goes to the
	## "PhotoOverlay" of the screen beside this one, and to this screen's own framing square
	## when there is none.
	_handoff_target = provider


func get_handoff_target() -> Dictionary:
	if _handoff_target.is_valid():
		var custom: Variant = _handoff_target.call()
		if typeof(custom) == TYPE_DICTIONARY and (custom as Dictionary).has("rect"):
			return custom
	if _handoff_peer == null or not is_instance_valid(_handoff_peer):
		_handoff_peer = null
		var host: Node = get_parent()
		if host != null:
			for sib in host.get_children():
				if sib == self or not (sib is Control):
					continue
				var found: Node = sib.find_child("PhotoOverlay", true, false)
				if found is StageOverlay:
					_handoff_peer = found as Control
					break
	if _handoff_peer != null and _handoff_peer.is_visible_in_tree():
		var peer := _handoff_peer as StageOverlay
		var pc: Rect2 = peer.get_crop_rect()
		var shown: bool = peer.picture_kind != 0 and peer.picture_texture != null and not peer.picture_hidden
		return {"rect": Rect2(peer.get_global_position() + pc.position, pc.size), "mirrored": peer.picture_mirrored, "under": shown}
	if _overlay != null:
		var crop: Rect2 = _overlay.get_crop_rect()
		return {"rect": Rect2(_overlay.get_global_position() + crop.position, crop.size), "mirrored": true}
	return {}


func enter_camera_mode(feed_index: int = -1) -> void:
	## Shows the live camera in the framing square and switches the camera on. With no index the
	## laptop's own camera is used.
	_cancel_review_hold()
	_shot_image = null
	_shot_tex = null
	if has_imported_photo():
		_drop_imported_photo()
	_mode = Mode.CAMERA
	get_camera().start(feed_index)
	_reset_capture()
	_refresh_mode_ui()
	_sync_scan_active_state()


static func auto_capture_from_env() -> bool:
	## On unless SCANMON_AUTO_CAPTURE is 0, false, off or no. Read once, when the game starts.
	var raw: String = OS.get_environment(AUTO_CAPTURE_ENV).strip_edges().to_lower()
	return not (raw == "0" or raw == "false" or raw == "off" or raw == "no")


func capture_tick(dt: float) -> void:
	## One frame of the camera stage: read the probe when a new one is in, move the lock, draw,
	## and take the photo when the lock completes. `_process` calls it; tests call it with a
	## fixed step.
	if _mode != Mode.CAMERA or _camera == null or _capture_view == null:
		return
	_camera.tick(dt)
	if not _camera.is_live():
		_capture_view.show_starting()
		_capture_view.step(dt)
		return
	_probe_wait_s += dt
	_probe_age_s += dt
	if _probe_wait_s >= SignalCls.SAMPLE_INTERVAL_S:
		_probe_wait_s = 0.0
		_camera.request_probe()
	var serial: int = _camera.get_probe_serial()
	if serial != _probe_serial:
		_probe_serial = serial
		_capture_signal.push_sample(_camera.get_probe_bytes(), _camera.get_probe_stride(), _probe_age_s)
		_probe_age_s = 0.0
	_capture_signal.advance(dt)
	_capture_view.show_signal(_capture_signal)
	_capture_view.step(dt)
	_follow_signal()
	if _capture_signal.lock_complete and auto_capture and not _busy:
		capture_cue.emit("locked", 1.0)
		take_photo(true)


func _reset_capture() -> void:
	_capture_signal.reset()
	_handoff_done = false
	_photo_released = false
	_had_lock = false
	_probe_wait_s = SignalCls.SAMPLE_INTERVAL_S
	_probe_age_s = 0.0
	_probe_serial = _camera.get_probe_serial() if _camera != null else 0
	_lock_step = 0
	_was_present = false
	_shot_subject = Rect2(0.0, 0.0, 1.0, 1.0)
	if _capture_view != null:
		_capture_view.reset_motion()
		_capture_view.show_starting()
	_set_capture_state(CaptureState.SEARCHING)


func _set_capture_state(next: int) -> void:
	if next == _capture_state:
		return
	_capture_state = next
	capture_state_changed.emit(next)


func _follow_signal() -> void:
	## Names the state from the signal and raises the cues that go with it.
	match _capture_signal.state:
		SignalCls.State.FOUND:
			_set_capture_state(CaptureState.FOUND)
		SignalCls.State.LOCKING:
			_set_capture_state(CaptureState.LOCKING)
		_:
			_set_capture_state(CaptureState.SEARCHING)
	if _capture_signal.present and not _was_present:
		capture_cue.emit("found", 1.0)
	_was_present = _capture_signal.present
	var lock_step: int = int(_capture_signal.lock_progress * 4.0)
	if lock_step > _lock_step and lock_step < 4:
		capture_cue.emit("lock_step", 1.0 + 0.12 * float(lock_step))
		_had_lock = true
	elif _had_lock and _capture_signal.lock_progress <= 0.0:
		capture_cue.emit("lost", 1.0)
		_had_lock = false
	_lock_step = lock_step


func take_photo(by_lock: bool = false) -> bool:
	## Freezes the current camera frame and sends it. With a review hold set, it is sent after
	## that many seconds unless the player retakes. `by_lock` is true when the lock took it.
	if _mode != Mode.CAMERA or _camera == null or not _camera.is_live():
		return false
	var img: Image = _camera.capture_image()
	if img == null or img.is_empty():
		set_status_message("The camera gave no picture. Try again.")
		return false
	_shot_image = img
	_shot_tex = ImageTexture.create_from_image(img)
	_imported_swatches = _sample_image_swatches(img)
	_shot_subject = _capture_signal.subject if _capture_signal.present else Rect2(0.0, 0.0, 1.0, 1.0)
	_last_shot_was_auto = by_lock
	_handoff_done = false
	_photo_released = false
	_mode = Mode.REVIEW
	_camera.stop()
	_set_capture_state(CaptureState.CAPTURED)
	if _capture_view != null:
		_capture_view.picture = _shot_tex
		_capture_view.show_captured(_shot_subject)
	shutter_fired.emit()
	_play_shutter_flash()
	_refresh_mode_ui()
	if review_hold_s > 0.0:
		_start_review_hold()
	else:
		hatch_staged_photo()
	return true


func retake_photo() -> void:
	if _mode == Mode.REVIEW:
		enter_camera_mode()


func hatch_staged_photo() -> void:
	## Sends the frozen camera photo now.
	if _mode != Mode.REVIEW or _shot_image == null or _busy:
		return
	_cancel_review_hold()
	set_busy(true)
	set_status_message("Sending your photo.")
	_begin_handoff()
	camera_photo_scan_requested.emit(_shot_image)


func _begin_handoff() -> void:
	## The frozen photo leaves the camera rect for the place the next stage shows it. Set up
	## before the photo is sent (it costs nothing), so it is on screen in the first frame drawn
	## after the send.
	_photo_released = true
	if _capture_view == null or _shot_tex == null or not is_inside_tree():
		_handoff_done = true
		_refresh_mode_ui()
		return
	var live: Rect2 = _capture_view.get_live_rect()
	var from := Rect2(_capture_view.get_global_position() + live.position, live.size)
	_set_capture_state(CaptureState.HANDOFF)
	get_handoff().begin(_shot_tex, from, _shot_subject, get_handoff_target, review_hold_s <= 0.0)
	_refresh_mode_ui()


func _on_handoff_finished() -> void:
	_handoff_done = true
	_set_capture_state(CaptureState.IDLE)
	_refresh_mode_ui()
	handoff_finished.emit()


func select_preset(idx: int) -> void:
	_selected_idx = clampi(idx, 0, SUBJECT_PRESETS.size() - 1)
	if _mode == Mode.SAMPLE:
		_mount_sample_creature(_find_blueprint(String(SUBJECT_PRESETS[_selected_idx]["species_id"])))
	_refresh_mode_ui()


func show_sample(idx: int) -> void:
	## Leaves the camera or a staged photo and shows one of the sample creatures.
	_cancel_review_hold()
	if _camera != null and is_instance_valid(_camera):
		_camera.stop()
	_shot_image = null
	_shot_tex = null
	if has_imported_photo():
		_drop_imported_photo()
	_mode = Mode.SAMPLE
	select_preset(idx)
	_sync_scan_active_state()


func get_selected_preset() -> Dictionary:
	return SUBJECT_PRESETS[_selected_idx]


func set_status_message(msg: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = clean_copy(msg)
	if _scan_lumi != null:
		var low := msg.to_lower()
		if low.contains("ready") or low.contains("copied") or low.contains("nice"):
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
		set_status_message("That file is not a picture I can read. Use JPG, PNG or WebP.")
		return false

	var sq: Image = CameraCls.crop_center_square(img)
	if sq.get_width() > 512:
		sq.resize(512, 512, Image.INTERPOLATE_LANCZOS)

	_cancel_review_hold()
	if _camera != null and is_instance_valid(_camera):
		_camera.stop()
	_shot_image = null
	_shot_tex = null
	_imported_photo_path = clean_p
	_imported_photo_tex = ImageTexture.create_from_image(sq)
	_imported_swatches = _sample_image_swatches(sq)
	_mode = Mode.PHOTO
	if _photo_info_lbl != null:
		_photo_info_lbl.text = "%s is ready to hatch." % clean_p.get_file()
	_refresh_mode_ui()
	_sync_scan_active_state()
	return true


func clear_imported_photo() -> void:
	_drop_imported_photo()
	if _can_autostart_camera() and is_visible_in_tree():
		enter_camera_mode()
		return
	_mode = Mode.SAMPLE
	select_preset(_selected_idx)
	_sync_scan_active_state()


func _can_autostart_camera() -> bool:
	## Only a normal game run switches the camera on by itself. A tool script driving the tree
	## (tests, benches, screenshot captures) asks for the camera when it wants one.
	if not camera_autostart or _native_capture or CameraCls.is_headless():
		return false
	return not is_inside_tree() or get_tree().get_script() == null


func _drop_imported_photo() -> void:
	_imported_photo_path = ""
	_imported_photo_tex = null
	_imported_swatches.clear()
	if _photo_info_lbl != null:
		_photo_info_lbl.text = "Drag a JPG, PNG or WebP photo onto this window."


# =============================================================================
# Mode: what the stage, the buttons and Lumi show
# =============================================================================
func _refresh_mode_ui() -> void:
	if _overlay == null or _btn_primary == null:
		return
	var preset: Dictionary = SUBJECT_PRESETS[_selected_idx]
	var cam_state: int = _camera.get_state() if (_camera != null and is_instance_valid(_camera)) else CameraCls.State.OFF
	var cam_live: bool = cam_state == CameraCls.State.LIVE
	var notice_title: String = ""
	var notice_body: String = ""

	match _mode:
		Mode.CAMERA:
			_overlay.picture_kind = 1
			_overlay.picture_texture = _camera.get_preview_texture() if cam_live else null
			_overlay.picture_mirrored = true
			_overlay.swatch_colors = []
			# The camera stage draws the picture, its state and its prompt (ScanCaptureView).
			_overlay.tag_text = ""
			_overlay.caption_text = ""
			match cam_state:
				CameraCls.State.LIVE:
					_btn_primary.set_caption("Take photo")
					if auto_capture:
						set_status_message("Hold up an object. I take the photo once it is still.")
					else:
						set_status_message("Hold up an object, then take the photo.")
				CameraCls.State.NO_CAMERA:
					notice_title = "No camera found"
					notice_body = CameraCls.MSG_NO_CAMERA
					_btn_primary.set_caption("Look for a camera again")
					set_status_message("I cannot find a camera. Use a photo, your phone, or try a sample.")
				CameraCls.State.BLOCKED:
					notice_title = "The camera is blocked"
					notice_body = CameraCls.MSG_BLOCKED
					_btn_primary.set_caption("Try the camera again")
					set_status_message("I cannot see through the camera yet.")
				_:
					notice_title = "Starting the camera"
					notice_body = "If macOS asks to use the camera, choose Allow."
					_btn_primary.set_caption("Take photo")
					set_status_message("Starting the camera.")
		Mode.REVIEW:
			_overlay.picture_kind = 2
			_overlay.picture_texture = _shot_tex
			_overlay.picture_mirrored = true
			_overlay.swatch_colors.clear()
			if _handoff_done:
				_overlay.swatch_colors.assign(_imported_swatches)
			# Until the photo has been handed on, the camera stage still shows it, frozen.
			_overlay.tag_text = "YOUR PHOTO" if _handoff_done else ""
			_overlay.caption_text = "Hatching this photo" if _handoff_done else ""
			_btn_primary.set_caption("Hatch this photo")
			if not _busy:
				set_status_message("Nice shot. I will hatch it in a moment, or you can retake it.")
		Mode.PHOTO:
			_overlay.picture_kind = 2
			_overlay.picture_texture = _imported_photo_tex
			_overlay.picture_mirrored = false
			_overlay.swatch_colors = _imported_swatches.duplicate()
			_overlay.tag_text = "YOUR PHOTO"
			_overlay.caption_text = _imported_photo_path.get_file()
			_btn_primary.set_caption("Hatch this photo")
			if not _busy:
				set_status_message("Photo ready. Hatch it when you are ready.")
		_:
			var bp: Dictionary = _find_blueprint(String(preset["species_id"]))
			_overlay.picture_kind = 0
			_overlay.picture_texture = null
			_overlay.swatch_colors = _swatch_colors_for(bp)
			_overlay.tag_text = "SAMPLE CREATURE · DRAG TO TURN"
			_overlay.caption_text = "%s · %s" % [String(preset["label"]), String(preset["origin"])]
			if _native_capture:
				_btn_primary.set_caption("Scan with camera")
				set_status_message("Scan any object with the camera, or hatch this sample creature.")
			else:
				_btn_primary.set_caption("Hatch this sample")
				set_status_message("This is a sample creature. Hatch it to play without a camera.")
	var staged: bool = _mode == Mode.CAMERA or (_mode == Mode.REVIEW and not _photo_released)
	_overlay.picture_hidden = staged
	if _capture_view != null:
		_capture_view.visible = staged
		if _mode == Mode.CAMERA:
			_capture_view.picture = _camera.get_preview_texture() if cam_live else null
			if not cam_live:
				_capture_view.show_starting()
		_capture_view.queue_redraw()
	if not staged and _mode != Mode.REVIEW:
		_set_capture_state(CaptureState.IDLE)
	_overlay.notice_title = notice_title
	_overlay.notice_body = notice_body
	_overlay.queue_redraw()

	var starting: bool = _mode == Mode.CAMERA and cam_state == CameraCls.State.STARTING
	_btn_primary.set_disabled(_busy or starting)
	if _btn_secondary != null:
		var sample_alt: bool = _native_capture and _mode == Mode.SAMPLE
		_btn_secondary.visible = _mode == Mode.REVIEW or sample_alt
		_btn_secondary.set_caption("Hatch this sample" if sample_alt else "Retake")
		_btn_secondary.set_disabled(_busy)
	if _review_rail != null:
		_review_rail.visible = _mode == Mode.REVIEW
	if _drop_card != null:
		# A photo is already taken: the card would only push Retake off a short window.
		_drop_card.visible = _mode != Mode.REVIEW
	if _btn_camera_mode != null:
		_btn_camera_mode.visible = not _native_capture
		_btn_camera_mode.set_active(_mode == Mode.CAMERA or _mode == Mode.REVIEW)
	for i in range(_preset_buttons.size()):
		_preset_buttons[i].set_active(i == _selected_idx and _mode == Mode.SAMPLE)
	if _btn_switch_camera != null:
		_btn_switch_camera.visible = _mode == Mode.CAMERA and _camera != null and _camera.get_feed_count() > 1
	if _btn_clear_photo != null:
		_btn_clear_photo.visible = _mode == Mode.PHOTO


func _on_camera_state_changed(_state: int, _message: String) -> void:
	_refresh_mode_ui()


func _on_primary_pressed() -> void:
	if _busy:
		return
	match _mode:
		Mode.CAMERA:
			if _camera != null and _camera.is_live():
				take_photo()
			else:
				get_camera().retry()
				_refresh_mode_ui()
		Mode.REVIEW:
			hatch_staged_photo()
		Mode.PHOTO:
			set_busy(true)
			set_status_message("Sending your photo.")
			photo_file_scan_requested.emit(_imported_photo_path)
		_:
			capture_subject_requested.emit(String(SUBJECT_PRESETS[_selected_idx]["id"]), _native_capture)


func _on_secondary_pressed() -> void:
	if _busy:
		return
	if _mode == Mode.REVIEW:
		retake_photo()
	elif _mode == Mode.SAMPLE:
		capture_subject_requested.emit(String(SUBJECT_PRESETS[_selected_idx]["id"]), false)


func _start_review_hold() -> void:
	_cancel_review_hold()
	if _review_rail == null or not is_inside_tree():
		return
	_review_rail.set_ratio(0.0)
	_review_tween = create_tween()
	_review_tween.tween_method(_review_rail.set_ratio, 0.0, 1.0, maxf(0.05, review_hold_s))
	_review_tween.tween_callback(hatch_staged_photo)


func _cancel_review_hold() -> void:
	if _review_tween != null and _review_tween.is_valid():
		_review_tween.kill()
	_review_tween = null


func _play_shutter_flash() -> void:
	if _capture_view == null or not is_inside_tree():
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_method(_capture_view.set_flash, HandoffCls.FLASH_PEAK, 0.0, HandoffCls.FLASH_S)


# =============================================================================
# Layout
# =============================================================================
func _build_layout() -> void:
	# 1. Full-bleed 3D stage for the sample creatures.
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

	# 2. Stage region (left of the panel, under the header): picture, framing guide, mode row.
	_stage_region = Control.new()
	_stage_region.name = "StageRegion"
	_stage_region.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_region.anchor_right = 1.0
	_stage_region.anchor_bottom = 1.0
	_stage_region.offset_top = FLOW_TOP
	_stage_region.offset_right = -(PANEL_W + FLOW_MARGIN)
	add_child(_stage_region)

	_capture_view = CaptureViewCls.new()
	_capture_view.name = "ScanCaptureView"
	_capture_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_capture_view.visible = false
	_stage_region.add_child(_capture_view)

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
	_btn_camera_mode = DS.make_button("Camera", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM)
	_btn_camera_mode.name = "CameraModeButton"
	_btn_camera_mode.pressed.connect(enter_camera_mode)
	_preset_row.add_child(_btn_camera_mode)
	var samples_chip := DS.make_stat_chip("Samples")
	samples_chip.name = "SamplesChip"
	samples_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_preset_row.add_child(samples_chip)
	_preset_buttons.clear()
	for i in range(SUBJECT_PRESETS.size()):
		var p: Dictionary = SUBJECT_PRESETS[i]
		var pb := DS.make_button(String(p["label"]), DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM)
		pb.name = "Preset_%s" % String(p["id"])
		var cap_i: int = i
		pb.pressed.connect(func(): show_sample(cap_i))
		_preset_row.add_child(pb)
		_preset_buttons.append(pb)
	_btn_switch_camera = DS.make_button("Switch camera", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", DS.BTN_H_SM)
	_btn_switch_camera.name = "SwitchCameraButton"
	_btn_switch_camera.visible = false
	_btn_switch_camera.pressed.connect(func(): get_camera().switch_to_next_feed())
	_preset_row.add_child(_btn_switch_camera)
	_btn_clear_photo = DS.make_button("Remove photo", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", DS.BTN_H_SM)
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

	# 4. Docked panel (right): the two fallbacks, Lumi, the actions.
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

	# 4a. Use a photo
	var drop_card := DS.DSCard.new()
	drop_card.name = "PhotoDropCard"
	drop_card.configure_card(DS.SIGNAL, false, DS.SPACE_LG, DS.SPACE_MD)
	col.add_child(drop_card)
	_drop_card = drop_card
	drop_card.body.add_child(DS.make_label("USE A PHOTO", DS.Type.CAPTION, DS.INK_3))
	_photo_info_lbl = DS.make_label("Drag a JPG, PNG or WebP photo onto this window.", DS.Type.BODY, DS.INK_2)
	_photo_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	drop_card.body.add_child(_photo_info_lbl)
	var btn_pick := DS.make_button("Choose a photo", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM)
	btn_pick.name = "ImportPhotoButton"
	btn_pick.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	btn_pick.pressed.connect(_open_file_picker)
	drop_card.body.add_child(btn_pick)

	# 4b. Use your phone
	var qr_card := DS.DSCard.new()
	qr_card.name = "QRPhoneCompanionCard"
	qr_card.configure_card(DS.SIGNAL, false, DS.SPACE_LG, DS.SPACE_MD)
	col.add_child(qr_card)
	qr_card.body.add_child(DS.make_label("USE YOUR PHONE", DS.Type.CAPTION, DS.INK_3))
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
	qr_col.add_child(DS.make_label("Scan with your phone", DS.Type.LABEL, DS.INK))
	var qr_desc := DS.make_label("Point the phone camera at this code, then photograph any object.", DS.Type.BODY, DS.INK_2)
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
		set_status_message("Copied the phone link.")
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

	_review_rail = ProgressRail.new()
	_review_rail.name = "ReviewHoldRail"
	_review_rail.fill = DS.SIGNAL
	_review_rail.visible = false
	pinned.add_child(_review_rail)

	_btn_primary = DS.make_button("Take photo", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "SPACE", DS.BTN_H_LG)
	_btn_primary.name = "PrimaryScanButton"
	_btn_primary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_primary.pressed.connect(_on_primary_pressed)
	pinned.add_child(_btn_primary)

	_btn_secondary = DS.make_button("Retake", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H)
	_btn_secondary.name = "RetakeButton"
	_btn_secondary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_secondary.visible = false
	_btn_secondary.pressed.connect(_on_secondary_pressed)
	pinned.add_child(_btn_secondary)

	# Native FileDialog for desktop photo import.
	_file_dialog = FileDialog.new()
	_file_dialog.name = "PhotoImportDialog"
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.title = "Choose a photo of an object"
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
# Sample creatures
# =============================================================================
func _load_sample_blueprints() -> void:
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


func _mount_sample_creature(bp: Dictionary) -> void:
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
	if _mode != Mode.SAMPLE:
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
	if not is_visible_in_tree() or files.is_empty() or _busy:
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
