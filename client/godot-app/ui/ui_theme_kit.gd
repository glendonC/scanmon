class_name ScanmonUIKit
extends RefCounted
## Scanmon Game-Native Design System, Tonal Color Theory & Bestiary Kit (Godot 4.7.2).
##
## Grounds the 4-screen interactive experience in:
##  1. Harmonious monochromatic/analogous Material-Family Tonal Color Theory:
##     Every `dominant_material` defines a sunlit 3D stage gradient AND a matching
##     harmonious light-mode tonal inspector palette (zero clashing stark-white SaaS panels!)
##  2. Bundled SIL OFL 1.1 Geist & Geist Mono variable fonts loaded directly via
##     FontFile.data (works cleanly on fresh headless checkouts & iOS .pck exports!)
##  3. QOVES thin, clean two-tone inline titles (Geist 300, value shift within tonal family)
##  4. Custom vector iconography for the 6 Physical Reaction Channels (Kinetic, Electric,
##     Thermal, Fluid, Acoustic, Optical) & Material Order crests
##  5. Additive loader for Claude Opus 5.5 `species_enrichments_v1.json` with rich fallbacks

const GEIST_VAR_PATH: String = "res://assets/fonts/Geist-Variable.ttf"
const GEIST_MONO_PATH: String = "res://assets/fonts/GeistMono-Variable.ttf"
const ENRICHMENTS_PATH: String = "res://assets/fixtures/species_enrichments_v1.json"
const DISCOVERED_SPECIES_PATH: String = "res://assets/fixtures/discovered_species_v1.json"
const WAVE5_SPECIES_PATH: String = "res://assets/fixtures/wave5_discovered_species.json"
const WAVE6_SPECIES_PATH: String = "res://assets/fixtures/wave6_discovered_species.json"

# --- Core Neutral Surfaces & Ink Hierarchy (preserved for compatibility & neutral chrome) ---
const PAPER_BG: Color = Color("#FAF8F5")
const PAPER_ELEVATED: Color = Color("#FFFFFF")
const PAPER_INSET: Color = Color("#F2EFEA")
const PAPER_FROSTED: Color = Color(0.980, 0.973, 0.961, 0.93)
const HAIRLINE: Color = Color("#E4E1DA")
const HAIRLINE_SOFT: Color = Color("#ECEAE4")

const INK_PRIMARY: Color = Color("#182026")
const INK_SECONDARY: Color = Color("#4B5964")
const INK_MUTED: Color = Color("#8A9BA5")      # QOVES cool mineral muted tone
const INK_TERTIARY: Color = Color("#A8B4BC")

const PILL_DARK: Color = Color("#1A222E")
const PILL_DARK_HOVER: Color = Color("#283345")
const OPTICAL_BG: Color = Color("#06080C")
const OPTICAL_SURFACE: Color = Color("#0D1119")

# --- Game-Native Translucent Dark-Slate HUD Chrome (for sunlit NYC readability) ---
const HUD_GLASS_BG: Color = Color(0.068, 0.088, 0.125, 0.80)
const HUD_GLASS_ELEVATED: Color = Color(0.095, 0.122, 0.172, 0.88)
const HUD_GLASS_BORDER: Color = Color(1.0, 1.0, 1.0, 0.16)
const HUD_GLASS_BORDER_BRIGHT: Color = Color(1.0, 1.0, 1.0, 0.30)

const WHITE_PRIMARY: Color = Color("#FFFFFF")
const WHITE_MUTED: Color = Color(1.0, 1.0, 1.0, 0.72)
const WHITE_HAIRLINE: Color = Color(1.0, 1.0, 1.0, 0.28)

# --- UI Design System v2 ("Leica Optical Editorial-Kinetic") Canonical Tokens ---
const PAPER_PARCHMENT: Color = Color("#F6F3EC")
const INK_OBSIDIAN: Color = Color(0.063, 0.078, 0.106, 0.86)
const INK_CHARCOAL: Color = Color(0.110, 0.133, 0.176, 0.80)
const HAIRLINE_IVORY: Color = Color(0.953, 0.937, 0.902, 0.42)
const SIGNAL_TERRACOTTA: Color = Color("#D95232")
const OPTICAL_COBALT: Color = Color("#2E6BE6")
const COHERENCE_JADE: Color = Color("#32C88E")
const POISE_AMBER: Color = Color("#F2B138")
const SHATTER_CRIMSON: Color = Color("#E62E4D")

# --- UI Design System v3 ("Field Instrument" Unified Dark Chassis + Lit 3D World) ---
const V3_OBSIDIAN: Color = Color("#0D1016")
const V3_SURFACE: Color = Color("#1A202B")
const V3_SURFACE_HI: Color = Color("#242C3A")
const V3_GLASS: Color = Color(0.071, 0.086, 0.118, 0.84)
const V3_GLASS_HI: Color = Color(0.102, 0.125, 0.169, 0.92)
const V3_IVORY: Color = Color("#F5F3EE")
const V3_IVORY_SOFT: Color = Color("#C7C5BE")
const V3_IVORY_DIM: Color = Color(0.961, 0.953, 0.933, 0.72)
const V3_MUTED: Color = Color("#898E9B")
const V3_HAIRLINE: Color = Color(0.961, 0.953, 0.933, 0.14)
const V3_HAIRLINE_HI: Color = Color(0.961, 0.953, 0.933, 0.30)
const V3_EMBER: Color = Color("#E85D35")
const V3_GOLD: Color = Color("#E6A832")
const V3_MINT: Color = Color("#3CC88C")
const V3_COBALT: Color = Color("#4B83E8")

# --- UI Design System v6 ("Director Swiss-Architectural": Destiny 2 + Mirror's Edge Catalyst) ---
# ONE strict sharp architectural corner radius scale across every non-radial container: 2 / 2 / 4 px.
const V4_RADIUS_SM: int = 2
const V4_RADIUS_MD: int = 2
const V4_RADIUS_LG: int = 4

const V4_SPACE_XS: int = 4
const V4_SPACE_SM: int = 8
const V4_SPACE_MD: int = 12
const V4_SPACE_LG: int = 16
const V4_SPACE_XL: int = 24

const V4_BG_DEEP: Color = Color(0.039, 0.051, 0.071, 0.94)
const V4_BG_SOLID: Color = Color("#0A0D12")
const V4_GLASS: Color = Color(0.043, 0.055, 0.078, 0.90)
const V4_GLASS_SUBTLE: Color = Color(0.055, 0.071, 0.102, 0.76)
const V4_SURFACE: Color = Color("#171D29")
const V4_SURFACE_HI: Color = Color("#21293A")
const V4_INK_PRIMARY: Color = Color("#F4F2EC")
const V4_INK_SECONDARY: Color = Color("#B4BDCB")
const V4_INK_MUTED: Color = Color("#737D8E")
const V4_HAIRLINE: Color = Color(0.957, 0.949, 0.925, 0.12)
const V4_HAIRLINE_HI: Color = Color(0.957, 0.949, 0.925, 0.36)
const V4_ACCENT: Color = Color("#E04E2E")
const V4_SEM_GOOD: Color = Color("#39D99B")
const V4_SEM_WARN: Color = Color("#F2B138")
const V4_SEM_DANGER: Color = Color("#E84848")

# v5/v6 Tactical Faction, Mode Taxonomy & Scroll Mask Tokens
const V5_ALLY_JADE: Color = Color("#39D99B")
const V5_ALLY_IVORY: Color = Color("#F4F2EC")
const V5_ENEMY_CORAL: Color = Color("#E84848")
const V5_WILD_AMBER: Color = Color("#F2B138")
const V6_MODE_CITY: Color = Color("#3CC8F0")
const V6_MODE_COURT: Color = Color("#F2B138")
const V6_MODE_RAID: Color = Color("#E84848")
const V6_MODE_PVP: Color = Color("#6384FF")
const V6_MODE_QUEST: Color = Color("#39D99B")
const V5_SCROLL_FADE_PX: float = 30.0
const V5_GRID_UNIT: int = 4

# --- Cached Variable Fonts & Bestiary Enrichments ---
static var _fonts_ready: bool = false
static var _base_geist: FontFile = null
static var _base_mono: FontFile = null
static var _font_display_light: FontVariation = null
static var _font_light: FontVariation = null
static var _font_regular: FontVariation = null
static var _font_medium: FontVariation = null
static var _font_mono: FontVariation = null
static var _font_mono_med: FontVariation = null

static var _enrichments_loaded: bool = false
static var _enrichments_by_species: Dictionary = {}


static func ensure_fonts() -> bool:
	if _fonts_ready and _base_geist != null and _base_mono != null:
		return true

	var geist_bytes := FileAccess.get_file_as_bytes(GEIST_VAR_PATH)
	var mono_bytes := FileAccess.get_file_as_bytes(GEIST_MONO_PATH)
	if geist_bytes.is_empty() or mono_bytes.is_empty():
		push_error("ScanmonUIKit: Missing bundled Geist variable font files in res://assets/fonts/")
		return false

	_base_geist = FontFile.new()
	_base_geist.data = geist_bytes
	_base_geist.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	_base_geist.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO

	_base_mono = FontFile.new()
	_base_mono.data = mono_bytes
	_base_mono.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	_base_mono.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO

	var ts := TextServerManager.get_primary_interface()
	var tag_wght: int = ts.name_to_tag("wght") if ts != null else 2003265652
	var tag_tnum: int = ts.name_to_tag("tnum") if ts != null else 1953396077

	_font_display_light = FontVariation.new()
	_font_display_light.base_font = _base_geist
	_font_display_light.variation_opentype = {tag_wght: 300}
	_font_display_light.spacing_glyph = -1

	_font_light = FontVariation.new()
	_font_light.base_font = _base_geist
	_font_light.variation_opentype = {tag_wght: 300}

	_font_regular = FontVariation.new()
	_font_regular.base_font = _base_geist
	_font_regular.variation_opentype = {tag_wght: 400}

	_font_medium = FontVariation.new()
	_font_medium.base_font = _base_geist
	_font_medium.variation_opentype = {tag_wght: 500}
	_font_medium.spacing_glyph = 1

	_font_mono = FontVariation.new()
	_font_mono.base_font = _base_mono
	_font_mono.variation_opentype = {tag_wght: 400}
	_font_mono.opentype_features = {tag_tnum: 1}
	_font_mono.spacing_glyph = 1

	_font_mono_med = FontVariation.new()
	_font_mono_med.base_font = _base_mono
	_font_mono_med.variation_opentype = {tag_wght: 500}
	_font_mono_med.opentype_features = {tag_tnum: 1}
	_font_mono_med.spacing_glyph = 1

	_fonts_ready = true
	return true


static func font_display_light() -> Font:
	ensure_fonts()
	return _font_display_light


static func font_light() -> Font:
	ensure_fonts()
	return _font_light


static func font_regular() -> Font:
	ensure_fonts()
	return _font_regular


static func font_medium() -> Font:
	ensure_fonts()
	return _font_medium


static func font_mono() -> Font:
	ensure_fonts()
	return _font_mono


static func font_mono_med() -> Font:
	ensure_fonts()
	return _font_mono_med


