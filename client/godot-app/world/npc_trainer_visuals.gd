class_name NPCTrainerVisuals
extends RefCounted
## Flagship 22-Bone Named City NPC Rig Loader, District Kits, Materials & Nametags ().
##
## Extracted from `NYCNPCTrainers` to keep world AI/sparring cleanly separated from
## GLB loading, skeleton accessory attachment, Fresnel shading, and overhead 3D badges.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const HeroTrainerCtrl = preload("res://combat/trainer_controller.gd")
const PersonaCatalog = preload("res://world/npc_persona_catalog.gd")

const HERO_NPC_GLB_PATHS: PackedStringArray = [
	"res://assets/creatures/trainer/hero_trainer.glb",
]

static var _trainer_glb_cache: PackedScene = null
static var _trainer_glb_checked: bool = false
static var _npc_kit_cache: Dictionary = {}
static var _npc_shadow_mesh_cache: ArrayMesh = null
static var _npc_shadow_mat_cache: StandardMaterial3D = null


static func clear_caches() -> void:
	_trainer_glb_cache = null
	_trainer_glb_checked = false
	_npc_kit_cache.clear()
	_npc_shadow_mesh_cache = null
	_npc_shadow_mat_cache = null


static func build_nametag_pill_array_mesh(
	width: float,
	height: float,
	chamfer: float = 0.048,
	z_offset: float = -0.025
) -> ArrayMesh:
	var hw: float = width * 0.5
	var hh: float = height * 0.5
	var ch: float = minf(chamfer, minf(hw * 0.35, hh * 0.45))

	var ring: Array[Vector3] = [
		Vector3(-hw + ch,  hh, z_offset),
		Vector3( hw - ch,  hh, z_offset),
		Vector3( hw,       hh - ch, z_offset),
		Vector3( hw,      -hh + ch, z_offset),
		Vector3( hw - ch, -hh, z_offset),
		Vector3(-hw + ch, -hh, z_offset),
		Vector3(-hw,      -hh + ch, z_offset),
		Vector3(-hw,       hh - ch, z_offset),
	]

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var center := Vector3(0.0, 0.0, z_offset)
	var n_pts: int = ring.size()

	for i in range(n_pts):
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % n_pts]
		verts.append(center)
		verts.append(b)
		verts.append(a)
		for _k in range(3):
			norms.append(Vector3(0.0, 0.0, 1.0))
		uvs.append(Vector2(0.5, 0.5))
		uvs.append(Vector2(0.5 + b.x / maxf(width, 0.01), 0.5 - b.y / maxf(height, 0.01)))
		uvs.append(Vector2(0.5 + a.x / maxf(width, 0.01), 0.5 - a.y / maxf(height, 0.01)))

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func build_overhead_nametag(
	trainer_root: Node3D,
	trainer_name: String,
	species_name: String,
	accent_col: Color,
	height_m: float
) -> Dictionary:
	var font_med := ScanmonDS.font_face(ScanmonDS.Face.MONO_MEDIUM)
	var main_text := "%s · %s" % [trainer_name.to_upper(), species_name.to_upper()]

	var pill_w: float = clampf(float(maxi(main_text.length(), 13)) * 0.068 + 0.28, 1.18, 2.35)
	var pill_h: float = 0.36
	var backdrop_mat := StandardMaterial3D.new()
	backdrop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	backdrop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	backdrop_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	backdrop_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	backdrop_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	backdrop_mat.albedo_color = Color(0.05, 0.07, 0.11, 0.80)
	backdrop_mat.render_priority = -1

	var backdrop_mi := MeshInstance3D.new()
	backdrop_mi.name = "NametagBackdrop"
	backdrop_mi.mesh = build_nametag_pill_array_mesh(pill_w, pill_h, 0.05, -0.025)
	backdrop_mi.material_override = backdrop_mat
	backdrop_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	backdrop_mi.position = Vector3(0.0, height_m + 0.415, 0.0)
	trainer_root.add_child(backdrop_mi)

	var main_lbl := Label3D.new()
	main_lbl.name = "NametagMain"
	main_lbl.text = main_text
	main_lbl.font = font_med
	main_lbl.font_size = 24
	main_lbl.pixel_size = 0.0044
	main_lbl.modulate = Color.WHITE
	main_lbl.outline_size = 10
	main_lbl.outline_modulate = Color(0.05, 0.07, 0.11, 0.96)
	main_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	main_lbl.shaded = false
	main_lbl.no_depth_test = false
	main_lbl.render_priority = 1
	main_lbl.position = Vector3(0.0, height_m + 0.34, 0.0)
	trainer_root.add_child(main_lbl)

	var accent_lbl := Label3D.new()
	accent_lbl.name = "NametagAccent"
	accent_lbl.text = "◆ TRAINER"
	accent_lbl.font = font_med
	accent_lbl.font_size = 16
	accent_lbl.pixel_size = 0.0040
	accent_lbl.modulate = accent_col.lightened(0.24)
	accent_lbl.outline_size = 8
	accent_lbl.outline_modulate = Color(0.05, 0.07, 0.11, 0.96)
	accent_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	accent_lbl.shaded = false
	accent_lbl.no_depth_test = false
	accent_lbl.render_priority = 1
	accent_lbl.position = Vector3(0.0, height_m + 0.49, 0.0)
	trainer_root.add_child(accent_lbl)

	return {
		"main": main_lbl,
		"accent": accent_lbl,
		"backdrop": backdrop_mi,
		"backdrop_mat": backdrop_mat,
	}


