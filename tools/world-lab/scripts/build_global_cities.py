#!/usr/bin/env python3
"""
Blender 5.2.3 LTS Bespoke Hero Landmarks + 14-City Modular Config Builder.

Runs inside Blender 5.2.3 LTS:
  /opt/homebrew/bin/blender --background --python tools/world-lab/scripts/build_global_cities.py

Outputs:
  1. 11 compact bespoke hero landmark GLBs (0 raw Godot primitives, <= 120 KB each!) in:
       tools/world-lab/outputs/cities/landmarks/*.glb
     synced byte-identical to:
       client/godot-app/assets/world/cities/landmarks/*.glb
  2. 15 clean data-driven city JSON specifications (all 14 base cities + Tokyo metadata) in:
       client/godot-app/assets/world/cities/<city_id>.json
"""

import json
import math
import os
import shutil
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Euler, Matrix, Vector

REPO_ROOT = Path(__file__).resolve().parents[3]
OUT_GLB_DIR = REPO_ROOT / "tools" / "world-lab" / "outputs" / "cities" / "landmarks"
GODOT_GLB_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "world" / "cities" / "landmarks"
GODOT_CITY_JSON_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "world" / "cities"


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name: str, rgba, roughness=0.65, metallic=0.05, emission=None, emission_strength=0.0):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (rgba[0], rgba[1], rgba[2], 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if emission is not None and emission_strength > 0.0:
            if "Emission Color" in bsdf.inputs:
                bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
            if "Emission Strength" in bsdf.inputs:
                bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def add_box(name, loc, scale, mat, rot=(0.0, 0.0, 0.0), bevel=0.0):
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


def add_cylinder(name, loc, r1, r2, depth, segs, mat, rot=(0.0, 0.0, 0.0)):
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=depth)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.rotation_euler = rot
    obj.data.materials.append(mat)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def add_arch_span(name, center_loc, span_x, rise_z, depth_y, thickness, segs, mat):
    """Builds a sculpted semicircular arch ring centered at center_loc (feet at center_loc.z)."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    r_inner = max(0.3, span_x * 0.5)
    r_outer = r_inner + thickness
    half_y = depth_y * 0.5
    ring_verts = []
    for i in range(segs + 1):
        a = math.pi * (i / segs)
        ca, sa = math.cos(a), math.sin(a)
        v_in_f = bm.verts.new((ca * r_inner, -half_y, sa * rise_z))
        v_in_b = bm.verts.new((ca * r_inner, half_y, sa * rise_z))
        v_out_f = bm.verts.new((ca * r_outer, -half_y, sa * (rise_z + thickness)))
        v_out_b = bm.verts.new((ca * r_outer, half_y, sa * (rise_z + thickness)))
        ring_verts.append((v_in_f, v_in_b, v_out_f, v_out_b))
    for i in range(segs):
        a0, a1, a2, a3 = ring_verts[i]
        b0, b1, b2, b3 = ring_verts[i + 1]
        for quad in [
            (a0, b0, b2, a2),
            (a1, a3, b3, b1),
            (a2, b2, b3, a3),
            (a0, a1, b1, b0),
        ]:
            try:
                bm.faces.new(quad)
            except ValueError:
                pass
    # Caps
    a0, a1, a2, a3 = ring_verts[0]
    bm.faces.new((a0, a2, a3, a1))
    e0, e1, e2, e3 = ring_verts[-1]
    bm.faces.new((e0, e1, e3, e2))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = center_loc
    obj.data.materials.append(mat)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def export_landmark(filename: str):
    OUT_GLB_DIR.mkdir(parents=True, exist_ok=True)
    GODOT_GLB_DIR.mkdir(parents=True, exist_ok=True)
    out_path = OUT_GLB_DIR / filename
    bpy.ops.export_scene.gltf(
        filepath=str(out_path),
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_normals=True,
        export_texcoords=False,
    )
    size_kb = out_path.stat().st_size / 1024.0
    shutil.copy2(out_path, GODOT_GLB_DIR / filename)
    print(f"  [GLB] {filename}: {size_kb:.1f} KB")
    return size_kb


# =============================================================================
# 11 Bespoke Blender 5.2.3 LTS Hero Landmarks (One per New Global City!)
# =============================================================================

def build_singapore_supertree():
    clear_scene()
    m_steel = make_mat("SupertreeSteel", (0.46, 0.24, 0.42), roughness=0.45, metallic=0.55)
    m_foliage = make_mat("SupertreeFoliage", (0.14, 0.48, 0.28), roughness=0.78, metallic=0.02)
    m_canopy = make_mat("SupertreeCanopy", (0.58, 0.22, 0.46), roughness=0.38, metallic=0.45)
    m_glow = make_mat("SupertreeGlow", (0.28, 0.94, 0.80), roughness=0.2, emission=(0.24, 0.92, 0.78), emission_strength=1.4)
    m_stone = make_mat("MarinaBase", (0.76, 0.74, 0.70), roughness=0.72)

    # Raised botanical planter plinth
    add_cylinder("PlinthBase", (0, 0, 0.35), 4.2, 3.9, 0.7, 16, m_stone)
    add_cylinder("CoreTrunkLow", (0, 0, 2.8), 1.75, 0.95, 4.6, 12, m_foliage)
    add_cylinder("CoreTrunkMid", (0, 0, 6.8), 0.95, 1.35, 3.8, 12, m_foliage)
    add_cylinder("FlaredCanopy", (0, 0, 9.6), 1.45, 5.4, 2.2, 16, m_canopy)
    add_cylinder("CanopyRimGlow", (0, 0, 10.72), 5.35, 5.45, 0.22, 18, m_glow)
    # 12 curving sculptural steel exoskeleton ribs around the bionic trunk
    for i in range(12):
        ang = (i / 12.0) * math.tau
        for seg, (r_s, z_s, tilt) in enumerate([(2.1, 2.2, -0.18), (1.35, 6.0, 0.14), (3.4, 9.3, 0.74)]):
            x = math.cos(ang) * r_s
            y = math.sin(ang) * r_s
            add_box(f"Rib_{i}_{seg}", (x, y, z_s), (0.18, 0.18, 3.6), m_steel, rot=(0.0, tilt, ang))
    # Two flanking smaller sister Supertrees creating an iconic Grove silhouette
    for side, sx, sy, sc in [("W", -6.4, -1.8, 0.64), ("E", 6.4, -1.8, 0.68)]:
        add_cylinder(f"SisPlinth_{side}", (sx, sy, 0.25), 2.3 * sc, 2.1 * sc, 0.5, 12, m_stone)
        add_cylinder(f"SisTrunk_{side}", (sx, sy, 3.6 * sc), 1.0 * sc, 0.75 * sc, 6.6 * sc, 10, m_foliage)
        add_cylinder(f"SisCanopy_{side}", (sx, sy, 7.6 * sc), 0.9 * sc, 3.8 * sc, 1.7 * sc, 12, m_canopy)
        add_cylinder(f"SisGlow_{side}", (sx, sy, 8.5 * sc), 3.7 * sc, 3.8 * sc, 0.16, 12, m_glow)
    return export_landmark("landmark_singapore_supertree.glb")


def build_peshawar_jharoka_arch():
    clear_scene()
    m_sand = make_mat("PeshawarSandstone", (0.76, 0.58, 0.40), roughness=0.80)
    m_cedar = make_mat("CarvedCedar", (0.34, 0.20, 0.12), roughness=0.68)
    m_brass = make_mat("BazaarBrass", (0.86, 0.66, 0.26), roughness=0.30, metallic=0.85)
    m_lantern = make_mat("SpiceLantern", (1.0, 0.76, 0.32), roughness=0.25, emission=(1.0, 0.70, 0.26), emission_strength=1.6)
    m_tile = make_mat("BazaarTurquoise", (0.16, 0.54, 0.56), roughness=0.42)

    # Twin sandstone bazaar piers framing wide walkable 5.4m archway
    for side, sx in [("L", -3.4), ("R", 3.4)]:
        add_box(f"Pier_{side}", (sx, 0, 2.7), (1.7, 1.8, 5.4), m_sand, bevel=0.06)
        add_box(f"PierTrim_{side}", (sx, 0, 5.45), (1.95, 2.05, 0.32), m_cedar)
        # Projecting carved cedar Jharoka balcony bay on upper facade
        add_box(f"Jharoka_{side}", (sx, -1.05, 4.1), (1.55, 0.85, 1.75), m_cedar, bevel=0.04)
        add_box(f"JharokaRoof_{side}", (sx, -1.10, 5.15), (1.85, 1.08, 0.26), m_cedar)
        add_box(f"JharokaLattice_{side}", (sx, -1.49, 4.1), (1.15, 0.08, 1.12), m_tile)
        # Crown dome finial
        add_cylinder(f"DomeBase_{side}", (sx, 0, 5.95), 0.75, 0.72, 0.7, 10, m_sand)
        add_cylinder(f"DomeTop_{side}", (sx, 0, 6.75), 0.72, 0.08, 0.9, 10, m_tile)
        add_cylinder(f"Finial_{side}", (sx, 0, 7.35), 0.06, 0.02, 0.55, 8, m_brass)
    # Central scalloped bazaar arch + carved cedar frieze
    add_arch_span("BazaarArch", (0, 0, 3.0), 5.2, 2.3, 1.5, 0.65, 14, m_sand)
    add_box("UpperParapet", (0, 0, 6.0), (8.6, 1.6, 0.9), m_sand, bevel=0.05)
    add_box("CarvedFrieze", (0, -0.82, 5.95), (7.6, 0.12, 0.52), m_cedar)
    # Hanging brass spice-bazaar lanterns under the arch
    for lx, lz in [(-1.6, 4.65), (0.0, 5.0), (1.6, 4.65)]:
        add_cylinder(f"Chain_{lx}", (lx, 0, lz + 0.45), 0.02, 0.02, 0.7, 6, m_brass)
        add_cylinder(f"Lantern_{lx}", (lx, 0, lz), 0.20, 0.14, 0.42, 8, m_lantern)
    return export_landmark("landmark_peshawar_jharoka_arch.glb")


def build_nouakchott_pirogue_arch():
    clear_scene()
    m_ochre = make_mat("SaharanOchre", (0.84, 0.66, 0.42), roughness=0.84)
    m_terra = make_mat("DesertTerra", (0.72, 0.42, 0.26), roughness=0.80)
    m_blue = make_mat("PirogueCobalt", (0.14, 0.44, 0.74), roughness=0.45)
    m_gold = make_mat("PirogueGold", (0.94, 0.74, 0.22), roughness=0.40)
    m_emerald = make_mat("PirogueEmerald", (0.16, 0.62, 0.42), roughness=0.45)
    m_cloth = make_mat("MarketAwning", (0.94, 0.88, 0.76), roughness=0.88)

    # Sunlit Saharan ochre coastal gateway arch (walkable 5.0m span)
    for side, sx in [("L", -3.2), ("R", 3.2)]:
        add_box(f"WallPier_{side}", (sx, 0, 2.3), (1.5, 1.5, 4.6), m_ochre, bevel=0.06)
        add_box(f"Trim_{side}", (sx, -0.78, 3.6), (1.1, 0.08, 0.42), m_terra)
    add_arch_span("SaharanArch", (0, 0, 2.6), 5.0, 2.1, 1.4, 0.58, 12, m_ochre)
    add_box("CrenellationBar", (0, 0, 5.35), (8.2, 1.5, 0.55), m_ochre)
    for ci in range(-3, 4):
        add_box(f"Merlon_{ci}", (ci * 1.18, 0, 5.88), (0.55, 0.65, 0.55), m_terra)
    # Market shade awning extending to east side
    add_box("MarketPole", (5.8, -1.6, 1.65), (0.12, 0.12, 3.3), m_terra)
    add_box("MarketCanopy", (4.8, -0.8, 3.25), (2.6, 2.2, 0.10), m_cloth, rot=(0.16, 0.0, 0.0))
    # Iconic hand-painted Mauritanian Atlantic fishing pirogue displayed on boardwalk cradle (west side)
    px, py = -5.8, -0.9
    add_box("PirogueHull", (px, py, 0.68), (1.35, 5.4, 0.78), m_blue, rot=(0.0, 0.0, 0.22), bevel=0.14)
    add_box("PirogueStripe", (px, py, 0.86), (1.42, 4.9, 0.22), m_gold, rot=(0.0, 0.0, 0.22))
    add_box("PirogueTrim", (px, py, 1.04), (1.40, 4.6, 0.14), m_emerald, rot=(0.0, 0.0, 0.22))
    add_box("PirogueProw", (px - 0.55, py + 2.6, 1.35), (0.36, 0.95, 1.25), m_terra, rot=(-0.38, 0.0, 0.22))
    add_box("PirogueMast", (px, py - 0.2, 2.45), (0.10, 0.10, 3.4), m_ochre)
    return export_landmark("landmark_nouakchott_pirogue_arch.glb")


def build_rosario_flag_memorial():
    clear_scene()
    m_trav = make_mat("TravertineStone", (0.86, 0.82, 0.75), roughness=0.72)
    m_trav_dark = make_mat("TravertineBase", (0.72, 0.68, 0.62), roughness=0.78)
    m_sky = make_mat("ArgentinaCeleste", (0.42, 0.74, 0.94), roughness=0.55)
    m_white = make_mat("FlagWhite", (0.96, 0.97, 0.99), roughness=0.55)
    m_bronze = make_mat("CivicBronze", (0.64, 0.48, 0.24), roughness=0.35, metallic=0.80)

    # Monumental stepped travertine plaza plinth + central obelisk tower
    add_box("BaseStep1", (0, 0, 0.24), (9.8, 4.6, 0.48), m_trav_dark)
    add_box("BaseStep2", (0, 0, 0.64), (8.4, 3.6, 0.34), m_trav)
    # 6 classical travertine propylaea columns flanking center
    for i, cx in enumerate([-3.5, -2.1, -0.7, 0.7, 2.1, 3.5]):
        add_box(f"Col_{i}", (cx, -0.85, 3.1), (0.48, 0.48, 4.6), m_trav)
    add_box("ColonnadeLint", (0, -0.85, 5.65), (8.2, 0.95, 0.65), m_trav)
    # Tapered Monumental Flag Memorial Obelisk rising behind colonnade
    add_box("ObeliskLow", (0, 0.75, 4.6), (2.2, 1.5, 7.8), m_trav, bevel=0.05)
    add_box("ObeliskHigh", (0, 0.75, 10.2), (1.55, 1.1, 4.4), m_trav, bevel=0.04)
    add_box("FlameBronze", (0, -1.6, 1.35), (1.1, 0.75, 0.9), m_bronze)
    # Ceremonial sky-blue & white Argentine civic banner flanking mast
    add_cylinder("FlagPole", (5.6, -1.2, 4.4), 0.08, 0.05, 8.8, 8, m_bronze)
    add_box("FlagTop", (6.5, -1.2, 8.35), (1.8, 0.06, 0.34), m_sky)
    add_box("FlagMid", (6.5, -1.2, 8.00), (1.8, 0.06, 0.34), m_white)
    add_box("FlagBot", (6.5, -1.2, 7.65), (1.8, 0.06, 0.34), m_sky)
    return export_landmark("landmark_rosario_flag_memorial.glb")


def build_santiago_lastarria_arch():
    clear_scene()
    m_stucco = make_mat("LastarriaCream", (0.88, 0.80, 0.68), roughness=0.76)
    m_terracotta = make_mat("ChileRoofTile", (0.72, 0.34, 0.22), roughness=0.72)
    m_iron = make_mat("WroughtIron", (0.16, 0.18, 0.22), roughness=0.38, metallic=0.82)
    m_copper = make_mat("AndeanCopper", (0.30, 0.62, 0.56), roughness=0.45, metallic=0.55)
    m_tile = make_mat("PaseoBlueTile", (0.20, 0.42, 0.68), roughness=0.35)

    # Neoclassical Barrio Lastarria twin-pier paseo gateway & tiled copper cupola
    for side, sx in [("L", -3.1), ("R", 3.1)]:
        add_box(f"Pier_{side}", (sx, 0, 2.45), (1.45, 1.45, 4.9), m_stucco, bevel=0.05)
        add_box(f"Pilaster_{side}", (sx, -0.76, 2.45), (0.55, 0.12, 4.3), m_stucco)
        add_box(f"TileBand_{side}", (sx, -0.78, 1.0), (1.25, 0.08, 0.65), m_tile)
    add_arch_span("LastarriaArch", (0, 0, 2.75), 4.8, 2.0, 1.35, 0.55, 12, m_stucco)
    add_box("PedimentBase", (0, 0, 5.45), (7.9, 1.6, 0.72), m_stucco)
    add_box("TileEave", (0, 0, 5.95), (8.2, 1.85, 0.32), m_terracotta)
    # Central bell-cupola with patinated Andean copper dome
    add_cylinder("CupolaDrum", (0, 0, 6.7), 1.05, 1.05, 1.2, 12, m_stucco)
    add_cylinder("CupolaDome", (0, 0, 7.8), 1.12, 0.12, 1.15, 12, m_copper)
    # Wrought-iron café lamp brackets
    for sx in [-2.35, 2.35]:
        add_box(f"Bracket_{sx}", (sx, -0.95, 3.9), (0.12, 0.75, 0.12), m_iron)
        add_cylinder(f"Lamp_{sx}", (sx, -1.25, 3.65), 0.18, 0.12, 0.38, 8, m_copper)
    return export_landmark("landmark_santiago_lastarria_arch.glb")


def build_manta_malecon_sail():
    clear_scene()
    m_sail = make_mat("TensionSail", (0.95, 0.96, 0.98), roughness=0.58)
    m_steel = make_mat("MarineSteel", (0.72, 0.76, 0.80), roughness=0.32, metallic=0.78)
    m_wood = make_mat("BoardwalkTeak", (0.58, 0.40, 0.24), roughness=0.72)
    m_teal = make_mat("PacificTeal", (0.12, 0.58, 0.68), roughness=0.38)
    m_coral = make_mat("HarborCoral", (0.88, 0.38, 0.24), roughness=0.45)

    # Raised coastal teak boardwalk deck
    add_box("Deck", (0, 0, 0.20), (10.2, 4.4, 0.40), m_wood)
    # Sweeping marine-steel curved masts + twin swooping white tension sails
    for side, sx, tilt in [("L", -3.8, -0.22), ("R", 3.8, 0.22)]:
        add_cylinder(f"Mast_{side}", (sx, 0, 3.1), 0.18, 0.11, 6.0, 10, m_steel, rot=(0.0, tilt, 0.0))
    add_cylinder("CenterMast", (0, -0.35, 3.8), 0.20, 0.12, 7.4, 10, m_steel)
    add_box("SailWingL", (-2.1, 0, 5.2), (4.6, 3.2, 0.10), m_sail, rot=(0.14, 0.28, 0.06))
    add_box("SailWingR", (2.1, 0, 5.2), (4.6, 3.2, 0.10), m_sail, rot=(0.14, -0.28, -0.06))
    # Painted Ecuadorian Pacific fishing panga boat perched on harbor cradle
    bx, by = 5.6, -1.0
    add_box("PangaHull", (bx, by, 0.65), (1.45, 4.6, 0.76), m_teal, rot=(0.0, 0.0, -0.32), bevel=0.14)
    add_box("PangaTrim", (bx, by, 0.96), (1.50, 4.4, 0.20), m_coral, rot=(0.0, 0.0, -0.32))
    return export_landmark("landmark_manta_malecon_sail.glb")


def build_toronto_distillery_arch():
    clear_scene()
    m_brick = make_mat("GooderhamBrick", (0.58, 0.26, 0.19), roughness=0.82)
    m_limestone = make_mat("OntarioStone", (0.78, 0.75, 0.69), roughness=0.76)
    m_iron = make_mat("StreetcarIron", (0.18, 0.20, 0.24), roughness=0.40, metallic=0.78)
    m_red = make_mat("TTCRed", (0.82, 0.16, 0.18), roughness=0.35)
    m_clock = make_mat("ClockFace", (0.98, 0.95, 0.86), roughness=0.25, emission=(0.98, 0.92, 0.75), emission_strength=0.9)

    # Victorian heritage brick piers with limestone quoins (walkable 5.4m span)
    for side, sx in [("L", -3.4), ("R", 3.4)]:
        add_box(f"BrickPier_{side}", (sx, 0, 2.7), (1.65, 1.55, 5.4), m_brick, bevel=0.04)
        add_box(f"StoneBase_{side}", (sx, 0, 0.45), (1.82, 1.72, 0.9), m_limestone)
        add_box(f"StoneCap_{side}", (sx, 0, 5.45), (1.86, 1.76, 0.30), m_limestone)
    add_arch_span("BrickArch", (0, 0, 3.0), 5.2, 2.1, 1.4, 0.62, 12, m_brick)
    # Central heritage Distillery clock gable & glowing clock face
    add_box("ClockTower", (0, 0, 6.2), (3.0, 1.65, 2.2), m_brick)
    add_box("GableRoof", (0, 0, 7.65), (3.3, 1.9, 0.55), m_iron)
    add_cylinder("ClockDial", (0, -0.84, 6.3), 0.68, 0.68, 0.10, 16, m_clock, rot=(math.pi * 0.5, 0, 0))
    # TTC streetcar overhead wire gantry & red signage banner
    add_box("SignBar", (0, -0.86, 5.25), (4.6, 0.12, 0.48), m_red)
    return export_landmark("landmark_toronto_distillery_arch.glb")


def build_san_salvador_palacio():
    clear_scene()
    m_ivory = make_mat("PalacioIvory", (0.92, 0.90, 0.85), roughness=0.68)
    m_cream = make_mat("PalacioTrim", (0.82, 0.78, 0.70), roughness=0.72)
    m_slate = make_mat("ColonialSlate", (0.28, 0.34, 0.42), roughness=0.60)
    m_gold = make_mat("CrestGold", (0.86, 0.68, 0.24), roughness=0.32, metallic=0.82)

    # Neoclassical Palacio Nacional colonial colonnade portico (walkable center arcade!)
    add_box("PlinthL", (-3.9, 0, 0.35), (3.0, 2.2, 0.70), m_cream)
    add_box("PlinthR", (3.9, 0, 0.35), (3.0, 2.2, 0.70), m_cream)
    for i, cx in enumerate([-4.8, -3.2, -2.0, 2.0, 3.2, 4.8]):
        add_cylinder(f"Col_{i}", (cx, 0, 2.9), 0.28, 0.24, 4.8, 12, m_ivory)
    add_arch_span("CenterPorticoArch", (0, 0, 3.2), 3.7, 1.75, 1.35, 0.48, 12, m_ivory)
    add_box("Entablature", (0, 0, 5.55), (10.8, 1.9, 0.78), m_ivory)
    add_box("Pediment", (0, 0, 6.45), (5.6, 1.75, 1.05), m_cream)
    add_box("RoofCap", (0, 0, 7.15), (6.0, 1.95, 0.32), m_slate)
    add_cylinder("NationalCrest", (0, -0.92, 6.42), 0.52, 0.52, 0.12, 12, m_gold, rot=(math.pi * 0.5, 0, 0))
    return export_landmark("landmark_san_salvador_palacio.glb")


def build_austin_soco_marquee():
    clear_scene()
    m_steel = make_mat("VintageSteel", (0.24, 0.28, 0.34), roughness=0.40, metallic=0.72)
    m_limestone = make_mat("TexasLimestone", (0.86, 0.80, 0.68), roughness=0.80)
    m_teal = make_mat("SoCoNeonTeal", (0.18, 0.86, 0.82), roughness=0.22, emission=(0.18, 0.86, 0.82), emission_strength=1.5)
    m_amber = make_mat("SoCoNeonAmber", (1.0, 0.54, 0.20), roughness=0.22, emission=(1.0, 0.54, 0.20), emission_strength=1.5)
    m_red = make_mat("MarqueeCrimson", (0.82, 0.20, 0.18), roughness=0.38)

    # Texas limestone pier bases + steel vintage SoCo live-music portal
    for side, sx in [("L", -3.4), ("R", 3.4)]:
        add_box(f"LimestoneBase_{side}", (sx, 0, 0.85), (1.45, 1.45, 1.7), m_limestone, bevel=0.05)
        add_box(f"SteelPost_{side}", (sx, 0, 3.6), (0.42, 0.42, 4.4), m_steel)
    # Vintage retro trapezoidal neon marquee spanning South Congress plaza
    add_box("MarqueeBody", (0, 0, 5.55), (8.2, 0.85, 1.35), m_red, bevel=0.06)
    add_box("NeonBorderTop", (0, -0.46, 6.18), (7.8, 0.08, 0.14), m_teal)
    add_box("NeonBorderBot", (0, -0.46, 4.92), (7.8, 0.08, 0.14), m_amber)
    # Sculpted oversized glowing electric-guitar silhouette crowning the marquee!
    add_cylinder("GuitarBodyLow", (0, -0.1, 7.25), 0.95, 0.95, 0.28, 14, m_amber, rot=(math.pi * 0.5, 0, 0))
    add_cylinder("GuitarBodyHi", (0.55, -0.1, 7.7), 0.68, 0.68, 0.28, 12, m_amber, rot=(math.pi * 0.5, 0, 0))
    add_box("GuitarNeck", (1.65, -0.1, 8.65), (2.4, 0.20, 0.26), m_teal, rot=(0.0, -0.68, 0.0))
    return export_landmark("landmark_austin_soco_marquee.glb")


def build_mexico_city_kiosco():
    clear_scene()
    m_terra = make_mat("CoyoacanTerra", (0.78, 0.36, 0.24), roughness=0.76)
    m_stone = make_mat("CanteraStone", (0.76, 0.72, 0.66), roughness=0.78)
    m_iron = make_mat("KioscoIron", (0.14, 0.28, 0.24), roughness=0.36, metallic=0.78)
    m_copper = make_mat("KioscoCopper", (0.24, 0.58, 0.48), roughness=0.40, metallic=0.58)
    m_papel_a = make_mat("PapelMagenta", (0.92, 0.20, 0.52), roughness=0.55)
    m_papel_b = make_mat("PapelMarigold", (0.98, 0.68, 0.14), roughness=0.55)
    m_papel_c = make_mat("PapelCyan", (0.14, 0.74, 0.84), roughness=0.55)

    # Octagonal Coyoacán cantera stone & terracotta plaza kiosco pavilion
    add_cylinder("KioscoBase", (0, 0, 0.45), 3.6, 3.4, 0.9, 8, m_stone)
    add_cylinder("KioscoTerracottaBand", (0, 0, 0.95), 3.45, 3.45, 0.25, 8, m_terra)
    for i in range(8):
        a = (i / 8.0) * math.tau
        add_cylinder(f"IronCol_{i}", (math.cos(a) * 2.95, math.sin(a) * 2.95, 2.75), 0.10, 0.09, 3.5, 8, m_iron)
    add_cylinder("RoofEave", (0, 0, 4.65), 3.85, 2.9, 0.65, 8, m_terra)
    add_cylinder("CopperDome", (0, 0, 5.75), 2.75, 0.32, 1.65, 10, m_copper)
    add_cylinder("Finial", (0, 0, 6.85), 0.12, 0.02, 0.75, 8, m_iron)
    # Festive Papel Picado paper banner garland radiating from kiosco eave!
    banner_mats = [m_papel_a, m_papel_b, m_papel_c]
    for bi in range(9):
        bx = -4.0 + bi * 1.0
        sag = -0.35 * math.sin((bi / 8.0) * math.pi)
        add_box(f"Papel_{bi}", (bx, -3.45, 4.35 + sag), (0.68, 0.04, 0.52), banner_mats[bi % 3])
    return export_landmark("landmark_mexico_city_kiosco.glb")


def build_sf_cablecar_victorian():
    clear_scene()
    m_sage = make_mat("PaintedLadySage", (0.48, 0.64, 0.58), roughness=0.70)
    m_cream = make_mat("VictorianTrim", (0.94, 0.91, 0.84), roughness=0.65)
    m_red = make_mat("CableCarCrimson", (0.76, 0.18, 0.16), roughness=0.38)
    m_gold = make_mat("CableCarBrass", (0.88, 0.70, 0.24), roughness=0.28, metallic=0.84)
    m_slate = make_mat("SFSlateRoof", (0.24, 0.28, 0.34), roughness=0.64)

    # Painted Lady Victorian bay-window pavilion + Powell-Hyde Cable-Car bell archway
    for side, sx in [("L", -3.3), ("R", 3.3)]:
        add_box(f"VicTower_{side}", (sx, 0, 2.7), (1.9, 1.9, 5.4), m_sage, bevel=0.05)
        # Signature protruding angled Victorian bay window
        add_box(f"BayWin_{side}", (sx, -1.12, 3.2), (1.35, 0.58, 2.6), m_cream, bevel=0.04)
        add_box(f"Mansard_{side}", (sx, 0, 5.95), (2.15, 2.15, 1.15), m_slate)
    add_arch_span("SFArch", (0, 0, 3.0), 4.9, 1.9, 1.4, 0.52, 12, m_cream)
    add_box("CableCarBanner", (0, -0.78, 5.35), (5.2, 0.14, 0.58), m_red)
    # Iconic brass cable-car turnaround bell hanging center-span
    add_cylinder("CableBell", (0, 0, 4.45), 0.34, 0.16, 0.45, 12, m_gold)
    add_cylinder("TurntableRing", (0, -3.2, 0.08), 3.1, 3.1, 0.16, 18, m_slate)
    add_box("TrackA", (-0.55, -3.2, 0.18), (0.10, 6.2, 0.06), m_gold)
    add_box("TrackB", (0.55, -3.2, 0.18), (0.10, 6.2, 0.06), m_gold)
    return export_landmark("landmark_sf_cablecar_victorian.glb")


# =============================================================================
# 14 Global Cities Modular Data-Driven Config Generator (JSON)
# =============================================================================

REGIONAL_CITY_CONFIGS = {
    "singapore_marina": {
        "city_id": "singapore_marina",
        "name": "Singapore",
        "country": "Singapore",
        "continent": "Asia",
        "district_title": "GARDENS SUPERTREE GROVE · MARINA BAY",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_singapore_supertree.glb",
        "landmark_pos": [0.0, 0.08, -16.5],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#8E968F",
        "plaza_accent": "#2EE0B8",
        "street_color": "#384048",
        "building_palette": ["#E6DFC8", "#9AC8BA", "#D8A6A8", "#8AB4C8", "#E4CE9C"],
        "roof_color": "#4C6A64",
        "foliage_kind": "tropical_palm",
        "foliage_color": "#2E8A4E",
        "weather_kind": "tropical_mist",
        "weather_color": "#B8F4EA",
        "has_rails": False,
        "has_banners": False,
        "water_edge": "south",
        "tod_day": {"sun_color": "#FFF6E6", "sun_energy": 1.24, "sky_top": "#2D7DC4", "sky_horizon": "#C4E6F0", "fog": "#C2E4EC"},
        "trainers": [
            {
                "id": "trainer_wei",
                "name": "Wei",
                "role": "MARINA BOTANICAL ENGINEER",
                "species_id": "species_glazebough",
                "species_name": "Glazebough",
                "spawn_pos": [-9.5, 0.08, -6.5],
                "beacon_color": "#2EE0B8",
                "coat": "#1F5E58", "scarf": "#E8C864", "trousers": "#262C34", "skin": "#DFBE9F", "hair": "#191A20",
            },
            {
                "id": "trainer_aisyah",
                "name": "Aisyah",
                "role": "KATONG PERANAKAN SCOUT",
                "species_id": "species_percolark",
                "species_name": "Percolark",
                "spawn_pos": [10.2, 0.08, -5.2],
                "beacon_color": "#F5A642",
                "coat": "#C85A6A", "scarf": "#38C8B0", "trousers": "#2B2F38", "skin": "#B88A66", "hair": "#1C1819",
            },
        ],
    },
    "peshawar_bazaar": {
        "city_id": "peshawar_bazaar",
        "name": "Peshawar",
        "country": "Pakistan",
        "continent": "Asia",
        "district_title": "QISSA KHWANI BAZAAR · JHAROKA COURTYARD",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_peshawar_jharoka_arch.glb",
        "landmark_pos": [0.0, 0.08, -16.0],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#B89A74",
        "plaza_accent": "#E69B3A",
        "street_color": "#6E5A46",
        "building_palette": ["#C69E72", "#AE8056", "#D4B48C", "#8C5E3E", "#C48D5E"],
        "roof_color": "#6E4A30",
        "foliage_kind": "courtyard_cypress",
        "foliage_color": "#3C6E42",
        "weather_kind": "warm_lantern_motes",
        "weather_color": "#FFD484",
        "has_rails": False,
        "has_banners": True,
        "banner_colors": ["#D8542A", "#E8B036", "#1F8078"],
        "water_edge": "",
        "tod_day": {"sun_color": "#FFEAD0", "sun_energy": 1.28, "sky_top": "#4A7EC0", "sky_horizon": "#E6D2B8", "fog": "#E4D2BA"},
        "trainers": [
            {
                "id": "trainer_tariq",
                "name": "Tariq",
                "role": "QISSA KHWANI BRASS SMITH",
                "species_id": "species_percolark",
                "species_name": "Percolark",
                "spawn_pos": [-9.2, 0.08, -6.0],
                "beacon_color": "#E69B3A",
                "coat": "#2E4E5E", "scarf": "#D99432", "trousers": "#3A312A", "skin": "#BD8E6A", "hair": "#1C1816",
            },
            {
                "id": "trainer_zara",
                "name": "Zara",
                "role": "BAZAAR STORYTELLER SCOUT",
                "species_id": "species_scrollquaver",
                "species_name": "Scrollquaver",
                "spawn_pos": [9.8, 0.08, -5.5],
                "beacon_color": "#48C4B4",
                "coat": "#8E2E3A", "scarf": "#E4BE68", "trousers": "#2A2830", "skin": "#C49774", "hair": "#1B1618",
            },
        ],
    },
    "nouakchott_atlantic": {
        "city_id": "nouakchott_atlantic",
        "name": "Nouakchott",
        "country": "Mauritania",
        "continent": "Africa",
        "district_title": "ATLANTIC BOARDWALK · SAHARAN MARKET",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_nouakchott_pirogue_arch.glb",
        "landmark_pos": [0.0, 0.08, -16.0],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#D4B688",
        "plaza_accent": "#2E84B8",
        "street_color": "#9A805E",
        "building_palette": ["#DEC298", "#C89E6C", "#E6D2B0", "#B88456", "#D6B07E"],
        "roof_color": "#A67C52",
        "foliage_kind": "date_palm",
        "foliage_color": "#3C7A46",
        "weather_kind": "saharan_breeze",
        "weather_color": "#F2D49E",
        "has_rails": False,
        "has_banners": True,
        "banner_colors": ["#1E68A8", "#E8B238", "#248C56"],
        "water_edge": "west",
        "tod_day": {"sun_color": "#FFF0D4", "sun_energy": 1.32, "sky_top": "#347CC4", "sky_horizon": "#E8DCC2", "fog": "#E8DCC4"},
        "trainers": [
            {
                "id": "trainer_aminata",
                "name": "Aminata",
                "role": "ATLANTIC HARBOR NAVIGATOR",
                "species_id": "species_tockwind",
                "species_name": "Tockwind",
                "spawn_pos": [-9.4, 0.08, -6.4],
                "beacon_color": "#E8A648",
                "coat": "#1E6696", "scarf": "#E6B442", "trousers": "#362E28", "skin": "#7C523B", "hair": "#171414",
            },
            {
                "id": "trainer_sidi",
                "name": "Sidi",
                "role": "SAHARAN ACOUSTIC SCOUT",
                "species_id": "species_shutterhop",
                "species_name": "Shutterhop",
                "spawn_pos": [9.6, 0.08, -5.0],
                "beacon_color": "#3CB896",
                "coat": "#D8C8AE", "scarf": "#247664", "trousers": "#302D2A", "skin": "#8A5E44", "hair": "#191616",
            },
        ],
    },
    "rosario_parana": {
        "city_id": "rosario_parana",
        "name": "Rosario",
        "country": "Argentina",
        "continent": "South America",
        "district_title": "FLAG MEMORIAL · PARANÁ RAMBLA",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_rosario_flag_memorial.glb",
        "landmark_pos": [0.0, 0.08, -17.0],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#C4BDB0",
        "plaza_accent": "#6BC4EE",
        "street_color": "#4E545C",
        "building_palette": ["#D8CFC0", "#C4B4A0", "#B8C4CC", "#D2C6B4", "#A8B2BA"],
        "roof_color": "#646B74",
        "foliage_kind": "jacaranda",
        "foliage_color": "#7B62C6",
        "weather_kind": "jacaranda_petals",
        "weather_color": "#9B82E6",
        "has_rails": False,
        "has_banners": False,
        "water_edge": "east",
        "tod_day": {"sun_color": "#FFF4E4", "sun_energy": 1.24, "sky_top": "#3C82CA", "sky_horizon": "#C8DFEE", "fog": "#C8DFEE"},
        "trainers": [
            {
                "id": "trainer_mateo",
                "name": "Mateo",
                "role": "PARANÁ RAMBLA SKATER",
                "species_id": "species_grindply",
                "species_name": "Grindply",
                "spawn_pos": [-9.6, 0.08, -6.0],
                "beacon_color": "#6BC4EE",
                "coat": "#2C6498", "scarf": "#F2F4F8", "trousers": "#2A2E36", "skin": "#D6B094", "hair": "#241D1A",
            },
            {
                "id": "trainer_valentina",
                "name": "Valentina",
                "role": "JACARANDA PLAZA ARCHIVIST",
                "species_id": "species_scrollquaver",
                "species_name": "Scrollquaver",
                "spawn_pos": [9.8, 0.08, -5.6],
                "beacon_color": "#B08CF5",
                "coat": "#664C94", "scarf": "#E6D8C4", "trousers": "#262832", "skin": "#DEBCA2", "hair": "#2E221D",
            },
        ],
    },
    "santiago_lastarria": {
        "city_id": "santiago_lastarria",
        "name": "Santiago",
        "country": "Chile",
        "continent": "South America",
        "district_title": "BARRIO LASTARRIA · ANDES PASEO",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_santiago_lastarria_arch.glb",
        "landmark_pos": [0.0, 0.08, -16.5],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#B6AFA2",
        "plaza_accent": "#8AB8EC",
        "street_color": "#4A4E56",
        "building_palette": ["#DECBB2", "#C89E82", "#D6C4A4", "#A4B2BE", "#CEB094"],
        "roof_color": "#7D4838",
        "foliage_kind": "paseo_plane",
        "foliage_color": "#4E7C48",
        "weather_kind": "andes_crisp_air",
        "weather_color": "#D8ECFF",
        "has_rails": False,
        "has_banners": False,
        "water_edge": "",
        "tod_day": {"sun_color": "#FFF6EA", "sun_energy": 1.25, "sky_top": "#3476C2", "sky_horizon": "#C8DEF2", "fog": "#C8DEF2"},
        "trainers": [
            {
                "id": "trainer_camila",
                "name": "Camila",
                "role": "LASTARRIA PRINTMAKER",
                "species_id": "species_shutterhop",
                "species_name": "Shutterhop",
                "spawn_pos": [-9.2, 0.08, -6.2],
                "beacon_color": "#8AB8EC",
                "coat": "#8E3E36", "scarf": "#DFCBB0", "trousers": "#282D36", "skin": "#D6B094", "hair": "#221A18",
            },
            {
                "id": "trainer_diego",
                "name": "Diego",
                "role": "CORDILLERA FIELD ACOUSTICIAN",
                "species_id": "species_glazebough",
                "species_name": "Glazebough",
                "spawn_pos": [9.6, 0.08, -5.2],
                "beacon_color": "#58C894",
                "coat": "#2C4C44", "scarf": "#C88A44", "trousers": "#2D3036", "skin": "#C69C7C", "hair": "#1C1817",
            },
        ],
    },
    "manta_malecon": {
        "city_id": "manta_malecon",
        "name": "Manta",
        "country": "Ecuador",
        "continent": "South America",
        "district_title": "PLAYA MURCIÉLAGO · PACIFIC MALECÓN",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_manta_malecon_sail.glb",
        "landmark_pos": [0.0, 0.08, -16.5],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#D4C6AA",
        "plaza_accent": "#34C4D8",
        "street_color": "#58626B",
        "building_palette": ["#ECE6DA", "#C4DCE4", "#E6CEAA", "#D6E2E6", "#E0B894"],
        "roof_color": "#4E7484",
        "foliage_kind": "tropical_palm",
        "foliage_color": "#348C4E",
        "weather_kind": "pacific_sea_breeze",
        "weather_color": "#C6F0FA",
        "has_rails": False,
        "has_banners": False,
        "water_edge": "north",
        "tod_day": {"sun_color": "#FFF6E4", "sun_energy": 1.28, "sky_top": "#2480C8", "sky_horizon": "#C4E4F2", "fog": "#C4E4F2"},
        "trainers": [
            {
                "id": "trainer_lucia",
                "name": "Lucía",
                "role": "MALECÓN SURF PHOTOGRAPHER",
                "species_id": "species_grindply",
                "species_name": "Grindply",
                "spawn_pos": [-9.4, 0.08, -6.0],
                "beacon_color": "#34C4D8",
                "coat": "#1F748A", "scarf": "#F29C54", "trousers": "#2B323A", "skin": "#C49270", "hair": "#1C1717",
            },
            {
                "id": "trainer_carlos",
                "name": "Carlos",
                "role": "HARBOR BOATWRIGHT",
                "species_id": "species_crustspring",
                "species_name": "Crustspring",
                "spawn_pos": [9.4, 0.08, -5.4],
                "beacon_color": "#F5A24C",
                "coat": "#D87A3E", "scarf": "#EFE6D6", "trousers": "#28303A", "skin": "#B4805C", "hair": "#1B1715",
            },
        ],
    },
    "toronto_distillery": {
        "city_id": "toronto_distillery",
        "name": "Toronto",
        "country": "Canada",
        "continent": "North America",
        "district_title": "DISTILLERY & KENSINGTON · STREETCAR PLAZA",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_toronto_distillery_arch.glb",
        "landmark_pos": [0.0, 0.08, -16.5],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#8E7A6E",
        "plaza_accent": "#D85848",
        "street_color": "#40444C",
        "building_palette": ["#9A4E3C", "#884434", "#B08268", "#7C4236", "#A4644E"],
        "roof_color": "#3C4048",
        "foliage_kind": "autumn_maple",
        "foliage_color": "#C85632",
        "weather_kind": "maple_breeze",
        "weather_color": "#E87A44",
        "has_rails": True,
        "has_banners": False,
        "water_edge": "south",
        "tod_day": {"sun_color": "#FFF3E0", "sun_energy": 1.22, "sky_top": "#3C7EC4", "sky_horizon": "#C2DAF0", "fog": "#C2DAF0"},
        "trainers": [
            {
                "id": "trainer_noah",
                "name": "Noah",
                "role": "KENSINGTON RETRO TECH",
                "species_id": "species_thumbstrider",
                "species_name": "Thumbstrider",
                "spawn_pos": [-9.6, 0.08, -6.0],
                "beacon_color": "#D85848",
                "coat": "#2D3C54", "scarf": "#C83E38", "trousers": "#262A32", "skin": "#D6B498", "hair": "#28201B",
            },
            {
                "id": "trainer_maya_to",
                "name": "Nadia",
                "role": "DISTILLERY ROASTER SCOUT",
                "species_id": "species_percolark",
                "species_name": "Percolark",
                "spawn_pos": [9.6, 0.08, -5.2],
                "beacon_color": "#E6A84C",
                "coat": "#6E3A32", "scarf": "#DEC8A6", "trousers": "#2A2C34", "skin": "#AA7C5A", "hair": "#1A1617",
            },
        ],
    },
    "san_salvador_centro": {
        "city_id": "san_salvador_centro",
        "name": "San Salvador",
        "country": "El Salvador",
        "continent": "North America",
        "district_title": "CENTRO HISTÓRICO · PALACIO NACIONAL",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_san_salvador_palacio.glb",
        "landmark_pos": [0.0, 0.08, -16.5],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#C6BEB2",
        "plaza_accent": "#54B6E8",
        "street_color": "#4E5258",
        "building_palette": ["#EAE4D8", "#D6CBB8", "#C8D6DE", "#E2D4BC", "#D0C4B4"],
        "roof_color": "#6E4A3E",
        "foliage_kind": "tropical_palm",
        "foliage_color": "#387E46",
        "weather_kind": "tropical_breeze",
        "weather_color": "#DCEEF8",
        "has_rails": False,
        "has_banners": True,
        "banner_colors": ["#2E7CC8", "#F4F6FA", "#48B4E4"],
        "water_edge": "",
        "tod_day": {"sun_color": "#FFF5E4", "sun_energy": 1.26, "sky_top": "#2E7BC6", "sky_horizon": "#CBE0EC", "fog": "#CBE0EC"},
        "trainers": [
            {
                "id": "trainer_sofia",
                "name": "Sofía",
                "role": "PLAZA BARRIOS ARCHITECT",
                "species_id": "species_glazebough",
                "species_name": "Glazebough",
                "spawn_pos": [-9.2, 0.08, -6.2],
                "beacon_color": "#54B6E8",
                "coat": "#24649A", "scarf": "#EFE8DC", "trousers": "#282D36", "skin": "#C49472", "hair": "#1C1717",
            },
            {
                "id": "trainer_javier",
                "name": "Javier",
                "role": "QUEZALTEPEC TRAIL SCOUT",
                "species_id": "species_lacelope",
                "species_name": "Lacelope",
                "spawn_pos": [9.6, 0.08, -5.2],
                "beacon_color": "#52C886",
                "coat": "#3E6B4E", "scarf": "#E6A648", "trousers": "#2E2C28", "skin": "#B88664", "hair": "#1A1615",
            },
        ],
    },
    "austin_soco": {
        "city_id": "austin_soco",
        "name": "Austin",
        "country": "United States",
        "continent": "North America",
        "district_title": "SOUTH CONGRESS · LIVE-OAK MUSIC STRIP",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_austin_soco_marquee.glb",
        "landmark_pos": [0.0, 0.08, -16.5],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#C4B49C",
        "plaza_accent": "#FF7A3C",
        "street_color": "#484C52",
        "building_palette": ["#D8C8AE", "#B67658", "#C8B89C", "#789896", "#C48A68"],
        "roof_color": "#5A5248",
        "foliage_kind": "live_oak",
        "foliage_color": "#4A7242",
        "weather_kind": "warm_firefly_motes",
        "weather_color": "#FFD064",
        "has_rails": False,
        "has_banners": False,
        "water_edge": "",
        "tod_day": {"sun_color": "#FFF2DA", "sun_energy": 1.28, "sky_top": "#3680C8", "sky_horizon": "#CDE2F2", "fog": "#CDE2F2"},
        "trainers": [
            {
                "id": "trainer_caleb",
                "name": "Caleb",
                "role": "SOCO AMP TECH & LUTHIER",
                "species_id": "species_scrollquaver",
                "species_name": "Scrollquaver",
                "spawn_pos": [-9.5, 0.08, -6.0],
                "beacon_color": "#FF7A3C",
                "coat": "#6E4632", "scarf": "#28A8A0", "trousers": "#2A3446", "skin": "#D6B092", "hair": "#4A3424",
            },
            {
                "id": "trainer_elena_atx",
                "name": "Elena",
                "role": "CONGRESS AVE ARCADE SCOUT",
                "species_id": "species_thumbstrider",
                "species_name": "Thumbstrider",
                "spawn_pos": [9.6, 0.08, -5.4],
                "beacon_color": "#3CE0D0",
                "coat": "#246670", "scarf": "#F28444", "trousers": "#282C34", "skin": "#C89A78", "hair": "#241B19",
            },
        ],
    },
    "mexico_city_coyoacan": {
        "city_id": "mexico_city_coyoacan",
        "name": "Mexico City",
        "country": "Mexico",
        "continent": "North America",
        "district_title": "COYOACÁN & ROMA NORTE · PAPEL PICADO PLAZA",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_mexico_city_kiosco.glb",
        "landmark_pos": [0.0, 0.08, -16.5],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#B8A692",
        "plaza_accent": "#E66444",
        "street_color": "#524C4A",
        "building_palette": ["#CE6C50", "#DFAA58", "#B85242", "#467698", "#D69464"],
        "roof_color": "#6E3A2C",
        "foliage_kind": "jacaranda",
        "foliage_color": "#7E60C8",
        "weather_kind": "jacaranda_petals",
        "weather_color": "#A486EE",
        "has_rails": False,
        "has_banners": True,
        "banner_colors": ["#E83474", "#F8AC24", "#24B8CE", "#42B468"],
        "water_edge": "",
        "tod_day": {"sun_color": "#FFF3DE", "sun_energy": 1.26, "sky_top": "#3C7EC6", "sky_horizon": "#D4DFEC", "fog": "#D4DFEC"},
        "trainers": [
            {
                "id": "trainer_frida",
                "name": "Paloma",
                "role": "COYOACÁN CERAMICIST",
                "species_id": "species_glazebough",
                "species_name": "Glazebough",
                "spawn_pos": [-9.4, 0.08, -6.0],
                "beacon_color": "#E66444",
                "coat": "#265C92", "scarf": "#E84878", "trousers": "#2B2C34", "skin": "#C49472", "hair": "#1A1617",
            },
            {
                "id": "trainer_diego_mx",
                "name": "Emiliano",
                "role": "ROMA NORTE VINYL SCOUT",
                "species_id": "species_crustspring",
                "species_name": "Crustspring",
                "spawn_pos": [9.6, 0.08, -5.2],
                "beacon_color": "#F5B844",
                "coat": "#A64A36", "scarf": "#E8C664", "trousers": "#2D2E34", "skin": "#BA8A68", "hair": "#1D1816",
            },
        ],
    },
    "san_francisco_bay": {
        "city_id": "san_francisco_bay",
        "name": "San Francisco",
        "country": "United States",
        "continent": "North America",
        "district_title": "VICTORIAN BAY PLAZA · CABLE-CAR TURNAROUND",
        "landmark_glb": "res://assets/world/cities/landmarks/landmark_sf_cablecar_victorian.glb",
        "landmark_pos": [0.0, 0.08, -16.5],
        "landmark_scale": 1.15,
        "spawn_pos": [0.0, 0.08, 14.0],
        "plaza_color": "#A8AEAE",
        "plaza_accent": "#D84836",
        "street_color": "#444A52",
        "building_palette": ["#8EB2A4", "#DFCEB4", "#B89CC2", "#94B2C8", "#DFAA96"],
        "roof_color": "#464C54",
        "foliage_kind": "cypress",
        "foliage_color": "#386848",
        "weather_kind": "bay_coastal_mist",
        "weather_color": "#DCEAF4",
        "has_rails": True,
        "has_banners": False,
        "water_edge": "north",
        "tod_day": {"sun_color": "#FFF6E8", "sun_energy": 1.22, "sky_top": "#387EC6", "sky_horizon": "#C6DCEC", "fog": "#C6DCEC"},
        "trainers": [
            {
                "id": "trainer_chloe_sf",
                "name": "Chloe",
                "role": "NOB HILL OPTICS SCOUT",
                "species_id": "species_shutterhop",
                "species_name": "Shutterhop",
                "spawn_pos": [-9.4, 0.08, -6.0],
                "beacon_color": "#D84836",
                "coat": "#B83C30", "scarf": "#EDE6D6", "trousers": "#262C34", "skin": "#DFBE9F", "hair": "#3C281E",
            },
            {
                "id": "trainer_liam_sf",
                "name": "Liam",
                "role": "EMBARCADERO BOARD SHAPER",
                "species_id": "species_grindply",
                "species_name": "Grindply",
                "spawn_pos": [9.6, 0.08, -5.2],
                "beacon_color": "#4AC4D8",
                "coat": "#2C5868", "scarf": "#E6A648", "trousers": "#2E323A", "skin": "#D6B498", "hair": "#3A2C22",
            },
        ],
    },
}


def generate_city_perimeter_buildings(cfg: dict) -> list:
    """Generates an architectural perimeter framing the 52m x 52m walkable central plaza with zero overlaps."""
    buildings = []
    palette = cfg["building_palette"]
    idx = 0
    # West row (x = -34..-48)
    for z in [-28, -14, 0, 14, 28]:
        h = 11.5 + ((idx * 5) % 12)
        buildings.append({"id": f"b_w_{idx}", "cx": -36.0, "cz": float(z), "w": 12.0, "d": 11.5, "h": h, "color": palette[idx % len(palette)]})
        idx += 1
    # East row (x = +34..+48)
    for z in [-28, -14, 0, 14, 28]:
        h = 12.0 + ((idx * 7) % 13)
        buildings.append({"id": f"b_e_{idx}", "cx": 36.0, "cz": float(z), "w": 12.0, "d": 11.5, "h": h, "color": palette[idx % len(palette)]})
        idx += 1
    # North row behind landmark (z = -38)
    for x in [-22, -8, 8, 22]:
        h = 13.0 + ((idx * 6) % 14)
        buildings.append({"id": f"b_n_{idx}", "cx": float(x), "cz": -38.0, "w": 12.5, "d": 12.0, "h": h, "color": palette[idx % len(palette)]})
        idx += 1
    # South framing corners leaving clear southern boulevard sightline (z = +38)
    for x in [-26, -12, 12, 26]:
        h = 10.5 + ((idx * 5) % 11)
        buildings.append({"id": f"b_s_{idx}", "cx": float(x), "cz": 38.0, "w": 12.0, "d": 11.5, "h": h, "color": palette[idx % len(palette)]})
        idx += 1
    return buildings


def write_all_city_jsons():
    GODOT_CITY_JSON_DIR.mkdir(parents=True, exist_ok=True)
    # 1. All 10 new regional cities
    for cid, cfg in REGIONAL_CITY_CONFIGS.items():
        full = dict(cfg)
        full["buildings"] = generate_city_perimeter_buildings(cfg)
        full["props"] = [
            {"id": f"{cid}_hydrant_w", "kind": "fire_hydrant", "x": -18.5, "z": 10.5, "radius": 0.55},
            {"id": f"{cid}_hydrant_e", "kind": "fire_hydrant", "x": 18.5, "z": 10.5, "radius": 0.55},
            {"id": f"{cid}_lamp_nw", "kind": "street_lamp", "x": -18.0, "z": -14.0, "radius": 0.45},
            {"id": f"{cid}_lamp_ne", "kind": "street_lamp", "x": 18.0, "z": -14.0, "radius": 0.45},
            {"id": f"{cid}_lamp_sw", "kind": "street_lamp", "x": -18.0, "z": 16.0, "radius": 0.45},
            {"id": f"{cid}_lamp_se", "kind": "street_lamp", "x": 18.0, "z": 16.0, "radius": 0.45},
            {"id": f"{cid}_bell_c", "kind": "bronze_bell", "x": 8.2, "z": -12.5, "radius": 0.85},
            {"id": f"{cid}_kiosk_w", "kind": "glass_kiosk", "x": -21.5, "z": -2.0, "radius": 0.90},
            {"id": f"{cid}_kiosk_e", "kind": "glass_kiosk", "x": 21.5, "z": -2.0, "radius": 0.90},
        ]
        full["trees"] = [
            [-21.0, -21.0], [-14.0, -22.0], [14.0, -22.0], [21.0, -21.0],
            [-22.5, 4.5], [22.5, 4.5], [-21.5, 20.5], [21.5, 20.5],
        ]
        out_file = GODOT_CITY_JSON_DIR / f"{cid}.json"
        out_file.write_text(json.dumps(full, indent=2), encoding="utf-8")
        print(f"  [JSON] {out_file.name}: {len(full['buildings'])} buildings, {len(full['props'])} props, {len(full['trainers'])} trainers")

    # 2. Metadata index JSONs for the 4 flagship custom-chunk cities + Tokyo so ALL 14+1 have assets/world/cities/*.json!
    flagship_stubs = {
        "nyc_manhattan_lower": {"city_id": "nyc_manhattan_lower", "name": "New York City", "country": "United States", "continent": "North America", "builder_kind": "nyc", "district_title": "WASHINGTON SQ · WEST VILLAGE · SOHO · ASTOR PL"},
        "seoul_hongdae": {"city_id": "seoul_hongdae", "name": "Seoul", "country": "South Korea", "continent": "Asia", "builder_kind": "seoul", "district_title": "HONGDAE NEON ALLEY · HANOK COURTYARD"},
        "london_soho": {"city_id": "london_soho", "name": "London", "country": "United Kingdom", "continent": "Europe", "builder_kind": "london", "district_title": "SOHO & CHINATOWN COURTYARD"},
        "tokyo_shibuya": {"city_id": "tokyo_shibuya", "name": "Tokyo", "country": "Japan", "continent": "Asia", "builder_kind": "tokyo", "district_title": "SHIBUYA SCRAMBLE · CAT STREET"},
    }
    for cid, stub in flagship_stubs.items():
        (GODOT_CITY_JSON_DIR / f"{cid}.json").write_text(json.dumps(stub, indent=2), encoding="utf-8")


def main():
    print("=== Building 11 Bespoke Blender 5.2.3 LTS Global City Landmarks ===")
    total_kb = 0.0
    builders = [
        build_singapore_supertree,
        build_peshawar_jharoka_arch,
        build_nouakchott_pirogue_arch,
        build_rosario_flag_memorial,
        build_santiago_lastarria_arch,
        build_manta_malecon_sail,
        build_toronto_distillery_arch,
        build_san_salvador_palacio,
        build_austin_soco_marquee,
        build_mexico_city_kiosco,
        build_sf_cablecar_victorian,
    ]
    for fn in builders:
        total_kb += fn()
    print(f"Total 11 landmark GLBs size: {total_kb:.1f} KB (mobile budget friendly!)")
    print("=== Generating Modular 14-City JSON Configs ===")
    write_all_city_jsons()
    print("DONE!")


if __name__ == "__main__":
    main()
