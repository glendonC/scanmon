class_name PedestrianCrowd
extends Node3D
## Living World Tier 2 Reactive Global-City Pedestrians (Living Street Culture).
## Loads real rigged, skinned, PBR-textured 3D pedestrians from
## `res://assets/world/characters/nyc_pedestrian.glb` via `GLTFDocument` buffer cache,
## drives skeletal `Walk` / `Idle` / `Flee` / `Spectate` animations with varied street coats,
## keeps feet firmly grounded at `y = 0.0`, and steers smoothly around landmarks & buildings.
##
## State Machine:
##   STROLL -> PHOTOGRAPH (First-Discovery Scanmon street photography w/ ArrayMesh phone + shutter glint!)
##          -> FLEE (inner clash zone) -> SPECTATE (7.5-11.5 m semi-circular cheering ring) -> RESUME.
## Low-clutter reactive city & Kaiju event rumor bubbles (<= 2 visible at once, faded beyond 16 m).
## STRICTLY ZERO raw Godot PrimitiveMesh instances (100% procedural ArrayMesh / GLB!).

const UIKit = preload("res://ui/ui_theme_kit.gd")

enum PedState { STROLL, FLEE, SPECTATE, PHOTOGRAPH, SOCIAL_PAUSE, LISTEN_BUSKER }

const DEFAULT_PEDESTRIAN_COUNT: int = 12
const MAX_M1_PEDESTRIANS: int = 16
const FLEE_TRIGGER_RADIUS: float = 6.8
const SPECTATE_MIN_RADIUS: float = 7.5
const SPECTATE_MAX_RADIUS: float = 11.5
const SPECTATE_ATTRACT_RADIUS: float = 24.0
const RAID_FLEE_TRIGGER_RADIUS: float = 12.0
const RAID_SPECTATE_MIN_RADIUS: float = 13.5
const RAID_SPECTATE_MAX_RADIUS: float = 18.5

const PHOTOGRAPH_TRIGGER_RADIUS: float = 9.5
const PHOTOGRAPH_ABORT_RADIUS: float = 14.5
const MAX_CONCURRENT_PHOTOGRAPHERS: int = 3
const PHOTOGRAPH_DURATION_MIN_S: float = 3.6
const PHOTOGRAPH_DURATION_MAX_S: float = 4.6
const PHOTOGRAPH_COOLDOWN_S: float = 14.0

const MAX_CONCURRENT_SPEECH_BUBBLES: int = 2
const BUBBLE_FADE_START_M: float = 12.0
const BUBBLE_MAX_DIST_M: float = 16.0
const RUMOR_INTERVAL_S: float = 6.0
const CHEER_INTERVAL_S: float = 3.8

const PEDESTRIAN_GLB_PATH: String = "res://assets/world/characters/nyc_pedestrian.glb"

# Muted editorial autumn/spring coat palette (OKLCH C <= 0.08 so Scanmon creatures pop)
const COAT_PALETTE: Array[Color] = [
	Color("#46535F"),  # Village slate wool
	Color("#7D6857"),  # Camel trench
	Color("#526656"),  # Olive parka
	Color("#685660"),  # Muted plum overcoat
	Color("#8A7B68"),  # Warm stone mac
	Color("#3A424B"),  # Charcoal peacoat
	Color("#745549"),  # Espresso brown wool
	Color("#4E606B"),  # Hudson blue-grey
]

const SCARF_PALETTE: Array[Color] = [
	Color("#A67C65"),
	Color("#C4B7A4"),
	Color("#6D7E87"),
	Color("#8F695E"),
	Color("#7D8A74"),
	Color("#9E8E72"),
]

const SKIN_PALETTE: Array[Color] = [
	Color("#D4B49A"),
	Color("#B98E6E"),
	Color("#8B6248"),
	Color("#E0C3AA"),
	Color("#A4795B"),
]

const HAIR_PALETTE: Array[Color] = [
	Color("#2C241E"),
	Color("#4A3728"),
	Color("#6E543E"),
	Color("#363538"),
	Color("#826C52"),
]

const DUEL_CHEERS: PackedStringArray = [
	"NICE COMBO!",
	"GO SQUAD!",
	"WHAT A DODGE!",
	"SHATTER IT!",
	"SO CLEAN!",
]

const RAID_CHEERS: PackedStringArray = [
	"A KAIJU'S IN THE PLAZA!",
	"GO RAID SQUAD!",
	"BREAK ITS WEAKPOINT!",
	"ALLIES ARE HERE!",
]

const PHOTO_REACTIONS: PackedStringArray = [
	"WHOA! FIRST DISCOVERY!",
	"SNAPPED A PIC!",
	"WAIT — HOLD STILL!",
]

const CITY_RUMORS: Dictionary = {
	"nyc_manhattan_lower": [
		"Hydrant pressure's shaking the Arch...",
		"Fifth Ave sirens — Boiler-Hydrant alert!",
		"Maya's Shutterhop sparked near the fountain!",
		"SoHo cast-iron's humming electric tonight...",
	],
	"tokyo_shibuya": [
		"Shibuya vending machines are humming!",
		"Neon grid's surging across Scramble!",
		"Heard Jihanki-Rex rattling Cat Street...",
		"Kenji's bass rig shook Hachiko Plaza!",
	],
	"london_soho": [
		"Clock chimes echoed across Soho!",
		"K6 phone boxes are ringing in unison!",
		"Arthur says the Sovereign's waking...",
		"Wardour St. guitars are resonating!",
	],
	"seoul_hongdae": [
		"Hongdae amps are feeding back!",
		"Busking stacks just spiked 120 dB!",
		"Hanok lanterns are vibrating again...",
		"Minjun's Voltcoil lit up the whole alley!",
	],
}

static var _pedestrian_glb_cache: PackedScene = null
static var _pedestrian_glb_checked: bool = false
static var _phone_mesh_cache: ArrayMesh = null
static var _flash_mesh_cache: ArrayMesh = null
static var _bubble_pill_mesh_cache: ArrayMesh = null
static var _umbrella_mesh_cache: ArrayMesh = null

var agents: Array[Dictionary] = []
var _obstacles: Array[Dictionary] = []  # {"center_xz": Vector2, "radius_m": float}
var _building_footprints: Array[PackedVector2Array] = []
var _obstacles_synced: bool = false
var _crowd_center: Vector3 = Vector3.ZERO

# Living Street Culture context (First-Discovery Photography, Duel Cheers, City Rumors)
var _player_is_first_discovery: bool = false
var _player_species_name: String = ""
var _raid_active: bool = false
var _city_id: String = "nyc_manhattan_lower"
var _last_player_pos: Vector3 = Vector3.ZERO
var _has_player_pos: bool = false
var _sim_time: float = 0.0
var _rumor_timer: float = 3.2
var _cheer_timer: float = 1.4
var _rumor_cursor: int = 0
var _cheer_cursor: int = 0
var _photo_bubble_cursor: int = 0
var _busker_spots: Array[Vector3] = []
var _court_ring_active: bool = false
var _court_ring_center: Vector3 = Vector3.ZERO
var _court_ring_radius: float = 9.5
var _atmosphere_tod: String = "noon"
var _atmosphere_rainy: bool = false


func set_busker_spots(spots: Array[Vector3]) -> void:
	_busker_spots = spots


func set_active_court_ring(active: bool, center: Vector3 = Vector3.ZERO, radius_m: float = 9.5) -> void:
	_court_ring_active = active
	_court_ring_center = Vector3(center.x, 0.0, center.z)
	_court_ring_radius = maxf(6.5, radius_m)


func set_atmosphere_mood(time_of_day: String, is_rainy: bool = false) -> void:
	_atmosphere_tod = time_of_day.strip_edges().to_lower()
	_atmosphere_rainy = is_rainy
	var show_umbrellas: bool = is_rainy or (_atmosphere_tod == "twilight" and _city_id == "london_soho")
	for i in range(agents.size()):
		var ag: Dictionary = agents[i]
		var root_n: Node3D = ag.get("node", null) as Node3D
		if root_n == null or not is_instance_valid(root_n):
			continue
		var umb: MeshInstance3D = ag.get("umbrella_mi", null) as MeshInstance3D
		var wants_umb: bool = show_umbrellas and (i % 3 != 2)
		if wants_umb:
			if umb == null or not is_instance_valid(umb):
				umb = _attach_umbrella_to_agent(root_n, i)
				ag["umbrella_mi"] = umb
			umb.visible = true
		elif umb != null and is_instance_valid(umb):
			umb.visible = false


func trigger_crowd_cheer_wave(center_pos: Vector3, banner_text: String = "NICE!") -> int:
	var cheered: int = 0
	var bubbles_shown: int = 0
	for ag in agents:
		var pos: Vector3 = ag["pos"] as Vector3
		var d: float = Vector2(pos.x - center_pos.x, pos.z - center_pos.z).length()
		if d <= 24.0:
			ag["state"] = PedState.SPECTATE
			ag["spectate_timer"] = maxf(float(ag.get("spectate_timer", 0.0)), 4.2)
			cheered += 1
			if bubbles_shown < MAX_CONCURRENT_SPEECH_BUBBLES:
				var msg: String = "%s!!" % banner_text.strip_edges().to_upper() if bubbles_shown == 0 and not banner_text.is_empty() else DUEL_CHEERS[_cheer_cursor % DUEL_CHEERS.size()]
				_cheer_cursor += 1
				_show_speech_bubble(ag, msg, "cheer", 3.0)
				bubbles_shown += 1
	return cheered


