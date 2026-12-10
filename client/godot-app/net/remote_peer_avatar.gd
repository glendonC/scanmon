class_name RemotePeerAvatar
extends Node3D
## Live 3D Avatar for a Remote Human Peer in a Scanmon Shared Room (Godot 4.7.2 Mobile).
##
## Mounts the peer's live Pipeline 3B creature (`Pipeline3BAssembler.assemble_creature`),
## including Compounding Species dynamic Object-DNA rigid shells (`shell:<slug>`), accompanied by:
##  - Smooth 20 Hz dead-reckoning position & shortest-angle yaw interpolation
##  - Live skeletal locomotion, attack, hit-react, pet, and social emote playback
##  - Sleek billboarded Geist `Label3D` nametag (`MAYA · SHUTTERHOP`) with crisp outline & distance fade
##  - Material-family colored pulsing ground aura ring & optional orbiting companion trainer emblem
##  - Live `swap_blueprint(new_bp)` hot-swap with holographic scan-ring materialization pulse!

const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const TrainerCtrl = preload("res://combat/trainer_controller.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

const POS_SMOOTH_RATE: float = 14.0
const YAW_SMOOTH_RATE: float = 16.0
const MAX_EXTRAPOLATION_S: float = 0.18
const TELEPORT_SNAP_DIST_M: float = 12.0
const NAMETAG_FADE_START_M: float = 18.0
const NAMETAG_FADE_END_M: float = 36.0
const MATERIALIZE_PULSE_DURATION_S: float = 0.85
const ATTACK_PULSE_DURATION_S: float = 0.42
const EMOTE_POPUP_DURATION_S: float = 1.90

var peer_id: String = ""
var player_name: String = "TRAINER"
var species_id: String = ""
var species_name: String = ""
var dominant_material: String = "ceramic_mineral"
var pioneer_badge: bool = false
var show_trainer_emblem: bool = true
var theme_rim_tint: Color = Color(0.812, 0.902, 1.0)

var blueprint: Dictionary = {}
var rig_driver: RigDriver = null
var trainer_appearance: Dictionary = {}
var control_mode: String = "trainer"
var trainer_rig_root: Node3D = null
var coherence: float = 75.0
var poise: float = 74.0
var district: String = "manhattan_pilot"

# Dead-reckoning interpolation state
var _has_initial_pose: bool = false
var _target_pos: Vector3 = Vector3.ZERO
var _target_vel: Vector2 = Vector2.ZERO
var _target_yaw: float = 0.0
var _current_yaw: float = 0.0
var _time_since_net_update: float = 0.0
var _smoothed_speed_mps: float = 0.0
var _last_anim_state: String = "Idle_Breath"

# Cached creature height & colors
var _creature_height_m: float = 1.0
var _aura_base_color: Color = Color("#DE7A56")
var _aura_flash_color: Color = Color("#DE7A56")
var _aura_flash_t: float = 0.0
var _anim_time: float = 0.0
var pvp_highlight_active: bool = false
var pvp_team_color: Color = Color(1.0, 0.36, 0.24)

# Pre-allocated visual sub-nodes (zero runtime mesh/material leaks)
var _visuals_built: bool = false
var _aura_ring: MeshInstance3D = null
var _aura_mat: StandardMaterial3D = null

var _pulse_ring: MeshInstance3D = null
var _pulse_mat: StandardMaterial3D = null
var _pulse_mode: String = ""  # "materialize" | "attack" | ""
var _pulse_elapsed: float = 0.0
var _pulse_duration: float = MATERIALIZE_PULSE_DURATION_S
var _pulse_color: Color = Color(0.36, 0.85, 1.0)

var _emblem_root: Node3D = null
var _emblem_mesh: MeshInstance3D = null
var _emblem_mat: StandardMaterial3D = null

var _nametag_label: Label3D = null
var _emote_label: Label3D = null
var _emote_timer: float = 0.0

var _trainer_anim_player: AnimationPlayer = null
var _trainer_shadow: MeshInstance3D = null
var _trainer_current_anim: String = ""
var _trainer_action_timer: float = 0.0


var manual_step_only: bool = false


func _ready() -> void:
	_ensure_visuals_built()
	_refresh_nametag_and_palette()


func _process(delta: float) -> void:
	if not manual_step_only:
		step_interpolation(delta)


# -----------------------------------------------------------------------------
# Public Setup & Blueprint Hot-Swap API
# -----------------------------------------------------------------------------

func configure_peer(
	p_peer_id: String,
	p_player_name: String,
	p_blueprint: Dictionary,
	p_spawn_pos: Vector3 = Vector3.ZERO,
	p_rim_tint: Color = Color(0.812, 0.902, 1.0),
	p_pioneer_badge: bool = false
) -> bool:
	peer_id = p_peer_id.strip_edges()
	player_name = p_player_name.strip_edges().to_upper()
	if player_name.is_empty():
		player_name = peer_id.left(12).to_upper() if not peer_id.is_empty() else "TRAINER"
	theme_rim_tint = p_rim_tint
	pioneer_badge = p_pioneer_badge or _detect_pioneer_badge(p_blueprint)
	name = "RemotePeer_%s" % (peer_id if not peer_id.is_empty() else "Guest")

	_ensure_visuals_built()

	_target_pos = p_spawn_pos
	_target_vel = Vector2.ZERO
	_time_since_net_update = 0.0
	_has_initial_pose = true
	_set_world_pos(p_spawn_pos)

	if not p_blueprint.is_empty():
		return swap_blueprint(p_blueprint, false)

	_refresh_nametag_and_palette()
	return true


static func _sanitize_remote_blueprint(raw_bp: Dictionary) -> Dictionary:
	var bp: Dictionary = raw_bp.duplicate(true)
	var morph: Variant = bp.get("morphology", {})
	if typeof(morph) == TYPE_DICTIONARY:
		var m_dict: Dictionary = morph as Dictionary
		var parts: Variant = m_dict.get("modular_parts", {})
		if typeof(parts) == TYPE_DICTIONARY:
			var p_dict: Dictionary = parts as Dictionary
			for slot_key in p_dict.keys():
				var val: String = String(p_dict[slot_key]).strip_edges()
				if val.begins_with("shell:"):
					var slug := val.substr(6).strip_edges()
					if not Assembler.is_safe_shell_slug(slug):
						p_dict[slot_key] = "none"
	return bp


func swap_blueprint(new_bp: Dictionary, play_pulse: bool = true) -> bool:
	if new_bp.is_empty():
		return false
	_ensure_visuals_built()

	var safe_bp: Dictionary = _sanitize_remote_blueprint(new_bp)
	var assembled: RigDriver = Assembler.assemble_creature(safe_bp, theme_rim_tint)
	if assembled == null:
		push_warning("RemotePeerAvatar: Pipeline3BAssembler failed for peer=%s" % peer_id)
		return false

	# Safely detach & free previous rig immediately (prevents orphan leaks in runtime & headless)
	if rig_driver != null and is_instance_valid(rig_driver):
		if rig_driver.get_parent() != null:
			rig_driver.get_parent().remove_child(rig_driver)
		rig_driver.free()
		rig_driver = null

	blueprint = safe_bp
	species_id = String(blueprint.get("species_id", ""))
	species_name = String(blueprint.get("display_name", "Scanmon"))
	var tax: Variant = blueprint.get("taxonomy", {})
	if typeof(tax) == TYPE_DICTIONARY:
		dominant_material = String((tax as Dictionary).get("dominant_material", "ceramic_mineral"))
	else:
		dominant_material = "ceramic_mineral"
	pioneer_badge = _detect_pioneer_badge(blueprint)

	rig_driver = assembled
	add_child(rig_driver)
	rig_driver.rotation.y = _current_yaw
	_sync_trainer_and_creature_layout()

	var cap_spec: Dictionary = rig_driver.get_capsule_spec()
	var morph: Variant = blueprint.get("morphology", {})
	var morph_h: float = float((morph as Dictionary).get("height_m", 1.0)) if typeof(morph) == TYPE_DICTIONARY else 1.0
	_creature_height_m = clampf(float(cap_spec.get("height_m", morph_h)), 0.55, 2.6)

	_refresh_nametag_and_palette()

	if play_pulse:
		_trigger_materialize_pulse()
		rig_driver.trigger_squash_impulse(0.80)
		rig_driver.trigger_status_glow(_aura_base_color.lightened(0.28), 0.85)
		_play_trainer_action("Toss_Deploy", 0.85)
		if pioneer_badge:
			_show_emote_callout("★ NEW DISCOVERY", Color(1.0, 0.88, 0.42))
		else:
			_show_emote_callout("MATERIALIZED", _aura_base_color.lightened(0.35))

	return true


func apply_trainer_appearance(
	p_trainer_appearance: Dictionary,
	p_control_mode: String = "trainer"
) -> bool:
	## Mounts and customizes the remote peer's sculpted Custom Human Trainer (`hero_trainer.glb`)
	## beside their Scanmon (0 raw primitives!). Returns false cleanly when empty for 100% back-compat.
	if p_trainer_appearance.is_empty():
		return false
	_ensure_visuals_built()

	trainer_appearance = TrainerCtrl.sanitize_profile(p_trainer_appearance)
	var mode_raw := p_control_mode.strip_edges().to_lower()
	if mode_raw.is_empty():
		mode_raw = String(p_trainer_appearance.get("control_mode", "trainer")).strip_edges().to_lower()
	control_mode = "synchro" if mode_raw == "synchro" else "trainer"

	if trainer_rig_root == null or not is_instance_valid(trainer_rig_root):
		trainer_rig_root = TrainerCtrl.instantiate_trainer_rig()
		if trainer_rig_root == null:
			return false
		trainer_rig_root.name = "RemoteHumanTrainer"
		add_child(trainer_rig_root)
		_trainer_anim_player = TrainerCtrl._find_animation_player(trainer_rig_root)

	if _trainer_shadow == null or not is_instance_valid(_trainer_shadow):
		_trainer_shadow = MeshInstance3D.new()
		_trainer_shadow.name = "RemoteTrainerContactShadow"
		_trainer_shadow.mesh = TrainerCtrl.build_contact_shadow_mesh(0.44, 0.36, 22)
		_trainer_shadow.material_override = TrainerCtrl.build_contact_shadow_material()
		_trainer_shadow.position = Vector3(0.0, 0.014, 0.0)
		_trainer_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_trainer_shadow)

	TrainerCtrl.apply_trainer_appearance(trainer_rig_root, trainer_appearance)
	_sync_trainer_and_creature_layout()
	if _trainer_current_anim.is_empty():
		_play_trainer_locomotion(0.0)
	_refresh_nametag_and_palette()
	return true


