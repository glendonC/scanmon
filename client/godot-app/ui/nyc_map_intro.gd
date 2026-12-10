class_name NYCMapIntroScreen
extends Control
# ui-system: unified
## World Atlas and Local Tactical Map: two views of one map screen over the live 3D world.
##
## Both views share one chrome language from ScanmonDS: a header plate (mode tabs, overline, title),
## a utility plate (time of day, studio, close with its keycap), one info card on the right margin,
## a key hint footer of keycaps plus verbs, and one marker family (square pips on ink tiles, labels
## on their own plates, placed by the LabelRepulsionSolver so nothing overlaps). The 3D world disc,
## the cloud sea and the tactical city stay the star: no scrim, no full-screen box.
##
## The 3D side is unchanged: an orbital `MapOverviewCamera`, the non-destructive holo reveal overlay
## on building subchunks, habitat light pillars, district frames, live beacon pins, the 1.6 s
## fly-down (`begin_fly_down`) and the 0.9 s atlas cloud dive (`begin_atlas_cloud_dive`).
## World content colors live in `world/map_world_palette.gd`.

const DS = preload("res://ui/design_system.gd")
const RepulsionSolver = preload("res://ui/label_repulsion_solver.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")
const FloatingDiscCls = preload("res://world/floating_world_disc.gd")
const MapPalette = preload("res://world/map_world_palette.gd")

const HOLO_REVEAL_SHADER_PATH: String = "res://shaders/nyc_holo_reveal.gdshader"
const ATLAS_DISC_ORIGIN: Vector3 = Vector3(0.0, 620.0, 0.0)
const ATLAS_ORBIT_RADIUS_M: float = 72.0
const ATLAS_ORBIT_ALT_M: float = 24.5
const ATLAS_CLOUD_DIVE_DURATION_S: float = 0.90
const ATLAS_FOCUS_PULL: float = 0.5
const ATLAS_FOCUS_DROP_M: float = 4.0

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
		"color": MapPalette.PILLAR_FOUNTAIN,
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
		"color": MapPalette.PILLAR_ARCH,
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
		"color": MapPalette.PILLAR_VOLTCOIL,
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
		"color": MapPalette.PILLAR_SOHO,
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
		"color": MapPalette.PILLAR_WEST_VILLAGE,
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
		"color": MapPalette.PILLAR_ASTOR,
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
	"nyc_manhattan_lower": "Washington Square Fountain turns electric strikes into huge plaza chains. Talk to Maya near the Arch.",
	"tokyo_shibuya": "Neon alleyways buzz with Electric and Optical Scanmon. Watch for Jihanki Rex above the Scramble.",
	"london_soho": "Rain-slick cobblestones amplify Fluid and Electric combos. Chrono Box watches from Soho Square.",
	"seoul_hongdae": "Busker plazas pulse with Acoustic resonance. Look for Ampstack Kaiju on the neon rooftops.",
	"toronto_kensington": "Sunlit market alleys and harbor breezes make Kensington rich in Ceramic and Fibrous forms.",
	"san_francisco_mission": "Coastal mist and steep sunlit hills spark crisp Thermal and Fluid steam reactions.",
	"austin_south_congress": "Warm limestone storefronts and live street corners boost Acoustic Scanmon.",
	"mexico_city_roma": "Jacaranda boulevards and artisan bronze plazas hum with warm Thermal resonance.",
	"san_salvador_centro": "Volcanic sunlit plazas and tiled courtyards shelter rare Kinetic specimens.",
	"santiago_lastarria": "Andean mountain light sharpens Optical beams across the cobblestone art promenades.",
	"manta_malecon": "Pacific surf turns every shoreline battle into a live Fluid arena.",
	"rosario_parana": "Riverside terraces along the Parana echo with Acoustic and Wind combos.",
	"singapore_marina": "Bayfront conservatory gardens merge shimmering water with Optical arrays.",
	"peshawar_qissa": "Historic copper bazaar alleys crackle with conductive Metallic and Thermal energy.",
	"nouakchott_beach": "Golden Atlantic dunes and coastal skiffs hide rare sunlit Thermal forms.",
}


# -----------------------------------------------------------------------------
# Marker overlay: one marker family for both views.
#   marker: a square ink tile (12 px, 16 px for landmarks, cities and the focus) with a 6 px pip.
#   label: its own plate (20 px caption plate, 28 px label plate for the focus with a signal
#          underline), tied to its marker by a neutral hairline when the solver had to move it.
# Rects arrive already solved by the LabelRepulsionSolver, so nothing here overlaps.
# -----------------------------------------------------------------------------
class TacticalCalloutOverlay extends Control:
	signal callout_clicked(district_id: String, spawn_pos: Vector3)

	var callouts: Array[Dictionary] = []
	var live_beacons: Array[Dictionary] = []
	var macro_labels: Array[Dictionary] = []
	var atlas_labels: Array[Dictionary] = []
	var label_plates: Array[Dictionary] = []
	var atlas_hover_card: Dictionary = {}
	var atlas_current_city_id: String = "nyc_manhattan_lower"
	var is_atlas_mode: bool = false
	var hovered_id: String = ""
	var selected_id: String = ""

	func _ready() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func hit_test_callout(pos: Vector2) -> Dictionary:
		if is_atlas_mode:
			for al in atlas_labels:
				if (al.get("hit_rect", Rect2()) as Rect2).grow(4.0).has_point(pos):
					return al
			for lp in label_plates:
				if (lp.get("rect", Rect2()) as Rect2).has_point(pos) and not String(lp.get("city_id", "")).is_empty():
					return lp
			return {}
		for item in callouts:
			if (item.get("hit_rect", Rect2()) as Rect2).grow(4.0).has_point(pos):
				return item
		for b in live_beacons:
			if (b.get("hit_rect", Rect2()) as Rect2).grow(4.0).has_point(pos):
				return b
		for lp in label_plates:
			if (lp.get("rect", Rect2()) as Rect2).has_point(pos):
				var owner_id: String = String(lp.get("owner_id", ""))
				for item in callouts:
					if String(item.get("id", "")) == owner_id:
						return item
				for b in live_beacons:
					if String(b.get("id", "")) == owner_id:
						return b
		return {}

	func _draw() -> void:
		if size.x < 80.0 or size.y < 80.0:
			return
		# 1. Leaders: one neutral hairline from a moved label back to its marker
		for lp in label_plates:
			var owner_r: Rect2 = lp.get("owner_rect", Rect2())
			if owner_r.size.x < 1.0:
				continue
			var lr: Rect2 = lp["rect"]
			var oc: Vector2 = owner_r.get_center()
			var near := Vector2(clampf(oc.x, lr.position.x, lr.end.x), clampf(oc.y, lr.position.y, lr.end.y))
			if near.distance_to(oc) > owner_r.size.x * 0.5 + 6.0:
				DS.draw_hairline(self, oc, near, DS.HAIRLINE_HI)
		# 2. Markers
		if is_atlas_mode:
			for al in atlas_labels:
				var cid: String = String(al.get("city_id", ""))
				_draw_marker(al["hit_rect"], cid == selected_id or cid == hovered_id, cid == atlas_current_city_id, DS.INK_2)
		else:
			for item in callouts:
				var pid: String = String(item.get("id", ""))
				_draw_marker(item["hit_rect"], pid == selected_id, pid == hovered_id, DS.INK)
			for b in live_beacons:
				var bid: String = String(b.get("id", ""))
				var tone: Color = DS.SEM_ALLY if String(b.get("kind", "")) == "peer" else DS.INK_2
				_draw_marker(b["hit_rect"], bid == selected_id, bid == hovered_id, tone)
		# 3. Label plates on top
		for lp in label_plates:
			var r: Rect2 = lp["rect"]
			if bool(lp.get("focus", false)):
				DS.draw_plate(self, r, DS.PLATE, DS.HAIRLINE_HI)
				DS.draw_text(self, Rect2(r.position.x + 12.0, r.position.y, r.size.x - 24.0, r.size.y - 2.0), String(lp["text"]).to_upper(), DS.Type.CAPTION, DS.INK)
				DS.draw_underline(self, r)
			else:
				DS.draw_plate(self, r)
				var ink: Color = DS.INK if bool(lp.get("strong", false)) else DS.INK_2
				DS.draw_text(self, Rect2(r.position.x + 8.0, r.position.y, r.size.x - 16.0, r.size.y), String(lp["text"]).to_upper(), DS.Type.CAPTION, ink)

	func _draw_marker(tile: Rect2, focused: bool, emphasis: bool, _pip_col: Color) -> void:
		## The ScanmonDS map marker (ds-02): one tile family for cities, landmarks and scouts.
		var state: int = DS.MarkerState.IDLE
		if focused:
			state = DS.MarkerState.SELECTED
		elif emphasis:
			state = DS.MarkerState.CURRENT
		DS.draw_map_marker(self, tile, "", state)


