class_name NYCMapIntroScreen
extends Control
## First-Time NYC Tactical 3D Map Intro & 4-District Fly-Down (@XRarchitect + The Division 2).
##
## Operates directly over the live Pure-NYC Open Data 3D world (`NYCChunkLoader`) with:
##  - Dedicated high-altitude orbital `MapOverviewCamera` (`fov = 42.0`, `far = 1600.0`)
##    smoothly framing Washington Square Park + Northern SoHo (2-chunk mode) and automatically
##    widening to showcase all 4 Manhattan districts (West Village, Washington Sq, Astor Place,
##    Northern SoHo) whenever >2 chunks are loaded.
##  - Non-destructive `nyc_holo_reveal.gdshader` `material_overlay` sweeping a radial
##    architectural wavefront (`0 -> 480m`) outward from Washington Square Fountain `(0, 0)`
##    across all loaded 64m building sub-chunks, cleanly cleared (`null`) after street fly-down.
##  - Lightweight `TacticalMap3DOverlay` containing 4 Division 2 vertical translucent
##    habitat light pillars (plus dynamic West Village & Astor Place district pillars),
##    glowing 4-district Manhattan avenue splines & perimeters, and pooled 3D live beacon pins
##    for roaming NPC Trainers (gold/amber) & Multiplayer Peers (vivid emerald).
##  - Smooth exponential ease-out `1.6s` orbital dive (`begin_fly_down`) down to street level
##    (altitude 6m, pitch 16°) while fading `u_overlay_alpha: 1 -> 0`.
##  - Sleek QOVES / Division 2 / Control dark-glass HUD with live NYC Open Data telemetry,
##    `unproject_position` landmark + live trainer/peer beacons, top-right Solar Time-of-Day
##    selector pills (`NOON` / `SUNSET` / `TWILIGHT`), and 4-district bottom fast-travel rail.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const CompanionWidgetCls = preload("res://ui/optical_companion_widget.gd")
const RepulsionSolver = preload("res://ui/label_repulsion_solver.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")
const FloatingDiscCls = preload("res://world/floating_world_disc.gd")

const HOLO_REVEAL_SHADER_PATH: String = "res://shaders/nyc_holo_reveal.gdshader"
const ATLAS_DISC_ORIGIN: Vector3 = Vector3(0.0, 620.0, 0.0)
const ATLAS_ORBIT_RADIUS_M: float = 72.0
const ATLAS_ORBIT_ALT_M: float = 24.5
const ATLAS_CLOUD_DIVE_DURATION_S: float = 0.90

const SPAWN_WEST_VILLAGE: Vector3 = Vector3(-232.0, 0.05, 10.0)
const SPAWN_WASHINGTON_SQ: Vector3 = Vector3(8.5, 0.05, -9.0)
const SPAWN_ASTOR_PLACE: Vector3 = Vector3(246.0, 0.05, 6.0)
const SPAWN_NORTHERN_SOHO: Vector3 = Vector3(-73.5, 0.05, 221.0)

const OVERVIEW_CENTER: Vector3 = Vector3(6.0, 0.0, 62.0)
const OVERVIEW_ALTITUDE_M: float = 138.0
const OVERVIEW_ORBIT_RADIUS_M: float = 268.0  # Clean Southwest isometric sweep framing Wash Sq + SoHo without circular cutout!
const OVERVIEW_4D_CENTER: Vector3 = Vector3(0.0, 0.0, 52.0)
const OVERVIEW_4D_ALTITUDE_M: float = 186.0
const OVERVIEW_4D_ORBIT_RADIUS_M: float = 352.0  # Expanded clean isometric framing across all 4 Manhattan districts!
const OVERVIEW_DEFAULT_YAW_DEG: float = -38.0
const OVERVIEW_REPORTED_PITCH_DEG: float = 62.0
const SCAN_WAVE_MAX_RADIUS_M: float = 480.0
const SCAN_WAVE_DURATION_S: float = 2.6
const FLY_DOWN_DURATION_S: float = 1.6

const HABITAT_SPECS: Array[Dictionary] = [
	{
		"id": "wsp_fountain",
		"title": "Washington Square Fountain",
		"category": "LANDMARK",
		"district_label": "Washington Square",
		"subtitle": "Sunlit central plaza waters where fluid and thermal Scanmon gather.",
		"district_id": "washington_sq",
		"spawn_pos": SPAWN_WASHINGTON_SQ,
		"pos": Vector3(0.0, 0.0, 0.0),
		"color": Color("#E85D35"),
		"glyph": "diamond",
		"pillar_height": 48.0,
		"tag_y": 24.0,
		"shelf_dir": 1.0,
		"shelf_dy": 22.0,
	},
	{
		"id": "wsp_arch",
		"title": "Washington Square Arch",
		"category": "LANDMARK",
		"district_label": "Washington Square",
		"subtitle": "Marble monument along Fifth Avenue known for crisp acoustic resonance.",
		"district_id": "washington_sq",
		"spawn_pos": SPAWN_WASHINGTON_SQ,
		"pos": Vector3(19.73, 0.0, -46.14),
		"color": Color("#E6A832"),
		"glyph": "triangle",
		"pillar_height": 48.0,
		"tag_y": 20.0,
		"shelf_dir": 1.0,
		"shelf_dy": 96.0,
	},
	{
		"id": "wild_voltcoil",
		"title": "Wild Voltcoil Habitat",
		"category": "WILD HABITAT",
		"district_label": "Washington Square",
		"subtitle": "Active electric territory near the cast-iron park lamps.",
		"district_id": "washington_sq",
		"spawn_pos": SPAWN_WASHINGTON_SQ,
		"pos": Vector3(13.8, 0.0, -11.2),
		"color": Color("#4B83E8"),
		"glyph": "hex",
		"pillar_height": 48.0,
		"tag_y": 48.0,
		"shelf_dir": 1.0,
		"shelf_dy": -36.0,
	},
	{
		"id": "northern_soho",
		"title": "Northern SoHo",
		"category": "DISTRICT",
		"district_label": "Northern SoHo",
		"subtitle": "Cast-iron loft avenues rich in metal and optical specimens.",
		"district_id": "northern_soho",
		"spawn_pos": SPAWN_NORTHERN_SOHO,
		"pos": Vector3(0.0, 0.0, 232.0),
		"color": Color("#52C9E8"),
		"glyph": "circle",
		"pillar_height": 64.0,
		"tag_y": 60.0,
		"shelf_dir": -1.0,
		"shelf_dy": -6.0,
	},
]

const EXPANSION_DISTRICT_SPECS: Array[Dictionary] = [
	{
		"id": "west_village",
		"title": "West Village",
		"category": "DISTRICT",
		"district_label": "West Village",
		"subtitle": "Tree-lined Bleecker brownstones home to fibrous and fluid companions.",
		"district_id": "west_village",
		"spawn_pos": SPAWN_WEST_VILLAGE,
		"pos": Vector3(-232.0, 0.0, 10.0),
		"color": Color("#3CC88C"),
		"glyph": "circle",
		"pillar_height": 58.0,
		"tag_y": 52.0,
		"shelf_dir": -1.0,
		"shelf_dy": -14.0,
	},
	{
		"id": "astor_place",
		"title": "Astor Place",
		"category": "DISTRICT",
		"district_label": "Astor Place",
		"subtitle": "Alamo Cube plaza where kinetic and acoustic duelists meet.",
		"district_id": "astor_place",
		"spawn_pos": SPAWN_ASTOR_PLACE,
		"pos": Vector3(246.0, 0.0, 6.0),
		"color": Color("#8B7BF0"),
		"glyph": "triangle",
		"pillar_height": 58.0,
		"tag_y": 52.0,
		"shelf_dir": 1.0,
		"shelf_dy": -14.0,
	},
]

const MACRO_DISTRICT_LABELS: Array[Dictionary] = [
	{"id": "washington_sq", "name": "WASHINGTON SQUARE", "pos": Vector3(0.0, 8.0, -24.0), "expansion": false},
	{"id": "northern_soho", "name": "NORTHERN SOHO", "pos": Vector3(0.0, 12.0, 245.0), "expansion": false},
	{"id": "west_village", "name": "WEST VILLAGE", "pos": Vector3(-232.0, 12.0, 28.0), "expansion": true},
	{"id": "astor_place", "name": "ASTOR PLACE", "pos": Vector3(246.0, 12.0, 26.0), "expansion": true},
]

const MODE_LOCAL: String = "local"
const MODE_ATLAS: String = "atlas"

signal drop_into_district_requested(district_id: String, spawn_pos: Vector3)
signal back_to_inspect_pressed
signal close_map_pressed
signal map_pulse_triggered
signal time_of_day_requested(preset: String)
signal warp_city_requested(city_id: String)

const ATLAS_LUMI_TIPS: Dictionary = {
	"nyc_manhattan_lower": "Wash Sq Fountain turns electric strikes into huge plaza chains — talk to Maya near the Arch!",
	"tokyo_shibuya": "Neon alleyways buzz with Electric & Optical Scanmon — watch for Jihanki Rex above Scramble!",
	"london_soho": "Rain-slick cobblestones amplify Fluid & Electric combos — Chrono Box watches from Soho Square.",
	"seoul_hongdae": "Busker plazas pulse with Acoustic resonance — look for Ampstack Kaiju and neon rooftops!",
	"toronto_kensington": "Sunlit market alleys & harbor breezes make Kensington rich in Ceramic & Fibrous forms.",
	"san_francisco_mission": "Coastal mist and steep sunlit hills spark crisp Thermal-Fluid steam reactions.",
	"austin_south_congress": "Warm limestone storefronts & live acoustic street corners boost Sonic Scanmon.",
	"mexico_city_roma": "Jacaranda-lined boulevards & artisan bronze plazas hum with warm Thermal resonance.",
	"san_salvador_centro": "Volcanic sunlit plazas & vibrant tile courtyards shelter rare Kinetic specimens.",
	"santiago_lastarria": "Andean mountain light sharpens Optical beams across cobblestone art promenades.",
	"manta_malecon": "Pacific turquoise surf turns every shoreline battle into a live Fluid arena.",
	"rosario_parana": "Riverside terraces along the Paraná echo with Acoustic & Wind combos.",
	"singapore_marina": "Bayfront conservatory gardens merge shimmering water with high-tech Optical arrays.",
	"peshawar_qissa": "Historic copper bazaar alleys crackle with conductive Metallic & Thermal energy.",
	"nouakchott_beach": "Golden Atlantic dunes & vibrant coastal skiffs hide rare sunlit Thermal forms.",
}


