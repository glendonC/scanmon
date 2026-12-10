extends SceneTree
## SCANMON unified UI capture suite (contract C5, owner: lane qa).
##
## Every shot is independent: it resets the game to a clean NYC noon baseline, builds its own state
## through public methods, and is captured at each requested resolution. File name:
##   <nn>_<shot id>_<width>x<height>.png      (nn = position in SHOT_IDS, stable under --only)
## A `manifest.json` in the out dir records, per capture: status, notes (renamed or missing hooks),
## and the Play HUD zone rects with zone-law violations when `get_play_hud_zone_rects()` exists (C2).
##
## Run with the real GPU (never --headless), one Godot process at a time:
##   /opt/homebrew/bin/godot --rendering-driver metal --path client/godot-app \
## --script ../../tools/visual-qa/capture_unified_ui.gd \
##     -- --out <abs dir> --only <id,id,...> --res 1280x800,1720x720
##
## Arguments (all optional, after the `--` separator):
## --out <abs dir> default: <repo>/outputs/visual-qa/
##   --only <ids>        comma separated shot ids from SHOT_IDS; default: all
##   --res <list>        comma separated WxH; default: 1280x800,1720x720
##   --strict-zones      a zone-law violation (C2) fails the shot
##   --list              print the shot ids and exit
##
## Exit code: 0 when every requested capture was written, 1 when any was skipped or failed,
## 2 on bad arguments. A hook renamed by another lane skips that one shot with a SKIP line that
## names the missing method; it never aborts the run.
##
## Shot ids:
##   title                      Title screen over the live 3D world
##   play_hud_idle              Play HUD, nothing happening, open plaza
##   play_hud_interact          Play HUD beside Maya: the single [F] cue plus Lumi's line
##   play_hud_alert             Play HUD with exactly one alert (PvP duel invite)
##   nav_overlay                [TAB] navigation overlay (Nav Mode)
##   dialogue_dof               Maya dialogue: 3D focus pull with depth of field
##   atlas_world                World Atlas, NYC focused
##   atlas_city_focus           World Atlas, Asia tab, Tokyo focused
##   tactical_map               Local tactical map, fountain pin selected
##   boss_raid                  Kaiju boss raid HUD at sunset
##   combat_vfx                 3v3 combat with ability VFX, popups and combo
##   fireteam_lobby             Fireteam panel inside the [TAB] overlay (social tab)
##   fireteam_lobby_standalone  Standalone room lobby overlay
##   studio_inspection          3D Studio inspection, overview tab
##   studio_moves               3D Studio inspection, abilities tab
##   studio_anatomy             3D Studio inspection, anatomy tab
##   studio_dex                 3D Studio inspection, index tab
##   scan_studio                Optical Scan Studio
##   emergence                  Emergence reveal, frozen mid-way
##   species_atlas              Species Atlas constellation
##   photo_mode                 Photo Mode overlay
##   trainer_creator            Trainer Creator
##   play_tokyo                 Tokyo Shibuya play at sunset
##   play_london                London Soho play at twilight
##   play_seoul                 Seoul Hongdae play at sunset
##   touch_controls             Mobile touch controls preview over play

const SHOT_IDS: Array[String] = [
	"title",
	"play_hud_idle",
	"play_hud_interact",
	"play_hud_alert",
	"nav_overlay",
	"dialogue_dof",
	"atlas_world",
	"atlas_city_focus",
	"tactical_map",
	"boss_raid",
	"combat_vfx",
	"fireteam_lobby",
	"fireteam_lobby_standalone",
	"studio_inspection",
	"studio_moves",
	"studio_anatomy",
	"studio_dex",
	"scan_studio",
	"emergence",
	"species_atlas",
	"photo_mode",
	"trainer_creator",
	"play_tokyo",
	"play_london",
	"play_seoul",
	"touch_controls",
]

const DEFAULT_RES: String = "1280x800,1720x720"
const DEFAULT_OUT_REL: String = "res://../../outputs/visual-qa/unified"
const MAIN_SCENE: String = "res://scenes/main.tscn"
const PORTRAIT_RENDERER: String = "res://creatures/creature_portrait_renderer.gd"
const CITY_NYC: String = "nyc_manhattan_lower"
const MAYA_ID: String = "trainer_maya"
const WATCHDOG_MSEC: int = 75000
const ZONE_KEYS: Array[String] = ["top_left", "top_center", "bottom_left", "bottom_center", "bottom_right", "world"]
const MIN_DOCK_LUMI_GAP_PX: float = 24.0
## Zone keys only the touch layer reports (its city plate sits top right, outside the HUD budget).
const TOUCH_EXTRA_KEYS: Array[String] = ["top_right"]
const RAID_CAMERA_TILT_RAD: float = 0.27
# Same copy the game shows on the first PLAY (main_controller.set_ui_screen); keep the two in step.
const WELCOME_WHISPER: String = "Every command lives here. Map [M], Scanner [C], Party [R]."

var _main: Node = null
var _cam: Camera3D = null
var _out_dir: String = ""
var _strict_zones: bool = false
var _jobs: Array[Dictionary] = []
var _job_idx: int = -1
var _job_token: int = 0
var _job_started_msec: int = 0
var _results: Array[Dictionary] = []
var _notes: PackedStringArray = PackedStringArray()
var _fatal: PackedStringArray = PackedStringArray()
var _spawn_pos: Vector3 = Vector3(0.0, 0.05, 12.0)
var _spawn_yaw: float = PI
var _spawn_cam_yaw: float = 0.0
var _running: bool = false
var _exit_code: int = 0


# ----------------------------------------------------------------------------------------------
# Boot, arguments, job queue
# ----------------------------------------------------------------------------------------------

func _initialize() -> void:
	var args := _parse_args(OS.get_cmdline_user_args())
	if args.has("error"):
		push_error("capture_unified: %s" % String(args["error"]))
		print("[UNIFIED] BAD ARGS: %s" % String(args["error"]))
		quit(2)
		return
	if bool(args.get("list", false)):
		for sid in SHOT_IDS:
			print(sid)
		quit(0)
		return

	_out_dir = String(args["out"])
	_strict_zones = bool(args.get("strict_zones", false))
	var mk_err := DirAccess.make_dir_recursive_absolute(_out_dir)
	if mk_err != OK and not DirAccess.dir_exists_absolute(_out_dir):
		print("[UNIFIED] BAD ARGS: cannot create out dir %s (err=%d)" % [_out_dir, mk_err])
		quit(2)
		return

	var res_list: Array = args["res"]
	var only: Array = args["only"]
	for res in res_list:
		for sid in only:
			_jobs.append({"id": String(sid), "res": res as Vector2i})

	# Captures run silent.
	AudioServer.set_bus_mute(0, true)
	_run_suite()


