class_name InspectionScreen
extends Control
# ui-system: unified
## Screen 3: the 3D Studio. The creature stands on a full-bleed studio stage (its own SubViewport
## World3D) and is the star of the frame. Chrome frames the stage from the edges, drawn only from
## ScanmonDS: a header plate (pager, overline, name), the part label toggle, an action dock of
## DSButtons, and one docked panel (400 px, 480 px on ultrawide) with one DSTabBar over four tabs:
## SUMMARY, MOVES, ANATOMY (id ORIGIN) and DEX. Every tab uses the same list row (DSListRow) and the
## same card family (PLATE_HI plus hairline). Creature and channel colors are content only.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const ConstellationCls = preload("res://ui/ability_constellation.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const MaterializerCls = preload("res://creatures/creature_materializer.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const StudioVFXRig = preload("res://ui/studio_vfx_rig.gd")
const EvoStagePanelCls = preload("res://ui/evolution_stage_panel.gd")
const StatRadarCls = preload("res://ui/stat_radar_widget.gd")
const AffinityMatrixCls = preload("res://ui/affinity_matrix_widget.gd")

signal step_into_nyc_pressed
signal scan_object_pressed
signal specimen_selected(idx: int)
signal discovered_specimen_activated(bp: Dictionary)
signal specimen_petted(display_name: String, quirk: String)
signal open_room_lobby_pressed
signal studio_preview_action_triggered(action_kind: String, channel: String, blueprint: Dictionary)
signal specimen_evolved(specimen_index: int, updated_blueprint: Dictionary, ability_name: String)
signal open_species_tree_requested
signal specimen_stage_evolved(specimen_index: int, updated_blueprint: Dictionary, new_stage: int, stage_title: String)

const TAB_SUMMARY: String = "SUMMARY"
const TAB_MOVES: String = "MOVES"
const TAB_ORIGIN: String = "ORIGIN"
const TAB_DEX: String = "DEX"
const TAB_ORDER: Array[String] = [TAB_SUMMARY, TAB_MOVES, TAB_ORIGIN, TAB_DEX]
const TAB_LABELS: Dictionary = {TAB_SUMMARY: "Summary", TAB_MOVES: "Moves", TAB_ORIGIN: "Anatomy", TAB_DEX: "Dex"}
const STAGE_TOGGLE_LABEL: String = "Labels"
const SCROLL_BOTTOM_INSET: float = 16.0

const PANEL_W: float = 400.0
const PANEL_W_WIDE: float = 480.0
const WIDE_MIN_W: float = 1600.0
const DOCK_BTN_H: float = 40.0
const ORBIT_HOME_YAW: float = 0.78
const ORBIT_SWAY: float = 0.42
const CALLOUT_W: float = 184.0
const CALLOUT_W_WIDE: float = 232.0
const CALLOUT_WIDE_STAGE: float = 1000.0
const CALLOUT_LINE_H: float = 18.0
const CALLOUT_REFRESH_S: float = 0.1


# =============================================================================
# Pager arrow: a 32 px square of the family with a chevron glyph
# =============================================================================
class PagerArrow extends Control:
	signal pressed

	var glyph: String = "chevron_left"
	var _hovered: bool = false

	func _init(p_glyph: String = "chevron_left") -> void:
		glyph = p_glyph
		custom_minimum_size = Vector2(DS.BTN_H_SM, DS.BTN_H_SM)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _ready() -> void:
		mouse_entered.connect(_set_hovered.bind(true))
		mouse_exited.connect(_set_hovered.bind(false))

	func _set_hovered(h: bool) -> void:
		_hovered = h
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				pressed.emit()
				accept_event()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		DS.draw_plate(self, r, DS.PLATE_HI, DS.HAIRLINE_HI if _hovered else DS.HAIRLINE)
		DS.draw_glyph(self, glyph, r.grow(-8.0), DS.INK if _hovered else DS.INK_2)


# =============================================================================
# Anatomy callouts: projected from the live 3D rig, laid out so plates never collide
# =============================================================================
class AnatomyOverlay extends Control:
	var callouts: Array[Dictionary] = []
	var show_pins: bool = false

	func _draw() -> void:
		if not show_pins or callouts.is_empty():
			return
		for item in callouts:
			var anchor: Vector2 = item["anchor"]
			var box: Rect2 = item["rect"]
			var knee: Vector2 = item["knee"]
			var edge := Vector2(box.position.x if bool(item["on_right"]) else box.end.x, box.get_center().y)
			draw_line(anchor, knee, DS.INK_2, 1.0, true)
			draw_line(knee, edge, DS.INK_2, 1.0, true)
			DS.draw_pip(self, anchor, 8.0, DS.PLATE)
			DS.draw_pip(self, anchor, 4.0, DS.INK)
			DS.draw_plate(self, box, DS.PLATE, DS.HAIRLINE)
			var tx: float = box.position.x + float(DS.SPACE_MD)
			var tw: float = box.size.x - float(DS.SPACE_MD) * 2.0
			DS.draw_text(self, Rect2(tx, box.position.y + 6.0, tw, 16.0), String(item["title"]).to_upper(), DS.Type.CAPTION, DS.INK_3)
			var lines: PackedStringArray = item["lines"]
			for li in range(lines.size()):
				DS.draw_text(self, Rect2(tx, box.position.y + 22.0 + float(li) * CALLOUT_LINE_H, tw, CALLOUT_LINE_H), lines[li], DS.Type.LABEL, DS.INK)


# =============================================================================
# Move row: the one list row (DSListRow), two lines, channel glyph inside a tile
# =============================================================================
class MoveListRow extends ScanmonDS.DSListRow:
	signal move_clicked(slot_index: int)

	var slot_index: int = 0
	var slot_tag: String = "BASIC"
	var move_name: String = "Rim Bash"
	var channel: String = "Kinetic"
	var is_selected: bool = false
	var is_evolved: bool = false

	func _init() -> void:
		configure_row(DS.SIGNAL, DS.ROW_H_TALL)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pressed.connect(func(): move_clicked.emit(slot_index))

	func configure_move(p_idx: int, p_slot: String, p_name: String, p_channel: String, _p_pal: Dictionary, p_sel: bool, p_evolved: bool = false) -> void:
		slot_index = p_idx
		slot_tag = p_slot
		move_name = p_name
		channel = p_channel
		is_evolved = p_evolved
		set_selected(p_sel)
		queue_redraw()

	func set_selected(sel: bool) -> void:
		is_selected = sel
		super.set_selected(sel)

	func _draw() -> void:
		super._draw()
		if size.x < 120.0:
			return
		var cy: float = size.y * 0.5
		var tile := Rect2(float(DS.SPACE_MD), cy - 16.0, 32.0, 32.0)
		DS.draw_icon_tile(self, tile, DS.PLATE, DS.HAIRLINE)
		UIKit.draw_channel_icon(self, channel, tile.get_center(), 6.0, UIKit.get_channel_color(channel).lightened(0.28), 1.5)
		var tx: float = tile.end.x + float(DS.SPACE_MD)
		var right_w: float = DS.text_size(channel.to_upper(), DS.Type.CAPTION).x + 40.0
		var tw: float = maxf(40.0, size.x - tx - right_w)
		var tag: String = (slot_tag + " · Evolved") if is_evolved else slot_tag
		DS.draw_text(self, Rect2(tx, cy - 18.0, tw, 16.0), tag.to_upper(), DS.Type.CAPTION, DS.INK_2 if is_evolved else DS.INK_3)
		DS.draw_text(self, Rect2(tx, cy - 1.0, tw, 20.0), move_name, DS.Type.LABEL, DS.INK)
		DS.draw_text(self, Rect2(size.x - right_w, 0.0, right_w - 32.0, size.y), channel.to_upper(), DS.Type.CAPTION, DS.INK_3, HORIZONTAL_ALIGNMENT_RIGHT)
		DS.draw_glyph(self, "chevron_right", Rect2(size.x - 28.0, cy - 8.0, 16.0, 16.0), DS.INK if is_selected else DS.INK_3)


# =============================================================================
# Reaction chain: neutral step chips joined by chevrons (no colored dots)
# =============================================================================
class ReactionFlowStrip extends Control:
	var steps: Array[Dictionary] = []

	func _ready() -> void:
		custom_minimum_size = Vector2(220.0, float(DS.CHIP_H))
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_chain(p_steps: Array[Dictionary], _pal: Dictionary = {}) -> void:
		steps = p_steps.duplicate(true)
		queue_redraw()

	func get_step_labels() -> Array[String]:
		var out: Array[String] = []
		for st in steps:
			out.append(String(st.get("label", "")))
		return out

	func _draw() -> void:
		if steps.is_empty() or size.x < 60.0:
			return
		var x: float = 0.0
		var h: float = float(DS.CHIP_H)
		for i in range(mini(steps.size(), 3)):
			var lbl: String = String(steps[i].get("label", "STEP")).to_upper()
			var w: float = ceilf(DS.text_size(lbl, DS.Type.CAPTION).x) + 16.0
			if x + w > size.x:
				break
			var r := Rect2(x, 0.0, w, h)
			DS.draw_plate(self, r, DS.PLATE_HI, DS.HAIRLINE)
			DS.draw_text(self, r, lbl, DS.Type.CAPTION, DS.INK_2, HORIZONTAL_ALIGNMENT_CENTER)
			x += w
			if i < mini(steps.size(), 3) - 1:
				DS.draw_glyph(self, "chevron_right", Rect2(x + 2.0, 4.0, 16.0, 16.0), DS.INK_3)
				x += 20.0


# --- State ---
var _blueprints: Array = []
var _active_index: int = 0
var _active_bp: Dictionary = {}
var _mat_palette: Dictionary = {}
var _progression_store: ProgressionStoreCls = null
var _current_tab: String = TAB_SUMMARY
var _reported_tab: String = TAB_SUMMARY
var _anatomy_enabled: bool = false
var _moves_show_graph: bool = false
var _selected_move_slot: int = 1
var _suppress_move_preview_fx: bool = false
var _metamorphosis_rim_timer: float = 0.0
var _metamorphosis_rim_duration: float = 1.65
var _metamorphosis_base_rim: float = 0.28

# Stage and 3D studio turntable
var _stage_backdrop: ColorRect = null
var _stage_mat: ShaderMaterial = null
var _stage_top_col: Color = DS.PANEL
var _stage_bot_col: Color = DS.PANEL
var _stage_color_tween: Tween = null
var _left_stage: Control = null
var _sub_container: SubViewportContainer = null
var _sub_viewport: SubViewport = null
var _studio_root: Node3D = null
var _turntable_pivot: Node3D = null
var _studio_camera: Camera3D = null
var _studio_driver: RigDriver = null
var _studio_skeleton: Skeleton3D = null
var _studio_materializer: MaterializerCls = null
var _studio_vfx: StudioVFXRig = null
var _anatomy_overlay: AnatomyOverlay = null
var _cached_handle_node: Node3D = null
var _cached_handle_local_pos: Vector3 = Vector3.ZERO
var _cached_handle_valid: bool = false

var _orbit_yaw: float = ORBIT_HOME_YAW
var _orbit_pitch: float = -0.12
var _orbit_dragging: bool = false
var _drag_moved: float = 0.0
var _orbit_auto_drift: bool = true
var _orbit_sway_t: float = 0.0
var _orbit_base_dist: float = 2.85
var _cam_trauma: float = 0.0
var _cam_zoom_punch: float = 0.0
var _anatomy_pull: float = 1.0
var _drift_before_anatomy: bool = true
var _anatomy_refresh_t: float = 0.0
var _spin_velocity_accum: float = 0.0
var _dizzy_cooldown: float = 0.0

# Stage chrome
var _header_plate: PanelContainer = null
var _pager_count_lbl: Label = null
var _stage_mat_meta_lbl: Label = null
var _stage_title_lbl: Label = null
var _stage_subtitle_lbl: Label = null
var _stage_discovery_row: HBoxContainer = null
var _btn_anatomy_toggle: DS.DSButton = null
var _action_toast_panel: PanelContainer = null
var _action_toast_lbl: Label = null
var _action_toast_timer: float = 0.0
var _dock_plate: PanelContainer = null
var _btn_dock_pet: DS.DSButton = null
var _btn_dock_strike: DS.DSButton = null
var _btn_dock_special: DS.DSButton = null
var _btn_dock_ult: DS.DSButton = null
var _btn_dock_nyc: DS.DSButton = null
var _btn_dock_scan: DS.DSButton = null
var _btn_dock_room: DS.DSButton = null

# Docked panel
var _right_drawer_panel: PanelContainer = null
var _tab_bar: DS.DSTabBar = null
var _tab_scroll: DS.FadedScroll = null
var _tab_pages: Dictionary = {}

# SUMMARY
var _power_chip: DS.DSStatChip = null
var _stat_radar: StatRadarCls = null
var _evo_stage_panel: EvoStagePanelCls = null
var _affinities: AffinityMatrixCls = null
var _field_note_lbl: Label = null
var _voice_footer_lbl: Label = null

