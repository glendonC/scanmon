class_name AbilityConstellation
extends Control
# ui-system: unified
## Evolution graph for the Studio MOVES tab, drawn only from ScanmonDS.
##
## One neutral frame (PLATE_HI plus hairline). Header: trainer rank and Resonance XP. Body: the four
## moves as a 2 x 2 grid of cells, then the two sidegrades as full-width rows. Each cell is the
## same square icon tile with an overline and a name beside it; only
## the channel glyph inside a tile carries its channel color (content). State reads from glyphs
## and words, not hues: a lock on a locked sidegrade, a check on an equipped one, a pip on an
## evolved move. Selection is the SIGNAL border. A selected sidegrade outlines the move it replaces.
## The attune control is a DSButton. Redraws on events only (no per-frame work).

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")

signal node_selected(node_info: Dictionary)
signal sidegrade_attune_requested(species_id: String, sidegrade_id: String, cost_xp: int)
signal sidegrade_revert_requested(species_id: String, slot: String)

const TILE: float = 36.0
const HEAD_H: float = 40.0
const SECTION_H: float = 24.0
const CELL_H: float = 44.0
const MIN_W: float = 280.0
const MIN_H: float = 356.0

var _blueprint: Dictionary = {}
var _mat_palette: Dictionary = {}
var _progression_store: ProgressionStoreCls = null
var _resonance_xp: int = ProgressionStoreCls.STARTING_RESONANCE_XP
var _player_rank: String = "TRAINER"

var _nodes: Array[Dictionary] = []  # 0..3 abilities, 4..5 evolution sidegrades
var _selected_idx: int = 1
var _hovered_idx: int = -1
var _attune_flash_t: float = 0.0
var _flash_tween: Tween = null

var _attune_btn: DS.DSButton = null


func _init() -> void:
	custom_minimum_size = Vector2(MIN_W, MIN_H)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	_attune_btn = DS.make_button("Attune evolution", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H_SM)
	_attune_btn.name = "EvolutionAttuneButton"
	_attune_btn.visible = false
	_attune_btn.pressed.connect(_on_attune_button_pressed)
	add_child(_attune_btn)


func _ready() -> void:
	resized.connect(_on_resized)
	mouse_exited.connect(func():
		if _hovered_idx != -1:
			_hovered_idx = -1
			queue_redraw()
	)
	_on_resized()


func set_progression_store(store: ProgressionStoreCls) -> void:
	if _progression_store == store:
		refresh_progression()
		return
	if _progression_store != null and _progression_store.progression_changed.is_connected(_on_store_progression_changed):
		_progression_store.progression_changed.disconnect(_on_store_progression_changed)
	_progression_store = store
	if _progression_store != null:
		_progression_store.progression_changed.connect(_on_store_progression_changed)
	refresh_progression()


func _on_store_progression_changed(_summary: Dictionary) -> void:
	refresh_progression()


func set_resonance_xp(xp: int, rank_title: String = "") -> void:
	_resonance_xp = maxi(0, xp)
	if not rank_title.strip_edges().is_empty():
		_player_rank = rank_title.strip_edges().to_upper()
	else:
		_player_rank = ProgressionStoreCls.compute_rank_for_xp(_resonance_xp)
	_sync_attune_button()
	queue_redraw()


func refresh_progression() -> void:
	if _progression_store != null:
		_resonance_xp = _progression_store.resonance_xp
		_player_rank = _progression_store.get_player_rank_title()
	if not _blueprint.is_empty():
		var keep_idx: int = _selected_idx
		_rebuild_nodes()
		_selected_idx = clampi(keep_idx, 0, maxi(0, _nodes.size() - 1))
		_update_node_positions()
	_sync_attune_button()
	queue_redraw()


func trigger_attunement_flash() -> void:
	## A short SIGNAL wash over the frame border, run by a tween (no _process).
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_set_flash(1.0)
	if is_inside_tree():
		_flash_tween = create_tween()
		_flash_tween.tween_method(_set_flash, 1.0, 0.0, DS.T_SLOW * 3.0)


func _set_flash(v: float) -> void:
	_attune_flash_t = v
	queue_redraw()


func get_attune_button() -> DS.DSButton:
	return _attune_btn


