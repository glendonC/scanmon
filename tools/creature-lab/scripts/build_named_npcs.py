#!/usr/bin/env python3
"""
Scanmon 10 Distinct Named City NPC Silhouette & Accessory Kit Compiler (Blender 5.2.3 LTS)
====================================================================================================
Builds 10 bespoke, unmistakable district silhouette kits (`<npc_id>_kit.glb`) designed to mount
cleanly onto the flagship 22-bone `hero_trainer.glb` via `BoneAttachment3D` (`Head` & `Chest`)
with ZERO recycled generic pedestrians and ZERO raw Godot primitives:

  NYC (Manhattan):
    1. trainer_maya - French artist beret + ceramicist canvas bib apron & clay tools
    2. trainer_devon - Athletic tempo headband + dual-flask hydration running pack
    3. trainer_marcus - Acoustic cuff badge + waxed canvas field rucksack & brass tuning-fork charm
    4. trainer_clara - Round gold-rimmed spectacles + slung leather-and-brass archivist folio
  Tokyo (Shibuya):
    5. trainer_kenji - Over-ear Shibuya studio headphones + modular pocket-synth chest rig
    6. trainer_hana - Wide-brim Aoyama wool curator hat + faceted crystal prism & gallery tote
  London (Soho):
    7. trainer_arthur - Classic British Savile Row bowler hat + chained brass pocket watch & loupe
    8. trainer_priya - Luthier treble hair-comb + draped fringed emerald scarf & gig capo strap
  Seoul (Hongdae):
    9. trainer_minjun - Stage monitor ear-loop + iconic diagonal hardshell acoustic guitar case
   10. trainer_sora - Seoul streetwear bucket hat + indie field-recorder & boom-mic satchel

Coordinate Contract:
  Every `Head_Accessory` and `Chest_Accessory` is authored in exact `hero_trainer.glb` rest space
  (Blender +X left, -Y forward, +Z up -> glTF +X left, +Y up, +Z forward). In Godot, parenting
  each accessory under `BoneAttachment3D` with `transform = skel.get_bone_global_rest(idx).affine_inverse()`
  produces millimeter-exact rest alignment AND full skeletal animation tracking with zero axis flips.

Budget & QA Contract (per kit):
  - Triangles: <= 1,500 tris (so hero_trainer visible ~3,700 + kit <= 1,500 <= 5,200 <= 6,000 tris!)
  - GLB size:  <= 180 KB
  - 100% watertight manifold (0 non-manifold edges, 0 NaN/Inf, 0 zero-area faces, baked COLOR_0 AO)
  - Byte-identical SHA-256 copy to `client/godot-app/assets/creatures/npcs/<npc_id>_kit.glb`
  - Renders 5x2 EEVEE showcase contact sheet (`named_npcs_contact_sheet.png`) composited live onto
    `hero_trainer.glb` with each NPC's exact hair, outfit, and district colorway!
"""

from __future__ import annotations

import hashlib
import json
import math
import shutil
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import build_hero_trainer as ht  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parents[3]
OUT_DIR = REPO_ROOT / "tools" / "creature-lab" / "outputs" / "npcs"
GODOT_NPC_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "creatures" / "npcs"
HERO_GLB_PATH = REPO_ROOT / "tools" / "creature-lab" / "outputs" / "trainer" / "hero_trainer.glb"

MAX_KIT_TRIS = 1500
MAX_KIT_BYTES = 180 * 1024  # 180 KB


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def make_mat(
    name: str,
    srgb: Tuple[float, float, float],
    roughness: float = 0.62,
    metallic: float = 0.0,
    coat: float = 0.0,
    emission_srgb: Optional[Tuple[float, float, float]] = None,
    emission_strength: float = 0.0,
) -> bpy.types.Material:
    return ht.make_stylized_mat(
        name=name,
        srgb=srgb,
        roughness=roughness,
        metallic=metallic,
        coat=coat,
        emission_srgb=emission_srgb,
        emission_strength=emission_strength,
        use_vcol_ao=True,
    )


def add_ellipsoid(
    bm: bmesh.types.BMesh,
    center: Vector,
    radii: Tuple[float, float, float],
    mat_idx: int,
    rot_mat: Optional[Matrix] = None,
    u_seg: int = 10,
    v_seg: int = 6,
    smooth: bool = True,
) -> None:
    ret = bmesh.ops.create_uvsphere(bm, u_segments=u_seg, v_segments=v_seg, radius=1.0)
    verts = ret["verts"]
    vset = set(verts)
    for v in verts:
        p = Vector((v.co.x * radii[0], v.co.y * radii[1], v.co.z * radii[2]))
        if rot_mat is not None:
            p = rot_mat @ p
        v.co = center + p
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx
            f.smooth = smooth


def add_torus_ring(
    bm: bmesh.types.BMesh,
    center: Vector,
    rot_mat: Matrix,
    major_rx: float,
    major_ry: float,
    minor_r: float,
    mat_idx: int,
    n_major: int = 16,
    n_minor: int = 6,
    smooth: bool = True,
) -> None:
    """Watertight closed ring/torus in local XY plane (Z normal) transformed by rot_mat."""
    rings: List[List[bmesh.types.BMVert]] = []
    for i in range(n_major):
        a = 2.0 * math.pi * i / n_major
        ca, sa = math.cos(a), math.sin(a)
        c_loc = Vector((ca * major_rx, sa * major_ry, 0.0))
        rad_dir = Vector((ca * major_ry, sa * major_rx, 0.0)).normalized()
        up_dir = Vector((0.0, 0.0, 1.0))
        ring = []
        for j in range(n_minor):
            b = 2.0 * math.pi * j / n_minor
            p_loc = c_loc + rad_dir * (math.cos(b) * minor_r) + up_dir * (math.sin(b) * minor_r)
            ring.append(bm.verts.new(center + (rot_mat @ p_loc)))
        rings.append(ring)

    for i in range(n_major):
        r0 = rings[i]
        r1 = rings[(i + 1) % n_major]
        for j in range(n_minor):
            jn = (j + 1) % n_minor
            f = bm.faces.new((r0[j], r0[jn], r1[jn], r1[j]))
            f.material_index = mat_idx
            f.smooth = smooth


def add_hat_lathe(
    bm: bmesh.types.BMesh,
    origin: Vector,
    rot_mat: Matrix,
    levels: Sequence[Tuple[float, float, float, int]],
    n_seg: int = 16,
    cap_bot_z: float = 0.005,
    cap_top_z: Optional[float] = None,
    smooth: bool = True,
) -> None:
    """Watertight vertical Z-axis elliptical lathe (for berets, bowlers, wide-brim & bucket hats!)."""
    rings: List[List[bmesh.types.BMVert]] = []
    mats: List[int] = []
    for zl, rx, ry, midx in levels:
        ring = []
        for k in range(n_seg):
            ang = 2.0 * math.pi * k / n_seg
            loc = Vector((math.sin(ang) * rx, -math.cos(ang) * ry, zl))
            ring.append(bm.verts.new(origin + (rot_mat @ loc)))
        rings.append(ring)
        mats.append(midx)

    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = mats[i]
            f.smooth = smooth

    cb = bm.verts.new(origin + (rot_mat @ Vector((0.0, 0.0, cap_bot_z))))
    top_z = cap_top_z if cap_top_z is not None else (levels[-1][0] + 0.006)
    ct = bm.verts.new(origin + (rot_mat @ Vector((0.0, 0.0, top_z))))
    for k in range(n_seg):
        kn = (k + 1) % n_seg
        f0 = bm.faces.new((rings[0][kn], rings[0][k], cb))
        f0.material_index = mats[0]
        f0.smooth = smooth
        ft = bm.faces.new((rings[-1][k], rings[-1][kn], ct))
        ft.material_index = mats[-1]
        ft.smooth = smooth


def add_body_strap(
    bm: bmesh.types.BMesh,
    ctrl_pts: Sequence[Vector],
    width: float,
    thickness: float,
    mat_idx: int,
    samples_per_seg: int = 2,
) -> None:
    pts = ht.sample_catmull_rom(ctrl_pts, samples_per_seg=samples_per_seg)
    ht.add_body_ribbon(bm, pts, width=width, thickness=thickness, mat_idx=mat_idx)


