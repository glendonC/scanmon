# ui-system: unified
class_name NYCNPCTrainers
extends Node3D
## Living Autonomous NYC NPC Trainers & Pipeline 3B Companion Ecosystem ().
##
## Populates Manhattan right out of the box with 4 named NYC Trainers using the flagship
## 22-bone rigged `hero_trainer.glb` paired with distinct bespoke Blender district kits
## (`trainer_maya_kit.glb`, `trainer_devon_kit.glb`, `trainer_marcus_kit.glb`, `trainer_clara_kit.glb`,
## ZERO recycled generic pedestrians and ZERO raw primitives!) paired with live Pipeline 3B Scanmon
## companions assembled from `golden_blueprints.json` + `discovered_species_v1.json`:
## 1. Maya + Shutterhop - Wash Sq Arch / North Plaza
## 2. Devon + Lacelope - Wash Sq Perimeter Loop
## 3. Marcus + Plushdamper (quilted bolster) - West Village / Bleecker St (+ Wash Sq visits)
## 4. Clara + Verdelume - Northern SoHo (+ Astor Place visits)
##
## State Machine:
##   PATROL -> SOCIAL_PET -> AUTONOMOUS_SPAR (within 14m) -> PLAYER_CHALLENGE (`[F]`)
##
## Emits clean signals for `MainController` (`ReactionVFXPool`, `ScanmonAudioEngine`, HUD)
## and exports live beacon telemetry for `NYCMapIntroScreen`.

const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const HeroTrainerCtrl = preload("res://combat/trainer_controller.gd")
const PersonaCatalog = preload("res://world/npc_persona_catalog.gd")
const TrainerVisuals = preload("res://world/npc_trainer_visuals.gd")

enum TrainerState {
	PATROL,
	SOCIAL_PET,
	AUTONOMOUS_SPAR,
	PLAYER_CHALLENGE,
	DUEL_SIDELINE,
	RAID_ALLY,
	GROUP_PHOTO,
	CRAFT_ROUTINE,
}

# Peaceful City Default: Named NPCs perform real world craft roles (photographer, busker,
# battle-court challenger, artisan) instead of randomly launching street brawls in public plazas!
var allow_autonomous_street_spars: bool = false
var _city_court_center: Vector3 = Vector3(17.5, 0.0, 9.5)
var _city_court_radius_m: float = 9.5


## Live Lock-On & Combat-Query Anchor for each NPC Trainer's Pipeline 3B Companion.
## Exposes the exact same Lock-On / Telegraph / Stagger query surface as RivalCreatureAI
## so PlayerController Perfect Dodge and CombatFeedbackOverlay Lock-On Reticle work identically!
class TrainerCompanionAnchor extends Node3D:
	var trainer_id: String = ""
	var species_name: String = ""
	var is_staggered: bool = false
	var is_telegraphing: bool = false
	var in_perfect_dodge_window: bool = false
	var status_flags_cb: Callable = Callable()

	func get_lock_on_world_pos() -> Vector3:
		return global_position + Vector3(0.0, 0.78, 0.0)

	func is_telegraphing_attack() -> bool:
		return is_telegraphing

	func is_in_perfect_dodge_window() -> bool:
		return in_perfect_dodge_window

	func get_ability_context_flags(surface_flags: int = 0) -> int:
		if status_flags_cb.is_valid():
			return int(status_flags_cb.call(surface_flags))
		return surface_flags

signal npc_ability_vfx_requested(origin: Vector3, target: Vector3, channel: String, label: String)
signal npc_toast_requested(message: String)
signal npc_spar_started(trainer_name: String, species_name: String)
signal npc_raid_ally_attack(ally_name: String, species_name: String, origin: Vector3, target_pos: Vector3, channel: String, damage: int, poise_damage: int)
signal raid_ally_rally_started(boss_pos: Vector3, ally_count: int)
signal raid_ally_rally_ended()

const HERO_NPC_GLB_PATHS: PackedStringArray = [
	"res://assets/creatures/trainer/hero_trainer.glb",
]
const NPC_KIT_DIR: String = "res://assets/creatures/npcs/"


static func get_city_ground_elevation_y(city_id: String, pos_xz: Vector3) -> float:
	## Exact raised plaza deck height across all 4 global cities so NPC shoes, companions,
	## and grounded contact shadows rest cleanly ON TOP of every cobblestone/granite deck.
	match city_id:
		"london_soho":
			if absf(pos_xz.x) <= 25.0 and absf(pos_xz.z) <= 25.0:
				return 0.094
			return 0.0
		"seoul_hongdae":
			if absf(pos_xz.x) <= 25.0 and pos_xz.z >= -24.0 and pos_xz.z <= 25.0:
				return 0.092
			return 0.0
		"nyc_manhattan_lower", "":
			if Vector2(pos_xz.x, pos_xz.z).length() <= 38.0:
				return 0.044
			return 0.0
		"tokyo_shibuya":
			return 0.0
		_:
			if absf(pos_xz.x) <= 25.0 and absf(pos_xz.z) <= 25.0:
				return 0.082
			return 0.0

const AUTONOMOUS_SPAR_RANGE_M: float = 14.0
const COMPANION_FOLLOW_DIST_M: float = 1.8
const DEFAULT_TRAINER_HEIGHT_M: float = 1.72
const EMOTE_MARKS: PackedStringArray = ["!", "+", "~", "?"]
const RIM_TINT: Color = Color("#CFE6FF")  # ds-allow: 3D rim light tint on trainer bodies, world material, not UI
const CHANNEL_TINTS: Dictionary = {"Electric": Color(0.35, 0.88, 1.0), "Thermal": Color(1.0, 0.48, 0.22), "Fluid": Color(0.35, 0.72, 0.96), "Acoustic": Color(0.95, 0.78, 0.36), "Optical": Color(0.96, 0.94, 0.62), "Kinetic": Color(0.92, 0.76, 0.58)}  # ds-allow: 3D spar effect tints per attack channel, world VFX, not UI
const SPAR_TOAST_HEARING_DIST_M: float = 30.0
const DISTRICT_VISIT_DELAY_S: float = 18.0
const DISTRICT_VISIT_DURATION_S: float = 36.0
const RAID_PERIMETER_MIN_M: float = 11.0
const RAID_PERIMETER_MAX_M: float = 16.0
const RAID_ORBIT_MIN_M: float = 7.0
const RAID_ORBIT_MAX_M: float = 10.0
const WAVE5_FIXTURE_PATH: String = "res://assets/fixtures/wave5_discovered_species.json"

## Data-driven catalog accessors backed by `res://assets/world/npc_personas.v1.json`.
static func get_all_trainer_personas() -> Dictionary:
	return PersonaCatalog.get_all_trainer_personas()


static func get_nyc_trainer_specs() -> Array[Dictionary]:
	return PersonaCatalog.get_city_trainer_specs("nyc_manhattan_lower")


var trainers: Array[Dictionary] = []
var _obstacles: Array[Dictionary] = []  # {"center_xz": Vector2, "radius_m": float}
var _building_footprints: Array[PackedVector2Array] = []
var _obstacles_synced: bool = false
var _active_district: String = "washington_sq"
var _sim_time: float = 0.0
var _cached_catalog: Array = []

# Kaiju Community Raid Ally Convergence & Group Photo State ()
var _recruited_trainer_ids: Array[String] = []
var _raid_rally_active: bool = false
var _raid_boss_pos: Vector3 = Vector3.ZERO
var _group_photo_active: bool = false
var _raid_extra_allies_root: Node3D = null
var _raid_ally_units: Array[Dictionary] = []
var _raid_visiting_trainers: Array[Dictionary] = []
var _use_2d_repulsion_labels: bool = false
var _cue_trainer_id: String = ""
var _cue_frame: int = -10


static func clear_caches() -> void:
	TrainerVisuals.clear_caches()
	PersonaCatalog.clear_cache()


func _exit_tree() -> void:
	_cleanup_extra_raid_allies(true)


# -----------------------------------------------------------------------------
# Public Lifecycle, Spawning & World Obstacle API
# -----------------------------------------------------------------------------

func set_obstacles(obstacle_circles: Array, bldg_footprints: Array = []) -> void:
	_obstacles.clear()
	for c in obstacle_circles:
		if typeof(c) == TYPE_DICTIONARY and c.has("center_xz") and c.has("radius_m"):
			_obstacles.append({
				"center_xz": c["center_xz"] as Vector2,
				"radius_m": float(c["radius_m"]),
			})
	_building_footprints.clear()
	for fp in bldg_footprints:
		if fp is PackedVector2Array:
			_building_footprints.append(fp as PackedVector2Array)
	_obstacles_synced = true


func set_active_district(district_id: String) -> void:
	var clean_id: String = district_id.strip_edges().to_lower()
	if clean_id.is_empty():
		return
	_active_district = clean_id
	for tr in trainers:
		var home_d: String = String(tr["home_district"])
		var sec_d: String = String(tr["secondary_district"])
		if sec_d.is_empty():
			continue
		if clean_id == sec_d and not bool(tr["on_secondary_route"]):
			_switch_trainer_route(tr, true)
		elif clean_id == home_d and bool(tr["on_secondary_route"]):
			_switch_trainer_route(tr, false)


func clear_trainers(immediate: bool = false) -> void:
	var free_now: bool = immediate or not is_inside_tree()
	_cleanup_extra_raid_allies(true)
	_raid_rally_active = false
	_group_photo_active = false
	for tr in trainers:
		for key in ["trainer_node", "companion_container"]:
			var n: Node = tr.get(key, null)
			if n != null and is_instance_valid(n):
				if free_now:
					if n.get_parent() != null:
						n.get_parent().remove_child(n)
					n.free()
				else:
					n.queue_free()
	trainers.clear()


func spawn_trainers(
	golden_bps: Array,
	discovered_bps: Array,
	obstacle_circles: Array = [],
	bldg_footprints: Array = []
) -> int:
	clear_trainers()
	if not obstacle_circles.is_empty() or not bldg_footprints.is_empty():
		set_obstacles(obstacle_circles, bldg_footprints)
	else:
		_ensure_obstacles_loaded()

	# Resilient blueprint catalog merge so all 4 signature companions resolve cleanly
	var catalog: Array = []
	for bp in discovered_bps:
		if typeof(bp) == TYPE_DICTIONARY:
			catalog.append(bp)
	for bp in golden_bps:
		if typeof(bp) == TYPE_DICTIONARY:
			catalog.append(bp)
	if catalog.is_empty():
		for bp in UIKit.load_discovered_species():
			catalog.append(bp)
		for bp in Assembler.load_golden_blueprints():
			catalog.append(bp)
	else:
		# Ensure Compounding Species discovered species are available if caller only passed golden_bps
		var has_shutterhop := _find_blueprint(catalog, "species_shutterhop", "Shutterhop")
		if has_shutterhop.is_empty():
			for bp in UIKit.load_discovered_species():
				catalog.append(bp)
		var has_plush := _find_blueprint(catalog, "species_plushdamper", "Plushdamper")
		if has_plush.is_empty():
			for bp in Assembler.load_golden_blueprints():
				catalog.append(bp)
	_cached_catalog = catalog.duplicate()

	var packed_human := _load_trainer_packed_scene()
	var rim_tint := RIM_TINT

	var nyc_specs: Array[Dictionary] = get_nyc_trainer_specs()
	for idx in range(nyc_specs.size()):
		var spec: Dictionary = nyc_specs[idx]
		var tr_id: String = String(spec["id"])
		var tr_name: String = String(spec["name"])
		var sp_id: String = String(spec["species_id"])
		var sp_name: String = String(spec["species_name"])
		var beacon_col: Color = spec["beacon_color"] as Color
		var target_h: float = float(spec["height_m"])

		var bp: Dictionary = _find_blueprint(catalog, sp_id, sp_name)
		if bp.is_empty() and not catalog.is_empty():
			bp = catalog[idx % catalog.size()] as Dictionary
		var resolved_species_name: String = String(bp.get("display_name", sp_name)) if not bp.is_empty() else sp_name

		var primary_wps: Array[Vector3] = _copy_waypoints(spec["primary_waypoints"])
		var secondary_wps: Array[Vector3] = _copy_waypoints(spec["secondary_waypoints"])
		var anchor_xz: Vector2 = Vector2((spec["spawn_pos"] as Vector3).x, (spec["spawn_pos"] as Vector3).z)
		var start_pos: Vector3 = _resolve_clear_position(spec["spawn_pos"] as Vector3, anchor_xz)
		var next_wp: Vector3 = primary_wps[1 % primary_wps.size()] if primary_wps.size() > 1 else start_pos
		var init_dir: Vector3 = next_wp - start_pos
		init_dir.y = 0.0
		var init_fwd: Vector3 = init_dir.normalized() if init_dir.length_squared() > 0.001 else Vector3(0.0, 0.0, 1.0)
		var init_yaw: float = atan2(init_fwd.x, init_fwd.z)

		# 1. Trainer Root & Flagship 22-Bone Rigged NYC Human Avatar (ZERO primitives!)
		var trainer_root := Node3D.new()
		trainer_root.name = "Trainer_%s" % tr_name
		var tr_ground_y: float = get_city_ground_elevation_y("nyc_manhattan_lower", start_pos)
		trainer_root.position = Vector3(start_pos.x, tr_ground_y, start_pos.z)
		trainer_root.rotation.y = init_yaw
		add_child(trainer_root)

		var human_info := _build_trainer_human_visual(
			trainer_root,
			idx,
			packed_human,
			target_h,
			spec["outfit"] as Dictionary,
			tr_id
		)

		# 2. Crisp Overhead 3D Nametag (`MAYA · SHUTTERHOP` + subtle colored status accent)
		var tag_nodes := _build_overhead_nametag(trainer_root, tr_name, resolved_species_name, beacon_col, target_h)

		# 3. Real Pipeline 3B Scanmon Companion (assembled from golden + Compounding Species blueprints!)
		var comp_container := TrainerCompanionAnchor.new()
		comp_container.name = "Companion_%s_%s" % [tr_name, resolved_species_name]
		comp_container.trainer_id = tr_id
		comp_container.species_name = resolved_species_name
		var init_right := Vector3(init_fwd.z, 0.0, -init_fwd.x)
		var comp_start := _resolve_clear_position(
			start_pos - init_fwd * 1.55 + init_right * 0.92,
			anchor_xz
		)
		var comp_ground_y: float = get_city_ground_elevation_y("nyc_manhattan_lower", comp_start)
		comp_container.position = Vector3(comp_start.x, comp_ground_y, comp_start.z)
		comp_container.rotation.y = init_yaw
		add_child(comp_container)

		var comp_driver: RigDriver = null
		if not bp.is_empty():
			comp_driver = Assembler.assemble_creature(bp, rim_tint)
			if comp_driver != null:
				comp_driver.name = "Pipeline3B_%s" % resolved_species_name
				comp_container.add_child(comp_driver)

		var emote_lbl := _build_floating_emote_label(comp_container, beacon_col)
		var abilities: Array[Dictionary] = _extract_blueprint_abilities(bp, spec["fallback_abilities"])

		var persona_d: Dictionary = PersonaCatalog.get_trainer_persona(tr_id)
		var bp_dom_mat: String = String(bp.get("taxonomy", {}).get("dominant_material", String(persona_d.get("dominant_material", "metal_alloy"))))

		var rec: Dictionary = {
			"id": tr_id,
			"name": tr_name,
			"city_id": "nyc_manhattan_lower",
			"role": String(persona_d.get("role", "NYC FIELD TRAINER")),
			"species_id": sp_id,
			"species_name": resolved_species_name,
			"dominant_material": bp_dom_mat,
			"default_squad_size": int(persona_d.get("default_squad_size", 2)),
			"recruited": _recruited_trainer_ids.has(tr_id),
			"blueprint": bp.duplicate(true),
			"home_district": String(spec["home_district"]),
			"secondary_district": String(spec["secondary_district"]),
			"on_secondary_route": false,
			"away_visit_timer": 0.0,
			"visit_return_timer": 0.0,
			"beacon_color": beacon_col,
			"walk_speed": float(spec["walk_speed"]),
			"is_jogger": bool(spec["is_jogger"]),
			"state": TrainerState.PATROL,
			"state_timer": 0.0,
			"social_timer": float(spec["social_period_s"]) - float(idx) * 1.6,
			"spar_cooldown": float(spec["initial_spar_cd"]),
			"spar_partner_idx": -1,
			"spar_is_leader": false,
			"spar_turn_timer": 0.0,
			"spar_turn_idx": 0,
			"spar_telegraph_sent": false,
			"spar_focus_pos": start_pos,
			"challenge_target_pos": start_pos,
			"pos": Vector3(start_pos.x, 0.0, start_pos.z),
			"height_m": target_h,
			"vel": init_fwd * float(spec["walk_speed"]),
			"yaw": init_yaw,
			"comp_pos": Vector3(comp_start.x, 0.0, comp_start.z),
			"comp_vel": Vector3.ZERO,
			"comp_yaw": init_yaw,
			"comp_hop_timer": 2.4 + float(idx) * 0.7,
			"primary_waypoints": primary_wps,
			"secondary_waypoints": secondary_wps,
			"wp_index": 1 % maxi(primary_wps.size(), 1),
			"phase": float(idx) * 1.13,
			"abilities": abilities,
			"ability_cursor": 0,
			"trainer_node": trainer_root,
			"companion_container": comp_container,
			"companion_driver": comp_driver,
			"nametag_main": tag_nodes["main"],
			"nametag_accent": tag_nodes["accent"],
			"nametag_backdrop": tag_nodes["backdrop"],
			"nametag_backdrop_mat": tag_nodes["backdrop_mat"],
			"emote_label": emote_lbl,
			"emote_timer": 0.0,
			"emote_duration": 1.15,
			"emote_base_y": 1.32,
			"active_clip": String((human_info.get("clips", {}) as Dictionary).get("walk", "")),
			"anim_player": human_info.get("anim_player", null),
			"clips": human_info.get("clips", {}),
			"skeleton": human_info.get("skeleton", null),
			"bone_indices": human_info.get("bone_indices", {}),
			"uses_glb": bool(human_info.get("uses_glb", false)),
			"uses_hero_rig": bool(human_info.get("uses_hero_rig", false)),
			"npc_kit_loaded": bool(human_info.get("npc_kit_loaded", false)),
			"npc_kit_path": String(human_info.get("npc_kit_path", "")),
			"defeated": false,
			"duel_active": false,
			"duel_cheer_timer": 1.6,
			"duel_sideline_pos": Vector3(start_pos.x, 0.0, start_pos.z),
			"duel_cheer_phase": float(idx) * 0.85,
			"world_behavior_role": _resolve_world_behavior_role(tr_id, String(persona_d.get("role", ""))),
			"craft_timer": 4.0 + float(idx) * 2.2,
			"craft_pulse_timer": 0.0,
		}
		trainers.append(rec)

	return trainers.size()


