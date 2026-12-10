class_name EvolutionStagePanel
extends Control
## Interactive 3-Stage Physical & Mechanical Evolution Rail ().
##
## Displays Stage I (Awakened) -> Stage II (Tempered, +12% & sculpted ArrayMesh collar/fins)
## -> Stage III (Ascended, +24% & floating crown/satellites), rarity XP curve badge,
## XP progress meter, and live `EVOLVE` trigger shared by Studio & Species Tree!

const UIKit = preload("res://ui/ui_theme_kit.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")

signal evolve_requested(blueprint: Dictionary)
signal stage_preview_selected(stage: int)

var _blueprint: Dictionary = {}
var _store: ProgressionStoreCls = null
var _status: Dictionary = {}
var _selected_preview_stage: int = 1
var _evolve_btn_rect: Rect2 = Rect2()
var _stage_node_rects: Array[Rect2] = []
var _hovered_evolve: bool = false
var _hovered_node: int = -1
var _compact_mode: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(300.0, 126.0 if not _compact_mode else 108.0)
	mouse_exited.connect(func():
		_hovered_evolve = false
		_hovered_node = -1
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		queue_redraw()
	)


func set_compact_mode(compact: bool) -> void:
	_compact_mode = compact
	custom_minimum_size = Vector2(280.0, 108.0 if compact else 126.0)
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
	queue_redraw()


func get_evolution_status() -> Dictionary:
	return _status.duplicate(true)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var over_ev: bool = _evolve_btn_rect.has_point(mm.position)
		var over_n: int = -1
		for i in range(_stage_node_rects.size()):
			if _stage_node_rects[i].has_point(mm.position):
				over_n = i + 1
				break
		if over_ev != _hovered_evolve or over_n != _hovered_node:
			_hovered_evolve = over_ev
			_hovered_node = over_n
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if (over_ev or over_n > 0) else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			if _evolve_btn_rect.has_point(mb.position) and not _blueprint.is_empty():
				evolve_requested.emit(_blueprint)
				accept_event()
				return
			for i in range(_stage_node_rects.size()):
				if _stage_node_rects[i].has_point(mb.position):
					_selected_preview_stage = i + 1
					stage_preview_selected.emit(_selected_preview_stage)
					queue_redraw()
					accept_event()
					return


