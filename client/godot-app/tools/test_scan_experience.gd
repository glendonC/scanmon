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
const EmergeCls = preload("res://ui/emergence_screen.gd")

const RESOLUTIONS: Array[Vector2] = [Vector2(1280.0, 800.0), Vector2(1720.0, 720.0)]
## Words the scan screen must not show to a player.
const BANNED_WORDS: PackedStringArray = ["specimen", "gateway", "calibration"]

var _blueprints: Array = []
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
	_blueprints = preload("res://creatures/pipeline3b_assembler.gd").load_golden_blueprints()
	_test_capture_sizing()
	_test_camera_choice_and_crop()
	await _test_camera_node()
	for res in RESOLUTIONS:
		await _test_scan_screen_camera(res)
	await _test_scan_job_polling()
	for res in RESOLUTIONS:
		await _test_waiting_view(res)
	_test_fact_rows()
	for res in RESOLUTIONS:
		await _test_analysis_sequence(res)
	_test_reveal_sounds()
	for res in RESOLUTIONS:
		await _test_reveal_sequence(res)
	_test_scanned_creature_save()
	_test_hatch_announcement()
	await _test_scan_to_world_and_restart()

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

	# Left as shipped there is no hold: the press itself sends the photo.
	_assert(is_zero_approx(ScanCls.REVIEW_HOLD_S), "%s: the shipped review hold is zero" % tag)
	scan.retake_photo()
	await _settle(1)
	scan.review_hold_s = ScanCls.REVIEW_HOLD_S
	var sent_before: int = sent.size()
	primary.pressed.emit()
	_assert(sent.size() == sent_before + 1, "%s: with no hold the press sends the photo at once (%d)" % [tag, sent.size() - sent_before])
	scan.set_busy(false)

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


# =============================================================================
# 4. Waiting that cannot fail silently: the polled scan job
# =============================================================================
func _json_body(d: Dictionary) -> PackedByteArray:
	return JSON.stringify(d).to_utf8_buffer()


func _job(status: String, stage_ids: Array, extra: Dictionary = {}) -> Dictionary:
	var stages: Array = []
	for i in range(stage_ids.size()):
		stages.append({"id": stage_ids[i], "label": "Stage %s" % stage_ids[i], "at_ms": i * 100})
	var d: Dictionary = {
		"job_id": "job_test_1", "status": status, "stage": stage_ids[stage_ids.size() - 1],
		"stages": stages, "elapsed_ms": stage_ids.size() * 100, "seen": null, "result": null, "error": null,
	}
	d.merge(extra, true)
	return d


func _new_bridge(log: Dictionary) -> Node:
	var bridge: Node = BridgeCls.new()
	bridge.auto_poll = false
	root.add_child(bridge)
	log["progress"] = []
	log["seen"] = []
	log["done"] = []
	log["failed"] = []
	bridge.scan_progress.connect(func(j: Dictionary): (log["progress"] as Array).append(String(j.get("stage", ""))))
	bridge.scan_seen.connect(func(sn: Dictionary): (log["seen"] as Array).append(sn))
	bridge.gateway_scan_completed.connect(func(r: Dictionary): (log["done"] as Array).append(r))
	bridge.gateway_scan_failed.connect(func(m: String): (log["failed"] as Array).append(m))
	return bridge


func _begin_fake_scan(bridge: Node) -> void:
	## Puts the bridge in the state it has right after a photo was sent, without the network.
	bridge.cancel_scan()
	bridge._scan_in_flight = true
	bridge._scan_started_msec = Time.get_ticks_msec()
	bridge._job_poll_url = "http://127.0.0.1:9/v1/scans/jobs/"


func _test_scan_job_polling() -> void:
	print("\n[4] scan job polling")
	var ok: int = HTTPRequest.RESULT_SUCCESS
	var seen: Dictionary = {"object_label": "ceramic mug", "traits": [], "materials": [], "palette": []}
	var result: Dictionary = {"scan_id": "scn_1", "encounter_mode": "NOVEL_HATCH", "first_discovery": true, "blueprint": {"specimen_id": "spc_1", "display_name": "Testmug"}, "seen": seen}

	_assert(BridgeCls.SUBMIT_TIMEOUT_S > 47.0 and BridgeCls.SCAN_DEADLINE_S > 47.0 * 2.0, "the send limit and the whole scan limit are above a 47 s first discovery")
	_assert(BridgeCls.POLL_INTERVAL_S <= 1.0, "the server is asked at least once a second")

	# 4a. Accepted job, stages, the seen facts once, then the creature.
	var log: Dictionary = {}
	var bridge := _new_bridge(log)
	await _settle(2)
	_assert(is_equal_approx(bridge.get_node("GatewayHTTPRequest").timeout, BridgeCls.SUBMIT_TIMEOUT_S), "the send request waits %d s" % int(BridgeCls.SUBMIT_TIMEOUT_S))
	_begin_fake_scan(bridge)
	bridge._on_gateway_request_completed(ok, 202, PackedStringArray(), _json_body(_job("running", ["received"])))
	_assert(bridge.is_scan_in_flight() and bridge._job_id == "job_test_1" and bridge._job_poll_url.ends_with("/v1/scans/jobs/job_test_1"), "a 202 reply starts polling that job (%s)" % bridge._job_poll_url)
	_assert(log["progress"] == ["received"] and (log["done"] as Array).is_empty(), "the first report arrives with the 202 reply")
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("running", ["received", "looking"])))
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("running", ["received", "looking", "seen", "designing_species"], {"seen": seen})))
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("running", ["received", "looking", "seen", "designing_species", "building_body"], {"seen": seen})))
	_assert(log["progress"] == ["received", "looking", "designing_species", "building_body"], "every report is passed on (%s)" % str(log["progress"]))
	_assert((log["seen"] as Array).size() == 1 and String(((log["seen"] as Array)[0] as Dictionary)["object_label"]) == "ceramic mug", "the seen facts are passed on exactly once")
	_assert(bridge.is_scan_in_flight() and (log["done"] as Array).is_empty() and (log["failed"] as Array).is_empty(), "a running job neither completes nor fails")
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("done", ["received", "looking", "seen", "designing_species", "building_body", "saving", "done"], {"seen": seen, "result": result})))
	_assert((log["done"] as Array).size() == 1 and String((((log["done"] as Array)[0] as Dictionary)["blueprint"] as Dictionary)["display_name"]) == "Testmug", "a finished job hands over the creature once")
	_assert(not bridge.is_scan_in_flight() and bridge._job_id.is_empty() and (log["failed"] as Array).is_empty(), "polling stops after the creature arrives")
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("done", ["done"], {"result": result})))
	_assert((log["done"] as Array).size() == 1, "a late reply after the end is ignored")

	# 4b. A server without jobs answers in one reply.
	_begin_fake_scan(bridge)
	bridge._on_gateway_request_completed(ok, 200, PackedStringArray(), _json_body(result))
	_assert((log["done"] as Array).size() == 2 and (log["seen"] as Array).size() == 2 and not bridge.is_scan_in_flight(), "a plain 200 reply completes the scan and still passes the seen facts")

	# 4b2. A reading that grows while the model writes it is passed on each time it changes.
	var early: Dictionary = {"partial": true, "palette": []}
	var named: Dictionary = {"partial": true, "palette": [], "object_label": "ceramic mug"}
	_begin_fake_scan(bridge)
	bridge._on_gateway_request_completed(ok, 202, PackedStringArray(), _json_body(_job("running", ["received"])))
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("running", ["received", "looking"], {"seen": early})))
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("running", ["received", "looking"], {"seen": named})))
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("running", ["received", "looking"], {"seen": named})))
	_assert((log["seen"] as Array).size() == 4 and bool(((log["seen"] as Array)[3] as Dictionary).get("partial", false)), "a growing reading is passed on once per change (%d)" % (log["seen"] as Array).size())
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("done", ["received", "looking", "seen", "done"], {"seen": seen, "result": result})))
	_assert((log["seen"] as Array).size() == 5 and not ((log["seen"] as Array)[4] as Dictionary).has("partial") and (log["done"] as Array).size() == 3, "the finished reading follows, then the creature")
	_assert(BridgeCls.POLL_INTERVAL_S <= 0.25, "the server is asked four times a second so early facts are not held back")

	# 4c. A job that fails on the server says why in plain words.
	_begin_fake_scan(bridge)
	bridge._on_gateway_request_completed(ok, 202, PackedStringArray(), _json_body(_job("running", ["received"])))
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("failed", ["received", "looking"], {"error": {"status_code": 422, "detail": {"error": "scan_rejected_policy", "safety_verdict": "reject_human_minor"}}})))
	_assert((log["failed"] as Array).size() == 1 and String((log["failed"] as Array)[0]).contains("cannot be scanned") and not bridge.is_scan_in_flight(), "a refused photo fails with its reason (%s)" % str(log["failed"]))

	# 4d. Losing the server: a few missed answers are forgiven, then the scan fails out loud.
	_begin_fake_scan(bridge)
	bridge._on_gateway_request_completed(ok, 202, PackedStringArray(), _json_body(_job("running", ["received"])))
	for i in range(BridgeCls.MAX_POLL_FAILURES - 1):
		bridge._on_poll_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	_assert(bridge.is_scan_in_flight() and (log["failed"] as Array).size() == 1, "%d missed answers in a row do not end the scan" % (BridgeCls.MAX_POLL_FAILURES - 1))
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("running", ["received", "looking"])))
	_assert(bridge._poll_failures == 0, "a good answer clears the missed count")
	for i in range(BridgeCls.MAX_POLL_FAILURES):
		bridge._on_poll_completed(ok, 503, PackedStringArray(), PackedByteArray())
	_assert((log["failed"] as Array).size() == 2 and String((log["failed"] as Array)[1]).contains("Lost contact") and not bridge.is_scan_in_flight(), "%d missed answers in a row fail the scan" % BridgeCls.MAX_POLL_FAILURES)

	# 4e. The server forgot the job (restart).
	_begin_fake_scan(bridge)
	bridge._on_gateway_request_completed(ok, 202, PackedStringArray(), _json_body(_job("running", ["received"])))
	bridge._on_poll_completed(ok, 404, PackedStringArray(), _json_body({"detail": "Scan job not found"}))
	_assert((log["failed"] as Array).size() == 3 and String((log["failed"] as Array)[2]).contains("lost track"), "a forgotten job fails the scan")

	# 4f. The whole scan has a time limit.
	_begin_fake_scan(bridge)
	bridge._on_gateway_request_completed(ok, 202, PackedStringArray(), _json_body(_job("running", ["received"])))
	bridge._scan_started_msec = Time.get_ticks_msec() - int((BridgeCls.SCAN_DEADLINE_S - 5.0) * 1000.0)
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("running", ["received", "looking"])))
	_assert(bridge.is_scan_in_flight(), "a scan under the time limit keeps going")
	bridge._scan_started_msec = Time.get_ticks_msec() - int((BridgeCls.SCAN_DEADLINE_S + 1.0) * 1000.0)
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("running", ["received", "looking"])))
	_assert((log["failed"] as Array).size() == 4 and String((log["failed"] as Array)[3]).contains("longer than") and not bridge.is_scan_in_flight(), "a scan over the time limit fails out loud")

	# 4g. Refusals before any job, an unreachable server, and cancel.
	_begin_fake_scan(bridge)
	bridge._on_gateway_request_completed(ok, 429, PackedStringArray(), _json_body({"detail": "Daily novel scan cap reached (12/12)."}))
	_assert((log["failed"] as Array).size() == 5 and String((log["failed"] as Array)[4]).contains("limit of new scans"), "a 429 reply fails with a plain reason")
	_begin_fake_scan(bridge)
	bridge._on_gateway_request_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	_assert((log["failed"] as Array).size() == 6 and String((log["failed"] as Array)[5]).contains("Cannot reach"), "an unreachable server fails with a plain reason")
	_begin_fake_scan(bridge)
	bridge._on_gateway_request_completed(ok, 202, PackedStringArray(), _json_body(_job("running", ["received"])))
	bridge.cancel_scan()
	bridge._on_poll_completed(ok, 200, PackedStringArray(), _json_body(_job("done", ["done"], {"result": result})))
	_assert((log["done"] as Array).size() == 3 and (log["failed"] as Array).size() == 6 and not bridge.is_scan_in_flight(), "after cancel nothing more is reported")

	for code in [0, 401, 413, 422, 429, 500, 502, 503, 418]:
		var msg: String = BridgeCls.describe_scan_failure(code, "x")
		var low: String = msg.to_lower()
		_assert(msg.length() >= 20 and not low.contains("gateway") and not low.contains("http") and not msg.contains(char(0x2014)), "failure %d reads as a plain sentence (%s)" % [code, msg])
	_assert(BridgeCls.describe_scan_failure(503, "Daily spend kill-switch tripped").contains("spending limit"), "a spent budget is named")

	root.remove_child(bridge)
	bridge.free()


