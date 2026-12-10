class_name CityCuriosityProps
extends Node3D
## Interactive Regional Curiosity Props & World Toys Across ALL 14+1 Global Cities ().
##
## Sculpted 100% from pure procedural `ArrayMesh` geometry (0 raw Godot PrimitiveMesh instances!).
## Approaching & interacting (`[F]`) or striking them with a matching elemental channel triggers
## tactile world reactions (steam plumes, busker harmonic chords, kinetic sparks, prism sunbeams),
## awards Discovery & Evolution XP, and displays regional cultural lore.
## Cleanly disposes previous city nodes on city switch -> 0 cross-city collider leaks & 0 orphans.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")

signal curiosity_triggered(result: Dictionary)

const INTERACT_COOLDOWN_S: float = 5.5
const BASE_XP_REWARD: int = 25
const CHANNEL_MATCH_XP_REWARD: int = 40

# 3-4 signature interactive regional curiosity props for EVERY city in GlobalCityRegistry!
const CITY_CURIOSITY_SPECS: Dictionary = {
	"nyc_manhattan_lower": [
		{
			"id": "nyc_fire_alarm_callbox",
			"name": "Vintage Fire-Alarm Callbox",
			"kind": "pillar_bell",
			"channel": "Electric",
			"reaction_kind": "electric_chime",
			"pos": Vector3(4.6, 0.05, -6.2),
			"accent": "#E04832",
			"lore": "1924 cast-iron telegraph box — still hums with Manhattan's subterranean grid.",
		},
		{
			"id": "nyc_brass_hydrant_valve",
			"name": "Village Brass Hydrant",
			"kind": "hydrant_valve",
			"channel": "Fluid",
			"reaction_kind": "steam_plume",
			"pos": Vector3(11.6, 0.05, -5.0),
			"accent": "#D89A38",
			"lore": "Pressurized Croton aqueduct standpipe — favorite perch of thermal vessels.",
		},
		{
			"id": "nyc_park_chess_table",
			"name": "Wash Sq Chess Table",
			"kind": "chess_pedestal",
			"channel": "Kinetic",
			"reaction_kind": "kinetic_sparks",
			"pos": Vector3(-3.8, 0.05, 5.6),
			"accent": "#C8B89A",
			"lore": "Chipped granite blitz board where Village hustlers trade Scanmon tactics.",
		},
		{
			"id": "nyc_arch_resonator",
			"name": "Arch Harmonic Resonator",
			"kind": "arch_resonator",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(0.4, 0.05, -13.6),
			"accent": "#F5B841",
			"lore": "Tuckahoe marble acoustic focal point — doubles every street jazz chord.",
		},
	],
	"seoul_hongdae": [
		{
			"id": "seoul_cassette_boombox",
			"name": "Hongdae Cassette Boombox",
			"kind": "boombox_deck",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(-4.2, 0.10, 7.6),
			"accent": "#EE6318",
			"lore": "Dual-deck 90s indie tape rig spinning Hongdae busker demos on loop.",
		},
		{
			"id": "seoul_pocha_lantern",
			"name": "Pocha Silk Lantern",
			"kind": "lantern_post",
			"channel": "Thermal",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(5.0, 0.10, 8.0),
			"accent": "#F5A642",
			"lore": "Warm cheongsachorong lantern marking late-night tteokbokki stalls.",
		},
		{
			"id": "seoul_hanok_bell",
			"name": "Hanok Courtyard Bell",
			"kind": "pillar_bell",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(-5.6, 0.10, -2.4),
			"accent": "#34D399",
			"lore": "Cast bronze wind bell hung beneath curved giwa roof eaves.",
		},
		{
			"id": "seoul_tube_amp",
			"name": "Busker Vacuum Amp",
			"kind": "boombox_deck",
			"channel": "Electric",
			"reaction_kind": "electric_chime",
			"pos": Vector3(6.2, 0.10, -1.8),
			"accent": "#38BDF8",
			"lore": "Glowing vacuum-tube combo amp crackling with pentatonic harmonics.",
		},
	],
	"london_soho": [
		{
			"id": "london_k6_callbox",
			"name": "Soho Telegraph Relay",
			"kind": "pillar_bell",
			"channel": "Electric",
			"reaction_kind": "electric_chime",
			"pos": Vector3(-4.6, 0.10, 7.2),
			"accent": "#C8262E",
			"lore": "Pillar-box red iron relay humming beneath Soho's rain-slick cobblestones.",
		},
		{
			"id": "london_gerrard_lantern",
			"name": "Gerrard St Lantern Stand",
			"kind": "lantern_post",
			"channel": "Thermal",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(5.2, 0.10, 6.8),
			"accent": "#F59E0B",
			"lore": "Silk Chinatown lantern casting crimson shimmer through London drizzle.",
		},
		{
			"id": "london_wardour_amp",
			"name": "Wardour St Guitar Stack",
			"kind": "boombox_deck",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(4.2, 0.10, -3.4),
			"accent": "#D8A658",
			"lore": "Vintage British valve amplifier steeped in five decades of Soho gigs.",
		},
	],
	"tokyo_shibuya": [
		{
			"id": "tokyo_catst_gacha",
			"name": "Cat St Capsule Beacon",
			"kind": "pillar_bell",
			"channel": "Kinetic",
			"reaction_kind": "kinetic_sparks",
			"pos": Vector3(-7.4, 0.06, 11.2),
			"accent": "#FF3B6B",
			"lore": "Mechanical brass-crank capsule dispenser prized by urban collectors.",
		},
		{
			"id": "tokyo_suzu_resonator",
			"name": "Shibuya Bronze Suzu",
			"kind": "arch_resonator",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(5.2, 0.06, 11.4),
			"accent": "#F5B841",
			"lore": "Hand-hammered shrine bell ringing crisp over Scramble Crossing.",
		},
		{
			"id": "tokyo_izakaya_lantern",
			"name": "Nonbei Chōchin Lantern",
			"kind": "lantern_post",
			"channel": "Optical",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(-3.2, 0.06, 4.6),
			"accent": "#FB7185",
			"lore": "Hand-lettered paper lantern glowing warm against Shibuya neon.",
		},
	],
	"singapore_marina": [
		{
			"id": "sg_supertree_resonator",
			"name": "Supertree Solar Resonator",
			"kind": "arch_resonator",
			"channel": "Optical",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(-4.8, 0.09, 8.2),
			"accent": "#2EE0B8",
			"lore": "Photovoltaic vertical-garden chime harvesting equatorial sunlight.",
		},
		{
			"id": "sg_peranakan_lantern",
			"name": "Peranakan Porcelain Lamp",
			"kind": "lantern_post",
			"channel": "Thermal",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(5.4, 0.09, 7.8),
			"accent": "#F472B6",
			"lore": "Enamel-glazed lantern patterned with Straits botanical motifs.",
		},
		{
			"id": "sg_marina_mist_valve",
			"name": "Gardens Cooling Valve",
			"kind": "hydrant_valve",
			"channel": "Fluid",
			"reaction_kind": "steam_plume",
			"pos": Vector3(0.4, 0.09, 3.8),
			"accent": "#38BDF8",
			"lore": "Tropical conservatory mist nozzle releasing crisp cloud plumes.",
		},
	],
	"peshawar_bazaar": [
		{
			"id": "pk_spice_brazier",
			"name": "Carved Spice Brazier",
			"kind": "brazier_bowl",
			"channel": "Thermal",
			"reaction_kind": "steam_plume",
			"pos": Vector3(-4.6, 0.09, 8.2),
			"accent": "#E69B3A",
			"lore": "Hammered Peshawar copper brazier fragrant with cardamom and cedar.",
		},
		{
			"id": "pk_storyteller_drum",
			"name": "Qissa Khwani Resonator",
			"kind": "arch_resonator",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(5.0, 0.09, 8.0),
			"accent": "#F5B841",
			"lore": "Bazaar of Storytellers acoustic stand echoing centuries of folk tales.",
		},
		{
			"id": "pk_samovar_valve",
			"name": "Copper Kahwa Samovar",
			"kind": "hydrant_valve",
			"channel": "Fluid",
			"reaction_kind": "steam_plume",
			"pos": Vector3(0.0, 0.09, 3.6),
			"accent": "#D97706",
			"lore": "Engraved green-tea samovar steaming gently beside carved jharokas.",
		},
	],
	"nouakchott_atlantic": [
		{
			"id": "mr_harbor_lantern",
			"name": "Atlantic Pirogue Lantern",
			"kind": "lantern_post",
			"channel": "Optical",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(-4.8, 0.09, 8.2),
			"accent": "#E8A648",
			"lore": "Brass sea-salt lantern guiding painted wooden pirogues home at dusk.",
		},
		{
			"id": "mr_tea_brazier",
			"name": "Saharan Mint Brazier",
			"kind": "brazier_bowl",
			"channel": "Thermal",
			"reaction_kind": "steam_plume",
			"pos": Vector3(5.0, 0.09, 7.8),
			"accent": "#EA580C",
			"lore": "Three-pour Mauritanian atay ember bowl warming the coastal breeze.",
		},
		{
			"id": "mr_tide_bell",
			"name": "Boardwalk Tide Bell",
			"kind": "pillar_bell",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(0.2, 0.09, 3.6),
			"accent": "#38BDF8",
			"lore": "Weathered bronze bell tuned to the swell of the Atlantic surf.",
		},
	],
	"rosario_parana": [
		{
			"id": "ar_parana_sundial",
			"name": "Paraná River Sundial",
			"kind": "sundial_gnomon",
			"channel": "Optical",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(-4.6, 0.09, 8.2),
			"accent": "#6BC4EE",
			"lore": "Travertine riverfront gnomon aligned with the Flag Memorial spire.",
		},
		{
			"id": "ar_bandoneon_amp",
			"name": "Rambla Bandoneón Rig",
			"kind": "boombox_deck",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(5.2, 0.09, 8.0),
			"accent": "#A855F7",
			"lore": "Warm wooden street amplifier cradling jacaranda-season tango chords.",
		},
		{
			"id": "ar_plaza_chess",
			"name": "Jacaranda Chess Pedestal",
			"kind": "chess_pedestal",
			"channel": "Kinetic",
			"reaction_kind": "kinetic_sparks",
			"pos": Vector3(0.2, 0.09, 3.8),
			"accent": "#C084FC",
			"lore": "Stone plaza board dusted with purple jacaranda blossoms.",
		},
	],
	"santiago_lastarria": [
		{
			"id": "cl_andean_sundial",
			"name": "Andean Bronze Sundial",
			"kind": "sundial_gnomon",
			"channel": "Optical",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(-4.6, 0.09, 8.2),
			"accent": "#8AB8EC",
			"lore": "Copper-and-lapis sundial catching crisp snow-glint from the Cordillera.",
		},
		{
			"id": "cl_lastarria_vinyl",
			"name": "Lastarria Vinyl Post",
			"kind": "boombox_deck",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(5.2, 0.09, 7.8),
			"accent": "#F59E0B",
			"lore": "Sidewalk record-fair listening deck echoing down the tiled paseo.",
		},
		{
			"id": "cl_terracotta_chess",
			"name": "Paseo Chess Table",
			"kind": "chess_pedestal",
			"channel": "Kinetic",
			"reaction_kind": "kinetic_sparks",
			"pos": Vector3(0.2, 0.09, 3.6),
			"accent": "#E07A52",
			"lore": "Handmade terracotta tile table outside Lastarria bookstalls.",
		},
	],
	"manta_malecon": [
		{
			"id": "ec_pacific_prism",
			"name": "Malecón Lighthouse Prism",
			"kind": "lantern_post",
			"channel": "Optical",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(-4.8, 0.09, 8.2),
			"accent": "#34C4D8",
			"lore": "Fresnel harbor lens splitting equatorial sunset rays over Playa Murciélago.",
		},
		{
			"id": "ec_harbor_bell",
			"name": "Manta Harbor Tide Bell",
			"kind": "pillar_bell",
			"channel": "Fluid",
			"reaction_kind": "steam_plume",
			"pos": Vector3(5.0, 0.09, 7.8),
			"accent": "#38BDF8",
			"lore": "Salt-patinated brass bell chiming when tuna trawlers clear the jetty.",
		},
		{
			"id": "ec_marimba_arch",
			"name": "Coastal Marimba Stand",
			"kind": "arch_resonator",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(0.2, 0.09, 3.6),
			"accent": "#34D399",
			"lore": "Bamboo-and-chonta resonator tuned to Pacific coastal rhythms.",
		},
	],
	"toronto_distillery": [
		{
			"id": "ca_copper_valve",
			"name": "Distillery Copper Valve",
			"kind": "hydrant_valve",
			"channel": "Thermal",
			"reaction_kind": "steam_plume",
			"pos": Vector3(-4.6, 0.09, 8.2),
			"accent": "#D85848",
			"lore": "Victorian heritage brick steam wheel polished bright by generations.",
		},
		{
			"id": "ca_streetcar_gong",
			"name": "Streetcar Brass Gong",
			"kind": "pillar_bell",
			"channel": "Electric",
			"reaction_kind": "electric_chime",
			"pos": Vector3(5.2, 0.09, 7.8),
			"accent": "#EF4444",
			"lore": "Overhead-catenary brass warning bell lifted from a classic TTC car.",
		},
		{
			"id": "ca_kensington_deck",
			"name": "Kensington Tape Deck",
			"kind": "boombox_deck",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(0.2, 0.09, 3.6),
			"accent": "#F5B841",
			"lore": "Market-corner stereo stack pumping warm bass beneath maple trees.",
		},
	],
	"san_salvador_centro": [
		{
			"id": "sv_barrios_sundial",
			"name": "Plaza Barrios Compass",
			"kind": "sundial_gnomon",
			"channel": "Optical",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(-4.6, 0.09, 8.2),
			"accent": "#54B6E8",
			"lore": "Bronze compass stone sighting the volcano ridge above Centro Histórico.",
		},
		{
			"id": "sv_volcanic_brazier",
			"name": "Basalt Ember Brazier",
			"kind": "brazier_bowl",
			"channel": "Thermal",
			"reaction_kind": "steam_plume",
			"pos": Vector3(5.2, 0.09, 7.8),
			"accent": "#F97316",
			"lore": "Carved volcanic basalt bowl radiating steady highland warmth.",
		},
		{
			"id": "sv_marimba_resonator",
			"name": "Palacio Acoustic Arch",
			"kind": "arch_resonator",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(0.2, 0.09, 3.6),
			"accent": "#34D399",
			"lore": "Neoclassical brass resonance chime singing beneath the colonnade.",
		},
	],
	"austin_soco": [
		{
			"id": "tx_soco_tube_amp",
			"name": "SoCo Porch Tube Amp",
			"kind": "boombox_deck",
			"channel": "Electric",
			"reaction_kind": "electric_chime",
			"pos": Vector3(-4.8, 0.09, 8.2),
			"accent": "#FF7A3C",
			"lore": "Tweed-wrapped South Congress amp humming with warm spring reverb.",
		},
		{
			"id": "tx_neon_lantern",
			"name": "Live-Oak Neon Post",
			"kind": "lantern_post",
			"channel": "Optical",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(5.2, 0.09, 7.8),
			"accent": "#FB923C",
			"lore": "Hand-bent amber neon beacon beneath century-old Texas live oaks.",
		},
		{
			"id": "tx_barton_valve",
			"name": "Limestone Spring Valve",
			"kind": "hydrant_valve",
			"channel": "Fluid",
			"reaction_kind": "steam_plume",
			"pos": Vector3(0.2, 0.09, 3.6),
			"accent": "#38BDF8",
			"lore": "Cool Edwards Aquifer fountain nozzle misting the sunbaked plaza.",
		},
	],
	"mexico_city_coyoacan": [
		{
			"id": "mx_talavera_valve",
			"name": "Talavera Fountain Valve",
			"kind": "hydrant_valve",
			"channel": "Fluid",
			"reaction_kind": "steam_plume",
			"pos": Vector3(-4.6, 0.09, 8.2),
			"accent": "#38BDF8",
			"lore": "Cobalt-and-ivory ceramic valve bubbling in the heart of Coyoacán.",
		},
		{
			"id": "mx_papel_lantern",
			"name": "Coyoacán Courtyard Lamp",
			"kind": "lantern_post",
			"channel": "Optical",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(5.2, 0.09, 7.8),
			"accent": "#E66444",
			"lore": "Wrought-iron plaza lantern glowing beneath vibrant papel picado.",
		},
		{
			"id": "mx_kiosco_bell",
			"name": "Plaza Kiosco Bell",
			"kind": "pillar_bell",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(0.2, 0.09, 3.6),
			"accent": "#F5B841",
			"lore": "Cast bronze bandstand chime resonating through Roma and Coyoacán.",
		},
	],
	"san_francisco_bay": [
		{
			"id": "sf_cable_car_bell",
			"name": "Cable-Car Brass Bell",
			"kind": "pillar_bell",
			"channel": "Acoustic",
			"reaction_kind": "harmonic_chord",
			"pos": Vector3(-4.8, 0.09, 8.2),
			"accent": "#D84836",
			"lore": "Authentic Powell-Hyde gripman brass bell — ring twice for clear track!",
		},
		{
			"id": "sf_fog_horn_valve",
			"name": "Bay Fog-Mist Valve",
			"kind": "hydrant_valve",
			"channel": "Fluid",
			"reaction_kind": "steam_plume",
			"pos": Vector3(5.2, 0.09, 7.8),
			"accent": "#60A5FA",
			"lore": "Golden Gate coastal mist regulator puffing cool Pacific vapor.",
		},
		{
			"id": "sf_victorian_lamp",
			"name": "Victorian Prism Lamp",
			"kind": "lantern_post",
			"channel": "Optical",
			"reaction_kind": "prism_sunbeam",
			"pos": Vector3(0.2, 0.09, 3.6),
			"accent": "#F5B841",
			"lore": "Beveled glass Victorian street lamp glowing through evening Karl fog.",
		},
	],
}

