extends SceneTree
## In-game scan experience: laptop camera capture, waiting, analysis, reveal, save.
##
## Headless checks for every step between pointing the camera at an object and standing in the
## world with the new creature. No camera, no server and no renderer are needed: the camera is fed
## a fixed picture and the server replies are played back from dictionaries.
##
## Run:
##   /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_scan_experience.gd

const DS = preload("res://ui/design_system.gd")
const BridgeCls = preload("res://platform/platform_bridge.gd")
const CameraCls = preload("res://platform/laptop_camera.gd")
const ScanCls = preload("res://ui/scan_screen.gd")

const RESOLUTIONS: Array[Vector2] = [Vector2(1280.0, 800.0), Vector2(1720.0, 720.0)]
## Words the scan screen must not show to a player.
const BANNED_WORDS: PackedStringArray = ["specimen", "gateway", "calibration"]

var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		push_error("[FAIL] " + msg)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var t0: int = Time.get_ticks_usec()
	print("=================================================================")
	print("scan experience: camera capture, waiting, analysis, reveal, save")
	print("=================================================================")
	_test_capture_sizing()
	_test_camera_choice_and_crop()
	await _test_camera_node()
	for res in RESOLUTIONS:
		await _test_scan_screen_camera(res)

	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _total, ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for f in _failures:
			print("  - ", f)
		quit(1)


# =============================================================================
# Helpers
# =============================================================================
func _settle(frames: int = 3) -> void:
	for i in range(frames):
		await process_frame


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _make_viewport(res: Vector2) -> SubViewport:
	var sv := SubViewport.new()
	sv.size = Vector2i(res)
	sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(sv)
	return sv


func _make_host(sv: SubViewport, res: Vector2) -> Control:
	var host := Control.new()
	host.name = "Host"
	host.size = res
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv.add_child(host)
	return host


func _free_host(sv: SubViewport, host: Control) -> void:
	sv.remove_child(host)
	host.free()
	root.remove_child(sv)
	sv.free()


func _find_named(n: Node, node_name: String) -> Node:
	for c in n.get_children():
		if c.name == node_name:
			return c
		var deep := _find_named(c, node_name)
		if deep != null:
			return deep
	return null


func _noise_image(w: int, h: int, seed_val: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in range(h):
		for x in range(w):
			img.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf()))
	return img


func _banded_image(w: int, h: int) -> Image:
	## Left third red, middle third green, right third blue.
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var third: int = int(w / 3.0)
	img.fill_rect(Rect2i(0, 0, third, h), Color(1.0, 0.0, 0.0))
	img.fill_rect(Rect2i(third, 0, third, h), Color(0.0, 1.0, 0.0))
	img.fill_rect(Rect2i(third * 2, 0, w - third * 2, h), Color(0.0, 0.0, 1.0))
	return img


func _visible_texts(scope: Node) -> PackedStringArray:
	## Every string a player can read under scope: labels, button captions, stage plates.
	var out := PackedStringArray()
	var stack: Array = [scope]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			if c is Window:
				continue
			stack.append(c)
		if not (n is Control) or not (n as Control).is_visible_in_tree():
			continue
		if n is Label:
			out.append((n as Label).text)
		elif n is DS.DSButton:
			out.append((n as DS.DSButton).caption)
		elif n is DS.DSStatChip:
			out.append("%s %s" % [(n as DS.DSStatChip).label, (n as DS.DSStatChip).value])
		elif n is ScanCls.StageOverlay:
			out.append((n as ScanCls.StageOverlay).tag_text)
			out.append((n as ScanCls.StageOverlay).caption_text)
			out.append((n as ScanCls.StageOverlay).notice_title)
			out.append((n as ScanCls.StageOverlay).notice_body)
	return out


func _assert_plain_words(tag: String, scope: Node) -> void:
	var hits: Array[String] = []
	for t in _visible_texts(scope):
		var low: String = t.to_lower()
		for w in BANNED_WORDS:
			if low.contains(w):
				hits.append("'%s' in '%s'" % [w, t])
		if t.contains(char(0x2014)):
			hits.append("long dash in '%s'" % t)
	_assert(hits.is_empty(), "%s: plain words only (%s)" % [tag, ", ".join(hits)])


