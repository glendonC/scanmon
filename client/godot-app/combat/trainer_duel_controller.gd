class_name TrainerDuelController
extends Node
## Flagship Interactive 1v1, 2v2 & 3v3 Multi-Scanmon Squad Duel Controller (Godot 4.7.2).
##
## Transforms every Global City NPC Trainer (NYC, Tokyo, London, Seoul) into a real-time
## action-RPG 1v1, 2v2, or 3v3 Multi-Scanmon Squad Battle right inside the plaza/street:
##   - Deterministic integer Coherence (80..95) & Poise (70..85) scaled from each
##     Scanmon's real Pipeline 3B blueprint (exact integer milli-unit math, 0 float drift!).
##   - 1v1 default (`start_duel`) + full 2v2/3v3 Squad Duels (`start_squad_duel`) spawning
##     flanking rival partner Scanmon via Pipeline 3B `assemble_creature()` (0 raw primitives!).
##   - Coordinated staggered telegraphed attacks (strictly 1 heavy telegraph at a time so
##     combat stays readable, crisp, and fair for Perfect Dodge Witch-Time!).
##   - Hit any active squad member (nearest alive or explicit target index via
##     `apply_player_hit` / `apply_squad_member_hit`), auto-cycling Lock-On when one is KO'd!
##   - Scaled XP rewards (80 for 1v1, 110 for 2v2, 140 for 3v3) & strict 0-orphan cleanup!
##   - 100% procedural ArrayMesh telegraph rings, guard ring & stun halo (0 raw primitives!).

