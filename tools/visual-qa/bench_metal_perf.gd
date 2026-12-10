extends SceneTree
## Live Metal 4.0 Performance Profiler & Frame-Time Breakdown Benchmark.
## Measures real GPU + CPU + Jolt Physics telemetry across Play (NYC), Combat, and Studio
## at 1280x800 under `--rendering-driver metal` (WITHOUT --headless).
##
## Usage:
##   /opt/homebrew/bin/godot --rendering-driver metal --path client/godot-app \
##     --script ../../tools/visual-qa/bench_metal_perf.gd -- --out /path/to/report.json --label before

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")

var _main: MainCtrlCls = null
var _stage: int = 0
var _warmup_left: int = 0
var _sample_left: int = 0
var _warmup_until_usec: int = 0
var _sample_until_usec: int = 0
var _out_path: String = ""
var _label: String = "snapshot"
var _phase_name: String = ""
var _phase_samples: Array[Dictionary] = []
var _results: Dictionary = {}
var _last_frame_usec: int = 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--out" and i + 1 < args.size():
			_out_path = args[i + 1]
		elif args[i] == "--label" and i + 1 < args.size():
			_label = args[i + 1]
	if _out_path.is_empty():
		_out_path = ProjectSettings.globalize_path("res://../../outputs/visual-qa/metal_perf_%s.json" % _label)

	DisplayServer.window_set_size(Vector2i(1280, 800))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.size = Vector2i(1280, 800)
	root.content_scale_size = Vector2i(1280, 800)
	Engine.max_fps = 0

	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("bench_metal_perf: Failed to load res://scenes/main.tscn")
		quit(1)
		return

	var boot_t0 := Time.get_ticks_usec()
	_main = packed.instantiate() as MainCtrlCls
	root.add_child(_main)
	_main.set_process_unhandled_input(false)
	_main._sync_screen_flow_size()

	# Warm portraits the same way real play/studio/species-tree sessions do
	if not _main.golden_blueprints.is_empty():
		_main.golden_blueprints[0] = ProgressionStoreCls.apply_evolution_stage_to_blueprint(_main.golden_blueprints[0], 2)
		if _main.progression_store != null:
			var sid0: String = String((_main.golden_blueprints[0] as Dictionary).get("species_id", "")).to_lower()
			_main.progression_store.species_evolution_stages[sid0] = 2
	PortraitRendererCls.warm_portraits_for_blueprints(_main.golden_blueprints, 96)
	var boot_ms := float(Time.get_ticks_usec() - boot_t0) / 1000.0

	_results = {
		"label": _label,
		"godot_version": Engine.get_version_info().get("string", "unknown"),
		"renderer": RenderingServer.get_video_adapter_name(),
		"renderer_vendor": RenderingServer.get_video_adapter_vendor(),
		"boot_ms": snappedf(boot_ms, 0.01),
		"phases": {},
	}

	_enter_stage(1)


func _enter_stage(st: int) -> void:
	_stage = st
	_phase_samples.clear()
	_last_frame_usec = 0
	match st:
		1:
			# Open Studio once, then return to NYC Play so studio SubViewport & portraits are exercised
			_main.set_ui_screen("INSPECT", false)
			_warmup_left = 30
			_sample_left = 0
			_warmup_until_usec = Time.get_ticks_usec() + 800000
			_sample_until_usec = 0
		2:
			_main.set_ui_screen("PLAY", false)
			_main.switch_active_city("nyc_manhattan_lower")
			_main.apply_time_of_day("noon")
			if _main.player != null:
				_main.player.set_controls_active(false)
				_main.player.global_position = Vector3(6.0, 0.05, 9.5)
				_main.player._facing_yaw = -2.45
				_main._relocate_trainer_and_squad(_main.player.global_position, _main.player._facing_yaw)
			if _main.squad_ai != null:
				_main.squad_ai.set_deployed_count(3, Vector3(6.0, 0.05, 9.5), -2.45)
			_phase_name = "nyc_play_3squad"
			_warmup_left = 60
			_sample_left = 180
			_warmup_until_usec = Time.get_ticks_usec() + 1300000
			_sample_until_usec = 0
		3:
			# Active Combat burst with new @goodgood3d stylized cel-cutout VFX in Washington Square Park
			_phase_name = "nyc_combat_vfx"
			if _main.vfx_pool != null and _main.player != null:
				var ppos := _main.player.global_position
				_main.vfx_pool.spawn_cel_elemental_burst("Thermal", ppos + Vector3(0.0, 0.2, -4.0), 3.2, 0.48)
				_main.vfx_pool.spawn_electric_arc(ppos + Vector3(-2.0, 0.8, -3.0), ppos + Vector3(2.2, 0.8, -5.0), 0.50)
				_main.vfx_pool.spawn_acoustic_rings(ppos + Vector3(1.0, 0.2, -4.5), 4.5)
				_main.vfx_pool.spawn_trainer_huss_shockwave(ppos + Vector3(0.0, 0.9, -2.2), Vector3.FORWARD, 3)
			_warmup_left = 40
			_sample_left = 180
			_warmup_until_usec = Time.get_ticks_usec() + 1200000
			_sample_until_usec = 0
		4:
			# Studio InspectionScreen open with 3D mesh-anchored anatomy overlay
			_main.set_ui_screen("INSPECT", false)
			if _main.inspection_screen != null:
				_main.inspection_screen.set_anatomy_overlay_enabled(true)
			_phase_name = "studio_inspect"
			_warmup_left = 45
			_sample_left = 180
			_warmup_until_usec = Time.get_ticks_usec() + 1200000
			_sample_until_usec = 0
		5:
			# Finalize & write report
			_write_report()
			PortraitRendererCls.clear_all_portraits()
			quit(0)


