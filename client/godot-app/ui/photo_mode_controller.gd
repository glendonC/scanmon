class_name PhotoModeController
extends CanvasLayer
## Leica M-Style Interactive Photo Mode Overlay (Godot 4.7.2).
##
## Features:
##  - Editorial Leica M viewfinder frame with precision hairline corner brackets,
##    rangefinder center patch, toggleable rule-of-thirds grid, live camera telemetry
##    (`50mm · f/2.0 · 1/500s · ISO 100`), and active city + species stamp.
##  - Translucent dark-glass QOVES bottom control dock (mobile-touch friendly):
##      * 4 Film Look Presets (`NATURAL`, `MONOCHROM`, `GOLDEN 400`, `NEON NIGHT`)
##        non-destructively adjusting `WorldEnvironment` & restoring originals on exit.
##      * 4 Creature Pose Triggers (`IDLE`, `HAPPY`, `ROAR`, `ABILITY`).
##      * Rule-of-thirds Grid toggle (`GRID ON` / `GRID OFF`).
##      * Camera Orbit & Zoom controls (`-` / `+` buttons + drag-to-orbit / wheel zoom).
##      * Tactile Shutter (`[SPACE]` / tap) saving real PNG to `user://photos/scanmon_<unix_ts>.png`,
##        flashing a crisp 90 ms white viewfinder shutter blink, and displaying a sleek
##        `"SAVED · scanmon_...png"` film-frame confirmation pill.
##      * Exit (`[P]` / `[ESC]` / tap) cleanly restoring `WorldEnvironment` & emitting `photo_mode_closed`.

const UIKit = preload("res://ui/ui_theme_kit.gd")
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
		"preview_rgb": Color(0.18, 0.28, 0.42, 1.0),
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
		"preview_rgb": Color(0.18, 0.18, 0.19, 1.0),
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
		"preview_rgb": Color(0.42, 0.30, 0.18, 1.0),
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
		"preview_rgb": Color(0.12, 0.10, 0.26, 1.0),
	},
]

const POSE_OPTIONS: PackedStringArray = ["IDLE", "HAPPY", "ROAR", "ABILITY"]

const SHUTTER_BLINK_DURATION_S: float = 0.090 # Exact 90 ms white viewfinder shutter blink
const SAVED_PILL_DURATION_S: float = 2.60
const LEICA_RED: Color = Color("#D62828")
const DOCK_GLASS_BG: Color = Color(0.055, 0.072, 0.104, 0.86)
const DOCK_GLASS_BORDER: Color = Color(1.0, 1.0, 1.0, 0.18)
const PILL_IDLE_BG: Color = Color(1.0, 1.0, 1.0, 0.07)
const PILL_HOVER_BG: Color = Color(1.0, 1.0, 1.0, 0.15)
const PILL_ACTIVE_BG: Color = Color(0.96, 0.97, 0.98, 0.95)
const PILL_ACTIVE_INK: Color = Color("#121822")


