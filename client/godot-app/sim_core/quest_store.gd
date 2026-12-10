class_name QuestStore
extends RefCounted
## Curated 4-City Real-World Object-Scan Field Quest Store ().
##
## Manages 8 curated real-world scan & environmental city-reaction quests
## across NYC, Tokyo, London, and Seoul, connecting everyday object scanning
## (camera or local scan presets) and live environmental reactions to named
## city NPC Trainers.
##
## Zero SceneTree dependency; serializes cleanly inside `ProgressionStore`.

signal quest_accepted(quest: Dictionary)
signal quest_completed(quest: Dictionary)

const STATE_AVAILABLE: String = "available"
const STATE_ACTIVE: String = "active"
const STATE_COMPLETED: String = "completed"

const CITY_NYC: String = "nyc_manhattan_lower"
const CITY_TOKYO: String = "tokyo_shibuya"
const CITY_LONDON: String = "london_soho"
const CITY_SEOUL: String = "seoul_hongdae"

const QUEST_CATALOG: Array[Dictionary] = [
	# =========================================================================
	# NEW YORK CITY - Washington Square & SoHo
	# =========================================================================
	{
		"quest_id": "quest_nyc_thermal_vessel",
		"city_id": CITY_NYC,
		"city_label": "NEW YORK · WASHINGTON SQ",
		"npc_id": "trainer_maya",
		"npc_name": "Maya",
		"npc_role": "Wash. Sq. Ceramicist & Scout",
		"partner_species_id": "species_shutterhop",
		"partner_species_name": "Shutterhop",
		"title": "Thermal Vessel Field Study",
		"description": "Scan a real-world Thermal Vessel (mug, thermos, or espresso pot) or trigger a Steam Quench off a Washington Square hydrant.",
		"short_objective": "Scan Thermal Vessel or trigger Steam Quench",
		"scan_hint": "Mug · Thermos · Espresso Pot",
		"required_materials": ["ceramic_mineral"],
		"required_archetypes": ["hollow_vessel", "vessel", "mug", "thermos", "espresso", "kettle", "bowl", "pot"],
		"required_channels": [],
		"required_events": ["reaction:STEAM_QUENCH"],
		"reward_xp": 100,
		"reward_cosmetic": "colorway_soho_kiln",
		"reward_cosmetic_label": "SoHo Kiln Colorway",
		"reward_patina": "patina_kintsugi_gold",
		"reward_patina_label": "Kintsugi Gold Patina",
	},
	{
		"quest_id": "quest_nyc_street_optics",
		"city_id": CITY_NYC,
		"city_label": "NEW YORK · SOHO ARCHIVE",
		"npc_id": "trainer_clara",
		"npc_name": "Clara",
		"npc_role": "SoHo Archivist",
		"partner_species_id": "species_verdelume",
		"partner_species_name": "Verdelume",
		"title": "SoHo Street Optics Archive",
		"description": "Scan a Metallic or Optical everyday object and win a 2v2 Squad Duel in Lower Manhattan.",
		"short_objective": "Scan Metal/Optical object or win NYC Duel",
		"scan_hint": "Lamp · Camera · Lens · Brass Metal",
		"required_materials": ["metal_alloy", "glass_crystalline"],
		"required_archetypes": ["prism", "optical", "camera", "lamp", "lens", "mirror", "glass"],
		"required_channels": ["Optical"],
		"required_events": ["duel_win:nyc_manhattan_lower"],
		"reward_xp": 110,
		"reward_cosmetic": "scanner_brass_heritage",
		"reward_cosmetic_label": "Brass Heritage Scanner",
		"reward_patina": "",
		"reward_patina_label": "",
	},

	# =========================================================================
	# TOKYO - Shibuya Scramble & Cat Street
	# =========================================================================
	{
		"quest_id": "quest_tokyo_synth_arc",
		"city_id": CITY_TOKYO,
		"city_label": "TOKYO · SHIBUYA SCRAMBLE",
		"npc_id": "trainer_kenji",
		"npc_name": "Kenji",
		"npc_role": "Shibuya Synth Tech",
		"partner_species_id": "species_sonacush",
		"partner_species_name": "Sonacush",
		"title": "Shibuya Synth-Arc Frequency",
		"description": "Scan a Conductive or Acoustic everyday object (headphones, coil, gadget) and trigger an Electric Arc off a Shibuya vending machine.",
		"short_objective": "Scan Conductive/Acoustic item or trigger Arc Chain",
		"scan_hint": "Headphones · Coil · Synth · Gadget",
		"required_materials": ["metal_alloy"],
		"required_archetypes": ["coil", "resonator", "headphone", "speaker", "synth", "gadget", "spring"],
		"required_channels": ["Acoustic", "Electric"],
		"required_events": ["reaction:ARC_CHAIN", "reaction:ELECTRIC_ARC_CHAIN"],
		"reward_xp": 110,
		"reward_cosmetic": "outfit_tech_vest_neon",
		"reward_cosmetic_label": "Neon Tech-Vest Outfit",
		"reward_patina": "patina_shibuya_cobalt",
		"reward_patina_label": "Shibuya Cobalt Patina",
	},
	{
		"quest_id": "quest_tokyo_prism_blossom",
		"city_id": CITY_TOKYO,
		"city_label": "TOKYO · CAT STREET",
		"npc_id": "trainer_hana",
		"npc_name": "Hana",
		"npc_role": "Cat Street Optics Curator",
		"partner_species_id": "species_lumenfacet",
		"partner_species_name": "Lumenfacet",
		"title": "Cat Street Prism Blossom",
		"description": "Scan a Glass or Crystalline item (bottle, lens, prism) or complete a Tokyo Raid / Duel.",
		"short_objective": "Scan Glass/Crystal item or win Tokyo Duel/Raid",
		"scan_hint": "Glass Bottle · Camera Lens · Prism",
		"required_materials": ["glass_crystalline"],
		"required_archetypes": ["prism", "bottle", "lens", "crystal", "glass"],
		"required_channels": [],
		"required_events": ["duel_win:tokyo_shibuya", "raid_victory:tokyo_shibuya"],
		"reward_xp": 100,
		"reward_cosmetic": "hair_waves_sakura",
		"reward_cosmetic_label": "Sakura Waves Style",
		"reward_patina": "",
		"reward_patina_label": "",
	},

	# =========================================================================
	# LONDON - Soho & Chinatown Courtyard
	# =========================================================================
	{
		"quest_id": "quest_london_horologist",
		"city_id": CITY_LONDON,
		"city_label": "LONDON · SOHO COURTYARD",
		"npc_id": "trainer_arthur",
		"npc_name": "Arthur",
		"npc_role": "Soho Horologist",
		"partner_species_id": "species_tockwind",
		"partner_species_name": "Tockwind",
		"title": "Soho Horologist Calibration",
		"description": "Scan a Precision Metallic item (watch, key, tool) and challenge Arthur in a 2v2 Soho Squad Duel.",
		"short_objective": "Scan Precision Metal item or win London Duel",
		"scan_hint": "Pocket Watch · Brass Key · Tool",
		"required_materials": ["metal_alloy"],
		"required_archetypes": ["watch", "key", "tool", "clock", "brass", "typewriter", "articulon"],
		"required_channels": [],
		"required_events": ["duel_win:london_soho"],
		"reward_xp": 115,
		"reward_cosmetic": "outfit_soho_trench",
		"reward_cosmetic_label": "Soho Trench Outfit",
		"reward_patina": "patina_brass_chronometer",
		"reward_patina_label": "Brass Chronometer Patina",
	},
	{
		"quest_id": "quest_london_acoustic_busk",
		"city_id": CITY_LONDON,
		"city_label": "LONDON · WARDOUR STREET",
		"npc_id": "trainer_priya",
		"npc_name": "Priya",
		"npc_role": "Wardour St. Luthier",
		"partner_species_id": "species_strumhollow",
		"partner_species_name": "Strumhollow",
		"title": "Wardour St. Acoustic Busk",
		"description": "Scan an Organic / Wooden everyday object (guitar, notebook, textile) in London.",
		"short_objective": "Scan Organic/Wood item or trigger Resonant Pulse",
		"scan_hint": "Guitar · Notebook · Knit Textile",
		"required_materials": ["organic_fibrous", "wood_lignin"],
		"required_archetypes": ["guitar", "notebook", "textile", "wool", "cushion", "wood", "damper"],
		"required_channels": [],
		"required_events": ["reaction:RESONANT_PULSE", "reaction:ACOUSTIC_RESONATE", "reaction:RESONANT_STRIKE"],
		"reward_xp": 100,
		"reward_cosmetic": "colorway_mayfair_velvet",
		"reward_cosmetic_label": "Mayfair Velvet Colorway",
		"reward_patina": "",
		"reward_patina_label": "",
	},

	# =========================================================================
	# SEOUL - Hongdae Alley & Hanok Courtyard
	# =========================================================================
	{
		"quest_id": "quest_seoul_hongdae_stage",
		"city_id": CITY_SEOUL,
		"city_label": "SEOUL · HONGDAE STAGE",
		"npc_id": "trainer_sora",
		"npc_name": "Sora",
		"npc_role": "Hongdae Indie Producer",
		"partner_species_id": "species_strumhollow",
		"partner_species_name": "Strumhollow",
		"title": "Hongdae Busking Resonance",
		"description": "Scan an Acoustic / Wooden object and resonate the Hongdae Busking Stage.",
		"short_objective": "Scan Acoustic/Wood object or win Seoul Duel",
		"scan_hint": "Acoustic Guitar · Timber · Knit",
		"required_materials": ["organic_fibrous", "wood_lignin"],
		"required_archetypes": ["guitar", "resonator", "wood", "timber", "acoustic"],
		"required_channels": ["Acoustic"],
		"required_events": ["duel_win:seoul_hongdae", "reaction:RESONANT_PULSE", "reaction:ACOUSTIC_RESONATE"],
		"reward_xp": 115,
		"reward_cosmetic": "outfit_hongdae_varsity",
		"reward_cosmetic_label": "Hongdae Varsity Outfit",
		"reward_patina": "patina_celadon_jade",
		"reward_patina_label": "Celadon Jade Patina",
	},
	{
		"quest_id": "quest_seoul_volt_collab",
		"city_id": CITY_SEOUL,
		"city_label": "SEOUL · MAPO SOUND LAB",
		"npc_id": "trainer_minjun",
		"npc_name": "Minjun",
		"npc_role": "Mapo Sound Engineer",
		"partner_species_id": "species_voltcoil",
		"partner_species_name": "Voltcoil",
		"title": "Mapo High-Volt Collab",
		"description": "Scan a Conductive object or help shatter a Kaiju Weakpoint in Seoul.",
		"short_objective": "Scan Conductive item or break Kaiju Weakpoint",
		"scan_hint": "Coil · Metal Synth · Amp Hardware",
		"required_materials": ["metal_alloy"],
		"required_archetypes": ["coil", "amp", "cable", "metal", "conductive"],
		"required_channels": ["Electric"],
		"required_events": ["weakpoint_break"],
		"reward_xp": 120,
		"reward_cosmetic": "scanner_matte_obsidian",
		"reward_cosmetic_label": "Matte Obsidian Scanner",
		"reward_patina": "",
		"reward_patina_label": "",
	},
]

