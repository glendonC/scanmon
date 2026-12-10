class_name GlobalCityRegistry
extends RefCounted
## Authoritative 14-City Global Registry Organized by 5 Continents ().
##
## Covers all 14 default global cities across 12 countries and 5 continents
## (Asia, Africa, Europe, South America, North America) while keeping Tokyo Shibuya
## intact as a bonus 15th portal destination so zero existing tests break.

const CONTINENT_ORDER: Array[String] = [
	"Asia",
	"Africa",
	"Europe",
	"South America",
	"North America",
]

const BASE_14_CITY_IDS: Array[String] = [
	"seoul_hongdae",
	"singapore_marina",
	"peshawar_bazaar",
	"nouakchott_atlantic",
	"london_soho",
	"rosario_parana",
	"santiago_lastarria",
	"manta_malecon",
	"nyc_manhattan_lower",
	"toronto_distillery",
	"san_salvador_centro",
	"austin_soco",
	"mexico_city_coyoacan",
	"san_francisco_bay",
]

const ALL_CITY_SPECS: Array[Dictionary] = [
	# === ASIA ===
	{
		"city_id": "seoul_hongdae",
		"name": "Seoul",
		"display_title": "Seoul — Hongdae & Hanok",
		"country": "South Korea",
		"continent": "Asia",
		"flag": "KR",
		"subtitle": "Hongdae Busking · Hanok Courtyard · Namsan Skyline",
		"builder_kind": "seoul",
		"is_base_14": true,
		"accent_hex": "#EE6318",
		"spawn_pos": Vector3(0.0, 0.0, 12.0),
		"plaza_elevation_y": 0.092,
		"default_tod": "day",
		"weather_kind": "gingko_breeze",
		"soundscape": "seoul_indie_plaza",
		"config_json": "res://assets/world/cities/seoul_hongdae.json",
		"landmark_glb": "res://assets/world/seoul/props/seoul_hanok_pavilion.glb",
		"splat_path": "res://assets/world/splats/seoul_hongdae.scsplat",
		"origin_wgs84": {"lat": 37.5563, "lon": 126.9236},
	},
	{
		"city_id": "singapore_marina",
		"name": "Singapore",
		"display_title": "Singapore — Marina & Supertrees",
		"country": "Singapore",
		"continent": "Asia",
		"flag": "SG",
		"subtitle": "Gardens Supertree Grove · Marina Bay · Peranakan Plaza",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#2EE0B8",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "tropical_mist",
		"soundscape": "singapore_gardens_bay",
		"config_json": "res://assets/world/cities/singapore_marina.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_singapore_supertree.glb",
		"splat_path": "res://assets/world/splats/singapore_marina.scsplat",
		"origin_wgs84": {"lat": 1.2816, "lon": 103.8636},
	},
	{
		"city_id": "peshawar_bazaar",
		"name": "Peshawar",
		"display_title": "Peshawar — Qissa Khwani Bazaar",
		"country": "Pakistan",
		"continent": "Asia",
		"flag": "PK",
		"subtitle": "Carved Timber Jharokas · Sandstone Arches · Spice Lanterns",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#E69B3A",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "warm_lantern_motes",
		"soundscape": "peshawar_bazaar_courtyard",
		"config_json": "res://assets/world/cities/peshawar_bazaar.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_peshawar_jharoka_arch.glb",
		"splat_path": "res://assets/world/splats/peshawar_bazaar.scsplat",
		"origin_wgs84": {"lat": 34.0083, "lon": 71.5785},
	},
	# === AFRICA ===
	{
		"city_id": "nouakchott_atlantic",
		"name": "Nouakchott",
		"display_title": "Nouakchott — Atlantic Boardwalk",
		"country": "Mauritania",
		"continent": "Africa",
		"flag": "MR",
		"subtitle": "Ochre Saharan Arches · Painted Pirogues · Market Awnings",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#E8A648",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "saharan_breeze",
		"soundscape": "nouakchott_atlantic_surf",
		"config_json": "res://assets/world/cities/nouakchott_atlantic.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_nouakchott_pirogue_arch.glb",
		"splat_path": "res://assets/world/splats/nouakchott_atlantic.scsplat",
		"origin_wgs84": {"lat": 18.0858, "lon": -15.9785},
	},
	# === EUROPE ===
	{
		"city_id": "london_soho",
		"name": "London",
		"display_title": "London — Soho & Chinatown",
		"country": "United Kingdom",
		"continent": "Europe",
		"flag": "GB",
		"subtitle": "Gerrard St Paifang · Soho Pubs · Shard Skyline",
		"builder_kind": "london",
		"is_base_14": true,
		"accent_hex": "#C8262E",
		"spawn_pos": Vector3(0.0, 0.0, 12.0),
		"plaza_elevation_y": 0.094,
		"default_tod": "noon",
		"weather_kind": "london_drizzle",
		"soundscape": "london_soho_rain",
		"config_json": "res://assets/world/cities/london_soho.json",
		"landmark_glb": "res://assets/world/london/props/london_chinatown_paifang.glb",
		"splat_path": "res://assets/world/splats/london_soho.scsplat",
		"origin_wgs84": {"lat": 51.51175, "lon": -0.13125},
	},
	# === SOUTH AMERICA ===
	{
		"city_id": "rosario_parana",
		"name": "Rosario",
		"display_title": "Rosario — Flag Memorial & Paraná",
		"country": "Argentina",
		"continent": "South America",
		"flag": "AR",
		"subtitle": "Travertine Colonnade · Paraná Rambla · Jacaranda Plaza",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#6BC4EE",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "jacaranda_petals",
		"soundscape": "rosario_riverfront_breeze",
		"config_json": "res://assets/world/cities/rosario_parana.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_rosario_flag_memorial.glb",
		"splat_path": "res://assets/world/splats/rosario_parana.scsplat",
		"origin_wgs84": {"lat": -32.9477, "lon": -60.6305},
	},
	{
		"city_id": "santiago_lastarria",
		"name": "Santiago",
		"display_title": "Santiago — Barrio Lastarria",
		"country": "Chile",
		"continent": "South America",
		"flag": "CL",
		"subtitle": "Neoclassical Facades · Tiled Paseo · Snow-Capped Andes",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#8AB8EC",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "andes_crisp_air",
		"soundscape": "santiago_lastarria_paseo",
		"config_json": "res://assets/world/cities/santiago_lastarria.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_santiago_lastarria_arch.glb",
		"splat_path": "res://assets/world/splats/santiago_lastarria.scsplat",
		"origin_wgs84": {"lat": -33.4389, "lon": -70.6414},
	},
	{
		"city_id": "manta_malecon",
		"name": "Manta",
		"display_title": "Manta — Playa Murciélago Malecón",
		"country": "Ecuador",
		"continent": "South America",
		"flag": "EC",
		"subtitle": "Pacific Malecón Boardwalk · Palm Plaza · Harbor Boats",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#34C4D8",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "pacific_sea_breeze",
		"soundscape": "manta_pacific_malecon",
		"config_json": "res://assets/world/cities/manta_malecon.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_manta_malecon_sail.glb",
		"splat_path": "res://assets/world/splats/manta_malecon.scsplat",
		"origin_wgs84": {"lat": -0.9419, "lon": -80.7311},
	},
	# === NORTH AMERICA ===
	{
		"city_id": "nyc_manhattan_lower",
		"name": "New York City",
		"display_title": "New York City — Lower Manhattan",
		"country": "United States",
		"continent": "North America",
		"flag": "US",
		"subtitle": "Wash Sq · West Village · SoHo · Astor Pl · 360° Skyline",
		"builder_kind": "nyc",
		"is_base_14": true,
		"accent_hex": "#D9A736",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.044,
		"default_tod": "afternoon",
		"weather_kind": "manhattan_steam",
		"soundscape": "nyc_village_plaza",
		"config_json": "res://assets/world/cities/nyc_manhattan_lower.json",
		"landmark_glb": "res://assets/world/props/washington_square_fountain.glb",
		"splat_path": "res://assets/world/splats/nyc_manhattan_lower.scsplat",
		"origin_wgs84": {"lat": 40.730823, "lon": -73.997332},
	},
	{
		"city_id": "toronto_distillery",
		"name": "Toronto",
		"display_title": "Toronto — Distillery & Kensington",
		"country": "Canada",
		"continent": "North America",
		"flag": "CA",
		"subtitle": "Heritage Brick Plaza · Streetcar Tracks · CN Tower Skyline",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#D85848",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "maple_breeze",
		"soundscape": "toronto_streetcar_plaza",
		"config_json": "res://assets/world/cities/toronto_distillery.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_toronto_distillery_arch.glb",
		"splat_path": "res://assets/world/splats/toronto_distillery.scsplat",
		"origin_wgs84": {"lat": 43.6503, "lon": -79.3596},
	},
	{
		"city_id": "san_salvador_centro",
		"name": "San Salvador",
		"display_title": "San Salvador — Centro Histórico",
		"country": "El Salvador",
		"continent": "North America",
		"flag": "SV",
		"subtitle": "Palacio Nacional Colonnade · Plaza Barrios · Volcano Vista",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#54B6E8",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "tropical_breeze",
		"soundscape": "san_salvador_plaza",
		"config_json": "res://assets/world/cities/san_salvador_centro.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_san_salvador_palacio.glb",
		"splat_path": "res://assets/world/splats/san_salvador_centro.scsplat",
		"origin_wgs84": {"lat": 13.6976, "lon": -89.1914},
	},
	{
		"city_id": "austin_soco",
		"name": "Austin",
		"display_title": "Austin — South Congress",
		"country": "United States",
		"continent": "North America",
		"flag": "US",
		"subtitle": "SoCo Neon Music Strip · Live-Oak Courtyard · Congress Skyline",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#FF7A3C",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "warm_firefly_motes",
		"soundscape": "austin_soco_guitar",
		"config_json": "res://assets/world/cities/austin_soco.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_austin_soco_marquee.glb",
		"splat_path": "res://assets/world/splats/austin_soco.scsplat",
		"origin_wgs84": {"lat": 30.2496, "lon": -97.7495},
	},
	{
		"city_id": "mexico_city_coyoacan",
		"name": "Mexico City",
		"display_title": "Mexico City — Coyoacán & Roma",
		"country": "Mexico",
		"continent": "North America",
		"flag": "MX",
		"subtitle": "Terracotta Plaza · Papel Picado · Jacaranda Canopy",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#E66444",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "jacaranda_petals",
		"soundscape": "cdmx_coyoacan_plaza",
		"config_json": "res://assets/world/cities/mexico_city_coyoacan.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_mexico_city_kiosco.glb",
		"splat_path": "res://assets/world/splats/mexico_city_coyoacan.scsplat",
		"origin_wgs84": {"lat": 19.3497, "lon": -99.1622},
	},
	{
		"city_id": "san_francisco_bay",
		"name": "San Francisco",
		"display_title": "San Francisco — Victorian & Bay",
		"country": "United States",
		"continent": "North America",
		"flag": "US",
		"subtitle": "Victorian Bay Plaza · Cable-Car Tracks · Golden Gate Horizon",
		"builder_kind": "regional",
		"is_base_14": true,
		"accent_hex": "#D84836",
		"spawn_pos": Vector3(0.0, 0.0, 14.0),
		"plaza_elevation_y": 0.08,
		"default_tod": "afternoon",
		"weather_kind": "bay_coastal_mist",
		"soundscape": "sf_cable_car_bell",
		"config_json": "res://assets/world/cities/san_francisco_bay.json",
		"landmark_glb": "res://assets/world/cities/landmarks/landmark_sf_cablecar_victorian.glb",
		"splat_path": "res://assets/world/splats/san_francisco_bay.scsplat",
		"origin_wgs84": {"lat": 37.7955, "lon": -122.4119},
	},
	# === BONUS 15th PORTAL DESTINATION (Preserves 100% Tokyo Shibuya Compatibility!) ===
	{
		"city_id": "tokyo_shibuya",
		"name": "Tokyo",
		"display_title": "Tokyo — Shibuya & Cat St",
		"country": "Japan",
		"continent": "Asia",
		"flag": "JP",
		"subtitle": "Scramble Crossing · Sakura Plaza · Bonus Portal",
		"builder_kind": "tokyo",
		"is_base_14": false,
		"accent_hex": "#FF3B6B",
		"spawn_pos": Vector3(-12.5, 0.0, 15.5),
		"plaza_elevation_y": 0.0,
		"default_tod": "afternoon",
		"weather_kind": "sakura_petals",
		"soundscape": "tokyo_shibuya_scramble",
		"config_json": "res://assets/world/cities/tokyo_shibuya.json",
		"landmark_glb": "res://assets/world/tokyo/props/tokyo_torii_gate.glb",
		"splat_path": "res://assets/world/splats/tokyo_shibuya.scsplat",
		"origin_wgs84": {"lat": 35.659482, "lon": 139.700559},
	},
]


