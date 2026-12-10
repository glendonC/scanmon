class_name OpticalCompanionWidget
extends Control
## LUMI - Sculptural Luminous Optical Companion Widget (v7.2 Craft Edition).
##
## Fuses high-craft luminous holographic minimalism (pearlescent radial bloom,
## delicate precision dot-matrix shimmer, thin orbital lens halo, cursor/world
## eye-gaze tracking) with designer vinyl/plush companion silhouettes (`libraries.dev/bots`
## tactile 3D-shaded Ghost, Mech, Star & Clover shells).
## ZERO crude stick spikes, ZERO chunky MS-Paint blobs, ZERO heavy box frames!

signal companion_clicked
signal companion_hovered(is_hover: bool)

const FORM_ORDER: Array[String] = [
	"halftone_bust",
	"plush_ghost",
	"vinyl_mech",
	"star_charm",
	"clover_sprite",
]

const FORM_LABELS: Dictionary = {
	"halftone_bust": "PRISM",
	"plush_ghost": "GHOST",
	"vinyl_mech": "MECH",
	"star_charm": "STAR",
	"clover_sprite": "CLOVER",
}

const MOOD_PALETTES: Dictionary = {
	"calm": {"core": Color("#F4F8FF"), "mid": Color("#7EC8F8"), "rim": Color("#5B7CFA"), "label": "CALM"},
	"curious": {"core": Color("#F5FCFF"), "mid": Color("#56D8F5"), "rim": Color("#38BDF8"), "label": "CURIOUS"},
	"listening": {"core": Color("#F6F4FF"), "mid": Color("#9B8CFF"), "rim": Color("#7C6BFF"), "label": "LISTENING"},
	"excited": {"core": Color("#FFFBF0"), "mid": Color("#FFD166"), "rim": Color("#F59E0B"), "label": "EXCITED"},
	"alert": {"core": Color("#FFF5F5"), "mid": Color("#F05252"), "rim": Color("#D9141E"), "label": "ALERT"},
	"proud": {"core": Color("#F2FFF9"), "mid": Color("#52E5A8"), "rim": Color("#10B981"), "label": "PROUD"},
	"thinking": {"core": Color("#FFFDF4"), "mid": Color("#F6B756"), "rim": Color("#E0569C"), "label": "THINKING"},
	"sleeping": {"core": Color("#EEF2FA"), "mid": Color("#7F8EA8"), "rim": Color("#52607A"), "label": "RESTING"},
	"combat": {"core": Color("#FFF7F2"), "mid": Color("#F26D4B"), "rim": Color("#D9141E"), "label": "COMBAT"},
	"guide": {"core": Color("#F2FAFF"), "mid": Color("#64D8FF"), "rim": Color("#3B82F6"), "label": "GUIDING"},
}

var form_id: String = "halftone_bust"
var mood_id: String = "calm"
var interactive: bool = true
var show_backdrop_plate: bool = false

var _clock: float = 0.0
var _draw_accum: float = 0.0
var _gaze_cur: Vector2 = Vector2.ZERO
var _gaze_target: Vector2 = Vector2.ZERO
var _world_gaze_timer: float = 0.0
var _blink_timer: float = 2.6
var _blink_amt: float = 0.0
var _morph_t: float = 0.0
var _hover_t: float = 0.0
var _hovered: bool = false
var _col_core: Color = Color("#F4F8FF")
var _col_mid: Color = Color("#7EC8F8")
var _col_rim: Color = Color("#5B7CFA")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE
	if interactive:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(func():
		_hovered = true
		companion_hovered.emit(true)
	)
	mouse_exited.connect(func():
		_hovered = false
		companion_hovered.emit(false)
	)
	visibility_changed.connect(_sync_active_process)
	_sync_active_process()


func _sync_active_process() -> void:
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	set_process(vis)


func set_form(p_form: String) -> void:
	var norm := p_form.strip_edges().to_lower()
	if not FORM_LABELS.has(norm):
		norm = "halftone_bust"
	if form_id != norm:
		form_id = norm
		queue_redraw()


