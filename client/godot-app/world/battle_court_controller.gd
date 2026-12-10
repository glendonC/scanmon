class_name BattleCourtController
extends Node3D
## Clean Architectural City Battle Court & Pop-Up Duel Ring (0 Raw Godot Primitives!).
##
## Solves open-world combat chaos by framing EVERY Trainer Duel & Live Room PvP Match
## inside a clean, unmistakable ground court boundary:
##   - Idle: Subtle architectural chalk/bronze court boundary at each city's dedicated Battle Court
##   - Active Duel / PvP Match: Crisp illuminated court ring + 4 corner beacons, exact opposite
##     fighter spawn corners (A vs B), and sideline spectator arc so bystanders step OUTSIDE the ring!

signal court_match_started(match_info: Dictionary)
signal court_match_ended(match_info: Dictionary)
signal crowd_cheer_triggered(banner_text: String, court_center: Vector3)

const DEFAULT_COURT_RADIUS_M: float = 9.5

# City-specific calm architectural court coordinates (clear of fountains & landmarks!)
const CITY_COURT_CENTERS: Dictionary = {
	"nyc_manhattan_lower": Vector3(17.5, 0.05, 9.5),
	"tokyo_shibuya": Vector3(11.5, 0.06, 9.0),
	"london_soho": Vector3(10.5, 0.10, 7.5),
	"seoul_hongdae": Vector3(10.0, 0.10, 8.5),
}

var active_city_id: String = "nyc_manhattan_lower"
var court_center: Vector3 = Vector3(17.5, 0.05, 9.5)
var court_radius_m: float = DEFAULT_COURT_RADIUS_M
var match_active: bool = false
var is_pvp_match: bool = false
var active_match_info: Dictionary = {}

var _ring_root: Node3D = null
var _outer_ring_mi: MeshInstance3D = null
var _inner_line_mi: MeshInstance3D = null
var _outer_mat: StandardMaterial3D = null
var _inner_mat: StandardMaterial3D = null
var _pylon_mats: Array[StandardMaterial3D] = []
var _clock: float = 0.0

# Sculpted 3D Battle Court Scoreboard Pillar (0 raw primitives!)
var _scoreboard_root: Node3D = null
var _scoreboard_crest_mat: StandardMaterial3D = null
var _scoreboard_hdr_lbl: Label3D = null
var _scoreboard_a_lbl: Label3D = null
var _scoreboard_b_lbl: Label3D = null
var _scoreboard_cheer_lbl: Label3D = null
var _scoreboard_bar_a: MeshInstance3D = null
var _scoreboard_bar_b: MeshInstance3D = null
var _scoreboard_bar_a_mat: StandardMaterial3D = null
var _scoreboard_bar_b_mat: StandardMaterial3D = null
var _cheer_timer: float = 0.0
var _scoreboard_state: Dictionary = {}
var _standby_lines: Dictionary = {}


func _ready() -> void:
	_ensure_built()
	configure_for_city(active_city_id)


func _ensure_built() -> void:
	if _ring_root != null and is_instance_valid(_ring_root):
		return
	_ring_root = Node3D.new()
	_ring_root.name = "BattleCourtVisualRoot"
	add_child(_ring_root)

	_outer_mat = StandardMaterial3D.new()
	_outer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_outer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_outer_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_outer_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_outer_mat.albedo_color = Color(0.88, 0.84, 0.72, 0.36)
	_outer_mat.emission_enabled = true
	_outer_mat.emission = Color(0.88, 0.84, 0.72)
	_outer_mat.emission_energy_multiplier = 0.45

	_inner_mat = StandardMaterial3D.new()
	_inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_inner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_inner_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_inner_mat.albedo_color = Color(0.88, 0.84, 0.72, 0.24)
	_inner_mat.emission_enabled = true
	_inner_mat.emission = Color(0.88, 0.84, 0.72)
	_inner_mat.emission_energy_multiplier = 0.30

	_outer_ring_mi = MeshInstance3D.new()
	_outer_ring_mi.name = "CourtOuterRing"
	_outer_ring_mi.mesh = _build_annulus_mesh(0.96, 1.0, 48)
	_outer_ring_mi.material_override = _outer_mat
	_outer_ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_root.add_child(_outer_ring_mi)

	_inner_line_mi = MeshInstance3D.new()
	_inner_line_mi.name = "CourtCenterMarkings"
	_inner_line_mi.mesh = _build_court_markings_mesh()
	_inner_line_mi.material_override = _inner_mat
	_inner_line_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_root.add_child(_inner_line_mi)

	# 4 sculpted low architectural court corner posts (pure ArrayMesh, 0 raw primitives)
	var pylon_mesh := _build_corner_pylon_mesh()
	_pylon_mats.clear()
	for i in range(4):
		var ang: float = (float(i) / 4.0) * TAU + PI * 0.25
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = Color("#2C3440")
		pmat.roughness = 0.42
		pmat.metallic = 0.55
		pmat.emission_enabled = true
		pmat.emission = Color("#D8A658")
		pmat.emission_energy_multiplier = 0.35
		var pmi := MeshInstance3D.new()
		pmi.name = "CourtCornerMarker_%d" % i
		pmi.mesh = pylon_mesh
		pmi.material_override = pmat
		pmi.position = Vector3(cos(ang), 0.0, sin(ang))
		_ring_root.add_child(pmi)
		_pylon_mats.append(pmat)

	_build_scoreboard_pillar()


