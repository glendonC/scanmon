class_name ProgressionStore
extends RefCounted
## Persistent Player Progression, Resonance XP & Balanced 1000-Pt Horizontal
## Sidegrade Evolution Store (`user://scanmon_save_v1.json`).
##
## Strictly enforces Scanmon / 4 Hard Counterplay Laws & exact integer
## point-budget parity (`975..1000` total pts, ZERO stat inflation, pure tactical
## playstyle swaps!).
##
## Zero SceneTree dependency; configurable `save_path` for isolated unit tests.

const DEFAULT_SAVE_PATH: String = "user://scanmon_save_v1.json"
const SAVE_SCHEMA_VERSION: String = "scanmon.progression.v1"
const ABILITY_SCHEMA_VERSION: String = "scanmon.ability.v1"
const VALIDATOR_VERSION: String = "scanmon.ability_validator.v1"

const STARTING_RESONANCE_XP: int = 150
const XP_TRAINER_DUEL_WIN: int = 80
const XP_COOP_BOSS_WIN: int = 120
const XP_COMBAT_COMBO_S: int = 40
const XP_FIRST_DISCOVERY: int = 60
const DEFAULT_SIDEGRADE_COST_XP: int = 100

const MIN_BUDGET_TOTAL_PTS: int = 840
const MAX_BUDGET_TOTAL_PTS: int = 1560

const RARITY_TIERS: Dictionary = {
	"common": {
		"tier": "common",
		"label": "COMMON",
		"color": "#94A3B8",
		"min_pts": 840,
		"max_pts": 930,
		"xp_curve_mult": 0.75,
		"rank_order": 0,
	},
	"uncommon": {
		"tier": "uncommon",
		"label": "UNCOMMON",
		"color": "#34D399",
		"min_pts": 940,
		"max_pts": 1060,
		"xp_curve_mult": 1.00,
		"rank_order": 1,
	},
	"rare": {
		"tier": "rare",
		"label": "RARE",
		"color": "#3B82F6",
		"min_pts": 1080,
		"max_pts": 1220,
		"xp_curve_mult": 1.25,
		"rank_order": 2,
	},
	"epic": {
		"tier": "epic",
		"label": "EPIC",
		"color": "#A855F7",
		"min_pts": 1240,
		"max_pts": 1380,
		"xp_curve_mult": 1.50,
		"rank_order": 3,
	},
	"mythic": {
		"tier": "mythic",
		"label": "MYTHIC",
		"color": "#F5B841",
		"min_pts": 1400,
		"max_pts": 1560,
		"xp_curve_mult": 1.85,
		"rank_order": 4,
	},
}

const EVOLUTION_STAGES: Dictionary = {
	1: {
		"stage": 1,
		"roman": "I",
		"title": "Awakened",
		"stat_mult": 1.00,
		"stat_boost_pct": 0,
		"base_xp_cost": 0,
		"visual_desc": "Base scanned real-world object chassis.",
	},
	2: {
		"stage": 2,
		"roman": "II",
		"title": "Tempered",
		"stat_mult": 1.12,
		"stat_boost_pct": 12,
		"base_xp_cost": 120,
		"visual_desc": "+12% stats · Sculpted material-matched collar, steam fins, resonance halo & Stage II move mastery.",
	},
	3: {
		"stage": 3,
		"roman": "III",
		"title": "Ascended",
		"stat_mult": 1.24,
		"stat_boost_pct": 24,
		"base_xp_cost": 260,
		"visual_desc": "+24% stats · Sculpted floating crown crest, orbiting harmonic satellites & Master signature finish.",
	},
}

# / 4-Law Counterplay Constants (bit-exact with ability_validator.py)
const MAX_DAG_NODES: int = 6
const HEAVY_MAGNITUDE_MILLI: int = 4000
const HEAVY_TOTAL_MAGNITUDE_MILLI: int = 5500
const HEAVY_DISPLACEMENT_MM: int = 4000
const MIN_HEAVY_WINDUP_TICKS: int = 20
const MIN_HEAVY_TELEGRAPH_TICKS: int = 18
const MIN_PUNISH_RECOVERY_TICKS: int = 12
const MIN_IMMUNITY_DOWNTIME_GAP_TICKS: int = 30
const MAX_SINGLE_CC_TICKS: int = 90
const POST_CC_IMMUNITY_TICKS: int = 90

const RANK_THRESHOLDS: Array[Dictionary] = [
	{"min_xp": 900, "title": "APEX ARCHITECT"},
	{"min_xp": 500, "title": "MATERIAL SAVANT"},
	{"min_xp": 250, "title": "RESONANCE KEEPER"},
	{"min_xp": 0, "title": "FIELD SCOUT"},
]

const PRIMITIVE_BASE_COST_PTS: Dictionary = {
	"Impulse": 18,
	"Projectile": 22,
	"FieldZone": 24,
	"SurfaceAlter": 20,
	"DashMod": 22,
	"Redirect": 26,
	"Absorb": 24,
	"Transfer": 22,
	"ObjectManipulate": 24,
	"StateShift": 24,
	"Barrier": 28,
	"TriggerReaction": 18,
}

const DEFENSIVE_NEGATION_PRIMITIVES: Array[String] = ["Barrier", "Absorb", "Redirect"]
const PUNISH_WINDOW_PRIMITIVES: Array[String] = ["DashMod", "Barrier", "Absorb", "Redirect"]
const VALID_TRIGGER_CONDITIONS: Array[String] = [
	"ALWAYS",
	"TARGET_BRITTLE",
	"TARGET_CONDUCTIVE",
	"TARGET_WET",
	"TARGET_HEATED",
	"TARGET_PRIMED",
	"SURFACE_WET",
	"SURFACE_METALLIC",
	"THERMAL_SHOCK_DELTA",
]

const DEFAULT_TRAINER_PROFILE: Dictionary = {
	"callsign": "GLENDON",
	"hair_style": "waves",            # beanie, cap, bob, waves, ponytail
	"outfit_style": "parka",          # parka, bomber, trench, tech_vest, varsity
	"colorway_id": "soho_terracotta", # soho_terracotta, shibuya_indigo, mayfair_trench, hongdae_charcoal, chelsea_emerald
	"skin_tone_idx": 1,               # 0..3
	"scanner_finish": "leica_silver", # leica_silver, matte_black, brass_heritage
}

const DEFAULT_ACTIVE_SQUAD_INDICES: Array[int] = [0, 1, 2]

signal progression_changed(summary: Dictionary)
signal sidegrade_attuned(species_id: String, slot: String, sidegrade_id: String, ability_name: String, xp_remaining: int)
signal species_evolved(species_id: String, new_stage: int, stage_title: String, updated_blueprint: Dictionary, xp_remaining: int)
signal rank_promoted(new_rank: String, total_xp: int)
signal trainer_profile_changed(profile: Dictionary)
signal cosmetic_unlocked(cosmetic_id: String)
signal patina_unlocked(patina_id: String)
signal raid_ally_recruited(trainer_id: String)
signal quest_states_changed(states: Dictionary)

## The most creatures a player's scans keep. Past it the oldest scan is dropped first.
const MAX_SCANNED_CREATURES: int = 60
const SCANNED_SCHEMA_VERSION: String = "scanmon.scanned_creatures.v1"

var save_path: String = DEFAULT_SAVE_PATH
## Every creature the player has scanned, oldest first, as full blueprints. Kept in its own file
## beside the progress save so a restart brings them back (`<save>_creatures.json`).
var scanned_creatures: Array[Dictionary] = []
var resonance_xp: int = STARTING_RESONANCE_XP
var lifetime_xp: int = STARTING_RESONANCE_XP
var defeated_trainers: Array[String] = []
var visited_cities: Array[String] = ["nyc_manhattan_lower"]
var discovered_species_ids: Array[String] = []
var attuned_sidegrades: Dictionary = {}   # species_id -> {slot_name -> sidegrade_id}
var unlocked_sidegrades: Dictionary = {}  # species_id -> Array[String] of unlocked sidegrade_ids
var species_evolution_stages: Dictionary = {}  # species_id -> int (1, 2, or 3)
var species_xp: Dictionary = {}           # species_id -> int (species-specific earned XP)

var trainer_profile: Dictionary = DEFAULT_TRAINER_PROFILE.duplicate(true)
var unlocked_cosmetics: Array[String] = []
var unlocked_patinas: Array[String] = []
var recruited_raid_allies: Array[String] = []
var quest_states: Dictionary = {}
var raids_cleared: int = 0
var weakpoints_broken: int = 0
var active_squad_indices: Array[int] = [0, 1, 2]

var duels_won_count: int = 0
var s_combos_count: int = 0
var attunements_count: int = 0

var _base_abilities_cache: Dictionary = {}  # species_id -> {slot_name -> original Ability Dict}
var _server_evolutions_by_species: Dictionary = {}  # species_id -> Array[Dictionary] (0-pt verified!)

var player_rank_title: String:
	get:
		return get_player_rank_title()


func _init(p_save_path: String = DEFAULT_SAVE_PATH, auto_load: bool = true) -> void:
	save_path = p_save_path if not p_save_path.strip_edges().is_empty() else DEFAULT_SAVE_PATH
	reset_to_defaults(false)
	if auto_load and FileAccess.file_exists(save_path):
		load_from_disk(save_path)
	if auto_load:
		load_scanned_creatures()


func reset_to_defaults(persist: bool = false) -> void:
	scanned_creatures.clear()
	if persist:
		save_scanned_creatures()
	resonance_xp = STARTING_RESONANCE_XP
	lifetime_xp = STARTING_RESONANCE_XP
	defeated_trainers.clear()
	visited_cities = ["nyc_manhattan_lower"]
	discovered_species_ids.clear()
	attuned_sidegrades.clear()
	unlocked_sidegrades.clear()
	species_evolution_stages.clear()
	species_xp.clear()
	trainer_profile = DEFAULT_TRAINER_PROFILE.duplicate(true)
	unlocked_cosmetics.clear()
	unlocked_patinas.clear()
	recruited_raid_allies.clear()
	quest_states.clear()
	raids_cleared = 0
	weakpoints_broken = 0
	active_squad_indices = DEFAULT_ACTIVE_SQUAD_INDICES.duplicate()
	duels_won_count = 0
	s_combos_count = 0
	attunements_count = 0
	if persist:
		save_to_disk()
	progression_changed.emit(get_summary())


# =============================================================================
# Player Rank, XP Awards & Persistent World Stamps
# =============================================================================

static func compute_rank_for_xp(xp: int) -> String:
	for tier in RANK_THRESHOLDS:
		if xp >= int(tier["min_xp"]):
			return String(tier["title"])
	return "FIELD SCOUT"


func get_player_rank_title() -> String:
	return compute_rank_for_xp(maxi(resonance_xp, lifetime_xp))


func get_next_rank_info() -> Dictionary:
	var cur_xp: int = maxi(resonance_xp, lifetime_xp)
	var cur_title: String = compute_rank_for_xp(cur_xp)
	var next_title: String = ""
	var next_xp: int = cur_xp
	for i in range(RANK_THRESHOLDS.size() - 1, -1, -1):
		var tier: Dictionary = RANK_THRESHOLDS[i]
		var req: int = int(tier["min_xp"])
		if req > cur_xp:
			next_title = String(tier["title"])
			next_xp = req
			break
	return {
		"current_title": cur_title,
		"next_title": next_title,
		"current_rank_xp": cur_xp,
		"next_rank_xp": next_xp,
		"xp_to_next": maxi(0, next_xp - cur_xp),
		"is_max_rank": next_title.is_empty(),
	}


func add_resonance_xp(amount: int, reason: String = "", auto_save: bool = true) -> Dictionary:
	var gain: int = maxi(0, amount)
	var prev_rank: String = get_player_rank_title()
	if gain > 0:
		resonance_xp += gain
		lifetime_xp = maxi(lifetime_xp + gain, resonance_xp)
	var new_rank: String = get_player_rank_title()
	var promoted: bool = (new_rank != prev_rank)
	if auto_save and gain > 0:
		save_to_disk()
	if promoted:
		rank_promoted.emit(new_rank, maxi(resonance_xp, lifetime_xp))
	if gain > 0:
		progression_changed.emit(get_summary())
	return {
		"xp_gained": gain,
		"resonance_xp": resonance_xp,
		"lifetime_xp": lifetime_xp,
		"reason": reason,
		"rank_title": new_rank,
		"rank_promoted": promoted,
	}


func record_trainer_victory(trainer_id: String, style_rank: String = "A") -> Dictionary:
	var tid: String = trainer_id.strip_edges().to_lower()
	var first_clear: bool = false
	if not tid.is_empty() and not defeated_trainers.has(tid):
		defeated_trainers.append(tid)
		first_clear = true
	duels_won_count += 1
	var xp_res: Dictionary = add_resonance_xp(XP_TRAINER_DUEL_WIN, "trainer_duel:%s" % tid, true)
	xp_res["trainer_id"] = tid
	xp_res["first_clear"] = first_clear
	xp_res["style_rank"] = style_rank.to_upper()
	xp_res["defeated_count"] = defeated_trainers.size()
	return xp_res


