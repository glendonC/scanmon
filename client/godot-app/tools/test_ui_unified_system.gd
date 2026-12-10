extends SceneTree
## Unified UI system guard.
##   1. Token invariants: one radius, type floor, 7:1 text contrast on every plate, one signal that is
##      clearly distinct from danger and from every semantic color, HUD zone budget, nametag LOD caps.
##   2. Every ScanmonDS component instantiates, draws and frees with 0 orphan nodes.
##   3. Source scan: every res://ui/*.gd file must carry "# ui-system: unified" in its first 5 lines
##      and is scanned strictly. Files outside res://ui are strict when they carry the marker and
##      report-only when they do not.
##
## Run:    /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_ui_unified_system.gd
## Report: add "-- --report" to print every violation per file (marked and unmarked).

const DS_PATH: String = "res://ui/design_system.gd"
const MARKER: String = "# ui-system: unified"
const ALLOW_TAG: String = "# ds-allow:"
const ALLOW_CAP: int = 48
const SCAN_DIRS: Array[String] = [
	"res://ui", "res://scenes", "res://combat", "res://world", "res://net", "res://creatures", "res://platform",
]
## Every file under this folder must carry the marker and pass the strict scan.
const MANDATORY_MARKER_DIR: String = "res://ui/"
## Files outside that folder whose marker is mandatory as well.
const MANDATORY_MARKER_FILES: Array[String] = []
## The legacy code is deleted: no file may hold a "# ds-legacy: begin" .. "# ds-legacy: end" block.
const LEGACY_BLOCK_FILES: Array[String] = []
## Retired names that must not exist any more, in ScanmonDS and in ScanmonUIKit.
const RETIRED_DS_NAMES: Array[String] = [
	"RADIUS_SHARP", "RADIUS_CARD", "RADIUS_BADGE", "INK_PRIMARY", "INK_SECONDARY", "INK_MUTED", "INK_ON_LIGHT",
	"BG_CANVAS", "BG_ELEVATED", "BG_GLASS", "BG_GLASS_SUBTLE", "SURFACE", "SURFACE_HI", "INPUT_BG", "HAIRLINE_SOFT",
	"SEM_GOOD", "SEM_WARN", "MODE_CITY", "MODE_COURT", "MODE_RAID", "MODE_PVP", "MODE_QUEST",
	"LIGHT_GLASS", "LIGHT_GLASS_HI", "LIGHT_INK", "LIGHT_INK_SUB", "LIGHT_HAIRLINE", "LIGHT_HAIRLINE_HI",
]
const RETIRED_DS_METHODS: Array[String] = [
	"get_mode_color", "make_panel_style", "draw_fading_strip", "draw_catalyst_chamfer", "draw_diamond",
	"draw_catalyst_diamond", "draw_mode_crest", "make_mode_badge", "make_keycap_badge",
]
const RETIRED_KIT_NAMES: Array[String] = [
	"V4_ACCENT", "V4_GLASS", "V4_INK_MUTED", "V4_RADIUS_SM", "V4_RADIUS_MD", "V4_RADIUS_LG", "V3_EMBER",
	"V3_OBSIDIAN", "OPTICAL_COBALT", "PAPER_BG", "V6_MODE_CITY", "V6_MODE_RAID", "PILL_DARK",
]
const RETIRED_KIT_METHODS: Array[String] = [
	"make_box", "make_pill_tag", "make_mono_label", "make_body_label", "make_two_tone_title", "make_v4_panel",
	"make_mitered_box", "draw_v4_plate", "draw_chamfered_plate", "draw_skewed_plate", "draw_anodized_medallion",
	"draw_radial_cooldown_arc", "draw_optical_utility_icon", "make_faded_scroll", "make_hairline",
]
## ScanmonUIKit names kept for callers outside the UI system files, with the ScanmonDS token each must equal.
const KEPT_KIT_TOKENS: Dictionary = {
	"SIGNAL_TERRACOTTA": "SIGNAL", "COHERENCE_JADE": "SEM_ALLY", "POISE_AMBER": "SEM_BREAK",
	"SHATTER_CRIMSON": "SEM_DANGER", "V5_ALLY_JADE": "SEM_ALLY", "V5_ALLY_IVORY": "INK",
}

## Only these files may hold a "# ds-content: begin" .. "# ds-content: end" region: creature pigment,
## material palettes, channel icons and silhouettes. Color literals and round shapes are legal inside.
const CONTENT_BLOCK_FILES: Array[String] = ["res://ui/ui_theme_kit.gd"]
const CONTENT_RULES: Array[String] = [
	"hex color literal", "numeric Color() literal", "named Color constant", "circle or arc in chrome",
]