## The "you are here" mark of a city cell: the same 8 px signal pip the current map marker carries.
class HerePip extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(8.0, 8.0)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		DS.draw_pip(self, size * 0.5, 8.0, DS.SIGNAL)


# -----------------------------------------------------------------------------
# Info card: the one card of both views (atlas destination, tactical pin detail).
# 320 wide, PANEL plate, overline and status, title, body, stat chips, optional Lumi line,
# one primary action with its keycap.
# -----------------------------------------------------------------------------
class MapInfoCard extends PanelContainer:
	const CARD_W: float = 320.0

	var overline_lbl: Label = null
	var status_lbl: Label = null
	var title_lbl: Label = null
	var body_lbl: Label = null
	var chip_row: HFlowContainer = null
	var tip_box: VBoxContainer = null
	var tip_lbl: Label = null
	var cta: DS.DSButton = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(CARD_W, 0.0)
		add_theme_stylebox_override("panel", DS.style_plate(DS.PANEL, DS.HAIRLINE, DS.SPACE_LG, DS.SPACE_LG))
		var inner_w: float = CARD_W - float(DS.SPACE_LG) * 2.0
		var col := DS.make_col(DS.SPACE_SM)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(col)

		var meta := DS.make_row(DS.SPACE_SM)
		meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(meta)
		overline_lbl = DS.make_label("", DS.Type.CAPTION, DS.INK_3)
		overline_lbl.name = "CardOverline"
		overline_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		overline_lbl.clip_text = true
		overline_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		meta.add_child(overline_lbl)
		status_lbl = DS.make_label("", DS.Type.CAPTION, DS.INK_2)
		status_lbl.name = "CardStatus"
		meta.add_child(status_lbl)

		title_lbl = DS.make_label("", DS.Type.TITLE, DS.INK)
		title_lbl.name = "CardTitle"
		title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title_lbl.max_lines_visible = 2
		title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title_lbl.custom_minimum_size = Vector2(inner_w, 0.0)
		col.add_child(title_lbl)

		col.add_child(DS.make_hairline(true))

		body_lbl = DS.make_label("", DS.Type.BODY, DS.INK_2)
		body_lbl.name = "CardBody"
		body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body_lbl.max_lines_visible = 3
		body_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		body_lbl.custom_minimum_size = Vector2(inner_w, 0.0)
		col.add_child(body_lbl)

		chip_row = HFlowContainer.new()
		chip_row.add_theme_constant_override("h_separation", DS.SPACE_SM)
		chip_row.add_theme_constant_override("v_separation", DS.SPACE_SM)
		chip_row.name = "CardChips"
		chip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(chip_row)

		tip_box = DS.make_col(DS.SPACE_XS)
		tip_box.name = "CardLumiTip"
		tip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(tip_box)
		tip_box.add_child(DS.make_hairline(true))
		tip_box.add_child(DS.make_label("Lumi", DS.Type.CAPTION, DS.SIGNAL))
		tip_lbl = DS.make_label("", DS.Type.BODY, DS.INK_2)
		tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip_lbl.max_lines_visible = 3
		tip_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tip_lbl.custom_minimum_size = Vector2(inner_w, 0.0)
		tip_box.add_child(tip_lbl)

		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0.0, float(DS.SPACE_XS))
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(gap)

		cta = DS.make_button("Travel", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "ENTER", float(DS.BTN_H), false, false)
		cta.name = "CardAction"
		cta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(cta)

	func set_content(
		overline: String,
		status: String,
		title: String,
		body: String,
		chips: Array,
		tip: String,
		cta_caption: String
	) -> void:
		overline_lbl.text = overline
		status_lbl.text = status
		status_lbl.visible = not status.is_empty()
		title_lbl.text = title
		body_lbl.text = body
		body_lbl.visible = not body.is_empty()
		for ch in chip_row.get_children():
			chip_row.remove_child(ch)
			ch.free()
		for pair in chips:
			var p: Array = pair
			chip_row.add_child(DS.make_stat_chip(String(p[0]), String(p[1])))
		chip_row.visible = not chips.is_empty()
		tip_lbl.text = tip
		tip_box.visible = not tip.is_empty()
		cta.set_caption(cta_caption)
		snap_to_anchor()

	func snap_to_anchor() -> void:
		## Collapse to the anchor corner so the card hugs its content and grows away from the margin.
		offset_left = offset_right - CARD_W
		offset_top = offset_bottom


