extends SceneTree
## Captures of the scan experience on the real GPU: camera, waiting, analysis, reveal, world.
##
## Each shot builds its own state through public methods and is captured at each resolution.
## File name: <nn>_<shot id>_<width>x<height>.png. A `manifest.json` records status and notes.
##
## The live camera shot does not open the real camera (macOS would ask the person at the keyboard
## for permission). It adds a synthetic two-plane camera feed, the layout the macOS driver
## delivers, and checks that the picture that comes out of the conversion matches the picture
## that went in.
##
## Run with the real GPU (never --headless), one Godot process at a time:
##   /opt/homebrew/bin/godot --rendering-driver metal --path client/godot-app \
##     --script ../../tools/visual-qa/capture_scan_experience.gd \
##     -- --out <abs dir> --only <id,id,...> --res 1280x800,1720x720
##
## Exit code: 0 when every requested capture was written and checked, 1 otherwise, 2 on bad args.

const SHOT_IDS: Array[String] = [
	"scan_sample",
	"scan_camera_blocked",
	"scan_camera_live",
	"scan_review",
	"scan_photo",
	"wait_stages",
	"wait_failed",
	"analysis_pass",
	"analysis_facts",
	"reveal_silhouette",
	"reveal_rarity",
	"reveal_entrance",
	"reveal_name",
	"reveal_new_species",
	"reveal_stats",
	"reveal_done",
	"reveal_done_glass",
	"world_landing",
]

const MAIN_SCENE: String = "res://scenes/main.tscn"
const DEFAULT_RES: String = "1280x800,1720x720"
const WATCHDOG_MSEC: int = 60000
const FEED_SIZE: Vector2i = Vector2i(1280, 720)
## Largest colour error allowed between the fed picture and the converted frame (0..1 per channel).
const COLOR_TOLERANCE: float = 0.06

var _main: Node = null
var _out_dir: String = ""
var _jobs: Array[Dictionary] = []
var _results: Array[Dictionary] = []
var _notes: PackedStringArray = PackedStringArray()
var _job_started_msec: int = 0
var _job_idx: int = -1
var _feed: CameraFeed = null
var _feed_y: Image = null
var _feed_cbcr: Image = null
var _feed_src: Image = null
var _feeding: bool = false
var _exit_code: int = 0


func _initialize() -> void:
	var argv := OS.get_cmdline_user_args()
	var out_dir := ProjectSettings.globalize_path("res://../../outputs/visual-qa/scan-experience").simplify_path()
	var only: Array = SHOT_IDS.duplicate()
	var res_list: Array = _parse_res_list(DEFAULT_RES)
	var i := 0
	while i < argv.size():
		var a := String(argv[i])
		if (a == "--out" or a == "--only" or a == "--res") and i + 1 < argv.size():
			var v := String(argv[i + 1]).strip_edges()
			i += 1
			if a == "--out":
				out_dir = v.simplify_path()
			elif a == "--only":
				only = []
				for part in v.split(",", false):
					if not SHOT_IDS.has(String(part)):
						print("[SCAN-CAP] BAD ARGS: unknown shot id '%s'" % part)
						quit(2)
						return
					only.append(String(part))
			else:
				res_list = _parse_res_list(v)
		elif a == "--list":
			for sid in SHOT_IDS:
				print(sid)
			quit(0)
			return
		else:
			print("[SCAN-CAP] BAD ARGS: '%s'" % a)
			quit(2)
			return
		i += 1
	if res_list.is_empty() or only.is_empty():
		print("[SCAN-CAP] BAD ARGS: nothing to capture")
		quit(2)
		return
	_out_dir = out_dir
	DirAccess.make_dir_recursive_absolute(_out_dir)
	for res in res_list:
		for sid in only:
			_jobs.append({"id": String(sid), "res": res as Vector2i})
	AudioServer.set_bus_mute(0, true)
	_run()


