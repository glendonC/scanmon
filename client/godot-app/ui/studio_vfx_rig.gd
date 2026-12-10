class_name StudioVFXRig
extends Node3D
# ui-system: unified
## Pre-allocated 3D studio preview VFX rig (extracted from InspectionScreen,).
## Every effect color is content: the move's channel color from the shared swatches, lifted for
## glow, with a secondary lerped toward DS.INK. Pet and metamorphosis use the warm and ally
## semantic hues. Materials are seeded from DS tokens and recolored each frame before showing.
## Processes only while an effect plays.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")

const ARC_COUNT: int = 3
const ARC_SEGS: int = 6
const RING_COUNT: int = 3
const RAY_COUNT: int = 4
const PARTICLE_COUNT: int = 18

var _arcs: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _rays: Array[Dictionary] = []
var _particles: Array[Dictionary] = []
var _ground_halo: MeshInstance3D = null
var _ground_halo_mat: StandardMaterial3D = null
var _star_flare: MeshInstance3D = null
var _star_flare_mat: StandardMaterial3D = null

var _active: bool = false
var _frozen: bool = false
var _elapsed: float = 0.0
var _duration: float = 1.0
var _channel: String = "Kinetic"
var _action_kind: String = "strike"
var _creature_h: float = 0.92
var _primary_col: Color = DS.SEM_BREAK
var _secondary_col: Color = DS.INK

func _ready() -> void:
	_build_pools()
	set_process(false)