func set_city_battle_court(center: Vector3, radius_m: float = 9.5) -> void:
	_city_court_center = Vector3(center.x, 0.0, center.z)
	_city_court_radius_m = maxf(6.5, radius_m)


func get_busker_positions() -> Array[Vector3]:
	## Returns world positions of actively performing busker/musician NPCs so civilians gather & listen!
	var spots: Array[Vector3] = []
	for tr in trainers:
		var wrole: String = String(tr.get("world_behavior_role", ""))
		if wrole == "busker" and not bool(tr.get("duel_active", false)):
			var p: Vector3 = tr["pos"] as Vector3
			spots.append(Vector3(p.x, 0.0, p.z))
	return spots


static func _resolve_world_behavior_role(tr_id: String, role_title: String) -> String:
	var key := (tr_id + " " + role_title).to_lower()
	if key.contains("marcus") or key.contains("minjun") or key.contains("kenji") or key.contains("busk") or key.contains("music") or key.contains("dj") or key.contains("guitar") or key.contains("acoustic") or key.contains("vinyl") or key.contains("sound"):
		return "busker"
	if key.contains("devon") or key.contains("hana") or key.contains("duel") or key.contains("challenger") or key.contains("skate") or key.contains("board") or key.contains("striker") or key.contains("runner"):
		return "court_challenger"
	if key.contains("maya") or key.contains("photo") or key.contains("lens") or key.contains("shutter") or key.contains("optics"):
		return "photographer"
	return "artisan"


func get_trainer_count() -> int:
	return trainers.size()


func get_trainer_by_id(trainer_id: String) -> Dictionary:
	var idx: int = _find_trainer_index(trainer_id)
	if idx < 0:
		return {}
	return trainers[idx]


func get_trainer_companion_node(trainer_id: String) -> Node3D:
	var idx: int = _find_trainer_index(trainer_id)
	if idx < 0:
		return null
	var comp: Node3D = trainers[idx].get("companion_container", null)
	if comp != null and is_instance_valid(comp):
		return comp
	return null


func get_trainer_companion_driver(trainer_id: String) -> RigDriver:
	var idx: int = _find_trainer_index(trainer_id)
	if idx < 0:
		return null
	var drv: RigDriver = trainers[idx].get("companion_driver", null)
	if drv != null and is_instance_valid(drv):
		return drv
	return null


func is_trainer_defeated(trainer_id: String) -> bool:
	var idx: int = _find_trainer_index(trainer_id)
	if idx < 0:
		return false
	return bool(trainers[idx].get("defeated", false))


func get_defeated_trainer_ids() -> Array[String]:
	var out: Array[String] = []
	for tr in trainers:
		if bool(tr.get("defeated", false)):
			out.append(String(tr["id"]))
	return out


func set_trainer_recruited(trainer_id: String, recruited: bool = true) -> bool:
	var tid: String = trainer_id.strip_edges().to_lower()
	if tid.is_empty():
		return false
	if recruited:
		if not _recruited_trainer_ids.has(tid):
			_recruited_trainer_ids.append(tid)
	else:
		_recruited_trainer_ids.erase(tid)

	var idx: int = _find_trainer_index(tid)
	if idx >= 0:
		var tr: Dictionary = trainers[idx]
		tr["recruited"] = recruited
		if not bool(tr.get("duel_active", false)) and not _raid_rally_active:
			_refresh_idle_nametag(tr)
		if recruited:
			_show_emote(tr, "!", DS.INK, 1.35)
		return true
	return PersonaCatalog.has_trainer_persona(tid)


func is_trainer_recruited(trainer_id: String) -> bool:
	var tid: String = trainer_id.strip_edges().to_lower()
	if _recruited_trainer_ids.has(tid):
		return true
	var idx: int = _find_trainer_index(tid)
	if idx >= 0:
		return bool(trainers[idx].get("recruited", false))
	return false


func get_recruited_trainer_ids() -> Array[String]:
	return _recruited_trainer_ids.duplicate()


## 1-Call Rich NPC Persona Metadata for NPCDialogueOverlay across all 10 4-City Trainers
## (NYC: Maya, Devon, Marcus, Clara | Tokyo: Kenji, Hana | London: Arthur, Priya | Seoul: Minjun, Sora).
func get_trainer_dialogue_info(trainer_id: String) -> Dictionary:
	var tid: String = trainer_id.strip_edges().to_lower()
	if tid.is_empty():
		return {}
	if not PersonaCatalog.has_trainer_persona(tid) and PersonaCatalog.has_trainer_persona("trainer_" + tid):
		tid = "trainer_" + tid

	var idx: int = _find_trainer_index(tid)
	var live_tr: Dictionary = trainers[idx] if idx >= 0 else {}
	var persona: Dictionary = PersonaCatalog.get_trainer_persona(tid)
	if live_tr.is_empty() and persona.is_empty():
		return {}

	var t_name: String = String(live_tr.get("name", persona.get("name", "Trainer")))
	var role: String = String(live_tr.get("role", persona.get("role", "FIELD TRAINER")))
	var city_id: String = String(live_tr.get("city_id", persona.get("city_id", "nyc_manhattan_lower")))
	var sp_id: String = String(live_tr.get("species_id", persona.get("partner_species_id", "")))
	var sp_name: String = String(live_tr.get("species_name", persona.get("partner_name", "")))
	var dom_mat: String = String(persona.get("dominant_material", "metal_alloy"))
	if not live_tr.is_empty():
		var bp: Dictionary = live_tr.get("blueprint", {}) as Dictionary
		var tax_mat: String = String(bp.get("taxonomy", {}).get("dominant_material", ""))
		if not tax_mat.is_empty():
			dom_mat = tax_mat
		elif not String(live_tr.get("dominant_material", "")).is_empty():
			dom_mat = String(live_tr["dominant_material"])

	var defeated: bool = bool(live_tr.get("defeated", false))
	var recruited: bool = is_trainer_recruited(tid)
	var base_sq: int = int(live_tr.get("default_squad_size", persona.get("default_squad_size", 2)))
	var def_squad_size: int = 3 if defeated else clampi(base_sq, 1, 3)
	var pos: Vector3 = (live_tr["pos"] as Vector3) if not live_tr.is_empty() else (persona.get("spawn_pos", Vector3.ZERO) as Vector3)
	var beacon_col: Color = (live_tr["beacon_color"] as Color) if not live_tr.is_empty() else (persona.get("beacon_color", DS.SEM_BREAK) as Color)
	var home_dist: String = String(live_tr.get("home_district", persona.get("home_district", "")))

	return {
		"id": tid,
		"trainer_id": tid,
		"name": t_name,
		"trainer_name": t_name,
		"role": role,
		"city_id": city_id,
		"partner_species_id": sp_id,
		"species_id": sp_id,
		"partner_name": sp_name,
		"species_name": sp_name,
		"dominant_material": dom_mat,
		"defeated": defeated,
		"recruited": recruited,
		"default_squad_size": def_squad_size,
		"squad_size": def_squad_size,
		"position": pos,
		"height_m": float(live_tr.get("height_m", persona.get("height_m", DEFAULT_TRAINER_HEIGHT_M))),
		"home_district": home_dist,
		"beacon_color": beacon_col,
	}


func get_all_trainer_dialogue_infos() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for tid in PersonaCatalog.get_all_trainer_personas().keys():
		var info := get_trainer_dialogue_info(String(tid))
		if not info.is_empty():
			out.append(info)
	return out


# -----------------------------------------------------------------------------
# Kaiju Community Raid Ally Convergence & Group Photo Mode ()
# -----------------------------------------------------------------------------

func is_raid_ally_rally_active() -> bool:
	return _raid_rally_active


func get_active_raid_ally_count() -> int:
	if not _raid_rally_active:
		return 0
	return _raid_ally_units.size()


func get_raid_ally_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for u in _raid_ally_units:
		var n: Node3D = u.get("node", null)
		if n != null and is_instance_valid(n):
			out.append(n)
	return out


func get_raid_ally_trainer_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for tr in trainers:
		if int(tr.get("state", -1)) in [TrainerState.RAID_ALLY, TrainerState.GROUP_PHOTO]:
			var tn: Node3D = tr.get("trainer_node", null)
			if tn != null and is_instance_valid(tn):
				out.append(tn)
	for vt in _raid_visiting_trainers:
		var vn: Node3D = vt.get("trainer_node", null)
		if vn != null and is_instance_valid(vn):
			out.append(vn)
	return out