func _parse_res_list(text: String) -> Array:
	var out: Array = []
	for part in text.split(",", false):
		var wh := String(part).strip_edges().to_lower().split("x", false)
		if wh.size() != 2 or not String(wh[0]).is_valid_int() or not String(wh[1]).is_valid_int():
			return []
		out.append(Vector2i(int(wh[0]), int(wh[1])))
	return out


func _process(_delta: float) -> bool:
	if _feeding and _feed != null:
		_feed.set_ycbcr_images(_feed_y, _feed_cbcr)
	if _job_idx >= 0 and _job_idx < _jobs.size() and Time.get_ticks_msec() - _job_started_msec > WATCHDOG_MSEC:
		print("[SCAN-CAP] WATCHDOG: %s never finished (script error in the shot? see the log above)" % String(_jobs[_job_idx]["id"]))
		_exit_code = 1
		_finish()
	return false


func _run() -> void:
	var first: Vector2i = _jobs[0]["res"]
	DisplayServer.window_set_size(first)
	root.size = first
	root.content_scale_size = first
	var packed := ResourceLoader.load(MAIN_SCENE) as PackedScene
	if packed == null:
		print("[SCAN-CAP] FATAL: cannot load %s" % MAIN_SCENE)
		quit(1)
		return
	_main = packed.instantiate()
	root.add_child(_main)
	_main.set_process_unhandled_input(false)
	await _wait_frames(8)
	_build_feed_picture()

	for idx in range(_jobs.size()):
		_job_idx = idx
		_job_started_msec = Time.get_ticks_msec()
		var job: Dictionary = _jobs[idx]
		_notes = PackedStringArray()
		await _apply_resolution(job["res"])
		var ok: bool = await _dispatch(String(job["id"]))
		if ok:
			await _save(job)
		else:
			_record(job, "fail", "", "; ".join(_notes))
	_job_idx = -1
	_finish()


func _dispatch(sid: String) -> bool:
	match sid:
		"scan_sample":
			return await _shot_scan_sample()
		"scan_camera_blocked":
			return await _shot_scan_camera_blocked()
		"scan_camera_live":
			return await _shot_scan_camera_live(false)
		"scan_review":
			return await _shot_scan_camera_live(true)
		"scan_photo":
			return await _shot_scan_photo()
		"wait_stages":
			return await _shot_wait(false)
		"wait_failed":
			return await _shot_wait(true)
		"analysis_pass":
			return await _shot_analysis(false)
		"analysis_facts":
			return await _shot_analysis(true)
		"reveal_silhouette":
			return await _shot_reveal(0, 0, 1.0, "rare", false)
		"reveal_rarity":
			return await _shot_reveal(0, 1, 0.8, "rare", false)
		"reveal_entrance":
			return await _shot_reveal(0, 2, 0.5, "rare", false)
		"reveal_name":
			return await _shot_reveal(0, 4, 0.6, "rare", false)
		"reveal_new_species":
			return await _shot_reveal(1, 5, 0.42, "mythic", true)
		"reveal_stats":
			return await _shot_reveal(0, 6, 1.0, "rare", false)
		"reveal_done":
			return await _shot_reveal(0, 8, 0.0, "rare", false)
		"reveal_done_glass":
			return await _shot_reveal(3, 8, 0.0, "epic", false)
		"world_landing":
			return await _shot_world_landing()
	_notes.append("no builder for '%s'" % sid)
	return false


# ----------------------------------------------------------------------------------------------
# Shots
# ----------------------------------------------------------------------------------------------

func _scan() -> Control:
	return _main.get("scan_screen") as Control


func _open_scan_clean() -> Control:
	_stop_feeding()
	_main.call("set_ui_screen", "SCAN", false)
	var scan := _scan()
	scan.call("show_sample", 0)
	scan.call("set_busy", false)
	return scan


func _shot_scan_sample() -> bool:
	_open_scan_clean()
	await _settle(1.2)
	return true


