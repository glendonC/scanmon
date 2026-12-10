extends SceneTree
## Captures of the camera stage on the real GPU: searching, found, locked, captured, hand-off.
##
## The real game is loaded and the scan screen is fed the synthetic camera picture
## (ScanCaptureSyntheticFeed), so the probe runs on the GPU exactly as it does for a camera:
## frame, averaging viewport, readback, signal. No camera is opened and no request leaves the
## machine: the handler that would send the photo is swapped for one that does the same work up
## to the send (JPEG encoding) and then opens the next screen as the game does.
##
## Per resolution it writes one still per state, a frame sequence of the lock (object comes to
## rest, ring fills, photo taken) and a frame sequence of the hand-off (every frame). It also
## checks what it captures and prints measurements. `--camera-feed` adds one run through a
## CameraServer feed in the two-plane layout the macOS driver delivers, which is the path a real
## camera takes.
##
## Run with the real GPU, a fixed step and no sound, one Godot process at a time:
##   /opt/homebrew/bin/godot --rendering-driver metal --audio-driver Dummy --fixed-fps 60 \
##     --path client/godot-app --script ../../tools/visual-qa/capture_scan_capture_states.gd \
##     -- --out <abs dir> --res 1280x800,1720x720 [--camera-feed] [--no-seq]
##
## Exit code: 0 when every capture was written and every check passed, 1 otherwise, 2 on bad args.

const MAIN_SCENE: String = "res://scenes/main.tscn"
const DEFAULT_RES: String = "1280x800,1720x720"
const FeedCls = preload("res://platform/scan_capture_synthetic_feed.gd")
const SignalCls = preload("res://platform/scan_capture_signal.gd")
const HandoffCls = preload("res://ui/scan_capture_handoff.gd")
const ScanCls = preload("res://ui/scan_screen.gd")
const WATCHDOG_FRAMES: int = 60 * 90

var _main: Node = null
var _scan: Control = null
var _em: Control = null
var _out_dir: String = ""
var _res_list: Array = []
var _with_seq: bool = true
var _with_camera_feed: bool = false
var _feed: FeedCls = null
var _checks_failed: int = 0
var _written: int = 0
var _frames: int = 0
var _sent_count: int = 0
var _press_usec: int = 0
var _emit_usec: int = 0
var _sent_usec: int = 0
var _cam_feed: CameraFeed = null
var _cam_y: Image = null
var _cam_cbcr: Image = null
var _cam_feeding: bool = false


func _initialize() -> void:
	var argv := OS.get_cmdline_user_args()
	var out_dir := ""
	var res_text := DEFAULT_RES
	var i := 0
	while i < argv.size():
		var a := String(argv[i])
		if a == "--no-seq":
			_with_seq = false
		elif a == "--camera-feed":
			_with_camera_feed = true
		elif (a == "--out" or a == "--res") and i + 1 < argv.size():
			i += 1
			if a == "--out":
				out_dir = String(argv[i]).simplify_path()
			else:
				res_text = String(argv[i])
		else:
			print("[CAPTURE-STAGE] BAD ARGS: '%s'" % a)
			quit(2)
			return
		i += 1
	for part in res_text.split(",", false):
		var wh := String(part).strip_edges().to_lower().split("x", false)
		if wh.size() != 2 or not String(wh[0]).is_valid_int() or not String(wh[1]).is_valid_int():
			print("[CAPTURE-STAGE] BAD ARGS: resolution '%s'" % part)
			quit(2)
			return
		_res_list.append(Vector2i(int(wh[0]), int(wh[1])))
	if out_dir.is_empty() or _res_list.is_empty():
		print("[CAPTURE-STAGE] BAD ARGS: --out <abs dir> is required")
		quit(2)
		return
	_out_dir = out_dir
	DirAccess.make_dir_recursive_absolute(_out_dir)
	AudioServer.set_bus_mute(0, true)
	_run()


func _process(_delta: float) -> bool:
	_frames += 1
	if _cam_feeding and _cam_feed != null:
		_cam_feed.set_ycbcr_images(_cam_y, _cam_cbcr)
	if _frames > WATCHDOG_FRAMES:
		print("[CAPTURE-STAGE] WATCHDOG: the run never finished (script error above?)")
		quit(1)
	return false


