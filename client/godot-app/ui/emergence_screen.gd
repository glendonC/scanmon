# ui-system: unified
class_name EmergenceScreen
extends Control
## Screen 2 of the scan flow: the emergence reveal.
##
## The new creature materializes on the same full-bleed 3D stage the scan studio uses and is the
## star of the frame. Chrome is the shared flow header (step 2 active) and one plate under the
## creature with its name, origin, material, pigments, the progress bar and the two actions. The
## meet action unlocks only when the creature is ready.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const ScanScreenCls = preload("res://ui/scan_screen.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")

signal reveal_specimen_pressed(blueprint: Dictionary)
signal rescan_pressed

const EMERGENCE_DURATION_S: float = 3.2
const READY_AT: float = 0.92
const INFO_W: float = 480.0


class ProgressRail extends Control:
	var ratio: float = 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(0.0, 4.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_ratio(r: float) -> void:
		var k: float = clampf(r, 0.0, 1.0)
		if not is_equal_approx(k, ratio):
			ratio = k
			queue_redraw()

	func _draw() -> void:
		DS.draw_bar(self, Rect2(Vector2.ZERO, size), ratio, DS.INK)


var _blueprint: Dictionary = {}
var _discovery_meta: Dictionary = {}
var _progress: float = 0.0
var _auto_running: bool = false
var _completed_emitted: bool = false

var _sub_container: SubViewportContainer = null
var _sub_viewport: SubViewport = null
var _stage_root: Node3D = null
var _turntable_pivot: Node3D = null
var _stage_cam: Camera3D = null
var _driver: RigDriver = null
var _driver_species: String = ""
var _subject_m: float = 1.0
var _spin_yaw: float = 0.58

var _top_bar: PanelContainer = null
var _header: DS.DSScreenHeader = null
var _steps: DS.DSProgressSteps = null
var _info_plate: PanelContainer = null
var _name_lbl: Label = null
var _origin_lbl: Label = null
var _chip_row: HBoxContainer = null
var _discovery_chip: DS.DSStatChip = null
var _material_chip: DS.DSStatChip = null
var _swatches: ScanScreenCls.SwatchStrip = null
var _card_phase_lbl: Label = null
var _top_pct_lbl: Label = null
var _rail: ProgressRail = null
var _btn_reveal: DS.DSButton = null
var _btn_rescan: DS.DSButton = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	visibility_changed.connect(_sync_active_state)
	_sync_active_state()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _stage_cam != null:
		_update_stage_framing()


func _exit_tree() -> void:
	_free_driver()


func _sync_active_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	if _sub_viewport != null and is_instance_valid(_sub_viewport):
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _driver != null and is_instance_valid(_driver):
		_driver.set_process(active)


# =============================================================================
# Public API
# =============================================================================
func start_emergence(bp: Dictionary, auto_advance: bool = true, discovery_meta: Dictionary = {}) -> void:
	_blueprint = bp
	_discovery_meta = discovery_meta.duplicate()
	_apply_blueprint_visuals(bp)
	_progress = 0.0
	_completed_emitted = false
	_auto_running = auto_advance
	_sync_progress_ui()


func set_preview_state(bp: Dictionary, progress: float, _shader_time: float = 1.65, discovery_meta: Dictionary = {}) -> void:
	_blueprint = bp
	_discovery_meta = discovery_meta.duplicate()
	_apply_blueprint_visuals(bp)
	_auto_running = false
	_progress = clampf(progress, 0.0, 1.0)
	# A preview holds still, three-quarters on to the camera (the old shader clock is unused).
	_spin_yaw = 0.58
	if _turntable_pivot != null:
		_turntable_pivot.rotation = Vector3(ScanScreenCls.STAGE_PITCH, _spin_yaw, 0.0)
	_sync_progress_ui()


func get_shader_material() -> ShaderMaterial:
	## Kept for callers of the old halftone card. The reveal is a real 3D stage now.
	return null


func get_progress() -> float:
	return _progress


func is_meet_enabled() -> bool:
	return _btn_reveal != null and not _btn_reveal.disabled


func get_subject_rect() -> Rect2:
	## The square the creature is framed in: between the header and the info plate.
	var top: float = ScanScreenCls.TOP_BAR_H
	var bottom: float = _info_plate.position.y if _info_plate != null else size.y
	var avail_h: float = maxf(0.0, bottom - top - float(DS.SPACE_XL) * 2.0)
	var side: float = minf(avail_h, size.x - float(DS.SPACE_XXXL) * 2.0)
	var cy: float = top + float(DS.SPACE_XL) + avail_h * 0.5
	return Rect2(roundf(size.x * 0.5 - side * 0.5), roundf(cy - side * 0.5), side, side)


# =============================================================================
# Internals
# =============================================================================
func _apply_blueprint_visuals(bp: Dictionary) -> void:
	var tax: Dictionary = bp.get("taxonomy", {})
	var dom_mat: String = String(tax.get("dominant_material", "ceramic_mineral"))
	var pal: Dictionary = UIKit.get_material_palette(dom_mat)
	var display_name: String = String(bp.get("display_name", "Scanmon"))

	if _header != null:
		_header.set_title("%s is emerging" % display_name, "Optical scan")
	if _name_lbl != null:
		_name_lbl.text = display_name
	if _origin_lbl != null:
		_origin_lbl.text = "from %s" % UIKit.short_origin_descriptor(bp)

	var disc_info: Dictionary = UIKit.detect_discovery_badge(bp, _discovery_meta)
	var disc_kind: String = String(disc_info.get("kind", "canonical"))
	if _discovery_chip != null:
		if disc_kind == "pioneer":
			_discovery_chip.configure("First discovery")
			_discovery_chip.visible = true
		elif disc_kind == "variant":
			_discovery_chip.configure("Form variant")
			_discovery_chip.visible = true
		else:
			_discovery_chip.visible = false
	if _material_chip != null:
		_material_chip.configure("Material", String(pal.get("label", dom_mat.replace("_", " "))).capitalize())
	if _swatches != null:
		var cols: Array[Color] = []
		for hx in UIKit.extract_four_swatches(bp):
			cols.append(Color.html(String(hx)))
		_swatches.set_colors(cols)

	var species: String = String(bp.get("species_id", display_name))
	if _driver == null or species != _driver_species:
		_mount_creature(bp, species)


func _mount_creature(bp: Dictionary, species: String) -> void:
	_free_driver()
	if _stage_root == null or bp.is_empty():
		return
	var drv := Assembler.assemble_creature(bp)
	if drv == null:
		return
	drv.studio_alive_mode = true
	_driver = drv
	_driver_species = species
	_stage_root.add_child(_driver)
	_driver.position = Vector3.ZERO
	_driver._process(0.02)
	var h_m: float = float(drv.get_capsule_spec().get("height_m", 0.9))
	_subject_m = ScanScreenCls.subject_extent_m(drv)
	if _turntable_pivot != null:
		_turntable_pivot.position = Vector3(0.0, clampf(h_m * 0.52, 0.30, 0.70), 0.0)
	_update_stage_framing()
	_sync_active_state()


func _free_driver() -> void:
	if _driver != null and is_instance_valid(_driver):
		if _driver.get_parent() != null:
			_driver.get_parent().remove_child(_driver)
		_driver.free()
	_driver = null
	_driver_species = ""


func _process(delta: float) -> void:
	if not visible or not _auto_running:
		return
	if _turntable_pivot != null:
		_spin_yaw += delta * 0.28
		_turntable_pivot.rotation = Vector3(ScanScreenCls.STAGE_PITCH, _spin_yaw, 0.0)
	_progress = minf(1.0, _progress + delta / EMERGENCE_DURATION_S)
	_sync_progress_ui()
	if _progress >= 1.0 and not _completed_emitted:
		_completed_emitted = true
		_auto_running = false
		reveal_specimen_pressed.emit(_blueprint)


func _sync_progress_ui() -> void:
	var pct: int = int(round(_progress * 100.0))
	if _top_pct_lbl != null:
		_top_pct_lbl.text = "%d%%" % pct
	if _card_phase_lbl != null:
		if _progress < 0.30:
			_card_phase_lbl.text = "Reading shape and color"
		elif _progress < 0.65:
			_card_phase_lbl.text = "Shaping your companion"
		elif _progress < READY_AT:
			_card_phase_lbl.text = "Waking up"
		else:
			_card_phase_lbl.text = "Ready to meet"
	if _rail != null:
		_rail.set_ratio(_progress)
	if _steps != null:
		_steps.set_progress(1, _progress)
	if _btn_reveal != null:
		_btn_reveal.set_disabled(_progress < READY_AT)
	# The creature grows out of the stage and settles at full size just before it is ready.
	if _driver != null and is_instance_valid(_driver):
		var k: float = smoothstep(0.0, READY_AT, _progress)
		_driver.scale = Vector3.ONE * lerpf(0.35, 1.0, k)
	if _sub_container != null:
		_sub_container.modulate.a = lerpf(0.25, 1.0, smoothstep(0.0, 0.5, _progress))


func _update_stage_framing() -> void:
	if _stage_cam == null:
		return
	var r := get_subject_rect()
	if r.size.x < 10.0:
		return
	ScanScreenCls.frame_stage(_stage_cam, _subject_m, r, size, 1.0)


func _build_ui() -> void:
	# 1. Full-bleed 3D stage, shared with the scan studio look.
	_sub_container = SubViewportContainer.new()
	_sub_container.name = "EmergenceStage3DContainer"
	_sub_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sub_container.stretch = true
	_sub_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sub_container)

	_sub_viewport = SubViewport.new()
	_sub_viewport.name = "EmergenceStageSubViewport"
	_sub_viewport.own_world_3d = true
	_sub_viewport.msaa_3d = Viewport.MSAA_4X
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_sub_container.add_child(_sub_viewport)
	if _sub_viewport.world_3d != null:
		PhysicsServer3D.space_set_active(_sub_viewport.world_3d.space, false)
	var stage := ScanScreenCls.build_stage(_sub_viewport)
	_stage_root = stage["root"]
	_turntable_pivot = stage["pivot"]
	_stage_cam = stage["cam"]

	# 2. Shared flow header (step 2 active).
	_header = ScanScreenCls.make_flow_header("emerge", "Your companion is emerging")
	_steps = _header.actions.get_node_or_null("FlowSteps") as DS.DSProgressSteps
	_top_bar = ScanScreenCls.make_top_bar(_header)
	add_child(_top_bar)

	# 3. One info plate under the creature.
	_info_plate = DS.make_panel(DS.SPACE_LG)
	_info_plate.name = "EmergenceInfoPlate"
	_info_plate.mouse_filter = Control.MOUSE_FILTER_STOP
	_info_plate.anchor_left = 0.5
	_info_plate.anchor_right = 0.5
	_info_plate.anchor_top = 1.0
	_info_plate.anchor_bottom = 1.0
	_info_plate.offset_left = -INFO_W * 0.5
	_info_plate.offset_right = INFO_W * 0.5
	_info_plate.offset_bottom = -float(DS.SPACE_XL)
	_info_plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_info_plate)

	var col := DS.make_col(DS.SPACE_MD)
	_info_plate.add_child(col)

	var name_row := DS.make_row(DS.SPACE_SM)
	col.add_child(name_row)
	_name_lbl = DS.make_label("Kilnmug", DS.Type.HEADING, DS.INK)
	name_row.add_child(_name_lbl)
	_origin_lbl = DS.make_label("from ceramic mug", DS.Type.BODY, DS.INK_2)
	_origin_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_origin_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_origin_lbl.clip_text = true
	name_row.add_child(_origin_lbl)

	_chip_row = DS.make_row(DS.SPACE_SM)
	col.add_child(_chip_row)
	_discovery_chip = DS.make_stat_chip("First discovery")
	_discovery_chip.name = "DiscoveryChip"
	_discovery_chip.visible = false
	_chip_row.add_child(_discovery_chip)
	_material_chip = DS.make_stat_chip("Material", "Ceramic mineral")
	_material_chip.name = "MaterialChip"
	_chip_row.add_child(_material_chip)
	_swatches = ScanScreenCls.SwatchStrip.new()
	_swatches.name = "PigmentSwatches"
	_swatches.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chip_row.add_child(_swatches)

	var phase_row := DS.make_row(DS.SPACE_SM)
	col.add_child(phase_row)
	_card_phase_lbl = DS.make_label("Shaping your companion", DS.Type.LABEL, DS.INK_2)
	_card_phase_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	phase_row.add_child(_card_phase_lbl)
	_top_pct_lbl = DS.make_label("0%", DS.Type.NUM, DS.INK)
	_top_pct_lbl.name = "ProgressPercent"
	phase_row.add_child(_top_pct_lbl)

	_rail = ProgressRail.new()
	_rail.name = "ProgressRail"
	col.add_child(_rail)

	var btn_row := DS.make_row(DS.SPACE_SM)
	col.add_child(btn_row)
	_btn_reveal = DS.make_button("Meet companion", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "", DS.BTN_H, true)
	_btn_reveal.name = "MeetCompanionButton"
	_btn_reveal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_reveal.set_disabled(true)
	_btn_reveal.pressed.connect(func():
		_auto_running = false
		reveal_specimen_pressed.emit(_blueprint)
	)
	btn_row.add_child(_btn_reveal)
	_btn_rescan = DS.make_button("Rescan", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H)
	_btn_rescan.name = "RescanButton"
	_btn_rescan.pressed.connect(func():
		_auto_running = false
		rescan_pressed.emit()
	)
	btn_row.add_child(_btn_rescan)