func _parse_args(argv: PackedStringArray) -> Dictionary:
	var out := {
		"out": ProjectSettings.globalize_path(DEFAULT_OUT_REL).simplify_path(),
		"only": SHOT_IDS.duplicate(),
		"res": _parse_res_list(DEFAULT_RES),
	}
	var i := 0
	while i < argv.size():
		var a := String(argv[i])
		match a:
			"--list":
				out["list"] = true
			"--strict-zones":
				out["strict_zones"] = true
			"--out", "--only", "--res":
				if i + 1 >= argv.size():
					return {"error": "%s needs a value" % a}
				var v := String(argv[i + 1]).strip_edges()
				i += 1
				if a == "--out":
					if not v.is_absolute_path():
						return {"error": "--out must be an absolute path, got '%s'" % v}
					out["out"] = v.simplify_path()
				elif a == "--only":
					var ids: Array = []
					for part in v.split(",", false):
						var sid := String(part).strip_edges()
						if not SHOT_IDS.has(sid):
							return {"error": "unknown shot id '%s' (run with --list)" % sid}
						if not ids.has(sid):
							ids.append(sid)
					if ids.is_empty():
						return {"error": "--only got no shot ids"}
					# Keep the canonical order so a partial run matches the full run.
					var ordered: Array = []
					for sid2 in SHOT_IDS:
						if ids.has(sid2):
							ordered.append(sid2)
					out["only"] = ordered
				else:
					var rl := _parse_res_list(v)
					if rl.is_empty():
						return {"error": "--res must look like 1280x800,1720x720, got '%s'" % v}
					out["res"] = rl
			_:
				return {"error": "unknown argument '%s'" % a}
		i += 1
	return out


func _parse_res_list(text: String) -> Array:
	var out: Array = []
	for part in text.split(",", false):
		var wh := String(part).strip_edges().to_lower().split("x", false)
		if wh.size() != 2 or not String(wh[0]).is_valid_int() or not String(wh[1]).is_valid_int():
			return []
		var sz := Vector2i(int(wh[0]), int(wh[1]))
		if sz.x < 320 or sz.y < 240 or sz.x > 7680 or sz.y > 4320:
			return []
		out.append(sz)
	return out


func _process(_delta: float) -> bool:
	# Watchdog: a script error inside a shot coroutine never completes its await. Fail that one
	# capture with a clear line and move on to the next job.
	if _running and _job_idx >= 0 and _job_idx < _jobs.size():
		if Time.get_ticks_msec() - _job_started_msec > WATCHDOG_MSEC:
			var job: Dictionary = _jobs[_job_idx]
			_record(job, "fail", "", "watchdog: no result after %d s (script error in the shot? see log above)" % int(WATCHDOG_MSEC / 1000.0))
			_job_token += 1
			_start_next_job()
	return false


func _run_suite() -> void:
	_running = true
	if not await _boot():
		_exit_code = 1
		_finish()
		return
	_start_next_job()


func _start_next_job() -> void:
	_job_idx += 1
	if _job_idx >= _jobs.size():
		_finish()
		return
	_job_started_msec = Time.get_ticks_msec()
	_run_job(_job_idx, _job_token)


func _run_job(idx: int, token: int) -> void:
	var job: Dictionary = _jobs[idx]
	var sid := String(job["id"])
	var res: Vector2i = job["res"]
	_notes = PackedStringArray()
	_fatal = PackedStringArray()

	await _apply_resolution(res)
	if token != _job_token:
		return
	_reset_all()
	await _wait_frames(2)
	if token != _job_token:
		return

	var ok: bool = await _dispatch_shot(sid)
	if token != _job_token:
		return

	if not _fatal.is_empty():
		_record(job, "skip", "", "missing hook: %s" % ", ".join(_fatal))
	elif not ok:
		_record(job, "skip", "", "shot aborted before capture (script error in the shot, or it could not build its state; see the log above)")
	else:
		await _save_capture(job)
		if token != _job_token:
			return
	_start_next_job()


func _dispatch_shot(sid: String) -> bool:
	match sid:
		"title":
			return await _shot_title()
		"play_hud_idle":
			return await _shot_play_hud_idle()
		"play_hud_interact":
			return await _shot_play_hud_interact()
		"play_hud_alert":
			return await _shot_play_hud_alert()
		"nav_overlay":
			return await _shot_nav_overlay()
		"dialogue_dof":
			return await _shot_dialogue_dof()
		"atlas_world":
			return await _shot_atlas_world()
		"atlas_city_focus":
			return await _shot_atlas_city_focus()
		"tactical_map":
			return await _shot_tactical_map()
		"boss_raid":
			return await _shot_boss_raid()
		"combat_vfx":
			return await _shot_combat_vfx()
		"fireteam_lobby":
			return await _shot_fireteam_lobby()
		"fireteam_lobby_standalone":
			return await _shot_fireteam_lobby_standalone()
		"studio_inspection":
			return await _shot_studio("OVERVIEW")
		"studio_moves":
			return await _shot_studio("ABILITIES")
		"studio_anatomy":
			return await _shot_studio("ANATOMY")
		"studio_dex":
			return await _shot_studio("INDEX")
		"scan_studio":
			return await _shot_scan_studio()
		"emergence":
			return await _shot_emergence()
		"species_atlas":
			return await _shot_species_atlas()
		"photo_mode":
			return await _shot_photo_mode()
		"trainer_creator":
			return await _shot_trainer_creator()
		"play_tokyo":
			return await _shot_city("tokyo_shibuya", "sunset", "star_charm", Vector3(2.0, 0.05, 8.0), "Welcome to Shibuya. Look for Jihanki Rex.", "TAB", "excited")
		"play_london":
			return await _shot_city("london_soho", "twilight", "vinyl_mech", Vector3(2.0, 0.12, 9.0), "Soho rain boosts Electric chains.", "M", "calm")
		"play_seoul":
			return await _shot_city("seoul_hongdae", "sunset", "clover_sprite", Vector3(2.0, 0.12, 9.0), "The Hongdae busker stage is humming.", "TAB", "proud")
		"touch_controls":
			return await _shot_touch_controls()
	_fatal.append("no builder for shot '%s'" % sid)
	return false


func _boot() -> bool:
	var first_res: Vector2i = _jobs[0]["res"] if not _jobs.is_empty() else Vector2i(1280, 800)
	DisplayServer.window_set_size(first_res)
	root.size = first_res
	root.content_scale_size = first_res

	var packed := ResourceLoader.load(MAIN_SCENE) as PackedScene
	if packed == null:
		print("[UNIFIED] FATAL: cannot load %s" % MAIN_SCENE)
		return false
	_main = packed.instantiate()
	if _main == null:
		print("[UNIFIED] FATAL: cannot instantiate %s" % MAIN_SCENE)
		return false
	root.add_child(_main)
	_main.set_process_unhandled_input(false)

	_cam = Camera3D.new()
	_cam.name = "UnifiedAuditShowcaseCam"
	_cam.fov = 46.0
	_cam.far = 1600.0
	root.add_child(_cam)

	await _wait_frames(8)

	var p: Node3D = _m("player") as Node3D
	if p != null:
		_spawn_pos = p.global_position
		if "_facing_yaw" in p:
			_spawn_yaw = float(p.get("_facing_yaw"))
		if "_cam_yaw" in p:
			_spawn_cam_yaw = float(p.get("_cam_yaw"))

	# Warm creature portraits so roster chips and codex tiles are not caught mid-bake.
	var pr: Variant = ResourceLoader.load(PORTRAIT_RENDERER) if ResourceLoader.exists(PORTRAIT_RENDERER) else null
	if pr != null and _script_has_static(pr, "warm_portraits_for_blueprints"):
		var bps: Variant = _main.get("golden_blueprints")
		if bps is Array and not (bps as Array).is_empty():
			pr.call("warm_portraits_for_blueprints", bps, 96)
		var insp := _m("inspection_screen")
		if insp != null and "_discovered_catalog" in insp:
			var disc: Variant = insp.get("_discovered_catalog")
			if disc is Array and not (disc as Array).is_empty():
				pr.call("warm_portraits_for_blueprints", disc, 96)
		if _script_has_static(pr, "has_pending_bakes"):
			var budget := 240
			while budget > 0 and bool(pr.call("has_pending_bakes")):
				budget -= 1
				await process_frame
	await _wait_frames(8)
	print("[UNIFIED] boot ok: %d captures queued into %s" % [_jobs.size(), _out_dir])
	return true


