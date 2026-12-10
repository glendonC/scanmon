class_name NPCDialogueOverlay
extends Control
## Frame-Breaking Living NPC Dialogue & Field Scan Quest Overlay ().
##
## Authored strictly in Scanmon Unified UI Design System v2 (Leica Optical
## Editorial-Kinetic - Metaphor: ReFantazio + Persona 5 Royal + Leica M):
##  - Bottom-center mitered Obsidian/Parchment plate (<= 780 px wide) keeping
##    the upper 3D city & live NPC cleanly framed above.
##  - Custom vector stylized NPC Bust Portrait (`NPCPortraitCanvas`) breaking
##    42 px ABOVE the top border of the dialogue plate with 1 px Leica
##    rangefinder hairlines and a circular Partner Scanmon aperture medallion.
##  - 4 staggered `-6 deg` slanted editorial Choice Ribbons inverting boldly
##    to Signal Terracotta (`#D95232`) on hover/focus with keyboard (`1-4`,
##    arrows, `Enter`, `Esc`), click, and touch support.
##  - Uses ONLY stable `ScanmonUIKit` static functions + custom `_draw()`.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const PersonaCatalog = preload("res://world/npc_persona_catalog.gd")

signal duel_requested(trainer_id: String, squad_size: int)
signal quest_action_requested(trainer_id: String, quest_id: String, action: String)
signal recruit_raid_ally_requested(trainer_id: String)
signal dialogue_closed(trainer_id: String)

# --- Design System v3 Canonical Color Tokens (Unified Optical Obsidian + Warm Ivory + Ember) ---
const PAPER_PARCHMENT: Color = Color("#FAF8F5")
const INK_OBSIDIAN: Color = Color("#0C0E13")
const INK_CHARCOAL: Color = Color("#141720")
const HAIRLINE_IVORY: Color = Color("#FAF8F5")
const SIGNAL_TERRACOTTA: Color = Color("#FF5630")
const OPTICAL_COBALT: Color = Color("#3B82F6")
const COHERENCE_JADE: Color = Color("#34D399")
const POISE_AMBER: Color = Color("#F5C35B")
const SHATTER_CRIMSON: Color = Color("#F43F5E")

const PORTRAIT_OVERFLOW_PX: float = 42.0
const MAX_PLATE_WIDTH_PX: float = 780.0
const PLATE_HEIGHT_PX: float = 200.0

# --- Curated Visual & Dialogue Personas loaded from res://assets/world/npc_personas.v1.json ---


# =============================================================================
# Inner Class 1: Editorial Bottom Vignette Scrim (click-outside dismiss)
# =============================================================================

class ScrimBackdrop extends Control:
	signal outside_clicked

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				outside_clicked.emit()
				accept_event()

	func _draw() -> void:
		if size.x < 10.0 or size.y < 10.0:
			return
		# Bottom-only theatrical lens vignette leaving upper 3D city bright & unobstructed
		var band_h: float = minf(310.0, size.y * 0.56)
		var steps: int = 12
		var y_start: float = size.y - band_h
		for i in range(steps):
			var t0: float = float(i) / float(steps)
			var t1: float = float(i + 1) / float(steps)
			var alpha: float = pow(t1, 1.55) * 0.52
			var y0: float = y_start + t0 * band_h
			var h_seg: float = (t1 - t0) * band_h + 1.0
			draw_rect(Rect2(0.0, y0, size.x, h_seg), Color(0.039, 0.051, 0.075, alpha), true)


# =============================================================================
# Inner Class 2: Mitered Obsidian/Parchment Dialogue Plate Background
# =============================================================================

class DialoguePlateCanvas extends Control:
	var accent_color: Color = SIGNAL_TERRACOTTA
	var raid_active: bool = false
	var district_tag: String = "NEW YORK · WASHINGTON SQUARE"
	var species_tag: String = "SHUTTERHOP"

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		if size.x < 40.0 or size.y < 40.0:
			return
		var w: float = size.x
		var h: float = size.y
		var rect := Rect2(Vector2.ZERO, Vector2(w, h))

		# Clean architectural dark glass dialogue plate - ZERO bright orange border or colored rail!
		UIKit.draw_v4_plate(self, rect, 0, Color(0.055, 0.068, 0.095, 0.90), Color(1.0, 1.0, 1.0, 0.22), 1.0)

		# Subtle top metadata separator
		draw_line(
			Vector2(168.0, 26.0),
			Vector2(w - 16.0, 26.0),
			DS.HAIRLINE,
			1.0,
			true
		)
		# Crisp straight vertical divider between narrative body and choice column
		var div_x: float = w - 270.0
		draw_line(
			Vector2(div_x, 34.0),
			Vector2(div_x, h - 16.0),
			DS.HAIRLINE,
			1.0,
			true
		)


# =============================================================================
# Inner Class 3: Custom Vector Stylized NPC Bust Portrait (`NPCPortraitCanvas`)
# Breaks cleanly 42 px ABOVE the top border of the dialogue plate!
# =============================================================================

