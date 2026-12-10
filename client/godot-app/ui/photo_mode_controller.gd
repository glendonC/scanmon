# ui-system: unified
class_name PhotoModeController
extends CanvasLayer
## Photo mode: a clean viewfinder over the live world.
##
## - ScanmonDS viewfinder corners and an optional rule-of-thirds grid; no matte, nothing over the subject.
## - Two plates at the top edge: the subject stamp (left) and the camera settings (right).
## - One dock plate under the frame: film looks (Q and E cycle), poses (1 to 4), grid (G), zoom (- and +),
##   the shutter (SPACE) and exit (P). Every command shows its keycap.
## - Film looks adjust the bound WorldEnvironment non-destructively and restore it on exit.
## - The shutter saves a real PNG to `user://photos/scanmon_<unix_ts>.png` (capture logic unchanged).

const DS = preload("res://ui/design_system.gd")

signal pose_requested(pose_name: String)
signal camera_orbit_requested(yaw_delta: float, pitch_delta: float, zoom_delta: float)
signal shutter_triggered
signal photo_saved(file_path: String)
signal film_look_changed(look_id: String)
signal grid_toggled(grid_enabled: bool)
signal photo_mode_opened
signal photo_mode_closed

const FILM_LOOKS: Array[Dictionary] = [
	{
		"id": "natural",
		"label": "NATURAL",
		"iso": "ISO 100",
		"shutter": "1/500s",
		"exposure_mult": 1.0,
		"adj_enabled": false,
		"brightness": 1.0,
		"contrast": 1.0,
		"saturation": 1.0,
		"glow_enabled": false,
		"glow_intensity": 0.0,
		"glow_bloom": 0.0,
	},
	{
		"id": "monochrom",
		"label": "MONOCHROME",
		"iso": "ISO 400",
		"shutter": "1/1000s",
		"exposure_mult": 1.04,
		"adj_enabled": true,
		"brightness": 1.02,
		"contrast": 1.18,
		"saturation": 0.0,
		"glow_enabled": false,
		"glow_intensity": 0.0,
		"glow_bloom": 0.0,
	},
	{
		"id": "golden_400",
		"label": "GOLDEN 400",
		"iso": "ISO 400",
		"shutter": "1/250s",
		"exposure_mult": 1.08,
		"adj_enabled": true,
		"brightness": 1.05,
		"contrast": 1.07,
		"saturation": 1.24,
		"glow_enabled": true,
		"glow_intensity": 0.45,
		"glow_bloom": 0.12,
	},
	{
		"id": "neon_night",
		"label": "NEON NIGHT",
		"iso": "ISO 800",
		"shutter": "1/125s",
		"exposure_mult": 0.90,
		"adj_enabled": true,
		"brightness": 0.96,
		"contrast": 1.16,
		"saturation": 1.38,
		"glow_enabled": true,
		"glow_intensity": 0.78,
		"glow_bloom": 0.24,
	},
]

const POSE_OPTIONS: PackedStringArray = ["IDLE", "HAPPY", "ROAR", "ABILITY"]

const SHUTTER_BLINK_DURATION_S: float = 0.090 # Exact 90 ms white viewfinder shutter blink
const SAVED_PILL_DURATION_S: float = 2.60
const TOP_PLATE_Y: float = 16.0
const FRAME_TOP: float = 64.0
const DOCK_GAP: float = 16.0
## Pigments of the headless fallback film frame (image content written into the PNG, never chrome).
const FALLBACK_PIGMENTS: Dictionary = {"natural": Color(0.18, 0.28, 0.42, 1.0), "monochrom": Color(0.18, 0.18, 0.19, 1.0), "golden_400": Color(0.42, 0.30, 0.18, 1.0), "neon_night": Color(0.12, 0.10, 0.26, 1.0), "edge": Color(1.0, 1.0, 1.0, 0.85)} # ds-allow: headless capture fallback pigments, image content not chrome


