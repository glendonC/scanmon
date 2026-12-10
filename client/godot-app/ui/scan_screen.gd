class_name ScanScreen
extends Control
## Screen 1: SCAN - Leica / Halide-Inspired Desktop Optical Scan Studio (UI System v5).
##
## Features:
##   1. Real 3D Specimen Preview Stage (`SubViewport` with deactivated Jolt physics &
## `UPDATE_DISABLED` whenever closed - ZERO flat 2D clipart!).
##   2. Real Drag-and-Drop (`window.files_dropped`) + native `FileDialog` photo import with
##      square optical crop reticle preview, live 4-swatch palette extraction & live gateway
##      vision hatching (`POST /v1/scans`).
##   3. Prominent Instant QR Phone Companion Scanner Card with a genuine pure-GDScript
##      ISO/IEC 18004 QR Code encoder pointing to `http://<LAN_IP>:<PORT>/join/<ROOM_CODE>`.
##   4. Smooth `FadedScrollContainer` on the right optical studio deck (zero hard-clipping).

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const CompanionWidgetCls = preload("res://ui/optical_companion_widget.gd")
const PillBtnCls = preload("res://ui/scanmon_pill_button.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")

signal capture_subject_requested(preset_id: String, use_live_gateway: bool)
signal photo_file_scan_requested(image_path: String)
signal back_to_inspect_pressed
signal jump_to_play_pressed

const SUBJECT_PRESETS: Array[Dictionary] = [
	{
		"id": "ceramic_mug",
		"label": "Kilnmug",
		"origin": "Glazed terracotta stoneware mug",
		"material": "ceramic_mineral",
		"swatch": ["#C85D3B", "#F2E9DB", "#5A3828", "#E6B499"],
		"species_id": "species_kilnmug",
	},
	{
		"id": "copper_spring",
		"label": "Voltcoil",
		"origin": "Coiled copper-steel spring",
		"material": "metal_alloy",
		"swatch": ["#1F7DA8", "#C86B3C", "#1E2936", "#7CE5FF"],
		"species_id": "species_voltcoil",
	},
	{
		"id": "wool_bolster",
		"label": "Plushdamper",
		"origin": "Quilted sage wool cushion",
		"material": "organic_fibrous",
		"swatch": ["#4D9676", "#EFECE2", "#2C4D40", "#A6D9BC"],
		"species_id": "species_plushdamper",
	},
	{
		"id": "optical_prism",
		"label": "Lumenfacet",
		"origin": "Faceted borosilicate glass prism",
		"material": "glass_crystalline",
		"swatch": ["#7B5CE0", "#E9EDFF", "#272348", "#8AD8FF"],
		"species_id": "species_lumenfacet",
	},
]