class NPCPortraitCanvas extends Control:
	var npc_id: String = "trainer_maya"
	var profile: Dictionary = {}
	var species_id: String = "species_shutterhop"
	var species_name: String = "Shutterhop"
	var species_material: String = "metal_alloy"
	var is_recruited: bool = false
	var raid_active: bool = false
	var _anim_t: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func configure(p_npc_id: String, p_profile: Dictionary, p_species_id: String, p_species_name: String, p_recruited: bool, p_raid_active: bool) -> void:
		npc_id = p_npc_id
		profile = p_profile
		species_id = p_species_id
		species_name = p_species_name
		species_material = String(p_profile.get("species_material", "metal_alloy"))
		is_recruited = p_recruited
		raid_active = p_raid_active
		queue_redraw()

	func _ready() -> void:
		set_process(false)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED:
			set_process(is_visible_in_tree())

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			set_process(false)
			return
		_anim_t += delta
		# Lightweight redraw for subtle aperture ring breath
		if fmod(_anim_t, 0.08) < delta:
			queue_redraw()

	func _draw() -> void:
		if size.x < 40.0 or size.y < 40.0:
			return
		var w: float = size.x
		var h: float = size.y
		var cx: float = w * 0.48
		var accent: Color = profile.get("accent", SIGNAL_TERRACOTTA) as Color
		var skin: Color = profile.get("skin", Color("#D8B79C")) as Color
		var skin_sh: Color = profile.get("skin_shadow", skin.darkened(0.16)) as Color
		var hair: Color = profile.get("hair", Color("#251D19")) as Color
		var hair_hi: Color = profile.get("hair_hi", hair.lightened(0.20)) as Color
		var coat: Color = profile.get("coat", Color("#C47D3B")) as Color
		var lapel: Color = profile.get("coat_lapel", coat.darkened(0.26)) as Color
		var scarf: Color = profile.get("scarf", Color("#EFE6D8")) as Color
		var hair_style: String = String(profile.get("hair_style", "waves_clip"))
		var eyewear: String = String(profile.get("eyewear", "none"))
		var accessory: String = String(profile.get("accessory", "none"))
		var expression: String = String(profile.get("expression", "confident"))

		var breath: float = sin(_anim_t * 2.2) * 1.1

		# --- 1. Clean Frame-Breaking Portrait Card (8px radius, soft warm backdrop - zero corner brackets!) ---
		var card_rect := Rect2(Vector2(6.0, 2.0), Vector2(w - 18.0, h - 16.0))
		var card_bg := Color(PAPER_PARCHMENT.r, PAPER_PARCHMENT.g, PAPER_PARCHMENT.b, 0.96).lerp(accent, 0.12)
		UIKit.draw_v4_plate(self, card_rect, UIKit.V4_RADIUS_MD, card_bg, UIKit.V4_HAIRLINE_HI, 1.0)

		# --- 2. Stylized Vector Bust Artwork (Clean Cel-Blocked + Crisp Ink Lineart) ---
		var head_c := Vector2(cx, 66.0 + breath)
		var ink := Color("#161922")

		# 2a. Back Hair Volume Silhouette (distinct per NPC!)
		_draw_back_hair(hair_style, head_c, hair, hair_hi, ink)

		# 2b. Tailored Coat / Jacket Shoulders & Torso Bust
		var sh_y: float = 114.0 + breath * 0.55
		var torso := PackedVector2Array([
			Vector2(cx - 52.0, h - 14.0),
			Vector2(cx - 46.0, sh_y + 10.0),
			Vector2(cx - 26.0, sh_y - 4.0),
			Vector2(cx + 26.0, sh_y - 4.0),
			Vector2(cx + 46.0, sh_y + 10.0),
			Vector2(cx + 52.0, h - 14.0),
		])
		draw_colored_polygon(torso, coat)

		# Jacket shading & architectural lapel geometry
		var lapel_l := PackedVector2Array([
			Vector2(cx - 24.0, sh_y - 4.0),
			Vector2(cx - 6.0, sh_y + 36.0),
			Vector2(cx - 32.0, sh_y + 22.0),
		])
		var lapel_r := PackedVector2Array([
			Vector2(cx + 24.0, sh_y - 4.0),
			Vector2(cx + 6.0, sh_y + 36.0),
			Vector2(cx + 32.0, sh_y + 22.0),
		])
		draw_colored_polygon(lapel_l, lapel)
		draw_colored_polygon(lapel_r, lapel)

		# Inner shirt / under-layer V-neck
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(cx - 13.0, sh_y - 5.0),
				Vector2(cx + 13.0, sh_y - 5.0),
				Vector2(cx, sh_y + 38.0),
			]),
			Color("#ECE7DE")
		)

		# Coat outline
		var torso_line := PackedVector2Array([
			Vector2(cx - 50.0, h - 15.0),
			Vector2(cx - 46.0, sh_y + 10.0),
			Vector2(cx - 26.0, sh_y - 4.0),
			Vector2(cx + 26.0, sh_y - 4.0),
			Vector2(cx + 46.0, sh_y + 10.0),
			Vector2(cx + 50.0, h - 15.0),
		])
		draw_polyline(torso_line, ink, 1.6, true)

		# 2c. Scarf / Collar / Neckwear Silhouette
		var scarf_poly := PackedVector2Array([
			Vector2(cx - 24.0, sh_y - 8.0),
			Vector2(cx + 24.0, sh_y - 8.0),
			Vector2(cx + 28.0, sh_y + 11.0),
			Vector2(cx + 8.0, sh_y + 18.0),
			Vector2(cx - 12.0, sh_y + 17.0),
			Vector2(cx - 27.0, sh_y + 9.0),
		])
		draw_colored_polygon(scarf_poly, scarf)
		draw_polyline(
			PackedVector2Array([
				Vector2(cx - 27.0, sh_y + 9.0),
				Vector2(cx - 12.0, sh_y + 17.0),
				Vector2(cx + 8.0, sh_y + 18.0),
				Vector2(cx + 28.0, sh_y + 11.0),
			]),
			ink,
			1.35,
			true
		)
		# Draped scarf tail accent
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(cx + 4.0, sh_y + 15.0),
				Vector2(cx + 19.0, sh_y + 13.0),
				Vector2(cx + 15.0, sh_y + 42.0),
				Vector2(cx + 1.0, sh_y + 39.0),
			]),
			scarf.darkened(0.08)
		)

		# 2d. Neck & Chin Cast Shadow
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(cx - 9.0, head_c.y + 24.0),
				Vector2(cx + 9.0, head_c.y + 24.0),
				Vector2(cx + 11.0, sh_y - 3.0),
				Vector2(cx - 11.0, sh_y - 3.0),
			]),
			skin
		)
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(cx - 9.0, head_c.y + 24.0),
				Vector2(cx + 9.0, head_c.y + 24.0),
				Vector2(cx + 8.0, head_c.y + 33.0),
				Vector2(cx - 8.0, head_c.y + 31.0),
			]),
			skin_sh
		)

		# 2e. Character-Specific Neck / Shoulder Accessories (Leica strap, headphones, guitar pick, etc.)
		_draw_outfit_accessory(accessory, Vector2(cx, sh_y), accent, ink)

		# 2f. Sculpted Head & Ears
		draw_circle(head_c + Vector2(-23.5, 4.0), 5.2, skin)
		draw_circle(head_c + Vector2(23.5, 4.0), 5.2, skin)
		var face_poly := PackedVector2Array([
			head_c + Vector2(-22.5, -14.0),
			head_c + Vector2(22.5, -14.0),
			head_c + Vector2(23.5, 6.0),
			head_c + Vector2(15.5, 22.5),
			head_c + Vector2(0.0, 29.0),
			head_c + Vector2(-15.5, 22.5),
			head_c + Vector2(-23.5, 6.0),
		])
		draw_colored_polygon(face_poly, skin)
		# Crisp jaw & cheekbone shadow accent
		draw_colored_polygon(
			PackedVector2Array([
				head_c + Vector2(15.0, 8.0),
				head_c + Vector2(23.0, 6.0),
				head_c + Vector2(15.5, 22.5),
				head_c + Vector2(0.0, 29.0),
				head_c + Vector2(9.0, 19.0),
			]),
			Color(skin_sh.r, skin_sh.g, skin_sh.b, 0.52)
		)
		var face_outline := PackedVector2Array([
			head_c + Vector2(-23.2, 4.0),
			head_c + Vector2(-15.5, 22.5),
			head_c + Vector2(0.0, 29.0),
			head_c + Vector2(15.5, 22.5),
			head_c + Vector2(23.2, 4.0),
		])
		draw_polyline(face_outline, ink, 1.55, true)

		# 2g. Expressive Stylized Eyes, Brows, Nose & Expression
		_draw_face_features(head_c, expression, hair, accent, ink, skin_sh)

		# 2h. Distinct Eyewear (Glasses / Brass Horologist Monocle)
		_draw_eyewear(eyewear, head_c, ink)

		# 2i. Front Hair Bangs, Specular Crown & Headgear (Beret / Visor / Sakura Clips)
		_draw_front_hair_and_headgear(hair_style, head_c, hair, hair_hi, accent, ink)

		# --- 3. Partner Scanmon Circular Leica Aperture Medallion (bottom-right) ---
		_draw_partner_medallion(Vector2(w - 24.0, h - 24.0), 22.0)

		# --- 4. Raid Ally Jade Crest Pip (top-left of portrait when recruited!) ---
		if is_recruited:
			var star_c := Vector2(16.0, 16.0)
			draw_circle(star_c, 9.5, INK_OBSIDIAN)
			draw_arc(star_c, 9.5, 0.0, TAU, 20, COHERENCE_JADE, 1.5, true)
			UIKit.draw_specimen_glyph(self, "diamond", star_c, 4.6, COHERENCE_JADE, 1.0, 0.0, true)


	func _draw_back_hair(style: String, hc: Vector2, hair: Color, hair_hi: Color, ink: Color) -> void:
		match style:
			"waves_clip", "waves_beret":
				var back := PackedVector2Array([
					hc + Vector2(-30.0, -14.0),
					hc + Vector2(-24.0, -32.0),
					hc + Vector2(24.0, -32.0),
					hc + Vector2(31.0, -12.0),
					hc + Vector2(34.0, 26.0),
					hc + Vector2(24.0, 44.0),
					hc + Vector2(-24.0, 44.0),
					hc + Vector2(-34.0, 24.0),
				])
				draw_colored_polygon(back, hair)
				draw_polyline(back, ink, 1.4, true)
			"arch_bob":
				var back := PackedVector2Array([
					hc + Vector2(-28.0, -14.0),
					hc + Vector2(-20.0, -31.0),
					hc + Vector2(20.0, -31.0),
					hc + Vector2(28.0, -14.0),
					hc + Vector2(29.0, 25.0),
					hc + Vector2(17.0, 30.0),
					hc + Vector2(-17.0, 30.0),
					hc + Vector2(-29.0, 25.0),
				])
				draw_colored_polygon(back, hair)
				draw_polyline(back, ink, 1.4, true)
			"hime_sakura":
				var back := PackedVector2Array([
					hc + Vector2(-29.0, -16.0),
					hc + Vector2(-20.0, -32.0),
					hc + Vector2(20.0, -32.0),
					hc + Vector2(29.0, -16.0),
					hc + Vector2(30.0, 45.0),
					hc + Vector2(-30.0, 45.0),
				])
				draw_colored_polygon(back, hair)
				draw_polyline(back, ink, 1.4, true)
			"braid_wave":
				var back := PackedVector2Array([
					hc + Vector2(-29.0, -14.0),
					hc + Vector2(-21.0, -32.0),
					hc + Vector2(21.0, -32.0),
					hc + Vector2(29.0, -14.0),
					hc + Vector2(33.0, 38.0),
					hc + Vector2(18.0, 46.0),
					hc + Vector2(-26.0, 40.0),
				])
				draw_colored_polygon(back, hair)
				# Side braid resting forward over right shoulder
				for bi in range(4):
					var bc := hc + Vector2(24.0 - float(bi) * 1.4, 24.0 + float(bi) * 9.0)
					draw_circle(bc, 6.2, hair.darkened(0.06 if bi % 2 == 0 else 0.0))
					draw_arc(bc, 6.2, 0.0, TAU, 12, ink, 1.1, true)
			"curls":
				for ci in range(7):
					var ang: float = -PI + float(ci) * (PI / 6.0)
					var pos := hc + Vector2(cos(ang) * 26.0, sin(ang) * 26.0 - 8.0)
					draw_circle(pos, 11.5, hair)
				draw_circle(hc + Vector2(0.0, -24.0), 16.0, hair_hi.lerp(hair, 0.55))
			_:
				# Crisp short / swept / two-block / spiky crown
				var crown := PackedVector2Array([
					hc + Vector2(-27.0, 2.0),
					hc + Vector2(-26.0, -20.0),
					hc + Vector2(-12.0, -32.0),
					hc + Vector2(14.0, -32.0),
					hc + Vector2(27.0, -18.0),
					hc + Vector2(27.0, 2.0),
				])
				draw_colored_polygon(crown, hair)


	func _draw_front_hair_and_headgear(style: String, hc: Vector2, hair: Color, hair_hi: Color, accent: Color, ink: Color) -> void:
		match style:
			"waves_clip":
				var bangs := PackedVector2Array([
					hc + Vector2(-26.0, 6.0),
					hc + Vector2(-25.0, -20.0),
					hc + Vector2(-6.0, -31.0),
					hc + Vector2(20.0, -28.0),
					hc + Vector2(27.0, -6.0),
					hc + Vector2(20.0, -12.0),
					hc + Vector2(8.0, -6.0),
					hc + Vector2(-5.0, -14.0),
					hc + Vector2(-18.0, -4.0),
				])
				draw_colored_polygon(bangs, hair)
				draw_polyline(PackedVector2Array([hc + Vector2(-15.0, -21.0), hc + Vector2(8.0, -22.0)]), hair_hi, 2.0, true)
				# Terracotta ceramicist hair clip
				draw_colored_polygon(
					PackedVector2Array([
						hc + Vector2(12.0, -15.0),
						hc + Vector2(23.0, -18.0),
						hc + Vector2(24.0, -13.0),
						hc + Vector2(13.0, -10.5),
					]),
					SIGNAL_TERRACOTTA
				)
			"fade_visor":
				var top_hair := PackedVector2Array([
					hc + Vector2(-23.0, -12.0),
					hc + Vector2(-19.0, -28.0),
					hc + Vector2(18.0, -29.0),
					hc + Vector2(23.0, -12.0),
					hc + Vector2(14.0, -16.0),
					hc + Vector2(-14.0, -16.0),
				])
				draw_colored_polygon(top_hair, hair)
				# Sleek athletic runner headband/visor
				draw_colored_polygon(
					PackedVector2Array([
						hc + Vector2(-24.5, -14.0),
						hc + Vector2(24.5, -14.0),
						hc + Vector2(24.0, -8.5),
						hc + Vector2(-24.0, -8.5),
					]),
					accent
				)
				draw_line(hc + Vector2(-24.0, -11.0), hc + Vector2(24.0, -11.0), PAPER_PARCHMENT, 1.0, true)
			"curls":
				for ci in range(5):
					var px: float = -18.0 + float(ci) * 9.0
					draw_circle(hc + Vector2(px, -19.0 + (2.5 if ci % 2 == 0 else -1.5)), 8.2, hair)
				draw_arc(hc + Vector2(-8.0, -21.0), 5.0, 3.4, 5.8, 8, hair_hi, 1.4, true)
			"arch_bob":
				var bob := PackedVector2Array([
					hc + Vector2(-26.0, 14.0),
					hc + Vector2(-25.0, -18.0),
					hc + Vector2(-4.0, -31.0),
					hc + Vector2(22.0, -26.0),
					hc + Vector2(26.0, 12.0),
					hc + Vector2(21.0, -11.0),
					hc + Vector2(4.0, -17.0),
					hc + Vector2(-16.0, -9.0),
					hc + Vector2(-21.0, 12.0),
				])
				draw_colored_polygon(bob, hair)
				draw_polyline(PackedVector2Array([hc + Vector2(-14.0, -22.0), hc + Vector2(12.0, -20.0)]), hair_hi, 2.0, true)
			"spiky_harajuku":
				var spikes := PackedVector2Array([
					hc + Vector2(-26.0, -4.0),
					hc + Vector2(-29.0, -22.0),
					hc + Vector2(-15.0, -35.0),
					hc + Vector2(-4.0, -27.0),
					hc + Vector2(7.0, -36.0),
					hc + Vector2(16.0, -26.0),
					hc + Vector2(29.0, -21.0),
					hc + Vector2(26.0, -2.0),
					hc + Vector2(17.0, -10.0),
					hc + Vector2(8.0, -3.0),
					hc + Vector2(0.0, -12.0),
					hc + Vector2(-10.0, -2.0),
					hc + Vector2(-18.0, -11.0),
				])
				draw_colored_polygon(spikes, hair)
				draw_polyline(PackedVector2Array([hc + Vector2(-14.0, -25.0), hc + Vector2(7.0, -27.0)]), hair_hi, 1.8, true)
			"hime_sakura":
				var hime := PackedVector2Array([
					hc + Vector2(-25.0, 16.0),
					hc + Vector2(-25.0, -20.0),
					hc + Vector2(0.0, -31.0),
					hc + Vector2(25.0, -20.0),
					hc + Vector2(25.0, 16.0),
					hc + Vector2(19.0, 14.0),
					hc + Vector2(19.0, -10.0),
					hc + Vector2(-19.0, -10.0),
					hc + Vector2(-19.0, 14.0),
				])
				draw_colored_polygon(hime, hair)
				# Twin sakura pink hairpins on left temple
				draw_line(hc + Vector2(-20.0, -14.0), hc + Vector2(-10.0, -16.5), Color("#FF9CC2"), 2.4, true)
				draw_line(hc + Vector2(-19.0, -10.5), hc + Vector2(-9.0, -13.0), Color("#FF9CC2"), 2.0, true)
			"swept_silver":
				var swept := PackedVector2Array([
					hc + Vector2(-25.0, -6.0),
					hc + Vector2(-23.0, -24.0),
					hc + Vector2(-6.0, -32.0),
					hc + Vector2(20.0, -29.0),
					hc + Vector2(26.0, -10.0),
					hc + Vector2(19.0, -16.0),
					hc + Vector2(-2.0, -19.0),
					hc + Vector2(-19.0, -12.0),
				])
				draw_colored_polygon(swept, hair)
				# Distinguished silver side temples
				draw_line(hc + Vector2(-16.0, -24.0), hc + Vector2(14.0, -23.0), Color("#D2CBC2"), 2.2, true)
			"braid_wave":
				var front := PackedVector2Array([
					hc + Vector2(-26.0, 4.0),
					hc + Vector2(-24.0, -22.0),
					hc + Vector2(0.0, -32.0),
					hc + Vector2(24.0, -22.0),
					hc + Vector2(26.0, 4.0),
					hc + Vector2(17.0, -13.0),
					hc + Vector2(-2.0, -18.0),
					hc + Vector2(-18.0, -9.0),
				])
				draw_colored_polygon(front, hair)
				draw_polyline(PackedVector2Array([hc + Vector2(-12.0, -24.0), hc + Vector2(12.0, -22.0)]), hair_hi, 1.8, true)
			"two_block":
				var tb := PackedVector2Array([
					hc + Vector2(-25.0, -6.0),
					hc + Vector2(-24.0, -23.0),
					hc + Vector2(-4.0, -32.0),
					hc + Vector2(18.0, -30.0),
					hc + Vector2(25.0, -10.0),
					hc + Vector2(18.0, -11.0),
					hc + Vector2(6.0, -5.0),
					hc + Vector2(-4.0, -13.0),
					hc + Vector2(-16.0, -6.0),
				])
				draw_colored_polygon(tb, hair)
				draw_polyline(PackedVector2Array([hc + Vector2(-14.0, -22.0), hc + Vector2(11.0, -23.0)]), hair_hi, 1.8, true)
			"waves_beret":
				var bangs := PackedVector2Array([
					hc + Vector2(-25.0, 8.0),
					hc + Vector2(-23.0, -19.0),
					hc + Vector2(23.0, -19.0),
					hc + Vector2(25.0, 8.0),
					hc + Vector2(18.0, -8.0),
					hc + Vector2(3.0, -12.0),
					hc + Vector2(-14.0, -7.0),
				])
				draw_colored_polygon(bangs, hair)
				# Tilted Hongdae golden-ochre knit beret
				var beret := PackedVector2Array([
					hc + Vector2(-28.0, -14.0),
					hc + Vector2(-22.0, -31.0),
					hc + Vector2(8.0, -36.0),
					hc + Vector2(29.0, -23.0),
					hc + Vector2(24.0, -13.0),
				])
				draw_colored_polygon(beret, accent)
				var b_closed := beret.duplicate()
				b_closed.append(beret[0])
				draw_polyline(b_closed, ink, 1.4, true)
			_:
				draw_arc(hc + Vector2(0.0, -14.0), 22.0, PI, TAU, 16, hair, 8.0, true)


	func _draw_face_features(hc: Vector2, expression: String, hair: Color, accent: Color, ink: Color, skin_sh: Color) -> void:
		var eye_y: float = hc.y + 1.5
		var lx: float = hc.x - 9.5
		var rx: float = hc.x + 9.5

		# Eyebrows
		var brow_tilt: float = -1.2 if expression in ["confident", "hype", "focused"] else 0.4
		draw_line(Vector2(lx - 5.2, eye_y - 7.0 - brow_tilt), Vector2(lx + 4.8, eye_y - 7.8 + brow_tilt), hair, 1.7, true)
		draw_line(Vector2(rx - 4.8, eye_y - 7.8 + brow_tilt), Vector2(rx + 5.2, eye_y - 7.0 - brow_tilt), hair, 1.7, true)

		# Stylized Eyes (clean white sclera, deep iris, crisp upper lash, specular glint)
		for ex in [lx, rx]:
			draw_colored_polygon(
				PackedVector2Array([
					Vector2(ex - 4.8, eye_y),
					Vector2(ex - 2.0, eye_y - 3.2),
					Vector2(ex + 3.2, eye_y - 2.8),
					Vector2(ex + 4.8, eye_y + 0.5),
					Vector2(ex + 2.0, eye_y + 2.6),
					Vector2(ex - 2.5, eye_y + 2.2),
				]),
				Color("#F9F7F2")
			)
			draw_circle(Vector2(ex + 0.3, eye_y - 0.1), 2.7, Color("#1D2430"))
			draw_circle(Vector2(ex + 0.3, eye_y + 0.4), 1.5, accent.lerp(Color("#1D2430"), 0.55))
			draw_circle(Vector2(ex - 0.8, eye_y - 1.1), 0.95, Color.WHITE)
			# Upper eyelash sweep
			draw_polyline(
				PackedVector2Array([
					Vector2(ex - 5.2, eye_y + 0.2),
					Vector2(ex - 2.0, eye_y - 3.4),
					Vector2(ex + 3.4, eye_y - 3.0),
					Vector2(ex + 5.0, eye_y - 0.3),
				]),
				ink,
				1.8,
				true
			)

		# Subtle nose bridge mark
		draw_polyline(
			PackedVector2Array([
				hc + Vector2(0.0, 2.0),
				hc + Vector2(1.4, 9.2),
				hc + Vector2(-1.4, 10.2),
			]),
			skin_sh.darkened(0.18),
			1.2,
			true
		)

		# Tailored expression mouth
		match expression:
			"grin", "hype", "upbeat":
				var smile := PackedVector2Array([
					hc + Vector2(-6.5, 16.0),
					hc + Vector2(6.5, 15.5),
					hc + Vector2(3.5, 20.5),
					hc + Vector2(-3.5, 20.5),
				])
				draw_colored_polygon(smile, Color("#F9F7F2"))
				draw_polyline(PackedVector2Array([hc + Vector2(-6.5, 16.0), hc + Vector2(0.0, 17.5), hc + Vector2(6.5, 15.5)]), ink, 1.4, true)
			"focused", "distinguished":
				draw_line(hc + Vector2(-5.2, 17.5), hc + Vector2(5.2, 16.8), ink, 1.45, true)
			_:
				draw_polyline(
					PackedVector2Array([
						hc + Vector2(-5.8, 16.4),
						hc + Vector2(0.0, 18.8),
						hc + Vector2(6.2, 15.6),
					]),
					ink,
					1.45,
					true
				)


	func _draw_eyewear(eyewear: String, hc: Vector2, ink: Color) -> void:
		var ey: float = hc.y + 1.6
		var lx: float = hc.x - 9.5
		var rx: float = hc.x + 9.5
		match eyewear:
			"round_tortoise":
				var frame := Color("#5A3720")
				draw_arc(Vector2(lx, ey), 6.8, 0.0, TAU, 18, frame, 1.6, true)
				draw_arc(Vector2(rx, ey), 6.8, 0.0, TAU, 18, frame, 1.6, true)
				draw_line(Vector2(lx + 6.8, ey - 0.5), Vector2(rx - 6.8, ey - 0.5), frame, 1.4, true)
			"hex_gold":
				var gold := Color("#D8AC48")
				UIKit.draw_specimen_glyph(self, "hex", Vector2(lx, ey), 7.2, gold, 1.4, 0.0, false)
				UIKit.draw_specimen_glyph(self, "hex", Vector2(rx, ey), 7.2, gold, 1.4, 0.0, false)
				draw_line(Vector2(lx + 6.5, ey - 0.8), Vector2(rx - 6.5, ey - 0.8), gold, 1.3, true)
			"brass_monocle":
				var brass := Color("#D4A442")
				draw_circle(Vector2(rx, ey), 7.4, Color(0.95, 0.98, 1.0, 0.16))
				draw_arc(Vector2(rx, ey), 7.4, 0.0, TAU, 20, brass, 1.7, true)
				# Delicate horologist brass chain down cheek
				draw_polyline(
					PackedVector2Array([
						Vector2(rx + 7.2, ey + 2.0),
						Vector2(rx + 10.5, ey + 15.0),
						Vector2(rx + 7.0, ey + 31.0),
					]),
					brass,
					1.0,
					true
				)
			"half_rim":
				draw_polyline(
					PackedVector2Array([
						Vector2(lx - 6.8, ey - 4.2),
						Vector2(lx + 6.4, ey - 4.2),
						Vector2(rx - 6.4, ey - 4.2),
						Vector2(rx + 6.8, ey - 4.2),
					]),
					ink,
					1.6,
					true
				)
				draw_line(Vector2(lx - 6.2, ey + 3.2), Vector2(lx + 5.8, ey + 3.2), Color(0.55, 0.65, 0.78, 0.55), 0.9, true)
				draw_line(Vector2(rx - 5.8, ey + 3.2), Vector2(rx + 6.2, ey + 3.2), Color(0.55, 0.65, 0.78, 0.55), 0.9, true)


	func _draw_outfit_accessory(acc: String, sh_c: Vector2, accent: Color, ink: Color) -> void:
		match acc:
			"leica_strap":
				# Diagonal rangefinder camera strap across shoulder + silver shutter ring
				draw_line(sh_c + Vector2(-22.0, -3.0), sh_c + Vector2(18.0, 44.0), Color("#2B2420"), 4.2, true)
				draw_line(sh_c + Vector2(-22.0, -3.0), sh_c + Vector2(18.0, 44.0), Color("#A89F92"), 1.0, true)
			"neck_headphones":
				# Studio over-ear headphones resting around Kenji's collar!
				draw_arc(sh_c + Vector2(0.0, 2.0), 21.0, 0.2, PI - 0.2, 16, Color("#1D222D"), 3.6, true)
				draw_circle(sh_c + Vector2(-19.0, 12.0), 8.2, Color("#D92E48"))
				draw_circle(sh_c + Vector2(19.0, 12.0), 8.2, Color("#D92E48"))
				draw_arc(sh_c + Vector2(-19.0, 12.0), 8.2, 0.0, TAU, 14, ink, 1.3, true)
				draw_arc(sh_c + Vector2(19.0, 12.0), 8.2, 0.0, TAU, 14, ink, 1.3, true)
			"pocket_chain":
				# Brass horologist lapel chain
				draw_polyline(
					PackedVector2Array([
						sh_c + Vector2(-16.0, 18.0),
						sh_c + Vector2(-4.0, 28.0),
						sh_c + Vector2(14.0, 22.0),
					]),
					Color("#E6B84C"),
					1.6,
					true
				)
			"pick_pendant":
				# Acoustic guitar pick pendant on leather cord
				draw_polyline(
					PackedVector2Array([sh_c + Vector2(-8.0, 2.0), sh_c + Vector2(0.0, 24.0), sh_c + Vector2(8.0, 2.0)]),
					ink,
					1.1,
					true
				)
				UIKit.draw_specimen_glyph(self, "triangle", sh_c + Vector2(0.0, 26.0), 5.2, Color("#E6B84C"), 1.0, PI, true)
			"synth_strap":
				# Haechi orange modular audio sling
				draw_line(sh_c + Vector2(20.0, -3.0), sh_c + Vector2(-18.0, 44.0), Color("#D95626"), 5.0, true)
				draw_line(sh_c + Vector2(20.0, -3.0), sh_c + Vector2(-18.0, 44.0), Color("#38D6FF"), 1.1, true)
			"gold_brooch":
				UIKit.draw_specimen_glyph(self, "diamond", sh_c + Vector2(-16.0, 22.0), 5.0, accent, 1.2, 0.0, true)
			"earbuds_beret":
				draw_line(sh_c + Vector2(-11.0, -4.0), sh_c + Vector2(-14.0, 32.0), PAPER_PARCHMENT, 1.2, true)
				draw_line(sh_c + Vector2(11.0, -4.0), sh_c + Vector2(14.0, 32.0), PAPER_PARCHMENT, 1.2, true)


	func _draw_partner_medallion(center: Vector2, rad: float) -> void:
		var pal: Dictionary = UIKit.get_material_palette(species_material)
		var rim_col: Color = pal.get("accent", SIGNAL_TERRACOTTA) as Color
		var glyph_kind: String = String(pal.get("glyph_kind", "diamond"))

		# Clean circular Partner badge (single ring, zero spinning reticle ticks)
		draw_circle(center, rad + 1.5, Color(0.02, 0.03, 0.05, 0.45))
		draw_circle(center, rad, UIKit.V4_BG_DEEP)
		draw_arc(center, rad, 0.0, TAU, 32, UIKit.V4_HAIRLINE_HI, 1.5, true)

		# Subtle material crest watermark via ScanmonUIKit.draw_specimen_glyph
		UIKit.draw_specimen_glyph(
			self,
			glyph_kind,
			center,
			rad * 0.62,
			Color(rim_col.r, rim_col.g, rim_col.b, 0.25),
			1.1,
			0.0,
			false
		)

		# Crisp custom vector Partner Scanmon silhouette inside aperture
		var fg: Color = PAPER_PARCHMENT
		match species_id:
			"species_shutterhop":
				# Vintage 35mm Leica camera silhouette
				draw_rect(Rect2(center + Vector2(-9.5, -5.5), Vector2(19.0, 12.0)), fg, false, 1.5)
				draw_rect(Rect2(center + Vector2(-4.0, -8.5), Vector2(8.0, 3.0)), fg, true)
				draw_arc(center + Vector2(0.0, 0.5), 4.2, 0.0, TAU, 16, rim_col.lightened(0.25), 1.6, true)
				draw_circle(center + Vector2(6.0, -3.2), 1.3, SIGNAL_TERRACOTTA)
			"species_lacelope":
				# Dynamic running sneaker silhouette
				var shoe := PackedVector2Array([
					center + Vector2(-10.0, 5.0),
					center + Vector2(-8.0, -4.5),
					center + Vector2(-1.0, -2.0),
					center + Vector2(10.5, 1.5),
					center + Vector2(10.0, 5.5),
				])
				draw_colored_polygon(shoe, fg)
				draw_line(center + Vector2(-10.0, 6.2), center + Vector2(10.5, 6.2), rim_col.lightened(0.3), 1.8, true)
			"species_plushdamper":
				# Quilted bolster cushion with stitched cross
				draw_rect(Rect2(center + Vector2(-9.0, -6.0), Vector2(18.0, 12.0)), fg, false, 1.6)
				draw_line(center + Vector2(-6.0, -3.5), center + Vector2(6.0, 3.5), rim_col.lightened(0.25), 1.3, true)
				draw_line(center + Vector2(6.0, -3.5), center + Vector2(-6.0, 3.5), rim_col.lightened(0.25), 1.3, true)
			"species_verdelume":
				# Emerald-shade brass desk lamp
				var shade := PackedVector2Array([
					center + Vector2(-8.5, -1.0),
					center + Vector2(-5.0, -8.0),
					center + Vector2(5.0, -8.0),
					center + Vector2(8.5, -1.0),
				])
				draw_colored_polygon(shade, COHERENCE_JADE)
				draw_line(center + Vector2(0.0, -1.0), center + Vector2(0.0, 8.0), fg, 1.8, true)
				draw_line(center + Vector2(-6.0, 8.0), center + Vector2(6.0, 8.0), fg, 2.0, true)
			"species_sonacush":
				# Twin-cup studio headphones
				draw_arc(center + Vector2(0.0, 1.0), 8.5, PI, TAU, 16, fg, 1.7, true)
				draw_rect(Rect2(center + Vector2(-10.5, -1.0), Vector2(4.2, 8.5)), rim_col.lightened(0.25), true)
				draw_rect(Rect2(center + Vector2(6.3, -1.0), Vector2(4.2, 8.5)), rim_col.lightened(0.25), true)
			"species_lumenfacet":
				# Faceted crystal prism + refractive ray
				UIKit.draw_specimen_glyph(self, "triangle", center, 9.0, fg, 1.6, 0.0, false)
				draw_line(center + Vector2(-10.0, 2.0), center + Vector2(10.0, -3.0), rim_col.lightened(0.35), 1.3, true)
			"species_tockwind":
				# Horologist pocket watch with hands
				draw_arc(center + Vector2(0.0, 1.0), 8.2, 0.0, TAU, 20, fg, 1.6, true)
				draw_line(center + Vector2(0.0, 1.0), center + Vector2(0.0, -4.5), POISE_AMBER, 1.5, true)
				draw_line(center + Vector2(0.0, 1.0), center + Vector2(4.8, 2.2), fg, 1.4, true)
				draw_rect(Rect2(center + Vector2(-2.2, -10.2), Vector2(4.4, 2.4)), POISE_AMBER, true)
			"species_strumhollow":
				# Acoustic wooden guitar silhouette
				draw_circle(center + Vector2(-1.0, 4.0), 5.6, fg)
				draw_circle(center + Vector2(-1.0, -2.5), 4.0, fg)
				draw_circle(center + Vector2(-1.0, 3.2), 2.0, INK_OBSIDIAN)
				draw_line(center + Vector2(-1.0, -5.5), center + Vector2(4.5, -11.5), rim_col.lightened(0.28), 2.0, true)
			"species_voltcoil":
				# Helical tension spring coil
				var pts := PackedVector2Array([
					center + Vector2(-6.5, -7.5),
					center + Vector2(6.5, -4.0),
					center + Vector2(-6.5, -0.5),
					center + Vector2(6.5, 3.0),
					center + Vector2(-6.5, 6.5),
					center + Vector2(5.5, 8.5),
				])
				draw_polyline(pts, rim_col.lightened(0.32), 1.8, true)
			_:
				UIKit.draw_specimen_glyph(self, glyph_kind, center, 8.0, fg, 1.6, 0.0, false)