class PhotoViewfinder extends Control:
	## The frame: ScanmonDS viewfinder corners and the thirds grid. No matte veils the world.
	var show_grid: bool = true
	var matte_alpha: float = 0.0
	var dock_h: float = 120.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func get_frame_rect() -> Rect2:
		var w: float = size.x
		var h: float = size.y
		var pad_x: float = PhotoModeController.frame_pad_x(w)
		var bottom: float = dock_h + DOCK_GAP * 2.0
		return Rect2(pad_x, FRAME_TOP, maxf(120.0, w - pad_x * 2.0), maxf(120.0, h - FRAME_TOP - bottom))

	func _draw() -> void:
		if size.x < 160.0 or size.y < 160.0:
			return
		var fr := get_frame_rect()
		var leg: float = clampf(minf(fr.size.x, fr.size.y) * 0.055, 18.0, 34.0)
		DS.draw_viewfinder(self, fr, show_grid, leg, DS.INK)


class SquarePip extends Control:
	## One square status pip (saved confirmation).
	var color: Color = DS.SEM_ALLY

	func _init() -> void:
		custom_minimum_size = Vector2(12.0, 12.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		DS.draw_pip(self, size * 0.5, 8.0, color)


static func frame_pad_x(w: float) -> float:
	return roundf(maxf(DS.compute_safe_margin_x(w, 28.0), w * 0.042))


var _is_open: bool = false
var _world_env: WorldEnvironment = null
var _env_snapshot_saved: bool = false
var _saved_env_state: Dictionary = {}

var _active_look_id: String = "natural"
var _active_pose: String = "IDLE"
var _grid_enabled: bool = true
var _city_label: String = "NYC · WASHINGTON SQ"
var _species_label: String = "SPECIMEN"
var _focal_mm: int = 50
var _frame_counter: int = 1
var _last_saved_path: String = ""

var _shutter_blink_remaining_s: float = 0.0
var _saved_pill_remaining_s: float = 0.0
var _is_dragging_orbit: bool = false
var _last_drag_pos: Vector2 = Vector2.ZERO

# UI Node references
var _root_control: Control = null
var _drag_surface: Control = null
var _viewfinder: PhotoViewfinder = null
var _stamp_plate: PanelContainer = null
var _tele_plate: PanelContainer = null
var _dock_card: PanelContainer = null
var _top_stamp_lbl: Label = null
var _telemetry_lbl: Label = null
var _look_badge_lbl: Label = null
var _frame_lbl: Label = null
var _zoom_mm_lbl: Label = null
var _shutter_flash_rect: ColorRect = null
var _saved_pill: PanelContainer = null
var _saved_pill_lbl: Label = null
var _look_tabs: DS.DSTabBar = null
var _pose_tabs: DS.DSTabBar = null
var _grid_button: DS.DSButton = null
var _shutter_button: DS.DSButton = null
var _exit_button: DS.DSButton = null


func _ready() -> void:
	layer = 42
	visible = false
	_build_ui()
	_refresh_labels()
	_refresh_button_states()


func _exit_tree() -> void:
	_restore_world_environment()


func _process(delta: float) -> void:
	if not _is_open:
		return
	var dt: float = clampf(delta, 0.0, 0.1)

	if _shutter_blink_remaining_s > 0.0:
		_shutter_blink_remaining_s = maxf(0.0, _shutter_blink_remaining_s - dt)
		var frac: float = _shutter_blink_remaining_s / SHUTTER_BLINK_DURATION_S
		if _shutter_flash_rect != null:
			_shutter_flash_rect.visible = _shutter_blink_remaining_s > 0.0
			_shutter_flash_rect.color = DS.alpha(DS.INK, clampf(frac * 0.92, 0.0, 0.92))
	elif _shutter_flash_rect != null and _shutter_flash_rect.visible:
		_shutter_flash_rect.visible = false

	if _saved_pill_remaining_s > 0.0:
		_saved_pill_remaining_s = maxf(0.0, _saved_pill_remaining_s - dt)
		if _saved_pill != null:
			_saved_pill.visible = _saved_pill_remaining_s > 0.0
			var fade: float = clampf(_saved_pill_remaining_s / 0.35, 0.0, 1.0)
			_saved_pill.modulate.a = fade
	elif _saved_pill != null and _saved_pill.visible:
		_saved_pill.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not _is_open:
		return
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_SPACE:
				trigger_shutter()
				get_viewport().set_input_as_handled()
			elif kev.keycode == KEY_P or kev.keycode == KEY_ESCAPE:
				close_photo_mode()
				get_viewport().set_input_as_handled()
			elif kev.keycode == KEY_G:
				toggle_grid()
				get_viewport().set_input_as_handled()
			elif kev.keycode == KEY_EQUAL or kev.keycode == KEY_PLUS or kev.keycode == KEY_KP_ADD:
				request_zoom(-0.45)
				get_viewport().set_input_as_handled()
			elif kev.keycode == KEY_MINUS or kev.keycode == KEY_KP_SUBTRACT:
				request_zoom(0.45)
				get_viewport().set_input_as_handled()
			elif kev.keycode == KEY_Q or kev.keycode == KEY_E:
				_cycle_film_look(-1 if kev.keycode == KEY_Q else 1)
				get_viewport().set_input_as_handled()
			elif kev.keycode >= KEY_1 and kev.keycode <= KEY_4:
				request_pose(POSE_OPTIONS[int(kev.keycode - KEY_1)])
				get_viewport().set_input_as_handled()


# =============================================================================
# Public API
# =============================================================================

func bind_world_environment(world_env: WorldEnvironment) -> void:
	if _world_env == world_env:
		return
	if _is_open and _env_snapshot_saved:
		_restore_world_environment()
	_world_env = world_env
	_env_snapshot_saved = false
	_saved_env_state.clear()
	if _is_open and _world_env != null:
		_snapshot_world_environment()
		_apply_film_look_to_env(_active_look_id)


func set_subject_metadata(city_label: String, species_name: String) -> void:
	if not city_label.strip_edges().is_empty():
		_city_label = city_label.strip_edges().to_upper()
	if not species_name.strip_edges().is_empty():
		_species_label = species_name.strip_edges().to_upper()
	_refresh_labels()


func open_photo_mode(
	world_env: WorldEnvironment = null,
	city_label: String = "",
	species_name: String = ""
) -> void:
	if world_env != null:
		bind_world_environment(world_env)
	if not city_label.is_empty() or not species_name.is_empty():
		set_subject_metadata(city_label, species_name)

	_is_open = true
	visible = true
	_is_dragging_orbit = false
	_shutter_blink_remaining_s = 0.0
	if _shutter_flash_rect != null:
		_shutter_flash_rect.visible = false

	_snapshot_world_environment()
	_apply_film_look_to_env(_active_look_id)
	_refresh_labels()
	_refresh_button_states()
	if _viewfinder != null:
		_viewfinder.queue_redraw()
	photo_mode_opened.emit()


func close_photo_mode() -> void:
	if not _is_open and not _env_snapshot_saved:
		visible = false
		return
	_restore_world_environment()
	_is_open = false
	_is_dragging_orbit = false
	_shutter_blink_remaining_s = 0.0
	_saved_pill_remaining_s = 0.0
	if _shutter_flash_rect != null:
		_shutter_flash_rect.visible = false
	if _saved_pill != null:
		_saved_pill.visible = false
	visible = false
	photo_mode_closed.emit()


func is_photo_mode_open() -> bool:
	return _is_open


func get_film_look_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for entry in FILM_LOOKS:
		out.append(String(entry["id"]))
	return out


func get_active_film_look() -> String:
	return _active_look_id


func set_film_look(look_id: String) -> bool:
	var norm: String = _normalize_look_id(look_id)
	if norm.is_empty():
		return false
	_active_look_id = norm
	if _world_env != null:
		if not _env_snapshot_saved:
			_snapshot_world_environment()
		_apply_film_look_to_env(_active_look_id)
	_refresh_labels()
	_refresh_button_states()
	if _viewfinder != null:
		_viewfinder.queue_redraw()
	film_look_changed.emit(_active_look_id)
	return true


func request_pose(pose_name: String) -> void:
	var norm: String = pose_name.strip_edges().to_upper()
	if not POSE_OPTIONS.has(norm):
		norm = "IDLE"
	_active_pose = norm
	_refresh_button_states()
	pose_requested.emit(_active_pose)


func get_active_pose() -> String:
	return _active_pose


func set_grid_visible(enabled: bool) -> void:
	_grid_enabled = enabled
	if _viewfinder != null:
		_viewfinder.show_grid = _grid_enabled
		_viewfinder.queue_redraw()
	_refresh_button_states()
	grid_toggled.emit(_grid_enabled)


func toggle_grid() -> bool:
	set_grid_visible(not _grid_enabled)
	return _grid_enabled


func is_grid_visible() -> bool:
	return _grid_enabled


func request_zoom(zoom_delta: float) -> void:
	# Negative zoom_delta = zoom in (tighter focal length), positive = zoom out (wider)
	var mm_step: int = -15 if zoom_delta < 0.0 else 15
	_focal_mm = clampi(_focal_mm - mm_step, 28, 90)
	_refresh_labels()
	if _viewfinder != null:
		_viewfinder.queue_redraw()
	camera_orbit_requested.emit(0.0, 0.0, zoom_delta)


func get_telemetry_text() -> String:
	var look := _get_look_entry(_active_look_id)
	return "%dmm · f/2.0 · %s · %s" % [
		_focal_mm,
		String(look.get("shutter", "1/500s")),
		String(look.get("iso", "ISO 100")),
	]


func get_last_saved_path() -> String:
	return _last_saved_path


func get_saved_pill_text() -> String:
	return _saved_pill_lbl.text if _saved_pill_lbl != null else ""


func is_shutter_blink_active() -> bool:
	return _shutter_blink_remaining_s > 0.0


## Captures a real PNG frame to `user://photos/scanmon_<unix_ts>.png` (or `custom_path`),
## flashes the crisp 90 ms white viewfinder blink, updates the film-frame pill, & emits signals.
func trigger_shutter(custom_path: String = "") -> Dictionary:
	shutter_triggered.emit()

	var target_user_path: String = custom_path.strip_edges()
	if target_user_path.is_empty():
		var unix_ts: int = int(Time.get_unix_time_from_system())
		target_user_path = "user://photos/scanmon_%d.png" % unix_ts

	var abs_path: String = (
		ProjectSettings.globalize_path(target_user_path)
		if (target_user_path.begins_with("user://") or target_user_path.begins_with("res://"))
		else target_user_path
	)
	var parent_dir: String = abs_path.get_base_dir()
	if not parent_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(parent_dir)

	var img: Image = _capture_viewport_image_or_editorial_frame()
	var err: Error = ERR_CANT_CREATE
	if img != null and not img.is_empty():
		err = img.save_png(abs_path)

	# Trigger crisp 90 ms Leica white viewfinder blink
	_shutter_blink_remaining_s = SHUTTER_BLINK_DURATION_S
	if _shutter_flash_rect != null:
		_shutter_flash_rect.color = DS.alpha(DS.INK, 0.92)
		_shutter_flash_rect.visible = true

	var fname: String = target_user_path.get_file()
	if err == OK:
		_last_saved_path = target_user_path
		_frame_counter = (_frame_counter % 36) + 1
		if _viewfinder != null:
			_refresh_labels()
		if _saved_pill_lbl != null:
			_saved_pill_lbl.text = "SAVED · %s" % fname
		_saved_pill_remaining_s = SAVED_PILL_DURATION_S
		if _saved_pill != null:
			_saved_pill.modulate.a = 1.0
			_saved_pill.visible = true
		photo_saved.emit(target_user_path)
	else:
		if _saved_pill_lbl != null:
			_saved_pill_lbl.text = "CAPTURE FAILED · ERR %d" % int(err)
		_saved_pill_remaining_s = SAVED_PILL_DURATION_S
		if _saved_pill != null:
			_saved_pill.modulate.a = 1.0
			_saved_pill.visible = true

	return {
		"ok": err == OK,
		"error": int(err),
		"user_path": target_user_path,
		"abs_path": abs_path,
		"filename": fname,
		"width": img.get_width() if img != null else 0,
		"height": img.get_height() if img != null else 0,
		"film_look": _active_look_id,
		"blink_ms": int(round(SHUTTER_BLINK_DURATION_S * 1000.0)),
	}


# =============================================================================
# WorldEnvironment Non-Destructive Snapshot & Film Look Pipeline
# =============================================================================

func _snapshot_world_environment() -> void:
	if _env_snapshot_saved:
		return
	if _world_env == null or _world_env.environment == null:
		return
	var env: Environment = _world_env.environment
	_saved_env_state = {
		"tonemap_exposure": env.tonemap_exposure,
		"adjustment_enabled": env.adjustment_enabled,
		"adjustment_brightness": env.adjustment_brightness,
		"adjustment_contrast": env.adjustment_contrast,
		"adjustment_saturation": env.adjustment_saturation,
		"glow_enabled": env.glow_enabled,
		"glow_intensity": env.glow_intensity,
		"glow_bloom": env.glow_bloom,
	}
	_env_snapshot_saved = true


func _restore_world_environment() -> void:
	if not _env_snapshot_saved:
		return
	if _world_env != null and is_instance_valid(_world_env) and _world_env.environment != null:
		var env: Environment = _world_env.environment
		env.tonemap_exposure = float(_saved_env_state.get("tonemap_exposure", 1.0))
		env.adjustment_enabled = bool(_saved_env_state.get("adjustment_enabled", false))
		env.adjustment_brightness = float(_saved_env_state.get("adjustment_brightness", 1.0))
		env.adjustment_contrast = float(_saved_env_state.get("adjustment_contrast", 1.0))
		env.adjustment_saturation = float(_saved_env_state.get("adjustment_saturation", 1.0))
		env.glow_enabled = bool(_saved_env_state.get("glow_enabled", false))
		env.glow_intensity = float(_saved_env_state.get("glow_intensity", 0.0))
		env.glow_bloom = float(_saved_env_state.get("glow_bloom", 0.0))
	_env_snapshot_saved = false
	_saved_env_state.clear()


func _apply_film_look_to_env(look_id: String) -> void:
	if _world_env == null or not is_instance_valid(_world_env) or _world_env.environment == null:
		return
	if not _env_snapshot_saved:
		_snapshot_world_environment()
	var env: Environment = _world_env.environment
	var orig_exp: float = float(_saved_env_state.get("tonemap_exposure", 1.0))

	if look_id == "natural":
		env.tonemap_exposure = orig_exp
		env.adjustment_enabled = bool(_saved_env_state.get("adjustment_enabled", false))
		env.adjustment_brightness = float(_saved_env_state.get("adjustment_brightness", 1.0))
		env.adjustment_contrast = float(_saved_env_state.get("adjustment_contrast", 1.0))
		env.adjustment_saturation = float(_saved_env_state.get("adjustment_saturation", 1.0))
		env.glow_enabled = bool(_saved_env_state.get("glow_enabled", false))
		env.glow_intensity = float(_saved_env_state.get("glow_intensity", 0.0))
		env.glow_bloom = float(_saved_env_state.get("glow_bloom", 0.0))
		return

	var look := _get_look_entry(look_id)
	env.tonemap_exposure = clampf(orig_exp * float(look.get("exposure_mult", 1.0)), 0.25, 3.0)
	env.adjustment_enabled = bool(look.get("adj_enabled", true))
	env.adjustment_brightness = float(look.get("brightness", 1.0))
	env.adjustment_contrast = float(look.get("contrast", 1.0))
	env.adjustment_saturation = float(look.get("saturation", 1.0))
	env.glow_enabled = bool(look.get("glow_enabled", false))
	env.glow_intensity = float(look.get("glow_intensity", 0.0))
	env.glow_bloom = float(look.get("glow_bloom", 0.0))


func _capture_viewport_image_or_editorial_frame() -> Image:
	var vp := get_viewport()
	if vp != null and DisplayServer.get_name().to_lower() != "headless":
		var tex := vp.get_texture()
		if tex != null:
			var raw_img := tex.get_image()
			if raw_img != null and not raw_img.is_empty():
				return raw_img

	# Headless fallback: synthesize a clean 3:2 editorial Leica film frame tinted by active look
	var look := _get_look_entry(_active_look_id)
	var base_col: Color = FALLBACK_PIGMENTS.get(String(look.get("id", "natural")), FALLBACK_PIGMENTS["natural"])
	var edge_col: Color = FALLBACK_PIGMENTS["edge"]
	var img := Image.create(480, 320, false, Image.FORMAT_RGBA8)
	img.fill(base_col)
	var accent_col := base_col.lightened(0.24)
	for y in range(24, 296):
		img.set_pixel(24, y, edge_col)
		img.set_pixel(455, y, edge_col)
	for x in range(24, 456):
		img.set_pixel(x, 24, edge_col)
		img.set_pixel(x, 295, edge_col)
	for y in range(110, 210):
		for x in range(180, 300):
			img.set_pixel(x, y, accent_col)
	return img


# =============================================================================
# UI Construction (Editorial Leica M + QOVES Dark-Glass Mobile Dock)
# =============================================================================

func _cycle_film_look(step: int) -> void:
	var ids := get_film_look_ids()
	var idx: int = maxi(0, ids.find(_active_look_id))
	set_film_look(ids[posmod(idx + step, ids.size())])


func _build_ui() -> void:
	_root_control = Control.new()
	_root_control.name = "PhotoModeRoot"
	_root_control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root_control)

	# 1. Orbit drag and wheel zoom surface (behind every plate).
	_drag_surface = Control.new()
	_drag_surface.name = "OrbitDragSurface"
	_drag_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_drag_surface.mouse_filter = Control.MOUSE_FILTER_PASS
	_drag_surface.gui_input.connect(_on_drag_surface_input)
	_root_control.add_child(_drag_surface)

	# 2. The frame.
	_viewfinder = PhotoViewfinder.new()
	_viewfinder.name = "PhotoViewfinder"
	_viewfinder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewfinder.show_grid = _grid_enabled
	_root_control.add_child(_viewfinder)

	# 3. Top edge: subject stamp (left) and camera settings (right), each on its own plate.
	_stamp_plate = DS.make_plate(DS.PLATE, DS.SPACE_MD, DS.SPACE_SM)
	_stamp_plate.name = "SubjectStampPlate"
	_stamp_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_control.add_child(_stamp_plate)
	var stamp_row := DS.make_row(DS.SPACE_SM)
	_stamp_plate.add_child(stamp_row)
	stamp_row.add_child(DS.make_label("PHOTO", DS.Type.CAPTION, DS.SIGNAL))
	_top_stamp_lbl = DS.make_label("NYC · WASHINGTON SQ · SPECIMEN", DS.Type.LABEL, DS.INK)
	stamp_row.add_child(_top_stamp_lbl)

	_tele_plate = DS.make_plate(DS.PLATE, DS.SPACE_MD, DS.SPACE_SM)
	_tele_plate.name = "CameraTelemetryPlate"
	_tele_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_control.add_child(_tele_plate)
	var tele_row := DS.make_row(DS.SPACE_MD)
	_tele_plate.add_child(tele_row)
	_telemetry_lbl = DS.make_label("50mm · f/2.0 · 1/500s · ISO 100", DS.Type.NUM, DS.INK)
	tele_row.add_child(_telemetry_lbl)
	var tele_sep := DS.make_hairline(false)
	tele_sep.custom_minimum_size = Vector2(1, 12)
	tele_sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tele_row.add_child(tele_sep)
	_look_badge_lbl = DS.make_label("NATURAL", DS.Type.CAPTION, DS.INK_2)
	tele_row.add_child(_look_badge_lbl)
	_frame_lbl = DS.make_label("01 / 36", DS.Type.NUM, DS.INK_3)
	tele_row.add_child(_frame_lbl)

	# 4. Saved confirmation, top center between the two plates.
	_saved_pill = DS.make_plate(DS.PLATE, DS.SPACE_MD, DS.SPACE_SM)
	_saved_pill.name = "SavedConfirmationPlate"
	_saved_pill.visible = false
	_saved_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_control.add_child(_saved_pill)
	var saved_row := DS.make_row(DS.SPACE_SM)
	_saved_pill.add_child(saved_row)
	saved_row.add_child(SquarePip.new())
	_saved_pill_lbl = DS.make_label("SAVED · scanmon_0.png", DS.Type.LABEL, DS.INK)
	saved_row.add_child(_saved_pill_lbl)

	# 5. One dock plate under the frame.
	_dock_card = DS.make_panel(DS.SPACE_LG)
	_dock_card.name = "PhotoModeDockCard"
	_dock_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_root_control.add_child(_dock_card)
	var dock_v := DS.make_col(DS.SPACE_MD)
	_dock_card.add_child(dock_v)

	var row1 := DS.make_row(DS.SPACE_LG)
	row1.alignment = BoxContainer.ALIGNMENT_CENTER
	dock_v.add_child(row1)
	var look_tabs: Array[Dictionary] = []
	for entry in FILM_LOOKS:
		look_tabs.append({"id": String(entry["id"]), "label": String(entry["label"])})
	_look_tabs = DS.DSTabBar.new()
	_look_tabs.name = "LookTabs"
	_look_tabs.configure_tabs(look_tabs, _active_look_id, DS.SIGNAL, true)
	_look_tabs.set_cycle_keys("Q", "E")
	_look_tabs.tab_selected.connect(func(id: String): set_film_look(id))
	row1.add_child(_look_tabs)
	var row1_sep := DS.make_hairline(false)
	row1_sep.custom_minimum_size = Vector2(1, 20)
	row1_sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row1.add_child(row1_sep)
	var pose_tabs: Array[Dictionary] = []
	for i in range(POSE_OPTIONS.size()):
		pose_tabs.append({"id": POSE_OPTIONS[i], "label": POSE_OPTIONS[i], "badge": str(i + 1)})
	_pose_tabs = DS.DSTabBar.new()
	_pose_tabs.name = "PoseTabs"
	_pose_tabs.configure_tabs(pose_tabs, _active_pose, DS.SIGNAL, true)
	_pose_tabs.tab_selected.connect(func(id: String): request_pose(id))
	row1.add_child(_pose_tabs)

	var row2 := DS.make_row(DS.SPACE_SM)
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	dock_v.add_child(row2)
	_grid_button = DS.make_button("Grid", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "G")
	_grid_button.name = "GridToggleButton"
	_grid_button.pressed.connect(func(): toggle_grid())
	row2.add_child(_grid_button)
	var btn_zoom_out := DS.make_button("Wider", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "-")
	btn_zoom_out.name = "ZoomOutButton"
	btn_zoom_out.pressed.connect(func(): request_zoom(0.45))
	row2.add_child(btn_zoom_out)
	_zoom_mm_lbl = DS.make_label("50mm", DS.Type.NUM, DS.INK)
	_zoom_mm_lbl.custom_minimum_size = Vector2(56, 0)
	_zoom_mm_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom_mm_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row2.add_child(_zoom_mm_lbl)
	var btn_zoom_in := DS.make_button("Closer", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "+")
	btn_zoom_in.name = "ZoomInButton"
	btn_zoom_in.pressed.connect(func(): request_zoom(-0.45))
	row2.add_child(btn_zoom_in)
	var hint_wrap := MarginContainer.new()
	hint_wrap.add_theme_constant_override("margin_left", DS.SPACE_MD)
	hint_wrap.add_theme_constant_override("margin_right", DS.SPACE_MD)
	hint_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row2.add_child(hint_wrap)
	var hint := DS.make_label("DRAG TO ORBIT · SCROLL TO ZOOM", DS.Type.CAPTION, DS.INK_3)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint_wrap.add_child(hint)
	_shutter_button = DS.make_button("Shutter", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "SPACE")
	_shutter_button.name = "ShutterButton"
	_shutter_button.custom_minimum_size.x = 168.0
	_shutter_button.pressed.connect(func(): trigger_shutter())
	row2.add_child(_shutter_button)
	_exit_button = DS.make_button("Exit", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "P")
	_exit_button.name = "ExitPhotoModeButton"
	_exit_button.pressed.connect(func(): close_photo_mode())
	row2.add_child(_exit_button)

	# 6. Shutter blink (above everything, never blocks input).
	_shutter_flash_rect = ColorRect.new()
	_shutter_flash_rect.name = "ShutterBlinkOverlay"
	_shutter_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shutter_flash_rect.color = DS.alpha(DS.INK, 0.0)
	_shutter_flash_rect.visible = false
	_shutter_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_control.add_child(_shutter_flash_rect)

	_root_control.resized.connect(_layout_chrome)
	_dock_card.minimum_size_changed.connect(_layout_chrome)
	_tele_plate.minimum_size_changed.connect(_layout_chrome)
	_stamp_plate.minimum_size_changed.connect(_layout_chrome)
	_saved_pill.minimum_size_changed.connect(_layout_chrome)
	_layout_chrome.call_deferred()