func _attach_umbrella_to_agent(root_n: Node3D, idx: int) -> MeshInstance3D:
	if _umbrella_mesh_cache == null:
		_umbrella_mesh_cache = _build_umbrella_array_mesh()
	var mat := StandardMaterial3D.new()
	var umb_cols: Array[Color] = [Color("#2B3442"), Color("#6C2B32"), Color("#304948"), Color("#4B3D52")]
	mat.albedo_color = umb_cols[idx % umb_cols.size()]
	mat.roughness = 0.58
	mat.metallic = 0.08
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.name = "RainUmbrella"
	mi.mesh = _umbrella_mesh_cache
	mi.material_override = mat
	mi.position = Vector3(0.24, 1.48, 0.08)
	mi.rotation = Vector3(-0.08, 0.0, -0.10)
	root_n.add_child(mi)
	return mi


static func _build_umbrella_array_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Slender octagonal shaft
	var sr: float = 0.014
	for i in range(6):
		var a0: float = (float(i) / 6.0) * TAU
		var a1: float = (float(i + 1) / 6.0) * TAU
		var b0 := Vector3(cos(a0) * sr, -0.34, sin(a0) * sr)
		var b1 := Vector3(cos(a1) * sr, -0.34, sin(a1) * sr)
		var t0 := Vector3(cos(a0) * sr, 0.52, sin(a0) * sr)
		var t1 := Vector3(cos(a1) * sr, 0.52, sin(a1) * sr)
		st.add_vertex(b0); st.add_vertex(b1); st.add_vertex(t1)
		st.add_vertex(b0); st.add_vertex(t1); st.add_vertex(t0)
	# Scalloped 10-rib dome canopy (pure ArrayMesh)
	var ribs: int = 10
	var apex := Vector3(0.0, 0.58, 0.0)
	var mid_r: float = 0.34
	var rim_r: float = 0.56
	for i in range(ribs):
		var a0: float = (float(i) / float(ribs)) * TAU
		var a1: float = (float(i + 1) / float(ribs)) * TAU
		var m0 := Vector3(cos(a0) * mid_r, 0.50, sin(a0) * mid_r)
		var m1 := Vector3(cos(a1) * mid_r, 0.50, sin(a1) * mid_r)
		var e0 := Vector3(cos(a0) * rim_r, 0.36, sin(a0) * rim_r)
		var e1 := Vector3(cos(a1) * rim_r, 0.36, sin(a1) * rim_r)
		st.add_vertex(apex); st.add_vertex(m1); st.add_vertex(m0)
		st.add_vertex(m0); st.add_vertex(m1); st.add_vertex(e1)
		st.add_vertex(m0); st.add_vertex(e1); st.add_vertex(e0)
	st.generate_normals()
	return st.commit()


static func clear_caches() -> void:
	_pedestrian_glb_cache = null
	_pedestrian_glb_checked = false
	_phone_mesh_cache = null
	_flash_mesh_cache = null
	_bubble_pill_mesh_cache = null
	_umbrella_mesh_cache = null


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		_set_owner_recursive(child, owner_root)


static func _normalize_city_id(raw: String) -> String:
	var key: String = raw.strip_edges().to_lower()
	if key.contains("tokyo") or key.contains("shibuya"):
		return "tokyo_shibuya"
	if key.contains("london") or key.contains("soho"):
		return "london_soho"
	if key.contains("seoul") or key.contains("hongdae"):
		return "seoul_hongdae"
	if key.contains("nyc") or key.contains("manhattan") or key.contains("wash"):
		return "nyc_manhattan_lower"
	return ""


static func _load_pedestrian_packed_scene() -> PackedScene:
	if _pedestrian_glb_checked:
		return _pedestrian_glb_cache
	_pedestrian_glb_checked = true
	if not FileAccess.file_exists(PEDESTRIAN_GLB_PATH):
		return null

	var bytes := FileAccess.get_file_as_bytes(PEDESTRIAN_GLB_PATH)
	if bytes.is_empty():
		return null

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_buffer(bytes, "", state)
	if err != OK:
		var abs_path := ProjectSettings.globalize_path(PEDESTRIAN_GLB_PATH)
		err = doc.append_from_file(abs_path, state)
	if err != OK:
		push_warning("PedestrianCrowd: Failed to load %s (err=%d)" % [PEDESTRIAN_GLB_PATH, err])
		return null

	var root_n := doc.generate_scene(state)
	if root_n == null:
		return null

	# Configure looping on all animations inside the rigged human GLB
	var ap := _find_animation_player(root_n)
	if ap != null:
		for anim_name in ap.get_animation_list():
			var anim: Animation = ap.get_animation(anim_name)
			if anim != null:
				anim.loop_mode = Animation.LOOP_LINEAR

	_set_owner_recursive(root_n, root_n)
	var packed := PackedScene.new()
	if packed.pack(root_n) != OK:
		root_n.free()
		return null
	root_n.free()
	_pedestrian_glb_cache = packed
	return packed


# -----------------------------------------------------------------------------
# Public Configuration, Living Culture Context & Telemetry API
# -----------------------------------------------------------------------------

func set_player_creature_context(
	is_first_discovery: bool,
	species_name: String,
	raid_active: bool = false,
	city_id: String = ""
) -> void:
	_player_is_first_discovery = is_first_discovery
	_player_species_name = species_name.strip_edges()
	_raid_active = raid_active
	if not city_id.strip_edges().is_empty():
		var norm := _normalize_city_id(city_id)
		if not norm.is_empty():
			_city_id = norm


func set_city_id(city_id: String) -> void:
	var norm := _normalize_city_id(city_id)
	if not norm.is_empty():
		_city_id = norm


func get_city_id() -> String:
	return _city_id


func set_player_position(pos: Vector3) -> void:
	_last_player_pos = Vector3(pos.x, 0.0, pos.z)
	_has_player_pos = true


func get_photographing_count() -> int:
	var c: int = 0
	for ag in agents:
		if int(ag["state"]) == PedState.PHOTOGRAPH:
			c += 1
	return c


func get_spectating_count() -> int:
	var c: int = 0
	for ag in agents:
		if int(ag["state"]) == PedState.SPECTATE:
			c += 1
	return c


func get_active_speech_bubble_count() -> int:
	var c: int = 0
	for ag in agents:
		var br: Node3D = ag.get("bubble_root", null)
		if br != null and is_instance_valid(br) and br.visible:
			c += 1
	return c


func get_active_speech_bubbles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(agents.size()):
		var ag: Dictionary = agents[i]
		var br: Node3D = ag.get("bubble_root", null)
		var bl: Label3D = ag.get("bubble_label", null)
		if br != null and is_instance_valid(br) and br.visible and bl != null and is_instance_valid(bl):
			out.append({
				"agent_index": i,
				"text": bl.text,
				"kind": String(ag.get("bubble_kind", "")),
				"remaining_s": float(ag.get("bubble_timer", 0.0)),
			})
	return out


func set_obstacles(
	circles: Array,
	building_footprints: Array = [],
	plaza_center: Vector3 = Vector3.ZERO
) -> void:
	_obstacles.clear()
	for c in circles:
		if typeof(c) == TYPE_DICTIONARY and c.has("center_xz") and c.has("radius_m"):
			_obstacles.append({
				"center_xz": c["center_xz"] as Vector2,
				"radius_m": float(c["radius_m"]),
			})
	_building_footprints.clear()
	for fp in building_footprints:
		if fp is PackedVector2Array:
			_building_footprints.append(fp as PackedVector2Array)
	if plaza_center != Vector3.ZERO:
		_crowd_center = plaza_center
	_obstacles_synced = true


func _ensure_obstacles_loaded() -> void:
	if _obstacles_synced:
		return
	var p := get_parent()
	if p != null:
		var loader := p.get_node_or_null("NYCChunkLoader")
		if loader != null and loader.has_method("get_obstacle_circles"):
			var circles: Array = loader.call("get_obstacle_circles")
			var bldgs: Array = loader.call("get_building_footprints_world") if loader.has_method("get_building_footprints_world") else []
			set_obstacles(circles, bldgs, _crowd_center)
			return
	# Fallback default Washington Square Fountain + Arch pier safety obstacles
	_obstacles = [
		{"center_xz": Vector2(0.0, 0.0), "radius_m": 5.0},
		{"center_xz": Vector2(14.5, -49.5), "radius_m": 3.4},
		{"center_xz": Vector2(25.0, -42.8), "radius_m": 3.4},
	]
	_obstacles_synced = true