func _check(ok: bool, what: String) -> void:
	print("[CAPTURE-STAGE] %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_checks_failed += 1


func _run() -> void:
	var first: Vector2i = _res_list[0]
	DisplayServer.window_set_size(first)
	root.size = first
	root.content_scale_size = first
	var packed := ResourceLoader.load(MAIN_SCENE) as PackedScene
	if packed == null:
		print("[CAPTURE-STAGE] FATAL: cannot load %s" % MAIN_SCENE)
		quit(1)
		return
	_main = packed.instantiate()
	root.add_child(_main)
	_main.set_process_unhandled_input(false)
	# A key typed or a click made on this computer while the run is up must not reach the game:
	# the scan screen takes Space and the sample keys, the title screen takes any key.
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_MOUSE_PASSTHROUGH, true)
	root.gui_disable_input = true
	await _wait(8)
	_scan = _main.get("scan_screen") as Control
	_em = _main.get("emergence_screen") as Control
	_scan.set_process_unhandled_key_input(false)
	var title: Node = _main.get("title_screen") as Node
	if title != null:
		title.set_process_unhandled_key_input(false)
	# The photo is not sent anywhere: this handler does the game's work up to the send.
	var real := Callable(_main, "_on_scan_camera_photo_requested")
	if _scan.is_connected("camera_photo_scan_requested", real):
		_scan.disconnect("camera_photo_scan_requested", real)
	_scan.connect("camera_photo_scan_requested", _on_photo_requested)
	_feed = FeedCls.new()
	print("[CAPTURE-STAGE] renderer %s, %s" % [RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_current_rendering_method()])

	for res in _res_list:
		await _apply_resolution(res)
		await _capture_states(res)
		await _capture_dark(res)
	await _measure_tick_cost()
	await _measure_manual_shutter()
	if _with_camera_feed:
		await _check_camera_feed_path()
	_finish()


func _on_photo_requested(img: Image) -> void:
	_emit_usec = Time.get_ticks_usec()
	var bridge: Node = _main.get("platform_bridge")
	var jpeg: PackedByteArray = bridge.call("encode_scan_jpeg", img)
	_sent_usec = Time.get_ticks_usec()
	_sent_count += 1
	var tex: Texture2D = null
	var decoded := Image.new()
	if decoded.load_jpg_from_buffer(jpeg) == OK:
		tex = ImageTexture.create_from_image(decoded)
	# As the game does for a photo taken with the camera: the next stage is told so, shows it
	# mirrored like the camera did and holds its tag until the hand-off says it has landed.
	_em.call("begin_scan", tex, decoded if tex != null else null, true)
	_main.call("set_ui_screen", "EMERGENCE", true)


# ----------------------------------------------------------------------------------------------
# The five states
# ----------------------------------------------------------------------------------------------

func _open_stage(scene: int) -> void:
	_main.call("set_ui_screen", "SCAN", false)
	_feed.tremor_px = 0.0
	_feed.set_scene(scene)
	_feed.snap()
	var cam: Node = _scan.call("get_camera")
	cam.call("set_synthetic_source", _feed)
	_scan.call("set_busy", false)
	_scan.call("enter_camera_mode")


func _state() -> int:
	return int(_scan.call("get_capture_state"))


func _signal() -> SignalCls:
	return _scan.call("get_capture_signal") as SignalCls