const TEXT_TOKENS: Array[String] = ["INK", "INK_2", "INK_3", "SIGNAL", "SEM_DANGER_TEXT"]
const PLATE_TOKENS: Array[String] = ["PLATE", "PLATE_HI", "PANEL", "INPUT"]
const SEMANTIC_TOKENS: Array[String] = ["SEM_ALLY", "SEM_DANGER", "SEM_BREAK"]
const TYPE_ROLES: Array[String] = ["DISPLAY", "TITLE", "HEADING", "BODY", "LABEL", "CAPTION", "NUM", "NUM_LG", "NUM_XL"]
const HUD_ROLES: Array[String] = ["LABEL", "NUM", "NUM_LG"]
const COMPONENT_CLASSES: Array[String] = [
	"DSButton", "DSTabBar", "DSCard", "DSListRow", "DSBar", "DSKeycap", "DSDockTile", "DSSquadCard",
	"DSBossHeader", "DSAlertBanner", "DSCompassStrip", "DSNametag", "DSInteractChip", "DSPromptPlate",
	"DSTicker", "DSStatChip", "DSScreenHeader", "DSModalShell", "QRCodeView", "FadedScroll", "DSTooltip",
	"DSMapMarker", "DSCityCard", "DSTouchTile", "DSRadar", "DSViewfinder", "DSProgressSteps", "DSRosterRow",
	"DSCodeDisplay",
]
const COMPONENT_FACTORIES: Array = [
	["make_plate", []], ["make_scrim", []], ["make_hairline", []], ["make_label", ["Label"]],
	["make_bar", [0]], ["make_keycap", ["F"]], ["make_button", ["GO"]], ["make_close_button", []],
	["make_input", []], ["make_stat_chip", ["LV", "12"]], ["make_tooltip", ["Title", "Body"]],
	["make_panel", []], ["make_modal_shell", ["Title"]], ["make_screen_header", ["Title"]],
	["make_section_header", ["Section"]], ["make_faded_scroll", []],
]
const DRAW_HELPERS: Array[String] = [
	"draw_plate", "draw_scrim", "draw_hairline", "draw_underline", "draw_bar", "draw_hp_bar", "draw_break_bar",
	"draw_segmented_bar", "draw_cooldown_sweep", "draw_keycap", "draw_icon_tile", "draw_glyph", "draw_pip",
	"draw_text", "draw_dock_tile", "draw_squad_card", "draw_nametag", "draw_objective_marker",
	"draw_interact_chip", "type_font", "type_size", "ui_scale", "style_plate", "style_label",
	"hud_zone_rects", "tag_tier_for", "compute_safe_margin_x",
	"draw_map_marker", "draw_city_card", "draw_touch_tile", "draw_touch_stick", "draw_chart_frame", "draw_radar",
	"draw_viewfinder", "draw_letterbox", "draw_progress_steps", "draw_roster_row", "draw_code_display",
	"show_tooltip_at", "hide_tooltip", "attach_tooltip",
]
const PROBE_SOURCE: String = """extends Control
var ds
var drawn: int = 0
func _draw() -> void:
	var r := Rect2(8, 8, 200, 48)
	ds.draw_plate(self, r)
	ds.draw_scrim(self, r)
	ds.draw_hairline(self, r.position, r.end)
	ds.draw_underline(self, r)
	ds.draw_hp_bar(self, Rect2(8, 60, 120, 6), 0.6, false, 0.8)
	ds.draw_hp_bar(self, Rect2(8, 70, 120, 6), 0.4, true)
	ds.draw_break_bar(self, Rect2(8, 80, 120, 4), 0.5)
	ds.draw_segmented_bar(self, Rect2(8, 90, 120, 6), PackedFloat32Array([1.0, 0.5, 0.0]), 2)
	ds.draw_cooldown_sweep(self, Rect2(8, 100, 64, 48), 0.5)
	ds.draw_keycap(self, Rect2(8, 150, 20, 20), "F")
	ds.draw_icon_tile(self, Rect2(40, 150, 32, 32))
	for kind in ds.GLYPH_KINDS + ["focus", "room", "sync", "tree", "scout", "time_night", "unknown_kind"]:
		ds.draw_glyph(self, kind, Rect2(80, 150, 24, 24))
	ds.draw_pip(self, Vector2(120, 160), 8.0)
	for role in range(9):
		ds.draw_text(self, Rect2(8, 190, 200, 24), "Sample 128", role)
	ds.draw_map_marker(self, Rect2(8, 400, 120, 20), "Soho", 2, "1.2 km")
	ds.draw_map_marker(self, Rect2(140, 400, 20, 20), "", 3)
	ds.draw_city_card(self, Rect2(8, 430, 280, 88), "Tokyo", "Japan", "5 species", null, 1 | 8)
	ds.draw_city_card(self, Rect2(300, 430, 280, 88), "Seoul", "Korea", "", null, 2)
	ds.draw_touch_tile(self, Rect2(8, 530, 64, 64), "strike", "Strike", 8, 0.4)
	ds.draw_touch_stick(self, Rect2(80, 530, 128, 128), Vector2(0.5, -1.0), true)
	var plot: Rect2 = ds.draw_chart_frame(self, Rect2(220, 530, 320, 280), "Stats", "888")
	ds.draw_radar(self, plot, PackedFloat32Array([0.6, 0.7, 0.5, 0.9, 0.4]), PackedStringArray(["Heart", "Poise", "Speed", "Recov", "Charge"]), PackedStringArray(["64", "63", "56", "61", "56"]))
	ds.draw_viewfinder(self, Rect2(560, 430, 240, 160), true)
	ds.draw_letterbox(self, Rect2(560, 430, 300, 200), Rect2(580, 450, 200, 120))
	ds.draw_progress_steps(self, Rect2(560, 640, 400, 28), PackedStringArray(["Capture", "Analyze", "Hatch"]), 1, 0.5)
	ds.draw_roster_row(self, Rect2(560, 680, 320, 52), "Glendon", "Host", "Ready", null, 8 | 16)
	ds.draw_roster_row(self, Rect2(560, 732, 320, 52), "Open slot", "", "", null, 32)
	ds.draw_code_display(self, Rect2(8, 700, 204, 56), "NY", 4)
	ds.draw_alert(self, Rect2(8, 770, 480, 48), "Raid", "Old seven argument call.", 2, "G", "TRACK")
	for alert_glyph in ["alert", "check", "target", "arrow_up"]:
		ds.draw_alert(self, Rect2(500, 770, 480, 48), "Duel", "Two actions.", 1, "Y", "ACCEPT", alert_glyph, "X", "DECLINE")
	ds.draw_dock_tile(self, Rect2(8, 220, 64, 72), "J", "STRIKE", 1, 0.4, "3")
	ds.draw_squad_card(self, Rect2(8, 300, 256, 48), "Kilnmug", "1", 0.8, "64/80", 0.5, 0)
	for tier in range(3):
		ds.draw_nametag(self, Rect2(8, 360 + tier * 40, 140, 36), tier, "Voltcoil", tier, 0.7)
	ds.draw_objective_marker(self, Vector2(300, 100), "120 m")
	ds.draw_interact_chip(self, Rect2(8, 480, 160, 24), "F", "Talk  Maya")
	drawn += 1
"""

var _ds: GDScript = null
var _consts: Dictionary = {}
var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []
var _report: bool = false
var _stage: int = 0
var _frames: int = 0
var _t0_us: int = 0
var _holder: Control = null
var _probe: Control = null
var _orphans_before: int = 0
var _built: int = 0


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		push_error("[FAIL] " + msg)


func _tok(tok_name: String) -> Variant:
	return _consts.get(tok_name, null)


func _has_static(fn_name: String) -> bool:
	if _ds == null:
		return false
	for m in _ds.get_script_method_list():
		if String(m.get("name", "")) == fn_name:
			return true
	return false