const TRAINER_CITY_MAP: Dictionary = {
	"trainer_maya": CITY_NYC,
	"trainer_devon": CITY_NYC,
	"trainer_marcus": CITY_NYC,
	"trainer_clara": CITY_NYC,
	"trainer_kenji": CITY_TOKYO,
	"trainer_hana": CITY_TOKYO,
	"trainer_arthur": CITY_LONDON,
	"trainer_priya": CITY_LONDON,
	"trainer_sora": CITY_SEOUL,
	"trainer_minjun": CITY_SEOUL,
}

var _active_catalog: Array[Dictionary] = []
var _quest_defs_by_id: Dictionary = {}
var _quest_id_by_npc: Dictionary = {}
var _states: Dictionary = {}          # quest_id -> "available" | "active" | "completed"
var _completed_via: Dictionary = {}   # quest_id -> reason string
var _accepted_order: Array[String] = []
var _active_city_id: String = ""      # Optional active city scoping for unaccepted quests
var _synced_from_gateway: bool = false


func _init() -> void:
	_load_catalog_array(QUEST_CATALOG, false)


func _load_catalog_array(items: Array, preserve_states: bool) -> void:
	var prev_states := _states.duplicate(true) if preserve_states else {}
	_active_catalog.clear()
	_quest_defs_by_id.clear()
	_quest_id_by_npc.clear()
	if not preserve_states:
		_states.clear()
	for q_v in items:
		if typeof(q_v) != TYPE_DICTIONARY:
			continue
		var q_def: Dictionary = (q_v as Dictionary).duplicate(true)
		var qid: String = String(q_def.get("quest_id", "")).strip_edges().to_lower()
		var npc_id: String = String(q_def.get("npc_id", "")).strip_edges().to_lower()
		if qid.is_empty() or npc_id.is_empty():
			continue
		_active_catalog.append(q_def)
		_quest_defs_by_id[qid] = q_def
		_quest_id_by_npc[npc_id] = qid
		if preserve_states and prev_states.has(qid):
			_states[qid] = _sanitize_state(String(prev_states[qid]))
		elif not _states.has(qid):
			_states[qid] = STATE_AVAILABLE


