# ui-system: unified
class_name EmergenceScreen
extends Control
## Screen 2 of the scan flow: the wait for the server, then the emergence reveal.
##
## While the server works, the photo that was sent stays where the camera showed it and a docked
## panel lists the stages the server has really entered, with the seconds counting. A scan that
## fails says why and offers to try again. Nothing here runs on a pretend timer.
##
## Then the new creature materializes on the same full-bleed 3D stage the scan studio uses and is
## the star of the frame. Chrome is the shared flow header (step 2 active) and one plate under the
## creature with its name, origin, material, pigments, the progress bar and the two actions. The
## meet action unlocks only when the creature is ready.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const ScanScreenCls = preload("res://ui/scan_screen.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")

signal reveal_specimen_pressed(blueprint: Dictionary)
signal rescan_pressed
## The player asked to send the same photo again after a failed scan.
signal retry_scan_pressed

enum Phase { IDLE, WAITING, FAILED, REVEAL }

const EMERGENCE_DURATION_S: float = 3.2
const READY_AT: float = 0.92
const INFO_W: float = 480.0


class StageList extends Control:
	## The stages of a scan, one row each: finished rows carry a check, the row the server is on
	## carries the signal square and the seconds so far, a failed row carries the alert glyph.
	const ROW_H: float = 28.0
	var rows: Array[Dictionary] = []
	var elapsed_text: String = ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_rows(next: Array[Dictionary]) -> void:
		rows = next
		custom_minimum_size = Vector2(0.0, ROW_H * float(maxi(1, rows.size())))
		queue_redraw()

	func set_elapsed_text(text: String) -> void:
		if text != elapsed_text:
			elapsed_text = text
			queue_redraw()

	func _draw() -> void:
		for i in range(rows.size()):
			var row: Dictionary = rows[i]
			var y: float = ROW_H * float(i)
			var state: String = String(row.get("state", "done"))
			var mark := Rect2(0.0, y + (ROW_H - 16.0) * 0.5, 16.0, 16.0)
			var ink: Color = DS.INK_2
			match state:
				"current":
					DS.draw_pip(self, mark.get_center(), 8.0, DS.SIGNAL)
					ink = DS.INK
				"failed":
					DS.draw_glyph(self, "alert", mark, DS.SEM_DANGER_TEXT)
					ink = DS.INK
				_:
					DS.draw_glyph(self, "check", mark, DS.INK_2)
			var num_w: float = 64.0 if state == "current" and not elapsed_text.is_empty() else 0.0
			DS.draw_text(self, Rect2(28.0, y, size.x - 28.0 - num_w, ROW_H), String(row.get("label", "")), DS.Type.BODY, ink)
			if num_w > 0.0:
				DS.draw_text(self, Rect2(size.x - num_w, y, num_w, ROW_H), elapsed_text, DS.Type.NUM, DS.INK_2, HORIZONTAL_ALIGNMENT_RIGHT)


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


var _phase: int = Phase.IDLE
var _wait_started_msec: int = 0
var _wait_rows: Array[Dictionary] = []
var _wait_panel: PanelContainer = null
var _wait_caption: Label = null
var _stage_list: StageList = null
var _wait_note: Label = null
var _btn_retry: DS.DSButton = null
var _btn_back: DS.DSButton = null
var _wait_timer: Timer = null
var _photo_region: Control = null
var _photo_overlay: ScanScreenCls.StageOverlay = null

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
	_build_wait_ui()
	set_process(false)
	visibility_changed.connect(_sync_active_state)
	_sync_active_state()
	_sync_phase_ui()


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
# Public API: waiting for the server
# =============================================================================
func begin_scan(photo: Texture2D) -> void:
	## The photo has just been sent. Shows it and starts the list of server stages.
	_phase = Phase.WAITING
	_auto_running = false
	set_process(false)
	_free_driver()
	_blueprint = {}
	_wait_started_msec = Time.get_ticks_msec()
	_wait_rows = [{"id": "sent", "label": "Photo sent", "state": "current"}]
	if _photo_overlay != null:
		_photo_overlay.picture_kind = 2
		_photo_overlay.picture_texture = photo
		_photo_overlay.picture_mirrored = false
		_photo_overlay.tag_text = "YOUR PHOTO"
		_photo_overlay.caption_text = ""
		_photo_overlay.queue_redraw()
	if _header != null:
		_header.set_title("Making your creature", "Optical scan")
	if _steps != null:
		_steps.set_progress(1, 0.0)
	if _wait_note != null:
		_wait_note.text = "The server reports each step as it starts it."
	if _wait_timer != null:
		_wait_timer.start()
	_sync_wait_rows()
	_sync_phase_ui()