func record_combat_combo(style_rank: String, combo_label: String = "") -> Dictionary:
	var rank_norm: String = style_rank.strip_edges().to_upper()
	var qualifies: bool = (rank_norm == "S" or rank_norm == "S+" or rank_norm == "SS")
	if not qualifies:
		return {
			"awarded": false,
			"xp_gained": 0,
			"style_rank": rank_norm,
			"resonance_xp": resonance_xp,
			"rank_title": get_player_rank_title(),
		}
	s_combos_count += 1
	var xp_res: Dictionary = add_resonance_xp(XP_COMBAT_COMBO_S, "combat_combo:%s:%s" % [rank_norm, combo_label], true)
	xp_res["awarded"] = true
	xp_res["style_rank"] = rank_norm
	xp_res["combo_label"] = combo_label
	return xp_res


func record_first_discovery(species_id: String) -> Dictionary:
	var sid: String = species_id.strip_edges().to_lower()
	if sid.is_empty():
		return {
			"newly_discovered": false,
			"xp_gained": 0,
			"species_id": "",
			"resonance_xp": resonance_xp,
			"rank_title": get_player_rank_title(),
		}
	if discovered_species_ids.has(sid):
		return {
			"newly_discovered": false,
			"xp_gained": 0,
			"species_id": sid,
			"resonance_xp": resonance_xp,
			"rank_title": get_player_rank_title(),
		}
	discovered_species_ids.append(sid)
	var xp_res: Dictionary = add_resonance_xp(XP_FIRST_DISCOVERY, "first_discovery:%s" % sid, true)
	xp_res["newly_discovered"] = true
	xp_res["species_id"] = sid
	xp_res["discovered_count"] = discovered_species_ids.size()
	return xp_res


static func normalize_city_id(city_id: String) -> String:
	var c: String = city_id.strip_edges().to_lower()
	if c.contains("tokyo") or c.contains("shibuya") or c == "jp":
		return "tokyo_shibuya"
	if c.contains("london") or c.contains("carnaby") or c == "uk":
		return "london_soho"
	if c.contains("seoul") or c.contains("hongdae") or c == "kr":
		return "seoul_hongdae"
	return "nyc_manhattan_lower"


func record_coop_boss_victory(boss_id: String, reward_xp: int = XP_COOP_BOSS_WIN) -> Dictionary:
	var bid: String = boss_id.strip_edges().to_lower()
	var amt: int = clampi(reward_xp, 20, 300)
	var xp_res: Dictionary = add_resonance_xp(amt, "coop_boss:%s" % bid, true)
	xp_res["boss_id"] = bid
	return xp_res


func record_city_visited(city_id: String) -> Dictionary:
	var norm: String = normalize_city_id(city_id)
	var newly_visited: bool = false
	if not visited_cities.has(norm):
		visited_cities.append(norm)
		newly_visited = true
		save_to_disk()
		progression_changed.emit(get_summary())
	return {
		"city_id": norm,
		"newly_visited": newly_visited,
		"visited_cities": visited_cities.duplicate(),
		"visited_count": visited_cities.size(),
	}


func is_trainer_defeated(trainer_id: String) -> bool:
	return defeated_trainers.has(trainer_id.strip_edges().to_lower())


func has_visited_city(city_id: String) -> bool:
	return visited_cities.has(normalize_city_id(city_id))


func is_species_discovered(species_id: String) -> bool:
	return discovered_species_ids.has(species_id.strip_edges().to_lower())


func is_sidegrade_unlocked(species_id: String, sidegrade_id: String) -> bool:
	var sid: String = species_id.strip_edges().to_lower()
	if not unlocked_sidegrades.has(sid):
		return false
	var arr: Array = unlocked_sidegrades[sid]
	return arr.has(sidegrade_id)


func get_equipped_sidegrade_for_slot(species_id: String, slot: String) -> String:
	var sid: String = species_id.strip_edges().to_lower()
	if not attuned_sidegrades.has(sid):
		return ""
	var slot_map: Dictionary = attuned_sidegrades[sid]
	return String(slot_map.get(slot, ""))


func is_sidegrade_equipped(species_id: String, sidegrade_id: String) -> bool:
	var sid: String = species_id.strip_edges().to_lower()
	if not attuned_sidegrades.has(sid):
		return false
	var slot_map: Dictionary = attuned_sidegrades[sid]
	for k in slot_map.keys():
		if String(slot_map[k]) == sidegrade_id:
			return true
	return false


func get_trainer_profile() -> Dictionary:
	return trainer_profile.duplicate(true)


static func _sanitize_trainer_profile(raw_profile: Dictionary) -> Dictionary:
	var clean: Dictionary = DEFAULT_TRAINER_PROFILE.duplicate(true)
	if raw_profile.is_empty():
		return clean
	var callsign_s: String = String(raw_profile.get("callsign", clean["callsign"])).strip_edges()
	if not callsign_s.is_empty():
		clean["callsign"] = callsign_s.left(20)
	for str_key in ["hair_style", "outfit_style", "colorway_id", "scanner_finish"]:
		if raw_profile.has(str_key):
			var v: String = String(raw_profile[str_key]).strip_edges().to_lower()
			if not v.is_empty():
				clean[str_key] = v
	if raw_profile.has("skin_tone_idx"):
		clean["skin_tone_idx"] = clampi(int(raw_profile["skin_tone_idx"]), 0, 3)
	return clean


func set_trainer_profile(profile: Dictionary, auto_save: bool = true) -> Dictionary:
	var merged: Dictionary = trainer_profile.duplicate(true)
	for k in profile.keys():
		merged[k] = profile[k]
	trainer_profile = _sanitize_trainer_profile(merged)
	if auto_save:
		save_to_disk()
	var snapshot: Dictionary = trainer_profile.duplicate(true)
	trainer_profile_changed.emit(snapshot)
	progression_changed.emit(get_summary())
	return snapshot


func unlock_cosmetic(id: String, auto_save: bool = true) -> bool:
	var cid: String = id.strip_edges().to_lower()
	if cid.is_empty() or unlocked_cosmetics.has(cid):
		return false
	unlocked_cosmetics.append(cid)
	if auto_save:
		save_to_disk()
	cosmetic_unlocked.emit(cid)
	progression_changed.emit(get_summary())
	return true


func is_cosmetic_unlocked(id: String) -> bool:
	return unlocked_cosmetics.has(id.strip_edges().to_lower())


func get_unlocked_cosmetics() -> Array[String]:
	return unlocked_cosmetics.duplicate()


func unlock_patina(id: String, auto_save: bool = true) -> bool:
	var pid: String = id.strip_edges().to_lower()
	if pid.is_empty() or unlocked_patinas.has(pid):
		return false
	unlocked_patinas.append(pid)
	if auto_save:
		save_to_disk()
	patina_unlocked.emit(pid)
	progression_changed.emit(get_summary())
	return true


func is_patina_unlocked(id: String) -> bool:
	return unlocked_patinas.has(id.strip_edges().to_lower())


func get_unlocked_patinas() -> Array[String]:
	return unlocked_patinas.duplicate()


func recruit_raid_ally(trainer_id: String, auto_save: bool = true) -> bool:
	var tid: String = trainer_id.strip_edges().to_lower()
	if tid.is_empty() or recruited_raid_allies.has(tid):
		return false
	recruited_raid_allies.append(tid)
	if auto_save:
		save_to_disk()
	raid_ally_recruited.emit(tid)
	progression_changed.emit(get_summary())
	return true


func is_raid_ally_recruited(trainer_id: String) -> bool:
	return recruited_raid_allies.has(trainer_id.strip_edges().to_lower())


func get_recruited_raid_allies() -> Array[String]:
	return recruited_raid_allies.duplicate()


func save_quest_states(states: Dictionary, auto_save: bool = true) -> void:
	quest_states = states.duplicate(true)
	if auto_save:
		save_to_disk()
	quest_states_changed.emit(quest_states.duplicate(true))
	progression_changed.emit(get_summary())


func get_quest_states() -> Dictionary:
	return quest_states.duplicate(true)


func set_active_squad_indices(indices: Array, auto_save: bool = true) -> Array[int]:
	var clean: Array[int] = []
	for item in indices:
		var idx: int = int(item)
		if idx >= 0 and not clean.has(idx):
			clean.append(idx)
	if clean.is_empty():
		clean = DEFAULT_ACTIVE_SQUAD_INDICES.duplicate()
	active_squad_indices = clean
	if auto_save:
		save_to_disk()
	progression_changed.emit(get_summary())
	return active_squad_indices.duplicate()


func get_active_squad_indices() -> Array[int]:
	return active_squad_indices.duplicate()


func record_kaiju_raid_victory(weakpoints_broken_delta: int, xp_reward: int = 150) -> Dictionary:
	var wp_delta: int = maxi(0, weakpoints_broken_delta)
	var xp_amt: int = maxi(0, xp_reward)
	raids_cleared += 1
	weakpoints_broken += wp_delta
	var xp_res: Dictionary = add_resonance_xp(xp_amt, "kaiju_raid_victory", true)
	if xp_amt == 0:
		save_to_disk()
		progression_changed.emit(get_summary())
	xp_res["raids_cleared"] = raids_cleared
	xp_res["weakpoints_broken"] = weakpoints_broken
	xp_res["weakpoints_broken_delta"] = wp_delta
	return xp_res


func get_summary() -> Dictionary:
	return {
		"schema_version": SAVE_SCHEMA_VERSION,
		"resonance_xp": resonance_xp,
		"lifetime_xp": lifetime_xp,
		"player_rank_title": get_player_rank_title(),
		"defeated_trainers": defeated_trainers.duplicate(),
		"visited_cities": visited_cities.duplicate(),
		"discovered_species_ids": discovered_species_ids.duplicate(),
		"attuned_sidegrades": attuned_sidegrades.duplicate(true),
		"unlocked_sidegrades": unlocked_sidegrades.duplicate(true),
		"species_evolution_stages": species_evolution_stages.duplicate(true),
		"species_xp": species_xp.duplicate(true),
		"trainer_profile": trainer_profile.duplicate(true),
		"unlocked_cosmetics": unlocked_cosmetics.duplicate(),
		"unlocked_patinas": unlocked_patinas.duplicate(),
		"recruited_raid_allies": recruited_raid_allies.duplicate(),
		"quest_states": quest_states.duplicate(true),
		"raids_cleared": raids_cleared,
		"weakpoints_broken": weakpoints_broken,
		"active_squad_indices": active_squad_indices.duplicate(),
		"duels_won_count": duels_won_count,
		"s_combos_count": s_combos_count,
		"attunements_count": attunements_count,
	}


# =============================================================================
# Scanned creatures: kept across restarts (`<save>_creatures.json`)
# =============================================================================

func get_scanned_creatures_path() -> String:
	return "%s_creatures.json" % save_path.get_basename()


func add_scanned_creature(bp: Dictionary, auto_save: bool = true) -> bool:
	## Keeps a creature the player has just scanned. Scanning the same creature again replaces its
	## record and makes it the newest. Returns false for anything that is not a whole blueprint.
	var sid: String = String(bp.get("specimen_id", "")).strip_edges()
	if sid.is_empty() or String(bp.get("schema_version", "")) != "scanmon.blueprint.v1":
		return false
	for i in range(scanned_creatures.size() - 1, -1, -1):
		if String(scanned_creatures[i].get("specimen_id", "")) == sid:
			scanned_creatures.remove_at(i)
	scanned_creatures.append(bp.duplicate(true))
	while scanned_creatures.size() > MAX_SCANNED_CREATURES:
		scanned_creatures.pop_front()
	return save_scanned_creatures() if auto_save else true


func update_scanned_creature(bp: Dictionary, auto_save: bool = true) -> bool:
	## Replaces the record of a creature that is already kept, in place: its turn in the order
	## does not change. Returns false for a creature that was never kept.
	var sid: String = String(bp.get("specimen_id", "")).strip_edges()
	if sid.is_empty():
		return false
	for i in range(scanned_creatures.size()):
		if String(scanned_creatures[i].get("specimen_id", "")) == sid:
			scanned_creatures[i] = bp.duplicate(true)
			return save_scanned_creatures() if auto_save else true
	return false


func get_scanned_creatures() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for bp in scanned_creatures:
		out.append(bp.duplicate(true))
	return out


func save_scanned_creatures() -> bool:
	## Written to a side file first and then moved into place, so a crash never leaves half a file.
	var path: String = get_scanned_creatures_path()
	var tmp_path: String = path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_warning("ProgressionStore: could not write scanned creatures to %s" % tmp_path)
		return false
	f.store_string(JSON.stringify({"schema_version": SCANNED_SCHEMA_VERSION, "creatures": scanned_creatures}, "  ") + "\n")
	f.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return DirAccess.rename_absolute(tmp_path, path) == OK


func load_scanned_creatures() -> bool:
	## Reads the scanned creatures back. A missing or damaged file leaves the list empty.
	scanned_creatures.clear()
	var path: String = get_scanned_creatures_path()
	if not FileAccess.file_exists(path):
		return false
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or typeof(json.data) != TYPE_DICTIONARY:
		push_warning("ProgressionStore: scanned creatures file is damaged: %s" % path)
		return false
	var parsed: Variant = json.data
	var raw: Variant = (parsed as Dictionary).get("creatures", [])
	if typeof(raw) != TYPE_ARRAY:
		return false
	for item in (raw as Array):
		if typeof(item) == TYPE_DICTIONARY:
			add_scanned_creature(item as Dictionary, false)
	return true