func _audit_scene_tree() -> Dictionary:
	var counts := {
		"total_nodes": 0,
		"processing_nodes": 0,
		"physics_processing_nodes": 0,
		"subviewports_total": 0,
		"subviewports_updating": 0,
		"subviewports_own_world": 0,
		"static_bodies": 0,
		"enabled_collision_shapes": 0,
		"total_collision_shapes": 0,
		"area3d_count": 0,
		"character_bodies": 0,
		"shadow_casting_meshes": 0,
		"total_meshes": 0,
	}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		counts["total_nodes"] += 1
		if n.is_processing():
			counts["processing_nodes"] += 1
		if n.is_physics_processing():
			counts["physics_processing_nodes"] += 1
		if n is SubViewport and n != root:
			var sv := n as SubViewport
			counts["subviewports_total"] += 1
			if sv.render_target_update_mode != SubViewport.UPDATE_DISABLED:
				counts["subviewports_updating"] += 1
			if sv.own_world_3d:
				counts["subviewports_own_world"] += 1
		elif n is StaticBody3D:
			counts["static_bodies"] += 1
		elif n is Area3D:
			counts["area3d_count"] += 1
		elif n is CharacterBody3D:
			counts["character_bodies"] += 1
		elif n is CollisionShape3D:
			counts["total_collision_shapes"] += 1
			if not (n as CollisionShape3D).disabled:
				counts["enabled_collision_shapes"] += 1
		elif n is GeometryInstance3D:
			counts["total_meshes"] += 1
			if (n as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				counts["shadow_casting_meshes"] += 1
		for c in n.get_children():
			stack.append(c)
	return counts


func _sample_frame(frame_dt_ms: float) -> Dictionary:
	return {
		"frame_ms": frame_dt_ms,
		"fps": Performance.get_monitor(Performance.TIME_FPS),
		"process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"nav_ms": Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS) * 1000.0,
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"objects_in_frame": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"vram_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0),
		"tex_mem_mb": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / (1024.0 * 1024.0),
		"buf_mem_mb": Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / (1024.0 * 1024.0),
		"phys_active_objs": int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)),
		"phys_pairs": int(Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
	}


