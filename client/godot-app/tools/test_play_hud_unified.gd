extends SceneTree
## Unified Play HUD structural suite (lane hud).
##
## Verifies the zone law, the top-center arbiter, the single boss header, the one tile
## dock family, the dock to companion gap, world marker LOD and caps, the [F] dedupe and
## the single Play HUD visibility call.
##
## Run via:
##   /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_play_hud_unified.gd

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const HUDCls = preload("res://ui/hud.gd")
const CombatOverlayCls = preload("res://ui/combat_feedback_overlay.gd")
const CoopBossCls = preload("res://combat/coop_boss_controller.gd")
const DS = preload("res://ui/design_system.gd")

const RESOLUTIONS: Array[Vector2] = [Vector2(1280.0, 800.0), Vector2(1720.0, 720.0)]
const ZONE_KEYS: Array[String] = ["top_left", "top_center", "bottom_left", "bottom_center", "bottom_right", "world"]
const LONG_PROMPT: String = "Soho rain boosts Electric chains across the whole plaza tonight, so line up your squad."

var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []
var _stage: int = 0
var _settle_frames: int = 3
var _t0_us: int = 0
var _main_orphans_before: int = -1


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		push_error("[FAIL] " + msg)


func _process(_delta: float) -> bool:
	if _stage == 0:
		_stage = 1
		_run_all()
	elif _stage == 1:
		# Freed overlays release their queued children on the next frames; count orphans after that.
		_settle_frames -= 1
		if _settle_frames <= 0:
			_stage = 2
			_finish()
	return _stage >= 2


func _run_all() -> void:
	_t0_us = Time.get_ticks_usec()
	print("=================================================================")
	print("Unified Play HUD Structural Suite")
	print("=================================================================")

	_test_standalone_hud_arbiter_and_dock()
	_test_world_marker_lod_caps_and_focus_dedupe()
	_test_boss_controller_owns_no_hud()
	_test_main_integration()


func _finish() -> void:
	if _main_orphans_before >= 0:
		var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
		_assert(orphans_after == _main_orphans_before, "MainController teardown leaks 0 orphans (delta=%d)" % (orphans_after - _main_orphans_before))
	var elapsed_ms: float = float(Time.get_ticks_usec() - _t0_us) / 1000.0
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _total, elapsed_ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for fl in _failures:
			print("  - ", fl)
		quit(1)


# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

func _zone_union(rects: Array) -> Rect2:
	var out := Rect2()
	var first: bool = true
	for r_v in rects:
		var r: Rect2 = r_v
		if first:
			out = r
			first = false
		else:
			out = out.merge(r)
	return out


func _count_cross_zone_intersections(zones: Dictionary) -> Array[String]:
	var hits: Array[String] = []
	var keys: Array = zones.keys()
	for i in range(keys.size()):
		for j in range(i + 1, keys.size()):
			for ra_v in zones[keys[i]]:
				for rb_v in zones[keys[j]]:
					var ra: Rect2 = ra_v
					var rb: Rect2 = rb_v
					if ra.intersects(rb):
						hits.append("%s %s x %s %s" % [keys[i], ra, keys[j], rb])
	return hits


func _assert_zone_law(zones: Dictionary, vp: Vector2, label: String, expect_companion: bool = true) -> void:
	for k in ZONE_KEYS:
		_assert(zones.has(k) and typeof(zones[k]) == TYPE_ARRAY, "%s: zone rects carry key '%s'" % [label, k])
	if not zones.has("top_center"):
		return
	var bounds := Rect2(Vector2.ZERO, vp)
	for k in zones.keys():
		for r_v in zones[k]:
			var r: Rect2 = r_v
			_assert(bounds.encloses(r), "%s: %s rect %s stays inside the viewport" % [label, k, r])
	_assert((zones["top_center"] as Array).size() == 1, "%s: top-center holds exactly one occupant (got %d)" % [label, (zones["top_center"] as Array).size()])
	if (zones["top_center"] as Array).size() == 1:
		var tc: Rect2 = zones["top_center"][0]
		_assert(absf(tc.get_center().x - vp.x * 0.5) <= 1.0, "%s: top-center occupant is horizontally centered" % label)
	_assert(not (zones["top_left"] as Array).is_empty(), "%s: top-left holds the squad" % label)
	for r_v in zones["top_left"]:
		var r: Rect2 = r_v
		_assert(r.end.x <= vp.x * 0.36 and r.end.y <= vp.y * 0.62, "%s: top-left rect %s stays in the squad corner" % [label, r])
	_assert(not (zones["bottom_center"] as Array).is_empty(), "%s: bottom-center holds the action dock" % label)
	var dock_u: Rect2 = _zone_union(zones["bottom_center"])
	_assert(dock_u.position.y >= vp.y * 0.72, "%s: action dock sits in the bottom band" % label)
	if expect_companion:
		_assert(not (zones["bottom_right"] as Array).is_empty(), "%s: bottom-right holds the companion zone" % label)
		if not (zones["bottom_right"] as Array).is_empty():
			var comp_u: Rect2 = _zone_union(zones["bottom_right"])
			var gap: float = comp_u.position.x - dock_u.end.x
			_assert(gap >= 24.0, "%s: dock to companion gap >= 24 px (got %.1f)" % [label, gap])
	var hits := _count_cross_zone_intersections(zones)
	_assert(hits.is_empty(), "%s: zero rect intersections across zones (%s)" % [label, ", ".join(PackedStringArray(hits))])


func _assert_zone_budget(zones: Dictionary, vp: Vector2, label: String) -> void:
	## Every HUD widget stays inside the system's budget rect for its zone.
	var budget: Dictionary = DS.hud_zone_rects(vp)
	for k in ["top_left", "top_center", "bottom_left", "bottom_right"]:
		for r_v in zones.get(k, []):
			var r: Rect2 = r_v
			_assert((budget[k] as Rect2).grow(0.5).encloses(r), "%s: %s rect %s stays inside the zone budget %s" % [label, k, r, budget[k]])
	if not (zones.get("bottom_center", []) as Array).is_empty():
		var dock_u: Rect2 = _zone_union(zones["bottom_center"])
		var bc: Rect2 = budget["bottom_center"]
		_assert(dock_u.position.x >= bc.position.x - 0.5 and dock_u.end.x <= bc.end.x + 0.5 and dock_u.end.y <= bc.end.y + 0.5, "%s: the dock %s stays inside the bottom-center budget %s" % [label, dock_u, bc])


func _boss_state(active: bool, staggered: bool = false) -> Dictionary:
	return {
		"active": active,
		"display_name": "BOILER-HYDRANT LEVIATHAN",
		"hp": 900,
		"max_hp": 1200,
		"poise": 250,
		"max_poise": 400,
		"staggered": staggered,
		"stagger_remaining_s": 3.2 if staggered else 0.0,
		"stagger_total_s": 4.5,
		"allies_on_field": 10,
		"coop_chain_count": 2,
		"active_weakpoint_id": "steam_valve",
		"weakpoints": [
			{"id": "steam_valve", "short_label": "STEAM VALVE", "hp": 300, "max_hp": 420, "broken": false},
			{"id": "boiler_core", "short_label": "BOILER CORE", "hp": 0, "max_hp": 420, "broken": true},
		],
	}


# -----------------------------------------------------------------------------
# 1. Standalone HUD: zone law, arbiter, boss header cap, one tile dock family
# -----------------------------------------------------------------------------