# =============================================================================
# 1. Capture sizing: what is sent is exactly what the server accepts
# =============================================================================
func _test_capture_sizing() -> void:
	print("\n[1] capture sizing")
	var cases: Array = [
		["landscape camera frame 1280x720", _banded_image(1280, 720)],
		["portrait phone photo 600x900", _banded_image(600, 900)],
		["small picture 96x64", _banded_image(96, 64)],
		["worst case noise 1600x1200", _noise_image(1600, 1200, 7)],
	]
	for c in cases:
		var jpeg: PackedByteArray = BridgeCls.encode_scan_jpeg(c[1])
		_assert(jpeg.size() > 500 and jpeg.size() <= BridgeCls.MAX_UPLOAD_BYTES, "%s: JPEG is at most 256 KB (%d bytes)" % [c[0], jpeg.size()])
		_assert(jpeg.size() >= 3 and jpeg[0] == 0xFF and jpeg[1] == 0xD8 and jpeg[2] == 0xFF, "%s: output is a JPEG" % c[0])
		var back := Image.new()
		var err: int = back.load_jpg_from_buffer(jpeg)
		_assert(err == OK and back.get_width() == 784 and back.get_height() == 784, "%s: decodes to exactly 784 x 784 (%dx%d)" % [c[0], back.get_width(), back.get_height()])

	# The crop keeps the center: a wide picture loses its red and blue sides.
	var sq: Image = BridgeCls.prepare_scan_image(_banded_image(900, 300))
	var ok_center: bool = sq != null and sq.get_format() == Image.FORMAT_RGB8
	if ok_center:
		for px in [Vector2i(8, 392), Vector2i(392, 392), Vector2i(775, 392)]:
			var col: Color = sq.get_pixelv(px)
			if not (col.g > 0.9 and col.r < 0.1 and col.b < 0.1):
				ok_center = false
	_assert(ok_center, "a wide picture is center cropped, not squashed")

	_assert(BridgeCls.encode_scan_jpeg(null).is_empty(), "no picture gives no upload")
	_assert(BridgeCls.encode_scan_jpeg(Image.new()).is_empty(), "an empty picture gives no upload")

	# The bridge reports the result through its signals.
	var bridge := BridgeCls.new()
	root.add_child(bridge)
	var got: Array = []
	var rejected: Array[String] = []
	bridge.capture_completed.connect(func(jpg: PackedByteArray, _s: float, _d: bool): got.append(jpg.size()))
	bridge.capture_rejected.connect(func(r: String): rejected.append(r))
	bridge.submit_scan_image(_banded_image(1280, 720))
	bridge.submit_scan_image(null)
	_assert(got.size() == 1 and int(got[0]) <= BridgeCls.MAX_UPLOAD_BYTES, "submit_scan_image emits capture_completed with the upload")
	_assert(rejected.size() == 1 and not rejected[0].is_empty(), "submit_scan_image with no picture emits capture_rejected with a reason")
	root.remove_child(bridge)
	bridge.free()


# =============================================================================
# 2. Which camera is used and how its frame is cropped
# =============================================================================
func _test_camera_choice_and_crop() -> void:
	print("\n[2] camera choice and crop")
	_assert(CameraCls.pick_default_feed_index(PackedStringArray(["Insta360 Virtual Camera", "MacBook Pro Camera", "Phone Camera"])) == 1, "the laptop's own camera wins over virtual and phone cameras")
	_assert(CameraCls.pick_default_feed_index(PackedStringArray(["OBS Virtual Camera", "USB Webcam"])) == 1, "a real webcam wins over a virtual camera")
	_assert(CameraCls.pick_default_feed_index(PackedStringArray(["Insta360 Virtual Camera"])) == 0, "a lone virtual camera is still used")
	_assert(CameraCls.pick_default_feed_index(PackedStringArray()) == -1, "no cameras gives no choice")

	_assert(CameraCls.crop_scale_for(Vector2(1280, 720)).is_equal_approx(Vector2(0.5625, 1.0)), "a 16:9 frame samples its center square")
	_assert(CameraCls.crop_scale_for(Vector2(720, 1280)).is_equal_approx(Vector2(1.0, 0.5625)), "a portrait frame samples its center square")
	_assert(CameraCls.crop_scale_for(Vector2(640, 640)).is_equal_approx(Vector2.ONE), "a square frame is used whole")
	_assert(CameraCls.crop_scale_for(Vector2.ZERO).is_equal_approx(Vector2.ONE), "an unknown frame size is safe")

	var sq: Image = CameraCls.crop_center_square(_banded_image(900, 300))
	_assert(sq.get_width() == 300 and sq.get_height() == 300 and sq.get_pixel(150, 150).g > 0.9, "crop_center_square keeps the middle")

	for st in [CameraCls.State.NO_CAMERA, CameraCls.State.BLOCKED, CameraCls.State.STARTING, CameraCls.State.LIVE]:
		_assert(CameraCls.message_for_state(st).length() > 10, "camera state %d has a message for the player" % st)
	_assert(CameraCls.message_for_state(CameraCls.State.BLOCKED).contains("System Settings"), "the blocked message says where to allow the camera")


