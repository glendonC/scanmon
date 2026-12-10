#!/usr/bin/env python3
"""
Scanmon Creature Lab - 6-Gate Automated Archetype QA Validator (Blender 5.2.3 LTS)
================================================================================
Performs a true round-trip re-import of exported canonical `.glb` archetype
templates from scratch and enforces ALL 6 Hard Automated QA Gates:

  Gate 1: Topology, Normals, UV0, Vertex Colors, Tri Budget & Blendshapes
  Gate 2: Canonical Skeleton Landmark Bones, Bone Caps & Skin Weight Integrity
  Gate 3: Ground Contact (±5 mm), Scale, Center of Mass & Collider Alignment
  Gate 4: Extreme-Pose Deformation Stress Test (Depsgraph Live Eval, <=2.5x)
  Gate 5: 4-View Silhouette Readability (Circularity in [0.12, 0.72]) &
          3/4 Hero Eye Visibility (>=85% unoccluded)
  Gate 6: glTF Export Round-Trip, Embedded Animations & Mobile Size Budget (<2 MB)

Writes `validation_report.json` with exact measured metrics and exits non-zero
if ANY gate fails on ANY archetype.

Usage:
  /opt/homebrew/bin/blender --background --python \
      tools/creature-lab/scripts/validate_archetype.py -- \
      --dir tools/creature-lab/outputs \
      --report tools/creature-lab/outputs/validation_report.json
"""

from __future__ import annotations

import argparse
import json
import math
import os
import struct
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import bpy
import bmesh
import numpy as np
from mathutils import Vector


# ---------------------------------------------------------------------------
# Frozen Contract Constants
# ---------------------------------------------------------------------------

SCHEMA_PATH = Path(__file__).resolve().parents[3] / "schemas" / "creature_blueprint.v1.json"

REQUIRED_FACE_SHAPES = ("face_blink", "face_fierce")
REQUIRED_ANIMATIONS = (
    "Idle_Breath",
    "Walk_Cycle",
    "Attack_Strike",
    "Hit_React",
    "Stress_Squat",
)

COMMON_MANDATORY_BONES = (
    "Root",
    "Pelvis",
    "Spine",
    "Chest",
    "Neck",
    "Head",
    "Eye_L",
    "Eye_R",
    "Tail_01",
    "Tail_02",
    "Socket_Head_Crest",
    "Socket_Back_Shell",
    "Socket_Torso_Shell",
    "Socket_Tail_Tip",
)

ARCHETYPE_LIMB_BONES: Dict[str, Tuple[str, ...]] = {
    "biped_hopper": (
        "Leg_L_Upper", "Leg_L_Lower", "Leg_L_Foot",
        "Leg_R_Upper", "Leg_R_Lower", "Leg_R_Foot",
        "Arm_L_Upper", "Arm_L_Lower", "Arm_L_Hand",
        "Arm_R_Upper", "Arm_R_Lower", "Arm_R_Hand",
    ),
    "biped_neutral": (
        "Leg_L_Upper", "Leg_L_Lower", "Leg_L_Foot",
        "Leg_R_Upper", "Leg_R_Lower", "Leg_R_Foot",
        "Arm_L_Upper", "Arm_L_Lower", "Arm_L_Hand",
        "Arm_R_Upper", "Arm_R_Lower", "Arm_R_Hand",
    ),
    "quadruped": (
        "Leg_FL_Upper", "Leg_FL_Lower", "Leg_FL_Foot",
        "Leg_FR_Upper", "Leg_FR_Lower", "Leg_FR_Foot",
        "Leg_BL_Upper", "Leg_BL_Lower", "Leg_BL_Foot",
        "Leg_BR_Upper", "Leg_BR_Lower", "Leg_BR_Foot",
    ),
    "quadruped_damper": (
        "Leg_FL_Upper", "Leg_FL_Lower", "Leg_FL_Foot",
        "Leg_FR_Upper", "Leg_FR_Lower", "Leg_FR_Foot",
        "Leg_BL_Upper", "Leg_BL_Lower", "Leg_BL_Foot",
        "Leg_BR_Upper", "Leg_BR_Lower", "Leg_BR_Foot",
    ),
    "floating_construct": (
        "Wing_L_Upper", "Wing_L_Mid", "Wing_L_Tip",
        "Wing_R_Upper", "Wing_R_Mid", "Wing_R_Tip",
        "Prong_FL_Upper", "Prong_FL_Tip",
        "Prong_FR_Upper", "Prong_FR_Tip",
        "Prong_B_Upper", "Prong_B_Tip",
    ),
}

SOCKET_BONES = ("Socket_Head_Crest", "Socket_Back_Shell", "Socket_Torso_Shell", "Socket_Tail_Tip")


def load_schema_blendshapes() -> Tuple[str, ...]:
    if SCHEMA_PATH.exists():
        schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
        req = schema["properties"]["morphology"]["properties"]["blendshapes"]["required"]
        return tuple(req)
    return (
        "torso_roundness",
        "torso_elongation",
        "limb_length_ratio",
        "head_scale_ratio",
        "crest_prominence",
        "tail_volume",
    )


# ---------------------------------------------------------------------------
# Raw GLB Binary Parser (Direct glTF 2.0 Verification)
# ---------------------------------------------------------------------------

def parse_glb_json(glb_path: Path) -> Dict:
    with glb_path.open("rb") as f:
        header = f.read(12)
        if len(header) < 12:
            raise ValueError("Truncated GLB header")
        magic, version, _length = struct.unpack("<III", header)
        if magic != 0x46546C67 or version != 2:
            raise ValueError(f"Invalid GLB header magic={hex(magic)} version={version}")
        chunk_len, chunk_type = struct.unpack("<II", f.read(8))
        if chunk_type != 0x4E4F534A:
            raise ValueError("First GLB chunk is not JSON")
        return json.loads(f.read(chunk_len).decode("utf-8"))


# ---------------------------------------------------------------------------
# Geometry & Math Helpers (UV Overlaps, Convex Hull, Marching-Squares, Rasterizer)
# ---------------------------------------------------------------------------

def point_in_convex_hull_2d(pt: Tuple[float, float], hull_pts: Sequence[Tuple[float, float]], pad: float = 0.02) -> bool:
    """Test whether 2D point lies inside the padded convex hull (or padded bbox for 2-pad bipeds)."""
    if len(hull_pts) == 0:
        return False
    xs = [p[0] for p in hull_pts]
    ys = [p[1] for p in hull_pts]
    if len(hull_pts) < 3:
        # 2 feet pads form a padded rectangular support footprint
        return (min(xs) - pad <= pt[0] <= max(xs) + pad) and (min(ys) - pad <= pt[1] <= max(ys) + pad)

    # Andrew's monotone chain 2D convex hull
    pts = sorted(set(hull_pts))
    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower = []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    upper = []
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    hull = lower[:-1] + upper[:-1]
    if len(hull) < 3:
        return (min(xs) - pad <= pt[0] <= max(xs) + pad) and (min(ys) - pad <= pt[1] <= max(ys) + pad)

    # Check signed distance to each CCW edge >= -pad
    n = len(hull)
    for i in range(n):
        a = hull[i]
        b = hull[(i + 1) % n]
        ex, ey = b[0] - a[0], b[1] - a[1]
        elen = math.hypot(ex, ey)
        if elen < 1e-9:
            continue
        # Signed distance inward (left of CCW edge)
        sd = (ex * (pt[1] - a[1]) - ey * (pt[0] - a[0])) / elen
        if sd < -pad:
            return False
    return True