func has_trainer_rig() -> bool:
	return trainer_rig_root != null and is_instance_valid(trainer_rig_root)


func has_raw_primitives() -> bool:
	return TrainerCtrl.subtree_has_raw_primitives(self)


# -----------------------------------------------------------------------------
# Live Network State, Locomotion, Combat & Emote API
# -----------------------------------------------------------------------------

func apply_network_state(state: Dictionary) -> void:
	if state.is_empty():
		return

	if state.has("pos"):
		var parsed_pos := _parse_vec3(state["pos"], _target_pos)
		if not _has_initial_pose or _get_world_pos().distance_to(parsed_pos) > TELEPORT_SNAP_DIST_M:
			_set_world_pos(parsed_pos)
			_has_initial_pose = true
		_target_pos = parsed_pos

	if state.has("vel"):
		_target_vel = _parse_vec2(state["vel"], Vector2.ZERO)

	if state.has("yaw"):
		var next_yaw: float = float(state["yaw"])
		if not _has_initial_pose:
			_current_yaw = next_yaw
		_target_yaw = next_yaw

	if state.has("coherence"):
		coherence = float(state["coherence"])
	if state.has("poise"):
		poise = float(state["poise"])
	if state.has("district"):
		district = String(state["district"])
	if state.has("control_mode"):
		var next_mode := "synchro" if String(state["control_mode"]).strip_edges().to_lower() == "synchro" else "trainer"
		if next_mode != control_mode:
			control_mode = next_mode
			_sync_trainer_and_creature_layout()

	_time_since_net_update = 0.0

	if state.has("anim_state"):
		var anim_s: String = String(state["anim_state"])
		if anim_s != _last_anim_state:
			_last_anim_state = anim_s
			if anim_s == "Attack_Strike":
				trigger_attack("Kinetic")
			elif anim_s == "Hit_React":
				trigger_hit_react("Kinetic")
			elif anim_s == "Pet":
				trigger_pet_reaction()
			else:
				set_locomotion(_target_vel.length(), anim_s)