func cycle_form() -> String:
	var idx: int = FORM_ORDER.find(form_id)
	var nxt: String = FORM_ORDER[(idx + 1) % FORM_ORDER.size()]
	set_form(nxt)
	return nxt


func set_mood(p_mood: String) -> void:
	var norm := p_mood.strip_edges().to_lower()
	if not MOOD_PALETTES.has(norm):
		norm = "calm"
	mood_id = norm
	queue_redraw()


func get_mood_label() -> String:
	var pal: Dictionary = MOOD_PALETTES.get(mood_id, MOOD_PALETTES["calm"])
	return String(pal.get("label", "CALM"))


func set_world_target_screen_pos(screen_pt: Vector2, hold_s: float = 0.55) -> void:
	if not is_inside_tree():
		return
	var my_center: Vector2 = get_global_rect().get_center()
	var d: Vector2 = screen_pt - my_center
	if d.length_squared() > 4.0:
		_gaze_target = (d / maxf(180.0, d.length())).limit_length(1.0)
		_world_gaze_timer = hold_s


func set_preview_state(p_form: String, p_mood: String, p_gaze: Vector2 = Vector2(-0.18, -0.06), p_clock: float = 1.2) -> void:
	set_form(p_form)
	set_mood(p_mood)
	_clock = p_clock
	_gaze_cur = p_gaze.limit_length(1.0)
	_gaze_target = _gaze_cur
	_morph_t = 1.0 if mood_id == "thinking" else 0.0
	var pal: Dictionary = MOOD_PALETTES.get(mood_id, MOOD_PALETTES["calm"])
	_col_core = pal["core"] as Color
	_col_mid = pal["mid"] as Color
	_col_rim = pal["rim"] as Color
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not interactive:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			companion_clicked.emit()
			accept_event()


func _process(delta: float) -> void:
	if not visible:
		set_process(false)
		return
	var dt: float = minf(delta, 0.05)
	_clock += dt

	# Smooth mood color & thinking-orb morph transitions
	var pal: Dictionary = MOOD_PALETTES.get(mood_id, MOOD_PALETTES["calm"])
	var w_col: float = clampf(dt * 6.5, 0.0, 1.0)
	_col_core = _col_core.lerp(pal["core"] as Color, w_col)
	_col_mid = _col_mid.lerp(pal["mid"] as Color, w_col)
	_col_rim = _col_rim.lerp(pal["rim"] as Color, w_col)

	var target_morph: float = 1.0 if mood_id == "thinking" else 0.0
	_morph_t = lerpf(_morph_t, target_morph, clampf(dt * 7.0, 0.0, 1.0))
	_hover_t = lerpf(_hover_t, 1.0 if _hovered else 0.0, clampf(dt * 8.0, 0.0, 1.0))

	# Smooth cursor/world gaze tracking
	if _world_gaze_timer > 0.0:
		_world_gaze_timer = maxf(0.0, _world_gaze_timer - dt)
	elif is_inside_tree():
		var m_local: Vector2 = get_local_mouse_position() - size * 0.5
		if m_local.length_squared() > 9.0:
			_gaze_target = (m_local / maxf(160.0, m_local.length())).limit_length(1.0)
		else:
			_gaze_target = Vector2.ZERO
	_gaze_cur = _gaze_cur.lerp(_gaze_target, clampf(dt * 8.5, 0.0, 1.0))

	# Natural organic blinking
	if mood_id == "sleeping":
		_blink_amt = lerpf(_blink_amt, 1.0, clampf(dt * 6.0, 0.0, 1.0))
	else:
		_blink_timer -= dt
		if _blink_timer <= 0.0:
			_blink_amt = 1.0
			if _blink_timer <= -0.11:
				_blink_amt = 0.0
				_blink_timer = randf_range(2.6, 5.2)
		else:
			_blink_amt = lerpf(_blink_amt, 0.0, clampf(dt * 18.0, 0.0, 1.0))

	# Cap redraw rate (~30 Hz) to stay feather-light on CPU/Metal
	_draw_accum += dt
	if _draw_accum >= 0.032:
		_draw_accum = 0.0
		queue_redraw()