# MOVES
var _moves_hdr_lbl: Label = null
var _btn_moves_toggle: DS.DSButton = null
var _moves_list_box: VBoxContainer = null
var _move_rows: Array[MoveListRow] = []
var _constellation: ConstellationCls = null
var _move_detail_title: Label = null
var _move_detail_pts: DS.DSStatChip = null
var _move_detail_flow: ReactionFlowStrip = null
var _move_detail_flavor: Label = null
var _sidegrade_box: VBoxContainer = null
var _sidegrade_rows: Array[MoveListRow] = []

# ANATOMY (id ORIGIN)
var _origin_pioneer_row: HBoxContainer = null
var _origin_object_lbl: Label = null
var _origin_swatch_row: HBoxContainer = null
var _origin_spec_flow: HFlowContainer = null
var _origin_note_lbl: Label = null

# DEX
var _index_count_lbl: Label = null
var _index_list: VBoxContainer = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_layout()
	resized.connect(_apply_layout)
	visibility_changed.connect(_sync_studio_active_state)
	_apply_layout()
	_sync_studio_active_state()


func _sync_studio_active_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	set_process(active)
	if _sub_viewport != null and is_instance_valid(_sub_viewport):
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.set_process(active)
	if _studio_vfx != null and is_instance_valid(_studio_vfx):
		# The rig processes only while an effect plays (it turns itself off when done).
		_studio_vfx.set_process(active and _studio_vfx._active and not _studio_vfx._frozen)


func set_blueprints(blueprints: Array, active_idx: int = 0) -> void:
	_blueprints = blueprints.duplicate()
	if not _blueprints.is_empty():
		show_specimen(clampi(active_idx, 0, _blueprints.size() - 1), false)


func set_progression_store(store: ProgressionStoreCls) -> void:
	_progression_store = store
	if _constellation != null:
		_constellation.set_progression_store(store)
	if not _active_bp.is_empty():
		_refresh_moves_from_blueprint(_active_bp, _constellation.get_selected_node().get("index", _selected_move_slot) if _constellation != null else _selected_move_slot)
		if _evo_stage_panel != null:
			_evo_stage_panel.bind_specimen(_active_bp, _progression_store)


func get_progression_store() -> ProgressionStoreCls:
	return _progression_store


static func _joy_tint() -> Color:
	## Warm glow for pet, cry and celebration showcases on the 3D creature (content, not chrome).
	return DS.SEM_BREAK.lerp(DS.INK, 0.4)


func play_studio_metamorphosis_celebration(ability_name: String, channel: String = "Thermal", slot_label: String = "EVOLUTION") -> void:
	var gold_col := _joy_tint()
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.clear_studio_showcase_freeze()
		_studio_driver.trigger_studio_showcase("ultimate", gold_col)
		_studio_driver.trigger_status_glow(gold_col, 0.94)
		var u: Dictionary = _active_bp.get("shader_uniforms", {})
		_metamorphosis_base_rim = float(u.get("rim_strength", 0.28))
		_metamorphosis_rim_timer = _metamorphosis_rim_duration
		if _studio_driver.body_material != null:
			_studio_driver.body_material.set_shader_parameter("rim_strength", minf(1.0, _metamorphosis_base_rim + 0.52))
	if _studio_vfx != null:
		_studio_vfx.play_fx(channel, "metamorphosis", _creature_height_m())
	if _constellation != null:
		_constellation.trigger_attunement_flash()
	_cam_trauma = 0.36
	# Pull back during the burst so the halo never clips the header plate.
	_cam_zoom_punch = -0.22
	_sync_studio_camera()
	var c_name: String = String(_active_bp.get("display_name", "Scanmon"))
	_show_action_toast("%s evolved · %s · %s" % [c_name, ability_name.capitalize(), slot_label.capitalize()], 3.0)


func show_specimen(idx: int, animate_color: bool = true) -> void:
	if _blueprints.is_empty():
		return
	_active_index = clampi(idx, 0, _blueprints.size() - 1)
	_active_bp = _blueprints[_active_index]
	var tax: Dictionary = _active_bp.get("taxonomy", {})
	var dom_mat: String = String(tax.get("dominant_material", "ceramic_mineral"))
	_mat_palette = UIKit.get_material_palette(dom_mat)

	if _studio_vfx != null:
		_studio_vfx.stop_fx()
	if _action_toast_panel != null:
		_action_toast_panel.visible = false
	_action_toast_timer = 0.0
	_metamorphosis_rim_timer = 0.0
	_apply_tonal_world(animate_color)
	_mount_studio_creature(_active_bp)
	_populate_editorial_column(_active_bp)
	_rebuild_discovery_index()


func _cycle_specimen(delta_idx: int) -> void:
	if _blueprints.size() <= 1:
		return
	var next_idx: int = posmod(_active_index + delta_idx, _blueprints.size())
	show_specimen(next_idx, true)
	specimen_selected.emit(next_idx)


static func canonical_tab(tab_name: String) -> String:
	match tab_name.strip_edges().to_upper():
		"OVERVIEW", "SUMMARY":
			return TAB_SUMMARY
		"ABILITIES", "MOVES":
			return TAB_MOVES
		"ANATOMY", "ORIGIN":
			return TAB_ORIGIN
		"INDEX", "DEX", "FIELD GUIDE", "CODEX":
			return TAB_DEX
		_:
			return ""


func set_tab(tab_name: String) -> void:
	var raw := tab_name.strip_edges().to_upper()
	var canonical := canonical_tab(raw)
	if canonical.is_empty():
		canonical = TAB_SUMMARY
		raw = TAB_SUMMARY
	_current_tab = canonical
	_reported_tab = raw
	for key in _tab_pages.keys():
		(_tab_pages[key] as Control).visible = (key == canonical)
	if _tab_bar != null:
		_tab_bar.set_active_tab(canonical)
	if _tab_scroll != null:
		_tab_scroll.scroll_vertical = 0
	set_anatomy_overlay_enabled(canonical == TAB_ORIGIN)


func get_current_tab() -> String:
	return _reported_tab


func get_canonical_tab() -> String:
	return _current_tab


func get_tab_bar() -> DS.DSTabBar:
	return _tab_bar


func get_tab_page(tab_id: String) -> Control:
	return _tab_pages.get(canonical_tab(tab_id), null)


func set_moves_view_mode(show_graph: bool) -> void:
	_moves_show_graph = show_graph
	if _moves_list_box != null:
		_moves_list_box.visible = not show_graph
	if _sidegrade_box != null:
		_sidegrade_box.visible = not show_graph
	if _constellation != null:
		_constellation.visible = show_graph
	if _moves_hdr_lbl != null:
		_moves_hdr_lbl.text = "Evolution" if show_graph else "Moves"
	if _btn_moves_toggle != null:
		_btn_moves_toggle.set_caption("List" if show_graph else "Evolution")


func set_anatomy_overlay_enabled(enabled: bool) -> void:
	var changed: bool = enabled != _anatomy_enabled
	_anatomy_enabled = enabled
	if changed:
		if enabled:
			# Callouts need a still subject: hold the front three-quarter view, frame for the columns.
			_drift_before_anatomy = _orbit_auto_drift
			_orbit_auto_drift = false
			_orbit_yaw = ORBIT_HOME_YAW
			_fit_anatomy_camera()
		else:
			_orbit_auto_drift = _drift_before_anatomy
			_anatomy_pull = 1.0
			_sync_studio_camera()
	if _anatomy_overlay != null:
		_anatomy_overlay.show_pins = enabled
		if enabled:
			_refresh_anatomy_projections()
		_anatomy_overlay.queue_redraw()
	if _btn_anatomy_toggle != null:
		_btn_anatomy_toggle.set_active(enabled)


func is_anatomy_overlay_enabled() -> bool:
	return _anatomy_enabled


func get_constellation() -> ConstellationCls:
	return _constellation


func get_specimen_pill_count() -> int:
	return _blueprints.size()


func set_studio_orbit(yaw: float, pitch: float = -0.12) -> void:
	_orbit_yaw = yaw
	_orbit_pitch = pitch
	_orbit_auto_drift = false
	_sync_studio_camera()
	if _anatomy_enabled:
		_fit_anatomy_camera()
	_refresh_anatomy_projections()


func play_studio_materialization(duration_s: float = 2.1) -> void:
	if _studio_materializer == null or _studio_driver == null or not is_instance_valid(_studio_driver):
		return
	var accent: Color = _mat_palette.get("accent", DS.INK_2)
	_studio_materializer.play_materialization(_studio_driver, accent, DS.SIGNAL, duration_s)


func set_materialization_preview(progress_01: float) -> void:
	if _studio_materializer == null or _studio_driver == null or not is_instance_valid(_studio_driver):
		return
	var accent: Color = _mat_palette.get("accent", DS.INK_2)
	_studio_materializer.set_preview_progress(_studio_driver, progress_01, accent, DS.SIGNAL)


func stop_studio_materialization() -> void:
	if _studio_materializer != null and is_instance_valid(_studio_materializer):
		_studio_materializer.stop_and_cleanup()


func _primary_channel_for_slot(slot_idx: int) -> String:
	var abls: Array = _active_bp.get("abilities", [])
	if slot_idx >= 0 and slot_idx < abls.size():
		var tags: Array = (abls[slot_idx] as Dictionary).get("channel_tags", [])
		if not tags.is_empty():
			return String(tags[0])
	return "Kinetic"


func _ability_name_for_slot(slot_idx: int, fallback: String) -> String:
	var abls: Array = _active_bp.get("abilities", [])
	if slot_idx >= 0 and slot_idx < abls.size():
		return String((abls[slot_idx] as Dictionary).get("display_name", fallback))
	return fallback


func _creature_height_m() -> float:
	if _studio_driver != null:
		return float(_studio_driver.get_capsule_spec().get("height_m", 0.92))
	return float(_active_bp.get("morphology", {}).get("height_m", 0.92))


func trigger_studio_action(kind: String) -> void:
	var norm := kind.strip_edges().to_lower()
	match norm:
		"pet", "cry":
			_trigger_stage_pet()
		"strike":
			trigger_studio_move_preview(0)
		"special":
			trigger_studio_move_preview(1)
		"ultimate":
			trigger_studio_move_preview(3)
		_:
			_trigger_stage_pet()


func trigger_studio_move_preview(slot_index: int) -> void:
	var clamped_slot: int = clampi(slot_index, 0, 3)
	_selected_move_slot = clamped_slot
	for i in range(_move_rows.size()):
		_move_rows[i].set_selected(i == clamped_slot)
	if _constellation != null and _constellation.get_node_count() > clamped_slot:
		_suppress_move_preview_fx = true
		_constellation.select_node(clamped_slot, true)
		_suppress_move_preview_fx = false

	var channel: String = _primary_channel_for_slot(clamped_slot)
	var move_name: String = _ability_name_for_slot(clamped_slot, "Move")
	var action_kind: String = "strike" if clamped_slot == 0 else ("ultimate" if clamped_slot == 3 else "special")
	var ch_col: Color = UIKit.get_channel_color(channel)

	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.clear_studio_showcase_freeze()
		_studio_driver.trigger_studio_showcase(action_kind, ch_col)
	if _studio_vfx != null:
		_studio_vfx.play_fx(channel, action_kind, _creature_height_m())

	_cam_trauma = 0.52 if action_kind == "ultimate" else (0.34 if action_kind == "special" else 0.22)
	_cam_zoom_punch = 0.28 if action_kind == "ultimate" else (0.18 if action_kind == "special" else 0.11)

	var c_name: String = String(_active_bp.get("display_name", "Scanmon"))
	_show_action_toast("%s · %s · %s" % [c_name, move_name, channel], 2.2)
	studio_preview_action_triggered.emit(action_kind, channel, _active_bp)


## Deterministic mid-action studio showcase preview state (for crisp Metal captures).
func set_studio_showcase_preview_state(kind: String, slot_index: int = -1) -> void:
	var norm := kind.strip_edges().to_lower()
	if norm.is_empty() or norm == "idle" or norm == "none":
		if _studio_driver != null and is_instance_valid(_studio_driver):
			_studio_driver.clear_studio_showcase_freeze()
		if _studio_vfx != null:
			_studio_vfx.stop_fx()
		if _action_toast_panel != null:
			_action_toast_panel.visible = false
		return

	var resolved_slot: int = slot_index
	if resolved_slot < 0:
		match norm:
			"strike":
				resolved_slot = 0
			"special":
				resolved_slot = 1
			"ultimate":
				resolved_slot = 3
			_:
				resolved_slot = 1

	var channel: String = "Kinetic" if norm == "pet" else _primary_channel_for_slot(resolved_slot)
	var ch_col: Color = _joy_tint() if norm == "pet" else UIKit.get_channel_color(channel)
	var snap_t: float = 0.44 if norm == "strike" else (0.48 if norm == "special" else (0.52 if norm == "ultimate" else 0.38))

	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.set_studio_showcase_pose_at(norm, snap_t, ch_col)
	if _studio_vfx != null:
		_studio_vfx.set_preview_snapshot(channel, norm, _creature_height_m(), snap_t)

	var c_name: String = String(_active_bp.get("display_name", "Scanmon"))
	if norm == "pet" or norm == "cry":
		_show_action_toast("%s · Delighted cry" % c_name, 4.0)
	else:
		var m_name: String = _ability_name_for_slot(resolved_slot, norm.capitalize())
		_show_action_toast("%s · %s · %s" % [c_name, m_name, channel], 4.0)
		if resolved_slot >= 0 and resolved_slot < _move_rows.size():
			_selected_move_slot = resolved_slot
			for i in range(_move_rows.size()):
				_move_rows[i].set_selected(i == resolved_slot)