func _shot_scan_camera_blocked() -> bool:
	## The note a player sees while macOS is not handing over a picture. The state is set by hand:
	## opening the real camera here would put a permission question on the owner's screen.
	var scan := _open_scan_clean()
	var idx := _ensure_feed()
	if idx < 0:
		_notes.append("the synthetic camera feed could not be added")
		return false
	scan.call("enter_camera_mode", idx)
	var cam: Node = scan.call("get_camera")
	cam.call("_set_state", 4)
	await _settle(0.8)
	return true


func _shot_scan_camera_live(review: bool) -> bool:
	var scan := _open_scan_clean()
	var idx := _ensure_feed()
	if idx < 0:
		_notes.append("the synthetic camera feed could not be added")
		return false
	scan.call("enter_camera_mode", idx)
	_feeding = true
	await _settle(1.0)
	_draw_now()
	var cam: Node = scan.call("get_camera")
	if not bool(cam.call("is_live")):
		_notes.append("the camera node never went live on the synthetic feed (state %d)" % int(cam.call("get_state")))
		return false
	var frame: Image = cam.call("capture_image")
	var err := _frame_error(frame)
	_notes.append("converted frame vs fed picture: worst channel error %.3f" % err)
	if err > COLOR_TOLERANCE:
		_notes.append("the converted camera frame does not match the fed picture")
		if frame != null:
			frame.save_png(_out_dir.path_join("debug_converted_frame.png"))
		print("[SCAN-CAP] DEBUG datatype=%d y=%s cbcr=%s rgb=%s mode=%s" % [_feed.get_datatype(), str(cam.get("_tex_y").get_size()), str(cam.get("_tex_cbcr").get_size()), str(cam.get("_tex_rgb").get_size()), str(cam.get("_material").get_shader_parameter("mode"))])
		return false
	if review:
		scan.set("review_hold_s", 600.0)
		scan.call("take_photo")
		await _settle(0.6)
	return true


func _shot_scan_photo() -> bool:
	var scan := _open_scan_clean()
	var path := ProjectSettings.globalize_path("user://scan_capture_sample_photo.png")
	_feed_src.save_png(path)
	scan.call("load_photo_from_path", path)
	await _settle(0.8)
	return true


func _emergence() -> Control:
	return _main.get("emergence_screen") as Control


func _sent_photo() -> Texture2D:
	## The picture exactly as the game would send it: square, 784 px, through the JPEG encoder.
	var bridge: Node = _main.get("platform_bridge")
	var jpeg: PackedByteArray = bridge.call("encode_scan_jpeg", _feed_src)
	var img := Image.new()
	img.load_jpg_from_buffer(jpeg)
	return ImageTexture.create_from_image(img)


func _stage_log(ids: Array) -> Array:
	var labels := {
		"received": "Photo received", "looking": "Looking at your object", "seen": "Object understood",
		"matching": "Checking the species index", "designing_species": "Designing a brand new species",
		"building_body": "Building the body", "saving": "Saving your creature",
	}
	var out: Array = []
	for i in range(ids.size()):
		out.append({"id": ids[i], "label": labels.get(ids[i], ids[i]), "at_ms": i * 900})
	return out


func _shot_wait(failed: bool) -> bool:
	_stop_feeding()
	var em := _emergence()
	em.call("begin_scan", _sent_photo())
	_main.call("set_ui_screen", "EMERGENCE", false)
	em.call("apply_scan_progress", {"status": "running", "stages": _stage_log(["received", "looking", "seen", "matching", "designing_species"])})
	if failed:
		em.call("show_scan_failure", "Lost contact with the server while it was making your creature. Check the connection and try again.")
	await _settle(1.2)
	return true