def add_guitar_case_prism(
    bm: bmesh.types.BMesh,
    center: Vector,
    rot_mat: Matrix,
    mat_body: int,
    mat_trim: int,
    mat_metal: int,
) -> None:
    """
    Iconic contoured figure-8 acoustic hardshell guitar case (100% watertight manifold!).
    Local axes: X = width, Y = thickness (+Y away from back), Z = length (+Z toward headstock).
    """
    # Contoured 2D silhouette (x, z) half-outline from bottom bout -> pinched waist -> upper bout -> neck -> headstock
    # Authentic dreadnought acoustic guitar case proportions (~0.84 m length, ~0.34 m lower bout width)
    sc_g = 0.84
    half_profile: List[Tuple[float, float]] = [
        (0.000 * sc_g, -0.440 * sc_g),
        (0.115 * sc_g, -0.432 * sc_g),
        (0.185 * sc_g, -0.370 * sc_g),
        (0.205 * sc_g, -0.270 * sc_g),
        (0.182 * sc_g, -0.165 * sc_g),
        (0.122 * sc_g, -0.075 * sc_g),  # acoustic waist pinch!
        (0.158 * sc_g,  0.025 * sc_g),  # upper bout
        (0.150 * sc_g,  0.110 * sc_g),
        (0.095 * sc_g,  0.168 * sc_g),
        (0.056 * sc_g,  0.205 * sc_g),  # neck base
        (0.052 * sc_g,  0.415 * sc_g),  # neck shaft
        (0.074 * sc_g,  0.465 * sc_g),  # iconic guitar headstock flare!
        (0.068 * sc_g,  0.545 * sc_g),
        (0.000 * sc_g,  0.558 * sc_g),
    ]
    # Build full CCW outline in XZ
    outline: List[Tuple[float, float]] = []
    for x, z in half_profile:
        outline.append((x, z))
    for x, z in reversed(half_profile[1:-1]):
        outline.append((-x, z))

    # 4 Y-thickness layers for sleek rounded chamfered hardshell lid + chrome seam band!
    y_layers = [
        (-0.064, 0.86, mat_body),  # back shell bevel
        (-0.048, 1.00, mat_body),  # back shell wall
        ( 0.000, 1.02, mat_trim),  # metallic-edged case zipper/seam band!
        ( 0.052, 1.00, mat_body),  # front shell wall
        ( 0.068, 0.86, mat_body),  # front shell dome bevel
    ]
    rings: List[List[bmesh.types.BMVert]] = []
    rmats: List[int] = []
    n = len(outline)
    for yl, sc, mi in y_layers:
        ring = []
        for ox, oz in outline:
            # Shrink gently toward centerline for chamfer
            loc = Vector((ox * sc, yl, oz * (0.985 if sc < 0.95 else 1.0)))
            ring.append(bm.verts.new(center + (rot_mat @ loc)))
        rings.append(ring)
        rmats.append(mi)

    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(n):
            kn = (k + 1) % n
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = rmats[i]
            f.smooth = True

    c_back = bm.verts.new(center + (rot_mat @ Vector((0.0, -0.072, 0.04))))
    c_front = bm.verts.new(center + (rot_mat @ Vector((0.0,  0.078, 0.04))))
    for k in range(n):
        kn = (k + 1) % n
        fb = bm.faces.new((rings[0][kn], rings[0][k], c_back))
        fb.material_index = mat_body
        fb.smooth = True
        ff = bm.faces.new((rings[-1][k], rings[-1][kn], c_front))
        ff.material_index = mat_body
        ff.smooth = True

    # Sculpted leather carry handle on side & 3 gleaming brass latches
    ht.add_sculpted_box(
        bm, center=center + (rot_mat @ Vector((0.160 * sc_g, 0.005, -0.070 * sc_g))),
        size_xyz=(0.032, 0.024, 0.100), bevel=0.005, mat_idx=mat_trim, rot_mat=rot_mat, simple_bevel=True,
    )
    for lx, lz in ((0.190 * sc_g, -0.270 * sc_g), (0.155 * sc_g, 0.065 * sc_g), (-0.188 * sc_g, -0.260 * sc_g)):
        ht.add_sculpted_box(
            bm, center=center + (rot_mat @ Vector((lx, 0.002, lz))),
            size_xyz=(0.022, 0.024, 0.026), bevel=0.003, mat_idx=mat_metal, rot_mat=rot_mat, simple_bevel=True,
        )


# ---------------------------------------------------------------------------
# 10 Bespoke Named City NPC Kit Specifications
# ---------------------------------------------------------------------------

def build_kit_maya() -> Tuple[bpy.types.Object, bpy.types.Object]:
    """1. Maya (NYC Wash Sq Ceramicist): French Artist Beret + Ceramicist Canvas Bib Apron & Clay Tools."""
    m_beret = make_mat("Mat_Maya_Beret", (0.76, 0.25, 0.19), roughness=0.78)
    m_canvas = make_mat("Mat_Maya_ApronCanvas", (0.91, 0.86, 0.77), roughness=0.82)
    m_leather = make_mat("Mat_Maya_Leather", (0.42, 0.24, 0.14), roughness=0.58)
    m_wood = make_mat("Mat_Maya_WoodTool", (0.68, 0.48, 0.28), roughness=0.52)
    m_clay = make_mat("Mat_Maya_Terracotta", (0.82, 0.42, 0.24), roughness=0.68)

    # Head_Accessory: Jaunty tilted French artist beret perched above Hair_Bob!
    bm_h = bmesh.new()
    b_orig = Vector((0.024, 0.014, 1.662))
    b_rot = Euler((math.radians(-10.0), math.radians(-17.0), math.radians(6.0)), "XYZ").to_matrix()
    add_hat_lathe(
        bm_h, b_orig, b_rot, n_seg=16,
        levels=[
            (-0.012, 0.104, 0.114, 1),  # snug dark leather sweatband rim
            ( 0.004, 0.126, 0.138, 0),  # soft wool tuck
            ( 0.032, 0.162, 0.172, 0),  # wide iconic saucer beret flare!
            ( 0.056, 0.146, 0.156, 0),  # plush top slope
            ( 0.070, 0.072, 0.076, 0),  # crown top
        ],
        cap_bot_z=0.006, cap_top_z=0.074,
    )
    # Classic French beret top stem nub
    ht.add_curved_tube(
        bm_h,
        [b_orig + (b_rot @ Vector((0.0, 0.0, 0.068))), b_orig + (b_rot @ Vector((0.006, 0.004, 0.094)))],
        [(0.007, 0.007), (0.005, 0.005)],
        n_seg=6, mat_idx=0, ref_up=Vector((1, 0, 0)),
    )
    head_obj = ht.finalize_mesh_object("Head_Accessory", bm_h, [m_beret, m_leather])

    # Chest_Accessory: Ceramicist Bib Apron w/ Front Tool Pocket, Clay Rib & Neck/Waist Straps!
    bm_c = bmesh.new()
    # Sculpted contoured front apron bib + lower skirt panel hugging parka front cleanly (zero poke-through!)
    apron_levels = [
        (0.790, -0.152, 0.168, 0.016),  # wide ceramicist apron hem
        (0.920, -0.148, 0.158, 0.016),  # waist sweep
        (1.060, -0.152, 0.144, 0.016),  # mid-torso
        (1.190, -0.150, 0.128, 0.016),  # upper bib
        (1.295, -0.136, 0.106, 0.015),  # bib top edge
    ]
    rows_f: List[List[bmesh.types.BMVert]] = []
    rows_b: List[List[bmesh.types.BMVert]] = []
    n_arc = 7
    for z, y_c, w_x, thk in apron_levels:
        rf, rb = [], []
        for s in range(n_arc):
            u = (s / (n_arc - 1)) * 2.0 - 1.0  # -1..+1
            px = u * w_x
            py_curve = y_c + (u * u) * 0.048  # wraps organically around torso curve!
            rf.append(bm_c.verts.new((px, py_curve - thk * 0.5, z)))
            rb.append(bm_c.verts.new((px, py_curve + thk * 0.5, z)))
        rows_f.append(rf)
        rows_b.append(rb)
    for r in range(len(apron_levels) - 1):
        for s in range(n_arc - 1):
            ff = bm_c.faces.new((rows_f[r][s], rows_f[r][s + 1], rows_f[r + 1][s + 1], rows_f[r + 1][s]))
            ff.material_index = 0
            ff.smooth = True
            fb = bm_c.faces.new((rows_b[r + 1][s], rows_b[r + 1][s + 1], rows_b[r][s + 1], rows_b[r][s]))
            fb.material_index = 0
            fb.smooth = True
        # Side edges
        for s_i, rev in ((0, True), (n_arc - 1, False)):
            vs = (rows_f[r][s_i], rows_f[r + 1][s_i], rows_b[r + 1][s_i], rows_b[r][s_i])
            f = bm_c.faces.new(tuple(reversed(vs)) if rev else vs)
            f.material_index = 0
    for r_i, rev in ((0, True), (-1, False)):
        for s in range(n_arc - 1):
            vs = (rows_f[r_i][s], rows_b[r_i][s], rows_b[r_i][s + 1], rows_f[r_i][s + 1])
            f = bm_c.faces.new(tuple(reversed(vs)) if rev else vs)
            f.material_index = 0

    # Front terracotta-trimmed kiln tool pocket + protruding wooden rib & clay scraper!
    ht.add_sculpted_box(
        bm_c, center=Vector((0.0, -0.165, 0.995)), size_xyz=(0.162, 0.024, 0.115),
        bevel=0.005, mat_idx=3, simple_bevel=True,
    )
    ht.add_sculpted_box(
        bm_c, center=Vector((0.0, -0.172, 1.050)), size_xyz=(0.164, 0.016, 0.018),
        bevel=0.003, mat_idx=1, simple_bevel=True,
    )
    # Wooden ceramicist rib & clay carving spatula peeking cleanly from pocket!
    ht.add_sculpted_box(
        bm_c, center=Vector((0.044, -0.171, 1.088)), size_xyz=(0.026, 0.012, 0.088),
        bevel=0.003, mat_idx=2, rot_mat=Matrix.Rotation(math.radians(-14.0), 3, "Y"), simple_bevel=True,
    )
    ht.add_sculpted_box(
        bm_c, center=Vector((-0.036, -0.171, 1.082)), size_xyz=(0.016, 0.012, 0.082),
        bevel=0.002, mat_idx=2, rot_mat=Matrix.Rotation(math.radians(16.0), 3, "Y"), simple_bevel=True,
    )
    # Leather neck halter loop & waist tie around back
    add_body_strap(
        bm_c,
        [
            Vector(( 0.082, -0.118, 1.290)),
            Vector(( 0.086, -0.030, 1.385)),
            Vector(( 0.000,  0.095, 1.402)),
            Vector((-0.086, -0.030, 1.385)),
            Vector((-0.082, -0.118, 1.290)),
        ],
        width=0.020, thickness=0.006, mat_idx=1,
    )
    add_body_strap(
        bm_c,
        [
            Vector(( 0.148, -0.090, 0.960)),
            Vector(( 0.184,  0.010, 0.960)),
            Vector(( 0.110,  0.144, 0.955)),
            Vector(( 0.000,  0.158, 0.950)),
            Vector((-0.110,  0.144, 0.955)),
            Vector((-0.184,  0.010, 0.960)),
            Vector((-0.148, -0.090, 0.960)),
        ],
        width=0.022, thickness=0.007, mat_idx=1,
    )
    chest_obj = ht.finalize_mesh_object("Chest_Accessory", bm_c, [m_canvas, m_leather, m_wood, m_clay])
    return head_obj, chest_obj


