class_name StatRadarWidget
extends Control
## Game-Native 5-Axis Pentagon Stat Radar + EA FC Compact Attribute Tiles (Godot 4.7.2).
##
## Replaces generic horizontal SaaS progress bars with:
##  - Left ~46%: Pokkén Tournament / Clair Obscur 5-axis pentagon radar chart
##    (COH, POI, SPD, REC, CAP) with concentric 1px tonal webs, radial spokes,
##    translucent tinted polygon fill, and luminous vertex markers.
##  - Right ~54%: EA FC / Ultimate Team-style compact 2x3 attribute tiles displaying
##    large tabular Geist Mono numerals beside micro-labels and 5-segment tactile
##    rating pips (zero horizontal SaaS sliders!).

const UIKit = preload("res://ui/ui_theme_kit.gd")

const STAT_KEYS: Array[Dictionary] = [
	{"key": "coherence_max", "code": "COH", "name": "COHERENCE"},
	{"key": "poise_max", "code": "POI", "name": "POISE"},
	{"key": "speed_rating", "code": "SPD", "name": "SPEED"},
	{"key": "recovery_rating", "code": "REC", "name": "RECOVERY"},
	{"key": "capacity_rating", "code": "CAP", "name": "CAPACITY"},
]

var _stats: Dictionary = {
	"coherence_max": 75,
	"poise_max": 74,
	"speed_rating": 65,
	"recovery_rating": 71,
	"capacity_rating": 65,
}
var _stats_pts: int = 350
var _palette: Dictionary = {}


func _ready() -> void:
	custom_minimum_size = Vector2(360, 178)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_data(stats: Dictionary, palette: Dictionary, stats_pts: int = 350) -> void:
	_stats = stats.duplicate()
	_palette = palette.duplicate()
	_stats_pts = stats_pts
	queue_redraw()