class LeicaViewfinderCanvas extends Control:
	var show_grid: bool = true
	var film_look_id: String = "natural"
	var frame_counter: int = 1
	var focal_mm: int = 50
	var aperture_str: String = "f/2.0"

	func _draw() -> void:
		if size.x < 80.0 or size.y < 80.0:
			return
		var w: float = size.x
		var h: float = size.y

		# Crisp Leica M bright-line framing bounds with responsive ultrawide safe inset
		var pad_x: float = maxf(DS.compute_safe_margin_x(w, 28.0), w * 0.042)
		var pad_top: float = 64.0
		var pad_bot: float = 148.0
		var avail_w: float = maxf(120.0, w - pad_x * 2.0)
		var avail_h: float = maxf(120.0, h - pad_top - pad_bot)
		var fx: float = (w - avail_w) * 0.5
		var fy: float = pad_top
		var frame_rect := Rect2(Vector2(fx, fy), Vector2(avail_w, avail_h))

		# Subtle viewfinder peripheral matte darkening outside bright-line frame
		var matte_col := Color(0.02, 0.03, 0.05, 0.24)
		draw_rect(Rect2(0.0, 0.0, w, fy), matte_col, true)
		draw_rect(Rect2(0.0, frame_rect.end.y, w, h - frame_rect.end.y), matte_col, true)
		draw_rect(Rect2(0.0, fy, fx, avail_h), matte_col, true)
		draw_rect(Rect2(frame_rect.end.x, fy, w - frame_rect.end.x, avail_h), matte_col, true)

		# Subtle outer 1px hairline bright-line frame
		draw_rect(frame_rect, Color(1.0, 1.0, 1.0, 0.14), false, 1.0)

		# Precision Leica M corner L-brackets (hairline crispness)
		var br: float = clampf(minf(avail_w, avail_h) * 0.055, 18.0, 34.0)
		var br_col := Color(1.0, 1.0, 1.0, 0.86)
		var x0: float = frame_rect.position.x
		var y0: float = frame_rect.position.y
		var x1: float = frame_rect.end.x
		var y1: float = frame_rect.end.y

		# Top-Left
		draw_line(Vector2(x0, y0), Vector2(x0 + br, y0), br_col, 1.5, true)
		draw_line(Vector2(x0, y0), Vector2(x0, y0 + br), br_col, 1.5, true)
		# Top-Right
		draw_line(Vector2(x1, y0), Vector2(x1 - br, y0), br_col, 1.5, true)
		draw_line(Vector2(x1, y0), Vector2(x1, y0 + br), br_col, 1.5, true)
		# Bottom-Left
		draw_line(Vector2(x0, y1), Vector2(x0 + br, y1), br_col, 1.5, true)
		draw_line(Vector2(x0, y1), Vector2(x0, y1 - br), br_col, 1.5, true)
		# Bottom-Right
		draw_line(Vector2(x1, y1), Vector2(x1 - br, y1), br_col, 1.5, true)
		draw_line(Vector2(x1, y1), Vector2(x1, y1 - br), br_col, 1.5, true)

		# Optional subtle rule-of-thirds composition grid
		if show_grid:
			var grid_col := Color(1.0, 1.0, 1.0, 0.22)
			for k in [1, 2]:
				var gx: float = x0 + avail_w * (float(k) / 3.0)
				var gy: float = y0 + avail_h * (float(k) / 3.0)
				draw_line(Vector2(gx, y0 + 2.0), Vector2(gx, y1 - 2.0), grid_col, 1.0, true)
				draw_line(Vector2(x0 + 2.0, gy), Vector2(x1 - 2.0, gy), grid_col, 1.0, true)

		# Edge micro-labels (clean photo counter & orbit hint - zero center crosshair box or Leica jargon)
		var mono := UIKit.font_mono()
		if mono != null:
			var exp_txt := "PHOTO %02d" % clampi(frame_counter, 1, 99)
			draw_string(mono, Vector2(x0 + 8.0, y1 - 10.0), exp_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 1.0, 1.0, 0.72))
			var hint_txt := "DRAG TO ORBIT  ·  SCROLL ZOOM  ·  [SPACE] CAPTURE"
			var hw: float = mono.get_string_size(hint_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			draw_string(mono, Vector2(x1 - hw - 8.0, y1 - 10.0), hint_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 1.0, 1.0, 0.64))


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
var _viewfinder: LeicaViewfinderCanvas = null
var _top_stamp_lbl: Label = null
var _telemetry_lbl: Label = null
var _look_badge_lbl: Label = null
var _zoom_mm_lbl: Label = null
var _shutter_flash_rect: ColorRect = null
var _saved_pill: PanelContainer = null
var _saved_pill_lbl: Label = null
var _look_buttons: Dictionary = {}
var _pose_buttons: Dictionary = {}
var _grid_button: Button = null
var _shutter_button: Button = null
var _exit_button: Button = null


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
			_shutter_flash_rect.color = Color(1.0, 1.0, 1.0, clampf(frac * 0.92, 0.0, 0.92))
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
		_viewfinder.film_look_id = _active_look_id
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
		_viewfinder.focal_mm = _focal_mm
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
		_shutter_flash_rect.color = Color(1.0, 1.0, 1.0, 0.92)
		_shutter_flash_rect.visible = true

	var fname: String = target_user_path.get_file()
	if err == OK:
		_last_saved_path = target_user_path
		_frame_counter = (_frame_counter % 36) + 1
		if _viewfinder != null:
			_viewfinder.frame_counter = _frame_counter
			_viewfinder.queue_redraw()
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
	var base_col: Color = look.get("preview_rgb", Color(0.18, 0.28, 0.42, 1.0))
	var img := Image.create(480, 320, false, Image.FORMAT_RGBA8)
	img.fill(base_col)
	var accent_col := base_col.lightened(0.24)
	for y in range(24, 296):
		img.set_pixel(24, y, Color(1.0, 1.0, 1.0, 0.85))
		img.set_pixel(455, y, Color(1.0, 1.0, 1.0, 0.85))
	for x in range(24, 456):
		img.set_pixel(x, 24, Color(1.0, 1.0, 1.0, 0.85))
		img.set_pixel(x, 295, Color(1.0, 1.0, 1.0, 0.85))
	for y in range(110, 210):
		for x in range(180, 300):
			img.set_pixel(x, y, accent_col)
	return img