func _capture_states(res: Vector2i) -> void:
	var tag := "%dx%d" % [res.x, res.y]
	_open_stage(FeedCls.Scene.EMPTY)
	await _wait(96)
	_check(_state() == 1 and _signal().samples >= 8, "%s searching: the GPU probe is being read (%d probes in 96 frames)" % [tag, _signal().samples])
	if _signal().samples < 8:
		print("[CAPTURE-STAGE] diag: scan visible %s, processing %s, mode %s, screen %s, camera active %s" % [str(_scan.is_visible_in_tree()), str(_scan.is_processing()), str(_scan.get("_mode")), str(_main.get("ui_screen")), str(_scan.call("get_camera").call("is_live"))])
	_save("01_searching", res)

	# The lock sequence starts here: the object comes in moving, then rests.
	var seq_dir := _out_dir.path_join("seq_lock_%s" % tag)
	var seq_n: int = 0
	var seq_every: int = 3
	_feed.set_scene(FeedCls.Scene.MOVING)
	var found_frame: int = -1
	for f in range(84):
		await _wait(1)
		if found_frame < 0 and _state() == 2:
			found_frame = f
		if _with_seq and f % seq_every == 0:
			_save_seq(seq_dir, seq_n)
			seq_n += 1
	_check(found_frame >= 0 and found_frame <= 60, "%s found: a moving object is found %.2f s after it starts to come in" % [tag, float(found_frame) / 60.0])
	_check(_state() == 2, "%s found: still found while it keeps moving (state %d, ring %.2f)" % [tag, _state(), _signal().lock_progress])
	_check_box_on_object(tag + " found")
	_save("02_found", res)

	_feed.set_scene(FeedCls.Scene.STEADY)
	var rest_frame: int = _frames
	var locked_saved: bool = false
	var guard: int = 0
	while _sent_count == 0 and guard < 60 * 6:
		await _wait(1)
		guard += 1
		if _with_seq and guard % seq_every == 0:
			_save_seq(seq_dir, seq_n)
			seq_n += 1
		if not locked_saved and _state() == 3 and _signal().lock_progress >= 0.62:
			locked_saved = true
			_check_box_on_object(tag + " locked")
			_save("03_locked", res)
	var auto_s: float = float(_frames - rest_frame) / 60.0
	_check(_sent_count == 1 and bool(_scan.call("was_last_shot_auto")), "%s locked: the photo was taken on its own %.2f s after the object was told to rest" % [tag, auto_s])
	_check(locked_saved, "%s locked: the ring was seen filling" % tag)
	print("[CAPTURE-STAGE] measured %s: object told to rest to photo sent %.2f s; send work (JPEG) %.1f ms" % [tag, auto_s, float(_sent_usec - _emit_usec) / 1000.0])

	# Captured and hand-off: every frame from the first one drawn after the send.
	var handoff: HandoffCls = _scan.call("get_handoff") as HandoffCls
	_check(handoff.is_active() and not _scan.is_visible_in_tree() and _em.is_visible_in_tree(), "%s captured: the next screen is up and the hand-off layer holds the photo" % tag)
	var hand_dir := _out_dir.path_join("seq_handoff_%s" % tag)
	if _with_seq:
		DirAccess.make_dir_recursive_absolute(hand_dir)
	var from: Rect2 = handoff.get_photo_rect()
	var ended_frame: int = -1
	var before_end: Image = null
	for f in range(46):
		await _wait(1)
		_draw_now()
		var shot: Image = root.get_texture().get_image()
		if _with_seq:
			shot.save_png(hand_dir.path_join("f%02d.png" % f))
		if f == 5:
			_save("04_captured", res, shot)
		if f == 19:
			_save("05_handoff", res, shot)
		if handoff.is_active():
			before_end = shot
		elif ended_frame < 0:
			ended_frame = f
			_save("06_handed_over", res, shot)
			_check_landing(tag, before_end, shot, handoff.get_target_rect())
	var target: Rect2 = handoff.get_target_rect()
	var ov: Control = _em.find_child("PhotoOverlay", true, false) as Control
	var want := Rect2()
	if ov != null:
		var crop: Rect2 = ov.call("get_crop_rect")
		want = Rect2(ov.get_global_position() + crop.position, crop.size)
	_check(ended_frame >= 0 and absf(float(ended_frame) / 60.0 - HandoffCls.TOTAL_S) <= 0.06, "%s hand-off: it ends %.2f s after the first frame (planned %.2f s)" % [tag, float(ended_frame) / 60.0, HandoffCls.TOTAL_S])
	_check(want.size.x > 2.0 and target.is_equal_approx(want), "%s hand-off: the photo came to rest on the next stage's photo (%s)" % [tag, str(target)])
	print("[CAPTURE-STAGE] rect %s: camera %s  ->  next stage photo %s" % [tag, str(from), str(target)])
	_sent_count = 0


func _capture_dark(res: Vector2i) -> void:
	var tag := "%dx%d" % [res.x, res.y]
	_open_stage(FeedCls.Scene.EMPTY)
	await _wait(72)
	_feed.set_scene(FeedCls.Scene.DARK)
	await _wait(150)
	var view: Control = _scan.call("get_capture_view")
	_check(String(view.call("get_prompt_text")) == "More light" and _sent_count == 0, "%s dark: the stage asks for more light and takes no photo (%s)" % [tag, String(view.call("get_prompt_text"))])
	_save("07_dark", res)
	# The camera has no picture yet: the frame is already alive.
	var cam: Node = _scan.call("get_camera")
	cam.call("_set_state", 1)
	await _wait(40)
	_save("08_starting", res)
	cam.call("_set_state", 2)


