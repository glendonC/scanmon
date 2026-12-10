class_name SpeciesTreeOverlay
extends Control
# ui-system: unified
## Species Atlas on the unified UI system.
##
## A pannable, zoomable tree over the dimmed world (`DS.SCRIM`, the city stays visible): one column per
## physical order, a neutral hairline spine from each order header to its species, and one tile family
## for every species (live portrait in a square tile, name, rarity as pips plus a label, Stage I to II
## to III as three square pips joined by hairlines). Pioneer status is a glyph on the portrait tile and
## a label in the drawer. Rarity is never a hue.
## The header carries `Canvas | Grid` tabs, the filter button and XP; filters and sort are DS tab bars in
## a popover and show as stat chips while active. Clicking a tile opens a docked drawer with EVOLVE and
## equip-to-slot as DS buttons. The grid view draws the same tile.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const LocomotionCls = preload("res://creatures/creature_locomotion_profile.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")

signal close_requested
signal specimen_evolved(species_id: String, new_stage: int, updated_bp: Dictionary)
signal equip_to_slot_requested(bp: Dictionary, slot_idx: int)
signal inspect_in_studio_requested(bp: Dictionary)

const FAMILY_ORDERS: Array[Dictionary] = [
	{"id": "VESSEL", "title": "VESSEL", "subtitle": "Mugs, bowls and vessels"},
	{"id": "COIL", "title": "COIL & CIRCUIT", "subtitle": "Coils, amps and controllers"},
	{"id": "OPTICAL", "title": "OPTICAL", "subtitle": "Cameras, prisms and lamps"},
	{"id": "ACOUSTIC", "title": "ACOUSTIC", "subtitle": "Violins, guitars and bells"},
	{"id": "MECHANISM", "title": "MECHANISM", "subtitle": "Horology, gears and boards"},
	{"id": "BOTANICAL", "title": "BOTANICAL", "subtitle": "Bonsai, woven and textiles"},
]

const MYSTERY_SILHOUETTES: Array[Dictionary] = [
	{
		"species_id": "mystery_amphora_vessel",
		"short_name": "Amphora",
		"display_name": "??? Terracotta Amphora",
		"family_order": "VESSEL",
		"rarity_tier": "epic",
		"primary_channel": "Thermal",
		"locomotion_style": "fortress",
		"hint": "Scan an artisanal stoneware pitcher, clay amphora, or cast-iron kettle.",
		"owned": false,
		"is_first_discovery": false,
		"evolution_stage": 1,
		"total_pts": 1290,
	},
	{
		"species_id": "mystery_vacuum_tube_coil",
		"short_name": "Vacuum Synth",
		"display_name": "??? Brass Vacuum Synth",
		"family_order": "COIL",
		"rarity_tier": "rare",
		"primary_channel": "Electric",
		"locomotion_style": "hover",
		"hint": "Scan a vintage tube amplifier, modular synth, or brass oscilloscope.",
		"owned": false,
		"is_first_discovery": false,
		"evolution_stage": 1,
		"total_pts": 1140,
	},
	{
		"species_id": "mystery_brass_astrolabe",
		"short_name": "Astrolabe",
		"display_name": "??? Heirloom Astrolabe",
		"family_order": "OPTICAL",
		"rarity_tier": "mythic",
		"primary_channel": "Optical",
		"locomotion_style": "hover",
		"hint": "Mythic specimen · Scan an antique brass astrolabe, sextant, or crystal telescope.",
		"owned": false,
		"is_first_discovery": false,
		"evolution_stage": 1,
		"total_pts": 1480,
	},
	{
		"species_id": "mystery_concert_gramophone",
		"short_name": "Gramophone",
		"display_name": "??? Brass Gramophone",
		"family_order": "ACOUSTIC",
		"rarity_tier": "mythic",
		"primary_channel": "Acoustic",
		"locomotion_style": "fortress",
		"hint": "Mythic specimen · Scan a brass horn gramophone, cello, or grand acoustic instrument.",
		"owned": false,
		"is_first_discovery": false,
		"evolution_stage": 1,
		"total_pts": 1465,
	},
	{
		"species_id": "mystery_celestial_orrery",
		"short_name": "Orrery",
		"display_name": "??? Celestial Orrery",
		"family_order": "MECHANISM",
		"rarity_tier": "mythic",
		"primary_channel": "Kinetic",
		"locomotion_style": "hover",
		"hint": "Mythic specimen · Scan an heirloom mechanical clockwork orrery or skeleton automaton.",
		"owned": false,
		"is_first_discovery": false,
		"evolution_stage": 1,
		"total_pts": 1490,
	},
	{
		"species_id": "mystery_porcelain_lantern",
		"short_name": "Lantern",
		"display_name": "??? Botanical Lantern",
		"family_order": "BOTANICAL",
		"rarity_tier": "epic",
		"primary_channel": "Fluid",
		"locomotion_style": "springer",
		"hint": "Scan a hand-painted porcelain lantern terrarium or carved wooden loom.",
		"owned": false,
		"is_first_discovery": false,
		"evolution_stage": 1,
		"total_pts": 1275,
	},
]

const ELEMENT_FILTERS: Array[String] = ["All", "Kinetic", "Electric", "Thermal", "Fluid", "Acoustic", "Optical"]
const RARITY_FILTERS: Array[String] = ["All", "Common", "Uncommon", "Rare", "Epic", "Mythic", "Pioneer"]
const LOCO_FILTERS: Array[String] = ["All", "Roller", "Hover", "Springer", "Fortress", "Scuttler"]
const STAGE_FILTERS: Array[String] = ["All", "Stage I", "Stage II", "Stage III"]
const OWNER_FILTERS: Array[String] = ["All", "Owned", "Undiscovered"]
const SORT_MODES: Array[String] = ["Power", "Rarity", "Stage", "Name"]
const FILTER_FACETS: Array = [
	["Element", "element"], ["Rarity", "rarity"], ["Movement", "locomotion"],
	["Stage", "stage"], ["Status", "ownership"], ["Sort", "sort"],
]

# Tile family geometry (world px at zoom 1; the grid uses the same tile)
const TILE_W: float = 200.0
const TILE_H: float = 64.0
const COL_GAP: float = 32.0
const ROW_GAP: float = 12.0
const HEAD_H: float = 32.0
const HEAD_GAP: float = 16.0
const SPINE_INSET: float = 16.0
const TEXT_LOD_ZOOM: float = 0.78
const GRID_CARD: Vector2 = Vector2(232.0, 72.0)
const DRAWER_W: float = 400.0
const TOP_BAR_H: float = 56.0
const RARITY_PIPS: Dictionary = {"common": 1, "uncommon": 2, "rare": 3, "epic": 4, "mythic": 5}
const ROMAN: Array[String] = ["I", "II", "III"]
const HUD_REASON: StringName = &"species_atlas"

var _store: ProgressionStoreCls = null
var _all_entries: Array[Dictionary] = []
var _filtered_entries: Array[Dictionary] = []
var _selected_entry: Dictionary = {}

# Active filter and sort state
var filter_element: String = "All"
var filter_rarity: String = "All"
var filter_locomotion: String = "All"
var filter_stage: String = "All"
var filter_ownership: String = "All"
var sort_mode: String = "Power"

var _view_mode: String = "canvas"  # "canvas" | "grid"
var _hud_hidden: bool = false
var _inspector_open: bool = false
var _filters_open: bool = false

# Chrome
var _backdrop: ColorRect = null
var _canvas_view: InfiniteTaxonomyCanvas = null
var _grid_panel: PanelContainer = null
var _grid_scroll: DS.FadedScroll = null
var _grid_container: GridContainer = null
var _top_bar: PanelContainer = null
var _header: DS.DSScreenHeader = null
var _view_tabs: DS.DSTabBar = null
var _btn_filters: DS.DSButton = null
var _xp_chip: DS.DSStatChip = null
var _chip_row: HBoxContainer = null
var _zoom_lbl: Label = null
var _canvas_footer: PanelContainer = null
var _filter_popover: PanelContainer = null
var _filter_tabs: Dictionary = {}  # facet -> DSTabBar

# Docked inspector drawer (only visible when a tile is selected)
var _drawer_panel: PanelContainer = null
var _detail_portrait: SpeciesPortrait = null
var _detail_title_lbl: Label = null
var _detail_order_lbl: Label = null
var _detail_chips: HFlowContainer = null
var _detail_loco_lbl: Label = null
var _detail_passive_lbl: Label = null
var _detail_breakdown_hdr: Label = null
var _detail_rationale_lbl: Label = null
var _detail_bars_box: VBoxContainer = null
var _evo_box: VBoxContainer = null
var _evo_chain: StageChain = null
var _evo_status_lbl: Label = null
var _evo_bar: NeutralBar = null
var _evolve_btn: DS.DSButton = null
var _detail_equip_hdr: Label = null
var _equip_row: HBoxContainer = null
var _inspect_btn: DS.DSButton = null
var _grid_cards: Dictionary = {}  # species_id -> SpeciesGridCard


