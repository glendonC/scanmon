class_name AbilityConstellation
extends Control
## Interactive Game-Native Astrolabe Ability Constellation & Live Evolution
## Sidegrade Attunement Graph (Godot 4.7.2 custom _draw()).
##
## Visual grammar grounded in verified `interfaceingame.com` references:
##  - Star Wars Jedi: Fallen Order: concentric orbital arcs & graduated astrolabe rings
##  - Ghost of Tsushima: centered geometric diamond/circle hierarchy & bold singular focus halo
##  - Destiny 2: rotated 45 deg diamond ability nodes & architectural hairline traces
##  - Control: dot-tier rank pips & luminous selection reticle
##
## Seamlessly harmonizes onto the active Material-Family tonal drawer palette (zero stark white!).
## Renders Central Material Order Core + 4 compiled `ability_dag.v1` diamond nodes
## (BASIC, CORE 1, CORE 2, SIGNATURE) + 2 circular interactive Evolution Sidegrade medallions
## (strict 1000-pt horizontal swaps with live Resonance XP pill & radiant gold/emerald filaments!).

const UIKit = preload("res://ui/ui_theme_kit.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")

const GOLD_RADIANT: Color = Color("#E0A024")
const GOLD_BRIGHT: Color = Color("#FFD96A")
const EMERALD_RADIANT: Color = Color("#24B37E")
const EMERALD_BRIGHT: Color = Color("#6CECC0")

signal node_selected(node_info: Dictionary)
signal sidegrade_attune_requested(species_id: String, sidegrade_id: String, cost_xp: int)
signal sidegrade_revert_requested(species_id: String, slot: String)

var _blueprint: Dictionary = {}
var _mat_palette: Dictionary = {}
var _progression_store: ProgressionStoreCls = null
var _resonance_xp: int = ProgressionStoreCls.STARTING_RESONANCE_XP
var _player_rank: String = "TRAINER"

var _nodes: Array[Dictionary] = []  # 0..3 compiled abilities, 4..5 interactive evolution sidegrades
var _selected_idx: int = 1            # Default highlight CORE 1
var _hovered_idx: int = -1

var _focus_pos: Vector2 = Vector2.ZERO
var _focus_initialized: bool = false
var _focus_pulse: float = 0.0
var _attune_flash_t: float = 0.0
var _focus_tween: Tween = null

var _attune_btn: Button = null


func _ready() -> void:
	custom_minimum_size = Vector2(300, 268)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(_on_resized)
	_build_attune_button()


func _build_attune_button() -> void:
	if _attune_btn != null:
		return
	_attune_btn = Button.new()
	_attune_btn.name = "EvolutionAttunePillButton"
	_attune_btn.visible = false
	_attune_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_attune_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_attune_btn.add_theme_font_override("font", UIKit.font_mono_med())
	_attune_btn.add_theme_font_size_override("font_size", 9)
	_attune_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_attune_btn.pressed.connect(_on_attune_button_pressed)
	add_child(_attune_btn)
	_layout_attune_button()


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
		if _selected_idx >= 0 and _selected_idx < _nodes.size():
			_focus_pos = _nodes[_selected_idx]["pos"]
			_focus_initialized = true
	_sync_attune_button()
	queue_redraw()


func trigger_attunement_flash() -> void:
	_attune_flash_t = 1.0
	queue_redraw()


func get_attune_button() -> Button:
	return _attune_btn


func set_blueprint(bp: Dictionary, select_index: int = 1) -> void:
	_blueprint = bp
	var tax: Dictionary = bp.get("taxonomy", {})
	var dom_mat: String = String(tax.get("dominant_material", "ceramic_mineral"))
	_mat_palette = UIKit.get_material_palette(dom_mat)
	if _progression_store != null:
		_resonance_xp = _progression_store.resonance_xp
		_player_rank = _progression_store.get_player_rank_title()
	_rebuild_nodes()
	_selected_idx = clampi(select_index, 0, maxi(0, _nodes.size() - 1))
	_focus_initialized = false
	_update_node_positions()
	_sync_attune_button()
	if not _nodes.is_empty():
		_focus_pos = _nodes[_selected_idx]["pos"]
		_focus_initialized = true
		node_selected.emit(_nodes[_selected_idx])
	queue_redraw()


