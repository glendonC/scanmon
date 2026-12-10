class_name AffinityMatrixWidget
extends Control
# ui-system: unified
## Channel affinity tiles in the unified card family (Studio summary tab).
##
## Each tile: PLATE_HI plus hairline, an 8 px content swatch in the channel color, the channel name
## in LABEL, three square rating pips and the reaction cue in CAPTION. The channel color is content
## only (the swatch). Shows every channel in a 3-column matrix, or only the strongest few.

const DS = preload("res://ui/design_system.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

const TILE_H: float = 56.0
const COLUMNS: int = 3

var _items: Array[Dictionary] = []


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sync_min_size()


func set_data(affinities: Array[Dictionary], _palette: Dictionary = {}, top_count: int = 0) -> void:
	## top_count > 0 keeps only the strongest channels (two stars or more, at most top_count).
	var src: Array[Dictionary] = affinities.duplicate(true)
	_items.clear()
	if top_count > 0:
		src.sort_custom(func(a, b): return int(a.get("stars", 1)) > int(b.get("stars", 1)))
		for item in src:
			if int(item.get("stars", 1)) >= 2 and _items.size() < top_count:
				_items.append(item)
		if _items.is_empty() and not src.is_empty():
			_items.append(src[0])
	else:
		for item in src:
			if _items.size() < 6:
				_items.append(item)
	_sync_min_size()
	queue_redraw()


func get_item_count() -> int:
	return _items.size()


func _sync_min_size() -> void:
	var rows: int = maxi(1, int(ceil(float(_items.size()) / float(COLUMNS))))
	custom_minimum_size = Vector2(240.0, float(rows) * TILE_H + float(rows - 1) * float(DS.SPACE_SM))


func _draw() -> void:
	if _items.is_empty() or size.x < 120.0:
		return
	var gap: float = float(DS.SPACE_SM)
	var tile_w: float = floorf((size.x - gap * float(COLUMNS - 1)) / float(COLUMNS))
	for i in range(_items.size()):
		var item: Dictionary = _items[i]
		var ch: String = String(item.get("channel", "Kinetic"))
		var stars: int = clampi(int(item.get("stars", 1)), 1, 3)
		var cue: String = String(item.get("cue", "")).replace(" ZONE", "").to_upper()
		var x: float = float(i % COLUMNS) * (tile_w + gap)
		var y: float = float(i / COLUMNS) * (TILE_H + gap)
		var r := Rect2(x, y, tile_w, TILE_H)
		DS.draw_plate(self, r, DS.PLATE_HI, DS.HAIRLINE)
		var pad: float = float(DS.SPACE_SM) if tile_w < 140.0 else float(DS.SPACE_MD)
		DS.draw_pip(self, Vector2(x + pad + 4.0, y + 18.0), 8.0, UIKit.get_channel_color(ch).lightened(0.22))
		DS.draw_text(self, Rect2(x + pad + 16.0, y + 8.0, tile_w - pad * 2.0 - 16.0, 20.0), ch.capitalize(), DS.Type.LABEL, DS.INK)
		for s in range(3):
			DS.draw_pip(self, Vector2(x + pad + 3.0 + float(s) * 8.0, y + 40.0), 6.0, DS.INK_2 if s < stars else DS.TRACK)
		DS.draw_text(self, Rect2(x + pad + 26.0, y + 30.0, tile_w - pad * 2.0 - 26.0, 20.0), cue, DS.Type.CAPTION, DS.INK_3, HORIZONTAL_ALIGNMENT_RIGHT)
