# ui-system: unified
class_name CombatFeedbackOverlay
extends Control
## World overlays and combat feedback for the Play HUD, drawn through ScanmonDS.
##
##  - World markers: one nametag component in three distance tiers with hard caps, one
##    interact chip, one tracked-objective marker. Nothing draws under a HUD zone.
##  - One feedback slot above the action dock. By priority it carries the duel result, the
##    counter window, a timed action prompt (the dodge call), then queued combat callouts.
##  - Damage numbers: small numeral plates at the hit, four at most.
##  - Lock-on: square corner brackets on the target.
##
## Custom drawn, no child nodes. It redraws only while something on it is live.

const DS = preload("res://ui/design_system.gd")

signal style_rank_changed(new_rank: String, combo_hits: int, style_score: float)
signal side_event_pushed(title: String, value: String)
signal combo_expired(final_hits: int, max_rank: String)

const COMBO_DECAY_DURATION_S: float = 4.6
const VICTORY_BANNER_DURATION_S: float = 3.2
const TAG_IN_FLASH_DURATION_S: float = 0.45

# Damage numbers
const NUMBER_POOL: int = 8
const NUMBER_CAP: int = 4
const NUMBER_LIFE_S: float = 0.72
const NUMBER_RISE_PX: float = 26.0
const NUMBER_MIN_Y: float = 160.0

# The one feedback slot
const SLOT_NONE: int = 0
const SLOT_RESULT: int = 1
const SLOT_COUNTER: int = 2
const SLOT_PROMPT: int = 3
const SLOT_CALLOUT: int = 4
const SLOT_H: float = 28.0
const SLOT_MAX_W: float = 416.0
const SLOT_DOCK_GAP: float = 28.0
const RESULT_SIZE: Vector2 = Vector2(416.0, 48.0)
const CALLOUT_LIFE_S: float = 1.4
const CALLOUT_MIN_SHOW_S: float = 0.5
const CALLOUT_QUEUE_MAX: int = 3

# World markers
const MARKER_PAD: float = 6.0
const KEEPOUT_PAD: float = 16.0
const EDGE_PAD: float = 8.0
const NAME_MAX_W_NEAR: float = 168.0
const NAME_MAX_W_MID: float = 132.0
const CUE_LABEL_MAX_W: float = 232.0
const RETICLE_HALF: float = 22.0
const WORLD_KEEPOUT_PX: float = 72.0  # a 56 px body with 8 px of air on every side
const ENEMY_BODY_FALLBACK_M: float = 1.4
const ENEMY_BODY_MIN_PX: float = 56.0
const TAG_ANCHOR_GAP_M: float = 0.2
const RETICLE_ARM: float = 10.0

const RANK_THRESHOLDS: Array[Dictionary] = [
	{"rank": "D", "min_score": 0.0, "title": "DISRUPT"},
	{"rank": "C", "min_score": 100.0, "title": "CHAIN"},
	{"rank": "B", "min_score": 220.0, "title": "BREAK"},
	{"rank": "A", "min_score": 380.0, "title": "APEX"},
	{"rank": "S", "min_score": 580.0, "title": "SURGE"},
	{"rank": "S+", "min_score": 820.0, "title": "SUPERNOVA"},
]

var _camera_override: Camera3D = null
var _lock_on_target: Node3D = null
var _lock_on_acquire_t: float = 0.0

# Damage number pool (no allocation per hit)
var _popups: Array[Dictionary] = []
var _popup_cursor: int = 0
var _popup_spread: int = 0

# Style rank. It feeds duel results; it is not drawn during play.
var _combo_hits: int = 0
var _style_score: float = 0.0
var _style_rank_idx: int = 0
var _max_rank_idx_this_combo: int = 0
var _combo_decay_timer: float = 0.0
var _last_chain_callout: String = ""

# Feedback slot content
var _callout_active: bool = false
var _callout_text: String = ""
var _callout_value: String = ""
var _callout_tone: int = DS.Tone.NEUTRAL
var _callout_age: float = 0.0
var _callout_queue: Array[Dictionary] = []
var _prompt_text: String = ""
var _prompt_key: String = ""
var _prompt_tone: int = DS.Tone.DANGER
var _prompt_timer: float = 0.0
var _prompt_max: float = 1.0
var _counter_timer: float = 0.0
var _counter_max: float = 2.2
var _victory_timer: float = 0.0
var _victory_duration: float = VICTORY_BANNER_DURATION_S
var _victory_title: String = ""
var _victory_subtitle: String = ""
var _victory_rank: String = "S"
var _tag_in_timer: float = 0.0
var _tag_in_duration: float = TAG_IN_FLASH_DURATION_S
var _tag_in_species: String = ""
var _tag_in_color: Color = DS.CLEAR

var _elapsed: float = 0.0
var _was_drawing_anything: bool = false
var _touch_mode: bool = false
# World points markers must stay off: slot 0 is 3D Lumi, slot 1 the active weakpoint.
var _world_keepouts: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _combat_engaged: bool = false

# World markers: trainers, portals and props, then allies, enemies and wild Scanmon
var _world_label_targets: Array[Dictionary] = []
var _world_label_observer_pos: Vector3 = Vector3.ZERO
var _combatant_markers: Array[Dictionary] = []
var _combatant_observer_pos: Vector3 = Vector3.ZERO
var _hud_keepout_rects: Array[Rect2] = []
var _marker_candidate_count: int = 0
var _marker_rects: Array[Rect2] = []
var _fit_cache: Dictionary = {}

# Tracked objective marker and the one world interact cue
var _tracked_waypoint: Dictionary = {}
var _waypoint_observer_pos: Vector3 = Vector3.ZERO
var _interact_focus_target: Dictionary = {}  # {id, title, action_key, world_pos, height_m}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_LEFT)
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
	for _i in range(NUMBER_POOL):
		_popups.append({
			"active": false,
			"world_pos": Vector3.ZERO,
			"kind": "normal",
			"text": "",
			"is_pill": false,
			"big": false,
			"hurt": false,
			"offset_xy": Vector2.ZERO,
			"age": 0.0,
			"duration": NUMBER_LIFE_S,
		})


# =============================================================================
# Public API
# =============================================================================

func set_camera(cam: Camera3D) -> void:
	_camera_override = cam


func set_world_keepout(slot: int, world_pos: Vector3) -> void:
	## A world point no marker may cover (a WORLD_KEEPOUT_PX box around it). Vector3.INF clears.
	if slot >= 0 and slot < _world_keepouts.size() and _world_keepouts[slot] != world_pos:
		_world_keepouts[slot] = world_pos
		queue_redraw()


func get_world_keepout_rects(vp_sz_override: Vector2 = Vector2.ZERO) -> Array[Rect2]:
	## Screen boxes of the world keep-outs and of the lock-on reticle, as the marker pass uses them.
	var out: Array[Rect2] = []
	_append_world_keepouts(out, _resolve_vp(vp_sz_override))
	return out


func _append_world_keepouts(out: Array[Rect2], vp_sz: Vector2) -> void:
	## Appends straight into the marker pass's obstacle list, so a layout pass makes no extra array.
	var cam := _resolve_active_camera()
	for wp in _world_keepouts:
		if wp == Vector3.INF or (cam != null and cam.is_position_behind(wp)):
			continue
		var c: Vector2 = cam.unproject_position(wp) if cam != null else vp_sz * 0.5
		out.append(Rect2(c - Vector2(WORLD_KEEPOUT_PX, WORLD_KEEPOUT_PX) * 0.5, Vector2(WORLD_KEEPOUT_PX, WORLD_KEEPOUT_PX)))
	if cam != null and _lock_on_target != null and is_instance_valid(_lock_on_target):
		var lp: Vector3 = _lock_on_target.global_position + Vector3(0.0, 0.9, 0.0)
		if not cam.is_position_behind(lp):
			var lc: Vector2 = cam.unproject_position(lp)
			out.append(Rect2(lc - Vector2(RETICLE_HALF, RETICLE_HALF), Vector2(RETICLE_HALF, RETICLE_HALF) * 2.0))


func set_touch_mode(enabled: bool) -> void:
	## Touch play: no keyboard keycaps. The world interact cue is a plain name plate and the
	## touch layer's interact button is the action.
	if _touch_mode != enabled:
		_touch_mode = enabled
		queue_redraw()