# -----------------------------------------------------------------------------
# Key hints: keycap plus verb pairs, on their own plate or embedded in a panel.
# -----------------------------------------------------------------------------
class MapKeyHints extends PanelContainer:
	var _row: HBoxContainer = null
	var _count: int = 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_row = DS.make_row(DS.SPACE_LG)
		_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_row)
		set_embedded(false)

	func set_embedded(embedded: bool) -> void:
		if embedded:
			add_theme_stylebox_override("panel", DS.style_plate(DS.CLEAR, DS.CLEAR, DS.SQUARE, DS.SQUARE))
		else:
			add_theme_stylebox_override("panel", DS.style_plate(DS.PLATE, DS.HAIRLINE, DS.SPACE_MD, DS.SPACE_SM))

	func set_hints(pairs: Array) -> void:
		for ch in _row.get_children():
			_row.remove_child(ch)
			ch.free()
		_count = 0
		for pair in pairs:
			var p: Array = pair
			var hb := DS.make_row(DS.SPACE_SM)
			hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hb.add_child(DS.make_keycap(String(p[0])))
			hb.add_child(DS.make_label(String(p[1]), DS.Type.LABEL, DS.INK_2))
			_row.add_child(hb)
			_count += 1
		reset_size()

	func get_key_count() -> int:
		return _count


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
var _saved_env_fog_color: Color = MapPalette.DEFAULT_FOG
var _saved_sky_mat: Material = null
var _saved_sun_light: DirectionalLight3D = null
var _saved_sun_rot: Vector3 = Vector3(-44.0, 34.0, 0.0)
var _saved_sun_col: Color = MapPalette.DEFAULT_SUN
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

# 2D chrome: one screen language for both views
var _hud_built: bool = false
var _hud_layer: Control = null
var _callout_overlay: TacticalCalloutOverlay = null
var _map_mode: String = MODE_LOCAL
var _selected_pin_id: String = ""
var _selected_pin_data: Dictionary = {}
var _drag_moved_px: float = 0.0

# Header plate (top left): mode tabs, overline, title, meta line
var _header_plate: PanelContainer = null
var _mode_tabs: DS.DSTabBar = null
var _header_overline_lbl: Label = null
var _header_title_lbl: Label = null
var _header_meta_lbl: Label = null

# Utility plate (top right): time of day, studio, close
var _utility_plate: PanelContainer = null
var _tod_tabs: DS.DSTabBar = null
var _btn_studio: DS.DSButton = null
var _btn_close_map: DS.DSButton = null

# Info cards (same component in both views) and key hint footers (same component in both views)
var _detail_card: MapInfoCard = null
var _detail_travel_btn: DS.DSButton = null
var _local_hints: MapKeyHints = null
var _atlas_hero_card: MapInfoCard = null
var _atlas_hero_dive_btn: DS.DSButton = null
var _atlas_hints: MapKeyHints = null

# Atlas city drawer (bottom left)
var _continent_selector_panel: PanelContainer = null
var _continent_tabs: DS.DSTabBar = null
var _continent_city_grid: GridContainer = null
var _continent_city_buttons: Dictionary = {}  # city_id -> DSCard
var _selected_continent: String = "North America"

var _presence_text: String = ""
var _detail_card_key: String = ""

const MARKER_TILE_LG: float = float(DS.MARKER_TILE)
const MARKER_TILE_SM: float = float(DS.MARKER_TILE)
const FOCUS_LABEL_H: int = 28
const LABEL_GAP_PX: float = 6.0
const DRAWER_MAX_W: float = 960.0
const CONTINENT_ORDER: Array[String] =["North America", "South America", "Europe", "Asia", "Africa"]
const CONTINENT_SHORT: Dictionary = {
	"North America": "N. America",
	"South America": "S. America",
	"Europe": "Europe",
	"Asia": "Asia",
	"Africa": "Africa",
}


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
		_update_callout_projections()


func _unhandled_key_input(event: InputEvent) -> void:
	## The keys the chrome shows as keycaps: ESC closes, ENTER dives or travels, Q and E cycle
	## continents, LEFT and RIGHT cycle cities in the atlas.
	if not visible or not _is_active or _flying_down or _atlas_diving:
		return
	var ek := event as InputEventKey
	if ek == null or not ek.pressed or ek.echo:
		return
	var handled: bool = false
	match ek.keycode:
		KEY_ESCAPE:
			close_map_pressed.emit()
			handled = true
		KEY_ENTER, KEY_KP_ENTER:
			if _map_mode == MODE_ATLAS and not _atlas_focused_city_id.is_empty():
				begin_atlas_cloud_dive(_atlas_focused_city_id)
				handled = true
			elif _map_mode == MODE_LOCAL and not _selected_pin_data.is_empty():
				_emit_district_drop(String(_selected_pin_data["district_id"]), _selected_pin_data["spawn_pos"] as Vector3)
				handled = true
		KEY_Q, KEY_E:
			if _map_mode == MODE_ATLAS:
				var ci: int = CONTINENT_ORDER.find(_selected_continent)
				var step: int = 1 if ek.keycode == KEY_E else -1
				select_continent_tab(CONTINENT_ORDER[posmod(maxi(ci, 0) + step, CONTINENT_ORDER.size())], true)
				handled = true
		KEY_LEFT, KEY_RIGHT:
			if _map_mode == MODE_ATLAS and _world_disc != null and is_instance_valid(_world_disc):
				var order: Array[String] = _world_disc.get_wedge_order()
				order.append("tokyo_shibuya")
				var cur_i: int = order.find(_atlas_focused_city_id)
				var step_dir: int = 1 if ek.keycode == KEY_RIGHT else -1
				focus_atlas_city(order[posmod(maxi(cur_i, 0) + step_dir, order.size())], true)
				handled = true
	if handled and is_inside_tree():
		get_viewport().set_input_as_handled()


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
		var col: Color = raw.get("color", MapPalette.BEACON_TRAINER) as Color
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
		var p_col: Color = raw_p.get("color", MapPalette.BEACON_PEER) as Color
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
	if _tod_tabs != null:
		_tod_tabs.set_active_tab(norm)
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
	if _mode_tabs != null:
		_mode_tabs.set_active_tab(_map_mode)
	if _continent_selector_panel != null:
		_continent_selector_panel.visible = is_atlas
	if _atlas_hero_card != null:
		_atlas_hero_card.visible = is_atlas
	if _local_hints != null:
		_local_hints.visible = not is_atlas
	_refresh_header()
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


func set_companion_form(_form_id: String) -> void:
	## Kept for MainController. The atlas card speaks for Lumi with a signal caption, the one
	## Lumi language of a prompt plate, so there is no second Lumi body here to restyle.
	pass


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
		_cloud_dive_veil.color = MapPalette.CLOUD_DIVE_VEIL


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
		_hud_layer.modulate = MapPalette.WHITE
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
		_hud_layer.modulate = MapPalette.WHITE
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
		_hud_layer.modulate = MapPalette.WHITE
	if _cloud_dive_veil != null and is_instance_valid(_cloud_dive_veil):
		_cloud_dive_veil.visible = false
	if _world_disc != null and is_instance_valid(_world_disc):
		_world_disc.visible = false
		_world_disc.set_hovered_city("")
		_world_disc.set_selected_city("")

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
		_hud_layer.modulate = MapPalette.WHITE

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
	var target: Vector3 = ATLAS_DISC_ORIGIN + Vector3(0.0, -3.4, 0.0)
	# The focused city is the subject: pull the aim toward it so it lands front and center.
	if _map_mode == MODE_ATLAS and _is_active and not _title_disc_backdrop_active and not _atlas_focused_city_id.is_empty() \
			and _world_disc != null and is_instance_valid(_world_disc):
		var focus_pt: Vector3 = _world_disc.get_city_label_anchor(_atlas_focused_city_id, 20.0) - Vector3(0.0, ATLAS_FOCUS_DROP_M, 0.0)
		target = target.lerp(focus_pt, ATLAS_FOCUS_PULL)
	if hero_card_open:
		# Shift the aim right so the subject centers in the open stage left of the card.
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
		_cloud_dive_veil.color = DS.alpha(MapPalette.CLOUD_DIVE_VEIL, clampf(veil_a * 0.96, 0.0, 0.96))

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
	env.fog_light_color = _saved_env_fog_color.lerp(MapPalette.TACTICAL_FOG, w * 0.72)


