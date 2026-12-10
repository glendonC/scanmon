class_name CommunityEventController
extends Node3D
## 3-Phase City-Wide Kaiju Community Raid Spectacle Controller (, Godot 4.7.2).
##
## Orchestrates the full live city event lifecycle around `CoopBossController`:
##   - Phase 1 (`RALLY`): Dramatic `WorldEnvironment` storm/aurora anomaly sky-shift (saving
##     original environment & sky properties for bit-exact restoration!), 140 m double-layered
##     procedural `ArrayMesh` Vertical Resonance Light Pillar piercing the sky above the plaza,
##     expanding ground beacon rings, 20 s rally countdown (or instant skip), NPC Ally rally
##     convergence signal, and Audio 2.0 `music_raid_rally` + alarm horn.
##   - Phase 2 (`ACTIVE_RAID`): Collapses the 140 m sky pillar into a shockwave emergence flash,
##     spawns the 12-13 m sculpted Kaiju via `CoopBossController`, escalates Audio 2.0 to
##     `music_raid_phase1` -> `music_raid_overdrive` on first weakpoint shatter, and bursts
##     pooled procedural `ArrayMesh` energy shards & shatter rings from destroyed weakpoints.
##   - Phase 3 (`CELEBRATION`): Restores the city `WorldEnvironment` bit-exactly, showers the
##     plaza with pooled golden `ArrayMesh` resonance confetti, and wires the Post-Raid
##     `SNAP RAID GROUP PHOTO` action to `group_photo_mode_requested(center_pos)`.
##
## Strictly 100% procedural `ArrayMesh` VFX - ZERO raw Godot primitives anywhere!