func is_touch_mode() -> bool:
	return _touch_mode


func set_combat_engaged(engaged: bool) -> void:
	## While a fight is on, the world interact cue is suppressed.
	if _combat_engaged != engaged:
		_combat_engaged = engaged
		queue_redraw()


func is_combat_engaged() -> bool:
	return _combat_engaged


func set_lock_on_target(node: Node3D) -> void:
	var prev := _lock_on_target
	_lock_on_target = node if (node != null and is_instance_valid(node)) else null
	if _lock_on_target != null and _lock_on_target != prev:
		_lock_on_acquire_t = DS.T_BASE
	queue_redraw()


func get_lock_on_target() -> Node3D:
	if _lock_on_target != null and not is_instance_valid(_lock_on_target):
		_lock_on_target = null
	return _lock_on_target


func get_lock_on_state() -> Dictionary:
	## What the reticle shows for the locked target. Targets differ (rival, duel opponent, remote
	## peer, raid boss anchor), so every read is optional: a target without the member reads false.
	var state := {"locked": false, "telegraphing": false, "staggered": false}
	var target := get_lock_on_target()
	if target == null:
		return state
	state["locked"] = true
	if target.has_method("is_telegraphing_attack"):
		state["telegraphing"] = target.call("is_telegraphing_attack") == true
	state["staggered"] = target.get("is_staggered") == true
	return state


func spawn_damage_popup(
	world_pos: Vector3,
	amount: Variant = 0,
	kind: String = "normal",
	label: String = ""
) -> void:
	## One combat event. A named event (reaction, break, chain, counter, finisher) goes through the
	## single callout slot; the damage itself shows as a small number plate at the hit.
	var amt_i: int = int(round(float(amount)))
	var k: String = kind.strip_edges().to_lower()
	var lbl: String = label.strip_edges().to_upper()
	var is_status: bool = (k == "reaction" or k == "stagger" or k == "break")

	if is_status or not lbl.is_empty():
		var tone: int = DS.Tone.NEUTRAL
		if k == "stagger" or k == "break" or lbl.contains("BREAK") or lbl.contains("STAGGER"):
			tone = DS.Tone.BREAK
		push_callout(lbl if not lbl.is_empty() else "REACTION", ("+%d" % amt_i) if amt_i > 0 else "", tone)
	if is_status or (amt_i <= 0 and k != "player_hit"):
		return

	if _popups.is_empty():
		_init_popup_pool()
	# Four numbers at most: the oldest gives way.
	var live: int = 0
	var oldest: Dictionary = {}
	for p in _popups:
		if bool(p["active"]):
			live += 1
			if oldest.is_empty() or float(p["age"]) > float(oldest["age"]):
				oldest = p
	if live >= NUMBER_CAP and not oldest.is_empty():
		oldest["active"] = false

	var slot: Dictionary = _popups[_popup_cursor]
	_popup_cursor = (_popup_cursor + 1) % NUMBER_POOL
	_popup_spread = (_popup_spread + 1) % 3
	slot["active"] = true
	slot["world_pos"] = world_pos + Vector3(0.0, 0.95, 0.0)
	slot["kind"] = k
	slot["age"] = 0.0
	slot["duration"] = NUMBER_LIFE_S
	slot["big"] = (k == "counter" or k == "crit" or k == "finisher")
	slot["hurt"] = (k == "player_hit")
	slot["text"] = ("-%d" % maxi(1, amt_i)) if k == "player_hit" else ("%d" % maxi(1, amt_i))
	slot["offset_xy"] = Vector2(float(_popup_spread - 1) * 30.0, -18.0)
	queue_redraw()


func push_callout(text: String, value: String = "", tone: int = DS.Tone.NEUTRAL) -> void:
	## Queues a combat callout for the one feedback slot. A repeat of the live line refreshes it.
	var clean: String = text.strip_edges().to_upper()
	if clean.is_empty():
		return
	var val: String = value.strip_edges().to_upper()
	if _callout_active and _callout_text == clean:
		_callout_value = val
		_callout_age = minf(_callout_age, CALLOUT_MIN_SHOW_S)
	elif _callout_active and _callout_age < CALLOUT_MIN_SHOW_S:
		for q in _callout_queue:
			if String(q["text"]) == clean:
				q["value"] = val
				return
		if _callout_queue.size() >= CALLOUT_QUEUE_MAX:
			_callout_queue.remove_at(0)
		_callout_queue.append({"text": clean, "value": val, "tone": tone})
	else:
		_callout_active = true
		_callout_text = clean
		_callout_value = val
		_callout_tone = tone
		_callout_age = 0.0
	queue_redraw()


func show_action_prompt(text: String, key: String = "", duration_s: float = 1.6, tone: int = DS.Tone.DANGER) -> void:
	## A timed call to act (the dodge call on a telegraph). It takes the feedback slot for its
	## window, with its key as a keycap and a sweep that drains with the time left.
	_prompt_text = text.strip_edges().to_upper()
	_prompt_key = key.strip_edges().to_upper()
	_prompt_tone = tone
	_prompt_max = maxf(0.3, duration_s)
	_prompt_timer = _prompt_max if not _prompt_text.is_empty() else 0.0
	queue_redraw()


func clear_action_prompt() -> void:
	if _prompt_timer > 0.0:
		_prompt_timer = 0.0
		queue_redraw()


func get_action_prompt() -> Dictionary:
	if _prompt_timer <= 0.0:
		return {"active": false, "text": "", "key": ""}
	return {"active": true, "text": _prompt_text, "key": _prompt_key, "remaining_s": _prompt_timer}


func register_combo_hit(damage_pts: float = 12.0, reaction_bonus: float = 0.0, callout: String = "") -> void:
	_combo_hits += 1
	_style_score += maxf(18.0, damage_pts * 2.4) + maxf(0.0, reaction_bonus) + minf(float(_combo_hits) * 5.0, 45.0)
	_combo_decay_timer = COMBO_DECAY_DURATION_S
	if not callout.is_empty():
		_last_chain_callout = callout.to_upper()
	_recompute_style_rank()


func register_style_bonus(points: float, callout: String = "") -> void:
	if points <= 0.0:
		return
	_style_score += points
	_combo_decay_timer = COMBO_DECAY_DURATION_S
	if _combo_hits == 0:
		_combo_hits = 1
	if not callout.is_empty():
		_last_chain_callout = callout.to_upper()
	_recompute_style_rank()


func trigger_perfect_dodge_flash(counter_window_s: float = 2.2) -> void:
	## A perfect dodge opens the counter window: the feedback slot shows it until it closes.
	_counter_max = maxf(0.5, counter_window_s)
	_counter_timer = _counter_max
	register_style_bonus(140.0, "PERFECT DODGE")
	queue_redraw()


func set_counter_window_active(active: bool, time_remaining: float = 0.0) -> void:
	if active:
		_counter_timer = maxf(0.1, time_remaining)
		_counter_max = maxf(_counter_max, _counter_timer)
	else:
		_counter_timer = 0.0
	queue_redraw()


func clear_counter_banner() -> void:
	_counter_timer = 0.0
	queue_redraw()


func trigger_victory_banner(title: String, subtitle: String, rank: String = "S") -> void:
	## The duel result takes the feedback slot for 3.2 s.
	_victory_title = title.strip_edges().to_upper() if not title.strip_edges().is_empty() else "DUEL VICTORY"
	_victory_subtitle = subtitle.strip_edges().to_upper()
	_victory_rank = rank.strip_edges().to_upper() if not rank.strip_edges().is_empty() else "S"
	_victory_duration = VICTORY_BANNER_DURATION_S
	_victory_timer = _victory_duration
	queue_redraw()