func _finish() -> void:
	_running = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var ok_n := 0
	var bad: PackedStringArray = PackedStringArray()
	for r in _results:
		if String(r["status"]) == "ok":
			ok_n += 1
		else:
			bad.append("%s@%s (%s: %s)" % [r["id"], r["res"], r["status"], r["reason"]])
	if _results.size() < _jobs.size():
		for j in range(_results.size(), _jobs.size()):
			bad.append("%s@%s (never ran)" % [_jobs[j]["id"], _res_str(_jobs[j]["res"])])
	_write_manifest()
	if not bad.is_empty():
		_exit_code = 1
	print("[UNIFIED] DONE: %d of %d captures written to %s" % [ok_n, _jobs.size(), _out_dir])
	for b in bad:
		print("[UNIFIED] NOT CAPTURED: %s" % b)
	print("[UNIFIED] EXIT %d" % _exit_code)
	quit(_exit_code)


# ----------------------------------------------------------------------------------------------
# Guarded access helpers: nothing below may hard-depend on another lane's internals
# ----------------------------------------------------------------------------------------------

func _m(prop: String) -> Node:
	## A member node of main_controller, or null when it is gone or renamed.
	if _main == null or not (prop in _main):
		return null
	var v: Variant = _main.get(prop)
	if v is Node and is_instance_valid(v):
		return v as Node
	return null


func _has(obj: Variant, method: String) -> bool:
	return obj != null and obj is Object and is_instance_valid(obj) and (obj as Object).has_method(method)


func _label(obj: Variant) -> String:
	if obj == null or not (obj is Object) or not is_instance_valid(obj):
		return "<null>"
	if obj is Node:
		return String((obj as Node).name)
	return (obj as Object).get_class()


func _opt(obj: Variant, method: String, args: Array = []) -> Variant:
	## Optional hook: silently does nothing when absent.
	if not _has(obj, method):
		return null
	return (obj as Object).callv(method, args)


func _try(obj: Variant, method: String, args: Array = []) -> Variant:
	## Expected hook: absent means the shot still runs but the manifest records the gap.
	if not _has(obj, method):
		_note("missing %s.%s()" % [_label(obj), method])
		return null
	return (obj as Object).callv(method, args)


func _req(obj: Variant, method: String, args: Array = []) -> Variant:
	## Required hook: absent means this one shot is skipped with a clear message.
	if not _has(obj, method):
		var msg := "%s.%s()" % [_label(obj), method]
		if not _fatal.has(msg):
			_fatal.append(msg)
		return null
	return (obj as Object).callv(method, args)


func _set_prop(obj: Variant, prop: String, value: Variant) -> bool:
	if obj == null or not (obj is Object) or not is_instance_valid(obj) or not (prop in obj):
		_note("missing %s.%s" % [_label(obj), prop])
		return false
	(obj as Object).set(prop, value)
	return true


func _is_shown(node: Variant) -> bool:
	if node == null or not (node is Object) or not is_instance_valid(node):
		return false
	if node is CanvasItem:
		return (node as CanvasItem).is_visible_in_tree()
	if node is CanvasLayer:
		return (node as CanvasLayer).visible
	if "visible" in node:
		return bool((node as Object).get("visible"))
	return true


func _note(msg: String) -> void:
	if not _notes.has(msg):
		_notes.append(msg)


func _script_has_static(scr: Variant, method: String) -> bool:
	if not (scr is Script):
		return false
	for mi in (scr as Script).get_script_method_list():
		if String(mi.get("name", "")) == method:
			return true
	return false


func _wait_frames(n: int) -> void:
	for _i in range(maxi(1, n)):
		await process_frame


func _settle(seconds: float, min_frames: int = 8) -> void:
	## Waits real time (tweens, typewriters, camera springs are time based) and a minimum of frames.
	var t0 := Time.get_ticks_msec()
	var n := 0
	while n < min_frames or (Time.get_ticks_msec() - t0) < int(seconds * 1000.0):
		await process_frame
		n += 1


func _res_str(sz: Vector2i) -> String:
	return "%dx%d" % [sz.x, sz.y]


# ----------------------------------------------------------------------------------------------
# Resolution, reset, cameras, placement
# ----------------------------------------------------------------------------------------------

func _apply_resolution(sz: Vector2i) -> void:
	if root.size != sz or root.content_scale_size != sz:
		DisplayServer.window_set_size(sz)
		root.size = sz
		root.content_scale_size = sz
		await _wait_frames(2)
	# Layout hooks the game runs on a real window resize. All optional.
	_opt(_main, "_sync_screen_flow_size")
	_opt(_m("hud"), "_sync_ultrawide_margins")
	_opt(_m("map_intro_screen"), "_sync_ultrawide_map_layout")
	_opt(_m("title_screen"), "_on_viewport_size_changed")


func _reset_all() -> void:
	## Returns the game to a clean NYC noon baseline so every shot is independent of the last.
	var dlg := _m("npc_dialogue_overlay")
	if _has(dlg, "is_open") and bool(dlg.call("is_open")):
		_opt(dlg, "close_dialogue")
	_release_maya()
	if "photo_mode_active" in _main and bool(_main.get("photo_mode_active")):
		_set_photo_mode(false)
	var tree := _m("species_tree_overlay")
	if _has(tree, "is_open") and bool(tree.call("is_open")):
		_opt(tree, "close_atlas")
	var director := _m("director_overlay")
	if _has(director, "is_open") and bool(director.call("is_open")):
		_opt(_main, "close_director")
	var lobby := _m("room_lobby_overlay")
	if _is_shown(lobby):
		_opt(lobby, "close_overlay")
		lobby.set("visible", false)
	var boss := _m("coop_boss")
	if _has(boss, "is_boss_active") and bool(boss.call("is_boss_active")):
		_opt(boss, "despawn_boss")
	var touch := _m("mobile_touch_controls")
	_opt(touch, "set_raid_active", [false])
	_opt(touch, "set_force_visible", [false])
	_opt(_m("player"), "set_touch_controls_active", [false])
	_opt(_m("player"), "set_lock_on_target", [null])

	var hud := _m("hud")
	_opt(hud, "set_touch_mode", [false])
	_opt(hud, "clear_priority_banner", [""])
	_opt(hud, "clear_companion_whisper")
	_opt(hud, "hide_interact_prompt")
	_opt(hud, "set_rival_panel_visible", [false])
	_opt(hud, "set_help_sheet_visible", [false])
	_opt(hud, "set_swatch_card_visible", [false])
	_opt(hud, "set_companion_mood", ["calm"])

	var overlay := _m("combat_overlay")
	_opt(overlay, "reset_combat_state")
	_opt(overlay, "clear_interact_focus_target")
	_opt(overlay, "clear_combatant_markers")
	_opt(_main, "clear_tracked_waypoint")
	_opt(_m("rival"), "set_peaceful_habitat_mode", [true])
	_opt(_m("optical_companion_3d"), "set_mood", ["calm"])

	if "active_city_id" in _main and String(_main.get("active_city_id")) != CITY_NYC:
		_opt(_main, "switch_active_city", [CITY_NYC])
	_opt(_main, "apply_time_of_day", ["noon"])
	_opt(_main, "set_companion_form", ["halftone_bust"])
	_use_player_camera()