func load_catalog_from_gateway_json(payload: Dictionary) -> bool:
	## Hydrate live quests from `GET /v1/world/quests` JSON while preserving saved quest progress.
	## Automatically retains local `QUEST_CATALOG` offline fallback on invalid/empty payloads!
	if payload.is_empty():
		return false
	if String(payload.get("schema_version", "")) != "scanmon.world_quests.v1":
		return false
	var raw_quests: Variant = payload.get("quests", null)
	if typeof(raw_quests) != TYPE_ARRAY or (raw_quests as Array).is_empty():
		return false
	var validated: Array[Dictionary] = []
	for q_v in (raw_quests as Array):
		if typeof(q_v) != TYPE_DICTIONARY:
			continue
		var q: Dictionary = q_v as Dictionary
		if String(q.get("quest_id", "")).begins_with("quest_") and not String(q.get("title", "")).is_empty() and not String(q.get("npc_id", "")).is_empty():
			validated.append(q)
	if validated.is_empty():
		return false
	_load_catalog_array(validated, true)
	_synced_from_gateway = true
	return true


func is_synced_from_gateway() -> bool:
	return _synced_from_gateway


func reset() -> void:
	_states.clear()
	_completed_via.clear()
	_accepted_order.clear()
	for q_def in _active_catalog:
		_states[String(q_def["quest_id"])] = STATE_AVAILABLE


