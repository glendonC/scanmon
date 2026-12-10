class_name NPCPersonaCatalog
extends RefCounted
## Data-Driven Global City NPC Persona, Patrol Spec & Dialogue Catalog ().
##
## Loads `res://assets/world/npc_personas.v1.json` once and hydrates typed
## Godot `Vector3` / `Color` fields so adding new cities or NPCs requires zero
## GDScript duplication across `NYCNPCTrainers`, `GlobalCityTrainers`, and
## `NPCDialogueOverlay`.

const CATALOG_PATH: String = "res://assets/world/npc_personas.v1.json"

const _OUTFIT_COLOR_KEYS: PackedStringArray = [
	"coat", "scarf", "trousers", "shoes", "skin", "hair", "bag",
]

const _DIALOGUE_COLOR_KEYS: PackedStringArray = [
	"accent", "skin", "skin_shadow", "hair", "hair_hi", "coat", "coat_lapel", "scarf",
]

static var _loaded: bool = false
static var _silhouettes: Dictionary = {}
static var _trainer_personas: Dictionary = {}
static var _city_specs: Dictionary = {}
static var _dialogue_profiles: Dictionary = {}


static func clear_cache() -> void:
	_loaded = false
	_silhouettes.clear()
	_trainer_personas.clear()
	_city_specs.clear()
	_dialogue_profiles.clear()


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(CATALOG_PATH):
		push_warning("NPCPersonaCatalog: missing %s" % CATALOG_PATH)
		return
	var text: String = FileAccess.get_file_as_string(CATALOG_PATH)
	if text.is_empty():
		return
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("NPCPersonaCatalog: invalid JSON in %s" % CATALOG_PATH)
		return
	var root: Dictionary = parsed as Dictionary

	# 1. Silhouette profiles
	var raw_sil: Variant = root.get("silhouette_profiles", {})
	if typeof(raw_sil) == TYPE_DICTIONARY:
		for k in (raw_sil as Dictionary).keys():
			var entry: Variant = (raw_sil as Dictionary)[k]
			if typeof(entry) == TYPE_DICTIONARY:
				_silhouettes[String(k)] = (entry as Dictionary).duplicate(true)

	# 2. Trainer personas (ALL_TRAINER_PERSONAS equivalent)
	var raw_pers: Variant = root.get("trainer_personas", {})
	if typeof(raw_pers) == TYPE_DICTIONARY:
		for k in (raw_pers as Dictionary).keys():
			var entry: Variant = (raw_pers as Dictionary)[k]
			if typeof(entry) == TYPE_DICTIONARY:
				_trainer_personas[String(k)] = _hydrate_trainer_record(entry as Dictionary)

	# 3. Per-city patrol & spawn specs
	var raw_cities: Variant = root.get("city_trainer_specs", {})
	if typeof(raw_cities) == TYPE_DICTIONARY:
		for cid in (raw_cities as Dictionary).keys():
			var arr_v: Variant = (raw_cities as Dictionary)[cid]
			if typeof(arr_v) != TYPE_ARRAY:
				continue
			var out_specs: Array[Dictionary] = []
			for item in (arr_v as Array):
				if typeof(item) == TYPE_DICTIONARY:
					out_specs.append(_hydrate_trainer_record(item as Dictionary))
			_city_specs[String(cid)] = out_specs

	# 4. Dialogue profiles (NPC_PROFILES equivalent)
	var raw_dlg: Variant = root.get("dialogue_profiles", {})
	if typeof(raw_dlg) == TYPE_DICTIONARY:
		for k in (raw_dlg as Dictionary).keys():
			var entry: Variant = (raw_dlg as Dictionary)[k]
			if typeof(entry) == TYPE_DICTIONARY:
				_dialogue_profiles[String(k)] = _hydrate_dialogue_profile(entry as Dictionary)


static func _to_vec3(v: Variant) -> Vector3:
	if v is Vector3:
		return v as Vector3
	if typeof(v) == TYPE_ARRAY:
		var a: Array = v as Array
		if a.size() >= 3:
			return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


static func _to_color(v: Variant, fallback: Color = Color.WHITE) -> Color:
	if v is Color:
		return v as Color
	if typeof(v) == TYPE_STRING:
		return Color(String(v))
	return fallback


static func _hydrate_trainer_record(raw: Dictionary) -> Dictionary:
	var d: Dictionary = raw.duplicate(true)
	if d.has("spawn_pos"):
		d["spawn_pos"] = _to_vec3(d["spawn_pos"])
	if d.has("beacon_color"):
		d["beacon_color"] = _to_color(d["beacon_color"], Color("#F5A642"))
	if d.has("outfit") and typeof(d["outfit"]) == TYPE_DICTIONARY:
		var out_raw: Dictionary = d["outfit"] as Dictionary
		var out_col: Dictionary = {}
		for ck in out_raw.keys():
			var cks: String = String(ck)
			if _OUTFIT_COLOR_KEYS.has(cks):
				out_col[cks] = _to_color(out_raw[ck], Color.WHITE)
			else:
				out_col[cks] = out_raw[ck]
		d["outfit"] = out_col
	for wp_key in ["primary_waypoints", "secondary_waypoints"]:
		if d.has(wp_key) and typeof(d[wp_key]) == TYPE_ARRAY:
			var pts: Array = []
			for pt in (d[wp_key] as Array):
				pts.append(_to_vec3(pt))
			d[wp_key] = pts
	return d


static func _hydrate_dialogue_profile(raw: Dictionary) -> Dictionary:
	var d: Dictionary = raw.duplicate(true)
	for ck in _DIALOGUE_COLOR_KEYS:
		if d.has(ck):
			d[ck] = _to_color(d[ck], Color.WHITE)
	return d


static func get_silhouette_profiles() -> Dictionary:
	_ensure_loaded()
	return _silhouettes


static func get_silhouette_profile(trainer_id: String) -> Dictionary:
	_ensure_loaded()
	return (_silhouettes.get(trainer_id, {}) as Dictionary)


static func get_all_trainer_personas() -> Dictionary:
	_ensure_loaded()
	return _trainer_personas


static func get_trainer_persona(trainer_id: String) -> Dictionary:
	_ensure_loaded()
	return (_trainer_personas.get(trainer_id, {}) as Dictionary)


static func has_trainer_persona(trainer_id: String) -> bool:
	_ensure_loaded()
	return _trainer_personas.has(trainer_id)


static func get_city_trainer_specs(city_id: String) -> Array[Dictionary]:
	_ensure_loaded()
	var res: Array[Dictionary] = []
	var arr: Variant = _city_specs.get(city_id, [])
	if typeof(arr) == TYPE_ARRAY:
		for item in (arr as Array):
			if typeof(item) == TYPE_DICTIONARY:
				res.append((item as Dictionary).duplicate(true))
	return res


static func get_dialogue_profile(trainer_id: String) -> Dictionary:
	_ensure_loaded()
	if _dialogue_profiles.has(trainer_id):
		return (_dialogue_profiles[trainer_id] as Dictionary).duplicate(true)
	return {}


static func has_dialogue_profile(trainer_id: String) -> bool:
	_ensure_loaded()
	return _dialogue_profiles.has(trainer_id)


static func get_all_dialogue_profiles() -> Dictionary:
	_ensure_loaded()
	return _dialogue_profiles