# =============================================================================
# Inner Class 4: Staggered `-6 deg` Editorial Choice Ribbon (`ChoiceRibbonButton`)
# =============================================================================

class ChoiceRibbonButton extends Control:
	signal triggered(choice_id: String)

	var choice_id: String = ""
	var key_label: String = "1"
	var title_text: String = "SQUAD DUEL (2v2)"
	var badge_text: String = "2v2"
	var accent_color: Color = SIGNAL_TERRACOTTA
	var is_completed_style: bool = false

	var hovered: bool = false
	var keyboard_focused: bool = false
	var _hover_t: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = Vector2(236.0, 34.0)

	func configure(p_id: String, p_key: String, p_title: String, p_badge: String, p_accent: Color, p_completed: bool = false) -> void:
		choice_id = p_id
		key_label = p_key
		title_text = p_title
		badge_text = p_badge
		accent_color = p_accent
		is_completed_style = p_completed
		queue_redraw()

	func _ready() -> void:
		set_process(false)

	func set_keyboard_focused(val: bool) -> void:
		if keyboard_focused != val:
			keyboard_focused = val
			set_process(true)
			queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			hovered = true
			set_process(true)
			queue_redraw()
		elif what == NOTIFICATION_MOUSE_EXIT:
			hovered = false
			set_process(true)
			queue_redraw()

	func _process(delta: float) -> void:
		var target: float = 1.0 if (hovered or keyboard_focused) else 0.0
		if absf(_hover_t - target) > 0.005:
			_hover_t = move_toward(_hover_t, target, delta * 11.0)
			queue_redraw()
		else:
			_hover_t = target
			set_process(false)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				triggered.emit(choice_id)
				accept_event()
		elif event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed:
				triggered.emit(choice_id)
				accept_event()

	func _draw() -> void:
		if size.x < 30.0 or size.y < 14.0:
			return
		var w: float = size.x
		var h: float = size.y
		var active_f: float = maxf(_hover_t, 1.0 if (hovered or keyboard_focused) else 0.0)
		var r := Rect2(Vector2.ZERO, Vector2(w, h))

		# Authentic Mirror's Edge Catalyst flat architectural choice row (ZERO colored borders or vertical stripes!)
		var bg_col: Color = Color(1.0, 1.0, 1.0, 0.04).lerp(Color(0.98, 0.98, 0.97, 0.96), active_f)
		var border_col: Color = Color(1.0, 1.0, 1.0, 0.95) if active_f > 0.5 else Color(1.0, 1.0, 1.0, 0.14)
		UIKit.draw_v4_plate(self, r, 0, bg_col, border_col, 1.0)

		# Clean numeric keycap [1]..[4] (vivid Catalyst crimson on active row!)
		var pip_rect := Rect2(Vector2(8.0, (h - 18.0) * 0.5), Vector2(18.0, 18.0))
		var pip_bg: Color = DS.SIGNAL if active_f > 0.5 else Color(1.0, 1.0, 1.0, 0.08)
		var pip_border: Color = Color(0, 0, 0, 0) if active_f > 0.5 else Color(1.0, 1.0, 1.0, 0.24)
		UIKit.draw_v4_plate(self, pip_rect, 0, pip_bg, pip_border, 1.0)

		var f_mono: Font = UIKit.font_mono_med()
		var f_med: Font = UIKit.font_medium()
		if f_mono != null:
			draw_string(
				f_mono,
				Vector2(pip_rect.position.x + 5.8, pip_rect.position.y + 12.6),
				key_label,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				10,
				UIKit.V4_INK_PRIMARY
			)

		# Choice Title
		var title_col: Color = UIKit.V4_BG_DEEP if active_f > 0.5 else (UIKit.V4_SEM_GOOD if is_completed_style else UIKit.V4_INK_PRIMARY)
		if f_med != null:
			draw_string(
				f_med,
				Vector2(34.0, h * 0.5 + 4.2),
				title_text,
				HORIZONTAL_ALIGNMENT_LEFT,
				maxf(60.0, w - 94.0),
				11,
				title_col
			)

		# Right-aligned quiet micro-tag
		if not badge_text.is_empty() and f_mono != null:
			var badge_col: Color = UIKit.V4_BG_DEEP.lerp(UIKit.V4_ACCENT, 0.45) if active_f > 0.5 else (UIKit.V4_SEM_GOOD if is_completed_style else UIKit.V4_INK_MUTED)
			draw_string(
				f_mono,
				Vector2(w - 62.0, h * 0.5 + 3.8),
				badge_text,
				HORIZONTAL_ALIGNMENT_RIGHT,
				52.0,
				9,
				badge_col
			)


