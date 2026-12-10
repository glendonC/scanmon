class_name ScanmonAudioEngine
extends Node
## Studio-Grade Physical-Acoustic Adaptive Audio, Battle Foley & Scalable Vocal Engine (Godot 4.7.2).
##
## Architecture:
## - 16-bit Stereo PCM synthesis up to 44,100 Hz with micro-Haas stereo decorrelation,
##   cross-fed early urban reflections, and linked-stereo soft-knee mastering (strictly <= 0.96).
## - Real AudioServer mastering bus chain (idempotent & safe in --headless dummy mode):
##     * Master       : AudioEffectLimiter (anti-clip protection across multi-hit chains)
##     * ScanmonSFX   : AudioEffectReverb (open-plaza slapback) + AudioEffectCompressor
##     * ScanmonMusic : AudioEffectLowPassFilter (dynamic screen/dodge muffle) + AudioEffectCompressor
## - Visceral 4-layer AAA battle SFX (sub-bass chest punch + broadband crack + modal body + shimmer),
##   3-hit escalating combos, Witch-Time perfect dodge, counter shatter, and elemental spectacles.
## - Infinite-species procedural creature vocalizer driven by taxonomy, morphology, temperament,
##   and automatic object-specific acoustic signatures (SLR shutter, sneaker bounce, lamp ping, etc.).
## - Phase-locked 120 BPM (8.000 s, 4 bars) adaptive stereo music stems for NYC & Tokyo Shibuya
##   with seamless wrap-around rendering and real-time combat intensity crossfading.
## - Zero external audio assets, 100% deterministic across macOS Metal 4, iPhone 17 Pro iOS, & headless.

const SAMPLE_RATE: int = 44100
const SAMPLE_RATE_VOICE: int = 32000
const SAMPLE_RATE_WARM: int = 22050
const SAMPLE_RATE_BED: int = 16000
const SFX_POOL_SIZE: int = 16

const BUS_MASTER: StringName = &"Master"
const BUS_SFX: StringName = &"ScanmonSFX"
const BUS_MUSIC: StringName = &"ScanmonMusic"

const AMBIENCE_BASE_DB: float = -24.0
const AMBIENCE_SILENT_DB: float = -62.0
const AMBIENCE_FADE_IN_S: float = 0.65
const AMBIENCE_FADE_OUT_S: float = 0.45

const MUSIC_EXPLORE_DB: float = -16.5
const MUSIC_INSPECT_DB: float = -22.5
const MUSIC_COMBAT_MAX_DB: float = -12.5
const MUSIC_RAID_RALLY_DB: float = -14.2
const MUSIC_RAID_PHASE1_DB: float = -12.5
const MUSIC_RAID_OVERDRIVE_DB: float = -11.5
const MUSIC_SILENT_DB: float = -62.0
const MUSIC_LOOP_DURATION_S: float = 8.0 # Exact 4 bars @ 120 BPM (phase-locked across all stems)

const FILTER_OPEN_HZ: float = 18500.0
const FILTER_INSPECT_HZ: float = 1480.0
const FILTER_PAUSE_HZ: float = 880.0
const FILTER_WITCH_TIME_HZ: float = 640.0

const LUT_SIZE: int = 4096
const LUT_MASK: int = 4095
const INV_LCG_HALF: float = 1.0 / 1073741824.0

## Prewarmed studio stereo SFX core (< 1024 KB total footprint for instant mobile cold start).
const PREWARM_CORE_KEYS: PackedStringArray = [
	# 10 Physical Creature Voices (5 material timbres x greet + pet)
	"ceramic_chime",
	"ceramic_chime__pet",
	"metallic_ping",
	"metallic_ping__pet",
	"glass_harmonic",
	"glass_harmonic__pet",
	"felt_thump",
	"felt_thump__pet",
	"wood_marimba",
	"wood_marimba__pet",
	# 15 Visceral Battle, Combo & Environmental Reaction Foley
	"hydrant_rupture",
	"electric_arc",
	"steam_quench",
	"brittle_shatter",
	"bronze_bell",
	"optical_beam",
	"hit_light",
	"hit_heavy",
	"hit_combo_1",
	"hit_combo_2",
	"hit_combo_3",
	"stagger_break",
	"dash_whoosh",
	"perfect_dodge",
	"camera_shutter_snap",
	# 5 UI, Emergence & Tactical Map Cues
	"ui_tap",
	"ui_tab",
	"emergence_distill",
	"first_discovery",
	"map_pulse",
]

## Extended on-demand combat, raid, photo, footstep, squad, dialogue & 14-species cry SFX
## (synthesized lazily/async, keeping core <= 1024 KB).
const EXTENDED_SFX_KEYS: PackedStringArray = [
	"hit_crit",
	"counter_ready",
	"counter_strike",
	"thermal_wave",
	"ability_windup",
	"rubber_bounce",
	"lamp_ping",
	"duel_victory_fanfare",
	"tag_in_assist",
	"evolution_attune",
	"boss_alarm_horn",
	"boss_raid_victory",
	"camera_shutter_click",
	"mat_hit_ceramic",
	"mat_hit_metal",
	"mat_hit_crystal",
	"mat_hit_wood",
	"mat_hit_textile",
	# Audio 2.0: Surface-Matched Trainer Footsteps (3)
	"step_stone",
	"step_wet_cobble",
	"step_grass",
	# Audio 2.0: Squad Toss, Aperture Pop, Command & Synchro Shift (4)
	"squad_deploy",
	"squad_recall",
	"squad_command",
	"synchro_shift",
	# Audio 2.0: NPC Dialogue Chimes & Quest Complete (3)
	"npc_dialogue_open",
	"npc_dialogue_select",
	"quest_complete_chime",
	# Audio 2.0: Kaiju Weakpoint Armor Shatter (1)
	"boss_part_break",
	# Audio 2.0: 14 Distinct Material-Timbre Species Cries (14)
	"cry_kilnmug",
	"cry_voltcoil",
	"cry_plushdamper",
	"cry_lumenfacet",
	"cry_steel_kilnmug",
	"cry_shutterhop",
	"cry_lacelope",
	"cry_verdelume",
	"cry_tockwind",
	"cry_strumhollow",
	"cry_sonacush",
	"cry_percolark",
	"cry_brothknell",
	"cry_platenclack",
	# Scan flow: the creature reveal, beat by beat (12)
	"reveal_charge",
	"reveal_rarity_common",
	"reveal_rarity_uncommon",
	"reveal_rarity_rare",
	"reveal_rarity_epic",
	"reveal_rarity_mythic",
	"reveal_materialize",
	"reveal_impact",
	"reveal_name_stamp",
	"reveal_new_species",
	"reveal_deal",
	"reveal_ready",
]

## Phase-locked stereo music & city ambience stems (cached separately in _music_bank).
const REVEAL_SFX_KEYS: PackedStringArray = [
	"reveal_charge",
	"reveal_rarity_common",
	"reveal_rarity_uncommon",
	"reveal_rarity_rare",
	"reveal_rarity_epic",
	"reveal_rarity_mythic",
	"reveal_materialize",
	"reveal_impact",
	"reveal_name_stamp",
	"reveal_new_species",
	"reveal_deal",
	"reveal_ready",
]

const MUSIC_STEM_KEYS: PackedStringArray = [
	"nyc_park_ambience",
	"tokyo_shibuya_ambience",
	"london_soho_ambience",
	"seoul_hongdae_ambience",
	"music_nyc_explore",
	"music_tokyo_explore",
	"music_london_explore",
	"music_seoul_explore",
	"music_combat_layer",
	# Audio 2.0: 3-Layer Phase-Locked Adaptive Boss Raid Soundtrack (3)
	"music_raid_rally",
	"music_raid_phase1",
	"music_raid_overdrive",
]

## Full canonical catalog of all synthesized sounds & adaptive stems.
const ALL_BANK_KEYS: PackedStringArray = [
	"ceramic_chime",
	"ceramic_chime__pet",
	"metallic_ping",
	"metallic_ping__pet",
	"glass_harmonic",
	"glass_harmonic__pet",
	"felt_thump",
	"felt_thump__pet",
	"wood_marimba",
	"wood_marimba__pet",
	"hydrant_rupture",
	"electric_arc",
	"steam_quench",
	"brittle_shatter",
	"bronze_bell",
	"optical_beam",
	"thermal_wave",
	"hit_light",
	"hit_heavy",
	"hit_combo_1",
	"hit_combo_2",
	"hit_combo_3",
	"hit_crit",
	"stagger_break",
	"dash_whoosh",
	"perfect_dodge",
	"counter_ready",
	"counter_strike",
	"duel_victory_fanfare",
	"tag_in_assist",
	"evolution_attune",
	"boss_alarm_horn",
	"boss_raid_victory",
	"camera_shutter_snap",
	"camera_shutter_click",
	"mat_hit_ceramic",
	"mat_hit_metal",
	"mat_hit_crystal",
	"mat_hit_wood",
	"mat_hit_textile",
	"ability_windup",
	"rubber_bounce",
	"lamp_ping",
	"ui_tap",
	"ui_tab",
	"emergence_distill",
	"first_discovery",
	"map_pulse",
	"step_stone",
	"step_wet_cobble",
	"step_grass",
	"squad_deploy",
	"squad_recall",
	"squad_command",
	"synchro_shift",
	"npc_dialogue_open",
	"npc_dialogue_select",
	"quest_complete_chime",
	"boss_part_break",
	"cry_kilnmug",
	"cry_voltcoil",
	"cry_plushdamper",
	"cry_lumenfacet",
	"cry_steel_kilnmug",
	"cry_shutterhop",
	"cry_lacelope",
	"cry_verdelume",
	"cry_tockwind",
	"cry_strumhollow",
	"cry_sonacush",
	"cry_percolark",
	"cry_brothknell",
	"cry_platenclack",
	"nyc_park_ambience",
	"tokyo_shibuya_ambience",
	"london_soho_ambience",
	"seoul_hongdae_ambience",
	"music_nyc_explore",
	"music_tokyo_explore",
	"music_london_explore",
	"music_seoul_explore",
	"music_combat_layer",
	"music_raid_rally",
	"music_raid_phase1",
	"music_raid_overdrive",
	"reveal_charge",
	"reveal_rarity_common",
	"reveal_rarity_uncommon",
	"reveal_rarity_rare",
	"reveal_rarity_epic",
	"reveal_rarity_mythic",
	"reveal_materialize",
	"reveal_impact",
	"reveal_name_stamp",
	"reveal_new_species",
	"reveal_deal",
	"reveal_ready",
]

## Relative per-sound mix calibration (dB) so impacts, voices & reactions sit cohesively.
const SOUND_GAIN_DB: Dictionary = {
	"ceramic_chime": -2.5,
	"ceramic_chime__pet": -2.0,
	"metallic_ping": -3.2,
	"metallic_ping__pet": -2.8,
	"glass_harmonic": -3.5,
	"glass_harmonic__pet": -3.0,
	"felt_thump": -1.2,
	"felt_thump__pet": -1.2,
	"wood_marimba": -2.0,
	"wood_marimba__pet": -1.8,
	"hydrant_rupture": -0.8,
	"electric_arc": -2.0,
	"steam_quench": -2.2,
	"brittle_shatter": -1.4,
	"bronze_bell": -1.8,
	"optical_beam": -2.6,
	"thermal_wave": -1.2,
	"hit_light": -2.4,
	"hit_heavy": -0.4,
	"hit_combo_1": -2.2,
	"hit_combo_2": -1.4,
	"hit_combo_3": -0.2,
	"hit_crit": 0.4,
	"stagger_break": 0.6,
	"dash_whoosh": -4.2,
	"perfect_dodge": -1.2,
	"counter_ready": -2.4,
	"counter_strike": 0.6,
	"duel_victory_fanfare": -1.4,
	"tag_in_assist": -1.6,
	"evolution_attune": -1.4,
	"boss_alarm_horn": -1.0,
	"boss_raid_victory": -1.2,
	"camera_shutter_snap": -1.8,
	"camera_shutter_click": -1.6,
	"mat_hit_ceramic": -2.2,
	"mat_hit_metal": -2.6,
	"mat_hit_crystal": -2.8,
	"mat_hit_wood": -2.0,
	"mat_hit_textile": -1.4,
	"ability_windup": -3.2,
	"rubber_bounce": -2.2,
	"lamp_ping": -3.0,
	"ui_tap": -8.5,
	"ui_tab": -7.5,
	"emergence_distill": -3.2,
	"first_discovery": -2.0,
	"map_pulse": -1.8,
	# Audio 2.0 calibrated mix levels
	"step_stone": -8.2,
	"step_wet_cobble": -7.4,
	"step_grass": -8.8,
	"squad_deploy": -1.8,
	"squad_recall": -2.6,
	"squad_command": -2.2,
	"synchro_shift": -2.0,
	"npc_dialogue_open": -5.2,
	"npc_dialogue_select": -6.8,
	"quest_complete_chime": -1.4,
	"boss_part_break": 0.8,
	"cry_kilnmug": -1.8,
	"cry_voltcoil": -2.0,
	"cry_plushdamper": -1.2,
	"cry_lumenfacet": -2.6,
	"cry_steel_kilnmug": -2.4,
	"cry_shutterhop": -1.8,
	"cry_lacelope": -1.6,
	"cry_verdelume": -2.2,
	"cry_tockwind": -2.2,
	"cry_strumhollow": -1.8,
	"cry_sonacush": -1.4,
	"cry_percolark": -2.0,
	"cry_brothknell": -1.8,
	"cry_platenclack": -2.0,
	"music_raid_rally": -14.2,
	"music_raid_phase1": -12.5,
	"music_raid_overdrive": -11.5,
	"reveal_charge": -4.0,
	"reveal_rarity_common": -3.0,
	"reveal_rarity_uncommon": -2.6,
	"reveal_rarity_rare": -2.2,
	"reveal_rarity_epic": -1.8,
	"reveal_rarity_mythic": -1.2,
	"reveal_materialize": -3.2,
	"reveal_impact": -1.0,
	"reveal_name_stamp": -2.0,
	"reveal_new_species": -1.2,
	"reveal_deal": -7.0,
	"reveal_ready": -3.0,
}

## Pre-synthesize core studio acoustic bank on _ready() when true; otherwise build lazily.
var prewarm_on_ready: bool = true

var muted: bool = false:
	set(value):
		if muted == value:
			return
		muted = value
		_apply_mute_and_volume()

var master_volume_db: float = 0.0:
	set(value):
		master_volume_db = clampf(value, -60.0, 6.0)
		_apply_mute_and_volume()

var _bank: Dictionary = {}
var _bank_bytes: int = 0
var _music_bank: Dictionary = {}
var _music_bank_bytes: int = 0
const MAX_DYNAMIC_TIMBRE_CACHE: int = 32
var _dynamic_timbre_bank: Dictionary = {}  # signature -> AudioStreamWAV (separate from core prewarm!)
var _dynamic_timbre_lru: Array[String] = []
var _synth_total_usec: int = 0
var _music_synth_usec: int = 0
var _sin_lut: PackedFloat32Array = PackedFloat32Array()

var _buses_ready: bool = false
var _sfx_bus_name: StringName = BUS_MASTER
var _music_bus_name: StringName = BUS_MASTER
var _music_lpf: AudioEffectLowPassFilter = null

var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_player_base_db: PackedFloat32Array = PackedFloat32Array()
var _sfx_player_timestamps_ms: PackedInt64Array = PackedInt64Array()

var _ambience_player: AudioStreamPlayer = null
var _music_explore_player: AudioStreamPlayer = null
var _music_combat_player: AudioStreamPlayer = null
var _music_raid_player: AudioStreamPlayer = null
var _ambience_tween: Tween = null
var _ambience_active: bool = false

var _city_id: String = "nyc_manhattan_lower"
var _music_state: String = "inspect"
var _combat_intensity: float = 0.0
var _combat_intensity_target: float = 0.0
var _raid_music_phase: int = 0 # 0 = off, 1 = rally, 2 = phase1, 3 = overdrive
var _filter_cutoff_cur: float = FILTER_INSPECT_HZ
var _filter_cutoff_target: float = FILTER_INSPECT_HZ
var _witch_time_timer: float = 0.0
var _explore_db_cur: float = MUSIC_SILENT_DB
var _combat_db_cur: float = MUSIC_SILENT_DB
var _raid_db_cur: float = MUSIC_SILENT_DB

var _voice_queue: Array[Dictionary] = []
var _last_voice_profile: Dictionary = {}

var _is_headless: bool = false
var _last_trigger_ms: Dictionary = {}
var _rapid_retrigger_step: Dictionary = {}
var _last_played_key: String = ""
var _last_pitch_scale: float = 1.0
var _play_count: int = 0

# Background WorkerThreadPool stem synthesizer (eliminates 486ms main-thread hitch!)
var _async_mutex: Mutex = Mutex.new()
var _async_built: Dictionary = {}
var _async_inflight: Dictionary = {}
var _async_task_ids: Array[int] = []
var _pending_music_sync: bool = false
var _pending_ambience_sync: bool = false


func _ready() -> void:
	_is_headless = _detect_headless_audio()
	_ensure_sine_lut()
	_ensure_audio_buses()
	_ensure_players()
	if prewarm_on_ready:
		prewarm_all()
	if not _is_headless:
		_kickoff_async_music_prewarm()


func _exit_tree() -> void:
	if _ambience_tween != null and _ambience_tween.is_valid():
		_ambience_tween.kill()
		_ambience_tween = null
	_voice_queue.clear()
	for tid in _async_task_ids:
		WorkerThreadPool.wait_for_task_completion(tid)
	_async_task_ids.clear()
	_async_inflight.clear()
	_async_built.clear()


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.1)
	if not _is_headless:
		_drain_async_streams()

	# 1. Dispatch scheduled multi-syllable creature voice notes (zero dynamic timers!)
	if not _voice_queue.is_empty():
		var idx: int = _voice_queue.size() - 1
		while idx >= 0:
			var item: Dictionary = _voice_queue[idx]
			var rem: float = float(item.get("delay_s", 0.0)) - dt
			if rem <= 0.0:
				_voice_queue.remove_at(idx)
				_play_key(
					String(item.get("key", "ceramic_chime")),
					float(item.get("pitch", 1.0)),
					float(item.get("db", 0.0)),
					bool(item.get("detune", false))
				)
			else:
				item["delay_s"] = rem
			idx -= 1

	# 2. Smooth adaptive combat intensity & Witch-Time LPF envelope
	if _witch_time_timer > 0.0:
		_witch_time_timer = maxf(0.0, _witch_time_timer - dt)

	var desired_cutoff: float = FILTER_WITCH_TIME_HZ if _witch_time_timer > 0.0 else _filter_cutoff_target
	var cutoff_rate: float = 12.0 if _witch_time_timer > 0.0 else 4.2
	if absf(_filter_cutoff_cur - desired_cutoff) > 2.0:
		_filter_cutoff_cur = lerpf(_filter_cutoff_cur, desired_cutoff, clampf(dt * cutoff_rate, 0.0, 1.0))
		if _music_lpf != null:
			_music_lpf.cutoff_hz = clampf(_filter_cutoff_cur, 240.0, 20000.0)

	if absf(_combat_intensity - _combat_intensity_target) > 0.002:
		var ramp_speed: float = 3.2 if _combat_intensity_target > _combat_intensity else 1.35
		_combat_intensity = lerpf(_combat_intensity, _combat_intensity_target, clampf(dt * ramp_speed, 0.0, 1.0))
		_update_music_mix_volumes(dt)
	elif not _is_headless and not muted and (
		(_music_explore_player != null and _music_explore_player.playing)
		or (_music_raid_player != null and _music_raid_player.playing)
		or _raid_music_phase > 0
	):
		_update_music_mix_volumes(dt)


func is_headless_audio() -> bool:
	return _is_headless


func get_all_bank_keys() -> PackedStringArray:
	return ALL_BANK_KEYS.duplicate()


## Synthesizes the canonical studio stereo SFX core (idempotent) and returns diagnostics.
func prewarm_all() -> Dictionary:
	_is_headless = _detect_headless_audio()
	_ensure_sine_lut()
	_ensure_audio_buses()
	_ensure_players()
	for key in PREWARM_CORE_KEYS:
		_get_or_build_stream(key)
	return get_synthesized_bank_stats()


## Synthesizes all extended on-demand combat & object-signature SFX (idempotent).
func prewarm_combat_bank() -> Dictionary:
	_ensure_sine_lut()
	for key in EXTENDED_SFX_KEYS:
		_get_or_build_stream(key)
	return get_synthesized_bank_stats()


## Synthesizes all 5 phase-locked stereo music & city ambience stems (idempotent).
func prewarm_music_stems() -> Dictionary:
	_ensure_sine_lut()
	_ensure_audio_buses()
	_ensure_players()
	for key in MUSIC_STEM_KEYS:
		_get_or_build_stream(key)
	if _ambience_player != null:
		var amb_key: String = _get_city_ambience_key()
		if _music_bank.has(amb_key):
			_ambience_player.stream = _music_bank[amb_key]
	return get_synthesized_bank_stats()


## Returns diagnostics for tooling & headless verification:
## {bank_count, total_kb, init_ms, sample_rate, stereo, music_stems, music_stems_kb, ...}.
func get_synthesized_bank_stats() -> Dictionary:
	var keys := PackedStringArray()
	for k in _bank.keys():
		keys.append(String(k))
	var music_keys := PackedStringArray()
	for mk in _music_bank.keys():
		music_keys.append(String(mk))
	var sfx_kb: float = snappedf(float(_bank_bytes) / 1024.0, 0.01)
	var music_kb: float = snappedf(float(_music_bank_bytes) / 1024.0, 0.01)
	return {
		"bank_count": _bank.size(),
		"total_kb": sfx_kb,
		"sfx_bank_kb": sfx_kb,
		"music_stems": _music_bank.size(),
		"music_stems_kb": music_kb,
		"grand_total_kb": snappedf(sfx_kb + music_kb, 0.01),
		"init_ms": snappedf(float(_synth_total_usec) / 1000.0, 0.01),
		"music_init_ms": snappedf(float(_music_synth_usec) / 1000.0, 0.01),
		"sample_rate": SAMPLE_RATE,
		"stereo": true,
		"pool_size": _sfx_players.size(),
		"buses_configured": _buses_ready,
		"sfx_bus": String(_sfx_bus_name),
		"music_bus": String(_music_bus_name),
		"headless": _is_headless,
		"ambience_active": _ambience_active,
		"city_id": _city_id,
		"music_state": _music_state,
		"combat_intensity": snappedf(_combat_intensity, 0.001),
		"keys": keys,
		"music_keys": music_keys,
	}


## Returns a synthesized stereo AudioStreamWAV by canonical key (building lazily if needed).
func get_stream(key: String) -> AudioStreamWAV:
	return _get_or_build_stream(key)


# =============================================================================
# Public Creature Vocalizer API (Infinite-Species Scalable Procedural Voices!)
# =============================================================================

## Plays a creature's physical material voice with exact semitone pitch scaling.
## timbres: ceramic_chime, metallic_ping, glass_harmonic (alias: glass_harmonica),
## felt_thump, wood_marimba.
## moods: "greet", "pet", "attack", "special", "ultimate", "hurt", "victory", "discover".
func play_creature_voice(timbre: String, pitch_semitones: float = 0.0, mood: String = "greet") -> void:
	var canonical_timbre: String = _normalize_timbre(timbre)
	var m: String = mood.strip_edges().to_lower()
	var bank_key: String = canonical_timbre
	var extra_db: float = 0.0
	var extra_st: float = 0.0

	match m:
		"pet", "happy", "joy", "affection", "excited":
			bank_key = canonical_timbre + "__pet"
		"attack", "effort", "strike":
			extra_db = 1.2
			extra_st = 0.5
		"special":
			extra_db = 1.5
			extra_st = 1.5
		"ultimate":
			extra_db = 2.2
			extra_st = -1.5
		"hurt", "stagger":
			extra_db = -1.2
			extra_st = -2.5
		"victory", "discover":
			bank_key = canonical_timbre + "__pet"
			extra_db = 1.0
			extra_st = 2.0
		_:
			bank_key = canonical_timbre

	var clamped_st: float = clampf(pitch_semitones + extra_st, -12.0, 12.0)
	var exact_pitch_scale: float = pow(2.0, clamped_st / 12.0)
	_play_key(bank_key, exact_pitch_scale, extra_db, false)


## Resolves any known species_id, slug, or display_name to its iconic species cry key,
## or returns "" for newly scanned infinite species (falling back to FNV-1a procedural vocalization).
func resolve_species_cry_key(species_id: String, display_name: String = "") -> String:
	var raw: String = (species_id + " " + display_name).strip_edges().to_lower().replace("-", "_")
	if raw.is_empty():
		return ""
	# Check brushed-steel Steel-Kilnmug variant BEFORE ceramic Kilnmug!
	if raw.contains("steel_kilnmug") or raw.contains("kilnmug_metal"):
		return "cry_steel_kilnmug"
	if raw.contains("kilnmug"):
		return "cry_kilnmug"
	if raw.contains("voltcoil"):
		return "cry_voltcoil"
	if raw.contains("plushdamper"):
		return "cry_plushdamper"
	if raw.contains("lumenfacet"):
		return "cry_lumenfacet"
	if raw.contains("shutterhop"):
		return "cry_shutterhop"
	if raw.contains("lacelope"):
		return "cry_lacelope"
	if raw.contains("verdelume"):
		return "cry_verdelume"
	if raw.contains("tockwind"):
		return "cry_tockwind"
	if raw.contains("strumhollow"):
		return "cry_strumhollow"
	if raw.contains("sonacush"):
		return "cry_sonacush"
	if raw.contains("percolark"):
		return "cry_percolark"
	if raw.contains("brothknell"):
		return "cry_brothknell"
	if raw.contains("platenclack"):
		return "cry_platenclack"
	return ""


## Plays one of the 14 iconic material-timbre species cries by species_id (or display name),
## falling back deterministically via FNV-1a timbre selection for newly scanned infinite species.
func play_species_cry(species_id: String, pitch_semitones: float = 0.0) -> void:
	var cry_key: String = resolve_species_cry_key(species_id)
	var clamped_st: float = clampf(pitch_semitones, -12.0, 12.0)
	if not cry_key.is_empty():
		var pitch_scale: float = pow(2.0, clamped_st / 12.0)
		_play_key(cry_key, pitch_scale, 0.0, false)
		return
	# Fallback for newly scanned infinite species: deterministic FNV-1a material timbre + inflection
	var h: int = _hash_species_string(species_id.strip_edges().to_lower())
	var timbres: PackedStringArray = ["ceramic_chime", "metallic_ping", "glass_harmonic", "felt_thump", "wood_marimba"]
	var fallback_timbre: String = timbres[h % timbres.size()]
	var inflect_st: float = float((h % 7) - 3) * 0.45
	play_creature_voice(fallback_timbre, clampf(clamped_st + inflect_st, -12.0, 12.0), "greet")


## Infinite-species scalable procedural vocalizer!
## Dispatches iconic material-timbre species cries for all 14 known species on greet/deploy/victory/discover/pet,
## and falls back seamlessly to FNV-1a multi-syllable synthesis for newly scanned infinite species!
func play_creature_voice_for_blueprint(blueprint: Dictionary, mood: String = "greet") -> void:
	var m: String = mood.strip_edges().to_lower()
	if m.is_empty():
		m = "greet"

	var ident_dict: Dictionary = blueprint.get("personal_identity", {}) if typeof(blueprint.get("personal_identity", null)) == TYPE_DICTIONARY else {}
	var tax_dict: Dictionary = blueprint.get("taxonomy", {}) if typeof(blueprint.get("taxonomy", null)) == TYPE_DICTIONARY else {}
	var morph_dict: Dictionary = blueprint.get("morphology", {}) if typeof(blueprint.get("morphology", null)) == TYPE_DICTIONARY else {}
	var swatch_dict: Dictionary = blueprint.get("origin_swatch_card", {}) if typeof(blueprint.get("origin_swatch_card", null)) == TYPE_DICTIONARY else {}

	var dominant_mat: String = String(tax_dict.get("dominant_material", "")).strip_edges().to_lower()
	var raw_timbre: String = String(ident_dict.get("voice_timbre", ""))
	if raw_timbre.is_empty():
		raw_timbre = dominant_mat
	var base_timbre: String = _normalize_timbre(raw_timbre)

	var temperament: String = String(ident_dict.get("temperament", "curious")).strip_edges().to_lower()
	var base_pitch_st: float = float(ident_dict.get("voice_pitch_semitones", 0.0))
	var height_m: float = clampf(float(morph_dict.get("height_m", 1.0)), 0.35, 2.6)
	# Taller/heavier specimens resonate deeper; compact specimens chirp brighter!
	var size_pitch_st: float = clampf((1.0 - height_m) * 4.5, -4.5, 3.5)

	var species_id: String = String(blueprint.get("species_id", blueprint.get("specimen_id", "unknown"))).to_lower()
	var display_name: String = String(blueprint.get("display_name", "")).to_lower()
	var origin_arch: String = String(blueprint.get("origin_archetype", "")).to_lower()
	var origin_label: String = String(swatch_dict.get("generic_origin_label", "")).to_lower()
	var chassis_form: String = String(tax_dict.get("chassis_form", "")).to_lower()

	# Audio 2.0: Known species use their iconic material-timbre cry on deploy/victory/greet/discover/pet!
	var iconic_cry_key: String = resolve_species_cry_key(species_id, display_name)
	var use_iconic_cry: bool = (
		not iconic_cry_key.is_empty()
		and (
			m == "greet"
			or m == "deploy"
			or m == "summon"
			or m == "victory"
			or m == "discover"
			or m == "pet"
			or m == "happy"
			or m == "joy"
			or m == "affection"
			or m == "excited"
		)
	)
	if use_iconic_cry:
		var mood_st: float = 0.0
		var mood_db: float = 0.0
		match m:
			"victory":
				mood_st = 1.5
				mood_db = 1.0
			"discover":
				mood_st = 0.8
				mood_db = 0.6
			"deploy", "summon":
				mood_st = 0.4
				mood_db = 0.6
			"pet", "happy", "joy", "affection", "excited":
				mood_st = 1.8
				mood_db = 0.4
			_:
				mood_st = 0.0
				mood_db = 0.0
		var cry_st: float = clampf(base_pitch_st * 0.35 + mood_st, -4.0, 4.0)
		var cry_pitch: float = pow(2.0, cry_st / 12.0)
		_last_voice_profile = {
			"species_id": species_id,
			"display_name": String(blueprint.get("display_name", "")),
			"timbre": base_timbre,
			"dominant_material": dominant_mat,
			"temperament": temperament,
			"mood": m,
			"height_m": height_m,
			"size_pitch_st": snappedf(size_pitch_st, 0.01),
			"species_inflect_st": snappedf(cry_st, 0.01),
			"iconic_cry_key": iconic_cry_key,
			"signature_layer": iconic_cry_key,
			"syllable_count": 1,
			"syllables": [{
				"key": iconic_cry_key,
				"delay_s": 0.0,
				"pitch": cry_pitch,
				"db": mood_db,
				"detune": false,
				"is_signature": true,
			}],
		}
		_play_key(iconic_cry_key, cry_pitch, mood_db, false)
		return

	# Brand-new AI-discovered species carrying parametric `audio_timbre`
	# automatically receive a unique runtime-synthesized vocal signature (zero extra core prewarm)!
	var raw_audio_timbre: Variant = ident_dict.get("audio_timbre", blueprint.get("audio_timbre", null))
	if typeof(raw_audio_timbre) == TYPE_DICTIONARY and not (raw_audio_timbre as Dictionary).is_empty():
		play_species_voice_from_timbre(raw_audio_timbre as Dictionary, m, base_pitch_st * 0.35 + size_pitch_st * 0.45)
		return

	# Deterministic FNV-1a fingerprint per species so even same-material species sound unique!
	var sp_hash: int = _hash_species_string(species_id + "|" + display_name + "|" + origin_arch)
	var species_inflect_st: float = float((sp_hash % 9) - 4) * 0.35 # -1.4 .. +1.4 st

	var total_base_st: float = clampf(base_pitch_st + size_pitch_st, -10.0, 10.0)
	var meta_blob: String = "%s %s %s %s %s %s" % [species_id, display_name, origin_arch, origin_label, dominant_mat, chassis_form]

	# Detect automatic object-specific acoustic signature layer
	var sig_key: String = ""
	var sig_db: float = -4.0
	var sig_delay_s: float = 0.0
	var sig_pitch_st: float = clampf(size_pitch_st * 0.45, -3.0, 3.0)

	if meta_blob.contains("camera") or meta_blob.contains("shutter") or meta_blob.contains("lens") or meta_blob.contains("film"):
		sig_key = "camera_shutter_snap"
		sig_db = -1.2
		sig_delay_s = 0.0
	elif meta_blob.contains("sneaker") or meta_blob.contains("shoe") or meta_blob.contains("lace") or meta_blob.contains("elastomer") or meta_blob.contains("rubber"):
		sig_key = "rubber_bounce"
		sig_db = -1.8
		sig_delay_s = 0.015
	elif meta_blob.contains("lamp") or meta_blob.contains("lume") or meta_blob.contains("shade") or meta_blob.contains("brass") or meta_blob.contains("bulb"):
		sig_key = "lamp_ping"
		sig_db = -2.4
		sig_delay_s = 0.025
	elif meta_blob.contains("mug") or meta_blob.contains("kiln") or meta_blob.contains("vessel") or meta_blob.contains("pot") or meta_blob.contains("ceramic"):
		sig_key = "ceramic_chime"
		sig_db = -7.5
		sig_delay_s = 0.020
		sig_pitch_st = total_base_st - 12.0
	elif meta_blob.contains("coil") or meta_blob.contains("volt") or meta_blob.contains("spring") or meta_blob.contains("wire"):
		sig_key = "electric_arc"
		sig_db = -11.5
		sig_delay_s = 0.030
		sig_pitch_st = 4.0
	elif meta_blob.contains("prism") or meta_blob.contains("facet") or meta_blob.contains("crystal") or meta_blob.contains("glass"):
		sig_key = "counter_ready"
		sig_db = -10.5
		sig_delay_s = 0.035
		sig_pitch_st = clampf(size_pitch_st * 0.5, -2.0, 3.0)
	elif meta_blob.contains("plush") or meta_blob.contains("wool") or meta_blob.contains("cushion") or meta_blob.contains("bolster"):
		sig_key = "felt_thump"
		sig_db = -4.5
		sig_delay_s = 0.0
		sig_pitch_st = total_base_st - 5.0

	# Build temperament + mood expressive multi-syllable melody contour
	var syllables: Array[Dictionary] = _build_voice_contour(base_timbre, temperament, m, total_base_st, species_inflect_st)

	# Layer object acoustic signature right into the vocal cry!
	if not sig_key.is_empty():
		var sig_gain: float = sig_db + (1.5 if (m == "special" or m == "ultimate" or m == "discover") else 0.0)
		syllables.append({
			"key": sig_key,
			"delay_s": sig_delay_s,
			"pitch": pow(2.0, clampf(sig_pitch_st, -12.0, 12.0) / 12.0),
			"db": sig_gain,
			"detune": false,
			"is_signature": true,
		})

	# Record full procedural vocal plan for diagnostics & verification
	_last_voice_profile = {
		"species_id": species_id,
		"display_name": String(blueprint.get("display_name", "")),
		"timbre": base_timbre,
		"dominant_material": dominant_mat,
		"temperament": temperament,
		"mood": m,
		"height_m": height_m,
		"size_pitch_st": snappedf(size_pitch_st, 0.01),
		"species_inflect_st": snappedf(species_inflect_st, 0.01),
		"signature_layer": sig_key,
		"syllable_count": syllables.size(),
		"syllables": syllables.duplicate(true),
	}

	# Dispatch immediate notes now, queue delayed syllables cleanly via _voice_queue
	for syl in syllables:
		var d_s: float = float(syl.get("delay_s", 0.0))
		if d_s <= 0.001:
			_play_key(String(syl["key"]), float(syl["pitch"]), float(syl["db"]), bool(syl.get("detune", false)))
		else:
			if _is_headless:
				# In headless runs _process may not tick; ensure the stream builds cleanly
				_get_or_build_stream(String(syl["key"]))
			else:
				_voice_queue.append(syl)


func get_last_voice_profile() -> Dictionary:
	return _last_voice_profile.duplicate(true)


# =============================================================================
# Public Battle, Combo, Reaction & Studio Preview SFX API
# =============================================================================

## Plays environmental reaction & combat foley.
## Supports all legacy ReactionGraph keys PLUS new battle SFX:
## hit_combo_1..3, hit_crit, counter_ready, counter_strike, thermal_wave,
## camera_shutter_snap, ability_windup, rubber_bounce, lamp_ping.
func play_reaction_sfx(kind: String, volume_offset_db: float = 0.0, pitch_scale_override: float = 1.0) -> void:
	var key: String = _normalize_reaction_kind(kind)
	var pitch_s: float = clampf(pitch_scale_override, 0.5, 2.0)
	if key == "perfect_dodge":
		_witch_time_timer = 0.45
	_play_key(key, pitch_s, volume_offset_db, true)


## Plays a 3-hit escalating combo strike (step 1 -> 2 -> 3) with optional electric-crystal crit layer!
func play_combo_hit(combo_step: int, is_crit: bool = false) -> void:
	var step: int = clampi(combo_step, 1, 3)
	var key: String = "hit_combo_%d" % step
	var pitch_step: float = 1.0 + float(step - 1) * 0.045
	var db_boost: float = float(step - 1) * 0.65
	_play_key(key, pitch_step, db_boost, true)
	if is_crit:
		_play_key("hit_crit", 1.0 + float(step - 1) * 0.03, 0.8, false)


## Plays a layered studio move preview or combat cast cue matched to channel, slot, and specimen!
func play_studio_move_sfx(channel: String, slot: String, blueprint: Dictionary = {}) -> void:
	var ch: String = channel.strip_edges().to_lower()
	var sl: String = slot.strip_edges().to_lower()
	var is_sig: bool = (sl == "signature" or sl == "ultimate")
	var is_core: bool = (sl == "core_1" or sl == "core_2" or sl == "special")

	# 1. Specimen vocal effort / signature cry
	if not blueprint.is_empty():
		var voice_mood: String = "ultimate" if is_sig else ("special" if is_core else "attack")
		play_creature_voice_for_blueprint(blueprint, voice_mood)

	# 2. Optional rising harmonic charge cue for heavy / signature slots
	if is_sig or sl == "core_2":
		_play_key("ability_windup", 1.08 if is_sig else 1.0, -2.5 if is_sig else -4.0, false)

	# 3. Channel-matched physical spectacle impact (slight stagger after windup when live)
	var fx_key: String = "hit_combo_3" if is_sig else ("hit_heavy" if is_core else "hit_combo_1")
	var secondary_key: String = ""
	match ch:
		"electric":
			fx_key = "electric_arc"
			if is_sig:
				secondary_key = "counter_strike"
		"thermal":
			fx_key = "thermal_wave"
			if is_sig:
				secondary_key = "steam_quench"
		"fluid":
			fx_key = "hydrant_rupture" if (is_sig or is_core) else "steam_quench"
		"acoustic":
			fx_key = "bronze_bell"
			if is_sig:
				secondary_key = "brittle_shatter"
		"optical":
			fx_key = "optical_beam"
			if is_sig:
				secondary_key = "counter_ready"
		"kinetic":
			fx_key = "stagger_break" if is_sig else ("hit_heavy" if is_core else "hit_combo_2")
		_:
			fx_key = "hit_heavy" if is_sig else "hit_light"

	var fx_delay: float = 0.08 if (is_sig and not _is_headless) else 0.0
	if fx_delay > 0.0:
		_voice_queue.append({"key": fx_key, "delay_s": fx_delay, "pitch": 1.0, "db": 0.5 if is_sig else 0.0, "detune": true})
	else:
		_play_key(fx_key, 1.0, 0.5 if is_sig else 0.0, true)

	if not secondary_key.is_empty():
		if _is_headless:
			_get_or_build_stream(secondary_key)
		else:
			_voice_queue.append({"key": secondary_key, "delay_s": fx_delay + 0.075, "pitch": 1.0, "db": -1.5, "detune": false})


## Plays understated tactile UI, emergence, discovery, and map radar cues.
func play_ui_sfx(kind: String, volume_offset_db: float = 0.0) -> void:
	var key: String = _normalize_ui_kind(kind)
	_play_key(key, 1.0, volume_offset_db, false)


## The scan flow's reveal cues, one per beat (see REVEAL_SFX_KEYS). Unknown names stay silent.
func play_reveal_sfx(kind: String, pitch_scale: float = 1.0, volume_offset_db: float = 0.0) -> void:
	var key: String = kind.strip_edges().to_lower()
	if REVEAL_SFX_KEYS.has(key):
		_play_key(key, pitch_scale, volume_offset_db, false)


## Which cue a beat of the reveal plays, and at what pitch: {} when the beat has no cue of its own
## (the creature's own voice is played for "voice"). Each stat and each move is dealt a step higher.
static func reveal_cue_for_beat(beat_id: String, info: Dictionary = {}) -> Dictionary:
	match beat_id:
		"silhouette":
			return {"key": "reveal_charge", "pitch": 1.0}
		"rarity":
			return {"key": reveal_rarity_key(String(info.get("tier", "common"))), "pitch": 1.0}
		"entrance":
			return {"key": "reveal_materialize", "pitch": 1.0}
		"name":
			return {"key": "reveal_name_stamp", "pitch": 1.0}
		"discovery":
			return {"key": "reveal_new_species", "pitch": 1.0}
		"stat":
			return {"key": "reveal_deal", "pitch": 1.0 + 0.05 * float(int(info.get("index", 0)))}
		"move":
			return {"key": "reveal_deal", "pitch": 0.80 + 0.06 * float(int(info.get("index", 0)))}
		"done":
			return {"key": "reveal_ready", "pitch": 1.0}
	return {}


## Which cue a moment inside a beat plays: the impact when the creature lands solid, deeper for a
## rarer creature. {} for a moment with no cue of its own ("call" is the creature's own voice).
static func reveal_cue_for_moment(cue_id: String, info: Dictionary = {}) -> Dictionary:
	if cue_id == "impact":
		return {"key": "reveal_impact", "pitch": 1.0 - 0.04 * float(clampi(int(info.get("rank", 0)), 0, 4))}
	return {}


## Builds reveal cues that are not built yet, at most `max_keys` per call, and returns how many
## are still to build. Called once a frame while a scan waits, so the reveal never stalls.
func prewarm_reveal_bank(max_keys: int = 1) -> int:
	var built: int = 0
	var remaining: int = 0
	for key in REVEAL_SFX_KEYS:
		if _bank.has(key):
			continue
		if built < max_keys:
			_get_or_build_stream(key)
			built += 1
		else:
			remaining += 1
	return remaining


## The rarity cue for a tier name: a rarer tier plays more notes, higher and fuller.
static func reveal_rarity_key(tier: String) -> String:
	var key: String = "reveal_rarity_%s" % tier.strip_edges().to_lower()
	return key if REVEAL_SFX_KEYS.has(key) else "reveal_rarity_common"


## Plays the celebratory 44.1 kHz stereo Major-9th brass/chime Duel Victory Fanfare.
func play_duel_victory_fanfare(volume_offset_db: float = 0.0) -> void:
	_play_key("duel_victory_fanfare", 1.0, volume_offset_db, false)


## Plays the punchy ZZZ-style 44.1 kHz stereo Quick-Assist Tag-In whoosh + chime.
func play_tag_in_assist(volume_offset_db: float = 0.0) -> void:
	_play_key("tag_in_assist", 1.0, volume_offset_db, true)


## Plays the radiant 44.1 kHz stereo Evolution Sidegrade Attunement metamorphosis cue.
func play_evolution_attune(volume_offset_db: float = 0.0) -> void:
	_play_key("evolution_attune", 1.0, volume_offset_db, false)


## Plays the deep brassy 44.1 kHz stereo Co-Op Boss Raid Alarm Horn (1.4 s, lazy/async).
func play_boss_alarm_horn(volume_offset_db: float = 0.0) -> void:
	_play_key("boss_alarm_horn", 1.0, volume_offset_db, false)


## Plays the triumphant 44.1 kHz stereo 4-voice Co-Op Boss Raid Victory Fanfare (1.8 s, lazy/async).
func play_boss_raid_victory(volume_offset_db: float = 0.0) -> void:
	_play_key("boss_raid_victory", 1.0, volume_offset_db, false)


## Plays the crisp 2-stage Leica M focal-plane cloth mechanical shutter transient (0.18 s, 44.1 kHz stereo).
func play_camera_shutter_click(volume_offset_db: float = 0.0) -> void:
	_play_key("camera_shutter_click", 1.0, volume_offset_db, false)


## Layers crisp material-specific acoustic impact resonance (ceramic snap, metallic clang,
## crystal chime, wood knock, or soft textile thump) calibrated by hit intensity (0.2 .. 2.0).
func play_material_hit(material_family: String, intensity: float = 1.0) -> void:
	var key: String = normalize_material_hit_key(material_family)
	var clamped_i: float = clampf(intensity, 0.2, 2.0)
	var db_offset: float = clampf(linear_to_db(clamped_i), -10.0, 4.0)
	var pitch_scale: float = lerpf(0.94, 1.08, clampf((clamped_i - 0.3) / 1.4, 0.0, 1.0))
	_play_key(key, pitch_scale, db_offset, true)


## Maps any Scanmon material family or alias onto its canonical material impact resonance key.
func normalize_material_hit_key(material_family: String) -> String:
	var m: String = material_family.strip_edges().to_lower()
	match m:
		"ceramic_mineral", "ceramic", "thermal_ceramic", "stoneware", "porcelain", "clay", "pottery":
			return "mat_hit_ceramic"
		"metal_alloy", "metal", "metal_iridescent", "brass", "steel", "copper", "iron", "aluminum", "alloy":
			return "mat_hit_metal"
		"glass_crystalline", "crystal", "glass", "glass_resonant", "prism", "quartz":
			return "mat_hit_crystal"
		"wood", "bamboo", "spruce", "rosewood", "timber", "marimba", "polymer_plastic", "composite_hybrid":
			return "mat_hit_wood"
		"organic_fibrous", "textile", "felt", "wool", "cloth", "plush", "cushion", "elastomer_rubber", "rubber", "soft":
			return "mat_hit_textile"
		_:
			return "mat_hit_ceramic"


# =============================================================================
# Audio 2.0 Public Helpers (Footsteps, Squad, Dialogue, Quest & Boss Break)
# =============================================================================

## Plays a surface-matched trainer footstep ("stone", "wet_cobble", "grass") with subtle organic pitch variance (0.93..1.08).
func play_trainer_footstep(surface_kind: String = "stone") -> void:
	var key: String = _normalize_footstep_surface(surface_kind)
	var pitch_var: float = randf_range(0.93, 1.08)
	_play_key(key, pitch_var, 0.0, false)


## Plays squad deployment, recall, tactical command, or Synchro Shift SFX ("deploy", "recall", "command", "synchro").
func play_squad_sfx(kind: String, volume_offset_db: float = 0.0) -> void:
	var k: String = kind.strip_edges().to_lower()
	var key: String = "squad_deploy"
	match k:
		"deploy", "squad_deploy", "toss", "summon", "materialize":
			key = "squad_deploy"
		"recall", "squad_recall", "return", "standby":
			key = "squad_recall"
		"command", "squad_command", "focus", "burst", "order":
			key = "squad_command"
		"synchro", "synchro_shift", "shift", "camera_shift", "control_shift":
			key = "synchro_shift"
		_:
			key = "squad_deploy"
	_play_key(key, 1.0, volume_offset_db, false)


## Plays warm Leica editorial NPC dialogue cues ("open" / "select").
func play_dialogue_sfx(kind: String = "open", volume_offset_db: float = 0.0) -> void:
	var k: String = kind.strip_edges().to_lower()
	var key: String = "npc_dialogue_select" if (
		k == "select"
		or k == "npc_dialogue_select"
		or k == "choice"
		or k == "confirm"
		or k == "next"
	) else "npc_dialogue_open"
	_play_key(key, 1.0, volume_offset_db, false)


## Plays the uplifting 4-note arpeggiated ceramic-and-brass Quest Complete accomplishment fanfare.
func play_quest_complete(volume_offset_db: float = 0.0) -> void:
	_play_key("quest_complete_chime", 1.0, volume_offset_db, false)


## Plays the massive multi-layered Kaiju Weakpoint Armor Shatter impact + sub-drop + crystalline debris shimmer.
func play_boss_part_break(volume_offset_db: float = 0.0) -> void:
	_play_key("boss_part_break", 1.0, volume_offset_db, false)


## Plays the snappy 3-hit martial-arts human Trainer "HUSS! HUSS! HUSS!!" punch exhalation & fist crack!
func play_trainer_huss(combo_step: int = 1, volume_offset_db: float = 0.0) -> void:
	var step_i: int = clampi(combo_step, 1, 3)
	var key := "trainer_huss_%d" % step_i
	var pitch_j: float = randf_range(0.97, 1.03)
	_play_key(key, pitch_j, volume_offset_db + (1.2 if step_i == 3 else 0.0), false)


func _normalize_footstep_surface(surface_kind: String) -> String:
	var s: String = surface_kind.strip_edges().to_lower()
	match s:
		"wet_cobble", "step_wet_cobble", "wet", "rain", "puddle", "water", "slick", "wet_stone":
			return "step_wet_cobble"
		"grass", "step_grass", "turf", "park", "lawn", "dirt", "earth", "soil", "foliage":
			return "step_grass"
		_:
			return "step_stone"


# =============================================================================
# Public Adaptive Music & City Soundscape API
# =============================================================================

## Selects active city soundscape & exploration groove:
## "nyc_manhattan_lower", "tokyo_shibuya", "london_soho" ("london"), or "seoul_hongdae" ("seoul").
func set_city_soundscape(city_id: String) -> void:
	var norm: String = _normalize_city_id(city_id)
	var changed: bool = (norm != _city_id)
	_city_id = norm
	if not changed:
		return
	if _is_headless or muted:
		return
	_ensure_players()
	# Hot-swap city ambience & exploration music seamlessly keeping exact bar phase (zero main-thread stall!)
	var new_amb := _request_stream_nonblocking(_get_city_ambience_key())
	if _ambience_player != null and new_amb != null:
		var was_playing: bool = _ambience_player.playing
		_ambience_player.stream = new_amb
		if was_playing and _ambience_active:
			_ambience_player.play()
	elif _ambience_active:
		_pending_ambience_sync = true

	var new_explore := _request_stream_nonblocking(_get_city_music_key())
	if _music_explore_player != null and new_explore != null:
		var pos_s: float = _music_explore_player.get_playback_position() if _music_explore_player.playing else 0.0
		var was_playing_m: bool = _music_explore_player.playing
		_music_explore_player.stream = new_explore
		if was_playing_m:
			_music_explore_player.play(fmod(pos_s, MUSIC_LOOP_DURATION_S))
			if _music_combat_player != null and _music_combat_player.playing:
				_music_combat_player.seek(fmod(pos_s, MUSIC_LOOP_DURATION_S))
	elif _music_state != "silent":
		_pending_music_sync = true


## Unified adaptive music context setter: switches city ("nyc_manhattan_lower",
## "tokyo_shibuya", "london_soho" / "london"), mode ("explore", "combat", "inspect",
## "pause", "victory", "silent"), and phase-locked combat intensity (0.0 .. 1.0).
func set_music_context(city: String, mode: String = "explore", combat_intensity: float = -1.0) -> void:
	set_city_soundscape(city)
	set_music_state(mode)
	if combat_intensity >= 0.0:
		set_combat_intensity(combat_intensity)
	elif _music_state == "explore":
		set_combat_intensity(0.0)
	if not _is_headless and not muted and _music_state != "silent":
		_ensure_live_music_playing()
		_update_music_mix_volumes(0.08)


## Sets dynamic combat intensity (0.0 = calm city exploration, 1.0 = peak battle groove).
## Phase-locks music_combat_layer seamlessly over NYC or Tokyo exploration music!
func set_combat_intensity(intensity_01: float) -> void:
	_combat_intensity_target = clampf(intensity_01, 0.0, 1.0)
	if _is_headless:
		_combat_intensity = _combat_intensity_target
	if _combat_intensity_target > 0.15 and _music_state == "explore":
		_music_state = "combat"
		_filter_cutoff_target = FILTER_OPEN_HZ
	elif _combat_intensity_target <= 0.05 and _music_state == "combat":
		_music_state = "explore"
	if not _is_headless and not muted and _music_state != "silent":
		_ensure_live_music_playing()


## Transitions adaptive music & bus filter state:
## "silent", "inspect" (warm muffled studio), "pause", "explore" (wide city groove),
## "combat" (phase-locked drums+bass layer engaged), "victory".
func set_music_state(state: String, immediate: bool = false) -> void:
	var s: String = state.strip_edges().to_lower()
	match s:
		"silent", "off", "none":
			_music_state = "silent"
			_filter_cutoff_target = FILTER_PAUSE_HZ
			_combat_intensity_target = 0.0
		"inspect", "studio", "scan", "emergence":
			_music_state = "inspect"
			_filter_cutoff_target = FILTER_INSPECT_HZ
			_combat_intensity_target = 0.0
		"pause", "map", "menu":
			_music_state = "pause"
			_filter_cutoff_target = FILTER_PAUSE_HZ
			_combat_intensity_target = 0.0
		"combat", "battle":
			_music_state = "combat"
			_filter_cutoff_target = FILTER_OPEN_HZ
			if _combat_intensity_target < 0.75:
				_combat_intensity_target = 0.85
		"victory":
			_music_state = "victory"
			_filter_cutoff_target = FILTER_OPEN_HZ
			_combat_intensity_target = 0.25
		_:
			_music_state = "explore"
			_filter_cutoff_target = FILTER_OPEN_HZ
			_combat_intensity_target = 0.0

	if immediate or _is_headless:
		_filter_cutoff_cur = _filter_cutoff_target
		_combat_intensity = _combat_intensity_target
		if _music_lpf != null:
			_music_lpf.cutoff_hz = _filter_cutoff_cur

	if _is_headless:
		return

	if _music_state == "silent" or muted:
		_stop_music_players()
		return

	_ensure_live_music_playing()
	_update_music_mix_volumes(1.0 if immediate else 0.05)


## Switches the 3-layer phase-locked Boss Raid soundtrack seamlessly via non-blocking WorkerThreadPool:
## 0 = off (returns cleanly to city explore/combat music),
## 1 = rally (anomaly tension pulse & sub-bass heartbeat),
## 2 = phase1 (heroic Kaiju raid orchestral/synth-brass drive),
## 3 = overdrive (electrified weakpoint-shatter overdrive with counter-melody & double-time snare).
func set_raid_music_phase(phase: int) -> void:
	var clamped_phase: int = clampi(phase, 0, 3)
	var prev_phase: int = _raid_music_phase
	_raid_music_phase = clamped_phase

	if clamped_phase > 0:
		_filter_cutoff_target = FILTER_OPEN_HZ
		# Pre-queue the next raid phase stem asynchronously so phase escalations stay hitch-free!
		if not _is_headless:
			if clamped_phase == 1:
				_queue_async_stream("music_raid_phase1")
			elif clamped_phase == 2:
				_queue_async_stream("music_raid_overdrive")
	else:
		if _music_state == "inspect":
			_filter_cutoff_target = FILTER_INSPECT_HZ
		elif _music_state == "pause":
			_filter_cutoff_target = FILTER_PAUSE_HZ
		else:
			_filter_cutoff_target = FILTER_OPEN_HZ

	if _is_headless or muted or _music_state == "silent":
		return
	if clamped_phase == prev_phase and _music_raid_player != null and (_music_raid_player.playing == (clamped_phase > 0)):
		return

	_ensure_players()
	_sync_raid_music_player()
	_ensure_live_music_playing()
	_update_music_mix_volumes(0.08)


func get_raid_music_phase() -> int:
	return _raid_music_phase


func _get_raid_music_key(phase_override: int = -1) -> String:
	var ph: int = _raid_music_phase if phase_override < 0 else phase_override
	match ph:
		1:
			return "music_raid_rally"
		2:
			return "music_raid_phase1"
		3:
			return "music_raid_overdrive"
		_:
			return ""


func get_music_state_info() -> Dictionary:
	return {
		"city_id": _city_id,
		"explore_stem_key": _get_city_music_key(),
		"ambience_stem_key": _get_city_ambience_key(),
		"music_state": _music_state,
		"combat_intensity": snappedf(_combat_intensity, 0.001),
		"combat_intensity_target": snappedf(_combat_intensity_target, 0.001),
		"raid_music_phase": _raid_music_phase,
		"raid_stem_key": _get_raid_music_key(),
		"filter_cutoff_hz": snappedf(_filter_cutoff_cur, 0.1),
		"ambience_active": _ambience_active,
		"explore_playing": _music_explore_player != null and _music_explore_player.playing,
		"combat_playing": _music_combat_player != null and _music_combat_player.playing,
		"raid_playing": _music_raid_player != null and _music_raid_player.playing,
	}


## Smoothly fades city ambience & exploration music in (PLAY mode) or gently muffles (INSPECT / SCAN).
func set_nyc_ambience_active(enabled: bool, immediate: bool = false) -> void:
	_ambience_active = enabled
	_ensure_players()
	set_music_state("explore" if enabled else "inspect", immediate)

	if _ambience_tween != null and _ambience_tween.is_valid():
		_ambience_tween.kill()
		_ambience_tween = null

	if _is_headless or _ambience_player == null or not _ambience_player.is_inside_tree():
		if _ambience_player != null:
			_ambience_player.volume_db = (AMBIENCE_BASE_DB + master_volume_db) if (enabled and not muted) else AMBIENCE_SILENT_DB
		return

	var amb_stream := _request_stream_nonblocking(_get_city_ambience_key())
	if amb_stream == null:
		_pending_ambience_sync = enabled
		return
	if _ambience_player.stream != amb_stream:
		_ambience_player.stream = amb_stream

	if muted:
		_ambience_player.volume_db = AMBIENCE_SILENT_DB
		if _ambience_player.playing:
			_ambience_player.stop()
		return

	if enabled:
		var target_db: float = AMBIENCE_BASE_DB + master_volume_db
		if immediate:
			_ambience_player.volume_db = target_db
			if not _ambience_player.playing:
				_ambience_player.play()
		else:
			if not _ambience_player.playing:
				_ambience_player.volume_db = AMBIENCE_SILENT_DB
				_ambience_player.play()
			_ambience_tween = create_tween()
			_ambience_tween.set_trans(Tween.TRANS_SINE)
			_ambience_tween.set_ease(Tween.EASE_OUT)
			_ambience_tween.tween_property(_ambience_player, "volume_db", target_db, AMBIENCE_FADE_IN_S)
	else:
		if not _ambience_player.playing:
			_ambience_player.volume_db = AMBIENCE_SILENT_DB
			return
		if immediate:
			_ambience_player.volume_db = AMBIENCE_SILENT_DB
			_ambience_player.stop()
		else:
			_ambience_tween = create_tween()
			_ambience_tween.set_trans(Tween.TRANS_SINE)
			_ambience_tween.set_ease(Tween.EASE_IN)
			_ambience_tween.tween_property(_ambience_player, "volume_db", AMBIENCE_SILENT_DB, AMBIENCE_FADE_OUT_S)
			_ambience_tween.tween_callback(func():
				if not _ambience_active and _ambience_player != null:
					_ambience_player.stop()
			)


## Stops all currently playing pooled SFX voices and clears queued syllables.
func stop_all_sfx() -> void:
	_voice_queue.clear()
	for p in _sfx_players:
		if p != null and p.playing:
			p.stop()


func get_last_played_info() -> Dictionary:
	return {
		"key": _last_played_key,
		"pitch_scale": _last_pitch_scale,
		"play_count": _play_count,
	}


# =============================================================================
# AudioServer Mastering Bus Chain (Idempotent & Headless-Safe)
# =============================================================================

func _ensure_audio_buses() -> void:
	if _buses_ready:
		return

	# 1. Master Bus Soft Limiter (prevents any clipping during chaotic multi-hit chains!)
	var master_idx: int = AudioServer.get_bus_index(BUS_MASTER)
	if master_idx >= 0:
		var has_limiter: bool = false
		for ei in range(AudioServer.get_bus_effect_count(master_idx)):
			if AudioServer.get_bus_effect(master_idx, ei) is AudioEffectLimiter:
				has_limiter = true
				break
		if not has_limiter:
			var limiter := AudioEffectLimiter.new()
			limiter.ceiling_db = -0.5
			limiter.threshold_db = -2.5
			limiter.soft_clip_db = 2.0
			limiter.soft_clip_ratio = 10.0
			AudioServer.add_bus_effect(master_idx, limiter)

	# 2. ScanmonSFX Bus: Crisp Open-Plaza Urban Slapback Reverb + Studio Glue Compressor
	var sfx_idx: int = AudioServer.get_bus_index(BUS_SFX)
	if sfx_idx < 0:
		AudioServer.add_bus()
		sfx_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(sfx_idx, BUS_SFX)
		AudioServer.set_bus_send(sfx_idx, BUS_MASTER)
	if sfx_idx >= 0:
		_sfx_bus_name = BUS_SFX
		if AudioServer.get_bus_effect_count(sfx_idx) == 0:
			var rev := AudioEffectReverb.new()
			rev.room_size = 0.22
			rev.damping = 0.56
			rev.spread = 0.85
			rev.hipass = 0.16
			rev.dry = 0.94
			rev.wet = 0.14
			AudioServer.add_bus_effect(sfx_idx, rev)

			var comp := AudioEffectCompressor.new()
			comp.threshold = -10.0
			comp.ratio = 3.2
			comp.attack_us = 1800.0
			comp.release_ms = 95.0
			comp.gain = 1.0
			AudioServer.add_bus_effect(sfx_idx, comp)

	# 3. ScanmonMusic Bus: Dynamic Low-Pass Filter (Studio/Pause/Witch-Time muffle) + Gentle Comp
	var mus_idx: int = AudioServer.get_bus_index(BUS_MUSIC)
	if mus_idx < 0:
		AudioServer.add_bus()
		mus_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(mus_idx, BUS_MUSIC)
		AudioServer.set_bus_send(mus_idx, BUS_MASTER)
	if mus_idx >= 0:
		_music_bus_name = BUS_MUSIC
		_music_lpf = null
		for ei in range(AudioServer.get_bus_effect_count(mus_idx)):
			var eff: AudioEffect = AudioServer.get_bus_effect(mus_idx, ei)
			if eff is AudioEffectLowPassFilter:
				_music_lpf = eff as AudioEffectLowPassFilter
				break
		if _music_lpf == null:
			_music_lpf = AudioEffectLowPassFilter.new()
			_music_lpf.cutoff_hz = _filter_cutoff_cur
			_music_lpf.resonance = 0.5
			AudioServer.add_bus_effect(mus_idx, _music_lpf)

			var mcomp := AudioEffectCompressor.new()
			mcomp.threshold = -14.0
			mcomp.ratio = 2.0
			mcomp.release_ms = 140.0
			AudioServer.add_bus_effect(mus_idx, mcomp)

	_buses_ready = true


# =============================================================================
# Internal Playback Pool, Music Sync & Vocal Contour Helpers
# =============================================================================

func _detect_headless_audio() -> bool:
	if OS.has_feature("headless"):
		return true
	if DisplayServer.get_name().to_lower() == "headless":
		return true
	if AudioServer.get_driver_name().to_lower() == "dummy":
		return true
	return false


func _ensure_players() -> void:
	_ensure_audio_buses()
	if _sfx_players.is_empty():
		_sfx_player_base_db.resize(SFX_POOL_SIZE)
		_sfx_player_timestamps_ms.resize(SFX_POOL_SIZE)
		for i in range(SFX_POOL_SIZE):
			var p := AudioStreamPlayer.new()
			p.name = "SFXPlayer_%02d" % i
			p.bus = _sfx_bus_name
			add_child(p)
			_sfx_players.append(p)
			_sfx_player_base_db[i] = 0.0
			_sfx_player_timestamps_ms[i] = 0

	if _ambience_player == null:
		_ambience_player = AudioStreamPlayer.new()
		_ambience_player.name = "CityAmbiencePlayer"
		_ambience_player.bus = _music_bus_name
		_ambience_player.volume_db = AMBIENCE_SILENT_DB
		add_child(_ambience_player)

	if _music_explore_player == null:
		_music_explore_player = AudioStreamPlayer.new()
		_music_explore_player.name = "MusicExplorePlayer"
		_music_explore_player.bus = _music_bus_name
		_music_explore_player.volume_db = MUSIC_SILENT_DB
		add_child(_music_explore_player)

	if _music_combat_player == null:
		_music_combat_player = AudioStreamPlayer.new()
		_music_combat_player.name = "MusicCombatLayerPlayer"
		_music_combat_player.bus = _music_bus_name
		_music_combat_player.volume_db = MUSIC_SILENT_DB
		add_child(_music_combat_player)

	if _music_raid_player == null:
		_music_raid_player = AudioStreamPlayer.new()
		_music_raid_player.name = "MusicRaidPlayer"
		_music_raid_player.bus = _music_bus_name
		_music_raid_player.volume_db = MUSIC_SILENT_DB
		add_child(_music_raid_player)


func _kickoff_async_music_prewarm() -> void:
	var keys: Array[String] = [
		"music_nyc_explore",
		"music_combat_layer",
		"nyc_park_ambience",
		"duel_victory_fanfare",
		"tag_in_assist",
		"evolution_attune",
		"camera_shutter_click",
		"boss_alarm_horn",
		"boss_raid_victory",
		"boss_part_break",
		"music_tokyo_explore",
		"tokyo_shibuya_ambience",
		"music_london_explore",
		"london_soho_ambience",
		"music_seoul_explore",
		"seoul_hongdae_ambience",
		"music_raid_rally",
		"music_raid_phase1",
		"music_raid_overdrive",
	]
	for k in keys:
		_queue_async_stream(k)


## Enqueues background WorkerThreadPool synthesis for `key` WITHOUT EVER blocking the main thread.
## Returns the cached AudioStreamWAV immediately if already built, or `null` while building async.
func _queue_async_stream(key: String) -> AudioStreamWAV:
	if _bank.has(key):
		return _bank[key] as AudioStreamWAV
	if _music_bank.has(key):
		return _music_bank[key] as AudioStreamWAV
	_ensure_sine_lut()
	if not _async_inflight.has(key):
		_async_inflight[key] = true
		var tid: int = WorkerThreadPool.add_task(func():
			var t0: int = Time.get_ticks_usec()
			var built: AudioStreamWAV = _synthesize_by_key(key)
			var elapsed: int = Time.get_ticks_usec() - t0
			_async_mutex.lock()
			_async_built[key] = {"wav": built, "usec": elapsed}
			_async_mutex.unlock()
		)
		_async_task_ids.append(tid)
	return null


func _request_stream_nonblocking(key: String) -> AudioStreamWAV:
	if _bank.has(key):
		return _bank[key] as AudioStreamWAV
	if _music_bank.has(key):
		return _music_bank[key] as AudioStreamWAV
	if _is_headless:
		return _get_or_build_stream(key)
	return _queue_async_stream(key)


func _drain_async_streams() -> void:
	_async_mutex.lock()
	if _async_built.is_empty():
		_async_mutex.unlock()
		return
	var ready_map: Dictionary = _async_built.duplicate()
	_async_built.clear()
	_async_mutex.unlock()

	var any_music_ready: bool = false
	for k in ready_map.keys():
		var item: Dictionary = ready_map[k]
		var wav: AudioStreamWAV = item.get("wav", null)
		var elapsed: int = int(item.get("usec", 0))
		_async_inflight.erase(k)
		if wav != null:
			if _is_music_stem_key(k):
				if not _music_bank.has(k):
					_music_synth_usec += elapsed
					_music_bank[k] = wav
					_music_bank_bytes += wav.data.size()
				any_music_ready = true
			else:
				if not _bank.has(k):
					_synth_total_usec += elapsed
					_bank[k] = wav
					_bank_bytes += wav.data.size()

	# Reap completed worker task IDs cleanly
	var kept_ids: Array[int] = []
	for tid in _async_task_ids:
		if WorkerThreadPool.is_task_completed(tid):
			WorkerThreadPool.wait_for_task_completion(tid)
		else:
			kept_ids.append(tid)
	_async_task_ids = kept_ids

	if any_music_ready:
		if _pending_music_sync and _music_state != "silent" and not muted:
			_pending_music_sync = false
			_ensure_live_music_playing()
			_update_music_mix_volumes(0.1)
		if _pending_ambience_sync and _ambience_active and not muted:
			_pending_ambience_sync = false
			set_nyc_ambience_active(true, false)


func _sync_raid_music_player() -> void:
	if _is_headless or muted or _music_raid_player == null or not _music_raid_player.is_inside_tree():
		return
	if _raid_music_phase <= 0:
		return
	var raid_key: String = _get_raid_music_key()
	if raid_key.is_empty():
		return
	var raid_stream := _request_stream_nonblocking(raid_key)
	if raid_stream == null:
		_pending_music_sync = true
		return
	var sync_pos: float = 0.0
	if _music_raid_player.playing:
		sync_pos = fmod(_music_raid_player.get_playback_position(), MUSIC_LOOP_DURATION_S)
	elif _music_explore_player != null and _music_explore_player.playing:
		sync_pos = fmod(_music_explore_player.get_playback_position(), MUSIC_LOOP_DURATION_S)
	elif _music_combat_player != null and _music_combat_player.playing:
		sync_pos = fmod(_music_combat_player.get_playback_position(), MUSIC_LOOP_DURATION_S)
	if _music_raid_player.stream != raid_stream:
		_music_raid_player.stream = raid_stream
		_music_raid_player.volume_db = _raid_db_cur + master_volume_db
		_music_raid_player.play(sync_pos)
	elif not _music_raid_player.playing:
		_music_raid_player.volume_db = _raid_db_cur + master_volume_db
		_music_raid_player.play(sync_pos)


func _ensure_live_music_playing() -> void:
	if _is_headless or muted or _music_explore_player == null or _music_combat_player == null:
		return
	if not _music_explore_player.is_inside_tree():
		return

	if _raid_music_phase > 0:
		_sync_raid_music_player()

	var exp_stream := _request_stream_nonblocking(_get_city_music_key())
	var cmb_stream := _request_stream_nonblocking("music_combat_layer")
	if exp_stream == null or cmb_stream == null:
		_pending_music_sync = true
		return
	if exp_stream != null and _music_explore_player.stream != exp_stream:
		_music_explore_player.stream = exp_stream
	if cmb_stream != null and _music_combat_player.stream != cmb_stream:
		_music_combat_player.stream = cmb_stream

	var ref_pos: float = 0.0
	if _music_raid_player != null and _music_raid_player.playing:
		ref_pos = fmod(_music_raid_player.get_playback_position(), MUSIC_LOOP_DURATION_S)
	elif _music_explore_player.playing:
		ref_pos = fmod(_music_explore_player.get_playback_position(), MUSIC_LOOP_DURATION_S)

	if not _music_explore_player.playing and _music_explore_player.stream != null:
		_music_explore_player.volume_db = _explore_db_cur + master_volume_db
		_music_explore_player.play(ref_pos)
	if not _music_combat_player.playing and _music_combat_player.stream != null:
		var sync_pos: float = fmod(_music_explore_player.get_playback_position(), MUSIC_LOOP_DURATION_S) if _music_explore_player.playing else ref_pos
		_music_combat_player.volume_db = _combat_db_cur + master_volume_db
		_music_combat_player.play(sync_pos)


func _stop_music_players() -> void:
	if _music_explore_player != null and _music_explore_player.playing:
		_music_explore_player.stop()
	if _music_combat_player != null and _music_combat_player.playing:
		_music_combat_player.stop()
	if _music_raid_player != null and _music_raid_player.playing:
		_music_raid_player.stop()
	_explore_db_cur = MUSIC_SILENT_DB
	_combat_db_cur = MUSIC_SILENT_DB
	_raid_db_cur = MUSIC_SILENT_DB


func _update_music_mix_volumes(dt: float) -> void:
	if _music_explore_player == null or _music_combat_player == null:
		return
	if muted or _music_state == "silent":
		_music_explore_player.volume_db = MUSIC_SILENT_DB
		_music_combat_player.volume_db = MUSIC_SILENT_DB
		if _music_raid_player != null:
			_music_raid_player.volume_db = MUSIC_SILENT_DB
		return

	var target_exp_db: float
	var target_cmb_db: float
	var target_raid_db: float = MUSIC_SILENT_DB
	if _raid_music_phase > 0:
		target_exp_db = MUSIC_SILENT_DB
		target_cmb_db = MUSIC_SILENT_DB
		if _raid_music_phase == 1:
			target_raid_db = MUSIC_RAID_RALLY_DB
		elif _raid_music_phase == 2:
			target_raid_db = MUSIC_RAID_PHASE1_DB
		else:
			target_raid_db = MUSIC_RAID_OVERDRIVE_DB
	else:
		var base_explore: float = MUSIC_INSPECT_DB if (_music_state == "inspect" or _music_state == "pause") else MUSIC_EXPLORE_DB
		# Gently duck exploration bed by ~2.2 dB when combat layer hits peak so percussion punches cleanly
		target_exp_db = base_explore - _combat_intensity * 2.2
		target_cmb_db = MUSIC_SILENT_DB if _combat_intensity < 0.015 else lerpf(-34.0, MUSIC_COMBAT_MAX_DB, sqrt(_combat_intensity))

	var alpha: float = clampf(dt * 4.5, 0.0, 1.0)
	_explore_db_cur = lerpf(_explore_db_cur, target_exp_db, alpha)
	_combat_db_cur = lerpf(_combat_db_cur, target_cmb_db, alpha)
	_raid_db_cur = lerpf(_raid_db_cur, target_raid_db, alpha)

	_music_explore_player.volume_db = _explore_db_cur + master_volume_db
	_music_combat_player.volume_db = _combat_db_cur + master_volume_db
	if _music_raid_player != null:
		_music_raid_player.volume_db = _raid_db_cur + master_volume_db
		if _raid_music_phase == 0 and _music_raid_player.playing and _raid_db_cur <= MUSIC_SILENT_DB + 1.0:
			_music_raid_player.stop()


func _apply_mute_and_volume() -> void:
	if _ambience_tween != null and _ambience_tween.is_valid():
		_ambience_tween.kill()
		_ambience_tween = null

	if muted:
		stop_all_sfx()
		_stop_music_players()
		if _ambience_player != null:
			_ambience_player.volume_db = AMBIENCE_SILENT_DB
			if _ambience_player.playing:
				_ambience_player.stop()
		return

	for i in range(_sfx_players.size()):
		var p: AudioStreamPlayer = _sfx_players[i]
		if p != null and p.playing:
			p.volume_db = _sfx_player_base_db[i] + master_volume_db

	if _ambience_player != null:
		if _ambience_active:
			_ambience_player.volume_db = AMBIENCE_BASE_DB + master_volume_db
			if not _is_headless and _ambience_player.is_inside_tree() and not _ambience_player.playing:
				if _ambience_player.stream == null:
					# fix: NEVER block main thread synthesizing ambience on t=0 unmute!
					var amb_stream := _queue_async_stream(_get_city_ambience_key())
					if amb_stream == null:
						_pending_ambience_sync = true
					else:
						_ambience_player.stream = amb_stream
						_ambience_player.play()
				else:
					_ambience_player.play()
		else:
			_ambience_player.volume_db = AMBIENCE_SILENT_DB

	if not _is_headless and _music_state != "silent":
		_ensure_live_music_playing()
		_update_music_mix_volumes(1.0)


## Parametric Runtime Vocal Synthesizer for Infinite AI Species!
## Generates a crisp 2-syllable 16-bit stereo vocal signature directly from `audio_timbre`
## (`base_freq_hz`, `harmonic_ratios`, `attack_ms`, `decay_ms`, `resonance_q`, `chirp_semitones`,
## `transient_kind`), cached in a bounded 32-entry LRU separate from `_bank` so core prewarm
## remains strictly <= 1024 KB with 0 clips!
func synthesize_voice_from_timbre(audio_timbre: Dictionary, mood: String = "greet") -> AudioStreamWAV:
	_ensure_sine_lut()
	var m: String = mood.strip_edges().to_lower()
	if m.is_empty():
		m = "greet"

	var base_hz: float = clampf(float(audio_timbre.get("base_freq_hz", 420.0)), 110.0, 1200.0)
	var atk_ms: float = clampf(float(audio_timbre.get("attack_ms", 8.0)), 2.0, 80.0)
	var dec_ms: float = clampf(float(audio_timbre.get("decay_ms", 260.0)), 60.0, 900.0)
	var res_q: float = clampf(float(audio_timbre.get("resonance_q", 8.0)), 1.0, 24.0)
	var chirp_st: float = clampf(float(audio_timbre.get("chirp_semitones", 3.0)), -12.0, 12.0)
	var transient: String = String(audio_timbre.get("transient_kind", "ceramic_tap")).strip_edges().to_lower()

	var ratios: Array[float] = []
	var raw_ratios: Variant = audio_timbre.get("harmonic_ratios", [1.0, 2.32, 3.85])
	if typeof(raw_ratios) == TYPE_ARRAY:
		for rv in (raw_ratios as Array):
			ratios.append(clampf(float(rv), 1.0, 9.0))
			if ratios.size() >= 5:
				break
	if ratios.size() < 2:
		ratios = [1.0, 2.32, 3.85]

	var sig_parts := PackedStringArray([
		str(int(round(base_hz))),
		str(int(round(atk_ms))),
		str(int(round(dec_ms))),
		str(int(round(res_q * 10.0))),
		str(int(round(chirp_st * 10.0))),
		transient,
		m,
	])
	for r in ratios:
		sig_parts.append(str(int(round(r * 100.0))))
	var cache_key := "|".join(sig_parts)

	if _dynamic_timbre_bank.has(cache_key):
		_dynamic_timbre_lru.erase(cache_key)
		_dynamic_timbre_lru.append(cache_key)
		return _dynamic_timbre_bank[cache_key] as AudioStreamWAV

	var sr: int = SAMPLE_RATE_VOICE
	var dur_s: float = clampf((atk_ms + dec_ms) * 0.001 + 0.14, 0.22, 0.85)
	var n: int = maxi(2048, int(round(dur_s * float(sr))))
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)

	var atk_s: float = atk_ms * 0.001
	var dec_s: float = dec_ms * 0.001
	var mood_chirp_bias: float = 2.5 if (m == "pet" or m == "happy" or m == "victory" or m == "discover") else (-3.0 if m == "hurt" else 0.0)
	var effective_chirp: float = clampf(chirp_st + mood_chirp_bias, -12.0, 12.0)
	var syl2_start: float = minf(dur_s * 0.42, 0.14)
	var rng_state: int = _hash_species_string(cache_key) & 0x7FFFFFFF

	var phase_l: Array[float] = []
	var phase_r: Array[float] = []
	for _j in range(ratios.size()):
		phase_l.append(0.0)
		phase_r.append(0.0)
	var inv_sr: float = 1.0 / float(sr)

	for i in range(n):
		var t: float = float(i) * inv_sr
		# 2-syllable organic envelope (primary voice call + affectionate harmonic reply)
		var env1: float = (t / maxf(atk_s, 0.002)) if t < atk_s else exp(-(t - atk_s) / maxf(dec_s * 0.55, 0.03))
		var env2: float = 0.0
		if t >= syl2_start:
			var t2: float = t - syl2_start
			env2 = (t2 / maxf(atk_s * 0.8, 0.002)) if t2 < atk_s * 0.8 else exp(-(t2 - atk_s * 0.8) / maxf(dec_s * 0.65, 0.04))
		var amp_env: float = clampf(env1 + 0.72 * env2, 0.0, 1.35)

		# Smooth chirp pitch glide controlled by `chirp_semitones`
		var glide_t: float = clampf(t / maxf(dur_s * 0.72, 0.08), 0.0, 1.0)
		var semitone_now: float = effective_chirp * sin(glide_t * PI * 0.85)
		if t >= syl2_start:
			semitone_now += 2.0 if effective_chirp >= 0.0 else -1.5
		var inst_f0: float = clampf(base_hz * pow(2.0, semitone_now / 12.0), 85.0, 3800.0)

		var sl: float = 0.0
		var sr_v: float = 0.0
		for h in range(ratios.size()):
			var ratio: float = ratios[h]
			var fh: float = inst_f0 * ratio
			if fh > float(sr) * 0.44:
				continue
			var harmonic_decay: float = exp(-t * (1.2 + float(h) * (4.5 / clampf(res_q * 0.35, 0.5, 6.0))))
			var weight: float = (1.0 / pow(float(h + 1), 0.78)) * harmonic_decay
			var stereo_detune: float = 1.0 + (0.0028 * float(h + 1))
			phase_l[h] = fmod(phase_l[h] + fh * inv_sr, 1.0)
			phase_r[h] = fmod(phase_r[h] + fh * stereo_detune * inv_sr, 1.0)
			sl += _sin_lut[int(phase_l[h] * float(LUT_SIZE)) & LUT_MASK] * weight
			sr_v += _sin_lut[int(phase_r[h] * float(LUT_SIZE)) & LUT_MASK] * weight

		# Material-matched attack transient excitation (first 28ms of each syllable)
		var tr_val: float = 0.0
		var in_tr1: bool = t < 0.028
		var in_tr2: bool = (t >= syl2_start and t < syl2_start + 0.022)
		if in_tr1 or in_tr2:
			var tr_t: float = t if in_tr1 else (t - syl2_start)
			rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
			var white: float = (float(rng_state) * INV_LCG_HALF) - 1.0
			match transient:
				"metal_ring":
					tr_val = sin(TAU * base_hz * 5.1 * tr_t) * exp(-tr_t * 95.0) * 0.45
				"glass_ping":
					tr_val = sin(TAU * base_hz * 6.4 * tr_t) * exp(-tr_t * 110.0) * 0.40
				"wood_knock":
					tr_val = (sin(TAU * base_hz * 1.45 * tr_t) * 0.42 + white * 0.14) * exp(-tr_t * 140.0)
				"spring_twang":
					tr_val = sin(TAU * base_hz * (1.0 + 3.2 * exp(-tr_t * 70.0)) * tr_t) * exp(-tr_t * 65.0) * 0.48
				"felt_puff":
					tr_val = white * exp(-tr_t * 120.0) * 0.22
				"mechanical_click":
					tr_val = (white * 0.35 + sin(TAU * 2400.0 * tr_t) * 0.35) * exp(-tr_t * 210.0)
				_:  # ceramic_tap
					tr_val = (sin(TAU * base_hz * 3.15 * tr_t) * 0.38 + white * 0.12) * exp(-tr_t * 135.0)

		buf_l[i] = sl * amp_env * 0.55 + tr_val
		buf_r[i] = sr_v * amp_env * 0.55 + tr_val * 0.94

	var wav: AudioStreamWAV = _finalize_stereo_wav(buf_l, buf_r, sr, 0.84, 10500.0, 0.45, 0.10)
	_dynamic_timbre_bank[cache_key] = wav
	_dynamic_timbre_lru.append(cache_key)
	while _dynamic_timbre_lru.size() > MAX_DYNAMIC_TIMBRE_CACHE:
		var evict_k: String = _dynamic_timbre_lru.pop_front()
		_dynamic_timbre_bank.erase(evict_k)
	return wav


func play_species_voice_from_timbre(
	audio_timbre: Dictionary,
	mood: String = "greet",
	pitch_offset_st: float = 0.0
) -> AudioStreamWAV:
	_ensure_players()
	var stream := synthesize_voice_from_timbre(audio_timbre, mood)
	if stream == null:
		return null
	var final_pitch: float = clampf(pow(2.0, clampf(pitch_offset_st, -6.0, 6.0) / 12.0), 0.5, 2.0)
	var transient: String = String(audio_timbre.get("transient_kind", "ceramic_tap"))
	_last_played_key = "dynamic_timbre:%s" % transient
	_last_pitch_scale = final_pitch
	_play_count += 1
	_last_voice_profile = {
		"dynamic_timbre": true,
		"base_freq_hz": float(audio_timbre.get("base_freq_hz", 420.0)),
		"transient_kind": transient,
		"mood": mood,
		"pitch_scale": final_pitch,
		"cache_size": _dynamic_timbre_bank.size(),
	}
	if _is_headless or muted:
		return stream
	var slot: int = _acquire_pool_slot()
	if slot < 0:
		return stream
	var player: AudioStreamPlayer = _sfx_players[slot]
	if player == null or not player.is_inside_tree():
		return stream
	var base_db: float = -2.2
	_sfx_player_base_db[slot] = base_db
	_sfx_player_timestamps_ms[slot] = Time.get_ticks_msec()
	player.stop()
	player.stream = stream
	player.pitch_scale = final_pitch
	player.volume_db = base_db + master_volume_db
	player.play()
	return stream


func get_dynamic_timbre_cache_size() -> int:
	return _dynamic_timbre_bank.size()


func _play_key(key: String, pitch_scale: float, volume_offset_db: float, allow_rapid_detune: bool) -> void:
	_ensure_players()
	var stream := _get_or_build_stream(key)
	if stream == null:
		return

	var now_ms: int = Time.get_ticks_msec()
	var final_pitch: float = clampf(pitch_scale, 0.25, 4.0)
	if allow_rapid_detune:
		var prev_ms: int = int(_last_trigger_ms.get(key, -10000))
		if now_ms - prev_ms < 75:
			var step: int = (int(_rapid_retrigger_step.get(key, 0)) + 1) % 4
			_rapid_retrigger_step[key] = step
			# Deterministic micro-detune prevents comb-filtering on rapid combo/chain hits
			var detune_semitones: float = [0.0, 0.45, -0.35, 0.85][step]
			final_pitch = clampf(final_pitch * pow(2.0, detune_semitones / 12.0), 0.25, 4.0)
		else:
			_rapid_retrigger_step[key] = 0
		_last_trigger_ms[key] = now_ms

	_last_played_key = key
	_last_pitch_scale = final_pitch
	_play_count += 1

	if _is_headless or muted:
		return

	var slot: int = _acquire_pool_slot()
	if slot < 0:
		return
	var player: AudioStreamPlayer = _sfx_players[slot]
	if player == null or not player.is_inside_tree():
		return

	var base_db: float = float(SOUND_GAIN_DB.get(key, -2.0)) + volume_offset_db
	_sfx_player_base_db[slot] = base_db
	_sfx_player_timestamps_ms[slot] = now_ms

	player.stop()
	player.stream = stream
	player.pitch_scale = final_pitch
	player.volume_db = base_db + master_volume_db
	player.play()


func _acquire_pool_slot() -> int:
	if _sfx_players.is_empty():
		return -1
	for i in range(_sfx_players.size()):
		if not _sfx_players[i].playing:
			return i
	var oldest_idx: int = 0
	var oldest_ts: int = _sfx_player_timestamps_ms[0]
	for i in range(1, _sfx_players.size()):
		if _sfx_player_timestamps_ms[i] < oldest_ts:
			oldest_ts = _sfx_player_timestamps_ms[i]
			oldest_idx = i
	return oldest_idx


func _build_voice_contour(
	timbre: String,
	temperament: String,
	mood: String,
	base_st: float,
	species_inflect_st: float
) -> Array[Dictionary]:
	var notes: Array[Dictionary] = []
	var pet_key: String = timbre + "__pet"

	# 1. Mood-specific overrides (hurt / victory / discover / attack / ultimate)
	if mood == "hurt" or mood == "stagger":
		notes.append({"key": timbre, "delay_s": 0.0, "pitch": pow(2.0, clampf(base_st - 1.0, -12.0, 12.0) / 12.0), "db": -0.8, "detune": false})
		notes.append({"key": timbre, "delay_s": 0.075, "pitch": pow(2.0, clampf(base_st - 4.5, -12.0, 12.0) / 12.0), "db": -2.6, "detune": false})
		return notes

	if mood == "attack" or mood == "strike" or mood == "effort":
		notes.append({"key": timbre, "delay_s": 0.0, "pitch": pow(2.0, clampf(base_st + 2.0, -12.0, 12.0) / 12.0), "db": 1.2, "detune": false})
		notes.append({"key": timbre, "delay_s": 0.058, "pitch": pow(2.0, clampf(base_st - 1.5 + species_inflect_st * 0.5, -12.0, 12.0) / 12.0), "db": 0.4, "detune": false})
		return notes

	if mood == "ultimate":
		# Dramatic 3-note crescendo + low resonant power octave
		notes.append({"key": timbre, "delay_s": 0.0, "pitch": pow(2.0, clampf(base_st - 12.0, -12.0, 12.0) / 12.0), "db": -1.5, "detune": false})
		notes.append({"key": timbre, "delay_s": 0.012, "pitch": pow(2.0, clampf(base_st, -12.0, 12.0) / 12.0), "db": 1.2, "detune": false})
		notes.append({"key": timbre, "delay_s": 0.090, "pitch": pow(2.0, clampf(base_st + 4.0, -12.0, 12.0) / 12.0), "db": 1.8, "detune": false})
		notes.append({"key": pet_key, "delay_s": 0.175, "pitch": pow(2.0, clampf(base_st + 7.0, -12.0, 12.0) / 12.0), "db": 2.2, "detune": false})
		return notes

	if mood == "victory":
		var v_offsets: PackedFloat32Array = [0.0, 4.0, 7.0, 12.0]
		var v_delays: PackedFloat32Array = [0.0, 0.075, 0.150, 0.235]
		for i in range(4):
			var k_use: String = pet_key if i == 3 else timbre
			notes.append({
				"key": k_use,
				"delay_s": v_delays[i],
				"pitch": pow(2.0, clampf(base_st + v_offsets[i], -12.0, 12.0) / 12.0),
				"db": -0.6 + float(i) * 0.65,
				"detune": false,
			})
		return notes

	if mood == "discover":
		notes.append({"key": timbre, "delay_s": 0.0, "pitch": pow(2.0, clampf(base_st, -12.0, 12.0) / 12.0), "db": 0.2, "detune": false})
		notes.append({"key": timbre, "delay_s": 0.088, "pitch": pow(2.0, clampf(base_st + 4.0 + species_inflect_st * 0.4, -12.0, 12.0) / 12.0), "db": 0.9, "detune": false})
		notes.append({"key": pet_key, "delay_s": 0.180, "pitch": pow(2.0, clampf(base_st + 7.0, -12.0, 12.0) / 12.0), "db": 1.6, "detune": false})
		return notes

	var is_pet: bool = (mood == "pet" or mood == "happy" or mood == "joy" or mood == "affection" or mood == "excited")
	var is_spec: bool = (mood == "special")
	var lift: float = 2.0 if is_pet else (1.0 if is_spec else 0.0)

	# 2. Temperament-shaped 2- to 3-syllable Pokemon-style signature contours!
	match temperament:
		"bold", "fierce", "brave":
			# Authoritative descending fourth + warm sub-octave growl formant
			notes.append({"key": timbre, "delay_s": 0.0, "pitch": pow(2.0, clampf(base_st + 2.0 + lift, -12.0, 12.0) / 12.0), "db": 1.0, "detune": false})
			notes.append({"key": timbre, "delay_s": 0.008, "pitch": pow(2.0, clampf(base_st - 10.0, -12.0, 12.0) / 12.0), "db": -5.5, "detune": false})
			notes.append({"key": pet_key if is_pet else timbre, "delay_s": 0.095, "pitch": pow(2.0, clampf(base_st - 3.0 + lift + species_inflect_st * 0.5, -12.0, 12.0) / 12.0), "db": 0.6, "detune": false})
		"playful", "mischievous", "cheeky":
			# Bouncy staccato 3-note triplet skipping upward!
			notes.append({"key": timbre, "delay_s": 0.0, "pitch": pow(2.0, clampf(base_st + lift, -12.0, 12.0) / 12.0), "db": -0.2, "detune": false})
			notes.append({"key": timbre, "delay_s": 0.068, "pitch": pow(2.0, clampf(base_st + 4.0 + lift + species_inflect_st * 0.6, -12.0, 12.0) / 12.0), "db": 0.4, "detune": false})
			notes.append({"key": pet_key if is_pet else timbre, "delay_s": 0.138, "pitch": pow(2.0, clampf(base_st + 7.0 + lift, -12.0, 12.0) / 12.0), "db": 1.0, "detune": false})
		"serene", "calm", "gentle":
			# Sustained crystalline harmonic triad roll (root + major 3rd + fifth)
			notes.append({"key": timbre, "delay_s": 0.0, "pitch": pow(2.0, clampf(base_st + lift, -12.0, 12.0) / 12.0), "db": 0.0, "detune": false})
			notes.append({"key": timbre, "delay_s": 0.036, "pitch": pow(2.0, clampf(base_st + 4.0 + lift, -12.0, 12.0) / 12.0), "db": -1.8, "detune": false})
			notes.append({"key": pet_key if is_pet else timbre, "delay_s": 0.078, "pitch": pow(2.0, clampf(base_st + 7.0 + lift + species_inflect_st * 0.35, -12.0, 12.0) / 12.0), "db": -1.0, "detune": false})
		"vigilant", "alert":
			# Crisp poised two-tone watch call (root -> perfect 4th)
			notes.append({"key": timbre, "delay_s": 0.0, "pitch": pow(2.0, clampf(base_st + lift, -12.0, 12.0) / 12.0), "db": 0.5, "detune": false})
			notes.append({"key": pet_key if is_pet else timbre, "delay_s": 0.082, "pitch": pow(2.0, clampf(base_st + 5.0 + lift + species_inflect_st * 0.4, -12.0, 12.0) / 12.0), "db": 0.9, "detune": false})
		_:
			# "curious" (default): warm inquisitive upward fifth!
			notes.append({"key": timbre, "delay_s": 0.0, "pitch": pow(2.0, clampf(base_st + lift, -12.0, 12.0) / 12.0), "db": -0.2, "detune": false})
			notes.append({"key": pet_key if is_pet else timbre, "delay_s": 0.098, "pitch": pow(2.0, clampf(base_st + 7.0 + lift + species_inflect_st * 0.5, -12.0, 12.0) / 12.0), "db": 0.8, "detune": false})
			if is_pet or is_spec:
				notes.append({"key": timbre, "delay_s": 0.195, "pitch": pow(2.0, clampf(base_st + 12.0, -12.0, 12.0) / 12.0), "db": -1.8, "detune": false})

	return notes


func _hash_species_string(s: String) -> int:
	var h: int = 2166136261
	for i in range(s.length()):
		h = ((h ^ s.unicode_at(i)) * 16777619) & 0x7FFFFFFF
	return h


func _normalize_city_id(city_id: String) -> String:
	var c: String = city_id.strip_edges().to_lower()
	if c.contains("tokyo") or c.contains("shibuya") or c.contains("jp"):
		return "tokyo_shibuya"
	if c.contains("london") or c.contains("carnaby") or c == "uk" or c.ends_with("_uk"):
		return "london_soho"
	if c.contains("seoul") or c.contains("hongdae") or c.contains("korea") or c == "kr" or c.ends_with("_kr"):
		return "seoul_hongdae"
	return "nyc_manhattan_lower"


func _get_city_ambience_key() -> String:
	match _city_id:
		"tokyo_shibuya":
			return "tokyo_shibuya_ambience"
		"london_soho":
			return "london_soho_ambience"
		"seoul_hongdae":
			return "seoul_hongdae_ambience"
		_:
			return "nyc_park_ambience"


func _get_city_music_key() -> String:
	match _city_id:
		"tokyo_shibuya":
			return "music_tokyo_explore"
		"london_soho":
			return "music_london_explore"
		"seoul_hongdae":
			return "music_seoul_explore"
		_:
			return "music_nyc_explore"


func _normalize_timbre(timbre: String) -> String:
	var t: String = timbre.strip_edges().to_lower()
	match t:
		"ceramic_chime", "ceramic", "ceramic_mineral", "stoneware":
			return "ceramic_chime"
		"metallic_ping", "metal", "metal_alloy", "metal_iridescent", "spring":
			return "metallic_ping"
		"glass_harmonic", "glass_harmonica", "glass", "glass_crystalline", "glass_resonant", "crystal":
			return "glass_harmonic"
		"felt_thump", "felt", "organic_fibrous", "wool", "textile", "cushion", "elastomer_rubber", "rubber":
			return "felt_thump"
		"wood_marimba", "wood", "marimba", "rosewood", "composite_hybrid", "polymer_plastic":
			return "wood_marimba"
		_:
			return "ceramic_chime"


func _normalize_reaction_kind(kind: String) -> String:
	var k: String = kind.strip_edges().to_lower()
	match k:
		"hydrant_rupture", "hydrant":
			return "hydrant_rupture"
		"electric_arc", "electric_arc_chain", "electric_chain", "arc":
			return "electric_arc"
		"steam_quench", "steam":
			return "steam_quench"
		"brittle_shatter", "thermal_shock_shatter", "acoustic_shatter", "shatter":
			return "brittle_shatter"
		"bronze_bell", "resonant_strike", "acoustic_resonate", "bronze_resonance", "bell":
			return "bronze_bell"
		"optical_beam", "prism_beam", "optical_refract", "optical":
			return "optical_beam"
		"thermal_wave", "thermal_ignite", "kiln_blast", "thermal":
			return "thermal_wave"
		"hit_light", "light":
			return "hit_light"
		"hit_heavy", "heavy":
			return "hit_heavy"
		"hit_combo_1", "combo_1":
			return "hit_combo_1"
		"hit_combo_2", "combo_2":
			return "hit_combo_2"
		"hit_combo_3", "combo_3":
			return "hit_combo_3"
		"hit_crit", "crit", "critical":
			return "hit_crit"
		"stagger_break", "stagger", "coherence_break":
			return "stagger_break"
		"dash_whoosh", "dash":
			return "dash_whoosh"
		"perfect_dodge", "dodge", "witch_time":
			return "perfect_dodge"
		"counter_ready", "parry_glint":
			return "counter_ready"
		"counter_strike", "counter":
			return "counter_strike"
		"duel_victory_fanfare", "duel_victory", "victory_fanfare", "victory":
			return "duel_victory_fanfare"
		"boss_alarm_horn", "boss_alarm", "raid_alarm", "raid_horn":
			return "boss_alarm_horn"
		"boss_raid_victory", "raid_victory", "boss_victory":
			return "boss_raid_victory"
		"boss_part_break", "part_break", "armor_break", "weakpoint_break":
			return "boss_part_break"
		"squad_deploy", "squad_recall", "squad_command", "synchro_shift", "step_stone", "step_wet_cobble", "step_grass":
			return k
		"tag_in_assist", "tag_in", "quick_assist", "species_swap":
			return "tag_in_assist"
		"camera_shutter_snap", "shutter", "camera_shutter", "scan_capture":
			return "camera_shutter_snap"
		"camera_shutter_click", "leica_shutter", "photo_shutter":
			return "camera_shutter_click"
		"mat_hit_ceramic", "mat_hit_metal", "mat_hit_crystal", "mat_hit_wood", "mat_hit_textile":
			return k
		"ability_windup", "windup", "charge":
			return "ability_windup"
		"rubber_bounce", "bounce":
			return "rubber_bounce"
		"lamp_ping":
			return "lamp_ping"
		_:
			return "hit_light"


func _normalize_ui_kind(kind: String) -> String:
	var k: String = kind.strip_edges().to_lower()
	match k:
		"ui_tap", "tap", "click":
			return "ui_tap"
		"ui_tab", "tab", "switch":
			return "ui_tab"
		"emergence_distill", "emergence", "distill":
			return "emergence_distill"
		"first_discovery", "discovery", "reveal":
			return "first_discovery"
		"map_pulse", "radar_pulse", "nyc_intro", "map":
			return "map_pulse"
		"duel_victory_fanfare", "duel_victory", "victory_fanfare":
			return "duel_victory_fanfare"
		"tag_in_assist", "tag_in", "quick_assist":
			return "tag_in_assist"
		"evolution_attune", "evolution", "attune", "metamorphosis":
			return "evolution_attune"
		"boss_alarm_horn", "boss_alarm", "raid_alarm":
			return "boss_alarm_horn"
		"boss_raid_victory", "raid_victory":
			return "boss_raid_victory"
		"camera_shutter_snap", "shutter", "scan_capture":
			return "camera_shutter_snap"
		"camera_shutter_click", "leica_shutter", "photo_shutter":
			return "camera_shutter_click"
		"npc_dialogue_open", "dialogue_open":
			return "npc_dialogue_open"
		"npc_dialogue_select", "dialogue_select":
			return "npc_dialogue_select"
		"quest_complete_chime", "quest_complete":
			return "quest_complete_chime"
		"squad_deploy", "squad_recall", "squad_command", "synchro_shift":
			return k
		_:
			return k if REVEAL_SFX_KEYS.has(k) else "ui_tap"


# =============================================================================
# Lazy / Prewarmed Acoustic Synthesis Dispatcher
# =============================================================================

func _ensure_sine_lut() -> void:
	if not _sin_lut.is_empty():
		return
	_sin_lut.resize(LUT_SIZE)
	var step: float = TAU / float(LUT_SIZE)
	for i in range(LUT_SIZE):
		_sin_lut[i] = sin(float(i) * step)


func _is_music_stem_key(key: String) -> bool:
	return (
		key == "nyc_park_ambience"
		or key == "tokyo_shibuya_ambience"
		or key == "london_soho_ambience"
		or key == "seoul_hongdae_ambience"
		or key == "music_nyc_explore"
		or key == "music_tokyo_explore"
		or key == "music_london_explore"
		or key == "music_seoul_explore"
		or key == "music_combat_layer"
		or key == "music_raid_rally"
		or key == "music_raid_phase1"
		or key == "music_raid_overdrive"
	)


func _get_or_build_stream(key: String) -> AudioStreamWAV:
	if _bank.has(key):
		return _bank[key] as AudioStreamWAV
	if _music_bank.has(key):
		return _music_bank[key] as AudioStreamWAV
	_ensure_sine_lut()
	var t0: int = Time.get_ticks_usec()
	var wav: AudioStreamWAV = _synthesize_by_key(key)
	var elapsed: int = Time.get_ticks_usec() - t0
	if wav != null:
		if _is_music_stem_key(key):
			_music_synth_usec += elapsed
			_music_bank[key] = wav
			_music_bank_bytes += wav.data.size()
		else:
			_synth_total_usec += elapsed
			_bank[key] = wav
			_bank_bytes += wav.data.size()
	return wav


func _synthesize_by_key(key: String) -> AudioStreamWAV:
	match key:
		# Creature Voices
		"ceramic_chime":
			return _synth_ceramic_chime(false)
		"ceramic_chime__pet":
			return _synth_ceramic_chime(true)
		"metallic_ping":
			return _synth_metallic_ping(false)
		"metallic_ping__pet":
			return _synth_metallic_ping(true)
		"glass_harmonic":
			return _synth_glass_harmonic(false)
		"glass_harmonic__pet":
			return _synth_glass_harmonic(true)
		"felt_thump":
			return _synth_felt_thump(false)
		"felt_thump__pet":
			return _synth_felt_thump(true)
		"wood_marimba":
			return _synth_wood_marimba(false)
		"wood_marimba__pet":
			return _synth_wood_marimba(true)
		# AAA Battle & Combo Foley
		"hit_light":
			return _synth_hit_light()
		"hit_heavy":
			return _synth_hit_heavy()
		"hit_combo_1":
			return _synth_hit_combo(1)
		"hit_combo_2":
			return _synth_hit_combo(2)
		"hit_combo_3":
			return _synth_hit_combo(3)
		"hit_crit":
			return _synth_hit_crit()
		"stagger_break":
			return _synth_stagger_break()
		"dash_whoosh":
			return _synth_dash_whoosh()
		"perfect_dodge":
			return _synth_perfect_dodge()
		"counter_ready":
			return _synth_counter_ready()
		"counter_strike":
			return _synth_counter_strike()
		"duel_victory_fanfare":
			return _synth_duel_victory_fanfare()
		"tag_in_assist":
			return _synth_tag_in_assist()
		"evolution_attune":
			return _synth_evolution_attune()
		"boss_alarm_horn":
			return _synth_boss_alarm_horn()
		"boss_raid_victory":
			return _synth_boss_raid_victory()
		"ability_windup":
			return _synth_ability_windup()
		# Elemental Spectacle, Material Impact Resonance & Object Acoustic Signatures
		"hydrant_rupture":
			return _synth_hydrant_rupture()
		"electric_arc":
			return _synth_electric_arc()
		"steam_quench":
			return _synth_steam_quench()
		"brittle_shatter":
			return _synth_brittle_shatter()
		"bronze_bell":
			return _synth_bronze_bell()
		"optical_beam":
			return _synth_optical_beam()
		"thermal_wave":
			return _synth_thermal_wave()
		"camera_shutter_snap":
			return _synth_camera_shutter_snap()
		"camera_shutter_click":
			return _synth_camera_shutter_click()
		"mat_hit_ceramic":
			return _synth_material_hit("ceramic")
		"mat_hit_metal":
			return _synth_material_hit("metal")
		"mat_hit_crystal":
			return _synth_material_hit("crystal")
		"mat_hit_wood":
			return _synth_material_hit("wood")
		"mat_hit_textile":
			return _synth_material_hit("textile")
		"rubber_bounce":
			return _synth_rubber_bounce()
		"lamp_ping":
			return _synth_lamp_ping()
		# UI, Emergence & Tactical Map Cues
		"ui_tap":
			return _synth_ui_tap()
		"ui_tab":
			return _synth_ui_tab()
		"emergence_distill":
			return _synth_emergence_distill()
		"first_discovery":
			return _synth_first_discovery()
		"map_pulse":
			return _synth_map_pulse()
		# Adaptive Stereo Music & City Ambience Loops
		"nyc_park_ambience":
			return _synth_city_ambience(false)
		"tokyo_shibuya_ambience":
			return _synth_city_ambience(true)
		"london_soho_ambience":
			return _synth_london_soho_ambience()
		"seoul_hongdae_ambience":
			return _synth_seoul_hongdae_ambience()
		"music_nyc_explore":
			return _synth_music_nyc_explore()
		"music_tokyo_explore":
			return _synth_music_tokyo_explore()
		"music_london_explore":
			return _synth_music_london_explore()
		"music_seoul_explore":
			return _synth_music_seoul_explore()
		"music_combat_layer":
			return _synth_music_combat_layer()
		# Audio 2.0: 3-Layer Adaptive Boss Raid Soundtrack (32 kHz Stereo, 8.000 s Phase-Locked)
		"music_raid_rally":
			return _synth_music_raid_rally()
		"music_raid_phase1":
			return _synth_music_raid_phase1()
		"music_raid_overdrive":
			return _synth_music_raid_overdrive()
		# Audio 2.0: Surface-Matched Trainer Footsteps
		"step_stone":
			return _synth_step_stone()
		"step_wet_cobble":
			return _synth_step_wet_cobble()
		"step_grass":
			return _synth_step_grass()
		# Audio 2.0: Squad Toss, Recall, Command & Synchro Shift
		"squad_deploy":
			return _synth_squad_deploy()
		"squad_recall":
			return _synth_squad_recall()
		"squad_command":
			return _synth_squad_command()
		"synchro_shift":
			return _synth_synchro_shift()
		# Audio 2.0: NPC Dialogue Chimes & Quest Complete
		"npc_dialogue_open":
			return _synth_npc_dialogue_open()
		"npc_dialogue_select":
			return _synth_npc_dialogue_select()
		"quest_complete_chime":
			return _synth_quest_complete_chime()
		# Scan flow: the creature reveal
		"reveal_charge":
			return _synth_reveal_charge()
		"reveal_rarity_common":
			return _synth_reveal_rarity(0)
		"reveal_rarity_uncommon":
			return _synth_reveal_rarity(1)
		"reveal_rarity_rare":
			return _synth_reveal_rarity(2)
		"reveal_rarity_epic":
			return _synth_reveal_rarity(3)
		"reveal_rarity_mythic":
			return _synth_reveal_rarity(4)
		"reveal_materialize":
			return _synth_reveal_materialize()
		"reveal_impact":
			return _synth_reveal_impact()
		"reveal_name_stamp":
			return _synth_reveal_name_stamp()
		"reveal_new_species":
			return _synth_reveal_new_species()
		"reveal_deal":
			return _synth_reveal_deal()
		"reveal_ready":
			return _synth_reveal_ready()
		# Audio 2.0: Kaiju Weakpoint Armor Shatter
		"boss_part_break":
			return _synth_boss_part_break()
		# Human Trainer 3-Hit Martial-Arts "HUSS!" Punch Combo
		"trainer_huss_1":
			return _synth_trainer_huss(1)
		"trainer_huss_2":
			return _synth_trainer_huss(2)
		"trainer_huss_3":
			return _synth_trainer_huss(3)
		# Audio 2.0: 14 Distinct Material-Timbre Species Cries
		"cry_kilnmug":
			return _synth_cry_kilnmug()
		"cry_voltcoil":
			return _synth_cry_voltcoil()
		"cry_plushdamper":
			return _synth_cry_plushdamper()
		"cry_lumenfacet":
			return _synth_cry_lumenfacet()
		"cry_steel_kilnmug":
			return _synth_cry_steel_kilnmug()
		"cry_shutterhop":
			return _synth_cry_shutterhop()
		"cry_lacelope":
			return _synth_cry_lacelope()
		"cry_verdelume":
			return _synth_cry_verdelume()
		"cry_tockwind":
			return _synth_cry_tockwind()
		"cry_strumhollow":
			return _synth_cry_strumhollow()
		"cry_sonacush":
			return _synth_cry_sonacush()
		"cry_percolark":
			return _synth_cry_percolark()
		"cry_brothknell":
			return _synth_cry_brothknell()
		"cry_platenclack":
			return _synth_cry_platenclack()
		_:
			return _synth_ui_tap()


# =============================================================================
# Core Physical-Acoustic Stereo DSP Primitives (Rate-Aware & LUT-Accelerated!)
# =============================================================================

func _alloc_buf(duration_s: float, sr: int = SAMPLE_RATE) -> PackedFloat32Array:
	var n: int = maxi(64, int(round(duration_s * float(sr))))
	var buf := PackedFloat32Array()
	buf.resize(n)
	return buf


## Fused 2-mode 2nd-order damped physical resonator pass (rate-aware).
func _add_modal2(
	buf: PackedFloat32Array,
	sr: int,
	start_s: float,
	atk_s: float,
	f1: float, a1_amp: float, t1: float,
	f2: float, a2_amp: float, t2: float
) -> void:
	var n: int = buf.size()
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var i0: int = clampi(int(round(start_s * sr_f)), 0, n - 2)
	var max_tau: float = 0.0
	if a1_amp != 0.0:
		max_tau = maxf(max_tau, t1)
	if a2_amp != 0.0:
		max_tau = maxf(max_tau, t2)
	if max_tau <= 0.0:
		return

	var i_end: int = mini(n, i0 + int(ceil(max_tau * 6.2 * sr_f)))
	if i_end <= i0 + 1:
		return

	var nyq: float = sr_f * 0.455
	var c1a: float = 0.0
	var c2a: float = 0.0
	var y1a: float = 0.0
	var y2a: float = 0.0
	if a1_amp != 0.0 and f1 > 10.0 and f1 < nyq:
		var r: float = exp(-inv_sr / maxf(0.0008, t1))
		var w: float = TAU * f1 * inv_sr
		c1a = 2.0 * r * cos(w)
		c2a = r * r
		y1a = a1_amp * r * sin(w)

	var c1b: float = 0.0
	var c2b: float = 0.0
	var y1b: float = 0.0
	var y2b: float = 0.0
	if a2_amp != 0.0 and f2 > 10.0 and f2 < nyq:
		var r: float = exp(-inv_sr / maxf(0.0008, t2))
		var w: float = TAU * f2 * inv_sr
		c1b = 2.0 * r * cos(w)
		c2b = r * r
		y1b = a2_amp * r * sin(w)

	var atk_r: float = exp(-inv_sr / maxf(0.00015, atk_s))
	var atk_env: float = 1.0

	for i in range(i0 + 1, i_end):
		atk_env *= atk_r
		buf[i] += (y1a + y1b) * (1.0 - atk_env)
		var na: float = c1a * y1a - c2a * y2a
		y2a = y1a
		y1a = na
		var nb: float = c1b * y1b - c2b * y2b
		y2b = y1b
		y1b = nb


## Fused 4-mode 2nd-order damped physical resonator pass (mono target buffer).
func _add_modal4(
	buf: PackedFloat32Array,
	sr: int,
	start_s: float,
	atk_s: float,
	f1: float, a1_amp: float, t1: float,
	f2: float, a2_amp: float, t2: float,
	f3: float, a3_amp: float, t3: float,
	f4: float, a4_amp: float, t4: float
) -> void:
	var n: int = buf.size()
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var i0: int = clampi(int(round(start_s * sr_f)), 0, n - 2)
	var max_tau: float = 0.0
	if a1_amp != 0.0:
		max_tau = maxf(max_tau, t1)
	if a2_amp != 0.0:
		max_tau = maxf(max_tau, t2)
	if a3_amp != 0.0:
		max_tau = maxf(max_tau, t3)
	if a4_amp != 0.0:
		max_tau = maxf(max_tau, t4)
	if max_tau <= 0.0:
		return

	var i_end: int = mini(n, i0 + int(ceil(max_tau * 6.4 * sr_f)))
	if i_end <= i0 + 1:
		return

	var nyq: float = sr_f * 0.455
	var c1a: float = 0.0
	var c2a: float = 0.0
	var y1a: float = 0.0
	var y2a: float = 0.0
	if a1_amp != 0.0 and f1 > 10.0 and f1 < nyq:
		var r: float = exp(-inv_sr / maxf(0.0008, t1))
		var w: float = TAU * f1 * inv_sr
		c1a = 2.0 * r * cos(w)
		c2a = r * r
		y1a = a1_amp * r * sin(w)

	var c1b: float = 0.0
	var c2b: float = 0.0
	var y1b: float = 0.0
	var y2b: float = 0.0
	if a2_amp != 0.0 and f2 > 10.0 and f2 < nyq:
		var r: float = exp(-inv_sr / maxf(0.0008, t2))
		var w: float = TAU * f2 * inv_sr
		c1b = 2.0 * r * cos(w)
		c2b = r * r
		y1b = a2_amp * r * sin(w)

	var c1c: float = 0.0
	var c2c: float = 0.0
	var y1c: float = 0.0
	var y2c: float = 0.0
	if a3_amp != 0.0 and f3 > 10.0 and f3 < nyq:
		var r: float = exp(-inv_sr / maxf(0.0008, t3))
		var w: float = TAU * f3 * inv_sr
		c1c = 2.0 * r * cos(w)
		c2c = r * r
		y1c = a3_amp * r * sin(w)

	var c1d: float = 0.0
	var c2d: float = 0.0
	var y1d: float = 0.0
	var y2d: float = 0.0
	if a4_amp != 0.0 and f4 > 10.0 and f4 < nyq:
		var r: float = exp(-inv_sr / maxf(0.0008, t4))
		var w: float = TAU * f4 * inv_sr
		c1d = 2.0 * r * cos(w)
		c2d = r * r
		y1d = a4_amp * r * sin(w)

	var atk_r: float = exp(-inv_sr / maxf(0.00015, atk_s))
	var atk_env: float = 1.0

	for i in range(i0 + 1, i_end):
		atk_env *= atk_r
		buf[i] += (y1a + y1b + y1c + y1d) * (1.0 - atk_env)
		var na: float = c1a * y1a - c2a * y2a
		y2a = y1a
		y1a = na
		var nb: float = c1b * y1b - c2b * y2b
		y2b = y1b
		y1b = nb
		var nc: float = c1c * y1c - c2c * y2c
		y2c = y1c
		y1c = nc
		var nd: float = c1d * y1d - c2d * y2d
		y2d = y1d
		y1d = nd


## True stereo 4-mode resonator with panned alternating partials (L/R stereo bloom!).
func _add_modal4_stereo(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	atk_s: float,
	pan_spread: float,
	f1: float, a1_amp: float, t1: float,
	f2: float, a2_amp: float, t2: float,
	f3: float, a3_amp: float, t3: float,
	f4: float, a4_amp: float, t4: float
) -> void:
	var sp: float = clampf(pan_spread, -0.85, 0.85)
	var g1_l: float = 1.0 - sp * 0.25
	var g1_r: float = 1.0 + sp * 0.25
	var g2_l: float = 1.0 + sp * 0.55
	var g2_r: float = 1.0 - sp * 0.55
	var g3_l: float = 1.0 - sp * 0.72
	var g3_r: float = 1.0 + sp * 0.72
	var g4_l: float = 1.0 + sp * 0.80
	var g4_r: float = 1.0 - sp * 0.80

	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var i0: int = clampi(int(round(start_s * sr_f)), 0, n - 2)
	var max_tau: float = 0.0
	if a1_amp != 0.0:
		max_tau = maxf(max_tau, t1)
	if a2_amp != 0.0:
		max_tau = maxf(max_tau, t2)
	if a3_amp != 0.0:
		max_tau = maxf(max_tau, t3)
	if a4_amp != 0.0:
		max_tau = maxf(max_tau, t4)
	if max_tau <= 0.0:
		return

	var i_end: int = mini(n, i0 + int(ceil(max_tau * 6.4 * sr_f)))
	if i_end <= i0 + 1:
		return

	var nyq: float = sr_f * 0.455
	var c1a: float = 0.0
	var c2a: float = 0.0
	var y1a: float = 0.0
	var y2a: float = 0.0
	if a1_amp != 0.0 and f1 > 10.0 and f1 < nyq:
		var r: float = exp(-inv_sr / maxf(0.0008, t1))
		var w: float = TAU * f1 * inv_sr
		c1a = 2.0 * r * cos(w)
		c2a = r * r
		y1a = a1_amp * r * sin(w)

	var c1b: float = 0.0
	var c2b: float = 0.0
	var y1b: float = 0.0
	var y2b: float = 0.0
	if a2_amp != 0.0 and f2 > 10.0 and f2 < nyq:
		var r: float = exp(-inv_sr / maxf(0.0008, t2))
		var w: float = TAU * f2 * inv_sr
		c1b = 2.0 * r * cos(w)
		c2b = r * r
		y1b = a2_amp * r * sin(w)

	var c1c: float = 0.0
	var c2c: float = 0.0
	var y1c: float = 0.0
	var y2c: float = 0.0
	if a3_amp != 0.0 and f3 > 10.0 and f3 < nyq:
		var r: float = exp(-inv_sr / maxf(0.0008, t3))
		var w: float = TAU * f3 * inv_sr
		c1c = 2.0 * r * cos(w)
		c2c = r * r
		y1c = a3_amp * r * sin(w)

	var c1d: float = 0.0
	var c2d: float = 0.0
	var y1d: float = 0.0
	var y2d: float = 0.0
	if a4_amp != 0.0 and f4 > 10.0 and f4 < nyq:
		var r: float = exp(-inv_sr / maxf(0.0008, t4))
		var w: float = TAU * f4 * inv_sr
		c1d = 2.0 * r * cos(w)
		c2d = r * r
		y1d = a4_amp * r * sin(w)

	var atk_r: float = exp(-inv_sr / maxf(0.00015, atk_s))
	var atk_env: float = 1.0

	for i in range(i0 + 1, i_end):
		atk_env *= atk_r
		var env: float = 1.0 - atk_env
		buf_l[i] += (y1a * g1_l + y1b * g2_l + y1c * g3_l + y1d * g4_l) * env
		buf_r[i] += (y1a * g1_r + y1b * g2_r + y1c * g3_r + y1d * g4_r) * env
		var na: float = c1a * y1a - c2a * y2a
		y2a = y1a
		y1a = na
		var nb: float = c1b * y1b - c2b * y2b
		y2b = y1b
		y1b = nb
		var nc: float = c1c * y1c - c2c * y2c
		y2c = y1c
		y1c = nc
		var nd: float = c1d * y1d - c2d * y2d
		y2d = y1d
		y1d = nd


## Fused 2-voice pitch-gliding damped sine modes using 4096-entry LUT (zero trig in loop).
func _add_glide2(
	buf: PackedFloat32Array,
	sr: int,
	start_s: float,
	dur_s: float,
	atk_s: float,
	f1_start: float, f1_end: float, g1_tau: float, a1: float, d1_tau: float,
	f2_start: float, f2_end: float, g2_tau: float, a2: float, d2_tau: float
) -> void:
	var n: int = buf.size()
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var i0: int = clampi(int(round(start_s * sr_f)), 0, n - 1)
	var i_end: int = mini(n, i0 + int(round(dur_s * sr_f)))
	if i_end <= i0 + 1:
		return

	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var gr1: float = exp(-inv_sr / maxf(0.001, g1_tau))
	var dr1: float = exp(-inv_sr / maxf(0.001, d1_tau))
	var gr2: float = exp(-inv_sr / maxf(0.001, g2_tau))
	var dr2: float = exp(-inv_sr / maxf(0.001, d2_tau))
	var atk_r: float = exp(-inv_sr / maxf(0.0002, atk_s))

	var fd1: float = f1_start - f1_end
	var fd2: float = f2_start - f2_end
	var p1: float = 0.0
	var p2: float = 0.0
	var e1: float = a1
	var e2: float = a2
	var atk_env: float = 1.0

	for i in range(i0, i_end):
		atk_env *= atk_r
		var v: float = lut[int(p1) & LUT_MASK] * e1 + lut[int(p2) & LUT_MASK] * e2
		buf[i] += v * (1.0 - atk_env)
		p1 += (f1_end + fd1) * f2l
		p2 += (f2_end + fd2) * f2l
		fd1 *= gr1
		fd2 *= gr2
		e1 *= dr1
		e2 *= dr2


## Center-anchored sub-bass glide injected identically into L+R (tight mono low-end punch!).
func _add_sub_punch_stereo(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	dur_s: float,
	atk_s: float,
	f1_start: float, f1_end: float, g1_tau: float, a1: float, d1_tau: float,
	f2_start: float, f2_end: float, g2_tau: float, a2: float, d2_tau: float
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var i0: int = clampi(int(round(start_s * sr_f)), 0, n - 1)
	var i_end: int = mini(n, i0 + int(round(dur_s * sr_f)))
	if i_end <= i0 + 1:
		return

	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var gr1: float = exp(-inv_sr / maxf(0.001, g1_tau))
	var dr1: float = exp(-inv_sr / maxf(0.001, d1_tau))
	var gr2: float = exp(-inv_sr / maxf(0.001, g2_tau))
	var dr2: float = exp(-inv_sr / maxf(0.001, d2_tau))
	var atk_r: float = exp(-inv_sr / maxf(0.00018, atk_s))

	var fd1: float = f1_start - f1_end
	var fd2: float = f2_start - f2_end
	var p1: float = 0.0
	var p2: float = 0.0
	var e1: float = a1
	var e2: float = a2
	var atk_env: float = 1.0

	for i in range(i0, i_end):
		atk_env *= atk_r
		var v: float = (lut[int(p1) & LUT_MASK] * e1 + lut[int(p2) & LUT_MASK] * e2) * (1.0 - atk_env)
		buf_l[i] += v
		buf_r[i] += v
		p1 += (f1_end + fd1) * f2l
		p2 += (f2_end + fd2) * f2l
		fd1 *= gr1
		fd2 *= gr2
		e1 *= dr1
		e2 *= dr2


## Damped bandpass/lowpass/highpass pink-noise burst via Cytomic Trapezoidal SVF (rate-aware).
## mode: 0 = lowpass, 1 = bandpass (constant-peak), 2 = highpass.
func _add_svf_noise_burst(
	buf: PackedFloat32Array,
	sr: int,
	start_s: float,
	dur_s: float,
	fc_start_hz: float,
	fc_mid_hz: float,
	fc_end_hz: float,
	q_val: float,
	mode: int,
	amp: float,
	atk_s: float,
	dec_s: float,
	seed_val: int,
	use_pink: bool = true
) -> void:
	var n: int = buf.size()
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var i0: int = clampi(int(round(start_s * sr_f)), 0, n - 1)
	var count: int = mini(n - i0, int(round(dur_s * sr_f)))
	if count <= 2:
		return

	var rng: int = (seed_val & 0x7FFFFFFF) | 1
	var k: float = maxf(0.14, 1.0 / clampf(q_val, 0.5, 8.0))
	var b0: float = 0.0
	var b1: float = 0.0
	var b2: float = 0.0
	var ic1: float = 0.0
	var ic2: float = 0.0

	var g: float = 0.2
	var a1: float = 0.5
	var a2: float = 0.1
	var a3: float = 0.02

	var atk_n: int = maxi(1, int(round(atk_s * sr_f)))
	var inv_atk: float = 1.0 / float(atk_n)
	var dec_r: float = exp(-inv_sr / maxf(0.002, dec_s))
	var inv_count: float = 1.0 / float(count)
	var env_dec: float = 1.0
	var nyq_clamp: float = sr_f * 0.43

	for j in range(count):
		if (j & 31) == 0:
			var u: float = float(j) * inv_count
			var fc: float = lerpf(fc_start_hz, fc_mid_hz, u / 0.35) if u < 0.35 else lerpf(fc_mid_hz, fc_end_hz, (u - 0.35) / 0.65)
			fc = clampf(fc, 30.0, nyq_clamp)
			g = tan(PI * fc * inv_sr)
			a1 = 1.0 / (1.0 + g * (g + k))
			a2 = g * a1
			a3 = g * a2

		rng = (rng * 1664525 + 1013904223) & 0x7FFFFFFF
		var white: float = float(rng) * INV_LCG_HALF - 1.0
		var v0: float = white
		if use_pink:
			b0 = 0.99765 * b0 + white * 0.0990460
			b1 = 0.96300 * b1 + white * 0.2965164
			b2 = 0.57000 * b2 + white * 1.0526913
			v0 = (b0 + b1 + b2 + white * 0.1848) * 0.24

		var v3: float = v0 - ic2
		var v1: float = a1 * ic1 + a2 * v3
		var v2: float = ic2 + a2 * ic1 + a3 * v3
		ic1 = 2.0 * v1 - ic1
		ic2 = 2.0 * v2 - ic2

		var filt_out: float
		if mode == 0:
			filt_out = v2
		elif mode == 1:
			filt_out = v1 * k
		else:
			filt_out = v0 - k * v1 - v2

		var gain_env: float = env_dec
		if j < atk_n:
			gain_env *= float(j) * inv_atk
		else:
			env_dec *= dec_r
		var rem: int = count - 1 - j
		if rem < 96:
			gain_env *= float(rem) * (1.0 / 96.0)

		buf[i0 + j] += filt_out * amp * gain_env


## Wide stereo SVF noise burst (decorrelated L/R seeds with optional directional pan -1..+1).
func _add_svf_noise_stereo(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	dur_s: float,
	fc_start_hz: float,
	fc_mid_hz: float,
	fc_end_hz: float,
	q_val: float,
	mode: int,
	amp: float,
	atk_s: float,
	dec_s: float,
	seed_val: int,
	pan: float = 0.0,
	use_pink: bool = true
) -> void:
	var p: float = clampf(pan, -0.9, 0.9)
	var g_l: float = amp * sqrt(0.5 * (1.0 - p)) * 1.414
	var g_r: float = amp * sqrt(0.5 * (1.0 + p)) * 1.414
	_add_svf_noise_burst(buf_l, sr, start_s, dur_s, fc_start_hz, fc_mid_hz, fc_end_hz, q_val, mode, g_l, atk_s, dec_s, seed_val, use_pink)
	_add_svf_noise_burst(buf_r, sr, start_s, dur_s, fc_start_hz * 1.03, fc_mid_hz * 0.97, fc_end_hz * 1.02, q_val, mode, g_r, atk_s, dec_s, seed_val * 3 + 7919, use_pink)


## Studio Stereo Mastering Stage:
## 1. Optional micro-Haas stereo decorrelation + cross-fed 2-tap early urban reflections.
## 2. NaN/Inf sanitize + DC removal + optional 1-pole anti-harshness LPF + click-free edge fades.
## 3. Linked-stereo peak normalization + soft-knee limiter (strictly <= 0.96, ZERO clipping!).
## 4. Interleaved 16-bit Stereo PCM encoding into AudioStreamWAV.
func _finalize_stereo_wav(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	target_peak: float = 0.86,
	lpf_hz: float = 12000.0,
	haas_ms: float = 0.55,
	er_mix: float = 0.12,
	loop_mode: int = AudioStreamWAV.LOOP_DISABLED,
	loop_end_samples: int = 0
) -> AudioStreamWAV:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var is_loop: bool = loop_mode != AudioStreamWAV.LOOP_DISABLED

	# Optional micro-Haas + cross-fed 2-tap early urban plaza reflections (non-loop one-shots)
	if not is_loop and (haas_ms > 0.05 or er_mix > 0.005) and n > 256:
		var haas_d: int = clampi(int(round(haas_ms * 0.001 * sr_f)), 0, mini(64, n / 8))
		var er1_l: int = clampi(int(round(0.0113 * sr_f)), 1, n / 2)
		var er2_l: int = clampi(int(round(0.0237 * sr_f)), 1, n / 2)
		var er1_r: int = clampi(int(round(0.0141 * sr_f)), 1, n / 2)
		var er2_r: int = clampi(int(round(0.0279 * sr_f)), 1, n / 2)
		var er1_g: float = er_mix * 0.68
		var er2_g: float = er_mix * 0.36
		var src_l: PackedFloat32Array = buf_l.duplicate()
		var src_r: PackedFloat32Array = buf_r.duplicate()
		for i in range(n):
			var vl: float = src_l[i]
			var vr: float = src_r[i - haas_d] if (haas_d > 0 and i >= haas_d) else src_r[i]
			if er_mix > 0.005:
				if i >= er1_l:
					vl += src_r[i - er1_l] * er1_g
				if i >= er2_l:
					vl += src_l[i - er2_l] * er2_g
				if i >= er1_r:
					vr += src_l[i - er1_r] * er1_g
				if i >= er2_r:
					vr += src_r[i - er2_r] * er2_g
			buf_l[i] = vl
			buf_r[i] = vr

	var peak: float = 0.0
	var mean_l: float = 0.0
	var mean_r: float = 0.0

	if is_loop:
		var sum_l: float = 0.0
		var sum_r: float = 0.0
		for i in range(n):
			var sl: float = buf_l[i]
			var sr_v: float = buf_r[i]
			if not (sl >= -1e9 and sl <= 1e9):
				sl = 0.0
				buf_l[i] = 0.0
			if not (sr_v >= -1e9 and sr_v <= 1e9):
				sr_v = 0.0
				buf_r[i] = 0.0
			sum_l += sl
			sum_r += sr_v
		mean_l = sum_l / float(maxi(1, n))
		mean_r = sum_r / float(maxi(1, n))
		for i in range(n):
			var al: float = absf(buf_l[i] - mean_l)
			var ar: float = absf(buf_r[i] - mean_r)
			if al > peak:
				peak = al
			if ar > peak:
				peak = ar
	else:
		var use_lpf: bool = lpf_hz > 0.0 and lpf_hz < sr_f * 0.47
		var alpha: float = clampf(1.0 - exp(-TAU * lpf_hz * inv_sr), 0.02, 0.99) if use_lpf else 1.0
		var dcx_l: float = 0.0
		var dcy_l: float = 0.0
		var lp_l: float = 0.0
		var dcx_r: float = 0.0
		var dcy_r: float = 0.0
		var lp_r: float = 0.0

		var fade_in_n: int = mini(24, n / 8)
		var inv_fi: float = 1.0 / float(maxi(1, fade_in_n))
		var fade_out_n: int = mini(int(round(0.012 * sr_f)), n / 4)
		fade_out_n = maxi(fade_out_n, mini(96, n / 5))
		var fo_start: int = n - fade_out_n
		var inv_fo: float = 1.0 / float(maxi(1, fade_out_n))

		for i in range(n):
			var sl: float = buf_l[i]
			var sr_v: float = buf_r[i]
			if not (sl >= -1e9 and sl <= 1e9):
				sl = 0.0
			if not (sr_v >= -1e9 and sr_v <= 1e9):
				sr_v = 0.0

			var dl: float = sl - dcx_l + 0.995 * dcy_l
			dcx_l = sl
			dcy_l = dl
			var dr: float = sr_v - dcx_r + 0.995 * dcy_r
			dcx_r = sr_v
			dcy_r = dr

			if use_lpf:
				lp_l += alpha * (dl - lp_l)
				dl = lp_l
				lp_r += alpha * (dr - lp_r)
				dr = lp_r

			if i < fade_in_n:
				var fi: float = float(i) * inv_fi
				dl *= fi
				dr *= fi
			elif i >= fo_start:
				var rem_u: float = float(n - 1 - i) * inv_fo
				var fo: float = rem_u * rem_u
				dl *= fo
				dr *= fo

			buf_l[i] = dl
			buf_r[i] = dr
			var adl: float = dl if dl >= 0.0 else -dl
			var adr: float = dr if dr >= 0.0 else -dr
			if adl > peak:
				peak = adl
			if adr > peak:
				peak = adr

		if n > 0:
			buf_l[n - 1] = 0.0
			buf_r[n - 1] = 0.0

	var safe_target: float = clampf(target_peak, 0.15, 0.93)
	var gain: float = (safe_target / peak) if peak > 1e-6 else 0.0

	var pcm := PackedByteArray()
	pcm.resize(n * 4)
	for i in range(n):
		var xl: float = (buf_l[i] - mean_l) * gain
		var axl: float = xl if xl >= 0.0 else -xl
		if axl > 0.89:
			var ex_l: float = axl - 0.89
			var sh_l: float = 0.89 + 0.065 * (ex_l / (ex_l + 0.065))
			xl = sh_l if xl >= 0.0 else -sh_l
		xl = clampf(xl, -0.955, 0.955)

		var xr: float = (buf_r[i] - mean_r) * gain
		var axr: float = xr if xr >= 0.0 else -xr
		if axr > 0.89:
			var ex_r: float = axr - 0.89
			var sh_r: float = 0.89 + 0.065 * (ex_r / (ex_r + 0.065))
			xr = sh_r if xr >= 0.0 else -sh_r
		xr = clampf(xr, -0.955, 0.955)

		var byte_off: int = i * 4
		pcm.encode_s16(byte_off, int(xl * 32767.0))
		pcm.encode_s16(byte_off + 2, int(xr * 32767.0))

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = true
	wav.data = pcm
	wav.loop_mode = loop_mode
	if is_loop:
		wav.loop_begin = 0
		wav.loop_end = loop_end_samples if loop_end_samples > 0 else n
	return wav


# =============================================================================
# Section A: Five Physical Creature Material Voices (Stereo Studio Edition)
# =============================================================================

func _add_ceramic_note(buf_l: PackedFloat32Array, buf_r: PackedFloat32Array, sr: int, start_s: float, base_hz: float, amp: float, dur_scale: float, seed_val: int) -> void:
	# Hollow stoneware vessel modal ratios: 0.5x cavity, 1.0x fundamental, 2.756x, 5.404x
	_add_modal4_stereo(
		buf_l, buf_r, sr, start_s, 0.0032, 0.34,
		base_hz * 0.500, amp * 0.16, 0.11 * dur_scale,
		base_hz * 1.000, amp * 0.64, 0.18 * dur_scale,
		base_hz * 2.756, amp * 0.30, 0.085 * dur_scale,
		base_hz * 5.404, amp * 0.11, 0.038 * dur_scale
	)
	_add_svf_noise_stereo(buf_l, buf_r, sr, start_s, 0.018, 1750.0, 2100.0, 1250.0, 2.1, 1, amp * 0.28, 0.0015, 0.006, seed_val, 0.0, true)


func _synth_ceramic_chime(is_pet: bool) -> AudioStreamWAV:
	if not is_pet:
		var sr: int = SAMPLE_RATE_VOICE
		var buf_l := _alloc_buf(0.26, sr)
		var buf_r := _alloc_buf(0.26, sr)
		_add_ceramic_note(buf_l, buf_r, sr, 0.002, 520.0, 0.90, 0.92, 101)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 10500.0, 0.55, 0.13)
	else:
		var sr: int = SAMPLE_RATE_WARM
		var buf_l := _alloc_buf(0.36, sr)
		var buf_r := _alloc_buf(0.36, sr)
		_add_ceramic_note(buf_l, buf_r, sr, 0.002, 520.0, 0.72, 0.70, 102)
		_add_ceramic_note(buf_l, buf_r, sr, 0.100, 650.0, 0.96, 0.92, 103)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 9200.0, 0.50, 0.13)


func _add_spring_pluck(buf_l: PackedFloat32Array, buf_r: PackedFloat32Array, sr: int, start_s: float, base_hz: float, amp: float, dur_s: float) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var i0: int = clampi(int(round(start_s * sr_f)), 0, n - 1)
	var i_end: int = mini(n, i0 + int(round(dur_s * sr_f)))
	if i_end <= i0 + 2:
		return

	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var glide_r: float = exp(-inv_sr / 0.028)
	var fm_dec_r: float = exp(-inv_sr / 0.055)
	var amp_dec_r: float = exp(-inv_sr / (dur_s * 0.34))
	var atk_r: float = exp(-inv_sr / 0.0014)

	var f_delta: float = base_hz * 0.042
	var c_phase_l: float = 0.0
	var c_phase_r: float = 0.0
	var m_phase: float = 0.0
	var fm_idx_lut: float = 1.75 * (float(LUT_SIZE) / TAU)
	var env: float = amp * 0.58
	var atk_env: float = 1.0

	for i in range(i0, i_end):
		var f_cur: float = base_hz + f_delta
		f_delta *= glide_r
		atk_env *= atk_r
		var mod_s: float = lut[int(m_phase) & LUT_MASK] * fm_idx_lut
		var g: float = env * (1.0 - atk_env)
		buf_l[i] += lut[int(c_phase_l + mod_s) & LUT_MASK] * g
		buf_r[i] += lut[int(c_phase_r + mod_s) & LUT_MASK] * g
		c_phase_l += f_cur * f2l
		c_phase_r += (f_cur + 1.4) * f2l
		m_phase += f_cur * 2.414 * f2l
		fm_idx_lut *= fm_dec_r
		env *= amp_dec_r

	_add_modal4_stereo(
		buf_l, buf_r, sr, start_s, 0.0016, 0.48,
		base_hz * 2.380, amp * 0.24, dur_s * 0.32,
		base_hz * 2.402, amp * 0.18, dur_s * 0.28,
		base_hz * 3.920, amp * 0.13, dur_s * 0.18,
		base_hz * 5.840, amp * 0.07, dur_s * 0.10
	)


func _synth_metallic_ping(is_pet: bool) -> AudioStreamWAV:
	if not is_pet:
		var sr: int = SAMPLE_RATE_VOICE
		var buf_l := _alloc_buf(0.28, sr)
		var buf_r := _alloc_buf(0.28, sr)
		_add_spring_pluck(buf_l, buf_r, sr, 0.002, 440.0, 0.90, 0.27)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.85, 11800.0, 0.50, 0.14)
	else:
		var sr: int = SAMPLE_RATE_WARM
		var buf_l := _alloc_buf(0.38, sr)
		var buf_r := _alloc_buf(0.38, sr)
		_add_spring_pluck(buf_l, buf_r, sr, 0.002, 440.0, 0.72, 0.24)
		_add_spring_pluck(buf_l, buf_r, sr, 0.098, 586.7, 0.96, 0.28)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.85, 9600.0, 0.50, 0.14)


func _add_glass_note(buf_l: PackedFloat32Array, buf_r: PackedFloat32Array, sr: int, start_s: float, base_hz: float, amp: float, dur_scale: float) -> void:
	_add_modal4_stereo(
		buf_l, buf_r, sr, start_s, 0.009, 0.58,
		base_hz * 1.0000, amp * 0.54, 0.22 * dur_scale,
		base_hz * 1.0032, amp * 0.28, 0.21 * dur_scale,
		base_hz * 2.0000, amp * 0.28, 0.16 * dur_scale,
		base_hz * 3.0100, amp * 0.16, 0.11 * dur_scale
	)
	_add_modal2(buf_l, sr, start_s, 0.006, base_hz * 2.0038, amp * 0.13, 0.14 * dur_scale, minf(base_hz * 6.02, 9200.0), amp * 0.05, 0.025 * dur_scale)
	_add_modal2(buf_r, sr, start_s, 0.006, base_hz * 1.9965, amp * 0.13, 0.14 * dur_scale, minf(base_hz * 6.04, 9200.0), amp * 0.05, 0.025 * dur_scale)


func _synth_glass_harmonic(is_pet: bool) -> AudioStreamWAV:
	if not is_pet:
		var sr: int = SAMPLE_RATE_VOICE
		var buf_l := _alloc_buf(0.30, sr)
		var buf_r := _alloc_buf(0.30, sr)
		_add_glass_note(buf_l, buf_r, sr, 0.002, 660.0, 0.88, 0.86)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.84, 12500.0, 0.65, 0.15)
	else:
		var sr: int = SAMPLE_RATE_WARM
		var buf_l := _alloc_buf(0.40, sr)
		var buf_r := _alloc_buf(0.40, sr)
		_add_glass_note(buf_l, buf_r, sr, 0.002, 660.0, 0.72, 0.72)
		_add_glass_note(buf_l, buf_r, sr, 0.105, 825.0, 0.94, 0.86)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.84, 9800.0, 0.65, 0.15)


func _add_felt_pat(buf_l: PackedFloat32Array, buf_r: PackedFloat32Array, sr: int, start_s: float, f_hi: float, f_lo: float, amp: float, seed_val: int) -> void:
	_add_sub_punch_stereo(
		buf_l, buf_r, sr, start_s, 0.18, 0.005,
		f_hi, f_lo, 0.048, amp * 0.84, 0.062,
		f_hi * 1.56, f_lo * 1.52, 0.036, amp * 0.24, 0.034
	)
	_add_svf_noise_stereo(buf_l, buf_r, sr, start_s, 0.11, 540.0, 390.0, 210.0, 0.9, 0, amp * 0.44, 0.008, 0.038, seed_val, 0.0, true)


func _synth_felt_thump(is_pet: bool) -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_BED
	if not is_pet:
		var buf_l := _alloc_buf(0.22, sr)
		var buf_r := _alloc_buf(0.22, sr)
		_add_felt_pat(buf_l, buf_r, sr, 0.002, 142.0, 92.0, 0.95, 401)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 1600.0, 0.35, 0.10)
	else:
		var buf_l := _alloc_buf(0.32, sr)
		var buf_r := _alloc_buf(0.32, sr)
		_add_felt_pat(buf_l, buf_r, sr, 0.002, 136.0, 92.0, 0.78, 402)
		_add_felt_pat(buf_l, buf_r, sr, 0.105, 180.0, 126.0, 0.96, 403)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 1800.0, 0.35, 0.10)


func _add_marimba_bar(buf_l: PackedFloat32Array, buf_r: PackedFloat32Array, sr: int, start_s: float, base_hz: float, amp: float, dur_scale: float, seed_val: int) -> void:
	_add_modal4_stereo(
		buf_l, buf_r, sr, start_s, 0.0022, 0.36,
		base_hz * 1.00, amp * 0.74, 0.16 * dur_scale,
		base_hz * 3.98, amp * 0.32, 0.048 * dur_scale,
		minf(base_hz * 9.20, 7200.0), amp * 0.08, 0.011 * dur_scale,
		0.0, 0.0, 0.0
	)
	_add_svf_noise_stereo(buf_l, buf_r, sr, start_s, 0.016, 1350.0, 1600.0, 920.0, 2.0, 1, amp * 0.34, 0.0012, 0.005, seed_val, 0.0, true)


func _synth_wood_marimba(is_pet: bool) -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_WARM
	if not is_pet:
		var buf_l := _alloc_buf(0.24, sr)
		var buf_r := _alloc_buf(0.24, sr)
		_add_marimba_bar(buf_l, buf_r, sr, 0.002, 392.0, 0.92, 0.88, 501)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 7800.0, 0.50, 0.12)
	else:
		var buf_l := _alloc_buf(0.34, sr)
		var buf_r := _alloc_buf(0.34, sr)
		_add_marimba_bar(buf_l, buf_r, sr, 0.002, 392.0, 0.74, 0.72, 502)
		_add_marimba_bar(buf_l, buf_r, sr, 0.098, 493.88, 0.96, 0.92, 503)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 8000.0, 0.50, 0.12)


# =============================================================================
# Section B: Visceral Multi-Layered AAA Battle SFX & Combo Scaling (44.1 kHz Stereo!)
# =============================================================================

func _synth_hit_light() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.12, sr)
	var buf_r := _alloc_buf(0.12, sr)
	# Layer 1: Tight chest punch (168 -> 72 Hz)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.095, 0.0010, 168.0, 72.0, 0.022, 0.82, 0.032, 390.0, 220.0, 0.018, 0.28, 0.022)
	# Layer 2: Broadband crisp impact crack (2.4 - 4.8 kHz)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.038, 2200.0, 4400.0, 1400.0, 1.35, 1, 0.74, 0.0006, 0.012, 1701, 0.0, false)
	# Layer 3: Physical material body snap
	_add_modal4_stereo(buf_l, buf_r, sr, 0.001, 0.0008, 0.42, 480.0, 0.24, 0.024, 1180.0, 0.16, 0.015, 2540.0, 0.10, 0.009, 0.0, 0.0, 0.0)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.89, 14500.0, 0.45, 0.12)


func _synth_hit_heavy() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.21, sr)
	var buf_r := _alloc_buf(0.21, sr)
	# Layer 1: Heavy chest-rattling sub drop (142 -> 44 Hz)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.19, 0.0012, 142.0, 44.0, 0.056, 0.96, 0.072, 310.0, 108.0, 0.034, 0.44, 0.044)
	# Layer 2: Wide stereo transient crack + low air slam
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.072, 2400.0, 5200.0, 1200.0, 1.25, 1, 0.84, 0.0007, 0.022, 1801, 0.0, false)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.005, 0.14, 460.0, 290.0, 110.0, 0.95, 0, 0.56, 0.003, 0.048, 1802, 0.0, true)
	# Layer 3 + 4: Modal body weight + metallic impact ring
	_add_modal4_stereo(buf_l, buf_r, sr, 0.001, 0.001, 0.55, 285.0, 0.30, 0.048, 620.0, 0.24, 0.036, 1520.0, 0.16, 0.022, 3360.0, 0.09, 0.014)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.92, 15500.0, 0.55, 0.15)


func _synth_hit_combo(step: int) -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	if step <= 1:
		# Combo Hit 1: Razor-snappy jab
		var buf_l := _alloc_buf(0.12, sr)
		var buf_r := _alloc_buf(0.12, sr)
		_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.095, 0.0009, 158.0, 68.0, 0.022, 0.80, 0.030, 420.0, 240.0, 0.018, 0.26, 0.020)
		_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.036, 2600.0, 4600.0, 1600.0, 1.4, 1, 0.78, 0.0005, 0.011, 2201, -0.15, false)
		_add_modal4_stereo(buf_l, buf_r, sr, 0.001, 0.0007, 0.45, 460.0, 0.26, 0.024, 1140.0, 0.18, 0.016, 2320.0, 0.10, 0.010, 0.0, 0.0, 0.0)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.89, 15000.0, 0.45, 0.12)
	elif step == 2:
		# Combo Hit 2: Heavier & brighter escalating strike!
		var buf_l := _alloc_buf(0.14, sr)
		var buf_r := _alloc_buf(0.14, sr)
		_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.115, 0.0009, 174.0, 58.0, 0.028, 0.88, 0.038, 480.0, 210.0, 0.022, 0.32, 0.025)
		_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.048, 3000.0, 5600.0, 1750.0, 1.35, 1, 0.86, 0.0005, 0.014, 2202, 0.15, false)
		_add_modal4_stereo(buf_l, buf_r, sr, 0.001, 0.0007, 0.56, 540.0, 0.28, 0.030, 1380.0, 0.22, 0.020, 2760.0, 0.15, 0.013, 4420.0, 0.08, 0.009)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.91, 16000.0, 0.52, 0.14)
	else:
		# Combo Hit 3: Explosive cinematic combo finisher!
		var buf_l := _alloc_buf(0.21, sr)
		var buf_r := _alloc_buf(0.21, sr)
		_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.19, 0.0010, 152.0, 44.0, 0.052, 0.98, 0.072, 340.0, 120.0, 0.034, 0.44, 0.042)
		_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.068, 2800.0, 6200.0, 1500.0, 1.25, 1, 0.92, 0.0005, 0.020, 2203, 0.0, false)
		_add_svf_noise_stereo(buf_l, buf_r, sr, 0.006, 0.135, 520.0, 320.0, 120.0, 0.95, 0, 0.52, 0.003, 0.046, 2204, 0.0, true)
		_add_modal4_stereo(buf_l, buf_r, sr, 0.001, 0.0009, 0.68, 330.0, 0.30, 0.052, 660.0, 0.26, 0.044, 1650.0, 0.20, 0.030, 3300.0, 0.14, 0.022)
		return _finalize_stereo_wav(buf_l, buf_r, sr, 0.92, 16500.0, 0.62, 0.16)


func _synth_hit_crit() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.26, sr)
	var buf_r := _alloc_buf(0.26, sr)
	# Sub chest slam + razor-sharp electric-crystal crack + bright stereo harmonic triumph!
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.18, 0.0008, 165.0, 45.0, 0.044, 0.92, 0.062, 440.0, 180.0, 0.025, 0.36, 0.030)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.058, 3600.0, 7200.0, 2400.0, 1.6, 1, 0.88, 0.0004, 0.017, 2301, 0.0, false)
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.004, 0.0012, 0.78,
		1318.5, 0.42, 0.095,
		1975.5, 0.34, 0.088,
		2637.0, 0.26, 0.072,
		3951.1, 0.14, 0.050
	)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.92, 17500.0, 0.68, 0.16)


func _synth_perfect_dodge() -> AudioStreamWAV:
	# Iconic Witch-Time slow-mo: crystalline downward sub warp (180 -> 52 Hz) + glassy reverse shimmer swell!
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.27, sr)
	var buf_r := _alloc_buf(0.27, sr)
	# Layer 1: Deep downward time-warp sub vacuum drop (180 -> 52 Hz)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.22, 0.006, 180.0, 52.0, 0.078, 0.88, 0.085, 360.0, 110.0, 0.068, 0.26, 0.062)
	# Layer 2: Sweeping downward time-dilation air suction
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.18, 3200.0, 1150.0, 340.0, 1.85, 1, 0.62, 0.018, 0.065, 2101, 0.0, true)
	# Layer 3: Sparkling reverse-chime crystalline swell (ramping up smoothly into wide stereo!)
	var n: int = buf_l.size()
	var i0: int = int(0.012 * float(sr))
	var swell_n: int = mini(n - i0, int(0.23 * float(sr)))
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) / float(sr)
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var dp1: float = 880.0 * f2l
	var dp2: float = 883.4 * f2l
	var dp3: float = 1318.5 * f2l
	var dp4: float = 2637.0 * f2l
	var inv_sn: float = 1.0 / float(maxi(1, swell_n))
	for j in range(swell_n):
		var u: float = float(j) * inv_sn
		# Reverse-envelope rise (0 -> 0.56) then shimmering tail
		var env: float = (u * u * 3.2) if u < 0.56 else maxf(0.0, 1.0 - (u - 0.56) / 0.44)
		env = minf(env, 1.0)
		var s1: float = lut[int(p1) & LUT_MASK] * 0.44
		var s2: float = lut[int(p2) & LUT_MASK] * 0.28
		var s3: float = lut[int(p3) & LUT_MASK] * 0.34
		var s4: float = lut[int(p4) & LUT_MASK] * 0.22
		buf_l[i0 + j] += (s1 + s3 * 1.2 + s4 * 0.6) * env * 0.65
		buf_r[i0 + j] += (s2 + s1 * 0.7 + s3 * 0.6 + s4 * 1.2) * env * 0.65
		p1 += dp1
		p2 += dp2
		p3 += dp3
		p4 += dp4
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.90, 16500.0, 0.75, 0.16)


func _synth_counter_ready() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.22, sr)
	var buf_r := _alloc_buf(0.22, sr)
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.002, 0.0014, 0.75,
		1567.98, 0.52, 0.088,
		2349.32, 0.42, 0.082,
		3135.96, 0.28, 0.065,
		4698.64, 0.14, 0.042
	)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.032, 4200.0, 6800.0, 3200.0, 2.4, 1, 0.28, 0.002, 0.010, 2401, 0.0, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 17500.0, 0.65, 0.15)


func _synth_counter_strike() -> AudioStreamWAV:
	# Thunderous counter-shatter impact!
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.32, sr)
	var buf_r := _alloc_buf(0.32, sr)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.24, 0.0008, 178.0, 42.0, 0.056, 0.98, 0.082, 356.0, 96.0, 0.035, 0.45, 0.046)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.085, 2800.0, 6600.0, 1600.0, 1.35, 1, 0.90, 0.0005, 0.025, 2501, 0.0, false)
	# 6 rapid crystal shatter micro-shards panning L -> R
	var shard_t: PackedFloat32Array = [0.002, 0.018, 0.036, 0.058, 0.086, 0.118]
	var shard_f: PackedFloat32Array = [1940.0, 2760.0, 2320.0, 3480.0, 2980.0, 4120.0]
	var shard_p: PackedFloat32Array = [-0.7, 0.65, -0.45, 0.78, -0.60, 0.50]
	for s in range(6):
		_add_modal4_stereo(
			buf_l, buf_r, sr, shard_t[s], 0.0006, shard_p[s],
			shard_f[s], 0.28, 0.030,
			shard_f[s] * 1.49, 0.18, 0.022,
			0.0, 0.0, 0.0,
			0.0, 0.0, 0.0
		)
	# Heroic power-fifth ring
	_add_modal4_stereo(buf_l, buf_r, sr, 0.015, 0.004, 0.65, 440.0, 0.34, 0.13, 659.25, 0.30, 0.12, 1318.5, 0.22, 0.095, 1975.5, 0.12, 0.068)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.92, 17000.0, 0.70, 0.17)


func _synth_duel_victory_fanfare() -> AudioStreamWAV:
	# Bright uplifting 44.1 kHz stereo Major-9th brass/chime chord arpeggio + crisp shimmer tail (~1.25 s)!
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(1.25, sr)
	var buf_r := _alloc_buf(1.25, sr)

	# 1. Uplifting 4-note ascending brass+chime arpeggio pickup: C4 -> E4 -> G4 -> B4
	var arp_t: PackedFloat32Array = [0.004, 0.098, 0.192, 0.286]
	var arp_f: PackedFloat32Array = [261.63, 329.63, 392.00, 493.88]
	var arp_p: PackedFloat32Array = [-0.42, -0.14, 0.18, 0.44]
	for i in range(4):
		var f0: float = arp_f[i]
		# Warm brassy harmonic body (1x, 2x, 3x, 4x)
		_add_modal4_stereo(
			buf_l, buf_r, sr, arp_t[i], 0.009, arp_p[i],
			f0 * 1.000, 0.36, 0.22,
			f0 * 2.000, 0.26, 0.17,
			f0 * 3.000, 0.15, 0.12,
			f0 * 4.000, 0.08, 0.08
		)
		# Bright chime bell attack sparkle an octave up
		_add_modal4_stereo(
			buf_l, buf_r, sr, arp_t[i], 0.0022, -arp_p[i] * 0.6,
			f0 * 2.000, 0.18, 0.14,
			f0 * 4.005, 0.11, 0.09,
			0.0, 0.0, 0.0,
			0.0, 0.0, 0.0
		)

	# 2. Triumphant sustained CMaj9 resolution chord @ t = 0.39s (C3 bass + C4/E4/G4/B4/D5 brass swell)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.390, 0.65, 0.014, 130.81, 130.81, 0.05, 0.44, 0.38, 261.63, 261.63, 0.05, 0.22, 0.32)
	var chord_f: PackedFloat32Array = [261.63, 329.63, 392.00, 493.88, 587.33] # CMaj9!
	var chord_p: PackedFloat32Array = [-0.52, -0.26, 0.0, 0.28, 0.56]
	for ci in range(chord_f.size()):
		var fc: float = chord_f[ci]
		_add_modal4_stereo(
			buf_l, buf_r, sr, 0.390 + float(ci) * 0.008, 0.018, chord_p[ci],
			fc * 1.000, 0.30, 0.48,
			fc * 2.000, 0.22, 0.36,
			fc * 3.000, 0.12, 0.24,
			fc * 4.004, 0.07, 0.15
		)

	# 3. Sparkling upper victory celesta/chime crown (D6 + G6 + C7) + silky stereo air shimmer tail
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.415, 0.0025, 0.68,
		1174.66, 0.28, 0.34,
		1567.98, 0.24, 0.30,
		2093.00, 0.18, 0.24,
		3135.96, 0.09, 0.16
	)
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.520, 0.0030, -0.68,
		1567.98, 0.16, 0.28,
		2349.32, 0.14, 0.24,
		3135.96, 0.08, 0.18,
		0.0, 0.0, 0.0
	)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.388, 0.72, 3400.0, 6800.0, 4200.0, 1.8, 1, 0.20, 0.024, 0.26, 4101, 0.0, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 16500.0, 0.65, 0.15)


func _synth_tag_in_assist() -> AudioStreamWAV:
	# Punchy 44.1 kHz stereo ZZZ-style Quick-Assist kinetic whoosh + bright harmonic chime (~0.36 s)!
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.36, sr)
	var buf_r := _alloc_buf(0.36, sr)

	# Layer 1: Tight tactile sub snap on species warp-in (196 -> 68 Hz)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.000, 0.13, 0.0012, 196.0, 68.0, 0.030, 0.78, 0.044, 420.0, 190.0, 0.022, 0.26, 0.028)
	# Layer 2: Kinetic L -> R sweeping stereo whoosh (quick-assist entry!)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.16, 380.0, 2850.0, 920.0, 1.45, 1, 0.76, 0.016, 0.048, 4201, -0.45, true)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.032, 0.15, 720.0, 4400.0, 1450.0, 1.65, 1, 0.62, 0.018, 0.045, 4205, 0.52, false)
	# Layer 3: Bright resonant harmonic assist chime (A5 -> E6 -> A6 sparkly power-5th bloom)
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.036, 0.0014, -0.58,
		880.00, 0.42, 0.13,
		1318.51, 0.36, 0.12,
		1760.00, 0.28, 0.10,
		2637.02, 0.16, 0.072
	)
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.088, 0.0016, 0.68,
		1318.51, 0.32, 0.12,
		1975.53, 0.24, 0.10,
		2637.02, 0.18, 0.082,
		3951.07, 0.10, 0.055
	)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.90, 17000.0, 0.62, 0.14)


func _synth_evolution_attune() -> AudioStreamWAV:
	# Radiant 44.1 kHz stereo Evolution Metamorphosis cue (~1.35 s):
	# Shimmering D-major pentatonic harp/celesta upward sweep + warm resonant sub-bloom
	# + Dmaj9 crystalline apex chord + sparkling stereo chime shimmer tail (peak <= 0.86)!
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(1.35, sr)
	var buf_r := _alloc_buf(1.35, sr)
	var n: int = buf_l.size()
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) / float(sr)

	# 1. Warm resonant metamorphosis sub-bloom (D3 + A3 + D4 gentle stereo chorused swell)
	var sub_n: int = mini(n, int(round(1.08 * float(sr))))
	var inv_sub: float = 1.0 / float(maxi(1, sub_n))
	var p_d3l: float = 0.0
	var p_d3r: float = 0.0
	var p_a3l: float = 0.0
	var p_a3r: float = 0.0
	var p_d4: float = 0.0
	var dp_d3l: float = 146.83 * f2l
	var dp_d3r: float = 147.22 * f2l
	var dp_a3l: float = 220.00 * f2l
	var dp_a3r: float = 219.45 * f2l
	var dp_d4: float = 293.66 * f2l
	var sub_env: float = 0.0
	for i in range(sub_n):
		if (i & 15) == 0:
			var u: float = float(i) * inv_sub
			if u < 0.48:
				sub_env = 0.5 - 0.5 * cos(PI * (u / 0.48))
			else:
				sub_env = 0.5 + 0.5 * cos(PI * ((u - 0.48) / 0.52))
		var g: float = sub_env * 0.25
		var s4: float = lut[int(p_d4) & LUT_MASK] * 0.24
		buf_l[i] += (lut[int(p_d3l) & LUT_MASK] * 0.62 + lut[int(p_a3l) & LUT_MASK] * 0.36 + s4) * g
		buf_r[i] += (lut[int(p_d3r) & LUT_MASK] * 0.62 + lut[int(p_a3r) & LUT_MASK] * 0.36 + s4) * g
		p_d3l += dp_d3l
		p_d3r += dp_d3r
		p_a3l += dp_a3l
		p_a3r += dp_a3r
		p_d4 += dp_d4

	# 2. Shimmering 8-note D-major pentatonic harp/celesta upward sweep (L -> R stereo arc!)
	var sweep_f: PackedFloat32Array = [293.66, 329.63, 369.99, 440.00, 493.88, 587.33, 659.25, 880.00]
	var sweep_t: PackedFloat32Array = [0.020, 0.092, 0.164, 0.236, 0.308, 0.382, 0.456, 0.532]
	for si in range(sweep_f.size()):
		var f0: float = sweep_f[si]
		var pan_s: float = lerpf(-0.66, 0.66, float(si) / float(sweep_f.size() - 1))
		var amp_s: float = 0.26 + float(si) * 0.018
		# Plucked harp harmonic body + bright celesta upper overtone
		_add_modal4_stereo(
			buf_l, buf_r, sr, sweep_t[si], 0.0020, pan_s,
			f0 * 1.000, amp_s * 0.72, 0.30,
			f0 * 2.000, amp_s * 0.42, 0.21,
			f0 * 3.003, amp_s * 0.20, 0.13,
			minf(f0 * 4.010, 14000.0), amp_s * 0.14, 0.085
		)
		# Crisp celesta mallet glint one octave up
		_add_modal4_stereo(
			buf_l, buf_r, sr, sweep_t[si] + 0.004, 0.0014, -pan_s * 0.45,
			minf(f0 * 2.000, 14000.0), amp_s * 0.24, 0.16,
			minf(f0 * 4.000, 16000.0), amp_s * 0.14, 0.10,
			0.0, 0.0, 0.0,
			0.0, 0.0, 0.0
		)

	# 3. Metamorphosis Apex Resolution Chord @ t = 0.60s (warm Dmaj9 bloom + deep sub anchor)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.595, 0.55, 0.016, 146.83, 146.83, 0.06, 0.34, 0.32, 293.66, 293.66, 0.06, 0.18, 0.28)
	var apex_f: PackedFloat32Array = [587.33, 739.99, 880.00, 1108.73, 1318.51] # D5 F#5 A5 C#6 E6
	var apex_p: PackedFloat32Array = [-0.56, -0.26, 0.0, 0.30, 0.58]
	for ai in range(apex_f.size()):
		var fa: float = apex_f[ai]
		_add_modal4_stereo(
			buf_l, buf_r, sr, 0.600 + float(ai) * 0.012, 0.006, apex_p[ai],
			fa * 1.000, 0.26, 0.42,
			fa * 2.002, 0.16, 0.28,
			minf(fa * 3.005, 16000.0), 0.08, 0.17,
			0.0, 0.0, 0.0
		)

	# 4. Crystalline chime shimmer tail (twinkling stereo harmonics + silky airy sparkle!)
	var tail_t: PackedFloat32Array = [0.680, 0.765, 0.855, 0.955]
	var tail_f: PackedFloat32Array = [1174.66, 1760.00, 2349.32, 2959.96] # D6 A6 D7 F#7
	var tail_p: PackedFloat32Array = [-0.68, 0.64, -0.52, 0.70]
	for ti in range(tail_t.size()):
		var ft: float = tail_f[ti]
		_add_modal4_stereo(
			buf_l, buf_r, sr, tail_t[ti], 0.0018, tail_p[ti],
			ft, 0.20 - float(ti) * 0.025, 0.28 - float(ti) * 0.03,
			minf(ft * 2.003, 16500.0), 0.11 - float(ti) * 0.015, 0.17,
			minf(ft * 2.756, 17000.0), 0.06, 0.10,
			0.0, 0.0, 0.0
		)

	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.540, 0.74, 3800.0, 8600.0, 4800.0, 2.0, 1, 0.18, 0.06, 0.28, 4309, 0.0, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 17500.0, 0.65, 0.16)


func _synth_stagger_break() -> AudioStreamWAV:
	# Iconic Monster Hunter / ZZZ Coherence Break: sub-bass drop + shattering crystal chord + brassy swell!
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.32, sr)
	var buf_r := _alloc_buf(0.32, sr)
	# Layer 1: Massive sub-bass drop (172 -> 40 Hz)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.24, 0.0010, 172.0, 40.0, 0.062, 0.96, 0.082, 344.0, 88.0, 0.044, 0.38, 0.052)
	# Layer 2: Shattering crystal fracture burst (8 staggered panned shards)
	var st_t: PackedFloat32Array = [0.001, 0.014, 0.029, 0.046, 0.066, 0.090, 0.118, 0.148]
	var st_f: PackedFloat32Array = [1480.0, 2120.0, 1760.0, 2860.0, 2420.0, 3360.0, 1980.0, 3840.0]
	var st_p: PackedFloat32Array = [-0.75, 0.72, -0.45, 0.65, -0.60, 0.80, -0.35, 0.55]
	for i in range(8):
		_add_modal4_stereo(buf_l, buf_r, sr, st_t[i], 0.0006, st_p[i], st_f[i], 0.24, 0.032, st_f[i] * 1.54, 0.14, 0.020, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.095, 2200.0, 4600.0, 1100.0, 1.45, 1, 0.72, 0.001, 0.028, 1901, 0.0, false)
	# Layer 3: Brassy resonant coherence-break chord swell (E4 + B4 + E5 + B5)
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.022, 0.014, 0.72,
		329.63, 0.46, 0.15,
		493.88, 0.40, 0.14,
		659.25, 0.30, 0.12,
		987.77, 0.22, 0.10
	)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.92, 16500.0, 0.70, 0.17)


func _synth_dash_whoosh() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_WARM
	var buf_l := _alloc_buf(0.18, sr)
	var buf_r := _alloc_buf(0.18, sr)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.17, 320.0, 1680.0, 420.0, 1.35, 1, 0.92, 0.028, 0.062, 2001, 0.0, true)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.004, 0.09, 0.010, 108.0, 62.0, 0.034, 0.28, 0.032, 0.0, 0.0, 0.05, 0.0, 0.05)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.85, 7400.0, 0.65, 0.10)


func _synth_ability_windup() -> AudioStreamWAV:
	# Rising harmonic charge tension cue before heavy/signature moves!
	var sr: int = SAMPLE_RATE_WARM
	var buf_l := _alloc_buf(0.32, sr)
	var buf_r := _alloc_buf(0.32, sr)
	_add_glide2(buf_l, sr, 0.002, 0.30, 0.055, 261.63, 587.33, 0.14, 0.50, 0.16, 392.00, 880.00, 0.15, 0.34, 0.14)
	_add_glide2(buf_r, sr, 0.002, 0.30, 0.055, 263.10, 590.20, 0.14, 0.50, 0.16, 390.40, 876.50, 0.15, 0.34, 0.14)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.010, 0.28, 480.0, 1650.0, 3400.0, 2.2, 1, 0.42, 0.11, 0.08, 2601, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.84, 9200.0, 0.60, 0.14)


# =============================================================================
# Section C: Elemental Spectacle & Object Signature Foley
# =============================================================================

func _synth_hydrant_rupture() -> AudioStreamWAV:
	# Sharp cast-iron shear clang -> pressurized stereo water roar + bubbling modulation + spray droplets!
	var sr: int = SAMPLE_RATE_WARM
	var buf_l := _alloc_buf(0.54, sr)
	var buf_r := _alloc_buf(0.54, sr)
	# Layer A: Cast-iron valve shear clang
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.13, 0.0014, 134.0, 54.0, 0.040, 0.62, 0.052, 0.0, 0.0, 0.05, 0.0, 0.05)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.0, 0.0010, 0.58, 312.0, 0.40, 0.068, 748.0, 0.34, 0.050, 1495.0, 0.26, 0.032, 2710.0, 0.18, 0.020)

	# Layer B: Dual-channel decorrelated stereo water column roar + bubbling formant modulation
	var n: int = buf_l.size()
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var i0: int = int(0.014 * sr_f)
	var count: int = n - i0
	var rng_l: int = 110117
	var rng_r: int = 773421
	var b0l: float = 0.0
	var b1l: float = 0.0
	var b2l: float = 0.0
	var b0r: float = 0.0
	var b1r: float = 0.0
	var b2r: float = 0.0
	var lp_roar: float = 0.0
	var hp_roar: float = 0.0

	var k1: float = 0.72
	var g1: float = 0.1
	var a11: float = 0.5
	var a12: float = 0.1
	var a13: float = 0.02
	var ic1l: float = 0.0
	var ic2l: float = 0.0
	var ic1r: float = 0.0
	var ic2r: float = 0.0

	var lut: PackedFloat32Array = _sin_lut
	var p_t1: float = 0.0
	var p_t2: float = 0.0
	var dp_t1: float = 15.0 * float(LUT_SIZE) * inv_sr
	var dp_t2: float = 24.0 * float(LUT_SIZE) * inv_sr
	var atk_n: int = int(0.036 * sr_f)
	var inv_atk: float = 1.0 / float(maxi(1, atk_n))
	var dec_r: float = exp(-inv_sr / 0.21)
	var inv_cnt: float = 1.0 / float(maxi(1, count))
	var env_dec: float = 1.0

	for j in range(count):
		if (j & 31) == 0:
			var u: float = float(j) * inv_cnt
			var fc1: float = lerpf(460.0, 2350.0, u / 0.25) if u < 0.25 else lerpf(2350.0, 720.0, (u - 0.25) / 0.75)
			g1 = tan(PI * fc1 * inv_sr)
			a11 = 1.0 / (1.0 + g1 * (g1 + k1))
			a12 = g1 * a11
			a13 = g1 * a12

		rng_l = (rng_l * 1664525 + 1013904223) & 0x7FFFFFFF
		var wl: float = float(rng_l) * INV_LCG_HALF - 1.0
		b0l = 0.99765 * b0l + wl * 0.0990460
		b1l = 0.96300 * b1l + wl * 0.2965164
		b2l = 0.57000 * b2l + wl * 1.0526913
		var pl: float = (b0l + b1l + b2l + wl * 0.1848) * 0.24

		rng_r = (rng_r * 1664525 + 1013904223) & 0x7FFFFFFF
		var wr: float = float(rng_r) * INV_LCG_HALF - 1.0
		b0r = 0.99765 * b0r + wr * 0.0990460
		b1r = 0.96300 * b1r + wr * 0.2965164
		b2r = 0.57000 * b2r + wr * 1.0526913
		var pr: float = (b0r + b1r + b2r + wr * 0.1848) * 0.24

		var v3l: float = pl - ic2l
		var v1l: float = a11 * ic1l + a12 * v3l
		var v2l: float = ic2l + a12 * ic1l + a13 * v3l
		ic1l = 2.0 * v1l - ic1l
		ic2l = 2.0 * v2l - ic2l

		var v3r: float = pr - ic2r
		var v1r: float = a11 * ic1r + a12 * v3r
		var v2r: float = ic2r + a12 * ic1r + a13 * v3r
		ic1r = 2.0 * v1r - ic1r
		ic2r = 2.0 * v2r - ic2r

		var mono_p: float = (pl + pr) * 0.5
		lp_roar += 0.10 * (mono_p - lp_roar)
		hp_roar += 0.016 * (lp_roar - hp_roar)
		var roar: float = (lp_roar - hp_roar) * 0.52

		var env: float = env_dec * (float(j) * inv_atk if j < atk_n else 1.0)
		if j >= atk_n:
			env_dec *= dec_r
		var turb_l: float = 0.85 + 0.10 * lut[int(p_t1) & LUT_MASK] + 0.05 * lut[int(p_t2) & LUT_MASK]
		var turb_r: float = 0.85 - 0.08 * lut[int(p_t1) & LUT_MASK] + 0.07 * lut[int(p_t2) & LUT_MASK]
		p_t1 += dp_t1
		p_t2 += dp_t2

		buf_l[i0 + j] += ((v1l * k1) * 1.18 + roar) * env * turb_l
		buf_r[i0 + j] += ((v1r * k1) * 1.18 + roar) * env * turb_r

	# Layer C: 6 sparkling upward-gliding spray droplets & bubbles panned stereo!
	var drop_t: PackedFloat32Array = [0.055, 0.115, 0.175, 0.245, 0.320, 0.395]
	var drop_f: PackedFloat32Array = [920.0, 1480.0, 1180.0, 1850.0, 1340.0, 2120.0]
	for d in range(6):
		var target_buf: PackedFloat32Array = buf_l if (d & 1) == 0 else buf_r
		_add_glide2(target_buf, sr, drop_t[d], 0.036, 0.001, drop_f[d], drop_f[d] * 1.55, 0.016, 0.14, 0.014, 0.0, 0.0, 0.02, 0.0, 0.02)

	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.90, 9200.0, 0.45, 0.12)


func _synth_electric_arc() -> AudioStreamWAV:
	# Multi-crack snapping plasma discharge (9 stereo stochastic impulses + 120 Hz hum + ozone hiss!)
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.24, sr)
	var buf_r := _alloc_buf(0.24, sr)
	var bt: PackedFloat32Array = [0.000, 0.016, 0.035, 0.058, 0.084, 0.112, 0.142, 0.175, 0.204]
	var ba: PackedFloat32Array = [0.98, 0.72, 0.90, 0.68, 0.84, 0.62, 0.54, 0.40, 0.28]
	var bf: PackedFloat32Array = [3600.0, 5200.0, 2950.0, 6100.0, 3850.0, 4900.0, 3300.0, 5600.0, 4100.0]
	var bp: PackedFloat32Array = [0.0, -0.75, 0.70, -0.55, 0.80, -0.65, 0.45, -0.50, 0.60]
	for b in range(9):
		_add_svf_noise_stereo(buf_l, buf_r, sr, bt[b], 0.022, bf[b], bf[b] * 1.18, bf[b] * 0.65, 2.3, 1, ba[b] * 0.92, 0.0004, 0.007, 1201 + b * 17, bp[b], false)
		_add_svf_noise_stereo(buf_l, buf_r, sr, bt[b] + 0.002, 0.014, 6800.0, 8200.0, 4400.0, 1.4, 2, ba[b] * 0.38, 0.0003, 0.005, 1250 + b * 23, -bp[b] * 0.5, false)

	# Resonant 120/240/360 Hz transformer hum + sizzling ozone air bed
	_add_modal4_stereo(buf_l, buf_r, sr, 0.004, 0.010, 0.42, 120.0, 0.40, 0.13, 240.0, 0.26, 0.11, 360.0, 0.14, 0.09, 1680.0, 0.16, 0.018)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.006, 0.21, 7600.0, 6200.0, 4200.0, 1.2, 2, 0.22, 0.008, 0.075, 1299, 0.0, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.89, 16500.0, 0.55, 0.13)


func _synth_steam_quench() -> AudioStreamWAV:
	# Hot-ceramic thermal hiss -> billowing low-passed stereo steam decompression wave!
	var sr: int = SAMPLE_RATE_WARM
	var buf_l := _alloc_buf(0.42, sr)
	var buf_r := _alloc_buf(0.42, sr)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.068, 4200.0, 5600.0, 2600.0, 1.8, 1, 0.58, 0.002, 0.022, 1301, 0.0, false)
	_add_modal2(buf_l, sr, 0.025, 0.045, 382.0, 0.10, 0.15, 764.0, 0.05, 0.10)
	_add_modal2(buf_r, sr, 0.025, 0.045, 386.0, 0.10, 0.15, 770.0, 0.05, 0.10)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.014, 0.39, 640.0, 1320.0, 460.0, 1.35, 1, 0.88, 0.065, 0.14, 1305, 0.0, true)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.020, 0.36, 2200.0, 3900.0, 1500.0, 1.25, 1, 0.60, 0.055, 0.12, 1309, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 9200.0, 0.55, 0.11)


func _synth_brittle_shatter() -> AudioStreamWAV:
	# Cascading 14-piece ceramic/stone fracture shower with realistic gravity bounce timing!
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.28, sr)
	var buf_r := _alloc_buf(0.28, sr)
	# Core fracture snap
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.075, 0.0008, 265.0, 108.0, 0.024, 0.56, 0.030, 0.0, 0.0, 0.03, 0.0, 0.03)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.045, 2400.0, 5200.0, 1800.0, 1.6, 1, 0.68, 0.0005, 0.014, 1400, 0.0, false)

	# 14 staggered high-Q stone/ceramic shard clinks (initial fracture cluster + gravity bounces!)
	var gt: PackedFloat32Array = [0.000, 0.009, 0.019, 0.031, 0.044, 0.059, 0.076, 0.095, 0.116, 0.139, 0.163, 0.189, 0.216, 0.242]
	var gf: PackedFloat32Array = [1420.0, 2380.0, 1860.0, 3120.0, 2640.0, 1680.0, 3580.0, 2190.0, 2940.0, 4120.0, 2510.0, 3320.0, 2840.0, 3760.0]
	var ga: PackedFloat32Array = [0.68, 0.58, 0.62, 0.52, 0.54, 0.46, 0.44, 0.40, 0.36, 0.32, 0.28, 0.24, 0.19, 0.15]
	var gp: PackedFloat32Array = [-0.20, 0.55, -0.68, 0.35, -0.42, 0.78, -0.75, 0.25, 0.68, -0.58, 0.48, -0.80, 0.62, -0.36]
	for g in range(14):
		var f0: float = gf[g]
		var a0: float = ga[g]
		_add_modal4_stereo(
			buf_l, buf_r, sr, gt[g], 0.0005, gp[g],
			f0, a0 * 0.50, 0.022,
			f0 * 1.63, a0 * 0.32, 0.015,
			minf(f0 * 2.41, 12000.0), a0 * 0.18, 0.010,
			0.0, 0.0, 0.0
		)
	# Subtle ceramic crumble settle
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.055, 0.21, 1850.0, 1250.0, 680.0, 1.15, 1, 0.26, 0.030, 0.085, 1499, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.90, 16000.0, 0.55, 0.15)


func _synth_bronze_bell() -> AudioStreamWAV:
	# Rich cathedral/shrine cast-bronze bell partials (0.5, 1.0, 1.189, 1.5, 2.0, 2.4, 3.0, 4.1) + stereo beating!
	var sr: int = SAMPLE_RATE_BED
	var buf_l := _alloc_buf(0.90, sr)
	var buf_r := _alloc_buf(0.90, sr)
	var p: float = 340.0
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.002, 0.0035, 0.45,
		p * 0.500, 0.34, 0.58,
		p * 1.000, 0.50, 0.48,
		p * 1.189, 0.32, 0.40,
		p * 1.500, 0.22, 0.32
	)
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.002, 0.0020, -0.62,
		p * 2.000, 0.26, 0.28,
		p * 2.400, 0.18, 0.22,
		p * 3.000, 0.13, 0.16,
		p * 4.100, 0.09, 0.11
	)
	# Stereo beating twin partials on R channel for hypnotic cathedral shimmer
	_add_modal4(buf_r, sr, 0.002, 0.004, p * 1.004, 0.22, 0.44, p * 1.193, 0.16, 0.36, p * 2.006, 0.14, 0.26, p * 2.408, 0.09, 0.19)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.020, 2000.0, 2600.0, 1300.0, 2.2, 1, 0.36, 0.001, 0.006, 1501, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 6800.0, 0.65, 0.16)


func _synth_optical_beam() -> AudioStreamWAV:
	# Focusing prism crystalline hum -> shimmering wide stereo harmonic sweep!
	var sr: int = SAMPLE_RATE_WARM
	var buf_l := _alloc_buf(0.34, sr)
	var buf_r := _alloc_buf(0.34, sr)
	_add_glide2(buf_l, sr, 0.000, 0.32, 0.012, 587.3, 987.8, 0.09, 0.46, 0.16, 880.0, 1480.0, 0.10, 0.36, 0.14)
	_add_glide2(buf_r, sr, 0.000, 0.32, 0.012, 589.5, 991.0, 0.09, 0.46, 0.16, 877.2, 1474.5, 0.10, 0.36, 0.14)
	_add_glide2(buf_l, sr, 0.022, 0.28, 0.010, 1318.5, 2093.0, 0.10, 0.26, 0.12, 1760.0, 2960.0, 0.10, 0.15, 0.09)
	_add_glide2(buf_r, sr, 0.022, 0.28, 0.010, 1323.0, 2100.0, 0.10, 0.26, 0.12, 1754.0, 2948.0, 0.10, 0.15, 0.09)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.006, 0.26, 2200.0, 5200.0, 3200.0, 2.5, 1, 0.28, 0.040, 0.090, 1601, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.85, 9600.0, 0.72, 0.15)


func _synth_thermal_wave() -> AudioStreamWAV:
	# Deep whooshing kiln ignition blast + crackling stereo ember hiss!
	var sr: int = SAMPLE_RATE_WARM
	var buf_l := _alloc_buf(0.46, sr)
	var buf_r := _alloc_buf(0.46, sr)
	# Layer 1: Kiln sub-ignition thump
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.24, 0.004, 112.0, 42.0, 0.075, 0.86, 0.095, 220.0, 88.0, 0.055, 0.32, 0.065)
	# Layer 2: Wide billowing flame whoosh
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.004, 0.44, 240.0, 1080.0, 260.0, 1.1, 1, 0.92, 0.048, 0.16, 2701, 0.0, true)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.012, 0.36, 1600.0, 2800.0, 950.0, 1.4, 1, 0.42, 0.032, 0.12, 2705, 0.0, true)
	# Layer 3: 10 crackling ember micro-pops panned wide L/R
	var et: PackedFloat32Array = [0.025, 0.058, 0.094, 0.132, 0.168, 0.210, 0.252, 0.298, 0.340, 0.382]
	var ep: PackedFloat32Array = [-0.7, 0.65, -0.45, 0.80, -0.60, 0.35, -0.75, 0.55, -0.40, 0.70]
	for e in range(10):
		var ef: float = 2800.0 + float((e * 613) % 3200)
		_add_svf_noise_stereo(buf_l, buf_r, sr, et[e], 0.012, ef, ef * 1.1, ef * 0.7, 2.8, 1, 0.44 - float(e) * 0.025, 0.0004, 0.004, 2720 + e * 13, ep[e], false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.90, 9200.0, 0.55, 0.14)


func _synth_camera_shutter_snap() -> AudioStreamWAV:
	# Authentic mechanical 35mm SLR shutter clack (double titanium curtain + mirror spring return!)
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.11, sr)
	var buf_r := _alloc_buf(0.11, sr)
	# Curtain 1 release (t = 0.000s): crisp titanium click + solid camera body thud
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.028, 0.0005, 310.0, 145.0, 0.008, 0.54, 0.010, 0.0, 0.0, 0.01, 0.0, 0.01)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.0, 0.0004, -0.35, 1480.0, 0.56, 0.0055, 2980.0, 0.44, 0.0038, 4920.0, 0.34, 0.0026, 7650.0, 0.18, 0.0018)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.012, 3400.0, 6200.0, 2600.0, 2.0, 1, 0.68, 0.0003, 0.0035, 2801, -0.25, false)
	# Curtain 2 close (t = 0.022s): tighter higher metallic snap
	_add_modal4_stereo(buf_l, buf_r, sr, 0.022, 0.0004, 0.40, 1860.0, 0.52, 0.0048, 3620.0, 0.42, 0.0034, 5840.0, 0.28, 0.0024, 0.0, 0.0, 0.0)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.022, 0.010, 4200.0, 7400.0, 3100.0, 2.2, 1, 0.62, 0.0003, 0.0030, 2802, 0.25, false)
	# Spring mirror return clack (t = 0.058s): crisp mechanical spring settle
	_add_modal4_stereo(buf_l, buf_r, sr, 0.058, 0.0005, 0.18, 1220.0, 0.36, 0.008, 2640.0, 0.24, 0.005, 4380.0, 0.16, 0.0035, 0.0, 0.0, 0.0)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.058, 0.014, 2400.0, 3800.0, 1800.0, 2.0, 1, 0.32, 0.0005, 0.0045, 2803, 0.0, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.90, 17500.0, 0.32, 0.08)


func _synth_rubber_bounce() -> AudioStreamWAV:
	# Elastic sneaker sole bounce thump + subtle rubber tread squeak (Lacelope signature!)
	var sr: int = SAMPLE_RATE_WARM
	var buf_l := _alloc_buf(0.18, sr)
	var buf_r := _alloc_buf(0.18, sr)
	# Upward-then-downward elastic cavity bend
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.14, 0.002, 98.0, 225.0, 0.030, 0.84, 0.048, 225.0, 88.0, 0.055, 0.44, 0.052)
	# Subtle athletic court rubber chirp
	_add_glide2(buf_l, sr, 0.008, 0.055, 0.004, 1720.0, 2480.0, 0.025, 0.22, 0.020, 0.0, 0.0, 0.02, 0.0, 0.02)
	_add_glide2(buf_r, sr, 0.010, 0.055, 0.004, 1745.0, 2515.0, 0.025, 0.22, 0.020, 0.0, 0.0, 0.02, 0.0, 0.02)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.040, 620.0, 420.0, 240.0, 1.2, 0, 0.34, 0.002, 0.015, 2901, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 7200.0, 0.45, 0.11)


func _synth_lamp_ping() -> AudioStreamWAV:
	# Resonant brass frame & emerald glass dome harmonic chime + warm filament hum (Verdelume!)
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.24, sr)
	var buf_r := _alloc_buf(0.24, sr)
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.001, 0.0016, 0.62,
		740.0, 0.48, 0.095,
		1482.5, 0.40, 0.088,
		2226.0, 0.24, 0.068,
		3705.0, 0.12, 0.042
	)
	# Subtle warm 120 Hz study-lamp filament glow
	_add_modal2(buf_l, sr, 0.004, 0.015, 120.0, 0.16, 0.10, 240.0, 0.08, 0.09)
	_add_modal2(buf_r, sr, 0.004, 0.015, 120.4, 0.16, 0.10, 240.8, 0.08, 0.09)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 15000.0, 0.62, 0.14)


# =============================================================================
# Section D: UI, Emergence & Tactical Map Cues (Stereo Refined Studio Cues)
# =============================================================================

func _synth_ui_tap() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.020, sr)
	var buf_r := _alloc_buf(0.020, sr)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.0, 0.0005, 0.28, 1680.0, 0.72, 0.0038, 3140.0, 0.26, 0.0022, 290.0, 0.22, 0.0042, 0.0, 0.0, 0.0)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.78, 12000.0, 0.25, 0.0)


func _synth_ui_tab() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.032, sr)
	var buf_r := _alloc_buf(0.032, sr)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.0, 0.0008, 0.35, 920.0, 0.68, 0.0075, 2535.5, 0.28, 0.0042, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.010, 1500.0, 1950.0, 1100.0, 2.0, 1, 0.22, 0.0008, 0.0035, 3001, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.80, 12500.0, 0.30, 0.0)


func _synth_emergence_distill() -> AudioStreamWAV:
	# Wide stereo warm crystalline Dmaj9 harmonic pad bloom + sub-octave swell
	var sr: int = SAMPLE_RATE_BED
	var buf_l := _alloc_buf(0.84, sr)
	var buf_r := _alloc_buf(0.84, sr)
	var n: int = buf_l.size()
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) / float(sr)

	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var p5: float = 0.0
	var p6: float = 0.0
	var dp0: float = 146.83 * f2l
	var dp1: float = 293.66 * f2l
	var dp2: float = 294.75 * f2l
	var dp3: float = 440.00 * f2l
	var dp4: float = 659.25 * f2l
	var dp5: float = 739.99 * f2l
	var dp6: float = 1174.66 * f2l

	var inv_n: float = 1.0 / float(n)
	var swell: float = 0.0
	var sub_swell: float = 0.0

	for i in range(n):
		if (i & 15) == 0:
			var u: float = float(i) * inv_n
			if u < 0.58:
				swell = 0.5 - 0.5 * cos(PI * (u / 0.58))
			else:
				swell = 0.5 + 0.5 * cos(PI * ((u - 0.58) / 0.42))
			var su: float = clampf((u - 0.08) / 0.38, 0.0, 1.0)
			sub_swell = swell * su * su * (3.0 - 2.0 * su)

		var sub_s: float = lut[int(p0) & LUT_MASK] * 0.34 * sub_swell
		var s1: float = lut[int(p1) & LUT_MASK] * 0.28
		var s2: float = lut[int(p2) & LUT_MASK] * 0.20
		var s3: float = lut[int(p3) & LUT_MASK] * 0.22
		var s4: float = lut[int(p4) & LUT_MASK] * 0.18
		var s5: float = lut[int(p5) & LUT_MASK] * 0.20
		var s6: float = lut[int(p6) & LUT_MASK] * 0.09
		buf_l[i] = sub_s + (s1 + s3 * 1.2 + s4 * 0.7 + s5 * 1.15 + s6 * 0.6) * swell
		buf_r[i] = sub_s + (s2 + s1 * 0.65 + s3 * 0.75 + s4 * 1.25 + s5 * 0.75 + s6 * 1.25) * swell
		p0 += dp0
		p1 += dp1
		p2 += dp2
		p3 += dp3
		p4 += dp4
		p5 += dp5
		p6 += dp6

	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.10, 0.62, 1400.0, 3200.0, 1900.0, 2.2, 1, 0.14, 0.24, 0.24, 3101, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.85, 6800.0, 0.55, 0.12)


func _synth_first_discovery() -> AudioStreamWAV:
	# Radiant stereo Fmaj9 ascending acoustic chime arpeggio (ceramic + borosilicate glass)
	var sr: int = SAMPLE_RATE_WARM
	var buf_l := _alloc_buf(0.62, sr)
	var buf_r := _alloc_buf(0.62, sr)
	var notes: PackedFloat32Array = [349.23, 523.25, 783.99]
	var starts: PackedFloat32Array = [0.002, 0.105, 0.210]
	var amps: PackedFloat32Array = [0.76, 0.84, 0.96]
	var pans: PackedFloat32Array = [-0.45, 0.0, 0.50]

	for idx in range(3):
		var t0: float = starts[idx]
		var f0: float = notes[idx]
		var a0: float = amps[idx]
		_add_modal4_stereo(
			buf_l, buf_r, sr, t0, 0.004, pans[idx],
			f0 * 1.000, a0 * 0.48, 0.22,
			f0 * 2.000, a0 * 0.30, 0.19,
			f0 * 2.756, a0 * 0.14, 0.09,
			f0 * 3.010, a0 * 0.12, 0.13
		)
		_add_svf_noise_stereo(buf_l, buf_r, sr, t0, 0.015, 1750.0, 2200.0, 1200.0, 2.0, 1, a0 * 0.16, 0.0012, 0.0045, 3201 + idx * 11, pans[idx], true)

	_add_modal4_stereo(buf_l, buf_r, sr, 0.225, 0.018, 0.65, 880.0, 0.28, 0.24, 883.0, 0.14, 0.22, 1567.98, 0.11, 0.16, 2093.0, 0.07, 0.12)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 9400.0, 0.65, 0.15)


func _synth_map_pulse() -> AudioStreamWAV:
	# Deep topographic radar sub-pulse + translucent stereo harmonic ping
	var sr: int = SAMPLE_RATE_BED
	var buf_l := _alloc_buf(0.60, sr)
	var buf_r := _alloc_buf(0.60, sr)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.50, 0.014, 96.0, 44.0, 0.14, 0.84, 0.21, 192.0, 88.0, 0.12, 0.26, 0.13)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.004, 0.28, 180.0, 640.0, 210.0, 1.4, 1, 0.24, 0.042, 0.10, 3301, 0.0, true)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.028, 0.003, 0.70, 1760.0, 0.34, 0.22, 1765.5, 0.16, 0.19, 2640.0, 0.20, 0.17, 3520.0, 0.10, 0.12)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 6800.0, 0.60, 0.14)


# =============================================================================
# Section E: Adaptive Stereo Music & City Soundscape Engine (120 BPM Phase-Locked!)
# =============================================================================

## Wrap-around stereo Rhodes electric piano chord (tine shimmer + warm body + stereo autopan!).
func _add_ring_rhodes_chord(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	dur_s: float,
	freqs: PackedFloat32Array,
	amp: float
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var note_count: int = freqs.size()
	if note_count == 0 or n <= 0:
		return

	var base_amp: float = amp / sqrt(float(note_count))
	var atk_r: float = exp(-inv_sr / 0.008)
	var body_dec_r: float = exp(-inv_sr / (dur_s * 0.58))
	var tine_dec_r: float = exp(-inv_sr / 0.068)
	var dp_pan: float = 0.5 * float(LUT_SIZE) * inv_sr # 0.5 Hz lush stereo Rhodes tremolo

	for ni in range(note_count):
		var f: float = freqs[ni]
		# Gentle 18 ms human chord roll from low (left) to high (right)
		var note_start: int = int(round((start_s + float(ni) * 0.018) * sr_f)) % n
		var note_len: int = mini(n, int(round(dur_s * sr_f)))
		var pan_pos: float = lerpf(-0.48, 0.48, float(ni) / float(maxi(1, note_count - 1)))
		var gl_base: float = sqrt(0.5 * (1.0 - pan_pos))
		var gr_base: float = sqrt(0.5 * (1.0 + pan_pos))

		var p_fund: float = 0.0
		var p_h2: float = 0.0
		var p_tine: float = 0.0
		var p_pan: float = float(ni) * 310.0
		var dp_fund: float = f * f2l
		var dp_h2: float = (f * 2.0) * f2l
		var dp_tine: float = (f * 4.01) * f2l # Bell-like Rhodes tine partial

		var env: float = base_amp
		var tine_env: float = base_amp * 0.24
		var atk_env: float = 1.0
		var rel_n: int = mini(512, note_len / 4)
		var rel_start: int = note_len - rel_n
		var inv_rel: float = 1.0 / float(maxi(1, rel_n))

		for j in range(note_len):
			atk_env *= atk_r
			var gate: float = 1.0 - atk_env
			if j >= rel_start:
				gate *= float(note_len - 1 - j) * inv_rel
			var sig: float = (
				lut[int(p_fund) & LUT_MASK] * 0.78 * env
				+ lut[int(p_h2) & LUT_MASK] * 0.18 * env
				+ lut[int(p_tine) & LUT_MASK] * tine_env
			) * gate
			var trem: float = 0.14 * lut[int(p_pan) & LUT_MASK]
			var idx: int = (note_start + j) % n
			buf_l[idx] += sig * (gl_base * (1.0 + trem))
			buf_r[idx] += sig * (gr_base * (1.0 - trem))
			p_fund += dp_fund
			p_h2 += dp_h2
			p_tine += dp_tine
			p_pan += dp_pan
			env *= body_dec_r
			tine_env *= tine_dec_r


## Wrap-around acoustic upright / warm plucked bass note (center-anchored with subtle warmth).
func _add_ring_bass_note(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	dur_s: float,
	freq_hz: float,
	amp: float,
	drive: float = 0.0
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var i0: int = int(round(start_s * sr_f)) % n
	var count: int = mini(n, int(round(dur_s * sr_f)))
	var atk_r: float = exp(-inv_sr / 0.006)
	var dec_r: float = exp(-inv_sr / (dur_s * 0.45))
	var h2_dec_r: float = exp(-inv_sr / (dur_s * 0.24))
	var slide_r: float = exp(-inv_sr / 0.025)

	var f_delta: float = freq_hz * 0.022
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var env: float = amp
	var h2_env: float = amp * (0.34 + drive * 0.28)
	var atk_env: float = 1.0
	var rel_n: int = mini(384, count / 4)
	var rel_start: int = count - rel_n
	var inv_rel: float = 1.0 / float(maxi(1, rel_n))

	for j in range(count):
		atk_env *= atk_r
		var gate: float = 1.0 - atk_env
		if j >= rel_start:
			gate *= float(count - 1 - j) * inv_rel
		var f_cur: float = freq_hz + f_delta
		f_delta *= slide_r
		var s: float = (
			lut[int(p1) & LUT_MASK] * env
			+ lut[int(p2) & LUT_MASK] * h2_env
			+ lut[int(p3) & LUT_MASK] * h2_env * (0.28 + drive * 0.35)
		) * gate
		if drive > 0.05:
			# Soft warm analog tube saturation for driving combat bass
			s = s / (1.0 + absf(s) * drive * 0.55)
		var idx: int = (i0 + j) % n
		buf_l[idx] += s
		buf_r[idx] += s
		p1 += f_cur * f2l
		p2 += f_cur * 2.0 * f2l
		p3 += f_cur * 3.0 * f2l
		env *= dec_r
		h2_env *= h2_dec_r


## Wrap-around plucked marimba / koto note for Tokyo Shibuya groove.
func _add_ring_koto_marimba(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	freq_hz: float,
	amp: float,
	pan: float,
	is_koto: bool
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var dur_s: float = 0.42 if is_koto else 0.30
	var i0: int = int(round(start_s * sr_f)) % n
	var count: int = mini(n, int(round(dur_s * sr_f)))
	var gl: float = sqrt(0.5 * (1.0 - clampf(pan, -0.85, 0.85)))
	var gr: float = sqrt(0.5 * (1.0 + clampf(pan, -0.85, 0.85)))

	var atk_r: float = exp(-inv_sr / (0.0014 if is_koto else 0.0024))
	var d1_r: float = exp(-inv_sr / (0.14 if is_koto else 0.11))
	var d2_r: float = exp(-inv_sr / (0.048 if is_koto else 0.035))
	var ratio2: float = 2.003 if is_koto else 3.98
	var ratio3: float = 3.012 if is_koto else 0.0

	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var dp1: float = freq_hz * f2l
	var dp2: float = (freq_hz * ratio2) * f2l
	var dp3: float = (freq_hz * ratio3) * f2l
	var e1: float = amp * 0.72
	var e2: float = amp * (0.34 if is_koto else 0.26)
	var atk_env: float = 1.0
	var rel_n: int = mini(256, count / 4)
	var rel_start: int = count - rel_n
	var inv_rel: float = 1.0 / float(maxi(1, rel_n))

	for j in range(count):
		atk_env *= atk_r
		var gate: float = 1.0 - atk_env
		if j >= rel_start:
			gate *= float(count - 1 - j) * inv_rel
		var s: float = (
			lut[int(p1) & LUT_MASK] * e1
			+ lut[int(p2) & LUT_MASK] * e2
			+ (lut[int(p3) & LUT_MASK] * e2 * 0.42 if is_koto else 0.0)
		) * gate
		var idx: int = (i0 + j) % n
		buf_l[idx] += s * gl
		buf_r[idx] += s * gr
		p1 += dp1
		p2 += dp2
		p3 += dp3
		e1 *= d1_r
		e2 *= d2_r


## Wrap-around soft brushed snare / hi-hat / shaker pulse for grooves.
func _add_ring_perc_noise(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	dur_s: float,
	fc_hz: float,
	q_val: float,
	mode: int,
	amp: float,
	atk_s: float,
	dec_s: float,
	pan: float,
	seed_val: int
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var i0: int = int(round(start_s * sr_f)) % n
	var count: int = mini(n, int(round(dur_s * sr_f)))
	if count <= 2:
		return

	var gl: float = sqrt(0.5 * (1.0 - clampf(pan, -0.85, 0.85)))
	var gr: float = sqrt(0.5 * (1.0 + clampf(pan, -0.85, 0.85)))
	var rng: int = (seed_val & 0x7FFFFFFF) | 1
	var k: float = maxf(0.18, 1.0 / clampf(q_val, 0.5, 6.0))
	var g: float = tan(PI * clampf(fc_hz, 80.0, sr_f * 0.42) * inv_sr)
	var a1: float = 1.0 / (1.0 + g * (g + k))
	var a2: float = g * a1
	var a3: float = g * a2
	var ic1: float = 0.0
	var ic2: float = 0.0

	var atk_n: int = maxi(1, int(round(atk_s * sr_f)))
	var inv_atk: float = 1.0 / float(atk_n)
	var dec_r: float = exp(-inv_sr / maxf(0.003, dec_s))
	var rel_n: int = mini(96, count / 4)
	var rel_start: int = count - rel_n
	var inv_rel: float = 1.0 / float(maxi(1, rel_n))
	var env: float = 1.0

	for j in range(count):
		rng = (rng * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(rng) * INV_LCG_HALF - 1.0
		var v3: float = w - ic2
		var v1: float = a1 * ic1 + a2 * v3
		var v2: float = ic2 + a2 * ic1 + a3 * v3
		ic1 = 2.0 * v1 - ic1
		ic2 = 2.0 * v2 - ic2
		var out_v: float = v2 if mode == 0 else ((v1 * k) if mode == 1 else (w - k * v1 - v2))
		var ge: float = env * (float(j) * inv_atk if j < atk_n else 1.0)
		if j >= atk_n:
			env *= dec_r
		if j >= rel_start:
			ge *= float(count - 1 - j) * inv_rel
		var idx: int = (i0 + j) % n
		buf_l[idx] += out_v * amp * ge * gl
		buf_r[idx] += out_v * amp * ge * gr


## Wrap-around punchy modern studio kick drum (sub drop + crisp beater click).
func _add_ring_kick(buf_l: PackedFloat32Array, buf_r: PackedFloat32Array, sr: int, start_s: float, amp: float) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var i0: int = int(round(start_s * sr_f)) % n
	var count: int = mini(n, int(round(0.22 * sr_f)))
	var g_r: float = exp(-inv_sr / 0.026)
	var d_r: float = exp(-inv_sr / 0.072)
	var atk_r: float = exp(-inv_sr / 0.0012)
	var fd: float = 132.0 - 48.0
	var p: float = 0.0
	var env: float = amp
	var atk_env: float = 1.0
	var rel_n: int = mini(256, count / 4)
	var rel_start: int = count - rel_n
	var inv_rel: float = 1.0 / float(maxi(1, rel_n))
	for j in range(count):
		atk_env *= atk_r
		var gate: float = 1.0 - atk_env
		if j >= rel_start:
			gate *= float(count - 1 - j) * inv_rel
		var s: float = lut[int(p) & LUT_MASK] * env * gate
		var idx: int = (i0 + j) % n
		buf_l[idx] += s
		buf_r[idx] += s
		p += (48.0 + fd) * f2l
		fd *= g_r
		env *= d_r
	_add_ring_perc_noise(buf_l, buf_r, sr, start_s, 0.014, 2400.0, 1.4, 1, amp * 0.28, 0.0004, 0.004, 0.0, 7101)


## NYC Exploration Stem (8.000 s @ 120 BPM, 22.05 kHz Stereo):
## Warm Greenwich Village lo-fi upright bass + muted Fender Rhodes (CMaj9 -> Am9 -> FMaj9 -> G13) + soft brushed snare!
func _synth_music_nyc_explore() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_WARM
	var n: int = int(round(MUSIC_LOOP_DURATION_S * float(sr)))
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)

	# 4-bar chord progression: CMaj9 -> Am9 -> FMaj9 -> G13
	var chords: Array[PackedFloat32Array] = [
		PackedFloat32Array([261.63, 329.63, 392.00, 493.88, 587.33]), # CMaj9
		PackedFloat32Array([220.00, 329.63, 392.00, 493.88, 523.25]), # Am9
		PackedFloat32Array([174.61, 261.63, 329.63, 392.00, 440.00]), # FMaj9
		PackedFloat32Array([196.00, 293.66, 349.23, 440.00, 659.25]), # G13
	]
	var bass_roots: PackedFloat32Array = [65.41, 55.00, 87.31, 98.00] # C2, A1, F2, G2
	var bass_walk: PackedFloat32Array = [73.42, 65.41, 98.00, 110.00] # Passing fifths/walkups

	for bar in range(4):
		var bar_t: float = float(bar) * 2.0
		# Soft Rhodes main chord on beat 1 + gentle syncopated comp on the "and" of beat 3
		_add_ring_rhodes_chord(buf_l, buf_r, sr, bar_t + 0.00, 1.55, chords[bar], 0.44)
		_add_ring_rhodes_chord(buf_l, buf_r, sr, bar_t + 1.25, 0.85, chords[bar], 0.24)

		# Warm upright bass syncopated jazz-walk groove
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 0.00, 0.72, bass_roots[bar], 0.48, 0.0)
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 0.75, 0.58, bass_roots[bar] * 1.5, 0.34, 0.0)
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 1.50, 0.46, bass_walk[bar], 0.36, 0.0)

		# Soft brushed jazz snare on beats 2 & 4 + delicate swung park shaker
		_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 0.50, 0.14, 2400.0, 1.1, 1, 0.14, 0.012, 0.055, -0.25, 5100 + bar * 7)
		_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 1.50, 0.16, 2200.0, 1.1, 1, 0.16, 0.014, 0.062, 0.25, 5150 + bar * 7)
		for e8 in range(8):
			var swing: float = 0.032 if (e8 & 1) == 1 else 0.0
			var sh_amp: float = 0.065 if (e8 & 1) == 0 else 0.042
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + float(e8) * 0.25 + swing, 0.045, 6200.0, 1.8, 2, sh_amp, 0.003, 0.016, 0.32 if (e8 & 1) == 0 else -0.28, 5200 + bar * 19 + e8)

	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.80, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, n)


## Tokyo Shibuya Exploration Stem (8.000 s @ 120 BPM, 22.05 kHz Stereo):
## Crisp pentatonic marimba/koto plucks + airy warm synth pad + subtle Shibuya urban pulse!
func _synth_music_tokyo_explore() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_WARM
	var n: int = int(round(MUSIC_LOOP_DURATION_S * float(sr)))
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)

	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) / float(sr)

	# Layer 1: Airy warm stereo synth pad breathing smoothly across CMaj9 -> Am9 -> FMaj9 -> G13
	var pad_roots: PackedFloat32Array = [261.63, 220.00, 174.61, 196.00]
	var pad_fifths: PackedFloat32Array = [392.00, 329.63, 261.63, 293.66]
	var pad_ninths: PackedFloat32Array = [587.33, 493.88, 392.00, 440.00]
	var bar_n: int = n / 4
	for bar in range(4):
		var start_i: int = bar * bar_n
		var f1: float = pad_roots[bar]
		var f2: float = pad_fifths[bar]
		var f3: float = pad_ninths[bar]
		var p1l: float = 0.0
		var p1r: float = 0.0
		var p2l: float = 0.0
		var p2r: float = 0.0
		var p3: float = 0.0
		var dp1l: float = f1 * f2l
		var dp1r: float = (f1 * 1.003) * f2l
		var dp2l: float = (f2 * 0.997) * f2l
		var dp2r: float = f2 * f2l
		var dp3: float = f3 * f2l
		var inv_bn: float = 1.0 / float(bar_n)
		var edge_n: int = mini(512, bar_n / 8)
		var edge_end: int = bar_n - edge_n
		var inv_edge: float = 1.0 / float(maxi(1, edge_n))
		for j in range(bar_n):
			var u: float = float(j) * inv_bn
			var env: float = sin(u * PI) # Smooth breathing swell per bar
			var edge_gate: float = 1.0
			if j < edge_n:
				edge_gate = float(j) * inv_edge
			elif j >= edge_end:
				edge_gate = float(bar_n - 1 - j) * inv_edge
			var g: float = (0.28 + 0.72 * env) * 0.19 * edge_gate
			var s3: float = lut[int(p3) & LUT_MASK] * 0.45
			buf_l[start_i + j] += (lut[int(p1l) & LUT_MASK] * 0.65 + lut[int(p2l) & LUT_MASK] * 0.55 + s3) * g
			buf_r[start_i + j] += (lut[int(p1r) & LUT_MASK] * 0.65 + lut[int(p2r) & LUT_MASK] * 0.55 + s3) * g
			p1l += dp1l
			p1r += dp1r
			p2l += dp2l
			p2r += dp2r
			p3 += dp3

	# Layer 2: Crisp C-major pentatonic marimba & koto call-and-response plucks!
	var pent_m: PackedFloat32Array = [523.25, 587.33, 659.25, 783.99, 880.00, 1046.50] # C5 D5 E5 G5 A5 C6
	var bass_roots: PackedFloat32Array = [65.41, 55.00, 87.31, 98.00]
	var mel_idx: PackedInt32Array = [0, 2, 3, 4, 2, 3, 5, 4, 3, 2, 1, 3, 4, 5, 3, 2]
	for bar in range(4):
		var bar_t: float = float(bar) * 2.0
		# Warm airy sub-pulse
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 0.0, 0.85, bass_roots[bar], 0.38, 0.0)
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 1.0, 0.75, bass_roots[bar] * 2.0, 0.22, 0.0)

		# Syncopated marimba + sparkling koto stereo plucks
		var pat_times: PackedFloat32Array = [0.00, 0.375, 0.75, 1.00, 1.375, 1.625]
		for pi in range(pat_times.size()):
			var m_i: int = mel_idx[(bar * 4 + pi) % mel_idx.size()]
			var is_koto_hit: bool = (pi == 1 or pi == 4 or pi == 5)
			var pan_v: float = -0.52 if (pi & 1) == 0 else 0.55
			_add_ring_koto_marimba(buf_l, buf_r, sr, bar_t + pat_times[pi], pent_m[m_i], 0.34 if is_koto_hit else 0.38, pan_v, is_koto_hit)

		# Delicate Shibuya urban wooden pulse clicks
		for s16 in range(8):
			if s16 == 0 or s16 == 3 or s16 == 6:
				_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + float(s16) * 0.25, 0.024, 3100.0, 3.2, 1, 0.09, 0.0006, 0.007, 0.35 if s16 == 3 else -0.35, 6100 + bar * 13 + s16)

	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.80, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, n)


## Wrap-around fingerpicked cozy acoustic guitar note (woody warmth + gentle string pluck!).
func _add_ring_acoustic_guitar(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	freq_hz: float,
	amp: float,
	pan: float,
	dur_s: float = 0.62
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var i0: int = int(round(start_s * sr_f)) % n
	var count: int = mini(n, int(round(dur_s * sr_f)))
	if count <= 4:
		return

	var gl: float = sqrt(0.5 * (1.0 - clampf(pan, -0.82, 0.82)))
	var gr: float = sqrt(0.5 * (1.0 + clampf(pan, -0.82, 0.82)))
	var atk_r: float = exp(-inv_sr / 0.0028)
	var d1_r: float = exp(-inv_sr / 0.25)
	var d2_r: float = exp(-inv_sr / 0.14)
	var d3_r: float = exp(-inv_sr / 0.072)
	var d4_r: float = exp(-inv_sr / 0.032)

	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var dp1: float = freq_hz * f2l
	var dp2: float = (freq_hz * 2.001) * f2l
	var dp3: float = (freq_hz * 3.004) * f2l
	var dp4: float = (freq_hz * 4.010) * f2l

	var e1: float = amp * 0.68
	var e2: float = amp * 0.34
	var e3: float = amp * 0.17
	var e4: float = amp * 0.08
	var atk_env: float = 1.0
	var rel_n: int = mini(384, count / 4)
	var rel_start: int = count - rel_n
	var inv_rel: float = 1.0 / float(maxi(1, rel_n))

	for j in range(count):
		atk_env *= atk_r
		var gate: float = 1.0 - atk_env
		if j >= rel_start:
			gate *= float(count - 1 - j) * inv_rel
		var s: float = (
			lut[int(p1) & LUT_MASK] * e1
			+ lut[int(p2) & LUT_MASK] * e2
			+ lut[int(p3) & LUT_MASK] * e3
			+ lut[int(p4) & LUT_MASK] * e4
		) * gate
		var idx: int = (i0 + j) % n
		buf_l[idx] += s * gl
		buf_r[idx] += s * gr
		p1 += dp1
		p2 += dp2
		p3 += dp3
		p4 += dp4
		e1 *= d1_r
		e2 *= d2_r
		e3 *= d3_r
		e4 *= d4_r


## Wrap-around delicate bell-like celesta note for London Soho upper melody!
func _add_ring_celesta_note(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	freq_hz: float,
	amp: float,
	pan: float,
	dur_s: float = 0.72
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var i0: int = int(round(start_s * sr_f)) % n
	var count: int = mini(n, int(round(dur_s * sr_f)))
	if count <= 4:
		return

	var gl: float = sqrt(0.5 * (1.0 - clampf(pan, -0.82, 0.82)))
	var gr: float = sqrt(0.5 * (1.0 + clampf(pan, -0.82, 0.82)))
	var atk_r: float = exp(-inv_sr / 0.0020)
	var d1_r: float = exp(-inv_sr / 0.24)
	var d2_r: float = exp(-inv_sr / 0.11)
	var d3_r: float = exp(-inv_sr / 0.045)

	var p1l: float = 0.0
	var p1r: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var dp1l: float = freq_hz * f2l
	var dp1r: float = (freq_hz * 1.0018) * f2l
	var dp2: float = (freq_hz * 2.000) * f2l
	var dp3: float = minf(freq_hz * 3.992, sr_f * 0.44) * f2l

	var e1: float = amp * 0.72
	var e2: float = amp * 0.24
	var e3: float = amp * 0.14
	var atk_env: float = 1.0
	var rel_n: int = mini(384, count / 4)
	var rel_start: int = count - rel_n
	var inv_rel: float = 1.0 / float(maxi(1, rel_n))

	for j in range(count):
		atk_env *= atk_r
		var gate: float = 1.0 - atk_env
		if j >= rel_start:
			gate *= float(count - 1 - j) * inv_rel
		var hi_m: float = lut[int(p2) & LUT_MASK] * e2 + lut[int(p3) & LUT_MASK] * e3
		var sl: float = (lut[int(p1l) & LUT_MASK] * e1 + hi_m) * gate
		var sr_v: float = (lut[int(p1r) & LUT_MASK] * e1 + hi_m) * gate
		var idx: int = (i0 + j) % n
		buf_l[idx] += sl * gl
		buf_r[idx] += sr_v * gr
		p1l += dp1l
		p1r += dp1r
		p2 += dp2
		p3 += dp3
		e1 *= d1_r
		e2 *= d2_r
		e3 *= d3_r


## London Soho Exploration Stem (8.000 s @ 120 BPM, 32 kHz Stereo - 3rd Global City!):
## Cozy warm fingerpicked acoustic guitar arpeggios + bell-like celesta upper melody +
## warm upright bass + subtle stereo London rain-shimmer texture (phase-locked with music_combat_layer!).
func _synth_music_london_explore() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_VOICE # 32,000 Hz stereo HD!
	var n: int = int(round(MUSIC_LOOP_DURATION_S * float(sr))) # Exact 256,000 samples (8.000 s)
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)

	# Exact 4-bar 120 BPM harmonic lock with NYC, Tokyo & music_combat_layer: CMaj9 -> Am9 -> FMaj9 -> G13
	var gtr_arps: Array[PackedFloat32Array] = [
		PackedFloat32Array([130.81, 196.00, 246.94, 293.66, 329.63, 293.66, 246.94, 196.00]), # CMaj9
		PackedFloat32Array([110.00, 164.81, 220.00, 246.94, 329.63, 246.94, 220.00, 164.81]), # Am9
		PackedFloat32Array([174.61, 220.00, 261.63, 329.63, 392.00, 329.63, 261.63, 220.00]), # FMaj9
		PackedFloat32Array([196.00, 246.94, 293.66, 349.23, 440.00, 349.23, 293.66, 246.94]), # G13
	]
	var bass_roots: PackedFloat32Array = [65.41, 55.00, 87.31, 98.00]
	var bass_fifths: PackedFloat32Array = [98.00, 82.41, 130.81, 110.00]
	var celesta_mel: Array[PackedFloat32Array] = [
		PackedFloat32Array([659.25, 783.99, 987.77, 1174.66]), # Bar 1: E5 G5 B5 D6
		PackedFloat32Array([1046.50, 987.77, 783.99, 659.25]), # Bar 2: C6 B5 G5 E5
		PackedFloat32Array([880.00, 1046.50, 1174.66, 987.77]), # Bar 3: A5 C6 D6 B5
		PackedFloat32Array([880.00, 783.99, 659.25, 783.99]),  # Bar 4: A5 G5 E5 G5
	]
	var cel_times: PackedFloat32Array = [0.00, 0.50, 1.125, 1.50]

	for bar in range(4):
		var bar_t: float = float(bar) * 2.0
		var arp: PackedFloat32Array = gtr_arps[bar]

		# 1. Cozy fingerpicked acoustic guitar 8th-note arpeggios panning subtly across strings
		for s8 in range(8):
			var pan_g: float = lerpf(-0.42, 0.42, float(s8 % 5) / 4.0)
			var amp_g: float = 0.34 if (s8 == 0 or s8 == 4) else 0.25
			_add_ring_acoustic_guitar(buf_l, buf_r, sr, bar_t + float(s8) * 0.25, arp[s8], amp_g, pan_g, 0.64)

		# 2. Warm upright bass pulse locked on beats 1, "and" of 2, and beat 4
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 0.00, 0.78, bass_roots[bar], 0.46, 0.0)
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 0.75, 0.58, bass_fifths[bar], 0.32, 0.0)
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 1.50, 0.48, bass_roots[bar] * 1.122, 0.30, 0.0)

		# 3. Bell-like celesta upper melody twinkling above the guitar
		var cm: PackedFloat32Array = celesta_mel[bar]
		for ci in range(4):
			var pan_c: float = 0.46 if (ci & 1) == 0 else -0.44
			_add_ring_celesta_note(buf_l, buf_r, sr, bar_t + cel_times[ci], cm[ci], 0.24, pan_c, 0.72)

		# 4. Gentle brushed coffeehouse snare tick on beats 2 & 4
		_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 0.50, 0.10, 2600.0, 1.2, 1, 0.085, 0.010, 0.042, -0.22, 8100 + bar * 9)
		_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 1.50, 0.11, 2400.0, 1.2, 1, 0.095, 0.012, 0.046, 0.22, 8150 + bar * 9)

	# 5. Subtle stereo London rain-shimmer texture (seamless loop-safe gentle drizzle!)
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var rng_l: int = 404917
	var rng_r: int = 808313
	var hp_l: float = 0.0
	var hp_r: float = 0.0
	var lp_l: float = 0.0
	var lp_r: float = 0.0
	var alpha_hp: float = 1.0 - exp(-TAU * 1850.0 * inv_sr)
	var alpha_lp: float = 1.0 - exp(-TAU * 5800.0 * inv_sr)
	var lut: PackedFloat32Array = _sin_lut
	var lfo_s: float = float(LUT_SIZE) / float(n)
	for i in range(n):
		rng_l = (rng_l * 1664525 + 1013904223) & 0x7FFFFFFF
		rng_r = (rng_r * 1664525 + 1013904223) & 0x7FFFFFFF
		var wl: float = float(rng_l) * INV_LCG_HALF - 1.0
		var wr: float = float(rng_r) * INV_LCG_HALF - 1.0
		lp_l += alpha_lp * (wl - lp_l)
		hp_l += alpha_hp * (lp_l - hp_l)
		lp_r += alpha_lp * (wr - lp_r)
		hp_r += alpha_hp * (lp_r - hp_r)
		var swell_l: float = 0.82 + 0.18 * lut[int(float(i) * lfo_s) & LUT_MASK]
		var swell_r: float = 0.82 + 0.18 * lut[(int(float(i) * lfo_s) + 1024) & LUT_MASK]
		buf_l[i] += (lp_l - hp_l) * 0.048 * swell_l
		buf_r[i] += (lp_r - hp_r) * 0.048 * swell_r

	# Tiny tasteful raindrop micro-glints panned across the stereo field
	for d in range(12):
		var dt_s: float = float(d) * (MUSIC_LOOP_DURATION_S / 12.0) + 0.18
		var df_hz: float = 2200.0 + float((d * 487) % 1800)
		var dp: float = -0.65 if (d & 1) == 0 else 0.65
		_add_ring_celesta_note(buf_l, buf_r, sr, dt_s, df_hz, 0.022, dp, 0.08)

	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.80, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, n)


## Seamlessly crossfaded cozy London Soho rain-shimmer & warm cobblestone street ambience.
func _synth_london_soho_ambience() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_BED
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var loop_samples: int = int(round(2.00 * sr_f))
	var xfade_samples: int = int(round(0.35 * sr_f))
	var warmup_samples: int = 512
	var total_raw: int = warmup_samples + loop_samples + xfade_samples

	var raw_l := PackedFloat32Array()
	var raw_r := PackedFloat32Array()
	raw_l.resize(loop_samples + xfade_samples)
	raw_r.resize(loop_samples + xfade_samples)

	var rng_l: int = 551123
	var rng_r: int = 992237
	var lp_warm_l: float = 0.0
	var lp_warm_r: float = 0.0
	var hp_rain_l: float = 0.0
	var hp_rain_r: float = 0.0
	var lp_rain_l: float = 0.0
	var lp_rain_r: float = 0.0
	var alpha_warm: float = 1.0 - exp(-TAU * 240.0 * inv_sr)
	var alpha_rhp: float = 1.0 - exp(-TAU * 1450.0 * inv_sr)
	var alpha_rlp: float = 1.0 - exp(-TAU * 5200.0 * inv_sr)
	var lut: PackedFloat32Array = _sin_lut
	var lfo_s: float = float(LUT_SIZE) / float(loop_samples)

	for idx in range(total_raw):
		var sp: int = idx - warmup_samples
		rng_l = (rng_l * 1664525 + 1013904223) & 0x7FFFFFFF
		rng_r = (rng_r * 1664525 + 1013904223) & 0x7FFFFFFF
		var wl: float = float(rng_l) * INV_LCG_HALF - 1.0
		var wr: float = float(rng_r) * INV_LCG_HALF - 1.0
		lp_warm_l += alpha_warm * (wl - lp_warm_l)
		lp_warm_r += alpha_warm * (wr - lp_warm_r)
		lp_rain_l += alpha_rlp * (wl - lp_rain_l)
		hp_rain_l += alpha_rhp * (lp_rain_l - hp_rain_l)
		lp_rain_r += alpha_rlp * (wr - lp_rain_r)
		hp_rain_r += alpha_rhp * (lp_rain_r - hp_rain_r)
		if sp >= 0:
			var ml: float = 0.84 + 0.16 * lut[int(float(sp) * lfo_s) & LUT_MASK]
			var mr: float = 0.84 + 0.16 * lut[(int(float(sp) * lfo_s) + 1024) & LUT_MASK]
			raw_l[sp] = lp_warm_l * 0.44 + (lp_rain_l - hp_rain_l) * 0.38 * ml
			raw_r[sp] = lp_warm_r * 0.44 + (lp_rain_r - hp_rain_r) * 0.38 * mr

	var out_l := PackedFloat32Array()
	var out_r := PackedFloat32Array()
	out_l.resize(loop_samples)
	out_r.resize(loop_samples)
	var inv_xf: float = 1.0 / float(xfade_samples)
	for i in range(xfade_samples):
		var t: float = float(i) * inv_xf
		var w_in: float = sin(t * PI * 0.5)
		var w_out: float = cos(t * PI * 0.5)
		out_l[i] = raw_l[i] * w_in + raw_l[loop_samples + i] * w_out
		out_r[i] = raw_r[i] * w_in + raw_r[loop_samples + i] * w_out
	for i in range(xfade_samples, loop_samples):
		out_l[i] = raw_l[i]
		out_r[i] = raw_r[i]

	return _finalize_stereo_wav(out_l, out_r, sr, 0.72, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, loop_samples)


## Adaptive Combat Percussion & Bass Layer (8.000 s @ 120 BPM, 22.05 kHz Stereo):
## Sample-accurate phase-lock with BOTH NYC and Tokyo exploration stems!
func _synth_music_combat_layer() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_WARM
	var n: int = int(round(MUSIC_LOOP_DURATION_S * float(sr)))
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)

	var bass_roots: PackedFloat32Array = [65.41, 55.00, 87.31, 98.00] # Exact C2 -> A1 -> F2 -> G2 lock!
	var stab_chords: Array[PackedFloat32Array] = [
		PackedFloat32Array([261.63, 392.00, 493.88]),
		PackedFloat32Array([220.00, 329.63, 493.88]),
		PackedFloat32Array([174.61, 261.63, 392.00]),
		PackedFloat32Array([196.00, 293.66, 440.00]),
	]

	for bar in range(4):
		var bar_t: float = float(bar) * 2.0
		var root_f: float = bass_roots[bar]

		# 1. Punchy modern action kick pattern (beats 1, "and" of 2, beat 3, syncopated 16th pickup!)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 0.000, 0.72)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 0.750, 0.62)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 1.000, 0.68)
		if bar == 1 or bar == 3:
			_add_ring_kick(buf_l, buf_r, sr, bar_t + 1.750, 0.58)

		# 2. Crisp tight snare + clap on beats 2 & 4 + energetic ghost hits
		for sn_t in [0.500, 1.500]:
			_add_ring_bass_note(buf_l, buf_r, sr, bar_t + sn_t, 0.08, 195.0, 0.34, 0.4)
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + sn_t, 0.13, 2100.0, 1.3, 1, 0.48, 0.0008, 0.044, -0.18, 7200 + bar * 11)
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + sn_t + 0.006, 0.11, 3400.0, 1.5, 1, 0.32, 0.001, 0.036, 0.22, 7250 + bar * 11)
		# Ghost snare on "a" of beat 2 & bar-4 fill
		_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 0.875, 0.06, 2600.0, 1.6, 1, 0.16, 0.001, 0.020, 0.15, 7300 + bar)
		if bar == 3:
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 1.625, 0.07, 2300.0, 1.4, 1, 0.26, 0.001, 0.024, -0.25, 7310)
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 1.750, 0.08, 2500.0, 1.3, 1, 0.34, 0.001, 0.028, 0.0, 7311)
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 1.875, 0.09, 2800.0, 1.2, 1, 0.42, 0.001, 0.032, 0.25, 7312)

		# 3. Driving 16th-note stereo hi-hat pulse
		for h16 in range(16):
			var ht: float = bar_t + float(h16) * 0.125
			var is_off: bool = (h16 % 4) == 2
			var h_amp: float = 0.20 if is_off else (0.14 if (h16 & 1) == 0 else 0.08)
			var h_dec: float = 0.042 if is_off else 0.015
			_add_ring_perc_noise(buf_l, buf_r, sr, ht, h_dec * 3.0, 6800.0, 1.6, 2, h_amp, 0.0005, h_dec, 0.32 if (h16 & 1) == 0 else -0.32, 7400 + bar * 31 + h16)

		# 4. Driving octaving 8th-note analog-saturated bass pulse!
		for b8 in range(8):
			var bt: float = bar_t + float(b8) * 0.25
			var f_b: float = root_f * (2.0 if (b8 & 1) == 1 else 1.0)
			var b_amp: float = 0.44 if (b8 & 1) == 0 else 0.30
			_add_ring_bass_note(buf_l, buf_r, sr, bt, 0.20, f_b, b_amp, 0.85)

		# 5. Energetic rhythmic offbeat staccato chord stabs!
		_add_ring_rhodes_chord(buf_l, buf_r, sr, bar_t + 0.375, 0.22, stab_chords[bar], 0.26)
		_add_ring_rhodes_chord(buf_l, buf_r, sr, bar_t + 1.125, 0.22, stab_chords[bar], 0.24)

	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, n)


## Seamlessly crossfaded stereo urban ambience bed (NYC Greenwich Village vs Tokyo Shibuya).
func _synth_city_ambience(is_tokyo: bool) -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_BED
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var loop_samples: int = int(round(2.00 * sr_f))
	var xfade_samples: int = int(round(0.35 * sr_f))
	var warmup_samples: int = 512
	var total_raw: int = warmup_samples + loop_samples + xfade_samples

	var raw_l := PackedFloat32Array()
	var raw_r := PackedFloat32Array()
	raw_l.resize(loop_samples + xfade_samples)
	raw_r.resize(loop_samples + xfade_samples)

	var rng_l: int = 942173 if not is_tokyo else 618033
	var rng_r: int = 314159 if not is_tokyo else 271828
	var b0l: float = 0.0
	var b1l: float = 0.0
	var b2l: float = 0.0
	var b0r: float = 0.0
	var b1r: float = 0.0
	var b2r: float = 0.0

	var bed_fc: float = 280.0 if is_tokyo else 225.0
	var alpha_bed: float = 1.0 - exp(-TAU * bed_fc * inv_sr)
	var alpha_sub: float = 1.0 - exp(-TAU * 65.0 * inv_sr)
	var bed1l: float = 0.0
	var bed2l: float = 0.0
	var sub_l: float = 0.0
	var bed1r: float = 0.0
	var bed2r: float = 0.0
	var sub_r: float = 0.0

	var brz_base: float = 920.0 if is_tokyo else 680.0
	var k_brz: float = 0.88
	var g_brz: float = tan(PI * brz_base * inv_sr)
	var a1_brz: float = 1.0 / (1.0 + g_brz * (g_brz + k_brz))
	var a2_brz: float = g_brz * a1_brz
	var a3_brz: float = g_brz * a2_brz
	var ic1l: float = 0.0
	var ic2l: float = 0.0
	var ic1r: float = 0.0
	var ic2r: float = 0.0

	var alpha_air: float = 1.0 - exp(-TAU * (2400.0 if is_tokyo else 1850.0) * inv_sr)
	var air_l: float = 0.0
	var air_r: float = 0.0

	var lut: PackedFloat32Array = _sin_lut
	var lfo_scale: float = float(LUT_SIZE) / float(loop_samples)
	var lfo_l: float = 0.85
	var lfo_r: float = 0.85

	for idx in range(total_raw):
		var sp: int = idx - warmup_samples
		if sp >= 0 and (sp & 63) == 0:
			var lfo_v: float = lut[int(float(sp) * lfo_scale) & LUT_MASK]
			var lfo_q: float = lut[(int(float(sp) * lfo_scale) + 1024) & LUT_MASK]
			lfo_l = 0.84 + 0.16 * lfo_v
			lfo_r = 0.84 + 0.16 * lfo_q
			var fc_brz: float = brz_base + 140.0 * lfo_v
			g_brz = tan(PI * fc_brz * inv_sr)
			a1_brz = 1.0 / (1.0 + g_brz * (g_brz + k_brz))
			a2_brz = g_brz * a1_brz
			a3_brz = g_brz * a2_brz

		rng_l = (rng_l * 1664525 + 1013904223) & 0x7FFFFFFF
		var wl: float = float(rng_l) * INV_LCG_HALF - 1.0
		b0l = 0.99765 * b0l + wl * 0.0990460
		b1l = 0.96300 * b1l + wl * 0.2965164
		b2l = 0.57000 * b2l + wl * 1.0526913
		var pl: float = (b0l + b1l + b2l + wl * 0.1848) * 0.24

		rng_r = (rng_r * 1664525 + 1013904223) & 0x7FFFFFFF
		var wr: float = float(rng_r) * INV_LCG_HALF - 1.0
		b0r = 0.99765 * b0r + wr * 0.0990460
		b1r = 0.96300 * b1r + wr * 0.2965164
		b2r = 0.57000 * b2r + wr * 1.0526913
		var pr: float = (b0r + b1r + b2r + wr * 0.1848) * 0.24

		bed1l += alpha_bed * (pl - bed1l)
		bed2l += alpha_bed * (bed1l - bed2l)
		sub_l += alpha_sub * (bed2l - sub_l)

		bed1r += alpha_bed * (pr - bed1r)
		bed2r += alpha_bed * (bed1r - bed2r)
		sub_r += alpha_sub * (bed2r - sub_r)

		var v3l: float = pl - ic2l
		var v1l: float = a1_brz * ic1l + a2_brz * v3l
		var v2l: float = ic2l + a2_brz * ic1l + a3_brz * v3l
		ic1l = 2.0 * v1l - ic1l
		ic2l = 2.0 * v2l - ic2l

		var v3r: float = pr - ic2r
		var v1r: float = a1_brz * ic1r + a2_brz * v3r
		var v2r: float = ic2r + a2_brz * ic1r + a3_brz * v3r
		ic1r = 2.0 * v1r - ic1r
		ic2r = 2.0 * v2r - ic2r

		air_l += alpha_air * (pl - air_l)
		air_r += alpha_air * (pr - air_r)

		if sp >= 0:
			var air_w: float = 0.11 if is_tokyo else 0.06
			raw_l[sp] = (bed2l - sub_l) * 0.54 + (v1l * k_brz) * 0.36 * lfo_l + (air_l - bed2l) * air_w
			raw_r[sp] = (bed2r - sub_r) * 0.54 + (v1r * k_brz) * 0.36 * lfo_r + (air_r - bed2r) * air_w

	var out_l := PackedFloat32Array()
	var out_r := PackedFloat32Array()
	out_l.resize(loop_samples)
	out_r.resize(loop_samples)
	var inv_xf: float = 1.0 / float(xfade_samples)
	for i in range(xfade_samples):
		var t: float = float(i) * inv_xf
		var w_in: float = sin(t * PI * 0.5)
		var w_out: float = cos(t * PI * 0.5)
		out_l[i] = raw_l[i] * w_in + raw_l[loop_samples + i] * w_out
		out_r[i] = raw_r[i] * w_in + raw_r[loop_samples + i] * w_out
	for i in range(xfade_samples, loop_samples):
		out_l[i] = raw_l[i]
		out_r[i] = raw_r[i]

	return _finalize_stereo_wav(out_l, out_r, sr, 0.72, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, loop_samples)


# =============================================================================
# Section F: Seoul Hongdae Groove, Co-Op Boss Raid Fanfares,
#            Leica Mechanical Shutter & 5 Material-Specific Impact Resonance Layers
# =============================================================================

## Wrap-around Korean Gayageum silk-string pentatonic pluck with characteristic subtle nonghyeon pitch ornament!
func _add_ring_gayageum_pluck(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	freq_hz: float,
	amp: float,
	pan: float,
	dur_s: float = 0.68,
	vibrato_depth: float = 0.011
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var i0: int = int(round(start_s * sr_f)) % n
	var count: int = mini(n, int(round(dur_s * sr_f)))
	if count <= 8:
		return

	var gl: float = sqrt(0.5 * (1.0 - clampf(pan, -0.84, 0.84)))
	var gr: float = sqrt(0.5 * (1.0 + clampf(pan, -0.84, 0.84)))
	var atk_r: float = exp(-inv_sr / 0.0022)
	var d1_r: float = exp(-inv_sr / 0.28)
	var d2_r: float = exp(-inv_sr / 0.16)
	var d3_r: float = exp(-inv_sr / 0.088)
	var d5_r: float = exp(-inv_sr / 0.036)
	var bend_r: float = exp(-inv_sr / 0.038)

	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p5: float = 0.0
	var p_vib: float = 0.0
	var dp_vib: float = 5.4 * f2l # Expressive 5.4 Hz silk-string nonghyeon shimmer
	var bend_delta: float = freq_hz * 0.028 # Initial plucked silk string pitch-stretch

	var e1: float = amp * 0.66
	var e2: float = amp * 0.34
	var e3: float = amp * 0.18
	var e5: float = amp * 0.08
	var atk_env: float = 1.0
	var rel_n: int = mini(384, count / 4)
	var rel_start: int = count - rel_n
	var inv_rel: float = 1.0 / float(maxi(1, rel_n))
	var vib_fade_n: int = maxi(1, int(round(0.095 * sr_f)))
	var inv_vf: float = 1.0 / float(vib_fade_n)

	for j in range(count):
		atk_env *= atk_r
		var gate: float = 1.0 - atk_env
		if j >= rel_start:
			gate *= float(count - 1 - j) * inv_rel
		var vib_w: float = minf(1.0, float(j) * inv_vf)
		var f_cur: float = freq_hz + bend_delta + freq_hz * vibrato_depth * vib_w * lut[int(p_vib) & LUT_MASK]
		bend_delta *= bend_r

		var sig: float = (
			lut[int(p1) & LUT_MASK] * e1
			+ lut[int(p2) & LUT_MASK] * e2
			+ lut[int(p3) & LUT_MASK] * e3
			+ lut[int(p5) & LUT_MASK] * e5
		) * gate
		var idx: int = (i0 + j) % n
		buf_l[idx] += sig * gl
		buf_r[idx] += sig * gr

		var df: float = f_cur * f2l
		p1 += df
		p2 += df * 2.002
		p3 += df * 3.005
		p5 += df * 5.012
		p_vib += dp_vib
		e1 *= d1_r
		e2 *= d2_r
		e3 *= d3_r
		e5 *= d5_r


## 4th City Procedural Music Stem - Seoul Hongdae Exploration (8.000 s @ 120 BPM, 32 kHz Stereo):
## Warm Hongdae neo-soul Fender Rhodes + expressive Korean gayageum pentatonic plucks +
## crisp Hongdae lo-fi indie rimshot/kick groove (phase-locked on CMaj9 -> Am9 -> FMaj9 -> G13, 0 clips!).
func _synth_music_seoul_explore() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_VOICE # 32,000 Hz stereo HD!
	var n: int = int(round(MUSIC_LOOP_DURATION_S * float(sr))) # Exact 256,000 samples (8.000 s)
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)

	# 4-bar 120 BPM harmonic lock with NYC, Tokyo, London & music_combat_layer: CMaj9 -> Am9 -> FMaj9 -> G13
	var rhodes_chords: Array[PackedFloat32Array] = [
		PackedFloat32Array([261.63, 329.63, 392.00, 493.88, 587.33]), # CMaj9
		PackedFloat32Array([220.00, 329.63, 392.00, 493.88, 523.25]), # Am9
		PackedFloat32Array([174.61, 261.63, 329.63, 392.00, 440.00]), # FMaj9
		PackedFloat32Array([196.00, 293.66, 349.23, 440.00, 587.33]), # G13sus
	]
	var bass_roots: PackedFloat32Array = [65.41, 55.00, 87.31, 98.00]
	var bass_pass: PackedFloat32Array = [98.00, 82.41, 130.81, 110.00]

	# Expressive Seoul pentatonic gayageum melody (C5 D5 E5 G5 A5 C6 D6)
	var gaya_bars: Array[PackedFloat32Array] = [
		PackedFloat32Array([523.25, 659.25, 783.99, 880.00, 783.99]), # Bar 1: C5 E5 G5 A5 G5
		PackedFloat32Array([1046.50, 880.00, 783.99, 659.25, 587.33]), # Bar 2: C6 A5 G5 E5 D5
		PackedFloat32Array([659.25, 783.99, 1046.50, 1174.66, 880.00]), # Bar 3: E5 G5 C6 D6 A5
		PackedFloat32Array([783.99, 659.25, 587.33, 659.25, 783.99]),  # Bar 4: G5 E5 D5 E5 G5
	]
	var gaya_times: PackedFloat32Array = [0.00, 0.375, 0.75, 1.25, 1.625]

	for bar in range(4):
		var bar_t: float = float(bar) * 2.0

		# 1. Lush warm Hongdae neo-soul Rhodes chords (downbeat + laid-back syncopated comp)
		_add_ring_rhodes_chord(buf_l, buf_r, sr, bar_t + 0.00, 1.48, rhodes_chords[bar], 0.42)
		_add_ring_rhodes_chord(buf_l, buf_r, sr, bar_t + 1.125, 0.82, rhodes_chords[bar], 0.26)

		# 2. Expressive Korean gayageum pentatonic plucks with gentle stereo call-and-response
		var gm: PackedFloat32Array = gaya_bars[bar]
		for gi in range(gm.size()):
			var g_pan: float = -0.52 if (gi & 1) == 0 else 0.54
			var g_vib: float = 0.014 if (gi == 2 or gi == 4) else 0.007
			var g_dur: float = 0.72 if (gi == 2 or gi == 4) else 0.50
			_add_ring_gayageum_pluck(buf_l, buf_r, sr, bar_t + gaya_times[gi], gm[gi], 0.34, g_pan, g_dur, g_vib)

		# 3. Warm Hongdae indie bass groove (deep round root + melodic pickup)
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 0.00, 0.74, bass_roots[bar], 0.46, 0.08)
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 0.75, 0.52, bass_pass[bar], 0.34, 0.08)
		_add_ring_bass_note(buf_l, buf_r, sr, bar_t + 1.50, 0.44, bass_roots[bar] * 1.122, 0.32, 0.08)

		# 4. Crisp Hongdae lo-fi indie groove: soft rounded kick + woody rimshot snare + swung vinyl hat
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 0.000, 0.38)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 0.875, 0.28)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 1.000, 0.32)

		# Woody lo-fi cross-stick rimshot + airy brush on beats 2 & 4
		for rm_t in [0.50, 1.50]:
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + rm_t, 0.032, 1680.0, 3.6, 1, 0.28, 0.0005, 0.009, -0.16, 9100 + bar * 13)
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + rm_t + 0.004, 0.11, 2900.0, 1.25, 1, 0.14, 0.006, 0.042, 0.22, 9150 + bar * 13)

		# Crisp swung Hongdae indie hi-hat & pocket shaker
		for e8 in range(8):
			var sw: float = 0.028 if (e8 & 1) == 1 else 0.0
			var ha: float = 0.085 if (e8 & 1) == 0 else 0.052
			var hp: float = 0.34 if (e8 & 1) == 0 else -0.30
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + float(e8) * 0.25 + sw, 0.042, 6600.0, 1.7, 2, ha, 0.001, 0.015, hp, 9200 + bar * 23 + e8)

	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.80, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, n)


## Seamlessly crossfaded warm evening Seoul Hongdae indie alley & street-busker ambience (16 kHz Stereo).
func _synth_seoul_hongdae_ambience() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_BED
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var loop_samples: int = int(round(2.00 * sr_f))
	var xfade_samples: int = int(round(0.35 * sr_f))
	var warmup_samples: int = 512
	var total_raw: int = warmup_samples + loop_samples + xfade_samples

	var raw_l := PackedFloat32Array()
	var raw_r := PackedFloat32Array()
	raw_l.resize(loop_samples + xfade_samples)
	raw_r.resize(loop_samples + xfade_samples)

	var rng_l: int = 733159
	var rng_r: int = 291847
	var lp_city_l: float = 0.0
	var lp_city_r: float = 0.0
	var hp_air_l: float = 0.0
	var hp_air_r: float = 0.0
	var lp_air_l: float = 0.0
	var lp_air_r: float = 0.0
	var alpha_city: float = 1.0 - exp(-TAU * 310.0 * inv_sr)
	var alpha_ahp: float = 1.0 - exp(-TAU * 1150.0 * inv_sr)
	var alpha_alp: float = 1.0 - exp(-TAU * 3800.0 * inv_sr)
	var lut: PackedFloat32Array = _sin_lut
	var lfo_s: float = float(LUT_SIZE) / float(loop_samples)

	for idx in range(total_raw):
		var sp: int = idx - warmup_samples
		rng_l = (rng_l * 1664525 + 1013904223) & 0x7FFFFFFF
		rng_r = (rng_r * 1664525 + 1013904223) & 0x7FFFFFFF
		var wl: float = float(rng_l) * INV_LCG_HALF - 1.0
		var wr: float = float(rng_r) * INV_LCG_HALF - 1.0
		lp_city_l += alpha_city * (wl - lp_city_l)
		lp_city_r += alpha_city * (wr - lp_city_r)
		lp_air_l += alpha_alp * (wl - lp_air_l)
		hp_air_l += alpha_ahp * (lp_air_l - hp_air_l)
		lp_air_r += alpha_alp * (wr - lp_air_r)
		hp_air_r += alpha_ahp * (lp_air_r - hp_air_r)
		if sp >= 0:
			var ml: float = 0.85 + 0.15 * lut[int(float(sp) * lfo_s) & LUT_MASK]
			var mr: float = 0.85 + 0.15 * lut[(int(float(sp) * lfo_s) + 1024) & LUT_MASK]
			raw_l[sp] = lp_city_l * 0.48 + (lp_air_l - hp_air_l) * 0.30 * ml
			raw_r[sp] = lp_city_r * 0.48 + (lp_air_r - hp_air_r) * 0.30 * mr

	var out_l := PackedFloat32Array()
	var out_r := PackedFloat32Array()
	out_l.resize(loop_samples)
	out_r.resize(loop_samples)
	var inv_xf: float = 1.0 / float(xfade_samples)
	for i in range(xfade_samples):
		var t: float = float(i) * inv_xf
		var w_in: float = sin(t * PI * 0.5)
		var w_out: float = cos(t * PI * 0.5)
		out_l[i] = raw_l[i] * w_in + raw_l[loop_samples + i] * w_out
		out_r[i] = raw_r[i] * w_in + raw_r[loop_samples + i] * w_out
	for i in range(xfade_samples, loop_samples):
		out_l[i] = raw_l[i]
		out_r[i] = raw_r[i]

	return _finalize_stereo_wav(out_l, out_r, sr, 0.72, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, loop_samples)


## Co-Op Boss Raid Alarm Horn (1.40 s, 44.1 kHz Stereo - lazy/async):
## Deep brassy resonance warning chord (C2/G2/Db3/G3) + sub chest shock + shimmering harmonic swell!
func _synth_boss_alarm_horn() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(1.40, sr)
	var buf_r := _alloc_buf(1.40, sr)
	var n: int = buf_l.size()
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) / float(sr)

	# 1. Seismic raid-arrival sub-bass rumble drop (108 -> 49 Hz)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.65, 0.018, 108.0, 49.0, 0.16, 0.68, 0.34, 216.0, 98.0, 0.14, 0.30, 0.28)

	# 2. Deep brassy war-horn harmonic stack (C2 65.41, G2 98.00, C3 130.81, Db3 138.59 dramatic minor-9 tension!)
	var horn_freqs: PackedFloat32Array = [65.41, 98.00, 130.81, 138.59, 196.00]
	var horn_pans: PackedFloat32Array = [0.0, -0.34, 0.34, -0.58, 0.58]
	var horn_amps: PackedFloat32Array = [0.34, 0.28, 0.24, 0.18, 0.16]
	var horn_n: int = mini(n, int(round(1.32 * float(sr))))
	var inv_hn: float = 1.0 / float(maxi(1, horn_n))

	for hi in range(horn_freqs.size()):
		var f0: float = horn_freqs[hi]
		var pan: float = horn_pans[hi]
		var amp: float = horn_amps[hi]
		var gl: float = sqrt(0.5 * (1.0 - pan))
		var gr: float = sqrt(0.5 * (1.0 + pan))
		var p1l: float = 0.0
		var p1r: float = 0.0
		var p2: float = 0.0
		var p3: float = 0.0
		var p4: float = 0.0
		var dp1l: float = f0 * f2l
		var dp1r: float = (f0 * 1.0038) * f2l
		var dp2: float = (f0 * 2.0) * f2l
		var dp3: float = (f0 * 3.0) * f2l
		var dp4: float = (f0 * 4.0) * f2l
		var env: float = 0.0
		var brass_bright: float = 0.0
		for i in range(horn_n):
			if (i & 15) == 0:
				var u: float = float(i) * inv_hn
				if u < 0.18:
					env = sin((u / 0.18) * PI * 0.5)
				elif u < 0.62:
					env = 1.0 - 0.10 * ((u - 0.18) / 0.44)
				else:
					env = 0.90 * cos(((u - 0.62) / 0.38) * PI * 0.5)
				brass_bright = clampf(0.35 + 0.65 * sin(clampf(u / 0.72, 0.0, 1.0) * PI), 0.2, 1.0)
			var h_hi: float = (
				lut[int(p2) & LUT_MASK] * 0.56
				+ lut[int(p3) & LUT_MASK] * 0.34 * brass_bright
				+ lut[int(p4) & LUT_MASK] * 0.18 * brass_bright
			)
			var sl: float = (lut[int(p1l) & LUT_MASK] * 0.72 + h_hi) * amp * env
			var sr_v: float = (lut[int(p1r) & LUT_MASK] * 0.72 + h_hi) * amp * env
			buf_l[i] += sl * gl
			buf_r[i] += sr_v * gr
			p1l += dp1l
			p1r += dp1r
			p2 += dp2
			p3 += dp3
			p4 += dp4

	# 3. Shimmering upper harmonic boss-aura swell (C5 + G5 + D6 rising stereo shimmer)
	_add_modal4_stereo(
		buf_l, buf_r, sr, 0.16, 0.18, 0.72,
		523.25, 0.24, 0.42,
		783.99, 0.22, 0.40,
		1174.66, 0.16, 0.34,
		1567.98, 0.10, 0.26
	)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.02, 1.15, 220.0, 1480.0, 460.0, 1.8, 1, 0.24, 0.22, 0.38, 6601, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.90, 15500.0, 0.68, 0.16)


## Co-Op Boss Raid Victory Fanfare (1.80 s, 44.1 kHz Stereo - lazy/async):
## Triumphant stereo 4-voice harmonic brass/horn fanfare with sparkling crystalline chime cascade!
func _synth_boss_raid_victory() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(1.80, sr)
	var buf_r := _alloc_buf(1.80, sr)

	# 1. Heroic 4-step brass call pickup (G4 -> C5 -> D5 -> E5) with timpani double-hit
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.004, 0.24, 0.002, 130.81, 65.41, 0.06, 0.62, 0.12, 196.0, 98.0, 0.05, 0.28, 0.09)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.440, 0.48, 0.003, 146.83, 65.41, 0.08, 0.76, 0.24, 261.63, 130.81, 0.07, 0.36, 0.20)

	var call_t: PackedFloat32Array = [0.010, 0.115, 0.220, 0.325]
	var call_f: PackedFloat32Array = [392.00, 523.25, 587.33, 659.25]
	var call_p: PackedFloat32Array = [-0.46, -0.16, 0.18, 0.48]
	for i in range(4):
		var f0: float = call_f[i]
		_add_modal4_stereo(
			buf_l, buf_r, sr, call_t[i], 0.008, call_p[i],
			f0 * 0.500, 0.26, 0.20,
			f0 * 1.000, 0.40, 0.22,
			f0 * 2.000, 0.26, 0.16,
			f0 * 3.000, 0.14, 0.11
		)

	# 2. Massive Wide Stereo 4-Voice Triumphant Resolution Chord @ t = 0.45s (C4, G4, B4, E5 + D6 brilliance!)
	var v_freqs: PackedFloat32Array = [261.63, 392.00, 493.88, 659.25] # 4 voices: Root, 5th, Maj7, 10th
	var v_pans: PackedFloat32Array = [-0.62, -0.22, 0.24, 0.64]
	for vi in range(4):
		var vf: float = v_freqs[vi]
		_add_modal4_stereo(
			buf_l, buf_r, sr, 0.450 + float(vi) * 0.010, 0.020, v_pans[vi],
			vf * 1.000, 0.36, 0.68,
			vf * 2.000, 0.26, 0.52,
			vf * 3.000, 0.15, 0.34,
			minf(vf * 4.004, 14000.0), 0.09, 0.22
		)

	# 3. Sparkling 6-Note Crystalline Stereo Chime Cascade sweeping across the soundstage!
	var casc_t: PackedFloat32Array = [0.540, 0.645, 0.750, 0.860, 0.975, 1.100]
	var casc_f: PackedFloat32Array = [1046.50, 1318.51, 1567.98, 1975.53, 2349.32, 3135.96]
	var casc_p: PackedFloat32Array = [-0.72, 0.68, -0.58, 0.64, -0.44, 0.74]
	for ci in range(casc_t.size()):
		var cf: float = casc_f[ci]
		var camp: float = 0.28 - float(ci) * 0.022
		_add_modal4_stereo(
			buf_l, buf_r, sr, casc_t[ci], 0.0018, casc_p[ci],
			cf * 1.000, camp, 0.34,
			minf(cf * 2.003, 16000.0), camp * 0.52, 0.22,
			minf(cf * 2.756, 17000.0), camp * 0.24, 0.13,
			0.0, 0.0, 0.0
		)

	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.440, 1.18, 3200.0, 7600.0, 4400.0, 1.9, 1, 0.18, 0.045, 0.38, 6701, 0.0, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 17000.0, 0.68, 0.16)


## Leica M Mechanical Focal-Plane Cloth Shutter Click (0.18 s, 44.1 kHz Stereo - zero clips!):
## Crisp 2-stage silk focal-plane curtain release + brass latch stop + precision detent settle!
func _synth_camera_shutter_click() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.18, sr)
	var buf_r := _alloc_buf(0.18, sr)

	# Stage 1 (t = 0.000s): Soft brass release detent + opening silk focal-plane curtain whisper-zip
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.000, 0.026, 0.0005, 285.0, 118.0, 0.009, 0.48, 0.011, 0.0, 0.0, 0.01, 0.0, 0.01)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0004, -0.32, 1360.0, 0.44, 0.0052, 2820.0, 0.36, 0.0036, 4680.0, 0.24, 0.0024, 7120.0, 0.12, 0.0016)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.002, 0.026, 1850.0, 4350.0, 2100.0, 2.2, 1, 0.54, 0.0010, 0.0085, 6801, -0.28, true)

	# Stage 2 (t = 0.044s): Closing focal-plane curtain arrest snap + damped brass rangefinder housing click
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.044, 0.024, 0.0004, 240.0, 102.0, 0.008, 0.40, 0.010, 0.0, 0.0, 0.01, 0.0, 0.01)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.044, 0.0003, 0.38, 1680.0, 0.56, 0.0056, 3380.0, 0.42, 0.0038, 5540.0, 0.28, 0.0024, 8240.0, 0.14, 0.0016)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.044, 0.018, 2800.0, 5600.0, 2200.0, 2.1, 1, 0.62, 0.0004, 0.0052, 6802, 0.30, false)

	# Subtle tactile mechanical advance-pawl micro-settle @ t = 0.116s
	_add_modal4_stereo(buf_l, buf_r, sr, 0.116, 0.0005, 0.14, 2140.0, 0.20, 0.0042, 4180.0, 0.14, 0.0028, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.116, 0.012, 3200.0, 4400.0, 2400.0, 2.4, 1, 0.18, 0.0005, 0.0038, 6803, 0.0, false)

	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 17500.0, 0.30, 0.07)


## 5 Material-Specific Impact Resonance Layers (44.1 kHz Stereo - zero clips!):
## ceramic snap, metallic clang, crystal chime, wood knock, soft textile thump.
func _synth_material_hit(kind: String) -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	match kind:
		"ceramic":
			# Crisp kiln-fired stoneware snap + hollow glazed rim ring
			var buf_l := _alloc_buf(0.16, sr)
			var buf_r := _alloc_buf(0.16, sr)
			_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.055, 0.0006, 260.0, 125.0, 0.014, 0.42, 0.020, 0.0, 0.0, 0.02, 0.0, 0.02)
			_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0005, 0.44, 780.0, 0.56, 0.044, 2150.0, 0.42, 0.030, 4210.0, 0.24, 0.018, 6480.0, 0.10, 0.010)
			_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.020, 2600.0, 4800.0, 1900.0, 2.2, 1, 0.58, 0.0004, 0.006, 6901, 0.0, false)
			return _finalize_stereo_wav(buf_l, buf_r, sr, 0.89, 15500.0, 0.45, 0.12)
		"metal":
			# Dense inharmonic steel/brass clang + bright specular transient
			var buf_l := _alloc_buf(0.24, sr)
			var buf_r := _alloc_buf(0.24, sr)
			_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.075, 0.0006, 195.0, 82.0, 0.018, 0.46, 0.028, 0.0, 0.0, 0.02, 0.0, 0.02)
			_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0005, 0.62, 540.0, 0.48, 0.088, 1304.0, 0.42, 0.072, 2116.0, 0.34, 0.056, 3680.0, 0.22, 0.038)
			_add_modal2(buf_r, sr, 0.001, 0.0008, 1311.5, 0.24, 0.068, 2127.0, 0.18, 0.052)
			_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.024, 3400.0, 6800.0, 2600.0, 1.9, 1, 0.62, 0.0004, 0.007, 6902, 0.0, false)
			return _finalize_stereo_wav(buf_l, buf_r, sr, 0.90, 16800.0, 0.52, 0.14)
		"crystal":
			# Sparkling borosilicate crystal chime + wide stereo beating prism overtones
			var buf_l := _alloc_buf(0.26, sr)
			var buf_r := _alloc_buf(0.26, sr)
			_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0008, 0.76, 1320.0, 0.48, 0.105, 2648.0, 0.38, 0.088, 3972.0, 0.28, 0.068, 5890.0, 0.16, 0.044)
			_add_modal2(buf_r, sr, 0.001, 0.0012, 1326.0, 0.30, 0.100, 2658.0, 0.22, 0.082)
			_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.022, 4600.0, 8400.0, 3800.0, 2.4, 1, 0.44, 0.0004, 0.006, 6903, 0.0, false)
			return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 17500.0, 0.65, 0.15)
		"wood":
			# Warm hollow rosewood/bamboo knock + resonant cavity tone
			var buf_l := _alloc_buf(0.16, sr)
			var buf_r := _alloc_buf(0.16, sr)
			_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.072, 0.0009, 215.0, 112.0, 0.018, 0.52, 0.026, 0.0, 0.0, 0.02, 0.0, 0.02)
			_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0008, 0.38, 310.0, 0.62, 0.042, 1234.0, 0.34, 0.024, 2860.0, 0.14, 0.012, 0.0, 0.0, 0.0)
			_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.018, 1250.0, 1850.0, 820.0, 1.9, 1, 0.48, 0.0006, 0.006, 6904, 0.0, true)
			return _finalize_stereo_wav(buf_l, buf_r, sr, 0.89, 11500.0, 0.45, 0.11)
		_:
			# Soft quilted textile / plush bolster thump + muffled woven air puff
			var buf_l := _alloc_buf(0.17, sr)
			var buf_r := _alloc_buf(0.17, sr)
			_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.14, 0.0028, 148.0, 62.0, 0.038, 0.88, 0.052, 230.0, 108.0, 0.028, 0.28, 0.032)
			_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.095, 580.0, 380.0, 180.0, 0.85, 0, 0.54, 0.004, 0.032, 6905, 0.0, true)
			return _finalize_stereo_wav(buf_l, buf_r, sr, 0.89, 2600.0, 0.36, 0.09)


# =============================================================================
# Section G: Dynamic Procedural Audio 2.0
#   - 3-Layer Phase-Locked Adaptive Boss Raid Soundtrack (32 kHz Stereo, 8.000 s)
#   - Surface-Matched Trainer Footsteps (stone, wet_cobble, grass)
#   - Squad Deploy / Recall / Command & Synchro Shift SFX
#   - NPC Dialogue Chimes & Quest Complete Fanfare
#   - Kaiju Weakpoint Armor Shatter (`boss_part_break`)
#   - 14 Distinct Material-Timbre Species Cries (`cry_*`)
# =============================================================================

## Wrap-around heroic orchestral/synth-brass voice for phase-locked Kaiju Raid stems.
func _add_ring_brass_note(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	dur_s: float,
	freq_hz: float,
	amp: float,
	pan: float,
	brightness: float = 0.85,
	atk_s: float = 0.028
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var i0: int = int(round(start_s * sr_f)) % n
	var count: int = mini(n, int(round(dur_s * sr_f)))
	if count <= 8:
		return

	var gl: float = sqrt(0.5 * (1.0 - clampf(pan, -0.85, 0.85)))
	var gr: float = sqrt(0.5 * (1.0 + clampf(pan, -0.85, 0.85)))
	var nyq: float = sr_f * 0.44
	var atk_n: int = maxi(1, int(round(atk_s * sr_f)))
	var inv_atk: float = 1.0 / float(atk_n)
	var rel_n: int = mini(maxi(256, count / 4), int(round(0.14 * sr_f)))
	var rel_start: int = maxi(atk_n, count - rel_n)
	var inv_rel: float = 1.0 / float(maxi(1, count - rel_start))

	var p1l: float = 0.0
	var p1r: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var p5: float = 0.0
	var dp1l: float = freq_hz * f2l
	var dp1r: float = (freq_hz * 1.0034) * f2l
	var dp2: float = minf(freq_hz * 2.0, nyq) * f2l
	var dp3: float = minf(freq_hz * 3.0, nyq) * f2l
	var dp4: float = minf(freq_hz * 4.0, nyq) * f2l
	var dp5: float = minf(freq_hz * 5.0, nyq) * f2l
	var w3: float = (0.32 * brightness) if (freq_hz * 3.0 < nyq) else 0.0
	var w4: float = (0.20 * brightness) if (freq_hz * 4.0 < nyq) else 0.0
	var w5: float = (0.11 * brightness) if (freq_hz * 5.0 < nyq) else 0.0

	var env: float = 0.0
	var bloom: float = 0.35
	for j in range(count):
		if (j & 7) == 0:
			if j < atk_n:
				var u: float = float(j) * inv_atk
				env = sin(u * PI * 0.5)
				bloom = 0.35 + 0.65 * u
			elif j >= rel_start:
				var ur: float = float(count - 1 - j) * inv_rel
				env = ur * ur
				bloom = 0.35 + 0.55 * ur
			else:
				env = 1.0
				bloom = 1.0
		var hi: float = (
			lut[int(p2) & LUT_MASK] * 0.52
			+ lut[int(p3) & LUT_MASK] * w3 * bloom
			+ lut[int(p4) & LUT_MASK] * w4 * bloom
			+ lut[int(p5) & LUT_MASK] * w5 * bloom
		)
		var sl: float = (lut[int(p1l) & LUT_MASK] * 0.68 + hi) * amp * env
		var sr_v: float = (lut[int(p1r) & LUT_MASK] * 0.68 + hi) * amp * env
		var idx: int = (i0 + j) % n
		buf_l[idx] += sl * gl
		buf_r[idx] += sr_v * gr
		p1l += dp1l
		p1r += dp1r
		p2 += dp2
		p3 += dp3
		p4 += dp4
		p5 += dp5


## Wrap-around soaring overdrive counter-melody lead with expressive 5.8 Hz vibrato.
func _add_ring_lead_note(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	dur_s: float,
	freq_hz: float,
	amp: float,
	pan: float
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var i0: int = int(round(start_s * sr_f)) % n
	var count: int = mini(n, int(round(dur_s * sr_f)))
	if count <= 8:
		return

	var gl: float = sqrt(0.5 * (1.0 - clampf(pan, -0.82, 0.82)))
	var gr: float = sqrt(0.5 * (1.0 + clampf(pan, -0.82, 0.82)))
	var nyq: float = sr_f * 0.44
	var atk_r: float = exp(-inv_sr / 0.012)
	var dec_r: float = exp(-inv_sr / maxf(0.14, dur_s * 0.85))
	var rel_n: int = mini(384, count / 4)
	var rel_start: int = count - rel_n
	var inv_rel: float = 1.0 / float(maxi(1, rel_n))
	var vib_fade_n: int = maxi(1, int(round(0.085 * sr_f)))
	var inv_vf: float = 1.0 / float(vib_fade_n)

	var p1l: float = 0.0
	var p1r: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var p_vib: float = 0.0
	var dp_vib: float = 5.8 * f2l
	var atk_env: float = 1.0
	var env: float = amp
	var use_h3: float = 0.26 if (freq_hz * 3.0 < nyq) else 0.0
	var use_h4: float = 0.14 if (freq_hz * 4.0 < nyq) else 0.0

	for j in range(count):
		atk_env *= atk_r
		var gate: float = 1.0 - atk_env
		if j >= rel_start:
			gate *= float(count - 1 - j) * inv_rel
		var vw: float = minf(1.0, float(j) * inv_vf)
		var f_cur: float = freq_hz * (1.0 + 0.0085 * vw * lut[int(p_vib) & LUT_MASK])
		var df: float = f_cur * f2l
		var hi: float = (
			lut[int(p2) & LUT_MASK] * 0.44
			+ lut[int(p3) & LUT_MASK] * use_h3
			+ lut[int(p4) & LUT_MASK] * use_h4
		)
		var g: float = env * gate
		var idx: int = (i0 + j) % n
		buf_l[idx] += (lut[int(p1l) & LUT_MASK] * 0.65 + hi) * g * gl
		buf_r[idx] += (lut[int(p1r) & LUT_MASK] * 0.65 + hi) * g * gr
		p1l += df
		p1r += df * 1.0042
		p2 += df * 2.0
		p3 += df * 3.0
		p4 += df * 4.0
		p_vib += dp_vib
		env *= dec_r


## Wrap-around eerie distant anomaly siren brass harmonic swell for Boss Raid Rally.
func _add_ring_siren_swell(
	buf_l: PackedFloat32Array,
	buf_r: PackedFloat32Array,
	sr: int,
	start_s: float,
	dur_s: float,
	f_start: float,
	f_end: float,
	amp: float,
	pan: float
) -> void:
	var n: int = mini(buf_l.size(), buf_r.size())
	var sr_f: float = float(sr)
	var inv_sr: float = 1.0 / sr_f
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) * inv_sr
	var i0: int = int(round(start_s * sr_f)) % n
	var count: int = mini(n, int(round(dur_s * sr_f)))
	if count <= 8:
		return
	var gl: float = sqrt(0.5 * (1.0 - clampf(pan, -0.85, 0.85)))
	var gr: float = sqrt(0.5 * (1.0 + clampf(pan, -0.85, 0.85)))
	var inv_cnt: float = 1.0 / float(count)
	var p1l: float = 0.0
	var p1r: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var env: float = 0.0
	var f_cur: float = f_start
	for j in range(count):
		if (j & 15) == 0:
			var u: float = float(j) * inv_cnt
			env = sin(u * PI)
			env = env * env
			f_cur = lerpf(f_start, f_end, 0.5 - 0.5 * cos(u * PI))
		var df: float = f_cur * f2l
		var hi: float = lut[int(p2) & LUT_MASK] * 0.36 + lut[int(p3) & LUT_MASK] * 0.18
		var g: float = amp * env
		var idx: int = (i0 + j) % n
		buf_l[idx] += (lut[int(p1l) & LUT_MASK] * 0.68 + hi) * g * gl
		buf_r[idx] += (lut[int(p1r) & LUT_MASK] * 0.68 + hi) * g * gr
		p1l += df
		p1r += df * 1.005
		p2 += df * 2.0
		p3 += df * 3.0


## Boss Raid Layer 1 - Rally Tension Stem (8.000 s @ 120 BPM, 32 kHz Stereo, Phase-Locked):
## City-wide anomaly tension pulse, seismic sub-bass heartbeat, distant siren brass harmonic,
## and rhythmic 16th-note hi-hat anticipation (Am -> Fmaj7 -> Dm9 -> E7sus4).
func _synth_music_raid_rally() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_VOICE # 32,000 Hz stereo HD!
	var n: int = int(round(MUSIC_LOOP_DURATION_S * float(sr))) # Exact 256,000 samples (8.000 s)
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)

	var bass_roots: PackedFloat32Array = [55.00, 43.65, 73.42, 82.41] # A1, F1, D2, E2
	var siren_a: PackedFloat32Array = [220.00, 174.61, 293.66, 329.63]
	var siren_b: PackedFloat32Array = [329.63, 261.63, 349.23, 415.30] # Tension 5th / minor 6th / G#4 leading tone

	# 1. Dark breathing city-wide anomaly tension drone (phase-locked across full 8.0 s loop)
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) / float(sr)
	var p_dr_l: float = 0.0
	var p_dr_r: float = 0.0
	var p_dr_5: float = 0.0
	var dp_dr_l: float = 110.00 * f2l
	var dp_dr_r: float = 110.48 * f2l
	var dp_dr_5: float = 164.81 * f2l
	var lfo_s: float = float(LUT_SIZE) * 2.0 / float(n) # 0.25 Hz (2 cycles per 8s loop)
	for i in range(n):
		var breath: float = 0.70 + 0.30 * lut[int(float(i) * lfo_s) & LUT_MASK]
		var s5: float = lut[int(p_dr_5) & LUT_MASK] * 0.28
		buf_l[i] += (lut[int(p_dr_l) & LUT_MASK] * 0.62 + s5) * 0.14 * breath
		buf_r[i] += (lut[int(p_dr_r) & LUT_MASK] * 0.62 + s5) * 0.14 * breath
		p_dr_l += dp_dr_l
		p_dr_r += dp_dr_r
		p_dr_5 += dp_dr_5

	for bar in range(4):
		var bar_t: float = float(bar) * 2.0
		var root_f: float = bass_roots[bar]

		# 2. Visceral sub-bass heartbeat (lub-dub pulse twice per bar!)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 0.000, 0.72)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 0.250, 0.48)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 1.000, 0.68)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 1.250, 0.46)

		# 3. Tense throbbing 8th-note anomaly bass pulse
		for b8 in range(8):
			var bt: float = bar_t + float(b8) * 0.25
			var b_amp: float = 0.34 if (b8 % 4 == 0) else (0.26 if (b8 % 2 == 0) else 0.19)
			_add_ring_bass_note(buf_l, buf_r, sr, bt, 0.22, root_f * (2.0 if b8 == 7 else 1.0), b_amp, 0.45)

		# 4. Distant skyline siren brass harmonic swells (wide L/R alternating shadows)
		_add_ring_siren_swell(buf_l, buf_r, sr, bar_t + 0.10, 1.75, siren_a[bar] * 0.992, siren_a[bar] * 1.008, 0.22, -0.58 if (bar & 1) == 0 else 0.58)
		_add_ring_siren_swell(buf_l, buf_r, sr, bar_t + 0.45, 1.45, siren_b[bar] * 1.006, siren_b[bar] * 0.995, 0.17, 0.62 if (bar & 1) == 0 else -0.62)

		# 5. Rhythmic 16th-note ticking hi-hat & metallic rim anticipation
		for h16 in range(16):
			var ht: float = bar_t + float(h16) * 0.125
			var is_acc: bool = (h16 % 4 == 2) or (bar == 3 and h16 >= 12)
			var ha: float = 0.18 if is_acc else (0.11 if (h16 & 1) == 0 else 0.065)
			var hdec: float = 0.032 if is_acc else 0.012
			var hpan: float = 0.38 if (h16 & 1) == 0 else -0.38
			_add_ring_perc_noise(buf_l, buf_r, sr, ht, hdec * 3.0, 7200.0, 1.8, 2, ha, 0.0005, hdec, hpan, 9500 + bar * 31 + h16)

		# Subtle distant metallic rim-tick on beats 2 & 4
		_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 0.500, 0.035, 2150.0, 3.2, 1, 0.16, 0.0005, 0.010, -0.24, 9590 + bar)
		_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 1.500, 0.038, 2350.0, 3.2, 1, 0.19, 0.0005, 0.012, 0.24, 9595 + bar)

	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.82, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, n)


## Boss Raid Layer 2 - Active Raid Phase 1 Stem (8.000 s @ 120 BPM, 32 kHz Stereo, Phase-Locked):
## Full heroic Kaiju Raid orchestral/synth-brass driving percussion & syncopated bassline!
func _synth_music_raid_phase1() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_VOICE # 32,000 Hz stereo HD!
	var n: int = int(round(MUSIC_LOOP_DURATION_S * float(sr))) # Exact 256,000 samples (8.000 s)
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)

	var bass_roots: PackedFloat32Array = [55.00, 43.65, 73.42, 82.41] # Am -> Fmaj7 -> Dm9 -> E7
	var chord_voicings: Array[PackedFloat32Array] = [
		PackedFloat32Array([220.00, 261.63, 329.63, 440.00]), # Am
		PackedFloat32Array([174.61, 220.00, 261.63, 329.63]), # Fmaj7
		PackedFloat32Array([146.83, 220.00, 261.63, 349.23]), # Dm7
		PackedFloat32Array([164.81, 207.65, 246.94, 329.63]), # E7
	]
	# Heroic Kaiju Raid brass main theme (4 notes per bar)
	var brass_mel: Array[PackedFloat32Array] = [
		PackedFloat32Array([440.00, 523.25, 659.25, 587.33]), # A4 C5 E5 D5
		PackedFloat32Array([523.25, 440.00, 392.00, 440.00]), # C5 A4 G4 A4
		PackedFloat32Array([587.33, 698.46, 659.25, 523.25]), # D5 F5 E5 C5
		PackedFloat32Array([493.88, 415.30, 493.88, 659.25]), # B4 G#4 B4 E5
	]
	var mel_times: PackedFloat32Array = [0.000, 0.500, 0.875, 1.500]
	var mel_durs: PackedFloat32Array = [0.46, 0.36, 0.56, 0.44]
	var bass_pat: PackedFloat32Array = [0.000, 0.250, 0.375, 0.625, 0.750, 1.000, 1.250, 1.500, 1.750]

	for bar in range(4):
		var bar_t: float = float(bar) * 2.0
		var root_f: float = bass_roots[bar]

		# 1. Driving heroic action percussion (heavy taiko kick + crisp layered snare + turnaround fill)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 0.000, 0.78)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 0.625, 0.62)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 1.000, 0.74)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 1.375, 0.58)
		if bar == 1 or bar == 3:
			_add_ring_kick(buf_l, buf_r, sr, bar_t + 1.750, 0.66)

		for sn_t in [0.500, 1.500]:
			_add_ring_bass_note(buf_l, buf_r, sr, bar_t + sn_t, 0.09, 188.0, 0.36, 0.55)
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + sn_t, 0.14, 2100.0, 1.25, 1, 0.52, 0.0006, 0.048, -0.20, 9600 + bar * 13)
			_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + sn_t + 0.005, 0.12, 3600.0, 1.45, 1, 0.34, 0.0008, 0.038, 0.22, 9640 + bar * 13)
		if bar == 3:
			for fi in range(4):
				_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 1.500 + float(fi) * 0.125, 0.08, 2200.0 + float(fi) * 260.0, 1.3, 1, 0.28 + float(fi) * 0.06, 0.0008, 0.028, lerpf(-0.35, 0.35, float(fi) / 3.0), 9690 + fi)

		# Driving 16th-note stereo hi-hats
		for h16 in range(16):
			var ht: float = bar_t + float(h16) * 0.125
			var is_off: bool = (h16 % 4 == 2)
			var ha: float = 0.20 if is_off else (0.13 if (h16 & 1) == 0 else 0.08)
			var hd: float = 0.040 if is_off else 0.014
			_add_ring_perc_noise(buf_l, buf_r, sr, ht, hd * 3.0, 7000.0, 1.6, 2, ha, 0.0004, hd, 0.34 if (h16 & 1) == 0 else -0.34, 9700 + bar * 31 + h16)

		# 2. Syncopated driving octaving raid bassline
		for bi in range(bass_pat.size()):
			var f_b: float = root_f * (2.0 if (bi == 2 or bi == 4 or bi == 8) else 1.0)
			var b_amp: float = 0.44 if (bi == 0 or bi == 5) else 0.34
			_add_ring_bass_note(buf_l, buf_r, sr, bar_t + bass_pat[bi], 0.19, f_b, b_amp, 0.95)

		# 3. Heroic orchestral / synth-brass chord stabs (downbeat + syncopated bar lift)
		var ch: PackedFloat32Array = chord_voicings[bar]
		for ci in range(ch.size()):
			var cpan: float = lerpf(-0.62, 0.62, float(ci) / 3.0)
			_add_ring_brass_note(buf_l, buf_r, sr, bar_t + 0.000, 0.62, ch[ci], 0.19, cpan, 0.85, 0.022)
			_add_ring_brass_note(buf_l, buf_r, sr, bar_t + 1.125, 0.42, ch[ci], 0.16, -cpan * 0.8, 0.92, 0.016)

		# 4. Heroic Kaiju brass horn main theme melody!
		var bm: PackedFloat32Array = brass_mel[bar]
		for mi in range(bm.size()):
			var mpan: float = -0.24 if (mi & 1) == 0 else 0.24
			_add_ring_brass_note(buf_l, buf_r, sr, bar_t + mel_times[mi], mel_durs[mi], bm[mi], 0.29, mpan, 1.0, 0.018)

	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, n)


## Boss Raid Layer 3 - Overdrive Stem (8.000 s @ 120 BPM, 32 kHz Stereo, Phase-Locked):
## Electrified high-intensity overdrive with soaring counter-melody, double-time snare/percussion,
## and massive harmonic brass swells when Kaiju Weakpoints shatter!
func _synth_music_raid_overdrive() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE_VOICE # 32,000 Hz stereo HD!
	var n: int = int(round(MUSIC_LOOP_DURATION_S * float(sr))) # Exact 256,000 samples (8.000 s)
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)

	var bass_roots: PackedFloat32Array = [55.00, 43.65, 73.42, 82.41] # Exact phase/harmony lock!
	var swell_chords: Array[PackedFloat32Array] = [
		PackedFloat32Array([220.00, 329.63, 440.00, 523.25]), # Am power brass
		PackedFloat32Array([174.61, 261.63, 349.23, 440.00]), # F power brass
		PackedFloat32Array([146.83, 220.00, 293.66, 349.23]), # Dm power brass
		PackedFloat32Array([164.81, 246.94, 329.63, 415.30]), # E7 overdrive surge
	]
	# Electrified soaring high counter-melody (8 eighth-note runs per bar!)
	var lead_bars: Array[PackedFloat32Array] = [
		PackedFloat32Array([659.25, 880.00, 783.99, 659.25, 1046.50, 987.77, 880.00, 783.99]), # E5 A5 G5 E5 C6 B5 A5 G5
		PackedFloat32Array([698.46, 880.00, 1046.50, 880.00, 1174.66, 1046.50, 987.77, 880.00]), # F5 A5 C6 A5 D6 C6 B5 A5
		PackedFloat32Array([587.33, 698.46, 880.00, 1174.66, 1046.50, 880.00, 987.77, 880.00]), # D5 F5 A5 D6 C6 A5 B5 A5
		PackedFloat32Array([987.77, 830.61, 987.77, 1318.51, 1174.66, 987.77, 1318.51, 1661.22]), # B5 G#5 B5 E6 D6 B5 E6 G#6
	]

	for bar in range(4):
		var bar_t: float = float(bar) * 2.0
		var root_f: float = bass_roots[bar]

		# 1. Relentless Overdrive Double-Time Percussion (4-on-floor + double-time snare @ 0.25/0.75/1.25/1.75!)
		for k4 in range(4):
			_add_ring_kick(buf_l, buf_r, sr, bar_t + float(k4) * 0.500, 0.80)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 0.875, 0.62)
		_add_ring_kick(buf_l, buf_r, sr, bar_t + 1.875, 0.64)

		for ds in range(4):
			var sn_t: float = bar_t + 0.250 + float(ds) * 0.500
			var is_big: bool = (ds == 1 or ds == 3)
			_add_ring_bass_note(buf_l, buf_r, sr, sn_t, 0.08, 205.0, 0.36 if is_big else 0.26, 0.7)
			_add_ring_perc_noise(buf_l, buf_r, sr, sn_t, 0.13, 2400.0, 1.2, 1, 0.54 if is_big else 0.40, 0.0005, 0.044, -0.22 if (ds & 1) == 0 else 0.22, 9800 + bar * 17 + ds)
			_add_ring_perc_noise(buf_l, buf_r, sr, sn_t + 0.004, 0.11, 4200.0, 1.4, 1, 0.34 if is_big else 0.24, 0.0006, 0.036, 0.26 if (ds & 1) == 0 else -0.26, 9850 + bar * 17 + ds)

		# Rapid 16th-note overdrive snare roll at end of Bar 3
		if bar == 3:
			for r16 in range(6):
				_add_ring_perc_noise(buf_l, buf_r, sr, bar_t + 1.250 + float(r16) * 0.125, 0.07, 2600.0 + float(r16) * 220.0, 1.3, 1, 0.26 + float(r16) * 0.055, 0.0005, 0.025, lerpf(-0.45, 0.45, float(r16) / 5.0), 9890 + r16)

		# Sizzling 16th-note stereo crash/ride hats
		for h16 in range(16):
			var ht: float = bar_t + float(h16) * 0.125
			var open_h: bool = (h16 % 4 == 2) or (h16 == 0)
			var ha: float = 0.24 if h16 == 0 else (0.19 if open_h else 0.11)
			var hd: float = 0.095 if h16 == 0 else (0.042 if open_h else 0.015)
			_add_ring_perc_noise(buf_l, buf_r, sr, ht, hd * 2.8, 7600.0, 1.5, 2, ha, 0.0004, hd, 0.42 if (h16 & 1) == 0 else -0.42, 9900 + bar * 31 + h16)

		# 2. Electrified 16th-note octaving overdriven bassline
		for b16 in range(16):
			var bt: float = bar_t + float(b16) * 0.125
			var f_b: float = root_f * (2.0 if ((b16 & 1) == 1) else 1.0)
			var b_amp: float = 0.42 if (b16 % 4 == 0) else 0.28
			_add_ring_bass_note(buf_l, buf_r, sr, bt, 0.115, f_b, b_amp, 1.25)

		# 3. Massive harmonic brass swells every half-bar!
		var sc: PackedFloat32Array = swell_chords[bar]
		for ci in range(sc.size()):
			var cpan: float = lerpf(-0.68, 0.68, float(ci) / 3.0)
			_add_ring_brass_note(buf_l, buf_r, sr, bar_t + 0.000, 0.92, sc[ci], 0.22, cpan, 1.05, 0.075)
			_add_ring_brass_note(buf_l, buf_r, sr, bar_t + 1.000, 0.92, sc[ci], 0.20, -cpan, 1.10, 0.065)

		# 4. Electrified soaring counter-melody weaving L <-> R!
		var lm: PackedFloat32Array = lead_bars[bar]
		for li in range(lm.size()):
			var lt: float = bar_t + float(li) * 0.250
			var lpan: float = -0.44 if (li & 1) == 0 else 0.44
			var ldur: float = 0.27 if (li == 4 or li == 7) else 0.23
			_add_ring_lead_note(buf_l, buf_r, sr, lt, ldur, lm[li], 0.25, lpan)

	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 0.0, 0.0, 0.0, AudioStreamWAV.LOOP_FORWARD, n)


# -----------------------------------------------------------------------------
# Surface-Matched Trainer Footsteps (`step_stone`, `step_wet_cobble`, `step_grass`)
# -----------------------------------------------------------------------------

## Crisp architectural plaza granite/cobble heel-tap with subtle urban reverb decay (0.11 s, 44.1 kHz stereo).
func _synth_step_stone() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.11, sr)
	var buf_r := _alloc_buf(0.11, sr)
	# Solid heel-impact granite body thump
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.000, 0.042, 0.0005, 225.0, 92.0, 0.011, 0.62, 0.015, 410.0, 190.0, 0.008, 0.22, 0.010)
	# Architectural stone/granite click partials
	_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0004, 0.36, 980.0, 0.42, 0.012, 2320.0, 0.32, 0.008, 4180.0, 0.20, 0.005, 0.0, 0.0, 0.0)
	# Brief dry sole grit scuff
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.028, 1650.0, 3450.0, 1250.0, 1.8, 1, 0.56, 0.0004, 0.008, 7011, 0.0, true)
	# Subtle urban plaza early reflection slap
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.80, 13500.0, 0.45, 0.22)


## Slick rainy cobblestone footstep with brief broadband micro-splash transient (0.16 s, 44.1 kHz stereo).
func _synth_step_wet_cobble() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.16, sr)
	var buf_r := _alloc_buf(0.16, sr)
	# Dampened stone cobble tap
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.000, 0.046, 0.0006, 195.0, 84.0, 0.012, 0.56, 0.017, 0.0, 0.0, 0.01, 0.0, 0.01)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0005, 0.38, 860.0, 0.34, 0.013, 2060.0, 0.24, 0.008, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	# Crisp rainy broadband micro-splash spray
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.003, 0.115, 2200.0, 6200.0, 2400.0, 1.35, 1, 0.78, 0.0025, 0.032, 7021, 0.0, false)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.008, 0.090, 920.0, 1850.0, 680.0, 1.2, 1, 0.38, 0.004, 0.028, 7023, 0.0, true)
	# 3 tiny glistening water droplet flicks panned L/R
	_add_glide2(buf_l, sr, 0.018, 0.026, 0.001, 1450.0, 2280.0, 0.012, 0.18, 0.010, 0.0, 0.0, 0.01, 0.0, 0.01)
	_add_glide2(buf_r, sr, 0.040, 0.024, 0.001, 1920.0, 2860.0, 0.011, 0.16, 0.009, 0.0, 0.0, 0.01, 0.0, 0.01)
	_add_glide2(buf_l, sr, 0.068, 0.022, 0.001, 2340.0, 3240.0, 0.010, 0.12, 0.008, 0.0, 0.0, 0.01, 0.0, 0.01)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.82, 15500.0, 0.52, 0.16)


## Soft organic park turf grass brush & cushioned earthy thud (0.14 s, 44.1 kHz stereo).
func _synth_step_grass() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.14, sr)
	var buf_r := _alloc_buf(0.14, sr)
	# Cushioned earthy turf sub-thump
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.000, 0.088, 0.0038, 122.0, 52.0, 0.024, 0.68, 0.032, 0.0, 0.0, 0.02, 0.0, 0.02)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.075, 480.0, 320.0, 160.0, 0.9, 0, 0.54, 0.004, 0.026, 7031, 0.0, true)
	# Organic grass-blade rustle/brush
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.006, 0.115, 1850.0, 3850.0, 1550.0, 1.35, 1, 0.66, 0.014, 0.040, 7035, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.80, 9200.0, 0.50, 0.08)


# -----------------------------------------------------------------------------
# Squad Deploy, Recall, Command & Synchro Shift SFX
# -----------------------------------------------------------------------------

## Crisp Leica shutter-aperture snap + rising resonant harmonic pop when a Scanmon materializes (0.34 s, 44.1 kHz stereo).
func _synth_squad_deploy() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.34, sr)
	var buf_r := _alloc_buf(0.34, sr)
	# 1. Precision Leica aperture leaf metallic snap @ t = 0.000s
	_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0004, -0.35, 1740.0, 0.52, 0.006, 3480.0, 0.40, 0.004, 5620.0, 0.26, 0.0028, 0.0, 0.0, 0.0)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.018, 2800.0, 5800.0, 2200.0, 2.0, 1, 0.58, 0.0003, 0.005, 7111, -0.22, false)
	# 2. Rising optical materialization glide
	_add_glide2(buf_l, sr, 0.016, 0.16, 0.006, 329.63, 659.25, 0.048, 0.44, 0.072, 493.88, 987.77, 0.052, 0.28, 0.062)
	_add_glide2(buf_r, sr, 0.016, 0.16, 0.006, 331.40, 662.40, 0.048, 0.44, 0.072, 491.80, 983.50, 0.052, 0.28, 0.062)
	# 3. Tactile elastic pop + sparkling Cmaj7 materialization chime @ t = 0.068s
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.066, 0.12, 0.0012, 145.0, 320.0, 0.022, 0.72, 0.042, 320.0, 118.0, 0.036, 0.34, 0.038)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.072, 0.0018, 0.68, 523.25, 0.38, 0.14, 659.25, 0.34, 0.13, 783.99, 0.30, 0.11, 1046.50, 0.24, 0.095)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.064, 0.14, 2400.0, 6200.0, 3200.0, 1.9, 1, 0.28, 0.006, 0.045, 7115, 0.25, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 17000.0, 0.58, 0.14)


## Smooth downward magnetic/optical zip returning a Scanmon to standby (0.28 s, 44.1 kHz stereo).
func _synth_squad_recall() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.28, sr)
	var buf_r := _alloc_buf(0.28, sr)
	# Smooth downward magnetic/optical frequency zip
	_add_glide2(buf_l, sr, 0.002, 0.21, 0.008, 1318.51, 311.13, 0.078, 0.52, 0.095, 1975.53, 466.16, 0.072, 0.30, 0.082)
	_add_glide2(buf_r, sr, 0.002, 0.21, 0.008, 1324.20, 312.80, 0.078, 0.52, 0.095, 1968.40, 464.00, 0.072, 0.30, 0.082)
	# Downward optical suction whoosh
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.004, 0.19, 4400.0, 1650.0, 460.0, 1.75, 1, 0.48, 0.012, 0.065, 7121, 0.0, true)
	# Crisp magnetic latch detent click confirming standby dock @ t = 0.205s
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.202, 0.048, 0.0006, 240.0, 110.0, 0.012, 0.42, 0.016, 0.0, 0.0, 0.01, 0.0, 0.01)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.205, 0.0006, 0.35, 1240.0, 0.44, 0.016, 2480.0, 0.28, 0.010, 4120.0, 0.14, 0.006, 0.0, 0.0, 0.0)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 16000.0, 0.52, 0.12)


## Decisive metallic whistle-chime tactical order cue (`FOCUS` / `BURST`) (0.26 s, 44.1 kHz stereo).
func _synth_squad_command() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.26, sr)
	var buf_r := _alloc_buf(0.26, sr)
	# Note 1: Crisp metallic D5 pickup @ t = 0.000s
	_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0010, -0.45, 587.33, 0.46, 0.055, 1174.66, 0.34, 0.042, 1618.70, 0.20, 0.026, 2349.32, 0.12, 0.018)
	_add_glide2(buf_l, sr, 0.002, 0.065, 0.003, 1174.66, 1318.51, 0.024, 0.22, 0.032, 0.0, 0.0, 0.02, 0.0, 0.02)
	_add_glide2(buf_r, sr, 0.002, 0.065, 0.003, 1178.00, 1322.50, 0.024, 0.22, 0.032, 0.0, 0.0, 0.02, 0.0, 0.02)
	# Note 2: Decisive authoritative rising fifth A5 metallic whistle-chime @ t = 0.068s
	_add_modal4_stereo(buf_l, buf_r, sr, 0.068, 0.0010, 0.55, 880.00, 0.56, 0.105, 1760.00, 0.40, 0.082, 2425.28, 0.24, 0.054, 3520.00, 0.14, 0.036)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.066, 0.068, 2200.0, 4100.0, 2100.0, 2.4, 1, 0.34, 0.002, 0.022, 7131, 0.18, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 16800.0, 0.55, 0.14)


## Sleek stereo whoosh + harmonic lock-in chime for Trainer <-> Creature Synchro Shift (`[V]`) (0.38 s, 44.1 kHz stereo).
func _synth_synchro_shift() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.38, sr)
	var buf_r := _alloc_buf(0.38, sr)
	# 1. Sleek sweeping L -> R stereo camera-swoop whoosh
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.20, 280.0, 2650.0, 740.0, 1.5, 1, 0.72, 0.026, 0.062, 7141, -0.62, true)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.048, 0.19, 640.0, 3950.0, 1120.0, 1.65, 1, 0.64, 0.024, 0.058, 7145, 0.64, false)
	# 2. Silky neural phase-glide bridging Trainer and Scanmon perspective
	_add_glide2(buf_l, sr, 0.012, 0.18, 0.014, 246.94, 493.88, 0.068, 0.36, 0.082, 392.00, 783.99, 0.072, 0.28, 0.074)
	_add_glide2(buf_r, sr, 0.012, 0.18, 0.014, 248.40, 496.50, 0.068, 0.36, 0.082, 390.20, 780.40, 0.072, 0.28, 0.074)
	# 3. Crystalline harmonic lock-in chime @ t = 0.132s (G5 + B5 + D6 + G6 wide stereo halo!)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.130, 0.12, 0.002, 196.00, 98.00, 0.032, 0.44, 0.045, 0.0, 0.0, 0.02, 0.0, 0.02)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.134, 0.0018, 0.74, 783.99, 0.44, 0.14, 987.77, 0.36, 0.13, 1174.66, 0.30, 0.11, 1567.98, 0.20, 0.09)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 17200.0, 0.65, 0.15)


# -----------------------------------------------------------------------------
# NPC Dialogue Chimes & Quest Complete Fanfare
# -----------------------------------------------------------------------------

## Warm double-note Leica editorial chime on opening NPC dialogue (0.24 s, 44.1 kHz stereo).
func _synth_npc_dialogue_open() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.24, sr)
	var buf_r := _alloc_buf(0.24, sr)
	# Subtle precision rangefinder detent micro-click
	_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0004, -0.25, 1920.0, 0.26, 0.004, 3840.0, 0.14, 0.0025, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	# Warm double-note editorial chime: E5 -> B5
	_add_modal4_stereo(buf_l, buf_r, sr, 0.003, 0.0020, -0.36, 659.25, 0.50, 0.090, 1318.51, 0.26, 0.062, 1977.76, 0.12, 0.038, 0.0, 0.0, 0.0)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.072, 0.0022, 0.42, 987.77, 0.56, 0.115, 1975.53, 0.30, 0.082, 2963.30, 0.14, 0.048, 0.0, 0.0, 0.0)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.82, 14500.0, 0.48, 0.13)


## Tactile soft click-chime on dialogue choice selection (0.10 s, 44.1 kHz stereo).
func _synth_npc_dialogue_select() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.10, sr)
	var buf_r := _alloc_buf(0.10, sr)
	# Soft mechanical detent click + warm harmonic confirmation tone
	_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0005, 0.32, 1520.0, 0.40, 0.0045, 3180.0, 0.20, 0.0028, 880.00, 0.54, 0.036, 1318.51, 0.32, 0.028)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.010, 1800.0, 2900.0, 1400.0, 2.2, 1, 0.22, 0.0004, 0.003, 7201, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.80, 13500.0, 0.36, 0.08)


## Uplifting 4-note arpeggiated ceramic-and-brass accomplishment fanfare (1.05 s, 44.1 kHz stereo).
func _synth_quest_complete_chime() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(1.05, sr)
	var buf_r := _alloc_buf(1.05, sr)

	var notes: PackedFloat32Array = [523.25, 659.25, 783.99, 1046.50] # C5 -> E5 -> G5 -> C6
	var times: PackedFloat32Array = [0.004, 0.102, 0.202, 0.310]
	var pans: PackedFloat32Array = [-0.48, -0.16, 0.18, 0.52]
	for i in range(4):
		var f0: float = notes[i]
		var amp_i: float = 0.72 + float(i) * 0.08
		# Hollow glazed stoneware ceramic chime layer
		_add_modal4_stereo(
			buf_l, buf_r, sr, times[i], 0.0024, pans[i],
			f0 * 0.500, amp_i * 0.22, 0.18,
			f0 * 1.000, amp_i * 0.52, 0.26,
			minf(f0 * 2.756, 14500.0), amp_i * 0.22, 0.11,
			minf(f0 * 4.000, 16000.0), amp_i * 0.10, 0.065
		)
		# Warm companion brass harmonic bloom an octave below
		_add_modal4_stereo(
			buf_l, buf_r, sr, times[i] + 0.004, 0.010, -pans[i] * 0.55,
			f0 * 0.500, amp_i * 0.30, 0.28,
			f0 * 1.000, amp_i * 0.24, 0.22,
			f0 * 1.500, amp_i * 0.14, 0.16,
			0.0, 0.0, 0.0
		)

	# Warm radiant Cmaj9 final resolution bloom @ t = 0.315s
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.312, 0.52, 0.014, 130.81, 130.81, 0.05, 0.40, 0.30, 261.63, 261.63, 0.05, 0.22, 0.26)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.320, 0.012, 0.66, 783.99, 0.30, 0.42, 987.77, 0.26, 0.38, 1174.66, 0.22, 0.32, 1567.98, 0.16, 0.24)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.310, 0.64, 3400.0, 7200.0, 4200.0, 1.9, 1, 0.16, 0.032, 0.24, 7251, 0.0, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 16800.0, 0.62, 0.15)


# -----------------------------------------------------------------------------
# Kaiju Weakpoint Armor Shatter (`boss_part_break`)
# -----------------------------------------------------------------------------

## Massive multi-layered cast-iron/glass/brass armor fracture + resonant sub-drop + crystalline debris shimmer (0.92 s, 44.1 kHz stereo).
func _synth_boss_part_break() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.92, sr)
	var buf_r := _alloc_buf(0.92, sr)

	# Layer 1: Seismic Kaiju resonant sub-drop (168 -> 36 Hz)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.000, 0.58, 0.0012, 168.0, 36.0, 0.088, 0.98, 0.19, 336.0, 74.0, 0.062, 0.46, 0.12)

	# Layer 2: Heavy cast-iron & brass plate fracture clang + stress crunch
	_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0008, 0.68, 248.0, 0.52, 0.22, 594.0, 0.46, 0.17, 1188.0, 0.38, 0.13, 2245.0, 0.26, 0.085)
	_add_modal2(buf_r, sr, 0.001, 0.0012, 602.0, 0.30, 0.16, 1204.0, 0.24, 0.12)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.16, 1850.0, 5800.0, 920.0, 1.35, 1, 0.92, 0.0005, 0.045, 7301, 0.0, false)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.008, 0.32, 480.0, 260.0, 95.0, 0.95, 0, 0.62, 0.006, 0.11, 7302, 0.0, true)

	# Layer 3: Monumental brass armor resonance ring (D3 + A3 + D4 + A4)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.022, 0.016, -0.62, 146.83, 0.42, 0.36, 220.00, 0.36, 0.32, 293.66, 0.30, 0.26, 440.00, 0.20, 0.20)

	# Layer 4: 14-piece cascading crystalline glass & cast-iron debris shower panning wide stereo!
	var dt_arr: PackedFloat32Array = [0.014, 0.032, 0.054, 0.078, 0.106, 0.138, 0.174, 0.214, 0.258, 0.308, 0.364, 0.424, 0.490, 0.562]
	var df_arr: PackedFloat32Array = [1920.0, 2840.0, 1480.0, 3420.0, 2380.0, 4120.0, 1760.0, 3180.0, 2640.0, 3860.0, 2120.0, 3540.0, 2960.0, 4380.0]
	var dp_arr: PackedFloat32Array = [-0.78, 0.72, -0.46, 0.80, -0.64, 0.54, -0.82, 0.68, -0.52, 0.76, -0.60, 0.48, -0.70, 0.62]
	for si in range(14):
		var f0: float = df_arr[si]
		var amp_s: float = 0.34 - float(si) * 0.014
		var ratio_m: float = 1.49 if (si & 1) == 0 else 2.38 # Alternate crystalline glass & cast-iron shards
		_add_modal4_stereo(
			buf_l, buf_r, sr, dt_arr[si], 0.0006, dp_arr[si],
			f0, amp_s, 0.062,
			minf(f0 * ratio_m, 14500.0), amp_s * 0.58, 0.042,
			minf(f0 * 2.005, 16000.0), amp_s * 0.30, 0.028,
			0.0, 0.0, 0.0
		)

	# Layer 5: Crystalline debris air shimmer tail
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.085, 0.76, 4200.0, 8800.0, 3600.0, 2.0, 1, 0.24, 0.042, 0.28, 7350, 0.0, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.91, 17500.0, 0.72, 0.17)


# -----------------------------------------------------------------------------
# 14 Distinct Material-Timbre Species Cries (44.1 kHz Stereo HD, 0 Clips!)
# -----------------------------------------------------------------------------

## 1. Kilnmug: Hollow warm stoneware glaze chime + cheerful espresso steam puff (0.48 s).
func _synth_cry_kilnmug() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.48, sr)
	var buf_r := _alloc_buf(0.48, sr)
	# Cheerful rising fifth stoneware mug chime: D5 -> A5
	_add_ceramic_note(buf_l, buf_r, sr, 0.004, 587.33, 0.84, 0.85, 8011)
	_add_ceramic_note(buf_l, buf_r, sr, 0.112, 880.00, 0.96, 1.05, 8012)
	# Cheerful warm steam puff with gentle hollow spout whistle formant
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.195, 0.25, 1650.0, 4400.0, 1550.0, 1.65, 1, 0.58, 0.022, 0.085, 8015, 0.0, true)
	_add_glide2(buf_l, sr, 0.205, 0.18, 0.018, 783.99, 932.33, 0.07, 0.18, 0.065, 0.0, 0.0, 0.04, 0.0, 0.04)
	_add_glide2(buf_r, sr, 0.205, 0.18, 0.018, 787.20, 936.10, 0.07, 0.18, 0.065, 0.0, 0.0, 0.04, 0.0, 0.04)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 14500.0, 0.55, 0.14)


## 2. Voltcoil: Springy boing-twang + crackling electric spark zip (0.46 s).
func _synth_cry_voltcoil() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.46, sr)
	var buf_r := _alloc_buf(0.46, sr)
	# Playful helical spring FM boing-twang + elastic upward bounce
	_add_spring_pluck(buf_l, buf_r, sr, 0.002, 329.63, 0.88, 0.28)
	_add_glide2(buf_l, sr, 0.048, 0.16, 0.004, 246.94, 587.33, 0.045, 0.42, 0.072, 493.88, 1174.66, 0.042, 0.22, 0.055)
	_add_glide2(buf_r, sr, 0.048, 0.16, 0.004, 248.80, 591.20, 0.045, 0.42, 0.072, 491.40, 1169.00, 0.042, 0.22, 0.055)
	_add_spring_pluck(buf_l, buf_r, sr, 0.155, 493.88, 0.92, 0.26)
	# Crackling stereo electric spark zip panning L -> R
	var st_arr: PackedFloat32Array = [0.120, 0.165, 0.212, 0.260, 0.312, 0.365]
	var sf_arr: PackedFloat32Array = [3400.0, 5200.0, 4100.0, 6400.0, 4800.0, 7200.0]
	for i in range(6):
		var pan_s: float = lerpf(-0.72, 0.72, float(i) / 5.0)
		_add_svf_noise_stereo(buf_l, buf_r, sr, st_arr[i], 0.022, sf_arr[i], sf_arr[i] * 1.25, sf_arr[i] * 0.65, 2.4, 1, 0.68 - float(i) * 0.06, 0.0004, 0.007, 8021 + i * 13, pan_s, false)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.110, 0.010, 0.45, 120.0, 0.28, 0.16, 240.0, 0.18, 0.14, 360.0, 0.10, 0.10, 0.0, 0.0, 0.0)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 16800.0, 0.55, 0.13)


## 3. Plushdamper: Cozy felt bass-boop + squeaky fabric bounce (0.44 s).
func _synth_cry_plushdamper() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.44, sr)
	var buf_r := _alloc_buf(0.44, sr)
	# Cozy cushioned felt bass-boop (2-beat warm plush hop)
	_add_felt_pat(buf_l, buf_r, sr, 0.004, 152.0, 88.0, 0.90, 8031)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.138, 0.22, 0.004, 124.0, 212.0, 0.036, 0.82, 0.072, 212.0, 108.0, 0.065, 0.52, 0.078)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.132, 0.15, 580.0, 390.0, 190.0, 0.9, 0, 0.46, 0.008, 0.052, 8032, 0.0, true)
	# Endearing squeaky plush-fabric chirp on the bounce!
	_add_glide2(buf_l, sr, 0.148, 0.11, 0.006, 1140.0, 1820.0, 0.032, 0.34, 0.038, 1820.0, 1340.0, 0.055, 0.18, 0.042)
	_add_glide2(buf_r, sr, 0.151, 0.11, 0.006, 1152.0, 1838.0, 0.032, 0.34, 0.038, 1836.0, 1352.0, 0.055, 0.18, 0.042)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 9200.0, 0.42, 0.12)


## 4. Lumenfacet: Shimmering crystalline glass harmonic triad (0.52 s).
func _synth_cry_lumenfacet() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.52, sr)
	var buf_r := _alloc_buf(0.52, sr)
	# Shimmering F#maj crystalline glass harmonic triad + high octave prism crown
	var notes: PackedFloat32Array = [739.99, 932.33, 1108.73, 1479.98] # F#5, A#5, C#6, F#6
	var times: PackedFloat32Array = [0.004, 0.058, 0.114, 0.180]
	var pans: PackedFloat32Array = [-0.62, -0.18, 0.24, 0.68]
	for i in range(4):
		var f0: float = notes[i]
		var amp_i: float = 0.72 + float(i) * 0.06
		_add_modal4_stereo(
			buf_l, buf_r, sr, times[i], 0.006, pans[i],
			f0 * 1.0000, amp_i * 0.50, 0.24,
			f0 * 1.0036, amp_i * 0.30, 0.22,
			minf(f0 * 2.0000, 15000.0), amp_i * 0.26, 0.17,
			minf(f0 * 3.0080, 16500.0), amp_i * 0.14, 0.12
		)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.040, 0.42, 3800.0, 7800.0, 4600.0, 2.3, 1, 0.18, 0.06, 0.15, 8041, 0.0, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.85, 17500.0, 0.68, 0.16)


## 5. Steel-Kilnmug: Ringing brushed stainless steel tumbler ping (0.48 s).
func _synth_cry_steel_kilnmug() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.48, sr)
	var buf_r := _alloc_buf(0.48, sr)
	# Twin stainless steel insulated tumbler strikes (Bb4 body -> F5 bright rim)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.002, 0.0010, -0.44, 466.16, 0.54, 0.19, 1109.5, 0.36, 0.14, 1798.4, 0.24, 0.095, 2526.0, 0.14, 0.060)
	_add_modal2(buf_r, sr, 0.003, 0.0014, 1114.2, 0.22, 0.13, 1805.0, 0.15, 0.088)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.104, 0.0009, 0.54, 698.46, 0.62, 0.24, 1662.3, 0.42, 0.18, 2696.0, 0.28, 0.12, 3785.0, 0.16, 0.075)
	_add_modal2(buf_r, sr, 0.105, 0.0012, 1669.0, 0.26, 0.17, 2705.5, 0.18, 0.11)
	# Cool brushed-steel transient scrape
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.024, 3200.0, 6800.0, 2600.0, 2.2, 1, 0.42, 0.0004, 0.007, 8051, -0.2, false)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.102, 0.026, 3800.0, 7400.0, 3000.0, 2.3, 1, 0.46, 0.0004, 0.008, 8052, 0.25, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 17200.0, 0.58, 0.15)


## 6. Shutterhop: Iconic mechanical 35mm SLR mirror slap + lively film wind chirp (0.46 s).
func _synth_cry_shutterhop() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.46, sr)
	var buf_r := _alloc_buf(0.46, sr)
	# 1. Iconic 35mm SLR focal-plane curtain & mirror slap (0.000 / 0.026 / 0.068 s)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.000, 0.032, 0.0005, 315.0, 140.0, 0.009, 0.62, 0.012, 0.0, 0.0, 0.01, 0.0, 0.01)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0004, -0.38, 1480.0, 0.58, 0.006, 2980.0, 0.44, 0.004, 4920.0, 0.34, 0.0028, 7650.0, 0.18, 0.0018)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.014, 3400.0, 6200.0, 2600.0, 2.0, 1, 0.68, 0.0003, 0.004, 8061, -0.3, false)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.026, 0.0004, 0.42, 1880.0, 0.54, 0.005, 3660.0, 0.40, 0.0035, 5880.0, 0.28, 0.0024, 0.0, 0.0, 0.0)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.068, 0.0005, 0.18, 1240.0, 0.40, 0.008, 2680.0, 0.28, 0.005, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	# 2. Playful motorized film-advance ratchet zip + cheerful rising chirp (0.115..0.38 s)
	for ri in range(7):
		var rt: float = 0.115 + float(ri) * 0.028
		var rf: float = 1750.0 + float(ri) * 260.0
		var rpan: float = lerpf(-0.48, 0.52, float(ri) / 6.0)
		_add_modal4_stereo(buf_l, buf_r, sr, rt, 0.0004, rpan, rf, 0.32, 0.006, rf * 1.92, 0.20, 0.004, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
		_add_svf_noise_stereo(buf_l, buf_r, sr, rt, 0.012, rf * 1.2, rf * 1.6, rf * 0.9, 2.5, 1, 0.24, 0.0004, 0.004, 8065 + ri, rpan, false)
	_add_glide2(buf_l, sr, 0.125, 0.24, 0.008, 523.25, 1046.50, 0.075, 0.42, 0.11, 783.99, 1567.98, 0.078, 0.24, 0.09)
	_add_glide2(buf_r, sr, 0.125, 0.24, 0.008, 526.00, 1051.50, 0.075, 0.42, 0.11, 780.40, 1560.50, 0.078, 0.24, 0.09)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.89, 17500.0, 0.45, 0.11)


## 7. Lacelope: Rubbery court-sneaker chirp + bouncy EVA-foam stride (0.44 s).
func _synth_cry_lacelope() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.44, sr)
	var buf_r := _alloc_buf(0.44, sr)
	# Stride 1: Elastic sneaker foam bounce + sharp court rubber squeak
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.002, 0.15, 0.002, 96.0, 238.0, 0.030, 0.84, 0.048, 238.0, 92.0, 0.052, 0.44, 0.052)
	_add_glide2(buf_l, sr, 0.022, 0.082, 0.004, 2120.0, 3220.0, 0.026, 0.36, 0.028, 3220.0, 2460.0, 0.040, 0.20, 0.028)
	_add_glide2(buf_r, sr, 0.024, 0.082, 0.004, 2145.0, 3255.0, 0.026, 0.36, 0.028, 3250.0, 2485.0, 0.040, 0.20, 0.028)
	# Stride 2: Higher exuberant sneaker hop + playful double court chirp!
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.180, 0.18, 0.002, 118.0, 290.0, 0.032, 0.88, 0.056, 290.0, 112.0, 0.056, 0.46, 0.058)
	_add_glide2(buf_l, sr, 0.198, 0.095, 0.004, 2460.0, 3680.0, 0.030, 0.40, 0.034, 3680.0, 2820.0, 0.044, 0.22, 0.034)
	_add_glide2(buf_r, sr, 0.200, 0.095, 0.004, 2488.0, 3720.0, 0.030, 0.40, 0.034, 3715.0, 2850.0, 0.044, 0.22, 0.034)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.045, 720.0, 480.0, 260.0, 1.2, 0, 0.34, 0.002, 0.016, 8071, -0.25, true)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.178, 0.050, 780.0, 520.0, 280.0, 1.2, 0, 0.36, 0.002, 0.018, 8072, 0.25, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 12500.0, 0.48, 0.12)


## 8. Verdelume: Warm brass toggle-switch click + glowing emerald-glass filament hum (0.50 s).
func _synth_cry_verdelume() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.50, sr)
	var buf_r := _alloc_buf(0.50, sr)
	# Vintage brass toggle-switch double detent snap
	_add_modal4_stereo(buf_l, buf_r, sr, 0.000, 0.0004, -0.30, 1620.0, 0.48, 0.006, 3240.0, 0.36, 0.004, 5120.0, 0.22, 0.0028, 0.0, 0.0, 0.0)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.034, 0.0003, 0.34, 2040.0, 0.58, 0.007, 4080.0, 0.42, 0.0045, 6240.0, 0.24, 0.003, 0.0, 0.0, 0.0)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.033, 0.014, 2600.0, 5200.0, 2100.0, 2.2, 1, 0.48, 0.0003, 0.004, 8081, 0.2, false)
	# Glowing warm tungsten filament hum + radiant emerald glass dome chime
	_add_modal2(buf_l, sr, 0.038, 0.042, 120.0, 0.36, 0.26, 240.0, 0.20, 0.22)
	_add_modal2(buf_r, sr, 0.038, 0.042, 120.6, 0.36, 0.26, 241.2, 0.20, 0.22)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.042, 0.016, 0.64, 659.25, 0.46, 0.24, 987.77, 0.38, 0.22, 1318.51, 0.28, 0.17, 1661.22, 0.18, 0.13)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 15500.0, 0.58, 0.15)


## 9. Tockwind: Intricate rapid pocket-watch escapement ticks + miniature Westminster bell chime (0.56 s).
func _synth_cry_tockwind() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.56, sr)
	var buf_r := _alloc_buf(0.56, sr)
	# 6 crisp rapid Swiss pocket-watch escapement tick-tocks panning subtly L <-> R
	for ti in range(6):
		var tt: float = float(ti) * 0.042
		var is_tock: bool = (ti & 1) == 1
		var tf: float = 3420.0 if is_tock else 2840.0
		var tpan: float = 0.42 if is_tock else -0.42
		_add_modal4_stereo(buf_l, buf_r, sr, tt, 0.0003, tpan, tf, 0.48, 0.0048, tf * 1.72, 0.32, 0.0032, tf * 2.48, 0.18, 0.0022, 0.0, 0.0, 0.0)
		_add_svf_noise_stereo(buf_l, buf_r, sr, tt, 0.009, 3600.0, 6400.0, 2800.0, 2.4, 1, 0.32, 0.0002, 0.0028, 8091 + ti, tpan, false)
	# Iconic golden pocket-watch Westminster bell quarter-chime (G#5 -> F#5 -> E5)
	var bell_f: PackedFloat32Array = [830.61, 739.99, 659.25]
	var bell_t: PackedFloat32Array = [0.258, 0.338, 0.418]
	var bell_p: PackedFloat32Array = [-0.46, 0.46, 0.0]
	for bi in range(3):
		var bf: float = bell_f[bi]
		_add_modal4_stereo(buf_l, buf_r, sr, bell_t[bi], 0.0014, bell_p[bi], bf, 0.56, 0.15, bf * 2.000, 0.34, 0.11, bf * 2.404, 0.22, 0.082, bf * 3.005, 0.14, 0.058)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 17000.0, 0.56, 0.15)


## 10. Strumhollow: Warm plucked acoustic Sitka spruce guitar chord flourish (0.54 s).
func _synth_cry_strumhollow() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.54, sr)
	var buf_r := _alloc_buf(0.54, sr)
	# Expressive 6-string strummed acoustic Gmaj9 chord flourish across Sitka spruce soundboard!
	var str_f: PackedFloat32Array = [196.00, 293.66, 392.00, 493.88, 587.33, 880.00]
	var str_t: PackedFloat32Array = [0.004, 0.026, 0.050, 0.076, 0.104, 0.136]
	for si in range(6):
		var f0: float = str_f[si]
		var pan_s: float = lerpf(-0.56, 0.58, float(si) / 5.0)
		var amp_s: float = 0.46 + float(si) * 0.03
		_add_modal4_stereo(
			buf_l, buf_r, sr, str_t[si], 0.0022, pan_s,
			f0 * 1.000, amp_s * 0.68, 0.28,
			f0 * 2.001, amp_s * 0.38, 0.19,
			f0 * 3.004, amp_s * 0.22, 0.12,
			minf(f0 * 4.010, 12000.0), amp_s * 0.11, 0.068
		)
	# Warm Sitka spruce hollow soundbox cavity thump + pick brush transient
	_add_modal2(buf_l, sr, 0.004, 0.006, 110.0, 0.28, 0.14, 220.0, 0.16, 0.11)
	_add_modal2(buf_r, sr, 0.004, 0.006, 110.5, 0.28, 0.14, 221.0, 0.16, 0.11)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.002, 0.14, 1800.0, 3600.0, 1400.0, 1.8, 1, 0.24, 0.014, 0.045, 8101, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 13800.0, 0.54, 0.15)


## 11. Sonacush: Punchy studio headphone sub-kick + silky stereo synth sweep (0.48 s).
func _synth_cry_sonacush() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.48, sr)
	var buf_r := _alloc_buf(0.48, sr)
	# Punchy studio-monitor sub-kick double tap
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.000, 0.18, 0.0010, 168.0, 48.0, 0.036, 0.94, 0.068, 336.0, 96.0, 0.024, 0.30, 0.038)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.124, 0.16, 0.0010, 184.0, 54.0, 0.032, 0.78, 0.060, 0.0, 0.0, 0.02, 0.0, 0.02)
	# Silky wide-stereo harmonic synth sweep rising smoothly C4->G4 & E4->C5!
	_add_glide2(buf_l, sr, 0.028, 0.40, 0.045, 261.63, 392.00, 0.14, 0.44, 0.20, 329.63, 523.25, 0.15, 0.36, 0.18)
	_add_glide2(buf_r, sr, 0.028, 0.40, 0.045, 263.40, 394.60, 0.14, 0.44, 0.20, 327.60, 520.20, 0.15, 0.36, 0.18)
	_add_glide2(buf_l, sr, 0.060, 0.36, 0.060, 523.25, 783.99, 0.14, 0.24, 0.16, 659.25, 1046.50, 0.15, 0.16, 0.14)
	_add_glide2(buf_r, sr, 0.060, 0.36, 0.060, 520.00, 779.20, 0.14, 0.24, 0.16, 663.00, 1052.50, 0.15, 0.16, 0.14)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.030, 0.38, 620.0, 4800.0, 1900.0, 1.85, 1, 0.30, 0.095, 0.12, 8111, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.89, 16500.0, 0.62, 0.14)


## 12. Percolark: Bubbling Italian moka pot espresso steam hiss + aluminum kettle whistle (0.54 s).
func _synth_cry_percolark() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.54, sr)
	var buf_r := _alloc_buf(0.54, sr)
	# 7 cheerful bubbling Italian moka-pot espresso percolation pops panning L <-> R
	var bub_t: PackedFloat32Array = [0.006, 0.042, 0.076, 0.114, 0.150, 0.190, 0.228]
	var bub_f: PackedFloat32Array = [540.0, 780.0, 640.0, 960.0, 720.0, 1080.0, 860.0]
	for bi in range(7):
		var target_b: PackedFloat32Array = buf_l if (bi & 1) == 0 else buf_r
		_add_glide2(target_b, sr, bub_t[bi], 0.034, 0.0015, bub_f[bi], bub_f[bi] * 1.65, 0.015, 0.34, 0.014, 0.0, 0.0, 0.01, 0.0, 0.01)
	# Pressurized espresso steam hiss
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.015, 0.34, 2400.0, 5800.0, 2600.0, 1.55, 1, 0.44, 0.035, 0.12, 8121, 0.0, false)
	# Joyful rising brushed-aluminum espresso kettle whistle!
	_add_glide2(buf_l, sr, 0.175, 0.34, 0.022, 1174.66, 1760.00, 0.095, 0.52, 0.14, 2349.32, 3520.00, 0.095, 0.18, 0.11)
	_add_glide2(buf_r, sr, 0.175, 0.34, 0.022, 1179.00, 1766.50, 0.095, 0.52, 0.14, 2341.00, 3508.00, 0.095, 0.18, 0.11)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.180, 0.30, 1600.0, 2600.0, 1900.0, 3.2, 1, 0.24, 0.030, 0.10, 8125, 0.15, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 16500.0, 0.56, 0.13)


## 13. Brothknell: Ceramic ramen bowl clink + crisp bamboo chopstick tap + cozy steam sigh (0.50 s).
func _synth_cry_brothknell() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.50, sr)
	var buf_r := _alloc_buf(0.50, sr)
	# Warm glazed stoneware ramen bowl resonant clink
	_add_ceramic_note(buf_l, buf_r, sr, 0.004, 493.88, 0.92, 1.05, 8131)
	# Crisp twin bamboo chopstick taps on bowl rim (panning L -> R)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.094, 0.0008, -0.45, 680.0, 0.56, 0.028, 2705.0, 0.32, 0.015, 5120.0, 0.12, 0.008, 0.0, 0.0, 0.0)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.162, 0.0008, 0.48, 760.0, 0.60, 0.032, 3020.0, 0.34, 0.016, 5680.0, 0.14, 0.009, 0.0, 0.0, 0.0)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.093, 0.016, 1500.0, 2400.0, 1100.0, 2.2, 1, 0.32, 0.0005, 0.005, 8133, -0.4, true)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.161, 0.016, 1650.0, 2650.0, 1200.0, 2.2, 1, 0.34, 0.0005, 0.005, 8134, 0.4, true)
	# Cozy aromatic ramen broth steam sigh!
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.205, 0.28, 1250.0, 2650.0, 740.0, 1.4, 1, 0.54, 0.042, 0.10, 8137, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.87, 14500.0, 0.54, 0.14)


## 14. Platenclack: Rapid mechanical typewriter key clatter + classic carriage return DING (0.56 s).
func _synth_cry_platenclack() -> AudioStreamWAV:
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.56, sr)
	var buf_r := _alloc_buf(0.56, sr)
	# Rapid 5-key vintage cast-iron typewriter clatter advancing across the platen!
	var kt: PackedFloat32Array = [0.000, 0.050, 0.096, 0.148, 0.196]
	var kf: PackedFloat32Array = [1420.0, 1680.0, 1540.0, 1820.0, 1610.0]
	for ki in range(5):
		var pan_k: float = lerpf(-0.48, 0.38, float(ki) / 4.0)
		# Rubber platen thump + crisp steel typebar clack
		_add_sub_punch_stereo(buf_l, buf_r, sr, kt[ki], 0.022, 0.0004, 240.0, 112.0, 0.007, 0.44, 0.009, 0.0, 0.0, 0.01, 0.0, 0.01)
		_add_modal4_stereo(buf_l, buf_r, sr, kt[ki], 0.0003, pan_k, kf[ki], 0.52, 0.006, kf[ki] * 2.18, 0.38, 0.004, kf[ki] * 3.62, 0.22, 0.0025, 0.0, 0.0, 0.0)
		_add_svf_noise_stereo(buf_l, buf_r, sr, kt[ki], 0.014, 2600.0, 5600.0, 2000.0, 2.0, 1, 0.58, 0.0003, 0.004, 8141 + ki, pan_k, false)
	# Brief mechanical carriage return slide zip
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.236, 0.088, 1200.0, 2850.0, 1600.0, 2.1, 1, 0.34, 0.010, 0.032, 8149, 0.0, true)
	# Classic bright brass typewriter carriage return DING! @ t = 0.298s
	_add_modal4_stereo(buf_l, buf_r, sr, 0.298, 0.0007, 0.56, 2093.00, 0.68, 0.18, 4192.00, 0.38, 0.13, 6294.00, 0.22, 0.085, 8410.00, 0.10, 0.048)
	_add_modal2(buf_r, sr, 0.299, 0.0010, 2099.50, 0.34, 0.17, 4205.00, 0.18, 0.12)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.89, 17500.0, 0.50, 0.13)


## Human Trainer 3-Hit Martial-Arts Punch Exhalation ("Huss! Huss! HUSS!!") + crisp fist snap (0.24-0.30 s, stereo).
func _synth_trainer_huss(combo_step: int) -> AudioStreamWAV:
	var step_i: int = clampi(combo_step, 1, 3)
	var sr: int = SAMPLE_RATE
	var dur: float = 0.30 if step_i == 3 else 0.23
	var buf_l := _alloc_buf(dur, sr)
	var buf_r := _alloc_buf(dur, sr)
	var pitch_k: float = 1.0 if step_i == 1 else (1.10 if step_i == 2 else 1.24)
	var punch_gain: float = 0.72 if step_i == 1 else (0.80 if step_i == 2 else 0.94)
	var seed_base: int = 9210 + step_i * 37
	# 1. Crisp boxing fist wind-whoosh + glottal "H-" onset @ 0.000s
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.000, 0.055, 780.0 * pitch_k, 2100.0 * pitch_k, 1450.0, 1.8, 1, 0.44 * punch_gain, 0.003, 0.022, seed_base, -0.18, true)
	# 2. Tight chesty martial-arts "-UH-" vocal formant + sub-chest punch @ 0.014s
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.014, 0.075, 0.002, 188.0 * pitch_k, 108.0 * pitch_k, 0.020, 0.58 * punch_gain, 0.026, 0.0, 0.0, 0.02, 0.0, 0.02)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.016, 0.0035, 0.12, 540.0 * pitch_k, 0.42 * punch_gain, 0.042, 1140.0 * pitch_k, 0.30 * punch_gain, 0.036, 2450.0 * pitch_k, 0.16 * punch_gain, 0.024, 0.0, 0.0, 0.0)
	# 3. Sharp rhythmic boxing exhale "-SS!" sibilant snap @ 0.048s (longer & stronger on combo hit 3!)
	var hiss_dur: float = 0.155 if step_i == 3 else 0.095
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.046, hiss_dur, 4600.0, 6900.0, 2600.0, 2.3, 1, 0.68 * punch_gain, 0.004, 0.042 if step_i == 3 else 0.028, seed_base + 11, 0.14, false)
	# 4. Crisp kinetic leather-impact thwack on hit 3 finisher!
	if step_i == 3:
		_add_sub_punch_stereo(buf_l, buf_r, sr, 0.038, 0.11, 0.001, 145.0, 64.0, 0.030, 0.68, 0.048, 0.0, 0.0, 0.02, 0.0, 0.02)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 16800.0, 0.52, 0.13)


# =============================================================================
# Section F: the creature reveal in the scan flow, one cue per beat
# =============================================================================

func _synth_reveal_charge() -> AudioStreamWAV:
	# A low swell that keeps rising while the creature is still only a shape (1.6 s).
	var sr: int = SAMPLE_RATE_WARM
	var buf_l := _alloc_buf(1.60, sr)
	var buf_r := _alloc_buf(1.60, sr)
	var n: int = buf_l.size()
	var lut: PackedFloat32Array = _sin_lut
	var f2l: float = float(LUT_SIZE) / float(sr)
	var inv_n: float = 1.0 / float(n)
	var p_a: float = 0.0
	var p_b: float = 0.0
	var p_c: float = 0.0
	var env: float = 0.0
	var f: float = 55.0
	for i in range(n):
		if (i & 15) == 0:
			var u: float = float(i) * inv_n
			# Present from the first beat on (the tell lasts 0.6 s of this cue), still rising to
			# the same peak.
			env = pow(u, 1.25) * (1.0 - smoothstep(0.90, 1.0, u)) * 0.5
			f = lerpf(55.0, 82.41, u * u)
		var body: float = lut[int(p_a) & LUT_MASK] * 0.60 + lut[int(p_c) & LUT_MASK] * 0.10
		buf_l[i] += (body + lut[int(p_b) & LUT_MASK] * 0.26) * env
		buf_r[i] += (body + lut[(int(p_b) + 640) & LUT_MASK] * 0.26) * env
		p_a += f * f2l
		p_b += f * 2.004 * f2l
		p_c += f * 3.0 * f2l
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.10, 1.45, 220.0, 900.0, 3600.0, 1.6, 1, 0.20, 1.25, 0.20, 4101, 0.0, true)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.80, 7000.0, 0.55, 0.10)


func _synth_reveal_rarity(tier_index: int) -> AudioStreamWAV:
	# The rarity is heard before the creature is seen: one struck note for a common creature,
	# one more note for each tier above it, ending on a held chord with a low hit for the top two.
	var tier: int = clampi(tier_index, 0, 4)
	var sr: int = SAMPLE_RATE
	var scale: PackedFloat32Array = [392.00, 493.88, 587.33, 783.99, 987.77] # G4 B4 D5 G5 B5
	var count: int = tier + 1
	var step_s: float = 0.085
	var tail_s: float = 0.55 + float(tier) * 0.16
	var dur: float = float(count) * step_s + tail_s
	var buf_l := _alloc_buf(dur, sr)
	var buf_r := _alloc_buf(dur, sr)
	for i in range(count):
		var f0: float = scale[i]
		var t0: float = 0.004 + float(i) * step_s
		var amp: float = 0.56 + float(i) * 0.08
		var pan: float = lerpf(-0.45, 0.45, float(i) / float(maxi(1, count - 1))) if count > 1 else 0.0
		var ring: float = 0.20 + float(tier) * 0.05
		_add_modal4_stereo(
			buf_l, buf_r, sr, t0, 0.0022, pan,
			f0, amp * 0.52, ring,
			f0 * 2.0, amp * 0.26, ring * 0.8,
			minf(f0 * 2.756, 15000.0), amp * 0.14, ring * 0.45,
			minf(f0 * 4.0, 16000.0), amp * 0.07, ring * 0.3
		)
		_add_svf_noise_stereo(buf_l, buf_r, sr, t0, 0.012, 2400.0, 3200.0, 1800.0, 2.0, 1, amp * 0.12, 0.001, 0.004, 4211 + i * 13, pan, true)
	var end_t: float = 0.004 + float(count - 1) * step_s
	if tier >= 2:
		# The last note is held as a chord with the root an octave down.
		_add_modal4_stereo(buf_l, buf_r, sr, end_t + 0.012, 0.012, 0.6, 196.00, 0.30, 0.42, 392.00, 0.22, 0.38, 587.33, 0.16, 0.32, 783.99, 0.10, 0.26)
	if tier >= 3:
		_add_sub_punch_stereo(buf_l, buf_r, sr, end_t, 0.34, 0.002, 98.0, 49.0, 0.09, 0.62 + float(tier - 3) * 0.16, 0.16, 196.0, 98.0, 0.08, 0.18, 0.10)
		_add_svf_noise_stereo(buf_l, buf_r, sr, end_t + 0.02, 0.50, 5200.0, 8200.0, 3800.0, 1.2, 1, 0.10 + float(tier - 3) * 0.05, 0.03, 0.20, 4301, 0.0, false)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 13000.0, 0.60, 0.14)


func _synth_reveal_materialize() -> AudioStreamWAV:
	# The line that passes up the creature and leaves it solid: a rising sweep, then a clear ring.
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(1.25, sr)
	var buf_r := _alloc_buf(1.25, sr)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.92, 320.0, 1500.0, 7200.0, 3.2, 1, 0.42, 0.62, 0.10, 4401, -0.25, true)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.10, 0.82, 900.0, 3200.0, 9800.0, 4.0, 1, 0.20, 0.60, 0.08, 4409, 0.30, false)
	var notes: PackedFloat32Array = [293.66, 440.00, 587.33, 880.00]
	for i in range(4):
		var t0: float = 0.10 + float(i) * 0.20
		_add_modal4_stereo(buf_l, buf_r, sr, t0, 0.02, lerpf(-0.5, 0.5, float(i) / 3.0), notes[i], 0.16 + float(i) * 0.04, 0.16, notes[i] * 2.0, 0.08, 0.12, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.90, 0.003, 0.7, 1174.66, 0.46, 0.26, 1760.00, 0.24, 0.20, 2349.32, 0.14, 0.14, 587.33, 0.20, 0.30)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.90, 0.22, 0.002, 120.0, 60.0, 0.06, 0.40, 0.10, 0.0, 0.0, 0.02, 0.0, 0.02)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.84, 12500.0, 0.60, 0.14)


func _synth_reveal_impact() -> AudioStreamWAV:
	# The creature lands solid: a short pull of air, then one deep hit with a burst of air and a
	# bright crack on top, and a low tail that rolls away (0.75 s). Played lower for a rarer one.
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.75, sr)
	var buf_r := _alloc_buf(0.75, sr)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.035, 900.0, 2600.0, 6400.0, 2.2, 1, 0.16, 0.030, 0.004, 4551, 0.0, true)
	var hit: float = 0.036
	_add_sub_punch_stereo(buf_l, buf_r, sr, hit, 0.46, 0.001, 128.0, 41.0, 0.050, 0.92, 0.17, 256.0, 82.0, 0.035, 0.30, 0.07)
	_add_svf_noise_stereo(buf_l, buf_r, sr, hit, 0.05, 3200.0, 5200.0, 1500.0, 1.4, 1, 0.46, 0.001, 0.016, 4553, 0.0, true)
	_add_svf_noise_stereo(buf_l, buf_r, sr, hit + 0.01, 0.60, 2400.0, 900.0, 260.0, 1.1, 1, 0.22, 0.012, 0.24, 4557, 0.0, false)
	_add_modal4_stereo(buf_l, buf_r, sr, hit, 0.002, 0.5, 98.00, 0.30, 0.34, 146.83, 0.18, 0.28, 1174.66, 0.16, 0.10, 1760.00, 0.10, 0.08)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.90, 12500.0, 0.55, 0.14)


func _synth_reveal_name_stamp() -> AudioStreamWAV:
	# The name lands: a firm low knock with two bright notes on top.
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.62, sr)
	var buf_r := _alloc_buf(0.62, sr)
	_add_sub_punch_stereo(buf_l, buf_r, sr, 0.0, 0.20, 0.001, 150.0, 58.0, 0.035, 0.78, 0.075, 300.0, 116.0, 0.03, 0.22, 0.05)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.03, 1800.0, 2600.0, 1200.0, 1.8, 1, 0.30, 0.001, 0.010, 4501, 0.0, true)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.028, 0.003, -0.35, 587.33, 0.40, 0.22, 1174.66, 0.20, 0.16, 1618.0, 0.10, 0.09, 0.0, 0.0, 0.0)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.118, 0.003, 0.35, 880.00, 0.44, 0.26, 1760.00, 0.20, 0.18, 2425.0, 0.10, 0.10, 0.0, 0.0, 0.0)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.86, 12500.0, 0.55, 0.13)


func _synth_reveal_new_species() -> AudioStreamWAV:
	# Nobody has found this species before: a six note rise into a wide held chord (1.9 s).
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(1.90, sr)
	var buf_r := _alloc_buf(1.90, sr)
	var notes: PackedFloat32Array = [293.66, 369.99, 440.00, 587.33, 739.99, 880.00] # D4 F#4 A4 D5 F#5 A5
	for i in range(6):
		var f0: float = notes[i]
		var t0: float = 0.004 + float(i) * 0.092
		var amp: float = 0.50 + float(i) * 0.07
		var pan: float = lerpf(-0.55, 0.55, float(i) / 5.0)
		_add_modal4_stereo(
			buf_l, buf_r, sr, t0, 0.0024, pan,
			f0, amp * 0.50, 0.26,
			f0 * 2.0, amp * 0.28, 0.20,
			minf(f0 * 2.756, 15000.0), amp * 0.14, 0.11,
			f0 * 0.5, amp * 0.18, 0.24
		)
		_add_svf_noise_stereo(buf_l, buf_r, sr, t0, 0.012, 2200.0, 3000.0, 1600.0, 2.0, 1, amp * 0.12, 0.001, 0.004, 4601 + i * 17, pan, true)
	var hit: float = 0.004 + 6.0 * 0.092
	_add_sub_punch_stereo(buf_l, buf_r, sr, hit, 0.42, 0.002, 110.0, 55.0, 0.10, 0.86, 0.20, 220.0, 110.0, 0.09, 0.22, 0.12)
	_add_modal4_stereo(buf_l, buf_r, sr, hit, 0.010, 0.7, 146.83, 0.34, 0.62, 293.66, 0.30, 0.58, 440.00, 0.22, 0.52, 739.99, 0.16, 0.46)
	_add_modal4_stereo(buf_l, buf_r, sr, hit + 0.006, 0.006, -0.7, 1174.66, 0.38, 0.50, 1479.98, 0.22, 0.42, 1760.00, 0.18, 0.36, 2349.32, 0.10, 0.28)
	_add_svf_noise_stereo(buf_l, buf_r, sr, hit + 0.02, 0.90, 5600.0, 9000.0, 4200.0, 1.2, 1, 0.16, 0.04, 0.34, 4703, 0.0, false)
	for j in range(3):
		_add_modal4_stereo(buf_l, buf_r, sr, hit + 0.26 + float(j) * 0.17, 0.002, 0.8 if j % 2 == 0 else -0.8, 2349.32 + float(j) * 293.66, 0.16, 0.16, 3520.00, 0.08, 0.12, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.88, 13500.0, 0.65, 0.16)


func _synth_reveal_deal() -> AudioStreamWAV:
	# One stat or one move is dealt onto the card: a short dry flick.
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.070, sr)
	var buf_r := _alloc_buf(0.070, sr)
	_add_svf_noise_stereo(buf_l, buf_r, sr, 0.0, 0.045, 5200.0, 3400.0, 1500.0, 1.6, 1, 0.60, 0.0015, 0.011, 4801, 0.0, false)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.003, 0.0006, 0.3, 1240.0, 0.42, 0.012, 2480.0, 0.16, 0.008, 310.0, 0.24, 0.016, 0.0, 0.0, 0.0)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.78, 12000.0, 0.25, 0.0)


func _synth_reveal_ready() -> AudioStreamWAV:
	# Everything is on the card and the way into the world is open: two settled notes.
	var sr: int = SAMPLE_RATE
	var buf_l := _alloc_buf(0.58, sr)
	var buf_r := _alloc_buf(0.58, sr)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.004, 0.004, -0.3, 587.33, 0.46, 0.24, 1174.66, 0.20, 0.18, 293.66, 0.18, 0.26, 0.0, 0.0, 0.0)
	_add_modal4_stereo(buf_l, buf_r, sr, 0.120, 0.004, 0.3, 880.00, 0.50, 0.30, 1760.00, 0.20, 0.22, 440.00, 0.18, 0.30, 0.0, 0.0, 0.0)
	return _finalize_stereo_wav(buf_l, buf_r, sr, 0.82, 11500.0, 0.55, 0.13)