func _apply_atlas_golden_environment() -> void:
	var we := _find_world_environment()
	if we == null or we.environment == null:
		return
	_save_world_env_once()
	var env := we.environment
	env.fog_enabled = true
	env.fog_density = 0.00055
	env.fog_light_color = MapPalette.ATLAS_FOG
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
		_atlas_sky_mat.set_shader_parameter("sky_top_color", MapPalette.ATLAS_SKY_TOP)
		_atlas_sky_mat.set_shader_parameter("sky_mid_color", MapPalette.ATLAS_SKY_MID)
		_atlas_sky_mat.set_shader_parameter("sky_horizon_color", MapPalette.ATLAS_SKY_HORIZON)
		_atlas_sky_mat.set_shader_parameter("ground_horizon_color", MapPalette.ATLAS_GROUND_HORIZON)
		_atlas_sky_mat.set_shader_parameter("ground_bottom_color", MapPalette.ATLAS_GROUND_BOTTOM)
		_atlas_sky_mat.set_shader_parameter("cloud_lit_color", MapPalette.ATLAS_CLOUD_LIT)
		_atlas_sky_mat.set_shader_parameter("cloud_shadow_color", MapPalette.ATLAS_CLOUD_SHADOW)
		_atlas_sky_mat.set_shader_parameter("cloud_density", 0.85)
		_atlas_sky_mat.set_shader_parameter("star_intensity", 0.0)
		_atlas_sky_mat.set_shader_parameter("nebula_intensity", 0.0)
		env.sky.sky_material = _atlas_sky_mat
	var sun := _find_sun_light()
	if sun != null:
		sun.rotation_degrees = Vector3(-28.0, -32.0, 0.0)
		sun.light_color = MapPalette.ATLAS_SUN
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
	var core_col := p_col.lerp(MapPalette.WHITE, 0.55)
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
		var spire_mat := _make_unshaded_mat(MapPalette.BEACON_SPIRE)
		spire_mi.material_override = spire_mat
		pin_root.add_child(spire_mi)

		var diamond_mi := MeshInstance3D.new()
		diamond_mi.name = "PinDiamond"
		diamond_mi.mesh = _build_beacon_diamond_mesh(1.22)
		diamond_mi.position = Vector3(0.0, 17.5, 0.0)
		var diamond_mat := _make_unshaded_mat(MapPalette.BEACON_DIAMOND)
		diamond_mi.material_override = diamond_mat
		pin_root.add_child(diamond_mi)

		var ring_mi := MeshInstance3D.new()
		ring_mi.name = "PinPulseRing"
		ring_mi.mesh = _build_flat_annulus(2.2, 2.85, 24)
		ring_mi.position = Vector3(0.0, 0.48, 0.0)
		var ring_mat := _make_unshaded_mat(MapPalette.BEACON_RING)
		ring_mi.material_override = ring_mat
		pin_root.add_child(ring_mi)

		_live_beacon_3d_pool.append({
			"root": pin_root,
			"spire_mat": spire_mat,
			"diamond": diamond_mi,
			"diamond_mat": diamond_mat,
			"ring": ring_mi,
			"ring_mat": ring_mat,
			"base_color": MapPalette.BEACON_TRAINER,
		})

	for i in range(_live_beacon_3d_pool.size()):
		var rec: Dictionary = _live_beacon_3d_pool[i]
		var rnode: Node3D = rec["root"]
		if i < needed:
			var sp: Dictionary = _live_beacon_specs[i]
			var wp: Vector3 = sp["pos"] as Vector3
			var col: Color = sp["color"] as Color
			var hi_col: Color = col.lerp(MapPalette.WHITE, 0.35)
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
			var hi := base_c.lerp(MapPalette.WHITE, 0.35)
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

	var wv_frame := MapPalette.FRAME_WEST_VILLAGE
	var amber_frame := MapPalette.FRAME_AMBER
	var astor_frame := MapPalette.FRAME_ASTOR
	var cyan_frame := MapPalette.FRAME_CYAN
	var avenue_col := MapPalette.AVENUE
	var spine_col := MapPalette.SPINE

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
	u_sp = _emit_ribbon(st, Vector2(0.0, 0.0), Vector2(13.8, -11.2), 0.42, MapPalette.RIBBON_VOLTCOIL, u_sp)
	_emit_ribbon(st, Vector2(0.0, 0.0), Vector2(0.0, 232.0), 0.62, spine_col, u_sp)
	_emit_ribbon(st, Vector2(0.0, 0.0), Vector2(-232.0, 10.0), 0.56, MapPalette.RIBBON_WEST_VILLAGE, 0.0)
	_emit_ribbon(st, Vector2(0.0, 0.0), Vector2(246.0, 6.0), 0.56, MapPalette.RIBBON_ASTOR, 0.0)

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
		var c_bot := DS.alpha(MapPalette.GROUND_BAND_BOTTOM, fade * 0.58)
		var c_top := DS.alpha(MapPalette.GROUND_BAND_TOP, fade * 0.78)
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
	if _map_camera == null or not _map_camera.is_inside_tree():
		_callout_overlay.callouts = []
		_callout_overlay.live_beacons = []
		_callout_overlay.atlas_labels = []
		_callout_overlay.label_plates = []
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
	var bounds := _marker_bounds(vp_sz)
	var chrome := get_chrome_rects()
	var out: Array[Dictionary] = []
	var live_out: Array[Dictionary] = []
	var labels: Array[Dictionary] = []

	# 1. Habitat, landmark and district pins (16 px tiles)
	var is_4d := _is_four_district_mode()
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
		if not _marker_point_free(screen_pt, bounds, chrome):
			continue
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
			"hit_rect": _tile_rect(screen_pt, MARKER_TILE_LG),
			"visible": true,
		})

	# 2. Live trainers and connected scouts (12 px tiles)
	for bspec in _live_beacon_specs:
		var b_world: Vector3 = (bspec["pos"] as Vector3) + Vector3(0.0, 14.0, 0.0)
		if _map_camera.is_position_behind(b_world):
			continue
		var b_pt: Vector2 = _map_camera.unproject_position(b_world)
		if not _marker_point_free(b_pt, bounds, chrome):
			continue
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
			"hit_rect": _tile_rect(b_pt, MARKER_TILE_SM),
			"visible": true,
		})

	# 3. District names, each on its own caption plate. A district whose name a visible pin already
	# carries is skipped, so no name shows twice.
	var pin_titles: Dictionary = {}
	for src_titles in [out, live_out]:
		for t_item in src_titles:
			pin_titles[String(t_item["title"]).to_upper()] = true
	for ml in MACRO_DISTRICT_LABELS:
		if bool(ml.get("expansion", false)) and not is_4d:
			continue
		if pin_titles.has(String(ml["name"]).to_upper()):
			continue
		var wp: Vector3 = ml["pos"] as Vector3
		if _map_camera.is_position_behind(wp):
			continue
		var sp: Vector2 = _map_camera.unproject_position(wp)
		if not _marker_point_free(sp, bounds, chrome):
			continue
		var d_txt: String = String(ml["name"])
		var d_sz := _caption_plate_size(d_txt)
		labels.append({
			"id": "district_" + String(ml["id"]),
			"text": d_txt,
			"rect": Rect2(sp - d_sz * 0.5, d_sz),
			"owner_id": "",
			"focus": false,
			"strong": false,
		})

	# 4. Every pin carries a label: the focused pin (selected, else hovered) owns the tall underlined
	# plate, every other landmark, trainer and scout a caption plate above its tile. The solver below
	# moves plates apart and leaves a hairline back to the tile.
	var focus_id: String = _selected_pin_id if not _selected_pin_id.is_empty() else _callout_overlay.hovered_id
	for src in [out, live_out]:
		for item in src:
			var pin_id: String = String(item["id"])
			var pin_tile: Rect2 = item["hit_rect"]
			if pin_id == focus_id:
				labels.append(_focus_label_for(String(item["title"]), pin_tile, focus_id, ""))
				continue
			var p_sz := _caption_plate_size(String(item["title"]))
			labels.append({
				"id": "pin_" + pin_id,
				"text": String(item["title"]),
				"rect": Rect2(Vector2(roundf(pin_tile.get_center().x - p_sz.x * 0.5), pin_tile.position.y - LABEL_GAP_PX - p_sz.y), p_sz),
				"owner_id": pin_id,
				"focus": false,
				"strong": false,
			})

	_solve_marker_layout([out, live_out], labels, chrome, bounds)

	_callout_overlay.callouts = out
	_callout_overlay.live_beacons = live_out
	_callout_overlay.label_plates = labels
	_callout_overlay.macro_labels = []
	_callout_overlay.selected_id = _selected_pin_id
	_callout_overlay.queue_redraw()

	if not _selected_pin_id.is_empty():
		_refresh_detail_card_for_selected()