# =============================================================================
# Inner Class 5: Mitered Top-Right Close Control (`CLOSE [ESC]`)
# =============================================================================

class CloseChipButton extends Control:
	signal close_clicked

	var hovered: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = Vector2(88.0, 22.0)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			hovered = true
			queue_redraw()
		elif what == NOTIFICATION_MOUSE_EXIT:
			hovered = false
			queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				close_clicked.emit()
				accept_event()
		elif event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed:
				close_clicked.emit()
				accept_event()

	func _draw() -> void:
		var bg: Color = DS.SIGNAL if hovered else DS.BG_ELEVATED
		var border: Color = DS.SIGNAL if hovered else DS.HAIRLINE_HI
		DS.draw_plate(self, Rect2(Vector2.ZERO, size), bg, border, DS.RADIUS_SHARP, 1.0)
		var f_mono: Font = UIKit.font_mono_med()
		if f_mono != null:
			draw_string(
				f_mono,
				Vector2(10.0, size.y * 0.5 + 3.8),
				"CLOSE [ESC]",
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				9,
				Color.WHITE if hovered else DS.INK_SECONDARY
			)


# =============================================================================
# NPCDialogueOverlay State & UI Graph
# =============================================================================

var _ui_built: bool = false
var _is_open: bool = false
var _current_npc_id: String = ""
var _current_npc_info: Dictionary = {}
var _current_profile: Dictionary = {}
var _current_quest_info: Dictionary = {}
var _is_recruited: bool = false
var _raid_active: bool = false
var _squad_size: int = 2
var _rumor_cursor: int = 0
var _focused_choice_idx: int = 0
var _toast_timer: float = 0.0
var _toast_text: String = ""
var _toast_color: Color = COHERENCE_JADE