func spawn_crowd(count: int = DEFAULT_PEDESTRIAN_COUNT, center: Vector3 = Vector3.ZERO, ignore_m1_cap: bool = false) -> void:
	clear_crowd()
	_crowd_center = center
	_ensure_obstacles_loaded()

	# Auto-infer city_id from node name when not explicitly overridden
	var inferred_city := _normalize_city_id(name)
	if not inferred_city.is_empty():
		_city_id = inferred_city

	var clamped_count: int = maxi(count, 0) if ignore_m1_cap else clampi(count, 0, MAX_M1_PEDESTRIANS)
	var packed_glb := _load_pedestrian_packed_scene()

	for i in range(clamped_count):
		var angle: float = (float(i) / float(maxi(clamped_count, 1))) * TAU + 0.22
		var radius: float = 10.8 + float(i % 3) * 5.2
		var start_pos := _resolve_clear_position(
			center + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
		)

		var root := Node3D.new()
		root.name = "Pedestrian_%02d" % i
		root.position = Vector3(start_pos.x, 0.0, start_pos.z)

		var target_height: float = 1.64 + float(i % 5) * 0.04
		var coat_col: Color = COAT_PALETTE[i % COAT_PALETTE.size()]
		var agent_visual := _build_pedestrian_visual(root, i, packed_glb, target_height, coat_col)
		var phone_nodes := _build_camera_phone_prop(root, target_height)
		var bubble_nodes := _build_speech_bubble(root, target_height)
		add_child(root)

		var wp_angle: float = angle + 0.85
		var waypoint := _resolve_clear_position(
			center + Vector3(cos(wp_angle) * radius, 0.0, sin(wp_angle) * radius)
		)
		var init_dir := (waypoint - start_pos)
		init_dir.y = 0.0
		var init_vel := init_dir.normalized() * 1.45 if init_dir.length_squared() > 0.01 else Vector3(1.45, 0.0, 0.0)
		var init_clip: String = String((agent_visual.get("clips", {}) as Dictionary).get("walk", ""))

		var ag: Dictionary = {
			"node": root,
			"state": PedState.STROLL,
			"pos": Vector3(start_pos.x, 0.0, start_pos.z),
			"vel": init_vel,
			"yaw": atan2(init_vel.x, init_vel.z),
			"waypoint": waypoint,
			"home_radius": radius,
			"phase": float(i) * 0.91,
			"spectate_timer": 0.0,
			"spectate_slot": i,
			"active_clip": init_clip,
			# First-Discovery Street Photography state
			"photo_timer": 0.0,
			"photo_duration": 4.0,
			"photo_cooldown": 0.0,
			"photo_flash_fired": false,
			"photo_flash_timer": 0.0,
			"phone_rig": phone_nodes["rig"],
			"shutter_flash": phone_nodes["flash"],
			"shutter_flash_mat": phone_nodes["flash_mat"],
			# Floating micro-bubble & city rumor state
			"bubble_root": bubble_nodes["root"],
			"bubble_label": bubble_nodes["label"],
			"bubble_backdrop": bubble_nodes["backdrop"],
			"bubble_backdrop_mat": bubble_nodes["backdrop_mat"],
			"bubble_timer": 0.0,
			"bubble_kind": "",
		}
		for k in agent_visual.keys():
			ag[k] = agent_visual[k]
		agents.append(ag)


func _build_pedestrian_visual(
	root: Node3D,
	idx: int,
	packed_glb: PackedScene,
	target_height: float,
	coat_col: Color
) -> Dictionary:
	if packed_glb != null:
		var inst := packed_glb.instantiate() as Node3D
		if inst != null:
			inst.name = "RiggedNewYorker"
			root.add_child(inst)

			var meshes: Array[MeshInstance3D] = []
			_collect_meshes(inst, meshes)

			# Ground feet cleanly to y = 0.0 and normalize human height naturally
			var aabb := _compute_local_aabb(inst, meshes)
			var scale_f: float = 1.0
			var base_y: float = 0.0
			if aabb.size.y > 0.05:
				scale_f = target_height / aabb.size.y
				inst.scale = Vector3.ONE * scale_f
				base_y = -aabb.position.y * scale_f
				inst.position.y = base_y

			# Apply per-pedestrian wardrobe + skin/hair variation while preserving PBR textures
			_apply_pedestrian_variation(meshes, idx, coat_col)

			var ap := _find_animation_player(inst)
			var clips := _map_animation_clips(ap)
			if ap != null and not String(clips.get("walk", "")).is_empty():
				var wclip: String = String(clips["walk"])
				ap.play(wclip)
				var wanim := ap.get_animation(wclip)
				var wlen: float = wanim.length if wanim != null and wanim.length > 0.1 else 1.0
				ap.seek(fmod(float(idx) * 0.27, wlen), true)

			var skel := _find_skeleton(inst)
			return {
				"uses_glb": true,
				"visual_root": inst,
				"visual_base_y": base_y,
				"anim_player": ap,
				"clips": clips,
				"skeleton": skel,
				"bone_indices": _find_limb_bones(skel),
			}

	# Grounded articulated low-poly fallback (100% procedural ArrayMesh - ZERO raw primitives!)
	return _build_articulated_fallback(root, idx, target_height, coat_col)


func _build_articulated_fallback(
	root: Node3D,
	idx: int,
	target_height: float,
	coat_col: Color
) -> Dictionary:
	var s: float = target_height / 1.72
	var rig := Node3D.new()
	rig.name = "ArticulatedNewYorker"
	rig.scale = Vector3.ONE * s
	root.add_child(rig)

	var coat_mat := StandardMaterial3D.new()
	coat_mat.albedo_color = coat_col
	coat_mat.roughness = 0.86

	var trouser_mat := StandardMaterial3D.new()
	trouser_mat.albedo_color = Color("#2F353C") if idx % 2 == 0 else Color("#46423D")
	trouser_mat.roughness = 0.88

	var shoe_mat := StandardMaterial3D.new()
	shoe_mat.albedo_color = Color("#242220")
	shoe_mat.roughness = 0.65

	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = SKIN_PALETTE[idx % SKIN_PALETTE.size()]
	skin_mat.roughness = 0.72

	var hair_mat := StandardMaterial3D.new()
	hair_mat.albedo_color = HAIR_PALETTE[idx % HAIR_PALETTE.size()]
	hair_mat.roughness = 0.82

	var scarf_mat := StandardMaterial3D.new()
	scarf_mat.albedo_color = SCARF_PALETTE[idx % SCARF_PALETTE.size()]
	scarf_mat.roughness = 0.90

	var leg_mesh := _build_cylinder_array_mesh(0.075, 0.056, 0.70, 8)
	var shoe_mesh := _build_box_array_mesh(Vector3(0.11, 0.08, 0.21))
	var sleeve_mesh := _build_cylinder_array_mesh(0.056, 0.044, 0.46, 8)
	var hand_mesh := _build_box_array_mesh(Vector3(0.075, 0.085, 0.075))

	# Hip-pivoting articulated legs planted firmly at y = 0.0
	var leg_pivots: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.name = "LegPivot_%s" % ("L" if side < 0.0 else "R")
		hip.position = Vector3(side * 0.105, 0.78, 0.0)
		rig.add_child(hip)

		var leg_mi := MeshInstance3D.new()
		leg_mi.mesh = leg_mesh
		leg_mi.position = Vector3(0.0, -0.35, 0.0)
		leg_mi.material_override = trouser_mat
		hip.add_child(leg_mi)

		var shoe_mi := MeshInstance3D.new()
		shoe_mi.mesh = shoe_mesh
		shoe_mi.position = Vector3(0.0, -0.74, 0.04)
		shoe_mi.material_override = shoe_mat
		hip.add_child(shoe_mi)

		leg_pivots.append(hip)

	var torso_pivot := Node3D.new()
	torso_pivot.name = "TorsoPivot"
	torso_pivot.position = Vector3(0.0, 0.78, 0.0)
	rig.add_child(torso_pivot)

	var coat_mi := MeshInstance3D.new()
	coat_mi.mesh = _build_cylinder_array_mesh(0.165, 0.215, 0.62, 8)
	coat_mi.position = Vector3(0.0, 0.30, 0.0)
	coat_mi.scale = Vector3(1.12, 1.0, 0.78)
	coat_mi.material_override = coat_mat
	torso_pivot.add_child(coat_mi)

	var scarf_mi := MeshInstance3D.new()
	scarf_mi.mesh = _build_cylinder_array_mesh(0.125, 0.145, 0.10, 8)
	scarf_mi.position = Vector3(0.0, 0.61, 0.0)
	scarf_mi.material_override = scarf_mat
	torso_pivot.add_child(scarf_mi)

	if idx % 2 == 0:
		var bag_mi := MeshInstance3D.new()
		bag_mi.mesh = _build_box_array_mesh(Vector3(0.24, 0.28, 0.12))
		bag_mi.position = Vector3(0.0, 0.34, -0.17)
		bag_mi.material_override = scarf_mat
		torso_pivot.add_child(bag_mi)

	var arm_pivots: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var sh := Node3D.new()
		sh.name = "ArmPivot_%s" % ("L" if side < 0.0 else "R")
		sh.position = Vector3(side * 0.22, 0.54, 0.0)
		torso_pivot.add_child(sh)

		var sleeve_mi := MeshInstance3D.new()
		sleeve_mi.mesh = sleeve_mesh
		sleeve_mi.position = Vector3(0.0, -0.23, 0.0)
		sleeve_mi.material_override = coat_mat
		sh.add_child(sleeve_mi)

		var hand_mi := MeshInstance3D.new()
		hand_mi.mesh = hand_mesh
		hand_mi.position = Vector3(0.0, -0.49, 0.0)
		hand_mi.material_override = skin_mat
		sh.add_child(hand_mi)

		arm_pivots.append(sh)

	var head_mi := MeshInstance3D.new()
	head_mi.mesh = _build_cylinder_array_mesh(0.105, 0.092, 0.22, 8)
	head_mi.position = Vector3(0.0, 0.76, 0.01)
	head_mi.material_override = skin_mat
	torso_pivot.add_child(head_mi)

	var hair_mi := MeshInstance3D.new()
	hair_mi.mesh = _build_cylinder_array_mesh(0.095 if idx % 3 == 0 else 0.112, 0.118, 0.12, 8)
	hair_mi.position = Vector3(0.0, 0.87, -0.005)
	hair_mi.material_override = scarf_mat if idx % 3 == 0 else hair_mat
	torso_pivot.add_child(hair_mi)

	return {
		"uses_glb": false,
		"visual_root": rig,
		"visual_base_y": 0.0,
		"torso_pivot": torso_pivot,
		"leg_l": leg_pivots[0],
		"leg_r": leg_pivots[1],
		"arm_l": arm_pivots[0],
		"arm_r": arm_pivots[1],
	}