def check_uv_overlaps_and_utilization(mesh: bpy.types.Mesh, grid_res: int = 512, shrink: float = 0.96) -> Tuple[float, float, int]:
    """
    Rasterize all UV0 triangles onto a high-res UV occupancy grid and return:
      (uv_utilization_ratio, overlap_pixel_ratio, out_of_bounds_count)
    """
    if not mesh.uv_layers:
        return 0.0, 1.0, len(mesh.loops)

    uv_layer = mesh.uv_layers[0].data
    n_loops = len(mesh.loops)
    uvs = np.empty(n_loops * 2, dtype=np.float64)
    uv_layer.foreach_get("uv", uvs)
    uvs = uvs.reshape((n_loops, 2))

    oob = int(np.sum((uvs < -1e-4) | (uvs > 1.0 + 1e-4) | (~np.isfinite(uvs))))

    mesh.calc_loop_triangles()
    count_grid = np.zeros((grid_res, grid_res), dtype=np.int32)
    total_uv_area = 0.0

    for lt in mesh.loop_triangles:
        p0 = uvs[lt.loops[0]]
        p1 = uvs[lt.loops[1]]
        p2 = uvs[lt.loops[2]]
        area = 0.5 * abs((p1[0] - p0[0]) * (p2[1] - p0[1]) - (p2[0] - p0[0]) * (p1[1] - p0[1]))
        total_uv_area += area

        # Slightly inset triangle toward centroid by 0.25 pixel so shared UV edges don't double-count
        s = grid_res - 1
        x0, y0 = p0[0] * s, p0[1] * s
        x1, y1 = p1[0] * s, p1[1] * s
        x2, y2 = p2[0] * s, p2[1] * s
        cx, cy = (x0 + x1 + x2) / 3.0, (y0 + y1 + y2) / 3.0
        x0, y0 = cx + (x0 - cx) * shrink, cy + (y0 - cy) * shrink
        x1, y1 = cx + (x1 - cx) * shrink, cy + (y1 - cy) * shrink
        x2, y2 = cx + (x2 - cx) * shrink, cy + (y2 - cy) * shrink

        min_x = max(0, int(math.floor(min(x0, x1, x2))))
        max_x = min(grid_res - 1, int(math.ceil(max(x0, x1, x2))))
        min_y = max(0, int(math.floor(min(y0, y1, y2))))
        max_y = min(grid_res - 1, int(math.ceil(max(y0, y1, y2))))
        if min_x > max_x or min_y > max_y:
            continue

        denom = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
        if abs(denom) < 1e-8:
            continue

        xs = np.arange(min_x, max_x + 1, dtype=np.float64)[None, :] + 0.5
        ys = np.arange(min_y, max_y + 1, dtype=np.float64)[:, None] + 0.5
        w0 = ((y1 - y2) * (xs - x2) + (x2 - x1) * (ys - y2)) / denom
        w1 = ((y2 - y0) * (xs - x2) + (x0 - x2) * (ys - y2)) / denom
        w2 = 1.0 - w0 - w1
        inside = (w0 >= 0.0) & (w1 >= 0.0) & (w2 >= 0.0)
        count_grid[min_y : max_y + 1, min_x : max_x + 1] += inside.astype(np.int32)

    covered = int(np.sum(count_grid > 0))
    overlapped = int(np.sum(count_grid > 1))
    overlap_ratio = (overlapped / covered) if covered > 0 else 0.0
    return float(total_uv_area), float(overlap_ratio), oob


def marching_squares_perimeter(mask: np.ndarray) -> float:
    """
    Compute exact Euclidean iso-contour perimeter of a 2D binary mask using
    marching squares at level 0.5. A discrete circle yields C = 4*pi*A/P^2 ≈ 1.00.
    """
    m = np.pad(mask.astype(np.uint8), 1, mode="constant", constant_values=0)
    c00 = m[:-1, :-1]
    c10 = m[:-1, 1:]
    c01 = m[1:, :-1]
    c11 = m[1:, 1:]
    code = c00 | (c10 << 1) | (c11 << 2) | (c01 << 3)

    # Marching-squares segment lengths for each of the 16 cell cases (iso=0.5):
    #   0, 15 -> 0
    #   1, 2, 4, 8, 7, 11, 13, 14 (1 corner) -> diagonal of length sqrt(0.5^2+0.5^2) = sqrt(2)/2
    #   3, 6, 9, 12 (straight edge) -> length 1.0
    #   5, 10 (saddle: two opposite diagonals) -> sqrt(2)
    s_diag = math.sqrt(0.5)
    lut = np.array([
        0.0, s_diag, s_diag, 1.0,
        s_diag, 2.0 * s_diag, 1.0, s_diag,
        s_diag, 1.0, 2.0 * s_diag, s_diag,
        1.0, s_diag, s_diag, 0.0,
    ], dtype=np.float64)
    return float(lut[code].sum())