func _build_pools() -> void:
	# Shared lightweight, razor-sharp geometric meshes (sleek, NEVER obscuring creature face!)
	var cyl_core := CylinderMesh.new()
	cyl_core.top_radius = 0.011
	cyl_core.bottom_radius = 0.011
	cyl_core.height = 1.0
	cyl_core.radial_segments = 6

	var cyl_halo := CylinderMesh.new()
	cyl_halo.top_radius = 0.028
	cyl_halo.bottom_radius = 0.028
	cyl_halo.height = 1.0
	cyl_halo.radial_segments = 6

	# 1. Pre-allocated 3 multi-segment jagged lightning/energy ribbons
	for a_i in range(ARC_COUNT):
		var arc_root := Node3D.new()
		arc_root.visible = false
		add_child(arc_root)

		var core_mat := StandardMaterial3D.new()
		core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		core_mat.albedo_color = DS.INK
		core_mat.emission_enabled = true
		core_mat.emission = DS.INK
		core_mat.emission_energy_multiplier = 4.2

		var halo_mat := StandardMaterial3D.new()
		halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_mat.albedo_color = DS.alpha(DS.SIGNAL, 0.52)
		halo_mat.emission_enabled = true
		halo_mat.emission = DS.SIGNAL
		halo_mat.emission_energy_multiplier = 2.6

		var core_segs: Array[MeshInstance3D] = []
		var halo_segs: Array[MeshInstance3D] = []
		for _s in range(ARC_SEGS):
			var cm := MeshInstance3D.new()
			cm.mesh = cyl_core
			cm.material_override = core_mat
			arc_root.add_child(cm)
			core_segs.append(cm)

			var hm := MeshInstance3D.new()
			hm.mesh = cyl_halo
			hm.material_override = halo_mat
			arc_root.add_child(hm)
			halo_segs.append(hm)

		_arcs.append({
			"root": arc_root,
			"core_segs": core_segs,
			"halo_segs": halo_segs,
			"core_mat": core_mat,
			"halo_mat": halo_mat,
			"jitter_t": 0.0,
			"seed": float(a_i) * 2.17 + 0.5,
		})

	# 2. Pre-allocated 3 sleek thin torus energy rings (crisp glowing bands, zero chunky donuts!)
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.945
	ring_mesh.outer_radius = 1.0
	ring_mesh.rings = 32
	ring_mesh.ring_segments = 6

	for r_i in range(RING_COUNT):
		var mi := MeshInstance3D.new()
		mi.mesh = ring_mesh
		var rmat := StandardMaterial3D.new()
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.albedo_color = DS.alpha(DS.SEM_BREAK, 0.78)
		rmat.emission_enabled = true
		rmat.emission = DS.SEM_BREAK
		rmat.emission_energy_multiplier = 2.5
		mi.material_override = rmat
		mi.visible = false
		add_child(mi)
		_rings.append({
			"node": mi,
			"mat": rmat,
			"delay": float(r_i) * 0.11,
			"tilt": Vector3(0.0, 0.0, 0.0),
		})

	# 3. Pre-allocated 4 crisp prismatic optical crystal rays + small focal starburst diamond
	var ray_mesh := CylinderMesh.new()
	ray_mesh.top_radius = 0.008
	ray_mesh.bottom_radius = 0.024
	ray_mesh.height = 1.0
	ray_mesh.radial_segments = 6

	for k_i in range(RAY_COUNT):
		var ray_mi := MeshInstance3D.new()
		ray_mi.mesh = ray_mesh
		var kmat := StandardMaterial3D.new()
		kmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		kmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		kmat.albedo_color = DS.alpha(DS.INK_2, 0.75)
		kmat.emission_enabled = true
		kmat.emission = DS.INK_2
		kmat.emission_energy_multiplier = 3.2
		ray_mi.material_override = kmat
		ray_mi.visible = false
		add_child(ray_mi)
		_rays.append({"node": ray_mi, "mat": kmat, "idx": k_i})

	_star_flare = MeshInstance3D.new()
	_star_flare.mesh = _make_octahedron_mesh(0.072)
	_star_flare_mat = StandardMaterial3D.new()
	_star_flare_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_star_flare_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_star_flare_mat.albedo_color = DS.alpha(DS.INK, 0.90)
	_star_flare_mat.emission_enabled = true
	_star_flare_mat.emission = DS.INK
	_star_flare_mat.emission_energy_multiplier = 3.4
	_star_flare.material_override = _star_flare_mat
	_star_flare.visible = false
	add_child(_star_flare)

	# 4. Pre-allocated 18 delicate sculpted diamond sparks / droplets / joyful pet glints
	var octa := _make_octahedron_mesh(0.026)
	for p_i in range(PARTICLE_COUNT):
		var pmi := MeshInstance3D.new()
		pmi.mesh = octa
		var pmat := StandardMaterial3D.new()
		pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pmat.albedo_color = DS.alpha(DS.SEM_BREAK, 0.95)
		pmat.emission_enabled = true
		pmat.emission = DS.SEM_BREAK
		pmat.emission_energy_multiplier = 2.6
		pmi.material_override = pmat
		pmi.visible = false
		add_child(pmi)
		var ang: float = (float(p_i) / float(PARTICLE_COUNT)) * TAU
		_particles.append({
			"node": pmi,
			"mat": pmat,
			"angle": ang,
			"elev": -0.20 + fmod(float(p_i) * 0.37, 0.85),
			"speed": 0.60 + fmod(float(p_i) * 0.29, 0.55),
			"spin": Vector3(2.4 + float(p_i % 3), 3.1 + float(p_i % 4), 1.9),
			"scale_bias": 0.72 + fmod(float(p_i) * 0.19, 0.55),
		})

	# 5. Whisper-thin ground energy halo ring beneath creature
	_ground_halo = MeshInstance3D.new()
	var g_ring := TorusMesh.new()
	g_ring.inner_radius = 0.49
	g_ring.outer_radius = 0.525
	g_ring.rings = 40
	g_ring.ring_segments = 6
	_ground_halo.mesh = g_ring
	_ground_halo.position = Vector3(0.0, 0.022, 0.0)
	_ground_halo_mat = StandardMaterial3D.new()
	_ground_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ground_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ground_halo_mat.albedo_color = DS.alpha(DS.SIGNAL, 0.56)
	_ground_halo_mat.emission_enabled = true
	_ground_halo_mat.emission = DS.SIGNAL
	_ground_halo_mat.emission_energy_multiplier = 2.6
	_ground_halo.material_override = _ground_halo_mat
	_ground_halo.visible = false
	add_child(_ground_halo)

func _make_octahedron_mesh(radius: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.0, radius * 1.25, 0.0)
	var bot := Vector3(0.0, -radius * 1.25, 0.0)
	var v0 := Vector3(radius, 0.0, 0.0)
	var v1 := Vector3(0.0, 0.0, radius)
	var v2 := Vector3(-radius, 0.0, 0.0)
	var v3 := Vector3(0.0, 0.0, -radius)
	var tris := [
		[top, v0, v1], [top, v1, v2], [top, v2, v3], [top, v3, v0],
		[bot, v1, v0], [bot, v2, v1], [bot, v3, v2], [bot, v0, v3],
	]
	for tri in tris:
		var n: Vector3 = ((tri[1] - tri[0]).cross(tri[2] - tri[0])).normalized()
		st.set_normal(n)
		st.add_vertex(tri[0])
		st.set_normal(n)
		st.add_vertex(tri[1])
		st.set_normal(n)
		st.add_vertex(tri[2])
	return st.commit()