# =============================================================================
# UI Construction (Editorial Leica M + QOVES Dark-Glass Mobile Dock)
# =============================================================================

func _build_ui() -> void:
	_root_control = Control.new()
	_root_control.name = "PhotoModeRoot"
	_root_control.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root_control)

	# 1. Interactive orbit drag & wheel zoom surface (behind dock controls)
	_drag_surface = Control.new()
	_drag_surface.name = "OrbitDragSurface"
	_drag_surface.set_anchors_preset(Control.PRESET_FULL_RECT)
	_drag_surface.mouse_filter = Control.MOUSE_FILTER_PASS
	_drag_surface.gui_input.connect(_on_drag_surface_input)
	_root_control.add_child(_drag_surface)

	# 2. Leica M Viewfinder Bright-line + Rule-of-Thirds Canvas
	_viewfinder = LeicaViewfinderCanvas.new()
	_viewfinder.name = "LeicaViewfinderCanvas"
	_viewfinder.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewfinder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewfinder.show_grid = _grid_enabled
	_viewfinder.film_look_id = _active_look_id
	_viewfinder.focal_mm = _focal_mm
	_root_control.add_child(_viewfinder)

	# 3. Top Editorial Leica Telemetry & City/Species Stamp Bar
	var top_margin := MarginContainer.new()
	top_margin.name = "TopTelemetryMargin"
	top_margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_margin.add_theme_constant_override("margin_left", 28)
	top_margin.add_theme_constant_override("margin_right", 28)
	top_margin.add_theme_constant_override("margin_top", 14)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_control.add_child(top_margin)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_child(top_row)

	# Left Stamp: Clean Photo Mode City & Species Label (v6/v7 sharp architectural radius!)
	var stamp_pill := PanelContainer.new()
	stamp_pill.name = "SubjectStampPill"
	stamp_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stamp_pill.add_theme_stylebox_override("panel", UIKit.make_box(DS.BG_GLASS, DS.HAIRLINE_HI, 1, DS.RADIUS_CARD, 12, 7))
	top_row.add_child(stamp_pill)

	var stamp_h := HBoxContainer.new()
	stamp_h.add_theme_constant_override("separation", 8)
	stamp_h.alignment = BoxContainer.ALIGNMENT_CENTER
	stamp_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stamp_pill.add_child(stamp_h)

	var red_dot := PanelContainer.new()
	red_dot.custom_minimum_size = Vector2(7, 7)
	red_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	red_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	red_dot.add_theme_stylebox_override("panel", UIKit.make_box(DS.SIGNAL, Color(0, 0, 0, 0), 0, DS.RADIUS_SHARP, 0, 0))
	stamp_h.add_child(red_dot)

	_top_stamp_lbl = UIKit.make_mono_label("PHOTO  ·  NYC · WASHINGTON SQ  ·  SPECIMEN", 10, DS.INK_PRIMARY, true)
	stamp_h.add_child(_top_stamp_lbl)

	var top_spacer := Control.new()
	top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(top_spacer)

	# Right Stamp: Camera Settings (`50mm · f/2.0 · 1/500s · ISO 100`) + Active Look
	var tele_pill := PanelContainer.new()
	tele_pill.name = "CameraTelemetryPill"
	tele_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tele_pill.add_theme_stylebox_override("panel", UIKit.make_box(DS.BG_GLASS, DS.HAIRLINE_HI, 1, DS.RADIUS_CARD, 12, 7))
	top_row.add_child(tele_pill)

	var tele_h := HBoxContainer.new()
	tele_h.add_theme_constant_override("separation", 10)
	tele_h.alignment = BoxContainer.ALIGNMENT_CENTER
	tele_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tele_pill.add_child(tele_h)

	_telemetry_lbl = UIKit.make_mono_label("50mm · f/2.0 · 1/500s · ISO 100", 10, UIKit.V4_INK_PRIMARY, false)
	tele_h.add_child(_telemetry_lbl)

	var sep_v := UIKit.make_hairline(false, UIKit.V4_HAIRLINE)
	sep_v.custom_minimum_size = Vector2(1, 12)
	tele_h.add_child(sep_v)

	_look_badge_lbl = UIKit.make_mono_label("NATURAL", 10, UIKit.V4_INK_SECONDARY, true)
	tele_h.add_child(_look_badge_lbl)

	# 4. Saved Photo Confirmation Toast (`SAVED · scanmon_...png`)
	var saved_wrap := CenterContainer.new()
	saved_wrap.name = "SavedToastWrap"
	saved_wrap.set_anchors_preset(Control.PRESET_TOP_WIDE)
	saved_wrap.offset_top = 68
	saved_wrap.offset_bottom = 108
	saved_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_control.add_child(saved_wrap)

	_saved_pill = PanelContainer.new()
	_saved_pill.name = "SavedConfirmationPill"
	_saved_pill.visible = false
	_saved_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_saved_pill.add_theme_stylebox_override(
		"panel",
		UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE_HI, UIKit.V4_RADIUS_MD, 14, 7, 12)
	)
	saved_wrap.add_child(_saved_pill)

	var saved_h := HBoxContainer.new()
	saved_h.add_theme_constant_override("separation", 8)
	saved_h.alignment = BoxContainer.ALIGNMENT_CENTER
	_saved_pill.add_child(saved_h)

	var saved_dot := PanelContainer.new()
	saved_dot.custom_minimum_size = Vector2(7, 7)
	saved_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	saved_dot.add_theme_stylebox_override("panel", UIKit.make_box(UIKit.V4_SEM_GOOD, Color(0, 0, 0, 0), 0, 4, 0, 0))
	saved_h.add_child(saved_dot)

	_saved_pill_lbl = UIKit.make_mono_label("SAVED · scanmon_0.png", 10, UIKit.V4_INK_PRIMARY, true)
	saved_h.add_child(_saved_pill_lbl)

	# 5. Bottom Clean Control Dock (v4 12px container + 4px/8px buttons - ZERO 999px pill soup!)
	var dock_wrap := MarginContainer.new()
	dock_wrap.name = "BottomDockMargin"
	dock_wrap.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	dock_wrap.offset_top = -140
	dock_wrap.add_theme_constant_override("margin_left", 24)
	dock_wrap.add_theme_constant_override("margin_right", 24)
	dock_wrap.add_theme_constant_override("margin_bottom", 18)
	dock_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_control.add_child(dock_wrap)

	var dock_center := CenterContainer.new()
	dock_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock_wrap.add_child(dock_center)

	var dock_card := PanelContainer.new()
	dock_card.name = "PhotoModeDockCard"
	dock_card.mouse_filter = Control.MOUSE_FILTER_STOP
	var dock_sb := UIKit.make_box(DS.BG_ELEVATED, DS.HAIRLINE_HI, 1, DS.RADIUS_CARD, 16, 12)
	dock_card.add_theme_stylebox_override("panel", dock_sb)
	dock_center.add_child(dock_card)

	var dock_v := VBoxContainer.new()
	dock_v.add_theme_constant_override("separation", 10)
	dock_card.add_child(dock_v)

	# Dock Row 1: 4 Film Look Presets + Hairline + 4 Creature Pose Triggers
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	row1.alignment = BoxContainer.ALIGNMENT_CENTER
	dock_v.add_child(row1)

	row1.add_child(UIKit.make_mono_label("LOOK", 9, Color(1.0, 1.0, 1.0, 0.50), true))
	for entry in FILM_LOOKS:
		var lid: String = String(entry["id"])
		var btn := _make_dock_pill_button(String(entry["label"]), 36)
		btn.name = "LookBtn_" + lid
		btn.pressed.connect(func(): set_film_look(lid))
		row1.add_child(btn)
		_look_buttons[lid] = btn

	var row1_sep := UIKit.make_hairline(false, Color(1.0, 1.0, 1.0, 0.18))
	row1_sep.custom_minimum_size = Vector2(1, 22)
	row1.add_child(row1_sep)

	row1.add_child(UIKit.make_mono_label("POSE", 9, Color(1.0, 1.0, 1.0, 0.50), true))
	for p_name in POSE_OPTIONS:
		var p_btn := _make_dock_pill_button(p_name, 36)
		p_btn.name = "PoseBtn_" + p_name
		p_btn.pressed.connect(func(): request_pose(p_name))
		row1.add_child(p_btn)
		_pose_buttons[p_name] = p_btn

	# Dock Row 2: Grid Toggle + Zoom (- / mm / +) + Hero Shutter Button + Exit
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	dock_v.add_child(row2)

	_grid_button = _make_dock_pill_button("GRID ON", 40)
	_grid_button.name = "GridToggleButton"
	_grid_button.pressed.connect(func(): toggle_grid())
	row2.add_child(_grid_button)

	# Orbit / Zoom Stepper Cluster
	var zoom_box := HBoxContainer.new()
	zoom_box.add_theme_constant_override("separation", 4)
	row2.add_child(zoom_box)

	var btn_zoom_out := _make_dock_pill_button("−", 40, 40)
	btn_zoom_out.name = "ZoomOutButton"
	btn_zoom_out.pressed.connect(func(): request_zoom(0.45))
	zoom_box.add_child(btn_zoom_out)

	_zoom_mm_lbl = UIKit.make_mono_label("50mm", 11, UIKit.WHITE_PRIMARY, true)
	_zoom_mm_lbl.custom_minimum_size = Vector2(44, 0)
	_zoom_mm_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	zoom_box.add_child(_zoom_mm_lbl)

	var btn_zoom_in := _make_dock_pill_button("+", 40, 40)
	btn_zoom_in.name = "ZoomInButton"
	btn_zoom_in.pressed.connect(func(): request_zoom(-0.45))
	zoom_box.add_child(btn_zoom_in)

	var sp_l := Control.new()
	sp_l.custom_minimum_size = Vector2(14, 0)
	row2.add_child(sp_l)

	# Hero Shutter Trigger (v4 8px Warm Ivory CTA)
	_shutter_button = Button.new()
	_shutter_button.name = "ShutterButton"
	_shutter_button.text = "SHUTTER  [SPACE]"
	_shutter_button.custom_minimum_size = Vector2(172, 38)
	_shutter_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_shutter_button.add_theme_font_override("font", UIKit.font_medium())
	_shutter_button.add_theme_font_size_override("font_size", 11)
	_shutter_button.add_theme_color_override("font_color", UIKit.V4_BG_SOLID)
	_shutter_button.add_theme_color_override("font_hover_color", UIKit.V4_BG_SOLID)
	_shutter_button.add_theme_color_override("font_pressed_color", Color.WHITE)
	_shutter_button.add_theme_stylebox_override("normal", UIKit.make_box(DS.INK_PRIMARY, DS.INK_PRIMARY, 1, DS.RADIUS_SHARP, 16, 7))
	_shutter_button.add_theme_stylebox_override("hover", UIKit.make_box(Color.WHITE, Color.WHITE, 1, DS.RADIUS_SHARP, 16, 7))
	_shutter_button.add_theme_stylebox_override("pressed", UIKit.make_box(DS.SIGNAL, DS.SIGNAL, 1, DS.RADIUS_SHARP, 16, 7))
	_shutter_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_shutter_button.pressed.connect(func(): trigger_shutter())
	row2.add_child(_shutter_button)

	var sp_r := Control.new()
	sp_r.custom_minimum_size = Vector2(14, 0)
	row2.add_child(sp_r)

	_exit_button = _make_dock_pill_button("EXIT  [P]", 40)
	_exit_button.name = "ExitPhotoModeButton"
	_exit_button.pressed.connect(func(): close_photo_mode())
	row2.add_child(_exit_button)

	# 6. Full-screen 90 ms White Shutter Flash Overlay (above everything, non-blocking)
	_shutter_flash_rect = ColorRect.new()
	_shutter_flash_rect.name = "ShutterBlinkOverlay"
	_shutter_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shutter_flash_rect.color = Color(1.0, 1.0, 1.0, 0.0)
	_shutter_flash_rect.visible = false
	_shutter_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_control.add_child(_shutter_flash_rect)