# =============================================================================
# Tile family: one drawing for canvas tiles and grid cards
# =============================================================================
static func fit_text(text: String, role: int, max_w: float) -> String:
	## Trims a label with "..." so it never runs past its tile.
	if max_w <= 8.0:
		return ""
	if DS.text_size(text, role).x <= max_w:
		return text
	var t := text
	while t.length() > 1 and DS.text_size(t + "...", role).x > max_w:
		t = t.left(t.length() - 1)
	return t.strip_edges() + "..."


static func display_name_of(e: Dictionary) -> String:
	return String(e.get("display_name", "Scanmon")).replace("??? ", "")


static func tile_name_of(e: Dictionary) -> String:
	## Locked species show a short name on the tile; the full name lives in the tooltip and drawer.
	return String(e.get("short_name", display_name_of(e)))


static func rarity_label_of(e: Dictionary) -> String:
	return String(ProgressionStoreCls.get_rarity_meta(String(e.get("rarity_tier", "common"))).get("label", "COMMON"))


static func draw_rarity_pips(ci: CanvasItem, origin: Vector2, tier: String) -> float:
	## Rarity as a glyph: five 4 px squares, filled by tier. Returns the width used.
	var n: int = int(RARITY_PIPS.get(tier.to_lower(), 1))
	for i in range(5):
		var r := Rect2(origin.x + float(i) * 6.0, origin.y - 2.0, 4.0, 4.0)
		ci.draw_rect(r, DS.INK_2 if i < n else DS.TRACK, true)
	return 30.0


static func draw_stage_pips(ci: CanvasItem, origin: Vector2, stage: int, owned: bool) -> float:
	## Stage I to II to III: three 8 px squares joined by neutral hairlines. Returns the width used.
	for i in range(3):
		var x: float = origin.x + float(i) * 20.0
		var r := Rect2(x, origin.y - 4.0, 8.0, 8.0)
		var reached: bool = owned and (i + 1) <= stage
		ci.draw_rect(r, DS.INK if reached else DS.TRACK, true)
		if i < 2:
			DS.draw_hairline(ci, Vector2(x + 8.0, origin.y), Vector2(x + 20.0, origin.y), DS.HAIRLINE_HI)
	return 48.0


static func draw_species_tile(
	ci: CanvasItem, rect: Rect2, e: Dictionary, tex: Texture2D, selected: bool, hovered: bool, show_text: bool
) -> void:
	var owned: bool = bool(e.get("owned", false))
	var fill: Color = DS.mix_over(DS.PLATE_HI, DS.SIGNAL_WASH) if selected else DS.PLATE_HI
	DS.draw_plate(ci, rect, fill, DS.HAIRLINE_HI if (hovered or selected) else DS.HAIRLINE)
	var side: float = rect.size.y
	var pr := Rect2(rect.position + Vector2(4.0, 4.0), Vector2(side - 8.0, side - 8.0))
	DS.draw_icon_tile(ci, pr, DS.INPUT, DS.HAIRLINE)
	if owned and tex != null:
		ci.draw_texture_rect(tex, pr.grow(-2.0), false)
	elif not owned:
		DS.draw_glyph(ci, "lock", pr.grow(-pr.size.x * 0.3), DS.INK_3)
	else:
		UIKit.draw_channel_icon(ci, String(e.get("primary_channel", "Kinetic")), pr.get_center(), pr.size.x * 0.26, DS.INK_2, 1.5)
	if owned and bool(e.get("is_first_discovery", false)):
		var badge := Rect2(pr.end.x - 16.0, pr.position.y, 16.0, 16.0)
		DS.draw_plate(ci, badge, DS.PLATE, DS.HAIRLINE)
		DS.draw_glyph(ci, "target", badge.grow(-3.0), DS.INK_2)
	if selected:
		DS.draw_underline(ci, rect)
	if not show_text:
		return
	var tx: float = rect.position.x + side + 4.0
	var tw: float = rect.end.x - tx - 8.0
	var y0: float = rect.position.y
	var h: float = rect.size.y
	var name_s := fit_text(tile_name_of(e), DS.Type.LABEL, tw)
	DS.draw_text(ci, Rect2(tx, y0 + h * 0.08, tw, h * 0.30), name_s, DS.Type.LABEL, DS.INK if owned else DS.INK_2)
	var ry: float = y0 + h * 0.52
	var pw: float = draw_rarity_pips(ci, Vector2(tx, ry), String(e.get("rarity_tier", "common")))
	DS.draw_text(ci, Rect2(tx + pw + 6.0, ry - 9.0, tw - pw - 6.0, 18.0), rarity_label_of(e), DS.Type.CAPTION, DS.INK_3)
	var sy: float = y0 + h * 0.80
	if owned:
		var stage: int = clampi(int(e.get("evolution_stage", 1)), 1, 3)
		var sw: float = draw_stage_pips(ci, Vector2(tx, sy), stage, true)
		DS.draw_text(ci, Rect2(tx + sw + 6.0, sy - 9.0, tw - sw - 6.0, 18.0), ROMAN[stage - 1], DS.Type.CAPTION, DS.INK_2)
	else:
		DS.draw_text(ci, Rect2(tx, sy - 9.0, tw, 18.0), "LOCKED", DS.Type.CAPTION, DS.INK_3)


