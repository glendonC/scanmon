#!/usr/bin/env python3
"""
Scanmon Creature Lab - Object-Is-The-Body Face Archetypes & Modular Limb Kits (Blender 5.2.3 LTS)
========================================================================================================
Sculpts 100% watertight, UV-unwrapped, tri-budgeted `.glb` assets (ZERO raw Godot primitives!) for:

  A. 8 Distinct Object-Integrated Expressive Face Assemblies (each with named animated sub-meshes:
     `FaceFrame`, `EyeLeft`, `EyeRight`, `PupilLeft`, `PupilRight`, `LidLeft`, `LidRight`,
     `HappyArcLeft`, `HappyArcRight` so `creature_rig_driver.gd` animates blink, windup squint,
     stagger, and `^ ^` pet happy live!):
       1. face_aperture_lens_iris.glb - Giant camera shutter-iris eye with stepped lens barrel & mechanical shutter lids
       2. face_led_pixel_visor.glb - Curved glowing CRT/LED visor bezel with crisp luminous pixel eyes
       3. face_glowing_slot_eyes.glb - Recessed dark vent/toaster slots with warm glowing amber ember eyes inside
       4. face_acoustic_fhole_eyes.glb - Sculpted ebony violin f-hole cutouts with luminous golden resonant eyes
       5. face_carved_ceramic_eyes.glb - Recessed stoneware vessel eye sockets with glazed obsidian-amber orbs
       6. face_watch_dial_eyes.glb - Twin gilded brass watch sub-dials with ticking mechanical watch-hand pupils
       7. face_button_stitch_eyes.glb - Sculpted 4-hole textile buttons with cross-stitched yarn X-threads
       8. face_sticker_decal_eyes.glb - Bold die-cut glossy vinyl graphic eyes with high-contrast street outlines

  B. 5 Object-Matched Modular Limb Kits (7 sculpted `.glb` pieces):
       1. limb_stubby_mechanical_foot.glb - Beveled chrome/rubber foot with ankle piston collar
       2. limb_wheel_truck_leg.glb - Forged skateboard truck hanger + kingpin + urethane wheel
       3. limb_braided_cord_leg.glb - Ribbed braided cable leg with gold-plated jack ferrule foot
       4. limb_braided_cord_arm.glb - Curved braided cable arm with molded connector mitten
       5. limb_ceramic_pot_foot.glb - Glazed stoneware cabriole/stubby planter foot with bisque rim
       6. limb_floating_orbit_bow.glb - Sculpted Pernambuco violin bow with horsehair & ebony frog
       7. limb_floating_orbit_ring.glb - Faceted brass/sapphire gyroscopic orbital vane

Exports to `tools/creature-lab/outputs/parts/` and syncs byte-identical copies into
`client/godot-app/assets/creatures/parts/` with a JSON QA report.
"""

from __future__ import annotations

import hashlib
import json
import math
import shutil
import sys
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import bpy
import bmesh
from mathutils import Euler, Matrix, Vector

REPO_ROOT = Path(__file__).resolve().parents[3]
OUT_PARTS_DIR = REPO_ROOT / "tools" / "creature-lab" / "outputs" / "parts"
GODOT_PARTS_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "creatures" / "parts"

# Coordinate reminder:
# Blender (+X right, -Y forward, +Z up) -> glTF export_yup=True maps to (+X right, +Y up, +Z forward)!
# Therefore, in Blender space:
#   Front facing viewer = -Y (maps to +Z in glTF/Godot)
#   Up = +Z (maps to +Y in glTF/Godot)
#   Right = +X (maps to +X in glTF/Godot)