var active_city_id: String = ""
var _props_root: Node3D = null
var _props: Array[Dictionary] = []
var _clock: float = 0.0
var _tod_warmth: float = 0.0

static var _mesh_cache: Dictionary = {}


func _ready() -> void:
	_ensure_root()


func _ensure_root() -> void:
	if _props_root != null and is_instance_valid(_props_root):
		return
	_props_root = Node3D.new()
	_props_root.name = "CuriosityPropsRoot"
	add_child(_props_root)


func configure_for_city(city_id: String) -> int:
	_ensure_root()
	var norm: String = CityRegistryCls.normalize_city_id(city_id)
	active_city_id = norm
	_clear_props_sync()

	var specs: Array = CITY_CURIOSITY_SPECS.get(norm, CITY_CURIOSITY_SPECS["nyc_manhattan_lower"]) as Array
	for sp_v in specs:
		var sp: Dictionary = (sp_v as Dictionary).duplicate(true)
		var entry := _spawn_prop_node(sp)
		_props.append(entry)
	return _props.size()


func _clear_props_sync() -> void:
	_props.clear()
	if _props_root == null or not is_instance_valid(_props_root):
		return
	var kids := _props_root.get_children()
	for k in kids:
		_props_root.remove_child(k)
		k.free()


func set_time_of_day_warmth(preset: String) -> void:
	var p := preset.strip_edges().to_lower()
	_tod_warmth = 1.0 if p == "twilight" else (0.65 if p == "sunset" else 0.15)
	for entry in _props:
		var gmat: StandardMaterial3D = entry.get("glow_mat", null) as StandardMaterial3D
		if gmat != null:
			gmat.emission_energy_multiplier = 0.55 + _tod_warmth * 1.15


