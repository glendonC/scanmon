class_name StatRadarWidget
extends Control
# ui-system: unified
## Five-axis creature stat chart in the unified neutral frame (Studio summary tab).
##
## Left: a pentagon radar on neutral hairline webs. Right: one readable row per stat (CAPTION label,
## NUM value, 4 px bar). The data series (polygon, vertices, bars) carries the creature's content
## color; everything else is ScanmonDS neutral. Redraws only when data changes.

const DS = preload("res://ui/design_system.gd")

const STAT_KEYS: Array[Dictionary] = [
	{"key": "coherence_max", "code": "HEART"},
	{"key": "poise_max", "code": "POISE"},
	{"key": "speed_rating", "code": "SPEED"},
	{"key": "recovery_rating", "code": "RECOVERY"},
	{"key": "capacity_rating", "code": "CHARGE"},
]
const MIN_H: float = 168.0

var _stats: Dictionary = {
	"coherence_max": 75,
	"poise_max": 74,
	"speed_rating": 65,
	"recovery_rating": 71,
	"capacity_rating": 65,
}
var _series_col: Color = DS.INK_2
var _total_pts: int = 0


func _ready() -> void:
	custom_minimum_size = Vector2(288.0, MIN_H)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_data(stats: Dictionary, palette: Dictionary, stats_pts: int = 0) -> void:
	_stats = stats.duplicate()
	_series_col = series_color_for(palette)
	_total_pts = stats_pts
	queue_redraw()


func get_total_points() -> int:
	return _total_pts


func get_series_color() -> Color:
	return _series_col


static func series_color_for(palette: Dictionary) -> Color:
	## The creature's content color, lifted so a 1.5 px stroke reads on an ink plate.
	var c: Color = palette.get("accent", DS.INK_2)
	return c.lightened(0.30)


static func normalized(raw_val: float) -> float:
	return clampf((raw_val - 22.0) / 76.0, 0.12, 1.0)


func _draw() -> void:
	if size.x < 160.0 or size.y < 120.0:
		return
	var frame := Rect2(Vector2.ZERO, size)
	DS.draw_plate(self, frame, DS.PLATE_HI, DS.HAIRLINE)
	var inner := frame.grow(-float(DS.SPACE_LG))

	# Radar (left square)
	var side: float = minf(inner.size.y, inner.size.x * 0.42)
	var center := Vector2(inner.position.x + side * 0.5, inner.get_center().y)
	var max_r: float = side * 0.5 - 2.0
	var webs := PackedVector2Array()
	webs.resize(6)
	for ring in [0.5, 1.0]:
		for i in range(5):
			var a: float = -PI * 0.5 + float(i) * (TAU / 5.0)
			webs[i] = center + Vector2(cos(a), sin(a)) * (max_r * float(ring))
		webs[5] = webs[0]
		draw_polyline(webs, DS.HAIRLINE_HI if float(ring) >= 1.0 else DS.HAIRLINE, 1.0, true)
	var pts := PackedVector2Array()
	pts.resize(5)
	for i in range(5):
		var a: float = -PI * 0.5 + float(i) * (TAU / 5.0)
		var dir := Vector2(cos(a), sin(a))
		draw_line(center, center + dir * max_r, DS.HAIRLINE, 1.0, true)
		var raw_val: float = float(_stats.get(String(STAT_KEYS[i]["key"]), 65))
		pts[i] = center + dir * (max_r * normalized(raw_val))
	draw_colored_polygon(pts, DS.alpha(_series_col, 0.28))
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, _series_col, 1.5, true)
	for p in pts:
		DS.draw_pip(self, p, 4.0, _series_col)

	# Rows (right): CAPTION label, NUM value, 4 px bar in the series color
	var rows_x: float = inner.position.x + side + float(DS.SPACE_LG)
	var rows_w: float = inner.end.x - rows_x
	var row_h: float = inner.size.y / 5.0
	for i in range(5):
		var y: float = inner.position.y + float(i) * row_h
		var raw_i: int = int(_stats.get(String(STAT_KEYS[i]["key"]), 65))
		var text_rect := Rect2(rows_x, y, rows_w, row_h - 8.0)
		DS.draw_text(self, text_rect, String(STAT_KEYS[i]["code"]), DS.Type.CAPTION, DS.INK_3)
		DS.draw_text(self, text_rect, "%d" % raw_i, DS.Type.NUM, DS.INK, HORIZONTAL_ALIGNMENT_RIGHT)
		DS.draw_bar(self, Rect2(rows_x, y + row_h - 8.0, rows_w, 4.0), normalized(float(raw_i)), _series_col)
