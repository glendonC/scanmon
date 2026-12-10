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
##
## `--live` runs one real scan instead of the staged shots: it joins the room on the server named
## by SCANMON_GATEWAY_URL (token in SCANMON_LAN_TOKEN), takes a photo from the synthetic camera
## feed, lets the game send it, and saves a shot at every stage the server reports, at the facts,
## at every beat of the reveal, in the world, and again after the game is rebuilt on the same
## save. It keeps its save in a file of its own and removes it. Options: --room <code> (NYC1),
## --name <player name> (Ada), --object mug|ball (mug). The picture is a drawing, not a
## photograph: the mug is a kind of object the server already has a species for, the tennis
## ball is not, so `--object ball` exercises a first discovery (slower, and it costs more).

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
	"reveal_tell_common",
	"reveal_rarity_mythic",
	"reveal_impact_common",
	"reveal_impact_rare",
	"reveal_impact_mythic",
	"reveal_burst_rare",
	"reveal_name_stamp",
	"reveal_new_species_stamp",
	"reveal_rest_common",
	"sheet_reveal_common",
	"sheet_impact_rare",
	"sheet_reveal_epic",
	"sheet_new_species",
	"analysis_lift",
	"analysis_standout",
	"sheet_analysis",
	"sheet_handoff",
	"wait_long_start",
	"wait_long_named",
	"wait_long_building",
	"wait_known_preview",
]

## Contact sheets: one picture holding a row of moments of the reveal, so motion can be judged.
## Each entry: creature index, tier, new species, and the moments as [beat, seconds into it].
const SHEETS: Dictionary = {
	"sheet_reveal_common": {"bp": 2, "tier": "common", "first": false, "at": [[0, 0.15], [0, 0.45], [1, 0.1], [1, 0.4], [2, 0.3], [2, 0.7], [3, 0.03], [3, 0.12], [3, 0.3], [4, 0.05], [4, 0.4], [8, 0.0]]},
	"sheet_impact_rare": {"bp": 0, "tier": "rare", "first": false, "at": [[2, 0.80], [2, 0.88], [3, 0.0], [3, 0.05], [3, 0.10], [3, 0.14], [3, 0.18], [3, 0.24], [3, 0.32], [3, 0.42], [3, 0.55], [4, 0.02]]},
	"sheet_reveal_epic": {"bp": 3, "tier": "epic", "first": false, "at": [[0, 0.4], [0, 1.3], [1, 0.1], [1, 0.5], [1, 1.2], [2, 0.5], [2, 0.95], [3, 0.05], [3, 0.2], [3, 0.6], [4, 0.1], [6, 1.0]]},
	"sheet_new_species": {"bp": 1, "tier": "mythic", "first": true, "at": [[0, 0.8], [1, 0.6], [2, 0.6], [3, 0.06], [3, 0.3], [4, 0.1], [4, 1.0], [5, 0.05], [5, 0.25], [5, 0.9], [5, 1.8], [6, 1.2]]},
}
const SHEET_COLS: int = 4

const MAIN_SCENE: String = "res://scenes/main.tscn"
const DEFAULT_RES: String = "1280x800,1720x720"
const WATCHDOG_MSEC: int = 60000
const FEED_SIZE: Vector2i = Vector2i(1280, 720)
## Largest colour error allowed between the fed picture and the converted frame (0..1 per channel).
const COLOR_TOLERANCE: float = 0.06
const LIVE_TIMEOUT_MSEC: int = 240000
const LIVE_BEAT_SHOT_DELAY_MSEC: int = 650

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
var _live: bool = false
var _live_room: String = "NYC1"
var _live_name: String = "Ada"
var _live_object: String = "mug"
var _live_n: int = 0
var _sheet: Image = null