func get_active_prop_count() -> int:
	return _props.size()


func get_active_props() -> Array[Dictionary]:
	return _props


func get_nearest_prop(world_pos: Vector3, max_dist_m: float = 4.4) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = max_dist_m
	for entry in _props:
		var ppos: Vector3 = entry["pos"] as Vector3
		var d: float = Vector2(world_pos.x - ppos.x, world_pos.z - ppos.z).length()
		if d <= best_d:
			best_d = d
			best = {
				"id": String(entry["id"]),
				"name": String(entry["name"]),
				"channel": String(entry["channel"]),
				"pos": ppos,
				"dist_m": d,
				"cooldown_rem": float(entry["cooldown"]),
			}
	return best


func trigger_interaction(prop_id: String, hit_channel: String = "") -> Dictionary:
	for entry in _props:
		if String(entry["id"]) != prop_id:
			continue
		if float(entry["cooldown"]) > 0.0:
			return {
				"triggered": false,
				"reason": "COOLDOWN",
				"prop_id": prop_id,
				"prop_name": String(entry["name"]),
				"cooldown_rem": float(entry["cooldown"]),
			}
		entry["cooldown"] = INTERACT_COOLDOWN_S
		entry["pulse_t"] = 1.0
		entry["trigger_count"] = int(entry.get("trigger_count", 0)) + 1

		var pref_ch: String = String(entry["channel"])
		var matched: bool = (not hit_channel.is_empty()) and (hit_channel.strip_edges().to_lower() == pref_ch.to_lower())
		var xp_gain: int = CHANNEL_MATCH_XP_REWARD if matched else BASE_XP_REWARD
		var res := {
			"triggered": true,
			"prop_id": prop_id,
			"prop_name": String(entry["name"]),
			"lore_line": String(entry["lore"]),
			"channel": pref_ch,
			"hit_channel": hit_channel if not hit_channel.is_empty() else pref_ch,
			"channel_matched": matched,
			"reaction_kind": String(entry["reaction_kind"]),
			"world_pos": (entry["pos"] as Vector3) + Vector3(0.0, 0.95, 0.0),
			"accent_hex": String(entry["accent"]),
			"xp_gained": xp_gain,
			"city_id": active_city_id,
		}
		curiosity_triggered.emit(res)
		return res
	return {"triggered": false, "reason": "NOT_FOUND", "prop_id": prop_id}


