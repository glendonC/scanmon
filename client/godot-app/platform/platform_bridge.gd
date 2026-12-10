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
## Every report from the server while it works on a scan: {status, stage, stages, seen, elapsed_ms}.
signal scan_progress(job: Dictionary)
## Once per scan: the facts the server read off the photo (object, materials, colours, traits).
signal scan_seen(seen: Dictionary)

const DEFAULT_GATEWAY_URL: String = "http://127.0.0.1:8787/v1/scans"
const MAX_UPLOAD_BYTES: int = 262144
const TARGET_CAPTURE_DIM: int = 784
const JPEG_QUALITY_LADDER: Array[float] = [0.86, 0.78, 0.68, 0.58, 0.46, 0.34, 0.22]
## A first discovery takes about 47 s on the server. A scan is sent as a job that answers at once
## and is then polled; the long send limit covers a server that still answers in one reply.
const SUBMIT_TIMEOUT_S: float = 90.0
const POLL_INTERVAL_S: float = 0.25
const POLL_TIMEOUT_S: float = 8.0
const SCAN_DEADLINE_S: float = 180.0
const MAX_POLL_FAILURES: int = 6

## Where an install keeps its player id.
const DEFAULT_IDENTITY_PATH: String = "user://scanmon_player_identity.json"
## Makes one process another player, so two windows on one machine can share a room. The
## command line form is `--player-id=<id>` after the `--` that ends the engine's own options.
const PLAYER_ID_ENV: String = "SCANMON_PLAYER_ID"
const PLAYER_ID_ARG: String = "--player-id"
const PLAYER_ID_PREFIX: String = "ply_"
const PLAYER_ID_RANDOM_BYTES: int = 8
## The server keeps at most this much of an id. These characters need no escaping in a URL.
const PLAYER_ID_MAX_LEN: int = 64
const PLAYER_ID_CHARS: String = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"

var gateway_url: String = DEFAULT_GATEWAY_URL
## Tests point this at their own file before the id is first read.
var identity_path: String = DEFAULT_IDENTITY_PATH
## Who this install is to the server: sent on every scan and used to join a room. Read on first
## use: an override for this process if one is given, else the id saved for this install.
var player_id: String = "":
	get:
		if player_id.is_empty():
			player_id = resolve_player_id(identity_path)
		return player_id
var bearer_token: String = ""
var last_enrichment: Dictionary = {}

## Off in tests that feed server replies by hand instead of over the network.
var auto_poll: bool = true

var _http: HTTPRequest = null
var _poll_http: HTTPRequest = null
var _poll_timer: Timer = null
var _scan_in_flight: bool = false
var _job_id: String = ""
var _job_poll_url: String = ""
var _scan_started_msec: int = 0
var _poll_failures: int = 0
var _seen_hash: int = 0
var _last_job: Dictionary = {}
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
	# Reading the id here makes and saves it on a first start, before any scan or room join.
	if player_id.is_empty():
		push_warning("PlatformBridge: this install has no player id")

	_http = HTTPRequest.new()
	_http.name = "GatewayHTTPRequest"
	_http.timeout = SUBMIT_TIMEOUT_S
	_http.request_completed.connect(_on_gateway_request_completed)
	add_child(_http)

	_poll_http = HTTPRequest.new()
	_poll_http.name = "ScanJobPollRequest"
	_poll_http.timeout = POLL_TIMEOUT_S
	_poll_http.request_completed.connect(_on_poll_completed)
	add_child(_poll_http)
	_poll_timer = Timer.new()
	_poll_timer.name = "ScanJobPollTimer"
	_poll_timer.wait_time = POLL_INTERVAL_S
	_poll_timer.one_shot = false
	_poll_timer.timeout.connect(_on_poll_timer)
	add_child(_poll_timer)

	if Engine.has_singleton("ScanmonCaptureBridge"):
		_ios_plugin = Engine.get_singleton("ScanmonCaptureBridge")
		# P1-C: Wire native iOS plugin signals cleanly into PlatformBridge
		if _ios_plugin.has_signal("capture_completed"):
			_ios_plugin.connect("capture_completed", _on_ios_capture_completed)
		if _ios_plugin.has_signal("capture_rejected"):
			_ios_plugin.connect("capture_rejected", _on_ios_capture_rejected)


func _exit_tree() -> void:
	release_ios_camera()


static func resolve_player_id(path: String = DEFAULT_IDENTITY_PATH) -> String:
	## The id this process plays as. An override is used for this process only and never saved.
	var forced: String = player_id_from_args(OS.get_cmdline_user_args())
	if forced.is_empty():
		forced = player_id_from_args(OS.get_cmdline_args())
	if forced.is_empty():
		forced = clean_player_id(OS.get_environment(PLAYER_ID_ENV))
	if not forced.is_empty():
		return forced
	var saved: String = load_player_id(path)
	if not saved.is_empty():
		return saved
	var made: String = new_player_id()
	save_player_id(path, made)
	return made