func start_raid_ally_rally(boss_pos: Vector3, recruited_ids: Array = []) -> int:
	if _raid_rally_active:
		end_raid_ally_rally()

	_raid_rally_active = true
	_group_photo_active = false
	_raid_boss_pos = Vector3(boss_pos.x, 0.0, boss_pos.z)
	_ensure_raid_allies_root()

	# Merge caller-supplied recruited_ids + locally stored recruited IDs
	var recruited_set: Dictionary = {}
	for rid in _recruited_trainer_ids:
		var clean_r := String(rid).strip_edges().to_lower()
		if not clean_r.is_empty():
			recruited_set[clean_r] = true
	for rid_v in recruited_ids:
		var clean_r2 := String(rid_v).strip_edges().to_lower()
		if not clean_r2.is_empty():
			recruited_set[clean_r2] = true

	var catalog := _resolve_full_species_catalog()
	var local_ids: Dictionary = {}
	for tr in trainers:
		local_ids[String(tr["id"]).to_lower()] = true

	var visiting_ids: Array[String] = []
	for rid_k in recruited_set.keys():
		var r_str := String(rid_k)
		if not local_ids.has(r_str) and PersonaCatalog.has_trainer_persona(r_str):
			visiting_ids.append(r_str)

	var total_trainers: int = maxi(trainers.size() + visiting_ids.size(), 1)
	var rim_tint := RIM_TINT
	var slot_cursor: int = 0
	var unit_cursor: int = 0
	var boss_anchor_xz := Vector2(_raid_boss_pos.x, _raid_boss_pos.z)

	var assigned_watch_angles: Array[float] = []

	# 1. Rally ALL active-city NPC Trainers to the 11-16m plaza perimeter & deploy their Scanmon!
	for i in range(trainers.size()):
		var tr: Dictionary = trainers[i]
		var tid: String = String(tr["id"]).to_lower()
		var is_rec: bool = recruited_set.has(tid)

		# Release any active spar cleanly before joining Kaiju Raid
		var old_partner: int = int(tr.get("spar_partner_idx", -1))
		if old_partner >= 0 and old_partner < trainers.size():
			trainers[old_partner]["spar_partner_idx"] = -1
			trainers[old_partner]["spar_is_leader"] = false
		tr["spar_partner_idx"] = -1
		tr["spar_is_leader"] = false
		tr["duel_active"] = false

		tr["pre_raid_pos"] = tr["pos"] as Vector3
		tr["pre_raid_comp_pos"] = tr["comp_pos"] as Vector3
		tr["state"] = TrainerState.RAID_ALLY
		tr["raid_recruited"] = is_rec
		tr["raid_cheer_timer"] = 0.9 + float(i) * 0.42

		var cur_p: Vector3 = tr["pos"] as Vector3
		var dist_to_boss: float = Vector2(cur_p.x - _raid_boss_pos.x, cur_p.z - _raid_boss_pos.z).length()
		var watch_ang: float = (float(slot_cursor) / float(total_trainers)) * TAU + 0.32
		# Nearby trainers sprint straight to their nearest clear perimeter vantage instead of crossing the whole plaza!
		if dist_to_boss >= 7.0 and dist_to_boss <= 24.0:
			watch_ang = atan2(cur_p.z - _raid_boss_pos.z, cur_p.x - _raid_boss_pos.x)
		# Keep angular separation from already-assigned perimeter spots
		for _sep_try in range(12):
			var too_close := false
			for prev_a in assigned_watch_angles:
				if absf(wrapf(watch_ang - prev_a, -PI, PI)) < 0.52:
					too_close = true
					break
			if not too_close:
				break
			watch_ang += 0.56
		assigned_watch_angles.append(watch_ang)

		var watch_rad: float = clampf(12.0 + float(slot_cursor % 3) * 1.65, RAID_PERIMETER_MIN_M + 0.3, RAID_PERIMETER_MAX_M - 0.3)
		var watch_pos: Vector3 = _compute_raid_ring_point(_raid_boss_pos, watch_ang, watch_rad, RAID_PERIMETER_MIN_M, RAID_PERIMETER_MAX_M)
		var resolved_ang: float = atan2(watch_pos.z - _raid_boss_pos.z, watch_pos.x - _raid_boss_pos.x)
		tr["raid_watch_pos"] = watch_pos
		tr["raid_watch_angle"] = resolved_ang

		# If trainer patrols a distant Manhattan district (e.g. West Village / SoHo), stage them on an outer
		# sprint approach ring (~19.2m) so they visibly charge into the 11-16m plaza perimeter right away!
		if dist_to_boss > 24.0 or dist_to_boss < 7.0:
			var approach_pos: Vector3 = _resolve_clear_position(
				_raid_boss_pos + Vector3(cos(resolved_ang) * 19.2, 0.0, sin(resolved_ang) * 19.2),
				boss_anchor_xz
			)
			tr["pos"] = approach_pos
			tr["comp_pos"] = _resolve_clear_position(
				_raid_boss_pos + Vector3(cos(resolved_ang) * 16.5, 0.0, sin(resolved_ang) * 16.5),
				boss_anchor_xz,
				0.42
			)
			var tr_node: Node3D = tr.get("trainer_node", null)
			if tr_node != null and is_instance_valid(tr_node):
				tr_node.position = approach_pos
			var comp_c: Node3D = tr.get("companion_container", null)
			if comp_c != null and is_instance_valid(comp_c):
				comp_c.position = tr["comp_pos"] as Vector3

		_set_nametag_status(tr, "RAID ALLY")
		_show_emote(tr, "!", DS.INK if is_rec else (tr["beacon_color"] as Color), 1.45)

		# Primary companion joins Raid Ally combat orbit (7-10m ring)
		var orbit_rad: float = clampf(7.45 + float(unit_cursor % 4) * 0.68, RAID_ORBIT_MIN_M + 0.2, RAID_ORBIT_MAX_M - 0.2)
		var init_orb_pt := _compute_raid_ring_point(_raid_boss_pos, resolved_ang, orbit_rad, RAID_ORBIT_MIN_M, RAID_ORBIT_MAX_M)
		var init_orb_ang: float = atan2(init_orb_pt.z - _raid_boss_pos.z, init_orb_pt.x - _raid_boss_pos.x)
		_raid_ally_units.append({
			"is_extra": false,
			"local_trainer_idx": i,
			"trainer_id": tid,
			"ally_name": String(tr["name"]),
			"species_name": String(tr["species_name"]),
			"node": tr.get("companion_container", null),
			"driver": tr.get("companion_driver", null),
			"abilities": tr.get("abilities", []),
			"ability_cursor": 0,
			"orbit_radius": orbit_rad,
			"orbit_angle": init_orb_ang,
			"orbit_speed": 0.66 if (unit_cursor % 2 == 0) else -0.62,
			"attack_cd": 0.55 + float(unit_cursor) * 0.28,
			"telegraph_sent": false,
			"pos": tr["comp_pos"] as Vector3,
			"vel": Vector3.ZERO,
			"yaw": float(tr["comp_yaw"]),
			"beacon_color": tr["beacon_color"] as Color,
		})
		unit_cursor += 1

		# Recruited allies deploy a SECOND Pipeline 3B Scanmon into Raid Ally combat!
		if is_rec:
			var sec_unit := _spawn_extra_raid_ally_creature(
				tid,
				String(tr["name"]),
				tr["beacon_color"] as Color,
				resolved_ang + 0.38,
				unit_cursor,
				catalog,
				rim_tint,
				true
			)
			if not sec_unit.is_empty():
				_raid_ally_units.append(sec_unit)
				unit_cursor += 1

		slot_cursor += 1

	# 2. Cross-City Recruited Allies also rally in with BOTH their primary & secondary Scanmon!
	var packed_human := _load_trainer_packed_scene()
	for v_i in range(visiting_ids.size()):
		var vtid: String = visiting_ids[v_i]
		var persona: Dictionary = PersonaCatalog.get_trainer_persona(vtid)
		var v_name: String = String(persona["name"])
		var v_col: Color = persona["beacon_color"] as Color
		var v_h: float = float(persona.get("height_m", 1.72))

		var watch_ang: float = (float(slot_cursor) / float(total_trainers)) * TAU + 0.32
		var watch_rad: float = clampf(12.2 + float(slot_cursor % 3) * 1.65, RAID_PERIMETER_MIN_M + 0.2, RAID_PERIMETER_MAX_M - 0.3)
		var watch_pos: Vector3 = _compute_raid_ring_point(_raid_boss_pos, watch_ang, watch_rad, RAID_PERIMETER_MIN_M, RAID_PERIMETER_MAX_M)
		var start_pos: Vector3 = _resolve_clear_position(
			_raid_boss_pos + Vector3(cos(watch_ang) * 18.8, 0.0, sin(watch_ang) * 18.8),
			boss_anchor_xz
		)
		var to_b := _raid_boss_pos - start_pos
		to_b.y = 0.0
		var v_yaw: float = atan2(to_b.x, to_b.z) if to_b.length_squared() > 0.01 else 0.0

		var v_root := Node3D.new()
		v_root.name = "RaidVisitor_%s" % v_name
		v_root.position = start_pos
		v_root.rotation.y = v_yaw
		_raid_extra_allies_root.add_child(v_root)

		var v_human := _build_trainer_human_visual(v_root, 10 + v_i, packed_human, v_h, persona["outfit"] as Dictionary, vtid)
		var v_tags := _build_overhead_nametag(v_root, v_name, String(persona["partner_name"]), v_col, v_h)
		var v_emote := _build_floating_emote_label(v_root, v_col)

		var v_rec: Dictionary = {
			"id": vtid,
			"name": v_name,
			"species_name": String(persona["partner_name"]),
			"beacon_color": v_col,
			"state": TrainerState.RAID_ALLY,
			"is_jogger": false,
			"walk_speed": 2.2,
			"pos": start_pos,
			"vel": Vector3.ZERO,
			"yaw": v_yaw,
			"phase": float(v_i) * 1.17,
			"raid_watch_pos": watch_pos,
			"raid_watch_angle": watch_ang,
			"raid_recruited": true,
			"raid_cheer_timer": 1.1 + float(v_i) * 0.45,
			"duel_cheer_phase": float(v_i) * 0.77,
			"trainer_node": v_root,
			"nametag_main": v_tags["main"],
			"nametag_accent": v_tags["accent"],
			"nametag_backdrop": v_tags["backdrop"],
			"nametag_backdrop_mat": v_tags["backdrop_mat"],
			"emote_label": v_emote,
			"emote_timer": 0.0,
			"emote_duration": 1.2,
			"emote_base_y": v_h + 0.15,
			"active_clip": String((v_human.get("clips", {}) as Dictionary).get("walk", "")),
			"anim_player": v_human.get("anim_player", null),
			"clips": v_human.get("clips", {}),
			"skeleton": v_human.get("skeleton", null),
			"bone_indices": v_human.get("bone_indices", {}),
			"uses_glb": bool(v_human.get("uses_glb", false)),
			"uses_hero_rig": bool(v_human.get("uses_hero_rig", false)),
			"npc_kit_loaded": bool(v_human.get("npc_kit_loaded", false)),
			"npc_kit_path": String(v_human.get("npc_kit_path", "")),
			"defeated": false,
			"duel_active": false,
		}
		_set_nametag_status(v_rec, "RAID ALLY")
		_show_emote(v_rec, "!", DS.INK, 1.45)
		_raid_visiting_trainers.append(v_rec)

		# Visiting recruited ally deploys BOTH primary & secondary Scanmon!
		var p_unit := _spawn_extra_raid_ally_creature(vtid, v_name, v_col, watch_ang - 0.18, unit_cursor, catalog, rim_tint, false)
		if not p_unit.is_empty():
			_raid_ally_units.append(p_unit)
			unit_cursor += 1
		var s_unit := _spawn_extra_raid_ally_creature(vtid, v_name, v_col, watch_ang + 0.24, unit_cursor, catalog, rim_tint, true)
		if not s_unit.is_empty():
			_raid_ally_units.append(s_unit)
			unit_cursor += 1

		slot_cursor += 1

	raid_ally_rally_started.emit(_raid_boss_pos, _raid_ally_units.size())
	return _raid_ally_units.size()


func step_raid_allies(delta: float, boss_pos: Vector3 = Vector3.INF) -> void:
	if not _raid_rally_active or delta <= 0.0:
		return
	var dt: float = minf(delta, 0.05)
	_sim_time += dt

	if boss_pos != Vector3.INF and is_finite(boss_pos.x) and is_finite(boss_pos.z):
		_raid_boss_pos = Vector3(boss_pos.x, 0.0, boss_pos.z)

	if _group_photo_active:
		_step_group_photo_idle(dt)
		return

	# 1. Step local & visiting NPC Trainers (sprint to 11-16m ring -> cheer/point heroic watch pose!)
	for tr in trainers:
		if int(tr.get("state", -1)) == TrainerState.RAID_ALLY:
			_step_single_raid_trainer(tr, dt)
	for vtr in _raid_visiting_trainers:
		_step_single_raid_trainer(vtr, dt)

	# 2. Step ALL deployed Raid Ally Scanmon (orbit 7-10m around Kaiju + fire elemental attacks!)
	var anchor_xz := Vector2(_raid_boss_pos.x, _raid_boss_pos.z)
	for ui in range(_raid_ally_units.size()):
		var u: Dictionary = _raid_ally_units[ui]
		var rad: float = float(u["orbit_radius"])
		var cur_ang: float = float(u["orbit_angle"])
		var orb_spd: float = float(u["orbit_speed"])
		var next_ang: float = cur_ang + orb_spd * dt
		var desired_pos: Vector3 = _raid_boss_pos + Vector3(cos(next_ang) * rad, 0.0, sin(next_ang) * rad)

		# If the orbit arc meets a landmark obstacle (e.g. Wash Sq Fountain), reverse smoothly
		# along the clear open plaza arc so Scanmon NEVER clip obstacles or get pushed into the Kaiju!
		if not _is_point_clear_of_world(desired_pos, 0.65):
			var alt_ang: float = cur_ang - orb_spd * dt
			var alt_pos: Vector3 = _raid_boss_pos + Vector3(cos(alt_ang) * rad, 0.0, sin(alt_ang) * rad)
			if _is_point_clear_of_world(alt_pos, 0.65):
				orb_spd = -orb_spd
				u["orbit_speed"] = orb_spd
				next_ang = alt_ang
				desired_pos = alt_pos
			else:
				desired_pos = _compute_raid_ring_point(_raid_boss_pos, next_ang, rad, RAID_ORBIT_MIN_M, RAID_ORBIT_MAX_M)
				next_ang = atan2(desired_pos.z - _raid_boss_pos.z, desired_pos.x - _raid_boss_pos.x)
		u["orbit_angle"] = next_ang

		var pos: Vector3 = u["pos"] as Vector3
		var diff: Vector3 = desired_pos - pos
		diff.y = 0.0
		var dist_t: float = diff.length()
		var desired_vel := Vector3.ZERO
		if dist_t > 0.20:
			desired_vel = (diff / dist_t) * minf(7.4, dist_t * 3.6)

		# Tangential steering around obstacles & Kaiju inner danger zone (< RAID_ORBIT_MIN_M)
		desired_vel += _compute_avoidance_steering(pos, desired_vel, -1)
		var from_boss := pos - _raid_boss_pos
		from_boss.y = 0.0
		var d_boss: float = from_boss.length()
		if d_boss < RAID_ORBIT_MIN_M and d_boss > 0.01:
			desired_vel += (from_boss / d_boss) * ((RAID_ORBIT_MIN_M - d_boss) * 4.2)

		var vel: Vector3 = (u["vel"] as Vector3).lerp(desired_vel, clampf(dt * 8.5, 0.0, 1.0))
		pos += vel * dt
		pos = _resolve_clear_position(pos, anchor_xz, 0.42)
		pos.y = 0.0
		u["pos"] = pos
		u["vel"] = vel

		# Face Kaiju center smoothly
		var to_boss: Vector3 = _raid_boss_pos - pos
		to_boss.y = 0.0
		if to_boss.length_squared() > 0.01:
			u["yaw"] = lerp_angle(float(u["yaw"]), atan2(to_boss.x, to_boss.z), clampf(dt * 9.5, 0.0, 1.0))

		var u_node: Node3D = u.get("node", null)
		if u_node != null and is_instance_valid(u_node):
			u_node.position = pos
			u_node.rotation.y = float(u["yaw"])

		var drv: RigDriver = u.get("driver", null)
		var spd: float = Vector2(vel.x, vel.z).length()
		if drv != null and is_instance_valid(drv):
			drv.set_locomotion_speed(spd)
			if not drv.is_inside_tree():
				drv.step_procedural(dt)
				if drv.anim_player != null:
					drv.anim_player.advance(dt)

		# Sync local companion dictionary mirror if this unit is a local trainer's companion
		var loc_i: int = int(u.get("local_trainer_idx", -1))
		if loc_i >= 0 and loc_i < trainers.size():
			trainers[loc_i]["comp_pos"] = pos
			trainers[loc_i]["comp_vel"] = vel
			trainers[loc_i]["comp_yaw"] = float(u["yaw"])

		# Periodic elemental Raid Ally attacks!
		var cd: float = float(u["attack_cd"]) - dt
		u["attack_cd"] = cd
		if cd <= 0.36 and not bool(u["telegraph_sent"]):
			u["telegraph_sent"] = true
			if drv != null and is_instance_valid(drv):
				drv.trigger_squash_impulse(0.76)
				drv.trigger_status_glow(u["beacon_color"] as Color, 0.90)

		if cd <= 0.0:
			var abls: Array = u.get("abilities", [])
			var ab: Dictionary = {"channel": "Kinetic", "label": "Squad Strike"}
			if not abls.is_empty():
				var cur: int = int(u["ability_cursor"]) % abls.size()
				u["ability_cursor"] = (cur + 1) % abls.size()
				ab = abls[cur] as Dictionary
			var ch: String = String(ab.get("channel", "Kinetic"))
			var lbl: String = String(ab.get("label", "Squad Strike"))
			if drv != null and is_instance_valid(drv):
				drv.trigger_attack_pose(0.46)
			var dmg: int = 16 + (ui % 4) * 3
			var poise_dmg: int = 12 + (ui % 3) * 3
			var origin_p: Vector3 = pos + Vector3(0.0, 0.72, 0.0)
			var target_p: Vector3 = _raid_boss_pos + Vector3(0.0, 2.2, 0.0)
			npc_raid_ally_attack.emit(
				String(u["ally_name"]),
				String(u["species_name"]),
				origin_p,
				target_p,
				ch,
				dmg,
				poise_dmg
			)
			npc_ability_vfx_requested.emit(origin_p, target_p, ch, lbl)
			u["attack_cd"] = 2.0 + float(ui % 4) * 0.35
			u["telegraph_sent"] = false


func end_raid_ally_rally() -> void:
	var was_active: bool = _raid_rally_active or _group_photo_active
	_raid_rally_active = false
	_group_photo_active = false
	_cleanup_extra_raid_allies(true)

	for tr in trainers:
		if int(tr.get("state", -1)) in [TrainerState.RAID_ALLY, TrainerState.GROUP_PHOTO]:
			tr["state"] = TrainerState.PATROL
			tr["vel"] = Vector3.ZERO
			tr["comp_vel"] = Vector3.ZERO
			tr["spar_cooldown"] = 14.0
			if tr.has("pre_raid_pos"):
				var prev_p: Vector3 = tr["pre_raid_pos"] as Vector3
				var cur_p: Vector3 = tr["pos"] as Vector3
				# Restore distant-district trainers (West Village / SoHo) cleanly to their home route
				if Vector2(prev_p.x - cur_p.x, prev_p.z - cur_p.z).length() > 45.0:
					tr["pos"] = prev_p
					tr["comp_pos"] = tr.get("pre_raid_comp_pos", prev_p + Vector3(-1.4, 0.0, 1.0)) as Vector3
					var tn: Node3D = tr.get("trainer_node", null)
					if tn != null and is_instance_valid(tn):
						tn.position = tr["pos"] as Vector3
					var cn: Node3D = tr.get("companion_container", null)
					if cn != null and is_instance_valid(cn):
						cn.position = tr["comp_pos"] as Vector3
			_refresh_idle_nametag(tr)

	if was_active:
		raid_ally_rally_ended.emit()