# -----------------------------------------------------------------------------
# Inner Control: AAA Icon-Only Map Pins + Quiet Macro District Labels (v4)
# Grounded in Spider-Man 2, Genshin Impact & Zelda: Tears of the Kingdom.
# ZERO permanent floating text walls, ZERO leader lines, ZERO vertical stripes!
# -----------------------------------------------------------------------------
class TacticalCalloutOverlay extends Control:
	signal callout_clicked(district_id: String, spawn_pos: Vector3)

	var callouts: Array[Dictionary] = []
	var live_beacons: Array[Dictionary] = []
	var macro_labels: Array[Dictionary] = []
	var atlas_labels: Array[Dictionary] = []
	var atlas_hover_card: Dictionary = {}
	var atlas_current_city_id: String = "nyc_manhattan_lower"
	var is_atlas_mode: bool = false
	var hovered_id: String = ""
	var selected_id: String = ""
	var pulse_phase: float = 0.0

	func _ready() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func hit_test_callout(pos: Vector2) -> Dictionary:
		if is_atlas_mode:
			for al in atlas_labels:
				var ar: Rect2 = al.get("hit_rect", Rect2())
				if ar.grow(4.0).has_point(pos):
					return al
			return {}
		# Prioritize exact pin proximity and resolved pin rects
		for item in callouts:
			var r: Rect2 = item.get("hit_rect", Rect2())
			if r.grow(4.0).has_point(pos):
				return item
		for b in live_beacons:
			var br: Rect2 = b.get("hit_rect", Rect2())
			if br.grow(4.0).has_point(pos):
				return b
		return {}

	func _draw() -> void:
		if size.x < 80.0 or size.y < 80.0:
			return

		if is_atlas_mode:
			_draw_atlas_disc_overlay()
			return

		# Subtle top atmospheric vignette so borderless header typography reads effortlessly over any sky
		var top_h: float = minf(168.0, size.y * 0.28)
		draw_polygon(
			PackedVector2Array([Vector2(0.0, 0.0), Vector2(size.x, 0.0), Vector2(size.x, top_h), Vector2(0.0, top_h)]),
			PackedColorArray([
				Color(0.03, 0.04, 0.07, 0.74),
				Color(0.03, 0.04, 0.07, 0.54),
				Color(0.03, 0.04, 0.07, 0.0),
				Color(0.03, 0.04, 0.07, 0.0),
			])
		)

		var med_font := UIKit.font_medium()

		# 1. Quiet Borderless Macro District Terrain Names (shifted cleanly clear of any overlapping pins!)
		for ml in macro_labels:
			var m_pos: Vector2 = ml["pos"]
			var m_txt: String = String(ml["name"])
			var tw: float = med_font.get_string_size(m_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			var m_rect := Rect2(m_pos.x - tw * 0.5 - 4.0, m_pos.y - 11.0, tw + 8.0, 14.0)
			for _shift_pass in range(3):
				var hit_pin := false
				for item in callouts:
					if bool(item.get("visible", false)) and m_rect.intersects((item["hit_rect"] as Rect2).grow(4.0)):
						m_pos.y = maxf(m_pos.y, (item["hit_rect"] as Rect2).end.y + 15.0)
						m_rect = Rect2(m_pos.x - tw * 0.5 - 4.0, m_pos.y - 11.0, tw + 8.0, 14.0)
						hit_pin = true
				for b in live_beacons:
					if bool(b.get("visible", false)) and m_rect.intersects((b["hit_rect"] as Rect2).grow(4.0)):
						m_pos.y = maxf(m_pos.y, (b["hit_rect"] as Rect2).end.y + 15.0)
						m_rect = Rect2(m_pos.x - tw * 0.5 - 4.0, m_pos.y - 11.0, tw + 8.0, 14.0)
						hit_pin = true
				if not hit_pin:
					break
			var tx: float = m_pos.x - tw * 0.5
			var ty: float = m_pos.y
			for sh_o in [Vector2(-1.0, 0.5), Vector2(1.0, 0.5), Vector2(0.0, 1.6), Vector2(0.0, -0.8)]:
				draw_string(med_font, Vector2(tx + sh_o.x, ty + sh_o.y), m_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.02, 0.03, 0.05, 0.90))
			draw_string(med_font, Vector2(tx, ty), m_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.97, 0.96, 0.94, 0.92))

		var pulse_wave: float = 0.5 + 0.5 * sin(pulse_phase * 3.0)

		# 2. Clean Circular Icon-Only Landmark / District / Habitat Pins (26px diameter)
		for item in callouts:
			if not bool(item.get("visible", false)):
				continue
			var pin_id: String = String(item["id"])
			var center: Vector2 = (item["hit_rect"] as Rect2).get_center()
			var glyph: String = String(item["glyph"])
			var is_sel: bool = (pin_id == selected_id)
			var is_hov: bool = (pin_id == hovered_id)
			var focused: bool = is_sel or is_hov

			var r: float = 14.0 if focused else 12.0
			# Grounded soft shadow
			draw_circle(center + Vector2(0.0, 2.5), r + 1.0, Color(0.02, 0.03, 0.05, 0.50))

			if focused:
				# Spider-Man 2 / Zelda focused selection halo (single accent ring!)
				var halo_r: float = r + 4.5 + pulse_wave * 2.5
				draw_arc(center, halo_r, 0.0, TAU, 36, Color(UIKit.V4_ACCENT.r, UIKit.V4_ACCENT.g, UIKit.V4_ACCENT.b, 0.85), 1.6, true)
				draw_circle(center, r, UIKit.V4_INK_PRIMARY)
				draw_arc(center, r, 0.0, TAU, 32, UIKit.V4_ACCENT, 1.5, true)
				UIKit.draw_specimen_glyph(self, glyph, center, 4.8, UIKit.V4_BG_SOLID, 1.5, 0.0, true)
			else:
				draw_circle(center, r, UIKit.V4_BG_DEEP)
				draw_arc(center, r, 0.0, TAU, 32, Color(0.961, 0.953, 0.933, 0.62), 1.35, true)
				UIKit.draw_specimen_glyph(self, glyph, center, 4.3, UIKit.V4_INK_PRIMARY, 1.35, 0.0, true)

		# 3. Clean Compact Circular Pins for Roaming Trainers (Amber rim) & Peers (Jade rim)
		for b in live_beacons:
			if not bool(b.get("visible", false)):
				continue
			var b_id: String = String(b["id"])
			var center: Vector2 = (b["hit_rect"] as Rect2).get_center()
			var is_peer: bool = (String(b.get("kind", "trainer")) == "peer")
			var is_sel: bool = (b_id == selected_id)
			var is_hov: bool = (b_id == hovered_id)
			var focused: bool = is_sel or is_hov

			var sem_col: Color = UIKit.V4_SEM_GOOD if is_peer else UIKit.V4_SEM_WARN
			var r: float = 12.0 if focused else 10.0
			draw_circle(center + Vector2(0.0, 2.0), r + 0.8, Color(0.02, 0.03, 0.05, 0.48))

			if focused:
				var halo_r: float = r + 4.0 + pulse_wave * 2.2
				draw_arc(center, halo_r, 0.0, TAU, 32, Color(sem_col.r, sem_col.g, sem_col.b, 0.85), 1.5, true)
				draw_circle(center, r, UIKit.V4_INK_PRIMARY)
				draw_arc(center, r, 0.0, TAU, 28, sem_col, 1.5, true)
				UIKit.draw_specimen_glyph(self, "circle" if is_peer else "diamond", center, 3.8, UIKit.V4_BG_SOLID, 1.35, 0.0, true)
			else:
				draw_circle(center, r, UIKit.V4_BG_DEEP)
				draw_arc(center, r, 0.0, TAU, 28, sem_col, 1.35, true)
				UIKit.draw_specimen_glyph(self, "circle" if is_peer else "diamond", center, 3.3, sem_col.lightened(0.18), 1.25, 0.0, true)

	func _draw_atlas_disc_overlay() -> void:
		## Exact Mirror's Edge Catalyst Map Blip aesthetic over the Floating Chrono-Astrolabe Disc:
		##   - Minimal crisp jewel dots on the 14 non-focused cities (zero pin-cushion text wall!)
		##   - Vivid Catalyst Crimson rotated 45-deg diamond (#D9141E + white inner diamond) on focused city
		##   - Single frosted-white architectural chamfered tooltip above focused city (zero black boxes!)
		var med_font := UIKit.font_medium()
		var pulse_w: float = 0.5 + 0.5 * sin(pulse_phase * 3.0)

		# Pass 1: Minimal unobtrusive beacons on all 15 cities
		for al in atlas_labels:
			if not bool(al.get("visible", false)):
				continue
			var cid: String = String(al.get("city_id", ""))
			var anc: Vector2 = al.get("anchor", Vector2.ZERO)
			var is_focused: bool = (cid == hovered_id or cid == selected_id)
			var is_current: bool = (cid == atlas_current_city_id)

			if is_focused:
				# Exact Mirror's Edge Catalyst vivid crimson 45-deg diamond + subtle expanding ring
				draw_arc(anc, 14.0 + pulse_w * 3.0, 0.0, TAU, 32, Color(DS.SIGNAL.r, DS.SIGNAL.g, DS.SIGNAL.b, 0.45), 1.3, true)
				DS.draw_catalyst_diamond(self, anc, 9.5, DS.SIGNAL)
			elif is_current:
				draw_arc(anc, 10.5 + pulse_w * 2.0, 0.0, TAU, 28, Color(0.08, 0.56, 0.42, 0.52), 1.2, true)
				draw_circle(anc, 5.2, Color(0.98, 0.98, 0.97, 0.96))
				draw_circle(anc, 3.0, Color("#0E8A63"))
				draw_arc(anc, 5.2, 0.0, TAU, 24, Color(0.08, 0.10, 0.14, 0.45), 1.0, true)
			else:
				# Quiet high-key porcelain pearl beacon - zero neon clutter, 100% clickable
				draw_circle(anc + Vector2(0.0, 1.2), 4.8, Color(0.08, 0.10, 0.14, 0.24))
				draw_circle(anc, 4.4, Color(0.99, 0.98, 0.96, 0.94))
				draw_arc(anc, 4.4, 0.0, TAU, 20, Color(0.10, 0.13, 0.18, 0.52), 1.1, true)
				draw_circle(anc, 1.8, Color(0.14, 0.18, 0.24, 0.72))

		# Pass 2: Frosted-white Mirror's Edge Catalyst blip tooltip ONLY for the focused city!
		for al in atlas_labels:
			if not bool(al.get("visible", false)):
				continue
			var cid: String = String(al.get("city_id", ""))
			var is_focused: bool = (cid == hovered_id or cid == selected_id)
			if not is_focused:
				continue
			var anc: Vector2 = al.get("anchor", Vector2.ZERO)
			var cname: String = String(al.get("name", cid)).to_upper()
			var spaced_name: String = ""
			for ci in range(cname.length()):
				spaced_name += cname[ci] + (" " if ci < cname.length() - 1 else "")
			var fsz: int = 10
			var tw: float = med_font.get_string_size(spaced_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			var pw: float = clampf(tw + 28.0, 96.0, 260.0)
			var ph: float = 26.0
			var px: float = clampf(anc.x - pw * 0.5, 24.0, size.x - pw - 24.0)
			var py: float = clampf(anc.y - ph - 26.0, 72.0, size.y - ph - 148.0)
			var r := Rect2(px, py, pw, ph)

			# Crisp thin hairline stem connecting diamond to frosted-white tooltip
			var stem_top := Vector2(clampf(anc.x, r.position.x + 12.0, r.end.x - 12.0), r.end.y)
			draw_line(anc - Vector2(0.0, 10.0), stem_top, Color(DS.SIGNAL.r, DS.SIGNAL.g, DS.SIGNAL.b, 0.78), 1.2, true)

			# Frosted translucent warm-white chamfered Mirror's Edge Catalyst tooltip!
			DS.draw_catalyst_chamfer(self, r, Color(0.985, 0.980, 0.970, 0.92), Color(0.32, 0.37, 0.44, 0.48), 5.0, 1.0)
			var ty: float = r.get_center().y + (med_font.get_ascent(fsz) - med_font.get_descent(fsz)) * 0.5 - 0.5
			draw_string(med_font, Vector2(r.position.x, ty), spaced_name, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fsz, DS.LIGHT_INK)


# -----------------------------------------------------------------------------
# State & Scene References
# -----------------------------------------------------------------------------

var _main_root: Node3D = null
var _chunk_loader: Node3D = null
var _previous_camera: Camera3D = null

var _overlay_root: Node3D = null
var _map_camera: Camera3D = null
var _world_disc: FloatingDiscCls = null
var _atlas_yaw_rad: float = deg_to_rad(-36.0)
var _atlas_target_yaw_rad: float = deg_to_rad(-36.0)
var _atlas_focus_orbit_active: bool = false
var _atlas_focused_city_id: String = "nyc_manhattan_lower"
var _atlas_active_city_id: String = "nyc_manhattan_lower"
var _atlas_diving: bool = false
var _atlas_dive_elapsed: float = 0.0
var _atlas_dive_city_id: String = ""
var _atlas_dive_start_pos: Vector3 = Vector3.ZERO
var _atlas_dive_start_target: Vector3 = ATLAS_DISC_ORIGIN
var _atlas_dive_end_pos: Vector3 = ATLAS_DISC_ORIGIN
var _atlas_dive_end_target: Vector3 = ATLAS_DISC_ORIGIN
var _atlas_dive_warped: bool = false
var _cloud_dive_veil: ColorRect = null
var _title_disc_backdrop_active: bool = false
var _reveal_shader: Shader = null
var _reveal_mat: ShaderMaterial = null
var _tracked_subchunks: Array[MeshInstance3D] = []

# 3D overlay animated references & non-destructive atmospheric fog backup
var _pillar_records: Array[Dictionary] = []
var _expansion_pillar_records: Array[Dictionary] = []
var _live_beacon_3d_group: Node3D = null
var _live_beacon_3d_pool: Array[Dictionary] = []
var _live_beacon_specs: Array[Dictionary] = []
var _live_trainer_count: int = 0
var _live_peer_count: int = 0
var _vector_mat: ShaderMaterial = null
var _grid_ground_mat: ShaderMaterial = null
var _saved_world_env: WorldEnvironment = null
var _saved_env_fog_enabled: bool = true
var _saved_env_fog_density: float = 0.0022
var _saved_env_fog_color: Color = Color("#DCE8F2")
var _saved_sky_mat: Material = null
var _saved_sun_light: DirectionalLight3D = null
var _saved_sun_rot: Vector3 = Vector3(-44.0, 34.0, 0.0)
var _saved_sun_col: Color = Color("#FFF4E2")
var _saved_sun_energy: float = 1.2
var _atlas_sky_mat: ShaderMaterial = null
var _env_saved: bool = false

# Active map & dynamic 2-chunk / 4-district orbital camera state
var _is_active: bool = false
var _orbit_yaw_rad: float = deg_to_rad(OVERVIEW_DEFAULT_YAW_DEG)
var _orbit_time: float = 0.0
var _dragging_orbit: bool = false
var _last_drag_x: float = 0.0
var _overview_zoom_scale: float = 1.0
var _cur_overview_center: Vector3 = OVERVIEW_CENTER
var _cur_overview_alt_m: float = OVERVIEW_ALTITUDE_M
var _cur_overview_radius_m: float = OVERVIEW_ORBIT_RADIUS_M
var _active_district_id: String = "washington_sq"
var _current_time_of_day: String = "noon"

var _scan_wave_playing: bool = false
var _scan_wave_elapsed: float = 0.0
var _scan_radius_m: float = 0.0
var _overlay_alpha: float = 1.0

# Fly-down camera choreography state
var _flying_down: bool = false
var _fly_elapsed: float = 0.0
var _fly_start_pos: Vector3 = Vector3.ZERO
var _fly_start_target: Vector3 = OVERVIEW_CENTER
var _fly_end_pos: Vector3 = Vector3.ZERO
var _fly_end_target: Vector3 = Vector3.ZERO
var _fly_on_complete: Callable = Callable()

# 2D HUD Controls (v4 Clean Minimal Map & Unified World Atlas)
var _hud_built: bool = false
var _hud_layer: Control = null
var _callout_overlay: TacticalCalloutOverlay = null
var _map_mode: String = MODE_LOCAL
var _selected_pin_id: String = ""
var _selected_pin_data: Dictionary = {}
var _drag_moved_px: float = 0.0

var _top_left_stack: VBoxContainer = null
var _top_right_hb: HBoxContainer = null
var _mode_bar_panel: PanelContainer = null
var _atlas_header_box: VBoxContainer = null
var _mode_btn_local: Button = null
var _mode_btn_atlas: Button = null
var _local_header_box: VBoxContainer = null
var _header_title_lbl: Label = null
var _header_sub_lbl: Label = null
var _presence_hint_lbl: Label = null
var _bottom_hint_lbl: Label = null

var _tod_panel: PanelContainer = null
var _tod_buttons: Dictionary = {}  # "noon" | "sunset" | "twilight" -> Button
var _btn_studio: Button = null
var _btn_close_map: Button = null

var _detail_card: PanelContainer = null
var _detail_cat_lbl: Label = null
var _detail_dist_lbl: Label = null
var _detail_title_lbl: Label = null
var _detail_desc_lbl: Label = null
var _detail_travel_btn: Button = null

var _continent_selector_panel: PanelContainer = null
var _continent_buttons: Dictionary = {}  # continent -> Button
var _continent_city_grid: GridContainer = null
var _continent_city_buttons: Dictionary = {}  # city_id -> Button
var _selected_continent: String = "North America"

# v7 Floating Right-Side Destination Hero Briefing Card (with live Mini-Lumi travel tip!)
var _atlas_hero_card: PanelContainer = null
var _atlas_hero_eyebrow_lbl: Label = null
var _atlas_hero_status_lbl: Label = null
var _atlas_hero_title_lbl: Label = null
var _atlas_hero_sub_lbl: Label = null
var _atlas_hero_meta_lbl: Label = null
var _atlas_hero_lumi: CompanionWidgetCls = null
var _atlas_hero_lumi_lbl: Label = null
var _atlas_hero_dive_btn: DS.DSButton = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_ensure_hud_built()
	if not resized.is_connected(_sync_ultrawide_map_layout):
		resized.connect(_sync_ultrawide_map_layout)
	_sync_ultrawide_map_layout()


func _exit_tree() -> void:
	_restore_world_environment()
	_set_nyc_horizon_ring_visible(true)
	_clear_building_overlays()
	if _overlay_root != null and is_instance_valid(_overlay_root):
		_overlay_root.queue_free()
		_overlay_root = null
	_live_beacon_3d_group = null
	_live_beacon_3d_pool.clear()
	_expansion_pillar_records.clear()
	_pillar_records.clear()


func _process(delta: float) -> void:
	if not visible and not _is_active and not _flying_down and not _atlas_diving and not _title_disc_backdrop_active:
		return

	_orbit_time += delta

	if _title_disc_backdrop_active:
		_atlas_yaw_rad += delta * 0.095
		if _world_disc != null and is_instance_valid(_world_disc):
			_world_disc.step_disc(delta)
		_position_atlas_camera(false)
		return

	if _atlas_diving:
		_step_atlas_cloud_dive(delta)
		if _world_disc != null and is_instance_valid(_world_disc):
			_world_disc.step_disc(delta)
		return

	# 1. Advance radial architectural wavefront sweep (0 -> 480m over 2.6s)
	if _scan_wave_playing:
		_scan_wave_elapsed += delta
		var t_w: float = clampf(_scan_wave_elapsed / SCAN_WAVE_DURATION_S, 0.0, 1.0)
		var eased_w: float = 1.0 - pow(1.0 - t_w, 2.6)
		_scan_radius_m = eased_w * SCAN_WAVE_MAX_RADIUS_M
		if _reveal_mat != null:
			_reveal_mat.set_shader_parameter("u_reveal_radius", _scan_radius_m)
		_update_scan_wave_hud()
		if t_w >= 1.0:
			_scan_wave_playing = false

	# 2. Step 3D camera choreography (fly-down dive OR Floating 14-City Atlas Disc OR Local orbital sweep)
	if _flying_down:
		_step_fly_down(delta)
	elif _is_active:
		if _map_mode == MODE_ATLAS:
			if not _dragging_orbit:
				if _atlas_focus_orbit_active:
					_atlas_yaw_rad = lerp_angle(_atlas_yaw_rad, _atlas_target_yaw_rad, clampf(delta * 4.8, 0.0, 1.0))
					if absf(wrapf(_atlas_target_yaw_rad - _atlas_yaw_rad, -PI, PI)) < 0.015:
						_atlas_focus_orbit_active = false
				else:
					_atlas_yaw_rad += delta * 0.032
			if _world_disc != null and is_instance_valid(_world_disc):
				_world_disc.step_disc(delta)
			_position_atlas_camera(_atlas_hero_card != null and _atlas_hero_card.visible)
		else:
			_step_overview_framing(delta, false)
			if not _dragging_orbit:
				_orbit_yaw_rad += delta * 0.032
			_position_overview_camera()

	# 3. Animate 3D tactical pillars, expansion district beacons & live entity pins
	if _map_mode != MODE_ATLAS:
		_animate_3d_pillars(_orbit_time)

	# 4. Project all habitat/district pillars OR Floating 14-City World Disc labels onto 2D HUD overlay
	if _callout_overlay != null:
		_callout_overlay.pulse_phase = _orbit_time
		_update_callout_projections()


func _gui_input(event: InputEvent) -> void:
	if _flying_down or _atlas_diving:
		return
	if _map_mode == MODE_ATLAS:
		_handle_atlas_gui_input(event)
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var hit := _callout_overlay.hit_test_callout(mb.position) if _callout_overlay != null else {}
				if not hit.is_empty():
					var hit_id: String = String(hit.get("id", ""))
					if hit_id == _selected_pin_id and not _selected_pin_id.is_empty():
						_emit_district_drop(String(hit["district_id"]), hit["spawn_pos"] as Vector3)
					else:
						select_pin(hit_id)
					accept_event()
					return
				_dragging_orbit = true
				_drag_moved_px = 0.0
				_last_drag_x = mb.position.x
				accept_event()
			else:
				var was_click: bool = _dragging_orbit and _drag_moved_px < 5.0
				_dragging_orbit = false
				if was_click and not _selected_pin_id.is_empty():
					select_pin("")
				accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_overview_zoom_scale = clampf(_overview_zoom_scale * 0.90, 0.55, 1.45)
			_position_overview_camera()
			_update_callout_projections()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_overview_zoom_scale = clampf(_overview_zoom_scale * 1.11, 0.55, 1.45)
			_position_overview_camera()
			_update_callout_projections()
			accept_event()
	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		if mg.factor > 0.01:
			_overview_zoom_scale = clampf(_overview_zoom_scale / mg.factor, 0.55, 1.45)
			_position_overview_camera()
			_update_callout_projections()
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_orbit:
			var dx: float = mm.position.x - _last_drag_x
			_drag_moved_px += absf(dx)
			_last_drag_x = mm.position.x
			_orbit_yaw_rad -= dx * 0.0052
			_position_overview_camera()
			_update_callout_projections()
			accept_event()
		elif _callout_overlay != null:
			var hit := _callout_overlay.hit_test_callout(mm.position)
			var new_hov: String = String(hit.get("id", ""))
			if new_hov != _callout_overlay.hovered_id:
				_callout_overlay.hovered_id = new_hov
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not new_hov.is_empty() else Control.CURSOR_DRAG
				if _selected_pin_id.is_empty():
					_refresh_detail_card_for_item(hit)
				_callout_overlay.queue_redraw()


# -----------------------------------------------------------------------------
# Public World Attachment, Live Beacons, Time-of-Day & Preview API
# -----------------------------------------------------------------------------

func attach_world(main_root: Node3D, chunk_loader: Node3D) -> void:
	_ensure_hud_built()
	_main_root = main_root
	_chunk_loader = chunk_loader
	_ensure_reveal_material()
	_ensure_3d_overlay_built()
	_step_overview_framing(0.0, true)
	refresh_world_bindings()
	if _overlay_root != null:
		_overlay_root.visible = _is_active


func refresh_world_bindings() -> void:
	_update_telemetry_label()
	_sync_expansion_district_visibility()
	if _is_active or _flying_down:
		_apply_building_overlays()


func set_live_beacons(trainers: Array[Dictionary], peers: Array[Dictionary] = []) -> void:
	## Updates live animated pulsing markers (both 2D HUD diamonds and subtle 3D glowing pins)
	## for roaming NYC NPC Trainers (gold/amber) and connected Room Multiplayer Peers (emerald)!
	_live_beacon_specs.clear()
	_live_trainer_count = 0
	_live_peer_count = 0

	for i in range(trainers.size()):
		var raw: Dictionary = trainers[i]
		var pos_v: Variant = raw.get("pos", Vector3.ZERO)
		if not (pos_v is Vector3):
			continue
		var world_p: Vector3 = pos_v as Vector3
		var t_label: String = String(raw.get("label", "")).strip_edges()
		if t_label.is_empty():
			var tn: String = String(raw.get("trainer_name", "TRAINER"))
			var sn: String = String(raw.get("species_name", "SCANMON"))
			t_label = "%s · %s" % [tn, sn]
		var col: Color = raw.get("color", Color("#F5B041")) as Color
		_live_beacon_specs.append({
			"id": String(raw.get("id", "trainer_%d" % i)),
			"kind": "trainer",
			"label": t_label.to_upper(),
			"species_name": String(raw.get("species_name", "")),
			"pos": world_p,
			"color": col,
			"district_id": _infer_district_from_pos(world_p),
			"spawn_pos": Vector3(world_p.x + 3.0, 0.05, world_p.z + 3.0),
		})
		_live_trainer_count += 1

	for j in range(peers.size()):
		var raw_p: Dictionary = peers[j]
		var p_pos_v: Variant = raw_p.get("pos", Vector3.ZERO)
		if not (p_pos_v is Vector3):
			continue
		var peer_p: Vector3 = p_pos_v as Vector3
		var p_label: String = String(raw_p.get("label", "")).strip_edges()
		if p_label.is_empty():
			var pn: String = String(raw_p.get("peer_name", raw_p.get("display_name", "PEER")))
			var ps: String = String(raw_p.get("species_name", "SCANMON"))
			p_label = "%s · %s" % [pn, ps]
		var p_col: Color = raw_p.get("color", Color("#34E89E")) as Color
		_live_beacon_specs.append({
			"id": String(raw_p.get("id", "peer_%d" % j)),
			"kind": "peer",
			"label": p_label.to_upper(),
			"species_name": String(raw_p.get("species_name", "")),
			"pos": peer_p,
			"color": p_col,
			"district_id": _infer_district_from_pos(peer_p),
			"spawn_pos": Vector3(peer_p.x - 3.0, 0.05, peer_p.z + 3.0),
		})
		_live_peer_count += 1

	_sync_live_beacon_3d_pins()
	_update_presence_chip()
	if _is_active or visible:
		_update_callout_projections()


func get_live_beacon_count() -> int:
	return _live_beacon_specs.size()


func get_projected_live_beacons() -> Array[Dictionary]:
	if _callout_overlay == null:
		return []
	return _callout_overlay.live_beacons.duplicate(true)


func set_time_of_day_preset(preset: String, emit_signal_flag: bool = false) -> void:
	var norm: String = preset.strip_edges().to_lower()
	if norm != "noon" and norm != "sunset" and norm != "twilight":
		norm = "noon"
	_current_time_of_day = norm
	for k in _tod_buttons.keys():
		var btn: Button = _tod_buttons[k]
		if btn != null and is_instance_valid(btn):
			_style_segment_button(btn, String(k) == norm)
	if emit_signal_flag:
		map_pulse_triggered.emit()
		time_of_day_requested.emit(norm)


func get_time_of_day_preset() -> String:
	return _current_time_of_day


func set_map_mode(mode: String) -> void:
	_ensure_hud_built()
	var norm: String = MODE_ATLAS if mode.strip_edges().to_lower() == MODE_ATLAS else MODE_LOCAL
	_map_mode = norm
	var is_atlas: bool = (_map_mode == MODE_ATLAS)
	if _mode_btn_local != null:
		_style_segment_button(_mode_btn_local, not is_atlas)
	if _mode_btn_atlas != null:
		_style_segment_button(_mode_btn_atlas, is_atlas)
	if _continent_selector_panel != null:
		_continent_selector_panel.visible = is_atlas
	if _atlas_hero_card != null:
		_atlas_hero_card.visible = is_atlas
	if _atlas_hero_lumi != null:
		_atlas_hero_lumi.set_process(is_atlas)
	if _local_header_box != null:
		_local_header_box.visible = not is_atlas
	if _atlas_header_box != null:
		_atlas_header_box.visible = is_atlas
	_apply_map_chrome_theme(is_atlas)
	if _world_disc != null and is_instance_valid(_world_disc):
		if is_atlas:
			_world_disc.ensure_built()
			var peer_counts: Dictionary = {}
			if _live_peer_count > 0:
				peer_counts["nyc_manhattan_lower"] = _live_peer_count
			_world_disc.set_peer_counts(peer_counts)
			if _main_root != null and "active_city_id" in _main_root:
				_atlas_active_city_id = CityRegistryCls.normalize_city_id(String(_main_root.get("active_city_id")))
			if _atlas_focused_city_id.is_empty():
				_atlas_focused_city_id = _atlas_active_city_id
			focus_atlas_city(_atlas_focused_city_id, false)
		_world_disc.visible = is_atlas
	if is_atlas:
		if _detail_card != null:
			_detail_card.visible = false
		if _bottom_hint_lbl != null:
			_bottom_hint_lbl.visible = false
		if _is_active:
			_apply_atlas_golden_environment()
			_position_atlas_camera(_atlas_hero_card != null and _atlas_hero_card.visible)
	else:
		if _is_active:
			_apply_tactical_world_environment(_overlay_alpha)
			_position_overview_camera()
		_refresh_detail_card_for_selected()
	_sync_ultrawide_map_layout()
	if _is_active or visible:
		_update_callout_projections()


func focus_atlas_city(city_id: String, smooth_orbit: bool = true) -> void:
	## Focuses a destination on the 3D World Atlas: spring-lifts its 3D wedge, smoothly orbits the camera
	## to present that miniature city heroically in front, and updates the Destination Hero Briefing Card!
	var norm_cid: String = CityRegistryCls.normalize_city_id(city_id)
	_atlas_focused_city_id = norm_cid
	if _world_disc != null and is_instance_valid(_world_disc):
		_world_disc.ensure_built()
		_world_disc.set_selected_city(norm_cid)
		_world_disc.set_hovered_city(norm_cid)
		var w_ang: float = _world_disc.get_wedge_mid_angle(norm_cid)
		# Place camera along the wedge's outward normal (+0.28 rad slight 3/4 heroic offset!)
		_atlas_target_yaw_rad = atan2(cos(w_ang), sin(w_ang)) + 0.24
		if smooth_orbit:
			_atlas_focus_orbit_active = true
		else:
			_atlas_focus_orbit_active = false
	_refresh_atlas_hero_card()
	_sync_atlas_city_button_highlights()
	if _is_active or visible:
		_update_callout_projections()


func get_focused_atlas_city_id() -> String:
	return _atlas_focused_city_id


func set_companion_form(form_id: String) -> void:
	if _atlas_hero_lumi != null and is_instance_valid(_atlas_hero_lumi):
		_atlas_hero_lumi.set_form(form_id)


func get_floating_world_disc() -> FloatingDiscCls:
	_ensure_3d_overlay_built()
	if _world_disc != null and is_instance_valid(_world_disc):
		_world_disc.ensure_built()
	return _world_disc


func set_title_disc_backdrop(enabled: bool) -> void:
	## Optional live Title backdrop orbiting the Floating 14-City Diorama World Disc!
	_title_disc_backdrop_active = enabled
	_ensure_3d_overlay_built()
	if _world_disc == null or not is_instance_valid(_world_disc):
		return
	if enabled:
		if is_inside_tree() and get_viewport() != null:
			var cur_cam := get_viewport().get_camera_3d()
			if cur_cam != null and cur_cam != _map_camera:
				_previous_camera = cur_cam
		_world_disc.ensure_built()
		_world_disc.visible = true
		if _overlay_root != null:
			_overlay_root.visible = true
		if _map_camera != null:
			_map_camera.fov = 42.0
			_map_camera.current = true
		_apply_atlas_golden_environment()
		_position_atlas_camera(false)
	else:
		_world_disc.visible = false
		if not _is_active:
			_restore_world_environment()
			if _overlay_root != null:
				_overlay_root.visible = false
			if _map_camera != null:
				_map_camera.fov = 42.0
				_map_camera.current = false
			_restore_gameplay_camera()


func begin_atlas_cloud_dive(city_id: String) -> void:
	## Smooth 0.9 s cinematic camera dive straight through the golden clouds into the selected city plaza!
	var norm_cid: String = CityRegistryCls.normalize_city_id(city_id)
	map_pulse_triggered.emit()
	if not is_inside_tree() or _map_camera == null or _world_disc == null or not is_instance_valid(_world_disc):
		warp_city_requested.emit(norm_cid)
		return
	_world_disc.ensure_built()
	_world_disc.set_selected_city(norm_cid)
	_atlas_diving = true
	_atlas_dive_elapsed = 0.0
	_atlas_dive_city_id = norm_cid
	_atlas_dive_warped = false
	_dragging_orbit = false
	_atlas_dive_start_pos = _map_camera.global_position if _map_camera.is_inside_tree() else (ATLAS_DISC_ORIGIN + Vector3(0.0, ATLAS_ORBIT_ALT_M, ATLAS_ORBIT_RADIUS_M))
	_atlas_dive_start_target = ATLAS_DISC_ORIGIN
	var wedge_pt: Vector3 = _world_disc.get_wedge_dive_target(norm_cid)
	_atlas_dive_end_target = wedge_pt - Vector3(0.0, 12.0, 0.0)
	_atlas_dive_end_pos = wedge_pt + Vector3(0.0, 2.5, 0.0)
	if _cloud_dive_veil != null:
		_cloud_dive_veil.visible = true
		_cloud_dive_veil.color = Color(1.0, 0.91, 0.78, 0.0)


func is_atlas_diving() -> bool:
	return _atlas_diving


func set_atlas_preview_state(
	orbit_yaw_deg: float = -34.0,
	hovered_city: String = "nyc_manhattan_lower",
	shader_time: float = 2.4,
	hide_drawer: bool = false
) -> void:
	## Deterministic Metal 4 capture helper for the Floating 14-City Diorama World Disc above golden clouds!
	_ensure_hud_built()
	_flying_down = false
	_atlas_diving = false
	_scan_wave_playing = false
	_is_active = true
	visible = true
	if _hud_layer != null:
		_hud_layer.modulate = Color.WHITE
	if _cloud_dive_veil != null:
		_cloud_dive_veil.visible = false
	_ensure_3d_overlay_built()
	if _overlay_root != null:
		_overlay_root.visible = true
		_overlay_root.scale = Vector3.ONE
	if _map_camera != null:
		_map_camera.current = true
	_atlas_yaw_rad = deg_to_rad(orbit_yaw_deg)
	_atlas_focus_orbit_active = false
	set_map_mode(MODE_ATLAS)
	if _continent_selector_panel != null and hide_drawer:
		_continent_selector_panel.visible = false
	if _atlas_hero_card != null and hide_drawer:
		_atlas_hero_card.visible = false
	if _world_disc != null and is_instance_valid(_world_disc):
		_world_disc.ensure_built()
		if not hovered_city.is_empty():
			focus_atlas_city(hovered_city, false)
			_atlas_yaw_rad = deg_to_rad(orbit_yaw_deg)
		_world_disc.set_preview_time(shader_time)
	_apply_atlas_golden_environment()
	_position_atlas_camera(not hide_drawer)
	_update_callout_projections()


func get_map_mode() -> String:
	return _map_mode


func select_pin(pin_id: String) -> void:
	_ensure_hud_built()
	_selected_pin_id = pin_id.strip_edges()
	if _callout_overlay != null:
		_callout_overlay.selected_id = _selected_pin_id
		_callout_overlay.queue_redraw()
	if not _selected_pin_id.is_empty() and _map_mode == MODE_ATLAS:
		set_map_mode(MODE_LOCAL)
	_refresh_detail_card_for_selected()


func get_selected_pin_id() -> String:
	return _selected_pin_id


func activate(play_scan_wave: bool = true) -> void:
	_ensure_hud_built()
	_flying_down = false
	_atlas_diving = false
	_atlas_dive_city_id = ""
	_atlas_dive_warped = false
	_is_active = true
	visible = true
	if _hud_layer != null:
		_hud_layer.modulate = Color.WHITE
	if _cloud_dive_veil != null and is_instance_valid(_cloud_dive_veil):
		_cloud_dive_veil.visible = false

	_ensure_reveal_material()
	_ensure_3d_overlay_built()
	if _map_camera != null:
		_map_camera.fov = 42.0
	_orbit_yaw_rad = deg_to_rad(OVERVIEW_DEFAULT_YAW_DEG)
	_overview_zoom_scale = 1.0
	_step_overview_framing(0.0, true)
	_sync_expansion_district_visibility()
	_sync_live_beacon_3d_pins()
	_set_nyc_horizon_ring_visible(false)

	# Capture currently active gameplay camera so we can restore it cleanly later
	if is_inside_tree() and get_viewport() != null:
		var cur_cam := get_viewport().get_camera_3d()
		if cur_cam != null and cur_cam != _map_camera:
			_previous_camera = cur_cam

	if _overlay_root != null:
		_overlay_root.visible = true
		_overlay_root.scale = Vector3.ONE
	if _map_camera != null:
		_map_camera.current = true

	_overlay_alpha = 1.0
	if _reveal_mat != null:
		_reveal_mat.set_shader_parameter("u_overlay_alpha", 1.0)
		_reveal_mat.set_shader_parameter("u_time_override", -1.0)
	if _grid_ground_mat != null:
		_grid_ground_mat.set_shader_parameter("u_alpha", 1.0)

	_apply_tactical_world_environment(1.0)
	_apply_building_overlays()
	_position_overview_camera()
	_update_telemetry_label()
	_update_presence_chip()
	_selected_pin_id = ""
	if _callout_overlay != null:
		_callout_overlay.selected_id = ""
		_callout_overlay.hovered_id = ""
	set_map_mode(MODE_LOCAL)

	# Always open Local Map cleanly revealed (no jarring half-clipped 2.6s scan wave blanking out blocks!)
	_scan_wave_playing = false
	_scan_radius_m = SCAN_WAVE_MAX_RADIUS_M
	if _reveal_mat != null:
		_reveal_mat.set_shader_parameter("u_reveal_radius", _scan_radius_m)
	_update_scan_wave_hud()

	_update_callout_projections()


func deactivate(restore_player_camera: bool = true) -> void:
	_flying_down = false
	_atlas_diving = false
	_atlas_dive_city_id = ""
	_atlas_dive_warped = false
	_title_disc_backdrop_active = false
	_is_active = false
	_scan_wave_playing = false
	_dragging_orbit = false
	visible = false

	if _hud_layer != null and is_instance_valid(_hud_layer):
		_hud_layer.modulate = Color.WHITE
	if _cloud_dive_veil != null and is_instance_valid(_cloud_dive_veil):
		_cloud_dive_veil.visible = false
	if _world_disc != null and is_instance_valid(_world_disc):
		_world_disc.visible = false
		_world_disc.set_hovered_city("")
		_world_disc.set_selected_city("")
	if _atlas_hero_lumi != null and is_instance_valid(_atlas_hero_lumi):
		_atlas_hero_lumi.set_process(false)

	_restore_world_environment()
	_set_nyc_horizon_ring_visible(true)
	_clear_building_overlays()
	if _overlay_root != null and is_instance_valid(_overlay_root):
		_overlay_root.visible = false
	if _map_camera != null and is_instance_valid(_map_camera):
		_map_camera.fov = 42.0
		_map_camera.current = false

	if restore_player_camera:
		_restore_gameplay_camera()


func refresh_saved_world_environment() -> void:
	## Called whenever live city Time-of-Day updates while the Map/Atlas is open,
	## refreshing our restore snapshot so exiting the Map NEVER clobbers the newly chosen TOD!
	if not _is_active and not _title_disc_backdrop_active:
		return
	var we := _find_world_environment()
	if we != null and we.environment != null:
		var env := we.environment
		_saved_env_fog_enabled = env.fog_enabled
		_saved_env_fog_density = env.fog_density
		_saved_env_fog_color = env.fog_light_color
		if env.sky != null and env.sky.sky_material != null and not bool(env.sky.sky_material.get_meta("is_atlas_sky", false)):
			_saved_sky_mat = env.sky.sky_material
	var sun := _find_sun_light()
	if sun != null:
		_saved_sun_rot = sun.rotation_degrees
		_saved_sun_col = sun.light_color
		_saved_sun_energy = sun.light_energy
	_env_saved = true
	if _map_mode == MODE_ATLAS or _title_disc_backdrop_active:
		_apply_atlas_golden_environment()
	elif _is_active:
		_apply_tactical_world_environment(_overlay_alpha)


func replay_scan_wave() -> void:
	_scan_wave_playing = true
	_scan_wave_elapsed = 0.0
	_scan_radius_m = 0.0
	_overlay_alpha = 1.0
	_apply_building_overlays()
	if _reveal_mat != null:
		_reveal_mat.set_shader_parameter("u_reveal_origin", Vector3.ZERO)
		_reveal_mat.set_shader_parameter("u_reveal_radius", 0.0)
		_reveal_mat.set_shader_parameter("u_overlay_alpha", 1.0)
		_reveal_mat.set_shader_parameter("u_time_override", -1.0)
	_update_scan_wave_hud()
	map_pulse_triggered.emit()


func begin_fly_down(target_pos: Vector3, on_complete: Callable = Callable()) -> void:
	## Exponential ease-out 1.6s orbital dive from overview altitude down to street level
	## (altitude 6m, pitch 16°) while fading `u_overlay_alpha: 1 -> 0` and clearing
	## building `material_overlay = null` cleanly before handing camera back to PlayerController!
	_ensure_3d_overlay_built()
	if _map_camera == null:
		_clear_building_overlays()
		_restore_gameplay_camera()
		if on_complete.is_valid():
			on_complete.call()
		return

	_is_active = true
	_flying_down = true
	_fly_elapsed = 0.0
	_scan_wave_playing = false
	_dragging_orbit = false
	_fly_on_complete = on_complete

	_map_camera.current = true
	_fly_start_pos = _map_camera.global_position if _map_camera.is_inside_tree() else _compute_overview_cam_pos()
	_fly_start_target = _cur_overview_center

	# End at street level: altitude 6.0m, pitch 16° downward looking smoothly at spawn target
	var end_alt_m: float = 6.0
	var end_target := Vector3(target_pos.x, target_pos.y + 1.15, target_pos.z)
	var horiz_standoff: float = (end_alt_m - end_target.y) / tan(deg_to_rad(16.0))
	var approach_dir := Vector3(-0.52, 0.0, -0.85).normalized()
	_fly_end_target = end_target
	_fly_end_pos = Vector3(
		end_target.x + approach_dir.x * horiz_standoff,
		end_alt_m,
		end_target.z + approach_dir.z * horiz_standoff
	)
	map_pulse_triggered.emit()


func set_preview_state(
	reveal_radius: float = 165.0,
	orbit_yaw_deg: float = OVERVIEW_DEFAULT_YAW_DEG,
	shader_time: float = 1.15
) -> void:
	## Deterministic Metal 4 screenshot capture helper: freezes the orbital camera,
	## architectural wavefront radius, shader time, and projected 2D callout + beacon tags!
	_ensure_hud_built()
	_flying_down = false
	_scan_wave_playing = false
	_is_active = true
	visible = true
	if _hud_layer != null:
		_hud_layer.modulate = Color.WHITE

	_ensure_reveal_material()
	_ensure_3d_overlay_built()
	_step_overview_framing(0.0, true)
	_sync_expansion_district_visibility()
	_sync_live_beacon_3d_pins()

	_orbit_yaw_rad = deg_to_rad(orbit_yaw_deg)
	_overview_zoom_scale = 1.0
	_orbit_time = shader_time
	_scan_radius_m = clampf(reveal_radius, 0.0, 560.0)
	_overlay_alpha = 1.0
	_set_nyc_horizon_ring_visible(false)

	if _overlay_root != null:
		_overlay_root.visible = true
		_overlay_root.scale = Vector3.ONE
	if _map_camera != null:
		_map_camera.current = true

	_apply_tactical_world_environment(1.0)
	_apply_building_overlays()
	if _grid_ground_mat != null:
		_grid_ground_mat.set_shader_parameter("u_alpha", 1.0)
	if _reveal_mat != null:
		_reveal_mat.set_shader_parameter("u_reveal_origin", Vector3.ZERO)
		_reveal_mat.set_shader_parameter("u_reveal_radius", _scan_radius_m)
		_reveal_mat.set_shader_parameter("u_overlay_alpha", 1.0)
		_reveal_mat.set_shader_parameter("u_time_override", shader_time)

	_position_overview_camera()
	_animate_3d_pillars(shader_time)
	_update_telemetry_label()
	_update_presence_chip()
	_update_scan_wave_hud()
	_selected_pin_id = ""
	if _callout_overlay != null:
		_callout_overlay.selected_id = ""
		_callout_overlay.hovered_id = ""
	set_map_mode(MODE_LOCAL)
	_update_callout_projections()


func get_map_camera() -> Camera3D:
	return _map_camera


func get_overlay_root() -> Node3D:
	return _overlay_root


func get_reveal_material() -> ShaderMaterial:
	_ensure_reveal_material()
	return _reveal_mat


func get_habitat_pillars() -> Array[Dictionary]:
	return _pillar_records.duplicate()


func get_projected_callouts() -> Array[Dictionary]:
	if _callout_overlay == null:
		return []
	return _callout_overlay.callouts.duplicate(true)


func get_tracked_subchunk_count() -> int:
	return _tracked_subchunks.size()


func is_flying_down() -> bool:
	return _flying_down


func get_telemetry_summary() -> Dictionary:
	var bldgs: int = 0
	var hyds: int = 0
	var trees: int = 0
	var chunks: int = 0
	if _chunk_loader != null and "loaded_chunks" in _chunk_loader:
		var lc: Variant = _chunk_loader.get("loaded_chunks")
		if typeof(lc) == TYPE_DICTIONARY:
			var d: Dictionary = lc
			chunks = d.size()
			for k in d.keys():
				var st: Variant = d[k]
				if typeof(st) == TYPE_DICTIONARY:
					var sd: Dictionary = st
					bldgs += int(sd.get("buildings_count", 0))
					hyds += int(sd.get("dep_hydrants_count", 0))
					trees += int(sd.get("street_trees_count", 0))
	if chunks == 0:
		return {"buildings": 79, "hydrants": 34, "trees": 128, "chunks": 2}
	return {"buildings": bldgs, "hydrants": hyds, "trees": trees, "chunks": chunks}


# -----------------------------------------------------------------------------
# Camera Choreography, Dynamic 4-District Framing & Fly-Down Math
# -----------------------------------------------------------------------------

func _get_loaded_chunk_count() -> int:
	if _chunk_loader != null and "loaded_chunks" in _chunk_loader:
		var lc: Variant = _chunk_loader.get("loaded_chunks")
		if typeof(lc) == TYPE_DICTIONARY:
			return (lc as Dictionary).size()
	return 2


func _is_four_district_mode() -> bool:
	return _get_loaded_chunk_count() > 2


func _step_overview_framing(delta: float, snap: bool) -> void:
	var expanded := _is_four_district_mode()
	var tgt_center: Vector3 = OVERVIEW_4D_CENTER if expanded else OVERVIEW_CENTER
	var tgt_alt: float = OVERVIEW_4D_ALTITUDE_M if expanded else OVERVIEW_ALTITUDE_M
	var tgt_rad: float = OVERVIEW_4D_ORBIT_RADIUS_M if expanded else OVERVIEW_ORBIT_RADIUS_M
	if snap or delta <= 0.0:
		_cur_overview_center = tgt_center
		_cur_overview_alt_m = tgt_alt
		_cur_overview_radius_m = tgt_rad
	else:
		var w: float = clampf(delta * 4.2, 0.0, 1.0)
		_cur_overview_center = _cur_overview_center.lerp(tgt_center, w)
		_cur_overview_alt_m = lerpf(_cur_overview_alt_m, tgt_alt, w)
		_cur_overview_radius_m = lerpf(_cur_overview_radius_m, tgt_rad, w)


func _compute_overview_cam_pos() -> Vector3:
	var z: float = clampf(_overview_zoom_scale, 0.55, 1.45)
	return Vector3(
		_cur_overview_center.x + sin(_orbit_yaw_rad) * _cur_overview_radius_m * z,
		_cur_overview_alt_m * z,
		_cur_overview_center.z + cos(_orbit_yaw_rad) * _cur_overview_radius_m * z
	)


func _position_overview_camera() -> void:
	if _map_camera == null:
		return
	var pos := _compute_overview_cam_pos()
	if _map_camera.is_inside_tree():
		_map_camera.global_position = pos
		_map_camera.look_at(_cur_overview_center, Vector3.UP)
	else:
		_map_camera.position = pos
		_map_camera.look_at_from_position(pos, _cur_overview_center, Vector3.UP)


func _position_atlas_camera(hero_card_open: bool = true) -> void:
	if _map_camera == null:
		return
	var rad: float = ATLAS_ORBIT_RADIUS_M if not hero_card_open else (ATLAS_ORBIT_RADIUS_M + 5.0)
	var alt: float = ATLAS_ORBIT_ALT_M if not hero_card_open else (ATLAS_ORBIT_ALT_M + 2.5)
	var cam_off := Vector3(sin(_atlas_yaw_rad) * rad, alt, cos(_atlas_yaw_rad) * rad)
	var cam_pos: Vector3 = ATLAS_DISC_ORIGIN + cam_off
	# Gently tilt framing slightly downward-offset so the Floating Disc floats proudly ABOVE the bottom ribbon!
	var target: Vector3 = ATLAS_DISC_ORIGIN + Vector3(0.0, -3.4, 0.0)
	if hero_card_open:
		# Subtle shift right in camera target so the disc centers cleanly to the left of the Right Hero Briefing Card!
		var fwd := (target - cam_pos).normalized()
		var right := fwd.cross(Vector3.UP).normalized()
		target += right * 4.2
	if _map_camera.is_inside_tree():
		_map_camera.global_position = cam_pos
		_map_camera.look_at(target, Vector3.UP)
	else:
		_map_camera.position = cam_pos
		_map_camera.look_at_from_position(cam_pos, target, Vector3.UP)


func _handle_atlas_gui_input(event: InputEvent) -> void:
	if _world_disc == null or not is_instance_valid(_world_disc):
		return
	if event is InputEventKey:
		var ek := event as InputEventKey
		if ek.pressed and not ek.echo:
			if ek.keycode == KEY_ENTER or ek.keycode == KEY_KP_ENTER:
				if not _atlas_focused_city_id.is_empty():
					begin_atlas_cloud_dive(_atlas_focused_city_id)
					accept_event()
					return
			elif ek.keycode == KEY_LEFT or ek.keycode == KEY_RIGHT:
				var order: Array[String] = _world_disc.get_wedge_order()
				order.append("tokyo_shibuya")
				if not order.is_empty():
					var cur_i: int = order.find(_atlas_focused_city_id)
					var step_dir: int = 1 if ek.keycode == KEY_RIGHT else -1
					var next_i: int = posmod((cur_i if cur_i >= 0 else 0) + step_dir, order.size())
					focus_atlas_city(order[next_i], true)
					accept_event()
					return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var hit_cid := _pick_atlas_city_at_screen(mb.position)
				if not hit_cid.is_empty():
					if hit_cid == _atlas_focused_city_id:
						begin_atlas_cloud_dive(hit_cid)
					else:
						focus_atlas_city(hit_cid, true)
					accept_event()
					return
				_dragging_orbit = true
				_atlas_focus_orbit_active = false
				_drag_moved_px = 0.0
				_last_drag_x = mb.position.x
				accept_event()
			else:
				_dragging_orbit = false
				accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_orbit:
			var dx: float = mm.position.x - _last_drag_x
			_drag_moved_px += absf(dx)
			_last_drag_x = mm.position.x
			_atlas_yaw_rad -= dx * 0.0056
			_position_atlas_camera(_atlas_hero_card != null and _atlas_hero_card.visible)
			_update_callout_projections()
			accept_event()
		else:
			var hov_cid := _pick_atlas_city_at_screen(mm.position)
			var disp_cid := hov_cid if not hov_cid.is_empty() else _atlas_focused_city_id
			if disp_cid != _world_disc.get_hovered_city():
				_world_disc.set_hovered_city(disp_cid)
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not hov_cid.is_empty() else Control.CURSOR_DRAG
				if not hov_cid.is_empty():
					_atlas_focused_city_id = hov_cid
					_refresh_atlas_hero_card()
					_sync_atlas_city_button_highlights()
				_update_callout_projections()


func _pick_atlas_city_at_screen(screen_pos: Vector2) -> String:
	if _callout_overlay != null:
		var hit_pill := _callout_overlay.hit_test_callout(screen_pos)
		if not hit_pill.is_empty():
			return String(hit_pill.get("city_id", ""))
	if _map_camera != null and _map_camera.is_inside_tree() and _world_disc != null:
		var ro: Vector3 = _map_camera.project_ray_origin(screen_pos)
		var rd: Vector3 = _map_camera.project_ray_normal(screen_pos)
		return _world_disc.pick_city_from_ray(ro, rd)
	return ""


func _step_atlas_cloud_dive(delta: float) -> void:
	_atlas_dive_elapsed += delta
	var raw_t: float = clampf(_atlas_dive_elapsed / ATLAS_CLOUD_DIVE_DURATION_S, 0.0, 1.0)
	# Smooth ease-in-out plunge straight into the selected city wedge and through the cloud deck!
	var dive_t: float = raw_t * raw_t * (3.0 - 2.0 * raw_t)
	var cur_pos: Vector3 = _atlas_dive_start_pos.lerp(_atlas_dive_end_pos, dive_t)
	var cur_tgt: Vector3 = _atlas_dive_start_target.lerp(_atlas_dive_end_target, dive_t)
	if _map_camera != null:
		_map_camera.fov = lerpf(42.0, 62.0, dive_t)
		var dive_fwd: Vector3 = cur_tgt - cur_pos
		var safe_up: Vector3 = Vector3.UP
		if dive_fwd.length_squared() > 0.0001:
			if absf(dive_fwd.normalized().dot(Vector3.UP)) > 0.96:
				safe_up = Vector3.FORWARD
		if _map_camera.is_inside_tree():
			_map_camera.global_position = cur_pos
			if dive_fwd.length_squared() > 0.0001:
				_map_camera.look_at(cur_tgt, safe_up)
		else:
			if dive_fwd.length_squared() > 0.0001:
				_map_camera.look_at_from_position(cur_pos, cur_tgt, safe_up)
	if _hud_layer != null:
		_hud_layer.modulate.a = clampf(1.0 - smoothstep(0.0, 0.35, raw_t), 0.0, 1.0)
	if _cloud_dive_veil != null:
		_cloud_dive_veil.visible = true
		var veil_a: float = sin(clampf((raw_t - 0.35) / 0.65, 0.0, 1.0) * PI * 0.5)
		_cloud_dive_veil.color = Color(1.0, 0.92, 0.80, clampf(veil_a * 0.96, 0.0, 0.96))

	if raw_t >= 1.0:
		var dest_cid: String = _atlas_dive_city_id
		_atlas_diving = false
		_atlas_dive_city_id = ""
		if _map_camera != null:
			_map_camera.fov = 42.0
		if _hud_layer != null:
			_hud_layer.modulate.a = 1.0
		if _cloud_dive_veil != null:
			_cloud_dive_veil.visible = false
		deactivate(true)
		if not _atlas_dive_warped and not dest_cid.is_empty():
			_atlas_dive_warped = true
			warp_city_requested.emit(dest_cid)


func _step_fly_down(delta: float) -> void:
	_fly_elapsed += delta
	var raw_t: float = clampf(_fly_elapsed / FLY_DOWN_DURATION_S, 0.0, 1.0)
	var ease_t: float = 1.0 if raw_t >= 1.0 else (1.0 - pow(2.0, -9.0 * raw_t))
	var rot_arc: float = sin(raw_t * PI) * 14.0

	var cur_pos := _fly_start_pos.lerp(_fly_end_pos, ease_t)
	cur_pos.x += rot_arc
	var cur_target := _fly_start_target.lerp(_fly_end_target, ease_t)

	if _map_camera != null:
		if _map_camera.is_inside_tree():
			_map_camera.global_position = cur_pos
			_map_camera.look_at(cur_target, Vector3.UP)
		else:
			_map_camera.look_at_from_position(cur_pos, cur_target, Vector3.UP)

	_overlay_alpha = clampf(1.0 - smoothstep(0.18, 0.92, raw_t), 0.0, 1.0)
	if _reveal_mat != null:
		_reveal_mat.set_shader_parameter("u_overlay_alpha", _overlay_alpha)
	if _grid_ground_mat != null:
		_grid_ground_mat.set_shader_parameter("u_alpha", _overlay_alpha)
	_apply_tactical_world_environment(_overlay_alpha)

	if _hud_layer != null:
		_hud_layer.modulate.a = clampf(1.0 - smoothstep(0.05, 0.55, raw_t), 0.0, 1.0)

	if raw_t >= 1.0:
		var cb := _fly_on_complete
		_fly_on_complete = Callable()
		deactivate(true)
		if cb.is_valid():
			cb.call()


func _restore_gameplay_camera() -> void:
	if _previous_camera != null and is_instance_valid(_previous_camera):
		_previous_camera.current = true
		return
	if _main_root != null and is_instance_valid(_main_root):
		var player_node := _main_root.get_node_or_null("PlayerController")
		if player_node != null:
			var cam := _find_first_camera(player_node)
			if cam != null:
				cam.current = true


static func _find_first_camera(node: Node) -> Camera3D:
	if node is Camera3D:
		return node as Camera3D
	for c in node.get_children():
		var found := _find_first_camera(c)
		if found != null:
			return found
	return null


func _find_world_environment() -> WorldEnvironment:
	if _saved_world_env != null and is_instance_valid(_saved_world_env):
		return _saved_world_env
	if _main_root == null or not is_instance_valid(_main_root):
		return null
	for c in _main_root.get_children():
		if c is WorldEnvironment:
			_saved_world_env = c as WorldEnvironment
			return _saved_world_env
	return null


func _find_sun_light() -> DirectionalLight3D:
	if _saved_sun_light != null and is_instance_valid(_saved_sun_light):
		return _saved_sun_light
	if _main_root == null or not is_instance_valid(_main_root):
		return null
	for c in _main_root.get_children():
		if c is DirectionalLight3D:
			_saved_sun_light = c as DirectionalLight3D
			return _saved_sun_light
	return null


func _save_world_env_once() -> void:
	if _env_saved:
		return
	var we := _find_world_environment()
	if we != null and we.environment != null:
		var env := we.environment
		_saved_env_fog_enabled = env.fog_enabled
		_saved_env_fog_density = env.fog_density
		_saved_env_fog_color = env.fog_light_color
		if env.sky != null and env.sky.sky_material != null and not bool(env.sky.sky_material.get_meta("is_atlas_sky", false)):
			_saved_sky_mat = env.sky.sky_material
	var sun := _find_sun_light()
	if sun != null:
		_saved_sun_rot = sun.rotation_degrees
		_saved_sun_col = sun.light_color
		_saved_sun_energy = sun.light_energy
	_env_saved = true


func _apply_tactical_world_environment(tactical_weight: float) -> void:
	var we := _find_world_environment()
	if we == null or we.environment == null:
		return
	_save_world_env_once()
	var env := we.environment
	if env.sky != null and _saved_sky_mat != null and env.sky.sky_material != _saved_sky_mat:
		env.sky.sky_material = _saved_sky_mat
	var sun := _find_sun_light()
	if sun != null:
		sun.rotation_degrees = _saved_sun_rot
		sun.light_color = _saved_sun_col
		sun.light_energy = _saved_sun_energy
	var w: float = clampf(tactical_weight, 0.0, 1.0)
	env.fog_density = lerpf(_saved_env_fog_density, 0.00032, w)
	env.fog_light_color = _saved_env_fog_color.lerp(Color("#1A2B40"), w * 0.72)


func _apply_atlas_golden_environment() -> void:
	var we := _find_world_environment()
	if we == null or we.environment == null:
		return
	_save_world_env_once()
	var env := we.environment
	env.fog_enabled = true
	env.fog_density = 0.00055
	env.fog_light_color = Color("#F8CDA6")
	if env.sky == null:
		env.sky = Sky.new()
	if _atlas_sky_mat == null:
		var sh: Shader = ResourceLoader.load("res://shaders/painterly_sky.gdshader") as Shader if ResourceLoader.exists("res://shaders/painterly_sky.gdshader") else null
		if sh != null:
			_atlas_sky_mat = ShaderMaterial.new()
			_atlas_sky_mat.shader = sh
			_atlas_sky_mat.set_meta("is_atlas_sky", true)
	if _atlas_sky_mat != null:
		# Always enforce golden cloud-sea sky parameters so Atlas NEVER inherits twilight/storm mutations!
		_atlas_sky_mat.set_shader_parameter("sky_top_color", Color("#3E6BC8"))
		_atlas_sky_mat.set_shader_parameter("sky_mid_color", Color("#8AB6EE"))
		_atlas_sky_mat.set_shader_parameter("sky_horizon_color", Color("#FFD6A8"))
		_atlas_sky_mat.set_shader_parameter("ground_horizon_color", Color("#F5C8A2"))
		_atlas_sky_mat.set_shader_parameter("ground_bottom_color", Color("#9896C4"))
		_atlas_sky_mat.set_shader_parameter("cloud_lit_color", Color("#FFF4DE"))
		_atlas_sky_mat.set_shader_parameter("cloud_shadow_color", Color("#989CC8"))
		_atlas_sky_mat.set_shader_parameter("cloud_density", 0.85)
		_atlas_sky_mat.set_shader_parameter("star_intensity", 0.0)
		_atlas_sky_mat.set_shader_parameter("nebula_intensity", 0.0)
		env.sky.sky_material = _atlas_sky_mat
	var sun := _find_sun_light()
	if sun != null:
		sun.rotation_degrees = Vector3(-28.0, -32.0, 0.0)
		sun.light_color = Color("#FFDEB0")
		sun.light_energy = 1.04


func _set_nyc_horizon_ring_visible(vis: bool) -> void:
	## Hides NYCChunkLoader's bright street-level CityHorizonRing while Tactical Local Map is open
	## so its circular ground skirt never cuts across the seamless TacticalHorizonGridPlane!
	if _chunk_loader != null and is_instance_valid(_chunk_loader) and _chunk_loader.has_method("get_horizon_ring"):
		var hring: Variant = _chunk_loader.call("get_horizon_ring")
		if hring is Node3D and is_instance_valid(hring):
			(hring as Node3D).visible = vis


func _restore_world_environment() -> void:
	if not _env_saved:
		return
	if _saved_world_env != null and is_instance_valid(_saved_world_env) and _saved_world_env.environment != null:
		_saved_world_env.environment.fog_enabled = _saved_env_fog_enabled
		_saved_world_env.environment.fog_density = _saved_env_fog_density
		_saved_world_env.environment.fog_light_color = _saved_env_fog_color
		if _saved_world_env.environment.sky != null and _saved_sky_mat != null:
			_saved_world_env.environment.sky.sky_material = _saved_sky_mat
	if _saved_sun_light != null and is_instance_valid(_saved_sun_light):
		_saved_sun_light.rotation_degrees = _saved_sun_rot
		_saved_sun_light.light_color = _saved_sun_col
		_saved_sun_light.light_energy = _saved_sun_energy
	_env_saved = false


# -----------------------------------------------------------------------------
# Building Subchunk Overlay Binding (Zero Destructive Mutation)
# -----------------------------------------------------------------------------

func _ensure_reveal_material() -> void:
	if _reveal_mat != null:
		return
	if ResourceLoader.exists(HOLO_REVEAL_SHADER_PATH):
		_reveal_shader = ResourceLoader.load(HOLO_REVEAL_SHADER_PATH) as Shader
	if _reveal_shader != null:
		_reveal_mat = ShaderMaterial.new()
		_reveal_mat.shader = _reveal_shader
		_reveal_mat.set_shader_parameter("u_overlay_alpha", 1.0)
		_reveal_mat.set_shader_parameter("u_reveal_origin", Vector3.ZERO)
		_reveal_mat.set_shader_parameter("u_reveal_radius", _scan_radius_m)


func _apply_building_overlays() -> void:
	_ensure_reveal_material()
	if _reveal_mat == null or _chunk_loader == null or not is_instance_valid(_chunk_loader):
		return

	var seen: Dictionary = {}
	for existing in _tracked_subchunks:
		if is_instance_valid(existing):
			seen[existing.get_instance_id()] = true
			existing.material_overlay = _reveal_mat

	if "subchunk_nodes" in _chunk_loader:
		var sc_var: Variant = _chunk_loader.get("subchunk_nodes")
		if typeof(sc_var) == TYPE_DICTIONARY:
			var sc_dict: Dictionary = sc_var
			for key in sc_dict.keys():
				var node_v: Variant = sc_dict[key]
				if node_v is MeshInstance3D:
					var mi := node_v as MeshInstance3D
					var iid: int = mi.get_instance_id()
					if not seen.has(iid):
						seen[iid] = true
						_tracked_subchunks.append(mi)
					mi.material_overlay = _reveal_mat


func _clear_building_overlays() -> void:
	for mi in _tracked_subchunks:
		if is_instance_valid(mi) and mi.material_overlay == _reveal_mat:
			mi.material_overlay = null
	_tracked_subchunks.clear()


# -----------------------------------------------------------------------------
# 3D Tactical Map Overlays (Light Pillars + 4-District Vectors + Live Pin Beacons)
# -----------------------------------------------------------------------------

func _ensure_3d_overlay_built() -> void:
	if _overlay_root != null and is_instance_valid(_overlay_root):
		return
	if _main_root == null or not is_instance_valid(_main_root):
		return

	_overlay_root = Node3D.new()
	_overlay_root.name = "TacticalMap3DOverlay"
	_overlay_root.visible = false
	_main_root.add_child(_overlay_root)

	# 1. High-altitude tactical Camera3D (far = 1600m to cleanly cover all 4 Manhattan districts!)
	_map_camera = Camera3D.new()
	_map_camera.name = "MapOverviewCamera"
	_map_camera.fov = 42.0
	_map_camera.near = 0.5
	_map_camera.far = 1600.0
	_map_camera.current = false
	_overlay_root.add_child(_map_camera)

	# 1B. Seamless Dark-Slate Tactical Blueprint Ground Grid extending across Greater NYC (pure ArrayMesh, 0 raw primitives!)
	var grid_mi := MeshInstance3D.new()
	grid_mi.name = "TacticalHorizonGridPlane"
	grid_mi.mesh = _build_tactical_ground_mesh(2400.0)
	grid_mi.position = Vector3(0.0, -0.22, 70.0)
	var grid_sh := Shader.new()
	grid_sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
uniform float u_alpha = 1.0;
varying vec3 v_wp;
void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 g_minor = abs(fract(v_wp.xz / 18.0) - 0.5) * 2.0;
	vec2 g_major = abs(fract(v_wp.xz / 72.0) - 0.5) * 2.0;
	float l_minor = max(smoothstep(0.955, 0.995, g_minor.x), smoothstep(0.955, 0.995, g_minor.y));
	float l_major = max(smoothstep(0.965, 0.998, g_major.x), smoothstep(0.965, 0.998, g_major.y));
	float dist = length(v_wp.xz - vec2(0.0, 65.0));
	float inner_zone = 1.0 - smoothstep(260.0, 440.0, dist);
	float rad_fade = 1.0 - smoothstep(540.0, 1120.0, dist);
	vec3 base_slate = mix(vec3(0.048, 0.068, 0.104), vec3(0.068, 0.098, 0.146), inner_zone);
	vec3 grid_tint = mix(vec3(0.14, 0.30, 0.44), vec3(0.24, 0.52, 0.72), inner_zone);
	vec3 col = base_slate + grid_tint * (l_minor * 0.22 + l_major * 0.62);
	ALBEDO = col;
	ALPHA = clamp((0.90 + l_major * 0.10) * rad_fade * u_alpha, 0.0, 0.96);
}
"""
	_grid_ground_mat = ShaderMaterial.new()
	_grid_ground_mat.shader = grid_sh
	grid_mi.material_override = _grid_ground_mat
	_overlay_root.add_child(grid_mi)

	# 1C. Smoothly Faded Outer Greater Manhattan City Silhouette Ring on Tactical Map
	#     Eliminates any cliff-edge drop-off around the 4 active districts (1 batched draw call, 0 raw primitives!).
	var outer_city_mi := MeshInstance3D.new()
	outer_city_mi.name = "TacticalOuterCityBackdrop"
	outer_city_mi.mesh = _build_tactical_outer_city_mesh()
	outer_city_mi.position = Vector3(0.0, -0.15, 65.0)
	var outer_city_mat := StandardMaterial3D.new()
	outer_city_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outer_city_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	outer_city_mat.vertex_color_use_as_albedo = true
	outer_city_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	outer_city_mi.material_override = outer_city_mat
	_overlay_root.add_child(outer_city_mi)

	# 2. Vertical Translucent Habitat Light Pillars (4 Core Pillars + Dynamic West Village & Astor Place)
	var pillars_group := Node3D.new()
	pillars_group.name = "HabitatLightPillars"
	_overlay_root.add_child(pillars_group)
	_pillar_records.clear()
	_expansion_pillar_records.clear()

	var pillar_beam_shader := Shader.new()
	pillar_beam_shader.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
uniform vec3 u_beam_color = vec3(0.32, 0.78, 0.95);
uniform float u_intensity = 1.85;
uniform float u_time = 0.0;
void fragment() {
	float h_from_base = clamp(1.0 - UV.y, 0.0, 1.0);
	float v_fade = pow(1.0 - h_from_base, 1.20) * smoothstep(0.0, 0.03, h_from_base);
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge_soft = smoothstep(0.05, 0.55, ndotv);
	float scan_pulse = 0.80 + 0.20 * sin(h_from_base * 22.0 - u_time * 4.2);
	float band = smoothstep(0.80, 0.99, sin(h_from_base * 12.0 - u_time * 2.4)) * 0.55;
	ALBEDO = u_beam_color * (u_intensity + band) * scan_pulse;
	ALPHA = clamp(v_fade * edge_soft * (0.76 + band * 0.24), 0.0, 0.94);
}
"""

	for spec in HABITAT_SPECS:
		_pillar_records.append(_create_pillar_node(pillars_group, spec, pillar_beam_shader))

	for exp_spec in EXPANSION_DISTRICT_SPECS:
		var exp_rec := _create_pillar_node(pillars_group, exp_spec, pillar_beam_shader)
		(exp_rec["root"] as Node3D).visible = _is_four_district_mode()
		_expansion_pillar_records.append(exp_rec)

	# 3. Glowing 4-District Avenue Splines & Perimeter Frames (single batched ArrayMesh!)
	var vectors_mi := MeshInstance3D.new()
	vectors_mi.name = "TacticalDistrictVectors"
	vectors_mi.mesh = _build_avenue_splines_and_perimeters_mesh()
	vectors_mi.position = Vector3(0.0, 0.52, 0.0)
	var vec_shader := Shader.new()
	vec_shader.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