func _build_scoreboard_pillar() -> void:
	_scoreboard_root = Node3D.new()
	_scoreboard_root.name = "BattleCourtScoreboardPillar"
	_ring_root.add_child(_scoreboard_root)

	# 1. Sculpted Obsidian Architectural Monolith (pure ArrayMesh, 0 raw primitives)
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color("#121722")
	body_mat.roughness = 0.34
	body_mat.metallic = 0.62

	var body_mi := MeshInstance3D.new()
	body_mi.name = "ScoreboardMonolithBody"
	body_mi.mesh = _build_scoreboard_monolith_mesh()
	body_mi.material_override = body_mat
	_scoreboard_root.add_child(body_mi)

	# 2. Sculpted Burnished Bronze Bezel & Crown Finial (pure ArrayMesh)
	_scoreboard_crest_mat = StandardMaterial3D.new()
	_scoreboard_crest_mat.albedo_color = Color("#D8A658")
	_scoreboard_crest_mat.roughness = 0.28
	_scoreboard_crest_mat.metallic = 0.78
	_scoreboard_crest_mat.emission_enabled = true
	_scoreboard_crest_mat.emission = Color("#F5B841")
	_scoreboard_crest_mat.emission_energy_multiplier = 0.55

	var trim_mi := MeshInstance3D.new()
	trim_mi.name = "ScoreboardBronzeCrest"
	trim_mi.mesh = _build_scoreboard_crest_mesh()
	trim_mi.material_override = _scoreboard_crest_mat
	_scoreboard_root.add_child(trim_mi)

	# 3. Live 3D Segmented HP Fill Bars (pure ArrayMesh quads scaled along X from left pivot, CULL_DISABLED!)
	var track_mat := StandardMaterial3D.new()
	track_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	track_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	track_mat.albedo_color = Color("#1F2838")

	_scoreboard_bar_a_mat = StandardMaterial3D.new()
	_scoreboard_bar_a_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_scoreboard_bar_a_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_scoreboard_bar_a_mat.albedo_color = Color("#34D399")
	_scoreboard_bar_a_mat.emission_enabled = true
	_scoreboard_bar_a_mat.emission = Color("#34D399")
	_scoreboard_bar_a_mat.emission_energy_multiplier = 1.25

	_scoreboard_bar_b_mat = StandardMaterial3D.new()
	_scoreboard_bar_b_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_scoreboard_bar_b_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_scoreboard_bar_b_mat.albedo_color = Color("#F97316")
	_scoreboard_bar_b_mat.emission_enabled = true
	_scoreboard_bar_b_mat.emission = Color("#F97316")
	_scoreboard_bar_b_mat.emission_energy_multiplier = 1.25

	var bar_mesh := _build_unit_bar_quad_mesh(2.44, 0.13)
	for by_pos in [2.30, 1.72]:
		var tr_mi := MeshInstance3D.new()
		tr_mi.mesh = bar_mesh
		tr_mi.material_override = track_mat
		tr_mi.position = Vector3(-1.22, by_pos, 0.225)
		tr_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_scoreboard_root.add_child(tr_mi)

	_scoreboard_bar_a = MeshInstance3D.new()
	_scoreboard_bar_a.name = "ScoreboardHPBarA"
	_scoreboard_bar_a.mesh = bar_mesh
	_scoreboard_bar_a.material_override = _scoreboard_bar_a_mat
	_scoreboard_bar_a.position = Vector3(-1.22, 2.30, 0.242)
	_scoreboard_bar_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scoreboard_root.add_child(_scoreboard_bar_a)

	_scoreboard_bar_b = MeshInstance3D.new()
	_scoreboard_bar_b.name = "ScoreboardHPBarB"
	_scoreboard_bar_b.mesh = bar_mesh
	_scoreboard_bar_b.material_override = _scoreboard_bar_b_mat
	_scoreboard_bar_b.position = Vector3(-1.22, 1.72, 0.242)
	_scoreboard_bar_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scoreboard_root.add_child(_scoreboard_bar_b)

	# 4. Crisp High-Contrast 3D Readout Typography
	_scoreboard_hdr_lbl = Label3D.new()
	_scoreboard_hdr_lbl.name = "ScoreboardHeaderLabel"
	_scoreboard_hdr_lbl.text = "BATTLE COURT · STANDBY"
	_scoreboard_hdr_lbl.font_size = 36
	_scoreboard_hdr_lbl.pixel_size = 0.0052
	_scoreboard_hdr_lbl.modulate = Color("#F5D38E")
	_scoreboard_hdr_lbl.outline_size = 2
	_scoreboard_hdr_lbl.outline_modulate = Color(0.03, 0.04, 0.07, 0.95)
	_scoreboard_hdr_lbl.position = Vector3(0.0, 3.04, 0.25)
	_scoreboard_hdr_lbl.double_sided = true
	_scoreboard_root.add_child(_scoreboard_hdr_lbl)

	_scoreboard_a_lbl = Label3D.new()
	_scoreboard_a_lbl.name = "ScoreboardFighterALabel"
	_scoreboard_a_lbl.text = "READY FOR CHALLENGE"
	_scoreboard_a_lbl.font_size = 30
	_scoreboard_a_lbl.pixel_size = 0.0046
	_scoreboard_a_lbl.modulate = Color("#E8F5EE")
	_scoreboard_a_lbl.outline_size = 2
	_scoreboard_a_lbl.outline_modulate = Color(0.03, 0.04, 0.07, 0.95)
	_scoreboard_a_lbl.position = Vector3(0.0, 2.58, 0.25)
	_scoreboard_a_lbl.double_sided = true
	_scoreboard_root.add_child(_scoreboard_a_lbl)

	_scoreboard_b_lbl = Label3D.new()
	_scoreboard_b_lbl.name = "ScoreboardFighterBLabel"
	_scoreboard_b_lbl.text = "APPROACH CHALLENGER"
	_scoreboard_b_lbl.font_size = 30
	_scoreboard_b_lbl.pixel_size = 0.0046
	_scoreboard_b_lbl.modulate = Color("#FCE8DA")
	_scoreboard_b_lbl.outline_size = 2
	_scoreboard_b_lbl.outline_modulate = Color(0.03, 0.04, 0.07, 0.95)
	_scoreboard_b_lbl.position = Vector3(0.0, 2.00, 0.25)
	_scoreboard_b_lbl.double_sided = true
	_scoreboard_root.add_child(_scoreboard_b_lbl)

	_scoreboard_cheer_lbl = Label3D.new()
	_scoreboard_cheer_lbl.name = "ScoreboardCheerLabel"
	_scoreboard_cheer_lbl.text = ""
	_scoreboard_cheer_lbl.font_size = 36
	_scoreboard_cheer_lbl.pixel_size = 0.0058
	_scoreboard_cheer_lbl.modulate = Color("#F5B841")
	_scoreboard_cheer_lbl.outline_size = 7
	_scoreboard_cheer_lbl.outline_modulate = Color(0.03, 0.04, 0.07, 0.98)
	_scoreboard_cheer_lbl.position = Vector3(0.0, 4.10, 0.26)
	_scoreboard_cheer_lbl.double_sided = true
	_scoreboard_cheer_lbl.visible = false
	_scoreboard_root.add_child(_scoreboard_cheer_lbl)