func _test_camera_node() -> void:
	print("\n[2b] camera node without a camera")
	var before := _orphans()
	var cam := CameraCls.new()
	root.add_child(cam)
	var states: Array[int] = []
	cam.state_changed.connect(func(s: int, _m: String): states.append(s))
	cam.start()
	_assert(cam.get_state() == CameraCls.State.NO_CAMERA and states == [CameraCls.State.NO_CAMERA], "with no display there is no camera, and the node says so")
	_assert(cam.capture_image() == null, "no camera gives no picture")
	cam.stop()
	_assert(cam.get_state() == CameraCls.State.OFF, "stop switches the camera off")

	cam.set_still_source(_banded_image(1280, 720))
	cam.start()
	_assert(cam.is_live(), "a fixed test picture counts as a live camera")
	var shot: Image = cam.capture_image()
	_assert(shot != null and shot.get_width() == 784 and shot.get_height() == 784 and shot.get_format() == Image.FORMAT_RGB8, "the captured frame is 784 x 784 RGB")
	_assert(shot != null and shot.get_pixel(392, 392).g > 0.9, "the captured frame is the center of the picture")
	_assert(cam.get_preview_texture() != null, "the preview texture exists")
	root.remove_child(cam)
	cam.free()
	await _settle(2)
	_assert(_orphans() <= before, "the camera node frees with 0 orphans (before %d, after %d)" % [before, _orphans()])