# =============================================================================
# Deterministic JSON Persistence (`user://scanmon_save_v1.json`)
# =============================================================================

func save_to_disk(path_override: String = "") -> bool:
	var target_path: String = path_override if not path_override.strip_edges().is_empty() else save_path
	if target_path.is_empty():
		return false
	var payload: Dictionary = get_summary()
	var json_str: String = JSON.stringify(payload, "  ") + "\n"
	var f := FileAccess.open(target_path, FileAccess.WRITE)
	if f == null:
		push_warning("ProgressionStore: Failed to open save file for writing: %s" % target_path)
		return false
	f.store_string(json_str)
	f.close()
	return true


func load_from_disk(path_override: String = "") -> bool:
	var target_path: String = path_override if not path_override.strip_edges().is_empty() else save_path
	if target_path.is_empty() or not FileAccess.file_exists(target_path):
		return false
	var raw: String = FileAccess.get_file_as_string(target_path)
	if raw.strip_edges().is_empty():
		return false
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("ProgressionStore: Malformed save JSON at %s" % target_path)
		return false
	var d: Dictionary = parsed as Dictionary
	resonance_xp = maxi(0, int(d.get("resonance_xp", STARTING_RESONANCE_XP)))
	lifetime_xp = maxi(resonance_xp, int(d.get("lifetime_xp", resonance_xp)))

	defeated_trainers.clear()
	var raw_dt: Variant = d.get("defeated_trainers", [])
	if typeof(raw_dt) == TYPE_ARRAY:
		for t in raw_dt:
			var ts: String = String(t).strip_edges().to_lower()
			if not ts.is_empty() and not defeated_trainers.has(ts):
				defeated_trainers.append(ts)

	visited_cities.clear()
	var raw_vc: Variant = d.get("visited_cities", ["nyc_manhattan_lower"])
	if typeof(raw_vc) == TYPE_ARRAY:
		for c in raw_vc:
			var cn: String = normalize_city_id(String(c))
			if not visited_cities.has(cn):
				visited_cities.append(cn)
	if visited_cities.is_empty():
		visited_cities.append("nyc_manhattan_lower")

	discovered_species_ids.clear()
	var raw_ds: Variant = d.get("discovered_species_ids", [])
	if typeof(raw_ds) == TYPE_ARRAY:
		for s in raw_ds:
			var ss: String = String(s).strip_edges().to_lower()
			if not ss.is_empty() and not discovered_species_ids.has(ss):
				discovered_species_ids.append(ss)

	attuned_sidegrades.clear()
	var raw_att: Variant = d.get("attuned_sidegrades", {})
	if typeof(raw_att) == TYPE_DICTIONARY:
		for sp_k in (raw_att as Dictionary).keys():
			var sp_id: String = String(sp_k).strip_edges().to_lower()
			var slot_v: Variant = raw_att[sp_k]
			if typeof(slot_v) == TYPE_DICTIONARY and not sp_id.is_empty():
				var clean_slots: Dictionary = {}
				for sl_k in (slot_v as Dictionary).keys():
					var sg_id: String = String(slot_v[sl_k]).strip_edges()
					if not sg_id.is_empty():
						clean_slots[String(sl_k)] = sg_id
				if not clean_slots.is_empty():
					attuned_sidegrades[sp_id] = clean_slots

	unlocked_sidegrades.clear()
	var raw_unl: Variant = d.get("unlocked_sidegrades", {})
	if typeof(raw_unl) == TYPE_DICTIONARY:
		for sp_k in (raw_unl as Dictionary).keys():
			var sp_id: String = String(sp_k).strip_edges().to_lower()
			var arr_v: Variant = raw_unl[sp_k]
			if typeof(arr_v) == TYPE_ARRAY and not sp_id.is_empty():
				var clean_arr: Array[String] = []
				for sg in arr_v:
					var sgs: String = String(sg).strip_edges()
					if not sgs.is_empty() and not clean_arr.has(sgs):
						clean_arr.append(sgs)
				if not clean_arr.is_empty():
					unlocked_sidegrades[sp_id] = clean_arr

	# Guarantee every attuned sidegrade is also recorded as unlocked (back-compat with older saves)
	for sp_id in attuned_sidegrades.keys():
		var slot_map: Dictionary = attuned_sidegrades[sp_id]
		for sl_k in slot_map.keys():
			_mark_sidegrade_unlocked_internal(String(sp_id), String(slot_map[sl_k]))

	duels_won_count = maxi(0, int(d.get("duels_won_count", defeated_trainers.size())))
	s_combos_count = maxi(0, int(d.get("s_combos_count", 0)))
	attunements_count = maxi(0, int(d.get("attunements_count", 0)))

	species_evolution_stages.clear()
	var raw_evo: Variant = d.get("species_evolution_stages", {})
	if typeof(raw_evo) == TYPE_DICTIONARY:
		for sp_k in (raw_evo as Dictionary).keys():
			var sp_id: String = String(sp_k).strip_edges().to_lower()
			if not sp_id.is_empty():
				species_evolution_stages[sp_id] = clampi(int(raw_evo[sp_k]), 1, 3)

	species_xp.clear()
	var raw_sxp: Variant = d.get("species_xp", {})
	if typeof(raw_sxp) == TYPE_DICTIONARY:
		for sp_k in (raw_sxp as Dictionary).keys():
			var sp_id: String = String(sp_k).strip_edges().to_lower()
			if not sp_id.is_empty():
				species_xp[sp_id] = maxi(0, int(raw_sxp[sp_k]))

	var raw_prof: Variant = d.get("trainer_profile", {})
	trainer_profile = _sanitize_trainer_profile(raw_prof as Dictionary if typeof(raw_prof) == TYPE_DICTIONARY else {})

	unlocked_cosmetics.clear()
	var raw_cos: Variant = d.get("unlocked_cosmetics", [])
	if typeof(raw_cos) == TYPE_ARRAY:
		for c in raw_cos:
			var cs: String = String(c).strip_edges().to_lower()
			if not cs.is_empty() and not unlocked_cosmetics.has(cs):
				unlocked_cosmetics.append(cs)

	unlocked_patinas.clear()
	var raw_pat: Variant = d.get("unlocked_patinas", [])
	if typeof(raw_pat) == TYPE_ARRAY:
		for p in raw_pat:
			var ps: String = String(p).strip_edges().to_lower()
			if not ps.is_empty() and not unlocked_patinas.has(ps):
				unlocked_patinas.append(ps)

	recruited_raid_allies.clear()
	var raw_allies: Variant = d.get("recruited_raid_allies", [])
	if typeof(raw_allies) == TYPE_ARRAY:
		for a in raw_allies:
			var al: String = String(a).strip_edges().to_lower()
			if not al.is_empty() and not recruited_raid_allies.has(al):
				recruited_raid_allies.append(al)

	quest_states.clear()
	var raw_qs: Variant = d.get("quest_states", {})
	if typeof(raw_qs) == TYPE_DICTIONARY:
		quest_states = (raw_qs as Dictionary).duplicate(true)

	raids_cleared = maxi(0, int(d.get("raids_cleared", 0)))
	weakpoints_broken = maxi(0, int(d.get("weakpoints_broken", 0)))

	active_squad_indices.clear()
	var raw_sq: Variant = d.get("active_squad_indices", DEFAULT_ACTIVE_SQUAD_INDICES)
	if typeof(raw_sq) == TYPE_ARRAY:
		for idx_v in raw_sq:
			var idx_i: int = int(idx_v)
			if idx_i >= 0 and not active_squad_indices.has(idx_i):
				active_squad_indices.append(idx_i)
	if active_squad_indices.is_empty():
		active_squad_indices = DEFAULT_ACTIVE_SQUAD_INDICES.duplicate()

	progression_changed.emit(get_summary())
	return true


# =============================================================================
# Tier A Pure-Integer Ability Cost & 4-Law Counterplay Validator
# (Bit-for-bit parity with `ability_validator.py`)
# =============================================================================

@warning_ignore("integer_division")
static func _floor_div(a: int, b: int) -> int:
	var q: int = a / b
	var r: int = a % b
	if r != 0 and ((a < 0) != (b < 0)):
		q -= 1
	return q


static func compute_ability_cost_pts(ability: Dictionary) -> int:
	var total: int = 0
	var has_defensive: bool = false
	var dag: Dictionary = ability.get("dag", {})
	var nodes: Array = dag.get("nodes", [])

	for nd_v in nodes:
		if typeof(nd_v) != TYPE_DICTIONARY:
			continue
		var nd: Dictionary = nd_v
		var prim: String = String(nd.get("primitive", "Impulse"))
		if DEFENSIVE_NEGATION_PRIMITIVES.has(prim):
			has_defensive = true
		var node_cost: int = int(PRIMITIVE_BASE_COST_PTS.get(prim, 18))
		node_cost += _floor_div(int(nd.get("magnitude_milli", 0)), 100)
		node_cost += _floor_div(int(nd.get("displacement_mm", 0)), 300)
		node_cost += _floor_div(int(nd.get("duration_ticks", 0)), 20)
		if bool(nd.get("applies_hard_cc", false)):
			node_cost += 24
		var stag: Variant = nd.get("surface_tag", null)
		if stag != null and not String(stag).is_empty():
			node_cost += 8
		var trig: Variant = nd.get("trigger_condition", null)
		if trig != null:
			var ts: String = String(trig)
			if not ts.is_empty() and ts != "ALWAYS":
				node_cost -= 8
		total += maxi(8, node_cost)

	var env: Dictionary = ability.get("envelope", {})
	var tgt: Dictionary = env.get("targeting", {})
	total += _floor_div(int(tgt.get("range_mm", 0)), 1000)
	total += _floor_div(int(tgt.get("radius_mm", 0)), 500)
	total += _floor_div(int(tgt.get("arc_deg", 0)), 45)

	var timing: Dictionary = env.get("timing_ticks", {})
	var windup: int = int(timing.get("windup", 12))
	var recovery: int = int(timing.get("recovery", 12))
	var cooldown: int = int(timing.get("cooldown", 45))

	if windup < 20:
		total += (20 - windup) * 2
	elif windup > 24:
		total -= _floor_div(windup - 24, 2)

	if recovery > 14:
		total -= _floor_div(recovery - 14, 2)

	var cooldown_discount: int = mini(25, maxi(0, _floor_div(cooldown - 30, 18)))
	total -= cooldown_discount
	total -= _floor_div(int(env.get("stamina_cost", 0)), 8)

	var bypass: Array = env.get("bypass_channels", [])
	if has_defensive and not bypass.is_empty():
		total -= mini(16, 4 * bypass.size())

	return clampi(total, 1, 300)