func _draw() -> void:
	if size.x < 120.0 or size.y < 100.0:
		return

	var accent: Color = UIKit.V4_ACCENT
	var field_col: Color = UIKit.V4_ACCENT
	var bg_elev: Color = UIKit.V4_SURFACE
	var bg_inset: Color = UIKit.V4_BG_DEEP
	var hairline: Color = UIKit.V4_HAIRLINE
	var ink_prim: Color = UIKit.V4_INK_PRIMARY
	var ink_mute: Color = UIKit.V4_INK_MUTED

	var mono := UIKit.font_mono()
	var mono_med := UIKit.font_mono_med()

	# =========================================================================
	# LEFT 46% - 5-AXIS PENTAGON RADAR (v4 Clean Obsidian Surface)
	# =========================================================================
	var radar_w: float = size.x * 0.45
	var radar_rect := Rect2(Vector2.ZERO, Vector2(radar_w - 8.0, size.y))
	var radar_bg := UIKit.make_box(bg_elev, hairline, 1, UIKit.V4_RADIUS_MD, 0, 0)
	draw_style_box(radar_bg, radar_rect)

	var cx: float = radar_rect.position.x + radar_rect.size.x * 0.50
	var cy: float = radar_rect.position.y + radar_rect.size.y * 0.53
	var center := Vector2(cx, cy)
	var max_r: float = minf(radar_rect.size.x * 0.34, radar_rect.size.y * 0.36)

	var angles: Array[float] = []
	for i in range(5):
		angles.append(-PI * 0.5 + float(i) * (TAU / 5.0))

	# 3 concentric pentagon webs (33% / 66% / 100%)
	for ring_frac in [0.34, 0.67, 1.0]:
		var web := PackedVector2Array()
		for i in range(5):
			var a: float = angles[i]
			web.append(center + Vector2(cos(a), sin(a)) * (max_r * ring_frac))
		web.append(web[0])
		var ring_col: Color = UIKit.V4_HAIRLINE_HI if ring_frac >= 0.99 else hairline
		draw_polyline(web, ring_col, 1.0, true)

	# 5 radial axes + outer vertex labels
	var stat_pts := PackedVector2Array()
	for i in range(5):
		var a: float = angles[i]
		var dir := Vector2(cos(a), sin(a))
		var outer := center + dir * max_r
		draw_line(center, outer, hairline, 1.0, true)

		var skey: String = String(STAT_KEYS[i]["key"])
		var code: String = String(STAT_KEYS[i]["code"])
		var raw_val: float = clampf(float(_stats.get(skey, 65)), 20.0, 100.0)
		var norm: float = clampf((raw_val - 22.0) / 76.0, 0.22, 1.0)
		stat_pts.append(center + dir * (max_r * norm))

		var lbl_r: float = max_r + 15.5
		var lpos := center + dir * lbl_r
		var tw: float = mono_med.get_string_size(code, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		var ascent: float = mono_med.get_ascent(9)
		var lx: float = lpos.x - tw * 0.5
		var ly: float = lpos.y + ascent * 0.36
		if i == 0:
			ly = lpos.y + 1.5
		draw_string(mono_med, Vector2(lx, ly), code, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink_mute)

	# Translucent stat polygon fill + crisp stroke + clean vertex dots
	draw_colored_polygon(stat_pts, Color(field_col.r, field_col.g, field_col.b, 0.22))
	var closed_stat := stat_pts.duplicate()
	closed_stat.append(stat_pts[0])
	draw_polyline(closed_stat, accent, 1.8, true)

	for pt in stat_pts:
		draw_circle(pt, 3.2, accent)
		draw_circle(pt, 1.4, ink_prim)

	draw_string(mono, Vector2(radar_rect.position.x + 10.0, radar_rect.position.y + 14.0), "STATS", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, ink_mute)

	# =========================================================================
	# RIGHT 55% - CLEAN 2x3 STAT TILES (ZERO VERTICAL COLOR STRIPES!)
	# =========================================================================
	var grid_x: float = radar_w
	var grid_w: float = size.x - grid_x
	var cols: int = 2
	var rows: int = 3
	var gap_x: float = 6.0
	var gap_y: float = 6.0
	var cell_w: float = (grid_w - gap_x * float(cols - 1)) / float(cols)
	var cell_h: float = (size.y - gap_y * float(rows - 1)) / float(rows)

	for idx in range(6):
		var col_i: int = idx % cols
		var row_i: int = idx / cols
		var rx: float = grid_x + float(col_i) * (cell_w + gap_x)
		var ry: float = float(row_i) * (cell_h + gap_y)
		var crect := Rect2(Vector2(rx, ry), Vector2(cell_w, cell_h))

		if idx < 5:
			var sdef: Dictionary = STAT_KEYS[idx]
			var val: int = int(_stats.get(sdef["key"], 65))
			var code: String = String(sdef["code"])
			var is_peak: bool = val >= 78

			var c_sb := UIKit.make_box(
				UIKit.V4_SURFACE_HI if is_peak else bg_elev,
				UIKit.V4_HAIRLINE_HI if is_peak else hairline,
				1,
				UIKit.V4_RADIUS_MD,
				0,
				0
			)
			draw_style_box(c_sb, crect)

			var num_str := "%02d" % val
			var num_y: float = ry + cell_h * 0.56
			draw_string(mono_med, Vector2(rx + 10.0, num_y), num_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, accent if is_peak else ink_prim)

			var num_w: float = mono_med.get_string_size(num_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			draw_string(mono_med, Vector2(rx + 14.0 + num_w, num_y - 2.0), code, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink_mute)

			var filled_pips: int = clampi(int(round(float(val - 35) / 11.5)), 1, 5)
			var pip_y: float = ry + cell_h - 10.0
			var pip_x0: float = rx + 10.0
			var pip_w: float = (cell_w - 20.0 - 4.0 * 3.0) / 5.0
			for p in range(5):
				var px: float = pip_x0 + float(p) * (pip_w + 3.0)
				var pcol: Color = (accent if is_peak else ink_prim) if p < filled_pips else hairline
				draw_rect(Rect2(Vector2(px, pip_y), Vector2(pip_w, 3.0)), pcol)
		else:
			var sum_sb := UIKit.make_box(bg_inset, hairline, 1, UIKit.V4_RADIUS_MD, 0, 0)
			draw_style_box(sum_sb, crect)
			var sum_str := "%d" % _stats_pts
			var num_y2: float = ry + cell_h * 0.54
			draw_string(mono_med, Vector2(rx + 10.0, num_y2), sum_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, ink_prim)
			var sw2: float = mono_med.get_string_size(sum_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
			draw_string(mono, Vector2(rx + 14.0 + sw2, num_y2 - 2.0), "PT", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink_mute)
			draw_string(mono, Vector2(rx + 10.0, ry + cell_h - 7.5), "TOTAL", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, ink_mute)