# =============================================================================
# Inner Control 1: Leica / Halide Optical Reticle & Crop Overlay (Over 3D OR Photo!)
# (Uses shared `ScanmonDS.QRCodeView` for ISO/IEC 18004 QR rendering - zero duplication!)
# =============================================================================
class OpticalReticleOverlay extends Control:
	var accent_color: Color = Color("#D85A34")
	var photo_mode: bool = false
	var photo_texture: Texture2D = null
	var photo_caption: String = ""
	var subject_label: String = "Kilnmug"
	var drag_hover: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x < 80.0 or size.y < 80.0:
			return
		var w: float = size.x
		var h: float = size.y
		var cx: float = w * 0.5
		var cy: float = h * 0.47
		var crop_side: float = minf(w - 108.0, h - 168.0)
		crop_side = clampf(crop_side, 180.0, 460.0)
		var crop_rect := Rect2(cx - crop_side * 0.5, cy - crop_side * 0.5, crop_side, crop_side)

		# If a real user photo is loaded, draw square optical-cropped photograph inside viewfinder!
		if photo_mode and photo_texture != null:
			draw_rect(Rect2(Vector2.ZERO, size), Color(0.032, 0.038, 0.052, 0.96), true)
			draw_texture_rect(photo_texture, crop_rect, false)
			# Crisp 1px image inset outline + subtle corner crop dim outside square
			draw_rect(crop_rect, Color(1.0, 1.0, 1.0, 0.22), false, 1.0)
			# Rule-of-thirds optical hairlines inside photo crop
			for k in [1, 2]:
				var gx: float = crop_rect.position.x + crop_rect.size.x * (float(k) / 3.0)
				var gy: float = crop_rect.position.y + crop_rect.size.y * (float(k) / 3.0)
				draw_line(Vector2(gx, crop_rect.position.y), Vector2(gx, crop_rect.end.y), Color(1.0, 1.0, 1.0, 0.14), 1.0, true)
				draw_line(Vector2(crop_rect.position.x, gy), Vector2(crop_rect.end.x, gy), Color(1.0, 1.0, 1.0, 0.14), 1.0, true)
		else:
			# Subtle circular Leica lens aperture rings framing the real 3D specimen stage!
			var ring_r: float = crop_side * 0.52
			draw_arc(Vector2(cx, cy), ring_r, 0.0, TAU, 72, Color(0.961, 0.953, 0.933, 0.11), 1.0, true)
			draw_arc(Vector2(cx, cy), ring_r * 0.72, 0.0, TAU, 56, Color(0.961, 0.953, 0.933, 0.06), 1.0, true)

		# Precision Leica viewfinder corner brackets
		var brk: float = 22.0
		var bcol: Color = accent_color if drag_hover else Color(0.961, 0.953, 0.933, 0.62 if photo_mode else 0.42)
		var x0: float = crop_rect.position.x
		var y0: float = crop_rect.position.y
		var x1: float = crop_rect.end.x
		var y1: float = crop_rect.end.y
		var bw: float = 1.8 if (photo_mode or drag_hover) else 1.25
		# TL
		draw_line(Vector2(x0, y0), Vector2(x0 + brk, y0), bcol, bw, true)
		draw_line(Vector2(x0, y0), Vector2(x0, y0 + brk), bcol, bw, true)
		# TR
		draw_line(Vector2(x1, y0), Vector2(x1 - brk, y0), bcol, bw, true)
		draw_line(Vector2(x1, y0), Vector2(x1, y0 + brk), bcol, bw, true)
		# BL
		draw_line(Vector2(x0, y1), Vector2(x0 + brk, y1), bcol, bw, true)
		draw_line(Vector2(x0, y1), Vector2(x0, y1 - brk), bcol, bw, true)
		# BR
		draw_line(Vector2(x1, y1), Vector2(x1 - brk, y1), bcol, bw, true)
		draw_line(Vector2(x1, y1), Vector2(x1, y1 - brk), bcol, bw, true)

		# Subtle center optical focus ticks
		var cross_col := Color(0.961, 0.953, 0.933, 0.24)
		draw_line(Vector2(cx - 8.0, cy), Vector2(cx - 3.0, cy), cross_col, 1.0, true)
		draw_line(Vector2(cx + 3.0, cy), Vector2(cx + 8.0, cy), cross_col, 1.0, true)
		draw_line(Vector2(cx, cy - 8.0), Vector2(cx, cy - 3.0), cross_col, 1.0, true)
		draw_line(Vector2(cx, cy + 3.0), Vector2(cx, cy + 8.0), cross_col, 1.0, true)

		# Top-left & top-right minimal Halide camera telemetry bar
		var mono := UIKit.font_mono()
		var mono_med := UIKit.font_mono_med()
		var mode_tag := "PHOTO CROP · 784×784 READY" if photo_mode else "3D SPECIMEN STAGE · DRAG TO ORBIT"
		draw_circle(Vector2(24.0, 22.0), 3.0, UIKit.V5_ALLY_JADE if photo_mode else accent_color)
		draw_string(mono_med, Vector2(34.0, 26.0), mode_tag, HORIZONTAL_ALIGNMENT_LEFT, 340.0, 10, Color(0.961, 0.953, 0.933, 0.78))
		var spec_tag := "28MM  f/2.0  EXIF-STRIPPED"
		var sw := mono.get_string_size(spec_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		draw_string(mono, Vector2(w - sw - 22.0, 25.0), spec_tag, HORIZONTAL_ALIGNMENT_LEFT, 240.0, 9, Color(0.961, 0.953, 0.933, 0.48))

		# Subtle caption cleanly below crop reticle & 3D feet
		var cap_main: String = photo_caption if (photo_mode and not photo_caption.is_empty()) else ("%s · Live 3D Calibration Model" % subject_label)
		var reg := UIKit.font_medium()
		var tw := reg.get_string_size(cap_main, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var cap_y: float = minf(h - 60.0, y1 + 48.0)
		draw_string(reg, Vector2(cx - tw * 0.5, cap_y), cap_main, HORIZONTAL_ALIGNMENT_LEFT, w - 48.0, 12, UIKit.V4_INK_PRIMARY)


class ScanPigmentDots extends Control:
	var hexes: Array[String] = ["#C85D3B", "#F2E9DB", "#5A3828", "#E6B499"]

	func _ready() -> void:
		custom_minimum_size = Vector2(116, 22)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		for i in range(mini(4, hexes.size())):
			var center := Vector2(10.0 + float(i) * 26.0, size.y * 0.5)
			draw_circle(center, 7.5, Color(hexes[i]))
			draw_arc(center, 7.5, 0.0, TAU, 24, UIKit.V4_HAIRLINE_HI, 1.0, true)


# =============================================================================
# ScanScreen State & Controls
# =============================================================================
var _selected_idx: int = 0
var _stage_bg: ColorRect = null
var _sub_container: SubViewportContainer = null
var _sub_viewport: SubViewport = null
var _stage_root: Node3D = null
var _turntable_pivot: Node3D = null
var _stage_cam: Camera3D = null
var _preview_driver: RigDriver = null
var _orbit_yaw: float = 0.58
var _orbit_dragging: bool = false
var _reticle_overlay: OpticalReticleOverlay = null
var _preset_buttons: Array[PillBtnCls] = []
var _btn_clear_photo: PillBtnCls = null

# Photo Import / Drag-and-Drop State
var _file_dialog: FileDialog = null
var _imported_photo_path: String = ""
var _imported_photo_tex: ImageTexture = null
var _imported_swatches: Array[String] = []
var _photo_info_lbl: Label = null
var _material_badge: Label = null
var _origin_lbl: Label = null
var _dots: ScanPigmentDots = null
var _status_lbl: Label = null
var _scan_lumi: CompanionWidgetCls = null
var _btn_capture: PillBtnCls = null
var _btn_gateway: PillBtnCls = null

# Instant QR Phone Companion Card (shared ScanmonDS.QRCodeView)
var _qr_canvas: DS.QRCodeView = null
var _qr_url_lbl: Label = null
var _qr_room_badge: Label = null
var _companion_url: String = ""
var _companion_room_code: String = "NYC1"
var _companion_server_url: String = "http://127.0.0.1:8787"
var _companion_lan_token: String = ""
var _golden_blueprints: Array = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_load_calibration_blueprints()
	_build_layout()
	_refresh_companion_url()
	select_preset(0)
	visibility_changed.connect(_sync_scan_active_state)
	_sync_scan_active_state()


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
	if not _orbit_dragging and _turntable_pivot != null:
		_orbit_yaw += delta * 0.28
		_turntable_pivot.rotation = Vector3(-0.14, _orbit_yaw, 0.0)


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


func select_preset(idx: int) -> void:
	_selected_idx = clampi(idx, 0, SUBJECT_PRESETS.size() - 1)
	var p: Dictionary = SUBJECT_PRESETS[_selected_idx]
	var pal := UIKit.get_material_palette(String(p["material"]))
	var accent: Color = pal.get("accent", UIKit.V4_ACCENT)
	var field_col: Color = pal.get("field", Color("#221714"))

	if _stage_bg != null:
		_stage_bg.color = field_col.darkened(0.68)
	if _reticle_overlay != null:
		_reticle_overlay.accent_color = accent
		_reticle_overlay.subject_label = String(p["label"])
		_reticle_overlay.queue_redraw()
	if _imported_photo_tex == null:
		_mount_calibration_specimen(String(p["species_id"]))
		if _material_badge != null:
			_material_badge.text = String(p["material"]).replace("_", " ").to_upper()
			_material_badge.add_theme_color_override("font_color", accent.lightened(0.22))
		if _origin_lbl != null:
			_origin_lbl.text = String(p["origin"])
		if _dots != null:
			var arr: Array[String] = []
			for hx in (p["swatch"] as Array):
				arr.append(String(hx))
			_dots.hexes = arr
			_dots.queue_redraw()
		if _status_lbl != null:
			_status_lbl.text = "Ready · Drop a photo, snap QR on phone, or hatch 3D calibration"
	for i in range(_preset_buttons.size()):
		var b := _preset_buttons[i]
		b.is_active_chip = (i == _selected_idx and _imported_photo_tex == null)
		b.accent_color = accent
		b.set_variant(PillBtnCls.VariantStyle.LIGHT if b.is_active_chip else PillBtnCls.VariantStyle.CHIP_COMPACT)


func get_selected_preset() -> Dictionary:
	return SUBJECT_PRESETS[_selected_idx]


func set_status_message(msg: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg
	if _scan_lumi != null:
		var low := msg.to_lower()
		if low.contains("analyz") or low.contains("vision") or low.contains("thinking") or low.contains("distill"):
			_scan_lumi.set_mood("thinking")
		elif low.contains("staged") or low.contains("copied") or low.contains("complete"):
			_scan_lumi.set_mood("excited")
		else:
			_scan_lumi.set_mood("curious")


func set_companion_form(form_id: String) -> void:
	if _scan_lumi != null:
		_scan_lumi.set_form(form_id)


func set_companion_mood(mood_id: String) -> void:
	if _scan_lumi != null:
		_scan_lumi.set_mood(mood_id)


func load_photo_from_path(path: String) -> bool:
	var clean_p := path.strip_edges()
	if clean_p.is_empty() or not FileAccess.file_exists(clean_p):
		set_status_message("Could not read image file.")
		return false
	var img := Image.new()
	var err := img.load(clean_p)
	if err != OK or img.is_empty():
		set_status_message("Unsupported image format — use JPG, PNG, or WebP.")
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

	if _reticle_overlay != null:
		_reticle_overlay.photo_mode = true
		_reticle_overlay.photo_texture = _imported_photo_tex
		_reticle_overlay.photo_caption = "%s  ·  %d×%d → 784×784 Optical Crop" % [clean_p.get_file(), orig_w, orig_h]
		_reticle_overlay.queue_redraw()
	if _sub_container != null:
		_sub_container.visible = false
	if _btn_clear_photo != null:
		_btn_clear_photo.visible = true
	if _photo_info_lbl != null:
		_photo_info_lbl.text = "%s (%d×%d) staged · ready for Vision hatch" % [clean_p.get_file(), orig_w, orig_h]
		_photo_info_lbl.add_theme_color_override("font_color", UIKit.V5_ALLY_JADE)
	if _material_badge != null:
		_material_badge.text = "PHOTO STAGED · VISION READY"
		_material_badge.add_theme_color_override("font_color", UIKit.V5_ALLY_JADE)
	if _origin_lbl != null:
		_origin_lbl.text = clean_p.get_file()
	if _dots != null and not _imported_swatches.is_empty():
		_dots.hexes = _imported_swatches
		_dots.queue_redraw()
	if _btn_capture != null:
		_btn_capture.set_caption("HATCH PHOTO LIVE")
	set_status_message("Photo framed & center-cropped · Click HATCH PHOTO LIVE to awaken")
	_sync_scan_active_state()
	return true


func clear_imported_photo() -> void:
	_imported_photo_path = ""
	_imported_photo_tex = null
	_imported_swatches.clear()
	if _reticle_overlay != null:
		_reticle_overlay.photo_mode = false
		_reticle_overlay.photo_texture = null
		_reticle_overlay.photo_caption = ""
		_reticle_overlay.queue_redraw()
	if _sub_container != null:
		_sub_container.visible = true
	if _btn_clear_photo != null:
		_btn_clear_photo.visible = false
	if _photo_info_lbl != null:
		_photo_info_lbl.text = "Drag & drop any JPG, PNG, or WebP photo here"
		_photo_info_lbl.add_theme_color_override("font_color", UIKit.V4_INK_SECONDARY)
	if _btn_capture != null:
		_btn_capture.set_caption("HATCH THIS SPECIMEN")
	select_preset(_selected_idx)
	_sync_scan_active_state()


# =============================================================================
# Internal Layout Construction (v5 Leica / Halide Desktop Optical Scan Studio)
# =============================================================================

func _build_layout() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UIKit.V4_BG_SOLID
	add_child(bg)

	var main_v := VBoxContainer.new()
	main_v.set_anchors_preset(Control.PRESET_FULL_RECT)
	main_v.add_theme_constant_override("separation", 0)
	add_child(main_v)

	# --- TOP BAR (Unified v5 Obsidian Optical Chrome) ---
	var top_bar := PanelContainer.new()
	top_bar.custom_minimum_size = Vector2(0, 54)
	top_bar.add_theme_stylebox_override("panel", UIKit.make_box(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, 1, 0, 24, 10))
	main_v.add_child(top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 12)
	top_bar.add_child(top_h)

	var brand := UIKit.make_two_tone_title("Scanmon", "optical studio", 21, true)
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(brand)

	var btn_back := PillBtnCls.new()
	btn_back.configure("STUDIO", "circle", PillBtnCls.VariantStyle.CHIP_COMPACT, UIKit.V4_ACCENT, false)
	btn_back.pressed.connect(func(): back_to_inspect_pressed.emit())
	top_h.add_child(btn_back)

	var btn_nyc := PillBtnCls.new()
	btn_nyc.configure("ENTER WORLD", "diamond", PillBtnCls.VariantStyle.CHIP_COMPACT, UIKit.V4_ACCENT, true)
	btn_nyc.pressed.connect(func(): jump_to_play_pressed.emit())
	top_h.add_child(btn_nyc)

	# --- MAIN SPLIT: Left 60% Real 3D Optical Stage / Photo Crop | Right 40% Studio Deck ---
	var body := HBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	main_v.add_child(body)

	# LEFT 60%: Real 3D Specimen Preview Stage + Optical Crop Reticle + Calibration Selector
	var left_pad := MarginContainer.new()
	left_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_pad.size_flags_stretch_ratio = 1.48
	left_pad.add_theme_constant_override("margin_left", 20)
	left_pad.add_theme_constant_override("margin_right", 20)
	left_pad.add_theme_constant_override("margin_top", 18)
	left_pad.add_theme_constant_override("margin_bottom", 18)
	body.add_child(left_pad)

	var viewfinder_frame := PanelContainer.new()
	viewfinder_frame.name = "OpticalStageFrame"
	viewfinder_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewfinder_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewfinder_frame.add_theme_stylebox_override("panel", UIKit.make_v4_panel(Color("#090C12"), UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_LG, 0, 0, 0))
	left_pad.add_child(viewfinder_frame)

	var stage_layer := Control.new()
	stage_layer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_layer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage_layer.clip_contents = true
	viewfinder_frame.add_child(stage_layer)

	_stage_bg = ColorRect.new()
	_stage_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_bg.color = Color("#1A1312")
	stage_layer.add_child(_stage_bg)

	# Real 3D Specimen SubViewport (ZERO flat 2D clipart, deactivated Jolt physics, sleeps when hidden!)
	_sub_container = SubViewportContainer.new()
	_sub_container.name = "ScanPreview3DContainer"
	_sub_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sub_container.stretch = true
	_sub_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_sub_container.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_sub_container.gui_input.connect(_on_stage_gui_input)
	stage_layer.add_child(_sub_container)

	_sub_viewport = SubViewport.new()
	_sub_viewport.name = "ScanPreviewSubViewport"
	_sub_viewport.own_world_3d = true
	_sub_viewport.transparent_bg = true
	_sub_viewport.msaa_3d = Viewport.MSAA_4X
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_sub_container.add_child(_sub_viewport)
	if _sub_viewport.world_3d != null:
		PhysicsServer3D.space_set_active(_sub_viewport.world_3d.space, false)
	_setup_3d_preview_world()

	_reticle_overlay = OpticalReticleOverlay.new()
	_reticle_overlay.name = "OpticalReticleOverlay"
	_reticle_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage_layer.add_child(_reticle_overlay)

	# Bottom-Center 3D Calibration Subject Strip + Clear Photo Pill
	var preset_anchor := CenterContainer.new()
	preset_anchor.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	preset_anchor.offset_bottom = -18
	preset_anchor.offset_top = -54
	preset_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_layer.add_child(preset_anchor)

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 8)
	preset_anchor.add_child(preset_row)

	_preset_buttons.clear()
	for i in range(SUBJECT_PRESETS.size()):
		var p: Dictionary = SUBJECT_PRESETS[i]
		var pb := PillBtnCls.new()
		pb.configure(String(p["label"]).to_upper(), "circle", PillBtnCls.VariantStyle.CHIP_COMPACT, UIKit.V4_ACCENT, false)
		var cap_i: int = i
		pb.pressed.connect(func():
			if _imported_photo_tex != null:
				clear_imported_photo()
			select_preset(cap_i)
		)
		preset_row.add_child(pb)
		_preset_buttons.append(pb)

	_btn_clear_photo = PillBtnCls.new()
	_btn_clear_photo.configure("CLEAR PHOTO", "triangle", PillBtnCls.VariantStyle.ACCENT, UIKit.V4_ACCENT, false)
	_btn_clear_photo.visible = false
	_btn_clear_photo.pressed.connect(clear_imported_photo)
	preset_row.add_child(_btn_clear_photo)

	# Vertical 1px Optical Hairline Divider
	body.add_child(UIKit.make_hairline(false, UIKit.V4_HAIRLINE))

	# RIGHT 40%: Desktop Optical Studio Deck (Photo Drop/Pick + Prominent QR Phone Companion + Pinned CTAs)
	var right_sheet := PanelContainer.new()
	right_sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_sheet.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_sheet.size_flags_stretch_ratio = 1.0
	right_sheet.add_theme_stylebox_override("panel", UIKit.make_box(UIKit.V4_BG_SOLID, Color(0, 0, 0, 0), 0, 0, 24, 18))
	body.add_child(right_sheet)

	var rv_outer := VBoxContainer.new()
	rv_outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv_outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv_outer.add_theme_constant_override("separation", 12)
	right_sheet.add_child(rv_outer)

	var deck_scroll := UIKit.make_faded_scroll(UIKit.V4_BG_SOLID, UIKit.V5_SCROLL_FADE_PX)
	deck_scroll.name = "ScanDeckFadedScroll"
	deck_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv_outer.add_child(deck_scroll)

	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_theme_constant_override("separation", 14)
	deck_scroll.add_content(rv)

	# Editorial Title Block + Live Living Lumi Optical Scanner Companion (morphs into Thinking Orb while analyzing!)
	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 12)
	hdr_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.add_child(hdr_row)

	var hdr_box := VBoxContainer.new()
	hdr_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_box.add_theme_constant_override("separation", 4)
	hdr_row.add_child(hdr_box)
	hdr_box.add_child(UIKit.make_mono_label("DESKTOP OPTICAL SCANNER", 10, UIKit.V4_INK_MUTED, true))
	hdr_box.add_child(UIKit.make_two_tone_title("Scan", "any real object", 28, true))
	var lead_sub := UIKit.make_body_label("Drop a photo from your Mac or scan the QR below to snap with your phone camera.", 12, UIKit.V4_INK_SECONDARY, "regular")
	lead_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hdr_box.add_child(lead_sub)

	_scan_lumi = CompanionWidgetCls.new()
	_scan_lumi.name = "ScanStudioLumi"
	_scan_lumi.custom_minimum_size = Vector2(62, 62)
	_scan_lumi.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_scan_lumi.set_form("halftone_bust")
	_scan_lumi.set_mood("curious")
	_scan_lumi.set_process(false)
	hdr_row.add_child(_scan_lumi)

	# CARD 1: Photo Drag-and-Drop + Native File Picker Well (Inset V4_BG_DEEP)
	var drop_card := PanelContainer.new()
	drop_card.name = "PhotoDropCard"
	drop_card.add_theme_stylebox_override("panel", UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE_HI, UIKit.V4_RADIUS_MD, 14, 12, 0))
	rv.add_child(drop_card)

	var drop_v := VBoxContainer.new()
	drop_v.add_theme_constant_override("separation", 10)
	drop_card.add_child(drop_v)

	var drop_head := HBoxContainer.new()
	drop_head.add_theme_constant_override("separation", 8)
	drop_v.add_child(drop_head)
	var drop_kicker := UIKit.make_mono_label("PHOTO UPLOAD · DESKTOP", 9, UIKit.V4_INK_MUTED, true)
	drop_kicker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drop_head.add_child(drop_kicker)
	_material_badge = UIKit.make_mono_label("CERAMIC MINERAL", 9, UIKit.V4_ACCENT, true)
	drop_head.add_child(_material_badge)

	_photo_info_lbl = UIKit.make_body_label("Drag & drop any JPG, PNG, or WebP photo here", 12, UIKit.V4_INK_SECONDARY, "regular")
	_photo_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	drop_v.add_child(_photo_info_lbl)

	var drop_foot := HBoxContainer.new()
	drop_foot.add_theme_constant_override("separation", 10)
	drop_v.add_child(drop_foot)

	var btn_pick := PillBtnCls.new()
	btn_pick.name = "ImportPhotoButton"
	btn_pick.configure("IMPORT PHOTO…", "hex", PillBtnCls.VariantStyle.CHIP_COMPACT, UIKit.V4_ACCENT, false)
	btn_pick.pressed.connect(_open_file_picker)
	drop_foot.add_child(btn_pick)

	var swatch_wrap := VBoxContainer.new()
	swatch_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	swatch_wrap.add_theme_constant_override("separation", 2)
	drop_foot.add_child(swatch_wrap)
	_origin_lbl = UIKit.make_body_label("Glazed terracotta stoneware mug", 11, UIKit.V4_INK_PRIMARY, "medium")
	_origin_lbl.clip_text = true
	swatch_wrap.add_child(_origin_lbl)
	_dots = ScanPigmentDots.new()
	swatch_wrap.add_child(_dots)

	# CARD 2: PROMINENT INSTANT QR PHONE COMPANION SCANNER CARD
	var qr_card := PanelContainer.new()
	qr_card.name = "QRPhoneCompanionCard"
	qr_card.add_theme_stylebox_override("panel", UIKit.make_v4_panel(UIKit.V4_SURFACE, UIKit.V4_HAIRLINE_HI, UIKit.V4_RADIUS_MD, 14, 14, 0))
	rv.add_child(qr_card)

	var qr_h := HBoxContainer.new()
	qr_h.add_theme_constant_override("separation", 14)
	qr_card.add_child(qr_h)

	_qr_canvas = DS.QRCodeView.new()
	_qr_canvas.name = "CompanionQRCode"
	_qr_canvas.custom_minimum_size = Vector2(124.0, 124.0)
	_qr_canvas.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	qr_h.add_child(_qr_canvas)

	var qr_text_v := VBoxContainer.new()
	qr_text_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qr_text_v.add_theme_constant_override("separation", 6)
	qr_h.add_child(qr_text_v)

	var qr_top_h := HBoxContainer.new()
	qr_top_h.add_theme_constant_override("separation", 6)
	qr_text_v.add_child(qr_top_h)
	var qr_kicker := UIKit.make_mono_label("PHONE COMPANION", 9, UIKit.V5_ALLY_JADE, true)
	qr_kicker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qr_top_h.add_child(qr_kicker)
	_qr_room_badge = UIKit.make_mono_label("ROOM NYC1", 9, UIKit.V4_INK_PRIMARY, true)
	qr_top_h.add_child(_qr_room_badge)

	var qr_title := UIKit.make_body_label("Snap live on iPhone", 15, UIKit.V4_INK_PRIMARY, "medium")
	qr_text_v.add_child(qr_title)

	var qr_desc := UIKit.make_body_label("Scan this code with your phone camera to photograph real objects & watch them hatch live here.", 11, UIKit.V4_INK_SECONDARY, "regular")
	qr_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	qr_text_v.add_child(qr_desc)

	_qr_url_lbl = UIKit.make_mono_label("http://127.0.0.1:8787/join/NYC1", 9, UIKit.V4_INK_MUTED, false)
	_qr_url_lbl.clip_text = true
	qr_text_v.add_child(_qr_url_lbl)

	var btn_copy := PillBtnCls.new()
	btn_copy.configure("COPY PHONE LINK", "diamond", PillBtnCls.VariantStyle.CHIP_COMPACT, UIKit.V5_ALLY_JADE, false)
	btn_copy.pressed.connect(func():
		DisplayServer.clipboard_set(_companion_url)
		set_status_message("Copied phone scanner link to clipboard")
	)
	qr_text_v.add_child(btn_copy)

	# --- PINNED BOTTOM CTA DECK ---
	var cta_v := VBoxContainer.new()
	cta_v.add_theme_constant_override("separation", 8)
	rv_outer.add_child(cta_v)

	cta_v.add_child(UIKit.make_hairline(true, UIKit.V4_HAIRLINE))

	_status_lbl = UIKit.make_mono_label("Ready · Drop a photo, snap QR on phone, or hatch 3D calibration", 10, UIKit.V4_INK_MUTED, false)
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cta_v.add_child(_status_lbl)

	_btn_capture = PillBtnCls.new()
	_btn_capture.configure("HATCH THIS SPECIMEN", "diamond", PillBtnCls.VariantStyle.LIGHT, UIKit.V4_ACCENT, true)
	_btn_capture.custom_minimum_size = Vector2(220, 44)
	_btn_capture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_capture.pressed.connect(func():
		if has_imported_photo():
			photo_file_scan_requested.emit(_imported_photo_path)
		else:
			capture_subject_requested.emit(String(SUBJECT_PRESETS[_selected_idx]["id"]), false)
	)
	cta_v.add_child(_btn_capture)

	_btn_gateway = PillBtnCls.new()
	_btn_gateway.configure("LIVE GATEWAY SCAN", "hex", PillBtnCls.VariantStyle.DARK_GLASS, UIKit.V4_ACCENT, true)
	_btn_gateway.custom_minimum_size = Vector2(220, 40)
	_btn_gateway.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_gateway.pressed.connect(func():
		if has_imported_photo():
			photo_file_scan_requested.emit(_imported_photo_path)
		else:
			capture_subject_requested.emit(String(SUBJECT_PRESETS[_selected_idx]["id"]), true)
	)
	cta_v.add_child(_btn_gateway)

	# Native FileDialog for Desktop Photo Upload
	_file_dialog = FileDialog.new()
	_file_dialog.name = "PhotoImportDialog"
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.title = "Choose an Object Photo to Scan"
	_file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp ; Image Files"])
	_file_dialog.size = Vector2i(760, 520)
	_file_dialog.file_selected.connect(func(p: String): load_photo_from_path(p))
	add_child(_file_dialog)