func _build_camera_phone_prop(root: Node3D, target_height: float) -> Dictionary:
	var phone_rig := Node3D.new()
	phone_rig.name = "PhotoPhoneRig"
	phone_rig.position = Vector3(0.22, target_height * 0.77, 0.34)
	phone_rig.visible = false
	root.add_child(phone_rig)

	var phone_mat := StandardMaterial3D.new()
	phone_mat.albedo_color = Color("#1B212C")
	phone_mat.metallic = 0.65
	phone_mat.roughness = 0.28
	phone_mat.emission_enabled = true
	phone_mat.emission = Color("#58B8FF")
	phone_mat.emission_energy_multiplier = 0.45

	var phone_mi := MeshInstance3D.new()
	phone_mi.name = "SculptedPhone"
	phone_mi.mesh = _get_phone_array_mesh()
	phone_mi.material_override = phone_mat
	phone_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	phone_rig.add_child(phone_mi)

	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	flash_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	flash_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	flash_mat.albedo_color = Color(1.0, 0.98, 0.88, 0.96)
	flash_mat.emission_enabled = true
	flash_mat.emission = Color(1.0, 0.96, 0.80)
	flash_mat.emission_energy_multiplier = 3.8

	var flash_mi := MeshInstance3D.new()
	flash_mi.name = "ShutterFlashGlint"
	flash_mi.mesh = _get_shutter_flash_array_mesh()
	flash_mi.material_override = flash_mat
	flash_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash_mi.position = Vector3(0.0, 0.03, 0.04)
	flash_mi.visible = false
	phone_rig.add_child(flash_mi)

	return {
		"rig": phone_rig,
		"flash": flash_mi,
		"flash_mat": flash_mat,
	}


func _build_speech_bubble(root: Node3D, target_height: float) -> Dictionary:
	var b_root := Node3D.new()
	b_root.name = "StreetSpeechBubble"
	b_root.position = Vector3(0.0, target_height + 0.34, 0.0)
	b_root.visible = false
	root.add_child(b_root)

	var bg_mat := StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bg_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bg_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	bg_mat.albedo_color = Color(0.05, 0.07, 0.11, 0.82)
	bg_mat.render_priority = -1

	var bg_mi := MeshInstance3D.new()
	bg_mi.name = "SpeechBackdrop"
	bg_mi.mesh = _get_bubble_pill_array_mesh()
	bg_mi.material_override = bg_mat
	bg_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b_root.add_child(bg_mi)

	var lbl := Label3D.new()
	lbl.name = "SpeechLabel"
	lbl.text = ""
	lbl.font = ScanmonDS.font_face(ScanmonDS.Face.MONO_MEDIUM)
	lbl.font_size = 18
	lbl.pixel_size = 0.0038
	lbl.modulate = Color("#F6F3EC")
	lbl.outline_size = 8
	lbl.outline_modulate = Color(0.05, 0.07, 0.11, 0.96)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.shaded = false
	lbl.render_priority = 1
	b_root.add_child(lbl)

	return {
		"root": b_root,
		"label": lbl,
		"backdrop": bg_mi,
		"backdrop_mat": bg_mat,
	}


func clear_crowd() -> void:
	var free_now: bool = not is_inside_tree()
	for ag in agents:
		var n: Node = ag["node"]
		if is_instance_valid(n):
			if free_now:
				if n.get_parent() != null:
					n.get_parent().remove_child(n)
				n.free()
			else:
				n.queue_free()
	agents.clear()


# -----------------------------------------------------------------------------
# Backward-Compatible Crowd Simulation Step
# Supports BOTH:
#   - Legacy 3-arg: step_crowd(delta, combat_origin: Vector3, combat_active: bool)
#   - Enhanced 4-arg: step_crowd(delta, player_pos: Vector3, combat_focus: Vector3, combat_active: bool)
# -----------------------------------------------------------------------------