func _check_box_on_object(tag: String) -> void:
	## The brackets against where the object really is in the drawn picture (mirrored).
	var view: Control = _scan.call("get_capture_view")
	var live: Rect2 = view.call("get_live_rect")
	var box: Rect2 = view.call("get_box_rect")
	var obj: Rect2 = _feed.get_object_rect()
	var obj_px := Rect2(live.position + Vector2(1.0 - obj.position.x - obj.size.x, obj.position.y) * live.size, obj.size * live.size)
	var off: float = box.get_center().distance_to(obj_px.get_center())
	var iou: float = 0.0
	if box.intersects(obj_px):
		var inter: float = box.intersection(obj_px).get_area()
		iou = inter / (box.get_area() + obj_px.get_area() - inter)
	_check(off <= live.size.x * 0.12 and iou >= 0.5, "%s: the brackets are on the object (centre off by %.0f px, overlap %.2f)" % [tag, off, iou])


func _check_landing(tag: String, before: Image, after: Image, target: Rect2) -> void:
	## The last frame the layer drew against the first frame without it, inside the photo: the
	## hand-over must not pop. The next stage's scan line may cross the photo, so a few rows
	## may differ.
	if before == null or after == null:
		_check(false, "%s hand-off: no frames to compare" % tag)
		return
	var x0: int = int(target.position.x) + 6
	var y0: int = int(target.position.y) + 6
	var w: int = int(target.size.x) - 12
	var h: int = int(target.size.y) - 12
	var rows_off: int = 0
	var rows: int = 0
	for y in range(y0, y0 + h, 4):
		var d: float = 0.0
		var n: int = 0
		for x in range(x0, x0 + w, 8):
			var a := before.get_pixel(x, y)
			var b := after.get_pixel(x, y)
			d += absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
			n += 1
		rows += 1
		if d / float(maxi(1, n) * 3) > 0.03:
			rows_off += 1
	_check(rows > 0 and rows_off <= maxi(3, int(rows * 0.06)), "%s hand-off: letting go does not change the photo (%d of %d sampled rows differ)" % [tag, rows_off, rows])


# ----------------------------------------------------------------------------------------------
# Measurements
# ----------------------------------------------------------------------------------------------

func _measure_tick_cost() -> void:
	## The script cost of one frame of the stage, and how many frames a probe takes to come back
	## from the GPU. Measured on a picture at rest (what a camera costs: the stage only) and on
	## the moving drawn picture (which also pays for drawing the test picture itself).
	var was_auto: bool = ScanCls.auto_capture
	ScanCls.auto_capture = false
	_open_stage(FeedCls.Scene.EMPTY)
	await _wait(60)
	_feed.set_scene(FeedCls.Scene.STEADY)
	await _wait(60)
	var rest: Dictionary = await _time_ticks(300)
	_feed.set_scene(FeedCls.Scene.MOVING)
	await _wait(30)
	var moving: Dictionary = await _time_ticks(300)
	ScanCls.auto_capture = was_auto
	print("[CAPTURE-STAGE] measured: one frame of the camera stage costs %.0f us of script on average (worst %d us) over 300 frames with the ring drawn; with the drawn test picture moving %.0f us (worst %d us); a probe comes back %.1f frames after it is asked for (%d probes)" % [float(rest["mean"]), int(rest["worst"]), float(moving["mean"]), int(moving["worst"]), float(rest["latency"]), int(rest["probes"])])
	print("[CAPTURE-STAGE] measured: drawing the overlay (marks, runs, ring, brackets, plates) costs %.0f us of script per frame on average (worst %d us) with the ring filling" % [float(rest["draw_mean"]), int(rest["draw_worst"])])
	_check(float(rest["mean"]) + float(rest["draw_mean"]) < 600.0, "the stage costs under 0.6 ms of script per frame, tick and draw together (%.0f us)" % (float(rest["mean"]) + float(rest["draw_mean"])))
	_check(int(rest["probes"]) >= 20, "probes kept arriving from the GPU (%d in 300 frames)" % int(rest["probes"]))