func _initialize() -> void:
	_report = OS.get_cmdline_user_args().has("--report")
	_t0_us = Time.get_ticks_usec()
	print("=================================================================")
	print("Unified UI system guard (ScanmonDS tokens, components, source scan)")
	print("=================================================================")
	_ds = load(DS_PATH) as GDScript
	_assert(_ds != null, "design_system.gd loads")
	if _ds != null:
		_consts = _ds.get_script_constant_map()


func _process(_delta: float) -> bool:
	match _stage:
		0:
			_test_tokens()
			_test_type()
			_test_contrast()
			_test_signal()
			_test_zones_and_lod()
			_test_legacy_removed()
			_test_touch_and_code()
			_test_alert_actions()
			_build_components()
			_stage = 1
			_frames = 0
		1:
			_frames += 1
			if _frames >= 4:
				_verify_components()
				_stage = 2
				_frames = 0
		2:
			_frames += 1
			if _frames >= 3:
				_test_orphans()
				_test_source_scan()
				_finish()
				return true
	return false


func _finish() -> void:
	var elapsed_ms: float = float(Time.get_ticks_usec() - _t0_us) / 1000.0
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _total, elapsed_ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for fl in _failures:
			print("  - " + fl)
		quit(1)


# =============================================================================
# 1. Token invariants
# =============================================================================
func _test_tokens() -> void:
	_assert(_tok("RADIUS") is int and int(_tok("RADIUS")) == 2, "RADIUS is the single radius token and equals 2")
	_assert(_tok("GRID") is int and int(_tok("GRID")) == 8, "GRID is 8")
	_assert(_tok("HALF") is int and int(_tok("HALF")) == 4, "HALF step is 4")
	for sp in ["SPACE_XS", "SPACE_SM", "SPACE_MD", "SPACE_LG", "SPACE_XL", "SPACE_XXL", "SPACE_XXXL", "MARGIN"]:
		var v: Variant = _tok(sp)
		_assert(v is int and int(v) > 0 and int(v) % 4 == 0, "%s sits on the 4 px half step" % sp)
	for size_tok in ["KEYCAP", "BTN_H", "BTN_H_SM", "BTN_H_LG", "ROW_H", "TAB_H", "INPUT_H", "CHIP_H", "HEADER_H"]:
		var sv: Variant = _tok(size_tok)
		_assert((sv is int or sv is float) and int(sv) % 4 == 0 and int(sv) >= 20, "%s is a grid size" % size_tok)
	for vec_tok in ["DOCK_TILE", "SQUAD_CARD", "BOSS_HEADER", "ALERT", "COMPASS"]:
		var vv: Variant = _tok(vec_tok)
		_assert(vv is Vector2 and int(vv.x) % 4 == 0 and int(vv.y) % 4 == 0, "%s is a grid size" % vec_tok)
	for plate in PLATE_TOKENS:
		var pc: Variant = _tok(plate)
		_assert(pc is Color and (pc as Color).a >= 0.899, "%s keeps alpha at or above 0.90" % plate)
	_assert(_tok("HAIRLINE") is Color and _is_neutral(_tok("HAIRLINE")), "HAIRLINE is neutral")
	_assert(_tok("HAIRLINE_HI") is Color and _is_neutral(_tok("HAIRLINE_HI")), "HAIRLINE_HI is neutral")
	_assert(_tok("SCRIM") is Color and (_tok("SCRIM") as Color).a <= 0.70, "SCRIM lets the world stay visible")
	for motion in ["T_FAST", "T_BASE", "T_SLOW"]:
		var mv: Variant = _tok(motion)
		_assert(mv is float and float(mv) > 0.0 and float(mv) <= 0.30, "%s is a short duration" % motion)
	if _has_static("style_plate"):
		var sb: Variant = _ds.call("style_plate")
		var ok_sb: bool = sb is StyleBoxFlat
		_assert(ok_sb, "style_plate returns a StyleBoxFlat")
		if ok_sb:
			var sbf := sb as StyleBoxFlat
			_assert(sbf.corner_radius_top_left == 2 and sbf.corner_radius_bottom_right == 2
				and sbf.corner_radius_top_right == 2 and sbf.corner_radius_bottom_left == 2, "style_plate uses the single radius")
			_assert(sbf.border_width_left <= 1 and sbf.border_width_top <= 1, "style_plate uses a 1 px hairline")
			_assert(sbf.shadow_size == 0, "style_plate has no shadow")
	else:
		_assert(false, "style_plate exists")
	for fn_name in DRAW_HELPERS:
		_assert(_has_static(fn_name), "ScanmonDS.%s exists" % fn_name)


func _is_neutral(c: Color) -> bool:
	return c.s <= 0.12