func configure_for_city(city_id: String) -> void:
	_ensure_built()
	active_city_id = city_id.strip_edges().to_lower()
	court_center = CITY_COURT_CENTERS.get(active_city_id, Vector3(0.0, 0.08, 6.5)) as Vector3
	court_radius_m = DEFAULT_COURT_RADIUS_M
	if not match_active:
		_sync_ring_transform()
		_apply_visual_mood(false, false)


func begin_court_match(
	center_override: Vector3 = Vector3.INF,
	radius_m: float = DEFAULT_COURT_RADIUS_M,
	fighter_a_name: String = "YOU",
	fighter_b_name: String = "CHALLENGER",
	pvp_mode: bool = false
) -> Dictionary:
	_ensure_built()
	if center_override.is_finite():
		court_center = Vector3(center_override.x, maxf(0.05, center_override.y), center_override.z)
	else:
		court_center = CITY_COURT_CENTERS.get(active_city_id, Vector3(0.0, 0.08, 6.5)) as Vector3
	court_radius_m = clampf(radius_m, 7.0, 14.0)
	match_active = true
	is_pvp_match = pvp_mode
	_sync_ring_transform()
	_apply_visual_mood(true, pvp_mode)

	var corner_a := court_center + Vector3(-court_radius_m * 0.46, 0.0, 0.0)
	var corner_b := court_center + Vector3(court_radius_m * 0.46, 0.0, 0.0)
	active_match_info = {
		"city_id": active_city_id,
		"center": court_center,
		"radius_m": court_radius_m,
		"corner_a": corner_a,
		"corner_b": corner_b,
		"yaw_a": PI * 0.5,
		"yaw_b": -PI * 0.5,
		"fighter_a": fighter_a_name,
		"fighter_b": fighter_b_name,
		"is_pvp": pvp_mode,
	}
	court_match_started.emit(active_match_info.duplicate(true))
	return active_match_info.duplicate(true)