func _setup_3d_preview_world() -> void:
	_stage_root = Node3D.new()
	_stage_root.name = "ScanStageWorldRoot"
	_sub_viewport.add_child(_stage_root)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#DCE4F0")
	env.ambient_light_energy = 0.88
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.06
	var we := WorldEnvironment.new()
	we.environment = env
	_stage_root.add_child(we)

	var key_l := DirectionalLight3D.new()
	key_l.light_color = Color("#FFF4E0")
	key_l.light_energy = 1.65
	key_l.shadow_enabled = false
	key_l.rotation_degrees = Vector3(-34.0, 28.0, 0.0)
	_stage_root.add_child(key_l)

	var rim_l := DirectionalLight3D.new()
	rim_l.light_color = Color("#8EB8FF")
	rim_l.light_energy = 0.85
	rim_l.shadow_enabled = false
	rim_l.rotation_degrees = Vector3(-16.0, -142.0, 0.0)
	_stage_root.add_child(rim_l)

	_turntable_pivot = Node3D.new()
	_turntable_pivot.position = Vector3(0.0, 0.42, 0.0)
	_turntable_pivot.rotation = Vector3(-0.14, _orbit_yaw, 0.0)
	_stage_root.add_child(_turntable_pivot)

	_stage_cam = Camera3D.new()
	_stage_cam.fov = 31.0
	_stage_cam.near = 0.05
	_stage_cam.far = 28.0
	_stage_cam.position = Vector3(0.0, 0.0, 2.75)
	_stage_cam.current = true
	_turntable_pivot.add_child(_stage_cam)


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