func _initialize() -> void:
	var argv := OS.get_cmdline_user_args()
	var out_dir := ProjectSettings.globalize_path("res://../../outputs/visual-qa/scan-experience").simplify_path()
	var only: Array = SHOT_IDS.duplicate()
	var res_list: Array = _parse_res_list(DEFAULT_RES)
	var i := 0
	while i < argv.size():
		var a := String(argv[i])
		if a == "--live":
			_live = true
		elif (a == "--out" or a == "--only" or a == "--res" or a == "--room" or a == "--name" or a == "--object") and i + 1 < argv.size():
			var v := String(argv[i + 1]).strip_edges()
			i += 1
			if a == "--out":
				out_dir = v.simplify_path()
			elif a == "--room":
				_live_room = v.to_upper()
			elif a == "--name":
				_live_name = v
			elif a == "--object":
				_live_object = v.to_lower()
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
	if _live:
		res_list = [res_list[0]] if not res_list.is_empty() else [Vector2i(1280, 800)]
		only = [SHOT_IDS[0]]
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
	if _live:
		await _boot_live_game(packed)
	else:
		_main = packed.instantiate()
		root.add_child(_main)
	_main.set_process_unhandled_input(false)
	await _wait_frames(8)
	_build_feed_picture()
	if _live:
		await _run_live(packed)
		return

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
		"analysis_lift":
			return await _shot_analysis_moment(4, 0.20, false)
		"analysis_standout":
			return await _shot_analysis_moment(11, -1.0, true)
		"sheet_analysis":
			return await _shot_analysis_sheet()
		"sheet_handoff":
			return await _shot_handoff_sheet()
		"wait_long_start":
			return await _shot_long_wait(0)
		"wait_long_named":
			return await _shot_long_wait(1)
		"wait_long_building":
			return await _shot_long_wait(2)
		"wait_known_preview":
			return await _shot_long_wait(3)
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
		"reveal_tell_common":
			return await _shot_reveal(2, 0, 0.45, "common", false)
		"reveal_rarity_mythic":
			return await _shot_reveal(1, 1, 1.2, "mythic", false)
		"reveal_impact_common":
			return await _shot_reveal(2, 3, 0.03, "common", false)
		"reveal_impact_rare":
			return await _shot_reveal(0, 3, 0.04, "rare", false)
		"reveal_impact_mythic":
			return await _shot_reveal(1, 3, 0.05, "mythic", false)
		"reveal_burst_rare":
			return await _shot_reveal(0, 3, 0.30, "rare", false)
		"reveal_name_stamp":
			return await _shot_reveal(0, 4, 0.06, "rare", false)
		"reveal_new_species_stamp":
			return await _shot_reveal(1, 5, 0.20, "mythic", true)
		"reveal_rest_common":
			return await _shot_reveal(2, 8, 0.0, "common", false)
	if SHEETS.has(sid):
		return await _shot_sheet(sid)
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


func _long_job(moment: int) -> Dictionary:
	## A scan job in the shape the server sends for a new species, at one of three moments, and
	## for a known kind whose species the server has shared early (moment 3). Times are the
	## measured ones: about 3 s to read the photo, about 42 s to design.
	var at := {"received": 40, "looking": 60, "seen": 2900, "matching": 2950, "designing_species": 3100, "building_body": 44800, "saving": 46000}
	var labels := {
		"received": "Photo received", "looking": "Looking at your object", "seen": "Object understood",
		"matching": "Checking the species index", "designing_species": "Designing a brand new species",
		"building_body": "Building the body", "saving": "Saving your creature",
	}
	var ids: Array = ["received", "looking", "seen", "matching", "designing_species"]
	var timing: Dictionary = {"design_sent": 3150}
	var elapsed: int = 4200
	var preview: Variant = null
	match moment:
		1:
			timing = {"design_sent": 3150, "design_first_byte": 3900, "design_first_text": 14200, "design_name": 15100, "species_preview": 15100, "species_named": 15100}
			elapsed = 21400
			preview = {"first_discovery": true, "object_kind": "tension_spring", "species_id": "species_voltcoil", "display_name": "Voltcoil", "body_family": null}
		2:
			ids.append("building_body")
			timing = {"design_sent": 3150, "design_first_text": 14200, "design_name": 15100, "species_named": 15100, "design_body_spec": 31800, "design_done": 44600, "body_start": 44800}
			elapsed = 45300
			preview = {"first_discovery": true, "object_kind": "tension_spring", "species_id": "species_voltcoil", "display_name": "Voltcoil", "body_family": null}
		3:
			ids = ["received", "looking"]
			timing = {"species_preview": 1500, "species_named": 2100}
			elapsed = 2300
			preview = {"first_discovery": false, "object_kind": "coffee_mug", "species_id": "species_kilnmug", "display_name": "Kilnmug", "body_family": "biped_hopper"}
	var stages: Array = []
	for id in ids:
		stages.append({"id": id, "label": labels[id], "at_ms": at[id]})
	return {"status": "running", "stage": ids[ids.size() - 1], "stages": stages, "elapsed_ms": elapsed, "timing": timing, "species_preview": preview}