func _show_action_toast(msg: String, duration: float = 2.4) -> void:
	if _action_toast_panel == null or _action_toast_lbl == null:
		return
	_action_toast_lbl.text = msg
	_action_toast_panel.visible = true
	_action_toast_panel.reset_size()
	_action_toast_timer = duration


func get_action_toast_text() -> String:
	return _action_toast_lbl.text if _action_toast_lbl != null and _action_toast_panel.visible else ""


# =============================================================================
# Layout
# =============================================================================
func _panel_width() -> float:
	return PANEL_W_WIDE if size.x >= WIDE_MIN_W else PANEL_W


func _apply_layout() -> void:
	if _right_drawer_panel == null or _left_stage == null:
		return
	var m: float = float(DS.MARGIN)
	var pw: float = _panel_width()
	_right_drawer_panel.offset_left = -(m + pw)
	_right_drawer_panel.offset_right = -m
	_left_stage.offset_right = -(m + pw)
	if _stage_mat != null and size.x > 1.0:
		var stage_w: float = maxf(1.0, size.x - m - pw)
		_stage_mat.set_shader_parameter("light_uv", Vector2(stage_w * 0.5 / size.x, 0.48))
		_stage_mat.set_shader_parameter("aspect", size.x / maxf(1.0, size.y))
	if _anatomy_enabled:
		_fit_anatomy_camera()
		_refresh_anatomy_projections()


func _build_layout() -> void:
	var m: float = float(DS.MARGIN)

	# Studio backdrop: one quiet gradient tinted by the creature's material (content), lit where the
	# creature stands. Runs under the docked panel too, so the stage reads as the whole frame.
	_stage_backdrop = ColorRect.new()
	_stage_backdrop.name = "StudioBackdrop"
	_stage_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grad_sh := Shader.new()
	grad_sh.code = """shader_type canvas_item;
uniform vec3 col_top : source_color = vec3(0.10, 0.08, 0.08);
uniform vec3 col_bot : source_color = vec3(0.05, 0.05, 0.06);
uniform vec2 light_uv = vec2(0.33, 0.48);
uniform float aspect = 1.6;
void fragment() {
	vec3 grad = mix(col_top, col_bot, smoothstep(0.0, 1.0, UV.y));
	vec2 d = (UV - light_uv) * vec2(aspect, 1.0);
	float key = exp(-dot(d, d) * 2.4) * 0.11;
	float floor_glow = exp(-pow((UV.y - 0.80) * 7.0, 2.0)) * exp(-pow((UV.x - light_uv.x) * aspect * 1.6, 2.0)) * 0.05;
	COLOR = vec4(grad + vec3(key + floor_glow), 1.0);
}
"""
	_stage_mat = ShaderMaterial.new()
	_stage_mat.shader = grad_sh
	_stage_backdrop.material = _stage_mat
	add_child(_stage_backdrop)

	_left_stage = Control.new()
	_left_stage.name = "LeftCreatureStage"
	_left_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	_left_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_stage.clip_contents = true
	add_child(_left_stage)

	_sub_container = SubViewportContainer.new()
	_sub_container.name = "StudioViewportContainer"
	_sub_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sub_container.stretch = true
	_sub_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_sub_container.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_sub_container.gui_input.connect(_on_stage_gui_input)
	_left_stage.add_child(_sub_container)

	_sub_viewport = SubViewport.new()
	_sub_viewport.name = "StudioSubViewport"
	_sub_viewport.own_world_3d = true
	_sub_viewport.transparent_bg = true
	_sub_viewport.msaa_3d = Viewport.MSAA_4X
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	_sub_container.add_child(_sub_viewport)
	if _sub_viewport.world_3d != null:
		PhysicsServer3D.space_set_active(_sub_viewport.world_3d.space, false)

	_setup_studio_world()

	_anatomy_overlay = AnatomyOverlay.new()
	_anatomy_overlay.name = "AnatomyCalloutOverlay"
	_anatomy_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_anatomy_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_stage.add_child(_anatomy_overlay)

	# --- Header plate (top left): pager, overline, name ---
	_header_plate = DS.make_plate(DS.PLATE, DS.SPACE_LG, DS.SPACE_MD)
	_header_plate.name = "StudioHeaderPlate"
	_header_plate.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_header_plate.position = Vector2(m, m)
	_header_plate.mouse_filter = Control.MOUSE_FILTER_PASS
	_left_stage.add_child(_header_plate)

	var head_col := DS.make_col(DS.SPACE_SM)
	_header_plate.add_child(head_col)

	var pager_row := DS.make_row(DS.SPACE_SM)
	head_col.add_child(pager_row)
	var btn_prev := PagerArrow.new("chevron_left")
	btn_prev.name = "PagerPrev"
	btn_prev.pressed.connect(func(): _cycle_specimen(-1))
	pager_row.add_child(btn_prev)
	_pager_count_lbl = DS.make_label("01 / 01", DS.Type.NUM, DS.INK_2)
	_pager_count_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pager_row.add_child(_pager_count_lbl)
	var btn_next := PagerArrow.new("chevron_right")
	btn_next.name = "PagerNext"
	btn_next.pressed.connect(func(): _cycle_specimen(1))
	pager_row.add_child(btn_next)
	var pager_gap := Control.new()
	pager_gap.custom_minimum_size = Vector2(DS.SPACE_XS, 0.0)
	pager_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pager_row.add_child(pager_gap)
	_stage_mat_meta_lbl = DS.make_label("Material · Common · Stage I", DS.Type.CAPTION, DS.INK_3)
	_stage_mat_meta_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pager_row.add_child(_stage_mat_meta_lbl)

	var title_row := DS.make_row(DS.SPACE_SM)
	head_col.add_child(title_row)
	_stage_title_lbl = DS.make_label("Scanmon", DS.Type.TITLE, DS.INK)
	title_row.add_child(_stage_title_lbl)
	_stage_subtitle_lbl = DS.make_label("", DS.Type.BODY, DS.INK_3)
	_stage_subtitle_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	title_row.add_child(_stage_subtitle_lbl)

	_stage_discovery_row = DS.make_row(DS.SPACE_XS)
	_stage_discovery_row.visible = false
	head_col.add_child(_stage_discovery_row)

	# --- Part label toggle (top right of the stage). It shows or hides the callouts on the creature
	# in any tab. Its caption is fixed (so it never changes width) and is not a tab name ---
	_btn_anatomy_toggle = DS.make_button(STAGE_TOGGLE_LABEL, DS.DSButton.Kind.SECONDARY)
	_btn_anatomy_toggle.name = "AnatomyToggle"
	_btn_anatomy_toggle.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_btn_anatomy_toggle.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_btn_anatomy_toggle.offset_right = -m
	_btn_anatomy_toggle.offset_left = -m
	_btn_anatomy_toggle.offset_top = m
	_btn_anatomy_toggle.offset_bottom = m + DS.BTN_H
	_btn_anatomy_toggle.pressed.connect(func(): set_anatomy_overlay_enabled(not _anatomy_enabled))
	_left_stage.add_child(_btn_anatomy_toggle)

	# --- Action dock (bottom center of the stage) and the toast above it ---
	_dock_plate = DS.make_plate(DS.PLATE, DS.SPACE_SM, DS.SPACE_SM)
	_dock_plate.name = "StudioActionDock"
	_dock_plate.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_dock_plate.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dock_plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dock_plate.offset_left = 0.0
	_dock_plate.offset_right = 0.0
	_dock_plate.offset_top = -m
	_dock_plate.offset_bottom = -m
	_dock_plate.mouse_filter = Control.MOUSE_FILTER_PASS
	_left_stage.add_child(_dock_plate)

	var dock_row := DS.make_row(DS.SPACE_SM)
	_dock_plate.add_child(dock_row)
	_btn_dock_pet = _make_dock_button(dock_row, "Pet", func(): trigger_studio_action("pet"))
	_btn_dock_strike = _make_dock_button(dock_row, "Strike", func(): trigger_studio_action("strike"))
	_btn_dock_special = _make_dock_button(dock_row, "Special", func(): trigger_studio_action("special"))
	_btn_dock_ult = _make_dock_button(dock_row, "Ultimate", func(): trigger_studio_action("ultimate"))
	dock_row.add_child(DS.make_hairline(false))
	_btn_dock_scan = _make_dock_button(dock_row, "Scan", func(): scan_object_pressed.emit())
	_btn_dock_room = _make_dock_button(dock_row, "Room", func(): open_room_lobby_pressed.emit())
	_btn_dock_nyc = _make_dock_button(dock_row, "Enter world", func(): step_into_nyc_pressed.emit(), DS.DSButton.Kind.PRIMARY)

	_action_toast_panel = DS.make_plate(DS.PLATE, DS.SPACE_MD, DS.SPACE_SM)
	_action_toast_panel.name = "StudioActionToast"
	_action_toast_panel.visible = false
	_action_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_toast_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_action_toast_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_action_toast_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_action_toast_panel.offset_left = 0.0
	_action_toast_panel.offset_right = 0.0
	var toast_bottom: float = -(m + DOCK_BTN_H + float(DS.SPACE_SM) * 2.0 + float(DS.SPACE_SM))
	_action_toast_panel.offset_top = toast_bottom
	_action_toast_panel.offset_bottom = toast_bottom
	_action_toast_lbl = DS.make_label("", DS.Type.LABEL, DS.INK)
	_action_toast_panel.add_child(_action_toast_lbl)
	_left_stage.add_child(_action_toast_panel)

	# --- Docked panel (right): one tab bar over one faded scroll ---
	_right_drawer_panel = DS.make_panel(DS.SPACE_XL)
	_right_drawer_panel.name = "RightEditorialDrawer"
	_right_drawer_panel.anchor_left = 1.0
	_right_drawer_panel.anchor_right = 1.0
	_right_drawer_panel.anchor_top = 0.0
	_right_drawer_panel.anchor_bottom = 1.0
	_right_drawer_panel.offset_top = m
	_right_drawer_panel.offset_bottom = -m
	_right_drawer_panel.offset_left = -(m + PANEL_W)
	_right_drawer_panel.offset_right = -m
	_right_drawer_panel.clip_contents = true
	add_child(_right_drawer_panel)

	var rv := DS.make_col(DS.SPACE_LG)
	rv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_drawer_panel.add_child(rv)

	var tabs: Array[Dictionary] = []
	for t_id in TAB_ORDER:
		tabs.append({"id": t_id, "label": String(TAB_LABELS[t_id])})
	_tab_bar = DS.DSTabBar.new()
	_tab_bar.name = "StudioTabBar"
	_tab_bar.configure_tabs(tabs, TAB_SUMMARY)
	_tab_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_bar.tab_selected.connect(func(tid: String): set_tab(tid))
	rv.add_child(_tab_bar)

	_tab_scroll = DS.make_faded_scroll(DS.PANEL, float(DS.SPACE_XL))
	_tab_scroll.name = "DrawerTabScroll"
	_tab_scroll.bottom_inset_px = SCROLL_BOTTOM_INSET
	_tab_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(_tab_scroll)

	var tab_stack := MarginContainer.new()
	tab_stack.name = "TabStack"
	tab_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_stack.add_theme_constant_override("margin_right", DS.SPACE_SM)
	tab_stack.add_theme_constant_override("margin_bottom", DS.SPACE_LG)
	_tab_scroll.add_content(tab_stack)

	_build_summary_tab(tab_stack)
	_build_moves_tab(tab_stack)
	_build_origin_tab(tab_stack)
	_build_dex_tab(tab_stack)

	set_tab(TAB_SUMMARY)


func _make_dock_button(row: HBoxContainer, caption: String, cb: Callable, kind: int = DS.DSButton.Kind.SECONDARY) -> DS.DSButton:
	var b := DS.make_button(caption, kind, DS.SIGNAL, "", DOCK_BTN_H)
	b.pressed.connect(cb)
	row.add_child(b)
	return b