var _scrim: ScrimBackdrop = null
var _stage: Control = null
var _plate: DialoguePlateCanvas = null
var _portrait: NPCPortraitCanvas = null
var _close_btn: CloseChipButton = null

var _telemetry_lbl: Label = null
var _status_lbl: Label = null
var _speaker_name_lbl: Label = null
var _speaker_role_lbl: Label = null
var _dialogue_scroll: UIKit.FadedScrollContainer = null
var _dialogue_lbl: Label = null
var _footer_bar: ColorRect = null
var _footer_lbl: Label = null
var _choice_buttons: Array = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_ui_built()
	visible = _is_open
	_layout_stage()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _ui_built:
		_layout_stage()


func _process(delta: float) -> void:
	if not _is_open:
		return
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_timer <= 0.0:
			_toast_text = ""
			_refresh_footer_strip()


func _input(event: InputEvent) -> void:
	if not _is_open or not visible:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		var handled: bool = true
		match ke.keycode:
			KEY_ESCAPE:
				close_dialogue()
			KEY_1:
				_handle_choice_triggered("duel")
			KEY_2:
				_handle_choice_triggered("quest")
			KEY_3:
				_handle_choice_triggered("recruit")
			KEY_4:
				_handle_choice_triggered("rumor")
			KEY_UP:
				_move_keyboard_focus(-1)
			KEY_DOWN:
				_move_keyboard_focus(1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if _focused_choice_idx >= 0 and _focused_choice_idx < _choice_buttons.size():
					var btn := _choice_buttons[_focused_choice_idx] as ChoiceRibbonButton
					_handle_choice_triggered(btn.choice_id)
			_:
				handled = false
		if handled and is_inside_tree():
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


# =============================================================================
# Public API
# =============================================================================

func open_for_npc(
	npc_info: Dictionary,
	quest_info: Dictionary = {},
	is_recruited: bool = false,
	raid_active: bool = false
) -> void:
	_ensure_ui_built()

	var raw_id: String = String(npc_info.get("trainer_id", npc_info.get("id", "trainer_maya"))).strip_edges().to_lower()
	if raw_id.is_empty():
		raw_id = "trainer_maya"

	_current_npc_id = raw_id
	_current_npc_info = npc_info.duplicate(true)
	_current_profile = _resolve_npc_profile(raw_id, npc_info)
	_current_quest_info = quest_info.duplicate(true)
	_is_recruited = is_recruited
	_raid_active = raid_active
	_rumor_cursor = 0
	_toast_timer = 0.0
	_toast_text = ""

	var defeated: bool = bool(npc_info.get("defeated", false))
	var req_squad: int = int(npc_info.get("squad_size", 3 if defeated else 2))
	_squad_size = clampi(req_squad, 2, 3)

	var npc_name: String = String(npc_info.get("trainer_name", npc_info.get("name", _current_profile["name"])))
	var sp_id: String = String(npc_info.get("species_id", _current_profile["species_id"]))
	var sp_name: String = String(npc_info.get("species_name", _current_profile["species_name"]))
	var accent: Color = _current_profile["accent"] as Color

	_plate.accent_color = accent
	_plate.raid_active = _raid_active
	_plate.district_tag = String(_current_profile["district_tag"])
	_plate.species_tag = sp_name.to_upper()
	_plate.queue_redraw()

	_portrait.configure(_current_npc_id, _current_profile, sp_id, sp_name, _is_recruited, _raid_active)

	var district_tag: String = String(_current_profile["district_tag"])
	_telemetry_lbl.text = "%s  ·  PARTNER: %s" % [district_tag, sp_name.to_upper()]
	_speaker_name_lbl.text = npc_name.to_upper()
	_speaker_role_lbl.text = String(_current_profile["role"])
	_speaker_role_lbl.add_theme_color_override("font_color", UIKit.V4_SEM_DANGER if _raid_active else UIKit.V4_INK_MUTED)

	_refresh_status_chips()
	set_dialogue_text(_pick_opening_dialogue_line(defeated))
	_refresh_choice_ribbons()
	_refresh_footer_strip()
	_set_keyboard_focus(0)

	_is_open = true
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_layout_stage()


func close_dialogue() -> void:
	var was_open: bool = _is_open
	var prev_id: String = _current_npc_id
	_is_open = false
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if was_open:
		dialogue_closed.emit(prev_id)


func is_open() -> bool:
	return _is_open


func get_current_npc_id() -> String:
	return _current_npc_id


func get_plate_rect() -> Rect2:
	## Screen rect the dialogue UI occupies (plate plus anything breaking above it), in viewport pixels.
	## The focus camera frames the speaker so the head and chest stay above this rect.
	_ensure_ui_built()
	return Rect2(position + _stage.position, _stage.size)


func get_choice_buttons() -> Array:
	_ensure_ui_built()
	return _choice_buttons.duplicate()


func trigger_choice_for_test(choice_id: String) -> bool:
	_ensure_ui_built()
	var key: String = choice_id.strip_edges().to_lower()
	match key:
		"1", "duel", "squad_duel":
			_handle_choice_triggered("duel")
			return true
		"2", "quest", "field_scan_quest":
			_handle_choice_triggered("quest")
			return true
		"3", "recruit", "recruit_for_raid":
			_handle_choice_triggered("recruit")
			return true
		"4", "rumor", "city_rumor":
			_handle_choice_triggered("rumor")
			return true
		"close", "esc", "escape":
			close_dialogue()
			return true
		_:
			return false


func set_dialogue_text(line: String) -> void:
	_ensure_ui_built()
	if _dialogue_lbl != null:
		_dialogue_lbl.text = line


# =============================================================================
# UI Construction & Responsive Layout
# =============================================================================

func _ensure_ui_built() -> void:
	if _ui_built:
		return
	_ui_built = true

	_scrim = ScrimBackdrop.new()
	_scrim.name = "DialogueScrim"
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.outside_clicked.connect(close_dialogue)
	add_child(_scrim)

	_stage = Control.new()
	_stage.name = "DialogueStage"
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)

	# Mitered Obsidian/Parchment Dialogue Plate sits 42 px below _stage top so
	# the custom vector NPC bust portrait breaks cleanly 42 px ABOVE the plate!
	_plate = DialoguePlateCanvas.new()
	_plate.name = "DialoguePlate"
	_stage.add_child(_plate)

	# Frame-Breaking Custom Vector Bust Portrait (`144 x 188`, top at y = 0!)
	_portrait = NPCPortraitCanvas.new()
	_portrait.name = "NPCPortraitCanvas"
	_portrait.position = Vector2(14.0, 0.0)
	_portrait.size = Vector2(144.0, 188.0)
	_stage.add_child(_portrait)

	# Top-right mitered CLOSE [ESC] chip anchored onto the upper right rim
	_close_btn = CloseChipButton.new()
	_close_btn.name = "CloseDialogueButton"
	_close_btn.size = Vector2(88.0, 22.0)
	_close_btn.close_clicked.connect(close_dialogue)
	_stage.add_child(_close_btn)

	# --- Narrative Column inside _plate ---
	_telemetry_lbl = Label.new()
	_telemetry_lbl.name = "TelemetryLabel"
	_telemetry_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_telemetry_lbl.clip_text = true
	_telemetry_lbl.add_theme_font_override("font", UIKit.font_mono_med())
	_telemetry_lbl.add_theme_font_size_override("font_size", 8)
	_telemetry_lbl.add_theme_color_override("font_color", Color(HAIRLINE_IVORY.r, HAIRLINE_IVORY.g, HAIRLINE_IVORY.b, 0.72))
	_plate.add_child(_telemetry_lbl)

	_status_lbl = Label.new()
	_status_lbl.name = "StatusChipsLabel"
	_status_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_lbl.clip_text = true
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_lbl.add_theme_font_override("font", UIKit.font_mono_med())
	_status_lbl.add_theme_font_size_override("font_size", 9)
	_status_lbl.add_theme_color_override("font_color", COHERENCE_JADE)
	_plate.add_child(_status_lbl)

	_speaker_name_lbl = Label.new()
	_speaker_name_lbl.name = "SpeakerNameLabel"
	_speaker_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speaker_name_lbl.add_theme_font_override("font", UIKit.font_display_light())
	_speaker_name_lbl.add_theme_font_size_override("font_size", 24)
	_speaker_name_lbl.add_theme_color_override("font_color", PAPER_PARCHMENT)
	_plate.add_child(_speaker_name_lbl)

	_speaker_role_lbl = Label.new()
	_speaker_role_lbl.name = "SpeakerRoleLabel"
	_speaker_role_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speaker_role_lbl.add_theme_font_override("font", UIKit.font_mono_med())
	_speaker_role_lbl.add_theme_font_size_override("font_size", 9)
	_speaker_role_lbl.add_theme_color_override("font_color", SIGNAL_TERRACOTTA)
	_plate.add_child(_speaker_role_lbl)

	_dialogue_scroll = UIKit.make_faded_scroll(Color(0.058, 0.072, 0.098, 0.96), 20.0)
	_dialogue_scroll.name = "DialogueBodyFadedScroll"
	_plate.add_child(_dialogue_scroll)

	_dialogue_lbl = Label.new()
	_dialogue_lbl.name = "DialogueBodyLabel"
	_dialogue_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialogue_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dialogue_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialogue_lbl.add_theme_font_override("font", UIKit.font_regular())
	_dialogue_lbl.add_theme_font_size_override("font_size", 13)
	_dialogue_lbl.add_theme_color_override("font_color", Color(PAPER_PARCHMENT.r, PAPER_PARCHMENT.g, PAPER_PARCHMENT.b, 0.96))
	_dialogue_lbl.add_theme_constant_override("line_spacing", 3)
	_dialogue_scroll.add_content(_dialogue_lbl)

	_footer_bar = ColorRect.new()
	_footer_bar.name = "QuestFooterBar"
	_footer_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer_bar.color = Color(PAPER_PARCHMENT.r, PAPER_PARCHMENT.g, PAPER_PARCHMENT.b, 0.08)
	_plate.add_child(_footer_bar)

	_footer_lbl = Label.new()
	_footer_lbl.name = "QuestFooterLabel"
	_footer_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer_lbl.clip_text = true
	_footer_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_footer_lbl.add_theme_font_override("font", UIKit.font_mono_med())
	_footer_lbl.add_theme_font_size_override("font_size", 9)
	_footer_lbl.add_theme_color_override("font_color", POISE_AMBER)
	_plate.add_child(_footer_lbl)

	# --- 4 Staggered `-6 deg` Editorial Choice Ribbons ---
	_choice_buttons.clear()
	var defs: Array[Array] = [
		["duel", "1", "SQUAD DUEL (2v2)", "2v2"],
		["quest", "2", "FIELD SCAN QUEST", "ACCEPT"],
		["recruit", "3", "RECRUIT FOR RAID", "ALLY"],
		["rumor", "4", "CITY RUMOR", "LORE"],
	]
	for item in defs:
		var btn := ChoiceRibbonButton.new()
		btn.name = "ChoiceRibbon_%s" % String(item[0]).capitalize()
		btn.configure(String(item[0]), String(item[1]), String(item[2]), String(item[3]), SIGNAL_TERRACOTTA, false)
		btn.triggered.connect(_handle_choice_triggered)
		_plate.add_child(btn)
		_choice_buttons.append(btn)