static func build_floating_emote_label(parent_node: Node3D, col: Color) -> Label3D:
	var lbl := Label3D.new()
	lbl.name = "FloatingEmote"
	lbl.text = "♪"
	lbl.font = ScanmonDS.font_face(ScanmonDS.Face.MONO_MEDIUM)
	lbl.font_size = 28
	lbl.pixel_size = 0.0052
	lbl.modulate = col.lightened(0.32)
	lbl.outline_size = 7
	lbl.outline_modulate = Color(0.05, 0.07, 0.11, 0.92)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.shaded = false
	lbl.visible = false
	lbl.position = Vector3(0.0, 1.32, 0.0)
	parent_node.add_child(lbl)
	return lbl


static func load_trainer_packed_scene() -> PackedScene:
	if _trainer_glb_checked:
		return _trainer_glb_cache
	_trainer_glb_checked = true

	var chosen_path := ""
	for cand in HERO_NPC_GLB_PATHS:
		if FileAccess.file_exists(cand):
			chosen_path = cand
			break
	if chosen_path.is_empty():
		push_warning("NPCTrainerVisuals: hero_trainer.glb not found in assets/creatures/trainer/")
		return null

	var bytes := FileAccess.get_file_as_bytes(chosen_path)
	if bytes.is_empty():
		return null

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_buffer(bytes, "", state)
	if err != OK:
		err = doc.append_from_file(ProjectSettings.globalize_path(chosen_path), state)
	if err != OK:
		push_warning("NPCTrainerVisuals: GLTFDocument failed for %s (err=%d)" % [chosen_path, err])
		return null

	var root_n := doc.generate_scene(state)
	if root_n == null:
		return null

	var ap := find_animation_player(root_n)
	if ap != null:
		for anim_name in ap.get_animation_list():
			var anim: Animation = ap.get_animation(anim_name)
			if anim != null:
				anim.loop_mode = Animation.LOOP_LINEAR

	set_owner_recursive(root_n, root_n)
	var packed := PackedScene.new()
	if packed.pack(root_n) != OK:
		root_n.free()
		return null
	root_n.free()
	_trainer_glb_cache = packed
	return packed


static func load_npc_kit_packed_scene(kit_path: String) -> PackedScene:
	if kit_path.is_empty():
		return null
	if _npc_kit_cache.has(kit_path):
		return _npc_kit_cache[kit_path] as PackedScene
	if not FileAccess.file_exists(kit_path):
		_npc_kit_cache[kit_path] = null
		return null

	var bytes := FileAccess.get_file_as_bytes(kit_path)
	if bytes.is_empty():
		_npc_kit_cache[kit_path] = null
		return null

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_buffer(bytes, "", state)
	if err != OK:
		err = doc.append_from_file(ProjectSettings.globalize_path(kit_path), state)
	if err != OK:
		push_warning("NPCTrainerVisuals: GLTFDocument failed for NPC kit %s (err=%d)" % [kit_path, err])
		_npc_kit_cache[kit_path] = null
		return null

	var root_n := doc.generate_scene(state)
	if root_n == null:
		_npc_kit_cache[kit_path] = null
		return null

	set_owner_recursive(root_n, root_n)
	var packed := PackedScene.new()
	if packed.pack(root_n) != OK:
		root_n.free()
		_npc_kit_cache[kit_path] = null
		return null
	root_n.free()
	_npc_kit_cache[kit_path] = packed
	return packed