func _update_atlas_callout_projections(vp_sz: Vector2) -> void:
	_callout_overlay.is_atlas_mode = true
	_callout_overlay.callouts = []
	_callout_overlay.live_beacons = []
	_callout_overlay.macro_labels = []
	_callout_overlay.atlas_current_city_id = _atlas_active_city_id
	var atlas_out: Array[Dictionary] = []
	var labels: Array[Dictionary] = []
	if _world_disc == null or not is_instance_valid(_world_disc) or _map_camera == null:
		_callout_overlay.atlas_labels = atlas_out
		_callout_overlay.label_plates = labels
		_callout_overlay.atlas_hover_card = {}
		_callout_overlay.queue_redraw()
		return

	var bounds := _marker_bounds(vp_sz)
	var chrome := get_chrome_rects()
	var cids: Array[String] = _world_disc.get_wedge_order()
	cids.append("tokyo_shibuya")
	var hov_cid: String = _world_disc.get_hovered_city()
	var focus_cid: String = hov_cid if not hov_cid.is_empty() else _atlas_focused_city_id
	var labeled: Dictionary = {}
	for c_spec in CityRegistryCls.get_cities_by_continent(true).get(_selected_continent, []):
		labeled[String(c_spec.get("city_id", ""))] = true
	labeled[_atlas_active_city_id] = true
	labeled[focus_cid] = true

	for cid in cids:
		var spec := CityRegistryCls.get_city_spec(cid)
		var anc_3d: Vector3 = _world_disc.get_city_label_anchor(cid, 25.5)
		if _map_camera.is_position_behind(anc_3d):
			continue
		var sp: Vector2 = _map_camera.unproject_position(anc_3d)
		if not _marker_point_free(sp, bounds, chrome):
			continue
		# A marker always carries a label: cities of other continents show no bare tile. They stay
		# reachable through the continent tabs and by hovering their wedge on the disc.
		if not labeled.has(cid):
			continue
		var cname: String = String(spec.get("name", cid))
		var is_focus: bool = (cid == focus_cid)
		var tile := _tile_rect(sp, MARKER_TILE_LG if (is_focus or cid == _atlas_active_city_id) else MARKER_TILE_SM)
		atlas_out.append({
			"city_id": cid,
			"name": cname,
			"anchor": sp,
			"hit_rect": tile,
			"visible": true,
		})
		if is_focus:
			labels.append(_focus_label_for(cname, tile, cid, cid))
		else:
			var l_sz := _caption_plate_size(cname)
			labels.append({
				"id": "city_" + cid,
				"text": cname,
				"rect": Rect2(Vector2(sp.x - l_sz.x * 0.5, tile.position.y - LABEL_GAP_PX - l_sz.y), l_sz),
				"owner_id": cid,
				"city_id": cid,
				"focus": false,
				"strong": cid == _atlas_active_city_id,
			})

	_solve_marker_layout([atlas_out], labels, chrome, bounds)

	_callout_overlay.atlas_labels = atlas_out
	_callout_overlay.label_plates = labels
	_callout_overlay.hovered_id = focus_cid
	_callout_overlay.selected_id = _atlas_focused_city_id
	_callout_overlay.atlas_hover_card = _world_disc.get_city_hover_summary(focus_cid) if not focus_cid.is_empty() else {}
	_callout_overlay.queue_redraw()


func _marker_bounds(vp_sz: Vector2) -> Rect2:
	var mx: float = DS.compute_safe_margin_x(vp_sz.x, float(DS.MARGIN))
	return Rect2(Vector2(mx, float(DS.MARGIN)), Vector2(vp_sz.x - mx * 2.0, vp_sz.y - float(DS.MARGIN) * 2.0))


func _marker_point_free(pt: Vector2, bounds: Rect2, chrome: Array[Rect2]) -> bool:
	## A marker is drawn only where its true anchor is open stage: inside the margins, not under chrome.
	if not bounds.grow(-float(MARKER_TILE_LG)).has_point(pt):
		return false
	for c in chrome:
		if c.grow(float(DS.SPACE_SM)).has_point(pt):
			return false
	return true


static func _tile_rect(center: Vector2, px: float) -> Rect2:
	return Rect2(Vector2(roundf(center.x - px * 0.5), roundf(center.y - px * 0.5)), Vector2(px, px))


static func _caption_plate_size(text: String) -> Vector2:
	var w: float = ceilf((DS.text_size(text.to_upper(), DS.Type.CAPTION).x + float(DS.SPACE_LG)) / 4.0) * 4.0
	return Vector2(w, float(DS.TAG_H_MID))