func _use_player_camera() -> void:
	if _cam != null:
		_cam.current = false
	var p := _m("player")
	var pcam: Variant = _opt(p, "get_camera")
	if pcam is Camera3D and is_instance_valid(pcam):
		(pcam as Camera3D).current = true
		_opt(_m("combat_overlay"), "set_camera", [pcam])
		_opt(_m("vfx_pool"), "set_camera", [pcam])


func _use_showcase_camera(pos: Vector3, target: Vector3, fov: float = 46.0) -> void:
	_cam.fov = fov
	_cam.position = pos
	_cam.look_at(target, Vector3.UP)
	_cam.current = true
	_opt(_m("combat_overlay"), "set_camera", [_cam])
	_opt(_m("vfx_pool"), "set_camera", [_cam])


func _enter_play() -> void:
	_req(_main, "set_ui_screen", ["PLAY", false])
	var hud := _m("hud")
	if hud == null:
		_fatal.append("main_controller.hud")
	# No live input during a capture: keeps the camera deterministic and the mouse free.
	_opt(_m("player"), "set_controls_active", [false])
	# The first PLAY entry fires the welcome whisper; each shot decides its own whisper.
	_opt(hud, "clear_companion_whisper")


func _yaw_toward(from: Vector3, to: Vector3) -> float:
	return atan2(to.x - from.x, to.z - from.z)


func _place_player(pos: Vector3, yaw: float, deployed: int = 1) -> void:
	var p: Node3D = _m("player") as Node3D
	if p == null:
		_fatal.append("main_controller.player")
		return
	p.global_position = pos
	if "velocity" in p:
		p.set("velocity", Vector3.ZERO)
	_set_prop(p, "_facing_yaw", yaw)
	_try(_main, "_relocate_trainer_and_squad", [pos, yaw])
	_try(_m("squad_ai"), "set_deployed_count", [deployed, pos, yaw])
	_try(p, "recenter_camera_behind_character")
	_use_player_camera()


func _maya_pos() -> Vector3:
	var t := _m("npc_trainers")
	if t != null and "trainers" in t:
		var arr: Variant = t.get("trainers")
		if arr is Array:
			for tr in (arr as Array):
				if tr is Dictionary and String((tr as Dictionary).get("id", "")) == MAYA_ID:
					return (tr as Dictionary).get("pos", Vector3(2.2, 0.05, -8.0)) as Vector3
			if not (arr as Array).is_empty() and (arr as Array)[0] is Dictionary:
				return ((arr as Array)[0] as Dictionary).get("pos", Vector3(2.2, 0.05, -8.0)) as Vector3
	_note("maya position unavailable, using the authored default")
	return Vector3(2.2, 0.05, -8.0)


func _freeze_maya(look_at_pos: Vector3) -> Vector3:
	var res: Variant = _try(_m("npc_trainers"), "set_trainer_dialogue_focus", [MAYA_ID, true, look_at_pos])
	if res is Vector3 and (res as Vector3) != Vector3.ZERO:
		return res as Vector3
	return _maya_pos()


func _release_maya() -> void:
	_opt(_m("npc_trainers"), "set_trainer_dialogue_focus", [MAYA_ID, false])
	var p := _m("player")
	if _has(p, "is_interaction_focus_active") and bool(p.call("is_interaction_focus_active")):
		_opt(p, "set_interaction_focus_instant_for_test", [false])
	elif _has(p, "get_interaction_focus_blend") and float(p.call("get_interaction_focus_blend")) > 0.001:
		_opt(p, "set_interaction_focus_instant_for_test", [false])


func _open_plaza_spot() -> Vector3:
	## An open Washington Square spot with no trainer or curiosity prop in interact range.
	var candidates: Array[Vector3] = [
		Vector3(0.0, 0.05, 10.5), Vector3(3.0, 0.05, 10.5), Vector3(-3.0, 0.05, 10.5),
		Vector3(6.0, 0.05, 9.0), Vector3(-6.0, 0.05, 9.0), Vector3(0.0, 0.05, 14.0),
	]
	var trainers := _m("npc_trainers")
	var props := _m("city_curiosity_props")
	for c in candidates:
		var near_t: Variant = _opt(trainers, "get_nearest_interactable_trainer", [c, 9.4])
		var near_p: Variant = _opt(props, "get_nearest_prop", [c, 5.0])
		var t_clear: bool = not (near_t is Dictionary) or (near_t as Dictionary).is_empty()
		var p_clear: bool = not (near_p is Dictionary) or (near_p as Dictionary).is_empty()
		if t_clear and p_clear:
			return c
	_note("no interact-free plaza spot found, idle shot may show a focus cue")
	return candidates[0]


func _touch_shot_offset(maya: Vector3) -> Vector3:
	## Player offset from Maya for the touch shot that keeps every other trainer out of the
	## camera's foreground (behind the player, where the chase camera sits).
	var candidates: Array[Vector3] = [
		Vector3(3.2, 0.0, 3.8), Vector3(-3.2, 0.0, 3.8), Vector3(0.0, 0.0, 5.0),
		Vector3(3.8, 0.0, -3.2), Vector3(-3.8, 0.0, -3.2),
	]
	var t := _m("npc_trainers")
	var arr: Array = []
	if t != null and "trainers" in t and t.get("trainers") is Array:
		arr = t.get("trainers") as Array
	for off in candidates:
		var ply := maya + off
		var back := Vector3(off.x, 0.0, off.z).normalized()
		var clear := true
		for tr in arr:
			if not (tr is Dictionary) or String((tr as Dictionary).get("id", "")) == MAYA_ID:
				continue
			var p: Vector3 = (tr as Dictionary).get("pos", Vector3(INF, 0.0, INF)) as Vector3
			for k: float in [0.0, 2.5, 5.0]:
				var probe: Vector3 = ply + back * k
				if Vector2(p.x - probe.x, p.z - probe.z).length() < 4.0:
					clear = false
		if clear:
			return off
	_note("no touch-shot spot keeps other trainers out of the camera foreground")
	return candidates[0]


func _stage_idle_play(deployed: int = 1) -> void:
	_enter_play()
	var spot := _open_plaza_spot()
	_place_player(spot, _yaw_toward(spot, Vector3(0.0, 0.0, -6.0)), deployed)