func end_court_match() -> void:
	if not match_active:
		return
	var prev := active_match_info.duplicate(true)
	match_active = false
	is_pvp_match = false
	active_match_info.clear()
	_reset_scoreboard_standby()
	configure_for_city(active_city_id)
	court_match_ended.emit(prev)


func update_scoreboard(
	a_name: String,
	a_species: String,
	a_hp: float,
	a_hp_max: float,
	a_stage: int,
	a_rarity: String,
	b_name: String,
	b_species: String,
	b_hp: float,
	b_hp_max: float,
	b_stage: int,
	b_rarity: String
) -> void:
	_ensure_built()
	var a_ratio: float = clampf(a_hp / maxf(1.0, a_hp_max), 0.0, 1.0)
	var b_ratio: float = clampf(b_hp / maxf(1.0, b_hp_max), 0.0, 1.0)
	var roman_map: Dictionary = {1: "I", 2: "II", 3: "III"}
	var a_rom: String = String(roman_map.get(clampi(a_stage, 1, 3), "I"))
	var b_rom: String = String(roman_map.get(clampi(b_stage, 1, 3), "I"))
	var a_rar: String = a_rarity.strip_edges().to_upper()
	var b_rar: String = b_rarity.strip_edges().to_upper()
	if a_rar.is_empty():
		a_rar = "COMMON"
	if b_rar.is_empty():
		b_rar = "COMMON"

	_scoreboard_state = {
		"a_name": a_name, "a_species": a_species, "a_hp": a_hp, "a_hp_max": a_hp_max, "a_stage": a_stage, "a_rarity": a_rar,
		"b_name": b_name, "b_species": b_species, "b_hp": b_hp, "b_hp_max": b_hp_max, "b_stage": b_stage, "b_rarity": b_rar,
	}
	if _scoreboard_hdr_lbl != null:
		_scoreboard_hdr_lbl.text = "BATTLE COURT · LIVE PvP" if is_pvp_match else "BATTLE COURT · LIVE DUEL"
	if _scoreboard_a_lbl != null:
		_scoreboard_a_lbl.text = "%s · %s [II%s] %d/%d" % [
			a_name.to_upper().left(8), a_species.to_upper().left(10), "·" + a_rar.left(4), int(round(a_hp)), int(round(a_hp_max))
		] if a_stage == 2 else ("%s · %s [%s·%s] %d/%d" % [
			a_name.to_upper().left(8), a_species.to_upper().left(10), a_rom, a_rar.left(4), int(round(a_hp)), int(round(a_hp_max))
		])
	if _scoreboard_b_lbl != null:
		_scoreboard_b_lbl.text = "%s · %s [%s·%s] %d/%d" % [
			b_name.to_upper().left(8), b_species.to_upper().left(10), b_rom, b_rar.left(4), int(round(b_hp)), int(round(b_hp_max))
		]
	if _scoreboard_bar_a != null:
		_scoreboard_bar_a.visible = true
		_scoreboard_bar_a.scale.x = maxf(0.02, a_ratio)
	if _scoreboard_bar_b != null:
		_scoreboard_bar_b.visible = true
		_scoreboard_bar_b.scale.x = maxf(0.02, b_ratio)