## Frames all NPC Raid Allies + Scanmon in a clean celebratory victory arc for Post-Raid Group Photo Mode!
func pose_allies_for_group_photo(center_pos: Vector3, facing_pos: Vector3) -> Array[Node3D]:
	var flat_center := Vector3(center_pos.x, 0.0, center_pos.z)
	var face_dir := Vector3(facing_pos.x - flat_center.x, 0.0, facing_pos.z - flat_center.z)
	if face_dir.length_squared() < 0.001:
		face_dir = Vector3(0.0, 0.0, 1.0)
	else:
		face_dir = face_dir.normalized()
	var back_dir := -face_dir
	var right_dir := Vector3(face_dir.z, 0.0, -face_dir.x)
	var face_yaw: float = atan2(face_dir.x, face_dir.z)

	_group_photo_active = true
	var posed_nodes: Array[Node3D] = []

	var all_human_recs: Array[Dictionary] = []
	for tr in trainers:
		all_human_recs.append(tr)
	for vtr in _raid_visiting_trainers:
		all_human_recs.append(vtr)

	var nh: int = maxi(all_human_recs.size(), 1)
	for hi in range(all_human_recs.size()):
		var hrec: Dictionary = all_human_recs[hi]
		var t_norm: float = 0.0 if nh <= 1 else (float(hi) / float(nh - 1)) * 2.0 - 1.0
		var arc_ang: float = t_norm * 1.02
		var row_r: float = 4.1 + float(hi % 2) * 0.65
		var p_vec: Vector3 = flat_center + (back_dir * cos(arc_ang) + right_dir * sin(arc_ang)) * row_r
		p_vec.y = 0.0
		hrec["state"] = TrainerState.GROUP_PHOTO
		hrec["pos"] = p_vec
		hrec["vel"] = Vector3.ZERO
		hrec["yaw"] = face_yaw
		var tn: Node3D = hrec.get("trainer_node", null)
		if tn != null and is_instance_valid(tn):
			tn.position = p_vec
			tn.rotation.y = face_yaw
			posed_nodes.append(tn)
		_show_emote(hrec, "!", DS.INK, 2.4)
		_animate_trainer_human(hrec, 0.016)

	# Pose Scanmon in an energetic front arc right alongside their trainers!
	var creature_entries: Array[Dictionary] = []
	if not _raid_ally_units.is_empty():
		creature_entries = _raid_ally_units
	else:
		for tr in trainers:
			creature_entries.append({
				"node": tr.get("companion_container", null),
				"driver": tr.get("companion_driver", null),
				"local_trainer_idx": _find_trainer_index(String(tr["id"])),
			})

	var nc: int = maxi(creature_entries.size(), 1)
	for ci in range(creature_entries.size()):
		var ce: Dictionary = creature_entries[ci]
		var t_norm_c: float = 0.0 if nc <= 1 else (float(ci) / float(nc - 1)) * 2.0 - 1.0
		var arc_c: float = t_norm_c * 1.12
		var row_rc: float = 2.45 + float(ci % 2) * 0.55
		var cp_vec: Vector3 = flat_center + (back_dir * cos(arc_c) + right_dir * sin(arc_c)) * row_rc
		cp_vec.y = 0.0
		ce["pos"] = cp_vec
		ce["vel"] = Vector3.ZERO
		ce["yaw"] = face_yaw
		var cn: Node3D = ce.get("node", null)
		if cn != null and is_instance_valid(cn):
			cn.position = cp_vec
			cn.rotation.y = face_yaw
			posed_nodes.append(cn)
		var drv: RigDriver = ce.get("driver", null)
		if drv != null and is_instance_valid(drv):
			drv.set_locomotion_speed(0.0)
			drv.trigger_pet_reaction()
			drv.trigger_status_glow(DS.SEM_BREAK, 0.85)
		var loc_i: int = int(ce.get("local_trainer_idx", -1))
		if loc_i >= 0 and loc_i < trainers.size():
			trainers[loc_i]["comp_pos"] = cp_vec
			trainers[loc_i]["comp_yaw"] = face_yaw

	return posed_nodes


func clear_group_photo_pose() -> void:
	if not _group_photo_active:
		return
	_group_photo_active = false
	for tr in trainers:
		if int(tr.get("state", -1)) == TrainerState.GROUP_PHOTO:
			tr["state"] = TrainerState.RAID_ALLY if _raid_rally_active else TrainerState.PATROL
			if not _raid_rally_active:
				_refresh_idle_nametag(tr)
	for vtr in _raid_visiting_trainers:
		if int(vtr.get("state", -1)) == TrainerState.GROUP_PHOTO:
			vtr["state"] = TrainerState.RAID_ALLY


func _ensure_raid_allies_root() -> void:
	if _raid_extra_allies_root != null and is_instance_valid(_raid_extra_allies_root):
		return
	_raid_extra_allies_root = Node3D.new()
	_raid_extra_allies_root.name = "RaidAllyExtrasRoot"
	add_child(_raid_extra_allies_root)


func _cleanup_extra_raid_allies(immediate: bool = true) -> void:
	_raid_ally_units.clear()
	_raid_visiting_trainers.clear()
	if _raid_extra_allies_root != null and is_instance_valid(_raid_extra_allies_root):
		var children: Array[Node] = _raid_extra_allies_root.get_children()
		for ch in children:
			if is_instance_valid(ch):
				_raid_extra_allies_root.remove_child(ch)
				if immediate:
					ch.free()
				else:
					ch.queue_free()


func _compute_raid_ring_point(
	center: Vector3,
	angle: float,
	target_rad: float,
	min_rad: float,
	max_rad: float
) -> Vector3:
	# Sweep angular offsets around `angle` so the watch spot is strictly obstacle-free
	# AND inside [min_rad, max_rad] from the Kaiju (never clipping the Fountain or buildings!).
	var c2 := Vector2(center.x, center.z)
	for step_i in range(18):
		var delta_a: float = 0.0 if step_i == 0 else (float((step_i + 1) / 2) * 0.22 * (1.0 if (step_i % 2 == 1) else -1.0))
		var cand_a: float = angle + delta_a
		var cand := Vector3(center.x + cos(cand_a) * target_rad, 0.0, center.z + sin(cand_a) * target_rad)
		if _is_point_clear_of_world(cand, 0.65):
			return cand
		var cleared := _resolve_clear_position(cand, c2, 0.60)
		var d: float = Vector2(cleared.x - center.x, cleared.z - center.z).length()
		if d >= min_rad and d <= max_rad and _is_point_clear_of_world(cleared, 0.50):
			return cleared
	var fallback := Vector3(center.x + cos(angle) * target_rad, 0.0, center.z + sin(angle) * target_rad)
	return _resolve_clear_position(fallback, c2, 0.52)


func _is_point_clear_of_world(pos: Vector3, body_rad: float = 0.55) -> bool:
	var p2 := Vector2(pos.x, pos.z)
	for obs in _obstacles:
		var c: Vector2 = obs["center_xz"]
		var min_r: float = float(obs["radius_m"]) + body_rad
		if p2.distance_to(c) < min_r:
			return false
	for ring in _building_footprints:
		if Geometry2D.is_point_in_polygon(p2, ring):
			return false
	return true


func _resolve_full_species_catalog() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	var add_arr := func(arr: Array) -> void:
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

	add_arr.call(_cached_catalog)
	if FileAccess.file_exists(WAVE5_FIXTURE_PATH):
		var txt := FileAccess.get_file_as_string(WAVE5_FIXTURE_PATH)
		var parsed: Variant = JSON.parse_string(txt)
		if typeof(parsed) == TYPE_DICTIONARY and (parsed as Dictionary).has("blueprints"):
			var arr_v: Variant = (parsed as Dictionary)["blueprints"]
			if typeof(arr_v) == TYPE_ARRAY:
				add_arr.call(arr_v as Array)
	add_arr.call(UIKit.load_discovered_species())
	add_arr.call(Assembler.load_golden_blueprints())
	_cached_catalog = out.duplicate()
	return out


func _spawn_extra_raid_ally_creature(
	trainer_id: String,
	ally_name: String,
	beacon_col: Color,
	orbit_angle: float,
	unit_idx: int,
	catalog: Array,
	rim_tint: Color,
	use_secondary: bool
) -> Dictionary:
	var persona: Dictionary = PersonaCatalog.get_trainer_persona(trainer_id)
	var sp_id: String = String(persona.get("secondary_species_id" if use_secondary else "partner_species_id", "species_kilnmug"))
	var sp_name: String = String(persona.get("secondary_species_name" if use_secondary else "partner_name", "Kilnmug"))
	var bp: Dictionary = _find_blueprint(catalog, sp_id, sp_name)
	if bp.is_empty() and not catalog.is_empty():
		bp = catalog[unit_idx % catalog.size()] as Dictionary
	if bp.is_empty():
		return {}

	var resolved_name: String = String(bp.get("display_name", sp_name))
	var drv: RigDriver = Assembler.assemble_creature(bp, rim_tint)
	if drv == null:
		return {}

	var anchor := TrainerCompanionAnchor.new()
	anchor.name = "RaidAlly_%s_%s_%02d" % [ally_name, resolved_name, unit_idx]
	anchor.trainer_id = trainer_id
	anchor.species_name = resolved_name
	drv.name = "Pipeline3B_%s" % resolved_name
	anchor.add_child(drv)

	var orbit_rad: float = clampf(7.35 + float(unit_idx % 4) * 0.72, RAID_ORBIT_MIN_M + 0.15, RAID_ORBIT_MAX_M - 0.15)
	var start_pos: Vector3 = _compute_raid_ring_point(_raid_boss_pos, orbit_angle, orbit_rad + 4.0, RAID_ORBIT_MIN_M, RAID_PERIMETER_MAX_M)
	var to_boss := _raid_boss_pos - start_pos
	to_boss.y = 0.0
	var init_yaw: float = atan2(to_boss.x, to_boss.z) if to_boss.length_squared() > 0.01 else 0.0
	anchor.position = start_pos
	anchor.rotation.y = init_yaw
	_raid_extra_allies_root.add_child(anchor)

	var fallback_abls: Array = persona.get("fallback_abilities", [{"channel": "Kinetic", "label": "Squad Strike"}])
	var abls := _extract_blueprint_abilities(bp, fallback_abls)
	return {
		"is_extra": true,
		"local_trainer_idx": -1,
		"trainer_id": trainer_id,
		"ally_name": ally_name,
		"species_name": resolved_name,
		"node": anchor,
		"driver": drv,
		"abilities": abls,
		"ability_cursor": 0,
		"orbit_radius": orbit_rad,
		"orbit_angle": orbit_angle,
		"orbit_speed": 0.68 if (unit_idx % 2 == 0) else -0.64,
		"attack_cd": 0.65 + float(unit_idx) * 0.28,
		"telegraph_sent": false,
		"pos": start_pos,
		"vel": Vector3.ZERO,
		"yaw": init_yaw,
		"beacon_color": beacon_col,
	}


func _step_single_raid_trainer(tr: Dictionary, dt: float) -> void:
	var pos: Vector3 = tr["pos"] as Vector3
	var watch_pos: Vector3 = tr.get("raid_watch_pos", pos) as Vector3
	var to_watch: Vector3 = watch_pos - pos
	to_watch.y = 0.0
	var dist_w: float = to_watch.length()

	var desired_vel := Vector3.ZERO
	if dist_w > 0.65:
		desired_vel = (to_watch / dist_w) * minf(6.0, maxf(2.8, dist_w * 2.4))
		# Steer smoothly around Fountain/landmarks AND around the Kaiju's inner 10.5m danger zone!
		desired_vel += _compute_avoidance_steering(pos, desired_vel, -1)
		var from_b := pos - _raid_boss_pos
		from_b.y = 0.0
		var d_b: float = from_b.length()
		if d_b < RAID_PERIMETER_MIN_M - 0.4 and d_b > 0.05:
			var n_b := from_b / d_b
			var t_b := Vector3(-n_b.z, 0.0, n_b.x)
			if desired_vel.dot(t_b) < 0.0:
				t_b = -t_b
			desired_vel += n_b * ((RAID_PERIMETER_MIN_M - d_b) * 3.5) + t_b * 3.2
		desired_vel.y = 0.0
		if desired_vel.length() > 6.2:
			desired_vel = desired_vel.normalized() * 6.2

	var vel: Vector3 = (tr["vel"] as Vector3).lerp(desired_vel, clampf(dt * 8.5, 0.0, 1.0))
	pos += vel * dt
	pos = _resolve_clear_position(pos, Vector2(_raid_boss_pos.x, _raid_boss_pos.z))
	pos.y = 0.0
	tr["pos"] = pos
	tr["vel"] = vel

	var spd: float = Vector2(vel.x, vel.z).length()
	if spd > 0.55:
		tr["yaw"] = lerp_angle(float(tr["yaw"]), atan2(vel.x, vel.z), clampf(dt * 9.0, 0.0, 1.0))
	else:
		var to_boss: Vector3 = _raid_boss_pos - pos
		to_boss.y = 0.0
		if to_boss.length_squared() > 0.01:
			var sway: float = sin(_sim_time * 3.1 + float(tr.get("duel_cheer_phase", 0.0))) * 0.06
			tr["yaw"] = lerp_angle(float(tr["yaw"]), atan2(to_boss.x, to_boss.z) + sway, clampf(dt * 8.5, 0.0, 1.0))

	tr["raid_cheer_timer"] = float(tr.get("raid_cheer_timer", 2.0)) - dt
	if float(tr["raid_cheer_timer"]) <= 0.0:
		tr["raid_cheer_timer"] = 2.8
		var glyphs: PackedStringArray = ["!", "+", "~"]
		_show_emote(tr, glyphs[int(floor(_sim_time * 1.3)) % glyphs.size()], tr["beacon_color"] as Color, 1.05)

	var tr_node: Node3D = tr.get("trainer_node", null)
	if tr_node != null and is_instance_valid(tr_node):
		tr_node.position = pos
		tr_node.rotation.y = float(tr["yaw"])
		_animate_trainer_human(tr, dt)
	_step_floating_emote(tr, dt)


func _step_group_photo_idle(dt: float) -> void:
	for tr in trainers:
		_animate_trainer_human(tr, dt)
		_step_floating_emote(tr, dt)
		var drv: RigDriver = tr.get("companion_driver", null)
		if drv != null and is_instance_valid(drv) and not drv.is_inside_tree():
			drv.step_procedural(dt)
	for vtr in _raid_visiting_trainers:
		_animate_trainer_human(vtr, dt)
		_step_floating_emote(vtr, dt)
	for u in _raid_ally_units:
		var drv_u: RigDriver = u.get("driver", null)
		if drv_u != null and is_instance_valid(drv_u) and not drv_u.is_inside_tree():
			drv_u.step_procedural(dt)


