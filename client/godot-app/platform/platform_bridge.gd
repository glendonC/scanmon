class_name PlatformBridge
extends Node
## Thin Cross-Platform Capture, Haptics & Local Gateway Scan Bridge.
##
## - On iOS: delegates to the native `ScanmonCaptureBridge` singleton (single-owner ARSession
##   on LiDAR devices, mutually exclusive AVCaptureSession fallback, on-device Vision safety
##   gate, EXIF-stripped 784x784 JPEG <= 256 KB, CoreHaptics).
## - On macOS/Desktop: provides deterministic 784x784 JPEG import/capture fallback & HTTP
##   scan client calling `http://127.0.0.1:8787/v1/scans` via `HTTPRequest`.

signal capture_completed(jpeg_bytes: PackedByteArray, scale_cm_hint: float, sensor_depth_available: bool)
signal capture_rejected(reason: String)
signal gateway_scan_completed(response_dict: Dictionary)
signal gateway_enrichment_received(species_id: String, enrichment: Dictionary)
signal gateway_scan_failed(error_message: String)

const DEFAULT_GATEWAY_URL: String = "http://127.0.0.1:8787/v1/scans"
const MAX_UPLOAD_BYTES: int = 262144
const TARGET_CAPTURE_DIM: int = 784
const JPEG_QUALITY_LADDER: Array[float] = [0.86, 0.78, 0.68, 0.58, 0.46, 0.34, 0.22]

var gateway_url: String = DEFAULT_GATEWAY_URL
var player_id: String = "player_local_dev"
var bearer_token: String = ""
var last_enrichment: Dictionary = {}

var _http: HTTPRequest = null
var _ios_plugin: Object = null
var _ios_camera_started: bool = false


func _ready() -> void:
	# Honor optional SCANMON_GATEWAY_URL & SCANMON_LAN_TOKEN env vars so LAN party sessions connect in 1 click!
	var env_gw := OS.get_environment("SCANMON_GATEWAY_URL").strip_edges()
	if not env_gw.is_empty():
		if not env_gw.ends_with("/v1/scans"):
			env_gw = env_gw.trim_suffix("/") + "/v1/scans"
		gateway_url = env_gw
	var env_tok := OS.get_environment("SCANMON_LAN_TOKEN").strip_edges()
	if not env_tok.is_empty():
		bearer_token = env_tok

	_http = HTTPRequest.new()
	_http.name = "GatewayHTTPRequest"
	_http.timeout = 22.0
	_http.request_completed.connect(_on_gateway_request_completed)
	add_child(_http)

	if Engine.has_singleton("ScanmonCaptureBridge"):
		_ios_plugin = Engine.get_singleton("ScanmonCaptureBridge")
		# P1-C: Wire native iOS plugin signals cleanly into PlatformBridge
		if _ios_plugin.has_signal("capture_completed"):
			_ios_plugin.connect("capture_completed", _on_ios_capture_completed)
		if _ios_plugin.has_signal("capture_rejected"):
			_ios_plugin.connect("capture_rejected", _on_ios_capture_rejected)


func _exit_tree() -> void:
	release_ios_camera()


func release_ios_camera() -> void:
	if _ios_plugin != null and _ios_camera_started and _ios_plugin.has_method("releaseCameraImmediately"):
		_ios_plugin.call("releaseCameraImmediately")
	_ios_camera_started = false


func _on_ios_capture_completed(jpeg_bytes: PackedByteArray, scale_cm_hint: float, sensor_depth_available: bool) -> void:
	release_ios_camera()
	capture_completed.emit(jpeg_bytes, scale_cm_hint, sensor_depth_available)


func _on_ios_capture_rejected(reason: String) -> void:
	release_ios_camera()
	capture_rejected.emit(reason)


func is_ios_native_available() -> bool:
	return _ios_plugin != null


func trigger_haptic(kind: String = "light") -> void:
	if _ios_plugin != null and _ios_plugin.has_method("triggerHaptic"):
		_ios_plugin.call("triggerHaptic", kind)
		return
	# Fallback to Godot vibration on mobile handsets if available
	if OS.has_feature("mobile"):
		var dur_ms: int = 22
		match kind:
			"heavy", "hydrant_rupture":
				dur_ms = 55
			"electric_chain":
				dur_ms = 40
			"pet":
				dur_ms = 16
			_:
				dur_ms = 22
		Input.vibrate_handheld(dur_ms)