# =============================================================================
# 3. Scan screen: one press scans with the camera
# =============================================================================
func _test_scan_screen_camera(res: Vector2) -> void:
	var tag := "scan camera %dx%d" % [int(res.x), int(res.y)]
	print("\n[3] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var scan := ScanCls.new()
	scan.review_hold_s = 0.15
	host.add_child(scan)
	await _settle(4)

	var primary := _find_named(scan, "PrimaryScanButton") as DS.DSButton
	var retake := _find_named(scan, "RetakeButton") as DS.DSButton
	var overlay := _find_named(scan, "StageOverlay") as ScanCls.StageOverlay
	_assert(primary != null and primary.kind == DS.DSButton.Kind.PRIMARY, "%s: one primary scan button" % tag)
	_assert(retake != null and overlay != null, "%s: retake button and stage overlay exist" % tag)
	if primary == null or retake == null or overlay == null:
		_free_host(sv, host)
		return

	# Sample creature (no camera in a headless run).
	_assert(scan.get_mode() == ScanCls.Mode.SAMPLE and primary.caption == "HATCH THIS SAMPLE", "%s: without a camera the screen offers a sample (%s)" % [tag, primary.caption])
	_assert_plain_words(tag + " sample", scan)
	var samples: Array = []
	scan.capture_subject_requested.connect(func(pid: String, live: bool): samples.append([pid, live]))
	primary.pressed.emit()
	_assert(samples == [["ceramic_mug", false]], "%s: hatching a sample asks for that sample, not a scan (%s)" % [tag, str(samples)])

	# No camera: a clear message and a way to try again.
	scan.enter_camera_mode()
	await _settle(2)
	_assert(scan.get_mode() == ScanCls.Mode.CAMERA and overlay.notice_title == "No camera found" and overlay.notice_body == CameraCls.MSG_NO_CAMERA, "%s: no camera shows a note on the stage (%s)" % [tag, overlay.notice_title])
	_assert(primary.caption == "LOOK FOR A CAMERA AGAIN" and not primary.disabled, "%s: the primary button retries the camera (%s)" % [tag, primary.caption])
	var nr: Rect2 = overlay.get_notice_rect()
	_assert(nr.size.y >= 64.0 and overlay.get_crop_rect().encloses(nr), "%s: the note fits inside the framing square (%s)" % [tag, str(nr)])
	_assert_plain_words(tag + " no camera", scan)

	# Camera live (fixed test picture): shutter, review, retake, hatch.
	scan.get_camera().set_still_source(_banded_image(1280, 720))
	scan.enter_camera_mode()
	await _settle(2)
	_assert(scan.get_camera().is_live() and overlay.notice_title.is_empty() and primary.caption == "TAKE PHOTO" and primary.hotkey_text == "SPACE", "%s: live camera offers Take photo on Space (%s)" % [tag, primary.caption])
	_assert(overlay.picture_kind == 1 and overlay.picture_texture != null and overlay.picture_mirrored, "%s: the live picture is shown mirrored in the framing square" % tag)
	var crop: Rect2 = scan.get_subject_rect()
	_assert(crop.size.x >= 300.0 and is_equal_approx(crop.size.x, crop.size.y), "%s: the framing guide is a square of at least 300 px (%s)" % [tag, str(crop)])
	_assert_plain_words(tag + " live", scan)

	var shutters: Array[int] = [0]
	var sent: Array = []
	scan.shutter_fired.connect(func(): shutters[0] += 1)
	scan.camera_photo_scan_requested.connect(func(img: Image): sent.append(img))
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	scan._unhandled_key_input(key)
	_assert(scan.get_mode() == ScanCls.Mode.REVIEW and shutters[0] == 1, "%s: Space takes the photo" % tag)
	_assert(retake.visible and primary.caption == "HATCH THIS PHOTO", "%s: the frozen photo offers Retake and Hatch this photo" % tag)
	_assert(scan.get_staged_photo_texture() != null and scan.get_camera().get_state() == CameraCls.State.OFF, "%s: the photo is kept and the camera is released" % tag)
	_assert_plain_words(tag + " review", scan)

	retake.pressed.emit()
	await _settle(1)
	_assert(scan.get_mode() == ScanCls.Mode.CAMERA and scan.get_camera().is_live() and sent.is_empty(), "%s: Retake returns to the live camera and sends nothing" % tag)

	# One press: the photo is sent on its own after the short hold.
	primary.pressed.emit()
	_assert(scan.get_mode() == ScanCls.Mode.REVIEW and sent.is_empty(), "%s: the photo is held for review first" % tag)
	await create_timer(0.4).timeout
	_assert(sent.size() == 1, "%s: one press sends the photo after the hold (%d)" % [tag, sent.size()])
	if sent.size() == 1:
		var img: Image = sent[0]
		_assert(img.get_width() == 784 and img.get_height() == 784, "%s: the sent frame is 784 x 784" % tag)
		_assert(BridgeCls.encode_scan_jpeg(img).size() <= BridgeCls.MAX_UPLOAD_BYTES, "%s: the sent frame fits the upload cap" % tag)
	_assert(scan.is_busy() and primary.disabled and retake.disabled, "%s: actions lock while the scan is in flight" % tag)
	scan.hatch_staged_photo()
	primary.pressed.emit()
	_assert(sent.size() == 1, "%s: a photo is sent once (%d)" % [tag, sent.size()])
	scan.set_busy(false)
	_assert(not primary.disabled, "%s: actions unlock when the scan ends" % tag)

	# Imported photo stays as the fallback.
	var tmp := OS.get_user_data_dir().path_join("scan_experience_test_photo.png")
	_banded_image(64, 48).save_png(tmp)
	var files: Array[String] = []
	scan.photo_file_scan_requested.connect(func(p: String): files.append(p))
	_assert(scan.load_photo_from_path(tmp) and scan.get_mode() == ScanCls.Mode.PHOTO and primary.caption == "HATCH THIS PHOTO", "%s: a chosen photo is staged" % tag)
	primary.pressed.emit()
	_assert(files == [tmp], "%s: hatching a chosen photo sends that file" % tag)
	scan.set_busy(false)
	scan.clear_imported_photo()
	DirAccess.remove_absolute(tmp)

	# Phone build: the system camera replaces the live preview.
	scan.set_native_capture(true)
	scan.show_sample(1)
	samples.clear()
	_assert(primary.caption == "SCAN WITH CAMERA" and retake.visible and retake.caption == "HATCH THIS SAMPLE", "%s: with native capture the primary opens the system camera" % tag)
	primary.pressed.emit()
	retake.pressed.emit()
	_assert(samples == [["copper_spring", true], ["copper_spring", false]], "%s: native capture and sample hatch are told apart (%s)" % [tag, str(samples)])
	scan.set_native_capture(false)

	# Leaving the screen switches the camera off.
	scan.enter_camera_mode()
	scan.visible = false
	await _settle(1)
	_assert(scan.get_camera().get_state() == CameraCls.State.OFF and scan.get_mode() == ScanCls.Mode.SAMPLE, "%s: hiding the screen switches the camera off" % tag)

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])
