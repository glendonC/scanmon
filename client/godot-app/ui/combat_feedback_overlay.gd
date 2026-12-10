class_name CombatFeedbackOverlay
extends Control
## AAA Real-Time Combat Feedback Overlay (Lane W3-7 - Godot 4.7.2 Mobile).
##
## Zero-clutter, zero-allocation custom-drawn HUD overlay matching ScanmonUIKit Geist / Geist Mono:
##   1. 3D-Projected Floating Damage & Elemental Reaction Popups with BACK_OUT scale pop
##   2. Floating Right-Mid ZZZ / DMC Style Rank (D -> C -> B -> A -> S -> S+) & Combo Gauge
##      (completely invisible during calm exploration; slides in on combat contact!)
##   3. Perfect Dodge Optical Cyan Edge Vignette Flash (0.42s) + Centered `COUNTER [J]` Banner
##   4. Rotating Geometric 3D Lock-On Target Reticle with live Telegraph / Stagger color cues!

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const LabelRepulsion = preload("res://ui/label_repulsion_solver.gd")

signal style_rank_changed(new_rank: String, combo_hits: int, style_score: float)
signal combo_expired(final_hits: int, max_rank: String)

const MAX_POPUPS: int = 28
const COMBO_DECAY_DURATION_S: float = 4.6
const PERFECT_DODGE_FLASH_S: float = 0.42
const VICTORY_BANNER_DURATION_S: float = 3.2
const TAG_IN_FLASH_DURATION_S: float = 0.45
const POPUP_PILL_MIN_Y: float = 142.0
const POPUP_HEADLINE_MIN_Y: float = 204.0
const POPUP_NORMAL_MIN_Y: float = 188.0
const POPUP_ARC_GRAVITY_PX: float = 215.0
const SIDE_FEED_MAX_ENTRIES: int = 3 # Retains recent history; _draw_side_event_feed renders single latest slot only!
const SIDE_FEED_TTL_S: float = 3.2
const WORLD_LOD_PROMPT_MAX_M: float = 10.0
const WORLD_LOD_CHIP_MAX_M: float = 22.0
const WORLD_LOD_MAX_DIST_M: float = 52.0

const RANK_THRESHOLDS: Array[Dictionary] = [
	{"rank": "D",  "min_score": 0.0,   "title": "DISRUPT",   "color": Color("#C2CFD9"), "accent": Color("#8A9BA8")},
	{"rank": "C",  "min_score": 100.0, "title": "CHAIN",     "color": Color("#F59666"), "accent": Color("#DE6E3F")},
	{"rank": "B",  "min_score": 220.0, "title": "BREAK",     "color": Color("#4CD4FF"), "accent": Color("#1E9CE6")},
	{"rank": "A",  "min_score": 380.0, "title": "APEX",      "color": Color("#94A2FF"), "accent": Color("#5D6BF2")},
	{"rank": "S",  "min_score": 580.0, "title": "SURGE",     "color": Color("#FFD44C"), "accent": Color("#F2A01D")},
	{"rank": "S+", "min_score": 820.0, "title": "SUPERNOVA", "color": Color("#5CF6FF"), "accent": Color("#FFD857")},
]

var _camera_override: Camera3D = null
var _lock_on_target: Node3D = null
var _lock_on_acquire_t: float = 0.0
var _reticle_angle: float = 0.0

# Pre-allocated floating 3D popup pool (zero runtime heap churn!)
var _popups: Array[Dictionary] = []
var _popup_cursor: int = 0
var _popup_stack_counter: int = 0
var _last_popup_time: float = 0.0

# Right-Mid Style Rank & Combo Gauge state (tracked internally for duel rank; hidden from HUD by default for calm clarity!)
var show_style_rank_box: bool = false
var _combo_hits: int = 0
var _style_score: float = 0.0
var _style_rank_idx: int = 0
var _max_rank_idx_this_combo: int = 0
var _combo_decay_timer: float = 0.0
var _style_vis_alpha: float = 0.0
var _hit_pop_timer: float = 0.0
var _rank_pop_timer: float = 0.0
var _last_chain_callout: String = ""
var _last_chain_color: Color = Color("#4CD4FF")

# Perfect Dodge Optical Flash & Counter Banner state
var _pd_flash_timer: float = 0.0
var _counter_banner_timer: float = 0.0
var _counter_banner_max: float = 2.2

# Celebratory Duel Victory Ribbon Banner state (zero extra Control nodes!)
var _victory_timer: float = 0.0
var _victory_duration: float = VICTORY_BANNER_DURATION_S
var _victory_title: String = ""
var _victory_subtitle: String = ""
var _victory_rank: String = "S"

# ZZZ-Style Quick-Assist Tag-In Corner Flash & Badge state
var _tag_in_timer: float = 0.0
var _tag_in_duration: float = TAG_IN_FLASH_DURATION_S
var _tag_in_species: String = ""
var _tag_in_color: Color = Color("#4CD4FF")

var _elapsed: float = 0.0
var _was_drawing_anything: bool = false

# Compact BDO-Style Side Event Feed (mid-left rail, max 4 chamfered lines)
var _side_feed: Array[Dictionary] = []

# Zero-Overlap 3-Tier Proximity LOD World Labels (>22m dot, 10-22m chip, <10m prompt)
var _world_label_targets: Array[Dictionary] = []
var _world_label_observer_pos: Vector3 = Vector3.ZERO
var _last_world_label_rects: Array[Rect2] = []

# Design System v5 (): Distinct Overhead Faction Indicators (Ally Jade/Ivory, Enemy Coral, Wild Amber)
var _combatant_markers: Array[Dictionary] = []
var _combatant_observer_pos: Vector3 = Vector3.ZERO

# Design System v6 (): 3D / Screen-Edge Diamond Waypoint Projection (Destiny 2 + Catalyst)
var _tracked_waypoint: Dictionary = {}
var _waypoint_observer_pos: Vector3 = Vector3.ZERO
var _interact_focus_target: Dictionary = {}  # {id, title, action_key, world_pos, height_m, color}
var _interact_focus_lock_t: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	UIKit.ensure_fonts()
	_init_popup_pool()
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null and not vp.size_changed.is_connected(_sync_viewport_size):
			vp.size_changed.connect(_sync_viewport_size)
		_sync_viewport_size()


func _sync_viewport_size() -> void:
	if not is_inside_tree():
		return
	var vp_sz := get_viewport_rect().size
	if vp_sz.x > 10.0 and vp_sz.y > 10.0:
		position = Vector2.ZERO
		size = vp_sz


func _init_popup_pool() -> void:
	if not _popups.is_empty():
		return
	for _i in range(MAX_POPUPS):
		_popups.append({
			"active": false,
			"world_pos": Vector3.ZERO,
			"kind": "normal",
			"text": "",
			"sub_badge": "",
			"color": Color.WHITE,
			"accent": Color("#4CD4FF"),
			"font_size": 24,
			"is_pill": false,
			"has_streak": false,
			"offset_xy": Vector2.ZERO,
			"vel_xy": Vector2.ZERO,
			"age": 0.0,
			"duration": 0.92,
			"peak_scale": 1.18,
		})


# =============================================================================
# Public API (Wired cleanly by MainController or tested standalone)
# =============================================================================

func set_camera(cam: Camera3D) -> void:
	_camera_override = cam


func set_lock_on_target(node: Node3D) -> void:
	var prev := _lock_on_target
	_lock_on_target = node if (node != null and is_instance_valid(node)) else null
	if _lock_on_target != null and _lock_on_target != prev:
		_lock_on_acquire_t = 0.18
	queue_redraw()


func get_lock_on_target() -> Node3D:
	if _lock_on_target != null and not is_instance_valid(_lock_on_target):
		_lock_on_target = null
	return _lock_on_target


func spawn_damage_popup(
	world_pos: Vector3,
	amount: Variant = 0,
	kind: String = "normal",
	label: String = ""
) -> void:
	if _popups.is_empty():
		_init_popup_pool()

	var amt_i: int = int(round(float(amount)))
	var k: String = kind.strip_edges().to_lower()
	var lbl: String = label.strip_edges().to_upper()

	# Strict concurrent status/reaction banner cap (at most 1 active banner at a time!)
	# Older reaction events still log cleanly in the compact left side-feed so zero info is lost,
	# while the 3D viewport NEVER stacks 4-5 overlapping cyan text pills!
	if k == "reaction" or k == "stagger" or k == "break":
		var react_key: String = lbl if not lbl.is_empty() else "REACTION!"
		for pi in range(_popups.size()):
			var ex: Dictionary = _popups[pi]
			if bool(ex["active"]) and bool(ex["is_pill"]):
				if String(ex["text"]) == react_key:
					ex["age"] = 0.0
					if amt_i > 0:
						ex["sub_badge"] = "+%d" % amt_i
					queue_redraw()
					return
				# Supersede previous status/reaction banner so at most 1 banner is ever on screen!
				ex["active"] = false
	else:
		# Keep simultaneous floating damage numbers crisp (<= 4 active numbers at once)
		var active_dmg_indices: Array[int] = []
		for pi in range(_popups.size()):
			var ex_d: Dictionary = _popups[pi]
			if bool(ex_d["active"]) and not bool(ex_d["is_pill"]):
				active_dmg_indices.append(pi)
		if active_dmg_indices.size() >= 4:
			var oldest_d: int = active_dmg_indices[0]
			var oldest_da: float = float(_popups[oldest_d]["age"])
			for pi in active_dmg_indices:
				var da: float = float(_popups[pi]["age"])
				if da > oldest_da:
					oldest_da = da
					oldest_d = pi
			_popups[oldest_d]["active"] = false

	var slot: Dictionary = _popups[_popup_cursor]
	_popup_cursor = (_popup_cursor + 1) % MAX_POPUPS

	# Anti-overlap staggering for rapid multi-hit & reaction chains
	if _elapsed - _last_popup_time < 0.24:
		_popup_stack_counter = (_popup_stack_counter + 1) % 6
	else:
		_popup_stack_counter = 0
	_last_popup_time = _elapsed

	var spread_x: float = ((float(_popup_stack_counter % 3) - 1.0) * 76.0) + randf_range(-10.0, 10.0)
	var start_y: float = -20.0 - float(_popup_stack_counter) * 28.0

	slot["active"] = true
	slot["world_pos"] = world_pos + Vector3(0.0, 0.95, 0.0)
	slot["kind"] = k
	slot["age"] = 0.0
	slot["sub_badge"] = ""
	slot["is_pill"] = false
	slot["has_streak"] = false

	match k:
		"counter":
			slot["text"] = ("COUNTER %d!" % amt_i) if lbl.is_empty() else (("%s %d!" % [lbl, amt_i]) if amt_i > 0 else lbl)
			slot["color"] = Color("#5CF6FF")
			slot["accent"] = Color("#FFD857")
			slot["font_size"] = 31
			slot["duration"] = 1.18
			slot["peak_scale"] = 1.38
			slot["has_streak"] = true
			slot["offset_xy"] = Vector2(spread_x * 0.45, start_y - 12.0)
			slot["vel_xy"] = Vector2(spread_x * 0.85, -158.0)
		"crit", "finisher":
			slot["text"] = ("CRIT %d!" % amt_i) if lbl.is_empty() else (("%s %d!" % [lbl, amt_i]) if amt_i > 0 else lbl)
			slot["color"] = Color("#FFD454")
			slot["accent"] = Color("#FF9436")
			slot["font_size"] = 29
			slot["duration"] = 1.08
			slot["peak_scale"] = 1.32
			slot["has_streak"] = true
			slot["offset_xy"] = Vector2(spread_x * 0.65, start_y - 8.0)
			slot["vel_xy"] = Vector2(spread_x * 0.92, -148.0)
		"reaction", "stagger", "break":
			var react_text: String = lbl if not lbl.is_empty() else "REACTION!"
			var react_col: Color = _reaction_callout_color(react_text)
			slot["text"] = react_text
			slot["sub_badge"] = ("+%d" % amt_i) if amt_i > 0 else ""
			slot["color"] = Color.WHITE
			slot["accent"] = react_col
			slot["font_size"] = 14
			slot["is_pill"] = true
			slot["duration"] = 1.32
			slot["peak_scale"] = 1.24
			slot["offset_xy"] = Vector2(spread_x * 0.50, start_y - 26.0)
			slot["vel_xy"] = Vector2(spread_x * 0.20, -48.0)
			# Coalesce burst reaction callouts in the compact left rail so combat NEVER stacks 4-5 rows!
			if not _side_feed.is_empty() and float(_side_feed[0].get("age", 9.0)) < 0.45:
				_side_feed[0]["title"] = react_text.left(24)
				_side_feed[0]["color"] = react_col
				_side_feed[0]["value"] = ("+%d" % amt_i) if amt_i > 0 else "PROC"
				_side_feed[0]["age"] = 0.0
			else:
				push_side_event_feed(react_text, react_text, ("+%d" % amt_i) if amt_i > 0 else "PROC")
		"player_hit":
			slot["text"] = "-%d" % maxi(1, amt_i)
			slot["color"] = Color("#FF785A")
			slot["accent"] = Color("#B83227")
			slot["font_size"] = 22
			slot["duration"] = 0.88
			slot["peak_scale"] = 1.12
			slot["offset_xy"] = Vector2(spread_x * 0.8, 4.0)
			slot["vel_xy"] = Vector2(spread_x * 1.15, -108.0)
		_:
			slot["text"] = "%d" % maxi(1, amt_i) if lbl.is_empty() else ("%s %d" % [lbl, amt_i])
			slot["color"] = Color("#FFFFFF")
			slot["accent"] = Color("#D8E6F2")
			slot["font_size"] = 24
			slot["duration"] = 0.88
			slot["peak_scale"] = 1.18
			slot["offset_xy"] = Vector2(spread_x, start_y)
			slot["vel_xy"] = Vector2(spread_x * 1.05, -132.0)

	queue_redraw()