static func new_player_id() -> String:
	## Random bytes only: the id leaves the machine, so it is not made from the machine name,
	## the user name or any hardware id.
	var bytes: PackedByteArray = Crypto.new().generate_random_bytes(PLAYER_ID_RANDOM_BYTES)
	if bytes.size() != PLAYER_ID_RANDOM_BYTES:
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		bytes = PackedByteArray()
		for _i in range(PLAYER_ID_RANDOM_BYTES):
			bytes.append(rng.randi() & 0xFF)
	return PLAYER_ID_PREFIX + bytes.hex_encode()


static func clean_player_id(raw: String) -> String:
	## What is left of `raw` once it is something the server keeps exactly as sent.
	var out: String = ""
	for i in range(raw.length()):
		if PLAYER_ID_CHARS.contains(raw[i]):
			out += raw[i]
			if out.length() >= PLAYER_ID_MAX_LEN:
				break
	return out


static func player_id_from_args(args: PackedStringArray) -> String:
	## `--player-id=<id>` or `--player-id <id>`. Returns "" when no id is given.
	for i in range(args.size()):
		var arg: String = args[i]
		if arg.begins_with(PLAYER_ID_ARG + "="):
			return clean_player_id(arg.substr(PLAYER_ID_ARG.length() + 1))
		if arg == PLAYER_ID_ARG and i + 1 < args.size() and not args[i + 1].begins_with("--"):
			return clean_player_id(args[i + 1])
	return ""


static func load_player_id(path: String) -> String:
	## The id saved at `path`. Returns "" for a missing or damaged file, or an id the server
	## would not keep as it is.
	if not FileAccess.file_exists(path):
		return ""
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return ""
	var saved: String = str((json.data as Dictionary).get("player_id", ""))
	return saved if saved == clean_player_id(saved) else ""


static func save_player_id(path: String, id: String) -> bool:
	## Written to a side file first and then moved into place, so a crash never leaves half a file.
	var tmp_path: String = "%s.%d.tmp" % [path, OS.get_process_id()]
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_warning("PlatformBridge: could not save the player id to %s, so it lasts for this run only" % path)
		return false
	f.store_string(JSON.stringify({"schema_version": "scanmon.player_identity.v1", "player_id": id}, "  ") + "\n")
	f.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return DirAccess.rename_absolute(tmp_path, path) == OK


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
	## Sends one photo to the scan server as a job. Progress arrives on `scan_progress` and
	## `scan_seen`; the scan always ends with `gateway_scan_completed` or `gateway_scan_failed`.
	if _http == null:
		gateway_scan_failed.emit("The game is not ready to send a scan yet.")
		return ERR_UNCONFIGURED
	if jpeg_bytes.is_empty() or jpeg_bytes.size() > MAX_UPLOAD_BYTES:
		gateway_scan_failed.emit("The photo must be smaller than %d KB." % int(MAX_UPLOAD_BYTES / 1024.0))
		return ERR_INVALID_PARAMETER
	cancel_scan()

	var url: String = gateway_url if endpoint_url.is_empty() else endpoint_url
	var headers := PackedStringArray([
		"Content-Type: image/jpeg",
		"x-player-id: %s" % player_id,
		"x-scale-cm-hint: %.2f" % scale_cm_hint,
		"x-sensor-depth-available: %s" % ("true" if sensor_depth_available else "false"),
		"x-m1-rig-compat: true",
		"x-scan-job: true",
	])
	if not bearer_token.is_empty():
		headers.append("Authorization: Bearer %s" % bearer_token)

	_scan_in_flight = true
	_scan_started_msec = Time.get_ticks_msec()
	_job_poll_url = url.trim_suffix("/") + "/jobs/"
	var err: Error = _http.request_raw(url, headers, HTTPClient.METHOD_POST, jpeg_bytes)
	if err != OK:
		_fail_scan("The photo could not be sent (error %d). Check the server address." % err)
	return err


func is_scan_in_flight() -> bool:
	return _scan_in_flight


func get_scan_elapsed_s() -> float:
	return float(Time.get_ticks_msec() - _scan_started_msec) / 1000.0 if _scan_in_flight else 0.0


func get_last_scan_job() -> Dictionary:
	return _last_job


func cancel_scan() -> void:
	## Stops waiting for the scan in flight. The server finishes it on its own; no signal follows.
	if _http != null and _http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_http.cancel_request()
	_stop_polling()
	_scan_in_flight = false
	_last_job = {}


func _stop_polling() -> void:
	if _poll_timer != null:
		_poll_timer.stop()
	if _poll_http != null and _poll_http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_poll_http.cancel_request()
	_job_id = ""
	_poll_failures = 0
	_seen_hash = 0


func _fail_scan(message: String) -> void:
	_stop_polling()
	_scan_in_flight = false
	gateway_scan_failed.emit(message)


func _complete_scan(resp_dict: Dictionary) -> void:
	_emit_seen(resp_dict.get("seen", null))
	_stop_polling()
	_scan_in_flight = false
	var enr: Variant = resp_dict.get("enrichment", null)
	if typeof(enr) == TYPE_DICTIONARY:
		last_enrichment = enr as Dictionary
		var sid: String = String(last_enrichment.get("species_id", ""))
		gateway_enrichment_received.emit(sid, last_enrichment)
	else:
		last_enrichment = {}
	gateway_scan_completed.emit(resp_dict)