func set_active_city(city_id: String) -> void:
	var clean: String = city_id.strip_edges()
	_active_city_id = "" if clean.is_empty() else normalize_city_id(clean)


func get_active_city() -> String:
	return _active_city_id


static func normalize_city_id(raw_city: String) -> String:
	var c: String = raw_city.strip_edges().to_lower()
	if c.is_empty():
		return ""
	if c.contains("tokyo") or c.contains("shibuya") or c == "jp":
		return CITY_TOKYO
	if c.contains("london") or c.contains("soho") or c.contains("carnaby") or c.contains("chinatown") or c == "uk":
		return CITY_LONDON
	if c.contains("seoul") or c.contains("hongdae") or c.contains("mapo") or c.contains("hanok") or c == "kr":
		return CITY_SEOUL
	if c.contains("nyc") or c.contains("manhattan") or c.contains("new_york") or c.contains("washington") or c == "us":
		return CITY_NYC
	return c


# =============================================================================
# Read Queries
# =============================================================================

func get_all_quests() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for q_def in _active_catalog:
		out.append(_build_quest_view(q_def))
	return out


func get_quests_for_city(city_id: String) -> Array[Dictionary]:
	var norm_city: String = normalize_city_id(city_id)
	var out: Array[Dictionary] = []
	for q_def in _active_catalog:
		if String(q_def["city_id"]) == norm_city:
			out.append(_build_quest_view(q_def))
	return out


func get_quest_for_npc(npc_id: String) -> Dictionary:
	var nid: String = npc_id.strip_edges().to_lower()
	if not _quest_id_by_npc.has(nid):
		return {}
	var qid: String = String(_quest_id_by_npc[nid])
	return _build_quest_view(_quest_defs_by_id[qid] as Dictionary)


func get_quest(quest_id: String) -> Dictionary:
	var qid: String = quest_id.strip_edges().to_lower()
	if not _quest_defs_by_id.has(qid):
		return {}
	return _build_quest_view(_quest_defs_by_id[qid] as Dictionary)


func get_quest_state(quest_id: String) -> String:
	var qid: String = quest_id.strip_edges().to_lower()
	if not _states.has(qid):
		return STATE_AVAILABLE
	return String(_states[qid])