func _make_page(page_name: String, tab_id: String) -> VBoxContainer:
	var page := DS.make_col(DS.SPACE_LG)
	page.name = page_name
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.visible = false
	_tab_pages[tab_id] = page
	return page


func _make_section_row(title: String) -> HBoxContainer:
	var row := DS.make_row(DS.SPACE_SM)
	var lbl := DS.make_label(title, DS.Type.CAPTION, DS.INK_3)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)
	return row


func _make_body_label(text: String, color: Color = DS.INK_2) -> Label:
	var lbl := DS.make_label(text, DS.Type.BODY, color)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return lbl


func _build_summary_tab(parent: Control) -> void:
	var page := _make_page("TabSummary", TAB_SUMMARY)
	parent.add_child(page)

	var stats_head := _make_section_row("Stats")
	_power_chip = DS.make_stat_chip("Power", "0")
	stats_head.add_child(_power_chip)
	page.add_child(stats_head)

	_stat_radar = StatRadarCls.new()
	_stat_radar.name = "StatRadar"
	page.add_child(_stat_radar)

	_evo_stage_panel = EvoStagePanelCls.new()
	_evo_stage_panel.name = "EvolutionStagePanel"
	_evo_stage_panel.evolve_requested.connect(_on_studio_stage_evolve_requested)
	_evo_stage_panel.stage_preview_selected.connect(func(stage_num: int):
		if _studio_driver != null and is_instance_valid(_studio_driver) and _active_index < _blueprints.size():
			_studio_driver.apply_evolution_stage_visuals(stage_num, _blueprints[_active_index])
	)
	page.add_child(_evo_stage_panel)

	page.add_child(_make_section_row("Strengths"))
	_affinities = AffinityMatrixCls.new()
	_affinities.name = "AffinityTiles"
	page.add_child(_affinities)

	page.add_child(DS.make_hairline(true))
	_field_note_lbl = _make_body_label("")
	page.add_child(_field_note_lbl)
	_voice_footer_lbl = DS.make_label("", DS.Type.CAPTION, DS.INK_3)
	page.add_child(_voice_footer_lbl)


func _build_moves_tab(parent: Control) -> void:
	var page := _make_page("TabMoves", TAB_MOVES)
	parent.add_child(page)

	var hdr_row := DS.make_row(DS.SPACE_SM)
	_moves_hdr_lbl = DS.make_label("Moves", DS.Type.CAPTION, DS.INK_3)
	_moves_hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_moves_hdr_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr_row.add_child(_moves_hdr_lbl)
	_btn_moves_toggle = DS.make_button("Evolution", DS.DSButton.Kind.GHOST, DS.SIGNAL, "", DS.BTN_H_SM)
	_btn_moves_toggle.name = "MovesViewToggle"
	_btn_moves_toggle.pressed.connect(func(): set_moves_view_mode(not _moves_show_graph))
	hdr_row.add_child(_btn_moves_toggle)
	page.add_child(hdr_row)

	_moves_list_box = DS.make_col(0)
	_moves_list_box.name = "MoveList"
	page.add_child(_moves_list_box)
	_move_rows.clear()
	for i in range(4):
		var mr := MoveListRow.new()
		mr.name = "MoveRow%d" % i
		mr.move_clicked.connect(_on_move_row_clicked)
		_moves_list_box.add_child(mr)
		_move_rows.append(mr)

	_constellation = ConstellationCls.new()
	_constellation.visible = false
	_constellation.node_selected.connect(_on_constellation_node_selected)
	_constellation.sidegrade_attune_requested.connect(_on_constellation_sidegrade_attune_requested)
	_constellation.sidegrade_revert_requested.connect(_on_constellation_sidegrade_revert_requested)
	if _progression_store != null:
		_constellation.set_progression_store(_progression_store)
	page.add_child(_constellation)

	page.add_child(DS.make_hairline(true))
	var detail_head := DS.make_row(DS.SPACE_SM)
	_move_detail_title = DS.make_label("", DS.Type.HEADING, DS.INK)
	_move_detail_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_move_detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_head.add_child(_move_detail_title)
	_move_detail_pts = DS.make_stat_chip("Cost", "0")
	_move_detail_pts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	detail_head.add_child(_move_detail_pts)
	page.add_child(detail_head)

	_move_detail_flow = ReactionFlowStrip.new()
	_move_detail_flow.name = "ReactionChain"
	page.add_child(_move_detail_flow)

	_move_detail_flavor = _make_body_label("")
	page.add_child(_move_detail_flavor)

	# List view: the two sidegrades as rows of the same family; a press opens the evolution graph.
	_sidegrade_box = DS.make_col(0)
	_sidegrade_box.name = "SidegradeList"
	_sidegrade_box.add_child(DS.make_hairline(true))
	var sg_head := _make_section_row("Sidegrades")
	sg_head.custom_minimum_size.y = float(DS.ROW_H)
	_sidegrade_box.add_child(sg_head)
	page.add_child(_sidegrade_box)
	_sidegrade_rows.clear()
	for k in range(2):
		var sr := MoveListRow.new()
		sr.name = "SidegradeRow%d" % k
		sr.move_clicked.connect(_on_sidegrade_row_clicked)
		_sidegrade_box.add_child(sr)
		_sidegrade_rows.append(sr)


func _build_origin_tab(parent: Control) -> void:
	var page := _make_page("TabOrigin", TAB_ORIGIN)
	parent.add_child(page)

	page.add_child(_make_section_row("Origin object"))
	_origin_object_lbl = DS.make_label("", DS.Type.HEADING, DS.INK)
	_origin_object_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(_origin_object_lbl)

	_origin_pioneer_row = DS.make_row(DS.SPACE_XS)
	_origin_pioneer_row.visible = false
	page.add_child(_origin_pioneer_row)

	_origin_swatch_row = DS.make_row(DS.SPACE_XS)
	_origin_swatch_row.name = "PigmentSwatches"
	page.add_child(_origin_swatch_row)

	_origin_spec_flow = HFlowContainer.new()
	_origin_spec_flow.name = "OriginSpecs"
	_origin_spec_flow.add_theme_constant_override("h_separation", DS.SPACE_XS)
	_origin_spec_flow.add_theme_constant_override("v_separation", DS.SPACE_XS)
	page.add_child(_origin_spec_flow)

	page.add_child(DS.make_hairline(true))
	page.add_child(_make_section_row("How it became a creature"))
	_origin_note_lbl = _make_body_label("")
	page.add_child(_origin_note_lbl)


func _build_dex_tab(parent: Control) -> void:
	var page := _make_page("TabDex", TAB_DEX)
	parent.add_child(page)

	var head := _make_section_row("Species")
	_index_count_lbl = DS.make_label("0", DS.Type.NUM, DS.INK_2)
	_index_count_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_index_count_lbl)
	page.add_child(head)

	var open_tree_btn := DS.make_button("Open species atlas", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "K")
	open_tree_btn.name = "OpenSpeciesAtlas"
	open_tree_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open_tree_btn.pressed.connect(func(): open_species_tree_requested.emit())
	page.add_child(open_tree_btn)

	_index_list = DS.make_col(0)
	_index_list.name = "DexRoster"
	page.add_child(_index_list)