func set_trainer_dialogue_focus(trainer_id: String, active: bool, look_at_pos: Vector3 = Vector3.ZERO) -> Vector3:
	## Pauses a trainer in place and smoothly faces them toward the player during 3D dialogue focus!
	var idx: int = _find_trainer_index(trainer_id)
	if idx < 0:
		return Vector3.ZERO
	var tr: Dictionary = trainers[idx]
	tr["dialogue_focus"] = active
	if active:
		tr["vel"] = Vector3.ZERO
		var p: Vector3 = tr["pos"] as Vector3
		var to_p := Vector3(look_at_pos.x - p.x, 0.0, look_at_pos.z - p.z)
		if to_p.length_squared() > 0.04:
			tr["yaw"] = atan2(to_p.x, to_p.z)
		var tr_node: Node3D = tr.get("trainer_node", null)
		if tr_node != null and is_instance_valid(tr_node):
			tr_node.rotation.y = float(tr["yaw"])
	return tr["pos"] as Vector3


func set_trainer_duel_mode(trainer_id: String, active: bool) -> bool:
	var idx: int = _find_trainer_index(trainer_id)
	if idx < 0:
		return false
	var tr: Dictionary = trainers[idx]
	var comp_cont: Node3D = tr.get("companion_container", null)
	var comp_drv: RigDriver = tr.get("companion_driver", null)

	if active:
		# Release any active autonomous spar partner cleanly before starting live duel
		var old_partner: int = int(tr["spar_partner_idx"])
		if old_partner >= 0 and old_partner < trainers.size():
			_release_from_spar(trainers[old_partner], 10.0)
		tr["spar_partner_idx"] = -1
		tr["spar_is_leader"] = false
		tr["duel_active"] = true
		tr["state"] = TrainerState.DUEL_SIDELINE
		tr["state_timer"] = 0.0
		tr["duel_cheer_timer"] = 1.4
		tr["spar_cooldown"] = 20.0
		tr["duel_sideline_pos"] = tr["pos"] as Vector3
		var is_rematch: bool = bool(tr.get("defeated", false))
		_set_nametag_status(tr, "REMATCH" if is_rematch else "DUELING")
		_show_emote(tr, "!", tr["beacon_color"] as Color, 1.2)
		if comp_drv != null and is_instance_valid(comp_drv):
			comp_drv.trigger_squash_impulse(0.76)
			comp_drv.trigger_status_glow(tr["beacon_color"] as Color, 0.85)
		return true

	# Exiting duel mode: sync companion world coords back so it trots home seamlessly
	tr["duel_active"] = false
	if comp_cont != null and is_instance_valid(comp_cont):
		tr["comp_pos"] = Vector3(comp_cont.position.x, 0.0, comp_cont.position.z)
		tr["comp_yaw"] = comp_cont.rotation.y
		if comp_cont is TrainerCompanionAnchor:
			var anc := comp_cont as TrainerCompanionAnchor
			anc.is_staggered = false
			anc.is_telegraphing = false
			anc.in_perfect_dodge_window = false
			anc.status_flags_cb = Callable()
	if comp_drv != null and is_instance_valid(comp_drv):
		comp_drv.position.y = 0.0
		comp_drv.rotation.x = 0.0
		comp_drv.rotation.z = 0.0
		comp_drv.set_locomotion_speed(0.0)

	tr["comp_vel"] = Vector3.ZERO
	tr["state"] = TrainerState.PATROL
	tr["state_timer"] = 0.0
	tr["spar_cooldown"] = 16.0
	_refresh_idle_nametag(tr)
	return true


func mark_trainer_defeated(trainer_id: String) -> bool:
	var idx: int = _find_trainer_index(trainer_id)
	if idx < 0:
		return false
	var tr: Dictionary = trainers[idx]
	tr["defeated"] = true
	var t_name: String = String(tr["name"])
	var s_name: String = String(tr["species_name"])

	var main_lbl: Label3D = tr.get("nametag_main", null)
	if main_lbl != null and is_instance_valid(main_lbl):
		main_lbl.text = "%s · %s" % [t_name.to_upper(), s_name.to_upper()]
	if not bool(tr.get("duel_active", false)):
		_set_nametag_status(tr, "DEFEATED")
	_show_emote(tr, "!", DS.INK, 1.65)
	var comp_drv: RigDriver = tr.get("companion_driver", null)
	if comp_drv != null and is_instance_valid(comp_drv):
		comp_drv.trigger_pet_reaction()
	return true


func trigger_trainer_cheer(trainer_id: String, glyph: String = "!", duration_s: float = 1.15) -> void:
	var idx: int = _find_trainer_index(trainer_id)
	if idx < 0:
		return
	var tr: Dictionary = trainers[idx]
	_show_emote(tr, glyph, tr["beacon_color"] as Color, duration_s)
	tr["duel_cheer_timer"] = 2.6


func get_trainer_map_beacons() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for tr in trainers:
		var t_name: String = String(tr["name"])
		var s_name: String = String(tr["species_name"])
		var defeated: bool = bool(tr.get("defeated", false))
		out.append({
			"id": String(tr["id"]),
			"label": "%s · %s" % [t_name.to_upper(), s_name.to_upper()],
			"trainer_name": t_name,
			"species_name": s_name,
			"pos": tr["pos"] as Vector3,
			"color": tr["beacon_color"] as Color,
			"state": _state_to_string(int(tr["state"])),
			"defeated": defeated,
			"kind": "trainer",
		})
	return out


func get_nearest_interactable_trainer(player_pos: Vector3, max_dist_m: float = 8.5) -> Dictionary:
	var best_idx: int = -1
	var best_dist: float = max_dist_m + 0.001

	for i in range(trainers.size()):
		var tr: Dictionary = trainers[i]
		if bool(tr.get("duel_active", false)):
			continue
		var p: Vector3 = tr["pos"] as Vector3
		var d: float = Vector2(p.x - player_pos.x, p.z - player_pos.z).length()
		if d <= max_dist_m and d < best_dist:
			best_dist = d
			best_idx = i

	if best_idx < 0:
		return {}

	var hit: Dictionary = trainers[best_idx]
	var t_name: String = String(hit["name"])
	var s_name: String = String(hit["species_name"])
	var defeated: bool = bool(hit.get("defeated", false))
	var verb: String = "REMATCH" if defeated else "DUEL"
	var prompt: String = "%s %s & %s" % [verb, t_name.to_upper(), s_name.to_upper()]
	_cue_trainer_id = String(hit["id"])
	_cue_frame = Engine.get_process_frames()
	return {
		"trainer_id": String(hit["id"]),
		"action_key": "F",
		"action_verb": verb,
		"trainer_name": t_name,
		"species_id": String(hit["species_id"]),
		"species_name": s_name,
		"distance_m": snappedf(best_dist, 0.01),
		"prompt_text": prompt,
		"defeated": defeated,
		"duel_active": bool(hit.get("duel_active", false)),
		"state": _state_to_string(int(hit["state"])),
		"pos": hit["pos"] as Vector3,
		"height_m": float(hit.get("height_m", DEFAULT_TRAINER_HEIGHT_M)),
	}


func start_spar_with_nearest(player_pos: Vector3, max_dist_m: float = 8.5) -> Dictionary:
	var nearest := get_nearest_interactable_trainer(player_pos, max_dist_m)
	if nearest.is_empty():
		return {"accepted": false}
	return trigger_friendly_spar(String(nearest["trainer_id"]), player_pos)


func trigger_friendly_spar(trainer_id: String, player_pos: Vector3) -> Dictionary:
	var idx: int = _find_trainer_index(trainer_id)
	if idx < 0 and trainer_id.is_empty():
		var nearest := get_nearest_interactable_trainer(player_pos, 12.0)
		if not nearest.is_empty():
			idx = _find_trainer_index(String(nearest["trainer_id"]))
	if idx < 0:
		return {"accepted": false}

	var tr: Dictionary = trainers[idx]
	# Release any active autonomous spar partner cleanly before accepting player challenge
	var old_partner: int = int(tr["spar_partner_idx"])
	if old_partner >= 0 and old_partner < trainers.size():
		_release_from_spar(trainers[old_partner], 10.0)
	tr["spar_partner_idx"] = -1
	tr["spar_is_leader"] = false

	tr["state"] = TrainerState.PLAYER_CHALLENGE
	tr["state_timer"] = 7.6
	tr["spar_turn_timer"] = 0.55
	tr["spar_turn_idx"] = 0
	tr["spar_telegraph_sent"] = false
	tr["challenge_target_pos"] = Vector3(player_pos.x, 0.0, player_pos.z)
	tr["spar_cooldown"] = 16.0

	var t_name: String = String(tr["name"])
	var s_name: String = String(tr["species_name"])
	var comp: RigDriver = tr["companion_driver"]
	if comp != null and is_instance_valid(comp):
		comp.trigger_attack_pose(0.45)
		comp.trigger_status_glow(tr["beacon_color"] as Color, 0.72)

	_show_emote(tr, "!", tr["beacon_color"] as Color, 1.2)
	_set_nametag_status(tr, "FRIENDLY SPAR")

	# Immediate opening flourish VFX so player gets crisp instant feedback on `[F]` press!
	var open_ab: Dictionary = _next_ability(tr)
	var comp_pos: Vector3 = tr["comp_pos"] as Vector3
	var open_ch: String = String(open_ab["channel"])
	var open_lbl: String = String(open_ab["label"])
	npc_spar_started.emit(t_name, s_name)
	npc_toast_requested.emit("%s & %s ACCEPT YOUR FRIENDLY SPAR!" % [t_name.to_upper(), s_name.to_upper()])
	npc_ability_vfx_requested.emit(
		comp_pos + Vector3(0.0, 0.68, 0.0),
		Vector3(player_pos.x, 0.68, player_pos.z),
		open_ch,
		open_lbl
	)

	return {
		"accepted": true,
		"trainer_id": String(tr["id"]),
		"trainer_name": t_name,
		"species_name": s_name,
		"channel": open_ch,
		"ability_label": open_lbl,
		"companion_pos": comp_pos,
	}


# -----------------------------------------------------------------------------
# Per-Frame Living AI Simulation Step
# -----------------------------------------------------------------------------

func step_trainers(delta: float, player_pos: Vector3) -> void:
	if (trainers.is_empty() and not _raid_rally_active and not _group_photo_active) or delta <= 0.0:
		return
	var dt: float = minf(delta, 0.05)

	# During active Kaiju Community Raid Rally or Post-Raid Group Photo Mode, delegate cleanly!
	if _raid_rally_active or _group_photo_active:
		if _raid_rally_active:
			step_raid_allies(dt, _raid_boss_pos)
		else:
			_sim_time += dt
			_step_group_photo_idle(dt)
		for tr in trainers:
			_update_nametag_visibility(tr, player_pos)
		for vtr in _raid_visiting_trainers:
			_update_nametag_visibility(vtr, player_pos)
		return

	_sim_time += dt

	# 1. Check autonomous district visit cycling (e.g. Marcus visiting Wash Sq South, Clara visiting Astor Place)
	_update_dynamic_district_visits(dt, player_pos)

	# 2. Peaceful city default: skip autonomous street brawls unless explicitly enabled!
	if allow_autonomous_street_spars:
		_check_autonomous_spar_pairs(player_pos)

	# 3. Step each Trainer + Companion state machine, steering, animations, emotes & nametags
	var n: int = trainers.size()
	for i in range(n):
		var tr: Dictionary = trainers[i]
		tr["spar_cooldown"] = maxf(0.0, float(tr["spar_cooldown"]) - dt)
		if bool(tr.get("dialogue_focus", false)):
			tr["vel"] = Vector3.ZERO
			var df_node: Node3D = tr["trainer_node"]
			if df_node != null and is_instance_valid(df_node):
				var p_df: Vector3 = tr["pos"] as Vector3
				var py_df: float = get_city_ground_elevation_y(String(tr.get("city_id", "nyc_manhattan_lower")), p_df)
				df_node.position = Vector3(p_df.x, py_df, p_df.z)
				df_node.rotation.y = float(tr["yaw"])
				_animate_trainer_human(tr, dt)
			continue
		var st: int = int(tr["state"])

		match st:
			TrainerState.PATROL:
				_step_patrol_state(tr, i, dt)
			TrainerState.SOCIAL_PET:
				_step_social_pet_state(tr, dt)
			TrainerState.CRAFT_ROUTINE:
				_step_craft_routine_state(tr, i, dt, player_pos)
			TrainerState.AUTONOMOUS_SPAR:
				_step_autonomous_spar_state(tr, i, dt)
			TrainerState.PLAYER_CHALLENGE:
				_step_player_challenge_state(tr, dt, player_pos)
			TrainerState.DUEL_SIDELINE:
				_step_duel_sideline_state(tr, dt, player_pos)

		# Sync Trainer 3D transform & skeletal animations (feet strictly planted on exact city plaza deck!)
		var tr_city_id: String = String(tr.get("city_id", "nyc_manhattan_lower"))
		var tr_node: Node3D = tr["trainer_node"]
		if tr_node != null and is_instance_valid(tr_node):
			var p: Vector3 = tr["pos"] as Vector3
			var py: float = get_city_ground_elevation_y(tr_city_id, p)
			tr_node.position = Vector3(p.x, py, p.z)
			tr_node.rotation.y = float(tr["yaw"])
			_animate_trainer_human(tr, dt)

		# Sync Companion Scanmon 3D transform & procedural rig
		# During DUEL_SIDELINE, TrainerDuelController owns the companion's combat transform!
		var comp_cont: Node3D = tr["companion_container"]
		var comp_drv: RigDriver = tr["companion_driver"]
		if bool(tr.get("duel_active", false)):
			if comp_cont != null and is_instance_valid(comp_cont):
				tr["comp_pos"] = Vector3(comp_cont.position.x, 0.0, comp_cont.position.z)
				tr["comp_yaw"] = comp_cont.rotation.y
			if comp_drv != null and is_instance_valid(comp_drv) and not comp_drv.is_inside_tree():
				comp_drv.step_procedural(dt)
				if comp_drv.anim_player != null:
					comp_drv.anim_player.advance(dt)
		else:
			if comp_cont != null and is_instance_valid(comp_cont):
				var cp: Vector3 = tr["comp_pos"] as Vector3
				var cpy: float = get_city_ground_elevation_y(tr_city_id, cp)
				comp_cont.position = Vector3(cp.x, cpy, cp.z)
				comp_cont.rotation.y = float(tr["comp_yaw"])
			if comp_drv != null and is_instance_valid(comp_drv):
				var cvel: Vector3 = tr["comp_vel"] as Vector3
				var cspd: float = Vector2(cvel.x, cvel.z).length()
				comp_drv.set_locomotion_speed(cspd)
				if not comp_drv.is_inside_tree():
					comp_drv.step_procedural(dt)
					if comp_drv.anim_player != null:
						comp_drv.anim_player.advance(dt)

		_step_floating_emote(tr, dt)
		_update_nametag_visibility(tr, player_pos)