func _mount_calibration_specimen(species_id: String) -> void:
	if _stage_root == null:
		return
	if _preview_driver != null and is_instance_valid(_preview_driver):
		if _preview_driver.get_parent() != null:
			_preview_driver.get_parent().remove_child(_preview_driver)
		_preview_driver.free()
		_preview_driver = null

	var chosen: Dictionary = {}
	for bp_v in _golden_blueprints:
		if typeof(bp_v) == TYPE_DICTIONARY:
			var bp := bp_v as Dictionary
			if String(bp.get("species_id", "")).to_lower() == species_id.to_lower():
				chosen = bp
				break
	if chosen.is_empty() and not _golden_blueprints.is_empty():
		chosen = _golden_blueprints[0] as Dictionary
	if chosen.is_empty():
		return

	var drv := Assembler.assemble_creature(chosen, Color("#E4F1FF"))
	if drv == null:
		return
	drv.studio_alive_mode = true
	_preview_driver = drv
	_stage_root.add_child(_preview_driver)
	_preview_driver.position = Vector3.ZERO
	_preview_driver._process(0.02)

	var cap_spec: Dictionary = drv.get_capsule_spec()
	var h_m: float = float(cap_spec.get("height_m", 0.90))
	if _turntable_pivot != null:
		_turntable_pivot.position = Vector3(0.0, clampf(h_m * 0.52, 0.34, 0.62), 0.0)
	if _stage_cam != null:
		_stage_cam.position = Vector3(0.0, 0.0, clampf(h_m * 3.15, 2.55, 3.65))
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
			_turntable_pivot.rotation = Vector3(-0.14, _orbit_yaw, 0.0)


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
	set_status_message("Please drop a JPG, PNG, or WebP photo file.")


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
		# Display clean readable URL (never print bearer token secret on screen!)
		_qr_url_lbl.text = "%s/join/%s" % [base, _companion_room_code]
	if _qr_room_badge != null:
		_qr_room_badge.text = "ROOM %s" % _companion_room_code


static func _detect_lan_ipv4() -> String:
	for addr in IP.get_local_addresses():
		var s := String(addr)
		if s.begins_with("192.168.") or s.begins_with("10.") or s.begins_with("172."):
			return s
	return ""


static func _sample_image_swatches(img: Image) -> Array[String]:
	var w: int = img.get_width()
	var h: int = img.get_height()
	if w < 4 or h < 4:
		return ["#C85D3B", "#F2E9DB", "#5A3828", "#E6B499"]
	var pts: Array[Vector2i] = [
		Vector2i(int(w * 0.50), int(h * 0.50)),
		Vector2i(int(w * 0.35), int(h * 0.38)),
		Vector2i(int(w * 0.65), int(h * 0.62)),
		Vector2i(int(w * 0.50), int(h * 0.25)),
	]
	var out: Array[String] = []
	for pt in pts:
		var col := img.get_pixel(clampi(pt.x, 0, w - 1), clampi(pt.y, 0, h - 1))
		out.append("#" + col.to_html(false).to_upper())
	return out
