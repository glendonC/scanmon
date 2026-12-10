class_name SpeciesTreeOverlay
extends Control
## Flagship Full-Screen Infinite Spatial Canvas Character & Species Tree (Redesign).
##
## Inspired by Hollow Knight / Skyrim Constellation / Path of Exile / Figma Infinite Canvas:
##  - 100% Full-Screen Pannable & Zoomable Infinite 2D Constellation Tree (default view!)
##    * Central `SCANMON ORIGIN` optical core branching radially into 6 Physical Orders
##      (VESSEL, COIL, OPTICAL, ACOUSTIC, MECHANISM, BOTANICAL)
##    * Each species renders as a live-3D-portrait circular medallion node with rarity ring,
##      ★ Pioneer pip, and outward-sprouting Stage I -> II -> III evolution constellation orbs
##    * Drag anywhere or 2-finger trackpad pan; scroll / pinch zooms smoothly under cursor;
##      automatically expands onto concentric outer rings as infinite new species are scanned!
##  - Hovering any node illuminates its full lineage back to Origin and shows a crisp tooltip.
##  - Clicking any node opens a sleek floating overlay Inspector Drawer on the right (NO permanent
##    split screen! Click empty canvas or × to dismiss back to 100% full canvas).
##  - Optional `CANVAS | GRID` view toggle + clean collapsible `FILTERS` popover (zero pill wall!).

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const LocomotionCls = preload("res://creatures/creature_locomotion_profile.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const EvoPanelCls = preload("res://ui/evolution_stage_panel.gd")

signal close_requested
signal specimen_evolved(species_id: String, new_stage: int, updated_bp: Dictionary)
signal equip_to_slot_requested(bp: Dictionary, slot_idx: int)
signal inspect_in_studio_requested(bp: Dictionary)

const FAMILY_ORDERS: Array[Dictionary] = [
	{"id": "VESSEL", "title": "VESSEL", "subtitle": "Mugs, bowls & vessels", "color": "#E07A52"},
	{"id": "COIL", "title": "COIL & CIRCUIT", "subtitle": "Coils, amps & controllers", "color": "#38BDF8"},
	{"id": "OPTICAL", "title": "OPTICAL", "subtitle": "Cameras, prisms & lamps", "color": "#F5B841"},
	{"id": "ACOUSTIC", "title": "ACOUSTIC", "subtitle": "Violins, guitars & bells", "color": "#34D399"},
	{"id": "MECHANISM", "title": "MECHANISM", "subtitle": "Horology, gears & boards", "color": "#A855F7"},
	{"id": "BOTANICAL", "title": "BOTANICAL", "subtitle": "Bonsai, woven & textiles", "color": "#4ADE80"},
]

const MYSTERY_SILHOUETTES: Array[Dictionary] = [
	{
		"species_id": "mystery_amphora_vessel",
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
		"display_name": "??? Heirloom Astrolabe",
		"family_order": "OPTICAL",
		"rarity_tier": "mythic",
		"primary_channel": "Optical",
		"locomotion_style": "hover",
		"hint": "MYTHIC SPECIMEN · Scan an antique brass astrolabe, sextant, or crystal telescope.",
		"owned": false,
		"is_first_discovery": false,
		"evolution_stage": 1,
		"total_pts": 1480,
	},
	{
		"species_id": "mystery_concert_gramophone",
		"display_name": "??? Brass Gramophone",
		"family_order": "ACOUSTIC",
		"rarity_tier": "mythic",
		"primary_channel": "Acoustic",
		"locomotion_style": "fortress",
		"hint": "MYTHIC SPECIMEN · Scan a brass horn gramophone, cello, or grand acoustic instrument.",
		"owned": false,
		"is_first_discovery": false,
		"evolution_stage": 1,
		"total_pts": 1465,
	},
	{
		"species_id": "mystery_celestial_orrery",
		"display_name": "??? Celestial Orrery",
		"family_order": "MECHANISM",
		"rarity_tier": "mythic",
		"primary_channel": "Kinetic",
		"locomotion_style": "hover",
		"hint": "MYTHIC SPECIMEN · Scan an heirloom mechanical clockwork orrery or skeleton automaton.",
		"owned": false,
		"is_first_discovery": false,
		"evolution_stage": 1,
		"total_pts": 1490,
	},
	{
		"species_id": "mystery_porcelain_lantern",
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

var _store: ProgressionStoreCls = null
var _all_entries: Array[Dictionary] = []
var _filtered_entries: Array[Dictionary] = []
var _selected_entry: Dictionary = {}

# Active Filter & Sort State
var filter_element: String = "All"
var filter_rarity: String = "All"
var filter_locomotion: String = "All"
var filter_stage: String = "All"
var filter_ownership: String = "All"
var sort_mode: String = "Power"

var _view_mode: String = "canvas"  # "canvas" | "grid"
var _inspector_open: bool = false
var _filters_open: bool = false

# UI References
var _canvas_view: InfiniteTaxonomyCanvas = null
var _grid_scroll: UIKit.FadedScrollContainer = null
var _grid_container: GridContainer = null
var _count_lbl: Label = null
var _xp_lbl: Label = null
var _btn_view_canvas: Button = null
var _btn_view_grid: Button = null
var _btn_filters: Button = null
var _zoom_lbl: Label = null
var _canvas_footer: PanelContainer = null
var _filter_popover: PanelContainer = null
var _filter_buttons: Dictionary = {}  # facet -> {val -> Button}

# Floating On-Demand Inspector Drawer (ONLY visible when a node is selected!)
var _drawer_panel: PanelContainer = null
var _detail_portrait_rect: TextureRect = null
var _detail_mystery_lbl: Label = null
var _detail_title_lbl: Label = null
var _detail_badges_lbl: Label = null
var _detail_order_lbl: Label = null
var _detail_power_lbl: Label = null
var _detail_loco_lbl: Label = null
var _detail_passive_lbl: Label = null
var _detail_breakdown_hdr: Label = null
var _detail_rationale_lbl: Label = null
var _detail_bars_box: VBoxContainer = null
var _evo_panel: EvoPanelCls = null
var _detail_equip_hdr: Label = null
var _equip_row: HBoxContainer = null
var _inspect_btn: Button = null
var _grid_cards: Dictionary = {}  # species_id -> Control


# =============================================================================
# 1. TRUE Infinite Pannable & Zoomable 2D Constellation Species Tree Canvas
# =============================================================================
class InfiniteTaxonomyCanvas extends Control:
	signal node_clicked(entry: Dictionary)
	signal empty_clicked
	signal zoom_changed(zoom_val: float)

	const MIN_ZOOM: float = 0.38
	const MAX_ZOOM: float = 1.85
	const NODE_RADIUS: float = 34.0
	const HUB_RADIUS: float = 192.0
	const RING1_RADIUS: float = 418.0
	const RING_STEP: float = 198.0

	var cam_offset: Vector2 = Vector2.ZERO
	var cam_zoom: float = 0.72
	var _target_offset: Vector2 = Vector2.ZERO
	var _target_zoom: float = 0.72

	var _hubs: Dictionary = {}  # order_id -> {"pos": Vector2, "angle": float, "color": Color, "title": String, "count": int}
	var _nodes: Array[Dictionary] = []  # {"entry", "pos", "hub_id", "color", "rar_col", "tex", "evo_pts": Array[Vector2], "dir": Vector2}
	var _hovered_sid: String = ""
	var _selected_sid: String = ""
	var _mouse_screen: Vector2 = Vector2.ZERO
	var _dragging: bool = false
	var _drag_moved: float = 0.0
	var _last_drag_pos: Vector2 = Vector2.ZERO
	var _anim_clock: float = 0.0
	var _settle_frames: int = 24

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true
		mouse_default_cursor_shape = Control.CURSOR_DRAG

	func set_selected_species_id(sid: String) -> void:
		_selected_sid = sid
		queue_redraw()

	func rebuild_graph(entries: Array[Dictionary], thumb_resolver: Callable) -> void:
		_hubs.clear()
		_nodes.clear()
		_settle_frames = 24

		var by_order: Dictionary = {}
		for ord_d in FAMILY_ORDERS:
			by_order[String(ord_d["id"])] = []
		for e in entries:
			var oid: String = String(e.get("family_order", "MECHANISM"))
			if not by_order.has(oid):
				by_order[oid] = []
			(by_order[oid] as Array).append(e)

		var order_count: int = FAMILY_ORDERS.size()
		var sector_arc: float = TAU / float(order_count)
		for oi in range(order_count):
			var ord_d: Dictionary = FAMILY_ORDERS[oi]
			var oid: String = String(ord_d["id"])
			var base_ang: float = -PI * 0.5 + float(oi) * sector_arc
			var ocol := Color(String(ord_d["color"]))
			var hub_pos := Vector2(cos(base_ang), sin(base_ang)) * HUB_RADIUS
			var list: Array = by_order.get(oid, [])
			_hubs[oid] = {
				"id": oid,
				"pos": hub_pos,
				"angle": base_ang,
				"color": ocol,
				"title": String(ord_d["title"]),
				"count": list.size(),
			}

			# Scalable multi-ring fan layout: fits 4 nodes per ring cleanly with zero overlap,
			# automatically cascading onto concentric outer rings as players discover 50+ or 100+ species!
			var per_ring: int = 4
			for idx in range(list.size()):
				var e: Dictionary = list[idx] as Dictionary
				var ring_i: int = int(idx / per_ring)
				var slot_in_ring: int = idx % per_ring
				var ring_count: int = mini(per_ring, list.size() - ring_i * per_ring)
				var spread: float = minf(sector_arc * 0.88, float(maxi(1, ring_count - 1)) * 0.30)
				var frac: float = 0.5 if ring_count <= 1 else (float(slot_in_ring) / float(ring_count - 1))
				var ang: float = base_ang + lerpf(-spread * 0.5, spread * 0.5, frac)
				var rad: float = RING1_RADIUS + float(ring_i) * RING_STEP + (58.0 if (slot_in_ring % 2 == 1 and ring_count >= 3) else 0.0)
				var npos := Vector2(cos(ang), sin(ang)) * rad
				var dir := Vector2(cos(ang), sin(ang))

				var owned: bool = bool(e.get("owned", false))
				var bp: Dictionary = e.get("blueprint", {}) as Dictionary
				var tex: Texture2D = thumb_resolver.call(bp) if (owned and not bp.is_empty()) else null
				var rar: String = String(e.get("rarity_tier", "common")).to_lower()
				var rar_col := Color(String(ProgressionStoreCls.get_rarity_meta(rar).get("color", "#94A3B8")))

				# Outward Stage II & Stage III mini constellation buds along the node's radial ray
				var evo_pts: Array[Vector2] = [
					npos + dir * 56.0,
					npos + dir * 92.0,
				]
				_nodes.append({
					"entry": e,
					"species_id": String(e.get("species_id", "")),
					"pos": npos,
					"hub_id": oid,
					"color": ocol,
					"rar_col": rar_col,
					"tex": tex,
					"dir": dir,
					"evo_pts": evo_pts,
				})
		queue_redraw()

	func fit_to_view(instant: bool = false) -> void:
		var max_r: float = 440.0
		for n in _nodes:
			max_r = maxf(max_r, (n["pos"] as Vector2).length() + 92.0)
		var vp: Vector2 = size if (size.x > 80.0 and size.y > 80.0) else Vector2(1280.0, 800.0)
		var fit_z: float = clampf(minf((vp.x - 100.0) / (max_r * 2.0), (vp.y - 116.0) / (max_r * 2.0)), MIN_ZOOM, 1.05)
		_target_offset = Vector2.ZERO
		_target_zoom = fit_z
		if instant:
			cam_offset = _target_offset
			cam_zoom = _target_zoom
		zoom_changed.emit(_target_zoom)
		queue_redraw()

	func zoom_by(factor: float, screen_pivot: Vector2 = Vector2(-1.0, -1.0)) -> void:
		var pivot: Vector2 = screen_pivot if screen_pivot.x >= 0.0 else (size * 0.5)
		var world_before: Vector2 = screen_to_world(pivot)
		_target_zoom = clampf(_target_zoom * factor, MIN_ZOOM, MAX_ZOOM)
		cam_zoom = _target_zoom
		# Anchor zoom cleanly right under the mouse cursor (Figma/Miro feel!)
		_target_offset = pivot - size * 0.5 - world_before * cam_zoom
		cam_offset = _target_offset
		zoom_changed.emit(cam_zoom)
		queue_redraw()

	func focus_species(sid: String, drawer_width_px: float = 368.0) -> void:
		for n in _nodes:
			if String(n["species_id"]) == sid:
				var wpos: Vector2 = n["pos"] as Vector2
				_target_zoom = clampf(maxf(_target_zoom, 0.88), MIN_ZOOM, 1.25)
				# Center node softly in the unobstructed left portion when drawer opens
				_target_offset = -wpos * _target_zoom + Vector2(-drawer_width_px * 0.42, 0.0)
				zoom_changed.emit(_target_zoom)
				queue_redraw()
				return

	func world_to_screen(wpos: Vector2) -> Vector2:
		return size * 0.5 + cam_offset + wpos * cam_zoom

	func screen_to_world(spos: Vector2) -> Vector2:
		return (spos - size * 0.5 - cam_offset) / maxf(cam_zoom, 0.05)

	func _hit_test_node(screen_pos: Vector2) -> Dictionary:
		var hit_r: float = maxf(24.0, (NODE_RADIUS + 8.0) * cam_zoom)
		var best: Dictionary = {}
		var best_d: float = hit_r
		for n in _nodes:
			var sp: Vector2 = world_to_screen(n["pos"] as Vector2)
			var d: float = sp.distance_to(screen_pos)
			if d <= best_d:
				best_d = d
				best = n
		return best

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_anim_clock += delta
		var dirty: bool = false
		if _settle_frames > 0:
			_settle_frames -= 1
			dirty = true
		if cam_offset.distance_squared_to(_target_offset) > 0.25:
			cam_offset = cam_offset.lerp(_target_offset, clampf(delta * 10.5, 0.0, 1.0))
			dirty = true
		if absf(cam_zoom - _target_zoom) > 0.001:
			cam_zoom = lerpf(cam_zoom, _target_zoom, clampf(delta * 10.5, 0.0, 1.0))
			dirty = true
		if dirty or not _hovered_sid.is_empty():
			queue_redraw()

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
					queue_redraw()

	func _draw_bezier_edge(p0: Vector2, p1: Vector2, ctrl: Vector2, col: Color, width: float) -> void:
		var segs: int = 14
		var pts := PackedVector2Array()
		pts.resize(segs + 1)
		for i in range(segs + 1):
			var t: float = float(i) / float(segs)
			var u: float = 1.0 - t
			pts[i] = u * u * p0 + 2.0 * u * t * ctrl + t * t * p1
		draw_polyline(pts, col, width, true)

	func _draw() -> void:
		if size.x < 60.0 or size.y < 60.0:
			return
		var mono := UIKit.font_mono_med()
		var med := UIKit.font_medium()
		var reg := UIKit.font_regular()

		# 1. Deep dark architectural drafting canvas + infinite subtle dot-grid
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.032, 0.040, 0.062, 1.0), true)
		var grid_step: float = clampf(44.0 * cam_zoom, 18.0, 88.0)
		var origin_s: Vector2 = world_to_screen(Vector2.ZERO)
		var ox: float = fposmod(origin_s.x, grid_step)
		var oy: float = fposmod(origin_s.y, grid_step)
		var dot_col := Color(0.70, 0.78, 0.92, 0.085)
		var gx: float = ox
		while gx < size.x:
			var gy: float = oy
			while gy < size.y:
				draw_rect(Rect2(gx - 1.0, gy - 1.0, 2.0, 2.0), dot_col, true)
				gy += grid_step
			gx += grid_step

		# 2. Concentric subtle archival orbit guides around Origin
		for ring_r in [HUB_RADIUS, RING1_RADIUS, RING1_RADIUS + RING_STEP]:
			draw_arc(origin_s, ring_r * cam_zoom, 0.0, TAU, 96, Color(0.85, 0.90, 1.0, 0.045), 1.0, true)

		var focus_sid: String = _hovered_sid if not _hovered_sid.is_empty() else _selected_sid
		var focus_hub: String = ""
		if not focus_sid.is_empty():
			for n in _nodes:
				if String(n["species_id"]) == focus_sid:
					focus_hub = String(n["hub_id"])
					break

		# 3. Curved glowing branches: Origin -> 6 Order Hubs
		for oid in _hubs.keys():
			var h: Dictionary = _hubs[oid]
			var h_col: Color = h["color"] as Color
			var h_s: Vector2 = world_to_screen(h["pos"] as Vector2)
			var is_lit: bool = focus_hub.is_empty() or (String(oid) == focus_hub)
			var line_a: float = 0.56 if (not focus_hub.is_empty() and String(oid) == focus_hub) else (0.28 if is_lit else 0.09)
			var mid: Vector2 = (origin_s + h_s) * 0.5
			var perp := (h_s - origin_s).rotated(PI * 0.5) * 0.08
			_draw_bezier_edge(origin_s, h_s, mid + perp, Color(h_col.r, h_col.g, h_col.b, line_a), 2.2 if (String(oid) == focus_hub) else 1.4)

		# 4. Curved lineage branches: Order Hub -> Species Medallion -> Evolution Stage II & III Buds
		for n in _nodes:
			var sid: String = String(n["species_id"])
			var hid: String = String(n["hub_id"])
			var h: Dictionary = _hubs.get(hid, {})
			if h.is_empty():
				continue
			var h_s: Vector2 = world_to_screen(h["pos"] as Vector2)
			var n_s: Vector2 = world_to_screen(n["pos"] as Vector2)
			var e: Dictionary = n["entry"] as Dictionary
			var owned: bool = bool(e.get("owned", false))
			var stage: int = clampi(int(e.get("evolution_stage", 1)), 1, 3)
			var rar_col: Color = n["rar_col"] as Color
			var ocol: Color = n["color"] as Color
			var is_focus: bool = (sid == focus_sid)
			var dimmed: bool = (not focus_sid.is_empty() and not is_focus)

			var br_a: float = 0.88 if is_focus else (0.12 if dimmed else (0.34 if owned else 0.16))
			var br_col := rar_col if is_focus else (ocol if owned else Color(0.55, 0.62, 0.74))
			var ctrl_pt := h_s.lerp(n_s, 0.45) + (n_s - origin_s).normalized() * (-18.0 * cam_zoom)
			_draw_bezier_edge(h_s, n_s, ctrl_pt, Color(br_col.r, br_col.g, br_col.b, br_a), 2.4 if is_focus else 1.35)

			# Outward Stage II -> Stage III evolution constellation chain!
			if owned:
				var evo_pts: Array = n["evo_pts"] as Array
				var p2_s: Vector2 = world_to_screen(evo_pts[0] as Vector2)
				var p3_s: Vector2 = world_to_screen(evo_pts[1] as Vector2)
				var st2_on: bool = stage >= 2
				var st3_on: bool = stage >= 3
				var dim_k: float = 0.25 if dimmed else 1.0
				draw_line(n_s, p2_s, Color(rar_col.r, rar_col.g, rar_col.b, (0.78 if st2_on else 0.18) * dim_k), 1.6 if st2_on else 1.0, true)
				draw_line(p2_s, p3_s, Color(rar_col.r, rar_col.g, rar_col.b, (0.85 if st3_on else 0.14) * dim_k), 1.6 if st3_on else 1.0, true)
				var br_r: float = clampf(7.5 * cam_zoom, 4.0, 12.0)
				for si_idx in range(2):
					var ep_s: Vector2 = p2_s if si_idx == 0 else p3_s
					var unlocked: bool = st2_on if si_idx == 0 else st3_on
					var fill_e := Color(rar_col.r, rar_col.g, rar_col.b, 0.92 * dim_k) if unlocked else Color(0.06, 0.08, 0.12, 0.85 * dim_k)
					var rim_e := Color(1.0, 1.0, 1.0, 0.85 * dim_k) if unlocked else Color(1.0, 1.0, 1.0, 0.20 * dim_k)
					draw_circle(ep_s, br_r, fill_e)
					draw_arc(ep_s, br_r, 0.0, TAU, 20, rim_e, 1.1, true)
					if cam_zoom >= 0.60:
						var rom := "II" if si_idx == 0 else "III"
						var rfs: int = maxi(6, int(round(7.0 * cam_zoom)))
						var rtw: float = mono.get_string_size(rom, HORIZONTAL_ALIGNMENT_LEFT, -1, rfs).x
						var rby: float = ep_s.y + (mono.get_ascent(rfs) - mono.get_descent(rfs)) * 0.5 - 0.5
						draw_string(mono, Vector2(ep_s.x - rtw * 0.5, rby), rom, HORIZONTAL_ALIGNMENT_LEFT, -1, rfs, Color(0.05, 0.06, 0.09, dim_k) if unlocked else Color(0.75, 0.78, 0.85, 0.55 * dim_k))

		# 5. Central SCANMON ORIGIN Core Node
		var core_r: float = clampf(38.0 * cam_zoom, 18.0, 62.0)
		draw_circle(origin_s, core_r + 12.0 * cam_zoom, Color(0.91, 0.36, 0.21, 0.09))
		draw_circle(origin_s, core_r, Color(0.06, 0.075, 0.11, 0.96))
		draw_arc(origin_s, core_r, 0.0, TAU, 48, Color(0.96, 0.94, 0.90, 0.45), 1.4, true)
		draw_arc(origin_s, core_r - 5.0 * cam_zoom, 0.0, TAU, 40, Color(0.91, 0.36, 0.21, 0.65), 1.1, true)
		if cam_zoom >= 0.36:
			var cfs: int = clampi(int(round(10.0 * cam_zoom)), 8, 13)
			var ctw: float = mono.get_string_size("ORIGIN", HORIZONTAL_ALIGNMENT_LEFT, -1, cfs).x
			var cby: float = origin_s.y + (mono.get_ascent(cfs) - mono.get_descent(cfs)) * 0.5 - 0.5
			draw_string(mono, Vector2(origin_s.x - ctw * 0.5, cby), "ORIGIN", HORIZONTAL_ALIGNMENT_LEFT, -1, cfs, UIKit.V4_INK_PRIMARY)

		# 6. 6 Physical Order Hub Medallions
		for oid in _hubs.keys():
			var h: Dictionary = _hubs[oid]
			var h_col: Color = h["color"] as Color
			var h_s: Vector2 = world_to_screen(h["pos"] as Vector2)
			var hr: float = clampf(20.0 * cam_zoom, 11.0, 32.0)
			var is_lit: bool = focus_hub.is_empty() or (String(oid) == focus_hub)
			var ha: float = 1.0 if is_lit else 0.32
			draw_circle(h_s, hr + 5.0 * cam_zoom, Color(h_col.r, h_col.g, h_col.b, 0.14 * ha))
			draw_circle(h_s, hr, Color(0.055, 0.068, 0.098, 0.95 * ha))
			draw_arc(h_s, hr, 0.0, TAU, 36, Color(h_col.r, h_col.g, h_col.b, 0.85 * ha), 1.6, true)
			var cnt_s: String = str(int(h["count"]))
			var hfs: int = clampi(int(round(10.0 * cam_zoom)), 7, 13)
			var htw: float = mono.get_string_size(cnt_s, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x
			var hby: float = h_s.y + (mono.get_ascent(hfs) - mono.get_descent(hfs)) * 0.5 - 0.5
			draw_string(mono, Vector2(h_s.x - htw * 0.5, hby), cnt_s, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, Color(h_col.r, h_col.g, h_col.b, ha))
			if cam_zoom >= 0.36:
				var tfs: int = clampi(int(round(9.5 * cam_zoom)), 8, 12)
				var title_s: String = String(h["title"])
				var ttw: float = mono.get_string_size(title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x
				draw_string(mono, Vector2(h_s.x - ttw * 0.5, h_s.y + hr + 12.0 * cam_zoom), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, Color(h_col.r, h_col.g, h_col.b, 0.94 * ha))

		# 7. Species Medallion Nodes (Live 3D Portraits + Rarity Rings + Pioneer Stars!)
		var hovered_node: Dictionary = {}
		for n in _nodes:
			var sid: String = String(n["species_id"])
			var e: Dictionary = n["entry"] as Dictionary
			var n_s: Vector2 = world_to_screen(n["pos"] as Vector2)
			var owned: bool = bool(e.get("owned", false))
			var is_pioneer: bool = bool(e.get("is_first_discovery", false))
			var rar_col: Color = n["rar_col"] as Color
			var is_sel: bool = (sid == _selected_sid)
			var is_hov: bool = (sid == _hovered_sid)
			if is_hov:
				hovered_node = n
			var dimmed: bool = (not focus_sid.is_empty() and sid != focus_sid)
			var na: float = 0.30 if dimmed else 1.0
			var nr: float = NODE_RADIUS * cam_zoom * (1.12 if (is_hov or is_sel) else 1.0)
			if n_s.x < -nr - 40.0 or n_s.x > size.x + nr + 40.0 or n_s.y < -nr - 40.0 or n_s.y > size.y + nr + 40.0:
				continue

			# Soft ambient glow halo on selected / hovered / Mythic / Epic
			if is_hov or is_sel:
				draw_circle(n_s, nr + 9.0 * cam_zoom, Color(rar_col.r, rar_col.g, rar_col.b, 0.24))
				draw_arc(n_s, nr + 5.0 * cam_zoom, 0.0, TAU, 40, Color(rar_col.r, rar_col.g, rar_col.b, 0.78), 1.4, true)
			elif owned:
				draw_circle(n_s, nr + 4.0 * cam_zoom, Color(rar_col.r, rar_col.g, rar_col.b, 0.10 * na))

			# Circular recessed dark glass housing
			draw_circle(n_s, nr, Color(0.055, 0.068, 0.098, 0.95 * na))
			var tex: Texture2D = n["tex"] as Texture2D
			if owned and tex != null:
				var p_sz: float = nr * 1.56
				draw_texture_rect(tex, Rect2(n_s - Vector2(p_sz * 0.5, p_sz * 0.5), Vector2(p_sz, p_sz)), false, Color(1.0, 1.0, 1.0, na))
			elif not owned:
				var qfs: int = clampi(int(round(18.0 * cam_zoom)), 10, 26)
				var qtw: float = mono.get_string_size("?", HORIZONTAL_ALIGNMENT_LEFT, -1, qfs).x
				var qby: float = n_s.y + (mono.get_ascent(qfs) - mono.get_descent(qfs)) * 0.5 - 0.5
				draw_string(mono, Vector2(n_s.x - qtw * 0.5, qby), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, qfs, Color(rar_col.r, rar_col.g, rar_col.b, 0.65 * na))
			else:
				UIKit.draw_channel_icon(self, String(e.get("primary_channel", "Kinetic")), n_s, nr * 0.42, Color(rar_col.r, rar_col.g, rar_col.b, na), 1.6)

			# Rarity ring + inner metallic hairline
			draw_arc(n_s, nr, 0.0, TAU, 40, Color(rar_col.r, rar_col.g, rar_col.b, (0.98 if (is_hov or is_sel) else (0.80 if owned else 0.42)) * na), 2.4 if (is_hov or is_sel) else 1.7, true)
			draw_arc(n_s, nr - 3.5 * cam_zoom, 0.0, TAU, 36, Color(1.0, 1.0, 1.0, 0.12 * na), 0.9, true)

			# Gold ★ Pioneer pip at upper-right rim
			if is_pioneer and owned:
				var star_c := n_s + Vector2(nr * 0.72, -nr * 0.72)
				draw_circle(star_c, maxf(4.5, 6.5 * cam_zoom), Color(0.14, 0.10, 0.04, 0.95 * na))
				draw_arc(star_c, maxf(4.5, 6.5 * cam_zoom), 0.0, TAU, 16, Color(0.96, 0.76, 0.28, na), 1.1, true)
				draw_circle(star_c, maxf(2.0, 2.8 * cam_zoom), Color(0.99, 0.84, 0.36, na))

			# Crisp species name caption below medallion
			if cam_zoom >= 0.48 or is_hov or is_sel:
				var dname: String = String(e.get("display_name", "Scanmon")).replace("??? ", "? ")
				var nfs: int = clampi(int(round(11.0 * cam_zoom)), 8, 13)
				var ntw: float = med.get_string_size(dname, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs).x
				var ny: float = n_s.y + nr + 13.0 * cam_zoom
				draw_string(med, Vector2(n_s.x - ntw * 0.5 + 1.0, ny + 1.0), dname, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs, Color(0.01, 0.015, 0.025, 0.92 * na))
				draw_string(med, Vector2(n_s.x - ntw * 0.5, ny), dname, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs, Color(0.96, 0.95, 0.93, (0.98 if owned else 0.72) * na))

		# 8. Lightweight Floating Hover Tooltip right beside hovered node (only when not currently dragging!)
		if not hovered_node.is_empty() and not _dragging:
			var he: Dictionary = hovered_node["entry"] as Dictionary
			var h_col: Color = hovered_node["rar_col"] as Color
			var h_owned: bool = bool(he.get("owned", false))
			var h_name: String = String(he.get("display_name", "Scanmon"))
			var h_rar: String = String(ProgressionStoreCls.get_rarity_meta(String(he.get("rarity_tier", "common"))).get("label", "COMMON"))
			var h_stage: int = clampi(int(he.get("evolution_stage", 1)), 1, 3)
			var h_pts: int = int(he.get("total_pts", 900))
			var sub_txt: String = "%s  ·  %d PTS  ·  STAGE %d" % [h_rar, h_pts, h_stage] if h_owned else ("%s  ·  UNDISCOVERED TARGET" % h_rar)
			var hint_txt: String = "Click node to inspect, evolve or equip" if h_owned else "Click node for real-world scan hint"

			var tw: float = maxf(210.0, maxf(med.get_string_size(h_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x, mono.get_string_size(sub_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x) + 28.0)
			var th: float = 64.0
			var tx: float = _mouse_screen.x + 18.0
			var ty: float = _mouse_screen.y - th * 0.5
			if tx + tw > size.x - 16.0:
				tx = _mouse_screen.x - tw - 18.0
			ty = clampf(ty, 68.0, size.y - th - 58.0)
			var trect := Rect2(tx, ty, tw, th)
			UIKit.draw_v4_plate(self, trect, UIKit.V4_RADIUS_MD, UIKit.V4_BG_DEEP, Color(h_col.r, h_col.g, h_col.b, 0.72), 1.1, 0.40)
			draw_string(med, Vector2(tx + 12.0, ty + 21.0), h_name, HORIZONTAL_ALIGNMENT_LEFT, tw - 24.0, 13, UIKit.V4_INK_PRIMARY)
			draw_string(mono, Vector2(tx + 12.0, ty + 38.0), sub_txt, HORIZONTAL_ALIGNMENT_LEFT, tw - 24.0, 9, h_col.lightened(0.18))
			draw_string(reg, Vector2(tx + 12.0, ty + 54.0), hint_txt, HORIZONTAL_ALIGNMENT_LEFT, tw - 24.0, 9, UIKit.V4_INK_MUTED)


# =============================================================================
# 2. Clean Uniform Grid Card (Optional `GRID` View Mode)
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
		custom_minimum_size = Vector2(214.0, 118.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		queue_redraw()

	func _ready() -> void:
		mouse_entered.connect(func(): _hovered = true; queue_redraw())
		mouse_exited.connect(func(): _hovered = false; queue_redraw())

	func _process(_delta: float) -> void:
		if _settle_frames > 0:
			_settle_frames -= 1
			queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				selected.emit(entry)
				accept_event()

	func _draw() -> void:
		if size.x < 120.0 or size.y < 80.0:
			return
		var owned: bool = bool(entry.get("owned", false))
		var rar: String = String(entry.get("rarity_tier", "common")).to_lower()
		var rmeta: Dictionary = ProgressionStoreCls.get_rarity_meta(rar)
		var rar_col := Color(String(rmeta.get("color", "#94A3B8")))
		var stage: int = clampi(int(entry.get("evolution_stage", 1)), 1, 3)

		var bg := DS.SURFACE_HI if (is_selected or _hovered) else DS.BG_ELEVATED
		var rim := rar_col.lightened(0.16) if is_selected else (DS.HAIRLINE_HI if _hovered else DS.HAIRLINE)
		DS.draw_plate(self, Rect2(Vector2.ZERO, size), bg, rim, DS.RADIUS_SHARP, 1.3 if is_selected else 1.0)

		var av_c := Vector2(44.0, size.y * 0.5)
		var av_r: float = 28.0
		draw_circle(av_c, av_r, Color(0.04, 0.05, 0.075, 0.96))
		if owned and portrait_tex != null:
			draw_texture_rect(portrait_tex, Rect2(av_c - Vector2(23.0, 23.0), Vector2(46.0, 46.0)), false)
		elif not owned:
			var mono := UIKit.font_mono_med()
			draw_string(mono, av_c + Vector2(-5.0, 6.0), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, rar_col)
		draw_arc(av_c, av_r, 0.0, TAU, 32, Color(rar_col.r, rar_col.g, rar_col.b, 0.85 if owned else 0.45), 1.6, true)

		var med := UIKit.font_medium()
		var mono_f := UIKit.font_mono_med()
		var tx: float = 84.0
		var max_w: float = size.x - tx - 12.0
		var disp_n: String = String(entry.get("display_name", "Scanmon")).replace("??? ", "? ")
		var name_fs: int = 11 if disp_n.length() > 16 else 13
		draw_string(med, Vector2(tx, 34.0), disp_n, HORIZONTAL_ALIGNMENT_LEFT, max_w, name_fs, UIKit.V4_INK_PRIMARY if owned else UIKit.V4_INK_SECONDARY)
		draw_string(mono_f, Vector2(tx, 52.0), "%s · %d PTS" % [String(rmeta.get("label", "COMMON")), int(entry.get("total_pts", 900))], HORIZONTAL_ALIGNMENT_LEFT, max_w, 8, rar_col.lightened(0.14))
		draw_string(mono_f, Vector2(tx, 68.0), "%s · STAGE %d" % [String(entry.get("family_order", "VESSEL")), stage], HORIZONTAL_ALIGNMENT_LEFT, max_w, 8, UIKit.V4_INK_MUTED)
		# Clean 3-dot stage progress indicator
		for i in range(3):
			var dx: float = tx + 5.0 + float(i) * 14.0
			var on: bool = owned and (i + 1) <= stage
			draw_circle(Vector2(dx, 90.0), 3.8, rar_col if on else Color(1.0, 1.0, 1.0, 0.14))


# =============================================================================
# Lifecycle & Public API
# =============================================================================

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_layout()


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
		# Keep full constellation brightly illuminated on initial open (no pre-dimmed single node!)
		_canvas_view.set_selected_species_id(String(_selected_entry.get("species_id", "")) if _inspector_open else "")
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
	if _grid_scroll != null:
		_grid_scroll.visible = not is_canvas
	_refresh_view_toggle_styles()
	if is_canvas and _canvas_view != null:
		_canvas_view.fit_to_view(false)


func is_inspector_open() -> bool:
	return _inspector_open and _drawer_panel != null and _drawer_panel.visible


func set_inspector_open(open_state: bool) -> void:
	_inspector_open = open_state
	if _drawer_panel != null:
		_drawer_panel.visible = open_state
	if not open_state and _canvas_view != null:
		_canvas_view.set_selected_species_id("")


func get_canvas_zoom() -> float:
	return _canvas_view.cam_zoom if _canvas_view != null else 1.0


func fit_canvas_to_view() -> void:
	if _canvas_view != null:
		_canvas_view.fit_to_view(false)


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
	if _count_lbl != null:
		_count_lbl.text = "%d / %d DISCOVERED  ·  %d SHOWN" % [owned_cnt, _all_entries.size(), _filtered_entries.size()]
	if _xp_lbl != null:
		var xp_v: int = _store.resonance_xp if _store != null else 0
		_xp_lbl.text = "XP  %d" % xp_v
	if _btn_filters != null:
		var af: int = _count_active_filters()
		_btn_filters.text = ("FILTERS (%d)" % af) if af > 0 else "FILTERS"

	if _canvas_view != null:
		_canvas_view.rebuild_graph(_filtered_entries, Callable(self, "_resolve_thumb"))
	_rebuild_grid_cards()
	if _inspector_open and not _selected_entry.is_empty():
		_refresh_detail_drawer()


func _build_layout() -> void:
	UIKit.ensure_fonts()

	# 0. SOLID DEEP OBSIDIAN BACKDROP (Guarantees BOTH Infinite Canvas & Grid views have zero world bleed!)
	var root_bg := ColorRect.new()
	root_bg.name = "AtlasObsidianBackdrop"
	root_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_bg.color = Color(0.032, 0.040, 0.062, 0.985)
	root_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root_bg)

	# 1. FULL-BLEED 100% INFINITE SPATIAL CANVAS (Zero permanent split screen!)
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

	# 2. OPTIONAL CLEAN UNIFORM CARD GRID VIEW (v5 FadedScrollContainer!)
	_grid_scroll = UIKit.make_faded_scroll(Color(0.035, 0.043, 0.060, 1.0), 34.0)
	_grid_scroll.name = "SpeciesGridScroll"
	_grid_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	_grid_scroll.offset_top = 68.0
	_grid_scroll.offset_left = 24.0
	_grid_scroll.offset_right = -24.0
	_grid_scroll.offset_bottom = -20.0
	_grid_scroll.visible = false
	add_child(_grid_scroll)

	_grid_container = GridContainer.new()
	_grid_container.columns = 5
	_grid_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid_container.add_theme_constant_override("h_separation", 12)
	_grid_container.add_theme_constant_override("v_separation", 12)
	_grid_scroll.add_content(_grid_container)

	# 3. MINIMAL FLOATING TOP-LEFT HEADER PLATE (v6 hairline frame + dedicated Catalyst vermilion accent bar)
	var top_left_pill := PanelContainer.new()
	top_left_pill.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_left_pill.offset_left = 18.0
	top_left_pill.offset_top = 14.0
	top_left_pill.add_theme_stylebox_override("panel", DS.make_panel_style(DS.BG_ELEVATED, DS.HAIRLINE_HI, DS.RADIUS_SHARP, 12, 8))
	add_child(top_left_pill)

	var tl_h := HBoxContainer.new()
	tl_h.add_theme_constant_override("separation", 10)
	top_left_pill.add_child(tl_h)

	tl_h.add_child(UIKit.make_body_label("Species Atlas", 15, DS.INK_PRIMARY, "medium"))
	_count_lbl = UIKit.make_mono_label("0 / 0 DISCOVERED", 9, DS.INK_SECONDARY, false)
	_count_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tl_h.add_child(_count_lbl)

	# 4. MINIMAL FLOATING TOP-RIGHT CONTROLS (`CANVAS | GRID` · `FILTERS` · `XP` · `×`)
	var top_right := HBoxContainer.new()
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -460.0
	top_right.offset_right = -18.0
	top_right.offset_top = 14.0
	top_right.offset_bottom = 52.0
	top_right.alignment = BoxContainer.ALIGNMENT_END
	top_right.add_theme_constant_override("separation", 8)
	top_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_right)

	var view_seg := PanelContainer.new()
	view_seg.add_theme_stylebox_override("panel", UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_MD, 3, 3, 8))
	top_right.add_child(view_seg)

	var view_h := HBoxContainer.new()
	view_h.add_theme_constant_override("separation", 2)
	view_seg.add_child(view_h)

	_btn_view_canvas = _make_toolbar_btn("CANVAS", func(): set_view_mode("canvas"))
	_btn_view_grid = _make_toolbar_btn("GRID", func(): set_view_mode("grid"))
	view_h.add_child(_btn_view_canvas)
	view_h.add_child(_btn_view_grid)

	_btn_filters = _make_toolbar_btn("FILTERS", func(): _toggle_filters_popover(not _filters_open))
	_btn_filters.custom_minimum_size = Vector2(88.0, 32.0)
	_btn_filters.add_theme_stylebox_override("normal", UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_MD, 12, 6, 8))
	_btn_filters.add_theme_stylebox_override("hover", UIKit.make_v4_panel(UIKit.V4_SURFACE_HI, UIKit.V4_HAIRLINE_HI, UIKit.V4_RADIUS_MD, 12, 6, 8))
	top_right.add_child(_btn_filters)

	var xp_pill := PanelContainer.new()
	xp_pill.add_theme_stylebox_override("panel", UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_MD, 11, 6, 8))
	top_right.add_child(xp_pill)
	_xp_lbl = UIKit.make_mono_label("XP  150", 9, Color("#F5B841"), true)
	xp_pill.add_child(_xp_lbl)

	var close_btn := _make_toolbar_btn("×", close_atlas)
	close_btn.custom_minimum_size = Vector2(34.0, 34.0)
	close_btn.add_theme_font_size_override("font_size", 14)
	close_btn.add_theme_stylebox_override("normal", UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE_HI, UIKit.V4_RADIUS_MD, 0, 0, 8))
	close_btn.add_theme_stylebox_override("hover", UIKit.make_v4_panel(UIKit.V4_ACCENT, Color.WHITE, UIKit.V4_RADIUS_MD, 0, 0, 8))
	top_right.add_child(close_btn)

	# 5. COMPACT FLOATING CANVAS ZOOM BAR (Bottom-Left)
	_canvas_footer = PanelContainer.new()
	_canvas_footer.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_canvas_footer.offset_left = 18.0
	_canvas_footer.offset_bottom = -16.0
	_canvas_footer.offset_top = -50.0
	_canvas_footer.add_theme_stylebox_override("panel", UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_MD, 10, 5, 10))
	add_child(_canvas_footer)

	var fh := HBoxContainer.new()
	fh.add_theme_constant_override("separation", 8)
	_canvas_footer.add_child(fh)

	var btn_fit := _make_toolbar_btn("FIT", func(): fit_canvas_to_view())
	btn_fit.custom_minimum_size = Vector2(40.0, 22.0)
	fh.add_child(btn_fit)
	var btn_zm := _make_toolbar_btn("−", func():
		if _canvas_view != null:
			_canvas_view.zoom_by(1.0 / 1.18)
	)
	btn_zm.custom_minimum_size = Vector2(24.0, 22.0)
	fh.add_child(btn_zm)
	_zoom_lbl = UIKit.make_mono_label("72%", 9, UIKit.V4_INK_PRIMARY, true)
	_zoom_lbl.custom_minimum_size = Vector2(36.0, 0.0)
	_zoom_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fh.add_child(_zoom_lbl)
	var btn_zp := _make_toolbar_btn("+", func():
		if _canvas_view != null:
			_canvas_view.zoom_by(1.18)
	)
	btn_zp.custom_minimum_size = Vector2(24.0, 22.0)
	fh.add_child(btn_zp)
	fh.add_child(UIKit.make_body_label("Drag to pan · Scroll to zoom · Click any node to inspect", 10, UIKit.V4_INK_MUTED, "regular"))

	# 6. COLLAPSIBLE FILTER POPOVER (Hidden Until User Clicks `FILTERS` - Zero Clutter!)
	_filter_popover = PanelContainer.new()
	_filter_popover.name = "FilterPopover"
	_filter_popover.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_filter_popover.offset_left = -560.0
	_filter_popover.offset_right = -18.0
	_filter_popover.offset_top = 58.0
	_filter_popover.visible = false
	_filter_popover.add_theme_stylebox_override("panel", UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE_HI, UIKit.V4_RADIUS_LG, 14, 12, 18))
	add_child(_filter_popover)

	var fv := VBoxContainer.new()
	fv.add_theme_constant_override("separation", 8)
	_filter_popover.add_child(fv)
	_build_filter_group(fv, "ELEMENT", "element", ELEMENT_FILTERS)
	_build_filter_group(fv, "RARITY", "rarity", RARITY_FILTERS)
	_build_filter_group(fv, "MOVEMENT", "locomotion", LOCO_FILTERS)
	_build_filter_group(fv, "STAGE", "stage", STAGE_FILTERS)
	_build_filter_group(fv, "STATUS", "ownership", OWNER_FILTERS)
	_build_filter_group(fv, "SORT BY", "sort", SORT_MODES)

	# 7. ON-DEMAND FLOATING INSPECTOR DRAWER (Only slides in when you click a node!)
	_drawer_panel = PanelContainer.new()
	_drawer_panel.name = "FloatingNodeInspector"
	_drawer_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_drawer_panel.offset_left = -374.0
	_drawer_panel.offset_right = -18.0
	_drawer_panel.offset_top = 74.0
	_drawer_panel.offset_bottom = -18.0
	_drawer_panel.visible = false
	_drawer_panel.add_theme_stylebox_override("panel", UIKit.make_v4_panel(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE_HI, UIKit.V4_RADIUS_LG, 16, 14, 22))
	add_child(_drawer_panel)

	var d_scroll := UIKit.make_faded_scroll(DS.BG_ELEVATED, 28.0)
	d_scroll.name = "InspectorDrawerScroll"
	d_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_drawer_panel.add_child(d_scroll)

	var dv := VBoxContainer.new()
	dv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dv.add_theme_constant_override("separation", 10)
	d_scroll.add_content(dv)

	var d_top := HBoxContainer.new()
	d_top.add_theme_constant_override("separation", 12)
	dv.add_child(d_top)

	var p_frame := PanelContainer.new()
	p_frame.custom_minimum_size = Vector2(80.0, 80.0)
	p_frame.add_theme_stylebox_override("panel", UIKit.make_v4_panel(Color(0.04, 0.05, 0.08, 0.96), UIKit.V4_HAIRLINE_HI, UIKit.V4_RADIUS_MD, 3, 3, 0))
	d_top.add_child(p_frame)

	_detail_portrait_rect = TextureRect.new()
	_detail_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_detail_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_detail_portrait_rect.custom_minimum_size = Vector2(72.0, 72.0)
	p_frame.add_child(_detail_portrait_rect)

	_detail_mystery_lbl = UIKit.make_mono_label("?", 28, Color("#F5B841"), true)
	_detail_mystery_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail_mystery_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail_mystery_lbl.visible = false
	p_frame.add_child(_detail_mystery_lbl)

	var d_meta := VBoxContainer.new()
	d_meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_meta.add_theme_constant_override("separation", 3)
	d_top.add_child(d_meta)

	var title_row := HBoxContainer.new()
	d_meta.add_child(title_row)
	_detail_title_lbl = UIKit.make_body_label("Kilnmug", 18, UIKit.V4_INK_PRIMARY, "medium")
	_detail_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(_detail_title_lbl)

	var d_close := _make_toolbar_btn("×", func(): set_inspector_open(false))
	d_close.custom_minimum_size = Vector2(26.0, 26.0)
	title_row.add_child(d_close)

	_detail_badges_lbl = UIKit.make_mono_label("COMMON", 9, Color("#94A3B8"), true)
	d_meta.add_child(_detail_badges_lbl)

	_detail_order_lbl = UIKit.make_mono_label("VESSEL · STAGE I", 8, UIKit.V4_INK_SECONDARY, false)
	d_meta.add_child(_detail_order_lbl)

	_detail_power_lbl = UIKit.make_mono_label("POWER 888 PTS", 9, Color("#6EE7B7"), true)
	d_meta.add_child(_detail_power_lbl)

	_detail_loco_lbl = UIKit.make_body_label("", 11, UIKit.V4_INK_SECONDARY, "regular")
	_detail_loco_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(_detail_loco_lbl)

	_detail_passive_lbl = UIKit.make_body_label("", 11, Color("#F5B841"), "medium")
	_detail_passive_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(_detail_passive_lbl)

	_detail_breakdown_hdr = UIKit.make_mono_label("VISION RARITY BREAKDOWN", 8, UIKit.V4_INK_MUTED, true)
	dv.add_child(_detail_breakdown_hdr)
	_detail_bars_box = VBoxContainer.new()
	_detail_bars_box.add_theme_constant_override("separation", 4)
	dv.add_child(_detail_bars_box)

	_detail_rationale_lbl = UIKit.make_body_label("", 10, UIKit.V4_INK_SECONDARY, "regular")
	_detail_rationale_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(_detail_rationale_lbl)

	_evo_panel = EvoPanelCls.new()
	_evo_panel.set_compact_mode(true)
	_evo_panel.evolve_requested.connect(_on_evolve_requested)
	dv.add_child(_evo_panel)

	_detail_equip_hdr = UIKit.make_mono_label("EQUIP TO ACTIVE SQUAD", 8, UIKit.V4_INK_MUTED, true)
	dv.add_child(_detail_equip_hdr)
	_equip_row = HBoxContainer.new()
	_equip_row.add_theme_constant_override("separation", 6)
	dv.add_child(_equip_row)
	for slot_i in range(3):
		var sbtn := Button.new()
		sbtn.text = "SLOT %d" % (slot_i + 1)
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sbtn.custom_minimum_size = Vector2(0.0, 28.0)
		sbtn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		sbtn.add_theme_font_override("font", UIKit.font_mono_med())
		sbtn.add_theme_font_size_override("font_size", 9)
		sbtn.add_theme_stylebox_override("normal", UIKit.make_v4_panel(UIKit.V4_SURFACE, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_SM, 6, 4, 0))
		sbtn.add_theme_stylebox_override("hover", UIKit.make_v4_panel(UIKit.V4_SURFACE_HI, UIKit.V4_ACCENT, UIKit.V4_RADIUS_SM, 6, 4, 0))
		var cap_slot: int = slot_i
		sbtn.pressed.connect(func():
			var bp: Dictionary = _selected_entry.get("blueprint", {}) as Dictionary
			if not bp.is_empty():
				equip_to_slot_requested.emit(bp, cap_slot)
		)
		_equip_row.add_child(sbtn)

	_inspect_btn = Button.new()
	_inspect_btn.text = "OPEN 3D STUDIO"
	_inspect_btn.custom_minimum_size = Vector2(0.0, 32.0)
	_inspect_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_inspect_btn.add_theme_font_override("font", UIKit.font_mono_med())
	_inspect_btn.add_theme_font_size_override("font_size", 9)
	_inspect_btn.add_theme_color_override("font_color", DS.INK_PRIMARY)
	_inspect_btn.add_theme_stylebox_override("normal", DS.make_panel_style(DS.SURFACE, DS.HAIRLINE_HI, DS.RADIUS_SHARP, 8, 5))
	_inspect_btn.add_theme_stylebox_override("hover", DS.make_panel_style(DS.SIGNAL, DS.INK_PRIMARY, DS.RADIUS_SHARP, 8, 5))
	_inspect_btn.pressed.connect(func():
		var bp: Dictionary = _selected_entry.get("blueprint", {}) as Dictionary
		if not bp.is_empty():
			inspect_in_studio_requested.emit(bp)
	)
	dv.add_child(_inspect_btn)

	_refresh_view_toggle_styles()
	_refresh_filter_button_styles()