func _seen_sample() -> Dictionary:
	## A reading in the shape the server sends (api/scan_jobs.py), for the mug stand-in.
	return {
		"object_label": "glazed terracotta ceramic mug",
		"longest_axis_cm": 11.6,
		"materials": [{"family": "ceramic_mineral", "share": 0.82}, {"family": "glass_crystalline", "share": 0.11}],
		"palette": [{"hex": "#C4553A"}, {"hex": "#CBBFAE"}, {"hex": "#8A7A68"}],
		"traits": [
			{"id": "rigidity", "value": 0.88}, {"id": "elasticity", "value": 0.07},
			{"id": "inertia_mass", "value": 0.42}, {"id": "conductivity", "value": 0.05},
			{"id": "thermal_responsiveness", "value": 0.71}, {"id": "optical_reflectivity", "value": 0.36},
			{"id": "acoustic_resonance", "value": 0.64},
		],
	}


func _shot_analysis(with_facts: bool) -> bool:
	_stop_feeding()
	var em := _emergence()
	em.call("begin_scan", _sent_photo())
	_main.call("set_ui_screen", "EMERGENCE", false)
	em.call("apply_scan_progress", {"status": "running", "stages": _stage_log(["received", "looking"])})
	if not with_facts:
		# Hold the pass a third of the way down so the still shows it.
		await _settle(0.5)
		return true
	em.call("apply_scan_progress", {"status": "running", "stages": _stage_log(["received", "looking", "seen", "matching", "building_body"])})
	em.call("apply_scan_seen", _seen_sample())
	await _settle(0.5)
	for _i in range(11):
		em.call("_on_fact_tick")
	await _settle(0.4)
	return true


func _shot_world_landing() -> bool:
	## A server reply arrives, the reveal is passed over, and the player enters the world: the shot
	## is the world with the scanned creature beside the trainer. Nothing is written to the save.
	_stop_feeding()
	var em := _emergence()
	var bps: Array = _main.get("golden_blueprints")
	if bps.size() < 3:
		_notes.append("no sample creature")
		return false
	var bp: Dictionary = (bps[2] as Dictionary).duplicate(true)
	bp["specimen_id"] = "spc_capture_scan_0001"
	var tax: Dictionary = bp.get("taxonomy", {})
	tax["rarity_tier"] = "epic"
	bp["taxonomy"] = tax
	em.call("begin_scan", _sent_photo())
	_main.call("set_ui_screen", "EMERGENCE", false)
	_main.call("_on_gateway_scan_completed", {"scan_id": "scan_capture", "blueprint": bp, "first_discovery": false, "growth_branch": "RE_ENCOUNTER", "seen": _seen_sample()})
	em.call("skip_analysis")
	em.call("skip_reveal")
	em.call("enter_world")
	await _settle(2.5)
	if String(_main.get("current_ui_screen")) != "PLAY":
		_notes.append("the game did not land in the world (%s)" % String(_main.get("current_ui_screen")))
		return false
	var lead: Dictionary = (_main.get("golden_blueprints") as Array)[0]
	if String(lead.get("specimen_id", "")) != "spc_capture_scan_0001":
		_notes.append("the scanned creature does not lead the roster")
		return false
	return true


func _shot_reveal(bp_index: int, beat: int, into_s: float, tier: String, first: bool) -> bool:
	## Holds the reveal `into_s` seconds into a beat, for one of the sample creatures at a tier.
	_stop_feeding()
	var em := _emergence()
	var bps: Array = _main.get("golden_blueprints")
	if bps.is_empty():
		_notes.append("no sample creature")
		return false
	var bp: Dictionary = (bps[mini(bp_index, bps.size() - 1)] as Dictionary).duplicate(true)
	var tax: Dictionary = bp.get("taxonomy", {})
	tax["rarity_tier"] = tier
	bp["taxonomy"] = tax
	var meta: Dictionary = {"is_first_discovery": true, "first_discoverer_name": "Glendon"} if first else {}
	em.call("set_preview_state", bp, 0.0, 1.65, meta)
	_main.call("set_ui_screen", "EMERGENCE", false)
	var total: float = float(em.call("get_reveal_duration"))
	em.call("set_preview_state", bp, (float(em.call("get_beat_start", beat)) + into_s) / total, 1.65, meta)
	await _settle(0.6)
	return true