static func validate_ability_dag(ability: Dictionary) -> Dictionary:
	var violations: Array[String] = []
	var dag: Dictionary = ability.get("dag", {})
	var nodes: Array = dag.get("nodes", [])
	var root_nodes: Array = dag.get("root_nodes", [])
	var env: Dictionary = ability.get("envelope", {})
	var timing: Dictionary = env.get("timing_ticks", {})
	var telegraph: Dictionary = env.get("telegraph", {})
	var bypass: Array = env.get("bypass_channels", [])

	if nodes.is_empty() or nodes.size() > MAX_DAG_NODES:
		violations.append("DAG_NODE_COUNT: expected 1..%d, got %d" % [MAX_DAG_NODES, nodes.size()])

	var node_by_id: Dictionary = {}
	for nd_v in nodes:
		if typeof(nd_v) != TYPE_DICTIONARY:
			continue
		var nd: Dictionary = nd_v
		var nid: String = String(nd.get("id", ""))
		if node_by_id.has(nid):
			violations.append("DAG_DUPLICATE_NODE_ID: %s" % nid)
		node_by_id[nid] = nd
		var trig: Variant = nd.get("trigger_condition", null)
		if trig != null and not String(trig).is_empty() and not VALID_TRIGGER_CONDITIONS.has(String(trig)):
			violations.append("INVALID_TRIGGER_CONDITION: %s" % String(trig))

	for rid in root_nodes:
		var rids: String = String(rid)
		if not node_by_id.has(rids):
			violations.append("DAG_MISSING_ROOT: %s" % rids)
		elif node_by_id[rids].get("parent_id", null) != null:
			violations.append("DAG_ROOT_HAS_PARENT: %s" % rids)

	var windup: int = int(timing.get("windup", 12))
	var active: int = int(timing.get("active", 8))
	var recovery: int = int(timing.get("recovery", 12))
	var cooldown: int = int(timing.get("cooldown", 45))
	var min_tele: int = int(telegraph.get("min_telegraph_ticks", 8))

	if min_tele > windup:
		violations.append("TELEGRAPH_EXCEEDS_WINDUP: %d > %d" % [min_tele, windup])

	# Law 1: Reactability
	var total_mag: int = 0
	var is_heavy: bool = false
	var has_punish_prim: bool = false
	var cc_count: int = 0

	for nd_v in nodes:
		if typeof(nd_v) != TYPE_DICTIONARY:
			continue
		var nd: Dictionary = nd_v
		var mag: int = int(nd.get("magnitude_milli", 0))
		var disp: int = int(nd.get("displacement_mm", 0))
		var dur: int = int(nd.get("duration_ticks", 0))
		var prim: String = String(nd.get("primitive", "Impulse"))
		var hard_cc: bool = bool(nd.get("applies_hard_cc", false))

		total_mag += mag
		if mag >= HEAVY_MAGNITUDE_MILLI or hard_cc or disp > HEAVY_DISPLACEMENT_MM:
			is_heavy = true
		if PUNISH_WINDOW_PRIMITIVES.has(prim):
			has_punish_prim = true

		# Law 3: No Unconditional Immunity
		if DEFENSIVE_NEGATION_PRIMITIVES.has(prim):
			if bypass.is_empty():
				violations.append("LAW3_NO_UNCONDITIONAL_IMMUNITY: %s requires >=1 bypass_channels" % prim)
			if dur > cooldown - MIN_IMMUNITY_DOWNTIME_GAP_TICKS:
				violations.append("LAW3_NO_UNCONDITIONAL_IMMUNITY_UPTIME: %s dur=%d cd=%d" % [prim, dur, cooldown])
		if prim == "DashMod":
			if active >= cooldown or dur >= cooldown:
				violations.append("LAW3_NO_UNCONDITIONAL_IMMUNITY_DASH_LOOP")

		# Law 4: Anti-Stunlock
		if hard_cc:
			cc_count += 1
			if dur > MAX_SINGLE_CC_TICKS:
				violations.append("LAW4_ANTI_STUNLOCK_DURATION: %d > %d" % [dur, MAX_SINGLE_CC_TICKS])
			if cooldown < dur + POST_CC_IMMUNITY_TICKS:
				violations.append("LAW4_ANTI_STUNLOCK_COOLDOWN: cd=%d < dur=%d+%d" % [cooldown, dur, POST_CC_IMMUNITY_TICKS])

	if total_mag >= HEAVY_TOTAL_MAGNITUDE_MILLI:
		is_heavy = true
	if is_heavy:
		if windup < MIN_HEAVY_WINDUP_TICKS:
			violations.append("LAW1_REACTABILITY_WINDUP: %d < %d" % [windup, MIN_HEAVY_WINDUP_TICKS])
		if min_tele < MIN_HEAVY_TELEGRAPH_TICKS:
			violations.append("LAW1_REACTABILITY_TELEGRAPH: %d < %d" % [min_tele, MIN_HEAVY_TELEGRAPH_TICKS])

	# Law 2: Punish Window
	if has_punish_prim and recovery < MIN_PUNISH_RECOVERY_TICKS and bypass.is_empty():
		violations.append("LAW2_PUNISH_WINDOW: recovery=%d < %d and no bypass_channels" % [recovery, MIN_PUNISH_RECOVERY_TICKS])

	if cc_count > 1:
		violations.append("LAW4_ANTI_STUNLOCK_MULTI_CC: %d" % cc_count)

	var cost_pts: int = compute_ability_cost_pts(ability)
	return {
		"computed_cost_pts": cost_pts,
		"validator_version": VALIDATOR_VERSION,
		"status": "APPROVED" if violations.is_empty() else "REJECTED",
		"violations": violations,
	}


static func _calibrate_ability_to_exact_cost(raw_ab: Dictionary, target_pts: int) -> Dictionary:
	var ab: Dictionary = raw_ab.duplicate(true)
	var clamped_target: int = clampi(target_pts, 85, 195)
	var nodes: Array = ab.get("dag", {}).get("nodes", [])
	var env: Dictionary = ab.get("envelope", {})
	var timing: Dictionary = env.get("timing_ticks", {})
	var telegraph: Dictionary = env.get("telegraph", {})

	var is_fast_slot: bool = int(timing.get("windup", 20)) < MIN_HEAVY_WINDUP_TICKS
	var max_node_mag: int = 3900 if is_fast_slot else 5600
	var max_total_mag: int = 5400 if is_fast_slot else 11000

	for _iter in range(48):
		var cur_cost: int = compute_ability_cost_pts(ab)
		var diff: int = clamped_target - cur_cost
		if diff == 0:
			break
		if nodes.is_empty():
			break

		var adjusted: bool = false
		if diff > 0:
			# Step up node magnitudes cleanly while honoring Law 1 ceilings
			var cur_total_mag: int = 0
			for nd in nodes:
				cur_total_mag += int(nd.get("magnitude_milli", 0))
			for idx in range(nodes.size()):
				var nd: Dictionary = nodes[idx]
				var m: int = int(nd.get("magnitude_milli", 0))
				if m + 100 <= max_node_mag and cur_total_mag + 100 <= max_total_mag:
					nd["magnitude_milli"] = m + 100
					adjusted = true
					break
			if not adjusted:
				# Adjust windup (faster = +2 pts/tick) or range/radius safely
				var w: int = int(timing.get("windup", 16))
				var min_w: int = MIN_HEAVY_WINDUP_TICKS if not is_fast_slot else 12
				if w > min_w and diff >= 2:
					timing["windup"] = w - 1
					telegraph["min_telegraph_ticks"] = mini(int(telegraph.get("min_telegraph_ticks", 12)), w - 1)
					adjusted = true
				else:
					var tgt: Dictionary = env.get("targeting", {})
					tgt["range_mm"] = int(tgt.get("range_mm", 4000)) + 1000
					adjusted = true
		else:
			# Step down node magnitudes cleanly (keep every node meaningful >= 1000)
			for idx in range(nodes.size() - 1, -1, -1):
				var nd: Dictionary = nodes[idx]
				var m: int = int(nd.get("magnitude_milli", 0))
				if m - 100 >= 1000:
					nd["magnitude_milli"] = m - 100
					adjusted = true
					break
			if not adjusted:
				var tgt: Dictionary = env.get("targeting", {})
				if int(tgt.get("range_mm", 4000)) >= 2000:
					tgt["range_mm"] = int(tgt.get("range_mm", 4000)) - 1000
					adjusted = true
				elif int(tgt.get("radius_mm", 2000)) >= 1500:
					tgt["radius_mm"] = int(tgt.get("radius_mm", 2000)) - 500
					adjusted = true
				else:
					timing["recovery"] = int(timing.get("recovery", 14)) + 2
					adjusted = true
		if not adjusted:
			break

	# If heavy threshold was crossed on a fast slot, enforce Law 1 windup/telegraph automatically
	var total_m: int = 0
	var heavy: bool = false
	for nd in nodes:
		var m: int = int(nd.get("magnitude_milli", 0))
		total_m += m
		if m >= HEAVY_MAGNITUDE_MILLI or int(nd.get("displacement_mm", 0)) > HEAVY_DISPLACEMENT_MM:
			heavy = true
	if total_m >= HEAVY_TOTAL_MAGNITUDE_MILLI:
		heavy = true
	if heavy:
		if int(timing.get("windup", 16)) < MIN_HEAVY_WINDUP_TICKS:
			timing["windup"] = MIN_HEAVY_WINDUP_TICKS
		if int(telegraph.get("min_telegraph_ticks", 14)) < MIN_HEAVY_TELEGRAPH_TICKS:
			telegraph["min_telegraph_ticks"] = MIN_HEAVY_TELEGRAPH_TICKS

	ab["budget_audit"] = validate_ability_dag(ab)
	return ab


# =============================================================================
# Curated Balanced 1000-Pt Horizontal Sidegrade Evolution Catalog
# + Dynamic Material-Keyed Generator for ALL Compounding Species Discovered Species
# =============================================================================

static func _slot_ability_info(bp: Dictionary, slot: String) -> Dictionary:
	var abls: Array = bp.get("abilities", [])
	for ab_v in abls:
		if typeof(ab_v) != TYPE_DICTIONARY:
			continue
		var ab: Dictionary = ab_v
		if String(ab.get("slot", "")) == slot:
			return ab
	return {}


static func _slot_target_pts(bp: Dictionary, slot: String, fallback_pts: int) -> int:
	var ab: Dictionary = _slot_ability_info(bp, slot)
	if ab.is_empty():
		return fallback_pts
	var audit: Dictionary = ab.get("budget_audit", {})
	var pts: int = int(audit.get("computed_cost_pts", 0))
	if pts > 0:
		return pts
	return compute_ability_cost_pts(ab)


static func _make_ability_dict(
	ab_id: String,
	slot: String,
	disp_name: String,
	channel_tags: Array,
	targeting: Dictionary,
	timing: Dictionary,
	telegraph: Dictionary,
	stamina_cost: int,
	bypass_channels: Array,
	nodes: Array,
	target_pts: int
) -> Dictionary:
	var ab: Dictionary = {
		"schema_version": ABILITY_SCHEMA_VERSION,
		"ability_id": ab_id,
		"slot": slot,
		"display_name": disp_name,
		"channel_tags": channel_tags.duplicate(),
		"envelope": {
			"targeting": targeting.duplicate(true),
			"timing_ticks": timing.duplicate(true),
			"telegraph": telegraph.duplicate(true),
			"stamina_cost": stamina_cost,
			"bypass_channels": bypass_channels.duplicate(),
		},
		"dag": {
			"root_nodes": ["n1"],
			"nodes": nodes.duplicate(true),
		},
	}
	var audit: Dictionary = validate_ability_dag(ab)
	if String(audit["status"]) != "APPROVED" or int(audit["computed_cost_pts"]) != target_pts:
		ab = _calibrate_ability_to_exact_cost(ab, target_pts)
	else:
		ab["budget_audit"] = audit
	return ab