func set_blueprint(bp: Dictionary, select_index: int = 1) -> void:
	_blueprint = bp
	var tax: Dictionary = bp.get("taxonomy", {})
	_mat_palette = UIKit.get_material_palette(String(tax.get("dominant_material", "ceramic_mineral")))
	if _progression_store != null:
		_resonance_xp = _progression_store.resonance_xp
		_player_rank = _progression_store.get_player_rank_title()
	_rebuild_nodes()
	_selected_idx = clampi(select_index, 0, maxi(0, _nodes.size() - 1))
	_update_node_positions()
	_sync_attune_button()
	if not _nodes.is_empty():
		node_selected.emit(_nodes[_selected_idx])
	queue_redraw()


func select_node(index: int, _animate: bool = true) -> void:
	if _nodes.is_empty():
		return
	_selected_idx = clampi(index, 0, _nodes.size() - 1)
	_update_node_positions()
	_sync_attune_button()
	node_selected.emit(_nodes[_selected_idx])
	queue_redraw()


func get_selected_node() -> Dictionary:
	if _selected_idx >= 0 and _selected_idx < _nodes.size():
		return _nodes[_selected_idx]
	return {}


func get_node_info(index: int) -> Dictionary:
	return _nodes[index] if index >= 0 and index < _nodes.size() else {}


func get_node_count() -> int:
	return _nodes.size()


func get_node_rect(index: int) -> Rect2:
	if index < 0 or index >= _nodes.size():
		return Rect2()
	return _nodes[index].get("cell", Rect2())


func request_attune_selected_sidegrade() -> bool:
	var nd: Dictionary = get_selected_node()
	if nd.is_empty() or String(nd.get("kind", "")) != "evolution":
		return false
	var sp_id: String = String(nd.get("species_id", ""))
	var sg_id: String = String(nd.get("sidegrade_id", ""))
	var target_slot: String = String(nd.get("target_slot", "core_1"))
	var cost_xp: int = int(nd.get("xp_cost", ProgressionStoreCls.DEFAULT_SIDEGRADE_COST_XP))
	if bool(nd.get("equipped", false)):
		sidegrade_revert_requested.emit(sp_id, target_slot)
		return true
	if sg_id.is_empty():
		return false
	sidegrade_attune_requested.emit(sp_id, sg_id, cost_xp)
	return true


func _on_attune_button_pressed() -> void:
	request_attune_selected_sidegrade()


func _on_resized() -> void:
	_update_node_positions()
	_layout_attune_button()
	queue_redraw()