const NPCTrainersCls = preload("res://world/nyc_npc_trainers.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const DAGExecutor = preload("res://sim_core/ability_dag_executor.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

signal duel_started(trainer_id: String, display_title: String, coherence: int, coherence_max: int, poise: int, poise_max: int)
signal duel_stats_updated(display_title: String, coherence: int, coherence_max: int, poise: int, poise_max: int, staggered: bool, status_tags: Array)
signal duel_attack_telegraph(origin: Vector3, dir: Vector3, pattern: String, channel: String, radius_m: float)
signal duel_attack_execute(origin: Vector3, target_pos: Vector3, channel: String, damage_bp: int, radius_m: float, move_name: String)
signal duel_coherence_break(trainer_id: String, world_pos: Vector3)
signal duel_victory(trainer_id: String, trainer_name: String, species_name: String, duration_s: float, max_style_rank: String)
signal duel_ended(trainer_id: String, player_won: bool)

# Multi-Squad Duel Signals
signal squad_member_ko(member_idx: int, species_name: String, remaining_alive: int, total_squad_size: int)
signal squad_target_switched(new_target_idx: int, opponent_node: Node3D, display_title: String)
signal squad_duel_victory(trainer_id: String, trainer_name: String, squad_size: int, reward_xp: int, duration_s: float, max_style_rank: String)

enum DuelState {
	IDLE,
	CIRCLE_STALK,
	TELEGRAPH,
	EXECUTE,
	GUARD_STANCE,
	RECOVER,
	STAGGERED,
}

const STAGGER_DURATION_S: float = 3.6
const DEFAULT_STATUS_DURATION_S: float = 7.0
const PERFECT_DODGE_WINDOW_S: float = 0.36
const MAX_ARENA_LEASH_M: float = 34.0
const SQUAD_INTER_ATTACK_CD_S: float = 0.55
const RANK_ORDER: PackedStringArray = ["D", "C", "B", "A", "S", "S+"]
const WAVE5_FIXTURE_PATH: String = "res://assets/fixtures/wave5_discovered_species.json"

const XP_DUEL_1V1: int = 80
const XP_DUEL_2V2: int = 110
const XP_DUEL_3V3: int = 140

## Bespoke 3-move species kits for all 10 Global City NPC Trainers + companion species!
const TRAINER_MOVESETS: Dictionary = {
	"trainer_maya": [
		{
			"name": "Flashbulb Glare",
			"pattern": "BEAM_CONE",
			"channel": "Optical",
			"windup_s": 0.62,
			"execute_s": 0.28,
			"recover_s": 0.72,
			"radius_m": 3.4,
			"range_m": 7.8,
			"damage_bp": 11000,
			"poise_bp": 16000,
			"knockback": 4.6,
			"color": Color("#FFE46B"),
		},
		{
			"name": "Shutter Snap",
			"pattern": "LUNGE",
			"channel": "Kinetic",
			"windup_s": 0.48,
			"execute_s": 0.24,
			"recover_s": 0.64,
			"radius_m": 2.1,
			"range_m": 5.4,
			"damage_bp": 10000,
			"poise_bp": 18000,
			"knockback": 5.0,
			"color": Color("#FFA838"),
		},
		{
			"name": "Full Exposure",
			"pattern": "RING_BURST",
			"channel": "Optical",
			"windup_s": 0.78,
			"execute_s": 0.30,
			"recover_s": 0.88,
			"radius_m": 4.4,
			"range_m": 4.6,
			"damage_bp": 14000,
			"poise_bp": 22000,
			"knockback": 6.0,
			"color": Color("#FFF2A8"),
		},
	],
	"trainer_devon": [
		{
			"name": "Heel-Counter Kick",
			"pattern": "LUNGE",
			"channel": "Kinetic",
			"windup_s": 0.52,
			"execute_s": 0.24,
			"recover_s": 0.62,
			"radius_m": 2.2,
			"range_m": 6.2,
			"damage_bp": 11000,
			"poise_bp": 18000,
			"knockback": 5.5,
			"color": Color("#FF843B"),
		},
		{
			"name": "Fresh-Tread Slick",
			"pattern": "PUDDLE_DASH",
			"channel": "Fluid",
			"windup_s": 0.60,
			"execute_s": 0.30,
			"recover_s": 0.68,
			"radius_m": 3.1,
			"range_m": 6.4,
			"damage_bp": 10000,
			"poise_bp": 15000,
			"knockback": 4.4,
			"color": Color("#3CC8FF"),
		},
		{
			"name": "Apex Stride",
			"pattern": "WEAVE_TRIPLE",
			"channel": "Kinetic",
			"windup_s": 0.58,
			"execute_s": 0.48,
			"recover_s": 0.78,
			"radius_m": 2.6,
			"range_m": 6.8,
			"damage_bp": 13000,
			"poise_bp": 20000,
			"knockback": 5.6,
			"color": Color("#F5D042"),
		},
	],
	"trainer_marcus": [
		{
			"name": "Quilt Tremor",
			"pattern": "RING_BURST",
			"channel": "Acoustic",
			"windup_s": 0.74,
			"execute_s": 0.30,
			"recover_s": 0.80,
			"radius_m": 4.1,
			"range_m": 4.4,
			"damage_bp": 12000,
			"poise_bp": 24000,
			"knockback": 5.8,
			"color": Color("#F2C45A"),
		},
		{
			"name": "Bolster Guard",
			"pattern": "GUARD_STANCE",
			"channel": "Kinetic",
			"windup_s": 0.56,
			"execute_s": 0.24,
			"guard_s": 0.88,
			"recover_s": 1.15,
			"radius_m": 2.5,
			"range_m": 4.0,
			"damage_bp": 8000,
			"poise_bp": 14000,
			"knockback": 4.8,
			"color": Color("#6CE0A0"),
		},
		{
			"name": "Cushion Slam",
			"pattern": "SLAM_LEAP",
			"channel": "Kinetic",
			"windup_s": 0.68,
			"execute_s": 0.32,
			"recover_s": 0.92,
			"radius_m": 3.2,
			"range_m": 5.8,
			"damage_bp": 14000,
			"poise_bp": 26000,
			"knockback": 6.4,
			"color": Color("#F59B4E"),
		},
	],
	"trainer_clara": [
		{
			"name": "Brass Filament Beam",
			"pattern": "BEAM_CONE",
			"channel": "Thermal",
			"windup_s": 0.64,
			"execute_s": 0.28,
			"recover_s": 0.74,
			"radius_m": 2.8,
			"range_m": 8.4,
			"damage_bp": 12000,
			"poise_bp": 17000,
			"knockback": 4.8,
			"color": Color("#FF8833"),
		},
		{
			"name": "Shade Pulse",
			"pattern": "RING_BURST",
			"channel": "Optical",
			"windup_s": 0.70,
			"execute_s": 0.28,
			"recover_s": 0.76,
			"radius_m": 4.2,
			"range_m": 4.6,
			"damage_bp": 11000,
			"poise_bp": 18000,
			"knockback": 5.2,
			"color": Color("#F7DC6F"),
		},
		{
			"name": "Kiln Flare",
			"pattern": "RING_BURST",
			"channel": "Thermal",
			"windup_s": 0.76,
			"execute_s": 0.32,
			"recover_s": 0.88,
			"radius_m": 3.8,
			"range_m": 5.2,
			"damage_bp": 15000,
			"poise_bp": 22000,
			"knockback": 6.0,
			"color": Color("#FF5E2B"),
		},
	],
	"trainer_kenji": [
		{
			"name": "Driver Thump",
			"pattern": "RING_BURST",
			"channel": "Acoustic",
			"windup_s": 0.64,
			"execute_s": 0.28,
			"recover_s": 0.72,
			"radius_m": 4.0,
			"range_m": 5.0,
			"damage_bp": 12000,
			"poise_bp": 20000,
			"knockback": 5.4,
			"color": Color("#FF4B72"),
		},
		{
			"name": "Coiled Cord Static",
			"pattern": "BEAM_CONE",
			"channel": "Electric",
			"windup_s": 0.60,
			"execute_s": 0.26,
			"recover_s": 0.70,
			"radius_m": 3.0,
			"range_m": 7.6,
			"damage_bp": 11000,
			"poise_bp": 17000,
			"knockback": 4.8,
			"color": Color("#38D6FF"),
		},
		{
			"name": "Twin-Driver Crescendo",
			"pattern": "LUNGE",
			"channel": "Acoustic",
			"windup_s": 0.56,
			"execute_s": 0.26,
			"recover_s": 0.74,
			"radius_m": 2.4,
			"range_m": 5.8,
			"damage_bp": 13000,
			"poise_bp": 22000,
			"knockback": 5.6,
			"color": Color("#F5A642"),
		},
	],
	"trainer_hana": [
		{
			"name": "Prism Bolt",
			"pattern": "BEAM_CONE",
			"channel": "Optical",
			"windup_s": 0.62,
			"execute_s": 0.26,
			"recover_s": 0.72,
			"radius_m": 3.0,
			"range_m": 8.0,
			"damage_bp": 11000,
			"poise_bp": 16000,
			"knockback": 4.5,
			"color": Color("#FF9CC2"),
		},
		{
			"name": "Caustic Split",
			"pattern": "RING_BURST",
			"channel": "Optical",
			"windup_s": 0.70,
			"execute_s": 0.28,
			"recover_s": 0.76,
			"radius_m": 4.2,
			"range_m": 4.8,
			"damage_bp": 12000,
			"poise_bp": 18000,
			"knockback": 5.0,
			"color": Color("#FFE680"),
		},
		{
			"name": "Facet Lunge",
			"pattern": "LUNGE",
			"channel": "Kinetic",
			"windup_s": 0.54,
			"execute_s": 0.24,
			"recover_s": 0.68,
			"radius_m": 2.2,
			"range_m": 5.6,
			"damage_bp": 11000,
			"poise_bp": 17000,
			"knockback": 4.8,
			"color": Color("#A8E6FF"),
		},
	],
	"trainer_arthur": [
		{
			"name": "Second-Hand Snap",
			"pattern": "LUNGE",
			"channel": "Kinetic",
			"windup_s": 0.52,
			"execute_s": 0.24,
			"recover_s": 0.66,
			"radius_m": 2.3,
			"range_m": 5.8,
			"damage_bp": 11000,
			"poise_bp": 19000,
			"knockback": 5.2,
			"color": Color("#E6B84C"),
		},
		{
			"name": "Crystal Glare Dial",
			"pattern": "BEAM_CONE",
			"channel": "Optical",
			"windup_s": 0.62,
			"execute_s": 0.28,
			"recover_s": 0.72,
			"radius_m": 3.1,
			"range_m": 7.6,
			"damage_bp": 12000,
			"poise_bp": 17000,
			"knockback": 4.8,
			"color": Color("#FFF0A6"),
		},
		{
			"name": "Escapement Stopclock",
			"pattern": "RING_BURST",
			"channel": "Acoustic",
			"windup_s": 0.72,
			"execute_s": 0.30,
			"recover_s": 0.80,
			"radius_m": 4.0,
			"range_m": 4.8,
			"damage_bp": 13000,
			"poise_bp": 23000,
			"knockback": 5.8,
			"color": Color("#F5C85B"),
		},
	],
	"trainer_priya": [
		{
			"name": "Pluck Snap",
			"pattern": "LUNGE",
			"channel": "Acoustic",
			"windup_s": 0.54,
			"execute_s": 0.24,
			"recover_s": 0.66,
			"radius_m": 2.3,
			"range_m": 5.6,
			"damage_bp": 11000,
			"poise_bp": 18000,
			"knockback": 5.0,
			"color": Color("#45C486"),
		},
		{
			"name": "Soundhole Drone",
			"pattern": "RING_BURST",
			"channel": "Acoustic",
			"windup_s": 0.68,
			"execute_s": 0.28,
			"recover_s": 0.76,
			"radius_m": 4.1,
			"range_m": 4.8,
			"damage_bp": 12000,
			"poise_bp": 21000,
			"knockback": 5.4,
			"color": Color("#F2C45A"),
		},
		{
			"name": "Open Chord Crescendo",
			"pattern": "BEAM_CONE",
			"channel": "Acoustic",
			"windup_s": 0.64,
			"execute_s": 0.28,
			"recover_s": 0.76,
			"radius_m": 3.2,
			"range_m": 7.4,
			"damage_bp": 13000,
			"poise_bp": 20000,
			"knockback": 5.6,
			"color": Color("#7BE8B4"),
		},
	],
	"trainer_minjun": [
		{
			"name": "Arc Coil Snap",
			"pattern": "LUNGE",
			"channel": "Electric",
			"windup_s": 0.52,
			"execute_s": 0.24,
			"recover_s": 0.64,
			"radius_m": 2.3,
			"range_m": 6.0,
			"damage_bp": 11000,
			"poise_bp": 18000,
			"knockback": 5.2,
			"color": Color("#38D6FF"),
		},
		{
			"name": "Static Feedback",
			"pattern": "RING_BURST",
			"channel": "Electric",
			"windup_s": 0.66,
			"execute_s": 0.28,
			"recover_s": 0.74,
			"radius_m": 4.1,
			"range_m": 4.8,
			"damage_bp": 12000,
			"poise_bp": 20000,
			"knockback": 5.4,
			"color": Color("#64EAFF"),
		},
		{
			"name": "Overdrive Surge",
			"pattern": "BEAM_CONE",
			"channel": "Electric",
			"windup_s": 0.62,
			"execute_s": 0.28,
			"recover_s": 0.76,
			"radius_m": 3.0,
			"range_m": 7.8,
			"damage_bp": 14000,
			"poise_bp": 21000,
			"knockback": 5.8,
			"color": Color("#F5D042"),
		},
	],
	"trainer_sora": [
		{
			"name": "Pluck Snap",
			"pattern": "LUNGE",
			"channel": "Acoustic",
			"windup_s": 0.54,
			"execute_s": 0.24,
			"recover_s": 0.66,
			"radius_m": 2.3,
			"range_m": 5.6,
			"damage_bp": 11000,
			"poise_bp": 18000,
			"knockback": 5.0,
			"color": Color("#F2A83B"),
		},
		{
			"name": "Hanok Resonance",
			"pattern": "RING_BURST",
			"channel": "Acoustic",
			"windup_s": 0.68,
			"execute_s": 0.28,
			"recover_s": 0.76,
			"radius_m": 4.1,
			"range_m": 4.8,
			"damage_bp": 12000,
			"poise_bp": 21000,
			"knockback": 5.4,
			"color": Color("#FFD66B"),
		},
		{
			"name": "Open Chord Crescendo",
			"pattern": "BEAM_CONE",
			"channel": "Acoustic",
			"windup_s": 0.64,
			"execute_s": 0.28,
			"recover_s": 0.76,
			"radius_m": 3.2,
			"range_m": 7.4,
			"damage_bp": 13000,
			"poise_bp": 20000,
			"knockback": 5.6,
			"color": Color("#FF9D42"),
		},
	],
}

# Public deterministic integer opponent combat telemetry (always mirrors active locked-on squad member!)
var coherence: int = 0
var coherence_max: int = 90
var poise: int = 0
var poise_max: int = 80
var is_staggered: bool = false
var stagger_timer: float = 0.0
var status_tags: Array[String] = []

# Multi-Scanmon Opponent Squad Roster (size 1 for 1v1, 2 for 2v2, 3 for 3v3)
var opponent_squad: Array[Dictionary] = []

# Active duel participants & references
var _npc_trainers: NPCTrainersCls = null
var _duel_active: bool = false
var _active_trainer_id: String = ""
var _trainer_name: String = ""
var _species_name: String = ""
var _display_title: String = ""
var _opponent_node: Node3D = null
var _companion_driver: RigDriver = null

var _duel_squad_size: int = 1
var _last_duel_squad_size: int = 1
var _last_victory_reward_xp: int = 0
var _active_target_idx: int = 0
var _active_attacker_idx: int = -1
var _squad_turn_cursor: int = 0
var _squad_global_attack_cd: float = 0.0
var _duel_elapsed_s: float = 0.0
var _arena_center: Vector3 = Vector3.ZERO

# Style rank & victory tracking
var _defeated_trainer_ids: Array[String] = []
var _max_style_rank_idx: int = 0
var _internal_style_points: int = 0
var _player_hits_landed: int = 0

# Pre-allocated 3D world-space telegraph, Coherence Break visuals & extra squad root (0 raw primitives!)
var _visuals_root: Node3D = null
var _squad_extras_root: Node3D = null
var _telegraph_ring: MeshInstance3D = null
var _telegraph_inner_ring: MeshInstance3D = null
var _telegraph_fill_disc: MeshInstance3D = null
var _telegraph_lane_root: Node3D = null
var _telegraph_lane_strip: MeshInstance3D = null
var _telegraph_ring_mat: StandardMaterial3D = null
var _telegraph_inner_mat: StandardMaterial3D = null
var _telegraph_fill_mat: StandardMaterial3D = null
var _telegraph_lane_mat: StandardMaterial3D = null

var _stun_halo_root: Node3D = null
var _stun_pips: Array[MeshInstance3D] = []
var _stun_halo_angle: float = 0.0
var _guard_ring: MeshInstance3D = null
var _guard_ring_mat: StandardMaterial3D = null


func _ready() -> void:
	_ensure_visuals_built()


func _exit_tree() -> void:
	_cleanup_extra_squad_nodes(true)


# =============================================================================
# Public Duel Lifecycle & Multi-Squad Query API
# =============================================================================

func bind_npc_trainers(trainers_mgr: NPCTrainersCls) -> void:
	_npc_trainers = trainers_mgr


func start_duel_with_nearest(
	player_pos: Vector3,
	trainers_mgr: NPCTrainersCls = null,
	max_dist_m: float = 8.5,
	squad_size: int = 1
) -> Dictionary:
	var mgr: NPCTrainersCls = trainers_mgr if trainers_mgr != null else _npc_trainers
	if mgr == null:
		return {"accepted": false, "reason": "no_trainers_manager"}
	_npc_trainers = mgr
	var nearest := mgr.get_nearest_interactable_trainer(player_pos, max_dist_m)
	if nearest.is_empty():
		return {"accepted": false, "reason": "no_trainer_in_range"}
	return start_duel(String(nearest["trainer_id"]), mgr, player_pos, squad_size)


func start_duel(
	trainer_id: String,
	trainers_mgr: NPCTrainersCls = null,
	player_pos: Vector3 = Vector3.ZERO,
	squad_size: int = 1
) -> Dictionary:
	return _start_duel_internal(trainer_id, trainers_mgr, squad_size, [], player_pos)


func start_squad_duel(
	trainer_id: String,
	trainers_mgr: NPCTrainersCls = null,
	squad_size: int = 2,
	extra_blueprints: Array = [],
	player_pos: Vector3 = Vector3.ZERO
) -> Dictionary:
	return _start_duel_internal(trainer_id, trainers_mgr, squad_size, extra_blueprints, player_pos)


func _start_duel_internal(
	trainer_id: String,
	trainers_mgr: NPCTrainersCls,
	squad_size: int,
	extra_blueprints: Array,
	player_pos: Vector3
) -> Dictionary:
	var mgr: NPCTrainersCls = trainers_mgr if trainers_mgr != null else _npc_trainers
	if mgr == null:
		return {"accepted": false, "reason": "no_trainers_manager"}
	_npc_trainers = mgr
	_ensure_visuals_built()

	var tr: Dictionary = mgr.get_trainer_by_id(trainer_id)
	if tr.is_empty():
		return {"accepted": false, "reason": "unknown_trainer_id"}

	if _duel_active:
		cancel_duel()
	_cleanup_extra_squad_nodes(true)

	var clamped_size: int = clampi(squad_size, 1, 3)
	_duel_squad_size = clamped_size
	_last_duel_squad_size = clamped_size
	_active_trainer_id = String(tr["id"])
	_trainer_name = String(tr["name"])
	_species_name = String(tr["species_name"])

	var primary_bp: Dictionary = (tr.get("blueprint", {}) as Dictionary).duplicate(true)
	var primary_node: Node3D = mgr.get_trainer_companion_node(_active_trainer_id)
	var primary_driver: RigDriver = mgr.get_trainer_companion_driver(_active_trainer_id)

	var start_cp: Vector3 = tr.get("comp_pos", tr.get("pos", Vector3.ZERO)) as Vector3
	if primary_node != null and is_instance_valid(primary_node):
		start_cp = primary_node.position
	start_cp = Vector3(start_cp.x, 0.0, start_cp.z)
	_arena_center = start_cp

	var to_p := Vector3(player_pos.x - start_cp.x, 0.0, player_pos.z - start_cp.z)
	var init_fwd := to_p.normalized() if to_p.length_squared() > 0.01 else Vector3(sin(float(tr.get("comp_yaw", 0.0))), 0.0, cos(float(tr.get("comp_yaw", 0.0))))
	var init_yaw: float = atan2(init_fwd.x, init_fwd.z)
	var init_right := Vector3(init_fwd.z, 0.0, -init_fwd.x)

	# Switch NPC Trainer into live sideline cheering mode
	mgr.set_trainer_duel_mode(_active_trainer_id, true)

	# Build unified opponent_squad (Member 0 = Trainer's primary companion; Members 1..2 = Pipeline 3B flankers!)
	opponent_squad.clear()
	var used_species_ids: Dictionary = {}
	var prim_sid := String(primary_bp.get("species_id", tr.get("species_id", ""))).to_lower()
	if not prim_sid.is_empty():
		used_species_ids[prim_sid] = true

	var m0 := _create_squad_member_record(
		0,
		true,
		primary_bp,
		_species_name,
		primary_node,
		primary_driver,
		start_cp,
		init_yaw,
		0.0,
		0.65
	)
	opponent_squad.append(m0)

	if clamped_size > 1:
		var fallback_catalog := _load_species_catalog()
		var flank_offsets: Array[Vector3] = []
		var flank_angles: Array[float] = []
		if clamped_size == 2:
			flank_offsets = [init_right * 2.6 - init_fwd * 1.1]
			flank_angles = [0.68]
		else:
			flank_offsets = [
				-init_right * 2.55 - init_fwd * 1.25,
				init_right * 2.55 - init_fwd * 1.25,
			]
			flank_angles = [-0.74, 0.74]

		for ex_i in range(clamped_size - 1):
			var member_idx: int = ex_i + 1
			var ex_bp: Dictionary = _pick_extra_squad_blueprint(ex_i, extra_blueprints, fallback_catalog, used_species_ids)
			var ex_sid := String(ex_bp.get("species_id", "")).to_lower()
			if not ex_sid.is_empty():
				used_species_ids[ex_sid] = true
			var ex_name: String = String(ex_bp.get("display_name", "Partner %d" % member_idx))
			var ex_pos := Vector3(start_cp.x + flank_offsets[ex_i].x, 0.0, start_cp.z + flank_offsets[ex_i].z)

			var ex_anchor := NPCTrainersCls.TrainerCompanionAnchor.new()
			ex_anchor.name = "SquadPartner_%d_%s" % [member_idx, ex_name]
			ex_anchor.trainer_id = _active_trainer_id
			ex_anchor.species_name = ex_name
			ex_anchor.position = ex_pos
			ex_anchor.rotation.y = init_yaw
			_squad_extras_root.add_child(ex_anchor)

			# Strictly assemble extra squad partners via Pipeline 3B (0 raw primitives!)
			var ex_drv: RigDriver = null
			if not ex_bp.is_empty():
				ex_drv = Assembler.assemble_creature(ex_bp, Color("#CFE6FF"))
				if ex_drv != null:
					ex_drv.name = "Pipeline3B_%s" % ex_name
					ex_anchor.add_child(ex_drv)

			var m_extra := _create_squad_member_record(
				member_idx,
				false,
				ex_bp,
				ex_name,
				ex_anchor,
				ex_drv,
				ex_pos,
				init_yaw,
				flank_angles[ex_i],
				1.15 + float(ex_i) * 0.45
			)
			opponent_squad.append(m_extra)

	_active_target_idx = 0
	_active_attacker_idx = -1
	_squad_turn_cursor = 0
	_squad_global_attack_cd = 0.0
	_duel_active = true
	_duel_elapsed_s = 0.0
	_max_style_rank_idx = 0
	_internal_style_points = 0
	_player_hits_landed = 0
	_hide_all_visuals()

	_sync_active_target_mirror()
	_sync_all_member_anchors()

	duel_started.emit(_active_trainer_id, _display_title, coherence, coherence_max, poise, poise_max)
	duel_stats_updated.emit(_display_title, coherence, coherence_max, poise, poise_max, is_staggered, status_tags.duplicate())

	return {
		"accepted": true,
		"trainer_id": _active_trainer_id,
		"trainer_name": _trainer_name,
		"species_name": _species_name,
		"display_title": _display_title,
		"squad_size": _duel_squad_size,
		"opponent_count": opponent_squad.size(),
		"reward_xp": get_squad_reward_xp(_duel_squad_size),
		"coherence": coherence,
		"coherence_max": coherence_max,
		"poise": poise,
		"poise_max": poise_max,
		"opponent_node": _opponent_node,
		"opponent_nodes": get_all_opponent_nodes(),
		"moves_count": (opponent_squad[0]["moveset"] as Array).size(),
	}


func is_duel_active() -> bool:
	return _duel_active


func get_active_trainer_id() -> String:
	return _active_trainer_id if _duel_active else ""


func get_display_title() -> String:
	return _display_title if _duel_active else ""


func get_duel_squad_size() -> int:
	return _duel_squad_size if _duel_active else 0


func get_last_duel_squad_size() -> int:
	return _last_duel_squad_size


func get_squad_reward_xp(squad_size: int = -1) -> int:
	var sz: int = squad_size if squad_size > 0 else (_duel_squad_size if _duel_active else _last_duel_squad_size)
	if sz >= 3:
		return XP_DUEL_3V3
	if sz == 2:
		return XP_DUEL_2V2
	return XP_DUEL_1V1


func get_last_victory_reward_xp() -> int:
	return _last_victory_reward_xp


func get_opponent_squad() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m in opponent_squad:
		out.append({
			"index": int(m["index"]),
			"node": m["node"],
			"rig": m["rig"],
			"coherence": int(m["coherence"]),
			"coherence_max": int(m["coherence_max"]),
			"poise": int(m["poise"]),
			"poise_max": int(m["poise_max"]),
			"blueprint": (m["blueprint"] as Dictionary).duplicate(true),
			"display_name": String(m["display_name"]),
			"species_name": String(m["species_name"]),
			"ko": bool(m["ko"]),
			"is_staggered": bool(m["is_staggered"]),
			"is_primary": bool(m["is_primary"]),
			"status_tags": (m["status_tags"] as Array[String]).duplicate(),
			"state": _duel_state_name_for(int(m["state"])),
		})
	return out


func get_alive_opponent_count() -> int:
	if not _duel_active:
		return 0
	var alive: int = 0
	for m in opponent_squad:
		if not bool(m["ko"]):
			alive += 1
	return alive


func get_all_opponent_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	if not _duel_active:
		return out
	for m in opponent_squad:
		var n: Node3D = m.get("node", null)
		if n != null and is_instance_valid(n):
			out.append(n)
	return out


func get_alive_opponent_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	if not _duel_active:
		return out
	for m in opponent_squad:
		if bool(m["ko"]):
			continue
		var n: Node3D = m.get("node", null)
		if n != null and is_instance_valid(n):
			out.append(n)
	return out


func get_active_target_index() -> int:
	return _active_target_idx if _duel_active else -1


func select_target_index(target_idx: int) -> bool:
	if not _duel_active or target_idx < 0 or target_idx >= opponent_squad.size():
		return false
	if bool(opponent_squad[target_idx]["ko"]):
		return false
	if _active_target_idx != target_idx:
		_active_target_idx = target_idx
		_sync_active_target_mirror()
		squad_target_switched.emit(_active_target_idx, _opponent_node, _display_title)
		duel_stats_updated.emit(_display_title, coherence, coherence_max, poise, poise_max, is_staggered, status_tags.duplicate())
	return true


func select_nearest_alive_target(world_pos: Vector3) -> int:
	if not _duel_active:
		return -1
	var best_idx: int = _find_nearest_alive_member_index(world_pos)
	if best_idx >= 0:
		select_target_index(best_idx)
	return best_idx


func get_opponent_node() -> Node3D:
	if not _duel_active:
		return null
	if _opponent_node != null and is_instance_valid(_opponent_node):
		return _opponent_node
	return null


func is_telegraphing_attack() -> bool:
	if not _duel_active:
		return false
	for m in opponent_squad:
		if not bool(m["ko"]) and int(m["state"]) == DuelState.TELEGRAPH:
			return true
	return false


func is_in_perfect_dodge_window() -> bool:
	if not _duel_active:
		return false
	for m in opponent_squad:
		if not bool(m["ko"]) and _member_in_perfect_dodge_window(m):
			return true
	return false


func is_in_punish_window() -> bool:
	if not _duel_active:
		return false
	var m := _get_active_target_member()
	if not m.is_empty() and (bool(m["punish_window_active"]) or bool(m["is_staggered"])):
		return true
	for entry in opponent_squad:
		if not bool(entry["ko"]) and (bool(entry["punish_window_active"]) or bool(entry["is_staggered"])):
			return true
	return false


func get_current_move_info() -> Dictionary:
	if not _duel_active:
		return {}
	var m: Dictionary = {}
	if _active_attacker_idx >= 0 and _active_attacker_idx < opponent_squad.size() and not bool(opponent_squad[_active_attacker_idx]["ko"]):
		m = opponent_squad[_active_attacker_idx]
	else:
		m = _get_active_target_member()
	if m.is_empty() or (m["current_move"] as Dictionary).is_empty():
		return {}
	var mv: Dictionary = m["current_move"] as Dictionary
	return {
		"move_name": String(mv.get("name", "")),
		"pattern": String(mv.get("pattern", "")),
		"channel": String(mv.get("channel", "Kinetic")),
		"radius_m": float(m["attack_radius_m"]),
		"origin": m["attack_origin"] as Vector3,
		"dir": m["attack_dir"] as Vector3,
		"target_pos": m["attack_target_pos"] as Vector3,
		"state": _duel_state_name_for(int(m["state"])),
		"time_remaining": maxf(0.0, float(m["state_timer"])),
		"attacker_index": int(m["index"]),
	}


func get_defeated_trainer_ids() -> Array[String]:
	return _defeated_trainer_ids.duplicate()


func record_style_rank(rank: String) -> void:
	var norm: String = rank.strip_edges().to_upper()
	var idx: int = RANK_ORDER.find(norm)
	if idx > _max_style_rank_idx:
		_max_style_rank_idx = idx


func get_ability_context_flags(surface_flags: int = 0) -> int:
	return _get_member_ability_context_flags(surface_flags, _active_target_idx)


func cancel_duel() -> void:
	if not _duel_active:
		return
	var ended_id: String = _active_trainer_id
	_duel_active = false
	_active_attacker_idx = -1
	is_staggered = false
	stagger_timer = 0.0
	_hide_all_visuals()
	_restore_primary_member_visuals()
	_cleanup_extra_squad_nodes(true)
	opponent_squad.clear()
	if _npc_trainers != null and is_instance_valid(_npc_trainers):
		_npc_trainers.set_trainer_duel_mode(ended_id, false)
	_active_trainer_id = ""
	_opponent_node = null
	_companion_driver = null
	duel_ended.emit(ended_id, false)


# =============================================================================
# Deterministic Integer Player Hit Intake (1v1 & Multi-Squad Targetable!)
# =============================================================================

func apply_player_hit(
	damage_bp: int,
	poise_bp: int,
	knockback: Vector3 = Vector3.ZERO,
	channel: String = "Kinetic",
	tags: Array = [],
	tint: Color = Color(0.35, 0.88, 1.0),
	hit_world_pos: Vector3 = Vector3.INF
) -> Dictionary:
	if not _duel_active:
		return {"accepted": false, "victory": false}

	var target_idx: int = _active_target_idx
	if hit_world_pos != Vector3.INF and is_finite(hit_world_pos.x) and is_finite(hit_world_pos.z):
		var near_idx: int = _find_nearest_alive_member_index(hit_world_pos)
		if near_idx >= 0:
			target_idx = near_idx
			if target_idx != _active_target_idx:
				select_target_index(target_idx)
	elif target_idx < 0 or target_idx >= opponent_squad.size() or bool(opponent_squad[target_idx]["ko"]):
		target_idx = _find_first_alive_member_index()
		if target_idx >= 0:
			select_target_index(target_idx)

	return apply_squad_member_hit(target_idx, damage_bp, poise_bp, knockback, channel, tags, tint)


func apply_squad_member_hit(
	target_idx: int,
	damage_bp: int,
	poise_bp: int,
	knockback: Vector3 = Vector3.ZERO,
	channel: String = "Kinetic",
	tags: Array = [],
	tint: Color = Color(0.35, 0.88, 1.0)
) -> Dictionary:
	if not _duel_active:
		return {"accepted": false, "victory": false}

	var resolved_idx: int = target_idx
	if resolved_idx < 0:
		resolved_idx = _active_target_idx
		if resolved_idx < 0 or resolved_idx >= opponent_squad.size() or bool(opponent_squad[resolved_idx]["ko"]):
			resolved_idx = _find_first_alive_member_index()
	if resolved_idx < 0 or resolved_idx >= opponent_squad.size():
		return {"accepted": false, "victory": false, "reason": "invalid_target_index"}

	var m: Dictionary = opponent_squad[resolved_idx]
	if bool(m["ko"]):
		return {"accepted": false, "victory": false, "reason": "target_already_ko"}

	_apply_member_channel_status(m, channel, tags)

	var dmg_in: int = maxi(0, damage_bp)
	var poi_in: int = maxi(0, poise_bp)

	# Pure integer scaling for Staggered (1.5x), Punish Window (1.35x), and Bolster Guard (0.45x / 1.25x poise!)
	var eff_dmg_milli: int = dmg_in
	var eff_poi_milli: int = poi_in
	var guard_broken: bool = false
	var m_state: int = int(m["state"])

	if bool(m["is_staggered"]):
		eff_dmg_milli = (dmg_in * 3) / 2
	elif m_state == DuelState.GUARD_STANCE:
		eff_dmg_milli = (dmg_in * 45) / 100
		eff_poi_milli = (poi_in * 5) / 4
	elif bool(m["punish_window_active"]):
		eff_dmg_milli = (dmg_in * 135) / 100
		eff_poi_milli = (poi_in * 125) / 100

	var prev_coh: int = int(m["coherence"])
	var prev_poi: int = int(m["poise"])

	var new_coh_milli: int = maxi(0, int(m["coherence_milli"]) - eff_dmg_milli)
	m["coherence_milli"] = new_coh_milli
	m["coherence"] = 0 if new_coh_milli <= 0 else (new_coh_milli + 999) / 1000

	var triggered_break: bool = false
	if not bool(m["is_staggered"]):
		var new_poi_milli: int = maxi(0, int(m["poise_milli"]) - eff_poi_milli)
		m["poise_milli"] = new_poi_milli
		m["poise"] = 0 if new_poi_milli <= 0 else (new_poi_milli + 999) / 1000
		if new_poi_milli <= 0:
			triggered_break = true
			if m_state == DuelState.GUARD_STANCE:
				guard_broken = true
			_enter_member_staggered(m, knockback)

	# Apply tactile knockback velocity & Pipeline 3B hit flash
	var flat_kb := Vector3(knockback.x, 0.0, knockback.z)
	if m_state == DuelState.GUARD_STANCE and not triggered_break:
		m["vel"] = (m["vel"] as Vector3) + flat_kb * 0.25
	else:
		m["vel"] = (m["vel"] as Vector3) + flat_kb * 0.65

	var drv: RigDriver = m.get("rig", null)
	if drv != null and is_instance_valid(drv):
		drv.trigger_hit_react(tint)
		if bool(m["is_staggered"]):
			drv.trigger_status_glow(Color(1.0, 0.86, 0.30), 1.0)

	# Track fallback style progression
	_player_hits_landed += 1
	_internal_style_points += maxi(22, eff_dmg_milli / 400) + (160 if triggered_break else 0)
	_refresh_internal_style_rank()

	var dmg_applied_int: int = maxi(0, prev_coh - int(m["coherence"]))
	var poi_applied_int: int = maxi(0, prev_poi - int(m["poise"]))
	var member_ko_now: bool = (new_coh_milli <= 0)
	var victory_now: bool = false
	var next_target_idx: int = _active_target_idx
	var reward_xp: int = 0
	var out_coh: int = int(m["coherence"])
	var out_coh_max: int = int(m["coherence_max"])
	var out_poi: int = int(m["poise"])
	var out_poi_max: int = int(m["poise_max"])
	var out_stag: bool = bool(m["is_staggered"])
	var out_tags: Array[String] = (m["status_tags"] as Array[String]).duplicate()

	if member_ko_now:
		_mark_member_ko(m)
		var alive_left: int = get_alive_opponent_count()
		squad_member_ko.emit(resolved_idx, String(m["species_name"]), alive_left, _duel_squad_size)

		if alive_left <= 0:
			victory_now = true
			reward_xp = get_squad_reward_xp(_duel_squad_size)
			if resolved_idx == _active_target_idx:
				_sync_active_target_mirror()
			duel_stats_updated.emit(_display_title, 0, out_coh_max, out_poi, out_poi_max, out_stag, out_tags.duplicate())
			_complete_duel_victory()
		else:
			# Auto-cycle active Lock-On smoothly to the next standing enemy!
			if resolved_idx == _active_target_idx or _active_target_idx < 0 or bool(opponent_squad[_active_target_idx]["ko"]):
				var next_alive := _find_next_alive_member_index(resolved_idx)
				if next_alive >= 0:
					_active_target_idx = next_alive
					next_target_idx = next_alive
					_sync_active_target_mirror()
					squad_target_switched.emit(_active_target_idx, _opponent_node, _display_title)
			else:
				_sync_active_target_mirror()
			duel_stats_updated.emit(_display_title, coherence, coherence_max, poise, poise_max, is_staggered, status_tags.duplicate())
	else:
		if resolved_idx == _active_target_idx:
			_sync_active_target_mirror()
			duel_stats_updated.emit(_display_title, coherence, coherence_max, poise, poise_max, is_staggered, status_tags.duplicate())

	_sync_all_member_anchors()

	return {
		"accepted": true,
		"target_index": resolved_idx,
		"damage_applied": dmg_applied_int,
		"damage_milli": eff_dmg_milli,
		"poise_applied": poi_applied_int,
		"poise_milli": eff_poi_milli,
		"coherence": out_coh,
		"coherence_max": out_coh_max,
		"poise": out_poi,
		"poise_max": out_poi_max,
		"staggered": out_stag,
		"triggered_break": triggered_break,
		"guard_broken": guard_broken,
		"member_ko": member_ko_now,
		"alive_remaining": get_alive_opponent_count(),
		"next_target_index": next_target_idx,
		"squad_size": _duel_squad_size if _duel_active else _last_duel_squad_size,
		"reward_xp": reward_xp,
		"victory": victory_now,
		"status_tags": out_tags,
	}


# =============================================================================
# Per-Frame Multi-Squad Trainer Duel AI Step
# =============================================================================

func step_duel(delta: float, player_pos: Vector3, player_controller: Node = null) -> void:
	if not _duel_active or delta <= 0.0:
		return
	var dt: float = minf(delta, 0.05)
	_duel_elapsed_s += dt
	_squad_global_attack_cd = maxf(0.0, _squad_global_attack_cd - dt)

	# Auto-end cleanly if player runs far away from the park/street arena
	var flat_player := Vector3(player_pos.x, 0.0, player_pos.z)
	if Vector2(flat_player.x - _arena_center.x, flat_player.z - _arena_center.z).length() > MAX_ARENA_LEASH_M:
		cancel_duel()
		return

	# Release active attacker slot if that member is somehow no longer telegraphing/executing
	if _active_attacker_idx >= 0:
		if _active_attacker_idx >= opponent_squad.size() or bool(opponent_squad[_active_attacker_idx]["ko"]):
			_active_attacker_idx = -1
			_set_telegraph_visible(false, "")
		else:
			var att_st: int = int(opponent_squad[_active_attacker_idx]["state"])
			if att_st != DuelState.TELEGRAPH and att_st != DuelState.EXECUTE:
				_active_attacker_idx = -1
				_set_telegraph_visible(false, "")

	var any_guarding: bool = false
	var any_staggered: bool = false
	var stun_visual_member: Dictionary = {}

	# Step every alive opponent squad member with coordinated single-telegraph discipline!
	var n_members: int = opponent_squad.size()
	for i in range(n_members):
		var m: Dictionary = opponent_squad[i]
		if bool(m["ko"]):
			continue

		_step_member_status_timers(m, dt)
		_step_member_ai(m, i, dt, flat_player, player_controller)

		if int(m["state"]) == DuelState.GUARD_STANCE:
			any_guarding = true
			_update_guard_visual(dt, m["pos"] as Vector3)
		if bool(m["is_staggered"]):
			any_staggered = true
			if stun_visual_member.is_empty() or i == _active_target_idx:
				stun_visual_member = m

	if not any_guarding:
		_set_guard_visual_visible(false)
	if any_staggered and not stun_visual_member.is_empty():
		_set_stun_halo_visible(true)
		_step_stun_halo_visual(dt, stun_visual_member["pos"] as Vector3)
	else:
		_set_stun_halo_visible(false)

	# Integrate positions with gentle peer separation so 2v2/3v3 flankers never clip into each other!
	for i in range(n_members):
		var m: Dictionary = opponent_squad[i]
		if bool(m["ko"]):
			continue
		var pos: Vector3 = m["pos"] as Vector3
		var vel: Vector3 = m["vel"] as Vector3

		if n_members > 1:
			var sep := Vector3.ZERO
			for j in range(n_members):
				if j == i or bool(opponent_squad[j]["ko"]):
					continue
				var op: Vector3 = opponent_squad[j]["pos"] as Vector3
				var d2 := Vector2(pos.x - op.x, pos.z - op.z)
				var dlen: float = d2.length()
				if dlen > 0.001 and dlen < 2.25:
					var push: float = (2.25 - dlen) * 2.8
					sep.x += (d2.x / dlen) * push
					sep.z += (d2.y / dlen) * push
			pos += (vel + sep) * dt
		else:
			pos += vel * dt

		pos.y = 0.0
		var arena_off := Vector2(pos.x - _arena_center.x, pos.z - _arena_center.z)
		if arena_off.length() > 14.5:
			arena_off = arena_off.normalized() * 14.5
			pos.x = _arena_center.x + arena_off.x
			pos.z = _arena_center.z + arena_off.y

		m["pos"] = pos
		_apply_member_transform(m, dt)

	_sync_active_target_mirror()
	_sync_all_member_anchors()


func _step_member_ai(
	m: Dictionary,
	member_idx: int,
	dt: float,
	flat_player: Vector3,
	player_controller: Node
) -> void:
	var comp_pos: Vector3 = m["pos"] as Vector3
	var comp_vel: Vector3 = m["vel"] as Vector3
	var comp_yaw: float = float(m["yaw"])
	var drv: RigDriver = m.get("rig", null)

	var to_player: Vector3 = flat_player - comp_pos
	to_player.y = 0.0
	var dist: float = to_player.length()
	var dir_to_player: Vector3 = (to_player / dist) if dist > 0.05 else Vector3.FORWARD

	var st: int = int(m["state"])
	match st:
		DuelState.STAGGERED:
			var stag_t: float = maxf(0.0, float(m["stagger_timer"]) - dt)
			m["stagger_timer"] = stag_t
			m["stagger_slump_blend"] = minf(1.0, float(m["stagger_slump_blend"]) + dt * 6.5)
			comp_vel = comp_vel.lerp(Vector3.ZERO, clampf(dt * 6.0, 0.0, 1.0))
			if drv != null and is_instance_valid(drv):
				var glow_pulse: float = 0.72 + 0.25 * sin(_stun_halo_angle * 2.2)
				var glow_col: Color = Color(1.0, 0.84, 0.26).lerp(Color(0.38, 0.94, 1.0), 0.5 + 0.5 * sin(_stun_halo_angle * 1.4))
				drv.trigger_status_glow(glow_col, glow_pulse)
			if stag_t <= 0.0:
				_exit_member_staggered(m)

		DuelState.CIRCLE_STALK:
			var cd: float = maxf(0.0, float(m["attack_cd"]) - dt)
			m["attack_cd"] = cd
			var sf_t: float = float(m["strafe_flip_timer"]) - dt
			if sf_t <= 0.0:
				m["strafe_sign"] = -float(m["strafe_sign"])
				sf_t = 1.85 + float(member_idx) * 0.25
			m["strafe_flip_timer"] = sf_t

			comp_yaw = lerp_angle(comp_yaw, atan2(dir_to_player.x, dir_to_player.z), clampf(dt * 9.0, 0.0, 1.0))
			var tangent := Vector3(-dir_to_player.z, 0.0, dir_to_player.x) * float(m["strafe_sign"])
			var next_move: Dictionary = _peek_member_next_move(m)
			var ideal_range: float = clampf(float(next_move.get("range_m", 5.2)) * 0.78, 2.6, 6.2)
			var move_spd: float = float(m["move_speed"])

			# Flankers hold angular formation offsets around the player when not actively telegraphing
			var flank_off: float = float(m["flank_angle_offset"])
			var desired_vel := Vector3.ZERO
			if absf(flank_off) > 0.05 and _duel_squad_size > 1:
				var base_ang: float = atan2(_arena_center.z - flat_player.z, _arena_center.x - flat_player.x) + flank_off
				var flank_rad: float = ideal_range + 0.65
				var slot_pt := flat_player + Vector3(cos(base_ang) * flank_rad, 0.0, sin(base_ang) * flank_rad)
				var to_slot := slot_pt - comp_pos
				to_slot.y = 0.0
				if to_slot.length() > 0.8:
					desired_vel = to_slot.normalized() * minf(move_spd, to_slot.length() * 2.2) + tangent * 0.65
				else:
					desired_vel = tangent * (move_spd * 0.55)
			else:
				if dist > ideal_range + 0.6:
					desired_vel = dir_to_player * move_spd + tangent * 1.4
				elif dist < maxf(2.0, ideal_range - 1.4):
					desired_vel = -dir_to_player * (move_spd * 0.48) + tangent * (move_spd * 0.72)
				else:
					desired_vel = tangent * (move_spd * 0.78)
			comp_vel = comp_vel.lerp(desired_vel, clampf(dt * 7.2, 0.0, 1.0))

			# Strict single-telegraph gate: only 1 squad member may enter TELEGRAPH at a time!
			var trigger_range: float = float(next_move.get("range_m", 6.0)) + 1.8
			if cd <= 0.0 and dist <= trigger_range and _can_member_start_telegraph(member_idx):
				_begin_member_telegraph(m, member_idx, flat_player, dir_to_player, player_controller)

		DuelState.TELEGRAPH:
			var st_t: float = maxf(0.0, float(m["state_timer"]) - dt)
			m["state_timer"] = st_t
			comp_vel = comp_vel.lerp(Vector3.ZERO, clampf(dt * 11.0, 0.0, 1.0))
			var dur: float = maxf(float(m["state_duration"]), 0.1)
			var progress: float = clampf(1.0 - (st_t / dur), 0.0, 1.0)
			var mv: Dictionary = m["current_move"] as Dictionary
			var pat: String = String(mv.get("pattern", "LUNGE"))
			var att_dir: Vector3 = m["attack_dir"] as Vector3

			# Soft directional tracking only during first 45% of windup - then locks cleanly for fair Perfect Dodge!
			if (pat == "BEAM_CONE" or pat == "LUNGE" or pat == "SLAM_LEAP") and progress < 0.45 and dist > 0.25:
				att_dir = att_dir.lerp(dir_to_player, clampf(dt * 5.5, 0.0, 1.0)).normalized()
				m["attack_dir"] = att_dir
				if pat == "SLAM_LEAP":
					m["attack_target_pos"] = comp_pos + att_dir * minf(dist, float(mv.get("range_m", 5.6)))
				elif pat == "BEAM_CONE":
					m["attack_target_pos"] = comp_pos + att_dir * float(mv.get("range_m", 7.8))
				else:
					m["attack_target_pos"] = comp_pos + att_dir * clampf(dist + 1.0, 3.0, float(mv.get("range_m", 5.6)))

			comp_yaw = lerp_angle(comp_yaw, atan2(att_dir.x, att_dir.z), clampf(dt * 10.5, 0.0, 1.0))
			if _active_attacker_idx == member_idx:
				_update_telegraph_visual(m, progress)

			if st_t <= 0.0:
				_begin_member_execute(m, flat_player)

		DuelState.EXECUTE:
			var st_e: float = maxf(0.0, float(m["state_timer"]) - dt)
			m["state_timer"] = st_e
			var mv_e: Dictionary = m["current_move"] as Dictionary
			var pat_e: String = String(mv_e.get("pattern", "LUNGE"))
			var dur_e: float = maxf(float(m["state_duration"]), 0.08)
			var prog_e: float = clampf(1.0 - (st_e / dur_e), 0.0, 1.0)
			var att_dir_e: Vector3 = m["attack_dir"] as Vector3

			match pat_e:
				"LUNGE":
					comp_vel = att_dir_e * clampf(float(mv_e.get("range_m", 5.4)) / dur_e, 10.5, 19.5)
				"PUDDLE_DASH":
					var side := Vector3(-att_dir_e.z, 0.0, att_dir_e.x) * float(m["strafe_sign"])
					var dash_v := (att_dir_e * 0.82 + side * 0.56).normalized()
					comp_vel = dash_v * 12.5
				"WEAVE_TRIPLE":
					var step_i: int = mini(2, int(floor(prog_e * 3.0)))
					var zig_sign: float = 1.0 if (step_i % 2 == 0) else -1.0
					var lat := Vector3(-att_dir_e.z, 0.0, att_dir_e.x) * zig_sign
					var weave_v: Vector3 = (att_dir_e * 0.72 + lat * 0.68).normalized() if step_i < 2 else att_dir_e
					comp_vel = weave_v * (12.8 if step_i < 2 else 16.0)
					if step_i != int(m["weave_step_idx"]):
						m["weave_step_idx"] = step_i
						if drv != null and is_instance_valid(drv):
							drv.trigger_squash_impulse(1.22)
				"SLAM_LEAP":
					var to_t: Vector3 = (m["attack_target_pos"] as Vector3) - comp_pos
					to_t.y = 0.0
					comp_vel = to_t * 6.5 if prog_e < 0.72 else Vector3.ZERO
					if drv != null and is_instance_valid(drv):
						drv.position.y = sin(prog_e * PI) * 1.15
				_:
					comp_vel = comp_vel.lerp(Vector3.ZERO, clampf(dt * 10.0, 0.0, 1.0))

			# Single clean dodgeable hit evaluation per attack execution
			if not bool(m["execute_hit_applied"]):
				var hit_ready: bool = (pat_e != "SLAM_LEAP") or (prog_e >= 0.65)
				if hit_ready and _check_member_execute_hit(m, flat_player):
					m["execute_hit_applied"] = true
					_deliver_member_hit_to_player(m, flat_player, player_controller)

			if st_e <= 0.0:
				if drv != null and is_instance_valid(drv):
					drv.position.y = 0.0
				_release_attacker_slot(member_idx)
				if pat_e == "GUARD_STANCE":
					_enter_member_guard_stance(m)
				else:
					_enter_member_recover(m, false)

		DuelState.GUARD_STANCE:
			var st_g: float = maxf(0.0, float(m["state_timer"]) - dt)
			m["state_timer"] = st_g
			comp_vel = comp_vel.lerp(Vector3.ZERO, clampf(dt * 10.0, 0.0, 1.0))
			comp_yaw = lerp_angle(comp_yaw, atan2(dir_to_player.x, dir_to_player.z), clampf(dt * 6.0, 0.0, 1.0))
			if st_g <= 0.0:
				_enter_member_recover(m, true)

		DuelState.RECOVER:
			var st_r: float = maxf(0.0, float(m["state_timer"]) - dt)
			m["state_timer"] = st_r
			comp_vel = comp_vel.lerp(Vector3.ZERO, clampf(dt * 8.5, 0.0, 1.0))
			if bool(m["punish_window_active"]) and drv != null and is_instance_valid(drv):
				drv.trigger_status_glow(Color(1.0, 0.85, 0.34), 0.55)
			if st_r <= 0.0:
				m["punish_window_active"] = false
				m["strafe_sign"] = -float(m["strafe_sign"])
				m["state"] = DuelState.CIRCLE_STALK
				m["attack_cd"] = 0.85 if _duel_squad_size == 1 else (1.05 + float(member_idx) * 0.25)

	m["vel"] = comp_vel
	m["yaw"] = comp_yaw


# =============================================================================
# Internal Squad Member Creation, Blueprint Resolution & AI Transitions
# =============================================================================

func _create_squad_member_record(
	member_idx: int,
	is_primary: bool,
	bp: Dictionary,
	sp_name: String,
	anchor_node: Node3D,
	rig_drv: RigDriver,
	start_pos: Vector3,
	init_yaw: float,
	flank_angle: float,
	initial_cd: float
) -> Dictionary:
	var stats: Dictionary = bp.get("combat_budget", {}).get("stats", {})
	var raw_coh: int = int(stats.get("coherence_max", 74))
	var raw_poi: int = int(stats.get("poise_max", 72))
	var speed_rating: int = int(stats.get("speed_rating", 65))
	var coh_max_i: int = clampi(raw_coh + 12, 80, 95)
	var poi_max_i: int = clampi(raw_poi + 6, 70, 85)
	var dom_mat: String = String(bp.get("taxonomy", {}).get("dominant_material", ""))
	var innate_cond: bool = (dom_mat == "metal_alloy")
	var move_spd: float = clampf(3.6 + float(speed_rating - 50) * 0.048, 3.3, 5.8)

	var moveset: Array[Dictionary] = (
		_resolve_moveset_for_trainer(_active_trainer_id, sp_name)
		if is_primary
		else _resolve_moveset_for_species(sp_name)
	)

	var tags_arr: Array[String] = []
	if innate_cond:
		tags_arr.append("CONDUCTIVE")

	if anchor_node != null and anchor_node is NPCTrainersCls.TrainerCompanionAnchor:
		(anchor_node as NPCTrainersCls.TrainerCompanionAnchor).status_flags_cb = Callable(self, "_get_member_ability_context_flags").bind(member_idx)

	return {
		"index": member_idx,
		"is_primary": is_primary,
		"species_id": String(bp.get("species_id", "")),
		"species_name": sp_name,
		"display_name": sp_name,
		"blueprint": bp.duplicate(true),
		"node": anchor_node,
		"rig": rig_drv,
		"coherence": coh_max_i,
		"coherence_max": coh_max_i,
		"coherence_milli": coh_max_i * 1000,
		"coherence_max_milli": coh_max_i * 1000,
		"poise": poi_max_i,
		"poise_max": poi_max_i,
		"poise_milli": poi_max_i * 1000,
		"poise_max_milli": poi_max_i * 1000,
		"is_staggered": false,
		"stagger_timer": 0.0,
		"stagger_slump_blend": 0.0,
		"punish_window_active": false,
		"ko": false,
		"moveset": moveset,
		"move_cursor": 0,
		"current_move": {},
		"state": DuelState.CIRCLE_STALK,
		"state_timer": 0.0,
		"state_duration": 0.6,
		"attack_cd": initial_cd,
		"pos": Vector3(start_pos.x, 0.0, start_pos.z),
		"vel": Vector3.ZERO,
		"yaw": init_yaw,
		"strafe_sign": 1.0 if (member_idx % 2 == 0) else -1.0,
		"strafe_flip_timer": 1.9 + float(member_idx) * 0.35,
		"move_speed": move_spd,
		"flank_angle_offset": flank_angle,
		"attack_dir": Vector3.FORWARD,
		"attack_origin": start_pos,
		"attack_target_pos": start_pos,
		"attack_radius_m": 2.8,
		"execute_hit_applied": false,
		"execute_signal_sent": false,
		"weave_step_idx": 0,
		"is_wet": false,
		"is_heated": false,
		"is_conductive": innate_cond,
		"is_brittle": false,
		"is_primed": false,
		"innate_conductive": innate_cond,
		"status_timers": {
			"wet": 0.0,
			"heated": 0.0,
			"conductive": 0.0,
			"brittle": 0.0,
			"primed": 0.0,
		},
		"status_tags": tags_arr,
	}


func _load_species_catalog() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	var append_arr := func(arr: Array) -> void:
		for item in arr:
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var d := item as Dictionary
			var sid := String(d.get("species_id", "")).to_lower()
			if not sid.is_empty() and seen.has(sid):
				continue
			if not sid.is_empty():
				seen[sid] = true
			out.append(d)

	if FileAccess.file_exists(WAVE5_FIXTURE_PATH):
		var txt := FileAccess.get_file_as_string(WAVE5_FIXTURE_PATH)
		var parsed: Variant = JSON.parse_string(txt)
		if typeof(parsed) == TYPE_DICTIONARY and (parsed as Dictionary).has("blueprints"):
			var arr_v: Variant = (parsed as Dictionary)["blueprints"]
			if typeof(arr_v) == TYPE_ARRAY:
				append_arr.call(arr_v as Array)
	append_arr.call(UIKit.load_discovered_species())
	append_arr.call(Assembler.load_golden_blueprints())
	return out


func _pick_extra_squad_blueprint(
	extra_idx: int,
	caller_extras: Array,
	catalog: Array,
	used_species_ids: Dictionary
) -> Dictionary:
	if extra_idx < caller_extras.size() and typeof(caller_extras[extra_idx]) == TYPE_DICTIONARY:
		var supplied := caller_extras[extra_idx] as Dictionary
		if not supplied.is_empty():
			return supplied.duplicate(true)

	# Prefer distinct complementary Scanmon species not already in the squad
	for item in catalog:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var d := item as Dictionary
		var sid := String(d.get("species_id", "")).to_lower()
		if not sid.is_empty() and not used_species_ids.has(sid):
			return d.duplicate(true)

	if not catalog.is_empty():
		return (catalog[(extra_idx + 1) % catalog.size()] as Dictionary).duplicate(true)
	return {}


func _can_member_start_telegraph(member_idx: int) -> bool:
	if _active_attacker_idx >= 0:
		return false
	if _squad_global_attack_cd > 0.0:
		return false
	if _duel_squad_size <= 1:
		return true
	# Round-robin turn priority across standing squad members so every partner attacks fairly
	var preferred := _find_next_alive_member_index(_squad_turn_cursor - 1)
	if preferred == member_idx:
		return true
	# If preferred member is staggered/recovering/guarding, allow this standing ready member to take the turn
	if preferred >= 0 and preferred < opponent_squad.size():
		var pref_st: int = int(opponent_squad[preferred]["state"])
		if pref_st != DuelState.CIRCLE_STALK:
			return true
	return false


func _release_attacker_slot(member_idx: int) -> void:
	if _active_attacker_idx == member_idx:
		_active_attacker_idx = -1
		_set_telegraph_visible(false, "")
		if opponent_squad.size() > 1:
			_squad_turn_cursor = (member_idx + 1) % opponent_squad.size()
			_squad_global_attack_cd = SQUAD_INTER_ATTACK_CD_S


func _peek_member_next_move(m: Dictionary) -> Dictionary:
	var moves: Array = m["moveset"] as Array
	if moves.is_empty():
		return {
			"name": "Quick Strike",
			"pattern": "LUNGE",
			"channel": "Kinetic",
			"windup_s": 0.55,
			"execute_s": 0.24,
			"recover_s": 0.65,
			"radius_m": 2.2,
			"range_m": 5.0,
			"damage_bp": 10000,
			"poise_bp": 16000,
			"knockback": 4.5,
			"color": Color("#FFA838"),
		}
	var cur: int = int(m["move_cursor"]) % moves.size()
	return moves[cur] as Dictionary


func _begin_member_telegraph(
	m: Dictionary,
	member_idx: int,
	flat_player: Vector3,
	dir_to_player: Vector3,
	player_controller: Node
) -> void:
	_active_attacker_idx = member_idx
	var mv: Dictionary = _peek_member_next_move(m)
	var moves: Array = m["moveset"] as Array
	m["current_move"] = mv
	m["move_cursor"] = (int(m["move_cursor"]) + 1) % maxi(1, moves.size())
	m["state"] = DuelState.TELEGRAPH
	var windup_s: float = float(mv.get("windup_s", 0.60))
	m["state_duration"] = windup_s
	m["state_timer"] = windup_s
	m["execute_hit_applied"] = false
	m["execute_signal_sent"] = false
	m["punish_window_active"] = false
	m["weave_step_idx"] = 0

	var pat: String = String(mv.get("pattern", "LUNGE"))
	var ch: String = String(mv.get("channel", "Kinetic"))
	var range_m: float = float(mv.get("range_m", 5.5))
	var rad_m: float = float(mv.get("radius_m", 2.6))
	var att_dir: Vector3 = dir_to_player if dir_to_player.length_squared() > 0.01 else Vector3.FORWARD
	var comp_pos: Vector3 = m["pos"] as Vector3
	m["attack_radius_m"] = rad_m
	m["attack_dir"] = att_dir
	m["attack_origin"] = comp_pos

	var dist_p: float = Vector2(flat_player.x - comp_pos.x, flat_player.z - comp_pos.z).length()
	match pat:
		"RING_BURST", "GUARD_STANCE":
			m["attack_target_pos"] = comp_pos
		"BEAM_CONE":
			m["attack_target_pos"] = comp_pos + att_dir * range_m
		"SLAM_LEAP":
			m["attack_target_pos"] = comp_pos + att_dir * minf(dist_p, range_m)
		_:
			m["attack_target_pos"] = comp_pos + att_dir * clampf(dist_p + 1.0, 3.0, range_m)

	var col: Color = mv.get("color", Color("#FFE46B")) as Color
	_configure_telegraph_colors(col)
	_set_telegraph_visible(true, pat)
	_update_telegraph_visual(m, 0.04)

	var drv: RigDriver = m.get("rig", null)
	if drv != null and is_instance_valid(drv):
		drv.trigger_squash_impulse(0.74)
		drv.trigger_status_glow(col, 0.96)

	if _npc_trainers != null and is_instance_valid(_npc_trainers):
		_npc_trainers.trigger_trainer_cheer(_active_trainer_id, "⚡", 0.85)

	# Notify PlayerController immediately so ZZZ Perfect Dodge Witch-Time triggers seamlessly!
	if player_controller != null and is_instance_valid(player_controller) and player_controller.has_method("notify_rival_attack_incoming"):
		var incoming_center: Vector3 = comp_pos if pat == "RING_BURST" else (m["attack_target_pos"] as Vector3)
		player_controller.call("notify_rival_attack_incoming", incoming_center, rad_m, windup_s)

	duel_attack_telegraph.emit(comp_pos, att_dir, pat, ch, rad_m)


func _begin_member_execute(m: Dictionary, flat_player: Vector3) -> void:
	m["state"] = DuelState.EXECUTE
	var mv: Dictionary = m["current_move"] as Dictionary
	var exec_s: float = float(mv.get("execute_s", 0.26))
	m["state_duration"] = exec_s
	m["state_timer"] = exec_s
	_set_telegraph_visible(false, "")

	var drv: RigDriver = m.get("rig", null)
	if drv != null and is_instance_valid(drv):
		drv.trigger_attack_pose(0.46)

	if not bool(m["execute_signal_sent"]):
		m["execute_signal_sent"] = true
		var move_name: String = String(mv.get("name", "Strike"))
		var ch: String = String(mv.get("channel", "Kinetic"))
		var dmg_bp: int = int(mv.get("damage_bp", 11000))
		var comp_pos: Vector3 = m["pos"] as Vector3
		var tgt_emit: Vector3 = m["attack_target_pos"] as Vector3
		if String(mv.get("pattern", "")) == "RING_BURST":
			tgt_emit = flat_player
		duel_attack_execute.emit(
			comp_pos + Vector3(0.0, 0.68, 0.0),
			tgt_emit + Vector3(0.0, 0.68, 0.0),
			ch,
			dmg_bp,
			float(m["attack_radius_m"]),
			move_name
		)


func _enter_member_guard_stance(m: Dictionary) -> void:
	m["state"] = DuelState.GUARD_STANCE
	var mv: Dictionary = m["current_move"] as Dictionary
	var g_s: float = float(mv.get("guard_s", 0.88))
	m["state_duration"] = g_s
	m["state_timer"] = g_s
	_set_guard_visual_visible(true)
	var drv: RigDriver = m.get("rig", null)
	if drv != null and is_instance_valid(drv):
		drv.trigger_squash_impulse(0.76)
		drv.trigger_status_glow(Color("#6CE0A0"), 0.92)


func _enter_member_recover(m: Dictionary, open_punish_window: bool) -> void:
	m["state"] = DuelState.RECOVER
	var mv: Dictionary = m["current_move"] as Dictionary
	var rec_s: float = float(mv.get("recover_s", 0.72))
	m["state_duration"] = rec_s
	m["state_timer"] = rec_s
	m["punish_window_active"] = open_punish_window
	var drv: RigDriver = m.get("rig", null)
	if open_punish_window and drv != null and is_instance_valid(drv):
		drv.trigger_squash_impulse(1.14)
		drv.trigger_status_glow(Color("#FFD44C"), 0.70)


func _enter_member_staggered(m: Dictionary, knockback: Vector3) -> void:
	var member_idx: int = int(m["index"])
	_release_attacker_slot(member_idx)
	m["is_staggered"] = true
	m["stagger_timer"] = STAGGER_DURATION_S
	m["state"] = DuelState.STAGGERED
	m["stagger_slump_blend"] = 0.0
	m["punish_window_active"] = false
	_set_guard_visual_visible(false)
	_set_stun_halo_visible(true)

	var recoil := Vector3(knockback.x, 0.0, knockback.z)
	if recoil.length_squared() > 0.04:
		recoil = recoil.normalized()
	else:
		var yaw: float = float(m["yaw"])
		recoil = Vector3(-sin(yaw), 0.0, -cos(yaw))
	m["vel"] = recoil * 5.8

	var drv: RigDriver = m.get("rig", null)
	if drv != null and is_instance_valid(drv):
		drv.trigger_squash_impulse(0.66)
		drv.trigger_status_glow(Color(1.0, 0.86, 0.28), 1.0)

	_sync_active_target_mirror()
	_sync_all_member_anchors()
	duel_coherence_break.emit(_active_trainer_id, m["pos"] as Vector3)


func _exit_member_staggered(m: Dictionary) -> void:
	m["is_staggered"] = false
	m["stagger_timer"] = 0.0
	m["poise_milli"] = int(m["poise_max_milli"])
	m["poise"] = int(m["poise_max"])
	m["state"] = DuelState.CIRCLE_STALK
	m["attack_cd"] = 1.05
	var drv: RigDriver = m.get("rig", null)
	if drv != null and is_instance_valid(drv):
		drv.trigger_squash_impulse(1.18)
	_sync_active_target_mirror()
	_sync_all_member_anchors()
	duel_stats_updated.emit(_display_title, coherence, coherence_max, poise, poise_max, is_staggered, status_tags.duplicate())


func _mark_member_ko(m: Dictionary) -> void:
	var member_idx: int = int(m["index"])
	_release_attacker_slot(member_idx)
	m["ko"] = true
	m["state"] = DuelState.IDLE
	m["is_staggered"] = false
	m["stagger_timer"] = 0.0
	m["punish_window_active"] = false
	m["vel"] = Vector3.ZERO
	var node: Node3D = m.get("node", null)
	if node != null and is_instance_valid(node):
		if node is NPCTrainersCls.TrainerCompanionAnchor:
			var anc := node as NPCTrainersCls.TrainerCompanionAnchor
			anc.is_staggered = false
			anc.is_telegraphing = false
			anc.in_perfect_dodge_window = false
		if not bool(m["is_primary"]):
			node.visible = false
		else:
			var drv: RigDriver = m.get("rig", null)
			if drv != null and is_instance_valid(drv):
				drv.set_locomotion_speed(0.0)
				drv.rotation.x = 0.28
				drv.position.y = -0.10


func _complete_duel_victory() -> void:
	var won_id: String = _active_trainer_id
	var won_trainer_name: String = _trainer_name
	var won_species_name: String = _species_name
	var won_squad_size: int = _duel_squad_size
	var reward_xp: int = get_squad_reward_xp(won_squad_size)
	_last_victory_reward_xp = reward_xp
	_last_duel_squad_size = won_squad_size
	var duration_s: float = snappedf(_duel_elapsed_s, 0.01)
	var rank_str: String = RANK_ORDER[clampi(_max_style_rank_idx, 0, RANK_ORDER.size() - 1)]

	if not _defeated_trainer_ids.has(won_id):
		_defeated_trainer_ids.append(won_id)

	_duel_active = false
	_active_attacker_idx = -1
	is_staggered = false
	stagger_timer = 0.0
	_hide_all_visuals()
	_restore_primary_member_visuals()
	_cleanup_extra_squad_nodes(true)
	opponent_squad.clear()

	if _npc_trainers != null and is_instance_valid(_npc_trainers):
		_npc_trainers.set_trainer_duel_mode(won_id, false)
		_npc_trainers.mark_trainer_defeated(won_id)

	_active_trainer_id = ""
	_opponent_node = null
	_companion_driver = null

	duel_victory.emit(won_id, won_trainer_name, won_species_name, duration_s, rank_str)
	squad_duel_victory.emit(won_id, won_trainer_name, won_squad_size, reward_xp, duration_s, rank_str)
	duel_ended.emit(won_id, true)


func _restore_primary_member_visuals() -> void:
	if opponent_squad.is_empty():
		return
	var m0: Dictionary = opponent_squad[0]
	var node0: Node3D = m0.get("node", null)
	if node0 != null and is_instance_valid(node0):
		node0.visible = true
		if node0 is NPCTrainersCls.TrainerCompanionAnchor:
			var anc := node0 as NPCTrainersCls.TrainerCompanionAnchor
			anc.is_staggered = false
			anc.is_telegraphing = false
			anc.in_perfect_dodge_window = false
			anc.status_flags_cb = Callable()
	var drv0: RigDriver = m0.get("rig", null)
	if drv0 != null and is_instance_valid(drv0):
		drv0.position.y = 0.0
		drv0.rotation.x = 0.0
		drv0.rotation.z = 0.0
		drv0.set_locomotion_speed(0.0)


func _cleanup_extra_squad_nodes(immediate: bool = true) -> void:
	if _squad_extras_root == null or not is_instance_valid(_squad_extras_root):
		return
	var children: Array[Node] = _squad_extras_root.get_children()
	for ch in children:
		if is_instance_valid(ch):
			_squad_extras_root.remove_child(ch)
			if immediate:
				ch.free()
			else:
				ch.queue_free()


func _check_member_execute_hit(m: Dictionary, flat_player: Vector3) -> bool:
	var mv: Dictionary = m["current_move"] as Dictionary
	var pat: String = String(mv.get("pattern", "LUNGE"))
	var comp_pos: Vector3 = m["pos"] as Vector3
	var att_origin: Vector3 = m["attack_origin"] as Vector3
	var att_target: Vector3 = m["attack_target_pos"] as Vector3
	var att_dir: Vector3 = m["attack_dir"] as Vector3
	var att_rad: float = float(m["attack_radius_m"])

	var d_body: float = Vector2(flat_player.x - comp_pos.x, flat_player.z - comp_pos.z).length()
	var d_zone: float = Vector2(flat_player.x - att_target.x, flat_player.z - att_target.z).length()

	match pat:
		"RING_BURST", "GUARD_STANCE":
			return d_body <= att_rad
		"SLAM_LEAP":
			return d_zone <= att_rad or d_body <= att_rad * 0.82
		"BEAM_CONE":
			var to_p: Vector3 = flat_player - att_origin
			to_p.y = 0.0
			var dist_p: float = to_p.length()
			var max_r: float = float(mv.get("range_m", 7.8))
			if dist_p <= max_r and dist_p > 0.05:
				var forward_dot: float = (to_p / dist_p).dot(att_dir)
				if forward_dot >= 0.84:
					return true
				var perp: float = (Vector2(to_p.x, to_p.z) - Vector2(att_dir.x, att_dir.z) * maxf(0.0, to_p.dot(att_dir))).length()
				return perp <= att_rad * 0.42
			return false
		_:
			return d_body <= att_rad or d_zone <= att_rad * 0.85


func _deliver_member_hit_to_player(m: Dictionary, flat_player: Vector3, player_controller: Node) -> void:
	if player_controller == null or not is_instance_valid(player_controller):
		return
	if not player_controller.has_method("take_damage"):
		return
	var mv: Dictionary = m["current_move"] as Dictionary
	var dmg_c: float = float(int(mv.get("damage_bp", 10000))) / 1000.0
	var dmg_p: float = float(int(mv.get("poise_bp", 16000))) / 1000.0
	var kb_mag: float = float(mv.get("knockback", 4.8))
	var comp_pos: Vector3 = m["pos"] as Vector3
	var kb_dir: Vector3 = flat_player - comp_pos
	kb_dir.y = 0.0
	kb_dir = kb_dir.normalized() if kb_dir.length_squared() > 0.01 else (m["attack_dir"] as Vector3)
	player_controller.call("take_damage", dmg_c, dmg_p, kb_dir * kb_mag)


# =============================================================================
# Status Tags, Active Target Mirroring & Transform Sync
# =============================================================================

func _get_active_target_member() -> Dictionary:
	if _active_target_idx >= 0 and _active_target_idx < opponent_squad.size():
		return opponent_squad[_active_target_idx]
	return {}


func _find_first_alive_member_index() -> int:
	for i in range(opponent_squad.size()):
		if not bool(opponent_squad[i]["ko"]):
			return i
	return -1


func _find_next_alive_member_index(after_idx: int) -> int:
	var n: int = opponent_squad.size()
	if n <= 0:
		return -1
	for step in range(1, n + 1):
		var cand: int = (after_idx + step) % n
		if cand < 0:
			cand += n
		if not bool(opponent_squad[cand]["ko"]):
			return cand
	return -1


func _find_nearest_alive_member_index(world_pos: Vector3) -> int:
	var best_idx: int = -1
	var best_d2: float = INF
	for i in range(opponent_squad.size()):
		if bool(opponent_squad[i]["ko"]):
			continue
		var p: Vector3 = opponent_squad[i]["pos"] as Vector3
		var d2: float = Vector2(p.x - world_pos.x, p.z - world_pos.z).length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
	return best_idx


func _sync_active_target_mirror() -> void:
	var m := _get_active_target_member()
	if m.is_empty():
		return
	coherence = int(m["coherence"])
	coherence_max = int(m["coherence_max"])
	poise = int(m["poise"])
	poise_max = int(m["poise_max"])
	is_staggered = bool(m["is_staggered"])
	stagger_timer = float(m["stagger_timer"])
	status_tags = (m["status_tags"] as Array[String]).duplicate()
	_opponent_node = m.get("node", null)
	_companion_driver = m.get("rig", null)
	var cur_sp: String = String(m["species_name"])
	if _duel_squad_size <= 1:
		_display_title = "%s's %s" % [_trainer_name, _species_name]
	else:
		_display_title = "%s's %s (%d/%d)" % [_trainer_name, cur_sp, get_alive_opponent_count(), _duel_squad_size]


func _member_in_perfect_dodge_window(m: Dictionary) -> bool:
	var st: int = int(m["state"])
	if st == DuelState.TELEGRAPH:
		var win_s: float = maxf(PERFECT_DODGE_WINDOW_S, float(m["state_duration"]) * 0.55)
		return float(m["state_timer"]) <= win_s
	if st == DuelState.EXECUTE and not bool(m["execute_hit_applied"]):
		return true
	return false


func _get_member_ability_context_flags(surface_flags: int = 0, member_idx: int = 0) -> int:
	var flags: int = surface_flags
	if member_idx < 0 or member_idx >= opponent_squad.size():
		return flags
	var m: Dictionary = opponent_squad[member_idx]
	if bool(m["is_brittle"]):
		flags |= DAGExecutor.FLAG_TARGET_BRITTLE
	if bool(m["is_conductive"]):
		flags |= DAGExecutor.FLAG_TARGET_CONDUCTIVE
	if bool(m["is_wet"]):
		flags |= DAGExecutor.FLAG_TARGET_WET
	if bool(m["is_heated"]):
		flags |= DAGExecutor.FLAG_TARGET_HEATED
	if bool(m["is_primed"]):
		flags |= DAGExecutor.FLAG_TARGET_PRIMED
	if bool(m["is_heated"]) and (bool(m["is_wet"]) or (surface_flags & DAGExecutor.FLAG_SURFACE_WET) != 0):
		flags |= DAGExecutor.FLAG_THERMAL_SHOCK_DELTA
	return flags


func _apply_member_status_tag(m: Dictionary, tag_name: String, duration_s: float = DEFAULT_STATUS_DURATION_S) -> void:
	var norm: String = tag_name.strip_edges().to_lower()
	var dur: float = maxf(0.5, duration_s)
	var timers: Dictionary = m["status_timers"] as Dictionary
	match norm:
		"wet", "soaked":
			m["is_wet"] = true
			timers["wet"] = maxf(float(timers["wet"]), dur)
			m["is_conductive"] = true
			timers["conductive"] = maxf(float(timers["conductive"]), dur)
		"heated", "superheated", "burning":
			m["is_heated"] = true
			timers["heated"] = maxf(float(timers["heated"]), dur)
		"conductive", "electrified", "charged":
			m["is_conductive"] = true
			timers["conductive"] = maxf(float(timers["conductive"]), dur)
		"brittle", "cracked":
			m["is_brittle"] = true
			timers["brittle"] = maxf(float(timers["brittle"]), dur)
		"primed", "reflective", "lowfriction":
			m["is_primed"] = true
			timers["primed"] = maxf(float(timers["primed"]), dur)
	_rebuild_member_status_tags(m)


func _apply_member_channel_status(m: Dictionary, channel: String, surface_tags: Array) -> void:
	match channel:
		"Fluid":
			_apply_member_status_tag(m, "wet")
		"Thermal":
			_apply_member_status_tag(m, "heated")
		"Electric":
			_apply_member_status_tag(m, "conductive")
			if bool(m["is_wet"]):
				_apply_member_status_tag(m, "primed")
		"Optical":
			_apply_member_status_tag(m, "primed")
		"Acoustic":
			_apply_member_status_tag(m, "brittle")
		"Kinetic":
			if bool(m["is_staggered"]) or int(m["poise_milli"]) <= (int(m["poise_max_milli"]) * 55) / 100:
				_apply_member_status_tag(m, "brittle")
	for st in surface_tags:
		if st != null:
			_apply_member_status_tag(m, String(st))


func _step_member_status_timers(m: Dictionary, dt: float) -> void:
	var changed: bool = false
	var timers: Dictionary = m["status_timers"] as Dictionary
	for k in ["wet", "heated", "conductive", "brittle", "primed"]:
		var t: float = float(timers[k])
		if t > 0.0:
			t = maxf(0.0, t - dt)
			timers[k] = t
			if t <= 0.0:
				match k:
					"wet":
						if bool(m["is_wet"]):
							m["is_wet"] = false
							changed = true
					"heated":
						if bool(m["is_heated"]):
							m["is_heated"] = false
							changed = true
					"conductive":
						if bool(m["is_conductive"]) and not bool(m["innate_conductive"]):
							m["is_conductive"] = false
							changed = true
					"brittle":
						if bool(m["is_brittle"]):
							m["is_brittle"] = false
							changed = true
					"primed":
						if bool(m["is_primed"]):
							m["is_primed"] = false
							changed = true
	if changed:
		_rebuild_member_status_tags(m)
		if int(m["index"]) == _active_target_idx:
			_sync_active_target_mirror()
			duel_stats_updated.emit(_display_title, coherence, coherence_max, poise, poise_max, is_staggered, status_tags.duplicate())


func _rebuild_member_status_tags(m: Dictionary) -> void:
	var arr: Array[String] = m["status_tags"] as Array[String]
	arr.clear()
	if bool(m["is_wet"]):
		arr.append("WET")
	if bool(m["is_heated"]):
		arr.append("HEATED")
	if bool(m["is_conductive"]):
		arr.append("CONDUCTIVE")
	if bool(m["is_brittle"]):
		arr.append("BRITTLE")
	if bool(m["is_primed"]):
		arr.append("PRIMED")


func _refresh_internal_style_rank() -> void:
	var pts: int = _internal_style_points
	var calc_idx: int = 0
	if pts >= 820:
		calc_idx = 5
	elif pts >= 580:
		calc_idx = 4
	elif pts >= 380:
		calc_idx = 3
	elif pts >= 220:
		calc_idx = 2
	elif pts >= 100:
		calc_idx = 1
	if calc_idx > _max_style_rank_idx:
		_max_style_rank_idx = calc_idx


func _apply_member_transform(m: Dictionary, dt: float) -> void:
	var node: Node3D = m.get("node", null)
	var pos: Vector3 = m["pos"] as Vector3
	if node != null and is_instance_valid(node):
		node.position = Vector3(pos.x, 0.0, pos.z)
		node.rotation.y = float(m["yaw"])
	var drv: RigDriver = m.get("rig", null)
	if drv != null and is_instance_valid(drv):
		var vel: Vector3 = m["vel"] as Vector3
		var spd: float = Vector2(vel.x, vel.z).length()
		drv.set_locomotion_speed(spd)
		var slump: float = float(m["stagger_slump_blend"])
		if bool(m["is_staggered"]):
			var wobble: float = sin(_stun_halo_angle * 2.8) * 0.045
			drv.rotation.x = lerpf(0.0, 0.34, slump) + wobble
			drv.rotation.z = lerpf(0.0, 0.16, slump) - wobble * 0.8
			drv.position.y = lerpf(0.0, -0.12, slump)
		elif slump > 0.0:
			slump = maxf(0.0, slump - dt * 7.5)
			m["stagger_slump_blend"] = slump
			drv.rotation.x = lerpf(0.0, 0.34, slump)
			drv.rotation.z = lerpf(0.0, 0.16, slump)
			drv.position.y = lerpf(0.0, -0.12, slump)
		if not drv.is_inside_tree():
			drv.step_procedural(dt)


func _sync_all_member_anchors() -> void:
	for m in opponent_squad:
		var node: Node3D = m.get("node", null)
		if node != null and is_instance_valid(node) and node is NPCTrainersCls.TrainerCompanionAnchor:
			var anc := node as NPCTrainersCls.TrainerCompanionAnchor
			if bool(m["ko"]):
				anc.is_staggered = false
				anc.is_telegraphing = false
				anc.in_perfect_dodge_window = false
			else:
				anc.is_staggered = bool(m["is_staggered"])
				anc.is_telegraphing = (int(m["state"]) == DuelState.TELEGRAPH)
				anc.in_perfect_dodge_window = _member_in_perfect_dodge_window(m)


func _resolve_moveset_for_trainer(trainer_id: String, species_name: String) -> Array[Dictionary]:
	if TRAINER_MOVESETS.has(trainer_id):
		return _duplicate_moveset(TRAINER_MOVESETS[trainer_id])
	return _resolve_moveset_for_species(species_name)


func _resolve_moveset_for_species(species_name: String) -> Array[Dictionary]:
	var sp_low: String = species_name.to_lower()
	var key: String = "trainer_maya"
	if sp_low.contains("shutter"):
		key = "trainer_maya"
	elif sp_low.contains("lace"):
		key = "trainer_devon"
	elif sp_low.contains("plush"):
		key = "trainer_marcus"
	elif sp_low.contains("verde") or sp_low.contains("kiln"):
		key = "trainer_clara"
	elif sp_low.contains("sona"):
		key = "trainer_kenji"
	elif sp_low.contains("lumen"):
		key = "trainer_hana"
	elif sp_low.contains("tock"):
		key = "trainer_arthur"
	elif sp_low.contains("strum") or sp_low.contains("chime"):
		key = "trainer_priya"
	elif sp_low.contains("volt"):
		key = "trainer_minjun"
	return _duplicate_moveset(TRAINER_MOVESETS[key])


static func _duplicate_moveset(raw_list: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for mv in raw_list:
		if typeof(mv) == TYPE_DICTIONARY:
			out.append((mv as Dictionary).duplicate(true))
	return out


static func _duel_state_name_for(st: int) -> String:
	match st:
		DuelState.CIRCLE_STALK:
			return "CIRCLE_STALK"
		DuelState.TELEGRAPH:
			return "TELEGRAPH"
		DuelState.EXECUTE:
			return "EXECUTE"
		DuelState.GUARD_STANCE:
			return "GUARD_STANCE"
		DuelState.RECOVER:
			return "RECOVER"
		DuelState.STAGGERED:
			return "STAGGERED"
		_:
			return "IDLE"


# =============================================================================
# Pre-Allocated 100% Procedural ArrayMesh Telegraph, Guard & Stagger Visuals
# (ZERO raw Godot PrimitiveMesh instances!)
# =============================================================================

static func _build_ring_array_mesh(inner_r: float, outer_r: float, segments: int = 28) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in range(segments):
		var a0: float = (float(i) / float(segments)) * TAU
		var a1: float = (float(i + 1) / float(segments)) * TAU
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var p_in0 := Vector3(c0 * inner_r, 0.0, s0 * inner_r)
		var p_out0 := Vector3(c0 * outer_r, 0.0, s0 * outer_r)
		var p_in1 := Vector3(c1 * inner_r, 0.0, s1 * inner_r)
		var p_out1 := Vector3(c1 * outer_r, 0.0, s1 * outer_r)
		# Tri 1
		verts.append(p_in0)
		verts.append(p_out0)
		verts.append(p_out1)
		# Tri 2
		verts.append(p_in0)
		verts.append(p_out1)
		verts.append(p_in1)
		for _k in range(6):
			norms.append(Vector3.UP)
		uvs.append(Vector2(0.0, 0.0))
		uvs.append(Vector2(1.0, 0.0))
		uvs.append(Vector2(1.0, 1.0))
		uvs.append(Vector2(0.0, 0.0))
		uvs.append(Vector2(1.0, 1.0))
		uvs.append(Vector2(0.0, 1.0))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


static func _build_disc_array_mesh(radius: float, segments: int = 24) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in range(segments):
		var a0: float = (float(i) / float(segments)) * TAU
		var a1: float = (float(i + 1) / float(segments)) * TAU
		verts.append(Vector3.ZERO)
		verts.append(Vector3(cos(a0) * radius, 0.0, sin(a0) * radius))
		verts.append(Vector3(cos(a1) * radius, 0.0, sin(a1) * radius))
		for _k in range(3):
			norms.append(Vector3.UP)
		uvs.append(Vector2(0.5, 0.5))
		uvs.append(Vector2(0.5 + cos(a0) * 0.5, 0.5 + sin(a0) * 0.5))
		uvs.append(Vector2(0.5 + cos(a1) * 0.5, 0.5 + sin(a1) * 0.5))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


static func _build_strip_array_mesh() -> ArrayMesh:
	var verts := PackedVector3Array([
		Vector3(-0.5, 0.0, -0.5),
		Vector3( 0.5, 0.0, -0.5),
		Vector3( 0.5, 0.0,  0.5),
		Vector3(-0.5, 0.0, -0.5),
		Vector3( 0.5, 0.0,  0.5),
		Vector3(-0.5, 0.0,  0.5),
	])
	var norms := PackedVector3Array([
		Vector3.UP, Vector3.UP, Vector3.UP,
		Vector3.UP, Vector3.UP, Vector3.UP,
	])
	var uvs := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
	])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