func trigger_crowd_cheer(banner_text: String = "BREAK!") -> void:
	_ensure_built()
	_cheer_timer = 2.4
	if _scoreboard_cheer_lbl != null:
		_scoreboard_cheer_lbl.text = "★ %s ★" % banner_text.strip_edges().to_upper()
		_scoreboard_cheer_lbl.visible = true
	if _scoreboard_crest_mat != null:
		_scoreboard_crest_mat.emission = Color("#F5B841")
		_scoreboard_crest_mat.emission_energy_multiplier = 3.2
	crowd_cheer_triggered.emit(banner_text, court_center)


func set_standby_lines(header: String, line_a: String, line_b: String) -> void:
	## What the pillar shows while no match owns the court (the Plaza Ball tally). An empty header
	## restores the default standby text.
	if header.strip_edges().is_empty():
		_standby_lines.clear()
	else:
		_standby_lines = {"header": header, "a": line_a, "b": line_b}
	if not match_active:
		_reset_scoreboard_standby()


func get_standby_lines() -> Dictionary:
	return _standby_lines.duplicate()


func _reset_scoreboard_standby() -> void:
	_scoreboard_state.clear()
	_ensure_built()
	var has_custom: bool = not _standby_lines.is_empty()
	if _scoreboard_hdr_lbl != null:
		_scoreboard_hdr_lbl.text = String(_standby_lines["header"]) if has_custom else "BATTLE COURT · %s" % active_city_id.replace("_", " ").to_upper().left(18)
	if _scoreboard_a_lbl != null:
		_scoreboard_a_lbl.text = String(_standby_lines["a"]) if has_custom else "OPEN ARENA · LIVE SPECTATORS"
	if _scoreboard_b_lbl != null:
		_scoreboard_b_lbl.text = String(_standby_lines["b"]) if has_custom else "CHALLENGE TRAINER OR PEER"
	if _scoreboard_bar_a != null:
		_scoreboard_bar_a.scale.x = 1.0
	if _scoreboard_bar_b != null:
		_scoreboard_bar_b.scale.x = 1.0


func get_scoreboard_state() -> Dictionary:
	return _scoreboard_state.duplicate(true)


func get_scoreboard_world_pos() -> Vector3:
	if _scoreboard_root != null and is_instance_valid(_scoreboard_root):
		return _scoreboard_root.global_position
	return court_center + Vector3(0.0, 0.0, -(court_radius_m + 1.45))


func get_court_center() -> Vector3:
	return court_center


func get_challenger_stand_pos() -> Vector3:
	## Where the city's dedicated Battle Court Challenger stands cleanly at the court edge!
	return court_center + Vector3(0.0, 0.0, -court_radius_m - 1.2)


func get_spectator_ring_position(index: int, total: int) -> Vector3:
	## Places bystanders/pedestrians cleanly OUTSIDE the court boundary during a live match!
	var n: int = maxi(1, total)
	var ang: float = (float(index) / float(n)) * TAU + 0.35
	var r: float = court_radius_m + 2.4
	return court_center + Vector3(cos(ang) * r, 0.0, sin(ang) * r)


func is_inside_court(world_pos: Vector3) -> bool:
	return Vector2(world_pos.x - court_center.x, world_pos.z - court_center.z).length() <= court_radius_m


func _process(delta: float) -> void:
	_clock += delta
	if _cheer_timer > 0.0:
		_cheer_timer = maxf(0.0, _cheer_timer - delta)
		if _scoreboard_cheer_lbl != null:
			_scoreboard_cheer_lbl.position.y = 4.10 + sin(_clock * 12.0) * 0.05
			_scoreboard_cheer_lbl.visible = _cheer_timer > 0.0
		if _scoreboard_crest_mat != null:
			_scoreboard_crest_mat.emission_energy_multiplier = 1.4 + (_cheer_timer / 2.4) * 2.2
	if not match_active or _outer_mat == null:
		return
	var pulse: float = 0.86 + 0.14 * sin(_clock * 3.2)
	_outer_mat.emission_energy_multiplier = (1.65 if is_pvp_match else 1.25) * pulse