func _layout_stage() -> void:
	if not _ui_built or _stage == null:
		return
	var vp_size: Vector2 = size
	if vp_size.x < 100.0 or vp_size.y < 100.0:
		vp_size = Vector2(1280.0, 800.0)

	var plate_w: float = minf(MAX_PLATE_WIDTH_PX, vp_size.x - 32.0)
	var plate_h: float = minf(PLATE_HEIGHT_PX, vp_size.y - 120.0)
	var bottom_margin: float = 24.0 if vp_size.y >= 640.0 else 16.0
	var stage_h: float = plate_h + PORTRAIT_OVERFLOW_PX

	_stage.position = Vector2(roundf((vp_size.x - plate_w) * 0.5), roundf(vp_size.y - bottom_margin - stage_h))
	_stage.size = Vector2(plate_w, stage_h)

	_plate.position = Vector2(0.0, PORTRAIT_OVERFLOW_PX)
	_plate.size = Vector2(plate_w, plate_h)

	# Portrait breaks cleanly 42 px ABOVE _plate's top border!
	var port_h: float = minf(192.0, stage_h - 14.0)
	_portrait.position = Vector2(14.0, 0.0)
	_portrait.size = Vector2(144.0, port_h)

	# Close chip sits neatly perched along the top-right edge of the dialogue plate
	_close_btn.position = Vector2(plate_w - 94.0, PORTRAIT_OVERFLOW_PX - 12.0)
	_close_btn.size = Vector2(88.0, 22.0)

	# Center narrative column geometry
	var col_x: float = 172.0
	var choices_w: float = minf(254.0, plate_w * 0.34)
	var col_w: float = maxf(180.0, plate_w - col_x - choices_w - 30.0)

	_telemetry_lbl.position = Vector2(col_x, 5.0)
	_telemetry_lbl.size = Vector2(col_w + 148.0, 16.0)

	var status_x: float = col_x + col_w + 10.0
	var status_w: float = maxf(80.0, plate_w - 102.0 - status_x)
	_status_lbl.position = Vector2(status_x, 5.0)
	_status_lbl.size = Vector2(status_w, 16.0)

	_speaker_name_lbl.position = Vector2(col_x, 28.0)
	_speaker_name_lbl.size = Vector2(col_w, 30.0)

	_speaker_role_lbl.position = Vector2(col_x, 58.0)
	_speaker_role_lbl.size = Vector2(col_w, 15.0)

	if _dialogue_scroll != null:
		_dialogue_scroll.position = Vector2(col_x, 78.0)
		_dialogue_scroll.size = Vector2(col_w, plate_h - 118.0)
		_dialogue_lbl.custom_minimum_size = Vector2(maxf(120.0, col_w - 10.0), 0.0)

	_footer_bar.position = Vector2(col_x, plate_h - 34.0)
	_footer_bar.size = Vector2(col_w, 22.0)
	_footer_lbl.position = Vector2(col_x + 8.0, plate_h - 30.0)
	_footer_lbl.size = Vector2(col_w - 14.0, 16.0)

	# Clean vertically aligned v4 choice buttons on the right
	var btn_w: float = choices_w - 14.0
	var btn_h: float = 34.0
	var gap_y: float = 6.0
	var start_y: float = 34.0
	var base_x: float = plate_w - choices_w + 2.0
	for i in range(_choice_buttons.size()):
		var btn := _choice_buttons[i] as ChoiceRibbonButton
		btn.position = Vector2(base_x, start_y + float(i) * (btn_h + gap_y))
		btn.size = Vector2(btn_w, btn_h)
		btn.queue_redraw()

	_plate.queue_redraw()
	_portrait.queue_redraw()