func step_crowd(
	delta: float,
	pos_or_combat: Vector3,
	combat_active_or_focus: Variant = false,
	combat_active_4th: bool = false
) -> Dictionary:
	_ensure_obstacles_loaded()
	var dt: float = minf(maxf(delta, 0.0), 0.05)
	_sim_time += dt

	var player_pos: Vector3
	var combat_origin: Vector3
	var combat_active: bool
	if typeof(combat_active_or_focus) == TYPE_VECTOR3:
		player_pos = Vector3(pos_or_combat.x, 0.0, pos_or_combat.z)
		_last_player_pos = player_pos
		_has_player_pos = true
		var cf := combat_active_or_focus as Vector3
		combat_origin = Vector3(cf.x, 0.0, cf.z)
		combat_active = combat_active_4th
	else:
		combat_origin = Vector3(pos_or_combat.x, 0.0, pos_or_combat.z)
		combat_active = bool(combat_active_or_focus)
		if _has_player_pos:
			player_pos = _last_player_pos
		else:
			player_pos = combat_origin

	var state_counts := {"stroll": 0, "flee": 0, "spectate": 0, "photograph": 0, "social": 0, "busker": 0}
	var n_agents: int = agents.size()
	if n_agents == 0:
		return state_counts

	if _court_ring_active and combat_active:
		combat_origin = _court_ring_center
	var flee_r: float = (_court_ring_radius + 0.5) if (_court_ring_active and combat_active) else (RAID_FLEE_TRIGGER_RADIUS if _raid_active else FLEE_TRIGGER_RADIUS)
	var spec_min: float = (_court_ring_radius + 1.8) if (_court_ring_active and combat_active) else (RAID_SPECTATE_MIN_RADIUS if _raid_active else SPECTATE_MIN_RADIUS)
	var spec_max: float = (_court_ring_radius + 4.8) if (_court_ring_active and combat_active) else (RAID_SPECTATE_MAX_RADIUS if _raid_active else SPECTATE_MAX_RADIUS)

	# Count active photographers before transitioning new ones
	var active_photographers: int = 0
	for ag0 in agents:
		if int(ag0["state"]) == PedState.PHOTOGRAPH:
			active_photographers += 1

	# Count active speech bubbles (strict low-clutter cap <= MAX_CONCURRENT_SPEECH_BUBBLES)
	var active_bubble_count: int = 0
	for ag_b in agents:
		if float(ag_b["bubble_timer"]) > 0.0:
			active_bubble_count += 1

	# Compute spectator arc base orientation (semi-circle facing combat_origin from crowd side)
	var spectator_indices: Array[int] = []
	if combat_active:
		for si in range(n_agents):
			var st_s: int = int(agents[si]["state"])
			var sp_s: Vector3 = agents[si]["pos"] as Vector3
			var d_s: float = Vector2(sp_s.x - combat_origin.x, sp_s.z - combat_origin.z).length()
			if st_s == PedState.SPECTATE or (st_s == PedState.STROLL and d_s <= SPECTATE_ATTRACT_RADIUS):
				spectator_indices.append(si)

	var arc_base_vec: Vector3 = _crowd_center - combat_origin
	arc_base_vec.y = 0.0
	var arc_base_ang: float = atan2(arc_base_vec.z, arc_base_vec.x) if arc_base_vec.length_squared() > 0.25 else 0.0

	for i in range(n_agents):
		var ag: Dictionary = agents[i]
		var pos: Vector3 = ag["pos"] as Vector3
		pos.y = 0.0
		var st: int = int(ag["state"])

		ag["photo_cooldown"] = maxf(0.0, float(ag["photo_cooldown"]) - dt)

		var to_combat: Vector3 = pos - combat_origin
		to_combat.y = 0.0
		var dist_combat: float = to_combat.length()

		var to_player: Vector3 = player_pos - pos
		to_player.y = 0.0
		var dist_player: float = to_player.length()

		# 1. State Machine Transitions
		if combat_active:
			if st == PedState.PHOTOGRAPH:
				_end_photograph_state(ag)
				active_photographers = maxi(0, active_photographers - 1)
				st = PedState.STROLL
			if st == PedState.SOCIAL_PAUSE or st == PedState.LISTEN_BUSKER:
				st = PedState.STROLL
			if dist_combat < flee_r:
				st = PedState.FLEE
				ag["spectate_timer"] = 4.0
			elif st == PedState.FLEE and dist_combat >= spec_min:
				st = PedState.SPECTATE
				ag["spectate_timer"] = 5.0
			elif st == PedState.STROLL and dist_combat <= SPECTATE_ATTRACT_RADIUS:
				st = PedState.SPECTATE
				ag["spectate_timer"] = 4.5
		else:
			if st == PedState.SPECTATE or st == PedState.FLEE:
				ag["spectate_timer"] = float(ag["spectate_timer"]) - dt
				if float(ag["spectate_timer"]) <= 0.0:
					st = PedState.STROLL
			elif st == PedState.SOCIAL_PAUSE or st == PedState.LISTEN_BUSKER:
				ag["social_pause_timer"] = float(ag.get("social_pause_timer", 0.0)) - dt
				if float(ag["social_pause_timer"]) <= 0.0:
					ag["social_cd"] = 10.0 + fmod(float(i) * 1.7, 7.0)
					st = PedState.STROLL
			elif st == PedState.PHOTOGRAPH:
				ag["photo_timer"] = float(ag["photo_timer"]) - dt
				if (
					not _player_is_first_discovery
					or _raid_active
					or dist_player > PHOTOGRAPH_ABORT_RADIUS
					or float(ag["photo_timer"]) <= 0.0
				):
					_end_photograph_state(ag)
					ag["photo_cooldown"] = PHOTOGRAPH_COOLDOWN_S
					active_photographers = maxi(0, active_photographers - 1)
					st = PedState.STROLL
			elif (
				st == PedState.STROLL
				and _player_is_first_discovery
				and not _raid_active
				and active_photographers < MAX_CONCURRENT_PHOTOGRAPHERS
				and float(ag["photo_cooldown"]) <= 0.0
				and dist_player <= PHOTOGRAPH_TRIGGER_RADIUS
				and dist_player >= 1.2
			):
				st = PedState.PHOTOGRAPH
				var dur_p: float = PHOTOGRAPH_DURATION_MIN_S + fmod(float(i) * 0.37, PHOTOGRAPH_DURATION_MAX_S - PHOTOGRAPH_DURATION_MIN_S)
				ag["photo_timer"] = dur_p
				ag["photo_duration"] = dur_p
				ag["photo_flash_fired"] = false
				ag["photo_flash_timer"] = 0.0
				_set_phone_visible(ag, true)
				active_photographers += 1
			elif st == PedState.STROLL:
				ag["social_cd"] = maxf(0.0, float(ag.get("social_cd", 4.0 + float(i) * 0.9)) - dt)
				if float(ag["social_cd"]) <= 0.0:
					# 1. Stop to enjoy a nearby live Street Busker if within 11m!
					var picked_busker := false
					for bspot in _busker_spots:
						var db: float = Vector2(pos.x - bspot.x, pos.z - bspot.z).length()
						if db >= 2.8 and db <= 11.5:
							st = PedState.LISTEN_BUSKER
							ag["social_focus"] = bspot
							ag["social_pause_timer"] = 6.5 + fmod(float(i) * 1.3, 4.0)
							picked_busker = true
							break
					# 2. Otherwise pause calmly to chat with a nearby pedestrian or enjoy the plaza!
					if not picked_busker and (i % 3 == 0):
						var partner_pos: Vector3 = pos + Vector3(sin(float(ag["yaw"])), 0.0, cos(float(ag["yaw"]))) * 2.0
						for j in range(n_agents):
							if j == i:
								continue
							var op: Vector3 = agents[j]["pos"] as Vector3
							var dp: float = Vector2(pos.x - op.x, pos.z - op.z).length()
							if dp >= 1.2 and dp <= 4.2:
								partner_pos = op
								break
						st = PedState.SOCIAL_PAUSE
						ag["social_focus"] = partner_pos
						ag["social_pause_timer"] = 4.2 + fmod(float(i) * 1.1, 3.2)

		# 2. State Desired Velocity & Living Street Culture Actions
		var desired_vel := Vector3.ZERO
		match st:
			PedState.STROLL:
				state_counts["stroll"] += 1
				var wp: Vector3 = ag["waypoint"] as Vector3
				var diff: Vector3 = wp - pos
				diff.y = 0.0
				if diff.length() < 1.35:
					var next_a: float = atan2(pos.z - _crowd_center.z, pos.x - _crowd_center.x) + 0.68
					var r: float = float(ag["home_radius"])
					ag["waypoint"] = _resolve_clear_position(
						_crowd_center + Vector3(cos(next_a) * r, 0.0, sin(next_a) * r)
					)
					diff = (ag["waypoint"] as Vector3) - pos
					diff.y = 0.0
				if diff.length_squared() > 0.001:
					desired_vel = diff.normalized() * 1.55

			PedState.FLEE:
				state_counts["flee"] += 1
				var away: Vector3 = to_combat.normalized() if dist_combat > 0.05 else Vector3(1.0, 0.0, 0.0)
				desired_vel = away * 4.3

			PedState.SPECTATE:
				state_counts["spectate"] += 1
				# Neat semi-circular spectator ring (7.5..11.5m around street duel; 13.5..18.5m around Kaiju!)
				var slot_pos_idx: int = spectator_indices.find(i)
				var total_spec: int = maxi(spectator_indices.size(), 1)
				if slot_pos_idx >= 0:
					var t_arc: float = 0.0 if total_spec <= 1 else (float(slot_pos_idx) / float(total_spec - 1)) * 2.0 - 1.0
					var slot_ang: float = arc_base_ang + t_arc * 1.85
					var slot_rad: float = clampf(spec_min + 0.55 + float(slot_pos_idx % 3) * 1.45, spec_min, spec_max)
					var ring_pt := combat_origin + Vector3(cos(slot_ang) * slot_rad, 0.0, sin(slot_ang) * slot_rad)
					var to_ring := ring_pt - pos
					to_ring.y = 0.0
					var d_ring: float = to_ring.length()
					if d_ring > 0.75:
						desired_vel = (to_ring / d_ring) * minf(2.6, d_ring * 1.8)
				else:
					if dist_combat < spec_min and dist_combat > 0.05:
						desired_vel = to_combat.normalized() * 2.3
					elif dist_combat > spec_max and dist_combat > 0.05:
						desired_vel = -to_combat.normalized() * 2.0

			PedState.PHOTOGRAPH:
				state_counts["photograph"] += 1
				desired_vel = Vector3.ZERO
				# Fire crisp camera shutter glint + First-Discovery micro-bubble!
				var elapsed_p: float = float(ag["photo_duration"]) - float(ag["photo_timer"])
				if not bool(ag["photo_flash_fired"]) and elapsed_p >= 0.75:
					ag["photo_flash_fired"] = true
					ag["photo_flash_timer"] = 0.22
					_set_shutter_flash_visible(ag, true, 1.0)
					if active_bubble_count < MAX_CONCURRENT_SPEECH_BUBBLES:
						var msg: String = _next_photo_bubble_text()
						_show_speech_bubble(ag, msg, "photo", 2.8)
						active_bubble_count += 1

			PedState.SOCIAL_PAUSE:
				state_counts["social"] += 1
				desired_vel = Vector3.ZERO

			PedState.LISTEN_BUSKER:
				state_counts["busker"] += 1
				var bfoc: Vector3 = ag.get("social_focus", pos) as Vector3
				var to_b: Vector3 = pos - bfoc
				to_b.y = 0.0
				var db2: float = to_b.length()
				if db2 > 5.4 and db2 > 0.1:
					desired_vel = -(to_b / db2) * 1.35
				elif db2 < 3.2 and db2 > 0.1:
					desired_vel = (to_b / db2) * 1.1
				else:
					desired_vel = Vector3.ZERO

		# Step shutter flash burst animation if firing
		if float(ag["photo_flash_timer"]) > 0.0:
			var ft: float = maxf(0.0, float(ag["photo_flash_timer"]) - dt)
			ag["photo_flash_timer"] = ft
			if ft <= 0.0:
				_set_shutter_flash_visible(ag, false, 0.0)
			else:
				_set_shutter_flash_visible(ag, true, ft / 0.22)

		# 3. Steering, Obstacle Avoidance & Grounded Movement
		var steer := desired_vel + _compute_avoidance_steering(pos, desired_vel, i)
		steer.y = 0.0
		var max_spd: float = (
			4.6 if st == PedState.FLEE
			else (2.6 if st == PedState.SPECTATE else (0.25 if st == PedState.PHOTOGRAPH else 1.85))
		)
		if steer.length() > max_spd:
			steer = steer.normalized() * max_spd

		var prev_vel: Vector3 = ag["vel"] as Vector3
		var vel: Vector3 = prev_vel.lerp(steer, clampf(dt * 8.0, 0.0, 1.0))
		if st == PedState.PHOTOGRAPH:
			vel = prev_vel.lerp(Vector3.ZERO, clampf(dt * 12.0, 0.0, 1.0))
		pos += vel * dt

		pos.x = clampf(pos.x, _crowd_center.x - 42.0, _crowd_center.x + 42.0)
		pos.z = clampf(pos.z, _crowd_center.z - 42.0, _crowd_center.z + 42.0)
		pos = _resolve_clear_position(pos)
		pos.y = 0.0

		var spd: float = Vector2(vel.x, vel.z).length()
		var phase_rate: float = (
			11.5 if st == PedState.FLEE
			else (7.2 if st == PedState.SPECTATE else (3.0 if st == PedState.PHOTOGRAPH else maxf(2.2, spd * 4.2)))
		)
		var phase: float = float(ag["phase"]) + dt * phase_rate
		ag["phase"] = phase
		ag["pos"] = pos
		ag["vel"] = vel
		ag["state"] = st

		# 4. Smooth Heading Orientation
		var yaw: float = float(ag["yaw"])
		if st == PedState.SPECTATE:
			var look_dir: Vector3 = combat_origin - pos
			look_dir.y = 0.0
			if look_dir.length_squared() > 0.01:
				yaw = lerp_angle(yaw, atan2(look_dir.x, look_dir.z), clampf(dt * 7.5, 0.0, 1.0))
		elif st == PedState.PHOTOGRAPH:
			if to_player.length_squared() > 0.01:
				yaw = lerp_angle(yaw, atan2(to_player.x, to_player.z), clampf(dt * 9.5, 0.0, 1.0))
		elif st == PedState.SOCIAL_PAUSE or st == PedState.LISTEN_BUSKER:
			var sfoc: Vector3 = ag.get("social_focus", pos) as Vector3
			var look_s: Vector3 = sfoc - pos
			look_s.y = 0.0
			if look_s.length_squared() > 0.02:
				yaw = lerp_angle(yaw, atan2(look_s.x, look_s.z), clampf(dt * 6.5, 0.0, 1.0))
		elif spd > 0.12:
			yaw = lerp_angle(yaw, atan2(vel.x, vel.z), clampf(dt * 9.0, 0.0, 1.0))
		ag["yaw"] = yaw

		var node: Node3D = ag["node"] as Node3D
		if is_instance_valid(node):
			# Feet strictly planted at y = 0.0 (NEVER floating!)
			node.position = Vector3(pos.x, 0.0, pos.z)
			node.rotation.y = yaw
			_animate_agent(ag, st, spd, phase)

		# 5. Step Floating Speech Bubble TTL & 16m Distance Fade
		_step_agent_speech_bubble(ag, dt, player_pos)

	# 6. Periodic Low-Clutter Duel Cheers & City/Kaiju Rumor Bubbles (<= 2 visible at once!)
	_step_crowd_chatter(dt, combat_active, player_pos, combat_origin)

	return state_counts