func _on_gateway_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	if not _scan_in_flight:
		return
	if result != HTTPRequest.RESULT_SUCCESS:
		_fail_scan(describe_scan_failure(0, result))
		return
	var text := body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if response_code < 200 or response_code >= 300:
		var detail: Variant = (parsed as Dictionary).get("detail", text) if typeof(parsed) == TYPE_DICTIONARY else text
		_fail_scan(describe_scan_failure(response_code, detail))
		return
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail_scan("The server sent an answer the game could not read.")
		return
	var resp_dict := parsed as Dictionary
	if response_code == 202 and resp_dict.has("job_id"):
		_job_id = String(resp_dict["job_id"])
		_job_poll_url += _job_id
		_poll_failures = 0
		_apply_job_update(resp_dict)
		if _scan_in_flight and auto_poll and _poll_timer != null:
			_poll_timer.start(POLL_INTERVAL_S)
		return
	# A server without scan jobs answers with the finished creature in one reply.
	_complete_scan(resp_dict)


func _on_poll_timer() -> void:
	if _job_id.is_empty():
		_poll_timer.stop()
		return
	if _check_scan_deadline():
		return
	if _poll_http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var headers := PackedStringArray(["x-player-id: %s" % player_id])
	if not bearer_token.is_empty():
		headers.append("Authorization: Bearer %s" % bearer_token)
	if _poll_http.request(_job_poll_url, headers, HTTPClient.METHOD_GET) != OK:
		_note_poll_failure()


func _check_scan_deadline() -> bool:
	## True when the scan ran out of time and was failed.
	if not _scan_in_flight:
		return false
	if float(Time.get_ticks_msec() - _scan_started_msec) / 1000.0 <= SCAN_DEADLINE_S:
		return false
	_fail_scan("The server took longer than %d minutes. Your creature may still be made: try the same photo again." % int(SCAN_DEADLINE_S / 60.0))
	return true


func _note_poll_failure() -> void:
	_poll_failures += 1
	if _poll_failures >= MAX_POLL_FAILURES:
		_fail_scan("Lost contact with the server while it was making your creature. Check the connection and try again.")


func _on_poll_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	if _job_id.is_empty() or not _scan_in_flight:
		return
	if result != HTTPRequest.RESULT_SUCCESS or response_code >= 500:
		_note_poll_failure()
		return
	if response_code == 404:
		_fail_scan("The server lost track of this scan. It may have restarted. Try again.")
		return
	if response_code == 401 or response_code == 403:
		_fail_scan(describe_scan_failure(response_code, ""))
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if response_code != 200 or typeof(parsed) != TYPE_DICTIONARY:
		_note_poll_failure()
		return
	_poll_failures = 0
	_apply_job_update(parsed as Dictionary)
	_check_scan_deadline()


func _apply_job_update(job: Dictionary) -> void:
	_last_job = job
	scan_progress.emit(job)
	_emit_seen(job.get("seen", null))
	match String(job.get("status", "running")):
		"done":
			var res: Variant = job.get("result", null)
			if typeof(res) == TYPE_DICTIONARY:
				_complete_scan(res as Dictionary)
			else:
				_fail_scan("The server finished the scan but sent no creature.")
		"failed":
			var err: Variant = job.get("error", null)
			if typeof(err) == TYPE_DICTIONARY:
				_fail_scan(describe_scan_failure(int((err as Dictionary).get("status_code", 500)), (err as Dictionary).get("detail", "")))
			else:
				_fail_scan(describe_scan_failure(500, ""))


func _emit_seen(seen: Variant) -> void:
	## The server's reading grows while the model writes it: each change is passed on once.
	if typeof(seen) != TYPE_DICTIONARY:
		return
	var h: int = (seen as Dictionary).hash()
	if h == _seen_hash:
		return
	_seen_hash = h
	scan_seen.emit(seen as Dictionary)


static func describe_scan_failure(status_code: int, detail: Variant) -> String:
	## One plain sentence for the player. status_code 0 means the server could not be reached.
	var text: String = str(detail).to_lower() if typeof(detail) != TYPE_DICTIONARY else ""
	match status_code:
		0:
			return "Cannot reach the scan server. Check that it is running and that you joined it."
		401, 403:
			return "The server did not accept this game. Join the server again."
		413:
			return "The photo is too large for the server."
		422:
			if typeof(detail) == TYPE_DICTIONARY and String((detail as Dictionary).get("error", "")) == "scan_rejected_policy":
				return "This photo cannot be scanned. People and well known characters are not allowed. Try an everyday object."
			return "The server could not read this photo. Take it again."
		429:
			return "You reached the limit of new scans for today. Objects you already scanned still work."
		502:
			return "The creature model gave an answer the server could not use. Try again."
		503:
			if text.contains("spend") or text.contains("budget"):
				return "The server reached its spending limit for today."
			return "The creature model is busy. Try again in a moment."
		500:
			return "The server hit an error while making this creature. Try again."
	return "The server answered with error %d. Try again." % status_code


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