func _draw() -> void:
	if size.x < 14.0 or size.y < 14.0:
		return
	var unit: float = minf(size.x, size.y)
	var bob_y: float = sin(_clock * 2.3) * unit * 0.032
	var center: Vector2 = size * 0.5 + Vector2(0.0, bob_y)

	# Soft ambient glow halo behind Lumi - NEVER an ugly thick dark box or neon ring!
	for gi in range(5):
		var frac: float = float(gi) / 4.0
		var gr: float = unit * lerpf(0.46, 0.24, frac)
		var ga: float = lerpf(0.055, 0.16, frac) * (1.0 + _hover_t * 0.25)
		var gc: Color = _col_rim.lerp(_col_mid, frac)
		gc.a = ga
		draw_circle(center, gr, gc)

	if _morph_t > 0.06:
		_draw_thinking_orb(center, unit, _morph_t)
	if _morph_t < 0.94:
		var body_a: float = 1.0 - _morph_t
		match form_id:
			"plush_ghost":
				_draw_plush_ghost(center, unit, body_a)
			"vinyl_mech":
				_draw_vinyl_mech(center, unit, body_a)
			"star_charm":
				_draw_star_charm(center, unit, body_a)
			"clover_sprite":
				_draw_clover_sprite(center, unit, body_a)
			_:
				_draw_prism_spirit(center, unit, body_a)


func _draw_prism_spirit(center: Vector2, unit: float, alpha: float) -> void:
	## Sculptural luminous pearlescent spirit (Apple/Rive holographic glass craft - ZERO spiky alien!)
	var r: float = unit * (0.29 + _hover_t * 0.015)

	# 1. Delicate tilted optical astrolabe ring orbiting smoothly around Lumi
	var tilt: float = 0.34
	var ring_rx: float = r * 1.46
	var ring_ry: float = r * 0.44
	var rot_a: float = -0.26 + sin(_clock * 0.9) * 0.06
	var ca: float = cos(rot_a); var sa: float = sin(rot_a)
	var ring_pts := PackedVector2Array()
	for i in range(41):
		var th: float = (float(i) / 40.0) * TAU
		var lx: float = cos(th) * ring_rx
		var ly: float = sin(th) * ring_ry
		ring_pts.append(center + Vector2(lx * ca - ly * sa, lx * sa + ly * ca + r * tilt * 0.2))
	var ring_c := Color(_col_core.r, _col_core.g, _col_core.b, 0.38 * alpha)
	draw_polyline(ring_pts, ring_c, maxf(1.0, unit * 0.014), true)

	# Tiny orbiting optical satellite pearl on the ring
	var sat_th: float = _clock * 1.35
	var slx: float = cos(sat_th) * ring_rx
	var sly: float = sin(sat_th) * ring_ry
	var sat_p := center + Vector2(slx * ca - sly * sa, slx * sa + sly * ca + r * tilt * 0.2)
	draw_circle(sat_p, maxf(1.8, unit * 0.026), Color(1.0, 1.0, 1.0, 0.90 * alpha))

	# 2. Smooth 3D-shaded pearlescent glass core sphere (layered radial highlights)
	var dark_edge := _col_rim.darkened(0.32)
	dark_edge.a = 0.92 * alpha
	draw_circle(center, r, dark_edge)

	var mid_body := _col_mid.lerp(_col_rim, 0.28)
	mid_body.a = 0.94 * alpha
	draw_circle(center - Vector2(r * 0.05, r * 0.06), r * 0.93, mid_body)

	var hi_body := _col_core.lerp(_col_mid, 0.36)
	hi_body.a = 0.88 * alpha
	draw_circle(center - Vector2(r * 0.14, r * 0.18), r * 0.68, hi_body)

	# Top-left silky specular glass highlight crescent
	var spec_c := Color(1.0, 1.0, 1.0, 0.68 * alpha)
	draw_circle(center - Vector2(r * 0.26, r * 0.30), r * 0.28, spec_c)

	# 3. Delicate fine iridescent precision dot-matrix shimmer (subtle Rive halftone texture!)
	var rings: Array[Array] = [[0.76, 14], [0.96, 20]]
	for rd in rings:
		var rr: float = r * float(rd[0])
		var cnt: int = int(rd[1])
		for k in range(cnt):
			var ang: float = (float(k) / float(cnt)) * TAU + _clock * 0.18
			var pt := center + Vector2(cos(ang) * rr, sin(ang) * rr)
			var shimmer: float = 0.35 + 0.65 * (0.5 + 0.5 * sin(_clock * 2.6 + float(k) * 0.9))
			var dc := Color(1.0, 1.0, 1.0, 0.32 * shimmer * alpha)
			draw_circle(pt, maxf(0.85, unit * 0.011), dc)

	# Crisp subtle glass rim highlight
	draw_arc(center, r, 0.0, TAU, 36, Color(1.0, 1.0, 1.0, 0.52 * alpha), maxf(1.0, unit * 0.015), true)

	# 4. Expressive crystal-glowing twin eyes tracking cursor/world!
	_draw_expressive_eyes(center + _gaze_cur * (r * 0.26), r * 0.34, r * 0.15, Color(1.0, 1.0, 1.0, alpha), true, alpha)


