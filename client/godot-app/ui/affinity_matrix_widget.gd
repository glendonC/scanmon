class_name AffinityMatrixWidget
extends Control
## Monster Hunter: World Hunter's Notes 6-Channel Physical Affinity Matrix (Godot 4.7.2).
##
## Displays a tight, scannable 3x2 icon matrix across Scanmon's 6 physical channels:
##   KINETIC · ELECTRIC · THERMAL · FLUID · ACOUSTIC · OPTICAL
## Each cell renders:
##  - Custom vector channel emblem (`UIKit.draw_channel_icon`)
##  - Short uppercase channel name
##  - 1 to 3 crisp diamond/star efficacy markers (filled in vivid channel accent)
##  - 2-word NYC urban reaction cue (`RUPTURE`, `WET ARC`, `STEAM`, `SOAK ZONE`,
##    `RESONATE`, `REFRACT`)

const UIKit = preload("res://ui/ui_theme_kit.gd")

var _affinities: Array[Dictionary] = []
var _palette: Dictionary = {}


func _ready() -> void:
	custom_minimum_size = Vector2(360, 130)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_data(affinities: Array[Dictionary], palette: Dictionary) -> void:
	_affinities = affinities.duplicate(true)
	_palette = palette.duplicate()
	queue_redraw()


func _draw() -> void:
	if size.x < 120.0 or size.y < 80.0 or _affinities.is_empty():
		return

	var bg_elev: Color = UIKit.V4_SURFACE
	var bg_inset: Color = UIKit.V4_BG_DEEP
	var hairline: Color = UIKit.V4_HAIRLINE
	var ink_prim: Color = UIKit.V4_INK_PRIMARY
	var ink_mute: Color = UIKit.V4_INK_MUTED

	var mono := UIKit.font_mono()
	var mono_med := UIKit.font_mono_med()

	# Crisp top micro-header
	var hdr_h: float = 16.0
	draw_string(mono_med, Vector2(0.0, 10.5), "AFFINITIES", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink_mute)
	var rhs_txt := "STRENGTHS"
	var rhs_w: float = mono.get_string_size(rhs_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	draw_string(mono, Vector2(size.x - rhs_w, 10.0), rhs_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, ink_mute)

	var cols: int = 3
	var rows: int = 2
	var gap_x: float = 6.0
	var gap_y: float = 6.0
	var cell_w: float = (size.x - gap_x * float(cols - 1)) / float(cols)
	var cell_h: float = (size.y - hdr_h - gap_y * float(rows - 1)) / float(rows)

	for i in range(mini(_affinities.size(), 6)):
		var item: Dictionary = _affinities[i]
		var ch: String = String(item.get("channel", "Kinetic"))
		var short_lbl: String = String(item.get("short", ch.to_upper()))
		var stars: int = clampi(int(item.get("stars", 1)), 1, 3)
		var cue: String = String(item.get("cue", "REACT"))
		var ch_col: Color = UIKit.get_channel_color(ch).lightened(0.22)

		var col_i: int = i % cols
		var row_i: int = i / cols
		var rx: float = float(col_i) * (cell_w + gap_x)
		var ry: float = hdr_h + float(row_i) * (cell_h + gap_y)
		var crect := Rect2(Vector2(rx, ry), Vector2(cell_w, cell_h))

		# Clean v4 neutral surfaces - zero vertical color stripes, zero rainbow borders!
		var cell_bg: Color = UIKit.V4_SURFACE_HI if stars == 3 else (bg_elev if stars == 2 else bg_inset)
		var cell_border: Color = UIKit.V4_HAIRLINE_HI if stars == 3 else hairline
		var sb := UIKit.make_box(cell_bg, cell_border, 1, UIKit.V4_RADIUS_MD, 0, 0)
		draw_style_box(sb, crect)

		# Vector channel icon on top-left
		var icon_c := Vector2(rx + 15.0, ry + 15.0)
		UIKit.draw_channel_icon(self, ch, icon_c, 5.6, ch_col if stars >= 2 else ink_mute, 1.35)

		# Channel name beside icon
		draw_string(
			mono_med,
			Vector2(rx + 25.0, ry + 18.5),
			short_lbl,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			9,
			ink_prim if stars >= 2 else ink_mute
		)

		# 1-3 crisp efficacy star ratings on bottom-left
		var star_y: float = ry + cell_h - 11.5
		for s in range(3):
			var sx: float = rx + 13.0 + float(s) * 10.5
			var lit: bool = s < stars
			var scol: Color = ch_col if lit else hairline
			_draw_efficacy_star(Vector2(sx, star_y), 3.4 if lit else 2.5, scol, lit)

		# 2-word reaction cue on bottom-right
		var cue_w: float = mono_med.get_string_size(cue, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		var cue_col: Color = ink_prim if stars == 3 else ink_mute
		draw_string(mono_med, Vector2(rx + cell_w - cue_w - 8.0, star_y + 3.0), cue, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, cue_col)


func _draw_efficacy_star(c: Vector2, r: float, col: Color, filled: bool) -> void:
	if filled:
		var pts := PackedVector2Array([
			c + Vector2(0.0, -r),
			c + Vector2(r * 0.36, -r * 0.36),
			c + Vector2(r, 0.0),
			c + Vector2(r * 0.36, r * 0.36),
			c + Vector2(0.0, r),
			c + Vector2(-r * 0.36, r * 0.36),
			c + Vector2(-r, 0.0),
			c + Vector2(-r * 0.36, -r * 0.36),
		])
		draw_colored_polygon(pts, col)
	else:
		UIKit.draw_specimen_glyph(self, "diamond", c, r, col, 1.0, 0.0, false)