def build_kit_devon() -> Tuple[bpy.types.Object, bpy.types.Object]:
    """2. Devon (NYC Wash Sq Tempo Runner): Athletic Headband + Dual-Flask Hydration Running Pack."""
    m_orange = make_mat("Mat_Devon_Orange", (0.93, 0.44, 0.18), roughness=0.62)
    m_pack = make_mat("Mat_Devon_PackSlate", (0.16, 0.22, 0.30), roughness=0.68)
    m_flask = make_mat("Mat_Devon_FlaskCyan", (0.28, 0.78, 0.94), roughness=0.22, coat=0.7)
    m_white = make_mat("Mat_Devon_Reflective", (0.94, 0.95, 0.97), roughness=0.35, emission_srgb=(0.95, 0.97, 1.0), emission_strength=0.25)

    # Head_Accessory: Contoured tempo running headband with rear knot tails
    bm_h = bmesh.new()
    hb_rot = Euler((math.radians(-10.0), 0.0, 0.0), "XYZ").to_matrix()
    add_torus_ring(
        bm_h, Vector((0.0, 0.002, 1.616)), hb_rot,
        major_rx=0.112, major_ry=0.121, minor_r=0.017, mat_idx=0, n_major=18, n_minor=6,
    )
    # Crisp reflective tempo stripe emblem at front temple
    ht.add_sculpted_box(
        bm_h, center=Vector((0.056, -0.118, 1.622)), size_xyz=(0.036, 0.010, 0.012),
        bevel=0.002, mat_idx=1, rot_mat=Matrix.Rotation(math.radians(-26.0), 3, "Z"), simple_bevel=True,
    )
    # Flowing rear headband tie tails
    for side, z_end in ((1.0, 1.545), (-1.0, 1.525)):
        ht.add_curved_tube(
            bm_h,
            [Vector((0.012 * side, 0.122, 1.608)), Vector((0.034 * side, 0.145, 1.576)), Vector((0.044 * side, 0.150, z_end))],
            [(0.011, 0.006), (0.012, 0.005), (0.007, 0.003)],
            n_seg=5, mat_idx=0, ref_up=Vector((0, 1, 0)),
        )
    head_obj = ht.finalize_mesh_object("Head_Accessory", bm_h, [m_orange, m_white])

    # Chest_Accessory: Ergonomic Trail-Runner Hydration Pack + Twin Front Soft Flasks!
    bm_c = bmesh.new()
    # Sleek tapered runner hydration pack on upper/mid back
    pack_spec = [
        (0.990, 0.146, 0.102, 0.048, 0.052, 0.0, 0.04, 0),
        (1.110, 0.156, 0.118, 0.054, 0.062, 0.0, 0.04, 0),
        (1.245, 0.152, 0.112, 0.050, 0.056, 0.0, 0.04, 0),
        (1.335, 0.134, 0.088, 0.038, 0.042, 0.0, 0.04, 1),  # high-vis orange top collar
    ]
    ht.add_z_loft(bm_c, pack_spec, n_seg=10, mat_idx=0, squircle=0.45)
    # High-vis reflective chevron strip & bungee cord accent on pack
    ht.add_sculpted_box(
        bm_c, center=Vector((0.0, 0.214, 1.155)), size_xyz=(0.135, 0.016, 0.022),
        bevel=0.003, mat_idx=3, simple_bevel=True,
    )
    ht.add_sculpted_box(
        bm_c, center=Vector((0.0, 0.210, 1.070)), size_xyz=(0.145, 0.020, 0.052),
        bevel=0.004, mat_idx=1, simple_bevel=True,
    )
    # Twin shoulder harness straps + cyan hydration soft-flasks on front chest!
    for side in (1.0, -1.0):
        add_body_strap(
            bm_c,
            [
                Vector((0.072 * side,  0.145, 1.320)),
                Vector((0.098 * side,  0.035, 1.374)),
                Vector((0.095 * side, -0.092, 1.310)),
                Vector((0.092 * side, -0.128, 1.165)),
                Vector((0.125 * side, -0.085, 1.020)),
                Vector((0.140 * side,  0.070, 1.010)),
                Vector((0.085 * side,  0.145, 1.015)),
            ],
            width=0.034, thickness=0.008, mat_idx=0,
        )
        # Sculpted front soft hydration flask + bite nozzle!
        ht.add_z_loft(
            bm_c,
            [
                (1.078, -0.134, 0.025, 0.020, 0.020, 0.0, 0.0, 2),
                (1.135, -0.138, 0.028, 0.022, 0.022, 0.0, 0.0, 2),
                (1.198, -0.136, 0.026, 0.020, 0.020, 0.0, 0.0, 2),
                (1.224, -0.134, 0.014, 0.014, 0.014, 0.0, 0.0, 1),
                (1.252, -0.132, 0.007, 0.007, 0.007, 0.0, 0.0, 3),
            ],
            n_seg=8, mat_idx=2, x_offset=0.092 * side,
        )
    chest_obj = ht.finalize_mesh_object("Chest_Accessory", bm_c, [m_pack, m_orange, m_flask, m_white])
    return head_obj, chest_obj


def build_kit_marcus() -> Tuple[bpy.types.Object, bpy.types.Object]:
    """3. Marcus (NYC West Village Acoustic Scout): Acoustic Beanie Pin + Waxed Field Rucksack & Brass Tuning Fork."""
    m_wax = make_mat("Mat_Marcus_WaxCanvas", (0.34, 0.44, 0.34), roughness=0.76)
    m_leather = make_mat("Mat_Marcus_SaddleLeather", (0.46, 0.27, 0.14), roughness=0.52)
    m_brass = make_mat("Mat_Marcus_Brass", (0.86, 0.68, 0.28), roughness=0.22, metallic=0.88)
    m_cream = make_mat("Mat_Marcus_Cord", (0.88, 0.80, 0.65), roughness=0.78)

    # Head_Accessory: Brass acoustic crest pin & tucked wooden tuning peg on beanie cuff
    bm_h = bmesh.new()
    ht.add_sculpted_box(
        bm_h, center=Vector((-0.072, -0.106, 1.630)), size_xyz=(0.032, 0.012, 0.028),
        bevel=0.003, mat_idx=1, rot_mat=Matrix.Rotation(math.radians(32.0), 3, "Z"), simple_bevel=True,
    )
    add_ellipsoid(bm_h, Vector((-0.076, -0.114, 1.632)), (0.010, 0.008, 0.010), mat_idx=0, u_seg=8, v_seg=5)
    # Warm knitted acoustic ear-muff band rim accent hugging back of beanie
    add_torus_ring(
        bm_h, Vector((0.0, 0.012, 1.622)), Euler((math.radians(-15.0), 0.0, 0.0), "XYZ").to_matrix(),
        major_rx=0.118, major_ry=0.128, minor_r=0.010, mat_idx=0, n_major=16, n_minor=5,
    )
    head_obj = ht.finalize_mesh_object("Head_Accessory", bm_h, [m_brass, m_leather])

    # Chest_Accessory: Rolled-Top Waxed Canvas Field Rucksack + Gleaming Brass Tuning-Fork Necklace!
    bm_c = bmesh.new()
    ruck_spec = [
        (0.955, 0.168, 0.142, 0.068, 0.074, 0.0, 0.03, 0),
        (1.090, 0.178, 0.150, 0.072, 0.080, 0.0, 0.03, 0),
        (1.255, 0.172, 0.142, 0.066, 0.074, 0.0, 0.03, 0),
        (1.335, 0.158, 0.132, 0.056, 0.064, 0.0, 0.02, 1),  # rolled saddle-leather flap lid!
    ]
    ht.add_z_loft(bm_c, ruck_spec, n_seg=10, mat_idx=0, squircle=0.45)
    # Bedroll / acoustic mat rolled across top of rucksack + dual leather buckle straps!
    ht.add_curved_tube(
        bm_c,
        [Vector((-0.142, 0.186, 1.352)), Vector((0.0, 0.192, 1.356)), Vector((0.142, 0.186, 1.352))],
        [(0.034, 0.034), (0.038, 0.038), (0.034, 0.034)],
        n_seg=8, mat_idx=3, ref_up=Vector((0, 0, 1)),
    )
    for side in (1.0, -1.0):
        ht.add_sculpted_box(
            bm_c, center=Vector((0.074 * side, 0.252, 1.155)), size_xyz=(0.024, 0.016, 0.295),
            bevel=0.003, mat_idx=1, simple_bevel=True,
        )
        ht.add_sculpted_box(
            bm_c, center=Vector((0.074 * side, 0.260, 1.072)), size_xyz=(0.030, 0.016, 0.026),
            bevel=0.002, mat_idx=2, simple_bevel=True,
        )
        add_body_strap(
            bm_c,
            [
                Vector((0.086 * side,  0.155, 1.330)),
                Vector((0.118 * side,  0.035, 1.375)),
                Vector((0.114 * side, -0.105, 1.285)),
                Vector((0.134 * side, -0.102, 1.090)),
                Vector((0.168 * side,  0.045, 0.995)),
                Vector((0.112 * side,  0.160, 0.990)),
            ],
            width=0.030, thickness=0.008, mat_idx=1,
        )
    # Brass Tuning-Fork Chest Charm hanging on cord over chest!
    ht.add_curved_tube(
        bm_c,
        [Vector((0.046, -0.100, 1.360)), Vector((0.0, -0.140, 1.240)), Vector((-0.046, -0.100, 1.360))],
        [(0.0035, 0.0035)] * 3, n_seg=4, mat_idx=3, ref_up=Vector((0, -1, 0)),
    )
    # Tuning-fork U-prongs & stem
    ht.add_curved_tube(
        bm_c,
        [
            Vector((-0.022, -0.145, 1.235)),
            Vector((-0.022, -0.146, 1.178)),
            Vector(( 0.000, -0.146, 1.164)),
            Vector(( 0.022, -0.146, 1.178)),
            Vector(( 0.022, -0.145, 1.235)),
        ],
        [(0.0055, 0.0055)] * 5, n_seg=5, mat_idx=2, ref_up=Vector((0, -1, 0)),
    )
    ht.add_curved_tube(
        bm_c,
        [Vector((0.0, -0.146, 1.165)), Vector((0.0, -0.146, 1.125))],
        [(0.006, 0.006), (0.007, 0.007)], n_seg=5, mat_idx=2, ref_up=Vector((0, -1, 0)),
    )
    chest_obj = ht.finalize_mesh_object("Chest_Accessory", bm_c, [m_wax, m_leather, m_brass, m_cream])
    return head_obj, chest_obj