func _make_toolbar_btn(txt: String, on_click: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(64.0, 26.0)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", UIKit.font_mono_med())
	b.add_theme_font_size_override("font_size", 9)
	b.add_theme_stylebox_override("normal", UIKit.make_v4_panel(UIKit.V4_SURFACE, UIKit.V4_HAIRLINE, UIKit.V4_RADIUS_SM, 8, 4, 0))
	b.add_theme_stylebox_override("hover", UIKit.make_v4_panel(UIKit.V4_SURFACE_HI, UIKit.V4_HAIRLINE_HI, UIKit.V4_RADIUS_SM, 8, 4, 0))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(on_click)
	return b


func _refresh_view_toggle_styles() -> void:
	var is_c: bool = (_view_mode == "canvas")
	for pair in [[_btn_view_canvas, is_c], [_btn_view_grid, not is_c]]:
		var b := pair[0] as Button
		var on: bool = bool(pair[1])
		if b == null:
			continue
		var fill: Color = UIKit.V4_INK_PRIMARY if on else Color(0, 0, 0, 0)
		var fg: Color = UIKit.V4_BG_SOLID if on else UIKit.V4_INK_SECONDARY
		b.add_theme_stylebox_override("normal", UIKit.make_v4_panel(fill, Color(0, 0, 0, 0), UIKit.V4_RADIUS_SM, 10, 4, 0))
		b.add_theme_stylebox_override("hover", UIKit.make_v4_panel(fill if on else UIKit.V4_SURFACE_HI, Color(0, 0, 0, 0), UIKit.V4_RADIUS_SM, 10, 4, 0))
		b.add_theme_color_override("font_color", fg)
		b.add_theme_color_override("font_hover_color", fg if on else UIKit.V4_INK_PRIMARY)


func _toggle_filters_popover(open_state: bool) -> void:
	_filters_open = open_state
	if _filter_popover != null:
		_filter_popover.visible = open_state


func _build_filter_group(parent: VBoxContainer, label_txt: String, facet_key: String, values: Array[String]) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)

	var lbl := UIKit.make_mono_label(label_txt, 8, UIKit.V4_INK_MUTED, true)
	lbl.custom_minimum_size = Vector2(76.0, 0.0)
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)

	var map_b: Dictionary = {}
	for val in values:
		var b := Button.new()
		b.text = "★ Pioneer" if val == "Pioneer" else val
		b.custom_minimum_size = Vector2(0.0, 22.0)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_override("font", UIKit.font_mono_med())
		b.add_theme_font_size_override("font_size", 8)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var fk := facet_key
		var fv := val
		b.pressed.connect(func(): set_filter(fk, fv))
		row.add_child(b)
		map_b[val] = b
	_filter_buttons[facet_key] = map_b