func select_node(index: int, animate: bool = true) -> void:
	if _nodes.is_empty():
		return
	var clamped: int = clampi(index, 0, _nodes.size() - 1)
	_selected_idx = clamped
	_update_node_positions()
	var target_pos: Vector2 = _nodes[clamped]["pos"]
	if animate and is_inside_tree() and _focus_initialized:
		if _focus_tween != null and _focus_tween.is_valid():
			_focus_tween.kill()
		_focus_tween = create_tween()
		_focus_tween.set_trans(Tween.TRANS_EXPO)
		_focus_tween.set_ease(Tween.EASE_OUT)
		_focus_tween.tween_method(_set_focus_pos, _focus_pos, target_pos, 0.24)
	else:
		if _focus_tween != null and _focus_tween.is_valid():
			_focus_tween.kill()
		_focus_pos = target_pos
		_focus_initialized = true
	_sync_attune_button()
	node_selected.emit(_nodes[clamped])
	queue_redraw()


func get_selected_node() -> Dictionary:
	if _selected_idx >= 0 and _selected_idx < _nodes.size():
		return _nodes[_selected_idx]
	return {}


func get_node_count() -> int:
	return _nodes.size()


func request_attune_selected_sidegrade() -> bool:
	var nd: Dictionary = get_selected_node()
	if nd.is_empty() or String(nd.get("kind", "")) != "evolution":
		return false
	var sp_id: String = String(nd.get("species_id", ""))
	var sg_id: String = String(nd.get("sidegrade_id", ""))
	var target_slot: String = String(nd.get("target_slot", "core_1"))
	var is_equipped: bool = bool(nd.get("equipped", false))
	var cost_xp: int = int(nd.get("xp_cost", ProgressionStoreCls.DEFAULT_SIDEGRADE_COST_XP))
	if is_equipped:
		sidegrade_revert_requested.emit(sp_id, target_slot)
		return true
	if sg_id.is_empty():
		return false
	sidegrade_attune_requested.emit(sp_id, sg_id, cost_xp)
	return true


func _on_attune_button_pressed() -> void:
	request_attune_selected_sidegrade()


func _set_focus_pos(p: Vector2) -> void:
	_focus_pos = p
	queue_redraw()