func register_combo_hit(damage_pts: float = 12.0, reaction_bonus: float = 0.0, callout: String = "") -> void:
	_combo_hits += 1
	var hit_gain: float = maxf(18.0, damage_pts * 2.4) + maxf(0.0, reaction_bonus) + minf(float(_combo_hits) * 5.0, 45.0)
	_style_score += hit_gain
	_combo_decay_timer = COMBO_DECAY_DURATION_S
	_style_vis_alpha = maxf(_style_vis_alpha, 0.90)
	_hit_pop_timer = 0.22

	if not callout.is_empty():
		_last_chain_callout = callout.to_upper()
		_last_chain_color = _reaction_callout_color(_last_chain_callout)

	_recompute_style_rank()
	queue_redraw()


func register_style_bonus(points: float, callout: String = "") -> void:
	if points <= 0.0:
		return
	_style_score += points
	_combo_decay_timer = COMBO_DECAY_DURATION_S
	_style_vis_alpha = maxf(_style_vis_alpha, 0.90)
	_hit_pop_timer = 0.20
	if _combo_hits == 0:
		_combo_hits = 1
	if not callout.is_empty():
		_last_chain_callout = callout.to_upper()
		_last_chain_color = _reaction_callout_color(_last_chain_callout)
	_recompute_style_rank()
	queue_redraw()


func trigger_perfect_dodge_flash(counter_window_s: float = 2.2) -> void:
	_pd_flash_timer = PERFECT_DODGE_FLASH_S
	_counter_banner_max = maxf(0.5, counter_window_s)
	_counter_banner_timer = _counter_banner_max
	register_style_bonus(140.0, "PERFECT DODGE!")
	queue_redraw()


func set_counter_window_active(active: bool, time_remaining: float = 0.0) -> void:
	if active:
		_counter_banner_timer = maxf(0.1, time_remaining)
		_counter_banner_max = maxf(_counter_banner_max, _counter_banner_timer)
	else:
		_counter_banner_timer = 0.0
	queue_redraw()


func clear_counter_banner() -> void:
	_counter_banner_timer = 0.0
	queue_redraw()


func trigger_victory_banner(title: String, subtitle: String, rank: String = "S") -> void:
	## Displays a sleek custom-drawn chamfered Duel Victory celebration ribbon for 3.2s.
	_victory_title = title.strip_edges().to_upper() if not title.strip_edges().is_empty() else "DUEL VICTORY"
	_victory_subtitle = subtitle.strip_edges().to_upper()
	_victory_rank = rank.strip_edges().to_upper() if not rank.strip_edges().is_empty() else "S"
	_victory_duration = VICTORY_BANNER_DURATION_S
	_victory_timer = _victory_duration
	queue_redraw()


func trigger_tag_in_flash(species_name: String, accent_color: Color = Color("#4CD4FF")) -> void:
	## Displays a crisp 0.45s ZZZ-style Quick-Assist corner accent flash & species badge!
	_tag_in_species = species_name.strip_edges().to_upper() if not species_name.strip_edges().is_empty() else "SCANMON"
	_tag_in_color = accent_color
	_tag_in_duration = TAG_IN_FLASH_DURATION_S
	_tag_in_timer = _tag_in_duration
	queue_redraw()


func is_victory_banner_active() -> bool:
	return _victory_timer > 0.0


func get_victory_banner_state() -> Dictionary:
	return {
		"active": _victory_timer > 0.0,
		"remaining_s": snappedf(_victory_timer, 0.001),
		"duration_s": _victory_duration,
		"title": _victory_title,
		"subtitle": _victory_subtitle,
		"rank": _victory_rank,
	}


func is_tag_in_flash_active() -> bool:
	return _tag_in_timer > 0.0


func get_tag_in_flash_state() -> Dictionary:
	return {
		"active": _tag_in_timer > 0.0,
		"remaining_s": snappedf(_tag_in_timer, 0.001),
		"duration_s": _tag_in_duration,
		"species_name": _tag_in_species,
		"accent_color": _tag_in_color,
	}


func get_popup_screen_rects(vp_sz_override: Vector2 = Vector2.ZERO) -> Array[Dictionary]:
	## Returns deterministic clamped & de-overlapped screen rects for all active popups (great for QA!).
	var vp_sz: Vector2 = vp_sz_override
	if vp_sz.x < 32.0 or vp_sz.y < 32.0:
		vp_sz = size if (size.x >= 32.0 and size.y >= 32.0) else Vector2(1280.0, 720.0)
	var layouts := _compute_popup_layouts(vp_sz)
	var out: Array[Dictionary] = []
	for lay in layouts:
		var p: Dictionary = lay["popup"]
		out.append({
			"kind": String(p["kind"]),
			"text": String(p["text"]),
			"is_pill": bool(p["is_pill"]),
			"screen_pos": lay["screen_pos"] as Vector2,
			"rect": lay["rect"] as Rect2,
		})
	return out


func get_combo_hits() -> int:
	return _combo_hits


func get_style_score() -> float:
	return _style_score


func get_style_rank() -> String:
	return String(RANK_THRESHOLDS[clampi(_style_rank_idx, 0, RANK_THRESHOLDS.size() - 1)]["rank"])


func get_style_title() -> String:
	return String(RANK_THRESHOLDS[clampi(_style_rank_idx, 0, RANK_THRESHOLDS.size() - 1)]["title"])


func get_active_popup_count() -> int:
	var n: int = 0
	for p in _popups:
		if bool(p["active"]):
			n += 1
	return n


func get_active_status_banner_count() -> int:
	var n: int = 0
	for p in _popups:
		if bool(p["active"]) and bool(p["is_pill"]):
			n += 1
	return n


func is_perfect_dodge_flash_active() -> bool:
	return _pd_flash_timer > 0.0


func is_counter_banner_active() -> bool:
	return _counter_banner_timer > 0.0


func reset_combat_state() -> void:
	_combo_hits = 0
	_style_score = 0.0
	_style_rank_idx = 0
	_max_rank_idx_this_combo = 0
	_combo_decay_timer = 0.0
	_style_vis_alpha = 0.0
	_hit_pop_timer = 0.0
	_rank_pop_timer = 0.0
	_last_chain_callout = ""
	_pd_flash_timer = 0.0
	_counter_banner_timer = 0.0
	_victory_timer = 0.0
	_tag_in_timer = 0.0
	_side_feed.clear()
	for p in _popups:
		p["active"] = false
	queue_redraw()


func push_side_event_feed(title: String, channel: String = "Kinetic", value_text: String = "") -> void:
	## Clean compact mid-left event feed (zero vertical accent bars, zero clipped dev telemetry).
	var clean_title: String = title.strip_edges()
	if clean_title.is_empty():
		return
	var clean_val: String = value_text.strip_edges().to_upper()
	if clean_val.contains("SPLAT"):
		clean_val = "READY"
	var accent: Color = _reaction_callout_color((channel + " " + clean_title).to_upper())
	# Coalesce identical consecutive line within 0.65s
	if not _side_feed.is_empty() and String(_side_feed[0].get("title", "")).to_upper() == clean_title.to_upper() and float(_side_feed[0].get("age", 9.0)) < 0.65:
		_side_feed[0]["age"] = 0.0
		if not clean_val.is_empty():
			_side_feed[0]["value"] = clean_val.left(12)
		queue_redraw()
		return
	_side_feed.push_front({
		"title": clean_title.to_upper().left(30),
		"value": clean_val.left(12),
		"color": accent,
		"age": 0.0,
		"ttl": SIDE_FEED_TTL_S,
	})
	while _side_feed.size() > SIDE_FEED_MAX_ENTRIES:
		_side_feed.pop_back()
	queue_redraw()


func get_side_event_feed_entries() -> Array[Dictionary]:
	return _side_feed.duplicate(true)


static func get_world_label_lod_tier(dist_m: float) -> String:
	## 3-Tier Proximity LOD:
	##   < 10m   -> "prompt" (full interactive card with [F] TALK / prompt)
	##   10..22m -> "chip"   (compact 1-line chamfered chip)
	##   > 22m   -> "dot"    (clean optical dot beacon, smoothly faded out past 52m)
	if dist_m < WORLD_LOD_PROMPT_MAX_M:
		return "prompt"
	if dist_m <= WORLD_LOD_CHIP_MAX_M:
		return "chip"
	if dist_m <= WORLD_LOD_MAX_DIST_M:
		return "dot"
	return "hidden"


func set_world_label_targets(targets: Array[Dictionary], observer_pos: Vector3) -> void:
	## Feeds world-space NPC / Habitat / Portal anchors for 2D repulsion-solved 3-tier LOD labels.
	_world_label_targets = targets.duplicate(true)
	_world_label_observer_pos = observer_pos
	queue_redraw()


func clear_world_label_targets() -> void:
	_world_label_targets.clear()
	_last_world_label_rects.clear()
	queue_redraw()


func set_combatant_markers(markers: Array[Dictionary], observer_pos: Vector3 = Vector3.ZERO) -> void:
	## Feeds live Ally (Jade/Ivory + slot 1/2/3), Enemy (Coral), and Wild (Amber) overhead indicators.
	_combatant_markers = markers.duplicate(true)
	_combatant_observer_pos = observer_pos
	queue_redraw()


func clear_combatant_markers() -> void:
	if _combatant_markers.is_empty():
		return
	_combatant_markers.clear()
	queue_redraw()


func get_combatant_markers() -> Array[Dictionary]:
	return _combatant_markers.duplicate(true)


func set_tracked_waypoint(wp: Dictionary, observer_pos: Vector3 = Vector3.ZERO) -> void:
	## Pins a live 3D world / screen-edge diamond waypoint (`{id, title, mode_kind, world_pos, color, active}`).
	_tracked_waypoint = wp.duplicate(true)
	if observer_pos != Vector3.ZERO:
		_waypoint_observer_pos = observer_pos
	queue_redraw()