func _refresh_filter_button_styles() -> void:
	var active_map: Dictionary = {
		"element": filter_element,
		"rarity": filter_rarity,
		"locomotion": filter_locomotion,
		"stage": filter_stage,
		"ownership": filter_ownership,
		"sort": sort_mode,
	}
	for fk in _filter_buttons.keys():
		var cur_val: String = String(active_map.get(fk, "All"))
		var bmap: Dictionary = _filter_buttons[fk]
		for val in bmap.keys():
			var b: Button = bmap[val] as Button
			var is_on: bool = (String(val) == cur_val)
			var fill: Color = UIKit.V4_INK_PRIMARY if is_on else UIKit.V4_SURFACE
			var rim: Color = Color.WHITE if is_on else UIKit.V4_HAIRLINE
			b.add_theme_stylebox_override("normal", UIKit.make_v4_panel(fill, rim, 4, 8, 2, 0))
			b.add_theme_stylebox_override("hover", UIKit.make_v4_panel(fill.lightened(0.08) if not is_on else Color.WHITE, Color.WHITE, 4, 8, 2, 0))
			b.add_theme_color_override("font_color", UIKit.V4_BG_SOLID if is_on else UIKit.V4_INK_SECONDARY)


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
		_canvas_view.focus_species(String(e.get("species_id", "")), 368.0)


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