static func get_all_cities(include_bonus_tokyo: bool = true) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spec in ALL_CITY_SPECS:
		if not include_bonus_tokyo and not bool(spec.get("is_base_14", true)):
			continue
		out.append(spec.duplicate(true))
	return out


static func get_base_14_cities() -> Array[Dictionary]:
	return get_all_cities(false)


static func get_cities_by_continent(include_bonus_tokyo: bool = true) -> Dictionary:
	var grouped: Dictionary = {}
	for cont in CONTINENT_ORDER:
		grouped[cont] = []
	for spec in ALL_CITY_SPECS:
		if not include_bonus_tokyo and not bool(spec.get("is_base_14", true)):
			continue
		var c: String = String(spec.get("continent", "North America"))
		if not grouped.has(c):
			grouped[c] = []
		(grouped[c] as Array).append(spec.duplicate(true))
	return grouped


static func get_city_spec(raw_city_id: String) -> Dictionary:
	var norm: String = normalize_city_id(raw_city_id)
	for spec in ALL_CITY_SPECS:
		if String(spec.get("city_id", "")) == norm:
			return spec.duplicate(true)
	return ALL_CITY_SPECS[8].duplicate(true)  # NYC fallback


static func is_regional_city(raw_city_id: String) -> bool:
	var spec := get_city_spec(raw_city_id)
	return String(spec.get("builder_kind", "")) == "regional"