func set_locomotion(speed_mps: float, anim_state: String = "") -> void:
	var eff_speed: float = maxf(0.0, speed_mps)
	if anim_state == "Walk_Cycle" and eff_speed < 0.5:
		eff_speed = 2.6
	elif anim_state == "Idle_Breath":
		eff_speed = 0.0
	if rig_driver != null and is_instance_valid(rig_driver):
		rig_driver.set_locomotion_speed(eff_speed)


func trigger_attack(channel: String = "Kinetic", target_pos: Vector3 = Vector3.ZERO) -> void:
	var ch_col: Color = UIKit.get_channel_color(channel)
	if target_pos != Vector3.ZERO:
		var delta_xz := Vector2(target_pos.x - _get_world_pos().x, target_pos.z - _get_world_pos().z)
		if delta_xz.length_squared() > 0.04:
			_target_yaw = atan2(delta_xz.x, delta_xz.y)

	if rig_driver != null and is_instance_valid(rig_driver):
		rig_driver.trigger_attack_pose(0.42)
		rig_driver.trigger_status_glow(ch_col.lightened(0.22), 0.78)
	_play_trainer_action("Command_Point", 0.72)

	_aura_flash_color = ch_col.lightened(0.25)
	_aura_flash_t = 0.45
	_start_pulse("attack", ch_col.lightened(0.18), ATTACK_PULSE_DURATION_S)