func trigger_tag_in_flash(species_name: String, accent_color: Color = DS.CLEAR) -> void:
	## A quick-assist tag-in reads as one callout line.
	_tag_in_species = species_name.strip_edges().to_upper() if not species_name.strip_edges().is_empty() else "SCANMON"
	_tag_in_color = accent_color
	_tag_in_duration = TAG_IN_FLASH_DURATION_S
	_tag_in_timer = _tag_in_duration
	push_callout("TAG IN", _tag_in_species, DS.Tone.ALLY)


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
	## Screen rects of everything combat feedback shows right now: the feedback slot (as the one
	## "pill") and each damage number, after clamping and de-overlap.
	var vp_sz: Vector2 = _resolve_vp(vp_sz_override)
	var out: Array[Dictionary] = []
	var kind: int = _slot_kind()
	if kind != SLOT_NONE:
		var r_slot: Rect2 = _slot_rect(vp_sz, kind)
		out.append({"kind": "callout", "text": _slot_text(kind), "is_pill": true, "screen_pos": r_slot.get_center(), "rect": r_slot})
	for lay in _layout_numbers(vp_sz):
		var p: Dictionary = lay["popup"]
		var r: Rect2 = lay["rect"] as Rect2
		out.append({"kind": String(p["kind"]), "text": String(p["text"]), "is_pill": false, "screen_pos": r.get_center(), "rect": r})
	return out


func get_combo_hits() -> int:
	return _combo_hits


func get_style_score() -> float:
	return _style_score


func get_style_rank() -> String:
	return String(RANK_THRESHOLDS[clampi(_style_rank_idx, 0, RANK_THRESHOLDS.size() - 1)]["rank"])


func get_style_title() -> String:
	return String(RANK_THRESHOLDS[clampi(_style_rank_idx, 0, RANK_THRESHOLDS.size() - 1)]["title"])


func get_last_chain_callout() -> String:
	return _last_chain_callout


func get_active_popup_count() -> int:
	var n: int = 0
	for p in _popups:
		if bool(p["active"]):
			n += 1
	return n


func get_active_status_banner_count() -> int:
	## Named combat events on screen: the feedback slot holds one at most.
	return 1 if _slot_kind() != SLOT_NONE else 0


func get_callout_state() -> Dictionary:
	return {"active": _callout_active, "text": _callout_text, "value": _callout_value, "queued": _callout_queue.size()}


func is_counter_banner_active() -> bool:
	return _counter_timer > 0.0


func reset_combat_state() -> void:
	_combo_hits = 0
	_style_score = 0.0
	_style_rank_idx = 0
	_max_rank_idx_this_combo = 0
	_combo_decay_timer = 0.0
	_last_chain_callout = ""
	_counter_timer = 0.0
	_prompt_timer = 0.0
	_victory_timer = 0.0
	_tag_in_timer = 0.0
	_callout_active = false
	_callout_queue.clear()
	for p in _popups:
		p["active"] = false
	queue_redraw()


func push_side_event_feed(title: String, _channel: String = "Kinetic", value_text: String = "") -> void:
	## World and quest events do not draw here. The Play HUD owns the one ticker; this forwards to it.
	var clean_title: String = title.strip_edges().to_upper()
	if clean_title.is_empty():
		return
	var clean_val: String = value_text.strip_edges().to_upper()
	if clean_val.contains("SPLAT"):
		clean_val = "READY"
	side_event_pushed.emit(clean_title, clean_val)


static func get_world_marker_tier(dist_m: float) -> String:
	## The spec's three tiers by distance: "near", "mid", "far", then "hidden".
	match DS.tag_tier_for(dist_m):
		DS.TagTier.NEAR:
			return "near"
		DS.TagTier.MID:
			return "mid"
		DS.TagTier.FAR:
			return "far"
	return "hidden"


func set_world_label_targets(targets: Array[Dictionary], observer_pos: Vector3) -> void:
	## World anchors for trainers, portals and curiosity props. Read only: the array is not copied.
	_world_label_targets = targets
	_world_label_observer_pos = observer_pos
	queue_redraw()


func clear_world_label_targets() -> void:
	if _world_label_targets.is_empty():
		return
	_world_label_targets = []
	queue_redraw()


func set_combatant_markers(markers: Array[Dictionary], observer_pos: Vector3 = Vector3.ZERO) -> void:
	## Live allies, enemies and wild Scanmon. Read only: the array is not copied.
	_combatant_markers = markers
	_combatant_observer_pos = observer_pos
	queue_redraw()


func clear_combatant_markers() -> void:
	if _combatant_markers.is_empty():
		return
	_combatant_markers = []
	queue_redraw()


func set_hud_keepout_rects(rects: Array[Rect2]) -> void:
	## HUD zone rects no world marker may touch. A marker anchored under one is dropped.
	_hud_keepout_rects = rects
	queue_redraw()


func set_tracked_waypoint(wp: Dictionary, observer_pos: Vector3 = Vector3.ZERO) -> void:
	## Marks the tracked objective in the world (`{id, title, mode_kind, world_pos, active}`).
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
	## Sets the one world interact cue on a nearby trainer, prop, peer or portal.
	var new_id := String(target_dict.get("id", target_dict.get("title", "")))
	if new_id.is_empty():
		clear_interact_focus_target()
		return
	_interact_focus_target = target_dict.duplicate(true)
	_interact_focus_target["id"] = new_id
	queue_redraw()


func clear_interact_focus_target() -> void:
	if _interact_focus_target.is_empty():
		return
	_interact_focus_target.clear()
	queue_redraw()


func get_interact_focus_target() -> Dictionary:
	return _interact_focus_target.duplicate(true)


func get_interact_cue_count(vp_sz_override: Vector2 = Vector2.ZERO) -> int:
	## How many world interact cues are on screen right now: one at most, zero when the target
	## is off screen, a fight is on or touch controls carry the prompt.
	if _interact_focus_target.is_empty():
		return 0
	return 1 if bool(_compute_interact_cue(_resolve_vp(vp_sz_override))["visible"]) else 0


func get_world_marker_layouts(vp_sz_override: Vector2 = Vector2.ZERO) -> Array[Dictionary]:
	## The markers that would be drawn right now, after LOD, caps and keep-outs.
	return _layout_world_markers(_resolve_vp(vp_sz_override))


func get_world_marker_audit(vp_sz_override: Vector2 = Vector2.ZERO) -> Dictionary:
	var lays := _layout_world_markers(_resolve_vp(vp_sz_override))
	var near_n: int = 0
	var mid_n: int = 0
	for lay in lays:
		if String(lay["tier"]) == "near":
			near_n += 1
		elif String(lay["tier"]) == "mid":
			mid_n += 1
	return {
		"candidates": _marker_candidate_count,
		"total": lays.size(),
		"near": near_n,
		"mid": mid_n,
		"far": lays.size() - near_n - mid_n,
		"cap_near": DS.TAG_CAP_NEAR,
		"cap_mid": DS.TAG_CAP_MID,
		"cap_far": DS.TAG_CAP_FAR,
	}


func get_zone_rects(vp_sz_override: Vector2 = Vector2.ZERO) -> Dictionary:
	## The feedback slot sits over the dock (bottom-center). Everything else is in the world field.
	var vp_sz: Vector2 = _resolve_vp(vp_sz_override)
	var world: Array = []
	for lay in _layout_world_markers(vp_sz):
		world.append(lay["rect"] as Rect2)
	if not _interact_focus_target.is_empty():
		var cue: Dictionary = _compute_interact_cue(vp_sz)
		if bool(cue["visible"]):
			world.append(cue["rect"] as Rect2)
	if bool(_tracked_waypoint.get("active", false)):
		var obj: Dictionary = _compute_objective_marker(vp_sz)
		if bool(obj["visible"]):
			world.append(obj["rect"] as Rect2)
	for lay in _layout_numbers(vp_sz):
		world.append(lay["rect"] as Rect2)
	var bottom_center: Array = []
	var kind: int = _slot_kind()
	if kind != SLOT_NONE:
		bottom_center.append(_slot_rect(vp_sz, kind))
	return {"top_left": [], "top_center": [], "bottom_left": [], "bottom_center": bottom_center, "bottom_right": [], "world": world}


func _resolve_vp(vp_sz_override: Vector2) -> Vector2:
	if vp_sz_override.x >= 32.0 and vp_sz_override.y >= 32.0:
		return vp_sz_override
	return size if (size.x >= 32.0 and size.y >= 32.0) else Vector2(1280.0, 800.0)


# =============================================================================
# Step
# =============================================================================

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	step_overlay(delta)