func _channel_colors(ch: String, action_kind: String) -> Array[Color]:
	## [primary, secondary]: the channel's content color lifted for glow, and a pale tint of it.
	if action_kind == "pet":
		var warm: Color = DS.SEM_BREAK.lerp(DS.INK, 0.35)
		return [warm, warm.lerp(DS.INK, 0.55)]
	if action_kind == "metamorphosis":
		return [DS.SEM_BREAK.lerp(DS.INK, 0.15), DS.SEM_ALLY.lerp(DS.INK, 0.25)]
	var base: Color = UIKit.get_channel_color(ch).lightened(0.30)
	return [base, base.lerp(DS.INK, 0.72)]

func play_fx(channel: String, action_kind: String, creature_height: float = 0.92) -> void:
	_channel = channel
	_action_kind = action_kind
	_creature_h = clampf(creature_height, 0.55, 1.45)
	_elapsed = 0.0
	_frozen = false
	_active = true
	match action_kind:
		"pet":
			_duration = 1.15
		"strike":
			_duration = 0.86
		"special":
			_duration = 1.18
		"ultimate":
			_duration = 1.48
		"metamorphosis":
			_duration = 1.65
		_:
			_duration = 0.95
	var cols := _channel_colors(channel, action_kind)
	_primary_col = cols[0]
	_secondary_col = cols[1]
	_apply_frame(0.02)
	set_process(true)

func set_preview_snapshot(channel: String, action_kind: String, creature_height: float, normalized_t: float) -> void:
	play_fx(channel, action_kind, creature_height)
	_frozen = true
	set_process(false)
	_elapsed = clampf(normalized_t, 0.05, 0.92) * _duration
	_apply_frame(_elapsed / maxf(_duration, 0.01))

func stop_fx() -> void:
	_active = false
	_frozen = false
	_hide_all()
	set_process(false)

func _hide_all() -> void:
	for a in _arcs:
		(a["root"] as Node3D).visible = false
	for r in _rings:
		(r["node"] as MeshInstance3D).visible = false
	for k in _rays:
		(k["node"] as MeshInstance3D).visible = false
	for p in _particles:
		(p["node"] as MeshInstance3D).visible = false
	if _ground_halo != null:
		_ground_halo.visible = false
	if _star_flare != null:
		_star_flare.visible = false

func _process(delta: float) -> void:
	if not _active or _frozen:
		set_process(false)
		return
	_elapsed += delta
	if _elapsed >= _duration:
		_active = false
		_hide_all()
		set_process(false)
		return
	_apply_frame(clampf(_elapsed / maxf(_duration, 0.01), 0.0, 1.0))

func _place_segment(mi: MeshInstance3D, a: Vector3, b: Vector3, thickness: float) -> void:
	var diff := b - a
	var length := diff.length()
	if length < 0.002:
		mi.visible = false
		return
	mi.visible = true
	var mid := (a + b) * 0.5
	var dir := diff / length
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis := up_ref.cross(dir).normalized()
	var z_axis := dir.cross(x_axis).normalized()
	mi.global_transform = Transform3D(Basis(x_axis * thickness, dir * length, z_axis * thickness), to_global(mid))