func _make_dock_pill_button(label_text: String, min_h: int = 34, min_w: int = 0) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(min_w, min_h)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", UIKit.font_medium())
	btn.add_theme_font_size_override("font_size", 10)
	btn.add_theme_color_override("font_color", UIKit.V4_INK_SECONDARY)
	btn.add_theme_color_override("font_hover_color", UIKit.V4_INK_PRIMARY)
	btn.add_theme_color_override("font_pressed_color", UIKit.V4_INK_PRIMARY)
	btn.add_theme_stylebox_override("normal", UIKit.make_box(DS.SURFACE, DS.HAIRLINE, 1, DS.RADIUS_SHARP, 10, 5))
	btn.add_theme_stylebox_override("hover", UIKit.make_box(DS.SURFACE_HI, DS.HAIRLINE_HI, 1, DS.RADIUS_SHARP, 10, 5))
	btn.add_theme_stylebox_override("pressed", UIKit.make_box(DS.SURFACE_HI, DS.HAIRLINE_HI, 1, DS.RADIUS_SHARP, 10, 5))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn


func _style_pill_active(btn: Button, active: bool) -> void:
	if btn == null:
		return
	if active:
		btn.add_theme_color_override("font_color", DS.INK_ON_LIGHT)
		btn.add_theme_color_override("font_hover_color", DS.INK_ON_LIGHT)
		btn.add_theme_stylebox_override("normal", UIKit.make_box(DS.INK_PRIMARY, DS.INK_PRIMARY, 1, DS.RADIUS_SHARP, 10, 5))
		btn.add_theme_stylebox_override("hover", UIKit.make_box(Color.WHITE, Color.WHITE, 1, DS.RADIUS_SHARP, 10, 5))
	else:
		btn.add_theme_color_override("font_color", DS.INK_SECONDARY)
		btn.add_theme_color_override("font_hover_color", DS.INK_PRIMARY)
		btn.add_theme_stylebox_override("normal", UIKit.make_box(DS.SURFACE, DS.HAIRLINE, 1, DS.RADIUS_SHARP, 10, 5))
		btn.add_theme_stylebox_override("hover", UIKit.make_box(DS.SURFACE_HI, DS.HAIRLINE_HI, 1, DS.RADIUS_SHARP, 10, 5))


func _refresh_labels() -> void:
	if _top_stamp_lbl != null:
		_top_stamp_lbl.text = "PHOTO  ·  %s  ·  %s" % [_city_label, _species_label]
	if _telemetry_lbl != null:
		_telemetry_lbl.text = get_telemetry_text()
	if _look_badge_lbl != null:
		var look := _get_look_entry(_active_look_id)
		_look_badge_lbl.text = String(look.get("label", "NATURAL"))
	if _zoom_mm_lbl != null:
		_zoom_mm_lbl.text = "%dmm" % _focal_mm


func _refresh_button_states() -> void:
	for lid in _look_buttons.keys():
		_style_pill_active(_look_buttons[lid] as Button, String(lid) == _active_look_id)
	for p_name in _pose_buttons.keys():
		_style_pill_active(_pose_buttons[p_name] as Button, String(p_name) == _active_pose)
	if _grid_button != null:
		_grid_button.text = "GRID ON" if _grid_enabled else "GRID OFF"
		_style_pill_active(_grid_button, _grid_enabled)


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
