class_name CoopBossController
extends Node3D
## Towering 12-13 m Sculpted Kaiju Community Boss Raid Controller (, Godot 4.7.2).
##
## Mounts real Blender-sculpted 12.0-13.0 m Object-DNA Kaiju GLBs at native 1.0x scale
## (`Vector3.ONE`, 10 bones, 5 NLA animations, 2 named emissive destructible Weakpoint meshes)
## with a pure procedural ArrayMesh grounded Contact Shadow Disc, towering Resonance Halo
## crowning the Kaiju at y = 12.6-13.6 m, 9.5 m Ground Telegraph Ring, and 3D Weakpoint
## Target Reticle - ZERO raw Godot primitive meshes anywhere in the tree!
##
## Operates seamlessly in BOTH:
##   1. Offline Solo / Community Event mode (full weakpoint targeting & shatter -> 2x Break
##      Stagger, Co-Op Chain +25% synergy, 3.5 s dodgeable Shockwave Slam cycle for Perfect
##      Dodge Witch-Time, Community Milestone counters, Design System v2 Raid HUD, and Post-Raid
##      Celebration Overlay with `SNAP RAID GROUP PHOTO`).
##   2. Online Shared-Room Synced mode via `RoomSyncClient` (`boss_spawn_event`,
##      `boss_damage_event`, `boss_state_event`, `boss_weakpoint_broken_event`,
##      `boss_defeated_event`) matching `services/scanmon-gateway/src/scanmon_gateway/api/rooms.py` 1:1.

const UIKit = preload("res://ui/ui_theme_kit.gd")

signal boss_spawned(boss_state: Dictionary)
signal boss_state_changed(boss_state: Dictionary)
signal boss_telegraph_started(origin: Vector3, radius_m: float, windup_s: float, channel: String)
signal boss_shockwave_executed(origin: Vector3, radius_m: float, damage: float, poise_damage: float, channel: String)
signal boss_staggered(boss_state: Dictionary)
signal boss_weakpoint_broken(weakpoint_info: Dictionary, boss_state: Dictionary)
signal boss_defeated(summary: Dictionary)
signal raid_group_photo_requested

# -----------------------------------------------------------------------------
# Tuning & Protocol Constants (mirrors services/scanmon-gateway rooms.py 1:1)
# -----------------------------------------------------------------------------

const BOSS_SCALE_MULTIPLIER: float = 1.0  # Native 12.0-13.0 m sculpted Kaiju glTF scale!
const BOSS_BASE_HP: int = 1200
const BOSS_HP_PER_EXTRA_PEER: int = 450
const BOSS_MAX_HP_CAP: int = 4800
const BOSS_MAX_POISE: int = 400
const BOSS_STAGGER_DURATION_S: float = 4.5
const COOP_CHAIN_WINDOW_S: float = 3.0
const BOSS_MAX_CONTRIBUTORS: int = 32
const BOSS_REWARD_XP: int = 150
const BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT: int = 250
const WEAKPOINT_DEFAULT_MAX_HP: int = 420

const BOSS_DAMAGE_MIN: int = 1
const BOSS_DAMAGE_MAX: int = 140
const BOSS_POISE_DAMAGE_MAX: int = 80

# 3.5 s Shockwave Slam Cycle (2.15 s idle + 1.10 s telegraph + 0.25 s slam = 3.50 s)
const SHOCKWAVE_CYCLE_S: float = 3.5
const SHOCKWAVE_IDLE_S: float = 2.15
const SHOCKWAVE_TELEGRAPH_S: float = 1.10
const SHOCKWAVE_EXECUTE_S: float = 0.25
const PERFECT_DODGE_WINDOW_S: float = 0.36
const SHOCKWAVE_RADIUS_M: float = 9.5
const SHOCKWAVE_DAMAGE_COH: float = 14.0
const SHOCKWAVE_DAMAGE_POISE: float = 22.0
const CONTACT_SHADOW_RADIUS_M: float = 4.6
const VICTORY_BANNER_DURATION_S: float = 12.0
const WEAKPOINT_BREAK_ANIM_HOLD_S: float = 0.85

# Design System v2 Centered Kaiju Raid HUD geometry:
# Strictly centered at y = 114..196 (82 px tall) =>
#   - Clears Top-Center Compass (y <= 46) & Mobile City/Event Strip (y <= 88)
#   - Clears CombatFeedbackOverlay Headline Popups (POPUP_HEADLINE_MIN_Y = 204) by 8 px!
#   - Clears Top-Left Squad Rail (x <= 296) & Top-Right Icon Cluster (x >= w - 296) at 1280x800 & 1206x556!
const HUD_PANEL_WIDTH: float = 480.0
const HUD_PANEL_TOP_Y: float = 114.0
const HUD_PANEL_BOTTOM_Y: float = 196.0

const VALID_CHANNELS: PackedStringArray = ["Kinetic", "Electric", "Thermal", "Fluid", "Acoustic", "Optical"]

# Verified 12.0-13.0 m Sculpted Kaiju GLB Presets across all 4 Global Cities
# Note on NYC spawn_pos: Washington Square Fountain sits at (0, 0, 0) with outer step radius 5.55 m
# and Boiler-Hydrant Leviathan foot Z extent is [-1.34, +1.37] m, so Vector3(0.0, 0.0, 8.0) stands
# 1.11 m clear of the fountain rim & 6.5 m clear of Planter 04 (z = 16.0), matching rooms.py 1:1 and
# framing Trainer + Squad + Kaiju + Fountain + Washington Square Arch together!
const CITY_BOSS_PRESETS: Dictionary = {
	"nyc_manhattan_lower": {
		"city_id": "nyc_manhattan_lower",
		"species_id": "boss_nyc_boiler_hydrant",
		"glb_path": "res://assets/creatures/bosses/boss_nyc_boiler_hydrant.glb",
		"display_name": "BOILER-HYDRANT LEVIATHAN",
		"material_family": "metal_alloy",
		"height_m": 12.0,
		"halo_y": 12.6,
		"position": Vector3(0.0, 0.0, 8.0),
		"channel": "Thermal",
		"accent": Color("#D95232"),
		"secondary": Color("#F2B138"),
		"patina_reward": "BRONZE STEAM PATINA",
		"weakpoints": [
			{
				"id": "steam_valve",
				"label": "Pressurized Brass Valve",
				"short_label": "STEAM VALVE",
				"mesh_name": "Weakpoint_1_SteamValve",
				"max_hp": 420,
			},
			{
				"id": "boiler_core",
				"label": "Copper Boiler Core",
				"short_label": "BOILER CORE",
				"mesh_name": "Weakpoint_2_BoilerCore",
				"max_hp": 420,
			},
		],
	},
	"tokyo_shibuya": {
		"city_id": "tokyo_shibuya",
		"species_id": "boss_tokyo_jihanki_rex",
		"glb_path": "res://assets/creatures/bosses/boss_tokyo_jihanki_rex.glb",
		"display_name": "JIHANKI-REX",
		"material_family": "metal_alloy",
		"height_m": 13.0,
		"halo_y": 13.5,
		"position": Vector3(0.0, 0.0, 6.0),
		"channel": "Optical",
		"accent": Color("#E84A78"),
		"secondary": Color("#38BDF8"),
		"patina_reward": "SHIBUYA NEON CHROME",
		"weakpoints": [
			{
				"id": "drink_bay",
				"label": "Chilled Drink Bay",
				"short_label": "DRINK BAY",
				"mesh_name": "Weakpoint_1_DrinkBay",
				"max_hp": 420,
			},
			{
				"id": "coin_core",
				"label": "Backlit Coin Reactor",
				"short_label": "COIN CORE",
				"mesh_name": "Weakpoint_2_CoinCore",
				"max_hp": 420,
			},
		],
	},
	"london_soho": {
		"city_id": "london_soho",
		"species_id": "boss_london_chrono_box",
		"glb_path": "res://assets/creatures/bosses/boss_london_chrono_box.glb",
		"display_name": "CHRONO-BOX SOVEREIGN",
		"material_family": "metal_alloy",
		"height_m": 12.2,
		"halo_y": 12.8,
		"position": Vector3(0.0, 0.0, 4.0),
		"channel": "Kinetic",
		"accent": Color("#E62E4D"),
		"secondary": Color("#F2B138"),
		"patina_reward": "MAYFAIR GILDED ENAMEL",
		"weakpoints": [
			{
				"id": "opal_crown",
				"label": "Illuminated Opal Crown",
				"short_label": "OPAL CROWN",
				"mesh_name": "Weakpoint_1_OpalCrown",
				"max_hp": 420,
			},
			{
				"id": "clock_core",
				"label": "Westminster Gear Core",
				"short_label": "CLOCK CORE",
				"mesh_name": "Weakpoint_2_ClockCore",
				"max_hp": 420,
			},
		],
	},
	"seoul_hongdae": {
		"city_id": "seoul_hongdae",
		"species_id": "boss_seoul_ampstack_kaiju",
		"glb_path": "res://assets/creatures/bosses/boss_seoul_ampstack_kaiju.glb",
		"display_name": "AMPSTACK-KAIJU",
		"material_family": "metal_alloy",
		"height_m": 12.2,
		"halo_y": 12.8,
		"position": Vector3(0.0, 0.0, 6.0),
		"channel": "Acoustic",
		"accent": Color("#32C88E"),
		"secondary": Color("#F2B138"),
		"patina_reward": "HONGDAE TUBE-AMP PATINA",
		"weakpoints": [
			{
				"id": "subwoofer",
				"label": "Dual Subwoofer Array",
				"short_label": "SUBWOOFER",
				"mesh_name": "Weakpoint_1_Subwoofer",
				"max_hp": 420,
			},
			{
				"id": "cassette_core",
				"label": "Spinning Cassette Core",
				"short_label": "CASSETTE CORE",
				"mesh_name": "Weakpoint_2_CassetteCore",
				"max_hp": 420,
			},
		],
	},
}

enum SlamPhase {
	IDLE,
	TELEGRAPH,
	EXECUTE,
}

static var _kaiju_packed_cache: Dictionary = {}  # glb_path -> PackedScene


static func clear_asset_caches() -> void:
	_kaiju_packed_cache.clear()


# -----------------------------------------------------------------------------
# Inner Control 1: Design System v2 Segmented Slanted (-10 deg) Gauge Bar
# -----------------------------------------------------------------------------
class BossSlantedGaugeBar extends Control:
	var fill_color: Color = UIKit.SHATTER_CRIMSON
	var fill_color_end: Color = UIKit.POISE_AMBER
	var current_val: float = 1200.0
	var max_val: float = 1200.0
	var trail_ratio: float = 1.0
	var segment_count: int = 10
	var skew_px: float = 5.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func set_values(val: float, mx: float) -> void:
		max_val = maxf(mx, 1.0)
		var prev_r: float = clampf(current_val / max_val, 0.0, 1.0)
		current_val = clampf(val, 0.0, max_val)
		var new_r: float = current_val / max_val
		if new_r < prev_r:
			trail_ratio = maxf(trail_ratio, prev_r)
		elif new_r > trail_ratio:
			trail_ratio = new_r
		queue_redraw()

	func _process(delta: float) -> void:
		var target_r: float = clampf(current_val / maxf(max_val, 1.0), 0.0, 1.0)
		if trail_ratio > target_r + 0.002:
			trail_ratio = maxf(target_r, trail_ratio - delta * 0.48)
			queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 12.0 or h < 3.0:
			return
		var sk: float = minf(skew_px, h * 0.65)
		var track_rect := Rect2(Vector2.ZERO, size)
		UIKit.draw_skewed_plate(
			self,
			track_rect,
			sk,
			Color(0.04, 0.05, 0.08, 0.92),
			Color(UIKit.HAIRLINE_IVORY.r, UIKit.HAIRLINE_IVORY.g, UIKit.HAIRLINE_IVORY.b, 0.24),
			1.0
		)

		var ratio: float = clampf(current_val / maxf(max_val, 1.0), 0.0, 1.0)
		var tr: float = clampf(trail_ratio, ratio, 1.0)
		var inner_w: float = maxf(2.0, w - 2.0)
		var inner_h: float = maxf(1.5, h - 2.0)

		if tr > 0.004:
			var trail_w: float = maxf(sk + 2.0, inner_w * tr)
			UIKit.draw_skewed_plate(
				self,
				Rect2(Vector2(1.0, 1.0), Vector2(minf(inner_w, trail_w), inner_h)),
				sk * 0.9,
				Color(0.99, 0.94, 0.82, 0.72),
				Color(0, 0, 0, 0),
				0.0
			)

		if ratio > 0.004:
			var fill_w: float = maxf(sk + 2.0, inner_w * ratio)
			var col: Color = fill_color.lerp(fill_color_end, 1.0 - ratio)
			UIKit.draw_skewed_plate(
				self,
				Rect2(Vector2(1.0, 1.0), Vector2(minf(inner_w, fill_w), inner_h)),
				sk * 0.9,
				col,
				Color(0, 0, 0, 0),
				0.0
			)
			# Crisp Leica specular highlight along upper edge
			draw_line(
				Vector2(sk + 2.0, 2.0),
				Vector2(maxf(sk + 3.0, minf(inner_w, fill_w)), 2.0),
				Color(1.0, 1.0, 1.0, 0.34),
				1.0,
				true
			)

		# Subtle slanted 10% Leica rangefinder segmentation hairlines
		if segment_count > 1 and h >= 6.0:
			var tick_col := Color(0.05, 0.07, 0.10, 0.56)
			for i in range(1, segment_count):
				var tx: float = (float(i) / float(segment_count)) * (w - sk)
				draw_line(Vector2(tx + sk, 1.0), Vector2(tx, h - 1.0), tick_col, 1.0, true)