func apply_scan_progress(job: Dictionary) -> void:
	## One report from the server. Its stage log becomes the list, in the server's own words.
	if _phase != Phase.WAITING:
		return
	var rows: Array[Dictionary] = [{"id": "sent", "label": "Photo sent", "state": "done"}]
	var stages: Variant = job.get("stages", [])
	if typeof(stages) == TYPE_ARRAY:
		for st in (stages as Array):
			if typeof(st) != TYPE_DICTIONARY:
				continue
			var sid: String = String((st as Dictionary).get("id", ""))
			if sid.is_empty() or sid == "done":
				continue
			rows.append({"id": sid, "label": String((st as Dictionary).get("label", sid.capitalize())), "state": "done"})
	if String(job.get("status", "running")) == "running":
		rows[rows.size() - 1]["state"] = "current"
	_wait_rows = rows
	if _wait_note != null:
		_wait_note.text = wait_note_for_stage(String(rows[rows.size() - 1]["id"]))
	_sync_wait_rows()


func show_scan_failure(message: String) -> void:
	## The scan ended without a creature. Says why, keeps the photo, offers to send it again.
	_phase = Phase.FAILED
	_auto_running = false
	set_process(false)
	if _wait_timer != null:
		_wait_timer.stop()
	if _wait_rows.is_empty():
		_wait_rows = [{"id": "sent", "label": "Photo sent", "state": "failed"}]
	else:
		_wait_rows[_wait_rows.size() - 1]["state"] = "failed"
	if _header != null:
		_header.set_title("The scan did not finish", "Optical scan")
	if _wait_note != null:
		_wait_note.text = message
	_sync_wait_rows()
	_sync_phase_ui()


func get_phase() -> int:
	return _phase


func get_wait_rows() -> Array[Dictionary]:
	return _wait_rows.duplicate(true)


func get_wait_note() -> String:
	return _wait_note.text if _wait_note != null else ""


func get_wait_elapsed_s() -> float:
	return float(Time.get_ticks_msec() - _wait_started_msec) / 1000.0 if _phase == Phase.WAITING else 0.0


static func wait_note_for_stage(stage_id: String) -> String:
	## What the player can expect at this stage. Only said for stages the server reported.
	match stage_id:
		"looking":
			return "The server is studying your photo. This takes a few seconds."
		"seen", "matching":
			return "It knows what the object is and is looking for its species."
		"designing_species":
			return "Nobody has scanned anything like this. A new species takes about half a minute to design."
		"building_body":
			return "The species is designed. Its body is being built."
		"saving":
			return "Almost there."
		"recognised":
			return "You have scanned this object before. Your creature is coming back."
		_:
			return "The server reports each step as it starts it."


# =============================================================================
# Public API: the reveal
# =============================================================================
func start_emergence(bp: Dictionary, auto_advance: bool = true, discovery_meta: Dictionary = {}) -> void:
	_phase = Phase.REVEAL
	if _wait_timer != null:
		_wait_timer.stop()
	_blueprint = bp
	_discovery_meta = discovery_meta.duplicate()
	_apply_blueprint_visuals(bp)
	_progress = 0.0
	_completed_emitted = false
	_auto_running = auto_advance
	set_process(auto_advance)
	_sync_phase_ui()
	_sync_progress_ui()


func set_preview_state(bp: Dictionary, progress: float, _shader_time: float = 1.65, discovery_meta: Dictionary = {}) -> void:
	_phase = Phase.REVEAL
	if _wait_timer != null:
		_wait_timer.stop()
	set_process(false)
	_sync_phase_ui()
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
	var top: float = ScanScreenCls.FLOW_TOP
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
		set_process(false)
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