# =============================================================================
# Choice Handling, Reactive Persona Dialogue & Status Updates
# =============================================================================

func _handle_choice_triggered(choice_id: String) -> void:
	if not _is_open:
		return
	match choice_id:
		"duel":
			_set_keyboard_focus(0)
			duel_requested.emit(_current_npc_id, _squad_size)
		"quest":
			_set_keyboard_focus(1)
			var qid: String = String(_current_quest_info.get("quest_id", _current_quest_info.get("id", "")))
			var q_state: String = String(_current_quest_info.get("state", "none" if qid.is_empty() else "available")).to_lower()
			if qid.is_empty():
				set_dialogue_text(String(_current_profile.get("quest_accept_line", "Open the camera to scan nearby everyday objects.")))
				_show_footer_toast("CAMERA READY", UIKit.V4_INK_PRIMARY)
				quest_action_requested.emit(_current_npc_id, "", "open_scanner")
			elif q_state == "available":
				_current_quest_info["state"] = "active"
				set_dialogue_text(String(_current_profile.get("quest_accept_line", "Field quest accepted! Scan a matching real-world object.")))
				_show_footer_toast("QUEST ACCEPTED  ·  %s" % String(_current_quest_info.get("title", "FIELD QUEST")).to_upper(), UIKit.V4_SEM_WARN)
				_refresh_choice_ribbons()
				quest_action_requested.emit(_current_npc_id, qid, "accept")
			elif q_state == "active":
				_show_footer_toast("OPENING CAMERA...", UIKit.V4_INK_PRIMARY)
				quest_action_requested.emit(_current_npc_id, qid, "open_scanner")
			else:
				set_dialogue_text(String(_current_profile.get("greeting_quest_done", "Field quest already completed — outstanding specimen!")))
				_show_footer_toast("★ QUEST COMPLETE · REWARD UNLOCKED", COHERENCE_JADE)
				quest_action_requested.emit(_current_npc_id, qid, "inspect_completed")
		"recruit":
			_set_keyboard_focus(2)
			var newly_recruited: bool = not _is_recruited
			_is_recruited = true
			var npc_name: String = String(_current_npc_info.get("trainer_name", _current_npc_info.get("name", _current_profile["name"]))).to_upper()
			var sp_name: String = String(_current_npc_info.get("species_name", _current_profile["species_name"])).to_upper()
			set_dialogue_text(String(_current_profile.get("recruit_line", "We'll rally to your side on the next Kaiju Raid!")))
			_show_footer_toast(
				"★ %s & %s JOINED RAID SQUAD!" % [npc_name, sp_name] if newly_recruited else "★ %s & %s STANDING BY FOR RAID!" % [npc_name, sp_name],
				COHERENCE_JADE
			)
			_portrait.is_recruited = true
			_portrait.queue_redraw()
			_refresh_status_chips()
			_refresh_choice_ribbons()
			recruit_raid_ally_requested.emit(_current_npc_id)
		"rumor":
			_set_keyboard_focus(3)
			var rumors: Array = _current_profile.get("rumors", [])
			if not rumors.is_empty():
				var line: String = String(rumors[_rumor_cursor % rumors.size()])
				_rumor_cursor += 1
				set_dialogue_text(line)
				_show_footer_toast("CITY TIP [%d/%d]" % [((_rumor_cursor - 1) % rumors.size()) + 1, rumors.size()], UIKit.V4_INK_SECONDARY)
			else:
				set_dialogue_text("Keep watching how street props react — wet stone, iron lamps, and bronze chime together in chain combos.")