func try_trigger_by_ability(origin: Vector3, radius_m: float, channel: String) -> Dictionary:
	var near := get_nearest_prop(origin, maxf(3.2, radius_m + 1.8))
	if near.is_empty():
		return {"triggered": false}
	return trigger_interaction(String(near["id"]), channel)


func get_world_label_descriptors() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _props:
		var ppos: Vector3 = entry["pos"] as Vector3
		var ch_u: String = String(entry["channel"]).to_upper()
		var col := Color(String(entry["accent"]))
		out.append({
			"id": "curiosity_%s" % String(entry["id"]),
			"world_pos": ppos + Vector3(0.0, 2.05, 0.0),
			"title": String(entry["name"]),
			"prompt_text": "[F] %s CURIOSITY" % ch_u,
			"subtitle": "%s · [F]" % ch_u,
			"color": col,
			"accent": col,
			"priority": 35,
			"max_dist_m": 12.0,
		})
	return out


func _process(delta: float) -> void:
	_clock += delta
	for entry in _props:
		var cd: float = float(entry["cooldown"])
		if cd > 0.0:
			entry["cooldown"] = maxf(0.0, cd - delta)
		var pt: float = float(entry["pulse_t"])
		var root: Node3D = entry["node"] as Node3D
		var halo: MeshInstance3D = entry["halo_mi"] as MeshInstance3D
		var gmat: StandardMaterial3D = entry["glow_mat"] as StandardMaterial3D
		if pt > 0.0:
			pt = maxf(0.0, pt - delta * 1.45)
			entry["pulse_t"] = pt
			var bounce: float = sin(pt * PI) * 0.16
			if root != null and is_instance_valid(root):
				root.scale = Vector3(1.0 + bounce * 0.4, 1.0 + bounce, 1.0 + bounce * 0.4)
			if halo != null and is_instance_valid(halo):
				var s: float = 1.0 + (1.0 - pt) * 1.85
				halo.scale = Vector3(s, 1.0, s)
			if gmat != null:
				gmat.emission_energy_multiplier = 0.55 + _tod_warmth * 1.15 + pt * 2.8
		else:
			if root != null and is_instance_valid(root) and root.scale != Vector3.ONE:
				root.scale = Vector3.ONE
			if halo != null and is_instance_valid(halo):
				var breathe: float = 0.96 + 0.08 * sin(_clock * 2.4 + float(entry["phase"]))
				halo.scale = Vector3(breathe, 1.0, breathe)
				halo.rotation.y += delta * 0.45