func _draw() -> void:
	if size.x < 180.0 or size.y < 80.0:
		return
	var mono := UIKit.font_mono_med()
	var med := UIKit.font_medium()

	var rarity: String = String(_status.get("rarity_tier", "common"))
	var rmeta: Dictionary = ProgressionStoreCls.get_rarity_meta(rarity)
	var rar_col := Color(String(rmeta.get("color", "#94A3B8")))
	var cur_stage: int = clampi(int(_status.get("current_stage", 1)), 1, 3)
	var is_max: bool = bool(_status.get("is_max_stage", false))
	var can_evo: bool = bool(_status.get("can_evolve", false))
	var xp_cost: int = int(_status.get("xp_cost", 0))
	var avail_xp: int = int(_status.get("available_xp", 0))
	var prog01: float = clampf(float(_status.get("progress_01", 0.0)), 0.0, 1.0)
	var xp_mult: float = float(rmeta.get("xp_curve_mult", 1.0))

	UIKit.draw_v4_plate(self, Rect2(Vector2.ZERO, size), UIKit.V4_RADIUS_MD, Color(0.065, 0.078, 0.112, 0.92), UIKit.V4_HAIRLINE, 1.0)

	# Header row: EVOLUTION GROWTH + XP Curve Tag
	var pad_x: float = 12.0
	draw_string(mono, Vector2(pad_x, 18.0), "3-STAGE EVOLUTION", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UIKit.V4_INK_MUTED)
	var curve_txt := "%.2fx CURVE · STAGE %s" % [xp_mult, String(_status.get("current_roman", "I"))]
	var cw: float = mono.get_string_size(curve_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	draw_string(mono, Vector2(size.x - pad_x - cw, 18.0), curve_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, rar_col.lightened(0.15))

	# 3 Connected Stage Nodes (I -> II -> III)
	var node_y: float = 42.0 if not _compact_mode else 38.0
	var left_x: float = pad_x + 36.0
	var right_x: float = size.x - pad_x - 36.0
	var mid_x: float = (left_x + right_x) * 0.5
	var centers: Array[Vector2] = [
		Vector2(left_x, node_y),
		Vector2(mid_x, node_y),
		Vector2(right_x, node_y),
	]

	# Connectors between Stage I -> II -> III
	for ci in range(2):
		var unlocked_link: bool = cur_stage >= (ci + 2)
		var lcol: Color = rar_col if unlocked_link else Color(1.0, 1.0, 1.0, 0.14)
		draw_line(centers[ci] + Vector2(18.0, 0.0), centers[ci + 1] - Vector2(18.0, 0.0), lcol, 2.0 if unlocked_link else 1.2, true)

	_stage_node_rects.clear()
	var stage_names: Array[String] = ["AWAKENED", "TEMPERED", "ASCENDED"]
	var stage_boosts: Array[String] = ["BASE", "+12%", "+24%"]
	var stage_romans: Array[String] = ["I", "II", "III"]

	for si in range(3):
		var st_num: int = si + 1
		var c: Vector2 = centers[si]
		var unlocked: bool = cur_stage >= st_num
		var is_sel: bool = _selected_preview_stage == st_num
		var is_hov: bool = _hovered_node == st_num
		var r_hit := Rect2(c.x - 34.0, c.y - 16.0, 68.0, 44.0)
		_stage_node_rects.append(r_hit)

		var n_fill: Color = Color(rar_col.r, rar_col.g, rar_col.b, 0.24) if unlocked else Color(0.05, 0.06, 0.09, 0.88)
		var n_rim: Color = Color.WHITE if is_sel else (rar_col if unlocked else (UIKit.V4_HAIRLINE_HI if is_hov else UIKit.V4_HAIRLINE))
		draw_circle(c, 13.0, n_fill)
		draw_arc(c, 13.0, 0.0, TAU, 24, n_rim, 1.6 if (unlocked or is_sel) else 1.0, true)

		var r_txt: String = stage_romans[si]
		var rtw: float = mono.get_string_size(r_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		draw_string(mono, Vector2(c.x - rtw * 0.5, c.y + 3.5), r_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE if unlocked else UIKit.V4_INK_MUTED)

		var sub_txt: String = "%s %s" % [stage_names[si], stage_boosts[si]]
		var stw: float = mono.get_string_size(sub_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		draw_string(mono, Vector2(c.x - stw * 0.5, c.y + 24.0), sub_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UIKit.V4_INK_PRIMARY if unlocked else UIKit.V4_INK_MUTED)

	# Bottom Row: XP Progress Bar + Live EVOLVE Action Button
	var bot_y: float = size.y - 34.0
	var btn_w: float = 114.0 if not is_max else 96.0
	var btn_h: float = 26.0
	_evolve_btn_rect = Rect2(size.x - pad_x - btn_w, bot_y, btn_w, btn_h)

	var bar_w: float = maxf(60.0, _evolve_btn_rect.position.x - pad_x - 10.0)
	var xp_label: String = "MAX ASCENDED" if is_max else ("XP %d / %d" % [avail_xp, xp_cost])
	draw_string(mono, Vector2(pad_x, bot_y + 9.0), xp_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, UIKit.V4_INK_SECONDARY)
	var bar_rect := Rect2(pad_x, bot_y + 14.0, bar_w, 7.0)
	UIKit.draw_v4_plate(self, bar_rect, 3, Color(0.03, 0.04, 0.07, 0.85), UIKit.V4_HAIRLINE, 0.8)
	if prog01 > 0.01:
		var fill_c: Color = Color("#F5B841") if is_max else (UIKit.V4_SEM_GOOD if can_evo else rar_col)
		UIKit.draw_v4_plate(self, Rect2(bar_rect.position.x, bar_rect.position.y, maxf(4.0, bar_w * prog01), bar_rect.size.y), 3, fill_c)

	# EVOLVE Button
	var b_fill: Color
	var b_rim: Color
	var b_fg: Color
	var b_txt: String
	if is_max:
		b_fill = Color(0.18, 0.15, 0.08, 0.82)
		b_rim = Color("#F5B841")
		b_fg = Color("#F5B841")
		b_txt = "ASCENDED"
	elif can_evo:
		b_fill = UIKit.V4_ACCENT.lightened(0.08) if _hovered_evolve else UIKit.V4_ACCENT
		b_rim = Color.WHITE if _hovered_evolve else UIKit.V4_ACCENT.lightened(0.25)
		b_fg = Color.WHITE
		b_txt = "EVOLVE → %s" % String(_status.get("next_roman", "II"))
	else:
		b_fill = Color(0.10, 0.11, 0.15, 0.80)
		b_rim = UIKit.V4_HAIRLINE
		b_fg = UIKit.V4_INK_MUTED
		b_txt = "NEED %d XP" % maxi(0, xp_cost - avail_xp)

	UIKit.draw_v4_plate(self, _evolve_btn_rect, UIKit.V4_RADIUS_SM, b_fill, b_rim, 1.1)
	var btw: float = med.get_string_size(b_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	draw_string(med, Vector2(_evolve_btn_rect.position.x + (btn_w - btw) * 0.5, _evolve_btn_rect.position.y + 17.0), b_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, b_fg)