static func attach_npc_contact_shadow(trainer_root: Node3D) -> void:
	if _npc_shadow_mesh_cache == null:
		_npc_shadow_mesh_cache = HeroTrainerCtrl.build_contact_shadow_mesh(0.46, 0.38, 24)
	if _npc_shadow_mat_cache == null:
		_npc_shadow_mat_cache = HeroTrainerCtrl.build_contact_shadow_material()
	var sh := MeshInstance3D.new()
	sh.name = "NPCContactShadow"
	sh.mesh = _npc_shadow_mesh_cache
	sh.material_override = _npc_shadow_mat_cache
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sh.position = Vector3(0.0, 0.015, 0.0)
	trainer_root.add_child(sh)


static func build_trainer_human_visual(
	trainer_root: Node3D,
	idx: int,
	packed_glb: PackedScene,
	target_height: float,
	outfit: Dictionary,
	trainer_id: String = ""
) -> Dictionary:
	if packed_glb == null:
		return {
			"uses_glb": false,
			"uses_hero_rig": false,
			"npc_kit_loaded": false,
			"npc_kit_path": "",
			"anim_player": null,
			"clips": {},
			"skeleton": null,
			"bone_indices": {},
		}

	var inst := packed_glb.instantiate() as Node3D
	if inst == null:
		return {
			"uses_glb": false,
			"uses_hero_rig": false,
			"npc_kit_loaded": false,
			"npc_kit_path": "",
			"anim_player": null,
			"clips": {},
			"skeleton": null,
			"bone_indices": {},
		}

	var tid_clean: String = trainer_id.strip_edges().to_lower()
	var profile: Dictionary = PersonaCatalog.get_silhouette_profile(tid_clean)
	if profile.is_empty():
		profile = {
			"hair_mesh": "Hair_Waves",
			"outfit_mesh": "Outfit_Parka",
			"kit_glb": "",
		}
	var active_hair: String = String(profile.get("hair_mesh", "Hair_Waves"))
	var active_outfit: String = String(profile.get("outfit_mesh", "Outfit_Parka"))
	var kit_path: String = String(profile.get("kit_glb", ""))

	inst.name = "FlagshipNPC_%s" % (tid_clean if not tid_clean.is_empty() else str(idx))
	trainer_root.add_child(inst)

	var all_meshes: Array[MeshInstance3D] = []
	collect_meshes(inst, all_meshes)

	var visible_base_meshes: Array[MeshInstance3D] = []
	for mi in all_meshes:
		var mname: String = String(mi.name)
		var show_mesh := true
		if mname.begins_with("Hair_"):
			show_mesh = (mname == active_hair)
		elif mname.begins_with("Outfit_"):
			show_mesh = (mname == active_outfit)
		elif mname.begins_with("Mesh_Scanner_"):
			show_mesh = false
		mi.visible = show_mesh
		if show_mesh:
			visible_base_meshes.append(mi)

	var aabb := compute_local_aabb(inst, visible_base_meshes if not visible_base_meshes.is_empty() else all_meshes)
	if aabb.size.y > 0.05:
		var scale_f: float = target_height / aabb.size.y
		inst.scale = Vector3.ONE * scale_f
		inst.position.y = -aabb.position.y * scale_f

	apply_trainer_outfit_materials(visible_base_meshes if not visible_base_meshes.is_empty() else all_meshes, outfit)

	var skel := find_skeleton(inst)
	var kit_loaded := false
	if skel != null and not kit_path.is_empty():
		var kit_packed := load_npc_kit_packed_scene(kit_path)
		if kit_packed != null:
			var kit_root := kit_packed.instantiate() as Node3D
			if kit_root != null:
				kit_loaded = mount_npc_kit_on_skeleton(skel, kit_root, tid_clean)

	attach_npc_contact_shadow(trainer_root)

	var ap := find_animation_player(inst)
	var clips := map_animation_clips(ap)
	if ap != null and not String(clips.get("walk", "")).is_empty():
		var wclip: String = String(clips["walk"])
		ap.play(wclip)
		var wanim := ap.get_animation(wclip)
		var wlen: float = wanim.length if wanim != null and wanim.length > 0.1 else 1.0
		ap.seek(fmod(float(idx) * 0.33, wlen), true)

	return {
		"uses_glb": true,
		"uses_hero_rig": true,
		"npc_kit_loaded": kit_loaded,
		"npc_kit_path": kit_path,
		"hair_mesh": active_hair,
		"outfit_mesh": active_outfit,
		"anim_player": ap,
		"clips": clips,
		"skeleton": skel,
		"bone_indices": find_limb_bones(skel),
	}