func _spawn_prop_node(sp: Dictionary) -> Dictionary:
	var root := Node3D.new()
	root.name = "Curiosity_%s" % String(sp["id"])
	var pos: Vector3 = sp["pos"] as Vector3
	root.position = pos
	_props_root.add_child(root)

	var kind: String = String(sp.get("kind", "pillar_bell"))
	var accent := Color(String(sp.get("accent", "#F5B841")))
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color("#2C313A") if kind != "chess_pedestal" else Color("#7B766D")
	base_mat.roughness = 0.48
	base_mat.metallic = 0.58 if kind != "chess_pedestal" else 0.14

	var accent_mat := StandardMaterial3D.new()
	accent_mat.albedo_color = accent.lerp(Color("#D4A559"), 0.22)
	accent_mat.roughness = 0.30
	accent_mat.metallic = 0.72
	accent_mat.emission_enabled = true
	accent_mat.emission = accent
	accent_mat.emission_energy_multiplier = 0.55 + _tod_warmth * 1.15

	# Sculpted primary body (pure procedural ArrayMesh, 0 raw primitives)
	var body_mi := MeshInstance3D.new()
	body_mi.name = "SculptedBody"
	body_mi.mesh = _get_cached_prop_body_mesh(kind)
	body_mi.material_override = base_mat
	root.add_child(body_mi)

	# Sculpted interactive crest / bell / lantern / gnomon / dial accent
	var crest_mi := MeshInstance3D.new()
	crest_mi.name = "SculptedCrest"
	crest_mi.mesh = _get_cached_prop_crest_mesh(kind)
	crest_mi.material_override = accent_mat
	root.add_child(crest_mi)

	# Subtle ground interaction halo ring (pure procedural ArrayMesh annulus)
	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	halo_mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.34)
	halo_mat.emission_enabled = true
	halo_mat.emission = accent
	halo_mat.emission_energy_multiplier = 0.75

	var halo_mi := MeshInstance3D.new()
	halo_mi.name = "InteractHalo"
	halo_mi.mesh = _get_cached_halo_mesh()
	halo_mi.material_override = halo_mat
	halo_mi.position = Vector3(0.0, 0.03, 0.0)
	halo_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(halo_mi)

	return {
		"id": String(sp["id"]),
		"name": String(sp["name"]),
		"kind": kind,
		"channel": String(sp["channel"]),
		"reaction_kind": String(sp["reaction_kind"]),
		"pos": pos,
		"accent": String(sp["accent"]),
		"lore": String(sp["lore"]),
		"node": root,
		"halo_mi": halo_mi,
		"glow_mat": accent_mat,
		"cooldown": 0.0,
		"pulse_t": 0.0,
		"phase": float(_props.size()) * 1.17,
		"trigger_count": 0,
	}