func _time_ticks(n: int) -> Dictionary:
	_scan.set_process(false)
	var cam: Node = _scan.call("get_camera")
	var total: int = 0
	var worst: int = 0
	var draw_total: int = 0
	var draw_worst: int = 0
	var view: Control = _scan.call("get_capture_view")
	var req_frame: int = -1
	var lat_sum: int = 0
	var lat_n: int = 0
	var serial: int = int(cam.call("get_probe_serial"))
	for i in range(n):
		var t0: int = Time.get_ticks_usec()
		_scan.call("capture_tick", 1.0 / 60.0)
		var dt: int = Time.get_ticks_usec() - t0
		total += dt
		worst = maxi(worst, dt)
		var s: int = int(cam.call("get_probe_serial"))
		if s != serial:
			serial = s
			if req_frame >= 0:
				lat_sum += i - req_frame
				lat_n += 1
			req_frame = -1
		if req_frame < 0 and bool(cam.get("_probe_sink").get("pending")):
			req_frame = i
		await _wait(1)
		var drawn: int = int(view.get("last_draw_usec"))
		draw_total += drawn
		draw_worst = maxi(draw_worst, drawn)
	_scan.set_process(true)
	return {"mean": float(total) / float(n), "worst": worst, "draw_mean": float(draw_total) / float(n), "draw_worst": draw_worst, "latency": float(lat_sum) / float(maxi(1, lat_n)), "probes": lat_n}


func _measure_manual_shutter() -> void:
	## A deliberate press: from the press to the moment the photo is ready to leave.
	var runs: Array[float] = []
	var to_emit: Array[float] = []
	for i in range(5):
		_open_stage(FeedCls.Scene.STEADY)
		await _wait(20)
		_sent_count = 0
		_press_usec = Time.get_ticks_usec()
		var ok: bool = bool(_scan.call("take_photo"))
		if ok and _sent_count == 1:
			runs.append(float(_sent_usec - _press_usec) / 1000.0)
			to_emit.append(float(_emit_usec - _press_usec) / 1000.0)
		await _wait(50)
	_sent_count = 0
	runs.sort()
	to_emit.sort()
	if runs.size() == 5:
		print("[CAPTURE-STAGE] measured: manual press to photo ready to send, 5 runs: median %.1f ms (min %.1f, max %.1f); of that, press to the send call: median %.2f ms" % [runs[2], runs[0], runs[4], to_emit[2]])
	_check(runs.size() == 5 and runs[2] <= 200.0, "a manual press has the photo ready to send within 0.2 s")


func _check_camera_feed_path() -> void:
	## The path a real camera takes: a CameraServer feed in two planes, through the conversion
	## viewport, into the probe. Picture A is the empty room, picture B the room with the mug.
	var planes_a: Array = _two_planes(FeedCls.Scene.EMPTY)
	var planes_b: Array = _two_planes(FeedCls.Scene.STEADY)
	if not CameraServer.monitoring_feeds:
		CameraServer.monitoring_feeds = true
	_cam_feed = CameraFeed.new()
	_cam_feed.set_name("Synthetic test camera")
	CameraServer.add_feed(_cam_feed)
	var idx: int = -1
	var feeds := CameraServer.feeds()
	for i in range(feeds.size()):
		if feeds[i] == _cam_feed:
			idx = i
	_main.call("set_ui_screen", "SCAN", false)
	var cam: Node = _scan.call("get_camera")
	cam.call("set_synthetic_source", null)
	_cam_y = planes_a[0]
	_cam_cbcr = planes_a[1]
	_cam_feeding = true
	_scan.call("set_busy", false)
	_scan.call("enter_camera_mode", idx)
	await _wait(120)
	_check(bool(cam.call("is_live")) and _state() == 1 and _signal().samples >= 8, "camera feed path: live and searching on the empty room (%d probes)" % _signal().samples)
	_cam_y = planes_b[0]
	_cam_cbcr = planes_b[1]
	_sent_count = 0
	var frames: int = 0
	while _sent_count == 0 and frames < 300:
		await _wait(1)
		frames += 1
	_check(_sent_count == 1, "camera feed path: the mug appearing is found, locked and captured on its own (%.2f s)" % (float(frames) / 60.0))
	var s: Rect2 = _signal().subject
	_check(s.get_center().distance_to(Vector2(0.5, 0.5)) < 0.12 and s.size.x < 0.85, "camera feed path: the box is on the mug in the middle (%s)" % str(s))
	_cam_feeding = false
	await _wait(50)
	_main.call("set_ui_screen", "SCAN", false)
	_scan.call("show_sample", 0)
	CameraServer.remove_feed(_cam_feed)
	_cam_feed = null