func clear_tracked_waypoint() -> void:
	if _tracked_waypoint.is_empty():
		return
	_tracked_waypoint.clear()
	queue_redraw()


func get_tracked_waypoint() -> Dictionary:
	return _tracked_waypoint.duplicate(true)


func set_interact_focus_target(target_dict: Dictionary) -> void:
	## Sets the live pre-interaction 3D Mirror's Edge Catalyst focus diamond around a nearby NPC, Prop, or Portal!
	var new_id := String(target_dict.get("id", target_dict.get("title", "")))
	var old_id := String(_interact_focus_target.get("id", _interact_focus_target.get("title", "")))
	if new_id.is_empty():
		clear_interact_focus_target()
		return
	if new_id != old_id:
		_interact_focus_lock_t = 0.0
	_interact_focus_target = target_dict.duplicate(true)
	_interact_focus_target["id"] = new_id
	queue_redraw()


func clear_interact_focus_target() -> void:
	if _interact_focus_target.is_empty():
		return
	_interact_focus_target.clear()
	_interact_focus_lock_t = 0.0
	queue_redraw()


func get_interact_focus_target() -> Dictionary:
	return _interact_focus_target.duplicate(true)


func get_visible_world_label_rects(vp_sz_override: Vector2 = Vector2.ZERO) -> Array[Rect2]:
	var vp_sz: Vector2 = vp_sz_override
	if vp_sz.x < 32.0 or vp_sz.y < 32.0:
		vp_sz = size if (size.x >= 32.0 and size.y >= 32.0) else Vector2(1280.0, 800.0)
	var layouts := _compute_world_label_layouts(vp_sz)
	var out: Array[Rect2] = []
	for lay in layouts:
		out.append(lay["rect"] as Rect2)
	return out


func count_world_label_overlaps(vp_sz_override: Vector2 = Vector2.ZERO) -> int:
	return LabelRepulsion.count_overlaps(get_visible_world_label_rects(vp_sz_override), 0.5)


# =============================================================================
# Frame Update & Simulation Step (Headless-Friendly!)
# =============================================================================

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	step_overlay(delta)


func step_overlay(delta: float) -> void:
	## Deterministic visual update step (callable directly from headless verification tests!).
	_elapsed += delta

	# Keep full-viewport synced cleanly when mounted inside a CanvasLayer or Control
	if is_inside_tree():
		var vp_sz := get_viewport_rect().size
		if vp_sz.x > 10.0 and vp_sz.y > 10.0 and size.distance_squared_to(vp_sz) > 1.0:
			position = Vector2.ZERO
			size = vp_sz

	var any_active: bool = false

	# 1. Step 3D floating damage & reaction popups (ballistic parabolic arc on damage numbers!)
	for p in _popups:
		if not bool(p["active"]):
			continue
		p["age"] = float(p["age"]) + delta
		var dur: float = maxf(float(p["duration"]), 0.1)
		if float(p["age"]) >= dur:
			p["active"] = false
			continue
		var vel: Vector2 = p["vel_xy"]
		if bool(p["is_pill"]):
			vel.x *= pow(0.22, delta)
			vel.y = lerpf(vel.y, -10.0, clampf(delta * 3.8, 0.0, 1.0))
		else:
			# Ballistic arcing pooled damage numbers (crisp parabolic fan-out!)
			vel.x *= pow(0.42, delta)
			vel.y += POPUP_ARC_GRAVITY_PX * delta
		p["vel_xy"] = vel
		p["offset_xy"] = (p["offset_xy"] as Vector2) + vel * delta
		any_active = true

	# 1b. Step compact BDO-style side event feed
	var fi: int = _side_feed.size() - 1
	while fi >= 0:
		var entry: Dictionary = _side_feed[fi]
		entry["age"] = float(entry["age"]) + delta
		if float(entry["age"]) >= float(entry["ttl"]):
			_side_feed.remove_at(fi)
		else:
			any_active = true
		fi -= 1
	if not _world_label_targets.is_empty() or not _combatant_markers.is_empty() or bool(_tracked_waypoint.get("active", false)):
		any_active = true

	# 2. Step Style Rank & Combo Gauge fade / decay
	if _combo_decay_timer > 0.0:
		_combo_decay_timer = maxf(0.0, _combo_decay_timer - delta)
		_style_vis_alpha = minf(1.0, _style_vis_alpha + delta * 6.5)
		any_active = true
		if _combo_decay_timer <= 0.0:
			var prev_hits: int = _combo_hits
			var max_rank_str: String = String(RANK_THRESHOLDS[clampi(_max_rank_idx_this_combo, 0, RANK_THRESHOLDS.size() - 1)]["rank"])
			_combo_hits = 0
			_style_score = 0.0
			_style_rank_idx = 0
			_max_rank_idx_this_combo = 0
			if prev_hits > 0:
				combo_expired.emit(prev_hits, max_rank_str)
	else:
		if _style_vis_alpha > 0.0:
			_style_vis_alpha = maxf(0.0, _style_vis_alpha - delta * 2.4)
			any_active = true

	if _hit_pop_timer > 0.0:
		_hit_pop_timer = maxf(0.0, _hit_pop_timer - delta)
		any_active = true
	if _rank_pop_timer > 0.0:
		_rank_pop_timer = maxf(0.0, _rank_pop_timer - delta)
		any_active = true

	# 3. Step Perfect Dodge optical flash, Counter Banner, Victory Ribbon & Tag-In Flash
	if _pd_flash_timer > 0.0:
		_pd_flash_timer = maxf(0.0, _pd_flash_timer - delta)
		any_active = true
	if _counter_banner_timer > 0.0:
		_counter_banner_timer = maxf(0.0, _counter_banner_timer - delta)
		any_active = true
	if _victory_timer > 0.0:
		_victory_timer = maxf(0.0, _victory_timer - delta)
		any_active = true
	if _tag_in_timer > 0.0:
		_tag_in_timer = maxf(0.0, _tag_in_timer - delta)
		any_active = true

	# 4. Step rotating Lock-On Target Reticle
	if _lock_on_target != null:
		if not is_instance_valid(_lock_on_target):
			_lock_on_target = null
		else:
			_reticle_angle += delta * 1.35
			if _lock_on_acquire_t > 0.0:
				_lock_on_acquire_t = maxf(0.0, _lock_on_acquire_t - delta)
			any_active = true

	if bool(_tracked_waypoint.get("active", false)):
		any_active = true
	if not _interact_focus_target.is_empty():
		_interact_focus_lock_t = minf(1.0, _interact_focus_lock_t + delta * 5.2)
		any_active = true

	if any_active or _was_drawing_anything:
		_was_drawing_anything = any_active
		queue_redraw()


# =============================================================================
# Custom Vector Rendering (Zero Child Churn, Sunlit-Readable Dark-Slate Chrome)
# =============================================================================

func _draw() -> void:
	var vp_sz: Vector2 = size
	if vp_sz.x < 32.0 or vp_sz.y < 32.0:
		return

	if not _world_label_targets.is_empty():
		_draw_world_lod_labels(vp_sz)

	if not _combatant_markers.is_empty():
		_draw_combatant_markers(vp_sz)

	if bool(_tracked_waypoint.get("active", false)):
		_draw_tracked_waypoint(vp_sz)

	if not _interact_focus_target.is_empty():
		_draw_interact_focus_bracket(vp_sz)

	if _pd_flash_timer > 0.0:
		_draw_perfect_dodge_vignette(vp_sz)

	if _tag_in_timer > 0.0:
		_draw_tag_in_flash(vp_sz)

	if _lock_on_target != null and is_instance_valid(_lock_on_target):
		_draw_lock_on_reticle(vp_sz)

	_draw_floating_popups(vp_sz)

	if not _side_feed.is_empty():
		_draw_side_event_feed(vp_sz)

	if show_style_rank_box and _style_vis_alpha > 0.005:
		_draw_style_combo_gauge(vp_sz)

	if _counter_banner_timer > 0.0:
		_draw_counter_banner(vp_sz)

	if _victory_timer > 0.0:
		_draw_victory_banner(vp_sz)


func _draw_perfect_dodge_vignette(vp_sz: Vector2) -> void:
	var ratio: float = clampf(_pd_flash_timer / PERFECT_DODGE_FLASH_S, 0.0, 1.0)
	var ease_a: float = pow(ratio, 1.45)
	var edge_w: float = lerpf(14.0, 36.0, ease_a)
	var flash_col := Color(0.35, 0.90, 1.0, 0.36 * ease_a)

	# Clean peripheral edge flash strips (no sci-fi corner brackets or full-screen box frame!)
	draw_rect(Rect2(0.0, 0.0, vp_sz.x, edge_w * 0.60), flash_col, true)
	draw_rect(Rect2(0.0, vp_sz.y - edge_w * 0.60, vp_sz.x, edge_w * 0.60), flash_col, true)
	draw_rect(Rect2(0.0, 0.0, edge_w, vp_sz.y), flash_col, true)
	draw_rect(Rect2(vp_sz.x - edge_w, 0.0, edge_w, vp_sz.y), flash_col, true)


func _draw_counter_banner(vp_sz: Vector2) -> void:
	var rem_ratio: float = clampf(_counter_banner_timer / maxf(_counter_banner_max, 0.1), 0.0, 1.0)
	var fade_a: float = clampf(_counter_banner_timer / 0.25, 0.0, 1.0)
	var pulse: float = 0.5 + 0.5 * sin(_elapsed * 14.0)

	var text_str: String = "PERFECT DODGE  ·  COUNTER [J]"
	var font: Font = UIKit.font_mono_med()
	var fsz: int = 13
	var t_sz: Vector2 = font.get_string_size(text_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)

	var pill_w: float = t_sz.x + 56.0
	var pill_h: float = 34.0
	var cx: float = vp_sz.x * 0.5
	var cy: float = vp_sz.y * 0.23
	var x0: float = cx - pill_w * 0.5
	var y0: float = cy - pill_h * 0.5

	var bg_col := UIKit.V4_BG_DEEP
	bg_col.a = 0.92 * fade_a
	var rim_col := Color(UIKit.V4_INK_PRIMARY.r, UIKit.V4_INK_PRIMARY.g, UIKit.V4_INK_PRIMARY.b, (0.45 + 0.25 * pulse) * fade_a)
	var gold_col := Color(UIKit.V4_ACCENT.r, UIKit.V4_ACCENT.g, UIKit.V4_ACCENT.b, fade_a)

	UIKit.draw_v4_plate(self, Rect2(x0, y0, pill_w, pill_h), UIKit.V4_RADIUS_MD, bg_col, rim_col, 1.0)

	# Clean accent dot on left
	draw_circle(Vector2(x0 + 20.0, cy), 4.0, gold_col)

	# Crisp Geist Mono label
	var tx: float = x0 + 34.0
	var ty: float = cy + font.get_ascent(fsz) * 0.36
	draw_string(font, Vector2(tx, ty), text_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(0.96, 0.95, 0.93, fade_a))

	# Clean straight bottom countdown bar
	var bar_x: float = x0 + 10.0
	var bar_full_w: float = pill_w - 20.0
	var bar_w: float = bar_full_w * rem_ratio
	var bar_y: float = y0 + pill_h - 4.5
	draw_rect(Rect2(bar_x, bar_y, bar_full_w, 2.5), Color(1.0, 1.0, 1.0, 0.14 * fade_a))
	if bar_w > 2.0:
		draw_rect(Rect2(bar_x, bar_y, bar_w, 2.5), gold_col)


