extends SceneTree
## Unified design system gallery (lane ds). Real Metal GPU, real game world, no game UI:
## the legacy HUD is hidden and an honest mock of the Play HUD is built only from ScanmonDS.
##
## Shots (each at 1280x800 and 1720x720):
##   ds_hud_sky    NYC noon, bright blue sky.    Top-center: compass with tracked objective.
##   ds_hud_stone  NYC noon, sunlit pale stone.  Top-center: boss header.
##   ds_hud_neon   Tokyo twilight, neon night.   Top-center: single alert.
##   ds_hud_rain   London twilight, dark rain.   Top-center: boss header with an exposed part.
##   ds_panel      Full-screen panel sample over the dimmed world (header, tabs, rows, cards,
##                 buttons, input, stat chips, bars, tooltip, key hints).
##   ds_kit        Screen components over the bright NYC noon world: map markers, city cards, stat
##                 radar in a chart frame, progress steps, room code, roster rows, viewfinder,
##                 touch stick and touch tiles.
##
## Run (WITHOUT --headless):
##   /opt/homebrew/bin/godot --rendering-driver metal --path client/godot-app --script ../../tools/visual-qa/capture_ds_gallery.gd
## Options after "--":  --out <abs dir>   --only <comma separated shot ids>

const MainCtrlCls = preload("res://scenes/main_controller.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const DS = preload("res://ui/design_system.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")

const DEFAULT_OUT: String = "outputs/visual-qa/ds"
const RESOLUTIONS: Array[Vector2i] = [Vector2i(1280, 800), Vector2i(1720, 720)]
const SHOTS: Array[Dictionary] = [
	{"id": "ds_hud_sky", "city": "nyc_manhattan_lower", "tod": "noon", "kind": "hud", "top": "compass",
		"player": Vector3(2.0, 0.05, -2.0), "cam": Vector3(4.6, 0.9, 3.4), "look": Vector3(0.0, 9.5, -26.0), "fov": 56.0},
	{"id": "ds_kit", "city": "nyc_manhattan_lower", "tod": "noon", "kind": "kit", "top": "",
		"player": Vector3(2.0, 0.05, -2.0), "cam": Vector3(4.6, 0.9, 3.4), "look": Vector3(0.0, 9.5, -26.0), "fov": 56.0},
	{"id": "ds_hud_stone", "city": "nyc_manhattan_lower", "tod": "noon", "kind": "hud", "top": "boss",
		"player": Vector3(13.0, 0.05, -25.0), "cam": Vector3(15.4, 1.9, -19.6), "look": Vector3(14.0, 6.2, -34.0), "fov": 46.0},
	{"id": "ds_hud_neon", "city": "tokyo_shibuya", "tod": "twilight", "kind": "hud", "top": "alert",
		"player": Vector3(2.0, 0.05, 8.0), "cam": Vector3(6.2, 3.0, 14.5), "look": Vector3(0.0, 2.6, -4.0), "fov": 50.0},
	{"id": "ds_hud_rain", "city": "london_soho", "tod": "twilight", "kind": "hud", "top": "boss_exposed",
		"player": Vector3(2.0, 0.12, 9.0), "cam": Vector3(6.2, 3.0, 15.2), "look": Vector3(0.0, 2.2, -3.5), "fov": 50.0},
	{"id": "ds_panel", "city": "nyc_manhattan_lower", "tod": "noon", "kind": "panel", "top": "",
		"player": Vector3(2.0, 0.05, 8.0), "cam": Vector3(6.2, 3.0, 14.5), "look": Vector3(0.0, 2.4, -4.0), "fov": 50.0},
]


class LumiMock extends Control:
	## Stand-in for Lumi's HUD body: the only round thing on screen, because she is alive.
	func _init() -> void:
		custom_minimum_size = Vector2(56.0, 56.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		for i in range(6):
			draw_circle(c, 28.0 - float(i) * 2.0, Color(0.27, 0.78, 1.0, 0.05 + 0.03 * float(i)))
		draw_circle(c, 17.0, Color(0.56, 0.87, 1.0, 1.0))
		draw_circle(c + Vector2(-2.0, -3.0), 12.0, Color(0.80, 0.95, 1.0, 1.0))
		draw_circle(c + Vector2(-5.0, -6.0), 4.5, Color(1.0, 1.0, 1.0, 0.95))
		draw_circle(c + Vector2(-5.0, 2.0), 1.8, Color(0.02, 0.04, 0.06, 1.0))
		draw_circle(c + Vector2(5.0, 2.0), 1.8, Color(0.02, 0.04, 0.06, 1.0))


class MarkerMock extends Control:
	var distance_text: String = "120 m"

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		DS.draw_objective_marker(self, Vector2.ZERO, distance_text)


class PortraitTile extends Control:
	var texture: Texture2D = null

	func _init() -> void:
		custom_minimum_size = Vector2(28.0, 28.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		DS.draw_icon_tile(self, r)
		if texture != null:
			draw_texture_rect(texture, r.grow(-1.0), false)
		else:
			DS.draw_glyph(self, "lock", r.grow(-6.0), DS.INK_3)


class StickMock extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(DS.TOUCH_STICK, DS.TOUCH_STICK)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		DS.draw_touch_stick(self, Rect2(Vector2.ZERO, size), Vector2(0.55, -0.7), true)


var _main: MainCtrlCls = null
var _cam: Camera3D = null
var _layer: CanvasLayer = null
var _overlay: Control = null
var _out_dir: String = DEFAULT_OUT
var _only: PackedStringArray = PackedStringArray()
var _queue: Array[Dictionary] = []
var _step: int = 0
var _wait: int = 0
var _phase: String = "boot"
var _portraits: Array[Texture2D] = []
var _names: Array[String] = ["Kilnmug", "Voltcoil", "Plushdamper"]
var _saved: int = 0
var _ticker_text: String = "New York · Lower Manhattan"
var _tip_anchor: Control = null


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--out" and i + 1 < args.size():
			_out_dir = args[i + 1]
		elif args[i] == "--only" and i + 1 < args.size():
			_only = args[i + 1].split(",", false)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_set_resolution(RESOLUTIONS[0])

	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("capture_ds_gallery: failed to load res://scenes/main.tscn")
		quit(1)
		return
	_main = packed.instantiate() as MainCtrlCls
	root.add_child(_main)
	_main.set_process_unhandled_input(false)
	_main._sync_screen_flow_size()

	_cam = Camera3D.new()
	_cam.name = "DSGalleryCam"
	_cam.far = 1600.0
	root.add_child(_cam)

	_layer = CanvasLayer.new()
	_layer.name = "DSGalleryLayer"
	_layer.layer = 90
	root.add_child(_layer)

	PortraitRendererCls.warm_portraits_for_blueprints(_main.golden_blueprints, 96)
	for shot in SHOTS:
		if not _only.is_empty() and not _only.has(String(shot["id"])):
			continue
		for res in RESOLUTIONS:
			var entry: Dictionary = shot.duplicate()
			entry["res"] = res
			_queue.append(entry)
	_wait = 20


func _set_resolution(sz: Vector2i) -> void:
	DisplayServer.window_set_size(sz)
	root.size = sz
	root.content_scale_size = sz
	if _main != null:
		_main._sync_screen_flow_size()


func _hide_game_ui() -> void:
	if _main.map_intro_screen != null:
		_main.map_intro_screen.deactivate(true)
	_main.set_ui_screen("PLAY", false)
	if _main.combat_overlay != null:
		_main.combat_overlay.reset_combat_state()
	if _main.hud != null:
		_main.hud.visible = false
	if _main.combat_overlay_layer != null:
		_main.combat_overlay_layer.visible = false
	if _main.mobile_touch_layer != null:
		_main.mobile_touch_layer.visible = false
	if _main.player != null:
		_main.player.set_controls_active(false)


func _stage_world(shot: Dictionary) -> void:
	_main.switch_active_city(String(shot["city"]))
	_main.apply_time_of_day(String(shot["tod"]))
	_hide_game_ui()
	var p: Vector3 = shot["player"]
	if _main.player != null:
		_main.player.global_position = p
		_main.player._facing_yaw = PI
		_main._relocate_trainer_and_squad(p, PI)
	if _main.optical_companion_3d != null:
		_main.optical_companion_3d.visible = true
	for _i in range(12):
		if _main.trainer_ctrl != null and _main.player != null:
			_main.trainer_ctrl.step_trainer(0.03, Vector3.ZERO, _main.player._facing_yaw, false)
		if _main.optical_companion_3d != null and _main.player != null:
			_main.optical_companion_3d.step_companion(0.05, _main.player.global_position, _main.player._facing_yaw)
	_cam.fov = float(shot["fov"])
	_cam.position = shot["cam"]
	_cam.look_at(shot["look"], Vector3.UP)
	_cam.current = true


func _process(delta: float) -> bool:
	if _phase == "boot" and PortraitRendererCls.has_pending_bakes() and _wait > -200:
		_wait -= 1
		return false
	if _wait > 0:
		_wait -= 1
		if _main != null and _main.living_detailer != null:
			_main.living_detailer.step_living_world(delta)
		return false
	match _phase:
		"boot":
			_portraits.clear()
			_names.clear()
			for i in range(mini(3, _main.golden_blueprints.size())):
				var bp: Dictionary = _main.golden_blueprints[i]
				_portraits.append(PortraitRendererCls.get_portrait_texture(bp, 96))
				_names.append(String(bp.get("display_name", "Creature %d" % (i + 1))))
			while _names.size() < 3:
				_names.append(["Kilnmug", "Voltcoil", "Plushdamper"][_names.size()])
				_portraits.append(null)
			_phase = "stage"
		"stage":
			if _step >= _queue.size():
				print("[DS GALLERY] COMPLETE: %d captures written to %s" % [_saved, _out_dir])
				quit(0)
				return true
			var shot: Dictionary = _queue[_step]
			_set_resolution(shot["res"])
			_stage_world(shot)
			_tip_anchor = null
			_build_overlay(shot)
			_phase = "anchor"
			_wait = 6
		"anchor":
			# Layout has settled: the tooltip is placed by ScanmonDS against the hovered row.
			if _tip_anchor != null and is_instance_valid(_tip_anchor):
				DS.show_tooltip_at(_tip_anchor, "Percolark", "Steel order. Seen at dawn near cafe steam vents.")
			_phase = "shoot"
			_wait = 8
		"shoot":
			var shot2: Dictionary = _queue[_step]
			var res: Vector2i = shot2["res"]
			_save_shot("%s_%dx%d.png" % [String(shot2["id"]), res.x, res.y])
			if _overlay != null:
				_overlay.queue_free()
				_overlay = null
			_step += 1
			_phase = "stage"
			_wait = 2
	return false


func _save_shot(filename: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		push_error("capture_ds_gallery: null image for %s" % filename)
		return
	var full_path := _out_dir.path_join(filename)
	var err := img.save_png(full_path)
	if err != OK:
		push_error("capture_ds_gallery: save failed %s (err=%d)" % [full_path, err])
	else:
		_saved += 1
		print("[DS GALLERY] Saved %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])


func _build_overlay(shot: Dictionary) -> void:
	var res: Vector2i = shot["res"]
	var vp := Vector2(res)
	match String(shot["city"]):
		"tokyo_shibuya":
			_ticker_text = "Tokyo · Shibuya Crossing"
		"london_soho":
			_ticker_text = "London · Soho"
		_:
			_ticker_text = "New York · Lower Manhattan"
	_overlay = Control.new()
	_overlay.name = "DSGalleryOverlay"
	_overlay.position = Vector2.ZERO
	_overlay.size = vp
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_overlay)
	match String(shot["kind"]):
		"panel":
			_build_panel_sample(vp)
		"kit":
			_build_kit(vp)
		_:
			_build_hud(vp, String(shot["top"]))


func _place(node: Control, pos: Vector2) -> void:
	_overlay.add_child(node)
	node.position = pos.round()


# =============================================================================
# Play HUD mock (zones from ScanmonDS.hud_zone_rects)
# =============================================================================
func _build_hud(vp: Vector2, top_kind: String) -> void:
	var zones: Dictionary = DS.hud_zone_rects(vp)

	# top-left: squad only
	var tl: Rect2 = zones["top_left"]
	var squad := DS.make_col(DS.SQUAD_GAP)
	_place(squad, tl.position)
	var hp_max: Array[float] = [64.0, 63.0, 70.0]
	var hp_now: Array[float] = [52.0, 63.0, 41.0]
	for i in range(3):
		var card := DS.DSSquadCard.new()
		card.set_member(_names[i], str(i + 1), _portraits[i] if i < _portraits.size() else null)
		card.set_vitals(hp_now[i], hp_max[i], [0.7, 1.0, 0.35][i])
		card.set_state(DS.SquadState.ACTIVE if i == 0 else DS.SquadState.BENCHED)
		squad.add_child(card)
	var reserve := DS.make_stat_chip("Reserve", "+6")
	reserve.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	squad.add_child(reserve)

	# top-center: exactly one occupant
	var tc: Rect2 = zones["top_center"]
	match top_kind:
		"compass":
			var compass := DS.DSCompassStrip.new()
			compass.set_yaw(0.42)
			compass.set_objective("Meet Maya at Washington Square", 120.0, 0.95)
			_place(compass, Vector2(tc.position.x + (tc.size.x - DS.COMPASS.x) * 0.5, tc.position.y))
		"alert":
			var alert := DS.DSAlertBanner.new()
			alert.show_alert("Kaiju raid: Jihanki Rex", "A world boss surfaced at Shibuya Crossing.", DS.Tone.DANGER, "G", "Track")
			_place(alert, tc.position)
		_:
			var boss := DS.DSBossHeader.new()
			boss.set_boss("Boiler-Hydrant Leviathan", "Kaiju raid")
			if top_kind == "boss_exposed":
				boss.set_hp(742.0, 1200.0)
				boss.set_break(0.28)
				boss.set_parts(PackedStringArray(["Steam valve", "Boiler core"]), PackedFloat32Array([0.0, 0.62]), 2)
			else:
				boss.set_hp(1200.0, 1200.0)
				boss.set_break(1.0)
				boss.set_parts(PackedStringArray(["Steam valve", "Boiler core"]), PackedFloat32Array([1.0, 1.0]), 0)
			_place(boss, tc.position)

	# bottom-left: ticker
	var bl: Rect2 = zones["bottom_left"]
	var ticker := DS.DSTicker.new()
	ticker.set_text(_ticker_text)
	_place(ticker, bl.position)

	# bottom-center: action dock
	var bc: Rect2 = zones["bottom_center"]
	var strike := DS.DSDockTile.new().configure("J", "Strike", "target")
	strike.set_active(true)
	var recall := DS.DSDockTile.new().configure("Q", "Recall", "recall")
	if top_kind != "compass":
		recall.set_cooldown(0.58, "3")
	var team := DS.DSDockTile.new().configure("E", "Team up", "team")
	var swap := DS.DSDockTile.new().configure_swap("V", "Play as", _names[0], _portraits[0] if not _portraits.is_empty() else null)
	var dock := DS.make_dock([strike, recall, team, swap])
	var dock_w: float = DS.DOCK_TILE.x * 3.0 + DS.DOCK_SWAP_TILE.x + float(DS.DOCK_GAP) * 3.0
	_place(dock, Vector2(bc.position.x + (bc.size.x - dock_w) * 0.5, bc.position.y))

	# bottom-right: Lumi plus one prompt plate
	var br: Rect2 = zones["bottom_right"]
	var lumi := LumiMock.new()
	_place(lumi, Vector2(br.end.x - 56.0, br.end.y - 56.0))
	var prompt := DS.DSPromptPlate.new()
	match top_kind:
		"compass":
			prompt.set_prompt("Maya is close. Open the navigator to track her.", "TAB")
		"alert":
			prompt.set_prompt("Rain boosts Electric chains tonight.", "")
		_:
			prompt.set_prompt("Its valve is exposed. Team up now.", "E")
	_overlay.add_child(prompt)
	prompt.reset_size()
	var psz: Vector2 = prompt.get_combined_minimum_size()
	prompt.size = psz
	prompt.position = Vector2(br.end.x - 56.0 - 12.0 - psz.x, br.end.y - psz.y).round()

	# world: nametags at 3 LOD tiers, one interact chip, one objective marker
	var near_ally := DS.DSNametag.new().set_tag(_names[1], DS.Faction.ALLY, DS.TagTier.NEAR, 0.82)
	_place(near_ally, Vector2(vp.x * 0.33, vp.y * 0.58))
	var near_enemy := DS.DSNametag.new().set_tag("Sparkhound", DS.Faction.ENEMY, DS.TagTier.NEAR, 0.44)
	_place(near_enemy, Vector2(vp.x * 0.62, vp.y * 0.50))
	var mid_ally := DS.DSNametag.new().set_tag("Ren", DS.Faction.ALLY, DS.TagTier.MID)
	_place(mid_ally, Vector2(vp.x * 0.27, vp.y * 0.42))
	var mid_neutral := DS.DSNametag.new().set_tag("Courier", DS.Faction.NEUTRAL, DS.TagTier.MID)
	_place(mid_neutral, Vector2(vp.x * 0.74, vp.y * 0.41))
	var far_specs: Array = [[0.20, 0.37, DS.Faction.NEUTRAL], [0.69, 0.35, DS.Faction.ENEMY], [0.81, 0.36, DS.Faction.ALLY]]
	for spec in far_specs:
		var pip := DS.DSNametag.new().set_tag("", int(spec[2]), DS.TagTier.FAR)
		_place(pip, Vector2(vp.x * float(spec[0]), vp.y * float(spec[1])))
	var chip := DS.DSInteractChip.new().set_prompt("F", "Talk · Maya")
	_place(chip, Vector2(vp.x * 0.5 - chip.custom_minimum_size.x * 0.5, vp.y * 0.39))
	var marker := MarkerMock.new()
	_place(marker, Vector2(vp.x * 0.88, vp.y * 0.29))


# =============================================================================
# Full-screen panel sample (world stays visible under SCRIM)
# =============================================================================
func _build_panel_sample(vp: Vector2) -> void:
	_overlay.add_child(DS.make_scrim())
	var pw: float = minf(1040.0, vp.x - 96.0)
	var ph: float = minf(640.0, vp.y - 80.0)
	var panel := DS.make_panel()
	_overlay.add_child(panel)
	panel.position = ((vp - Vector2(pw, ph)) * 0.5).round()
	panel.size = Vector2(pw, ph)
	var col := DS.make_col(DS.SPACE_LG)
	panel.add_child(col)

	var header := DS.make_screen_header("Squad and Species", "Field journal", "ESC")
	var sort_btn := DS.make_button("Sort", DS.DSButton.Kind.GHOST, DS.SIGNAL, "R", DS.BTN_H_SM)
	header.actions.add_child(sort_btn)
	header.actions.move_child(sort_btn, 0)
	col.add_child(header)

	var tabs := DS.DSTabBar.new()
	var tab_defs: Array[Dictionary] = [
		{"id": "squad", "label": "Squad"},
		{"id": "species", "label": "Species", "badge": "12"},
		{"id": "abilities", "label": "Abilities"},
		{"id": "records", "label": "Records"},
	]
	tabs.configure_tabs(tab_defs, "species")
	tabs.set_cycle_keys("Q", "E")
	col.add_child(tabs)

	var split := DS.make_row(DS.SPACE_XL)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(split)

	# Left: input plus list rows
	var left := DS.make_col(DS.SPACE_MD)
	left.custom_minimum_size = Vector2(344.0, 0.0)
	split.add_child(left)
	left.add_child(DS.make_input("", "Search species"))
	var rows := DS.make_col(0)
	left.add_child(rows)
	var row_names: Array[String] = [_names[0], _names[1], _names[2], "Tockwind", "Percolark"]
	var row_meta: Array[String] = ["Ceramic · Thermal", "Copper · Electric", "Textile · Acoustic", "Not yet scanned", "Not yet scanned", "Not yet scanned"]
	var row_lv: Array[String] = ["12", "11", "9", "7", "6", "4"]
	for i in range(row_names.size()):
		var row := DS.DSListRow.new().configure_row(DS.SIGNAL, DS.ROW_H_TALL)
		var tile := PortraitTile.new()
		tile.texture = _portraits[i] if i < _portraits.size() else null
		row.hbox.add_child(tile)
		var txt := DS.make_col(0)
		txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt.alignment = BoxContainer.ALIGNMENT_CENTER
		var known: bool = i < 3
		txt.add_child(DS.make_label(row_names[i], DS.Type.LABEL, DS.INK if known else DS.INK_3))
		txt.add_child(DS.make_label(row_meta[i], DS.Type.CAPTION, DS.INK_3))
		row.hbox.add_child(txt)
		if known:
			var lv := DS.make_stat_chip("Lv", row_lv[i])
			lv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.hbox.add_child(lv)
		rows.add_child(row)
		_tip_anchor = row
		if i == 0:
			row.set_selected(true)
		elif i == 2:
			row._set_hovered(true)

	# Right: detail
	var right := DS.make_col(DS.SPACE_LG)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)
	right.add_child(DS.make_section_header(_names[0], "Ceramic order. Holds heat, vents it on command.", DS.SIGNAL, "No. 014"))

	var chips := DS.make_row(DS.SPACE_SM)
	chips.add_child(DS.make_stat_chip("Level", "12"))
	chips.add_child(DS.make_stat_chip("HP", "52/64"))
	chips.add_child(DS.make_stat_chip("Thermal", "", UIKit.get_channel_color("Thermal")))
	chips.add_child(DS.make_stat_chip("Fluid", "", UIKit.get_channel_color("Fluid")))
	right.add_child(chips)

	var bars := DS.make_col(DS.SPACE_SM)
	right.add_child(bars)
	var bar_specs: Array = [["Health", DS.BarKind.HP_ALLY, 0.81, "52/64"], ["Poise", DS.BarKind.BREAK, 0.45, "45%"]]
	for spec in bar_specs:
		var brow := DS.make_row(DS.SPACE_MD)
		var bl := DS.make_label(String(spec[0]), DS.Type.CAPTION, DS.INK_3)
		bl.custom_minimum_size = Vector2(64.0, 0.0)
		brow.add_child(bl)
		var bar := DS.make_bar(int(spec[1]), 6.0)
		bar.ratio = float(spec[2])
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		brow.add_child(bar)
		var bv := DS.make_label(String(spec[3]), DS.Type.NUM, DS.INK_2)
		bv.custom_minimum_size = Vector2(56.0, 0.0)
		bv.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		brow.add_child(bv)
		bars.add_child(brow)

	var cards := DS.make_row(DS.SPACE_MD)
	right.add_child(cards)
	var card_specs: Array = [
		["Kiln Burst", "Vent stored heat in a cone. Breaks poise on wet targets.", "Cooldown", "6 s"],
		["Glaze Guard", "Harden for a moment. The next hit is halved.", "Cooldown", "9 s"],
		["Slip Cast", "Dash through a target and leave it brittle.", "Unlocks", "Lv 14"],
	]
	for i in range(card_specs.size()):
		var spec2: Array = card_specs[i]
		var card := DS.DSCard.new().configure_card(DS.CLEAR, true)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.body.add_child(DS.make_label(String(spec2[0]), DS.Type.HEADING, DS.INK))
		var desc := DS.make_label(String(spec2[1]), DS.Type.BODY, DS.INK_2)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(120.0, 60.0)
		card.body.add_child(desc)
		var chip_row := DS.make_row(DS.SPACE_SM)
		chip_row.add_child(DS.make_stat_chip(String(spec2[2]), String(spec2[3])))
		card.body.add_child(chip_row)
		cards.add_child(card)
		if i == 0:
			card.set_selected(true)
		elif i == 1:
			card._interactive = true
			card._set_hovered(true)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)

	var buttons := DS.make_row(DS.SPACE_SM)
	right.add_child(buttons)
	buttons.add_child(DS.make_button("Set active", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "F"))
	buttons.add_child(DS.make_button("Evolve", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "G"))
	buttons.add_child(DS.make_button("Compare", DS.DSButton.Kind.GHOST))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(gap)
	buttons.add_child(DS.make_button("Release", DS.DSButton.Kind.DANGER))

	# Footer: key hints, keycap plus label
	col.add_child(DS.make_hairline(true))
	var hints := DS.make_row(DS.SPACE_LG)
	hints.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(hints)
	var hint_specs: Array = [["Q", "E", "Switch tab"], ["F", "", "Select"], ["ESC", "", "Close"]]
	for spec3 in hint_specs:
		var hint := DS.make_row(DS.SPACE_XS)
		hint.add_child(DS.make_keycap(String(spec3[0])))
		if not String(spec3[1]).is_empty():
			hint.add_child(DS.make_keycap(String(spec3[1])))
		var hl := DS.make_label(String(spec3[2]), DS.Type.CAPTION, DS.INK_2)
		hint.add_child(hl)
		hints.add_child(hint)


# =============================================================================
# Screen component kit (map, cards, radar, steps, code, roster, viewfinder, touch)
# =============================================================================
func _kit_caption(text: String) -> PanelContainer:
	var pc := DS.make_plate(DS.PLATE, DS.SPACE_SM, DS.SPACE_XS)
	pc.add_child(DS.make_label(text, DS.Type.CAPTION, DS.INK_3))
	return pc


func _build_kit(vp: Vector2) -> void:
	var m: float = DS.compute_safe_margin_x(vp.x)
	var top: float = float(DS.MARGIN)

	# Map markers straight on the world (left)
	_place(_kit_caption("Map markers"), Vector2(m, top))
	var marker_specs: Array = [
		["Washington Sq", DS.MarkerState.CURRENT, "You", Vector2(0, 36)],
		["Soho", DS.MarkerState.IDLE, "1.2 km", Vector2(150, 68)],
		["Shibuya", DS.MarkerState.SELECTED, "Warp", Vector2(20, 100)],
		["Hongdae", DS.MarkerState.LOCKED, "", Vector2(170, 132)],
		["", DS.MarkerState.IDLE, "", Vector2(236, 36)],
		["", DS.MarkerState.LOCKED, "", Vector2(256, 104)],
	]
	for spec in marker_specs:
		var mk := DS.DSMapMarker.new().set_marker(String(spec[0]), int(spec[1]), String(spec[2]))
		_place(mk, Vector2(m, top) + (spec[3] as Vector2))

	# City cards (left, under the markers)
	var cards := DS.make_col(DS.SPACE_SM)
	_place(cards, Vector2(m, top + 172.0))
	var c0 := DS.DSCityCard.new().set_city("New York", "United States", "7 species · 3 trainers", _portraits[0] if _portraits.size() > 0 else null)
	c0.set_selected(true)
	c0.set_current(true)
	cards.add_child(c0)
	cards.add_child(DS.DSCityCard.new().set_city("Tokyo", "Japan", "5 species · 2 trainers"))
	var c2 := DS.DSCityCard.new().set_city("Seoul", "Korea", "Reach level 12")
	c2.set_locked(true)
	cards.add_child(c2)

	# Middle: radar in a chart frame, steps, room code
	var mid_x: float = roundf(vp.x * 0.5 - 170.0)
	var chart := DS.make_plate(DS.PLATE, DS.SPACE_MD, DS.SPACE_SM)
	_place(chart, Vector2(mid_x, top))
	var chart_col := DS.make_col(DS.SPACE_XS)
	chart.add_child(chart_col)
	var chart_head := DS.make_row(DS.SPACE_SM)
	var chart_title := DS.make_label("Kilnmug stats", DS.Type.CAPTION, DS.INK_3)
	chart_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chart_head.add_child(chart_title)
	chart_head.add_child(DS.make_label("888", DS.Type.NUM, DS.INK))
	chart_col.add_child(chart_head)
	chart_col.add_child(DS.make_hairline())
	var radar := DS.DSRadar.new().set_axes(
		PackedStringArray(["Heart", "Poise", "Speed", "Recov", "Charge"]),
		PackedFloat32Array([0.64, 0.63, 0.56, 0.61, 0.56]),
		PackedStringArray(["64", "63", "56", "61", "56"]))
	radar.custom_minimum_size = Vector2(316, 216)
	chart_col.add_child(radar)

	var steps_plate := DS.make_plate(DS.PLATE, DS.SPACE_MD, DS.SPACE_MD)
	_place(steps_plate, Vector2(mid_x, top + 276.0))
	var steps := DS.DSProgressSteps.new().set_steps(PackedStringArray(["Capture", "Analyze", "Hatch"]))
	steps.custom_minimum_size = Vector2(316, DS.STEPS_H)
	steps.set_progress(1, 0.55)
	steps_plate.add_child(steps)

	var code_plate := DS.make_plate(DS.PLATE, DS.SPACE_MD, DS.SPACE_MD)
	_place(code_plate, Vector2(mid_x, top + 340.0))
	var code_row := DS.make_row(DS.SPACE_LG)
	code_plate.add_child(code_row)
	code_row.add_child(DS.DSCodeDisplay.new().set_code("NYC", 4))
	var code_txt := DS.make_col(DS.SPACE_XS)
	code_txt.alignment = BoxContainer.ALIGNMENT_CENTER
	code_txt.add_child(DS.make_label("Room code", DS.Type.CAPTION, DS.INK_3))
	code_txt.add_child(DS.make_label("Share to invite", DS.Type.LABEL, DS.INK_2))
	code_row.add_child(code_txt)

	# Alerts with a glyph by meaning and one or two actions (only one shows at a time in play)
	var alert_x: float = roundf(vp.x * 0.5 - DS.ALERT.x * 0.5)
	var duel := DS.DSAlertBanner.new()
	duel.show_alert("Duel challenge from Maya", "Battle Court, New York.", DS.Tone.SIGNAL, "Y", "Accept", "target", "X", "Decline")
	_place(duel, Vector2(alert_x, top + 440.0))
	var won := DS.DSAlertBanner.new()
	won.show_alert("Raid cleared", "Boiler-Hydrant Leviathan is down.", DS.Tone.ALLY, "G", "Claim", "check")
	_place(won, Vector2(alert_x, top + 440.0 + DS.ALERT.y + 8.0))

	# Right: roster and viewfinder
	var right_w: float = 320.0
	var rx: float = vp.x - m - right_w
	var roster := DS.make_plate(DS.PLATE, 0, 0)
	_place(roster, Vector2(rx, top))
	var roster_col := DS.make_col(0)
	roster.add_child(roster_col)
	var r0 := DS.DSRosterRow.new().set_member("Glendon", "Host · Kilnmug", _portraits[0] if _portraits.size() > 0 else null)
	r0.set_local(true)
	r0.set_status("Ready", true)
	var r1 := DS.DSRosterRow.new().set_member("Maya", "Voltcoil", _portraits[1] if _portraits.size() > 1 else null)
	r1.set_status("Ready", true)
	r1.set_selected(true)
	var r2 := DS.DSRosterRow.new().set_member("Ren", "Plushdamper", _portraits[2] if _portraits.size() > 2 else null)
	r2.set_status("Choosing")
	var r3 := DS.DSRosterRow.new().set_empty("Open slot")
	for rr in [r0, r1, r2, r3]:
		rr.custom_minimum_size = Vector2(right_w, DS.ROW_H_TALL)
		roster_col.add_child(rr)

	var vf := DS.DSViewfinder.new()
	vf.set_thirds(true)
	vf.size = Vector2(right_w, 180.0)
	_place(vf, Vector2(rx, top + 4.0 * float(DS.ROW_H_TALL) + 24.0))
	var vf_chips := DS.make_row(DS.SPACE_XS)
	_place(vf_chips, Vector2(rx, top + 4.0 * float(DS.ROW_H_TALL) + 24.0 + 188.0))
	vf_chips.add_child(DS.make_stat_chip("Lens", "28 mm"))
	vf_chips.add_child(DS.make_stat_chip("Grid", "On"))

	# Bottom: touch stick and touch tiles
	var stick := StickMock.new()
	_place(stick, Vector2(m, vp.y - float(DS.MARGIN) - float(DS.TOUCH_STICK)))
	var touch := DS.make_row(DS.SPACE_SM)
	touch.alignment = BoxContainer.ALIGNMENT_END
	var t0 := DS.DSTouchTile.new().configure("dodge", "Dodge")
	var t1 := DS.DSTouchTile.new().configure("recall", "Recall")
	t1.set_cooldown(0.45)
	var t2 := DS.DSTouchTile.new().configure("strike", "Strike", 80.0)
	t2.set_active(true)
	var t3 := DS.DSTouchTile.new().configure("scan", "", float(DS.TOUCH_MIN))
	for tt in [t3, t0, t1, t2]:
		tt.size_flags_vertical = Control.SIZE_SHRINK_END
		touch.add_child(tt)
	_overlay.add_child(touch)
	touch.reset_size()
	var tsz: Vector2 = touch.get_combined_minimum_size()
	touch.position = Vector2(vp.x - m - tsz.x, vp.y - float(DS.MARGIN) - tsz.y).round()