func _sync_ring_transform() -> void:
	if _ring_root == null:
		return
	_ring_root.global_position = Vector3(court_center.x, court_center.y + 0.03, court_center.z)
	if _outer_ring_mi != null:
		_outer_ring_mi.scale = Vector3(court_radius_m, 1.0, court_radius_m)
	if _inner_line_mi != null:
		_inner_line_mi.scale = Vector3(court_radius_m, 1.0, court_radius_m)
	for i in range(4):
		var marker := _ring_root.get_node_or_null("CourtCornerMarker_%d" % i) as Node3D
		if marker != null:
			var ang: float = (float(i) / 4.0) * TAU + PI * 0.25
			marker.position = Vector3(cos(ang) * (court_radius_m + 0.25), 0.0, sin(ang) * (court_radius_m + 0.25))
			marker.rotation.y = -ang
	if _scoreboard_root != null and is_instance_valid(_scoreboard_root):
		_scoreboard_root.position = Vector3(0.0, 0.0, -(court_radius_m + 1.45))
		_scoreboard_root.rotation.y = 0.0


func _apply_visual_mood(active: bool, pvp: bool) -> void:
	var col: Color = Color("#46E8FF") if (active and pvp) else (Color("#F5A642") if active else Color(0.86, 0.82, 0.72))
	if _outer_mat != null:
		_outer_mat.albedo_color = Color(col.r, col.g, col.b, 0.78 if active else 0.34)
		_outer_mat.emission = col
		_outer_mat.emission_energy_multiplier = 1.45 if active else 0.35
	if _inner_mat != null:
		_inner_mat.albedo_color = Color(col.r, col.g, col.b, 0.42 if active else 0.20)
		_inner_mat.emission = col
		_inner_mat.emission_energy_multiplier = 0.85 if active else 0.20
	for pmat in _pylon_mats:
		if is_instance_valid(pmat):
			pmat.emission = col
			pmat.emission_energy_multiplier = 1.6 if active else 0.35
	if _scoreboard_crest_mat != null:
		_scoreboard_crest_mat.emission = col
		_scoreboard_crest_mat.emission_energy_multiplier = 1.55 if active else 0.45
	if not active:
		_reset_scoreboard_standby()


static func _build_annulus_mesh(r_in: float, r_out: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p0 := Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in)
		var p1 := Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in)
		var p2 := Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out)
		var p3 := Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out)
		st.set_normal(Vector3.UP)
		st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
		st.add_vertex(p0); st.add_vertex(p3); st.add_vertex(p2)
	return st.commit()


static func _build_court_markings_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Center dividing stripe (clean chalk court line along Z)
	var hw: float = 0.018
	var hl: float = 0.94
	st.set_normal(Vector3.UP)
	st.add_vertex(Vector3(-hw, 0.0, -hl)); st.add_vertex(Vector3(hw, 0.0, hl)); st.add_vertex(Vector3(hw, 0.0, -hl))
	st.add_vertex(Vector3(-hw, 0.0, -hl)); st.add_vertex(Vector3(-hw, 0.0, hl)); st.add_vertex(Vector3(hw, 0.0, hl))
	# Small center circle
	var segs: int = 24
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var r_in: float = 0.14
		var r_out: float = 0.175
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in))
		st.add_vertex(Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out))
		st.add_vertex(Vector3(cos(a1) * r_in, 0.0, sin(a1) * r_in))
		st.add_vertex(Vector3(cos(a0) * r_in, 0.0, sin(a0) * r_in))
		st.add_vertex(Vector3(cos(a0) * r_out, 0.0, sin(a0) * r_out))
		st.add_vertex(Vector3(cos(a1) * r_out, 0.0, sin(a1) * r_out))
	return st.commit()


static func _build_corner_pylon_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 6
	var h: float = 0.62
	var rb: float = 0.14
	var rt: float = 0.09
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var b0 := Vector3(cos(a0) * rb, 0.0, sin(a0) * rb)
		var b1 := Vector3(cos(a1) * rb, 0.0, sin(a1) * rb)
		var t0 := Vector3(cos(a0) * rt, h, sin(a0) * rt)
		var t1 := Vector3(cos(a1) * rt, h, sin(a1) * rt)
		st.add_vertex(b0); st.add_vertex(b1); st.add_vertex(t1)
		st.add_vertex(b0); st.add_vertex(t1); st.add_vertex(t0)
		st.add_vertex(Vector3(0.0, h + 0.05, 0.0)); st.add_vertex(t0); st.add_vertex(t1)
	st.generate_normals()
	return st.commit()