def rasterize_orthographic_semantic(
    tris_world: np.ndarray,
    tri_sem_ids: np.ndarray,
    cam_pos: np.ndarray,
    target: np.ndarray,
    world_up: np.ndarray,
    ortho_half_extent: float,
    res: int = 512,
    backface_cull_sem_id: Optional[int] = None,
) -> Tuple[np.ndarray, np.ndarray]:
    """
    Exact deterministic orthographic Z-buffer rasterizer in pure NumPy.
    Returns (z_buffer, semantic_id_buffer) of shape (res, res).
    tris_world: (N, 3, 3) float64 world coordinates
    tri_sem_ids: (N,) int32 semantic IDs (1=Body, 2=Eyes)
    """
    fwd = target - cam_pos
    fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, world_up)
    if np.linalg.norm(right) < 1e-6:
        right = np.array([1.0, 0.0, 0.0], dtype=np.float64)
    else:
        right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    up /= np.linalg.norm(up)

    # Transform triangles to camera space: cx = right, cy = up, cz = depth along fwd
    rel = tris_world - cam_pos[None, None, :]
    cx = np.einsum("ijk,k->ij", rel, right)
    cy = np.einsum("ijk,k->ij", rel, up)
    cz = np.einsum("ijk,k->ij", rel, fwd)

    # Map camera-space [-ortho_half_extent, +ortho_half_extent] -> [0, res-1]
    scale = (res - 1) / (2.0 * ortho_half_extent)
    px = (cx + ortho_half_extent) * scale
    py = (ortho_half_extent - cy) * scale  # image top = +up

    zbuf = np.full((res, res), np.inf, dtype=np.float64)
    sbuf = np.zeros((res, res), dtype=np.int32)

    # Precompute 2D signed area for backface culling & barycentrics
    x0, x1, x2 = px[:, 0], px[:, 1], px[:, 2]
    y0, y1, y2 = py[:, 0], py[:, 1], py[:, 2]
    z0, z1, z2 = cz[:, 0], cz[:, 1], cz[:, 2]

    # Note: because py is flipped (top=0), CCW triangles facing camera have negative 2D cross in (px, py)
    # Check 3D normal dot (-fwd) > 0 for true front-facing test!
    e1 = tris_world[:, 1] - tris_world[:, 0]
    e2 = tris_world[:, 2] - tris_world[:, 0]
    normals = np.cross(e1, e2)
    facing = np.einsum("ij,j->i", normals, -fwd)

    denom = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
    min_xs = np.maximum(0, np.floor(np.minimum(np.minimum(x0, x1), x2)).astype(np.int32))
    max_xs = np.minimum(res - 1, np.ceil(np.maximum(np.maximum(x0, x1), x2)).astype(np.int32))
    min_ys = np.maximum(0, np.floor(np.minimum(np.minimum(y0, y1), y2)).astype(np.int32))
    max_ys = np.minimum(res - 1, np.ceil(np.maximum(np.maximum(y0, y1), y2)).astype(np.int32))

    valid = (np.abs(denom) > 1e-8) & (min_xs <= max_xs) & (min_ys <= max_ys)
    if backface_cull_sem_id is not None:
        valid &= ~((tri_sem_ids == backface_cull_sem_id) & (facing <= 0.0))

    idxs = np.nonzero(valid)[0]
    for i in idxs:
        d = denom[i]
        ix0, ix1 = min_xs[i], max_xs[i]
        iy0, iy1 = min_ys[i], max_ys[i]
        xs = np.arange(ix0, ix1 + 1, dtype=np.float64)[None, :] + 0.5
        ys = np.arange(iy0, iy1 + 1, dtype=np.float64)[:, None] + 0.5

        w0 = ((y1[i] - y2[i]) * (xs - x2[i]) + (x2[i] - x1[i]) * (ys - y2[i])) / d
        w1 = ((y2[i] - y0[i]) * (xs - x2[i]) + (x0[i] - x2[i]) * (ys - y2[i])) / d
        w2 = 1.0 - w0 - w1

        inside = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6)
        if not np.any(inside):
            continue

        z_interp = w0 * z0[i] + w1 * z1[i] + w2 * z2[i]
        sub_z = zbuf[iy0 : iy1 + 1, ix0 : ix1 + 1]
        closer = inside & (z_interp < sub_z)
        if np.any(closer):
            sub_z[closer] = z_interp[closer]
            sbuf[iy0 : iy1 + 1, ix0 : ix1 + 1][closer] = tri_sem_ids[i]

    return zbuf, sbuf


# ---------------------------------------------------------------------------
# Extract Evaluated Mesh World-Space Geometry
# ---------------------------------------------------------------------------

def get_world_verts_and_edges(obj: bpy.types.Object, depsgraph) -> Tuple[np.ndarray, np.ndarray]:
    eval_obj = obj.evaluated_get(depsgraph)
    tmp_mesh = eval_obj.to_mesh()
    n_verts = len(tmp_mesh.vertices)
    coords = np.empty(n_verts * 3, dtype=np.float64)
    tmp_mesh.vertices.foreach_get("co", coords)
    coords = coords.reshape((n_verts, 3))
    # Apply world matrix
    mat = np.array(eval_obj.matrix_world, dtype=np.float64)
    ones = np.ones((n_verts, 1), dtype=np.float64)
    world_pts = (np.hstack([coords, ones]) @ mat.T)[:, :3]

    n_edges = len(tmp_mesh.edges)
    edges = np.empty(n_edges * 2, dtype=np.int32)
    tmp_mesh.edges.foreach_get("vertices", edges)
    edges = edges.reshape((n_edges, 2))
    eval_obj.to_mesh_clear()
    return world_pts, edges


def get_world_triangles(obj: bpy.types.Object, depsgraph) -> np.ndarray:
    eval_obj = obj.evaluated_get(depsgraph)
    tmp_mesh = eval_obj.to_mesh()
    tmp_mesh.calc_loop_triangles()
    n_verts = len(tmp_mesh.vertices)
    coords = np.empty(n_verts * 3, dtype=np.float64)
    tmp_mesh.vertices.foreach_get("co", coords)
    coords = coords.reshape((n_verts, 3))
    mat = np.array(eval_obj.matrix_world, dtype=np.float64)
    ones = np.ones((n_verts, 1), dtype=np.float64)
    world_pts = (np.hstack([coords, ones]) @ mat.T)[:, :3]

    n_tris = len(tmp_mesh.loop_triangles)
    tri_vids = np.empty(n_tris * 3, dtype=np.int32)
    tmp_mesh.loop_triangles.foreach_get("vertices", tri_vids)
    tri_vids = tri_vids.reshape((n_tris, 3))
    eval_obj.to_mesh_clear()
    return world_pts[tri_vids]


def compute_signed_volume(tris: np.ndarray) -> float:
    """Compute closed mesh signed volume (positive => consistent outward normals)."""
    v0 = tris[:, 0]
    v1 = tris[:, 1]
    v2 = tris[:, 2]
    return float(np.sum(np.einsum("ij,ij->i", v0, np.cross(v1, v2))) / 6.0)


# ---------------------------------------------------------------------------
# Full 6-Gate Validator for One Archetype Template
# ---------------------------------------------------------------------------