func _focus_label_for(text: String, owner_rect: Rect2, owner_id: String, city_id: String) -> Dictionary:
	## The focused label is the same CAPTION caps as every other marker label; only its plate is
	## taller, brighter and underlined.
	var w: float = ceilf((DS.text_size(text.to_upper(), DS.Type.CAPTION).x + float(DS.SPACE_XL)) / 4.0) * 4.0
	var h: float = float(FOCUS_LABEL_H)
	var oc: Vector2 = owner_rect.get_center()
	return {
		"id": "focus_" + owner_id,
		"text": text,
		"rect": Rect2(Vector2(roundf(oc.x - w * 0.5), owner_rect.position.y - LABEL_GAP_PX - h), Vector2(w, h)),
		"owner_id": owner_id,
		"city_id": city_id,
		"focus": true,
		"strong": true,
	}


func _solve_marker_layout(marker_lists: Array, labels: Array[Dictionary], chrome: Array[Rect2], bounds: Rect2) -> void:
	## One LabelRepulsionSolver pass over every marker and label of the view. Chrome panels are fixed
	## obstacles, markers barely move (they mark a real place), labels move freely. Afterwards each
	## label learns its owner's final rect so the overlay can draw a leader when it had to move.
	var items: Array[Dictionary] = []
	for c in chrome:
		items.append({"kind": "chrome", "rect": c.grow(float(DS.HALF)), "priority": 100, "fixed": true})
	for li in range(marker_lists.size()):
		var lst: Array = marker_lists[li]
		for mi in range(lst.size()):
			var m: Dictionary = lst[mi]
			items.append({"kind": "marker", "list": li, "idx": mi, "rect": m["hit_rect"], "anchor": m["anchor"], "priority": 2})
	for lbi in range(labels.size()):
		var lb: Dictionary = labels[lbi]
		items.append({"kind": "label", "idx": lbi, "rect": lb["rect"], "priority": 1 if bool(lb.get("focus", false)) else 0})
	RepulsionSolver.solve_non_overlapping_rects(items, bounds, float(DS.HALF), 24)
	var owner_rects: Dictionary = {}
	for it in items:
		var kind: String = String(it["kind"])
		if kind == "marker":
			var m_lst: Array = marker_lists[int(it["list"])]
			var md: Dictionary = m_lst[int(it["idx"])]
			md["hit_rect"] = it["rect"]
			owner_rects[String(md.get("city_id", md.get("id", "")))] = it["rect"]
		elif kind == "label":
			labels[int(it["idx"])]["rect"] = it["rect"]
	for lb in labels:
		var oid: String = String(lb.get("owner_id", ""))
		lb["owner_rect"] = owner_rects.get(oid, Rect2()) if not oid.is_empty() else Rect2()


func get_visible_label_rects() -> Array[Rect2]:
	## Every drawn marker tile and label plate, for the zero-overlap checks.
	var rects: Array[Rect2] = []
	if _callout_overlay == null:
		return rects
	if _callout_overlay.is_atlas_mode:
		for al in _callout_overlay.atlas_labels:
			rects.append(al["hit_rect"] as Rect2)
	else:
		for item in _callout_overlay.callouts:
			rects.append(item["hit_rect"] as Rect2)
		for b in _callout_overlay.live_beacons:
			rects.append(b["hit_rect"] as Rect2)
	for lp in _callout_overlay.label_plates:
		rects.append(lp["rect"] as Rect2)
	return rects


func get_chrome_rects() -> Array[Rect2]:
	## Screen rects of the visible chrome panels of the current view.
	var out: Array[Rect2] = []
	for c in [_header_plate, _utility_plate, _detail_card, _atlas_hero_card, _continent_selector_panel, _local_hints]:
		var ctrl := c as Control
		if ctrl != null and ctrl.is_visible_in_tree() and ctrl.size.x > 1.0 and ctrl.size.y > 1.0:
			out.append(ctrl.get_global_rect())
	return out


# -----------------------------------------------------------------------------
# Chrome: one screen language for the World Atlas and the Local Tactical Map
# -----------------------------------------------------------------------------

func _ensure_hud_built() -> void:
	if _hud_built:
		return
	_hud_built = true
	_build_hud()