const CoopBossCls = preload("res://combat/coop_boss_controller.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

enum EventPhase {
	IDLE,
	RALLY,
	ACTIVE_RAID,
	CELEBRATION,
}

signal event_phase_changed(phase_name: String, city_id: String, boss_name: String)
signal rally_allies_requested(boss_pos: Vector3, city_id: String)
signal raid_audio_phase_requested(phase: int)
signal raid_alarm_horn_requested
signal group_photo_mode_requested(center_pos: Vector3)
signal event_completed(summary: Dictionary)

# -----------------------------------------------------------------------------
# Spectacle Tuning Constants
# -----------------------------------------------------------------------------

const RALLY_DURATION_S: float = 20.0
const PILLAR_HEIGHT_M: float = 140.0
const PILLAR_INNER_RADIUS_M: float = 1.6
const PILLAR_OUTER_RADIUS_M: float = 3.8
const PILLAR_COLLAPSE_DURATION_S: float = 0.55
const CELEBRATION_DURATION_S: float = 12.0

const BEACON_RING_COUNT: int = 3
const SHATTER_SHARD_POOL_SIZE: int = 24
const CONFETTI_POOL_SIZE: int = 48

# -----------------------------------------------------------------------------
# Bound Controllers & Runtime State
# -----------------------------------------------------------------------------

var _boss_controller: Node = null
var _world_env: WorldEnvironment = null
var _audio_engine: Node = null

var _phase: int = EventPhase.IDLE
var _city_id: String = "nyc_manhattan_lower"
var _boss_name: String = "BOILER-HYDRANT LEVIATHAN"
var _event_center_pos: Vector3 = Vector3(0.0, 0.0, 8.0)
var _accent_color: Color = Color("#D95232")
var _secondary_color: Color = Color("#F2B138")
var _sync_network: bool = true

var _event_clock_s: float = 0.0
var _rally_remaining_s: float = 0.0
var _pillar_collapse_timer: float = 0.0
var _celebration_remaining_s: float = 0.0
var _sky_shift_blend: float = 0.0
var _overdrive_triggered: bool = false
var _last_summary: Dictionary = {}

# Bit-Exact WorldEnvironment Backup Snapshot
var _env_snapshot_saved: bool = false
var _env_snapshot: Dictionary = {}

# 3D Procedural ArrayMesh VFX Nodes (ZERO raw primitives!)
var _pillar_root: Node3D = null
var _pillar_inner_mi: MeshInstance3D = null
var _pillar_outer_mi: MeshInstance3D = null
var _pillar_inner_mat: StandardMaterial3D = null
var _pillar_outer_mat: StandardMaterial3D = null
var _collapse_flash_mi: MeshInstance3D = null
var _collapse_flash_mat: StandardMaterial3D = null
var _beacon_rings: Array[MeshInstance3D] = []
var _beacon_ring_mats: Array[StandardMaterial3D] = []

var _shatter_root: Node3D = null
var _shatter_ring_mi: MeshInstance3D = null
var _shatter_ring_mat: StandardMaterial3D = null
var _shatter_ring_timer: float = 0.0
var _shatter_shards: Array[Dictionary] = []

var _confetti_root: Node3D = null
var _confetti_particles: Array[Dictionary] = []

# Compact Design System v2 Phase 1 Rally Alert Strip (y = 114..152 centered)
var _rally_hud_layer: CanvasLayer = null
var _rally_panel: PanelContainer = null
var _rally_title_lbl: Label = null
var _rally_sub_lbl: Label = null
var _rally_skip_btn: Button = null


func _ready() -> void:
	_ensure_vfx_built()
	_ensure_rally_hud_built()
	_set_all_vfx_hidden()


func _exit_tree() -> void:
	_restore_world_environment()
	_unbind_boss_signals()


# Note: `step_event()` is single-stepped from `MainController._physics_process()`
# (eliminates double-stepping per frame).


# -----------------------------------------------------------------------------
# Public Controller Binding & Lifecycle API
# -----------------------------------------------------------------------------

func bind_controllers(
	boss_ctrl: Node,
	world_env: WorldEnvironment = null,
	audio_engine: Node = null
) -> void:
	if _boss_controller != boss_ctrl:
		_unbind_boss_signals()
		_boss_controller = boss_ctrl
		_bind_boss_signals()
	if world_env != null:
		if _world_env != world_env and _env_snapshot_saved:
			_restore_world_environment()
		_world_env = world_env
	if audio_engine != null:
		_audio_engine = audio_engine


func start_community_event(
	city_id: String,
	instant_raid: bool = false,
	sync_network: bool = true
) -> Dictionary:
	_ensure_vfx_built()
	_ensure_rally_hud_built()

	# Cleanly reset any prior event while preserving original sky snapshot
	if _phase != EventPhase.IDLE:
		_clear_active_vfx_only()
	else:
		_save_world_environment_snapshot()

	var preset: Dictionary = CoopBossCls.resolve_city_preset(city_id)
	_city_id = String(preset.get("city_id", "nyc_manhattan_lower"))
	_boss_name = String(preset.get("display_name", "BOILER-HYDRANT LEVIATHAN"))
	_event_center_pos = preset.get("position", Vector3(0.0, 0.0, 8.0)) as Vector3
	_accent_color = preset.get("accent", Color("#D95232")) as Color
	_secondary_color = preset.get("secondary", Color("#F2B138")) as Color
	_sync_network = sync_network
	_event_clock_s = 0.0
	_overdrive_triggered = false
	_last_summary.clear()

	_pillar_root.position = _event_center_pos
	_configure_pillar_colors()

	# Phase 1: City-Wide Anomaly Alert & 20 s Rally
	_phase = EventPhase.RALLY
	_rally_remaining_s = RALLY_DURATION_S
	_pillar_collapse_timer = 0.0
	_celebration_remaining_s = 0.0
	_sky_shift_blend = 0.55
	_apply_anomaly_sky_blend(_sky_shift_blend)

	_pillar_root.visible = true
	_pillar_inner_mi.visible = true
	_pillar_outer_mi.visible = true
	_pillar_inner_mi.scale = Vector3.ONE
	_pillar_outer_mi.scale = Vector3.ONE
	_collapse_flash_mi.visible = false
	for ring_mi in _beacon_rings:
		ring_mi.visible = true
	_confetti_root.visible = false
	_refresh_rally_hud()

	_set_audio_raid_phase(1)
	_play_audio_alarm_horn()
	rally_allies_requested.emit(_event_center_pos, _city_id)
	event_phase_changed.emit(get_phase_name(), _city_id, _boss_name)

	if instant_raid:
		trigger_raid_now(sync_network)

	return get_event_state()


func trigger_raid_now(sync_network: bool = true) -> void:
	if _phase != EventPhase.RALLY:
		return
	_ensure_vfx_built()
	_sync_network = sync_network
	_enter_active_raid_phase()


func trigger_celebration(summary: Dictionary = {}) -> void:
	_ensure_vfx_built()
	_ensure_rally_hud_built()

	if not summary.is_empty():
		_last_summary = summary.duplicate(true)
		if summary.has("city_id"):
			_city_id = String(summary["city_id"])
		if summary.has("display_name"):
			_boss_name = String(summary["display_name"])

	_phase = EventPhase.CELEBRATION
	_rally_remaining_s = 0.0
	_pillar_collapse_timer = 0.0
	_celebration_remaining_s = CELEBRATION_DURATION_S
	_sky_shift_blend = 0.0

	# Bit-exact restoration of original city WorldEnvironment immediately on clear!
	_restore_world_environment()

	if _pillar_root != null:
		_pillar_root.visible = false
	if _rally_panel != null:
		_rally_panel.visible = false

	_start_confetti_shower(_event_center_pos)
	_set_audio_raid_phase(0)
	event_phase_changed.emit(get_phase_name(), _city_id, _boss_name)


func cancel_event() -> void:
	var was_active: bool = (_phase != EventPhase.IDLE)
	_phase = EventPhase.IDLE
	_rally_remaining_s = 0.0
	_pillar_collapse_timer = 0.0
	_celebration_remaining_s = 0.0
	_sky_shift_blend = 0.0
	_overdrive_triggered = false

	_restore_world_environment()
	_set_all_vfx_hidden()
	if _rally_panel != null:
		_rally_panel.visible = false
	_set_audio_raid_phase(0)

	if _boss_controller != null and is_instance_valid(_boss_controller):
		if _boss_controller.has_method("is_boss_active") and bool(_boss_controller.call("is_boss_active")):
			if _boss_controller.has_method("despawn_boss"):
				_boss_controller.call("despawn_boss")

	if was_active:
		event_phase_changed.emit(get_phase_name(), _city_id, _boss_name)


func end_event() -> void:
	cancel_event()


func request_group_photo() -> void:
	group_photo_mode_requested.emit(_event_center_pos)


# -----------------------------------------------------------------------------
# Deterministic Event Stepper (Safe in _process & Headless Tests)
# -----------------------------------------------------------------------------

func step_event(delta: float) -> void:
	if delta <= 0.0:
		return
	var dt: float = minf(delta, 0.25)
	_event_clock_s += dt

	# Always step active shatter bursts even across phase boundaries
	if _shatter_ring_timer > 0.0 or _has_active_shatter_shards():
		_step_shatter_vfx(dt)

	match _phase:
		EventPhase.IDLE:
			return

		EventPhase.RALLY:
			_sky_shift_blend = minf(1.0, _sky_shift_blend + dt * 0.65)
			_apply_anomaly_sky_blend(_sky_shift_blend)
			_animate_sky_pillar(dt)
			_rally_remaining_s = maxf(0.0, _rally_remaining_s - dt)
			_refresh_rally_hud()
			if _rally_remaining_s <= 0.0:
				_enter_active_raid_phase()

		EventPhase.ACTIVE_RAID:
			if _sky_shift_blend < 1.0:
				_sky_shift_blend = minf(1.0, _sky_shift_blend + dt * 1.2)
				_apply_anomaly_sky_blend(_sky_shift_blend)
			if _pillar_collapse_timer > 0.0:
				_pillar_collapse_timer = maxf(0.0, _pillar_collapse_timer - dt)
				_animate_pillar_collapse()
				if _pillar_collapse_timer <= 0.0 and _pillar_root != null:
					_pillar_root.visible = false

		EventPhase.CELEBRATION:
			_step_confetti_shower(dt)
			_celebration_remaining_s = maxf(0.0, _celebration_remaining_s - dt)
			if _celebration_remaining_s <= 0.0:
				var finished_summary := _last_summary.duplicate(true)
				_phase = EventPhase.IDLE
				_set_all_vfx_hidden()
				_restore_world_environment()
				event_phase_changed.emit(get_phase_name(), _city_id, _boss_name)
				event_completed.emit(finished_summary)


# -----------------------------------------------------------------------------
# Public Inspection Getters
# -----------------------------------------------------------------------------

func get_phase() -> int:
	return _phase


func get_phase_name() -> String:
	match _phase:
		EventPhase.RALLY:
			return "RALLY"
		EventPhase.ACTIVE_RAID:
			return "ACTIVE_RAID"
		EventPhase.CELEBRATION:
			return "CELEBRATION"
		_:
			return "IDLE"


func is_event_active() -> bool:
	return _phase != EventPhase.IDLE


func has_sky_pillar() -> bool:
	return (
		_pillar_root != null
		and is_instance_valid(_pillar_root)
		and _pillar_root.visible
		and _pillar_inner_mi != null
		and _pillar_inner_mi.visible
		and _pillar_outer_mi != null
		and _pillar_outer_mi.visible
	)


func get_sky_pillar_height_m() -> float:
	if _pillar_outer_mi != null and _pillar_outer_mi.mesh != null:
		return _pillar_outer_mi.mesh.get_aabb().size.y
	return PILLAR_HEIGHT_M


func get_rally_remaining_s() -> float:
	return _rally_remaining_s


func get_event_center_pos() -> Vector3:
	return _event_center_pos


func get_event_state() -> Dictionary:
	return {
		"phase": _phase,
		"phase_name": get_phase_name(),
		"active": is_event_active(),
		"city_id": _city_id,
		"boss_name": _boss_name,
		"center_pos": _event_center_pos,
		"rally_remaining_s": snappedf(_rally_remaining_s, 0.01),
		"celebration_remaining_s": snappedf(_celebration_remaining_s, 0.01),
		"has_sky_pillar": has_sky_pillar(),
		"pillar_height_m": get_sky_pillar_height_m(),
		"sky_shift_blend": snappedf(_sky_shift_blend, 0.01),
		"overdrive_active": _overdrive_triggered,
		"env_snapshot_saved": _env_snapshot_saved,
	}


func get_active_vfx_counts() -> Dictionary:
	var active_shatter: int = 0
	for s in _shatter_shards:
		if float(s.get("ttl", 0.0)) > 0.0:
			active_shatter += 1
	var active_confetti: int = 0
	if _confetti_root != null and _confetti_root.visible:
		for c in _confetti_particles:
			var mi: MeshInstance3D = c.get("node", null) as MeshInstance3D
			if mi != null and mi.visible:
				active_confetti += 1
	return {
		"sky_pillar_visible": has_sky_pillar(),
		"shatter_shards_active": active_shatter,
		"confetti_active": active_confetti,
		"confetti_pool_size": _confetti_particles.size(),
	}


# -----------------------------------------------------------------------------
# Internal Phase Transitions & CoopBossController Signal Hooks
# -----------------------------------------------------------------------------

func _enter_active_raid_phase() -> void:
	_phase = EventPhase.ACTIVE_RAID
	_rally_remaining_s = 0.0
	_pillar_collapse_timer = PILLAR_COLLAPSE_DURATION_S
	_sky_shift_blend = 1.0
	_apply_anomaly_sky_blend(1.0)

	if _rally_panel != null:
		_rally_panel.visible = false
	if _collapse_flash_mi != null:
		_collapse_flash_mi.visible = true
		_animate_pillar_collapse()

	if _boss_controller != null and is_instance_valid(_boss_controller):
		var already_on: bool = (
			_boss_controller.has_method("is_boss_active")
			and bool(_boss_controller.call("is_boss_active"))
		)
		if not already_on and _boss_controller.has_method("spawn_boss_for_city"):
			_boss_controller.call("spawn_boss_for_city", _city_id, _sync_network)
		if _boss_controller.has_method("get_boss_world_position"):
			_event_center_pos = _boss_controller.call("get_boss_world_position") as Vector3
			if _pillar_root != null:
				_pillar_root.position = _event_center_pos

	_set_audio_raid_phase(2)
	event_phase_changed.emit(get_phase_name(), _city_id, _boss_name)


func _bind_boss_signals() -> void:
	if _boss_controller == null or not is_instance_valid(_boss_controller):
		return
	if _boss_controller.has_signal("boss_weakpoint_broken") and not _boss_controller.is_connected("boss_weakpoint_broken", _on_boss_weakpoint_broken):
		_boss_controller.connect("boss_weakpoint_broken", _on_boss_weakpoint_broken)
	if _boss_controller.has_signal("boss_defeated") and not _boss_controller.is_connected("boss_defeated", _on_boss_defeated):
		_boss_controller.connect("boss_defeated", _on_boss_defeated)
	if _boss_controller.has_signal("raid_group_photo_requested") and not _boss_controller.is_connected("raid_group_photo_requested", _on_raid_group_photo_requested):
		_boss_controller.connect("raid_group_photo_requested", _on_raid_group_photo_requested)


func _unbind_boss_signals() -> void:
	if _boss_controller == null or not is_instance_valid(_boss_controller):
		return
	if _boss_controller.has_signal("boss_weakpoint_broken") and _boss_controller.is_connected("boss_weakpoint_broken", _on_boss_weakpoint_broken):
		_boss_controller.disconnect("boss_weakpoint_broken", _on_boss_weakpoint_broken)
	if _boss_controller.has_signal("boss_defeated") and _boss_controller.is_connected("boss_defeated", _on_boss_defeated):
		_boss_controller.disconnect("boss_defeated", _on_boss_defeated)
	if _boss_controller.has_signal("raid_group_photo_requested") and _boss_controller.is_connected("raid_group_photo_requested", _on_raid_group_photo_requested):
		_boss_controller.disconnect("raid_group_photo_requested", _on_raid_group_photo_requested)


func _on_boss_weakpoint_broken(wp_info: Dictionary, _boss_state: Dictionary) -> void:
	var burst_pos: Vector3 = wp_info.get("world_pos", _event_center_pos + Vector3(0.0, 6.5, 0.0)) as Vector3
	_spawn_weakpoint_shatter_burst(burst_pos)
	if not _overdrive_triggered:
		_overdrive_triggered = true
		_set_audio_raid_phase(3)
	if _audio_engine != null and is_instance_valid(_audio_engine) and _audio_engine.has_method("play_boss_part_break"):
		_audio_engine.call("play_boss_part_break")


func _on_boss_defeated(summary: Dictionary) -> void:
	if _phase == EventPhase.ACTIVE_RAID or _phase == EventPhase.RALLY:
		trigger_celebration(summary)


func _on_raid_group_photo_requested() -> void:
	group_photo_mode_requested.emit(_event_center_pos)


func _set_audio_raid_phase(phase_idx: int) -> void:
	raid_audio_phase_requested.emit(phase_idx)
	if _audio_engine != null and is_instance_valid(_audio_engine) and _audio_engine.has_method("set_raid_music_phase"):
		_audio_engine.call("set_raid_music_phase", phase_idx)


func _play_audio_alarm_horn() -> void:
	raid_alarm_horn_requested.emit()
	if _audio_engine != null and is_instance_valid(_audio_engine) and _audio_engine.has_method("play_boss_alarm_horn"):
		_audio_engine.call("play_boss_alarm_horn")


# -----------------------------------------------------------------------------
# WorldEnvironment Storm/Aurora Sky-Shift & Bit-Exact Restore
# -----------------------------------------------------------------------------

func _save_world_environment_snapshot() -> void:
	if _env_snapshot_saved:
		return
	if _world_env == null or not is_instance_valid(_world_env) or _world_env.environment == null:
		return
	var env := _world_env.environment
	_env_snapshot = {
		"background_color": env.background_color,
		"ambient_light_color": env.ambient_light_color,
		"ambient_light_energy": env.ambient_light_energy,
		"fog_enabled": env.fog_enabled,
		"fog_light_color": env.fog_light_color,
		"fog_density": env.fog_density,
		"tonemap_exposure": env.tonemap_exposure,
		"glow_enabled": env.glow_enabled,
		"glow_intensity": env.glow_intensity,
		"glow_bloom": env.glow_bloom,
		"has_proc_sky": false,
	}
	if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
		var sm := env.sky.sky_material as ProceduralSkyMaterial
		_env_snapshot["has_proc_sky"] = true
		_env_snapshot["sky_top_color"] = sm.sky_top_color
		_env_snapshot["sky_horizon_color"] = sm.sky_horizon_color
		_env_snapshot["ground_bottom_color"] = sm.ground_bottom_color
		_env_snapshot["ground_horizon_color"] = sm.ground_horizon_color
		_env_snapshot["sky_curve"] = sm.sky_curve
	elif env.sky != null and env.sky.sky_material is ShaderMaterial:
		var shm := env.sky.sky_material as ShaderMaterial
		_env_snapshot["has_shader_sky"] = true
		_env_snapshot["sky_top_color"] = shm.get_shader_parameter("sky_top_color")
		_env_snapshot["sky_horizon_color"] = shm.get_shader_parameter("sky_horizon_color")
		_env_snapshot["ground_bottom_color"] = shm.get_shader_parameter("ground_bottom_color")
		_env_snapshot["ground_horizon_color"] = shm.get_shader_parameter("ground_horizon_color")
	_env_snapshot_saved = true


func _apply_anomaly_sky_blend(t: float) -> void:
	if not _env_snapshot_saved or _world_env == null or not is_instance_valid(_world_env) or _world_env.environment == null:
		return
	var env := _world_env.environment
	var k: float = clampf(t, 0.0, 1.0)

	var storm_top := Color("#131A34").lerp(_accent_color.darkened(0.62), 0.28)
	var storm_horizon := Color("#3E1F47").lerp(_accent_color, 0.32)
	var storm_ambient := Color("#55668C").lerp(_secondary_color, 0.16)
	var storm_fog := Color("#2B2442").lerp(_accent_color, 0.22)

	env.background_color = (_env_snapshot["background_color"] as Color).lerp(storm_top, k)
	env.ambient_light_color = (_env_snapshot["ambient_light_color"] as Color).lerp(storm_ambient, k)
	env.ambient_light_energy = lerpf(float(_env_snapshot["ambient_light_energy"]), 0.62, k)
	env.fog_enabled = true if k > 0.05 else bool(_env_snapshot["fog_enabled"])
	env.fog_light_color = (_env_snapshot["fog_light_color"] as Color).lerp(storm_fog, k)
	env.fog_density = lerpf(float(_env_snapshot["fog_density"]), 0.0024, k)
	env.tonemap_exposure = lerpf(float(_env_snapshot["tonemap_exposure"]), 0.90, k)
	env.glow_enabled = true if k > 0.05 else bool(_env_snapshot["glow_enabled"])
	env.glow_intensity = lerpf(float(_env_snapshot["glow_intensity"]), 0.52, k)
	env.glow_bloom = lerpf(float(_env_snapshot["glow_bloom"]), 0.14, k)

	if bool(_env_snapshot.get("has_proc_sky", false)) and env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
		var sm := env.sky.sky_material as ProceduralSkyMaterial
		sm.sky_top_color = (_env_snapshot["sky_top_color"] as Color).lerp(storm_top, k)
		sm.sky_horizon_color = (_env_snapshot["sky_horizon_color"] as Color).lerp(storm_horizon, k)
		sm.ground_bottom_color = (_env_snapshot["ground_bottom_color"] as Color).lerp(Color("#1A1C28"), k)
		sm.ground_horizon_color = (_env_snapshot["ground_horizon_color"] as Color).lerp(storm_fog, k)
		sm.sky_curve = lerpf(float(_env_snapshot["sky_curve"]), 0.14, k)
	elif bool(_env_snapshot.get("has_shader_sky", false)) and env.sky != null and env.sky.sky_material is ShaderMaterial:
		var shm := env.sky.sky_material as ShaderMaterial
		if _env_snapshot.get("sky_top_color") is Color:
			shm.set_shader_parameter("sky_top_color", (_env_snapshot["sky_top_color"] as Color).lerp(storm_top, k))
		if _env_snapshot.get("sky_horizon_color") is Color:
			shm.set_shader_parameter("sky_horizon_color", (_env_snapshot["sky_horizon_color"] as Color).lerp(storm_horizon, k))
		if _env_snapshot.get("ground_bottom_color") is Color:
			shm.set_shader_parameter("ground_bottom_color", (_env_snapshot["ground_bottom_color"] as Color).lerp(Color("#1A1C28"), k))
		if _env_snapshot.get("ground_horizon_color") is Color:
			shm.set_shader_parameter("ground_horizon_color", (_env_snapshot["ground_horizon_color"] as Color).lerp(storm_fog, k))


func _restore_world_environment() -> void:
	if not _env_snapshot_saved:
		return
	if _world_env != null and is_instance_valid(_world_env) and _world_env.environment != null:
		var env := _world_env.environment
		env.background_color = _env_snapshot["background_color"] as Color
		env.ambient_light_color = _env_snapshot["ambient_light_color"] as Color
		env.ambient_light_energy = float(_env_snapshot["ambient_light_energy"])
		env.fog_enabled = bool(_env_snapshot["fog_enabled"])
		env.fog_light_color = _env_snapshot["fog_light_color"] as Color
		env.fog_density = float(_env_snapshot["fog_density"])
		env.tonemap_exposure = float(_env_snapshot["tonemap_exposure"])
		env.glow_enabled = bool(_env_snapshot["glow_enabled"])
		env.glow_intensity = float(_env_snapshot["glow_intensity"])
		env.glow_bloom = float(_env_snapshot["glow_bloom"])
		if bool(_env_snapshot.get("has_proc_sky", false)) and env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
			var sm := env.sky.sky_material as ProceduralSkyMaterial
			sm.sky_top_color = _env_snapshot["sky_top_color"] as Color
			sm.sky_horizon_color = _env_snapshot["sky_horizon_color"] as Color
			sm.ground_bottom_color = _env_snapshot["ground_bottom_color"] as Color
			sm.ground_horizon_color = _env_snapshot["ground_horizon_color"] as Color
			sm.sky_curve = float(_env_snapshot["sky_curve"])
		elif bool(_env_snapshot.get("has_shader_sky", false)) and env.sky != null and env.sky.sky_material is ShaderMaterial:
			var shm := env.sky.sky_material as ShaderMaterial
			if _env_snapshot.get("sky_top_color") is Color:
				shm.set_shader_parameter("sky_top_color", _env_snapshot["sky_top_color"])
			if _env_snapshot.get("sky_horizon_color") is Color:
				shm.set_shader_parameter("sky_horizon_color", _env_snapshot["sky_horizon_color"])
			if _env_snapshot.get("ground_bottom_color") is Color:
				shm.set_shader_parameter("ground_bottom_color", _env_snapshot["ground_bottom_color"])
			if _env_snapshot.get("ground_horizon_color") is Color:
				shm.set_shader_parameter("ground_horizon_color", _env_snapshot["ground_horizon_color"])
	_env_snapshot_saved = false
	_env_snapshot.clear()


# -----------------------------------------------------------------------------
# Procedural ArrayMesh Spectacle Builders (140 m Light Pillar, Beacon Rings,
# Weakpoint Shatter Shards, Golden Confetti Pool - ZERO Raw Primitives!)
# -----------------------------------------------------------------------------

static func _build_vertical_light_beam_mesh(
	radius_bottom: float,
	radius_top: float,
	height_m: float,
	radial_segments: int = 24,
	height_bands: int = 6,
	base_alpha: float = 0.85
) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var indices := PackedInt32Array()

	for b in range(height_bands + 1):
		var v_t: float = float(b) / float(height_bands)
		var y_val: float = v_t * height_m
		var r_val: float = lerpf(radius_bottom, radius_top, v_t)
		var alpha_val: float = base_alpha * pow(1.0 - v_t, 1.35)
		if b == 0:
			alpha_val = base_alpha
		for s in range(radial_segments + 1):
			var ang: float = (float(s) / float(radial_segments)) * TAU
			var ca: float = cos(ang)
			var sa: float = sin(ang)
			verts.append(Vector3(ca * r_val, y_val, sa * r_val))
			norms.append(Vector3(ca, 0.0, sa))
			cols.append(Color(1.0, 1.0, 1.0, alpha_val))

	var row_stride: int = radial_segments + 1
	for b in range(height_bands):
		for s in range(radial_segments):
			var i0: int = b * row_stride + s
			var i1: int = i0 + 1
			var i2: int = (b + 1) * row_stride + s
			var i3: int = i2 + 1
			indices.append(i0)
			indices.append(i2)
			indices.append(i1)
			indices.append(i1)
			indices.append(i2)
			indices.append(i3)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = indices

	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


static func _build_diamond_shard_mesh(rx: float = 0.26, ry: float = 0.42, rz: float = 0.14) -> ArrayMesh:
	## Sculpted bipyramid crystal/confetti diamond shard (pure ArrayMesh, ZERO raw primitives!).
	var verts := PackedVector3Array([
		Vector3(0.0, ry, 0.0),    # 0 top
		Vector3(rx, 0.0, 0.0),    # 1 +X
		Vector3(0.0, 0.0, rz),    # 2 +Z
		Vector3(-rx, 0.0, 0.0),   # 3 -X
		Vector3(0.0, 0.0, -rz),   # 4 -Z
		Vector3(0.0, -ry, 0.0),   # 5 bottom
	])
	var norms := PackedVector3Array([
		Vector3.UP,
		Vector3.RIGHT,
		Vector3.BACK,
		Vector3.LEFT,
		Vector3.FORWARD,
		Vector3.DOWN,
	])
	var indices := PackedInt32Array([
		0, 1, 2,
		0, 2, 3,
		0, 3, 4,
		0, 4, 1,
		5, 2, 1,
		5, 3, 2,
		5, 4, 3,
		5, 1, 4,
	])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = indices
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


static func _make_beam_mat(col: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = energy
	return mat


static func _make_particle_mat(col: Color, energy: float = 1.6) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = energy
	return mat


func _ensure_vfx_built() -> void:
	if _pillar_root != null and is_instance_valid(_pillar_root):
		return

	# 1. Colossal 140 m Double-Layered Vertical Resonance Light Pillar + Ground Beacon Rings
	_pillar_root = Node3D.new()
	_pillar_root.name = "ResonanceSkyPillarRoot"
	_pillar_root.visible = false
	add_child(_pillar_root)

	_pillar_inner_mat = _make_beam_mat(Color("#FFF2CC"), 3.2)
	_pillar_outer_mat = _make_beam_mat(_accent_color, 2.2)

	_pillar_inner_mi = MeshInstance3D.new()
	_pillar_inner_mi.name = "ResonancePillarInnerBeam"
	_pillar_inner_mi.mesh = _build_vertical_light_beam_mesh(PILLAR_INNER_RADIUS_M, PILLAR_INNER_RADIUS_M * 0.72, PILLAR_HEIGHT_M, 24, 6, 0.90)
	_pillar_inner_mi.material_override = _pillar_inner_mat
	_pillar_root.add_child(_pillar_inner_mi)

	_pillar_outer_mi = MeshInstance3D.new()
	_pillar_outer_mi.name = "ResonancePillarOuterSheath"
	_pillar_outer_mi.mesh = _build_vertical_light_beam_mesh(PILLAR_OUTER_RADIUS_M, PILLAR_OUTER_RADIUS_M * 1.45, PILLAR_HEIGHT_M, 28, 6, 0.44)
	_pillar_outer_mi.material_override = _pillar_outer_mat
	_pillar_root.add_child(_pillar_outer_mi)

	_collapse_flash_mat = _make_beam_mat(Color("#FFF7D6"), 4.0)
	_collapse_flash_mi = MeshInstance3D.new()
	_collapse_flash_mi.name = "PillarCollapseShockwaveFlash"
	_collapse_flash_mi.mesh = CoopBossCls._build_annulus_array_mesh(0.68, 1.0, 48, 0.14)
	_collapse_flash_mi.material_override = _collapse_flash_mat
	_collapse_flash_mi.position = Vector3(0.0, 0.18, 0.0)
	_collapse_flash_mi.visible = false
	_pillar_root.add_child(_collapse_flash_mi)

	_beacon_rings.clear()
	_beacon_ring_mats.clear()
	var shared_ring_mesh := CoopBossCls._build_annulus_array_mesh(0.90, 1.0, 44, 0.0)
	for i in range(BEACON_RING_COUNT):
		var rmat := _make_beam_mat(_secondary_color, 2.4)
		var rmi := MeshInstance3D.new()
		rmi.name = "GroundBeaconRing_%d" % (i + 1)
		rmi.mesh = shared_ring_mesh
		rmi.material_override = rmat
		rmi.position = Vector3(0.0, 0.10 + float(i) * 0.02, 0.0)
		_pillar_root.add_child(rmi)
		_beacon_rings.append(rmi)
		_beacon_ring_mats.append(rmat)

	# 2. Pooled Weakpoint Shatter Shards + Burst Shockwave Ring (ZERO runtime allocation!)
	_shatter_root = Node3D.new()
	_shatter_root.name = "WeakpointShatterVFXRoot"
	add_child(_shatter_root)

	_shatter_ring_mat = _make_beam_mat(UIKit.SHATTER_CRIMSON, 3.6)
	_shatter_ring_mi = MeshInstance3D.new()
	_shatter_ring_mi.name = "WeakpointShatterRing"
	_shatter_ring_mi.mesh = CoopBossCls._build_annulus_array_mesh(0.75, 1.0, 40, 0.12)
	_shatter_ring_mi.material_override = _shatter_ring_mat
	_shatter_ring_mi.visible = false
	_shatter_root.add_child(_shatter_ring_mi)

	var shard_mesh := _build_diamond_shard_mesh(0.28, 0.46, 0.16)
	var shard_mat_a := _make_particle_mat(UIKit.POISE_AMBER, 2.4)
	var shard_mat_b := _make_particle_mat(UIKit.SHATTER_CRIMSON.lightened(0.18), 2.6)
	_shatter_shards.clear()
	for i in range(SHATTER_SHARD_POOL_SIZE):
		var smi := MeshInstance3D.new()
		smi.name = "ShatterShard_%02d" % i
		smi.mesh = shard_mesh
		smi.material_override = shard_mat_a if (i % 2 == 0) else shard_mat_b
		smi.visible = false
		_shatter_root.add_child(smi)
		_shatter_shards.append({
			"node": smi,
			"vel": Vector3.ZERO,
			"spin": Vector3.ZERO,
			"ttl": 0.0,
			"max_ttl": 1.1,
		})

	# 3. Pooled Phase 3 Golden Resonance Confetti Shower (48 ArrayMesh ribbons, ZERO primitives!)
	_confetti_root = Node3D.new()
	_confetti_root.name = "CelebrationConfettiRoot"
	_confetti_root.visible = false
	add_child(_confetti_root)

	var confetti_mesh := _build_diamond_shard_mesh(0.18, 0.30, 0.05)
	var palette: Array[Color] = [
		UIKit.POISE_AMBER,
		Color("#FFF3B0"),
		UIKit.SIGNAL_TERRACOTTA.lightened(0.16),
		UIKit.COHERENCE_JADE.lightened(0.14),
	]
	var confetti_mats: Array[StandardMaterial3D] = []
	for col in palette:
		confetti_mats.append(_make_particle_mat(col, 1.7))

	_confetti_particles.clear()
	for i in range(CONFETTI_POOL_SIZE):
		var cmi := MeshInstance3D.new()
		cmi.name = "ConfettiShard_%02d" % i
		cmi.mesh = confetti_mesh
		cmi.material_override = confetti_mats[i % confetti_mats.size()]
		cmi.visible = false
		_confetti_root.add_child(cmi)
		_confetti_particles.append({
			"node": cmi,
			"vel": Vector3.ZERO,
			"spin": Vector3.ZERO,
			"phase": float(i) * 0.618 * TAU,
		})


func _configure_pillar_colors() -> void:
	if _pillar_outer_mat != null:
		_pillar_outer_mat.albedo_color = _accent_color
		_pillar_outer_mat.emission = _accent_color
	if _pillar_inner_mat != null:
		var core := _secondary_color.lerp(Color.WHITE, 0.55)
		_pillar_inner_mat.albedo_color = core
		_pillar_inner_mat.emission = core
	for rmat in _beacon_ring_mats:
		rmat.albedo_color = _secondary_color
		rmat.emission = _secondary_color


func _animate_sky_pillar(dt: float) -> void:
	if _pillar_root == null or not _pillar_root.visible:
		return
	var pulse: float = 1.0 + sin(_event_clock_s * 4.2) * 0.08
	if _pillar_inner_mi != null:
		_pillar_inner_mi.rotation.y += dt * 0.9
		_pillar_inner_mi.scale = Vector3(pulse, 1.0, pulse)
	if _pillar_outer_mi != null:
		_pillar_outer_mi.rotation.y -= dt * 0.55
		var op: float = 1.0 + sin(_event_clock_s * 2.8 + 1.1) * 0.12
		_pillar_outer_mi.scale = Vector3(op, 1.0, op)

	for i in range(_beacon_rings.size()):
		var ring_mi := _beacon_rings[i]
		var rmat := _beacon_ring_mats[i]
		var prog: float = fposmod(_event_clock_s * 0.42 + float(i) / float(BEACON_RING_COUNT), 1.0)
		var r_cur: float = lerpf(2.2, 15.0, prog)
		ring_mi.scale = Vector3(r_cur, 1.0, r_cur)
		ring_mi.rotation.y += dt * (0.4 + float(i) * 0.18)
		rmat.albedo_color.a = (1.0 - prog) * 0.85


func _animate_pillar_collapse() -> void:
	var p: float = clampf(1.0 - (_pillar_collapse_timer / PILLAR_COLLAPSE_DURATION_S), 0.0, 1.0)
	var shrink: float = maxf(0.02, 1.0 - p)
	if _pillar_inner_mi != null:
		_pillar_inner_mi.scale = Vector3(shrink, 1.0 + p * 0.15, shrink)
		_pillar_inner_mi.visible = p < 0.92
	if _pillar_outer_mi != null:
		_pillar_outer_mi.scale = Vector3(shrink * 1.4, 1.0, shrink * 1.4)
		_pillar_outer_mi.visible = p < 0.92
	for rmi in _beacon_rings:
		rmi.visible = false
	if _collapse_flash_mi != null:
		var flash_r: float = lerpf(2.0, 22.0, p)
		_collapse_flash_mi.scale = Vector3(flash_r, 1.0, flash_r)
		_collapse_flash_mi.visible = p < 0.98
		if _collapse_flash_mat != null:
			_collapse_flash_mat.albedo_color.a = (1.0 - p) * 0.92


func _spawn_weakpoint_shatter_burst(world_pos: Vector3) -> void:
	_ensure_vfx_built()
	_shatter_ring_timer = 0.65
	if _shatter_ring_mi != null:
		_shatter_ring_mi.position = world_pos
		_shatter_ring_mi.scale = Vector3(1.0, 1.0, 1.0)
		_shatter_ring_mi.visible = true

	for i in range(_shatter_shards.size()):
		var s: Dictionary = _shatter_shards[i]
		var smi := s["node"] as MeshInstance3D
		if smi == null:
			continue
		var ang: float = (float(i) / float(_shatter_shards.size())) * TAU + float(i % 3) * 0.21
		var spd: float = 5.5 + float(i % 5) * 2.1
		var up_v: float = 3.2 + float(i % 4) * 1.8
		smi.position = world_pos
		smi.rotation = Vector3(ang, ang * 1.3, 0.0)
		smi.scale = Vector3.ONE * (0.85 + float(i % 3) * 0.35)
		smi.visible = true
		s["vel"] = Vector3(cos(ang) * spd, up_v, sin(ang) * spd)
		s["spin"] = Vector3(4.0 + float(i % 3) * 1.5, 5.2, 3.6)
		s["ttl"] = 1.05
		s["max_ttl"] = 1.05


func _has_active_shatter_shards() -> bool:
	for s in _shatter_shards:
		if float(s.get("ttl", 0.0)) > 0.0:
			return true
	return false


func _step_shatter_vfx(dt: float) -> void:
	if _shatter_ring_timer > 0.0:
		_shatter_ring_timer = maxf(0.0, _shatter_ring_timer - dt)
		if _shatter_ring_mi != null:
			var p: float = clampf(1.0 - (_shatter_ring_timer / 0.65), 0.0, 1.0)
			var r: float = lerpf(1.4, 14.0, p)
			_shatter_ring_mi.scale = Vector3(r, 1.0, r)
			_shatter_ring_mi.visible = _shatter_ring_timer > 0.0
			if _shatter_ring_mat != null:
				_shatter_ring_mat.albedo_color.a = (1.0 - p) * 0.90

	for s in _shatter_shards:
		var ttl: float = float(s.get("ttl", 0.0))
		if ttl <= 0.0:
			continue
		ttl = maxf(0.0, ttl - dt)
		s["ttl"] = ttl
		var smi := s["node"] as MeshInstance3D
		if smi == null:
			continue
		if ttl <= 0.0:
			smi.visible = false
			continue
		var vel: Vector3 = s["vel"] as Vector3
		vel.y -= 13.5 * dt
		s["vel"] = vel
		smi.position += vel * dt
		if smi.position.y < 0.08:
			smi.position.y = 0.08
			vel.y = absf(vel.y) * 0.35
			s["vel"] = vel
		var spin: Vector3 = s["spin"] as Vector3
		smi.rotation += spin * dt
		var fade: float = clampf(ttl / float(s.get("max_ttl", 1.0)), 0.0, 1.0)
		smi.scale = Vector3.ONE * maxf(0.15, fade)


func _start_confetti_shower(center_pos: Vector3) -> void:
	_ensure_vfx_built()
	_confetti_root.position = center_pos
	_confetti_root.visible = true
	for i in range(_confetti_particles.size()):
		var c: Dictionary = _confetti_particles[i]
		var cmi := c["node"] as MeshInstance3D
		if cmi == null:
			continue
		var ang: float = (float(i) / float(_confetti_particles.size())) * TAU * 3.0
		var rad: float = 1.8 + fmod(float(i) * 1.37, 11.5)
		var h0: float = 4.0 + fmod(float(i) * 0.93, 12.5)
		cmi.position = Vector3(cos(ang) * rad, h0, sin(ang) * rad)
		cmi.rotation = Vector3(ang, ang * 0.7, ang * 1.1)
		cmi.scale = Vector3.ONE
		cmi.visible = true
		c["vel"] = Vector3(cos(ang) * 0.85, -1.65 - fmod(float(i) * 0.23, 1.4), sin(ang) * 0.85)
		c["spin"] = Vector3(2.8 + float(i % 3), 3.4, 2.2 + float(i % 2))


func _step_confetti_shower(dt: float) -> void:
	if _confetti_root == null or not _confetti_root.visible:
		return
	for c in _confetti_particles:
		var cmi := c["node"] as MeshInstance3D
		if cmi == null or not cmi.visible:
			continue
		var vel: Vector3 = c["vel"] as Vector3
		var ph: float = float(c.get("phase", 0.0))
		var sway_x: float = sin(_event_clock_s * 2.4 + ph) * 0.9
		var sway_z: float = cos(_event_clock_s * 2.1 + ph) * 0.9
		cmi.position += Vector3(vel.x + sway_x, vel.y, vel.z + sway_z) * dt
		cmi.rotation += (c["spin"] as Vector3) * dt
		if cmi.position.y < 0.15:
			cmi.position.y = 14.5


func _clear_active_vfx_only() -> void:
	if _pillar_root != null:
		_pillar_root.visible = false
	if _collapse_flash_mi != null:
		_collapse_flash_mi.visible = false
	if _confetti_root != null:
		_confetti_root.visible = false
		for c in _confetti_particles:
			var cmi := c["node"] as MeshInstance3D
			if cmi != null:
				cmi.visible = false


func _set_all_vfx_hidden() -> void:
	_clear_active_vfx_only()
	_shatter_ring_timer = 0.0
	if _shatter_ring_mi != null:
		_shatter_ring_mi.visible = false
	for s in _shatter_shards:
		s["ttl"] = 0.0
		var smi := s["node"] as MeshInstance3D
		if smi != null:
			smi.visible = false


# -----------------------------------------------------------------------------
# Compact Design System v2 Phase 1 Rally Alert Strip (y = 114..158 centered)
# -----------------------------------------------------------------------------

func _ensure_rally_hud_built() -> void:
	if _rally_hud_layer != null and is_instance_valid(_rally_hud_layer):
		return

	_rally_hud_layer = CanvasLayer.new()
	_rally_hud_layer.name = "CommunityEventHUDLayer"
	_rally_hud_layer.layer = 13
	add_child(_rally_hud_layer)

	var root_ctrl := Control.new()
	root_ctrl.name = "CommunityEventHUDRoot"
	root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rally_hud_layer.add_child(root_ctrl)

	_rally_panel = PanelContainer.new()
	_rally_panel.name = "CommunityRallyAlertPanel"
	_rally_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_rally_panel.offset_left = -236.0
	_rally_panel.offset_right = 236.0
	_rally_panel.offset_top = CoopBossCls.HUD_PANEL_TOP_Y
	_rally_panel.offset_bottom = CoopBossCls.HUD_PANEL_TOP_Y + 46.0
	_rally_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	_rally_panel.visible = false
	_rally_panel.add_theme_stylebox_override(
		"panel",
		UIKit.make_mitered_box(
			Color(UIKit.INK_OBSIDIAN.r, UIKit.INK_OBSIDIAN.g, UIKit.INK_OBSIDIAN.b, 0.92),
			UIKit.SHATTER_CRIMSON,
			1,
			3,
			12,
			6,
			8,
			Color(0.0, 0.0, 0.0, 0.36)
		)
	)
	root_ctrl.add_child(_rally_panel)

	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 10)
	_rally_panel.add_child(h)

	var txt_v := VBoxContainer.new()
	txt_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	txt_v.add_theme_constant_override("separation", 2)
	h.add_child(txt_v)

	_rally_title_lbl = UIKit.make_mono_label("CITY ANOMALY ALERT · RALLY IN 20.0s", 10, UIKit.SHATTER_CRIMSON.lightened(0.28), true)
	txt_v.add_child(_rally_title_lbl)

	_rally_sub_lbl = UIKit.make_mono_label("BOILER-HYDRANT LEVIATHAN EMERGING · ALLIES CONVERGING", 8, UIKit.PAPER_PARCHMENT, false)
	_rally_sub_lbl.clip_text = true
	txt_v.add_child(_rally_sub_lbl)

	_rally_skip_btn = Button.new()
	_rally_skip_btn.name = "TriggerRaidNowButton"
	_rally_skip_btn.text = "ENGAGE NOW"
	_rally_skip_btn.custom_minimum_size = Vector2(94.0, 26.0)
	_rally_skip_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_rally_skip_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_rally_skip_btn.add_theme_font_override("font", UIKit.font_mono_med())
	_rally_skip_btn.add_theme_font_size_override("font_size", 9)
	_rally_skip_btn.add_theme_color_override("font_color", Color.WHITE)
	_rally_skip_btn.add_theme_stylebox_override(
		"normal",
		UIKit.make_mitered_box(UIKit.SHATTER_CRIMSON, UIKit.HAIRLINE_IVORY, 1, 2, 8, 3)
	)
	_rally_skip_btn.add_theme_stylebox_override(
		"hover",
		UIKit.make_mitered_box(UIKit.SHATTER_CRIMSON.lightened(0.14), Color.WHITE, 1, 2, 8, 3)
	)
	_rally_skip_btn.pressed.connect(func(): trigger_raid_now(_sync_network))
	h.add_child(_rally_skip_btn)


func _refresh_rally_hud() -> void:
	if _rally_panel == null:
		return
	var show_rally: bool = (_phase == EventPhase.RALLY)
	_rally_panel.visible = show_rally
	if show_rally:
		_rally_title_lbl.text = "CITY ANOMALY ALERT · RALLY IN %.1fs" % _rally_remaining_s
		_rally_sub_lbl.text = "%s EMERGING · ALLIES CONVERGING ON BEACON" % _boss_name.to_upper()