func _set_photo_mode(enabled: bool) -> void:
	if _has(_main, "_set_photo_mode_active"):
		_main.call("_set_photo_mode_active", enabled)
		return
	var wc: Variant = _main.get("world_coord") if "world_coord" in _main else null
	if _has(wc, "set_photo_mode_active"):
		(wc as Object).call("set_photo_mode_active", enabled)
		return
	if enabled:
		_fatal.append("main_controller._set_photo_mode_active() or world_coord.set_photo_mode_active()")


func _demo_fireteam_peers() -> Array:
	var bps: Array = []
	var raw: Variant = _main.get("golden_blueprints") if "golden_blueprints" in _main else null
	if raw is Array:
		bps = raw
	var bp0: Dictionary = bps[0] if bps.size() > 0 else {}
	var bp1: Dictionary = bps[1] if bps.size() > 1 else bp0
	var bp2: Dictionary = bps[2] if bps.size() > 2 else bp0
	return [
		{
			"player_id": "ply_host", "player_name": "GLENDON",
			"species_name": String(bp0.get("display_name", "Kilnmug")),
			"district": "Washington Square", "is_self": true, "is_host": true, "blueprint": bp0,
		},
		{
			"player_id": "ply_maya", "player_name": "MAYA",
			"species_name": String(bp1.get("display_name", "Voltcoil")),
			"district": "Washington Square", "is_self": false, "is_host": false, "blueprint": bp1,
		},
		{
			"player_id": "ply_ren", "player_name": "REN",
			"species_name": String(bp2.get("display_name", "Plushdamper")),
			"district": "Shibuya Crossing", "is_self": false, "is_host": false, "blueprint": bp2,
		},
	]


# ----------------------------------------------------------------------------------------------
# Shots
# ----------------------------------------------------------------------------------------------

func _shot_title() -> bool:
	var p: Node3D = _m("player") as Node3D
	if p != null:
		p.global_position = _spawn_pos
		_opt(_main, "_relocate_trainer_and_squad", [_spawn_pos, _spawn_yaw])
	_req(_main, "set_ui_screen", ["TITLE", false])
	if _m("title_screen") == null:
		_fatal.append("main_controller.title_screen")
	_use_player_camera()
	# The title slowly orbits the camera; pin the start angle so rounds are comparable.
	if p != null and "_cam_yaw" in p:
		p.set("_cam_yaw", _spawn_cam_yaw)
	await _settle(1.4, 20)
	return true


func _shot_play_hud_idle() -> bool:
	_stage_idle_play(1)
	await _settle(1.6, 30)
	_opt(_m("hud"), "clear_companion_whisper")
	await _wait_frames(6)
	return true


func _shot_play_hud_interact() -> bool:
	_enter_play()
	var maya := _maya_pos()
	var ply := maya + Vector3(3.2, 0.0, 3.8)
	maya = _freeze_maya(ply)
	_place_player(ply, _yaw_toward(ply, maya), 1)
	await _settle(1.4, 30)
	# The live loop should raise its own [F] cue here. If it did not, stage the same target the
	# game would, so the cue is still judged (and the manifest says it was staged).
	var overlay := _m("combat_overlay")
	var cur: Variant = _opt(overlay, "get_interact_focus_target")
	if not (cur is Dictionary) or (cur as Dictionary).is_empty():
		_note("live loop raised no [F] focus target beside Maya, staged one")
		_try(overlay, "set_interact_focus_target", [{
			"id": MAYA_ID, "world_pos": maya, "height_m": 1.68,
			"title": "TALK · MAYA", "subtitle": "QUEST · DUEL", "action_key": "F",
			"accent": Color("#D9141E"),
		}])
	_try(_m("hud"), "show_companion_whisper", [WELCOME_WHISPER, "TAB", "guide", 12.0, "open_director"])
	await _settle(0.9, 20)
	return true


func _shot_play_hud_alert() -> bool:
	_stage_idle_play(1)
	await _settle(1.2, 24)
	# Same copy as the game's PvP invite (scenes/room_multiplayer_coordinator.gd); keep the two in step.
	_req(_m("hud"), "show_priority_banner", [
		"pvp_invite", "pvp", "DUEL CHALLENGE · MAYA",
		"Battle Court 1 v 1",
		"Y", "ACCEPT", "X", "DECLINE", 30.0, {},
	])
	await _settle(1.0, 20)
	return true


func _shot_nav_overlay() -> bool:
	_stage_idle_play(1)
	await _settle(0.8, 16)
	_req(_main, "open_director", ["activities"])
	await _settle(1.2, 24)
	var director := _m("director_overlay")
	if _has(director, "is_open") and not bool(director.call("is_open")):
		_note("open_director() ran but director_overlay.is_open() is false")
	return true


func _shot_dialogue_dof() -> bool:
	_enter_play()
	var maya := _maya_pos()
	var ply := maya + Vector3(1.9, 0.0, 2.3)
	maya = _freeze_maya(ply)
	_place_player(ply, _yaw_toward(ply, maya), 1)
	await _settle(0.6, 12)

	var dlg := _m("npc_dialogue_overlay")
	if dlg == null:
		_fatal.append("main_controller.npc_dialogue_overlay")
		return false
	var p := _m("player")
	# Prefer the game's own [F] path so the shot shows exactly what a player gets.
	var prop_near: Variant = _opt(_m("city_curiosity_props"), "get_nearest_prop", [ply, 4.6])
	var prop_clear: bool = not (prop_near is Dictionary) or (prop_near as Dictionary).is_empty()
	var coord: Variant = _main.get("combat_coord") if "combat_coord" in _main else null
	if prop_clear and _has(coord, "trigger_nearby_npc_interaction"):
		(coord as Object).call("trigger_nearby_npc_interaction")
	var opened: bool = _has(dlg, "is_open") and bool(dlg.call("is_open"))
	var who := String(_opt(dlg, "get_current_npc_id")) if opened else ""
	if opened and who != MAYA_ID:
		_note("live [F] path opened '%s' instead of Maya, restaged" % who)
		_opt(dlg, "close_dialogue")
		opened = false
	if not opened:
		_note("staged the Maya dialogue by hand (live [F] path unavailable)")
		var hud_node := _m("hud")
		if hud_node != null:
			hud_node.set("visible", false)
		var layer := _m("combat_overlay_layer")
		if layer != null:
			layer.set("visible", false)
		_opt(_m("combat_overlay"), "clear_interact_focus_target")
		_req(p, "enter_interaction_focus", [maya, 1.48, 38.5])
		var info: Variant = _req(_m("npc_trainers"), "get_trainer_dialogue_info", [MAYA_ID])
		var quest: Variant = _opt(_m("quest_store"), "get_quest_for_npc", [MAYA_ID])
		_req(dlg, "open_for_npc", [
			info if info is Dictionary else {}, quest if quest is Dictionary else {}, false, false,
		])
	# Let the focus pull blend and the line type out, then make sure the pull has fully landed.
	await _settle(2.6, 60)
	if _has(p, "get_interaction_focus_blend") and float(p.call("get_interaction_focus_blend")) < 0.97:
		_note("focus blend had not landed after 2.6 s, snapped it")
		_opt(p, "set_interaction_focus_instant_for_test", [true, maya, 1.48])
		await _wait_frames(8)
	_note_subject_projection("maya head", maya + Vector3(0.0, 1.5, 0.0))
	return true