def build_kit_clara() -> Tuple[bpy.types.Object, bpy.types.Object]:
    """4. Clara (NYC SoHo Archivist): Round Gold-Rimmed Spectacles + Slung Leather-and-Brass Field Folio."""
    m_gold = make_mat("Mat_Clara_AntiqueGold", (0.88, 0.72, 0.30), roughness=0.20, metallic=0.90)
    m_glass = make_mat("Mat_Clara_OpticGlass", (0.76, 0.88, 0.94), roughness=0.06, metallic=0.10, coat=0.95)
    m_folio = make_mat("Mat_Clara_FolioLeather", (0.48, 0.27, 0.14), roughness=0.46)
    m_emerald = make_mat("Mat_Clara_EmeraldSpine", (0.14, 0.42, 0.34), roughness=0.62)

    # Head_Accessory: Round gold-rimmed Archivist Spectacles hugging nose bridge & ears!
    bm_h = bmesh.new()
    lens_rot = Euler((math.radians(90.0), 0.0, 0.0), "XYZ").to_matrix()
    for side in (1.0, -1.0):
        c_eye = Vector((0.036 * side, -0.114, 1.566))
        add_torus_ring(
            bm_h, c_eye, lens_rot, major_rx=0.024, major_ry=0.023, minor_r=0.0028,
            mat_idx=0, n_major=14, n_minor=5,
        )
        # Subtle thin optical lens disc recessed inside gold rim
        add_ellipsoid(bm_h, c_eye + Vector((0.0, 0.001, 0.0)), (0.021, 0.0025, 0.020), mat_idx=1, u_seg=10, v_seg=4)
        # Slender gold temple arm curving back over ear
        ht.add_curved_tube(
            bm_h,
            [
                Vector((0.060 * side, -0.112, 1.568)),
                Vector((0.096 * side, -0.060, 1.572)),
                Vector((0.102 * side,  0.008, 1.574)),
                Vector((0.096 * side,  0.026, 1.552)),
            ],
            [(0.0024, 0.0024)] * 4, n_seg=4, mat_idx=0, ref_up=Vector((0, 0, 1)),
        )
    # Arched gold nose bridge
    ht.add_curved_tube(
        bm_h,
        [Vector((-0.013, -0.114, 1.570)), Vector((0.0, -0.118, 1.575)), Vector((0.013, -0.114, 1.570))],
        [(0.0024, 0.0024)] * 3, n_seg=4, mat_idx=0, ref_up=Vector((0, 0, 1)),
    )
    head_obj = ht.finalize_mesh_object("Head_Accessory", bm_h, [m_gold, m_glass])

    # Chest_Accessory: Large Slung Leather-and-Brass Archivist Portfolio Case across back/hip + strap!
    bm_c = bmesh.new()
    f_center = Vector((0.095, 0.158, 1.035))
    f_rot = Euler((math.radians(8.0), math.radians(16.0), math.radians(-18.0)), "XYZ").to_matrix()
    # Main leather folio case
    ht.add_sculpted_box(
        bm_c, center=f_center, size_xyz=(0.310, 0.052, 0.245),
        bevel=0.008, mat_idx=0, rot_mat=f_rot,
    )
    # Emerald archival cloth spine + brass corner clasps & front lock plate!
    ht.add_sculpted_box(
        bm_c, center=f_center + (f_rot @ Vector((0.0, 0.002, 0.118))),
        size_xyz=(0.316, 0.056, 0.036), bevel=0.005, mat_idx=2, rot_mat=f_rot, simple_bevel=True,
    )
    ht.add_sculpted_box(
        bm_c, center=f_center + (f_rot @ Vector((0.0, 0.028, 0.020))),
        size_xyz=(0.048, 0.014, 0.056), bevel=0.003, mat_idx=1, rot_mat=f_rot, simple_bevel=True,
    )
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            ht.add_sculpted_box(
                bm_c, center=f_center + (f_rot @ Vector((0.145 * sx, 0.004, 0.112 * sz))),
                size_xyz=(0.032, 0.058, 0.032), bevel=0.003, mat_idx=1, rot_mat=f_rot, simple_bevel=True,
            )
    # Crossbody leather sling strap
    add_body_strap(
        bm_c,
        [
            f_center + (f_rot @ Vector((-0.140, -0.010, 0.100))),
            Vector((-0.105,  0.125, 1.290)),
            Vector((-0.125,  0.020, 1.375)),
            Vector((-0.102, -0.105, 1.295)),
            Vector(( 0.010, -0.132, 1.150)),
            Vector(( 0.145, -0.095, 1.015)),
            Vector(( 0.185,  0.035, 0.990)),
            f_center + (f_rot @ Vector(( 0.140, -0.010, 0.080))),
        ],
        width=0.026, thickness=0.007, mat_idx=0,
    )
    chest_obj = ht.finalize_mesh_object("Chest_Accessory", bm_c, [m_folio, m_gold, m_emerald])
    return head_obj, chest_obj


def build_kit_kenji() -> Tuple[bpy.types.Object, bpy.types.Object]:
    """5. Kenji (Tokyo Shibuya Synth Tech): Iconic Over-Ear Studio Headphones + Modular Chest Synth Rig."""
    m_matte = make_mat("Mat_Kenji_MatteCarbon", (0.14, 0.16, 0.21), roughness=0.38, metallic=0.18)
    m_crimson = make_mat("Mat_Kenji_ShibuyaCrimson", (0.88, 0.18, 0.28), roughness=0.34, coat=0.4)
    m_silver = make_mat("Mat_Kenji_BrushedMetal", (0.82, 0.84, 0.88), roughness=0.22, metallic=0.88)
    m_led = make_mat("Mat_Kenji_CyanLED", (0.20, 0.92, 1.00), roughness=0.15, emission_srgb=(0.20, 0.92, 1.00), emission_strength=1.8)

    # Head_Accessory: Bold Iconic Over-Ear Shibuya Studio Headphones arching cleanly over head/cap!
    bm_h = bmesh.new()
    # Sculpted padded studio headband arching cleanly over Hair_Cap crown (bold unmistakable silhouette!)
    band_pts = [
        Vector((-0.132, 0.008, 1.564)),
        Vector((-0.144, 0.008, 1.652)),
        Vector((-0.102, 0.008, 1.728)),
        Vector(( 0.000, 0.008, 1.756)),
        Vector(( 0.102, 0.008, 1.728)),
        Vector(( 0.144, 0.008, 1.652)),
        Vector(( 0.132, 0.008, 1.564)),
    ]
    band_rads = [(0.010, 0.018), (0.012, 0.022), (0.015, 0.026), (0.017, 0.030), (0.015, 0.026), (0.012, 0.022), (0.010, 0.018)]
    ht.add_curved_tube(
        bm_h, band_pts, band_rads, n_seg=8, mat_idx=0, ref_up=Vector((0, -1, 0)),
        per_ring_mats=[2, 1, 0, 0, 1, 2],
    )
    # Large sculpted studio earcups + plush cushions + crimson acoustic rings + glowing cyan LED ring!
    cup_rot_l = Matrix.Rotation(math.radians(-90.0), 3, "Z")
    cup_rot_r = Matrix.Rotation(math.radians( 90.0), 3, "Z")
    for side, crot in ((1.0, cup_rot_l), (-1.0, cup_rot_r)):
        cup_orig = Vector((0.106 * side, 0.008, 1.552))
        ht.add_lathe_stack(
            bm_h, origin=cup_orig, rot_mat=crot, n_seg=14,
            axis_profiles=[
                ( 0.000, 0.048, 0),  # inner plush earpad cushion
                (-0.016, 0.056, 0),  # cushion bulge
                (-0.028, 0.052, 2),  # brushed silver housing bezel
                (-0.044, 0.050, 1),  # bold crimson Shibuya acoustic ring!
                (-0.056, 0.042, 1),  # crimson studio dome cap
                (-0.062, 0.026, 3),  # glowing cyan studio LED emblem!
            ],
            cap_start_offset=0.002, cap_end_offset=-0.002, smooth=True,
        )
    head_obj = ht.finalize_mesh_object("Head_Accessory", bm_h, [m_matte, m_crimson, m_silver, m_led])

    # Chest_Accessory: Harajuku Techwear Modular Chest-Synth Rig & Twin Straps!
    bm_c = bmesh.new()
    s_center = Vector((0.0, -0.146, 1.158))
    s_rot = Matrix.Rotation(math.radians(-8.0), 3, "X")
    ht.add_sculpted_box(
        bm_c, center=s_center, size_xyz=(0.175, 0.044, 0.115),
        bevel=0.006, mat_idx=0, rot_mat=s_rot,
    )
    # Glowing cyan OLED waveform strip + crimson beat pads + machined silver rotary encoders!
    ht.add_sculpted_box(
        bm_c, center=s_center + (s_rot @ Vector((-0.026, -0.024, 0.024))),
        size_xyz=(0.088, 0.008, 0.030), bevel=0.002, mat_idx=3, rot_mat=s_rot, simple_bevel=True,
    )
    for px in (-0.052, -0.018, 0.016, 0.050):
        ht.add_sculpted_box(
            bm_c, center=s_center + (s_rot @ Vector((px, -0.024, -0.022))),
            size_xyz=(0.024, 0.010, 0.024), bevel=0.002, mat_idx=1, rot_mat=s_rot, simple_bevel=True,
        )
    for kx in (0.042, 0.068):
        ht.add_lathe_stack(
            bm_c, origin=s_center + (s_rot @ Vector((kx, -0.022, 0.024))), rot_mat=s_rot, n_seg=8,
            axis_profiles=[(0.0, 0.010, 2), (-0.012, 0.009, 2)], smooth=False,
        )
    # Techwear harness straps over shoulders & waist
    for side in (1.0, -1.0):
        add_body_strap(
            bm_c,
            [
                Vector((0.068 * side, -0.132, 1.210)),
                Vector((0.095 * side, -0.085, 1.325)),
                Vector((0.095 * side,  0.040, 1.368)),
                Vector((0.065 * side,  0.130, 1.240)),
                Vector((0.000,         0.138, 1.140)),
            ],
            width=0.026, thickness=0.007, mat_idx=0,
        )
    chest_obj = ht.finalize_mesh_object("Chest_Accessory", bm_c, [m_matte, m_crimson, m_silver, m_led])
    return head_obj, chest_obj