func _step_crowd_chatter(dt: float, combat_active: bool, player_pos: Vector3, combat_origin: Vector3) -> void:
	var active_count: int = 0
	for ag in agents:
		if float(ag["bubble_timer"]) > 0.0:
			active_count += 1
	if active_count >= MAX_CONCURRENT_SPEECH_BUBBLES:
		return

	if combat_active:
		_cheer_timer -= dt
		if _cheer_timer <= 0.0:
			_cheer_timer = CHEER_INTERVAL_S
			var cands: Array[int] = []
			for i in range(agents.size()):
				var ag: Dictionary = agents[i]
				if int(ag["state"]) != PedState.SPECTATE or float(ag["bubble_timer"]) > 0.0:
					continue
				var p: Vector3 = ag["pos"] as Vector3
				var d_ref: float = Vector2(p.x - player_pos.x, p.z - player_pos.z).length()
				if d_ref <= BUBBLE_MAX_DIST_M - 0.5:
					cands.append(i)
			if not cands.is_empty():
				var pick_i: int = cands[_cheer_cursor % cands.size()]
				var pool: PackedStringArray = RAID_CHEERS if _raid_active else DUEL_CHEERS
				var msg: String = pool[_cheer_cursor % pool.size()]
				_cheer_cursor += 1
				_show_speech_bubble(agents[pick_i], msg, "cheer", 2.6)
		return

	# Strolling authentic city / Kaiju rumor bubbles
	_rumor_timer -= dt
	if _rumor_timer <= 0.0:
		_rumor_timer = RUMOR_INTERVAL_S
		var ref_p: Vector3 = player_pos if _has_player_pos else combat_origin
		var stroll_cands: Array[int] = []
		for i in range(agents.size()):
			var ag: Dictionary = agents[i]
			if int(ag["state"]) != PedState.STROLL or float(ag["bubble_timer"]) > 0.0:
				continue
			var p: Vector3 = ag["pos"] as Vector3
			if Vector2(p.x - ref_p.x, p.z - ref_p.z).length() <= BUBBLE_MAX_DIST_M - 0.5:
				stroll_cands.append(i)
		if not stroll_cands.is_empty():
			var pick_s: int = stroll_cands[_rumor_cursor % stroll_cands.size()]
			var pool_arr: Array = CITY_RUMORS.get(_city_id, CITY_RUMORS["nyc_manhattan_lower"])
			var msg_r: String = String(pool_arr[_rumor_cursor % pool_arr.size()])
			if _raid_active:
				msg_r = RAID_CHEERS[_rumor_cursor % RAID_CHEERS.size()]
			_rumor_cursor += 1
			_show_speech_bubble(agents[pick_s], msg_r, "rumor", 3.6)


func _next_photo_bubble_text() -> String:
	var idx: int = _photo_bubble_cursor
	_photo_bubble_cursor += 1
	if idx % 3 == 2 and not _player_species_name.is_empty():
		return "WHOA! %s!" % _player_species_name.to_upper()
	return PHOTO_REACTIONS[idx % PHOTO_REACTIONS.size()]


func _show_speech_bubble(ag: Dictionary, text: String, kind: String, duration_s: float) -> void:
	var b_root: Node3D = ag.get("bubble_root", null)
	var lbl: Label3D = ag.get("bubble_label", null)
	var bg: MeshInstance3D = ag.get("bubble_backdrop", null)
	if b_root == null or lbl == null or not is_instance_valid(b_root) or not is_instance_valid(lbl):
		return
	lbl.text = text
	if kind == "photo":
		lbl.modulate = Color("#FFE680")
	elif kind == "cheer":
		lbl.modulate = Color("#6CE8FF")
	else:
		lbl.modulate = Color("#F6F3EC")
	if bg != null and is_instance_valid(bg):
		var w_scale: float = clampf(float(text.length()) * 0.056 + 0.34, 0.85, 2.35)
		bg.scale = Vector3(w_scale, 1.0, 1.0)
	ag["bubble_timer"] = duration_s
	ag["bubble_kind"] = kind
	# Street barks are cut: bare world text has no plate and reads under the type floor.
	b_root.visible = false


func _step_agent_speech_bubble(ag: Dictionary, dt: float, ref_pos: Vector3) -> void:
	var t: float = float(ag["bubble_timer"])
	var b_root: Node3D = ag.get("bubble_root", null)
	if b_root == null or not is_instance_valid(b_root):
		return
	if t <= 0.0:
		if b_root.visible:
			b_root.visible = false
		return

	t = maxf(0.0, t - dt)
	ag["bubble_timer"] = t
	if t <= 0.0:
		b_root.visible = false
		ag["bubble_kind"] = ""
		return

	var pos: Vector3 = ag["pos"] as Vector3
	var dist: float = Vector2(pos.x - ref_pos.x, pos.z - ref_pos.z).length()
	if dist > BUBBLE_MAX_DIST_M:
		b_root.visible = false
		return

	b_root.visible = true
	var dist_alpha: float = 1.0
	if dist > BUBBLE_FADE_START_M:
		dist_alpha = clampf(1.0 - (dist - BUBBLE_FADE_START_M) / maxf(BUBBLE_MAX_DIST_M - BUBBLE_FADE_START_M, 0.1), 0.0, 1.0)
	var time_alpha: float = clampf(t / 0.45, 0.0, 1.0)
	var alpha: float = dist_alpha * time_alpha

	var lbl: Label3D = ag.get("bubble_label", null)
	if lbl != null and is_instance_valid(lbl):
		var c := lbl.modulate
		lbl.modulate = Color(c.r, c.g, c.b, alpha)
		lbl.outline_modulate = Color(0.05, 0.07, 0.11, 0.96 * alpha)
	var bg_mat: StandardMaterial3D = ag.get("bubble_backdrop_mat", null)
	if bg_mat != null:
		bg_mat.albedo_color = Color(0.05, 0.07, 0.11, 0.82 * alpha)


func _end_photograph_state(ag: Dictionary) -> void:
	ag["photo_timer"] = 0.0
	ag["photo_flash_timer"] = 0.0
	_set_phone_visible(ag, false)
	_set_shutter_flash_visible(ag, false, 0.0)


func _set_phone_visible(ag: Dictionary, vis: bool) -> void:
	var rig: Node3D = ag.get("phone_rig", null)
	if rig != null and is_instance_valid(rig):
		rig.visible = vis


func _set_shutter_flash_visible(ag: Dictionary, vis: bool, intensity: float) -> void:
	var fl: MeshInstance3D = ag.get("shutter_flash", null)
	if fl != null and is_instance_valid(fl):
		fl.visible = vis
		if vis:
			var sc: float = 0.55 + (1.0 - intensity) * 1.15
			fl.scale = Vector3.ONE * sc
	var fm: StandardMaterial3D = ag.get("shutter_flash_mat", null)
	if fm != null and vis:
		fm.albedo_color = Color(1.0, 0.98, 0.88, clampf(intensity, 0.0, 1.0))


func _compute_avoidance_steering(pos: Vector3, desired_vel: Vector3, self_idx: int) -> Vector3:
	var avoid := Vector3.ZERO
	var p2 := Vector2(pos.x, pos.z)
	var ped_rad: float = 0.55

	# 1. Smooth radial + tangential repulsion from Fountain, Arch piers, planters, lamps, trees
	for obs in _obstacles:
		var c: Vector2 = obs["center_xz"]
		var r: float = float(obs["radius_m"]) + ped_rad
		var diff: Vector2 = p2 - c
		var dist: float = diff.length()
		var detect_r: float = r + 1.8
		if dist < detect_r and dist > 0.001:
			var nrm: Vector2 = diff / dist
			var weight: float = (detect_r - dist) / 1.8
			var tang := Vector2(-nrm.y, nrm.x)
			if desired_vel.x * tang.x + desired_vel.z * tang.y < 0.0:
				tang = -tang
			var push: Vector2 = nrm * (weight * 3.4) + tang * (weight * 1.9)
			avoid.x += push.x
			avoid.z += push.y

	# 2. Peer-to-peer pedestrian separation
	for j in range(agents.size()):
		if j == self_idx:
			continue
		var opos: Vector3 = agents[j]["pos"]
		var d2 := Vector2(pos.x - opos.x, pos.z - opos.z)
		var lsq: float = d2.length_squared()
		if lsq > 0.0001 and lsq < 1.96:
			var d: float = sqrt(lsq)
			var strength: float = (1.4 - d) * 2.2
			avoid.x += (d2.x / d) * strength
			avoid.z += (d2.y / d) * strength

	return avoid


func _resolve_clear_position(pos: Vector3) -> Vector3:
	var p2 := Vector2(pos.x, pos.z)
	var ped_rad: float = 0.48
	for _iter in range(2):
		for obs in _obstacles:
			var c: Vector2 = obs["center_xz"]
			var min_r: float = float(obs["radius_m"]) + ped_rad
			var diff: Vector2 = p2 - c
			var dist: float = diff.length()
			if dist < min_r:
				var dir: Vector2 = (diff / dist) if dist > 0.001 else Vector2(1.0, 0.0)
				p2 = c + dir * (min_r + 0.05)

		for ring in _building_footprints:
			if Geometry2D.is_point_in_polygon(p2, ring):
				var to_c: Vector2 = Vector2(_crowd_center.x, _crowd_center.z) - p2
				if to_c.length_squared() > 0.01:
					p2 += to_c.normalized() * 1.6
	return Vector3(p2.x, 0.0, p2.y)