func _update_dynamic_district_visits(dt: float, player_pos: Vector3) -> void:
	for tr in trainers:
		var sec_d: String = String(tr["secondary_district"])
		if sec_d.is_empty():
			continue
		if int(tr["state"]) != TrainerState.PATROL:
			continue

		var tr_pos: Vector3 = tr["pos"] as Vector3
		var dist_player: float = Vector2(tr_pos.x - player_pos.x, tr_pos.z - player_pos.z).length()
		var home_d: String = String(tr["home_district"])

		# Marcus: Home West Village, visits Wash Sq South Plaza when player lingers in Wash Sq away from West Village
		if home_d == "west_village" and sec_d == "washington_sq":
			var player_in_wv: bool = player_pos.x < -118.0
			var player_in_wsp: bool = absf(player_pos.x) < 118.0 and absf(player_pos.z) < 118.0
			if player_in_wv and bool(tr["on_secondary_route"]) and dist_player > 42.0:
				_switch_trainer_route(tr, false)
			elif player_in_wsp and not bool(tr["on_secondary_route"]):
				tr["away_visit_timer"] = float(tr["away_visit_timer"]) + dt
				if float(tr["away_visit_timer"]) >= DISTRICT_VISIT_DELAY_S and dist_player > 65.0:
					_switch_trainer_route(tr, true)
					tr["visit_return_timer"] = DISTRICT_VISIT_DURATION_S
			elif bool(tr["on_secondary_route"]):
				tr["visit_return_timer"] = float(tr["visit_return_timer"]) - dt
				if float(tr["visit_return_timer"]) <= 0.0 and dist_player > 48.0:
					_switch_trainer_route(tr, false)
					tr["away_visit_timer"] = 0.0

		# Clara: Home Northern SoHo, visits Astor Place when player explores Astor Place
		elif home_d == "northern_soho" and sec_d == "astor_place":
			var player_in_astor: bool = player_pos.x > 118.0
			var player_in_soho: bool = player_pos.z > 125.0 and absf(player_pos.x) < 125.0
			if player_in_astor and not bool(tr["on_secondary_route"]) and dist_player > 65.0:
				_switch_trainer_route(tr, true)
			elif player_in_soho and bool(tr["on_secondary_route"]) and dist_player > 65.0:
				_switch_trainer_route(tr, false)


func _switch_trainer_route(tr: Dictionary, use_secondary: bool) -> void:
	var target_wps: Array[Vector3] = tr["secondary_waypoints"] if use_secondary else tr["primary_waypoints"]
	if target_wps.is_empty():
		return
	tr["on_secondary_route"] = use_secondary
	tr["wp_index"] = 1 % target_wps.size()
	var anchor := Vector2(target_wps[0].x, target_wps[0].z)
	var new_pos := _resolve_clear_position(target_wps[0], anchor)
	tr["pos"] = new_pos
	tr["vel"] = Vector3.ZERO
	tr["comp_pos"] = _resolve_clear_position(new_pos + Vector3(-1.4, 0.0, 1.1), anchor)
	tr["comp_vel"] = Vector3.ZERO


func _check_autonomous_spar_pairs(player_pos: Vector3) -> void:
	var n: int = trainers.size()
	for i in range(n):
		var a: Dictionary = trainers[i]
		if int(a["state"]) != TrainerState.PATROL or float(a["spar_cooldown"]) > 0.0:
			continue
		for j in range(i + 1, n):
			var b: Dictionary = trainers[j]
			if int(b["state"]) != TrainerState.PATROL or float(b["spar_cooldown"]) > 0.0:
				continue
			var pa: Vector3 = a["pos"] as Vector3
			var pb: Vector3 = b["pos"] as Vector3
			var d: float = Vector2(pa.x - pb.x, pa.z - pb.z).length()
			if d <= AUTONOMOUS_SPAR_RANGE_M and d >= 2.2:
				_begin_autonomous_spar(i, j, player_pos)
				break


func _begin_autonomous_spar(idx_a: int, idx_b: int, player_pos: Vector3) -> void:
	var a: Dictionary = trainers[idx_a]
	var b: Dictionary = trainers[idx_b]
	var mid: Vector3 = ((a["pos"] as Vector3) + (b["pos"] as Vector3)) * 0.5
	mid.y = 0.0

	a["state"] = TrainerState.AUTONOMOUS_SPAR
	b["state"] = TrainerState.AUTONOMOUS_SPAR
	a["spar_partner_idx"] = idx_b
	b["spar_partner_idx"] = idx_a
	a["spar_is_leader"] = true
	b["spar_is_leader"] = false
	a["state_timer"] = 7.4
	b["state_timer"] = 7.4
	a["spar_turn_timer"] = 0.9
	a["spar_turn_idx"] = 0
	a["spar_telegraph_sent"] = false
	a["spar_focus_pos"] = mid
	b["spar_focus_pos"] = mid

	_set_nametag_status(a, "SPARRING")
	_set_nametag_status(b, "SPARRING")
	_show_emote(a, "!", a["beacon_color"] as Color, 1.1)
	_show_emote(b, "!", b["beacon_color"] as Color, 1.1)

	var d_player: float = Vector2(mid.x - player_pos.x, mid.z - player_pos.z).length()
	if d_player <= SPAR_TOAST_HEARING_DIST_M:
		npc_toast_requested.emit(
			"PARK SPAR: %s (%s) vs %s (%s)!" % [
				String(a["name"]).to_upper(),
				String(a["species_name"]).to_upper(),
				String(b["name"]).to_upper(),
				String(b["species_name"]).to_upper(),
			]
		)


func _release_from_spar(tr: Dictionary, cooldown_s: float) -> void:
	tr["state"] = TrainerState.PATROL
	tr["spar_partner_idx"] = -1
	tr["spar_is_leader"] = false
	tr["spar_cooldown"] = cooldown_s
	tr["state_timer"] = 0.0
	_refresh_idle_nametag(tr)


func _refresh_idle_nametag(tr: Dictionary) -> void:
	var defeated: bool = bool(tr.get("defeated", false))
	var recruited: bool = bool(tr.get("recruited", false))
	if defeated:
		_set_nametag_status(tr, "DEFEATED")
	elif recruited:
		_set_nametag_status(tr, "RAID ALLY")
	else:
		_set_nametag_status(tr, "TRAINER")


func _step_patrol_state(tr: Dictionary, self_idx: int, dt: float) -> void:
	var wps: Array[Vector3] = tr["secondary_waypoints"] if bool(tr["on_secondary_route"]) else tr["primary_waypoints"]
	if wps.is_empty():
		return

	var pos: Vector3 = tr["pos"] as Vector3
	var wp_idx: int = int(tr["wp_index"]) % wps.size()
	var wp: Vector3 = wps[wp_idx]
	var anchor := Vector2(wps[0].x, wps[0].z)
	var to_wp: Vector3 = wp - pos
	to_wp.y = 0.0

	if to_wp.length() < 1.35:
		wp_idx = (wp_idx + 1) % wps.size()
		tr["wp_index"] = wp_idx
		wp = wps[wp_idx]
		to_wp = wp - pos
		to_wp.y = 0.0

	var base_spd: float = float(tr["walk_speed"])
	var desired_vel: Vector3 = (to_wp.normalized() * base_spd) if to_wp.length_squared() > 0.001 else Vector3.ZERO
	var steer: Vector3 = desired_vel + _compute_avoidance_steering(pos, desired_vel, self_idx)
	steer.y = 0.0
	var max_spd: float = base_spd * 1.18
	if steer.length() > max_spd:
		steer = steer.normalized() * max_spd

	var vel: Vector3 = (tr["vel"] as Vector3).lerp(steer, clampf(dt * 6.5, 0.0, 1.0))
	pos += vel * dt
	pos = _resolve_clear_position(pos, anchor)
	tr["pos"] = pos
	tr["vel"] = vel

	var spd: float = Vector2(vel.x, vel.z).length()
	if spd > 0.14:
		tr["yaw"] = lerp_angle(float(tr["yaw"]), atan2(vel.x, vel.z), clampf(dt * 7.5, 0.0, 1.0))

	# Companion trots/hops 1.8m behind & slightly beside trainer
	var yaw: float = float(tr["yaw"])
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var target_comp: Vector3 = pos - fwd * (COMPANION_FOLLOW_DIST_M * 0.86) + right * (COMPANION_FOLLOW_DIST_M * 0.51)
	_step_companion_toward(tr, target_comp, anchor, base_spd * 1.45, dt, Vector3.ZERO)

	# Playful companion micro-hops while strolling
	tr["comp_hop_timer"] = float(tr["comp_hop_timer"]) - dt
	if float(tr["comp_hop_timer"]) <= 0.0:
		tr["comp_hop_timer"] = 3.2 + fmod(_sim_time * 1.7 + float(self_idx), 2.8)
		var comp: RigDriver = tr["companion_driver"]
		if comp != null and is_instance_valid(comp):
			comp.trigger_squash_impulse(0.84)

	# Periodic role-specific CRAFT_ROUTINE or SOCIAL_PET stop (distinct living roles per NPC!)
	if not tr.has("world_behavior_role"):
		tr["world_behavior_role"] = _resolve_world_behavior_role(String(tr.get("id", "")), String(tr.get("role", "")))
	tr["craft_timer"] = float(tr.get("craft_timer", 6.0)) - dt
	if float(tr["craft_timer"]) <= 0.0:
		var wrole: String = String(tr["world_behavior_role"])
		tr["state"] = TrainerState.CRAFT_ROUTINE
		tr["state_timer"] = 8.5 if wrole in ["busker", "court_challenger"] else 5.8
		tr["craft_pulse_timer"] = 0.9
		match wrole:
			"photographer":
				_set_nametag_status(tr, "FRAMING SHOT")
			"busker":
				_set_nametag_status(tr, "LIVE BUSKING")
			"court_challenger":
				_set_nametag_status(tr, "BATTLE COURT")
			_:
				_set_nametag_status(tr, "CRAFT STUDY")
		return

	tr["social_timer"] = float(tr["social_timer"]) - dt
	if float(tr["social_timer"]) <= 0.0:
		tr["state"] = TrainerState.SOCIAL_PET
		tr["state_timer"] = 3.4
		tr["social_pet_triggered"] = false
		_set_nametag_status(tr, "BONDING")


func _step_craft_routine_state(tr: Dictionary, self_idx: int, dt: float, player_pos: Vector3) -> void:
	tr["state_timer"] = float(tr["state_timer"]) - dt
	var wrole: String = String(tr.get("world_behavior_role", "artisan"))
	var pos: Vector3 = tr["pos"] as Vector3
	var anchor := Vector2(pos.x, pos.z)

	if wrole == "court_challenger":
		# Walk cleanly to the edge of the city Battle Court and face the court center ready for duels!
		var stand_pt := _city_court_center + Vector3(0.0, 0.0, -_city_court_radius_m - 1.3)
		var to_court := stand_pt - pos
		to_court.y = 0.0
		if to_court.length() > 1.2:
			var vel_c: Vector3 = (tr["vel"] as Vector3).lerp(to_court.normalized() * 1.9, clampf(dt * 6.0, 0.0, 1.0))
			pos += vel_c * dt
			tr["pos"] = _resolve_clear_position(pos, Vector2(stand_pt.x, stand_pt.z))
			tr["vel"] = vel_c
			tr["yaw"] = lerp_angle(float(tr["yaw"]), atan2(vel_c.x, vel_c.z), clampf(dt * 7.0, 0.0, 1.0))
		else:
			tr["vel"] = (tr["vel"] as Vector3).lerp(Vector3.ZERO, clampf(dt * 8.0, 0.0, 1.0))
			var face_c: Vector3 = _city_court_center - pos
			if face_c.length_squared() > 0.04:
				tr["yaw"] = lerp_angle(float(tr["yaw"]), atan2(face_c.x, face_c.z), clampf(dt * 6.5, 0.0, 1.0))
	else:
		tr["vel"] = (tr["vel"] as Vector3).lerp(Vector3.ZERO, clampf(dt * 8.5, 0.0, 1.0))
		if wrole == "photographer":
			# Gently track passing player/creature with viewfinder!
			var to_p: Vector3 = player_pos - pos
			to_p.y = 0.0
			if to_p.length() < 16.0 and to_p.length() > 1.2:
				tr["yaw"] = lerp_angle(float(tr["yaw"]), atan2(to_p.x, to_p.z), clampf(dt * 5.0, 0.0, 1.0))
		elif wrole == "busker":
			# Subtle musical sway facing plaza
			tr["yaw"] = float(tr["yaw"]) + sin(_sim_time * 2.4 + float(self_idx)) * 0.14 * dt

	var yaw: float = float(tr["yaw"])
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var comp_goal: Vector3 = pos + right * 1.25 + fwd * 0.45
	_step_companion_toward(tr, comp_goal, anchor, 2.2, dt, pos + fwd * 3.0)

	tr["craft_pulse_timer"] = float(tr.get("craft_pulse_timer", 1.5)) - dt
	if float(tr["craft_pulse_timer"]) <= 0.0:
		var comp: RigDriver = tr["companion_driver"]
		match wrole:
			"photographer":
				tr["craft_pulse_timer"] = 2.6
				_show_emote(tr, "?", tr["beacon_color"] as Color, 1.0)
				if comp != null and is_instance_valid(comp):
					comp.trigger_squash_impulse(0.88)
			"busker":
				tr["craft_pulse_timer"] = 1.8
				_show_emote(tr, "~", tr["beacon_color"] as Color, 1.1)
				if comp != null and is_instance_valid(comp):
					comp.trigger_squash_impulse(1.18)
			"court_challenger":
				tr["craft_pulse_timer"] = 2.8
				_show_emote(tr, "!", tr["beacon_color"] as Color, 1.1)
				if comp != null and is_instance_valid(comp):
					comp.trigger_squash_impulse(0.84)
			_:
				tr["craft_pulse_timer"] = 2.8
				_show_emote(tr, "+", tr["beacon_color"] as Color, 1.0)

	if float(tr["state_timer"]) <= 0.0:
		tr["state"] = TrainerState.PATROL
		tr["craft_timer"] = 9.0 + fmod(_sim_time * 1.9 + float(self_idx) * 2.1, 6.0)
		_refresh_idle_nametag(tr)


func _step_social_pet_state(tr: Dictionary, dt: float) -> void:
	tr["state_timer"] = float(tr["state_timer"]) - dt
	var vel: Vector3 = (tr["vel"] as Vector3).lerp(Vector3.ZERO, clampf(dt * 8.0, 0.0, 1.0))
	tr["vel"] = vel

	var pos: Vector3 = tr["pos"] as Vector3
	var comp_pos: Vector3 = tr["comp_pos"] as Vector3
	var to_comp: Vector3 = comp_pos - pos
	to_comp.y = 0.0
	if to_comp.length_squared() > 0.01:
		tr["yaw"] = lerp_angle(float(tr["yaw"]), atan2(to_comp.x, to_comp.z), clampf(dt * 7.0, 0.0, 1.0))

	# Companion trots up close in front of trainer and celebrates!
	var yaw: float = float(tr["yaw"])
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var pet_spot := pos + fwd * 1.20
	_step_companion_toward(tr, pet_spot, Vector2(pos.x, pos.z), 2.4, dt, pos)

	if not bool(tr.get("social_pet_triggered", false)) and float(tr["state_timer"]) <= 2.65:
		tr["social_pet_triggered"] = true
		var comp: RigDriver = tr["companion_driver"]
		if comp != null and is_instance_valid(comp):
			comp.trigger_pet_reaction()
		_show_emote(tr, "~", tr["beacon_color"] as Color, 1.45)

	if float(tr["state_timer"]) <= 0.0:
		tr["state"] = TrainerState.PATROL
		tr["social_timer"] = 12.0 + fmod(_sim_time * 2.1, 6.0)
		_refresh_idle_nametag(tr)