def build_kit_hana() -> Tuple[bpy.types.Object, bpy.types.Object]:
    """6. Hana (Tokyo Cat Street Optics Curator): Wide-Brim Aoyama Curator Hat + Crystal Prism & Gallery Tote."""
    m_wool = make_mat("Mat_Hana_CreamWool", (0.93, 0.89, 0.82), roughness=0.78)
    m_rose = make_mat("Mat_Hana_SakuraRose", (0.85, 0.42, 0.56), roughness=0.58)
    m_prism = make_mat("Mat_Hana_CrystalPrism", (0.82, 0.94, 1.00), roughness=0.06, metallic=0.12, coat=0.95, emission_srgb=(0.95, 0.72, 0.86), emission_strength=0.45)
    m_gold = make_mat("Mat_Hana_GoldChain", (0.90, 0.76, 0.38), roughness=0.22, metallic=0.88)

    # Head_Accessory: Chic Wide-Brim Aoyama Curator Hat w/ Sakura Ribbon Band!
    bm_h = bmesh.new()
    h_orig = Vector((0.0, 0.008, 1.652))
    h_rot = Euler((math.radians(-7.0), math.radians(5.0), 0.0), "XYZ").to_matrix()
    add_hat_lathe(
        bm_h, h_orig, h_rot, n_seg=18,
        levels=[
            (-0.004, 0.112, 0.122, 0),  # inner brim tuck
            (-0.016, 0.212, 0.222, 0),  # dramatic sculptural wide saucer brim!
            (-0.008, 0.216, 0.226, 0),  # outer brim lip
            ( 0.004, 0.116, 0.126, 1),  # sakura rose silk hatband bottom
            ( 0.026, 0.114, 0.124, 1),  # sakura rose silk hatband top
            ( 0.068, 0.104, 0.114, 0),  # soft sculpted curator crown
            ( 0.094, 0.056, 0.062, 0),  # crown top dome
        ],
        cap_bot_z=0.006, cap_top_z=0.098,
    )
    # Sculpted rose ribbon bow on side of hatband
    for dz in (-0.008, 0.008):
        add_ellipsoid(
            bm_h, h_orig + (h_rot @ Vector((0.118, -0.025, 0.015 + dz))),
            (0.014, 0.032, 0.014), mat_idx=1, rot_mat=h_rot, u_seg=8, v_seg=5,
        )
    head_obj = ht.finalize_mesh_object("Head_Accessory", bm_h, [m_wool, m_rose])

    # Chest_Accessory: Faceted Optical Crystal Prism Pendant + Structured Aoyama Gallery Tote!
    bm_c = bmesh.new()
    # Gold chain + luminous triangular crystal prism pendant resting at lapel!
    ht.add_curved_tube(
        bm_c,
        [Vector((0.048, -0.095, 1.362)), Vector((0.0, -0.136, 1.242)), Vector((-0.048, -0.095, 1.362))],
        [(0.003, 0.003)] * 3, n_seg=4, mat_idx=3, ref_up=Vector((0, -1, 0)),
    )
    ht.add_z_loft(
        bm_c,
        [
            (1.168, -0.142, 0.004, 0.004, 0.004, 0.0, 0.0, 2),
            (1.202, -0.144, 0.022, 0.020, 0.020, 0.0, 0.0, 2),
            (1.242, -0.142, 0.008, 0.008, 0.008, 0.0, 0.0, 3),
        ],
        n_seg=6, mat_idx=2,
    )
    # Structured sakura-rose leather Aoyama gallery tote slung cleanly across back-left hip
    t_center = Vector((0.130, 0.146, 0.995))
    t_rot = Euler((math.radians(6.0), math.radians(10.0), math.radians(-24.0)), "XYZ").to_matrix()
    ht.add_sculpted_box(
        bm_c, center=t_center, size_xyz=(0.245, 0.068, 0.215),
        bevel=0.010, mat_idx=1, rot_mat=t_rot,
    )
    ht.add_sculpted_box(
        bm_c, center=t_center + (t_rot @ Vector((0.0, 0.036, 0.025))),
        size_xyz=(0.060, 0.012, 0.044), bevel=0.003, mat_idx=3, rot_mat=t_rot, simple_bevel=True,
    )
    add_body_strap(
        bm_c,
        [
            t_center + (t_rot @ Vector((-0.110, 0.0, 0.095))),
            Vector((-0.088,  0.124, 1.285)),
            Vector((-0.115,  0.015, 1.372)),
            Vector((-0.092, -0.108, 1.285)),
            Vector(( 0.028, -0.128, 1.135)),
            Vector(( 0.165, -0.065, 0.995)),
            t_center + (t_rot @ Vector(( 0.110, 0.0, 0.095))),
        ],
        width=0.022, thickness=0.006, mat_idx=1,
    )
    chest_obj = ht.finalize_mesh_object("Chest_Accessory", bm_c, [m_wool, m_rose, m_prism, m_gold])
    return head_obj, chest_obj


def build_kit_arthur() -> Tuple[bpy.types.Object, bpy.types.Object]:
    """7. Arthur (London Soho Horologist): Classic British Bowler Hat + Chained Brass Pocket Watch & Loupe."""
    m_felt = make_mat("Mat_Arthur_BowlerCharcoal", (0.14, 0.15, 0.18), roughness=0.76)
    m_tweed = make_mat("Mat_Arthur_TweedBand", (0.64, 0.50, 0.30), roughness=0.80)
    m_brass = make_mat("Mat_Arthur_HorologyBrass", (0.90, 0.72, 0.28), roughness=0.18, metallic=0.92)
    m_dial = make_mat("Mat_Arthur_WatchDial", (0.96, 0.94, 0.86), roughness=0.22, coat=0.85)
    m_leather = make_mat("Mat_Arthur_SatchelLeather", (0.44, 0.28, 0.16), roughness=0.52)

    # Head_Accessory: Iconic Classic British Savile Row Bowler Hat!
    bm_h = bmesh.new()
    bh_orig = Vector((0.0, 0.008, 1.648))
    bh_rot = Euler((math.radians(-4.0), 0.0, 0.0), "XYZ").to_matrix()
    add_hat_lathe(
        bm_h, bh_orig, bh_rot, n_seg=18,
        levels=[
            (-0.004, 0.106, 0.118, 0),  # inner brim seat
            (-0.002, 0.156, 0.168, 0),  # rolled Savile Row brim underside
            ( 0.014, 0.158, 0.170, 0),  # curled upward bowler brim lip!
            ( 0.006, 0.112, 0.124, 1),  # heritage tweed ribbon bottom
            ( 0.028, 0.112, 0.124, 1),  # heritage tweed ribbon top
            ( 0.068, 0.108, 0.118, 0),  # full rounded dome mid
            ( 0.102, 0.088, 0.096, 0),  # iconic spherical bowler dome!
            ( 0.122, 0.044, 0.048, 0),  # bowler crown peak
        ],
        cap_bot_z=0.008, cap_top_z=0.126,
    )
    head_obj = ht.finalize_mesh_object("Head_Accessory", bm_h, [m_felt, m_tweed])

    # Chest_Accessory: Chained Brass Pocket Watch Fob + Horologist Loupe + Tweed Waistcoat Sash!
    bm_c = bmesh.new()
    # Twin draped brass watch-chain swags looping cleanly across trench coat front!
    chain_l = [
        Vector(( 0.000, -0.126, 1.075)),
        Vector(( 0.048, -0.130, 1.040)),
        Vector(( 0.102, -0.118, 1.055)),
        Vector(( 0.138, -0.095, 1.095)),
    ]
    chain_r = [
        Vector(( 0.000, -0.126, 1.075)),
        Vector((-0.048, -0.130, 1.036)),
        Vector((-0.098, -0.118, 1.045)),
        Vector((-0.124, -0.102, 1.078)),
    ]
    ht.add_curved_tube(bm_c, chain_l, [(0.0055, 0.0055)] * 4, n_seg=5, mat_idx=2, ref_up=Vector((0, -1, 0)))
    ht.add_curved_tube(bm_c, chain_r, [(0.0055, 0.0055)] * 4, n_seg=5, mat_idx=2, ref_up=Vector((0, -1, 0)))
    # Gleaming oversized brass pocket watch resting against right hip/waist lapel!
    w_rot = Euler((math.radians(8.0), 0.0, math.radians(22.0)), "XYZ").to_matrix()
    w_orig = Vector((-0.108, -0.122, 1.025))
    ht.add_lathe_stack(
        bm_c, origin=w_orig, rot_mat=w_rot, n_seg=14,
        axis_profiles=[
            ( 0.006, 0.026, 2),
            ( 0.000, 0.034, 2),
            (-0.010, 0.034, 2),
            (-0.014, 0.028, 3),  # crisp ivory Roman watch dial!
        ],
        smooth=True,
    )
    # Pocket watch crown & bow ring
    ht.add_sculpted_box(
        bm_c, center=w_orig + (w_rot @ Vector((0.0, -0.004, 0.039))),
        size_xyz=(0.014, 0.012, 0.014), bevel=0.002, mat_idx=2, rot_mat=w_rot, simple_bevel=True,
    )
    # Horologist's brass magnifier loupe pinned to upper left trench lapel!
    l_orig = Vector((0.072, -0.128, 1.242))
    ht.add_lathe_stack(
        bm_c, origin=l_orig, rot_mat=Matrix.Rotation(math.radians(-14.0), 3, "Z"), n_seg=10,
        axis_profiles=[(0.0, 0.016, 2), (-0.018, 0.014, 2), (-0.022, 0.011, 3)], smooth=True,
    )
    # Heritage tan leather horologist tool-satchel at back-left
    s_center = Vector((0.125, 0.145, 0.995))
    s_rot = Euler((math.radians(5.0), math.radians(8.0), math.radians(-22.0)), "XYZ").to_matrix()
    ht.add_sculpted_box(
        bm_c, center=s_center, size_xyz=(0.220, 0.072, 0.175),
        bevel=0.010, mat_idx=4, rot_mat=s_rot,
    )
    ht.add_sculpted_box(
        bm_c, center=s_center + (s_rot @ Vector((0.0, 0.038, 0.018))),
        size_xyz=(0.034, 0.012, 0.042), bevel=0.003, mat_idx=2, rot_mat=s_rot, simple_bevel=True,
    )
    chest_obj = ht.finalize_mesh_object("Chest_Accessory", bm_c, [m_felt, m_tweed, m_brass, m_dial, m_leather])
    return head_obj, chest_obj