static func get_material_palette(dominant_material: String) -> Dictionary:
	match dominant_material:
		"ceramic_mineral":
			return {
				"id": "ceramic_mineral",
				"stage_top": Color("#DE7A56"),
				"stage_bot": Color("#C25E3C"),
				"field": Color("#DE7A56"),
				"accent": Color("#C85631"),
				"drawer_bg": Color("#F5E2D7"),
				"drawer_elevated": Color("#FBEFE8"),
				"drawer_inset": Color("#ECD0C0"),
				"hairline": Color("#D8B09B"),
				"ink_primary": Color("#2A150D"),
				"ink_secondary": Color("#5C3424"),
				"ink_muted": Color("#83523E"),
				"hover": Color("#FAD7C8"),
				"deep_ink": Color("#2A150D"),
				"soft_bg": Color("#FBEFE8"),
				"label": "CERAMIC MINERAL",
				"short_family": "kiln stoneware",
				"glyph_kind": "diamond",
				"crest_kind": "vessel",
				"evolutions": [
					{
						"name": "Kiln-Annealed",
						"tag": "PROCESS · THERMAL",
						"requirement": "Trigger 5 Steam Quench reactions in Washington Square",
						"effect": "Vitrified glaze shell increases Poise stability +18% and adds ember trail.",
					},
					{
						"name": "Kintsugi-Tempered",
						"tag": "PROCESS · MINERAL",
						"requirement": "Endure 3 Brittle Shatter shockwaves without breaking coherence",
						"effect": "Gold-mineral lacquer seams convert poise recovery into a kinetic burst.",
					},
				],
			}
		"metal_alloy":
			return {
				"id": "metal_alloy",
				"stage_top": Color("#3973E6"),
				"stage_bot": Color("#2456BD"),
				"field": Color("#3973E6"),
				"accent": Color("#2663DF"),
				"drawer_bg": Color("#DEEAFB"),
				"drawer_elevated": Color("#ECF3FE"),
				"drawer_inset": Color("#CCDEF8"),
				"hairline": Color("#ACC7F0"),
				"ink_primary": Color("#0E1D3D"),
				"ink_secondary": Color("#274173"),
				"ink_muted": Color("#4B6896"),
				"hover": Color("#C9DFFF"),
				"deep_ink": Color("#0E1D3D"),
				"soft_bg": Color("#ECF3FE"),
				"label": "METAL ALLOY",
				"short_family": "conductive spring steel",
				"glyph_kind": "hex",
				"crest_kind": "coil",
				"evolutions": [
					{
						"name": "Cold-Tempered",
						"tag": "PROCESS · INDUCTIVE",
						"requirement": "Chain Electric Arc across 3 cast-iron lamps in one pulse",
						"effect": "Helical coil stores overcharge, extending Electric Arc hop reach +22%.",
					},
					{
						"name": "Patina-Shielded",
						"tag": "PROCESS · OXIDE",
						"requirement": "Absorb 4 conductive puddle discharges while dashing",
						"effect": "Verdigris copper-oxide lattice dampens incoming kinetic knockback.",
					},
				],
			}
		"organic_fibrous":
			return {
				"id": "organic_fibrous",
				"stage_top": Color("#2F9873"),
				"stage_bot": Color("#1F7858"),
				"field": Color("#2F9873"),
				"accent": Color("#1E8661"),
				"drawer_bg": Color("#DEF1E8"),
				"drawer_elevated": Color("#ECF8F2"),
				"drawer_inset": Color("#CAE5D8"),
				"hairline": Color("#A7D3BE"),
				"ink_primary": Color("#0D2B20"),
				"ink_secondary": Color("#23503F"),
				"ink_muted": Color("#467361"),
				"hover": Color("#C3F1DD"),
				"deep_ink": Color("#0D2B20"),
				"soft_bg": Color("#ECF8F2"),
				"label": "ORGANIC FIBROUS",
				"short_family": "woven plush bolster",
				"glyph_kind": "circle",
				"crest_kind": "loom",
				"evolutions": [
					{
						"name": "Loom-Reinforced",
						"tag": "PROCESS · ACOUSTIC",
						"requirement": "Dampen 5 resonant strikes with Cushion Pad",
						"effect": "High-density cross-stitch absorbs shock energy for +20% recovery.",
					},
					{
						"name": "Dew-Saturated",
						"tag": "PROCESS · CAPILLARY",
						"requirement": "Soak into 3 hydrant puddles and discharge Muffle Bounce",
						"effect": "Retains capillary water payload to spray wet zones on every bound.",
					},
				],
			}
		"glass_crystalline":
			return {
				"id": "glass_crystalline",
				"stage_top": Color("#6476EB"),
				"stage_bot": Color("#4859CE"),
				"field": Color("#6476EB"),
				"accent": Color("#4D5FE0"),
				"drawer_bg": Color("#E5E8FC"),
				"drawer_elevated": Color("#F0F2FE"),
				"drawer_inset": Color("#D4D9FA"),
				"hairline": Color("#B8C0F3"),
				"ink_primary": Color("#161B44"),
				"ink_secondary": Color("#323B73"),
				"ink_muted": Color("#576097"),
				"hover": Color("#D9E0FF"),
				"deep_ink": Color("#161B44"),
				"soft_bg": Color("#F0F2FE"),
				"label": "GLASS CRYSTALLINE",
				"short_family": "refractive optical prism",
				"glyph_kind": "triangle",
				"crest_kind": "prism",
				"evolutions": [
					{
						"name": "Facet-Cleaved",
						"tag": "PROCESS · OPTICAL",
						"requirement": "Refract 4 sunlit strikes across park plaza surfaces",
						"effect": "Splits primary optical impulse into dual prismatic refractions.",
					},
					{
						"name": "Resonant-Tuned",
						"tag": "PROCESS · HARMONIC",
						"requirement": "Ring Washington Square bronze sculptures 3 times",
						"effect": "Amplifies harmonic acoustic wave radius across open stone plazas.",
					},
				],
			}
		_:
			return {
				"id": "composite_hybrid",
				"stage_top": Color("#D79832"),
				"stage_bot": Color("#B67B1D"),
				"field": Color("#D79832"),
				"accent": Color("#B87816"),
				"drawer_bg": Color("#F7E9CE"),
				"drawer_elevated": Color("#FCF3E1"),
				"drawer_inset": Color("#EBD6AF"),
				"hairline": Color("#D8BC88"),
				"ink_primary": Color("#301F07"),
				"ink_secondary": Color("#573D18"),
				"ink_muted": Color("#7D5D2E"),
				"hover": Color("#FCEAB9"),
				"deep_ink": Color("#301F07"),
				"soft_bg": Color("#FCF3E1"),
				"label": "POLYMER HYBRID",
				"short_family": "elastomer composite",
				"glyph_kind": "diamond",
				"crest_kind": "vessel",
				"evolutions": [
					{
						"name": "Vulcanized",
						"tag": "PROCESS · ELASTIC",
						"requirement": "Chain 5 dash impacts against urban street furniture",
						"effect": "High-rebound elastomer core boosts dash exit velocity +25%.",
					},
					{
						"name": "Cross-Linked",
						"tag": "PROCESS · MEMORY",
						"requirement": "Recover from stagger 3 times in active sparring",
						"effect": "Polymer stress memory restores 15% coherence upon poise reset.",
					},
				],
			}


static func get_channel_color(channel: String) -> Color:
	match channel:
		"Kinetic":
			return Color("#C65A34")
		"Electric":
			return Color("#2663DF")
		"Thermal":
			return Color("#DB521F")
		"Fluid":
			return Color("#1985B5")
		"Acoustic":
			return Color("#B88116")
		"Optical":
			return Color("#5861E3")
		_:
			return Color("#5B6B76")