func _animate_agent(ag: Dictionary, st: int, spd: float, phase: float) -> void:
	if bool(ag.get("uses_glb", false)):
		var ap: AnimationPlayer = ag.get("anim_player", null)
		var clips: Dictionary = ag.get("clips", {})
		var target_key := "idle"
		var speed_scale := 1.0
		match st:
			PedState.FLEE:
				target_key = "flee" if not String(clips.get("flee", "")).is_empty() else "walk"
				speed_scale = 1.65
			PedState.SPECTATE:
				if spd > 0.35:
					target_key = "walk"
					speed_scale = 1.18
				else:
					target_key = "spectate" if not String(clips.get("spectate", "")).is_empty() else "idle"
					speed_scale = 1.25
			PedState.PHOTOGRAPH:
				target_key = "idle"
				speed_scale = 0.85
			_:
				if spd > 0.18:
					target_key = "walk"
					speed_scale = clampf(spd / 1.45, 0.75, 1.45)
				else:
					target_key = "idle"
					speed_scale = 1.0

		var clip_name: String = String(clips.get(target_key, ""))
		if ap != null and not clip_name.is_empty():
			if String(ag.get("active_clip", "")) != clip_name:
				ap.play(clip_name, 0.18, speed_scale)
				ag["active_clip"] = clip_name
			else:
				ap.speed_scale = speed_scale

		# Expressive bone overlays for First-Discovery Photography (raised phone arm!) & Live Duel Cheering!
		var skel: Skeleton3D = ag.get("skeleton", null)
		var bones: Dictionary = ag.get("bone_indices", {})
		if skel != null and is_instance_valid(skel) and not bones.is_empty():
			if st == PedState.PHOTOGRAPH:
				var aim_r: float = -1.36 + sin(phase * 0.9) * 0.04
				if int(bones.get("arm_r", -1)) >= 0:
					skel.set_bone_pose_rotation(int(bones["arm_r"]), Quaternion(Vector3.RIGHT, aim_r))
				if int(bones.get("arm_l", -1)) >= 0:
					skel.set_bone_pose_rotation(int(bones["arm_l"]), Quaternion(Vector3.RIGHT, -0.35))
			elif st == PedState.SPECTATE and spd <= 0.35:
				var pump_l: float = -1.15 - absf(sin(phase * 1.4)) * 0.35
				var pump_r: float = -1.15 - absf(cos(phase * 1.4)) * 0.35
				if int(bones.get("arm_l", -1)) >= 0:
					skel.set_bone_pose_rotation(int(bones["arm_l"]), Quaternion(Vector3.RIGHT, pump_l))
				if int(bones.get("arm_r", -1)) >= 0:
					skel.set_bone_pose_rotation(int(bones["arm_r"]), Quaternion(Vector3.RIGHT, pump_r))
			elif ap == null or clip_name.is_empty():
				var swing: float = sin(phase) * (0.62 if st == PedState.FLEE else (0.38 if spd > 0.15 else 0.04))
				if int(bones.get("leg_l", -1)) >= 0:
					skel.set_bone_pose_rotation(int(bones["leg_l"]), Quaternion(Vector3.RIGHT, swing))
				if int(bones.get("leg_r", -1)) >= 0:
					skel.set_bone_pose_rotation(int(bones["leg_r"]), Quaternion(Vector3.RIGHT, -swing))
				if int(bones.get("arm_l", -1)) >= 0:
					skel.set_bone_pose_rotation(int(bones["arm_l"]), Quaternion(Vector3.RIGHT, -swing * 0.75))
				if int(bones.get("arm_r", -1)) >= 0:
					skel.set_bone_pose_rotation(int(bones["arm_r"]), Quaternion(Vector3.RIGHT, swing * 0.75))

		# Rhythmic cheering bounce on visual rig while spectating (keeping root.position.y strictly 0.0!)
		var v_root: Node3D = ag.get("visual_root", null)
		if v_root != null and is_instance_valid(v_root):
			var base_y: float = float(ag.get("visual_base_y", 0.0))
			if st == PedState.SPECTATE and spd <= 0.35:
				v_root.position.y = base_y + absf(sin(phase * 1.4)) * 0.055
			else:
				v_root.position.y = base_y
		return

	# Articulated non-GLB fallback limb animation (feet planted on ground!)
	var leg_l: Node3D = ag.get("leg_l", null)
	var leg_r: Node3D = ag.get("leg_r", null)
	var arm_l: Node3D = ag.get("arm_l", null)
	var arm_r: Node3D = ag.get("arm_r", null)
	var torso: Node3D = ag.get("torso_pivot", null)
	var stride: float = sin(phase) * (0.68 if st == PedState.FLEE else (0.42 if spd > 0.15 else 0.03))

	if leg_l != null:
		leg_l.rotation.x = 0.0 if st == PedState.PHOTOGRAPH else stride
	if leg_r != null:
		leg_r.rotation.x = 0.0 if st == PedState.PHOTOGRAPH else -stride
	if arm_l != null and arm_r != null:
		match st:
			PedState.FLEE:
				arm_l.rotation.x = -0.85 - stride * 0.75
				arm_r.rotation.x = -0.85 + stride * 0.75
				arm_l.rotation.z = 0.22
				arm_r.rotation.z = -0.22
			PedState.SPECTATE:
				var cheer: float = 0.5 + 0.5 * sin(phase * 1.35)
				arm_l.rotation.x = -1.15 - cheer * 0.35
				arm_r.rotation.x = -1.15 - (1.0 - cheer) * 0.35
				arm_l.rotation.z = 0.25
				arm_r.rotation.z = -0.25
			PedState.PHOTOGRAPH:
				arm_l.rotation.x = -0.28
				arm_r.rotation.x = -1.35 + sin(phase * 0.9) * 0.04
				arm_l.rotation.z = 0.08
				arm_r.rotation.z = -0.10
			_:
				arm_l.rotation.x = -stride * 0.65
				arm_r.rotation.x = stride * 0.65
				arm_l.rotation.z = 0.06
				arm_r.rotation.z = -0.06
	if torso != null:
		torso.rotation.x = 0.14 if st == PedState.FLEE else (0.04 if spd > 0.15 else 0.0)
		var bounce: float = absf(sin(phase * 1.4)) * 0.05 if st == PedState.SPECTATE else absf(sin(phase)) * (0.03 if spd > 0.15 else 0.01)
		torso.position.y = 0.78 + bounce


# -----------------------------------------------------------------------------
# Procedural ArrayMesh Builders (ZERO Raw Primitives!)
# -----------------------------------------------------------------------------

static func _get_phone_array_mesh() -> ArrayMesh:
	if _phone_mesh_cache != null:
		return _phone_mesh_cache
	# Sculpted handheld smartphone: chassis + slight camera module bump (100% ArrayMesh!)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	_append_box_tris(verts, norms, uvs, Vector3(0.0, 0.0, 0.0), Vector3(0.082, 0.148, 0.014))
	_append_box_tris(verts, norms, uvs, Vector3(-0.016, 0.042, 0.010), Vector3(0.032, 0.034, 0.008))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_phone_mesh_cache = am
	return am


static func _get_shutter_flash_array_mesh() -> ArrayMesh:
	if _flash_mesh_cache != null:
		return _flash_mesh_cache
	# 8-point optical starburst camera shutter flash quad (100% ArrayMesh!)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var spikes: int = 8
	var outer_r: float = 0.16
	var inner_r: float = 0.048
	var pts: Array[Vector3] = []
	for i in range(spikes * 2):
		var ang: float = (float(i) / float(spikes * 2)) * TAU
		var r: float = outer_r if (i % 2 == 0) else inner_r
		pts.append(Vector3(cos(ang) * r, sin(ang) * r, 0.0))
	var n_pts: int = pts.size()
	for i in range(n_pts):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % n_pts]
		verts.append(Vector3.ZERO)
		verts.append(a)
		verts.append(b)
		for _k in range(3):
			norms.append(Vector3(0.0, 0.0, 1.0))
		uvs.append(Vector2(0.5, 0.5))
		uvs.append(Vector2(0.5 + a.x / outer_r * 0.5, 0.5 - a.y / outer_r * 0.5))
		uvs.append(Vector2(0.5 + b.x / outer_r * 0.5, 0.5 - b.y / outer_r * 0.5))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_flash_mesh_cache = am
	return am


static func _get_bubble_pill_array_mesh() -> ArrayMesh:
	if _bubble_pill_mesh_cache != null:
		return _bubble_pill_mesh_cache
	# Chamfered dark obsidian translucent speech bubble pill (100% ArrayMesh!)
	var hw: float = 0.50
	var hh: float = 0.115
	var ch: float = 0.036
	var z: float = -0.02
	var ring: Array[Vector3] = [
		Vector3(-hw + ch,  hh, z),
		Vector3( hw - ch,  hh, z),
		Vector3( hw,       hh - ch, z),
		Vector3( hw,      -hh + ch, z),
		Vector3( hw - ch, -hh, z),
		Vector3(-hw + ch, -hh, z),
		Vector3(-hw,      -hh + ch, z),
		Vector3(-hw,       hh - ch, z),
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var center := Vector3(0.0, 0.0, z)
	for i in range(ring.size()):
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % ring.size()]
		verts.append(center)
		verts.append(b)
		verts.append(a)
		for _k in range(3):
			norms.append(Vector3(0.0, 0.0, 1.0))
		uvs.append(Vector2(0.5, 0.5))
		uvs.append(Vector2(0.5 + b.x, 0.5 - b.y))
		uvs.append(Vector2(0.5 + a.x, 0.5 - a.y))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_bubble_pill_mesh_cache = am
	return am