func _layout_chrome() -> void:
	## Event driven: runs on resize and when a plate's content changes size.
	if _root_control == null:
		return
	var vp: Vector2 = _root_control.size
	var pad_x: float = frame_pad_x(vp.x)
	_stamp_plate.size = _stamp_plate.get_combined_minimum_size()
	_stamp_plate.position = Vector2(pad_x, TOP_PLATE_Y)
	_tele_plate.size = _tele_plate.get_combined_minimum_size()
	_tele_plate.position = Vector2(vp.x - pad_x - _tele_plate.size.x, TOP_PLATE_Y)
	_saved_pill.size = _saved_pill.get_combined_minimum_size()
	_saved_pill.position = Vector2(roundf(vp.x * 0.5 - _saved_pill.size.x * 0.5), TOP_PLATE_Y)
	var dock_sz: Vector2 = _dock_card.get_combined_minimum_size()
	dock_sz.x = minf(dock_sz.x, vp.x - pad_x * 2.0)
	_dock_card.size = dock_sz
	_dock_card.position = Vector2(roundf(vp.x * 0.5 - dock_sz.x * 0.5), vp.y - DOCK_GAP - dock_sz.y)
	if _viewfinder != null:
		_viewfinder.dock_h = dock_sz.y
		_viewfinder.queue_redraw()