func capture_photo_or_import(optional_image_path: String = "") -> void:
	if _ios_plugin != null and _ios_plugin.has_method("captureSanitizedFrame"):
		if not _ios_camera_started and _ios_plugin.has_method("startCameraSession"):
			_ios_plugin.call("startCameraSession")
			_ios_camera_started = true
		_ios_plugin.call("captureSanitizedFrame")
		return

	# Desktop / headless deterministic 784x784 EXIF-free JPEG builder
	var img: Image = null
	if not optional_image_path.is_empty() and FileAccess.file_exists(optional_image_path):
		var loaded := Image.new()
		if loaded.load(optional_image_path) == OK:
			img = loaded

	if img == null:
		img = _build_synthetic_784_card_image()
	submit_scan_image(img)


func submit_scan_image(img: Image) -> void:
	## Any picture (camera frame, imported file) becomes the upload the server accepts.
	var jpeg: PackedByteArray = encode_scan_jpeg(img)
	if jpeg.is_empty():
		capture_rejected.emit("That picture could not be made small enough to send")
		return
	capture_completed.emit(jpeg, 12.0, false)


static func prepare_scan_image(img: Image) -> Image:
	## Center crop to a square and scale to exactly 784 x 784 RGB8. Returns null for no picture.
	if img == null or img.is_empty():
		return null
	var out: Image = img.duplicate() as Image
	if out.is_compressed():
		out.decompress()
	out.convert(Image.FORMAT_RGB8)
	var w: int = out.get_width()
	var h: int = out.get_height()
	if w != h:
		var side: int = mini(w, h)
		out = out.get_region(Rect2i(int((w - side) / 2.0), int((h - side) / 2.0), side, side))
	if out.get_width() != TARGET_CAPTURE_DIM or out.get_height() != TARGET_CAPTURE_DIM:
		out.resize(TARGET_CAPTURE_DIM, TARGET_CAPTURE_DIM, Image.INTERPOLATE_LANCZOS)
	return out


static func encode_scan_jpeg(img: Image) -> PackedByteArray:
	## Exactly 784 x 784 JPEG at or under MAX_UPLOAD_BYTES. Quality steps down until it fits.
	## Returns an empty array when there is no picture or it cannot fit.
	var sq: Image = prepare_scan_image(img)
	if sq == null:
		return PackedByteArray()
	for quality in JPEG_QUALITY_LADDER:
		var jpeg: PackedByteArray = sq.save_jpg_to_buffer(quality)
		if not jpeg.is_empty() and jpeg.size() <= MAX_UPLOAD_BYTES:
			return jpeg
	return PackedByteArray()


func scan_via_local_gateway(
	jpeg_bytes: PackedByteArray,
	scale_cm_hint: float = 12.0,
	sensor_depth_available: bool = false,
	endpoint_url: String = ""
) -> Error:
	if _http == null:
		gateway_scan_failed.emit("PlatformBridge HTTPRequest not initialized")
		return ERR_UNCONFIGURED
	if jpeg_bytes.is_empty() or jpeg_bytes.size() > MAX_UPLOAD_BYTES:
		gateway_scan_failed.emit("JPEG payload must be 1..%d bytes" % MAX_UPLOAD_BYTES)
		return ERR_INVALID_PARAMETER

	var url: String = gateway_url if endpoint_url.is_empty() else endpoint_url
	var headers := PackedStringArray([
		"Content-Type: image/jpeg",
		"x-player-id: %s" % player_id,
		"x-scale-cm-hint: %.2f" % scale_cm_hint,
		"x-sensor-depth-available: %s" % ("true" if sensor_depth_available else "false"),
		"x-m1-rig-compat: true",
	])
	if not bearer_token.is_empty():
		headers.append("Authorization: Bearer %s" % bearer_token)

	var err: Error = _http.request_raw(url, headers, HTTPClient.METHOD_POST, jpeg_bytes)
	if err != OK:
		gateway_scan_failed.emit("Failed to dispatch HTTP scan request (err=%d)" % err)
	return err


func _on_gateway_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		gateway_scan_failed.emit("Gateway unreachable (HTTPRequest result=%d)" % result)
		return
	var text := body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if response_code < 200 or response_code >= 300:
		gateway_scan_failed.emit("Gateway HTTP %d: %s" % [response_code, text.left(140)])
		return
	if typeof(parsed) != TYPE_DICTIONARY:
		gateway_scan_failed.emit("Gateway returned non-JSON payload")
		return
	var resp_dict := parsed as Dictionary
	var enr: Variant = resp_dict.get("enrichment", null)
	if typeof(enr) == TYPE_DICTIONARY:
		last_enrichment = enr as Dictionary
		var sid: String = String(last_enrichment.get("species_id", ""))
		gateway_enrichment_received.emit(sid, last_enrichment)
	else:
		last_enrichment = {}
	gateway_scan_completed.emit(resp_dict)