uniform float u_time = 0.0;
void fragment() {
	float pulse = 0.78 + 0.22 * sin(UV.x * 1.4 - u_time * 3.6);
	float packet = smoothstep(0.92, 0.995, sin(UV.x * 0.42 - u_time * 2.2)) * 0.75;
	ALBEDO = COLOR.rgb * (1.28 * pulse + packet);
	ALPHA = clamp(COLOR.a * (0.76 + 0.24 * pulse), 0.0, 0.96);
}
"""
	_vector_mat = ShaderMaterial.new()
	_vector_mat.shader = vec_shader
	vectors_mi.material_override = _vector_mat
	_overlay_root.add_child(vectors_mi)

	# 4. Pooled 3D Glowing Pin Beacons for Live NPC Trainers & Room Multiplayer Peers
	_live_beacon_3d_group = Node3D.new()
	_live_beacon_3d_group.name = "LiveEntityBeacons"
	_overlay_root.add_child(_live_beacon_3d_group)
	_live_beacon_3d_pool.clear()
	_sync_live_beacon_3d_pins()

	# 5. Phase 2 Floating 14-City Diorama World Disc Above Golden Cloud Sea (elevated at y=620m, 0 colliders!)
	_world_disc = FloatingDiscCls.new()
	_world_disc.name = "FloatingWorldDisc"
	_world_disc.position = ATLAS_DISC_ORIGIN
	_world_disc.visible = false
	_overlay_root.add_child(_world_disc)


func _create_pillar_node(parent_group: Node3D, spec: Dictionary, beam_shader: Shader) -> Dictionary:
	var p_pos: Vector3 = spec["pos"]
	var p_col: Color = spec["color"]
	var p_h: float = float(spec["pillar_height"])

	var p_root := Node3D.new()
	p_root.name = "Pillar_%s" % String(spec["id"])
	p_root.position = p_pos
	parent_group.add_child(p_root)

	var outer_mi := MeshInstance3D.new()
	outer_mi.name = "BeamOuter"
	var outer_cyl := CylinderMesh.new()
	outer_cyl.top_radius = 0.42
	outer_cyl.bottom_radius = 2.25
	outer_cyl.height = p_h
	outer_cyl.radial_segments = 16
	outer_cyl.cap_top = false
	outer_cyl.cap_bottom = false
	outer_mi.mesh = outer_cyl
	outer_mi.position = Vector3(0.0, p_h * 0.5, 0.0)
	var outer_mat := ShaderMaterial.new()
	outer_mat.shader = beam_shader
	outer_mat.set_shader_parameter("u_beam_color", Vector3(p_col.r, p_col.g, p_col.b))
	outer_mat.set_shader_parameter("u_intensity", 1.85)
	outer_mi.material_override = outer_mat
	p_root.add_child(outer_mi)

	var core_mi := MeshInstance3D.new()
	core_mi.name = "BeamCore"
	var core_cyl := CylinderMesh.new()
	core_cyl.top_radius = 0.14
	core_cyl.bottom_radius = 0.52
	core_cyl.height = p_h
	core_cyl.radial_segments = 10
	core_cyl.cap_top = false
	core_cyl.cap_bottom = false
	core_mi.mesh = core_cyl
	core_mi.position = Vector3(0.0, p_h * 0.5, 0.0)
	var core_col := p_col.lerp(Color.WHITE, 0.55)
	var core_mat := ShaderMaterial.new()
	core_mat.shader = beam_shader
	core_mat.set_shader_parameter("u_beam_color", Vector3(core_col.r, core_col.g, core_col.b))
	core_mat.set_shader_parameter("u_intensity", 2.45)
	core_mi.material_override = core_mat
	p_root.add_child(core_mi)

	var rings_mi := MeshInstance3D.new()
	rings_mi.name = "GroundConcentricRings"
	rings_mi.mesh = _build_pillar_ground_rings_mesh()
	rings_mi.position = Vector3(0.0, 0.36, 0.0)
	rings_mi.material_override = _make_unshaded_mat(Color(p_col.r, p_col.g, p_col.b, 0.90))
	p_root.add_child(rings_mi)

	var pulse_ring_mi := MeshInstance3D.new()
	pulse_ring_mi.name = "PulseRing"
	pulse_ring_mi.mesh = _build_flat_annulus(7.8, 8.45, 36)
	pulse_ring_mi.position = Vector3(0.0, 0.42, 0.0)
	var pulse_mat := _make_unshaded_mat(Color(core_col.r, core_col.g, core_col.b, 0.72))
	pulse_ring_mi.material_override = pulse_mat
	p_root.add_child(pulse_ring_mi)

	var crown_mi := MeshInstance3D.new()
	crown_mi.name = "BeaconCrown"
	crown_mi.mesh = _build_beacon_diamond_mesh(1.55)
	crown_mi.position = Vector3(0.0, p_h - 3.0, 0.0)
	crown_mi.material_override = _make_unshaded_mat(Color(core_col.r, core_col.g, core_col.b, 0.96))
	p_root.add_child(crown_mi)

	return {
		"spec": spec,
		"root": p_root,
		"outer_mat": outer_mat,
		"core_mat": core_mat,
		"pulse_ring": pulse_ring_mi,
		"pulse_mat": pulse_mat,
		"crown": crown_mi,
	}


func _sync_expansion_district_visibility() -> void:
	var show_exp := _is_four_district_mode()
	for rec in _expansion_pillar_records:
		var rnode: Node3D = rec["root"]
		if rnode != null and is_instance_valid(rnode):
			rnode.visible = show_exp


func _sync_live_beacon_3d_pins() -> void:
	if _live_beacon_3d_group == null or not is_instance_valid(_live_beacon_3d_group):
		return
	var needed: int = _live_beacon_specs.size()
	while _live_beacon_3d_pool.size() < needed:
		var idx: int = _live_beacon_3d_pool.size()
		var pin_root := Node3D.new()
		pin_root.name = "LivePin_%02d" % idx
		pin_root.visible = false
		_live_beacon_3d_group.add_child(pin_root)

		var spire_mi := MeshInstance3D.new()
		spire_mi.name = "PinSpire"
		spire_mi.mesh = _build_tapered_spire_mesh(0.42, 0.08, 16.0, 8)
		var spire_mat := _make_unshaded_mat(Color(0.96, 0.72, 0.28, 0.58))
		spire_mi.material_override = spire_mat
		pin_root.add_child(spire_mi)

		var diamond_mi := MeshInstance3D.new()
		diamond_mi.name = "PinDiamond"
		diamond_mi.mesh = _build_beacon_diamond_mesh(1.22)
		diamond_mi.position = Vector3(0.0, 17.5, 0.0)
		var diamond_mat := _make_unshaded_mat(Color(1.0, 0.86, 0.50, 0.96))
		diamond_mi.material_override = diamond_mat
		pin_root.add_child(diamond_mi)

		var ring_mi := MeshInstance3D.new()
		ring_mi.name = "PinPulseRing"
		ring_mi.mesh = _build_flat_annulus(2.2, 2.85, 24)
		ring_mi.position = Vector3(0.0, 0.48, 0.0)
		var ring_mat := _make_unshaded_mat(Color(0.96, 0.78, 0.36, 0.75))
		ring_mi.material_override = ring_mat
		pin_root.add_child(ring_mi)

		_live_beacon_3d_pool.append({
			"root": pin_root,
			"spire_mat": spire_mat,
			"diamond": diamond_mi,
			"diamond_mat": diamond_mat,
			"ring": ring_mi,
			"ring_mat": ring_mat,
			"base_color": Color("#F5B041"),
		})

	for i in range(_live_beacon_3d_pool.size()):
		var rec: Dictionary = _live_beacon_3d_pool[i]
		var rnode: Node3D = rec["root"]
		if i < needed:
			var sp: Dictionary = _live_beacon_specs[i]
			var wp: Vector3 = sp["pos"] as Vector3
			var col: Color = sp["color"] as Color
			var hi_col: Color = col.lerp(Color.WHITE, 0.35)
			rnode.visible = true
			rnode.position = Vector3(wp.x, 0.0, wp.z)
			rec["base_color"] = col
			(rec["spire_mat"] as StandardMaterial3D).albedo_color = Color(col.r, col.g, col.b, 0.56 * _overlay_alpha)
			(rec["diamond_mat"] as StandardMaterial3D).albedo_color = Color(hi_col.r, hi_col.g, hi_col.b, 0.95 * _overlay_alpha)
			(rec["ring_mat"] as StandardMaterial3D).albedo_color = Color(hi_col.r, hi_col.g, hi_col.b, 0.74 * _overlay_alpha)
		else:
			rnode.visible = false


func _animate_3d_pillars(t: float) -> void:
	if _vector_mat != null:
		_vector_mat.set_shader_parameter("u_time", t)

	var all_pillars: Array[Dictionary] = []
	for r in _pillar_records:
		all_pillars.append(r)
	for er in _expansion_pillar_records:
		if is_instance_valid(er["root"]) and (er["root"] as Node3D).visible:
			all_pillars.append(er)

	for i in range(all_pillars.size()):
		var rec: Dictionary = all_pillars[i]
		var outer_mat: ShaderMaterial = rec["outer_mat"]
		var core_mat: ShaderMaterial = rec["core_mat"]
		outer_mat.set_shader_parameter("u_time", t + float(i) * 0.7)
		core_mat.set_shader_parameter("u_time", t + float(i) * 0.7)

		var crown: MeshInstance3D = rec["crown"]
		if is_instance_valid(crown):
			crown.rotation.y = t * 1.15 + float(i) * 0.9
			var spec: Dictionary = rec["spec"]
			crown.position.y = float(spec["pillar_height"]) - 3.0 + sin(t * 2.2 + float(i)) * 0.85

		var pr: MeshInstance3D = rec["pulse_ring"]
		var pm: StandardMaterial3D = rec["pulse_mat"]
		if is_instance_valid(pr) and pm != null:
			var cyc: float = fmod(t * 0.42 + float(i) * 0.25, 1.0)
			var sc: float = lerpf(0.65, 1.55, cyc)
			pr.scale = Vector3(sc, 1.0, sc)
			var col_cur: Color = pm.albedo_color
			col_cur.a = sin(cyc * PI) * 0.68 * _overlay_alpha
			pm.albedo_color = col_cur

	# Animate subtle glowing 3D live trainer & peer beacon pins
	for j in range(_live_beacon_specs.size()):
		if j >= _live_beacon_3d_pool.size():
			break
		var pin: Dictionary = _live_beacon_3d_pool[j]
		var diam: MeshInstance3D = pin["diamond"]
		if is_instance_valid(diam):
			diam.rotation.y = t * 1.85 + float(j) * 0.8
			diam.position.y = 17.5 + sin(t * 3.1 + float(j)) * 0.9
		var r_mi: MeshInstance3D = pin["ring"]
		var r_mat: StandardMaterial3D = pin["ring_mat"]
		var s_mat: StandardMaterial3D = pin["spire_mat"]
		var d_mat: StandardMaterial3D = pin["diamond_mat"]
		var base_c: Color = pin["base_color"] as Color
		if is_instance_valid(r_mi) and r_mat != null:
			var bcyc: float = fmod(t * 0.68 + float(j) * 0.19, 1.0)
			var bsc: float = lerpf(0.70, 2.25, bcyc)
			r_mi.scale = Vector3(bsc, 1.0, bsc)
			r_mat.albedo_color = Color(base_c.r, base_c.g, base_c.b, sin(bcyc * PI) * 0.78 * _overlay_alpha)
		if s_mat != null:
			s_mat.albedo_color = Color(base_c.r, base_c.g, base_c.b, 0.54 * _overlay_alpha)
		if d_mat != null:
			var hi := base_c.lerp(Color.WHITE, 0.35)
			d_mat.albedo_color = Color(hi.r, hi.g, hi.b, 0.96 * _overlay_alpha)


static func _make_unshaded_mat(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


static func _emit_ribbon(
	st: SurfaceTool,
	a: Vector2,
	b: Vector2,
	half_w: float,
	col: Color,
	u_start: float = 0.0
) -> float:
	var seg := b - a
	var slen: float = seg.length()
	if slen < 0.05:
		return u_start
	var dir := seg / slen
	var perp := Vector2(-dir.y, dir.x) * half_w
	var u_end: float = u_start + slen
	var p0 := Vector3(a.x - perp.x, 0.0, a.y - perp.y)
	var p1 := Vector3(b.x - perp.x, 0.0, b.y - perp.y)
	var p2 := Vector3(b.x + perp.x, 0.0, b.y + perp.y)
	var p3 := Vector3(a.x + perp.x, 0.0, a.y + perp.y)

	st.set_color(col)
	st.set_normal(Vector3.UP)
	st.set_uv(Vector2(u_start, 0.0)); st.add_vertex(p0)
	st.set_uv(Vector2(u_end, 0.0)); st.add_vertex(p1)
	st.set_uv(Vector2(u_end, 1.0)); st.add_vertex(p2)
	st.set_uv(Vector2(u_start, 0.0)); st.add_vertex(p0)
	st.set_uv(Vector2(u_end, 1.0)); st.add_vertex(p2)
	st.set_uv(Vector2(u_start, 1.0)); st.add_vertex(p3)
	return u_end


static func _emit_closed_frame(st: SurfaceTool, corners: Array[Vector2], half_w: float, col: Color) -> void:
	var u: float = 0.0
	var n: int = corners.size()
	for i in range(n):
		u = _emit_ribbon(st, corners[i], corners[(i + 1) % n], half_w, col, u)


static func _build_avenue_splines_and_perimeters_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var wv_frame := Color(0.31, 0.82, 0.61, 0.72)
	var amber_frame := Color(0.95, 0.60, 0.36, 0.80)
	var astor_frame := Color(0.61, 0.48, 1.0, 0.74)
	var cyan_frame := Color(0.32, 0.84, 0.98, 0.80)
	var avenue_col := Color(0.56, 0.90, 1.0, 0.62)
	var spine_col := Color(1.0, 0.78, 0.42, 0.85)

	# 1. Washington Square Park perimeter
	_emit_closed_frame(st, [
		Vector2(-120.0, -120.0),
		Vector2(120.0, -120.0),
		Vector2(120.0, 120.0),
		Vector2(-120.0, 120.0),
	], 0.65, amber_frame)

	# 2. Northern SoHo Cast-Iron perimeter (z = 136..376)
	_emit_closed_frame(st, [
		Vector2(-120.0, 136.0),
		Vector2(120.0, 136.0),
		Vector2(120.0, 376.0),
		Vector2(-120.0, 376.0),
	], 0.72, cyan_frame)

	# 3. West Village / Bleecker Street perimeter (x = -376..-136)
	_emit_closed_frame(st, [
		Vector2(-376.0, -120.0),
		Vector2(-136.0, -120.0),
		Vector2(-136.0, 120.0),
		Vector2(-376.0, 120.0),
	], 0.68, wv_frame)

	# 4. Astor Place / Alamo Plaza perimeter (x = 136..376)
	_emit_closed_frame(st, [
		Vector2(136.0, -120.0),
		Vector2(376.0, -120.0),
		Vector2(376.0, 120.0),
		Vector2(136.0, 120.0),
	], 0.68, astor_frame)

	# 5. Real Manhattan Avenue Splines across all 4 contiguous districts
	var avenues: Array[Array] = [
		[Vector2(-62.4, -121.1), Vector2(120.9, -3.0)],      # Washington Sq North
		[Vector2(-120.7, 17.4), Vector2(40.7, 121.4)],       # Washington Sq South
		[Vector2(19.73, -46.14), Vector2(68.0, -120.0)],     # Fifth Avenue through Arch
		[Vector2(-91.7, 139.8), Vector2(121.8, 277.4)],      # West Houston St
		[Vector2(-21.9, 134.8), Vector2(-121.5, 289.5)],     # West Broadway
		[Vector2(12.9, 228.6), Vector2(72.5, 136.2)],        # Mercer Street
		[Vector2(-352.0, -44.0), Vector2(-148.0, 74.0)],     # Bleecker Street (West Village)
		[Vector2(-264.0, -112.0), Vector2(-186.0, 112.0)],   # 6th Ave / MacDougal corridor
		[Vector2(148.0, -32.0), Vector2(362.0, 56.0)],       # 8th St / Astor Place
		[Vector2(218.0, -112.0), Vector2(288.0, 114.0)],     # Lafayette St / Cooper Sq
	]
	for av in avenues:
		_emit_ribbon(st, av[0] as Vector2, av[1] as Vector2, 0.68, avenue_col, 0.0)

	# 6. Luminous 4-District Corridor Spine linking West Village <-> Wash Sq <-> Astor Place & Northern SoHo
	var u_sp: float = 0.0
	u_sp = _emit_ribbon(st, Vector2(19.73, -46.14), Vector2(0.0, 0.0), 0.52, spine_col, u_sp)
	u_sp = _emit_ribbon(st, Vector2(0.0, 0.0), Vector2(13.8, -11.2), 0.42, Color(0.32, 0.66, 1.0, 0.90), u_sp)
	_emit_ribbon(st, Vector2(0.0, 0.0), Vector2(0.0, 232.0), 0.62, spine_col, u_sp)
	_emit_ribbon(st, Vector2(0.0, 0.0), Vector2(-232.0, 10.0), 0.56, Color(0.36, 0.86, 0.68, 0.82), 0.0)
	_emit_ribbon(st, Vector2(0.0, 0.0), Vector2(246.0, 6.0), 0.56, Color(0.68, 0.54, 1.0, 0.82), 0.0)

	return st.commit()


static func _build_tapered_spire_mesh(bottom_r: float, top_r: float, height: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var b0 := Vector3(cos(a0) * bottom_r, 0.0, sin(a0) * bottom_r)
		var b1 := Vector3(cos(a1) * bottom_r, 0.0, sin(a1) * bottom_r)
		var t0 := Vector3(cos(a0) * top_r, height, sin(a0) * top_r)
		var t1 := Vector3(cos(a1) * top_r, height, sin(a1) * top_r)
		var nrm := Vector3(cos((a0 + a1) * 0.5), 0.0, sin((a0 + a1) * 0.5)).normalized()
		st.set_normal(nrm)
		st.add_vertex(b0); st.add_vertex(b1); st.add_vertex(t1)
		st.add_vertex(b0); st.add_vertex(t1); st.add_vertex(t0)
	return st.commit()


static func _build_flat_annulus(r_in: float, r_out: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p0 := Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
		var p1 := Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
		var p2 := Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out)
		var p3 := Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
		st.set_normal(Vector3.UP)
		st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
		st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p3)
	return st.commit()


static func _build_tactical_ground_mesh(extent: float) -> ArrayMesh:
	var h: float = extent * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p0 := Vector3(-h, 0.0, -h)
	var p1 := Vector3(h, 0.0, -h)
	var p2 := Vector3(h, 0.0, h)
	var p3 := Vector3(-h, 0.0, h)
	st.set_normal(Vector3.UP)
	st.add_vertex(p0)
	st.set_normal(Vector3.UP)
	st.add_vertex(p1)
	st.set_normal(Vector3.UP)
	st.add_vertex(p2)
	st.set_normal(Vector3.UP)
	st.add_vertex(p0)
	st.set_normal(Vector3.UP)
	st.add_vertex(p2)
	st.set_normal(Vector3.UP)
	st.add_vertex(p3)
	return st.commit()


static func _build_tactical_outer_city_mesh() -> ArrayMesh:
	## Smoothly faded Greater Manhattan architectural block ring (r = 355m..840m) for the 3D Tactical Map.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261515
	for i in range(132):
		var a: float = (float(i) / 132.0) * TAU + rng.randf_range(-0.02, 0.02)
		var r: float = rng.randf_range(365.0, 820.0)
		var fade: float = clampf(1.0 - (r - 365.0) / 470.0, 0.12, 0.72)
		var cx: float = cos(a) * r
		var cz: float = sin(a) * r
		var w: float = rng.randf_range(18.0, 44.0)
		var d: float = rng.randf_range(18.0, 42.0)
		var h: float = rng.randf_range(14.0, 68.0) * (1.25 if (absf(cx) < 180.0) else 0.75)
		var c_bot := Color(0.11, 0.17, 0.25, fade * 0.58)
		var c_top := Color(0.24, 0.42, 0.58, fade * 0.78)
		var hx: float = w * 0.5
		var hz: float = d * 0.5
		var b0 := Vector3(cx - hx, 0.0, cz - hz)
		var b1 := Vector3(cx + hx, 0.0, cz - hz)
		var b2 := Vector3(cx + hx, 0.0, cz + hz)
		var b3 := Vector3(cx - hx, 0.0, cz + hz)
		var t0 := Vector3(cx - hx, h, cz - hz)
		var t1 := Vector3(cx + hx, h, cz - hz)
		var t2 := Vector3(cx + hx, h, cz + hz)
		var t3 := Vector3(cx - hx, h, cz + hz)
		var quads: Array = [
			[b0, b1, t1, t0, c_bot, c_top],
			[b1, b2, t2, t1, c_bot, c_top],
			[b2, b3, t3, t2, c_bot, c_top],
			[b3, b0, t0, t3, c_bot, c_top],
			[t0, t1, t2, t3, c_top, c_top],
		]
		for q in quads:
			st.set_color(q[4])
			st.add_vertex(q[0])
			st.set_color(q[4])
			st.add_vertex(q[1])
			st.set_color(q[5])
			st.add_vertex(q[2])
			st.set_color(q[4])
			st.add_vertex(q[0])
			st.set_color(q[5])
			st.add_vertex(q[2])
			st.set_color(q[5])
			st.add_vertex(q[3])
	return st.commit()


static func _build_pillar_ground_rings_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := [[2.5, 3.15], [5.1, 5.55], [8.1, 8.50]]
	var segs: int = 36
	for rs in rings:
		var r_in: float = float(rs[0])
		var r_out: float = float(rs[1])
		for i in range(segs):
			var a0: float = (float(i) / float(segs)) * TAU
			var a1: float = (float(i + 1) / float(segs)) * TAU
			var p0 := Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
			var p1 := Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
			var p2 := Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out)
			var p3 := Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
			st.set_normal(Vector3.UP)
			st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
			st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p3)
	return st.commit()


static func _build_beacon_diamond_mesh(radius: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.0, radius * 1.45, 0.0)
	var bot := Vector3(0.0, -radius * 1.45, 0.0)
	var ring: Array[Vector3] = [
		Vector3(radius, 0.0, 0.0),
		Vector3(0.0, 0.0, radius),
		Vector3(-radius, 0.0, 0.0),
		Vector3(0.0, 0.0, -radius),
	]
	for i in range(4):
		var a := ring[i]
		var b := ring[(i + 1) % 4]
		st.set_normal(Vector3.UP)
		st.add_vertex(top); st.add_vertex(a); st.add_vertex(b)
		st.add_vertex(bot); st.add_vertex(b); st.add_vertex(a)
	return st.commit()


# -----------------------------------------------------------------------------
# Live 2D Projected Map Icon Pins & Macro District Labels (Anti-Overlap v4)
# -----------------------------------------------------------------------------

func _update_callout_projections() -> void:
	if _callout_overlay == null:
		return
	var out: Array[Dictionary] = []
	var live_out: Array[Dictionary] = []
	var macro_out: Array[Dictionary] = []
	if _map_camera == null or not _map_camera.is_inside_tree():
		_callout_overlay.callouts = out
		_callout_overlay.live_beacons = live_out
		_callout_overlay.macro_labels = macro_out
		_callout_overlay.queue_redraw()
		return

	var vp_sz: Vector2 = size if (size.x > 10.0 and size.y > 10.0) else get_viewport_rect().size
	if vp_sz.x < 40.0 or vp_sz.y < 40.0:
		vp_sz = Vector2(1280.0, 800.0)
	if _hud_layer != null and (_hud_layer.size.x < 10.0 or _hud_layer.size != vp_sz):
		_hud_layer.set_deferred("position", Vector2.ZERO)
		_hud_layer.set_deferred("size", vp_sz)
	if _callout_overlay.size.x < 10.0 or _callout_overlay.size != vp_sz:
		_callout_overlay.set_deferred("position", Vector2.ZERO)
		_callout_overlay.set_deferred("size", vp_sz)

	if _map_mode == MODE_ATLAS:
		_update_atlas_callout_projections(vp_sz)
		return

	_callout_overlay.is_atlas_mode = false
	_callout_overlay.atlas_labels = []
	_callout_overlay.atlas_hover_card = {}

	# 1. Macro District Terrain Names (borderless, quiet typography over terrain)
	var is_4d := _is_four_district_mode()
	for ml in MACRO_DISTRICT_LABELS:
		if bool(ml.get("expansion", false)) and not is_4d:
			continue
		var wp: Vector3 = ml["pos"] as Vector3
		if _map_camera.is_position_behind(wp):
			continue
		var sp: Vector2 = _map_camera.unproject_position(wp)
		if sp.x < 96.0 or sp.x > vp_sz.x - 96.0 or sp.y < 110.0 or sp.y > vp_sz.y - 60.0:
			continue
		if _map_mode == MODE_ATLAS and sp.x < 390.0:
			continue
		macro_out.append({
			"id": String(ml["id"]),
			"name": String(ml["name"]),
			"pos": sp,
		})

	# 2. Compact Circular Landmark / District / Habitat Pins (28x28px hit boxes - zero text walls!)
	var active_specs: Array[Dictionary] = []
	for s in HABITAT_SPECS:
		active_specs.append(s)
	if is_4d:
		for es in EXPANSION_DISTRICT_SPECS:
			active_specs.append(es)

	for spec in active_specs:
		var world_anchor: Vector3 = (spec["pos"] as Vector3) + Vector3(0.0, float(spec["tag_y"]), 0.0)
		if _map_camera.is_position_behind(world_anchor):
			continue
		var screen_pt: Vector2 = _map_camera.unproject_position(world_anchor)
		if screen_pt.x < 24.0 or screen_pt.x > vp_sz.x - 24.0 or screen_pt.y < 76.0 or screen_pt.y > vp_sz.y - 36.0:
			continue

		var pin_sz := Vector2(28.0, 28.0)
		var pin_rect := Rect2(screen_pt - pin_sz * 0.5, pin_sz)
		out.append({
			"id": String(spec["id"]),
			"title": String(spec["title"]),
			"category": String(spec.get("category", "LANDMARK")),
			"district_label": String(spec.get("district_label", "Manhattan")),
			"subtitle": String(spec["subtitle"]),
			"district_id": String(spec["district_id"]),
			"spawn_pos": spec["spawn_pos"],
			"color": spec["color"],
			"glyph": String(spec["glyph"]),
			"anchor": screen_pt,
			"hit_rect": pin_rect,
			"visible": true,
		})

	# 3. Compact Circular Pins for Live Roaming Trainers & Connected Peers (24x24px)
	for bspec in _live_beacon_specs:
		var b_world: Vector3 = (bspec["pos"] as Vector3) + Vector3(0.0, 14.0, 0.0)
		if _map_camera.is_position_behind(b_world):
			continue
		var b_pt: Vector2 = _map_camera.unproject_position(b_world)
		if b_pt.x < 24.0 or b_pt.x > vp_sz.x - 24.0 or b_pt.y < 76.0 or b_pt.y > vp_sz.y - 36.0:
			continue

		var b_sz := Vector2(24.0, 24.0)
		var b_rect := Rect2(b_pt - b_sz * 0.5, b_sz)
		var b_kind: String = String(bspec["kind"])
		var d_id: String = String(bspec["district_id"])
		var d_label: String = _human_district_name(d_id)
		var raw_lbl: String = String(bspec["label"])
		var sp_name: String = String(bspec.get("species_name", "Scanmon"))
		var pretty_name: String = raw_lbl.split("·")[0].strip_edges().capitalize()
		var desc_str: String = (
			"Active scout exploring %s with %s." % [d_label, sp_name]
			if b_kind == "peer"
			else "Field trainer patrolling %s with partner %s." % [d_label, sp_name]
		)
		live_out.append({
			"id": String(bspec["id"]),
			"kind": b_kind,
			"category": "SCOUT" if b_kind == "peer" else "TRAINER",
			"title": pretty_name,
			"district_label": d_label,
			"subtitle": desc_str,
			"label": raw_lbl,
			"species_name": sp_name,
			"district_id": d_id,
			"spawn_pos": bspec["spawn_pos"],
			"color": bspec["color"],
			"anchor": b_pt,
			"hit_rect": b_rect,
			"visible": true,
		})

	# Joint 2D Repulsion Solver ensures ZERO overlapping pins & zero overlap with open drawers/cards
	var solver_items: Array[Dictionary] = []
	for ci in range(out.size()):
		solver_items.append({
			"ref_list": "callout",
			"ref_idx": ci,
			"rect": out[ci]["hit_rect"],
			"anchor": out[ci]["anchor"],
			"priority": 2,
		})
	for bi in range(live_out.size()):
		solver_items.append({
			"ref_list": "beacon",
			"ref_idx": bi,
			"rect": live_out[bi]["hit_rect"],
			"anchor": live_out[bi]["anchor"],
			"priority": 1,
		})

	var left_bound: float = 382.0 if _map_mode == MODE_ATLAS else 28.0
	var safe_bounds := Rect2(
		Vector2(left_bound, 92.0),
		Vector2(maxf(200.0, vp_sz.x - left_bound - 28.0), maxf(160.0, vp_sz.y - 148.0))
	)
	if _detail_card != null and is_instance_valid(_detail_card) and _detail_card.visible:
		var dc_rect := _detail_card.get_rect()
		if dc_rect.size.x > 10.0 and dc_rect.size.y > 10.0:
			solver_items.append({
				"ref_list": "hud_obstacle",
				"ref_idx": -1,
				"rect": dc_rect.grow(8.0),
				"priority": 100,
				"fixed": true,
			})

	RepulsionSolver.solve_non_overlapping_rects(solver_items, safe_bounds, 8.0, 24)
	for si in solver_items:
		var ref_l: String = String(si["ref_list"])
		if ref_l == "hud_obstacle":
			continue
		var resolved_r: Rect2 = si["rect"]
		var ridx: int = int(si["ref_idx"])
		if ref_l == "callout":
			out[ridx]["hit_rect"] = resolved_r
		else:
			live_out[ridx]["hit_rect"] = resolved_r

	_callout_overlay.callouts = out
	_callout_overlay.live_beacons = live_out
	_callout_overlay.macro_labels = macro_out
	_callout_overlay.selected_id = "" if _map_mode == MODE_ATLAS else _selected_pin_id
	_callout_overlay.queue_redraw()

	if not _selected_pin_id.is_empty():
		_refresh_detail_card_for_selected()


func get_visible_label_rects() -> Array[Rect2]:
	## Returns all currently drawn Map icon pin rects for 0-overlap verification.
	var rects: Array[Rect2] = []
	if _callout_overlay == null:
		return rects
	if _callout_overlay.is_atlas_mode:
		for al in _callout_overlay.atlas_labels:
			if bool(al.get("visible", false)):
				rects.append(al["hit_rect"] as Rect2)
		return rects
	for item in _callout_overlay.callouts:
		if bool(item.get("visible", false)):
			rects.append(item["hit_rect"] as Rect2)
	for b in _callout_overlay.live_beacons:
		if bool(b.get("visible", false)):
			rects.append(b["hit_rect"] as Rect2)
	return rects


func _update_atlas_callout_projections(vp_sz: Vector2) -> void:
	_callout_overlay.is_atlas_mode = true
	_callout_overlay.callouts = []
	_callout_overlay.live_beacons = []
	_callout_overlay.macro_labels = []
	_callout_overlay.atlas_current_city_id = _atlas_active_city_id
	var atlas_out: Array[Dictionary] = []
	if _world_disc == null or not is_instance_valid(_world_disc) or _map_camera == null:
		_callout_overlay.atlas_labels = atlas_out
		_callout_overlay.atlas_hover_card = {}
		_callout_overlay.queue_redraw()
		return

	var cids: Array[String] = _world_disc.get_wedge_order()
	cids.append("tokyo_shibuya")
	var hov_cid: String = _world_disc.get_hovered_city()
	var focus_cid: String = hov_cid if not hov_cid.is_empty() else _atlas_focused_city_id
	var safe_x: float = DS.compute_safe_margin_x(vp_sz.x, 24.0)
	var right_clear: float = (348.0 + safe_x) if (_atlas_hero_card != null and _atlas_hero_card.visible) else (24.0 + safe_x)

	var solver_items: Array[Dictionary] = []
	for cid in cids:
		var spec := CityRegistryCls.get_city_spec(cid)
		var anc_3d: Vector3 = _world_disc.get_city_label_anchor(cid, 25.5)
		if _map_camera.is_position_behind(anc_3d):
			continue
		var sp: Vector2 = _map_camera.unproject_position(anc_3d)
		if sp.x < 16.0 or sp.x > vp_sz.x - 16.0 or sp.y < 64.0 or sp.y > vp_sz.y - 120.0:
			continue
		var cname: String = String(spec.get("name", cid))
		var b_sz := Vector2(22.0, 22.0)
		var rect := Rect2(sp - b_sz * 0.5, b_sz)
		var idx: int = atlas_out.size()
		atlas_out.append({
			"city_id": cid,
			"name": cname,
			"accent": Color(String(spec.get("accent_hex", "#E8A838"))),
			"anchor": sp,
			"hit_rect": rect,
			"visible": true,
		})
		solver_items.append({
			"ref_idx": idx,
			"rect": rect,
			"anchor": sp,
			"priority": 4 if cid == focus_cid else (2 if cid == _atlas_active_city_id else 1),
		})

	var safe_bounds := Rect2(
		Vector2(safe_x, 72.0),
		Vector2(maxf(200.0, vp_sz.x - safe_x - right_clear), maxf(160.0, vp_sz.y - 210.0))
	)
	RepulsionSolver.solve_non_overlapping_rects(solver_items, safe_bounds, 4.0, 20)
	for si in solver_items:
		var ri: int = int(si["ref_idx"])
		atlas_out[ri]["hit_rect"] = si["rect"]

	_callout_overlay.atlas_labels = atlas_out
	_callout_overlay.hovered_id = focus_cid
	_callout_overlay.selected_id = _atlas_focused_city_id
	_callout_overlay.atlas_hover_card = _world_disc.get_city_hover_summary(focus_cid) if not focus_cid.is_empty() else {}
	_callout_overlay.queue_redraw()


# -----------------------------------------------------------------------------
# SCANMON v4 Minimalist Map & World Atlas HUD Construction
# -----------------------------------------------------------------------------

func _ensure_hud_built() -> void:
	if _hud_built:
		return
	_hud_built = true
	_build_hud()


func _apply_map_chrome_theme(is_light_atlas: bool) -> void:
	## Mirror's Edge Catalyst adaptive chrome: high-key frosted white glass over sunlit golden Atlas sky,
	## crisp architectural dark glass over deep tactical Local Map!
	var bar_bg: Color = DS.LIGHT_GLASS if is_light_atlas else DS.BG_GLASS
	var bar_bd: Color = DS.LIGHT_HAIRLINE_HI if is_light_atlas else DS.HAIRLINE_HI
	if _mode_bar_panel != null:
		_mode_bar_panel.add_theme_stylebox_override("panel", UIKit.make_box(bar_bg, bar_bd, 1, 0, 4, 4))
	if _tod_panel != null:
		_tod_panel.add_theme_stylebox_override("panel", UIKit.make_box(bar_bg, bar_bd, 1, 0, 4, 4))
	_style_segment_button(_mode_btn_local, not is_light_atlas)
	_style_segment_button(_mode_btn_atlas, is_light_atlas)
	for k in _tod_buttons.keys():
		_style_segment_button(_tod_buttons[k] as Button, String(k) == _current_time_of_day)
	for util_btn in [_btn_studio, _btn_close_map]:
		if util_btn == null:
			continue
		var fg: Color = DS.LIGHT_INK if is_light_atlas else DS.INK_PRIMARY
		var hov_bg: Color = DS.SIGNAL if is_light_atlas else DS.INK_PRIMARY
		var hov_fg: Color = Color.WHITE if is_light_atlas else DS.INK_ON_LIGHT
		util_btn.add_theme_color_override("font_color", fg)
		util_btn.add_theme_color_override("font_hover_color", hov_fg)
		util_btn.add_theme_stylebox_override("normal", UIKit.make_box(bar_bg, bar_bd, 1, 0, 12, 6))
		util_btn.add_theme_stylebox_override("hover", UIKit.make_box(hov_bg, hov_bg, 1, 0, 12, 6))
		util_btn.add_theme_stylebox_override("pressed", UIKit.make_box(hov_bg, hov_bg, 1, 0, 12, 6))


func _style_segment_button(btn: Button, active: bool) -> void:
	if btn == null:
		return
	var is_light: bool = (_map_mode == MODE_ATLAS)
	var bg: Color
	var bg_hov: Color
	var fg: Color
	var fg_hov: Color
	if is_light:
		bg = DS.SIGNAL if active else Color(0.0, 0.0, 0.0, 0.0)
		bg_hov = DS.SIGNAL if active else Color(0.08, 0.10, 0.14, 0.08)
		fg = Color.WHITE if active else DS.LIGHT_INK_SUB
		fg_hov = Color.WHITE if active else DS.LIGHT_INK
	else:
		bg = DS.INK_PRIMARY if active else Color(0.0, 0.0, 0.0, 0.0)
		bg_hov = DS.INK_PRIMARY if active else Color(1.0, 1.0, 1.0, 0.10)
		fg = DS.BG_CANVAS if active else DS.INK_SECONDARY
		fg_hov = DS.BG_CANVAS if active else DS.INK_PRIMARY
	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", fg_hov)
	btn.add_theme_color_override("font_pressed_color", fg)
	btn.add_theme_stylebox_override("normal", UIKit.make_box(bg, Color(0, 0, 0, 0), 0, 0, 12, 5))
	btn.add_theme_stylebox_override("hover", UIKit.make_box(bg_hov, Color(0, 0, 0, 0), 0, 0, 12, 5))
	btn.add_theme_stylebox_override("pressed", UIKit.make_box(bg, Color(0, 0, 0, 0), 0, 0, 12, 5))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _make_segment_btn(label_text: String, font_size: int = 10) -> Button:
	var b := Button.new()
	b.text = label_text
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", UIKit.font_medium())
	b.add_theme_font_size_override("font_size", font_size)
	_style_segment_button(b, false)
	return b


func _build_hud() -> void:
	_hud_layer = Control.new()
	_hud_layer.name = "MapHUDLayer"
	_hud_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_layer)

	# 1. Full-viewport 2D Projected Icon Pins & Borderless Macro District Names
	_callout_overlay = TacticalCalloutOverlay.new()
	_callout_overlay.name = "TacticalCalloutOverlay"
	_callout_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_layer.add_child(_callout_overlay)

	# 2. Top-Left Unified Mode Switcher (LOCAL MAP | WORLD ATLAS) + Borderless Location Header
	_top_left_stack = VBoxContainer.new()
	_top_left_stack.name = "MapTopLeftStack"
	_top_left_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_left_stack.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_top_left_stack.offset_left = 24.0
	_top_left_stack.offset_top = 20.0
	_top_left_stack.add_theme_constant_override("separation", 12)
	_hud_layer.add_child(_top_left_stack)

	var mode_bar := PanelContainer.new()
	mode_bar.name = "MapModeSwitcher"
	mode_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	mode_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	mode_bar.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(DS.BG_GLASS, DS.HAIRLINE_HI, 1, 0, 4, 4)
	)
	_top_left_stack.add_child(mode_bar)
	_mode_bar_panel = mode_bar

	var mode_hb := HBoxContainer.new()
	mode_hb.add_theme_constant_override("separation", 4)
	mode_bar.add_child(mode_hb)

	_mode_btn_local = _make_segment_btn("LOCAL MAP", 11)
	_mode_btn_local.name = "ModeLocalMapButton"
	_mode_btn_local.pressed.connect(func(): set_map_mode(MODE_LOCAL))
	mode_hb.add_child(_mode_btn_local)

	_mode_btn_atlas = _make_segment_btn("WORLD ATLAS", 11)
	_mode_btn_atlas.name = "ModeWorldAtlasButton"
	_mode_btn_atlas.pressed.connect(func(): set_map_mode(MODE_ATLAS))
	mode_hb.add_child(_mode_btn_atlas)

	# Borderless clean geographic title (zero telemetry boxes, zero dev counts!)
	_local_header_box = VBoxContainer.new()
	_local_header_box.name = "LocalLocationHeader"
	_local_header_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_local_header_box.add_theme_constant_override("separation", 2)
	_top_left_stack.add_child(_local_header_box)

	_header_title_lbl = Label.new()
	_header_title_lbl.text = "New York"
	_header_title_lbl.add_theme_font_override("font", UIKit.font_display_light())
	_header_title_lbl.add_theme_font_size_override("font_size", 28)
	_header_title_lbl.add_theme_color_override("font_color", UIKit.V4_INK_PRIMARY)
	_header_title_lbl.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.88))
	_header_title_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_header_title_lbl.add_theme_constant_override("shadow_outline_size", 4)
	_local_header_box.add_child(_header_title_lbl)

	_header_sub_lbl = Label.new()
	_header_sub_lbl.text = "Lower Manhattan"
	_header_sub_lbl.add_theme_font_override("font", UIKit.font_medium())
	_header_sub_lbl.add_theme_font_size_override("font_size", 12)
	_header_sub_lbl.add_theme_color_override("font_color", UIKit.V4_INK_PRIMARY)
	_header_sub_lbl.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.90))
	_header_sub_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_header_sub_lbl.add_theme_constant_override("shadow_outline_size", 3)
	_local_header_box.add_child(_header_sub_lbl)

	_presence_hint_lbl = Label.new()
	_presence_hint_lbl.text = ""
	_presence_hint_lbl.visible = false
	_presence_hint_lbl.add_theme_font_override("font", UIKit.font_medium())
	_presence_hint_lbl.add_theme_font_size_override("font_size", 11)
	_presence_hint_lbl.add_theme_color_override("font_color", Color(0.961, 0.953, 0.933, 0.88))
	_presence_hint_lbl.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.90))
	_presence_hint_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_presence_hint_lbl.add_theme_constant_override("shadow_outline_size", 3)
	_local_header_box.add_child(_presence_hint_lbl)

	# Unboxed Mirror's Edge Catalyst high-key wide-tracked World Atlas title (shown ONLY in Atlas mode!)
	_atlas_header_box = VBoxContainer.new()
	_atlas_header_box.name = "AtlasUnboxedHeader"
	_atlas_header_box.visible = false
	_atlas_header_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_atlas_header_box.add_theme_constant_override("separation", 5)
	_top_left_stack.add_child(_atlas_header_box)

	var a_title := Label.new()
	a_title.text = "W O R L D   A T L A S"
	a_title.add_theme_font_override("font", UIKit.font_display_light())
	a_title.add_theme_font_size_override("font_size", 22)
	a_title.add_theme_color_override("font_color", DS.LIGHT_INK)
	_atlas_header_box.add_child(a_title)

	var a_rule := ColorRect.new()
	a_rule.custom_minimum_size = Vector2(214.0, 1.0)
	a_rule.color = Color(0.08, 0.10, 0.14, 0.36)
	_atlas_header_box.add_child(a_rule)

	var a_sub := Label.new()
	a_sub.text = "15 GLOBAL CITIES  ·  5 CONTINENTS"
	a_sub.add_theme_font_override("font", UIKit.font_mono())
	a_sub.add_theme_font_size_override("font_size", 10)
	a_sub.add_theme_color_override("font_color", DS.LIGHT_INK_SUB)
	_atlas_header_box.add_child(a_sub)

	# 3. Top-Right Single Clean Utility Row: Time-of-Day Segmented Control + STUDIO + CLOSE [ESC]
	_top_right_hb = HBoxContainer.new()
	_top_right_hb.name = "MapTopRightRow"
	_top_right_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_right_hb.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_top_right_hb.offset_left = -460.0
	_top_right_hb.offset_right = -24.0
	_top_right_hb.offset_top = 20.0
	_top_right_hb.alignment = BoxContainer.ALIGNMENT_END
	_top_right_hb.add_theme_constant_override("separation", 8)
	_hud_layer.add_child(_top_right_hb)

	_tod_panel = PanelContainer.new()
	_tod_panel.name = "TimeOfDaySegmentedBar"
	_tod_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_tod_panel.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(DS.BG_GLASS, DS.HAIRLINE_HI, 1, DS.RADIUS_CARD, 4, 4)
	)
	_top_right_hb.add_child(_tod_panel)

	var tod_hb := HBoxContainer.new()
	tod_hb.add_theme_constant_override("separation", 3)
	_tod_panel.add_child(tod_hb)

	var tod_defs: Array[Array] = [
		["noon", "DAY"],
		["sunset", "SUNSET"],
		["twilight", "NIGHT"],
	]
	_tod_buttons.clear()
	for td in tod_defs:
		var preset_id: String = String(td[0])
		var btn := _make_segment_btn(String(td[1]), 10)
		btn.name = "ToDSeg_%s" % preset_id.capitalize()
		_style_segment_button(btn, preset_id == _current_time_of_day)
		btn.pressed.connect(func(): set_time_of_day_preset(preset_id, true))
		tod_hb.add_child(btn)
		_tod_buttons[preset_id] = btn

	_btn_studio = Button.new()
	_btn_studio.name = "BtnStudio"
	_btn_studio.text = "STUDIO"
	_btn_studio.custom_minimum_size = Vector2(74, 34)
	_btn_studio.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_btn_studio.add_theme_font_override("font", UIKit.font_medium())
	_btn_studio.add_theme_font_size_override("font_size", 11)
	_btn_studio.add_theme_color_override("font_color", DS.INK_PRIMARY)
	_btn_studio.add_theme_color_override("font_hover_color", DS.INK_ON_LIGHT)
	_btn_studio.add_theme_stylebox_override("normal", UIKit.make_box(DS.BG_GLASS, DS.HAIRLINE_HI, 1, DS.RADIUS_CARD, 12, 6))
	_btn_studio.add_theme_stylebox_override("hover", UIKit.make_box(DS.INK_PRIMARY, DS.INK_PRIMARY, 1, DS.RADIUS_CARD, 12, 6))
	_btn_studio.add_theme_stylebox_override("pressed", UIKit.make_box(DS.SURFACE_HI, DS.HAIRLINE_HI, 1, DS.RADIUS_CARD, 12, 6))
	_btn_studio.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_btn_studio.pressed.connect(func(): back_to_inspect_pressed.emit())
	_top_right_hb.add_child(_btn_studio)

	_btn_close_map = Button.new()
	_btn_close_map.name = "BtnCloseMap"
	_btn_close_map.text = "CLOSE  [ESC]"
	_btn_close_map.custom_minimum_size = Vector2(104, 34)
	_btn_close_map.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_btn_close_map.add_theme_font_override("font", UIKit.font_medium())
	_btn_close_map.add_theme_font_size_override("font_size", 11)
	_btn_close_map.add_theme_color_override("font_color", DS.INK_PRIMARY)
	_btn_close_map.add_theme_color_override("font_hover_color", DS.INK_ON_LIGHT)
	_btn_close_map.add_theme_stylebox_override("normal", UIKit.make_box(DS.BG_GLASS, DS.HAIRLINE_HI, 1, DS.RADIUS_CARD, 12, 6))
	_btn_close_map.add_theme_stylebox_override("hover", UIKit.make_box(DS.INK_PRIMARY, DS.INK_PRIMARY, 1, DS.RADIUS_CARD, 12, 6))
	_btn_close_map.add_theme_stylebox_override("pressed", UIKit.make_box(DS.SURFACE_HI, DS.HAIRLINE_HI, 1, DS.RADIUS_CARD, 12, 6))
	_btn_close_map.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_btn_close_map.pressed.connect(func(): close_map_pressed.emit())
	_top_right_hb.add_child(_btn_close_map)

	# 4. v7 Flagship World Atlas HUD: Bottom-Center Continent/City Ribbon + Right-Side Destination Hero Briefing Card!
	_build_five_continent_city_selector()
	_build_atlas_hero_briefing_card()

	# 5. Bottom-Left Single Focused Pin Detail Card (Spider-Man 2 pattern - shown ONLY on hover/selection!)
	_detail_card = PanelContainer.new()
	_detail_card.name = "FocusedPinDetailCard"
	_detail_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_detail_card.visible = false
	_detail_card.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_detail_card.offset_left = 24.0
	_detail_card.offset_right = 312.0
	_detail_card.offset_top = -188.0
	_detail_card.offset_bottom = -24.0
	_detail_card.add_theme_stylebox_override(
		"panel",
		UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_LG, 16, 14, 14)
	)
	_hud_layer.add_child(_detail_card)

	var d_vb := VBoxContainer.new()
	d_vb.add_theme_constant_override("separation", 8)
	_detail_card.add_child(d_vb)

	var d_meta_row := HBoxContainer.new()
	d_meta_row.add_theme_constant_override("separation", 8)
	d_vb.add_child(d_meta_row)

	_detail_cat_lbl = Label.new()
	_detail_cat_lbl.text = "LANDMARK"
	_detail_cat_lbl.add_theme_font_override("font", UIKit.font_medium())
	_detail_cat_lbl.add_theme_font_size_override("font_size", 10)
	_detail_cat_lbl.add_theme_color_override("font_color", UIKit.V4_ACCENT)
	d_meta_row.add_child(_detail_cat_lbl)

	var d_sp := Control.new()
	d_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_meta_row.add_child(d_sp)

	_detail_dist_lbl = Label.new()
	_detail_dist_lbl.text = "Washington Square"
	_detail_dist_lbl.add_theme_font_override("font", UIKit.font_regular())
	_detail_dist_lbl.add_theme_font_size_override("font_size", 10)
	_detail_dist_lbl.add_theme_color_override("font_color", UIKit.V4_INK_MUTED)
	d_meta_row.add_child(_detail_dist_lbl)

	_detail_title_lbl = Label.new()
	_detail_title_lbl.text = "Washington Square Fountain"
	_detail_title_lbl.add_theme_font_override("font", UIKit.font_display_light())
	_detail_title_lbl.add_theme_font_size_override("font_size", 20)
	_detail_title_lbl.add_theme_color_override("font_color", UIKit.V4_INK_PRIMARY)
	_detail_title_lbl.clip_text = true
	d_vb.add_child(_detail_title_lbl)

	_detail_desc_lbl = Label.new()
	_detail_desc_lbl.text = "Sunlit central plaza waters where fluid and thermal Scanmon gather."
	_detail_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_desc_lbl.custom_minimum_size = Vector2(0, 32)
	_detail_desc_lbl.add_theme_font_override("font", UIKit.font_regular())
	_detail_desc_lbl.add_theme_font_size_override("font_size", 12)
	_detail_desc_lbl.add_theme_color_override("font_color", UIKit.V4_INK_SECONDARY)
	d_vb.add_child(_detail_desc_lbl)

	d_vb.add_child(UIKit.make_hairline(true, UIKit.V4_HAIRLINE))

	_detail_travel_btn = Button.new()
	_detail_travel_btn.name = "FastTravelButton"
	_detail_travel_btn.text = "FAST TRAVEL"
	_detail_travel_btn.custom_minimum_size = Vector2(0, 36)
	_detail_travel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_travel_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_detail_travel_btn.add_theme_font_override("font", UIKit.font_medium())
	_detail_travel_btn.add_theme_font_size_override("font_size", 12)
	_detail_travel_btn.add_theme_color_override("font_color", UIKit.V4_BG_SOLID)
	_detail_travel_btn.add_theme_color_override("font_hover_color", UIKit.V4_BG_SOLID)
	_detail_travel_btn.add_theme_color_override("font_pressed_color", UIKit.V4_BG_SOLID)
	_detail_travel_btn.add_theme_stylebox_override("normal", UIKit.make_box(UIKit.V4_INK_PRIMARY, UIKit.V4_INK_PRIMARY, 1, UIKit.V4_RADIUS_MD, 14, 7))
	_detail_travel_btn.add_theme_stylebox_override("hover", UIKit.make_box(Color.WHITE, Color.WHITE, 1, UIKit.V4_RADIUS_MD, 14, 7))
	_detail_travel_btn.add_theme_stylebox_override("pressed", UIKit.make_box(UIKit.V4_INK_SECONDARY, UIKit.V4_INK_SECONDARY, 1, UIKit.V4_RADIUS_MD, 14, 7))
	_detail_travel_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_detail_travel_btn.pressed.connect(func():
		if not _selected_pin_data.is_empty():
			_emit_district_drop(String(_selected_pin_data["district_id"]), _selected_pin_data["spawn_pos"] as Vector3)
	)
	d_vb.add_child(_detail_travel_btn)

	# 6. Quiet Bottom-Left One-Line Interaction Hint (hidden whenever detail card or Atlas is open)
	_bottom_hint_lbl = Label.new()
	_bottom_hint_lbl.name = "MapQuietHint"
	_bottom_hint_lbl.text = "Select a marker to fast travel  ·  Drag to orbit  ·  Scroll to zoom"
	_bottom_hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom_hint_lbl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_bottom_hint_lbl.offset_left = 26.0
	_bottom_hint_lbl.offset_top = -38.0
	_bottom_hint_lbl.offset_bottom = -18.0
	_bottom_hint_lbl.add_theme_font_override("font", UIKit.font_regular())
	_bottom_hint_lbl.add_theme_font_size_override("font_size", 11)
	_bottom_hint_lbl.add_theme_color_override("font_color", Color(0.961, 0.953, 0.933, 0.74))
	_bottom_hint_lbl.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.80))
	_bottom_hint_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_hud_layer.add_child(_bottom_hint_lbl)

	# 7. Golden Cloud Dive Transition Veil (0.9 s cinematic dive straight through clouds!)
	_cloud_dive_veil = ColorRect.new()
	_cloud_dive_veil.name = "AtlasCloudDiveVeil"
	_cloud_dive_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cloud_dive_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cloud_dive_veil.color = Color(1.0, 0.92, 0.80, 0.0)
	_cloud_dive_veil.visible = false
	add_child(_cloud_dive_veil)

	set_map_mode(MODE_LOCAL)


func _build_five_continent_city_selector() -> void:
	## Authentic Mirror's Edge Catalyst High-Key Frosted Light Glass Bottom Ribbon!
	## ZERO dark boxes, ZERO neon yellow/green borders, ZERO rainbow square dots!
	_continent_selector_panel = PanelContainer.new()
	_continent_selector_panel.name = "WorldAtlasDrawer"
	_continent_selector_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_continent_selector_panel.visible = false
	_continent_selector_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_continent_selector_panel.offset_left = 120.0
	_continent_selector_panel.offset_right = -120.0
	_continent_selector_panel.offset_top = -124.0
	_continent_selector_panel.offset_bottom = -20.0
	var dock_sb := UIKit.make_box(DS.LIGHT_GLASS, DS.LIGHT_HAIRLINE_HI, 1, 0, 18, 12)
	_continent_selector_panel.add_theme_stylebox_override("panel", dock_sb)
	_hud_layer.add_child(_continent_selector_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_continent_selector_panel.add_child(vb)

	# Row 1: Bare Continent Tab Bar (Mirror's Edge Catalyst crisp underline style!) + Unboxed Key Hints
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	vb.add_child(top_row)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	top_row.add_child(tab_row)

	var short_labels: Dictionary = {
		"North America": "N. AMERICA",
		"South America": "S. AMERICA",
		"Europe": "EUROPE",
		"Asia": "ASIA",
		"Africa": "AFRICA",
	}
	var ordered_conts: Array[String] = ["North America", "South America", "Europe", "Asia", "Africa"]
	_continent_buttons.clear()
	for cont in ordered_conts:
		var c_btn := Button.new()
		c_btn.name = "ContinentTab_%s" % cont.replace(" ", "")
		c_btn.text = String(short_labels.get(cont, cont.to_upper()))
		c_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		c_btn.add_theme_font_override("font", UIKit.font_medium())
		c_btn.add_theme_font_size_override("font_size", 10)
		var captured_cont: String = cont
		c_btn.pressed.connect(func(): select_continent_tab(captured_cont, true))
		tab_row.add_child(c_btn)
		_continent_buttons[cont] = c_btn

	var sp_r := Control.new()
	sp_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(sp_r)

	var hint_r := Label.new()
	hint_r.text = "[DRAG] ORBIT   ·   [CLICK] FOCUS   ·   [ENTER] DIVE"
	hint_r.add_theme_font_override("font", UIKit.font_mono())
	hint_r.add_theme_font_size_override("font_size", 10)
	hint_r.add_theme_color_override("font_color", DS.LIGHT_INK_SUB)
	top_row.add_child(hint_r)

	vb.add_child(UIKit.make_hairline(true, DS.LIGHT_HAIRLINE))

	# Row 2: Flat Unboxed Typographic City Strip (0px corners, ZERO rainbow dots!)
	_continent_city_grid = GridContainer.new()
	_continent_city_grid.name = "ContinentCityGrid"
	_continent_city_grid.columns = 6
	_continent_city_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_continent_city_grid.add_theme_constant_override("h_separation", 6)
	_continent_city_grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(_continent_city_grid)

	select_continent_tab(_selected_continent, false)


func _build_atlas_hero_briefing_card() -> void:
	## Authentic Mirror's Edge Catalyst High-Key Frosted White Destination Card!
	## Crisp 0px frosted glass, 1px slate hairline, ZERO black slab, ZERO neon green border!
	_atlas_hero_card = PanelContainer.new()
	_atlas_hero_card.name = "AtlasDestinationHeroCard"
	_atlas_hero_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_atlas_hero_card.visible = false
	_atlas_hero_card.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_atlas_hero_card.offset_left = -346.0
	_atlas_hero_card.offset_right = -24.0
	_atlas_hero_card.offset_top = -170.0
	_atlas_hero_card.offset_bottom = 132.0
	var hero_sb := UIKit.make_box(DS.LIGHT_GLASS_HI, DS.LIGHT_HAIRLINE_HI, 1, 0, 20, 18)
	_atlas_hero_card.add_theme_stylebox_override("panel", hero_sb)
	_hud_layer.add_child(_atlas_hero_card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_atlas_hero_card.add_child(vb)

	var top_meta := HBoxContainer.new()
	top_meta.add_theme_constant_override("separation", 8)
	vb.add_child(top_meta)

	_atlas_hero_eyebrow_lbl = Label.new()
	_atlas_hero_eyebrow_lbl.text = "NORTH AMERICA · UNITED STATES"
	_atlas_hero_eyebrow_lbl.add_theme_font_override("font", UIKit.font_mono())
	_atlas_hero_eyebrow_lbl.add_theme_font_size_override("font_size", 9)
	_atlas_hero_eyebrow_lbl.add_theme_color_override("font_color", DS.LIGHT_INK_SUB)
	top_meta.add_child(_atlas_hero_eyebrow_lbl)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_meta.add_child(sp)

	_atlas_hero_status_lbl = Label.new()
	_atlas_hero_status_lbl.text = "CURRENT"
	_atlas_hero_status_lbl.add_theme_font_override("font", UIKit.font_mono_med())
	_atlas_hero_status_lbl.add_theme_font_size_override("font_size", 9)
	_atlas_hero_status_lbl.add_theme_color_override("font_color", DS.SIGNAL)
	top_meta.add_child(_atlas_hero_status_lbl)

	_atlas_hero_title_lbl = Label.new()
	_atlas_hero_title_lbl.text = "New York City"
	_atlas_hero_title_lbl.add_theme_font_override("font", UIKit.font_display_light())
	_atlas_hero_title_lbl.add_theme_font_size_override("font_size", 26)
	_atlas_hero_title_lbl.add_theme_color_override("font_color", DS.LIGHT_INK)
	_atlas_hero_title_lbl.clip_text = true
	vb.add_child(_atlas_hero_title_lbl)

	vb.add_child(UIKit.make_hairline(true, DS.LIGHT_HAIRLINE))

	_atlas_hero_sub_lbl = Label.new()
	_atlas_hero_sub_lbl.text = "Washington Square Arch, West Village & Northern SoHo cast-iron plazas."
	_atlas_hero_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_atlas_hero_sub_lbl.custom_minimum_size = Vector2(0, 32)
	_atlas_hero_sub_lbl.add_theme_font_override("font", UIKit.font_regular())
	_atlas_hero_sub_lbl.add_theme_font_size_override("font_size", 12)
	_atlas_hero_sub_lbl.add_theme_color_override("font_color", DS.LIGHT_INK_SUB)
	vb.add_child(_atlas_hero_sub_lbl)

	_atlas_hero_meta_lbl = Label.new()
	_atlas_hero_meta_lbl.text = "SUNLIT  ·  OPEN PLAZA  ·  BATTLE COURTS"
	_atlas_hero_meta_lbl.add_theme_font_override("font", UIKit.font_mono())
	_atlas_hero_meta_lbl.add_theme_font_size_override("font_size", 9)
	_atlas_hero_meta_lbl.add_theme_color_override("font_color", Color(0.28, 0.34, 0.42, 0.80))
	vb.add_child(_atlas_hero_meta_lbl)

	vb.add_child(UIKit.make_hairline(true, DS.LIGHT_HAIRLINE))

	# Unboxed inline Lumi Travel Note (ZERO nested card box!)
	var lumi_hb := HBoxContainer.new()
	lumi_hb.add_theme_constant_override("separation", 10)
	lumi_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(lumi_hb)

	_atlas_hero_lumi = CompanionWidgetCls.new()
	_atlas_hero_lumi.name = "AtlasHeroLumi"
	_atlas_hero_lumi.custom_minimum_size = Vector2(44, 44)
	_atlas_hero_lumi.show_backdrop_plate = false
	_atlas_hero_lumi.set_form("halftone_bust")
	_atlas_hero_lumi.set_mood("guide")
	_atlas_hero_lumi.set_process(false)
	lumi_hb.add_child(_atlas_hero_lumi)

	_atlas_hero_lumi_lbl = Label.new()
	_atlas_hero_lumi_lbl.text = String(ATLAS_LUMI_TIPS["nyc_manhattan_lower"])
	_atlas_hero_lumi_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_atlas_hero_lumi_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_atlas_hero_lumi_lbl.add_theme_font_override("font", UIKit.font_regular())
	_atlas_hero_lumi_lbl.add_theme_font_size_override("font_size", 11)
	_atlas_hero_lumi_lbl.add_theme_color_override("font_color", DS.LIGHT_INK)
	lumi_hb.add_child(_atlas_hero_lumi_lbl)

	var spacer_b := Control.new()
	spacer_b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer_b)

	# Bold Mirror's Edge Catalyst Crimson CTA (`DIVE TO CITY`)
	_atlas_hero_dive_btn = DS.make_button("DIVE TO CITY", DS.DSButton.Kind.ACCENT, DS.SIGNAL, "ENTER", 40.0, true, false)
	_atlas_hero_dive_btn.name = "AtlasDiveToCityButton"
	_atlas_hero_dive_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_atlas_hero_dive_btn.pressed.connect(func():
		if not _atlas_focused_city_id.is_empty():
			begin_atlas_cloud_dive(_atlas_focused_city_id)
	)
	vb.add_child(_atlas_hero_dive_btn)


func _refresh_atlas_hero_card() -> void:
	if _atlas_hero_card == null:
		return
	var cid: String = _atlas_focused_city_id if not _atlas_focused_city_id.is_empty() else _atlas_active_city_id
	var spec: Dictionary = CityRegistryCls.get_city_spec(cid)
	if spec.is_empty():
		return
	var is_here: bool = (cid == _atlas_active_city_id)

	if _atlas_hero_eyebrow_lbl != null:
		_atlas_hero_eyebrow_lbl.text = "%s  ·  %s" % [
			String(spec.get("continent", "")).to_upper(),
			String(spec.get("country", "")).to_upper(),
		]
	if _atlas_hero_status_lbl != null:
		_atlas_hero_status_lbl.text = "CURRENT" if is_here else "DESTINATION"
		_atlas_hero_status_lbl.add_theme_color_override("font_color", Color("#0E8A63") if is_here else DS.SIGNAL)
	if _atlas_hero_title_lbl != null:
		_atlas_hero_title_lbl.text = String(spec.get("name", cid))
	if _atlas_hero_sub_lbl != null:
		var sub_s: String = String(spec.get("subtitle", ""))
		if sub_s.is_empty():
			sub_s = "Explore %s's sunlit streets, battle courts, and regional Scanmon." % String(spec.get("name", cid))
		_atlas_hero_sub_lbl.text = sub_s
	if _atlas_hero_meta_lbl != null:
		var wx_s: String = String(spec.get("weather_kind", "sunlit")).replace("_", " ").to_upper()
		var peers_n: int = _world_disc.get_peer_count_for_city(cid) if _world_disc != null else 0
		var peer_s: String = ("%d SCOUT%s LIVE" % [peers_n, "" if peers_n == 1 else "S"]) if peers_n > 0 else "OPEN PLAZA"
		_atlas_hero_meta_lbl.text = "%s  ·  %s  ·  BATTLE COURTS" % [wx_s, peer_s]
	if _atlas_hero_lumi_lbl != null:
		_atlas_hero_lumi_lbl.text = String(ATLAS_LUMI_TIPS.get(cid, "Look for sunlit landmarks & curiosity props around %s's plaza!" % String(spec.get("name", cid))))
	if _atlas_hero_lumi != null:
		_atlas_hero_lumi.set_mood("proud" if is_here else "guide")
	if _atlas_hero_dive_btn != null:
		var cta_txt := ("RETURN TO %s" % String(spec.get("name", cid)).to_upper()) if is_here else ("DIVE TO %s" % String(spec.get("name", cid)).to_upper())
		_atlas_hero_dive_btn.configure(cta_txt, DS.DSButton.Kind.ACCENT, DS.SIGNAL, "ENTER", 40.0, true, false)


func _sync_atlas_city_button_highlights() -> void:
	## Mirror's Edge Catalyst flat slate/crimson row highlight - ZERO neon borders, ZERO rainbow squares!
	for cid in _continent_city_buttons.keys():
		var btn: Button = _continent_city_buttons[cid]
		if btn == null or not is_instance_valid(btn):
			continue
		var is_foc: bool = (String(cid) == _atlas_focused_city_id)
		var norm_bg: Color = DS.LIGHT_INK if is_foc else Color(0.0, 0.0, 0.0, 0.0)
		var hov_bg: Color = DS.SIGNAL if is_foc else Color(0.08, 0.10, 0.14, 0.09)
		btn.add_theme_stylebox_override("normal", UIKit.make_box(norm_bg, Color(0, 0, 0, 0), 0, 0, 10, 6))
		btn.add_theme_stylebox_override("hover", UIKit.make_box(hov_bg, Color(0, 0, 0, 0), 0, 0, 10, 6))
		btn.add_theme_stylebox_override("pressed", UIKit.make_box(DS.SIGNAL, Color(0, 0, 0, 0), 0, 0, 10, 6))
		var name_lbl := btn.get_node_or_null("CityVBox/CityNameLbl") as Label
		var sub_lbl := btn.get_node_or_null("CityVBox/CitySubLbl") as Label
		if name_lbl != null:
			name_lbl.add_theme_color_override("font_color", Color.WHITE if is_foc else DS.LIGHT_INK)
		if sub_lbl != null:
			sub_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.72) if is_foc else DS.LIGHT_INK_SUB)


func _sync_ultrawide_map_layout() -> void:
	var vp_w: float = size.x
	if vp_w < 100.0 and is_inside_tree():
		vp_w = get_viewport_rect().size.x
	if vp_w < 100.0:
		vp_w = 1280.0
	var mx: float = DS.compute_safe_margin_x(vp_w, 28.0)
	if _top_left_stack != null:
		_top_left_stack.offset_left = mx
	if _top_right_hb != null:
		_top_right_hb.offset_right = -mx
		_top_right_hb.offset_left = -mx - 440.0
	if _detail_card != null:
		_detail_card.offset_left = mx
		_detail_card.offset_right = mx + 296.0
	if _bottom_hint_lbl != null:
		_bottom_hint_lbl.offset_left = mx + 2.0
	if _atlas_hero_card != null:
		_atlas_hero_card.offset_right = -mx
		_atlas_hero_card.offset_left = -mx - 324.0
	if _continent_selector_panel != null:
		var max_dock_w: float = minf(1060.0, vp_w - mx * 2.0)
		var dock_m: float = maxf(mx, (vp_w - max_dock_w) * 0.5)
		_continent_selector_panel.offset_left = dock_m
		_continent_selector_panel.offset_right = -dock_m


func select_continent_tab(continent: String, open_atlas: bool = true) -> void:
	_ensure_hud_built()
	_selected_continent = continent
	for c_key in _continent_buttons.keys():
		var b: Button = _continent_buttons[c_key]
		if b == null or not is_instance_valid(b):
			continue
		var active: bool = (String(c_key) == continent)
		b.add_theme_color_override("font_color", DS.LIGHT_INK if active else DS.LIGHT_INK_SUB)
		b.add_theme_color_override("font_hover_color", DS.LIGHT_INK)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0)
		sb.border_width_bottom = 2 if active else 0
		sb.border_color = DS.SIGNAL
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 4
		sb.content_margin_bottom = 5
		b.add_theme_stylebox_override("normal", sb)
		var hsb := sb.duplicate() as StyleBoxFlat
		hsb.bg_color = Color(0.08, 0.10, 0.14, 0.06)
		b.add_theme_stylebox_override("hover", hsb)
		b.add_theme_stylebox_override("pressed", sb)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	if _continent_city_grid == null:
		return
	for ch in _continent_city_grid.get_children():
		_continent_city_grid.remove_child(ch)
		ch.queue_free()
	_continent_city_buttons.clear()

	var grouped := CityRegistryCls.get_cities_by_continent(true)
	var cities: Array = grouped.get(continent, [])
	_continent_city_grid.columns = clampi(cities.size(), 1, 6)
	var first_cid: String = ""
	for c_spec in cities:
		var cid: String = String(c_spec.get("city_id", ""))
		if first_cid.is_empty():
			first_cid = cid
		var cname: String = String(c_spec.get("name", cid))
		var country_s: String = String(c_spec.get("country", ""))
		var is_here: bool = (cid == _atlas_active_city_id)
		var btn := Button.new()
		btn.name = "CityPortalBtn_%s" % cid
		btn.custom_minimum_size = Vector2(0, 44)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var captured_cid: String = cid
		btn.mouse_entered.connect(func():
			if _world_disc != null and is_instance_valid(_world_disc) and _map_mode == MODE_ATLAS:
				focus_atlas_city(captured_cid, false)
		)
		btn.pressed.connect(func():
			if _map_mode == MODE_ATLAS and is_inside_tree() and visible and _world_disc != null and is_instance_valid(_world_disc):
				if captured_cid == _atlas_focused_city_id:
					begin_atlas_cloud_dive(captured_cid)
				else:
					focus_atlas_city(captured_cid, true)
			else:
				map_pulse_triggered.emit()
				warp_city_requested.emit(captured_cid)
		)

		var cv := VBoxContainer.new()
		cv.name = "CityVBox"
		cv.set_anchors_preset(Control.PRESET_FULL_RECT)
		cv.offset_left = 10
		cv.offset_right = -10
		cv.offset_top = 5
		cv.offset_bottom = -5
		cv.alignment = BoxContainer.ALIGNMENT_CENTER
		cv.add_theme_constant_override("separation", 1)
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(cv)

		var c_lbl := Label.new()
		c_lbl.name = "CityNameLbl"
		c_lbl.text = cname
		c_lbl.clip_text = true
		c_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c_lbl.add_theme_font_override("font", UIKit.font_medium())
		c_lbl.add_theme_font_size_override("font_size", 12)
		c_lbl.add_theme_color_override("font_color", DS.LIGHT_INK)
		cv.add_child(c_lbl)

		var s_lbl := Label.new()
		s_lbl.name = "CitySubLbl"
		s_lbl.text = ("%s · HERE" % country_s) if is_here else country_s
		s_lbl.clip_text = true
		s_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s_lbl.add_theme_font_override("font", UIKit.font_regular())
		s_lbl.add_theme_font_size_override("font_size", 10)
		s_lbl.add_theme_color_override("font_color", DS.LIGHT_INK_SUB)
		cv.add_child(s_lbl)

		_continent_city_grid.add_child(btn)
		_continent_city_buttons[cid] = btn

	_sync_atlas_city_button_highlights()
	if open_atlas:
		set_map_mode(MODE_ATLAS)
		if not first_cid.is_empty():
			focus_atlas_city(first_cid, true)


func _find_pin_data_by_id(pin_id: String) -> Dictionary:
	if pin_id.is_empty():
		return {}
	if _callout_overlay != null:
		for item in _callout_overlay.callouts:
			if String(item.get("id", "")) == pin_id:
				return item
		for b in _callout_overlay.live_beacons:
			if String(b.get("id", "")) == pin_id:
				return b
	for spec in HABITAT_SPECS:
		if String(spec.get("id", "")) == pin_id:
			return spec
	for espec in EXPANSION_DISTRICT_SPECS:
		if String(espec.get("id", "")) == pin_id:
			return espec
	return {}


func _refresh_detail_card_for_selected() -> void:
	if _map_mode == MODE_ATLAS:
		if _detail_card != null:
			_detail_card.visible = false
		if _bottom_hint_lbl != null:
			_bottom_hint_lbl.visible = false
		return
	var item := _find_pin_data_by_id(_selected_pin_id)
	_refresh_detail_card_for_item(item)


func _refresh_detail_card_for_item(item: Dictionary) -> void:
	if _detail_card == null:
		return
	if item.is_empty() or _map_mode == MODE_ATLAS:
		_selected_pin_data = {}
		_detail_card.visible = false
		if _bottom_hint_lbl != null:
			_bottom_hint_lbl.visible = (_map_mode == MODE_LOCAL)
		return
	_selected_pin_data = item
	var cat_s: String = String(item.get("category", "LANDMARK"))
	var dist_s: String = String(item.get("district_label", _human_district_name(String(item.get("district_id", "washington_sq")))))
	var title_s: String = String(item.get("title", "Location"))
	var desc_s: String = String(item.get("subtitle", ""))
	if _detail_cat_lbl != null:
		_detail_cat_lbl.text = cat_s
		var cat_col: Color = UIKit.V4_ACCENT
		if cat_s == "TRAINER":
			cat_col = UIKit.V4_SEM_WARN
		elif cat_s == "SCOUT":
			cat_col = UIKit.V4_SEM_GOOD
		_detail_cat_lbl.add_theme_color_override("font_color", cat_col)
	if _detail_dist_lbl != null:
		_detail_dist_lbl.text = dist_s
	if _detail_title_lbl != null:
		_detail_title_lbl.text = title_s
	if _detail_desc_lbl != null:
		_detail_desc_lbl.text = desc_s
	_detail_card.visible = true
	if _bottom_hint_lbl != null:
		_bottom_hint_lbl.visible = false


func _emit_district_drop(district_id: String, spawn_pos: Vector3) -> void:
	if _flying_down:
		return
	_active_district_id = district_id
	map_pulse_triggered.emit()
	drop_into_district_requested.emit(district_id, spawn_pos)


func _update_telemetry_label() -> void:
	var s := get_telemetry_summary()
	var n_chunks: int = int(s["chunks"])
	if _header_title_lbl != null:
		_header_title_lbl.text = "New York"
	if _header_sub_lbl != null:
		_header_sub_lbl.text = "Lower Manhattan" if n_chunks > 2 else "Greenwich Village & SoHo"


func _update_presence_chip() -> void:
	if _presence_hint_lbl == null:
		return
	if _live_trainer_count > 0 and _live_peer_count > 0:
		_presence_hint_lbl.text = "%d Trainers · %d Scout%s Nearby" % [
			_live_trainer_count,
			_live_peer_count,
			"" if _live_peer_count == 1 else "s",
		]
		_presence_hint_lbl.visible = true
	elif _live_trainer_count > 0:
		_presence_hint_lbl.text = "%d Trainers Nearby" % _live_trainer_count
		_presence_hint_lbl.visible = true
	elif _live_peer_count > 0:
		_presence_hint_lbl.text = "%d Scout%s Nearby" % [_live_peer_count, "" if _live_peer_count == 1 else "s"]
		_presence_hint_lbl.visible = true
	else:
		_presence_hint_lbl.text = ""
		_presence_hint_lbl.visible = false


func _update_scan_wave_hud() -> void:
	# Scan wave remains purely visual on the 3D buildings (zero dev meter clutter on HUD!)
	pass


static func _human_district_name(district_id: String) -> String:
	match district_id:
		"west_village":
			return "West Village"
		"astor_place":
			return "Astor Place"
		"northern_soho":
			return "Northern SoHo"
		_:
			return "Washington Square"


static func _infer_district_from_pos(world_pos: Vector3) -> String:
	if world_pos.z > 128.0:
		return "northern_soho"
	if world_pos.x < -128.0:
		return "west_village"
	if world_pos.x > 128.0:
		return "astor_place"
	return "washington_sq"