func _refresh_detail_drawer() -> void:
	if _selected_entry.is_empty():
		return
	var owned: bool = bool(_selected_entry.get("owned", false))
	var bp: Dictionary = _selected_entry.get("blueprint", {}) as Dictionary
	var rar: String = String(_selected_entry.get("rarity_tier", "common"))
	var rmeta: Dictionary = ProgressionStoreCls.get_rarity_meta(rar)
	var rar_col := Color(String(rmeta.get("color", "#94A3B8")))
	var stage: int = clampi(int(_selected_entry.get("evolution_stage", 1)), 1, 3)
	var st_meta: Dictionary = ProgressionStoreCls.get_evolution_stage_meta(stage)
	var is_pioneer: bool = bool(_selected_entry.get("is_first_discovery", false))

	if _detail_portrait_rect != null:
		_detail_portrait_rect.texture = _resolve_thumb(bp) if owned else null
		_detail_portrait_rect.visible = owned
	if _detail_mystery_lbl != null:
		_detail_mystery_lbl.visible = not owned
		_detail_mystery_lbl.add_theme_color_override("font_color", rar_col.lightened(0.16))
	if _detail_title_lbl != null:
		_detail_title_lbl.text = String(_selected_entry.get("display_name", "Unknown"))
	if _detail_badges_lbl != null:
		var pio_tag := "  ·  ★ PIONEER" if is_pioneer else ""
		_detail_badges_lbl.text = "%s%s" % [String(rmeta.get("label", "COMMON")), pio_tag]
		_detail_badges_lbl.add_theme_color_override("font_color", rar_col.lightened(0.15))
	if _detail_order_lbl != null:
		_detail_order_lbl.text = "%s  ·  STAGE %s (%s)" % [
			String(_selected_entry.get("family_order", "VESSEL")),
			String(st_meta.get("roman", "I")),
			String(st_meta.get("title", "Awakened")).to_upper(),
		]
	if _detail_power_lbl != null:
		var curve: float = float(rmeta.get("xp_curve_mult", 1.0))
		_detail_power_lbl.text = "POWER %d PTS  ·  %.2fx GROWTH" % [int(_selected_entry.get("total_pts", 900)), curve]

	if _detail_loco_lbl != null:
		var loco_l := String(_selected_entry.get("locomotion_label", _selected_entry.get("locomotion_style", "SPRINGER"))).to_upper()
		var loco_p := String(_selected_entry.get("locomotion_perk", "Nimble real-object locomotion stance."))
		_detail_loco_lbl.text = "%s — %s" % [loco_l, loco_p]

	if _detail_passive_lbl != null:
		var cb: Dictionary = bp.get("combat_budget", {}) as Dictionary
		var p_lbl: Variant = cb.get("rarity_passive_label", null)
		var p_desc: Variant = cb.get("rarity_passive_desc", null)
		if p_lbl != null and not String(p_lbl).is_empty():
			_detail_passive_lbl.text = "PASSIVE · %s — %s" % [String(p_lbl).to_upper(), String(p_desc)]
		elif not owned:
			_detail_passive_lbl.text = "UNDISCOVERED · Scan this real-world object to unlock!"
		else:
			_detail_passive_lbl.text = "Fast %.2fx Evolution Growth & Elemental Reaction Mastery" % float(rmeta.get("xp_curve_mult", 1.0))

	if _detail_bars_box != null:
		_free_children_sync(_detail_bars_box)
		var tax: Dictionary = bp.get("taxonomy", {}) as Dictionary
		var rb: Dictionary = tax.get("rarity_breakdown", {}) as Dictionary
		if owned and rb.is_empty():
			rb = _synthesize_rarity_breakdown(rar, bp)
		if owned and not rb.is_empty():
			var axes: Array = [
				["SCARCITY", int(rb.get("real_world_scarcity", 30))],
				["CRAFT", int(rb.get("craftsmanship_complexity", 35))],
				["MATERIAL", int(rb.get("material_preciousness", 30))],
				["UNIQUENESS", int(rb.get("specimen_uniqueness", 30))],
			]
			for ax in axes:
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 8)
				_detail_bars_box.add_child(row)
				var al := UIKit.make_mono_label(String(ax[0]), 8, UIKit.V4_INK_MUTED, false)
				al.custom_minimum_size = Vector2(72.0, 0.0)
				row.add_child(al)
				var pb := ProgressBar.new()
				pb.min_value = 0.0
				pb.max_value = 100.0
				pb.value = float(ax[1])
				pb.show_percentage = false
				pb.custom_minimum_size = Vector2(0.0, 6.0)
				pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				pb.add_theme_stylebox_override("background", UIKit.make_box(Color(0.04, 0.05, 0.08, 0.9), UIKit.V4_HAIRLINE, 1, 3, 0, 0))
				pb.add_theme_stylebox_override("fill", UIKit.make_box(rar_col, rar_col, 0, 3, 0, 0))
				row.add_child(pb)
				var vl := UIKit.make_mono_label("%d" % int(ax[1]), 8, UIKit.V4_INK_SECONDARY, false)
				vl.custom_minimum_size = Vector2(22.0, 0.0)
				row.add_child(vl)
			if _detail_rationale_lbl != null:
				_detail_rationale_lbl.text = String(rb.get("rationale", ""))
		else:
			if _detail_rationale_lbl != null:
				_detail_rationale_lbl.text = String(_selected_entry.get("hint", "Scan real-world objects to discover new species."))

	if _detail_breakdown_hdr != null:
		_detail_breakdown_hdr.text = "VISION RARITY BREAKDOWN" if owned else "HOW TO DISCOVER"
	if _detail_bars_box != null:
		_detail_bars_box.visible = owned
	if _evo_panel != null:
		_evo_panel.visible = owned and not bp.is_empty()
		if _evo_panel.visible:
			_evo_panel.bind_specimen(bp, _store)
	if _detail_equip_hdr != null:
		_detail_equip_hdr.visible = owned and not bp.is_empty()
	if _equip_row != null:
		_equip_row.visible = owned and not bp.is_empty()
	if _inspect_btn != null:
		_inspect_btn.visible = owned and not bp.is_empty()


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
				"rationale": "Everyday %s essential — fast 0.75x evolution growth and nimble matchups." % mat,
			}