func _shot_long_wait(moment: int) -> bool:
	## The long wait for a new species, and a known kind announced early.
	_stop_feeding()
	var em := _emergence()
	em.call("begin_scan", _sent_photo())
	_main.call("set_ui_screen", "EMERGENCE", false)
	if moment != 3:
		em.call("apply_scan_seen", _seen_sample())
		var tw: Variant = em.get("_layout_tween")
		if tw is Tween and (tw as Tween).is_valid():
			(tw as Tween).custom_step(1.0)
		await _wait_frames(2)
		for _i in range(11):
			em.call("_on_fact_tick")
		var fx: Control = em.call("get_photo_fx")
		if fx != null:
			fx.call("settle")
		(em.get_node("StandoutTimer") as Timer).stop()
		em.call("_show_standout")
	em.call("apply_scan_progress", _long_job(moment))
	await _settle(1.4)
	return true


func _analysis_at(facts: int, lift_s: float, standout: bool) -> void:
	## Puts the analysis at one moment: `facts` rows shown, the colours `lift_s` seconds into
	## leaving the photo (under 0: landed), and the standout fact shown or not.
	var em := _emergence()
	em.call("begin_scan", _sent_photo())
	_main.call("set_ui_screen", "EMERGENCE", false)
	em.call("apply_scan_progress", {"status": "running", "stages": _stage_log(["received", "looking", "seen", "matching", "building_body"])})
	if facts <= 0:
		return
	em.call("apply_scan_seen", _seen_sample())
	var tw: Variant = em.get("_layout_tween")
	if tw is Tween and (tw as Tween).is_valid():
		(tw as Tween).custom_step(1.0)
	await _wait_frames(2)
	for _i in range(facts):
		em.call("_on_fact_tick")
	var fx: Control = em.call("get_photo_fx")
	if fx != null:
		fx.call("settle")
		if lift_s >= 0.0:
			fx.call("_set_lift", lift_s)
	var list := em.find_child("ScanFactList", true, false)
	if list != null:
		var lt: Variant = list.get("_land_tween")
		if lt is Tween and (lt as Tween).is_valid():
			(lt as Tween).kill()
		list.call("_set_land_k", 1.0)
	(em.get_node("StandoutTimer") as Timer).stop()
	if standout:
		em.call("_show_standout")
		var st: Variant = em.get("_standout_tween")
		if st is Tween and (st as Tween).is_valid():
			(st as Tween).custom_step(1.0)


func _shot_analysis_moment(facts: int, lift_s: float, standout: bool) -> bool:
	_stop_feeding()
	await _analysis_at(facts, lift_s, standout)
	await _settle(0.4)
	return true


func _grab_cell(sheet: Image, index: int, cell: Vector2i) -> bool:
	await _wait_frames(3)
	_draw_now()
	var frame := root.get_texture().get_image()
	if frame == null or frame.is_empty():
		_notes.append("frame %d could not be read" % index)
		return false
	frame.convert(Image.FORMAT_RGBA8)
	frame.resize(cell.x, cell.y, Image.INTERPOLATE_LANCZOS)
	sheet.blit_rect(frame, Rect2i(Vector2i.ZERO, cell), Vector2i((index % SHEET_COLS) * cell.x, int(index / float(SHEET_COLS)) * cell.y))
	return true


