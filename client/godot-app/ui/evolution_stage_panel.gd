class_name EvolutionStagePanel
extends Control
# ui-system: unified
## Three-stage evolution card (Studio summary tab and Species Tree detail).
##
## Unified card family: PLATE_HI plus hairline. Three square stage tiles (I Awakened, II Tempered,
## III Ascended); the previewed tile carries the signal wash and underline, locked tiles show the
## lock glyph. Below: the cost of the next stage, a 4 px progress bar and one DSButton that
## evolves (signal fill when affordable). Signals and the public API are unchanged.

const DS = preload("res://ui/design_system.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")

signal evolve_requested(blueprint: Dictionary)
signal stage_preview_selected(stage: int)

const PANEL_H: float = 168.0
const TILE_H: float = 64.0
const STAGE_NAMES: Array[String] = ["Awakened", "Tempered", "Ascended"]
const STAGE_BOOSTS: Array[String] = ["BASE", "+12%", "+24%"]
const STAGE_ROMANS: Array[String] = ["I", "II", "III"]

var _blueprint: Dictionary = {}
var _store: ProgressionStoreCls = null
var _status: Dictionary = {}
var _selected_preview_stage: int = 1
var _stage_node_rects: Array[Rect2] = []
var _hovered_node: int = -1
var _compact_mode: bool = false
var _evolve_btn: DS.DSButton = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(280.0, PANEL_H)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_evolve_btn = DS.make_button("Evolve", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "", DS.BTN_H_SM)
	_evolve_btn.name = "EvolveButton"
	_evolve_btn.pressed.connect(_on_evolve_pressed)
	add_child(_evolve_btn)


func _ready() -> void:
	resized.connect(_layout_button)
	mouse_exited.connect(func():
		if _hovered_node != -1:
			_hovered_node = -1
			mouse_default_cursor_shape = Control.CURSOR_ARROW
			queue_redraw()
	)
	_sync_button()


func set_compact_mode(compact: bool) -> void:
	## Kept for callers; the unified card has one size.
	_compact_mode = compact
	queue_redraw()


func bind_specimen(bp: Dictionary, store: ProgressionStoreCls = null) -> void:
	_blueprint = bp.duplicate(true)
	_store = store
	if _store != null:
		_status = _store.get_evolution_status(_blueprint)
	else:
		var rarity: String = ProgressionStoreCls.get_blueprint_rarity_tier(_blueprint)
		var cur_st: int = clampi(int(_blueprint.get("taxonomy", {}).get("evolution_stage", 1)), 1, 3)
		var next_st: int = mini(3, cur_st + 1)
		var cost: int = 0 if cur_st >= 3 else ProgressionStoreCls.compute_evolution_xp_cost(next_st, rarity)
		var cur_m: Dictionary = ProgressionStoreCls.get_evolution_stage_meta(cur_st)
		var next_m: Dictionary = ProgressionStoreCls.get_evolution_stage_meta(next_st)
		_status = {
			"species_id": String(_blueprint.get("species_id", "")),
			"rarity_tier": rarity,
			"current_stage": cur_st,
			"current_title": String(cur_m["title"]),
			"current_roman": String(cur_m["roman"]),
			"is_max_stage": cur_st >= 3,
			"next_stage": next_st,
			"next_title": String(next_m["title"]),
			"next_roman": String(next_m["roman"]),
			"next_boost_pct": int(next_m["stat_boost_pct"]),
			"xp_cost": cost,
			"available_xp": 0,
			"can_evolve": false,
			"progress_01": 1.0 if cur_st >= 3 else 0.0,
		}
	_selected_preview_stage = int(_status.get("current_stage", 1))
	_sync_button()
	queue_redraw()


func get_evolution_status() -> Dictionary:
	return _status.duplicate(true)


func get_evolve_button() -> DS.DSButton:
	return _evolve_btn


func _on_evolve_pressed() -> void:
	if _blueprint.is_empty() or not bool(_status.get("can_evolve", false)):
		return
	evolve_requested.emit(_blueprint)


func _sync_button() -> void:
	if _evolve_btn == null:
		return
	var is_max: bool = bool(_status.get("is_max_stage", false))
	var can_evo: bool = bool(_status.get("can_evolve", false))
	var xp_cost: int = int(_status.get("xp_cost", 0))
	var avail_xp: int = int(_status.get("available_xp", 0))
	if is_max:
		_evolve_btn.configure("Ascended", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM)
		_evolve_btn.set_disabled(true)
	elif can_evo:
		_evolve_btn.configure("Evolve to %s" % String(_status.get("next_roman", "II")), DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "", DS.BTN_H_SM)
		_evolve_btn.set_disabled(false)
	else:
		_evolve_btn.configure("Need %d XP" % maxi(0, xp_cost - avail_xp), DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM)
		_evolve_btn.set_disabled(true)
	_layout_button()