static func make_box(
	bg: Color,
	border: Color = Color(0, 0, 0, 0),
	border_w: int = 0,
	radius: int = 12,
	pad_h: int = 14,
	pad_v: int = 10,
	shadow_size: int = 0,
	shadow_col: Color = Color(0.09, 0.12, 0.15, 0.08)
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	if shadow_size > 0:
		sb.shadow_size = shadow_size
		sb.shadow_color = shadow_col
		sb.shadow_offset = Vector2(0.0, maxf(1.0, float(shadow_size) * 0.35))
	sb.anti_aliasing = true
	return sb


static func make_hairline(horizontal: bool = true, color: Color = HAIRLINE) -> ColorRect:
	var line := ColorRect.new()
	line.color = color
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if horizontal:
		line.custom_minimum_size = Vector2(0, 1)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		line.custom_minimum_size = Vector2(1, 0)
		line.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return line


static func make_two_tone_title(
	primary_text: String,
	muted_text: String,
	font_size: int = 30,
	on_dark: bool = false
) -> RichTextLabel:
	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rtl.add_theme_font_override("normal_font", font_display_light() if font_size >= 22 else font_light())
	rtl.add_theme_font_size_override("normal_font_size", font_size)
	rtl.add_theme_color_override("default_color", WHITE_PRIMARY if on_dark else INK_PRIMARY)
	set_two_tone_text(rtl, primary_text, muted_text, on_dark)
	return rtl


static func set_two_tone_text(
	rtl: RichTextLabel,
	primary_text: String,
	muted_text: String,
	on_dark: bool = false
) -> void:
	var c_prim: Color = WHITE_PRIMARY if on_dark else INK_PRIMARY
	var c_mute: Color = Color(1.0, 1.0, 1.0, 0.72) if on_dark else INK_MUTED
	set_two_tone_text_colored(rtl, primary_text, muted_text, c_prim, c_mute)


static func set_two_tone_text_colored(
	rtl: RichTextLabel,
	primary_text: String,
	muted_text: String,
	primary_col: Color,
	muted_col: Color
) -> void:
	var p_hex: String = "#" + primary_col.to_html(true)
	var m_hex: String = "#" + muted_col.to_html(true)
	if muted_text.is_empty():
		rtl.text = "[color=%s]%s[/color]" % [p_hex, primary_text]
	else:
		rtl.text = "[color=%s]%s[/color] [color=%s]%s[/color]" % [p_hex, primary_text, m_hex, muted_text]


static func make_mono_label(
	text_val: String,
	font_size: int = 11,
	color: Color = INK_MUTED,
	medium: bool = false
) -> Label:
	var lbl := Label.new()
	lbl.text = text_val
	lbl.add_theme_font_override("font", font_mono_med() if medium else font_mono())
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


static func make_body_label(
	text_val: String,
	font_size: int = 13,
	color: Color = INK_SECONDARY,
	weight: String = "regular"
) -> Label:
	var lbl := Label.new()
	lbl.text = text_val
	match weight:
		"light":
			lbl.add_theme_font_override("font", font_light())
		"medium":
			lbl.add_theme_font_override("font", font_medium())
		_:
			lbl.add_theme_font_override("font", font_regular())
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


static func make_pill_tag(
	text_val: String,
	bg: Color,
	fg: Color,
	border: Color = Color(0, 0, 0, 0),
	font_size: int = 10
) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_theme_stylebox_override("panel", make_box(bg, border, 1 if border.a > 0.01 else 0, V4_RADIUS_SM, 8, 3))
	var lbl := make_mono_label(text_val, font_size, fg, true)
	pc.add_child(lbl)
	return pc


static func make_v4_panel(
	bg: Color = V4_GLASS,
	border: Color = V4_HAIRLINE,
	radius: int = V4_RADIUS_MD,
	pad_h: int = 12,
	pad_v: int = 8,
	shadow_size: int = 0
) -> StyleBoxFlat:
	return make_box(
		bg,
		border,
		1 if border.a > 0.01 else 0,
		radius,
		pad_h,
		pad_v,
		shadow_size,
		Color(0.01, 0.02, 0.04, 0.36)
	)


static func short_origin_descriptor(bp: Dictionary) -> String:
	var orig_arch: String = String(bp.get("origin_archetype", "")).strip_edges()
	if not orig_arch.is_empty():
		var cleaned := orig_arch.replace("_", " ").strip_edges()
		if String(bp.get("encounter_mode", "")) == "MATERIAL_FORM_VARIANT":
			var mat_s: String = String(bp.get("taxonomy", {}).get("dominant_material", ""))
			if mat_s == "metal_alloy":
				return "steel " + cleaned.replace("coffee ", "")
		return cleaned
	var card: Dictionary = bp.get("origin_swatch_card", {})
	var raw: String = String(card.get("generic_origin_label", "")).strip_edges()
	if raw.is_empty():
		var tax: Dictionary = bp.get("taxonomy", {})
		return get_material_palette(String(tax.get("dominant_material", ""))).get("short_family", "living specimen")
	var words := raw.split(" ", false)
	if words.size() <= 2:
		return raw
	# Avoid returning truncated trailing prepositions like "and o" / "with b"
	var stop_words := ["and", "with", "of", "in", "on", "to", "for", "by", "a", "an", "the"]
	var filtered: PackedStringArray = []
	for w in words:
		var lw := w.to_lower()
		if lw.length() <= 1 or stop_words.has(lw):
			continue
		filtered.append(w)
	if filtered.size() >= 2:
		return "%s %s" % [filtered[filtered.size() - 2], filtered[filtered.size() - 1]]
	return "%s %s" % [words[0], words[1]]


static func extract_four_swatches(bp: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var card: Dictionary = bp.get("origin_swatch_card", {})
	var raw_hexes: Array = card.get("swatch_hex_colors", [])
	for hx in raw_hexes:
		if out.size() < 4:
			out.append(String(hx).to_upper())
	var u: Dictionary = bp.get("shader_uniforms", {})
	if out.size() < 4:
		var sec: Array = u.get("albedo_secondary_rgb", [0.85, 0.80, 0.72])
		var prim: Array = u.get("albedo_primary_rgb", [0.75, 0.45, 0.35])
		var c1 := Color(float(prim[0]), float(prim[1]), float(prim[2]))
		var c2 := Color(float(sec[0]), float(sec[1]), float(sec[2]))
		var rim_blend := c1.lerp(c2, 0.62).lightened(0.14)
		out.append("#" + rim_blend.to_html(false).to_upper())
	while out.size() < 4:
		out.append("#D8CFC2")
	return out


static func extract_accent_colors(bp: Dictionary) -> Array[Color]:
	var hexes := extract_four_swatches(bp)
	return [Color(hexes[0]), Color(hexes[1])]


static func humanize_slug(slug: String) -> String:
	var cleaned := slug.strip_edges()
	var colon_idx := cleaned.find(":")
	if colon_idx >= 0:
		cleaned = cleaned.substr(colon_idx + 1)
	for prefix in ["passive_", "order_", "crest_", "shell_", "tail_", "eyes_", "species_", "abl_", "face_", "kit_"]:
		if cleaned.to_lower().begins_with(prefix):
			cleaned = cleaned.substr(prefix.length())
	var parts := cleaned.split("_", false)
	var out: PackedStringArray = []
	for p in parts:
		if not p.is_empty():
			out.append(p.capitalize())
	return " ".join(out)


static func get_clean_anatomy_callout(species_id: String, bp: Dictionary, slot_key: String) -> Dictionary:
	## Returns clean, human-readable `{title, sub}` for Studio 3D Anatomy callouts -
	## strictly zero leaked internal slugs (`SHELL:KILNMUG CREST`) or dev floats (`RATIO 0.85`).
	var sid := species_id.strip_edges().to_lower()
	if not sid.is_empty() and not sid.begins_with("species_"):
		sid = "species_" + sid
	var enrich: Dictionary = get_species_enrichment(sid, bp)
	var mapping: Dictionary = enrich.get("object_to_anatomy_mapping", {})
	var morph: Dictionary = bp.get("morphology", {})
	var mod: Dictionary = morph.get("modular_parts", {})
	var face_arch: String = String(morph.get("face_archetype", "")).strip_edges().to_lower()
	var limb_kit: String = String(morph.get("limb_kit", "")).strip_edges().to_lower()

	match slot_key:
		"crest":
			var raw_c := String(mapping.get("head_crest", "")).strip_edges()
			if raw_c.is_empty() or raw_c.contains(":"):
				raw_c = humanize_slug(String(mod.get("head_crest", "sculpted_crown")))
			return {"title": "CREST", "sub": _trim_callout_phrase(raw_c, 32)}
		"eyes":
			var eye_map := {
				"carved_ceramic_eyes": "Kiln-carved expressive eyes",
				"aperture_lens_iris": "Optical shutter iris eyes",
				"led_pixel_visor": "Luminous LED matrix visor",
				"glowing_slot_eyes": "Radiant chassis slot eyes",
				"acoustic_fhole_eyes": "Resonant F-hole eyes",
				"watch_dial_eyes": "Chronograph dial eyes",
				"button_stitch_eyes": "Hand-stitched button eyes",
				"sticker_decal_eyes": "Enamel emblem eyes",
			}
			var eye_desc: String = String(eye_map.get(face_arch, ""))
			if eye_desc.is_empty():
				var es := humanize_slug(String(mod.get("eye_style", "expressive_eyes")))
				eye_desc = es if not es.is_empty() else "Expressive optical eyes"
			return {"title": "EYES", "sub": _trim_callout_phrase(eye_desc, 32)}
		"body":
			var raw_b := String(mapping.get("torso_shell", "")).strip_edges()
			if raw_b.is_empty() or raw_b.contains(":"):
				raw_b = String(mapping.get("source_object_archetype", "Sculpted object vessel"))
			return {"title": "BODY", "sub": _trim_callout_phrase(raw_b, 32)}
		"handle":
			var raw_h := String(mapping.get("tail_appendage", "")).strip_edges()
			if raw_h.is_empty() or raw_h.contains(":"):
				raw_h = "Curved ceramic loop handle" if sid.contains("kilnmug") else "Sculpted counterweight form"
			var title_h := "HANDLE" if (raw_h.to_lower().contains("handle") or sid in ["species_kilnmug", "species_percolark", "species_brothknell"]) else "SIDE FORM"
			return {"title": title_h, "sub": _trim_callout_phrase(raw_h, 32)}
		"orbit":
			var raw_o := String(mapping.get("tail_appendage", "")).strip_edges()
			if raw_o.is_empty():
				raw_o = "Floating resonant orbit ring"
			return {"title": "ORBIT", "sub": _trim_callout_phrase(raw_o, 32)}
		"tail":
			var raw_t := String(mapping.get("tail_appendage", "")).strip_edges()
			if raw_t.is_empty() or raw_t.contains(":"):
				raw_t = humanize_slug(String(mod.get("tail_tip", "balanced_tail")))
			return {"title": "TAIL", "sub": _trim_callout_phrase(raw_t, 32)}
		_:
			var raw_l := String(mapping.get("limbs_locomotion", "")).strip_edges()
			if raw_l.is_empty() or raw_l.contains(":"):
				var limb_map := {
					"ceramic_pot_feet": "Glazed stoneware pot feet",
					"wheel_truck_legs": "Rolling alloy skate trucks",
					"braided_cord_limbs": "Flex braided cable limbs",
					"floating_orbit_parts": "Hovering magnetic poise",
					"stubby_mechanical_feet": "Compact articulated footings",
				}
				raw_l = String(limb_map.get(limb_kit, "Balanced agile footings"))
			return {"title": "FEET", "sub": _trim_callout_phrase(raw_l, 32)}


static func _trim_callout_phrase(text: String, max_chars: int = 34) -> String:
	var s := text.strip_edges()
	if s.ends_with("."):
		s = s.substr(0, s.length() - 1).strip_edges()
	for sep in [" that ", " built for ", " acting as ", " absorbing ", " flexing ", " refracting ", " tuning ", " loops ", " splits ", " which ", " while ", " with "]:
		var idx := s.to_lower().find(sep)
		if idx >= 12:
			s = s.substr(0, idx).strip_edges()
			break
	for lead in ["The ", "A ", "An "]:
		if s.begins_with(lead) and s.length() > 14:
			s = s.substr(lead.length()).strip_edges()
			if s.length() > 0:
				s = s.left(1).to_upper() + s.substr(1)
			break
	if s.length() > max_chars:
		var comma_i := s.find(",")
		if comma_i >= 14 and comma_i <= max_chars:
			s = s.substr(0, comma_i).strip_edges()
	if s.length() > max_chars:
		var cut := s.substr(0, max_chars)
		var sp := cut.rfind(" ")
		if sp >= 12:
			cut = cut.substr(0, sp)
		s = cut.strip_edges()
	for trail in [" loops", " splits into", " splits", " bends", " coils", " vents", " hums", " glows", " forms", " into"]:
		if s.to_lower().ends_with(trail):
			s = s.substr(0, s.length() - trail.length()).strip_edges()
	return s


static func load_species_enrichments() -> Dictionary:
	if _enrichments_loaded:
		return _enrichments_by_species
	_enrichments_loaded = true
	_enrichments_by_species.clear()

	if not FileAccess.file_exists(ENRICHMENTS_PATH):
		return _enrichments_by_species

	var raw := FileAccess.get_file_as_string(ENRICHMENTS_PATH)
	if raw.is_empty():
		return _enrichments_by_species
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) == TYPE_DICTIONARY:
		var d: Dictionary = parsed
		if d.has("enrichments"):
			var inner: Variant = d["enrichments"]
			if typeof(inner) == TYPE_DICTIONARY:
				for k in (inner as Dictionary).keys():
					_enrichments_by_species[String(k)] = inner[k]
			elif typeof(inner) == TYPE_ARRAY:
				for item in (inner as Array):
					if typeof(item) == TYPE_DICTIONARY and item.has("species_id"):
						_enrichments_by_species[String(item["species_id"])] = item
		else:
			for k in d.keys():
				if typeof(d[k]) == TYPE_DICTIONARY:
					_enrichments_by_species[String(k)] = d[k]
	elif typeof(parsed) == TYPE_ARRAY:
		for item in (parsed as Array):
			if typeof(item) == TYPE_DICTIONARY and item.has("species_id"):
				_enrichments_by_species[String(item["species_id"])] = item
	return _enrichments_by_species


static func get_species_enrichment(species_id: String, bp: Dictionary = {}) -> Dictionary:
	load_species_enrichments()
	if _enrichments_by_species.has(species_id):
		return _enrichments_by_species[species_id]

	# Rich deterministic Object-DNA fallbacks when species_enrichments_v1.json is absent or live-scanned
	match species_id:
		"species_kilnmug":
			return {
				"tagline": "Stoneware vessel awakened with kiln-fired thermal memory.",
				"field_notes": "Retains radiant heat inside its glazed stoneware hull, venting boiling scalds onto park hydrants to raise dense steam clouds.",
				"object_to_anatomy_mapping": {
					"source_object_archetype": "Glazed Terracotta Ceramic Mug",
					"torso_shell": "Flared stoneware vessel body with speckled kiln glaze",
					"head_crest": "Rolled rim-lip crown that channels escaping heat",
					"limbs_locomotion": "Sturdy terracotta footings built for springy hops",
					"tail_appendage": "Curved ceramic loop handle acting as counterweight",
					"material_contrast": "Glossy terracotta glaze against raw unglazed stoneware foot",
				},
				"ability_flavor": {
					"abl_kilnmug_rim_bash": "Slams its reinforced ceramic rim forward, cracking brittle stone planters and pressurizing street hydrants.",
					"abl_kilnmug_scald_splash": "Tips its hollow crest to spill superheated water across plaza stone, priming conductive wet zones.",
					"abl_kilnmug_handle_hop": "Coils off its stoneware loop handle into an arcing vault that slams down with kiln weight.",
					"abl_kilnmug_kiln_surge": "Superheats surrounding wet pavement into a roaring steam quench plume that shatters rival poise.",
				},
			}
		"species_voltcoil":
			return {
				"tagline": "Tension-wound spring alloy humming with inductive charge.",
				"field_notes": "Stores kinetic energy inside its copper-steel ribs, arcing lightning across wet pavement into Washington Square's cast-iron lampposts.",
				"object_to_anatomy_mapping": {
					"source_object_archetype": "Coiled Copper-Steel Tension Spring",
					"torso_shell": "Helical tension-coil spine flexing under stored torque",
					"head_crest": "Twin copper inductor prongs tuning stray voltage",
					"limbs_locomotion": "Four elastic steel struts built for explosive sprints",
					"tail_appendage": "Spark-gap prong tail discharging excess static arcs",
					"material_contrast": "Brushed copper-steel ribbing paired with cool anodized cyan luster",
				},
				"ability_flavor": {
					"abl_voltcoil_spark_snap": "Snaps a coiled forelimb forward with a crisp static bite that amplifies sharply on wet targets.",
					"abl_voltcoil_arc_lance": "Fires a high-velocity inductive bolt that leaps through hydrant puddles into cast-iron streetlamps.",
					"abl_voltcoil_spring_bound": "Compresses its helical torso and launches through fluid spray with a crackling landing impulse.",
					"abl_voltcoil_galvanic_discharge": "Unloads its full coil capacitance into a wide conductive field that overloads nearby metallic props.",
				},
			}
		"species_plushdamper":
			return {
				"tagline": "Quilted wool bolster engineered to swallow shockwaves.",
				"field_notes": "Dense woven fiber absorbs resonant impacts and hydrant spray alike, turning reckless rushes into cushioned rebounds.",
				"object_to_anatomy_mapping": {
					"source_object_archetype": "Knitted Wool Cushion Bolster",
					"torso_shell": "Quilted knit bolster chassis absorbing heavy poise shock",
					"head_crest": "Stitched yarn tuft fluffing up when bracing for impact",
					"limbs_locomotion": "Padded quad-step paws muffling footsteps on granite",
					"tail_appendage": "Pom-bob wool tail balancing wide low-friction bounces",
					"material_contrast": "Sage-woven knit texture bordered by warm cream whipstitch seams",
				},
				"ability_flavor": {
					"abl_plushdamper_felt_boop": "Delivers a springy cushioned shove that rebounds rivals cleanly across wet plaza tiles.",
					"abl_plushdamper_cushion_pad": "Spreads a low-friction woven baffle zone that deadens acoustic waves and deflects charges.",
					"abl_plushdamper_loft_pounce": "Tucks its stitched ears and bounds forward in a buoyant arc, bypassing optical glares.",
					"abl_plushdamper_muffle_bounce": "Inflates its dense bolster core and drops a shock-absorbing slam that splashes soaked areas.",
				},
			}
		"species_lumenfacet", "species_prismlens":
			return {
				"tagline": "Chamfered borosilicate prism bending sunlight into sharp arcs.",
				"field_notes": "Focuses midday Washington Square glare through crisp bevels, etching reflective caustic fields and chiming bronze sculptures.",
				"object_to_anatomy_mapping": {
					"source_object_archetype": "Faceted Borosilicate Glass Prism",
					"torso_shell": "Cleaved crystal chassis refracting ambient daylight",
					"head_crest": "Crown of optical bevels aligning focused light beams",
					"limbs_locomotion": "Agile crystalline legs gliding lightly over plaza stone",
					"tail_appendage": "Pendulum lens counterweight ringing with glass harmonics",
					"material_contrast": "Mirror-smooth quartz facets edged with iridescent violet dispersion",
				},
				"ability_flavor": {
					"abl_lumenfacet_glint_beam": "Clips a razor-focused beam from its brow bevels, stinging primed targets with concentrated heat.",
					"abl_lumenfacet_caustic_patch": "Projects a dazzling reflective caustic circle across granite that focuses thermal glare.",
					"abl_lumenfacet_mirror_slip": "Bends light around its silhouette to slip past kinetic strikes while firing a trailing shard.",
					"abl_lumenfacet_solar_lens": "Aligns all three prism facets to sweep a searing optical cone that superheats stone tiles.",
				},
			}
		_:
			var mod: Dictionary = bp.get("morphology", {}).get("modular_parts", {})
			var card: Dictionary = bp.get("origin_swatch_card", {})
			var ident: Dictionary = bp.get("personal_identity", {})
			return {
				"tagline": String(ident.get("origin_quirk", "Compiled from everyday physical material geometry.")),
				"field_notes": String(ident.get("origin_quirk", "Physically compiled specimen ready for Washington Square reactions.")),
				"object_to_anatomy_mapping": {
					"source_object_archetype": String(card.get("generic_origin_label", "Scanned Object")).capitalize(),
					"torso_shell": humanize_slug(String(mod.get("back_shell", "shell_chassis"))) + " core hull",
					"head_crest": humanize_slug(String(mod.get("head_crest", "crest_crown"))) + " crest",
					"limbs_locomotion": String(bp.get("taxonomy", {}).get("rig_archetype", "biped")).replace("_", " ").capitalize() + " stance",
					"tail_appendage": humanize_slug(String(mod.get("tail_tip", "tail_tip"))) + " tail",
					"material_contrast": "Extracted 4-swatch CIELAB surface finish",
				},
				"ability_flavor": {},
			}


static func compute_physical_axes(bp: Dictionary) -> Array[Dictionary]:
	var u: Dictionary = bp.get("shader_uniforms", {})
	var tax: Dictionary = bp.get("taxonomy", {})
	var stats: Dictionary = bp.get("combat_budget", {}).get("stats", {})
	var mat: String = String(tax.get("dominant_material", "ceramic_mineral"))
	var metallic: float = float(u.get("metallic", 0.05))
	var roughness: float = float(u.get("roughness", 0.45))
	var iridescence: float = float(u.get("iridescence_weight", 0.05))
	var sheen: float = float(u.get("sheen_weight", 0.05))
	var sss: float = float(u.get("sss_weight", 0.12))

	var rigidity: float = clampf(1.0 - sheen * 0.72 - sss * 0.25 + (0.25 if mat == "ceramic_mineral" else 0.0), 0.18, 0.96)
	var conduct: float = clampf(metallic * 0.88 + (0.14 if mat == "glass_crystalline" else 0.08), 0.08, 0.98)
	var thermal: float = clampf((0.88 if mat == "ceramic_mineral" else 0.42) + (1.0 - roughness) * 0.16, 0.16, 0.96)
	var elastic: float = clampf(sheen * 0.65 + float(stats.get("speed_rating", 65)) / 135.0, 0.20, 0.94)
	var acoustic: float = clampf((0.78 if mat == "organic_fibrous" else 0.56) + (1.0 - metallic) * 0.18, 0.24, 0.92)
	var optical: float = clampf(iridescence * 0.72 + (1.0 - roughness) * 0.42, 0.14, 0.96)
	var density: float = clampf(float(stats.get("poise_max", 70)) / 92.0, 0.28, 0.94)

	return [
		{"code": "RIG", "name": "Rigidity", "val": rigidity},
		{"code": "CND", "name": "Conductivity", "val": conduct},
		{"code": "THM", "name": "Thermal", "val": thermal},
		{"code": "ELS", "name": "Elasticity", "val": elastic},
		{"code": "ACO", "name": "Acoustic", "val": acoustic},
		{"code": "OPT", "name": "Optical", "val": optical},
		{"code": "DNS", "name": "Density", "val": density},
	]


static func compute_channel_affinities(bp: Dictionary) -> Array[Dictionary]:
	# Monster Hunter: World-inspired 6-channel Physical Property Affinity & NYC Reaction matrix
	var tax: Dictionary = bp.get("taxonomy", {})
	var u: Dictionary = bp.get("shader_uniforms", {})
	var abilities: Array = bp.get("abilities", [])
	var mat: String = String(tax.get("dominant_material", "ceramic_mineral"))

	var counts: Dictionary = {
		"Kinetic": 0,
		"Electric": 0,
		"Thermal": 0,
		"Fluid": 0,
		"Acoustic": 0,
		"Optical": 0,
	}
	for ab in abilities:
		var tags: Array = ab.get("channel_tags", [])
		for t in tags:
			var ts := String(t)
			if counts.has(ts):
				counts[ts] = int(counts[ts]) + 1
		var nodes: Array = ab.get("dag", {}).get("nodes", [])
		for nd in nodes:
			var nc := String(nd.get("channel", ""))
			if counts.has(nc) and not tags.has(nc):
				counts[nc] = int(counts[nc]) + 1

	var metallic: float = float(u.get("metallic", 0.05))
	var iridescence: float = float(u.get("iridescence_weight", 0.05))
	var sheen: float = float(u.get("sheen_weight", 0.05))

	var base_stars: Dictionary = {
		"Kinetic": 2,
		"Electric": 1,
		"Thermal": 1,
		"Fluid": 1,
		"Acoustic": 1,
		"Optical": 1,
	}
	match mat:
		"ceramic_mineral":
			base_stars = {"Kinetic": 3, "Electric": 1, "Thermal": 3, "Fluid": 2, "Acoustic": 2, "Optical": 1}
		"metal_alloy":
			base_stars = {"Kinetic": 2, "Electric": 3, "Thermal": 2, "Fluid": 1, "Acoustic": 2, "Optical": 2}
		"organic_fibrous":
			base_stars = {"Kinetic": 3, "Electric": 1, "Thermal": 1, "Fluid": 3, "Acoustic": 3, "Optical": 1}
		"glass_crystalline":
			base_stars = {"Kinetic": 1, "Electric": 1, "Thermal": 2, "Fluid": 1, "Acoustic": 2, "Optical": 3}

	# Boost stars based on actual compiled ability DAG presence & material reflectance
	if metallic > 0.70:
		base_stars["Electric"] = 3
	if iridescence > 0.65:
		base_stars["Optical"] = 3
	if sheen > 0.65:
		base_stars["Acoustic"] = 3
	for ch in counts.keys():
		var c_n: int = int(counts[ch])
		if c_n >= 2:
			base_stars[ch] = 3
		elif c_n == 1:
			base_stars[ch] = maxi(int(base_stars[ch]), 2)

	return [
		{"channel": "Kinetic", "short": "KINETIC", "stars": clampi(int(base_stars["Kinetic"]), 1, 3), "cue": "RUPTURE"},
		{"channel": "Electric", "short": "ELECTRIC", "stars": clampi(int(base_stars["Electric"]), 1, 3), "cue": "WET ARC"},
		{"channel": "Thermal", "short": "THERMAL", "stars": clampi(int(base_stars["Thermal"]), 1, 3), "cue": "STEAM"},
		{"channel": "Fluid", "short": "FLUID", "stars": clampi(int(base_stars["Fluid"]), 1, 3), "cue": "SOAK ZONE"},
		{"channel": "Acoustic", "short": "ACOUSTIC", "stars": clampi(int(base_stars["Acoustic"]), 1, 3), "cue": "RESONATE"},
		{"channel": "Optical", "short": "OPTICAL", "stars": clampi(int(base_stars["Optical"]), 1, 3), "cue": "REFRACT"},
	]


static func describe_ability_world_reactions(ab: Dictionary) -> String:
	var tags: Array = ab.get("channel_tags", [])
	var nodes: Array = ab.get("dag", {}).get("nodes", [])
	var surface_tags: PackedStringArray = []
	for nd in nodes:
		var st: Variant = nd.get("surface_tag", null)
		if st != null and not String(st).is_empty():
			surface_tags.append(String(st).to_upper())

	if tags.has("Electric"):
		return "CHAINS THROUGH WET PUDDLES -> CHARGES CAST-IRON LAMPS & STAGGERS RIVALS"
	if tags.has("Thermal") and tags.has("Fluid"):
		return "SUPERHEATS WET ZONES -> STEAM QUENCH PLUME & BRITTLE THERMAL SHOCK"
	if tags.has("Optical") and tags.has("Thermal"):
		return "FOCUSES PLAZA GLARE -> REFLECTIVE CAUSTIC PATCH & THERMAL SCORCH"
	if tags.has("Optical"):
		return "REFRACTS DAYLIGHT BEAMS -> PRISMATIC GLARE & CRYSTAL RESONANCE"
	if tags.has("Thermal"):
		return "IGNITES DRY FOUNTAINS / QUENCHES ON HYDRANT SPRAY -> STEAM CLOUD"
	if tags.has("Acoustic") or (not nodes.is_empty() and nodes.size() > 1 and String(nodes[1].get("channel", "")) == "Acoustic"):
		return "RESONATES BRONZE SCULPTURES & SHATTERS BRITTLE PLANTERS"
	if tags.has("Fluid"):
		return "SOAKS PLAZA STONE -> CREATES CONDUCTIVE WET PUDDLE FOR ARC CHAINS"
	if surface_tags.has("LOWFRICTION"):
		return "CUSHIONS PAVEMENT -> LOW-FRICTION DEFLECTION & ACOUSTIC DAMPING"
	return "RUPTURES NYC HYDRANTS -> SPAWNS CONDUCTIVE WET PUDDLE ARENA"


static func describe_ability_reaction_chain(ab: Dictionary) -> Array[Dictionary]:
	var tags: Array = ab.get("channel_tags", [])
	var nodes: Array = ab.get("dag", {}).get("nodes", [])
	var surface_tags: PackedStringArray = []
	for nd in nodes:
		var st: Variant = nd.get("surface_tag", null)
		if st != null and not String(st).is_empty():
			surface_tags.append(String(st).to_upper())

	if tags.has("Electric"):
		return [
			{"label": "WET PUDDLE", "channel": "Fluid"},
			{"label": "ARC CHAIN", "channel": "Electric"},
			{"label": "IRON LAMP", "channel": "Electric"},
			{"label": "STAGGER", "channel": "Kinetic"},
		]
	if tags.has("Thermal") and tags.has("Fluid"):
		return [
			{"label": "SOAK STONE", "channel": "Fluid"},
			{"label": "SCALD HEAT", "channel": "Thermal"},
			{"label": "STEAM PLUME", "channel": "Fluid"},
			{"label": "SHATTER", "channel": "Thermal"},
		]
	if tags.has("Optical") and tags.has("Thermal"):
		return [
			{"label": "SUNLIT PLAZA", "channel": "Optical"},
			{"label": "CAUSTIC LENS", "channel": "Optical"},
			{"label": "SUPERHEAT", "channel": "Thermal"},
			{"label": "POISE BREAK", "channel": "Thermal"},
		]
	if tags.has("Optical"):
		return [
			{"label": "PRISM RAY", "channel": "Optical"},
			{"label": "REFRACT", "channel": "Optical"},
			{"label": "BRONZE RING", "channel": "Acoustic"},
		]
	if surface_tags.has("LOWFRICTION"):
		return [
			{"label": "CUSHION ZONE", "channel": "Kinetic"},
			{"label": "LOW FRICTION", "channel": "Fluid"},
			{"label": "DAMPEN WAVE", "channel": "Acoustic"},
		]
	if tags.has("Fluid"):
		return [
			{"label": "SPLASH ZONE", "channel": "Fluid"},
			{"label": "WET PUDDLE", "channel": "Fluid"},
			{"label": "PRIME ARC", "channel": "Electric"},
		]
	return [
		{"label": "HYDRANT", "channel": "Kinetic"},
		{"label": "RUPTURE", "channel": "Kinetic"},
		{"label": "WET PUDDLE", "channel": "Fluid"},
		{"label": "ARC READY", "channel": "Electric"},
	]


static func draw_specimen_glyph(
	canvas: CanvasItem,
	kind: String,
	center: Vector2,
	radius: float,
	color: Color,
	stroke_width: float = 1.4,
	rotation_rad: float = 0.0,
	filled: bool = false
) -> void:
	var pts := PackedVector2Array()
	match kind:
		"circle":
			if filled:
				canvas.draw_circle(center, radius, color)
			else:
				canvas.draw_arc(center, radius, 0.0, TAU, 24, color, stroke_width, true)
			return
		"triangle":
			for i in range(3):
				var a := rotation_rad - PI * 0.5 + float(i) * (TAU / 3.0)
				pts.append(center + Vector2(cos(a), sin(a)) * radius)
		"hex":
			for i in range(6):
				var a := rotation_rad + float(i) * (TAU / 6.0)
				pts.append(center + Vector2(cos(a), sin(a)) * radius)
		_:
			for i in range(4):
				var a := rotation_rad - PI * 0.5 + float(i) * (PI * 0.5)
				pts.append(center + Vector2(cos(a), sin(a)) * radius)

	if filled:
		canvas.draw_colored_polygon(pts, color)
	else:
		var closed := pts.duplicate()
		closed.append(pts[0])
		canvas.draw_polyline(closed, color, stroke_width, true)


static func draw_channel_icon(
	canvas: CanvasItem,
	channel: String,
	center: Vector2,
	r: float,
	color: Color,
	stroke_w: float = 1.45
) -> void:
	match channel:
		"Electric":
			# Sharp zigzag lightning bolt
			var pts := PackedVector2Array([
				center + Vector2(r * 0.22, -r * 0.95),
				center + Vector2(-r * 0.48, r * 0.06),
				center + Vector2(r * 0.08, r * 0.06),
				center + Vector2(-r * 0.26, r * 0.96),
				center + Vector2(r * 0.50, -r * 0.14),
				center + Vector2(-r * 0.04, -r * 0.14),
			])
			canvas.draw_colored_polygon(pts, color)
		"Thermal":
			# Stylized crisp twin-arc flame silhouette
			var pts := PackedVector2Array([
				center + Vector2(0.0, -r * 0.98),
				center + Vector2(r * 0.62, -r * 0.08),
				center + Vector2(r * 0.55, r * 0.56),
				center + Vector2(0.0, r * 0.92),
				center + Vector2(-r * 0.55, r * 0.56),
				center + Vector2(-r * 0.62, -r * 0.08),
			])
			canvas.draw_colored_polygon(pts, color)
			canvas.draw_circle(center + Vector2(0.0, r * 0.34), r * 0.26, color.lightened(0.68))
		"Fluid":
			# Crisp water droplet contour + specular arc
			var pts := PackedVector2Array([
				center + Vector2(0.0, -r * 0.95),
				center + Vector2(r * 0.62, r * 0.16),
				center + Vector2(r * 0.44, r * 0.72),
				center + Vector2(0.0, r * 0.92),
				center + Vector2(-r * 0.44, r * 0.72),
				center + Vector2(-r * 0.62, r * 0.16),
			])
			canvas.draw_colored_polygon(pts, color)
			canvas.draw_arc(center + Vector2(-r * 0.12, r * 0.28), r * 0.24, 1.8, 3.0, 6, Color(1, 1, 1, 0.75), 1.1, true)
		"Acoustic":
			# Concentric sonic wave arcs radiating from origin core
			canvas.draw_circle(center + Vector2(-r * 0.42, 0.0), r * 0.22, color)
			canvas.draw_arc(center + Vector2(-r * 0.32, 0.0), r * 0.54, -0.82, 0.82, 10, color, stroke_w, true)
			canvas.draw_arc(center + Vector2(-r * 0.32, 0.0), r * 0.95, -0.78, 0.78, 12, color, stroke_w, true)
		"Optical":
			# Sharp 4-point prismatic starburst ray
			var pts := PackedVector2Array([
				center + Vector2(0.0, -r * 0.98),
				center + Vector2(r * 0.24, -r * 0.24),
				center + Vector2(r * 0.98, 0.0),
				center + Vector2(r * 0.24, r * 0.24),
				center + Vector2(0.0, r * 0.98),
				center + Vector2(-r * 0.24, r * 0.24),
				center + Vector2(-r * 0.98, 0.0),
				center + Vector2(-r * 0.24, -r * 0.24),
			])
			canvas.draw_colored_polygon(pts, color)
		_:
			# Kinetic: sharp impact hex with crisp radial kinetic slash
			draw_specimen_glyph(canvas, "hex", center, r * 0.86, color, stroke_w, 0.0, false)
			draw_specimen_glyph(canvas, "diamond", center, r * 0.42, color, 1.0, 0.0, true)


# =============================================================================
# UI Design System v2 ("Leica Optical Editorial-Kinetic") Drawing Primitives
# =============================================================================

static func make_mitered_box(
	bg: Color,
	border: Color = V4_HAIRLINE,
	border_w: int = 1,
	radius: int = V4_RADIUS_MD,
	pad_h: int = 12,
	pad_v: int = 8,
	shadow_size: int = 0,
	shadow_col: Color = Color(0.01, 0.02, 0.04, 0.34)
) -> StyleBoxFlat:
	return make_box(bg, border, border_w, radius, pad_h, pad_v, shadow_size, shadow_col)


static func draw_v4_plate(
	ci: CanvasItem,
	rect: Rect2,
	radius_px: int,
	fill: Color,
	border: Color = Color(0.0, 0.0, 0.0, 0.0),
	border_w: float = 1.0,
	shadow_alpha: float = 0.0
) -> void:
	## Canonical SCANMON v4 architectural rounded container (4 / 8 / 12 px radius scale).
	if ci == null or rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	var r: int = clampi(radius_px, 0, int(floorf(minf(rect.size.x, rect.size.y) * 0.5)))
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	var bw: int = int(roundf(border_w)) if (border.a > 0.004 and border_w > 0.0) else 0
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(r)
	if shadow_alpha > 0.004:
		sb.shadow_size = 10
		sb.shadow_color = Color(0.01, 0.015, 0.03, shadow_alpha)
		sb.shadow_offset = Vector2(0.0, 4.0)
	sb.anti_aliasing = true
	ci.draw_style_box(sb, rect)


static func draw_chamfered_plate(
	ci: CanvasItem,
	rect: Rect2,
	chamfer_px: float,
	fill: Color,
	border: Color,
	border_w: float = 1.0,
	top_sheen: Color = Color(0.0, 0.0, 0.0, 0.0)
) -> void:
	## Unified onto v4 architectural radius scale (eliminates v3 45-deg chamfer / rounded-rect clash).
	if ci == null or rect.size.x < 4.0 or rect.size.y < 4.0:
		return
	var r: int = V4_RADIUS_SM if chamfer_px <= 5.5 else V4_RADIUS_MD
	draw_v4_plate(ci, rect, r, fill, border, border_w)
	if top_sheen.a > 0.004 and rect.size.x > float(r * 2 + 4):
		ci.draw_line(
			Vector2(rect.position.x + float(r), rect.position.y + 1.0),
			Vector2(rect.position.x + rect.size.x - float(r), rect.position.y + 1.0),
			Color(top_sheen.r, top_sheen.g, top_sheen.b, minf(top_sheen.a, 0.16)),
			1.0,
			true
		)


static func draw_anodized_medallion(
	ci: CanvasItem,
	center: Vector2,
	radius: float,
	fill: Color,
	outer_rim: Color,
	_inner_rim: Color = Color(0.0, 0.0, 0.0, 0.0),
	ring_w: float = 1.15
) -> void:
	## Clean single-ring circular action button (no noisy double-bezel hardware rings).
	if ci == null or radius < 4.0:
		return
	ci.draw_circle(center + Vector2(0.0, 2.0), radius, Color(0.01, 0.015, 0.025, 0.30))
	ci.draw_circle(center, radius, fill)
	if outer_rim.a > 0.004 and ring_w > 0.0:
		ci.draw_arc(center, radius, 0.0, TAU, 48, outer_rim, ring_w, true)


static func draw_skewed_plate(
	ci: CanvasItem,
	rect: Rect2,
	_skew_px: float,
	fill: Color,
	border: Color,
	border_w: float = 1.0
) -> void:
	## Unified onto v4 straight architectural bars (eliminates clashing -10 deg skewed parallelograms).
	if ci == null or rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	var r: int = 2 if rect.size.y <= 10.0 else (V4_RADIUS_SM if rect.size.y <= 26.0 else V4_RADIUS_MD)
	draw_v4_plate(ci, rect, r, fill, border, border_w)


static func draw_radial_cooldown_arc(
	ci: CanvasItem,
	center: Vector2,
	radius: float,
	ratio: float,
	col: Color,
	width: float = 2.6
) -> void:
	## Draws a crisp 360-degree Leica radial progress sweep arc starting at 12 o'clock.
	if ci == null or radius < 2.0:
		return
	var clamped: float = clampf(ratio, 0.0, 1.0)
	if clamped <= 0.002:
		return
	var start_a: float = -PI * 0.5
	var end_a: float = start_a + TAU * clamped
	var segs: int = maxi(8, int(ceilf(48.0 * clamped)))
	ci.draw_arc(center, radius, start_a, end_a, segs, col, width, true)
	# Crisp leading optical pointer pip at sweep head
	var tip := center + Vector2(cos(end_a), sin(end_a)) * radius
	ci.draw_circle(tip, maxf(1.4, width * 0.62), col.lightened(0.32))


static func draw_species_silhouette(
	ci: CanvasItem,
	species_id: String,
	center: Vector2,
	radius: float,
	col: Color
) -> void:
	## Draws crisp, instantly recognizable bespoke vector object silhouettes for ALL 14 species.
	if ci == null or radius < 3.0:
		return
	var key: String = species_id.strip_edges().to_lower()
	if key.begins_with("species_"):
		key = key.substr(8)
	var r: float = radius
	var sw: float = clampf(r * 0.14, 1.15, 2.2)
	var hi := Color(col.r, col.g, col.b, col.a * 0.48)
	var cut_col := Color(0.06, 0.08, 0.11, 0.88)

	match key:
		"kilnmug", "kilnmug_metal_alloy", "steel_kilnmug":
			# Ceramic / Steel stoneware mug body + rolled rim + C-handle loop
			var body := PackedVector2Array([
				center + Vector2(-r * 0.64, -r * 0.56),
				center + Vector2(r * 0.28, -r * 0.56),
				center + Vector2(r * 0.22, r * 0.66),
				center + Vector2(-r * 0.58, r * 0.66),
			])
			ci.draw_colored_polygon(body, col)
			# Rolled rim lip
			ci.draw_line(center + Vector2(-r * 0.70, -r * 0.56), center + Vector2(r * 0.34, -r * 0.56), col, sw * 1.15, true)
			# C-handle arc on right
			ci.draw_arc(center + Vector2(r * 0.28, 0.04 * r), r * 0.36, -PI * 0.45, PI * 0.45, 14, col, sw * 1.25, true)
			# Steam wisps above rim or steel specular slash on metal variant
			if key.contains("metal") or key.contains("steel"):
				ci.draw_line(center + Vector2(-r * 0.36, -r * 0.28), center + Vector2(r * 0.02, r * 0.36), cut_col, sw * 1.0, true)
				ci.draw_line(center + Vector2(-r * 0.16, -r * 0.28), center + Vector2(r * 0.12, r * 0.18), cut_col, sw * 0.75, true)
			else:
				ci.draw_line(center + Vector2(-r * 0.32, -r * 0.82), center + Vector2(-r * 0.24, -r * 0.66), hi, sw * 0.85, true)
				ci.draw_line(center + Vector2(-r * 0.02, -r * 0.88), center + Vector2(r * 0.04, -r * 0.66), hi, sw * 0.85, true)

		"voltcoil":
			# Helical tension-spring coil with top/bottom copper inductor prongs
			var pts := PackedVector2Array([
				center + Vector2(-r * 0.22, -r * 0.90),
				center + Vector2(-r * 0.22, -r * 0.64),
				center + Vector2(r * 0.58, -r * 0.42),
				center + Vector2(-r * 0.58, -r * 0.14),
				center + Vector2(r * 0.58, r * 0.14),
				center + Vector2(-r * 0.58, r * 0.42),
				center + Vector2(r * 0.24, r * 0.64),
				center + Vector2(r * 0.24, r * 0.90),
			])
			ci.draw_polyline(pts, col, sw * 1.35, true)
			# Twin spark prong tips
			ci.draw_circle(center + Vector2(-r * 0.22, -r * 0.90), sw * 0.95, col)
			ci.draw_circle(center + Vector2(r * 0.24, r * 0.90), sw * 0.95, col)
			ci.draw_line(center + Vector2(r * 0.22, -r * 0.90), center + Vector2(r * 0.22, -r * 0.66), hi, sw, true)

		"plushdamper":
			# Tufted pillow cushion silhouette with stitched corners & center tuft dimple
			var pill := PackedVector2Array([
				center + Vector2(-r * 0.78, -r * 0.64),
				center + Vector2(0.0, -r * 0.76),
				center + Vector2(r * 0.78, -r * 0.64),
				center + Vector2(r * 0.86, 0.0),
				center + Vector2(r * 0.78, r * 0.64),
				center + Vector2(0.0, r * 0.76),
				center + Vector2(-r * 0.78, r * 0.64),
				center + Vector2(-r * 0.86, 0.0),
			])
			ci.draw_colored_polygon(pill, col)
			# Center tufted X crease
			ci.draw_line(center + Vector2(-r * 0.26, -r * 0.26), center + Vector2(r * 0.26, r * 0.26), cut_col, sw, true)
			ci.draw_line(center + Vector2(r * 0.26, -r * 0.26), center + Vector2(-r * 0.26, r * 0.26), cut_col, sw, true)
			ci.draw_circle(center, r * 0.14, cut_col)

		"lumenfacet", "prismlens":
			# Faceted optical diamond prism with inner refractive crown ridges
			var outer := PackedVector2Array([
				center + Vector2(0.0, -r * 0.94),
				center + Vector2(r * 0.72, -r * 0.12),
				center + Vector2(0.0, r * 0.94),
				center + Vector2(-r * 0.72, -r * 0.12),
			])
			ci.draw_colored_polygon(outer, col)
			# Inner facet cleaves
			ci.draw_line(center + Vector2(-r * 0.72, -r * 0.12), center + Vector2(r * 0.72, -r * 0.12), cut_col, sw * 0.85, true)
			ci.draw_line(center + Vector2(0.0, -r * 0.94), center + Vector2(-r * 0.24, -r * 0.12), cut_col, sw * 0.8, true)
			ci.draw_line(center + Vector2(0.0, -r * 0.94), center + Vector2(r * 0.24, -r * 0.12), cut_col, sw * 0.8, true)
			ci.draw_line(center + Vector2(-r * 0.24, -r * 0.12), center + Vector2(0.0, r * 0.94), cut_col, sw * 0.8, true)
			ci.draw_line(center + Vector2(r * 0.24, -r * 0.12), center + Vector2(0.0, r * 0.94), cut_col, sw * 0.8, true)

		"shutterhop":
			# Rangefinder camera body + top viewfinder prism + circular aperture lens
			var body_r := Rect2(center + Vector2(-r * 0.86, -r * 0.42), Vector2(r * 1.72, r * 1.06))
			ci.draw_rect(body_r, col, true)
			# Top rangefinder hump & shutter dial
			ci.draw_rect(Rect2(center + Vector2(-r * 0.44, -r * 0.68), Vector2(r * 0.70, r * 0.28)), col, true)
			ci.draw_rect(Rect2(center + Vector2(r * 0.42, -r * 0.58), Vector2(r * 0.26, r * 0.16)), col, true)
			# Protruding circular Leica lens ring
			ci.draw_circle(center + Vector2(0.0, r * 0.10), r * 0.42, cut_col)
			ci.draw_arc(center + Vector2(0.0, r * 0.10), r * 0.28, 0.0, TAU, 18, col, sw, true)
			ci.draw_circle(center + Vector2(-r * 0.56, -r * 0.20), r * 0.09, cut_col)

		"lacelope":
			# Iconic sneaker side profile (sole, heel counter, collar, toe box, lace ticks)
			var shoe := PackedVector2Array([
				center + Vector2(-r * 0.86, r * 0.44),
				center + Vector2(-r * 0.78, -r * 0.46),
				center + Vector2(-r * 0.34, -r * 0.46),
				center + Vector2(-r * 0.12, -r * 0.18),
				center + Vector2(r * 0.44, 0.0),
				center + Vector2(r * 0.88, r * 0.18),
				center + Vector2(r * 0.88, r * 0.50),
				center + Vector2(-r * 0.86, r * 0.50),
			])
			ci.draw_colored_polygon(shoe, col)
			# Sculpted outsole line & diagonal lace ticks
			ci.draw_line(center + Vector2(-r * 0.84, r * 0.32), center + Vector2(r * 0.84, r * 0.32), cut_col, sw, true)
			ci.draw_line(center + Vector2(-r * 0.14, -r * 0.14), center + Vector2(r * 0.02, -r * 0.28), hi, sw, true)
			ci.draw_line(center + Vector2(r * 0.06, -r * 0.06), center + Vector2(r * 0.22, -r * 0.20), hi, sw, true)

		"verdelume":
			# Mid-century desk lamp dome shade + curved neck + weighted base
			var dome := PackedVector2Array([
				center + Vector2(-r * 0.72, -r * 0.14),
				center + Vector2(-r * 0.56, -r * 0.58),
				center + Vector2(-r * 0.06, -r * 0.78),
				center + Vector2(r * 0.38, -r * 0.58),
				center + Vector2(r * 0.52, -r * 0.14),
			])
			ci.draw_colored_polygon(dome, col)
			# Lamp stem & circular base
			ci.draw_polyline(PackedVector2Array([
				center + Vector2(r * 0.06, -r * 0.70),
				center + Vector2(r * 0.48, -r * 0.30),
				center + Vector2(r * 0.26, r * 0.66),
			]), col, sw * 1.25, true)
			ci.draw_rect(Rect2(center + Vector2(-r * 0.36, r * 0.60), Vector2(r * 0.96, r * 0.22)), col, true)
			# Warm bulb pip beneath dome
			ci.draw_circle(center + Vector2(-r * 0.10, -r * 0.02), r * 0.13, hi)

		"tockwind":
			# Heritage pocket watch circular bezel + crown stem & bow + clock hands
			var wc := center + Vector2(0.0, r * 0.12)
			ci.draw_arc(wc, r * 0.66, 0.0, TAU, 24, col, sw * 1.35, true)
			ci.draw_circle(wc, r * 0.52, Color(col.r, col.g, col.b, col.a * 0.18))
			# Top stem + crown bow ring
			ci.draw_line(center + Vector2(0.0, -r * 0.54), center + Vector2(0.0, -r * 0.72), col, sw * 1.3, true)
			ci.draw_arc(center + Vector2(0.0, -r * 0.80), r * 0.16, 0.0, TAU, 12, col, sw, true)
			# 10:10 watch hands
			ci.draw_line(wc, wc + Vector2(-r * 0.28, -r * 0.24), col, sw, true)
			ci.draw_line(wc, wc + Vector2(r * 0.34, -r * 0.16), col, sw * 0.9, true)
			ci.draw_circle(wc, sw * 0.8, col)

		"strumhollow":
			# Acoustic guitar figure-8 body + soundhole + diagonal neck & headstock
			var lower_c := center + Vector2(-r * 0.26, r * 0.30)
			var upper_c := center + Vector2(-r * 0.02, -r * 0.02)
			ci.draw_circle(lower_c, r * 0.44, col)
			ci.draw_circle(upper_c, r * 0.32, col)
			# Soundhole
			ci.draw_circle(upper_c + Vector2(-r * 0.08, r * 0.12), r * 0.13, cut_col)
			# Neck + headstock to top-right
			ci.draw_line(upper_c + Vector2(r * 0.14, -r * 0.14), center + Vector2(r * 0.76, -r * 0.78), col, sw * 1.45, true)
			ci.draw_circle(center + Vector2(r * 0.78, -r * 0.80), r * 0.13, col)

		"sonacush":
			# Studio over-ear headphones arch + twin oval earcups
			ci.draw_arc(center + Vector2(0.0, r * 0.04), r * 0.68, PI * 1.06, TAU - 0.06 * PI, 22, col, sw * 1.35, true)
			# Left & right earcup pads
			ci.draw_rect(Rect2(center + Vector2(-r * 0.84, -r * 0.08), Vector2(r * 0.34, r * 0.76)), col, true)
			ci.draw_rect(Rect2(center + Vector2(r * 0.50, -r * 0.08), Vector2(r * 0.34, r * 0.76)), col, true)
			ci.draw_line(center + Vector2(-r * 0.66, r * 0.06), center + Vector2(-r * 0.66, r * 0.54), cut_col, sw * 0.8, true)
			ci.draw_line(center + Vector2(r * 0.66, r * 0.06), center + Vector2(r * 0.66, r * 0.54), cut_col, sw * 0.8, true)

		"percolark":
			# Octagonal Bialetti moka pot: flared upper chamber + waist + faceted base + handle + spout
			var upper := PackedVector2Array([
				center + Vector2(-r * 0.48, -r * 0.58),
				center + Vector2(r * 0.34, -r * 0.58),
				center + Vector2(r * 0.22, r * 0.02),
				center + Vector2(-r * 0.36, r * 0.02),
			])
			var lower := PackedVector2Array([
				center + Vector2(-r * 0.36, r * 0.06),
				center + Vector2(r * 0.22, r * 0.06),
				center + Vector2(r * 0.40, r * 0.78),
				center + Vector2(-r * 0.54, r * 0.78),
			])
			ci.draw_colored_polygon(upper, col)
			ci.draw_colored_polygon(lower, col)
			# Lid knob + left pouring spout + right angular handle
			ci.draw_rect(Rect2(center + Vector2(-r * 0.16, -r * 0.80), Vector2(r * 0.18, r * 0.20)), col, true)
			ci.draw_colored_polygon(PackedVector2Array([
				center + Vector2(-r * 0.46, -r * 0.54),
				center + Vector2(-r * 0.74, -r * 0.46),
				center + Vector2(-r * 0.42, -r * 0.24),
			]), col)
			ci.draw_polyline(PackedVector2Array([
				center + Vector2(r * 0.32, -r * 0.48),
				center + Vector2(r * 0.68, -r * 0.42),
				center + Vector2(r * 0.54, r * 0.20),
				center + Vector2(r * 0.24, r * 0.16),
			]), col, sw * 1.2, true)

		"brothknell":
			# Deep flared ceramic ramen bowl + foot ring + pair of angled chopsticks
			var bowl := PackedVector2Array([
				center + Vector2(-r * 0.84, r * 0.02),
				center + Vector2(r * 0.84, r * 0.02),
				center + Vector2(r * 0.62, r * 0.54),
				center + Vector2(r * 0.34, r * 0.70),
				center + Vector2(-r * 0.34, r * 0.70),
				center + Vector2(-r * 0.62, r * 0.54),
			])
			ci.draw_colored_polygon(bowl, col)
			# Foot ring + rim band
			ci.draw_rect(Rect2(center + Vector2(-r * 0.32, r * 0.70), Vector2(r * 0.64, r * 0.14)), col, true)
			ci.draw_line(center + Vector2(-r * 0.70, r * 0.20), center + Vector2(r * 0.70, r * 0.20), cut_col, sw * 0.8, true)
			# Pair of angled chopsticks resting across rim
			ci.draw_line(center + Vector2(-r * 0.68, -r * 0.34), center + Vector2(r * 0.76, -r * 0.74), col, sw, true)
			ci.draw_line(center + Vector2(-r * 0.68, -r * 0.14), center + Vector2(r * 0.82, -r * 0.36), col, sw, true)

		"platenclack":
			# Vintage mechanical typewriter: wedge keybank + platen roller carriage + paper sheet
			# Rising paper sheet
			ci.draw_rect(Rect2(center + Vector2(-r * 0.40, -r * 0.86), Vector2(r * 0.80, r * 0.48)), hi, true)
			ci.draw_rect(Rect2(center + Vector2(-r * 0.40, -r * 0.86), Vector2(r * 0.80, r * 0.48)), col, false, sw * 0.85)
			# Platen roller cylinder + return knob
			ci.draw_line(center + Vector2(-r * 0.84, -r * 0.30), center + Vector2(r * 0.84, -r * 0.30), col, sw * 1.8, true)
			# Main stepped typewriter chassis
			var chassis := PackedVector2Array([
				center + Vector2(-r * 0.66, -r * 0.16),
				center + Vector2(r * 0.66, -r * 0.16),
				center + Vector2(r * 0.86, r * 0.68),
				center + Vector2(-r * 0.86, r * 0.68),
			])
			ci.draw_colored_polygon(chassis, col)
			# Crisp key row dots
			for kx in [-0.46, -0.15, 0.15, 0.46]:
				ci.draw_circle(center + Vector2(r * kx, r * 0.20), r * 0.08, cut_col)
				ci.draw_circle(center + Vector2(r * kx, r * 0.44), r * 0.08, cut_col)

		_:
			# Fallback crisp optical specimen diamond emblem
			draw_specimen_glyph(ci, "diamond", center, r * 0.78, col, sw, 0.0, true)
			draw_specimen_glyph(ci, "diamond", center, r * 0.36, cut_col, sw, 0.0, true)


static func draw_optical_utility_icon(
	ci: CanvasItem,
	icon_kind: String,
	center: Vector2,
	radius: float,
	col: Color
) -> void:
	## Draws crisp 1.5px Leica optical vector icons for utility & tactical command controls.
	if ci == null or radius < 2.0:
		return
	var r: float = radius
	var sw: float = 1.5
	match icon_kind.strip_edges().to_lower():
		"tree", "atlas", "species_tree":
			# 3-stage evolutionary branching species tree glyph
			var root_pt := center + Vector2(-r * 0.65, 0.0)
			var mid_pt := center + Vector2(-r * 0.08, 0.0)
			var top_pt := center + Vector2(r * 0.62, -r * 0.50)
			var bot_pt := center + Vector2(r * 0.62, r * 0.50)
			ci.draw_line(root_pt, mid_pt, col, sw, true)
			ci.draw_line(mid_pt, top_pt, col, sw, true)
			ci.draw_line(mid_pt, bot_pt, col, sw, true)
			ci.draw_circle(root_pt, r * 0.21, col)
			ci.draw_circle(mid_pt, r * 0.17, col)
			ci.draw_circle(top_pt, r * 0.21, col)
			ci.draw_circle(bot_pt, r * 0.21, col)

		"room":
			# 3 connected multiplayer peer nodes
			var n0 := center + Vector2(0.0, -r * 0.64)
			var n1 := center + Vector2(-r * 0.64, r * 0.48)
			var n2 := center + Vector2(r * 0.64, r * 0.48)
			ci.draw_line(n0, n1, col, sw, true)
			ci.draw_line(n0, n2, col, sw, true)
			ci.draw_line(n1, n2, col, sw, true)
			for np in [n0, n1, n2]:
				ci.draw_circle(np, r * 0.22, col)

		"time", "time_noon":
			# Radiant sun dial with cardinal rays
			ci.draw_arc(center, r * 0.36, 0.0, TAU, 16, col, sw, true)
			for i in range(8):
				var a: float = float(i) * (PI * 0.25)
				var d := Vector2(cos(a), sin(a))
				ci.draw_line(center + d * (r * 0.56), center + d * (r * 0.88), col, sw, true)

		"time_twilight", "time_night":
			# Sharp twilight crescent moon
			ci.draw_arc(center, r * 0.64, 0.45, PI * 1.55, 18, col, sw * 1.1, true)
			ci.draw_arc(center + Vector2(r * 0.28, -r * 0.16), r * 0.52, 0.90, PI * 1.28, 12, col, sw, true)
			ci.draw_circle(center + Vector2(r * 0.44, -r * 0.44), 1.4, col)

		"map":
			# Precision Leica compass diamond + N needle
			draw_specimen_glyph(ci, "diamond", center, r * 0.82, col, sw, 0.0, false)
			var needle := PackedVector2Array([
				center + Vector2(0.0, -r * 0.52),
				center + Vector2(r * 0.22, 0.0),
				center + Vector2(0.0, r * 0.46),
				center + Vector2(-r * 0.22, 0.0),
			])
			ci.draw_colored_polygon(needle, col)

		"studio":
			# Faceted optical prism / isometric cube frame
			var pts := PackedVector2Array()
			for i in range(6):
				var a: float = -PI * 0.5 + float(i) * (TAU / 6.0)
				pts.append(center + Vector2(cos(a), sin(a)) * (r * 0.82))
			var closed := pts.duplicate()
			closed.append(pts[0])
			ci.draw_polyline(closed, col, sw, true)
			ci.draw_line(center, pts[1], col, sw * 0.85, true)
			ci.draw_line(center, pts[3], col, sw * 0.85, true)
			ci.draw_line(center, pts[5], col, sw * 0.85, true)

		"scout":
			# Human Scout silhouette (head + shoulder arch + viewfinder chest pip)
			ci.draw_arc(center + Vector2(0.0, -r * 0.40), r * 0.28, 0.0, TAU, 16, col, sw, true)
			ci.draw_arc(center + Vector2(0.0, r * 0.72), r * 0.66, PI * 1.15, PI * 1.85, 16, col, sw, true)
			ci.draw_circle(center + Vector2(0.0, r * 0.42), 1.4, col)

		"photo":
			# Leica shutter camera body + top finder + circular lens
			var body := Rect2(center + Vector2(-r * 0.78, -r * 0.44), Vector2(r * 1.56, r * 1.02))
			ci.draw_rect(body, col, false, sw)
			ci.draw_line(center + Vector2(-r * 0.34, -r * 0.44), center + Vector2(-r * 0.22, -r * 0.68), col, sw, true)
			ci.draw_line(center + Vector2(-r * 0.22, -r * 0.68), center + Vector2(r * 0.22, -r * 0.68), col, sw, true)
			ci.draw_line(center + Vector2(r * 0.22, -r * 0.68), center + Vector2(r * 0.34, -r * 0.44), col, sw, true)
			ci.draw_arc(center + Vector2(0.0, r * 0.08), r * 0.28, 0.0, TAU, 16, col, sw, true)

		"scan":
			# 4-corner Leica optical viewfinder brackets + center pip
			var b: float = r * 0.76
			var l: float = r * 0.36
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					var corner := center + Vector2(sx * b, sy * b)
					ci.draw_line(corner, corner + Vector2(-sx * l, 0.0), col, sw, true)
					ci.draw_line(corner, corner + Vector2(0.0, -sy * l), col, sw, true)
			ci.draw_line(center + Vector2(-r * 0.34, 0.0), center + Vector2(r * 0.34, 0.0), col, sw * 0.85, true)
			ci.draw_circle(center, 1.5, col)

		"help":
			# Crisp geometric question mark glyph
			ci.draw_arc(center + Vector2(0.0, -r * 0.28), r * 0.34, PI * 1.05, TAU + 0.45, 14, col, sw, true)
			ci.draw_line(center + Vector2(r * 0.16, -r * 0.02), center + Vector2(0.0, r * 0.22), col, sw, true)
			ci.draw_line(center + Vector2(0.0, r * 0.22), center + Vector2(0.0, r * 0.38), col, sw, true)
			ci.draw_circle(center + Vector2(0.0, r * 0.70), 1.4, col)

		"focus":
			# Precision concentric target crosshairs + locked diamond core
			ci.draw_arc(center, r * 0.66, 0.0, TAU, 24, col, sw, true)
			for a in [0.0, PI * 0.5, PI, PI * 1.5]:
				var d := Vector2(cos(a), sin(a))
				ci.draw_line(center + d * (r * 0.38), center + d * (r * 0.94), col, sw, true)
			draw_specimen_glyph(ci, "diamond", center, r * 0.26, col, 1.0, 0.0, true)

		"burst":
			# Coordinated squad signature 8-ray kinetic starburst
			var star := PackedVector2Array()
			for i in range(8):
				var a: float = -PI * 0.5 + float(i) * (TAU / 8.0)
				var rad: float = (r * 0.92) if (i % 2 == 0) else (r * 0.34)
				star.append(center + Vector2(cos(a), sin(a)) * rad)
			ci.draw_colored_polygon(star, col)
			ci.draw_arc(center, r * 0.62, 0.0, TAU, 20, Color(col.r, col.g, col.b, col.a * 0.45), 1.0, true)

		"recall":
			# Sweeping return arc arrow back to trainer anchor pip
			ci.draw_arc(center, r * 0.62, -PI * 0.85, PI * 0.70, 20, col, sw * 1.1, true)
			var tip := center + Vector2(cos(-PI * 0.85), sin(-PI * 0.85)) * (r * 0.62)
			ci.draw_polyline(PackedVector2Array([
				tip + Vector2(r * 0.32, -r * 0.04),
				tip,
				tip + Vector2(r * 0.04, r * 0.32),
			]), col, sw * 1.1, true)
			ci.draw_circle(center, r * 0.20, col)

		"sync":
			# Interlocking twin neural/synchro orbital diamonds
			var c1 := center + Vector2(-r * 0.24, 0.0)
			var c2 := center + Vector2(r * 0.24, 0.0)
			draw_specimen_glyph(ci, "diamond", c1, r * 0.52, col, sw, 0.0, false)
			draw_specimen_glyph(ci, "diamond", c2, r * 0.52, col, sw, 0.0, false)
			ci.draw_circle(center, r * 0.16, col)

		"dodge":
			# Crisp dual forward kinetic velocity chevrons >>
			for ox in [-r * 0.28, r * 0.22]:
				ci.draw_polyline(PackedVector2Array([
					center + Vector2(ox - r * 0.26, -r * 0.50),
					center + Vector2(ox + r * 0.24, 0.0),
					center + Vector2(ox - r * 0.26, r * 0.50),
				]), col, sw * 1.2, true)

		_:
			draw_specimen_glyph(ci, "diamond", center, r * 0.68, col, sw, 0.0, false)


static func detect_discovery_badge(bp: Dictionary, meta: Dictionary = {}) -> Dictionary:
	# Compounding Species Pioneer & Material Form Variant detection (supports top-level, nested taxonomy/discovery, or explicit meta)
	var tax: Dictionary = bp.get("taxonomy", {})
	var disc: Dictionary = bp.get("discovery", {})
	var disc_meta: Dictionary = bp.get("discovery_metadata", {})

	var enc_mode: String = String(meta.get("encounter_mode", bp.get("encounter_mode", disc.get("encounter_mode", disc_meta.get("encounter_mode", ""))))).to_upper()
	var is_first: bool = bool(meta.get("is_first_discovery", bp.get("is_first_discovery", disc.get("is_first_discovery", disc_meta.get("is_first_discovery", false)))))
	var pioneer_id: String = String(meta.get("first_discoverer_player_id", bp.get("first_discoverer_player_id", disc.get("first_discoverer_player_id", disc_meta.get("first_discoverer_player_id", ""))))).strip_edges()
	var match_zone: String = String(meta.get("match_zone", tax.get("match_zone", bp.get("match_zone", "")))).to_lower()
	var disp_name: String = String(bp.get("display_name", ""))

	if enc_mode == "MATERIAL_FORM_VARIANT" or match_zone == "divergent_morph":
		return {
			"kind": "variant",
			"badge": "MATERIAL FORM VARIANT",
			"short_badge": "FORM VARIANT",
			"pioneer": pioneer_id,
		}

	if enc_mode == "FIRST_DISCOVERY_GENESIS" or is_first or (not pioneer_id.is_empty() and pioneer_id != "system_canonical"):
		return {
			"kind": "pioneer",
			"badge": "FIRST DISCOVERY · NEW SPECIES RECORDED",
			"short_badge": "FIRST DISCOVERY",
			"pioneer": pioneer_id if not pioneer_id.is_empty() else "NYC SCOUT",
		}

	var has_mat_prefix: bool = false
	var dash_idx: int = disp_name.find("-")
	if dash_idx > 1 and dash_idx < disp_name.length() - 2:
		var prefix: String = disp_name.left(dash_idx).to_lower()
		for mat_kw in ["steel", "copper", "iron", "brass", "chrome", "glass", "crystal", "quartz", "ceramic", "clay", "terracotta", "wool", "felt", "plush", "rubber", "polymer", "wood", "stone", "obsidian"]:
			if prefix == mat_kw:
				has_mat_prefix = true
				break

	if has_mat_prefix:
		return {
			"kind": "variant",
			"badge": "MATERIAL FORM VARIANT",
			"short_badge": "FORM VARIANT",
			"pioneer": pioneer_id,
		}

	return {
		"kind": "canonical",
		"badge": "",
		"short_badge": "CANONICAL",
		"pioneer": "",
	}


static func load_discovered_species() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen_ids: Dictionary = {}
	for src_path in [DISCOVERED_SPECIES_PATH, WAVE5_SPECIES_PATH, WAVE6_SPECIES_PATH]:
		if not FileAccess.file_exists(src_path):
			continue
		var raw := FileAccess.get_file_as_string(src_path)
		if raw.is_empty():
			continue
		var parsed: Variant = JSON.parse_string(raw)
		var items: Array = []
		if typeof(parsed) == TYPE_ARRAY:
			items = parsed
		elif typeof(parsed) == TYPE_DICTIONARY:
			var d: Dictionary = parsed
			for key in ["species", "discovered_species", "blueprints", "entries", "records"]:
				if d.has(key) and typeof(d[key]) == TYPE_ARRAY:
					items = d[key]
					break
				elif d.has(key) and typeof(d[key]) == TYPE_DICTIONARY:
					for sub_k in (d[key] as Dictionary).keys():
						items.append(d[key][sub_k])
					break
		for raw_item in items:
			if typeof(raw_item) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw_item
			var normalized: Dictionary = {}
			# Normalize nested `blueprint` wrapper while preserving Compounding Species pioneer metadata & Opus enrichments
			if entry.has("blueprint") and typeof(entry["blueprint"]) == TYPE_DICTIONARY:
				var merged: Dictionary = (entry["blueprint"] as Dictionary).duplicate(true)
				for meta_k in ["encounter_mode", "first_discoverer_player_id", "is_first_discovery", "discovered_at", "discovery_location", "origin_archetype"]:
					if entry.has(meta_k) and not merged.has(meta_k):
						merged[meta_k] = entry[meta_k]
				var r_branch: String = String(entry.get("route_branch", ""))
				if not r_branch.is_empty() and not merged.has("encounter_mode"):
					merged["encounter_mode"] = r_branch
					if r_branch == "FIRST_DISCOVERY_GENESIS":
						merged["is_first_discovery"] = true
				if entry.has("pioneer_metadata") and typeof(entry["pioneer_metadata"]) == TYPE_DICTIONARY:
					var pm: Dictionary = entry["pioneer_metadata"]
					if pm.has("first_discoverer_player_id") and not merged.has("first_discoverer_player_id"):
						merged["first_discoverer_player_id"] = String(pm["first_discoverer_player_id"])
					if pm.has("discovered_utc") and not merged.has("discovered_at"):
						merged["discovered_at"] = String(pm["discovered_utc"])
				if entry.has("species_template") and typeof(entry["species_template"]) == TYPE_DICTIONARY:
					var st: Dictionary = entry["species_template"]
					if st.has("object_archetype_key") and not merged.has("origin_archetype"):
						merged["origin_archetype"] = String(st["object_archetype_key"])
					var sid: String = String(merged.get("species_id", st.get("species_id", "")))
					if not sid.is_empty() and not _enrichments_by_species.has(sid):
						var lore_d: Dictionary = st.get("lore", {}) if typeof(st.get("lore", null)) == TYPE_DICTIONARY else {}
						_enrichments_by_species[sid] = {
							"species_id": sid,
							"tagline": String(lore_d.get("tagline", "")),
							"field_notes": String(lore_d.get("field_notes", "")),
							"object_to_anatomy_mapping": st.get("object_to_anatomy_mapping", {}),
							"counterplay_tips": st.get("counterplay_tips", []),
							"ability_flavor": {},
						}
				normalized = merged
			else:
				normalized = entry.duplicate(true)
			var norm_sid := String(normalized.get("species_id", ""))
			if not norm_sid.is_empty() and seen_ids.has(norm_sid):
				continue
			if not norm_sid.is_empty():
				seen_ids[norm_sid] = true
			out.append(normalized)
	return out


# =============================================================================
# v5 Reusable Smooth Alpha-Fade Scroll Mask (`FadedScrollContainer`)
# Smooth top/bottom alpha-fade curtains weighted by actual scroll overflow.
# Zero mid-pixel hard clipping, sleek 5px hairline scrollbar, 0 idle redraws!
# =============================================================================
class _ScrollFadeCurtain extends Control:
	var fade_color: Color = Color("#0D1016")
	var fade_height_px: float = 30.0
	var top_strength: float = 0.0
	var bottom_strength: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		if size.x < 8.0 or size.y < 16.0:
			return
		var fh: float = minf(fade_height_px, size.y * 0.34)
		const STEPS: int = 10
		if top_strength > 0.01:
			var strip_h: float = fh / float(STEPS)
			for i in range(STEPS):
				var t0: float = float(i) / float(STEPS)
				var a: float = pow(1.0 - t0, 1.9) * top_strength * fade_color.a
				draw_rect(Rect2(0.0, float(i) * strip_h, size.x, strip_h + 0.6), Color(fade_color.r, fade_color.g, fade_color.b, a), true)
		if bottom_strength > 0.01:
			var strip_h: float = fh / float(STEPS)
			var y_start: float = size.y - fh
			for i in range(STEPS):
				var t1: float = float(i + 1) / float(STEPS)
				var a: float = pow(t1, 1.9) * bottom_strength * fade_color.a
				draw_rect(Rect2(0.0, y_start + float(i) * strip_h, size.x, strip_h + 0.6), Color(fade_color.r, fade_color.g, fade_color.b, a), true)


class FadedScrollContainer extends MarginContainer:
	var scroll: ScrollContainer = null
	var _curtain: _ScrollFadeCurtain = null
	var fade_color: Color = Color("#0D1016")
	var fade_height_px: float = 30.0

	var scroll_vertical: int:
		get:
			return scroll.scroll_vertical if scroll != null else 0
		set(value):
			if scroll != null:
				scroll.scroll_vertical = value
				_update_fade()

	var horizontal_scroll_mode: ScrollContainer.ScrollMode:
		get:
			return scroll.horizontal_scroll_mode if scroll != null else ScrollContainer.SCROLL_MODE_DISABLED
		set(value):
			if scroll != null:
				scroll.horizontal_scroll_mode = value

	var vertical_scroll_mode: ScrollContainer.ScrollMode:
		get:
			return scroll.vertical_scroll_mode if scroll != null else ScrollContainer.SCROLL_MODE_AUTO
		set(value):
			if scroll != null:
				scroll.vertical_scroll_mode = value

	var follow_focus: bool:
		get:
			return scroll.follow_focus if scroll != null else false
		set(value):
			if scroll != null:
				scroll.follow_focus = value

	func _init(p_fade_color: Color = Color("#0D1016"), p_fade_px: float = 30.0) -> void:
		fade_color = p_fade_color
		fade_height_px = p_fade_px
		add_theme_constant_override("margin_left", 0)
		add_theme_constant_override("margin_right", 0)
		add_theme_constant_override("margin_top", 0)
		add_theme_constant_override("margin_bottom", 0)
		clip_contents = true

		scroll = ScrollContainer.new()
		scroll.name = "InnerScroll"
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		_style_scrollbar(scroll)
		super.add_child(scroll)

		_curtain = _ScrollFadeCurtain.new()
		_curtain.name = "ScrollFadeCurtain"
		_curtain.fade_color = fade_color
		_curtain.fade_height_px = fade_height_px
		_curtain.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_curtain.size_flags_vertical = Control.SIZE_EXPAND_FILL
		super.add_child(_curtain)

	static func _style_scrollbar(sc: ScrollContainer) -> void:
		var vbar := sc.get_v_scroll_bar()
		if vbar == null:
			return
		vbar.custom_minimum_size = Vector2(5.0, 0.0)
		var track := StyleBoxEmpty.new()
		var grab := StyleBoxFlat.new()
		grab.bg_color = Color(0.957, 0.949, 0.925, 0.22)
		grab.set_corner_radius_all(2)
		var grab_hi := grab.duplicate() as StyleBoxFlat
		grab_hi.bg_color = Color(0.957, 0.949, 0.925, 0.48)
		vbar.add_theme_stylebox_override("scroll", track)
		vbar.add_theme_stylebox_override("grabber", grab)
		vbar.add_theme_stylebox_override("grabber_highlight", grab_hi)
		vbar.add_theme_stylebox_override("grabber_pressed", grab_hi)

	func _ready() -> void:
		var vbar := scroll.get_v_scroll_bar()
		if vbar != null:
			if not vbar.value_changed.is_connected(_on_vbar_changed):
				vbar.value_changed.connect(_on_vbar_changed)
			if not vbar.changed.is_connected(_update_fade):
				vbar.changed.connect(_update_fade)
		if not resized.is_connected(_update_fade):
			resized.connect(_update_fade)
		call_deferred("_update_fade")

	func set_fade_color(col: Color) -> void:
		fade_color = col
		if _curtain != null:
			_curtain.fade_color = col
			_curtain.queue_redraw()

	func set_fade_height(px: float) -> void:
		fade_height_px = maxf(8.0, px)
		if _curtain != null:
			_curtain.fade_height_px = fade_height_px
			_curtain.queue_redraw()

	func add_content(node: Control) -> void:
		if scroll != null:
			scroll.add_child(node)
			call_deferred("_update_fade")

	func get_scroll_container() -> ScrollContainer:
		return scroll

	func get_v_scroll_bar() -> VScrollBar:
		return scroll.get_v_scroll_bar() if scroll != null else null

	func get_h_scroll_bar() -> HScrollBar:
		return scroll.get_h_scroll_bar() if scroll != null else null

	func _on_vbar_changed(_val: float) -> void:
		_update_fade()

	func _update_fade() -> void:
		if scroll == null or _curtain == null:
			return
		var vbar := scroll.get_v_scroll_bar()
		if vbar == null:
			return
		var max_scroll: float = maxf(0.0, vbar.max_value - vbar.page)
		if max_scroll <= 1.0:
			if _curtain.top_strength != 0.0 or _curtain.bottom_strength != 0.0:
				_curtain.top_strength = 0.0
				_curtain.bottom_strength = 0.0
				_curtain.queue_redraw()
			return
		var cur_v: float = clampf(vbar.value, 0.0, max_scroll)
		var new_top: float = clampf(cur_v / 26.0, 0.0, 1.0)
		var new_bot: float = clampf((max_scroll - cur_v) / 26.0, 0.0, 1.0)
		if absf(new_top - _curtain.top_strength) > 0.01 or absf(new_bot - _curtain.bottom_strength) > 0.01:
			_curtain.top_strength = new_top
			_curtain.bottom_strength = new_bot
			_curtain.queue_redraw()


static func make_faded_scroll(
	p_fade_color: Color = V4_BG_SOLID,
	p_fade_px: float = V5_SCROLL_FADE_PX
) -> FadedScrollContainer:
	return FadedScrollContainer.new(p_fade_color, p_fade_px)