func get_active_quest_summary() -> Dictionary:
	var active_count: int = 0
	var completed_count: int = 0
	var active_ids: Array[String] = []
	for q_def in _active_catalog:
		var qid: String = String(q_def["quest_id"])
		var st: String = String(_states.get(qid, STATE_AVAILABLE))
		if st == STATE_ACTIVE:
			active_count += 1
			active_ids.append(qid)
		elif st == STATE_COMPLETED:
			completed_count += 1

	var chosen_id: String = ""
	if not active_ids.is_empty():
		# Prioritize most recently accepted active quest in current city if set
		if not _active_city_id.is_empty():
			for i in range(_accepted_order.size() - 1, -1, -1):
				var candidate: String = _accepted_order[i]
				if active_ids.has(candidate):
					var qd: Dictionary = _quest_defs_by_id[candidate]
					if String(qd["city_id"]) == _active_city_id:
						chosen_id = candidate
						break
		if chosen_id.is_empty():
			for i in range(_accepted_order.size() - 1, -1, -1):
				var candidate: String = _accepted_order[i]
				if active_ids.has(candidate):
					chosen_id = candidate
					break
		if chosen_id.is_empty():
			chosen_id = active_ids[0]

	if chosen_id.is_empty():
		return {
			"has_active": false,
			"quest_id": "",
			"title": "",
			"npc_id": "",
			"npc_name": "",
			"city_id": "",
			"city_label": "",
			"short_objective": "",
			"description": "",
			"scan_hint": "",
			"reward_xp": 0,
			"reward_cosmetic": "",
			"reward_patina": "",
			"state": "none",
			"active_count": 0,
			"completed_count": completed_count,
			"total_count": _active_catalog.size(),
		}

	var q: Dictionary = _build_quest_view(_quest_defs_by_id[chosen_id] as Dictionary)
	return {
		"has_active": true,
		"quest_id": String(q["quest_id"]),
		"title": String(q["title"]),
		"npc_id": String(q["npc_id"]),
		"npc_name": String(q["npc_name"]),
		"city_id": String(q["city_id"]),
		"city_label": String(q["city_label"]),
		"short_objective": String(q["short_objective"]),
		"description": String(q["description"]),
		"scan_hint": String(q["scan_hint"]),
		"reward_xp": int(q["reward_xp"]),
		"reward_cosmetic": String(q["reward_cosmetic"]),
		"reward_patina": String(q["reward_patina"]),
		"state": STATE_ACTIVE,
		"active_count": active_count,
		"completed_count": completed_count,
		"total_count": _active_catalog.size(),
	}


# =============================================================================
# State Transitions, Real-World Scan & World Event Evaluation
# =============================================================================

func accept_quest(quest_id: String) -> bool:
	var qid: String = quest_id.strip_edges().to_lower()
	if not _quest_defs_by_id.has(qid):
		return false
	var cur_state: String = String(_states.get(qid, STATE_AVAILABLE))
	if cur_state != STATE_AVAILABLE:
		return false
	_states[qid] = STATE_ACTIVE
	_accepted_order.erase(qid)
	_accepted_order.append(qid)
	var view: Dictionary = _build_quest_view(_quest_defs_by_id[qid] as Dictionary)
	quest_accepted.emit(view)
	return true


func record_scan_blueprint(bp: Dictionary) -> Array[Dictionary]:
	if bp.is_empty():
		return []
	var profile: Dictionary = _extract_blueprint_scan_profile(bp)
	var scan_city: String = String(profile["city_id"])
	if scan_city.is_empty():
		scan_city = _active_city_id
	var species_tag: String = String(profile["species_id"])
	var reason: String = "scan:%s" % (species_tag if not species_tag.is_empty() else String(profile["dominant_material"]))

	var newly_completed: Array[Dictionary] = []
	# Pass 1: active quests always qualify regardless of city
	for q_def in _active_catalog:
		var qid: String = String(q_def["quest_id"])
		if String(_states.get(qid, STATE_AVAILABLE)) != STATE_ACTIVE:
			continue
		if _does_scan_match_quest(q_def, profile):
			newly_completed.append(_complete_quest_internal(qid, reason))

	# Pass 2: available quests auto-advance & complete (scoped to city if scan/active city is known)
	for q_def in _active_catalog:
		var qid: String = String(q_def["quest_id"])
		if String(_states.get(qid, STATE_AVAILABLE)) != STATE_AVAILABLE:
			continue
		if not scan_city.is_empty() and String(q_def["city_id"]) != scan_city:
			continue
		if _does_scan_match_quest(q_def, profile):
			newly_completed.append(_complete_quest_internal(qid, reason))

	return newly_completed