func step_overlay(delta: float) -> void:
	## One visual update step (also called directly by headless tests).
	_elapsed += delta
	if is_inside_tree():
		var vp_sz := get_viewport_rect().size
		if vp_sz.x > 10.0 and vp_sz.y > 10.0 and size.distance_squared_to(vp_sz) > 1.0:
			position = Vector2.ZERO
			size = vp_sz

	var any_active: bool = false

	for p in _popups:
		if not bool(p["active"]):
			continue
		p["age"] = float(p["age"]) + delta
		if float(p["age"]) >= maxf(float(p["duration"]), 0.1):
			p["active"] = false
			continue
		any_active = true

	if not _world_label_targets.is_empty() or not _combatant_markers.is_empty() or bool(_tracked_waypoint.get("active", false)):
		any_active = true

	if _combo_decay_timer > 0.0:
		_combo_decay_timer = maxf(0.0, _combo_decay_timer - delta)
		if _combo_decay_timer <= 0.0:
			var prev_hits: int = _combo_hits
			var max_rank_str: String = String(RANK_THRESHOLDS[clampi(_max_rank_idx_this_combo, 0, RANK_THRESHOLDS.size() - 1)]["rank"])
			_combo_hits = 0
			_style_score = 0.0
			_style_rank_idx = 0
			_max_rank_idx_this_combo = 0
			if prev_hits > 0:
				combo_expired.emit(prev_hits, max_rank_str)

	if _callout_active:
		_callout_age += delta
		var done: bool = _callout_age >= CALLOUT_LIFE_S or (_callout_age >= CALLOUT_MIN_SHOW_S and not _callout_queue.is_empty())
		if done:
			if _callout_queue.is_empty():
				_callout_active = false
			else:
				var nxt: Dictionary = _callout_queue.pop_front()
				_callout_text = String(nxt["text"])
				_callout_value = String(nxt["value"])
				_callout_tone = int(nxt["tone"])
				_callout_age = 0.0
		any_active = true
	if _prompt_timer > 0.0:
		_prompt_timer = maxf(0.0, _prompt_timer - delta)
		any_active = true
	if _counter_timer > 0.0:
		_counter_timer = maxf(0.0, _counter_timer - delta)
		any_active = true
	if _victory_timer > 0.0:
		_victory_timer = maxf(0.0, _victory_timer - delta)
		any_active = true
	if _tag_in_timer > 0.0:
		_tag_in_timer = maxf(0.0, _tag_in_timer - delta)
		any_active = true

	if _lock_on_target != null:
		if not is_instance_valid(_lock_on_target):
			_lock_on_target = null
		else:
			if _lock_on_acquire_t > 0.0:
				_lock_on_acquire_t = maxf(0.0, _lock_on_acquire_t - delta)
			any_active = true

	if not _interact_focus_target.is_empty():
		any_active = true

	if any_active or _was_drawing_anything:
		_was_drawing_anything = any_active
		queue_redraw()


# =============================================================================
# Drawing
# =============================================================================

func _draw() -> void:
	var vp_sz: Vector2 = size
	if vp_sz.x < 32.0 or vp_sz.y < 32.0:
		return
	_marker_rects.clear()
	if not _world_label_targets.is_empty() or not _combatant_markers.is_empty():
		_draw_world_markers(vp_sz)
	if bool(_tracked_waypoint.get("active", false)):
		_draw_objective_marker(vp_sz)
	if _lock_on_target != null and is_instance_valid(_lock_on_target):
		_draw_lock_on_reticle(vp_sz)
	if not _interact_focus_target.is_empty():
		_draw_interact_cue(vp_sz)
	_draw_numbers(vp_sz)
	_draw_feedback_slot(vp_sz)


# --- The one feedback slot ---------------------------------------------------

func _slot_kind() -> int:
	if _victory_timer > 0.0:
		return SLOT_RESULT
	if _counter_timer > 0.0:
		return SLOT_COUNTER
	if _prompt_timer > 0.0:
		return SLOT_PROMPT
	if _callout_active:
		return SLOT_CALLOUT
	return SLOT_NONE


func _slot_text(kind: int) -> String:
	match kind:
		SLOT_RESULT:
			return _victory_title
		SLOT_COUNTER:
			return "PERFECT DODGE · COUNTER"
		SLOT_PROMPT:
			return _prompt_text
		SLOT_CALLOUT:
			return _callout_text
	return ""


func _slot_key(kind: int) -> String:
	if _touch_mode:
		return ""
	if kind == SLOT_COUNTER:
		return "J"
	return _prompt_key if kind == SLOT_PROMPT else ""


func _slot_rect(vp_sz: Vector2, kind: int) -> Rect2:
	## Centered over the dock, clear of the stamina gauge that sits between them.
	var bottom: float = vp_sz.y - float(DS.MARGIN) - DS.DOCK_TILE.y - SLOT_DOCK_GAP
	if kind == SLOT_RESULT:
		return Rect2(roundf((vp_sz.x - RESULT_SIZE.x) * 0.5), bottom - RESULT_SIZE.y, RESULT_SIZE.x, RESULT_SIZE.y)
	var w: float = 24.0 + DS.text_size(_slot_text(kind), DS.Type.LABEL).x
	var key: String = _slot_key(kind)
	if not key.is_empty():
		w += DS.keycap_size(key).x + 8.0
	elif kind == SLOT_CALLOUT:
		w += 14.0
	if kind == SLOT_CALLOUT and not _callout_value.is_empty():
		w += DS.text_size(_callout_value, DS.Type.NUM).x + 12.0
	w = minf(SLOT_MAX_W, ScanmonHUD.snap4(w))
	return Rect2(roundf((vp_sz.x - w) * 0.5), bottom - SLOT_H, w, SLOT_H)


func _draw_feedback_slot(vp_sz: Vector2) -> void:
	var kind: int = _slot_kind()
	if kind == SLOT_NONE:
		return
	var r: Rect2 = _slot_rect(vp_sz, kind)
	DS.draw_plate(self, r)
	if kind == SLOT_RESULT:
		var tile := Rect2(r.position.x + 8.0, r.position.y + 8.0, 32.0, 32.0)
		DS.draw_plate(self, tile, DS.SEM_ALLY, DS.CLEAR)
		DS.draw_glyph(self, "check", tile, DS.INK_ON_SIGNAL, 2.0)
		var rank_w: float = DS.text_size(_victory_rank, DS.Type.NUM_LG).x
		var x0: float = tile.end.x + 12.0
		var text_w: float = r.end.x - 12.0 - rank_w - 12.0 - x0
		DS.draw_text(self, Rect2(r.end.x - 12.0 - rank_w, r.position.y, rank_w + 2.0, r.size.y), _victory_rank, DS.Type.NUM_LG, DS.INK)
		if _victory_subtitle.is_empty():
			DS.draw_text(self, Rect2(x0, r.position.y, text_w, r.size.y), _fit(_victory_title, DS.Type.LABEL, text_w), DS.Type.LABEL, DS.INK)
		else:
			DS.draw_text(self, Rect2(x0, r.position.y + 6.0, text_w, 18.0), _fit(_victory_title, DS.Type.LABEL, text_w), DS.Type.LABEL, DS.INK)
			DS.draw_text(self, Rect2(x0, r.position.y + 24.0, text_w, 18.0), _fit(_victory_subtitle, DS.Type.CAPTION, text_w), DS.Type.CAPTION, DS.INK_2)
		return

	var x: float = r.position.x + 12.0
	var key: String = _slot_key(kind)
	if not key.is_empty():
		var key_sz: Vector2 = DS.keycap_size(key)
		DS.draw_keycap(self, Rect2(x, r.position.y + (r.size.y - key_sz.y) * 0.5, key_sz.x, key_sz.y), key, DS.Tone.SIGNAL)
		x += key_sz.x + 8.0
	elif kind == SLOT_CALLOUT:
		DS.draw_pip(self, Vector2(x + 3.0, r.get_center().y), 6.0, DS.tone_color(_callout_tone))
		x += 14.0
	var right: float = r.end.x - 12.0
	if kind == SLOT_CALLOUT and not _callout_value.is_empty():
		var vw: float = DS.text_size(_callout_value, DS.Type.NUM).x
		DS.draw_text(self, Rect2(right - vw, r.position.y, vw + 2.0, r.size.y), _callout_value, DS.Type.NUM, DS.INK_2, HORIZONTAL_ALIGNMENT_RIGHT)
		right -= vw + 12.0
	var line: String = _slot_text(kind)
	DS.draw_text(self, Rect2(x, r.position.y, right - x + 2.0, r.size.y), _fit(line, DS.Type.LABEL, right - x), DS.Type.LABEL, DS.INK)
	# A timed slot drains a 3 px sweep along its bottom edge.
	var sweep := Rect2(r.position.x + 1.0, r.end.y - 4.0, r.size.x - 2.0, 3.0)
	if kind == SLOT_COUNTER:
		DS.draw_bar(self, sweep, _counter_timer / maxf(_counter_max, 0.1), DS.SIGNAL)
	elif kind == SLOT_PROMPT:
		DS.draw_bar(self, sweep, _prompt_timer / maxf(_prompt_max, 0.1), DS.tone_color(_prompt_tone))