func _refresh_labels() -> void:
	if _top_stamp_lbl != null:
		_top_stamp_lbl.text = "%s · %s" % [_city_label, _species_label]
	if _telemetry_lbl != null:
		_telemetry_lbl.text = get_telemetry_text()
	if _look_badge_lbl != null:
		var look := _get_look_entry(_active_look_id)
		_look_badge_lbl.text = String(look.get("label", "NATURAL"))
	if _frame_lbl != null:
		_frame_lbl.text = "%02d / 36" % clampi(_frame_counter, 1, 36)
	if _zoom_mm_lbl != null:
		_zoom_mm_lbl.text = "%dmm" % _focal_mm


func _refresh_button_states() -> void:
	if _look_tabs != null:
		_look_tabs.set_active_tab(_active_look_id)
	if _pose_tabs != null:
		_pose_tabs.set_active_tab(_active_pose)
	if _grid_button != null:
		_grid_button.set_caption("Grid on" if _grid_enabled else "Grid off")
		_grid_button.set_active(_grid_enabled)


func _on_drag_surface_input(event: InputEvent) -> void:
	if not _is_open:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_is_dragging_orbit = mb.pressed
			_last_drag_pos = mb.position
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			request_zoom(-0.35)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			request_zoom(0.35)
	elif event is InputEventMouseMotion and _is_dragging_orbit:
		var mm := event as InputEventMouseMotion
		var rel: Vector2 = mm.relative
		if rel == Vector2.ZERO:
			rel = mm.position - _last_drag_pos
		_last_drag_pos = mm.position
		if rel.length_squared() > 0.01:
			camera_orbit_requested.emit(-rel.x * 0.0065, -rel.y * 0.0045, 0.0)
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.relative.length_squared() > 0.01:
			camera_orbit_requested.emit(-sd.relative.x * 0.0075, -sd.relative.y * 0.0050, 0.0)


func _normalize_look_id(raw: String) -> String:
	var k: String = raw.strip_edges().to_lower().replace(" ", "_").replace("-", "_")
	match k:
		"natural", "default", "standard":
			return "natural"
		"monochrom", "monochrome", "bw", "b&w", "noir":
			return "monochrom"
		"golden_400", "golden", "gold_400", "gold400", "portra":
			return "golden_400"
		"neon_night", "neon", "night", "twilight", "cyber":
			return "neon_night"
		_:
			return ""


func _get_look_entry(look_id: String) -> Dictionary:
	for entry in FILM_LOOKS:
		if String(entry["id"]) == look_id:
			return entry
	return FILM_LOOKS[0]