func _draw_thinking_orb(center: Vector2, unit: float, morph_a: float) -> void:
	## Sleek kinetic light-core orb with counter-rotating precision rings (ZERO cartoon spikes!)
	var bounce_c: Vector2 = center + Vector2(0.0, -absf(sin(_clock * 5.2)) * unit * 0.055 * morph_a)
	var r: float = unit * 0.23

	# Two delicate counter-rotating precision orbital rings
	for ri in range(2):
		var dir_s: float = 1.0 if ri == 0 else -1.0
		var ang_r: float = _clock * (1.8 if ri == 0 else 1.25) * dir_s + float(ri) * 1.1
		var rx: float = r * (1.58 if ri == 0 else 1.34)
		var ry: float = r * (0.52 if ri == 0 else 0.72)
		var ca: float = cos(ang_r); var sa: float = sin(ang_r)
		var pts := PackedVector2Array()
		for i in range(37):
			var th: float = (float(i) / 36.0) * TAU
			var lx: float = cos(th) * rx
			var ly: float = sin(th) * ry
			pts.append(bounce_c + Vector2(lx * ca - ly * sa, lx * sa + ly * ca))
		var rc: Color = _col_mid if ri == 0 else _col_rim
		rc.a = 0.76 * morph_a
		draw_polyline(pts, rc, maxf(1.2, unit * 0.018), true)
		# Orbiting light mote
		var mth: float = _clock * 3.4 * dir_s
		var mlx: float = cos(mth) * rx
		var mly: float = sin(mth) * ry
		draw_circle(bounce_c + Vector2(mlx * ca - mly * sa, mlx * sa + mly * ca), maxf(2.0, unit * 0.028), Color(1.0, 1.0, 1.0, 0.95 * morph_a))

	# Smooth glowing amber-rose thinking sphere
	var outer_c := _col_rim
	outer_c.a = 0.94 * morph_a
	draw_circle(bounce_c, r, outer_c)
	var inner_c := _col_mid.lerp(_col_core, 0.45)
	inner_c.a = 0.95 * morph_a
	draw_circle(bounce_c - Vector2(r * 0.12, r * 0.14), r * 0.74, inner_c)
	draw_circle(bounce_c - Vector2(r * 0.24, r * 0.26), r * 0.26, Color(1.0, 1.0, 1.0, 0.75 * morph_a))
	draw_arc(bounce_c, r, 0.0, TAU, 32, Color(1.0, 1.0, 1.0, 0.65 * morph_a), 1.2, true)
	_draw_expressive_eyes(bounce_c + _gaze_cur * (r * 0.20), r * 0.34, r * 0.13, Color(1.0, 1.0, 1.0, morph_a), true, morph_a)