func _test_type() -> void:
	var type_enum: Variant = _tok("Type")
	var has_enum: bool = type_enum is Dictionary
	_assert(has_enum, "Type role enum exists")
	if not has_enum or not _has_static("type_size") or not _has_static("type_font"):
		_assert(false, "type helpers exist")
		return
	var roles: Dictionary = type_enum
	for vp in [Vector2(1280, 800), Vector2(1720, 720)]:
		_assert(is_equal_approx(float(_ds.call("ui_scale", vp)), 1.0), "ui_scale is 1.0 at %dx%d" % [int(vp.x), int(vp.y)])
		for role_name in TYPE_ROLES:
			if not roles.has(role_name):
				_assert(false, "Type.%s exists" % role_name)
				continue
			var sz: int = int(_ds.call("type_size", roles[role_name], vp))
			_assert(sz >= 12, "Type.%s is %d px, at or above the 12 px floor at %dx%d" % [role_name, sz, int(vp.x), int(vp.y)])
			if HUD_ROLES.has(role_name):
				_assert(sz >= 13, "HUD role Type.%s is at least 13 px at %dx%d" % [role_name, int(vp.x), int(vp.y)])
	for role_name in TYPE_ROLES:
		if roles.has(role_name):
			_assert(_ds.call("type_font", roles[role_name]) is Font, "Type.%s resolves a font" % role_name)
			var base_sz: int = int(_ds.call("type_size", roles[role_name], Vector2(1280, 800)))
			var big_sz: int = int(_ds.call("type_size", roles[role_name], Vector2(2560, 1440)))
			_assert(big_sz >= base_sz, "Type.%s never shrinks on a larger viewport" % role_name)
	_assert(float(_ds.call("ui_scale", Vector2(2560, 1440))) <= 2.0, "ui_scale is capped at 2.0")
	_assert(float(_ds.call("ui_scale", Vector2(800, 400))) >= 1.0, "ui_scale never drops under 1.0")
	if roles.has("NUM"):
		var num_font := _ds.call("type_font", roles["NUM"]) as Font
		var w1: float = num_font.get_string_size("1111", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var w8: float = num_font.get_string_size("8888", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		_assert(absf(w1 - w8) < 0.5, "NUM numerals are tabular (1111 and 8888 share a width)")


func _lin(c: float) -> float:
	return c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)


func _lum(c: Color) -> float:
	return 0.2126 * _lin(c.r) + 0.7152 * _lin(c.g) + 0.0722 * _lin(c.b)


func _over(fg: Color, bg: Color) -> Color:
	return Color(fg.r * fg.a + bg.r * (1.0 - fg.a), fg.g * fg.a + bg.g * (1.0 - fg.a), fg.b * fg.a + bg.b * (1.0 - fg.a), 1.0)


func _contrast(a: Color, b: Color) -> float:
	var la: float = _lum(a)
	var lb: float = _lum(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


func _test_contrast() -> void:
	var worst: float = 99.0
	for plate_name in PLATE_TOKENS:
		if not (_tok(plate_name) is Color):
			_assert(false, "%s token exists" % plate_name)
			continue
		for text_name in TEXT_TOKENS:
			if not (_tok(text_name) is Color):
				_assert(false, "%s token exists" % text_name)
				continue
			for backdrop in [Color.WHITE, Color.BLACK]:
				var bg: Color = _over(_tok(plate_name), backdrop)
				var fg: Color = _over(_tok(text_name), bg)
				var ratio: float = _contrast(fg, bg)
				worst = minf(worst, ratio)
				_assert(ratio >= 7.0, "%s on %s over %s is %.2f:1 (needs 7:1)" % [
					text_name, plate_name, "white" if backdrop == Color.WHITE else "black", ratio])
	if _tok("SIGNAL") is Color and _tok("INK_ON_SIGNAL") is Color:
		var r_sig: float = _contrast(_tok("INK_ON_SIGNAL"), _tok("SIGNAL"))
		_assert(r_sig >= 7.0, "INK_ON_SIGNAL on SIGNAL is %.2f:1 (needs 7:1)" % r_sig)
	else:
		_assert(false, "SIGNAL and INK_ON_SIGNAL tokens exist")
	print("  worst text contrast on a plate: %.2f:1" % worst)


func _hue_gap(a: Color, b: Color) -> float:
	var d: float = absf(a.h - b.h) * 360.0
	return minf(d, 360.0 - d)


func _test_signal() -> void:
	if not (_tok("SIGNAL") is Color):
		_assert(false, "SIGNAL token exists")
		return
	var sig: Color = _tok("SIGNAL")
	_assert(sig.s >= 0.5 and sig.a >= 0.999, "SIGNAL is a saturated opaque color")
	var sems: Array[Color] = []
	for sem_name in SEMANTIC_TOKENS:
		if _tok(sem_name) is Color:
			sems.append(_tok(sem_name))
			_assert(_hue_gap(sig, _tok(sem_name)) >= 60.0, "SIGNAL is at least 60 degrees of hue from %s (%.0f)" % [sem_name, _hue_gap(sig, _tok(sem_name))])
		else:
			_assert(false, "%s token exists" % sem_name)
	if _tok("SEM_DANGER") is Color:
		_assert(_hue_gap(sig, _tok("SEM_DANGER")) >= 120.0, "SIGNAL is at least 120 degrees of hue from SEM_DANGER (%.0f)" % _hue_gap(sig, _tok("SEM_DANGER")))
	for i in range(sems.size()):
		for j in range(i + 1, sems.size()):
			_assert(_hue_gap(sems[i], sems[j]) >= 30.0, "semantic colors %d and %d are distinct hues" % [i, j])
	var sem_count: int = 0
	for key in _consts.keys():
		var k := String(key)
		if k.begins_with("SEM_") and not k.ends_with("_TEXT") and k != "SEM_GOOD" and k != "SEM_WARN":
			sem_count += 1
	_assert(sem_count >= 3 and sem_count <= 4, "semantic set holds 3 or 4 colors (found %d)" % sem_count)


func _test_zones_and_lod() -> void:
	if not _has_static("hud_zone_rects"):
		_assert(false, "hud_zone_rects exists")
	else:
		for vp in [Vector2(1280, 800), Vector2(1720, 720)]:
			var zones: Dictionary = _ds.call("hud_zone_rects", vp)
			var keys: Array[String] = ["top_left", "top_center", "bottom_left", "bottom_center", "bottom_right"]
			var full := Rect2(Vector2.ZERO, vp)
			for k in keys:
				_assert(zones.has(k) and zones[k] is Rect2 and full.encloses(zones[k]), "zone %s sits inside %dx%d" % [k, int(vp.x), int(vp.y)])
			for i in range(keys.size()):
				for j in range(i + 1, keys.size()):
					if zones.has(keys[i]) and zones.has(keys[j]):
						_assert(not (zones[keys[i]] as Rect2).intersects(zones[keys[j]]), "zones %s and %s do not intersect at %dx%d" % [keys[i], keys[j], int(vp.x), int(vp.y)])
			if zones.has("bottom_center") and zones.has("bottom_right"):
				var gap: float = (zones["bottom_right"] as Rect2).position.x - (zones["bottom_center"] as Rect2).end.x
				_assert(gap >= 24.0, "dock to Lumi gap is %.0f px (needs 24) at %dx%d" % [gap, int(vp.x), int(vp.y)])
	_assert(_tok("TAG_CAP_NEAR") is int and int(_tok("TAG_CAP_NEAR")) == 3, "NEAR nametag cap is 3")
	_assert(_tok("TAG_CAP_MID") is int and int(_tok("TAG_CAP_MID")) == 5, "MID nametag cap is 5")
	_assert(_tok("TAG_CAP_FAR") is int and int(_tok("TAG_CAP_FAR")) == 8, "FAR pip cap is 8")
	if _has_static("tag_tier_for") and _tok("TagTier") is Dictionary:
		var tiers: Dictionary = _tok("TagTier")
		_assert(int(_ds.call("tag_tier_for", 5.0)) == int(tiers.get("NEAR", -9)), "5 m is the NEAR tier")
		_assert(int(_ds.call("tag_tier_for", 20.0)) == int(tiers.get("MID", -9)), "20 m is the MID tier")
		_assert(int(_ds.call("tag_tier_for", 45.0)) == int(tiers.get("FAR", -9)), "45 m is the FAR tier")
		_assert(int(_ds.call("tag_tier_for", 80.0)) < 0, "beyond 60 m nothing is drawn")
		_assert(int(_ds.call("tag_tier_for", 45.0, true)) == int(tiers.get("NEAR", -9)), "a locked target is always NEAR")
	else:
		_assert(false, "tag_tier_for and TagTier exist")


# =============================================================================
# 1b. The legacy layer is gone: retired names do not exist, the pill button file is deleted, and the
#     few ScanmonUIKit names kept for outside callers equal their ScanmonDS token
# =============================================================================
func _test_legacy_removed() -> void:
	for retired in RETIRED_DS_NAMES:
		_assert(not _consts.has(retired), "ScanmonDS.%s is deleted" % retired)
	for retired_fn in RETIRED_DS_METHODS:
		_assert(not _has_static(retired_fn), "ScanmonDS.%s() is deleted" % retired_fn)
	var kit := load("res://ui/ui_theme_kit.gd") as GDScript
	_assert(kit != null, "ui_theme_kit.gd loads")
	if kit == null:
		return
	var kc: Dictionary = kit.get_script_constant_map()
	for retired_kit in RETIRED_KIT_NAMES:
		_assert(not kc.has(retired_kit), "UIKit.%s is deleted" % retired_kit)
	var kit_methods: Dictionary = {}
	for m in kit.get_script_method_list():
		kit_methods[String(m.get("name", ""))] = true
	for retired_kit_fn in RETIRED_KIT_METHODS:
		_assert(not kit_methods.has(retired_kit_fn), "UIKit.%s() is deleted" % retired_kit_fn)
	for kept in KEPT_KIT_TOKENS.keys():
		_assert(kc.has(kept) and kc[kept] == _tok(String(KEPT_KIT_TOKENS[kept])), "UIKit.%s (kept for outside callers) equals ScanmonDS.%s" % [kept, KEPT_KIT_TOKENS[kept]])
	for kept_fn in ["ensure_fonts", "font_display_light", "font_medium", "font_mono", "font_mono_med"]:
		_assert(kit_methods.has(kept_fn), "UIKit.%s() is kept for outside callers" % kept_fn)
	_assert(not FileAccess.file_exists("res://ui/scanmon_pill_button.gd"), "scanmon_pill_button.gd is deleted")


# =============================================================================
# 2. Components instantiate, draw and free with 0 orphans
# =============================================================================
func _build_components() -> void:
	_orphans_before = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_holder = Control.new()
	_holder.name = "DSGuardHolder"
	_holder.size = Vector2(1280, 800)
	root.add_child(_holder)
	if _ds == null:
		return
	for cls_name in COMPONENT_CLASSES:
		var cls: Variant = _tok(cls_name)
		if not (cls is GDScript):
			_assert(false, "component class %s exists" % cls_name)
			continue
		var inst: Variant = (cls as GDScript).new()
		var ok: bool = inst is Control
		_assert(ok, "component class %s instantiates as a Control" % cls_name)
		if ok:
			(inst as Control).position = Vector2(8 + (_built % 6) * 200, 8 + int(_built / 6.0) * 96)
			_holder.add_child(inst)
			_built += 1
		elif inst is Node:
			(inst as Node).free()
	for entry in COMPONENT_FACTORIES:
		var fn_name: String = entry[0]
		if not _has_static(fn_name):
			_assert(false, "factory %s exists" % fn_name)
			continue
		var made: Variant = _ds.callv(fn_name, entry[1])
		var ok2: bool = made is Control
		_assert(ok2, "factory %s returns a Control" % fn_name)
		if ok2:
			_holder.add_child(made)
			_built += 1
		elif made is Node:
			(made as Node).free()
	var probe_script := GDScript.new()
	probe_script.source_code = PROBE_SOURCE
	var err: int = probe_script.reload()
	_assert(err == OK, "draw helper probe compiles")
	if err == OK:
		_probe = Control.new()
		_probe.set_script(probe_script)
		_probe.set("ds", _ds)
		_probe.size = Vector2(640, 560)
		_holder.add_child(_probe)


func _verify_components() -> void:
	_assert(_built >= COMPONENT_CLASSES.size() + COMPONENT_FACTORIES.size(), "all %d components were built (%d)" % [COMPONENT_CLASSES.size() + COMPONENT_FACTORIES.size(), _built])
	if _probe != null:
		_assert(int(_probe.get("drawn")) >= 1, "every draw helper ran inside a _draw() without error")
	if _holder != null:
		for child in _holder.get_children():
			_assert(child.is_inside_tree(), "%s entered the tree" % child.name)
		_test_tooltip_anchor()
		_holder.get_parent().remove_child(_holder)
		_holder.free()
		_holder = null
		_probe = null


func _test_alert_actions() -> void:
	## The single alert takes a glyph kind and a second action; the old seven argument call stays valid.
	var found: bool = false
	for m in _ds.get_script_method_list():
		if String(m.get("name", "")) != "draw_alert":
			continue
		found = true
		var args: Array = m.get("args", [])
		var defaults: Array = m.get("default_args", [])
		_assert(args.size() == 10, "draw_alert takes 10 arguments (%d)" % args.size())
		_assert(defaults.size() >= 6, "draw_alert keeps tone, both keys, glyph and both labels optional (%d defaults)" % defaults.size())
		if args.size() == 10:
			_assert(String(args[7].get("name", "")) == "glyph" and String(args[8].get("name", "")) == "key2_text" and String(args[9].get("name", "")) == "key2_label", "draw_alert ends with glyph, key2_text, key2_label")
	_assert(found, "ScanmonDS.draw_alert exists")
	var banner_script: Variant = _consts.get("DSAlertBanner", null)
	if banner_script is GDScript:
		var banner: Control = (banner_script as GDScript).new()
		banner.call("show_alert", "Raid", "Detail", 2, "g", "track")
		_assert(String(banner.get("glyph")) == "alert" and String(banner.get("key2_text")).is_empty(), "the old show_alert call keeps the alert glyph and one action")
		banner.call("show_alert", "Duel", "Detail", 1, "y", "accept", "target", "x", "decline")
		_assert(String(banner.get("glyph")) == "target" and String(banner.get("key2_text")) == "X" and String(banner.get("key2_label")) == "DECLINE", "show_alert stores the glyph and the second action")
		_assert(banner.custom_minimum_size == _tok("ALERT"), "the alert stays 480 x 48 with two actions")
		banner.free()


func _test_touch_and_code() -> void:
	## Touch targets never shrink under 44 px and a touch tile reports press and release.
	_assert(int(_tok("TOUCH_MIN")) >= 44, "TOUCH_MIN is at least 44 px")
	_assert(int(_tok("TOUCH_TILE")) >= int(_tok("TOUCH_MIN")), "TOUCH_TILE is at least the minimum thumb target")
	var tile_script: Variant = _consts.get("DSTouchTile", null)
	if tile_script is GDScript:
		var tile: Control = (tile_script as GDScript).new()
		tile.call("configure", "strike", "", 20.0)
		_assert(tile.custom_minimum_size.x >= 44.0 and tile.custom_minimum_size.y >= 44.0, "a 20 px touch tile request is raised to the 44 px thumb target")
		var seen: Array[int] = [0, 0]
		tile.connect("pressed", func() -> void: seen[0] += 1)
		tile.connect("released", func() -> void: seen[1] += 1)
		var down := InputEventScreenTouch.new()
		down.index = 2
		down.pressed = true
		tile.call("_gui_input", down)
		var other := InputEventScreenTouch.new()
		other.index = 3
		other.pressed = false
		tile.call("_gui_input", other)
		_assert(seen[0] == 1 and seen[1] == 0 and bool(tile.call("is_held")), "a touch tile holds until its own finger lifts")
		var up := InputEventScreenTouch.new()
		up.index = 2
		up.pressed = false
		tile.call("_gui_input", up)
		_assert(seen[0] == 1 and seen[1] == 1 and not bool(tile.call("is_held")), "a touch tile releases on its own finger")
		tile.free()
	if _has_static("code_display_size"):
		var cs: Variant = _ds.call("code_display_size", 4)
		_assert(cs is Vector2 and (cs as Vector2) == Vector2(204, 56), "a 4 character code display is 204 x 56")
	if _has_static("map_marker_size"):
		var ms: Variant = _ds.call("map_marker_size", "")
		_assert(ms is Vector2 and (ms as Vector2) == Vector2(20, 20), "a bare map marker is the 20 px tile")


func _test_tooltip_anchor() -> void:
	## The tooltip is placed by code against its anchor, one per host, and flips above near the bottom.
	if not _has_static("show_tooltip_at"):
		_assert(false, "ScanmonDS.show_tooltip_at exists")
		return
	var vp: Vector2 = _holder.get_viewport_rect().size
	var anchor := Control.new()
	anchor.position = Vector2(200, 120)
	anchor.size = Vector2(160, 40)
	_holder.add_child(anchor)
	var tip: Variant = _ds.call("show_tooltip_at", anchor, "Title", "Body text for the tooltip.")
	_assert(tip is PanelContainer, "show_tooltip_at returns the tooltip plate")
	if tip is PanelContainer:
		var t := tip as PanelContainer
		var ar: Rect2 = anchor.get_global_rect()
		_assert(t.get_parent() == anchor, "the tooltip is a child of its host and frees with it")
		_assert(is_equal_approx(t.global_position.y, ar.end.y + 4.0), "the tooltip sits 4 px below its anchor")
		_assert(is_equal_approx(t.global_position.x, ar.position.x), "the tooltip is left aligned with its anchor")
		var again: Variant = _ds.call("show_tooltip_at", anchor, "Second", "")
		_assert(again == tip, "a host keeps exactly one tooltip")
		var low := Rect2(vp.x - 40.0, vp.y - 20.0, 30.0, 16.0)
		var flipped: Variant = _ds.call("show_tooltip_at", low, "Edge", "Near the bottom right corner.", anchor)
		if flipped is PanelContainer:
			var f := flipped as PanelContainer
			_assert(f.global_position.y + f.size.y <= low.position.y, "the tooltip flips above an anchor at the bottom edge")
			_assert(f.global_position.x + f.size.x <= vp.x, "the tooltip is clamped inside the viewport")
		_ds.call("hide_tooltip", anchor)
		_assert(not t.visible, "hide_tooltip hides the tooltip")


func _test_orphans() -> void:
	var after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if after > _orphans_before:
		Node.print_orphan_nodes()
	_assert(after <= _orphans_before, "components free with 0 orphan nodes (before=%d, after=%d)" % [_orphans_before, after])


# =============================================================================
# 3. Source scan
# =============================================================================
var _rules: Array = []
var _bracket_key_rx: RegEx = null


func _rx(pattern: String) -> RegEx:
	var rx := RegEx.new()
	var err: int = rx.compile(pattern)
	if err != OK:
		push_error("bad regex: " + pattern)
	return rx


func _compile_rules() -> void:
	_bracket_key_rx = _rx("\\[(?:[A-Z0-9]|SPACE|TAB|ESC|ENTER|SHIFT|CTRL|LMB|RMB)\\]")
	# [rule id, regex, skip_in_ds_file, token_rule (skipped in the ds token block)]
	_rules = [
		["local StyleBoxFlat.new()", _rx("StyleBoxFlat\\.new\\("), true, false],
		["hex color literal", _rx("[\"']#[0-9A-Fa-f]{3,8}[\"']"), false, true],
		["numeric Color() literal", _rx("\\bColor\\(\\s*[0-9]"), false, true],
		["named Color constant", _rx("\\bColor\\.(?!TRANSPARENT\\b)[A-Z][A-Z_]{2,}\\b"), false, true],
		["corner radius literal", _rx("(set_corner_radius_all\\(\\s*\\d|corner_radius_[a-z_]+\\s*=\\s*\\d)"), false, false],
		["circle or arc in chrome", _rx("\\bdraw_(circle|arc|ellipse|ellipse_arc)\\s*\\("), false, false],
		["skew or matrix transform", _rx("(draw_set_transform_matrix\\s*\\(|\\.skew\\s*=|\\bTransform2D\\s*\\()"), false, false],
		["legacy helper call", _rx("\\.(draw_catalyst_chamfer|draw_catalyst_diamond|draw_diamond|draw_mode_crest|get_mode_color|make_mode_badge|make_keycap_badge|make_panel_style|make_box|make_v4_panel|make_mitered_box|draw_v4_plate|draw_chamfered_plate|draw_anodized_medallion|draw_skewed_plate|draw_radial_cooldown_arc|make_pill_tag|make_two_tone_title|set_two_tone_text|set_two_tone_text_colored)\\s*\\("), false, false],
		["retired token", _rx("\\.(MODE_(CITY|COURT|RAID|PVP|QUEST)|LIGHT_(GLASS|GLASS_HI|INK|INK_SUB|HAIRLINE|HAIRLINE_HI)|RADIUS_(SHARP|CARD|BADGE)|BG_(CANVAS|ELEVATED|GLASS|GLASS_SUBTLE)|SURFACE|SURFACE_HI|INPUT_BG|INK_(PRIMARY|SECONDARY|MUTED|TERTIARY|ON_LIGHT|OBSIDIAN|CHARCOAL)|SEM_(GOOD|WARN)|HAIRLINE_(SOFT|IVORY)|V[3-6]_[A-Z0-9_]+|PAPER_[A-Z_]+|HUD_GLASS_[A-Z_]+|WHITE_(PRIMARY|MUTED|HAIRLINE)|PILL_DARK(_HOVER)?|OPTICAL_(BG|SURFACE|COBALT)|SIGNAL_TERRACOTTA|COHERENCE_JADE|POISE_AMBER|SHATTER_CRIMSON)\\b"), false, false],
		["pill button", _rx("(scanmon_pill_button\\.gd|\\bScanmonPillButton\\b|\\bPillBtnCls\\b)"), false, false],
		["symbol used as icon", _rx("[\\x{00D7}\\x{2715}\\x{2716}\\x{2726}\\x{25C6}\\x{25C7}\\x{25CF}\\x{25CB}\\x{25B2}\\x{25BC}\\x{25B6}\\x{25C0}\\x{2605}\\x{2606}\\x{2713}\\x{2714}]"), false, false],
		["em dash in a string", _rx("\\x{2014}"), false, false],
		["local font size", _rx("font_size_override\\([^,]+,\\s*\\d+\\s*\\)"), false, false],
		["local font size", _rx("\\b\\w*(font_size|font_sz|fsz)\\w*\\s*(:\\s*int\\s*)?:?=\\s*\\d+\\b"), false, false],
	]


func _strip_strings(line: String) -> String:
	var out := ""
	var in_str := false
	var quote := ""
	var i: int = 0
	while i < line.length():
		var ch := line[i]
		if in_str:
			if ch == "\\":
				i += 1
			elif ch == quote:
				in_str = false
				out += quote
		else:
			if ch == "\"" or ch == "'":
				in_str = true
				quote = ch
				out += ch
			else:
				out += ch
		i += 1
	return out


func _strings_only(line: String) -> String:
	## The contents of every string literal on the line, joined by newlines.
	var out := ""
	var in_str := false
	var quote := ""
	var i: int = 0
	while i < line.length():
		var ch := line[i]
		if in_str:
			if ch == "\\" and i + 1 < line.length():
				out += line[i + 1]
				i += 1
			elif ch == quote:
				in_str = false
				out += "\n"
			else:
				out += ch
		elif ch == "\"" or ch == "'":
			in_str = true
			quote = ch
		i += 1
	return out


func _code_part(raw: String) -> String:
	## The line without its trailing comment (a "#" outside any string literal).
	var in_str := false
	var quote := ""
	var i: int = 0
	while i < raw.length():
		var ch := raw[i]
		if in_str:
			if ch == "\\":
				i += 1
			elif ch == quote:
				in_str = false
		elif ch == "\"" or ch == "'":
			in_str = true
			quote = ch
		elif ch == "#":
			return raw.substr(0, i)
		i += 1
	return raw


func _call_args(line: String, fn_name: String) -> Array[String]:
	## Top-level arguments of the first single-line call to fn_name on this line (strings blanked).
	var clean := _strip_strings(line)
	var at: int = clean.find(fn_name + "(")
	var args: Array[String] = []
	if at < 0:
		return args
	var depth: int = 0
	var cur := ""
	for i in range(at + fn_name.length(), clean.length()):
		var ch := clean[i]
		if ch == "(" or ch == "[" or ch == "{":
			depth += 1
			if depth == 1:
				continue
		elif ch == ")" or ch == "]" or ch == "}":
			depth -= 1
			if depth == 0:
				args.append(cur.strip_edges())
				return args
		if depth == 1 and ch == ",":
			args.append(cur.strip_edges())
			cur = ""
		elif depth >= 1:
			cur += ch
	return args


func _literal_font_arg(line: String) -> bool:
	for spec in [["draw_string", 5], ["draw_multiline_string", 5], ["get_string_size", 3],
			["get_multiline_string_size", 3], ["make_mono_label", 1], ["make_body_label", 1]]:
		var args := _call_args(line, String(spec[0]))
		var idx: int = int(spec[1])
		if args.size() > idx and args[idx].is_valid_int():
			return true
	return false


func _scan_file(path: String) -> Dictionary:
	var fa := FileAccess.open(path, FileAccess.READ)
	if fa == null:
		return {"marked": false, "violations": [], "allows": 0, "legacy_block": false, "content_block": false}
	var lines: PackedStringArray = fa.get_as_text().split("\n")
	fa.close()
	var marked: bool = false
	for i in range(mini(5, lines.size())):
		if lines[i].strip_edges() == MARKER:
			marked = true
	var is_ds: bool = (path == DS_PATH)
	var in_tokens: bool = false
	var in_legacy: bool = false
	var has_legacy_block: bool = false
	var in_content: bool = false
	var has_content_block: bool = false
	var allows: int = 0
	var violations: Array = []
	for i in range(lines.size()):
		var raw: String = lines[i]
		var line: String = raw.strip_edges()
		if line == "# ds-tokens: begin":
			in_tokens = true
			continue
		if line == "# ds-tokens: end":
			in_tokens = false
			continue
		if line == "# ds-legacy: begin":
			in_legacy = true
			has_legacy_block = true
			continue
		if line == "# ds-legacy: end":
			in_legacy = false
			continue
		if line == "# ds-content: begin":
			in_content = true
			has_content_block = true
			continue
		if line == "# ds-content: end":
			in_content = false
			continue
		if line.is_empty() or line.begins_with("#"):
			continue
		if raw.contains(ALLOW_TAG):
			allows += 1
			continue
		var code: String = _code_part(raw)
		if code.strip_edges().is_empty():
			continue
		for rule in _rules:
			var token_rule: bool = rule[3]
			if is_ds and bool(rule[2]):
				continue
			if in_tokens and is_ds and token_rule:
				continue
			if in_legacy and LEGACY_BLOCK_FILES.has(path) and String(rule[0]) != "circle or arc in chrome" and String(rule[0]) != "skew or matrix transform":
				continue
			if in_content and CONTENT_BLOCK_FILES.has(path) and CONTENT_RULES.has(String(rule[0])):
				continue
			if (rule[1] as RegEx).search(code) != null:
				violations.append([i + 1, String(rule[0]), line.left(110)])
		if not (in_legacy and LEGACY_BLOCK_FILES.has(path)) and _literal_font_arg(code):
			violations.append([i + 1, "local font size", line.left(110)])
		if _bracket_key_rx.search(_strings_only(code)) != null:
			violations.append([i + 1, "bracket text used as keycap", line.left(110)])
	return {
		"marked": marked, "violations": violations, "allows": allows,
		"legacy_block": has_legacy_block, "content_block": has_content_block,
	}


func _collect_gd(dir_path: String, out: Array[String]) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var entry := da.get_next()
	while not entry.is_empty():
		if not entry.begins_with("."):
			var full := dir_path.path_join(entry)
			if da.current_is_dir():
				_collect_gd(full, out)
			elif entry.ends_with(".gd"):
				out.append(full)
		entry = da.get_next()
	da.list_dir_end()


func _test_source_scan() -> void:
	_compile_rules()
	var files: Array[String] = []
	for d in SCAN_DIRS:
		_collect_gd(d, files)
	files.sort()
	var marked_count: int = 0
	var marked_clean: int = 0
	var total_allows: int = 0
	var unmarked_dirty: int = 0
	var unmarked_violations: int = 0
	var seen_marked: Array[String] = []
	var ui_files: int = 0
	var ui_marked: int = 0
	for path in files:
		var res: Dictionary = _scan_file(path)
		var viol: Array = res["violations"]
		if bool(res["legacy_block"]):
			_assert(LEGACY_BLOCK_FILES.has(path), "%s may not hold a ds-legacy block" % path)
		if bool(res["content_block"]):
			_assert(CONTENT_BLOCK_FILES.has(path), "%s may not hold a ds-content region" % path)
		if bool(res["marked"]):
			marked_count += 1
			seen_marked.append(path)
			total_allows += int(res["allows"])
			if viol.is_empty():
				marked_clean += 1
			_assert(viol.is_empty(), "%s (unified) has %d violation(s)" % [path, viol.size()])
			if not viol.is_empty() or _report:
				_print_file_report(path, true, viol, int(res["allows"]))
		elif path.begins_with(MANDATORY_MARKER_DIR):
			# No report-only path for UI files: a missing marker fails, and so does every violation.
			ui_files += 1
			_assert(false, "%s carries the '%s' marker in its first 5 lines" % [path, MARKER])
			_assert(viol.is_empty(), "%s (unmarked UI file) has %d violation(s)" % [path, viol.size()])
			_print_file_report(path, false, viol, int(res["allows"]))
		else:
			if not viol.is_empty():
				unmarked_dirty += 1
				unmarked_violations += viol.size()
			if _report:
				_print_file_report(path, false, viol, int(res["allows"]))
		if bool(res["marked"]) and path.begins_with(MANDATORY_MARKER_DIR):
			ui_files += 1
			ui_marked += 1
	_assert(ui_files >= 20 and ui_marked == ui_files, "every UI file carries the marker and is scanned strictly (%d of %d)" % [ui_marked, ui_files])
	for must in MANDATORY_MARKER_FILES:
		_assert(seen_marked.has(must), "%s carries the '%s' marker in its first 5 lines" % [must, MARKER])
	_assert(total_allows <= ALLOW_CAP, "ds-allow escapes stay under the cap (%d of %d)" % [total_allows, ALLOW_CAP])
	print("  unified files: %d (%d clean), ds-allow escapes: %d of %d" % [marked_count, marked_clean, total_allows, ALLOW_CAP])
	print("  UI files under %s: %d, all marked and strict: %s" % [MANDATORY_MARKER_DIR, ui_files, str(ui_marked == ui_files)])
	print("  unmarked files outside the UI folder with legacy style code (report-only): %d files, %d lines. Run with -- --report for detail." % [unmarked_dirty, unmarked_violations])


func _print_file_report(path: String, marked: bool, viol: Array, allows: int) -> void:
	if viol.is_empty() and not marked:
		return
	var by_rule: Dictionary = {}
	for v in viol:
		by_rule[v[1]] = int(by_rule.get(v[1], 0)) + 1
	print("%s %s  violations=%d  ds-allow=%d" % ["[unified]" if marked else "[legacy] ", path, viol.size(), allows])
	for rule_name in by_rule.keys():
		print("    %4d  %s" % [int(by_rule[rule_name]), rule_name])
	if _report or marked:
		var shown: int = 0
		for v in viol:
			if shown >= (400 if marked else 12):
				print("      ... %d more" % (viol.size() - shown))
				break
			print("      L%d  %s  |  %s" % [int(v[0]), v[1], v[2]])
			shown += 1