def validate_single_archetype(
    archetype: str,
    glb_path: Path,
    colliders_doc: Optional[Dict],
    schema_blendshapes: Tuple[str, ...],
) -> Dict:
    t0 = time.perf_counter()
    failures: List[str] = []
    warnings: List[str] = []

    # 1. Inspect raw GLB binary + size
    glb_bytes = glb_path.stat().st_size
    gltf_json = parse_glb_json(glb_path)
    gltf_anim_names = [a.get("name", "") for a in gltf_json.get("animations", [])]

    # 2. Clean factory reset & TRUE round-trip import of .glb (at canonical 30 fps)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30
    import_errors: List[str] = []
    try:
        bpy.ops.import_scene.gltf(filepath=str(glb_path))
    except Exception as exc:
        import_errors.append(str(exc))

    # Filter strictly to scene-linked creature objects (excludes unlinked glTF bone custom-shape Icosphere!)
    scene_objs = list(bpy.context.scene.objects)
    arm_objs = [o for o in scene_objs if o.type == "ARMATURE"]
    mesh_objs = [o for o in scene_objs if o.type == "MESH"]

    if len(arm_objs) != 1:
        failures.append(f"Expected exactly 1 scene Armature, found {len(arm_objs)}")
        return {"archetype": archetype, "passed": False, "failures": failures}

    arm_obj = arm_objs[0]
    body_obj = next((o for o in mesh_objs if o.name.lower().startswith("body")), None)
    eyes_obj = next((o for o in mesh_objs if o.name.lower().startswith("eye")), None)
    if body_obj is None:
        failures.append("Missing re-imported Body mesh object")
        return {"archetype": archetype, "passed": False, "failures": failures}
    if eyes_obj is None:
        failures.append("Missing re-imported Eyes mesh object")
        return {"archetype": archetype, "passed": False, "failures": failures}

    creature_meshes = [body_obj, eyes_obj]

    # Reset animation state to clean rest pose for Gates 1-3 & 5
    # IMPORTANT: preserve native QUATERNION rotation_mode from glTF import!
    if arm_obj.animation_data:
        arm_obj.animation_data.use_nla = False
        arm_obj.animation_data.action = None
    for pb in arm_obj.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.rotation_euler = (0, 0, 0)
        pb.scale = (1, 1, 1)
    for m in creature_meshes:
        if m.data.shape_keys:
            for kb in m.data.shape_keys.key_blocks:
                kb.value = 0.0
    bpy.context.view_layer.update()

    # =========================================================================
    # GATE 1: Topology, Normals, UV0, Vertex Colors, Tri Budget & Blendshapes
    # =========================================================================
    g1_failures: List[str] = []
    topo_stats = {}
    total_tris = 0

    for obj in creature_meshes:
        mesh = obj.data
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bm.edges.ensure_lookup_table()
        bm.verts.ensure_lookup_table()
        bm.faces.ensure_lookup_table()

        raw_uv_seam_splits = sum(1 for e in bm.edges if e.is_boundary)
        degenerate_faces = sum(1 for f in bm.faces if f.calc_area() <= 1e-8)

        # Weld coincident glTF UV-seam vertex duplicates (dist=1e-5 m) to verify
        # true 3D topological watertight manifoldness (real holes/T-junctions still fail!)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bm.edges.ensure_lookup_table()
        bm.verts.ensure_lookup_table()
        non_manifold_edges = sum(1 for e in bm.edges if not e.is_manifold)
        boundary_edges = sum(1 for e in bm.edges if e.is_boundary)
        non_manifold_verts = sum(1 for v in bm.verts if not v.is_manifold)
        bm.free()

        mesh.calc_loop_triangles()
        tri_count = len(mesh.loop_triangles)
        total_tris += tri_count

        depsgraph = bpy.context.evaluated_depsgraph_get()
        tris = get_world_triangles(obj, depsgraph)
        signed_vol = compute_signed_volume(tris)

        uv_area, uv_overlap, uv_oob = check_uv_overlaps_and_utilization(mesh, grid_res=512, shrink=0.96)

        # Vertex color attribute check (4-channel RGBA: R=curvature, G=AO, B=accent, A=selective specular)
        has_vcol = len(mesh.color_attributes) > 0
        vcol_stats = {"present": has_vcol, "names": [c.name for c in mesh.color_attributes]}
        if has_vcol:
            ca = mesh.color_attributes[0]
            n_col = len(ca.data)
            carr = np.empty(n_col * 4, dtype=np.float32)
            ca.data.foreach_get("color", carr)
            carr = carr.reshape((n_col, 4))
            vcol_stats.update({
                "r_range": [round(float(carr[:, 0].min()), 4), round(float(carr[:, 0].max()), 4)],
                "g_range": [round(float(carr[:, 1].min()), 4), round(float(carr[:, 1].max()), 4)],
                "b_range": [round(float(carr[:, 2].min()), 4), round(float(carr[:, 2].max()), 4)],
                "a_range": [round(float(carr[:, 3].min()), 4), round(float(carr[:, 3].max()), 4)],
                "r_std": round(float(carr[:, 0].std()), 4),
                "g_std": round(float(carr[:, 1].std()), 4),
                "b_std": round(float(carr[:, 2].std()), 4),
                "a_std": round(float(carr[:, 3].std()), 4),
                "a_min": round(float(carr[:, 3].min()), 4),
            })

        sk_names = [kb.name for kb in mesh.shape_keys.key_blocks] if mesh.shape_keys else []
        required_sks = list(schema_blendshapes) + list(REQUIRED_FACE_SHAPES)
        missing_sks = [k for k in required_sks if k not in sk_names]

        # Verify each blendshape actually deforms geometry (Body must deform on all 8!)
        sk_max_disps = {}
        if mesh.shape_keys and "Basis" in mesh.shape_keys.key_blocks:
            basis = mesh.shape_keys.key_blocks["Basis"]
            b_arr = np.empty(len(basis.data) * 3, dtype=np.float64)
            basis.data.foreach_get("co", b_arr)
            b_arr = b_arr.reshape((-1, 3))
            for k in required_sks:
                if k in mesh.shape_keys.key_blocks:
                    kb = mesh.shape_keys.key_blocks[k]
                    k_arr = np.empty(len(kb.data) * 3, dtype=np.float64)
                    kb.data.foreach_get("co", k_arr)
                    k_arr = k_arr.reshape((-1, 3))
                    sk_max_disps[k] = round(float(np.linalg.norm(k_arr - b_arr, axis=1).max()), 5)

        topo_stats[obj.name] = {
            "tris": tri_count,
            "verts": len(mesh.vertices),
            "non_manifold_edges": non_manifold_edges,
            "boundary_edges": boundary_edges,
            "non_manifold_verts": non_manifold_verts,
            "raw_gltf_uv_seam_edges": raw_uv_seam_splits,
            "degenerate_faces": degenerate_faces,
            "signed_volume_m3": round(signed_vol, 6),
            "uv_total_area": round(uv_area, 4),
            "uv_overlap_ratio": round(uv_overlap, 5),
            "uv_oob_count": uv_oob,
            "vertex_color": vcol_stats,
            "shape_keys_present": [k for k in sk_names if k != "Basis"],
            "shape_key_max_disp_m": sk_max_disps,
        }

        if non_manifold_edges > 0 or non_manifold_verts > 0 or boundary_edges > 0:
            g1_failures.append(
                f"{obj.name}: non-manifold (edges={non_manifold_edges}, boundary={boundary_edges}, verts={non_manifold_verts})"
            )
        if degenerate_faces > 0:
            g1_failures.append(f"{obj.name}: {degenerate_faces} degenerate faces")
        if signed_vol <= 0.0:
            g1_failures.append(f"{obj.name}: inverted/non-positive signed volume ({signed_vol:.6f})")
        if uv_oob > 0:
            g1_failures.append(f"{obj.name}: {uv_oob} UV0 coordinates outside [0, 1]")
        if uv_overlap > 0.01:
            g1_failures.append(f"{obj.name}: UV0 overlap ratio {uv_overlap:.4f} exceeds 0.01")
        if not has_vcol:
            g1_failures.append(f"{obj.name}: missing vertex color attribute")
        elif obj is body_obj:
            if (
                vcol_stats["r_std"] < 0.02
                or vcol_stats["g_std"] < 0.02
                or vcol_stats["b_std"] < 0.02
                or vcol_stats["a_std"] < 0.02
            ):
                g1_failures.append(f"{obj.name}: vertex color channels lack curvature/AO/accent/specular variation ({vcol_stats})")
        if missing_sks:
            g1_failures.append(f"{obj.name}: missing required shape keys {missing_sks}")
        if obj is body_obj:
            zero_sks = [k for k, d in sk_max_disps.items() if d < 1e-3]
            if zero_sks:
                g1_failures.append(f"{obj.name}: zero-displacement shape keys {zero_sks}")

    if not (2500 <= total_tris <= 14000):
        g1_failures.append(f"Total tri count {total_tris} outside [2500, 14000] budget")
    elif total_tris > 12000:
        warnings.append(f"Total tri count {total_tris} near 14k budget cap")

    gate1 = {
        "passed": len(g1_failures) == 0,
        "total_tris": total_tris,
        "meshes": topo_stats,
        "failures": g1_failures,
    }
    failures.extend([f"[Gate 1] {m}" for m in g1_failures])

    # =========================================================================
    # GATE 2: Canonical Skeleton & Skin Weights
    # =========================================================================
    g2_failures: List[str] = []
    bone_names = [b.name for b in arm_obj.data.bones]
    bone_set = set(bone_names)
    mandatory = list(COMMON_MANDATORY_BONES) + list(ARCHETYPE_LIMB_BONES.get(archetype, ()))
    missing_bones = [b for b in mandatory if b not in bone_set]
    if missing_bones:
        g2_failures.append(f"Missing mandatory bones: {missing_bones}")

    total_bones = len(bone_names)
    socket_present = [b for b in SOCKET_BONES if b in bone_set]
    deform_bones = [b for b in bone_names if b not in SOCKET_BONES]
    if total_bones > 64:
        g2_failures.append(f"Total bones {total_bones} exceeds cap 64")
    if len(deform_bones) > 32:
        g2_failures.append(f"Deform bone count {len(deform_bones)} exceeds target <=32")

    # Verify skin weights across every vertex of every creature mesh
    max_influences_seen = 0
    unweighted_verts = 0
    over4_verts = 0
    max_weight_err = 0.0
    socket_weighted_verts = 0

    for obj in creature_meshes:
        vg_names = [vg.name for vg in obj.vertex_groups]
        for v in obj.data.vertices:
            non_zero = [(vg_names[g.group], g.weight) for g in v.groups if g.weight > 1e-6]
            n_inf = len(non_zero)
            if n_inf == 0:
                unweighted_verts += 1
            if n_inf > 4:
                over4_verts += 1
            if n_inf > max_influences_seen:
                max_influences_seen = n_inf
            w_sum = sum(w for _, w in non_zero)
            err = abs(w_sum - 1.0)
            if err > max_weight_err:
                max_weight_err = err
            for bname, _w in non_zero:
                if bname in SOCKET_BONES:
                    socket_weighted_verts += 1

    if unweighted_verts > 0:
        g2_failures.append(f"Found {unweighted_verts} unweighted/orphaned vertices")
    if over4_verts > 0:
        g2_failures.append(f"Found {over4_verts} vertices with >4 bone influences (max={max_influences_seen})")
    if max_weight_err > 1e-4:
        g2_failures.append(f"Max weight normalization error {max_weight_err:.6e} > 1e-4")
    if socket_weighted_verts > 0:
        g2_failures.append(f"Non-deforming socket bones carry {socket_weighted_verts} vertex weights")

    gate2 = {
        "passed": len(g2_failures) == 0,
        "total_bones": total_bones,
        "deform_bones": len(deform_bones),
        "socket_bones": socket_present,
        "max_influences_per_vertex": max_influences_seen,
        "unweighted_vertices": unweighted_verts,
        "max_weight_sum_error": float(f"{max_weight_err:.2e}"),
        "failures": g2_failures,
    }
    failures.extend([f"[Gate 2] {m}" for m in g2_failures])

    # =========================================================================
    # GATE 3: Ground Contact, Scale, Center of Mass & Collider Alignment
    # =========================================================================
    g3_failures: List[str] = []
    depsgraph = bpy.context.evaluated_depsgraph_get()
    all_pts_bl = np.vstack([get_world_verts_and_edges(o, depsgraph)[0] for o in creature_meshes])

    # Convert Blender world (X, Y, Z) -> glTF canonical (X, Y_up=Z, Z_fwd=-Y)
    all_pts_gltf = np.column_stack([all_pts_bl[:, 0], all_pts_bl[:, 2], -all_pts_bl[:, 1]])
    bmin_g = all_pts_gltf.min(axis=0)
    bmax_g = all_pts_gltf.max(axis=0)
    height_m = float(bmax_g[1] - bmin_g[1])
    min_y_m = float(bmin_g[1])
    com_g = all_pts_gltf.mean(axis=0)

    # Also cross-check glTF binary POSITION accessor min/max directly!
    raw_min_y = min(
        gltf_json["accessors"][prim["attributes"]["POSITION"]]["min"][1]
        for m in gltf_json.get("meshes", [])
        for prim in m["primitives"]
    )
    if abs(min_y_m) > 0.005:
        g3_failures.append(f"Rest-pose lowest vertex y={min_y_m*1000:.2f} mm outside [-5, +5] mm")
    if abs(raw_min_y) > 0.005:
        g3_failures.append(f"Raw GLB POSITION accessor min y={raw_min_y*1000:.2f} mm outside [-5, +5] mm")
    if not (0.4 <= height_m <= 2.4):
        g3_failures.append(f"Normalized height {height_m:.3f} m outside [0.4, 2.4] m")

    # Root transform identity check
    root_loc_err = float(arm_obj.location.length)
    if root_loc_err > 1e-4:
        g3_failures.append(f"Armature root not at origin (offset={root_loc_err:.5f} m)")

    # Ground contact footprint from actual rest-pose foot vertices (y <= 0.03 m)
    ground_verts = all_pts_gltf[all_pts_gltf[:, 1] <= 0.03]
    ground_xz = [(float(p[0]), float(p[2])) for p in ground_verts]
    com_in_mesh_footprint = point_in_convex_hull_2d((float(com_g[0]), float(com_g[2])), ground_xz, pad=0.015)
    if not com_in_mesh_footprint:
        g3_failures.append(
            f"CoM (x={com_g[0]:.3f}, z={com_g[2]:.3f}) falls outside mesh ground support polygon"
        )

    # Validate colliders.json entry
    collider_ok = False
    com_in_pad_footprint = False
    cap_height_err_pct = None
    if colliders_doc is None or archetype not in colliders_doc.get("archetypes", {}):
        g3_failures.append(f"Missing colliders.json entry for '{archetype}'")
    else:
        col = colliders_doc["archetypes"][archetype]
        cap = col["root_capsule"]
        cap_height_err_pct = abs(cap["height_m"] - height_m) / max(height_m, 1e-6) * 100.0
        if cap_height_err_pct > 5.0:
            g3_failures.append(f"Root capsule height error {cap_height_err_pct:.2f}% > 5%")
        if abs(cap["bottom_y_m"]) > 0.005:
            g3_failures.append(f"Root capsule bottom_y={cap['bottom_y_m']*1000:.2f} mm outside ±5 mm")
        pad_pts = [(p["position_m"][0], p["position_m"][2]) for p in col["ground_contact_pads"]]
        pad_rad = max((p["radius_m"] for p in col["ground_contact_pads"]), default=0.06)
        com_in_pad_footprint = point_in_convex_hull_2d((float(com_g[0]), float(com_g[2])), pad_pts, pad=pad_rad)
        if not com_in_pad_footprint:
            g3_failures.append("CoM falls outside colliders.json ground_contact_pads hull")
        for hb in col.get("hurtboxes", []):
            if hb["bone"] not in bone_set:
                g3_failures.append(f"Hurtbox '{hb['name']}' references missing bone '{hb['bone']}'")
        collider_ok = len(g3_failures) == 0

    gate3 = {
        "passed": len(g3_failures) == 0,
        "min_y_mm": round(min_y_m * 1000.0, 3),
        "raw_glb_min_y_mm": round(raw_min_y * 1000.0, 3),
        "height_m": round(height_m, 4),
        "bounds_gltf_m": {
            "min": [round(float(x), 4) for x in bmin_g],
            "max": [round(float(x), 4) for x in bmax_g],
        },
        "com_gltf_m": [round(float(x), 4) for x in com_g],
        "com_inside_support_footprint": com_in_mesh_footprint and com_in_pad_footprint,
        "capsule_height_err_pct": round(cap_height_err_pct, 3) if cap_height_err_pct is not None else None,
        "collider_aligned": collider_ok,
        "failures": g3_failures,
    }
    failures.extend([f"[Gate 3] {m}" for m in g3_failures])

    # =========================================================================
    # GATE 4: Extreme-Pose Deformation Stress Test (Evaluated Depsgraph)
    # =========================================================================
    g4_failures: List[str] = []

    # Record rest-pose vertices & edge lengths for Body & Eyes
    rest_edge_lens: Dict[str, Tuple[np.ndarray, np.ndarray, np.ndarray]] = {}
    for obj in creature_meshes:
        pts0, edges0 = get_world_verts_and_edges(obj, depsgraph)
        lens0 = np.linalg.norm(pts0[edges0[:, 0]] - pts0[edges0[:, 1]], axis=1)
        rest_edge_lens[obj.name] = (pts0, edges0, lens0)

    # Map re-imported actions by exact name
    actions_by_name = {a.name: a for a in bpy.data.actions}

    # Stress matrix: (label, action_name_or_None, frame_frac, blendshape_overrides)
    all_sk_names = list(schema_blendshapes) + list(REQUIRED_FACE_SHAPES)
    zeros_sk = {k: 0.0 for k in all_sk_names}
    ones_sk = {k: 1.0 for k in all_sk_names}

    stress_cases = [
        ("Rest_AllZero", None, 0.0, zeros_sk),
        ("Rest_AllOne", None, 0.0, ones_sk),
        ("Rest_PlumpTallBigHead", None, 0.0, {
            "torso_roundness": 1.0, "torso_elongation": 1.0, "limb_length_ratio": 1.0,
            "head_scale_ratio": 1.0, "crest_prominence": 1.0, "tail_volume": 1.0,
            "face_blink": 0.0, "face_fierce": 1.0,
        }),
        ("Rest_PlumpBlink", None, 0.0, {
            "torso_roundness": 1.0, "torso_elongation": 0.0, "limb_length_ratio": 0.0,
            "head_scale_ratio": 1.0, "crest_prominence": 1.0, "tail_volume": 1.0,
            "face_blink": 1.0, "face_fierce": 0.0,
        }),
        ("Stress_Squat_Peak_ZeroSK", "Stress_Squat", 0.50, zeros_sk),
        ("Stress_Squat_Peak_MaxSK", "Stress_Squat", 0.50, ones_sk),
        ("Attack_Strike_Windup_Fierce", "Attack_Strike", 0.28, {
            "torso_roundness": 1.0, "torso_elongation": 1.0, "limb_length_ratio": 1.0,
            "head_scale_ratio": 1.0, "crest_prominence": 1.0, "tail_volume": 1.0,
            "face_blink": 0.0, "face_fierce": 1.0,
        }),
        ("Attack_Strike_Impact_ZeroSK", "Attack_Strike", 0.52, zeros_sk),
        ("Attack_Strike_Impact_MaxSK", "Attack_Strike", 0.52, ones_sk),
        ("Walk_Cycle_Stride_MaxSK", "Walk_Cycle", 0.25, {
            "torso_roundness": 0.0, "torso_elongation": 1.0, "limb_length_ratio": 1.0,
            "head_scale_ratio": 0.0, "crest_prominence": 1.0, "tail_volume": 1.0,
            "face_blink": 0.0, "face_fierce": 0.0,
        }),
        ("Hit_React_Peak_MaxSK", "Hit_React", 0.26, ones_sk),
    ]

    overall_max_stretch = 0.0
    worst_case_label = ""
    nan_vert_count = 0
    inverted_volume_cases: List[str] = []
    case_results = {}
    case_max_disp_m = {}

    if arm_obj.animation_data is None:
        arm_obj.animation_data_create()

    for label, act_name, frame_frac, sk_vals in stress_cases:
        # Reset pose preserving native QUATERNION rotation_mode from glTF import!
        arm_obj.animation_data.use_nla = False
        for pb in arm_obj.pose.bones:
            pb.location = (0, 0, 0)
            pb.rotation_quaternion = (1, 0, 0, 0)
            pb.rotation_euler = (0, 0, 0)
            pb.scale = (1, 1, 1)

        if act_name is not None:
            act = actions_by_name.get(act_name)
            if act is None:
                g4_failures.append(f"Stress test action '{act_name}' not found on re-import")
                continue
            arm_obj.animation_data.action = act
            if hasattr(act, "slots") and len(act.slots) > 0:
                arm_obj.animation_data.action_slot = act.slots[0]
            f0, f1 = float(act.frame_range[0]), float(act.frame_range[1])
            target_frame = f0 + frame_frac * (f1 - f0)
            bpy.context.scene.frame_set(int(round(target_frame)))
        else:
            arm_obj.animation_data.action = None
            bpy.context.scene.frame_set(1)

        # Apply shape key combination on all meshes
        for obj in creature_meshes:
            if obj.data.shape_keys:
                for kname, kval in sk_vals.items():
                    if kname in obj.data.shape_keys.key_blocks:
                        obj.data.shape_keys.key_blocks[kname].value = kval

        bpy.context.view_layer.update()
        dg = bpy.context.evaluated_depsgraph_get()

        case_max_stretch = 0.0
        case_disp = 0.0
        for obj in creature_meshes:
            pts_d, edges_d = get_world_verts_and_edges(obj, dg)
            if not np.all(np.isfinite(pts_d)):
                nan_vert_count += int(np.sum(~np.all(np.isfinite(pts_d), axis=1)))
            pts0, _e0, lens0 = rest_edge_lens[obj.name]
            disp = float(np.linalg.norm(pts_d - pts0, axis=1).max())
            if disp > case_disp:
                case_disp = disp
            lens_d = np.linalg.norm(pts_d[edges_d[:, 0]] - pts_d[edges_d[:, 1]], axis=1)
            ratios = lens_d / np.maximum(lens0, 1e-6)
            m_stretch = float(ratios.max())
            if m_stretch > case_max_stretch:
                case_max_stretch = m_stretch

            if obj is body_obj:
                tris_d = get_world_triangles(obj, dg)
                vol_d = compute_signed_volume(tris_d)
                if vol_d <= 0.0:
                    inverted_volume_cases.append(label)

        case_results[label] = round(case_max_stretch, 4)
        case_max_disp_m[label] = round(case_disp, 4)
        if case_max_stretch > overall_max_stretch:
            overall_max_stretch = case_max_stretch
            worst_case_label = label

        # Guard against dead/non-evaluating skeletal stress clips
        if label in ("Stress_Squat_Peak_ZeroSK", "Attack_Strike_Impact_ZeroSK") and case_disp < 0.05:
            g4_failures.append(f"{label} did not meaningfully deform skeleton (max disp={case_disp:.4f} m < 0.05 m)")

    if nan_vert_count > 0:
        g4_failures.append(f"Detected {nan_vert_count} NaN/Inf deformed vertices")
    if inverted_volume_cases:
        g4_failures.append(f"Inverted/collapsed mesh volume in cases: {inverted_volume_cases}")
    if overall_max_stretch > 2.5:
        g4_failures.append(
            f"Max edge stretch ratio {overall_max_stretch:.3f}x in '{worst_case_label}' exceeds 2.5x cap"
        )

    # Restore pristine rest pose & zero shape keys for Gate 5
    arm_obj.animation_data.action = None
    for pb in arm_obj.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.rotation_euler = (0, 0, 0)
        pb.scale = (1, 1, 1)
    for obj in creature_meshes:
        if obj.data.shape_keys:
            for kb in obj.data.shape_keys.key_blocks:
                kb.value = 0.0
    bpy.context.scene.frame_set(1)
    bpy.context.view_layer.update()

    gate4 = {
        "passed": len(g4_failures) == 0,
        "max_edge_stretch_ratio": round(overall_max_stretch, 4),
        "worst_case": worst_case_label,
        "nan_vertices": nan_vert_count,
        "inverted_volume_cases": inverted_volume_cases,
        "per_case_max_stretch": case_results,
        "per_case_max_vert_disp_m": case_max_disp_m,
        "failures": g4_failures,
    }
    failures.extend([f"[Gate 4] {m}" for m in g4_failures])

    # =========================================================================
    # GATE 5: 4-View Silhouette Readability & 3/4 Hero Eye Visibility
    # =========================================================================
    g5_failures: List[str] = []
    dg = bpy.context.evaluated_depsgraph_get()
    body_tris_bl = get_world_triangles(body_obj, dg)
    eyes_tris_bl = get_world_triangles(eyes_obj, dg)

    # Convert triangles to canonical glTF space (+Y up, +Z forward, +X left)
    def bl_tris_to_gltf(t: np.ndarray) -> np.ndarray:
        out = np.empty_like(t)
        out[..., 0] = t[..., 0]
        out[..., 1] = t[..., 2]
        out[..., 2] = -t[..., 1]
        return out

    body_tris_g = bl_tris_to_gltf(body_tris_bl)
    eyes_tris_g = bl_tris_to_gltf(eyes_tris_bl)
    all_tris_g = np.concatenate([body_tris_g, eyes_tris_g], axis=0)
    sem_ids = np.concatenate([
        np.ones(len(body_tris_g), dtype=np.int32),
        np.full(len(eyes_tris_g), 2, dtype=np.int32),
    ])

    verts_flat = all_tris_g.reshape((-1, 3))
    center_g = 0.5 * (verts_flat.min(axis=0) + verts_flat.max(axis=0))
    radius_g = float(np.linalg.norm(verts_flat - center_g[None, :], axis=1).max())
    ortho_half = radius_g * 1.18
    cam_dist = radius_g * 3.0

    # Canonical 4 views in glTF (+Y up, +Z forward, +X left):
    az = math.radians(32.0)
    el = math.radians(12.0)
    hero_dir = np.array([math.sin(az) * math.cos(el), math.sin(el), math.cos(az) * math.cos(el)], dtype=np.float64)
    views = [
        ("Front", np.array([0.0, 0.0, 1.0]), np.array([0.0, 1.0, 0.0])),
        ("Side", np.array([1.0, 0.0, 0.0]), np.array([0.0, 1.0, 0.0])),
        ("Hero_3_4", hero_dir, np.array([0.0, 1.0, 0.0])),
        ("Top", np.array([0.0, 1.0, 0.0]), np.array([0.0, 0.0, -1.0])),
    ]

    view_metrics = {}
    eye_visibility_pct = 0.0

    for vname, vdir, vup in views:
        cam_pos = center_g + (vdir / np.linalg.norm(vdir)) * cam_dist
        _zb, sbuf = rasterize_orthographic_semantic(
            all_tris_g, sem_ids, cam_pos, center_g, vup, ortho_half, res=512
        )
        mask = sbuf > 0
        area = float(np.sum(mask))
        perim = marching_squares_perimeter(mask)
        circ = (4.0 * math.pi * area / (perim * perim)) if perim > 1e-6 else 0.0

        ys, xs = np.nonzero(mask)
        aspect = float((ys.max() - ys.min() + 1) / max(1, xs.max() - xs.min() + 1)) if len(xs) > 0 else 0.0

        view_metrics[vname] = {
            "area_px": int(area),
            "perimeter_px": round(perim, 2),
            "circularity": round(circ, 4),
            "aspect_h_over_w": round(aspect, 3),
        }

        if not (0.12 <= circ <= 0.72):
            g5_failures.append(f"{vname}: silhouette circularity {circ:.4f} outside [0.12, 0.72]")
        if not (0.25 <= aspect <= 4.0):
            g5_failures.append(f"{vname}: aspect ratio {aspect:.3f} outside [0.25, 4.0]")

        if vname == "Hero_3_4":
            # Measure true unoccluded front-facing eye pixel area vs actually visible eye pixels!
            # Backface-cull rear hemisphere of eyes so we measure the true camera-facing eye surface.
            _zb_eyes, sbuf_eyes_only = rasterize_orthographic_semantic(
                eyes_tris_g,
                np.full(len(eyes_tris_g), 2, dtype=np.int32),
                cam_pos, center_g, vup, ortho_half, res=512,
                backface_cull_sem_id=2,
            )
            _zb_comb, sbuf_comb = rasterize_orthographic_semantic(
                all_tris_g, sem_ids, cam_pos, center_g, vup, ortho_half, res=512,
                backface_cull_sem_id=2,
            )
            unoccluded_eye_px = int(np.sum(sbuf_eyes_only == 2))
            visible_eye_px = int(np.sum(sbuf_comb == 2))
            eye_visibility_pct = (100.0 * visible_eye_px / unoccluded_eye_px) if unoccluded_eye_px > 0 else 0.0
            view_metrics[vname]["unoccluded_eye_px"] = unoccluded_eye_px
            view_metrics[vname]["visible_eye_px"] = visible_eye_px
            view_metrics[vname]["eye_visibility_pct"] = round(eye_visibility_pct, 2)
            if eye_visibility_pct < 85.0:
                g5_failures.append(
                    f"Hero_3_4 eye visibility {eye_visibility_pct:.2f}% < 85.0% "
                    f"({visible_eye_px}/{unoccluded_eye_px} px)"
                )

    gate5 = {
        "passed": len(g5_failures) == 0,
        "resolution": "512x512",
        "views": view_metrics,
        "hero_3_4_eye_visibility_pct": round(eye_visibility_pct, 2),
        "failures": g5_failures,
    }
    failures.extend([f"[Gate 5] {m}" for m in g5_failures])

    # =========================================================================
    # GATE 6: Export Round-Trip, Embedded Animations & Asset Size Budget
    # =========================================================================
    g6_failures: List[str] = []
    reimported_anim_names = sorted(actions_by_name.keys())
    missing_glb_anims = [a for a in REQUIRED_ANIMATIONS if a not in gltf_anim_names]
    missing_reimp_anims = [a for a in REQUIRED_ANIMATIONS if a not in reimported_anim_names]

    if import_errors:
        g6_failures.append(f"GLB re-import raised errors: {import_errors}")
    if missing_glb_anims:
        g6_failures.append(f"Missing animations in raw GLB JSON: {missing_glb_anims}")
    if missing_reimp_anims:
        g6_failures.append(f"Missing animations after Blender re-import: {missing_reimp_anims}")

    max_size_bytes = 2 * 1024 * 1024  # 2 MB hard cap
    if glb_bytes >= max_size_bytes:
        g6_failures.append(f"GLB size {glb_bytes} bytes >= 2 MB mobile budget")

    # Verify draw call / primitive count <= 2
    prim_count = sum(len(m["primitives"]) for m in gltf_json.get("meshes", []))
    if prim_count > 2:
        g6_failures.append(f"glTF mesh primitive/draw-call count {prim_count} > 2")

    # Verify matching USDZ exists
    usdz_path = glb_path.with_suffix(".usdz")
    usdz_bytes = usdz_path.stat().st_size if usdz_path.exists() else 0
    if usdz_bytes <= 0:
        g6_failures.append(f"Missing or empty QuickLook USDZ preview at {usdz_path}")

    gate6 = {
        "passed": len(g6_failures) == 0,
        "glb_bytes": glb_bytes,
        "glb_kb": round(glb_bytes / 1024.0, 2),
        "usdz_bytes": usdz_bytes,
        "usdz_kb": round(usdz_bytes / 1024.0, 2),
        "draw_calls_primitives": prim_count,
        "glb_animations": gltf_anim_names,
        "reimported_animations": reimported_anim_names,
        "import_errors": import_errors,
        "failures": g6_failures,
    }
    failures.extend([f"[Gate 6] {m}" for m in g6_failures])

    elapsed_ms = (time.perf_counter() - t0) * 1000.0
    gates = {
        "gate_1_topology_uv_blendshapes": gate1,
        "gate_2_skeleton_skin_weights": gate2,
        "gate_3_ground_scale_com_colliders": gate3,
        "gate_4_extreme_pose_deformation": gate4,
        "gate_5_silhouette_eye_visibility": gate5,
        "gate_6_roundtrip_anims_budget": gate6,
    }
    gates_passed = sum(1 for g in gates.values() if g["passed"])

    return {
        "archetype": archetype,
        "glb_path": str(glb_path),
        "passed": (gates_passed == 6 and len(failures) == 0),
        "gates_passed": f"{gates_passed}/6",
        "validation_time_ms": round(elapsed_ms, 1),
        "warnings": warnings,
        "failures": failures,
        "gates": gates,
    }