static func mount_npc_kit_on_skeleton(skel: Skeleton3D, kit_root: Node3D, trainer_id: String) -> bool:
	var kit_meshes: Array[MeshInstance3D] = []
	collect_meshes(kit_root, kit_meshes)
	if kit_meshes.is_empty():
		kit_root.free()
		return false

	var attached_any := false
	for mi in kit_meshes:
		var mname: String = String(mi.name)
		var bone_name := "Head" if mname.to_lower().contains("head") else "Chest"
		var b_idx: int = skel.find_bone(bone_name)
		if b_idx < 0:
			continue

		var rel_xf := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != kit_root:
			if cur is Node3D:
				rel_xf = (cur as Node3D).transform * rel_xf
			cur = cur.get_parent()

		if mi.get_parent() != null:
			mi.get_parent().remove_child(mi)
		mi.owner = null

		if mi.mesh != null:
			for s_i in range(mi.mesh.get_surface_count()):
				var bm := mi.get_active_material(s_i)
				if bm is StandardMaterial3D:
					var dup := (bm as StandardMaterial3D).duplicate() as StandardMaterial3D
					dup.rim_enabled = true
					dup.rim = 0.22
					dup.rim_tint = 0.45
					mi.set_surface_override_material(s_i, dup)

		var ba := BoneAttachment3D.new()
		ba.name = "NPC_%s_%s" % [trainer_id, mname]
		ba.bone_name = bone_name
		ba.bone_idx = b_idx
		skel.add_child(ba)

		var rest_inv := skel.get_bone_global_rest(b_idx).affine_inverse()
		mi.transform = rest_inv * rel_xf
		ba.add_child(mi)
		attached_any = true

	kit_root.free()
	return attached_any


static func apply_trainer_outfit_materials(meshes: Array[MeshInstance3D], outfit: Dictionary) -> void:
	for mi in meshes:
		if mi.mesh == null:
			continue
		for surf_i in range(mi.mesh.get_surface_count()):
			var base_mat := mi.get_active_material(surf_i)
			if not (base_mat is StandardMaterial3D):
				continue
			var sm := base_mat as StandardMaterial3D
			var mname: String = sm.resource_name.to_lower()
			var target_col: Variant = null
			var tex_blend: float = 0.0
			var apply_rim: bool = true

			if mname.contains("jacket_accent") or mname.contains("scarf") or mname.contains("sweater"):
				target_col = outfit.get("scarf", null)
			elif mname.contains("jacket_primary") or mname.contains("coat") or mname.contains("jacket"):
				target_col = outfit.get("coat", null)
			elif mname.contains("trouser") or mname.contains("pant") or mname.contains("denim"):
				target_col = outfit.get("trousers", null)
			elif mname.contains("shoesole") or mname.contains("sole"):
				target_col = Color("#ECE8DF")
			elif mname.contains("shoe"):
				target_col = outfit.get("shoes", null)
			elif mname.contains("skin"):
				target_col = outfit.get("skin", null)
			elif mname.contains("hair"):
				target_col = outfit.get("hair", null)
			elif mname.contains("bag"):
				target_col = outfit.get("bag", null)
			elif mname.contains("eye"):
				apply_rim = false

			var dup := sm.duplicate() as StandardMaterial3D
			if target_col is Color:
				var col: Color = target_col as Color
				dup.albedo_color = col if dup.albedo_texture == null else col.lerp(Color.WHITE, tex_blend)
			if apply_rim:
				dup.rim_enabled = true
				dup.rim = 0.26
				dup.rim_tint = 0.50
			else:
				dup.roughness = 0.10
				dup.clearcoat_enabled = true
				dup.clearcoat = 0.85
				dup.clearcoat_roughness = 0.05
			mi.set_surface_override_material(surf_i, dup)


static func set_owner_recursive(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		set_owner_recursive(child, owner_root)


static func map_animation_clips(ap: AnimationPlayer) -> Dictionary:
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


static func find_limb_bones(skel: Skeleton3D) -> Dictionary:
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


static func collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		collect_meshes(child, out)


static func compute_local_aabb(root_n: Node3D, meshes: Array[MeshInstance3D]) -> AABB:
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


static func find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := find_animation_player(child)
		if found != null:
			return found
	return null


static func find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := find_skeleton(child)
		if found != null:
			return found
	return null