func _draw_plush_ghost(center: Vector2, unit: float, alpha: float) -> void:
	## Sculptural soft-shaded tactile vinyl/plush ghost (`libraries.dev/bots` aesthetic!)
	var r: float = unit * 0.30
	var pts := PackedVector2Array()
	# Smooth dome top
	for i in range(21):
		var a: float = PI + (float(i) / 20.0) * PI
		pts.append(center + Vector2(cos(a) * r, sin(a) * r * 0.96 - r * 0.08))
	# Smooth undulating 3-scallop plush skirt
	var skirt_y: float = center.y + r * 0.78
	for j in range(25):
		var u: float = float(j) / 24.0
		var x: float = lerpf(center.x + r, center.x - r, u)
		var wave: float = sin(u * PI * 3.0 + _clock * 2.2) * r * 0.14
		pts.append(Vector2(x, skirt_y + wave))
	# Soft drop shadow
	var sh_pts := PackedVector2Array()
	for p in pts:
		sh_pts.append(p + Vector2(0.0, unit * 0.03))
	draw_colored_polygon(sh_pts, Color(0.04, 0.06, 0.12, 0.26 * alpha))
	# Matte porcelain-white body + directional 3D specular highlight
	draw_colored_polygon(pts, Color(0.955, 0.962, 0.985, 0.98 * alpha))
	draw_circle(center + Vector2(-r * 0.26, -r * 0.34), r * 0.36, Color(1.0, 1.0, 1.0, 0.80 * alpha))
	draw_circle(center + Vector2(r * 0.22, r * 0.28), r * 0.34, Color(_col_rim.r, _col_rim.g, _col_rim.b, 0.12 * alpha))
	var outline := pts.duplicate()
	outline.append(pts[0])
	draw_polyline(outline, Color(0.75, 0.80, 0.90, 0.55 * alpha), 1.1, true)
	# Glossy dark-obsidian pill eyes with tiny white specular catchlights
	_draw_expressive_eyes(center + Vector2(0.0, -r * 0.04) + _gaze_cur * (r * 0.24), r * 0.34, r * 0.15, Color(0.08, 0.10, 0.16, alpha), false, alpha)


func _draw_vinyl_mech(center: Vector2, unit: float, alpha: float) -> void:
	## Designer glossy satin-white/slate mini-robot with sapphire visor (`libraries.dev/bots` aesthetic!)
	var w: float = unit * 0.56
	var h: float = unit * 0.48
	var rect := Rect2(center - Vector2(w * 0.5, h * 0.5), Vector2(w, h))
	# Minimal twin antennae
	var ant_c := Color(0.86, 0.90, 0.96, 0.90 * alpha)
	draw_line(Vector2(center.x - w * 0.22, rect.position.y), Vector2(center.x - w * 0.26, rect.position.y - h * 0.20), ant_c, 1.8, true)
	draw_line(Vector2(center.x + w * 0.22, rect.position.y), Vector2(center.x + w * 0.26, rect.position.y - h * 0.20), ant_c, 1.8, true)
	draw_circle(Vector2(center.x - w * 0.26, rect.position.y - h * 0.22), maxf(2.0, unit * 0.03), Color(_col_mid.r, _col_mid.g, _col_mid.b, alpha))
	draw_circle(Vector2(center.x + w * 0.26, rect.position.y - h * 0.22), maxf(2.0, unit * 0.03), Color(_col_mid.r, _col_mid.g, _col_mid.b, alpha))
	# Rounded glossy body
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.93, 0.95, 0.98, 0.98 * alpha)
	sb.border_color = Color(0.68, 0.74, 0.84, 0.60 * alpha)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(int(roundf(unit * 0.12)))
	draw_style_box(sb, rect)
	# Dark sapphire glass visor
	var vr := rect.grow(-unit * 0.085)
	var vsb := StyleBoxFlat.new()
	vsb.bg_color = Color(0.06, 0.09, 0.15, 0.96 * alpha)
	vsb.set_corner_radius_all(int(roundf(unit * 0.07)))
	draw_style_box(vsb, vr)
	# Glowing cyan visor eyes
	_draw_expressive_eyes(center + _gaze_cur * (w * 0.12), w * 0.19, h * 0.14, Color(_col_mid.r, _col_mid.g, _col_mid.b, alpha), true, alpha)