func trigger_hit_react(channel: String = "Kinetic") -> void:
	var ch_col: Color = UIKit.get_channel_color(channel)
	if rig_driver != null and is_instance_valid(rig_driver):
		rig_driver.trigger_hit_react(ch_col.lightened(0.25))
	_aura_flash_color = Color(1.0, 0.48, 0.34)
	_aura_flash_t = 0.38


func trigger_pet_reaction() -> void:
	if rig_driver != null and is_instance_valid(rig_driver):
		rig_driver.trigger_pet_reaction()
	_aura_flash_color = Color(1.0, 0.86, 0.48)
	_aura_flash_t = 0.75
	_show_emote_callout("♥ PET!", Color(1.0, 0.90, 0.58))


func trigger_emote(kind: String) -> void:
	match kind.strip_edges().to_lower():
		"pet":
			trigger_pet_reaction()
		"wave":
			if rig_driver != null and is_instance_valid(rig_driver):
				rig_driver.trigger_squash_impulse(1.16)
				rig_driver.trigger_status_glow(Color(0.55, 0.90, 1.0), 0.50)
			_play_trainer_action("Cheer", 1.10)
			_aura_flash_color = Color(0.55, 0.90, 1.0)
			_aura_flash_t = 0.55
			_show_emote_callout("WAVE!", Color(0.75, 0.95, 1.0))
		"challenge":
			if rig_driver != null and is_instance_valid(rig_driver):
				rig_driver.trigger_attack_pose(0.36)
				rig_driver.trigger_status_glow(Color(1.0, 0.52, 0.28), 0.75)
			_play_trainer_action("Command_Point", 0.85)
			_aura_flash_color = Color(1.0, 0.52, 0.28)
			_aura_flash_t = 0.65
			_start_pulse("attack", Color(1.0, 0.52, 0.28), 0.48)
			_show_emote_callout("SPAR?", Color(1.0, 0.70, 0.46))
		"cheer":
			if rig_driver != null and is_instance_valid(rig_driver):
				rig_driver.trigger_pet_reaction()
				rig_driver.trigger_squash_impulse(1.22)
			_play_trainer_action("Cheer", 1.35)
			_aura_flash_color = Color(0.45, 0.96, 0.72)
			_aura_flash_t = 0.70
			_show_emote_callout("CHEER!", Color(0.62, 1.0, 0.80))
		_:
			if rig_driver != null and is_instance_valid(rig_driver):
				rig_driver.trigger_squash_impulse(1.10)


func set_trainer_emblem_visible(visible_flag: bool) -> void:
	show_trainer_emblem = visible_flag
	if _emblem_root != null:
		_emblem_root.visible = show_trainer_emblem


func get_nametag_text() -> String:
	return _nametag_label.text if _nametag_label != null else ""


func get_current_yaw() -> float:
	return _current_yaw


func set_pvp_highlight(active: bool, team_color: Color = Color(1.0, 0.36, 0.24)) -> void:
	pvp_highlight_active = active
	pvp_team_color = team_color
	if active:
		_aura_flash_color = team_color.lightened(0.18)
		_aura_flash_t = maxf(_aura_flash_t, 0.45)


func get_lock_on_world_pos() -> Vector3:
	return _get_world_pos() + Vector3(0.0, clampf(_creature_height_m * 0.58, 0.55, 1.35), 0.0)


func is_telegraphing_attack() -> bool:
	return _pulse_mode == "attack"


func show_pvp_callout(text: String, color: Color) -> void:
	_show_emote_callout(text, color)


# -----------------------------------------------------------------------------
# Frame-Rate-Independent Dead-Reckoning & Procedural Animation Step
# -----------------------------------------------------------------------------