func _note_subject_projection(what: String, world_pos: Vector3) -> void:
	## Records where a subject lands on screen, so "is the speaker even in frame" is a fact in the
	## manifest and not only a judgement from the PNG.
	var cam := root.get_camera_3d()
	if cam == null:
		_note("%s: no active 3D camera" % what)
		return
	if cam.is_position_behind(world_pos):
		_note("%s is BEHIND the camera" % what)
		return
	var pt := cam.unproject_position(world_pos)
	var on_screen: bool = Rect2(Vector2.ZERO, Vector2(root.size)).has_point(pt)
	_note("%s projects to (%d, %d), %s, %.1f m from the camera" % [
		what, int(pt.x), int(pt.y), "on screen" if on_screen else "OFF SCREEN",
		cam.global_position.distance_to(world_pos),
	])


func _stage_atlas(continent: String, city_id: String, yaw_deg: float) -> void:
	_req(_main, "set_ui_screen", ["MAP", false])
	var atlas := _m("map_intro_screen")
	if atlas == null:
		_fatal.append("main_controller.map_intro_screen")
		return
	_req(atlas, "set_atlas_preview_state", [yaw_deg, city_id, 2.2, false])
	_try(atlas, "select_continent_tab", [continent, true])
	_req(atlas, "focus_atlas_city", [city_id, false])
	# Freeze the orbit on the focused city. Private, so optional: without them the atlas still
	# shows, just mid-orbit.
	if "_atlas_target_yaw_rad" in atlas and "_atlas_yaw_rad" in atlas and city_id != CITY_NYC:
		atlas.set("_atlas_yaw_rad", atlas.get("_atlas_target_yaw_rad"))
	elif "_atlas_yaw_rad" in atlas:
		atlas.set("_atlas_yaw_rad", deg_to_rad(yaw_deg))
	_opt(atlas, "_position_atlas_camera", [true])
	_opt(atlas, "_update_callout_projections")


func _shot_atlas_world() -> bool:
	_stage_atlas("North America", CITY_NYC, -36.0)
	await _settle(1.2, 24)
	return true


func _shot_atlas_city_focus() -> bool:
	_stage_atlas("Asia", "tokyo_shibuya", -36.0)
	await _settle(1.2, 24)
	return true


func _shot_tactical_map() -> bool:
	_req(_main, "set_ui_screen", ["MAP", false])
	var atlas := _m("map_intro_screen")
	if atlas == null:
		_fatal.append("main_controller.map_intro_screen")
		return false
	_try(atlas, "set_map_mode", ["local"])
	_req(atlas, "set_preview_state", [480.0, -38.0, 1.4])
	_try(atlas, "select_pin", ["wsp_fountain"])
	await _settle(1.2, 24)
	return true


func _shot_boss_raid() -> bool:
	_enter_play()
	_try(_main, "apply_time_of_day", ["sunset"])
	var boss := _m("coop_boss")
	if boss == null:
		_fatal.append("main_controller.coop_boss")
		return false
	_req(boss, "spawn_boss_for_city", [CITY_NYC, true])
	var bpos_v: Variant = _try(boss, "get_boss_world_position")
	var boss_pos: Vector3 = bpos_v if bpos_v is Vector3 else Vector3(0.0, 0.0, -4.0)
	var ply := boss_pos + Vector3(8.5, 0.0, 16.0)
	ply.y = 0.05
	_place_player(ply, _yaw_toward(ply, boss_pos), 3)
	await _settle(0.6, 14)
	# Fight framing: a player facing a 12 m boss tilts the camera up, which puts the boss's head
	# right where the header competes for the top of the frame.
	_opt(_m("player"), "apply_manual_camera_orbit", [0.0, RAID_CAMERA_TILT_RAD])
	await _settle(2.0, 50)
	return true


func _shot_combat_vfx() -> bool:
	_enter_play()
	var ply := Vector3(4.5, 0.05, 8.6)
	var foe := Vector3(11.4, 0.05, 3.4)
	var rival: Node3D = _m("rival") as Node3D
	if rival == null:
		_fatal.append("main_controller.rival")
		return false
	rival.global_position = foe
	_try(rival, "set_peaceful_habitat_mode", [false])
	_place_player(ply, _yaw_toward(ply, foe), 3)
	_try(_m("hud"), "set_rival_panel_visible", [true])
	_opt(_m("hud"), "set_companion_mood", ["combat"])
	await _settle(1.3, 30)

	var foe_now: Vector3 = rival.global_position
	var vfx := _m("vfx_pool")
	_try(vfx, "spawn_channel_ability_vfx", ["Thermal", ply + Vector3(1.6, 0.7, -1.2), foe_now + Vector3(0.0, 0.9, 0.0), 3.0])
	_try(vfx, "spawn_channel_ability_vfx", ["Electric", ply + Vector3(2.8, 0.9, -1.8), foe_now + Vector3(0.0, 0.8, 0.0), 2.8])
	var overlay := _m("combat_overlay")
	_try(overlay, "spawn_damage_popup", [foe_now + Vector3(0.0, 1.9, 0.0), 214, "reaction", "STEAM SHATTER!"])
	_try(overlay, "register_combo_hit", [214.0, 92.0, "THERMAL BREAK"])
	var markers: Variant = _opt(_main, "_collect_combatant_markers")
	var p: Node3D = _m("player") as Node3D
	if markers is Array and p != null:
		_opt(overlay, "set_combatant_markers", [markers, p.global_position])
	await _settle(0.22, 10)
	return true


func _shot_fireteam_lobby() -> bool:
	_stage_idle_play(1)
	await _settle(0.6, 12)
	_req(_main, "open_director", ["social"])
	var panel: Variant = _req(_m("director_overlay"), "get_fireteam_panel")
	_try(panel, "set_connection_state", [true, "CONNECTED · 3 SCOUTS IN PARTY", "NYC1"])
	_try(panel, "set_room_peers", [_demo_fireteam_peers()])
	await _settle(1.2, 24)
	return true


func _shot_fireteam_lobby_standalone() -> bool:
	_stage_idle_play(1)
	await _settle(0.6, 12)
	_req(_main, "open_room_lobby")
	var lobby := _m("room_lobby_overlay")
	if lobby == null:
		_fatal.append("main_controller.room_lobby_overlay")
		return false
	_try(lobby, "set_connection_state", [true, "CONNECTED · 3 SCOUTS IN PARTY", "NYC1"])
	_try(lobby, "set_room_peers", [_demo_fireteam_peers()])
	await _settle(1.2, 24)
	if not _is_shown(lobby):
		_note("open_room_lobby() ran but room_lobby_overlay is not visible")
	return true


func _shot_studio(tab: String) -> bool:
	_req(_main, "set_ui_screen", ["INSPECT", false])
	var insp := _m("inspection_screen")
	if insp == null:
		_fatal.append("main_controller.inspection_screen")
		return false
	_req(insp, "show_specimen", [0, false])
	if tab == "OVERVIEW":
		_try(insp, "set_tab", [tab])
	else:
		_req(insp, "set_tab", [tab])
	await _settle(1.6, 30)
	return true