func _step_autonomous_spar_state(tr: Dictionary, self_idx: int, dt: float) -> void:
	var partner_idx: int = int(tr["spar_partner_idx"])
	if partner_idx < 0 or partner_idx >= trainers.size():
		_release_from_spar(tr, 14.0)
		return
	var partner: Dictionary = trainers[partner_idx]
	if int(partner["state"]) != TrainerState.AUTONOMOUS_SPAR:
		_release_from_spar(tr, 14.0)
		return

	tr["state_timer"] = float(tr["state_timer"]) - dt
	tr["vel"] = (tr["vel"] as Vector3).lerp(Vector3.ZERO, clampf(dt * 8.0, 0.0, 1.0))

	var pos: Vector3 = tr["pos"] as Vector3
	var partner_pos: Vector3 = partner["pos"] as Vector3
	var mid: Vector3 = (pos + partner_pos) * 0.5
	mid.y = 0.0
	var to_mid: Vector3 = mid - pos
	to_mid.y = 0.0
	var dir_to_mid: Vector3 = to_mid.normalized() if to_mid.length_squared() > 0.001 else Vector3(1.0, 0.0, 0.0)
	tr["yaw"] = lerp_angle(float(tr["yaw"]), atan2(dir_to_mid.x, dir_to_mid.z), clampf(dt * 7.5, 0.0, 1.0))

	# Companion steps forward into the spar lane ~1.7m from midpoint facing rival companion
	var side_sway := Vector3(-dir_to_mid.z, 0.0, dir_to_mid.x) * sin(_sim_time * 2.2 + float(self_idx)) * 0.45
	var spar_standoff: Vector3 = mid - dir_to_mid * 1.75 + side_sway
	var opp_comp_pos: Vector3 = partner["comp_pos"] as Vector3
	_step_companion_toward(tr, spar_standoff, Vector2(mid.x, mid.z), 3.4, dt, opp_comp_pos)

	# Leader orchestrates crisp alternating telegraphed companion ability exchanges
	if bool(tr["spar_is_leader"]):
		tr["spar_turn_timer"] = float(tr["spar_turn_timer"]) - dt
		var turn_idx: int = int(tr["spar_turn_idx"])
		var attacker: Dictionary = tr if (turn_idx % 2 == 0) else partner
		var defender: Dictionary = partner if (turn_idx % 2 == 0) else tr

		if float(tr["spar_turn_timer"]) <= 0.42 and not bool(tr["spar_telegraph_sent"]):
			tr["spar_telegraph_sent"] = true
			var att_comp: RigDriver = attacker["companion_driver"]
			if att_comp != null and is_instance_valid(att_comp):
				att_comp.trigger_squash_impulse(0.75)
				att_comp.trigger_status_glow(attacker["beacon_color"] as Color, 0.78)
			_show_emote(attacker, "+", attacker["beacon_color"] as Color, 0.75)

		if float(tr["spar_turn_timer"]) <= 0.0:
			var ab: Dictionary = _next_ability(attacker)
			var ch: String = String(ab["channel"])
			var lbl: String = String(ab["label"])
			var att_pos: Vector3 = attacker["comp_pos"] as Vector3
			var def_pos: Vector3 = defender["comp_pos"] as Vector3
			var att_comp: RigDriver = attacker["companion_driver"]
			var def_comp: RigDriver = defender["companion_driver"]

			if att_comp != null and is_instance_valid(att_comp):
				att_comp.trigger_attack_pose(0.45)
			if def_comp != null and is_instance_valid(def_comp):
				def_comp.trigger_hit_react(_channel_color(ch))

			npc_ability_vfx_requested.emit(
				att_pos + Vector3(0.0, 0.68, 0.0),
				def_pos + Vector3(0.0, 0.68, 0.0),
				ch,
				lbl
			)
			tr["spar_turn_idx"] = turn_idx + 1
			tr["spar_turn_timer"] = 1.75
			tr["spar_telegraph_sent"] = false

		if float(tr["state_timer"]) <= 0.0:
			# Celebratory post-spar pet reactions before strolling on!
			for side in [tr, partner]:
				var sc: RigDriver = side["companion_driver"]
				if sc != null and is_instance_valid(sc):
					sc.trigger_pet_reaction()
				_show_emote(side, "~", side["beacon_color"] as Color, 1.1)
			_release_from_spar(tr, 22.0)
			_release_from_spar(partner, 22.0)


func _step_player_challenge_state(tr: Dictionary, dt: float, player_pos: Vector3) -> void:
	tr["state_timer"] = float(tr["state_timer"]) - dt
	tr["vel"] = (tr["vel"] as Vector3).lerp(Vector3.ZERO, clampf(dt * 8.0, 0.0, 1.0))

	var pos: Vector3 = tr["pos"] as Vector3
	var target_p := Vector3(player_pos.x, 0.0, player_pos.z)
	tr["challenge_target_pos"] = target_p
	var to_p: Vector3 = target_p - pos
	to_p.y = 0.0
	var dir_p: Vector3 = to_p.normalized() if to_p.length_squared() > 0.001 else Vector3(0.0, 0.0, 1.0)
	tr["yaw"] = lerp_angle(float(tr["yaw"]), atan2(dir_p.x, dir_p.z), clampf(dt * 8.0, 0.0, 1.0))

	# Companion circles energetically ~3.1m in front of player
	var strafe := Vector3(-dir_p.z, 0.0, dir_p.x) * sin(_sim_time * 2.8) * 1.15
	var desired_comp := target_p - dir_p * 3.1 + strafe
	_step_companion_toward(tr, desired_comp, Vector2(pos.x, pos.z), 3.8, dt, target_p)

	tr["spar_turn_timer"] = float(tr["spar_turn_timer"]) - dt
	if float(tr["spar_turn_timer"]) <= 0.40 and not bool(tr["spar_telegraph_sent"]):
		tr["spar_telegraph_sent"] = true
		var comp_t: RigDriver = tr["companion_driver"]
		if comp_t != null and is_instance_valid(comp_t):
			comp_t.trigger_squash_impulse(0.75)
			comp_t.trigger_status_glow(tr["beacon_color"] as Color, 0.85)
		_show_emote(tr, "!", tr["beacon_color"] as Color, 0.8)

	if float(tr["spar_turn_timer"]) <= 0.0:
		var ab: Dictionary = _next_ability(tr)
		var ch: String = String(ab["channel"])
		var lbl: String = String(ab["label"])
		var comp_a: RigDriver = tr["companion_driver"]
		if comp_a != null and is_instance_valid(comp_a):
			comp_a.trigger_attack_pose(0.48)
		var cp: Vector3 = tr["comp_pos"] as Vector3
		npc_ability_vfx_requested.emit(
			cp + Vector3(0.0, 0.68, 0.0),
			target_p + Vector3(0.0, 0.68, 0.0),
			ch,
			lbl
		)
		tr["spar_turn_idx"] = int(tr["spar_turn_idx"]) + 1
		tr["spar_turn_timer"] = 2.05
		tr["spar_telegraph_sent"] = false

	if float(tr["state_timer"]) <= 0.0 or to_p.length() > 26.0:
		var comp_end: RigDriver = tr["companion_driver"]
		if comp_end != null and is_instance_valid(comp_end):
			comp_end.trigger_pet_reaction()
		_show_emote(tr, "~", tr["beacon_color"] as Color, 1.15)
		npc_toast_requested.emit(
			"GREAT SPAR WITH %s & %s!" % [String(tr["name"]).to_upper(), String(tr["species_name"]).to_upper()]
		)
		_release_from_spar(tr, 14.0)


func _step_duel_sideline_state(tr: Dictionary, dt: float, player_pos: Vector3) -> void:
	## Human Trainer backs up cleanly to the sideline (~5.2m from action), watches the live duel,
	## and cheers / gestures enthusiastically while TrainerDuelController drives the companion!
	var pos: Vector3 = tr["pos"] as Vector3
	var comp_pos: Vector3 = tr["comp_pos"] as Vector3
	var arena_mid: Vector3 = (comp_pos + Vector3(player_pos.x, 0.0, player_pos.z)) * 0.5
	arena_mid.y = 0.0

	var from_mid: Vector3 = pos - arena_mid
	from_mid.y = 0.0
	var dist_mid: float = from_mid.length()
	var desired_vel := Vector3.ZERO
	if dist_mid < 4.6:
		var push_dir: Vector3 = (from_mid / dist_mid) if dist_mid > 0.05 else Vector3(1.0, 0.0, 0.0)
		desired_vel = push_dir * minf(2.4, (5.2 - dist_mid) * 2.2)
	elif dist_mid > 8.2:
		var pull_dir: Vector3 = (-from_mid / dist_mid)
		desired_vel = pull_dir * minf(1.8, (dist_mid - 6.8) * 1.6)

	var vel: Vector3 = (tr["vel"] as Vector3).lerp(desired_vel, clampf(dt * 7.0, 0.0, 1.0))
	pos += vel * dt
	pos = _resolve_clear_position(pos, Vector2(arena_mid.x, arena_mid.z))
	tr["pos"] = pos
	tr["vel"] = vel

	# Face the live duel action & gesture excitedly!
	var look_dir: Vector3 = arena_mid - pos
	look_dir.y = 0.0
	if look_dir.length_squared() > 0.01:
		var base_yaw: float = atan2(look_dir.x, look_dir.z)
		var cheer_sway: float = sin(_sim_time * 3.4 + float(tr.get("duel_cheer_phase", 0.0))) * 0.07
		tr["yaw"] = lerp_angle(float(tr["yaw"]), base_yaw + cheer_sway, clampf(dt * 8.5, 0.0, 1.0))

	# Periodic animated sideline cheer callouts
	tr["duel_cheer_timer"] = float(tr.get("duel_cheer_timer", 2.0)) - dt
	if float(tr["duel_cheer_timer"]) <= 0.0:
		tr["duel_cheer_timer"] = 3.2
		var glyphs: PackedStringArray = ["!", "+", "~"]
		var g_idx: int = int(floor(_sim_time)) % glyphs.size()
		_show_emote(tr, glyphs[g_idx], tr["beacon_color"] as Color, 0.95)


func _step_companion_toward(
	tr: Dictionary,
	target_pos: Vector3,
	anchor_xz: Vector2,
	max_spd: float,
	dt: float,
	face_override: Vector3
) -> void:
	var cp: Vector3 = tr["comp_pos"] as Vector3
	var diff: Vector3 = target_pos - cp
	diff.y = 0.0
	var dist: float = diff.length()
	var desired_vel := Vector3.ZERO
	if dist > 0.22:
		var spd: float = minf(max_spd, dist * 2.6)
		desired_vel = (diff / dist) * spd

	var cvel: Vector3 = (tr["comp_vel"] as Vector3).lerp(desired_vel, clampf(dt * 7.5, 0.0, 1.0))
	cp += cvel * dt
	cp = _resolve_clear_position(cp, anchor_xz, 0.42)
	tr["comp_pos"] = cp
	tr["comp_vel"] = cvel

	var cspd: float = Vector2(cvel.x, cvel.z).length()
	if face_override != Vector3.ZERO:
		var look := face_override - cp
		look.y = 0.0
		if look.length_squared() > 0.01:
			tr["comp_yaw"] = lerp_angle(float(tr["comp_yaw"]), atan2(look.x, look.z), clampf(dt * 9.0, 0.0, 1.0))
	elif cspd > 0.16:
		tr["comp_yaw"] = lerp_angle(float(tr["comp_yaw"]), atan2(cvel.x, cvel.z), clampf(dt * 8.5, 0.0, 1.0))


# -----------------------------------------------------------------------------
# Skeletal Animation, Obstacle Avoidance & 3D Nametag / Emote Polish
# -----------------------------------------------------------------------------

func _animate_trainer_human(tr: Dictionary, dt: float) -> void:
	var vel: Vector3 = tr["vel"] as Vector3
	var spd: float = Vector2(vel.x, vel.z).length()
	var st: int = int(tr["state"])
	tr["phase"] = float(tr["phase"]) + dt * maxf(2.4, spd * 4.2)

	var ap: AnimationPlayer = tr.get("anim_player", null)
	var clips: Dictionary = tr.get("clips", {})
	var target_key := "idle"
	var speed_scale := 1.0

	match st:
		TrainerState.DUEL_SIDELINE:
			if spd > 0.35:
				target_key = "walk"
				speed_scale = clampf(spd / 1.45, 0.85, 1.45)
			else:
				target_key = "spectate" if not String(clips.get("spectate", "")).is_empty() else "idle"
				speed_scale = 1.28
		TrainerState.RAID_ALLY:
			if spd > 1.85 and not String(clips.get("flee", "")).is_empty():
				target_key = "flee"
				speed_scale = 1.15
			elif spd > 0.45:
				target_key = "walk"
				speed_scale = clampf(spd / 1.45, 0.95, 1.65)
			else:
				target_key = "spectate" if not String(clips.get("spectate", "")).is_empty() else "idle"
				speed_scale = 1.32
		TrainerState.GROUP_PHOTO:
			target_key = "spectate" if not String(clips.get("spectate", "")).is_empty() else "idle"
		TrainerState.CRAFT_ROUTINE:
			if spd > 0.30:
				target_key = "walk"
				speed_scale = clampf(spd / 1.45, 0.85, 1.3)
			else:
				var wrole_a: String = String(tr.get("world_behavior_role", "artisan"))
				if wrole_a == "busker" and not String(clips.get("spectate", "")).is_empty():
					target_key = "spectate"
					speed_scale = 0.85
				else:
					target_key = "idle"
					speed_scale = 1.0
			speed_scale = 0.95
		TrainerState.AUTONOMOUS_SPAR, TrainerState.PLAYER_CHALLENGE:
			target_key = "spectate" if not String(clips.get("spectate", "")).is_empty() else "idle"
			speed_scale = 1.15
		TrainerState.SOCIAL_PET:
			if float(tr["state_timer"]) > 0.7 and float(tr["state_timer"]) < 2.8:
				target_key = "spectate" if not String(clips.get("spectate", "")).is_empty() else "idle"
				speed_scale = 0.92
			else:
				target_key = "idle"
		_:
			if spd > 0.18:
				if bool(tr["is_jogger"]) and spd > 1.95 and not String(clips.get("flee", "")).is_empty():
					target_key = "flee"
					speed_scale = 0.88
				else:
					target_key = "walk"
					speed_scale = clampf(spd / 1.42, 0.78, 1.55)
			else:
				target_key = "idle"

	var clip_name: String = String(clips.get(target_key, ""))
	if ap != null and is_instance_valid(ap) and not clip_name.is_empty():
		if String(tr.get("active_clip", "")) != clip_name:
			ap.play(clip_name, 0.18, speed_scale)
			tr["active_clip"] = clip_name
		else:
			ap.speed_scale = speed_scale
		if not ap.is_inside_tree():
			ap.advance(dt)
		# Add expressive sideline cheer / heroic raid-command pointing / group-photo victory poses
		if (st == TrainerState.DUEL_SIDELINE or st == TrainerState.RAID_ALLY or st == TrainerState.GROUP_PHOTO) and spd <= 0.45:
			var skel_c: Skeleton3D = tr.get("skeleton", null)
			var bones_c: Dictionary = tr.get("bone_indices", {})
			if skel_c != null and is_instance_valid(skel_c) and not bones_c.is_empty():
				var cheer_ph: float = _sim_time * 5.2 + float(tr.get("duel_cheer_phase", 0.0))
				var pump_l: float = -0.65 - 0.32 * absf(sin(cheer_ph))
				var pump_r: float = -0.45 - 0.28 * absf(cos(cheer_ph * 0.85))
				if st == TrainerState.RAID_ALLY:
					# Right arm points dramatically toward Kaiju while left arm pumps cheering!
					pump_r = -1.38 + 0.12 * sin(cheer_ph * 0.75)
					pump_l = -0.78 - 0.34 * absf(sin(cheer_ph))
				elif st == TrainerState.GROUP_PHOTO:
					# Heroic raised victory celebration pose!
					pump_l = -1.52 + 0.10 * sin(cheer_ph * 0.5)
					pump_r = -1.48 - 0.10 * cos(cheer_ph * 0.5)
				if int(bones_c.get("arm_l", -1)) >= 0:
					skel_c.set_bone_pose_rotation(int(bones_c["arm_l"]), Quaternion(Vector3.RIGHT, pump_l))
				if int(bones_c.get("arm_r", -1)) >= 0:
					skel_c.set_bone_pose_rotation(int(bones_c["arm_r"]), Quaternion(Vector3.RIGHT, pump_r))
		return

	# Fallback procedural pose if GLB animation clips were absent
	var skel: Skeleton3D = tr.get("skeleton", null)
	var bones: Dictionary = tr.get("bone_indices", {})
	if skel != null and is_instance_valid(skel) and not bones.is_empty():
		var ph: float = float(tr["phase"])
		var swing: float = sin(ph) * (0.42 if spd > 0.15 else 0.03)
		if int(bones.get("leg_l", -1)) >= 0:
			skel.set_bone_pose_rotation(int(bones["leg_l"]), Quaternion(Vector3.RIGHT, swing))
		if int(bones.get("leg_r", -1)) >= 0:
			skel.set_bone_pose_rotation(int(bones["leg_r"]), Quaternion(Vector3.RIGHT, -swing))