func _two_planes(scene: int) -> Array:
	## The drawn picture as a 640 x 360 camera frame (the square in the middle, grey sides) in
	## BT.601 full range Y and half size CbCr.
	var f := FeedCls.new()
	f.set_scene(scene)
	f.snap()
	var sq: Image = f.get_frame()
	sq.resize(360, 360, Image.INTERPOLATE_BILINEAR)
	var w: int = 640
	var h: int = 360
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.5, 0.5, 0.5))
	img.blit_rect(sq, Rect2i(0, 0, 360, 360), Vector2i(140, 0))
	var yb := PackedByteArray()
	yb.resize(w * h)
	for y in range(h):
		for x in range(w):
			var c := img.get_pixel(x, y)
			yb[y * w + x] = clampi(roundi((0.299 * c.r + 0.587 * c.g + 0.114 * c.b) * 255.0), 0, 255)
	var half := img.duplicate() as Image
	half.resize(int(w / 2.0), int(h / 2.0), Image.INTERPOLATE_BILINEAR)
	var cb := PackedByteArray()
	cb.resize(half.get_width() * half.get_height() * 2)
	for y in range(half.get_height()):
		for x in range(half.get_width()):
			var c2 := half.get_pixel(x, y)
			var o := (y * half.get_width() + x) * 2
			cb[o] = clampi(roundi((-0.168736 * c2.r - 0.331264 * c2.g + 0.5 * c2.b + 0.5) * 255.0), 0, 255)
			cb[o + 1] = clampi(roundi((0.5 * c2.r - 0.418688 * c2.g - 0.081312 * c2.b + 0.5) * 255.0), 0, 255)
	return [Image.create_from_data(w, h, false, Image.FORMAT_R8, yb), Image.create_from_data(half.get_width(), half.get_height(), false, Image.FORMAT_RG8, cb)]


# ----------------------------------------------------------------------------------------------
# Plumbing
# ----------------------------------------------------------------------------------------------

func _wait(n: int) -> void:
	## Lets n frames pass and draws each one, so the probe viewport is rendered and read back
	## even while the game window is hidden behind other windows.
	for _i in range(maxi(1, n)):
		await process_frame
		RenderingServer.force_draw(false)


func _apply_resolution(sz: Vector2i) -> void:
	if root.size != sz or root.content_scale_size != sz:
		DisplayServer.window_set_size(sz)
		root.size = sz
		root.content_scale_size = sz
		await _wait(2)
	if _main.has_method("_sync_screen_flow_size"):
		_main.call("_sync_screen_flow_size")


func _draw_now() -> void:
	RenderingServer.force_draw(false)


func _save(id: String, res: Vector2i, shot: Image = null) -> void:
	var img: Image = shot
	if img == null:
		_draw_now()
		img = root.get_texture().get_image()
	var path := _out_dir.path_join("%s_%dx%d.png" % [id, res.x, res.y])
	if img == null or img.is_empty() or img.save_png(path) != OK:
		_check(false, "could not write %s" % path)
		return
	if img.get_width() != res.x or img.get_height() != res.y:
		_check(false, "%s is %dx%d" % [path.get_file(), img.get_width(), img.get_height()])
	_written += 1
	print("[CAPTURE-STAGE] wrote %s" % path.get_file())


func _save_seq(dir: String, n: int) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_draw_now()
	var img: Image = root.get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png(dir.path_join("f%03d.png" % n))


func _finish() -> void:
	var cam: Node = _scan.call("get_camera")
	cam.call("set_synthetic_source", null)
	_scan.call("show_sample", 0)
	print("[CAPTURE-STAGE] DONE: %d stills written, %d checks failed, out %s" % [_written, _checks_failed, _out_dir])
	quit(1 if _checks_failed > 0 else 0)