# -----------------------------------------------------------------------------
# Inner Control 2: Interactive Object-DNA Weakpoint Chip Button (Design System v2)
# -----------------------------------------------------------------------------
class WeakpointChipButton extends Control:
	signal chip_pressed(weakpoint_id: String)

	var weakpoint_id: String = ""
	var short_label: String = "WEAKPOINT"
	var hp: int = 420
	var max_hp: int = 420
	var broken: bool = false
	var targeted: bool = false

	var _hovered: bool = false
	var _pressed_down: bool = false

	func _ready() -> void:
		custom_minimum_size = Vector2(180.0, 20.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			_pressed_down = false
			queue_redraw()
		)

	func configure_chip(
		p_id: String,
		p_short_label: String,
		p_hp: int,
		p_max_hp: int,
		p_broken: bool,
		p_targeted: bool
	) -> void:
		weakpoint_id = p_id
		short_label = p_short_label.to_upper()
		hp = maxi(0, p_hp)
		max_hp = maxi(1, p_max_hp)
		broken = p_broken
		targeted = p_targeted and not p_broken
		mouse_default_cursor_shape = Control.CURSOR_ARROW if broken else Control.CURSOR_POINTING_HAND
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if broken or weakpoint_id.is_empty():
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_pressed_down = true
					queue_redraw()
					accept_event()
				else:
					var fire: bool = _pressed_down and Rect2(Vector2.ZERO, size).has_point(mb.position)
					_pressed_down = false
					queue_redraw()
					if fire:
						chip_pressed.emit(weakpoint_id)
					accept_event()
		elif event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed:
				_pressed_down = true
				queue_redraw()
				accept_event()
			elif _pressed_down:
				_pressed_down = false
				queue_redraw()
				chip_pressed.emit(weakpoint_id)
				accept_event()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 30.0 or h < 12.0:
			return

		var bg: Color
		var border: Color
		var text_col: Color
		var right_col: Color
		if broken:
			bg = Color(0.18, 0.05, 0.07, 0.68)
			border = Color(1.0, 1.0, 1.0, 0.14)
			text_col = Color("#FECDD3")
			right_col = Color("#FDA4AF")
		elif targeted:
			bg = Color(0.12, 0.11, 0.09, 0.86) if not _hovered else Color(0.18, 0.16, 0.12, 0.92)
			border = Color(1.0, 1.0, 1.0, 0.34)
			text_col = UIKit.V3_IVORY
			right_col = UIKit.V3_GOLD
		else:
			bg = Color(0.05, 0.06, 0.09, 0.68) if not _hovered else Color(0.09, 0.11, 0.15, 0.80)
			border = Color(1.0, 1.0, 1.0, 0.14 if not _hovered else 0.26)
			text_col = UIKit.V3_IVORY_DIM
			right_col = UIKit.V3_MUTED

		draw_rect(Rect2(Vector2.ZERO, size), bg, true)
		draw_rect(Rect2(Vector2.ZERO, size), border, false, 1.0)

		# Live micro HP progress underline along bottom edge
		var hp_ratio: float = 0.0 if broken else clampf(float(hp) / float(max_hp), 0.0, 1.0)
		if hp_ratio > 0.005:
			var bar_col: Color = UIKit.POISE_AMBER if targeted else Color("#60A5FA")
			draw_rect(Rect2(Vector2(2.0, h - 2.5), Vector2(maxf(2.0, (w - 4.0) * hp_ratio), 1.8)), bar_col, true)
		elif broken:
			draw_rect(Rect2(Vector2(2.0, h - 2.5), Vector2(w - 4.0, 1.8)), UIKit.SHATTER_CRIMSON, true)

		var cy: float = h * 0.5 - 0.5
		# Left reticle pip / shatter X glyph
		var ic := Vector2(10.0, cy)
		if broken:
			draw_line(ic + Vector2(-3.0, -3.0), ic + Vector2(3.0, 3.0), UIKit.SHATTER_CRIMSON.lightened(0.25), 1.3, true)
			draw_line(ic + Vector2(3.0, -3.0), ic + Vector2(-3.0, 3.0), UIKit.SHATTER_CRIMSON.lightened(0.25), 1.3, true)
		elif targeted:
			draw_arc(ic, 4.0, 0.0, TAU, 16, UIKit.POISE_AMBER, 1.2, true)
			draw_circle(ic, 1.6, UIKit.POISE_AMBER)
		else:
			UIKit.draw_specimen_glyph(self, "diamond", ic, 3.4, Color(0.75, 0.82, 0.90, 0.80), 1.1, 0.0, false)

		var mono := UIKit.font_mono_med()
		var fsize: int = 8
		var base_y: float = cy + (mono.get_ascent(fsize) - mono.get_descent(fsize)) * 0.5
		var right_txt: String = "SHATTERED · 2×" if broken else ("%d/%d" % [hp, max_hp])
		var rw: float = mono.get_string_size(right_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
		var max_left_w: float = maxf(24.0, w - rw - 28.0)

		draw_string(mono, Vector2(19.0, base_y), short_label, HORIZONTAL_ALIGNMENT_LEFT, max_left_w, fsize, text_col)
		draw_string(mono, Vector2(w - rw - 7.0, base_y), right_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, right_col)


# -----------------------------------------------------------------------------
# Runtime Boss State
# -----------------------------------------------------------------------------

var _room_sync_client: Node = null
var _player_controller: Node = null

var _boss_active: bool = false
var _boss_id: String = ""
var _city_id: String = "nyc_manhattan_lower"
var _species_id: String = "boss_nyc_boiler_hydrant"
var _glb_path: String = "res://assets/creatures/bosses/boss_nyc_boiler_hydrant.glb"
var _display_name: String = "BOILER-HYDRANT LEVIATHAN"
var _material_family: String = "metal_alloy"
var _boss_channel: String = "Thermal"
var _patina_reward: String = "BRONZE STEAM PATINA"
var _accent_color: Color = Color("#D95232")
var _secondary_color: Color = Color("#F2B138")
var _boss_position: Vector3 = Vector3(0.0, 0.0, 8.0)
var _boss_height_m: float = 12.0
var _halo_base_y: float = 12.6

var _hp: int = 0
var _max_hp: int = BOSS_BASE_HP
var _poise: int = BOSS_MAX_POISE
var _max_poise: int = BOSS_MAX_POISE
var _is_staggered: bool = false
var _stagger_remaining_s: float = 0.0

# 2 Targetable & Destructible Object-DNA Weakpoints
var _weakpoints: Array[Dictionary] = []
var _selected_weakpoint_id: String = ""
var _broken_emitted_keys: Dictionary = {}  # "<boss_id>:<wp_id>" -> true

# Community Raid Milestones & Allies Counter
var _allies_on_field_count: int = 1
var _community_milestone: Dictionary = {
	"total_damage": 0,
	"weakpoints_broken": 0,
	"raids_cleared": 0,
	"allies_count": 1,
}

var _contributors: Dictionary = {}  # callsign -> damage int
var _last_attacker_id: String = ""
var _last_hit_clock_s: float = -999.0
var _coop_chain_count: int = 0
var _defeated_count: int = 0
var _reward_xp: int = BOSS_REWARD_XP
var _defeat_emitted_boss_id: String = ""
var _local_spawn_seq: int = 0

# Shockwave Slam State Machine & Animation Clocks
var _raid_clock_s: float = 0.0
var _slam_phase: int = SlamPhase.IDLE
var _slam_phase_timer: float = SHOCKWAVE_IDLE_S
var _slam_hit_delivered: bool = false
var _shockwave_burst_timer: float = 0.0
var _stagger_slump_blend: float = 0.0
var _hit_flash_timer: float = 0.0
var _hit_flash_color: Color = Color.WHITE
var _wp_break_anim_timer: float = 0.0
var _current_anim_name: String = ""
var _victory_banner_timer: float = 0.0
var _last_victory_summary: Dictionary = {}

# 3D Scene Nodes (12-13 m Sculpted Kaiju GLB + Procedural ArrayMesh VFX - ZERO raw primitives!)
var _boss_anchor: Node3D = null
var _boss_rig: Node3D = null
var _boss_anim_player: AnimationPlayer = null
var _boss_key_light: OmniLight3D = null
var _boss_rim_light: OmniLight3D = null
var _boss_body_meshes: Array[MeshInstance3D] = []
var _boss_body_flash_mats: Array[Dictionary] = []
var _weakpoint_mats: Dictionary = {}  # wp_id -> Array[Dictionary]

var _contact_shadow_mi: MeshInstance3D = null
var _wp_reticle_mi: MeshInstance3D = null
var _wp_reticle_mat: StandardMaterial3D = null

var _halo_root: Node3D = null
var _halo_ring_outer: MeshInstance3D = null
var _halo_ring_inner: MeshInstance3D = null
var _halo_sigil_ring: MeshInstance3D = null
var _halo_mat_outer: StandardMaterial3D = null
var _halo_mat_inner: StandardMaterial3D = null
var _halo_mat_sigil: StandardMaterial3D = null

var _telegraph_root: Node3D = null
var _telegraph_outer_mi: MeshInstance3D = null
var _telegraph_fill_mi: MeshInstance3D = null
var _telegraph_burst_mi: MeshInstance3D = null
var _telegraph_outer_mat: StandardMaterial3D = null
var _telegraph_fill_mat: StandardMaterial3D = null
var _telegraph_burst_mat: StandardMaterial3D = null

# Design System v2 CanvasLayer Raid HUD (strictly centered at y = 114..196) + Post-Raid Victory Card
var _hud_layer: CanvasLayer = null
var _hud_root: Control = null
var _boss_hud_panel: PanelContainer = null
var _boss_name_lbl: Label = null
var _boss_allies_pill: PanelContainer = null
var _boss_allies_lbl: Label = null
var _boss_chain_pill: PanelContainer = null
var _boss_chain_lbl: Label = null
var _boss_stagger_pill: PanelContainer = null
var _boss_stagger_lbl: Label = null
var _boss_hp_lbl: Label = null
var _boss_hp_bar: BossSlantedGaugeBar = null
var _boss_poise_bar: BossSlantedGaugeBar = null
var _boss_poise_lbl: Label = null
var _boss_milestone_lbl: Label = null
var _boss_contrib_lbl: Label = null
var _weakpoint_chips: Array[WeakpointChipButton] = []

var _victory_panel: PanelContainer = null
var _victory_title_lbl: Label = null
var _victory_reward_lbl: Label = null
var _victory_sub_lbl: Label = null
var _victory_milestone_lbl: Label = null
var _victory_photo_btn: Button = null


func _ready() -> void:
	_ensure_scene_rig_and_vfx()
	_ensure_hud_built()
	_set_vfx_visible(false)
	_refresh_hud()


func _exit_tree() -> void:
	bind_room_sync_client(null)
	_free_boss_rig()


# Note: `step_combat()` is single-stepped from `MainController._physics_process()`
# (eliminates double-stepping per frame).


# -----------------------------------------------------------------------------
# Public Wiring & Presets Helpers
# -----------------------------------------------------------------------------

func bind_room_sync_client(client: Node) -> void:
	if _room_sync_client == client:
		return
	if _room_sync_client != null and is_instance_valid(_room_sync_client):
		if _room_sync_client.has_signal("boss_state_received") and _room_sync_client.is_connected("boss_state_received", apply_network_boss_state):
			_room_sync_client.disconnect("boss_state_received", apply_network_boss_state)
		if _room_sync_client.has_signal("boss_weakpoint_broken_received") and _room_sync_client.is_connected("boss_weakpoint_broken_received", apply_network_weakpoint_broken):
			_room_sync_client.disconnect("boss_weakpoint_broken_received", apply_network_weakpoint_broken)
		if _room_sync_client.has_signal("boss_defeated_received") and _room_sync_client.is_connected("boss_defeated_received", apply_network_boss_defeated):
			_room_sync_client.disconnect("boss_defeated_received", apply_network_boss_defeated)

	_room_sync_client = client
	if _room_sync_client != null and is_instance_valid(_room_sync_client):
		if _room_sync_client.has_signal("boss_state_received"):
			_room_sync_client.connect("boss_state_received", apply_network_boss_state)
		if _room_sync_client.has_signal("boss_weakpoint_broken_received"):
			_room_sync_client.connect("boss_weakpoint_broken_received", apply_network_weakpoint_broken)
		if _room_sync_client.has_signal("boss_defeated_received"):
			_room_sync_client.connect("boss_defeated_received", apply_network_boss_defeated)


func set_player_controller(ctrl: Node) -> void:
	_player_controller = ctrl


func set_allies_on_field_count(count: int) -> void:
	_allies_on_field_count = maxi(1, count)
	_community_milestone["allies_count"] = maxi(int(_community_milestone.get("allies_count", 1)), _allies_on_field_count)
	_refresh_hud()


func get_allies_on_field_count() -> int:
	return _allies_on_field_count


static func resolve_city_preset(city_id: String) -> Dictionary:
	var cid := city_id.strip_edges().to_lower()
	if cid == "tokyo_shibuya" or cid.begins_with("tokyo"):
		return (CITY_BOSS_PRESETS["tokyo_shibuya"] as Dictionary).duplicate(true)
	if cid == "london_soho" or cid.begins_with("london"):
		return (CITY_BOSS_PRESETS["london_soho"] as Dictionary).duplicate(true)
	if cid == "seoul_hongdae" or cid.begins_with("seoul"):
		return (CITY_BOSS_PRESETS["seoul_hongdae"] as Dictionary).duplicate(true)
	var nyc_preset: Dictionary = (CITY_BOSS_PRESETS["nyc_manhattan_lower"] as Dictionary).duplicate(true)
	if cid.begins_with("nyc_"):
		nyc_preset["city_id"] = cid
	return nyc_preset


static func compute_scaled_max_hp(peer_count: int) -> int:
	var extra: int = maxi(0, peer_count - 1)
	return mini(BOSS_MAX_HP_CAP, BOSS_BASE_HP + extra * BOSS_HP_PER_EXTRA_PEER)


# -----------------------------------------------------------------------------
# Public Boss Raid & Weakpoint Targeting API
# -----------------------------------------------------------------------------

func spawn_boss_for_city(city_id: String, sync_network: bool = true) -> Dictionary:
	_ensure_scene_rig_and_vfx()
	_ensure_hud_built()

	var preset := resolve_city_preset(city_id)
	var peer_count: int = 1
	if _room_sync_client != null and is_instance_valid(_room_sync_client) and _room_sync_client.has_method("get_peer_count"):
		peer_count = 1 + int(_room_sync_client.call("get_peer_count"))

	_local_spawn_seq += 1
	_boss_active = true
	_city_id = String(preset.get("city_id", "nyc_manhattan_lower"))
	_species_id = String(preset.get("species_id", "boss_nyc_boiler_hydrant"))
	_glb_path = String(preset.get("glb_path", "res://assets/creatures/bosses/boss_nyc_boiler_hydrant.glb"))
	_display_name = String(preset.get("display_name", "BOILER-HYDRANT LEVIATHAN"))
	_material_family = String(preset.get("material_family", "metal_alloy"))
	_boss_channel = String(preset.get("channel", "Thermal"))
	_patina_reward = String(preset.get("patina_reward", "BRONZE STEAM PATINA"))
	_accent_color = preset.get("accent", Color("#D95232")) as Color
	_secondary_color = preset.get("secondary", Color("#F2B138")) as Color
	_boss_position = preset.get("position", Vector3(0.0, 0.0, 8.0)) as Vector3
	_boss_height_m = float(preset.get("height_m", 12.0))
	_halo_base_y = float(preset.get("halo_y", _boss_height_m + 0.6))
	_boss_id = "boss_%s_%03d" % [_city_id, _local_spawn_seq]

	_max_hp = compute_scaled_max_hp(peer_count)
	_hp = _max_hp
	_max_poise = BOSS_MAX_POISE
	_poise = _max_poise
	_is_staggered = false
	_stagger_remaining_s = 0.0
	_stagger_slump_blend = 0.0
	_hit_flash_timer = 0.0
	_wp_break_anim_timer = 0.0
	_contributors.clear()
	_last_attacker_id = ""
	_last_hit_clock_s = -999.0
	_coop_chain_count = 0
	_reward_xp = BOSS_REWARD_XP
	_defeat_emitted_boss_id = ""
	_broken_emitted_keys.clear()
	_victory_banner_timer = 0.0
	_allies_on_field_count = maxi(_allies_on_field_count, peer_count)
	_community_milestone["allies_count"] = maxi(int(_community_milestone.get("allies_count", 1)), _allies_on_field_count)

	_slam_phase = SlamPhase.IDLE
	_slam_phase_timer = SHOCKWAVE_IDLE_S
	_slam_hit_delivered = false
	_shockwave_burst_timer = 0.0

	_init_weakpoints_from_preset(preset)
	_mount_boss_rig(_glb_path)
	_boss_anchor.position = _boss_position
	_boss_anchor.rotation = Vector3.ZERO
	_boss_anchor.visible = true
	_bind_weakpoint_meshes()
	_update_weakpoint_reticle(0.0)
	_configure_vfx_colors()
	_set_vfx_visible(true)
	_set_telegraph_visible(false)
	_play_kaiju_anim("Idle_Loom", 0.0, true)
	_refresh_hud()

	if sync_network and _is_room_connected() and _room_sync_client.has_method("send_boss_spawn"):
		_room_sync_client.call("send_boss_spawn", _city_id)

	var snap := get_boss_hud_state()
	boss_spawned.emit(snap)
	boss_state_changed.emit(snap)
	return snap


func select_weakpoint(weakpoint_id: String) -> bool:
	var target_id := weakpoint_id.strip_edges().to_lower()
	if target_id.is_empty():
		return false
	for wp in _weakpoints:
		if String(wp.get("id", "")).to_lower() == target_id and not bool(wp.get("broken", false)):
			_selected_weakpoint_id = String(wp["id"])
			_refresh_weakpoint_materials()
			_update_weakpoint_reticle(0.0)
			_refresh_hud()
			return true
	return false


func cycle_weakpoint() -> String:
	var intact: Array[String] = []
	for wp in _weakpoints:
		if not bool(wp.get("broken", false)):
			intact.append(String(wp.get("id", "")))
	if intact.is_empty():
		_selected_weakpoint_id = ""
		_refresh_hud()
		return ""
	var cur_idx: int = intact.find(_selected_weakpoint_id)
	var next_id: String = intact[(cur_idx + 1) % intact.size()]
	select_weakpoint(next_id)
	return next_id


func get_active_weakpoint_id() -> String:
	if not _selected_weakpoint_id.is_empty():
		for wp in _weakpoints:
			if String(wp.get("id", "")) == _selected_weakpoint_id and not bool(wp.get("broken", false)):
				return _selected_weakpoint_id
	for wp in _weakpoints:
		if not bool(wp.get("broken", false)):
			_selected_weakpoint_id = String(wp.get("id", ""))
			return _selected_weakpoint_id
	_selected_weakpoint_id = ""
	return ""


func get_active_weakpoint_world_pos() -> Vector3:
	var active_id := get_active_weakpoint_id()
	if not active_id.is_empty():
		for wp in _weakpoints:
			if String(wp.get("id", "")) == active_id:
				_refresh_single_weakpoint_world_pos(wp)
				return wp.get("world_pos", _boss_position + Vector3(0.0, 6.5, 0.0)) as Vector3
	return _boss_position + Vector3(0.0, _boss_height_m * 0.52, 0.0)


func get_weakpoints() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for wp in _weakpoints:
		_refresh_single_weakpoint_world_pos(wp)
		var mesh_n: Variant = wp.get("mesh_node", null)
		var mesh_ok: bool = (mesh_n is MeshInstance3D) and is_instance_valid(mesh_n)
		out.append({
			"id": String(wp.get("id", "")),
			"label": String(wp.get("label", "")),
			"short_label": String(wp.get("short_label", "")),
			"mesh_name": String(wp.get("mesh_name", "")),
			"hp": int(wp.get("hp", 0)),
			"max_hp": int(wp.get("max_hp", WEAKPOINT_DEFAULT_MAX_HP)),
			"broken": bool(wp.get("broken", false)),
			"world_pos": wp.get("world_pos", _boss_position + Vector3(0.0, 6.0, 0.0)) as Vector3,
			"mesh_found": mesh_ok,
		})
	return out


func get_community_milestone() -> Dictionary:
	return _community_milestone.duplicate(true)


func apply_local_hit(
	damage: int,
	poise_damage: int,
	channel: String,
	attacker_name: String = "PLAYER",
	weakpoint_id: String = ""
) -> Dictionary:
	if not _boss_active or _hp <= 0:
		return {
			"applied": false,
			"accepted": false,
			"effective_damage": 0,
			"coop_chain_triggered": false,
			"coop_chain": false,
			"stagger_triggered": false,
			"weakpoint_id": "",
			"weakpoint_broken": false,
			"defeated": false,
		}

	var base_dmg: int = clampi(damage, BOSS_DAMAGE_MIN, BOSS_DAMAGE_MAX)
	var clamped_poise: int = clampi(poise_damage, 0, BOSS_POISE_DAMAGE_MAX)
	var clean_ch: String = channel.strip_edges()
	if not VALID_CHANNELS.has(clean_ch):
		clean_ch = "Kinetic"
	var callsign: String = attacker_name.strip_edges()
	if callsign.is_empty():
		callsign = "PLAYER"
	callsign = callsign.left(32)

	var was_staggered: bool = _is_staggered and _stagger_remaining_s > 0.0

	# Co-Op Chain Synergy: +25% damage when a DIFFERENT attacker strikes within 3.0 s!
	var coop_chain_triggered: bool = false
	if _last_hit_clock_s >= 0.0 and (_raid_clock_s - _last_hit_clock_s) <= COOP_CHAIN_WINDOW_S:
		if not _last_attacker_id.is_empty() and _last_attacker_id != callsign:
			coop_chain_triggered = true
			_coop_chain_count += 1
	else:
		_coop_chain_count = 0

	var effective_damage: int = base_dmg
	if coop_chain_triggered:
		effective_damage = maxi(base_dmg + 1, int(round(float(effective_damage) * 1.25)))
	if was_staggered:
		effective_damage *= 2

	_hp = maxi(0, _hp - effective_damage)
	_community_milestone["total_damage"] = int(_community_milestone.get("total_damage", 0)) + effective_damage

	# Resolve target Weakpoint (explicit weakpoint_id if intact, else auto-targeted active weakpoint)
	var target_wp: Dictionary = {}
	var target_wp_idx: int = -1
	var req_wp: String = weakpoint_id.strip_edges().to_lower()
	if not req_wp.is_empty():
		for i in range(_weakpoints.size()):
			var wp_c: Dictionary = _weakpoints[i]
			if String(wp_c.get("id", "")).to_lower() == req_wp and not bool(wp_c.get("broken", false)):
				target_wp = wp_c
				target_wp_idx = i
				break
	if target_wp_idx < 0:
		var auto_id := get_active_weakpoint_id()
		if not auto_id.is_empty():
			for i in range(_weakpoints.size()):
				if String(_weakpoints[i].get("id", "")) == auto_id and not bool(_weakpoints[i].get("broken", false)):
					target_wp = _weakpoints[i]
					target_wp_idx = i
					break

	var hit_wp_id: String = ""
	var hit_wp_label: String = ""
	var hit_wp_hp: int = 0
	var weakpoint_broken_now: bool = false
	var broken_wp_event_info: Dictionary = {}
	var stagger_triggered: bool = false

	if target_wp_idx >= 0:
		hit_wp_id = String(target_wp.get("id", ""))
		hit_wp_label = String(target_wp.get("label", ""))
		var next_wp_hp: int = maxi(0, int(target_wp.get("hp", 0)) - effective_damage)
		target_wp["hp"] = next_wp_hp
		hit_wp_hp = next_wp_hp
		if next_wp_hp <= 0 and not bool(target_wp.get("broken", false)):
			target_wp["broken"] = true
			weakpoint_broken_now = true
			_community_milestone["weakpoints_broken"] = int(_community_milestone.get("weakpoints_broken", 0)) + 1
			_community_milestone["total_damage"] = int(_community_milestone.get("total_damage", 0)) + BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT
			_apply_weakpoint_broken_visual(target_wp)
			_play_kaiju_anim("Weakpoint_Break", 0.06, true)
			_wp_break_anim_timer = WEAKPOINT_BREAK_ANIM_HOLD_S
			if _hp > 0:
				_poise = 0
				stagger_triggered = true
				_enter_staggered(BOSS_STAGGER_DURATION_S, true)
			_broken_emitted_keys["%s:%s" % [_boss_id, hit_wp_id]] = true
			_refresh_single_weakpoint_world_pos(target_wp)
			broken_wp_event_info = {
				"boss_id": _boss_id,
				"city_id": _city_id,
				"display_name": _display_name,
				"weakpoint_id": hit_wp_id,
				"id": hit_wp_id,
				"label": hit_wp_label,
				"short_label": String(target_wp.get("short_label", hit_wp_id.to_upper())),
				"mesh_name": String(target_wp.get("mesh_name", "")),
				"broken_by_name": callsign,
				"stagger_triggered": stagger_triggered,
				"stagger_duration_s": BOSS_STAGGER_DURATION_S if stagger_triggered else 0.0,
				"bonus_milestone_credit": BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT,
				"world_pos": target_wp.get("world_pos", _boss_position + Vector3(0.0, 6.5, 0.0)),
			}
			# Auto-advance selection to remaining intact weakpoint
			_selected_weakpoint_id = ""
			get_active_weakpoint_id()

	if not stagger_triggered and not was_staggered and clamped_poise > 0:
		_poise = maxi(0, _poise - clamped_poise)
		if _poise <= 0 and _hp > 0:
			stagger_triggered = true
			_enter_staggered(BOSS_STAGGER_DURATION_S, false)

	_record_contributor_damage(callsign, effective_damage)
	_last_attacker_id = callsign
	_last_hit_clock_s = _raid_clock_s

	# Immediate tactile 3D hit reaction on the towering Kaiju rig & weakpoints
	_play_boss_hit_reaction(clean_ch, coop_chain_triggered, stagger_triggered or weakpoint_broken_now)
	_refresh_weakpoint_materials()
	_update_weakpoint_reticle(0.0)

	# Forward strike (with weakpoint_id if supported by RoomSyncClient) when online
	var is_online: bool = _is_room_connected()
	if is_online:
		_send_network_boss_damage(base_dmg, clamped_poise, clean_ch, _city_id, hit_wp_id)

	var defeated_now: bool = (_hp <= 0)
	if weakpoint_broken_now and not broken_wp_event_info.is_empty():
		_refresh_hud()
		boss_weakpoint_broken.emit(broken_wp_event_info, get_boss_hud_state())

	if defeated_now and not is_online:
		_complete_local_defeat(callsign)
	else:
		_refresh_hud()
		boss_state_changed.emit(get_boss_hud_state())

	return {
		"applied": true,
		"accepted": true,
		"base_damage": base_dmg,
		"effective_damage": effective_damage,
		"poise_damage": clamped_poise,
		"channel": clean_ch,
		"attacker_name": callsign,
		"weakpoint_id": hit_wp_id,
		"weakpoint_label": hit_wp_label,
		"weakpoint_hp": hit_wp_hp,
		"weakpoint_broken": weakpoint_broken_now,
		"coop_chain_triggered": coop_chain_triggered,
		"coop_chain": coop_chain_triggered,
		"coop_chain_count": _coop_chain_count,
		"was_staggered": was_staggered,
		"stagger_triggered": stagger_triggered,
		"defeated": defeated_now,
		"hp": _hp,
		"max_hp": _max_hp,
		"poise": _poise,
		"max_poise": _max_poise,
		"community_milestone": _community_milestone.duplicate(true),
	}


func apply_network_boss_state(state: Dictionary) -> void:
	if state.is_empty():
		return
	if String(state.get("type", "")) == "boss_weakpoint_broken_event":
		apply_network_weakpoint_broken(state)
		return

	_ensure_scene_rig_and_vfx()
	_ensure_hud_built()

	var payload: Dictionary = state
	if state.has("boss") and typeof(state["boss"]) == TYPE_DICTIONARY:
		payload = state["boss"] as Dictionary

	var net_active: bool = bool(payload.get("active", false))
	var net_boss_id: String = String(payload.get("boss_id", _boss_id))
	var net_city: String = String(payload.get("city_id", _city_id))
	var net_hp: int = int(payload.get("hp", 0))

	if not net_active:
		if _boss_active and net_hp > 0:
			despawn_boss()
		else:
			_boss_active = false
			_hp = maxi(0, net_hp)
			_refresh_hud()
		return

	var needs_rig_spawn: bool = (
		not _boss_active
		or _boss_rig == null
		or not is_instance_valid(_boss_rig)
		or (not net_boss_id.is_empty() and net_boss_id != _boss_id)
		or (not net_city.is_empty() and net_city != _city_id)
	)

	var preset := resolve_city_preset(net_city)
	_city_id = String(preset.get("city_id", net_city))
	_boss_id = net_boss_id if not net_boss_id.is_empty() else ("boss_%s_net" % _city_id)
	_species_id = String(payload.get("species_id", preset.get("species_id", "boss_nyc_boiler_hydrant")))
	_glb_path = String(preset.get("glb_path", _glb_path))
	_display_name = String(payload.get("display_name", preset.get("display_name", "BOILER-HYDRANT LEVIATHAN")))
	_material_family = String(payload.get("material_family", preset.get("material_family", "metal_alloy")))
	_boss_channel = String(preset.get("channel", "Thermal"))
	_patina_reward = String(preset.get("patina_reward", "BRONZE STEAM PATINA"))
	_accent_color = preset.get("accent", Color("#D95232")) as Color
	_secondary_color = preset.get("secondary", Color("#F2B138")) as Color
	_boss_height_m = float(payload.get("height_m", preset.get("height_m", 12.0)))
	_halo_base_y = float(preset.get("halo_y", _boss_height_m + 0.6))

	var raw_pos: Variant = payload.get("position", null)
	if typeof(raw_pos) == TYPE_ARRAY and (raw_pos as Array).size() >= 3:
		var pa := raw_pos as Array
		_boss_position = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	else:
		_boss_position = preset.get("position", Vector3(0.0, 0.0, 8.0)) as Vector3

	var prev_hp: int = _hp
	var was_staggered: bool = _is_staggered
	_boss_active = true
	_max_hp = maxi(1, int(payload.get("max_hp", BOSS_BASE_HP)))
	_hp = clampi(net_hp, 0, _max_hp)
	_max_poise = maxi(1, int(payload.get("max_poise", BOSS_MAX_POISE)))
	_poise = clampi(int(payload.get("poise", _max_poise)), 0, _max_poise)
	_coop_chain_count = maxi(0, int(payload.get("coop_chain_count", 0)))
	_defeated_count = maxi(_defeated_count, int(payload.get("defeated_count", _defeated_count)))
	_reward_xp = maxi(1, int(payload.get("reward_xp", BOSS_REWARD_XP)))
	_last_attacker_id = String(payload.get("last_attacker_id", _last_attacker_id))
	_victory_banner_timer = 0.0

	if needs_rig_spawn:
		_defeat_emitted_boss_id = ""
		_broken_emitted_keys.clear()
		_slam_phase = SlamPhase.IDLE
		_slam_phase_timer = SHOCKWAVE_IDLE_S
		_slam_hit_delivered = false
		_wp_break_anim_timer = 0.0
		_init_weakpoints_from_preset(preset)

	# Sync weakpoints & community milestone from authoritative room payload
	var newly_broken_wps: Array[Dictionary] = _sync_weakpoints_from_network(payload.get("weakpoints", null))
	_sync_milestone_from_network(payload.get("community_milestone", null))

	var net_staggered: bool = bool(payload.get("staggered", false))
	var net_stagger_rem: float = maxf(0.0, float(payload.get("stagger_remaining_s", 0.0)))
	if net_staggered:
		if not was_staggered:
			_enter_staggered(net_stagger_rem if net_stagger_rem > 0.05 else BOSS_STAGGER_DURATION_S, not newly_broken_wps.is_empty())
		else:
			_stagger_remaining_s = maxf(net_stagger_rem, 0.1)
	elif was_staggered:
		_exit_staggered()

	var raw_contrib: Variant = payload.get("contributors", null)
	if typeof(raw_contrib) == TYPE_DICTIONARY:
		_contributors.clear()
		var cdict := raw_contrib as Dictionary
		var added: int = 0
		for k in cdict.keys():
			if added >= BOSS_MAX_CONTRIBUTORS:
				break
			_contributors[String(k).left(32)] = maxi(0, int(cdict[k]))
			added += 1

	if needs_rig_spawn:
		_mount_boss_rig(_glb_path)
		_boss_anchor.position = _boss_position
		_boss_anchor.rotation = Vector3.ZERO
		_boss_anchor.visible = true
		_bind_weakpoint_meshes()
		_configure_vfx_colors()
		_set_vfx_visible(true)
		_set_telegraph_visible(false)
		_play_kaiju_anim("Stagger_Reeling" if _is_staggered else "Idle_Loom", 0.0, true)
		boss_spawned.emit(get_boss_hud_state())
	else:
		_boss_anchor.position = _boss_position
		_boss_anchor.visible = true
		if _hp < prev_hp:
			var hit_info: Dictionary = state.get("last_hit", {}) if typeof(state.get("last_hit", null)) == TYPE_DICTIONARY else {}
			var hit_ch: String = String(hit_info.get("channel", _boss_channel))
			var hit_chain: bool = bool(hit_info.get("coop_chain_triggered", false))
			var hit_stag: bool = bool(hit_info.get("stagger_triggered", false))
			_play_boss_hit_reaction(hit_ch, hit_chain, hit_stag or not newly_broken_wps.is_empty())

	_refresh_weakpoint_materials()
	_update_weakpoint_reticle(0.0)
	_refresh_hud()

	for wp_broken_info in newly_broken_wps:
		boss_weakpoint_broken.emit(wp_broken_info, get_boss_hud_state())

	boss_state_changed.emit(get_boss_hud_state())


func apply_network_weakpoint_broken(event: Dictionary) -> void:
	if event.is_empty():
		return
	_ensure_scene_rig_and_vfx()
	_ensure_hud_built()

	var ev_bid: String = String(event.get("boss_id", _boss_id))
	var wp_id: String = String(event.get("weakpoint_id", event.get("id", ""))).strip_edges().to_lower()
	if wp_id.is_empty():
		return

	# Sync full weakpoints array & milestone first if bundled in the event
	_sync_weakpoints_from_network(event.get("weakpoints", null), false)
	_sync_milestone_from_network(event.get("community_milestone", null))

	var dedup_key := "%s:%s" % [ev_bid, wp_id]
	var already_emitted: bool = _broken_emitted_keys.has(dedup_key)

	var matched_wp: Dictionary = {}
	for wp in _weakpoints:
		if String(wp.get("id", "")).to_lower() == wp_id:
			wp["hp"] = 0
			wp["broken"] = true
			_apply_weakpoint_broken_visual(wp)
			_refresh_single_weakpoint_world_pos(wp)
			matched_wp = wp
			break

	if bool(event.get("stagger_triggered", false)) and _boss_active and _hp > 0:
		var dur: float = maxf(0.5, float(event.get("stagger_duration_s", BOSS_STAGGER_DURATION_S)))
		_poise = 0
		if not _is_staggered:
			_enter_staggered(dur, true)
		else:
			_stagger_remaining_s = maxf(_stagger_remaining_s, dur)

	if not already_emitted:
		_broken_emitted_keys[dedup_key] = true
		_play_kaiju_anim("Weakpoint_Break", 0.06, true)
		_wp_break_anim_timer = WEAKPOINT_BREAK_ANIM_HOLD_S
		_play_boss_hit_reaction(_boss_channel, false, true)
		_selected_weakpoint_id = ""
		get_active_weakpoint_id()
		_refresh_weakpoint_materials()
		_update_weakpoint_reticle(0.0)
		_refresh_hud()

		var wp_info := {
			"boss_id": ev_bid,
			"city_id": String(event.get("city_id", _city_id)),
			"display_name": String(event.get("display_name", _display_name)),
			"weakpoint_id": wp_id,
			"id": wp_id,
			"label": String(event.get("weakpoint_label", matched_wp.get("label", wp_id.capitalize()))),
			"short_label": String(matched_wp.get("short_label", wp_id.to_upper())),
			"mesh_name": String(matched_wp.get("mesh_name", "")),
			"broken_by_name": String(event.get("broken_by_name", "ALLY")),
			"stagger_triggered": bool(event.get("stagger_triggered", false)),
			"stagger_duration_s": float(event.get("stagger_duration_s", BOSS_STAGGER_DURATION_S)),
			"bonus_milestone_credit": int(event.get("bonus_milestone_credit", BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT)),
			"world_pos": matched_wp.get("world_pos", _boss_position + Vector3(0.0, 6.5, 0.0)),
		}
		boss_weakpoint_broken.emit(wp_info, get_boss_hud_state())
		boss_state_changed.emit(get_boss_hud_state())
	else:
		_refresh_hud()


func apply_network_boss_defeated(summary: Dictionary) -> void:
	_ensure_hud_built()
	var bid: String = String(summary.get("boss_id", _boss_id))
	if not bid.is_empty() and bid == _defeat_emitted_boss_id:
		return
	_defeat_emitted_boss_id = bid if not bid.is_empty() else ("defeated_%d" % _defeated_count)

	_boss_active = false
	_hp = 0
	_is_staggered = false
	_stagger_remaining_s = 0.0
	_slam_phase = SlamPhase.IDLE
	_defeated_count = maxi(_defeated_count + 1, int(summary.get("defeated_count", _defeated_count + 1)))
	_sync_milestone_from_network(summary.get("community_milestone", null))
	_community_milestone["raids_cleared"] = maxi(int(_community_milestone.get("raids_cleared", 0)), _defeated_count)

	var norm_summary: Dictionary = {
		"boss_id": bid,
		"city_id": String(summary.get("city_id", _city_id)),
		"species_id": String(summary.get("species_id", _species_id)),
		"display_name": String(summary.get("display_name", _display_name)),
		"material_family": String(summary.get("material_family", _material_family)),
		"patina_reward": String(summary.get("patina_reward", _patina_reward)),
		"defeated_by_name": String(summary.get("defeated_by_name", _last_attacker_id)),
		"defeated_count": _defeated_count,
		"reward_xp": maxi(1, int(summary.get("reward_xp", BOSS_REWARD_XP))),
		"coop_chain_count": maxi(_coop_chain_count, int(summary.get("coop_chain_count", _coop_chain_count))),
		"weakpoints": get_weakpoints(),
		"community_milestone": _community_milestone.duplicate(true),
		"contributors": summary.get("contributors", _contributors.duplicate(true)),
		"top_contributors": summary.get("top_contributors", _get_sorted_contributors(8)),
	}
	_last_victory_summary = norm_summary.duplicate(true)
	_victory_banner_timer = VICTORY_BANNER_DURATION_S

	_set_telegraph_visible(false)
	_set_vfx_visible(false)
	if _boss_anchor != null and is_instance_valid(_boss_anchor):
		_boss_anchor.visible = false
	_free_boss_rig()

	_refresh_hud()
	boss_defeated.emit(norm_summary)


func request_raid_group_photo() -> void:
	raid_group_photo_requested.emit()


func get_last_victory_summary() -> Dictionary:
	return _last_victory_summary.duplicate(true)


func despawn_boss() -> void:
	_boss_active = false
	_hp = 0
	_is_staggered = false
	_stagger_remaining_s = 0.0
	_stagger_slump_blend = 0.0
	_hit_flash_timer = 0.0
	_wp_break_anim_timer = 0.0
	_slam_phase = SlamPhase.IDLE
	_slam_phase_timer = SHOCKWAVE_IDLE_S
	_slam_hit_delivered = false
	_shockwave_burst_timer = 0.0
	_victory_banner_timer = 0.0
	_contributors.clear()
	_weakpoints.clear()
	_selected_weakpoint_id = ""
	_broken_emitted_keys.clear()
	_coop_chain_count = 0
	_last_attacker_id = ""
	_last_hit_clock_s = -999.0
	_current_anim_name = ""

	_set_telegraph_visible(false)
	_set_vfx_visible(false)
	if _boss_anchor != null and is_instance_valid(_boss_anchor):
		_boss_anchor.visible = false
	_free_boss_rig()
	_refresh_hud()


func is_boss_active() -> bool:
	return _boss_active


func get_boss_world_position() -> Vector3:
	return _boss_position


func get_boss_rig() -> Node3D:
	return _boss_rig


func get_boss_animation_player() -> AnimationPlayer:
	return _boss_anim_player


func get_current_animation() -> String:
	return _current_anim_name


func get_available_animations() -> PackedStringArray:
	if _boss_anim_player != null and is_instance_valid(_boss_anim_player):
		return _boss_anim_player.get_animation_list()
	return PackedStringArray()


func get_boss_bounds() -> AABB:
	if _boss_rig == null or not is_instance_valid(_boss_rig):
		return AABB()
	var merged := AABB()
	var has_any := false
	for mi in _boss_body_meshes:
		if mi == null or not is_instance_valid(mi) or mi.mesh == null:
			continue
		var lb: AABB = mi.mesh.get_aabb()
		var xf: Transform3D = _boss_rig.transform.affine_inverse() * mi.transform
		if mi.is_inside_tree() and _boss_rig.is_inside_tree():
			xf = _boss_rig.global_transform.affine_inverse() * mi.global_transform
		var tb := _transform_aabb(xf, lb)
		if not has_any:
			merged = tb
			has_any = true
		else:
			merged = merged.merge(tb)
	return merged


func get_boss_height_m() -> float:
	var b := get_boss_bounds()
	if b.size.y > 0.5:
		return b.size.y
	return _boss_height_m


func get_opponent_node() -> Node3D:
	return _boss_anchor if _boss_active else null


func is_telegraphing_attack() -> bool:
	return _boss_active and not _is_staggered and _slam_phase == SlamPhase.TELEGRAPH


func is_in_perfect_dodge_window() -> bool:
	return (
		_boss_active
		and not _is_staggered
		and _slam_phase == SlamPhase.TELEGRAPH
		and _slam_phase_timer <= PERFECT_DODGE_WINDOW_S
	)


func get_victory_panel() -> Control:
	return _victory_panel


func get_group_photo_button() -> Button:
	return _victory_photo_btn


func get_weakpoint_chip_buttons() -> Array[WeakpointChipButton]:
	return _weakpoint_chips


func get_hud_panel_rect(viewport_size: Vector2 = Vector2.ZERO) -> Rect2:
	var vp_w: float = viewport_size.x
	if vp_w <= 0.0:
		vp_w = 1280.0
		if is_inside_tree() and get_viewport() != null:
			var live_sz := get_viewport().get_visible_rect().size
			if live_sz.x > 64.0 and live_sz.y > 64.0:
				vp_w = live_sz.x
	var panel_w: float = minf(HUD_PANEL_WIDTH, vp_w - 32.0)
	var x0: float = (vp_w - panel_w) * 0.5
	return Rect2(Vector2(x0, HUD_PANEL_TOP_Y), Vector2(panel_w, HUD_PANEL_BOTTOM_Y - HUD_PANEL_TOP_Y))


func get_boss_hud_state() -> Dictionary:
	var panel_rect := get_hud_panel_rect()
	return {
		"active": _boss_active,
		"boss_id": _boss_id,
		"city_id": _city_id,
		"species_id": _species_id,
		"glb_path": _glb_path,
		"display_name": _display_name,
		"material_family": _material_family,
		"channel": _boss_channel,
		"height_m": snappedf(get_boss_height_m(), 0.05),
		"position": [_boss_position.x, _boss_position.y, _boss_position.z],
		"scale_multiplier": BOSS_SCALE_MULTIPLIER,
		"hp": _hp,
		"max_hp": _max_hp,
		"poise": _poise,
		"max_poise": _max_poise,
		"staggered": _is_staggered,
		"stagger_remaining_s": snappedf(_stagger_remaining_s, 0.01),
		"weakpoints": get_weakpoints(),
		"active_weakpoint_id": get_active_weakpoint_id(),
		"allies_on_field": _allies_on_field_count,
		"community_milestone": _community_milestone.duplicate(true),
		"coop_chain_count": _coop_chain_count,
		"defeated_count": _defeated_count,
		"reward_xp": _reward_xp,
		"patina_reward": _patina_reward,
		"contributors": _contributors.duplicate(true),
		"top_contributors": _get_sorted_contributors(8),
		"current_animation": _current_anim_name,
		"telegraphing": is_telegraphing_attack(),
		"perfect_dodge_window": is_in_perfect_dodge_window(),
		"victory_banner_visible": _victory_banner_timer > 0.0,
		"hud_panel_rect": panel_rect,
		"hud_top_y": HUD_PANEL_TOP_Y,
		"hud_bottom_y": HUD_PANEL_BOTTOM_Y,
	}


# -----------------------------------------------------------------------------
# Deterministic Combat & Visual Stepper (3.5 s Shockwave Cycle + Stagger + Halo)
# -----------------------------------------------------------------------------

func step_combat(dt: float, player_controller: Node = null) -> void:
	if dt <= 0.0:
		return
	var clamped_dt: float = minf(dt, 0.25)
	_raid_clock_s += clamped_dt

	# Victory overlay decay timer
	if _victory_banner_timer > 0.0:
		_victory_banner_timer = maxf(0.0, _victory_banner_timer - clamped_dt)
		if _victory_banner_timer <= 0.0 and _victory_panel != null:
			_victory_panel.visible = false

	if not _boss_active:
		return

	# Expire Co-Op Chain counter cleanly if > 3.0 s elapsed since last hit
	if _coop_chain_count > 0 and _last_hit_clock_s >= 0.0 and (_raid_clock_s - _last_hit_clock_s) > COOP_CHAIN_WINDOW_S:
		_coop_chain_count = 0
		_refresh_hud()

	# Decay hit emissive flash on Kaiju armor
	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(0.0, _hit_flash_timer - clamped_dt)
		_apply_hit_flash_blend(_hit_flash_timer / 0.22)

	# Transition cleanly out of Weakpoint_Break once its dramatic impact hold completes
	if _wp_break_anim_timer > 0.0:
		_wp_break_anim_timer = maxf(0.0, _wp_break_anim_timer - clamped_dt)
		if _wp_break_anim_timer <= 0.0:
			_play_kaiju_anim("Stagger_Reeling" if _is_staggered else "Idle_Loom", 0.18, false)

	# 1. Step Stagger window (4.5 s Break Stagger -> 2x damage!)
	if _is_staggered:
		_stagger_remaining_s = maxf(0.0, _stagger_remaining_s - clamped_dt)
		_stagger_slump_blend = minf(1.0, _stagger_slump_blend + clamped_dt * 5.0)
		_update_boss_rig_pose(clamped_dt, player_controller)
		_animate_resonance_halo(clamped_dt)
		_update_weakpoint_reticle(clamped_dt)
		_refresh_hud()
		if _stagger_remaining_s <= 0.0:
			_exit_staggered()
		return

	# Recover smoothly from previous stagger slump
	if _stagger_slump_blend > 0.0:
		_stagger_slump_blend = maxf(0.0, _stagger_slump_blend - clamped_dt * 4.5)

	# 2. Step 3.5 s Telegraphed Shockwave Slam Cycle
	_slam_phase_timer = maxf(0.0, _slam_phase_timer - clamped_dt)
	match _slam_phase:
		SlamPhase.IDLE:
			if _slam_phase_timer <= 0.0:
				_begin_shockwave_telegraph(player_controller)
		SlamPhase.TELEGRAPH:
			var prog: float = clampf(1.0 - (_slam_phase_timer / SHOCKWAVE_TELEGRAPH_S), 0.0, 1.0)
			_update_telegraph_visual(prog)
			if _slam_phase_timer <= 0.0:
				_execute_shockwave_slam(player_controller)
		SlamPhase.EXECUTE:
			if not _slam_hit_delivered:
				_slam_hit_delivered = true
				_deliver_shockwave_damage(player_controller)
			if _slam_phase_timer <= 0.0:
				_slam_phase = SlamPhase.IDLE
				_slam_phase_timer = SHOCKWAVE_IDLE_S
				if _wp_break_anim_timer <= 0.0:
					_play_kaiju_anim("Idle_Loom", 0.22, false)

	# 3. Step Shockwave expanding burst ring + Floating Resonance Halo + Weakpoint Reticle + Rig Pose
	if _shockwave_burst_timer > 0.0:
		_shockwave_burst_timer = maxf(0.0, _shockwave_burst_timer - clamped_dt)
		_update_shockwave_burst_visual()

	_update_boss_rig_pose(clamped_dt, player_controller)
	_animate_resonance_halo(clamped_dt)
	_update_weakpoint_reticle(clamped_dt)


func _begin_shockwave_telegraph(player_controller: Node) -> void:
	_slam_phase = SlamPhase.TELEGRAPH
	_slam_phase_timer = SHOCKWAVE_TELEGRAPH_S
	_slam_hit_delivered = false
	_set_telegraph_visible(true)
	_update_telegraph_visual(0.04)

	if _wp_break_anim_timer <= 0.0:
		_play_kaiju_anim("Telegraph_Slam", 0.14, true)
	_trigger_hit_flash(_accent_color, 0.18)

	var pctrl := player_controller if player_controller != null else _player_controller
	if pctrl != null and is_instance_valid(pctrl) and pctrl.has_method("notify_rival_attack_incoming"):
		pctrl.call("notify_rival_attack_incoming", _boss_position, SHOCKWAVE_RADIUS_M, SHOCKWAVE_TELEGRAPH_S)

	boss_telegraph_started.emit(_boss_position, SHOCKWAVE_RADIUS_M, SHOCKWAVE_TELEGRAPH_S, _boss_channel)


func _execute_shockwave_slam(player_controller: Node) -> void:
	_slam_phase = SlamPhase.EXECUTE
	_slam_phase_timer = SHOCKWAVE_EXECUTE_S
	_set_telegraph_visible(false)
	_shockwave_burst_timer = 0.48
	if _telegraph_burst_mi != null:
		_telegraph_burst_mi.visible = true
		_update_shockwave_burst_visual()

	if _wp_break_anim_timer <= 0.0:
		_play_kaiju_anim("Shockwave_Roar", 0.08, true)

	boss_shockwave_executed.emit(
		_boss_position,
		SHOCKWAVE_RADIUS_M,
		SHOCKWAVE_DAMAGE_COH,
		SHOCKWAVE_DAMAGE_POISE,
		_boss_channel
	)
	_deliver_shockwave_damage(player_controller)
	_slam_hit_delivered = true


func _deliver_shockwave_damage(player_controller: Node) -> void:
	var pctrl := player_controller if player_controller != null else _player_controller
	if pctrl == null or not is_instance_valid(pctrl) or not pctrl.has_method("take_damage"):
		return
	var ppos: Vector3 = Vector3.ZERO
	if pctrl is Node3D:
		ppos = (pctrl as Node3D).global_position
	elif pctrl.has_method("get_player_position"):
		ppos = pctrl.call("get_player_position") as Vector3
	else:
		return
	var flat_dist: float = Vector2(ppos.x - _boss_position.x, ppos.z - _boss_position.z).length()
	if flat_dist <= SHOCKWAVE_RADIUS_M:
		var kb := Vector3(ppos.x - _boss_position.x, 0.0, ppos.z - _boss_position.z)
		kb = kb.normalized() if kb.length_squared() > 0.01 else Vector3(0.0, 0.0, 1.0)
		pctrl.call("take_damage", SHOCKWAVE_DAMAGE_COH, SHOCKWAVE_DAMAGE_POISE, kb * 7.5)


func _enter_staggered(duration_s: float, from_weakpoint_break: bool = false) -> void:
	_is_staggered = true
	_stagger_remaining_s = maxf(0.5, duration_s)
	_slam_phase = SlamPhase.IDLE
	_slam_phase_timer = SHOCKWAVE_IDLE_S
	_set_telegraph_visible(false)
	if not from_weakpoint_break:
		_play_kaiju_anim("Stagger_Reeling", 0.14, true)
	_trigger_hit_flash(UIKit.POISE_AMBER, 0.22)
	_configure_vfx_colors()
	_refresh_hud()
	boss_staggered.emit(get_boss_hud_state())


func _exit_staggered() -> void:
	_is_staggered = false
	_stagger_remaining_s = 0.0
	_poise = _max_poise
	_slam_phase = SlamPhase.IDLE
	_slam_phase_timer = SHOCKWAVE_IDLE_S
	if _wp_break_anim_timer <= 0.0:
		_play_kaiju_anim("Idle_Loom", 0.24, true)
	_configure_vfx_colors()
	_refresh_hud()
	boss_state_changed.emit(get_boss_hud_state())


func _complete_local_defeat(final_attacker: String) -> void:
	var summary := {
		"boss_id": _boss_id,
		"city_id": _city_id,
		"species_id": _species_id,
		"display_name": _display_name,
		"material_family": _material_family,
		"patina_reward": _patina_reward,
		"defeated_by_name": final_attacker,
		"defeated_count": _defeated_count + 1,
		"reward_xp": _reward_xp,
		"coop_chain_count": _coop_chain_count,
		"weakpoints": get_weakpoints(),
		"community_milestone": _community_milestone.duplicate(true),
		"contributors": _contributors.duplicate(true),
		"top_contributors": _get_sorted_contributors(8),
	}
	apply_network_boss_defeated(summary)


func _record_contributor_damage(callsign: String, dmg: int) -> void:
	if _contributors.has(callsign):
		_contributors[callsign] = int(_contributors[callsign]) + dmg
		return
	if _contributors.size() < BOSS_MAX_CONTRIBUTORS:
		_contributors[callsign] = dmg
		return
	var min_key: String = ""
	var min_val: int = 2147483647
	for k in _contributors.keys():
		var v: int = int(_contributors[k])
		if v < min_val:
			min_val = v
			min_key = String(k)
	if not min_key.is_empty() and dmg > min_val:
		_contributors.erase(min_key)
		_contributors[callsign] = dmg


func _get_sorted_contributors(limit: int = 8) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for k in _contributors.keys():
		items.append({"callsign": String(k), "damage": int(_contributors[k])})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da: int = int(a.get("damage", 0))
		var db: int = int(b.get("damage", 0))
		if da != db:
			return da > db
		return String(a.get("callsign", "")) < String(b.get("callsign", ""))
	)
	if items.size() > limit:
		items.resize(limit)
	return items


