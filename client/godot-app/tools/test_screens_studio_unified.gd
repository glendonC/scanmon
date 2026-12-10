extends SceneTree
# ui-system: unified
## Lane screens-studio: headless suite for the unified 3D Studio (InspectionScreen) and its parts.
##
## At 1280x800 and 1720x720:
##   - the studio instantiates and frees with 0 orphan nodes
##   - set_tab reaches all four tabs (and every alias), and the tab bar follows
##   - no visible control extends past the viewport (scrolled content excepted)
##   - no two chrome panels intersect (header, anatomy toggle, dock, toast, docked panel)
##   - the creature's projected bounds sit clear of every chrome panel and fill the stage
##   - no anatomy callout rect intersects another callout or any chrome panel
##   - no ScanmonPillButton or retired studio widget remains; one tab bar, one list row family
##   - evolve and equip actions still work (stage evolve, sidegrade attune and revert)
##   - every studio file carries the unified marker
##
## Run: /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_screens_studio_unified.gd

const InspectionScreenCls = preload("res://ui/inspection_screen.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const DS = preload("res://ui/design_system.gd")
const UIKitCls = preload("res://ui/ui_theme_kit.gd")

const TMP_SAVE_PATH: String = "user://test_screens_studio_unified_tmp.json"
const MARKER: String = "# ui-system: unified"
const STUDIO_FILES: Array[String] = [
	"res://ui/inspection_screen.gd",
	"res://ui/evolution_stage_panel.gd",
	"res://ui/stat_radar_widget.gd",
	"res://ui/affinity_matrix_widget.gd",
	"res://ui/ability_constellation.gd",
	"res://ui/studio_vfx_rig.gd",
]
const RESOLUTIONS: Array[Vector2] = [Vector2(1280, 800), Vector2(1720, 720)]
const RETIRED_SCRIPTS: Array[String] = ["scanmon_pill_button.gd"]

var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []
var _golden: Array = []


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		push_error("[FAIL] " + msg)


func _initialize() -> void:
	_run.call_deferred()


func _cleanup_tmp_save() -> void:
	var abs_p: String = ProjectSettings.globalize_path(TMP_SAVE_PATH)
	if FileAccess.file_exists(abs_p):
		DirAccess.remove_absolute(abs_p)


func _run() -> void:
	var t0_us: int = Time.get_ticks_usec()
	print("=================================================================")
	print("Lane screens-studio: unified 3D Studio suite")
	print("=================================================================")
	_cleanup_tmp_save()
	_golden = Assembler.load_golden_blueprints()
	_assert(_golden.size() >= 4, "golden blueprints load (%d)" % _golden.size())

	_test_markers()
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for res in RESOLUTIONS:
		await _test_resolution(res)
	await _test_actions()
	for _i in range(4):
		await process_frame
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if orphans_after > orphans_before:
		Node.print_orphan_nodes()
	_assert(orphans_after <= orphans_before, "studio frees with 0 orphan nodes (before=%d, after=%d)" % [orphans_before, orphans_after])
	_cleanup_tmp_save()

	var elapsed_ms: float = float(Time.get_ticks_usec() - t0_us) / 1000.0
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


func _test_markers() -> void:
	print("\n[1] Unified marker on every studio file")
	for path in STUDIO_FILES:
		var fa := FileAccess.open(path, FileAccess.READ)
		_assert(fa != null, "%s opens" % path)
		if fa == null:
			continue
		var lines: PackedStringArray = fa.get_as_text().split("\n")
		fa.close()
		var marked := false
		for i in range(mini(5, lines.size())):
			if lines[i].strip_edges() == MARKER:
				marked = true
		_assert(marked, "%s carries '%s' in its first 5 lines" % [path, MARKER])


func _make_screen(res: Vector2, store: ProgressionStoreCls) -> InspectionScreenCls:
	var scr := InspectionScreenCls.new()
	scr.name = "StudioUnderTest"
	root.add_child(scr)
	scr.set_anchors_preset(Control.PRESET_TOP_LEFT)
	scr.position = Vector2.ZERO
	scr.size = res
	scr.set_progression_store(store)
	scr.set_blueprints(_golden, 0)
	return scr


func _settle(frames: int = 4) -> void:
	for _i in range(frames):
		await process_frame


func _free_screen(scr: Node) -> void:
	if scr != null and is_instance_valid(scr):
		root.remove_child(scr)
		scr.free()


func _test_resolution(res: Vector2) -> void:
	var tag := "%dx%d" % [int(res.x), int(res.y)]
	print("\n[2] Layout at %s" % tag)
	var store := ProgressionStoreCls.new(TMP_SAVE_PATH, false)
	var scr := _make_screen(res, store)
	await _settle(6)
	var vp := Rect2(Vector2.ZERO, res)

	# Tabs: every alias reaches its tab, the tab bar follows, exactly one page shows.
	var aliases := {
		"OVERVIEW": "SUMMARY", "SUMMARY": "SUMMARY",
		"ABILITIES": "MOVES", "MOVES": "MOVES",
		"ANATOMY": "ORIGIN", "ORIGIN": "ORIGIN",
		"INDEX": "DEX", "DEX": "DEX",
	}
	for alias in aliases.keys():
		scr.set_tab(alias)
		var want: String = aliases[alias]
		_assert(scr.get_current_tab() == alias, "%s set_tab(%s) reports %s" % [tag, alias, alias])
		_assert(scr.get_canonical_tab() == want, "%s set_tab(%s) lands on %s" % [tag, alias, want])
		_assert(scr.get_tab_bar().get_active_tab() == want, "%s tab bar underline follows %s" % [tag, want])
		var shown: int = 0
		for t_id in InspectionScreenCls.TAB_ORDER:
			var page: Control = scr.get_tab_page(t_id)
			if page != null and page.visible:
				shown += 1
		_assert(shown == 1 and scr.get_tab_page(want).visible, "%s exactly one page visible for %s" % [tag, want])

	# The stage toggle is not a second ANATOMY tab: its caption matches no tab label.
	var toggle: Node = scr.find_child("AnatomyToggle", true, false)
	_assert(toggle is DS.DSButton, "%s the stage toggle is a DSButton" % tag)
	if toggle is DS.DSButton:
		var cap: String = String((toggle as DS.DSButton).caption).to_upper()
		var clash: bool = false
		for t_id in InspectionScreenCls.TAB_ORDER:
			if String(InspectionScreenCls.TAB_LABELS[t_id]).to_upper() == cap:
				clash = true
		_assert(not clash and not cap.is_empty(), "%s the stage toggle caption (%s) is not a tab name" % [tag, cap])
	# The panel scroll keeps a 16 px quiet band under its fade, so no line is cut on the edge.
	var tab_scroll: Node = scr.find_child("DrawerTabScroll", true, false)
	_assert(tab_scroll is DS.FadedScroll and is_equal_approx((tab_scroll as DS.FadedScroll).bottom_inset_px, 16.0), "%s the panel scroll has a 16 px bottom inset" % tag)

	for tab in ["SUMMARY", "MOVES", "ANATOMY", "DEX"]:
		scr.set_tab(tab)
		await _settle(3)
		_check_tree_bounds(scr, vp, "%s %s" % [tag, tab])
		var chrome: Dictionary = scr.get_chrome_rects()
		_check_chrome(chrome, vp, "%s %s" % [tag, tab])
		var creature: Rect2 = scr.get_creature_screen_rect()
		_assert(creature.size.x > 40.0 and creature.size.y > 40.0, "%s %s creature projects onto the stage (%s)" % [tag, tab, str(creature)])
		# Anatomy pulls the camera back to make room for the callout columns.
		var fill_min: float = 0.28 if tab == "ANATOMY" else 0.36
		_assert(creature.size.y >= res.y * fill_min, "%s %s creature fills the stage (h %.0f of %.0f)" % [tag, tab, creature.size.y, res.y])
		for key in chrome.keys():
			var r: Rect2 = chrome[key]
			_assert(not r.intersects(creature), "%s %s creature is clear of %s (%s vs %s)" % [tag, tab, key, str(creature), str(r)])

	# Anatomy callouts: across specimens and yaws, plates never touch each other, the chrome or the
	# creature, and no leader crosses another plate.
	scr.set_tab("ANATOMY")
	for spec_i in range(mini(4, _golden.size())):
		scr.show_specimen(spec_i, false)
		# Let the mount squash settle in real time; the 10 Hz anatomy refresh refits behind it.
		await create_timer(0.8).timeout
		for yaw_i in range(5):
			scr.set_studio_orbit(InspectionScreenCls.ORBIT_HOME_YAW + float(yaw_i - 2) * 0.2)
			await _settle(2)
			_check_callouts(scr, vp, "%s spec %d yaw %d" % [tag, spec_i, yaw_i])
	scr.show_specimen(0, false)
	scr.set_tab("SUMMARY")
	_assert(is_equal_approx(scr._anatomy_pull, 1.0), "%s leaving anatomy restores the normal framing" % tag)

	# Structure: one tab bar, one row family, no retired widgets.
	var counts := {"tab_bars": 0, "pill": 0, "ds_buttons": 0, "list_rows": 0, "plain_buttons": 0}
	_walk_counts(scr, counts)
	_assert(int(counts["tab_bars"]) == 1, "%s exactly one DSTabBar (%d)" % [tag, int(counts["tab_bars"])])
	_assert(int(counts["pill"]) == 0, "%s no ScanmonPillButton under the studio" % tag)
	_assert(int(counts["plain_buttons"]) == 0, "%s no unstyled Button under the studio (%d)" % [tag, int(counts["plain_buttons"])])
	_assert(int(counts["ds_buttons"]) >= 9, "%s studio actions are DSButtons (%d)" % [tag, int(counts["ds_buttons"])])
	_assert(scr.get_dex_rows().size() >= 4, "%s dex roster lists every specimen" % tag)
	var rows_ok := true
	for row in scr.get_dex_rows():
		if not (row is DS.DSListRow):
			rows_ok = false
	for mr in scr._move_rows:
		if not (mr is DS.DSListRow):
			rows_ok = false
	_assert(rows_ok, "%s dex rows and move rows share DSListRow" % tag)
	var bad_nouns: Array[String] = []
	for bp in _golden:
		var noun: String = InspectionScreenCls._origin_noun(bp)
		var words := noun.split(" ", false)
		if words.is_empty() or words[words.size() - 1].length() < 3 or noun.contains(" with"):
			bad_nouns.append(noun)
	_assert(bad_nouns.is_empty(), "%s origin nouns are whole words, no clipped tails (%s)" % [tag, ", ".join(bad_nouns)])

	_free_screen(scr)
	await _settle(2)


func _check_tree_bounds(node: Node, vp: Rect2, tag: String) -> void:
	var bad: Array[String] = []
	_collect_out_of_bounds(node, vp, bad)
	_assert(bad.is_empty(), "%s no control extends past the viewport %s" % [tag, ", ".join(bad.slice(0, 4))])


func _collect_out_of_bounds(node: Node, vp: Rect2, bad: Array[String]) -> void:
	if node is ScrollContainer or node is SubViewportContainer:
		var sc := node as Control
		if sc.is_visible_in_tree() and not vp.grow(1.0).encloses(sc.get_global_rect()):
			bad.append(String(sc.name))
		return
	if node is Control:
		var c := node as Control
		if not c.is_visible_in_tree():
			return
		if c.size.x > 0.5 and c.size.y > 0.5 and not vp.grow(1.0).encloses(c.get_global_rect()):
			bad.append("%s %s" % [c.name, str(c.get_global_rect())])
	for ch in node.get_children():
		_collect_out_of_bounds(ch, vp, bad)


func _check_chrome(chrome: Dictionary, vp: Rect2, tag: String) -> void:
	for k in ["header", "anatomy_toggle", "dock", "panel"]:
		_assert(chrome.has(k), "%s chrome %s is visible" % [tag, k])
	var keys: Array = chrome.keys()
	for i in range(keys.size()):
		var a: Rect2 = chrome[keys[i]]
		_assert(vp.encloses(a), "%s %s inside the viewport" % [tag, keys[i]])
		for j in range(i + 1, keys.size()):
			var b: Rect2 = chrome[keys[j]]
			_assert(not a.grow(float(DS.SPACE_SM) - 1.0).intersects(b), "%s %s and %s keep 8 px apart (%s vs %s)" % [tag, keys[i], keys[j], str(a), str(b)])


func _walk_counts(node: Node, counts: Dictionary) -> void:
	if node is DS.DSTabBar:
		counts["tab_bars"] = int(counts["tab_bars"]) + 1
	if node is DS.DSButton:
		counts["ds_buttons"] = int(counts["ds_buttons"]) + 1
	if node is Button and not (node is DS.DSCloseButton):
		counts["plain_buttons"] = int(counts["plain_buttons"]) + 1
	var scr: Script = node.get_script()
	if scr != null:
		for retired in RETIRED_SCRIPTS:
			if scr.resource_path.ends_with(retired):
				counts["pill"] = int(counts["pill"]) + 1
	for ch in node.get_children():
		_walk_counts(ch, counts)


func _test_actions() -> void:
	print("\n[3] Evolve and equip actions")
	_cleanup_tmp_save()
	var store := ProgressionStoreCls.new(TMP_SAVE_PATH, false)
	var scr := _make_screen(Vector2(1280, 800), store)
	await _settle(4)

	# Stage evolve through the evolution card's DSButton.
	var stage_events: Array = []
	scr.specimen_stage_evolved.connect(func(idx: int, _bp: Dictionary, st: int, _title: String):
		stage_events.append({"idx": idx, "stage": st})
	)
	var sid: String = String(_golden[0].get("species_id", ""))
	store.add_species_xp(sid, 100000, false)
	scr.show_specimen(0, false)
	var evo_panel = scr._evo_stage_panel
	_assert(evo_panel != null and bool(evo_panel.get_evolution_status().get("can_evolve", false)), "evolution card reports can_evolve with enough XP")
	var evo_btn = evo_panel.get_evolve_button()
	_assert(evo_btn is DS.DSButton and not evo_btn.disabled, "evolve control is an enabled DSButton")
	evo_btn.pressed.emit()
	_assert(stage_events.size() == 1 and int(stage_events[0]["stage"]) == 2, "pressing evolve advances to stage II and emits specimen_stage_evolved")

	# Moves list view lists both sidegrades as rows of the same family; a press opens the graph.
	scr.set_tab("MOVES")
	scr.set_moves_view_mode(false)
	await _settle(2)
	_assert(scr._sidegrade_rows.size() == 2 and scr._sidegrade_rows[0].is_visible_in_tree(), "moves list view shows two sidegrade rows")
	_assert(scr._sidegrade_rows[0].move_name == "Kiln Steam Vent" and scr._sidegrade_rows[0].slot_tag.contains("XP"), "sidegrade row names the sidegrade and its cost (%s, %s)" % [scr._sidegrade_rows[0].move_name, scr._sidegrade_rows[0].slot_tag])
	scr._sidegrade_rows[0].move_clicked.emit(4)
	_assert(scr._moves_show_graph and scr.get_constellation().get_selected_node().get("index", -1) == 4, "pressing a sidegrade row opens the graph on that sidegrade")
	_assert(not scr._sidegrade_rows[0].is_visible_in_tree(), "graph view hides the sidegrade rows")

	# Sidegrade attune and revert through the constellation's attune DSButton.
	scr.set_moves_view_mode(true)
	var evolved: Array = []
	scr.specimen_evolved.connect(func(_i: int, _bp: Dictionary, nm: String): evolved.append(nm))
	var constel = scr.get_constellation()
	_assert(constel != null and constel.get_node_count() == 6, "constellation shows 4 moves and 2 sidegrades")
	constel.select_node(4, false)
	var btn = constel.get_attune_button()
	_assert(btn != null and btn.visible, "attune control visible for a sidegrade")
	btn.pressed.emit()
	_assert(evolved.size() == 1, "attune equips the sidegrade and emits specimen_evolved")
	btn.pressed.emit()
	_assert(evolved.size() == 2, "second press restores the base move (free)")

	# Evolution graph: one neutral family, no per-frame work, nodes and labels inside the frame.
	await _check_constellation(scr, constel)

	# Studio VFX: processes only while an effect plays; colors come from the channel swatch.
	var vfx = scr._studio_vfx
	scr.set_studio_showcase_preview_state("idle")
	await _settle(2)
	_assert(not vfx.is_processing(), "studio VFX rig idles without per-frame work")
	vfx.play_fx("Fluid", "special", 0.9)
	_assert(vfx.is_processing() and vfx._active, "studio VFX rig processes while an effect plays")
	_assert(vfx._primary_col.is_equal_approx(UIKitCls.get_channel_color("Fluid").lightened(0.30)), "VFX primary color is the Fluid channel swatch, lifted")
	vfx.stop_fx()
	_assert(not vfx.is_processing() and not vfx._active, "stopping the effect stops per-frame work")

	# Dock actions.
	var acts: Array = []
	scr.studio_preview_action_triggered.connect(func(kind: String, _ch: String, _bp: Dictionary): acts.append(kind))
	for b in [scr._btn_dock_pet, scr._btn_dock_strike, scr._btn_dock_special, scr._btn_dock_ult]:
		_assert(b is DS.DSButton, "dock action %s is a DSButton" % (b.caption if b != null else "?"))
		b.pressed.emit()
	_assert(acts == ["pet", "strike", "special", "ultimate"], "dock buttons fire pet, strike, special, ultimate (%s)" % str(acts))
	_assert(not scr.get_action_toast_text().contains("["), "action toast carries no bracket key text")

	_free_screen(scr)
	await _settle(2)


func _check_constellation(scr: InspectionScreenCls, constel: Control) -> void:
	await _settle(2)
	_assert(constel.visible and constel.size.x >= 280.0, "evolution graph shows in the moves tab (%s)" % str(constel.size))
	_assert(not constel.is_processing(), "evolution graph does no per-frame work (no _process)")
	var frame := Rect2(Vector2.ZERO, constel.size)
	var rects: Array[Rect2] = []
	for i in range(constel.get_node_count()):
		var r: Rect2 = constel.get_node_rect(i)
		rects.append(r)
		_assert(r.size.x >= 120.0 and frame.encloses(r), "graph cell %d is at least 120 px wide and inside the frame (%s)" % [i, str(r)])
	for i in range(rects.size()):
		for j in range(i + 1, rects.size()):
			_assert(not rects[i].grow(7.0).intersects(rects[j]), "graph cells %d and %d keep 8 px apart" % [i, j])
	var btn = constel.get_attune_button()
	if btn.visible:
		var btn_r := Rect2(btn.position, btn.size)
		_assert(frame.encloses(btn_r), "attune control inside the graph frame")
		for i in range(rects.size()):
			_assert(not btn_r.intersects(rects[i]), "attune control clear of cell %d" % i)
	var plain: int = 0
	for ch in constel.get_children():
		if ch is Button:
			plain += 1
	_assert(plain == 0, "evolution graph uses DSButton only")
	constel.trigger_attunement_flash()
	_assert(not constel.is_processing(), "attunement flash runs on a tween, not _process")


func _check_callouts(scr: InspectionScreenCls, vp: Rect2, tag: String) -> void:
	var items: Array[Dictionary] = scr.get_anatomy_callouts()
	_assert(items.size() >= 3, "%s shows at least 3 callouts (%d)" % [tag, items.size()])
	var chrome: Dictionary = scr.get_chrome_rects()
	var creature: Rect2 = scr.get_creature_screen_rect()
	for i in range(items.size()):
		var r: Rect2 = items[i]["rect"]
		_assert(vp.encloses(r), "%s callout %d inside the viewport" % [tag, i])
		_assert(not r.intersects(creature), "%s callout %d clear of the creature (%s vs %s)" % [tag, i, str(r), str(creature)])
		for key in chrome.keys():
			_assert(not r.grow(float(DS.SPACE_SM) - 1.0).intersects(chrome[key]), "%s callout %d keeps 8 px from %s" % [tag, i, key])
		for j in range(items.size()):
			if j == i:
				continue
			var other: Rect2 = items[j]["rect"]
			if j > i:
				_assert(not r.grow(float(DS.SPACE_SM) - 1.0).intersects(other), "%s callouts %d and %d keep 8 px apart" % [tag, i, j])
			var a: Vector2 = items[i]["anchor"]
			var k: Vector2 = items[i]["knee"]
			var e: Vector2 = items[i]["edge"]
			_assert(not _segment_hits_rect(a, k, other) and not _segment_hits_rect(k, e, other), "%s leader %d does not cross plate %d" % [tag, i, j])


static func _segment_hits_rect(p0: Vector2, p1: Vector2, r: Rect2) -> bool:
	if r.has_point(p0) or r.has_point(p1):
		return true
	var c := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in range(4):
		if Geometry2D.segment_intersects_segment(p0, p1, c[i], c[(i + 1) % 4]) != null:
			return true
	return false