func _rebuild_nodes() -> void:
	_nodes.clear()
	var abilities: Array = _blueprint.get("abilities", [])
	var slot_labels := ["BASIC", "SKILL 1", "SKILL 2", "SIGNATURE"]
	var slot_keys := ["basic", "core_1", "core_2", "signature"]
	var species_id: String = String(_blueprint.get("species_id", _blueprint.get("specimen_id", ""))).strip_edges().to_lower()

	for i in range(4):
		var ab: Dictionary = abilities[i] if i < abilities.size() else {}
		var tags: Array = ab.get("channel_tags", ["Kinetic"])
		var primary_ch: String = String(tags[0]) if not tags.is_empty() else "Kinetic"
		var cost_pts: int = int(ab.get("budget_audit", {}).get("computed_cost_pts", 110))
		var ab_id: String = String(ab.get("ability_id", ""))
		var is_evolved_slot: bool = ab_id.begins_with("abl_evo_")
		if not is_evolved_slot and _progression_store != null:
			is_evolved_slot = not _progression_store.get_equipped_sidegrade_for_slot(species_id, slot_keys[i]).is_empty()
		_nodes.append({
			"index": i,
			"kind": "ability",
			"slot": slot_labels[i],
			"slot_key": slot_keys[i],
			"name": String(ab.get("display_name", slot_labels[i])),
			"channel": primary_ch,
			"channel_tags": tags,
			"cost_pts": cost_pts,
			"pips": clampi(int(round(float(cost_pts - 85) / 18.0)) + 1, 1, 4),
			"ability": ab,
			"is_sidegrade_active": is_evolved_slot,
			"locked": false,
			"pos": Vector2.ZERO,
		})

	var sidegrades: Array[Dictionary] = (
		_progression_store.get_evolution_sidegrades_for_species(_blueprint)
		if _progression_store != null
		else ProgressionStoreCls.build_sidegrades_for_blueprint(_blueprint)
	)
	var fallback_evos: Array = _mat_palette.get("evolutions", [])

	for e_i in range(2):
		if e_i < sidegrades.size():
			var sg: Dictionary = sidegrades[e_i]
			var unlocked: bool = bool(sg.get("unlocked", false))
			var equipped: bool = bool(sg.get("equipped", false))
			var xp_cost: int = int(sg.get("xp_cost", ProgressionStoreCls.DEFAULT_SIDEGRADE_COST_XP))
			var cost_pts: int = int(sg.get("cost_pts", 120))
			var t_slot_lbl: String = String(sg.get("slot_label", "SKILL 1" if e_i == 0 else "SIGNATURE"))
			if t_slot_lbl == "CORE 1":
				t_slot_lbl = "SKILL 1"
			elif t_slot_lbl == "CORE 2":
				t_slot_lbl = "SKILL 2"
			var replaces_n: String = String(sg.get("replaces_name", t_slot_lbl))
			var req_txt: String = (
				"Active %s sidegrade at %d pts. Swap back free at any time." % [t_slot_lbl, cost_pts]
				if equipped
				else (
					"Unlocked swap for %s at %d pts, free." % [replaces_n, cost_pts]
					if unlocked
					else "Attune with %d Resonance XP. Replaces %s at the same %d pts." % [xp_cost, replaces_n, cost_pts]
				)
			)
			_nodes.append({
				"index": 4 + e_i,
				"kind": "evolution",
				"slot": "EVOLUTION",
				"target_slot": String(sg.get("slot", "core_1" if e_i == 0 else "signature")),
				"target_slot_label": t_slot_lbl,
				"sidegrade_id": String(sg.get("sidegrade_id", "")),
				"species_id": String(sg.get("species_id", species_id)),
				"name": String(sg.get("display_name", "Evolution")),
				"replaces_name": replaces_n,
				"tag": String(sg.get("process_tag", "PROCESS")),
				"requirement": req_txt,
				"effect": String(sg.get("synergy_summary", "")),
				"reaction_chain": sg.get("reaction_chain", []),
				"channel": String(sg.get("channel", "Thermal")),
				"channel_tags": sg.get("channel_tags", ["Thermal"]),
				"cost_pts": cost_pts,
				"xp_cost": xp_cost,
				"pips": clampi(int(round(float(cost_pts - 85) / 18.0)) + 1, 1, 4),
				"unlocked": unlocked,
				"equipped": equipped,
				"attuned": equipped,
				"locked": not unlocked,
				"ability": sg.get("ability", {}),
				"pos": Vector2.ZERO,
			})
		else:
			var evo: Dictionary = fallback_evos[e_i] if e_i < fallback_evos.size() else {
				"name": "Process Evo %d" % (e_i + 1),
				"tag": "PROCESS · LOCKED",
				"requirement": "Earn Resonance XP in NYC Trainer Duels",
				"effect": "Refines physical structure through urban combat exposure.",
			}
			_nodes.append({
				"index": 4 + e_i,
				"kind": "evolution",
				"slot": "EVOLUTION",
				"target_slot": "core_1" if e_i == 0 else "signature",
				"target_slot_label": "SKILL 1" if e_i == 0 else "SIGNATURE",
				"sidegrade_id": "",
				"species_id": species_id,
				"name": String(evo.get("name", "Evolution")),
				"replaces_name": "",
				"tag": String(evo.get("tag", "PROCESS")),
				"requirement": String(evo.get("requirement", "")),
				"effect": String(evo.get("effect", "")),
				"reaction_chain": [],
				"channel": "Thermal",
				"channel_tags": [],
				"cost_pts": 0,
				"xp_cost": ProgressionStoreCls.DEFAULT_SIDEGRADE_COST_XP,
				"pips": 0,
				"unlocked": false,
				"equipped": false,
				"attuned": false,
				"locked": true,
				"ability": {},
				"pos": Vector2.ZERO,
			})


func _sync_attune_button() -> void:
	if _attune_btn == null:
		return
	var nd: Dictionary = get_selected_node()
	if nd.is_empty() or String(nd.get("kind", "")) != "evolution" or String(nd.get("sidegrade_id", "")).is_empty():
		_attune_btn.visible = false
		return
	var unlocked: bool = bool(nd.get("unlocked", false))
	var equipped: bool = bool(nd.get("equipped", false))
	var xp_cost: int = int(nd.get("xp_cost", ProgressionStoreCls.DEFAULT_SIDEGRADE_COST_XP))
	var can_afford: bool = _resonance_xp >= xp_cost
	if equipped:
		_attune_btn.kind = DS.DSButton.Kind.SECONDARY
		_attune_btn.set_caption("Attuned · restore base (free)")
	elif unlocked:
		_attune_btn.kind = DS.DSButton.Kind.SECONDARY
		_attune_btn.set_caption("Equip sidegrade (free)")
	elif can_afford:
		_attune_btn.kind = DS.DSButton.Kind.PRIMARY
		_attune_btn.set_caption("Attune evolution (%d XP)" % xp_cost)
	else:
		# Stays pressable: the studio answers with how much XP is still needed.
		_attune_btn.kind = DS.DSButton.Kind.SECONDARY
		_attune_btn.set_caption("Attune evolution (%d XP · have %d)" % [xp_cost, _resonance_xp])
	_attune_btn.visible = true
	_layout_attune_button()