func _test_standalone_hud_arbiter_and_dock() -> void:
	print("\n[1/4] Standalone HUD: zone law, top-center arbiter, boss header cap, tile dock...")
	var hud := HUDCls.new()
	hud.name = "TestUnifiedHUD"
	root.add_child(hud)
	hud.configure_theme({})

	for need in ["apply_layout_for_viewport", "get_zone_rects", "get_top_center_occupant", "set_boss_header_state", "get_dock_tiles", "get_contextual_prompt", "set_interact_focus_active"]:
		_assert(hud.has_method(need), "ScanmonHUD exposes %s()" % need)
	if not hud.has_method("get_zone_rects") or not hud.has_method("apply_layout_for_viewport"):
		root.remove_child(hud)
		hud.free()
		return

	for vp in RESOLUTIONS:
		var tag := "%dx%d" % [int(vp.x), int(vp.y)]
		hud.apply_layout_for_viewport(vp)

		# --- Idle: compass plus tracked objective owns the slot ---
		hud.set_control_mode("trainer")
		hud.set_rival_panel_visible(false)
		hud.set_boss_header_state({"active": false})
		hud.clear_priority_banner()
		hud.clear_companion_whisper()
		_assert(hud.get_top_center_occupant() == "compass", "%s idle: top-center occupant is the compass (got '%s')" % [tag, hud.get_top_center_occupant()])
		_assert_zone_law(hud.get_zone_rects(), vp, "%s idle" % tag)
		_assert_zone_budget(hud.get_zone_rects(), vp, "%s idle" % tag)

		# --- Worst case bottom row: creature mode (most tiles) plus a long prompt ---
		hud.set_control_mode("synchro")
		hud.show_companion_whisper(LONG_PROMPT, "TAB", "calm", 9.0, "open_director")
		_assert(bool(hud.get_contextual_prompt().get("visible", false)), "%s: contextual prompt shows a Lumi line" % tag)
		_assert_zone_law(hud.get_zone_rects(), vp, "%s synchro + long prompt" % tag)
		_assert_zone_budget(hud.get_zone_rects(), vp, "%s synchro + long prompt" % tag)
		hud.set_control_mode("trainer")

		# --- Alert outranks the compass ---
		hud.show_priority_banner("pvp_invite", "pvp", "DUEL INVITE · KAI", "Kai wants a 3v3 court duel", "Y", "ACCEPT", "X", "DECLINE", 12.0, {})
		_assert(hud.get_top_center_occupant() == "alert", "%s alert: top-center occupant is the alert (got '%s')" % [tag, hud.get_top_center_occupant()])
		_assert_zone_law(hud.get_zone_rects(), vp, "%s alert" % tag)

		# --- Rival encounter header outranks the alert ---
		hud.update_rival_stats("Wild Voltcoil", 40.0, 80.0, 30.0, 70.0, false)
		hud.set_rival_panel_visible(true)
		_assert(hud.get_top_center_occupant() == "rival", "%s rival: top-center occupant is the rival header (got '%s')" % [tag, hud.get_top_center_occupant()])
		_assert_zone_law(hud.get_zone_rects(), vp, "%s rival" % tag)

		# --- Boss header outranks everything, and stays the only occupant ---
		hud.set_boss_header_state(_boss_state(true))
		hud.show_priority_banner("kaiju_raid", "raid", "KAIJU RAID · BOILER-HYDRANT LEVIATHAN", "Co-op World Boss emerged", "G", "TRACK", "", "", 14.0, {})
		_assert(hud.get_top_center_occupant() == "boss", "%s boss: top-center occupant is the boss header (got '%s')" % [tag, hud.get_top_center_occupant()])
		var zones_boss: Dictionary = hud.get_zone_rects()
		_assert_zone_law(zones_boss, vp, "%s boss" % tag)
		_assert_zone_budget(zones_boss, vp, "%s boss" % tag)
		if (zones_boss.get("top_center", []) as Array).size() == 1:
			var hr: Rect2 = zones_boss["top_center"][0]
			_assert(hr.size.y <= HUDCls.BOSS_HEADER_MAX_H + 0.01, "%s boss: header height %.1f <= cap %.1f" % [tag, hr.size.y, HUDCls.BOSS_HEADER_MAX_H])
			_assert(is_equal_approx(HUDCls.BOSS_HEADER_MAX_H, DS.BOSS_HEADER.y), "%s boss: header cap is the system boss header height" % tag)
			_assert(is_equal_approx(hr.position.y, float(DS.MARGIN)), "%s boss: header sits on the top margin (y=%.1f)" % [tag, hr.position.y])
			_assert(hr.size.x <= DS.BOSS_HEADER.x + 0.01 and hr.end.y <= vp.y * 0.16, "%s boss: header stays inside the top-center budget (%s)" % [tag, hr])
		_assert(not hud.get_active_priority_banner().is_empty(), "%s boss: a suppressed alert stays actionable by key" % tag)

		# --- Staggered boss keeps the same slim band ---
		hud.set_boss_header_state(_boss_state(true, true))
		var zones_brk: Dictionary = hud.get_zone_rects()
		if (zones_brk.get("top_center", []) as Array).size() == 1:
			_assert((zones_brk["top_center"][0] as Rect2).size.y <= HUDCls.BOSS_HEADER_MAX_H + 0.01, "%s boss break: header stays within the cap" % tag)

		# --- Boss gone: the slot falls back by priority ---
		hud.set_boss_header_state({"active": false})
		_assert(hud.get_top_center_occupant() == "rival", "%s: boss gone, rival header takes the slot back" % tag)
		hud.set_rival_panel_visible(false)
		_assert(hud.get_top_center_occupant() == "alert", "%s: rival gone, the pending alert takes the slot" % tag)
		hud.clear_priority_banner()
		_assert(hud.get_top_center_occupant() == "compass", "%s: alert cleared, the compass returns" % tag)

	# --- Boss header content and weakpoint selection ---
	hud.apply_layout_for_viewport(RESOLUTIONS[0])
	hud.set_boss_header_state(_boss_state(true, true))
	var header: Variant = hud.get_encounter_header() if hud.has_method("get_encounter_header") else null
	_assert(header != null, "ScanmonHUD exposes its single encounter header")
	if header != null:
		var strs: Dictionary = header.get_display_strings()
		_assert(String(strs.get("name", "")) == "BOILER-HYDRANT LEVIATHAN", "Boss header names the Kaiju")
		_assert(String(strs.get("hp", "")) == "900/1200", "Boss header reads HP 900/1200 (got '%s')" % String(strs.get("hp", "")))
		_assert(String(strs.get("allies", "")) == "10 ALLIES", "Boss header reads '10 ALLIES' (got '%s')" % String(strs.get("allies", "")))
		_assert(String(strs.get("state", "")).begins_with("BREAK"), "Staggered boss header reads BREAK (got '%s')" % String(strs.get("state", "")))
		var wp_ids: Array = header.get_weakpoint_ids()
		_assert(wp_ids.size() == 2 and String(wp_ids[0]) == "steam_valve" and String(wp_ids[1]) == "boiler_core", "Boss header lists both weakpoints")
		var picked: Array[String] = []
		hud.boss_weakpoint_selected.connect(func(wid: String): picked.append(wid))
		header.press_weakpoint(0)
		header.press_weakpoint(1)
		_assert(picked.size() == 1 and picked[0] == "steam_valve", "Pressing a live weakpoint emits boss_weakpoint_selected; a broken one does not")
	hud.set_boss_header_state({"active": false})

	# --- One action dock family: every tile shares one size and shape ---
	for mode in ["trainer", "synchro"]:
		hud.set_control_mode(mode)
		var tiles: Array = hud.get_dock_tiles()
		var want: int = 4 if mode == "trainer" else 5
		_assert(tiles.size() == want, "Dock (%s) shows %d tiles (got %d)" % [mode, want, tiles.size()])
		var switch_count: int = 0
		var sizes_equal: bool = true
		var wide_count: int = 0
		var shapes_equal: bool = true
		for t in tiles:
			if String(t.tile_kind) == "mode_switch":
				switch_count += 1
			if t.size.distance_to(DS.DOCK_TILE) > 0.01:
				if t.size.distance_to(DS.DOCK_SWAP_TILE) <= 0.01 and String(t.tile_kind) == "mode_switch":
					wide_count += 1
				else:
					sizes_equal = false
			if String(t.get_shape_id()) != String(tiles[0].get_shape_id()):
				shapes_equal = false
		_assert(sizes_equal, "Dock (%s): every tile is the system dock tile, the swap tile being the one wide member" % mode)
		_assert(wide_count == (1 if mode == "trainer" else 0), "Dock (%s): only the trainer swap tile is wide (got %d)" % [mode, wide_count])
		_assert(shapes_equal, "Dock (%s): all tiles share one shape" % mode)
		_assert(switch_count == 1, "Dock (%s): the mode switch is one tile of the same family (got %d)" % [mode, switch_count])
		var row_ok: bool = true
		for i in range(1, tiles.size()):
			if absf(tiles[i].position.y - tiles[0].position.y) > 0.01 or tiles[i].position.x <= tiles[i - 1].position.x:
				row_ok = false
		_assert(row_ok, "Dock (%s): tiles sit on one row, left to right" % mode)
	hud.set_control_mode("trainer")
	var t_tiles: Array = hud.get_dock_tiles()
	if t_tiles.size() == 4:
		_assert(String(t_tiles[0].label_text) == "HUSS!" and String(t_tiles[0].key_text) == "J", "Dock trainer tile 1 is [J] HUSS!")
		_assert(String(t_tiles[1].label_text) == "RECALL" and String(t_tiles[1].key_text) == "Q", "Dock trainer tile 2 is [Q] RECALL")
		_assert(String(t_tiles[2].label_text) == "TEAM UP" and String(t_tiles[2].key_text) == "E", "Dock trainer tile 3 is [E] TEAM UP")
		_assert(String(t_tiles[3].tile_kind) == "mode_switch" and String(t_tiles[3].key_text) == "V", "Dock trainer tile 4 is the [V] mode switch")
		var toggles: Array[int] = [0]
		hud.toggle_control_mode_pressed.connect(func(): toggles[0] += 1)
		t_tiles[3].pressed.emit()
		_assert(toggles[0] == 1, "Pressing the mode switch tile emits toggle_control_mode_pressed")
	for legacy in ["SynchroReturnChip", "MedallionPrimary", "MedallionCore1", "MedallionSignature", "LumiTriggerPill", "InteractPromptBadge", "SkewedRivalPlate", "PriorityEventBanner"]:
		_assert(hud.find_child(legacy, true, false) == null, "Legacy widget '%s' is gone from the HUD tree" % legacy)

	# --- Text fitting and key hints: no bracket keys, no clipped words ---
	var hint: Dictionary = HUDCls.split_key_hint("[F] TALK · MAYA")
	_assert(String(hint.get("key", "")) == "F" and String(hint.get("text", "")) == "TALK · MAYA", "split_key_hint lifts the key out of a bracket hint (%s)" % str(hint))
	_assert(HUDCls.strip_key_brackets("Press [TAB] for every command.") == "Press TAB for every command.", "strip_key_brackets leaves plain key names")
	var fitted: String = HUDCls.fit_text("ARCH HARMONIC RESONATOR OF WASHINGTON SQUARE", DS.Type.LABEL, 120.0)
	_assert(fitted.ends_with("…") and DS.text_size(fitted, DS.Type.LABEL).x <= 120.5, "fit_text ends an over-long label with an ellipsis inside its width ('%s')" % fitted)
	_assert(HUDCls.fit_text("MAYA", DS.Type.LABEL, 120.0) == "MAYA", "fit_text leaves a label that fits untouched")
	hud.show_toast("PRESS [Q] TO SEND OUT", 2.0)
	var tick: Dictionary = hud.get_ticker_state()
	_assert(bool(tick.get("is_event", false)) and not String(tick.get("line", "")).contains("["), "The ticker shows an event without bracket keys ('%s')" % String(tick.get("line", "")))
	_assert((hud.get_zone_rects()["bottom_left"] as Array).size() == 1, "The bottom-left zone holds one ticker line")

	# --- Idle widgets stay out of _process ---
	var busy: Array[String] = []
	for t in hud.get_dock_tiles():
		if t.is_processing():
			busy.append(String(t.name))
	if header != null and header.is_processing():
		busy.append("EncounterHeader")
	_assert(busy.is_empty(), "Idle dock tiles and header do not run _process (%s)" % ", ".join(PackedStringArray(busy)))

	# --- [F] dedupe on the HUD side: no second [F] line at the bottom ---
	hud.clear_companion_whisper()
	hud.set_interact_focus_active(true)
	hud.show_interact_prompt("[F] TALK · MAYA")
	_assert(not bool(hud.get_contextual_prompt().get("visible", false)), "With a world [F] cue active, the HUD shows no second [F] prompt")
	hud.show_companion_whisper("Press [F] to talk to Maya.", "F", "curious", 5.0, "")
	_assert(not bool(hud.get_contextual_prompt().get("visible", false)), "With a world [F] cue active, Lumi does not repeat the [F] prompt")
	hud.show_companion_whisper("Press [TAB] for every command.", "TAB", "guide", 5.0, "open_director")
	_assert(bool(hud.get_contextual_prompt().get("visible", false)), "Other Lumi lines still show while a world [F] cue is active")
	hud.set_interact_focus_active(false)
	hud.show_interact_prompt("[F] TALK · MAYA")
	_assert(bool(hud.get_contextual_prompt().get("visible", false)) and String(hud.get_contextual_prompt().get("keycap", "")) == "F", "Without a world cue, the [F] prompt uses the one contextual slot")
	hud.hide_interact_prompt()
	hud.show_interact_prompt("Talk · Maya", "F")
	var p_key: Dictionary = hud.get_contextual_prompt()
	_assert(bool(p_key.get("visible", false)) and String(p_key.get("keycap", "")) == "F" and String(p_key.get("text", "")) == "Talk · Maya", "show_interact_prompt takes the key as its own argument (%s)" % str(p_key))
	hud.hide_interact_prompt()

	# --- One line cleaner for every caller: no bracket keys, no long dash, no double spaces ---
	var dirty: String = "BOSS SHOCKWAVE %s DODGE [SPACE]  NOW" % char(0x2014)
	_assert(HUDCls.clean_line(dirty) == "BOSS SHOCKWAVE · DODGE SPACE NOW", "clean_line normalizes a legacy line ('%s')" % HUDCls.clean_line(dirty))

	# --- A countdown updates the live alert without restarting it ---
	hud.show_priority_banner("kaiju_raid", "raid", "WORLD EVENT · LEVIATHAN INBOUND", "Rally in 20 s · allies converging", "G", "TRACK", "X", "ENGAGE", 21.0, {})
	hud.set_priority_banner_detail("kaiju_raid", "Rally in 19 s · allies converging")
	var alert_w: Variant = hud.find_child("AlertBanner", true, false)
	_assert(alert_w != null and String(alert_w.subtitle_text) == "Rally in 19 s · allies converging" and String(hud.get_active_priority_banner().get("secondary_key", "")) == "X", "set_priority_banner_detail updates the live alert's detail line and keeps both actions")
	hud.set_priority_banner_detail("some_other_alert", "ignored")
	_assert(alert_w != null and String(alert_w.subtitle_text) == "Rally in 19 s · allies converging", "A detail update for another alert id is ignored")
	hud.clear_priority_banner()

	# --- Boss header: compact until the boss is broken open (round 1 P1-2) ---
	hud.set_boss_header_state(_boss_state(true))
	var bare_r: Rect2 = hud.get_zone_rects()["top_center"][0] as Rect2
	_assert(is_equal_approx(bare_r.size.y, DS.BOSS_HEADER_BARE.y) and not hud.get_encounter_header().has_parts(), "Boss header is the compact %d px form while no part is exposed (%.0f)" % [int(DS.BOSS_HEADER_BARE.y), bare_r.size.y])
	hud.set_boss_header_state(_boss_state(true, true))
	var full_r: Rect2 = hud.get_zone_rects()["top_center"][0] as Rect2
	_assert(is_equal_approx(full_r.size.y, DS.BOSS_HEADER.y) and hud.get_encounter_header().has_parts(), "Boss header shows the parts row while the boss is broken open (%.0f)" % full_r.size.y)
	hud.set_boss_header_state(_boss_state(false))

	# --- Touch play: the dock moves to the bottom-right corner and is reported there ---
	hud.set_touch_mode(true)
	var touch_zones: Dictionary = hud.get_zone_rects()
	_assert((touch_zones["bottom_center"] as Array).is_empty() and (touch_zones["bottom_right"] as Array).size() == 1, "Touch: the dock is reported in the bottom-right zone it is drawn in (%s)" % str(touch_zones["bottom_right"]))
	_assert(_count_cross_zone_intersections(touch_zones).is_empty(), "Touch: zero rect intersections across zones")
	hud.show_toast("SUN-LANTERN CHAIN 3", 4.0)
	var touch_tick: Array = hud.get_zone_rects()["bottom_left"]
	var touch_vp: Vector2 = RESOLUTIONS[0]
	var stick_r := Rect2(24.0, touch_vp.y - 24.0 - float(DS.TOUCH_STICK), float(DS.TOUCH_STICK), float(DS.TOUCH_STICK))
	_assert(touch_tick.size() == 1 and not (touch_tick[0] as Rect2).intersects(stick_r), "Touch: with no stick reported the ticker stays clear above it (%s)" % str(touch_tick))
	hud.set_touch_stick_rect(stick_r)
	touch_tick = hud.get_zone_rects()["bottom_left"]
	var tick_r: Rect2 = touch_tick[0] as Rect2
	_assert(touch_tick.size() == 1 and not tick_r.intersects(stick_r) and tick_r.position.x >= stick_r.end.x and is_equal_approx(tick_r.end.y, stick_r.end.y), "Touch: the ticker sits beside the stick on its baseline (%s)" % str(tick_r))
	_assert(_count_cross_zone_intersections(hud.get_zone_rects()).is_empty(), "Touch: the ticker beside the stick intersects no other zone")
	hud.set_touch_stick_rect(Rect2())
	hud.set_touch_mode(false)
	_assert((hud.get_zone_rects()["bottom_center"] as Array).size() >= 1, "Desktop: the dock returns to bottom-center")

	root.remove_child(hud)
	hud.free()