def build_kit_priya() -> Tuple[bpy.types.Object, bpy.types.Object]:
    """8. Priya (London Wardour St. Luthier): Rosewood Treble Hair-Comb + Draped Emerald Musician Scarf & Capo Strap."""
    m_emerald = make_mat("Mat_Priya_EmeraldKnit", (0.13, 0.44, 0.32), roughness=0.84)
    m_gold = make_mat("Mat_Priya_BrassTrim", (0.86, 0.68, 0.28), roughness=0.22, metallic=0.88)
    m_wood = make_mat("Mat_Priya_Rosewood", (0.46, 0.18, 0.14), roughness=0.42, coat=0.45)
    m_leather = make_mat("Mat_Priya_GigLeather", (0.32, 0.19, 0.12), roughness=0.56)

    # Head_Accessory: Sculpted Rosewood & Brass Luthier Hair-Comb nestled above ponytail tie!
    bm_h = bmesh.new()
    c_orig = Vector((0.0, 0.118, 1.678))
    c_rot = Euler((math.radians(-42.0), 0.0, 0.0), "XYZ").to_matrix()
    ht.add_sculpted_box(
        bm_h, center=c_orig, size_xyz=(0.095, 0.014, 0.042),
        bevel=0.004, mat_idx=2, rot_mat=c_rot,
    )
    add_torus_ring(
        bm_h, c_orig + (c_rot @ Vector((0.0, 0.010, 0.005))),
        c_rot @ Matrix.Rotation(math.radians(90.0), 3, "X"),
        major_rx=0.022, major_ry=0.022, minor_r=0.004, mat_idx=1, n_major=12, n_minor=5,
    )
    # Brass luthier acoustic hoop earrings
    for side in (1.0, -1.0):
        add_torus_ring(
            bm_h, Vector((0.104 * side, 0.008, 1.514)),
            Matrix.Rotation(math.radians(90.0), 3, "Y"),
            major_rx=0.014, major_ry=0.014, minor_r=0.0028, mat_idx=1, n_major=12, n_minor=4,
        )
    head_obj = ht.finalize_mesh_object("Head_Accessory", bm_h, [m_emerald, m_gold, m_wood])

    # Chest_Accessory: Plush Wrapped Soho Emerald Musician Scarf + Embossed Luthier Gig Strap & Capo Pouch!
    bm_c = bmesh.new()
    # Chunky cozy knit scarf ring wrapping cleanly around collar
    scarf_loop = [
        Vector(( 0.000, -0.120, 1.385)),
        Vector(( 0.092, -0.090, 1.388)),
        Vector(( 0.118,  0.005, 1.392)),
        Vector(( 0.088,  0.104, 1.388)),
        Vector(( 0.000,  0.122, 1.382)),
        Vector((-0.088,  0.104, 1.388)),
        Vector((-0.118,  0.005, 1.392)),
        Vector((-0.092, -0.090, 1.388)),
        Vector(( 0.000, -0.120, 1.385)),
    ]
    ht.add_curved_tube(
        bm_c, ht.sample_catmull_rom(scarf_loop, samples_per_seg=2),
        [(0.034, 0.042)] * (len(scarf_loop) * 2 - 1),
        n_seg=8, mat_idx=0, ref_up=Vector((0, 0, 1)),
    )
    # Cascading front emerald scarf drape w/ gold fringe tips!
    front_tail = [
        Vector((0.056, -0.118, 1.368)),
        Vector((0.068, -0.146, 1.245)),
        Vector((0.072, -0.148, 1.115)),
        Vector((0.066, -0.140, 1.005)),
    ]
    ht.add_curved_tube(
        bm_c, front_tail, [(0.036, 0.018), (0.044, 0.016), (0.046, 0.015), (0.044, 0.012)],
        n_seg=6, mat_idx=0, ref_up=Vector((0, -1, 0)), per_ring_mats=[0, 0, 1],
    )
    # Trailing rear scarf tail over left shoulder
    back_tail = [
        Vector((-0.058, 0.114, 1.368)),
        Vector((-0.072, 0.146, 1.235)),
        Vector((-0.068, 0.148, 1.095)),
    ]
    ht.add_curved_tube(
        bm_c, back_tail, [(0.034, 0.016), (0.042, 0.015), (0.040, 0.012)],
        n_seg=6, mat_idx=0, ref_up=Vector((0, 1, 0)), per_ring_mats=[0, 1],
    )
    # Wide leather guitar gig-strap sling + brass buckle + wooden tuning-capo pouch!
    add_body_strap(
        bm_c,
        [
            Vector((-0.118, -0.095, 1.320)),
            Vector((-0.130,  0.020, 1.368)),
            Vector((-0.065,  0.140, 1.250)),
            Vector(( 0.060,  0.144, 1.110)),
            Vector(( 0.165,  0.045, 0.995)),
            Vector(( 0.145, -0.095, 1.020)),
            Vector(( 0.015, -0.140, 1.165)),
            Vector((-0.118, -0.095, 1.320)),
        ],
        width=0.044, thickness=0.008, mat_idx=3,
    )
    ht.add_sculpted_box(
        bm_c, center=Vector((-0.052, -0.146, 1.245)), size_xyz=(0.048, 0.016, 0.042),
        bevel=0.003, mat_idx=1, rot_mat=Matrix.Rotation(math.radians(36.0), 3, "Y"), simple_bevel=True,
    )
    ht.add_sculpted_box(
        bm_c, center=Vector((0.168, 0.055, 0.995)), size_xyz=(0.055, 0.088, 0.118),
        bevel=0.008, mat_idx=2, simple_bevel=True,
    )
    chest_obj = ht.finalize_mesh_object("Chest_Accessory", bm_c, [m_emerald, m_gold, m_wood, m_leather])
    return head_obj, chest_obj


def build_kit_minjun() -> Tuple[bpy.types.Object, bpy.types.Object]:
    """9. Minjun (Seoul Hongdae Sound Engineer): Studio In-Ear Monitor + ICONIC Diagonal Acoustic Guitar Case!"""
    m_case = make_mat("Mat_Minjun_GuitarCase", (0.28, 0.17, 0.11), roughness=0.48, coat=0.35)
    m_trim = make_mat("Mat_Minjun_CaseTrim", (0.14, 0.16, 0.22), roughness=0.52)
    m_cyan = make_mat("Mat_Minjun_HongdaeCyan", (0.18, 0.86, 0.98), roughness=0.22, emission_srgb=(0.18, 0.86, 0.98), emission_strength=0.95)
    m_brass = make_mat("Mat_Minjun_ChromeLatch", (0.86, 0.86, 0.90), roughness=0.20, metallic=0.90)

    # Head_Accessory: Hongdae busker in-ear monitor loop & glowing cyan monitor bud + silver hair clip!
    bm_h = bmesh.new()
    for side in (1.0, -1.0):
        add_ellipsoid(bm_h, Vector((0.106 * side, 0.002, 1.546)), (0.012, 0.015, 0.016), mat_idx=2, u_seg=8, v_seg=5)
        ht.add_curved_tube(
            bm_h,
            [
                Vector((0.106 * side,  0.002, 1.556)),
                Vector((0.108 * side,  0.016, 1.578)),
                Vector((0.098 * side,  0.022, 1.535)),
                Vector((0.082 * side,  0.018, 1.482)),
            ],
            [(0.0035, 0.0035)] * 4, n_seg=4, mat_idx=1, ref_up=Vector((side, 0, 0)),
        )
    # Sleek silver acoustic hair clip on left temple fringe
    ht.add_sculpted_box(
        bm_h, center=Vector((0.072, -0.098, 1.622)), size_xyz=(0.032, 0.008, 0.009),
        bevel=0.002, mat_idx=3, rot_mat=Matrix.Rotation(math.radians(-30.0), 3, "Z"), simple_bevel=True,
    )
    head_obj = ht.finalize_mesh_object("Head_Accessory", bm_h, [m_case, m_trim, m_cyan, m_brass])

    # Chest_Accessory: Full-Scale Iconic Diagonal Hardshell Acoustic Guitar Case across back!
    bm_c = bmesh.new()
    g_center = Vector((-0.015, 0.196, 1.215))
    # Tilted 26° diagonally so the iconic guitar headstock rises clearly above the left shoulder!
    g_rot = Euler((math.radians(5.0), math.radians(-26.0), 0.0), "XYZ").to_matrix()
    add_guitar_case_prism(bm_c, g_center, g_rot, mat_body=0, mat_trim=1, mat_metal=3)

    # Neon cyan Hongdae indie band sticker badge on lower bout of guitar case!
    ht.add_sculpted_box(
        bm_c, center=g_center + (g_rot @ Vector((0.008, 0.072, -0.200))),
        size_xyz=(0.096, 0.010, 0.048), bevel=0.003, mat_idx=2, rot_mat=g_rot, simple_bevel=True,
    )
    # Padded crossbody gig-case shoulder strap
    add_body_strap(
        bm_c,
        [
            g_center + (g_rot @ Vector((0.020, -0.050, 0.240))),
            Vector(( 0.116,  0.045, 1.376)),
            Vector(( 0.108, -0.105, 1.290)),
            Vector(( 0.000, -0.136, 1.150)),
            Vector((-0.140, -0.102, 1.015)),
            Vector((-0.178,  0.030, 0.990)),
            g_center + (g_rot @ Vector((-0.080, -0.050, -0.220))),
        ],
        width=0.042, thickness=0.010, mat_idx=1,
    )
    chest_obj = ht.finalize_mesh_object("Chest_Accessory", bm_c, [m_case, m_trim, m_cyan, m_brass])
    return head_obj, chest_obj