# =============================================================================
# 5. The waiting view
# =============================================================================
func _test_waiting_view(res: Vector2) -> void:
	var tag := "waiting %dx%d" % [int(res.x), int(res.y)]
	print("\n[5] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)

	var retries: Array[int] = [0]
	var backs: Array[int] = [0]
	em.retry_scan_pressed.connect(func(): retries[0] += 1)
	em.rescan_pressed.connect(func(): backs[0] += 1)

	var photo := ImageTexture.create_from_image(_banded_image(784, 784))
	em.begin_scan(photo)
	await _settle(2)
	var panel := _find_named(em, "ScanWaitPanel") as Control
	var plate := _find_named(em, "EmergenceInfoPlate") as Control
	var overlay := _find_named(em, "PhotoOverlay") as ScanCls.StageOverlay
	var retry := _find_named(em, "RetryScanButton") as DS.DSButton
	var back := _find_named(em, "BackToScanButton") as DS.DSButton
	_assert(em.get_phase() == EmergeCls.Phase.WAITING and panel != null and panel.is_visible_in_tree(), "%s: sending a photo opens the waiting panel" % tag)
	_assert(plate != null and not plate.is_visible_in_tree(), "%s: the reveal plate is hidden while waiting" % tag)
	_assert(overlay != null and overlay.is_visible_in_tree() and overlay.picture_texture == photo and overlay.picture_kind == 2, "%s: the photo that was sent is on screen" % tag)
	_assert(Rect2(Vector2.ZERO, res).encloses(panel.get_global_rect()) and not panel.get_global_rect().intersects(Rect2(overlay.get_global_position() + overlay.get_crop_rect().position, overlay.get_crop_rect().size)), "%s: the panel is on screen and does not cover the photo" % tag)
	var rows: Array[Dictionary] = em.get_wait_rows()
	_assert(rows.size() == 1 and String(rows[0]["id"]) == "sent" and String(rows[0]["state"]) == "current", "%s: before the server answers the only stage is Photo sent" % tag)
	_assert(retry != null and not retry.is_visible_in_tree() and back != null and back.is_visible_in_tree(), "%s: while waiting only Back to scan is offered" % tag)
	_assert(em.get("_driver") == null, "%s: no creature is shown before the server made one" % tag)

	em.apply_scan_progress(_job("running", ["received", "looking"]))
	rows = em.get_wait_rows()
	_assert(rows.size() == 3 and String(rows[2]["id"]) == "looking" and String(rows[2]["state"]) == "current" and String(rows[1]["state"]) == "done" and String(rows[2]["label"]) == "Stage looking", "%s: the list shows the server's stages in its own words (%s)" % [tag, str(rows)])
	em.apply_scan_progress(_job("running", ["received", "looking", "seen", "matching", "designing_species"]))
	rows = em.get_wait_rows()
	_assert(rows.size() == 6 and String(rows[5]["id"]) == "designing_species" and em.get_wait_note().contains("new species"), "%s: a first discovery says a new species is being designed (%s)" % [tag, em.get_wait_note()])
	var list := _find_named(em, "ScanStageList") as Control
	await _settle(2)
	_assert(list != null and list.size.y >= 6.0 * 28.0 and panel.get_global_rect().encloses(list.get_global_rect()), "%s: six stage rows fit inside the panel" % tag)
	_assert_plain_words(tag, em)

	em.show_scan_failure("Lost contact with the server while it was making your creature.")
	await _settle(2)
	rows = em.get_wait_rows()
	_assert(em.get_phase() == EmergeCls.Phase.FAILED and String(rows[rows.size() - 1]["state"]) == "failed", "%s: a failed scan marks the stage it stopped at" % tag)
	_assert(em.get_wait_note().contains("Lost contact") and retry.is_visible_in_tree() and retry.kind == DS.DSButton.Kind.PRIMARY, "%s: the failure is said and Try again is the primary action" % tag)
	_assert(overlay.picture_texture == photo, "%s: the photo stays on screen after a failure" % tag)
	retry.pressed.emit()
	back.pressed.emit()
	_assert(retries[0] == 1 and backs[0] == 1, "%s: Try again and Back to scan are wired" % tag)
	em.apply_scan_progress(_job("running", ["received"]))
	_assert(em.get_phase() == EmergeCls.Phase.FAILED, "%s: a late report does not undo a failure" % tag)

	em.begin_scan(photo)
	_assert(em.get_phase() == EmergeCls.Phase.WAITING and em.get_wait_rows().size() == 1 and not retry.is_visible_in_tree(), "%s: trying again starts a fresh wait" % tag)

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])