func _build_hud() -> void:
	DS.ensure_fonts()
	_hud_layer = Control.new()
	_hud_layer.name = "MapHUDLayer"
	_hud_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_layer)

	# 1. Markers and labels over the 3D view
	_callout_overlay = TacticalCalloutOverlay.new()
	_callout_overlay.name = "TacticalCalloutOverlay"
	_callout_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_layer.add_child(_callout_overlay)

	# 2. Header plate (top left): mode tabs, then overline, title and meta line
	_header_plate = DS.make_plate(DS.PLATE, DS.SPACE_MD, DS.SPACE_SM)
	_header_plate.name = "MapHeaderPlate"
	_header_plate.mouse_filter = Control.MOUSE_FILTER_STOP
	_hud_layer.add_child(_header_plate)
	var h_col := DS.make_col(DS.SPACE_SM)
	h_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header_plate.add_child(h_col)
	_mode_tabs = DS.DSTabBar.new()
	_mode_tabs.name = "MapModeTabs"
	var mode_defs: Array[Dictionary] = [
		{"id": MODE_LOCAL, "label": "Local map"},
		{"id": MODE_ATLAS, "label": "World atlas"},
	]
	_mode_tabs.configure_tabs(mode_defs, MODE_LOCAL, DS.SIGNAL, true)
	_mode_tabs.tab_selected.connect(func(tab_id: String): set_map_mode(tab_id))
	h_col.add_child(_mode_tabs)
	var t_col := DS.make_col(DS.SQUARE)
	t_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h_col.add_child(t_col)
	_header_overline_lbl = DS.make_label("New York", DS.Type.CAPTION, DS.INK_3)
	_header_overline_lbl.name = "MapHeaderOverline"
	t_col.add_child(_header_overline_lbl)
	_header_title_lbl = DS.make_label("Lower Manhattan", DS.Type.TITLE, DS.INK)
	_header_title_lbl.name = "MapHeaderTitle"
	t_col.add_child(_header_title_lbl)
	_header_meta_lbl = DS.make_label("", DS.Type.CAPTION, DS.INK_3)
	_header_meta_lbl.name = "MapHeaderMeta"
	t_col.add_child(_header_meta_lbl)

	# 3. Utility plate (top right): time of day, studio, close with its keycap
	_utility_plate = DS.make_plate(DS.PLATE, DS.SPACE_SM, DS.SPACE_SM)
	_utility_plate.name = "MapUtilityPlate"
	_utility_plate.mouse_filter = Control.MOUSE_FILTER_STOP
	_utility_plate.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hud_layer.add_child(_utility_plate)
	var u_row := DS.make_row(DS.SPACE_SM)
	u_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_utility_plate.add_child(u_row)
	_tod_tabs = DS.DSTabBar.new()
	_tod_tabs.name = "TimeOfDayTabs"
	var tod_defs: Array[Dictionary] = [
		{"id": "noon", "label": "Day"},
		{"id": "sunset", "label": "Sunset"},
		{"id": "twilight", "label": "Night"},
	]
	_tod_tabs.configure_tabs(tod_defs, _current_time_of_day, DS.SIGNAL, true)
	_tod_tabs.tab_selected.connect(func(tab_id: String): set_time_of_day_preset(tab_id, true))
	u_row.add_child(_tod_tabs)
	u_row.add_child(DS.make_hairline(false))
	_btn_studio = DS.make_button("Studio", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", float(DS.BTN_H_SM))
	_btn_studio.name = "BtnStudio"
	_btn_studio.pressed.connect(func(): back_to_inspect_pressed.emit())
	u_row.add_child(_btn_studio)
	_btn_close_map = DS.make_button("Close", DS.DSButton.Kind.GHOST, DS.SIGNAL, "ESC", float(DS.BTN_H_SM))
	_btn_close_map.name = "BtnCloseMap"
	_btn_close_map.pressed.connect(func(): close_map_pressed.emit())
	u_row.add_child(_btn_close_map)

	# 4. Atlas: city drawer (bottom left) and destination card (bottom right)
	_build_five_continent_city_selector()
	_atlas_hero_card = MapInfoCard.new()
	_atlas_hero_card.name = "AtlasDestinationHeroCard"
	_atlas_hero_card.visible = false
	_hud_layer.add_child(_atlas_hero_card)
	_atlas_hero_dive_btn = _atlas_hero_card.cta
	_atlas_hero_dive_btn.name = "AtlasDiveToCityButton"
	_atlas_hero_dive_btn.pressed.connect(func():
		if not _atlas_focused_city_id.is_empty():
			begin_atlas_cloud_dive(_atlas_focused_city_id)
	)

	# 5. Tactical: pin detail card (bottom right, same component) and key hints (bottom left)
	_detail_card = MapInfoCard.new()
	_detail_card.name = "FocusedPinDetailCard"
	_detail_card.visible = false
	_hud_layer.add_child(_detail_card)
	_detail_travel_btn = _detail_card.cta
	_detail_travel_btn.name = "FastTravelButton"
	_detail_travel_btn.pressed.connect(func():
		if not _selected_pin_data.is_empty():
			_emit_district_drop(String(_selected_pin_data["district_id"]), _selected_pin_data["spawn_pos"] as Vector3)
	)
	_local_hints = MapKeyHints.new()
	_local_hints.name = "MapQuietHint"
	_local_hints.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_local_hints.set_hints([["DRAG", "Orbit"], ["WHEEL", "Zoom"], ["CLICK", "Select"]])
	_hud_layer.add_child(_local_hints)

	# 6. Warm cloud veil for the 0.9 s dive through the cloud sea (hidden otherwise)
	_cloud_dive_veil = ColorRect.new()
	_cloud_dive_veil.name = "AtlasCloudDiveVeil"
	_cloud_dive_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cloud_dive_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cloud_dive_veil.color = MapPalette.CLOUD_DIVE_VEIL
	_cloud_dive_veil.visible = false
	add_child(_cloud_dive_veil)

	set_map_mode(MODE_LOCAL)


func _build_five_continent_city_selector() -> void:
	_continent_selector_panel = DS.make_plate(DS.PANEL, DS.SPACE_LG, DS.SPACE_MD)
	_continent_selector_panel.name = "WorldAtlasDrawer"
	_continent_selector_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_continent_selector_panel.visible = false
	_continent_selector_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hud_layer.add_child(_continent_selector_panel)

	var vb := DS.make_col(DS.SPACE_SM)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_continent_selector_panel.add_child(vb)

	var top_row := DS.make_row(DS.SPACE_LG)
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(top_row)
	_continent_tabs = DS.DSTabBar.new()
	_continent_tabs.name = "ContinentTabs"
	var tabs: Array[Dictionary] = []
	for cont in CONTINENT_ORDER:
		tabs.append({"id": cont, "label": String(CONTINENT_SHORT.get(cont, cont))})
	_continent_tabs.configure_tabs(tabs, _selected_continent, DS.SIGNAL, true)
	_continent_tabs.set_cycle_keys("Q", "E")
	_continent_tabs.tab_selected.connect(func(tab_id: String): select_continent_tab(tab_id, true))
	top_row.add_child(_continent_tabs)
	var sp_r := Control.new()
	sp_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(sp_r)
	_atlas_hints = MapKeyHints.new()
	_atlas_hints.name = "AtlasKeyHints"
	_atlas_hints.set_embedded(true)
	_atlas_hints.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_atlas_hints.set_hints([["DRAG", "Orbit"], ["CLICK", "Focus"], ["ENTER", "Dive"]])
	top_row.add_child(_atlas_hints)

	_continent_city_grid = GridContainer.new()
	_continent_city_grid.name = "ContinentCityGrid"
	_continent_city_grid.columns = 6
	_continent_city_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_continent_city_grid.add_theme_constant_override("h_separation", DS.SPACE_SM)
	_continent_city_grid.add_theme_constant_override("v_separation", DS.SPACE_SM)
	vb.add_child(_continent_city_grid)

	select_continent_tab(_selected_continent, false)


func _refresh_header() -> void:
	if _header_title_lbl == null:
		return
	if _map_mode == MODE_ATLAS:
		_header_overline_lbl.text = "World atlas"
		_header_title_lbl.text = _selected_continent
		_header_meta_lbl.text = "%d cities · %d continents" % [CityRegistryCls.ALL_CITY_SPECS.size(), CONTINENT_ORDER.size()]
	else:
		_header_overline_lbl.text = "New York"
		_header_title_lbl.text = "Lower Manhattan" if _get_loaded_chunk_count() > 2 else "Greenwich Village and SoHo"
		_header_meta_lbl.text = _presence_text
	_header_meta_lbl.visible = not _header_meta_lbl.text.is_empty()


func _refresh_atlas_hero_card() -> void:
	if _atlas_hero_card == null:
		return
	var cid: String = _atlas_focused_city_id if not _atlas_focused_city_id.is_empty() else _atlas_active_city_id
	var spec: Dictionary = CityRegistryCls.get_city_spec(cid)
	if spec.is_empty():
		return
	var is_here: bool = (cid == _atlas_active_city_id)
	var city_name: String = String(spec.get("name", cid))
	var sub_s: String = String(spec.get("subtitle", ""))
	if sub_s.is_empty():
		sub_s = "Explore the streets, battle courts and regional Scanmon of %s." % city_name
	var wx_s: String = String(spec.get("weather_kind", "sunlit")).replace("_", " ").capitalize()
	var peers_n: int = _world_disc.get_peer_count_for_city(cid) if _world_disc != null and is_instance_valid(_world_disc) else 0
	var chips: Array = [["Weather", wx_s], ["Scouts", str(peers_n)]]
	var tip: String = String(ATLAS_LUMI_TIPS.get(cid, "Look for sunlit landmarks and curiosity props around the %s plaza." % city_name))
	_atlas_hero_card.set_content(
		String(spec.get("country", spec.get("continent", ""))),
		"You are here" if is_here else "Destination",
		city_name,
		sub_s,
		chips,
		tip,
		("Return to %s" % city_name) if is_here else ("Dive to %s" % city_name)
	)


func _sync_atlas_city_button_highlights() -> void:
	for cid in _continent_city_buttons.keys():
		var card: DS.DSCard = _continent_city_buttons[cid]
		if card != null and is_instance_valid(card):
			card.set_selected(String(cid) == _atlas_focused_city_id)


func _sync_ultrawide_map_layout() -> void:
	var vp: Vector2 = size
	if (vp.x < 100.0 or vp.y < 100.0) and is_inside_tree():
		vp = get_viewport_rect().size
	if vp.x < 100.0 or vp.y < 100.0:
		vp = Vector2(1280.0, 800.0)
	var mx: float = DS.compute_safe_margin_x(vp.x, float(DS.MARGIN))
	var my: float = float(DS.MARGIN)
	var card_w: float = MapInfoCard.CARD_W
	if _header_plate != null:
		_place(_header_plate, Vector4(0.0, 0.0, 0.0, 0.0), Vector4(mx, my, mx, my))
	if _utility_plate != null:
		_place(_utility_plate, Vector4(1.0, 0.0, 1.0, 0.0), Vector4(-mx, my, -mx, my))
	for card in [_detail_card, _atlas_hero_card]:
		if card != null:
			var c := card as Control
			c.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			c.grow_vertical = Control.GROW_DIRECTION_BEGIN
			_place(c, Vector4(1.0, 1.0, 1.0, 1.0), Vector4(-mx - card_w, -my, -mx, -my))
	if _local_hints != null:
		_place(_local_hints, Vector4(0.0, 1.0, 0.0, 1.0), Vector4(mx, -my, mx, -my))
	if _continent_selector_panel != null:
		var drawer_w: float = minf(DRAWER_MAX_W, vp.x - mx * 2.0 - card_w - float(DS.SPACE_LG))
		_place(_continent_selector_panel, Vector4(0.0, 1.0, 0.0, 1.0), Vector4(mx, -my, mx + drawer_w, -my))


static func _place(ctrl: Control, anchors: Vector4, offsets: Vector4) -> void:
	## anchors and offsets as (left, top, right, bottom). Content-sized panels grow from the anchor.
	ctrl.anchor_left = anchors.x
	ctrl.anchor_top = anchors.y
	ctrl.anchor_right = anchors.z
	ctrl.anchor_bottom = anchors.w
	ctrl.offset_left = offsets.x
	ctrl.offset_top = offsets.y
	ctrl.offset_right = offsets.z
	ctrl.offset_bottom = offsets.w


func select_continent_tab(continent: String, open_atlas: bool = true) -> void:
	_ensure_hud_built()
	_selected_continent = continent
	if _continent_tabs != null:
		_continent_tabs.set_active_tab(continent)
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
		var is_here: bool = (cid == _atlas_active_city_id)
		var cell := DS.DSCard.new()
		cell.configure_card(DS.CLEAR, true, DS.SPACE_MD, DS.SPACE_SM)
		cell.name = "CityPortalBtn_%s" % cid
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.body.add_theme_constant_override("separation", DS.SQUARE)
		var n_row := DS.make_row(6)
		n_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.body.add_child(n_row)
		if is_here:
			# The current city is marked like the map marker: one signal pip, no extra words.
			var here := HerePip.new()
			here.name = "CityHerePip"
			n_row.add_child(here)
		var n_lbl := DS.make_label(String(c_spec.get("name", cid)), DS.Type.LABEL, DS.INK)
		n_lbl.name = "CityNameLbl"
		n_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n_lbl.clip_text = true
		n_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		n_row.add_child(n_lbl)
		var country_s: String = String(c_spec.get("country", ""))
		var s_lbl := DS.make_label(country_s, DS.Type.CAPTION, DS.INK_3)
		s_lbl.name = "CitySubLbl"
		s_lbl.clip_text = true
		s_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		cell.body.add_child(s_lbl)
		var captured_cid: String = cid
		cell.mouse_entered.connect(func():
			if _world_disc != null and is_instance_valid(_world_disc) and _map_mode == MODE_ATLAS:
				focus_atlas_city(captured_cid, false)
		)
		cell.card_clicked.connect(func():
			if _map_mode == MODE_ATLAS and is_inside_tree() and visible and _world_disc != null and is_instance_valid(_world_disc):
				if captured_cid == _atlas_focused_city_id:
					begin_atlas_cloud_dive(captured_cid)
				else:
					focus_atlas_city(captured_cid, true)
			else:
				map_pulse_triggered.emit()
				warp_city_requested.emit(captured_cid)
		)
		_continent_city_grid.add_child(cell)
		_continent_city_buttons[cid] = cell

	_sync_atlas_city_button_highlights()
	_refresh_header()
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
		return
	var item := _find_pin_data_by_id(_selected_pin_id)
	_refresh_detail_card_for_item(item)


func _refresh_detail_card_for_item(item: Dictionary) -> void:
	if _detail_card == null:
		return
	if item.is_empty() or _map_mode == MODE_ATLAS:
		_selected_pin_data = {}
		_detail_card.visible = false
		return
	_selected_pin_data = item
	var cat_s: String = String(item.get("category", "LANDMARK")).capitalize()
	var dist_s: String = String(item.get("district_label", _human_district_name(String(item.get("district_id", "washington_sq")))))
	var chips: Array = []
	var partner: String = String(item.get("species_name", ""))
	if not partner.is_empty():
		chips.append(["Partner", partner])
	var key: String = "%s|%s" % [String(item.get("id", "")), _map_mode]
	if key != _detail_card_key or not _detail_card.visible:
		_detail_card_key = key
		_detail_card.set_content(
			"%s · %s" % [cat_s, dist_s],
			"",
			String(item.get("title", "Location")),
			String(item.get("subtitle", "")),
			chips,
			"",
			"Fast travel"
		)
	_detail_card.visible = true


func _emit_district_drop(district_id: String, spawn_pos: Vector3) -> void:
	if _flying_down:
		return
	_active_district_id = district_id
	map_pulse_triggered.emit()
	drop_into_district_requested.emit(district_id, spawn_pos)


func _update_telemetry_label() -> void:
	_refresh_header()


func _update_presence_chip() -> void:
	if _live_trainer_count > 0 and _live_peer_count > 0:
		_presence_text = "%d trainers · %d scout%s nearby" % [
			_live_trainer_count,
			_live_peer_count,
			"" if _live_peer_count == 1 else "s",
		]
	elif _live_trainer_count > 0:
		_presence_text = "%d trainer%s nearby" % [_live_trainer_count, "" if _live_trainer_count == 1 else "s"]
	elif _live_peer_count > 0:
		_presence_text = "%d scout%s nearby" % [_live_peer_count, "" if _live_peer_count == 1 else "s"]
	else:
		_presence_text = ""
	_refresh_header()


func _update_scan_wave_hud() -> void:
	# The scan wave is purely visual on the 3D buildings.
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