# =============================================================================
# 1. Pannable, zoomable tree canvas
# =============================================================================
class InfiniteTaxonomyCanvas extends Control:
	signal node_clicked(entry: Dictionary)
	signal empty_clicked
	signal zoom_changed(zoom_val: float)

	const MIN_ZOOM: float = 0.38
	const MAX_ZOOM: float = 1.85
	const FIT_MAX_ZOOM: float = 1.15
	const SETTLE_FRAMES: int = 24

	var cam_offset: Vector2 = Vector2.ZERO
	var cam_zoom: float = 1.0
	var _target_offset: Vector2 = Vector2.ZERO
	var _target_zoom: float = 1.0
	## Screen margins the tree must stay clear of (header, chips, footer, drawer).
	var view_insets: Rect2 = Rect2(24.0, 128.0, 24.0, 88.0)  # left, top, right, bottom

	var _heads: Array[Dictionary] = []  # {"rect": Rect2, "title": String, "count": int, "spine_end": float}
	var _nodes: Array[Dictionary] = []  # {"entry", "species_id", "rect": Rect2, "tex"}
	var _bounds: Rect2 = Rect2(0.0, 0.0, 400.0, 300.0)
	var _hovered_sid: String = ""
	var _selected_sid: String = ""
	var _mouse_screen: Vector2 = Vector2.ZERO
	var _dragging: bool = false
	var _drag_moved: float = 0.0
	var _last_drag_pos: Vector2 = Vector2.ZERO
	var _settle_frames: int = 0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true
		mouse_default_cursor_shape = Control.CURSOR_DRAG
		set_process(false)

	func set_selected_species_id(sid: String) -> void:
		_selected_sid = sid
		queue_redraw()

	func rebuild_graph(entries: Array[Dictionary], thumb_resolver: Callable) -> void:
		_heads.clear()
		_nodes.clear()
		var by_order: Dictionary = {}
		for ord_d in FAMILY_ORDERS:
			by_order[String(ord_d["id"])] = []
		for e in entries:
			var oid: String = String(e.get("family_order", "MECHANISM"))
			if not by_order.has(oid):
				by_order[oid] = []
			(by_order[oid] as Array).append(e)
		var max_rows: int = 0
		for oi in range(FAMILY_ORDERS.size()):
			var ord_d: Dictionary = FAMILY_ORDERS[oi]
			var list: Array = by_order.get(String(ord_d["id"]), [])
			var x: float = float(oi) * (TILE_W + COL_GAP)
			max_rows = maxi(max_rows, list.size())
			var last_mid: float = HEAD_H * 0.5
			for idx in range(list.size()):
				var e: Dictionary = list[idx] as Dictionary
				var y: float = HEAD_H + HEAD_GAP + float(idx) * (TILE_H + ROW_GAP)
				var bp: Dictionary = e.get("blueprint", {}) as Dictionary
				var owned: bool = bool(e.get("owned", false))
				_nodes.append({
					"entry": e,
					"species_id": String(e.get("species_id", "")),
					"rect": Rect2(x, y, TILE_W, TILE_H),
					"tex": thumb_resolver.call(bp) if (owned and not bp.is_empty()) else null,
				})
				last_mid = y + TILE_H * 0.5
			_heads.append({
				"rect": Rect2(x, 0.0, TILE_W, HEAD_H),
				"title": String(ord_d["title"]),
				"count": list.size(),
				"spine_end": last_mid,
			})
		var cols: float = float(FAMILY_ORDERS.size())
		var w: float = cols * TILE_W + (cols - 1.0) * COL_GAP + SPINE_INSET
		var h: float = HEAD_H + HEAD_GAP + float(maxi(1, max_rows)) * (TILE_H + ROW_GAP) - ROW_GAP
		_bounds = Rect2(-SPINE_INSET, 0.0, w, h)
		_settle_frames = SETTLE_FRAMES
		_kick()
		queue_redraw()

	func _avail_rect(extra_right: float = 0.0) -> Rect2:
		var vp: Vector2 = size if (size.x > 80.0 and size.y > 80.0) else Vector2(1280.0, 800.0)
		var l: float = view_insets.position.x
		var t: float = view_insets.position.y
		var r: float = view_insets.size.x + extra_right
		var b: float = view_insets.size.y
		return Rect2(l, t, maxf(80.0, vp.x - l - r), maxf(80.0, vp.y - t - b))

	func _offset_for(world_pt: Vector2, screen_pt: Vector2, z: float) -> Vector2:
		var vp: Vector2 = size if (size.x > 80.0 and size.y > 80.0) else Vector2(1280.0, 800.0)
		return screen_pt - vp * 0.5 - world_pt * z

	func fit_to_view(instant: bool = false, extra_right: float = 0.0) -> void:
		var avail := _avail_rect(extra_right)
		var z: float = clampf(minf(avail.size.x / _bounds.size.x, avail.size.y / _bounds.size.y), MIN_ZOOM, FIT_MAX_ZOOM)
		_target_zoom = z
		_target_offset = _offset_for(_bounds.get_center(), avail.get_center(), z)
		if instant:
			cam_zoom = _target_zoom
			cam_offset = _target_offset
		zoom_changed.emit(_target_zoom)
		_kick()
		queue_redraw()

	func zoom_by(factor: float, screen_pivot: Vector2 = Vector2(-1.0, -1.0)) -> void:
		var pivot: Vector2 = screen_pivot if screen_pivot.x >= 0.0 else (size * 0.5)
		var world_before: Vector2 = screen_to_world(pivot)
		_target_zoom = clampf(_target_zoom * factor, MIN_ZOOM, MAX_ZOOM)
		cam_zoom = _target_zoom
		_target_offset = pivot - size * 0.5 - world_before * cam_zoom
		cam_offset = _target_offset
		zoom_changed.emit(cam_zoom)
		queue_redraw()

	func focus_species(sid: String, drawer_width_px: float = DRAWER_W) -> void:
		for n in _nodes:
			if String(n["species_id"]) == sid:
				var avail := _avail_rect(drawer_width_px + float(DS.SPACE_LG))
				var z: float = clampf(maxf(_target_zoom, 1.0), MIN_ZOOM, FIT_MAX_ZOOM)
				var r: Rect2 = n["rect"] as Rect2
				var want := world_to_screen_at(r.get_center(), cam_offset, cam_zoom)
				var target := Vector2(clampf(want.x, avail.position.x + r.size.x * z, avail.end.x - r.size.x * z),
					clampf(want.y, avail.position.y + r.size.y * z, avail.end.y - r.size.y * z))
				_target_zoom = z
				_target_offset = _offset_for(r.get_center(), target, z)
				zoom_changed.emit(_target_zoom)
				_kick()
				queue_redraw()
				return

	func world_to_screen_at(wpos: Vector2, off: Vector2, z: float) -> Vector2:
		return size * 0.5 + off + wpos * z

	func world_to_screen(wpos: Vector2) -> Vector2:
		return size * 0.5 + cam_offset + wpos * cam_zoom

	func screen_to_world(spos: Vector2) -> Vector2:
		return (spos - size * 0.5 - cam_offset) / maxf(cam_zoom, 0.05)

	func _screen_rect(r: Rect2) -> Rect2:
		return Rect2(world_to_screen(r.position), r.size * cam_zoom)

	func get_tile_screen_rects() -> Array[Rect2]:
		var out: Array[Rect2] = []
		for n in _nodes:
			out.append(_screen_rect(n["rect"] as Rect2))
		return out

	func _hit_test_node(screen_pos: Vector2) -> Dictionary:
		for n in _nodes:
			if _screen_rect(n["rect"] as Rect2).has_point(screen_pos):
				return n
		return {}

	func _kick() -> void:
		## Process only while the camera eases or portraits settle; idle costs nothing.
		if is_inside_tree():
			set_process(true)

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			set_process(false)
			return
		var moving: bool = false
		if cam_offset.distance_squared_to(_target_offset) > 0.25:
			cam_offset = cam_offset.lerp(_target_offset, clampf(delta * 10.5, 0.0, 1.0))
			moving = true
		else:
			cam_offset = _target_offset
		if absf(cam_zoom - _target_zoom) > 0.001:
			cam_zoom = lerpf(cam_zoom, _target_zoom, clampf(delta * 10.5, 0.0, 1.0))
			moving = true
		else:
			cam_zoom = _target_zoom
		if _settle_frames > 0:
			_settle_frames -= 1
		queue_redraw()
		if not moving and _settle_frames <= 0:
			set_process(false)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventPanGesture:
			var pg := event as InputEventPanGesture
			_target_offset -= pg.delta * 18.0
			cam_offset = _target_offset
			queue_redraw()
			accept_event()
			return
		if event is InputEventMagnifyGesture:
			var mg := event as InputEventMagnifyGesture
			if mg.factor > 0.01:
				zoom_by(clampf(mg.factor, 0.80, 1.25), mg.position)
			accept_event()
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
				zoom_by(1.12, mb.position)
				accept_event()
				return
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
				zoom_by(1.0 / 1.12, mb.position)
				accept_event()
				return
			elif mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_MIDDLE:
				if mb.pressed:
					_dragging = true
					_drag_moved = 0.0
					_last_drag_pos = mb.position
					accept_event()
				else:
					var was_click: bool = _dragging and _drag_moved < 7.0 and mb.button_index == MOUSE_BUTTON_LEFT
					_dragging = false
					if was_click:
						var hit := _hit_test_node(mb.position)
						if not hit.is_empty():
							node_clicked.emit(hit["entry"] as Dictionary)
						else:
							empty_clicked.emit()
					accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			_mouse_screen = mm.position
			if _dragging:
				var d: Vector2 = mm.position - _last_drag_pos
				_last_drag_pos = mm.position
				_drag_moved += d.length()
				_target_offset += d
				cam_offset = _target_offset
				queue_redraw()
				accept_event()
			else:
				var hit := _hit_test_node(mm.position)
				var new_hov: String = String(hit.get("species_id", ""))
				if new_hov != _hovered_sid:
					_hovered_sid = new_hov
					mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not new_hov.is_empty() else Control.CURSOR_DRAG
				if not _hovered_sid.is_empty() or new_hov != _hovered_sid:
					queue_redraw()

	func _draw() -> void:
		if size.x < 60.0 or size.y < 60.0:
			return
		var show_text: bool = cam_zoom >= TEXT_LOD_ZOOM
		# Neutral spines: order header down to each species
		for hd in _heads:
			var hr: Rect2 = _screen_rect(hd["rect"] as Rect2)
			var sx: float = roundf(hr.position.x - SPINE_INSET * cam_zoom)
			var end_y: float = world_to_screen(Vector2(0.0, float(hd["spine_end"]))).y
			if int(hd["count"]) > 0:
				DS.draw_hairline(self, Vector2(sx, hr.get_center().y), Vector2(sx, end_y), DS.HAIRLINE_HI)
			DS.draw_hairline(self, Vector2(sx, hr.get_center().y), Vector2(hr.position.x, hr.get_center().y), DS.HAIRLINE_HI)
		for n in _nodes:
			var r: Rect2 = _screen_rect(n["rect"] as Rect2)
			var sx: float = roundf(r.position.x - SPINE_INSET * cam_zoom)
			DS.draw_hairline(self, Vector2(sx, r.get_center().y), Vector2(r.position.x, r.get_center().y), DS.HAIRLINE_HI)
		# Order headers
		for hd in _heads:
			var hr: Rect2 = _screen_rect(hd["rect"] as Rect2)
			DS.draw_plate(self, hr, DS.PLATE, DS.HAIRLINE)
			if show_text:
				var cnt := str(int(hd["count"]))
				var cw: float = DS.text_size(cnt, DS.Type.NUM).x
				DS.draw_text(self, Rect2(hr.position.x + 12.0, hr.position.y, hr.size.x - cw - 32.0, hr.size.y), String(hd["title"]), DS.Type.CAPTION, DS.INK_2)
				DS.draw_text(self, Rect2(hr.end.x - cw - 12.0, hr.position.y, cw + 2.0, hr.size.y), cnt, DS.Type.NUM, DS.INK_3)
		# Species tiles
		var hovered_node: Dictionary = {}
		for n in _nodes:
			var r: Rect2 = _screen_rect(n["rect"] as Rect2)
			if r.end.x < -8.0 or r.position.x > size.x + 8.0 or r.end.y < -8.0 or r.position.y > size.y + 8.0:
				continue
			var sid: String = String(n["species_id"])
			var is_hov: bool = sid == _hovered_sid
			if is_hov:
				hovered_node = n
			SpeciesTreeOverlay.draw_species_tile(self, r, n["entry"] as Dictionary, n["tex"] as Texture2D, sid == _selected_sid, is_hov, show_text)
		if not hovered_node.is_empty() and not _dragging:
			_draw_tooltip(hovered_node["entry"] as Dictionary)

	func _draw_tooltip(e: Dictionary) -> void:
		var owned: bool = bool(e.get("owned", false))
		var title := SpeciesTreeOverlay.display_name_of(e)
		var stage: int = clampi(int(e.get("evolution_stage", 1)), 1, 3)
		var detail: String
		if owned:
			detail = "%s · %d pts · Stage %s" % [SpeciesTreeOverlay.rarity_label_of(e).capitalize(), int(e.get("total_pts", 900)), ROMAN[stage - 1]]
			if bool(e.get("is_first_discovery", false)):
				detail += " · Pioneer"
		else:
			detail = "%s · Undiscovered" % SpeciesTreeOverlay.rarity_label_of(e).capitalize()
		var hint := "Click to inspect, evolve or equip" if owned else "Click for a real-world scan hint"
		var tw: float = minf(float(DS.TOOLTIP_MAX_W), maxf(DS.text_size(title, DS.Type.LABEL).x, maxf(DS.text_size(detail, DS.Type.BODY).x, DS.text_size(hint, DS.Type.CAPTION).x)) + 24.0)
		var th: float = 72.0
		var tx: float = _mouse_screen.x + 16.0
		if tx + tw > size.x - float(DS.MARGIN):
			tx = _mouse_screen.x - tw - 16.0
		var ty: float = clampf(_mouse_screen.y - th * 0.5, view_insets.position.y, size.y - th - view_insets.size.y)
		var rect := Rect2(tx, ty, tw, th)
		DS.draw_plate(self, rect, DS.PANEL, DS.HAIRLINE_HI)
		DS.draw_text(self, Rect2(tx + 12.0, ty + 6.0, tw - 24.0, 20.0), SpeciesTreeOverlay.fit_text(title, DS.Type.LABEL, tw - 24.0), DS.Type.LABEL, DS.INK)
		DS.draw_text(self, Rect2(tx + 12.0, ty + 26.0, tw - 24.0, 20.0), SpeciesTreeOverlay.fit_text(detail, DS.Type.BODY, tw - 24.0), DS.Type.BODY, DS.INK_2)
		DS.draw_text(self, Rect2(tx + 12.0, ty + 46.0, tw - 24.0, 18.0), SpeciesTreeOverlay.fit_text(hint, DS.Type.CAPTION, tw - 24.0), DS.Type.CAPTION, DS.INK_3)