func _sync_phase_ui() -> void:
	## Which parts are on screen in each phase. The wait panel and the info plate never share it.
	var waiting: bool = _phase == Phase.WAITING or _phase == Phase.FAILED
	if _wait_panel != null:
		_wait_panel.visible = waiting
	if _photo_region != null:
		_photo_region.visible = waiting
	if _info_plate != null:
		_info_plate.visible = not waiting
	if _btn_retry != null:
		_btn_retry.visible = _phase == Phase.FAILED
	if _wait_caption != null:
		_wait_caption.text = "WHAT HAPPENED" if _phase == Phase.FAILED else "WHAT THE SERVER IS DOING"
	if _sub_container != null and waiting:
		_sub_container.modulate.a = 1.0


func _sync_wait_rows() -> void:
	if _stage_list == null:
		return
	_stage_list.set_rows(_wait_rows)
	_on_wait_tick()


func _on_wait_tick() -> void:
	if _stage_list != null:
		_stage_list.set_elapsed_text("%d s" % int(get_wait_elapsed_s()) if _phase == Phase.WAITING else "")


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if (key.keycode == KEY_SPACE or key.keycode == KEY_ENTER) and _phase == Phase.FAILED:
		get_viewport().set_input_as_handled()
		retry_scan_pressed.emit()


func _build_wait_ui() -> void:
	# The photo, in the same square of the screen the camera showed it in.
	_photo_region = Control.new()
	_photo_region.name = "PhotoRegion"
	_photo_region.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_photo_region.anchor_right = 1.0
	_photo_region.anchor_bottom = 1.0
	_photo_region.offset_top = ScanScreenCls.FLOW_TOP
	_photo_region.offset_right = -(ScanScreenCls.PANEL_W + ScanScreenCls.FLOW_MARGIN)
	add_child(_photo_region)
	_photo_overlay = ScanScreenCls.StageOverlay.new()
	_photo_overlay.name = "PhotoOverlay"
	_photo_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_photo_region.add_child(_photo_overlay)

	# The docked panel, in the place of the scan screen's panel.
	_wait_panel = DS.make_panel(DS.SPACE_XL)
	_wait_panel.name = "ScanWaitPanel"
	_wait_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_wait_panel.anchor_left = 1.0
	_wait_panel.anchor_right = 1.0
	_wait_panel.anchor_bottom = 1.0
	_wait_panel.offset_left = -(ScanScreenCls.PANEL_W + ScanScreenCls.FLOW_MARGIN)
	_wait_panel.offset_right = -ScanScreenCls.FLOW_MARGIN
	_wait_panel.offset_top = ScanScreenCls.FLOW_TOP
	_wait_panel.offset_bottom = -ScanScreenCls.FLOW_MARGIN
	add_child(_wait_panel)

	var col := DS.make_col(DS.SPACE_MD)
	_wait_panel.add_child(col)
	_wait_caption = DS.make_label("WHAT THE SERVER IS DOING", DS.Type.CAPTION, DS.INK_3)
	col.add_child(_wait_caption)
	_stage_list = StageList.new()
	_stage_list.name = "ScanStageList"
	col.add_child(_stage_list)
	col.add_child(DS.make_hairline())
	_wait_note = DS.make_label("", DS.Type.BODY, DS.INK_2)
	_wait_note.name = "ScanWaitNote"
	_wait_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_wait_note)

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	_btn_retry = DS.make_button("Try again", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "SPACE", DS.BTN_H_LG)
	_btn_retry.name = "RetryScanButton"
	_btn_retry.visible = false
	_btn_retry.pressed.connect(func(): retry_scan_pressed.emit())
	col.add_child(_btn_retry)
	_btn_back = DS.make_button("Back to scan", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H)
	_btn_back.name = "BackToScanButton"
	_btn_back.pressed.connect(func(): rescan_pressed.emit())
	col.add_child(_btn_back)

	_wait_timer = Timer.new()
	_wait_timer.name = "WaitSecondsTimer"
	_wait_timer.wait_time = 0.5
	_wait_timer.one_shot = false
	_wait_timer.timeout.connect(_on_wait_tick)
	add_child(_wait_timer)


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
		set_process(false)
		reveal_specimen_pressed.emit(_blueprint)
	)
	btn_row.add_child(_btn_reveal)
	_btn_rescan = DS.make_button("Rescan", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H)
	_btn_rescan.name = "RescanButton"
	_btn_rescan.pressed.connect(func():
		_auto_running = false
		set_process(false)
		rescan_pressed.emit()
	)
	btn_row.add_child(_btn_rescan)