static func normalize_city_id(raw_city_id: String) -> String:
	var k := raw_city_id.strip_edges().to_lower()
	match k:
		"nyc", "manhattan", "new_york", "new york", "new_york_city", "washington_sq", "nyc_manhattan_lower":
			return "nyc_manhattan_lower"
		"seoul", "hongdae", "seoul_hongdae", "seoul_hongdae_hanok":
			return "seoul_hongdae"
		"singapore", "marina", "marina_bay", "supertree", "singapore_marina":
			return "singapore_marina"
		"peshawar", "qissa_khwani", "peshawar_bazaar":
			return "peshawar_bazaar"
		"nouakchott", "mauritania", "nouakchott_atlantic":
			return "nouakchott_atlantic"
		"london", "soho", "london_soho", "london_soho_chinatown":
			return "london_soho"
		"rosario", "parana", "rosario_parana":
			return "rosario_parana"
		"santiago", "lastarria", "santiago_lastarria":
			return "santiago_lastarria"
		"manta", "malecon", "ecuador", "manta_malecon":
			return "manta_malecon"
		"toronto", "distillery", "kensington", "toronto_distillery":
			return "toronto_distillery"
		"san_salvador", "el_salvador", "san_salvador_centro":
			return "san_salvador_centro"
		"austin", "soco", "south_congress", "austin_soco":
			return "austin_soco"
		"mexico_city", "cdmx", "coyoacan", "roma_norte", "mexico_city_coyoacan":
			return "mexico_city_coyoacan"
		"san_francisco", "sf", "bay", "san_francisco_bay":
			return "san_francisco_bay"
		"tokyo", "shibuya", "tokyo_shibuya", "tokyo_shibuya_scramble_cat_street":
			return "tokyo_shibuya"
		_:
			return "nyc_manhattan_lower"


static func get_next_city_id(current_city_id: String, include_bonus_tokyo: bool = true) -> String:
	var norm: String = normalize_city_id(current_city_id)
	var cities := get_all_cities(include_bonus_tokyo)
	for i in range(cities.size()):
		if String(cities[i].get("city_id", "")) == norm:
			return String(cities[(i + 1) % cities.size()].get("city_id", "nyc_manhattan_lower"))
	return "nyc_manhattan_lower"