func step_interpolation(delta: float) -> void:
	if delta <= 0.0:
		return
	_anim_time += delta
	_time_since_net_update += delta

	# 1. Bounded 20 Hz dead-reckoning position interpolation
	var prev_pos: Vector3 = _get_world_pos()
	if _has_initial_pose:
		var extrap_t: float = minf(_time_since_net_update, MAX_EXTRAPOLATION_S)
		var dr_target := Vector3(
			_target_pos.x + _target_vel.x * extrap_t,
			_target_pos.y,
			_target_pos.z + _target_vel.y * extrap_t
		)
		var alpha_pos: float = 1.0 - exp(-POS_SMOOTH_RATE * delta)
		var next_pos: Vector3 = prev_pos.lerp(dr_target, alpha_pos)
		_set_world_pos(next_pos)

		var step_horiz: float = Vector2(next_pos.x - prev_pos.x, next_pos.z - prev_pos.z).length()
		var inst_speed: float = step_horiz / maxf(delta, 0.001)
		var target_speed: float = maxf(inst_speed, _target_vel.length() if _time_since_net_update < 0.25 else 0.0)
		_smoothed_speed_mps = lerpf(_smoothed_speed_mps, target_speed, clampf(delta * 10.0, 0.0, 1.0))

	# 2. Shortest-angle yaw interpolation & live Trainer + Scanmon animation sync
	var alpha_yaw: float = 1.0 - exp(-YAW_SMOOTH_RATE * delta)
	_current_yaw = lerp_angle(_current_yaw, _target_yaw, alpha_yaw)
	if rig_driver != null and is_instance_valid(rig_driver):
		rig_driver.rotation.y = _current_yaw
		rig_driver.set_locomotion_speed(_smoothed_speed_mps)
		# In standalone headless tests outside SceneTree, drive creature breathing manually
		if not is_inside_tree():
			rig_driver.step_procedural(delta)
	if trainer_rig_root != null and is_instance_valid(trainer_rig_root):
		trainer_rig_root.rotation.y = _current_yaw
		_sync_trainer_and_creature_layout()
		if _trainer_action_timer > 0.0:
			_trainer_action_timer = maxf(0.0, _trainer_action_timer - delta)
			if _trainer_action_timer <= 0.0:
				_play_trainer_locomotion(_smoothed_speed_mps)
		else:
			_play_trainer_locomotion(_smoothed_speed_mps)

	# 3. Ground aura ring soft breathing + action color flash (or crisp PvP fighter highlight)
	if _aura_ring != null and _aura_mat != null:
		var breath_sc: float = 1.0 + sin(_anim_time * 2.8) * 0.04
		var flash_boost: float = 0.0
		var col: Color = pvp_team_color if pvp_highlight_active else _aura_base_color
		if _aura_flash_t > 0.0:
			_aura_flash_t = maxf(0.0, _aura_flash_t - delta)
			flash_boost = clampf(_aura_flash_t * 1.4, 0.0, 1.0)
			col = col.lerp(_aura_flash_color, flash_boost)
		var pvp_sc: float = 1.18 if pvp_highlight_active else 1.0
		_aura_ring.scale = Vector3((breath_sc + flash_boost * 0.14) * pvp_sc, 1.0, (breath_sc + flash_boost * 0.14) * pvp_sc)
		_aura_mat.albedo_color = Color(col.r, col.g, col.b, (0.64 if pvp_highlight_active else 0.42) + flash_boost * 0.30)
		_aura_mat.emission = col
		_aura_mat.emission_energy_multiplier = (1.15 if pvp_highlight_active else 0.55) + flash_boost * 1.45

	# 4. Orbiting companion trainer emblem
	if _emblem_root != null and show_trainer_emblem:
		var orbit_a: float = _anim_time * 1.35
		var emblem_h: float = _effective_avatar_height() + 0.14
		_emblem_root.position = Vector3(
			cos(orbit_a) * 0.48,
			emblem_h + sin(_anim_time * 3.1) * 0.05,
			sin(orbit_a) * 0.48
		)
		if _emblem_mesh != null:
			_emblem_mesh.rotation.y = _anim_time * 2.2

	# 5. Materialization scan sweep / attack ring pulse
	if not _pulse_mode.is_empty() and _pulse_ring != null and _pulse_mat != null:
		_pulse_elapsed += delta
		var t: float = clampf(_pulse_elapsed / maxf(_pulse_duration, 0.05), 0.0, 1.0)
		if _pulse_mode == "materialize":
			# Vertical rising holographic ring sweeping over newly swapped creature
			var y_sweep: float = lerpf(0.04, _creature_height_m + 0.32, t)
			var ring_sc: float = lerpf(0.75, 1.42, sin(t * PI))
			_pulse_ring.position.y = y_sweep
			_pulse_ring.scale = Vector3(ring_sc, 1.0, ring_sc)
			var a: float = sin(t * PI) * 0.88
			_pulse_mat.albedo_color = Color(_pulse_color.r, _pulse_color.g, _pulse_color.b, a)
			_pulse_mat.emission = _pulse_color
			_pulse_mat.emission_energy_multiplier = 2.2 * (1.0 - t * 0.4)
		elif _pulse_mode == "attack":
			# Expanding ground shockwave accent ring
			var ring_sc_a: float = lerpf(0.85, 2.65, 1.0 - pow(1.0 - t, 2.0))
			_pulse_ring.position.y = 0.06
			_pulse_ring.scale = Vector3(ring_sc_a, 1.0, ring_sc_a)
			var a_att: float = (1.0 - t) * 0.85
			_pulse_mat.albedo_color = Color(_pulse_color.r, _pulse_color.g, _pulse_color.b, a_att)
			_pulse_mat.emission = _pulse_color
			_pulse_mat.emission_energy_multiplier = 2.4 * (1.0 - t)

		if t >= 1.0:
			_pulse_mode = ""
			_pulse_ring.visible = false

	# 6. Overhead nametag distance-fade & emote callout float
	_update_nametag_fade_and_emote(delta)