func _draw_star_charm(center: Vector2, unit: float, alpha: float) -> void:
	## Sculptural warm-gold 3D puffy star charm
	var r_out: float = unit * 0.34
	var r_in: float = unit * 0.19
	var pts := PackedVector2Array()
	for i in range(40):
		var a: float = -PI * 0.5 + (float(i) / 40.0) * TAU
		var rad: float = lerpf(r_in, r_out, pow(0.5 + 0.5 * cos(float(i) / 40.0 * TAU * 5.0), 1.4))
		pts.append(center + Vector2(cos(a) * rad, sin(a) * rad))
	draw_colored_polygon(pts, Color(0.98, 0.80, 0.34, 0.98 * alpha))
	draw_circle(center - Vector2(r_out * 0.16, r_out * 0.20), r_out * 0.34, Color(1.0, 0.95, 0.76, 0.65 * alpha))
	_draw_expressive_eyes(center + _gaze_cur * (r_out * 0.18), r_out * 0.25, r_out * 0.13, Color(0.14, 0.10, 0.06, alpha), false, alpha)


func _draw_clover_sprite(center: Vector2, unit: float, alpha: float) -> void:
	## Soft 4-petal translucent aqua-mint glass charm
	var leaf_r: float = unit * 0.175
	var off: float = unit * 0.13
	var leaf_c := Color(0.38, 0.86, 0.82, 0.95 * alpha)
	for d in [Vector2(-off, -off), Vector2(off, -off), Vector2(-off, off), Vector2(off, off)]:
		draw_circle(center + d, leaf_r, leaf_c)
		draw_circle(center + d - Vector2(leaf_r * 0.25, leaf_r * 0.25), leaf_r * 0.42, Color(0.84, 1.0, 0.98, 0.50 * alpha))
	draw_circle(center, leaf_r * 0.88, Color(0.46, 0.90, 0.86, 0.96 * alpha))
	_draw_expressive_eyes(center + _gaze_cur * (unit * 0.07), unit * 0.10, unit * 0.048, Color(0.06, 0.14, 0.18, alpha), false, alpha)


func _draw_expressive_eyes(center: Vector2, eye_sep: float, eye_r: float, col: Color, is_luminous: bool, alpha: float) -> void:
	var lx: float = center.x - eye_sep
	var rx: float = center.x + eye_sep
	var cy: float = center.y
	if _blink_amt > 0.55:
		# Soft sleeping/blinking curved crescent arcs
		for ex in [lx, rx]:
			draw_arc(Vector2(ex, cy + eye_r * 0.2), eye_r * 1.15, PI * 1.15, PI * 1.85, 12, col, maxf(1.4, eye_r * 0.42), true)
		return
	var ry: float = eye_r * (1.35 if mood_id != "combat" else 0.92) * (1.0 - _blink_amt * 0.85)
	var rx_e: float = eye_r * 0.82
	for ex in [lx, rx]:
		if is_luminous:
			draw_circle(Vector2(ex, cy), maxf(rx_e, ry) * 1.65, Color(col.r, col.g, col.b, 0.26 * alpha))
		# Clean pill eye polygon
		var epts := PackedVector2Array()
		for k in range(16):
			var th: float = (float(k) / 16.0) * TAU
			epts.append(Vector2(ex + cos(th) * rx_e, cy + sin(th) * ry))
		draw_colored_polygon(epts, col)
		# Crisp specular catchlight on dark eyes
		if not is_luminous:
			draw_circle(Vector2(ex - rx_e * 0.28, cy - ry * 0.30), maxf(1.0, rx_e * 0.32), Color(1.0, 1.0, 1.0, 0.92 * alpha))