# --- Damage numbers ----------------------------------------------------------

func _layout_numbers(vp_sz: Vector2) -> Array[Dictionary]:
	## Each live number as a plate rect: above its hit, rising, clear of the HUD, of the markers
	## drawn this frame and of each other.
	var out: Array[Dictionary] = []
	var max_bottom: float = vp_sz.y - float(DS.MARGIN) - DS.DOCK_TILE.y - SLOT_DOCK_GAP - RESULT_SIZE.y - EDGE_PAD
	for p in _popups:
		if not bool(p["active"]):
			continue
		var proj := _project_world_to_screen(p["world_pos"] as Vector3, vp_sz)
		if not bool(proj["visible"]):
			continue
		var hit_pt: Vector2 = proj["pos"] as Vector2
		if hit_pt.x < -40.0 or hit_pt.x > vp_sz.x + 40.0 or hit_pt.y < -40.0 or hit_pt.y > vp_sz.y + 40.0:
			# A hit off screen shows no number: nothing gets parked at the screen edge.
			continue
		var big: bool = bool(p["big"])
		var role: int = DS.Type.NUM_LG if big else DS.Type.NUM
		var h: float = 28.0 if big else 20.0
		var w: float = ScanmonHUD.snap4(DS.text_size(String(p["text"]), role).x + 14.0)
		var t: float = clampf(float(p["age"]) / maxf(float(p["duration"]), 0.1), 0.0, 1.0)
		var rise: float = NUMBER_RISE_PX * (1.0 - (1.0 - t) * (1.0 - t))
		var c: Vector2 = hit_pt + (p["offset_xy"] as Vector2) - Vector2(0.0, rise)
		var r := Rect2(roundf(c.x - w * 0.5), roundf(c.y - h * 0.5), w, h)
		r.position.x = clampf(r.position.x, EDGE_PAD, maxf(EDGE_PAD, vp_sz.x - w - EDGE_PAD))
		r.position.y = clampf(r.position.y, NUMBER_MIN_Y, maxf(NUMBER_MIN_Y, max_bottom - h))
		r = _push_out_of_keepouts(r, vp_sz)
		if r.size.x <= 0.0:
			continue
		for _pass in range(4):
			var hit: bool = false
			for other in out:
				if r.intersects((other["rect"] as Rect2).grow(2.0)):
					r.position.y = (other["rect"] as Rect2).end.y + 4.0
					hit = true
			for mr in _marker_rects:
				if r.intersects(mr.grow(2.0)):
					r.position.y = mr.end.y + 4.0
					hit = true
			if not hit:
				break
		if r.end.y > max_bottom + h:
			continue
		out.append({"popup": p, "rect": r, "fade": 1.0 if t < 0.7 else clampf(1.0 - (t - 0.7) / 0.3, 0.0, 1.0)})
	return out


func _draw_numbers(vp_sz: Vector2) -> void:
	for lay in _layout_numbers(vp_sz):
		var p: Dictionary = lay["popup"]
		var r: Rect2 = lay["rect"] as Rect2
		var a: float = float(lay["fade"])
		var ink: Color = DS.SEM_DANGER_TEXT if bool(p["hurt"]) else DS.INK
		DS.draw_plate(self, r, DS.alpha(DS.PLATE, DS.PLATE.a * a), DS.alpha(DS.HAIRLINE, DS.HAIRLINE.a * a))
		DS.draw_text(self, r, String(p["text"]), DS.Type.NUM_LG if bool(p["big"]) else DS.Type.NUM, DS.alpha(ink, a), HORIZONTAL_ALIGNMENT_CENTER)


# --- Lock-on ------------------------------------------------------------------

func _draw_lock_on_reticle(vp_sz: Vector2) -> void:
	var target_world: Vector3 = _lock_on_target.global_position + Vector3(0.0, 0.78, 0.0)
	if _lock_on_target.has_method("get_lock_on_world_pos"):
		target_world = _lock_on_target.call("get_lock_on_world_pos")
	var proj := _project_world_to_screen(target_world, vp_sz)
	if not bool(proj["visible"]):
		return
	var pos: Vector2 = (proj["pos"] as Vector2).round()

	var lock_state: Dictionary = get_lock_on_state()
	var col: Color = DS.INK
	var tag: String = ""
	var key: String = ""
	if lock_state["telegraphing"]:
		col = DS.SEM_DANGER
		tag = "EVADE"
		key = "" if _touch_mode else "SHIFT"
	elif lock_state["staggered"]:
		col = DS.SEM_BREAK
		tag = "BREAK"

	# Four square corner brackets that close in as the lock lands.
	var snap: float = clampf(_lock_on_acquire_t / DS.T_BASE, 0.0, 1.0)
	var half: float = roundf(RETICLE_HALF * (1.0 + 0.6 * snap))
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := Vector2(pos.x + sx * half, pos.y + sy * half)
			var hx: float = corner.x if sx < 0.0 else corner.x - RETICLE_ARM
			var vy: float = corner.y if sy < 0.0 else corner.y - RETICLE_ARM
			draw_rect(Rect2(hx, corner.y - 1.0, RETICLE_ARM, 2.0), col, true)
			draw_rect(Rect2(corner.x - 1.0, vy, 2.0, RETICLE_ARM), col, true)
	DS.draw_pip(self, pos, 4.0, col)

	if tag.is_empty():
		return
	var key_sz: Vector2 = DS.keycap_size(key) if not key.is_empty() else Vector2.ZERO
	var tw: float = DS.text_size(tag, DS.Type.CAPTION).x
	var w: float = ScanmonHUD.snap4(16.0 + tw + (key_sz.x + 6.0 if key_sz.x > 0.0 else 0.0))
	var plate := Rect2(roundf(pos.x - w * 0.5), pos.y + half + 8.0, w, 24.0)
	plate = _push_out_of_keepouts(plate, vp_sz)
	if plate.size.x <= 0.0:
		return
	DS.draw_plate(self, plate)
	var x: float = plate.position.x + 8.0
	if key_sz.x > 0.0:
		DS.draw_keycap(self, Rect2(x, plate.position.y + 2.0, key_sz.x, key_sz.y), key)
		x += key_sz.x + 6.0
	DS.draw_text(self, Rect2(x, plate.position.y, tw + 2.0, plate.size.y), tag, DS.Type.CAPTION, col if col != DS.SEM_DANGER else DS.SEM_DANGER_TEXT)


# --- Keep-outs ----------------------------------------------------------------

func _push_out_of_keepouts(r: Rect2, vp_sz: Vector2) -> Rect2:
	## Slides a rect out of every HUD keep-out by the shortest move that stays on screen.
	## Returns an empty rect when no clear spot exists nearby.
	if _hud_keepout_rects.is_empty():
		return r
	var out: Rect2 = r
	for _pass in range(3):
		var moved: bool = false
		for ko_raw in _hud_keepout_rects:
			var ko: Rect2 = ko_raw.grow(KEEPOUT_PAD)
			if not out.intersects(ko):
				continue
			var best: Vector2 = Vector2.ZERO
			var best_len: float = INF
			for side in range(4):
				var push := Vector2.ZERO
				match side:
					0:
						push.x = ko.end.x - out.position.x
					1:
						push.x = ko.position.x - out.end.x
					2:
						push.y = ko.end.y - out.position.y
					3:
						push.y = ko.position.y - out.end.y
				var np: Vector2 = out.position + push
				if np.x < EDGE_PAD or np.y < EDGE_PAD or np.x + out.size.x > vp_sz.x - EDGE_PAD or np.y + out.size.y > vp_sz.y - EDGE_PAD:
					continue
				if push.length() < best_len:
					best_len = push.length()
					best = push
			if best_len == INF:
				return Rect2()
			out.position += best
			moved = true
		if not moved:
			return out
	for ko_raw in _hud_keepout_rects:
		if out.intersects(ko_raw.grow(KEEPOUT_PAD - 0.5)):
			return Rect2()
	return out