# -----------------------------------------------------------------------------
# 2. World markers: strict 3-tier LOD, hard caps, [F] dedupe
# -----------------------------------------------------------------------------

func _test_world_marker_lod_caps_and_focus_dedupe() -> void:
	print("\n[2/4] World markers: 3-tier LOD, hard caps, keep-out, [F] dedupe...")
	var ov := CombatOverlayCls.new()
	ov.size = Vector2(1280.0, 800.0)
	root.add_child(ov)
	for need in ["get_world_marker_layouts", "get_world_marker_audit", "set_hud_keepout_rects", "get_interact_cue_count", "get_zone_rects"]:
		_assert(ov.has_method(need), "CombatFeedbackOverlay exposes %s()" % need)
	if not ov.has_method("get_world_marker_layouts"):
		root.remove_child(ov)
		ov.free()
		return

	_assert(CombatOverlayCls.get_world_marker_tier(6.0) == "near", "Marker LOD: up to 12 m is 'near'")
	_assert(CombatOverlayCls.get_world_marker_tier(15.0) == "mid", "Marker LOD: 12 to 30 m is 'mid'")
	_assert(CombatOverlayCls.get_world_marker_tier(45.0) == "far", "Marker LOD: 30 to 60 m is 'far'")
	_assert(CombatOverlayCls.get_world_marker_tier(70.0) == "hidden", "Marker LOD: beyond 60 m is hidden")
	_assert(DS.TAG_CAP_NEAR == 3 and DS.TAG_CAP_MID == 5 and DS.TAG_CAP_FAR == 8, "Marker caps come from the system (near 3, mid 5, far 8)")
	var cap_total: int = DS.TAG_CAP_NEAR + DS.TAG_CAP_MID + DS.TAG_CAP_FAR

	var vp := Vector2(1280.0, 800.0)
	# A small uncrowded set keeps its natural tiers.
	var sparse: Array[Dictionary] = [
		{"id": "maya", "title": "MAYA · SHUTTERHOP", "world_pos": Vector3.ZERO, "distance_m": 6.0, "screen_pos_override": Vector2(400.0, 380.0)},
		{"id": "devon", "title": "DEVON · LACELOPE", "world_pos": Vector3.ZERO, "distance_m": 15.0, "screen_pos_override": Vector2(700.0, 360.0)},
		{"id": "clara", "title": "CLARA · VERDELUME", "world_pos": Vector3.ZERO, "distance_m": 40.0, "screen_pos_override": Vector2(950.0, 340.0)},
		{"id": "omar", "title": "OMAR · KILNMUG", "world_pos": Vector3.ZERO, "distance_m": 70.0, "screen_pos_override": Vector2(1000.0, 300.0)},
	]
	ov.set_combatant_markers([], Vector3.ZERO)
	ov.set_world_label_targets(sparse, Vector3.ZERO)
	var by_id: Dictionary = {}
	for lay in ov.get_world_marker_layouts(vp):
		by_id[String(lay["id"])] = String(lay["tier"])
	_assert(String(by_id.get("maya", "")) == "near" and String(by_id.get("devon", "")) == "mid" and String(by_id.get("clara", "")) == "far" and not by_id.has("omar"), "Sparse markers keep their distance tiers (%s)" % str(by_id))

	# A crowd: 30 trainers and props plus 9 combatants, all close. Caps must hold.
	var crowd: Array[Dictionary] = []
	for i in range(30):
		crowd.append({
			"id": "npc_%d" % i,
			"title": "TRAINER %d · SCANMON" % i,
			"world_pos": Vector3.ZERO,
			"distance_m": 3.0 + float(i) * 0.9,
			"screen_pos_override": Vector2(160.0 + float(i % 10) * 104.0, 260.0 + float(i / 10) * 120.0),
		})
	var fighters: Array[Dictionary] = []
	for i in range(9):
		var fac: String = "ally" if i < 3 else ("enemy" if i < 6 else "wild")
		fighters.append({
			"id": "%s_%d" % [fac, i],
			"faction": fac,
			"slot_num": (i % 3) + 1,
			"name": "Voltcoil %d" % i,
			"world_pos": Vector3.ZERO,
			"distance_m": 4.0 + float(i),
			"screen_pos_override": Vector2(220.0 + float(i) * 96.0, 470.0),
			"hp_ratio": 0.6,
			"poise_ratio": 0.5,
		})
	ov.set_world_label_targets(crowd, Vector3.ZERO)
	ov.set_combatant_markers(fighters, Vector3.ZERO)
	for res in RESOLUTIONS:
		var lays: Array = ov.get_world_marker_layouts(res)
		var near_n: int = 0
		var mid_n: int = 0
		var text_rects: Array[Rect2] = []
		for lay in lays:
			var tier: String = String(lay["tier"])
			if tier == "near":
				near_n += 1
			if tier == "mid":
				mid_n += 1
			if tier == "near" or tier == "mid":
				text_rects.append(lay["rect"] as Rect2)
		_assert(near_n <= DS.TAG_CAP_NEAR, "Crowd %s: near markers %d <= cap %d" % [res, near_n, DS.TAG_CAP_NEAR])
		_assert(mid_n <= DS.TAG_CAP_MID, "Crowd %s: mid markers %d <= cap %d" % [res, mid_n, DS.TAG_CAP_MID])
		_assert(lays.size() - near_n - mid_n <= DS.TAG_CAP_FAR and lays.size() <= cap_total, "Crowd %s: far markers and total %d stay inside the caps" % [res, lays.size()])
		var overlaps: int = 0
		for a in range(text_rects.size()):
			for b in range(a + 1, text_rects.size()):
				if text_rects[a].intersects(text_rects[b]):
					overlaps += 1
		_assert(overlaps == 0, "Crowd %s: zero overlapping text markers (got %d)" % [res, overlaps])
	var audit: Dictionary = ov.get_world_marker_audit(vp)
	_assert(int(audit.get("total", 99)) <= cap_total and int(audit.get("candidates", 0)) >= 30, "Marker audit reports candidates and capped total (%s)" % str(audit))
	var has_enemy_text: bool = false
	for lay in ov.get_world_marker_layouts(vp):
		if String(lay["kind"]) == "enemy" and String(lay["tier"]) != "far":
			has_enemy_text = true
	_assert(has_enemy_text, "Crowd: enemies outrank trainers for the text slots")

	# Keep-out: no marker may sit inside a HUD zone rect.
	var keepout: Array[Rect2] = [Rect2(22.0, 14.0, 280.0, 190.0), Rect2(420.0, 10.0, 440.0, 70.0), Rect2(440.0, 716.0, 400.0, 70.0)]
	ov.set_hud_keepout_rects(keepout)
	var edge_set: Array[Dictionary] = [
		{"id": "in_squad", "title": "HIDDEN BEHIND SQUAD", "world_pos": Vector3.ZERO, "distance_m": 5.0, "screen_pos_override": Vector2(120.0, 120.0)},
		{"id": "near_squad", "title": "BESIDE THE SQUAD", "world_pos": Vector3.ZERO, "distance_m": 5.0, "screen_pos_override": Vector2(330.0, 150.0)},
		{"id": "in_dock", "title": "UNDER THE DOCK", "world_pos": Vector3.ZERO, "distance_m": 14.0, "screen_pos_override": Vector2(640.0, 760.0)},
		{"id": "open", "title": "OPEN GROUND", "world_pos": Vector3.ZERO, "distance_m": 7.0, "screen_pos_override": Vector2(800.0, 420.0)},
	]
	ov.set_combatant_markers([], Vector3.ZERO)
	ov.set_world_label_targets(edge_set, Vector3.ZERO)
	var keep_hits: int = 0
	var ids_seen: Array[String] = []
	for lay in ov.get_world_marker_layouts(vp):
		ids_seen.append(String(lay["id"]))
		for ko in keepout:
			if (lay["rect"] as Rect2).intersects(ko):
				keep_hits += 1
	_assert(keep_hits == 0, "Keep-out: zero markers intersect HUD zone rects (got %d)" % keep_hits)
	_assert(ids_seen.has("open") and not ids_seen.has("in_squad") and not ids_seen.has("in_dock"), "Keep-out: markers anchored under HUD zones are dropped (%s)" % str(ids_seen))
	ov.set_hud_keepout_rects([])

	# [F] dedupe: the focused target shows no nametag, and exactly one cue exists.
	ov.set_world_label_targets(sparse, Vector3.ZERO)
	ov.set_interact_focus_target({"id": "maya", "title": "TALK · MAYA", "action_key": "F", "world_pos": Vector3.ZERO, "height_m": 1.68})
	var focus_ids: Array[String] = []
	for lay in ov.get_world_marker_layouts(vp):
		focus_ids.append(String(lay["id"]))
	_assert(not focus_ids.has("maya") and focus_ids.has("devon"), "Focused target 'maya' shows no nametag; others remain (%s)" % str(focus_ids))
	_assert(ov.get_interact_cue_count() == 1, "Exactly one [F] cue while a focus target is set (got %d)" % ov.get_interact_cue_count())
	_assert(String(ov.get_interact_focus_target().get("id", "")) == "maya", "get_interact_focus_target() keeps returning the target")
	ov.clear_interact_focus_target()
	_assert(ov.get_interact_cue_count() == 0 and ov.get_interact_focus_target().is_empty(), "Clearing the focus target leaves zero [F] cues")
	var back_ids: Array[String] = []
	for lay in ov.get_world_marker_layouts(vp):
		back_ids.append(String(lay["id"]))
	_assert(back_ids.has("maya"), "The nametag returns once the focus cue clears")

	# The overlay no longer draws its own event ticker: one ticker lives in the HUD.
	var pushed: Array[String] = []
	_assert(ov.has_signal("side_event_pushed"), "CombatFeedbackOverlay emits side_event_pushed for the single HUD ticker")
	if ov.has_signal("side_event_pushed"):
		ov.side_event_pushed.connect(func(title: String, _value: String): pushed.append(title))
		ov.push_side_event_feed("HYDRANT RUPTURE", "Fluid", "+80")
		_assert(pushed.size() == 1 and pushed[0] == "HYDRANT RUPTURE", "push_side_event_feed forwards to the HUD ticker")
		_assert((ov.get_zone_rects(vp).get("bottom_left", []) as Array).is_empty(), "The overlay draws nothing in the bottom-left zone")

	# Lock-on reticle state must be readable for any target. The raid boss anchor is a plain
	# Node3D with no is_staggered member; reading it used to raise on every redraw.
	_assert(ov.has_method("get_lock_on_state"), "CombatFeedbackOverlay exposes get_lock_on_state()")
	if ov.has_method("get_lock_on_state"):
		var bare_anchor := Node3D.new()
		bare_anchor.name = "BareBossAnchor"
		root.add_child(bare_anchor)
		ov.set_lock_on_target(bare_anchor)
		var lock_bare: Dictionary = ov.get_lock_on_state()
		_assert(bool(lock_bare.get("locked", false)) and lock_bare.get("staggered") == false and lock_bare.get("telegraphing") == false,
			"Lock-on on a target without is_staggered reads staggered=false (got %s)" % str(lock_bare))
		var stag_script := GDScript.new()
		stag_script.source_code = "extends Node3D\nvar is_staggered: bool = true\nfunc is_telegraphing_attack() -> bool:\n\treturn true\n"
		stag_script.reload()
		var stag_target := Node3D.new()
		stag_target.set_script(stag_script)
		root.add_child(stag_target)
		ov.set_lock_on_target(stag_target)
		var lock_stag: Dictionary = ov.get_lock_on_state()
		_assert(lock_stag.get("staggered") == true and lock_stag.get("telegraphing") == true, "Lock-on reads staggered and telegraphing when the target has them")
		ov.set_lock_on_target(null)
		_assert(not bool(ov.get_lock_on_state().get("locked", true)), "Clearing lock-on clears the reticle state")
		root.remove_child(bare_anchor)
		bare_anchor.free()
		root.remove_child(stag_target)
		stag_target.free()

	# World labels shorten by whole words, never a cut word.
	ov.set_combatant_markers([], Vector3.ZERO)
	ov.set_world_label_targets([{"id": "long", "title": "Arch Harmonic Resonator Of Washington Square", "kind": "prop", "world_pos": Vector3.ZERO, "distance_m": 5.0, "screen_pos_override": Vector2(640.0, 400.0)}], Vector3.ZERO)
	var long_lays: Array = ov.get_world_marker_layouts(vp)
	var long_fit: String = String(long_lays[0]["label"]) if long_lays.size() == 1 else ""
	_assert(not long_fit.is_empty() and not long_fit.contains("…") and "Arch Harmonic Resonator Of Washington Square".begins_with(long_fit) and (long_lays[0]["rect"] as Rect2).size.x <= 200.5, "An over-long world label is shortened by whole words inside the 200 px plate ('%s')" % long_fit)
	ov.set_world_label_targets([], Vector3.ZERO)

	# --- Trainer tags come from lane focus's descriptors (name, species, state, faction) ---
	var trainer_descs: Array[Dictionary] = [
		{"id": "t_idle", "kind": "trainer", "name": "MAYA", "species": "SHUTTERHOP", "title": "MAYA · SHUTTERHOP", "state": "idle", "faction": "rival", "status": "BATTLE COURT", "world_pos": Vector3.ZERO, "distance_m": 5.0, "tier": DS.TagTier.NEAR, "screen_pos_override": Vector2(300.0, 420.0)},
		{"id": "t_ally", "kind": "trainer", "name": "DEVON", "species": "LACELOPE", "title": "DEVON · LACELOPE", "state": "ally", "faction": "ally", "status": "", "world_pos": Vector3.ZERO, "distance_m": 6.0, "tier": DS.TagTier.NEAR, "screen_pos_override": Vector2(640.0, 420.0)},
		{"id": "t_duel", "kind": "trainer", "name": "KENJI", "species": "SONACUSH", "title": "KENJI · SONACUSH", "state": "dueling", "faction": "rival", "status": "SPARRING", "world_pos": Vector3.ZERO, "distance_m": 7.0, "tier": DS.TagTier.NEAR, "screen_pos_override": Vector2(980.0, 420.0)},
		{"id": "t_done", "kind": "trainer", "name": "CLARA", "species": "VERDELUME", "title": "CLARA · VERDELUME", "state": "defeated", "faction": "rival", "status": "", "world_pos": Vector3.ZERO, "distance_m": 20.0, "tier": DS.TagTier.MID, "screen_pos_override": Vector2(640.0, 300.0)},
	]
	ov.set_world_label_targets(trainer_descs, Vector3.ZERO)
	var t_lay: Dictionary = {}
	for lay in ov.get_world_marker_layouts(vp):
		t_lay[String(lay["id"])] = lay
	_assert(t_lay.size() == 4, "Trainer descriptors: all four trainers get a tag (%d)" % t_lay.size())
	if t_lay.size() == 4:
		_assert(String(t_lay["t_idle"]["label"]) == "Maya · Shutterhop" and int(t_lay["t_idle"]["faction"]) == DS.Faction.NEUTRAL and not bool(t_lay["t_idle"]["done"]), "Trainer near tag reads 'Maya · Shutterhop' with a neutral pip (got '%s')" % String(t_lay["t_idle"]["label"]))
		_assert(int(t_lay["t_ally"]["faction"]) == DS.Faction.ALLY, "A recruited trainer carries the ally pip")
		_assert(int(t_lay["t_duel"]["faction"]) == DS.Faction.ENEMY, "A trainer in a duel carries the enemy pip")
		_assert(bool(t_lay["t_done"]["done"]) and String(t_lay["t_done"]["tier"]) == "mid" and String(t_lay["t_done"]["label"]) == "CLARA", "A beaten trainer is marked done and its mid tag is the name alone (got '%s')" % String(t_lay["t_done"]["label"]))
	var no_text_leak: bool = true
	for tid in t_lay.keys():
		var lbl_s: String = String(t_lay[tid]["label"])
		no_text_leak = no_text_leak and not lbl_s.contains("BATTLE COURT") and not lbl_s.contains("[") and not lbl_s.contains("TRAINER")
	_assert(no_text_leak, "Trainer tags carry the name only: no status word, badge or bracket text")
	ov.set_world_label_targets([], Vector3.ZERO)

	# --- World keep-outs: no tag over 3D Lumi or the active weakpoint (round 1 P1-3) ---
	ov.set_world_keepout(1, Vector3(0.0, 6.0, 0.0))
	var ko_rects: Array[Rect2] = ov.get_world_keepout_rects(vp)
	_assert(ko_rects.size() == 1 and is_equal_approx(ko_rects[0].size.x, ov.WORLD_KEEPOUT_PX), "An active weakpoint reserves one %d px keep-out box (%s)" % [int(ov.WORLD_KEEPOUT_PX), str(ko_rects)])
	var ko_markers: Array[Dictionary] = [{"id": "ally_slot_0", "faction": "ally", "name": "Plushdamper", "world_pos": Vector3.ZERO, "hp_ratio": 1.0, "distance_m": 6.0, "screen_pos_override": vp * 0.5 + Vector2(0.0, 34.0)}]
	ov.set_combatant_markers(ko_markers, Vector3.ZERO)
	var ko_clear: bool = not ko_rects.is_empty()
	for lay in ov.get_world_marker_layouts(vp):
		for kr in ko_rects:
			ko_clear = ko_clear and not (lay["rect"] as Rect2).intersects(kr)
	_assert(ko_clear, "No world tag covers the weakpoint keep-out")
	var ko_drift: float = 0.0
	for lay in ov.get_world_marker_layouts(vp):
		ko_drift = maxf(ko_drift, (lay["anchor"] as Vector2).y - (lay["rect"] as Rect2).end.y)
	_assert(ko_drift <= 56.0, "A displaced tag stays within one row of its own anchor (%.0f px)" % ko_drift)
	ov.set_world_keepout(1, Vector3.INF)
	_assert(ov.get_world_keepout_rects(vp).is_empty(), "Clearing the keep-out frees the spot")
	ov.set_combatant_markers([], Vector3.ZERO)

	# --- Marker copy fits its plate: the portal reads "Singapore portal", never an ellipsis ---
	var portal_set: Array[Dictionary] = [
		{"id": "city_splat_portal", "title": "3D PORTAL -> SINGAPORE · SINGAPORE", "world_pos": Vector3.ZERO, "distance_m": 6.0, "screen_pos_override": Vector2(400.0, 420.0)},
	]
	ov.set_world_label_targets(portal_set, Vector3.ZERO)
	var portal_near: Array = ov.get_world_marker_layouts(vp)
	_assert(portal_near.size() == 1 and String(portal_near[0]["label"]) == "Singapore portal", "Portal near tag reads 'Singapore portal' (got '%s')" % (String(portal_near[0]["label"]) if portal_near.size() == 1 else "none"))
	portal_set[0]["distance_m"] = 20.0
	ov.set_world_label_targets(portal_set, Vector3.ZERO)
	var portal_mid: Array = ov.get_world_marker_layouts(vp)
	_assert(portal_mid.size() == 1 and String(portal_mid[0]["label"]) == "SINGAPORE PORTAL" and (portal_mid[0]["rect"] as Rect2).size.x <= 160.5, "Portal mid tag fits 160 px uncut (got '%s')" % (String(portal_mid[0]["label"]) if portal_mid.size() == 1 else "none"))
	# A long name drops whole words; it never ends mid-word in an ellipsis.
	var long_set: Array[Dictionary] = [
		{"id": "curiosity_busker", "title": "Busker Vacuum Amp Stage", "world_pos": Vector3.ZERO, "distance_m": 20.0, "screen_pos_override": Vector2(400.0, 420.0)},
	]
	ov.set_world_label_targets(long_set, Vector3.ZERO)
	var long_lay: Array = ov.get_world_marker_layouts(vp)
	var long_label: String = String(long_lay[0]["label"]) if long_lay.size() == 1 else ""
	_assert(not long_label.is_empty() and not long_label.contains(char(0x2026)) and "BUSKER VACUUM AMP STAGE".begins_with(long_label.to_upper()), "A long marker name is shortened by whole words, never cut ('%s')" % long_label)
	ov.set_world_label_targets([], Vector3.ZERO)

	# --- In a fight, allies past the near range drop to pips so the enemy reads first ---
	var fight_set: Array[Dictionary] = [
		{"id": "ally_slot_1", "faction": "ally", "name": "Voltcoil", "world_pos": Vector3.ZERO, "hp_ratio": 1.0, "distance_m": 20.0, "screen_pos_override": Vector2(420.0, 400.0)},
		{"id": "enemy_duel_0", "faction": "enemy", "name": "Sonacush", "world_pos": Vector3.ZERO, "hp_ratio": 0.6, "distance_m": 20.0, "screen_pos_override": Vector2(860.0, 400.0)},
	]
	ov.set_combatant_markers(fight_set, Vector3.ZERO)
	var calm_tiers: Dictionary = {}
	for lay in ov.get_world_marker_layouts(vp):
		calm_tiers[String(lay["id"])] = String(lay["tier"])
	ov.set_combat_engaged(true)
	var fight_tiers: Dictionary = {}
	for lay in ov.get_world_marker_layouts(vp):
		fight_tiers[String(lay["id"])] = String(lay["tier"])
	ov.set_combat_engaged(false)
	_assert(String(calm_tiers.get("ally_slot_1", "")) == "mid" and String(fight_tiers.get("ally_slot_1", "")) == "far" and String(fight_tiers.get("enemy_duel_0", "")) == "mid", "Fight: the mid ally becomes a pip, the enemy keeps its name (calm %s, fight %s)" % [str(calm_tiers), str(fight_tiers)])
	ov.set_combatant_markers([], Vector3.ZERO)

	# --- Fight: an enemy body is a keep-out for every tag that is not an enemy's (round 2 P1) ---
	var body_c: Vector2 = vp * 0.5
	var body_set: Array[Dictionary] = [
		{"id": "enemy_duel_0", "faction": "enemy", "name": "Voltcoil", "world_pos": Vector3.ZERO, "hp_ratio": 0.8, "distance_m": 6.0, "screen_pos_override": body_c, "screen_body_h": 80.0},
		{"id": "ally_slot_0", "faction": "ally", "name": "Plushdamper", "world_pos": Vector3.ZERO, "hp_ratio": 1.0, "distance_m": 5.0, "screen_pos_override": body_c + Vector2(20.0, 70.0)},
	]
	var body_trainers: Array[Dictionary] = [
		{"id": "t_on_body", "kind": "trainer", "name": "DEVON", "species": "LACELOPE", "title": "DEVON · LACELOPE", "state": "idle", "faction": "rival", "world_pos": Vector3.ZERO, "distance_m": 5.0, "screen_pos_override": body_c + Vector2(30.0, 50.0)},
		{"id": "t_aside", "kind": "trainer", "name": "MAYA", "species": "SHUTTERHOP", "title": "MAYA · SHUTTERHOP", "state": "idle", "faction": "rival", "world_pos": Vector3.ZERO, "distance_m": 5.0, "screen_pos_override": body_c + Vector2(320.0, 0.0)},
	]
	ov.set_combatant_markers(body_set, Vector3.ZERO)
	ov.set_world_label_targets(body_trainers, Vector3.ZERO)
	var calm_body: Dictionary = {}
	for lay in ov.get_world_marker_layouts(vp):
		calm_body[String(lay["id"])] = String(lay["tier"])
	ov.set_combat_engaged(true)
	var body_rect := Rect2(body_c.x - 50.0, body_c.y, 100.0, 80.0)
	var fight_body: Dictionary = {}
	var body_clear: bool = true
	for lay in ov.get_world_marker_layouts(vp):
		fight_body[String(lay["id"])] = String(lay["tier"])
		if String(lay["id"]) != "enemy_duel_0" and (lay["rect"] as Rect2).intersects(body_rect):
			body_clear = false
	ov.set_combat_engaged(false)
	_assert(String(calm_body.get("t_on_body", "")) == "near" and String(calm_body.get("t_aside", "")) == "near", "Calm: trainers in near range carry their near plate (%s)" % str(calm_body))
	_assert(body_clear and not fight_body.has("t_on_body") and not fight_body.has("ally_slot_0"), "Fight: no tag but the enemy's own sits on the enemy body (%s)" % str(fight_body))
	_assert(String(fight_body.get("t_aside", "")) == "far", "Fight: a trainer beside the fight drops to a pip (%s)" % str(fight_body))
	_assert(String(fight_body.get("enemy_duel_0", "")) == "near" or String(fight_body.get("enemy_duel_0", "")) == "mid", "Fight: the enemy keeps its name over its own body (%s)" % str(fight_body))
	ov.set_combatant_markers([], Vector3.ZERO)
	ov.set_world_label_targets([], Vector3.ZERO)

	# One feedback slot: callouts queue behind each other, a timed prompt outranks them.
	ov.reset_combat_state()
	for i in range(6):
		ov.spawn_damage_popup(Vector3.ZERO, 10 + i, "reaction", "ARC CHAIN %d" % i)
	_assert(ov.get_active_status_banner_count() == 1, "Six callouts at once still show one feedback slot")
	_assert(int(ov.get_callout_state()["queued"]) <= CombatOverlayCls.CALLOUT_QUEUE_MAX, "The callout queue is bounded")
	var slot_rects: Array = ov.get_zone_rects(vp)["bottom_center"]
	_assert(slot_rects.size() == 1, "The feedback slot is one rect over the dock (got %d)" % slot_rects.size())
	if slot_rects.size() == 1:
		var sr: Rect2 = slot_rects[0]
		var dock_budget: Rect2 = DS.hud_zone_rects(vp)["bottom_center"]
		_assert(absf(sr.get_center().x - vp.x * 0.5) <= 1.0 and sr.size.x <= dock_budget.size.x and sr.end.y <= dock_budget.position.y - 8.0, "The feedback slot is centered above the dock, no wider than it (%s)" % sr)
	ov.show_action_prompt("THERMAL SHOCKWAVE · DODGE", "SPACE", 1.2)
	var slot_now: Array[Dictionary] = ov.get_popup_screen_rects(vp)
	_assert(not slot_now.is_empty() and String(slot_now[0]["text"]) == "THERMAL SHOCKWAVE · DODGE" and String(ov.get_action_prompt().get("key", "")) == "SPACE", "A timed action prompt takes the feedback slot with its key")
	_assert(ov.get_active_status_banner_count() == 1, "The action prompt replaces the callout instead of stacking")
	ov.step_overlay(1.3)
	_assert(not bool(ov.get_action_prompt().get("active", true)), "The action prompt clears when its window ends")
	ov.reset_combat_state()
	for i in range(8):
		ov.spawn_damage_popup(Vector3.ZERO, 5 + i, "normal", "")
	_assert(ov.get_active_popup_count() == CombatOverlayCls.NUMBER_CAP, "Damage numbers are capped at %d (got %d)" % [CombatOverlayCls.NUMBER_CAP, ov.get_active_popup_count()])
	var num_overlaps: int = 0
	var num_rects: Array[Dictionary] = ov.get_popup_screen_rects(vp)
	for a in range(num_rects.size()):
		for b in range(a + 1, num_rects.size()):
			if (num_rects[a]["rect"] as Rect2).intersects(num_rects[b]["rect"] as Rect2):
				num_overlaps += 1
	_assert(num_overlaps == 0, "Damage numbers never overlap each other (got %d)" % num_overlaps)
	ov.reset_combat_state()

	# The interact cue is suppressed during a fight.
	ov.set_world_label_targets(sparse, Vector3.ZERO)
	ov.set_interact_focus_target({"id": "maya", "title": "TALK · MAYA", "action_key": "F", "world_pos": Vector3.ZERO, "height_m": 1.68})
	ov.set_combat_engaged(true)
	_assert(ov.get_interact_cue_count() == 0, "No interact cue while a fight is on")
	var fight_ids: Array[String] = []
	for lay in ov.get_world_marker_layouts(vp):
		fight_ids.append(String(lay["id"]))
	_assert(fight_ids.has("maya"), "With the cue suppressed, the target keeps its nametag")
	ov.set_combat_engaged(false)
	_assert(ov.get_interact_cue_count() == 1, "The interact cue returns when the fight ends")
	# Touch play: the world cue is a plain name plate (the touch layer's button is the action).
	ov.set_touch_mode(true)
	var touch_cue: Dictionary = ov._compute_interact_cue(vp)
	_assert(ov.get_interact_cue_count() == 1 and String(touch_cue.get("key", "?")) == "", "Touch: the world interact cue shows without a keycap")
	var desk_w: float = DS.interact_chip_size("F", String(touch_cue.get("title", ""))).x
	_assert((touch_cue["rect"] as Rect2).size.x < desk_w, "Touch: the cue plate is narrower than the keyed chip (%.0f < %.0f)" % [(touch_cue["rect"] as Rect2).size.x, desk_w])
	ov.trigger_perfect_dodge_flash(2.2)
	_assert(ov._slot_key(ov._slot_kind()) == "", "Touch: the feedback slot shows no keyboard key")
	ov.set_touch_mode(false)
	_assert(ov.get_interact_cue_count() == 1 and ov._slot_key(ov._slot_kind()) == "J", "Desktop: the cue and the counter key return")
	ov.reset_combat_state()
	ov.clear_interact_focus_target()

	root.remove_child(ov)
	ov.free()