func _shot_scan_studio() -> bool:
	_req(_main, "set_ui_screen", ["SCAN", false])
	var scan := _m("scan_screen")
	if scan == null:
		_fatal.append("main_controller.scan_screen")
		return false
	_try(scan, "select_preset", [0])
	_try(scan, "set_status_message", ["Analyzing optical frame with Scanmon Vision…"])
	_try(scan, "set_companion_mood", ["thinking"])
	await _settle(1.4, 30)
	return true


func _shot_emergence() -> bool:
	var emerg := _m("emergence_screen")
	if emerg == null:
		_fatal.append("main_controller.emergence_screen")
		return false
	var bps: Variant = _main.get("golden_blueprints") if "golden_blueprints" in _main else null
	if not (bps is Array) or (bps as Array).is_empty():
		_fatal.append("main_controller.golden_blueprints")
		return false
	_req(_main, "set_ui_screen", ["EMERGENCE", false])
	if _has(emerg, "set_preview_state"):
		emerg.call("set_preview_state", (bps as Array)[0], 0.72, 1.65)
	else:
		_note("emergence_screen.set_preview_state() missing, used the live start_emergence()")
		_req(emerg, "start_emergence", [(bps as Array)[0], false])
	await _settle(1.2, 24)
	return true


func _shot_species_atlas() -> bool:
	_stage_idle_play(1)
	await _settle(0.6, 12)
	_req(_main, "open_species_tree")
	await _settle(1.5, 30)
	var tree := _m("species_tree_overlay")
	if _has(tree, "is_open") and not bool(tree.call("is_open")):
		_note("open_species_tree() ran but species_tree_overlay.is_open() is false")
	return true


func _shot_photo_mode() -> bool:
	_enter_play()
	var ply := Vector3(4.5, 0.05, 8.6)
	_place_player(ply, _yaw_toward(ply, Vector3(0.0, 0.0, -6.0)), 3)
	await _settle(1.2, 24)
	_set_photo_mode(true)
	await _settle(1.2, 24)
	var photo := _m("photo_mode_ctrl")
	if _has(photo, "is_photo_mode_open") and not bool(photo.call("is_photo_mode_open")):
		_note("photo mode was requested but photo_mode_ctrl.is_photo_mode_open() is false")
	return true


func _shot_trainer_creator() -> bool:
	_req(_main, "set_ui_screen", ["PLAY", false])
	_req(_main, "open_trainer_creator")
	await _settle(1.6, 30)
	return true


func _shot_city(city_id: String, tod: String, form_id: String, pos: Vector3, whisper: String, keycap: String, mood: String) -> bool:
	_req(_main, "switch_active_city", [city_id])
	_try(_main, "apply_time_of_day", [tod])
	_enter_play()
	_try(_main, "set_companion_form", [form_id])
	_place_player(pos, PI, 1)
	_opt(_m("optical_companion_3d"), "set_mood", [mood])
	await _settle(1.6, 36)
	_try(_m("hud"), "show_companion_whisper", [whisper, keycap, mood, 12.0, ""])
	await _settle(0.9, 20)
	if "active_city_id" in _main and String(_main.get("active_city_id")) != city_id:
		_fatal.append("switch_active_city('%s') did not take (active is '%s')" % [city_id, String(_main.get("active_city_id"))])
	return true


func _shot_touch_controls() -> bool:
	_enter_play()
	var maya := _maya_pos()
	var ply := maya + _touch_shot_offset(maya)
	maya = _freeze_maya(ply)
	_place_player(ply, _yaw_toward(ply, maya), 1)
	var touch := _m("mobile_touch_controls")
	if touch == null:
		_fatal.append("main_controller.mobile_touch_controls")
		return false
	var layer := _m("mobile_touch_layer")
	if layer != null:
		layer.set("visible", true)
	_req(touch, "set_force_visible", [true])
	_opt(_m("player"), "set_touch_controls_active", [true])
	_opt(_m("hud"), "set_desktop_hints_visible", [false])
	await _settle(1.6, 36)
	if not _is_shown(touch):
		_note("touch controls were forced visible but are not visible in the tree")
	return true


# ----------------------------------------------------------------------------------------------
# Capture, zone audit, manifest
# ----------------------------------------------------------------------------------------------

func _file_name(job: Dictionary) -> String:
	var sid := String(job["id"])
	return "%02d_%s_%s.png" % [SHOT_IDS.find(sid) + 1, sid, _res_str(job["res"])]


func _save_capture(job: Dictionary) -> void:
	await RenderingServer.frame_post_draw
	var res: Vector2i = job["res"]
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		_record(job, "fail", "", "viewport returned no image")
		return
	if img.get_width() != res.x or img.get_height() != res.y:
		_note("image is %dx%d, expected %s" % [img.get_width(), img.get_height(), _res_str(res)])
	if _is_flat_frame(img):
		_record(job, "fail", "", "frame is a single flat color (window not rendering?)")
		return
	var zones := _collect_zone_audit(res)
	var path := _out_dir.path_join(_file_name(job))
	var err := img.save_png(path)
	if err != OK:
		_record(job, "fail", "", "save_png failed (err=%d) for %s" % [err, path])
		return
	var violations: Array = zones.get("violations", [])
	if _strict_zones and not violations.is_empty():
		_record(job, "fail", path, "zone law: %s" % "; ".join(PackedStringArray(violations)), zones)
		return
	_record(job, "ok", path, "", zones)


func _is_flat_frame(img: Image) -> bool:
	var lo := 1.0
	var hi := 0.0
	for gy in range(16):
		for gx in range(24):
			var px := int((float(gx) + 0.5) / 24.0 * float(img.get_width()))
			var py := int((float(gy) + 0.5) / 16.0 * float(img.get_height()))
			var lum := img.get_pixel(px, py).get_luminance()
			lo = minf(lo, lum)
			hi = maxf(hi, lum)
	return (hi - lo) < 0.02