func _build_synthetic_784_card_image() -> Image:
	# Cleanly shaded glazed terracotta mug on exact #808080 matte background (784x784 RGB8, zero EXIF)
	var img := Image.create(TARGET_CAPTURE_DIM, TARGET_CAPTURE_DIM, false, Image.FORMAT_RGB8)
	img.fill(Color8(128, 128, 128))

	# Curved C-handle loop on right side of vessel
	var hcx: float = 528.0
	var hcy: float = 415.0
	for y in range(285, 545):
		var dy: float = (float(y) - hcy) / 122.0
		for x in range(470, 650):
			var dx: float = (float(x) - hcx) / 96.0
			var dist: float = sqrt(dx * dx + dy * dy)
			if dist >= 0.62 and dist <= 1.0 and x >= 496:
				var tube_t: float = 1.0 - absf((dist - 0.81) / 0.19)
				var shade: float = 0.66 + 0.34 * tube_t
				var col := Color(0.76 * shade, 0.36 * shade, 0.22 * shade)
				img.set_pixel(x, y, col)

	# Cylindrical stoneware mug body with directional shading, unglazed clay foot, and specular glaze streak
	var body_l: int = 216
	var body_r: int = 516
	var body_t: int = 224
	var body_b: int = 602
	var mid_x: float = 0.5 * float(body_l + body_r)
	var half_w: float = 0.5 * float(body_r - body_l)
	for y in range(body_t, body_b + 36):
		var taper: float = 1.0 - 0.08 * clampf(float(y - body_t) / float(body_b - body_t), 0.0, 1.0)
		var cur_hw: float = half_w * taper
		for x in range(body_l - 8, body_r + 8):
			var nx: float = (float(x) - mid_x) / maxf(1.0, cur_hw)
			if absf(nx) > 1.0:
				continue
			# Curved bottom base ellipse
			if y > body_b:
				var by: float = float(y - body_b) / 34.0
				if nx * nx + by * by > 1.0:
					continue
			var nz: float = sqrt(maxf(0.0, 1.0 - nx * nx))
			# Directional key light from upper-left + soft fill
			var lambert: float = clampf(-0.48 * nx + 0.84 * nz, 0.18, 1.0)
			var spec: float = pow(clampf(-0.35 * nx + 0.92 * nz, 0.0, 1.0), 18.0) * 0.42
			var is_raw_foot: bool = y > body_b - 28
			var base_r: float = 0.62 if is_raw_foot else 0.78
			var base_g: float = 0.32 if is_raw_foot else 0.36
			var base_b: float = 0.21 if is_raw_foot else 0.22
			var glaze_spec: float = 0.04 * spec if is_raw_foot else spec
			# Subtle deterministic kiln speckle
			var hash_v: int = ((x * 73856093) ^ (y * 19349663)) & 255
			var speckle: float = -0.14 if (not is_raw_foot and hash_v < 5) else 0.0
			var r: float = clampf(base_r * lambert + glaze_spec + speckle, 0.0, 1.0)
			var g: float = clampf(base_g * lambert + glaze_spec + speckle * 0.7, 0.0, 1.0)
			var b: float = clampf(base_b * lambert + glaze_spec + speckle * 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(r, g, b))

	# Flared rim lip + hollow cream-glazed interior ellipse at top
	var rim_rx: float = half_w + 4.0
	var rim_ry: float = 42.0
	for y in range(body_t - 46, body_t + 46):
		var dy: float = (float(y) - float(body_t)) / rim_ry
		for x in range(body_l - 8, body_r + 8):
			var dx: float = (float(x) - mid_x) / rim_rx
			var d2: float = dx * dx + dy * dy
			if d2 <= 1.0:
				if d2 <= 0.76:
					# Hollow cream-glazed interior shadowed toward back wall
					var cavity_shade: float = clampf(0.64 + 0.30 * (dy + 0.55) - 0.14 * dx, 0.45, 0.96)
					img.set_pixel(x, y, Color(0.92 * cavity_shade, 0.87 * cavity_shade, 0.78 * cavity_shade))
				else:
					# Rounded glazed lip highlight
					var lip_hl: float = clampf(0.82 - 0.20 * dx + 0.18 * (1.0 - absf(dy)), 0.55, 1.0)
					img.set_pixel(x, y, Color(0.86 * lip_hl, 0.48 * lip_hl, 0.34 * lip_hl))
	return img