# -----------------------------------------------------------------------------
# Internal Visual Construction & Helpers
# -----------------------------------------------------------------------------

func _ensure_visuals_built() -> void:
	if _visuals_built:
		return
	_visuals_built = true

	# 1. Material-family Ground Aura Ring (100% procedural ArrayMesh, 0 raw primitives!)
	var aura_mesh := TrainerCtrl.build_aperture_ring_mesh(0.46, 0.56, 28, 0.014)

	_aura_mat = StandardMaterial3D.new()
	_aura_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_aura_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_aura_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_aura_mat.albedo_color = Color(0.87, 0.48, 0.34, 0.42)
	_aura_mat.emission_enabled = true
	_aura_mat.emission = Color(0.87, 0.48, 0.34)
	_aura_mat.emission_energy_multiplier = 0.65

	_aura_ring = MeshInstance3D.new()
	_aura_ring.name = "GroundAuraRing"
	_aura_ring.mesh = aura_mesh
	_aura_ring.material_override = _aura_mat
	_aura_ring.position = Vector3(0.0, 0.025, 0.0)
	_aura_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_aura_ring)

	# 2. Pre-allocated Materialization / Attack Pulse Ring (100% procedural ArrayMesh!)
	var pulse_mesh := TrainerCtrl.build_aperture_ring_mesh(0.52, 0.60, 28, 0.018)

	_pulse_mat = StandardMaterial3D.new()
	_pulse_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pulse_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pulse_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pulse_mat.albedo_color = Color(0.40, 0.88, 1.0, 0.0)
	_pulse_mat.emission_enabled = true
	_pulse_mat.emission = Color(0.40, 0.88, 1.0)
	_pulse_mat.emission_energy_multiplier = 2.0

	_pulse_ring = MeshInstance3D.new()
	_pulse_ring.name = "PulseRingVFX"
	_pulse_ring.mesh = pulse_mesh
	_pulse_ring.material_override = _pulse_mat
	_pulse_ring.visible = false
	_pulse_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_pulse_ring)

	# 3. Optional Companion Trainer Emblem (faceted ArrayMesh diamond crest, 0 raw primitives!)
	_emblem_root = Node3D.new()
	_emblem_root.name = "TrainerEmblem"
	_emblem_root.visible = show_trainer_emblem
	add_child(_emblem_root)

	var prism := _build_octahedron_diamond_mesh(0.075, 0.095)

	_emblem_mat = StandardMaterial3D.new()
	_emblem_mat.roughness = 0.18
	_emblem_mat.metallic = 0.45
	_emblem_mat.emission_enabled = true
	_emblem_mat.emission_energy_multiplier = 0.95

	_emblem_mesh = MeshInstance3D.new()
	_emblem_mesh.name = "EmblemDiamond"
	_emblem_mesh.mesh = prism
	_emblem_mesh.material_override = _emblem_mat
	_emblem_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_emblem_root.add_child(_emblem_mesh)

	# 4. Sleek Billboarded 3D Nametag (`MAYA · SHUTTERHOP`)
	_nametag_label = Label3D.new()
	_nametag_label.name = "PeerNametag"
	_nametag_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_nametag_label.shaded = false
	_nametag_label.pixel_size = 0.0046
	_nametag_label.font_size = 34
	_nametag_label.outline_size = 10
	_nametag_label.modulate = Color(1.0, 1.0, 1.0, 0.96)
	_nametag_label.outline_modulate = Color(0.06, 0.09, 0.14, 0.92)
	var geist_med: Font = ScanmonDS.font_face(ScanmonDS.Face.MEDIUM)
	if geist_med != null:
		_nametag_label.font = geist_med
	_nametag_label.position = Vector3(0.0, 1.48, 0.0)
	add_child(_nametag_label)

	# 5. Ephemeral Emote / Materialization Callout Label3D
	_emote_label = Label3D.new()
	_emote_label.name = "EmoteCallout"
	_emote_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_emote_label.shaded = false
	_emote_label.pixel_size = 0.0042
	_emote_label.font_size = 30
	_emote_label.outline_size = 8
	_emote_label.outline_modulate = Color(0.05, 0.07, 0.11, 0.92)
	if geist_med != null:
		_emote_label.font = geist_med
	_emote_label.visible = false
	add_child(_emote_label)