func _layout_attune_button() -> void:
	if _attune_btn == null:
		return
	var w: float = maxf(size.x, MIN_W)
	var h: float = maxf(size.y, MIN_H)
	var pad: float = float(DS.SPACE_MD)
	var btn_w: float = minf(_attune_btn.custom_minimum_size.x, w - pad * 2.0)
	_attune_btn.position = Vector2(roundf((w - btn_w) * 0.5), h - pad - float(DS.BTN_H_SM))
	_attune_btn.size = Vector2(btn_w, float(DS.BTN_H_SM))


func _update_node_positions() -> void:
	## Cells: moves 0 1 / 2 3 in a 2 x 2 grid, sidegrades 4 5 in a row under a section caption.
	if _nodes.size() < 6:
		return
	var pad: float = float(DS.SPACE_MD)
	var gap: float = float(DS.SPACE_SM)
	var w: float = maxf(size.x, MIN_W)
	var cell_w: float = floorf((w - pad * 2.0 - gap) * 0.5)
	var y_moves: float = HEAD_H + 4.0 + SECTION_H
	var y_side: float = y_moves + CELL_H * 2.0 + gap + float(DS.SPACE_MD) + SECTION_H
	var origins: Array[Vector2] = [
		Vector2(pad, y_moves), Vector2(pad + cell_w + gap, y_moves),
		Vector2(pad, y_moves + CELL_H + gap), Vector2(pad + cell_w + gap, y_moves + CELL_H + gap),
		Vector2(pad, y_side), Vector2(pad, y_side + CELL_H + gap),
	]
	for i in range(6):
		# Sidegrades carry the most text (slot, state, a long name): each gets a full-width row.
		var cw: float = (w - pad * 2.0) if i >= 4 else cell_w
		var cell := Rect2(origins[i], Vector2(cw, CELL_H))
		_nodes[i]["cell"] = cell
		_nodes[i]["pos"] = Vector2(cell.position.x + 4.0 + TILE * 0.5, cell.get_center().y)


func _gui_input(event: InputEvent) -> void:
	if _nodes.is_empty():
		return
	if event is InputEventMouseMotion:
		var hit := _hit_test((event as InputEventMouseMotion).position)
		if hit != _hovered_idx:
			_hovered_idx = hit
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hit >= 0 else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var hit := _hit_test(mb.position)
			if hit >= 0:
				select_node(hit)
				accept_event()


func _hit_test(pt: Vector2) -> int:
	for i in range(_nodes.size()):
		if (_nodes[i].get("cell", Rect2()) as Rect2).has_point(pt):
			return i
	return -1


func _slot_node_index_for_target(target_slot: String) -> int:
	match target_slot:
		"basic":
			return 0
		"core_1":
			return 1
		"core_2":
			return 2
		"signature":
			return 3
		_:
			return 1


static func _fit(text: String, role: int, max_w: float) -> String:
	## Clip to max_w with a trailing ellipsis character when the text is too wide.
	if DS.text_size(text, role).x <= max_w:
		return text
	var t := text
	while t.length() > 2 and DS.text_size(t + "…", role).x > max_w:
		t = t.left(t.length() - 1)
	return t.strip_edges() + "…"


func _draw() -> void:
	if size.x <= 10.0 or size.y <= 10.0 or _nodes.size() < 6:
		return
	var w: float = size.x
	var pad: float = float(DS.SPACE_MD)
	DS.draw_plate(self, Rect2(Vector2.ZERO, size), DS.PLATE_HI, DS.HAIRLINE.lerp(DS.SIGNAL, _attune_flash_t))

	# Header: rank (left), Resonance XP (right), hairline under.
	var xp_txt: String = "%d XP" % _resonance_xp
	var xp_w: float = ceilf(DS.text_size(xp_txt, DS.Type.NUM).x)
	DS.draw_text(self, Rect2(pad, 0.0, w - pad * 3.0 - xp_w, HEAD_H), _player_rank.to_upper(), DS.Type.CAPTION, DS.INK_3)
	DS.draw_text(self, Rect2(w - pad - xp_w, 0.0, xp_w, HEAD_H), xp_txt, DS.Type.NUM, DS.INK)
	DS.draw_hairline(self, Vector2(pad, HEAD_H), Vector2(w - pad, HEAD_H))

	var c0: Rect2 = _nodes[0]["cell"]
	var c4: Rect2 = _nodes[4]["cell"]
	DS.draw_text(self, Rect2(pad, c0.position.y - SECTION_H, w - pad * 2.0, SECTION_H), "MOVES", DS.Type.CAPTION, DS.INK_3)
	DS.draw_text(self, Rect2(pad, c4.position.y - SECTION_H, w - pad * 2.0, SECTION_H), "SIDEGRADES", DS.Type.CAPTION, DS.INK_3)

	# The move a selected sidegrade would replace.
	var target_idx: int = -1
	var sel_nd: Dictionary = get_selected_node()
	if String(sel_nd.get("kind", "")) == "evolution":
		target_idx = _slot_node_index_for_target(String(sel_nd.get("target_slot", "core_1")))

	for i in range(_nodes.size()):
		_draw_cell(i, i == target_idx)