# ----------------------------------------------------------------------------------------------
# Synthetic camera feed
# ----------------------------------------------------------------------------------------------

func _build_feed_picture() -> void:
	## A desk photo stand-in: soft backdrop, a mug shape with a handle and a highlight, colour
	## patches in the corners so a wrong conversion or a flipped frame is obvious.
	var w := FEED_SIZE.x
	var h := FEED_SIZE.y
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in range(h):
		var t := float(y) / float(h)
		var row := Color(0.80, 0.76, 0.70).lerp(Color(0.52, 0.46, 0.40), t)
		for x in range(w):
			img.set_pixel(x, y, row)
	var cx := w * 0.5
	var cy := h * 0.54
	for y in range(h):
		for x in range(w):
			var dx := (float(x) - cx) / 150.0
			var dy := (float(y) - cy) / 190.0
			var body: bool = absf(dx) <= 1.0 and absf(dy) <= 1.0
			var hx := (float(x) - (cx + 185.0)) / 70.0
			var hy := (float(y) - cy) / 95.0
			var ring := hx * hx + hy * hy
			if body:
				var shade := 0.72 + 0.28 * (1.0 - absf(dx + 0.35))
				img.set_pixel(x, y, Color(0.80 * shade, 0.33 * shade, 0.22 * shade))
			elif ring <= 1.0 and ring >= 0.42 and float(x) > cx + 150.0:
				img.set_pixel(x, y, Color(0.62, 0.25, 0.17))
	img.fill_rect(Rect2i(300, 40, 90, 90), Color(0.85, 0.15, 0.15))
	img.fill_rect(Rect2i(890, 40, 90, 90), Color(0.15, 0.65, 0.25))
	img.fill_rect(Rect2i(300, 590, 90, 90), Color(0.15, 0.30, 0.85))
	img.fill_rect(Rect2i(890, 590, 90, 90), Color(0.92, 0.80, 0.18))
	_feed_src = img

	# BT.601 full range, chroma at half size: the layout the macOS camera driver delivers.
	var yb := PackedByteArray()
	yb.resize(w * h)
	var half := img.duplicate() as Image
	half.resize(int(w / 2.0), int(h / 2.0), Image.INTERPOLATE_BILINEAR)
	var cb := PackedByteArray()
	cb.resize(half.get_width() * half.get_height() * 2)
	for y in range(h):
		for x in range(w):
			var c := img.get_pixel(x, y)
			yb[y * w + x] = clampi(roundi((0.299 * c.r + 0.587 * c.g + 0.114 * c.b) * 255.0), 0, 255)
	for y in range(half.get_height()):
		for x in range(half.get_width()):
			var c2 := half.get_pixel(x, y)
			var o := (y * half.get_width() + x) * 2
			cb[o] = clampi(roundi((-0.168736 * c2.r - 0.331264 * c2.g + 0.5 * c2.b + 0.5) * 255.0), 0, 255)
			cb[o + 1] = clampi(roundi((0.5 * c2.r - 0.418688 * c2.g - 0.081312 * c2.b + 0.5) * 255.0), 0, 255)
	_feed_y = Image.create_from_data(w, h, false, Image.FORMAT_R8, yb)
	_feed_cbcr = Image.create_from_data(half.get_width(), half.get_height(), false, Image.FORMAT_RG8, cb)


func _ensure_feed() -> int:
	if not CameraServer.monitoring_feeds:
		CameraServer.monitoring_feeds = true
	if _feed == null:
		_feed = CameraFeed.new()
		_feed.set_name("Synthetic test camera")
		CameraServer.add_feed(_feed)
	var feeds := CameraServer.feeds()
	for i in range(feeds.size()):
		if feeds[i] == _feed:
			return i
	return -1


func _stop_feeding() -> void:
	_feeding = false