func record_world_event(event_kind: String, payload: Dictionary = {}) -> Array[Dictionary]:
	var kind: String = event_kind.strip_edges().to_lower()
	if kind.is_empty():
		return []

	var ev_city: String = normalize_city_id(String(payload.get("city_id", payload.get("city", ""))))
	if ev_city.is_empty():
		var tid: String = String(payload.get("trainer_id", payload.get("npc_id", ""))).strip_edges().to_lower()
		if TRAINER_CITY_MAP.has(tid):
			ev_city = String(TRAINER_CITY_MAP[tid])
	var scope_city: String = ev_city if not ev_city.is_empty() else _active_city_id

	var tokens: Array[String] = _build_world_event_tokens(kind, payload, ev_city)
	if tokens.is_empty():
		return []
	var reason: String = tokens[0]

	var newly_completed: Array[Dictionary] = []
	# Pass 1: active quests
	for q_def in _active_catalog:
		var qid: String = String(q_def["quest_id"])
		if String(_states.get(qid, STATE_AVAILABLE)) != STATE_ACTIVE:
			continue
		if _does_event_match_quest(q_def, kind, tokens, ev_city, payload):
			newly_completed.append(_complete_quest_internal(qid, reason))

	# Pass 2: available quests (respecting city scope when specified)
	for q_def in _active_catalog:
		var qid: String = String(q_def["quest_id"])
		if String(_states.get(qid, STATE_AVAILABLE)) != STATE_AVAILABLE:
			continue
		if not scope_city.is_empty() and kind == "reaction" and String(q_def["city_id"]) != scope_city:
			continue
		if _does_event_match_quest(q_def, kind, tokens, ev_city, payload):
			newly_completed.append(_complete_quest_internal(qid, reason))

	return newly_completed


# =============================================================================
# Persistence Serialization (stored inside ProgressionStore.quest_states)
# =============================================================================

func to_dict() -> Dictionary:
	return {
		"states": _states.duplicate(true),
		"completed_via": _completed_via.duplicate(true),
		"accepted_order": _accepted_order.duplicate(),
	}


func load_from_dict(data: Dictionary) -> void:
	reset()
	if data.is_empty():
		return

	var raw_states: Variant = data.get("states", null)
	if typeof(raw_states) == TYPE_DICTIONARY:
		for qid_v in (raw_states as Dictionary).keys():
			var qid: String = String(qid_v).strip_edges().to_lower()
			if _quest_defs_by_id.has(qid):
				_states[qid] = _sanitize_state(String(raw_states[qid_v]))
	else:
		# Also gracefully accept flat {quest_id: state} dictionaries
		for qid_v in data.keys():
			var qid: String = String(qid_v).strip_edges().to_lower()
			if _quest_defs_by_id.has(qid):
				_states[qid] = _sanitize_state(String(data[qid_v]))

	var raw_via: Variant = data.get("completed_via", null)
	if typeof(raw_via) == TYPE_DICTIONARY:
		for qid_v in (raw_via as Dictionary).keys():
			var qid: String = String(qid_v).strip_edges().to_lower()
			if _quest_defs_by_id.has(qid):
				var via_s: String = String(raw_via[qid_v]).strip_edges()
				if not via_s.is_empty():
					_completed_via[qid] = via_s

	var raw_order: Variant = data.get("accepted_order", null)
	if typeof(raw_order) == TYPE_ARRAY:
		for item in (raw_order as Array):
			var qid: String = String(item).strip_edges().to_lower()
			if _quest_defs_by_id.has(qid) and not _accepted_order.has(qid):
				_accepted_order.append(qid)


# =============================================================================
# Internal Helpers
# =============================================================================

func _sanitize_state(raw: String) -> String:
	var s: String = raw.strip_edges().to_lower()
	if s == STATE_ACTIVE or s == STATE_COMPLETED:
		return s
	return STATE_AVAILABLE