# =============================================================================
# Pure Procedural ArrayMesh Sculptors (STRICTLY 0 Raw Godot PrimitiveMesh!)
# =============================================================================

static func _get_cached_halo_mesh() -> ArrayMesh:
	if _mesh_cache.has("halo"):
		return _mesh_cache["halo"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 28
	var r0: float = 0.68
	var r1: float = 0.76
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p0 := Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
		var p1 := Vector3(cos(a1) * r0, 0.0, sin(a1) * r0)
		var p2 := Vector3(cos(a1) * r1, 0.0, sin(a1) * r1)
		var p3 := Vector3(cos(a0) * r1, 0.0, sin(a0) * r1)
		st.set_normal(Vector3.UP)
		st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
		st.add_vertex(p0); st.add_vertex(p3); st.add_vertex(p2)
	var m := st.commit()
	_mesh_cache["halo"] = m
	return m


static func _append_lathe(st: SurfaceTool, profile: Array[Vector2], segs: int = 12, y_offset: float = 0.0, x_scale: float = 1.0, z_scale: float = 1.0) -> void:
	for ri in range(profile.size() - 1):
		var r0: float = profile[ri].x
		var y0: float = profile[ri].y + y_offset
		var r1: float = profile[ri + 1].x
		var y1: float = profile[ri + 1].y + y_offset
		for si in range(segs):
			var a0: float = (float(si) / float(segs)) * TAU
			var a1: float = (float(si + 1) / float(segs)) * TAU
			var c0: float = cos(a0); var s0: float = sin(a0)
			var c1: float = cos(a1); var s1: float = sin(a1)
			var v00 := Vector3(c0 * r0 * x_scale, y0, s0 * r0 * z_scale)
			var v10 := Vector3(c1 * r0 * x_scale, y0, s1 * r0 * z_scale)
			var v11 := Vector3(c1 * r1 * x_scale, y1, s1 * r1 * z_scale)
			var v01 := Vector3(c0 * r1 * x_scale, y1, s0 * r1 * z_scale)
			if r0 > 0.0005:
				st.add_vertex(v00); st.add_vertex(v11); st.add_vertex(v10)
			if r1 > 0.0005:
				st.add_vertex(v00); st.add_vertex(v01); st.add_vertex(v11)


static func _append_chamfer_slab(st: SurfaceTool, center: Vector3, half: Vector3) -> void:
	var x0: float = center.x - half.x; var x1: float = center.x + half.x
	var y0: float = center.y - half.y; var y1: float = center.y + half.y
	var z0: float = center.z - half.z; var z1: float = center.z + half.z
	var v000 := Vector3(x0, y0, z0); var v100 := Vector3(x1, y0, z0)
	var v110 := Vector3(x1, y1, z0); var v010 := Vector3(x0, y1, z0)
	var v001 := Vector3(x0, y0, z1); var v101 := Vector3(x1, y0, z1)
	var v111 := Vector3(x1, y1, z1); var v011 := Vector3(x0, y1, z1)
	# 6 faces (outward winding)
	var quads: Array = [
		[v001, v101, v111, v011],  # +Z
		[v100, v000, v010, v110],  # -Z
		[v101, v100, v110, v111],  # +X
		[v000, v001, v011, v010],  # -X
		[v011, v111, v110, v010],  # +Y
		[v000, v100, v101, v001],  # -Y
	]
	for q in quads:
		st.add_vertex(q[0]); st.add_vertex(q[1]); st.add_vertex(q[2])
		st.add_vertex(q[0]); st.add_vertex(q[2]); st.add_vertex(q[3])


static func _get_cached_prop_body_mesh(kind: String) -> ArrayMesh:
	var key := "body_%s" % kind
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"hydrant_valve":
			_append_lathe(st, [
				Vector2(0.0, 0.0), Vector2(0.32, 0.0), Vector2(0.30, 0.12),
				Vector2(0.22, 0.16), Vector2(0.21, 0.68), Vector2(0.26, 0.72),
				Vector2(0.20, 0.86), Vector2(0.0, 0.90),
			], 10)
		"chess_pedestal":
			_append_lathe(st, [
				Vector2(0.0, 0.0), Vector2(0.38, 0.0), Vector2(0.34, 0.14),
				Vector2(0.16, 0.22), Vector2(0.15, 0.70), Vector2(0.46, 0.78),
				Vector2(0.48, 0.88), Vector2(0.0, 0.88),
			], 8)
		"brazier_bowl":
			_append_lathe(st, [
				Vector2(0.0, 0.0), Vector2(0.36, 0.0), Vector2(0.28, 0.16),
				Vector2(0.16, 0.42), Vector2(0.42, 0.76), Vector2(0.46, 0.90),
				Vector2(0.38, 0.92), Vector2(0.0, 0.72),
			], 12)
		"sundial_gnomon":
			_append_lathe(st, [
				Vector2(0.0, 0.0), Vector2(0.42, 0.0), Vector2(0.36, 0.16),
				Vector2(0.20, 0.24), Vector2(0.18, 0.84), Vector2(0.40, 0.92),
				Vector2(0.42, 1.00), Vector2(0.0, 1.00),
			], 10)
		"boombox_deck":
			_append_chamfer_slab(st, Vector3(0.0, 0.12, 0.0), Vector3(0.42, 0.12, 0.26))
			_append_chamfer_slab(st, Vector3(0.0, 0.56, 0.0), Vector3(0.44, 0.28, 0.20))
		"lantern_post":
			_append_lathe(st, [
				Vector2(0.0, 0.0), Vector2(0.28, 0.0), Vector2(0.24, 0.16),
				Vector2(0.11, 0.24), Vector2(0.09, 1.25), Vector2(0.20, 1.32),
				Vector2(0.0, 1.34),
			], 8)
		"arch_resonator":
			_append_chamfer_slab(st, Vector3(0.0, 0.10, 0.0), Vector3(0.46, 0.10, 0.30))
			_append_chamfer_slab(st, Vector3(-0.34, 0.76, 0.0), Vector3(0.08, 0.62, 0.12))
			_append_chamfer_slab(st, Vector3(0.34, 0.76, 0.0), Vector3(0.08, 0.62, 0.12))
			_append_chamfer_slab(st, Vector3(0.0, 1.38, 0.0), Vector3(0.44, 0.08, 0.14))
		_:
			# pillar_bell (fire-alarm callbox / cable-car bell / telegraph pillar)
			_append_lathe(st, [
				Vector2(0.0, 0.0), Vector2(0.30, 0.0), Vector2(0.26, 0.16),
				Vector2(0.14, 0.22), Vector2(0.12, 0.94), Vector2(0.24, 1.02),
				Vector2(0.0, 1.04),
			], 8)
	st.generate_normals()
	var m := st.commit()
	_mesh_cache[key] = m
	return m


static func _get_cached_prop_crest_mesh(kind: String) -> ArrayMesh:
	var key := "crest_%s" % kind
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"hydrant_valve":
			_append_lathe(st, [
				Vector2(0.0, 0.90), Vector2(0.28, 0.92), Vector2(0.30, 0.98), Vector2(0.0, 1.04),
			], 10)
		"chess_pedestal":
			_append_chamfer_slab(st, Vector3(0.0, 0.90, 0.0), Vector3(0.32, 0.03, 0.32))
			_append_lathe(st, [
				Vector2(0.0, 0.93), Vector2(0.08, 0.94), Vector2(0.05, 1.08), Vector2(0.09, 1.14), Vector2(0.0, 1.20),
			], 8)
		"brazier_bowl":
			_append_lathe(st, [
				Vector2(0.0, 0.78), Vector2(0.30, 0.88), Vector2(0.20, 1.06), Vector2(0.0, 1.24),
			], 10)
		"sundial_gnomon":
			# Angled triangular brass gnomon fin
			var g0 := Vector3(0.0, 1.00, -0.22)
			var g1 := Vector3(0.0, 1.00, 0.22)
			var g2 := Vector3(0.0, 1.44, 0.14)
			var off := Vector3(0.025, 0.0, 0.0)
			st.add_vertex(g0 + off); st.add_vertex(g1 + off); st.add_vertex(g2 + off)
			st.add_vertex(g1 - off); st.add_vertex(g0 - off); st.add_vertex(g2 - off)
		"boombox_deck":
			# Twin speaker cones + glowing cassette visor
			_append_lathe(st, [Vector2(0.0, 0.56), Vector2(0.16, 0.56), Vector2(0.14, 0.62), Vector2(0.0, 0.62)], 12, 0.0)
			_append_chamfer_slab(st, Vector3(0.0, 0.90, 0.0), Vector3(0.32, 0.05, 0.08))
		"lantern_post":
			_append_lathe(st, [
				Vector2(0.0, 1.32), Vector2(0.24, 1.42), Vector2(0.26, 1.66),
				Vector2(0.16, 1.82), Vector2(0.0, 1.92),
			], 10)
		"arch_resonator":
			# Suspended resonant bronze bell/prism inside the arch
			_append_lathe(st, [
				Vector2(0.0, 0.72), Vector2(0.22, 0.78), Vector2(0.16, 1.06),
				Vector2(0.08, 1.24), Vector2(0.0, 1.32),
			], 12)
		_:
			# Sculpted bell dome / beacon lantern atop pillar
			_append_lathe(st, [
				Vector2(0.0, 1.02), Vector2(0.26, 1.06), Vector2(0.22, 1.24),
				Vector2(0.14, 1.38), Vector2(0.0, 1.48),
			], 10)
	st.generate_normals()
	var m := st.commit()
	_mesh_cache[key] = m
	return m