func _summarize_phase(samples: Array[Dictionary]) -> Dictionary:
	if samples.is_empty():
		return {}
	var frame_vals: Array[float] = []
	var proc_vals: Array[float] = []
	var phys_vals: Array[float] = []
	var dc_sum: float = 0.0
	var prim_sum: float = 0.0
	var obj_sum: float = 0.0
	var vram_max: float = 0.0
	var tex_max: float = 0.0
	var phys_objs_max: int = 0
	var phys_pairs_max: int = 0
	for s in samples:
		frame_vals.append(float(s["frame_ms"]))
		proc_vals.append(float(s["process_ms"]))
		phys_vals.append(float(s["physics_ms"]))
		dc_sum += float(s["draw_calls"])
		prim_sum += float(s["primitives"])
		obj_sum += float(s["objects_in_frame"])
		vram_max = maxf(vram_max, float(s["vram_mb"]))
		tex_max = maxf(tex_max, float(s["tex_mem_mb"]))
		phys_objs_max = maxi(phys_objs_max, int(s["phys_active_objs"]))
		phys_pairs_max = maxi(phys_pairs_max, int(s["phys_pairs"]))
	frame_vals.sort()
	proc_vals.sort()
	phys_vals.sort()
	var n := float(samples.size())
	var f_mean := 0.0
	var p_mean := 0.0
	var ph_mean := 0.0
	for i in range(samples.size()):
		f_mean += frame_vals[i]
		p_mean += proc_vals[i]
		ph_mean += phys_vals[i]
	f_mean /= n
	p_mean /= n
	ph_mean /= n
	var p50_idx := clampi(int(n * 0.50), 0, samples.size() - 1)
	var p95_idx := clampi(int(n * 0.95), 0, samples.size() - 1)
	return {
		"samples": samples.size(),
		"fps_mean_from_frame_ms": snappedf(1000.0 / maxf(f_mean, 0.01), 0.1),
		"frame_ms_mean": snappedf(f_mean, 0.001),
		"frame_ms_p50": snappedf(frame_vals[p50_idx], 0.001),
		"frame_ms_p95": snappedf(frame_vals[p95_idx], 0.001),
		"frame_ms_max": snappedf(frame_vals[samples.size() - 1], 0.001),
		"process_ms_mean": snappedf(p_mean, 0.001),
		"process_ms_p95": snappedf(proc_vals[p95_idx], 0.001),
		"physics_ms_mean": snappedf(ph_mean, 0.001),
		"physics_ms_p95": snappedf(phys_vals[p95_idx], 0.001),
		"draw_calls_avg": int(round(dc_sum / n)),
		"primitives_avg": int(round(prim_sum / n)),
		"objects_in_frame_avg": int(round(obj_sum / n)),
		"vram_mb_max": snappedf(vram_max, 0.01),
		"tex_mem_mb_max": snappedf(tex_max, 0.01),
		"phys_active_objs_max": phys_objs_max,
		"phys_pairs_max": phys_pairs_max,
		"scene_audit": _audit_scene_tree(),
	}


func _write_report() -> void:
	DirAccess.make_dir_recursive_absolute(_out_path.get_base_dir())
	var f := FileAccess.open(_out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_results, "  ", true))
		f.close()
		print("[BENCH METAL] Wrote %s" % _out_path)
	else:
		push_error("bench_metal_perf: Failed to write %s" % _out_path)


func _process(_delta: float) -> bool:
	var now_usec := Time.get_ticks_usec()
	var frame_dt_ms := 0.0
	if _last_frame_usec > 0:
		frame_dt_ms = float(now_usec - _last_frame_usec) / 1000.0
	_last_frame_usec = now_usec

	# Keep combat VFX active during stage 3
	if _stage == 3 and _sample_left > 0 and (_sample_left % 25 == 0) and _main.vfx_pool != null and _main.player != null:
		var ppos := _main.player.global_position
		_main.vfx_pool.spawn_thermal_wave(ppos + Vector3(0.0, 0.2, -4.0), 3.6, 0.45)
		_main.vfx_pool.spawn_electric_arc(ppos + Vector3(-2.0, 0.8, -3.0), ppos + Vector3(2.2, 0.8, -5.0), 0.42)
		_main.vfx_pool.spawn_hit_burst(ppos + Vector3(0.0, 0.9, -4.0), Color("#FF9D3B"))

	if _sample_until_usec == 0:
		if _warmup_left > 0:
			_warmup_left -= 1
		if _warmup_left <= 0 and now_usec >= _warmup_until_usec:
			if _sample_left == 0:
				_enter_stage(_stage + 1)
			else:
				_sample_until_usec = now_usec + 1800000
		return false

	if _sample_left > 0 or now_usec < _sample_until_usec:
		if frame_dt_ms > 0.0:
			_phase_samples.append(_sample_frame(frame_dt_ms))
		if _sample_left > 0:
			_sample_left -= 1
		return false

	_results["phases"][_phase_name] = _summarize_phase(_phase_samples)
	print("[BENCH METAL] Phase %s -> %s" % [_phase_name, JSON.stringify(_results["phases"][_phase_name])])
	_enter_stage(_stage + 1)
	return false