# --- Tracked objective ---------------------------------------------------------

func _compute_objective_marker(vp_sz: Vector2) -> Dictionary:
	## The one tracked-objective marker: on the target while it is on screen, else clamped to
	## the screen edge. The compass names the objective, so the marker carries the distance only.
	var wpos: Vector3 = _tracked_waypoint.get("world_pos", Vector3.ZERO) as Vector3
	var anchor_3d: Vector3 = wpos + Vector3(0.0, 2.25, 0.0)
	var cam := _resolve_active_camera()
	var obs: Vector3 = _waypoint_observer_pos
	if obs == Vector3.ZERO and cam != null:
		obs = cam.global_position
	var dist_m: float = Vector2(wpos.x - obs.x, wpos.z - obs.z).length()
	var dist_txt: String = ("%d m" % int(round(dist_m))) if dist_m >= 1.0 else "HERE"

	var margin_x: float = 56.0
	var margin_t: float = float(DS.MARGIN) + DS.BOSS_HEADER.y + 24.0
	var margin_b: float = float(DS.MARGIN) + DS.DOCK_TILE.y + 56.0
	var pt: Vector2 = vp_sz * 0.5
	var edge_dir: Vector2 = Vector2.ZERO
	if cam != null:
		if cam.is_position_behind(anchor_3d):
			# Behind the camera: mirror the direction so the edge marker still points the right way.
			var local_p: Vector3 = cam.global_transform.affine_inverse() * anchor_3d
			var dir2 := Vector2(local_p.x, -local_p.y)
			dir2 = Vector2(0.0, 1.0) if dir2.length_squared() < 0.001 else dir2.normalized()
			var half_box := Vector2((vp_sz.x - margin_x * 2.0) * 0.5, (vp_sz.y - margin_t - margin_b) * 0.5)
			var scale_t: float = minf(half_box.x / maxf(0.001, absf(dir2.x)), half_box.y / maxf(0.001, absf(dir2.y)))
			pt = Vector2(margin_x + half_box.x, margin_t + half_box.y) + dir2 * scale_t
			edge_dir = dir2
		else:
			var unp: Vector2 = cam.unproject_position(anchor_3d)
			pt = Vector2(clampf(unp.x, margin_x, vp_sz.x - margin_x), clampf(unp.y, margin_t, vp_sz.y - margin_b))
			if pt.distance_squared_to(unp) > 4.0:
				edge_dir = (unp - pt).normalized()

	var plate_w: float = ScanmonHUD.snap4(DS.text_size(dist_txt, DS.Type.NUM).x + 12.0)
	var block_w: float = maxf(20.0, plate_w)
	var block := Rect2(roundf(pt.x - block_w * 0.5), roundf(pt.y) - 10.0, block_w, 44.0)
	var clear: Rect2 = _push_out_of_keepouts(block, vp_sz)
	if clear.size.x <= 0.0:
		return {"visible": false}
	return {"visible": true, "rect": clear, "center": Vector2(clear.get_center().x, clear.position.y + 10.0), "distance": dist_txt, "edge_dir": edge_dir}


func _draw_objective_marker(vp_sz: Vector2) -> void:
	var obj: Dictionary = _compute_objective_marker(vp_sz)
	if not bool(obj["visible"]):
		return
	var center: Vector2 = obj["center"] as Vector2
	DS.draw_objective_marker(self, center, String(obj["distance"]))
	var dir: Vector2 = obj["edge_dir"] as Vector2
	if dir.length_squared() < 0.1:
		return
	# Off screen: one chevron on the side the objective lies.
	var glyph: String = "chevron_right"
	var off := Vector2(20.0, 0.0)
	if absf(dir.x) >= absf(dir.y):
		if dir.x < 0.0:
			glyph = "chevron_left"
			off = Vector2(-20.0, 0.0)
	elif dir.y < 0.0:
		glyph = "chevron_up"
		off = Vector2(0.0, -20.0)
	else:
		# The distance plate sits below the tile, so a downward chevron goes beside it.
		glyph = "chevron_down"
		off = Vector2(20.0, 0.0)
	var g := Rect2(center + off - Vector2(8.0, 8.0), Vector2(16.0, 16.0))
	DS.draw_plate(self, g, DS.PLATE, DS.CLEAR)
	DS.draw_glyph(self, glyph, g, DS.SIGNAL, 2.0)


# --- The one interact cue ------------------------------------------------------

func _compute_interact_cue(vp_sz: Vector2) -> Dictionary:
	## Geometry of the one world interact cue. Not visible during a fight, or while its target is
	## behind the camera, far off screen or boxed in by HUD zones. Touch play draws it without a key.
	if _combat_engaged:
		return {"visible": false}
	var wpos: Vector3 = _interact_focus_target.get("world_pos", Vector3.ZERO) as Vector3
	var h_m: float = float(_interact_focus_target.get("height_m", 1.55))
	var proj := _project_world_to_screen(wpos + Vector3(0.0, h_m + 0.34, 0.0), vp_sz)
	if not bool(proj["visible"]):
		return {"visible": false}
	var anchor: Vector2 = proj["pos"] as Vector2
	if anchor.x < -80.0 or anchor.x > vp_sz.x + 80.0 or anchor.y < -80.0 or anchor.y > vp_sz.y + 80.0:
		return {"visible": false}
	var key_s: String = String(_interact_focus_target.get("action_key", "F")).strip_edges().to_upper()
	if key_s.is_empty():
		key_s = "F"
	var raw_title: String = String(_interact_focus_target.get("title", "Interact")).strip_edges()
	if _touch_mode:
		# No key, and the verb lives on the touch layer's button: the plate names the target.
		key_s = ""
		raw_title = raw_title.split(" · ")[-1].strip_edges()
	var title_s: String = _fit(_sentence(raw_title), DS.Type.LABEL, CUE_LABEL_MAX_W)
	var sz: Vector2 = DS.interact_chip_size(key_s, title_s)
	if key_s.is_empty():
		# No keycap: the verb plate alone.
		sz.x -= DS.keycap_size("", float(DS.INTERACT_H)).x + 2.0
	var r := Rect2(roundf(anchor.x - sz.x * 0.5), roundf(anchor.y - sz.y - 10.0), sz.x, sz.y)
	r.position.x = clampf(r.position.x, EDGE_PAD, maxf(EDGE_PAD, vp_sz.x - sz.x - EDGE_PAD))
	r.position.y = clampf(r.position.y, EDGE_PAD, maxf(EDGE_PAD, vp_sz.y - sz.y - EDGE_PAD))
	r = _push_out_of_keepouts(r, vp_sz)
	if r.size.x <= 0.0:
		return {"visible": false}
	return {"visible": true, "rect": r, "anchor": anchor, "key": key_s, "title": title_s}


func _draw_interact_cue(vp_sz: Vector2) -> void:
	var cue: Dictionary = _compute_interact_cue(vp_sz)
	if not bool(cue["visible"]):
		return
	var r: Rect2 = cue["rect"] as Rect2
	if String(cue["key"]).is_empty():
		DS.draw_plate(self, r)
		DS.draw_text(self, r.grow_individual(-10.0, 0.0, -8.0, 0.0), String(cue["title"]), DS.Type.LABEL, DS.INK)
	else:
		DS.draw_interact_chip(self, r, String(cue["key"]), String(cue["title"]))
	_marker_rects.append(r)


# =============================================================================
# World markers: one nametag component for allies, enemies, wild Scanmon, trainers, portals and
# props. Three tiers by distance, hard caps per tier, nearest first, nothing under a HUD zone.
# =============================================================================

static func _sentence(text: String) -> String:
	## Labels are sentence case in the system; world data still hands over capitals.
	return text.capitalize() if text == text.to_upper() else text