func _is_room_connected() -> bool:
	return (
		_room_sync_client != null
		and is_instance_valid(_room_sync_client)
		and _room_sync_client.has_method("is_connected_to_room")
		and bool(_room_sync_client.call("is_connected_to_room"))
	)


func _send_network_boss_damage(
	base_dmg: int,
	clamped_poise: int,
	clean_ch: String,
	city_id: String,
	wp_id: String
) -> void:
	if _room_sync_client == null or not is_instance_valid(_room_sync_client):
		return
	if not _room_sync_client.has_method("send_boss_damage"):
		return
	var accepts_weakpoint := false
	for m in _room_sync_client.get_method_list():
		if String(m.get("name", "")) == "send_boss_damage":
			var args: Array = m.get("args", [])
			if args.size() >= 5:
				accepts_weakpoint = true
			break
	if accepts_weakpoint:
		_room_sync_client.call("send_boss_damage", base_dmg, clamped_poise, clean_ch, city_id, wp_id)
	else:
		_room_sync_client.call("send_boss_damage", base_dmg, clamped_poise, clean_ch, city_id)


# -----------------------------------------------------------------------------
# Weakpoints Initialization, Mesh Binding & Network Synchronization
# -----------------------------------------------------------------------------

func _init_weakpoints_from_preset(preset: Dictionary) -> void:
	_weakpoints.clear()
	_selected_weakpoint_id = ""
	var raw_wps: Variant = preset.get("weakpoints", [])
	var scale_ratio: float = maxf(1.0, float(_max_hp) / float(BOSS_BASE_HP))
	if typeof(raw_wps) == TYPE_ARRAY:
		for item in (raw_wps as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var spec := item as Dictionary
			var base_wp_hp: int = maxi(120, int(spec.get("max_hp", WEAKPOINT_DEFAULT_MAX_HP)))
			var scaled_hp: int = int(round(float(base_wp_hp) * scale_ratio))
			var wp_id := String(spec.get("id", "weakpoint"))
			var wp_label := String(spec.get("label", wp_id.capitalize()))
			var wp_short := String(spec.get("short_label", wp_id.replace("_", " ").to_upper()))
			_weakpoints.append({
				"id": wp_id,
				"label": wp_label,
				"short_label": wp_short,
				"mesh_name": String(spec.get("mesh_name", "")),
				"hp": scaled_hp,
				"max_hp": scaled_hp,
				"broken": false,
				"world_pos": _boss_position + Vector3(0.0, 6.5, 0.0),
				"mesh_node": null,
			})
	if not _weakpoints.is_empty():
		_selected_weakpoint_id = String(_weakpoints[0]["id"])


func _sync_weakpoints_from_network(raw_wps: Variant, emit_transitions: bool = true) -> Array[Dictionary]:
	var newly_broken: Array[Dictionary] = []
	if typeof(raw_wps) != TYPE_ARRAY:
		return newly_broken
	for item in (raw_wps as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var nwp := item as Dictionary
		var wp_id := String(nwp.get("id", "")).strip_edges().to_lower()
		if wp_id.is_empty():
			continue
		for wp in _weakpoints:
			if String(wp.get("id", "")).to_lower() == wp_id:
				var was_broken: bool = bool(wp.get("broken", false))
				var now_broken: bool = bool(nwp.get("broken", false))
				wp["max_hp"] = maxi(1, int(nwp.get("max_hp", wp.get("max_hp", WEAKPOINT_DEFAULT_MAX_HP))))
				wp["hp"] = clampi(int(nwp.get("hp", wp.get("hp", 0))), 0, int(wp["max_hp"]))
				if nwp.has("label") and not String(nwp["label"]).is_empty():
					wp["label"] = String(nwp["label"])
				wp["broken"] = now_broken
				if now_broken and not was_broken:
					_apply_weakpoint_broken_visual(wp)
					_refresh_single_weakpoint_world_pos(wp)
					var dedup_key := "%s:%s" % [_boss_id, wp_id]
					if emit_transitions and not _broken_emitted_keys.has(dedup_key):
						_broken_emitted_keys[dedup_key] = true
						_play_kaiju_anim("Weakpoint_Break", 0.06, true)
						_wp_break_anim_timer = WEAKPOINT_BREAK_ANIM_HOLD_S
						newly_broken.append({
							"boss_id": _boss_id,
							"city_id": _city_id,
							"display_name": _display_name,
							"weakpoint_id": wp_id,
							"id": wp_id,
							"label": String(wp["label"]),
							"short_label": String(wp.get("short_label", wp_id.to_upper())),
							"mesh_name": String(wp.get("mesh_name", "")),
							"broken_by_name": _last_attacker_id if not _last_attacker_id.is_empty() else "ALLY",
							"stagger_triggered": _is_staggered,
							"stagger_duration_s": _stagger_remaining_s,
							"bonus_milestone_credit": BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT,
							"world_pos": wp.get("world_pos", _boss_position + Vector3(0.0, 6.5, 0.0)),
						})
				break
	# Ensure active target shifts away from any newly broken weakpoint
	get_active_weakpoint_id()
	return newly_broken


func _sync_milestone_from_network(raw_ms: Variant) -> void:
	if typeof(raw_ms) != TYPE_DICTIONARY:
		return
	var ms := raw_ms as Dictionary
	if ms.has("total_damage"):
		_community_milestone["total_damage"] = maxi(int(_community_milestone.get("total_damage", 0)), int(ms["total_damage"]))
	if ms.has("weakpoints_broken"):
		_community_milestone["weakpoints_broken"] = maxi(int(_community_milestone.get("weakpoints_broken", 0)), int(ms["weakpoints_broken"]))
	if ms.has("raids_cleared"):
		_community_milestone["raids_cleared"] = maxi(int(_community_milestone.get("raids_cleared", 0)), int(ms["raids_cleared"]))
	if ms.has("allies_count"):
		var n_allies := maxi(1, int(ms["allies_count"]))
		_community_milestone["allies_count"] = maxi(int(_community_milestone.get("allies_count", 1)), n_allies)
		_allies_on_field_count = maxi(_allies_on_field_count, n_allies)


func _bind_weakpoint_meshes() -> void:
	_weakpoint_mats.clear()
	if _boss_rig == null or not is_instance_valid(_boss_rig):
		return
	for wp in _weakpoints:
		var mname: String = String(wp.get("mesh_name", ""))
		var found: MeshInstance3D = null
		if not mname.is_empty():
			var direct := _boss_rig.find_child(mname, true, false)
			if direct is MeshInstance3D:
				found = direct as MeshInstance3D
			else:
				var low_target := mname.to_lower()
				for mi in _boss_body_meshes:
					if mi != null and is_instance_valid(mi) and mi.name.to_lower() == low_target:
						found = mi
						break
		wp["mesh_node"] = found
		if found != null and found.mesh != null:
			var wp_records: Array[Dictionary] = []
			var scount: int = maxi(1, found.mesh.get_surface_count())
			for s_idx in range(scount):
				var base_mat: Material = found.get_active_material(s_idx)
				var inst_mat: StandardMaterial3D
				if base_mat is StandardMaterial3D:
					inst_mat = (base_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				else:
					inst_mat = StandardMaterial3D.new()
					inst_mat.albedo_color = _secondary_color
					inst_mat.metallic = 0.42
					inst_mat.roughness = 0.34
				if inst_mat.metallic > 0.56:
					inst_mat.metallic = 0.44
				found.set_surface_override_material(s_idx, inst_mat)
				wp_records.append({
					"mat": inst_mat,
					"base_albedo": inst_mat.albedo_color,
					"base_rough": inst_mat.roughness,
					"base_metal": inst_mat.metallic,
					"base_emit_on": inst_mat.emission_enabled,
					"base_emit": inst_mat.emission,
					"base_emit_energy": inst_mat.emission_energy_multiplier,
				})
			_weakpoint_mats[String(wp["id"])] = wp_records
			if bool(wp.get("broken", false)):
				_apply_weakpoint_broken_visual(wp)
		_refresh_single_weakpoint_world_pos(wp)
	_refresh_weakpoint_materials()


func _refresh_single_weakpoint_world_pos(wp: Dictionary) -> void:
	var mesh_n: Variant = wp.get("mesh_node", null)
	if mesh_n is MeshInstance3D and is_instance_valid(mesh_n):
		var mi := mesh_n as MeshInstance3D
		if mi.mesh != null:
			var center_local: Vector3 = mi.mesh.get_aabb().get_center()
			if mi.is_inside_tree():
				wp["world_pos"] = mi.global_transform * center_local
			else:
				wp["world_pos"] = _boss_position + center_local
			return
	wp["world_pos"] = _boss_position + Vector3(0.0, _boss_height_m * 0.55, 0.0)


func _refresh_weakpoint_materials() -> void:
	var active_id := get_active_weakpoint_id()
	for wp in _weakpoints:
		var wp_id := String(wp.get("id", ""))
		if not _weakpoint_mats.has(wp_id):
			continue
		var recs: Array = _weakpoint_mats[wp_id]
		for rec in recs:
			var mat := rec.get("mat", null) as StandardMaterial3D
			if mat == null:
				continue
			var base_emit_on: bool = bool(rec.get("base_emit_on", false))
			var base_emit: Color = rec.get("base_emit", Color.BLACK) as Color
			var base_emit_e: float = float(rec.get("base_emit_energy", 0.0))
			if bool(wp.get("broken", false)):
				mat.albedo_color = (rec.get("base_albedo", Color(0.2, 0.2, 0.2)) as Color).darkened(0.72)
				mat.roughness = 0.92
				mat.metallic = 0.16
				mat.emission_enabled = false
				mat.emission_energy_multiplier = 0.0
			elif wp_id == active_id:
				mat.albedo_color = rec.get("base_albedo", mat.albedo_color) as Color
				mat.emission_enabled = true
				mat.emission = base_emit if base_emit_on else (rec.get("base_albedo", _secondary_color) as Color).lerp(UIKit.POISE_AMBER, 0.35)
				mat.emission_energy_multiplier = maxf(base_emit_e * 1.08, 0.26)
			else:
				mat.albedo_color = rec.get("base_albedo", mat.albedo_color) as Color
				mat.emission_enabled = base_emit_on
				mat.emission = base_emit
				mat.emission_energy_multiplier = base_emit_e


func _apply_weakpoint_broken_visual(wp: Dictionary) -> void:
	var wp_id := String(wp.get("id", ""))
	if _weakpoint_mats.has(wp_id):
		var recs: Array = _weakpoint_mats[wp_id]
		for rec in recs:
			var mat := rec.get("mat", null) as StandardMaterial3D
			if mat != null:
				mat.albedo_color = (rec.get("base_albedo", Color(0.2, 0.2, 0.2)) as Color).darkened(0.72)
				mat.roughness = 0.92
				mat.metallic = 0.16
				mat.emission_enabled = false
				mat.emission_energy_multiplier = 0.0
	var mesh_n: Variant = wp.get("mesh_node", null)
	if mesh_n is MeshInstance3D and is_instance_valid(mesh_n):
		var mi := mesh_n as MeshInstance3D
		mi.scale = Vector3(0.86, 0.78, 0.86)


# -----------------------------------------------------------------------------
# Real 12-13 m Sculpted Kaiju GLB Loading & AnimationPlayer Rig Driver
# -----------------------------------------------------------------------------

static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		_set_owner_recursive(child, owner_root)


static func _find_animation_player_recursive(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player_recursive(child)
		if found != null:
			return found
	return null


static func _load_kaiju_packed_scene(glb_path: String) -> PackedScene:
	if _kaiju_packed_cache.has(glb_path):
		return _kaiju_packed_cache[glb_path] as PackedScene

	# 1. Prefer Godot ResourceLoader when `.import` exists (editor / exported .pck)
	if FileAccess.file_exists(glb_path + ".import") and ResourceLoader.exists(glb_path):
		var res := ResourceLoader.load(glb_path)
		if res is PackedScene:
			_kaiju_packed_cache[glb_path] = res as PackedScene
			return res as PackedScene

	# 2. Universal GLTFDocument loader (works seamlessly in --headless, fresh checkouts, & iOS .pck!)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = ERR_FILE_NOT_FOUND
	if FileAccess.file_exists(glb_path):
		var bytes := FileAccess.get_file_as_bytes(glb_path)
		if not bytes.is_empty():
			err = doc.append_from_buffer(bytes, "", state)
	if err != OK:
		var abs_path := ProjectSettings.globalize_path(glb_path)
		if FileAccess.file_exists(abs_path):
			err = doc.append_from_file(abs_path, state)
	if err != OK:
		push_warning("CoopBossController: Failed to load Kaiju GLB at %s (err=%d)" % [glb_path, err])
		return null

	var gen_root := doc.generate_scene(state)
	if gen_root == null:
		return null

	var ap := _find_animation_player_recursive(gen_root)
	if ap != null:
		for loop_name in ["Idle_Loom", "Stagger_Reeling"]:
			if ap.has_animation(loop_name):
				var anim: Animation = ap.get_animation(loop_name)
				if anim != null:
					anim.loop_mode = Animation.LOOP_LINEAR

	_set_owner_recursive(gen_root, gen_root)
	var packed := PackedScene.new()
	var pack_err := packed.pack(gen_root)
	gen_root.free()
	if pack_err != OK:
		return null

	_kaiju_packed_cache[glb_path] = packed
	return packed


func _mount_boss_rig(glb_path: String) -> void:
	_free_boss_rig()
	var packed := _load_kaiju_packed_scene(glb_path)
	if packed == null:
		push_warning("CoopBossController: Unable to instantiate Kaiju GLB %s" % glb_path)
		return
	var inst := packed.instantiate()
	if not (inst is Node3D):
		if inst != null:
			inst.free()
		return
	var rig := inst as Node3D
	rig.name = "KaijuBossRig"
	rig.scale = Vector3.ONE * BOSS_SCALE_MULTIPLIER  # Exact 1.0x native 12-13 m Kaiju scale!
	_boss_anchor.add_child(rig)
	_boss_rig = rig
	_boss_anim_player = _find_animation_player_recursive(_boss_rig)
	if _boss_anim_player != null:
		for loop_name in ["Idle_Loom", "Stagger_Reeling"]:
			if _boss_anim_player.has_animation(loop_name):
				var anim := _boss_anim_player.get_animation(loop_name)
				if anim != null:
					anim.loop_mode = Animation.LOOP_LINEAR

	_boss_body_meshes.clear()
	_boss_body_flash_mats.clear()
	var stack: Array[Node] = [_boss_rig]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				_boss_body_meshes.append(mi)
				if not mi.name.begins_with("Weakpoint_"):
					# Clone per-surface materials via set_surface_override_material (NEVER material_override!)
					# so ALL multi-surface Kaiju paints, brass pressure dials, drink cans, signage & LED VU meters stay 100% vivid!
					var scount: int = maxi(1, mi.mesh.get_surface_count())
					for s_idx in range(scount):
						var base_m := mi.get_active_material(s_idx)
						if base_m is StandardMaterial3D:
							var dup_m := (base_m as StandardMaterial3D).duplicate() as StandardMaterial3D
							if dup_m.metallic > 0.54:
								dup_m.metallic = 0.42
								dup_m.roughness = clampf(dup_m.roughness, 0.24, 0.65)
							mi.set_surface_override_material(s_idx, dup_m)
							_boss_body_flash_mats.append({
								"mat": dup_m,
								"base_emit_on": dup_m.emission_enabled,
								"base_emit": dup_m.emission,
								"base_emit_energy": dup_m.emission_energy_multiplier,
							})
		for child in cur.get_children():
			stack.append(child)

	# Dedicated Hero Front-Key & Rim Lights on the Kaiju so crimson hydrants, Jihanki drink bays,
	# Westminster clockwork & Marshall amp stacks read vibrantly even under dramatic storm skies!
	if _boss_key_light == null or not is_instance_valid(_boss_key_light):
		_boss_key_light = OmniLight3D.new()
		_boss_key_light.name = "KaijuHeroKeyLight"
		_boss_key_light.light_color = Color("#FFF4E2")
		_boss_key_light.light_energy = 5.4
		_boss_key_light.omni_range = 34.0
		_boss_key_light.omni_attenuation = 0.75
		_boss_key_light.position = Vector3(3.2, 8.8, 10.2)
		_boss_anchor.add_child(_boss_key_light)
	if _boss_rim_light == null or not is_instance_valid(_boss_rim_light):
		_boss_rim_light = OmniLight3D.new()
		_boss_rim_light.name = "KaijuHeroRimLight"
		_boss_rim_light.light_color = Color("#C2DCFF")
		_boss_rim_light.light_energy = 3.2
		_boss_rim_light.omni_range = 30.0
		_boss_rim_light.omni_attenuation = 0.85
		_boss_rim_light.position = Vector3(-6.2, 11.0, 7.0)
		_boss_anchor.add_child(_boss_rim_light)
	_boss_key_light.visible = true
	_boss_rim_light.visible = true

	# Crown the Kaiju with the Resonance Halo cleanly above its actual measured GLB height (12.6-13.6 m)
	var measured_h: float = get_boss_height_m()
	if measured_h > 1.0:
		_boss_height_m = measured_h
	_halo_base_y = maxf(_halo_base_y, _boss_height_m + 0.55)
	if _halo_root != null:
		_halo_root.position.y = _halo_base_y


func _free_boss_rig() -> void:
	for mi in _boss_body_meshes:
		if mi != null and is_instance_valid(mi) and mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				mi.set_surface_override_material(s_idx, null)
	for wp in _weakpoints:
		wp["mesh_node"] = null
	_weakpoint_mats.clear()
	_boss_body_meshes.clear()
	_boss_body_flash_mats.clear()
	_boss_anim_player = null
	if _boss_key_light != null and is_instance_valid(_boss_key_light):
		_boss_key_light.visible = false
	if _boss_rim_light != null and is_instance_valid(_boss_rim_light):
		_boss_rim_light.visible = false
	if _boss_rig != null and is_instance_valid(_boss_rig):
		if _boss_rig.get_parent() != null:
			_boss_rig.get_parent().remove_child(_boss_rig)
		_boss_rig.free()
	_boss_rig = null


func _play_kaiju_anim(anim_name: String, blend_s: float = 0.16, force: bool = false) -> void:
	if _boss_anim_player == null or not is_instance_valid(_boss_anim_player):
		return
	if not _boss_anim_player.has_animation(anim_name):
		return
	if not force and _current_anim_name == anim_name and _boss_anim_player.is_playing():
		return
	_current_anim_name = anim_name
	_boss_anim_player.play(anim_name, blend_s)


func _trigger_hit_flash(col: Color, duration_s: float = 0.22) -> void:
	_hit_flash_color = col
	_hit_flash_timer = maxf(_hit_flash_timer, duration_s)
	_apply_hit_flash_blend(1.0)


func _apply_hit_flash_blend(intensity_01: float) -> void:
	var k: float = clampf(intensity_01, 0.0, 1.0)
	for rec in _boss_body_flash_mats:
		var mat := rec.get("mat", null) as StandardMaterial3D
		if mat == null:
			continue
		if k > 0.02:
			mat.emission_enabled = true
			mat.emission = (rec.get("base_emit", Color.BLACK) as Color).lerp(_hit_flash_color, k * 0.65)
			mat.emission_energy_multiplier = maxf(float(rec.get("base_emit_energy", 0.0)), k * 0.85)
		else:
			mat.emission_enabled = bool(rec.get("base_emit_on", false))
			mat.emission = rec.get("base_emit", Color.BLACK) as Color
			mat.emission_energy_multiplier = float(rec.get("base_emit_energy", 0.0))
			mat.emission_energy_multiplier = 0.0


func _play_boss_hit_reaction(channel: String, coop_chain: bool, stagger_hit: bool) -> void:
	var flash_col: Color = _accent_color
	match channel:
		"Electric":
			flash_col = Color("#38BDF8")
		"Thermal":
			flash_col = Color("#FB923C")
		"Fluid":
			flash_col = Color("#22D3EE")
		"Optical":
			flash_col = Color("#E879F9")
		"Acoustic":
			flash_col = Color("#32C88E")
		_:
			flash_col = UIKit.POISE_AMBER
	if stagger_hit:
		flash_col = UIKit.SHATTER_CRIMSON.lerp(UIKit.POISE_AMBER, 0.45)
	elif coop_chain:
		flash_col = Color("#7DD3FC")
	_trigger_hit_flash(flash_col, 0.24 if stagger_hit else 0.16)


func _update_boss_rig_pose(dt: float, player_controller: Node = null) -> void:
	if _boss_rig == null or not is_instance_valid(_boss_rig):
		return
	if _is_staggered:
		var wobble: float = sin(_raid_clock_s * 5.2) * 0.032
		_boss_rig.rotation.x = lerpf(0.0, 0.14, _stagger_slump_blend) + wobble
		_boss_rig.rotation.z = lerpf(0.0, 0.08, _stagger_slump_blend) - wobble * 0.65
		_boss_rig.position.y = lerpf(0.0, -0.35, _stagger_slump_blend)
	else:
		_boss_rig.rotation.x = lerpf(_boss_rig.rotation.x, 0.0, clampf(dt * 7.0, 0.0, 1.0))
		_boss_rig.rotation.z = lerpf(_boss_rig.rotation.z, 0.0, clampf(dt * 7.0, 0.0, 1.0))
		_boss_rig.position.y = lerpf(_boss_rig.position.y, 0.0, clampf(dt * 7.0, 0.0, 1.0))
		var pctrl := player_controller if player_controller != null else _player_controller
		if pctrl is Node3D and is_instance_valid(pctrl):
			var ppos: Vector3 = (pctrl as Node3D).global_position
			var to_p := Vector2(ppos.x - _boss_position.x, ppos.z - _boss_position.z)
			if to_p.length_squared() > 0.25:
				var target_yaw: float = atan2(to_p.x, to_p.y)
				_boss_anchor.rotation.y = lerp_angle(_boss_anchor.rotation.y, target_yaw, clampf(dt * 2.2, 0.0, 1.0))


static func _transform_aabb(xf: Transform3D, box: AABB) -> AABB:
	var p0: Vector3 = box.position
	var sz: Vector3 = box.size
	var corners: Array[Vector3] = [
		p0,
		p0 + Vector3(sz.x, 0.0, 0.0),
		p0 + Vector3(0.0, sz.y, 0.0),
		p0 + Vector3(0.0, 0.0, sz.z),
		p0 + Vector3(sz.x, sz.y, 0.0),
		p0 + Vector3(sz.x, 0.0, sz.z),
		p0 + Vector3(0.0, sz.y, sz.z),
		p0 + sz,
	]
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	for c in corners:
		var tc: Vector3 = xf * c
		mn = Vector3(minf(mn.x, tc.x), minf(mn.y, tc.y), minf(mn.z, tc.z))
		mx = Vector3(maxf(mx.x, tc.x), maxf(mx.y, tc.y), maxf(mx.z, tc.z))
	return AABB(mn, mx - mn)


# -----------------------------------------------------------------------------
# Procedural ArrayMesh Kaiju VFX: Grounded Contact Shadow, Crowning Resonance Halo,
# 9.5 m Ground Telegraph Circle & 3D Weakpoint Lock-On Reticle (ZERO Raw Primitives!)
# -----------------------------------------------------------------------------

static func _build_annulus_array_mesh(
	inner_radius: float,
	outer_radius: float,
	segments: int = 44,
	band_height: float = 0.0
) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var indices := PackedInt32Array()

	var step: float = TAU / float(segments)
	for i in range(segments + 1):
		var a: float = float(i) * step
		var ca: float = cos(a)
		var sa: float = sin(a)
		verts.append(Vector3(ca * inner_radius, band_height * 0.5, sa * inner_radius))
		norms.append(Vector3.UP)
		verts.append(Vector3(ca * outer_radius, -band_height * 0.5, sa * outer_radius))
		norms.append(Vector3.UP)

	for i in range(segments):
		var b: int = i * 2
		indices.append(b)
		indices.append(b + 1)
		indices.append(b + 2)
		indices.append(b + 2)
		indices.append(b + 1)
		indices.append(b + 3)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = indices

	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


static func _build_segmented_sigil_ring_mesh(
	inner_radius: float,
	outer_radius: float,
	arc_count: int = 8,
	segs_per_arc: int = 6
) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var indices := PackedInt32Array()
	var sector: float = TAU / float(arc_count)
	var arc_span: float = sector * 0.62

	for k in range(arc_count):
		var start_a: float = float(k) * sector
		var base_v: int = verts.size()
		for j in range(segs_per_arc + 1):
			var t: float = float(j) / float(segs_per_arc)
			var a: float = start_a + t * arc_span
			var ca: float = cos(a)
			var sa: float = sin(a)
			verts.append(Vector3(ca * inner_radius, 0.0, sa * inner_radius))
			norms.append(Vector3.UP)
			verts.append(Vector3(ca * outer_radius, 0.0, sa * outer_radius))
			norms.append(Vector3.UP)
		for j in range(segs_per_arc):
			var b: int = base_v + j * 2
			indices.append(b)
			indices.append(b + 1)
			indices.append(b + 2)
			indices.append(b + 2)
			indices.append(b + 1)
			indices.append(b + 3)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = indices

	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


static func _build_contact_shadow_disc_mesh(radius_m: float = 4.6, segments: int = 36) -> ArrayMesh:
	## Radial soft-edge translucent contact shadow disc (pure ArrayMesh, ZERO raw primitives!).
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var indices := PackedInt32Array()

	var rings: Array[Array] = [
		[0.0, 0.62],
		[radius_m * 0.56, 0.44],
		[radius_m * 0.84, 0.18],
		[radius_m, 0.0],
	]

	# Center vertex (index 0)
	verts.append(Vector3.ZERO)
	norms.append(Vector3.UP)
	cols.append(Color(0.03, 0.04, 0.07, float(rings[0][1])))

	# Outer concentric rings
	for r_idx in range(1, rings.size()):
		var r_val: float = float(rings[r_idx][0])
		var a_val: float = float(rings[r_idx][1])
		for s in range(segments):
			var ang: float = (float(s) / float(segments)) * TAU
			verts.append(Vector3(cos(ang) * r_val, 0.0, sin(ang) * r_val))
			norms.append(Vector3.UP)
			cols.append(Color(0.03, 0.04, 0.07, a_val))

	# Center fan to ring 1
	for s in range(segments):
		var s_next: int = (s + 1) % segments
		indices.append(0)
		indices.append(1 + s)
		indices.append(1 + s_next)

	# Quads between rings 1..3
	for r_idx in range(1, rings.size() - 1):
		var base0: int = 1 + (r_idx - 1) * segments
		var base1: int = 1 + r_idx * segments
		for s in range(segments):
			var s_next: int = (s + 1) % segments
			indices.append(base0 + s)
			indices.append(base1 + s)
			indices.append(base1 + s_next)
			indices.append(base0 + s)
			indices.append(base1 + s_next)
			indices.append(base0 + s_next)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = indices

	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


static func _make_unshaded_glow_mat(col: Color, alpha: float, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	mat.albedo_color = Color(col.r, col.g, col.b, alpha)
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = energy
	return mat


func _ensure_scene_rig_and_vfx() -> void:
	if _boss_anchor != null and is_instance_valid(_boss_anchor):
		return

	_boss_anchor = Node3D.new()
	_boss_anchor.name = "CoopBossAnchor"
	_boss_anchor.visible = false
	add_child(_boss_anchor)

	# 0. Grounded Contact Shadow Disc (ArrayMesh, radius = 4.6 m, ZERO raw primitives!)
	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_mat.vertex_color_use_as_albedo = true
	shadow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shadow_mat.albedo_color = Color.WHITE

	_contact_shadow_mi = MeshInstance3D.new()
	_contact_shadow_mi.name = "KaijuContactShadowDisc"
	_contact_shadow_mi.mesh = _build_contact_shadow_disc_mesh(CONTACT_SHADOW_RADIUS_M, 36)
	_contact_shadow_mi.material_override = shadow_mat
	_contact_shadow_mi.position = Vector3(0.0, 0.055, 0.0)
	_boss_anchor.add_child(_contact_shadow_mi)

	# 1. Multi-Ring Towering Resonance Halo (crowns the 12-13 m Kaiju at y = 12.6..13.5 m!)
	_halo_root = Node3D.new()
	_halo_root.name = "ResonanceHaloRoot"
	_halo_root.position = Vector3(0.0, _halo_base_y, 0.0)
	_boss_anchor.add_child(_halo_root)

	_halo_mat_outer = _make_unshaded_glow_mat(_accent_color, 0.88, 2.4)
	_halo_mat_inner = _make_unshaded_glow_mat(_secondary_color, 0.84, 2.8)
	_halo_mat_sigil = _make_unshaded_glow_mat(Color.WHITE, 0.78, 2.2)

	_halo_ring_outer = MeshInstance3D.new()
	_halo_ring_outer.name = "ResonanceHaloOuter"
	_halo_ring_outer.mesh = _build_annulus_array_mesh(4.35, 4.90, 48, 0.16)
	_halo_ring_outer.material_override = _halo_mat_outer
	_halo_ring_outer.rotation_degrees = Vector3(16.0, 0.0, 10.0)
	_halo_root.add_child(_halo_ring_outer)

	_halo_ring_inner = MeshInstance3D.new()
	_halo_ring_inner.name = "ResonanceHaloInner"
	_halo_ring_inner.mesh = _build_annulus_array_mesh(3.10, 3.52, 40, 0.12)
	_halo_ring_inner.material_override = _halo_mat_inner
	_halo_ring_inner.rotation_degrees = Vector3(-22.0, 0.0, -14.0)
	_halo_root.add_child(_halo_ring_inner)

	_halo_sigil_ring = MeshInstance3D.new()
	_halo_sigil_ring.name = "ResonanceHaloSigils"
	_halo_sigil_ring.mesh = _build_segmented_sigil_ring_mesh(5.25, 5.75, 8, 5)
	_halo_sigil_ring.material_override = _halo_mat_sigil
	_halo_root.add_child(_halo_sigil_ring)

	# 2. Floating 3D Weakpoint Target Reticle Ring (pure ArrayMesh, tracks active weakpoint!)
	_wp_reticle_mat = _make_unshaded_glow_mat(UIKit.POISE_AMBER, 0.90, 3.0)
	_wp_reticle_mi = MeshInstance3D.new()
	_wp_reticle_mi.name = "WeakpointTargetReticle"
	_wp_reticle_mi.mesh = _build_segmented_sigil_ring_mesh(1.85, 2.12, 4, 4)
	_wp_reticle_mi.material_override = _wp_reticle_mat
	_wp_reticle_mi.visible = false
	_boss_anchor.add_child(_wp_reticle_mi)

	# 3. Ground Telegraph Danger Circle (r = 9.5 m) + Expanding Shockwave Burst Ring
	_telegraph_root = Node3D.new()
	_telegraph_root.name = "BossTelegraphCircleRoot"
	_telegraph_root.position = Vector3(0.0, 0.08, 0.0)
	_boss_anchor.add_child(_telegraph_root)

	_telegraph_outer_mat = _make_unshaded_glow_mat(UIKit.SHATTER_CRIMSON, 0.94, 2.8)
	_telegraph_fill_mat = _make_unshaded_glow_mat(UIKit.SIGNAL_TERRACOTTA, 0.28, 1.5)
	_telegraph_burst_mat = _make_unshaded_glow_mat(UIKit.POISE_AMBER, 0.92, 3.4)

	_telegraph_outer_mi = MeshInstance3D.new()
	_telegraph_outer_mi.name = "TelegraphOuterRing"
	_telegraph_outer_mi.mesh = _build_annulus_array_mesh(0.92, 1.0, 52, 0.0)
	_telegraph_outer_mi.material_override = _telegraph_outer_mat
	_telegraph_outer_mi.scale = Vector3(SHOCKWAVE_RADIUS_M, 1.0, SHOCKWAVE_RADIUS_M)
	_telegraph_outer_mi.visible = false
	_telegraph_root.add_child(_telegraph_outer_mi)

	_telegraph_fill_mi = MeshInstance3D.new()
	_telegraph_fill_mi.name = "TelegraphInnerFill"
	_telegraph_fill_mi.mesh = _build_annulus_array_mesh(0.02, 0.95, 44, 0.0)
	_telegraph_fill_mi.material_override = _telegraph_fill_mat
	_telegraph_fill_mi.visible = false
	_telegraph_root.add_child(_telegraph_fill_mi)

	_telegraph_burst_mi = MeshInstance3D.new()
	_telegraph_burst_mi.name = "ShockwaveBurstRing"
	_telegraph_burst_mi.mesh = _build_annulus_array_mesh(0.84, 1.0, 48, 0.0)
	_telegraph_burst_mi.material_override = _telegraph_burst_mat
	_telegraph_burst_mi.visible = false
	_telegraph_root.add_child(_telegraph_burst_mi)


func _configure_vfx_colors() -> void:
	if _halo_mat_outer == null:
		return
	var primary: Color = UIKit.POISE_AMBER if _is_staggered else _accent_color
	var secondary: Color = UIKit.SHATTER_CRIMSON if _is_staggered else _secondary_color
	_halo_mat_outer.albedo_color = Color(primary.r, primary.g, primary.b, 0.90)
	_halo_mat_outer.emission = primary
	_halo_mat_inner.albedo_color = Color(secondary.r, secondary.g, secondary.b, 0.86)
	_halo_mat_inner.emission = secondary
	_telegraph_outer_mat.albedo_color = Color(UIKit.SHATTER_CRIMSON.r, UIKit.SHATTER_CRIMSON.g, UIKit.SHATTER_CRIMSON.b, 0.94)
	_telegraph_outer_mat.emission = UIKit.SHATTER_CRIMSON
	_telegraph_fill_mat.albedo_color = Color(primary.r, primary.g, primary.b, 0.24)
	_telegraph_fill_mat.emission = primary


func _set_vfx_visible(vis: bool) -> void:
	if _halo_root != null:
		_halo_root.visible = vis
	if _contact_shadow_mi != null:
		_contact_shadow_mi.visible = vis
	if _wp_reticle_mi != null:
		_wp_reticle_mi.visible = vis and not get_active_weakpoint_id().is_empty()
	if not vis:
		_set_telegraph_visible(false)
		if _telegraph_burst_mi != null:
			_telegraph_burst_mi.visible = false


func _set_telegraph_visible(vis: bool) -> void:
	if _telegraph_outer_mi != null:
		_telegraph_outer_mi.visible = vis
	if _telegraph_fill_mi != null:
		_telegraph_fill_mi.visible = vis


func _update_telegraph_visual(progress_01: float) -> void:
	if _telegraph_fill_mi == null or _telegraph_outer_mi == null:
		return
	var p: float = clampf(progress_01, 0.05, 1.0)
	var r: float = SHOCKWAVE_RADIUS_M * p
	_telegraph_fill_mi.scale = Vector3(r, 1.0, r)
	_telegraph_outer_mi.rotation.y += 0.025
	var in_pd: bool = is_in_perfect_dodge_window()
	if _telegraph_outer_mat != null:
		var col: Color = Color("#FFF078") if in_pd else UIKit.SHATTER_CRIMSON
		_telegraph_outer_mat.albedo_color = Color(col.r, col.g, col.b, 0.95)
		_telegraph_outer_mat.emission = col
		_telegraph_outer_mat.emission_energy_multiplier = 3.8 if in_pd else 2.6


func _update_shockwave_burst_visual() -> void:
	if _telegraph_burst_mi == null:
		return
	if _shockwave_burst_timer <= 0.0:
		_telegraph_burst_mi.visible = false
		return
	var p: float = clampf(1.0 - (_shockwave_burst_timer / 0.48), 0.0, 1.0)
	var r: float = lerpf(2.2, SHOCKWAVE_RADIUS_M * 1.24, p)
	_telegraph_burst_mi.scale = Vector3(r, 1.0, r)
	if _telegraph_burst_mat != null:
		_telegraph_burst_mat.albedo_color.a = (1.0 - p) * 0.88


func _animate_resonance_halo(dt: float) -> void:
	if _halo_root == null or not _halo_root.visible:
		return
	var speed_mul: float = 2.6 if _is_staggered else 1.0
	_halo_root.position.y = _halo_base_y + sin(_raid_clock_s * 2.1) * 0.24
	if _halo_ring_outer != null:
		_halo_ring_outer.rotation.y += dt * 0.95 * speed_mul
	if _halo_ring_inner != null:
		_halo_ring_inner.rotation.y -= dt * 1.55 * speed_mul
	if _halo_sigil_ring != null:
		_halo_sigil_ring.rotation.y += dt * 0.55 * speed_mul
		var pulse: float = 1.0 + sin(_raid_clock_s * (6.5 if _is_staggered else 2.8)) * 0.05
		_halo_sigil_ring.scale = Vector3(pulse, 1.0, pulse)


func _update_weakpoint_reticle(dt: float) -> void:
	if _wp_reticle_mi == null:
		return
	var active_id := get_active_weakpoint_id()
	if not _boss_active or active_id.is_empty():
		_wp_reticle_mi.visible = false
		return
	_wp_reticle_mi.visible = true
	var wpos := get_active_weakpoint_world_pos()
	var local_wp: Vector3 = _boss_anchor.to_local(wpos) if (_boss_anchor != null and _boss_anchor.is_inside_tree()) else (wpos - _boss_position)
	_wp_reticle_mi.position = local_wp + Vector3(0.0, 0.0, 0.28)
	_wp_reticle_mi.rotation.x = PI * 0.5
	_wp_reticle_mi.rotation.z += dt * 1.85
	var pulse: float = 1.0 + sin(_raid_clock_s * 5.0) * 0.08
	_wp_reticle_mi.scale = Vector3(pulse, 1.0, pulse)


# -----------------------------------------------------------------------------
# Design System v2 Kaiju Raid HUD (y = 114..196 centered) + Post-Raid Victory Card
# -----------------------------------------------------------------------------

func _ensure_hud_built() -> void:
	if _hud_layer != null and is_instance_valid(_hud_layer):
		return

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "CoopBossHUDLayer"
	_hud_layer.layer = 14
	add_child(_hud_layer)

	_hud_root = Control.new()
	_hud_root.name = "CoopBossHUDRoot"
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_hud_root)

	# --- Active Kaiju Raid Strip: strictly centered at y = 114..196 (82 px tall) ---
	_boss_hud_panel = PanelContainer.new()
	_boss_hud_panel.name = "CoopBossHUDPanel"
	_boss_hud_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_hud_panel.offset_left = -HUD_PANEL_WIDTH * 0.5
	_boss_hud_panel.offset_right = HUD_PANEL_WIDTH * 0.5
	_boss_hud_panel.offset_top = HUD_PANEL_TOP_Y
	_boss_hud_panel.offset_bottom = HUD_PANEL_BOTTOM_Y
	_boss_hud_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_hud_panel.visible = false
	_boss_hud_panel.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(Color(0.04, 0.05, 0.08, 0.82), Color(1.0, 1.0, 1.0, 0.14), 1, 0, 12, 6)
	)
	_hud_root.add_child(_boss_hud_panel)

	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 3)
	_boss_hud_panel.add_child(v)

	# Row 1: Kaiju Title + Allies On Field Badge + Co-Op Chain / Stagger Badge + HP Tabular Readout
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)

	_boss_name_lbl = UIKit.make_mono_label("BOILER-HYDRANT LEVIATHAN", 10, UIKit.PAPER_PARCHMENT, true)
	_boss_name_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_boss_name_lbl)

	_boss_allies_pill = PanelContainer.new()
	_boss_allies_pill.name = "AlliesOnFieldBadge"
	_boss_allies_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_allies_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_boss_allies_pill.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(Color(1.0, 1.0, 1.0, 0.07), Color(1.0, 1.0, 1.0, 0.18), 1, 0, 5, 1)
	)
	_boss_allies_lbl = UIKit.make_mono_label("1 ALLY ON FIELD", 8, Color(0.86, 0.90, 0.95, 0.88), true)
	_boss_allies_pill.add_child(_boss_allies_lbl)
	head.add_child(_boss_allies_pill)

	_boss_chain_pill = PanelContainer.new()
	_boss_chain_pill.name = "CoopChainBadge"
	_boss_chain_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_chain_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_boss_chain_pill.visible = false
	_boss_chain_pill.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(Color(1.0, 1.0, 1.0, 0.10), Color(1.0, 1.0, 1.0, 0.24), 1, 0, 5, 1)
	)
	_boss_chain_lbl = UIKit.make_mono_label("CHAIN ×1", 8, Color.WHITE, true)
	_boss_chain_pill.add_child(_boss_chain_lbl)
	head.add_child(_boss_chain_pill)

	_boss_stagger_pill = PanelContainer.new()
	_boss_stagger_pill.name = "StaggerBreakBadge"
	_boss_stagger_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_stagger_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_boss_stagger_pill.visible = false
	_boss_stagger_pill.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(Color("#D9141E"), Color("#D9141E"), 0, 0, 6, 1)
	)
	_boss_stagger_lbl = UIKit.make_mono_label("BREAK 2×", 8, Color("#FFE4E6"), true)
	_boss_stagger_pill.add_child(_boss_stagger_lbl)
	head.add_child(_boss_stagger_pill)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(spacer)

	_boss_hp_lbl = UIKit.make_mono_label("1200/1200", 10, Color("#FECDD3"), true)
	_boss_hp_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_boss_hp_lbl)

	# Row 2: Segmented Slanted Kaiju HP Bar + Compact Slanted Poise Gauge
	var bars_v := VBoxContainer.new()
	bars_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bars_v.add_theme_constant_override("separation", 2)
	v.add_child(bars_v)

	_boss_hp_bar = BossSlantedGaugeBar.new()
	_boss_hp_bar.custom_minimum_size = Vector2(0.0, 10.0)
	_boss_hp_bar.fill_color = UIKit.SHATTER_CRIMSON
	_boss_hp_bar.fill_color_end = UIKit.SIGNAL_TERRACOTTA
	_boss_hp_bar.segment_count = 10
	bars_v.add_child(_boss_hp_bar)

	_boss_poise_bar = BossSlantedGaugeBar.new()
	_boss_poise_bar.custom_minimum_size = Vector2(0.0, 4.0)
	_boss_poise_bar.fill_color = UIKit.POISE_AMBER
	_boss_poise_bar.fill_color_end = UIKit.OPTICAL_COBALT.lightened(0.25)
	_boss_poise_bar.segment_count = 4
	_boss_poise_bar.skew_px = 3.0
	bars_v.add_child(_boss_poise_bar)

	# Row 3: 2 Interactive Object-DNA Weakpoint Chips
	var wp_row := HBoxContainer.new()
	wp_row.name = "WeakpointChipsRow"
	wp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wp_row.add_theme_constant_override("separation", 6)
	v.add_child(wp_row)

	_weakpoint_chips.clear()
	for idx in range(2):
		var chip := WeakpointChipButton.new()
		chip.name = "WeakpointChip_%d" % (idx + 1)
		chip.chip_pressed.connect(func(wp_id: String): select_weakpoint(wp_id))
		wp_row.add_child(chip)
		_weakpoint_chips.append(chip)

	# Row 4: Poise Status + Community Milestone Hairline Footer + Top Contributors
	var foot := HBoxContainer.new()
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_theme_constant_override("separation", 8)
	v.add_child(foot)

	_boss_poise_lbl = UIKit.make_mono_label("POISE 400/400", 8, UIKit.POISE_AMBER.lightened(0.18), true)
	foot.add_child(_boss_poise_lbl)

	_boss_milestone_lbl = UIKit.make_mono_label("PARTS 0/2 · 0 DMG", 8, Color(0.88, 0.91, 0.95, 0.78), false)
	foot.add_child(_boss_milestone_lbl)

	_boss_contrib_lbl = UIKit.make_mono_label("TAP WEAKPOINT · +25% CO-OP", 8, Color(0.95, 0.94, 0.90, 0.84), true)
	_boss_contrib_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_boss_contrib_lbl.clip_text = true
	_boss_contrib_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boss_contrib_lbl.custom_minimum_size = Vector2(130.0, 0.0)
	foot.add_child(_boss_contrib_lbl)

	# --- Phase 3 Post-Raid Celebration Overlay (sharp mitered editorial card + Group Photo CTA) ---
	_victory_panel = PanelContainer.new()
	_victory_panel.name = "CoopBossVictoryBanner"
	_victory_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_victory_panel.offset_left = -256.0
	_victory_panel.offset_right = 256.0
	_victory_panel.offset_top = HUD_PANEL_TOP_Y
	_victory_panel.offset_bottom = HUD_PANEL_TOP_Y + 132.0
	_victory_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	_victory_panel.visible = false
	_victory_panel.add_theme_stylebox_override(
		"panel",
		UIKit.make_mitered_box(
			Color(UIKit.INK_OBSIDIAN.r, UIKit.INK_OBSIDIAN.g, UIKit.INK_OBSIDIAN.b, 0.94),
			UIKit.POISE_AMBER,
			1,
			3,
			14,
			10,
			12,
			Color(0.0, 0.0, 0.0, 0.48)
		)
	)
	_hud_root.add_child(_victory_panel)

	var vic_v := VBoxContainer.new()
	vic_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vic_v.add_theme_constant_override("separation", 5)
	_victory_panel.add_child(vic_v)

	_victory_title_lbl = UIKit.make_mono_label("BOILER-HYDRANT LEVIATHAN DEFEATED", 12, UIKit.PAPER_PARCHMENT, true)
	_victory_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vic_v.add_child(_victory_title_lbl)

	_victory_reward_lbl = UIKit.make_mono_label("+150 XP · RARE PATINA UNLOCKED", 9, UIKit.POISE_AMBER.lightened(0.14), true)
	_victory_reward_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vic_v.add_child(_victory_reward_lbl)

	_victory_sub_lbl = UIKit.make_mono_label("", 9, Color("#E2E8F0"), true)
	_victory_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_victory_sub_lbl.clip_text = true
	vic_v.add_child(_victory_sub_lbl)

	_victory_milestone_lbl = UIKit.make_mono_label("", 8, UIKit.COHERENCE_JADE.lightened(0.16), false)
	_victory_milestone_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vic_v.add_child(_victory_milestone_lbl)

	var btn_align := HBoxContainer.new()
	btn_align.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_align.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vic_v.add_child(btn_align)

	_victory_photo_btn = Button.new()
	_victory_photo_btn.name = "SnapRaidGroupPhotoButton"
	_victory_photo_btn.text = "SNAP RAID GROUP PHOTO"
	_victory_photo_btn.custom_minimum_size = Vector2(216.0, 28.0)
	_victory_photo_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_victory_photo_btn.add_theme_font_override("font", UIKit.font_mono_med())
	_victory_photo_btn.add_theme_font_size_override("font_size", 10)
	_victory_photo_btn.add_theme_color_override("font_color", UIKit.V3_OBSIDIAN)
	_victory_photo_btn.add_theme_color_override("font_hover_color", UIKit.V3_OBSIDIAN)
	_victory_photo_btn.add_theme_stylebox_override(
		"normal",
		UIKit.make_mitered_box(UIKit.V3_IVORY, UIKit.V3_IVORY, 1, 2, 14, 5)
	)
	_victory_photo_btn.add_theme_stylebox_override(
		"hover",
		UIKit.make_mitered_box(Color.WHITE, UIKit.V3_EMBER, 1, 2, 14, 5)
	)
	_victory_photo_btn.add_theme_stylebox_override(
		"pressed",
		UIKit.make_mitered_box(UIKit.V3_IVORY_SOFT, UIKit.V3_EMBER, 1, 2, 14, 5)
	)
	_victory_photo_btn.pressed.connect(request_raid_group_photo)
	btn_align.add_child(_victory_photo_btn)