func _compute_avoidance_steering(pos: Vector3, desired_vel: Vector3, self_idx: int) -> Vector3:
	var avoid := Vector3.ZERO
	var p2 := Vector2(pos.x, pos.z)
	var agent_rad: float = 0.60

	for obs in _obstacles:
		var c: Vector2 = obs["center_xz"]
		var r: float = float(obs["radius_m"]) + agent_rad
		var diff: Vector2 = p2 - c
		var dist: float = diff.length()
		var detect_r: float = r + 1.85
		if dist < detect_r and dist > 0.001:
			var nrm: Vector2 = diff / dist
			var weight: float = (detect_r - dist) / 1.85
			var tang := Vector2(-nrm.y, nrm.x)
			if desired_vel.x * tang.x + desired_vel.z * tang.y < 0.0:
				tang = -tang
			var push: Vector2 = nrm * (weight * 3.4) + tang * (weight * 2.0)
			avoid.x += push.x
			avoid.z += push.y

	for j in range(trainers.size()):
		if j == self_idx:
			continue
		var opos: Vector3 = trainers[j]["pos"] as Vector3
		var d2 := Vector2(pos.x - opos.x, pos.z - opos.z)
		var lsq: float = d2.length_squared()
		if lsq > 0.0001 and lsq < 4.84:
			var d: float = sqrt(lsq)
			var strength: float = (2.2 - d) * 1.8
			avoid.x += (d2.x / d) * strength
			avoid.z += (d2.y / d) * strength

	return avoid


func _resolve_clear_position(pos: Vector3, district_anchor_xz: Vector2, body_rad: float = 0.52) -> Vector3:
	var p2 := Vector2(pos.x, pos.z)
	for _iter in range(2):
		for obs in _obstacles:
			var c: Vector2 = obs["center_xz"]
			var min_r: float = float(obs["radius_m"]) + body_rad
			var diff: Vector2 = p2 - c
			var dist: float = diff.length()
			if dist < min_r:
				var dir: Vector2 = (diff / dist) if dist > 0.001 else Vector2(1.0, 0.0)
				p2 = c + dir * (min_r + 0.05)

		for ring in _building_footprints:
			if Geometry2D.is_point_in_polygon(p2, ring):
				var to_anchor: Vector2 = district_anchor_xz - p2
				if to_anchor.length_squared() > 0.01:
					p2 += to_anchor.normalized() * 1.65
				else:
					p2 += Vector2(1.65, 0.0)
	return Vector3(p2.x, 0.0, p2.y)


func _ensure_obstacles_loaded() -> void:
	if _obstacles_synced:
		return
	var p := get_parent()
	if p != null:
		var loader := p.get_node_or_null("NYCChunkLoader")
		if loader != null and loader.has_method("get_obstacle_circles"):
			var circles: Array = loader.call("get_obstacle_circles")
			var bldgs: Array = loader.call("get_building_footprints_world") if loader.has_method("get_building_footprints_world") else []
			set_obstacles(circles, bldgs)
			return
	_obstacles = [
		{"center_xz": Vector2(0.0, 0.0), "radius_m": 5.0},
		{"center_xz": Vector2(14.5, -49.5), "radius_m": 3.4},
		{"center_xz": Vector2(25.0, -42.8), "radius_m": 3.4},
	]
	_obstacles_synced = true


static func _build_nametag_pill_array_mesh(
	width: float,
	height: float,
	chamfer: float = 0.048,
	z_offset: float = -0.025
) -> ArrayMesh:
	return TrainerVisuals.build_nametag_pill_array_mesh(width, height, chamfer, z_offset)


func _build_overhead_nametag(
	trainer_root: Node3D,
	trainer_name: String,
	species_name: String,
	accent_col: Color,
	height_m: float
) -> Dictionary:
	return TrainerVisuals.build_overhead_nametag(trainer_root, trainer_name, species_name, accent_col, height_m)


func _set_nametag_status(tr: Dictionary, status_text: String) -> void:
	tr["tag_status"] = status_text
	var acc: Label3D = tr.get("nametag_accent", null)
	if acc != null and is_instance_valid(acc):
		acc.text = status_text


func set_use_2d_repulsion_labels(enabled: bool) -> void:
	## Suppresses 3D Label3D billboards when CombatFeedbackOverlay renders
	## 2D repulsion-solved 3-tier proximity LOD labels (guarantees 0 overlapping NPC tags!).
	_use_2d_repulsion_labels = enabled
	for tr in trainers:
		_apply_3d_nametag_enabled(tr, not enabled)
	for vtr in _raid_visiting_trainers:
		_apply_3d_nametag_enabled(vtr, not enabled)


func is_using_2d_repulsion_labels() -> bool:
	return _use_2d_repulsion_labels


func get_world_label_descriptors(observer_pos: Vector3 = Vector3.INF) -> Array[Dictionary]:
	## Trainers for the one 2D world-marker pass (owner: the Play HUD's `combat_feedback_overlay`).
	## Trainers draw no tag of their own in 3D: this getter is the whole nametag contract.
	##   id, kind ("trainer"), name, species, title ("NAME · SPECIES"), badge, status, state
	##   ("idle", "dueling", "defeated", "ally"), faction ("rival" or "ally"), world_pos, height_m.
	## With an observer it also gives distance_m and tier (`ScanmonDS.TagTier`), nearest first, and
	## leaves out every trainer past `TAG_RANGE_FAR`. Caps across kinds belong to the marker pass.
	## The trainer that holds the interact cue this frame is left out: one cue, no tag.
	var out: Array[Dictionary] = []
	if not visible or (is_inside_tree() and not is_visible_in_tree()):
		return out
	var has_observer: bool = observer_pos != Vector3.INF
	var cue_id: String = _cue_trainer_id if Engine.get_process_frames() - _cue_frame <= 1 else ""
	for tr in trainers:
		var t_node: Node3D = tr.get("trainer_node", null)
		if t_node == null or not is_instance_valid(t_node) or not t_node.visible:
			continue
		if t_node.is_inside_tree() and not t_node.is_visible_in_tree():
			continue
		var tid: String = String(tr.get("id", ""))
		if not cue_id.is_empty() and tid == cue_id:
			continue
		var t_name: String = String(tr.get("name", "TRAINER")).to_upper()
		var s_name: String = String(tr.get("species_name", "")).to_upper()
		var h_m: float = float(tr.get("height_m", DEFAULT_TRAINER_HEIGHT_M))
		var world_pos: Vector3 = t_node.global_position + Vector3(0.0, h_m + 0.36, 0.0)
		var desc: Dictionary = {
			"id": tid if not tid.is_empty() else t_name,
			"kind": "trainer",
			"name": t_name,
			"species": s_name,
			"title": "%s · %s" % [t_name, s_name] if not s_name.is_empty() else t_name,
			"badge": "TRAINER",
			"status": String(tr.get("tag_status", "")),
			"state": _tag_state(tr),
			"faction": "ally" if _tag_state(tr) == "ally" else "rival",
			"world_pos": world_pos,
			"height_m": h_m,
		}
		if has_observer:
			var dist: float = observer_pos.distance_to(t_node.global_position)
			var tier: int = DS.tag_tier_for(dist)
			if tier < 0:
				continue
			desc["distance_m"] = dist
			desc["tier"] = tier
		out.append(desc)
	if has_observer:
		out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["distance_m"]) < float(y["distance_m"]))
	return out


static func _tag_state(tr: Dictionary) -> String:
	if bool(tr.get("duel_active", false)):
		return "dueling"
	if bool(tr.get("raid_recruited", false)) or bool(tr.get("recruited", false)):
		return "ally"
	if bool(tr.get("defeated", false)):
		return "defeated"
	return "idle"


func _apply_3d_nametag_enabled(tr: Dictionary, _show_3d: bool) -> void:
	## Trainers no longer draw a nametag in 3D. The nodes stay (the record keeps the names and the
	## status line other systems read) and are always hidden: the 2D marker pass draws every tag.
	for key in ["nametag_backdrop", "nametag_main", "nametag_accent"]:
		var n: Node3D = tr.get(key, null)
		if n != null and is_instance_valid(n) and n.visible:
			n.visible = false


func _update_nametag_visibility(tr: Dictionary, _player_pos: Vector3) -> void:
	_apply_3d_nametag_enabled(tr, false)


func _build_floating_emote_label(parent_node: Node3D, col: Color) -> Label3D:
	return TrainerVisuals.build_floating_emote_label(parent_node, col)


func _show_emote(tr: Dictionary, glyph: String, col: Color, duration_s: float = 1.15) -> void:
	var lbl: Label3D = tr.get("emote_label", null)
	if lbl == null or not is_instance_valid(lbl):
		return
	# Emotes are four plain marks. Anything else a caller passes (an old symbol) reads as "!".
	lbl.text = glyph if EMOTE_MARKS.has(glyph) else "!"
	lbl.modulate = col.lightened(0.28)
	lbl.visible = true
	lbl.position.y = float(tr["emote_base_y"])
	tr["emote_timer"] = duration_s
	tr["emote_duration"] = maxf(duration_s, 0.1)


func _step_floating_emote(tr: Dictionary, dt: float) -> void:
	var timer: float = float(tr["emote_timer"])
	if timer <= 0.0:
		return
	timer = maxf(0.0, timer - dt)
	tr["emote_timer"] = timer
	var lbl: Label3D = tr.get("emote_label", null)
	if lbl == null or not is_instance_valid(lbl):
		return
	if timer <= 0.0:
		lbl.visible = false
		return
	var dur: float = maxf(float(tr["emote_duration"]), 0.1)
	var prog: float = 1.0 - (timer / dur)
	lbl.position.y = float(tr["emote_base_y"]) + prog * 0.48
	var c := lbl.modulate
	c.a = sin(clampf(prog, 0.0, 1.0) * PI)
	lbl.modulate = c


# -----------------------------------------------------------------------------
# Flagship 22-Bone Named City NPC Loader, Bespoke District Kits & Fresnel Shading
# -----------------------------------------------------------------------------

static func _load_trainer_packed_scene() -> PackedScene:
	return TrainerVisuals.load_trainer_packed_scene()


static func _load_npc_kit_packed_scene(kit_path: String) -> PackedScene:
	return TrainerVisuals.load_npc_kit_packed_scene(kit_path)


static func _attach_npc_contact_shadow(trainer_root: Node3D) -> void:
	TrainerVisuals.attach_npc_contact_shadow(trainer_root)


func _build_trainer_human_visual(
	trainer_root: Node3D,
	idx: int,
	packed_glb: PackedScene,
	target_height: float,
	outfit: Dictionary,
	trainer_id: String = ""
) -> Dictionary:
	return TrainerVisuals.build_trainer_human_visual(trainer_root, idx, packed_glb, target_height, outfit, trainer_id)


static func _mount_npc_kit_on_skeleton(skel: Skeleton3D, kit_root: Node3D, trainer_id: String) -> bool:
	return TrainerVisuals.mount_npc_kit_on_skeleton(skel, kit_root, trainer_id)


static func _apply_trainer_outfit_materials(meshes: Array[MeshInstance3D], outfit: Dictionary) -> void:
	TrainerVisuals.apply_trainer_outfit_materials(meshes, outfit)


# -----------------------------------------------------------------------------
# Blueprint & Utility Helpers
# -----------------------------------------------------------------------------

func _find_trainer_index(trainer_id: String) -> int:
	for i in range(trainers.size()):
		if String(trainers[i]["id"]) == trainer_id:
			return i
	return -1


func _next_ability(tr: Dictionary) -> Dictionary:
	var abls: Array = tr.get("abilities", [])
	if abls.is_empty():
		return {"channel": "Kinetic", "label": "Quick Strike"}
	var cur: int = int(tr["ability_cursor"]) % abls.size()
	tr["ability_cursor"] = (cur + 1) % abls.size()
	return abls[cur] as Dictionary


static func _find_blueprint(catalog: Array, species_id: String, species_name: String) -> Dictionary:
	var target_id_low := species_id.to_lower()
	var target_name_low := species_name.to_lower()
	for bp in catalog:
		if typeof(bp) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = bp as Dictionary
		if String(d.get("species_id", "")).to_lower() == target_id_low:
			return d
	for bp in catalog:
		if typeof(bp) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = bp as Dictionary
		if String(d.get("display_name", "")).to_lower() == target_name_low:
			return d
	return {}


static func _extract_blueprint_abilities(bp: Dictionary, fallback: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var abls: Array = bp.get("abilities", [])
	for ab in abls:
		if typeof(ab) != TYPE_DICTIONARY:
			continue
		var ad: Dictionary = ab as Dictionary
		var tags: Array = ad.get("channel_tags", [])
		var ch: String = String(tags[0]) if not tags.is_empty() else "Kinetic"
		var lbl: String = String(ad.get("display_name", "Ability"))
		out.append({"channel": ch, "label": lbl})
	if out.is_empty():
		for fb in fallback:
			if typeof(fb) == TYPE_DICTIONARY:
				out.append({
					"channel": String((fb as Dictionary).get("channel", "Kinetic")),
					"label": String((fb as Dictionary).get("label", "Strike")),
				})
	return out


static func _copy_waypoints(raw: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for pt in raw:
		if pt is Vector3:
			out.append(pt as Vector3)
	return out


static func _state_to_string(st: int) -> String:
	match st:
		TrainerState.SOCIAL_PET:
			return "SOCIAL_PET"
		TrainerState.AUTONOMOUS_SPAR:
			return "AUTONOMOUS_SPAR"
		TrainerState.PLAYER_CHALLENGE:
			return "PLAYER_CHALLENGE"
		TrainerState.DUEL_SIDELINE:
			return "DUEL_SIDELINE"
		TrainerState.RAID_ALLY:
			return "RAID_ALLY"
		TrainerState.GROUP_PHOTO:
			return "GROUP_PHOTO"
		_:
			return "PATROL"


static func _channel_color(channel: String) -> Color:
	return CHANNEL_TINTS.get(channel, CHANNEL_TINTS["Kinetic"]) as Color


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	TrainerVisuals.set_owner_recursive(node, owner_root)


static func _map_animation_clips(ap: AnimationPlayer) -> Dictionary:
	return TrainerVisuals.map_animation_clips(ap)


static func _find_limb_bones(skel: Skeleton3D) -> Dictionary:
	return TrainerVisuals.find_limb_bones(skel)


static func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	TrainerVisuals.collect_meshes(node, out)


static func _compute_local_aabb(root_n: Node3D, meshes: Array[MeshInstance3D]) -> AABB:
	return TrainerVisuals.compute_local_aabb(root_n, meshes)


static func _find_animation_player(node: Node) -> AnimationPlayer:
	return TrainerVisuals.find_animation_player(node)


static func _find_skeleton(node: Node) -> Skeleton3D:
	return TrainerVisuals.find_skeleton(node)