func _fit(text: String, role: int, max_w: float) -> String:
	## Fits a marker name by whole words (a name is never cut mid-word), with a small cache so
	## names are measured once, not every frame. One over-long word still ends in an ellipsis.
	var key: String = "%d|%d|%s" % [role, int(max_w), text]
	if _fit_cache.has(key):
		return String(_fit_cache[key])
	if _fit_cache.size() > 160:
		_fit_cache.clear()
	var fitted: String = ScanmonHUD.fit_text(text, role, max_w)
	if fitted != text:
		var words: PackedStringArray = text.split(" ", false)
		while words.size() > 1:
			words.remove_at(words.size() - 1)
			var shorter: String = " ".join(words).trim_suffix(" ·").strip_edges()
			if not shorter.is_empty() and ScanmonHUD.fit_text(shorter, role, max_w) == shorter:
				fitted = shorter
				break
	_fit_cache[key] = fitted
	return fitted


static func _marker_before(a: Dictionary, b: Dictionary) -> bool:
	## The locked target first, then hostiles, then nearest wins.
	if bool(a["locked"]) != bool(b["locked"]):
		return bool(a["locked"])
	var a_enemy: bool = String(a["kind"]) == "enemy"
	if a_enemy != (String(b["kind"]) == "enemy"):
		return a_enemy
	return float(a["dist"]) < float(b["dist"])


func _is_focus_match(rid: String, title_l: String, wpos: Vector3, focus_id: String, focus_name: String, focus_wpos: Vector3) -> bool:
	## True when a marker belongs to the target that already carries the interact cue.
	if not focus_id.is_empty() and not rid.is_empty() and (rid == focus_id or rid.ends_with("_" + focus_id)):
		return true
	if wpos != Vector3.ZERO and focus_wpos != Vector3.ZERO and Vector2(wpos.x - focus_wpos.x, wpos.z - focus_wpos.z).length() < 1.5:
		return true
	return focus_name.length() >= 3 and title_l.split("·")[0].strip_edges() == focus_name


static func marker_anchor_world(raw: Dictionary) -> Vector3:
	## World point a combatant tag hangs from: the measured top of the body plus a small gap.
	## Without a measured height the given point is used as it is.
	var wpos: Vector3 = raw.get("world_pos", Vector3.ZERO) as Vector3
	var body_h: float = float(raw.get("height_m", 0.0))
	if body_h > 0.0:
		wpos.y += body_h + TAG_ANCHOR_GAP_M
	return wpos


func _marker_anchor(raw: Dictionary, wpos: Vector3, vp_sz: Vector2) -> Vector2:
	## Screen anchor of a marker, or Vector2.INF when it is behind the camera, off screen or under the HUD.
	var pt: Vector2
	if raw.has("screen_pos_override"):
		pt = raw["screen_pos_override"] as Vector2
	else:
		var proj := _project_world_to_screen(wpos, vp_sz)
		if not bool(proj["visible"]):
			return Vector2.INF
		pt = proj["pos"] as Vector2
	if pt.x < 12.0 or pt.x > vp_sz.x - 12.0 or pt.y < 24.0 or pt.y > vp_sz.y - 12.0:
		return Vector2.INF
	for ko in _hud_keepout_rects:
		if ko.has_point(pt):
			return Vector2.INF
	return pt