func _layout_button() -> void:
	if _evolve_btn == null:
		return
	var pad: float = float(DS.SPACE_LG)
	var bsz: Vector2 = _evolve_btn.get_combined_minimum_size()
	_evolve_btn.size = bsz
	_evolve_btn.position = Vector2(size.x - pad - bsz.x, size.y - pad - bsz.y)


func _tile_rects() -> Array[Rect2]:
	var pad: float = float(DS.SPACE_LG)
	var gap: float = float(DS.SPACE_XS)
	var tile_w: float = floorf((size.x - pad * 2.0 - gap * 2.0) / 3.0)
	var out: Array[Rect2] = []
	for i in range(3):
		out.append(Rect2(pad + float(i) * (tile_w + gap), pad + 28.0, tile_w, TILE_H))
	return out


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var over_n: int = -1
		for i in range(_stage_node_rects.size()):
			if _stage_node_rects[i].has_point(mm.position):
				over_n = i + 1
				break
		if over_n != _hovered_node:
			_hovered_node = over_n
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if over_n > 0 else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			for i in range(_stage_node_rects.size()):
				if _stage_node_rects[i].has_point(mb.position):
					_selected_preview_stage = i + 1
					stage_preview_selected.emit(_selected_preview_stage)
					queue_redraw()
					accept_event()
					return


func _draw() -> void:
	if size.x < 200.0 or size.y < 120.0:
		return
	var pad: float = float(DS.SPACE_LG)
	DS.draw_plate(self, Rect2(Vector2.ZERO, size), DS.PLATE_HI, DS.HAIRLINE)

	var cur_stage: int = clampi(int(_status.get("current_stage", 1)), 1, 3)
	var is_max: bool = bool(_status.get("is_max_stage", false))
	var can_evo: bool = bool(_status.get("can_evolve", false))
	var xp_cost: int = int(_status.get("xp_cost", 0))
	var prog01: float = clampf(float(_status.get("progress_01", 0.0)), 0.0, 1.0)
	var rmeta: Dictionary = ProgressionStoreCls.get_rarity_meta(String(_status.get("rarity_tier", "common")))
	var xp_mult: float = float(rmeta.get("xp_curve_mult", 1.0))

	var head := Rect2(pad, pad, size.x - pad * 2.0, 16.0)
	DS.draw_text(self, head, "EVOLUTION", DS.Type.CAPTION, DS.INK_3)
	DS.draw_text(self, head, ("%.2fx XP curve" % xp_mult).to_upper(), DS.Type.CAPTION, DS.INK_3, HORIZONTAL_ALIGNMENT_RIGHT)

	_stage_node_rects = _tile_rects()
	for si in range(3):
		var st_num: int = si + 1
		var r: Rect2 = _stage_node_rects[si]
		var unlocked: bool = cur_stage >= st_num
		var is_sel: bool = _selected_preview_stage == st_num
		var is_hov: bool = _hovered_node == st_num
		var fill: Color = DS.mix_over(DS.PLATE, DS.SIGNAL_WASH) if is_sel else DS.PLATE
		DS.draw_plate(self, r, fill, DS.HAIRLINE_HI if (is_hov or is_sel) else DS.HAIRLINE)
		if is_sel:
			DS.draw_underline(self, r)
		var tx: float = r.position.x + float(DS.SPACE_SM)
		var tw: float = r.size.x - float(DS.SPACE_SM) * 2.0
		var ink: Color = DS.INK if unlocked else DS.INK_3
		DS.draw_text(self, Rect2(tx, r.position.y + 6.0, tw, 16.0), STAGE_ROMANS[si], DS.Type.NUM, DS.INK_3)
		if not unlocked:
			DS.draw_glyph(self, "lock", Rect2(r.end.x - 20.0, r.position.y + 6.0, 14.0, 14.0), DS.INK_3)
		DS.draw_text(self, Rect2(tx, r.position.y + 24.0, tw, 18.0), STAGE_NAMES[si], DS.Type.LABEL, ink)
		DS.draw_text(self, Rect2(tx, r.position.y + 42.0, tw, 16.0), STAGE_BOOSTS[si], DS.Type.CAPTION, DS.INK_2 if unlocked else DS.INK_3)

	# Next-stage cost, progress bar, evolve button (child DSButton, laid out on resize)
	var btn_w: float = _evolve_btn.size.x if _evolve_btn != null else 120.0
	var row_y: float = size.y - pad - float(DS.BTN_H_SM)
	var left_w: float = maxf(60.0, size.x - pad * 3.0 - btn_w)
	var cost_txt: String
	if is_max:
		cost_txt = "Final stage reached"
	elif can_evo:
		cost_txt = "Ready · %d XP" % xp_cost
	else:
		cost_txt = "%d XP to %s" % [xp_cost, String(_status.get("next_title", "next stage"))]
	DS.draw_text(self, Rect2(pad, row_y, left_w, 18.0), cost_txt.to_upper(), DS.Type.CAPTION, DS.INK_2)
	DS.draw_bar(self, Rect2(pad, row_y + 24.0, left_w, 4.0), 1.0 if is_max else prog01, DS.INK_2)