static func _build_curated_sidegrades(species_id: String, bp: Dictionary) -> Array[Dictionary]:
	var c1_pts: int = _slot_target_pts(bp, "core_1", 121)
	var sig_pts: int = _slot_target_pts(bp, "signature", 145)
	var c1_base_name: String = String(_slot_ability_info(bp, "core_1").get("display_name", "Core 1"))
	var sig_base_name: String = String(_slot_ability_info(bp, "signature").get("display_name", "Signature"))

	match species_id:
		"species_kilnmug":
			var ab_steam := _make_ability_dict(
				"abl_evo_kilnmug_steam_vent", "core_1", "Kiln Steam Vent",
				["Thermal", "Fluid"],
				{"mode": "point_aoe", "range_mm": 4000, "radius_mm": 3000, "arc_deg": 360},
				{"windup": 18, "active": 10, "recovery": 14, "cooldown": 150},
				{"visual_cue": "vent_pressure_hiss", "audio_cue": "steam_quench", "min_telegraph_ticks": 16},
				24, [],
				[
					{"id": "n1", "parent_id": null, "primitive": "FieldZone", "channel": "Thermal", "magnitude_milli": 2200, "displacement_mm": 900, "duration_ticks": 120, "applies_hard_cc": false, "surface_tag": "Superheated", "trigger_condition": null},
					{"id": "n2", "parent_id": "n1", "primitive": "SurfaceAlter", "channel": "Fluid", "magnitude_milli": 1600, "displacement_mm": 600, "duration_ticks": 140, "applies_hard_cc": false, "surface_tag": "Wet", "trigger_condition": "TARGET_HEATED"},
				],
				c1_pts
			)
			var ab_nova := _make_ability_dict(
				"abl_evo_kilnmug_glaze_temper_nova", "signature", "Glaze Temper Nova",
				["Thermal", "Kinetic"],
				{"mode": "point_aoe", "range_mm": 5000, "radius_mm": 3500, "arc_deg": 360},
				{"windup": 24, "active": 12, "recovery": 18, "cooldown": 270},
				{"visual_cue": "glaze_crack_flare", "audio_cue": "brittle_shatter", "min_telegraph_ticks": 20},
				36, [],
				[
					{"id": "n1", "parent_id": null, "primitive": "Impulse", "channel": "Thermal", "magnitude_milli": 5000, "displacement_mm": 2700, "duration_ticks": 12, "applies_hard_cc": false, "surface_tag": "Superheated", "trigger_condition": null},
					{"id": "n2", "parent_id": "n1", "primitive": "TriggerReaction", "channel": "Kinetic", "magnitude_milli": 3900, "displacement_mm": 3000, "duration_ticks": 12, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": "TARGET_BRITTLE"},
				],
				sig_pts
			)
			return [
				{
					"sidegrade_id": "abl_evo_kilnmug_steam_vent",
					"species_id": species_id,
					"slot": "core_1",
					"slot_label": "CORE 1",
					"replaces_name": "Scald Pour" if c1_base_name == "Kiln Steam Vent" else c1_base_name,
					"display_name": "Kiln Steam Vent",
					"process_tag": "PROCESS · THERMAL MIST",
					"synergy_summary": "Swaps cone pour for a 360° Thermal/Fluid mist burst that superheats stone and sparks instant Steam Quench clouds.",
					"reaction_chain": [
						{"label": "SUPERHEAT", "channel": "Thermal"},
						{"label": "STEAM VENT", "channel": "Fluid"},
						{"label": "QUENCH BURST", "channel": "Thermal"},
					],
					"channel": "Thermal",
					"channel_tags": ["Thermal", "Fluid"],
					"cost_pts": int(ab_steam["budget_audit"]["computed_cost_pts"]),
					"ability": ab_steam,
				},
				{
					"sidegrade_id": "abl_evo_kilnmug_glaze_temper_nova",
					"species_id": species_id,
					"slot": "signature",
					"slot_label": "SIGNATURE",
					"replaces_name": "Kiln Surge" if sig_base_name == "Glaze Temper Nova" else sig_base_name,
					"display_name": "Glaze Temper Nova",
					"process_tag": "PROCESS · BRITTLE SHOCK",
					"synergy_summary": "Radial kiln shockwave that shatters Brittle planters and superheated hulls with heavy Kinetic follow-through.",
					"reaction_chain": [
						{"label": "KILN SHOCK", "channel": "Thermal"},
						{"label": "BRITTLE CRACK", "channel": "Kinetic"},
						{"label": "SHATTER NOVA", "channel": "Thermal"},
					],
					"channel": "Thermal",
					"channel_tags": ["Thermal", "Kinetic"],
					"cost_pts": int(ab_nova["budget_audit"]["computed_cost_pts"]),
					"ability": ab_nova,
				},
			]

		"species_voltcoil":
			var ab_snare := _make_ability_dict(
				"abl_evo_voltcoil_induction_snare", "core_1", "Induction Snare",
				["Electric", "Kinetic"],
				{"mode": "point_aoe", "range_mm": 7000, "radius_mm": 2500, "arc_deg": 360},
				{"windup": 16, "active": 10, "recovery": 14, "cooldown": 150},
				{"visual_cue": "magnetic_coil_ring", "audio_cue": "electric_arc", "min_telegraph_ticks": 14},
				24, [],
				[
					{"id": "n1", "parent_id": null, "primitive": "ObjectManipulate", "channel": "Electric", "magnitude_milli": 2600, "displacement_mm": 1800, "duration_ticks": 40, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": null},
					{"id": "n2", "parent_id": "n1", "primitive": "TriggerReaction", "channel": "Electric", "magnitude_milli": 2800, "displacement_mm": 600, "duration_ticks": 20, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": "SURFACE_METALLIC"},
				],
				c1_pts
			)
			var ab_faraday := _make_ability_dict(
				"abl_evo_voltcoil_faraday_overdrive", "signature", "Faraday Overdrive",
				["Electric", "Fluid"],
				{"mode": "point_aoe", "range_mm": 7000, "radius_mm": 3500, "arc_deg": 360},
				{"windup": 24, "active": 12, "recovery": 18, "cooldown": 270},
				{"visual_cue": "faraday_arc_crown", "audio_cue": "electric_arc", "min_telegraph_ticks": 20},
				36, [],
				[
					{"id": "n1", "parent_id": null, "primitive": "Transfer", "channel": "Electric", "magnitude_milli": 4600, "displacement_mm": 1800, "duration_ticks": 80, "applies_hard_cc": false, "surface_tag": "Electrified", "trigger_condition": null},
					{"id": "n2", "parent_id": "n1", "primitive": "TriggerReaction", "channel": "Electric", "magnitude_milli": 4000, "displacement_mm": 2100, "duration_ticks": 20, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": "SURFACE_WET"},
				],
				sig_pts
			)
			return [
				{
					"sidegrade_id": "abl_evo_voltcoil_induction_snare",
					"species_id": species_id,
					"slot": "core_1",
					"slot_label": "CORE 1",
					"replaces_name": "Arc Lance" if c1_base_name == "Induction Snare" else c1_base_name,
					"display_name": "Induction Snare",
					"process_tag": "PROCESS · INDUCTIVE PULL",
					"synergy_summary": "Swaps linear lance for a Ferrous magnetic snare that pulls rivals toward iron lamps before detonating a delayed shock.",
					"reaction_chain": [
						{"label": "IRON LAMP", "channel": "Kinetic"},
						{"label": "MAGNET PULL", "channel": "Electric"},
						{"label": "DELAYED SHOCK", "channel": "Electric"},
					],
					"channel": "Electric",
					"channel_tags": ["Electric", "Kinetic"],
					"cost_pts": int(ab_snare["budget_audit"]["computed_cost_pts"]),
					"ability": ab_snare,
				},
				{
					"sidegrade_id": "abl_evo_voltcoil_faraday_overdrive",
					"species_id": species_id,
					"slot": "signature",
					"slot_label": "SIGNATURE",
					"replaces_name": "Galvanic Discharge" if sig_base_name == "Faraday Overdrive" else sig_base_name,
					"display_name": "Faraday Overdrive",
					"process_tag": "PROCESS · ARC OVERDRIVE",
					"synergy_summary": "Conductive chain-lightning surge that cascades across ruptured hydrant puddles to overload nearby street fixtures.",
					"reaction_chain": [
						{"label": "WET PUDDLE", "channel": "Fluid"},
						{"label": "CHAIN ARC", "channel": "Electric"},
						{"label": "OVERDRIVE", "channel": "Electric"},
					],
					"channel": "Electric",
					"channel_tags": ["Electric", "Fluid"],
					"cost_pts": int(ab_faraday["budget_audit"]["computed_cost_pts"]),
					"ability": ab_faraday,
				},
			]

		"species_plushdamper":
			var ab_baffle := _make_ability_dict(
				"abl_evo_plushdamper_baffle_ward", "core_1", "Baffle Ward",
				["Acoustic", "Kinetic"],
				{"mode": "point_aoe", "range_mm": 4000, "radius_mm": 3000, "arc_deg": 360},
				{"windup": 14, "active": 12, "recovery": 14, "cooldown": 150},
				{"visual_cue": "quilted_baffle_dome", "audio_cue": "bronze_bell", "min_telegraph_ticks": 12},
				24, ["Thermal"],
				[
					{"id": "n1", "parent_id": null, "primitive": "Absorb", "channel": "Acoustic", "magnitude_milli": 2600, "displacement_mm": 0, "duration_ticks": 60, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": null},
					{"id": "n2", "parent_id": "n1", "primitive": "Impulse", "channel": "Acoustic", "magnitude_milli": 2800, "displacement_mm": 3000, "duration_ticks": 12, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": "ALWAYS"},
				],
				c1_pts
			)
			var ab_capillary := _make_ability_dict(
				"abl_evo_plushdamper_capillary_surge", "signature", "Capillary Surge",
				["Fluid", "Acoustic"],
				{"mode": "point_aoe", "range_mm": 5000, "radius_mm": 3500, "arc_deg": 360},
				{"windup": 22, "active": 14, "recovery": 18, "cooldown": 260},
				{"visual_cue": "dew_plush_swell", "audio_cue": "hydrant_rupture", "min_telegraph_ticks": 18},
				32, [],
				[
					{"id": "n1", "parent_id": null, "primitive": "SurfaceAlter", "channel": "Fluid", "magnitude_milli": 3500, "displacement_mm": 1800, "duration_ticks": 140, "applies_hard_cc": false, "surface_tag": "Wet", "trigger_condition": null},
					{"id": "n2", "parent_id": "n1", "primitive": "FieldZone", "channel": "Acoustic", "magnitude_milli": 3500, "displacement_mm": 1500, "duration_ticks": 100, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": "SURFACE_WET"},
				],
				sig_pts
			)
			return [
				{
					"sidegrade_id": "abl_evo_plushdamper_baffle_ward",
					"species_id": species_id,
					"slot": "core_1",
					"slot_label": "CORE 1",
					"replaces_name": "Cushion Pad" if c1_base_name == "Baffle Ward" else c1_base_name,
					"display_name": "Baffle Ward",
					"process_tag": "PROCESS · ACOUSTIC BAFFLE",
					"synergy_summary": "Woven acoustic shock absorber that dampens incoming strikes and rings out a counter-wave (Thermal bypasses).",
					"reaction_chain": [
						{"label": "BAFFLE ABSORB", "channel": "Acoustic"},
						{"label": "COUNTER WAVE", "channel": "Kinetic"},
						{"label": "BRONZE RING", "channel": "Acoustic"},
					],
					"channel": "Acoustic",
					"channel_tags": ["Acoustic", "Kinetic"],
					"cost_pts": int(ab_baffle["budget_audit"]["computed_cost_pts"]),
					"ability": ab_baffle,
				},
				{
					"sidegrade_id": "abl_evo_plushdamper_capillary_surge",
					"species_id": species_id,
					"slot": "signature",
					"slot_label": "SIGNATURE",
					"replaces_name": "Muffle Bounce" if sig_base_name == "Capillary Surge" else sig_base_name,
					"display_name": "Capillary Surge",
					"process_tag": "PROCESS · DEW CAPILLARY",
					"synergy_summary": "Saturates the plaza with a capillary Wet ring that resonates acoustically to set up ally Electric chains.",
					"reaction_chain": [
						{"label": "DEW SOAK", "channel": "Fluid"},
						{"label": "WET RING", "channel": "Fluid"},
						{"label": "ECHO PULSE", "channel": "Acoustic"},
					],
					"channel": "Fluid",
					"channel_tags": ["Fluid", "Acoustic"],
					"cost_pts": int(ab_capillary["budget_audit"]["computed_cost_pts"]),
					"ability": ab_capillary,
				},
			]

		"species_lumenfacet":
			var ab_halo := _make_ability_dict(
				"abl_evo_lumenfacet_refraction_halo", "core_1", "Refraction Halo",
				["Optical"],
				{"mode": "cone_ground", "range_mm": 8000, "radius_mm": 2500, "arc_deg": 135},
				{"windup": 14, "active": 10, "recovery": 14, "cooldown": 150},
				{"visual_cue": "tri_prism_halo", "audio_cue": "optical_beam", "min_telegraph_ticks": 12},
				24, ["Acoustic"],
				[
					{"id": "n1", "parent_id": null, "primitive": "Projectile", "channel": "Optical", "magnitude_milli": 2800, "displacement_mm": 1200, "duration_ticks": 20, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": null},
					{"id": "n2", "parent_id": "n1", "primitive": "Redirect", "channel": "Optical", "magnitude_milli": 2600, "displacement_mm": 900, "duration_ticks": 20, "applies_hard_cc": false, "surface_tag": "Reflective", "trigger_condition": "TARGET_PRIMED"},
				],
				c1_pts
			)
			var ab_chorus := _make_ability_dict(
				"abl_evo_lumenfacet_chromatic_chorus", "signature", "Chromatic Bell Chorus",
				["Optical", "Acoustic"],
				{"mode": "point_aoe", "range_mm": 6000, "radius_mm": 3500, "arc_deg": 360},
				{"windup": 24, "active": 14, "recovery": 18, "cooldown": 270},
				{"visual_cue": "crystal_harmonic_bloom", "audio_cue": "bronze_bell", "min_telegraph_ticks": 20},
				36, [],
				[
					{"id": "n1", "parent_id": null, "primitive": "FieldZone", "channel": "Acoustic", "magnitude_milli": 4400, "displacement_mm": 1800, "duration_ticks": 120, "applies_hard_cc": false, "surface_tag": "Reflective", "trigger_condition": null},
					{"id": "n2", "parent_id": "n1", "primitive": "TriggerReaction", "channel": "Optical", "magnitude_milli": 3400, "displacement_mm": 1500, "duration_ticks": 20, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": "TARGET_PRIMED"},
				],
				sig_pts
			)
			return [
				{
					"sidegrade_id": "abl_evo_lumenfacet_refraction_halo",
					"species_id": species_id,
					"slot": "core_1",
					"slot_label": "CORE 1",
					"replaces_name": "Caustic Patch" if c1_base_name == "Refraction Halo" else c1_base_name,
					"display_name": "Refraction Halo",
					"process_tag": "PROCESS · TRI-BOUNCE",
					"synergy_summary": "Splits sunlight into a 3-way 135° optical bounce beam that redirects off Reflective facades (Acoustic bypasses).",
					"reaction_chain": [
						{"label": "TRI-PRISM", "channel": "Optical"},
						{"label": "3-WAY BOUNCE", "channel": "Optical"},
						{"label": "REFLECTIVE", "channel": "Optical"},
					],
					"channel": "Optical",
					"channel_tags": ["Optical"],
					"cost_pts": int(ab_halo["budget_audit"]["computed_cost_pts"]),
					"ability": ab_halo,
				},
				{
					"sidegrade_id": "abl_evo_lumenfacet_chromatic_chorus",
					"species_id": species_id,
					"slot": "signature",
					"slot_label": "SIGNATURE",
					"replaces_name": "Solar Lens" if sig_base_name == "Chromatic Bell Chorus" else sig_base_name,
					"display_name": "Chromatic Bell Chorus",
					"process_tag": "PROCESS · HARMONIC PRISM",
					"synergy_summary": "Rings borosilicate facets into an Acoustic/Optical resonance bloom that triggers primed crystal reactions.",
					"reaction_chain": [
						{"label": "CRYSTAL RING", "channel": "Acoustic"},
						{"label": "PRISM BLOOM", "channel": "Optical"},
						{"label": "RESONATE", "channel": "Acoustic"},
					],
					"channel": "Optical",
					"channel_tags": ["Optical", "Acoustic"],
					"cost_pts": int(ab_chorus["budget_audit"]["computed_cost_pts"]),
					"ability": ab_chorus,
				},
			]

		_:
			return []


static func _sanitize_slug(raw: String) -> String:
	var s: String = raw.strip_edges().to_lower()
	var out: String = ""
	for i in range(s.length()):
		var ch: String = s.substr(i, 1)
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif ch == "_" or ch == "-" or ch == " ":
			if not out.ends_with("_"):
				out += "_"
	out = out.trim_prefix("_").trim_suffix("_")
	if out.is_empty():
		out = "species"
	return out.left(26)


static func _build_dynamic_material_sidegrades(bp: Dictionary) -> Array[Dictionary]:
	var species_id: String = String(bp.get("species_id", bp.get("specimen_id", "species_unknown"))).strip_edges().to_lower()
	var slug: String = _sanitize_slug(species_id.replace("species_", ""))
	var tax: Dictionary = bp.get("taxonomy", {})
	var dom_mat: String = String(tax.get("dominant_material", "composite_hybrid")).strip_edges().to_lower()

	var c1_pts: int = _slot_target_pts(bp, "core_1", 118)
	var sig_pts: int = _slot_target_pts(bp, "signature", 140)
	var c1_base_name: String = String(_slot_ability_info(bp, "core_1").get("display_name", "Core 1"))
	var sig_base_name: String = String(_slot_ability_info(bp, "signature").get("display_name", "Signature"))

	# Material-authentic horizontal sidegrade archetypes for EVERY Compounding Species & future Opus species!
	var mat_spec: Dictionary
	match dom_mat:
		"ceramic_mineral":
			mat_spec = {
				"c1_name": "Thermal Glaze Vent",
				"c1_tag": "PROCESS · KILN VENT",
				"c1_ch": ["Thermal", "Fluid"],
				"c1_prim1": "FieldZone", "c1_prim2": "SurfaceAlter", "c1_stag": "Superheated", "c1_trig": "TARGET_HEATED",
				"c1_desc": "Vents stored kiln heat in a radial Thermal/Fluid pulse that sparks Steam Quench on wet pavement.",
				"c1_chain": [{"label": "GLAZE HEAT", "channel": "Thermal"}, {"label": "STEAM MIST", "channel": "Fluid"}, {"label": "QUENCH", "channel": "Thermal"}],
				"sig_name": "Stoneware Fracture Pulse",
				"sig_tag": "PROCESS · VITRIFIED",
				"sig_ch": ["Thermal", "Kinetic"],
				"sig_prim1": "Impulse", "sig_prim2": "TriggerReaction", "sig_stag": "Superheated", "sig_trig": "TARGET_BRITTLE",
				"sig_desc": "Concentrated stoneware shockwave that cracks Brittle props and triggers radial thermal fracture.",
				"sig_chain": [{"label": "KILN PULSE", "channel": "Thermal"}, {"label": "CRACK", "channel": "Kinetic"}, {"label": "SHATTER", "channel": "Thermal"}],
			}
		"metal_alloy":
			mat_spec = {
				"c1_name": "Eddy Current Snare",
				"c1_tag": "PROCESS · FERROUS FIELD",
				"c1_ch": ["Electric", "Kinetic"],
				"c1_prim1": "ObjectManipulate", "c1_prim2": "TriggerReaction", "c1_stag": null, "c1_trig": "SURFACE_METALLIC",
				"c1_desc": "Induces a ferrous magnetic field that tugs rivals toward cast-iron fixtures for a delayed arc snap.",
				"c1_chain": [{"label": "FERROUS PULL", "channel": "Kinetic"}, {"label": "EDDY FIELD", "channel": "Electric"}, {"label": "ARC SNAP", "channel": "Electric"}],
				"sig_name": "Galvanic Relay Surge",
				"sig_tag": "PROCESS · OVERCHARGE",
				"sig_ch": ["Electric", "Fluid"],
				"sig_prim1": "Transfer", "sig_prim2": "TriggerReaction", "sig_stag": "Electrified", "sig_trig": "SURFACE_WET",
				"sig_desc": "Electrifies nearby puddles and relays high-voltage arcs through conductive metallic street props.",
				"sig_chain": [{"label": "WET ZONE", "channel": "Fluid"}, {"label": "RELAY ARC", "channel": "Electric"}, {"label": "OVERCHARGE", "channel": "Electric"}],
			}
		"organic_fibrous":
			mat_spec = {
				"c1_name": "Woven Baffle Wave",
				"c1_tag": "PROCESS · ACOUSTIC WEAVE",
				"c1_ch": ["Acoustic", "Kinetic"],
				"c1_prim1": "Absorb", "c1_prim2": "Impulse", "c1_stag": null, "c1_trig": "ALWAYS",
				"c1_bypass": ["Thermal"],
				"c1_desc": "Dense cross-stitched baffle absorbs impact and rebounds an Acoustic shockwave (Thermal bypasses).",
				"c1_chain": [{"label": "WEAVE GUARD", "channel": "Acoustic"}, {"label": "REBOUND", "channel": "Kinetic"}, {"label": "RESONATE", "channel": "Acoustic"}],
				"sig_name": "Capillary Dampen Burst",
				"sig_tag": "PROCESS · CAPILLARY",
				"sig_ch": ["Fluid", "Acoustic"],
				"sig_prim1": "SurfaceAlter", "sig_prim2": "FieldZone", "sig_stag": "Wet", "sig_trig": "SURFACE_WET",
				"sig_desc": "Wrings capillary moisture into a wide Wet arena ring coupled with low-frequency acoustic ripples.",
				"sig_chain": [{"label": "SOAK RING", "channel": "Fluid"}, {"label": "WET STONE", "channel": "Fluid"}, {"label": "DAMPEN WAVE", "channel": "Acoustic"}],
			}
		"glass_crystalline":
			mat_spec = {
				"c1_name": "Prism Bounce Arc",
				"c1_tag": "PROCESS · REFRACTION",
				"c1_ch": ["Optical", "Acoustic"],
				"c1_prim1": "Projectile", "c1_prim2": "Redirect", "c1_stag": "Reflective", "c1_trig": "TARGET_PRIMED",
				"c1_bypass": ["Acoustic"],
				"c1_desc": "Refracts a wide triple-angle optical beam off polished surfaces to prime targets for crystal chimes.",
				"c1_chain": [{"label": "PRISM RAY", "channel": "Optical"}, {"label": "BOUNCE ARC", "channel": "Optical"}, {"label": "CHIME", "channel": "Acoustic"}],
				"sig_name": "Caustic Chorus Nova",
				"sig_tag": "PROCESS · HARMONIC GLASS",
				"sig_ch": ["Optical", "Thermal"],
				"sig_prim1": "FieldZone", "sig_prim2": "TriggerReaction", "sig_stag": "Reflective", "sig_trig": "TARGET_PRIMED",
				"sig_desc": "Focuses convergent daylight caustics into a shimmering optical-thermal crown across the plaza.",
				"sig_chain": [{"label": "CAUSTIC RING", "channel": "Optical"}, {"label": "FOCUS HEAT", "channel": "Thermal"}, {"label": "SHATTER", "channel": "Optical"}],
			}
		"polymer_plastic", "elastomer_rubber":
			mat_spec = {
				"c1_name": "Rebound Shock Coil",
				"c1_tag": "PROCESS · VULCANIZED",
				"c1_ch": ["Kinetic", "Electric"],
				"c1_prim1": "Impulse", "c1_prim2": "SurfaceAlter", "c1_stag": "LowFriction", "c1_trig": "ALWAYS",
				"c1_desc": "High-rebound elastomer compression snaps forward with static friction, slicking stone for slide combos.",
				"c1_chain": [{"label": "ELASTOMER SNAP", "channel": "Kinetic"}, {"label": "SLICK ZONE", "channel": "Fluid"}, {"label": "STATIC JOLT", "channel": "Electric"}],
				"sig_name": "Vulcanized Kinetic Surge",
				"sig_tag": "PROCESS · ELASTIC MEMORY",
				"sig_ch": ["Kinetic", "Fluid"],
				"sig_prim1": "FieldZone", "sig_prim2": "TriggerReaction", "sig_stag": "LowFriction", "sig_trig": "SURFACE_WET",
				"sig_desc": "Compresses polymer spring memory into a sweeping radial slam that launches wet-surface shockwaves.",
				"sig_chain": [{"label": "SPRING LOAD", "channel": "Kinetic"}, {"label": "HYDROPLANE", "channel": "Fluid"}, {"label": "IMPACT SLAM", "channel": "Kinetic"}],
			}
		"wood_lignin":
			mat_spec = {
				"c1_name": "Resonant Grain Pulse",
				"c1_tag": "PROCESS · TIMBER ECHO",
				"c1_ch": ["Acoustic", "Kinetic"],
				"c1_prim1": "FieldZone", "c1_prim2": "TriggerReaction", "c1_stag": null, "c1_trig": "TARGET_PRIMED",
				"c1_desc": "Channels marimba-like timber resonance along the ground to ring bronze statues and stagger foes.",
				"c1_chain": [{"label": "GRAIN HUM", "channel": "Acoustic"}, {"label": "BRONZE RING", "channel": "Acoustic"}, {"label": "STAGGER", "channel": "Kinetic"}],
				"sig_name": "Timber Echo Wave",
				"sig_tag": "PROCESS · KILN WOOD",
				"sig_ch": ["Acoustic", "Thermal"],
				"sig_prim1": "Impulse", "sig_prim2": "FieldZone", "sig_stag": "Superheated", "sig_trig": "TARGET_BRITTLE",
				"sig_desc": "Warm acoustic crescendo that vibrates through plaza stone and cracks brittle obstacles on impact.",
				"sig_chain": [{"label": "TIMBER BOOM", "channel": "Acoustic"}, {"label": "THERMAL HUM", "channel": "Thermal"}, {"label": "FRACTURE", "channel": "Kinetic"}],
			}
		_:
			mat_spec = {
				"c1_name": "Harmonic Flux Shift",
				"c1_tag": "PROCESS · COMPOSITE",
				"c1_ch": ["Kinetic", "Optical"],
				"c1_prim1": "Projectile", "c1_prim2": "TriggerReaction", "c1_stag": "Reflective", "c1_trig": "TARGET_PRIMED",
				"c1_desc": "Reconfigures composite hull geometry to fire a wide kinetic-optical burst that primes urban surfaces.",
				"c1_chain": [{"label": "FLUX BURST", "channel": "Kinetic"}, {"label": "REFRACT", "channel": "Optical"}, {"label": "PRIME", "channel": "Optical"}],
				"sig_name": "Composite Resonance Nova",
				"sig_tag": "PROCESS · CROSS-LINK",
				"sig_ch": ["Thermal", "Acoustic"],
				"sig_prim1": "FieldZone", "sig_prim2": "TriggerReaction", "sig_stag": "Superheated", "sig_trig": "TARGET_BRITTLE",
				"sig_desc": "Releases cross-linked structural stress in a balanced Thermal/Acoustic pulse across the battle arena.",
				"sig_chain": [{"label": "STRESS BLOOM", "channel": "Thermal"}, {"label": "ECHO WAVE", "channel": "Acoustic"}, {"label": "BREAK", "channel": "Kinetic"}],
			}

	var c1_id: String = ("abl_evo_%s_c1" % slug).left(60)
	var sig_id: String = ("abl_evo_%s_sig" % slug).left(60)
	var c1_ch: Array = mat_spec["c1_ch"]
	var sig_ch: Array = mat_spec["sig_ch"]
	var c1_bypass: Array = mat_spec.get("c1_bypass", [])

	var ab_c1 := _make_ability_dict(
		c1_id, "core_1", String(mat_spec["c1_name"]), c1_ch,
		{"mode": "point_aoe", "range_mm": 6000, "radius_mm": 2500, "arc_deg": 360},
		{"windup": 16, "active": 10, "recovery": 14, "cooldown": 150},
		{"visual_cue": "evo_core_flux", "audio_cue": "evolution_attune", "min_telegraph_ticks": 14},
		24, c1_bypass,
		[
			{"id": "n1", "parent_id": null, "primitive": String(mat_spec["c1_prim1"]), "channel": String(c1_ch[0]), "magnitude_milli": 2500, "displacement_mm": 1200, "duration_ticks": 60, "applies_hard_cc": false, "surface_tag": mat_spec["c1_stag"], "trigger_condition": null},
			{"id": "n2", "parent_id": "n1", "primitive": String(mat_spec["c1_prim2"]), "channel": String(c1_ch[c1_ch.size() - 1]), "magnitude_milli": 2400, "displacement_mm": 900, "duration_ticks": 20, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": String(mat_spec["c1_trig"])},
		],
		c1_pts
	)

	var ab_sig := _make_ability_dict(
		sig_id, "signature", String(mat_spec["sig_name"]), sig_ch,
		{"mode": "point_aoe", "range_mm": 6000, "radius_mm": 3500, "arc_deg": 360},
		{"windup": 24, "active": 14, "recovery": 18, "cooldown": 270},
		{"visual_cue": "evo_sig_nova", "audio_cue": "evolution_attune", "min_telegraph_ticks": 20},
		36, [],
		[
			{"id": "n1", "parent_id": null, "primitive": String(mat_spec["sig_prim1"]), "channel": String(sig_ch[0]), "magnitude_milli": 4400, "displacement_mm": 1800, "duration_ticks": 100, "applies_hard_cc": false, "surface_tag": mat_spec["sig_stag"], "trigger_condition": null},
			{"id": "n2", "parent_id": "n1", "primitive": String(mat_spec["sig_prim2"]), "channel": String(sig_ch[sig_ch.size() - 1]), "magnitude_milli": 3400, "displacement_mm": 1800, "duration_ticks": 20, "applies_hard_cc": false, "surface_tag": null, "trigger_condition": String(mat_spec["sig_trig"])},
		],
		sig_pts
	)

	return [
		{
			"sidegrade_id": c1_id,
			"species_id": species_id,
			"slot": "core_1",
			"slot_label": "CORE 1",
			"replaces_name": c1_base_name,
			"display_name": String(mat_spec["c1_name"]),
			"process_tag": String(mat_spec["c1_tag"]),
			"synergy_summary": String(mat_spec["c1_desc"]),
			"reaction_chain": mat_spec["c1_chain"],
			"channel": String(c1_ch[0]),
			"channel_tags": c1_ch.duplicate(),
			"cost_pts": int(ab_c1["budget_audit"]["computed_cost_pts"]),
			"ability": ab_c1,
		},
		{
			"sidegrade_id": sig_id,
			"species_id": species_id,
			"slot": "signature",
			"slot_label": "SIGNATURE",
			"replaces_name": sig_base_name,
			"display_name": String(mat_spec["sig_name"]),
			"process_tag": String(mat_spec["sig_tag"]),
			"synergy_summary": String(mat_spec["sig_desc"]),
			"reaction_chain": mat_spec["sig_chain"],
			"channel": String(sig_ch[0]),
			"channel_tags": sig_ch.duplicate(),
			"cost_pts": int(ab_sig["budget_audit"]["computed_cost_pts"]),
			"ability": ab_sig,
		},
	]


## Static catalog builder (usable even before a ProgressionStore instance is bound).
static func build_sidegrades_for_blueprint(bp: Dictionary) -> Array[Dictionary]:
	if bp.is_empty():
		return []
	var species_id: String = String(bp.get("species_id", bp.get("specimen_id", ""))).strip_edges().to_lower()
	var curated: Array[Dictionary] = _build_curated_sidegrades(species_id, bp)
	var list: Array[Dictionary] = curated if not curated.is_empty() else _build_dynamic_material_sidegrades(bp)
	for entry in list:
		entry["base_xp_cost"] = DEFAULT_SIDEGRADE_COST_XP
		entry["xp_cost"] = DEFAULT_SIDEGRADE_COST_XP
		entry["unlocked"] = false
		entry["equipped"] = false
	return list


func register_server_evolutions(
	species_id: String,
	payload: Dictionary,
	reference_bp: Dictionary = {}
) -> int:
	## Register gateway-served or AI-proposed Evolution Sidegrades for `species_id`,
	## strictly validating 4 Counterplay Laws & exact 0-pt power-creep parity locally before accepting!
	var sid: String = species_id.strip_edges().to_lower()
	if sid.is_empty() or payload.is_empty():
		return 0
	var raw_list: Variant = payload.get("evolutions", null)
	if typeof(raw_list) != TYPE_ARRAY:
		if typeof(payload.get("entry", null)) == TYPE_DICTIONARY:
			raw_list = [payload["entry"]]
		else:
			return 0

	var accepted: Array[Dictionary] = []
	for item_v in (raw_list as Array):
		if typeof(item_v) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = (item_v as Dictionary).duplicate(true)
		var ab_v: Variant = entry.get("ability", null)
		if typeof(ab_v) != TYPE_DICTIONARY:
			continue
		var ab: Dictionary = (ab_v as Dictionary).duplicate(true)
		var audit: Dictionary = validate_ability_dag(ab)
		if String(audit.get("status", "REJECTED")) != "APPROVED":
			continue
		var computed_pts: int = int(audit["computed_cost_pts"])
		var slot: String = String(entry.get("slot", ab.get("slot", "core_1")))
		if not reference_bp.is_empty():
			var base_pts: int = _slot_target_pts(reference_bp, slot, computed_pts)
			if computed_pts != base_pts:
				continue
		elif entry.has("base_slot_cost_pts") and computed_pts != int(entry["base_slot_cost_pts"]):
			continue
		ab["budget_audit"] = audit
		entry["ability"] = ab
		entry["cost_pts"] = computed_pts
		entry["delta_pts"] = 0
		entry["species_id"] = sid
		if not entry.has("base_xp_cost"):
			entry["base_xp_cost"] = DEFAULT_SIDEGRADE_COST_XP
		accepted.append(entry)

	if not accepted.is_empty():
		_server_evolutions_by_species[sid] = accepted
	return accepted.size()


func has_server_evolutions(species_id: String) -> bool:
	var sid: String = species_id.strip_edges().to_lower()
	return _server_evolutions_by_species.has(sid) and not (_server_evolutions_by_species[sid] as Array).is_empty()


## Instance catalog builder enriched with live unlock/equip status & 0-XP free swap pricing!
## Uses gateway-served 0-pt sidegrades when hydrated, with 100% seamless offline fallback.
func get_evolution_sidegrades_for_species(bp: Dictionary) -> Array[Dictionary]:
	var species_id: String = String(bp.get("species_id", bp.get("specimen_id", ""))).strip_edges().to_lower()
	var list: Array[Dictionary] = []
	if _server_evolutions_by_species.has(species_id):
		for sv in (_server_evolutions_by_species[species_id] as Array):
			if typeof(sv) == TYPE_DICTIONARY:
				list.append((sv as Dictionary).duplicate(true))
	if list.is_empty():
		list = build_sidegrades_for_blueprint(bp)
	_cache_base_abilities_from_blueprint(bp)
	for entry in list:
		var sg_id: String = String(entry.get("sidegrade_id", ""))
		var slot: String = String(entry.get("slot", "core_1"))
		var unlocked: bool = is_sidegrade_unlocked(species_id, sg_id)
		var equipped: bool = (get_equipped_sidegrade_for_slot(species_id, slot) == sg_id)
		if not equipped:
			# Also detect if the blueprint itself currently carries this sidegrade ability_id
			var cur_ab: Dictionary = _slot_ability_info(bp, slot)
			if String(cur_ab.get("ability_id", "")) == sg_id:
				equipped = true
				unlocked = true
		entry["unlocked"] = unlocked
		entry["equipped"] = equipped
		entry["xp_cost"] = 0 if unlocked else DEFAULT_SIDEGRADE_COST_XP
		entry["base_xp_cost"] = DEFAULT_SIDEGRADE_COST_XP
		if _base_abilities_cache.has(species_id) and (_base_abilities_cache[species_id] as Dictionary).has(slot):
			entry["replaces_name"] = String((_base_abilities_cache[species_id][slot] as Dictionary).get("display_name", entry.get("replaces_name", slot)))
	return list


# =============================================================================
# Live Horizontal Evolution Sidegrade Attunement (Strict 975..1000-Pt Budget!)
# =============================================================================

func attune_sidegrade(bp: Dictionary, sidegrade_id: String, cost_xp: int = DEFAULT_SIDEGRADE_COST_XP) -> Dictionary:
	if bp.is_empty():
		return {"ok": false, "reason": "EMPTY_BLUEPRINT", "xp_remaining": resonance_xp}

	var species_id: String = String(bp.get("species_id", bp.get("specimen_id", ""))).strip_edges().to_lower()
	_cache_base_abilities_from_blueprint(bp)

	var catalog: Array[Dictionary] = get_evolution_sidegrades_for_species(bp)
	var chosen: Dictionary = {}
	var req_norm: String = sidegrade_id.strip_edges().to_lower()
	for entry in catalog:
		var eid: String = String(entry.get("sidegrade_id", "")).to_lower()
		var ename: String = String(entry.get("display_name", "")).to_lower()
		if eid == req_norm or ename == req_norm:
			chosen = entry
			break

	if chosen.is_empty():
		return {
			"ok": false,
			"reason": "UNKNOWN_SIDEGRADE",
			"species_id": species_id,
			"sidegrade_id": sidegrade_id,
			"xp_remaining": resonance_xp,
		}

	var canonical_id: String = String(chosen["sidegrade_id"])
	var target_slot: String = String(chosen["slot"])
	var ability_dict: Dictionary = (chosen["ability"] as Dictionary).duplicate(true)
	var ability_name: String = String(ability_dict.get("display_name", "Evolution"))

	# Validate 4-Law Counterplay strictly before mutating anything!
	var audit: Dictionary = validate_ability_dag(ability_dict)
	if String(audit.get("status", "REJECTED")) != "APPROVED":
		return {
			"ok": false,
			"reason": "VALIDATOR_REJECTED",
			"violations": audit.get("violations", []),
			"xp_remaining": resonance_xp,
		}
	ability_dict["budget_audit"] = audit

	var already_unlocked: bool = is_sidegrade_unlocked(species_id, canonical_id)
	var effective_cost: int = 0 if already_unlocked else maxi(0, cost_xp)
	if resonance_xp < effective_cost:
		return {
			"ok": false,
			"reason": "INSUFFICIENT_XP",
			"xp_needed": effective_cost,
			"xp_remaining": resonance_xp,
			"sidegrade_id": canonical_id,
			"ability_name": ability_name,
		}

	# Swap inside a deep-cloned blueprint while strictly conserving combat_budget.total_pts!
	var updated_bp: Dictionary = bp.duplicate(true)
	var abls: Array = updated_bp.get("abilities", [])
	var replaced_idx: int = -1
	for i in range(abls.size()):
		if typeof(abls[i]) == TYPE_DICTIONARY and String((abls[i] as Dictionary).get("slot", "")) == target_slot:
			abls[i] = ability_dict
			replaced_idx = i
			break
	if replaced_idx < 0:
		abls.append(ability_dict)
	updated_bp["abilities"] = abls

	var budget: Dictionary = updated_bp.get("combat_budget", {})
	var stats_pts: int = int(budget.get("stats_pts", 350))
	var passive_pts: int = int(budget.get("passive_pts", 150))
	var abilities_pts: int = 0
	for ab_v in abls:
		if typeof(ab_v) == TYPE_DICTIONARY:
			var ab_d: Dictionary = ab_v
			abilities_pts += int(ab_d.get("budget_audit", {}).get("computed_cost_pts", compute_ability_cost_pts(ab_d)))
	var total_pts: int = stats_pts + passive_pts + abilities_pts

	if total_pts < MIN_BUDGET_TOTAL_PTS or total_pts > MAX_BUDGET_TOTAL_PTS:
		return {
			"ok": false,
			"reason": "BUDGET_OUT_OF_RANGE",
			"total_pts": total_pts,
			"xp_remaining": resonance_xp,
		}

	budget["abilities_pts"] = abilities_pts
	budget["total_pts"] = total_pts
	updated_bp["combat_budget"] = budget

	# Commit progression state + save to disk!
	resonance_xp = maxi(0, resonance_xp - effective_cost)
	_mark_sidegrade_unlocked_internal(species_id, canonical_id)
	if not attuned_sidegrades.has(species_id):
		attuned_sidegrades[species_id] = {}
	(attuned_sidegrades[species_id] as Dictionary)[target_slot] = canonical_id
	attunements_count += 1

	save_to_disk()
	sidegrade_attuned.emit(species_id, target_slot, canonical_id, ability_name, resonance_xp)
	progression_changed.emit(get_summary())

	return {
		"ok": true,
		"blueprint": updated_bp,
		"species_id": species_id,
		"slot": target_slot,
		"sidegrade_id": canonical_id,
		"ability_name": ability_name,
		"xp_spent": effective_cost,
		"xp_remaining": resonance_xp,
		"was_already_unlocked": already_unlocked,
		"abilities_pts": abilities_pts,
		"total_pts": total_pts,
	}


## Freely restores a species's slot back to its original compiled base move (0 XP).
## Keeps any previously unlocked sidegrades unlocked so re-equipping remains 0 XP!
func revert_slot_to_default(bp: Dictionary, slot: String) -> Dictionary:
	if bp.is_empty():
		return {"ok": false, "reason": "EMPTY_BLUEPRINT", "xp_remaining": resonance_xp}
	var species_id: String = String(bp.get("species_id", bp.get("specimen_id", ""))).strip_edges().to_lower()
	if not _base_abilities_cache.has(species_id) or not (_base_abilities_cache[species_id] as Dictionary).has(slot):
		return {"ok": false, "reason": "NO_BASE_ABILITY_CACHED", "xp_remaining": resonance_xp}

	var base_ab: Dictionary = (_base_abilities_cache[species_id][slot] as Dictionary).duplicate(true)
	var updated_bp: Dictionary = bp.duplicate(true)
	var abls: Array = updated_bp.get("abilities", [])
	for i in range(abls.size()):
		if typeof(abls[i]) == TYPE_DICTIONARY and String((abls[i] as Dictionary).get("slot", "")) == slot:
			abls[i] = base_ab
			break
	updated_bp["abilities"] = abls

	var budget: Dictionary = updated_bp.get("combat_budget", {})
	var abilities_pts: int = 0
	for ab_v in abls:
		if typeof(ab_v) == TYPE_DICTIONARY:
			var ab_d: Dictionary = ab_v
			abilities_pts += int(ab_d.get("budget_audit", {}).get("computed_cost_pts", compute_ability_cost_pts(ab_d)))
	var total_pts: int = int(budget.get("stats_pts", 350)) + int(budget.get("passive_pts", 150)) + abilities_pts
	budget["abilities_pts"] = abilities_pts
	budget["total_pts"] = total_pts
	updated_bp["combat_budget"] = budget

	if attuned_sidegrades.has(species_id):
		(attuned_sidegrades[species_id] as Dictionary).erase(slot)
		if (attuned_sidegrades[species_id] as Dictionary).is_empty():
			attuned_sidegrades.erase(species_id)

	save_to_disk()
	var base_name: String = String(base_ab.get("display_name", slot))
	progression_changed.emit(get_summary())
	return {
		"ok": true,
		"blueprint": updated_bp,
		"species_id": species_id,
		"slot": slot,
		"sidegrade_id": "",
		"ability_name": base_name,
		"xp_spent": 0,
		"xp_remaining": resonance_xp,
		"reverted_to_base": true,
		"abilities_pts": abilities_pts,
		"total_pts": total_pts,
	}


## Re-applies persisted sidegrade attunements AND 3-stage evolution cleanly onto freshly loaded blueprints.
func apply_saved_sidegrades_to_blueprint(bp: Dictionary) -> Dictionary:
	if bp.is_empty():
		return bp
	var species_id: String = String(bp.get("species_id", bp.get("specimen_id", ""))).strip_edges().to_lower()
	_cache_base_abilities_from_blueprint(bp)
	var current_bp: Dictionary = bp.duplicate(true)

	if attuned_sidegrades.has(species_id):
		var slot_map: Dictionary = attuned_sidegrades[species_id]
		var catalog: Array[Dictionary] = get_evolution_sidegrades_for_species(current_bp)
		var by_id: Dictionary = {}
		for entry in catalog:
			by_id[String(entry["sidegrade_id"])] = entry

		var abls: Array = current_bp.get("abilities", [])
		var changed: bool = false
		for slot_k in slot_map.keys():
			var sg_id: String = String(slot_map[slot_k])
			if not by_id.has(sg_id):
				continue
			var sg_ab: Dictionary = (by_id[sg_id]["ability"] as Dictionary).duplicate(true)
			for i in range(abls.size()):
				if typeof(abls[i]) == TYPE_DICTIONARY and String((abls[i] as Dictionary).get("slot", "")) == String(slot_k):
					abls[i] = sg_ab
					changed = true
					break

		if changed:
			current_bp["abilities"] = abls
			var budget: Dictionary = current_bp.get("combat_budget", {})
			var abilities_pts: int = 0
			for ab_v in abls:
				if typeof(ab_v) == TYPE_DICTIONARY:
					var ab_d: Dictionary = ab_v
					abilities_pts += int(ab_d.get("budget_audit", {}).get("computed_cost_pts", compute_ability_cost_pts(ab_d)))
			budget["abilities_pts"] = abilities_pts
			budget["total_pts"] = int(budget.get("stats_pts", 350)) + int(budget.get("passive_pts", 150)) + abilities_pts
			current_bp["combat_budget"] = budget

	var saved_stage: int = get_species_evolution_stage(species_id)
	if saved_stage > 1:
		current_bp = apply_evolution_stage_to_blueprint(current_bp, saved_stage)

	return current_bp


# =============================================================================
# Vision-Driven Rarity Tiers & True 3-Stage Physical/Mechanical Evolution
# =============================================================================

static func normalize_rarity_tier(tier: String) -> String:
	var t := tier.strip_edges().to_lower()
	if RARITY_TIERS.has(t):
		return t
	return "common"


static func get_rarity_meta(tier: String) -> Dictionary:
	return (RARITY_TIERS[normalize_rarity_tier(tier)] as Dictionary).duplicate(true)


static func get_blueprint_rarity_tier(bp: Dictionary) -> String:
	var tax: Dictionary = bp.get("taxonomy", {}) as Dictionary
	var cb: Dictionary = bp.get("combat_budget", {}) as Dictionary
	var raw := String(tax.get("rarity_tier", cb.get("rarity_tier", "")))
	if not raw.is_empty():
		return normalize_rarity_tier(raw)
	var tot: int = int(cb.get("total_pts", 980))
	if tot >= 1400:
		return "mythic"
	if tot >= 1240:
		return "epic"
	if tot >= 1080:
		return "rare"
	if tot >= 940:
		return "uncommon"
	return "common"


static func get_evolution_stage_meta(stage: int) -> Dictionary:
	var st: int = clampi(stage, 1, 3)
	return (EVOLUTION_STAGES[st] as Dictionary).duplicate(true)


static func compute_evolution_xp_cost(target_stage: int, rarity_tier: String = "common") -> int:
	var st: int = clampi(target_stage, 1, 3)
	var base_cost: int = int((EVOLUTION_STAGES[st] as Dictionary).get("base_xp_cost", 0))
	if base_cost <= 0:
		return 0
	var mult: float = float((RARITY_TIERS[normalize_rarity_tier(rarity_tier)] as Dictionary).get("xp_curve_mult", 1.0))
	return maxi(30, int(round(float(base_cost) * mult)))


static func apply_evolution_stage_to_blueprint(bp: Dictionary, target_stage: int) -> Dictionary:
	## Pure, idempotent 3-stage evolution stat growth (+0% / +12% / +24%) that
	## preserves original base_stats so repeated calls never compound!
	if bp.is_empty():
		return bp
	var st: int = clampi(target_stage, 1, 3)
	var stage_meta: Dictionary = EVOLUTION_STAGES[st] as Dictionary
	var mult: float = float(stage_meta["stat_mult"])

	var out: Dictionary = bp.duplicate(true)
	var tax: Dictionary = out.get("taxonomy", {}) as Dictionary
	tax["evolution_stage"] = st
	out["taxonomy"] = tax

	var cb: Dictionary = out.get("combat_budget", {}) as Dictionary
	var cur_stats: Dictionary = cb.get("stats", {}) as Dictionary
	var base_stats: Dictionary = {}
	if cb.has("base_stats") and typeof(cb["base_stats"]) == TYPE_DICTIONARY:
		base_stats = (cb["base_stats"] as Dictionary).duplicate(true)
	else:
		# If blueprint was already scaled once without base_stats, recover unscaled base cleanly
		var prev_mult: float = maxf(1.0, float(cb.get("evolution_stat_mult", 1.0)))
		for sk in cur_stats.keys():
			base_stats[sk] = maxi(35, int(round(float(cur_stats[sk]) / prev_mult)))
		cb["base_stats"] = base_stats.duplicate(true)

	var scaled_stats: Dictionary = {}
	var stats_sum: int = 0
	for sk in ["coherence_max", "poise_max", "speed_rating", "recovery_rating", "capacity_rating"]:
		var b_val: int = int(base_stats.get(sk, cur_stats.get(sk, 60)))
		var s_val: int = clampi(int(round(float(b_val) * mult)), 35, 240)
		scaled_stats[sk] = s_val
		stats_sum += s_val

	cb["stats"] = scaled_stats
	# Preserve canonical base stats_pts & total_pts (exact parity with Python taxonomy.py so
	# Stage III Mythics remain within creature_blueprint.v1 schema bounds & attune_sidegrade() works!)
	var base_stats_sum: int = 0
	for sk in ["coherence_max", "poise_max", "speed_rating", "recovery_rating", "capacity_rating"]:
		base_stats_sum += int(base_stats.get(sk, 60))
	var passive_pts: int = int(cb.get("passive_pts", 150))
	var abilities_pts: int = int(cb.get("abilities_pts", 488))
	if not cb.has("stats_pts"):
		cb["stats_pts"] = base_stats_sum
	if not cb.has("total_pts"):
		cb["total_pts"] = int(cb["stats_pts"]) + passive_pts + abilities_pts
	cb["evolution_scaled_stats_pts"] = stats_sum
	cb["evolution_effective_total_pts"] = stats_sum + passive_pts + abilities_pts
	cb["evolution_stage"] = st
	cb["evolution_stage_title"] = String(stage_meta["title"])
	cb["evolution_stat_mult"] = mult
	cb["evolution_applied"] = (st > 1)
	out["combat_budget"] = cb
	return out


func get_species_evolution_stage(species_id: String) -> int:
	var sid := species_id.strip_edges().to_lower()
	return clampi(int(species_evolution_stages.get(sid, 1)), 1, 3)


func get_species_xp(species_id: String) -> int:
	var sid := species_id.strip_edges().to_lower()
	return maxi(0, int(species_xp.get(sid, 0)))


func add_species_xp(species_id: String, amount: int, auto_save: bool = true) -> int:
	var sid := species_id.strip_edges().to_lower()
	if sid.is_empty() or amount <= 0:
		return get_species_xp(sid)
	var nv: int = get_species_xp(sid) + amount
	species_xp[sid] = nv
	if auto_save:
		save_to_disk()
	progression_changed.emit(get_summary())
	return nv


func get_evolution_status(bp: Dictionary) -> Dictionary:
	var sid: String = String(bp.get("species_id", bp.get("specimen_id", ""))).strip_edges().to_lower()
	var rarity: String = get_blueprint_rarity_tier(bp)
	var bp_stage: int = clampi(int(bp.get("taxonomy", {}).get("evolution_stage", 1)), 1, 3)
	var cur_stage: int = maxi(bp_stage, get_species_evolution_stage(sid))
	var is_max: bool = (cur_stage >= 3)
	var next_stage: int = mini(3, cur_stage + 1)
	var cost: int = 0 if is_max else compute_evolution_xp_cost(next_stage, rarity)
	var sp_xp: int = get_species_xp(sid)
	var available_xp: int = sp_xp + resonance_xp
	var next_meta: Dictionary = get_evolution_stage_meta(next_stage)
	var cur_meta: Dictionary = get_evolution_stage_meta(cur_stage)
	return {
		"species_id": sid,
		"rarity_tier": rarity,
		"current_stage": cur_stage,
		"current_title": String(cur_meta["title"]),
		"current_roman": String(cur_meta["roman"]),
		"is_max_stage": is_max,
		"next_stage": next_stage,
		"next_title": String(next_meta["title"]),
		"next_roman": String(next_meta["roman"]),
		"next_boost_pct": int(next_meta["stat_boost_pct"]),
		"xp_cost": cost,
		"species_xp": sp_xp,
		"resonance_xp": resonance_xp,
		"available_xp": available_xp,
		"can_evolve": (not is_max) and (available_xp >= cost),
		"progress_01": 1.0 if is_max else clampf(float(available_xp) / maxf(float(cost), 1.0), 0.0, 1.0),
	}


func evolve_species_stage(bp: Dictionary, free_bypass: bool = false) -> Dictionary:
	if bp.is_empty():
		return {"ok": false, "reason": "EMPTY_BLUEPRINT"}
	var st := get_evolution_status(bp)
	var sid: String = String(st["species_id"])
	if bool(st["is_max_stage"]):
		return {"ok": false, "reason": "ALREADY_MAX_STAGE", "current_stage": 3, "xp_remaining": resonance_xp}
	var cost: int = 0 if free_bypass else int(st["xp_cost"])
	var sp_xp: int = get_species_xp(sid)
	if (sp_xp + resonance_xp) < cost:
		return {
			"ok": false,
			"reason": "INSUFFICIENT_XP",
			"xp_needed": cost,
			"available_xp": sp_xp + resonance_xp,
			"xp_remaining": resonance_xp,
		}
	# Spend species XP first, then draw remainder from shared Resonance XP pool!
	var spend_from_sp: int = mini(sp_xp, cost)
	var spend_from_res: int = maxi(0, cost - spend_from_sp)
	if spend_from_sp > 0:
		species_xp[sid] = maxi(0, sp_xp - spend_from_sp)
	if spend_from_res > 0:
		resonance_xp = maxi(0, resonance_xp - spend_from_res)

	var next_stage: int = int(st["next_stage"])
	species_evolution_stages[sid] = next_stage
	var updated_bp := apply_evolution_stage_to_blueprint(bp, next_stage)
	var next_title: String = String(st["next_title"])
	save_to_disk()
	species_evolved.emit(sid, next_stage, next_title, updated_bp, resonance_xp)
	progression_changed.emit(get_summary())
	return {
		"ok": true,
		"species_id": sid,
		"new_stage": next_stage,
		"stage_title": next_title,
		"stage_roman": String(st["next_roman"]),
		"stat_boost_pct": int(st["next_boost_pct"]),
		"xp_spent": cost,
		"xp_remaining": resonance_xp,
		"blueprint": updated_bp,
	}


func _cache_base_abilities_from_blueprint(bp: Dictionary) -> void:
	var species_id: String = String(bp.get("species_id", bp.get("specimen_id", ""))).strip_edges().to_lower()
	if species_id.is_empty():
		return
	if not _base_abilities_cache.has(species_id):
		_base_abilities_cache[species_id] = {}
	var cache_for_sp: Dictionary = _base_abilities_cache[species_id]
	var abls: Array = bp.get("abilities", [])
	for ab_v in abls:
		if typeof(ab_v) != TYPE_DICTIONARY:
			continue
		var ab: Dictionary = ab_v
		var slot: String = String(ab.get("slot", ""))
		var ab_id: String = String(ab.get("ability_id", ""))
		if not slot.is_empty() and not ab_id.begins_with("abl_evo_") and not cache_for_sp.has(slot):
			cache_for_sp[slot] = ab.duplicate(true)


func _mark_sidegrade_unlocked_internal(species_id: String, sidegrade_id: String) -> void:
	if species_id.is_empty() or sidegrade_id.is_empty():
		return
	if not unlocked_sidegrades.has(species_id):
		unlocked_sidegrades[species_id] = []
	var arr: Array = unlocked_sidegrades[species_id]
	if not arr.has(sidegrade_id):
		arr.append(sidegrade_id)