func _refresh_hud() -> void:
	if _boss_hud_panel == null:
		return

	_boss_hud_panel.visible = _boss_active
	if _boss_active:
		if _victory_panel != null:
			_victory_panel.visible = false
		_boss_name_lbl.text = _display_name.to_upper()
		var ally_n: int = maxi(1, _allies_on_field_count)
		_boss_allies_lbl.text = "%d %s ON FIELD" % [ally_n, "ALLY" if ally_n == 1 else "ALLIES"]
		_boss_hp_lbl.text = "%d/%d" % [_hp, _max_hp]
		_boss_hp_bar.set_values(float(_hp), float(_max_hp))

		if _is_staggered:
			_boss_stagger_pill.visible = true
			_boss_stagger_lbl.text = "BREAK 2× · %.1fs" % _stagger_remaining_s
			_boss_poise_lbl.text = "STAGGER 2× DMG"
			_boss_poise_bar.set_values(float(_max_poise), float(_max_poise))
		else:
			_boss_stagger_pill.visible = false
			_boss_poise_lbl.text = "POISE %d/%d" % [_poise, _max_poise]
			_boss_poise_bar.set_values(float(_poise), float(_max_poise))

		if _coop_chain_count > 0:
			_boss_chain_pill.visible = true
			_boss_chain_lbl.text = "CHAIN ×%d" % _coop_chain_count
		else:
			_boss_chain_pill.visible = false

		# Update both interactive Weakpoint Chips
		var active_wp_id := get_active_weakpoint_id()
		var broken_here: int = 0
		for i in range(_weakpoint_chips.size()):
			var chip := _weakpoint_chips[i]
			if i < _weakpoints.size():
				var wp := _weakpoints[i]
				var is_brk := bool(wp.get("broken", false))
				if is_brk:
					broken_here += 1
				chip.visible = true
				chip.configure_chip(
					String(wp.get("id", "")),
					String(wp.get("short_label", wp.get("label", "PART"))),
					int(wp.get("hp", 0)),
					int(wp.get("max_hp", WEAKPOINT_DEFAULT_MAX_HP)),
					is_brk,
					String(wp.get("id", "")) == active_wp_id
				)
			else:
				chip.visible = false

		var total_dmg_ms: int = int(_community_milestone.get("total_damage", 0))
		_boss_milestone_lbl.text = "PARTS %d/%d · %d DMG" % [broken_here, maxi(1, _weakpoints.size()), total_dmg_ms]

		var top_c := _get_sorted_contributors(2)
		if top_c.is_empty():
			_boss_contrib_lbl.text = "STRIKE WEAKPOINT · +25% CO-OP"
		else:
			var parts := PackedStringArray()
			for entry in top_c:
				parts.append("%s %d" % [String(entry["callsign"]).to_upper(), int(entry["damage"])])
			_boss_contrib_lbl.text = " · ".join(parts)

		var border_col: Color = UIKit.V3_GOLD if _is_staggered else UIKit.V3_HAIRLINE_HI
		_boss_hud_panel.add_theme_stylebox_override(
			"panel",
			UIKit.make_mitered_box(
				UIKit.V3_GLASS,
				border_col,
				1,
				2,
				12,
				6,
				10,
				Color(0.0, 0.0, 0.0, 0.42)
			)
		)
	elif _victory_panel != null:
		if _victory_banner_timer > 0.0 and not _last_victory_summary.is_empty():
			var xp: int = int(_last_victory_summary.get("reward_xp", BOSS_REWARD_XP))
			var bname: String = String(_last_victory_summary.get("display_name", _display_name)).to_upper()
			var patina: String = String(_last_victory_summary.get("patina_reward", _patina_reward)).to_upper()
			_victory_title_lbl.text = "%s DEFEATED" % bname
			_victory_reward_lbl.text = "+%d XP · RARE PATINA UNLOCKED (%s)" % [xp, patina]

			var top_v: Variant = _last_victory_summary.get("top_contributors", [])
			var pieces := PackedStringArray()
			if typeof(top_v) == TYPE_ARRAY:
				for i in range(mini(3, (top_v as Array).size())):
					var e: Dictionary = (top_v as Array)[i]
					pieces.append("#%d %s (%d)" % [i + 1, String(e.get("callsign", "SCOUT")).to_upper(), int(e.get("damage", 0))])
			_victory_sub_lbl.text = ("MVP RAIDERS: " + " · ".join(pieces)) if not pieces.is_empty() else "COMMUNITY KAIJU ANOMALY NEUTRALIZED"

			var ms: Dictionary = _last_victory_summary.get("community_milestone", _community_milestone) as Dictionary
			_victory_milestone_lbl.text = "COMMUNITY MILESTONE · %d TOTAL DMG · %d WEAKPOINTS BROKEN · %d CLEARS" % [
				int(ms.get("total_damage", 0)),
				int(ms.get("weakpoints_broken", 0)),
				int(ms.get("raids_cleared", _defeated_count)),
			]
			_victory_panel.visible = true
		else:
			_victory_panel.visible = false