# =============================================================================
# 3D studio world
# =============================================================================
func _setup_studio_world() -> void:
	_studio_root = Node3D.new()
	_studio_root.name = "StudioWorldRoot"
	_sub_viewport.add_child(_studio_root)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = DS.CLEAR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = DS.INK
	env.ambient_light_energy = 0.74
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	_studio_root.add_child(we)

	var key_light := DirectionalLight3D.new()
	key_light.name = "StudioKeyLight"
	key_light.light_color = DS.INK
	key_light.light_energy = 1.62
	key_light.shadow_enabled = true
	key_light.rotation_degrees = Vector3(-36.0, 38.0, 0.0)
	_studio_root.add_child(key_light)

	var fill_light := DirectionalLight3D.new()
	fill_light.name = "StudioFillLight"
	fill_light.light_color = DS.INK.lerp(DS.SIGNAL, 0.22)
	fill_light.light_energy = 0.58
	fill_light.rotation_degrees = Vector3(-16.0, -112.0, 0.0)
	_studio_root.add_child(fill_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.name = "StudioRimLight"
	rim_light.light_color = DS.INK
	rim_light.light_energy = 1.24
	rim_light.rotation_degrees = Vector3(-18.0, 156.0, 0.0)
	_studio_root.add_child(rim_light)

	# Soft feathered contact shadow under the creature
	var shadow_disc := MeshInstance3D.new()
	shadow_disc.name = "StudioContactShadow"
	var quad := QuadMesh.new()
	quad.size = Vector2(2.05, 2.05)
	shadow_disc.mesh = quad
	shadow_disc.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	shadow_disc.position = Vector3(0.0, 0.002, 0.0)
	var sh_shadow := Shader.new()
	sh_shadow.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, unshaded, cull_disabled;
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float edge_fade = 1.0 - smoothstep(0.24, 0.96, r);
	float soft = exp(-r * r * 5.2) * edge_fade * 0.42;
	ALBEDO = vec3(0.01, 0.01, 0.015);
	ALPHA = soft;
}
"""
	var smat := ShaderMaterial.new()
	smat.shader = sh_shadow
	shadow_disc.material_override = smat
	_studio_root.add_child(shadow_disc)

	_studio_vfx = StudioVFXRig.new()
	_studio_vfx.name = "StudioVFXRig"
	_studio_root.add_child(_studio_vfx)

	_studio_materializer = MaterializerCls.new()
	_studio_materializer.name = "StudioCreatureMaterializer"
	_studio_root.add_child(_studio_materializer)

	_turntable_pivot = Node3D.new()
	_turntable_pivot.name = "StudioCameraPivot"
	_turntable_pivot.position = Vector3(0.0, 0.44, 0.0)
	_studio_root.add_child(_turntable_pivot)

	_studio_camera = Camera3D.new()
	_studio_camera.name = "StudioCamera"
	_studio_camera.fov = 33.0
	_studio_camera.near = 0.05
	_studio_camera.far = 30.0
	_studio_camera.position = Vector3(0.0, 0.0, 2.85)
	_studio_camera.current = true
	_turntable_pivot.add_child(_studio_camera)
	_sync_studio_camera()


func _mount_studio_creature(bp: Dictionary) -> void:
	if _studio_materializer != null and is_instance_valid(_studio_materializer):
		_studio_materializer.stop_and_cleanup()
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.queue_free()
		_studio_driver = null
	_studio_skeleton = null

	var drv := Assembler.assemble_creature(bp, DS.SIGNAL_HI.lerp(DS.INK, 0.6))
	if drv == null:
		return
	drv.studio_alive_mode = true
	_studio_driver = drv
	_studio_root.add_child(_studio_driver)
	_studio_driver.position = Vector3.ZERO
	_studio_driver.trigger_squash_impulse(0.84)
	_studio_skeleton = Assembler._find_skeleton(_studio_driver.model_root)
	_cached_handle_node = null
	_cached_handle_local_pos = Vector3.ZERO
	_cached_handle_valid = false
	_precompute_handle_anchor(_studio_driver)

	var cap_spec: Dictionary = drv.get_capsule_spec()
	var h_m: float = float(cap_spec.get("height_m", 0.90))
	var is_quad: bool = (drv.rig_archetype == "quadruped")
	var is_float: bool = (drv.rig_archetype == "floating_construct")
	# Frame the creature large in the clear band between the header plate and the dock.
	_orbit_base_dist = clampf(h_m * (3.20 if is_quad else (3.30 if is_float else 3.20)), 2.9, 3.9)
	if _turntable_pivot != null:
		_turntable_pivot.position = Vector3(0.0, h_m * (0.50 if is_quad else (0.60 if is_float else 0.56)), 0.0)
	if _studio_camera != null:
		_studio_camera.position = Vector3(0.0, 0.0, _orbit_base_dist)
	_orbit_yaw = ORBIT_HOME_YAW
	_orbit_sway_t = 0.0
	_sync_studio_camera()
	if _anatomy_enabled:
		_fit_anatomy_camera()
	_refresh_anatomy_projections()


func _apply_tonal_world(animate: bool) -> void:
	# The stage keeps a trace of the creature's material (content), sunk deep toward ink so the
	# creature's own pigment is the brightest color in the frame.
	var ink := DS.PANEL
	ink.a = 1.0
	var target_top: Color = (_mat_palette.get("stage_top", DS.INK_3) as Color).lerp(ink, 0.80)
	var target_bot: Color = (_mat_palette.get("stage_bot", DS.INK_3) as Color).lerp(ink, 0.90)
	if animate and is_inside_tree():
		if _stage_color_tween != null and _stage_color_tween.is_valid():
			_stage_color_tween.kill()
		_stage_color_tween = create_tween()
		_stage_color_tween.set_parallel(true)
		_stage_color_tween.set_trans(Tween.TRANS_CUBIC)
		_stage_color_tween.set_ease(Tween.EASE_OUT)
		_stage_color_tween.tween_method(_set_stage_top, _stage_top_col, target_top, DS.T_SLOW)
		_stage_color_tween.tween_method(_set_stage_bot, _stage_bot_col, target_bot, DS.T_SLOW)
	else:
		_set_stage_top(target_top)
		_set_stage_bot(target_bot)


func _set_stage_top(col: Color) -> void:
	_stage_top_col = col
	if _stage_mat != null:
		_stage_mat.set_shader_parameter("col_top", Vector3(col.r, col.g, col.b))


func _set_stage_bot(col: Color) -> void:
	_stage_bot_col = col
	if _stage_mat != null:
		_stage_mat.set_shader_parameter("col_bot", Vector3(col.r, col.g, col.b))


func _condense_to_pokedex_note(raw: String, fallback: String, max_len: int = 215) -> String:
	var txt := raw.strip_edges()
	if txt.is_empty():
		txt = fallback.strip_edges()
	if txt.length() <= max_len:
		return txt
	# 1. Prefer the complete first sentence whenever it fits.
	var dot_i: int = txt.find(".")
	if dot_i >= 24 and dot_i <= max_len:
		return txt.left(dot_i + 1)
	# 2. Otherwise cut at a natural clause boundary without a dangling preposition.
	var sub := txt.left(max_len)
	for delim in ["; ", ", and ", ", then ", ", leaving ", ", so ", ", "]:
		var di: int = sub.rfind(delim)
		if di >= 68:
			return sub.left(di).strip_edges().trim_suffix(",").trim_suffix(";") + "."
	# 3. Last resort: a clean word boundary without trailing articles or prepositions.
	var words := sub.split(" ", false)
	var stop_tail := ["a", "an", "the", "to", "of", "in", "on", "at", "by", "as", "for", "with", "from", "into", "across", "up", "and", "or", "whose", "that", "before"]
	while words.size() > 6 and stop_tail.has(words[words.size() - 1].to_lower().trim_suffix(",")):
		words.remove_at(words.size() - 1)
	return " ".join(words).trim_suffix(",").trim_suffix(";") + "."


static func _origin_noun(bp: Dictionary) -> String:
	## Short origin noun for the header and dex rows: the last two words of the full origin label
	## ("Glazed Terracotta Ceramic Mug" gives "ceramic mug"), since archetype slugs can be clipped.
	var label: String = String(bp.get("origin_swatch_card", {}).get("generic_origin_label", "")).strip_edges()
	# Stored labels are clipped at 48 characters, usually inside a trailing "with ..." clause.
	label = label.get_slice(" with ", 0).strip_edges()
	var words := label.split(" ", false)
	while words.size() > 2 and ["and", "of", "with", "the", "a", "an"].has(words[words.size() - 1].to_lower()):
		words.remove_at(words.size() - 1)
	if words.size() >= 2:
		var noun: String = (words[words.size() - 2] + " " + words[words.size() - 1]).to_lower()
		if String(bp.get("encounter_mode", "")) == "MATERIAL_FORM_VARIANT" and not noun.begins_with("steel"):
			var short: String = UIKit.short_origin_descriptor(bp)
			if short.begins_with("steel "):
				return short
		return noun
	return UIKit.short_origin_descriptor(bp)


func _discovery_chips(bp: Dictionary) -> Array[String]:
	var disc_info: Dictionary = UIKit.detect_discovery_badge(bp)
	var disc_kind: String = String(disc_info.get("kind", "canonical"))
	var out: Array[String] = []
	if disc_kind == "pioneer":
		out.append("First discovery")
		# A player never sees a player id. The discoverer is named only when the creature's record
		# carries a display name, and never when that name is the id or the start of it.
		var p_name: String = ""
		for src in [bp, bp.get("discovery", null), bp.get("discovery_metadata", null)]:
			if p_name.is_empty() and typeof(src) == TYPE_DICTIONARY:
				var raw_name: Variant = (src as Dictionary).get("first_discoverer_name", "")
				if typeof(raw_name) == TYPE_STRING:
					p_name = (raw_name as String).strip_edges()
		var p_id: String = String(disc_info.get("pioneer", "")).strip_edges().to_lower()
		if not p_name.is_empty() and not (p_name.length() >= 4 and p_id.begins_with(p_name.to_lower())):
			out.append("Pioneer: %s" % p_name)
	elif disc_kind == "variant":
		out.append("Material form variant")
	return out


func _populate_editorial_column(bp: Dictionary) -> void:
	var tax: Dictionary = bp.get("taxonomy", {})
	var morph: Dictionary = bp.get("morphology", {})
	var u: Dictionary = bp.get("shader_uniforms", {})
	var ident: Dictionary = bp.get("personal_identity", {})
	var budget: Dictionary = bp.get("combat_budget", {})
	var stats: Dictionary = budget.get("stats", {})
	var card: Dictionary = bp.get("origin_swatch_card", {})
	var species_id: String = String(bp.get("species_id", ""))
	var enrichment: Dictionary = UIKit.get_species_enrichment(species_id, bp)

	# --- Header plate ---
	var rarity_tier: String = ProgressionStoreCls.get_blueprint_rarity_tier(bp)
	var rarity_lbl: String = String(ProgressionStoreCls.get_rarity_meta(rarity_tier).get("label", "COMMON"))
	var evo_st: int = clampi(int(tax.get("evolution_stage", budget.get("evolution_stage", 1))), 1, 3)
	var evo_roman: String = String(ProgressionStoreCls.get_evolution_stage_meta(evo_st).get("roman", "I"))
	_pager_count_lbl.text = "%02d / %02d" % [_active_index + 1, maxi(_blueprints.size(), 1)]
	_stage_mat_meta_lbl.text = "%s · %s · Stage %s" % [String(_mat_palette.get("label", "MATERIAL")), rarity_lbl, evo_roman]
	_stage_title_lbl.text = String(bp.get("display_name", "Scanmon"))
	_stage_subtitle_lbl.text = _origin_noun(bp)

	var chips := _discovery_chips(bp)
	for row_box in [_stage_discovery_row, _origin_pioneer_row]:
		if row_box == null:
			continue
		for c in row_box.get_children():
			_retire(c)
		for chip_text in chips:
			row_box.add_child(DS.make_stat_chip(chip_text))
		row_box.visible = not chips.is_empty()
	if _header_plate != null:
		_header_plate.reset_size()

	# --- SUMMARY ---
	_power_chip.set_value("%d" % int(budget.get("total_pts", 0)))
	_stat_radar.set_data(stats, _mat_palette, int(budget.get("total_pts", 0)))
	if _evo_stage_panel != null:
		_evo_stage_panel.bind_specimen(bp, _progression_store)
	_affinities.set_data(UIKit.compute_channel_affinities(bp), _mat_palette, 3)
	var raw_note: String = String(enrichment.get("tagline", ""))
	var full_note: String = String(enrichment.get("field_notes", ""))
	if full_note.length() > raw_note.length():
		raw_note = full_note
	_field_note_lbl.text = _condense_to_pokedex_note(raw_note, String(ident.get("origin_quirk", "")))
	_voice_footer_lbl.text = "%s · %s voice" % [
		String(ident.get("temperament", "curious")),
		UIKit.humanize_slug(String(ident.get("voice_timbre", "ceramic_chime"))),
	]

	# --- MOVES ---
	_refresh_moves_from_blueprint(bp, clampi(_selected_move_slot, 0, 3))

	# --- ANATOMY (origin object, pigments, specs, the transformation note) ---
	_origin_object_lbl.text = String(card.get("generic_origin_label", "Everyday scanned object")).capitalize()
	for c in _origin_swatch_row.get_children():
		_retire(c)
	var hexes: Array[String] = UIKit.extract_four_swatches(bp)
	for i in range(hexes.size()):
		_origin_swatch_row.add_child(DS.make_stat_chip("", "", Color.from_string(hexes[i], DS.INK_3)))
	for c in _origin_spec_flow.get_children():
		_retire(c)
	_origin_spec_flow.add_child(DS.make_stat_chip("Finish", String(u.get("shader_variant", "ceramic")).replace("_", " ").capitalize()))
	_origin_spec_flow.add_child(DS.make_stat_chip("Pattern", String(u.get("pattern_kind", "solid")).capitalize()))
	_origin_spec_flow.add_child(DS.make_stat_chip("Height", "%.2f m" % float(morph.get("height_m", 0.90))))
	_origin_spec_flow.add_child(DS.make_stat_chip("Build", String(tax.get("rig_archetype", "biped")).replace("_", " ").capitalize()))
	var dna: Dictionary = enrichment.get("object_to_anatomy_mapping", {})
	var mod_parts: Dictionary = morph.get("modular_parts", {})
	_origin_note_lbl.text = _condense_to_pokedex_note(String(dna.get("torso_shell", "")), UIKit.humanize_slug(String(mod_parts.get("back_shell", "vessel"))), 260)


func _refresh_moves_from_blueprint(bp: Dictionary, select_constellation_idx: int = -1) -> void:
	var abls: Array = bp.get("abilities", [])
	var slot_tags := ["Basic", "Skill 1", "Skill 2", "Signature"]
	for i in range(4):
		if i >= _move_rows.size():
			break
		var ab: Dictionary = abls[i] if i < abls.size() else {}
		var ab_name: String = String(ab.get("display_name", slot_tags[i]))
		var ab_id: String = String(ab.get("ability_id", ""))
		var tags: Array = ab.get("channel_tags", ["Kinetic"])
		var pch: String = String(tags[0]) if not tags.is_empty() else "Kinetic"
		_move_rows[i].configure_move(i, slot_tags[i], ab_name, pch, _mat_palette, i == _selected_move_slot, ab_id.begins_with("abl_evo_"))

	if _stat_radar != null:
		var budget: Dictionary = bp.get("combat_budget", {})
		_stat_radar.set_data(budget.get("stats", {}), _mat_palette, int(budget.get("total_pts", 0)))
	if _affinities != null:
		_affinities.set_data(UIKit.compute_channel_affinities(bp), _mat_palette, 3)

	if _constellation != null:
		var target_idx: int = select_constellation_idx if select_constellation_idx >= 0 else clampi(_selected_move_slot, 0, 3)
		_suppress_move_preview_fx = true
		_constellation.set_blueprint(bp, target_idx)
		for k in range(_sidegrade_rows.size()):
			var nd: Dictionary = _constellation.get_node_info(4 + k)
			var state: String = "Attuned" if bool(nd.get("equipped", false)) else ("Free" if bool(nd.get("unlocked", false)) else "%d XP" % int(nd.get("xp_cost", 100)))
			var tag: String = "For %s · %s" % [String(nd.get("target_slot_label", "Skill 1")).capitalize(), state]
			_sidegrade_rows[k].configure_move(4 + k, tag, String(nd.get("name", "Evolution")), String(nd.get("channel", "Thermal")), _mat_palette, false)
		_suppress_move_preview_fx = false


func _on_move_row_clicked(slot_idx: int) -> void:
	_selected_move_slot = slot_idx
	trigger_studio_move_preview(slot_idx)
	var abls: Array = _active_bp.get("abilities", [])
	if slot_idx < abls.size():
		_update_move_detail_footer({"kind": "ability", "locked": false, "ability": abls[slot_idx]})


func _on_sidegrade_row_clicked(node_idx: int) -> void:
	set_moves_view_mode(true)
	if _constellation != null and node_idx < _constellation.get_node_count():
		_constellation.select_node(node_idx, false)


func _on_constellation_node_selected(node_info: Dictionary) -> void:
	_update_move_detail_footer(node_info)
	if _suppress_move_preview_fx:
		return
	if String(node_info.get("kind", "ability")) == "ability" and not bool(node_info.get("locked", false)):
		var idx: int = int(node_info.get("index", 1))
		if idx >= 0 and idx < 4:
			trigger_studio_move_preview(idx)


func _on_constellation_sidegrade_attune_requested(_species_id: String, sidegrade_id: String, cost_xp: int) -> void:
	if _progression_store == null or _active_bp.is_empty():
		_show_action_toast("Evolution unavailable", 2.4)
		return
	var keep_node_idx: int = int(_constellation.get_selected_node().get("index", 4)) if _constellation != null else 4
	var res: Dictionary = _progression_store.attune_sidegrade(_active_bp, sidegrade_id, cost_xp)
	if not bool(res.get("ok", false)):
		var reason: String = String(res.get("reason", "ATTUNE_FAILED"))
		if reason == "INSUFFICIENT_XP":
			_show_action_toast(
				"Need %d XP to attune, have %d. Win duels or land S-rank combos." % [
					int(res.get("xp_needed", cost_xp)),
					int(res.get("xp_remaining", 0)),
				],
				3.2
			)
		else:
			_show_action_toast("Attunement unavailable: %s" % reason.to_lower().replace("_", " "), 2.4)
		return

	var updated_bp: Dictionary = res["blueprint"]
	var ab_name: String = String(res.get("ability_name", "Evolution"))
	var slot_key: String = String(res.get("slot", "core_1"))
	var slot_lbl: String = "SIGNATURE" if slot_key == "signature" else ("SKILL 2" if slot_key == "core_2" else ("BASIC" if slot_key == "basic" else "SKILL 1"))
	var slot_idx: int = 3 if slot_key == "signature" else (2 if slot_key == "core_2" else (0 if slot_key == "basic" else 1))

	_active_bp = updated_bp
	if _active_index >= 0 and _active_index < _blueprints.size():
		_blueprints[_active_index] = updated_bp
	_selected_move_slot = slot_idx

	_refresh_moves_from_blueprint(_active_bp, keep_node_idx)
	var primary_ch: String = _primary_channel_for_slot(slot_idx)
	play_studio_metamorphosis_celebration(ab_name, primary_ch, slot_lbl)
	specimen_evolved.emit(_active_index, updated_bp, ab_name)


func _on_constellation_sidegrade_revert_requested(_species_id: String, slot: String) -> void:
	if _progression_store == null or _active_bp.is_empty():
		return
	var keep_node_idx: int = int(_constellation.get_selected_node().get("index", 4)) if _constellation != null else 4
	var res: Dictionary = _progression_store.revert_slot_to_default(_active_bp, slot)
	if not bool(res.get("ok", false)):
		return
	var updated_bp: Dictionary = res["blueprint"]
	var ab_name: String = String(res.get("ability_name", "Base Move"))
	var slot_idx: int = 3 if slot == "signature" else (2 if slot == "core_2" else (0 if slot == "basic" else 1))
	_active_bp = updated_bp
	if _active_index >= 0 and _active_index < _blueprints.size():
		_blueprints[_active_index] = updated_bp
	_selected_move_slot = slot_idx
	_refresh_moves_from_blueprint(_active_bp, keep_node_idx)
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.clear_studio_showcase_freeze()
		_studio_driver.trigger_studio_showcase("pet", DS.SEM_ALLY.lerp(DS.INK, 0.3))
	_show_action_toast("Restored base move · %s · free swap" % ab_name, 2.4)
	specimen_evolved.emit(_active_index, updated_bp, ab_name)


func _update_move_detail_footer(node_info: Dictionary) -> void:
	if String(node_info.get("kind", "")) == "evolution" or bool(node_info.get("locked", false)):
		var evo_name: String = String(node_info.get("name", "Evolution"))
		var pts: int = int(node_info.get("cost_pts", 0))
		var is_attuned: bool = bool(node_info.get("equipped", false))
		var is_unlocked: bool = bool(node_info.get("unlocked", false))
		var xp_cost: int = int(node_info.get("xp_cost", 100))
		var status_lbl: String = "Attuned" if is_attuned else ("Free swap" if is_unlocked else ("%d XP" % xp_cost))
		_move_detail_title.text = "%s · %s" % [evo_name, status_lbl]
		_move_detail_pts.set_value("%d pts" % pts if pts > 0 else "-")

		var raw_chain: Variant = node_info.get("reaction_chain", [])
		var chain_steps: Array[Dictionary] = []
		if typeof(raw_chain) == TYPE_ARRAY and not (raw_chain as Array).is_empty():
			for st in raw_chain:
				if typeof(st) == TYPE_DICTIONARY:
					chain_steps.append(st)
		elif typeof(node_info.get("ability", null)) == TYPE_DICTIONARY and not (node_info["ability"] as Dictionary).is_empty():
			chain_steps = UIKit.describe_ability_reaction_chain(node_info["ability"])
		else:
			chain_steps = [
				{"label": "City process", "channel": "Kinetic"},
				{"label": "Evolve", "channel": "Optical"},
				{"label": evo_name.left(12), "channel": "Thermal"},
			]
		_move_detail_flow.set_chain(chain_steps)

		var eff_txt: String = String(node_info.get("effect", ""))
		var req_txt: String = String(node_info.get("requirement", ""))
		var body_txt: String = eff_txt if not eff_txt.is_empty() else req_txt
		_move_detail_flavor.text = _condense_to_pokedex_note(body_txt, req_txt)
		return

	var ab: Dictionary = node_info.get("ability", {})
	var ab_id: String = String(ab.get("ability_id", ""))
	var pts: int = int(ab.get("budget_audit", {}).get("computed_cost_pts", 110))
	var evo_suffix: String = " · Evolved" if ab_id.begins_with("abl_evo_") else ""
	_move_detail_title.text = "%s%s" % [String(ab.get("display_name", "Ability")), evo_suffix]
	_move_detail_pts.set_value("%d pts" % pts)
	_move_detail_flow.set_chain(UIKit.describe_ability_reaction_chain(ab))

	var species_id: String = String(_active_bp.get("species_id", ""))
	var enr: Dictionary = UIKit.get_species_enrichment(species_id, _active_bp)
	var flavors: Dictionary = enr.get("ability_flavor", {})
	var flav: String = String(flavors.get(ab_id, ""))
	if flav.is_empty():
		flav = UIKit.describe_ability_world_reactions(ab).capitalize() + "."
	_move_detail_flavor.text = _condense_to_pokedex_note(flav, flav)


func _rebuild_discovery_index() -> void:
	if _index_list == null:
		return
	for c in _index_list.get_children():
		_retire(c)

	var entries: Array[Dictionary] = []
	var seen_keys: Dictionary = {}
	for i in range(_blueprints.size()):
		var bp: Dictionary = _blueprints[i]
		var key := String(bp.get("specimen_id", bp.get("species_id", "bp_%d" % i)))
		seen_keys[key] = i
		entries.append({"bp": bp, "bp_index": i})

	var discovered := UIKit.load_discovered_species()
	for dbp in discovered:
		var key := String(dbp.get("specimen_id", dbp.get("species_id", "")))
		if key.is_empty() or seen_keys.has(key):
			continue
		seen_keys[key] = -1
		entries.append({"bp": dbp, "bp_index": -1})

	if _index_count_lbl != null:
		_index_count_lbl.text = "%d" % entries.size()

	var is_hl: bool = OS.has_feature("headless") or DisplayServer.get_name().to_lower() == "headless"
	for entry in entries:
		var bp: Dictionary = entry["bp"]
		var bp_idx: int = int(entry["bp_index"])
		var row := DS.DSListRow.new()
		row.configure_row(DS.SIGNAL, DS.ROW_H_TALL)
		row.name = "DexRow_%s" % String(bp.get("display_name", "Species")).validate_node_name()
		row.set_selected(bp_idx == _active_index and bp_idx >= 0)
		var captured_bp := bp
		var captured_idx := bp_idx
		row.pressed.connect(func():
			if captured_idx >= 0:
				show_specimen(captured_idx, true)
				specimen_selected.emit(captured_idx)
			else:
				_blueprints.append(captured_bp)
				var new_i: int = _blueprints.size() - 1
				show_specimen(new_i, true)
				discovered_specimen_activated.emit(captured_bp)
				specimen_selected.emit(new_i)
		)

		var thumb := TextureRect.new()
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb.custom_minimum_size = Vector2(36.0, 36.0)
		thumb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		thumb.texture = null if is_hl else PortraitRendererCls.get_portrait_texture(bp, 96)
		row.hbox.add_child(thumb)

		var text_v := DS.make_col(0)
		text_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		text_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.hbox.add_child(text_v)
		text_v.add_child(DS.make_label(String(bp.get("display_name", "Species")), DS.Type.LABEL, DS.INK))
		var sub_l := DS.make_label(_origin_noun(bp), DS.Type.CAPTION, DS.INK_3)
		sub_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text_v.add_child(sub_l)

		var right_v := DS.make_col(0)
		right_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		right_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.hbox.add_child(right_v)
		var rar_meta: Dictionary = ProgressionStoreCls.get_rarity_meta(ProgressionStoreCls.get_blueprint_rarity_tier(bp))
		var rar_l := DS.make_label(String(rar_meta.get("label", "COMMON")), DS.Type.CAPTION, DS.INK_3)
		rar_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		right_v.add_child(rar_l)
		var disc_kind: String = String(UIKit.detect_discovery_badge(bp).get("kind", "canonical"))
		if disc_kind == "pioneer" or disc_kind == "variant":
			var disc_l := DS.make_label("Pioneer" if disc_kind == "pioneer" else "Variant", DS.Type.CAPTION, DS.INK_2)
			disc_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			right_v.add_child(disc_l)

		_index_list.add_child(row)


static func _retire(c: Node) -> void:
	## Hide and free at frame end without detaching, so a teardown in the same frame frees it too.
	if c is CanvasItem:
		(c as CanvasItem).visible = false
	c.queue_free()


func get_dex_rows() -> Array[Control]:
	var out: Array[Control] = []
	if _index_list != null:
		for c in _index_list.get_children():
			if not c.is_queued_for_deletion():
				out.append(c as Control)
	return out


func _on_studio_stage_evolve_requested(bp: Dictionary) -> void:
	if _progression_store == null or bp.is_empty():
		return
	var res: Dictionary = _progression_store.evolve_species_stage(bp)
	if not bool(res.get("ok", false)):
		_show_action_toast("Need %d more XP to evolve" % maxi(0, int(res.get("xp_needed", 0)) - int(res.get("available_xp", 0))), 2.2)
		return
	var updated_bp: Dictionary = res["blueprint"] as Dictionary
	var new_stage: int = int(res["new_stage"])
	var stage_title: String = String(res["stage_title"])
	var sid: String = String(res["species_id"])
	PortraitRendererCls.invalidate_species_portrait(sid)
	if _active_index >= 0 and _active_index < _blueprints.size():
		_blueprints[_active_index] = updated_bp
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.apply_evolution_stage_visuals(new_stage, updated_bp)
	_populate_editorial_column(updated_bp)
	play_studio_metamorphosis_celebration("Stage %s · %s" % [String(res["stage_roman"]), stage_title.capitalize()], _primary_channel_for_slot(3), "Evolved")
	specimen_stage_evolved.emit(_active_index, updated_bp, new_stage, stage_title)


# =============================================================================
# Stage input and per-frame turntable
# =============================================================================
func _on_stage_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_orbit_dragging = true
				_drag_moved = 0.0
				_spin_velocity_accum = 0.0
				_orbit_auto_drift = false
			else:
				var was_click: bool = _orbit_dragging and _drag_moved < 6.5
				_orbit_dragging = false
				if was_click:
					_trigger_stage_pet()
			accept_event()
	elif event is InputEventMouseMotion and _orbit_dragging:
		var mm := event as InputEventMouseMotion
		_drag_moved += mm.relative.length()
		var dyaw: float = -mm.relative.x * 0.0085
		_orbit_yaw += dyaw
		_orbit_pitch = clampf(_orbit_pitch - mm.relative.y * 0.006, -0.58, 0.24)
		_spin_velocity_accum += absf(dyaw)
		if _spin_velocity_accum > 3.6 and _dizzy_cooldown <= 0.0:
			_spin_velocity_accum = 0.0
			_dizzy_cooldown = 2.0
			if _studio_driver != null and is_instance_valid(_studio_driver):
				_studio_driver.trigger_studio_showcase("spin_dizzy", _joy_tint())
			var c_name: String = String(_active_bp.get("display_name", "Scanmon"))
			_show_action_toast("%s · Whoa, dizzy spin" % c_name, 1.6)
		_sync_studio_camera()
		accept_event()


func _trigger_stage_pet() -> void:
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.clear_studio_showcase_freeze()
		_studio_driver.trigger_studio_showcase("pet", _joy_tint())
	if _studio_vfx != null:
		_studio_vfx.play_fx("Kinetic", "pet", _creature_height_m())
	var c_name: String = String(_active_bp.get("display_name", "Scanmon"))
	var quirk: String = String(_active_bp.get("personal_identity", {}).get("origin_quirk", "Happy bounce!"))
	_show_action_toast("%s · %s" % [c_name, quirk], 2.4)
	specimen_petted.emit(c_name, quirk)
	studio_preview_action_triggered.emit("pet", "Kinetic", _active_bp)


func _sync_studio_camera() -> void:
	if _turntable_pivot != null:
		var shake_x: float = sin(Time.get_ticks_msec() * 0.045) * _cam_trauma * 0.045
		var shake_y: float = cos(Time.get_ticks_msec() * 0.052) * _cam_trauma * 0.035
		_turntable_pivot.rotation = Vector3(_orbit_pitch + shake_y, _orbit_yaw + shake_x, 0.0)
	if _studio_camera != null:
		_studio_camera.position = Vector3(0.0, 0.0, maxf(1.85, _orbit_base_dist * _anatomy_pull - _cam_zoom_punch))


func _process(delta: float) -> void:
	if not visible:
		return
	var cam_dirty := false
	if _orbit_auto_drift and not _orbit_dragging:
		# Gentle sway around the front three-quarter view: the face never turns away.
		_orbit_sway_t += delta
		_orbit_yaw = ORBIT_HOME_YAW + sin(_orbit_sway_t * 0.32) * ORBIT_SWAY
		cam_dirty = true
	if _cam_trauma > 0.001:
		_cam_trauma = maxf(0.0, _cam_trauma - delta * 1.8)
		cam_dirty = true
	if absf(_cam_zoom_punch) > 0.001:
		_cam_zoom_punch = lerpf(_cam_zoom_punch, 0.0, clampf(delta * 6.5, 0.0, 1.0))
		cam_dirty = true
	if cam_dirty:
		_sync_studio_camera()

	if _dizzy_cooldown > 0.0:
		_dizzy_cooldown = maxf(0.0, _dizzy_cooldown - delta)
	if _spin_velocity_accum > 0.0:
		_spin_velocity_accum = maxf(0.0, _spin_velocity_accum - delta * 2.4)

	if _action_toast_timer > 0.0:
		_action_toast_timer = maxf(0.0, _action_toast_timer - delta)
		if _action_toast_timer <= 0.0 and _action_toast_panel != null:
			_action_toast_panel.visible = false
	if _metamorphosis_rim_timer > 0.0:
		_metamorphosis_rim_timer = maxf(0.0, _metamorphosis_rim_timer - delta)
		if _studio_driver != null and is_instance_valid(_studio_driver) and _studio_driver.body_material != null:
			var u: float = clampf(1.0 - (_metamorphosis_rim_timer / maxf(_metamorphosis_rim_duration, 0.01)), 0.0, 1.0)
			var pulse_w: float = sin(u * PI) * (1.0 - u * 0.25) if _metamorphosis_rim_timer > 0.0 else 0.0
			_studio_driver.body_material.set_shader_parameter("rim_strength", clampf(_metamorphosis_base_rim + pulse_w * 0.55, 0.0, 1.0))
	if _anatomy_enabled:
		# Anchors follow the idle animation at 10 Hz; camera moves refresh at once.
		_anatomy_refresh_t -= delta
		if cam_dirty or _anatomy_refresh_t <= 0.0:
			_anatomy_refresh_t = CALLOUT_REFRESH_S
			# A creature that grows after mounting (spawn pop, stage visuals) only ever pulls back.
			_fit_anatomy_camera(false)
			_refresh_anatomy_projections()


# =============================================================================
# Geometry queries (used by the layout, the anatomy callouts and the tests)
# =============================================================================
func get_chrome_rects() -> Dictionary:
	## Global rects of the visible stage chrome and the docked panel.
	var out: Dictionary = {}
	for pair in [["header", _header_plate], ["anatomy_toggle", _btn_anatomy_toggle], ["dock", _dock_plate], ["toast", _action_toast_panel], ["panel", _right_drawer_panel]]:
		var c: Control = pair[1]
		if c != null and c.is_visible_in_tree():
			out[String(pair[0])] = c.get_global_rect()
	return out


func get_creature_screen_rect() -> Rect2:
	## Projected global bounding box of the creature on the stage (empty when none is mounted).
	if _studio_driver == null or not is_instance_valid(_studio_driver) or _studio_camera == null or _sub_container == null:
		return Rect2()
	var stage_sz: Vector2 = _sub_container.size
	var vp_sz: Vector2 = Vector2(_sub_viewport.size)
	if vp_sz.x < 1.0 or vp_sz.y < 1.0:
		return Rect2()
	var k := Vector2(stage_sz.x / vp_sz.x, stage_sz.y / vp_sz.y)
	var out := Rect2()
	var first := true
	# Each visible mesh's own oriented box (tighter than one world AABB around the whole rig).
	var stack: Array[Node] = [_studio_driver]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Node3D and not (cur as Node3D).visible:
			continue
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null and not mi.name.to_lower().contains("shadow"):
				var lb: AABB = mi.mesh.get_aabb()
				if lb.size.length_squared() > 0.00001:
					for i in range(8):
						var corner: Vector3 = mi.global_transform * lb.get_endpoint(i)
						if _studio_camera.is_position_behind(corner):
							continue
						var sp: Vector2 = _studio_camera.unproject_position(corner) * k + _sub_container.global_position
						if first:
							out = Rect2(sp, Vector2.ZERO)
							first = false
						else:
							out = out.expand(sp)
		for ch in cur.get_children():
			stack.append(ch)
	return out


func get_anatomy_callouts() -> Array[Dictionary]:
	## Each callout in global coordinates: plate rect, anchor, knee and the plate edge the leader meets.
	var out: Array[Dictionary] = []
	if _anatomy_overlay == null:
		return out
	var o: Vector2 = _anatomy_overlay.global_position
	for item in _anatomy_overlay.callouts:
		var r: Rect2 = item["rect"]
		var edge := Vector2(r.position.x if bool(item["on_right"]) else r.end.x, r.get_center().y)
		out.append({"rect": Rect2(r.position + o, r.size), "anchor": (item["anchor"] as Vector2) + o, "knee": (item["knee"] as Vector2) + o, "edge": edge + o})
	return out


func _callout_w() -> float:
	var stage_w: float = _left_stage.size.x if _left_stage != null else size.x
	return CALLOUT_W_WIDE if stage_w >= CALLOUT_WIDE_STAGE else CALLOUT_W


func _callout_band() -> Vector2:
	## Stage-local x range left free between the two callout columns.
	var stage_w: float = _left_stage.size.x if _left_stage != null else size.x
	var inset: float = float(DS.MARGIN) + _callout_w() + float(DS.SPACE_LG)
	return Vector2(inset, stage_w - inset)


func _fit_anatomy_camera(from_normal: bool = true) -> void:
	## Pull the camera back until the creature, framed on the stage middle, fits the band between
	## the callout columns. Starts from the normal framing so a small creature is not left far away.
	if _studio_driver == null or not is_instance_valid(_studio_driver) or _left_stage == null:
		return
	var band: Vector2 = _callout_band()
	var band_w: float = maxf(80.0, band.y - band.x)
	var mid: float = (band.x + band.y) * 0.5
	var origin_x: float = _left_stage.global_position.x
	if from_normal:
		_anatomy_pull = 1.0
		_sync_studio_camera()
	for _pass in range(4):
		var cr: Rect2 = get_creature_screen_rect()
		if cr.size.x < 1.0:
			return
		var need_w: float = 2.0 * maxf(mid - (cr.position.x - origin_x), cr.end.x - origin_x - mid)
		if need_w <= band_w:
			return
		_anatomy_pull = clampf(_anatomy_pull * need_w / (band_w * 0.97), 1.0, 2.2)
		_sync_studio_camera()


func _get_bone_world_pos(bone_names: Array[String], fallback: Vector3) -> Vector3:
	if _studio_skeleton != null and is_instance_valid(_studio_skeleton):
		for bn in bone_names:
			var idx: int = _studio_skeleton.find_bone(bn)
			if idx >= 0:
				return _studio_skeleton.global_transform * _studio_skeleton.get_bone_global_pose(idx).origin
	return fallback


static func _compute_subtree_world_aabb(node: Node) -> Dictionary:
	## Live world-space AABB of all visible non-shadow MeshInstance3D nodes under `node`.
	var has_box: bool = false
	var combined := AABB()
	if node == null or not is_instance_valid(node):
		return {"valid": false, "aabb": combined}
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Node3D and not (cur as Node3D).visible:
			continue
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null and not mi.name.to_lower().contains("shadow"):
				var local_b := mi.mesh.get_aabb()
				if local_b.size.length_squared() > 0.00001:
					var wb := mi.global_transform * local_b
					if not has_box:
						combined = wb
						has_box = true
					else:
						combined = combined.merge(wb)
		for ch in cur.get_children():
			stack.append(ch)
	return {"valid": has_box, "aabb": combined}


func _precompute_handle_anchor(drv: RigDriver) -> void:
	## Inspects `HeroObjectBodyMesh` once on mount to find a protruding side handle or spout in the
	## body node's local space, so the callout lands on the real handle as the turntable sways.
	if drv == null or not is_instance_valid(drv) or drv.body_mode != "object_chassis":
		return
	var chassis := drv.object_chassis_node
	if chassis == null or not is_instance_valid(chassis):
		return
	var body_node := chassis.get_node_or_null("HeroObjectBodyMesh") as Node3D
	if body_node == null:
		return

	var meshes: Array[MeshInstance3D] = []
	var st: Array[Node] = [body_node]
	while not st.is_empty():
		var cur: Node = st.pop_back()
		if cur is Node3D and not (cur as Node3D).visible:
			continue
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
			meshes.append(cur as MeshInstance3D)
		for ch in cur.get_children():
			st.append(ch)
	if meshes.is_empty():
		return

	var body_inv := body_node.global_transform.affine_inverse()
	var pts: Array[Vector3] = []
	var min_v := Vector3(1e9, 1e9, 1e9)
	var max_v := Vector3(-1e9, -1e9, -1e9)
	for mi in meshes:
		var rel_xf := body_inv * mi.global_transform
		var mesh := mi.mesh
		for si in range(mesh.get_surface_count()):
			var arrs := mesh.surface_get_arrays(si)
			if arrs.is_empty():
				continue
			var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
			var step_i: int = maxi(1, int(verts.size() / 450))
			var vi: int = 0
			while vi < verts.size():
				var lp := rel_xf * verts[vi]
				pts.append(lp)
				min_v = min_v.min(lp)
				max_v = max_v.max(lp)
				vi += step_i
	if pts.size() < 12:
		return

	var center := (min_v + max_v) * 0.5
	var y_span := maxf(max_v.y - min_v.y, 0.01)
	var y_lo := min_v.y + y_span * 0.16
	var y_hi := max_v.y - y_span * 0.16
	var mid_radii: Array[float] = []
	var max_r: float = 0.0
	var max_pt := center
	for p in pts:
		if p.y < y_lo or p.y > y_hi:
			continue
		var r := Vector2(p.x - center.x, p.z - center.z).length()
		mid_radii.append(r)
		if r > max_r:
			max_r = r
			max_pt = p
	if mid_radii.size() < 8:
		return
	mid_radii.sort()
	var median_r: float = mid_radii[int(mid_radii.size() * 0.5)]
	# Require a clear lateral protrusion (mug handle, kettle spout) beyond the median hull.
	if max_r <= median_r * 1.16:
		return
	var dir_xz := Vector2(max_pt.x - center.x, max_pt.z - center.z).normalized()
	var sum_p := Vector3.ZERO
	var cnt: int = 0
	for p in pts:
		if p.y < y_lo or p.y > y_hi:
			continue
		var rel_xz := Vector2(p.x - center.x, p.z - center.z)
		var r := rel_xz.length()
		if r >= max_r * 0.84 and rel_xz.normalized().dot(dir_xz) > 0.72:
			sum_p += p
			cnt += 1
	if cnt > 0:
		_cached_handle_node = body_node
		_cached_handle_local_pos = sum_p / float(cnt)
		_cached_handle_valid = true


func _collect_visible_limb_anchors(drv: RigDriver, cam_pos: Vector3) -> Dictionary:
	if drv == null or not is_instance_valid(drv):
		return {"valid": false, "pos": Vector3.ZERO}
	var limb_prefixes := ["Attach_PotFoot_", "Attach_MechFoot_", "Attach_TruckLeg_", "Attach_CordLeg_", "Attach_CordArm_"]
	var best_pos := Vector3.ZERO
	var best_dist: float = 1e9
	var found := false
	var stack: Array[Node] = [drv]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		var nm: String = cur.name
		var is_limb := false
		for pref in limb_prefixes:
			if nm.begins_with(pref):
				is_limb = true
				break
		if is_limb:
			var res := _compute_subtree_world_aabb(cur)
			if bool(res["valid"]):
				var c := (res["aabb"] as AABB).get_center()
				var d := c.distance_to(cam_pos)
				if d < best_dist:
					best_dist = d
					best_pos = c
					found = true
			continue
		for ch in cur.get_children():
			stack.append(ch)
	return {"valid": found, "pos": best_pos}


func _collect_anatomy_world_defs() -> Array[Dictionary]:
	var raw_defs: Array[Dictionary] = []
	var species_id: String = String(_active_bp.get("species_id", _active_bp.get("display_name", ""))).strip_edges().to_lower()
	var tax: Dictionary = _active_bp.get("taxonomy", {})
	var arch: String = Assembler.resolve_m1_rig(String(tax.get("rig_archetype", "biped_hopper")))
	var sc: float = _studio_driver.uniform_scale
	var cam_pos: Vector3 = _studio_camera.global_position
	var cam_right: Vector3 = _studio_camera.global_basis.x
	var is_quad: bool = (arch == "quadruped")

	if _studio_driver.body_mode == "object_chassis":
		# Object-chassis creatures: anchor on the real crest, face, body, handle or orbit, and feet.
		var chassis := _studio_driver.object_chassis_node
		var body_node: Node3D = chassis.get_node_or_null("HeroObjectBodyMesh") as Node3D if chassis != null else null
		var crest_node: Node = _studio_driver.find_child("ObjectChassisCrest", true, false)
		if crest_node == null:
			crest_node = _studio_driver.find_child("Attach_HeadCrest", true, false)
		var face_node: Node3D = _studio_driver.object_face_node
		var orbit_node: Node3D = _studio_driver.orbit_parts_root

		var crest_box := _compute_subtree_world_aabb(crest_node)
		if bool(crest_box["valid"]):
			var ca := crest_box["aabb"] as AABB
			var crest_pt := Vector3(ca.get_center().x, ca.position.y + ca.size.y * 0.58, ca.get_center().z)
			var c_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "crest")
			raw_defs.append({"world": crest_pt, "title": c_copy["title"], "sub": c_copy["sub"]})

		var face_box := _compute_subtree_world_aabb(face_node)
		if bool(face_box["valid"]):
			var fa := face_box["aabb"] as AABB
			var to_cam := (cam_pos - fa.get_center()).normalized()
			var eyes_pt := fa.get_center() + to_cam * minf(fa.size.length() * 0.14, 0.04)
			var e_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "eyes")
			raw_defs.append({"world": eyes_pt, "title": e_copy["title"], "sub": e_copy["sub"]})

		var handle_world := Vector3.ZERO
		var has_handle := false
		if _cached_handle_valid and _cached_handle_node != null and is_instance_valid(_cached_handle_node):
			handle_world = _cached_handle_node.global_transform * _cached_handle_local_pos
			has_handle = true

		var body_box := _compute_subtree_world_aabb(body_node)
		if bool(body_box["valid"]):
			var ba := body_box["aabb"] as AABB
			var bc := ba.get_center()
			var side_shift := Vector3.ZERO
			if has_handle:
				var away := Vector3(bc.x - handle_world.x, 0.0, bc.z - handle_world.z)
				if away.length_squared() > 0.0001:
					side_shift = away.normalized() * (ba.size.x * 0.24)
			else:
				side_shift = -cam_right * (ba.size.x * 0.22)
			var body_pt := Vector3(bc.x, ba.position.y + ba.size.y * 0.44, bc.z) + side_shift
			var b_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "body")
			raw_defs.append({"world": body_pt, "title": b_copy["title"], "sub": b_copy["sub"]})

		if has_handle:
			var h_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "handle")
			raw_defs.append({"world": handle_world, "title": h_copy["title"], "sub": h_copy["sub"]})
		elif orbit_node != null and is_instance_valid(orbit_node):
			var orbit_box := _compute_subtree_world_aabb(orbit_node)
			if bool(orbit_box["valid"]):
				var oa := orbit_box["aabb"] as AABB
				var o_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "orbit")
				raw_defs.append({"world": oa.get_center(), "title": o_copy["title"], "sub": o_copy["sub"]})

		var limb_res := _collect_visible_limb_anchors(_studio_driver, cam_pos)
		if bool(limb_res["valid"]):
			var l_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "feet")
			raw_defs.append({"world": limb_res["pos"] as Vector3, "title": l_copy["title"], "sub": l_copy["sub"]})
	else:
		# Host-rig creatures: anchored to visible attachment AABBs, then bones as a fallback.
		var crest_node_h := _studio_driver.find_child("Attach_HeadCrest", true, false)
		var crest_box_h := _compute_subtree_world_aabb(crest_node_h)
		var crest_pt: Vector3 = (crest_box_h["aabb"] as AABB).get_center() if bool(crest_box_h["valid"]) else (_get_bone_world_pos(["Socket_Head_Crest", "Head"], Vector3(0.0, 0.88, 0.0) * sc) + Vector3(0.0, (0.08 if is_quad else 0.05) * sc, 0.0))

		var eye_l_pt: Vector3 = _get_bone_world_pos(["Eye_L"], Vector3(0.11, 0.78, 0.35) * sc)
		var eye_r_pt: Vector3 = _get_bone_world_pos(["Eye_R"], Vector3(-0.11, 0.78, 0.35) * sc)
		var eyes_pt: Vector3 = (eye_l_pt if eye_l_pt.distance_to(cam_pos) <= eye_r_pt.distance_to(cam_pos) else eye_r_pt).lerp((eye_l_pt + eye_r_pt) * 0.5, 0.14)

		var shell_node_h := _studio_driver.find_child("Attach_TorsoShell", true, false)
		if shell_node_h == null:
			shell_node_h = _studio_driver.find_child("Attach_BackShell", true, false)
		var shell_box_h := _compute_subtree_world_aabb(shell_node_h)
		var shell_pt: Vector3 = (shell_box_h["aabb"] as AABB).get_center() if bool(shell_box_h["valid"]) else _get_bone_world_pos(["Socket_Back_Shell", "Chest"], Vector3(0.0, 0.56, 0.0) * sc)

		var tail_node_h := _studio_driver.find_child("Attach_TailTip", true, false)
		var tail_box_h := _compute_subtree_world_aabb(tail_node_h)
		var tail_pt: Vector3 = (tail_box_h["aabb"] as AABB).get_center() if bool(tail_box_h["valid"]) else _get_bone_world_pos(["Socket_Tail_Tip", "Tail_02", "Tail_03"], Vector3(0.0, 0.52, -0.42) * sc)

		var limb_candidates: Array[String] = ["Leg_L_Lower", "Leg_R_Lower", "Arm_L_Lower"]
		if is_quad:
			limb_candidates = ["Leg_FL_Lower", "Leg_FR_Lower"]
		var limb_pt: Vector3 = _get_bone_world_pos(limb_candidates, Vector3(0.16, 0.18, 0.16) * sc)
		if _studio_skeleton != null and is_instance_valid(_studio_skeleton):
			var best_d: float = 1e9
			for bn in limb_candidates:
				var b_idx: int = _studio_skeleton.find_bone(bn)
				if b_idx >= 0:
					var wp: Vector3 = _studio_skeleton.global_transform * _studio_skeleton.get_bone_global_pose(b_idx).origin
					var d: float = wp.distance_to(cam_pos)
					if d < best_d:
						best_d = d
						limb_pt = wp

		for pair_k in [["crest", crest_pt], ["eyes", eyes_pt], ["body", shell_pt], ["tail", tail_pt], ["feet", limb_pt]]:
			var copy_d := UIKit.get_clean_anatomy_callout(species_id, _active_bp, String(pair_k[0]))
			var anchor_w: Vector3 = pair_k[1]
			raw_defs.append({"world": anchor_w, "title": copy_d.get("title", ""), "sub": copy_d.get("sub", "")})
	return raw_defs


func _refresh_anatomy_projections() -> void:
	if _anatomy_overlay == null or _studio_camera == null or _studio_driver == null or _sub_container == null:
		return
	if not is_instance_valid(_studio_driver):
		return
	var stage_sz: Vector2 = _sub_container.size
	var vp_sz: Vector2 = Vector2(_sub_viewport.size)
	if stage_sz.x < 40.0 or vp_sz.x < 10.0:
		return
	var scale_to_stage := Vector2(stage_sz.x / vp_sz.x, stage_sz.y / vp_sz.y)

	var projected: Array[Dictionary] = []
	for d in _collect_anatomy_world_defs():
		var wp: Vector3 = d["world"]
		if _studio_camera.is_position_behind(wp):
			continue
		projected.append({"anchor": _studio_camera.unproject_position(wp) * scale_to_stage, "title": d["title"], "sub": d["sub"]})
	_anatomy_overlay.callouts = _layout_callouts(projected, stage_sz)
	_anatomy_overlay.queue_redraw()


static func _wrap_lines(text: String, role: int, max_w: float, max_lines: int = 2) -> PackedStringArray:
	## Greedy word wrap into at most max_lines; the last line ends in an ellipsis if text remains.
	var out := PackedStringArray()
	var words := text.strip_edges().split(" ", false)
	var line: String = ""
	var wi: int = 0
	while wi < words.size():
		var trial: String = words[wi] if line.is_empty() else line + " " + words[wi]
		if line.is_empty() or DS.text_size(trial, role).x <= max_w:
			line = trial
			wi += 1
			continue
		out.append(line)
		line = ""
		if out.size() == max_lines:
			break
	if not line.is_empty() and out.size() < max_lines:
		out.append(line)
	elif wi < words.size() and not out.is_empty():
		var last: String = out[out.size() - 1]
		while last.length() > 1 and DS.text_size(last + "…", role).x > max_w:
			last = last.left(last.length() - 1)
		out[out.size() - 1] = last.strip_edges() + "…"
	return out


func _callout_column_bounds(on_right: bool, stage_sz: Vector2) -> Vector2:
	## Stage-local y range a callout column may use: under the header (left) or the anatomy toggle
	## (right), above the toast and dock.
	var gap: float = float(DS.SPACE_LG)
	var origin: Vector2 = _left_stage.global_position if _left_stage != null else Vector2.ZERO
	var y_min: float = float(DS.MARGIN) + 120.0
	var y_max: float = stage_sz.y - float(DS.MARGIN) - 60.0
	var top_ctrl: Control = _btn_anatomy_toggle if on_right else _header_plate
	if top_ctrl != null and top_ctrl.is_visible_in_tree():
		y_min = top_ctrl.get_global_rect().end.y - origin.y + gap
	if _dock_plate != null and _dock_plate.is_visible_in_tree():
		y_max = _dock_plate.get_global_rect().position.y - origin.y - gap
	return Vector2(y_min, y_max)


func _layout_callouts(projected: Array[Dictionary], stage_sz: Vector2) -> Array[Dictionary]:
	## Two side columns, at most three plates each, stacked in anchor order with a fixed gap and
	## pushed back inside the column when they overflow. Each leader runs anchor, knee, plate edge;
	## the knee sits outside the column, so a leader never crosses a plate.
	var mid_x: float = stage_sz.x * 0.5
	var left_items: Array[Dictionary] = []
	var right_items: Array[Dictionary] = []
	for rec in projected:
		if (rec["anchor"] as Vector2).x <= mid_x:
			left_items.append(rec)
		else:
			right_items.append(rec)
	while left_items.size() > 3:
		left_items.sort_custom(func(a, b): return a["anchor"].x < b["anchor"].x)
		right_items.append(left_items.pop_back())
	while right_items.size() > 3:
		right_items.sort_custom(func(a, b): return a["anchor"].x > b["anchor"].x)
		left_items.append(right_items.pop_back())

	var plate_w: float = _callout_w()
	var text_w: float = plate_w - float(DS.SPACE_MD) * 2.0
	var out: Array[Dictionary] = []
	for side_pair in [[left_items, false], [right_items, true]]:
		var arr: Array = side_pair[0]
		var on_right: bool = side_pair[1]
		if arr.is_empty():
			continue
		arr.sort_custom(func(a, b): return a["anchor"].y < b["anchor"].y)
		var bounds: Vector2 = _callout_column_bounds(on_right, stage_sz)
		var heights: Array[float] = []
		var lines_of: Array[PackedStringArray] = []
		for rec in arr:
			var lines := _wrap_lines(String(rec["sub"]), DS.Type.LABEL, text_w)
			lines_of.append(lines)
			heights.append(30.0 + CALLOUT_LINE_H * float(maxi(1, lines.size())))
		var gap: float = float(DS.SPACE_SM)
		# Tops: start centered on each anchor, push down to clear the one above, then pull the
		# stack back up if it runs past the column bottom.
		var tops: Array[float] = []
		for k in range(arr.size()):
			var t: float = maxf(bounds.x, (arr[k]["anchor"] as Vector2).y - heights[k] * 0.5)
			if k > 0:
				t = maxf(t, tops[k - 1] + heights[k - 1] + gap)
			tops.append(t)
		var overflow: float = tops[arr.size() - 1] + heights[arr.size() - 1] - bounds.y
		if overflow > 0.0:
			for k in range(arr.size() - 1, -1, -1):
				var limit: float = bounds.y if k == arr.size() - 1 else tops[k + 1] - gap
				tops[k] = minf(tops[k], limit - heights[k])
			tops[0] = maxf(tops[0], bounds.x)
		var bx: float = (stage_sz.x - float(DS.MARGIN) - plate_w) if on_right else float(DS.MARGIN)
		var knee_x: float = (bx - float(DS.SPACE_LG)) if on_right else (bx + plate_w + float(DS.SPACE_LG))
		for k in range(arr.size()):
			var box := Rect2(bx, roundf(tops[k]), plate_w, heights[k])
			out.append({
				"anchor": arr[k]["anchor"],
				"knee": Vector2(knee_x, box.get_center().y),
				"rect": box,
				"title": arr[k]["title"],
				"sub": arr[k]["sub"],
				"lines": lines_of[k],
				"on_right": on_right,
			})
	return out
