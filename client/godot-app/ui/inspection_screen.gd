class_name InspectionScreen
extends Control
## Screen 3 - Flagship Airy AAA Studio Showcase & Pokémon-Style Live 3D Move Preview (Godot 4.7.2).
##
## Radical Game-Native Simplification:
##  - Left 68%: Full-bleed luminous sunlit Material-Family 3D Studio Stage with subtle
##    architectural astrolabe watermark, living CreatureRigDriver (autonomous Pokémon idle quirks,
##    fast-spin dizzy wobble, cry/pet/strike/special/ultimate choreographies), pre-allocated 3D
##    StudioVFXRig, floating top-left identity + carousel pager (`< 01 / 05 >`), and a sleek
##    floating bottom-center dark-glass Action Dock (`PET | STRIKE | SPECIAL | ULTIMATE | ENTER NYC | SCAN | ROOM`).
##  - Right 32%: Borderless, airy harmonious tonal editorial column with generous whitespace and
##    4 clean underline tabs: `SUMMARY · MOVES · ORIGIN · DEX` (full legacy alias compatibility!).

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const PillBtnCls = preload("res://ui/scanmon_pill_button.gd")
const ConstellationCls = preload("res://ui/ability_constellation.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const MaterializerCls = preload("res://creatures/creature_materializer.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")
const StudioVFXRig = preload("res://ui/studio_vfx_rig.gd")
const EvoStagePanelCls = preload("res://ui/evolution_stage_panel.gd")

signal step_into_nyc_pressed
signal scan_object_pressed
signal specimen_selected(idx: int)
signal discovered_specimen_activated(bp: Dictionary)
signal specimen_petted(display_name: String, quirk: String)
signal open_room_lobby_pressed
signal studio_preview_action_triggered(action_kind: String, channel: String, blueprint: Dictionary)
signal specimen_evolved(specimen_index: int, updated_blueprint: Dictionary, ability_name: String)
signal open_species_tree_requested
signal specimen_stage_evolved(specimen_index: int, updated_blueprint: Dictionary, new_stage: int, stage_title: String)

const TAB_SUMMARY: String = "SUMMARY"
const TAB_MOVES: String = "MOVES"
const TAB_ORIGIN: String = "ORIGIN"
const TAB_DEX: String = "DEX"


# =============================================================================
# Inner 3D Rig: Lightweight Pre-Allocated Sculpted Studio VFX Rig
# (Zero runtime allocations! Fires Electric arcs, Thermal rings/embers, Fluid
# droplets, Optical crystal rays, Acoustic harmonic rings, Kinetic shards & Joy sparkles)
# =============================================================================


# =============================================================================
# Inner Control: Subtle Architectural Material-Order Watermark Crest
# =============================================================================
class MaterialWatermarkCrest extends Control:
	var crest_kind: String = "vessel"
	var rot_t: float = 0.0

	func _draw() -> void:
		if size.x < 60.0 or size.y < 60.0:
			return
		var c := Vector2(size.x * 0.50, size.y * 0.47)
		var r_base: float = minf(size.x, size.y) * 0.34
		# Quiet single backdrop halo - zero spacey astrolabe ticks or spinning rings!
		draw_arc(c, r_base, 0.0, TAU, 72, Color(1.0, 1.0, 1.0, 0.065), 1.0, true)


# =============================================================================
# Inner Control: Real Skeleton3D Bone-Projected Anatomical Callout Overlay
# =============================================================================
class AnatomyOverlay extends Control:
	var callouts: Array[Dictionary] = []
	var accent_col: Color = Color("#D85A34")
	var show_pins: bool = false

	func _draw() -> void:
		if not show_pins or callouts.is_empty():
			return
		var mono_med := UIKit.font_mono_med()
		var body_reg := UIKit.font_regular()
		for item in callouts:
			var anchor: Vector2 = item["anchor"]
			var knee: Vector2 = item["knee"]
			var shelf_end: Vector2 = item["shelf_end"]
			var tag_title: String = String(item["title"])
			var tag_sub: String = String(item["sub"])
			var on_right: bool = bool(item["on_right"])

			# Minimalist Halide / TotK architectural hairline leader
			var shadow_col := Color(0.04, 0.06, 0.10, 0.34)
			var line_col := Color(0.961, 0.953, 0.933, 0.88)
			draw_line(anchor + Vector2(0, 1), knee + Vector2(0, 1), shadow_col, 2.0, true)
			draw_line(knee + Vector2(0, 1), shelf_end + Vector2(0, 1), shadow_col, 2.0, true)
			draw_line(anchor, knee, line_col, 1.15, true)
			draw_line(knee, shelf_end, line_col, 1.15, true)

			# Precision optical anchor reticle (outer subtle halo + ivory pin center)
			draw_arc(anchor, 6.5, 0.0, TAU, 20, Color(0.961, 0.953, 0.933, 0.36), 1.0, true)
			draw_circle(anchor, 3.2, UIKit.V4_BG_DEEP)
			draw_arc(anchor, 3.2, 0.0, TAU, 16, UIKit.V4_INK_PRIMARY, 1.4, true)
			draw_circle(anchor, 1.2, UIKit.V4_INK_PRIMARY)

			var tw1 := mono_med.get_string_size(tag_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 12.0
			var tw2 := body_reg.get_string_size(tag_sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			var box_w: float = clampf(maxf(tw1, tw2) + 28.0, 140.0, 256.0)
			var box_h: float = 40.0
			var box_x: float = shelf_end.x if on_right else (shelf_end.x - box_w)
			box_x = clampf(box_x, 16.0, maxf(16.0, size.x - box_w - 16.0))
			var box_y: float = shelf_end.y - box_h * 0.5
			var box_rect := Rect2(Vector2(box_x, box_y), Vector2(box_w, box_h))

			UIKit.draw_v4_plate(self, box_rect, UIKit.V4_RADIUS_SM, UIKit.V4_GLASS, UIKit.V4_HAIRLINE_HI, 1.0)

			var text_x: float = box_x + 11.0
			# Subtle Nothing-OS single-dot signal marker + uppercase mono slot label
			draw_circle(Vector2(text_x + 2.5, box_y + 12.0), 2.3, accent_col)
			draw_string(mono_med, Vector2(text_x + 9.0, box_y + 15.5), tag_title, HORIZONTAL_ALIGNMENT_LEFT, box_w - 26.0, 9, UIKit.V4_INK_MUTED)
			draw_string(body_reg, Vector2(text_x, box_y + 31.5), tag_sub, HORIZONTAL_ALIGNMENT_LEFT, box_w - 20.0, 11, UIKit.V4_INK_PRIMARY)


# =============================================================================
# Inner Control: Borderless Hero 5-Axis Stat Radar + Inline Vertex Numbers + Subtle OVR Diamond
# (ZERO outer rectangle, ZERO 6 redundant stat boxes!)
# =============================================================================
class CleanStatRadar extends Control:
	const STAT_KEYS: Array[Dictionary] = [
		{"key": "coherence_max", "code": "HEART"},
		{"key": "poise_max", "code": "POISE"},
		{"key": "speed_rating", "code": "SPEED"},
		{"key": "recovery_rating", "code": "RECOV"},
		{"key": "capacity_rating", "code": "CHARGE"},
	]

	var _stats: Dictionary = {"coherence_max": 75, "poise_max": 74, "speed_rating": 65, "recovery_rating": 71, "capacity_rating": 65}
	var _palette: Dictionary = {}
	var _ovr_pts: int = 988

	func _ready() -> void:
		custom_minimum_size = Vector2(240, 224)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_data(stats: Dictionary, pal: Dictionary, ovr_pts: int = 988) -> void:
		_stats = stats.duplicate()
		_palette = pal.duplicate()
		_ovr_pts = ovr_pts
		queue_redraw()

	func _draw() -> void:
		if size.x < 120.0 or size.y < 140.0:
			return
		var pal: Dictionary = _palette if not _palette.is_empty() else UIKit.get_material_palette("ceramic_mineral")
		var raw_accent: Color = pal.get("accent", Color("#C85631"))
		var field_col: Color = pal.get("field", Color("#DE7A56"))
		var accent: Color = raw_accent.lightened(0.24)
		var bg_elev: Color = UIKit.V3_SURFACE_HI
		var hairline: Color = UIKit.V3_HAIRLINE_HI
		var ink_prim: Color = UIKit.V3_IVORY
		var ink_mute: Color = UIKit.V3_MUTED
		var mono := UIKit.font_mono()
		var mono_med := UIKit.font_mono_med()

		# Clean v4 rounded total badge in top-right corner
		var ovr_s := "%d" % _ovr_pts
		var badge_rect := Rect2(Vector2(size.x - 56.0, 6.0), Vector2(54.0, 30.0))
		UIKit.draw_v4_plate(self, badge_rect, UIKit.V4_RADIUS_SM, UIKit.V4_SURFACE, UIKit.V4_HAIRLINE, 1.0)
		var ovr_w: float = mono_med.get_string_size(ovr_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(mono_med, Vector2(badge_rect.get_center().x - ovr_w * 0.5, badge_rect.position.y + 14.0), ovr_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ink_prim)
		var sub_w: float = mono.get_string_size("POWER", HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		draw_string(mono, Vector2(badge_rect.get_center().x - sub_w * 0.5, badge_rect.position.y + 24.5), "POWER", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, ink_mute)

		# Centered generous pentagon radar directly on open Obsidian chassis
		var center := Vector2(size.x * 0.50, size.y * 0.54)
		var max_r: float = minf(size.x * 0.27, size.y * 0.32)

		var angles: Array[float] = []
		for i in range(5):
			angles.append(-PI * 0.5 + float(i) * (TAU / 5.0))

		# Soft radial tint glow behind pentagon
		draw_circle(center, max_r * 1.04, Color(field_col.r, field_col.g, field_col.b, 0.075))

		# 3 concentric pentagon webs
		for ring_frac in [0.34, 0.67, 1.0]:
			var web := PackedVector2Array()
			for i in range(5):
				var a: float = angles[i]
				web.append(center + Vector2(cos(a), sin(a)) * (max_r * ring_frac))
			web.append(web[0])
			var rcol: Color = hairline if ring_frac >= 0.99 else Color(hairline.r, hairline.g, hairline.b, 0.45)
			draw_polyline(web, rcol, 1.15 if ring_frac >= 0.99 else 0.9, true)

		# 5 radial spokes + vertex data labels
		var stat_pts := PackedVector2Array()
		for i in range(5):
			var a: float = angles[i]
			var dir := Vector2(cos(a), sin(a))
			draw_line(center, center + dir * max_r, Color(hairline.r, hairline.g, hairline.b, 0.48), 1.0, true)

			var skey: String = String(STAT_KEYS[i]["key"])
			var code: String = String(STAT_KEYS[i]["code"])
			var raw_val: int = int(_stats.get(skey, 65))
			var norm: float = clampf((float(raw_val) - 22.0) / 76.0, 0.24, 1.0)
			stat_pts.append(center + dir * (max_r * norm))

			# Place crisp inline stat numeral + code cleanly outside each vertex!
			var num_str := "%d" % raw_val
			var lbl_dist: float = max_r + (28.0 if i == 0 else (34.0 if (i == 1 or i == 4) else 28.0))
			var lp := center + dir * lbl_dist
			var nw: float = mono_med.get_string_size(num_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			var cw: float = mono_med.get_string_size(code, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
			var total_w: float = nw + 4.0 + cw
			var tx: float = lp.x - total_w * 0.5
			if i == 1:
				tx = center.x + dir.x * (max_r + 10.0)
			elif i == 4:
				tx = center.x + dir.x * (max_r + 10.0) - total_w
			tx = clampf(tx, 2.0, maxf(2.0, size.x - total_w - 2.0))
			var ty: float = lp.y + 4.0
			if i == 0:
				ty = center.y - max_r - 12.0
			elif i == 2 or i == 3:
				ty = center.y + dir.y * (max_r + 22.0)

			var is_peak: bool = raw_val >= 76
			draw_string(mono_med, Vector2(tx, ty), num_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, accent if is_peak else ink_prim)
			draw_string(mono_med, Vector2(tx + nw + 4.0, ty - 1.5), code, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, ink_mute)

		# Translucent stat polygon + bold luminous stroke + vertices
		draw_colored_polygon(stat_pts, Color(field_col.r, field_col.g, field_col.b, 0.26))
		var closed := stat_pts.duplicate()
		closed.append(stat_pts[0])
		draw_polyline(closed, accent, 2.2, true)

		for pt in stat_pts:
			draw_circle(pt, 4.2, accent)
			draw_circle(pt, 1.8, UIKit.V3_IVORY)


# =============================================================================
# Inner Control: Clean Horizontal Strong Affinities Strip (Top 2–3 Channels ONLY!)
# =============================================================================
class StrongAffinitiesStrip extends Control:
	var _top_channels: Array[Dictionary] = []
	var _palette: Dictionary = {}

	func _ready() -> void:
		custom_minimum_size = Vector2(240, 34)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_affinities(all_affs: Array[Dictionary], pal: Dictionary) -> void:
		_palette = pal.duplicate()
		var sorted_a: Array[Dictionary] = all_affs.duplicate(true)
		sorted_a.sort_custom(func(a, b): return int(a.get("stars", 1)) > int(b.get("stars", 1)))
		_top_channels.clear()
		for item in sorted_a:
			if int(item.get("stars", 1)) >= 2 and _top_channels.size() < 3:
				_top_channels.append(item)
		if _top_channels.is_empty() and not sorted_a.is_empty():
			_top_channels.append(sorted_a[0])
		queue_redraw()

	func _draw() -> void:
		if _top_channels.is_empty() or size.x < 80.0:
			return
		var ink_prim: Color = UIKit.V3_IVORY
		var mono_med := UIKit.font_mono_med()
		var mono := UIKit.font_mono()

		var gap: float = 8.0
		var n: int = _top_channels.size()
		var chip_w: float = (size.x - gap * float(n - 1)) / float(n)
		var chip_h: float = 32.0
		var cy: float = chip_h * 0.5

		for i in range(n):
			var ch_d: Dictionary = _top_channels[i]
			var ch: String = String(ch_d.get("channel", "Kinetic"))
			var short_lbl: String = String(ch_d.get("short", ch.to_upper()))
			var cue_lbl: String = String(ch_d.get("cue", "")).replace(" ZONE", "")
			var ch_col: Color = UIKit.get_channel_color(ch).lightened(0.22)

			var rx: float = float(i) * (chip_w + gap)
			var crect := Rect2(Vector2(rx, 0.0), Vector2(chip_w, chip_h))
			UIKit.draw_v4_plate(self, crect, UIKit.V4_RADIUS_MD, UIKit.V4_SURFACE, UIKit.V4_HAIRLINE, 1.0)

			var icon_c := Vector2(rx + 14.0, cy)
			UIKit.draw_channel_icon(self, ch, icon_c, 5.2, ch_col, 1.35)

			draw_string(mono_med, Vector2(rx + 24.0, 14.0), short_lbl, HORIZONTAL_ALIGNMENT_LEFT, chip_w - 28.0, 9, ink_prim)
			draw_string(mono, Vector2(rx + 24.0, 25.5), cue_lbl, HORIZONTAL_ALIGNMENT_LEFT, chip_w - 28.0, 8, UIKit.V4_INK_MUTED)


# =============================================================================
# Inner Control: Clean 4-Circle Origin Pigment Dots (NO hex-code spreadsheet!)
# =============================================================================
class OriginPigmentDots extends Control:
	var hexes: Array[String] = ["#CA6D49", "#E4CEB7", "#704D38", "#DFB59D"]
	var ring_col: Color = Color(1.0, 1.0, 1.0, 0.72)
	var dot_radius: float = 9.0
	var dot_gap: float = 7.0

	func _ready() -> void:
		custom_minimum_size = Vector2(98, 22)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_swatches(sw: Array[String], rcol: Color = Color(1.0, 1.0, 1.0, 0.72), radius: float = 9.0) -> void:
		hexes = sw.duplicate()
		ring_col = rcol
		dot_radius = radius
		custom_minimum_size = Vector2(float(maxi(hexes.size(), 1)) * (dot_radius * 2.0 + dot_gap), dot_radius * 2.0 + 4.0)
		queue_redraw()

	func _draw() -> void:
		var cy: float = size.y * 0.5
		var x: float = dot_radius + 2.0
		for hx in hexes:
			var col := Color(hx)
			draw_circle(Vector2(x, cy), dot_radius, col)
			draw_arc(Vector2(x, cy), dot_radius, 0.0, TAU, 24, ring_col, 1.25, true)
			x += dot_radius * 2.0 + dot_gap


# =============================================================================
# Inner Control: Sleek Dark-Glass Floating Studio Dock Action Button
# =============================================================================
class StudioDockButton extends Control:
	signal pressed

	var caption: String = "PET"
	var icon_kind: String = "circle"     # specimen glyph OR channel icon when use_channel_icon=true
	var use_channel_icon: bool = false
	var accent_col: Color = Color("#FF995A")
	var is_primary_cta: bool = false
	var is_active_pulse: bool = false

	var _hovered: bool = false
	var _pressed_down: bool = false
	var _flash_t: float = 0.0

	func configure_btn(
		p_caption: String,
		p_icon: String,
		p_accent: Color,
		p_primary: bool = false,
		p_use_channel_icon: bool = false
	) -> void:
		caption = p_caption
		icon_kind = p_icon
		accent_col = p_accent
		is_primary_cta = p_primary
		use_channel_icon = p_use_channel_icon
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var f := UIKit.font_mono_med()
		var tw: float = f.get_string_size(caption.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var w: float = tw + (38.0 if is_primary_cta else 34.0)
		custom_minimum_size = Vector2(ceilf(maxf(w, 60.0)), 32.0)
		queue_redraw()

	func trigger_flash() -> void:
		_flash_t = 1.0
		set_process(true)
		queue_redraw()

	func _ready() -> void:
		set_process(false)
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			_pressed_down = false
			queue_redraw()
		)

	func _process(delta: float) -> void:
		if _flash_t > 0.0:
			_flash_t = maxf(0.0, _flash_t - delta * 2.6)
			queue_redraw()
		else:
			set_process(false)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_pressed_down = true
					queue_redraw()
					accept_event()
				else:
					var fire := _pressed_down and Rect2(Vector2.ZERO, size).has_point(mb.position)
					_pressed_down = false
					queue_redraw()
					if fire:
						trigger_flash()
						pressed.emit()
					accept_event()

	func _draw() -> void:
		if size.x < 24.0 or size.y < 16.0:
			return
		var inset: float = 1.0 if _pressed_down else 0.0
		var r := Rect2(Vector2(inset, inset), size - Vector2(inset * 2.0, inset * 2.0))

		var bg: Color
		var border: Color
		var fg: Color = UIKit.V4_INK_PRIMARY
		var icon_col: Color = accent_col.lightened(0.22) if use_channel_icon else UIKit.V4_INK_SECONDARY

		if is_primary_cta:
			# Clean v4 Warm Ivory Hero CTA
			bg = Color.WHITE if _hovered else UIKit.V4_INK_PRIMARY
			border = bg
			fg = UIKit.V4_BG_DEEP
			icon_col = UIKit.V4_BG_DEEP
		else:
			bg = UIKit.V4_SURFACE_HI if (_hovered or _flash_t > 0.05) else UIKit.V4_SURFACE
			border = UIKit.V4_HAIRLINE_HI if (_hovered or _flash_t > 0.05) else UIKit.V4_HAIRLINE
			if _flash_t > 0.2:
				icon_col = UIKit.V4_INK_PRIMARY

		UIKit.draw_v4_plate(self, r, DS.RADIUS_SHARP, bg, border, 1.0)

		var cy: float = r.position.y + r.size.y * 0.5
		var f := UIKit.font_mono_med()
		var txt := caption.to_upper()
		var base_y: float = cy + (f.get_ascent(10) - f.get_descent(10)) * 0.5 - 0.5
		if is_primary_cta:
			var tw: float = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			draw_string(f, Vector2(r.position.x + (r.size.x - tw) * 0.5, base_y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, fg)
		else:
			var ic_pos := Vector2(r.position.x + 14.0, cy)
			if use_channel_icon:
				UIKit.draw_channel_icon(self, icon_kind, ic_pos, 4.5, icon_col, 1.3)
			else:
				UIKit.draw_specimen_glyph(self, icon_kind, ic_pos, 3.8, icon_col, 1.3, 0.0, _hovered or _flash_t > 0.2)
			draw_string(f, Vector2(r.position.x + 24.0, base_y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, fg)


# =============================================================================
# Inner Control: Borderless Interactive Move Row (Click -> Live 3D Studio Preview!)
# =============================================================================
class MoveListRow extends Control:
	signal move_clicked(slot_index: int)

	var slot_index: int = 0
	var slot_tag: String = "BASIC"
	var move_name: String = "Rim Bash"
	var channel: String = "Kinetic"
	var is_selected: bool = false
	var is_evolved: bool = false
	var palette: Dictionary = {}

	var _hovered: bool = false

	func configure_move(p_idx: int, p_slot: String, p_name: String, p_channel: String, p_pal: Dictionary, p_sel: bool, p_evolved: bool = false) -> void:
		slot_index = p_idx
		slot_tag = p_slot
		move_name = p_name
		channel = p_channel
		palette = p_pal.duplicate()
		is_selected = p_sel
		is_evolved = p_evolved
		custom_minimum_size = Vector2(240, 56)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		queue_redraw()

	func set_selected(sel: bool) -> void:
		is_selected = sel
		queue_redraw()

	func _ready() -> void:
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			queue_redraw()
		)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				move_clicked.emit(slot_index)
				accept_event()

	func _draw() -> void:
		if size.x < 80.0 or size.y < 28.0:
			return
		var pal: Dictionary = palette if not palette.is_empty() else UIKit.get_material_palette("ceramic_mineral")
		var accent: Color = (pal.get("accent", Color("#C85631")) as Color).lightened(0.24)
		var hairline: Color = UIKit.V3_HAIRLINE
		var ink_prim: Color = UIKit.V3_IVORY
		var ink_mute: Color = UIKit.V3_MUTED
		var ch_col: Color = UIKit.get_channel_color(channel).lightened(0.22)

		if is_selected or _hovered:
			var row_bg: Color = UIKit.V4_SURFACE_HI if is_selected else UIKit.V4_SURFACE
			var row_border: Color = UIKit.V4_HAIRLINE_HI if is_selected else UIKit.V4_HAIRLINE
			UIKit.draw_v4_plate(self, Rect2(Vector2.ZERO, Vector2(size.x, size.y - 2.0)), UIKit.V4_RADIUS_MD, row_bg, row_border, 1.0)
		else:
			draw_line(Vector2(4.0, size.y - 1.0), Vector2(size.x - 4.0, size.y - 1.0), hairline, 1.0)

		var cy: float = (size.y - 2.0) * 0.5
		var ic_c := Vector2(22.0, cy)
		draw_circle(ic_c, 12.0, Color(ch_col.r, ch_col.g, ch_col.b, 0.18 if is_selected else 0.10))
		if is_evolved:
			draw_arc(ic_c, 12.2, 0.0, TAU, 24, UIKit.V3_GOLD, 1.25, true)
		UIKit.draw_channel_icon(self, channel, ic_c, 5.4, ch_col, 1.4)

		var mono_med := UIKit.font_mono_med()
		var med := UIKit.font_medium()

		var tag_display: String = (slot_tag + "  ✦ EVOLVED") if is_evolved else slot_tag
		var tag_col: Color = UIKit.V3_GOLD if is_evolved else (ch_col if is_selected else ink_mute)
		draw_string(mono_med, Vector2(44.0, 20.0), tag_display, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, tag_col)
		draw_string(med, Vector2(44.0, 39.0), move_name, HORIZONTAL_ALIGNMENT_LEFT, size.x - 132.0, 14, ink_prim)

		# Right side: concise channel tag + play preview triangle
		var ch_txt := channel.to_upper()
		var chw: float = mono_med.get_string_size(ch_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		var right_x: float = size.x - 24.0
		draw_string(mono_med, Vector2(right_x - chw - 10.0, cy + 3.5), ch_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ch_col)

		# Play preview chevron triangle
		var tri_c := Vector2(size.x - 12.0, cy)
		var tri := PackedVector2Array([
			tri_c + Vector2(-3.0, -4.0),
			tri_c + Vector2(4.0, 0.0),
			tri_c + Vector2(-3.0, 4.0),
		])
		draw_colored_polygon(tri, accent if (is_selected or _hovered) else Color(ink_mute.r, ink_mute.g, ink_mute.b, 0.65))


# =============================================================================
# Inner Control: Clean Reaction Flow Line (Borderless Text-Arrow Flow)
# =============================================================================
class ReactionFlowStrip extends Control:
	var steps: Array[Dictionary] = []
	var palette: Dictionary = {}

	func _ready() -> void:
		custom_minimum_size = Vector2(220, 22)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_chain(p_steps: Array[Dictionary], pal: Dictionary) -> void:
		steps = p_steps.duplicate(true)
		palette = pal.duplicate()
		queue_redraw()

	func _draw() -> void:
		if steps.is_empty() or size.x < 60.0:
			return
		var ink_mute: Color = UIKit.V3_MUTED
		var mono_med := UIKit.font_mono_med()
		var x: float = 0.0
		var y: float = 15.0
		var max_steps: int = mini(steps.size(), 3)
		for i in range(max_steps):
			var st: Dictionary = steps[i]
			var lbl: String = String(st.get("label", "STEP")).to_upper()
			var ch: String = String(st.get("channel", "Kinetic"))
			var ch_col: Color = UIKit.get_channel_color(ch).lightened(0.24)
			draw_circle(Vector2(x + 3.5, y - 3.5), 2.8, ch_col)
			x += 10.0
			draw_string(mono_med, Vector2(x, y), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, ch_col)
			x += mono_med.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x + 6.0
			if i < max_steps - 1 and x < size.x - 24.0:
				draw_string(mono_med, Vector2(x, y), "→", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink_mute)
				x += 14.0


# --- State ---
var _blueprints: Array = []
var _active_index: int = 0
var _active_bp: Dictionary = {}
var _mat_palette: Dictionary = {}
var _progression_store: ProgressionStoreCls = null
var _current_tab: String = TAB_SUMMARY
var _reported_tab: String = TAB_SUMMARY
var _anatomy_enabled: bool = false
var _moves_show_graph: bool = false
var _selected_move_slot: int = 1
var _suppress_move_preview_fx: bool = false
var _metamorphosis_rim_timer: float = 0.0
var _metamorphosis_rim_duration: float = 1.65
var _metamorphosis_base_rim: float = 0.28

# Left 68% Stage & 3D Studio Turntable
var _stage_field: ColorRect = null
var _stage_mat: ShaderMaterial = null
var _stage_top_col: Color = Color("#DE7A56")
var _stage_bot_col: Color = Color("#C25E3C")
var _stage_color_tween: Tween = null
var _watermark_crest: MaterialWatermarkCrest = null
var _sub_container: SubViewportContainer = null
var _sub_viewport: SubViewport = null
var _studio_root: Node3D = null
var _turntable_pivot: Node3D = null
var _studio_camera: Camera3D = null
var _studio_driver: RigDriver = null
var _studio_skeleton: Skeleton3D = null
var _studio_materializer: MaterializerCls = null
var _studio_vfx: StudioVFXRig = null
var _anatomy_overlay: AnatomyOverlay = null
var _stage_divider: ColorRect = null
var _cached_handle_node: Node3D = null
var _cached_handle_local_pos: Vector3 = Vector3.ZERO
var _cached_handle_valid: bool = false

var _orbit_yaw: float = 0.78
var _orbit_pitch: float = -0.12
var _orbit_dragging: bool = false
var _drag_moved: float = 0.0
var _orbit_auto_drift: bool = true
var _orbit_base_dist: float = 2.85
var _cam_trauma: float = 0.0
var _cam_zoom_punch: float = 0.0
var _spin_velocity_accum: float = 0.0
var _dizzy_cooldown: float = 0.0

# Floating Top-Left Identity Header & Carousel Pager
var _pager_count_lbl: Label = null
var _stage_mat_meta_lbl: Label = null
var _stage_title_rtl: RichTextLabel = null
var _stage_discovery_row: HBoxContainer = null
var _btn_anatomy_toggle: PillBtnCls = null

# Floating Bottom-Center Pokémon Studio Action Dock + Action Toast
var _action_toast_panel: PanelContainer = null
var _action_toast_lbl: Label = null
var _action_toast_timer: float = 0.0
var _btn_dock_pet: StudioDockButton = null
var _btn_dock_strike: StudioDockButton = null
var _btn_dock_special: StudioDockButton = null
var _btn_dock_ult: StudioDockButton = null
var _btn_dock_nyc: StudioDockButton = null
var _btn_dock_scan: StudioDockButton = null
var _btn_dock_room: StudioDockButton = null

# Right 32% Unified Optical Obsidian Editorial Column
var _right_drawer_panel: PanelContainer = null
var _drawer_bg_color: Color = UIKit.V3_OBSIDIAN
var _tab_hairline: ColorRect = null
var _tab_buttons: Dictionary = {}
var _tab_underlines: Dictionary = {}
var _tab_pages: Dictionary = {}

# Tab 1: SUMMARY (clean borderless stat radar + 3-Stage Evolution rail + affinities!)
var _stat_radar: CleanStatRadar = null
var _evo_stage_panel: EvoStagePanelCls = null
var _summary_rule_1: ColorRect = null
var _summary_aff_hdr: Label = null
var _affinities_strip: StrongAffinitiesStrip = null
var _summary_rule_2: ColorRect = null
var _field_note_lbl: Label = null
var _voice_footer_lbl: Label = null

# Tab 2: MOVES (Clean interactive move list + toggleable Astrolabe graph!)
var _moves_hdr_lbl: Label = null
var _btn_moves_toggle: Button = null
var _moves_list_box: VBoxContainer = null
var _move_rows: Array[MoveListRow] = []
var _constellation: ConstellationCls = null
var _move_detail_rule: ColorRect = null
var _move_detail_title: Label = null
var _move_detail_flow: ReactionFlowStrip = null
var _move_detail_flavor: Label = null

# Tab 3: ORIGIN (Borderless Object-DNA list + 4-circle pigment dots!)
var _origin_hdr_lbl: Label = null
var _dna_rows_box: VBoxContainer = null
var _origin_rule: ColorRect = null
var _origin_pigment_dots: OriginPigmentDots = null
var _origin_object_lbl: Label = null
var _origin_specs_lbl: Label = null
var _origin_pioneer_row: HBoxContainer = null

# Tab 4: DEX (Spacious 2-column species grid!)
var _index_hdr_lbl: Label = null
var _index_count_lbl: Label = null
var _index_grid: GridContainer = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_layout()
	visibility_changed.connect(_sync_studio_active_state)
	_sync_studio_active_state()


func _sync_studio_active_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	set_process(active)
	if _sub_viewport != null and is_instance_valid(_sub_viewport):
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.set_process(active)
	if _studio_vfx != null and is_instance_valid(_studio_vfx):
		_studio_vfx.set_process(active)


func set_blueprints(blueprints: Array, active_idx: int = 0) -> void:
	_blueprints = blueprints.duplicate()
	if not _blueprints.is_empty():
		show_specimen(clampi(active_idx, 0, _blueprints.size() - 1), false)


func set_progression_store(store: ProgressionStoreCls) -> void:
	_progression_store = store
	if _constellation != null:
		_constellation.set_progression_store(store)
	if not _active_bp.is_empty():
		_refresh_moves_from_blueprint(_active_bp, _constellation.get_selected_node().get("index", _selected_move_slot) if _constellation != null else _selected_move_slot)


func get_progression_store() -> ProgressionStoreCls:
	return _progression_store


func play_studio_metamorphosis_celebration(ability_name: String, channel: String = "Thermal", slot_label: String = "EVOLUTION") -> void:
	var gold_col := Color("#FFD55E")
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.clear_studio_showcase_freeze()
		_studio_driver.trigger_studio_showcase("ultimate", gold_col)
		_studio_driver.trigger_status_glow(gold_col, 0.94)
		var u: Dictionary = _active_bp.get("shader_uniforms", {})
		_metamorphosis_base_rim = float(u.get("rim_strength", 0.28))
		_metamorphosis_rim_timer = _metamorphosis_rim_duration
		if _studio_driver.body_material != null:
			_studio_driver.body_material.set_shader_parameter("rim_strength", minf(1.0, _metamorphosis_base_rim + 0.52))
	if _studio_vfx != null:
		_studio_vfx.play_fx(channel, "metamorphosis", _creature_height_m())
	if _constellation != null:
		_constellation.trigger_attunement_flash()
	_cam_trauma = 0.36
	# Gently pull back during metamorphosis burst so jumping ears & ascending halo rings never clip top header!
	_cam_zoom_punch = -0.22
	_sync_studio_camera()
	var c_name: String = String(_active_bp.get("display_name", "Scanmon")).to_upper()
	_show_action_toast("✦ %s EVOLVED  ·  %s  [%s]" % [c_name, ability_name.to_upper(), slot_label.to_upper()], gold_col, 3.0)


func show_specimen(idx: int, animate_color: bool = true) -> void:
	if _blueprints.is_empty():
		return
	_active_index = clampi(idx, 0, _blueprints.size() - 1)
	_active_bp = _blueprints[_active_index]
	var tax: Dictionary = _active_bp.get("taxonomy", {})
	var dom_mat: String = String(tax.get("dominant_material", "ceramic_mineral"))
	_mat_palette = UIKit.get_material_palette(dom_mat)

	if _studio_vfx != null:
		_studio_vfx.stop_fx()
	if _action_toast_panel != null:
		_action_toast_panel.visible = false
	_action_toast_timer = 0.0
	_metamorphosis_rim_timer = 0.0
	_apply_tonal_world(animate_color)
	_mount_studio_creature(_active_bp)
	_populate_editorial_column(_active_bp)
	_rebuild_discovery_index()


func _cycle_specimen(delta_idx: int) -> void:
	if _blueprints.size() <= 1:
		return
	var next_idx: int = posmod(_active_index + delta_idx, _blueprints.size())
	show_specimen(next_idx, true)
	specimen_selected.emit(next_idx)


func set_tab(tab_name: String) -> void:
	var raw := tab_name.strip_edges().to_upper()
	var canonical := raw
	match raw:
		"OVERVIEW", "SUMMARY":
			canonical = TAB_SUMMARY
		"ABILITIES", "MOVES":
			canonical = TAB_MOVES
		"ANATOMY", "ORIGIN":
			canonical = TAB_ORIGIN
		"INDEX", "DEX", "FIELD GUIDE", "CODEX":
			canonical = TAB_DEX
		_:
			canonical = TAB_SUMMARY
			raw = TAB_SUMMARY

	_current_tab = canonical
	_reported_tab = raw
	var ink_prim: Color = UIKit.V3_IVORY
	var ink_mute: Color = UIKit.V3_MUTED
	var accent: Color = (_mat_palette.get("accent", Color("#C85631")) as Color).lightened(0.24)
	for key in _tab_pages.keys():
		(_tab_pages[key] as Control).visible = (key == canonical)
		var is_act: bool = (key == canonical)
		var btn: Button = _tab_buttons[key]
		btn.add_theme_color_override("font_color", ink_prim if is_act else ink_mute)
		btn.add_theme_color_override("font_hover_color", ink_prim)
		(_tab_underlines[key] as ColorRect).color = accent if is_act else Color(0, 0, 0, 0)
	set_anatomy_overlay_enabled(canonical == TAB_ORIGIN)


func get_current_tab() -> String:
	return _reported_tab


func set_moves_view_mode(show_graph: bool) -> void:
	_moves_show_graph = show_graph
	if _moves_list_box != null:
		_moves_list_box.visible = not show_graph
	if _constellation != null:
		_constellation.visible = show_graph
	if _moves_hdr_lbl != null:
		_moves_hdr_lbl.text = "EVOLUTION" if show_graph else "MOVES"
	if _btn_moves_toggle != null:
		_btn_moves_toggle.text = "LIST" if show_graph else "EVOLVE"


func set_anatomy_overlay_enabled(enabled: bool) -> void:
	_anatomy_enabled = enabled
	if _anatomy_overlay != null:
		_anatomy_overlay.show_pins = enabled
		_anatomy_overlay.queue_redraw()
	if _btn_anatomy_toggle != null:
		_btn_anatomy_toggle.set_caption("ANATOMY ON" if enabled else "ANATOMY")


func get_constellation() -> ConstellationCls:
	return _constellation


func get_specimen_pill_count() -> int:
	return _blueprints.size()


func set_studio_orbit(yaw: float, pitch: float = -0.12) -> void:
	_orbit_yaw = yaw
	_orbit_pitch = pitch
	_orbit_auto_drift = false
	_sync_studio_camera()
	_refresh_anatomy_projections()


func play_studio_materialization(duration_s: float = 2.1) -> void:
	if _studio_materializer == null or _studio_driver == null or not is_instance_valid(_studio_driver):
		return
	var accent: Color = _mat_palette.get("accent", Color("#DE7A56"))
	var secondary: Color = Color("#5CD8FF")
	_studio_materializer.play_materialization(_studio_driver, accent, secondary, duration_s)


func set_materialization_preview(progress_01: float) -> void:
	if _studio_materializer == null or _studio_driver == null or not is_instance_valid(_studio_driver):
		return
	var accent: Color = _mat_palette.get("accent", Color("#DE7A56"))
	var secondary: Color = Color("#5CD8FF")
	_studio_materializer.set_preview_progress(_studio_driver, progress_01, accent, secondary)


func stop_studio_materialization() -> void:
	if _studio_materializer != null and is_instance_valid(_studio_materializer):
		_studio_materializer.stop_and_cleanup()


func _primary_channel_for_slot(slot_idx: int) -> String:
	var abls: Array = _active_bp.get("abilities", [])
	if slot_idx >= 0 and slot_idx < abls.size():
		var tags: Array = (abls[slot_idx] as Dictionary).get("channel_tags", [])
		if not tags.is_empty():
			return String(tags[0])
	return "Kinetic"


func _ability_name_for_slot(slot_idx: int, fallback: String) -> String:
	var abls: Array = _active_bp.get("abilities", [])
	if slot_idx >= 0 and slot_idx < abls.size():
		return String((abls[slot_idx] as Dictionary).get("display_name", fallback))
	return fallback


func _creature_height_m() -> float:
	if _studio_driver != null:
		return float(_studio_driver.get_capsule_spec().get("height_m", 0.92))
	return float(_active_bp.get("morphology", {}).get("height_m", 0.92))


func trigger_studio_action(kind: String) -> void:
	var norm := kind.strip_edges().to_lower()
	match norm:
		"pet", "cry":
			_trigger_stage_pet()
		"strike":
			trigger_studio_move_preview(0)
		"special":
			trigger_studio_move_preview(1)
		"ultimate":
			trigger_studio_move_preview(3)
		_:
			_trigger_stage_pet()


func trigger_studio_move_preview(slot_index: int) -> void:
	var clamped_slot: int = clampi(slot_index, 0, 3)
	_selected_move_slot = clamped_slot
	for i in range(_move_rows.size()):
		_move_rows[i].set_selected(i == clamped_slot)
	if _constellation != null and _constellation.get_node_count() > clamped_slot:
		_suppress_move_preview_fx = true
		_constellation.select_node(clamped_slot, true)
		_suppress_move_preview_fx = false

	var channel: String = _primary_channel_for_slot(clamped_slot)
	var move_name: String = _ability_name_for_slot(clamped_slot, "Move")
	var action_kind: String = "strike" if clamped_slot == 0 else ("ultimate" if clamped_slot == 3 else "special")
	var ch_col: Color = UIKit.get_channel_color(channel)

	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.clear_studio_showcase_freeze()
		_studio_driver.trigger_studio_showcase(action_kind, ch_col)
	if _studio_vfx != null:
		_studio_vfx.play_fx(channel, action_kind, _creature_height_m())

	_cam_trauma = 0.52 if action_kind == "ultimate" else (0.34 if action_kind == "special" else 0.22)
	_cam_zoom_punch = 0.28 if action_kind == "ultimate" else (0.18 if action_kind == "special" else 0.11)

	var c_name: String = String(_active_bp.get("display_name", "Scanmon")).to_upper()
	_show_action_toast("%s  ·  %s  [%s]" % [c_name, move_name.to_upper(), channel.to_upper()], ch_col, 2.2)

	match action_kind:
		"strike":
			if _btn_dock_strike != null:
				_btn_dock_strike.trigger_flash()
		"special":
			if _btn_dock_special != null:
				_btn_dock_special.trigger_flash()
		"ultimate":
			if _btn_dock_ult != null:
				_btn_dock_ult.trigger_flash()

	studio_preview_action_triggered.emit(action_kind, channel, _active_bp)


## Deterministic mid-action studio showcase preview state (for crisp Metal 4.0 captures!).
func set_studio_showcase_preview_state(kind: String, slot_index: int = -1) -> void:
	var norm := kind.strip_edges().to_lower()
	if norm.is_empty() or norm == "idle" or norm == "none":
		if _studio_driver != null and is_instance_valid(_studio_driver):
			_studio_driver.clear_studio_showcase_freeze()
		if _studio_vfx != null:
			_studio_vfx.stop_fx()
		if _action_toast_panel != null:
			_action_toast_panel.visible = false
		return

	var resolved_slot: int = slot_index
	if resolved_slot < 0:
		match norm:
			"strike":
				resolved_slot = 0
			"special":
				resolved_slot = 1
			"ultimate":
				resolved_slot = 3
			_:
				resolved_slot = 1

	var channel: String = "Kinetic" if norm == "pet" else _primary_channel_for_slot(resolved_slot)
	var ch_col: Color = Color("#FFD87A") if norm == "pet" else UIKit.get_channel_color(channel)
	var snap_t: float = 0.44 if norm == "strike" else (0.48 if norm == "special" else (0.52 if norm == "ultimate" else 0.38))

	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.set_studio_showcase_pose_at(norm, snap_t, ch_col)
	if _studio_vfx != null:
		_studio_vfx.set_preview_snapshot(channel, norm, _creature_height_m(), snap_t)

	var c_name: String = String(_active_bp.get("display_name", "Scanmon")).to_upper()
	if norm == "pet" or norm == "cry":
		_show_action_toast("%s  ·  DELIGHTED CRY" % c_name, Color("#FFD87A"), 4.0)
	else:
		var m_name: String = _ability_name_for_slot(resolved_slot, norm.to_upper())
		_show_action_toast("%s  ·  %s  [%s]" % [c_name, m_name.to_upper(), channel.to_upper()], ch_col, 4.0)
		if resolved_slot >= 0 and resolved_slot < _move_rows.size():
			_selected_move_slot = resolved_slot
			for i in range(_move_rows.size()):
				_move_rows[i].set_selected(i == resolved_slot)


func _show_action_toast(msg: String, _edge_col: Color, duration: float = 2.4) -> void:
	if _action_toast_panel == null or _action_toast_lbl == null:
		return
	_action_toast_lbl.text = msg
	_action_toast_panel.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(UIKit.V4_GLASS, UIKit.V4_HAIRLINE_HI, 1, UIKit.V4_RADIUS_MD, 14, 5)
	)
	_action_toast_panel.visible = true
	_action_toast_timer = duration


func _build_layout() -> void:
	var hbox := HBoxContainer.new()
	hbox.name = "SplitRoot"
	hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	hbox.add_theme_constant_override("separation", 0)
	add_child(hbox)

	# =========================================================================
	# LEFT 68% - FULL-BLEED LUMINOUS 3D STUDIO STAGE + FLOATING POKÉMON ACTION DOCK
	# =========================================================================
	var left_stage := Control.new()
	left_stage.name = "LeftCreatureStage"
	left_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_stage.size_flags_stretch_ratio = 0.68
	left_stage.clip_contents = true
	hbox.add_child(left_stage)

	# Continuous sunlit Material-Family gradient + soft spotlight vignette
	_stage_field = ColorRect.new()
	_stage_field.name = "MaterialColorField"
	_stage_field.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_field.color = Color.WHITE
	_stage_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grad_sh := Shader.new()
	grad_sh.code = """shader_type canvas_item;
uniform vec3 col_top : source_color = vec3(0.871, 0.478, 0.337);
uniform vec3 col_bot : source_color = vec3(0.761, 0.369, 0.235);
uniform vec3 col_drawer : source_color = vec3(0.047, 0.055, 0.075);
void fragment() {
	vec3 grad = mix(col_top, col_bot, smoothstep(0.0, 1.0, UV.y));
	vec2 d = UV - vec2(0.50, 0.44);
	float r = length(d * vec2(1.0, 1.12));
	float key_glow = exp(-r * r * 3.0) * 0.14;
	float edge_vig = smoothstep(0.48, 1.08, r) * 0.11;
	vec3 lit = grad + vec3(key_glow) - vec3(edge_vig * 0.62);
	float bridge = smoothstep(0.92, 1.0, UV.x) * 0.22;
	COLOR = vec4(mix(lit, col_drawer, bridge), 1.0);
}
"""
	_stage_mat = ShaderMaterial.new()
	_stage_mat.shader = grad_sh
	_stage_field.material = _stage_mat
	left_stage.add_child(_stage_field)

	# Subtle geometric architectural astrolabe watermark
	_watermark_crest = MaterialWatermarkCrest.new()
	_watermark_crest.name = "MaterialOrderWatermark"
	_watermark_crest.set_anchors_preset(Control.PRESET_FULL_RECT)
	_watermark_crest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_stage.add_child(_watermark_crest)

	# Dedicated 3D Studio SubViewport (isolated World3D, transparent_bg, MSAA 4x)
	_sub_container = SubViewportContainer.new()
	_sub_container.name = "StudioViewportContainer"
	_sub_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sub_container.stretch = true
	_sub_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_sub_container.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_sub_container.gui_input.connect(_on_stage_gui_input)
	left_stage.add_child(_sub_container)

	_sub_viewport = SubViewport.new()
	_sub_viewport.name = "StudioSubViewport"
	_sub_viewport.own_world_3d = true
	_sub_viewport.transparent_bg = true
	_sub_viewport.msaa_3d = Viewport.MSAA_4X
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	_sub_container.add_child(_sub_viewport)
	if _sub_viewport.world_3d != null:
		PhysicsServer3D.space_set_active(_sub_viewport.world_3d.space, false)

	_setup_studio_world()

	# Live Skeleton3D bone-projected anatomical callout overlay
	_anatomy_overlay = AnatomyOverlay.new()
	_anatomy_overlay.name = "AnatomyCalloutOverlay"
	_anatomy_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_anatomy_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_stage.add_child(_anatomy_overlay)

	# --- TOP-LEFT FLOATING MINIMAL IDENTITY HEADER (ZERO BOXES!) ---
	var stage_top_left := VBoxContainer.new()
	stage_top_left.name = "FloatingIdentityHeader"
	stage_top_left.set_anchors_preset(Control.PRESET_TOP_LEFT)
	stage_top_left.offset_left = 30
	stage_top_left.offset_top = 24
	stage_top_left.offset_right = 540
	stage_top_left.offset_bottom = 148
	stage_top_left.add_theme_constant_override("separation", 5)
	stage_top_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_stage.add_child(stage_top_left)

	# Sleek inline carousel pager: <  01 / 05  >  ·  CERAMIC MINERAL · ICONIC
	var pager_row := HBoxContainer.new()
	pager_row.add_theme_constant_override("separation", 8)
	stage_top_left.add_child(pager_row)

	var btn_prev := _make_pager_arrow_btn("<")
	btn_prev.pressed.connect(func(): _cycle_specimen(-1))
	pager_row.add_child(btn_prev)

	_pager_count_lbl = UIKit.make_mono_label("01 / 05", 11, Color.WHITE, true)
	_pager_count_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pager_row.add_child(_pager_count_lbl)

	var btn_next := _make_pager_arrow_btn(">")
	btn_next.pressed.connect(func(): _cycle_specimen(1))
	pager_row.add_child(btn_next)

	var sep_dot := UIKit.make_mono_label("·", 11, Color(1, 1, 1, 0.45), true)
	sep_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pager_row.add_child(sep_dot)

	_stage_mat_meta_lbl = UIKit.make_mono_label("CERAMIC MINERAL  ·  ICONIC", 10, Color(1.0, 1.0, 1.0, 0.80), true)
	_stage_mat_meta_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pager_row.add_child(_stage_mat_meta_lbl)

	# Hero QOVES two-tone display title floating directly on open studio canvas
	_stage_title_rtl = UIKit.make_two_tone_title("Kilnmug", "ceramic mug", 34, true)
	stage_top_left.add_child(_stage_title_rtl)

	# Optional floating Pioneer / Form Variant prestige ribbon (hidden for canonical)
	_stage_discovery_row = HBoxContainer.new()
	_stage_discovery_row.add_theme_constant_override("separation", 6)
	_stage_discovery_row.visible = false
	stage_top_left.add_child(_stage_discovery_row)

	var white_rule := UIKit.make_hairline(true, Color(1.0, 1.0, 1.0, 0.24))
	white_rule.custom_minimum_size = Vector2(148, 1)
	white_rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	stage_top_left.add_child(white_rule)

	# --- TOP-RIGHT MINIMAL SINGLE PIN TOGGLE ---
	var stage_tools := HBoxContainer.new()
	stage_tools.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	stage_tools.offset_left = -168
	stage_tools.offset_right = -24
	stage_tools.offset_top = 24
	stage_tools.offset_bottom = 60
	stage_tools.alignment = BoxContainer.ALIGNMENT_END
	left_stage.add_child(stage_tools)

	_btn_anatomy_toggle = PillBtnCls.new()
	_btn_anatomy_toggle.configure("ANATOMY", "triangle", PillBtnCls.VariantStyle.FROSTED_ON_COLOR, Color.WHITE, false)
	_btn_anatomy_toggle.pressed.connect(func():
		set_anatomy_overlay_enabled(not _anatomy_enabled)
	)
	stage_tools.add_child(_btn_anatomy_toggle)

	# --- BOTTOM-CENTER FLOATING POKÉMON PREVIEW ACTION DOCK + SUBTLE TOAST ---
	var bot_center_wrap := VBoxContainer.new()
	bot_center_wrap.name = "BottomCenterDockWrap"
	bot_center_wrap.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot_center_wrap.offset_left = 18
	bot_center_wrap.offset_right = -18
	bot_center_wrap.offset_top = -102
	bot_center_wrap.offset_bottom = -20
	bot_center_wrap.alignment = BoxContainer.ALIGNMENT_END
	bot_center_wrap.add_theme_constant_override("separation", 8)
	bot_center_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_stage.add_child(bot_center_wrap)

	var toast_center := CenterContainer.new()
	toast_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bot_center_wrap.add_child(toast_center)

	_action_toast_panel = PanelContainer.new()
	_action_toast_panel.name = "StudioActionToast"
	_action_toast_panel.visible = false
	_action_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_toast_panel.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(UIKit.V4_GLASS, UIKit.V4_HAIRLINE_HI, 1, UIKit.V4_RADIUS_MD, 14, 5)
	)
	_action_toast_lbl = UIKit.make_mono_label("", 10, Color.WHITE, true)
	_action_toast_panel.add_child(_action_toast_lbl)
	toast_center.add_child(_action_toast_panel)

	var dock_center := CenterContainer.new()
	dock_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bot_center_wrap.add_child(dock_center)

	var dock_capsule := PanelContainer.new()
	dock_capsule.name = "PokemonPreviewActionDock"
	dock_capsule.add_theme_stylebox_override(
		"panel",
		UIKit.make_box(UIKit.V4_GLASS, UIKit.V4_HAIRLINE_HI, 1, UIKit.V4_RADIUS_MD, 8, 6, 12, Color(0.0, 0.0, 0.0, 0.36))
	)
	dock_center.add_child(dock_capsule)

	var dock_row := HBoxContainer.new()
	dock_row.add_theme_constant_override("separation", 5)
	dock_capsule.add_child(dock_row)

	_btn_dock_pet = StudioDockButton.new()
	_btn_dock_pet.configure_btn("PET", "circle", Color("#FFD166"), false, false)
	_btn_dock_pet.pressed.connect(func(): trigger_studio_action("pet"))
	dock_row.add_child(_btn_dock_pet)

	_btn_dock_strike = StudioDockButton.new()
	_btn_dock_strike.configure_btn("STRIKE", "Kinetic", Color("#FF995A"), false, true)
	_btn_dock_strike.pressed.connect(func(): trigger_studio_action("strike"))
	dock_row.add_child(_btn_dock_strike)

	_btn_dock_special = StudioDockButton.new()
	_btn_dock_special.configure_btn("SPECIAL", "Fluid", Color("#46C8FF"), false, true)
	_btn_dock_special.pressed.connect(func(): trigger_studio_action("special"))
	dock_row.add_child(_btn_dock_special)

	_btn_dock_ult = StudioDockButton.new()
	_btn_dock_ult.configure_btn("ULTIMATE", "Thermal", Color("#FF7340"), false, true)
	_btn_dock_ult.pressed.connect(func(): trigger_studio_action("ultimate"))
	dock_row.add_child(_btn_dock_ult)

	# Crisp vertical glass divider inside dock
	var div_wrap := CenterContainer.new()
	div_wrap.custom_minimum_size = Vector2(10, 24)
	var vdiv := ColorRect.new()
	vdiv.custom_minimum_size = Vector2(1, 20)
	vdiv.color = Color(1.0, 1.0, 1.0, 0.22)
	div_wrap.add_child(vdiv)
	dock_row.add_child(div_wrap)

	_btn_dock_nyc = StudioDockButton.new()
	_btn_dock_nyc.configure_btn("ENTER WORLD", "diamond", UIKit.V4_ACCENT, true, false)
	_btn_dock_nyc.pressed.connect(func(): step_into_nyc_pressed.emit())
	dock_row.add_child(_btn_dock_nyc)

	_btn_dock_scan = StudioDockButton.new()
	_btn_dock_scan.configure_btn("SCAN", "circle", UIKit.V4_INK_SECONDARY, false, false)
	_btn_dock_scan.pressed.connect(func(): scan_object_pressed.emit())
	dock_row.add_child(_btn_dock_scan)

	_btn_dock_room = StudioDockButton.new()
	_btn_dock_room.configure_btn("ROOM", "hex", UIKit.V4_INK_SECONDARY, false, false)
	_btn_dock_room.pressed.connect(func(): open_room_lobby_pressed.emit())
	dock_row.add_child(_btn_dock_room)

	# Whisper thin obsidian seam between 68% Sunlit Stage and 32% Optical Obsidian Drawer
	_stage_divider = UIKit.make_hairline(false, UIKit.V3_HAIRLINE_HI)
	hbox.add_child(_stage_divider)

	# =========================================================================
	# RIGHT 32% - UNIFIED OPTICAL OBSIDIAN EDITORIAL COLUMN (#0C0E13)
	# =========================================================================
	_right_drawer_panel = PanelContainer.new()
	_right_drawer_panel.name = "RightEditorialDrawer"
	_right_drawer_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_drawer_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_drawer_panel.size_flags_stretch_ratio = 0.32
	_right_drawer_panel.clip_contents = true
	_right_drawer_panel.add_theme_stylebox_override("panel", UIKit.make_box(UIKit.V3_OBSIDIAN, Color(0, 0, 0, 0), 0, 0, 24, 18))
	hbox.add_child(_right_drawer_panel)

	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_theme_constant_override("separation", 12)
	_right_drawer_panel.add_child(rv)

	# --- 1. Sleek Top Tab Underline Rail: SUMMARY · MOVES · ORIGIN · DEX ---
	var tab_wrap := VBoxContainer.new()
	tab_wrap.add_theme_constant_override("separation", 0)
	rv.add_child(tab_wrap)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 18)
	tab_wrap.add_child(tab_row)

	for t_name in [TAB_SUMMARY, TAB_MOVES, TAB_ORIGIN, TAB_DEX]:
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", 6)
		tab_row.add_child(tv)

		var tb := Button.new()
		tb.text = t_name
		tb.flat = true
		tb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tb.add_theme_font_override("font", UIKit.font_mono_med())
		tb.add_theme_font_size_override("font_size", 11)
		tb.add_theme_color_override("font_color", Color("#83523E"))
		tb.add_theme_color_override("font_hover_color", Color("#2A150D"))
		tb.add_theme_color_override("font_focus_color", Color("#2A150D"))
		tb.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var captured_tab: String = t_name
		tb.pressed.connect(func(): set_tab(captured_tab))
		tv.add_child(tb)

		var ul := ColorRect.new()
		ul.custom_minimum_size = Vector2(0, 2)
		ul.color = Color(0, 0, 0, 0)
		tv.add_child(ul)

		_tab_buttons[t_name] = tb
		_tab_underlines[t_name] = ul

	_tab_hairline = UIKit.make_hairline(true, Color("#D8B09B"))
	tab_wrap.add_child(_tab_hairline)

	# --- 2. Smooth Alpha-Faded Scrollable Tab Stack (v5 FadedScrollContainer!) ---
	var tab_scroll := UIKit.make_faded_scroll(UIKit.V4_BG_SOLID, UIKit.V5_SCROLL_FADE_PX)
	tab_scroll.name = "DrawerTabScroll"
	tab_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(tab_scroll)

	var tab_stack := MarginContainer.new()
	tab_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab_stack.add_theme_constant_override("margin_top", 2)
	tab_stack.add_theme_constant_override("margin_bottom", 12)
	tab_scroll.add_content(tab_stack)

	_build_summary_tab(tab_stack)
	_build_moves_tab(tab_stack)
	_build_origin_tab(tab_stack)
	_build_dex_tab(tab_stack)

	set_tab(TAB_SUMMARY)


func _make_pager_arrow_btn(sym: String) -> Button:
	var btn := Button.new()
	btn.text = sym
	btn.custom_minimum_size = Vector2(26, 24)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", UIKit.font_mono_med())
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_stylebox_override("normal", UIKit.make_box(Color(0.05, 0.065, 0.09, 0.45), UIKit.V4_HAIRLINE_HI, 1, UIKit.V4_RADIUS_SM, 0, 0))
	btn.add_theme_stylebox_override("hover", UIKit.make_box(Color(0.08, 0.10, 0.14, 0.72), UIKit.V4_INK_PRIMARY, 1, UIKit.V4_RADIUS_SM, 0, 0))
	btn.add_theme_stylebox_override("pressed", UIKit.make_box(UIKit.V4_INK_PRIMARY, UIKit.V4_INK_PRIMARY, 1, UIKit.V4_RADIUS_SM, 0, 0))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn


func _build_summary_tab(parent: Control) -> void:
	# MAX 3 CLEAN, BORDERLESS ELEMENTS + GENEROUS AIRY WHITESPACE!
	var page := VBoxContainer.new()
	page.name = "TabSummary"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 14)
	parent.add_child(page)
	_tab_pages[TAB_SUMMARY] = page

	# Element 1: Hero Borderless 5-Axis Stat Radar with inline numbers + quiet OVR diamond
	_stat_radar = CleanStatRadar.new()
	page.add_child(_stat_radar)

	# Element 1B: Interactive 3-Stage Physical Evolution Rail (Stage I -> II -> III + live EVOLVE!)
	_evo_stage_panel = EvoStagePanelCls.new()
	_evo_stage_panel.set_compact_mode(true)
	_evo_stage_panel.evolve_requested.connect(_on_studio_stage_evolve_requested)
	_evo_stage_panel.stage_preview_selected.connect(func(stage_num: int):
		if _studio_driver != null and is_instance_valid(_studio_driver) and _active_index < _blueprints.size():
			_studio_driver.apply_evolution_stage_visuals(stage_num, _blueprints[_active_index])
	)
	page.add_child(_evo_stage_panel)

	_summary_rule_1 = UIKit.make_hairline(true, Color("#D8B09B"))
	page.add_child(_summary_rule_1)

	# Element 2: Clean Horizontal Strong Affinities (top 2–3 signature channels ONLY!)
	var aff_block := VBoxContainer.new()
	aff_block.add_theme_constant_override("separation", 10)
	page.add_child(aff_block)

	_summary_aff_hdr = UIKit.make_mono_label("STRENGTHS", 9, UIKit.V4_INK_MUTED, true)
	aff_block.add_child(_summary_aff_hdr)

	_affinities_strip = StrongAffinitiesStrip.new()
	aff_block.add_child(_affinities_strip)

	_summary_rule_2 = UIKit.make_hairline(true, Color("#D8B09B"))
	page.add_child(_summary_rule_2)

	# Element 3: Concise 2-Line Pokédex-Style Field Note (ZERO hex code clutter!)
	var note_block := VBoxContainer.new()
	note_block.add_theme_constant_override("separation", 12)
	page.add_child(note_block)

	_field_note_lbl = UIKit.make_body_label(
		"Retains kiln heat inside its glazed hull, venting scalds across cobblestone plazas.",
		13,
		Color("#5C3424"),
		"regular"
	)
	_field_note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_block.add_child(_field_note_lbl)

	_voice_footer_lbl = UIKit.make_mono_label("CURIOUS  ·  CERAMIC CHIME", 9, Color("#83523E"), false)
	note_block.add_child(_voice_footer_lbl)


func _build_moves_tab(parent: Control) -> void:
	var page := VBoxContainer.new()
	page.name = "TabMoves"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 12)
	page.visible = false
	parent.add_child(page)
	_tab_pages[TAB_MOVES] = page

	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 8)
	page.add_child(hdr_row)

	_moves_hdr_lbl = UIKit.make_mono_label("MOVES", 9, UIKit.V4_INK_MUTED, true)
	_moves_hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_moves_hdr_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr_row.add_child(_moves_hdr_lbl)

	_btn_moves_toggle = Button.new()
	_btn_moves_toggle.text = "EVOLVE"
	_btn_moves_toggle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_btn_moves_toggle.add_theme_font_override("font", UIKit.font_mono_med())
	_btn_moves_toggle.add_theme_font_size_override("font_size", 9)
	_btn_moves_toggle.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_btn_moves_toggle.pressed.connect(func(): set_moves_view_mode(not _moves_show_graph))
	hdr_row.add_child(_btn_moves_toggle)

	# Mode A (Default): Clean borderless 4-Move interactive list
	_moves_list_box = VBoxContainer.new()
	_moves_list_box.add_theme_constant_override("separation", 4)
	page.add_child(_moves_list_box)

	_move_rows.clear()
	for i in range(4):
		var mr := MoveListRow.new()
		mr.move_clicked.connect(_on_move_row_clicked)
		_moves_list_box.add_child(mr)
		_move_rows.append(mr)

	# Mode B (Toggleable): Full 6-Node Astrolabe Evolution Constellation
	_constellation = ConstellationCls.new()
	_constellation.custom_minimum_size = Vector2(280, 272)
	_constellation.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_constellation.visible = false
	_constellation.node_selected.connect(_on_constellation_node_selected)
	_constellation.sidegrade_attune_requested.connect(_on_constellation_sidegrade_attune_requested)
	_constellation.sidegrade_revert_requested.connect(_on_constellation_sidegrade_revert_requested)
	if _progression_store != null:
		_constellation.set_progression_store(_progression_store)
	page.add_child(_constellation)

	# Clean borderless move detail footer
	_move_detail_rule = UIKit.make_hairline(true, Color("#D8B09B"))
	page.add_child(_move_detail_rule)

	var detail_v := VBoxContainer.new()
	detail_v.add_theme_constant_override("separation", 7)
	page.add_child(detail_v)

	_move_detail_title = UIKit.make_mono_label("ARC LANCE  ·  118 PTS", 10, Color("#2A150D"), true)
	detail_v.add_child(_move_detail_title)

	_move_detail_flow = ReactionFlowStrip.new()
	detail_v.add_child(_move_detail_flow)

	_move_detail_flavor = UIKit.make_body_label("", 12, Color("#5C3424"), "regular")
	_move_detail_flavor.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_v.add_child(_move_detail_flavor)


func _build_origin_tab(parent: Control) -> void:
	var page := VBoxContainer.new()
	page.name = "TabOrigin"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 14)
	page.visible = false
	parent.add_child(page)
	_tab_pages[TAB_ORIGIN] = page

	_origin_pioneer_row = HBoxContainer.new()
	_origin_pioneer_row.add_theme_constant_override("separation", 6)
	_origin_pioneer_row.visible = false
	page.add_child(_origin_pioneer_row)

	_origin_hdr_lbl = UIKit.make_mono_label("ORIGIN & MATERIALS", 9, UIKit.V4_INK_MUTED, true)
	page.add_child(_origin_hdr_lbl)

	# Hairline-separated minimalist anatomy mapping list (NO heavy cards!)
	_dna_rows_box = VBoxContainer.new()
	_dna_rows_box.add_theme_constant_override("separation", 10)
	page.add_child(_dna_rows_box)

	_origin_rule = UIKit.make_hairline(true, Color("#D8B09B"))
	page.add_child(_origin_rule)

	# Sleek 4-circle pigment dots beside generic object origin label
	var pig_v := VBoxContainer.new()
	pig_v.add_theme_constant_override("separation", 8)
	page.add_child(pig_v)

	var pig_row := HBoxContainer.new()
	pig_row.add_theme_constant_override("separation", 12)
	pig_v.add_child(pig_row)

	_origin_pigment_dots = OriginPigmentDots.new()
	_origin_pigment_dots.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pig_row.add_child(_origin_pigment_dots)

	_origin_object_lbl = UIKit.make_body_label("Glazed Terracotta Ceramic Mug", 13, Color("#2A150D"), "medium")
	_origin_object_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_origin_object_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pig_row.add_child(_origin_object_lbl)

	_origin_specs_lbl = UIKit.make_mono_label("CERAMIC MINERAL  ·  SPECKLED  ·  0.90 M", 9, Color("#83523E"), false)
	pig_v.add_child(_origin_specs_lbl)


func _build_dex_tab(parent: Control) -> void:
	var page := VBoxContainer.new()
	page.name = "TabDex"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 12)
	page.visible = false
	parent.add_child(page)
	_tab_pages[TAB_DEX] = page

	var idx_head := HBoxContainer.new()
	page.add_child(idx_head)
	_index_hdr_lbl = UIKit.make_mono_label("SPECIES TREE / DEX", 9, UIKit.V4_INK_MUTED, true)
	_index_hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	idx_head.add_child(_index_hdr_lbl)
	_index_count_lbl = UIKit.make_mono_label("08 SPECIES", 9, Color("#2A150D"), true)
	idx_head.add_child(_index_count_lbl)

	var open_tree_btn := Button.new()
	open_tree_btn.text = "OPEN SPECIES ATLAS  [K]"
	open_tree_btn.custom_minimum_size = Vector2(0.0, 34.0)
	open_tree_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	open_tree_btn.add_theme_font_override("font", UIKit.font_mono_med())
	open_tree_btn.add_theme_font_size_override("font_size", 9)
	open_tree_btn.add_theme_color_override("font_color", DS.INK_PRIMARY)
	open_tree_btn.add_theme_stylebox_override("normal", DS.make_panel_style(DS.SURFACE, DS.HAIRLINE_HI, DS.RADIUS_SHARP, 10, 6))
	open_tree_btn.add_theme_stylebox_override("hover", DS.make_panel_style(DS.SIGNAL, DS.INK_PRIMARY, DS.RADIUS_SHARP, 10, 6))
	open_tree_btn.pressed.connect(func(): open_species_tree_requested.emit())
	page.add_child(open_tree_btn)

	var scroll := UIKit.make_faded_scroll(DS.BG_CANVAS, 28.0)
	scroll.name = "DexGridFadedScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	# Single-column Swiss architectural roster stack so EVERY species name reads 100% untruncated!
	_index_grid = GridContainer.new()
	_index_grid.columns = 1
	_index_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_index_grid.add_theme_constant_override("h_separation", 6)
	_index_grid.add_theme_constant_override("v_separation", 6)
	scroll.add_content(_index_grid)


func _setup_studio_world() -> void:
	_studio_root = Node3D.new()
	_studio_root.name = "StudioWorldRoot"
	_sub_viewport.add_child(_studio_root)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#F2F4F8")
	env.ambient_light_energy = 0.74
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	_studio_root.add_child(we)

	var key_light := DirectionalLight3D.new()
	key_light.name = "StudioKeyLight"
	key_light.light_color = Color("#FFF9F0")
	key_light.light_energy = 1.62
	key_light.shadow_enabled = true
	key_light.rotation_degrees = Vector3(-36.0, 38.0, 0.0)
	_studio_root.add_child(key_light)

	var fill_light := DirectionalLight3D.new()
	fill_light.name = "StudioFillLight"
	fill_light.light_color = Color("#D8EBFF")
	fill_light.light_energy = 0.58
	fill_light.rotation_degrees = Vector3(-16.0, -112.0, 0.0)
	_studio_root.add_child(fill_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.name = "StudioRimLight"
	rim_light.light_color = Color("#FFFFFF")
	rim_light.light_energy = 1.12
	rim_light.rotation_degrees = Vector3(-18.0, 156.0, 0.0)
	_studio_root.add_child(rim_light)

	# Soft translucent feathered contact shadow disc
	var shadow_disc := MeshInstance3D.new()
	shadow_disc.name = "StudioContactShadow"
	var quad := QuadMesh.new()
	quad.size = Vector2(2.05, 2.05)
	shadow_disc.mesh = quad
	shadow_disc.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	shadow_disc.position = Vector3(0.0, 0.002, 0.0)
	var sh_shadow := Shader.new()
	sh_shadow.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, unshaded, cull_disabled;
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float edge_fade = 1.0 - smoothstep(0.24, 0.96, r);
	float soft = exp(-r * r * 5.2) * edge_fade * 0.28;
	ALBEDO = vec3(0.05, 0.04, 0.06);
	ALPHA = soft;
}
"""
	var smat := ShaderMaterial.new()
	smat.shader = sh_shadow
	shadow_disc.material_override = smat
	_studio_root.add_child(shadow_disc)

	# Live pre-allocated 3D Studio VFX Rig!
	_studio_vfx = StudioVFXRig.new()
	_studio_vfx.name = "StudioVFXRig"
	_studio_root.add_child(_studio_vfx)

	_studio_materializer = MaterializerCls.new()
	_studio_materializer.name = "StudioCreatureMaterializer"
	_studio_root.add_child(_studio_materializer)

	_turntable_pivot = Node3D.new()
	_turntable_pivot.name = "StudioCameraPivot"
	_turntable_pivot.position = Vector3(0.0, 0.44, 0.0)
	_studio_root.add_child(_turntable_pivot)

	_studio_camera = Camera3D.new()
	_studio_camera.name = "StudioCamera"
	_studio_camera.fov = 33.0
	_studio_camera.near = 0.05
	_studio_camera.far = 30.0
	_studio_camera.position = Vector3(0.0, 0.0, 2.85)
	_studio_camera.current = true
	_turntable_pivot.add_child(_studio_camera)
	_sync_studio_camera()


func _mount_studio_creature(bp: Dictionary) -> void:
	if _studio_materializer != null and is_instance_valid(_studio_materializer):
		_studio_materializer.stop_and_cleanup()
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.queue_free()
		_studio_driver = null
	_studio_skeleton = null

	var drv := Assembler.assemble_creature(bp, Color("#E4F1FF"))
	if drv == null:
		return
	drv.studio_alive_mode = true
	_studio_driver = drv
	_studio_root.add_child(_studio_driver)
	_studio_driver.position = Vector3.ZERO
	_studio_driver.trigger_squash_impulse(0.84)
	_studio_skeleton = Assembler._find_skeleton(_studio_driver.model_root)
	_cached_handle_node = null
	_cached_handle_local_pos = Vector3.ZERO
	_cached_handle_valid = false
	_precompute_handle_anchor(_studio_driver)

	var cap_spec: Dictionary = drv.get_capsule_spec()
	var h_m: float = float(cap_spec.get("height_m", 0.90))
	var is_quad: bool = (drv.rig_archetype == "quadruped")
	var is_float: bool = (drv.rig_archetype == "floating_construct")
	# Generous Studio framing distance & raised target Y so tall species (Kilnmug, Lumenfacet, Tockwind)
	# always keep clean breathing room below the top-left title header and above the bottom action dock!
	_orbit_base_dist = clampf(h_m * (3.55 if is_quad else (3.62 if is_float else 3.55)), 3.25, 4.25)
	if _turntable_pivot != null:
		_turntable_pivot.position = Vector3(0.0, h_m * (0.50 if is_quad else (0.62 if is_float else 0.60)), 0.0)
	if _studio_camera != null:
		_studio_camera.position = Vector3(0.0, 0.0, _orbit_base_dist)
	_sync_studio_camera()
	_refresh_anatomy_projections()


func _apply_tonal_world(animate: bool) -> void:
	var target_top: Color = _mat_palette.get("stage_top", Color("#DE7A56"))
	var target_bot: Color = _mat_palette.get("stage_bot", Color("#C25E3C"))
	var target_drawer: Color = UIKit.V3_OBSIDIAN
	var accent: Color = (_mat_palette.get("accent", Color("#C85631")) as Color).lightened(0.24)

	if _watermark_crest != null:
		_watermark_crest.crest_kind = String(_mat_palette.get("crest_kind", "vessel"))
		_watermark_crest.queue_redraw()

	if animate and is_inside_tree():
		if _stage_color_tween != null and _stage_color_tween.is_valid():
			_stage_color_tween.kill()
		_stage_color_tween = create_tween()
		_stage_color_tween.set_parallel(true)
		_stage_color_tween.set_trans(Tween.TRANS_EXPO)
		_stage_color_tween.set_ease(Tween.EASE_OUT)
		_stage_color_tween.tween_method(_set_stage_top, _stage_top_col, target_top, 0.36)
		_stage_color_tween.tween_method(_set_stage_bot, _stage_bot_col, target_bot, 0.36)
		_stage_color_tween.tween_method(_set_drawer_bg, _drawer_bg_color, target_drawer, 0.36)
	else:
		_set_stage_top(target_top)
		_set_stage_bot(target_bot)
		_set_drawer_bg(target_drawer)

	for hr in [_stage_divider, _tab_hairline, _summary_rule_1, _summary_rule_2, _move_detail_rule, _origin_rule]:
		if hr != null:
			hr.color = UIKit.V3_HAIRLINE_HI if hr == _stage_divider else UIKit.V3_HAIRLINE
	if _anatomy_overlay != null:
		_anatomy_overlay.accent_col = accent

	if _btn_dock_nyc != null:
		_btn_dock_nyc.accent_col = UIKit.V3_EMBER
		_btn_dock_nyc.queue_redraw()


func _set_stage_top(col: Color) -> void:
	_stage_top_col = col
	if _stage_mat != null:
		_stage_mat.set_shader_parameter("col_top", Vector3(col.r, col.g, col.b))


func _set_stage_bot(col: Color) -> void:
	_stage_bot_col = col
	if _stage_mat != null:
		_stage_mat.set_shader_parameter("col_bot", Vector3(col.r, col.g, col.b))


func _set_drawer_bg(col: Color) -> void:
	_drawer_bg_color = col
	if _stage_mat != null:
		_stage_mat.set_shader_parameter("col_drawer", Vector3(col.r, col.g, col.b))
	if _right_drawer_panel != null:
		_right_drawer_panel.add_theme_stylebox_override("panel", UIKit.make_box(col, Color(0, 0, 0, 0), 0, 0, 26, 24))


func _condense_to_pokedex_note(raw: String, fallback: String, max_len: int = 215) -> String:
	var txt := raw.strip_edges()
	if txt.is_empty():
		txt = fallback.strip_edges()
	if txt.length() <= max_len:
		return txt
	# 1. Prefer the complete first sentence whenever it fits comfortably!
	var dot_i: int = txt.find(".")
	if dot_i >= 24 and dot_i <= max_len:
		return txt.left(dot_i + 1)
	# 2. Otherwise cut cleanly at a natural clause boundary ("; " or ", ") without broken dangling prepositions!
	var sub := txt.left(max_len)
	for delim in ["; ", ", and ", ", then ", ", leaving ", ", so ", ", "]:
		var di: int = sub.rfind(delim)
		if di >= 68:
			return sub.left(di).strip_edges().trim_suffix(",").trim_suffix(";") + "."
	# 3. Last resort: clean word boundary stripping dangling articles/prepositions
	var words := sub.split(" ", false)
	var stop_tail := ["a", "an", "the", "to", "of", "in", "on", "at", "by", "as", "for", "with", "from", "into", "across", "up", "and", "or", "whose", "that", "before"]
	while words.size() > 6 and stop_tail.has(words[words.size() - 1].to_lower().trim_suffix(",")):
		words.remove_at(words.size() - 1)
	return " ".join(words).trim_suffix(",").trim_suffix(";") + "."


func _populate_editorial_column(bp: Dictionary) -> void:
	var tax: Dictionary = bp.get("taxonomy", {})
	var morph: Dictionary = bp.get("morphology", {})
	var u: Dictionary = bp.get("shader_uniforms", {})
	var ident: Dictionary = bp.get("personal_identity", {})
	var budget: Dictionary = bp.get("combat_budget", {})
	var stats: Dictionary = budget.get("stats", {})
	var card: Dictionary = bp.get("origin_swatch_card", {})
	var species_id: String = String(bp.get("species_id", ""))
	var enrichment: Dictionary = UIKit.get_species_enrichment(species_id, bp)

	var accent: Color = (_mat_palette.get("accent", Color("#C85631")) as Color).lightened(0.24)
	var bg_elev: Color = UIKit.V3_SURFACE
	var bg_inset: Color = UIKit.V3_SURFACE_HI
	var hairline: Color = UIKit.V3_HAIRLINE
	var ink_prim: Color = UIKit.V3_IVORY
	var ink_sec: Color = UIKit.V3_IVORY_SOFT
	var ink_mute: Color = UIKit.V3_MUTED

	# --- Floating Stage Header (Vision-Driven Rarity + Stage + Material) ---
	var rarity_tier: String = ProgressionStoreCls.get_blueprint_rarity_tier(bp)
	var rarity_lbl: String = String(ProgressionStoreCls.get_rarity_meta(rarity_tier).get("label", "COMMON"))
	var evo_st: int = clampi(int(tax.get("evolution_stage", budget.get("evolution_stage", 1))), 1, 3)
	var evo_roman: String = String(ProgressionStoreCls.get_evolution_stage_meta(evo_st).get("roman", "I"))
	_pager_count_lbl.text = "%02d / %02d" % [_active_index + 1, maxi(_blueprints.size(), 1)]
	_stage_mat_meta_lbl.text = "%s  ·  %s  ·  STAGE %s" % [String(_mat_palette.get("label", "MATERIAL")), rarity_lbl, evo_roman]
	UIKit.set_two_tone_text(
		_stage_title_rtl,
		String(bp.get("display_name", "Scanmon")),
		UIKit.short_origin_descriptor(bp),
		true
	)

	# Sync dock action button channel icons to active specimen's real compiled channels!
	var ch0: String = _primary_channel_for_slot(0)
	var ch1: String = _primary_channel_for_slot(1)
	var ch3: String = _primary_channel_for_slot(3)
	if _btn_dock_strike != null:
		_btn_dock_strike.configure_btn("STRIKE", ch0, UIKit.get_channel_color(ch0), false, true)
	if _btn_dock_special != null:
		_btn_dock_special.configure_btn("SPECIAL", ch1, UIKit.get_channel_color(ch1), false, true)
	if _btn_dock_ult != null:
		_btn_dock_ult.configure_btn("ULTIMATE", ch3, UIKit.get_channel_color(ch3), false, true)

	# Discovery / Pioneer Prestige Ribbon (on floating stage + ORIGIN tab)
	var disc_info: Dictionary = UIKit.detect_discovery_badge(bp)
	var disc_kind: String = String(disc_info.get("kind", "canonical"))
	for row_box in [_stage_discovery_row, _origin_pioneer_row]:
		if row_box == null:
			continue
		for c in row_box.get_children():
			c.queue_free()
		if disc_kind == "pioneer":
			row_box.visible = true
			row_box.add_child(UIKit.make_pill_tag("★ FIRST DISCOVERY", Color("#3B2809"), Color("#FDE6A8"), Color("#D8A236"), 9))
			var p_id: String = String(disc_info.get("pioneer", "")).strip_edges()
			if p_id.to_lower().begins_with("pioneer_"):
				p_id = p_id.substr(8)
			if not p_id.is_empty():
				row_box.add_child(UIKit.make_pill_tag("PIONEER: %s" % p_id.to_upper(), Color(0.06, 0.08, 0.12, 0.62), Color.WHITE, Color(1, 1, 1, 0.28), 9))
		elif disc_kind == "variant":
			row_box.visible = true
			row_box.add_child(UIKit.make_pill_tag("◆ MATERIAL FORM VARIANT", Color("#1B2848"), Color("#C9E2FF"), Color("#578BF2"), 9))
		else:
			row_box.visible = false

	# Refresh Tab Colors
	for key in _tab_buttons.keys():
		var is_act: bool = (key == _current_tab)
		var btn: Button = _tab_buttons[key]
		btn.add_theme_color_override("font_color", ink_prim if is_act else ink_mute)
		btn.add_theme_color_override("font_hover_color", ink_prim)
		(_tab_underlines[key] as ColorRect).color = accent if is_act else Color(0, 0, 0, 0)

	# --- TAB 1: SUMMARY (Stat Radar + 3-Stage Evolution Rail + Affinities) ---
	_stat_radar.set_data(stats, _mat_palette, int(budget.get("total_pts", 988)))
	if _evo_stage_panel != null:
		_evo_stage_panel.bind_specimen(bp, _progression_store)
	_summary_aff_hdr.add_theme_color_override("font_color", ink_mute)
	_affinities_strip.set_affinities(UIKit.compute_channel_affinities(bp), _mat_palette)

	var raw_note: String = String(enrichment.get("tagline", ""))
	var full_note: String = String(enrichment.get("field_notes", ""))
	if full_note.length() > raw_note.length():
		raw_note = full_note
	_field_note_lbl.text = _condense_to_pokedex_note(raw_note, String(ident.get("origin_quirk", "")))
	_field_note_lbl.add_theme_color_override("font_color", ink_sec)

	_voice_footer_lbl.text = "%s  ·  %s" % [
		String(ident.get("temperament", "curious")).to_upper(),
		UIKit.humanize_slug(String(ident.get("voice_timbre", "ceramic_chime"))).to_upper(),
	]
	_voice_footer_lbl.add_theme_color_override("font_color", ink_mute)

	# --- TAB 2: MOVES ---
	_moves_hdr_lbl.add_theme_color_override("font_color", ink_mute)
	_btn_moves_toggle.add_theme_color_override("font_color", ink_prim)
	_btn_moves_toggle.add_theme_color_override("font_hover_color", UIKit.V3_GOLD)
	_btn_moves_toggle.add_theme_stylebox_override("normal", UIKit.make_box(bg_elev, UIKit.V3_HAIRLINE_HI, 1, 4, 10, 3))
	_btn_moves_toggle.add_theme_stylebox_override("hover", UIKit.make_box(bg_inset, UIKit.V3_GOLD, 1, 4, 10, 3))
	_btn_moves_toggle.add_theme_stylebox_override("pressed", UIKit.make_box(bg_inset, UIKit.V3_GOLD, 1, 4, 10, 3))

	_refresh_moves_from_blueprint(bp, clampi(_selected_move_slot, 0, 3))

	# --- TAB 3: ORIGIN ---
	_origin_hdr_lbl.add_theme_color_override("font_color", ink_mute)
	for c in _dna_rows_box.get_children():
		c.queue_free()
	var dna: Dictionary = enrichment.get("object_to_anatomy_mapping", {})
	var mod_parts: Dictionary = morph.get("modular_parts", {})
	var dna_items := [
		["SHELL", _condense_to_pokedex_note(String(dna.get("torso_shell", "")), UIKit.humanize_slug(String(mod_parts.get("back_shell", "vessel"))))],
		["CREST", _condense_to_pokedex_note(String(dna.get("head_crest", "")), UIKit.humanize_slug(String(mod_parts.get("head_crest", "crest"))))],
		["LIMBS", _condense_to_pokedex_note(String(dna.get("limbs_locomotion", "")), String(tax.get("rig_archetype", "")).replace("_", " ").capitalize())],
		["TAIL", _condense_to_pokedex_note(String(dna.get("tail_appendage", "")), UIKit.humanize_slug(String(mod_parts.get("tail_tip", "tail"))))],
	]
	for idx_d in range(dna_items.size()):
		var item: Array = dna_items[idx_d]
		var row_v := VBoxContainer.new()
		row_v.add_theme_constant_override("separation", 3)
		var tag_l := UIKit.make_mono_label(item[0], 9, accent, true)
		row_v.add_child(tag_l)
		var val_l := UIKit.make_body_label(item[1], 12, ink_prim, "regular")
		val_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row_v.add_child(val_l)
		_dna_rows_box.add_child(row_v)
		if idx_d < dna_items.size() - 1:
			_dna_rows_box.add_child(UIKit.make_hairline(true, Color(hairline.r, hairline.g, hairline.b, 0.55)))

	_origin_pigment_dots.set_swatches(UIKit.extract_four_swatches(bp), Color(hairline.r, hairline.g, hairline.b, 0.85), 9.0)
	_origin_object_lbl.text = String(card.get("generic_origin_label", "Everyday Scanned Object")).capitalize()
	_origin_object_lbl.add_theme_color_override("font_color", ink_prim)
	_origin_specs_lbl.text = "%s  ·  %s  ·  %.2f M  ·  %s" % [
		String(u.get("shader_variant", "ceramic")).replace("_", " ").to_upper(),
		String(u.get("pattern_kind", "solid")).to_upper(),
		float(morph.get("height_m", 0.90)),
		String(tax.get("rig_archetype", "biped")).replace("_", " ").to_upper(),
	]
	_origin_specs_lbl.add_theme_color_override("font_color", ink_mute)

	# --- TAB 4: DEX Header Colors ---
	if _index_hdr_lbl != null:
		_index_hdr_lbl.add_theme_color_override("font_color", ink_mute)


func _refresh_moves_from_blueprint(bp: Dictionary, select_constellation_idx: int = -1) -> void:
	var abls: Array = bp.get("abilities", [])
	var slot_tags := ["BASIC", "SKILL 1", "SKILL 2", "SIGNATURE"]
	for i in range(4):
		if i >= _move_rows.size():
			break
		var ab: Dictionary = abls[i] if i < abls.size() else {}
		var ab_name: String = String(ab.get("display_name", slot_tags[i]))
		var ab_id: String = String(ab.get("ability_id", ""))
		var tags: Array = ab.get("channel_tags", ["Kinetic"])
		var pch: String = String(tags[0]) if not tags.is_empty() else "Kinetic"
		_move_rows[i].configure_move(i, slot_tags[i], ab_name, pch, _mat_palette, i == _selected_move_slot, ab_id.begins_with("abl_evo_"))

	# Keep floating Studio Action Dock channel icons synchronized with evolved moves!
	var ch0: String = _primary_channel_for_slot(0)
	var ch1: String = _primary_channel_for_slot(1)
	var ch3: String = _primary_channel_for_slot(3)
	if _btn_dock_strike != null:
		_btn_dock_strike.configure_btn("STRIKE", ch0, UIKit.get_channel_color(ch0), false, true)
	if _btn_dock_special != null:
		_btn_dock_special.configure_btn("SPECIAL", ch1, UIKit.get_channel_color(ch1), false, true)
	if _btn_dock_ult != null:
		_btn_dock_ult.configure_btn("ULTIMATE", ch3, UIKit.get_channel_color(ch3), false, true)

	if _stat_radar != null:
		var budget: Dictionary = bp.get("combat_budget", {})
		_stat_radar.set_data(budget.get("stats", {}), _mat_palette, int(budget.get("total_pts", 988)))
	if _affinities_strip != null:
		_affinities_strip.set_affinities(UIKit.compute_channel_affinities(bp), _mat_palette)

	if _constellation != null:
		var target_idx: int = select_constellation_idx if select_constellation_idx >= 0 else clampi(_selected_move_slot, 0, 3)
		_suppress_move_preview_fx = true
		_constellation.set_blueprint(bp, target_idx)
		_suppress_move_preview_fx = false


func _on_move_row_clicked(slot_idx: int) -> void:
	_selected_move_slot = slot_idx
	trigger_studio_move_preview(slot_idx)
	var abls: Array = _active_bp.get("abilities", [])
	if slot_idx < abls.size():
		_update_move_detail_footer({"kind": "ability", "locked": false, "ability": abls[slot_idx]})


func _on_constellation_node_selected(node_info: Dictionary) -> void:
	_update_move_detail_footer(node_info)
	if _suppress_move_preview_fx:
		return
	if String(node_info.get("kind", "ability")) == "ability" and not bool(node_info.get("locked", false)):
		var idx: int = int(node_info.get("index", 1))
		if idx >= 0 and idx < 4:
			trigger_studio_move_preview(idx)


func _on_constellation_sidegrade_attune_requested(_species_id: String, sidegrade_id: String, cost_xp: int) -> void:
	if _progression_store == null or _active_bp.is_empty():
		_show_action_toast("EVOLUTION STANDBY", UIKit.V4_ACCENT, 2.4)
		return
	var keep_node_idx: int = int(_constellation.get_selected_node().get("index", 4)) if _constellation != null else 4
	var res: Dictionary = _progression_store.attune_sidegrade(_active_bp, sidegrade_id, cost_xp)
	if not bool(res.get("ok", false)):
		var reason: String = String(res.get("reason", "ATTUNE_FAILED"))
		if reason == "INSUFFICIENT_XP":
			_show_action_toast(
				"NEED %d XP TO ATTUNE (HAVE %d)  ·  WIN DUELS OR LAND S-RANK COMBOS!" % [
					int(res.get("xp_needed", cost_xp)),
					int(res.get("xp_remaining", 0)),
				],
				Color("#E5A930"),
				3.2
			)
		else:
			_show_action_toast("ATTUNEMENT UNAVAILABLE (%s)" % reason, Color("#D86442"), 2.4)
		return

	var updated_bp: Dictionary = res["blueprint"]
	var ab_name: String = String(res.get("ability_name", "Evolution"))
	var slot_key: String = String(res.get("slot", "core_1"))
	var slot_lbl: String = "SIGNATURE" if slot_key == "signature" else ("SKILL 2" if slot_key == "core_2" else ("BASIC" if slot_key == "basic" else "SKILL 1"))
	var slot_idx: int = 3 if slot_key == "signature" else (2 if slot_key == "core_2" else (0 if slot_key == "basic" else 1))

	_active_bp = updated_bp
	if _active_index >= 0 and _active_index < _blueprints.size():
		_blueprints[_active_index] = updated_bp
	_selected_move_slot = slot_idx

	_refresh_moves_from_blueprint(_active_bp, keep_node_idx)
	var primary_ch: String = _primary_channel_for_slot(slot_idx)
	play_studio_metamorphosis_celebration(ab_name, primary_ch, slot_lbl)
	specimen_evolved.emit(_active_index, updated_bp, ab_name)


func _on_constellation_sidegrade_revert_requested(_species_id: String, slot: String) -> void:
	if _progression_store == null or _active_bp.is_empty():
		return
	var keep_node_idx: int = int(_constellation.get_selected_node().get("index", 4)) if _constellation != null else 4
	var res: Dictionary = _progression_store.revert_slot_to_default(_active_bp, slot)
	if not bool(res.get("ok", false)):
		return
	var updated_bp: Dictionary = res["blueprint"]
	var ab_name: String = String(res.get("ability_name", "Base Move"))
	var slot_idx: int = 3 if slot == "signature" else (2 if slot == "core_2" else (0 if slot == "basic" else 1))
	_active_bp = updated_bp
	if _active_index >= 0 and _active_index < _blueprints.size():
		_blueprints[_active_index] = updated_bp
	_selected_move_slot = slot_idx
	_refresh_moves_from_blueprint(_active_bp, keep_node_idx)
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.clear_studio_showcase_freeze()
		_studio_driver.trigger_studio_showcase("pet", Color("#6CECC0"))
	_show_action_toast("RESTORED BASE MOVE  ·  %s  (FREE SWAP)" % ab_name.to_upper(), Color("#6CECC0"), 2.4)
	specimen_evolved.emit(_active_index, updated_bp, ab_name)


func _update_move_detail_footer(node_info: Dictionary) -> void:
	var ink_prim: Color = UIKit.V3_IVORY
	var ink_sec: Color = UIKit.V3_IVORY_SOFT
	_move_detail_title.add_theme_color_override("font_color", ink_prim)
	_move_detail_flavor.add_theme_color_override("font_color", ink_sec)

	if String(node_info.get("kind", "")) == "evolution" or bool(node_info.get("locked", false)):
		var evo_name: String = String(node_info.get("name", "Evolution")).to_upper()
		var pts: int = int(node_info.get("cost_pts", 0))
		var is_attuned: bool = bool(node_info.get("equipped", false))
		var is_unlocked: bool = bool(node_info.get("unlocked", false))
		var xp_cost: int = int(node_info.get("xp_cost", 100))
		var status_lbl: String = "✦ ATTUNED" if is_attuned else ("FREE SWAP" if is_unlocked else ("%d XP" % xp_cost))
		if pts > 0:
			_move_detail_title.text = "%s  ·  %d PTS  ·  %s" % [evo_name, pts, status_lbl]
		else:
			_move_detail_title.text = "%s  ·  %s" % [evo_name, status_lbl]

		var raw_chain: Variant = node_info.get("reaction_chain", [])
		var chain_steps: Array[Dictionary] = []
		if typeof(raw_chain) == TYPE_ARRAY and not (raw_chain as Array).is_empty():
			for st in raw_chain:
				if typeof(st) == TYPE_DICTIONARY:
					chain_steps.append(st)
		elif typeof(node_info.get("ability", null)) == TYPE_DICTIONARY and not (node_info["ability"] as Dictionary).is_empty():
			chain_steps = UIKit.describe_ability_reaction_chain(node_info["ability"])
		else:
			chain_steps = [
				{"label": "NYC PROCESS", "channel": "Kinetic"},
				{"label": "EVOLVE", "channel": "Optical"},
				{"label": evo_name.left(12), "channel": "Thermal"},
			]
		_move_detail_flow.set_chain(chain_steps, _mat_palette)

		var eff_txt: String = String(node_info.get("effect", ""))
		var req_txt: String = String(node_info.get("requirement", ""))
		var body_txt: String = eff_txt if not eff_txt.is_empty() else req_txt
		_move_detail_flavor.text = _condense_to_pokedex_note(body_txt, req_txt)
		return

	var ab: Dictionary = node_info.get("ability", {})
	var ab_id: String = String(ab.get("ability_id", ""))
	var pts: int = int(ab.get("budget_audit", {}).get("computed_cost_pts", 110))
	var evo_suffix: String = "  ·  ✦ EVOLVED" if ab_id.begins_with("abl_evo_") else ""
	_move_detail_title.text = "%s  ·  %d PTS%s" % [String(ab.get("display_name", "Ability")).to_upper(), pts, evo_suffix]
	_move_detail_flow.set_chain(UIKit.describe_ability_reaction_chain(ab), _mat_palette)

	var species_id: String = String(_active_bp.get("species_id", ""))
	var enr: Dictionary = UIKit.get_species_enrichment(species_id, _active_bp)
	var flavors: Dictionary = enr.get("ability_flavor", {})
	var flav: String = String(flavors.get(ab_id, ""))
	if flav.is_empty():
		flav = UIKit.describe_ability_world_reactions(ab).capitalize() + "."
	_move_detail_flavor.text = _condense_to_pokedex_note(flav, flav)


func _rebuild_discovery_index() -> void:
	if _index_grid == null:
		return
	for c in _index_grid.get_children():
		c.queue_free()

	var entries: Array[Dictionary] = []
	var seen_keys: Dictionary = {}
	for i in range(_blueprints.size()):
		var bp: Dictionary = _blueprints[i]
		var key := String(bp.get("specimen_id", bp.get("species_id", "bp_%d" % i)))
		seen_keys[key] = i
		entries.append({"bp": bp, "bp_index": i})

	var discovered := UIKit.load_discovered_species()
	for dbp in discovered:
		var key := String(dbp.get("specimen_id", dbp.get("species_id", "")))
		if key.is_empty() or seen_keys.has(key):
			continue
		seen_keys[key] = -1
		entries.append({"bp": dbp, "bp_index": -1})

	var ink_prim: Color = UIKit.V3_IVORY
	var ink_mute: Color = UIKit.V3_MUTED
	var bg_elev: Color = UIKit.V3_SURFACE
	var hairline: Color = UIKit.V3_HAIRLINE

	if _index_count_lbl != null:
		_index_count_lbl.text = "%02d SPECIES" % entries.size()
		_index_count_lbl.add_theme_color_override("font_color", ink_prim)

	for entry in entries:
		var bp: Dictionary = entry["bp"]
		var bp_idx: int = int(entry["bp_index"])
		var is_current: bool = (bp_idx == _active_index and bp_idx >= 0)
		var tax: Dictionary = bp.get("taxonomy", {})
		var mat_id: String = String(tax.get("dominant_material", "ceramic_mineral"))
		var epal := UIKit.get_material_palette(mat_id)
		var e_accent: Color = (epal.get("accent", Color("#C85631")) as Color).lightened(0.24)
		var disc: Dictionary = UIKit.detect_discovery_badge(bp)
		var disc_kind: String = String(disc.get("kind", "canonical"))

		var card_btn := Button.new()
		card_btn.flat = false
		card_btn.custom_minimum_size = Vector2(0, 60)
		card_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var norm_sb := DS.make_panel_style(
			DS.SURFACE_HI if is_current else DS.BG_ELEVATED,
			DS.INK_PRIMARY if is_current else DS.HAIRLINE,
			DS.RADIUS_SHARP,
			10,
			6,
			DS.SIGNAL if is_current else Color(0, 0, 0, 0),
			3
		)
		card_btn.add_theme_stylebox_override("normal", norm_sb)
		card_btn.add_theme_stylebox_override("hover", DS.make_panel_style(DS.SURFACE_HI, DS.HAIRLINE_HI, DS.RADIUS_SHARP, 10, 6))
		card_btn.add_theme_stylebox_override("pressed", DS.make_panel_style(DS.SURFACE_HI, DS.INK_PRIMARY, DS.RADIUS_SHARP, 10, 6))
		card_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

		var captured_bp := bp
		var captured_idx := bp_idx
		card_btn.pressed.connect(func():
			if captured_idx >= 0:
				show_specimen(captured_idx, true)
				specimen_selected.emit(captured_idx)
			else:
				_blueprints.append(captured_bp)
				var new_i: int = _blueprints.size() - 1
				show_specimen(new_i, true)
				discovered_specimen_activated.emit(captured_bp)
				specimen_selected.emit(new_i)
		)

		var row_h := HBoxContainer.new()
		row_h.set_anchors_preset(Control.PRESET_FULL_RECT)
		row_h.offset_left = 10
		row_h.offset_right = -10
		row_h.offset_top = 6
		row_h.offset_bottom = -6
		row_h.add_theme_constant_override("separation", 10)
		row_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_btn.add_child(row_h)

		# Live 3D Creature Portrait Thumbnail inside Studio Roster Row
		var is_hl: bool = OS.has_feature("headless") or DisplayServer.get_name().to_lower() == "headless"
		var p_tex: Texture2D = null if is_hl else PortraitRendererCls.get_portrait_texture(bp, 96)
		if p_tex != null:
			var tr_thumb := TextureRect.new()
			tr_thumb.texture = p_tex
			tr_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr_thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr_thumb.custom_minimum_size = Vector2(38.0, 38.0)
			tr_thumb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			tr_thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row_h.add_child(tr_thumb)

		var text_v := VBoxContainer.new()
		text_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		text_v.add_theme_constant_override("separation", 2)
		text_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_h.add_child(text_v)

		var name_l := UIKit.make_body_label(String(bp.get("display_name", "Species")), 14, DS.INK_PRIMARY, "medium")
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.clip_text = true
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_v.add_child(name_l)

		var sub_l := UIKit.make_mono_label(UIKit.short_origin_descriptor(bp).to_upper(), 8, DS.INK_MUTED, false)
		sub_l.clip_text = true
		sub_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_v.add_child(sub_l)

		var right_v := VBoxContainer.new()
		right_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		right_v.alignment = BoxContainer.ALIGNMENT_CENTER
		right_v.add_theme_constant_override("separation", 4)
		right_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_h.add_child(right_v)

		var tag_h := HBoxContainer.new()
		tag_h.alignment = BoxContainer.ALIGNMENT_END
		tag_h.add_theme_constant_override("separation", 4)
		tag_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right_v.add_child(tag_h)

		var card_rar: String = ProgressionStoreCls.get_blueprint_rarity_tier(bp)
		var card_rmeta: Dictionary = ProgressionStoreCls.get_rarity_meta(card_rar)
		var card_rcol := Color(String(card_rmeta.get("color", "#94A3B8")))
		tag_h.add_child(UIKit.make_pill_tag(String(card_rmeta.get("label", "COMMON")), Color(card_rcol.r * 0.20, card_rcol.g * 0.20, card_rcol.b * 0.20, 0.92), card_rcol.lightened(0.25), card_rcol, 7))
		if disc_kind == "pioneer":
			tag_h.add_child(UIKit.make_pill_tag("★", Color("#3B2809"), Color("#FDE6A8"), Color(0, 0, 0, 0), 8))
		elif disc_kind == "variant":
			tag_h.add_child(UIKit.make_pill_tag("◆", Color("#1B2848"), Color("#C9E2FF"), Color(0, 0, 0, 0), 8))

		var dots := OriginPigmentDots.new()
		dots.size_flags_horizontal = Control.SIZE_SHRINK_END
		dots.set_swatches(UIKit.extract_four_swatches(bp), Color(hairline.r, hairline.g, hairline.b, 0.55), 3.8)
		right_v.add_child(dots)

		_index_grid.add_child(card_btn)


func _on_studio_stage_evolve_requested(bp: Dictionary) -> void:
	if _progression_store == null or bp.is_empty():
		return
	var res: Dictionary = _progression_store.evolve_species_stage(bp)
	if not bool(res.get("ok", false)):
		_show_action_toast("NEED %d MORE XP TO EVOLVE" % maxi(0, int(res.get("xp_needed", 0)) - int(res.get("available_xp", 0))), UIKit.V4_ACCENT, 2.2)
		return
	var updated_bp: Dictionary = res["blueprint"] as Dictionary
	var new_stage: int = int(res["new_stage"])
	var stage_title: String = String(res["stage_title"])
	var sid: String = String(res["species_id"])
	PortraitRendererCls.invalidate_species_portrait(sid)
	if _active_index >= 0 and _active_index < _blueprints.size():
		_blueprints[_active_index] = updated_bp
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.apply_evolution_stage_visuals(new_stage, updated_bp)
	_populate_editorial_column(updated_bp)
	play_studio_metamorphosis_celebration("STAGE %s · %s" % [String(res["stage_roman"]), stage_title.to_upper()], _primary_channel_for_slot(3), "EVOLVED")
	specimen_stage_evolved.emit(_active_index, updated_bp, new_stage, stage_title)


func _on_stage_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_orbit_dragging = true
				_drag_moved = 0.0
				_spin_velocity_accum = 0.0
				_orbit_auto_drift = false
			else:
				var was_click: bool = _orbit_dragging and _drag_moved < 6.5
				_orbit_dragging = false
				if was_click:
					_trigger_stage_pet()
			accept_event()
	elif event is InputEventMouseMotion and _orbit_dragging:
		var mm := event as InputEventMouseMotion
		_drag_moved += mm.relative.length()
		var dyaw: float = -mm.relative.x * 0.0085
		_orbit_yaw += dyaw
		_orbit_pitch = clampf(_orbit_pitch - mm.relative.y * 0.006, -0.58, 0.24)
		_spin_velocity_accum += absf(dyaw)
		if _spin_velocity_accum > 3.6 and _dizzy_cooldown <= 0.0:
			_spin_velocity_accum = 0.0
			_dizzy_cooldown = 2.0
			if _studio_driver != null and is_instance_valid(_studio_driver):
				_studio_driver.trigger_studio_showcase("spin_dizzy", Color("#FFD87A"))
			var c_name: String = String(_active_bp.get("display_name", "Scanmon")).to_upper()
			_show_action_toast("%s  ·  WHOA! DIZZY SPIN!" % c_name, Color("#FFD87A"), 1.6)
		_sync_studio_camera()
		accept_event()


func _trigger_stage_pet() -> void:
	if _studio_driver != null and is_instance_valid(_studio_driver):
		_studio_driver.clear_studio_showcase_freeze()
		_studio_driver.trigger_studio_showcase("pet", Color("#FFD87A"))
	if _studio_vfx != null:
		_studio_vfx.play_fx("Kinetic", "pet", _creature_height_m())
	if _btn_dock_pet != null:
		_btn_dock_pet.trigger_flash()
	var c_name: String = String(_active_bp.get("display_name", "Scanmon"))
	var quirk: String = String(_active_bp.get("personal_identity", {}).get("origin_quirk", "Happy bounce!"))
	_show_action_toast("%s  ·  %s" % [c_name.to_upper(), quirk], Color("#FFD87A"), 2.4)
	specimen_petted.emit(c_name, quirk)
	studio_preview_action_triggered.emit("pet", "Kinetic", _active_bp)


func _sync_studio_camera() -> void:
	if _turntable_pivot != null:
		var shake_x: float = sin(Time.get_ticks_msec() * 0.045) * _cam_trauma * 0.045
		var shake_y: float = cos(Time.get_ticks_msec() * 0.052) * _cam_trauma * 0.035
		_turntable_pivot.rotation = Vector3(_orbit_pitch + shake_y, _orbit_yaw + shake_x, 0.0)
	if _studio_camera != null:
		_studio_camera.position = Vector3(0.0, 0.0, maxf(1.85, _orbit_base_dist - _cam_zoom_punch))


func _process(delta: float) -> void:
	if not visible:
		return
	var cam_dirty := false
	if _orbit_auto_drift and not _orbit_dragging:
		_orbit_yaw += delta * 0.20
		cam_dirty = true
	if _cam_trauma > 0.001:
		_cam_trauma = maxf(0.0, _cam_trauma - delta * 1.8)
		cam_dirty = true
	if absf(_cam_zoom_punch) > 0.001:
		_cam_zoom_punch = lerpf(_cam_zoom_punch, 0.0, clampf(delta * 6.5, 0.0, 1.0))
		cam_dirty = true
	if cam_dirty:
		_sync_studio_camera()

	if _dizzy_cooldown > 0.0:
		_dizzy_cooldown = maxf(0.0, _dizzy_cooldown - delta)
	if _spin_velocity_accum > 0.0:
		_spin_velocity_accum = maxf(0.0, _spin_velocity_accum - delta * 2.4)

	if _action_toast_timer > 0.0:
		_action_toast_timer = maxf(0.0, _action_toast_timer - delta)
		if _action_toast_timer <= 0.0 and _action_toast_panel != null:
			_action_toast_panel.visible = false
	if _metamorphosis_rim_timer > 0.0:
		_metamorphosis_rim_timer = maxf(0.0, _metamorphosis_rim_timer - delta)
		if _studio_driver != null and is_instance_valid(_studio_driver) and _studio_driver.body_material != null:
			var u: float = clampf(1.0 - (_metamorphosis_rim_timer / maxf(_metamorphosis_rim_duration, 0.01)), 0.0, 1.0)
			var pulse_w: float = sin(u * PI) * (1.0 - u * 0.25) if _metamorphosis_rim_timer > 0.0 else 0.0
			_studio_driver.body_material.set_shader_parameter("rim_strength", clampf(_metamorphosis_base_rim + pulse_w * 0.55, 0.0, 1.0))
	if _anatomy_enabled:
		_refresh_anatomy_projections()


func _get_bone_world_pos(bone_names: Array[String], fallback: Vector3) -> Vector3:
	if _studio_skeleton != null and is_instance_valid(_studio_skeleton):
		for bn in bone_names:
			var idx: int = _studio_skeleton.find_bone(bn)
			if idx >= 0:
				return _studio_skeleton.global_transform * _studio_skeleton.get_bone_global_pose(idx).origin
	return fallback


static func _compute_subtree_world_aabb(node: Node) -> Dictionary:
	## Computes exact live world-space AABB of all visible non-shadow MeshInstance3D nodes under `node`.
	var has_box: bool = false
	var combined := AABB()
	if node == null or not is_instance_valid(node):
		return {"valid": false, "aabb": combined}
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Node3D and not (cur as Node3D).visible:
			continue
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null and not mi.name.to_lower().contains("shadow"):
				var local_b := mi.mesh.get_aabb()
				if local_b.size.length_squared() > 0.00001:
					var wb := mi.global_transform * local_b
					if not has_box:
						combined = wb
						has_box = true
					else:
						combined = combined.merge(wb)
		for ch in cur.get_children():
			stack.append(ch)
	return {"valid": has_box, "aabb": combined}


func _precompute_handle_anchor(drv: RigDriver) -> void:
	## Inspects `HeroObjectBodyMesh` geometry once on mount to find any protruding side handle/spout
	## (e.g., Kilnmug's curved ceramic mug handle!) in the body node's local space so callouts land
	## DEAD-ON the actual 3D handle and rotate accurately with turntable orbit (0 per-frame cost!).
	if drv == null or not is_instance_valid(drv) or drv.body_mode != "object_chassis":
		return
	var chassis := drv.object_chassis_node
	if chassis == null or not is_instance_valid(chassis):
		return
	var body_node := chassis.get_node_or_null("HeroObjectBodyMesh") as Node3D
	if body_node == null:
		return

	var meshes: Array[MeshInstance3D] = []
	var st: Array[Node] = [body_node]
	while not st.is_empty():
		var cur: Node = st.pop_back()
		if cur is Node3D and not (cur as Node3D).visible:
			continue
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
			meshes.append(cur as MeshInstance3D)
		for ch in cur.get_children():
			st.append(ch)
	if meshes.is_empty():
		return

	# Collect vertices in `body_node` local space
	var body_inv := body_node.global_transform.affine_inverse()
	var pts: Array[Vector3] = []
	var min_v := Vector3(1e9, 1e9, 1e9)
	var max_v := Vector3(-1e9, -1e9, -1e9)
	for mi in meshes:
		var rel_xf := body_inv * mi.global_transform
		var m := mi.mesh
		for si in range(m.get_surface_count()):
			var arrs := m.surface_get_arrays(si)
			if arrs.is_empty():
				continue
			var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
			var step_i: int = maxi(1, int(verts.size() / 450))
			var vi: int = 0
			while vi < verts.size():
				var lp := rel_xf * verts[vi]
				pts.append(lp)
				min_v = min_v.min(lp)
				max_v = max_v.max(lp)
				vi += step_i
	if pts.size() < 12:
		return

	var center := (min_v + max_v) * 0.5
	var y_span := maxf(max_v.y - min_v.y, 0.01)
	var y_lo := min_v.y + y_span * 0.16
	var y_hi := max_v.y - y_span * 0.16
	var mid_radii: Array[float] = []
	var max_r: float = 0.0
	var max_pt := center
	for p in pts:
		if p.y < y_lo or p.y > y_hi:
			continue
		var r := Vector2(p.x - center.x, p.z - center.z).length()
		mid_radii.append(r)
		if r > max_r:
			max_r = r
			max_pt = p
	if mid_radii.size() < 8:
		return
	mid_radii.sort()
	var median_r: float = mid_radii[int(mid_radii.size() * 0.5)]
	# Require clear lateral protrusion (e.g. mug handle / kettle spout > 16% beyond median hull!)
	if max_r <= median_r * 1.16:
		return
	var dir_xz := Vector2(max_pt.x - center.x, max_pt.z - center.z).normalized()
	var sum_p := Vector3.ZERO
	var cnt: int = 0
	for p in pts:
		if p.y < y_lo or p.y > y_hi:
			continue
		var rel_xz := Vector2(p.x - center.x, p.z - center.z)
		var r := rel_xz.length()
		if r >= max_r * 0.84 and rel_xz.normalized().dot(dir_xz) > 0.72:
			sum_p += p
			cnt += 1
	if cnt > 0:
		_cached_handle_node = body_node
		_cached_handle_local_pos = sum_p / float(cnt)
		_cached_handle_valid = true


func _collect_visible_limb_anchors(drv: RigDriver, cam_pos: Vector3) -> Dictionary:
	if drv == null or not is_instance_valid(drv):
		return {"valid": false, "pos": Vector3.ZERO}
	var limb_prefixes := ["Attach_PotFoot_", "Attach_MechFoot_", "Attach_TruckLeg_", "Attach_CordLeg_", "Attach_CordArm_"]
	var best_pos := Vector3.ZERO
	var best_dist: float = 1e9
	var found := false
	var stack: Array[Node] = [drv]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		var nm: String = cur.name
		var is_limb := false
		for pref in limb_prefixes:
			if nm.begins_with(pref):
				is_limb = true
				break
		if is_limb:
			var res := _compute_subtree_world_aabb(cur)
			if bool(res["valid"]):
				var c := (res["aabb"] as AABB).get_center()
				var d := c.distance_to(cam_pos)
				if d < best_dist:
					best_dist = d
					best_pos = c
					found = true
			continue
		for ch in cur.get_children():
			stack.append(ch)
	return {"valid": found, "pos": best_pos}


func _refresh_anatomy_projections() -> void:
	if _anatomy_overlay == null or _studio_camera == null or _studio_driver == null or _sub_container == null:
		return
	var stage_sz: Vector2 = _sub_container.size
	var vp_sz: Vector2 = Vector2(_sub_viewport.size)
	if stage_sz.x < 40.0 or vp_sz.x < 10.0:
		return
	var scale_to_stage := Vector2(stage_sz.x / vp_sz.x, stage_sz.y / vp_sz.y)

	var species_id: String = String(_active_bp.get("species_id", _active_bp.get("display_name", ""))).strip_edges().to_lower()
	var tax: Dictionary = _active_bp.get("taxonomy", {})
	var arch: String = Assembler.resolve_m1_rig(String(tax.get("rig_archetype", "biped_hopper")))
	var sc: float = _studio_driver.uniform_scale
	var cam_pos: Vector3 = _studio_camera.global_position
	var cam_right: Vector3 = _studio_camera.global_basis.x
	var is_quad: bool = (arch == "quadruped")
	var raw_defs: Array[Dictionary] = []

	if _studio_driver.body_mode == "object_chassis":
		# ---------------------------------------------------------------------
		# TRUE 3D MESH-SOCKET / PART-AABB ANCHORS FOR OBJECT_CHASSIS CREATURES!
		# Every leader line lands DEAD-ON the actual sculpted crest, eyes, body,
		# ceramic handle / orbit ring, and feet - NEVER empty air!
		# ---------------------------------------------------------------------
		var chassis := _studio_driver.object_chassis_node
		var body_node: Node3D = chassis.get_node_or_null("HeroObjectBodyMesh") as Node3D if chassis != null else null
		var crest_node: Node = _studio_driver.find_child("ObjectChassisCrest", true, false)
		if crest_node == null:
			crest_node = _studio_driver.find_child("Attach_HeadCrest", true, false)
		var face_node: Node3D = _studio_driver.object_face_node
		var orbit_node: Node3D = _studio_driver.orbit_parts_root

		var crest_box := _compute_subtree_world_aabb(crest_node)
		if bool(crest_box["valid"]):
			var ca := crest_box["aabb"] as AABB
			var crest_pt := Vector3(ca.get_center().x, ca.position.y + ca.size.y * 0.58, ca.get_center().z)
			var c_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "crest")
			raw_defs.append({"world": crest_pt, "title": c_copy["title"], "sub": c_copy["sub"]})

		var face_box := _compute_subtree_world_aabb(face_node)
		if bool(face_box["valid"]):
			var fa := face_box["aabb"] as AABB
			var to_cam := (cam_pos - fa.get_center()).normalized()
			var eyes_pt := fa.get_center() + to_cam * minf(fa.size.length() * 0.14, 0.04)
			var e_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "eyes")
			raw_defs.append({"world": eyes_pt, "title": e_copy["title"], "sub": e_copy["sub"]})

		var handle_world := Vector3.ZERO
		var has_handle := false
		if _cached_handle_valid and _cached_handle_node != null and is_instance_valid(_cached_handle_node):
			handle_world = _cached_handle_node.global_transform * _cached_handle_local_pos
			has_handle = true

		var body_box := _compute_subtree_world_aabb(body_node)
		if bool(body_box["valid"]):
			var ba := body_box["aabb"] as AABB
			var bc := ba.get_center()
			# Anchor body callout cleanly on the glazed shell flank opposite the handle (or facing flank)
			var side_shift := Vector3.ZERO
			if has_handle:
				var away := Vector3(bc.x - handle_world.x, 0.0, bc.z - handle_world.z)
				if away.length_squared() > 0.0001:
					side_shift = away.normalized() * (ba.size.x * 0.24)
			else:
				side_shift = -cam_right * (ba.size.x * 0.22)
			var body_pt := Vector3(bc.x, ba.position.y + ba.size.y * 0.44, bc.z) + side_shift
			var b_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "body")
			raw_defs.append({"world": body_pt, "title": b_copy["title"], "sub": b_copy["sub"]})

		if has_handle:
			var h_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "handle")
			raw_defs.append({"world": handle_world, "title": h_copy["title"], "sub": h_copy["sub"]})
		elif orbit_node != null and is_instance_valid(orbit_node):
			var orbit_box := _compute_subtree_world_aabb(orbit_node)
			if bool(orbit_box["valid"]):
				var oa := orbit_box["aabb"] as AABB
				var o_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "orbit")
				raw_defs.append({"world": oa.get_center(), "title": o_copy["title"], "sub": o_copy["sub"]})

		var limb_res := _collect_visible_limb_anchors(_studio_driver, cam_pos)
		if bool(limb_res["valid"]):
			var l_copy := UIKit.get_clean_anatomy_callout(species_id, _active_bp, "feet")
			raw_defs.append({"world": limb_res["pos"] as Vector3, "title": l_copy["title"], "sub": l_copy["sub"]})
	else:
		# Legacy `host_rig` path - still anchored to real visible attachment AABBs & clean human copy!
		var crest_node_h := _studio_driver.find_child("Attach_HeadCrest", true, false)
		var crest_box_h := _compute_subtree_world_aabb(crest_node_h)
		var crest_pt: Vector3 = (crest_box_h["aabb"] as AABB).get_center() if bool(crest_box_h["valid"]) else (_get_bone_world_pos(["Socket_Head_Crest", "Head"], Vector3(0.0, 0.88, 0.0) * sc) + Vector3(0.0, (0.08 if is_quad else 0.05) * sc, 0.0))

		var eye_l_pt: Vector3 = _get_bone_world_pos(["Eye_L"], Vector3(0.11, 0.78, 0.35) * sc)
		var eye_r_pt: Vector3 = _get_bone_world_pos(["Eye_R"], Vector3(-0.11, 0.78, 0.35) * sc)
		var eyes_pt: Vector3 = (eye_l_pt if eye_l_pt.distance_to(cam_pos) <= eye_r_pt.distance_to(cam_pos) else eye_r_pt).lerp((eye_l_pt + eye_r_pt) * 0.5, 0.14)

		var shell_node_h := _studio_driver.find_child("Attach_TorsoShell", true, false)
		if shell_node_h == null:
			shell_node_h = _studio_driver.find_child("Attach_BackShell", true, false)
		var shell_box_h := _compute_subtree_world_aabb(shell_node_h)
		var shell_pt: Vector3 = (shell_box_h["aabb"] as AABB).get_center() if bool(shell_box_h["valid"]) else _get_bone_world_pos(["Socket_Back_Shell", "Chest"], Vector3(0.0, 0.56, 0.0) * sc)

		var tail_node_h := _studio_driver.find_child("Attach_TailTip", true, false)
		var tail_box_h := _compute_subtree_world_aabb(tail_node_h)
		var tail_pt: Vector3 = (tail_box_h["aabb"] as AABB).get_center() if bool(tail_box_h["valid"]) else _get_bone_world_pos(["Socket_Tail_Tip", "Tail_02", "Tail_03"], Vector3(0.0, 0.52, -0.42) * sc)

		var limb_candidates: Array[String] = ["Leg_FL_Lower", "Leg_FR_Lower"] if is_quad else ["Leg_L_Lower", "Leg_R_Lower", "Arm_L_Lower"]
		var limb_pt: Vector3 = _get_bone_world_pos(limb_candidates, Vector3(0.16, 0.18, 0.16) * sc)
		if _studio_skeleton != null and is_instance_valid(_studio_skeleton):
			var best_d: float = 1e9
			for bn in limb_candidates:
				var b_idx: int = _studio_skeleton.find_bone(bn)
				if b_idx >= 0:
					var wp: Vector3 = _studio_skeleton.global_transform * _studio_skeleton.get_bone_global_pose(b_idx).origin
					var d: float = wp.distance_to(cam_pos)
					if d < best_d:
						best_d = d
						limb_pt = wp

		for pair_k in [["crest", crest_pt], ["eyes", eyes_pt], ["body", shell_pt], ["tail", tail_pt], ["feet", limb_pt]]:
			var copy_d := UIKit.get_clean_anatomy_callout(species_id, _active_bp, String(pair_k[0]))
			raw_defs.append({"world": pair_k[1] as Vector3, "title": copy_d["title"], "sub": copy_d["sub"]})

	var projected: Array[Dictionary] = []
	var sum_x: float = 0.0
	for d in raw_defs:
		var wp: Vector3 = d["world"]
		if _studio_camera.is_position_behind(wp):
			continue
		var sp := _studio_camera.unproject_position(wp) * scale_to_stage
		sum_x += sp.x
		projected.append({"anchor": sp, "title": d["title"], "sub": d["sub"]})

	var pivot_x: float = (sum_x / float(projected.size())) if not projected.is_empty() else (stage_sz.x * 0.50)
	var left_items: Array[Dictionary] = []
	var right_items: Array[Dictionary] = []
	for rec in projected:
		if (rec["anchor"] as Vector2).x <= pivot_x:
			left_items.append(rec)
		else:
			right_items.append(rec)

	while left_items.size() > 3:
		left_items.sort_custom(func(a, b): return a["anchor"].x < b["anchor"].x)
		right_items.append(left_items.pop_back())
	while right_items.size() > 3:
		right_items.sort_custom(func(a, b): return a["anchor"].x > b["anchor"].x)
		left_items.append(right_items.pop_back())

	left_items.sort_custom(func(a, b): return a["anchor"].y < b["anchor"].y)
	right_items.sort_custom(func(a, b): return a["anchor"].y < b["anchor"].y)

	var out: Array[Dictionary] = []
	for side_pair in [[left_items, false], [right_items, true]]:
		var arr: Array = side_pair[0]
		var on_right: bool = side_pair[1]
		var count: int = arr.size()
		var y_min: float = stage_sz.y * 0.24
		var y_max: float = stage_sz.y * 0.74
		var min_gap: float = 78.0
		var ys: Array[float] = []
		for idx_s in range(count):
			var rec: Dictionary = arr[idx_s]
			var target_y: float = clampf((rec["anchor"] as Vector2).y, y_min, y_max)
			if idx_s > 0:
				target_y = maxf(target_y, ys[idx_s - 1] + min_gap)
			ys.append(target_y)
		if count > 0 and ys[count - 1] > y_max:
			var overflow: float = ys[count - 1] - y_max
			for idx_s in range(count - 1, -1, -1):
				ys[idx_s] = maxf(y_min, ys[idx_s] - overflow)
				if idx_s > 0 and ys[idx_s] - ys[idx_s - 1] < min_gap:
					overflow = min_gap - (ys[idx_s] - ys[idx_s - 1])
				else:
					overflow = 0.0
		for idx_s in range(count):
			var rec: Dictionary = arr[idx_s]
			var sy: float = ys[idx_s]
			var knee_x: float = (stage_sz.x - 248.0) if on_right else 248.0
			var shelf_x: float = (stage_sz.x - 228.0) if on_right else 228.0
			out.append({
				"anchor": rec["anchor"],
				"knee": Vector2(knee_x, sy),
				"shelf_end": Vector2(shelf_x, sy),
				"title": rec["title"],
				"sub": rec["sub"],
				"on_right": on_right,
			})

	_anatomy_overlay.callouts = out
	_anatomy_overlay.queue_redraw()