# =============================================================================
# 6. Analysis: the scan pass, then the facts the server read, one at a time
# =============================================================================
func _seen_fixture() -> Dictionary:
	## The shape the server sends in `seen` (services/scanmon-gateway/.../api/scan_jobs.py).
	return {
		"object_label": "glazed terracotta ceramic mug",
		"longest_axis_cm": 11.6,
		"materials": [{"family": "ceramic_mineral", "share": 0.82}, {"family": "glass_crystalline", "share": 0.11}],
		"palette": [{"hex": "#B95C3E", "weight": 0.6}, {"hex": "#E8D8C4", "weight": 0.3}, {"hex": "#3A2A22", "weight": 0.1}],
		"traits": [
			{"id": "rigidity", "value": 0.88, "confidence": 0.8},
			{"id": "elasticity", "value": 0.07, "confidence": 0.7},
			{"id": "inertia_mass", "value": 0.42, "confidence": 0.6},
			{"id": "conductivity", "value": 0.05, "confidence": 0.7},
			{"id": "thermal_responsiveness", "value": 0.71, "confidence": 0.6},
			{"id": "optical_reflectivity", "value": 0.36, "confidence": 0.7},
			{"id": "acoustic_resonance", "value": 0.64, "confidence": 0.5},
		],
		"surface": {"translucency": "opaque", "pattern": "speckled"},
	}


func _test_fact_rows() -> void:
	print("\n[6] fact rows")
	var rows: Array[Dictionary] = EmergeCls.facts_from_seen(_seen_fixture())
	_assert(rows.size() == 11, "a full reading gives 11 facts: object, size, materials, colours, 7 traits (%d)" % rows.size())
	if rows.size() == 11:
		_assert(String(rows[0]["label"]) == "Object" and String(rows[0]["value"]) == "Glazed terracotta ceramic mug", "the first fact is the object, in the server's words (%s)" % str(rows[0]))
		_assert(String(rows[1]["value"]) == "About 12 cm across", "the size is rounded to whole centimetres (%s)" % String(rows[1]["value"]))
		_assert(String(rows[2]["value"]) == "Ceramic 82% · Glass 11%", "materials read as plain words with their share (%s)" % String(rows[2]["value"]))
		_assert(String(rows[3]["kind"]) == "swatches" and (rows[3]["colors"] as Array).size() == 3 and ((rows[3]["colors"] as Array)[0] as Color).is_equal_approx(Color.html("#B95C3E")), "the colours are the server's swatches")
		var labels: PackedStringArray = PackedStringArray()
		for i in range(4, 11):
			labels.append(String(rows[i]["label"]))
			_assert(String(rows[i]["kind"]) == "bar" and float(rows[i]["ratio"]) >= 0.0 and float(rows[i]["ratio"]) <= 1.0, "trait %s is a 0 to 1 bar" % String(rows[i]["label"]))
		_assert(labels == PackedStringArray(["Stiffness", "Bounce", "Weight", "Conducts electricity", "Reacts to heat", "Shine", "Rings when hit"]), "the seven traits have plain names (%s)" % str(labels))
		_assert(String(rows[4]["value"]) == "88", "a trait shows its value out of 100")
	_assert(EmergeCls.facts_from_seen({}).is_empty(), "an empty reading gives no facts, never invented ones")

	for bp in _blueprints:
		var b_rows: Array[Dictionary] = EmergeCls.facts_from_blueprint(bp as Dictionary)
		var card: Dictionary = (bp as Dictionary).get("origin_swatch_card", {})
		var b_labels: PackedStringArray = PackedStringArray()
		for r in b_rows:
			b_labels.append(String(r["label"]))
		var want: String = String(card.get("generic_origin_label", ""))
		_assert(b_rows.size() >= 9 and String(b_rows[0]["value"]).to_lower() == want.to_lower(), "%s: blueprint facts start with its origin label (%s)" % [String((bp as Dictionary).get("display_name", "")), str(b_labels)])
		_assert(b_labels.has("Made of") and b_labels.has("Colours") and b_labels.count("Stiffness") == 1 and b_labels.has("Rings when hit"), "%s: blueprint facts carry materials, colours and the traits" % String((bp as Dictionary).get("display_name", "")))


func _test_analysis_sequence(res: Vector2) -> void:
	var tag := "analysis %dx%d" % [int(res.x), int(res.y)]
	print("\n[6] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)
	var bp: Dictionary = _blueprints[0] if not _blueprints.is_empty() else {}
	var photo := ImageTexture.create_from_image(_banded_image(784, 784))
	var ticks: Array[int] = []
	var reveals: Array[int] = [0]
	em.fact_revealed.connect(func(i: int): ticks.append(i))
	em.reveal_specimen_pressed.connect(func(_b: Dictionary): reveals[0] += 1)

	em.begin_scan(photo)
	await _settle(2)
	var overlay := _find_named(em, "PhotoOverlay") as ScanCls.StageOverlay
	var plate := _find_named(em, "ScanFactsPlate") as Control
	var show_btn := _find_named(em, "ShowCreatureButton") as DS.DSButton
	_assert(em.is_scan_pass_running() and overlay.scan_pass >= 0.0, "%s: a scan pass runs over the photo while the server looks" % tag)
	_assert(plate != null and not plate.is_visible_in_tree() and em.get_facts().is_empty(), "%s: no fact is shown before the server has read the photo" % tag)
	var crop_before: Rect2 = overlay.get_crop_rect()

	em.apply_scan_progress(_job("running", ["received", "looking", "seen"]))
	em.apply_scan_seen(_seen_fixture())
	await _settle(2)
	_assert(not em.is_scan_pass_running() and overlay.scan_pass < 0.0, "%s: the pass ends when the reading arrives" % tag)
	_assert(plate.is_visible_in_tree() and em.get_facts().size() == 11 and em.get_facts_shown() == 0, "%s: the fact plate opens empty" % tag)
	em._layout_tween.custom_step(1.0)
	await _settle(2)
	var photo_rect := Rect2(overlay.get_global_position() + overlay.get_crop_rect().position, overlay.get_crop_rect().size)
	var panel := _find_named(em, "ScanWaitPanel") as Control
	_assert(overlay.get_crop_rect().size.x >= 280.0 and overlay.get_crop_rect().size.x <= crop_before.size.x, "%s: the photo stays at least 280 px (%s)" % [tag, str(overlay.get_crop_rect().size)])
	_assert(not plate.get_global_rect().intersects(photo_rect) and not plate.get_global_rect().intersects(panel.get_global_rect()) and Rect2(Vector2.ZERO, res).encloses(plate.get_global_rect()), "%s: the fact plate covers neither the photo nor the stage panel (%s)" % [tag, str(plate.get_global_rect())])
	em._on_fact_tick()
	em._on_fact_tick()
	em._on_fact_tick()
	_assert(em.get_facts_shown() == 3 and ticks == [0, 1, 2], "%s: facts appear one at a time (%s)" % [tag, str(ticks)])
	var list := _find_named(em, "ScanFactList") as EmergeCls.FactList
	_assert(list != null and list.shown == 3 and list.rows.size() == 11, "%s: the list draws only the facts revealed so far" % tag)
	em.apply_scan_seen({"object_label": "glazed terracotta mug", "partial": true})
	_assert(String(em.get_facts()[0]["value"]) == "Glazed terracotta mug" and em.get_facts_shown() == 3 and em.get_facts().size() == 11 and list.shown == 3, "%s: a later reading updates a row in place and restarts nothing" % tag)
	_assert(not show_btn.is_visible_in_tree() and em.get_phase() == EmergeCls.Phase.WAITING, "%s: no way to a creature before the server made one" % tag)

	# The creature arrives while facts are still appearing: the rest still appear, then the reveal.
	em.present_scan_result(bp, {"is_first_discovery": true})
	await _settle(2)
	_assert(em.get_phase() == EmergeCls.Phase.WAITING and em.has_pending_reveal() and show_btn.is_visible_in_tree(), "%s: an arrived creature waits for the facts and offers Show my creature" % tag)
	_assert(em.get("_driver") == null, "%s: the creature is not shown during the facts" % tag)
	for i in range(8):
		em._on_fact_tick()
	_assert(em.get_facts_shown() == 11 and ticks.size() == 11, "%s: every fact is revealed (%d)" % [tag, ticks.size()])
	var hold := em.get_node("AnalysisHoldTimer") as Timer
	_assert(hold != null and not hold.is_stopped() and em.get_phase() == EmergeCls.Phase.WAITING, "%s: after the last fact a short hold runs" % tag)
	await _settle(2)
	_audit_fits(tag, em, res)
	_assert_plain_words(tag, em)
	hold.stop()
	hold.timeout.emit()
	# The photo and its plate flow into the reveal over its first HANDOFF_S, then they are gone.
	em._process(EmergeCls.HANDOFF_S + 0.01)
	_assert(em.get_phase() == EmergeCls.Phase.REVEAL and not em.has_pending_reveal() and not plate.is_visible_in_tree(), "%s: the reveal starts by itself after the hold" % tag)
	_assert(em.get("_driver") != null and is_zero_approx(overlay.offset_right), "%s: the creature is on the stage and the photo layout is reset" % tag)

	# A creature met before: no fresh reading, facts come from the blueprint; skipping works.
	em.begin_scan(photo)
	em.apply_scan_progress(_job("done", ["received", "recognised", "done"]))
	em.present_scan_result(bp, {})
	var b_facts: Array[Dictionary] = em.get_facts()
	var card: Dictionary = bp.get("origin_swatch_card", {})
	_assert(b_facts.size() >= 9 and String(b_facts[0]["value"]).to_lower() == String(card.get("generic_origin_label", "")).to_lower(), "%s: without a reading the facts come from the blueprint" % tag)
	_assert(not em.is_scan_pass_running(), "%s: the pass ends when the creature arrives" % tag)
	show_btn.pressed.emit()
	_assert(em.get_phase() == EmergeCls.Phase.REVEAL, "%s: Show my creature skips the remaining facts" % tag)

	# A failure during the facts stops them and forgets nothing it should keep.
	em.begin_scan(photo)
	em.apply_scan_seen(_seen_fixture())
	em._on_fact_tick()
	em.show_scan_failure("The server hit an error while making this creature. Try again.")
	_assert(em.get_phase() == EmergeCls.Phase.FAILED and (em.get_node("FactTimer") as Timer).is_stopped() and em.get_facts_shown() == 1, "%s: a failure stops the facts where they were" % tag)
	_assert(reveals[0] == 0, "%s: nothing in the analysis enters the world by itself" % tag)

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])