func _shot_analysis_sheet() -> bool:
	## The analysis as a row of moments: the pass, facts landing, the colours leaving the photo,
	## the standout fact.
	_stop_feeding()
	var em := _emergence()
	var cell := Vector2i(int(root.size.x / 2.0), int(root.size.y / 2.0))
	var sheet := Image.create(cell.x * SHEET_COLS, cell.y * 2, false, Image.FORMAT_RGBA8)
	# [facts shown, seconds into the lift (under 0: landed), standout shown]
	var moments: Array = [[0, -1.0, false], [1, -1.0, false], [3, -1.0, false], [4, 0.08, false], [4, 0.22, false], [4, 0.40, false], [8, -1.0, false], [11, -1.0, true]]
	for i in range(moments.size()):
		var m: Array = moments[i]
		await _analysis_at(int(m[0]), float(m[1]), bool(m[2]))
		if int(m[0]) == 0:
			em.call("_stop_scan_pass")
			em.call("_set_scan_pass", 0.62)
		if not await _grab_cell(sheet, i, cell):
			return false
	_sheet = sheet
	_notes.append("%d moments of the analysis" % moments.size())
	return true


func _shot_handoff_sheet() -> bool:
	## The photo flowing into the reveal: the last frame of the analysis, then the first second
	## of the reveal of a common creature, which is the shortest build-up there is.
	_stop_feeding()
	var em := _emergence()
	var bps: Array = _main.get("golden_blueprints")
	if bps.is_empty():
		_notes.append("no sample creature")
		return false
	var bp: Dictionary = (bps[0] as Dictionary).duplicate(true)
	var tax: Dictionary = bp.get("taxonomy", {})
	tax["rarity_tier"] = "common"
	bp["taxonomy"] = tax
	var cell := Vector2i(int(root.size.x / 2.0), int(root.size.y / 2.0))
	var sheet := Image.create(cell.x * SHEET_COLS, cell.y * 2, false, Image.FORMAT_RGBA8)
	await _analysis_at(11, -1.0, true)
	if not await _grab_cell(sheet, 0, cell):
		return false
	var times: Array = [0.06, 0.14, 0.22, 0.30, 0.38, 0.55, 0.75]
	for i in range(times.size()):
		em.call("set_preview_state", bp, float(times[i]) / float(em.call("get_reveal_duration")) if i > 0 else 0.0)
		if i == 0:
			em.call("set_preview_state", bp, float(times[0]) / float(em.call("get_reveal_duration")))
		if not await _grab_cell(sheet, i + 1, cell):
			return false
	_sheet = sheet
	_notes.append("the hand-off at 0.06 0.14 0.22 0.30 0.38 0.55 0.75 s into a common reveal")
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


# ----------------------------------------------------------------------------------------------
# One real scan, start to finish
# ----------------------------------------------------------------------------------------------

func _live_save_path() -> String:
	return "user://scan_live_run_save.json"


func _boot_live_game(packed: PackedScene) -> void:
	## Builds the game on the live run's own save, so the player's save is never touched. The
	## override stays set until the game has run its _ready (which waits for the first frame
	## when this is called before the tree is running).
	var cls: Variant = load("res://scenes/main_controller.gd")
	cls.save_path_override = _live_save_path()
	_main = packed.instantiate()
	root.add_child(_main)
	while not _main.is_node_ready():
		await process_frame
	cls.save_path_override = ""


func _live_note(ok: bool, what: String) -> void:
	print("[SCAN-LIVE] %s %s" % ["OK  " if ok else "FAIL", what])
	_results.append({"id": "check", "status": "ok" if ok else "fail", "note": what})
	if not ok:
		_exit_code = 1


func _live_shot(shot: String) -> void:
	await process_frame
	_draw_now()
	_live_n += 1
	var img := root.get_texture().get_image()
	var path := _out_dir.path_join("live_%02d_%s.png" % [_live_n, shot])
	if img == null or img.is_empty() or img.save_png(path) != OK:
		_live_note(false, "shot %s could not be saved" % shot)
		return
	_results.append({"id": "live_" + shot, "status": "ok", "path": path})
	print("[SCAN-LIVE] shot %s" % path.get_file())