func _on_resized() -> void:
	if _focus_tween != null and _focus_tween.is_valid():
		_focus_tween.kill()
	_update_node_positions()
	_layout_attune_button()
	if _selected_idx >= 0 and _selected_idx < _nodes.size():
		_focus_pos = _nodes[_selected_idx]["pos"]
		_focus_initialized = true
	queue_redraw()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _attune_flash_t > 0.0:
		_attune_flash_t = maxf(0.0, _attune_flash_t - delta * 1.45)
	_focus_pulse = fmod(_focus_pulse + delta * 2.4, TAU)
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
		var pips: int = clampi(int(round(float(cost_pts - 85) / 18.0)) + 1, 1, 4)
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
			"pips": pips,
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
				"Active %s sidegrade (%d pts exact parity) — swap back free anytime" % [t_slot_lbl, cost_pts]
				if equipped
				else (
					"Unlocked horizontal swap for %s (%d pts · FREE)" % [replaces_n, cost_pts]
					if unlocked
					else "Attune with %d Resonance XP · replaces %s at exact %d-pt parity" % [xp_cost, replaces_n, cost_pts]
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
	var can_afford: bool = (_resonance_xp >= xp_cost)

	var bg_col: Color
	var hov_col: Color
	var border_col: Color
	var fg_col: Color = Color.WHITE

	if equipped:
		_attune_btn.text = "ATTUNED · RESTORE BASE (FREE)"
		bg_col = UIKit.V4_SURFACE_HI
		hov_col = UIKit.V4_SURFACE_HI.lightened(0.08)
		border_col = UIKit.V4_SEM_GOOD
	elif unlocked:
		_attune_btn.text = "EQUIP SIDEGRADE (FREE)"
		bg_col = UIKit.V4_SURFACE_HI
		hov_col = UIKit.V4_SURFACE_HI.lightened(0.08)
		border_col = UIKit.V4_SEM_GOOD
	elif can_afford:
		_attune_btn.text = "ATTUNE EVOLUTION (%d XP)" % xp_cost
		bg_col = UIKit.V4_INK_PRIMARY
		hov_col = Color.WHITE
		border_col = UIKit.V4_INK_PRIMARY
		fg_col = UIKit.V4_BG_DEEP
	else:
		_attune_btn.text = "ATTUNE EVOLUTION (%d XP · HAVE %d)" % [xp_cost, _resonance_xp]
		bg_col = UIKit.V4_SURFACE
		hov_col = UIKit.V4_SURFACE_HI
		border_col = UIKit.V4_HAIRLINE
		fg_col = UIKit.V4_INK_MUTED

	_attune_btn.add_theme_color_override("font_color", fg_col)
	_attune_btn.add_theme_color_override("font_hover_color", UIKit.V4_BG_DEEP if (not equipped and not unlocked and can_afford) else UIKit.V4_INK_PRIMARY)
	_attune_btn.add_theme_color_override("font_pressed_color", UIKit.V4_BG_DEEP if (not equipped and not unlocked and can_afford) else UIKit.V4_INK_PRIMARY)
	_attune_btn.add_theme_stylebox_override("normal", UIKit.make_box(bg_col, border_col, 1, UIKit.V4_RADIUS_SM, 14, 4))
	_attune_btn.add_theme_stylebox_override("hover", UIKit.make_box(hov_col, UIKit.V4_HAIRLINE_HI, 1, UIKit.V4_RADIUS_SM, 14, 4))
	_attune_btn.add_theme_stylebox_override("pressed", UIKit.make_box(bg_col.darkened(0.10), UIKit.V4_HAIRLINE_HI, 1, UIKit.V4_RADIUS_SM, 14, 4))
	_attune_btn.visible = true
	_layout_attune_button()


func _layout_attune_button() -> void:
	if _attune_btn == null:
		return
	var w: float = maxf(size.x, 300.0)
	var h: float = maxf(size.y, 268.0)
	var f := UIKit.font_mono_med()
	var tw: float = f.get_string_size(_attune_btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	var btn_w: float = clampf(tw + 32.0, 178.0, w - 20.0)
	var btn_h: float = 25.0
	_attune_btn.position = Vector2((w - btn_w) * 0.5, h - btn_h - 8.0)
	_attune_btn.size = Vector2(btn_w, btn_h)


func _update_node_positions() -> void:
	if _nodes.size() < 6:
		return
	var w: float = maxf(size.x, 300.0)
	var h: float = maxf(size.y, 268.0)
	var cx: float = w * 0.50
	var cy: float = h * 0.465
	var dx_ab: float = minf(w * 0.205, 102.0)
	var dy_top: float = minf(h * 0.195, 50.0)
	var dy_bot: float = minf(h * 0.175, 44.0)
	var dx_evo: float = minf(w * 0.395, maxf(114.0, w * 0.415 - 12.0))

	# 0: BASIC (top-left), 1: CORE 1 (top-right), 2: CORE 2 (bottom-left), 3: SIGNATURE (bottom-right)
	_nodes[0]["pos"] = Vector2(cx - dx_ab, cy - dy_top)
	_nodes[1]["pos"] = Vector2(cx + dx_ab, cy - dy_top)
	_nodes[2]["pos"] = Vector2(cx - dx_ab, cy + dy_bot)
	_nodes[3]["pos"] = Vector2(cx + dx_ab, cy + dy_bot)
	# 4 & 5: Outer orbital interactive Evolution Sidegrade medallions
	_nodes[4]["pos"] = Vector2(cx - dx_evo, cy)
	_nodes[5]["pos"] = Vector2(cx + dx_evo, cy)


func _gui_input(event: InputEvent) -> void:
	if _nodes.is_empty():
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var prev := _hovered_idx
		_hovered_idx = _hit_test(mm.position)
		if _hovered_idx != prev:
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var hit := _hit_test(mb.position)
			if hit >= 0:
				select_node(hit)
				accept_event()


func _hit_test(pt: Vector2) -> int:
	_update_node_positions()
	var best_idx: int = -1
	var best_d: float = 34.0
	for i in range(_nodes.size()):
		var p: Vector2 = _nodes[i]["pos"]
		var d: float = pt.distance_to(p)
		if d < best_d:
			best_d = d
			best_idx = i
	return best_idx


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


func _draw() -> void:
	if size.x <= 10.0 or size.y <= 10.0 or _nodes.size() < 6:
		return
	_update_node_positions()

	var pal: Dictionary = _mat_palette if not _mat_palette.is_empty() else UIKit.get_material_palette("ceramic_mineral")
	var w: float = size.x
	var h: float = size.y
	var cx: float = w * 0.50
	var cy: float = h * 0.465
	var center := Vector2(cx, cy)

	var raw_accent: Color = pal.get("accent", Color("#C85631"))
	var field_col: Color = pal.get("field", Color("#DE7A56"))
	var accent: Color = raw_accent.lightened(0.24)
	var bg_inset: Color = UIKit.V3_OBSIDIAN
	var bg_elev: Color = UIKit.V3_SURFACE_HI
	var hairline: Color = UIKit.V3_HAIRLINE_HI
	var ink_prim: Color = UIKit.V3_IVORY
	var ink_sec: Color = UIKit.V3_IVORY_SOFT
	var ink_mute: Color = UIKit.V3_MUTED
	var glyph_kind: String = String(pal.get("glyph_kind", "diamond"))

	var hairline_soft := Color(hairline.r, hairline.g, hairline.b, 0.65)
	var pulse_01: float = 0.5 + 0.5 * sin(_focus_pulse)
	var gold_em_col: Color = GOLD_BRIGHT.lerp(EMERALD_BRIGHT, pulse_01 * 0.45)

	# 1. Clean v4 Obsidian Skill Tree Container (no spacey astrolabe noise)
	var plate_bg := UIKit.V4_SURFACE
	var plate_border := UIKit.V4_HAIRLINE.lerp(GOLD_BRIGHT, _attune_flash_t * 0.70)
	var bg_sb := UIKit.make_box(plate_bg, plate_border, 1, UIKit.V4_RADIUS_MD, 0, 0)
	draw_style_box(bg_sb, Rect2(Vector2.ZERO, size))

	if _attune_flash_t > 0.01:
		draw_circle(center, minf(w, h) * (0.24 + (1.0 - _attune_flash_t) * 0.18), Color(GOLD_BRIGHT.r, GOLD_BRIGHT.g, GOLD_BRIGHT.b, 0.20 * _attune_flash_t))

	var mono := UIKit.font_mono()
	var mono_med := UIKit.font_mono_med()
	var reg := UIKit.font_regular()

	# 1B. Top Corner Header: Trainer Rank (top-left) + XP Badge (top-right)
	draw_string(mono_med, Vector2(12.0, 20.0), _player_rank, HORIZONTAL_ALIGNMENT_LEFT, w * 0.52, 8, ink_mute)

	var xp_txt: String = "%d XP" % _resonance_xp
	var xp_tw: float = mono_med.get_string_size(xp_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	var pill_w: float = xp_tw + 18.0
	var pill_h: float = 19.0
	var pill_rect := Rect2(Vector2(w - pill_w - 8.0, 7.0), Vector2(pill_w, pill_h))
	draw_style_box(UIKit.make_box(UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE_HI, 1, UIKit.V4_RADIUS_SM, 0, 0), pill_rect)
	draw_string(mono_med, Vector2(pill_rect.position.x + 9.0, pill_rect.position.y + 13.0), xp_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink_prim)

	# 2. Single quiet structural guide ring (clean, calm - no astrolabe ticks or cross-axes)
	var r_mid: float = minf(w * 0.235, h * 0.34)
	draw_arc(center, r_mid, 0.0, TAU, 56, Color(hairline.r, hairline.g, hairline.b, 0.26), 1.0, true)

	# 3. Hairline traces from Center Core -> 4 compiled abilities
	for i in range(4):
		var np: Vector2 = _nodes[i]["pos"]
		var is_sel: bool = (i == _selected_idx)
		var is_hov: bool = (i == _hovered_idx)
		var is_evolved: bool = bool(_nodes[i].get("is_sidegrade_active", false))
		var ch_col: Color = UIKit.get_channel_color(String(_nodes[i]["channel"]))
		var line_col: Color = gold_em_col if is_evolved else (accent if is_sel else (ch_col if is_hov else hairline.darkened(0.08)))
		var line_w: float = 2.1 if (is_sel or is_evolved) else 1.15
		var dir := (np - center).normalized()
		var p_start := center + dir * 19.0
		var p_end := np - dir * 15.5
		draw_line(p_start, p_end, line_col, line_w, true)
		var mid_pt := p_start.lerp(p_end, 0.48)
		draw_circle(mid_pt, 2.6 if (is_sel or is_evolved) else 1.8, line_col)

	# 4. Orbital & Pulsing Constellation Filaments between abilities <-> 2 Evolution Sidegrade medallions!
	var dash_col := Color(ink_mute.r, ink_mute.g, ink_mute.b, 0.45)
	_draw_dashed_line(_nodes[0]["pos"] + Vector2(-12, 7), _nodes[4]["pos"] + Vector2(12, -5), dash_col, 3.5, 3.5)
	_draw_dashed_line(_nodes[2]["pos"] + Vector2(-12, -7), _nodes[4]["pos"] + Vector2(12, 5), dash_col, 3.5, 3.5)
	_draw_dashed_line(_nodes[1]["pos"] + Vector2(12, 7), _nodes[5]["pos"] + Vector2(-12, -5), dash_col, 3.5, 3.5)
	_draw_dashed_line(_nodes[3]["pos"] + Vector2(12, -7), _nodes[5]["pos"] + Vector2(-12, 5), dash_col, 3.5, 3.5)

	for e_i in range(4, 6):
		var evo_nd: Dictionary = _nodes[e_i]
		var is_attuned: bool = bool(evo_nd.get("equipped", false))
		var is_unlocked: bool = bool(evo_nd.get("unlocked", false))
		var is_sel_e: bool = (e_i == _selected_idx)
		if is_attuned or is_unlocked or is_sel_e:
			var target_idx: int = _slot_node_index_for_target(String(evo_nd.get("target_slot", "core_1" if e_i == 4 else "signature")))
			var ep: Vector2 = evo_nd["pos"]
			var tp: Vector2 = _nodes[target_idx]["pos"]
			if is_attuned:
				# Radiant pulsing gold/emerald filament linking attuned sidegrade -> Core -> target slot!
				var fil_col: Color = GOLD_RADIANT.lerp(EMERALD_RADIANT, 0.25 + pulse_01 * 0.55)
				var halo_col := Color(fil_col.r, fil_col.g, fil_col.b, 0.28 + pulse_01 * 0.20)
				if e_i == 4 and target_idx == 1:
					# Route smoothly through Order Core so it never cuts awkwardly across top-left node!
					draw_line(ep, center, halo_col, 4.4, true)
					draw_line(center, tp, halo_col, 4.4, true)
					draw_line(ep, center, fil_col, 1.9, true)
					draw_line(center, tp, fil_col, 1.9, true)
					var travel_t: float = fmod(_focus_pulse / TAU, 1.0)
					var bead_p: Vector2 = ep.lerp(center, travel_t * 2.0) if travel_t < 0.5 else center.lerp(tp, (travel_t - 0.5) * 2.0)
					draw_circle(bead_p, 3.0, GOLD_BRIGHT)
				else:
					draw_line(ep, tp, halo_col, 4.4, true)
					draw_line(ep, tp, fil_col, 1.9, true)
					var travel_t2: float = fmod(_focus_pulse / TAU + 0.5, 1.0)
					draw_circle(ep.lerp(tp, travel_t2), 3.0, EMERALD_BRIGHT)
			elif is_unlocked:
				var u_col := Color(EMERALD_RADIANT.r, EMERALD_RADIANT.g, EMERALD_RADIANT.b, 0.55)
				_draw_dashed_line(ep, center if (e_i == 4 and target_idx == 1) else tp, u_col, 5.0, 3.0)
			elif is_sel_e:
				var p_col := Color(GOLD_RADIANT.r, GOLD_RADIANT.g, GOLD_RADIANT.b, 0.50)
				_draw_dashed_line(ep, center if (e_i == 4 and target_idx == 1) else tp, p_col, 4.5, 3.5)

	# 5. Central Material Order Core Medallion (double diamond + order glyph)
	var any_attuned: bool = bool(_nodes[4].get("equipped", false)) or bool(_nodes[5].get("equipped", false))
	var core_edge: Color = gold_em_col if any_attuned else accent
	UIKit.draw_specimen_glyph(self, "diamond", center, 19.0, bg_elev, 1.0, 0.0, true)
	UIKit.draw_specimen_glyph(self, "diamond", center, 19.0, core_edge, 1.6, 0.0, false)
	UIKit.draw_specimen_glyph(self, "diamond", center, 13.5, Color(core_edge.r, core_edge.g, core_edge.b, 0.25), 1.0, 0.0, false)
	UIKit.draw_specimen_glyph(self, glyph_kind, center, 6.8, core_edge, 1.4, 0.0, true)

	var core_lbl := "CORE"
	var core_w := mono_med.get_string_size(core_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
	draw_string(mono_med, Vector2(cx - core_w * 0.5, cy + 28.5), core_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, ink_mute)

	# 6. Luminous Animated Selection Halo (tracks active node)
	if _focus_initialized:
		var pulse_r: float = 19.5 + sin(_focus_pulse) * 1.5
		var is_evo_sel: bool = _selected_idx >= 4
		var sel_nd: Dictionary = _nodes[_selected_idx]
		var ring_col: Color = accent
		if is_evo_sel:
			if bool(sel_nd.get("equipped", false)):
				ring_col = gold_em_col
			elif bool(sel_nd.get("unlocked", false)):
				ring_col = EMERALD_RADIANT
			else:
				ring_col = GOLD_RADIANT
		draw_circle(_focus_pos, pulse_r - 2.0, Color(ring_col.r, ring_col.g, ring_col.b, 0.12))
		if is_evo_sel:
			draw_arc(_focus_pos, pulse_r - 2.5, 0.0, TAU, 32, Color(ring_col.r, ring_col.g, ring_col.b, 0.78), 1.5, true)
		else:
			UIKit.draw_specimen_glyph(self, "diamond", _focus_pos, pulse_r - 1.0, Color(ring_col.r, ring_col.g, ring_col.b, 0.55), 1.5, 0.0, false)

	# 7. Draw 4 Compiled Rotated 45° Diamond Ability Nodes
	for i in range(4):
		var nd: Dictionary = _nodes[i]
		var p: Vector2 = nd["pos"]
		var is_sel: bool = (i == _selected_idx)
		var is_hov: bool = (i == _hovered_idx)
		var is_evolved: bool = bool(nd.get("is_sidegrade_active", false))
		var ch: String = String(nd["channel"])
		var ch_col: Color = UIKit.get_channel_color(ch)
		var node_r: float = 14.0 if is_sel else (13.0 if is_hov else 12.0)

		if is_evolved:
			UIKit.draw_specimen_glyph(self, "diamond", p, node_r + 3.4, Color(gold_em_col.r, gold_em_col.g, gold_em_col.b, 0.65), 1.35, 0.0, false)

		if is_sel:
			UIKit.draw_specimen_glyph(self, "diamond", p, node_r, gold_em_col if is_evolved else accent, 1.0, 0.0, true)
			UIKit.draw_specimen_glyph(self, "diamond", p, node_r - 2.5, Color(1, 1, 1, 0.32), 1.0, 0.0, false)
			UIKit.draw_channel_icon(self, ch, p, 4.9, UIKit.V3_OBSIDIAN if is_evolved else UIKit.WHITE_PRIMARY, 1.35)
		else:
			UIKit.draw_specimen_glyph(self, "diamond", p, node_r, bg_elev.lerp(GOLD_RADIANT, 0.16 if is_evolved else 0.0), 1.0, 0.0, true)
			UIKit.draw_specimen_glyph(self, "diamond", p, node_r, gold_em_col if is_evolved else (ch_col.lightened(0.18) if is_hov else Color(ch_col.r, ch_col.g, ch_col.b, 0.65)), 1.4, 0.0, false)
			UIKit.draw_channel_icon(self, ch, p, 4.6, ch_col.lightened(0.24), 1.3)

		# Dot-tier rank pips (Control-inspired micro rank markers)
		var pips: int = int(nd["pips"])
		var pip_y: float = p.y - node_r - 5.5 if i < 2 else p.y + node_r + 31.5
		var pip_span: float = float(pips - 1) * 5.0
		for pk in range(pips):
			var px: float = p.x - pip_span * 0.5 + float(pk) * 5.0
			draw_circle(Vector2(px, pip_y), 1.6, gold_em_col if is_evolved else (accent if is_sel else ch_col.lightened(0.18)))

		# Slot eyebrow + ability name
		var slot_str: String = String(nd["slot"]) + (" ✦" if is_evolved else "")
		var ab_name: String = String(nd["name"])
		if ab_name.length() > 16:
			ab_name = ab_name.left(15) + "…"
		var slot_w := mono_med.get_string_size(slot_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		var name_w := reg.get_string_size(ab_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var label_y_slot: float = p.y + node_r + 10.5
		var label_y_name: float = label_y_slot + 11.5

		draw_string(mono_med, Vector2(p.x - slot_w * 0.5, label_y_slot), slot_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, gold_em_col if is_evolved else (accent if is_sel else ink_mute))
		draw_string(reg, Vector2(p.x - name_w * 0.5, label_y_name), ab_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ink_prim if is_sel else ink_sec)

	# 8. Draw 2 Circular Interactive Evolution Sidegrade Medallions (Radiant Gold/Emerald when attuned!)
	for e_i in range(4, 6):
		var nd: Dictionary = _nodes[e_i]
		var p: Vector2 = nd["pos"]
		var is_sel: bool = (e_i == _selected_idx)
		var is_hov: bool = (e_i == _hovered_idx)
		var is_attuned: bool = bool(nd.get("equipped", false))
		var is_unlocked: bool = bool(nd.get("unlocked", false))
		var ch: String = String(nd.get("channel", "Thermal"))
		var ch_col: Color = UIKit.get_channel_color(ch)
		var evo_r: float = 13.5 if (is_attuned or is_sel) else 12.2

		if is_attuned:
			# Warm radiant gold/emerald aura + luminous core!
			var aura_r: float = evo_r + 4.0 + pulse_01 * 2.2
			draw_circle(p, aura_r, Color(GOLD_BRIGHT.r, GOLD_BRIGHT.g, GOLD_BRIGHT.b, 0.22 + pulse_01 * 0.10))
			draw_circle(p, evo_r, GOLD_RADIANT.lerp(EMERALD_RADIANT, 0.22 + pulse_01 * 0.20))
			draw_arc(p, evo_r + 2.2, 0.0, TAU, 28, EMERALD_BRIGHT.lerp(GOLD_BRIGHT, pulse_01), 1.4, true)
			draw_arc(p, evo_r - 2.6, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.45), 1.0, true)
			UIKit.draw_channel_icon(self, ch, p, 4.8, UIKit.WHITE_PRIMARY, 1.3)
		elif is_unlocked:
			# Unlocked & free to swap anytime (emerald accent ring)
			draw_circle(p, evo_r, bg_elev.lerp(EMERALD_RADIANT, 0.22 if is_sel else 0.12))
			draw_arc(p, evo_r, 0.0, TAU, 28, EMERALD_BRIGHT, 1.6, true)
			draw_arc(p, evo_r - 3.2, 0.0, TAU, 20, Color(EMERALD_BRIGHT.r, EMERALD_BRIGHT.g, EMERALD_BRIGHT.b, 0.42), 1.0, true)
			UIKit.draw_channel_icon(self, ch, p, 4.4, EMERALD_BRIGHT, 1.25)
		else:
			# Locked sidegrade ready to attune with Resonance XP
			var can_afford: bool = _resonance_xp >= int(nd.get("xp_cost", ProgressionStoreCls.DEFAULT_SIDEGRADE_COST_XP))
			var edge_col: Color = GOLD_BRIGHT if (is_sel or (can_afford and is_hov)) else (ink_sec if is_hov else ink_mute)
			draw_circle(p, evo_r, bg_elev if is_sel else bg_inset)
			_draw_dashed_circle(p, evo_r, 16, edge_col)
			draw_arc(p, evo_r - 3.4, 0.0, TAU, 20, Color(edge_col.r, edge_col.g, edge_col.b, 0.45), 1.0, true)
			UIKit.draw_channel_icon(self, ch, p, 4.2, ch_col.lightened(0.24) if (is_sel or is_hov) else edge_col, 1.2)

		var evo_name: String = String(nd["name"])
		var short_evo: String = evo_name.split(" ")[0] if evo_name.length() > 11 else evo_name
		var tag_str: String = "✦ ATTUNED" if is_attuned else ("FREE" if is_unlocked else ("%d XP" % int(nd.get("xp_cost", 100))))
		var tag_col: Color = EMERALD_BRIGHT if (is_attuned or is_unlocked) else (GOLD_BRIGHT if is_sel else ink_mute)
		var tw := mono_med.get_string_size(tag_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		var nw := mono_med.get_string_size(short_evo.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		var tx: float
		var nx: float
		if e_i == 4:
			tx = maxf(6.0, p.x - tw * 0.5)
			nx = maxf(6.0, p.x - nw * 0.5)
		else:
			tx = minf(w - 6.0 - tw, p.x - tw * 0.5)
			nx = minf(w - 6.0 - nw, p.x - nw * 0.5)

		draw_string(mono_med, Vector2(tx, p.y - evo_r - 10.5), tag_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, tag_col)
		draw_string(mono_med, Vector2(nx, p.y + evo_r + 12.5), short_evo.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, ink_prim if (is_sel or is_attuned) else ink_mute)


func _draw_dashed_line(a: Vector2, b: Vector2, col: Color, dash_len: float = 4.0, gap_len: float = 4.0) -> void:
	var total: float = a.distance_to(b)
	if total <= 1.0:
		return
	var dir := (b - a) / total
	var dist: float = 0.0
	while dist < total:
		var seg_end := minf(dist + dash_len, total)
		draw_line(a + dir * dist, a + dir * seg_end, col, 1.0, true)
		dist += dash_len + gap_len


func _draw_dashed_arc(center: Vector2, radius: float, start_a: float, end_a: float, segments: int, col: Color) -> void:
	var step: float = (end_a - start_a) / float(segments)
	for i in range(0, segments, 2):
		var a0 := start_a + float(i) * step
		var a1 := minf(start_a + float(i + 1) * step, end_a)
		draw_arc(center, radius, a0, a1, 4, col, 1.0, true)


func _draw_dashed_circle(center: Vector2, radius: float, segments: int, col: Color) -> void:
	var step: float = TAU / float(segments)
	for i in range(0, segments, 2):
		var a0 := float(i) * step
		var a1 := float(i + 1) * step
		draw_arc(center, radius, a0, a1, 4, col, 1.25, true)