def _srgb_to_linear(rgb: Tuple[float, float, float]) -> Tuple[float, float, float, float]:
    out = []
    for c in rgb:
        v = max(0.0, min(1.0, float(c)))
        out.append(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
    return (out[0], out[1], out[2], 1.0)


def make_pbr_mat(
    name: str,
    albedo: Tuple[float, float, float],
    *,
    roughness: float = 0.45,
    metallic: float = 0.05,
    emission: Tuple[float, float, float] | None = None,
    emission_strength: float = 0.0,
    coat: float = 0.0,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = _srgb_to_linear(albedo)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if emission is not None and emission_strength > 0.0:
            bsdf.inputs["Emission Color"].default_value = _srgb_to_linear(emission)
            bsdf.inputs["Emission Strength"].default_value = emission_strength
        if coat > 0.0 and "Coat Weight" in bsdf.inputs:
            bsdf.inputs["Coat Weight"].default_value = coat
            bsdf.inputs["Coat Roughness"].default_value = 0.08
    return mat


def finalize_bm_object(
    bm: bmesh.types.BMesh,
    name: str,
    mat: bpy.types.Material,
    parent: bpy.types.Object | None = None,
    location: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    rotation_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    uv_layer = bm.loops.layers.uv.verify()
    col_layer = bm.loops.layers.color.new("Color")

    # Clean planar/box UV projection + uniform valid COLOR_0 for shader compatibility
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for lp in f.loops:
            co = lp.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * 2.5 + 0.5, co.y * 2.5 + 0.5
            elif ay >= ax:
                u, v = co.x * 2.5 + 0.5, co.z * 2.5 + 0.5
            else:
                u, v = co.y * 2.5 + 0.5, co.z * 2.5 + 0.5
            lp[uv_layer].uv = (max(0.01, min(0.99, u)), max(0.01, min(0.99, v)))
            lp[col_layer] = (0.52, 0.85, 0.45, 0.55)

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    mesh.materials.append(mat)
    mesh.update()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector(location)
    obj.rotation_euler = Euler(tuple(math.radians(a) for a in rotation_deg), "XYZ")
    bpy.context.scene.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def bm_add_box(
    bm: bmesh.types.BMesh,
    size: Tuple[float, float, float],
    loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    bevel: float = 0.0,
) -> None:
    tmp = bmesh.new()
    bmesh.ops.create_cube(tmp, size=1.0)
    for v in tmp.verts:
        v.co.x *= size[0]
        v.co.y *= size[1]
        v.co.z *= size[2]
    if bevel > 1e-4:
        bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel, segments=2, affect="EDGES", clamp_overlap=True)
    _merge_bm(bm, tmp, loc, rot_deg)


def bm_add_cyl(
    bm: bmesh.types.BMesh,
    r1: float,
    r2: float,
    depth: float,
    segs: int = 20,
    loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    tmp = bmesh.new()
    bmesh.ops.create_cone(
        tmp,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=r1,
        radius2=r2,
        depth=depth,
    )
    _merge_bm(bm, tmp, loc, rot_deg)


def bm_add_sphere(
    bm: bmesh.types.BMesh,
    radius: float,
    scale: Tuple[float, float, float] = (1.0, 1.0, 1.0),
    segs: int = 16,
    rings: int = 10,
    loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    tmp = bmesh.new()
    bmesh.ops.create_uvsphere(tmp, u_segments=segs, v_segments=rings, radius=radius)
    for v in tmp.verts:
        v.co.x *= scale[0]
        v.co.y *= scale[1]
        v.co.z *= scale[2]
    _merge_bm(bm, tmp, loc, rot_deg)


def bm_add_torus(
    bm: bmesh.types.BMesh,
    major_r: float,
    minor_r: float,
    major_segs: int = 24,
    minor_segs: int = 10,
    arc_rad: float = math.tau,
    loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    """Watertight full ring or capped partial arch in local XZ plane (facing -Y)."""
    tmp = bmesh.new()
    is_full = abs(arc_rad - math.tau) < 1e-3
    n_steps = major_segs if is_full else (major_segs + 1)
    rings_v: List[List[bmesh.types.BMVert]] = []
    for i in range(n_steps):
        t = (i / major_segs) * arc_rad
        cx, cz = major_r * math.cos(t), major_r * math.sin(t)
        rx, rz = math.cos(t), math.sin(t)
        ring: List[bmesh.types.BMVert] = []
        for j in range(minor_segs):
            phi = (j / minor_segs) * math.tau
            dr = minor_r * math.cos(phi)
            dy = minor_r * math.sin(phi)
            ring.append(tmp.verts.new((cx + rx * dr, dy, cz + rz * dr)))
        rings_v.append(ring)
    limit = major_segs if is_full else (n_steps - 1)
    for i in range(limit):
        r0 = rings_v[i]
        r1 = rings_v[(i + 1) % n_steps]
        for j in range(minor_segs):
            jn = (j + 1) % minor_segs
            tmp.faces.new((r0[j], r0[jn], r1[jn], r1[j]))
    if not is_full:
        # Cap both ends so partial arch is 100% watertight manifold
        c0 = tmp.verts.new(tuple(sum(v.co[k] for v in rings_v[0]) / minor_segs for k in range(3)))
        c1 = tmp.verts.new(tuple(sum(v.co[k] for v in rings_v[-1]) / minor_segs for k in range(3)))
        for j in range(minor_segs):
            jn = (j + 1) % minor_segs
            tmp.faces.new((rings_v[0][jn], rings_v[0][j], c0))
            tmp.faces.new((rings_v[-1][j], rings_v[-1][jn], c1))
    _merge_bm(bm, tmp, loc, rot_deg)


def bm_add_tube(
    bm: bmesh.types.BMesh,
    pts: Sequence[Tuple[float, float, float]],
    radii: Sequence[float],
    segs: int = 12,
    loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    """Watertight swept tube along a 3D polyline."""
    tmp = bmesh.new()
    rings: List[List[bmesh.types.BMVert]] = []
    vecs = [Vector(p) for p in pts]
    prev_n = Vector((1.0, 0.0, 0.0))
    for i, p in enumerate(vecs):
        if i == 0:
            tang = (vecs[1] - vecs[0]).normalized()
        elif i == len(vecs) - 1:
            tang = (vecs[-1] - vecs[-2]).normalized()
        else:
            tang = (vecs[i + 1] - vecs[i - 1]).normalized()
        if tang.length < 1e-6:
            tang = Vector((0.0, 0.0, 1.0))
        ref = prev_n if abs(tang.dot(prev_n)) < 0.92 else Vector((0.0, 1.0, 0.0))
        n1 = (ref - tang * ref.dot(tang)).normalized()
        n2 = tang.cross(n1).normalized()
        prev_n = n1
        rad = radii[i]
        ring: List[bmesh.types.BMVert] = []
        for j in range(segs):
            ang = (j / segs) * math.tau
            co = p + (n1 * math.cos(ang) + n2 * math.sin(ang)) * rad
            ring.append(tmp.verts.new(co))
        rings.append(ring)
    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for j in range(segs):
            jn = (j + 1) % segs
            tmp.faces.new((r0[j], r0[jn], r1[jn], r1[j]))
    c0 = tmp.verts.new(vecs[0])
    c1 = tmp.verts.new(vecs[-1])
    for j in range(segs):
        jn = (j + 1) % segs
        tmp.faces.new((rings[0][jn], rings[0][j], c0))
        tmp.faces.new((rings[-1][j], rings[-1][jn], c1))
    _merge_bm(bm, tmp, loc, rot_deg)


def _merge_bm(
    dst: bmesh.types.BMesh,
    src: bmesh.types.BMesh,
    loc: Tuple[float, float, float],
    rot_deg: Tuple[float, float, float],
) -> None:
    mat = Matrix.Translation(Vector(loc)) @ Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix().to_4x4()
    vmap: Dict[bmesh.types.BMVert, bmesh.types.BMVert] = {}
    for v in src.verts:
        vmap[v] = dst.verts.new(mat @ v.co)
    for f in src.faces:
        try:
            dst.faces.new([vmap[v] for v in f.verts])
        except ValueError:
            pass
    src.free()


def add_happy_arc(parent: bpy.types.Object, name: str, loc: Tuple[float, float, float], mat: bpy.types.Material, radius: float = 0.036, thick: float = 0.008) -> bpy.types.Object:
    """Watertight curved `^` arc shown during Pet_Happy expression."""
    bm = bmesh.new()
    bm_add_torus(bm, radius, thick, major_segs=14, minor_segs=8, arc_rad=math.pi * 0.85, rot_deg=(0.0, 7.5, 0.0))
    return finalize_bm_object(bm, name, mat, parent=parent, location=loc)


def export_hierarchy_glb(root: bpy.types.Object, glb_path: Path) -> Dict:
    bpy.ops.object.select_all(action="DESELECT")
    objs: List[bpy.types.Object] = []

    def _collect(o: bpy.types.Object) -> None:
        objs.append(o)
        o.select_set(True)
        for ch in o.children:
            _collect(ch)

    _collect(root)
    bpy.context.view_layer.objects.active = root
    glb_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(glb_path),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_vertex_color="ACTIVE",
        export_animations=False,
    )

    # Validate exported GLB manifold & tri budget
    total_tris = 0
    non_manifold = 0
    for o in objs:
        if o.type == "MESH":
            o.data.calc_loop_triangles()
            total_tris += len(o.data.loop_triangles)
            bm = bmesh.new()
            bm.from_mesh(o.data)
            bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=1e-5)
            non_manifold += sum(1 for e in bm.edges if not e.is_manifold)
            bm.free()

    raw = glb_path.read_bytes()
    sha = hashlib.sha256(raw).hexdigest()
    return {
        "file": glb_path.name,
        "tris": total_tris,
        "bytes": len(raw),
        "non_manifold_edges": non_manifold,
        "sha256": sha,
        "qa_passed": (non_manifold == 0 and 20 <= total_tris <= 2400 and len(raw) < 120_000),
    }


# =============================================================================
# 8 DISTINCT OBJECT-INTEGRATED FACE ARCHETYPES
# =============================================================================

def build_face_aperture_lens_iris() -> bpy.types.Object:
    """1. Giant expressive camera shutter-iris eye with coated blue-amber lens + mechanical shutter blades."""
    root = bpy.data.objects.new("FaceRoot_aperture_lens_iris", None)
    bpy.context.scene.collection.objects.link(root)

    mat_metal = make_pbr_mat("Mat_ApertureBezel", (0.14, 0.16, 0.20), roughness=0.28, metallic=0.82)
    mat_ring = make_pbr_mat("Mat_ApertureGold", (0.86, 0.72, 0.36), roughness=0.22, metallic=0.88)
    mat_iris = make_pbr_mat("Mat_ApertureIris", (0.18, 0.56, 0.96), roughness=0.06, metallic=0.2, emission=(0.24, 0.72, 1.0), emission_strength=1.45, coat=0.95)
    mat_pupil = make_pbr_mat("Mat_AperturePupil", (0.04, 0.06, 0.10), roughness=0.05, metallic=0.1, coat=1.0)
    mat_glint = make_pbr_mat("Mat_ApertureGlint", (1.0, 0.98, 0.92), roughness=0.04, emission=(1.0, 0.97, 0.90), emission_strength=2.2)
    mat_shutter = make_pbr_mat("Mat_ApertureShutter", (0.18, 0.20, 0.24), roughness=0.35, metallic=0.75)

    # Outer stepped Leica lens bezel
    bm = bmesh.new()
    bm_add_cyl(bm, 0.125, 0.120, 0.042, 24, loc=(0.0, 0.005, 0.0), rot_deg=(90.0, 0.0, 0.0))
    bm_add_torus(bm, 0.114, 0.011, 24, 8, loc=(0.0, -0.018, 0.0))
    finalize_bm_object(bm, "FaceFrame", mat_metal, parent=root)

    # Inner gold focus accent ring
    bm_g = bmesh.new()
    bm_add_torus(bm_g, 0.095, 0.006, 24, 8, loc=(0.0, -0.024, 0.0))
    finalize_bm_object(bm_g, "LensAccentRing", mat_ring, parent=root)

    # Giant expressive iris lens (EyeLeft = main cyclops lens)
    bm_e = bmesh.new()
    bm_add_sphere(bm_e, 0.088, scale=(1.0, 0.32, 1.0), segs=22, rings=12, loc=(0.0, -0.014, 0.0))
    finalize_bm_object(bm_e, "EyeLeft", mat_iris, parent=root)

    # Center aperture pupil + dual catchlight
    bm_p = bmesh.new()
    bm_add_sphere(bm_p, 0.046, scale=(1.0, 0.35, 1.0), segs=18, rings=10, loc=(0.0, -0.036, 0.0))
    finalize_bm_object(bm_p, "PupilLeft", mat_pupil, parent=root)

    bm_gl = bmesh.new()
    bm_add_sphere(bm_gl, 0.016, scale=(1.0, 0.45, 1.0), segs=12, rings=8, loc=(0.032, -0.045, 0.030))
    bm_add_sphere(bm_gl, 0.008, scale=(1.0, 0.45, 1.0), segs=10, rings=6, loc=(-0.026, -0.044, -0.022))
    finalize_bm_object(bm_gl, "LensCatchlight", mat_glint, parent=root)

    # Upper & lower mechanical shutter lids (close vertically on blink/squint!)
    bm_l1 = bmesh.new()
    bm_add_box(bm_l1, (0.195, 0.018, 0.095), loc=(0.0, -0.040, 0.052), bevel=0.004)
    finalize_bm_object(bm_l1, "LidLeft", mat_shutter, parent=root)

    bm_l2 = bmesh.new()
    bm_add_box(bm_l2, (0.195, 0.018, 0.095), loc=(0.0, -0.040, -0.052), bevel=0.004)
    finalize_bm_object(bm_l2, "LidRight", mat_shutter, parent=root)

    add_happy_arc(root, "HappyArcLeft", (0.0, -0.044, -0.010), mat_glint, radius=0.058, thick=0.011)
    return root


def build_face_led_pixel_visor() -> bpy.types.Object:
    """2. Glowing retro CRT/OLED visor screen with crisp luminous pixelated eyes."""
    root = bpy.data.objects.new("FaceRoot_led_pixel_visor", None)
    bpy.context.scene.collection.objects.link(root)

    mat_bezel = make_pbr_mat("Mat_VisorBezel", (0.12, 0.14, 0.18), roughness=0.32, metallic=0.45)
    mat_screen = make_pbr_mat("Mat_VisorGlass", (0.04, 0.07, 0.11), roughness=0.08, metallic=0.1, coat=0.92)
    mat_led = make_pbr_mat("Mat_VisorLED", (0.28, 0.96, 0.88), roughness=0.10, emission=(0.24, 0.98, 0.90), emission_strength=2.6)
    mat_lid = make_pbr_mat("Mat_VisorLid", (0.06, 0.10, 0.15), roughness=0.18)

    bm = bmesh.new()
    bm_add_box(bm, (0.235, 0.032, 0.112), loc=(0.0, 0.0, 0.0), bevel=0.010)
    finalize_bm_object(bm, "FaceFrame", mat_bezel, parent=root)

    bm_s = bmesh.new()
    bm_add_box(bm_s, (0.205, 0.016, 0.084), loc=(0.0, -0.014, 0.0), bevel=0.005)
    finalize_bm_object(bm_s, "VisorScreen", mat_screen, parent=root)

    for side, sx in (("Left", -0.052), ("Right", 0.052)):
        bm_e = bmesh.new()
        bm_add_box(bm_e, (0.042, 0.010, 0.050), loc=(0.0, 0.0, 0.0), bevel=0.003)
        finalize_bm_object(bm_e, f"Eye{side}", mat_led, parent=root, location=(sx, -0.023, 0.004))

        bm_p = bmesh.new()
        bm_add_box(bm_p, (0.016, 0.008, 0.016), loc=(0.0, 0.0, 0.0), bevel=0.002)
        finalize_bm_object(bm_p, f"Pupil{side}", make_pbr_mat(f"Mat_LEDPupil{side}", (0.95, 1.0, 1.0), emission=(0.95, 1.0, 1.0), emission_strength=3.0), parent=root, location=(sx + 0.008, -0.028, 0.014))

        bm_l = bmesh.new()
        bm_add_box(bm_l, (0.050, 0.012, 0.048), loc=(0.0, 0.0, 0.022), bevel=0.002)
        finalize_bm_object(bm_l, f"Lid{side}", mat_lid, parent=root, location=(sx, -0.026, 0.034))

        add_happy_arc(root, f"HappyArc{side}", (sx, -0.027, -0.006), mat_led, radius=0.024, thick=0.0065)

    return root


def build_face_glowing_slot_eyes() -> bpy.types.Object:
    """3. Fiery warm glowing ember eyes peeking out from twin recessed dark toaster/vent slots."""
    root = bpy.data.objects.new("FaceRoot_glowing_slot_eyes", None)
    bpy.context.scene.collection.objects.link(root)

    mat_recess = make_pbr_mat("Mat_SlotDark", (0.05, 0.04, 0.04), roughness=0.72, metallic=0.30)
    mat_chrome = make_pbr_mat("Mat_SlotTrim", (0.82, 0.85, 0.90), roughness=0.18, metallic=0.86)
    mat_ember = make_pbr_mat("Mat_SlotEmber", (1.0, 0.62, 0.14), roughness=0.12, emission=(1.0, 0.56, 0.10), emission_strength=2.8)
    mat_core = make_pbr_mat("Mat_SlotCore", (1.0, 0.95, 0.72), roughness=0.08, emission=(1.0, 0.95, 0.76), emission_strength=3.2)

    # Dark recessed visor slit housing with chrome bezel
    bm = bmesh.new()
    bm_add_box(bm, (0.215, 0.026, 0.072), loc=(0.0, 0.0, 0.0), bevel=0.008)
    finalize_bm_object(bm, "FaceFrame", mat_chrome, parent=root)

    bm_rec = bmesh.new()
    bm_add_box(bm_rec, (0.192, 0.018, 0.050), loc=(0.0, -0.009, 0.0), bevel=0.004)
    finalize_bm_object(bm_rec, "SlotRecess", mat_recess, parent=root)

    for side, sx in (("Left", -0.050), ("Right", 0.050)):
        bm_e = bmesh.new()
        bm_add_sphere(bm_e, 0.024, scale=(1.18, 0.55, 0.92), segs=16, rings=10)
        finalize_bm_object(bm_e, f"Eye{side}", mat_ember, parent=root, location=(sx, -0.019, 0.0))

        bm_p = bmesh.new()
        bm_add_sphere(bm_p, 0.012, scale=(1.0, 0.5, 1.0), segs=12, rings=8)
        finalize_bm_object(bm_p, f"Pupil{side}", mat_core, parent=root, location=(sx, -0.027, 0.002))

        bm_l = bmesh.new()
        bm_add_box(bm_l, (0.062, 0.014, 0.036), loc=(0.0, 0.0, 0.015), bevel=0.003)
        finalize_bm_object(bm_l, f"Lid{side}", mat_chrome, parent=root, location=(sx, -0.023, 0.026))

        add_happy_arc(root, f"HappyArc{side}", (sx, -0.024, -0.006), mat_ember, radius=0.023, thick=0.0065)

    return root


def build_face_acoustic_fhole_eyes() -> bpy.types.Object:
    """4. Sculpted ebony violin f-hole cutouts with luminous golden sound-hole eyes."""
    root = bpy.data.objects.new("FaceRoot_acoustic_fhole_eyes", None)
    bpy.context.scene.collection.objects.link(root)

    mat_ebony = make_pbr_mat("Mat_FHoleEbony", (0.09, 0.06, 0.05), roughness=0.38, metallic=0.05)
    mat_gold = make_pbr_mat("Mat_FHoleGlow", (1.0, 0.80, 0.30), roughness=0.12, emission=(1.0, 0.78, 0.28), emission_strength=2.4)
    mat_spark = make_pbr_mat("Mat_FHoleSpark", (1.0, 0.98, 0.88), roughness=0.06, emission=(1.0, 0.98, 0.90), emission_strength=3.0)

    # Twin carved S-curve f-hole dark soundholes
    bm = bmesh.new()
    for sx in (-0.056, 0.056):
        sgn = -1.0 if sx < 0 else 1.0
        pts = [
            (sx + sgn * 0.014, -0.006, 0.058),
            (sx + sgn * 0.002, -0.006, 0.030),
            (sx - sgn * 0.006, -0.006, 0.0),
            (sx - sgn * 0.016, -0.006, -0.032),
            (sx - sgn * 0.008, -0.006, -0.058),
        ]
        bm_add_tube(bm, pts, [0.012, 0.009, 0.013, 0.009, 0.013], segs=10)
    finalize_bm_object(bm, "FaceFrame", mat_ebony, parent=root)

    for side, sx in (("Left", -0.056), ("Right", 0.056)):
        bm_e = bmesh.new()
        bm_add_sphere(bm_e, 0.023, scale=(0.95, 0.45, 1.35), segs=16, rings=10)
        finalize_bm_object(bm_e, f"Eye{side}", mat_gold, parent=root, location=(sx, -0.016, 0.006))

        bm_p = bmesh.new()
        bm_add_sphere(bm_p, 0.011, scale=(0.9, 0.5, 1.1), segs=12, rings=8)
        finalize_bm_object(bm_p, f"Pupil{side}", mat_spark, parent=root, location=(sx, -0.024, 0.012))

        bm_l = bmesh.new()
        bm_add_box(bm_l, (0.052, 0.012, 0.044), loc=(0.0, 0.0, 0.018), bevel=0.003)
        finalize_bm_object(bm_l, f"Lid{side}", mat_ebony, parent=root, location=(sx, -0.021, 0.034))

        add_happy_arc(root, f"HappyArc{side}", (sx, -0.023, 0.0), mat_gold, radius=0.023, thick=0.0065)

    return root


def build_face_carved_ceramic_eyes() -> bpy.types.Object:
    """5. Recessed glazed stoneware/stone eye sockets carved right on the ceramic vessel wall."""
    root = bpy.data.objects.new("FaceRoot_carved_ceramic_eyes", None)
    bpy.context.scene.collection.objects.link(root)

    mat_clay = make_pbr_mat("Mat_CarvedRim", (0.68, 0.60, 0.52), roughness=0.68, metallic=0.02)
    mat_glaze = make_pbr_mat("Mat_CeramicIris", (0.14, 0.12, 0.11), roughness=0.08, metallic=0.05, coat=0.96)
    mat_amber = make_pbr_mat("Mat_CeramicSpark", (0.98, 0.80, 0.36), roughness=0.06, emission=(0.96, 0.78, 0.34), emission_strength=1.5)
    mat_lid = make_pbr_mat("Mat_CeramicLid", (0.28, 0.50, 0.52), roughness=0.34, coat=0.65)

    bm = bmesh.new()
    for sx in (-0.056, 0.056):
        bm_add_torus(bm, 0.034, 0.0085, 20, 8, loc=(sx, -0.008, 0.0))
    # Subtle carved ceramic smile dimple
    bm_add_torus(bm, 0.024, 0.005, 14, 8, arc_rad=math.pi * 0.75, loc=(0.0, -0.008, -0.032), rot_deg=(0.0, 198.0, 0.0))
    finalize_bm_object(bm, "FaceFrame", mat_clay, parent=root)

    for side, sx in (("Left", -0.056), ("Right", 0.056)):
        bm_e = bmesh.new()
        bm_add_sphere(bm_e, 0.028, scale=(1.0, 0.45, 1.0), segs=16, rings=10)
        finalize_bm_object(bm_e, f"Eye{side}", mat_glaze, parent=root, location=(sx, -0.012, 0.0))

        bm_p = bmesh.new()
        bm_add_sphere(bm_p, 0.012, scale=(1.0, 0.45, 1.0), segs=12, rings=8, loc=(0.007, -0.011, 0.008))
        finalize_bm_object(bm_p, f"Pupil{side}", mat_amber, parent=root, location=(sx, -0.015, 0.0))

        bm_l = bmesh.new()
        bm_add_box(bm_l, (0.068, 0.016, 0.042), loc=(0.0, 0.0, 0.018), bevel=0.005)
        finalize_bm_object(bm_l, f"Lid{side}", mat_lid, parent=root, location=(sx, -0.020, 0.034))

        add_happy_arc(root, f"HappyArc{side}", (sx, -0.022, -0.004), mat_amber, radius=0.025, thick=0.007)

    return root


def build_face_watch_dial_eyes() -> bpy.types.Object:
    """6. Twin gilded brass clockwork sub-dial bezels with ticking mechanical watch-hand pupils!"""
    root = bpy.data.objects.new("FaceRoot_watch_dial_eyes", None)
    bpy.context.scene.collection.objects.link(root)

    mat_brass = make_pbr_mat("Mat_WatchBrass", (0.86, 0.68, 0.28), roughness=0.20, metallic=0.88)
    mat_enamel = make_pbr_mat("Mat_WatchEnamel", (0.96, 0.93, 0.85), roughness=0.14, coat=0.85, emission=(0.95, 0.92, 0.82), emission_strength=0.28)
    mat_hand = make_pbr_mat("Mat_WatchHand", (0.08, 0.14, 0.34), roughness=0.22, metallic=0.75)
    mat_happy = make_pbr_mat("Mat_WatchHappy", (0.94, 0.72, 0.22), roughness=0.16, emission=(1.0, 0.80, 0.26), emission_strength=1.8)

    bm = bmesh.new()
    for sx in (-0.056, 0.056):
        bm_add_torus(bm, 0.038, 0.0075, 22, 8, loc=(sx, -0.010, 0.0))
    finalize_bm_object(bm, "FaceFrame", mat_brass, parent=root)

    for side, sx in (("Left", -0.056), ("Right", 0.056)):
        bm_e = bmesh.new()
        bm_add_cyl(bm_e, 0.035, 0.035, 0.010, 20, rot_deg=(90.0, 0.0, 0.0))
        finalize_bm_object(bm_e, f"Eye{side}", mat_enamel, parent=root, location=(sx, -0.010, 0.0))

        # Sculpted clock hands (hour + minute hand pivoting at dial center - ticked in rig driver!)
        bm_p = bmesh.new()
        bm_add_box(bm_p, (0.007, 0.006, 0.028), loc=(0.0, -0.008, 0.010), bevel=0.001)
        bm_add_box(bm_p, (0.022, 0.006, 0.007), loc=(0.008, -0.009, 0.0), bevel=0.001)
        bm_add_cyl(bm_p, 0.007, 0.007, 0.010, 12, loc=(0.0, -0.009, 0.0), rot_deg=(90.0, 0.0, 0.0))
        finalize_bm_object(bm_p, f"Pupil{side}", mat_hand, parent=root, location=(sx, -0.013, 0.0))

        bm_l = bmesh.new()
        bm_add_box(bm_l, (0.074, 0.012, 0.044), loc=(0.0, 0.0, 0.018), bevel=0.003)
        finalize_bm_object(bm_l, f"Lid{side}", mat_brass, parent=root, location=(sx, -0.022, 0.036))

        add_happy_arc(root, f"HappyArc{side}", (sx, -0.024, -0.004), mat_happy, radius=0.026, thick=0.0065)

    return root


def build_face_button_stitch_eyes() -> bpy.types.Object:
    """7. Sculpted 4-hole textile buttons with cross-stitched yarn X-threads."""
    root = bpy.data.objects.new("FaceRoot_button_stitch_eyes", None)
    bpy.context.scene.collection.objects.link(root)

    mat_rim = make_pbr_mat("Mat_ButtonRim", (0.20, 0.16, 0.14), roughness=0.38, metallic=0.08)
    mat_btn = make_pbr_mat("Mat_ButtonDisc", (0.12, 0.10, 0.10), roughness=0.28, coat=0.55)
    mat_yarn = make_pbr_mat("Mat_ButtonYarn", (0.98, 0.86, 0.56), roughness=0.72, emission=(0.98, 0.86, 0.52), emission_strength=0.45)

    bm = bmesh.new()
    for sx in (-0.056, 0.056):
        bm_add_torus(bm, 0.034, 0.0075, 20, 8, loc=(sx, -0.010, 0.0))
    finalize_bm_object(bm, "FaceFrame", mat_rim, parent=root)

    for side, sx in (("Left", -0.056), ("Right", 0.056)):
        bm_e = bmesh.new()
        bm_add_cyl(bm_e, 0.033, 0.033, 0.014, 20, rot_deg=(90.0, 0.0, 0.0))
        finalize_bm_object(bm_e, f"Eye{side}", mat_btn, parent=root, location=(sx, -0.010, 0.0))

        # Cross-stitch X yarn threads across center of button
        bm_p = bmesh.new()
        bm_add_box(bm_p, (0.032, 0.008, 0.008), loc=(0.0, -0.010, 0.0), rot_deg=(0.0, 45.0, 0.0), bevel=0.002)
        bm_add_box(bm_p, (0.032, 0.008, 0.008), loc=(0.0, -0.011, 0.0), rot_deg=(0.0, -45.0, 0.0), bevel=0.002)
        finalize_bm_object(bm_p, f"Pupil{side}", mat_yarn, parent=root, location=(sx, -0.012, 0.0))

        bm_l = bmesh.new()
        bm_add_box(bm_l, (0.072, 0.014, 0.042), loc=(0.0, 0.0, 0.018), bevel=0.004)
        finalize_bm_object(bm_l, f"Lid{side}", mat_rim, parent=root, location=(sx, -0.022, 0.036))

        add_happy_arc(root, f"HappyArc{side}", (sx, -0.024, -0.004), mat_yarn, radius=0.024, thick=0.007)

    return root


def build_face_sticker_decal_eyes() -> bpy.types.Object:
    """8. Bold glossy die-cut vinyl street-art decal eyes with crisp catchlights & graphic brows."""
    root = bpy.data.objects.new("FaceRoot_sticker_decal_eyes", None)
    bpy.context.scene.collection.objects.link(root)

    mat_outline = make_pbr_mat("Mat_StickerOutline", (0.06, 0.07, 0.09), roughness=0.16, coat=0.85)
    mat_white = make_pbr_mat("Mat_StickerWhite", (0.98, 0.97, 0.94), roughness=0.12, coat=0.92, emission=(0.96, 0.95, 0.92), emission_strength=0.35)
    mat_pupil = make_pbr_mat("Mat_StickerPupil", (0.96, 0.28, 0.16), roughness=0.10, coat=0.95, emission=(0.98, 0.34, 0.18), emission_strength=0.90)
    mat_brow = make_pbr_mat("Mat_StickerBrow", (0.06, 0.07, 0.09), roughness=0.18, coat=0.8)

    bm = bmesh.new()
    for sx in (-0.058, 0.058):
        bm_add_sphere(bm, 0.039, scale=(1.05, 0.24, 1.18), segs=18, rings=10, loc=(sx, -0.005, 0.0))
    finalize_bm_object(bm, "FaceFrame", mat_outline, parent=root)

    for side, sx in (("Left", -0.058), ("Right", 0.058)):
        bm_e = bmesh.new()
        bm_add_sphere(bm_e, 0.033, scale=(1.0, 0.25, 1.14), segs=18, rings=10)
        finalize_bm_object(bm_e, f"Eye{side}", mat_white, parent=root, location=(sx, -0.011, 0.0))

        bm_p = bmesh.new()
        bm_add_sphere(bm_p, 0.018, scale=(1.0, 0.30, 1.12), segs=14, rings=8)
        finalize_bm_object(bm_p, f"Pupil{side}", mat_pupil, parent=root, location=(sx, -0.018, 0.0))

        bm_l = bmesh.new()
        bm_add_box(bm_l, (0.078, 0.012, 0.044), loc=(0.0, 0.0, 0.018), bevel=0.004)
        finalize_bm_object(bm_l, f"Lid{side}", mat_brow, parent=root, location=(sx, -0.022, 0.040))

        add_happy_arc(root, f"HappyArc{side}", (sx, -0.024, -0.004), mat_pupil, radius=0.028, thick=0.0075)

    return root


# =============================================================================
# 5 OBJECT-MATCHED MODULAR LIMB KITS (7 SCULPTED GLBs)
# =============================================================================

def build_limb_stubby_mechanical_foot() -> bpy.types.Object:
    """Stubby articulated chrome/rubber mechanical foot resting flush at Z=0, ankle at Z=0.22."""
    mat_shoe = make_pbr_mat("Mat_MechFoot", (0.20, 0.23, 0.28), roughness=0.38, metallic=0.65)
    mat_piston = make_pbr_mat("Mat_MechPiston", (0.80, 0.84, 0.90), roughness=0.20, metallic=0.88)
    root = bpy.data.objects.new("LimbRoot_stubby_mechanical_foot", None)
    bpy.context.scene.collection.objects.link(root)

    bm_f = bmesh.new()
    # Sculpted stubby shoe/boot pad resting at Z=0.0..0.075, toe extending toward -Y (glTF +Z)
    bm_add_box(bm_f, (0.110, 0.165, 0.070), loc=(0.0, -0.025, 0.036), bevel=0.020)
    bm_add_cyl(bm_f, 0.044, 0.052, 0.042, 16, loc=(0.0, 0.0, 0.088))
    finalize_bm_object(bm_f, "FootPad", mat_shoe, parent=root)

    bm_p = bmesh.new()
    bm_add_cyl(bm_p, 0.032, 0.036, 0.145, 16, loc=(0.0, 0.0, 0.165))
    bm_add_torus(bm_p, 0.042, 0.010, 16, 8, loc=(0.0, 0.0, 0.115), rot_deg=(90.0, 0.0, 0.0))
    finalize_bm_object(bm_p, "AnklePiston", mat_piston, parent=root)
    return root


def build_limb_wheel_truck_leg() -> bpy.types.Object:
    """Forged aluminum skateboard truck hanger + kingpin strut + beveled urethane wheel resting at Z=0."""
    mat_truck = make_pbr_mat("Mat_TruckMetal", (0.76, 0.79, 0.84), roughness=0.24, metallic=0.86)
    mat_wheel = make_pbr_mat("Mat_UrethaneWheel", (0.94, 0.36, 0.22), roughness=0.30, metallic=0.05, coat=0.6)
    root = bpy.data.objects.new("LimbRoot_wheel_truck_leg", None)
    bpy.context.scene.collection.objects.link(root)

    # Beveled rolling urethane wheel centered at Z=0.062 (bottom flush at Z=0.0!)
    bm_w = bmesh.new()
    bm_add_cyl(bm_w, 0.062, 0.062, 0.054, 20, loc=(0.0, 0.0, 0.062), rot_deg=(0.0, 90.0, 0.0))
    bm_add_torus(bm_w, 0.050, 0.012, 18, 8, loc=(0.0, 0.0, 0.062), rot_deg=(0.0, 90.0, 0.0))
    finalize_bm_object(bm_w, "UrethaneWheel", mat_wheel, parent=root)

    # Forged truck hanger + angled kingpin leg rising to Z=0.28
    bm_t = bmesh.new()
    bm_add_cyl(bm_t, 0.018, 0.018, 0.092, 12, loc=(0.0, 0.0, 0.062), rot_deg=(0.0, 90.0, 0.0))
    bm_add_cyl(bm_t, 0.024, 0.032, 0.195, 14, loc=(0.0, 0.0, 0.165))
    bm_add_box(bm_t, (0.072, 0.082, 0.024), loc=(0.0, 0.0, 0.268), bevel=0.005)
    finalize_bm_object(bm_t, "TruckHanger", mat_truck, parent=root)
    return root


def build_limb_braided_cord_leg() -> bpy.types.Object:
    """Ribbed flexible braided cable leg with gold-plated audio/USB ferrule boot resting at Z=0."""
    mat_cord = make_pbr_mat("Mat_BraidedCord", (0.16, 0.19, 0.25), roughness=0.58, metallic=0.12)
    mat_gold = make_pbr_mat("Mat_CordGold", (0.90, 0.72, 0.28), roughness=0.20, metallic=0.90)
    root = bpy.data.objects.new("LimbRoot_braided_cord_leg", None)
    bpy.context.scene.collection.objects.link(root)

    bm_c = bmesh.new()
    pts = [(0.0, 0.0, 0.25), (0.0, 0.022, 0.18), (0.0, 0.012, 0.11), (0.0, -0.010, 0.055)]
    bm_add_tube(bm_c, pts, [0.028, 0.025, 0.026, 0.030], segs=12)
    for rz in (0.11, 0.15, 0.19, 0.23):
        bm_add_torus(bm_c, 0.029, 0.006, 14, 6, loc=(0.0, 0.012, rz), rot_deg=(90.0, 0.0, 0.0))
    finalize_bm_object(bm_c, "BraidedLegCord", mat_cord, parent=root)

    bm_g = bmesh.new()
    bm_add_box(bm_g, (0.084, 0.125, 0.052), loc=(0.0, -0.026, 0.026), bevel=0.015)
    finalize_bm_object(bm_g, "FerruleBoot", mat_gold, parent=root)
    return root


def build_limb_braided_cord_arm() -> bpy.types.Object:
    """Curved braided cord arm extending outward (+X) with molded connector hand."""
    mat_cord = make_pbr_mat("Mat_BraidedCordArm", (0.16, 0.19, 0.25), roughness=0.58, metallic=0.12)
    mat_plug = make_pbr_mat("Mat_CordPlug", (0.28, 0.88, 0.84), roughness=0.25, emission=(0.18, 0.82, 0.78), emission_strength=0.6)
    root = bpy.data.objects.new("LimbRoot_braided_cord_arm", None)
    bpy.context.scene.collection.objects.link(root)

    bm_c = bmesh.new()
    pts = [(0.0, 0.0, 0.0), (0.08, -0.02, -0.03), (0.15, -0.05, -0.08), (0.20, -0.08, -0.05)]
    bm_add_tube(bm_c, pts, [0.026, 0.022, 0.022, 0.028], segs=12)
    finalize_bm_object(bm_c, "BraidedArmCord", mat_cord, parent=root)

    bm_h = bmesh.new()
    bm_add_sphere(bm_h, 0.042, scale=(1.15, 1.0, 0.90), segs=14, rings=8, loc=(0.22, -0.09, -0.04))
    finalize_bm_object(bm_h, "CordMitten", mat_plug, parent=root)
    return root


def build_limb_ceramic_pot_foot() -> bpy.types.Object:
    """Stubby glazed stoneware cabriole planter foot resting flush at Z=0 with warm bisque footpad."""
    mat_glaze = make_pbr_mat("Mat_PotFootGlaze", (0.20, 0.50, 0.54), roughness=0.22, metallic=0.05, coat=0.85)
    mat_bisque = make_pbr_mat("Mat_PotFootBisque", (0.76, 0.62, 0.48), roughness=0.78, metallic=0.02)
    root = bpy.data.objects.new("LimbRoot_ceramic_pot_foot", None)
    bpy.context.scene.collection.objects.link(root)

    bm_g = bmesh.new()
    bm_add_cyl(bm_g, 0.058, 0.044, 0.160, 16, loc=(0.0, 0.0, 0.115))
    bm_add_sphere(bm_g, 0.062, scale=(1.05, 1.25, 0.72), segs=16, rings=10, loc=(0.0, -0.015, 0.058))
    finalize_bm_object(bm_g, "GlazedPotFoot", mat_glaze, parent=root)

    bm_b = bmesh.new()
    bm_add_cyl(bm_b, 0.056, 0.052, 0.028, 16, loc=(0.0, -0.012, 0.014))
    finalize_bm_object(bm_b, "BisqueFootPad", mat_bisque, parent=root)
    return root


def build_limb_floating_orbit_bow() -> bpy.types.Object:
    """Sculpted Pernambuco violin bow with horsehair ribbon & ebony frog (orbits floating violin!)."""
    mat_wood = make_pbr_mat("Mat_BowWood", (0.48, 0.22, 0.10), roughness=0.28, coat=0.72)
    mat_hair = make_pbr_mat("Mat_BowHair", (0.96, 0.94, 0.86), roughness=0.45, emission=(1.0, 0.92, 0.68), emission_strength=0.45)
    mat_frog = make_pbr_mat("Mat_BowFrog", (0.10, 0.09, 0.09), roughness=0.30, metallic=0.25)
    root = bpy.data.objects.new("LimbRoot_floating_orbit_bow", None)
    bpy.context.scene.collection.objects.link(root)

    bm_w = bmesh.new()
    pts = [(0.0, 0.0, -0.34), (0.0, 0.018, -0.10), (0.0, 0.022, 0.12), (0.0, 0.0, 0.34)]
    bm_add_tube(bm_w, pts, [0.012, 0.011, 0.010, 0.008], segs=10)
    finalize_bm_object(bm_w, "BowStick", mat_wood, parent=root)

    bm_h = bmesh.new()
    bm_add_box(bm_h, (0.010, 0.006, 0.64), loc=(0.0, -0.016, 0.0), bevel=0.001)
    finalize_bm_object(bm_h, "BowHorsehair", mat_hair, parent=root)

    bm_f = bmesh.new()
    bm_add_box(bm_f, (0.024, 0.036, 0.068), loc=(0.0, -0.006, -0.31), bevel=0.004)
    bm_add_box(bm_f, (0.018, 0.028, 0.036), loc=(0.0, -0.008, 0.335), bevel=0.003)
    finalize_bm_object(bm_f, "BowFrog", mat_frog, parent=root)
    return root


def build_limb_floating_orbit_ring() -> bpy.types.Object:
    """Faceted brass & luminous sapphire gyroscopic orbital vane (orbits floating watches/prisms!)."""
    mat_brass = make_pbr_mat("Mat_OrbitBrass", (0.88, 0.70, 0.30), roughness=0.20, metallic=0.88)
    mat_gem = make_pbr_mat("Mat_OrbitGem", (0.35, 0.78, 1.0), roughness=0.10, emission=(0.35, 0.78, 1.0), emission_strength=1.5)
    root = bpy.data.objects.new("LimbRoot_floating_orbit_ring", None)
    bpy.context.scene.collection.objects.link(root)

    bm_r = bmesh.new()
    bm_add_torus(bm_r, 0.115, 0.014, 24, 10)
    finalize_bm_object(bm_r, "OrbitRing", mat_brass, parent=root)

    bm_g = bmesh.new()
    for a in (0.0, math.pi * 0.5, math.pi, math.pi * 1.5):
        bm_add_sphere(bm_g, 0.022, scale=(1.0, 0.65, 1.0), segs=12, rings=8, loc=(math.cos(a) * 0.115, 0.0, math.sin(a) * 0.115))
    finalize_bm_object(bm_g, "OrbitGems", mat_gem, parent=root)
    return root


BUILDERS = {
    # 8 Object-Integrated Expressive Face Archetypes
    "face_aperture_lens_iris": build_face_aperture_lens_iris,
    "face_led_pixel_visor": build_face_led_pixel_visor,
    "face_glowing_slot_eyes": build_face_glowing_slot_eyes,
    "face_acoustic_fhole_eyes": build_face_acoustic_fhole_eyes,
    "face_carved_ceramic_eyes": build_face_carved_ceramic_eyes,
    "face_watch_dial_eyes": build_face_watch_dial_eyes,
    "face_button_stitch_eyes": build_face_button_stitch_eyes,
    "face_sticker_decal_eyes": build_face_sticker_decal_eyes,
    # 5 Object-Matched Modular Limb Kits (7 GLBs)
    "limb_stubby_mechanical_foot": build_limb_stubby_mechanical_foot,
    "limb_wheel_truck_leg": build_limb_wheel_truck_leg,
    "limb_braided_cord_leg": build_limb_braided_cord_leg,
    "limb_braided_cord_arm": build_limb_braided_cord_arm,
    "limb_ceramic_pot_foot": build_limb_ceramic_pot_foot,
    "limb_floating_orbit_bow": build_limb_floating_orbit_bow,
    "limb_floating_orbit_ring": build_limb_floating_orbit_ring,
}


def main() -> None:
    OUT_PARTS_DIR.mkdir(parents=True, exist_ok=True)
    GODOT_PARTS_DIR.mkdir(parents=True, exist_ok=True)
    results = []
    for name, fn in BUILDERS.items():
        bpy.ops.wm.read_factory_settings(use_empty=True)
        root = fn()
        out_glb = OUT_PARTS_DIR / f"{name}.glb"
        res = export_hierarchy_glb(root, out_glb)
        shutil.copy2(out_glb, GODOT_PARTS_DIR / out_glb.name)
        results.append(res)
        print(f"OK {name:30s} tris={res['tris']:4d} bytes={res['bytes']:6d} non_manifold={res['non_manifold_edges']} qa={res['qa_passed']}")

    all_passed = all(r["qa_passed"] for r in results)
    report = {
        "schema_version": "scanmon.object_chassis_kits_qa.v1",
        "blender_version": bpy.app.version_string,
        "asset_count": len(results),
        "all_qa_passed": all_passed,
        "assets": results,
    }
    report_path = OUT_PARTS_DIR / "object_chassis_kits_qa_report.json"
    report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    if not all_passed:
        print("FAIL: One or more object chassis kits failed QA!", file=sys.stderr)
        sys.exit(1)
    print(f"ALL {len(results)}/15 OBJECT-CHASSIS FACE & LIMB KITS PASSED QA AND SYNCED!")


if __name__ == "__main__":
    main()