# ---------------------------------------------------------------------------
# Main CLI Entrypoint
# ---------------------------------------------------------------------------

def parse_args(argv: List[str]) -> argparse.Namespace:
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    default_dir = Path(__file__).resolve().parent.parent / "outputs"
    parser = argparse.ArgumentParser(description="Run 6-Gate QA Validation on compiled Scanmon archetypes.")
    parser.add_argument("--dir", type=str, default=str(default_dir), help="Directory containing compiled *_template.glb and colliders.json.")
    parser.add_argument("--glb", type=str, default=None, help="Optional single .glb file to validate.")
    parser.add_argument("--archetype", type=str, default=None, help="Archetype name when using --glb.")
    parser.add_argument("--report", type=str, default=str(default_dir / "validation_report.json"), help="Output path for validation_report.json.")
    return parser.parse_args(argv)


def main() -> None:
    t_total = time.perf_counter()
    args = parse_args(sys.argv)
    out_dir = Path(args.dir).resolve()
    report_path = Path(args.report).resolve()
    schema_blendshapes = load_schema_blendshapes()

    colliders_path = out_dir / "colliders.json"
    colliders_doc = json.loads(colliders_path.read_text(encoding="utf-8")) if colliders_path.exists() else None

    targets: List[Tuple[str, Path]] = []
    if args.glb:
        p = Path(args.glb).resolve()
        arch = args.archetype or p.stem.replace("_template", "")
        targets.append((arch, p))
    else:
        for arch in ("biped_hopper", "biped_neutral", "quadruped", "quadruped_damper", "floating_construct"):
            targets.append((arch, out_dir / f"{arch}_template.glb"))

    results = []
    all_passed = True
    for arch, glb_p in targets:
        if not glb_p.exists():
            results.append({"archetype": arch, "glb_path": str(glb_p), "passed": False, "failures": [f"File not found: {glb_p}"]})
            all_passed = False
            continue
        res = validate_single_archetype(arch, glb_p, colliders_doc, schema_blendshapes)
        results.append(res)
        if not res["passed"]:
            all_passed = False

    total_ms = (time.perf_counter() - t_total) * 1000.0
    report = {
        "schema_version": "scanmon.qa_report.v1",
        "blender_version": bpy.app.version_string,
        "all_passed": all_passed,
        "total_validation_time_ms": round(total_ms, 1),
        "archetypes": {r["archetype"]: r for r in results},
    }

    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    print("=== VALIDATION_QA_SUMMARY ===")
    for r in results:
        print(f"  {r['archetype']}: passed={r['passed']} ({r.get('gates_passed', '0/6')}) in {r.get('validation_time_ms', 0)} ms")
        for fmsg in r.get("failures", []):
            print(f"    FAIL: {fmsg}")
        for wmsg in r.get("warnings", []):
            print(f"    WARN: {wmsg}")
    print(f"Total QA wall-clock: {total_ms:.1f} ms | Report: {report_path}")

    if not all_passed:
        sys.exit(1)


if __name__ == "__main__":
    main()