func _live_lead_id() -> String:
	var bps: Array = _main.get("golden_blueprints")
	return String((bps[0] as Dictionary).get("specimen_id", "")) if not bps.is_empty() else ""


func _run_live(packed: PackedScene) -> void:
	var gw := OS.get_environment("SCANMON_GATEWAY_URL").strip_edges()
	if gw.is_empty():
		print("[SCAN-LIVE] FATAL: set SCANMON_GATEWAY_URL and SCANMON_LAN_TOKEN to the running server")
		quit(2)
		return
	_jobs = []
	for p in [_live_save_path(), "%s_creatures.json" % _live_save_path().get_basename()]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	var bridge: Node = _main.get("platform_bridge")
	var em := _emergence()
	var state: Dictionary = {"t0": 0, "sent": false, "stages": [], "beats": [], "queue": [], "reply": {}, "failure": "", "object": "?"}
	bridge.connect("scan_seen", func(seen: Dictionary) -> void: state["object"] = String(seen.get("object_label", "?")))
	bridge.connect("scan_progress", func(job: Dictionary) -> void:
		var st := String(job.get("stage", ""))
		var stages: Array = state["stages"]
		if not st.is_empty() and (stages.is_empty() or String(stages[stages.size() - 1]) != st):
			stages.append(st)
			print("[SCAN-LIVE] %6.1f s  server stage: %s" % [(Time.get_ticks_msec() - int(state["t0"])) / 1000.0, st])
			(state["queue"] as Array).append({"shot": "wait_" + st, "due": Time.get_ticks_msec() + 250}))
	bridge.connect("gateway_scan_completed", func(r: Dictionary) -> void: state["reply"] = r)
	bridge.connect("gateway_scan_failed", func(msg: String) -> void: state["failure"] = msg)
	em.connect("reveal_beat", func(id: String, _info: Dictionary) -> void:
		(state["beats"] as Array).append(id)
		if id != "stat" and id != "move":
			print("[SCAN-LIVE] %6.1f s  reveal beat: %s" % [(Time.get_ticks_msec() - int(state["t0"])) / 1000.0, id])
			(state["queue"] as Array).append({"shot": "reveal_" + id, "due": Time.get_ticks_msec() + LIVE_BEAT_SHOT_DELAY_MSEC}))

	# Join the room, as a player would from the lobby.
	var room: Node = _main.get("room_client")
	(_main.get("room_coord") as RefCounted).call("on_join_room_requested", gw, _live_room, _live_name)
	var join_deadline := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < join_deadline and not bool(room.call("is_connected_to_room")):
		await process_frame
	_live_note(bool(room.call("is_connected_to_room")), "joined room %s on the server as %s" % [_live_room, _live_name])

	# The camera, one press of the shutter, and the game sends the photo on its own.
	var scan := _open_scan_clean()
	var idx := _ensure_feed()
	scan.call("enter_camera_mode", idx)
	_feeding = true
	await _settle(1.0)
	await _live_shot("camera")
	scan.connect("camera_photo_scan_requested", func(_img: Image) -> void:
		state["sent"] = true
		state["t0"] = Time.get_ticks_msec())
	_live_note(bool(scan.call("take_photo")), "one press of the shutter froze the camera picture")
	await _settle(0.4)
	await _live_shot("review")

	var deadline := Time.get_ticks_msec() + LIVE_TIMEOUT_MSEC
	var facts_shot := false
	while Time.get_ticks_msec() < deadline and String(state["failure"]).is_empty() and not (state["beats"] as Array).has("done"):
		await process_frame
		var queue: Array = state["queue"]
		while not queue.is_empty() and Time.get_ticks_msec() >= int((queue[0] as Dictionary)["due"]):
			await _live_shot(String((queue.pop_front() as Dictionary)["shot"]))
		var facts: Array = em.call("get_facts")
		if not facts_shot and not facts.is_empty() and int(em.call("get_facts_shown")) >= facts.size():
			facts_shot = true
			print("[SCAN-LIVE] %6.1f s  all %d facts on screen" % [(Time.get_ticks_msec() - int(state["t0"])) / 1000.0, facts.size()])
			await _live_shot("facts")
	_stop_feeding()
	if not String(state["failure"]).is_empty():
		await _settle(0.6)
		await _live_shot("failed")
		_live_note(false, "the scan failed: %s" % String(state["failure"]))
		_finish()
		return
	_live_note(bool(state["sent"]), "the game sent the photo on its own after the review hold")
	_live_note((state["beats"] as Array).has("done"), "the reveal played to its end (%s)" % ", ".join(PackedStringArray(state["beats"] as Array)))
	await _settle(0.8)
	await _live_shot("reveal_end")
	var reply: Dictionary = state["reply"]
	var bp: Dictionary = reply.get("blueprint", {})
	var sid: String = String(bp.get("specimen_id", ""))
	var reply_file := FileAccess.open(_out_dir.path_join("live_reply.json"), FileAccess.WRITE)
	if reply_file != null:
		reply_file.store_string(JSON.stringify(reply, "  "))
		reply_file.close()
	var store: RefCounted = _main.get("progression_store")
	var creatures_path := "%s_creatures.json" % _live_save_path().get_basename()
	_live_note(bool(_main.get("scan_persistence_enabled")) and String(store.get("save_path")) == _live_save_path(), "the game keeps its scans in the live run's own save (%s)" % String(store.get("save_path")))
	_live_note(FileAccess.file_exists(creatures_path) and FileAccess.get_file_as_string(creatures_path).contains(sid), "the creature was saved before the player took it (%d kept)" % (store.call("get_scanned_creatures") as Array).size())
	var stages_seen: Array = state["stages"]
	_live_note(stages_seen.size() >= 2 and String(stages_seen[stages_seen.size() - 1]) == "done", "the server reported its stages: %s (cache hit: %s)" % [", ".join(PackedStringArray(stages_seen)), str(reply.get("cache_hit", false))])
	_live_note(not sid.is_empty(), "the server made %s (%s, %s, first discovery: %s, object read as: %s)" % [String(bp.get("display_name", "?")), String((bp.get("taxonomy", {}) as Dictionary).get("rarity_tier", "?")), String(bp.get("species_id", "?")), str(reply.get("first_discovery", false)), String(state["object"])])
	_live_note(facts_shot, "the facts read off the photo were shown before the creature")

	# Into the world.
	em.call("enter_world")
	await _settle(2.5)
	await _live_shot("world")
	_live_note(String(_main.get("current_ui_screen")) == "PLAY", "Enter the world lands in the world (%s)" % String(_main.get("current_ui_screen")))
	_live_note(not sid.is_empty() and _live_lead_id() == sid, "the scanned creature leads the roster")
	var saved_text := FileAccess.get_file_as_string(creatures_path)
	_live_note(not sid.is_empty() and saved_text.contains(sid), "the creature is in the save file (%d bytes)" % saved_text.length())

	# A restart: the game is torn down and built again on the same save.
	_scan().call("show_sample", 0)
	if _feed != null:
		CameraServer.remove_feed(_feed)
		_feed = null
	root.remove_child(_main)
	_main.free()
	await _wait_frames(6)
	await _boot_live_game(packed)
	_main.set_process_unhandled_input(false)
	await _wait_frames(8)
	await _apply_resolution(root.size)
	_main.call("set_ui_screen", "PLAY", false)
	(_main.get("player") as Node).call("recenter_camera_behind_character")
	await _settle(2.5)
	await _live_shot("world_after_restart")
	_live_note(not sid.is_empty() and _live_lead_id() == sid, "after a restart the creature is still there, leading the roster")
	for p in [_live_save_path(), "%s_creatures.json" % _live_save_path().get_basename()]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	_finish()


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