func _collect_zone_audit(res: Vector2i) -> Dictionary:
	## Contract C2: dumps the Play HUD zone rects and checks the zone law. Empty until the hud
	## lane lands `main_controller.get_play_hud_zone_rects()`.
	if not ("current_ui_screen" in _main) or String(_main.get("current_ui_screen")) != "PLAY":
		return {}
	if not _is_shown(_m("hud")):
		return {}
	if not _has(_main, "get_play_hud_zone_rects"):
		return {"available": false}
	var raw: Variant = _main.call("get_play_hud_zone_rects")
	if not (raw is Dictionary):
		return {"available": false, "violations": ["get_play_hud_zone_rects() did not return a Dictionary"]}
	var zones: Dictionary = {}
	var violations: Array = []
	var screen := Rect2(Vector2.ZERO, Vector2(res))
	# key -> Array of [Rect2, source]; source is "hud" (the aggregator) or "touch" (read here).
	var check: Dictionary = {}
	for key in ZONE_KEYS + TOUCH_EXTRA_KEYS:
		var list: Array = []
		var items: Array = []
		var src: Variant = (raw as Dictionary).get(key, [])
		if src is Array:
			for r in (src as Array):
				if r is Rect2 and (r as Rect2).has_area():
					var rect := r as Rect2
					list.append(_rect_row(rect))
					items.append([rect, "hud"])
					if key != "world" and not screen.encloses(rect):
						violations.append("%s rect %s leaves the %s screen" % [key, str(rect), _res_str(res)])
		if ZONE_KEYS.has(key) or not list.is_empty():
			zones[key] = list
		check[key] = items
	for unknown in (raw as Dictionary).keys():
		if not ZONE_KEYS.has(String(unknown)) and not TOUCH_EXTRA_KEYS.has(String(unknown)):
			violations.append("unknown zone key '%s'" % String(unknown))
	# C2 touch layer: the aggregator must merge mobile_touch_controls.get_zone_rects(). The touch
	# layer is read here too, so a missing merge cannot hide a collision.
	var touch := _m("mobile_touch_controls")
	if _is_shown(touch) and _has(touch, "get_zone_rects"):
		var traw: Variant = touch.call("get_zone_rects")
		var touch_rows: Array = []
		var reported: Array[Rect2] = []
		var unmerged := 0
		if traw is Dictionary:
			for tk in (traw as Dictionary).keys():
				var key := String(tk)
				var tsrc: Variant = (traw as Dictionary)[tk]
				if not (tsrc is Array):
					continue
				if not check.has(key):
					violations.append("unknown touch zone key '%s'" % key)
					check[key] = []
				for r in (tsrc as Array):
					if not (r is Rect2) or not (r as Rect2).has_area():
						continue
					var trect := r as Rect2
					reported.append(trect)
					touch_rows.append([key] + _rect_row(trect))
					if not screen.encloses(trect):
						violations.append("touch %s rect %s leaves the %s screen" % [key, str(trect), _res_str(res)])
					var merged := false
					for it in (check[key] as Array):
						if (it[0] as Rect2).is_equal_approx(trect):
							it[1] = "touch"
							merged = true
					if not merged:
						unmerged += 1
						(check[key] as Array).append([trect, "touch"])
		zones["touch"] = touch_rows
		if unmerged > 0:
			violations.append("get_play_hud_zone_rects() leaves out %d touch-layer rect(s) (C2 touch layer: hud merges them)" % unmerged)
		for miss in _unreported_touch_controls(touch, reported):
			violations.append("touch control %s is visible but not in get_zone_rects()" % miss)
	var keys: Array = check.keys()
	# No rect in one zone may intersect a rect in another.
	for i in range(keys.size()):
		for j in range(i + 1, keys.size()):
			for a in (check[keys[i]] as Array):
				for b in (check[keys[j]] as Array):
					var ra := a[0] as Rect2
					var rb := b[0] as Rect2
					if ra.intersects(rb):
						violations.append("%s %s overlaps %s %s" % [keys[i], str(ra), keys[j], str(rb)])
	# Inside one zone, widgets may nest but not collide; a touch control and a HUD widget never
	# share pixels. World markers stack by design of the marker pass and are graded by eye.
	for key in keys:
		if key == "world":
			continue
		var items2: Array = check[key]
		for i in range(items2.size()):
			for j in range(i + 1, items2.size()):
				var ra3 := items2[i][0] as Rect2
				var rb3 := items2[j][0] as Rect2
				if not ra3.intersects(rb3):
					continue
				var mixed: bool = String(items2[i][1]) != String(items2[j][1])
				if mixed or not (ra3.encloses(rb3) or rb3.encloses(ra3)):
					violations.append("%s %s %s overlaps %s %s in the same zone" % [key, items2[i][1], str(ra3), items2[j][1], str(rb3)])
	# Bottom-right (Lumi plus prompt) keeps at least 24 px from the action dock.
	for a in (zones["bottom_center"] as Array):
		for b in (zones["bottom_right"] as Array):
			var ra2 := Rect2(a[0], a[1], a[2], a[3])
			var rb2 := Rect2(b[0], b[1], b[2], b[3])
			if ra2.grow(MIN_DOCK_LUMI_GAP_PX * 0.5).intersects(rb2.grow(MIN_DOCK_LUMI_GAP_PX * 0.5)) and not ra2.intersects(rb2):
				var gap := maxf(maxf(rb2.position.x - ra2.end.x, ra2.position.x - rb2.end.x), maxf(rb2.position.y - ra2.end.y, ra2.position.y - rb2.end.y))
				violations.append("dock to bottom_right gap is %.1f px (law: at least %d)" % [gap, int(MIN_DOCK_LUMI_GAP_PX)])
	return {"available": true, "zones": zones, "violations": violations}


func _rect_row(rect: Rect2) -> Array:
	return [snappedf(rect.position.x, 0.1), snappedf(rect.position.y, 0.1), snappedf(rect.size.x, 0.1), snappedf(rect.size.y, 0.1)]


func _unreported_touch_controls(touch: Node, reported: Array[Rect2]) -> Array[String]:
	## Visible touch buttons and sticks whose rect no reported touch rect encloses.
	var out: Array[String] = []
	var stack: Array[Node] = [touch]
	while not stack.is_empty() and out.size() < 6:
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n == touch or not (n is Control) or not (n as Control).is_visible_in_tree():
			continue
		var lname := String(n.name).to_lower()
		if not (n is BaseButton or lname.contains("stick") or lname.contains("thumb")):
			continue
		var r := (n as Control).get_global_rect()
		if not r.has_area():
			continue
		var covered := false
		for rep in reported:
			if rep.grow(1.0).encloses(r):
				covered = true
				break
		if not covered:
			out.append("%s %s" % [String(n.name), str(r)])
	return out


func _record(job: Dictionary, status: String, path: String, reason: String, zones: Dictionary = {}) -> void:
	var sid := String(job["id"])
	var res_s := _res_str(job["res"])
	var entry := {
		"id": sid,
		"res": res_s,
		"file": path.get_file(),
		"status": status,
		"reason": reason,
		"notes": Array(_notes),
		"zones": zones,
	}
	_results.append(entry)
	match status:
		"ok":
			print("[UNIFIED] OK    %s@%s -> %s" % [sid, res_s, path])
		"skip":
			print("[UNIFIED] SKIP  %s@%s: %s" % [sid, res_s, reason])
		_:
			print("[UNIFIED] FAIL  %s@%s: %s" % [sid, res_s, reason])
	for n in _notes:
		print("[UNIFIED]   note %s@%s: %s" % [sid, res_s, n])
	var violations: Array = zones.get("violations", [])
	for v in violations:
		print("[UNIFIED]   ZONE %s@%s: %s" % [sid, res_s, String(v)])


func _write_manifest() -> void:
	## Merged by "<id>@<res>" so a partial --only run updates its rows and keeps the rest.
	var path := _out_dir.path_join("manifest.json")
	var merged: Dictionary = {}
	if FileAccess.file_exists(path):
		var prev: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if prev is Dictionary and (prev as Dictionary).get("captures") is Dictionary:
			merged = (prev as Dictionary)["captures"]
	for r in _results:
		merged["%s@%s" % [r["id"], r["res"]]] = r
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("[UNIFIED] could not write %s" % path)
		return
	f.store_string(JSON.stringify({"suite": "capture_unified_ui", "captures": merged}, "\t"))
	f.close()