static func _append_prism_box(st: SurfaceTool, c: Vector3, h: Vector3) -> void:
	var x0: float = c.x - h.x; var x1: float = c.x + h.x
	var y0: float = c.y - h.y; var y1: float = c.y + h.y
	var z0: float = c.z - h.z; var z1: float = c.z + h.z
	var v000 := Vector3(x0, y0, z0); var v100 := Vector3(x1, y0, z0)
	var v110 := Vector3(x1, y1, z0); var v010 := Vector3(x0, y1, z0)
	var v001 := Vector3(x0, y0, z1); var v101 := Vector3(x1, y0, z1)
	var v111 := Vector3(x1, y1, z1); var v011 := Vector3(x0, y1, z1)
	var quads: Array = [
		[v001, v101, v111, v011], [v100, v000, v010, v110],
		[v101, v100, v110, v111], [v000, v001, v011, v010],
		[v011, v111, v110, v010], [v000, v100, v101, v001],
	]
	for q in quads:
		st.add_vertex(q[0]); st.add_vertex(q[1]); st.add_vertex(q[2])
		st.add_vertex(q[0]); st.add_vertex(q[2]); st.add_vertex(q[3])


static func _build_scoreboard_monolith_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Stepped architectural plinth
	_append_prism_box(st, Vector3(0.0, 0.14, 0.0), Vector3(1.56, 0.14, 0.42))
	_append_prism_box(st, Vector3(0.0, 0.34, 0.0), Vector3(1.42, 0.08, 0.32))
	# Twin support piers
	_append_prism_box(st, Vector3(-1.05, 0.96, 0.0), Vector3(0.18, 0.56, 0.22))
	_append_prism_box(st, Vector3(1.05, 0.96, 0.0), Vector3(0.18, 0.56, 0.22))
	# Main matte obsidian display monolith
	_append_prism_box(st, Vector3(0.0, 2.40, 0.0), Vector3(1.48, 0.92, 0.20))
	st.generate_normals()
	return st.commit()


static func _build_scoreboard_crest_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Top bronze crown cornice + twin side architectural fins
	_append_prism_box(st, Vector3(0.0, 3.36, 0.0), Vector3(1.58, 0.06, 0.25))
	_append_prism_box(st, Vector3(0.0, 1.46, 0.0), Vector3(1.56, 0.05, 0.24))
	_append_prism_box(st, Vector3(-1.52, 2.40, 0.0), Vector3(0.05, 0.94, 0.24))
	_append_prism_box(st, Vector3(1.52, 2.40, 0.0), Vector3(0.05, 0.94, 0.24))
	# Center vertical diamond crest ornament above cornice
	var c0 := Vector3(0.0, 3.42, 0.0)
	var c1 := Vector3(-0.22, 3.60, 0.0)
	var c2 := Vector3(0.22, 3.60, 0.0)
	var c3 := Vector3(0.0, 3.84, 0.0)
	var zf := Vector3(0.0, 0.0, 0.06)
	st.add_vertex(c0 + zf); st.add_vertex(c2 + zf); st.add_vertex(c3 + zf)
	st.add_vertex(c0 + zf); st.add_vertex(c3 + zf); st.add_vertex(c1 + zf)
	st.add_vertex(c2 - zf); st.add_vertex(c0 - zf); st.add_vertex(c3 - zf)
	st.add_vertex(c3 - zf); st.add_vertex(c0 - zf); st.add_vertex(c1 - zf)
	st.generate_normals()
	return st.commit()


static func _build_unit_bar_quad_mesh(width: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hh: float = height * 0.5
	st.set_normal(Vector3(0.0, 0.0, 1.0))
	st.add_vertex(Vector3(0.0, -hh, 0.0))
	st.add_vertex(Vector3(width, -hh, 0.0))
	st.add_vertex(Vector3(width, hh, 0.0))
	st.add_vertex(Vector3(0.0, -hh, 0.0))
	st.add_vertex(Vector3(width, hh, 0.0))
	st.add_vertex(Vector3(0.0, hh, 0.0))
	return st.commit()