func _shot_sheet(sid: String) -> bool:
	## A contact sheet: the reveal held at a list of moments, each drawn and laid into one picture.
	_stop_feeding()
	var spec: Dictionary = SHEETS[sid]
	var em := _emergence()
	var bps: Array = _main.get("golden_blueprints")
	if bps.is_empty():
		_notes.append("no sample creature")
		return false
	var bp: Dictionary = (bps[mini(int(spec["bp"]), bps.size() - 1)] as Dictionary).duplicate(true)
	var tax: Dictionary = bp.get("taxonomy", {})
	tax["rarity_tier"] = String(spec["tier"])
	bp["taxonomy"] = tax
	var meta: Dictionary = {"is_first_discovery": true, "first_discoverer_name": "Glendon"} if bool(spec["first"]) else {}
	em.call("set_preview_state", bp, 0.0, 1.65, meta)
	_main.call("set_ui_screen", "EMERGENCE", false)
	await _settle(0.5)
	var total: float = float(em.call("get_reveal_duration"))
	var moments: Array = spec["at"]
	var cell := Vector2i(int(root.size.x / 2.0), int(root.size.y / 2.0))
	var rows: int = int(ceil(float(moments.size()) / float(SHEET_COLS)))
	var sheet := Image.create(cell.x * SHEET_COLS, cell.y * rows, false, Image.FORMAT_RGBA8)
	for i in range(moments.size()):
		var m: Array = moments[i]
		var at: float = float(em.call("get_beat_start", int(m[0]))) + float(m[1])
		em.call("set_preview_state", bp, at / total, 1.65, meta)
		await _wait_frames(3)
		_draw_now()
		var frame := root.get_texture().get_image()
		if frame == null or frame.is_empty():
			_notes.append("frame %d could not be read" % i)
			return false
		frame.convert(Image.FORMAT_RGBA8)
		frame.resize(cell.x, cell.y, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(frame, Rect2i(Vector2i.ZERO, cell), Vector2i((i % SHEET_COLS) * cell.x, int(i / float(SHEET_COLS)) * cell.y))
	_sheet = sheet
	_notes.append("%d moments of %s, %s%s" % [moments.size(), String(bp.get("display_name", "?")), String(spec["tier"]), ", new species" if bool(spec["first"]) else ""])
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
	# A live run moves the mug a little each time, so the server cannot answer from its cache of
	# an earlier identical picture and has to look again.
	var cx := w * 0.5 + (float(int(Time.get_unix_time_from_system()) % 41) - 20.0 if _live else 0.0)
	var cy := h * 0.54
	for y in range(h):
		for x in range(w):
			var dx := (float(x) - cx) / 150.0
			var dy := (float(y) - cy) / 190.0
			var body: bool = absf(dx) <= 1.0 and absf(dy) <= 1.0
			var hx := (float(x) - (cx + 185.0)) / 70.0
			var hy := (float(y) - cy) / 95.0
			var ring := hx * hx + hy * hy
			if _live_object == "ball":
				# A tennis ball: a lit yellow-green sphere with two pale seams.
				var bx := float(x) - cx
				var by := float(y) - cy
				var dist := sqrt(bx * bx + by * by)
				if dist <= 175.0:
					var lit := 0.62 + 0.38 * clampf(1.0 - Vector2(bx + 60.0, by + 70.0).length() / 260.0, 0.0, 1.0)
					var seam_l := absf(Vector2(bx + 255.0, by).length() - 215.0) < 5.0
					var seam_r := absf(Vector2(bx - 255.0, by).length() - 215.0) < 5.0
					img.set_pixel(x, y, Color(0.93, 0.93, 0.86) * lit if (seam_l or seam_r) else Color(0.78, 0.86, 0.16) * lit)
				elif by > 150.0 and absf(bx) < 190.0 - (by - 150.0) * 2.4:
					img.set_pixel(x, y, Color(0.36, 0.32, 0.28))
			elif body:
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
	if _sheet != null:
		img = _sheet
		_sheet = null
	elif img != null and not img.is_empty() and (img.get_width() != res.x or img.get_height() != res.y):
		_notes.append("image is %dx%d" % [img.get_width(), img.get_height()])
	if img == null or img.is_empty():
		_record(job, "fail", "", "viewport returned no image")
		return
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
	print("[SCAN-CAP] DONE: %d of %d captures, exit %d, out %s" % [_results.filter(func(r: Dictionary) -> bool: return String(r["status"]) == "ok" and String(r["id"]) != "check").size(), _live_n if _live else _jobs.size(), _exit_code, _out_dir])
	quit(_exit_code)