func _build_quest_view(q_def: Dictionary) -> Dictionary:
	var qid: String = String(q_def["quest_id"])
	var st: String = String(_states.get(qid, STATE_AVAILABLE))
	var cos_id: String = String(q_def.get("reward_cosmetic", ""))
	var pat_id: String = String(q_def.get("reward_patina", ""))
	var xp_val: int = int(q_def.get("reward_xp", 100))
	return {
		"quest_id": qid,
		"id": qid,
		"city_id": String(q_def.get("city_id", "nyc_manhattan_lower")),
		"city_label": String(q_def.get("city_label", String(q_def.get("city_id", "NYC")).to_upper())),
		"npc_id": String(q_def.get("npc_id", "")),
		"trainer_id": String(q_def.get("npc_id", "")),
		"npc_name": String(q_def.get("npc_name", "Scout")),
		"npc_role": String(q_def.get("npc_role", "FIELD TRAINER")),
		"partner_species_id": String(q_def.get("partner_species_id", "")),
		"partner_species_name": String(q_def.get("partner_species_name", "")),
		"title": String(q_def.get("title", "Field Scan")),
		"description": String(q_def.get("description", String(q_def.get("subtitle", "")))),
		"short_objective": String(q_def.get("short_objective", String(q_def.get("subtitle", "")))),
		"scan_hint": String(q_def.get("scan_hint", "")),
		"required_materials": (q_def.get("required_materials", []) as Array).duplicate(),
		"required_archetypes": (q_def.get("required_archetypes", []) as Array).duplicate(),
		"required_channels": (q_def.get("required_channels", []) as Array).duplicate(),
		"required_events": (q_def.get("required_events", []) as Array).duplicate(),
		"reward_xp": xp_val,
		"reward_cosmetic": cos_id,
		"reward_cosmetic_label": String(q_def.get("reward_cosmetic_label", "")),
		"reward_patina": pat_id,
		"reward_patina_label": String(q_def.get("reward_patina_label", "")),
		"rewards": {
			"xp": xp_val,
			"cosmetic_id": cos_id,
			"cosmetic_label": String(q_def.get("reward_cosmetic_label", "")),
			"patina_id": pat_id,
			"patina_label": String(q_def.get("reward_patina_label", "")),
		},
		"state": st,
		"progress": 1 if st == STATE_COMPLETED else 0,
		"goal": 1,
		"completed_via": String(_completed_via.get(qid, "")),
	}


func _complete_quest_internal(quest_id: String, reason: String) -> Dictionary:
	_states[quest_id] = STATE_COMPLETED
	_completed_via[quest_id] = reason
	_accepted_order.erase(quest_id)
	var view: Dictionary = _build_quest_view(_quest_defs_by_id[quest_id] as Dictionary)
	quest_completed.emit(view)
	return view


func _extract_blueprint_scan_profile(bp: Dictionary) -> Dictionary:
	var tax: Dictionary = bp.get("taxonomy", {}) if typeof(bp.get("taxonomy", null)) == TYPE_DICTIONARY else {}
	var card: Dictionary = bp.get("origin_swatch_card", {}) if typeof(bp.get("origin_swatch_card", null)) == TYPE_DICTIONARY else {}

	var dom_mat: String = String(tax.get("dominant_material", bp.get("dominant_material", bp.get("material", "")))).strip_edges().to_lower()
	var chassis: String = String(tax.get("chassis_form", bp.get("chassis_form", ""))).strip_edges().to_lower()
	var order_s: String = String(tax.get("taxonomic_order", "")).strip_edges().to_lower()
	var origin_arch: String = String(bp.get("origin_archetype", bp.get("archetype", ""))).strip_edges().to_lower()
	var origin_lbl: String = String(card.get("generic_origin_label", bp.get("origin", ""))).strip_edges().to_lower()
	var disp_name: String = String(bp.get("display_name", "")).strip_edges().to_lower()
	var species_id: String = String(bp.get("species_id", bp.get("specimen_id", ""))).strip_edges().to_lower()
	var scan_city: String = normalize_city_id(String(bp.get("city_id", bp.get("discovery_location", ""))))

	var channels: Array[String] = []
	var raw_ch: Variant = bp.get("channel_tags", [])
	if typeof(raw_ch) == TYPE_ARRAY:
		for ch in (raw_ch as Array):
			var cs: String = String(ch).strip_edges().to_lower()
			if not cs.is_empty() and not channels.has(cs):
				channels.append(cs)
	var abls: Variant = bp.get("abilities", [])
	if typeof(abls) == TYPE_ARRAY:
		for ab_v in (abls as Array):
			if typeof(ab_v) != TYPE_DICTIONARY:
				continue
			var ab: Dictionary = ab_v
			var tags: Variant = ab.get("channel_tags", [])
			if typeof(tags) == TYPE_ARRAY:
				for t in (tags as Array):
					var ts: String = String(t).strip_edges().to_lower()
					if not ts.is_empty() and not channels.has(ts):
						channels.append(ts)
			var dag: Variant = ab.get("dag", {})
			if typeof(dag) == TYPE_DICTIONARY:
				var nodes: Variant = (dag as Dictionary).get("nodes", [])
				if typeof(nodes) == TYPE_ARRAY:
					for nd_v in (nodes as Array):
						if typeof(nd_v) == TYPE_DICTIONARY:
							var nc: String = String((nd_v as Dictionary).get("channel", "")).strip_edges().to_lower()
							if not nc.is_empty() and not channels.has(nc):
								channels.append(nc)

	var text_blob: String = " ".join(PackedStringArray([chassis, order_s, origin_arch, origin_lbl, disp_name, species_id]))
	return {
		"species_id": species_id,
		"dominant_material": dom_mat,
		"chassis_form": chassis,
		"origin_archetype": origin_arch,
		"text_blob": text_blob,
		"channels": channels,
		"city_id": scan_city,
	}