static func _build_octahedron_array_mesh(r: float = 0.09) -> ArrayMesh:
	var top := Vector3(0.0, r * 1.25, 0.0)
	var bot := Vector3(0.0, -r * 1.25, 0.0)
	var ring: Array[Vector3] = [
		Vector3( r, 0.0,  0.0),
		Vector3( 0.0, 0.0,  r),
		Vector3(-r, 0.0,  0.0),
		Vector3( 0.0, 0.0, -r),
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in range(4):
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		# Upper pyramid face
		var n_up: Vector3 = (b - top).cross(a - top).normalized()
		verts.append(top)
		verts.append(a)
		verts.append(b)
		for _k in range(3):
			norms.append(n_up)
		uvs.append(Vector2(0.5, 0.0))
		uvs.append(Vector2(0.0, 1.0))
		uvs.append(Vector2(1.0, 1.0))
		# Lower pyramid face
		var n_dn: Vector3 = (a - bot).cross(b - bot).normalized()
		verts.append(bot)
		verts.append(b)
		verts.append(a)
		for _k in range(3):
			norms.append(n_dn)
		uvs.append(Vector2(0.5, 1.0))
		uvs.append(Vector2(1.0, 0.0))
		uvs.append(Vector2(0.0, 0.0))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


func _ensure_visuals_built() -> void:
	if _squad_extras_root == null or not is_instance_valid(_squad_extras_root):
		_squad_extras_root = Node3D.new()
		_squad_extras_root.name = "DuelSquadExtrasRoot"
		add_child(_squad_extras_root)

	if _visuals_root != null and is_instance_valid(_visuals_root):
		return

	_visuals_root = Node3D.new()
	_visuals_root.name = "TrainerDuelVisualsRoot"
	add_child(_visuals_root)

	# 1. Outer & Inner Concentric Ground Telegraph Rings (100% procedural ArrayMesh!)
	_telegraph_ring_mat = StandardMaterial3D.new()
	_telegraph_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_telegraph_ring_mat.albedo_color = Color(1.0, 0.85, 0.35, 0.90)
	_telegraph_ring_mat.emission_enabled = true
	_telegraph_ring_mat.emission = Color(1.0, 0.85, 0.35)
	_telegraph_ring_mat.emission_energy_multiplier = 2.6

	_telegraph_inner_mat = StandardMaterial3D.new()
	_telegraph_inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_inner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_telegraph_inner_mat.albedo_color = Color(1.0, 0.96, 0.82, 0.94)
	_telegraph_inner_mat.emission_enabled = true
	_telegraph_inner_mat.emission = Color(1.0, 0.94, 0.72)
	_telegraph_inner_mat.emission_energy_multiplier = 3.2

	_telegraph_fill_mat = StandardMaterial3D.new()
	_telegraph_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_telegraph_fill_mat.albedo_color = Color(1.0, 0.82, 0.32, 0.24)

	_telegraph_ring = MeshInstance3D.new()
	_telegraph_ring.name = "DuelTelegraphRing"
	_telegraph_ring.mesh = _build_ring_array_mesh(0.88, 1.0, 28)
	_telegraph_ring.material_override = _telegraph_ring_mat
	_telegraph_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_ring.visible = false
	_visuals_root.add_child(_telegraph_ring)

	_telegraph_inner_ring = MeshInstance3D.new()
	_telegraph_inner_ring.name = "DuelTelegraphInnerRing"
	_telegraph_inner_ring.mesh = _build_ring_array_mesh(0.84, 0.96, 24)
	_telegraph_inner_ring.material_override = _telegraph_inner_mat
	_telegraph_inner_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_ring.add_child(_telegraph_inner_ring)

	_telegraph_fill_disc = MeshInstance3D.new()
	_telegraph_fill_disc.name = "DuelTelegraphDisc"
	_telegraph_fill_disc.mesh = _build_disc_array_mesh(0.92, 24)
	_telegraph_fill_disc.material_override = _telegraph_fill_mat
	_telegraph_fill_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_ring.add_child(_telegraph_fill_disc)

	# 2. Directional Beam / Lunge Lane Strip (procedural ArrayMesh!)
	_telegraph_lane_root = Node3D.new()
	_telegraph_lane_root.name = "DuelTelegraphLane"
	_telegraph_lane_root.visible = false
	_visuals_root.add_child(_telegraph_lane_root)

	_telegraph_lane_mat = StandardMaterial3D.new()
	_telegraph_lane_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_lane_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_lane_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_telegraph_lane_mat.albedo_color = Color(1.0, 0.86, 0.36, 0.30)
	_telegraph_lane_mat.emission_enabled = true
	_telegraph_lane_mat.emission = Color(1.0, 0.86, 0.36)
	_telegraph_lane_mat.emission_energy_multiplier = 2.4

	_telegraph_lane_strip = MeshInstance3D.new()
	_telegraph_lane_strip.mesh = _build_strip_array_mesh()
	_telegraph_lane_strip.material_override = _telegraph_lane_mat
	_telegraph_lane_strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_lane_root.add_child(_telegraph_lane_strip)

	# 3. Bolster Guard Poise Stance Ring (procedural ArrayMesh!)
	_guard_ring_mat = StandardMaterial3D.new()
	_guard_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_guard_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_guard_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_guard_ring_mat.albedo_color = Color(0.42, 0.90, 0.64, 0.84)
	_guard_ring_mat.emission_enabled = true
	_guard_ring_mat.emission = Color(0.42, 0.90, 0.64)
	_guard_ring_mat.emission_energy_multiplier = 2.6

	_guard_ring = MeshInstance3D.new()
	_guard_ring.name = "DuelBolsterGuardRing"
	_guard_ring.mesh = _build_ring_array_mesh(1.02, 1.24, 24)
	_guard_ring.material_override = _guard_ring_mat
	_guard_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_guard_ring.visible = false
	_visuals_root.add_child(_guard_ring)

	# 4. Coherence Break Orbiting Gold-Cyan Stun Halo (procedural diamond ArrayMesh!)
	_stun_halo_root = Node3D.new()
	_stun_halo_root.name = "DuelCoherenceBreakHalo"
	_stun_halo_root.visible = false
	_visuals_root.add_child(_stun_halo_root)

	var star_m := _build_octahedron_array_mesh(0.09)
	var gold_m := StandardMaterial3D.new()
	gold_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold_m.albedo_color = Color(1.0, 0.88, 0.30)
	gold_m.emission_enabled = true
	gold_m.emission = Color(1.0, 0.84, 0.24)
	gold_m.emission_energy_multiplier = 2.6

	var cyan_m := StandardMaterial3D.new()
	cyan_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cyan_m.albedo_color = Color(0.42, 0.94, 1.0)
	cyan_m.emission_enabled = true
	cyan_m.emission = Color(0.36, 0.92, 1.0)
	cyan_m.emission_energy_multiplier = 2.5

	for i in range(6):
		var pip := MeshInstance3D.new()
		pip.mesh = star_m
		pip.material_override = gold_m if (i % 2 == 0) else cyan_m
		pip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_stun_halo_root.add_child(pip)
		_stun_pips.append(pip)


func _configure_telegraph_colors(col: Color) -> void:
	if _telegraph_ring_mat != null:
		_telegraph_ring_mat.albedo_color = Color(col.r, col.g, col.b, 0.92)
		_telegraph_ring_mat.emission = col
	if _telegraph_inner_mat != null:
		var hi := col.lightened(0.34)
		_telegraph_inner_mat.albedo_color = Color(hi.r, hi.g, hi.b, 0.96)
		_telegraph_inner_mat.emission = hi
	if _telegraph_fill_mat != null:
		_telegraph_fill_mat.albedo_color = Color(col.r, col.g, col.b, 0.24)
	if _telegraph_lane_mat != null:
		_telegraph_lane_mat.albedo_color = Color(col.r, col.g, col.b, 0.32)
		_telegraph_lane_mat.emission = col


func _set_telegraph_visible(vis: bool, pattern: String) -> void:
	if _telegraph_ring != null:
		_telegraph_ring.visible = vis
	if _telegraph_lane_root != null:
		var show_lane: bool = vis and (
			pattern == "BEAM_CONE"
			or pattern == "LUNGE"
			or pattern == "PUDDLE_DASH"
			or pattern == "WEAVE_TRIPLE"
		)
		_telegraph_lane_root.visible = show_lane


func _update_telegraph_visual(m: Dictionary, progress: float) -> void:
	if _telegraph_ring == null:
		return
	var mv: Dictionary = m["current_move"] as Dictionary
	var pat: String = String(mv.get("pattern", "LUNGE"))
	var att_dir: Vector3 = m["attack_dir"] as Vector3
	var comp_pos: Vector3 = m["pos"] as Vector3
	var att_target: Vector3 = m["attack_target_pos"] as Vector3
	var att_rad: float = float(m["attack_radius_m"])
	var glint: float = 1.9 if _member_in_perfect_dodge_window(m) else 0.0
	var yaw_dir: float = atan2(att_dir.x, att_dir.z)

	var ring_pos: Vector3 = comp_pos if (pat == "RING_BURST" or pat == "GUARD_STANCE") else att_target
	_telegraph_ring.position = Vector3(ring_pos.x, 0.08, ring_pos.z)
	_telegraph_ring.rotation.y = yaw_dir
	_telegraph_ring.scale = Vector3(att_rad, 1.0, att_rad)

	var inner_s: float = clampf(0.16 + 0.84 * progress, 0.16, 1.0)
	if _telegraph_inner_ring != null:
		_telegraph_inner_ring.scale = Vector3(inner_s, 1.0, inner_s)
	if _telegraph_fill_disc != null:
		_telegraph_fill_disc.scale = Vector3(inner_s, 1.0, inner_s)

	if _telegraph_lane_root != null and _telegraph_lane_root.visible:
		_telegraph_lane_root.position = Vector3(comp_pos.x, 0.085, comp_pos.z)
		_telegraph_lane_root.rotation.y = yaw_dir
		var lane_len: float = maxf(2.4, float(mv.get("range_m", 5.5)))
		var lane_w: float = 2.4 if pat == "BEAM_CONE" else 1.55
		if _telegraph_lane_strip != null:
			var cur_l: float = lane_len * clampf(0.25 + 0.75 * progress, 0.25, 1.0)
			_telegraph_lane_strip.scale = Vector3(lane_w, 1.0, cur_l)
			_telegraph_lane_strip.position = Vector3(0.0, 0.0, cur_l * 0.5)

	if _telegraph_ring_mat != null:
		_telegraph_ring_mat.emission_energy_multiplier = 2.2 + 2.2 * progress + glint
	if _telegraph_lane_mat != null:
		_telegraph_lane_mat.emission_energy_multiplier = 2.0 + 2.0 * progress + glint


func _set_guard_visual_visible(vis: bool) -> void:
	if _guard_ring != null:
		_guard_ring.visible = vis


func _update_guard_visual(dt: float, center_pos: Vector3) -> void:
	if _guard_ring == null or not _guard_ring.visible:
		return
	_guard_ring.position = Vector3(center_pos.x, 0.58, center_pos.z)
	_guard_ring.rotation.y += dt * 3.2


func _set_stun_halo_visible(vis: bool) -> void:
	if _stun_halo_root != null:
		_stun_halo_root.visible = vis


func _step_stun_halo_visual(dt: float, center_pos: Vector3) -> void:
	if _stun_halo_root == null or not _stun_halo_root.visible:
		return
	_stun_halo_angle += dt * 4.5
	_stun_halo_root.position = Vector3(center_pos.x, 1.36, center_pos.z)
	var n: int = _stun_pips.size()
	for i in range(n):
		var ang: float = _stun_halo_angle + (float(i) / float(n)) * TAU
		var r: float = 0.52 if (i % 2 == 0) else 0.40
		var bob: float = sin(_stun_halo_angle * 2.0 + float(i) * 1.2) * 0.06
		_stun_pips[i].position = Vector3(cos(ang) * r, bob, sin(ang) * r)
		_stun_pips[i].rotation.y = -ang * 2.0


func _hide_all_visuals() -> void:
	_set_telegraph_visible(false, "")
	_set_guard_visual_visible(false)
	_set_stun_halo_visible(false)