func _refresh_nametag_and_palette() -> void:
	var pal: Dictionary = UIKit.get_material_palette(dominant_material)
	_aura_base_color = pal.get("field", Color("#DE7A56"))

	if _aura_mat != null:
		_aura_mat.albedo_color = Color(_aura_base_color.r, _aura_base_color.g, _aura_base_color.b, 0.44)
		_aura_mat.emission = _aura_base_color

	if _emblem_mat != null:
		var emblem_col: Color = Color("#F5C85B") if pioneer_badge else _aura_base_color.lightened(0.18)
		_emblem_mat.albedo_color = emblem_col
		_emblem_mat.emission = emblem_col

	if _nametag_label != null:
		var prefix: String = "★ " if pioneer_badge else ""
		var sp_upper: String = species_name.strip_edges().to_upper()
		if sp_upper.is_empty():
			_nametag_label.text = "%s%s" % [prefix, player_name]
		else:
			_nametag_label.text = "%s%s · %s" % [prefix, player_name, sp_upper]
		_nametag_label.position = Vector3(0.0, _effective_avatar_height() + 0.44, 0.0)


func _effective_avatar_height() -> float:
	if has_trainer_rig():
		return maxf(_creature_height_m, TrainerCtrl.TRAINER_HEIGHT_M)
	return _creature_height_m


func _sync_trainer_and_creature_layout() -> void:
	if not has_trainer_rig():
		if rig_driver != null and is_instance_valid(rig_driver):
			rig_driver.position = Vector3.ZERO
		return
	var fwd := Vector3(sin(_current_yaw), 0.0, cos(_current_yaw))
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	if control_mode == "synchro":
		var sideline := -right * 1.32 - fwd * 0.82
		trainer_rig_root.position = sideline
		if _trainer_shadow != null and is_instance_valid(_trainer_shadow):
			_trainer_shadow.position = Vector3(sideline.x, 0.014, sideline.z)
		if rig_driver != null and is_instance_valid(rig_driver):
			rig_driver.position = Vector3.ZERO
	else:
		trainer_rig_root.position = Vector3.ZERO
		if _trainer_shadow != null and is_instance_valid(_trainer_shadow):
			_trainer_shadow.position = Vector3(0.0, 0.014, 0.0)
		if rig_driver != null and is_instance_valid(rig_driver):
			rig_driver.position = right * 1.16 + fwd * 0.52


func _play_trainer_locomotion(speed_mps: float) -> void:
	if _trainer_anim_player == null or not is_instance_valid(_trainer_anim_player):
		return
	var target_clip: String = "Idle"
	var speed_sc: float = 1.0
	if speed_mps > 6.2:
		target_clip = "Sprint"
		speed_sc = clampf(speed_mps / 6.8, 0.90, 1.45)
	elif speed_mps > 0.35:
		target_clip = "Walk"
		speed_sc = clampf(speed_mps / 4.0, 0.80, 1.40)
	if not _trainer_anim_player.has_animation(target_clip):
		return
	if _trainer_current_anim != target_clip or not _trainer_anim_player.is_playing():
		_trainer_anim_player.play(target_clip, 0.14)
		_trainer_current_anim = target_clip
	_trainer_anim_player.speed_scale = speed_sc


func _play_trainer_action(clip_name: String, duration_s: float) -> void:
	if _trainer_anim_player == null or not is_instance_valid(_trainer_anim_player):
		return
	if not _trainer_anim_player.has_animation(clip_name):
		return
	_trainer_action_timer = maxf(0.15, duration_s)
	_trainer_anim_player.speed_scale = 1.0
	_trainer_anim_player.play(clip_name, 0.08)
	_trainer_current_anim = clip_name


static func _build_octahedron_diamond_mesh(radius: float, half_height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.0, half_height, 0.0)
	var bot := Vector3(0.0, -half_height, 0.0)
	var v0 := Vector3(radius, 0.0, 0.0)
	var v1 := Vector3(0.0, 0.0, radius)
	var v2 := Vector3(-radius, 0.0, 0.0)
	var v3 := Vector3(0.0, 0.0, -radius)
	var tris := [
		[top, v0, v1], [top, v1, v2], [top, v2, v3], [top, v3, v0],
		[bot, v1, v0], [bot, v2, v1], [bot, v3, v2], [bot, v0, v3],
	]
	for tri in tris:
		var n: Vector3 = ((tri[1] - tri[0]).cross(tri[2] - tri[0])).normalized()
		st.set_normal(n)
		st.add_vertex(tri[0])
		st.set_normal(n)
		st.add_vertex(tri[1])
		st.set_normal(n)
		st.add_vertex(tri[2])
	return st.commit()