func _apply_frame(t: float) -> void:
	_hide_all()
	var center_y: float = _creature_h * 0.52
	var is_ult: bool = (_action_kind == "ultimate")
	var is_meta: bool = (_action_kind == "metamorphosis")
	var is_pet: bool = (_action_kind == "pet")
	var intensity: float = 1.32 if is_meta else (1.25 if is_ult else (1.05 if _action_kind == "special" else 0.88))
	var fade_out: float = 1.0 - smoothstep(0.68, 1.0, t)
	var burst_t: float = clampf((t - (0.14 if is_ult else (0.06 if is_meta else 0.04))) / (0.86 if is_ult else (0.94 if is_meta else 0.96)), 0.0, 1.0)

	# 1. Whisper-thin Ground Studio Energy Halo (subtle on combat, radiant on metamorphosis)
	if _ground_halo != null and not is_pet and fade_out > 0.02:
		_ground_halo.visible = true
		var halo_s: float = (0.76 + burst_t * (1.12 if is_meta else (0.95 if is_ult else 0.68))) * (_creature_h / 0.92)
		_ground_halo.scale = Vector3(halo_s, 0.35, halo_s)
		_ground_halo.rotation.y = t * (4.6 if is_meta else 3.8)
		_ground_halo_mat.albedo_color = DS.alpha(_primary_col, (0.72 if is_meta else 0.58) * fade_out)
		_ground_halo_mat.emission = _primary_col

	# 2. Sleek Concentric Energy Rings framing silhouette cleanly (never obscuring face!)
	if not is_pet:
		var ring_use: int = RING_COUNT if (is_meta or is_ult or _channel == "Acoustic" or _channel == "Thermal") else 2
		for i in range(ring_use):
			var rd: Dictionary = _rings[i]
			var rt: float = clampf((burst_t - float(rd["delay"])) / 0.68, 0.0, 1.0)
			if rt <= 0.01 or rt >= 0.99:
				continue
			var rnode: MeshInstance3D = rd["node"]
			var rmat: StandardMaterial3D = rd["mat"]
			rnode.visible = true
			var r_fade: float = sin(rt * PI)
			var rad: float = (0.44 + rt * (0.76 if is_meta else (0.68 if is_ult else 0.54))) * (_creature_h / 0.90)
			var y_pos: float = 0.08 + float(i) * 0.14 * _creature_h
			if is_meta:
				# Ascending golden-emerald metamorphosis rings lifting cleanly around the creature!
				y_pos = 0.06 + rt * _creature_h * 0.90
				var dir_s: float = 1.0 if i % 2 == 0 else -1.0
				rnode.rotation = Vector3(0.08 * float(i), t * 4.2 * dir_s, -0.06 * dir_s)
			elif _channel == "Thermal":
				y_pos = 0.10 + rt * _creature_h * 0.72
				rnode.rotation = Vector3(0.06 * float(i), t * 3.6, -0.05 * float(i))
			elif _channel == "Fluid":
				y_pos = 0.05 + float(i) * 0.10
				rnode.rotation = Vector3(0.0, t * 2.4, 0.0)
			elif _channel == "Acoustic":
				rnode.rotation = Vector3(PI * 0.44, float(i) * 0.40, 0.0)
				y_pos = center_y * 0.75
			else:
				# Low-angled orbital halo framing feet/flanks so creature face stays 100% clear!
				rnode.rotation = Vector3(0.16 + float(i) * 0.20, t * 3.0 + float(i) * 1.1, -0.14 if i % 2 == 0 else 0.14)
			rnode.position = Vector3(0.0, y_pos, 0.06 * rt)
			rnode.scale = Vector3(rad, 0.30, rad)
			var rcol: Color = _primary_col.lerp(_secondary_col, 0.35 if i % 2 == 1 else 0.0)
			rmat.albedo_color = DS.alpha(rcol, 0.76 * r_fade)
			rmat.emission = rcol

	# 3. Razor-Sharp Jagged Lightning Ribbons framing silhouette & lancing forward!
	var show_arcs: bool = (not is_pet) and (_channel == "Electric" or is_ult or _channel == "Kinetic")
	if show_arcs and burst_t > 0.02 and fade_out > 0.05:
		var arc_total: int = ARC_COUNT if (_channel == "Electric" or is_ult) else 1
		var step_hash: float = floor(t * 22.0) * 1.73
		for a_i in range(arc_total):
			var ad: Dictionary = _arcs[a_i]
			var aroot: Node3D = ad["root"]
			aroot.visible = true
			var cmat: StandardMaterial3D = ad["core_mat"]
			var hmat: StandardMaterial3D = ad["halo_mat"]
			cmat.albedo_color = _secondary_col
			cmat.emission = _secondary_col
			hmat.albedo_color = DS.alpha(_primary_col, 0.56 * fade_out)
			hmat.emission = _primary_col

			var seed_v: float = float(ad["seed"]) + step_hash
			var p_start: Vector3
			var p_end: Vector3
			if a_i == 0:
				# Hero Arc Lance projecting cleanly forward & right of the snout!
				p_start = Vector3(0.08, center_y * 0.92, 0.36)
				p_end = Vector3(0.38 * intensity, center_y * 0.78, 0.98 * intensity)
			elif a_i == 1:
				# Crackling dorsal-coil to tail arc along upper back silhouette!
				p_start = Vector3(-0.18, _creature_h * 0.68, 0.02)
				p_end = Vector3(-0.56 * intensity, _creature_h * 0.76, -0.44 * intensity)
			else:
				# Grounding flank arc hugging lower studio floor!
				p_start = Vector3(0.28, _creature_h * 0.38, -0.05)
				p_end = Vector3(-0.48 * intensity, 0.08, 0.42 * intensity)

			var pts: Array[Vector3] = []
			for s in range(ARC_SEGS + 1):
				var f: float = float(s) / float(ARC_SEGS)
				var base_p: Vector3 = p_start.lerp(p_end, f)
				var env: float = sin(f * PI)
				var jx: float = sin(seed_v * 3.1 + float(s) * 4.7) * 0.11 * env
				var jy: float = cos(seed_v * 2.3 + float(s) * 5.9) * 0.10 * env
				var jz: float = sin(seed_v * 4.1 + float(s) * 3.3) * 0.08 * env
				pts.append(base_p + Vector3(jx, jy, jz))

			var csegs: Array = ad["core_segs"]
			var hsegs: Array = ad["halo_segs"]
			var thick: float = (0.85 + 0.25 * sin(burst_t * PI)) * fade_out
			for s in range(ARC_SEGS):
				_place_segment(csegs[s] as MeshInstance3D, pts[s], pts[s + 1], thick)
				_place_segment(hsegs[s] as MeshInstance3D, pts[s], pts[s + 1], thick * 1.15)

	# 4. Crisp Prismatic Crystal Rays + Small Offset Starburst Glint (Optical / Special / Ultimate / Metamorphosis)
	var show_rays: bool = (not is_pet) and (_channel == "Optical" or _action_kind == "special" or is_ult or is_meta)
	if show_rays and burst_t > 0.04 and fade_out > 0.05:
		var flare_env: float = sin(clampf(burst_t * 1.25, 0.0, 1.0) * PI)
		if _star_flare != null and flare_env > 0.04:
			_star_flare.visible = true
			# Placed at forward attack focal tip or metamorphosis crest crown, well clear of face!
			_star_flare.position = Vector3(0.0, _creature_h * 1.08, 0.14) if is_meta else Vector3(0.26, center_y * 0.84, 0.68)
			var fs: float = (0.56 + flare_env * 0.90) if is_meta else (0.48 + flare_env * (0.82 if is_ult else 0.56))
			_star_flare.scale = Vector3(fs, fs * 1.25, fs)
			_star_flare.rotation = Vector3(t * 4.0, t * 5.2, t * 3.1)
			_star_flare_mat.albedo_color = DS.alpha(_secondary_col, 0.92 * flare_env)
			_star_flare_mat.emission = _primary_col.lerp(DS.INK, 0.45)

		if _channel == "Optical" or is_ult or is_meta:
			for k_i in range(RAY_COUNT):
				var kd: Dictionary = _rays[k_i]
				var kmi: MeshInstance3D = kd["node"]
				var kmat: StandardMaterial3D = kd["mat"]
				kmi.visible = true
				var r_ang: float = float(k_i) * (TAU / float(RAY_COUNT)) + t * (2.4 if is_meta else 1.6)
				var r_len: float = (0.64 + 0.38 * flare_env) * intensity
				var origin_p := Vector3(0.0, center_y * 0.96, 0.0) if is_meta else Vector3(0.20, center_y * 0.84, 0.54)
				var tip_p := (
					origin_p + Vector3(cos(r_ang) * r_len * 0.86, 0.34 + 0.32 * flare_env, sin(r_ang) * r_len * 0.86)
					if is_meta
					else origin_p + Vector3(cos(r_ang) * r_len * 0.72, sin(r_ang) * r_len * 0.56, r_len * 0.48)
				)
				_place_segment(kmi, origin_p, tip_p, (0.95 if is_meta else 0.85) * flare_env)
				var ray_col: Color = _primary_col if k_i % 2 == 0 else _secondary_col
				kmat.albedo_color = DS.alpha(ray_col, 0.78 * flare_env)
				kmat.emission = ray_col

	# 5. Delicate Sculpted Sparks / Embers / Water Droplets / Charming Pet Sparkles / Metamorphosis Helix
	var active_particles: int = 10 if is_pet else (PARTICLE_COUNT if (is_ult or is_meta) else 12)
	for p_i in range(active_particles):
		var pd: Dictionary = _particles[p_i]
		var pmi: MeshInstance3D = pd["node"]
		var pmat: StandardMaterial3D = pd["mat"]
		var ang: float = float(pd["angle"])
		var spd: float = float(pd["speed"])
		var elev: float = float(pd["elev"])
		var sc_b: float = float(pd["scale_bias"])
		var pt: float = clampf(burst_t * (0.85 + spd * 0.40), 0.0, 1.0)
		if pt <= 0.01 or pt >= 0.99:
			continue
		pmi.visible = true
		var p_fade: float = sin(pt * PI)

		if is_meta:
			# Radiant ascending gold/emerald double-helix metamorphosis sparks!
			var helix_ang: float = ang + pt * 4.4 * (1.0 if p_i % 2 == 0 else -1.0)
			var r_m: float = (0.42 + sin(pt * PI) * 0.36 * spd) * (_creature_h / 0.90)
			var my: float = 0.08 + pt * (_creature_h * 1.24) + elev * 0.14
			pmi.position = Vector3(cos(helix_ang) * r_m, my, sin(helix_ang) * r_m)
			var sc_m: float = (0.76 + 0.48 * p_fade) * sc_b
			pmi.scale = Vector3(sc_m * 0.75, sc_m * 1.50, sc_m * 0.75)
			pmi.rotation = (pd["spin"] as Vector3) * pt * 3.2
			var mcol: Color = _primary_col if p_i % 3 != 0 else _secondary_col
			pmat.albedo_color = DS.alpha(mcol, 0.96 * p_fade)
			pmat.emission = mcol.lerp(DS.INK, 0.25)
		elif is_pet:
			# Delicate warm golden-rose star glints floating gently around the creature's ears/head!
			var orbit: float = ang + pt * 1.35
			var rad_p: float = (0.38 + 0.16 * sin(pt * PI * 0.7)) * (_creature_h / 0.90)
			var py: float = _creature_h * 0.54 + pt * 0.34 + elev * 0.16
			pmi.position = Vector3(cos(orbit) * rad_p, py, sin(orbit) * rad_p * 0.75)
			var sc_p: float = (0.68 + 0.38 * p_fade) * sc_b
			pmi.scale = Vector3(sc_p, sc_p * 1.18, sc_p * 0.55)
			pmi.rotation = Vector3(0.0, orbit + pt * 3.5, sin(pt * 6.0) * 0.20)
			var jcol: Color = _primary_col if p_i % 2 == 0 else _secondary_col
			pmat.albedo_color = DS.alpha(jcol, 0.95 * p_fade)
			pmat.emission = jcol
		elif _channel == "Fluid":
			var r_out: float = (0.28 + pt * 0.68 * spd) * intensity
			var arc_y: float = center_y + pt * (0.50 + elev * 0.25) - pt * pt * 0.74
			pmi.position = Vector3(cos(ang) * r_out, maxf(0.04, arc_y), sin(ang) * r_out + 0.16 * pt)
			var sc_f: float = (0.78 * p_fade + 0.22) * sc_b
			pmi.scale = Vector3(sc_f * 0.80, sc_f * 1.35, sc_f * 0.80)
			pmi.rotation = Vector3(pt * 5.0, ang, pt * 3.0)
			pmat.albedo_color = DS.alpha(_primary_col, 0.92 * p_fade)
			pmat.emission = _primary_col.lerp(DS.INK, 0.25)
		elif _channel == "Thermal":
			var sw_a: float = ang + pt * 3.0
			var r_th: float = (0.34 + pt * 0.44 * spd) * intensity
			pmi.position = Vector3(cos(sw_a) * r_th, 0.12 + pt * (_creature_h * 0.96 + elev * 0.20), sin(sw_a) * r_th)
			var sc_t: float = (0.82 * p_fade + 0.18) * sc_b
			pmi.scale = Vector3(sc_t, sc_t * 1.30, sc_t)
			pmi.rotation = (pd["spin"] as Vector3) * pt * 2.4
			var tcol: Color = _primary_col.lerp(_secondary_col, 1.0 - pt)
			pmat.albedo_color = DS.alpha(tcol, 0.95 * p_fade)
			pmat.emission = tcol
		else:
			# Crisp sleek outer sparks framing silhouette!
			var r_b: float = (0.34 + pt * 0.66 * spd) * intensity
			var by: float = center_y * 0.90 + elev * 0.34 * pt + sin(pt * PI) * 0.16
			pmi.position = Vector3(cos(ang) * r_b, maxf(0.06, by), sin(ang) * r_b + 0.18 * pt)
			var sc_k: float = (0.78 * p_fade + 0.18) * sc_b
			pmi.scale = Vector3(sc_k * 0.62, sc_k * 1.45, sc_k * 0.62)
			pmi.rotation = (pd["spin"] as Vector3) * pt * 2.8
			var kcol: Color = _primary_col if p_i % 3 != 0 else _secondary_col
			pmat.albedo_color = DS.alpha(kcol, 0.95 * p_fade)
			pmat.emission = kcol
