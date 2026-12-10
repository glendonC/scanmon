#!/usr/bin/env python3
"""
Sculpted Leica-Aperture Walk-Through 3D Portal Ring (Blender 5.2.3 LTS).

Generates `leica_portal_ring.glb` (ZERO raw Godot primitives!) exported to:
  tools/world-lab/outputs/props/leica_portal_ring.glb
  client/godot-app/assets/world/props/leica_portal_ring.glb
"""

import math
import shutil
from pathlib import Path

import bpy
import bmesh

REPO_ROOT = Path(__file__).resolve().parents[3]
OUT_DIR = REPO_ROOT / "tools" / "world-lab" / "outputs" / "props"
GODOT_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "world" / "props"


def make_mat(name, rgba, roughness=0.35, metallic=0.82, emission=None, emission_strength=0.0):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (rgba[0], rgba[1], rgba[2], 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if emission and emission_strength > 0.0:
            if "Emission Color" in bsdf.inputs:
                bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
            if "Emission Strength" in bsdf.inputs:
                bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def add_torus_ring(name, center_z, major_r, minor_r, maj_segs, min_segs, mat):
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    rings = []
    for i in range(maj_segs):
        theta = (i / maj_segs) * math.tau
        ct, st = math.cos(theta), math.sin(theta)
        ring = []
        for j in range(min_segs):
            phi = (j / min_segs) * math.tau
            cp, sp = math.cos(phi), math.sin(phi)
            r = major_r + minor_r * cp
            x = ct * r
            y = minor_r * sp
            z = center_z + st * r
            ring.append(bm.verts.new((x, y, z)))
        rings.append(ring)
    for i in range(maj_segs):
        ni = (i + 1) % maj_segs
        for j in range(min_segs):
            nj = (j + 1) % min_segs
            bm.faces.new((rings[i][j], rings[ni][j], rings[ni][nj], rings[i][nj]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def add_box(name, loc, scale, mat, rot=(0.0, 0.0, 0.0), bevel=0.02):
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=scale, verts=bm.verts)
    if bevel > 0.0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=2, affect="EDGES")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.rotation_euler = rot
    obj.data.materials.append(mat)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m_gunmetal = make_mat("AnodizedGunmetal", (0.14, 0.16, 0.20), roughness=0.32, metallic=0.86)
    m_knurl = make_mat("KnurledAlloy", (0.24, 0.27, 0.32), roughness=0.42, metallic=0.88)
    m_brass = make_mat("OpticalBrass", (0.86, 0.68, 0.28), roughness=0.26, metallic=0.90)
    m_leica_red = make_mat("LeicaEmber", (0.88, 0.16, 0.14), roughness=0.28, metallic=0.35, emission=(0.95, 0.22, 0.16), emission_strength=1.2)
    m_cyan_rim = make_mat("OpticalCyanRim", (0.28, 0.90, 1.0), roughness=0.18, metallic=0.20, emission=(0.28, 0.90, 1.0), emission_strength=1.8)
    m_plinth = make_mat("BasaltPlinth", (0.16, 0.18, 0.22), roughness=0.72, metallic=0.12)

    center_z = 1.88
    # 1. Outer Leica M-lens housing ring (3.2m clear walk-through inner diameter)
    add_torus_ring("OuterApertureRing", center_z, 1.72, 0.18, 40, 12, m_gunmetal)
    # 2. Inner luminous optical calibration lip
    add_torus_ring("InnerOpticalGlowRing", center_z, 1.54, 0.036, 40, 8, m_cyan_rim)
    # 3. Brass chamfered focus bezel ring
    add_torus_ring("BrassFocusBezel", center_z, 1.86, 0.042, 40, 8, m_brass)

    # 4. 24 Precision Knurled Lens Focus Grip Ribs around outer circumference
    for i in range(24):
        a = (i / 24.0) * math.tau
        if math.sin(a) < -0.78:  # keep bottom plinth contact clean
            continue
        x = math.cos(a) * 1.91
        z = center_z + math.sin(a) * 1.91
        add_box(f"Knurl_{i}", (x, 0.0, z), (0.09, 0.34, 0.07), m_knurl, rot=(0.0, -a, 0.0), bevel=0.01)

    # 5. 8 Sculpted Leica Optical Aperture Iris Blade Tabs tucking cleanly into the outer collar
    for i in range(8):
        a = (i / 8.0) * math.tau + 0.20
        x = math.cos(a) * 1.59
        z = center_z + math.sin(a) * 1.59
        add_box(f"IrisBlade_{i}", (x, 0.06, z), (0.32, 0.05, 0.14), m_knurl, rot=(0.0, -(a + 0.52), 0.0), bevel=0.008)

    # 6. Signature Leica Red Optical Registration Medallion at 12 o'clock top crown!
    add_box("LeicaCrownHousing", (0.0, 0.0, center_z + 1.96), (0.56, 0.32, 0.24), m_gunmetal, bevel=0.03)
    add_box("LeicaRedDot", (0.0, -0.17, center_z + 1.96), (0.18, 0.06, 0.18), m_leica_red, bevel=0.02)
    add_box("LeicaRedDotBack", (0.0, 0.17, center_z + 1.96), (0.18, 0.06, 0.18), m_leica_red, bevel=0.02)

    # 7. Grounded Walk-Through Threshold Plinth (low flush 0.08m ramp so player walks smoothly right through!)
    add_box("ThresholdBase", (0.0, 0.0, 0.04), (3.45, 0.92, 0.08), m_plinth, bevel=0.02)
    add_box("PylonL", (-1.62, 0.0, 0.32), (0.54, 0.62, 0.64), m_gunmetal, bevel=0.04)
    add_box("PylonR", (1.62, 0.0, 0.32), (0.54, 0.62, 0.64), m_gunmetal, bevel=0.04)

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    GODOT_DIR.mkdir(parents=True, exist_ok=True)
    out_path = OUT_DIR / "leica_portal_ring.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(out_path),
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_normals=True,
        export_texcoords=False,
    )
    shutil.copy2(out_path, GODOT_DIR / "leica_portal_ring.glb")
    print(f"Exported leica_portal_ring.glb: {out_path.stat().st_size / 1024.0:.1f} KB")


if __name__ == "__main__":
    main()