# =============================================================================
# 2. Grid card: the same tile, laid out in a scrolling grid
# =============================================================================
class SpeciesGridCard extends Control:
	signal selected(entry: Dictionary)

	var entry: Dictionary = {}
	var portrait_tex: Texture2D = null
	var is_selected: bool = false
	var _hovered: bool = false
	var _settle_frames: int = 0

	func configure_card(p_entry: Dictionary, p_tex: Texture2D, p_selected: bool) -> void:
		entry = p_entry
		portrait_tex = p_tex
		is_selected = p_selected
		_settle_frames = 18 if p_tex != null else 0
		custom_minimum_size = GRID_CARD
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		queue_redraw()

	func _ready() -> void:
		mouse_entered.connect(_set_hovered.bind(true))
		mouse_exited.connect(_set_hovered.bind(false))
		set_process(_settle_frames > 0)

	func _set_hovered(h: bool) -> void:
		_hovered = h
		queue_redraw()

	func _process(_delta: float) -> void:
		## Portrait textures render over a few frames; redraw until they settle, then stop.
		_settle_frames -= 1
		queue_redraw()
		if _settle_frames <= 0:
			set_process(false)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				selected.emit(entry)
				accept_event()

	func _draw() -> void:
		if size.x < 120.0 or size.y < 40.0:
			return
		SpeciesTreeOverlay.draw_species_tile(self, Rect2(Vector2.ZERO, size), entry, portrait_tex, is_selected, _hovered, true)