# -----------------------------------------------------------------------------
# 3. The boss controller owns no HUD: one header, one owner
# -----------------------------------------------------------------------------

func _count_controls(node: Node) -> int:
	var n: int = 1 if (node is Control or node is CanvasLayer) else 0
	for ch in node.get_children():
		n += _count_controls(ch)
	return n


func _test_boss_controller_owns_no_hud() -> void:
	print("\n[3/4] Boss controller: state source only, zero HUD nodes...")
	var boss := CoopBossCls.new()
	boss.name = "TestBossNoHud"
	root.add_child(boss)
	var hud_pings: Array[int] = [0]
	_assert(boss.has_signal("boss_hud_changed"), "CoopBossController emits boss_hud_changed")
	if boss.has_signal("boss_hud_changed"):
		boss.boss_hud_changed.connect(func(): hud_pings[0] += 1)
	boss.spawn_boss_for_city("nyc_manhattan_lower", false)
	boss.set_allies_on_field_count(10)
	_assert(boss.is_boss_active(), "Boss spawns")
	_assert(_count_controls(boss) == 0, "CoopBossController mounts zero Control or CanvasLayer nodes (got %d)" % _count_controls(boss))
	_assert(boss.find_child("CoopBossHUDPanel", true, false) == null, "The legacy CoopBossHUDPanel is gone")
	_assert(boss.has_method("get_boss_header_state"), "CoopBossController exposes get_boss_header_state()")
	if boss.has_method("get_boss_header_state"):
		var st: Dictionary = boss.get_boss_header_state()
		_assert(bool(st.get("active", false)) and String(st.get("display_name", "")) == "BOILER-HYDRANT LEVIATHAN", "Header state names the active Kaiju")
		_assert(int(st.get("hp", 0)) == int(st.get("max_hp", -1)) and int(st.get("max_hp", 0)) >= 1200, "Header state carries HP")
		_assert((st.get("weakpoints", []) as Array).size() == 2, "Header state carries both weakpoints")
		_assert(int(st.get("allies_on_field", 0)) == 10, "Header state carries allies on field")
	_assert(hud_pings[0] >= 1, "Spawning the boss pings boss_hud_changed")
	var before: int = hud_pings[0]
	for _i in range(30):
		boss.step_combat(0.016, null)
	_assert(hud_pings[0] - before <= 2, "An idle boss does not ping the HUD every frame (%d pings in 30 frames)" % (hud_pings[0] - before))
	boss.despawn_boss()
	if boss.has_method("get_boss_header_state"):
		_assert(not bool(boss.get_boss_header_state().get("active", true)), "Despawn clears the header state")
	root.remove_child(boss)
	boss.free()