def build_kit_sora() -> Tuple[bpy.types.Object, bpy.types.Object]:
    """10. Sora (Seoul Hanok Indie Producer): Seoul Bucket Hat + Field-Recorder & Boom-Mic Satchel."""
    m_oat = make_mat("Mat_Sora_BucketOat", (0.86, 0.78, 0.65), roughness=0.80)
    m_amber = make_mat("Mat_Sora_GingkoAmber", (0.88, 0.56, 0.18), roughness=0.62)
    m_leather = make_mat("Mat_Sora_RecorderLeather", (0.46, 0.27, 0.14), roughness=0.52)
    m_metal = make_mat("Mat_Sora_MicChrome", (0.78, 0.80, 0.84), roughness=0.26, metallic=0.86)
    m_fuzzy = make_mat("Mat_Sora_DeadcatFuzzy", (0.28, 0.27, 0.30), roughness=0.92)

    # Head_Accessory: Iconic Seoul Streetwear Stitched Bucket Hat with Gingko Amber Piping!
    bm_h = bmesh.new()
    bh_orig = Vector((0.0, 0.008, 1.638))
    bh_rot = Euler((math.radians(-6.0), 0.0, 0.0), "XYZ").to_matrix()
    add_hat_lathe(
        bm_h, bh_orig, bh_rot, n_seg=16,
        levels=[
            (-0.022, 0.168, 0.178, 1),  # downward-angled bucket brim edge (amber piping!)
            (-0.012, 0.165, 0.175, 0),  # bucket brim mid
            ( 0.014, 0.114, 0.124, 0),  # brim-to-crown crease
            ( 0.026, 0.113, 0.123, 1),  # gingko amber ribbon band
            ( 0.068, 0.102, 0.112, 0),  # crisp bucket bucket-wall
            ( 0.088, 0.092, 0.100, 0),  # flat-top bucket hat bevel
        ],
        cap_bot_z=0.008, cap_top_z=0.091,
    )
    head_obj = ht.finalize_mesh_object("Head_Accessory", bm_h, [m_oat, m_amber])

    # Chest_Accessory: Indie Producer's Retro Field-Recorder Satchel + Shotgun Boom-Mic Peeking Over Shoulder!
    bm_c = bmesh.new()
    bag_c = Vector((-0.148, 0.095, 1.010))
    bag_rot = Euler((math.radians(6.0), math.radians(-8.0), math.radians(28.0)), "XYZ").to_matrix()
    # Structured leather field-recorder bag
    ht.add_sculpted_box(
        bm_c, center=bag_c, size_xyz=(0.185, 0.092, 0.148),
        bevel=0.008, mat_idx=2, rot_mat=bag_rot,
    )
    # Brushed chrome top face with twin warm amber VU meter windows!
    ht.add_sculpted_box(
        bm_c, center=bag_c + (bag_rot @ Vector((0.0, 0.0, 0.074))),
        size_xyz=(0.168, 0.076, 0.016), bevel=0.003, mat_idx=3, rot_mat=bag_rot, simple_bevel=True,
    )
    for vx in (-0.042, 0.042):
        ht.add_sculpted_box(
            bm_c, center=bag_c + (bag_rot @ Vector((vx, 0.046, 0.015))),
            size_xyz=(0.042, 0.012, 0.032), bevel=0.002, mat_idx=1, rot_mat=bag_rot, simple_bevel=True,
        )
    # Crossbody producer strap
    add_body_strap(
        bm_c,
        [
            bag_c + (bag_rot @ Vector((0.080, 0.0, 0.068))),
            Vector(( 0.095,  0.130, 1.290)),
            Vector(( 0.120,  0.025, 1.374)),
            Vector(( 0.098, -0.104, 1.292)),
            Vector((-0.025, -0.134, 1.145)),
            Vector((-0.165, -0.055, 1.035)),
            bag_c + (bag_rot @ Vector((-0.080, 0.0, 0.068))),
        ],
        width=0.028, thickness=0.007, mat_idx=2,
    )
    # Iconic Shotgun Boom-Mic + Fluffy Deadcat Windscreen rising diagonally behind right shoulder!
    boom_pts = [
        Vector((-0.105, 0.138, 1.060)),
        Vector((-0.128, 0.156, 1.280)),
        Vector((-0.148, 0.172, 1.485)),
    ]
    ht.add_curved_tube(bm_c, boom_pts, [(0.011, 0.011), (0.010, 0.010), (0.010, 0.010)], n_seg=6, mat_idx=3, ref_up=Vector((0, 1, 0)))
    # Sculpted fuzzy windscreen capsule at top of boom pole!
    w_rot = Euler((math.radians(-18.0), math.radians(-14.0), 0.0), "XYZ").to_matrix()
    add_ellipsoid(bm_c, Vector((-0.154, 0.180, 1.548)), (0.032, 0.032, 0.074), mat_idx=4, rot_mat=w_rot, u_seg=10, v_seg=6)

    chest_obj = ht.finalize_mesh_object("Chest_Accessory", bm_c, [m_oat, m_amber, m_leather, m_metal, m_fuzzy])
    return head_obj, chest_obj


NPC_KIT_REGISTRY = [
    # (npc_id, label, hair_mesh, outfit_mesh, showcase_palette_srgb, builder_fn)
    (
        "trainer_maya", "Maya (NYC)", "Hair_Bob", "Outfit_Parka",
        {"jacket": (0.77, 0.49, 0.23), "accent": (0.94, 0.90, 0.85), "pants": (0.16, 0.18, 0.22), "skin": (0.85, 0.72, 0.61), "hair": (0.15, 0.11, 0.10)},
        build_kit_maya,
    ),
    (
        "trainer_devon", "Devon (NYC)", "Hair_Waves", "Outfit_TechVest",
        {"jacket": (0.18, 0.42, 0.64), "accent": (0.90, 0.48, 0.27), "pants": (0.17, 0.20, 0.24), "skin": (0.61, 0.44, 0.32), "hair": (0.12, 0.10, 0.09)},
        build_kit_devon,
    ),
    (
        "trainer_marcus", "Marcus (NYC)", "Hair_Beanie", "Outfit_Bomber",
        {"jacket": (0.24, 0.42, 0.33), "accent": (0.89, 0.78, 0.61), "pants": (0.27, 0.22, 0.18), "skin": (0.72, 0.54, 0.41), "hair": (0.17, 0.13, 0.11)},
        build_kit_marcus,
    ),
    (
        "trainer_clara", "Clara (NYC)", "Hair_Ponytail", "Outfit_Trench",
        {"jacket": (0.14, 0.35, 0.30), "accent": (0.87, 0.71, 0.31), "pants": (0.13, 0.15, 0.18), "skin": (0.88, 0.76, 0.65), "hair": (0.35, 0.24, 0.16)},
        build_kit_clara,
    ),
    (
        "trainer_kenji", "Kenji (Tokyo)", "Hair_Cap", "Outfit_TechVest",
        {"jacket": (0.15, 0.20, 0.38), "accent": (0.85, 0.18, 0.28), "pants": (0.12, 0.13, 0.17), "skin": (0.87, 0.75, 0.64), "hair": (0.10, 0.10, 0.13)},
        build_kit_kenji,
    ),
    (
        "trainer_hana", "Hana (Tokyo)", "Hair_Bob", "Outfit_Trench",
        {"jacket": (0.90, 0.86, 0.80), "accent": (0.85, 0.45, 0.56), "pants": (0.21, 0.19, 0.23), "skin": (0.89, 0.78, 0.68), "hair": (0.14, 0.11, 0.12)},
        build_kit_hana,
    ),
    (
        "trainer_arthur", "Arthur (London)", "Hair_Waves", "Outfit_Trench",
        {"jacket": (0.14, 0.20, 0.30), "accent": (0.65, 0.53, 0.35), "pants": (0.24, 0.21, 0.18), "skin": (0.87, 0.76, 0.66), "hair": (0.29, 0.26, 0.24)},
        build_kit_arthur,
    ),
    (
        "trainer_priya", "Priya (London)", "Hair_Ponytail", "Outfit_Bomber",
        {"jacket": (0.43, 0.14, 0.20), "accent": (0.13, 0.41, 0.31), "pants": (0.14, 0.15, 0.18), "skin": (0.66, 0.47, 0.34), "hair": (0.09, 0.08, 0.09)},
        build_kit_priya,
    ),
    (
        "trainer_minjun", "Minjun (Seoul)", "Hair_Waves", "Outfit_Varsity",
        {"jacket": (0.12, 0.15, 0.20), "accent": (0.13, 0.72, 0.81), "pants": (0.14, 0.15, 0.19), "skin": (0.88, 0.75, 0.64), "hair": (0.09, 0.10, 0.13)},
        build_kit_minjun,
    ),
    (
        "trainer_sora", "Sora (Seoul)", "Hair_Bob", "Outfit_Parka",
        {"jacket": (0.82, 0.76, 0.66), "accent": (0.85, 0.54, 0.17), "pants": (0.17, 0.20, 0.27), "skin": (0.89, 0.78, 0.67), "hair": (0.13, 0.11, 0.11)},
        build_kit_sora,
    ),
]


def verify_roundtrip_kit_glb(glb_path: Path, godot_path: Path, npc_id: str) -> Dict:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(glb_path))

    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    mesh_names = sorted(o.name for o in meshes)
    total_tris = 0
    total_verts = 0
    nan_verts = 0
    non_manifold = 0
    zero_area = 0
    has_color_0 = True

    for obj in meshes:
        m = obj.data
        m.calc_loop_triangles()
        total_tris += len(m.loop_triangles)
        total_verts += len(m.vertices)
        if not m.color_attributes:
            has_color_0 = False
        for v in m.vertices:
            if not (math.isfinite(v.co.x) and math.isfinite(v.co.y) and math.isfinite(v.co.z)):
                nan_verts += 1
        bm = bmesh.new()
        bm.from_mesh(m)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        non_manifold += sum(1 for e in bm.edges if not e.is_manifold)
        zero_area += sum(1 for f in bm.faces if f.calc_area() < 1e-9)
        bm.free()

    glb_bytes = glb_path.stat().st_size
    sha_out = sha256_file(glb_path)
    sha_godot = sha256_file(godot_path)
    failures: List[str] = []
    if "Head_Accessory" not in mesh_names:
        failures.append("Missing Head_Accessory node")
    if "Chest_Accessory" not in mesh_names:
        failures.append("Missing Chest_Accessory node")
    if total_tris > MAX_KIT_TRIS:
        failures.append(f"Triangles {total_tris} > {MAX_KIT_TRIS}")
    if glb_bytes > MAX_KIT_BYTES:
        failures.append(f"GLB size {glb_bytes} > {MAX_KIT_BYTES}")
    if nan_verts > 0:
        failures.append(f"NaN vertices: {nan_verts}")
    if non_manifold > 0:
        failures.append(f"Non-manifold edges: {non_manifold}")
    if zero_area > 0:
        failures.append(f"Zero-area faces: {zero_area}")
    if not has_color_0:
        failures.append("Missing baked COLOR_0 vertex colors")
    if sha_out != sha_godot:
        failures.append("Godot copy SHA-256 mismatch")

    return {
        "npc_id": npc_id,
        "status": "PASS" if not failures else "FAIL",
        "meshes": mesh_names,
        "triangles": total_tris,
        "vertices": total_verts,
        "glb_bytes": glb_bytes,
        "glb_kb": round(glb_bytes / 1024.0, 2),
        "sha256": sha_out,
        "godot_copy_byte_identical": sha_out == sha_godot,
        "nan_vertices": nan_verts,
        "non_manifold_edges": non_manifold,
        "zero_area_faces": zero_area,
        "has_color_0": has_color_0,
        "failures": failures,
    }