func _refresh_choice_ribbons() -> void:
	if _choice_buttons.size() < 4:
		return
	var accent: Color = _current_profile.get("accent", SIGNAL_TERRACOTTA) as Color

	# 1. Squad Duel (2v2 / 3v3)
	var duel_btn := _choice_buttons[0] as ChoiceRibbonButton
	var duel_tag: String = "%dv%d" % [_squad_size, _squad_size]
	duel_btn.configure("duel", "1", "SQUAD DUEL (%s)" % duel_tag, duel_tag, SIGNAL_TERRACOTTA, false)

	# 2. Field Scan Quest (Available -> ACCEPT, Active -> OPEN SCANNER, Done -> QUEST COMPLETE ★)
	var quest_btn := _choice_buttons[1] as ChoiceRibbonButton
	var qid: String = String(_current_quest_info.get("quest_id", _current_quest_info.get("id", "")))
	var q_state: String = String(_current_quest_info.get("state", "none" if qid.is_empty() else "available")).to_lower()
	if qid.is_empty():
		quest_btn.configure("quest", "2", "FIELD SCAN QUEST", "SCAN", OPTICAL_COBALT, false)
	elif q_state == "completed":
		quest_btn.configure("quest", "2", "QUEST COMPLETE ★", "DONE", COHERENCE_JADE, true)
	elif q_state == "active":
		quest_btn.configure("quest", "2", "OPEN SCANNER", "ACTIVE", POISE_AMBER, false)
	else:
		quest_btn.configure("quest", "2", "FIELD SCAN QUEST", "ACCEPT", POISE_AMBER, false)

	# 3. Recruit for Raid
	var rec_btn := _choice_buttons[2] as ChoiceRibbonButton
	if _is_recruited:
		rec_btn.configure("recruit", "3", "RAID ALLY READY ★", "READY", COHERENCE_JADE, true)
	else:
		rec_btn.configure("recruit", "3", "RECRUIT FOR RAID", "ALLY", COHERENCE_JADE, false)

	# 4. City Rumor
	var rum_btn := _choice_buttons[3] as ChoiceRibbonButton
	rum_btn.configure("rumor", "4", "CITY RUMOR", "LORE", accent, false)


func _refresh_status_chips() -> void:
	var chips: PackedStringArray = []
	if _raid_active:
		chips.append("▲ KAIJU")
	if _is_recruited:
		chips.append("★ ALLY")
	if bool(_current_npc_info.get("defeated", false)):
		chips.append("⚔ CLEARED")
	_status_lbl.text = " · ".join(chips)
	if _raid_active:
		_status_lbl.add_theme_color_override("font_color", SHATTER_CRIMSON)
	elif _is_recruited:
		_status_lbl.add_theme_color_override("font_color", COHERENCE_JADE)
	else:
		_status_lbl.add_theme_color_override("font_color", POISE_AMBER)


func _refresh_footer_strip() -> void:
	if not _toast_text.is_empty():
		_footer_lbl.text = _toast_text
		_footer_lbl.add_theme_color_override("font_color", _toast_color)
		_footer_bar.color = Color(_toast_color.r, _toast_color.g, _toast_color.b, 0.16)
		return

	var qid: String = String(_current_quest_info.get("quest_id", _current_quest_info.get("id", "")))
	if qid.is_empty():
		_footer_lbl.text = "[1–4] CHOOSE  ·  [ESC] CLOSE"
		_footer_lbl.add_theme_color_override("font_color", UIKit.V4_INK_MUTED)
		_footer_bar.color = Color(UIKit.V4_INK_PRIMARY.r, UIKit.V4_INK_PRIMARY.g, UIKit.V4_INK_PRIMARY.b, 0.05)
		return

	var q_state: String = String(_current_quest_info.get("state", "available")).to_lower()
	var short_obj: String = String(_current_quest_info.get("short_objective", _current_quest_info.get("title", "Field Scan Quest"))).strip_edges()
	var clean_obj: String = short_obj
	if clean_obj.length() > 38:
		var or_idx: int = clean_obj.find(" or ")
		if or_idx >= 12 and or_idx <= 36:
			clean_obj = clean_obj.left(or_idx)
		else:
			clean_obj = clean_obj.left(36).strip_edges()
	var xp_val: int = int(_current_quest_info.get("reward_xp", 100))
	if q_state == "completed":
		var cos_lbl: String = String(_current_quest_info.get("reward_cosmetic_label", "Cosmetic Unlocked"))
		_footer_lbl.text = "★ COMPLETE · +%d XP · %s" % [xp_val, cos_lbl.to_upper()]
		_footer_lbl.add_theme_color_override("font_color", COHERENCE_JADE)
		_footer_bar.color = Color(COHERENCE_JADE.r, COHERENCE_JADE.g, COHERENCE_JADE.b, 0.14)
	elif q_state == "active":
		_footer_lbl.text = "ACTIVE  ·  %s  (+%d XP)" % [clean_obj, xp_val]
		_footer_lbl.add_theme_color_override("font_color", POISE_AMBER)
		_footer_bar.color = Color(POISE_AMBER.r, POISE_AMBER.g, POISE_AMBER.b, 0.14)
	else:
		_footer_lbl.text = "QUEST  ·  %s  (+%d XP)" % [clean_obj, xp_val]
		_footer_lbl.add_theme_color_override("font_color", Color(PAPER_PARCHMENT.r, PAPER_PARCHMENT.g, PAPER_PARCHMENT.b, 0.90))
		_footer_bar.color = Color(SIGNAL_TERRACOTTA.r, SIGNAL_TERRACOTTA.g, SIGNAL_TERRACOTTA.b, 0.12)


func _show_footer_toast(msg: String, col: Color) -> void:
	_toast_text = msg
	_toast_color = col
	_toast_timer = 3.2
	_refresh_footer_strip()


func _pick_opening_dialogue_line(defeated: bool) -> String:
	if _raid_active:
		return String(_current_profile.get("greeting_raid_alert", "Kaiju Anomaly detected! Rally your squad and shatter its weakpoints!"))
	var q_state: String = String(_current_quest_info.get("state", "")).to_lower()
	if q_state == "active":
		return String(_current_profile.get("greeting_quest_active", "Your Field Scan Quest is active — scan a matching object!"))
	if q_state == "completed":
		return String(_current_profile.get("greeting_quest_done", "Thank you for completing my field commission!"))
	if _is_recruited:
		return String(_current_profile.get("greeting_recruited", "We're standing by for your next Kaiju Raid!"))
	if defeated:
		return String(_current_profile.get("greeting_rematch", "Ready for a rematch?"))
	return String(_current_profile.get("greeting_first", "Welcome, Scout! Care for a squad spar or field commission?"))


func _move_keyboard_focus(delta_idx: int) -> void:
	if _choice_buttons.is_empty():
		return
	var next_i: int = posmod(_focused_choice_idx + delta_idx, _choice_buttons.size())
	_set_keyboard_focus(next_i)


func _set_keyboard_focus(idx: int) -> void:
	_focused_choice_idx = clampi(idx, 0, maxi(0, _choice_buttons.size() - 1))
	for i in range(_choice_buttons.size()):
		var btn := _choice_buttons[i] as ChoiceRibbonButton
		btn.set_keyboard_focused(i == _focused_choice_idx)


func _resolve_npc_profile(npc_id: String, npc_info: Dictionary) -> Dictionary:
	if PersonaCatalog.has_dialogue_profile(npc_id):
		return PersonaCatalog.get_dialogue_profile(npc_id)
	var fallback_name: String = String(npc_info.get("trainer_name", npc_info.get("name", "Field Scout")))
	var fallback_sp_id: String = String(npc_info.get("species_id", "species_kilnmug"))
	var fallback_sp_name: String = String(npc_info.get("species_name", "Kilnmug"))
	return {
		"name": fallback_name,
		"role": "DISTRICT FIELD TRAINER",
		"city_id": String(npc_info.get("city_id", "nyc_manhattan_lower")),
		"district_tag": "LOCAL TRAINER",
		"species_id": fallback_sp_id,
		"species_name": fallback_sp_name,
		"species_material": "ceramic_mineral",
		"accent": SIGNAL_TERRACOTTA,
		"skin": Color("#D8B79C"),
		"skin_shadow": Color("#BC9477"),
		"hair": Color("#24201E"),
		"hair_hi": Color("#4A423E"),
		"hair_style": "two_block",
		"coat": Color("#2E4A62"),
		"coat_lapel": Color("#1C2F40"),
		"scarf": Color("#E6DCCB"),
		"eyewear": "none",
		"accessory": "leica_strap",
		"expression": "confident",
		"greeting_first": "%s and %s are on patrol! Ready for a quick squad duel or field scan?" % [fallback_name, fallback_sp_name],
		"greeting_rematch": "Always up for another squad round whenever you are!",
		"greeting_quest_active": "Keep scanning everyday objects to finish your active field commission.",
		"greeting_quest_done": "Brilliant field data — your specimen catalog is growing fast!",
		"greeting_recruited": "%s and I are locked in for your next Kaiju Raid." % fallback_sp_name,
		"greeting_raid_alert": "Kaiju Anomaly on radar! Focus fire on its exposed weakpoints!",
		"quest_accept_line": "Commission active — scan a matching everyday object with your optical viewfinder.",
		"recruit_line": "Locked in! %s and I will rally onto the plaza when the Kaiju arrives!" % fallback_sp_name,
		"rumors": [
			"Everyday objects become distinct Scanmon with authentic material chemistry — try mugs, headphones, watches, and prisms.",
			"Combine elemental channels with city street props to trigger Steam Quench, Electric Arc Chains, and Resonant Pulses.",
		],
	}