func _audit_fits(tag: String, scope: Node, res: Vector2) -> void:
	## Every visible control stays inside the window and no two sibling panels overlap.
	var vp := Rect2(Vector2.ZERO, res)
	var oob: Array[String] = []
	var overlaps: Array[String] = []
	var stack: Array = [scope]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var panels: Array = []
		for c in n.get_children():
			if c is Window or c is SubViewport:
				continue
			stack.append(c)
			if c is PanelContainer and (c as Control).is_visible_in_tree():
				panels.append(c)
		for i in range(panels.size()):
			for j in range(i + 1, panels.size()):
				if (panels[i] as Control).get_global_rect().intersects((panels[j] as Control).get_global_rect()):
					overlaps.append("%s x %s" % [panels[i].name, panels[j].name])
		if n is Control and (n as Control).is_visible_in_tree() and (n as Control).size.x > 0.5:
			if not vp.grow(0.5).encloses((n as Control).get_global_rect()):
				oob.append("%s %s" % [n.name, str((n as Control).get_global_rect())])
	_assert(oob.is_empty(), "%s: nothing extends past the window (%s)" % [tag, ", ".join(oob)])
	_assert(overlaps.is_empty(), "%s: no two sibling panels overlap (%s)" % [tag, ", ".join(overlaps)])


# =============================================================================
# 7. The reveal: beats in order, each state, the new species moment, skipping
# =============================================================================
const AudioCls = preload("res://audio/scanmon_audio_engine.gd")
const StoreCls = preload("res://sim_core/progression_store.gd")


func _test_reveal_sounds() -> void:
	print("\n[7] reveal sounds")
	var eng := AudioCls.new()
	root.add_child(eng)
	var tiers: PackedStringArray = ["common", "uncommon", "rare", "epic", "mythic"]
	var last_len: float = 0.0
	for tier in tiers:
		var cue: Dictionary = AudioCls.reveal_cue_for_beat("rarity", {"tier": tier})
		var wav: AudioStreamWAV = eng._get_or_build_stream(String(cue.get("key", "")))
		_assert(String(cue.get("key", "")) == "reveal_rarity_%s" % tier and wav != null and wav.get_length() > last_len, "the %s rarity cue exists and is longer than the tier below (%.2f s)" % [tier, wav.get_length() if wav != null else 0.0])
		last_len = wav.get_length() if wav != null else last_len
	for beat in ["silhouette", "entrance", "name", "discovery", "stat", "move", "done"]:
		var cue: Dictionary = AudioCls.reveal_cue_for_beat(beat, {"index": 2})
		var wav: AudioStreamWAV = eng._get_or_build_stream(String(cue.get("key", "")))
		var peak: int = 0
		if wav != null:
			for i in range(0, wav.data.size() - 1, 2):
				peak = maxi(peak, absi(wav.data.decode_s16(i)))
		_assert(wav != null and wav.stereo and peak > 6000 and peak < 32767, "the %s beat has a cue that is audible and does not clip (%s, peak %d)" % [beat, String(cue.get("key", "")), peak])
	_assert(AudioCls.reveal_cue_for_beat("voice").is_empty() and AudioCls.reveal_cue_for_beat("stats").is_empty(), "the voice beat plays the creature's own voice, not a cue")
	_assert(float(AudioCls.reveal_cue_for_beat("stat", {"index": 4})["pitch"]) > float(AudioCls.reveal_cue_for_beat("stat", {"index": 0})["pitch"]), "each stat is dealt a step higher than the one before")
	_assert(float(AudioCls.reveal_cue_for_beat("move", {"index": 0})["pitch"]) < 1.0, "moves are dealt lower than stats")
	_assert(AudioCls.reveal_rarity_key("nonsense") == "reveal_rarity_common", "an unknown tier falls back to the common cue")
	eng.play_reveal_sfx("reveal_deal", 1.1)
	_assert(String(eng.get("_last_played_key")) == "reveal_deal", "play_reveal_sfx plays a reveal cue")
	eng.play_reveal_sfx("hit_heavy")
	_assert(String(eng.get("_last_played_key")) == "reveal_deal", "play_reveal_sfx ignores anything that is not a reveal cue")
	var left: int = 99
	var calls: int = 0
	while left > 0 and calls < 20:
		left = eng.prewarm_reveal_bank(1)
		calls += 1
	_assert(left == 0 and calls <= AudioCls.REVEAL_SFX_KEYS.size(), "the reveal cues can be built ahead of time, one per call (%d calls)" % calls)
	root.remove_child(eng)
	eng.free()


func _with_tier(bp: Dictionary, tier: String) -> Dictionary:
	var out: Dictionary = bp.duplicate(true)
	var tax: Dictionary = out.get("taxonomy", {})
	tax["rarity_tier"] = tier
	out["taxonomy"] = tax
	return out


func _hold_at(em: Control, bp: Dictionary, beat: int, extra_s: float, meta: Dictionary = {}) -> void:
	## Holds the reveal at `extra_s` seconds into a beat.
	em.set_preview_state(bp, 0.0, 1.65, meta)
	var total: float = em.get_reveal_duration()
	em.set_preview_state(bp, (em.get_beat_start(beat) + extra_s) / total, 1.65, meta)


func _overlays_on(em: Control) -> int:
	var n: int = 0
	var stack: Array = [em.get("_driver")]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node == null:
			continue
		if node is MeshInstance3D and (node as MeshInstance3D).material_overlay == em.get_shader_material():
			n += 1
		for c in node.get_children():
			stack.append(c)
	return n