def render_10_npc_showcase_sheet(out_png: Path, tile_res: int = 384) -> None:
    """Render all 10 named city NPCs composited onto `hero_trainer.glb` in a 5x2 EEVEE contact sheet!"""
    tiles: List[np.ndarray] = []
    tmp_tile = out_png.parent / "._npc_tile.png"

    for npc_id, _label, hair_name, outfit_name, pal, _builder in NPC_KIT_REGISTRY:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        scene = bpy.context.scene
        scene.render.engine = "BLENDER_EEVEE"
        scene.render.resolution_x = tile_res
        scene.render.resolution_y = tile_res
        scene.render.resolution_percentage = 100
        scene.render.film_transparent = False
        scene.render.image_settings.file_format = "PNG"
        vt_items = [i.identifier for i in scene.view_settings.bl_rna.properties["view_transform"].enum_items]
        scene.view_settings.view_transform = "AgX" if "AgX" in vt_items else "Filmic"
        scene.view_settings.exposure = 0.22

        world = bpy.data.worlds.new("NPCWorld")
        scene.world = world
        bg = world.node_tree.nodes.get("Background")
        if bg:
            bg.inputs["Color"].default_value = (*ht.srgb_to_linear((0.36, 0.40, 0.47)), 1.0)
            bg.inputs["Strength"].default_value = 0.95

        for lname, energy, col, pos, rot_deg in (
            ("Key",  4.2, (1.0, 0.95, 0.88), (2.2, -2.5, 3.0), (42, 0, 34)),
            ("Fill", 1.8, (0.86, 0.92, 1.0), (-2.4, -1.8, 2.0), (54, 0, -50)),
            ("Rim",  2.8, (0.98, 0.96, 1.0), (0.4, 2.8, 2.4), (48, 0, 168)),
        ):
            ld = bpy.data.lights.new(lname, type="SUN")
            ld.energy = energy
            ld.color = col
            lo = bpy.data.objects.new(lname, ld)
            lo.location = pos
            lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
            scene.collection.objects.link(lo)

        # Import flagship hero_trainer.glb
        bpy.ops.import_scene.gltf(filepath=str(HERO_GLB_PATH))
        visible_hero = {"Body_Base", "Mesh_Eyes", hair_name, outfit_name}
        for obj in bpy.context.scene.objects:
            if obj.type == "MESH":
                show = obj.name in visible_hero
                obj.hide_viewport = not show
                obj.hide_render = not show

        # Tint hero base materials to match the NPC's exact district colorway!
        mat_color_map = {
            "Mat_Trainer_Jacket_Primary": pal["jacket"],
            "Mat_Trainer_Jacket_Accent": pal["accent"],
            "Mat_Trainer_Pants": pal["pants"],
            "Mat_Trainer_Skin": pal["skin"],
            "Mat_Trainer_Hair": pal["hair"],
        }
        for mat in bpy.data.materials:
            if mat.name in mat_color_map and mat.node_tree:
                lin = ht.srgb_to_linear(mat_color_map[mat.name])
                for node in mat.node_tree.nodes:
                    if node.type == "MIX" and node.data_type == "RGBA":
                        if not node.inputs[6].is_linked:
                            node.inputs[6].default_value = (*lin, 1.0)
                        if not node.inputs[7].is_linked:
                            node.inputs[7].default_value = (*lin, 1.0)
                    elif node.type == "BSDF_PRINCIPLED" and not node.inputs["Base Color"].is_linked:
                        node.inputs["Base Color"].default_value = (*lin, 1.0)

        # Import this NPC's bespoke accessory kit directly in matching rest coordinates!
        kit_glb = OUT_DIR / f"{npc_id}_kit.glb"
        bpy.ops.import_scene.gltf(filepath=str(kit_glb))

        # Camera: 3/4 front for most NPCs; 3/4 rear-side for Minjun (to showcase acoustic guitar case!) & Devon/Marcus
        cam_data = bpy.data.cameras.new("Cam")
        cam_data.type = "PERSP"
        cam_data.lens = 50.0
        cam_obj = bpy.data.objects.new("Cam", cam_data)
        scene.collection.objects.link(cam_obj)
        scene.camera = cam_obj

        if npc_id == "trainer_minjun":
            cpos = Vector((-1.55, 2.20, 1.18))  # 3/4 back-side showcase of iconic diagonal guitar case!
        elif npc_id in ("trainer_devon", "trainer_marcus"):
            cpos = Vector((-1.95, -1.65, 1.14))  # 3/4 side-front showing both headband/front AND pack!
        else:
            cpos = Vector((-1.15, -2.45, 1.14))  # classic 3/4 editorial front
        target = Vector((0.0, 0.0, 0.96))
        cam_obj.location = cpos
        cam_obj.rotation_euler = (target - cpos).normalized().to_track_quat("-Z", "Y").to_euler()

        scene.render.filepath = str(tmp_tile)
        bpy.ops.render.render(write_still=True)

        img = bpy.data.images.load(str(tmp_tile))
        arr = np.empty(tile_res * tile_res * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        bpy.data.images.remove(img)
        tiles.append(arr.reshape((tile_res, tile_res, 4)))

    if tmp_tile.exists():
        tmp_tile.unlink()

    # Compose 5 columns x 2 rows (row top = first 5 NPCs, row bottom = next 5 NPCs)
    cols, rows = 5, 2
    grid = np.zeros((tile_res * rows, tile_res * cols, 4), dtype=np.float32)
    for i, tile in enumerate(tiles):
        r = i // cols
        c = i % cols
        y_row = (rows - 1 - r) * tile_res
        grid[y_row : y_row + tile_res, c * tile_res : (c + 1) * tile_res] = tile

    out_png.parent.mkdir(parents=True, exist_ok=True)
    out_img = bpy.data.images.new("NPCGrid", width=tile_res * cols, height=tile_res * rows, alpha=True)
    out_img.pixels.foreach_set(grid.ravel())
    out_img.filepath_raw = str(out_png)
    out_img.file_format = "PNG"
    out_img.save()
    bpy.data.images.remove(out_img)


def main() -> None:
    t0 = time.perf_counter()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    GODOT_NPC_DIR.mkdir(parents=True, exist_ok=True)

    results: List[Dict] = []
    all_pass = True

    for npc_id, label, hair_mesh, outfit_mesh, _pal, builder_fn in NPC_KIT_REGISTRY:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        head_obj, chest_obj = builder_fn()

        glb_path = OUT_DIR / f"{npc_id}_kit.glb"
        godot_path = GODOT_NPC_DIR / f"{npc_id}_kit.glb"

        bpy.ops.object.select_all(action="DESELECT")
        head_obj.select_set(True)
        chest_obj.select_set(True)
        bpy.context.view_layer.objects.active = chest_obj

        bpy.ops.export_scene.gltf(
            filepath=str(glb_path),
            export_format="GLB",
            use_selection=True,
            export_yup=True,
            export_texcoords=True,
            export_normals=True,
            export_materials="EXPORT",
            export_vertex_color="ACTIVE",
            export_all_vertex_colors=True,
            export_animations=False,
        )
        shutil.copy2(glb_path, godot_path)

        qa = verify_roundtrip_kit_glb(glb_path, godot_path, npc_id)
        qa["label"] = label
        qa["hair_mesh"] = hair_mesh
        qa["outfit_mesh"] = outfit_mesh
        results.append(qa)
        if qa["status"] != "PASS":
            all_pass = False
        print(
            f"[{qa['status']}] {npc_id:15s} ({label:16s}): "
            f"{qa['triangles']:4d} tris, {qa['glb_kb']:6.2f} KB, "
            f"non_man={qa['non_manifold_edges']}, nan={qa['nan_vertices']}, "
            f"sha={qa['sha256'][:12]}..."
        )

    contact_sheet = OUT_DIR / "named_npcs_contact_sheet.png"
    render_10_npc_showcase_sheet(contact_sheet, tile_res=384)

    summary = {
        "status": "PASS" if all_pass else "FAIL",
        "blender_version": bpy.app.version_string,
        "npc_count": len(results),
        "max_kit_tris_budget": MAX_KIT_TRIS,
        "max_kit_bytes_budget": MAX_KIT_BYTES,
        "total_kit_bytes": sum(r["glb_bytes"] for r in results),
        "total_kit_kb": round(sum(r["glb_bytes"] for r in results) / 1024.0, 2),
        "contact_sheet": str(contact_sheet),
        "elapsed_s": round(time.perf_counter() - t0, 3),
        "kits": results,
    }
    report_path = OUT_DIR / "named_npcs_qa_report.json"
    report_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print("=" * 74)
    print(f"NAMED CITY NPCS (10 KITS) BUILD & QA: {summary['status']}")
    print(f"  Total size: {summary['total_kit_kb']} KB across 10 kits")
    print(f"  Contact sheet: {contact_sheet}")
    print(f"  QA Report:     {report_path}")
    print("=" * 74)
    if not all_pass:
        sys.exit(1)


if __name__ == "__main__":
    main()