func _trigger_materialize_pulse() -> void:
	_start_pulse("materialize", _aura_base_color.lightened(0.32), MATERIALIZE_PULSE_DURATION_S)


func _start_pulse(mode: String, col: Color, duration_s: float) -> void:
	if _pulse_ring == null or _pulse_mat == null:
		return
	_pulse_mode = mode
	_pulse_elapsed = 0.0
	_pulse_duration = maxf(0.1, duration_s)
	_pulse_color = col
	_pulse_ring.visible = true
	_pulse_ring.position = Vector3(0.0, 0.05, 0.0)
	_pulse_ring.scale = Vector3.ONE


func _show_emote_callout(text: String, tint: Color) -> void:
	if _emote_label == null:
		return
	_emote_label.text = text
	_emote_label.modulate = Color(tint.r, tint.g, tint.b, 1.0)
	_emote_label.position = Vector3(0.0, _effective_avatar_height() + 0.70, 0.0)
	_emote_label.visible = true
	_emote_timer = EMOTE_POPUP_DURATION_S


func _update_nametag_fade_and_emote(delta: float) -> void:
	var fade_alpha: float = 1.0
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			var cam := vp.get_camera_3d()
			if cam != null:
				var dist: float = cam.global_position.distance_to(global_position)
				if dist >= NAMETAG_FADE_END_M:
					fade_alpha = 0.0
				elif dist > NAMETAG_FADE_START_M:
					fade_alpha = 1.0 - ((dist - NAMETAG_FADE_START_M) / (NAMETAG_FADE_END_M - NAMETAG_FADE_START_M))

	if _nametag_label != null:
		_nametag_label.visible = fade_alpha > 0.02
		_nametag_label.modulate.a = fade_alpha * 0.96
		_nametag_label.outline_modulate.a = fade_alpha * 0.92

	if _emote_label != null and _emote_timer > 0.0:
		_emote_timer = maxf(0.0, _emote_timer - delta)
		var norm_rem: float = clampf(_emote_timer / EMOTE_POPUP_DURATION_S, 0.0, 1.0)
		var rise: float = (1.0 - norm_rem) * 0.34
		_emote_label.position.y = _effective_avatar_height() + 0.70 + rise
		var em_alpha: float = minf(1.0, norm_rem * 2.5) * fade_alpha
		_emote_label.modulate.a = em_alpha
		_emote_label.outline_modulate.a = em_alpha * 0.92
		if _emote_timer <= 0.0:
			_emote_label.visible = false


func _get_world_pos() -> Vector3:
	return global_position if is_inside_tree() else position


func _set_world_pos(p: Vector3) -> void:
	if is_inside_tree():
		global_position = p
	else:
		position = p


static func _parse_vec3(raw: Variant, fallback: Vector3) -> Vector3:
	if raw is Vector3:
		return raw as Vector3
	if typeof(raw) == TYPE_ARRAY:
		var arr := raw as Array
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return fallback


static func _parse_vec2(raw: Variant, fallback: Vector2) -> Vector2:
	if raw is Vector2:
		return raw as Vector2
	if typeof(raw) == TYPE_ARRAY:
		var arr := raw as Array
		if arr.size() >= 2:
			return Vector2(float(arr[0]), float(arr[1]))
	return fallback


static func _detect_pioneer_badge(bp: Dictionary) -> bool:
	if bp.is_empty():
		return false
	var tax: Variant = bp.get("taxonomy", {})
	if typeof(tax) == TYPE_DICTIONARY:
		var t := tax as Dictionary
		var tier := String(t.get("discovery_rarity_tier", "")).to_lower()
		var zone := String(t.get("match_zone", "")).to_lower()
		if tier == "pioneer" or zone == "first_discovery" or zone == "first_discovery_genesis":
			return true
	var morph: Variant = bp.get("morphology", {})
	if typeof(morph) == TYPE_DICTIONARY:
		var parts: Variant = (morph as Dictionary).get("modular_parts", {})
		if typeof(parts) == TYPE_DICTIONARY:
			var p := parts as Dictionary
			if String(p.get("back_shell", "")).begins_with("shell:") or String(p.get("head_crest", "")).begins_with("shell:"):
				return true
	return false