func _frame_error(frame: Image) -> float:
	## Worst channel difference between the converted frame and the centered square of the source.
	if frame == null or frame.is_empty():
		return 1.0
	var side: int = mini(_feed_src.get_width(), _feed_src.get_height())
	var ox: int = int((_feed_src.get_width() - side) / 2.0)
	var worst := 0.0
	# Sample flat areas only (patches, mug body, backdrop): edges differ by chroma subsampling.
	var probes: Array[Vector2i] = [
		Vector2i(345, 85), Vector2i(935, 85), Vector2i(345, 635), Vector2i(935, 635),
		Vector2i(640, 390), Vector2i(420, 300), Vector2i(860, 500),
	]
	for p in probes:
		var want := _feed_src.get_pixel(p.x, p.y)
		var fx: int = clampi(int(float(p.x - ox) / float(side) * frame.get_width()), 0, frame.get_width() - 1)
		var fy: int = clampi(int(float(p.y) / float(side) * frame.get_height()), 0, frame.get_height() - 1)
		var got := frame.get_pixel(fx, fy)
		worst = maxf(worst, maxf(absf(want.r - got.r), maxf(absf(want.g - got.g), absf(want.b - got.b))))
	return worst


# ----------------------------------------------------------------------------------------------
# Plumbing
# ----------------------------------------------------------------------------------------------

func _wait_frames(n: int) -> void:
	for _i in range(maxi(1, n)):
		await process_frame


func _settle(seconds: float, min_frames: int = 8) -> void:
	var t0 := Time.get_ticks_msec()
	var n := 0
	while n < min_frames or (Time.get_ticks_msec() - t0) < int(seconds * 1000.0):
		await process_frame
		n += 1


func _apply_resolution(sz: Vector2i) -> void:
	if root.size != sz or root.content_scale_size != sz:
		DisplayServer.window_set_size(sz)
		root.size = sz
		root.content_scale_size = sz
		await _wait_frames(2)
	if _main.has_method("_sync_screen_flow_size"):
		_main.call("_sync_screen_flow_size")


func _draw_now() -> void:
	## Draws every viewport right now. The engine skips drawing while the game window is hidden
	## behind other windows, and a capture must not depend on what the person at the Mac is doing.
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)


func _save(job: Dictionary) -> void:
	await process_frame
	_draw_now()
	var res: Vector2i = job["res"]
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		_record(job, "fail", "", "viewport returned no image")
		return
	if img.get_width() != res.x or img.get_height() != res.y:
		_notes.append("image is %dx%d" % [img.get_width(), img.get_height()])
	var name := "%02d_%s_%dx%d.png" % [SHOT_IDS.find(String(job["id"])) + 1, String(job["id"]), res.x, res.y]
	var path := _out_dir.path_join(name)
	var err := img.save_png(path)
	if err != OK:
		_record(job, "fail", "", "save_png failed (err=%d)" % err)
		return
	_record(job, "ok", path, "; ".join(_notes))


func _record(job: Dictionary, status: String, path: String, note: String) -> void:
	var res: Vector2i = job["res"]
	_results.append({"id": job["id"], "res": "%dx%d" % [res.x, res.y], "status": status, "path": path, "note": note})
	print("[SCAN-CAP] %s %s@%dx%d %s" % [status.to_upper(), job["id"], res.x, res.y, note])
	if status != "ok":
		_exit_code = 1


func _finish() -> void:
	_stop_feeding()
	if _feed != null:
		var scan := _scan()
		if scan != null:
			scan.call("show_sample", 0)
		CameraServer.remove_feed(_feed)
		_feed = null
	var f := FileAccess.open(_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"captures": _results}, "  "))
		f.close()
	print("[SCAN-CAP] DONE: %d of %d captures, exit %d, out %s" % [_results.filter(func(r: Dictionary) -> bool: return String(r["status"]) == "ok").size(), _jobs.size(), _exit_code, _out_dir])
	quit(_exit_code)