func _does_scan_match_quest(q_def: Dictionary, profile: Dictionary) -> bool:
	var dom_mat: String = String(profile["dominant_material"])
	var req_mats: Array = q_def.get("required_materials", [])
	for rm in req_mats:
		if not dom_mat.is_empty() and dom_mat == String(rm).to_lower():
			return true

	var text_blob: String = String(profile["text_blob"])
	var req_archs: Array = q_def.get("required_archetypes", [])
	for ra in req_archs:
		var key: String = String(ra).to_lower()
		if not key.is_empty() and text_blob.contains(key):
			return true

	var channels: Array = profile["channels"]
	var req_ch: Array = q_def.get("required_channels", [])
	for rc in req_ch:
		if channels.has(String(rc).to_lower()):
			return true

	return false


func _build_world_event_tokens(kind: String, payload: Dictionary, ev_city: String) -> Array[String]:
	var tokens: Array[String] = []
	match kind:
		"reaction":
			var rk: String = String(payload.get("reaction_kind", payload.get("reaction", payload.get("kind", payload.get("id", ""))))).strip_edges().to_upper()
			if not rk.is_empty():
				tokens.append("reaction:%s" % rk)
				if rk == "ELECTRIC_ARC_CHAIN":
					tokens.append("reaction:ARC_CHAIN")
				elif rk == "ARC_CHAIN":
					tokens.append("reaction:ELECTRIC_ARC_CHAIN")
				elif rk == "ACOUSTIC_RESONATE" or rk == "RESONANT_STRIKE":
					tokens.append("reaction:RESONANT_PULSE")
		"duel_win":
			if not ev_city.is_empty():
				tokens.append("duel_win:%s" % ev_city)
			tokens.append("duel_win")
		"weakpoint_break":
			tokens.append("weakpoint_break")
			if not ev_city.is_empty():
				tokens.append("weakpoint_break:%s" % ev_city)
		"raid_victory":
			if not ev_city.is_empty():
				tokens.append("raid_victory:%s" % ev_city)
			tokens.append("raid_victory")
			if int(payload.get("weakpoints_broken", 0)) > 0:
				tokens.append("weakpoint_break")
		_:
			var sub: String = String(payload.get("kind", payload.get("id", ""))).strip_edges()
			if not sub.is_empty():
				tokens.append("%s:%s" % [kind, sub])
			else:
				tokens.append(kind)
	return tokens


func _does_event_match_quest(q_def: Dictionary, kind: String, tokens: Array[String], ev_city: String, payload: Dictionary) -> bool:
	var req_events: Array = q_def.get("required_events", [])
	var q_city: String = String(q_def["city_id"])
	var q_npc: String = String(q_def["npc_id"])

	# Direct NPC duel match (e.g. beating Arthur completes Arthur's quest even if city_id omitted)
	if kind == "duel_win":
		var tid: String = String(payload.get("trainer_id", payload.get("npc_id", ""))).strip_edges().to_lower()
		if not tid.is_empty() and tid == q_npc:
			return true

	for req in req_events:
		var req_s: String = String(req)
		if tokens.has(req_s):
			# If this is a city-neutral reaction like RESONANT_PULSE shared between London & Seoul,
			# avoid completing another city's unaccepted quest when ev_city explicitly disagrees.
			if kind == "reaction" and not ev_city.is_empty() and ev_city != q_city and String(_states.get(String(q_def["quest_id"]), STATE_AVAILABLE)) != STATE_ACTIVE:
				continue
			if req_s == "weakpoint_break" and not ev_city.is_empty() and ev_city != q_city and String(_states.get(String(q_def["quest_id"]), STATE_AVAILABLE)) != STATE_ACTIVE:
				continue
			return true
	return false