func _draw_lock_on_reticle(vp_sz: Vector2) -> void:
	var target_world: Vector3 = _lock_on_target.global_position + Vector3(0.0, 0.78, 0.0)
	if _lock_on_target.has_method("get_lock_on_world_pos"):
		target_world = _lock_on_target.call("get_lock_on_world_pos")

	var proj := _project_world_to_screen(target_world, vp_sz)
	if not bool(proj["visible"]):
		return
	var pos: Vector2 = proj["pos"]

	# Clean single-ring target reticle (no busy spinning sci-fi double-diamonds)
	var is_tele: bool = _lock_on_target.has_method("is_telegraphing_attack") and bool(_lock_on_target.call("is_telegraphing_attack"))
	var is_stag: bool = bool(_lock_on_target.get("is_staggered"))
	var main_col: Color = UIKit.V4_INK_PRIMARY
	var tag_str: String = ""
	if is_tele:
		main_col = UIKit.V4_ACCENT
		tag_str = "EVADE [SHIFT]"
	elif is_stag:
		main_col = UIKit.V4_SEM_WARN
		tag_str = "STAGGERED"

	var acq_p: float = 1.0 - clampf(_lock_on_acquire_t / 0.18, 0.0, 1.0)
	var snap_s: float = lerpf(1.65, 1.0, 1.0 - pow(1.0 - acq_p, 3.0))
	var r: float = 22.0 * snap_s

	draw_arc(pos, r, 0.0, TAU, 36, Color(0.02, 0.03, 0.05, 0.55), 3.0, true)
	draw_arc(pos, r, 0.0, TAU, 36, main_col, 1.5, true)
	draw_circle(pos, 2.2, main_col)

	if not tag_str.is_empty():
		var font: Font = UIKit.font_mono_med()
		var fsz: int = 9
		var t_sz: Vector2 = font.get_string_size(tag_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
		var bw: float = t_sz.x + 14.0
		var bh: float = 18.0
		var rx: float = pos.x - bw * 0.5
		var ry: float = pos.y + r + 8.0
		UIKit.draw_v4_plate(self, Rect2(rx, ry, bw, bh), UIKit.V4_RADIUS_SM, UIKit.V4_BG_DEEP, UIKit.V4_HAIRLINE, 1.0)
		draw_string(font, Vector2(rx + 7.0, ry + 12.5), tag_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, main_col)


func _compute_popup_layouts(vp_sz: Vector2) -> Array[Dictionary]:
	var font_num: Font = UIKit.font_mono_med()
	var layouts: Array[Dictionary] = []

	for p in _popups:
		if not bool(p["active"]):
			continue
		var proj := _project_world_to_screen(p["world_pos"] as Vector3, vp_sz)
		if not bool(proj["visible"]):
			continue

		var kind_s: String = String(p["kind"])
		var is_pill: bool = bool(p["is_pill"])
		var is_headline: bool = (kind_s == "counter" or kind_s == "crit" or kind_s == "finisher")

		# Tiered vertical clamping so reaction/break pills (y >= 104) NEVER collide with
		# counter/crit/finisher headline numbers (y >= 152)!
		var min_y: float = POPUP_PILL_MIN_Y if is_pill else (POPUP_HEADLINE_MIN_Y if is_headline else POPUP_NORMAL_MIN_Y)
		var max_y: float = vp_sz.y - (142.0 if is_pill else 112.0)

		var screen_pos: Vector2 = (proj["pos"] as Vector2) + (p["offset_xy"] as Vector2)
		screen_pos.y = clampf(screen_pos.y, min_y, maxf(min_y, max_y))

		var text_s: String = String(p["text"])
		var fsz: int = int(p["font_size"])
		var box_w: float = 0.0
		var box_h: float = 0.0
		if is_pill:
			var sub_s: String = String(p["sub_badge"])
			var full_w: float = font_num.get_string_size(text_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			var sub_w: float = font_num.get_string_size(sub_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz - 1).x + 12.0 if not sub_s.is_empty() else 0.0
			box_w = full_w + sub_w + 26.0
			box_h = 26.0
		else:
			var t_sz: Vector2 = font_num.get_string_size(text_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
			box_w = t_sz.x + 16.0
			box_h = float(fsz) + 6.0

		# Keep ALL popups (accounting for full box_w * 0.5!) well clear of Top-Left Squad Rail (x <= 310, y < 216),
		# Top-Right Optical Icons + Rival Bar (x >= w - 310, y < 168), AND active Right-Mid Style Gauge (x >= w - 270)!
		var left_guard: float = (314.0 + box_w * 0.5) if screen_pos.y < 216.0 else (112.0 + box_w * 0.5)
		var style_right_edge: float = 278.0 if _combo_hits > 0 else 188.0
		var right_guard: float = (318.0 + box_w * 0.5) if screen_pos.y < 168.0 else (style_right_edge + box_w * 0.5)
		screen_pos.x = clampf(screen_pos.x, left_guard, maxf(left_guard, vp_sz.x - right_guard))

		var rect := Rect2(screen_pos.x - box_w * 0.5, screen_pos.y - box_h * 0.5, box_w, box_h)
		layouts.append({
			"popup": p,
			"screen_pos": screen_pos,
			"box_w": box_w,
			"box_h": box_h,
			"is_pill": is_pill,
			"is_headline": is_headline,
			"min_y": min_y,
			"max_y": maxf(min_y, max_y),
			"rect": rect,
		})

	# Deterministic de-overlap pass: keep EVERY pill & headline strictly separated against ALL earlier items!
	for i in range(layouts.size()):
		var cur: Dictionary = layouts[i]
		var r_cur: Rect2 = cur["rect"]
		var sp_cur: Vector2 = cur["screen_pos"]
		var is_pill_cur: bool = bool(cur["is_pill"])
		var bw: float = float(cur["box_w"])
		var bh: float = float(cur["box_h"])
		var min_y_c: float = float(cur["min_y"])
		var max_y_c: float = float(cur["max_y"])

		for _pass in range(6):
			var moved: bool = false
			for j in range(i):
				var other: Dictionary = layouts[j]
				var r_oth: Rect2 = other["rect"]
				if r_cur.grow(4.0).intersects(r_oth):
					if is_pill_cur and bool(other["is_pill"]):
						var shift_dir: float = 1.0 if (i % 2 == 0) else -1.0
						var min_x_pill: float = (314.0 + bw * 0.5) if sp_cur.y < 216.0 else (112.0 + bw * 0.5)
						var right_pad_p: float = 318.0 if sp_cur.y < 168.0 else (278.0 if _combo_hits > 0 else 188.0)
						var max_x_pill: float = maxf(min_x_pill, vp_sz.x - (right_pad_p + bw * 0.5))
						var nx_a: float = clampf(r_oth.position.x + r_oth.size.x + bw * 0.5 + 10.0, min_x_pill, max_x_pill) if shift_dir > 0.0 else clampf(r_oth.position.x - bw * 0.5 - 10.0, min_x_pill, max_x_pill)
						var nx_b: float = clampf(r_oth.position.x - bw * 0.5 - 10.0, min_x_pill, max_x_pill) if shift_dir > 0.0 else clampf(r_oth.position.x + r_oth.size.x + bw * 0.5 + 10.0, min_x_pill, max_x_pill)
						var r_try_a := Rect2(nx_a - bw * 0.5, sp_cur.y - bh * 0.5, bw, bh)
						var r_try_b := Rect2(nx_b - bw * 0.5, sp_cur.y - bh * 0.5, bw, bh)
						var a_clear: bool = true
						var b_clear: bool = true
						for k in range(i):
							var rk: Rect2 = layouts[k]["rect"]
							if r_try_a.grow(4.0).intersects(rk):
								a_clear = false
							if r_try_b.grow(4.0).intersects(rk):
								b_clear = false
						if a_clear:
							sp_cur.x = nx_a
						elif b_clear:
							sp_cur.x = nx_b
						else:
							sp_cur.y = clampf(r_oth.position.y + r_oth.size.y + bh * 0.5 + 6.0, min_y_c, minf(224.0, max_y_c))
							var min_x_reclamp: float = (314.0 + bw * 0.5) if sp_cur.y < 216.0 else (112.0 + bw * 0.5)
							var right_reclamp: float = 318.0 if sp_cur.y < 168.0 else (278.0 if _combo_hits > 0 else 188.0)
							var max_x_reclamp: float = maxf(min_x_reclamp, vp_sz.x - (right_reclamp + bw * 0.5))
							sp_cur.x = clampf(sp_cur.x, min_x_reclamp, max_x_reclamp)
					else:
						# Push non-pill headlines cleanly downward below any colliding pill or earlier headline!
						var target_y: float = maxf(min_y_c, r_oth.position.y + r_oth.size.y + bh * 0.5 + 6.0)
						sp_cur.y = clampf(target_y, min_y_c, max_y_c)
						var min_x_h: float = (314.0 + bw * 0.5) if sp_cur.y < 216.0 else (112.0 + bw * 0.5)
						var right_h: float = 318.0 if sp_cur.y < 168.0 else (278.0 if _combo_hits > 0 else 188.0)
						var max_x_h: float = maxf(min_x_h, vp_sz.x - (right_h + bw * 0.5))
						sp_cur.x = clampf(sp_cur.x, min_x_h, max_x_h)
					r_cur = Rect2(sp_cur.x - bw * 0.5, sp_cur.y - bh * 0.5, bw, bh)
					moved = true
			if not moved:
				break
		cur["screen_pos"] = sp_cur
		cur["rect"] = r_cur

	# Final guaranteed zero-overlap pass via LabelRepulsionSolver
	if layouts.size() > 1:
		var solver_items: Array[Dictionary] = []
		for lay in layouts:
			solver_items.append({
				"rect": lay["rect"] as Rect2,
				"priority": 1 if bool(lay["is_pill"]) else 0,
			})
		var bounds := Rect2(88.0, POPUP_PILL_MIN_Y - 16.0, maxf(160.0, vp_sz.x - 270.0), maxf(160.0, vp_sz.y - POPUP_PILL_MIN_Y - 96.0))
		var solved := LabelRepulsion.solve_non_overlapping_rects(solver_items, bounds, 5.0, 28)
		for idx in range(layouts.size()):
			var sr: Rect2 = solved[idx]["rect"] as Rect2
			layouts[idx]["rect"] = sr
			layouts[idx]["screen_pos"] = sr.position + sr.size * 0.5

	return layouts


func _draw_side_event_feed(vp_sz: Vector2) -> void:
	## Tier-2 Quiet Single-Slot Ticker (Bottom-Left above margin - never overlaps Squad Rail or World Labels!).
	if _side_feed.is_empty():
		return
	var font_med: Font = UIKit.font_medium()
	var font_mono: Font = UIKit.font_mono_med()
	var entry: Dictionary = _side_feed[0]
	var age: float = float(entry["age"])
	var ttl: float = maxf(float(entry["ttl"]), 0.25)
	var in_a: float = clampf(age / 0.14, 0.0, 1.0)
	var out_a: float = 1.0 if age < ttl - 0.55 else clampf((ttl - age) / 0.55, 0.0, 1.0)
	var alpha: float = in_a * out_a
	if alpha <= 0.01:
		return

	var title_s: String = String(entry["title"]).left(30)
	var val_s: String = String(entry["value"]).left(12)
	var acc: Color = entry["color"] as Color
	var slide_x: float = lerpf(-10.0, 0.0, in_a)
	var tw: float = font_med.get_string_size(title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	var vw: float = font_mono.get_string_size(val_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 14.0 if not val_s.is_empty() else 0.0
	var bw: float = clampf(tw + vw + 34.0, 140.0, 360.0)
	var row_h: float = 22.0
	var ry: float = vp_sz.y - 74.0
	var mx: float = DS.compute_safe_margin_x(vp_sz.x, 22.0)
	var rect := Rect2(mx + slide_x, ry, bw, row_h)

	# Feather-light unboxed fading strip - ZERO dark box, ZERO vertical colored left stripe!
	DS.draw_fading_strip(self, rect, Color(0.04, 0.05, 0.08, 0.56 * alpha), Color(0.04, 0.05, 0.08, 0.0))
	DS.draw_diamond(self, Vector2(rect.position.x + 8.0, ry + row_h * 0.5), 2.8, Color(1.0, 1.0, 1.0, 0.90 * alpha))

	var ty: float = ry + row_h * 0.5 + font_med.get_ascent(10) * 0.36
	draw_string(font_med, Vector2(rect.position.x + 19.0, ty + 1.0), title_s, HORIZONTAL_ALIGNMENT_LEFT, maxf(40.0, bw - vw - 24.0), 10, Color(0.0, 0.0, 0.0, 0.72 * alpha))
	draw_string(font_med, Vector2(rect.position.x + 18.0, ty), title_s, HORIZONTAL_ALIGNMENT_LEFT, maxf(40.0, bw - vw - 24.0), 10, Color(0.98, 0.98, 0.97, 0.94 * alpha))
	if not val_s.is_empty():
		draw_string(font_mono, Vector2(rect.position.x + bw - vw + 4.0, ty), val_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.92, 0.94, 0.97, 0.84 * alpha))


func _draw_tracked_waypoint(vp_sz: Vector2) -> void:
	## Crisp Destiny 2 + Mirror's Edge Catalyst 3D / Screen-Edge Diamond Waypoint Pin!
	var wpos: Vector3 = _tracked_waypoint.get("world_pos", Vector3.ZERO) as Vector3
	var anchor_3d: Vector3 = wpos + Vector3(0.0, 2.25, 0.0)
	var title_s: String = String(_tracked_waypoint.get("title", "OBJECTIVE")).strip_edges().to_upper().left(26)
	var mode_k: String = String(_tracked_waypoint.get("mode_kind", "quest")).to_lower()
	var col: Color = _tracked_waypoint.get("color", DS.get_mode_color(mode_k)) as Color

	var cam := _resolve_active_camera()
	var obs: Vector3 = _waypoint_observer_pos
	if obs == Vector3.ZERO and cam != null:
		obs = cam.global_position
	var dist_m: float = Vector2(wpos.x - obs.x, wpos.z - obs.z).length()
	var dist_txt: String = "%dm" % int(round(dist_m)) if dist_m >= 1.0 else "HERE"

	var margin_l: float = 54.0
	var margin_r: float = 54.0
	var margin_t: float = 122.0
	var margin_b: float = 152.0
	var screen_pt: Vector2 = vp_sz * 0.5
	var is_clamped: bool = false
	var edge_dir: Vector2 = Vector2.ZERO

	if cam != null:
		var behind: bool = cam.is_position_behind(anchor_3d)
		var unp: Vector2 = cam.unproject_position(anchor_3d)
		if behind:
			# Mirror direction away from center when target is behind camera so edge indicator points accurately
			var local_p: Vector3 = cam.global_transform.affine_inverse() * anchor_3d
			var dir2 := Vector2(local_p.x, -local_p.y)
			if dir2.length_squared() < 0.001:
				dir2 = Vector2(0.0, 1.0)
			else:
				dir2 = dir2.normalized()
			var half_box := Vector2((vp_sz.x - margin_l - margin_r) * 0.5, (vp_sz.y - margin_t - margin_b) * 0.5)
			var center_box := Vector2(margin_l + half_box.x, margin_t + half_box.y)
			var scale_t: float = minf(
				half_box.x / maxf(0.001, absf(dir2.x)),
				half_box.y / maxf(0.001, absf(dir2.y))
			)
			screen_pt = center_box + dir2 * scale_t
			is_clamped = true
			edge_dir = dir2
		else:
			var clamped_pt := Vector2(
				clampf(unp.x, margin_l, vp_sz.x - margin_r),
				clampf(unp.y, margin_t, vp_sz.y - margin_b)
			)
			if clamped_pt.distance_squared_to(unp) > 4.0:
				is_clamped = true
				edge_dir = (unp - clamped_pt).normalized()
				screen_pt = clamped_pt
			else:
				screen_pt = unp

	# Subtle animated pulse ring on active 3D waypoint
	var pulse: float = 0.5 + 0.5 * sin(_elapsed * 3.8)
	var dia_r: float = 11.0
	DS.draw_diamond(self, screen_pt, dia_r + 3.5 + pulse * 2.5, Color(0, 0, 0, 0), Color(col.r, col.g, col.b, 0.30 * (1.0 - pulse * 0.45)), 1.2)
	DS.draw_diamond(self, screen_pt, dia_r, Color(0.04, 0.05, 0.08, 0.90), col, 2.0)
	DS.draw_diamond(self, screen_pt, 4.2, DS.INK_PRIMARY)

	if is_clamped and edge_dir.length_squared() > 0.1:
		var tip := screen_pt + edge_dir * (dia_r + 8.0)
		var perp := Vector2(-edge_dir.y, edge_dir.x)
		var chev := PackedVector2Array([
			tip,
			tip - edge_dir * 6.0 + perp * 4.5,
			tip - edge_dir * 6.0 - perp * 4.5,
		])
		draw_colored_polygon(chev, col)

	var mono := UIKit.font_mono_med()
	var caption := ("%s · %s" % [title_s, dist_txt]) if not is_clamped else dist_txt
	var tw: float = mono.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	var pw: float = tw + 14.0
	var ph: float = 18.0
	var px: float = clampf(screen_pt.x - pw * 0.5, 14.0, vp_sz.x - pw - 14.0)
	# Place caption cleanly ABOVE the diamond so it never collides with lower street/portal labels!
	var py: float = maxf(margin_t - 4.0, screen_pt.y - dia_r - ph - 8.0)
	var pr := Rect2(px, py, pw, ph)
	DS.draw_plate(self, pr, DS.BG_GLASS, Color(col.r, col.g, col.b, 0.72), DS.RADIUS_SHARP, 1.0)
	var by: float = py + ph * 0.5 + (mono.get_ascent(9) - mono.get_descent(9)) * 0.5 - 0.5
	draw_string(mono, Vector2(px + 7.0, by), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, DS.INK_PRIMARY)


func _draw_interact_focus_bracket(vp_sz: Vector2) -> void:
	## Exact Mirror's Edge Catalyst Interactive Element Focus Cue:
	##  1. Floating vivid-crimson (#D9141E) rotated 45-deg diamond with white hollow inner diamond
	##     hovering directly above the nearby NPC / Prop / Portal in 3D space.
	##  2. Compact solid vivid-crimson chamfered badge right below with solid white [F] keycap
	##     and tight-tracked uppercase action label (ZERO bulky black reticle boxes!).
	var cam := _resolve_active_camera()
	if cam == null:
		return
	var wpos: Vector3 = _interact_focus_target.get("world_pos", Vector3.ZERO) as Vector3
	var h_m: float = float(_interact_focus_target.get("height_m", 1.55))
	var top_3d: Vector3 = wpos + Vector3(0.0, h_m + 0.34, 0.0)
	if cam.is_position_behind(top_3d):
		return
	var anchor: Vector2 = cam.unproject_position(top_3d)
	if anchor.x < 40.0 or anchor.x > vp_sz.x - 40.0 or anchor.y < 52.0 or anchor.y > vp_sz.y - 80.0:
		return

	var ease_t: float = 1.0 - pow(1.0 - clampf(_interact_focus_lock_t, 0.0, 1.0), 3.0)
	var a: float = clampf(ease_t, 0.25, 1.0)
	var bob: float = sin(_elapsed * 3.2) * 2.2
	var dia_c := Vector2(anchor.x, anchor.y - 12.0 + bob)
	var red_c := Color(DS.SIGNAL.r, DS.SIGNAL.g, DS.SIGNAL.b, 0.96 * a)

	# 1. Iconic Mirror's Edge Catalyst 22x22px crimson rotated diamond + crisp white inner hollow diamond!
	var dia_r: float = lerpf(15.0, 11.5, ease_t)
	DS.draw_diamond(self, dia_c + Vector2(0.0, 1.5), dia_r + 1.0, Color(0.0, 0.0, 0.0, 0.28 * a))
	DS.draw_catalyst_diamond(self, dia_c, dia_r, red_c)

	# 2. Compact solid vivid-crimson interaction badge directly beneath diamond ([F] TALK · MAYA)
	var key_s: String = String(_interact_focus_target.get("action_key", "F")).to_upper()
	var title_s: String = String(_interact_focus_target.get("title", "INTERACT")).to_upper().left(30)
	var med := UIKit.font_medium()
	var mono := UIKit.font_mono_med()
	var fsz: int = 11
	var tw: float = med.get_string_size(title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
	var kw: float = maxf(18.0, mono.get_string_size(key_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 8.0)
	var badge_w: float = kw + tw + 24.0
	var badge_h: float = 25.0
	var badge_r := Rect2(anchor.x - badge_w * 0.5, dia_c.y + dia_r + 8.0, badge_w, badge_h)

	DS.draw_catalyst_chamfer(self, badge_r.grow(1.0), Color(0.0, 0.0, 0.0, 0.26 * a), Color(0, 0, 0, 0), 4.0, 0.0)
	DS.draw_catalyst_chamfer(self, badge_r, red_c, Color(0, 0, 0, 0), 4.0, 0.0)

	# Crisp solid white square keycap [F] inside the crimson pill
	var kr := Rect2(badge_r.position.x + 4.0, badge_r.position.y + 4.0, kw, badge_h - 8.0)
	draw_rect(kr, Color(1.0, 1.0, 1.0, 0.98 * a), true)
	var kby: float = kr.get_center().y + (mono.get_ascent(10) - mono.get_descent(10)) * 0.5 - 0.5
	draw_string(mono, Vector2(kr.position.x, kby), key_s, HORIZONTAL_ALIGNMENT_CENTER, kr.size.x, 10, Color(DS.SIGNAL.r, DS.SIGNAL.g, DS.SIGNAL.b, a))

	var tby: float = badge_r.get_center().y + (med.get_ascent(fsz) - med.get_descent(fsz)) * 0.5 - 0.5
	draw_string(med, Vector2(kr.end.x + 8.0, tby), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(1.0, 1.0, 1.0, 0.98 * a))


func _compute_world_label_layouts(vp_sz: Vector2) -> Array[Dictionary]:
	var font_mono: Font = UIKit.font_mono_med()
	var items: Array[Dictionary] = []
	var cam := _resolve_active_camera()
	var obs_pos: Vector3 = _world_label_observer_pos
	if cam != null and obs_pos == Vector3.ZERO:
		obs_pos = cam.global_position

	var has_focus := not _interact_focus_target.is_empty()
	var focus_id := String(_interact_focus_target.get("id", "")).to_lower()
	var focus_title := String(_interact_focus_target.get("title", "")).to_lower()
	var focus_wpos: Vector3 = _interact_focus_target.get("world_pos", Vector3.ZERO) as Vector3
	for raw in _world_label_targets:
		var wpos: Vector3 = raw.get("world_pos", Vector3.ZERO) as Vector3
		# Suppress ANY duplicate black nametag belonging to the active Mirror's Edge Crimson Focus Diamond!
		if has_focus:
			var rid := String(raw.get("id", "")).to_lower()
			var rtitle := String(raw.get("title", "")).to_lower()
			var xz_d: float = Vector2(wpos.x - focus_wpos.x, wpos.z - focus_wpos.z).length()
			if xz_d < 2.2 or (not focus_id.is_empty() and rid == focus_id) or (not focus_title.is_empty() and not rtitle.is_empty() and (focus_title.contains(rtitle.split("·")[0].strip_edges()) or rtitle.contains(focus_title.split("·")[-1].strip_edges()))):
				continue
		var dist: float = obs_pos.distance_to(wpos)
		if raw.has("distance_m"):
			dist = float(raw["distance_m"])
		var custom_max_d: float = float(raw.get("max_dist_m", WORLD_LOD_MAX_DIST_M))
		if dist > custom_max_d:
			continue
		var tier: String = get_world_label_lod_tier(dist)
		if tier == "hidden":
			continue

		var screen_pt := Vector2.ZERO
		if raw.has("screen_pos_override"):
			screen_pt = raw["screen_pos_override"] as Vector2
		else:
			var proj := _project_world_to_screen(wpos, vp_sz)
			if not bool(proj["visible"]):
				continue
			screen_pt = proj["pos"] as Vector2

		if screen_pt.x < -80.0 or screen_pt.x > vp_sz.x + 80.0 or screen_pt.y < 52.0 or screen_pt.y > vp_sz.y - 40.0:
			continue

		var title_s: String = String(raw.get("title", "")).strip_edges().to_upper()
		if title_s.begins_with("3D PORTAL -> "):
			title_s = "PORTAL · " + title_s.substr(13).split(" · ")[0].strip_edges()
		var prompt_s: String = String(raw.get("prompt_text", "[F] TALK")).strip_edges().to_upper()
		var badge_s: String = String(raw.get("badge", "")).strip_edges().to_upper()
		var col: Color = raw.get("color", UIKit.V3_EMBER) as Color
		var fade_a: float = 1.0
		if dist > 40.0:
			fade_a = clampf(1.0 - (dist - 40.0) / maxf(WORLD_LOD_MAX_DIST_M - 40.0, 1.0), 0.0, 1.0)

		var bw: float = 16.0
		var bh: float = 16.0
		if tier == "chip":
			var tw_c: float = font_mono.get_string_size(title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			bw = clampf(tw_c + 24.0, 86.0, 210.0)
			bh = 22.0
		elif tier == "prompt":
			var tw_p: float = font_mono.get_string_size(title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			var pw_p: float = font_mono.get_string_size(prompt_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			bw = clampf(maxf(tw_p + 24.0, pw_p + 34.0), 116.0, 232.0)
			bh = 38.0

		var anchor_top_y: float = screen_pt.y - bh - (12.0 if tier == "prompt" else (8.0 if tier == "chip" else 4.0))
		var rect := Rect2(screen_pt.x - bw * 0.5, anchor_top_y, bw, bh)
		items.append({
			"id": String(raw.get("id", "")),
			"tier": tier,
			"dist": dist,
			"alpha": fade_a,
			"title": title_s,
			"prompt": prompt_s,
			"badge": badge_s,
			"color": col,
			"anchor": screen_pt,
			"rect": rect,
		})

	if not items.is_empty():
		var solver_items: Array[Dictionary] = []
		for it in items:
			var t_str: String = String(it["tier"])
			solver_items.append({
				"rect": it["rect"] as Rect2,
				"priority": 2 if t_str == "prompt" else (1 if t_str == "chip" else 0),
			})
		# Reserve top-left Squad Stack AND active Side Event Feed as fixed obstacles so world labels never overlap HUD!
		solver_items.append({
			"rect": Rect2(10.0, 10.0, 266.0, 214.0),
			"priority": 100,
			"fixed": true,
		})
		if not _side_feed.is_empty():
			var feed_y: float = clampf(vp_sz.y * 0.30, 214.0, vp_sz.y - 240.0)
			var feed_h: float = float(_side_feed.size()) * 29.0 + 6.0
			solver_items.append({
				"rect": Rect2(14.0, feed_y - 4.0, 376.0, feed_h),
				"priority": 100,
				"fixed": true,
			})
		if solver_items.size() > 1:
			var bounds := Rect2(14.0, 62.0, maxf(160.0, vp_sz.x - 28.0), maxf(160.0, vp_sz.y - 168.0))
			var solved := LabelRepulsion.solve_non_overlapping_rects(solver_items, bounds, 6.0, 32)
			for idx in range(items.size()):
				items[idx]["rect"] = solved[idx]["rect"] as Rect2

	return items


func _draw_world_lod_labels(vp_sz: Vector2) -> void:
	var font_med: Font = UIKit.font_medium()
	var font_mono: Font = UIKit.font_mono_med()
	var layouts := _compute_world_label_layouts(vp_sz)
	_last_world_label_rects.clear()

	for lay in layouts:
		var r: Rect2 = lay["rect"] as Rect2
		_last_world_label_rects.append(r)
		var tier: String = String(lay["tier"])
		var alpha: float = float(lay["alpha"])
		var col: Color = lay["color"] as Color

		if tier == "dot":
			var c: Vector2 = r.position + r.size * 0.5
			draw_circle(c, 4.5, Color(UIKit.V4_BG_SOLID.r, UIKit.V4_BG_SOLID.g, UIKit.V4_BG_SOLID.b, 0.80 * alpha))
			draw_arc(c, 4.8, 0.0, TAU, 16, Color(UIKit.V4_INK_PRIMARY.r, UIKit.V4_INK_PRIMARY.g, UIKit.V4_INK_PRIMARY.b, 0.70 * alpha), 1.0, true)
			draw_circle(c, 2.0, Color(col.r, col.g, col.b, 0.92 * alpha))
		elif tier == "chip":
			var bg := UIKit.V4_GLASS
			bg.a = 0.82 * alpha
			var rim := Color(UIKit.V4_HAIRLINE.r, UIKit.V4_HAIRLINE.g, UIKit.V4_HAIRLINE.b, UIKit.V4_HAIRLINE.a * alpha)
			UIKit.draw_v4_plate(self, r, UIKit.V4_RADIUS_SM, bg, rim, 1.0)
			draw_circle(Vector2(r.position.x + 9.0, r.position.y + r.size.y * 0.5), 2.4, Color(col.r, col.g, col.b, 0.90 * alpha))
			var ty: float = r.position.y + r.size.y * 0.5 + font_med.get_ascent(10) * 0.36
			draw_string(font_med, Vector2(r.position.x + 17.0, ty), String(lay["title"]), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 22.0, 10, Color(UIKit.V4_INK_PRIMARY.r, UIKit.V4_INK_PRIMARY.g, UIKit.V4_INK_PRIMARY.b, 0.94 * alpha))
		else:
			# Clean interactive proximity prompt (< 10m): ZERO left vertical stripe, ZERO leader lines!
			var bg_p := UIKit.V4_BG_DEEP
			bg_p.a = 0.90 * alpha
			var rim_p := Color(UIKit.V4_HAIRLINE_HI.r, UIKit.V4_HAIRLINE_HI.g, UIKit.V4_HAIRLINE_HI.b, UIKit.V4_HAIRLINE_HI.a * alpha)
			UIKit.draw_v4_plate(self, r, UIKit.V4_RADIUS_MD, bg_p, rim_p, 1.0)
			draw_string(font_med, Vector2(r.position.x + 10.0, r.position.y + 15.0), String(lay["title"]), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 18.0, 10, Color(UIKit.V4_INK_PRIMARY.r, UIKit.V4_INK_PRIMARY.g, UIKit.V4_INK_PRIMARY.b, 0.96 * alpha))
			draw_string(font_mono, Vector2(r.position.x + 10.0, r.position.y + 30.0), String(lay["prompt"]), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 18.0, 9, Color(UIKit.V4_ACCENT.r, UIKit.V4_ACCENT.g, UIKit.V4_ACCENT.b, 0.96 * alpha))


func _draw_combatant_markers(vp_sz: Vector2) -> void:
	## v5 Faction-Coded Overhead Combatant Readability (Ally Jade/Ivory + Slot 1/2/3, Enemy Coral, Wild Amber).
	var font_med: Font = UIKit.font_medium()
	var font_mono: Font = UIKit.font_mono_med()
	var cam := _resolve_active_camera()
	var obs_pos: Vector3 = _combatant_observer_pos
	if cam != null and obs_pos == Vector3.ZERO:
		obs_pos = cam.global_position

	var items: Array[Dictionary] = []
	for raw in _combatant_markers:
		var wpos: Vector3 = raw.get("world_pos", Vector3.ZERO) as Vector3
		var faction: String = String(raw.get("faction", "ally")).to_lower()
		var dist: float = obs_pos.distance_to(wpos) if obs_pos != Vector3.ZERO else 8.0
		var max_d: float = 34.0 if faction == "enemy" else (32.0 if faction == "ally" else 26.0)
		if dist > max_d:
			continue

		var proj := _project_world_to_screen(wpos, vp_sz)
		if not bool(proj["visible"]):
			continue
		var spt: Vector2 = proj["pos"] as Vector2
		if spt.x < -60.0 or spt.x > vp_sz.x + 60.0 or spt.y < 54.0 or spt.y > vp_sz.y - 60.0:
			continue

		var name_s: String = String(raw.get("name", "Scanmon")).strip_edges().left(16)
		var slot_num: int = int(raw.get("slot_num", 1))
		var hp_r: float = clampf(float(raw.get("hp_ratio", 1.0)), 0.0, 1.0)
		var poise_r: float = clampf(float(raw.get("poise_ratio", 1.0)), 0.0, 1.0)
		var staggered: bool = bool(raw.get("staggered", false))
		var hostile: bool = bool(raw.get("hostile", faction == "enemy"))

		var fade_a: float = 1.0
		if dist > max_d - 8.0:
			fade_a = clampf((max_d - dist) / 8.0, 0.0, 1.0)

		var bw: float = 104.0
		var bh: float = 28.0
		var compact_wild: bool = (faction == "wild" and not hostile)
		if faction == "ally":
			var nw: float = font_med.get_string_size(name_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			bw = clampf(nw + 38.0, 88.0, 146.0)
			bh = 26.0
		elif faction == "enemy":
			var nw_e: float = font_med.get_string_size(name_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			bw = clampf(nw_e + 34.0, 102.0, 162.0)
			bh = 31.0 if not staggered else 40.0
		else:
			if compact_wild:
				var nw_w: float = font_mono.get_string_size("WILD · " + name_s.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
				bw = clampf(nw_w + 26.0, 84.0, 154.0)
				bh = 20.0
			else:
				var nw_wh: float = font_med.get_string_size("WILD · " + name_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
				bw = clampf(nw_wh + 30.0, 104.0, 166.0)
				bh = 28.0

		var rect := Rect2(spt.x - bw * 0.5, spt.y - bh - 8.0, bw, bh)
		items.append({
			"faction": faction,
			"name": name_s,
			"slot_num": slot_num,
			"hp_ratio": hp_r,
			"poise_ratio": poise_r,
			"staggered": staggered,
			"compact_wild": compact_wild,
			"alpha": fade_a,
			"anchor": spt,
			"rect": rect,
			"priority": 3 if faction == "enemy" else (2 if faction == "ally" else 1),
		})

	if items.is_empty():
		return

	# Zero-overlap repulsion pass so 3v3 squad badges remain crisp & separated!
	if items.size() > 1:
		var solver_items: Array[Dictionary] = []
		for it in items:
			solver_items.append({"rect": it["rect"] as Rect2, "priority": int(it["priority"])})
		solver_items.append({"rect": Rect2(10.0, 10.0, 268.0, 214.0), "priority": 100, "fixed": true})
		var bounds := Rect2(14.0, 62.0, maxf(160.0, vp_sz.x - 28.0), maxf(160.0, vp_sz.y - 160.0))
		var solved := LabelRepulsion.solve_non_overlapping_rects(solver_items, bounds, 5.0, 24)
		for idx in range(items.size()):
			items[idx]["rect"] = solved[idx]["rect"] as Rect2

	for it in items:
		var r: Rect2 = it["rect"] as Rect2
		var faction: String = String(it["faction"])
		var alpha: float = float(it["alpha"])
		var name_s: String = String(it["name"])
		var hp_r: float = float(it["hp_ratio"])
		var poise_r: float = float(it["poise_ratio"])

		var f_col: Color = UIKit.V5_ALLY_JADE if faction == "ally" else (UIKit.V5_ENEMY_CORAL if faction == "enemy" else UIKit.V5_WILD_AMBER)
		var bg := UIKit.V4_BG_DEEP
		bg.a = 0.84 * alpha
		var border := Color(f_col.r, f_col.g, f_col.b, 0.72 * alpha)
		UIKit.draw_v4_plate(self, r, UIKit.V4_RADIUS_SM, bg, border, 1.1)

		# Small downward caret anchored below pill pointing to creature
		var cx: float = clampf((it["anchor"] as Vector2).x, r.position.x + 12.0, r.position.x + r.size.x - 12.0)
		var cy_bot: float = r.position.y + r.size.y
		var caret := PackedVector2Array([
			Vector2(cx - 4.0, cy_bot - 0.5),
			Vector2(cx + 4.0, cy_bot - 0.5),
			Vector2(cx, cy_bot + 4.5),
		])
		draw_colored_polygon(caret, Color(f_col.r, f_col.g, f_col.b, 0.88 * alpha))

		if faction == "ally":
			# Left Jade circular slot pip (`1`, `2`, `3`) + Ivory name + Jade HP micro-bar
			var pip_c := Vector2(r.position.x + 13.0, r.position.y + r.size.y * 0.5)
			draw_circle(pip_c, 8.0, Color(f_col.r, f_col.g, f_col.b, 0.96 * alpha))
			var slot_str := "%d" % clampi(int(it["slot_num"]), 1, 9)
			var sw := font_mono.get_string_size(slot_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			draw_string(font_mono, Vector2(pip_c.x - sw * 0.5, pip_c.y + font_mono.get_ascent(10) * 0.36), slot_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.03, 0.05, 0.07, alpha))
			var tx: float = r.position.x + 26.0
			draw_string(font_med, Vector2(tx, r.position.y + 13.5), name_s, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 32.0, 10, Color(UIKit.V5_ALLY_IVORY.r, UIKit.V5_ALLY_IVORY.g, UIKit.V5_ALLY_IVORY.b, 0.96 * alpha))
			var bar_w: float = maxf(24.0, r.size.x - 34.0)
			var bar_y: float = r.position.y + r.size.y - 6.0
			draw_rect(Rect2(tx, bar_y, bar_w, 3.0), Color(1.0, 1.0, 1.0, 0.14 * alpha), true)
			draw_rect(Rect2(tx, bar_y, maxf(2.0, bar_w * hp_r), 3.0), Color(f_col.r, f_col.g, f_col.b, 0.95 * alpha), true)
		elif faction == "enemy":
			# Coral diamond pip + Enemy name + Coral HP bar + Amber Poise micro-bar
			var dp := Vector2(r.position.x + 11.0, r.position.y + 10.5)
			var d_poly := PackedVector2Array([
				dp + Vector2(0.0, -4.5),
				dp + Vector2(4.5, 0.0),
				dp + Vector2(0.0, 4.5),
				dp + Vector2(-4.5, 0.0),
			])
			draw_colored_polygon(d_poly, Color(f_col.r, f_col.g, f_col.b, 0.96 * alpha))
			var tx_e: float = r.position.x + 21.0
			draw_string(font_med, Vector2(tx_e, r.position.y + 13.5), name_s, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 26.0, 10, Color(UIKit.V5_ALLY_IVORY.r, UIKit.V5_ALLY_IVORY.g, UIKit.V5_ALLY_IVORY.b, 0.96 * alpha))
			var bw_e: float = maxf(28.0, r.size.x - 28.0)
			draw_rect(Rect2(tx_e, r.position.y + 17.5, bw_e, 3.5), Color(1.0, 1.0, 1.0, 0.14 * alpha), true)
			draw_rect(Rect2(tx_e, r.position.y + 17.5, maxf(2.0, bw_e * hp_r), 3.5), Color(f_col.r, f_col.g, f_col.b, 0.96 * alpha), true)
			draw_rect(Rect2(tx_e, r.position.y + 23.0, bw_e, 2.0), Color(1.0, 1.0, 1.0, 0.12 * alpha), true)
			draw_rect(Rect2(tx_e, r.position.y + 23.0, maxf(1.5, bw_e * poise_r), 2.0), Color(UIKit.V5_WILD_AMBER.r, UIKit.V5_WILD_AMBER.g, UIKit.V5_WILD_AMBER.b, 0.92 * alpha), true)
			if bool(it["staggered"]):
				draw_string(font_mono, Vector2(tx_e, r.position.y + 35.5), "STAGGERED", HORIZONTAL_ALIGNMENT_LEFT, bw_e, 8, Color(UIKit.V5_WILD_AMBER.r, UIKit.V5_WILD_AMBER.g, UIKit.V5_WILD_AMBER.b, 0.96 * alpha))
		else:
			# Wild Amber reticle ring + WILD tag + HP bar (when engaged)
			var wp := Vector2(r.position.x + 11.0, r.position.y + (r.size.y * 0.5 if bool(it["compact_wild"]) else 10.5))
			draw_arc(wp, 4.0, 0.0, TAU, 14, Color(f_col.r, f_col.g, f_col.b, 0.94 * alpha), 1.4, true)
			draw_circle(wp, 1.6, Color(f_col.r, f_col.g, f_col.b, 0.94 * alpha))
			var tx_w: float = r.position.x + 20.0
			if bool(it["compact_wild"]):
				var ty_w: float = r.position.y + r.size.y * 0.5 + font_mono.get_ascent(9) * 0.36
				draw_string(font_mono, Vector2(tx_w, ty_w), "WILD · " + name_s.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 24.0, 9, Color(f_col.r, f_col.g, f_col.b, 0.94 * alpha))
			else:
				draw_string(font_med, Vector2(tx_w, r.position.y + 13.5), "WILD · " + name_s, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 24.0, 10, Color(f_col.r, f_col.g, f_col.b, 0.96 * alpha))
				var bw_w: float = maxf(26.0, r.size.x - 26.0)
				draw_rect(Rect2(tx_w, r.position.y + r.size.y - 6.5, bw_w, 3.0), Color(1.0, 1.0, 1.0, 0.14 * alpha), true)
				draw_rect(Rect2(tx_w, r.position.y + r.size.y - 6.5, maxf(2.0, bw_w * hp_r), 3.0), Color(f_col.r, f_col.g, f_col.b, 0.95 * alpha), true)


func _draw_floating_popups(vp_sz: Vector2) -> void:
	var font_num: Font = UIKit.font_mono_med()
	var layouts := _compute_popup_layouts(vp_sz)
	for lay in layouts:
		var p: Dictionary = lay["popup"]
		var age: float = float(p["age"])
		var dur: float = maxf(float(p["duration"]), 0.1)
		var norm_t: float = clampf(age / dur, 0.0, 1.0)

		# Punchy BACK_OUT spring scale pop in first 0.20s, smooth alpha fade in final 30%
		var scale_val: float = 1.0
		if age < 0.20:
			var pop_t: float = clampf(age / 0.20, 0.0, 1.0)
			scale_val = lerpf(0.28, 1.0, _ease_back_out(pop_t, (float(p["peak_scale"]) - 1.0) * 6.5))
		var alpha: float = 1.0 if norm_t < 0.68 else clampf(1.0 - ((norm_t - 0.68) / 0.32), 0.0, 1.0)

		var screen_pos: Vector2 = lay["screen_pos"] as Vector2
		var text_s: String = String(p["text"])
		var fsz: int = int(p["font_size"])
		var col: Color = p["color"]
		var acc: Color = p["accent"]
		col.a = alpha
		acc.a = alpha

		draw_set_transform(screen_pos, 0.0, Vector2(scale_val, scale_val))

		if bool(p["is_pill"]):
			# Clean borderless floating combat callout (zero stacked heavy dark boxes over center action!)
			var sub_s: String = String(p["sub_badge"])
			var combined: String = ("%s %s" % [text_s, sub_s]).strip_edges() if not sub_s.is_empty() else text_s
			var call_fsz: int = maxi(12, fsz)
			var c_sz: Vector2 = font_num.get_string_size(combined, HORIZONTAL_ALIGNMENT_LEFT, -1, call_fsz)
			var cx_t: float = -c_sz.x * 0.5
			var cy_t: float = font_num.get_ascent(call_fsz) * 0.36
			var sh_c := Color(0.03, 0.04, 0.07, 0.88 * alpha)
			for off in [Vector2(-1.3, 0.0), Vector2(1.3, 0.0), Vector2(0.0, -1.3), Vector2(0.0, 1.6)]:
				draw_string(font_num, Vector2(cx_t + off.x, cy_t + off.y), combined, HORIZONTAL_ALIGNMENT_LEFT, -1, call_fsz, sh_c)
			var call_col: Color = acc.lightened(0.22)
			call_col.a = alpha
			draw_string(font_num, Vector2(cx_t, cy_t), combined, HORIZONTAL_ALIGNMENT_LEFT, -1, call_fsz, call_col)
		else:
			var t_sz: Vector2 = font_num.get_string_size(text_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
			var tx: float = -t_sz.x * 0.5
			var ty: float = font_num.get_ascent(fsz) * 0.34

			# Dramatic horizontal light streak flare behind CRIT / COUNTER numbers
			if bool(p["has_streak"]) and age < 0.42:
				var st_a: float = clampf(1.0 - (age / 0.42), 0.0, 1.0) * alpha
				var half_w: float = t_sz.x * 0.72 + 22.0
				var streak_poly := PackedVector2Array([
					Vector2(-half_w, 0.0),
					Vector2(0.0, -5.5),
					Vector2(half_w, 0.0),
					Vector2(0.0, 5.5),
				])
				draw_colored_polygon(streak_poly, Color(acc.r, acc.g, acc.b, 0.34 * st_a))

			# Crisp dark shadow/outline for instant readability on bright sunlit Manhattan plazas
			var shadow_col := Color(0.04, 0.06, 0.10, 0.86 * alpha)
			for off in [Vector2(-1.6, 0.0), Vector2(1.6, 0.0), Vector2(0.0, -1.6), Vector2(0.0, 2.0), Vector2(1.8, 2.2)]:
				draw_string(font_num, Vector2(tx + off.x, ty + off.y), text_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, shadow_col)
			draw_string(font_num, Vector2(tx, ty), text_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, col)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_victory_banner(vp_sz: Vector2) -> void:
	## Sleek chamfered celebratory Duel Victory ribbon with golden optical ticks (zero extra nodes!).
	var dur: float = maxf(_victory_duration, 0.2)
	var elapsed_b: float = clampf(dur - _victory_timer, 0.0, dur)
	var in_t: float = clampf(elapsed_b / 0.28, 0.0, 1.0)
	var out_t: float = clampf(_victory_timer / 0.44, 0.0, 1.0)
	var slide_e: float = _ease_back_out(in_t, 1.35)
	var alpha: float = clampf(in_t * 1.6, 0.0, 1.0) * out_t

	var font_title: Font = UIKit.font_medium()
	var font_mono: Font = UIKit.font_mono_med()
	var title_fsz: int = 24
	var sub_fsz: int = 12
	var title_w: float = font_title.get_string_size(_victory_title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_fsz).x
	var sub_w: float = font_mono.get_string_size(_victory_subtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_fsz).x

	var ribbon_w: float = clampf(maxf(title_w, sub_w) + 156.0, 390.0, minf(680.0, vp_sz.x - 48.0))
	var ribbon_h: float = 78.0
	var cx: float = vp_sz.x * 0.5
	var slide_y: float = lerpf(-28.0, 0.0, slide_e) + lerpf(-16.0, 0.0, out_t)
	var cy: float = clampf(vp_sz.y * 0.26, 134.0, vp_sz.y * 0.34) + slide_y
	var x0: float = cx - ribbon_w * 0.5
	var y0: float = cy - ribbon_h * 0.5
	var cut: float = 16.0

	var gold := Color(1.0, 0.85, 0.36, alpha)
	var gold_soft := Color(1.0, 0.92, 0.62, 0.56 * alpha)
	var cyan_acc := Color(0.36, 0.94, 1.0, 0.68 * alpha)
	var bg_col := Color(0.052, 0.072, 0.112, 0.92 * alpha)

	# Clean v4 celebration banner (zero harsh 16px sci-fi chamfers or animated flares!)
	UIKit.draw_v4_plate(self, Rect2(x0, y0, ribbon_w, ribbon_h), UIKit.V4_RADIUS_LG, bg_col, gold, 1.4, 0.34 * alpha)

	# Left clean Rank badge
	var rank_col: Color = _rank_color_for_label(_victory_rank)
	rank_col.a = alpha
	var crest_c := Vector2(x0 + 46.0, cy)
	draw_circle(crest_c, 22.0, Color(0.05, 0.07, 0.11, 0.92 * alpha))
	draw_arc(crest_c, 22.0, 0.0, TAU, 36, gold, 1.5, true)
	var r_fsz: int = 21 if _victory_rank.length() == 1 else 17
	var r_sz: Vector2 = font_title.get_string_size(_victory_rank, HORIZONTAL_ALIGNMENT_LEFT, -1, r_fsz)
	draw_string(font_title, Vector2(crest_c.x - r_sz.x * 0.5, crest_c.y + font_title.get_ascent(r_fsz) * 0.36), _victory_rank, HORIZONTAL_ALIGNMENT_LEFT, -1, r_fsz, rank_col)

	# Crisp title & subtitle typography
	var text_x: float = x0 + 84.0
	var title_y: float = y0 + 35.0
	draw_string(font_title, Vector2(text_x, title_y), _victory_title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_fsz, Color(0.96, 0.95, 0.93, alpha))
	if not _victory_subtitle.is_empty():
		draw_string(font_mono, Vector2(text_x, y0 + 57.0), _victory_subtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_fsz, gold_soft)


func _draw_tag_in_flash(vp_sz: Vector2) -> void:
	## Clean subtle mid-left partner swap toast (no diagonal corner wedges or skewed plates).
	var dur: float = maxf(_tag_in_duration, 0.1)
	var elapsed_t: float = clampf(dur - _tag_in_timer, 0.0, dur)
	var norm: float = clampf(elapsed_t / dur, 0.0, 1.0)
	var badge_in: float = _ease_back_out(clampf(elapsed_t / 0.11, 0.0, 1.0), 1.2)
	var badge_a: float = 1.0 if norm < 0.68 else clampf(1.0 - (norm - 0.68) / 0.32, 0.0, 1.0)

	var font_med: Font = UIKit.font_medium()
	var font_mono: Font = UIKit.font_mono_med()
	var sp_fsz: int = 14
	var sp_w: float = font_med.get_string_size(_tag_in_species, HORIZONTAL_ALIGNMENT_LEFT, -1, sp_fsz).x
	var bw: float = clampf(sp_w + 48.0, 156.0, 260.0)
	var bh: float = 44.0
	var x0: float = lerpf(-bw * 0.35, 18.0, badge_in)
	var y0: float = clampf(vp_sz.y * 0.36, 188.0, vp_sz.y - 160.0)

	var bg_tag := UIKit.V4_BG_DEEP
	bg_tag.a = 0.90 * badge_a
	var rim := Color(UIKit.V4_HAIRLINE_HI.r, UIKit.V4_HAIRLINE_HI.g, UIKit.V4_HAIRLINE_HI.b, UIKit.V4_HAIRLINE_HI.a * badge_a)
	UIKit.draw_v4_plate(self, Rect2(x0, y0, bw, bh), UIKit.V4_RADIUS_MD, bg_tag, rim, 1.0)
	draw_string(font_mono, Vector2(x0 + 14.0, y0 + 16.0), "TAG IN", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(UIKit.V4_INK_MUTED.r, UIKit.V4_INK_MUTED.g, UIKit.V4_INK_MUTED.b, badge_a))
	draw_string(font_med, Vector2(x0 + 14.0, y0 + 34.0), _tag_in_species, HORIZONTAL_ALIGNMENT_LEFT, -1, sp_fsz, Color(UIKit.V4_INK_PRIMARY.r, UIKit.V4_INK_PRIMARY.g, UIKit.V4_INK_PRIMARY.b, badge_a))


static func _rank_color_for_label(rank_str: String) -> Color:
	for r in RANK_THRESHOLDS:
		if String(r["rank"]) == rank_str:
			return r["color"] as Color
	return Color("#FFD44C")


func _draw_style_combo_gauge(vp_sz: Vector2) -> void:
	var a: float = clampf(_style_vis_alpha, 0.0, 1.0)
	var slide_x: float = (1.0 - a) * 20.0
	var rank_info: Dictionary = RANK_THRESHOLDS[clampi(_style_rank_idx, 0, RANK_THRESHOLDS.size() - 1)]
	var rank_str: String = String(rank_info["rank"])
	var rank_title: String = String(rank_info["title"])
	var r_col: Color = rank_info["color"]

	var anchor_x: float = vp_sz.x - 18.0 + slide_x
	var anchor_y: float = vp_sz.y * 0.40
	var panel_w: float = 204.0
	var panel_h: float = 88.0
	var x0: float = anchor_x - panel_w
	var y0: float = anchor_y - panel_h * 0.5

	# Clean v4 rounded glass combo card (zero -12 deg skewed parallelograms!)
	var bg_col := UIKit.V4_GLASS
	bg_col.a = 0.86 * a
	var rim_col := Color(UIKit.V4_HAIRLINE.r, UIKit.V4_HAIRLINE.g, UIKit.V4_HAIRLINE.b, UIKit.V4_HAIRLINE.a * a)
	UIKit.draw_v4_plate(self, Rect2(x0, y0, panel_w, panel_h), UIKit.V4_RADIUS_LG, bg_col, rim_col, 1.0)

	# 1. Clean circular Rank Emblem
	var badge_c := Vector2(x0 + 36.0, y0 + 36.0)
	var rank_pop: float = 1.0
	if _rank_pop_timer > 0.0:
		var rp_t: float = 1.0 - clampf(_rank_pop_timer / 0.36, 0.0, 1.0)
		rank_pop = lerpf(1.30, 1.0, rp_t)

	draw_set_transform(badge_c, 0.0, Vector2(rank_pop, rank_pop))
	draw_circle(Vector2.ZERO, 21.0, Color(0.05, 0.065, 0.095, 0.90 * a))
	draw_arc(Vector2.ZERO, 21.0, 0.0, TAU, 32, Color(r_col.r, r_col.g, r_col.b, 0.85 * a), 1.5, true)

	var font_rank: Font = UIKit.font_medium()
	var r_fsz: int = 20 if rank_str.length() == 1 else 16
	var r_sz: Vector2 = font_rank.get_string_size(rank_str, HORIZONTAL_ALIGNMENT_LEFT, -1, r_fsz)
	draw_string(font_rank, Vector2(-r_sz.x * 0.5, font_rank.get_ascent(r_fsz) * 0.36), rank_str, HORIZONTAL_ALIGNMENT_LEFT, -1, r_fsz, Color(r_col.r, r_col.g, r_col.b, a))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 2. Tabular Hit Counter + Rank Title
	var font_mono: Font = UIKit.font_mono_med()
	var hit_pop: float = 1.0 + 0.16 * clampf(_hit_pop_timer / 0.22, 0.0, 1.0)
	var hits_str: String = "%02d" % maxi(1, _combo_hits)
	var hit_pos := Vector2(x0 + 68.0, y0 + 33.0)

	draw_set_transform(hit_pos, 0.0, Vector2(hit_pop, hit_pop))
	draw_string(font_mono, Vector2.ZERO, hits_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(UIKit.V4_INK_PRIMARY.r, UIKit.V4_INK_PRIMARY.g, UIKit.V4_INK_PRIMARY.b, a))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	draw_string(font_mono, Vector2(x0 + 114.0, y0 + 31.0), "HITS", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(UIKit.V4_INK_MUTED.r, UIKit.V4_INK_MUTED.g, UIKit.V4_INK_MUTED.b, a))
	draw_string(font_mono, Vector2(x0 + 68.0, y0 + 48.0), rank_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(r_col.r, r_col.g, r_col.b, 0.92 * a))

	# 3. Clean Straight Decaying Bar
	var bar_x: float = x0 + 14.0
	var bar_y: float = y0 + 62.0
	var bar_w: float = panel_w - 28.0
	var bar_h: float = 4.0
	var decay_ratio: float = clampf(_combo_decay_timer / COMBO_DECAY_DURATION_S, 0.0, 1.0)
	UIKit.draw_v4_plate(self, Rect2(bar_x, bar_y, bar_w, bar_h), 2, Color(0.03, 0.04, 0.07, 0.80 * a))
	if decay_ratio > 0.005:
		UIKit.draw_v4_plate(self, Rect2(bar_x, bar_y, maxf(3.0, bar_w * decay_ratio), bar_h), 2, Color(r_col.r, r_col.g, r_col.b, 0.92 * a))

	# 4. Quiet Last Chain Caption
	if not _last_chain_callout.is_empty():
		draw_string(font_mono, Vector2(bar_x, y0 + 80.0), _last_chain_callout.left(22), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(UIKit.V4_INK_SECONDARY.r, UIKit.V4_INK_SECONDARY.g, UIKit.V4_INK_SECONDARY.b, 0.86 * a))


# =============================================================================
# Internal Helpers
# =============================================================================

func _recompute_style_rank() -> void:
	var new_idx: int = 0
	for i in range(RANK_THRESHOLDS.size()):
		if _style_score >= float(RANK_THRESHOLDS[i]["min_score"]):
			new_idx = i
	if new_idx != _style_rank_idx:
		if new_idx > _style_rank_idx:
			_rank_pop_timer = 0.36
		_style_rank_idx = new_idx
		_max_rank_idx_this_combo = maxi(_max_rank_idx_this_combo, _style_rank_idx)
		style_rank_changed.emit(get_style_rank(), _combo_hits, _style_score)
	else:
		_max_rank_idx_this_combo = maxi(_max_rank_idx_this_combo, _style_rank_idx)


func _resolve_active_camera() -> Camera3D:
	if _camera_override != null and is_instance_valid(_camera_override):
		return _camera_override
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			return vp.get_camera_3d()
	return null


func _project_world_to_screen(world_pos: Vector3, vp_sz: Vector2) -> Dictionary:
	var cam := _resolve_active_camera()
	if cam == null:
		return {"visible": true, "pos": vp_sz * 0.5}
	if cam.is_position_behind(world_pos):
		return {"visible": false, "pos": Vector2.ZERO}
	var p2: Vector2 = cam.unproject_position(world_pos)
	return {"visible": true, "pos": p2}


static func _ease_back_out(t: float, overshoot: float = 1.9) -> float:
	var c1: float = maxf(0.5, overshoot)
	var c3: float = c1 + 1.0
	var u: float = clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + c3 * u * u * u + c1 * u * u


static func _reaction_callout_color(text_upper: String) -> Color:
	if text_upper.contains("COHERENCE") or text_upper.contains("STAGGER") or text_upper.contains("BREAK"):
		return Color("#FFD447")
	if text_upper.contains("PERFECT") or text_upper.contains("COUNTER"):
		return Color("#5CF6FF")
	if text_upper.contains("ARC") or text_upper.contains("ELECTRIC") or text_upper.contains("VOLT"):
		return Color("#3CE8FF")
	if text_upper.contains("HYDRANT") or text_upper.contains("WET") or text_upper.contains("FLUID") or text_upper.contains("SOAK"):
		return Color("#38C4FF")
	if text_upper.contains("STEAM") or text_upper.contains("THERMAL") or text_upper.contains("IGNITE") or text_upper.contains("SCALD"):
		return Color("#FF6B35")
	if text_upper.contains("SHATTER") or text_upper.contains("BRITTLE"):
		return Color("#FFB347")
	if text_upper.contains("RESONAN") or text_upper.contains("ACOUSTIC") or text_upper.contains("BRONZE"):
		return Color("#F5CA54")
	if text_upper.contains("OPTICAL") or text_upper.contains("REFRACT") or text_upper.contains("SHUTTER"):
		return Color("#98A8FF")
	return Color("#E2ECF4")