func _test_reveal_sequence(res: Vector2) -> void:
	var tag := "reveal %dx%d" % [int(res.x), int(res.y)]
	print("\n[7] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)
	var bp: Dictionary = _with_tier(_blueprints[0], "rare")
	var B := EmergeCls.Beat
	var rare: Color = Color.html(String(StoreCls.get_rarity_meta("rare")["color"]))
	var beats: Array[String] = []
	var infos: Array[Dictionary] = []
	var entered: Array[int] = [0]
	em.reveal_beat.connect(func(id: String, info: Dictionary):
		beats.append(id)
		infos.append(info)
	)
	em.reveal_specimen_pressed.connect(func(_b: Dictionary): entered[0] += 1)
	var plate := _find_named(em, "EmergenceInfoPlate") as Control
	var card := _find_named(em, "RevealCard") as Control
	var skip := _find_named(em, "SkipRevealButton") as DS.DSButton
	var meet := _find_named(em, "MeetCompanionButton") as DS.DSButton
	var name_lbl := _find_named(em, "CreatureName") as Label
	var chip := _find_named(em, "RarityChip") as DS.DSStatChip
	var disc := _find_named(em, "DiscoveryBox") as Control
	var shell: ShaderMaterial = em.get_shader_material()
	var who: String = String(bp.get("display_name", ""))

	# Rows that will be dealt.
	var stat_rows: Array[Dictionary] = EmergeCls.stat_rows_for(bp)
	var move_rows: Array[Dictionary] = EmergeCls.move_rows_for(bp)
	var stat_labels: PackedStringArray = PackedStringArray()
	for r in stat_rows:
		stat_labels.append(String(r["label"]))
	_assert(stat_labels == PackedStringArray(["Health", "Guard", "Speed", "Recovery", "Energy"]) and String(stat_rows[0]["value"]) == str(int(bp["combat_budget"]["stats"]["coherence_max"])), "%s: five stats with plain names and the blueprint's numbers (%s)" % [tag, str(stat_labels)])
	_assert(move_rows.size() == 4 and String(move_rows[0]["value"]) == String(bp["abilities"][0]["display_name"]) and String(move_rows[3]["label"]) == "Signature" and not (move_rows[1]["colors"] as Array).is_empty(), "%s: four moves by name, with their slot and energy squares" % tag)

	# Beat 1, the silhouette: a shape only. No name, no rarity, no stats.
	_hold_at(em, bp, B.SILHOUETTE, 0.8)
	await _settle(2)
	_assert(em.get_phase() == EmergeCls.Phase.REVEAL and em.get_reveal_beat() == B.SILHOUETTE, "%s: the reveal opens on the silhouette" % tag)
	_assert(em.is_shell_on() and shell != null and _overlays_on(em) >= 1 and is_zero_approx(float(shell.get_shader_parameter("u_reveal"))), "%s: every part of the creature wears the shell (%d parts)" % [tag, _overlays_on(em)])
	_assert(not plate.is_visible_in_tree() and not card.is_visible_in_tree() and not _visible_texts(em).has(who), "%s: the silhouette shows neither name, rarity nor stats" % tag)
	_assert(skip.is_visible_in_tree() and not em.is_meet_enabled(), "%s: the reveal can be skipped, and the world is not open yet" % tag)
	_audit_fits(tag + " silhouette", em, res)
	_assert_plain_words(tag + " silhouette", em)

	# Beat 2, the rarity: colour on the creature's edge and on the stage light, and the tier named.
	_hold_at(em, bp, B.RARITY, 0.6)
	await _settle(2)
	var rim: Variant = shell.get_shader_parameter("u_rim_color")
	_assert(em.get_reveal_beat() == B.RARITY and rim is Color and (rim as Color).is_equal_approx(rare), "%s: the shell's edge takes the rarity colour (%s)" % [tag, str(rim)])
	_assert((em.get("_stage_rim") as DirectionalLight3D).light_color.is_equal_approx(rare), "%s: the stage light takes the rarity colour" % tag)
	_assert(plate.is_visible_in_tree() and chip.is_visible_in_tree() and chip.value == "RARE" and chip.swatch.is_equal_approx(rare), "%s: the tier is named beside an 8 px swatch (%s)" % [tag, chip.value])
	_assert(not name_lbl.is_visible_in_tree() and em.is_shell_on() and is_zero_approx(float(shell.get_shader_parameter("u_reveal"))), "%s: the rarity is shown before the creature and before its name" % tag)
	_audit_fits(tag + " rarity", em, res)

	# Beat 3, the entrance: the line is part of the way up.
	_hold_at(em, bp, B.ENTRANCE, 0.5)
	var k: float = float(shell.get_shader_parameter("u_reveal"))
	_assert(em.get_reveal_beat() == B.ENTRANCE and k > 0.2 and k < 0.8 and em.is_shell_on(), "%s: the line is part of the way up the creature (%.2f)" % [tag, k])
	_hold_at(em, bp, B.VOICE, 0.1)
	_assert(is_equal_approx(float(shell.get_shader_parameter("u_reveal")), 1.0) and not name_lbl.is_visible_in_tree(), "%s: the creature is whole before its name lands" % tag)

	# Beat 5, the name.
	_hold_at(em, bp, B.NAME, 0.4)
	await _settle(2)
	_assert(name_lbl.is_visible_in_tree() and name_lbl.text == who and name_lbl.get_theme_font_size("font_size") >= 40, "%s: the name lands in display type (%d px)" % [tag, name_lbl.get_theme_font_size("font_size")])
	_assert(not disc.is_visible_in_tree() and not card.is_visible_in_tree(), "%s: a known species gets no new species line" % tag)
	var subject: Rect2 = em.get_subject_rect()
	_assert(subject.size.x >= 300.0 and not plate.get_global_rect().intersects(subject) and not skip.get_global_rect().intersects(subject), "%s: the creature keeps a square of at least 300 px that nothing covers (%s)" % [tag, str(subject)])
	_audit_fits(tag + " name", em, res)
	_assert_plain_words(tag + " name", em)

	# Beats 7 and 8: stats, then moves, dealt one at a time.
	_hold_at(em, bp, B.STATS, em.get_deal_time(B.STATS, 0) - 0.05)
	_assert(card.is_visible_in_tree() and em.get_stats_shown() == 0, "%s: the card arrives empty" % tag)
	for i in range(5):
		_hold_at(em, bp, B.STATS, em.get_deal_time(B.STATS, i) + 0.02)
		_assert(em.get_stats_shown() == i + 1 and em.get_moves_shown() == 0, "%s: stat %d is dealt on its own (%d shown)" % [tag, i + 1, em.get_stats_shown()])
	for i in range(4):
		_hold_at(em, bp, B.MOVES, em.get_deal_time(B.MOVES, i) + 0.02)
		_assert(em.get_stats_shown() == 5 and em.get_moves_shown() == i + 1, "%s: move %d is dealt on its own (%d shown)" % [tag, i + 1, em.get_moves_shown()])
	await _settle(2)
	_assert(not em.is_shell_on() and _overlays_on(em) == 0, "%s: the shell is off once the creature is revealed" % tag)
	_assert(not em.is_meet_enabled(), "%s: the world stays closed while moves are still being dealt" % tag)
	subject = em.get_subject_rect()
	_assert(subject.size.x >= 300.0 and not card.get_global_rect().intersects(subject) and not plate.get_global_rect().intersects(subject) and not plate.get_global_rect().intersects(card.get_global_rect()), "%s: beside the card the creature still has its square (%s)" % [tag, str(subject)])
	_audit_fits(tag + " card", em, res)
	_assert_plain_words(tag + " card", em)

	# The end: the world opens, nothing enters it without the player.
	em.set_preview_state(bp, 1.0)
	await _settle(2)
	_assert(em.get_reveal_beat() == B.DONE and em.is_meet_enabled() and not skip.is_visible_in_tree() and String(meet.caption).to_lower() == "enter the world", "%s: at the end the way into the world is open" % tag)
	_assert(is_equal_approx((em.get("_turntable_pivot") as Node3D).rotation.y, EmergeCls.REST_YAW), "%s: the creature ends facing the player" % tag)
	_audit_fits(tag + " done", em, res)

	# The whole sequence, played: beats arrive in order, once each, and it waits at the end.
	beats.clear()
	em.start_emergence(bp, true)
	var guard: int = 0
	while em.is_processing() and guard < 2000:
		em._process(0.05)
		guard += 1
	var want: Array[String] = ["silhouette", "rarity", "entrance", "voice", "name", "stats", "stat", "stat", "stat", "stat", "stat", "moves", "move", "move", "move", "move", "done"]
	_assert(beats == want, "%s: a known species plays its beats in order (%s)" % [tag, ", ".join(beats)])
	_assert(is_equal_approx(em.get_reveal_duration(), 7.0) and em.get_pace() == EmergeCls.Pace.STANDARD and entered[0] == 0 and em.is_meet_enabled(), "%s: a rare creature's reveal takes 7 s and then waits for the player (%.2f)" % [tag, em.get_reveal_duration()])
	# Pace follows rarity: a common creature is solid on screen in about two seconds.
	em.set_preview_state(_with_tier(bp, "common"), 0.0)
	_assert(em.get_pace() == EmergeCls.Pace.FAST and is_equal_approx(em.get_reveal_duration(), 5.5) and is_equal_approx(em.get_creature_visible_at(), 2.1), "%s: a common creature is revealed in 5.5 s and stands solid at 2.1 s (%.2f, %.2f)" % [tag, em.get_reveal_duration(), em.get_creature_visible_at()])
	em.set_preview_state(_with_tier(bp, "uncommon"), 0.0)
	_assert(em.get_pace() == EmergeCls.Pace.FAST, "%s: an uncommon creature is quick too" % tag)
	em.set_preview_state(_with_tier(bp, "epic"), 0.0)
	_assert(em.get_pace() == EmergeCls.Pace.GRAND and is_equal_approx(em.get_reveal_duration(), 9.5), "%s: an epic creature gets the long entrance (%.2f)" % [tag, em.get_reveal_duration()])
	em.set_preview_state(_with_tier(bp, "common"), 0.0, 1.65, {"is_first_discovery": true})
	_assert(em.get_pace() == EmergeCls.Pace.GRAND and is_equal_approx(em.get_reveal_duration(), 12.1), "%s: a new species gets the long entrance whatever its rarity (%.2f)" % [tag, em.get_reveal_duration()])
	em.start_emergence(bp, true)
	guard = 0
	while em.is_processing() and guard < 2000:
		em._process(0.05)
		guard += 1
	_assert(String(infos[1].get("tier", "")) == "rare" and bool(infos[infos.size() - 1].get("voiced", false)) and not bool(infos[infos.size() - 1].get("skipped", true)), "%s: beats carry the tier, and the end says the creature was voiced" % tag)
	meet.pressed.emit()
	meet.pressed.emit()
	_assert(entered[0] == 1, "%s: Enter the world takes the creature in once (%d)" % [tag, entered[0]])

	# A new species: its own beat, with the pioneer's name, between the name and the stats.
	beats.clear()
	entered[0] = 0
	var mythic: Dictionary = _with_tier(_blueprints[1] if _blueprints.size() > 1 else bp, "mythic")
	em.start_emergence(mythic, true, {"is_first_discovery": true, "first_discoverer_name": "Ada"})
	guard = 0
	while em.is_processing() and guard < 2000:
		em._process(0.05)
		guard += 1
	_assert(beats.find("discovery") == beats.find("name") + 1 and beats.find("discovery") < beats.find("stats") and beats.count("discovery") == 1, "%s: a new species gets its own beat after the name (%s)" % [tag, ", ".join(beats)])
	_assert(is_equal_approx(em.get_reveal_duration(), 12.1) and em.is_first_discovery_reveal(), "%s: the new species reveal is 2.6 s longer" % tag)
	_hold_at(em, mythic, B.DISCOVERY, 0.35, {"is_first_discovery": true, "first_discoverer_name": "Ada"})
	await _settle(2)
	var sweep: float = float(shell.get_shader_parameter("u_sweep"))
	_assert(em.get_reveal_beat() == B.DISCOVERY and disc.is_visible_in_tree() and _visible_texts(em).has("First found by Ada") and _visible_texts(em).has("NEW SPECIES"), "%s: the new species line names its pioneer" % tag)
	_assert(sweep > 0.0 and sweep <= 1.0 and em.is_shell_on() and chip.value == "MYTHIC", "%s: a registering line passes over the creature (%.2f)" % [tag, sweep])
	subject = em.get_subject_rect()
	_assert(subject.size.x >= 300.0 and not plate.get_global_rect().intersects(subject), "%s: the taller plate still leaves the creature its square (%s)" % [tag, str(subject)])
	_audit_fits(tag + " discovery", em, res)
	_assert_plain_words(tag + " discovery", em)

	# Skipping: one press ends the reveal, the next enters the world, a third does nothing.
	beats.clear()
	infos.clear()
	entered[0] = 0
	em.start_emergence(bp, true)
	for i in range(10):
		em._process(0.05)
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	em._unhandled_key_input(space)
	var skipped_want: Array[String] = ["silhouette", "done"]
	_assert(beats == skipped_want and bool(infos[1].get("skipped", false)) and not bool(infos[1].get("voiced", true)), "%s: Space skips to the end, which says the creature has not been heard (%s)" % [tag, ", ".join(beats)])
	_assert(em.get_reveal_beat() == B.DONE and em.is_meet_enabled() and not em.is_processing() and em.get_stats_shown() == 5 and em.get_moves_shown() == 4 and not em.is_shell_on() and name_lbl.is_visible_in_tree(), "%s: after a skip everything is shown" % tag)
	_assert(entered[0] == 0, "%s: skipping does not enter the world" % tag)
	em._unhandled_key_input(space)
	em._unhandled_key_input(space)
	_assert(entered[0] == 1, "%s: the next Space enters the world, once (%d)" % [tag, entered[0]])
	skip.pressed.emit()
	_assert(beats.size() == 2, "%s: skipping twice does nothing more" % tag)

	# A new scan clears the stage.
	em.begin_scan(ImageTexture.create_from_image(_banded_image(64, 64)))
	await _settle(2)
	_assert(em.get("_driver") == null and not plate.is_visible_in_tree() and not card.is_visible_in_tree() and not skip.is_visible_in_tree(), "%s: a new scan clears the last creature and its card" % tag)

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() <= before, "%s: frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])


# =============================================================================
# 8. After the reveal: the save, the room, the world, a restart
# =============================================================================
const MainCls = preload("res://scenes/main_controller.gd")
const RoomClientCls = preload("res://net/room_sync_client.gd")
const RoomCoordCls = preload("res://scenes/room_multiplayer_coordinator.gd")


class SpyRoomClient extends RoomClientCls:
	## A room client that is always "connected" and keeps what it would have sent.
	var sent: Array[Dictionary] = []

	func is_connected_to_room() -> bool:
		return true

	func _send_json(payload: Dictionary) -> bool:
		sent.append(payload.duplicate(true))
		return true


func _temp_save_path(tag: String) -> String:
	return "user://test_scan_experience_%s_%d.json" % [tag, Time.get_ticks_usec()]


func _remove_save(path: String) -> void:
	for p in [path, "%s_creatures.json" % path.get_basename(), "%s_creatures.json.tmp" % path.get_basename()]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func _scanned_copy(src: Dictionary, specimen_id: String) -> Dictionary:
	var bp: Dictionary = src.duplicate(true)
	bp["specimen_id"] = specimen_id
	return bp


func _test_scanned_creature_save() -> void:
	print("\n[8] scanned creature save")
	var path := _temp_save_path("store")
	var store := StoreCls.new(path)
	var file: String = store.get_scanned_creatures_path()
	_assert(file == "%s_creatures.json" % path.get_basename() and not FileAccess.file_exists(file), "scanned creatures have their own file beside the save (%s)" % file.get_file())
	var first: Dictionary = _scanned_copy(_blueprints[0], "spc_scan_test_0001")
	_assert(store.add_scanned_creature(first) and FileAccess.file_exists(file) and not FileAccess.file_exists(file + ".tmp"), "a scanned creature is written at once, with no half written file left")

	var again := StoreCls.new(path)
	var back: Array[Dictionary] = again.get_scanned_creatures()
	_assert(back.size() == 1 and String(back[0].get("specimen_id", "")) == "spc_scan_test_0001" and String(back[0].get("display_name", "")) == String(first["display_name"]), "a new session reads the creature back")
	if back.size() == 1:
		var kept: Dictionary = back[0]
		_assert((kept.get("abilities", []) as Array).size() == 4 and int(kept["combat_budget"]["stats"]["coherence_max"]) == int(first["combat_budget"]["stats"]["coherence_max"]) and String(kept["taxonomy"]["rarity_tier"]) == String(first["taxonomy"]["rarity_tier"]), "its moves, stats and rarity survive the round trip")
		var built: Node3D = preload("res://creatures/pipeline3b_assembler.gd").assemble_creature(kept)
		_assert(EmergeCls.stat_rows_for(kept).size() == 5 and EmergeCls.move_rows_for(kept).size() == 4 and built != null, "a creature read back can still be shown and built")
		if built != null:
			built.free()

	var second: Dictionary = _scanned_copy(_blueprints[1], "spc_scan_test_0002")
	again.add_scanned_creature(second)
	again.add_scanned_creature(first)
	var order: PackedStringArray = PackedStringArray()
	for bp in StoreCls.new(path).get_scanned_creatures():
		order.append(String(bp["specimen_id"]))
	_assert(order == PackedStringArray(["spc_scan_test_0002", "spc_scan_test_0001"]), "scanning a creature again keeps one record of it and makes it the newest (%s)" % str(order))
	_assert(not again.add_scanned_creature({}) and not again.add_scanned_creature({"specimen_id": "x"}) and again.get_scanned_creatures().size() == 2, "something that is not a whole blueprint is not kept")
	var grown: Dictionary = second.duplicate(true)
	((grown["morphology"] as Dictionary)["modular_parts"] as Dictionary)["back_shell"] = "shell:test_torso"
	var after_update: Array[Dictionary] = []
	if again.update_scanned_creature(grown):
		after_update = StoreCls.new(path).get_scanned_creatures()
	_assert(after_update.size() == 2 and String(after_update[0]["specimen_id"]) == "spc_scan_test_0002" and String(after_update[0]["morphology"]["modular_parts"]["back_shell"]) == "shell:test_torso", "a creature whose body was finished later is kept as it now is, in the same place")
	_assert(not again.update_scanned_creature(_scanned_copy(_blueprints[2], "spc_never_kept")) and again.get_scanned_creatures().size() == 2, "updating a creature that was never kept adds nothing")

	var many := StoreCls.new(_temp_save_path("cap"))
	for i in range(StoreCls.MAX_SCANNED_CREATURES + 3):
		many.add_scanned_creature(_scanned_copy(_blueprints[0], "spc_cap_%03d" % i), false)
	var capped: Array[Dictionary] = many.get_scanned_creatures()
	_assert(capped.size() == StoreCls.MAX_SCANNED_CREATURES and String(capped[0]["specimen_id"]) == "spc_cap_003", "past %d creatures the oldest go first" % StoreCls.MAX_SCANNED_CREATURES)

	var f := FileAccess.open(file, FileAccess.WRITE)
	f.store_string("{ not json")
	f.close()
	var damaged := StoreCls.new(path)
	_assert(damaged.get_scanned_creatures().is_empty(), "a damaged file gives an empty list, not a crash")
	damaged.add_scanned_creature(first)
	damaged.reset_to_defaults(true)
	_assert(StoreCls.new(path).get_scanned_creatures().is_empty(), "wiping the save wipes the scanned creatures too")
	_remove_save(path)
	_remove_save(many.save_path)


func _test_hatch_announcement() -> void:
	print("\n[8] hatch announcement")
	var bp: Dictionary = _with_tier(_scanned_copy(_blueprints[0], "spc_scan_test_0003"), "rare")
	var spy := SpyRoomClient.new()
	root.add_child(spy)
	spy.send_blueprint_update(bp, true)
	spy.send_blueprint_update(bp)
	_assert(spy.sent.size() == 2 and String(spy.sent[0].get("type", "")) == "blueprint_update" and spy.sent[0].get("hatched", false) == true and String(spy.sent[0]["blueprint"]["specimen_id"]) == "spc_scan_test_0003", "a hatch is sent to the room marked as a hatch")
	_assert(spy.sent.size() == 2 and not spy.sent[1].has("hatched"), "a plain switch is not marked as a hatch")

	var heard: Array[Dictionary] = []
	spy.peer_hatched.connect(func(_pid: String, info: Dictionary): heard.append(info))
	spy._on_peer_blueprint_changed({"player_id": "ply_ada", "player_name": "Ada", "species_name": String(bp["display_name"]), "blueprint": bp, "hatched": true})
	spy._on_peer_blueprint_changed({"player_id": "ply_ada", "player_name": "Ada", "species_name": String(bp["display_name"]), "blueprint": bp, "hatched": false})
	spy._on_peer_blueprint_changed({"player_id": "ply_ada", "player_name": "Ada", "species_name": String(bp["display_name"]), "blueprint": bp})
	_assert(heard.size() == 1 and String(heard[0].get("player_name", "")) == "Ada", "the room hears one hatch, and none for a switch (%d)" % heard.size())
	if heard.size() == 1:
		var line: String = RoomCoordCls.hatch_announcement(heard[0])
		_assert(line == "ADA HATCHED A RARE %s" % String(bp["display_name"]).to_upper(), "the room is told who hatched what, and how rare (%s)" % line)
	# What the game keeps on a creature for itself must not reach the room: the server refuses
	# the whole update over one field it does not know.
	var live: Dictionary = bp.duplicate(true)
	live["encounter_mode"] = "FIRST_DISCOVERY_GENESIS"
	live["first_discoverer_player_id"] = "player_local_dev"
	live["is_first_discovery"] = true
	live["enrichment"] = null
	(live["taxonomy"] as Dictionary)["is_first_discovery"] = false
	spy.sent.clear()
	spy.send_blueprint_update(live, true)
	var sent_bp: Dictionary = spy.sent[0]["blueprint"] if spy.sent.size() == 1 else {}
	var extra: PackedStringArray = PackedStringArray()
	for key in sent_bp.keys():
		if not RoomClientCls.ROOM_BLUEPRINT_KEYS.has(String(key)):
			extra.append(String(key))
	_assert(not sent_bp.is_empty() and extra.is_empty() and not sent_bp.has("enrichment"), "the room is sent only the fields it accepts (%s)" % ", ".join(extra))
	_assert(bool((sent_bp.get("taxonomy", {}) as Dictionary).get("is_first_discovery", false)) and String(sent_bp.get("specimen_id", "")) == "spc_scan_test_0003" and (sent_bp.get("abilities", []) as Array).size() == 4, "a founded species keeps its mark where the server reads it, and the creature is whole")
	_assert(live.has("encounter_mode") and not bool((live["taxonomy"] as Dictionary)["is_first_discovery"]), "the game's own copy is left as it was")
	heard.clear()
	spy._on_peer_blueprint_changed({"player_id": "ply_ada", "player_name": "Ada", "species_name": String(bp["display_name"]), "blueprint": sent_bp, "hatched": true})
	_assert(heard.size() == 1 and bool(heard[0].get("new_species", false)), "the room hears that it is a new species")

	# The server writes fields it did not set as null: they are dropped where a creature comes in.
	var cleaned: Dictionary = RoomClientCls.without_nulls({"a": null, "b": {"c": null, "d": 1, "e": [{"f": null, "g": "x"}, 2]}, "h": ""})
	_assert(JSON.stringify(cleaned) == JSON.stringify({"b": {"d": 1, "e": [{"g": "x"}, 2]}, "h": ""}), "null fields are dropped at every depth, and nothing else is (%s)" % JSON.stringify(cleaned))
	heard.clear()
	var with_nulls: Dictionary = bp.duplicate(true)
	(with_nulls["morphology"] as Dictionary)["limb_kit"] = null
	spy._on_peer_blueprint_changed({"player_id": "ply_ada", "player_name": "Ada", "species_name": "X", "blueprint": with_nulls, "hatched": true})
	_assert(heard.size() == 1 and not ((heard[0]["blueprint"] as Dictionary)["morphology"] as Dictionary).has("limb_kit"), "another player's creature arrives without the nulls")

	_assert(EmergeCls.origin_phrase({"origin_swatch_card": {"generic_origin_label": "glazed ceramic coffee mug with loop handle"}}) == "a glazed ceramic coffee mug", "the reveal names the object the creature came from (%s)" % EmergeCls.origin_phrase({"origin_swatch_card": {"generic_origin_label": "glazed ceramic coffee mug with loop handle"}}))
	_assert(EmergeCls.origin_phrase({"origin_swatch_card": {"generic_origin_label": "Orange plastic umbrella"}}) == "an orange plastic umbrella" and EmergeCls.origin_phrase({"origin_swatch_card": {"generic_origin_label": "the very large old dented brushed steel water bottle"}}) == "a dented brushed steel water bottle", "with the right article, and a long name keeps its last words")
	_assert(not EmergeCls.origin_phrase(bp).is_empty() and not EmergeCls.origin_phrase({}).contains("null"), "a creature with no origin card still gets a line (%s)" % EmergeCls.origin_phrase({}))

	var newbp: Dictionary = _with_tier(bp, "epic")
	newbp["is_first_discovery"] = true
	var new_line: String = RoomCoordCls.hatch_announcement({"player_name": "Ada", "species_name": "Kilnmug", "blueprint": newbp, "new_species": true})
	_assert(new_line == "ADA HATCHED AN EPIC KILNMUG · NEW SPECIES" and not new_line.contains(char(0x2014)), "a new species is called out (%s)" % new_line)
	root.remove_child(spy)
	spy.free()


func _boot_game(save_path: String) -> MainCls:
	MainCls.save_path_override = save_path
	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	var game := packed.instantiate() as MainCls
	root.add_child(game)
	MainCls.save_path_override = ""
	return game


func _test_scan_to_world_and_restart() -> void:
	print("\n[8] scan to world, then a restart")
	var path := _temp_save_path("game")
	var game := _boot_game(path)
	await _settle(3)
	_assert(game != null and game.scan_persistence_enabled and game.progression_store.save_path == path, "the game keeps scans in the save it was pointed at")
	var samples: int = game.golden_blueprints.size()
	var old_lead: String = String((game.golden_blueprints[0] as Dictionary).get("specimen_id", ""))

	# The server's reply for a scan that founded a species.
	var bp: Dictionary = _with_tier(_scanned_copy(game.golden_blueprints[2], "spc_scan_live_0001"), "epic")
	# Written the way the live server writes it: fields it did not set are null.
	var raw_bp: Dictionary = bp.duplicate(true)
	for field in ["limb_kit", "face_archetype", "face_mount", "chassis_scale", "shell_hashes"]:
		(raw_bp["morphology"] as Dictionary)[field] = null
	(raw_bp["combat_budget"] as Dictionary)["rarity_passive_id"] = null
	for ability in (raw_bp["abilities"] as Array):
		var dag: Variant = (ability as Dictionary).get("dag", null)
		if typeof(dag) == TYPE_DICTIONARY:
			for node in ((dag as Dictionary).get("nodes", []) as Array):
				(node as Dictionary)["parent_id"] = null
				(node as Dictionary)["surface_tag"] = null
	var reply: Dictionary = {"scan_id": "scan_test", "blueprint": raw_bp, "first_discovery": true, "growth_branch": "FIRST_DISCOVERY_GENESIS", "pioneer_player_id": "player_local_dev", "seen": _seen_fixture()}
	var spy := SpyRoomClient.new()
	var real_room: Node = game.room_client
	game.add_child(spy)
	game.room_client = spy

	var jpeg: PackedByteArray = BridgeCls.encode_scan_jpeg(_banded_image(784, 784))
	var photo := ImageTexture.create_from_image(_banded_image(784, 784))
	game.emergence_screen.begin_scan(photo)
	game.set_ui_screen("EMERGENCE", false)
	game._on_gateway_scan_completed(reply)
	var em: Control = game.emergence_screen
	_assert(jpeg.size() > 0 and em.get_phase() == EmergeCls.Phase.WAITING and em.has_pending_reveal(), "the reply arrives while the facts are on screen")
	var kept: Array[Dictionary] = StoreCls.new(path).get_scanned_creatures()
	_assert(kept.size() == 1 and String(kept[0].get("specimen_id", "")) == "spc_scan_live_0001" and bool(kept[0].get("is_first_discovery", false)) and String(kept[0].get("first_discoverer_name", "")) == String(game.get("_local_player_name")), "the creature is saved as soon as the server sends it, before its reveal, with its discoverer's name")
	_assert(game.current_ui_screen == "EMERGENCE" and game.golden_blueprints.size() == samples, "nothing enters the roster before the player takes it")

	var beats: Array[String] = []
	em.reveal_beat.connect(func(id: String, _info: Dictionary): beats.append(id))
	em.skip_analysis()
	_assert(em.get_phase() == EmergeCls.Phase.REVEAL and em.is_first_discovery_reveal() and em.get_reveal_beat() == EmergeCls.Beat.SILHOUETTE and em.is_shell_on(), "the reveal starts on the silhouette")
	var guard: int = 0
	while em.is_processing() and guard < 2000:
		em._process(0.05)
		guard += 1
	_assert(beats.has("discovery") and beats[beats.size() - 1] == "done", "the new species reveal plays to its end (%s)" % ", ".join(beats))
	em.set_preview_state(em.get_blueprint(), em.get_beat_start(EmergeCls.Beat.DISCOVERY) / em.get_reveal_duration() + 0.02, 1.65, {"is_first_discovery": true, "first_discoverer_name": String(game.get("_local_player_name"))})
	_assert(_visible_texts(em).has("First found by %s" % String(game.get("_local_player_name"))), "the pioneer named is this player")
	em.set_preview_state(em.get_blueprint(), 1.0, 1.65, {"is_first_discovery": true})
	_assert(String(game.audio_engine.get("_last_played_key")).begins_with("reveal_") or String(game.audio_engine.get("_last_played_key")) != "", "the reveal played its sounds (%s)" % String(game.audio_engine.get("_last_played_key")))

	# Into the world.
	em.enter_world()
	await _settle(2)
	_assert(game.current_ui_screen == "PLAY", "Enter the world lands in the world, not on the inspect screen (%s)" % game.current_ui_screen)
	_assert(String((game.golden_blueprints[0] as Dictionary).get("specimen_id", "")) == "spc_scan_live_0001" and game.golden_blueprints.size() == samples + 1, "the creature joins the roster in front")
	_assert(game.player.active_index == 0 and String(game.player.active_blueprint.get("specimen_id", "")) == "spc_scan_live_0001", "it is the active creature")
	_assert(not JSON.stringify(game.player.active_blueprint).contains("null") and not FileAccess.get_file_as_string(game.progression_store.get_scanned_creatures_path()).contains("null"), "the server's null fields did not come along, in play or in the save")
	_assert(game.player.locomotion_profile != null and game.player.rig_driver != null, "the creature is built and can move")
	var lead: Dictionary = {}
	for entry in game.squad_ai.get_active_squad_entries():
		if bool(entry.get("is_lead", false)):
			lead = entry
	_assert(not lead.is_empty() and int(lead.get("roster_idx", -1)) == 0 and bool(lead.get("active", false)) and String(lead.get("display_name", "")) == String(bp["display_name"]), "it is the companion walking beside the trainer (%s)" % str(lead.get("display_name", "")))
	_assert(game.squad_ai.get_lead_deployed_node() != null, "the companion is out in the world")
	var roster_ids: PackedStringArray = PackedStringArray()
	for r in game.golden_blueprints:
		roster_ids.append(String((r as Dictionary).get("specimen_id", "")))
	_assert(roster_ids.has(old_lead) and roster_ids.count("spc_scan_live_0001") == 1, "the creature that led before is still in the roster")
	var hatches: int = 0
	for msg in spy.sent:
		if String(msg.get("type", "")) == "blueprint_update" and msg.get("hatched", false) == true and String(msg["blueprint"]["specimen_id"]) == "spc_scan_live_0001":
			hatches += 1
	_assert(hatches == 1, "the room is told once that this player hatched it (%d)" % hatches)

	# A player who has not scanned yet has no creature: joining must still give them a body.
	game.room_coord.on_room_peer_joined("ply_bo", {"player_name": "Bo", "blueprint": null, "pos": null})
	var bo: Variant = game.remote_peers.get("ply_bo", null)
	_assert(bo != null and String(bo.player_name) == "BO" and not (bo.blueprint as Dictionary).is_empty(), "a player with no creature yet still joins the world")
	if bo != null:
		game.room_coord.on_room_peer_blueprint_updated("ply_bo", _with_tier(game.golden_blueprints[1], "rare"))
		_assert(String((bo.blueprint as Dictionary).get("specimen_id", "")) == String((game.golden_blueprints[1] as Dictionary).get("specimen_id", "")), "and takes the creature they hatch")

	# The server finishes the new species' own body a little later: the save takes it.
	game._on_species_shell_ready({"species_id": String(bp["species_id"]), "shells": {"torso": {"shell_id": "shell:test_new_torso", "sha256": "aa11"}, "crest": {"shell_id": "shell:test_new_crest", "sha256": "bb22"}}})
	var kept_grown: Array[Dictionary] = StoreCls.new(path).get_scanned_creatures()
	var kept_parts: Dictionary = (kept_grown[0]["morphology"]["modular_parts"] as Dictionary) if kept_grown.size() == 1 else {}
	_assert(String(kept_parts.get("back_shell", "")) == "shell:test_new_torso" and String(kept_parts.get("head_crest", "")) == "shell:test_new_crest", "when the server finishes a new species' body, the saved creature gets it")

	# Another player's hatch shows on this player's screen.
	spy._on_peer_blueprint_changed({"player_id": "ply_ada", "player_name": "Ada", "species_name": "Voltcoil", "blueprint": _with_tier(game.golden_blueprints[2], "mythic"), "hatched": true})
	spy.peer_hatched.connect(game.room_coord.on_room_peer_hatched)
	spy._on_peer_blueprint_changed({"player_id": "ply_ada", "player_name": "Ada", "species_name": "Voltcoil", "blueprint": _with_tier(game.golden_blueprints[2], "mythic"), "hatched": true})
	await _settle(2)
	var ticker: Variant = game.hud.get("_ticker")
	_assert(ticker != null and String(ticker.get("message")) == "ADA HATCHED A MYTHIC VOLTCOIL", "another player's hatch is announced on screen (%s)" % (String(ticker.get("message")) if ticker != null else ""))

	game.room_client = real_room
	game.remove_child(spy)
	spy.free()
	root.remove_child(game)
	game.free()
	await _settle(3)

	# A restart: a new game on the same save.
	var after := _boot_game(path)
	await _settle(3)
	_assert(after.golden_blueprints.size() == samples + 1 and String((after.golden_blueprints[0] as Dictionary).get("specimen_id", "")) == "spc_scan_live_0001", "after a restart the creature is back, in front")
	_assert(after.player.active_index == 0 and String(after.player.active_blueprint.get("specimen_id", "")) == "spc_scan_live_0001" and after.player.rig_driver != null, "after a restart it is the active creature, built and standing")
	var lead_after: Dictionary = {}
	for entry in after.squad_ai.get_active_squad_entries():
		if bool(entry.get("is_lead", false)):
			lead_after = entry
	_assert(int(lead_after.get("roster_idx", -1)) == 0 and String(lead_after.get("display_name", "")) == String(bp["display_name"]), "after a restart it walks beside the trainer")
	after.set_ui_screen("PLAY", false)
	await _settle(2)
	_assert(after.current_ui_screen == "PLAY" and String(after.player.active_blueprint.get("taxonomy", {}).get("rarity_tier", "")) == "epic", "the world opens with it, rarity intact")
	# Scanning again without entering the world keeps the creature that was just made.
	var second_bp: Dictionary = _with_tier(_scanned_copy(after.golden_blueprints[2], "spc_scan_live_0002"), "rare")
	var spy2 := SpyRoomClient.new()
	var real_room2: Node = after.room_client
	after.add_child(spy2)
	after.room_client = spy2
	after.emergence_screen.begin_scan(photo)
	after.set_ui_screen("EMERGENCE", false)
	after._on_gateway_scan_completed({"scan_id": "scan_test_2", "blueprint": second_bp, "first_discovery": false})
	after.emergence_screen.rescan_pressed.emit()
	await _settle(2)
	var kept_two: PackedStringArray = PackedStringArray()
	for kept_bp in StoreCls.new(path).get_scanned_creatures():
		kept_two.append(String(kept_bp["specimen_id"]))
	_assert(after.current_ui_screen == "SCAN" and after.golden_blueprints.size() == samples + 2 and String((after.golden_blueprints[0] as Dictionary).get("specimen_id", "")) == "spc_scan_live_0002", "choosing to scan again keeps the creature just made, leading the roster")
	_assert(kept_two == PackedStringArray(["spc_scan_live_0001", "spc_scan_live_0002"]), "both scanned creatures are in the save (%s)" % str(kept_two))
	var hatches2: int = 0
	for msg in spy2.sent:
		if String(msg.get("type", "")) == "blueprint_update" and msg.get("hatched", false) == true and String(msg["blueprint"]["specimen_id"]) == "spc_scan_live_0002":
			hatches2 += 1
	_assert(hatches2 == 1 and not after.take_pending_scanned_creature(), "the room hears of it once, and there is nothing left pending (%d)" % hatches2)
	after.room_client = real_room2
	after.remove_child(spy2)
	spy2.free()
	root.remove_child(after)
	after.free()
	await _settle(3)

	# A tool run that was not pointed at a save leaves the player's own scans alone.
	var plain := _boot_game("")
	await _settle(2)
	_assert(not plain.scan_persistence_enabled and not plain.keep_scanned_creature(bp), "a tool run without its own save neither reads nor writes the player's scans")
	root.remove_child(plain)
	plain.free()
	await _settle(3)
	_remove_save(path)