func _draw_cell(i: int, is_target: bool) -> void:
	var nd: Dictionary = _nodes[i]
	var cell: Rect2 = nd["cell"]
	var is_sel: bool = (i == _selected_idx)
	var is_hov: bool = (i == _hovered_idx)
	var is_evo: bool = String(nd.get("kind", "")) == "evolution"
	var locked: bool = bool(nd.get("locked", false))
	var equipped: bool = bool(nd.get("equipped", false))
	var evolved: bool = bool(nd.get("is_sidegrade_active", false))
	var ch: String = String(nd.get("channel", "Kinetic"))

	# The cell: selection is the SIGNAL wash and underline; the replaced move gets a SIGNAL border.
	if is_sel:
		DS.draw_plate(self, cell, DS.mix_over(DS.PLATE, DS.SIGNAL_WASH), DS.HAIRLINE)
		DS.draw_underline(self, cell, DS.SIGNAL)
	elif is_target:
		DS.draw_plate(self, cell, DS.PLATE, DS.SIGNAL)
	elif is_hov:
		DS.draw_plate(self, cell, DS.PLATE, DS.HAIRLINE_HI)

	var tile := Rect2(cell.position.x + 4.0, cell.get_center().y - TILE * 0.5, TILE, TILE)
	DS.draw_icon_tile(self, tile, DS.PLATE, DS.HAIRLINE)
	var glyph_col: Color = DS.INK_3 if (is_evo and locked) else UIKit.get_channel_color(ch).lightened(0.28)
	UIKit.draw_channel_icon(self, ch, tile.get_center(), 6.0, glyph_col, 1.5)
	var corner := Rect2(tile.end.x - 13.0, tile.position.y + 1.0, 12.0, 12.0)
	if is_evo and locked:
		DS.draw_glyph(self, "lock", corner, DS.INK_2, 1.25)
	elif is_evo and equipped:
		DS.draw_glyph(self, "check", corner, DS.INK, 1.5)
	elif evolved:
		DS.draw_pip(self, tile.position + Vector2(TILE - 6.0, 6.0), 6.0, DS.INK)

	var tx: float = tile.end.x + float(DS.SPACE_SM)
	var tw: float = cell.end.x - tx - 4.0
	var overline: String
	if is_evo:
		var state_txt: String = "ATTUNED" if equipped else ("FREE" if bool(nd.get("unlocked", false)) else "%d XP" % int(nd.get("xp_cost", 100)))
		# Slot plus state when it fits; the lock or check glyph and the attune control carry the state otherwise.
		var slot_txt: String = String(nd.get("target_slot_label", "SKILL 1")).to_upper()
		var full_txt: String = "%s · %s" % [slot_txt, state_txt]
		overline = full_txt if DS.text_size(full_txt, DS.Type.CAPTION).x <= cell.end.x - tile.end.x - float(DS.SPACE_SM) - 4.0 else slot_txt
	else:
		overline = String(nd.get("slot", "BASIC")) + (" · EVOLVED" if evolved else "")
	var cy: float = cell.get_center().y
	DS.draw_text(self, Rect2(tx, cy - 18.0, tw, 16.0), _fit(overline.to_upper(), DS.Type.CAPTION, tw), DS.Type.CAPTION, DS.INK_2 if (is_sel or is_target or equipped) else DS.INK_3)
	DS.draw_text(self, Rect2(tx, cy - 1.0, tw, 20.0), _fit(String(nd.get("name", "")), DS.Type.LABEL, tw), DS.Type.LABEL, DS.INK if (is_sel or is_hov) else DS.INK_2)