func _collect_marker_candidates(vp_sz: Vector2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cam := _resolve_active_camera()
	var has_focus: bool = not _interact_focus_target.is_empty() and not _combat_engaged
	var focus_id: String = String(_interact_focus_target.get("id", "")).to_lower()
	var focus_name: String = String(_interact_focus_target.get("title", "")).to_lower().split("·")[-1].strip_edges()
	var focus_wpos: Vector3 = _interact_focus_target.get("world_pos", Vector3.ZERO) as Vector3
	var lock_pos: Vector3 = Vector3.ZERO
	var has_lock: bool = _lock_on_target != null and is_instance_valid(_lock_on_target)
	if has_lock:
		lock_pos = _lock_on_target.global_position

	# Trainers, portals and curiosity props.
	var obs: Vector3 = _world_label_observer_pos
	if cam != null and obs == Vector3.ZERO:
		obs = cam.global_position
	for raw in _world_label_targets:
		var wpos: Vector3 = raw.get("world_pos", Vector3.ZERO) as Vector3
		var rid: String = String(raw.get("id", ""))
		var title_s: String = String(raw.get("title", "")).strip_edges()
		if has_focus and _is_focus_match(rid.to_lower(), title_s.to_lower(), wpos, focus_id, focus_name, focus_wpos):
			continue
		var dist: float = float(raw["distance_m"]) if raw.has("distance_m") else obs.distance_to(wpos)
		if dist > float(raw.get("max_dist_m", DS.TAG_RANGE_FAR)):
			continue
		var tier: int = DS.tag_tier_for(dist)
		if tier < 0:
			continue
		var anchor: Vector2 = _marker_anchor(raw, wpos, vp_sz)
		if anchor == Vector2.INF:
			continue
		var kind: String = String(raw.get("kind", ""))
		if kind.is_empty():
			if rid == "city_splat_portal" or title_s.to_upper().begins_with("3D PORTAL"):
				kind = "portal"
			elif rid.begins_with("curiosity"):
				kind = "prop"
			else:
				kind = "trainer"
		var name_s: String = title_s
		var short_s: String = title_s
		var w_faction: int = DS.Faction.NEUTRAL
		var done: bool = false
		if kind == "portal":
			var place: String = title_s.to_upper().trim_prefix("3D PORTAL -> ").split(" · ")[0].strip_edges()
			name_s = "%s portal" % place.capitalize()
			short_s = name_s
		elif kind == "trainer":
			# Trainer descriptors (owner: lane focus): name, species, state. The near tag reads
			# "Name · Species", the mid tag the name alone. Ally and duel opponent take their
			# faction pip; a beaten trainer shows a check in ink.
			var parts: PackedStringArray = title_s.split(" · ")
			var t_species: String = String(raw.get("species", parts[1] if parts.size() > 1 else "")).strip_edges()
			short_s = _sentence(String(raw.get("name", parts[0])).strip_edges())
			name_s = short_s if t_species.is_empty() else "%s · %s" % [short_s, _sentence(t_species)]
			match String(raw.get("state", "idle")):
				"ally":
					w_faction = DS.Faction.ALLY
				"dueling":
					w_faction = DS.Faction.ENEMY
				"defeated":
					done = true
		out.append({
			"id": rid, "kind": kind, "tier": tier, "dist": dist, "anchor": anchor,
			"name": name_s, "short": short_s, "faction": w_faction, "done": done,
			"fighter": false, "hp_ratio": -1.0, "staggered": false, "locked": false,
		})

	# Allies, enemies and wild Scanmon.
	var c_obs: Vector3 = _combatant_observer_pos
	if cam != null and c_obs == Vector3.ZERO:
		c_obs = cam.global_position
	for raw in _combatant_markers:
		var wpos: Vector3 = marker_anchor_world(raw)
		var rid: String = String(raw.get("id", ""))
		var name_s: String = String(raw.get("name", "Scanmon")).strip_edges()
		if has_focus and _is_focus_match(rid.to_lower(), name_s.to_lower(), Vector3.ZERO, focus_id, focus_name, Vector3.ZERO):
			continue
		var dist: float = 8.0
		if raw.has("distance_m"):
			dist = float(raw["distance_m"])
		elif c_obs != Vector3.ZERO:
			dist = c_obs.distance_to(wpos)
		var locked: bool = has_lock and Vector2(wpos.x - lock_pos.x, wpos.z - lock_pos.z).length() < 1.5
		var tier: int = DS.tag_tier_for(dist, locked)
		if tier < 0:
			continue
		var anchor: Vector2 = _marker_anchor(raw, wpos, vp_sz)
		if anchor == Vector2.INF:
			continue
		var faction_s: String = String(raw.get("faction", "ally")).to_lower()
		var kind: String = "ally"
		var faction: int = DS.Faction.ALLY
		if faction_s == "enemy" or (faction_s == "wild" and bool(raw.get("hostile", false))):
			kind = "enemy"
			faction = DS.Faction.ENEMY
		elif faction_s == "wild":
			kind = "wild"
			faction = DS.Faction.NEUTRAL
		out.append({
			"id": rid, "kind": kind, "tier": tier, "dist": dist, "anchor": anchor,
			"name": name_s, "short": name_s, "faction": faction, "done": false,
			"fighter": true, "hp_ratio": clampf(float(raw.get("hp_ratio", 1.0)), 0.0, 1.0),
			"staggered": bool(raw.get("staggered", false)), "locked": locked,
		})
		if _combat_engaged and kind == "enemy":
			out[out.size() - 1]["body"] = _enemy_body_rect(raw, wpos, anchor, vp_sz)
	return out


func _enemy_body_rect(raw: Dictionary, wpos: Vector3, anchor: Vector2, vp_sz: Vector2) -> Rect2:
	## Screen box of an enemy's body, hung under its tag anchor. In a fight it is a keep-out
	## for every tag that is not an enemy's, so the enemy reads first.
	var h_px: float = ENEMY_BODY_MIN_PX
	if raw.has("screen_pos_override"):
		h_px = float(raw.get("screen_body_h", ENEMY_BODY_MIN_PX))
	else:
		var h_m: float = float(raw.get("height_m", 0.0))
		h_m = h_m + TAG_ANCHOR_GAP_M if h_m > 0.0 else ENEMY_BODY_FALLBACK_M
		var feet := _project_world_to_screen(wpos - Vector3(0.0, h_m, 0.0), vp_sz)
		if bool(feet["visible"]):
			h_px = maxf(ENEMY_BODY_MIN_PX, (feet["pos"] as Vector2).y - anchor.y)
	var w_px: float = maxf(ENEMY_BODY_MIN_PX, h_px * 1.25)
	return Rect2(anchor.x - w_px * 0.5, anchor.y, w_px, h_px)


func _place_text_marker(c: Dictionary, tier: int, vp_sz: Vector2, placed: Array[Rect2], skip_from: int = 0, skip_to: int = 0) -> Rect2:
	## Finds a clear spot for a text marker above its anchor. Empty rect when there is none.
	## Sets c["label"] to the text that fits the tier's plate.
	var anchor: Vector2 = c["anchor"] as Vector2
	var label: String
	if tier == DS.TagTier.NEAR:
		label = _fit(String(c["name"]), DS.Type.LABEL, NAME_MAX_W_NEAR)
	else:
		label = _fit(String(c["short"]).to_upper(), DS.Type.CAPTION, NAME_MAX_W_MID)
	var sz: Vector2 = DS.nametag_size(tier, label, bool(c["fighter"]))
	# One row of lift at most: a tag pushed further reads as another body's tag, so it
	# falls back to a shorter tier or a pip on its own anchor instead.
	for step in range(2):
		var r := Rect2(roundf(anchor.x - sz.x * 0.5), roundf(anchor.y - sz.y - 8.0 - float(step) * (sz.y + MARKER_PAD)), sz.x, sz.y)
		r.position.x = clampf(r.position.x, EDGE_PAD, maxf(EDGE_PAD, vp_sz.x - sz.x - EDGE_PAD))
		if r.position.y < EDGE_PAD:
			break
		r = _push_out_of_keepouts(r, vp_sz)
		if r.size.x <= 0.0:
			continue
		# A plate that slid sideways must still sit over its anchor.
		if anchor.x < r.position.x - 4.0 or anchor.x > r.end.x + 4.0:
			continue
		if not _hits_any(r, placed, MARKER_PAD, skip_from, skip_to):
			c["label"] = label
			return r
	return Rect2()


func _hits_any(r: Rect2, placed: Array[Rect2], pad: float, skip_from: int, skip_to: int) -> bool:
	## True when r touches a placed rect. Indexes skip_from up to skip_to (the enemy bodies) are
	## left out for an enemy's own tag.
	for i in range(placed.size()):
		if i >= skip_from and i < skip_to:
			continue
		if r.intersects(placed[i].grow(pad)):
			return true
	return false


func _layout_world_markers(vp_sz: Vector2) -> Array[Dictionary]:
	## LOD, then caps, then placement. Nearest first; a marker that finds its tier full or its
	## spot taken drops one tier at a time and finally is not drawn.
	var cands: Array[Dictionary] = _collect_marker_candidates(vp_sz)
	_marker_candidate_count = cands.size()
	if cands.size() > 1:
		cands.sort_custom(_marker_before)
	var placed: Array[Dictionary] = []
	var rects: Array[Rect2] = []
	# The slot and the cue are obstacles too.
	var slot_kind: int = _slot_kind()
	if slot_kind != SLOT_NONE:
		rects.append(_slot_rect(vp_sz, slot_kind))
	if not _interact_focus_target.is_empty():
		var cue: Dictionary = _compute_interact_cue(vp_sz)
		if bool(cue["visible"]):
			rects.append(cue["rect"] as Rect2)
	# So are 3D Lumi, the active weakpoint and the lock-on reticle.
	_append_world_keepouts(rects, vp_sz)
	# In a fight every enemy body is one too, for every tag that is not an enemy's.
	var body_from: int = rects.size()
	if _combat_engaged:
		for c in cands:
			if c.has("body"):
				rects.append(c["body"] as Rect2)
	var body_to: int = rects.size()
	var near_n: int = 0
	var mid_n: int = 0
	var far_n: int = 0
	for c in cands:
		var want: int = int(c["tier"])
		var kind_s: String = String(c["kind"])
		if _combat_engaged and ((want == DS.TagTier.MID and kind_s == "ally") or kind_s == "trainer"):
			# In a fight the enemy reads first: allies past the near range and every trainer drop to pips.
			want = DS.TagTier.FAR
		var sk_from: int = body_from if kind_s == "enemy" else 0
		var sk_to: int = body_to if kind_s == "enemy" else 0
		var r := Rect2()
		var got: int = -1
		if want == DS.TagTier.NEAR and near_n < DS.TAG_CAP_NEAR:
			r = _place_text_marker(c, DS.TagTier.NEAR, vp_sz, rects, sk_from, sk_to)
			if r.size.x > 0.0:
				got = DS.TagTier.NEAR
				near_n += 1
		if got < 0 and want <= DS.TagTier.MID and mid_n < DS.TAG_CAP_MID:
			r = _place_text_marker(c, DS.TagTier.MID, vp_sz, rects, sk_from, sk_to)
			if r.size.x > 0.0:
				got = DS.TagTier.MID
				mid_n += 1
		if got < 0 and far_n < DS.TAG_CAP_FAR:
			var anchor: Vector2 = c["anchor"] as Vector2
			var pip: float = float(DS.TAG_PIP)
			r = Rect2(roundf(anchor.x - pip * 0.5), roundf(anchor.y - pip - 6.0), pip, pip)
			var blocked: bool = r.position.y < EDGE_PAD or _hits_any(r, rects, 2.0, sk_from, sk_to)
			for ko in _hud_keepout_rects:
				if r.intersects(ko.grow(KEEPOUT_PAD)):
					blocked = true
					break
			if not blocked:
				got = DS.TagTier.FAR
				far_n += 1
				c["label"] = ""
		if got < 0:
			continue
		rects.append(r)
		c["tier_id"] = got
		c["tier"] = "near" if got == DS.TagTier.NEAR else ("mid" if got == DS.TagTier.MID else "far")
		c["rect"] = r
		placed.append(c)
	return placed


func _draw_world_markers(vp_sz: Vector2) -> void:
	for m in _layout_world_markers(vp_sz):
		var r: Rect2 = m["rect"] as Rect2
		var tier_id: int = int(m["tier_id"])
		DS.draw_nametag(self, r, tier_id, String(m["label"]), int(m["faction"]), float(m["hp_ratio"]))
		if bool(m["done"]) and tier_id != DS.TagTier.FAR:
			# A beaten trainer: the pip gives way to a check, in ink.
			var pip_c := Vector2(r.position.x + 12.0, r.position.y + 12.0) if tier_id == DS.TagTier.NEAR else Vector2(r.position.x + 10.0, r.position.y + r.size.y * 0.5)
			DS.draw_pip(self, pip_c, 10.0, DS.alpha(DS.PLATE, 1.0))
			DS.draw_glyph(self, "check", Rect2(pip_c - Vector2(7.0, 7.0), Vector2(14.0, 14.0)), DS.INK, 1.5)
		_marker_rects.append(r)


# =============================================================================
# Internal helpers
# =============================================================================

func _recompute_style_rank() -> void:
	var new_idx: int = 0
	for i in range(RANK_THRESHOLDS.size()):
		var row: Dictionary = RANK_THRESHOLDS[i]
		if _style_score >= float(row["min_score"]):
			new_idx = i
	if new_idx != _style_rank_idx:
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
	return {"visible": true, "pos": cam.unproject_position(world_pos)}