static func _append_box_tris(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	center: Vector3,
	size: Vector3
) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var faces: Array = [
		[Vector3(0, 0, 1),  Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0, 0, -1), Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz)],
		[Vector3(1, 0, 0),  Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz)],
		[Vector3(-1, 0, 0), Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz)],
		[Vector3(0, 1, 0),  Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)],
		[Vector3(0, -1, 0), Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz)],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var v0: Vector3 = center + (f[1] as Vector3)
		var v1: Vector3 = center + (f[2] as Vector3)
		var v2: Vector3 = center + (f[3] as Vector3)
		var v3: Vector3 = center + (f[4] as Vector3)
		verts.append(v0); verts.append(v1); verts.append(v2)
		verts.append(v0); verts.append(v2); verts.append(v3)
		for _k in range(6):
			norms.append(n)
		uvs.append(Vector2(0, 0)); uvs.append(Vector2(1, 0)); uvs.append(Vector2(1, 1))
		uvs.append(Vector2(0, 0)); uvs.append(Vector2(1, 1)); uvs.append(Vector2(0, 1))


static func _build_box_array_mesh(size: Vector3) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	_append_box_tris(verts, norms, uvs, Vector3.ZERO, size)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


static func _build_cylinder_array_mesh(top_r: float, bottom_r: float, height: float, segs: int = 8) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var hh: float = height * 0.5
	var top_c := Vector3(0.0, hh, 0.0)
	var bot_c := Vector3(0.0, -hh, 0.0)
	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var t0 := Vector3(c0 * top_r, hh, s0 * top_r)
		var t1 := Vector3(c1 * top_r, hh, s1 * top_r)
		var b0 := Vector3(c0 * bottom_r, -hh, s0 * bottom_r)
		var b1 := Vector3(c1 * bottom_r, -hh, s1 * bottom_r)
		var n0 := Vector3(c0, 0.0, s0).normalized()
		var n1 := Vector3(c1, 0.0, s1).normalized()
		# Side quad
		verts.append(b0); verts.append(b1); verts.append(t1)
		norms.append(n0); norms.append(n1); norms.append(n1)
		uvs.append(Vector2(0, 0)); uvs.append(Vector2(1, 0)); uvs.append(Vector2(1, 1))
		verts.append(b0); verts.append(t1); verts.append(t0)
		norms.append(n0); norms.append(n1); norms.append(n0)
		uvs.append(Vector2(0, 0)); uvs.append(Vector2(1, 1)); uvs.append(Vector2(0, 1))
		# Top cap
		verts.append(top_c); verts.append(t1); verts.append(t0)
		for _k in range(3):
			norms.append(Vector3.UP)
			uvs.append(Vector2(0.5, 0.5))
		# Bottom cap
		verts.append(bot_c); verts.append(b0); verts.append(b1)
		for _k in range(3):
			norms.append(Vector3.DOWN)
			uvs.append(Vector2(0.5, 0.5))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


static func _apply_pedestrian_variation(meshes: Array[MeshInstance3D], idx: int, coat_col: Color) -> void:
	var scarf_col: Color = SCARF_PALETTE[idx % SCARF_PALETTE.size()]
	var skin_col: Color = SKIN_PALETTE[idx % SKIN_PALETTE.size()]
	var hair_col: Color = HAIR_PALETTE[idx % HAIR_PALETTE.size()]
	var tinted_any := false
	for mi in meshes:
		if mi.mesh == null:
			continue
		var m_lower: String = mi.name.to_lower()
		for surf_i in range(mi.mesh.get_surface_count()):
			var base_mat := mi.get_active_material(surf_i)
			if not (base_mat is StandardMaterial3D):
				continue
			var mat_name: String = base_mat.resource_name.to_lower()
			var sm := base_mat as StandardMaterial3D
			if m_lower.contains("coat") or m_lower.contains("jacket") or mat_name.contains("coat") or mat_name.contains("jacket"):
				var dup := sm.duplicate() as StandardMaterial3D
				dup.albedo_color = coat_col if dup.albedo_texture == null else coat_col.lerp(Color.WHITE, 0.25)
				mi.set_surface_override_material(surf_i, dup)
				tinted_any = true
			elif mat_name.contains("sweater") or mat_name.contains("scarf"):
				var dup_s := sm.duplicate() as StandardMaterial3D
				dup_s.albedo_color = scarf_col
				mi.set_surface_override_material(surf_i, dup_s)
			elif mat_name.contains("skin"):
				var dup_k := sm.duplicate() as StandardMaterial3D
				dup_k.albedo_color = skin_col
				mi.set_surface_override_material(surf_i, dup_k)
			elif mat_name.contains("hair"):
				var dup_h := sm.duplicate() as StandardMaterial3D
				dup_h.albedo_color = hair_col
				mi.set_surface_override_material(surf_i, dup_h)
	if not tinted_any and not meshes.is_empty():
		var mi0: MeshInstance3D = meshes[0]
		if mi0.mesh != null and mi0.mesh.get_surface_count() > 0:
			var bm := mi0.get_active_material(0)
			if bm is StandardMaterial3D:
				var dup0 := (bm as StandardMaterial3D).duplicate() as StandardMaterial3D
				dup0.albedo_color = Color.WHITE.lerp(coat_col, 0.28)
				mi0.set_surface_override_material(0, dup0)


static func _map_animation_clips(ap: AnimationPlayer) -> Dictionary:
	var mapped: Dictionary = {"idle": "", "walk": "", "flee": "", "spectate": ""}
	if ap == null:
		return mapped
	var list := ap.get_animation_list()
	for raw_name in list:
		var low: String = String(raw_name).to_lower()
		if mapped["idle"] == "" and (low.contains("idle") or low.contains("stand") or low.contains("breath")):
			mapped["idle"] = String(raw_name)
		elif mapped["walk"] == "" and (low.contains("walk") or low.contains("stroll")):
			mapped["walk"] = String(raw_name)
		elif mapped["flee"] == "" and (low.contains("flee") or low.contains("run") or low.contains("sprint") or low.contains("jog")):
			mapped["flee"] = String(raw_name)
		elif mapped["spectate"] == "" and (low.contains("spectate") or low.contains("cheer") or low.contains("clap") or low.contains("wave")):
			mapped["spectate"] = String(raw_name)
	if mapped["walk"] == "" and list.size() > 0:
		mapped["walk"] = String(list[0])
	if mapped["idle"] == "":
		mapped["idle"] = mapped["walk"]
	if mapped["flee"] == "":
		mapped["flee"] = mapped["walk"]
	if mapped["spectate"] == "":
		mapped["spectate"] = mapped["idle"]
	return mapped


static func _find_limb_bones(skel: Skeleton3D) -> Dictionary:
	var out: Dictionary = {"leg_l": -1, "leg_r": -1, "arm_l": -1, "arm_r": -1}
	if skel == null:
		return out
	for bi in range(skel.get_bone_count()):
		var bn: String = skel.get_bone_name(bi).to_lower()
		var is_l := bn.ends_with(".l") or bn.ends_with("_l") or bn.contains("left")
		var is_r := bn.ends_with(".r") or bn.ends_with("_r") or bn.contains("right")
		if bn.contains("thigh") or bn.contains("upperleg") or bn.contains("upleg") or bn.contains("leg"):
			if is_l and int(out["leg_l"]) < 0:
				out["leg_l"] = bi
			elif is_r and int(out["leg_r"]) < 0:
				out["leg_r"] = bi
		elif bn.contains("upperarm") or bn.contains("uparm") or bn.contains("arm") or bn.contains("shoulder"):
			if is_l and int(out["arm_l"]) < 0:
				out["arm_l"] = bi
			elif is_r and int(out["arm_r"]) < 0:
				out["arm_r"] = bi
	return out


static func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_meshes(child, out)


static func _compute_local_aabb(root_n: Node3D, meshes: Array[MeshInstance3D]) -> AABB:
	var has_box := false
	var combined := AABB()
	var root_inv := root_n.transform.affine_inverse()
	for mi in meshes:
		if mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != root_n:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var local_aabb := mi.mesh.get_aabb()
		var corners: Array[Vector3] = [
			local_aabb.position,
			local_aabb.position + Vector3(local_aabb.size.x, 0, 0),
			local_aabb.position + Vector3(0, local_aabb.size.y, 0),
			local_aabb.position + Vector3(0, 0, local_aabb.size.z),
			local_aabb.position + Vector3(local_aabb.size.x, local_aabb.size.y, 0),
			local_aabb.position + Vector3(local_aabb.size.x, 0, local_aabb.size.z),
			local_aabb.position + Vector3(0, local_aabb.size.y, local_aabb.size.z),
			local_aabb.position + local_aabb.size,
		]
		for c in corners:
			var pt := root_inv * (xf * c)
			if not has_box:
				combined = AABB(pt, Vector3.ZERO)
				has_box = true
			else:
				combined = combined.expand(pt)
	return combined


static func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c in node.get_children():
		var found := _find_animation_player(c)
		if found != null:
			return found
	return null


static func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for c in node.get_children():
		var found := _find_skeleton(c)
		if found != null:
			return found
	return null