# -----------------------------------------------------------------------------
# 4. Main integration: C2 zone rects, one boss header, C4 visibility, [TAB]
# -----------------------------------------------------------------------------

func _test_main_integration() -> void:
	print("\n[4/4] MainController: C2 zone rects, single boss header, C4 visibility, [TAB]...")
	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	_assert(packed != null, "main.tscn loads cleanly")
	if packed == null:
		return
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var main := packed.instantiate() as MainCtrlCls
	root.add_child(main)
	if main.progression_store != null:
		main.progression_store.save_path = ""
		main.progression_store.reset_to_defaults(false)
	main.set_ui_screen(MainCtrlCls.SCREEN_PLAY, false)

	for need in ["get_play_hud_zone_rects", "set_play_hud_visible", "is_play_hud_visible"]:
		_assert(main.has_method(need), "MainController exposes %s()" % need)
	if not main.has_method("get_play_hud_zone_rects") or not main.has_method("set_play_hud_visible"):
		root.remove_child(main)
		main.free()
		return

	_assert(main.is_play_hud_visible() and main.hud.visible, "Play HUD is visible on the PLAY screen")

	# --- C2 zone law at both resolutions, idle then boss ---
	for vp in RESOLUTIONS:
		var tag := "main %dx%d" % [int(vp.x), int(vp.y)]
		main.hud.apply_layout_for_viewport(vp)
		_assert_zone_law(main.get_play_hud_zone_rects(vp), vp, "%s idle" % tag)

	main.coop_boss.spawn_boss_for_city("nyc_manhattan_lower", false)
	_assert(main.coop_boss.is_boss_active(), "Kaiju boss is active")
	_assert(main.hud.get_top_center_occupant() == "boss", "Boss active: the HUD shows the boss header (got '%s')" % main.hud.get_top_center_occupant())
	_assert(_count_controls(main.coop_boss) == 0, "Boss active: the boss controller still mounts zero HUD nodes")
	var header_nodes: int = 0
	for n in main.find_children("*", "Control", true, false):
		var nm := String(n.name)
		if (n as Control).is_visible_in_tree() and (nm.contains("BossHUD") or nm.contains("EncounterHeader") or nm.contains("RaidBanner") or nm.contains("PriorityEventBanner") or nm.contains("RivalPlate")):
			header_nodes += 1
	_assert(header_nodes == 1, "Boss active: exactly one boss header node is visible in the whole tree (got %d)" % header_nodes)
	for vp in RESOLUTIONS:
		var tag := "main %dx%d" % [int(vp.x), int(vp.y)]
		main.hud.apply_layout_for_viewport(vp)
		var zones: Dictionary = main.get_play_hud_zone_rects(vp)
		_assert_zone_law(zones, vp, "%s boss" % tag)
		if (zones.get("top_center", []) as Array).size() == 1:
			_assert((zones["top_center"][0] as Rect2).size.y <= DS.BOSS_HEADER.y + 0.01, "%s boss: header height within the system boss header" % tag)
	var hstrs: Dictionary = main.hud.get_encounter_header().get_display_strings()
	_assert(String(hstrs.get("name", "")) == "BOILER-HYDRANT LEVIATHAN", "Boss header is fed by the live boss (name '%s')" % String(hstrs.get("name", "")))
	var wp_ids: Array = main.hud.get_encounter_header().get_weakpoint_ids()
	if wp_ids.size() == 2:
		main.hud.get_encounter_header().press_weakpoint(1)
		_assert(main.coop_boss.get_active_weakpoint_id() == String(wp_ids[1]), "Pressing a header weakpoint retargets the boss weakpoint")
	main.coop_boss.despawn_boss()
	_assert(main.hud.get_top_center_occupant() != "boss", "Boss gone: the boss header leaves the slot")
	# The raid victory alert copy fits beside its action: the Kaiju's name and a short result line.
	main.coop_boss._last_victory_summary = {"display_name": "Boiler-Hydrant Leviathan", "reward_xp": 420, "patina_reward": "Copper Patina", "top_contributors": [{"callsign": "Glendon", "damage": 1840}]}
	main.coop_boss._victory_banner_timer = 6.0
	var vic: Dictionary = main.coop_boss.get_victory_hud_state()
	_assert(String(vic.get("title", "")) == "BOILER-HYDRANT LEVIATHAN" and String(vic.get("subtitle", "")) == "Defeated · +420 XP", "Raid victory alert: name and a short result line ('%s' / '%s')" % [String(vic.get("title", "")), String(vic.get("subtitle", ""))])
	_assert(String(vic.get("reward", "")) == "COPPER PATINA" and String(vic.get("mvp", "")) == "MVP GLENDON 1840", "Raid victory: the reward and the top contributor ride as fields for the callout slot")
	main.coop_boss._victory_banner_timer = 0.0
	main.coop_boss._last_victory_summary = {}

	# --- [F] dedupe is driven end to end ---
	var cam: Camera3D = main.player.get_camera()
	var ahead: Vector3 = cam.global_position - cam.global_transform.basis.z * 6.0 - Vector3(0.0, 2.0, 0.0)
	main.combat_overlay.set_interact_focus_target({"id": "maya", "title": "TALK · MAYA", "action_key": "F", "world_pos": ahead, "height_m": 1.68})
	main.sync_play_hud_layout()
	main.hud.show_interact_prompt("[F] TALK · MAYA")
	_assert(main.combat_overlay.get_interact_cue_count() == 1, "Main: a target ahead of the camera carries the one world [F] cue")
	_assert(String(main.hud.get_contextual_prompt().get("keycap", "")) != "F", "Main: an active world [F] cue suppresses the bottom [F] prompt")
	# A target behind the camera has no world cue, so the HUD prompt is the one [F] line instead.
	var behind: Vector3 = cam.global_position + cam.global_transform.basis.z * 6.0
	main.combat_overlay.set_interact_focus_target({"id": "maya", "title": "TALK · MAYA", "action_key": "F", "world_pos": behind, "height_m": 1.68})
	main.sync_play_hud_layout()
	main.hud.show_interact_prompt("[F] TALK · MAYA")
	_assert(main.combat_overlay.get_interact_cue_count() == 0 and String(main.hud.get_contextual_prompt().get("keycap", "")) == "F", "Main: with the target off screen the HUD prompt carries the one [F] line")
	main.hud.hide_interact_prompt()
	main.combat_overlay.clear_interact_focus_target()
	main.sync_play_hud_layout()
	# No interact cue while an encounter header is up (round 1 P1-4): main feeds the rule each frame.
	var main_src: String = FileAccess.get_file_as_string("res://scenes/main_controller.gd")
	# Trainers draw no tag of their own in 3D, on any screen (round 2: a 3D tag showed on the title).
	var tr_mgr: Node = main._get_active_city_trainers()
	var tr_src: String = FileAccess.get_file_as_string("res://world/nyc_npc_trainers.gd")
	var tags_hidden: bool = tr_mgr != null and tr_mgr.trainers.size() > 0 and tr_src.contains("_apply_3d_nametag_enabled(rec, false)") and tr_src.contains("_apply_3d_nametag_enabled(v_rec, false)")
	if tr_mgr != null:
		for tr in tr_mgr.trainers:
			for key in ["nametag_backdrop", "nametag_main", "nametag_accent"]:
				var tag_n: Node3D = (tr as Dictionary).get(key, null)
				if tag_n != null and is_instance_valid(tag_n) and tag_n.visible:
					tags_hidden = false
	_assert(tags_hidden, "Trainers: every 3D nametag node is hidden from the moment the trainer is built")
	_assert(main_src.contains("top_occ == \"boss\" or top_occ == \"rival\"") and main_src.contains("combat_overlay.set_combat_engaged(fight_on)"), "Main: an encounter header in top-center counts as a fight for the cue and the prompt")
	main.combat_overlay.set_interact_focus_target({"id": "maya", "title": "TALK · MAYA", "action_key": "F", "world_pos": ahead, "height_m": 1.68})
	main.combat_overlay.set_combat_engaged(true)
	_assert(main.combat_overlay.get_interact_cue_count() == 0, "Main: no world cue while the fight flag is up")
	main.combat_overlay.set_combat_engaged(false)
	main.combat_overlay.clear_interact_focus_target()
	# Street barks are cut (round 1 P1-6): a bark request shows no bare world text.
	if main.pedestrian_crowd != null and not main.pedestrian_crowd.agents.is_empty():
		main.pedestrian_crowd._show_speech_bubble(main.pedestrian_crowd.agents[0], "Hydrant pressure is shaking the Arch", "rumor", 3.6)
		# The per-frame step must keep it hidden too while the timer runs.
		main.pedestrian_crowd._step_agent_speech_bubble(main.pedestrian_crowd.agents[0], 0.016, main.pedestrian_crowd.agents[0]["pos"] as Vector3)
		_assert(float(main.pedestrian_crowd.agents[0]["bubble_timer"]) > 0.0, "World: the bark timer still runs for the walker state logic")
	var bark_shown: bool = false
	for bubble in main.find_children("StreetSpeechBubble", "", true, false):
		bark_shown = bark_shown or (bubble as Node3D).visible
	_assert(not bark_shown, "World: no street bark draws bare text over the city")
	var key_hint_main := RegEx.new()
	key_hint_main.compile("\"[^\"]*\\[[A-Z0-9]{1,6}\\][^\"]*\"")
	# Tag anchor follows the creature's measured height (round 1 P1-3).
	var squad_cls: GDScript = load("res://combat/squad_ai_controller.gd")
	var probe := Node3D.new()
	main.add_child(probe)
	probe.global_position = Vector3(3.0, 0.0, 3.0)
	var probe_arrays: Array = []
	probe_arrays.resize(Mesh.ARRAY_MAX)
	probe_arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.3, 0.0, 0.0), Vector3(0.3, 0.0, 0.0), Vector3(0.0, 0.6, 0.0)])
	var probe_am := ArrayMesh.new()
	probe_am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, probe_arrays)
	var probe_mesh := MeshInstance3D.new()
	probe_mesh.mesh = probe_am
	probe.add_child(probe_mesh)
	var probe_h: float = squad_cls.measure_body_height_m(probe)
	_assert(is_equal_approx(probe_h, 0.6), "A 0.6 m creature measures 0.6 m (%.2f)" % probe_h)
	var tag_y: float = main.combat_overlay.marker_anchor_world({"world_pos": probe.global_position, "height_m": probe_h}).y
	var over_top: float = tag_y - (probe.global_position.y + probe_h)
	_assert(over_top > 0.0 and over_top <= 0.4, "A small creature's tag anchor sits within 0.4 m above its top (%.2f m)" % over_top)
	_assert(is_equal_approx(main.combat_overlay.marker_anchor_world({"world_pos": Vector3(0.0, 1.38, 0.0)}).y, 1.38), "Without a measured height the fixed anchor is kept")
	var ally_fields: bool = true
	var ally_measured: int = 0
	var ally_markers: Array[Dictionary] = main.squad_ai.get_ally_combatant_markers()
	for ally_raw in ally_markers:
		ally_fields = ally_fields and ally_raw.has("height_m")
		if float(ally_raw.get("height_m", 0.0)) > 0.0:
			ally_measured += 1
	_assert(ally_fields, "Every squad marker carries height_m (%d of %d measured)" % [ally_measured, ally_markers.size()])
	probe.queue_free()
	_assert(not FileAccess.get_file_as_string("res://scenes/world_city_coordinator.gd").contains("push_side_event_feed(\"Portal"), "Portal status is not a ticker line: the ticker keeps the location at rest")
	# World signs and PvP calls carry no bracket key and no long dash at the source.
	for rel in ["world/battle_court_controller.gd", "combat/pvp_match_controller.gd"]:
		var sign_bad: Array[String] = []
		var sign_no: int = 0
		for line in FileAccess.get_file_as_string("res://" + rel).split("\n"):
			sign_no += 1
			var sign_code: String = line.strip_edges()
			if sign_code.begins_with("#"):
				continue
			if key_hint_main.search(sign_code) != null or (sign_code.contains("\"") and sign_code.contains(char(0x2014))):
				sign_bad.append("L%d" % sign_no)
		_assert(sign_bad.is_empty(), "%s: no bracket key or long dash in a string (%s)" % [rel, ", ".join(PackedStringArray(sign_bad))])

	# --- C4: one call hides and shows the entire Play HUD ---
	main.hud.apply_layout_for_viewport(RESOLUTIONS[0])
	main.set_play_hud_visible(false, &"test")
	_assert(not main.is_play_hud_visible(), "C4: is_play_hud_visible() is false after hiding")
	_assert(not main.hud.visible, "C4: the HUD layer is hidden")
	_assert(not main.combat_overlay_layer.visible, "C4: the combat feedback layer is hidden")
	_assert(not main.mobile_touch_layer.visible, "C4: the touch controls layer is hidden")
	var hidden_total: int = 0
	var hidden_zones: Dictionary = main.get_play_hud_zone_rects(RESOLUTIONS[0])
	for k in hidden_zones.keys():
		hidden_total += (hidden_zones[k] as Array).size()
	_assert(hidden_total == 0, "C4: a hidden Play HUD reports zero zone rects (got %d)" % hidden_total)
	main.set_play_hud_visible(true, &"test")
	_assert(main.is_play_hud_visible() and main.hud.visible and main.combat_overlay_layer.visible and main.mobile_touch_layer.visible, "C4: one call restores every Play HUD layer")

	# Two independent hiders do not stomp each other.
	main.set_play_hud_visible(false, &"nav")
	main.set_play_hud_visible(false, &"dialogue")
	main.set_play_hud_visible(true, &"nav")
	_assert(not main.hud.visible, "C4: the HUD stays hidden while another reason still holds it")
	main.set_play_hud_visible(true, &"dialogue")
	_assert(main.hud.visible, "C4: the HUD returns once every reason is released")

	# --- Photo mode: every exit path hands the Play HUD back whole, overlay processing included ---
	_assert(main.combat_overlay.is_processing(), "Photo: the combat overlay processes while the Play HUD shows")
	main._set_photo_mode_active(true)
	_assert(main.photo_mode_active and not main.is_play_hud_visible() and not main.hud.visible, "Photo: entering photo mode hides the Play HUD")
	_assert(not main.combat_overlay.is_processing(), "Photo: the combat overlay stops processing while hidden")
	# The usual exit: the photo controller closes itself (its own P or ESC handler) and only signals.
	main.photo_mode_ctrl.close_photo_mode()
	_assert(not main.photo_mode_active and main.is_play_hud_visible() and main.hud.visible and main.combat_overlay_layer.visible, "Photo: the controller's own close restores the Play HUD")
	_assert(main.combat_overlay.is_processing() == main.is_play_hud_visible(), "Photo: after the controller's own close the overlay processes again (processing %s, visible %s)" % [main.combat_overlay.is_processing(), main.is_play_hud_visible()])
	main._set_photo_mode_active(true)
	main._set_photo_mode_active(false)
	_assert(main.hud.visible and main.combat_overlay.is_processing() == main.is_play_hud_visible(), "Photo: the toggle exit restores the overlay too")
	# A photo exit under another hider must not un-hide the HUD.
	main.set_play_hud_visible(false, &"test")
	main._set_photo_mode_active(true)
	main.photo_mode_ctrl.close_photo_mode()
	_assert(not main.hud.visible and not main.combat_overlay_layer.visible and main.combat_overlay.is_processing() == main.is_play_hud_visible(), "Photo: closing photo mode keeps the HUD hidden while another reason holds it")
	main.set_play_hud_visible(true, &"test")
	_assert(main.hud.visible and main.combat_overlay.is_processing(), "Photo: the HUD returns once that reason is released")
	# Photo mode keeps HUD-like 3D markers out of the frame and puts them back on exit.
	# A marker family with no node in the scene right now is staged, so each family is checked.
	var staged_families: Array[Node] = []
	for marker_name in main.PHOTO_HIDDEN_MARKER_NODES:
		if main.find_children(String(marker_name), "", true, false).is_empty():
			var fam_holder := Node3D.new()
			main.add_child(fam_holder)
			var fam_node := Node3D.new()
			fam_node.name = String(marker_name)
			fam_node.add_child(MeshInstance3D.new())
			fam_holder.add_child(fam_node)
			staged_families.append(fam_holder)
	var marker_nodes: Array[VisualInstance3D] = []
	for marker_name in main.PHOTO_HIDDEN_MARKER_NODES:
		for found in main.find_children(String(marker_name), "", true, false):
			if found is VisualInstance3D:
				marker_nodes.append(found as VisualInstance3D)
			for sub in (found as Node).find_children("*", "VisualInstance3D", true, false):
				marker_nodes.append(sub as VisualInstance3D)
	var layers_before: Array[int] = []
	for mn in marker_nodes:
		layers_before.append(int(mn.layers))
	main._set_photo_mode_active(true)
	var parked_all: bool = not marker_nodes.is_empty()
	for mn in marker_nodes:
		parked_all = parked_all and int(mn.layers) == 0
	_assert(parked_all and main.get_photo_parked_marker_count() == marker_nodes.size(), "Photo: all %d world marker visuals leave the frame (parked %d)" % [marker_nodes.size(), main.get_photo_parked_marker_count()])
	# Each marker family in the scene is parked on its own, not just the union.
	var families_seen: int = 0
	var families_ok: bool = true
	for marker_name in main.PHOTO_HIDDEN_MARKER_NODES:
		var fam: Array[VisualInstance3D] = []
		for found in main.find_children(String(marker_name), "", true, false):
			if found is VisualInstance3D:
				fam.append(found as VisualInstance3D)
			for sub in (found as Node).find_children("*", "VisualInstance3D", true, false):
				fam.append(sub as VisualInstance3D)
		if fam.is_empty():
			continue
		families_seen += 1
		for vis in fam:
			families_ok = families_ok and int(vis.layers) == 0
	_assert(families_seen == main.PHOTO_HIDDEN_MARKER_NODES.size() and families_ok, "Photo: every marker family has at least one node and all of them are parked (%d of %d families, %d staged)" % [families_seen, main.PHOTO_HIDDEN_MARKER_NODES.size(), staged_families.size()])
	# A marker that spawns while photo mode is open is parked as it enters the tree.
	var late_holder := Node3D.new()
	main.add_child(late_holder)
	var late_halo := Node3D.new()
	late_halo.name = "InteractHalo"
	var late_vis := MeshInstance3D.new()
	late_halo.add_child(late_vis)
	late_holder.add_child(late_halo)
	_assert(int(late_vis.layers) == 0, "Photo: a marker spawned while photo mode is open is parked")
	main.photo_mode_ctrl.close_photo_mode()
	_assert(int(late_vis.layers) != 0, "Photo: the late marker gets its render layers back on exit")
	late_holder.queue_free()
	var restored_all: bool = main.get_photo_parked_marker_count() == 0
	for i in range(marker_nodes.size()):
		restored_all = restored_all and int(marker_nodes[i].layers) == layers_before[i] and layers_before[i] != 0
	_assert(restored_all, "Photo: every world marker returns with its own render layers on exit")
	for fam_holder in staged_families:
		fam_holder.queue_free()

	# --- Raid victory alert: its primary action reaches the boss controller's group photo ---
	var photo_reqs: Array = []
	var on_photo := func(): photo_reqs.append(true)
	main.coop_boss.raid_group_photo_requested.connect(on_photo)
	main.hud.show_priority_banner("kaiju_victory", "victory", "KAIJU DOWN", "Raid clear", "P", "GROUP PHOTO", "", "", 8.0, {})
	_assert(String(main.hud.get_active_priority_banner().get("id", "")) == "kaiju_victory", "Victory: the raid result is the HUD alert")
	main.hud.priority_banner_action.emit("kaiju_victory", "secondary", {})
	_assert(photo_reqs.is_empty() and main.hud.get_active_priority_banner().is_empty(), "Victory: a non-primary action only dismisses the alert")
	main.hud.show_priority_banner("kaiju_victory", "victory", "KAIJU DOWN", "Raid clear", "P", "GROUP PHOTO", "", "", 8.0, {})
	main.hud.priority_banner_action.emit("kaiju_victory", "primary", {})
	_assert(photo_reqs.size() == 1, "Victory: the alert's primary action requests the raid group photo (got %d)" % photo_reqs.size())
	_assert(main.hud.get_active_priority_banner().is_empty(), "Victory: acting on the alert clears it")
	main.coop_boss.raid_group_photo_requested.disconnect(on_photo)
	if main.photo_mode_active:
		main._set_photo_mode_active(false)

	# --- Rally: the community event owns no widgets; the HUD alert carries the countdown ---
	main.hud.clear_priority_banner()
	main.community_event.start_community_event("nyc_manhattan_lower", false, false)
	_assert(main.community_event.get_phase_name() == "RALLY", "Community event starts in RALLY")
	_assert(_count_controls(main.community_event) == 0, "CommunityEventController mounts zero Control or CanvasLayer nodes (got %d)" % _count_controls(main.community_event))
	var rally: Dictionary = main.community_event.get_rally_hud_state()
	_assert(bool(rally.get("active", false)) and int(rally.get("seconds_left", 0)) > 0, "Rally state is published for the HUD (%s)" % str(rally))
	var rally_alert: Dictionary = main.hud.get_active_priority_banner()
	_assert(String(rally_alert.get("id", "")) == "kaiju_raid" and String(rally_alert.get("secondary_key", "")) == "X", "Rally: the HUD alert is the rally notice with ENGAGE as second action (%s)" % str(rally_alert.get("id", "")))
	_assert(main.hud.get_top_center_occupant() == "alert" and (main.get_play_hud_zone_rects(RESOLUTIONS[0])["top_center"] as Array).size() == 1, "Rally: the alert is the one top-center occupant")
	var rally_w: Variant = main.hud.find_child("AlertBanner", true, false)
	var detail_before: String = String(rally_w.subtitle_text) if rally_w != null else ""
	for _i in range(6):
		main.community_event.step_event(0.25)
	_assert(rally_w != null and String(rally_w.subtitle_text) != detail_before and String(rally_w.subtitle_text).contains("rally in "), "Rally: the countdown updates the alert's detail line ('%s' then '%s')" % [detail_before, String(rally_w.subtitle_text) if rally_w != null else ""])
	main.hud.priority_banner_action.emit("kaiju_raid", "secondary", {})
	_assert(main.community_event.get_phase_name() == "ACTIVE_RAID", "Rally: the alert's second action starts the raid (phase %s)" % main.community_event.get_phase_name())
	_assert(not bool(main.community_event.get_rally_hud_state().get("active", true)), "Rally state clears when the raid starts")
	main.community_event.cancel_event()
	if main.coop_boss.is_boss_active():
		main.coop_boss.despawn_boss()
	main.hud.set_boss_header_state({"active": false})
	main.hud.clear_priority_banner()

	# --- Copy rules for every HUD string in the coordination files (S8) ---
	var banned_chars: Array[String] = [char(0x2014), char(0x2726), char(0x00D7), char(0x25B8), char(0x2713), char(0x25CF), char(0x2605), char(0x2022)]
	var key_hint := RegEx.new()
	key_hint.compile("\"[^\"]*\\[[A-Z0-9]{1,6}\\][^\"]*\"")
	for rel in ["scenes/main_controller.gd", "scenes/combat_encounter_coordinator.gd", "scenes/world_city_coordinator.gd", "scenes/room_multiplayer_coordinator.gd", "combat/coop_boss_controller.gd", "combat/community_event_controller.gd"]:
		var src: String = FileAccess.get_file_as_string("res://" + rel)
		_assert(not src.is_empty(), "%s is readable" % rel)
		var bad: Array[String] = []
		var line_no: int = 0
		for line in src.split("\n"):
			line_no += 1
			var code: String = line.strip_edges()
			if code.begins_with("#"):
				continue
			var hit: bool = key_hint.search(code) != null
			for ch in banned_chars:
				if code.contains(ch):
					hit = true
			if hit:
				bad.append("L%d" % line_no)
		_assert(bad.is_empty(), "%s: no long dash, symbol icon or bracket key in a string (%s)" % [rel, ", ".join(PackedStringArray(bad))])
		var xp_toasts: Array[String] = []
		line_no = 0
		for line in src.split("\n"):
			line_no += 1
			if (line.contains("show_toast(") or line.contains("push_side_event_feed(") or line.contains("push_ticker_event(")) and line.contains(" XP"):
				xp_toasts.append("L%d" % line_no)
		_assert(xp_toasts.is_empty(), "%s: no reward line goes to the ticker (%s)" % [rel, ", ".join(PackedStringArray(xp_toasts))])

	# --- [TAB] navigation overlay hides the Play HUD and restores it on close ---
	main.open_director("activities")
	_assert(main.director_overlay != null and main.director_overlay.is_open(), "[TAB] opens the navigation overlay")
	_assert(not main.is_play_hud_visible() and not main.hud.visible and not main.combat_overlay_layer.visible, "[TAB] open: the Play HUD is fully hidden")
	main.close_director()
	_assert(main.is_play_hud_visible() and main.hud.visible and main.combat_overlay_layer.visible, "[TAB] close: the Play HUD is restored")

	# Leaving PLAY hides the HUD regardless of reasons.
	main.set_ui_screen(MainCtrlCls.SCREEN_MAP, false)
	_assert(not main.is_play_hud_visible() and not main.hud.visible, "Leaving PLAY hides the Play HUD")
	main.set_ui_screen(MainCtrlCls.SCREEN_PLAY, false)
	_assert(main.is_play_hud_visible() and main.hud.visible, "Returning to PLAY shows the Play HUD")

	root.remove_child(main)
	main.free()
	_main_orphans_before = orphans_before
