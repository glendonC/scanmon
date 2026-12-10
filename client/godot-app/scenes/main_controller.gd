class_name MainController
extends Node3D
## Global-Scale Flagship Vertical Slice Orchestrator (Godot 4.7.2 Mobile / Metal 4).
## Integrates ALL 7 Core Lanes + + Expansions:
## 4-District Pure-NYC Streaming Manhattan (West Village, Wash Sq, Astor Place, N. SoHo - 282 buildings)
## Second Global City World: Tokyo - Shibuya Scramble & Cat Street (`WorldCitySwitcher`, `[G]` or Map pill)
##  - Dynamic Time-of-Day (`noon` / `morning` / `sunset` / `twilight` with glowing windows, lamps & neon, `[T]`)
##  - Real-Time LAN/WebSocket Shared Room Multiplayer (`RoomSyncClient`, `RemotePeerAvatar`, `RoomLobbyOverlay`, `[L]`)
##  - Autonomous Living NYC NPC Trainers (`Maya+Shutterhop`, `Devon+Lacelope`, `Marcus+Plushdamper`, `Clara+Verdelume`, `[F]`)
##  - AAA Action Combat Juice (3-hit combo chain, Perfect Dodge Witch-Time slow-mo & Counter-Shatter, `[Tab]` Lock-On,
##    3-pattern Rival AI, sculpted slash/shutter/coherence-break VFX, floating 3D damage popups & `D -> S+` Style Rank)
##  - Radical Clean Game-Native UI/UX & Pokémon-Style Live 3D Studio Preview Reactions/Animations/VFX
##  - Studio-Grade 44.1 kHz Stereo Adaptive Audio, Mastering Bus Chain & Phase-Locked NYC/Tokyo Combat Music Stems