# =============================================================================
# 3. Drawer parts
# =============================================================================
class SpeciesPortrait extends Control:
	## Neutral square tile holding the live portrait, or a lock glyph for an undiscovered species.
	var tex: Texture2D = null
	var owned: bool = true

	func _init() -> void:
		custom_minimum_size = Vector2(80.0, 80.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_portrait(p_tex: Texture2D, p_owned: bool) -> void:
		tex = p_tex
		owned = p_owned
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		DS.draw_icon_tile(self, r, DS.INPUT, DS.HAIRLINE)
		if owned and tex != null:
			draw_texture_rect(tex, r.grow(-4.0), false)
		elif not owned:
			DS.draw_glyph(self, "lock", r.grow(-size.x * 0.32), DS.INK_3)


class NeutralBar extends Control:
	## Data bar in a neutral ink: rarity axes and evolution progress carry no gameplay color.
	var ratio: float = 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(48.0, 4.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_ratio(r: float) -> void:
		ratio = clampf(r, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		DS.draw_bar(self, Rect2(Vector2.ZERO, size), ratio, DS.INK_2)


class StageChain extends Control:
	## Stage I to II to III as three square tiles joined by hairlines; reached stages are filled.
	var stage: int = 1

	func _init() -> void:
		custom_minimum_size = Vector2(0.0, 32.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_stage(p_stage: int) -> void:
		stage = clampi(p_stage, 1, 3)
		queue_redraw()

	func _draw() -> void:
		var tile: float = 32.0
		var gap: float = maxf(12.0, (size.x - tile * 3.0) / 2.0)
		for i in range(3):
			var x: float = float(i) * (tile + gap)
			var r := Rect2(x, 0.0, tile, tile)
			var reached: bool = (i + 1) <= stage
			DS.draw_plate(self, r, DS.PLATE_HI if reached else DS.PLATE, DS.HAIRLINE_HI if reached else DS.HAIRLINE)
			DS.draw_text(self, r, ROMAN[i], DS.Type.CAPTION, DS.INK if reached else DS.INK_3, HORIZONTAL_ALIGNMENT_CENTER)
			if i < 2:
				DS.draw_hairline(self, Vector2(x + tile, tile * 0.5), Vector2(x + tile + gap, tile * 0.5), DS.HAIRLINE_HI if (i + 2) <= stage else DS.HAIRLINE)


# =============================================================================
# Lifecycle and public API
# =============================================================================

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_layout()
	resized.connect(_on_resized)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_play_hud()
	elif what == NOTIFICATION_EXIT_TREE and _hud_hidden:
		_set_play_hud_hidden(false)


func _sync_play_hud() -> void:
	## CONTRACTS C4: the atlas owns the screen while it is up, so the Play HUD steps away.
	var want_hidden: bool = visible and is_inside_tree()
	if want_hidden != _hud_hidden:
		_set_play_hud_hidden(want_hidden)


func _set_play_hud_hidden(hidden: bool) -> void:
	_hud_hidden = hidden
	var owner_node: Node = get_parent()
	while owner_node != null and not owner_node.has_method("set_play_hud_visible"):
		owner_node = owner_node.get_parent()
	if owner_node != null:
		owner_node.call("set_play_hud_visible", not hidden, HUD_REASON)


func open_atlas(blueprints: Array, store: ProgressionStoreCls = null, preselect_species_id: String = "") -> void:
	_store = store
	_inspector_open = false
	_filters_open = false
	if _filter_popover != null:
		_filter_popover.visible = false
	if _drawer_panel != null:
		_drawer_panel.visible = false
	rebuild_catalog(blueprints, store)
	_selected_entry = {}
	if not preselect_species_id.is_empty():
		for e in _all_entries:
			if String(e.get("species_id", "")) == preselect_species_id:
				_selected_entry = e
				break
	if _canvas_view != null:
		_canvas_view.set_selected_species_id(String(_selected_entry.get("species_id", "")) if _inspector_open else "")
		_sync_canvas_insets()
		_canvas_view.fit_to_view(true)
	visible = true


func close_atlas() -> void:
	visible = false
	_inspector_open = false
	_filters_open = false
	if _drawer_panel != null:
		_drawer_panel.visible = false
	if _filter_popover != null:
		_filter_popover.visible = false
	close_requested.emit()


func is_open() -> bool:
	return visible


func get_view_mode() -> String:
	return _view_mode


func set_view_mode(mode: String) -> void:
	_view_mode = "grid" if mode.strip_edges().to_lower() == "grid" else "canvas"
	var is_canvas: bool = (_view_mode == "canvas")
	if _canvas_view != null:
		_canvas_view.visible = is_canvas
	if _canvas_footer != null:
		_canvas_footer.visible = is_canvas
	if _grid_panel != null:
		_grid_panel.visible = not is_canvas
	if _view_tabs != null:
		_view_tabs.set_active_tab(_view_mode)
	if is_canvas and _canvas_view != null:
		_canvas_view.fit_to_view(false, DRAWER_W + float(DS.SPACE_LG) if is_inspector_open() else 0.0)


func is_inspector_open() -> bool:
	return _inspector_open and _drawer_panel != null and _drawer_panel.visible


func set_inspector_open(open_state: bool) -> void:
	_inspector_open = open_state
	if _drawer_panel != null:
		_drawer_panel.visible = open_state
	if not open_state and _canvas_view != null:
		_canvas_view.set_selected_species_id("")
	_layout_grid_panel()


func get_canvas_zoom() -> float:
	return _canvas_view.cam_zoom if _canvas_view != null else 1.0


func fit_canvas_to_view() -> void:
	if _canvas_view != null:
		_canvas_view.fit_to_view(false, DRAWER_W + float(DS.SPACE_LG) if is_inspector_open() else 0.0)


static func classify_family_order(bp: Dictionary) -> String:
	var tax: Dictionary = bp.get("taxonomy", {}) as Dictionary
	var sid: String = String(bp.get("species_id", "")).to_lower()
	var chassis: String = String(tax.get("chassis_form", "")).to_upper()
	var mat: String = String(tax.get("dominant_material", "")).to_lower()
	if sid.contains("kilnmug") or sid.contains("percolark") or sid.contains("brothknell") or chassis == "VESSEL":
		return "VESSEL"
	if sid.contains("voltcoil") or sid.contains("thumbstrider") or sid.contains("sonacush") or chassis == "COIL":
		return "COIL"
	if sid.contains("shutterhop") or sid.contains("lumenfacet") or sid.contains("verdelume") or sid.contains("prism") or chassis == "PRISM":
		return "OPTICAL"
	if sid.contains("scrollquaver") or sid.contains("strumhollow") or sid.contains("chimebell") or chassis == "RESONATOR":
		return "ACOUSTIC"
	if sid.contains("tockwind") or sid.contains("grindply") or sid.contains("crustspring") or sid.contains("platenclack"):
		return "MECHANISM"
	if sid.contains("plushdamper") or sid.contains("glazebough") or sid.contains("lacelope") or mat == "organic_fibrous" or chassis == "DAMPER":
		return "BOTANICAL"
	return "MECHANISM"


static func _primary_channel_for_bp(bp: Dictionary) -> String:
	var abls: Array = bp.get("abilities", [])
	for idx in [1, 3, 0]:
		if idx < abls.size() and typeof(abls[idx]) == TYPE_DICTIONARY:
			var tags: Array = (abls[idx] as Dictionary).get("channel_tags", [])
			if not tags.is_empty():
				return String(tags[0])
	return "Kinetic"


func rebuild_catalog(blueprints: Array, store: ProgressionStoreCls = null) -> void:
	if store != null:
		_store = store
	_all_entries.clear()
	var seen_sids: Dictionary = {}

	var merged_bps: Array = []
	for bp_v in blueprints:
		if typeof(bp_v) == TYPE_DICTIONARY:
			var sid := String((bp_v as Dictionary).get("species_id", "")).strip_edges().to_lower()
			if not sid.is_empty() and not seen_sids.has(sid):
				seen_sids[sid] = true
				merged_bps.append(bp_v)
	for disc_v in UIKit.load_discovered_species():
		if typeof(disc_v) == TYPE_DICTIONARY:
			var sid := String((disc_v as Dictionary).get("species_id", "")).strip_edges().to_lower()
			if not sid.is_empty() and not seen_sids.has(sid):
				seen_sids[sid] = true
				merged_bps.append(disc_v)

	for bp_v in merged_bps:
		var bp: Dictionary = (bp_v as Dictionary).duplicate(true)
		var sid: String = String(bp.get("species_id", "")).strip_edges().to_lower()
		if _store != null:
			bp = _store.apply_saved_sidegrades_to_blueprint(bp)
		var tax: Dictionary = bp.get("taxonomy", {}) as Dictionary
		var cb: Dictionary = bp.get("combat_budget", {}) as Dictionary
		var rarity: String = ProgressionStoreCls.get_blueprint_rarity_tier(bp)
		var stage: int = clampi(int(tax.get("evolution_stage", cb.get("evolution_stage", 1))), 1, 3)
		if _store != null:
			stage = maxi(stage, _store.get_species_evolution_stage(sid))
		var loco_prof: RefCounted = LocomotionCls.from_blueprint(bp)
		var loco_id: String = String(loco_prof.get("archetype_id")).to_lower()
		var loco_short: String = "springer"
		if loco_id.contains("roller"):
			loco_short = "roller"
		elif loco_id.contains("hover"):
			loco_short = "hover"
		elif loco_id.contains("fortress") or loco_id.contains("anchor"):
			loco_short = "fortress"
		elif loco_id.contains("scuttler"):
			loco_short = "scuttler"
		var is_pioneer: bool = bool(tax.get("is_first_discovery", bp.get("is_first_discovery", false))) or String(tax.get("discovery_rarity_tier", "")).to_lower() == "pioneer"
		_all_entries.append({
			"species_id": sid,
			"display_name": String(bp.get("display_name", "Scanmon")),
			"family_order": classify_family_order(bp),
			"rarity_tier": rarity,
			"rarity_rank": int(ProgressionStoreCls.get_rarity_meta(rarity).get("rank_order", 0)),
			"primary_channel": _primary_channel_for_bp(bp),
			"locomotion_style": loco_short,
			"locomotion_label": String(loco_prof.get("display_label")),
			"locomotion_perk": String(loco_prof.get("signature_perk")),
			"evolution_stage": stage,
			"total_pts": int(cb.get("evolution_effective_total_pts", cb.get("total_pts", 900))),
			"is_first_discovery": is_pioneer,
			"owned": true,
			"blueprint": bp,
		})

	for mys in MYSTERY_SILHOUETTES:
		var md: Dictionary = mys.duplicate(true)
		md["rarity_rank"] = int(ProgressionStoreCls.get_rarity_meta(String(md["rarity_tier"])).get("rank_order", 0))
		md["blueprint"] = {}
		_all_entries.append(md)

	_apply_filters_and_refresh()


func set_filter(facet: String, value: String) -> void:
	match facet:
		"element":
			filter_element = value
		"rarity":
			filter_rarity = value
		"locomotion":
			filter_locomotion = value
		"stage":
			filter_stage = value
		"ownership":
			filter_ownership = value
		"sort":
			sort_mode = value
	_refresh_filter_button_styles()
	_apply_filters_and_refresh()


func get_filtered_entries() -> Array[Dictionary]:
	return _filtered_entries.duplicate(true)


func get_selected_entry() -> Dictionary:
	return _selected_entry.duplicate(true)


func _count_active_filters() -> int:
	var n: int = 0
	if filter_element != "All":
		n += 1
	if filter_rarity != "All":
		n += 1
	if filter_locomotion != "All":
		n += 1
	if filter_stage != "All":
		n += 1
	if filter_ownership != "All":
		n += 1
	return n


func _apply_filters_and_refresh() -> void:
	_filtered_entries.clear()
	for e in _all_entries:
		if filter_element != "All" and String(e.get("primary_channel", "")).to_lower() != filter_element.to_lower():
			continue
		if filter_rarity == "Pioneer":
			if not bool(e.get("is_first_discovery", false)):
				continue
		elif filter_rarity != "All" and String(e.get("rarity_tier", "")).to_lower() != filter_rarity.to_lower():
			continue
		if filter_locomotion != "All" and String(e.get("locomotion_style", "")).to_lower() != filter_locomotion.to_lower():
			continue
		if filter_stage != "All":
			var want_st: int = 1 if filter_stage == "Stage I" else (2 if filter_stage == "Stage II" else 3)
			if int(e.get("evolution_stage", 1)) != want_st:
				continue
		if filter_ownership == "Owned" and not bool(e.get("owned", false)):
			continue
		if filter_ownership == "Undiscovered" and bool(e.get("owned", false)):
			continue
		_filtered_entries.append(e)

	_filtered_entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		match sort_mode:
			"Rarity":
				var ra: int = int(a.get("rarity_rank", 0))
				var rb: int = int(b.get("rarity_rank", 0))
				if ra != rb:
					return ra > rb
				return int(a.get("total_pts", 0)) > int(b.get("total_pts", 0))
			"Stage":
				var sa: int = int(a.get("evolution_stage", 1))
				var sb: int = int(b.get("evolution_stage", 1))
				if sa != sb:
					return sa > sb
				return int(a.get("total_pts", 0)) > int(b.get("total_pts", 0))
			"Name":
				return String(a.get("display_name", "")) < String(b.get("display_name", ""))
			_:
				var pa: int = int(a.get("total_pts", 0))
				var pb: int = int(b.get("total_pts", 0))
				if pa != pb:
					return pa > pb
				return String(a.get("display_name", "")) < String(b.get("display_name", ""))
	)

	var owned_cnt: int = 0
	for e in _all_entries:
		if bool(e.get("owned", false)):
			owned_cnt += 1
	if _header != null:
		_header.set_title("Species Atlas", "%d of %d discovered · %d shown" % [owned_cnt, _all_entries.size(), _filtered_entries.size()])
	if _xp_chip != null:
		_xp_chip.set_value(str(_store.resonance_xp if _store != null else 0))
	if _btn_filters != null:
		var af: int = _count_active_filters()
		_btn_filters.set_caption(("Filters %d" % af) if af > 0 else "Filters")

	if _canvas_view != null:
		_canvas_view.rebuild_graph(_filtered_entries, Callable(self, "_resolve_thumb"))
	_rebuild_grid_cards()
	if _inspector_open and not _selected_entry.is_empty():
		_refresh_detail_drawer()


# =============================================================================
# Build
# =============================================================================
func _build_layout() -> void:
	DS.ensure_fonts()

	# 0. Scrim, not a black box: the city stays visible behind the atlas
	_backdrop = DS.make_scrim()
	_backdrop.name = "AtlasScrim"
	add_child(_backdrop)

	# 1. Tree canvas (full rect, draws only tiles, headers and hairlines)
	_canvas_view = InfiniteTaxonomyCanvas.new()
	_canvas_view.name = "InfiniteTaxonomyCanvas"
	_canvas_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas_view.node_clicked.connect(_on_canvas_node_clicked)
	_canvas_view.empty_clicked.connect(func():
		set_inspector_open(false)
		if _filters_open:
			_toggle_filters_popover(false)
	)
	_canvas_view.zoom_changed.connect(func(z: float):
		if _zoom_lbl != null:
			_zoom_lbl.text = "%d%%" % int(round(z * 100.0))
	)
	add_child(_canvas_view)

	# 2. Grid view: the same tile family in a panel
	_grid_panel = DS.make_panel(DS.SPACE_LG)
	_grid_panel.name = "SpeciesGridPanel"
	_grid_panel.visible = false
	add_child(_grid_panel)
	_grid_scroll = DS.make_faded_scroll(DS.PANEL, float(DS.SPACE_XL))
	_grid_scroll.name = "SpeciesGridScroll"
	_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid_panel.add_child(_grid_scroll)
	_grid_container = GridContainer.new()
	_grid_container.columns = 4
	_grid_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid_container.add_theme_constant_override("h_separation", DS.SPACE_MD)
	_grid_container.add_theme_constant_override("v_separation", DS.SPACE_MD)
	_grid_scroll.add_content(_grid_container)

	# 3. Header plate: title and count, view tabs, filters, XP, close
	_top_bar = DS.make_plate(DS.PANEL, DS.SPACE_XL, 0)
	_top_bar.name = "AtlasTopBar"
	_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_bar.offset_left = float(DS.MARGIN)
	_top_bar.offset_right = -float(DS.MARGIN)
	_top_bar.offset_top = float(DS.MARGIN)
	_top_bar.offset_bottom = float(DS.MARGIN) + TOP_BAR_H
	add_child(_top_bar)
	_header = DS.make_screen_header("Species Atlas", "", "ESC")
	_header.name = "AtlasHeader"
	_header.close_requested.connect(close_atlas)
	_top_bar.add_child(_header)

	_view_tabs = DS.DSTabBar.new().configure_tabs(
		[{"id": "canvas", "label": "Tree"}, {"id": "grid", "label": "Grid"}] as Array[Dictionary], "canvas", DS.SIGNAL, true)
	_view_tabs.name = "AtlasViewTabs"
	_view_tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_view_tabs.tab_selected.connect(func(tid: String): set_view_mode(tid))
	_header.actions.add_child(_view_tabs)
	_header.actions.move_child(_view_tabs, 0)

	_btn_filters = DS.make_button("Filters", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", float(DS.BTN_H_SM), true)
	_btn_filters.name = "AtlasFiltersButton"
	_btn_filters.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_btn_filters.pressed.connect(func(): _toggle_filters_popover(not _filters_open))
	_header.actions.add_child(_btn_filters)
	_header.actions.move_child(_btn_filters, 1)

	_xp_chip = DS.make_stat_chip("XP", "0")
	_xp_chip.name = "AtlasXPChip"
	_xp_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header.actions.add_child(_xp_chip)
	_header.actions.move_child(_xp_chip, 2)

	# 4. Active filter chips under the header (only while filters or a non-default sort are set)
	_chip_row = DS.make_row(DS.SPACE_SM)
	_chip_row.name = "AtlasFilterChips"
	_chip_row.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_chip_row.position = Vector2(float(DS.MARGIN), float(DS.MARGIN) + TOP_BAR_H + float(DS.SPACE_SM))
	_chip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_chip_row)

	# 5. Canvas footer: fit, zoom out, zoom level, zoom in, hint
	_canvas_footer = DS.make_plate(DS.PANEL, DS.SPACE_SM, DS.SPACE_XS)
	_canvas_footer.name = "AtlasCanvasFooter"
	_canvas_footer.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_canvas_footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_canvas_footer.offset_left = float(DS.MARGIN)
	_canvas_footer.offset_bottom = -float(DS.MARGIN)
	_canvas_footer.offset_top = -float(DS.MARGIN) - 40.0
	add_child(_canvas_footer)
	var fh := DS.make_row(DS.SPACE_SM)
	_canvas_footer.add_child(fh)
	var btn_fit := DS.make_button("Fit", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", float(DS.BTN_H_SM))
	btn_fit.pressed.connect(fit_canvas_to_view)
	fh.add_child(btn_fit)
	var btn_zm := DS.make_button("-", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", float(DS.BTN_H_SM))
	btn_zm.pressed.connect(func():
		if _canvas_view != null:
			_canvas_view.zoom_by(1.0 / 1.18)
	)
	fh.add_child(btn_zm)
	_zoom_lbl = DS.make_label("100%", DS.Type.NUM, DS.INK)
	_zoom_lbl.custom_minimum_size = Vector2(48.0, 0.0)
	_zoom_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fh.add_child(_zoom_lbl)
	var btn_zp := DS.make_button("+", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", float(DS.BTN_H_SM))
	btn_zp.pressed.connect(func():
		if _canvas_view != null:
			_canvas_view.zoom_by(1.18)
	)
	fh.add_child(btn_zp)
	var hint := DS.make_label("Drag to pan · Scroll to zoom", DS.Type.CAPTION, DS.INK_3)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fh.add_child(hint)

	# 6. Filter popover: one DS tab bar per facet
	_filter_popover = DS.make_panel(DS.SPACE_LG)
	_filter_popover.name = "FilterPopover"
	_filter_popover.visible = false
	add_child(_filter_popover)
	var fv := DS.make_col(DS.SPACE_SM)
	_filter_popover.add_child(fv)
	for facet in FILTER_FACETS:
		_build_filter_group(fv, String(facet[0]), String(facet[1]))

	# 7. Docked inspector drawer
	_build_drawer()

	_refresh_filter_button_styles()
	_on_resized()


func _build_filter_group(parent: VBoxContainer, label_txt: String, facet_key: String) -> void:
	var row := DS.make_row(DS.SPACE_MD)
	parent.add_child(row)
	var lbl := DS.make_label(label_txt, DS.Type.CAPTION, DS.INK_3)
	lbl.custom_minimum_size = Vector2(88.0, 0.0)
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)
	var tabs: Array[Dictionary] = []
	for val in _facet_values(facet_key):
		tabs.append({"id": val, "label": val})
	var bar := DS.DSTabBar.new().configure_tabs(tabs, _facet_value(facet_key), DS.SIGNAL, true)
	bar.name = "FilterTabs_%s" % facet_key
	var fk := facet_key
	bar.tab_selected.connect(func(v: String): set_filter(fk, v))
	row.add_child(bar)
	_filter_tabs[facet_key] = bar


func _facet_values(facet_key: String) -> Array[String]:
	match facet_key:
		"element":
			return ELEMENT_FILTERS
		"rarity":
			return RARITY_FILTERS
		"locomotion":
			return LOCO_FILTERS
		"stage":
			return STAGE_FILTERS
		"ownership":
			return OWNER_FILTERS
		_:
			return SORT_MODES


func _facet_value(facet_key: String) -> String:
	match facet_key:
		"element":
			return filter_element
		"rarity":
			return filter_rarity
		"locomotion":
			return filter_locomotion
		"stage":
			return filter_stage
		"ownership":
			return filter_ownership
		_:
			return sort_mode


func _build_drawer() -> void:
	_drawer_panel = DS.make_panel(DS.SPACE_XL)
	_drawer_panel.name = "FloatingNodeInspector"
	_drawer_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_drawer_panel.offset_left = -float(DS.MARGIN) - DRAWER_W
	_drawer_panel.offset_right = -float(DS.MARGIN)
	_drawer_panel.offset_top = float(DS.MARGIN) + TOP_BAR_H + float(DS.SPACE_LG)
	_drawer_panel.offset_bottom = -float(DS.MARGIN)
	_drawer_panel.visible = false
	_drawer_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_drawer_panel)

	var d_scroll := DS.make_faded_scroll(DS.PANEL, float(DS.SPACE_XL))
	d_scroll.name = "InspectorDrawerScroll"
	d_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_drawer_panel.add_child(d_scroll)

	var dv := DS.make_col(DS.SPACE_MD)
	dv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_scroll.add_content(dv)

	var d_top := DS.make_row(DS.SPACE_MD)
	dv.add_child(d_top)
	_detail_portrait = SpeciesPortrait.new()
	_detail_portrait.name = "InspectorPortrait"
	d_top.add_child(_detail_portrait)
	var d_meta := DS.make_col(DS.SPACE_XS)
	d_meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_meta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	d_top.add_child(d_meta)
	_detail_title_lbl = DS.make_label("Kilnmug", DS.Type.HEADING, DS.INK)
	_detail_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d_meta.add_child(_detail_title_lbl)
	_detail_order_lbl = DS.make_label("Vessel · Stage I", DS.Type.CAPTION, DS.INK_3)
	d_meta.add_child(_detail_order_lbl)
	var d_close := DS.make_close_button("InspectorCloseButton")
	d_close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	d_close.pressed.connect(func(): set_inspector_open(false))
	d_top.add_child(d_close)

	_detail_chips = HFlowContainer.new()
	_detail_chips.name = "InspectorChips"
	_detail_chips.add_theme_constant_override("h_separation", DS.SPACE_SM)
	_detail_chips.add_theme_constant_override("v_separation", DS.SPACE_SM)
	dv.add_child(_detail_chips)

	_detail_loco_lbl = DS.make_label("", DS.Type.BODY, DS.INK_2)
	_detail_loco_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(_detail_loco_lbl)
	_detail_passive_lbl = DS.make_label("", DS.Type.BODY, DS.INK)
	_detail_passive_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(_detail_passive_lbl)

	dv.add_child(DS.make_hairline(true))
	_detail_breakdown_hdr = DS.make_label("Vision rarity", DS.Type.CAPTION, DS.INK_3)
	dv.add_child(_detail_breakdown_hdr)
	_detail_bars_box = DS.make_col(DS.SPACE_XS)
	dv.add_child(_detail_bars_box)
	_detail_rationale_lbl = DS.make_label("", DS.Type.BODY, DS.INK_2)
	_detail_rationale_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(_detail_rationale_lbl)

	_evo_box = DS.make_col(DS.SPACE_SM)
	_evo_box.name = "InspectorEvolution"
	dv.add_child(_evo_box)
	_evo_box.add_child(DS.make_hairline(true))
	_evo_box.add_child(DS.make_label("Evolution", DS.Type.CAPTION, DS.INK_3))
	_evo_chain = StageChain.new()
	_evo_box.add_child(_evo_chain)
	_evo_status_lbl = DS.make_label("", DS.Type.BODY, DS.INK_2)
	_evo_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_evo_box.add_child(_evo_status_lbl)
	_evo_bar = NeutralBar.new()
	_evo_box.add_child(_evo_bar)
	_evolve_btn = DS.make_button("Evolve", DS.DSButton.Kind.PRIMARY)
	_evolve_btn.name = "EvolveButton"
	_evolve_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_evolve_btn.pressed.connect(func():
		var bp: Dictionary = _selected_entry.get("blueprint", {}) as Dictionary
		if not bp.is_empty():
			_on_evolve_requested(bp)
	)
	_evo_box.add_child(_evolve_btn)

	_detail_equip_hdr = DS.make_label("Equip to squad", DS.Type.CAPTION, DS.INK_3)
	dv.add_child(_detail_equip_hdr)
	_equip_row = DS.make_row(DS.SPACE_SM)
	_equip_row.name = "InspectorEquipRow"
	dv.add_child(_equip_row)
	for slot_i in range(3):
		var sbtn := DS.make_button("Slot %d" % (slot_i + 1), DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", float(DS.BTN_H_SM))
		sbtn.name = "EquipSlotButton_%d" % (slot_i + 1)
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_slot: int = slot_i
		sbtn.pressed.connect(func():
			var bp: Dictionary = _selected_entry.get("blueprint", {}) as Dictionary
			if not bp.is_empty():
				equip_to_slot_requested.emit(bp, cap_slot)
		)
		_equip_row.add_child(sbtn)

	_inspect_btn = DS.make_button("Open 3D studio", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", float(DS.BTN_H_SM), true)
	_inspect_btn.name = "InspectorStudioButton"
	_inspect_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspect_btn.pressed.connect(func():
		var bp: Dictionary = _selected_entry.get("blueprint", {}) as Dictionary
		if not bp.is_empty():
			inspect_in_studio_requested.emit(bp)
	)
	dv.add_child(_inspect_btn)


# =============================================================================
# Layout
# =============================================================================
func _on_resized() -> void:
	_layout_grid_panel()
	_layout_filter_popover()
	_sync_canvas_insets()


func _sync_canvas_insets() -> void:
	if _canvas_view == null:
		return
	var top: float = float(DS.MARGIN) + TOP_BAR_H + float(DS.SPACE_SM) + float(DS.CHIP_H) + float(DS.SPACE_LG)
	var bottom: float = float(DS.MARGIN) + 40.0 + float(DS.SPACE_LG)
	_canvas_view.view_insets = Rect2(float(DS.MARGIN), top, float(DS.MARGIN), bottom)


func _layout_grid_panel() -> void:
	if _grid_panel == null:
		return
	var top: float = float(DS.MARGIN) + TOP_BAR_H + float(DS.SPACE_SM) + float(DS.CHIP_H) + float(DS.SPACE_SM)
	var right: float = float(DS.MARGIN)
	if is_inspector_open():
		right += DRAWER_W + float(DS.SPACE_LG)
	_grid_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_grid_panel.offset_left = float(DS.MARGIN)
	_grid_panel.offset_top = top
	_grid_panel.offset_right = -right
	_grid_panel.offset_bottom = -float(DS.MARGIN)
	if _grid_container != null:
		var inner_w: float = maxf(GRID_CARD.x, size.x - float(DS.MARGIN) - right - float(DS.SPACE_LG) * 2.0)
		_grid_container.columns = maxi(1, int(floorf((inner_w + float(DS.SPACE_MD)) / (GRID_CARD.x + float(DS.SPACE_MD)))))


func _layout_filter_popover() -> void:
	if _filter_popover == null:
		return
	var ms := _filter_popover.get_combined_minimum_size()
	var w: float = minf(ms.x, size.x - float(DS.MARGIN) * 2.0)
	_filter_popover.size = Vector2(w, ms.y)
	_filter_popover.position = Vector2(size.x - float(DS.MARGIN) - w, float(DS.MARGIN) + TOP_BAR_H + float(DS.SPACE_SM))


func _toggle_filters_popover(open_state: bool) -> void:
	_filters_open = open_state
	if _filter_popover != null:
		_filter_popover.visible = open_state
		if open_state:
			_layout_filter_popover()
	if _btn_filters != null:
		_btn_filters.set_active(open_state)


func _refresh_filter_button_styles() -> void:
	for fk in _filter_tabs.keys():
		(_filter_tabs[fk] as DS.DSTabBar).set_active_tab(_facet_value(String(fk)))
	_rebuild_filter_chips()


func _rebuild_filter_chips() -> void:
	if _chip_row == null:
		return
	for c in _chip_row.get_children():
		_chip_row.remove_child(c)
		c.queue_free()
	for facet in FILTER_FACETS:
		var key := String(facet[1])
		var val := _facet_value(key)
		var is_default: bool = (val == "Power") if key == "sort" else (val == "All")
		if not is_default:
			_chip_row.add_child(DS.make_stat_chip(String(facet[0]), val))


func _free_children_sync(p: Node) -> void:
	while p.get_child_count() > 0:
		var ch := p.get_child(0)
		p.remove_child(ch)
		ch.free()


func _resolve_thumb(bp: Dictionary) -> Texture2D:
	if bp.is_empty():
		return null
	var is_headless: bool = OS.has_feature("headless") or DisplayServer.get_name().to_lower() == "headless"
	if is_headless:
		return null
	return PortraitRendererCls.get_portrait_texture(bp, 96)


func _rebuild_grid_cards() -> void:
	if _grid_container == null:
		return
	_free_children_sync(_grid_container)
	_grid_cards.clear()
	var sel_id: String = String(_selected_entry.get("species_id", ""))
	for e in _filtered_entries:
		var bp: Dictionary = e.get("blueprint", {}) as Dictionary
		var card := SpeciesGridCard.new()
		card.configure_card(e, _resolve_thumb(bp) if bool(e.get("owned", false)) else null, String(e.get("species_id", "")) == sel_id)
		card.selected.connect(_on_canvas_node_clicked)
		_grid_container.add_child(card)
		_grid_cards[String(e.get("species_id", ""))] = card


func _on_canvas_node_clicked(e: Dictionary) -> void:
	_toggle_filters_popover(false)
	_select_entry(e)
	set_inspector_open(true)
	if _canvas_view != null and _view_mode == "canvas":
		_canvas_view.focus_species(String(e.get("species_id", "")), DRAWER_W)


func _select_entry(e: Dictionary) -> void:
	_selected_entry = e
	var sel_id: String = String(e.get("species_id", ""))
	if _canvas_view != null:
		_canvas_view.set_selected_species_id(sel_id)
	for sid in _grid_cards.keys():
		var c := _grid_cards[sid] as SpeciesGridCard
		if c != null:
			c.is_selected = (String(sid) == sel_id)
			c.queue_redraw()
	_refresh_detail_drawer()


func _evolution_status(bp: Dictionary) -> Dictionary:
	if _store != null:
		return _store.get_evolution_status(bp)
	var cur_st: int = clampi(int(bp.get("taxonomy", {}).get("evolution_stage", 1)), 1, 3)
	return {"current_stage": cur_st, "is_max_stage": cur_st >= 3, "next_stage": mini(3, cur_st + 1),
		"next_roman": ROMAN[mini(3, cur_st + 1) - 1], "next_title": "", "xp_cost": 0, "available_xp": 0,
		"can_evolve": false, "progress_01": 1.0 if cur_st >= 3 else 0.0}


func _refresh_detail_drawer() -> void:
	if _selected_entry.is_empty():
		return
	var owned: bool = bool(_selected_entry.get("owned", false))
	var bp: Dictionary = _selected_entry.get("blueprint", {}) as Dictionary
	var rar: String = String(_selected_entry.get("rarity_tier", "common"))
	var rmeta: Dictionary = ProgressionStoreCls.get_rarity_meta(rar)
	var stage: int = clampi(int(_selected_entry.get("evolution_stage", 1)), 1, 3)
	var st_meta: Dictionary = ProgressionStoreCls.get_evolution_stage_meta(stage)
	var is_pioneer: bool = bool(_selected_entry.get("is_first_discovery", false))
	var has_bp: bool = owned and not bp.is_empty()

	if _detail_portrait != null:
		_detail_portrait.set_portrait(_resolve_thumb(bp) if owned else null, owned)
	if _detail_title_lbl != null:
		_detail_title_lbl.text = display_name_of(_selected_entry)
	if _detail_order_lbl != null:
		_detail_order_lbl.text = "%s · Stage %s %s" % [
			String(_selected_entry.get("family_order", "VESSEL")),
			String(st_meta.get("roman", "I")),
			String(st_meta.get("title", "Awakened")),
		] if owned else "%s · Undiscovered" % String(_selected_entry.get("family_order", "VESSEL"))

	if _detail_chips != null:
		_free_children_sync(_detail_chips)
		_detail_chips.add_child(DS.make_stat_chip("Rarity", String(rmeta.get("label", "COMMON")).capitalize()))
		if owned:
			_detail_chips.add_child(DS.make_stat_chip("Power", str(int(_selected_entry.get("total_pts", 900)))))
			_detail_chips.add_child(DS.make_stat_chip("Growth", "%.2fx" % float(rmeta.get("xp_curve_mult", 1.0))))
		if is_pioneer:
			_detail_chips.add_child(DS.make_stat_chip("Pioneer"))

	if _detail_loco_lbl != null:
		var loco_l := String(_selected_entry.get("locomotion_label", _selected_entry.get("locomotion_style", "Springer"))).capitalize()
		var loco_p := String(_selected_entry.get("locomotion_perk", "Nimble real-object locomotion stance."))
		_detail_loco_lbl.text = "%s: %s" % [loco_l, loco_p] if owned else loco_l
	if _detail_passive_lbl != null:
		var cb: Dictionary = bp.get("combat_budget", {}) as Dictionary
		var p_lbl: Variant = cb.get("rarity_passive_label", null)
		var p_desc: Variant = cb.get("rarity_passive_desc", null)
		if p_lbl != null and not String(p_lbl).is_empty():
			_detail_passive_lbl.text = "Passive · %s: %s" % [String(p_lbl).capitalize(), String(p_desc)]
		elif not owned:
			_detail_passive_lbl.text = "Undiscovered. Scan this real-world object to unlock it."
		else:
			_detail_passive_lbl.text = "%.2fx evolution growth and elemental reaction mastery." % float(rmeta.get("xp_curve_mult", 1.0))

	if _detail_bars_box != null:
		_free_children_sync(_detail_bars_box)
		var tax: Dictionary = bp.get("taxonomy", {}) as Dictionary
		var rb: Dictionary = tax.get("rarity_breakdown", {}) as Dictionary
		if owned and rb.is_empty():
			rb = _synthesize_rarity_breakdown(rar, bp)
		if owned and not rb.is_empty():
			var axes: Array = [
				["Scarcity", int(rb.get("real_world_scarcity", 30))],
				["Craft", int(rb.get("craftsmanship_complexity", 35))],
				["Material", int(rb.get("material_preciousness", 30))],
				["Uniqueness", int(rb.get("specimen_uniqueness", 30))],
			]
			for ax in axes:
				var row := DS.make_row(DS.SPACE_SM)
				_detail_bars_box.add_child(row)
				var al := DS.make_label(String(ax[0]), DS.Type.CAPTION, DS.INK_3)
				al.custom_minimum_size = Vector2(104.0, 0.0)
				row.add_child(al)
				var bar := NeutralBar.new()
				bar.set_ratio(float(ax[1]) / 100.0)
				row.add_child(bar)
				var vl := DS.make_label("%d" % int(ax[1]), DS.Type.NUM, DS.INK)
				vl.custom_minimum_size = Vector2(28.0, 0.0)
				vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				row.add_child(vl)
			if _detail_rationale_lbl != null:
				_detail_rationale_lbl.text = _clean_copy(String(rb.get("rationale", "")))
		elif _detail_rationale_lbl != null:
			_detail_rationale_lbl.text = _clean_copy(String(_selected_entry.get("hint", "Scan real-world objects to discover new species.")))

	if _detail_breakdown_hdr != null:
		_detail_breakdown_hdr.text = "Vision rarity" if owned else "How to discover"
	if _detail_bars_box != null:
		_detail_bars_box.visible = owned
	if _evo_box != null:
		_evo_box.visible = has_bp
		if has_bp:
			var st: Dictionary = _evolution_status(bp)
			var cur: int = int(st.get("current_stage", stage))
			_evo_chain.set_stage(cur)
			if bool(st.get("is_max_stage", false)):
				_evo_status_lbl.text = "Stage III reached. This species is fully evolved."
				_evo_bar.set_ratio(1.0)
				_evolve_btn.set_caption("Fully evolved")
				_evolve_btn.set_disabled(true)
			else:
				var nr := String(st.get("next_roman", "II"))
				_evo_status_lbl.text = "Stage %s %s: %d of %d XP" % [nr, String(st.get("next_title", "")), int(st.get("available_xp", 0)), int(st.get("xp_cost", 0))]
				_evo_bar.set_ratio(float(st.get("progress_01", 0.0)))
				_evolve_btn.set_caption("Evolve to %s" % nr)
				_evolve_btn.set_disabled(not bool(st.get("can_evolve", false)))
	if _detail_equip_hdr != null:
		_detail_equip_hdr.visible = has_bp
	if _equip_row != null:
		_equip_row.visible = has_bp
	if _inspect_btn != null:
		_inspect_btn.visible = has_bp


static func _clean_copy(text: String) -> String:
	## Player strings carry no em dash (spec 9.10).
	var dash := char(0x2014)
	return text.replace(" " + dash + " ", ": ").replace(dash, ": ")


func _on_evolve_requested(bp: Dictionary) -> void:
	if _store == null or bp.is_empty():
		return
	var res: Dictionary = _store.evolve_species_stage(bp)
	if not bool(res.get("ok", false)):
		return
	var updated_bp: Dictionary = res["blueprint"] as Dictionary
	var sid: String = String(res["species_id"])
	var new_stage: int = int(res["new_stage"])
	PortraitRendererCls.invalidate_species_portrait(sid)

	for i in range(_all_entries.size()):
		if String(_all_entries[i].get("species_id", "")) == sid:
			var ucb: Dictionary = updated_bp.get("combat_budget", {}) as Dictionary
			_all_entries[i]["evolution_stage"] = new_stage
			_all_entries[i]["total_pts"] = int(ucb.get("evolution_effective_total_pts", ucb.get("total_pts", _all_entries[i]["total_pts"])))
			_all_entries[i]["blueprint"] = updated_bp.duplicate(true)
			_selected_entry = _all_entries[i]
			break
	_apply_filters_and_refresh()
	specimen_evolved.emit(sid, new_stage, updated_bp)


static func _synthesize_rarity_breakdown(rarity: String, bp: Dictionary) -> Dictionary:
	var r: String = rarity.strip_edges().to_lower()
	var mat: String = String(bp.get("taxonomy", {}).get("dominant_material", "ceramic_mineral")).replace("_", " ")
	match r:
		"mythic":
			return {
				"real_world_scarcity": 92, "craftsmanship_complexity": 94, "material_preciousness": 90, "specimen_uniqueness": 95,
				"rationale": "Extraordinary heirloom %s specimen with museum-grade sculptural intricacy." % mat,
			}
		"epic":
			return {
				"real_world_scarcity": 82, "craftsmanship_complexity": 90, "material_preciousness": 84, "specimen_uniqueness": 86,
				"rationale": "Intricate heritage %s mechanism with precision multi-part craftsmanship." % mat,
			}
		"rare":
			return {
				"real_world_scarcity": 68, "craftsmanship_complexity": 76, "material_preciousness": 72, "specimen_uniqueness": 74,
				"rationale": "Specialty optical, acoustic, or living botanical %s craft object." % mat,
			}
		"uncommon":
			return {
				"real_world_scarcity": 44, "craftsmanship_complexity": 56, "material_preciousness": 50, "specimen_uniqueness": 52,
				"rationale": "Multi-material lifestyle gear constructed from tuned %s." % mat,
			}
		_:
			return {
				"real_world_scarcity": 24, "craftsmanship_complexity": 32, "material_preciousness": 28, "specimen_uniqueness": 30,
				"rationale": "Everyday %s essential. Fast 0.75x evolution growth and nimble matchups." % mat,
			}