const RG = preload("res://sim_core/reaction_graph.gd")
const DAGExec = preload("res://sim_core/ability_dag_executor.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const ChunkLoaderCls = preload("res://world/nyc_chunk_loader.gd")
const CitySwitcherCls = preload("res://world/world_city_switcher.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")
const CityPortalRingCls = preload("res://world/city_portal_ring.gd")
const LondonBuilderCls = preload("res://world/london_city_builder.gd")
const SeoulBuilderCls = preload("res://world/seoul_city_builder.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const VFXPoolCls = preload("res://world/reaction_vfx_pool.gd")
const PedCrowdCls = preload("res://world/pedestrian_crowd.gd")
const NPCTrainersCls = preload("res://world/nyc_npc_trainers.gd")
const GlobalCityTrainersCls = preload("res://world/global_city_trainers.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const QuestStoreCls = preload("res://sim_core/quest_store.gd")
const PlayerCtrlCls = preload("res://combat/player_controller.gd")
const TrainerCtrlCls = preload("res://combat/trainer_controller.gd")
const SquadAICls = preload("res://combat/squad_ai_controller.gd")
const RivalAICls = preload("res://combat/rival_creature_ai.gd")
const TrainerDuelCls = preload("res://combat/trainer_duel_controller.gd")
const CoopBossCls = preload("res://combat/coop_boss_controller.gd")
const CommunityEventCls = preload("res://combat/community_event_controller.gd")
const SpatialSimCls = preload("res://combat/combat_spatial_sim.gd")
const BattleCourtCls = preload("res://world/battle_court_controller.gd")
const CityCuriosityCls = preload("res://world/city_curiosity_props.gd")
const PlazaLanternCls = preload("res://world/plaza_lantern_ring.gd")
const LivingDetailerCls = preload("res://world/living_world_detailer.gd")
const PvPMatchCls = preload("res://combat/pvp_match_controller.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const HUDCls = preload("res://ui/hud.gd")
const CombatOverlayCls = preload("res://ui/combat_feedback_overlay.gd")
const MobileTouchCls = preload("res://ui/mobile_touch_controls.gd")
const PhotoModeCls = preload("res://ui/photo_mode_controller.gd")
const TitleScreenCls = preload("res://ui/title_screen.gd")
const TrainerCreatorCls = preload("res://ui/trainer_creator_screen.gd")
const NPCDialogueCls = preload("res://ui/npc_dialogue_overlay.gd")
const ScanScreenCls = preload("res://ui/scan_screen.gd")
const EmergenceScreenCls = preload("res://ui/emergence_screen.gd")
const InspectionScreenCls = preload("res://ui/inspection_screen.gd")
const SpeciesTreeCls = preload("res://ui/species_tree_overlay.gd")
const MapIntroCls = preload("res://ui/nyc_map_intro.gd")
const RoomLobbyCls = preload("res://ui/room_lobby_overlay.gd")
const DirectorCls = preload("res://ui/director_overlay.gd")
const OpticalCompanion3DCls = preload("res://creatures/optical_companion_3d.gd")
const RoomClientCls = preload("res://net/room_sync_client.gd")
const RemotePeerCls = preload("res://net/remote_peer_avatar.gd")
const AudioEngineCls = preload("res://audio/scanmon_audio_engine.gd")
const PlatformBridgeCls = preload("res://platform/platform_bridge.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")
const WorldCoordCls = preload("res://scenes/world_city_coordinator.gd")
const RoomCoordCls = preload("res://scenes/room_multiplayer_coordinator.gd")
const CombatCoordCls = preload("res://scenes/combat_encounter_coordinator.gd")
const BallCoordCls = preload("res://scenes/plaza_ball_coordinator.gd")

const THEME_PATH: String = "res://assets/themes/visual_theme_direction_a.json"

const SCREEN_TITLE: String = "TITLE"
const SCREEN_SCAN: String = "SCAN"
const SCREEN_EMERGENCE: String = "EMERGENCE"
const SCREEN_INSPECT: String = "INSPECT"
const SCREEN_MAP: String = "MAP"
const SCREEN_PLAY: String = "PLAY"
const SCREEN_CREATOR: String = "CREATOR"
const CITY_LONDON: String = "london_soho"
const CITY_SEOUL: String = "seoul_hongdae"

var theme_data: Dictionary = {}
var golden_blueprints: Array = []

var _sun_light: DirectionalLight3D = null
var _world_env: WorldEnvironment = null

var chunk_loader: ChunkLoaderCls = null
var city_switcher: CitySwitcherCls = null
var london_builder: LondonBuilderCls = null
var seoul_builder: SeoulBuilderCls = null
var active_city_id: String = CitySwitcherCls.CITY_NYC
var current_time_of_day: String = "noon"

var vfx_pool: VFXPoolCls = null
var pedestrian_crowd: PedCrowdCls = null
var npc_trainers: NPCTrainersCls = null
var tokyo_trainers: GlobalCityTrainersCls = null
var london_trainers: GlobalCityTrainersCls = null
var seoul_trainers: GlobalCityTrainersCls = null
var regional_trainers: Dictionary = {}  # city_id -> GlobalCityTrainersCls
var city_portal_ring: CityPortalRingCls = null
var trainer_duel: TrainerDuelCls = null
var coop_boss: CoopBossCls = null
var community_event: CommunityEventCls = null
var spatial_sim: SpatialSimCls = null
var battle_court: BattleCourtCls = null
var city_curiosity_props: CityCuriosityCls = null
var plaza_lanterns: PlazaLanternCls = null
var living_detailer: LivingDetailerCls = null
var pvp_match: PvPMatchCls = null
var progression_store: ProgressionStoreCls = null
var quest_store: QuestStoreCls = null
var player: PlayerCtrlCls = null
var trainer_ctrl: TrainerCtrlCls = null
var squad_ai: SquadAICls = null
var optical_companion_3d: OpticalCompanion3DCls = null
var companion_form_id: String = "halftone_bust"
var _has_shown_lumi_welcome: bool = false
var _last_lumi_auto_mood: String = "calm"
var rival: RivalAICls = null
var hud: HUDCls = null
var combat_overlay: CombatOverlayCls = null
var combat_overlay_layer: CanvasLayer = null
var mobile_touch_layer: CanvasLayer = null
# Play HUD visibility: each modal hides the HUD under its own reason (see set_play_hud_visible).
const PLAY_HUD_HIDE_NAV: StringName = &"nav"
var _play_hud_hide_reasons: Dictionary = {}
var mobile_touch_controls: MobileTouchCls = null
var photo_mode_ctrl: PhotoModeCls = null
var title_screen: TitleScreenCls = null
var trainer_creator_screen: TrainerCreatorCls = null
var npc_dialogue_overlay: NPCDialogueCls = null
var species_tree_overlay: SpeciesTreeCls = null
var photo_mode_active: bool = false
var control_mode: String = TrainerCtrlCls.CONTROL_TRAINER
var _creator_return_screen: String = SCREEN_PLAY
var _squad_hud_sync_timer: float = 0.0
var _busker_audio_timer: float = 0.0
var _wired_city_trainers: Dictionary = {}
var audio_engine: AudioEngineCls = null
var platform_bridge: PlatformBridgeCls = null

# Real-Time Shared Room Multiplayer
var room_client: RoomClientCls = null
var remote_peers_root: Node3D = null
var remote_peers: Dictionary = {}  # peer_id -> RemotePeerAvatar
var room_lobby_overlay: RoomLobbyCls = null
var director_overlay: DirectorCls = null
var _tracked_waypoint: Dictionary = {}
var _local_player_name: String = "Glendon"
## Whether scanned creatures are kept on disk and brought back on start.
var scan_persistence_enabled: bool = true
## Tests and captures point the whole save at a file of their own before the game is built.
static var save_path_override: String = ""
var _hatch_broadcast_pending: bool = false

# 5-Screen Interactive Flagship UI Flow (SCAN -> EMERGENCE -> INSPECT -> MAP -> PLAY)
var screen_flow_layer: CanvasLayer = null
var screen_flow_root: Control = null
var scan_screen: ScanScreenCls = null
var emergence_screen: EmergenceScreenCls = null
var _last_scan_jpeg: PackedByteArray = PackedByteArray()
var _last_scan_scale_cm: float = 12.0
var _last_scan_has_depth: bool = false
## True for the one scan whose photo was just taken with the laptop camera (shown mirrored, and
## flown in from the camera stage). `_last_scan_from_camera` remembers it for a retry.
var _scan_photo_from_camera: bool = false
var _last_scan_from_camera: bool = false
var inspection_screen: InspectionScreenCls = null
var map_intro_screen: MapIntroCls = null
var current_ui_screen: String = SCREEN_INSPECT
var _has_seen_nyc_map_intro: bool = false
var _pending_emergence_bp: Dictionary = {}
var _pending_emergence_meta: Dictionary = {}
var _pending_emergence_is_new: bool = false
var _screen_fade_tween: Tween = null

var sim_tick: int = 0
var _combat_activity_timer: float = 0.0
const PHOTO_HIDDEN_MARKER_NODES: Array[StringName] = [&"AllyGroundRing", &"InteractHalo", &"StreetSpeechBubble", &"PlazaSunLanternsMMI"]
var _photo_markers_parked: bool = false
var _photo_parked_layers: Array = []
const HUD_COOLDOWN_SECONDS_KEYS: Dictionary = {"basic": "basic_s", "core_1": "core_1_s", "core_2": "core_2_s", "signature": "signature_s"}
var _combat_focus_pos: Vector3 = Vector3(13.0, 0.0, -11.0)
var _hitstop_timer: float = 0.0
var _hitstop_light_s: float = 0.036
var _hitstop_medium_s: float = 0.054
var _hitstop_heavy_s: float = 0.076
var _hitstop_counter_s: float = 0.095
var _slowmo_end_usec: int = 0
var _streaming_check_timer: float = 0.0
var _beacon_sync_timer: float = 0.0

# Cohesive Coordinators (World/City, Shared Room/PvP, Combat/Encounter)
var world_coord: WorldCoordCls = null
var room_coord: RoomCoordCls = null
var combat_coord: CombatCoordCls = null
var ball_coord: BallCoordCls = null


func _ready() -> void:
	world_coord = WorldCoordCls.new(self)
	room_coord = RoomCoordCls.new(self)
	combat_coord = CombatCoordCls.new(self)
	_load_theme_and_blueprints()
	_setup_sunlit_environment()
	_setup_world_and_actors()
	_setup_screen_flow_ui()
	_wire_signals()
	ball_coord = BallCoordCls.new(self)
	ball_coord.setup()
	# Launch live 3D Animated Title Screen on interactive mobile/desktop runs; keep INSPECT for headless tests!
	var is_headless_boot: bool = OS.has_feature("headless") or DisplayServer.get_name().to_lower() == "headless"
	set_ui_screen(SCREEN_INSPECT if is_headless_boot else SCREEN_TITLE, false)


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	if world_coord != null:
		world_coord.dispose()
		world_coord = null
	if room_coord != null:
		room_coord.dispose()
		room_coord = null
	if combat_coord != null:
		combat_coord.dispose()
		combat_coord = null
	if ball_coord != null:
		ball_coord.dispose()
		ball_coord = null


func _load_theme_and_blueprints() -> void:
	var raw_theme := FileAccess.get_file_as_string(THEME_PATH)
	if not raw_theme.is_empty():
		var parsed: Variant = JSON.parse_string(raw_theme)
		if typeof(parsed) == TYPE_DICTIONARY:
			theme_data = parsed
	var feel: Dictionary = theme_data.get("combat_feel", {})
	_hitstop_light_s = float(feel.get("hitstop_light_ms", 36)) / 1000.0
	_hitstop_heavy_s = float(feel.get("hitstop_heavy_ms", 72)) / 1000.0
	golden_blueprints = Assembler.load_golden_blueprints()
	# Load the 5 live Opus 5.5 compositional discovered species
	# (Crustspring, Grindply, Scrollquaver, Thumbstrider, Glazebough) cleanly after canonical starters!
	var existing_sp_ids: Dictionary = {}
	for bp_v in golden_blueprints:
		if typeof(bp_v) == TYPE_DICTIONARY:
			existing_sp_ids[String((bp_v as Dictionary).get("species_id", ""))] = true
	for w11_bp in Assembler.load_wave11_discovered_species():
		if typeof(w11_bp) == TYPE_DICTIONARY:
			var w11_sid := String((w11_bp as Dictionary).get("species_id", ""))
			if not w11_sid.is_empty() and not existing_sp_ids.has(w11_sid):
				golden_blueprints.append(w11_bp)
				existing_sp_ids[w11_sid] = true
	# Persistent fair-play ProgressionStore (apply any saved horizontal sidegrades on boot!)
	progression_store = ProgressionStoreCls.new(save_path_override) if not save_path_override.is_empty() else ProgressionStoreCls.new()
	# The creatures the player scanned come back, newest in front. A tool run (tests, captures)
	# leaves the player's own scans alone unless it has pointed the save somewhere of its own.
	scan_persistence_enabled = not save_path_override.is_empty() or get_tree().get_script() == null
	if scan_persistence_enabled:
		restore_scanned_creatures()
	for i in range(golden_blueprints.size()):
		var bp_s: Dictionary = progression_store.apply_saved_sidegrades_to_blueprint(golden_blueprints[i])
		var sid_s: String = String(bp_s.get("species_id", bp_s.get("specimen_id", ""))).strip_edges().to_lower()
		var saved_st: int = progression_store.get_species_evolution_stage(sid_s)
		if saved_st > 1:
			bp_s = ProgressionStoreCls.apply_evolution_stage_to_blueprint(bp_s, saved_st)
		golden_blueprints[i] = bp_s
	var saved_prof := progression_store.get_trainer_profile()
	var saved_cs := String(saved_prof.get("callsign", "Glendon")).strip_edges()
	if not saved_cs.is_empty():
		_local_player_name = saved_cs
	# Curated Real-World Object-Scan Field Quests Store
	quest_store = QuestStoreCls.new()
	quest_store.load_from_dict(progression_store.get_quest_states())
	quest_store.set_active_city(active_city_id)


func _setup_sunlit_environment() -> void:
	world_coord.setup_sunlit_environment()


func _setup_world_and_actors() -> void:
	# 1. Global City Builders, 3D Splat Portal, Pedestrian Crowd, Battle Court & NYC Trainers
	world_coord.setup_world_builders_and_crowds()

	# 1B. Interactive Regional Curiosity Props (NYC + All 14 Global Cities)
	city_curiosity_props = CityCuriosityCls.new()
	city_curiosity_props.name = "CityCuriosityProps"
	add_child(city_curiosity_props)
	city_curiosity_props.configure_for_city(active_city_id)

	# 1C. Phase 2 Joyful Plaza Sun-Lantern Collectibles & Dense Living Foliage + Bird Flocks
	plaza_lanterns = PlazaLanternCls.new()
	plaza_lanterns.name = "PlazaLanternRing"
	add_child(plaza_lanterns)
	plaza_lanterns.configure_for_city(active_city_id)

	living_detailer = LivingDetailerCls.new()
	living_detailer.name = "LivingWorldDetailer"
	add_child(living_detailer)
	living_detailer.configure_for_city(
		active_city_id,
		chunk_loader.get_obstacle_circles() if chunk_loader != null else [],
		0.045,
		chunk_loader.get_building_footprints_world() if chunk_loader != null else []
	)

	if battle_court != null and battle_court.has_signal("crowd_cheer_triggered"):
		battle_court.crowd_cheer_triggered.connect(func(banner_text: String, c_center: Vector3):
			if pedestrian_crowd != null and pedestrian_crowd.visible and pedestrian_crowd.has_method("trigger_crowd_cheer_wave"):
				pedestrian_crowd.trigger_crowd_cheer_wave(c_center, banner_text)
		)

	# 2. Pre-allocated AAA Sculpted-Mesh VFX Pool & Spatial Combat Sim
	vfx_pool = VFXPoolCls.new()
	vfx_pool.name = "ReactionVFXPool"
	add_child(vfx_pool)

	spatial_sim = SpatialSimCls.new()
	spatial_sim.name = "CombatSpatialSim"
	add_child(spatial_sim)

	# 4B. Full Interactive 1v1 Trainer Duel Controller ()
	trainer_duel = TrainerDuelCls.new()
	trainer_duel.name = "TrainerDuelController"
	add_child(trainer_duel)
	trainer_duel.bind_npc_trainers(npc_trainers)

	# 5. Studio-Grade 44.1 kHz Stereo Adaptive Audio & Battle SFX Engine
	audio_engine = AudioEngineCls.new()
	audio_engine.name = "ScanmonAudioEngine"
	add_child(audio_engine)

	# 6. Real-Time Shared Room Multiplayer Client + Live Room PvP + Remote Peers Container + Co-Op World Boss
	room_client = RoomClientCls.new()
	room_client.name = "RoomSyncClient"
	add_child(room_client)
	if platform_bridge != null:
		room_client.set_gateway_http_base_url(
			platform_bridge.gateway_url.replace("/v1/scans", ""),
			platform_bridge.bearer_token
		)

	pvp_match = PvPMatchCls.new()
	pvp_match.name = "PvPMatchController"
	add_child(pvp_match)
	pvp_match.bind_room_client(room_client)

	remote_peers_root = Node3D.new()
	remote_peers_root.name = "RemotePeersRoot"
	add_child(remote_peers_root)

	coop_boss = CoopBossCls.new()
	coop_boss.name = "CoopBossController"
	add_child(coop_boss)
	coop_boss.bind_room_sync_client(room_client)

	# 6B. 3-Phase City-Wide Community Kaiju Event Controller
	community_event = CommunityEventCls.new()
	community_event.name = "CommunityEventController"
	add_child(community_event)
	community_event.bind_controllers(coop_boss, _world_env, audio_engine)

	# 7. Player Controller (3-Hit Combo Chain, Perfect Dodge Witch-Time, Lock-On, 4-Slot Ability DAG)
	player = PlayerCtrlCls.new()
	player.name = "PlayerController"
	add_child(player)
	player.global_position = Vector3(8.5, 0.05, -9.0)
	player.initialize(golden_blueprints, theme_data)
	player.set_context_flags_provider(_compute_live_combat_context_flags)
	if coop_boss != null:
		coop_boss.set_player_controller(player)

	# 7B. Playable Custom Human Hero Trainer + Autonomous 1-3 Scanmon Squad!
	trainer_ctrl = TrainerCtrlCls.new()
	trainer_ctrl.name = "TrainerController"
	add_child(trainer_ctrl)
	trainer_ctrl.initialize(progression_store.get_trainer_profile() if progression_store != null else {})
	trainer_ctrl.bind_player_controller(player)
	trainer_ctrl.global_position = player.global_position

	var squad_rim_tint := Color(String(theme_data.get("lighting", {}).get("rim_tint_hex", "#CFE6FF")))
	squad_ai = SquadAICls.new()
	squad_ai.name = "SquadAIController"
	add_child(squad_ai)
	# Peaceful city exploration default: 1 loyal companion walking beside Trainer (deploy 2-3 via [1/2/3] or Squad Duels/Raids)
	squad_ai.configure_roster(golden_blueprints, mini(1, golden_blueprints.size()), player.global_position, player._facing_yaw, squad_rim_tint)

	# 7C. v7 Living 3D Diegetic Optical Companion ("LUMI") hovering near Trainer's left shoulder (0 raw primitives!)
	optical_companion_3d = OpticalCompanion3DCls.new()
	optical_companion_3d.name = "OpticalCompanion3D"
	add_child(optical_companion_3d)
	optical_companion_3d.set_form(companion_form_id)
	optical_companion_3d.global_position = player.global_position + Vector3(-0.78, 1.56, -0.15)

	# 8. Peaceful Habitat Wild Creature (Calm until actively provoked - zero plaza ambushes!)
	rival = RivalAICls.new()
	rival.name = "RivalCreatureAI"
	add_child(rival)
	var rim_tint := Color(String(theme_data.get("lighting", {}).get("rim_tint_hex", "#CFE6FF")))
	if golden_blueprints.size() >= 2:
		rival.initialize(golden_blueprints[1], Vector3(13.8, 0.05, -11.2), rim_tint)
	elif not golden_blueprints.is_empty():
		rival.initialize(golden_blueprints[0], Vector3(13.8, 0.05, -11.2), rim_tint)
	rival.set_peaceful_habitat_mode(true)
	player.set_combat_target(rival)

	# 9. Screen 5 De-Cluttered Game-Native NYC/Tokyo Play HUD
	hud = HUDCls.new()
	hud.name = "ScanmonHUD"
	hud.layer = 2
	add_child(hud)
	hud.configure_theme(theme_data)
	hud.set_specimen_roster(golden_blueprints, player.active_index)
	if not player.active_blueprint.is_empty():
		hud.update_player_blueprint(player.active_blueprint, player.active_index)
	hud.update_player_stats(player.coherence, player.coherence_max, player.poise, player.poise_max)
	hud.update_rival_stats(rival.display_name, rival.coherence, rival.coherence_max, rival.poise, rival.poise_max, rival.is_staggered)
	hud.set_time_of_day_label("NOON")
	_apply_control_mode(TrainerCtrlCls.CONTROL_TRAINER, false)
	_sync_hud_squad_state()
	_sync_hud_quest_tracker()

	# 10. Floating 3D Damage Popups, Style Rank (D->S+), Perfect Dodge Flash & Lock-On Reticle
	combat_overlay_layer = CanvasLayer.new()
	combat_overlay_layer.name = "CombatFeedbackLayer"
	combat_overlay_layer.layer = 3
	add_child(combat_overlay_layer)

	combat_overlay = CombatOverlayCls.new()
	combat_overlay.name = "CombatFeedbackOverlay"
	combat_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	combat_overlay.set_camera(player.get_camera())
	combat_overlay_layer.add_child(combat_overlay)
	# One HUD system: the overlay forwards combat events to the HUD ticker, keeps its world
	# markers clear of every HUD zone, and the boss controller feeds the single raid header.
	combat_overlay.side_event_pushed.connect(hud.push_ticker_event)
	hud.layout_changed.connect(sync_play_hud_layout)
	hud.boss_weakpoint_selected.connect(coop_boss.select_weakpoint)
	coop_boss.boss_hud_changed.connect(_on_boss_hud_changed)
	sync_play_hud_layout()
	if vfx_pool != null and player != null:
		vfx_pool.set_camera(player.get_camera())

	# 10B. Adaptive iOS Touch Controls + 1-Tap Global City Switcher & Photo Mode (layer 4)
	mobile_touch_layer = CanvasLayer.new()
	mobile_touch_layer.name = "MobileTouchLayer"
	mobile_touch_layer.layer = 4
	add_child(mobile_touch_layer)

	mobile_touch_controls = MobileTouchCls.new()
	mobile_touch_controls.name = "MobileTouchControls"
	mobile_touch_controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mobile_touch_layer.add_child(mobile_touch_controls)
	mobile_touch_controls.set_active_city(active_city_id)
	mobile_touch_controls.bind_hud(hud)
	mobile_touch_controls.touch_mode_changed.connect(func(_on: bool): _sync_touch_hud_layout.call_deferred())
	mobile_touch_controls.resized.connect(func(): _sync_touch_hud_layout.call_deferred())

	# 10C. Interactive Leica M-Style Photo Mode (layer 5)
	photo_mode_ctrl = PhotoModeCls.new()
	photo_mode_ctrl.name = "PhotoModeController"
	photo_mode_ctrl.layer = 5
	add_child(photo_mode_ctrl)
	photo_mode_ctrl.bind_world_environment(_world_env)

	# 11. Cross-Platform Capture & Local Gateway Bridge
	platform_bridge = PlatformBridgeCls.new()
	platform_bridge.name = "PlatformBridge"
	add_child(platform_bridge)


func _setup_screen_flow_ui() -> void:
	screen_flow_layer = CanvasLayer.new()
	screen_flow_layer.name = "ScreenFlowLayer"
	screen_flow_layer.layer = 10
	add_child(screen_flow_layer)

	screen_flow_root = Control.new()
	screen_flow_root.name = "ScreenFlowRoot"
	screen_flow_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen_flow_layer.add_child(screen_flow_root)

	scan_screen = ScanScreenCls.new()
	scan_screen.name = "ScanScreen"
	scan_screen.visible = false
	screen_flow_root.add_child(scan_screen)

	emergence_screen = EmergenceScreenCls.new()
	emergence_screen.name = "EmergenceScreen"
	emergence_screen.visible = false
	screen_flow_root.add_child(emergence_screen)

	inspection_screen = InspectionScreenCls.new()
	inspection_screen.name = "InspectionScreen"
	inspection_screen.visible = false
	screen_flow_root.add_child(inspection_screen)
	if progression_store != null:
		inspection_screen.set_progression_store(progression_store)
	inspection_screen.set_blueprints(golden_blueprints, player.active_index)

	# Live 3D Animated Editorial Title Screen
	title_screen = TitleScreenCls.new()
	title_screen.name = "ScanmonTitleScreen"
	title_screen.visible = false
	screen_flow_root.add_child(title_screen)
	var total_sp: int = golden_blueprints.size() + UIKit.load_discovered_species().size()
	var def_cnt: int = progression_store.defeated_trainers.size() if progression_store != null else 0
	title_screen.set_stats_subtitle(total_sp, CityRegistryCls.ALL_CITY_SPECS.size(), def_cnt)

	map_intro_screen = MapIntroCls.new()
	map_intro_screen.name = "NYCMapIntroScreen"
	map_intro_screen.visible = false
	screen_flow_root.add_child(map_intro_screen)
	map_intro_screen.attach_world(self, chunk_loader)

	room_lobby_overlay = RoomLobbyCls.new()
	room_lobby_overlay.name = "RoomLobbyOverlay"
	room_lobby_overlay.visible = false
	screen_flow_root.add_child(room_lobby_overlay)

	# Custom Human Trainer Character Creator & Frame-Breaking Living NPC Dialogue Sheet
	trainer_creator_screen = TrainerCreatorCls.new()
	trainer_creator_screen.name = "TrainerCreatorScreen"
	trainer_creator_screen.visible = false
	screen_flow_root.add_child(trainer_creator_screen)

	npc_dialogue_overlay = NPCDialogueCls.new()
	npc_dialogue_overlay.name = "NPCDialogueOverlay"
	npc_dialogue_overlay.visible = false
	screen_flow_root.add_child(npc_dialogue_overlay)

	# Full-Screen Interactive Character & Species Tree / Discovery Atlas
	species_tree_overlay = SpeciesTreeCls.new()
	species_tree_overlay.name = "SpeciesTreeOverlay"
	species_tree_overlay.visible = false
	screen_flow_root.add_child(species_tree_overlay)

	# v6 Unified Full-Screen Tabbed `[TAB]` Director Overlay
	director_overlay = DirectorCls.new()
	director_overlay.name = "DirectorOverlay"
	director_overlay.visible = false
	screen_flow_root.add_child(director_overlay)

	get_viewport().size_changed.connect(_sync_screen_flow_size)
	_sync_screen_flow_size()


func _sync_screen_flow_size() -> void:
	if screen_flow_root == null:
		return
	var vp_sz := get_viewport().get_visible_rect().size
	if vp_sz.x < 10.0 or vp_sz.y < 10.0:
		return
	screen_flow_root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen_flow_root.position = Vector2.ZERO
	screen_flow_root.size = vp_sz
	for ctrl in [title_screen, scan_screen, emergence_screen, inspection_screen, map_intro_screen, room_lobby_overlay, director_overlay, trainer_creator_screen, npc_dialogue_overlay, species_tree_overlay]:
		if ctrl != null:
			ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
			ctrl.position = Vector2.ZERO
			ctrl.size = vp_sz
	if combat_overlay != null:
		combat_overlay.position = Vector2.ZERO
		combat_overlay.size = vp_sz
	if mobile_touch_controls != null:
		mobile_touch_controls.position = Vector2.ZERO
		mobile_touch_controls.size = vp_sz


func _wire_signals() -> void:
	# 1. AAA Combat, Combo, Perfect Dodge Witch-Time & Lock-On Signals
	player.ability_dag_executed.connect(_on_player_ability_dag_executed)
	player.combo_hit_landed.connect(_on_player_combo_hit_landed)
	player.perfect_dodge_triggered.connect(_on_player_perfect_dodge)
	player.perfect_dodge_slowmo_requested.connect(_on_perfect_dodge_slowmo_requested)
	player.counter_window_changed.connect(func(active: bool, rem: float):
		if combat_overlay != null:
			combat_overlay.set_counter_window_active(active, rem)
	)
	player.lock_on_changed.connect(func(target_node: Node3D, locked: bool):
		if combat_overlay != null:
			combat_overlay.set_lock_on_target(target_node if locked else null)
		if audio_engine != null:
			audio_engine.play_ui_sfx("ui_tap")
	)
	player.creature_switched.connect(_on_player_switched)
	player.creature_petted.connect(_on_player_petted)
	player.stats_changed.connect(hud.update_player_stats)
	player.inspect_toggled.connect(hud.set_swatch_card_visible)
	player.trainer_command_input.connect(issue_trainer_order)
	player.squad_slot_hotkey_pressed.connect(toggle_squad_slot_deploy)

	# 1B. Human Trainer & Autonomous 1-3 Scanmon Squad Signals
	if trainer_ctrl != null:
		trainer_ctrl.footstep_triggered.connect(func(surf_kind: String):
			if audio_engine != null and current_ui_screen == SCREEN_PLAY:
				audio_engine.play_trainer_footstep(surf_kind)
		)
	if squad_ai != null:
		squad_ai.squad_ability_fired.connect(_on_squad_ability_fired)
		squad_ai.squad_unit_deployed.connect(func(_slot_idx: int, sp_id: String, wpos: Vector3):
			if trainer_ctrl != null:
				trainer_ctrl.trigger_toss_deploy(wpos)
			if audio_engine != null and current_ui_screen == SCREEN_PLAY:
				audio_engine.play_squad_sfx("deploy")
				audio_engine.play_species_cry(sp_id)
			_sync_hud_squad_state()
		)
		squad_ai.squad_unit_recalled.connect(func(_slot_idx: int, _sp_id: String):
			if audio_engine != null and current_ui_screen == SCREEN_PLAY:
				audio_engine.play_squad_sfx("recall")
			_sync_hud_squad_state()
		)
		squad_ai.squad_order_issued.connect(func(cmd: String, active_cnt: int):
			var focus_pos: Vector3 = _resolve_focus_target_pos()
			if trainer_ctrl != null:
				trainer_ctrl.trigger_command_point(focus_pos)
			if audio_engine != null:
				audio_engine.play_squad_sfx("command")
			if hud != null and current_ui_screen == SCREEN_PLAY:
				var lbl := "SQUAD FOCUS (%d)" % active_cnt if cmd == "focus" else ("COORDINATED SQUAD BURST!" if cmd == "burst" else "SQUAD REGROUPED")
				hud.show_toast(lbl, 2.0)
		)
		squad_ai.squad_prop_curiosity.connect(func(sp_name: String, prop_id: String):
			if hud != null and current_ui_screen == SCREEN_PLAY and _combat_activity_timer <= 0.0:
				var pretty_prop := prop_id.replace("_", " ").to_upper()
				if pretty_prop.length() > 24:
					pretty_prop = pretty_prop.left(24)
				hud.show_toast("%s IS INSPECTING %s" % [sp_name.to_upper(), pretty_prop], 2.2)
		)
		squad_ai.squad_state_changed.connect(func(_entries: Array):
			_sync_hud_squad_state()
		)

	# 2. 3-Pattern Rival AI Signals (suppressed while a Trainer Duel or Kaiju Raid owns the top-right bar)
	rival.rival_stats_changed.connect(func(r_name: String, coh: float, coh_max: float, poi: float, poi_max: float, staggered: bool):
		if (trainer_duel != null and trainer_duel.is_duel_active()) or (coop_boss != null and coop_boss.is_boss_active()):
			return
		hud.update_rival_stats(r_name, coh, coh_max, poi, poi_max, staggered)
	)
	rival.rival_telegraph_started.connect(_on_rival_telegraph_started)
	rival.rival_bolt_fired.connect(func(from_p: Vector3, to_p: Vector3, _ch: String):
		vfx_pool.spawn_electric_arc(from_p, to_p, 0.36)
		if audio_engine != null:
			audio_engine.play_reaction_sfx("electric_arc", -2.0)
	)
	rival.rival_attacked_player.connect(_on_rival_attacked_player)
	rival.rival_staggered.connect(_on_rival_staggered)
	rival.rival_status_changed.connect(func(_n: String, tags: Array):
		if (trainer_duel != null and trainer_duel.is_duel_active()) or (coop_boss != null and coop_boss.is_boss_active()):
			return
		if hud != null and hud.has_method("update_rival_status_tags"):
			hud.update_rival_status_tags(tags)
	)

	# 3. Play HUD Signals (v2 Leica Optical Editorial-Kinetic)
	hud.strike_pressed.connect(func():
		if control_mode == TrainerCtrlCls.CONTROL_TRAINER:
			issue_trainer_order("focus")
		else:
			player.trigger_strike()
	)
	hud.dash_pressed.connect(func():
		player.trigger_dash()
		if audio_engine != null:
			audio_engine.play_reaction_sfx("dash_whoosh")
	)
	hud.ability_1_pressed.connect(func():
		if control_mode == TrainerCtrlCls.CONTROL_TRAINER:
			toggle_control_mode()
		else:
			player.trigger_ability_1()
	)
	hud.ability_core_2_pressed.connect(func():
		if control_mode == TrainerCtrlCls.CONTROL_TRAINER:
			issue_trainer_order("recall")
		else:
			player.trigger_ability_core_2()
	)
	hud.ability_2_pressed.connect(func():
		if control_mode == TrainerCtrlCls.CONTROL_TRAINER:
			issue_trainer_order("burst")
		else:
			player.trigger_ability_2()
	)
	hud.pet_pressed.connect(player.trigger_pet)
	hud.specimen_selected.connect(func(idx: int):
		if control_mode == TrainerCtrlCls.CONTROL_SYNCHRO or idx >= 3:
			player.switch_to_specimen(idx)
			if squad_ai != null and control_mode == TrainerCtrlCls.CONTROL_SYNCHRO:
				squad_ai.set_synchro_override_slot(idx if idx < 3 else -1)
		_sync_hud_squad_state()
	)
	hud.open_inspect_screen_pressed.connect(func(): set_ui_screen(SCREEN_INSPECT))
	hud.open_scan_screen_pressed.connect(func(): set_ui_screen(SCREEN_SCAN))
	hud.open_map_screen_pressed.connect(func(): set_ui_screen(SCREEN_MAP))
	hud.open_room_lobby_pressed.connect(open_room_lobby)
	hud.cycle_time_of_day_pressed.connect(cycle_time_of_day)
	hud.open_trainer_creator_pressed.connect(open_trainer_creator)
	hud.open_photo_mode_pressed.connect(func(): _set_photo_mode_active(not photo_mode_active))
	hud.toggle_control_mode_pressed.connect(toggle_control_mode)
	hud.squad_deploy_toggled.connect(toggle_squad_slot_deploy)
	hud.squad_command_pressed.connect(issue_trainer_order)
	hud.summon_raid_event_pressed.connect(_toggle_or_spawn_coop_boss)
	hud.open_species_tree_pressed.connect(open_species_tree)
	hud.open_director_pressed.connect(func(tab_id: String): open_director(tab_id))
	hud.priority_banner_action.connect(_on_hud_priority_banner_action)
	if hud.has_signal("companion_whisper_action"):
		hud.companion_whisper_action.connect(_on_companion_whisper_action)

	# 3A. v6/v7 Unified `[TAB]` Lumi Companion Command Hub Signals
	if director_overlay != null:
		director_overlay.close_requested.connect(func():
			if optical_companion_3d != null:
				optical_companion_3d.set_summoned(false)
			set_play_hud_visible(true, PLAY_HUD_HIDE_NAV)
			_sync_player_controls_for_modals()
		)
		if director_overlay.has_signal("companion_form_changed"):
			director_overlay.companion_form_changed.connect(set_companion_form)
		director_overlay.track_activity_requested.connect(set_tracked_waypoint)
		director_overlay.clear_tracking_requested.connect(clear_tracked_waypoint)
		director_overlay.travel_city_requested.connect(func(cid: String): switch_active_city(cid))
		director_overlay.open_world_map_requested.connect(func(): set_ui_screen(SCREEN_MAP))
		director_overlay.deploy_court_duel_requested.connect(func(tid: String, sq_sz: int):
			_on_dialogue_duel_requested(tid, sq_sz)
		)
		director_overlay.deploy_kaiju_raid_requested.connect(_toggle_or_spawn_coop_boss)
		director_overlay.open_studio_requested.connect(func(spec_idx: int):
			if player != null and spec_idx >= 0 and spec_idx < golden_blueprints.size():
				player.switch_to_specimen(spec_idx)
			set_ui_screen(SCREEN_INSPECT)
		)
		director_overlay.open_scan_studio_requested.connect(func(): set_ui_screen(SCREEN_SCAN))
		director_overlay.open_species_atlas_requested.connect(open_species_tree)
		director_overlay.open_trainer_creator_requested.connect(open_trainer_creator)
		director_overlay.open_photo_mode_requested.connect(func(): _set_photo_mode_active(true))
		director_overlay.cycle_time_of_day_requested.connect(func():
			cycle_time_of_day()
			if director_overlay != null and director_overlay.is_open():
				director_overlay.open_director(_build_director_context(), director_overlay.get_active_tab())
		)
		director_overlay.squad_swap_requested.connect(func(r_idx: int):
			if player != null and r_idx >= 0 and r_idx < golden_blueprints.size():
				player.switch_to_specimen(r_idx)
				_sync_hud_squad_state()
		)
		director_overlay.quest_accept_requested.connect(func(qid: String):
			if quest_store != null:
				quest_store.accept_quest(qid)
				if progression_store != null:
					progression_store.save_quest_states(quest_store.to_dict())
				_sync_hud_quest_tracker()
		)
		director_overlay.join_room_requested.connect(room_coord.on_join_room_requested)
		director_overlay.leave_room_requested.connect(room_coord.on_leave_room_requested)
		director_overlay.challenge_pvp_requested.connect(room_coord.on_challenge_pvp_peer)
		director_overlay.summon_raid_requested.connect(room_coord.on_summon_raid_with_peer)
		director_overlay.warp_to_peer_requested.connect(room_coord.on_warp_to_peer)

	# 3B. Trainer Creator, Living NPC Dialogue & Field Quest Signals
	if trainer_creator_screen != null:
		trainer_creator_screen.profile_confirmed.connect(_on_trainer_profile_confirmed)
		trainer_creator_screen.back_pressed.connect(func():
			if audio_engine != null:
				audio_engine.play_ui_sfx("ui_tap")
			set_ui_screen(_creator_return_screen, true)
		)
	if npc_dialogue_overlay != null:
		npc_dialogue_overlay.duel_requested.connect(_on_dialogue_duel_requested)
		npc_dialogue_overlay.quest_action_requested.connect(_on_dialogue_quest_action)
		npc_dialogue_overlay.recruit_raid_ally_requested.connect(_on_dialogue_recruit_ally)
		npc_dialogue_overlay.dialogue_closed.connect(func(tid: String):
			var active_t_close := _get_active_city_trainers()
			if active_t_close != null and active_t_close.has_method("set_trainer_dialogue_focus"):
				active_t_close.set_trainer_dialogue_focus(tid, false)
			if player != null and player.has_method("exit_interaction_focus"):
				player.exit_interaction_focus()
			if optical_companion_3d != null:
				optical_companion_3d.set_mood("calm")
				optical_companion_3d.clear_look_target()
			if hud != null and hud.has_method("set_companion_mood"):
				hud.set_companion_mood("calm")
			_sync_player_controls_for_modals()
			_apply_play_hud_visibility()
			if audio_engine != null:
				audio_engine.play_dialogue_sfx("select")
		)
	if quest_store != null:
		quest_store.quest_accepted.connect(func(q: Dictionary):
			if progression_store != null:
				progression_store.save_quest_states(quest_store.to_dict())
			_sync_hud_quest_tracker()
			if hud != null:
				hud.show_toast("QUEST ACCEPTED: %s" % String(q.get("title", "FIELD QUEST")).to_upper(), 3.2)
		)
		quest_store.quest_completed.connect(_on_field_quest_completed)
	# 4 & 5. Delegate Combat, Duels, Raids, Shared Room, PvP & World/Photo Signals to Coordinators
	combat_coord.wire_combat_signals()
	room_coord.wire_room_and_pvp_signals()
	world_coord.wire_world_signals()

	# 5B. Phase 2 Sun-Lantern Pentatonic XP Chain, Dash Wind Ribbons & Bird Scatter
	if plaza_lanterns != null:
		plaza_lanterns.lantern_collected.connect(_on_plaza_lantern_collected)
	if player != null:
		player.dash_started.connect(func(wpos: Vector3, ddir: Vector3, is_pd: bool):
			if vfx_pool != null and vfx_pool.has_method("spawn_wind_streak_ribbon"):
				vfx_pool.spawn_wind_streak_ribbon(wpos, ddir, Color("#FFE294") if is_pd else Color("#F4FCFF"))
			if living_detailer != null and is_instance_valid(living_detailer):
				living_detailer.scatter_birds_from(wpos, 18.0)
		)
		player.ability_dispatched.connect(func(origin: Vector3, _fwd: Vector3, _ch: String, _mag: int, _rng: float, _rad: float, _lbl: String):
			if living_detailer != null and is_instance_valid(living_detailer):
				living_detailer.scatter_birds_from(origin, 20.0)
		)

	# 6. 5-Screen Studio, Emergence, Scan & Map Transitions
	scan_screen.capture_subject_requested.connect(_on_scan_subject_requested)
	scan_screen.photo_file_scan_requested.connect(_on_scan_photo_file_requested)
	scan_screen.camera_photo_scan_requested.connect(_on_scan_camera_photo_requested)
	scan_screen.shutter_fired.connect(func():
		platform_bridge.trigger_haptic("light")
		if audio_engine != null:
			audio_engine.play_camera_shutter_click()
	)
	scan_screen.capture_cue.connect(_on_scan_capture_cue)
	scan_screen.handoff_finished.connect(func(): emergence_screen.photo_landed())
	scan_screen.set_native_capture(platform_bridge.is_ios_native_available())
	scan_screen.back_to_inspect_pressed.connect(func():
		if audio_engine != null:
			audio_engine.play_ui_sfx("ui_tap")
		set_ui_screen(SCREEN_INSPECT)
	)
	scan_screen.jump_to_play_pressed.connect(func(): set_ui_screen(SCREEN_PLAY))

	emergence_screen.reveal_specimen_pressed.connect(_on_emergence_reveal_specimen)
	emergence_screen.rescan_pressed.connect(func():
		if audio_engine != null:
			audio_engine.play_ui_sfx("ui_tap")
		# Leaving while the server still works: stop waiting, the server finishes on its own.
		platform_bridge.cancel_scan()
		# A creature that has already arrived is kept: scanning again never loses the one before.
		take_pending_scanned_creature()
		set_ui_screen(SCREEN_SCAN)
	)
	emergence_screen.retry_scan_pressed.connect(_on_scan_retry_requested)
	emergence_screen.reveal_beat.connect(_on_reveal_beat)
	emergence_screen.reveal_cue.connect(_on_reveal_cue)

	inspection_screen.step_into_nyc_pressed.connect(func():
		if audio_engine != null:
			audio_engine.play_ui_sfx("ui_tap")
		if not _has_seen_nyc_map_intro:
			_has_seen_nyc_map_intro = true
			set_ui_screen(SCREEN_MAP)
		else:
			set_ui_screen(SCREEN_PLAY)
	)
	inspection_screen.scan_object_pressed.connect(func():
		if audio_engine != null:
			audio_engine.play_ui_sfx("ui_tap")
		set_ui_screen(SCREEN_SCAN)
	)
	inspection_screen.open_room_lobby_pressed.connect(open_room_lobby)
	inspection_screen.specimen_selected.connect(_on_inspection_specimen_selected)
	inspection_screen.discovered_specimen_activated.connect(func(bp: Dictionary):
		add_scanned_specimen(bp, false)
	)
	inspection_screen.specimen_petted.connect(func(_n: String, _q: String):
		platform_bridge.trigger_haptic("pet")
		if audio_engine != null and player != null:
			audio_engine.play_creature_voice_for_blueprint(player.active_blueprint, "pet")
	)
	# Pokémon-Style Live Studio Preview Move & Cry SFX! (P2-3: no double creature voice trigger)
	inspection_screen.studio_preview_action_triggered.connect(func(action_kind: String, channel: String, bp: Dictionary):
		if audio_engine == null:
			return
		if action_kind == "pet" or action_kind == "cry":
			audio_engine.play_creature_voice_for_blueprint(bp, "pet")
		else:
			audio_engine.play_studio_move_sfx(channel, action_kind, bp)
	)

	# Live Evolution Sidegrade Attunement & Metamorphosis SFX!
	inspection_screen.specimen_evolved.connect(func(spec_idx: int, updated_bp: Dictionary, ab_name: String):
		if spec_idx >= 0 and spec_idx < golden_blueprints.size():
			golden_blueprints[spec_idx] = updated_bp
		if player != null:
			player.golden_blueprints = golden_blueprints
			if player.active_index == spec_idx:
				player.switch_to_specimen(spec_idx)
		if hud != null:
			hud.set_specimen_roster(golden_blueprints, player.active_index if player != null else spec_idx)
			if player != null and player.active_index == spec_idx:
				hud.update_player_blueprint(updated_bp, spec_idx)
			hud.show_toast("EVOLVED · %s ATTUNED" % ab_name.to_upper(), 3.0)
		if audio_engine != null:
			audio_engine.play_evolution_attune()
		if platform_bridge != null:
			platform_bridge.trigger_haptic("heavy")
		if room_client != null and room_client.is_connected_to_room():
			room_client.send_blueprint_update(updated_bp)
	)
	inspection_screen.open_species_tree_requested.connect(open_species_tree)
	inspection_screen.specimen_stage_evolved.connect(_on_specimen_stage_evolved)

	if species_tree_overlay != null:
		species_tree_overlay.specimen_evolved.connect(_on_species_tree_evolved)
		species_tree_overlay.equip_to_slot_requested.connect(_on_species_tree_equip_to_slot)
		species_tree_overlay.inspect_in_studio_requested.connect(_on_species_tree_inspect)
		species_tree_overlay.close_requested.connect(_on_species_tree_closed)

	# Mobile Touch Controls & Live 3D Title Screen Signals!
	if mobile_touch_controls != null:
		mobile_touch_controls.move_vector_changed.connect(player.set_virtual_move_vector)
		mobile_touch_controls.strike_pressed.connect(func():
			if control_mode == TrainerCtrlCls.CONTROL_TRAINER:
				issue_trainer_order("focus")
			else:
				player.trigger_strike()
		)
		mobile_touch_controls.dodge_pressed.connect(func():
			player.trigger_dash()
			if audio_engine != null:
				audio_engine.play_reaction_sfx("dash_whoosh")
		)
		mobile_touch_controls.lock_on_pressed.connect(func():
			var locked := player.toggle_lock_on()
			mobile_touch_controls.set_lock_on_active(locked)
		)
		mobile_touch_controls.interact_pressed.connect(_trigger_nearby_npc_interaction)
		mobile_touch_controls.city_warp_requested.connect(func(cid: String):
			switch_active_city(cid)
		)
		mobile_touch_controls.raid_boss_pressed.connect(_toggle_or_spawn_coop_boss)
		mobile_touch_controls.photo_mode_toggled.connect(_set_photo_mode_active)

	if title_screen != null:
		title_screen.play_world_requested.connect(func():
			if audio_engine != null:
				audio_engine.play_ui_sfx("ui_tap")
			title_screen.dismiss_animated(func(): set_ui_screen(SCREEN_PLAY, false))
		)
		title_screen.scan_object_requested.connect(func():
			if audio_engine != null:
				audio_engine.play_ui_sfx("ui_tap")
			title_screen.dismiss_animated(func(): set_ui_screen(SCREEN_SCAN, true))
		)
		title_screen.join_room_requested.connect(func():
			if audio_engine != null:
				audio_engine.play_ui_sfx("ui_tap")
			title_screen.dismiss_animated(func():
				set_ui_screen(SCREEN_PLAY, false)
				open_room_lobby()
			)
		)
		title_screen.open_studio_requested.connect(func():
			if audio_engine != null:
				audio_engine.play_ui_sfx("ui_tap")
			title_screen.dismiss_animated(func(): set_ui_screen(SCREEN_INSPECT, true))
		)
		title_screen.customize_scout_requested.connect(func():
			if audio_engine != null:
				audio_engine.play_ui_sfx("ui_tap")
			_creator_return_screen = SCREEN_TITLE
			title_screen.dismiss_animated(func(): open_trainer_creator())
		)

	# 8. Platform Capture & Live Gateway Scan Signals
	platform_bridge.capture_completed.connect(_on_capture_completed)
	platform_bridge.capture_rejected.connect(func(r: String):
		scan_screen.set_busy(false)
		scan_screen.set_status_message("That picture could not be used: %s." % r)
		hud.show_toast("Scan rejected: %s" % r)
	)
	platform_bridge.gateway_scan_completed.connect(_on_gateway_scan_completed)
	platform_bridge.gateway_scan_failed.connect(_on_gateway_scan_failed)
	platform_bridge.scan_progress.connect(func(job: Dictionary): emergence_screen.apply_scan_progress(job))
	platform_bridge.scan_seen.connect(func(seen: Dictionary): emergence_screen.apply_scan_seen(seen))
	emergence_screen.fact_revealed.connect(func(_i: int):
		if audio_engine != null:
			audio_engine.play_ui_sfx("ui_tap")
	)
	# The server shares the species' name before the creature is ready: a light stamp, well
	# under the one the reveal gives the name later.
	emergence_screen.species_named.connect(func(_display_name: String, _first: bool):
		if audio_engine != null:
			audio_engine.play_reveal_sfx("reveal_name_stamp", 1.18, -7.0)
	)
	# The reading ends on its most surprising fact: one firmer click, a step above the taps.
	emergence_screen.standout_revealed.connect(func(_info: Dictionary):
		if audio_engine != null:
			audio_engine.play_reveal_sfx("reveal_deal", 1.26)
	)


# =============================================================================
# Screen Flow, Global City Switching (NYC <-> Tokyo) & Dynamic Time-of-Day
# =============================================================================

func _reset_time_scale() -> void:
	_slowmo_end_usec = 0
	if Engine.time_scale != 1.0:
		Engine.time_scale = 1.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_PREDELETE or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_reset_time_scale()


func set_ui_screen(screen_name: String, animate: bool = true) -> void:
	var target := screen_name.to_upper()
	if target != SCREEN_TITLE and target != SCREEN_SCAN and target != SCREEN_EMERGENCE and target != SCREEN_INSPECT and target != SCREEN_MAP and target != SCREEN_PLAY and target != SCREEN_CREATOR:
		target = SCREEN_INSPECT

	if target == SCREEN_SCAN or target == SCREEN_EMERGENCE:
		_prewarm_reveal_cues()

	# Always restore real-time 1.0x speed whenever leaving/switching screens!
	if target != SCREEN_PLAY:
		_reset_time_scale()
		if photo_mode_active:
			_set_photo_mode_active(false)
		if npc_dialogue_overlay != null and npc_dialogue_overlay.is_open():
			npc_dialogue_overlay.close_dialogue()
		if species_tree_overlay != null and species_tree_overlay.is_open():
			species_tree_overlay.close_atlas()
		if director_overlay != null and director_overlay.is_open():
			director_overlay.visible = false
		if player != null:
			player.clear_virtual_move_vector()
			if player.has_method("exit_interaction_focus"):
				player.exit_interaction_focus()
		if optical_companion_3d != null:
			optical_companion_3d.set_summoned(false)
			optical_companion_3d.clear_look_target()
		if combat_overlay != null and combat_overlay.has_method("clear_interact_focus_target"):
			combat_overlay.clear_interact_focus_target()
		# Every modal that held the Play HUD hidden was just closed above.
		_play_hud_hide_reasons.clear()

	var prev_screen := current_ui_screen
	current_ui_screen = target

	if target != SCREEN_MAP and map_intro_screen != null and (prev_screen == SCREEN_MAP or map_intro_screen.visible or map_intro_screen._is_active):
		map_intro_screen.deactivate(target == SCREEN_PLAY)

	var is_play := (target == SCREEN_PLAY)
	var is_opaque_ui := (target == SCREEN_INSPECT or target == SCREEN_SCAN or target == SCREEN_CREATOR or target == SCREEN_EMERGENCE)
	if is_inside_tree():
		var root_vp := get_viewport()
		if root_vp != null:
			root_vp.disable_3d = is_opaque_ui
	if city_portal_ring != null and is_instance_valid(city_portal_ring) and city_portal_ring.has_method("set_portal_render_active"):
		city_portal_ring.set_portal_render_active(is_play)
	if chunk_loader != null and is_instance_valid(chunk_loader):
		chunk_loader.set_process((is_play or target == SCREEN_TITLE) and active_city_id == CitySwitcherCls.CITY_NYC)
	if player != null and player.has_method("set_world_simulation_active"):
		player.set_world_simulation_active(is_play or target == SCREEN_TITLE)
	if optical_companion_3d != null and is_instance_valid(optical_companion_3d):
		optical_companion_3d.visible = (is_play or target == SCREEN_TITLE) and not is_opaque_ui
	_apply_play_hud_visibility()
	if hud != null and is_play and not _has_shown_lumi_welcome:
		_has_shown_lumi_welcome = true
		hud.show_companion_whisper("Every command lives here: map, scanner, party.", "TAB", "guide", 7.5, "open_director")
	if player != null:
		_sync_player_controls_for_modals()
		if mobile_touch_controls != null:
			var touch_on: bool = is_play and mobile_touch_controls.visible
			player.set_touch_controls_active(touch_on)
			if hud != null:
				hud.set_desktop_hints_visible(not touch_on)
				_sync_touch_hud_layout()
	if audio_engine != null:
		audio_engine.set_nyc_ambience_active(is_play)
		if is_play:
			audio_engine.set_music_state("combat" if _combat_activity_timer > 0.2 else "explore")
		elif target == SCREEN_INSPECT or target == SCREEN_TITLE:
			audio_engine.set_music_state("inspect")
		else:
			audio_engine.set_music_state("pause")

	var screens := {
		SCREEN_TITLE: title_screen,
		SCREEN_SCAN: scan_screen,
		SCREEN_EMERGENCE: emergence_screen,
		SCREEN_INSPECT: inspection_screen,
		SCREEN_MAP: map_intro_screen,
		SCREEN_CREATOR: trainer_creator_screen,
	}
	for k in screens.keys():
		var ctrl: Control = screens[k]
		if ctrl == null:
			continue
		var show_it: bool = (k == target)
		if k == SCREEN_MAP:
			if show_it:
				if active_city_id != CitySwitcherCls.CITY_NYC:
					switch_active_city(CitySwitcherCls.CITY_NYC)
				_push_live_map_beacons()
				map_intro_screen.activate(animate)
			else:
				ctrl.visible = false
			continue
		ctrl.visible = show_it
		ctrl.set_process(show_it)
		if show_it:
			if animate and is_inside_tree():
				ctrl.modulate = Color(1, 1, 1, 0.0)
				if _screen_fade_tween != null and _screen_fade_tween.is_valid():
					_screen_fade_tween.kill()
				_screen_fade_tween = create_tween()
				_screen_fade_tween.set_trans(Tween.TRANS_EXPO)
				_screen_fade_tween.set_ease(Tween.EASE_OUT)
				_screen_fade_tween.tween_property(ctrl, "modulate:a", 1.0, 0.22)
			else:
				ctrl.modulate = Color.WHITE

	if target == SCREEN_INSPECT and inspection_screen != null and player != null:
		inspection_screen.show_specimen(player.active_index, false)
	elif target == SCREEN_SCAN and scan_screen != null:
		_sync_scan_screen_companion_link()
	if not is_play and combat_overlay != null and combat_overlay.has_method("clear_combatant_markers"):
		combat_overlay.clear_combatant_markers()


func switch_active_city(city_id: String) -> Dictionary:
	return world_coord.switch_active_city(city_id)


func _reposition_portal_for_city(cid: String) -> void:
	world_coord.reposition_portal_for_city(cid)


func apply_time_of_day(preset: String) -> void:
	world_coord.apply_time_of_day(preset)


func cycle_time_of_day() -> String:
	return world_coord.cycle_time_of_day()


func _sync_player_controls_for_modals() -> void:
	## Authoritative control + mouse-look gate across ALL in-play modals.
	if player == null:
		return
	var modal_open: bool = (
		photo_mode_active
		or (room_lobby_overlay != null and room_lobby_overlay.visible)
		or (director_overlay != null and director_overlay.is_open())
		or (npc_dialogue_overlay != null and npc_dialogue_overlay.is_open())
		or (species_tree_overlay != null and species_tree_overlay.is_open())
	)
	player.set_controls_active((current_ui_screen == SCREEN_PLAY) and not modal_open)


func _on_splat_postcard_shared(ev: Dictionary) -> void:
	world_coord.on_splat_postcard_shared(ev)


func _on_splat_postcard_downloaded(scsplat_bytes: PackedByteArray, title: String, city_id: String, sha256_hex: String) -> void:
	world_coord.on_splat_postcard_downloaded(scsplat_bytes, title, city_id, sha256_hex)


func open_room_lobby() -> void:
	room_coord.open_room_lobby()


func _on_map_drop_into_district(district_id: String, spawn_pos: Vector3) -> void:
	world_coord.on_map_drop_into_district(district_id, spawn_pos)


func _is_any_modal_overlay_open() -> bool:
	return (
		(species_tree_overlay != null and species_tree_overlay.is_open())
		or (director_overlay != null and director_overlay.is_open())
		or (npc_dialogue_overlay != null and npc_dialogue_overlay.is_open())
		or (room_lobby_overlay != null and room_lobby_overlay.visible)
	)


func _unhandled_input(event: InputEvent) -> void:
	# Strictly block background world hotkeys whenever any modal overlay is open!
	if _is_any_modal_overlay_open():
		if event is InputEventKey:
			var mk := event as InputEventKey
			if mk.pressed and not mk.echo:
				if mk.keycode == KEY_ESCAPE:
					if director_overlay != null and director_overlay.is_open():
						director_overlay.close_director()
					elif species_tree_overlay != null and species_tree_overlay.is_open():
						species_tree_overlay.close_atlas()
					elif npc_dialogue_overlay != null and npc_dialogue_overlay.is_open():
						npc_dialogue_overlay.close_dialogue()
					elif room_lobby_overlay != null and room_lobby_overlay.visible:
						room_lobby_overlay.close_overlay()
						_sync_player_controls_for_modals()
					get_viewport().set_input_as_handled()
				elif mk.keycode == KEY_TAB and director_overlay != null and director_overlay.is_open():
					director_overlay.close_director()
					get_viewport().set_input_as_handled()
				elif mk.keycode == KEY_K and species_tree_overlay != null and species_tree_overlay.is_open():
					species_tree_overlay.close_atlas()
					get_viewport().set_input_as_handled()
				elif mk.keycode == KEY_L and room_lobby_overlay != null and room_lobby_overlay.visible:
					room_lobby_overlay.close_overlay()
					_sync_player_controls_for_modals()
					get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("toggle_inspect"):
		if current_ui_screen == SCREEN_PLAY:
			set_ui_screen(SCREEN_INSPECT)
		elif current_ui_screen == SCREEN_INSPECT:
			set_ui_screen(SCREEN_PLAY)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			if k.keycode == KEY_TAB and current_ui_screen == SCREEN_PLAY:
				open_director("activities")
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_M:
				if current_ui_screen == SCREEN_MAP:
					set_ui_screen(SCREEN_PLAY)
				elif current_ui_screen == SCREEN_PLAY or current_ui_screen == SCREEN_INSPECT:
					set_ui_screen(SCREEN_MAP)
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_L:
				if room_lobby_overlay != null and room_lobby_overlay.visible:
					room_lobby_overlay.close_overlay()
					_sync_player_controls_for_modals()
				else:
					open_room_lobby()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_T and current_ui_screen == SCREEN_PLAY:
				cycle_time_of_day()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_G and current_ui_screen == SCREEN_PLAY:
				var active_b: Dictionary = hud.get_active_priority_banner() if hud != null else {}
				if not active_b.is_empty() and String(active_b.get("primary_key", "")) == "G":
					_on_hud_priority_banner_action(String(active_b.get("id", "")), "primary", active_b.get("payload", {}))
				else:
					var next_city := CityRegistryCls.get_next_city_id(active_city_id, true)
					switch_active_city(next_city)
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_N and current_ui_screen == SCREEN_PLAY:
				if city_portal_ring != null:
					var dest_id := city_portal_ring.cycle_destination_city(true)
					var d_spec := CityRegistryCls.get_city_spec(dest_id)
					if hud != null:
						hud.show_toast("PORTAL SET · %s (%s)" % [String(d_spec.get("name", dest_id)).to_upper(), String(d_spec.get("country", "")).to_upper()], 2.6)
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_B and current_ui_screen == SCREEN_PLAY:
				_toggle_or_spawn_coop_boss()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_F and current_ui_screen == SCREEN_PLAY:
				_trigger_nearby_npc_interaction()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_Y and current_ui_screen == SCREEN_PLAY and pvp_match != null and pvp_match.has_incoming_challenge():
				pvp_match.accept_incoming_challenge()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_X and current_ui_screen == SCREEN_PLAY and pvp_match != null and pvp_match.has_incoming_challenge():
				pvp_match.decline_incoming_challenge()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_X and current_ui_screen == SCREEN_PLAY and hud != null and String(hud.get_active_priority_banner().get("secondary_key", "")) == "X":
				var x_banner: Dictionary = hud.get_active_priority_banner()
				_on_hud_priority_banner_action(String(x_banner.get("id", "")), "secondary", x_banner.get("payload", {}))
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_V and current_ui_screen == SCREEN_PLAY:
				toggle_control_mode()
				get_viewport().set_input_as_handled()
			elif (k.keycode == KEY_U or (k.keycode == KEY_C and k.shift_pressed)) and (current_ui_screen == SCREEN_PLAY or current_ui_screen == SCREEN_INSPECT):
				open_trainer_creator()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_C and current_ui_screen == SCREEN_INSPECT:
				open_trainer_creator()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_C and current_ui_screen == SCREEN_PLAY:
				if player != null and player.has_method("recenter_camera_behind_character"):
					player.recenter_camera_behind_character()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_K and (current_ui_screen == SCREEN_PLAY or current_ui_screen == SCREEN_INSPECT):
				if species_tree_overlay != null and species_tree_overlay.is_open():
					species_tree_overlay.close_atlas()
				else:
					open_species_tree()
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_P and current_ui_screen == SCREEN_PLAY:
				_set_photo_mode_active(not photo_mode_active)
				get_viewport().set_input_as_handled()
			elif k.keycode == KEY_ESCAPE:
				if species_tree_overlay != null and species_tree_overlay.is_open():
					species_tree_overlay.close_atlas()
					get_viewport().set_input_as_handled()
				elif npc_dialogue_overlay != null and npc_dialogue_overlay.is_open():
					npc_dialogue_overlay.close_dialogue()
					get_viewport().set_input_as_handled()
				elif room_lobby_overlay != null and room_lobby_overlay.visible:
					room_lobby_overlay.close_overlay()
					_sync_player_controls_for_modals()
					get_viewport().set_input_as_handled()
				elif current_ui_screen == SCREEN_CREATOR:
					set_ui_screen(_creator_return_screen)
					get_viewport().set_input_as_handled()
				elif current_ui_screen != SCREEN_PLAY:
					set_ui_screen(SCREEN_PLAY)
					get_viewport().set_input_as_handled()
				elif player != null and player.has_method("release_action_mouse_look") and player.free_mouse_look_enabled:
					player.release_action_mouse_look()
					get_viewport().set_input_as_handled()
			elif current_ui_screen == SCREEN_PLAY and k.keycode >= KEY_4 and k.keycode <= KEY_9:
				var idx: int = int(k.keycode - KEY_1)
				if idx < golden_blueprints.size():
					player.switch_to_specimen(idx)
					get_viewport().set_input_as_handled()


# =============================================================================
# 60 Hz Simulation Loop: Reactions, NPC Trainers, Multiplayer, Slow-Mo & Streaming
# =============================================================================

func _process(delta: float) -> void:
	# Restore real-time speed smoothly after Perfect Dodge Witch-Time slow-mo!
	if _slowmo_end_usec > 0 and Time.get_ticks_usec() >= _slowmo_end_usec:
		_reset_time_scale()

	# Single-stepped ambient across all Global Cities ONLY when 3D world is visible!
	if current_ui_screen == SCREEN_PLAY or current_ui_screen == SCREEN_TITLE:
		if active_city_id == CitySwitcherCls.CITY_TOKYO and city_switcher != null and city_switcher.visible:
			city_switcher.step_ambient(delta, _combat_focus_pos, _combat_activity_timer > 0.0)
		elif active_city_id == CITY_LONDON and london_builder != null and london_builder.visible:
			london_builder.step_world(delta, sim_tick, player.global_position if player != null else Vector3.ZERO, _combat_focus_pos, _combat_activity_timer > 0.0)
		elif active_city_id == CITY_SEOUL and seoul_builder != null and seoul_builder.visible:
			seoul_builder.step_world(delta, sim_tick, player.global_position if player != null else Vector3.ZERO, _combat_focus_pos, _combat_activity_timer > 0.0)
		elif city_switcher != null and city_switcher.get_regional_builder(active_city_id) != null:
			var rb_act := city_switcher.get_regional_builder(active_city_id)
			if rb_act.visible:
				rb_act.step_world(delta, player.global_position if player != null else Vector3.ZERO, _combat_focus_pos, _combat_activity_timer > 0.0)

	if current_ui_screen == SCREEN_TITLE and player != null:
		player._cam_yaw += delta * 0.14
	elif current_ui_screen == SCREEN_MAP:
		_beacon_sync_timer += delta
		if _beacon_sync_timer >= 0.35:
			_beacon_sync_timer = 0.0
			_push_live_map_beacons()


func _physics_process(delta: float) -> void:
	if _hitstop_timer > 0.0:
		_hitstop_timer = maxf(0.0, _hitstop_timer - delta)
		return

	sim_tick += 1

	# 1. Advance Tier A Reaction Graph Prop TTLs at 60 Hz every 10 ticks ONLY during active gameplay
	if current_ui_screen == SCREEN_PLAY and sim_tick % 10 == 0:
		var props_dict := _get_active_world_props_dict()
		var current_nodes := _get_active_sim_props()
		var stepped := RG.step_prop_ttls(current_nodes, 10)
		for sn in stepped:
			if props_dict.has(sn.id):
				var wp: WorldPropCls = props_dict[sn.id]
				if (
					wp.sim_node.state != sn.state
					or wp.sim_node.state_ttl_ticks != sn.state_ttl_ticks
					or wp.sim_node.material_mask != sn.material_mask
				):
					wp.sync_from_sim(sn)

	# 2. Step Rival AI, Trainer, Autonomous 1-3 Squad, Community Events, Pedestrians, NPCs, HUD & Room Sync
	var modal_blocking_combat: bool = (
		photo_mode_active
		or (director_overlay != null and director_overlay.is_open())
		or (npc_dialogue_overlay != null and npc_dialogue_overlay.is_open())
		or (room_lobby_overlay != null and room_lobby_overlay.visible)
		or (species_tree_overlay != null and species_tree_overlay.is_open())
	)
	if current_ui_screen == SCREEN_PLAY or current_ui_screen == SCREEN_TITLE:
		if trainer_ctrl != null and player != null:
			var surf := "wet_cobble" if (active_city_id == CITY_LONDON and current_time_of_day == "twilight") else "stone"
			trainer_ctrl.set_surface_kind(surf)
			trainer_ctrl.step_trainer(delta, player.velocity, player._facing_yaw, player.is_sprinting or player._dash_timer > 0.0)
		if optical_companion_3d != null and is_instance_valid(optical_companion_3d) and player != null:
			optical_companion_3d.step_companion(delta, player.global_position, player._facing_yaw)
		if squad_ai != null and player != null and not modal_blocking_combat:
			var targets: Array = _collect_live_combat_targets() if current_ui_screen == SCREEN_PLAY else []
			var obs_c: Array = chunk_loader.get_obstacle_circles() if (active_city_id == CitySwitcherCls.CITY_NYC and chunk_loader != null) else []
			squad_ai.step_squad(delta, player.global_position, player._facing_yaw, targets, _get_active_sim_props(), obs_c)

	if current_ui_screen == SCREEN_TITLE or current_ui_screen == SCREEN_PLAY:
		if living_detailer != null and is_instance_valid(living_detailer):
			living_detailer.step_living_world(delta)

	# The Plaza Ball keeps simulating on every screen so it stays in step with the room.
	if ball_coord != null:
		ball_coord.step(delta, current_ui_screen == SCREEN_PLAY and not modal_blocking_combat)

	if current_ui_screen == SCREEN_PLAY:
		if plaza_lanterns != null and is_instance_valid(plaza_lanterns) and player != null and not modal_blocking_combat:
			plaza_lanterns.step_lanterns(delta, player.global_position)
		if community_event != null and community_event.is_event_active():
			community_event.step_event(delta)
		if coop_boss != null and coop_boss.is_boss_active() and not modal_blocking_combat:
			coop_boss.step_combat(delta, player)
			_combat_activity_timer = maxf(_combat_activity_timer, 3.5)
		if rival != null and player != null and not modal_blocking_combat:
			rival.step_ai(delta, player.global_position)
		if spatial_sim != null and player != null and not modal_blocking_combat:
			spatial_sim.step_spatial_sim(delta, _collect_spatial_combatants())
			player.external_slow_mult = spatial_sim.get_movement_slow_multiplier_at(player.global_position, "player")
		if _combat_activity_timer > 0.0:
			_combat_activity_timer = maxf(0.0, _combat_activity_timer - delta)
		if audio_engine != null:
			var intensity := clampf(_combat_activity_timer / 4.5, 0.0, 1.0)
			if rival != null and rival.is_staggered:
				intensity = 1.0
			audio_engine.set_combat_intensity(intensity)
			audio_engine.set_music_state("combat" if intensity > 0.12 else "explore")

		# Step Active Global City Trainers & Live Multi-Squad Trainer Duels across ALL 4 Cities!
		var active_trainers := _get_active_city_trainers()
		if trainer_duel != null and trainer_duel.is_duel_active() and player != null:
			trainer_duel.step_duel(delta, player.global_position, player)
			if combat_overlay != null:
				trainer_duel.record_style_rank(combat_overlay.get_style_rank())
			_combat_activity_timer = maxf(_combat_activity_timer, 3.5)
			hud.hide_interact_prompt()
			hud.set_interact_focus_active(false)
			if combat_overlay != null:
				combat_overlay.clear_interact_focus_target()
			_sync_lumi_play_reactivity({}, false)
			if mobile_touch_controls != null:
				mobile_touch_controls.set_interact_action("")
		elif active_trainers != null and player != null:
			if active_trainers.has_method("set_use_2d_repulsion_labels") and not active_trainers.is_using_2d_repulsion_labels():
				active_trainers.set_use_2d_repulsion_labels(true)
			active_trainers.step_trainers(delta, player.global_position)
			if combat_overlay != null and active_trainers.has_method("get_world_label_descriptors"):
				var w_labels: Array[Dictionary] = active_trainers.get_world_label_descriptors(player.global_position)
				if city_portal_ring != null and is_instance_valid(city_portal_ring) and city_portal_ring.visible:
					w_labels.append(city_portal_ring.get_world_label_descriptor())
				if city_curiosity_props != null and is_instance_valid(city_curiosity_props):
					w_labels.append_array(city_curiosity_props.get_world_label_descriptors())
				combat_overlay.set_world_label_targets(w_labels, player.global_position)
			if city_portal_ring != null and is_instance_valid(city_portal_ring) and city_portal_ring.visible:
				city_portal_ring.step_portal(delta, player.global_position, player.get_camera())
			var near_curiosity: Dictionary = city_curiosity_props.get_nearest_prop(player.global_position, 4.4) if city_curiosity_props != null else {}
			var near_peer: RemotePeerCls = _get_nearest_remote_peer(player.global_position, 9.0)
			var near_t := active_trainers.get_nearest_interactable_trainer(player.global_position, 9.0)
			var dlg_open: bool = npc_dialogue_overlay != null and npc_dialogue_overlay.is_open()
			var pvp_busy: bool = pvp_match != null and pvp_match.is_match_active()
			var focus_target_info: Dictionary = {}
			if not dlg_open and not pvp_busy and pvp_match != null and pvp_match.has_incoming_challenge():
				# The duel invite is already the top-center alert with its own keys; nothing repeats here.
				pass
			elif not dlg_open and not pvp_busy and not near_curiosity.is_empty():
				var c_name := String(near_curiosity.get("name", "CURIOSITY")).to_upper()
				var c_txt := "INTERACT · %s" % c_name
				if mobile_touch_controls != null:
					mobile_touch_controls.set_interact_action(c_txt)
				focus_target_info = {
					"id": String(near_curiosity.get("id", "curiosity")),
					"world_pos": near_curiosity.get("pos", Vector3.ZERO),
					"height_m": 1.25,
					"title": c_name,
					"subtitle": "CURIOSITY PROP",
					"action_key": "F",
				}
			elif not dlg_open and not pvp_busy and near_peer != null:
				var p_txt_peer := "DUEL LIVE · %s (%s)" % [near_peer.player_name.to_upper(), near_peer.species_name.to_upper()]
				if mobile_touch_controls != null:
					mobile_touch_controls.set_interact_action(p_txt_peer)
				focus_target_info = {
					"id": near_peer.peer_id,
					"world_pos": near_peer.global_position,
					"height_m": 1.65,
					"title": "DUEL · %s" % near_peer.player_name.to_upper(),
					"subtitle": "FIRETEAM SCOUT",
					"action_key": "F",
				}
			elif not near_t.is_empty() and not dlg_open:
				var tn := String(near_t.get("trainer_name", "TRAINER")).to_upper()
				var sn := String(near_t.get("species_name", "SCANMON")).to_upper()
				var p_txt := "TALK · %s & %s" % [tn, sn]
				if mobile_touch_controls != null:
					mobile_touch_controls.set_interact_action(p_txt)
				focus_target_info = {
					"id": String(near_t.get("trainer_id", "npc_" + tn.to_lower())),
					"world_pos": near_t.get("pos", Vector3.ZERO),
					"height_m": 1.68,
					"title": "TALK · %s" % tn,
					"subtitle": "QUEST · DUEL",
					"action_key": "F",
				}
			elif mobile_touch_controls != null:
				mobile_touch_controls.set_interact_action("")

			# One interact prompt, in one place: the world cue on the target while it is on screen,
			# else the HUD's contextual prompt. Never both, none during a fight, and in touch play
			# the touch layer's interact button is the prompt.
			var top_occ: String = hud.get_top_center_occupant()
			var fight_on: bool = _combat_activity_timer > 0.35 or (coop_boss != null and coop_boss.is_boss_active()) or pvp_busy or top_occ == "boss" or top_occ == "rival"
			var touch_play: bool = mobile_touch_controls != null and mobile_touch_controls.visible
			hud.set_combat_engaged(fight_on)
			if combat_overlay != null:
				combat_overlay.set_combat_engaged(fight_on)
				combat_overlay.set_touch_mode(touch_play)
			var cue_on_screen: bool = false
			if combat_overlay != null:
				if not focus_target_info.is_empty() and not modal_blocking_combat:
					combat_overlay.set_interact_focus_target(focus_target_info)
					cue_on_screen = combat_overlay.get_interact_cue_count() > 0
				else:
					combat_overlay.clear_interact_focus_target()
			hud.set_interact_focus_active(cue_on_screen)
			if focus_target_info.is_empty() or cue_on_screen or modal_blocking_combat or fight_on or touch_play:
				hud.hide_interact_prompt()
			else:
				hud.show_interact_prompt(String(focus_target_info.get("title", "INTERACT")), "F")
			_sync_lumi_play_reactivity(focus_target_info, dlg_open)
		else:
			hud.hide_interact_prompt()
			hud.set_interact_focus_active(false)
			if mobile_touch_controls != null:
				mobile_touch_controls.set_interact_action("")
			if combat_overlay != null:
				combat_overlay.clear_interact_focus_target()
			_sync_lumi_play_reactivity({}, false)

		if hud != null and player != null and rival != null:
			var boss_on := coop_boss != null and coop_boss.is_boss_active()
			var duel_on := trainer_duel != null and trainer_duel.is_duel_active()
			var pvp_on := pvp_match != null and pvp_match.is_match_active()
			var rival_hostile := rival.is_actively_hostile()
			hud.set_rival_panel_visible((not boss_on) and (duel_on or pvp_on or rival_hostile))

		# Live allies, enemies and wild Scanmon for the overlay's world markers.
		if combat_overlay != null and player != null:
			combat_overlay.set_combatant_markers(_collect_combatant_markers(), player.global_position)
			# World tags stay off 3D Lumi and off the active weakpoint.
			combat_overlay.set_world_keepout(0, optical_companion_3d.global_position if (optical_companion_3d != null and optical_companion_3d.visible) else Vector3.INF)
			combat_overlay.set_world_keepout(1, coop_boss.get_active_weakpoint_world_pos() if (coop_boss != null and coop_boss.is_boss_active()) else Vector3.INF)

		if active_city_id == CitySwitcherCls.CITY_NYC:
			if pedestrian_crowd != null and player != null:
				var lead_bp: Dictionary = player.active_blueprint
				var is_fd: bool = bool(lead_bp.get("is_first_discovery", false)) or String(lead_bp.get("encounter_mode", "")) == "FIRST_DISCOVERY_GENESIS"
				var raid_on: bool = (coop_boss != null and coop_boss.is_boss_active()) or (community_event != null and community_event.is_event_active())
				pedestrian_crowd.set_player_creature_context(is_fd, String(lead_bp.get("display_name", "Scanmon")), raid_on, active_city_id)
				pedestrian_crowd.step_crowd(delta, player.global_position, _combat_focus_pos, _combat_activity_timer > 0.0)
			# Periodically update district label as player crosses West Village / Wash Sq / Astor Place / SoHo
			_streaming_check_timer += delta
			if _streaming_check_timer >= 0.45 and chunk_loader != null and player != null:
				_streaming_check_timer = 0.0
				var d_info := chunk_loader.get_district_for_position(player.global_position)
				var d_name := String(d_info.get("district_name", ""))
				if not d_name.is_empty():
					hud.set_district_label(d_name.to_upper())

		# Proximity Busker Spatial Acoustic Blending during calm exploration
		if _combat_activity_timer <= 0.0 and audio_engine != null and player != null and active_trainers != null:
			_busker_audio_timer = maxf(0.0, _busker_audio_timer - delta)
			if _busker_audio_timer <= 0.0:
				for b_pos in active_trainers.get_busker_positions():
					var bd: float = Vector2(player.global_position.x - b_pos.x, player.global_position.z - b_pos.z).length()
					if bd <= 11.5:
						var atten_db: float = lerpf(-8.0, -22.0, clampf(bd / 11.5, 0.0, 1.0))
						audio_engine.play_reaction_sfx("wood_marimba" if sim_tick % 2 == 0 else "glass_harmonic", atten_db)
						_busker_audio_timer = 4.6
						break

		if hud != null and player != null:
			var cd_ratios: Dictionary = player.get_cooldown_ratios()
			if player.dag_executor != null:
				# Seconds left per move, so a tile on cooldown shows a countdown, not only a sweep.
				var tick_s: float = 1.0 / float(maxi(1, Engine.physics_ticks_per_second))
				for cd_slot in HUD_COOLDOWN_SECONDS_KEYS:
					cd_ratios[HUD_COOLDOWN_SECONDS_KEYS[cd_slot]] = float(player.dag_executor.get_cooldown_remaining_ticks(cd_slot)) * tick_s
			hud.update_cooldowns(cd_ratios)
			if hud.has_method("update_stamina"):
				hud.update_stamina(player.stamina, player.stamina_max, player.is_sprinting, player.stamina_exhausted)
			hud.set_compass_yaw(player._cam_yaw)
			_sync_live_tracked_waypoint()
			_squad_hud_sync_timer += delta
			if _squad_hud_sync_timer >= 0.20:
				_squad_hud_sync_timer = 0.0
				_sync_hud_squad_state()
		if mobile_touch_controls != null and player != null:
			mobile_touch_controls.set_dodge_cooldown_ratio(clampf(player.cd_dash / 0.95, 0.0, 1.0))

		# Broadcast local player state at 20 Hz when connected to a Shared Room! (accurate city chunk ID!)
		if room_client != null and room_client.is_connected_to_room() and player != null:
			var spd := Vector2(player.velocity.x, player.velocity.z).length()
			var anim_s := "Walk" if spd > 0.4 else "Idle"
			var dist_s: String = active_city_id
			if active_city_id == CitySwitcherCls.CITY_NYC and chunk_loader != null:
				dist_s = String(chunk_loader.get_district_for_position(player.global_position).get("chunk_id", "nyc_wash_sq_0_0"))
			var sq_pos: Array = squad_ai.get_deployed_positions() if squad_ai != null else []
			room_client.send_local_state(
				player.global_position,
				player._facing_yaw,
				Vector2(player.velocity.x, player.velocity.z),
				anim_s,
				player.coherence,
				player.poise,
				dist_s,
				control_mode,
				sq_pos
			)


func _get_active_city_trainers() -> NPCTrainersCls:
	return world_coord.get_active_city_trainers()


func _toggle_or_spawn_coop_boss() -> void:
	combat_coord.toggle_or_spawn_coop_boss()


func _set_photo_mode_active(enabled: bool) -> void:
	world_coord.set_photo_mode_active(enabled)
	_apply_play_hud_visibility()


func _trigger_nearby_npc_interaction() -> void:
	combat_coord.trigger_nearby_npc_interaction()
	_apply_play_hud_visibility()


func _trigger_nearby_trainer_duel() -> void:
	combat_coord.trigger_nearby_trainer_duel()


func _get_active_sim_props() -> Array[RG.PropNode]:
	return world_coord.get_active_sim_props()


func _get_active_world_props_dict() -> Dictionary:
	return world_coord.get_active_world_props_dict()


func _spawn_active_puddle(sp: RG.PropNode) -> void:
	world_coord.spawn_active_puddle(sp)


func _compute_live_combat_context_flags(caster_pos: Vector3, fwd: Vector3, slot: String) -> int:
	return combat_coord.compute_live_combat_context_flags(caster_pos, fwd, slot)


func _on_player_combo_hit_landed(combo_step: int, is_counter: bool, world_pos: Vector3) -> void:
	combat_coord.on_player_combo_hit_landed(combo_step, is_counter, world_pos)


func _on_perfect_dodge_slowmo_requested(duration_s: float, time_scale: float) -> void:
	combat_coord.on_perfect_dodge_slowmo_requested(duration_s, time_scale)


func _on_player_ability_dag_executed(exec_dict: Dictionary) -> void:
	combat_coord.on_player_ability_dag_executed(exec_dict)


func _on_player_ability_dispatched(origin: Vector3, forward: Vector3, channel: String, magnitude_milli: int, range_m: float, radius_m: float, label: String) -> void:
	combat_coord.on_player_ability_dispatched(origin, forward, channel, magnitude_milli, range_m, radius_m, label)


func _process_reaction_events(tick_result: RG.ReactionTickResult) -> void:
	combat_coord.process_reaction_events(tick_result)


func _get_prop_world_pos(pid: String) -> Vector3:
	return world_coord.get_prop_world_pos(pid)


func _channel_color(channel: String) -> Color:
	match channel:
		"Electric":
			return Color(0.35, 0.88, 1.0)
		"Thermal":
			return Color(1.0, 0.48, 0.22)
		"Fluid":
			return Color(0.35, 0.72, 0.96)
		"Acoustic":
			return Color(0.95, 0.78, 0.36)
		"Optical":
			return Color(0.96, 0.94, 0.62)
		_:
			return Color(0.92, 0.76, 0.58)


func _on_player_switched(bp: Dictionary) -> void:
	hud.update_player_blueprint(bp, player.active_index)
	var is_mid_combat: bool = current_ui_screen == SCREEN_PLAY and (_combat_activity_timer > 0.0 or (trainer_duel != null and trainer_duel.is_duel_active()))
	if is_mid_combat:
		var mat_fam: String = String(bp.get("taxonomy", {}).get("dominant_material", "ceramic_mineral"))
		var accent_col: Color = UIKit.get_material_palette(mat_fam).get("accent", Color("#DE7A56"))
		if combat_overlay != null:
			combat_overlay.trigger_tag_in_flash(String(bp.get("display_name", "SCANMON")), accent_col)
		if vfx_pool != null and player != null:
			vfx_pool.spawn_hit_burst(player.global_position + Vector3(0.0, 0.8, 0.0), accent_col)
		if audio_engine != null:
			audio_engine.play_tag_in_assist()
	elif audio_engine != null:
		audio_engine.play_creature_voice_for_blueprint(bp, "greet")
	if room_client != null and room_client.is_connected_to_room():
		room_client.send_blueprint_update(bp, _hatch_broadcast_pending)
	_hatch_broadcast_pending = false
	var pretty_mat: String = String(bp.get("taxonomy", {}).get("material_family", "ceramic_mineral")).replace("_", " ").to_upper()
	hud.show_toast("%s%s · %s" % [
		"QUICK ASSIST: " if is_mid_combat else "ACTIVE: ",
		String(bp.get("display_name", "")).to_upper(),
		pretty_mat,
	], 2.0)


func _on_inspection_specimen_selected(idx: int) -> void:
	if player != null and idx != player.active_index and idx < golden_blueprints.size():
		player.switch_to_specimen(idx)


func _on_player_petted(c_name: String, quirk: String) -> void:
	platform_bridge.trigger_haptic("pet")
	if audio_engine != null and player != null:
		audio_engine.play_creature_voice_for_blueprint(player.active_blueprint, "pet")
	if room_client != null and room_client.is_connected_to_room():
		room_client.send_emote("pet")
	hud.show_toast("%s loves that! %s" % [c_name, quirk], 2.5)


func _on_player_perfect_dodge(world_pos: Vector3) -> void:
	vfx_pool.spawn_hit_burst(world_pos + Vector3(0.0, 0.6, 0.0), Color(0.45, 0.96, 1.0))
	if audio_engine != null:
		audio_engine.play_reaction_sfx("perfect_dodge")
	platform_bridge.trigger_haptic("medium")


func _on_rival_telegraph_started(r_name: String, _kind: String, center: Vector3, radius_m: float, dur_s: float) -> void:
	platform_bridge.trigger_haptic("light")
	if player != null:
		player.notify_rival_attack_incoming(center, radius_m, dur_s)
	if audio_engine != null:
		audio_engine.play_reaction_sfx("ability_windup", -4.0)
	if current_ui_screen == SCREEN_PLAY and combat_overlay != null:
		combat_overlay.show_action_prompt("%s ATTACK · EVADE" % r_name.to_upper(), "SHIFT", maxf(dur_s, 1.0))


func _on_rival_attacked_player(dmg_c: float, dmg_p: float, kb: Vector3) -> void:
	_combat_activity_timer = 5.0
	_combat_focus_pos = player.global_position
	# Skip false red damage popup & hit_heavy SFX when i-frame Perfect Dodge evades!
	var took_hit: bool = player.take_damage(dmg_c, dmg_p, kb)
	if not took_hit:
		return
	if combat_overlay != null:
		combat_overlay.spawn_damage_popup(player.global_position + Vector3(0.0, 1.1, 0.0), int(round(dmg_c)), "player_hit", "")
	if audio_engine != null:
		audio_engine.play_reaction_sfx("hit_heavy")
	platform_bridge.trigger_haptic("medium")


func _on_rival_staggered(r_name: String) -> void:
	_hitstop_timer = _hitstop_heavy_s
	player.add_camera_trauma(0.55)
	vfx_pool.spawn_coherence_break_burst(rival.global_position, Color(1.0, 0.86, 0.30))
	if combat_overlay != null:
		combat_overlay.spawn_damage_popup(rival.global_position + Vector3(0.0, 1.4, 0.0), 0, "break", "COHERENCE BREAK!!")
		combat_overlay.register_style_bonus(160.0, "COHERENCE BREAK!")
	if audio_engine != null:
		audio_engine.play_reaction_sfx("stagger_break")


# =============================================================================
# Real-Time Shared Room Multiplayer Handlers
# =============================================================================

func _on_join_room_requested(server_url: String, room_code: String, player_name: String) -> void:
	room_coord.on_join_room_requested(server_url, room_code, player_name)


func _on_leave_room_requested() -> void:
	room_coord.on_leave_room_requested()


func _on_room_connected(room_code: String) -> void:
	room_coord.on_room_connected(room_code)


func _on_room_disconnected(reason: String) -> void:
	room_coord.on_room_disconnected(reason)


func _on_room_peer_joined(peer_id: String, peer_info: Dictionary) -> void:
	room_coord.on_room_peer_joined(peer_id, peer_info)


func _on_room_peer_state_updated(peer_id: String, state: Dictionary) -> void:
	room_coord.on_room_peer_state_updated(peer_id, state)


func _on_room_peer_blueprint_updated(peer_id: String, bp: Dictionary) -> void:
	room_coord.on_room_peer_blueprint_updated(peer_id, bp)


func _on_room_peer_ability_received(peer_id: String, ev: Dictionary) -> void:
	room_coord.on_room_peer_ability_received(peer_id, ev)


func _on_room_peer_world_reaction_received(peer_id: String, ev: Dictionary) -> void:
	room_coord.on_room_peer_world_reaction_received(peer_id, ev)


func _on_room_peer_emote_received(peer_id: String, emote: Dictionary) -> void:
	room_coord.on_room_peer_emote_received(peer_id, emote)


func _on_room_peer_left(peer_id: String) -> void:
	room_coord.on_room_peer_left(peer_id)


func _clear_all_remote_peers() -> void:
	room_coord.clear_all_remote_peers()


func _refresh_room_lobby_peers() -> void:
	room_coord.refresh_room_lobby_peers()


func _build_peer_map_beacons() -> Array[Dictionary]:
	return room_coord.build_peer_map_beacons()


func _push_live_map_beacons() -> void:
	room_coord.push_live_map_beacons()


# =============================================================================
# Scan -> Emergence -> 3D Materialize -> Inspect Flow
# =============================================================================

func _on_scan_subject_requested(preset_id: String, use_live_gateway: bool) -> void:
	platform_bridge.trigger_haptic("light")
	if audio_engine != null:
		audio_engine.play_ui_sfx("emergence_distill")
	if use_live_gateway:
		if platform_bridge.is_ios_native_available():
			scan_screen.set_status_message("Opening the camera.")
			platform_bridge.capture_photo_or_import()
		else:
			scan_screen.enter_camera_mode()
		return

	var target_bp: Dictionary = {}
	var is_new := false
	match preset_id:
		"ceramic_mug":
			target_bp = golden_blueprints[0]
		"copper_spring":
			target_bp = golden_blueprints[1] if golden_blueprints.size() > 1 else golden_blueprints[0]
		"wool_bolster":
			target_bp = golden_blueprints[2] if golden_blueprints.size() > 2 else golden_blueprints[0]
		_:
			target_bp = golden_blueprints[3] if golden_blueprints.size() > 3 else build_prism_specimen_blueprint()
			is_new = golden_blueprints.size() <= 3

	_pending_emergence_bp = target_bp
	_pending_emergence_meta = {}
	_pending_emergence_is_new = is_new
	emergence_screen.start_emergence(target_bp, true)
	set_ui_screen(SCREEN_EMERGENCE, true)


func _on_scan_photo_file_requested(image_path: String) -> void:
	## A photo the player dropped or picked goes to the scan server.
	if platform_bridge != null:
		platform_bridge.trigger_haptic("light")
	if audio_engine != null:
		audio_engine.play_ui_sfx("emergence_distill")
	if scan_screen != null:
		scan_screen.set_status_message("Sending %s." % image_path.get_file())
	_scan_photo_from_camera = false
	if platform_bridge != null:
		platform_bridge.capture_photo_or_import(image_path)


func _on_scan_camera_photo_requested(image: Image) -> void:
	## The frame the player just took with the laptop camera goes to the scan server.
	platform_bridge.trigger_haptic("light")
	if audio_engine != null:
		audio_engine.play_ui_sfx("emergence_distill")
	_scan_photo_from_camera = true
	platform_bridge.submit_scan_image(image)


func _sync_scan_screen_companion_link() -> void:
	if scan_screen == null or not scan_screen.has_method("set_companion_link"):
		return
	var host_url: String = "http://127.0.0.1:8787"
	var room_code: String = "NYC1"
	var lan_tok: String = ""
	if room_lobby_overlay != null:
		var ws_url := room_lobby_overlay.get_server_url()
		if not ws_url.is_empty():
			host_url = ws_url.replace("wss://", "https://").replace("ws://", "http://")
		room_code = room_lobby_overlay.get_room_code()
		lan_tok = room_lobby_overlay.get_lan_token()
	elif platform_bridge != null:
		host_url = platform_bridge.gateway_url.replace("/v1/scans", "")
		lan_tok = platform_bridge.bearer_token
	scan_screen.set_companion_link(host_url, room_code, lan_tok)


var _marker_height_cache: Dictionary = {}


func _marker_body_height_m(body: Node3D, salt: int = 0) -> float:
	## Measured once per body and cached. 0.0 keeps the caller's fixed offset.
	var key: int = int(body.get_instance_id()) + salt
	if _marker_height_cache.has(key):
		return float(_marker_height_cache[key])
	if _marker_height_cache.size() > 64:
		_marker_height_cache.clear()
	var h: float = SquadAICls.measure_body_height_m(body)
	_marker_height_cache[key] = h
	return h


func _collect_combatant_markers() -> Array[Dictionary]:
	## Collects live Ally (Jade/Ivory + Slot 1/2/3), Enemy (Coral), and Wild (Amber) 3D overhead markers.
	var markers: Array[Dictionary] = []
	if squad_ai != null and squad_ai.has_method("get_ally_combatant_markers"):
		markers.append_array(squad_ai.get_ally_combatant_markers())
	if control_mode == TrainerCtrlCls.CONTROL_SYNCHRO and player != null and player.visible:
		var lead_name: String = String(player.active_blueprint.get("display_name", "Scanmon"))
		var lead_h: float = _marker_body_height_m(player, player.active_index + 1)
		markers.append({
			"id": "ally_synchro_lead",
			"faction": "ally",
			"slot_num": clampi(player.active_index + 1, 1, 3),
			"name": lead_name,
			"world_pos": player.global_position + Vector3(0.0, 0.0 if lead_h > 0.0 else 1.42, 0.0),
			"height_m": lead_h,
			"hp_ratio": clampf(player.coherence / maxf(1.0, player.coherence_max), 0.0, 1.0),
			"poise_ratio": clampf(player.poise / maxf(1.0, player.poise_max), 0.0, 1.0),
			"ai_mode": "synchro",
		})
	if trainer_duel != null and trainer_duel.is_duel_active():
		for m in trainer_duel.opponent_squad:
			if bool(m.get("ko", false)):
				continue
			var n: Variant = m.get("node", null)
			if n == null or not (n is Node3D) or not is_instance_valid(n):
				continue
			var n3 := n as Node3D
			var foe_h: float = _marker_body_height_m(n3)
			markers.append({
				"id": "enemy_duel_%d" % int(m.get("index", 0)),
				"faction": "enemy",
				"name": String(m.get("species_name", m.get("display_name", "Rival"))),
				"world_pos": n3.global_position + Vector3(0.0, 0.0 if foe_h > 0.0 else 1.48, 0.0),
				"height_m": foe_h,
				"hp_ratio": clampf(float(m.get("coherence", 80.0)) / maxf(1.0, float(m.get("coherence_max", 80.0))), 0.0, 1.0),
				"poise_ratio": clampf(float(m.get("poise", 70.0)) / maxf(1.0, float(m.get("poise_max", 70.0))), 0.0, 1.0),
				"staggered": bool(m.get("is_staggered", false)),
				"hostile": true,
			})
	# Skip redundant floating "City Boss" bar over Kaiju chest - the top Raid HP Bar already shows full boss stats!
	if rival != null and is_instance_valid(rival) and rival.visible and rival.coherence > 0.0:
		var rival_h: float = _marker_body_height_m(rival)
		markers.append({
			"id": "wild_rival",
			"faction": "wild",
			"name": rival.display_name.replace("Wild ", ""),
			"world_pos": rival.global_position + Vector3(0.0, 0.0 if rival_h > 0.0 else 1.42, 0.0),
			"height_m": rival_h,
			"hp_ratio": clampf(rival.coherence / maxf(1.0, rival.coherence_max), 0.0, 1.0),
			"poise_ratio": clampf(rival.poise / maxf(1.0, rival.poise_max), 0.0, 1.0),
			"staggered": rival.is_staggered,
			"hostile": rival.is_actively_hostile(),
		})
	return markers


func _on_emergence_reveal_specimen(bp: Dictionary) -> void:
	## The player takes the revealed creature into the world: it becomes the lead companion, the
	## room is told who hatched what, and play starts with it beside the trainer.
	if bp.is_empty():
		set_ui_screen(SCREEN_PLAY, true)
		return
	# The player lands with the sun behind them, so the creature they have just met is seen in the
	# light, in the colours its reveal showed, and not as a grey shape against the light.
	if player != null and _sun_light != null and is_instance_valid(_sun_light) and _sun_light.visible and _sun_light.light_energy > 0.2:
		player._facing_yaw = yaw_down_sun(-_sun_light.global_transform.basis.z, player._facing_yaw)
	_take_creature(bp, _pending_emergence_is_new)
	# The companion stands ahead and to the right of the trainer: look from behind so it is in view.
	if player != null:
		player.recenter_camera_behind_character()
	# The reveal has already shown and voiced the creature: no second fanfare here.
	set_ui_screen(SCREEN_PLAY, true)


static func yaw_down_sun(sun_travel: Vector3, fallback_yaw: float) -> float:
	## The facing that looks the way the sunlight travels, so what is ahead is seen lit. With
	## the sun nearly overhead every side is lit alike and the facing is left as it was.
	var flat := Vector2(sun_travel.x, sun_travel.z)
	if flat.length() < 0.25:
		return fallback_yaw
	return atan2(flat.x, flat.y)


func _take_creature(bp: Dictionary, hatched: bool) -> void:
	## Puts a revealed creature in the roster as the lead and clears what was pending.
	var idx: int = _find_blueprint_index(String(bp.get("specimen_id", "")))
	if idx < 0:
		golden_blueprints.append(bp)
		idx = golden_blueprints.size() - 1
	if quest_store != null:
		quest_store.record_scan_blueprint(bp)
	lead_with_specimen(idx, hatched)
	_pending_emergence_is_new = false
	_pending_emergence_meta = {}


func take_pending_scanned_creature() -> bool:
	## A scanned creature the player has not taken into the world yet (they chose to scan again)
	## still joins the roster as the lead and is announced to the room. Returns whether there
	## was one.
	if not _pending_emergence_is_new or _pending_emergence_bp.is_empty():
		return false
	_take_creature(_pending_emergence_bp, true)
	return true


func lead_with_specimen(idx: int, hatched: bool = false) -> void:
	## Makes one creature of the roster the lead: the active creature, and the first of the squad
	## that walks beside the trainer. `hatched` tells the room it has just come from a scan.
	if idx < 0 or idx >= golden_blueprints.size():
		return
	if idx != 0:
		var first: Variant = golden_blueprints[0]
		golden_blueprints[0] = golden_blueprints[idx]
		golden_blueprints[idx] = first
	var lead: Dictionary = golden_blueprints[0]
	if player != null:
		player.golden_blueprints = golden_blueprints
		_hatch_broadcast_pending = hatched
		player.switch_to_specimen(0)
	if _hatch_broadcast_pending:
		# The switch did not announce it (no player yet, or the switch failed).
		_hatch_broadcast_pending = false
		if room_client != null and room_client.is_connected_to_room():
			room_client.send_blueprint_update(lead, true)
	if squad_ai != null and player != null:
		var rim_tint := Color(String(theme_data.get("lighting", {}).get("rim_tint_hex", "#CFE6FF")))
		var deployed: int = clampi(squad_ai.get_deployed_count(), 1, golden_blueprints.size())
		squad_ai.configure_roster(golden_blueprints, deployed, player.global_position, player._facing_yaw, rim_tint)
	if inspection_screen != null:
		inspection_screen.set_blueprints(golden_blueprints, 0)
	if hud != null:
		hud.set_specimen_roster(golden_blueprints, 0)
		_sync_hud_squad_state()


func keep_scanned_creature(bp: Dictionary) -> bool:
	## Writes a scanned creature to the save so a restart brings it back.
	if not scan_persistence_enabled or progression_store == null:
		return false
	return progression_store.add_scanned_creature(bp)


func restore_scanned_creatures() -> int:
	## Puts the saved scanned creatures back in the roster. The most recent one leads, so it is
	## the creature beside the trainer when play starts. Returns how many were added.
	if progression_store == null:
		return 0
	var added: int = 0
	var newest: int = -1
	for bp in progression_store.get_scanned_creatures():
		var idx: int = _find_blueprint_index(String(bp.get("specimen_id", "")))
		if idx < 0:
			golden_blueprints.append(bp)
			idx = golden_blueprints.size() - 1
			added += 1
		newest = idx
	if newest > 0:
		var first: Variant = golden_blueprints[0]
		golden_blueprints[0] = golden_blueprints[newest]
		golden_blueprints[newest] = first
	if added > 0 and player != null:
		lead_with_specimen(0, false)
	return added


func _on_reveal_beat(beat_id: String, info: Dictionary) -> void:
	## Each beat of the reveal has its sound. The creature's own voice is heard right after it
	## lands (see _on_reveal_cue), or at the end when the reveal was skipped before that.
	if audio_engine == null:
		return
	var skipped_unvoiced: bool = beat_id == "done" and bool(info.get("skipped", false)) and not bool(info.get("voiced", true))
	if skipped_unvoiced:
		audio_engine.play_creature_voice_for_blueprint(emergence_screen.get_blueprint(), "discover")
	var cue: Dictionary = AudioEngineCls.reveal_cue_for_beat(beat_id, info)
	if not cue.is_empty():
		audio_engine.play_reveal_sfx(String(cue["key"]), float(cue["pitch"]))
	if beat_id == "rarity" or beat_id == "name" or beat_id == "discovery":
		platform_bridge.trigger_haptic("medium" if beat_id != "discovery" else "heavy")


func _on_reveal_cue(cue_id: String, info: Dictionary) -> void:
	## The impact of the reveal: one deep hit as the creature lands (lower for a rarer one), then,
	## when the hit-stop lets go, the creature's own voice. One sound at a time.
	if cue_id == "impact" and platform_bridge != null:
		platform_bridge.trigger_haptic("heavy")
	if audio_engine == null:
		return
	if cue_id == "call":
		audio_engine.play_creature_voice_for_blueprint(emergence_screen.get_blueprint(), "discover")
		return
	var cue: Dictionary = AudioEngineCls.reveal_cue_for_moment(cue_id, info)
	if not cue.is_empty():
		audio_engine.play_reveal_sfx(String(cue["key"]), float(cue["pitch"]))


func _prewarm_reveal_cues() -> void:
	## Builds the reveal's sounds one per frame ahead of time, so no beat stalls on its sound.
	if audio_engine == null:
		return
	while is_inside_tree() and audio_engine.prewarm_reveal_bank(1) > 0:
		await get_tree().process_frame


func add_scanned_specimen(bp: Dictionary, switch_to_inspect: bool = false) -> int:
	var sid: String = String(bp.get("specimen_id", ""))
	var existing: int = _find_blueprint_index(sid)
	var target_idx: int = existing
	if existing < 0:
		golden_blueprints.append(bp)
		target_idx = golden_blueprints.size() - 1
	player.golden_blueprints = golden_blueprints
	hud.set_specimen_roster(golden_blueprints, target_idx)
	player.switch_to_specimen(target_idx)
	if inspection_screen != null:
		inspection_screen.set_blueprints(golden_blueprints, target_idx)
	if switch_to_inspect:
		set_ui_screen(SCREEN_INSPECT, true)
	return target_idx


func _find_blueprint_index(specimen_id: String) -> int:
	if specimen_id.is_empty():
		return -1
	for i in range(golden_blueprints.size()):
		if String((golden_blueprints[i] as Dictionary).get("specimen_id", "")) == specimen_id:
			return i
	return -1


func _on_capture_completed(jpeg: PackedByteArray, scale_cm: float, has_depth: bool) -> void:
	## The photo is ready to send. The wait happens on the emergence screen, with the photo that
	## was really sent and the stages the server really reports.
	_last_scan_jpeg = jpeg
	_last_scan_scale_cm = scale_cm
	_last_scan_has_depth = has_depth
	var from_camera: bool = _scan_photo_from_camera
	_last_scan_from_camera = from_camera
	_scan_photo_from_camera = false
	var photo_tex: Texture2D = null
	var img := Image.new()
	if img.load_jpg_from_buffer(jpeg) == OK:
		photo_tex = ImageTexture.create_from_image(img)
	emergence_screen.begin_scan(photo_tex, img if photo_tex != null else null, from_camera)
	set_ui_screen(SCREEN_EMERGENCE, true)
	platform_bridge.scan_via_local_gateway(jpeg, scale_cm, has_depth)
	if from_camera:
		# The camera stage flies the frozen photo over and says when it has landed. If it never
		# says so (no hand-off ran), the photo's tag still appears after the hand-off's length.
		get_tree().create_timer(0.8).timeout.connect(emergence_screen.photo_landed)


func _on_scan_capture_cue(cue: String, pitch: float) -> void:
	## The camera stage's own moments: the object is first seen, then three rising ticks while
	## the lock fills. Losing the object is silent, and the shutter click marks the lock itself.
	if audio_engine == null:
		return
	match cue:
		"found":
			audio_engine.play_ui_sfx("ui_tap")
		"lock_step":
			audio_engine.play_reveal_sfx("reveal_deal", pitch)


func _on_scan_retry_requested() -> void:
	## Sends the same photo again after a failed scan.
	if _last_scan_jpeg.is_empty():
		set_ui_screen(SCREEN_SCAN)
		return
	if audio_engine != null:
		audio_engine.play_ui_sfx("ui_tap")
	_scan_photo_from_camera = _last_scan_from_camera
	_on_capture_completed(_last_scan_jpeg, _last_scan_scale_cm, _last_scan_has_depth)


func _on_gateway_scan_completed(resp: Dictionary) -> void:
	var bp: Variant = resp.get("blueprint", null)
	if typeof(bp) == TYPE_DICTIONARY:
		# The server writes fields it did not set as null. They are dropped here, once, so every
		# reader's default applies (a null where text is expected stops the creature being built).
		var merged_bp: Dictionary = RoomClientCls.without_nulls(bp)
		var meta: Dictionary = {}
		if resp.has("growth_branch"):
			meta["encounter_mode"] = String(resp["growth_branch"])
			merged_bp["encounter_mode"] = String(resp["growth_branch"])
		if bool(resp.get("first_discovery", false)):
			# The server says this scan founded the species, so this player is its pioneer.
			meta["is_first_discovery"] = true
			meta["first_discoverer_name"] = _local_player_name
			merged_bp["is_first_discovery"] = true
			# Kept with the creature so its discoverer is shown by name, never by player id.
			# The room is never sent this field (`blueprint_for_room` leaves it out).
			merged_bp["first_discoverer_name"] = _local_player_name
		if resp.has("pioneer_player_id"):
			meta["first_discoverer_player_id"] = String(resp["pioneer_player_id"])
			merged_bp["first_discoverer_player_id"] = String(resp["pioneer_player_id"])
		_pending_emergence_bp = merged_bp
		_pending_emergence_meta = meta
		_pending_emergence_is_new = true
		# Kept at once, so the creature survives even if the game closes during its reveal.
		keep_scanned_creature(merged_bp)
		if room_client != null:
			room_client.set_gateway_http_base_url(
				platform_bridge.gateway_url.replace("/v1/scans", ""),
				platform_bridge.bearer_token
			)
			room_client.ensure_blueprint_shells_downloaded(merged_bp)
			_sync_gateway_world_content(active_city_id, String(merged_bp.get("species_id", "")))
		# No toast here: the name belongs to the reveal.
		if current_ui_screen == SCREEN_EMERGENCE and emergence_screen.get_phase() == EmergenceScreenCls.Phase.WAITING:
			emergence_screen.present_scan_result(_pending_emergence_bp, meta)
		else:
			emergence_screen.start_emergence(_pending_emergence_bp, true, meta)
			set_ui_screen(SCREEN_EMERGENCE, true)
	else:
		hud.show_toast("Gateway scan succeeded!", 2.2)


func _on_gateway_scan_failed(err: String) -> void:
	if scan_screen != null:
		scan_screen.set_busy(false)
		scan_screen.set_status_message("The scan did not finish. Try again, or hatch a sample.")
	if emergence_screen != null and current_ui_screen == SCREEN_EMERGENCE:
		emergence_screen.show_scan_failure(err)
	else:
		hud.show_toast("The scan did not finish. %s" % err)


func build_prism_specimen_blueprint() -> Dictionary:
	return CombatCoordCls.build_prism_specimen_blueprint(golden_blueprints.size() + 1)


# =============================================================================
# Custom Human Trainer, Autonomous 1-3 Squad, NPC Dialogue & Kaiju Events
# =============================================================================

func open_trainer_creator() -> void:
	if trainer_creator_screen == null:
		return
	if current_ui_screen != SCREEN_CREATOR:
		_creator_return_screen = current_ui_screen if (current_ui_screen == SCREEN_TITLE or current_ui_screen == SCREEN_INSPECT) else SCREEN_PLAY
	var prof: Dictionary = progression_store.get_trainer_profile() if progression_store != null else (trainer_ctrl.get_trainer_profile() if trainer_ctrl != null else {})
	var partner_bp: Dictionary = player.active_blueprint if (player != null and not player.active_blueprint.is_empty()) else (golden_blueprints[0] if not golden_blueprints.is_empty() else {})
	trainer_creator_screen.open_creator(prof, partner_bp)
	set_ui_screen(SCREEN_CREATOR, true)
	if audio_engine != null:
		audio_engine.play_ui_sfx("ui_tab")


func _on_trainer_profile_confirmed(profile: Dictionary) -> void:
	var clean_prof: Dictionary = profile
	if progression_store != null:
		clean_prof = progression_store.set_trainer_profile(profile)
	var cs := String(clean_prof.get("callsign", "Glendon")).strip_edges()
	if not cs.is_empty():
		_local_player_name = cs
	if trainer_ctrl != null:
		trainer_ctrl.set_trainer_profile(clean_prof)
	_broadcast_local_trainer_appearance()
	_sync_hud_squad_state()
	if audio_engine != null:
		audio_engine.play_ui_sfx("first_discovery")
	set_ui_screen(SCREEN_PLAY, true)
	if hud != null:
		hud.show_toast("SCOUT %s READY IN %s!" % [_local_player_name.to_upper(), active_city_id.replace("_", " ").to_upper()], 2.8)


func set_control_mode(mode: String) -> void:
	_apply_control_mode(mode, true)


func toggle_control_mode() -> String:
	var next_mode: String = TrainerCtrlCls.CONTROL_SYNCHRO if control_mode == TrainerCtrlCls.CONTROL_TRAINER else TrainerCtrlCls.CONTROL_TRAINER
	_apply_control_mode(next_mode, true)
	return control_mode


func _apply_control_mode(mode: String, emit_feedback: bool = true) -> void:
	var norm: String = TrainerCtrlCls.CONTROL_SYNCHRO if mode == TrainerCtrlCls.CONTROL_SYNCHRO else TrainerCtrlCls.CONTROL_TRAINER
	control_mode = norm
	var is_trainer_mode: bool = (norm == TrainerCtrlCls.CONTROL_TRAINER)
	if trainer_ctrl != null:
		trainer_ctrl.set_control_mode(norm)
	if player != null:
		player.trainer_command_mode = is_trainer_mode
		player.set_creature_rig_visible(not is_trainer_mode)
	if squad_ai != null:
		squad_ai.set_synchro_override_slot(-1 if is_trainer_mode else (player.active_index if (player != null and player.active_index < 3) else 0))
	_update_camera_framing_for_state()
	if hud != null:
		hud.set_control_mode(norm)
	if mobile_touch_controls != null:
		mobile_touch_controls.set_control_mode(norm)
	_sync_hud_squad_state()
	if emit_feedback:
		if audio_engine != null:
			audio_engine.play_squad_sfx("synchro")
		if hud != null and current_ui_screen == SCREEN_PLAY:
			var lead_name: String = String(player.active_blueprint.get("display_name", "SCANMON")).to_upper() if player != null else "SCANMON"
			hud.show_toast("TRAINER MODE" if is_trainer_mode else "DIRECT CONTROL · %s" % lead_name, 2.0)
		_broadcast_local_trainer_appearance()


func _update_camera_framing_for_state() -> void:
	if player == null:
		return
	var kaiju_active: bool = (coop_boss != null and coop_boss.is_boss_active()) or (community_event != null and community_event.is_event_active())
	if kaiju_active:
		player.set_camera_framing_override(2.1, 10.8)
	elif control_mode == TrainerCtrlCls.CONTROL_TRAINER:
		player.set_camera_framing_override(TrainerCtrlCls.TRAINER_CAMERA_TARGET_Y, TrainerCtrlCls.TRAINER_CAMERA_SPRING_LEN)
	else:
		player.set_camera_framing_override(-1.0, -1.0)


func toggle_squad_slot_deploy(slot_idx: int) -> void:
	if squad_ai == null or player == null:
		return
	if control_mode == TrainerCtrlCls.CONTROL_SYNCHRO:
		if slot_idx >= 0 and slot_idx < golden_blueprints.size():
			player.switch_to_specimen(slot_idx)
			squad_ai.set_synchro_override_slot(slot_idx if slot_idx < 3 else -1)
			_sync_hud_squad_state()
		return
	if slot_idx >= 0 and slot_idx < 3:
		squad_ai.toggle_deploy_slot(slot_idx, player.global_position, player._facing_yaw)
		_sync_hud_squad_state()


var _trainer_punch_combo: int = 0
var _trainer_punch_reset_timer: float = 0.0
var _trainer_punch_cd: float = 0.0
var _species_tree_hid_studio: bool = false
var _last_recalled_squad_count: int = 1


func issue_trainer_order(command_kind: String) -> void:
	if squad_ai == null:
		return
	var norm_cmd := command_kind.strip_edges().to_lower()
	# 1. Human Trainer 3-Hit Martial-Arts Punch ("HUSS! HUSS! HUSS!!") on LMB / [J]
	if norm_cmd == "focus":
		_perform_trainer_human_punch()
		return

	# 2. Literal [Q] Recall <-> Send Out Toggle (puts Scanmon cleanly back inside Leica scanner to rest, or tosses them out!)
	if norm_cmd == "recall":
		var deployed_n: int = squad_ai.get_deployed_count()
		var p_pos: Vector3 = player.global_position if player != null else Vector3.ZERO
		var p_yaw: float = player._facing_yaw if player != null else 0.0
		if deployed_n > 0:
			_last_recalled_squad_count = clampi(deployed_n, 1, 3)
			squad_ai.issue_order("recall", null)
			squad_ai.set_deployed_count(0, p_pos, p_yaw)
			if audio_engine != null:
				audio_engine.play_squad_sfx("recall")
			if hud != null and current_ui_screen == SCREEN_PLAY:
				hud.show_toast("SQUAD RECALLED", 2.0)
		elif player != null:
			var send_n: int = clampi(_last_recalled_squad_count, 1, mini(3, maxi(1, golden_blueprints.size())))
			squad_ai.set_deployed_count(send_n, p_pos, p_yaw)
			if trainer_ctrl != null:
				var toss_pt := p_pos + Vector3(sin(p_yaw), 0.0, cos(p_yaw)) * 2.8
				trainer_ctrl.trigger_toss_deploy(toss_pt)
			if audio_engine != null:
				audio_engine.play_squad_sfx("deploy")
			if hud != null and current_ui_screen == SCREEN_PLAY:
				hud.show_toast("SQUAD SENT OUT", 1.8)
		_sync_hud_squad_state()
		return

	# 3. [E] TEAM UP Special Attack
	var tgt: Node3D = _resolve_focus_target_node()
	var cnt: int = squad_ai.issue_order(norm_cmd, tgt)
	if cnt <= 0 and player != null:
		squad_ai.set_deployed_count(mini(1, golden_blueprints.size()), player.global_position, player._facing_yaw)
		squad_ai.issue_order(norm_cmd, tgt)
		_sync_hud_squad_state()
	if norm_cmd == "burst" and player != null:
		if squad_ai != null and squad_ai.has_method("trigger_team_up_arcs"):
			squad_ai.trigger_team_up_arcs(player.global_position, Color("#FFD466"))
		if trainer_ctrl != null:
			trainer_ctrl.trigger_command_point(tgt.global_position if tgt != null else (player.global_position + Vector3(sin(player._facing_yaw), 0.0, cos(player._facing_yaw)) * 4.5))
		player.trigger_camera_zoom_punch(-7.5, 0.30, 0.42)
		_hitstop_timer = maxf(_hitstop_timer, 0.042)


func _perform_trainer_human_punch() -> void:
	## Real human Trainer 3-hit martial-arts punch ("HUSS! HUSS! HUSS!!") that hits enemies & props
	## directly AND naturally points your Scanmon squad to attack whatever you're fighting!
	if player == null:
		return
	var now_s: float = float(Time.get_ticks_msec()) * 0.001
	if now_s < _trainer_punch_cd:
		return
	if now_s > _trainer_punch_reset_timer:
		_trainer_punch_combo = 0
	_trainer_punch_combo = (_trainer_punch_combo % 3) + 1
	_trainer_punch_reset_timer = now_s + 1.05
	_trainer_punch_cd = now_s + (0.28 if _trainer_punch_combo == 3 else 0.19)

	var fwd := Vector3(sin(player._facing_yaw), 0.0, cos(player._facing_yaw)).normalized()
	var fist_pos: Vector3 = player.global_position + fwd * 1.45 + Vector3(0.0, 1.05, 0.0)
	if trainer_ctrl != null and trainer_ctrl.has_method("trigger_human_punch"):
		trainer_ctrl.trigger_human_punch(_trainer_punch_combo, fist_pos + fwd * 1.2)
	if audio_engine != null and audio_engine.has_method("play_trainer_huss"):
		audio_engine.play_trainer_huss(_trainer_punch_combo)
	if vfx_pool != null:
		if vfx_pool.has_method("spawn_trainer_huss_shockwave"):
			vfx_pool.spawn_trainer_huss_shockwave(fist_pos, fwd, _trainer_punch_combo)
		else:
			var fist_col := Color("#FFD466") if _trainer_punch_combo == 3 else Color("#F6EFE6")
			vfx_pool.spawn_hit_burst(fist_pos, fist_col)
	if platform_bridge != null:
		platform_bridge.trigger_haptic("heavy" if _trainer_punch_combo == 3 else "light")
	if _trainer_punch_combo == 3:
		player.add_camera_trauma(0.18)

	# Forward micro-step lunge for tactile martial-arts impact feel
	player.velocity.x += fwd.x * (5.2 if _trainer_punch_combo == 3 else 3.2)
	player.velocity.z += fwd.z * (5.2 if _trainer_punch_combo == 3 else 3.2)

	# Direct melee hit against nearby Rival, Trainer Duel target, or Kaiju Boss + auto-focus squad!
	var dmg_coh: int = 18000 if _trainer_punch_combo == 1 else (24000 if _trainer_punch_combo == 2 else 38000)
	var dmg_poi: int = 14000 if _trainer_punch_combo == 1 else (20000 if _trainer_punch_combo == 2 else 34000)
	var hit_any: bool = false
	var punched_target: Node3D = null
	for cand in _collect_live_combat_targets():
		if cand == null or not (cand is Node3D) or not is_instance_valid(cand):
			continue
		var cnode := cand as Node3D
		var dist_c: float = Vector2(cnode.global_position.x - fist_pos.x, cnode.global_position.z - fist_pos.z).length()
		var hit_reach: float = 5.4 if (cnode == coop_boss) else 3.2
		if dist_c <= hit_reach:
			combat_coord.route_spatial_damage_to_node(cnode, dmg_coh, dmg_poi, "Kinetic", fist_pos, fwd * (4.5 if _trainer_punch_combo == 3 else 2.2), "player_punch")
			hit_any = true
			punched_target = cnode
			break
	if not hit_any:
		# Also allow punching nearby interactive Curiosity Props for fun kinetic world reactions!
		var c_res := try_interact_nearest_curiosity_prop(fist_pos, "Kinetic", 3.2)
		if bool(c_res.get("triggered", false)):
			hit_any = true
	if combat_overlay != null:
		var shout := "HUSS!!" if _trainer_punch_combo == 3 else "HUSS!"
		combat_overlay.spawn_damage_popup(fist_pos + Vector3(0.0, 0.35, 0.0), int(dmg_coh / 1000) if hit_any else 0, "crit" if _trainer_punch_combo == 3 else "normal", shout)
	if squad_ai != null and squad_ai.get_deployed_count() > 0:
		var focus_t: Node3D = punched_target if punched_target != null else _resolve_focus_target_node()
		if focus_t != null:
			squad_ai.issue_order("focus", focus_t)


func _on_species_shell_ready(ev: Dictionary) -> void:
	room_coord.on_species_shell_ready(ev)
	# A new species starts on stand-in parts while the server builds its own body. That body is
	# now on the roster's copy of the creature: keep it, so a restart shows the finished creature.
	if scan_persistence_enabled and progression_store != null:
		var species_id: String = String(ev.get("species_id", ""))
		for bp in golden_blueprints:
			if not species_id.is_empty() and String((bp as Dictionary).get("species_id", "")) == species_id:
				progression_store.update_scanned_creature(bp as Dictionary)


func _sync_gateway_world_content(city_id: String = "", species_id: String = "") -> void:
	room_coord.sync_gateway_world_content(city_id, species_id)


func _on_shell_asset_downloaded(slug: String, sha256: String, local_path: String, species_id: String) -> void:
	room_coord.on_shell_asset_downloaded(slug, sha256, local_path, species_id)


func _try_hot_swap_species_everywhere(species_id: String, torso_spec: String, crest_spec: String, torso_sha: String, crest_sha: String) -> int:
	return room_coord.try_hot_swap_species_everywhere(species_id, torso_spec, crest_spec, torso_sha, crest_sha)


func _relocate_trainer_and_squad(pos: Vector3, yaw: float) -> void:
	if trainer_ctrl != null:
		trainer_ctrl.global_position = pos
		if trainer_ctrl.has_method("snap_facing_yaw"):
			trainer_ctrl.snap_facing_yaw(yaw)
	if squad_ai != null:
		var dep_cnt: int = maxi(1, squad_ai.get_deployed_count())
		squad_ai.set_deployed_count(dep_cnt, pos, yaw)
		_sync_hud_squad_state()


func _collect_live_combat_targets() -> Array:
	return combat_coord.collect_live_combat_targets()


func _resolve_focus_target_node() -> Node3D:
	return combat_coord.resolve_focus_target_node()


func _resolve_focus_target_pos() -> Vector3:
	return combat_coord.resolve_focus_target_pos()


func _sync_hud_squad_state() -> void:
	if hud == null:
		return
	var entries: Array = squad_ai.get_active_squad_entries() if squad_ai != null else []
	hud.set_squad_live_state(_local_player_name, control_mode, entries)


func _sync_hud_quest_tracker() -> void:
	if hud == null or quest_store == null:
		return
	var summary := quest_store.get_active_quest_summary()
	if summary.is_empty():
		hud.set_active_quest_tracker("", "")
	else:
		hud.set_active_quest_tracker(String(summary.get("title", "")), String(summary.get("short_objective", summary.get("hint", ""))))


func _on_squad_ability_fired(slot_idx: int, species_name: String, origin: Vector3, forward: Vector3, channel: String, damage_milli: int, poise_milli: int, range_m: float, radius_m: float, ability_name: String, target_node: Node3D) -> void:
	combat_coord.on_squad_ability_fired(slot_idx, species_name, origin, forward, channel, damage_milli, poise_milli, range_m, radius_m, ability_name, target_node)


func _wire_city_trainers_raid_signals(trainers_mgr: NPCTrainersCls) -> void:
	combat_coord.wire_city_trainers_raid_signals(trainers_mgr)


func _on_dialogue_duel_requested(trainer_id: String, squad_size: int) -> void:
	combat_coord.on_dialogue_duel_requested(trainer_id, squad_size)


func _on_dialogue_quest_action(trainer_id: String, quest_id: String, action: String) -> void:
	combat_coord.on_dialogue_quest_action(trainer_id, quest_id, action)


func _on_dialogue_recruit_ally(trainer_id: String) -> void:
	combat_coord.on_dialogue_recruit_ally(trainer_id)


func _on_field_quest_completed(quest: Dictionary) -> void:
	combat_coord.on_field_quest_completed(quest)


func _enter_raid_group_photo_mode() -> void:
	world_coord.enter_raid_group_photo_mode()


func _broadcast_local_trainer_appearance() -> void:
	room_coord.broadcast_local_trainer_appearance()


func _on_room_peer_trainer_updated(peer_id: String, trainer_appearance: Dictionary, peer_mode: String) -> void:
	room_coord.on_room_peer_trainer_updated(peer_id, trainer_appearance, peer_mode)


func _get_nearest_remote_peer(from_pos: Vector3, max_dist_m: float = 9.0) -> RemotePeerCls:
	return room_coord.get_nearest_remote_peer(from_pos, max_dist_m)


func _collect_spatial_combatants() -> Array[Dictionary]:
	return combat_coord.collect_spatial_combatants()


func _on_player_dash_slam_landed(world_pos: Vector3, radius_m: float, dash_kind_or_poise: Variant = "spring_vault") -> void:
	combat_coord.on_player_dash_slam_landed(world_pos, radius_m, dash_kind_or_poise)


func _route_spatial_damage_to_node(target_node: Node3D, coh_dmg_milli: int, poi_dmg_milli: int, channel: String, world_pos: Vector3, kb_vec: Vector3, source_kind: String) -> void:
	combat_coord.route_spatial_damage_to_node(target_node, coh_dmg_milli, poi_dmg_milli, channel, world_pos, kb_vec, source_kind)


func _on_spatial_projectile_hit(owner_id: String, target_node: Node3D, damage_milli: int, poise_milli: int, channel: String, hit_pos: Vector3, was_reflected: bool) -> void:
	combat_coord.on_spatial_projectile_hit(owner_id, target_node, damage_milli, poise_milli, channel, hit_pos, was_reflected)


func _on_spatial_zone_tick(owner_id: String, target_node: Node3D, channel: String, zone_kind: String, damage_milli: int, poise_milli: int, slow_mult: float, zone_pos: Vector3) -> void:
	combat_coord.on_spatial_zone_tick(owner_id, target_node, channel, zone_kind, damage_milli, poise_milli, slow_mult, zone_pos)


func _on_spatial_tether_pull(owner_id: String, target_node: Node3D, impulse: Vector3, channel: String) -> void:
	combat_coord.on_spatial_tether_pull(owner_id, target_node, impulse, channel)


func _on_spatial_barrier_event(barrier_owner_id: String, projectile_owner_id: String, channel: String, world_pos: Vector3, reflected: bool) -> void:
	combat_coord.on_spatial_barrier_event(barrier_owner_id, projectile_owner_id, channel, world_pos, reflected)


func _on_pvp_match_activated(match_data: Dictionary, local_fighting: bool) -> void:
	room_coord.on_pvp_match_activated(match_data, local_fighting)


func _on_pvp_match_updated(match_data: Dictionary, last_event: Dictionary) -> void:
	room_coord.on_pvp_match_updated(match_data, last_event)


func _on_pvp_match_finished(summary: Dictionary) -> void:
	room_coord.on_pvp_match_finished(summary)


# =============================================================================
# Character & Species Tree / Atlas + Live 3-Stage Evolution Sync
# =============================================================================

func open_species_tree() -> void:
	if species_tree_overlay == null:
		return
	if inspection_screen != null and inspection_screen.visible:
		inspection_screen.visible = false
		_species_tree_hid_studio = true
	else:
		_species_tree_hid_studio = false
	var pre_sid: String = String(player.active_blueprint.get("species_id", "")) if player != null else ""
	species_tree_overlay.open_atlas(golden_blueprints, progression_store, pre_sid)
	_sync_player_controls_for_modals()
	if audio_engine != null:
		audio_engine.play_ui_sfx("ui_tab")


func _on_species_tree_closed() -> void:
	if _species_tree_hid_studio and inspection_screen != null and current_ui_screen == SCREEN_INSPECT:
		inspection_screen.visible = true
	_species_tree_hid_studio = false
	_sync_player_controls_for_modals()


func _sync_evolved_blueprint_everywhere(updated_bp: Dictionary, new_stage: int, stage_title: String, from_studio: bool = false) -> void:
	var sid: String = String(updated_bp.get("species_id", "")).strip_edges().to_lower()
	var matched_idx: int = -1
	for i in range(golden_blueprints.size()):
		var cur_sid: String = String((golden_blueprints[i] as Dictionary).get("species_id", "")).strip_edges().to_lower()
		if cur_sid == sid and not sid.is_empty():
			golden_blueprints[i] = updated_bp.duplicate(true)
			matched_idx = i
			break
	if matched_idx < 0:
		golden_blueprints.append(updated_bp.duplicate(true))
		matched_idx = golden_blueprints.size() - 1
	PortraitRendererCls.invalidate_species_portrait(sid)
	if player != null:
		player.golden_blueprints = golden_blueprints
		if player.active_index == matched_idx:
			player.switch_to_specimen(matched_idx)
	if squad_ai != null and matched_idx < 3:
		var dep_cnt: int = maxi(1, squad_ai.get_deployed_count())
		var rim_tint := Color(String(theme_data.get("lighting", {}).get("rim_tint_hex", "#CFE6FF")))
		squad_ai.configure_roster(golden_blueprints, dep_cnt, player.global_position if player != null else Vector3.ZERO, player._facing_yaw if player != null else 0.0, rim_tint)
	# Never destroy/rebuild Studio's live metamorphosis rig or snap away from a non-lead specimen!
	if inspection_screen != null:
		if from_studio:
			inspection_screen._blueprints = golden_blueprints.duplicate(true)
		else:
			var keep_idx: int = inspection_screen._active_index if current_ui_screen == SCREEN_INSPECT else (player.active_index if player != null else matched_idx)
			inspection_screen.set_blueprints(golden_blueprints, clampi(keep_idx, 0, maxi(0, golden_blueprints.size() - 1)))
	if hud != null:
		hud.set_specimen_roster(golden_blueprints, player.active_index if player != null else matched_idx)
		if player != null and player.active_index == matched_idx:
			hud.update_player_blueprint(updated_bp, matched_idx)
		_sync_hud_squad_state()
		hud.show_toast("STAGE %d %s · %s EVOLVED" % [new_stage, stage_title.to_upper(), String(updated_bp.get("display_name", "SCANMON")).to_upper()], 3.2)
	if audio_engine != null:
		audio_engine.play_evolution_attune()
	if platform_bridge != null:
		platform_bridge.trigger_haptic("heavy")
	if room_client != null and room_client.is_connected_to_room():
		room_client.send_blueprint_update(updated_bp)


func _on_specimen_stage_evolved(_spec_idx: int, updated_bp: Dictionary, new_stage: int, stage_title: String) -> void:
	_sync_evolved_blueprint_everywhere(updated_bp, new_stage, stage_title, true)


func _on_species_tree_evolved(_species_id: String, new_stage: int, updated_bp: Dictionary) -> void:
	var st_meta: Dictionary = ProgressionStoreCls.get_evolution_stage_meta(new_stage)
	_sync_evolved_blueprint_everywhere(updated_bp, new_stage, String(st_meta.get("title", "Tempered")), false)


func _on_species_tree_equip_to_slot(bp: Dictionary, slot_idx: int) -> void:
	var target_slot: int = clampi(slot_idx, 0, 2)
	var sid: String = String(bp.get("species_id", "")).strip_edges().to_lower()
	var existing_idx: int = -1
	for i in range(golden_blueprints.size()):
		if String((golden_blueprints[i] as Dictionary).get("species_id", "")).strip_edges().to_lower() == sid:
			existing_idx = i
			break
	if existing_idx < 0:
		golden_blueprints.append(bp.duplicate(true))
		existing_idx = golden_blueprints.size() - 1
	if existing_idx != target_slot and target_slot < golden_blueprints.size():
		var tmp: Variant = golden_blueprints[target_slot]
		golden_blueprints[target_slot] = golden_blueprints[existing_idx]
		golden_blueprints[existing_idx] = tmp
	if player != null:
		player.golden_blueprints = golden_blueprints
		if target_slot == 0 or player.active_index == target_slot:
			player.switch_to_specimen(target_slot)
	if squad_ai != null:
		var dep_cnt: int = maxi(target_slot + 1, squad_ai.get_deployed_count())
		var rim_tint := Color(String(theme_data.get("lighting", {}).get("rim_tint_hex", "#CFE6FF")))
		squad_ai.configure_roster(golden_blueprints, mini(dep_cnt, golden_blueprints.size()), player.global_position if player != null else Vector3.ZERO, player._facing_yaw if player != null else 0.0, rim_tint)
	if inspection_screen != null:
		inspection_screen.set_blueprints(golden_blueprints, target_slot)
	if hud != null:
		hud.set_specimen_roster(golden_blueprints, player.active_index if player != null else target_slot)
		_sync_hud_squad_state()
		hud.show_toast("EQUIPPED %s TO SQUAD SLOT %d" % [String(bp.get("display_name", "SCANMON")).to_upper(), target_slot + 1], 2.4)
	if audio_engine != null:
		audio_engine.play_squad_sfx("deploy")


func _on_species_tree_inspect(bp: Dictionary) -> void:
	if species_tree_overlay != null and species_tree_overlay.is_open():
		species_tree_overlay.close_atlas()
	add_scanned_specimen(bp, true)


# =============================================================================
# v6 Unified `[TAB]` Director, Spatial Waypoints & Tier-1 Event Banners
# =============================================================================

func open_director(initial_tab: String = "activities") -> void:
	if director_overlay == null:
		return
	_reset_time_scale()
	var ft_panel := director_overlay.get_fireteam_panel()
	if ft_panel != null:
		var default_host: String = String(platform_bridge.gateway_url).replace("/v1/scans", "").replace("http://", "ws://").replace("https://", "wss://") if platform_bridge != null else ""
		var cur_code: String = String(room_client.get_room_code()) if (room_client != null and not String(room_client.get_room_code()).is_empty()) else "NYC1"
		ft_panel.open_overlay(default_host, cur_code, _local_player_name)
		room_coord.refresh_room_lobby_peers()
	if optical_companion_3d != null:
		optical_companion_3d.set_summoned(true)
		optical_companion_3d.set_mood("listening")
	if hud != null:
		hud.set_companion_mood("listening")
		hud.clear_companion_whisper()
	# The whole Play HUD steps aside while the navigation overlay is open.
	set_play_hud_visible(false, PLAY_HUD_HIDE_NAV)
	director_overlay.open_director(_build_director_context(), initial_tab)
	_sync_player_controls_for_modals()
	if audio_engine != null:
		audio_engine.play_ui_sfx("ui_tab")


func close_director() -> void:
	if director_overlay != null and director_overlay.is_open():
		director_overlay.close_director()
	if optical_companion_3d != null:
		optical_companion_3d.set_summoned(false)
		optical_companion_3d.set_mood("calm")
	if hud != null:
		hud.set_companion_mood("calm")
	set_play_hud_visible(true, PLAY_HUD_HIDE_NAV)
	_sync_player_controls_for_modals()


# =============================================================================
# Play HUD as one system: visibility (C4), zone rects (C2), layout and boss header feed
# =============================================================================

func set_play_hud_visible(shown: bool, reason: StringName = &"overlay") -> void:
	## The one call that hides or shows the entire Play HUD: HUD layer (squad, top-center slot with
	## the boss header, ticker, dock, companion and prompt), combat feedback layer and touch controls.
	## Each caller hides under its own reason; the HUD returns once every reason is released.
	if shown:
		_play_hud_hide_reasons.erase(reason)
	else:
		_play_hud_hide_reasons[reason] = true
	_apply_play_hud_visibility()


func is_play_hud_visible() -> bool:
	if current_ui_screen != SCREEN_PLAY or photo_mode_active or not _play_hud_hide_reasons.is_empty():
		return false
	return not (npc_dialogue_overlay != null and npc_dialogue_overlay.is_open())


func _apply_play_hud_visibility() -> void:
	var shown: bool = is_play_hud_visible()
	if hud != null:
		hud.visible = shown
	if combat_overlay_layer != null:
		combat_overlay_layer.visible = shown
	if combat_overlay != null and is_instance_valid(combat_overlay):
		combat_overlay.set_process(shown)
	if mobile_touch_layer != null:
		# The touch layer carries the photo shutter, so photo mode alone does not hide it.
		mobile_touch_layer.visible = shown or (photo_mode_active and current_ui_screen == SCREEN_PLAY and _play_hud_hide_reasons.is_empty())
	_sync_photo_world_markers()
	sync_play_hud_layout()


func _sync_photo_world_markers() -> void:
	## Photo mode keeps HUD-like 3D markers (squad ground rings, interact halos, street speech
	## lines, sun-lantern pickups) out of the frame. Their render layers are parked at 0 and put
	## back on exit, so each owner's own show and hide logic is left alone. Runs on the toggle;
	## while photo mode is open, a marker that spawns is parked as it enters the tree.
	if photo_mode_active == _photo_markers_parked:
		return
	_photo_markers_parked = photo_mode_active
	var tree := get_tree()
	if photo_mode_active:
		_park_photo_marker_layers(self, false)
		if tree != null and not tree.node_added.is_connected(_on_photo_node_added):
			tree.node_added.connect(_on_photo_node_added)
		return
	if tree != null and tree.node_added.is_connected(_on_photo_node_added):
		tree.node_added.disconnect(_on_photo_node_added)
	for pair in _photo_parked_layers:
		var vi: Object = (pair[0] as WeakRef).get_ref()
		if vi != null:
			(vi as VisualInstance3D).layers = int(pair[1])
	_photo_parked_layers.clear()


func _on_photo_node_added(node: Node) -> void:
	## Connected only while photo mode is open. Each visual under a marker node parks itself.
	if not (node is VisualInstance3D) or (node as VisualInstance3D).layers == 0:
		return
	var n: Node = node
	while n != null and n != self:
		if PHOTO_HIDDEN_MARKER_NODES.has(n.name):
			_photo_parked_layers.append([weakref(node), (node as VisualInstance3D).layers])
			(node as VisualInstance3D).layers = 0
			return
		n = n.get_parent()


func _park_photo_marker_layers(node: Node, inside: bool) -> void:
	if node is CanvasLayer or node is CanvasItem:
		return
	var hit: bool = inside or PHOTO_HIDDEN_MARKER_NODES.has(node.name)
	if hit and node is VisualInstance3D:
		_photo_parked_layers.append([weakref(node), (node as VisualInstance3D).layers])
		(node as VisualInstance3D).layers = 0
	for child in node.get_children():
		_park_photo_marker_layers(child, hit)


func get_photo_parked_marker_count() -> int:
	return _photo_parked_layers.size()


func sync_play_hud_layout() -> void:
	## Hands the overlay the HUD's zone rects as keep-outs and tells the HUD whether a world
	## [F] cue is live, so the same prompt never shows twice.
	if hud == null or combat_overlay == null:
		return
	combat_overlay.set_hud_keepout_rects(hud.get_keepout_rects())
	hud.set_interact_focus_active(combat_overlay.get_interact_cue_count() > 0)


func get_play_hud_zone_rects(vp_size: Vector2 = Vector2.ZERO) -> Dictionary:
	## Visible Play HUD widget rects in viewport pixels, keyed by zone. Aggregates the HUD (squad,
	## top-center occupant, ticker, dock, companion and prompt) and the combat feedback overlay.
	## All lists are empty while the Play HUD is hidden. `vp_size` sizes the overlay's world
	## markers; the HUD reports the layout it currently holds (see hud.apply_layout_for_viewport).
	var out: Dictionary = {"top_left": [], "top_center": [], "bottom_left": [], "bottom_center": [], "bottom_right": [], "world": []}
	if hud == null or not is_play_hud_visible():
		return out
	var hud_zones: Dictionary = hud.get_zone_rects()
	for k in hud_zones.keys():
		if out.has(k):
			(out[k] as Array).append_array(hud_zones[k] as Array)
		elif not (hud_zones[k] as Array).is_empty():
			out[k] = (hud_zones[k] as Array).duplicate()
	if combat_overlay != null:
		sync_play_hud_layout()
		var ov_zones: Dictionary = combat_overlay.get_zone_rects(vp_size)
		for k in ov_zones.keys():
			if out.has(k):
				(out[k] as Array).append_array(ov_zones[k] as Array)
	# The touch layer reports its own parts (owner: screens lane). Keys outside the Play HUD
	# zones, such as its top-right city plate, pass through as they are.
	if mobile_touch_controls != null and mobile_touch_controls.is_visible_in_tree() and mobile_touch_controls.has_method("get_zone_rects"):
		var touch_zones: Variant = mobile_touch_controls.call("get_zone_rects")
		if typeof(touch_zones) == TYPE_DICTIONARY:
			for k in (touch_zones as Dictionary).keys():
				var touch_list: Array = (touch_zones as Dictionary)[k] as Array
				if out.has(k):
					(out[k] as Array).append_array(touch_list)
				elif not touch_list.is_empty():
					out[k] = touch_list.duplicate()
	return out


func _sync_touch_hud_layout() -> void:
	## Touch play: the stick owns bottom-left, so the HUD ticker steps beside it. Runs when the
	## touch layer shows, hides or resizes, never per frame.
	if hud == null or mobile_touch_controls == null:
		return
	var stick := Rect2()
	if mobile_touch_controls.visible and mobile_touch_controls.has_method("get_zone_rects"):
		var bl: Array = (mobile_touch_controls.call("get_zone_rects") as Dictionary).get("bottom_left", []) as Array
		if not bl.is_empty():
			stick = bl[0] as Rect2
	hud.set_touch_stick_rect(stick)


var _victory_reward_called: bool = false


func _on_boss_hud_changed() -> void:
	if hud == null or coop_boss == null:
		return
	hud.set_boss_header_state(coop_boss.get_boss_header_state())
	var victory: Dictionary = coop_boss.get_victory_hud_state()
	if not victory.is_empty():
		hud.show_priority_banner(
			"kaiju_victory", "raid", String(victory["title"]), String(victory["subtitle"]),
			"G", "GROUP PHOTO", "", "", float(victory["duration_s"]), {}
		)
		# The raid reward and the top contributor show once, in the callout slot.
		var reward_line: String = String(victory.get("reward", ""))
		if not _victory_reward_called and combat_overlay != null and not reward_line.is_empty():
			_victory_reward_called = true
			combat_overlay.push_callout(reward_line, String(victory.get("mvp", "")))
	else:
		_victory_reward_called = false
		hud.clear_priority_banner("kaiju_victory")


func set_companion_form(form_id: String) -> void:
	companion_form_id = form_id
	if optical_companion_3d != null:
		optical_companion_3d.set_form(form_id)
	if hud != null and hud.has_method("set_companion_form"):
		hud.set_companion_form(form_id)
	if director_overlay != null and director_overlay.has_method("set_companion_form"):
		director_overlay.set_companion_form(form_id)
	if map_intro_screen != null and map_intro_screen.has_method("set_companion_form"):
		map_intro_screen.set_companion_form(form_id)
	if scan_screen != null and scan_screen.has_method("set_companion_form"):
		scan_screen.set_companion_form(form_id)


func _on_companion_whisper_action(action_id: String) -> void:
	match action_id:
		"open_director", "open_hub":
			open_director("activities")
		"open_map":
			set_ui_screen(SCREEN_MAP)
		"open_scan":
			set_ui_screen(SCREEN_SCAN)
		"open_studio":
			set_ui_screen(SCREEN_INSPECT)
		"open_social":
			open_director("social")
		"open_atlas":
			open_species_tree()
		"interact":
			_trigger_nearby_npc_interaction()
		_:
			open_director("activities")


func _sync_lumi_play_reactivity(focus_target_info: Dictionary, dlg_open: bool) -> void:
	var raid_on: bool = (coop_boss != null and coop_boss.is_boss_active()) or (community_event != null and community_event.is_event_active())
	var duel_on: bool = (trainer_duel != null and trainer_duel.is_duel_active()) or (pvp_match != null and pvp_match.is_match_active())
	var desired_mood: String = "calm"
	if dlg_open:
		desired_mood = "listening"
	elif raid_on:
		desired_mood = "alert"
	elif duel_on or _combat_activity_timer > 0.35:
		desired_mood = "combat"
	elif not focus_target_info.is_empty():
		desired_mood = "curious"
	if desired_mood != _last_lumi_auto_mood:
		_last_lumi_auto_mood = desired_mood
		if hud != null and hud.has_method("set_companion_mood"):
			hud.set_companion_mood(desired_mood)
		if optical_companion_3d != null:
			optical_companion_3d.set_mood(desired_mood)
	# Aim Lumi's 2D+3D eyes toward the active focus subject when close!
	if not focus_target_info.is_empty() and player != null:
		var wpos: Vector3 = (focus_target_info.get("world_pos", Vector3.ZERO) as Vector3) + Vector3(0.0, float(focus_target_info.get("height_m", 1.5)) * 0.72, 0.0)
		if optical_companion_3d != null:
			optical_companion_3d.set_look_target(wpos, true)
		var cam := player.get_camera()
		if cam != null and not cam.is_position_behind(wpos) and hud != null and hud.has_method("set_companion_world_gaze"):
			hud.set_companion_world_gaze(cam.unproject_position(wpos))
	else:
		if optical_companion_3d != null and not dlg_open:
			optical_companion_3d.clear_look_target()


func get_v7_companion_state() -> Dictionary:
	return {
		"form_id": companion_form_id,
		"auto_mood": _last_lumi_auto_mood,
		"has_3d_companion": optical_companion_3d != null and is_instance_valid(optical_companion_3d),
		"companion_3d_form": optical_companion_3d.get_form() if optical_companion_3d != null else "",
		"companion_3d_visible": optical_companion_3d.visible if optical_companion_3d != null else false,
		"focus_active": player.is_interaction_focus_active() if (player != null and player.has_method("is_interaction_focus_active")) else false,
		"focus_blend": player.get_interaction_focus_blend() if (player != null and player.has_method("get_interaction_focus_blend")) else 0.0,
	}


func set_tracked_waypoint(wp: Dictionary) -> void:
	_tracked_waypoint = wp.duplicate(true)
	_tracked_waypoint["active"] = true
	_sync_live_tracked_waypoint()
	if hud != null and current_ui_screen == SCREEN_PLAY:
		hud.show_toast("TRACKING · %s" % String(_tracked_waypoint.get("title", "OBJECTIVE")).to_upper(), 2.4)


func clear_tracked_waypoint() -> void:
	_tracked_waypoint.clear()
	if hud != null:
		hud.set_tracked_objective("", "quest", 0.0, 0.0, false)
	if combat_overlay != null:
		combat_overlay.clear_tracked_waypoint()


func _sync_live_tracked_waypoint() -> void:
	if not bool(_tracked_waypoint.get("active", false)):
		return
	if player == null:
		return
	var wpos: Vector3 = _tracked_waypoint.get("world_pos", Vector3.ZERO) as Vector3
	# Dynamically track active Kaiju boss if tracking a raid waypoint
	if String(_tracked_waypoint.get("mode_kind", "")) == "raid" and coop_boss != null and coop_boss.is_boss_active():
		wpos = coop_boss.global_position
		_tracked_waypoint["world_pos"] = wpos
	var dx: float = wpos.x - player.global_position.x
	var dz: float = wpos.z - player.global_position.z
	var dist_m: float = Vector2(dx, dz).length()
	var bearing_deg: float = fposmod(rad_to_deg(atan2(dx, -dz)), 360.0)
	if hud != null:
		hud.set_tracked_objective(
			String(_tracked_waypoint.get("title", "OBJECTIVE")),
			String(_tracked_waypoint.get("mode_kind", "quest")),
			bearing_deg,
			dist_m,
			true
		)
	if combat_overlay != null:
		combat_overlay.set_tracked_waypoint(_tracked_waypoint, player.global_position)


func _on_hud_priority_banner_action(banner_id: String, action_slot: String, payload: Dictionary) -> void:
	if banner_id == "pvp_invite" and pvp_match != null:
		if action_slot == "primary":
			pvp_match.accept_incoming_challenge()
		else:
			pvp_match.decline_incoming_challenge()
		if hud != null:
			hud.clear_priority_banner("pvp_invite")
		return
	if banner_id == "kaiju_raid" and action_slot == "secondary":
		# The rally alert's second action starts the raid now.
		if community_event != null:
			community_event.engage_now()
		return
	if banner_id == "kaiju_victory":
		if hud != null:
			hud.clear_priority_banner("kaiju_victory")
		if action_slot == "primary" and coop_boss != null:
			coop_boss.request_raid_group_photo()
		return
	if action_slot == "primary" and payload.has("world_pos"):
		set_tracked_waypoint(payload)
		if hud != null:
			hud.clear_priority_banner(banner_id)


func _build_director_context() -> Dictionary:
	var courts: Array = []
	var active_trainers := _get_active_city_trainers()
	if active_trainers != null and active_trainers.has_method("get_trainer_map_beacons"):
		for b in active_trainers.get_trainer_map_beacons():
			var tid := String(b.get("id", "trainer_maya"))
			var lbl := String(b.get("label", "City Trainer"))
			courts.append({
				"trainer_id": tid,
				"name": lbl,
				"mode_label": "PvE 2v2 BATTLE COURT",
				"squad_size": 2,
				"desc": "Challenge %s inside the sunlit city Battle Court arena." % lbl.split("·")[0].strip_edges().capitalize(),
				"reward": "+120 XP · Species Evolution Progress",
				"world_pos": b.get("pos", Vector3(6.0, 0.0, 6.0)),
			})

	var raid_pos := coop_boss.global_position if (coop_boss != null and coop_boss.is_boss_active()) else Vector3(0.0, 0.0, -4.0)
	var raid_name := "BOILER HYDRANT KAIJU"
	match active_city_id:
		"tokyo_shibuya":
			raid_name = "JIHANKI REX KAIJU"
		"london_soho":
			raid_name = "CHRONO BOX KAIJU"
		"seoul_hongdae":
			raid_name = "AMPSTACK KAIJU"

	var quests_out: Array = []
	if quest_store != null:
		var city_q: Array[Dictionary] = quest_store.get_quests_for_city(active_city_id)
		if city_q.is_empty():
			city_q = quest_store.get_all_quests()
		for q in city_q:
			var qd: Dictionary = q.duplicate(true)
			qd["state"] = quest_store.get_quest_state(String(qd.get("quest_id", "")))
			qd["world_pos"] = Vector3(-6.0, 0.0, 6.0)
			quests_out.append(qd)

	var peers_out: Array = []
	for pid in remote_peers.keys():
		var av := remote_peers[pid] as RemotePeerCls
		if av != null and is_instance_valid(av):
			peers_out.append({
				"player_id": pid,
				"player_name": av.player_name,
				"species_name": av.species_name,
				"world_pos": av.global_position,
				"ping_ms": room_client.get_latency_ms() if room_client != null else 12,
			})

	return {
		"active_city_id": active_city_id,
		"time_of_day": current_time_of_day,
		"companion_form_id": companion_form_id,
		"companion_mood": _last_lumi_auto_mood,
		"blueprints": golden_blueprints,
		"active_roster_idx": player.active_index if player != null else 0,
		"resonance_xp": progression_store.resonance_xp if progression_store != null else 0,
		"online_peer_count": remote_peers.size() + (1 if (room_client != null and room_client.is_connected_to_room()) else 0),
		"remote_peers": peers_out,
		"battle_courts": courts,
		"battle_court_pos": battle_court.global_position if (battle_court != null and is_instance_valid(battle_court)) else Vector3(0.0, 0.0, 12.0),
		"portal_pos": city_portal_ring.global_position if (city_portal_ring != null and is_instance_valid(city_portal_ring)) else Vector3(0.0, 0.0, -9.0),
		"raid_activity": {
			"title": raid_name,
			"subtitle": "Towering 12 m city anomaly. Coordinate 1 to 4 Scouts and shatter weakpoints.",
			"world_pos": raid_pos,
			"is_active": coop_boss != null and coop_boss.is_boss_active(),
		},
		"quests": quests_out,
		"tracked_waypoint": _tracked_waypoint,
	}


func _configure_curiosity_props_for_city(city_id: String) -> void:
	if city_curiosity_props != null and is_instance_valid(city_curiosity_props):
		city_curiosity_props.configure_for_city(city_id)
		city_curiosity_props.set_time_of_day_warmth(current_time_of_day)
	if plaza_lanterns != null and is_instance_valid(plaza_lanterns):
		plaza_lanterns.configure_for_city(city_id)
		plaza_lanterns.set_time_of_day_warmth(current_time_of_day)
	if living_detailer != null and is_instance_valid(living_detailer):
		var obs: Array = []
		var b_fps: Array = []
		var elev_y: float = 0.0
		if city_id == CitySwitcherCls.CITY_NYC and chunk_loader != null:
			obs = chunk_loader.get_obstacle_circles()
			b_fps = chunk_loader.get_building_footprints_world()
			elev_y = 0.045
		elif city_switcher != null and city_switcher.get_regional_builder(city_id) != null:
			var rb_d := city_switcher.get_regional_builder(city_id)
			obs = rb_d.get_obstacle_circles()
			b_fps = rb_d.get_building_footprints_world()
			elev_y = 0.08
		elif city_id == "london_soho" and london_builder != null:
			obs = london_builder.get_obstacle_circles()
			b_fps = london_builder.get_building_footprints_world()
			elev_y = 0.095
		elif city_id == "seoul_hongdae" and seoul_builder != null:
			obs = seoul_builder.get_obstacle_circles()
			b_fps = seoul_builder.get_building_footprints_world()
			elev_y = 0.093
		elif city_id == CitySwitcherCls.CITY_TOKYO and city_switcher != null:
			obs = city_switcher.get_obstacle_circles()
			b_fps = city_switcher.get_building_footprints_world()
			elev_y = 0.015
		living_detailer.configure_for_city(city_id, obs, elev_y, b_fps)
		living_detailer.set_time_of_day_mood(current_time_of_day)


func _on_plaza_lantern_collected(
	_city_id: String,
	_lantern_idx: int,
	chain_count: int,
	xp_awarded: int,
	pitch_scale: float,
	world_pos: Vector3,
	circuit_completed: bool
) -> void:
	if audio_engine != null:
		audio_engine.play_reaction_sfx("glass_harmonic", -4.0, pitch_scale)
		if circuit_completed:
			audio_engine.play_quest_complete()
	if vfx_pool != null:
		vfx_pool.spawn_burst(world_pos, Color("#FFD868"), 8 if circuit_completed else 5, 3.6)
		if circuit_completed:
			vfx_pool.spawn_shockwave_ring(world_pos - Vector3(0.0, 0.85, 0.0), Color("#FFE288"), 4.2, 0.55)
	if progression_store != null and xp_awarded > 0:
		progression_store.add_resonance_xp(xp_awarded, "Sun-Lantern Chain x%d" % chain_count)
		if player != null and not player.active_blueprint.is_empty():
			var sp_id: String = String(player.active_blueprint.get("species_id", player.active_blueprint.get("taxonomy", {}).get("species_id", "")))
			if not sp_id.is_empty():
				progression_store.add_species_xp(sp_id, xp_awarded)
		_sync_hud_squad_state()
	if combat_overlay != null:
		# Rewards show in the one callout slot; the ticker keeps the location line.
		combat_overlay.push_callout("PLAZA CIRCUIT COMPLETE" if circuit_completed else "SUN-LANTERN CHAIN %d" % chain_count, "+%d XP" % xp_awarded)


func try_interact_nearest_curiosity_prop(world_pos: Vector3, hit_channel: String = "", max_dist_m: float = 4.4) -> Dictionary:
	if city_curiosity_props == null or not is_instance_valid(city_curiosity_props):
		return {"triggered": false}
	var near: Dictionary = city_curiosity_props.get_nearest_prop(world_pos, max_dist_m)
	if near.is_empty():
		return {"triggered": false}
	var res: Dictionary = city_curiosity_props.trigger_interaction(String(near["id"]), hit_channel)
	if not bool(res.get("triggered", false)):
		return res
	var wpos: Vector3 = res.get("world_pos", world_pos) as Vector3
	var rkind: String = String(res.get("reaction_kind", "harmonic_chord"))
	var accent_c := Color(String(res.get("accent_hex", "#F5B841")))
	var ch: String = String(res.get("channel", "Acoustic"))
	if vfx_pool != null:
		vfx_pool.spawn_shockwave_ring(wpos - Vector3(0.0, 0.65, 0.0), accent_c, 3.6, 0.55)
		vfx_pool.spawn_hit_burst(wpos, accent_c)
		if rkind == "steam_plume":
			vfx_pool.spawn_steam_plume(wpos, 5)
		elif rkind == "electric_chime":
			vfx_pool.spawn_electric_arc(wpos, wpos + Vector3(0.0, 2.2, 0.0), 0.45)
		elif rkind == "harmonic_chord":
			vfx_pool.spawn_acoustic_rings(wpos, 4.6)
		elif rkind == "prism_sunbeam":
			vfx_pool.spawn_optical_beam(wpos, wpos + Vector3(0.0, 4.2, 0.0), 0.55)
		else:
			vfx_pool.spawn_burst(wpos, accent_c, 8, 4.6)
	if audio_engine != null:
		var sfx_key := "bronze_bell"
		if rkind == "steam_plume":
			sfx_key = "steam_quench"
		elif rkind == "electric_chime":
			sfx_key = "electric_arc"
		elif rkind == "prism_sunbeam":
			sfx_key = "optical_beam"
		elif rkind == "kinetic_sparks":
			sfx_key = "ceramic_chime"
		audio_engine.play_reaction_sfx(sfx_key, -2.5)
	var xp_gain: int = int(res.get("xp_gained", 25))
	if progression_store != null:
		progression_store.add_resonance_xp(xp_gain, "curiosity:%s" % String(res.get("prop_id", "")), true)
		if player != null and not player.active_blueprint.is_empty():
			var active_sid := String(player.active_blueprint.get("species_id", ""))
			if not active_sid.is_empty():
				progression_store.add_species_xp(active_sid, xp_gain, true)
	if hud != null and current_ui_screen == SCREEN_PLAY:
		if combat_overlay != null:
			combat_overlay.push_callout("%s RESONANCE" % ch.to_upper() if bool(res.get("channel_matched", false)) else String(res.get("prop_name", "CURIOSITY")), "+%d XP" % xp_gain)
		# The lore line is a sentence, so Lumi says it; the callout slot shows the reward.
		var lore: String = String(res.get("lore_line", "")).strip_edges()
		if not lore.is_empty():
			hud.show_companion_whisper(lore, "", "curious", 5.0, "")
	return res
