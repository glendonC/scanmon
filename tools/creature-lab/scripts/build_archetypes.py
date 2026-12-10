#!/usr/bin/env python3
"""
Scanmon Creature Lab - Canonical Object-DNA Archetype & Modular Parts Compiler
==============================================================================
Blender 5.2.3 LTS offline archetype compiler:
  - Compiles 4 canonical living Object-DNA archetype rig templates:
      1. biped_hopper_template.glb (Kilnmug - Scanned Ceramic Coffee Mug / VESSEL)
      2. quadruped_template.glb (Voltcoil - Scanned Coiled Copper/Steel Tension Spring / COIL)
      3. quadruped_damper_template.glb (Plushdamper - Scanned Stitched Quilted Cushion / DAMPER)
      4. floating_construct_template.glb (Lumenfacet / Prismlens - Scanned Cut-Glass Desk Prism / PRISM)
  - Compiles 11 sculpted, watertight Blender modular socket parts (`outputs/parts/*.glb`)
    with baked 4-channel RGBA vertex colors (`COLOR_0`: R=curvature, G=AO, B=accent, A=selective gloss):
      Head crests: crest_glaze_rim, crest_copper_antenna, crest_plush_tuft, crest_facet_crown
      Back shells: shell_vessel_handle, shell_helical_coil, shell_quilted_bolster, shell_prism_fin
      Tail tips:   tail_glaze_plume, tail_spark_prong, tail_crystal_spike
  - Exports canonical `.glb` (+Y up, +Z forward, rest-pose contact y = 0.000 m),
    QuickLook `.usdz`, `colliders.json`, and crisp 1024x1024 2x2 EEVEE turnaround PNGs.

Usage:
  /opt/homebrew/bin/blender --background --python-exit-code 1 --python \
      tools/creature-lab/scripts/build_archetypes.py -- \
      --out tools/creature-lab/outputs
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Dict, List, Optional, Sequence, Tuple

import bpy
import bmesh
import numpy as np
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree


# ---------------------------------------------------------------------------
# Constants & Canonical Contracts (Frozen with schemas/creature_blueprint.v1.json)
# ---------------------------------------------------------------------------

SCHEMA_MORPHOLOGY_SHAPES: Tuple[str, ...] = (
    "torso_roundness",
    "torso_elongation",
    "limb_length_ratio",
    "head_scale_ratio",
    "crest_prominence",
    "tail_volume",
)

FACE_EXPRESSION_SHAPES: Tuple[str, ...] = (
    "face_blink",
    "face_fierce",
)

ALL_SHAPE_KEYS: Tuple[str, ...] = SCHEMA_MORPHOLOGY_SHAPES + FACE_EXPRESSION_SHAPES

REQUIRED_ANIMATIONS: Tuple[str, ...] = (
    "Idle_Breath",
    "Walk_Cycle",
    "Attack_Strike",
    "Hit_React",
    "Stress_Squat",
)

SOCKET_BONES: Tuple[str, ...] = (
    "Socket_Head_Crest",
    "Socket_Back_Shell",
    "Socket_Torso_Shell",
    "Socket_Tail_Tip",
)


# ---------------------------------------------------------------------------
# Math & Coordinate Helpers (Blender Z-up/-Y-fwd <-> glTF Y-up/+Z-fwd)
# ---------------------------------------------------------------------------

def bl_to_gltf(v: Vector) -> List[float]:
    return [round(float(v.x), 5), round(float(v.z), 5), round(float(-v.y), 5)]


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    if edge1 == edge0:
        return 0.0
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def seg_dist_t(p: Vector, a: Vector, b: Vector) -> Tuple[float, float]:
    ab = b - a
    len_sq = ab.length_squared
    if len_sq < 1e-12:
        return (p - a).length, 0.0
    t = clamp((p - a).dot(ab) / len_sq, 0.0, 1.0)
    proj = a + ab * t
    return (p - proj).length, t


# ---------------------------------------------------------------------------
# Procedural Pure-Quad Organic & Architectural Cage Builder (8- or 12-seg)
# ---------------------------------------------------------------------------

@dataclass
class RingSpec:
    center: Vector
    right: Vector            # unit axis (+X local)
    up: Vector               # unit axis (front or dorsal reference)
    rx: float                # half-width along right
    ry_pos: float            # radius along +up
    ry_neg: float            # radius along -up
    squircle: float = 0.0
    region: str = "torso"
    seam_ring: bool = False
    crease: float = 0.0                      # edge crease around this ring [0..1]
    shape_mode: str = "ellipse"              # ellipse | mug | bolster | prism_tri | hex_crystal
    long_creases: Tuple[int, ...] = ()       # vertex indices carrying longitudinal edge creases to next ring


class OrganicQuadCage:
    """
    Constructs a 100% pure-quad, watertight, symmetric character cage (n_seg=8 or 12)
    with semantic anatomical regions, Catmull-Clark edge creases, genus-1 handles,
    and clean UV seam marks.
    """

    def __init__(self) -> None:
        self.bm = bmesh.new()
        self.region_layer = self.bm.faces.layers.int.new("region_id")
        self.crease_layer = self.bm.edges.layers.float.new("crease_edge")
        self.region_names: List[str] = ["torso"]
        self.region_to_id: Dict[str, int] = {"torso": 0}
        self.loft_rings: List[List[bmesh.types.BMVert]] = []
        self.loft_faces: List[List[bmesh.types.BMFace]] = []
        self.n_seg: int = 12

    def get_region_id(self, name: str) -> int:
        if name not in self.region_to_id:
            self.region_to_id[name] = len(self.region_names)
            self.region_names.append(name)
        return self.region_to_id[name]

    def _make_face(self, verts: Sequence[bmesh.types.BMVert], region: str) -> bmesh.types.BMFace:
        f = self.bm.faces.new(verts)
        f[self.region_layer] = self.get_region_id(region)
        return f

    def _set_edge_crease(self, v0: bmesh.types.BMVert, v1: bmesh.types.BMVert, val: float) -> None:
        if val <= 1e-4:
            return
        e = self.bm.edges.get((v0, v1))
        if e is not None:
            e[self.crease_layer] = max(e[self.crease_layer], clamp(val, 0.0, 1.0))

    def _ring_point(self, spec: RingSpec, k: int, n_seg: int) -> Vector:
        ang = (k + 0.5) * (2.0 * math.pi / n_seg)
        ca = math.cos(ang)  # +up component
        sa = math.sin(ang)  # +right component
        ry = spec.ry_pos if ca >= 0.0 else spec.ry_neg

        if spec.shape_mode == "prism_tri":
            # Crisp chamfered equilateral triangular prism cross-section:
            # 3 primary flat planes with vertices angled at 0 deg (+up front apex),
            # 120 deg (back-left), 240 deg (back-right) - unmistakably a cut-glass desk prism!
            # Support distance for an equilateral triangle rotated so apex points to +up (ca=1):
            r_tri = 1.0 / max(
                -ca * 2.0,
                (ca + math.sqrt(3.0) * sa),
                (ca - math.sqrt(3.0) * sa),
            )
            # Soft chamfer cap so corners have authentic optical bevel planes
            r_tri = min(r_tri, 1.08)
            sx = sa * r_tri * spec.rx * 0.96
            sy = ca * r_tri * ry * 0.96
            return spec.center + spec.right * sx + spec.up * sy

        if spec.shape_mode == "hex_crystal":
            # Sharp hexagonal cut-glass crystal facet cross-section
            theta = ang % (math.pi / 3.0) - (math.pi / 6.0)
            r_hex = math.cos(math.pi / 6.0) / max(math.cos(theta), 0.5)
            return spec.center + spec.right * (sa * r_hex * spec.rx) + spec.up * (ca * r_hex * ry)

        if spec.shape_mode == "bolster":
            # Plump stitched rectangular-pillow cross-section with soft corner bolsters
            p = 3.2
            denom = (abs(ca) ** p + abs(sa) ** p) ** (1.0 / p)
            if denom > 1e-6:
                ca /= denom
                sa /= denom
            # Gentle pillow puff along flat faces + subtle piping flare on upper diagonals
            puff = 1.0 + 0.04 * (math.cos(4.0 * ang))
            return spec.center + spec.right * (sa * spec.rx * puff) + spec.up * (ca * ry * puff)

        if spec.shape_mode == "mug":
            # True wheel-thrown circular ceramic cylinder with slight ergonomic taper
            return spec.center + spec.right * (sa * spec.rx) + spec.up * (ca * ry)

        # Default organic ellipse / squircle
        if abs(spec.squircle) > 1e-4:
            p = 2.0 + spec.squircle
            denom = (abs(ca) ** p + abs(sa) ** p) ** (1.0 / p)
            if denom > 1e-6:
                ca /= denom
                sa /= denom
        return spec.center + spec.right * (sa * spec.rx) + spec.up * (ca * ry)

    def build_loft(self, rings: Sequence[RingSpec], n_seg: int = 12) -> None:
        assert n_seg in (8, 12), f"Pure-quad cap topology supports n_seg in (8, 12), got {n_seg}"
        self.n_seg = n_seg
        self.loft_rings = []

        for spec in rings:
            ring_verts: List[bmesh.types.BMVert] = []
            for k in range(n_seg):
                pos = self._ring_point(spec, k, n_seg)
                ring_verts.append(self.bm.verts.new(pos))
            self.loft_rings.append(ring_verts)

        self.loft_faces = []
        for i in range(len(rings) - 1):
            r0 = self.loft_rings[i]
            r1 = self.loft_rings[i + 1]
            row_faces: List[bmesh.types.BMFace] = []
            reg = rings[i].region
            for k in range(n_seg):
                kn = (k + 1) % n_seg
                f = self._make_face((r0[k], r0[kn], r1[kn], r1[k]), reg)
                row_faces.append(f)
            self.loft_faces.append(row_faces)

        # Start cap
        start_spec = rings[0]
        next_spec = rings[1]
        start_dir = (start_spec.center - next_spec.center).normalized()
        start_cap_center = start_spec.center + start_dir * (min(start_spec.rx, start_spec.ry_pos) * 0.28)
        if n_seg == 12:
            self._cap_ring_12(self.loft_rings[0], start_spec, start_cap_center, start_spec.region, flip=True)
        else:
            self._cap_ring_8(self.loft_rings[0], start_cap_center, start_spec.region, flip=True)

        # End cap
        end_spec = rings[-1]
        prev_spec = rings[-2]
        end_dir = (end_spec.center - prev_spec.center).normalized()
        end_cap_center = end_spec.center + end_dir * (min(end_spec.rx, end_spec.ry_pos) * 0.28)
        if n_seg == 12:
            self._cap_ring_12(self.loft_rings[-1], end_spec, end_cap_center, end_spec.region, flip=False)
        else:
            self._cap_ring_8(self.loft_rings[-1], end_cap_center, end_spec.region, flip=False)

        self.bm.edges.ensure_lookup_table()
        for i, spec in enumerate(rings):
            r = self.loft_rings[i]
            if spec.seam_ring:
                for k in range(n_seg):
                    e = self.bm.edges.get((r[k], r[(k + 1) % n_seg]))
                    if e:
                        e.seam = True
            if spec.crease > 1e-4:
                for k in range(n_seg):
                    self._set_edge_crease(r[k], r[(k + 1) % n_seg], spec.crease)
            if spec.long_creases and i < len(rings) - 1:
                rn = self.loft_rings[i + 1]
                cval = max(spec.crease, 0.82)
                for k in spec.long_creases:
                    self._set_edge_crease(r[k % n_seg], rn[k % n_seg], cval)

    def _cap_ring_8(
        self,
        ring: Sequence[bmesh.types.BMVert],
        center_pos: Vector,
        region: str,
        flip: bool,
    ) -> None:
        c = self.bm.verts.new(center_pos)
        quads = [
            (ring[0], ring[1], ring[2], c),
            (ring[2], ring[3], ring[4], c),
            (ring[4], ring[5], ring[6], c),
            (ring[6], ring[7], ring[0], c),
        ]
        for q in quads:
            self._make_face(tuple(reversed(q)) if flip else q, region)

    def _cap_ring_12(
        self,
        ring: Sequence[bmesh.types.BMVert],
        spec: RingSpec,
        center_pos: Vector,
        region: str,
        flip: bool,
    ) -> None:
        """Pure-quad symmetric 3x3 grid cap for a 12-segment loft ring (zero poles, zero tris)."""
        # Interpolate 4 inner vertices cleanly toward the 4 diagonal ring corners (1, 4, 7, 10)
        i_tr = self.bm.verts.new(center_pos.lerp(ring[1].co, 0.42))
        i_br = self.bm.verts.new(center_pos.lerp(ring[4].co, 0.42))
        i_bl = self.bm.verts.new(center_pos.lerp(ring[7].co, 0.42))
        i_tl = self.bm.verts.new(center_pos.lerp(ring[10].co, 0.42))
        quads = [
            (ring[9], ring[10], ring[11], i_tl),
            (ring[11], ring[0], i_tr, i_tl),
            (ring[0], ring[1], ring[2], i_tr),
            (ring[2], ring[3], i_br, i_tr),
            (ring[3], ring[4], ring[5], i_br),
            (ring[5], ring[6], i_bl, i_br),
            (ring[6], ring[7], ring[8], i_bl),
            (ring[8], ring[9], i_tl, i_bl),
            (i_tl, i_tr, i_br, i_bl),
        ]
        for q in quads:
            self._make_face(tuple(reversed(q)) if flip else q, region)

    def _cap_ring_6(
        self,
        ring: Sequence[bmesh.types.BMVert],
        center_offset: Vector,
        region: str,
    ) -> None:
        for v in ring:
            v.co += center_offset * 0.25
        self._make_face((ring[0], ring[1], ring[2], ring[5]), region)
        self._make_face((ring[2], ring[3], ring[4], ring[5]), region)

    def _cap_ring_4(self, ring: Sequence[bmesh.types.BMVert], region: str) -> None:
        self._make_face((ring[0], ring[1], ring[2], ring[3]), region)

    def _ordered_boundary_loop(
        self, faces: Sequence[bmesh.types.BMFace]
    ) -> List[bmesh.types.BMVert]:
        face_set = set(faces)
        directed_edges: Dict[bmesh.types.BMVert, bmesh.types.BMVert] = {}
        for f in faces:
            for loop in f.loops:
                edge = loop.edge
                other_in = sum(1 for lf in edge.link_faces if lf in face_set)
                if other_in == 1:
                    directed_edges[loop.vert] = loop.link_loop_next.vert
        if not directed_edges:
            raise RuntimeError("No boundary edges found around face patch")
        start = next(iter(directed_edges.keys()))
        ordered = [start]
        cur = directed_edges[start]
        while cur != start:
            ordered.append(cur)
            cur = directed_edges[cur]
            if len(ordered) > len(directed_edges) + 1:
                raise RuntimeError("Non-simple boundary loop detected")
        return ordered

    def extrude_appendage(
        self,
        patch_faces: Sequence[bmesh.types.BMFace],
        stations: Sequence[Tuple],
        region: str,
        cap_offset: Optional[Vector] = None,
        mark_root_seam: bool = True,
        mark_length_seam: bool = True,
        tip_region: Optional[str] = None,
        tip_rings: int = 1,
        long_crease: float = 0.0,
    ) -> List[List[bmesh.types.BMVert]]:
        """
        Extrude a watertight quad appendage from a 4- or 6-vertex boundary patch.
        Each station tuple is (center, ax_a, ax_b, ra, rb) or (center, ax_a, ax_b, ra, rb, ring_crease).
        """
        boundary = self._ordered_boundary_loop(patch_faces)
        n = len(boundary)
        assert n in (4, 6), f"Expected 4 or 6 boundary verts, got {n}"

        if mark_root_seam:
            for i in range(n):
                e = self.bm.edges.get((boundary[i], boundary[(i + 1) % n]))
                if e:
                    e.seam = True

        patch_set = set(patch_faces)
        internal_edges = [
            e for e in {e for f in patch_faces for e in f.edges}
            if all(lf in patch_set for lf in e.link_faces)
        ]
        bmesh.ops.delete(self.bm, geom=list(patch_faces), context="FACES_ONLY")
        if internal_edges:
            bmesh.ops.delete(self.bm, geom=internal_edges, context="EDGES_FACES")

        prev_ring = list(boundary)
        created_rings: List[List[bmesh.types.BMVert]] = [prev_ring]
        prev_center = sum((v.co for v in prev_ring), Vector((0, 0, 0))) / n

        seam_idx = 0
        for idx, st in enumerate(stations):
            center, ax_a, ax_b, ra, rb = st[:5]
            ring_crease = float(st[5]) if len(st) >= 6 else 0.0
            ax_a_n = ax_a.normalized()
            ax_b_n = ax_b.normalized()
            prev_offsets = [v.co - prev_center for v in prev_ring]
            angles = [math.atan2(d.dot(ax_b_n), d.dot(ax_a_n)) for d in prev_offsets]

            step = 2.0 * math.pi / n
            signed_area = 0.0
            for i in range(n):
                p0 = prev_offsets[i]
                p1 = prev_offsets[(i + 1) % n]
                x0, y0 = p0.dot(ax_a_n), p0.dot(ax_b_n)
                x1, y1 = p1.dot(ax_a_n), p1.dot(ax_b_n)
                signed_area += x0 * y1 - x1 * y0
            sign = 1.0 if signed_area >= 0.0 else -1.0

            sin_sum = sum(math.sin(a_prev - sign * i * step) for i, a_prev in enumerate(angles))
            cos_sum = sum(math.cos(a_prev - sign * i * step) for i, a_prev in enumerate(angles))
            phase = math.atan2(sin_sum, cos_sum)

            new_ring: List[bmesh.types.BMVert] = []
            for i in range(n):
                ang = phase + sign * i * step
                pos = center + ax_a_n * (math.cos(ang) * ra) + ax_b_n * (math.sin(ang) * rb)
                new_ring.append(self.bm.verts.new(pos))

            seg_reg = (
                tip_region
                if (tip_region is not None and idx >= len(stations) - tip_rings)
                else region
            )

            for i in range(n):
                inext = (i + 1) % n
                self._make_face(
                    (prev_ring[i], prev_ring[inext], new_ring[inext], new_ring[i]),
                    seg_reg,
                )

            if ring_crease > 1e-4:
                for i in range(n):
                    self._set_edge_crease(new_ring[i], new_ring[(i + 1) % n], ring_crease)

            if long_crease > 1e-4:
                for i in range(n):
                    self._set_edge_crease(prev_ring[i], new_ring[i], long_crease)

            if mark_length_seam:
                if idx == 0:
                    seam_idx = min(range(n), key=lambda k: new_ring[k].co.z + abs(new_ring[k].co.x) * 0.25)
                e = self.bm.edges.get((prev_ring[seam_idx], new_ring[seam_idx]))
                if e:
                    e.seam = True

            prev_ring = new_ring
            prev_center = center
            created_rings.append(new_ring)

        end_reg = tip_region if tip_region is not None else region
        if n == 6:
            offset = cap_offset if cap_offset is not None else Vector((0, 0, 0))
            self._cap_ring_6(prev_ring, offset, end_reg)
        else:
            if cap_offset is not None:
                for v in prev_ring:
                    v.co += cap_offset * 0.25
            self._cap_ring_4(prev_ring, end_reg)

        return created_rings

    def bridge_handle(
        self,
        patch_a: Sequence[bmesh.types.BMFace],
        patch_b: Sequence[bmesh.types.BMFace],
        stations: Sequence[Tuple],
        region: str,
        long_crease: float = 0.0,
    ) -> List[List[bmesh.types.BMVert]]:
        """
        Bridge two 4-vertex face patches into a true watertight genus-1 arched handle
        (e.g. Kilnmug's unmistakable ceramic coffee-mug handle!) with clean UV seams.
        """
        bnd_a = self._ordered_boundary_loop(patch_a)
        bnd_b = self._ordered_boundary_loop(patch_b)
        n = len(bnd_a)
        assert n == 4 and len(bnd_b) == 4, "bridge_handle expects two 4-vertex patches"

        for bnd in (bnd_a, bnd_b):
            for i in range(n):
                e = self.bm.edges.get((bnd[i], bnd[(i + 1) % n]))
                if e:
                    e.seam = True

        bmesh.ops.delete(self.bm, geom=list(patch_a) + list(patch_b), context="FACES_ONLY")

        prev_ring = list(bnd_a)
        created_rings: List[List[bmesh.types.BMVert]] = [prev_ring]
        prev_center = sum((v.co for v in prev_ring), Vector((0, 0, 0))) / n
        seam_idx = 0

        for idx, st in enumerate(stations):
            center, ax_a, ax_b, ra, rb = st[:5]
            ring_crease = float(st[5]) if len(st) >= 6 else 0.0
            ax_a_n = ax_a.normalized()
            ax_b_n = ax_b.normalized()
            prev_offsets = [v.co - prev_center for v in prev_ring]
            angles = [math.atan2(d.dot(ax_b_n), d.dot(ax_a_n)) for d in prev_offsets]

            step = 2.0 * math.pi / n
            signed_area = 0.0
            for i in range(n):
                p0 = prev_offsets[i]
                p1 = prev_offsets[(i + 1) % n]
                x0, y0 = p0.dot(ax_a_n), p0.dot(ax_b_n)
                x1, y1 = p1.dot(ax_a_n), p1.dot(ax_b_n)
                signed_area += x0 * y1 - x1 * y0
            sign = 1.0 if signed_area >= 0.0 else -1.0

            sin_sum = sum(math.sin(a_prev - sign * i * step) for i, a_prev in enumerate(angles))
            cos_sum = sum(math.cos(a_prev - sign * i * step) for i, a_prev in enumerate(angles))
            phase = math.atan2(sin_sum, cos_sum)

            new_ring: List[bmesh.types.BMVert] = []
            for i in range(n):
                ang = phase + sign * i * step
                pos = center + ax_a_n * (math.cos(ang) * ra) + ax_b_n * (math.sin(ang) * rb)
                new_ring.append(self.bm.verts.new(pos))

            for i in range(n):
                inext = (i + 1) % n
                self._make_face(
                    (prev_ring[i], prev_ring[inext], new_ring[inext], new_ring[i]),
                    region,
                )

            if ring_crease > 1e-4:
                for i in range(n):
                    self._set_edge_crease(new_ring[i], new_ring[(i + 1) % n], ring_crease)
            if long_crease > 1e-4:
                for i in range(n):
                    self._set_edge_crease(prev_ring[i], new_ring[i], long_crease)

            if idx == 0:
                # Place UV length seam on the inner concave underside of the handle (-Y)
                seam_idx = min(range(n), key=lambda k: new_ring[k].co.y)
            e = self.bm.edges.get((prev_ring[seam_idx], new_ring[seam_idx]))
            if e:
                e.seam = True

            prev_ring = new_ring
            prev_center = center
            created_rings.append(new_ring)

        # Align final ring to reversed bnd_b (so closing faces have consistent outward winding)
        rev_b = list(reversed(bnd_b))
        best_shift = 0
        best_cost = 1e18
        for shift in range(n):
            cost = sum((prev_ring[i].co - rev_b[(i + shift) % n].co).length_squared for i in range(n))
            if cost < best_cost:
                best_cost = cost
                best_shift = shift

        target_b = [rev_b[(i + best_shift) % n] for i in range(n)]
        for i in range(n):
            inext = (i + 1) % n
            self._make_face(
                (prev_ring[i], prev_ring[inext], target_b[inext], target_b[i]),
                region,
            )
        e_last = self.bm.edges.get((prev_ring[seam_idx], target_b[seam_idx]))
        if e_last:
            e_last.seam = True
        created_rings.append(target_b)
        return created_rings

    def finalize_and_recalc(self) -> None:
        self.bm.normal_update()
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        non_manifold = [e for e in self.bm.edges if not e.is_manifold]
        if non_manifold:
            raise RuntimeError(f"Base cage has {len(non_manifold)} non-manifold edges!")


# ---------------------------------------------------------------------------
# Procedural Stylized Glossy Eye Texture (256x256 PNG packed in GLB)
# ---------------------------------------------------------------------------

def create_stylized_eye_image(
    name: str,
    iris_inner_rgb: Tuple[float, float, float],
    iris_outer_rgb: Tuple[float, float, float],
    sclera_rgb: Tuple[float, float, float] = (0.96, 0.95, 0.93),
    pupil_style: str = "round",
    size: int = 256,
) -> bpy.types.Image:
    img = bpy.data.images.new(name=name, width=size, height=size, alpha=True)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    u = (xx + 0.5) / size
    v = (yy + 0.5) / size

    r = np.full((size, size), sclera_rgb[0], dtype=np.float32)
    g = np.full((size, size), sclera_rgb[1], dtype=np.float32)
    b = np.full((size, size), sclera_rgb[2], dtype=np.float32)
    a = np.ones((size, size), dtype=np.float32)

    for cx, cy in ((0.25, 0.55), (0.75, 0.55)):
        dx = (u - cx) / 0.19
        dy = (v - cy) / 0.19
        dist = np.sqrt(dx * dx + dy * dy)

        # Subtle upper-eyelid cast shadow on sclera
        sclera_shade = np.clip((dy - 0.35) / 0.65, 0.0, 1.0)
        in_sclera = dist < 1.18
        r = np.where(in_sclera, r * (1.0 - 0.18 * sclera_shade), r)
        g = np.where(in_sclera, g * (1.0 - 0.16 * sclera_shade), g)
        b = np.where(in_sclera, b * (1.0 - 0.11 * sclera_shade), b)

        iris_rad = 0.86 if pupil_style == "button" else 0.84
        iris_mask = np.clip((iris_rad - dist) / 0.04, 0.0, 1.0)
        t_rad = np.clip(dist / (iris_rad * 0.92), 0.0, 1.0)
        glow_bottom = np.clip((-dy + 0.38) / 0.92, 0.0, 1.0) * (1.0 - t_rad * 0.45)

        ir_r = iris_inner_rgb[0] * (1.0 - t_rad) + iris_outer_rgb[0] * t_rad + 0.22 * glow_bottom
        ir_g = iris_inner_rgb[1] * (1.0 - t_rad) + iris_outer_rgb[1] * t_rad + 0.22 * glow_bottom
        ir_b = iris_inner_rgb[2] * (1.0 - t_rad) + iris_outer_rgb[2] * t_rad + 0.20 * glow_bottom

        # Crisp limbal ring
        limbal = np.clip((dist - (iris_rad - 0.18)) / 0.16, 0.0, 1.0)
        ir_r *= (1.0 - 0.68 * limbal)
        ir_g *= (1.0 - 0.68 * limbal)
        ir_b *= (1.0 - 0.62 * limbal)

        r = r * (1.0 - iris_mask) + np.clip(ir_r, 0.0, 1.0) * iris_mask
        g = g * (1.0 - iris_mask) + np.clip(ir_g, 0.0, 1.0) * iris_mask
        b = b * (1.0 - iris_mask) + np.clip(ir_b, 0.0, 1.0) * iris_mask

        if pupil_style == "prism":
            # Crisp diamond optical aperture pupil
            p_dist = np.abs(dx) / 0.40 + np.abs(dy - 0.02) / 0.50
            pupil_mask = np.clip((1.0 - p_dist) / 0.08, 0.0, 1.0)
            # Subtle inner optical reticle ring
            ring_m = np.clip(1.0 - np.abs(dist - 0.54) / 0.045, 0.0, 1.0) * 0.55
            r = np.clip(r + ring_m * 0.6, 0.0, 1.0)
            g = np.clip(g + ring_m * 0.8, 0.0, 1.0)
            b = np.clip(b + ring_m * 1.0, 0.0, 1.0)
        elif pupil_style == "lynx":
            # Alert feline/electric vertical-almond pupil
            p_dist = np.sqrt((dx / 0.30) ** 2 + ((dy - 0.02) / 0.50) ** 2)
            pupil_mask = np.clip((1.0 - p_dist) / 0.07, 0.0, 1.0)
        elif pupil_style == "button":
            # Cozy large dark button pupil with subtle warm thread cross-glint
            p_dist = np.sqrt((dx / 0.50) ** 2 + ((dy - 0.01) / 0.50) ** 2)
            pupil_mask = np.clip((1.0 - p_dist) / 0.08, 0.0, 1.0)
        else:
            p_dist = np.sqrt((dx / 0.42) ** 2 + ((dy - 0.02) / 0.47) ** 2)
            pupil_mask = np.clip((1.0 - p_dist) / 0.07, 0.0, 1.0)

        r = r * (1.0 - pupil_mask) + 0.03 * pupil_mask
        g = g * (1.0 - pupil_mask) + 0.03 * pupil_mask
        b = b * (1.0 - pupil_mask) + 0.05 * pupil_mask

        # Crisp dual stylized catchlights
        hl1 = np.sqrt(((dx + 0.24) / 0.22) ** 2 + ((dy - 0.25) / 0.22) ** 2)
        hl1_m = np.clip((1.0 - hl1) / 0.16, 0.0, 1.0)
        hl2 = np.sqrt(((dx - 0.22) / 0.11) ** 2 + ((dy + 0.22) / 0.11) ** 2)
        hl2_m = np.clip((1.0 - hl2) / 0.22, 0.0, 1.0) * 0.85

        hl = np.clip(hl1_m + hl2_m, 0.0, 1.0)
        r = r * (1.0 - hl) + 1.0 * hl
        g = g * (1.0 - hl) + 1.0 * hl
        b = b * (1.0 - hl) + 1.0 * hl

    rgba = np.stack([r, g, b, a], axis=-1).ravel()
    img.pixels.foreach_set(rgba)
    img.pack()
    return img


# ---------------------------------------------------------------------------
# Satin/Matte Stylized Preview Materials (Blender 5.2 - ZERO Wet Latex!)
# ---------------------------------------------------------------------------

def create_body_material(
    name: str,
    primary_rgb: Tuple[float, float, float],
    secondary_rgb: Tuple[float, float, float],
    matte_roughness: float = 0.78,
    spec_roughness: float = 0.22,
    matte_metallic: float = 0.0,
    spec_metallic: float = 0.05,
    shadow_tint_rgb: Tuple[float, float, float] = (0.42, 0.24, 0.18),
    spec_rgb: Optional[Tuple[float, float, float]] = None,
    coat_on_spec: float = 0.0,
) -> bpy.types.Material:
    """
    Satin/matte stylized Blender material driven by all 4 baked `COLOR_0` channels:
      R = convex curvature edge highlight
      G = cavity AO (warm shadow-tint mix - never muddy grey!)
      B = anatomical accent mask (primary -> secondary)
      A = selective specular/material zone mask (matte body -> selective glaze/copper/prism!)
    """
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")

    vcol = nt.nodes.new("ShaderNodeAttribute")
    vcol.attribute_name = "Color"
    sep = nt.nodes.new("ShaderNodeSeparateColor")

    # Primary -> Secondary via B (accent mask)
    mix_accent = nt.nodes.new("ShaderNodeMix")
    mix_accent.data_type = "RGBA"
    mix_accent.inputs[6].default_value = (*primary_rgb, 1.0)
    mix_accent.inputs[7].default_value = (*secondary_rgb, 1.0)

    nt.links.new(vcol.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Blue"], mix_accent.inputs[0])

    # Optional specular-zone color override (e.g. matte dark chassis -> bright copper coil on Voltcoil!)
    base_source = mix_accent.outputs[2]
    if spec_rgb is not None:
        mix_spec_col = nt.nodes.new("ShaderNodeMix")
        mix_spec_col.data_type = "RGBA"
        mix_spec_col.inputs[7].default_value = (*spec_rgb, 1.0)
        # Apply spec color only where B is low so B accents stay intact
        inv_b = nt.nodes.new("ShaderNodeMath")
        inv_b.operation = "SUBTRACT"
        inv_b.inputs[0].default_value = 1.0
        nt.links.new(sep.outputs["Blue"], inv_b.inputs[1])
        spec_mask_clean = nt.nodes.new("ShaderNodeMath")
        spec_mask_clean.operation = "MULTIPLY"
        nt.links.new(vcol.outputs["Alpha"], spec_mask_clean.inputs[0])
        nt.links.new(inv_b.outputs["Value"], spec_mask_clean.inputs[1])
        nt.links.new(spec_mask_clean.outputs["Value"], mix_spec_col.inputs[0])
        nt.links.new(base_source, mix_spec_col.inputs[6])
        base_source = mix_spec_col.outputs[2]

    # Convex curvature subtle warm edge highlight via R
    curv_map = nt.nodes.new("ShaderNodeMapRange")
    curv_map.inputs["From Min"].default_value = 0.52
    curv_map.inputs["From Max"].default_value = 0.88
    curv_map.inputs["To Min"].default_value = 0.0
    curv_map.inputs["To Max"].default_value = 0.16
    nt.links.new(sep.outputs["Red"], curv_map.inputs["Value"])

    mix_curv = nt.nodes.new("ShaderNodeMix")
    mix_curv.data_type = "RGBA"
    mix_curv.inputs[7].default_value = (1.0, 0.97, 0.92, 1.0)
    nt.links.new(curv_map.outputs["Result"], mix_curv.inputs[0])
    nt.links.new(base_source, mix_curv.inputs[6])

    # Warm chroma-tinted cavity AO via G (painterly shadow crevice depth)
    ao_map = nt.nodes.new("ShaderNodeMapRange")
    ao_map.inputs["From Min"].default_value = 0.18
    ao_map.inputs["From Max"].default_value = 0.94
    ao_map.inputs["To Min"].default_value = 0.0
    ao_map.inputs["To Max"].default_value = 1.0
    nt.links.new(sep.outputs["Green"], ao_map.inputs["Value"])

    mul_shadow = nt.nodes.new("ShaderNodeMix")
    mul_shadow.data_type = "RGBA"
    mul_shadow.blend_type = "MULTIPLY"
    mul_shadow.inputs[0].default_value = 0.72
    mul_shadow.inputs[7].default_value = (*shadow_tint_rgb, 1.0)
    nt.links.new(mix_curv.outputs[2], mul_shadow.inputs[6])

    mix_ao = nt.nodes.new("ShaderNodeMix")
    mix_ao.data_type = "RGBA"
    nt.links.new(ao_map.outputs["Result"], mix_ao.inputs[0])
    nt.links.new(mul_shadow.outputs[2], mix_ao.inputs[6])
    nt.links.new(mix_curv.outputs[2], mix_ao.inputs[7])

    # Selective Roughness & Metallic driven by COLOR.a
    rough_map = nt.nodes.new("ShaderNodeMapRange")
    rough_map.inputs["From Min"].default_value = 0.0
    rough_map.inputs["From Max"].default_value = 1.0
    rough_map.inputs["To Min"].default_value = matte_roughness
    rough_map.inputs["To Max"].default_value = spec_roughness
    nt.links.new(vcol.outputs["Alpha"], rough_map.inputs["Value"])

    metal_map = nt.nodes.new("ShaderNodeMapRange")
    metal_map.inputs["From Min"].default_value = 0.0
    metal_map.inputs["From Max"].default_value = 1.0
    metal_map.inputs["To Min"].default_value = matte_metallic
    metal_map.inputs["To Max"].default_value = spec_metallic
    nt.links.new(vcol.outputs["Alpha"], metal_map.inputs["Value"])

    if "Coat Weight" in bsdf.inputs:
        if coat_on_spec > 1e-4:
            coat_map = nt.nodes.new("ShaderNodeMapRange")
            coat_map.inputs["From Min"].default_value = 0.0
            coat_map.inputs["From Max"].default_value = 1.0
            coat_map.inputs["To Min"].default_value = 0.0
            coat_map.inputs["To Max"].default_value = coat_on_spec
            nt.links.new(vcol.outputs["Alpha"], coat_map.inputs["Value"])
            nt.links.new(coat_map.outputs["Result"], bsdf.inputs["Coat Weight"])
            bsdf.inputs["Coat Roughness"].default_value = 0.14
        else:
            bsdf.inputs["Coat Weight"].default_value = 0.0

    if "Specular IOR Level" in bsdf.inputs:
        spec_ior = nt.nodes.new("ShaderNodeMapRange")
        spec_ior.inputs["From Min"].default_value = 0.0
        spec_ior.inputs["From Max"].default_value = 1.0
        spec_ior.inputs["To Min"].default_value = 0.18
        spec_ior.inputs["To Max"].default_value = 0.62
        nt.links.new(vcol.outputs["Alpha"], spec_ior.inputs["Value"])
        nt.links.new(spec_ior.outputs["Result"], bsdf.inputs["Specular IOR Level"])

    nt.links.new(mix_ao.outputs[2], bsdf.inputs["Base Color"])
    nt.links.new(rough_map.outputs["Result"], bsdf.inputs["Roughness"])
    nt.links.new(metal_map.outputs["Result"], bsdf.inputs["Metallic"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def create_eye_material(
    name: str,
    eye_img: bpy.types.Image,
    emission_strength: float = 0.12,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.05
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 0.90
        bsdf.inputs["Coat Roughness"].default_value = 0.03
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = emission_strength

    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = eye_img

    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if "Emission Color" in bsdf.inputs:
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


# ---------------------------------------------------------------------------
# 4-Channel Vertex Color Baking: R=Curvature, G=Cavity AO, B=Accent, A=SpecMask
# ---------------------------------------------------------------------------

def bake_vertex_colors(
    mesh: bpy.types.Mesh,
    accent_fn: Callable[[Vector, Vector], float],
    spec_fn: Callable[[Vector, Vector], float],
    ao_samples: int = 36,
    ao_distance: float = 0.38,
    smooth_rg: float = 0.28,
) -> None:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    bm.normal_update()

    bvh = BVHTree.FromBMesh(bm)

    hemi_dirs: List[Vector] = []
    golden = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(ao_samples):
        z = 0.08 + 0.90 * ((i + 0.5) / ao_samples)
        r = math.sqrt(max(0.0, 1.0 - z * z))
        theta = golden * i
        hemi_dirs.append(Vector((math.cos(theta) * r, math.sin(theta) * r, z)))

    n_verts = len(bm.verts)
    vert_rgba = np.zeros((n_verts, 4), dtype=np.float32)

    for idx, v in enumerate(bm.verts):
        n = v.normal.normalized()
        neighbors = [e.other_vert(v) for e in v.link_edges]
        if neighbors:
            avg_pos = sum((nb.co for nb in neighbors), Vector((0, 0, 0))) / len(neighbors)
            avg_elen = sum((nb.co - v.co).length for nb in neighbors) / len(neighbors)
            lap = v.co - avg_pos
            curv_raw = lap.dot(n) / max(avg_elen, 1e-4)
            r_val = 0.5 + 0.5 * math.tanh(curv_raw * 3.4)
        else:
            r_val = 0.5

        ref = Vector((0.0, 0.0, 1.0)) if abs(n.z) < 0.9 else Vector((1.0, 0.0, 0.0))
        t1 = n.cross(ref).normalized()
        t2 = n.cross(t1).normalized()
        origin = v.co + n * 0.0025
        occluded = 0.0
        for d_local in hemi_dirs:
            ray_dir = (t1 * d_local.x + t2 * d_local.y + n * d_local.z).normalized()
            hit_loc, _hit_n, _hit_idx, hit_dist = bvh.ray_cast(origin, ray_dir, ao_distance)
            if hit_loc is not None and hit_dist is not None:
                occluded += 1.0 - (hit_dist / ao_distance)
        ao_val = clamp(1.0 - (occluded / ao_samples) * 1.25, 0.10, 1.0)
        b_val = clamp(float(accent_fn(v.co, n)), 0.0, 1.0)
        a_val = clamp(float(spec_fn(v.co, n)), 0.0, 1.0)

        vert_rgba[idx] = (r_val, ao_val, b_val, a_val)

    bm.free()

    if smooth_rg > 1e-4:
        adj: List[List[int]] = [[] for _ in range(n_verts)]
        for e in mesh.edges:
            a, b = e.vertices[0], e.vertices[1]
            adj[a].append(b)
            adj[b].append(a)
        smoothed = vert_rgba.copy()
        w_self = 1.0 - smooth_rg
        for i in range(n_verts):
            nbs = adj[i]
            if nbs:
                avg_rg = vert_rgba[nbs, :2].mean(axis=0)
                smoothed[i, :2] = vert_rgba[i, :2] * w_self + avg_rg * smooth_rg
    else:
        smoothed = vert_rgba

    while len(mesh.color_attributes) > 0:
        mesh.color_attributes.remove(mesh.color_attributes[0])
    col_attr = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    mesh.color_attributes.active_color = col_attr
    mesh.color_attributes.render_color_index = 0

    loop_vids = np.empty(len(mesh.loops), dtype=np.int32)
    mesh.loops.foreach_get("vertex_index", loop_vids)
    col_attr.data.foreach_set("color", smoothed[loop_vids].ravel())


# ---------------------------------------------------------------------------
# Smooth Anatomically-Isolated Skin Weighting (<=4 influences, sum=1.0)
# ---------------------------------------------------------------------------

def assign_smooth_skin_weights(
    obj: bpy.types.Object,
    arm_obj: bpy.types.Object,
    bone_capsules: Dict[str, Tuple[Vector, Vector, float, str]],
    vert_region_fn: Callable[[Vector], str],
    allowed_families: Dict[str, Tuple[str, ...]],
    smooth_iters: int = 8,
) -> None:
    mesh = obj.data
    n_verts = len(mesh.vertices)

    deform_bones = [b.name for b in arm_obj.data.bones if b.use_deform and b.name in bone_capsules]
    bone_to_idx = {name: i for i, name in enumerate(deform_bones)}
    n_bones = len(deform_bones)

    obj.vertex_groups.clear()
    for name in deform_bones:
        obj.vertex_groups.new(name=name)

    weights = np.zeros((n_verts, n_bones), dtype=np.float64)

    for vi, v in enumerate(mesh.vertices):
        p = v.co
        fam = vert_region_fn(p)
        allowed = set(allowed_families[fam])
        best_bone = None
        best_dist = 1e9
        for bname in deform_bones:
            head, tail, rad, bfam = bone_capsules[bname]
            if bfam not in allowed:
                continue
            d, _t = seg_dist_t(p, head, tail)
            if d < best_dist:
                best_dist = d
                best_bone = bname
            norm_d = d / max(rad, 1e-4)
            weights[vi, bone_to_idx[bname]] = math.exp(-norm_d * norm_d * 2.0)

        row_sum = weights[vi].sum()
        if row_sum < 1e-8 and best_bone is not None:
            weights[vi, bone_to_idx[best_bone]] = 1.0
        else:
            weights[vi] /= row_sum

    adj: List[List[int]] = [[] for _ in range(n_verts)]
    for e in mesh.edges:
        a, b = e.vertices[0], e.vertices[1]
        adj[a].append(b)
        adj[b].append(a)

    for _ in range(smooth_iters):
        new_w = weights.copy()
        for i in range(n_verts):
            nbs = adj[i]
            if nbs:
                new_w[i] = weights[i] * 0.60 + weights[nbs].mean(axis=0) * 0.40
        weights = new_w

    for vi in range(n_verts):
        row = weights[vi]
        top_idx = np.argsort(row)[::-1][:4]
        top_vals = row[top_idx].copy()
        mask = top_vals >= 1e-3
        if not np.any(mask):
            mask[0] = True
            top_vals[0] = 1.0
        top_idx = top_idx[mask]
        top_vals = top_vals[mask]
        top_vals = top_vals / top_vals.sum()
        for bi, wv in zip(top_idx, top_vals):
            obj.vertex_groups[int(bi)].add([vi], float(wv), "REPLACE")


# ---------------------------------------------------------------------------
# Recessed Contoured Cornea Eye Mesh Builder (ZERO Protruding Bug Eyes!)
# ---------------------------------------------------------------------------

def build_eyes_mesh(
    name: str,
    eye_center_l: Vector,
    eye_radius: Tuple[float, float, float],
    eye_yaw_rad: float,
    eye_pitch_rad: float,
    eye_mat: bpy.types.Material,
    back_flatten: float = 0.34,
    almond_skew: float = 0.0,
) -> bpy.types.Object:
    """
    Build watertight manifold contoured cornea-lens eyes (392 tris total).
    Flattening the rear hemisphere (`back_flatten`) lets the cornea nestle cleanly
    inside deeply recessed sculpted orbits with ZERO bug-eye bulge from any angle
    while preserving >=90% Hero 3/4 eye visibility.
    """
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    side_layer = bm.verts.layers.int.new("eye_side")
    local_dir_x = bm.verts.layers.float.new("ldx")
    local_dir_y = bm.verts.layers.float.new("ldy")
    local_dir_z = bm.verts.layers.float.new("ldz")

    rx, ry, rz = eye_radius

    for side in (1, -1):
        center = Vector((eye_center_l.x * side, eye_center_l.y, eye_center_l.z))
        rot = Euler((eye_pitch_rad, 0.0, eye_yaw_rad * side), "XYZ").to_matrix().to_4x4()
        ret = bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=8, radius=1.0)
        for v in ret["verts"]:
            d = v.co.normalized()
            v[side_layer] = side
            v[local_dir_x] = d.x
            v[local_dir_y] = d.y
            v[local_dir_z] = d.z
            # Flatten rear hemisphere (+Y local) cleanly into orbital cup
            ry_eff = ry if d.y <= 0.0 else (ry * back_flatten)
            # Optional sleek almond tilt (outer corner slightly raised on lynx/prism eyes)
            z_off = almond_skew * (d.x * side) * rz
            scaled = Vector((d.x * rx, d.y * ry_eff, d.z * rz + z_off))
            v.co = center + (rot @ scaled)

    bm.normal_update()
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    for f in bm.faces:
        side = f.verts[0][side_layer]
        avg_ldy = sum(v[local_dir_y] for v in f.verts) / len(f.verts)
        is_front = avg_ldy <= 0.0
        cx = 0.25 if side > 0 else 0.75
        cy = 0.55 if is_front else 0.14
        rad = 0.19 if is_front else 0.11
        for loop in f.loops:
            v = loop.vert
            lx, ly, lz = v[local_dir_x], v[local_dir_y], v[local_dir_z]
            t = clamp(((ly + 1.0) if is_front else (1.0 - ly)) * 0.5, 0.0, 1.0)
            r_xy = math.sqrt(lx * lx + lz * lz)
            r_target = math.sqrt(clamp(2.0 * t, 0.0, 1.0))
            scale = (r_target / r_xy) if r_xy > 1e-5 else 0.0
            u_val = cx + lx * scale * rad
            v_val = cy + lz * scale * rad
            loop[uv_layer].uv = (clamp(u_val, 0.01, 0.99), clamp(v_val, 0.01, 0.99))

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    mesh.materials.append(eye_mat)
    for p in mesh.polygons:
        p.use_smooth = True

    col_attr = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    mesh.color_attributes.active_color = col_attr
    mesh.color_attributes.render_color_index = 0

    bm.verts.ensure_lookup_table()
    vert_side = [v[side_layer] for v in bm.verts]
    vert_front = [clamp(-v[local_dir_y], 0.0, 1.0) for v in bm.verts]
    bm.free()

    loop_vids = np.empty(len(mesh.loops), dtype=np.int32)
    mesh.loops.foreach_get("vertex_index", loop_vids)
    rgba = np.zeros((len(mesh.loops), 4), dtype=np.float32)
    vf_arr = np.array(vert_front, dtype=np.float32)
    rgba[:, 0] = 0.85
    rgba[:, 1] = 0.94
    rgba[:, 2] = vf_arr[loop_vids]
    rgba[:, 3] = 1.0
    col_attr.data.foreach_set("color", rgba.ravel())

    eye_obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(eye_obj)

    vg_l = eye_obj.vertex_groups.new(name="Eye_L")
    vg_r = eye_obj.vertex_groups.new(name="Eye_R")
    vg_l.add([i for i, s in enumerate(vert_side) if s > 0], 1.0, "REPLACE")
    vg_r.add([i for i, s in enumerate(vert_side) if s < 0], 1.0, "REPLACE")
    return eye_obj


# ---------------------------------------------------------------------------
# Clean UV0 Unwrapping & Packing (Passes 512x512 shrink=0.96 Overlap Gate!)
# ---------------------------------------------------------------------------

def unwrap_and_pack_uv0(obj: bpy.types.Object, margin: float = 0.012) -> None:
    mesh = obj.data
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    mesh.uv_layers.active_index = 0

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.unwrap(method="ANGLE_BASED", margin=margin)
    bpy.ops.uv.pack_islands(margin=margin, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")

    uv_data = mesh.uv_layers.active.data
    coords = np.empty(len(uv_data) * 2, dtype=np.float32)
    uv_data.foreach_get("uv", coords)
    coords = np.clip(coords, 0.002, 0.998)
    uv_data.foreach_set("uv", coords)


# ---------------------------------------------------------------------------
# Armature Construction & Keyframe Helper (Blender 5.2 Action Slots + NLA)
# ---------------------------------------------------------------------------

def build_armature(
    name: str,
    bone_defs: Sequence[Tuple[str, Optional[str], Vector, Vector, bool]],
) -> bpy.types.Object:
    arm_data = bpy.data.armatures.new(name + "_Data")
    arm_obj = bpy.data.objects.new(name, arm_data)
    bpy.context.scene.collection.objects.link(arm_obj)

    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    created: Dict[str, bpy.types.EditBone] = {}
    for bname, parent_name, head, tail, use_deform in bone_defs:
        eb = arm_data.edit_bones.new(bname)
        eb.head = head.copy()
        eb.tail = tail.copy()
        eb.use_deform = use_deform
        eb.use_connect = False
        if parent_name is not None:
            eb.parent = created[parent_name]
        created[bname] = eb

    bpy.ops.object.mode_set(mode="OBJECT")
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = "XYZ"
    return arm_obj


def reset_pose(arm_obj: bpy.types.Object) -> None:
    for pb in arm_obj.pose.bones:
        pb.location = (0.0, 0.0, 0.0)
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (0.0, 0.0, 0.0)
        pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pb.scale = (1.0, 1.0, 1.0)


def author_action_on_nla(
    arm_obj: bpy.types.Object,
    action_name: str,
    keyframes: Dict[int, Dict[str, Tuple[Optional[Tuple[float, float, float]], Optional[Tuple[float, float, float]]]]],
) -> bpy.types.Action:
    if arm_obj.animation_data is None:
        arm_obj.animation_data_create()

    reset_pose(arm_obj)
    act = bpy.data.actions.new(name=action_name)
    arm_obj.animation_data.action = act

    animated_bones = set()
    for bone_map in keyframes.values():
        animated_bones.update(bone_map.keys())

    sorted_frames = sorted(keyframes.keys())
    for frame in sorted_frames:
        reset_pose(arm_obj)
        bone_map = keyframes[frame]
        for bname in sorted(animated_bones):
            pb = arm_obj.pose.bones[bname]
            loc, rot_deg = bone_map.get(bname, (None, None))
            if loc is not None:
                pb.location = loc
            if rot_deg is not None:
                pb.rotation_euler = tuple(math.radians(a) for a in rot_deg)
            pb.keyframe_insert(data_path="location", frame=frame)
            pb.keyframe_insert(data_path="rotation_euler", frame=frame)

    act.frame_start = sorted_frames[0]
    act.frame_end = sorted_frames[-1]

    slot = arm_obj.animation_data.action_slot
    track = arm_obj.animation_data.nla_tracks.new()
    track.name = action_name
    strip = track.strips.new(action_name, int(sorted_frames[0]), act)
    strip.action_slot = slot
    strip.name = action_name

    arm_obj.animation_data.action = None
    reset_pose(arm_obj)
    return act


# ---------------------------------------------------------------------------
# Archetype 1: biped_hopper (Kilnmug - Scanned Ceramic Coffee Mug / VESSEL)
# ---------------------------------------------------------------------------

def build_biped_hopper(out_dir: Path) -> Dict:
    t0 = time.perf_counter()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30

    cage = OrganicQuadCage()
    rx_ax = Vector((1.0, 0.0, 0.0))
    fwd_ax = Vector((0.0, -1.0, 0.0))

    # 14-ring sculpted stoneware coffee-mug vessel torso + bold flared mug-rim collar + expressive head
    rings = [
        # 0: Unglazed stoneware mug base bottom
        RingSpec(Vector((0.0, 0.00, 0.255)), rx_ax, fwd_ax, 0.160, 0.150, 0.150, 0.0, "pelvis", crease=0.72, shape_mode="mug"),
        # 1: Foot-ring pedestal step (classic ceramic mug unglazed bottom foot-lip!)
        RingSpec(Vector((0.0, 0.00, 0.310)), rx_ax, fwd_ax, 0.198, 0.188, 0.185, 0.0, "pelvis", crease=0.52, shape_mode="mug"),
        # 2: Lower cylindrical-tapered mug body wall (leg roots rows 0-1, handle bottom row 1!)
        RingSpec(Vector((0.0, -0.006, 0.405)), rx_ax, fwd_ax, 0.218, 0.208, 0.198, 0.0, "torso", shape_mode="mug"),
        # 3: Mid coffee-mug stoneware belly wall (arms extrude row 2-3!)
        RingSpec(Vector((0.0, -0.010, 0.510)), rx_ax, fwd_ax, 0.226, 0.214, 0.204, 0.0, "torso", shape_mode="mug"),
        # 4: Upper mug wall under flared glaze lip (handle top root row 3!) - crisp under-rim shadow crease!
        RingSpec(Vector((0.0, -0.010, 0.614)), rx_ax, fwd_ax, 0.224, 0.212, 0.204, 0.0, "chest", crease=0.78, shape_mode="mug"),
        # 5: BOLD FLARED MUG-RIM COLLAR outer lip swell (unmistakable mug rim silhouette!)
        RingSpec(Vector((0.0, -0.010, 0.658)), rx_ax, fwd_ax, 0.282, 0.268, 0.260, 0.0, "chest", crease=0.88, shape_mode="mug"),
        # 6: Rolled top edge of flared ceramic mug rim
        RingSpec(Vector((0.0, -0.010, 0.708)), rx_ax, fwd_ax, 0.258, 0.246, 0.238, 0.0, "chest", crease=0.84, shape_mode="mug"),
        # 7: Recessed inner mug rim / snug neck well (UV seam ring!)
        RingSpec(Vector((0.0, -0.016, 0.725)), rx_ax, fwd_ax, 0.150, 0.140, 0.135, 0.05, "neck", seam_ring=True, crease=0.55),
        # 8: Warm sculpted lower cheeks & cute stoneware lip muzzle
        RingSpec(Vector((0.0, -0.025, 0.795)), rx_ax, fwd_ax, 0.202, 0.188, 0.162, 0.18, "head"),
        # 9: Expressive mid-head orbital plane (eyes nest cleanly here!)
        RingSpec(Vector((0.0, -0.024, 0.875)), rx_ax, fwd_ax, 0.212, 0.190, 0.168, 0.20, "head"),
        # 10: Protective overhanging stoneware brow ridge crown (ears extrude row 9-10!)
        RingSpec(Vector((0.0, -0.018, 0.945)), rx_ax, fwd_ax, 0.186, 0.172, 0.156, 0.14, "head", crease=0.25),
        # 11: Upper sculpted ceramic dome (crown crest extrudes row 11!)
        RingSpec(Vector((0.0, -0.004, 1.005)), rx_ax, fwd_ax, 0.135, 0.125, 0.125, 0.06, "head"),
        # 12: Crown cap
        RingSpec(Vector((0.0, 0.002, 1.040)), rx_ax, fwd_ax, 0.078, 0.074, 0.078, 0.0, "head"),
    ]
    cage.build_loft(rings, n_seg=12)

    # Dorsal midline vertical UV seam (vert 5 on back midline)
    for i in range(len(cage.loft_rings) - 1):
        e = cage.bm.edges.get((cage.loft_rings[i][5], cage.loft_rings[i + 1][5]))
        if e:
            e.seam = True

    # Collect patch faces BEFORE extrusions (12-seg face map: 11=front, 5=back, 2=left, 8=right)
    leg_l_patch = [cage.loft_faces[0][2], cage.loft_faces[1][2]]      # 6-vert left hip
    leg_r_patch = [cage.loft_faces[0][8], cage.loft_faces[1][8]]      # 6-vert right hip
    arm_l_patch = [cage.loft_faces[3][2]]                              # 4-vert left arm on mug wall
    arm_r_patch = [cage.loft_faces[3][8]]                              # 4-vert right arm on mug wall
    handle_top_patch = [cage.loft_faces[4][5]]                         # 4-vert upper-back mug handle root
    handle_bot_patch = [cage.loft_faces[1][5]]                         # 4-vert lower-back mug handle root
    tail_patch = [cage.loft_faces[0][5]]                               # 4-vert playful ladle-spout tail under handle
    ear_l_patch = [cage.loft_faces[10][1]]                             # 4-vert left swept kiln-horn ear
    ear_r_patch = [cage.loft_faces[10][9]]                             # 4-vert right swept kiln-horn ear
    crest_patch = [cage.loft_faces[11][5]]                             # 4-vert crown glaze crest

    ax_x = Vector((1.0, 0.0, 0.0))
    ax_z = Vector((0.0, 0.0, 1.0))

    # 1. ICONIC THICK CURVED CERAMIC MUG HANDLE (True Watertight Genus-1 Semicircular Loop!)
    #    Cross-section radial vector ax_b = (0, +sin(th), +cos(th)) is strictly perpendicular
    #    to the semicircular handle tangent at every station -> plump, chunky stoneware handle!
    handle_stations = []
    for th_deg in (28.0, 58.0, 90.0, 122.0, 152.0):
        th = math.radians(th_deg)
        c = Vector((0.0, 0.220 + 0.185 * math.sin(th), 0.495 + 0.140 * math.cos(th)))
        ax_rad = Vector((0.0, math.sin(th), math.cos(th))).normalized()
        handle_stations.append((c, ax_x, ax_rad, 0.044, 0.046, 0.15))
    cage.bridge_handle(handle_top_patch, handle_bot_patch, handle_stations, region="mug_handle", long_crease=0.12)

    # 2. Sturdy Digitigrade Hopping Legs with 3-Toe Planted Stoneware Feet at Z=0.000
    for side, patch, reg, foot_reg in (
        (1.0, leg_l_patch, "leg_l", "foot_l"),
        (-1.0, leg_r_patch, "leg_r", "foot_r"),
    ):
        ax_lat = Vector((side, 0.0, 0.0))
        ax_fwd = Vector((0.0, -1.0, 0.0))
        stations = [
            (Vector((side * 0.192, -0.008, 0.275)), ax_lat, ax_fwd, 0.082, 0.095, 0.0),
            (Vector((side * 0.180, -0.044, 0.175)), ax_lat, ax_fwd, 0.066, 0.074, 0.0),
            (Vector((side * 0.172, 0.018, 0.082)), ax_lat, ax_fwd, 0.062, 0.078, 0.25),
            (Vector((side * 0.172, -0.018, 0.025)), ax_lat, ax_fwd, 0.082, 0.118, 0.35),
            (Vector((side * 0.172, -0.120, 0.025)), ax_lat, ax_z, 0.076, 0.030, 0.20),
        ]
        cage.extrude_appendage(
            patch, stations, region=reg, cap_offset=Vector((0.0, -0.038, 0.0)),
            tip_region=foot_reg, tip_rings=2,
        )

    # 3. Muscular Expressive Stoneware Forearms & Chunky Rounded Clay Paw-Mittens
    #    Keep cross-section perpendicular to arm sweep so mittens look plump & Bangboo-sturdy!
    for side, patch, reg in (
        (1.0, arm_l_patch, "arm_l"),
        (-1.0, arm_r_patch, "arm_r"),
    ):
        ax_arm_up = Vector((side * 0.48, 0.0, 0.88)).normalized()
        ax_arm_fwd = Vector((side * 0.32, -0.94, 0.0)).normalized()
        stations = [
            (Vector((side * 0.268, -0.025, 0.515)), ax_arm_fwd, ax_arm_up, 0.064, 0.066, 0.12),
            (Vector((side * 0.328, -0.060, 0.455)), ax_arm_fwd, ax_arm_up, 0.066, 0.068, 0.22),
            (Vector((side * 0.352, -0.105, 0.422)), ax_arm_fwd, ax_arm_up, 0.072, 0.072, 0.18),
        ]
        cage.extrude_appendage(
            patch, stations, region=reg, cap_offset=Vector((side * 0.020, -0.032, -0.015)),
        )

    # 4. Bold Curled Ceramic Drip-Spout Tail (emerging neatly beneath the mug handle!)
    tail_stations = [
        (Vector((0.0, 0.215, 0.265)), ax_x, Vector((0.0, 0.10, 0.99)).normalized(), 0.068, 0.062, 0.0),
        (Vector((0.0, 0.315, 0.245)), ax_x, Vector((0.0, -0.25, 0.97)).normalized(), 0.060, 0.056, 0.0),
        (Vector((0.0, 0.415, 0.290)), ax_x, Vector((0.0, -0.70, 0.71)).normalized(), 0.052, 0.048, 0.25),
        (Vector((0.0, 0.455, 0.375)), ax_x, Vector((0.0, -0.95, 0.30)).normalized(), 0.042, 0.040, 0.25),
    ]
    cage.extrude_appendage(
        tail_patch, tail_stations, region="tail", cap_offset=Vector((0.0, 0.015, 0.045)),
    )

    # 5. Swept Twin Ceramic Kiln-Horn Ears (dramatic silhouette break!)
    for side, patch, reg in (
        (1.0, ear_l_patch, "ear_l"),
        (-1.0, ear_r_patch, "ear_r"),
    ):
        ax_fwd = Vector((0.0, -1.0, 0.0))
        ax_perp = Vector((side * 0.78, 0.0, -0.62)).normalized()
        ear_stations = [
            (Vector((side * 0.210, -0.008, 0.985)), ax_fwd, ax_perp, 0.054, 0.044, 0.25),
            (Vector((side * 0.278, 0.025, 1.085)), ax_fwd, ax_perp, 0.044, 0.034, 0.35),
            (Vector((side * 0.312, 0.058, 1.155)), ax_fwd, ax_perp, 0.026, 0.020, 0.40),
        ]
        cage.extrude_appendage(
            patch, ear_stations, region=reg, cap_offset=Vector((side * 0.022, 0.022, 0.040)),
            long_crease=0.35,
        )

    # 6. Central Sculpted Glaze-Drip Crown Crest
    crest_stations = [
        (Vector((0.0, 0.052, 1.050)), ax_x, Vector((0.0, -0.80, 0.60)).normalized(), 0.040, 0.058, 0.30),
        (Vector((0.0, 0.118, 1.115)), ax_x, Vector((0.0, -0.72, 0.69)).normalized(), 0.028, 0.042, 0.35),
    ]
    cage.extrude_appendage(
        crest_patch, crest_stations, region="crest", cap_offset=Vector((0.0, 0.032, 0.028)),
        long_crease=0.35,
    )

    cage.finalize_and_recalc()

    body_mesh = bpy.data.meshes.new("BipedHopper_BodyMesh")
    cage.bm.to_mesh(body_mesh)
    cage.bm.free()

    body_obj = bpy.data.objects.new("Body", body_mesh)
    bpy.context.scene.collection.objects.link(body_obj)

    subsurf = body_obj.modifiers.new("Subsurf", "SUBSURF")
    subsurf.levels = 2
    subsurf.render_levels = 2
    subsurf.boundary_smooth = "ALL"

    bpy.ops.object.select_all(action="DESELECT")
    body_obj.select_set(True)
    bpy.context.view_layer.objects.active = body_obj
    bpy.ops.object.modifier_apply(modifier="Subsurf")

    # Post-Subdivision Ceramic Vessel & Living Anatomy Sculpt Pass
    # Recessed eyes nested cleanly under sculpted stoneware brow lip (>=92% Hero 3/4 visibility, ZERO bug eyes!)
    eye_center_l = Vector((0.102, -0.171, 0.875))
    eye_radius = (0.045, 0.022, 0.046)

    for v in body_mesh.vertices:
        p = v.co.copy()
        ax = abs(p.x)
        r_cyl = math.hypot(p.x, p.y)

        # 1. Crisp pottery wheel-thrown horizontal ribs on raw mug cylinder wall + sharp under-rim shadow groove!
        if 0.33 < p.z < 0.645 and r_cyl > 0.16 and p.y < 0.24:
            w_wall = smoothstep(0.33, 0.38, p.z) * smoothstep(0.62, 0.56, p.z) * smoothstep(0.24, 0.16, p.y)
            rib = math.sin(p.z * 115.0) * 0.0040 * w_wall
            # Crisp ceramic under-rim overhang shadow undercut right beneath the flared glazed lip!
            undercut = -0.0085 * math.exp(-((p.z - 0.624) / 0.014) ** 2) * smoothstep(0.24, 0.17, p.y)
            p.x += (p.x / max(r_cyl, 1e-4)) * (rib + undercut)
            p.y += (p.y / max(r_cyl, 1e-4)) * (rib + undercut)

        # 2. Crisp sculpted asymmetric RIM CHIP detail on the upper-left-front mug collar!
        chip_center = Vector((0.185, -0.182, 0.696))
        d_chip = (p - chip_center).length
        if d_chip < 0.062:
            w_chip = smoothstep(0.062, 0.012, d_chip)
            p.z -= 0.032 * w_chip
            p.x -= 0.020 * w_chip
            p.y += 0.020 * w_chip

        # 3. Hand-dipped ceramic glaze drip-bead ridge wrapping unevenly around upper mug wall
        ang_cyl = math.atan2(p.x, -p.y)
        drip_z = 0.545 + 0.028 * math.sin(ang_cyl * 4.0 + 0.6) + 0.016 * math.cos(ang_cyl * 7.0)
        if 0.48 < p.z < 0.62 and p.y < 0.23:
            drip_band = math.exp(-((p.z - drip_z) / 0.013) ** 2) * smoothstep(0.23, 0.17, p.y)
            if r_cyl > 0.15:
                p.x += (p.x / r_cyl) * 0.011 * drip_band
                p.y += (p.y / r_cyl) * 0.011 * drip_band

        # 4. Expressive sculpted snout/muzzle bevel & rounded cheeks
        d_snout = math.sqrt((p.x / 0.090) ** 2 + ((p.y + 0.185) / 0.075) ** 2 + ((p.z - 0.805) / 0.048) ** 2)
        if d_snout < 1.0 and p.y < -0.07:
            w = smoothstep(1.0, 0.0, d_snout)
            p.y -= 0.022 * w
            p.z -= 0.004 * w

        d_cheek = math.sqrt(((ax - 0.156) / 0.072) ** 2 + ((p.y + 0.125) / 0.075) ** 2 + ((p.z - 0.805) / 0.056) ** 2)
        if d_cheek < 1.0:
            w = smoothstep(1.0, 0.0, d_cheek)
            p.x += math.copysign(0.018 * w, p.x)
            p.y -= 0.010 * w

        # 5. Deeply recessed sculpted eye socket orbits + bold overhanging ceramic brow lip
        d_orb = math.sqrt(((ax - eye_center_l.x) / 0.060) ** 2 + ((p.z - eye_center_l.z) / 0.060) ** 2)
        if d_orb < 1.0 and p.y < -0.08:
            w = smoothstep(1.0, 0.0, d_orb)
            p.y += 0.030 * w

        brow_z = eye_center_l.z + 0.064 - 0.009 * ((ax - eye_center_l.x) / 0.058) ** 2
        d_brow = math.sqrt(((ax - eye_center_l.x) / 0.074) ** 2 + ((p.z - brow_z) / 0.026) ** 2)
        if d_brow < 1.0 and p.y < -0.07:
            w = smoothstep(1.0, 0.0, d_brow)
            p.y -= 0.022 * w
            p.z += 0.009 * w

        # Subtle inner-ear concavity on kiln-horn ears
        if p.z > 0.96 and p.y < 0.02 and ax > 0.18:
            d_ear_in = math.sqrt(((ax - 0.245) / 0.052) ** 2 + ((p.z - 1.055) / 0.065) ** 2)
            if d_ear_in < 1.0:
                p.y += 0.012 * smoothstep(1.0, 0.0, d_ear_in)

        # 6. Flat planted 3-toe feet resting at exact Z = 0.000
        if p.z < 0.048:
            if p.z < 0.022:
                p.z = max(0.0, p.z * 0.10)
            if p.y < -0.085 and p.z < 0.044:
                # Carve 2 distinct grooves between 3 sculpted toes
                t_local = ax - 0.172
                g1 = math.exp(-((t_local - 0.026) / 0.011) ** 2)
                g2 = math.exp(-((t_local + 0.026) / 0.011) ** 2)
                w_toe = smoothstep(-0.085, -0.145, p.y)
                p.y += 0.016 * (g1 + g2) * w_toe
                p.z -= 0.004 * (g1 + g2) * w_toe

        v.co = p

    min_z = min(v.co.z for v in body_mesh.vertices)
    if abs(min_z) > 1e-6:
        for v in body_mesh.vertices:
            v.co.z -= min_z
        eye_center_l = Vector((eye_center_l.x, eye_center_l.y, eye_center_l.z - min_z))

    for poly in body_mesh.polygons:
        poly.use_smooth = True
    body_mesh.update()

    unwrap_and_pack_uv0(body_obj, margin=0.012)

    # 4-Channel Vertex Colors:
    #   B = Crisp hand-dipped cream-glaze upper rim/handle/ears/crest vs raw unglazed terracotta mug wall
    #   A = Selective gloss (1.0 on dipped glaze upper mug band, handle, horn tips, claws; 0.0 matte unglazed clay!)
    def biped_accent(co: Vector, _n: Vector) -> float:
        ang = math.atan2(co.x, -co.y)
        drip_z = 0.545 + 0.028 * math.sin(ang * 4.0 + 0.6) + 0.016 * math.cos(ang * 7.0)
        dipped_upper = smoothstep(drip_z - 0.012, drip_z + 0.012, co.z) * smoothstep(0.75, 0.71, co.z)
        mug_handle_glaze = smoothstep(0.24, 0.30, co.y) * smoothstep(0.34, 0.42, co.z)
        ear_crest = smoothstep(0.98, 1.07, co.z)
        paw_cuffs = smoothstep(0.32, 0.36, abs(co.x)) * smoothstep(0.50, 0.43, co.z)
        tail_tip = smoothstep(0.36, 0.44, co.y) * smoothstep(0.27, 0.36, co.z)
        claw_tips = smoothstep(0.048, 0.020, co.z) * smoothstep(-0.07, -0.13, co.y)
        return max(dipped_upper, mug_handle_glaze * 0.94, ear_crest, paw_cuffs * 0.85, tail_tip, claw_tips * 0.85)

    def biped_spec(co: Vector, _n: Vector) -> float:
        ang = math.atan2(co.x, -co.y)
        drip_z = 0.545 + 0.024 * math.sin(ang * 4.0 + 0.6) + 0.014 * math.cos(ang * 7.0)
        # Dipped satin-gloss glaze upper mug collar & rim + mug handle + glossy horn tips/claws!
        # Lower mug wall, legs, feet & head cheeks stay raw unglazed matte clay (A = 0.0)!
        dipped_glaze = smoothstep(drip_z - 0.015, drip_z + 0.015, co.z) * smoothstep(0.75, 0.70, co.z)
        handle_glaze = smoothstep(0.25, 0.32, co.y) * smoothstep(0.35, 0.44, co.z)
        horn_tips = smoothstep(1.02, 1.10, co.z)
        claws = smoothstep(0.042, 0.018, co.z) * smoothstep(-0.09, -0.14, co.y)
        tail_glaze = smoothstep(0.38, 0.45, co.y) * smoothstep(0.30, 0.38, co.z)
        return max(dipped_glaze, handle_glaze * 0.90, horn_tips, claws, tail_glaze * 0.85)

    bake_vertex_colors(body_mesh, biped_accent, biped_spec, ao_samples=36, ao_distance=0.42, smooth_rg=0.18)

    body_mat = create_body_material(
        "Mat_Body_BipedHopper",
        primary_rgb=(0.76, 0.34, 0.21),      # Raw unglazed matte terracotta clay
        secondary_rgb=(0.93, 0.86, 0.74),    # Warm hand-dipped cream kiln glaze
        matte_roughness=0.82,
        spec_roughness=0.22,
        matte_metallic=0.0,
        spec_metallic=0.04,
        shadow_tint_rgb=(0.45, 0.19, 0.12),
        coat_on_spec=0.38,
    )
    body_mesh.materials.append(body_mat)

    eye_img = create_stylized_eye_image(
        "Tex_Eyes_BipedHopper",
        iris_inner_rgb=(0.98, 0.68, 0.18),
        iris_outer_rgb=(0.54, 0.18, 0.06),
        pupil_style="round",
        size=256,
    )
    eye_mat = create_eye_material("Mat_Eyes_BipedHopper", eye_img, emission_strength=0.14)

    eyes_obj = build_eyes_mesh(
        "Eyes",
        eye_center_l=eye_center_l,
        eye_radius=eye_radius,
        eye_yaw_rad=math.radians(20.0),
        eye_pitch_rad=math.radians(-3.0),
        eye_mat=eye_mat,
        back_flatten=0.32,
    )

    z_off = -min_z
    bone_defs = [
        ("Root", None, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.16)), True),
        ("Pelvis", "Root", Vector((0.0, 0.00, 0.34 + z_off)), Vector((0.0, -0.008, 0.46 + z_off)), True),
        ("Spine", "Pelvis", Vector((0.0, -0.008, 0.46 + z_off)), Vector((0.0, -0.010, 0.58 + z_off)), True),
        ("Chest", "Spine", Vector((0.0, -0.010, 0.58 + z_off)), Vector((0.0, -0.014, 0.71 + z_off)), True),
        ("Neck", "Chest", Vector((0.0, -0.014, 0.71 + z_off)), Vector((0.0, -0.020, 0.77 + z_off)), True),
        ("Head", "Neck", Vector((0.0, -0.020, 0.77 + z_off)), Vector((0.0, -0.016, 1.00 + z_off)), True),
        ("Eye_L", "Head", eye_center_l, eye_center_l + Vector((0.0, -0.055, 0.0)), True),
        ("Eye_R", "Head", Vector((-eye_center_l.x, eye_center_l.y, eye_center_l.z)),
         Vector((-eye_center_l.x, eye_center_l.y - 0.055, eye_center_l.z)), True),
        ("Ear_L", "Head", Vector((0.185, -0.008, 0.96 + z_off)), Vector((0.315, 0.06, 1.16 + z_off)), True),
        ("Ear_R", "Head", Vector((-0.185, -0.008, 0.96 + z_off)), Vector((-0.315, 0.06, 1.16 + z_off)), True),
        # Arms
        ("Arm_L_Upper", "Chest", Vector((0.22, -0.02, 0.54 + z_off)), Vector((0.30, -0.055, 0.48 + z_off)), True),
        ("Arm_L_Lower", "Arm_L_Upper", Vector((0.30, -0.055, 0.48 + z_off)), Vector((0.35, -0.10, 0.44 + z_off)), True),
        ("Arm_L_Hand", "Arm_L_Lower", Vector((0.35, -0.10, 0.44 + z_off)), Vector((0.38, -0.16, 0.41 + z_off)), True),
        ("Arm_R_Upper", "Chest", Vector((-0.22, -0.02, 0.54 + z_off)), Vector((-0.30, -0.055, 0.48 + z_off)), True),
        ("Arm_R_Lower", "Arm_R_Upper", Vector((-0.30, -0.055, 0.48 + z_off)), Vector((-0.35, -0.10, 0.44 + z_off)), True),
        ("Arm_R_Hand", "Arm_R_Lower", Vector((-0.35, -0.10, 0.44 + z_off)), Vector((-0.38, -0.16, 0.41 + z_off)), True),
        # Hopping Legs
        ("Leg_L_Upper", "Pelvis", Vector((0.165, -0.005, 0.31 + z_off)), Vector((0.180, -0.044, 0.175 + z_off)), True),
        ("Leg_L_Lower", "Leg_L_Upper", Vector((0.180, -0.044, 0.175 + z_off)), Vector((0.172, 0.014, 0.055 + z_off)), True),
        ("Leg_L_Foot", "Leg_L_Lower", Vector((0.172, 0.014, 0.055 + z_off)), Vector((0.172, -0.135, 0.025 + z_off)), True),
        ("Leg_R_Upper", "Pelvis", Vector((-0.165, -0.005, 0.31 + z_off)), Vector((-0.180, -0.044, 0.175 + z_off)), True),
        ("Leg_R_Lower", "Leg_R_Upper", Vector((-0.180, -0.044, 0.175 + z_off)), Vector((-0.172, 0.014, 0.055 + z_off)), True),
        ("Leg_R_Foot", "Leg_R_Lower", Vector((-0.172, 0.014, 0.055 + z_off)), Vector((-0.172, -0.135, 0.025 + z_off)), True),
        # Curled Spout Tail
        ("Tail_01", "Pelvis", Vector((0.0, 0.18, 0.27 + z_off)), Vector((0.0, 0.31, 0.25 + z_off)), True),
        ("Tail_02", "Tail_01", Vector((0.0, 0.31, 0.25 + z_off)), Vector((0.0, 0.42, 0.29 + z_off)), True),
        ("Tail_03", "Tail_02", Vector((0.0, 0.42, 0.29 + z_off)), Vector((0.0, 0.46, 0.40 + z_off)), True),
        # Non-Deforming Modular Sockets (aligned cleanly along part +Z -> glTF +Y!)
        ("Socket_Head_Crest", "Head", Vector((0.0, 0.02, 1.03 + z_off)), Vector((0.0, 0.02, 1.15 + z_off)), False),
        ("Socket_Back_Shell", "Chest", Vector((0.0, 0.24, 0.68 + z_off)), Vector((0.0, 0.34, 0.72 + z_off)), False),
        ("Socket_Torso_Shell", "Chest", Vector((0.0, -0.01, 0.54 + z_off)), Vector((0.0, -0.01, 0.66 + z_off)), False),
        ("Socket_Tail_Tip", "Tail_03", Vector((0.0, 0.46, 0.40 + z_off)), Vector((0.0, 0.47, 0.51 + z_off)), False),
    ]
    arm_obj = build_armature("Armature", bone_defs)

    bone_capsules: Dict[str, Tuple[Vector, Vector, float, str]] = {}
    fam_map = {
        "Pelvis": ("core", 0.16),
        "Spine": ("core", 0.18),
        "Chest": ("core", 0.18),
        "Neck": ("core", 0.11),
        "Head": ("head", 0.165),
        "Ear_L": ("ear_l", 0.075),
        "Ear_R": ("ear_r", 0.075),
        "Arm_L_Upper": ("arm_l", 0.080),
        "Arm_L_Lower": ("arm_l", 0.070),
        "Arm_L_Hand": ("arm_l", 0.065),
        "Arm_R_Upper": ("arm_r", 0.080),
        "Arm_R_Lower": ("arm_r", 0.070),
        "Arm_R_Hand": ("arm_r", 0.065),
        "Leg_L_Upper": ("leg_l", 0.095),
        "Leg_L_Lower": ("leg_l", 0.082),
        "Leg_L_Foot": ("leg_l", 0.095),
        "Leg_R_Upper": ("leg_r", 0.095),
        "Leg_R_Lower": ("leg_r", 0.082),
        "Leg_R_Foot": ("leg_r", 0.095),
        "Tail_01": ("tail", 0.088),
        "Tail_02": ("tail", 0.078),
        "Tail_03": ("tail", 0.070),
    }
    for bname, _p, head, tail, use_def in bone_defs:
        if use_def and bname in fam_map:
            bfam, rad = fam_map[bname]
            bone_capsules[bname] = (head, tail, rad, bfam)

    def biped_region_fn(p: Vector) -> str:
        # Mug handle stays cleanly on core (Spine/Chest) while tail below z=0.33 goes to tail!
        if p.y > 0.21 and p.z < 0.330 + z_off:
            return "tail"
        if p.y > 0.22 and p.z >= 0.330 + z_off:
            return "handle"
        if p.z > 0.74 + z_off:
            return "head_l" if p.x >= 0 else "head_r"
        if p.z < 0.29 + z_off:
            return "lower_l" if p.x >= 0 else "lower_r"
        return "upper_l" if p.x >= 0 else "upper_r"

    allowed_fams = {
        "handle": ("core",),
        "upper_l": ("core", "arm_l", "head"),
        "upper_r": ("core", "arm_r", "head"),
        "head_l": ("head", "core", "ear_l"),
        "head_r": ("head", "core", "ear_r"),
        "lower_l": ("leg_l", "core", "tail"),
        "lower_r": ("leg_r", "core", "tail"),
        "tail": ("tail", "core"),
    }

    assign_smooth_skin_weights(body_obj, arm_obj, bone_capsules, biped_region_fn, allowed_fams, smooth_iters=8)

    for mesh_obj in (body_obj, eyes_obj):
        mesh_obj.parent = arm_obj
        mod = mesh_obj.modifiers.new("Armature", "ARMATURE")
        mod.object = arm_obj

    # 8 Synchronized Shape Keys (smooth bounded ramps, max stretch <= 2.05x!)
    head_pivot = Vector((0.0, -0.020, 0.77 + z_off))
    torso_center = Vector((0.0, -0.010, 0.50 + z_off))

    for mesh_obj in (body_obj, eyes_obj):
        is_eyes = (mesh_obj is eyes_obj)
        mesh_obj.shape_key_add(name="Basis", from_mix=False)
        basis_coords = [v.co.copy() for v in mesh_obj.data.vertices]

        for sk_name in ALL_SHAPE_KEYS:
            sk = mesh_obj.shape_key_add(name=sk_name, from_mix=False)
            for vi, base_p in enumerate(basis_coords):
                p = base_p.copy()
                ax = abs(p.x)

                if sk_name == "torso_roundness":
                    if not is_eyes:
                        wt = smoothstep(0.25 + z_off, 0.42 + z_off, p.z) * smoothstep(0.75 + z_off, 0.58 + z_off, p.z)
                        w_not_tail = smoothstep(0.32, 0.18, p.y)
                        w = wt * w_not_tail
                        p.x *= (1.0 + 0.18 * w)
                        p.y = torso_center.y + (p.y - torso_center.y) * (1.0 + 0.16 * w)

                elif sk_name == "torso_elongation":
                    dz_torso = 0.068
                    if p.z <= 0.30 + z_off:
                        dz = 0.0
                    elif p.z >= 0.70 + z_off:
                        dz = dz_torso
                    else:
                        dz = dz_torso * smoothstep(0.30 + z_off, 0.70 + z_off, p.z)
                    p.z += dz

                elif sk_name == "limb_length_ratio":
                    dz_leg = 0.068
                    if p.z <= 0.042:
                        dz = 0.0
                    elif p.z >= 0.30 + z_off:
                        dz = dz_leg
                    else:
                        dz = dz_leg * smoothstep(0.042, 0.30 + z_off, p.z)
                    p.z += dz

                elif sk_name == "head_scale_ratio":
                    wh = 1.0 if is_eyes else smoothstep(0.70 + z_off, 0.80 + z_off, p.z)
                    scale = 1.0 + 0.14 * wh
                    p = head_pivot + (p - head_pivot) * scale

                elif sk_name == "crest_prominence":
                    if not is_eyes:
                        w_crest = smoothstep(0.92 + z_off, 1.12 + z_off, p.z)
                        w_handle = smoothstep(0.24, 0.36, p.y) * smoothstep(0.34 + z_off, 0.44 + z_off, p.z) * smoothstep(0.68 + z_off, 0.58 + z_off, p.z)
                        p.z += 0.042 * w_crest
                        p.y += 0.026 * w_crest + 0.032 * w_handle
                        p.x += math.copysign(0.018 * w_crest * smoothstep(0.14, 0.28, ax), p.x)

                elif sk_name == "tail_volume":
                    if not is_eyes:
                        w_tail = smoothstep(0.20, 0.34, p.y) * smoothstep(0.38 + z_off, 0.30 + z_off, p.z)
                        p.x *= (1.0 + 0.24 * w_tail)
                        p.y += 0.026 * w_tail
                        p.z += 0.016 * w_tail

                elif sk_name == "face_blink":
                    if is_eyes:
                        c_eye = Vector((math.copysign(eye_center_l.x, p.x), eye_center_l.y, eye_center_l.z))
                        p.z = c_eye.z + (p.z - c_eye.z) * 0.38
                        p.y += 0.005
                    else:
                        d_upper = math.sqrt(((ax - eye_center_l.x) / 0.072) ** 2 + ((p.z - (eye_center_l.z + 0.052)) / 0.052) ** 2)
                        if d_upper < 1.0 and p.y < -0.09:
                            w = smoothstep(1.0, 0.0, d_upper)
                            p.z -= 0.015 * w
                            p.y -= 0.006 * w
                        d_lower = math.sqrt(((ax - eye_center_l.x) / 0.068) ** 2 + ((p.z - (eye_center_l.z - 0.044)) / 0.046) ** 2)
                        if d_lower < 1.0 and p.y < -0.09:
                            w = smoothstep(1.0, 0.0, d_lower)
                            p.z += 0.009 * w

                elif sk_name == "face_fierce":
                    if is_eyes:
                        c_eye = Vector((math.copysign(eye_center_l.x, p.x), eye_center_l.y, eye_center_l.z))
                        p.z = c_eye.z + (p.z - c_eye.z) * 0.85
                    else:
                        d_brow = math.sqrt(((ax - eye_center_l.x) / 0.086) ** 2 + ((p.z - (eye_center_l.z + 0.060)) / 0.048) ** 2)
                        if d_brow < 1.0 and p.y < -0.08:
                            w = smoothstep(1.0, 0.0, d_brow)
                            t_in = clamp((eye_center_l.x - ax) / 0.064, -1.0, 1.0)
                            p.z -= 0.012 * w * t_in + 0.004 * w
                            p.y -= 0.008 * w

                sk.data[vi].co = p

    # 5 Canonical NLA Animations
    author_action_on_nla(arm_obj, "Idle_Breath", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0))
            for b in ("Pelvis", "Spine", "Chest", "Head", "Ear_L", "Ear_R", "Arm_L_Upper", "Arm_R_Upper", "Tail_01", "Tail_02")},
        30: {
            "Pelvis": ((0.0, 0.0, 0.016), (2.0, 0.0, 0.0)),
            "Spine": (None, (-2.5, 0.0, 0.0)),
            "Chest": (None, (-3.0, 0.0, 0.0)),
            "Head": (None, (4.0, 3.0, 2.0)),
            "Ear_L": (None, (0.0, 6.0, 0.0)),
            "Ear_R": (None, (0.0, -6.0, 0.0)),
            "Arm_L_Upper": (None, (0.0, -5.0, 4.0)),
            "Arm_R_Upper": (None, (0.0, 5.0, -4.0)),
            "Tail_01": (None, (6.0, 0.0, 8.0)),
            "Tail_02": (None, (8.0, 0.0, 10.0)),
        },
        60: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0))
             for b in ("Pelvis", "Spine", "Chest", "Head", "Ear_L", "Ear_R", "Arm_L_Upper", "Arm_R_Upper", "Tail_01", "Tail_02")},
    })

    author_action_on_nla(arm_obj, "Walk_Cycle", {
        1: {
            "Pelvis": ((0.0, 0.0, 0.0), (4.0, 3.5, 0.0)),
            "Spine": (None, (3.0, -2.5, 0.0)),
            "Head": (None, (-4.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_L_Lower": (None, (14.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (15.0, 0.0, 0.0)),
            "Leg_R_Lower": (None, (11.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (12.0, 0.0, -7.0)),
            "Arm_R_Upper": (None, (-12.0, 0.0, -7.0)),
            "Tail_01": (None, (5.0, 0.0, -10.0)),
            "Tail_02": (None, (6.0, 0.0, -10.0)),
        },
        9: {
            "Pelvis": ((0.0, 0.0, 0.030), (5.0, 0.0, 0.0)),
            "Spine": (None, (2.5, 0.0, 0.0)),
            "Head": (None, (-5.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (0.0, 0.0, 0.0)),
            "Leg_L_Lower": (None, (4.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (-10.0, 0.0, 0.0)),
            "Leg_R_Lower": (None, (20.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (0.0, 0.0, 0.0)),
            "Arm_R_Upper": (None, (0.0, 0.0, 0.0)),
            "Tail_01": (None, (-4.0, 0.0, 0.0)),
            "Tail_02": (None, (-6.0, 0.0, 0.0)),
        },
        17: {
            "Pelvis": ((0.0, 0.0, 0.0), (4.0, -3.5, 0.0)),
            "Spine": (None, (3.0, 2.5, 0.0)),
            "Head": (None, (-4.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (15.0, 0.0, 0.0)),
            "Leg_L_Lower": (None, (11.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_R_Lower": (None, (14.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (-12.0, 0.0, 7.0)),
            "Arm_R_Upper": (None, (12.0, 0.0, 7.0)),
            "Tail_01": (None, (5.0, 0.0, 10.0)),
            "Tail_02": (None, (6.0, 0.0, 10.0)),
        },
        25: {
            "Pelvis": ((0.0, 0.0, 0.030), (5.0, 0.0, 0.0)),
            "Spine": (None, (2.5, 0.0, 0.0)),
            "Head": (None, (-5.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (-10.0, 0.0, 0.0)),
            "Leg_L_Lower": (None, (20.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (0.0, 0.0, 0.0)),
            "Leg_R_Lower": (None, (4.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (0.0, 0.0, 0.0)),
            "Arm_R_Upper": (None, (0.0, 0.0, 0.0)),
            "Tail_01": (None, (-4.0, 0.0, 0.0)),
            "Tail_02": (None, (-6.0, 0.0, 0.0)),
        },
        33: {
            "Pelvis": ((0.0, 0.0, 0.0), (4.0, 3.5, 0.0)),
            "Spine": (None, (3.0, -2.5, 0.0)),
            "Head": (None, (-4.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_L_Lower": (None, (14.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (15.0, 0.0, 0.0)),
            "Leg_R_Lower": (None, (11.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (12.0, 0.0, -7.0)),
            "Arm_R_Upper": (None, (-12.0, 0.0, -7.0)),
            "Tail_01": (None, (5.0, 0.0, -10.0)),
            "Tail_02": (None, (6.0, 0.0, -10.0)),
        },
    })

    atk_bones = ("Pelvis", "Spine", "Chest", "Head", "Ear_L", "Ear_R", "Arm_L_Upper", "Arm_R_Upper", "Leg_L_Upper", "Leg_R_Upper", "Tail_01")
    author_action_on_nla(arm_obj, "Attack_Strike", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in atk_bones},
        9: {
            "Pelvis": ((0.0, 0.04, -0.038), (-9.0, 0.0, 0.0)),
            "Spine": (None, (-8.0, 0.0, 0.0)),
            "Chest": (None, (-7.0, 0.0, 0.0)),
            "Head": (None, (10.0, 0.0, 0.0)),
            "Ear_L": (None, (10.0, 0.0, 8.0)),
            "Ear_R": (None, (10.0, 0.0, -8.0)),
            "Arm_L_Upper": (None, (0.0, -14.0, 16.0)),
            "Arm_R_Upper": (None, (0.0, 14.0, -16.0)),
            "Leg_L_Upper": (None, (-12.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (-12.0, 0.0, 0.0)),
            "Tail_01": (None, (-12.0, 0.0, 0.0)),
        },
        16: {
            "Pelvis": ((0.0, -0.075, 0.018), (14.0, 0.0, 0.0)),
            "Spine": (None, (12.0, 0.0, 0.0)),
            "Chest": (None, (12.0, 0.0, 0.0)),
            "Head": (None, (-14.0, 0.0, 0.0)),
            "Ear_L": (None, (-12.0, -6.0, 12.0)),
            "Ear_R": (None, (-12.0, 6.0, -12.0)),
            "Arm_L_Upper": (None, (14.0, 8.0, -16.0)),
            "Arm_R_Upper": (None, (14.0, -8.0, 16.0)),
            "Leg_L_Upper": (None, (14.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (14.0, 0.0, 0.0)),
            "Tail_01": (None, (18.0, 0.0, 0.0)),
        },
        30: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in atk_bones},
    })

    hit_bones = ("Pelvis", "Spine", "Head", "Ear_L", "Ear_R", "Arm_L_Upper", "Arm_R_Upper")
    author_action_on_nla(arm_obj, "Hit_React", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in hit_bones},
        7: {
            "Pelvis": ((0.0, 0.06, -0.02), (-13.0, 0.0, 4.0)),
            "Spine": (None, (-10.0, 0.0, -4.0)),
            "Head": (None, (-14.0, 6.0, 0.0)),
            "Ear_L": (None, (14.0, -10.0, 0.0)),
            "Ear_R": (None, (14.0, 10.0, 0.0)),
            "Arm_L_Upper": (None, (-14.0, -12.0, 10.0)),
            "Arm_R_Upper": (None, (-14.0, 12.0, -10.0)),
        },
        24: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in hit_bones},
    })

    sq_bones = ("Pelvis", "Spine", "Chest", "Head", "Leg_L_Upper", "Leg_L_Lower", "Leg_L_Foot", "Leg_R_Upper", "Leg_R_Lower", "Leg_R_Foot", "Arm_L_Upper", "Arm_R_Upper", "Tail_01", "Tail_02")
    author_action_on_nla(arm_obj, "Stress_Squat", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in sq_bones},
        15: {
            "Pelvis": ((0.0, 0.012, -0.082), (12.0, 0.0, 0.0)),
            "Spine": (None, (10.0, 0.0, 0.0)),
            "Chest": (None, (10.0, 0.0, 0.0)),
            "Head": (None, (-20.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (-30.0, 0.0, -5.0)),
            "Leg_L_Lower": (None, (40.0, 0.0, 0.0)),
            "Leg_L_Foot": (None, (-15.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (-30.0, 0.0, 5.0)),
            "Leg_R_Lower": (None, (40.0, 0.0, 0.0)),
            "Leg_R_Foot": (None, (-15.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (14.0, -10.0, -8.0)),
            "Arm_R_Upper": (None, (14.0, 10.0, 8.0)),
            "Tail_01": (None, (16.0, 0.0, 0.0)),
            "Tail_02": (None, (14.0, 0.0, 0.0)),
        },
        30: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in sq_bones},
    })

    collider_entry = compute_colliders_metadata(
        archetype="biped_hopper",
        arm_obj=arm_obj,
        meshes=[body_obj, eyes_obj],
        foot_bones=[
            ("Leg_L_Foot", Vector((0.172, -0.025, 0.0)), 0.125),
            ("Leg_R_Foot", Vector((-0.172, -0.025, 0.0)), 0.125),
        ],
        head_radius=0.195,
        torso_radius=0.245,
        pelvis_radius=0.205,
    )

    glb_path = out_dir / "biped_hopper_template.glb"
    usdz_path = out_dir / "biped_hopper_template.usdz"
    turnaround_path = out_dir / "biped_hopper_turnaround.png"
    export_archetype_assets(arm_obj, [body_obj, eyes_obj], glb_path, usdz_path, turnaround_path)

    return {
        "archetype": "biped_hopper",
        "glb": str(glb_path),
        "usdz": str(usdz_path),
        "turnaround": str(turnaround_path),
        "build_time_ms": round((time.perf_counter() - t0) * 1000.0, 1),
        "colliders": collider_entry,
    }


# ---------------------------------------------------------------------------
# Archetype 1B: biped_neutral (Clean Neutral Biped Chassis for Compounding Species Shells)
# ---------------------------------------------------------------------------

def build_biped_neutral(out_dir: Path) -> Dict:
    """
    Clean neutral biped host rig sharing the EXACT canonical `biped_hopper` 29-bone
    skeleton, socket empties, recessed eyes, articulated hopping legs/feet, expressive
    arms, 8 shape keys, and 5 NLA clips - ONLY with a sleek compact rounded satin
    torso chassis and ZERO mug rim flare, ZERO ceramic mug wall, and ZERO C-handle!
    Used automatically by custom Compounding Species Object-DNA shell bipeds (Shutterhop,
    Tockwind, Strumhollow, Verdelume, and future scanned biped species).
    """
    t0 = time.perf_counter()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30

    cage = OrganicQuadCage()
    rx_ax = Vector((1.0, 0.0, 0.0))
    fwd_ax = Vector((0.0, -1.0, 0.0))

    # 12-ring sleek, compact rounded satin teardrop torso + expressive head (ZERO mug rim or wall!)
    rings = [
        # 0: Smooth rounded pelvis base (NO stepped mug foot-ring)
        RingSpec(Vector((0.0, 0.00, 0.260)), rx_ax, fwd_ax, 0.148, 0.138, 0.138, 0.10, "pelvis"),
        # 1: Compact rounded hips (leg roots rows 0-1, tail root row 0!)
        RingSpec(Vector((0.0, -0.004, 0.325)), rx_ax, fwd_ax, 0.180, 0.166, 0.158, 0.12, "pelvis"),
        # 2: Sleek lower/mid torso belly (compact silhouette so back shells hug flush!)
        RingSpec(Vector((0.0, -0.008, 0.415)), rx_ax, fwd_ax, 0.188, 0.174, 0.162, 0.12, "torso"),
        # 3: Gently tapered mid-chest (arms extrude row 3!)
        RingSpec(Vector((0.0, -0.010, 0.515)), rx_ax, fwd_ax, 0.180, 0.166, 0.154, 0.10, "torso"),
        # 4: Sleek contoured upper shoulders (smoothly curving inward, ZERO mug flare!)
        RingSpec(Vector((0.0, -0.012, 0.605)), rx_ax, fwd_ax, 0.162, 0.150, 0.140, 0.08, "chest"),
        # 5: Clean collarless upper chest taper
        RingSpec(Vector((0.0, -0.014, 0.668)), rx_ax, fwd_ax, 0.142, 0.132, 0.124, 0.06, "chest"),
        # 6: Snug organic neck ring (UV seam ring!)
        RingSpec(Vector((0.0, -0.016, 0.720)), rx_ax, fwd_ax, 0.128, 0.120, 0.116, 0.05, "neck", seam_ring=True),
        # 7: Warm sculpted lower cheeks & cute expressive muzzle
        RingSpec(Vector((0.0, -0.025, 0.795)), rx_ax, fwd_ax, 0.200, 0.186, 0.160, 0.18, "head"),
        # 8: Expressive mid-head orbital plane (eyes nest cleanly here!)
        RingSpec(Vector((0.0, -0.024, 0.875)), rx_ax, fwd_ax, 0.210, 0.188, 0.166, 0.20, "head"),
        # 9: Protective overhanging brow ridge crown (ears extrude row 9!)
        RingSpec(Vector((0.0, -0.018, 0.945)), rx_ax, fwd_ax, 0.184, 0.170, 0.154, 0.14, "head", crease=0.22),
        # 10: Upper sculpted head dome (sleek crown crest extrudes row 10!)
        RingSpec(Vector((0.0, -0.004, 1.005)), rx_ax, fwd_ax, 0.134, 0.124, 0.124, 0.06, "head"),
        # 11: Crown cap
        RingSpec(Vector((0.0, 0.002, 1.040)), rx_ax, fwd_ax, 0.078, 0.074, 0.078, 0.0, "head"),
    ]
    cage.build_loft(rings, n_seg=12)

    # Dorsal midline vertical UV seam (vert 5 on back midline)
    for i in range(len(cage.loft_rings) - 1):
        e = cage.bm.edges.get((cage.loft_rings[i][5], cage.loft_rings[i + 1][5]))
        if e:
            e.seam = True

    # Collect patch faces BEFORE extrusions (12-seg face map: 11=front, 5=back, 2=left, 8=right)
    # ZERO mug handle patches!
    leg_l_patch = [cage.loft_faces[0][2], cage.loft_faces[1][2]]      # 6-vert left hip
    leg_r_patch = [cage.loft_faces[0][8], cage.loft_faces[1][8]]      # 6-vert right hip
    arm_l_patch = [cage.loft_faces[3][2]]                              # 4-vert left arm on sleek shoulder
    arm_r_patch = [cage.loft_faces[3][8]]                              # 4-vert right arm on sleek shoulder
    tail_patch = [cage.loft_faces[0][5]]                               # 4-vert expressive curled tail
    ear_l_patch = [cage.loft_faces[9][1]]                              # 4-vert left alert swept ear
    ear_r_patch = [cage.loft_faces[9][9]]                              # 4-vert right alert swept ear
    crest_patch = [cage.loft_faces[10][5]]                             # 4-vert sleek low-profile crown tuft

    ax_x = Vector((1.0, 0.0, 0.0))
    ax_z = Vector((0.0, 0.0, 1.0))

    # 1. Articulated Muscular Digitigrade Hopping Legs with Planted 3-Toe Feet at Z=0.000
    for side, patch, reg, foot_reg in (
        (1.0, leg_l_patch, "leg_l", "foot_l"),
        (-1.0, leg_r_patch, "leg_r", "foot_r"),
    ):
        ax_lat = Vector((side, 0.0, 0.0))
        ax_fwd = Vector((0.0, -1.0, 0.0))
        stations = [
            (Vector((side * 0.184, -0.008, 0.275)), ax_lat, ax_fwd, 0.080, 0.092, 0.0),
            (Vector((side * 0.176, -0.044, 0.175)), ax_lat, ax_fwd, 0.065, 0.072, 0.0),
            (Vector((side * 0.170, 0.018, 0.082)), ax_lat, ax_fwd, 0.060, 0.076, 0.24),
            (Vector((side * 0.170, -0.018, 0.025)), ax_lat, ax_fwd, 0.080, 0.116, 0.34),
            (Vector((side * 0.170, -0.118, 0.025)), ax_lat, ax_z, 0.074, 0.030, 0.20),
        ]
        cage.extrude_appendage(
            patch, stations, region=reg, cap_offset=Vector((0.0, -0.038, 0.0)),
            tip_region=foot_reg, tip_rings=2,
        )

    # 2. Expressive Articulated Forearms & Rounded Paw-Mittens rooted cleanly on sleek torso
    for side, patch, reg in (
        (1.0, arm_l_patch, "arm_l"),
        (-1.0, arm_r_patch, "arm_r"),
    ):
        ax_arm_up = Vector((side * 0.48, 0.0, 0.88)).normalized()
        ax_arm_fwd = Vector((side * 0.32, -0.94, 0.0)).normalized()
        stations = [
            (Vector((side * 0.232, -0.024, 0.515)), ax_arm_fwd, ax_arm_up, 0.060, 0.062, 0.10),
            (Vector((side * 0.296, -0.060, 0.455)), ax_arm_fwd, ax_arm_up, 0.062, 0.064, 0.18),
            (Vector((side * 0.324, -0.104, 0.422)), ax_arm_fwd, ax_arm_up, 0.068, 0.068, 0.16),
        ]
        cage.extrude_appendage(
            patch, stations, region=reg, cap_offset=Vector((side * 0.018, -0.030, -0.014)),
        )

    # 3. Expressive Curled Counterweight Tail (clear of Socket_Torso_Shell!)
    tail_stations = [
        (Vector((0.0, 0.190, 0.265)), ax_x, Vector((0.0, 0.10, 0.99)).normalized(), 0.064, 0.058, 0.0),
        (Vector((0.0, 0.295, 0.245)), ax_x, Vector((0.0, -0.25, 0.97)).normalized(), 0.056, 0.052, 0.0),
        (Vector((0.0, 0.395, 0.290)), ax_x, Vector((0.0, -0.70, 0.71)).normalized(), 0.048, 0.044, 0.22),
        (Vector((0.0, 0.435, 0.372)), ax_x, Vector((0.0, -0.95, 0.30)).normalized(), 0.038, 0.036, 0.22),
    ]
    cage.extrude_appendage(
        tail_patch, tail_stations, region="tail", cap_offset=Vector((0.0, 0.014, 0.042)),
    )

    # 4. Sleek Swept Twin Ears (clean expressive silhouette!)
    for side, patch, reg in (
        (1.0, ear_l_patch, "ear_l"),
        (-1.0, ear_r_patch, "ear_r"),
    ):
        ax_fwd = Vector((0.0, -1.0, 0.0))
        ax_perp = Vector((side * 0.78, 0.0, -0.62)).normalized()
        ear_stations = [
            (Vector((side * 0.208, -0.008, 0.985)), ax_fwd, ax_perp, 0.052, 0.042, 0.22),
            (Vector((side * 0.272, 0.024, 1.078)), ax_fwd, ax_perp, 0.042, 0.032, 0.30),
            (Vector((side * 0.302, 0.055, 1.142)), ax_fwd, ax_perp, 0.025, 0.019, 0.35),
        ]
        cage.extrude_appendage(
            patch, ear_stations, region=reg, cap_offset=Vector((side * 0.020, 0.020, 0.036)),
            long_crease=0.30,
        )

    # 5. Subtle Streamlined Dorsal Crown Tuft (compact so Compounding Species custom crests sit hero!)
    crest_stations = [
        (Vector((0.0, 0.046, 1.044)), ax_x, Vector((0.0, -0.80, 0.60)).normalized(), 0.032, 0.044, 0.22),
        (Vector((0.0, 0.094, 1.088)), ax_x, Vector((0.0, -0.72, 0.69)).normalized(), 0.022, 0.030, 0.26),
    ]
    cage.extrude_appendage(
        crest_patch, crest_stations, region="crest", cap_offset=Vector((0.0, 0.022, 0.020)),
        long_crease=0.25,
    )

    cage.finalize_and_recalc()

    body_mesh = bpy.data.meshes.new("BipedNeutral_BodyMesh")
    cage.bm.to_mesh(body_mesh)
    cage.bm.free()

    body_obj = bpy.data.objects.new("Body", body_mesh)
    bpy.context.scene.collection.objects.link(body_obj)

    subsurf = body_obj.modifiers.new("Subsurf", "SUBSURF")
    subsurf.levels = 2
    subsurf.render_levels = 2
    subsurf.boundary_smooth = "ALL"

    bpy.ops.object.select_all(action="DESELECT")
    body_obj.select_set(True)
    bpy.context.view_layer.objects.active = body_obj
    bpy.ops.object.modifier_apply(modifier="Subsurf")

    # Post-Subdivision Clean Living Anatomy Sculpt Pass (ZERO pottery ribs, rim chip, or glaze drip!)
    eye_center_l = Vector((0.101, -0.169, 0.875))
    eye_radius = (0.045, 0.022, 0.046)

    for v in body_mesh.vertices:
        p = v.co.copy()
        ax = abs(p.x)

        # 1. Gentle sleek chest/sternum sculpt contour on clean satin torso
        if 0.36 < p.z < 0.64 and p.y < -0.06:
            d_chest = math.sqrt((p.x / 0.145) ** 2 + ((p.z - 0.505) / 0.135) ** 2)
            if d_chest < 1.0:
                p.y -= 0.010 * smoothstep(1.0, 0.0, d_chest)

        # 2. Expressive sculpted snout/muzzle bevel & rounded cheeks
        d_snout = math.sqrt((p.x / 0.090) ** 2 + ((p.y + 0.185) / 0.075) ** 2 + ((p.z - 0.805) / 0.048) ** 2)
        if d_snout < 1.0 and p.y < -0.07:
            w = smoothstep(1.0, 0.0, d_snout)
            p.y -= 0.022 * w
            p.z -= 0.004 * w

        d_cheek = math.sqrt(((ax - 0.155) / 0.072) ** 2 + ((p.y + 0.125) / 0.075) ** 2 + ((p.z - 0.805) / 0.056) ** 2)
        if d_cheek < 1.0:
            w = smoothstep(1.0, 0.0, d_cheek)
            p.x += math.copysign(0.018 * w, p.x)
            p.y -= 0.010 * w

        # 3. Deeply recessed sculpted eye socket orbits + crisp overhanging brow lip
        d_orb = math.sqrt(((ax - eye_center_l.x) / 0.060) ** 2 + ((p.z - eye_center_l.z) / 0.060) ** 2)
        if d_orb < 1.0 and p.y < -0.08:
            w = smoothstep(1.0, 0.0, d_orb)
            p.y += 0.030 * w

        brow_z = eye_center_l.z + 0.064 - 0.009 * ((ax - eye_center_l.x) / 0.058) ** 2
        d_brow = math.sqrt(((ax - eye_center_l.x) / 0.074) ** 2 + ((p.z - brow_z) / 0.026) ** 2)
        if d_brow < 1.0 and p.y < -0.07:
            w = smoothstep(1.0, 0.0, d_brow)
            p.y -= 0.022 * w
            p.z += 0.009 * w

        # 4. Subtle inner-ear concavity
        if p.z > 0.96 and p.y < 0.02 and ax > 0.18:
            d_ear_in = math.sqrt(((ax - 0.242) / 0.050) ** 2 + ((p.z - 1.050) / 0.062) ** 2)
            if d_ear_in < 1.0:
                p.y += 0.012 * smoothstep(1.0, 0.0, d_ear_in)

        # 5. Flat planted 3-toe feet resting at exact Z = 0.000
        if p.z < 0.048:
            if p.z < 0.022:
                p.z = max(0.0, p.z * 0.10)
            if p.y < -0.085 and p.z < 0.044:
                t_local = ax - 0.170
                g1 = math.exp(-((t_local - 0.026) / 0.011) ** 2)
                g2 = math.exp(-((t_local + 0.026) / 0.011) ** 2)
                w_toe = smoothstep(-0.085, -0.145, p.y)
                p.y += 0.016 * (g1 + g2) * w_toe
                p.z -= 0.004 * (g1 + g2) * w_toe

        v.co = p

    min_z = min(v.co.z for v in body_mesh.vertices)
    if abs(min_z) > 1e-6:
        for v in body_mesh.vertices:
            v.co.z -= min_z
        eye_center_l = Vector((eye_center_l.x, eye_center_l.y, eye_center_l.z - min_z))

    for poly in body_mesh.polygons:
        poly.use_smooth = True
    body_mesh.update()

    unwrap_and_pack_uv0(body_obj, margin=0.012)

    # 4-Channel Vertex Colors (ZERO ceramic glaze drip line!):
    #   B = Clean anatomical ventral chest plastron, ear tips, paw cuffs, tail tip, claws
    #   A = Satin-matte chassis torso/head/limbs (0.06) + selective satin-gloss accents on ears/paws/claws/tail
    def neutral_accent(co: Vector, _n: Vector) -> float:
        d_plastron = math.sqrt((co.x / 0.115) ** 2 + ((co.z - 0.485) / 0.150) ** 2)
        chest_plastron = smoothstep(1.0, 0.62, d_plastron) * smoothstep(-0.04, -0.13, co.y) * 0.88
        ear_crest = smoothstep(0.99, 1.07, co.z)
        paw_cuffs = smoothstep(0.28, 0.33, abs(co.x)) * smoothstep(0.50, 0.43, co.z)
        tail_tip = smoothstep(0.34, 0.42, co.y) * smoothstep(0.27, 0.36, co.z)
        claw_tips = smoothstep(0.048, 0.020, co.z) * smoothstep(-0.07, -0.13, co.y)
        return max(chest_plastron, ear_crest, paw_cuffs * 0.85, tail_tip, claw_tips * 0.85)

    def neutral_spec(co: Vector, _n: Vector) -> float:
        ear_tips = smoothstep(1.01, 1.09, co.z) * 0.92
        paw_cuffs = smoothstep(0.28, 0.33, abs(co.x)) * smoothstep(0.49, 0.42, co.z) * 0.82
        claws = smoothstep(0.042, 0.018, co.z) * smoothstep(-0.09, -0.14, co.y) * 0.95
        tail_tip = smoothstep(0.35, 0.43, co.y) * smoothstep(0.29, 0.37, co.z) * 0.85
        return max(0.06, ear_tips, paw_cuffs, claws, tail_tip)

    bake_vertex_colors(body_mesh, neutral_accent, neutral_spec, ao_samples=36, ao_distance=0.38)

    body_mat = create_body_material(
        "Mat_Body_BipedNeutral",
        primary_rgb=(0.64, 0.68, 0.74),      # Sleek cool studio satin chassis
        secondary_rgb=(0.90, 0.91, 0.93),    # Clean ivory plastron & tip accents
        matte_roughness=0.68,
        spec_roughness=0.26,
        matte_metallic=0.0,
        spec_metallic=0.06,
        shadow_tint_rgb=(0.28, 0.33, 0.42),
        coat_on_spec=0.22,
    )
    body_mesh.materials.append(body_mat)

    eye_img = create_stylized_eye_image(
        "Tex_Eyes_BipedNeutral",
        iris_inner_rgb=(0.98, 0.68, 0.18),
        iris_outer_rgb=(0.54, 0.18, 0.06),
        pupil_style="round",
        size=256,
    )
    eye_mat = create_eye_material("Mat_Eyes_BipedNeutral", eye_img, emission_strength=0.14)

    eyes_obj = build_eyes_mesh(
        "Eyes",
        eye_center_l=eye_center_l,
        eye_radius=eye_radius,
        eye_yaw_rad=math.radians(20.0),
        eye_pitch_rad=math.radians(-3.0),
        eye_mat=eye_mat,
        back_flatten=0.32,
    )

    z_off = -min_z
    # EXACT canonical 29-bone biped_hopper skeleton + identical socket names!
    bone_defs = [
        ("Root", None, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.16)), True),
        ("Pelvis", "Root", Vector((0.0, 0.00, 0.34 + z_off)), Vector((0.0, -0.008, 0.46 + z_off)), True),
        ("Spine", "Pelvis", Vector((0.0, -0.008, 0.46 + z_off)), Vector((0.0, -0.010, 0.58 + z_off)), True),
        ("Chest", "Spine", Vector((0.0, -0.010, 0.58 + z_off)), Vector((0.0, -0.014, 0.71 + z_off)), True),
        ("Neck", "Chest", Vector((0.0, -0.014, 0.71 + z_off)), Vector((0.0, -0.020, 0.77 + z_off)), True),
        ("Head", "Neck", Vector((0.0, -0.020, 0.77 + z_off)), Vector((0.0, -0.016, 1.00 + z_off)), True),
        ("Eye_L", "Head", eye_center_l, eye_center_l + Vector((0.0, -0.055, 0.0)), True),
        ("Eye_R", "Head", Vector((-eye_center_l.x, eye_center_l.y, eye_center_l.z)),
         Vector((-eye_center_l.x, eye_center_l.y - 0.055, eye_center_l.z)), True),
        ("Ear_L", "Head", Vector((0.185, -0.008, 0.96 + z_off)), Vector((0.305, 0.058, 1.15 + z_off)), True),
        ("Ear_R", "Head", Vector((-0.185, -0.008, 0.96 + z_off)), Vector((-0.305, 0.058, 1.15 + z_off)), True),
        # Arms (rooted cleanly on sleek shoulder)
        ("Arm_L_Upper", "Chest", Vector((0.185, -0.02, 0.54 + z_off)), Vector((0.268, -0.055, 0.48 + z_off)), True),
        ("Arm_L_Lower", "Arm_L_Upper", Vector((0.268, -0.055, 0.48 + z_off)), Vector((0.320, -0.10, 0.44 + z_off)), True),
        ("Arm_L_Hand", "Arm_L_Lower", Vector((0.320, -0.10, 0.44 + z_off)), Vector((0.352, -0.15, 0.41 + z_off)), True),
        ("Arm_R_Upper", "Chest", Vector((-0.185, -0.02, 0.54 + z_off)), Vector((-0.268, -0.055, 0.48 + z_off)), True),
        ("Arm_R_Lower", "Arm_R_Upper", Vector((-0.268, -0.055, 0.48 + z_off)), Vector((-0.320, -0.10, 0.44 + z_off)), True),
        ("Arm_R_Hand", "Arm_R_Lower", Vector((-0.320, -0.10, 0.44 + z_off)), Vector((-0.352, -0.15, 0.41 + z_off)), True),
        # Hopping Legs
        ("Leg_L_Upper", "Pelvis", Vector((0.160, -0.005, 0.31 + z_off)), Vector((0.176, -0.044, 0.175 + z_off)), True),
        ("Leg_L_Lower", "Leg_L_Upper", Vector((0.176, -0.044, 0.175 + z_off)), Vector((0.170, 0.014, 0.055 + z_off)), True),
        ("Leg_L_Foot", "Leg_L_Lower", Vector((0.170, 0.014, 0.055 + z_off)), Vector((0.170, -0.135, 0.025 + z_off)), True),
        ("Leg_R_Upper", "Pelvis", Vector((-0.160, -0.005, 0.31 + z_off)), Vector((-0.176, -0.044, 0.175 + z_off)), True),
        ("Leg_R_Lower", "Leg_R_Upper", Vector((-0.176, -0.044, 0.175 + z_off)), Vector((-0.170, 0.014, 0.055 + z_off)), True),
        ("Leg_R_Foot", "Leg_R_Lower", Vector((-0.170, 0.014, 0.055 + z_off)), Vector((-0.170, -0.135, 0.025 + z_off)), True),
        # Curled Counterweight Tail
        ("Tail_01", "Pelvis", Vector((0.0, 0.16, 0.27 + z_off)), Vector((0.0, 0.29, 0.25 + z_off)), True),
        ("Tail_02", "Tail_01", Vector((0.0, 0.29, 0.25 + z_off)), Vector((0.0, 0.40, 0.29 + z_off)), True),
        ("Tail_03", "Tail_02", Vector((0.0, 0.40, 0.29 + z_off)), Vector((0.0, 0.44, 0.40 + z_off)), True),
        # Non-Deforming Modular Sockets (aligned cleanly along part +Z -> glTF +Y!)
        ("Socket_Head_Crest", "Head", Vector((0.0, 0.02, 1.03 + z_off)), Vector((0.0, 0.02, 1.15 + z_off)), False),
        ("Socket_Back_Shell", "Chest", Vector((0.0, 0.17, 0.58 + z_off)), Vector((0.0, 0.27, 0.62 + z_off)), False),
        ("Socket_Torso_Shell", "Chest", Vector((0.0, -0.01, 0.54 + z_off)), Vector((0.0, -0.01, 0.66 + z_off)), False),
        ("Socket_Tail_Tip", "Tail_03", Vector((0.0, 0.44, 0.40 + z_off)), Vector((0.0, 0.45, 0.51 + z_off)), False),
    ]
    arm_obj = build_armature("Armature", bone_defs)

    bone_capsules: Dict[str, Tuple[Vector, Vector, float, str]] = {}
    fam_map = {
        "Pelvis": ("core", 0.15),
        "Spine": ("core", 0.16),
        "Chest": ("core", 0.16),
        "Neck": ("core", 0.105),
        "Head": ("head", 0.165),
        "Ear_L": ("ear_l", 0.075),
        "Ear_R": ("ear_r", 0.075),
        "Arm_L_Upper": ("arm_l", 0.076),
        "Arm_L_Lower": ("arm_l", 0.066),
        "Arm_L_Hand": ("arm_l", 0.062),
        "Arm_R_Upper": ("arm_r", 0.076),
        "Arm_R_Lower": ("arm_r", 0.066),
        "Arm_R_Hand": ("arm_r", 0.062),
        "Leg_L_Upper": ("leg_l", 0.092),
        "Leg_L_Lower": ("leg_l", 0.080),
        "Leg_L_Foot": ("leg_l", 0.094),
        "Leg_R_Upper": ("leg_r", 0.092),
        "Leg_R_Lower": ("leg_r", 0.080),
        "Leg_R_Foot": ("leg_r", 0.094),
        "Tail_01": ("tail", 0.084),
        "Tail_02": ("tail", 0.074),
        "Tail_03": ("tail", 0.066),
    }
    for bname, _p, head, tail, use_def in bone_defs:
        if use_def and bname in fam_map:
            bfam, rad = fam_map[bname]
            bone_capsules[bname] = (head, tail, rad, bfam)

    def neutral_region_fn(p: Vector) -> str:
        if p.y > 0.175 and p.z < 0.420 + z_off:
            return "tail"
        if p.z > 0.74 + z_off:
            return "head_l" if p.x >= 0 else "head_r"
        if p.z < 0.29 + z_off:
            return "lower_l" if p.x >= 0 else "lower_r"
        return "upper_l" if p.x >= 0 else "upper_r"

    allowed_fams = {
        "upper_l": ("core", "arm_l", "head"),
        "upper_r": ("core", "arm_r", "head"),
        "head_l": ("head", "core", "ear_l"),
        "head_r": ("head", "core", "ear_r"),
        "lower_l": ("leg_l", "core", "tail"),
        "lower_r": ("leg_r", "core", "tail"),
        "tail": ("tail", "core"),
    }

    assign_smooth_skin_weights(body_obj, arm_obj, bone_capsules, neutral_region_fn, allowed_fams, smooth_iters=8)

    for mesh_obj in (body_obj, eyes_obj):
        mesh_obj.parent = arm_obj
        mod = mesh_obj.modifiers.new("Armature", "ARMATURE")
        mod.object = arm_obj

    # 8 Synchronized Shape Keys (smooth bounded ramps, max stretch <= 2.05x!)
    head_pivot = Vector((0.0, -0.020, 0.77 + z_off))
    torso_center = Vector((0.0, -0.010, 0.48 + z_off))

    for mesh_obj in (body_obj, eyes_obj):
        is_eyes = (mesh_obj is eyes_obj)
        mesh_obj.shape_key_add(name="Basis", from_mix=False)
        basis_coords = [v.co.copy() for v in mesh_obj.data.vertices]

        for sk_name in ALL_SHAPE_KEYS:
            sk = mesh_obj.shape_key_add(name=sk_name, from_mix=False)
            for vi, base_p in enumerate(basis_coords):
                p = base_p.copy()
                ax = abs(p.x)

                if sk_name == "torso_roundness":
                    if not is_eyes:
                        wt = smoothstep(0.25 + z_off, 0.42 + z_off, p.z) * smoothstep(0.74 + z_off, 0.56 + z_off, p.z)
                        w_not_tail = smoothstep(0.28, 0.16, p.y)
                        w = wt * w_not_tail
                        p.x *= (1.0 + 0.18 * w)
                        p.y = torso_center.y + (p.y - torso_center.y) * (1.0 + 0.16 * w)

                elif sk_name == "torso_elongation":
                    dz_torso = 0.068
                    if p.z <= 0.30 + z_off:
                        dz = 0.0
                    elif p.z >= 0.70 + z_off:
                        dz = dz_torso
                    else:
                        dz = dz_torso * smoothstep(0.30 + z_off, 0.70 + z_off, p.z)
                    p.z += dz

                elif sk_name == "limb_length_ratio":
                    dz_leg = 0.068
                    if p.z <= 0.042:
                        dz = 0.0
                    elif p.z >= 0.30 + z_off:
                        dz = dz_leg
                    else:
                        dz = dz_leg * smoothstep(0.042, 0.30 + z_off, p.z)
                    p.z += dz

                elif sk_name == "head_scale_ratio":
                    wh = 1.0 if is_eyes else smoothstep(0.70 + z_off, 0.80 + z_off, p.z)
                    scale = 1.0 + 0.14 * wh
                    p = head_pivot + (p - head_pivot) * scale

                elif sk_name == "crest_prominence":
                    if not is_eyes:
                        w_crest = smoothstep(0.92 + z_off, 1.10 + z_off, p.z)
                        p.z += 0.042 * w_crest
                        p.y += 0.024 * w_crest
                        p.x += math.copysign(0.018 * w_crest * smoothstep(0.14, 0.28, ax), p.x)

                elif sk_name == "tail_volume":
                    if not is_eyes:
                        w_tail = smoothstep(0.18, 0.32, p.y) * smoothstep(0.42 + z_off, 0.30 + z_off, p.z)
                        p.x *= (1.0 + 0.24 * w_tail)
                        p.y += 0.026 * w_tail
                        p.z += 0.016 * w_tail

                elif sk_name == "face_blink":
                    if is_eyes:
                        c_eye = Vector((math.copysign(eye_center_l.x, p.x), eye_center_l.y, eye_center_l.z))
                        p.z = c_eye.z + (p.z - c_eye.z) * 0.38
                        p.y += 0.005
                    else:
                        d_upper = math.sqrt(((ax - eye_center_l.x) / 0.072) ** 2 + ((p.z - (eye_center_l.z + 0.052)) / 0.052) ** 2)
                        if d_upper < 1.0 and p.y < -0.09:
                            w = smoothstep(1.0, 0.0, d_upper)
                            p.z -= 0.015 * w
                            p.y -= 0.006 * w
                        d_lower = math.sqrt(((ax - eye_center_l.x) / 0.068) ** 2 + ((p.z - (eye_center_l.z - 0.044)) / 0.046) ** 2)
                        if d_lower < 1.0 and p.y < -0.09:
                            w = smoothstep(1.0, 0.0, d_lower)
                            p.z += 0.009 * w

                elif sk_name == "face_fierce":
                    if is_eyes:
                        c_eye = Vector((math.copysign(eye_center_l.x, p.x), eye_center_l.y, eye_center_l.z))
                        p.z = c_eye.z + (p.z - c_eye.z) * 0.85
                    else:
                        d_brow = math.sqrt(((ax - eye_center_l.x) / 0.086) ** 2 + ((p.z - (eye_center_l.z + 0.060)) / 0.048) ** 2)
                        if d_brow < 1.0 and p.y < -0.08:
                            w = smoothstep(1.0, 0.0, d_brow)
                            t_in = clamp((eye_center_l.x - ax) / 0.064, -1.0, 1.0)
                            p.z -= 0.012 * w * t_in + 0.004 * w
                            p.y -= 0.008 * w

                sk.data[vi].co = p

    # 5 Canonical NLA Animations (identical choreography to biped_hopper)
    author_action_on_nla(arm_obj, "Idle_Breath", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0))
            for b in ("Pelvis", "Spine", "Chest", "Head", "Ear_L", "Ear_R", "Arm_L_Upper", "Arm_R_Upper", "Tail_01", "Tail_02")},
        30: {
            "Pelvis": ((0.0, 0.0, 0.016), (2.0, 0.0, 0.0)),
            "Spine": (None, (-2.5, 0.0, 0.0)),
            "Chest": (None, (-3.0, 0.0, 0.0)),
            "Head": (None, (4.0, 3.0, 2.0)),
            "Ear_L": (None, (0.0, 6.0, 0.0)),
            "Ear_R": (None, (0.0, -6.0, 0.0)),
            "Arm_L_Upper": (None, (0.0, -5.0, 4.0)),
            "Arm_R_Upper": (None, (0.0, 5.0, -4.0)),
            "Tail_01": (None, (6.0, 0.0, 8.0)),
            "Tail_02": (None, (8.0, 0.0, 10.0)),
        },
        60: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0))
             for b in ("Pelvis", "Spine", "Chest", "Head", "Ear_L", "Ear_R", "Arm_L_Upper", "Arm_R_Upper", "Tail_01", "Tail_02")},
    })

    author_action_on_nla(arm_obj, "Walk_Cycle", {
        1: {
            "Pelvis": ((0.0, 0.0, 0.0), (4.0, 3.5, 0.0)),
            "Spine": (None, (3.0, -2.5, 0.0)),
            "Head": (None, (-4.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_L_Lower": (None, (14.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (15.0, 0.0, 0.0)),
            "Leg_R_Lower": (None, (11.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (12.0, 0.0, -7.0)),
            "Arm_R_Upper": (None, (-12.0, 0.0, -7.0)),
            "Tail_01": (None, (5.0, 0.0, -10.0)),
            "Tail_02": (None, (6.0, 0.0, -10.0)),
        },
        9: {
            "Pelvis": ((0.0, 0.0, 0.030), (5.0, 0.0, 0.0)),
            "Spine": (None, (2.5, 0.0, 0.0)),
            "Head": (None, (-5.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (0.0, 0.0, 0.0)),
            "Leg_L_Lower": (None, (4.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (-10.0, 0.0, 0.0)),
            "Leg_R_Lower": (None, (20.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (0.0, 0.0, 0.0)),
            "Arm_R_Upper": (None, (0.0, 0.0, 0.0)),
            "Tail_01": (None, (-4.0, 0.0, 0.0)),
            "Tail_02": (None, (-6.0, 0.0, 0.0)),
        },
        17: {
            "Pelvis": ((0.0, 0.0, 0.0), (4.0, -3.5, 0.0)),
            "Spine": (None, (3.0, 2.5, 0.0)),
            "Head": (None, (-4.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (15.0, 0.0, 0.0)),
            "Leg_L_Lower": (None, (11.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_R_Lower": (None, (14.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (-12.0, 0.0, 7.0)),
            "Arm_R_Upper": (None, (12.0, 0.0, 7.0)),
            "Tail_01": (None, (5.0, 0.0, 10.0)),
            "Tail_02": (None, (6.0, 0.0, 10.0)),
        },
        25: {
            "Pelvis": ((0.0, 0.0, 0.030), (5.0, 0.0, 0.0)),
            "Spine": (None, (2.5, 0.0, 0.0)),
            "Head": (None, (-5.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (-10.0, 0.0, 0.0)),
            "Leg_L_Lower": (None, (20.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (0.0, 0.0, 0.0)),
            "Leg_R_Lower": (None, (4.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (0.0, 0.0, 0.0)),
            "Arm_R_Upper": (None, (0.0, 0.0, 0.0)),
            "Tail_01": (None, (-4.0, 0.0, 0.0)),
            "Tail_02": (None, (-6.0, 0.0, 0.0)),
        },
        33: {
            "Pelvis": ((0.0, 0.0, 0.0), (4.0, 3.5, 0.0)),
            "Spine": (None, (3.0, -2.5, 0.0)),
            "Head": (None, (-4.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_L_Lower": (None, (14.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (15.0, 0.0, 0.0)),
            "Leg_R_Lower": (None, (11.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (12.0, 0.0, -7.0)),
            "Arm_R_Upper": (None, (-12.0, 0.0, -7.0)),
            "Tail_01": (None, (5.0, 0.0, -10.0)),
            "Tail_02": (None, (6.0, 0.0, -10.0)),
        },
    })

    atk_bones = ("Pelvis", "Spine", "Chest", "Head", "Ear_L", "Ear_R", "Arm_L_Upper", "Arm_R_Upper", "Leg_L_Upper", "Leg_R_Upper", "Tail_01")
    author_action_on_nla(arm_obj, "Attack_Strike", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in atk_bones},
        9: {
            "Pelvis": ((0.0, 0.04, -0.038), (-9.0, 0.0, 0.0)),
            "Spine": (None, (-8.0, 0.0, 0.0)),
            "Chest": (None, (-7.0, 0.0, 0.0)),
            "Head": (None, (10.0, 0.0, 0.0)),
            "Ear_L": (None, (10.0, 0.0, 8.0)),
            "Ear_R": (None, (10.0, 0.0, -8.0)),
            "Arm_L_Upper": (None, (0.0, -14.0, 16.0)),
            "Arm_R_Upper": (None, (0.0, 14.0, -16.0)),
            "Leg_L_Upper": (None, (-12.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (-12.0, 0.0, 0.0)),
            "Tail_01": (None, (-12.0, 0.0, 0.0)),
        },
        16: {
            "Pelvis": ((0.0, -0.075, 0.018), (14.0, 0.0, 0.0)),
            "Spine": (None, (12.0, 0.0, 0.0)),
            "Chest": (None, (12.0, 0.0, 0.0)),
            "Head": (None, (-14.0, 0.0, 0.0)),
            "Ear_L": (None, (-12.0, -6.0, 12.0)),
            "Ear_R": (None, (-12.0, 6.0, -12.0)),
            "Arm_L_Upper": (None, (14.0, 8.0, -16.0)),
            "Arm_R_Upper": (None, (14.0, -8.0, 16.0)),
            "Leg_L_Upper": (None, (14.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (14.0, 0.0, 0.0)),
            "Tail_01": (None, (18.0, 0.0, 0.0)),
        },
        30: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in atk_bones},
    })

    hit_bones = ("Pelvis", "Spine", "Head", "Ear_L", "Ear_R", "Arm_L_Upper", "Arm_R_Upper")
    author_action_on_nla(arm_obj, "Hit_React", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in hit_bones},
        7: {
            "Pelvis": ((0.0, 0.06, -0.02), (-13.0, 0.0, 4.0)),
            "Spine": (None, (-10.0, 0.0, -4.0)),
            "Head": (None, (-14.0, 6.0, 0.0)),
            "Ear_L": (None, (14.0, -10.0, 0.0)),
            "Ear_R": (None, (14.0, 10.0, 0.0)),
            "Arm_L_Upper": (None, (-14.0, -12.0, 10.0)),
            "Arm_R_Upper": (None, (-14.0, 12.0, -10.0)),
        },
        24: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in hit_bones},
    })

    sq_bones = ("Pelvis", "Spine", "Chest", "Head", "Leg_L_Upper", "Leg_L_Lower", "Leg_L_Foot", "Leg_R_Upper", "Leg_R_Lower", "Leg_R_Foot", "Arm_L_Upper", "Arm_R_Upper", "Tail_01", "Tail_02")
    author_action_on_nla(arm_obj, "Stress_Squat", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in sq_bones},
        15: {
            "Pelvis": ((0.0, 0.012, -0.082), (12.0, 0.0, 0.0)),
            "Spine": (None, (10.0, 0.0, 0.0)),
            "Chest": (None, (10.0, 0.0, 0.0)),
            "Head": (None, (-20.0, 0.0, 0.0)),
            "Leg_L_Upper": (None, (-30.0, 0.0, -5.0)),
            "Leg_L_Lower": (None, (40.0, 0.0, 0.0)),
            "Leg_L_Foot": (None, (-15.0, 0.0, 0.0)),
            "Leg_R_Upper": (None, (-30.0, 0.0, 5.0)),
            "Leg_R_Lower": (None, (40.0, 0.0, 0.0)),
            "Leg_R_Foot": (None, (-15.0, 0.0, 0.0)),
            "Arm_L_Upper": (None, (14.0, -10.0, -8.0)),
            "Arm_R_Upper": (None, (14.0, 10.0, 8.0)),
            "Tail_01": (None, (16.0, 0.0, 0.0)),
            "Tail_02": (None, (14.0, 0.0, 0.0)),
        },
        30: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in sq_bones},
    })

    collider_entry = compute_colliders_metadata(
        archetype="biped_neutral",
        arm_obj=arm_obj,
        meshes=[body_obj, eyes_obj],
        foot_bones=[
            ("Leg_L_Foot", Vector((0.170, -0.025, 0.0)), 0.125),
            ("Leg_R_Foot", Vector((-0.170, -0.025, 0.0)), 0.125),
        ],
        head_radius=0.195,
        torso_radius=0.205,
        pelvis_radius=0.185,
    )

    glb_path = out_dir / "biped_neutral_template.glb"
    usdz_path = out_dir / "biped_neutral_template.usdz"
    turnaround_path = out_dir / "biped_neutral_turnaround.png"
    export_archetype_assets(arm_obj, [body_obj, eyes_obj], glb_path, usdz_path, turnaround_path)

    return {
        "archetype": "biped_neutral",
        "glb": str(glb_path),
        "usdz": str(usdz_path),
        "turnaround": str(turnaround_path),
        "build_time_ms": round((time.perf_counter() - t0) * 1000.0, 1),
        "colliders": collider_entry,
    }


# ---------------------------------------------------------------------------
# Archetype 2: quadruped (Voltcoil - Living Copper Tension Spring & Spark-Plug)
# ---------------------------------------------------------------------------

def build_quadruped(out_dir: Path) -> Dict:
    t0 = time.perf_counter()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30

    cage = OrganicQuadCage()
    rx_ax = Vector((1.0, 0.0, 0.0))

    def spine_up(pitch_deg: float) -> Vector:
        rad = math.radians(pitch_deg)
        return Vector((0.0, math.sin(rad), math.cos(rad))).normalized()

    # 19-ring Living Copper-Coil Tension Spring & Spark-Plug Quadruped:
    #   0-1:   Dark matte vulcanized-rubber rear spring-retainer haunch housing (BL/BR legs row 0, tail row 0)
    #   2-9:   8-ring high-density cylindrical core -> 4 BOLD OVERSIZED HELICAL COPPER SPRING TURNS
    #          (post-subsurf 32 axial loops = 8 loops/turn, overhanging shoulders & hips in EVERY view!)
    #   10-11: Chamfered hexagonal spark-plug shoulder nut housing (FL/FR legs row 10)
    #   12-14: 3-rib SPARK-PLUG PORCELAIN CERAMIC INSULATOR COLLAR framing the neck/jawline
    #   15-18: Insulated dark-rubber spark-plug head cowl + expressive recessed optical eyes + compact snout
    rings = [
        # 0-1: Rear matte vulcanized-rubber spring-retainer bumper housing
        RingSpec(Vector((0.0, 0.358, 0.440)), rx_ax, spine_up(14.0), 0.146, 0.134, 0.122, 0.28, "pelvis", crease=0.62),
        RingSpec(Vector((0.0, 0.258, 0.450)), rx_ax, spine_up(4.0), 0.184, 0.168, 0.150, 0.32, "pelvis", crease=0.84),
        # 2-9: OVERSIZED HELICAL COPPER TENSION-SPRING BARREL (8 uniform circular rings -> 32 subsurf loops!)
        RingSpec(Vector((0.0, 0.205, 0.456)), rx_ax, spine_up(0.0), 0.172, 0.164, 0.154, 0.0, "coil", seam_ring=True, crease=0.72, shape_mode="mug"),
        RingSpec(Vector((0.0, 0.145, 0.461)), rx_ax, spine_up(0.0), 0.200, 0.190, 0.176, 0.0, "coil", shape_mode="mug"),
        RingSpec(Vector((0.0, 0.085, 0.466)), rx_ax, spine_up(0.0), 0.204, 0.194, 0.180, 0.0, "coil", shape_mode="mug"),
        RingSpec(Vector((0.0, 0.025, 0.471)), rx_ax, spine_up(0.0), 0.206, 0.196, 0.182, 0.0, "coil", shape_mode="mug"),
        RingSpec(Vector((0.0, -0.035, 0.476)), rx_ax, spine_up(0.0), 0.206, 0.196, 0.182, 0.0, "coil", shape_mode="mug"),
        RingSpec(Vector((0.0, -0.095, 0.481)), rx_ax, spine_up(0.0), 0.204, 0.194, 0.180, 0.0, "coil", shape_mode="mug"),
        RingSpec(Vector((0.0, -0.155, 0.486)), rx_ax, spine_up(0.0), 0.200, 0.190, 0.176, 0.0, "coil", shape_mode="mug"),
        RingSpec(Vector((0.0, -0.215, 0.491)), rx_ax, spine_up(0.0), 0.172, 0.164, 0.154, 0.0, "coil", seam_ring=True, crease=0.72, shape_mode="mug"),
        # 10-11: Front chamfered HEX-NUT spark-plug shoulder housing (narrower than coils so spring flares in Front view!)
        RingSpec(Vector((0.0, -0.264, 0.506)), rx_ax, spine_up(10.0), 0.192, 0.176, 0.158, 0.0, "chest", crease=0.82, shape_mode="hex_crystal"),
        RingSpec(Vector((0.0, -0.328, 0.542)), rx_ax, spine_up(28.0), 0.166, 0.154, 0.144, 0.0, "chest", crease=0.84, shape_mode="hex_crystal"),
        # 12-14: SPARK-PLUG PORCELAIN CERAMIC INSULATOR RIBBED COLLAR (3 crisp annular ribs!)
        RingSpec(Vector((0.0, -0.362, 0.590)), rx_ax, spine_up(34.0), 0.154, 0.148, 0.142, 0.0, "neck", seam_ring=True, crease=0.35, shape_mode="mug"),
        RingSpec(Vector((0.0, -0.394, 0.638)), rx_ax, spine_up(34.0), 0.154, 0.148, 0.142, 0.0, "neck", crease=0.35, shape_mode="mug"),
        RingSpec(Vector((0.0, -0.425, 0.684)), rx_ax, spine_up(30.0), 0.150, 0.144, 0.138, 0.0, "neck", crease=0.55, shape_mode="mug"),
        # 15-18: Insulated dark-rubber spark-plug head cowl + expressive recessed eye plane + compact snout
        RingSpec(Vector((0.0, -0.464, 0.744)), rx_ax, spine_up(14.0), 0.186, 0.154, 0.132, 0.28, "head", crease=0.40),
        RingSpec(Vector((0.0, -0.540, 0.740)), rx_ax, spine_up(4.0), 0.158, 0.128, 0.108, 0.24, "head", crease=0.25),
        RingSpec(Vector((0.0, -0.602, 0.700)), rx_ax, spine_up(-2.0), 0.096, 0.062, 0.060, 0.22, "head", crease=0.38),
        RingSpec(Vector((0.0, -0.644, 0.688)), rx_ax, spine_up(-4.0), 0.056, 0.044, 0.042, 0.18, "head", crease=0.45),
    ]
    cage.build_loft(rings, n_seg=12)

    # Ventral midline UV seam (vert 5 on belly)
    for i in range(len(cage.loft_rings) - 1):
        e = cage.bm.edges.get((cage.loft_rings[i][5], cage.loft_rings[i + 1][5]))
        if e:
            e.seam = True

    # Collect patch faces BEFORE extrusions (12-seg: 11=top/dorsal, 5=ventral, 2=left, 8=right, 3=lower-left, 7=lower-right)
    leg_bl_patch = [cage.loft_faces[0][3]]       # 4-vert rear-left rubber haunch socket
    leg_br_patch = [cage.loft_faces[0][7]]       # 4-vert rear-right rubber haunch socket
    leg_fl_patch = [cage.loft_faces[10][3]]      # 4-vert front-left hex shoulder socket
    leg_fr_patch = [cage.loft_faces[10][7]]      # 4-vert front-right hex shoulder socket
    ear_l_patch = [cage.loft_faces[15][0]]       # 4-vert left curved brass terminal prong
    ear_r_patch = [cage.loft_faces[15][10]]      # 4-vert right curved brass terminal prong
    head_crest_patch = [cage.loft_faces[15][11]] # 4-vert central spark-plug terminal nut post
    tail_patch = [cage.loft_faces[0][11]]        # 4-vert coiled copper tail + brass J-hook electrode

    ax_x = Vector((1.0, 0.0, 0.0))
    ax_fwd = Vector((0.0, -1.0, 0.0))

    # 1. Front Legs: Exposed Copper Shock-Absorber Strut -> CONTOURED CHUNKY MATTE DARK-RUBBER INSULATED BOOTS!
    for side, patch, reg, foot_reg in (
        (1.0, leg_fl_patch, "leg_fl", "foot_fl"),
        (-1.0, leg_fr_patch, "leg_fr", "foot_fr"),
    ):
        ax_lat = Vector((side, 0.0, 0.0))
        stations = [
            (Vector((side * 0.168, -0.268, 0.345)), ax_lat, ax_fwd, 0.072, 0.080, 0.35),
            (Vector((side * 0.160, -0.244, 0.228)), ax_lat, ax_fwd, 0.056, 0.062, 0.72),  # shock-strut -> boot cuff step!
            (Vector((side * 0.158, -0.268, 0.140)), ax_lat, ax_fwd, 0.074, 0.080, 0.48),  # contoured insulated ankle
            (Vector((side * 0.158, -0.310, 0.032)), ax_lat, ax_fwd, 0.088, 0.104, 0.58),  # chunky wide rubber paw-boot!
        ]
        cage.extrude_appendage(
            patch, stations, region=reg, cap_offset=Vector((0.0, -0.026, -0.014)),
            tip_region=foot_reg, tip_rings=1,
        )

    # 2. Hind Legs: Exposed Copper Shock-Absorber Strut -> CONTOURED CHUNKY MATTE DARK-RUBBER INSULATED BOOTS!
    for side, patch, reg, foot_reg in (
        (1.0, leg_bl_patch, "leg_bl", "foot_bl"),
        (-1.0, leg_br_patch, "leg_br", "foot_br"),
    ):
        ax_lat = Vector((side, 0.0, 0.0))
        stations = [
            (Vector((side * 0.176, 0.265, 0.335)), ax_lat, ax_fwd, 0.078, 0.092, 0.35),
            (Vector((side * 0.164, 0.236, 0.222)), ax_lat, ax_fwd, 0.058, 0.064, 0.72),   # shock-strut -> boot cuff step!
            (Vector((side * 0.162, 0.292, 0.140)), ax_lat, ax_fwd, 0.074, 0.080, 0.48),   # contoured insulated ankle
            (Vector((side * 0.160, 0.244, 0.032)), ax_lat, ax_fwd, 0.088, 0.104, 0.58),   # chunky wide rubber paw-boot!
        ]
        cage.extrude_appendage(
            patch, stations, region=reg, cap_offset=Vector((0.0, -0.026, -0.014)),
            tip_region=foot_reg, tip_rings=1,
        )

    # 3. TWIN SWEPT CURVED BRASS TERMINAL ELECTRODE PRONGS (sleek swept-back high-voltage spark-gap crest!)
    for side, patch, reg in (
        (1.0, ear_l_patch, "ear_l"),
        (-1.0, ear_r_patch, "ear_r"),
    ):
        ax_p0 = Vector((side * 0.76, 0.0, -0.65)).normalized()
        ax_p1 = Vector((side * 0.90, 0.0, -0.44)).normalized()
        ax_p2 = Vector((side * 0.96, 0.0, 0.28)).normalized()
        ax_p3 = Vector((side * 0.62, 0.0, 0.78)).normalized()
        ear_stations = [
            (Vector((side * 0.132, -0.456, 0.836)), ax_fwd, ax_p0, 0.048, 0.042, 0.68),
            (Vector((side * 0.194, -0.415, 0.922)), ax_fwd, ax_p1, 0.036, 0.030, 0.58),
            (Vector((side * 0.208, -0.382, 0.996)), ax_fwd, ax_p2, 0.028, 0.024, 0.64),
            (Vector((side * 0.172, -0.372, 1.044)), ax_fwd, ax_p3, 0.024, 0.022, 0.74),
        ]
        cage.extrude_appendage(
            patch, ear_stations, region=reg, cap_offset=Vector((-side * 0.022, 0.012, 0.016)),
            long_crease=0.68,
        )

    # 4. Central Spark-Plug Terminal Nut Crest Post (crisp stepped top terminal nut centered in the spark gap!)
    hc_stations = [
        (Vector((0.0, -0.448, 0.864)), ax_x, ax_fwd, 0.044, 0.044, 0.78),
        (Vector((0.0, -0.436, 0.932)), ax_x, ax_fwd, 0.036, 0.036, 0.84),
    ]
    cage.extrude_appendage(
        head_crest_patch, hc_stations, region="crest", cap_offset=Vector((0.0, 0.004, 0.026)),
        long_crease=0.72,
    )

    # 5. COILED COPPER SPRING TAIL + BOLD SCULPTED CURVED BRASS GROUND-ELECTRODE SPARK-GAP J-HOOK!
    tail_stations = [
        (Vector((0.0, 0.422, 0.512)), ax_x, Vector((0.0, -0.42, 0.91)).normalized(), 0.076, 0.070, 0.25),
        (Vector((0.0, 0.488, 0.552)), ax_x, Vector((0.0, -0.54, 0.84)).normalized(), 0.048, 0.046, 0.78),
        (Vector((0.0, 0.548, 0.610)), ax_x, Vector((0.0, -0.74, 0.67)).normalized(), 0.074, 0.068, 0.25),
        (Vector((0.0, 0.586, 0.682)), ax_x, Vector((0.0, -0.94, 0.34)).normalized(), 0.048, 0.048, 0.82),
        (Vector((0.0, 0.592, 0.768)), ax_x, Vector((0.0, -0.98, -0.18)).normalized(), 0.042, 0.050, 0.74),
        (Vector((0.0, 0.506, 0.824)), ax_x, Vector((0.0, -0.25, -0.97)).normalized(), 0.038, 0.028, 0.80),
    ]
    cage.extrude_appendage(
        tail_patch, tail_stations, region="tail", cap_offset=Vector((0.0, -0.062, -0.018)),
        long_crease=0.48,
    )

    cage.finalize_and_recalc()

    body_mesh = bpy.data.meshes.new("Quadruped_BodyMesh")
    cage.bm.to_mesh(body_mesh)
    cage.bm.free()

    body_obj = bpy.data.objects.new("Body", body_mesh)
    bpy.context.scene.collection.objects.link(body_obj)

    subsurf = body_obj.modifiers.new("Subsurf", "SUBSURF")
    subsurf.levels = 2
    subsurf.render_levels = 2
    subsurf.boundary_smooth = "ALL"

    bpy.ops.object.select_all(action="DESELECT")
    body_obj.select_set(True)
    bpy.context.view_layer.objects.active = body_obj
    bpy.ops.object.modifier_apply(modifier="Subsurf")

    # -------------------------------------------------------------------------
    # Post-Subdivision Mechanical Sculpt Pass:
    #   1. OVERSIZED 3.6-TURN BEEFY CONTINUOUS HELICAL COPPER TENSION-SPRING TORSO
    #   2. 3-RIB SPARK-PLUG PORCELAIN CERAMIC INSULATOR COLLAR (neck)
    #   3. MOLDED DARK-RUBBER INSULATED SHOCK-BOOT CUFFS + COPPER SHOCK RINGS
    #   4. COILED TAIL RINGS + RECESSED EXPRESSIVE OPTICAL EYE HOUSINGS (>=94% Hero 3/4 visibility!)
    # -------------------------------------------------------------------------
    eye_center_l = Vector((0.100, -0.571, 0.752))
    eye_radius = (0.048, 0.024, 0.046)

    # Spark-plug ceramic neck axis (3 bold porcelain ribs from hex shoulder to head cowl)
    neck_p0 = Vector((0.0, -0.334, 0.550))
    neck_p1 = Vector((0.0, -0.432, 0.694))
    neck_vec = neck_p1 - neck_p0
    neck_len = neck_vec.length
    neck_dir = neck_vec.normalized()

    # Helical copper spring parameters (3.65 bold beefy continuous helical turns over y in [-0.215, +0.205]!)
    coil_y_back = 0.205
    coil_y_front = -0.215
    coil_pitch = 0.115  # 3.65 chunky turns over 0.420 m -> ~8.8 subsurf loops per turn, huge gameplay silhouette!

    def eval_helix_profile(y_val: float, x_val: float, z_val: float) -> Tuple[float, float]:
        """Return (window_weight, wire_height_01) for continuous helical copper spring barrel."""
        w_y = smoothstep(coil_y_front - 0.010, coil_y_front + 0.022, y_val) * smoothstep(coil_y_back + 0.010, coil_y_back - 0.022, y_val)
        if w_y <= 1e-4:
            return 0.0, 0.0
        t_y = clamp((coil_y_back - y_val) / (coil_y_back - coil_y_front), 0.0, 1.0)
        cz = lerp(0.456, 0.491, t_y)
        theta = math.atan2(z_val - cz, x_val)
        phi = ((coil_y_back - y_val) / coil_pitch) * (2.0 * math.pi) + theta
        # Plump cylindrical round copper wire cross-section with deep inter-coil valleys!
        u = ((phi / (2.0 * math.pi)) % 1.0) * 2.0 - 1.0  # -1..+1 (0 = wire ridge, ±1 = deep valley)
        au = abs(u)
        if au < 0.85:
            wire_h = math.sqrt(max(0.0, 1.0 - (au / 0.87) ** 2))
        else:
            wire_h = 0.215 * smoothstep(1.0, 0.85, au)
        return w_y, wire_h

    def eval_ceramic_neck_rib(pt: Vector) -> Tuple[float, float]:
        """Return (neck_window, rib_height_01) for the 3-rib spark-plug ceramic insulator collar."""
        rel = pt - neck_p0
        s = rel.dot(neck_dir) / neck_len
        if s <= -0.02 or s >= 1.02:
            return 0.0, 0.0
        perp = rel - neck_dir * (s * neck_len)
        if perp.length > 0.22:
            return 0.0, 0.0
        w_s = smoothstep(-0.02, 0.06, s) * smoothstep(1.02, 0.94, s)
        # 3 sharp annular porcelain insulator ribs!
        rib_raw = 0.5 - 0.5 * math.cos(s * 3.0 * 2.0 * math.pi)
        rib_h = rib_raw ** 0.62
        return w_s, rib_h

    for v in body_mesh.vertices:
        p = v.co.copy()
        ax = abs(p.x)

        # 1. OVERSIZED CONTINUOUS 3.65-TURN BEEFY HELICAL COPPER TENSION-SPRING BARREL!
        if coil_y_front - 0.012 < p.y < coil_y_back + 0.012 and p.z > 0.24:
            w_coil, wire_h = eval_helix_profile(p.y, p.x, p.z)
            if w_coil > 1e-4:
                t_y = clamp((coil_y_back - p.y) / (coil_y_back - coil_y_front), 0.0, 1.0)
                cz = lerp(0.456, 0.491, t_y)
                dz = p.z - cz
                r_bar = math.hypot(p.x, dz)
                if r_bar > 0.05:
                    # Bold 9.0 cm helical spring depth (core valley -0.044 m to bulging copper wire +0.046 m!)
                    dr = (wire_h * 0.046 - (1.0 - wire_h) * 0.044) * w_coil
                    p.x += (p.x / r_bar) * dr
                    p.z += (dz / r_bar) * dr

        # 2. BOLD 3-RIB SPARK-PLUG CERAMIC INSULATOR COLLAR AROUND NECK!
        w_neck, rib_h = eval_ceramic_neck_rib(p)
        if w_neck > 1e-4:
            rel = p - neck_p0
            proj = neck_dir * rel.dot(neck_dir)
            perp = rel - proj
            plen = perp.length
            if plen > 0.04:
                # 4.5 cm crisp porcelain flange ribs + deep dark shadow grooves!
                dr_rib = (rib_h * 0.030 - (1.0 - rib_h) * 0.015) * w_neck
                p += (perp / plen) * dr_rib

        # 3. CHUNKY CONTOURED DARK-RUBBER BOOT COLLAR LIP + COPPER MINI-COIL SHOCK STRUT ON ALL 4 LEGS!
        if p.z < 0.34 and ax > 0.085 and (p.y < -0.15 or p.y > 0.14):
            cx_leg = math.copysign(0.160, p.x)
            cy_leg = -0.262 if p.y < 0.0 else 0.262
            dx_l = p.x - cx_leg
            dy_l = p.y - cy_leg
            rl = math.hypot(dx_l, dy_l)
            if rl > 0.02:
                # Prominent flared molded rubber shock-boot collar cuff at z = 0.180
                w_cuff = math.exp(-((p.z - 0.180) / 0.020) ** 2)
                # Subtle contoured ankle recess at z = 0.118 so the boot cuff and paw base both pop!
                w_ankle = math.exp(-((p.z - 0.118) / 0.028) ** 2)
                # Chunky molded rubber shock-sole bumper welt at z = 0.036
                w_sole = math.exp(-((p.z - 0.036) / 0.022) ** 2)
                # 2 crisp copper mini-coil shock rings above boot (z in [0.215, 0.315])
                w_shk = smoothstep(0.212, 0.230, p.z) * smoothstep(0.322, 0.304, p.z)
                shk_wave = math.sin((p.z - 0.215) / 0.046 * 2.0 * math.pi) * 0.009 * w_shk
                dr_leg = 0.018 * w_cuff - 0.009 * w_ankle + 0.011 * w_sole + shk_wave
                p.x += (dx_l / rl) * dr_leg
                p.y += (dy_l / rl) * dr_leg

        # 4. Crisp coiled copper mini-rings along the tail shaft (before the brass J-hook bend!)
        if p.y > 0.40 and 0.48 < p.z < 0.70 and ax < 0.10:
            w_tcoil = smoothstep(0.40, 0.44, p.y) * smoothstep(0.70, 0.65, p.z)
            t_arc = math.hypot(p.y - 0.40, p.z - 0.48)
            t_wave = math.sin(t_arc / 0.068 * 2.0 * math.pi) * 0.012 * w_tcoil
            p.x += math.copysign(t_wave * smoothstep(0.0, 0.025, ax), p.x)
            p.z += t_wave * 0.35

        # 5. Crisp sculpted insulated cheek-guard armor & recessed optical eye orbits (ZERO bug eyes!)
        d_cheek = math.sqrt(((ax - 0.168) / 0.072) ** 2 + ((p.y + 0.468) / 0.072) ** 2 + ((p.z - 0.692) / 0.048) ** 2)
        if d_cheek < 1.0:
            w = smoothstep(1.0, 0.0, d_cheek)
            p.x += math.copysign(0.022 * w, p.x)
            p.y += 0.010 * w

        # Deeply recessed orbital cup directly behind optical eye lenses (wider & deeper for >=94% Hero 3/4 visibility!)
        d_orb = math.sqrt(((ax - eye_center_l.x) / 0.070) ** 2 + ((p.z - eye_center_l.z) / 0.064) ** 2)
        if d_orb < 1.0 and p.y < -0.45:
            w = smoothstep(1.0, 0.0, d_orb)
            p.y += 0.050 * w

        # Crisp protective overhanging insulated brow-visor shield arching cleanly ABOVE eyes
        brow_z = eye_center_l.z + 0.066 - 0.006 * ((ax - eye_center_l.x) / 0.056) ** 2
        d_brow = math.sqrt(((ax - eye_center_l.x) / 0.072) ** 2 + ((p.z - brow_z) / 0.023) ** 2)
        if d_brow < 1.0 and p.y < -0.44:
            w = smoothstep(1.0, 0.0, d_brow)
            p.y -= 0.020 * w
            p.z += 0.011 * w

        # Sleek nose-bridge taper between eyes so BOTH eyes stay >=94% visible in 3/4 Hero view!
        if p.y < -0.50 and ax < 0.086 and p.z > 0.695:
            w_bridge = smoothstep(-0.50, -0.585, p.y) * smoothstep(0.086, 0.0, ax) * smoothstep(0.692, 0.758, p.z)
            p.z -= 0.036 * w_bridge
            p.y += 0.020 * w_bridge

        # 6. Flat planted rubber shock-absorber boot soles resting squarely at Z = 0.000
        if p.z < 0.042:
            if p.z < 0.022:
                p.z = max(0.0, p.z * 0.10)
            # Subtle molded rubber bumper tread notches on front of all 4 rubber boots
            for py_paw, px_paw in ((-0.332, 0.158), (0.216, 0.160)):
                if abs(p.y - py_paw) < 0.070 and p.z < 0.038:
                    tl = ax - px_paw
                    g = math.exp(-((tl - 0.028) / 0.010) ** 2) + math.exp(-((tl + 0.028) / 0.010) ** 2)
                    w_t = smoothstep(py_paw + 0.032, py_paw - 0.030, p.y)
                    p.y += 0.010 * g * w_t

        v.co = p

    min_z = min(v.co.z for v in body_mesh.vertices)
    if abs(min_z) > 1e-6:
        for v in body_mesh.vertices:
            v.co.z -= min_z
        eye_center_l = Vector((eye_center_l.x, eye_center_l.y, eye_center_l.z - min_z))
        neck_p0 = Vector((neck_p0.x, neck_p0.y, neck_p0.z - min_z))
        neck_p1 = Vector((neck_p1.x, neck_p1.y, neck_p1.z - min_z))

    for poly in body_mesh.polygons:
        poly.use_smooth = True
    body_mesh.update()

    unwrap_and_pack_uv0(body_obj, margin=0.012)

    # -------------------------------------------------------------------------
    # Crisp 4-Channel COLOR_0 Material Zone Masking (1:1 with metal_iridescent.gdshader!):
    #   Zone 1 (A=0.0, B=0.0): DARK MATTE VULCANIZED RUBBER (chunky insulated boots z<0.205,
    #                          shoulder/haunch bumper caps, head cowl, deep inter-coil core shaft!)
    #   Zone 2 (A=1.0, B=0.0): GLEAMING BRUSHED COPPER (3.65 oversized helical spring coils,
    #                          exposed leg shock-absorber mini-coils, coiled tail shaft!)
    #   Zone 3 (B=1.0, A=0.9): BRIGHT VOLT-BRASS & CERAMIC INSULATOR RIBS (3 spark-plug ceramic
    #                          collar ribs with dark recessed grooves, twin curved brass terminal
    #                          prongs, central spark-plug terminal post, curved J-hook tail tip!)
    # -------------------------------------------------------------------------
    def is_brass_head_terminal(co: Vector) -> float:
        # Cleanly mask ONLY the twin curved brass electrode prongs & central spark-plug nut post
        # WITHOUT bleeding onto the dark matte vulcanized-rubber forehead cowl!
        prongs = smoothstep(0.835, 0.870, co.z) * smoothstep(0.075, 0.115, abs(co.x)) * smoothstep(-0.30, -0.36, co.y)
        post_r = math.hypot(co.x, co.y + 0.445)
        center_post = smoothstep(0.840, 0.870, co.z) * smoothstep(0.060, 0.042, post_r)
        return max(prongs, center_post)

    def quad_spec(co: Vector, _n: Vector) -> float:
        # 1. Oversized helical copper coils (bright brushed copper on wire ridges, dark core shaft in deep valleys!)
        w_coil, wire_h = eval_helix_profile(co.y, co.x, co.z + min_z)
        torso_coils = w_coil * smoothstep(0.16, 0.34, wire_h)
        # 2. Exposed copper shock-absorber spring struts on upper legs (strictly ABOVE dark rubber boots z >= 0.208!)
        leg_shock_coils = (
            smoothstep(0.202, 0.222, co.z) * smoothstep(0.335, 0.305, co.z)
            * smoothstep(0.08, 0.11, abs(co.x))
            * max(smoothstep(-0.17, -0.21, co.y), smoothstep(0.17, 0.21, co.y))
        )
        # 3. Coiled copper spring tail shaft
        tail_coils = smoothstep(0.39, 0.43, co.y) * smoothstep(0.46, 0.51, co.z)
        # 4. Twin curved brass terminal prongs & spark-plug crown terminal nut post
        brass_terminals = is_brass_head_terminal(co)
        # 5. Subtle glazed sheen on protruding ceramic spark-plug ribs (matte dark in grooves!)
        w_neck, rib_h = eval_ceramic_neck_rib(co)
        ceramic_rib_sheen = w_neck * smoothstep(0.46, 0.72, rib_h) * 0.22
        # Hard-zero rubber boots (z < 0.202) so all 4 boots stay 100% DARK MATTE VULCANIZED RUBBER!
        boot_keepout = smoothstep(0.195, 0.212, co.z)
        raw_spec = max(torso_coils, leg_shock_coils * 0.96, tail_coils, brass_terminals * 0.95, ceramic_rib_sheen)
        return raw_spec * boot_keepout

    def quad_accent(co: Vector, _n: Vector) -> float:
        # 1. Twin curved brass terminal electrode prongs + central spark-plug terminal post (clean dark forehead!)
        brass_prongs = is_brass_head_terminal(co)
        # 2. Crisp porcelain/ceramic spark-plug insulator collar RIBS (bright ribs vs dark recessed grooves!)
        w_neck, rib_h = eval_ceramic_neck_rib(co)
        ceramic_ribs = w_neck * smoothstep(0.38, 0.66, rib_h) * 0.92
        # 3. Sculpted curved brass ground-electrode spark-gap J-hook at tail tip!
        tail_j_hook = smoothstep(0.42, 0.50, co.y) * smoothstep(0.67, 0.73, co.z)
        # 4. Subtle brass contact-ring collar at front hex retaining flange edge
        hex_bevel_lip = (
            smoothstep(-0.31, -0.335, co.y) * smoothstep(-0.365, -0.340, co.y)
            * smoothstep(0.46, 0.54, co.z) * 0.52
        )
        # 5. Warm brushed highlight along outer crests of copper spring wires (subtle so coils stay rich COPPER!)
        w_coil, wire_h = eval_helix_profile(co.y, co.x, co.z + min_z)
        coil_ridge_glint = w_coil * smoothstep(0.86, 1.0, wire_h) * 0.22
        # Hard-zero rubber boots (z < 0.202) -> pure dark vulcanized rubber boots!
        boot_keepout = smoothstep(0.195, 0.212, co.z)
        raw_acc = max(brass_prongs, ceramic_ribs, tail_j_hook, hex_bevel_lip, coil_ridge_glint)
        return raw_acc * boot_keepout

    bake_vertex_colors(body_mesh, quad_accent, quad_spec, ao_samples=36, ao_distance=0.38, smooth_rg=0.18)

    body_mat = create_body_material(
        "Mat_Body_Quadruped",
        primary_rgb=(0.10, 0.12, 0.16),      # Dark matte vulcanized rubber boots, head cowl & bumper caps!
        secondary_rgb=(0.94, 0.86, 0.48),    # Bright volt-brass electrode prongs, ceramic ribs & J-hook!
        spec_rgb=(0.88, 0.44, 0.20),         # Rich gleaming satin-brushed copper helical tension-spring coils!
        matte_roughness=0.84,                # True matte vulcanized rubber
        spec_roughness=0.24,                 # Crisp satin-brushed copper & brass metal
        matte_metallic=0.06,
        spec_metallic=0.72,
        shadow_tint_rgb=(0.07, 0.08, 0.14),
        coat_on_spec=0.0,
    )
    body_mesh.materials.append(body_mat)

    eye_img = create_stylized_eye_image(
        "Tex_Eyes_Quadruped",
        iris_inner_rgb=(0.30, 0.98, 0.96),
        iris_outer_rgb=(0.05, 0.34, 0.68),
        pupil_style="lynx",
        size=256,
    )
    eye_mat = create_eye_material("Mat_Eyes_Quadruped", eye_img, emission_strength=0.26)

    eyes_obj = build_eyes_mesh(
        "Eyes",
        eye_center_l=eye_center_l,
        eye_radius=eye_radius,
        eye_yaw_rad=math.radians(21.0),
        eye_pitch_rad=math.radians(-2.0),
        eye_mat=eye_mat,
        back_flatten=0.28,
        almond_skew=0.12,
    )

    z_off = -min_z
    bone_defs = [
        ("Root", None, Vector((0.0, 0.0, 0.0)), Vector((0.0, -0.18, 0.0)), True),
        ("Pelvis", "Root", Vector((0.0, 0.28, 0.45 + z_off)), Vector((0.0, 0.10, 0.46 + z_off)), True),
        ("Spine", "Pelvis", Vector((0.0, 0.10, 0.46 + z_off)), Vector((0.0, -0.09, 0.48 + z_off)), True),
        ("Chest", "Spine", Vector((0.0, -0.09, 0.48 + z_off)), Vector((0.0, -0.28, 0.52 + z_off)), True),
        ("Neck", "Chest", Vector((0.0, -0.28, 0.52 + z_off)), Vector((0.0, -0.42, 0.68 + z_off)), True),
        ("Head", "Neck", Vector((0.0, -0.42, 0.68 + z_off)), Vector((0.0, -0.61, 0.72 + z_off)), True),
        ("Eye_L", "Head", eye_center_l, eye_center_l + Vector((0.0, -0.05, 0.0)), True),
        ("Eye_R", "Head", Vector((-eye_center_l.x, eye_center_l.y, eye_center_l.z)),
         Vector((-eye_center_l.x, eye_center_l.y - 0.05, eye_center_l.z)), True),
        ("Ear_L", "Head", Vector((0.125, -0.456, 0.81 + z_off)), Vector((0.185, -0.375, 1.05 + z_off)), True),
        ("Ear_R", "Head", Vector((-0.125, -0.456, 0.81 + z_off)), Vector((-0.185, -0.375, 1.05 + z_off)), True),
        # Front Legs (hex shoulder -> copper shock strut -> chunky rubber boot!)
        ("Leg_FL_Upper", "Chest", Vector((0.168, -0.268, 0.42 + z_off)), Vector((0.160, -0.244, 0.228 + z_off)), True),
        ("Leg_FL_Lower", "Leg_FL_Upper", Vector((0.160, -0.244, 0.228 + z_off)), Vector((0.158, -0.268, 0.055 + z_off)), True),
        ("Leg_FL_Foot", "Leg_FL_Lower", Vector((0.158, -0.268, 0.055 + z_off)), Vector((0.158, -0.345, 0.025 + z_off)), True),
        ("Leg_FR_Upper", "Chest", Vector((-0.168, -0.268, 0.42 + z_off)), Vector((-0.160, -0.244, 0.228 + z_off)), True),
        ("Leg_FR_Lower", "Leg_FR_Upper", Vector((-0.160, -0.244, 0.228 + z_off)), Vector((-0.158, -0.268, 0.055 + z_off)), True),
        ("Leg_FR_Foot", "Leg_FR_Lower", Vector((-0.158, -0.268, 0.055 + z_off)), Vector((-0.158, -0.345, 0.025 + z_off)), True),
        # Back Legs (rubber haunch -> copper shock strut -> chunky rubber boot!)
        ("Leg_BL_Upper", "Pelvis", Vector((0.176, 0.265, 0.41 + z_off)), Vector((0.164, 0.236, 0.222 + z_off)), True),
        ("Leg_BL_Lower", "Leg_BL_Upper", Vector((0.164, 0.236, 0.222 + z_off)), Vector((0.162, 0.292, 0.055 + z_off)), True),
        ("Leg_BL_Foot", "Leg_BL_Lower", Vector((0.162, 0.292, 0.055 + z_off)), Vector((0.160, 0.205, 0.025 + z_off)), True),
        ("Leg_BR_Upper", "Pelvis", Vector((-0.176, 0.265, 0.41 + z_off)), Vector((-0.164, 0.236, 0.222 + z_off)), True),
        ("Leg_BR_Lower", "Leg_BR_Upper", Vector((-0.164, 0.236, 0.222 + z_off)), Vector((-0.162, 0.292, 0.055 + z_off)), True),
        ("Leg_BR_Foot", "Leg_BR_Lower", Vector((-0.162, 0.292, 0.055 + z_off)), Vector((-0.160, 0.205, 0.025 + z_off)), True),
        # Coiled Copper Tail + Ground-Electrode J-Hook
        ("Tail_01", "Pelvis", Vector((0.0, 0.37, 0.48 + z_off)), Vector((0.0, 0.53, 0.59 + z_off)), True),
        ("Tail_02", "Tail_01", Vector((0.0, 0.53, 0.59 + z_off)), Vector((0.0, 0.60, 0.74 + z_off)), True),
        ("Tail_03", "Tail_02", Vector((0.0, 0.60, 0.74 + z_off)), Vector((0.0, 0.49, 0.83 + z_off)), True),
        # Non-Deforming Modular Sockets (cleanly aligned with spark-plug terminal post, oversized coils & J-hook!)
        ("Socket_Head_Crest", "Head", Vector((0.0, -0.438, 0.935 + z_off)), Vector((0.0, -0.438, 1.055 + z_off)), False),
        ("Socket_Back_Shell", "Chest", Vector((0.0, -0.01, 0.70 + z_off)), Vector((0.0, -0.01, 0.82 + z_off)), False),
        ("Socket_Torso_Shell", "Chest", Vector((0.0, -0.02, 0.50 + z_off)), Vector((0.0, -0.02, 0.62 + z_off)), False),
        ("Socket_Tail_Tip", "Tail_03", Vector((0.0, 0.51, 0.82 + z_off)), Vector((0.0, 0.45, 0.88 + z_off)), False),
    ]
    arm_obj = build_armature("Armature", bone_defs)

    bone_capsules: Dict[str, Tuple[Vector, Vector, float, str]] = {}
    fam_map = {
        "Pelvis": ("core", 0.185),
        "Spine": ("core", 0.215),
        "Chest": ("core", 0.195),
        "Neck": ("core", 0.145),
        "Head": ("head", 0.165),
        "Ear_L": ("ear_l", 0.085),
        "Ear_R": ("ear_r", 0.085),
        "Leg_FL_Upper": ("leg_fl", 0.092),
        "Leg_FL_Lower": ("leg_fl", 0.094),
        "Leg_FL_Foot": ("leg_fl", 0.100),
        "Leg_FR_Upper": ("leg_fr", 0.092),
        "Leg_FR_Lower": ("leg_fr", 0.094),
        "Leg_FR_Foot": ("leg_fr", 0.100),
        "Leg_BL_Upper": ("leg_bl", 0.096),
        "Leg_BL_Lower": ("leg_bl", 0.094),
        "Leg_BL_Foot": ("leg_bl", 0.100),
        "Leg_BR_Upper": ("leg_br", 0.096),
        "Leg_BR_Lower": ("leg_br", 0.094),
        "Leg_BR_Foot": ("leg_br", 0.100),
        "Tail_01": ("tail", 0.090),
        "Tail_02": ("tail", 0.080),
        "Tail_03": ("tail", 0.075),
    }
    for bname, _p, head, tail, use_def in bone_defs:
        if use_def and bname in fam_map:
            bfam, rad = fam_map[bname]
            bone_capsules[bname] = (head, tail, rad, bfam)

    def quad_region_fn(p: Vector) -> str:
        if p.y > 0.38 and p.z > 0.36 + z_off:
            return "tail"
        # Include full curved brass terminal prongs cleanly in head_l/head_r
        if p.y < -0.28 and p.z > 0.64 + z_off:
            return "head_l" if p.x >= 0 else "head_r"
        if p.y < 0.0:
            return "front_l" if p.x >= 0 else "front_r"
        return "rear_l" if p.x >= 0 else "rear_r"

    allowed_fams = {
        "head_l": ("head", "core", "ear_l"),
        "head_r": ("head", "core", "ear_r"),
        "front_l": ("core", "leg_fl", "head"),
        "front_r": ("core", "leg_fr", "head"),
        "rear_l": ("core", "leg_bl", "tail"),
        "rear_r": ("core", "leg_br", "tail"),
        "tail": ("tail", "core"),
    }

    assign_smooth_skin_weights(body_obj, arm_obj, bone_capsules, quad_region_fn, allowed_fams, smooth_iters=10)

    for mesh_obj in (body_obj, eyes_obj):
        mesh_obj.parent = arm_obj
        mod = mesh_obj.modifiers.new("Armature", "ARMATURE")
        mod.object = arm_obj

    # 8 Synchronized Shape Keys (tightly bounded stretch <= 2.1x across ALL stress poses!)
    head_pivot = Vector((0.0, -0.42, 0.68 + z_off))
    torso_mid_z = 0.475 + z_off

    for mesh_obj in (body_obj, eyes_obj):
        is_eyes = (mesh_obj is eyes_obj)
        mesh_obj.shape_key_add(name="Basis", from_mix=False)
        basis_coords = [v.co.copy() for v in mesh_obj.data.vertices]

        for sk_name in ALL_SHAPE_KEYS:
            sk = mesh_obj.shape_key_add(name=sk_name, from_mix=False)
            for vi, base_p in enumerate(basis_coords):
                p = base_p.copy()
                ax = abs(p.x)

                if sk_name == "torso_roundness":
                    if not is_eyes:
                        wt = (
                            smoothstep(0.32, 0.16, p.y)
                            * smoothstep(-0.34, -0.18, p.y)
                            * smoothstep(0.26 + z_off, 0.38 + z_off, p.z)
                        )
                        p.x *= (1.0 + 0.15 * wt)
                        p.z = torso_mid_z + (p.z - torso_mid_z) * (1.0 + 0.12 * wt)

                elif sk_name == "torso_elongation":
                    dy_half = 0.052
                    if p.y <= -0.25:
                        dy = -dy_half
                    elif p.y >= 0.25:
                        dy = dy_half
                    else:
                        dy = dy_half * (p.y / 0.25)
                    p.y += dy

                elif sk_name == "limb_length_ratio":
                    dz_leg = 0.062
                    if p.z <= 0.042:
                        dz = 0.0
                    elif p.z >= 0.36 + z_off:
                        dz = dz_leg
                    else:
                        dz = dz_leg * smoothstep(0.042, 0.36 + z_off, p.z)
                    p.z += dz

                elif sk_name == "head_scale_ratio":
                    wh = 1.0 if is_eyes else (
                        smoothstep(-0.35, -0.45, p.y) * smoothstep(0.58 + z_off, 0.68 + z_off, p.z)
                    )
                    scale = 1.0 + 0.13 * wh
                    p = head_pivot + (p - head_pivot) * scale

                elif sk_name == "crest_prominence":
                    if not is_eyes:
                        w_head_crest = smoothstep(0.81 + z_off, 0.98 + z_off, p.z) * smoothstep(-0.28, -0.40, p.y)
                        w_coil_top = (
                            smoothstep(0.60 + z_off, 0.70 + z_off, p.z)
                            * smoothstep(0.20, 0.06, p.y)
                            * smoothstep(-0.22, -0.08, p.y)
                        )
                        p.z += 0.040 * w_head_crest + 0.022 * w_coil_top
                        p.x += math.copysign(0.016 * w_head_crest * smoothstep(0.10, 0.20, ax), p.x)

                elif sk_name == "tail_volume":
                    if not is_eyes:
                        w_tail = smoothstep(0.36, 0.50, p.y) * smoothstep(0.40 + z_off, 0.52 + z_off, p.z)
                        p.x *= (1.0 + 0.22 * w_tail)
                        p.y += 0.020 * w_tail
                        p.z += 0.018 * w_tail

                elif sk_name == "face_blink":
                    if is_eyes:
                        c_eye = Vector((math.copysign(eye_center_l.x, p.x), eye_center_l.y, eye_center_l.z))
                        p.z = c_eye.z + (p.z - c_eye.z) * 0.40
                        p.y += 0.004
                    else:
                        d_upper = math.sqrt(((ax - eye_center_l.x) / 0.068) ** 2 + ((p.z - (eye_center_l.z + 0.050)) / 0.048) ** 2)
                        if d_upper < 1.0 and p.y < -0.45:
                            w = smoothstep(1.0, 0.0, d_upper)
                            p.z -= 0.013 * w
                            p.y -= 0.005 * w
                        d_lower = math.sqrt(((ax - eye_center_l.x) / 0.064) ** 2 + ((p.z - (eye_center_l.z - 0.042)) / 0.042) ** 2)
                        if d_lower < 1.0 and p.y < -0.45:
                            w = smoothstep(1.0, 0.0, d_lower)
                            p.z += 0.008 * w

                elif sk_name == "face_fierce":
                    if is_eyes:
                        c_eye = Vector((math.copysign(eye_center_l.x, p.x), eye_center_l.y, eye_center_l.z))
                        p.z = c_eye.z + (p.z - c_eye.z) * 0.85
                    else:
                        d_brow = math.sqrt(((ax - eye_center_l.x) / 0.078) ** 2 + ((p.z - (eye_center_l.z + 0.055)) / 0.044) ** 2)
                        if d_brow < 1.0 and p.y < -0.44:
                            w = smoothstep(1.0, 0.0, d_brow)
                            t_in = clamp((eye_center_l.x - ax) / 0.058, -1.0, 1.0)
                            p.z -= 0.011 * w * t_in + 0.003 * w
                            p.y -= 0.007 * w

                sk.data[vi].co = p

    _author_quadruped_animations(arm_obj)

    collider_entry = compute_colliders_metadata(
        archetype="quadruped",
        arm_obj=arm_obj,
        meshes=[body_obj, eyes_obj],
        foot_bones=[
            ("Leg_FL_Foot", Vector((0.158, -0.305, 0.0)), 0.092),
            ("Leg_FR_Foot", Vector((-0.158, -0.305, 0.0)), 0.092),
            ("Leg_BL_Foot", Vector((0.160, 0.248, 0.0)), 0.092),
            ("Leg_BR_Foot", Vector((-0.160, 0.248, 0.0)), 0.092),
        ],
        head_radius=0.180,
        torso_radius=0.250,
        pelvis_radius=0.200,
    )

    glb_path = out_dir / "quadruped_template.glb"
    usdz_path = out_dir / "quadruped_template.usdz"
    turnaround_path = out_dir / "quadruped_turnaround.png"
    export_archetype_assets(arm_obj, [body_obj, eyes_obj], glb_path, usdz_path, turnaround_path)

    return {
        "archetype": "quadruped",
        "glb": str(glb_path),
        "usdz": str(usdz_path),
        "turnaround": str(turnaround_path),
        "build_time_ms": round((time.perf_counter() - t0) * 1000.0, 1),
        "colliders": collider_entry,
    }


def _author_quadruped_animations(arm_obj: bpy.types.Object) -> None:
    """Shared 5 canonical NLA animations for both quadruped and quadruped_damper."""
    idle_bones = ("Pelvis", "Spine", "Chest", "Neck", "Head", "Ear_L", "Ear_R", "Tail_01", "Tail_02")
    author_action_on_nla(arm_obj, "Idle_Breath", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, -7.0 if b.startswith("Tail") else 0.0)) for b in idle_bones},
        30: {
            "Pelvis": ((0.0, 0.0, 0.012), (2.0, 0.0, 0.0)),
            "Spine": (None, (-2.5, 0.0, 0.0)),
            "Chest": (None, (-2.5, 0.0, 0.0)),
            "Neck": (None, (3.5, 0.0, 2.0)),
            "Head": (None, (-3.0, 2.5, 0.0)),
            "Ear_L": (None, (4.0, 5.0, 0.0)),
            "Ear_R": (None, (4.0, -5.0, 0.0)),
            "Tail_01": (None, (5.0, 0.0, 9.0)),
            "Tail_02": (None, (6.0, 0.0, 11.0)),
        },
        60: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, -7.0 if b.startswith("Tail") else 0.0)) for b in idle_bones},
    })

    author_action_on_nla(arm_obj, "Walk_Cycle", {
        1: {
            "Pelvis": ((0.0, 0.0, 0.0), (2.0, 2.5, 0.0)),
            "Spine": (None, (-2.5, -2.0, 0.0)),
            "Head": (None, (3.0, 0.0, 0.0)),
            "Leg_FL_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_FL_Lower": (None, (12.0, 0.0, 0.0)),
            "Leg_FR_Upper": (None, (16.0, 0.0, 0.0)),
            "Leg_FR_Lower": (None, (9.0, 0.0, 0.0)),
            "Leg_BL_Upper": (None, (16.0, 0.0, 0.0)),
            "Leg_BL_Lower": (None, (-10.0, 0.0, 0.0)),
            "Leg_BR_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_BR_Lower": (None, (12.0, 0.0, 0.0)),
            "Tail_01": (None, (5.0, 0.0, -9.0)),
        },
        9: {
            "Pelvis": ((0.0, 0.0, 0.020), (-2.0, 0.0, 0.0)),
            "Spine": (None, (3.5, 0.0, 0.0)),
            "Head": (None, (-3.5, 0.0, 0.0)),
            "Leg_FL_Upper": (None, (0.0, 0.0, 0.0)),
            "Leg_FL_Lower": (None, (4.0, 0.0, 0.0)),
            "Leg_FR_Upper": (None, (-7.0, 0.0, 0.0)),
            "Leg_FR_Lower": (None, (20.0, 0.0, 0.0)),
            "Leg_BL_Upper": (None, (-7.0, 0.0, 0.0)),
            "Leg_BL_Lower": (None, (16.0, 0.0, 0.0)),
            "Leg_BR_Upper": (None, (0.0, 0.0, 0.0)),
            "Leg_BR_Lower": (None, (4.0, 0.0, 0.0)),
            "Tail_01": (None, (-4.0, 0.0, 0.0)),
        },
        17: {
            "Pelvis": ((0.0, 0.0, 0.0), (2.0, -2.5, 0.0)),
            "Spine": (None, (-2.5, 2.0, 0.0)),
            "Head": (None, (3.0, 0.0, 0.0)),
            "Leg_FL_Upper": (None, (16.0, 0.0, 0.0)),
            "Leg_FL_Lower": (None, (9.0, 0.0, 0.0)),
            "Leg_FR_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_FR_Lower": (None, (12.0, 0.0, 0.0)),
            "Leg_BL_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_BL_Lower": (None, (12.0, 0.0, 0.0)),
            "Leg_BR_Upper": (None, (16.0, 0.0, 0.0)),
            "Leg_BR_Lower": (None, (-10.0, 0.0, 0.0)),
            "Tail_01": (None, (5.0, 0.0, 9.0)),
        },
        25: {
            "Pelvis": ((0.0, 0.0, 0.020), (-2.0, 0.0, 0.0)),
            "Spine": (None, (3.5, 0.0, 0.0)),
            "Head": (None, (-3.5, 0.0, 0.0)),
            "Leg_FL_Upper": (None, (-7.0, 0.0, 0.0)),
            "Leg_FL_Lower": (None, (20.0, 0.0, 0.0)),
            "Leg_FR_Upper": (None, (0.0, 0.0, 0.0)),
            "Leg_FR_Lower": (None, (4.0, 0.0, 0.0)),
            "Leg_BL_Upper": (None, (0.0, 0.0, 0.0)),
            "Leg_BL_Lower": (None, (4.0, 0.0, 0.0)),
            "Leg_BR_Upper": (None, (-7.0, 0.0, 0.0)),
            "Leg_BR_Lower": (None, (16.0, 0.0, 0.0)),
            "Tail_01": (None, (-4.0, 0.0, 0.0)),
        },
        33: {
            "Pelvis": ((0.0, 0.0, 0.0), (2.0, 2.5, 0.0)),
            "Spine": (None, (-2.5, -2.0, 0.0)),
            "Head": (None, (3.0, 0.0, 0.0)),
            "Leg_FL_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_FL_Lower": (None, (12.0, 0.0, 0.0)),
            "Leg_FR_Upper": (None, (16.0, 0.0, 0.0)),
            "Leg_FR_Lower": (None, (9.0, 0.0, 0.0)),
            "Leg_BL_Upper": (None, (16.0, 0.0, 0.0)),
            "Leg_BL_Lower": (None, (-10.0, 0.0, 0.0)),
            "Leg_BR_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_BR_Lower": (None, (12.0, 0.0, 0.0)),
            "Tail_01": (None, (5.0, 0.0, -9.0)),
        },
    })

    atk_bones = ("Pelvis", "Spine", "Chest", "Neck", "Head", "Ear_L", "Ear_R", "Leg_FL_Upper", "Leg_FR_Upper", "Leg_BL_Upper", "Leg_BR_Upper", "Tail_01")
    author_action_on_nla(arm_obj, "Attack_Strike", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in atk_bones},
        9: {
            "Pelvis": ((0.0, 0.05, -0.042), (-9.0, 0.0, 0.0)),
            "Spine": (None, (8.0, 0.0, 0.0)),
            "Chest": (None, (6.0, 0.0, 0.0)),
            "Neck": (None, (-10.0, 0.0, 0.0)),
            "Head": (None, (10.0, 0.0, 0.0)),
            "Ear_L": (None, (-12.0, 0.0, 8.0)),
            "Ear_R": (None, (-12.0, 0.0, -8.0)),
            "Leg_FL_Upper": (None, (-16.0, 0.0, 0.0)),
            "Leg_FR_Upper": (None, (-16.0, 0.0, 0.0)),
            "Leg_BL_Upper": (None, (-18.0, 0.0, 0.0)),
            "Leg_BR_Upper": (None, (-18.0, 0.0, 0.0)),
            "Tail_01": (None, (-12.0, 0.0, 0.0)),
        },
        16: {
            "Pelvis": ((0.0, -0.085, 0.022), (9.0, 0.0, 0.0)),
            "Spine": (None, (-8.0, 0.0, 0.0)),
            "Chest": (None, (-8.0, 0.0, 0.0)),
            "Neck": (None, (12.0, 0.0, 0.0)),
            "Head": (None, (-9.0, 0.0, 0.0)),
            "Ear_L": (None, (-12.0, -4.0, 6.0)),
            "Ear_R": (None, (-12.0, 4.0, -6.0)),
            "Leg_FL_Upper": (None, (-20.0, 0.0, 0.0)),
            "Leg_FR_Upper": (None, (-20.0, 0.0, 0.0)),
            "Leg_BL_Upper": (None, (18.0, 0.0, 0.0)),
            "Leg_BR_Upper": (None, (18.0, 0.0, 0.0)),
            "Tail_01": (None, (16.0, 0.0, 0.0)),
        },
        30: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in atk_bones},
    })

    hit_bones = ("Pelvis", "Spine", "Neck", "Head", "Ear_L", "Ear_R")
    author_action_on_nla(arm_obj, "Hit_React", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in hit_bones},
        7: {
            "Pelvis": ((0.0, 0.06, -0.018), (-10.0, 0.0, 4.0)),
            "Spine": (None, (10.0, 0.0, -4.0)),
            "Neck": (None, (-11.0, 0.0, 0.0)),
            "Head": (None, (-10.0, 6.0, 0.0)),
            "Ear_L": (None, (-14.0, -8.0, 0.0)),
            "Ear_R": (None, (-14.0, 8.0, 0.0)),
        },
        24: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in hit_bones},
    })

    sq_bones = ("Pelvis", "Spine", "Chest", "Neck", "Head", "Leg_FL_Upper", "Leg_FL_Lower", "Leg_FR_Upper", "Leg_FR_Lower", "Leg_BL_Upper", "Leg_BL_Lower", "Leg_BR_Upper", "Leg_BR_Lower", "Tail_01", "Tail_02")
    author_action_on_nla(arm_obj, "Stress_Squat", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in sq_bones},
        15: {
            "Pelvis": ((0.0, 0.014, -0.088), (-8.0, 0.0, 0.0)),
            "Spine": (None, (10.0, 0.0, 0.0)),
            "Chest": (None, (9.0, 0.0, 0.0)),
            "Neck": (None, (-16.0, 0.0, 0.0)),
            "Head": (None, (14.0, 0.0, 0.0)),
            "Leg_FL_Upper": (None, (26.0, 0.0, 0.0)),
            "Leg_FL_Lower": (None, (-36.0, 0.0, 0.0)),
            "Leg_FR_Upper": (None, (26.0, 0.0, 0.0)),
            "Leg_FR_Lower": (None, (-36.0, 0.0, 0.0)),
            "Leg_BL_Upper": (None, (-28.0, 0.0, 0.0)),
            "Leg_BL_Lower": (None, (38.0, 0.0, 0.0)),
            "Leg_BR_Upper": (None, (-28.0, 0.0, 0.0)),
            "Leg_BR_Lower": (None, (38.0, 0.0, 0.0)),
            "Tail_01": (None, (15.0, 0.0, 0.0)),
            "Tail_02": (None, (12.0, 0.0, 0.0)),
        },
        30: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in sq_bones},
    })


# ---------------------------------------------------------------------------
# Archetype 3: quadruped_damper (Plushdamper - Stitched Quilted Cushion / DAMPER)
# ---------------------------------------------------------------------------

def build_quadruped_damper(out_dir: Path) -> Dict:
    t0 = time.perf_counter()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30

    cage = OrganicQuadCage()
    rx_ax = Vector((1.0, 0.0, 0.0))

    def spine_up(pitch_deg: float) -> Vector:
        rad = math.radians(pitch_deg)
        return Vector((0.0, math.sin(rad), math.cos(rad))).normalized()

    # 14-ring Cozy Stitched Quilted Cushion-Bolster Quadruped:
    # Raised piped end-seam welts framing 3 puffy quilted bolster panels with tufted button dimples,
    # floppy woven-knit pillow ears, and cushioned paws!
    rings = [
        # 0: Rear bolster pillow end-cap
        RingSpec(Vector((0.0, 0.375, 0.435)), rx_ax, spine_up(8.0), 0.170, 0.145, 0.135, 0.0, "pelvis", crease=0.78, shape_mode="bolster"),
        # 1: Rear raised PIPED SEAM WELT framing rear cushion edge (BL/BR legs row 0-1!)
        RingSpec(Vector((0.0, 0.305, 0.445)), rx_ax, spine_up(2.0), 0.228, 0.188, 0.168, 0.0, "pelvis", crease=0.82, shape_mode="bolster", long_creases=(1, 4, 7, 10)),
        # 2: Quilted Cushion Panel 1 (rear plump pillow bay)
        RingSpec(Vector((0.0, 0.180, 0.460)), rx_ax, spine_up(0.0), 0.248, 0.214, 0.182, 0.0, "torso", crease=0.08, shape_mode="bolster", long_creases=(1, 4, 7, 10)),
        # 3: Quilted Cross-Stitch Seam Valley 1 (crisp cinched upholstery valley!)
        RingSpec(Vector((0.0, 0.055, 0.464)), rx_ax, spine_up(0.0), 0.204, 0.166, 0.162, 0.0, "torso", crease=0.78, shape_mode="bolster", long_creases=(1, 4, 7, 10)),
        # 4: Quilted Cushion Panel 2 (mid plump pillow bay)
        RingSpec(Vector((0.0, -0.070, 0.475)), rx_ax, spine_up(0.0), 0.252, 0.218, 0.186, 0.0, "torso", crease=0.08, shape_mode="bolster", long_creases=(1, 4, 7, 10)),
        # 5: Quilted Cross-Stitch Seam Valley 2 (crisp cinched upholstery valley!)
        RingSpec(Vector((0.0, -0.185, 0.482)), rx_ax, spine_up(2.0), 0.208, 0.170, 0.164, 0.0, "chest", crease=0.78, shape_mode="bolster", long_creases=(1, 4, 7, 10)),
        # 6: Front Cushion Panel + PIPED COLLAR SEAM WELT (FL/FR legs row 5-6!)
        RingSpec(Vector((0.0, -0.285, 0.495)), rx_ax, spine_up(10.0), 0.236, 0.198, 0.178, 0.0, "chest", crease=0.84, shape_mode="bolster"),
        # 7: Front cushion bolster taper
        RingSpec(Vector((0.0, -0.345, 0.545)), rx_ax, spine_up(24.0), 0.182, 0.156, 0.148, 0.15, "chest", crease=0.45),
        # 8: Soft stuffed plush neck (UV seam ring!)
        RingSpec(Vector((0.0, -0.382, 0.605)), rx_ax, spine_up(30.0), 0.148, 0.132, 0.128, 0.10, "neck", seam_ring=True),
        # 9: Broad huggable pillow-plush cranium & wide stitched cheeks
        RingSpec(Vector((0.0, -0.445, 0.695)), rx_ax, spine_up(12.0), 0.208, 0.168, 0.148, 0.24, "head"),
        # 10: Cozy mid-face button-eye plane
        RingSpec(Vector((0.0, -0.530, 0.695)), rx_ax, spine_up(4.0), 0.178, 0.142, 0.122, 0.20, "head"),
        # 11: Soft rounded plush snout cushion
        RingSpec(Vector((0.0, -0.600, 0.668)), rx_ax, spine_up(0.0), 0.118, 0.088, 0.080, 0.16, "head"),
        # 12: Plush nose pillow cap
        RingSpec(Vector((0.0, -0.642, 0.658)), rx_ax, spine_up(0.0), 0.072, 0.056, 0.054, 0.12, "head"),
    ]
    cage.build_loft(rings, n_seg=12)

    # Ventral midline UV seam (vert 5)
    for i in range(len(cage.loft_rings) - 1):
        e = cage.bm.edges.get((cage.loft_rings[i][5], cage.loft_rings[i + 1][5]))
        if e:
            e.seam = True

    # Collect patch faces BEFORE extrusions
    leg_bl_patch = [cage.loft_faces[1][3]]         # 4-vert cushioned hind-left leg
    leg_br_patch = [cage.loft_faces[1][7]]         # 4-vert cushioned hind-right leg
    leg_fl_patch = [cage.loft_faces[5][3]]         # 4-vert cushioned front-left leg
    leg_fr_patch = [cage.loft_faces[5][7]]         # 4-vert cushioned front-right leg
    ear_l_patch = [cage.loft_faces[9][1]]          # 4-vert FLOPPY quilted left ear (exits side-upper head!)
    ear_r_patch = [cage.loft_faces[9][9]]          # 4-vert FLOPPY quilted right ear
    head_crest_patch = [cage.loft_faces[9][11]]    # 4-vert stitched yarn crown tuft
    back_shell_patch = [cage.loft_faces[3][11]]    # 4-vert central quilted saddle-bolster welt
    tail_patch = [cage.loft_faces[0][11]]          # 4-vert puffy pom-bob bolster tail

    ax_x = Vector((1.0, 0.0, 0.0))
    ax_fwd = Vector((0.0, -1.0, 0.0))
    ax_z = Vector((0.0, 0.0, 1.0))

    # 1. Stubby Cushioned Front Bolster Legs & Soft Paws (Z = 0.000)
    for side, patch, reg, foot_reg in (
        (1.0, leg_fl_patch, "leg_fl", "foot_fl"),
        (-1.0, leg_fr_patch, "leg_fr", "foot_fr"),
    ):
        ax_lat = Vector((side, 0.0, 0.0))
        stations = [
            (Vector((side * 0.188, -0.220, 0.315)), ax_lat, ax_fwd, 0.088, 0.095, 0.15),
            (Vector((side * 0.182, -0.210, 0.195)), ax_lat, ax_fwd, 0.076, 0.080, 0.20),
            (Vector((side * 0.178, -0.225, 0.092)), ax_lat, ax_fwd, 0.068, 0.072, 0.45),  # stitched ankle cuff!
            (Vector((side * 0.178, -0.265, 0.032)), ax_lat, ax_fwd, 0.082, 0.094, 0.25),
        ]
        cage.extrude_appendage(
            patch, stations, region=reg, cap_offset=Vector((0.0, -0.025, -0.015)),
            tip_region=foot_reg, tip_rings=1,
        )

    # 2. Stubby Cushioned Hind Bolster Legs & Soft Paws (Z = 0.000)
    for side, patch, reg, foot_reg in (
        (1.0, leg_bl_patch, "leg_bl", "foot_bl"),
        (-1.0, leg_br_patch, "leg_br", "foot_br"),
    ):
        ax_lat = Vector((side, 0.0, 0.0))
        stations = [
            (Vector((side * 0.194, 0.240, 0.310)), ax_lat, ax_fwd, 0.090, 0.098, 0.15),
            (Vector((side * 0.186, 0.235, 0.190)), ax_lat, ax_fwd, 0.076, 0.082, 0.20),
            (Vector((side * 0.180, 0.275, 0.095)), ax_lat, ax_fwd, 0.068, 0.072, 0.45),  # stitched ankle cuff!
            (Vector((side * 0.178, 0.235, 0.032)), ax_lat, ax_fwd, 0.082, 0.094, 0.25),
        ]
        cage.extrude_appendage(
            patch, stations, region=reg, cap_offset=Vector((0.0, -0.025, -0.015)),
            tip_region=foot_reg, tip_rings=1,
        )

    # 3. SOFT WOVEN-KNIT FLOPPY PILLOW BUTTON-EARS (cozy draping bolster ears framing the cheeks!)
    for side, patch, reg in (
        (1.0, ear_l_patch, "ear_l"),
        (-1.0, ear_r_patch, "ear_r"),
    ):
        ax_tilt1 = Vector((side * 0.50, 0.0, 0.87)).normalized()
        ax_tilt2 = Vector((side * 0.94, 0.0, 0.34)).normalized()
        ear_stations = [
            (Vector((side * 0.222, -0.460, 0.758)), ax_fwd, ax_tilt1, 0.068, 0.038, 0.22),
            (Vector((side * 0.258, -0.452, 0.680)), ax_fwd, ax_tilt2, 0.082, 0.036, 0.30),
            (Vector((side * 0.264, -0.440, 0.585)), ax_fwd, Vector((side, 0.0, 0.0)), 0.072, 0.032, 0.25),
        ]
        cage.extrude_appendage(
            patch, ear_stations, region=reg, cap_offset=Vector((side * 0.008, 0.008, -0.044)),
        )

    # 4. Cozy Stitched Yarn Crown Tuft
    hc_stations = [
        (Vector((0.0, -0.455, 0.855)), ax_x, ax_fwd, 0.056, 0.062, 0.25),
        (Vector((0.0, -0.440, 0.905)), ax_x, ax_fwd, 0.046, 0.050, 0.20),
    ]
    cage.extrude_appendage(
        head_crest_patch, hc_stations, region="crest", cap_offset=Vector((0.0, 0.008, 0.032)),
    )

    # 5. Soft Quilted Cushion Center Pillow-Welt Boss
    bs_stations = [
        (Vector((0.0, -0.04, 0.680)), ax_x, ax_fwd, 0.095, 0.130, 0.30),
        (Vector((0.0, -0.04, 0.710)), ax_x, ax_fwd, 0.065, 0.095, 0.25),
    ]
    cage.extrude_appendage(
        back_shell_patch, bs_stations, region="back_shell", cap_offset=Vector((0.0, 0.0, 0.016)),
    )

    # 6. Puffy Tufted Pom-Bob Bolster Tail!
    tail_stations = [
        (Vector((0.0, 0.435, 0.505)), ax_x, Vector((0.0, -0.45, 0.89)).normalized(), 0.068, 0.064, 0.20),
        (Vector((0.0, 0.520, 0.565)), ax_x, Vector((0.0, -0.70, 0.71)).normalized(), 0.056, 0.054, 0.45),
        (Vector((0.0, 0.565, 0.655)), ax_x, Vector((0.0, -0.94, 0.34)).normalized(), 0.088, 0.088, 0.15),  # big fluffy pom-bob!
        (Vector((0.0, 0.555, 0.735)), ax_x, Vector((0.0, -0.88, -0.48)).normalized(), 0.066, 0.066, 0.15),
    ]
    cage.extrude_appendage(
        tail_patch, tail_stations, region="tail", cap_offset=Vector((0.0, -0.015, 0.042)),
    )

    cage.finalize_and_recalc()

    body_mesh = bpy.data.meshes.new("QuadrupedDamper_BodyMesh")
    cage.bm.to_mesh(body_mesh)
    cage.bm.free()

    body_obj = bpy.data.objects.new("Body", body_mesh)
    bpy.context.scene.collection.objects.link(body_obj)

    subsurf = body_obj.modifiers.new("Subsurf", "SUBSURF")
    subsurf.levels = 2
    subsurf.render_levels = 2
    subsurf.boundary_smooth = "ALL"

    bpy.ops.object.select_all(action="DESELECT")
    body_obj.select_set(True)
    bpy.context.view_layer.objects.active = body_obj
    bpy.ops.object.modifier_apply(modifier="Subsurf")

    # Post-Subdivision Stitched Quilted Cushion + Sharper Tufted Button Dimples + Bold Piped Seam Sculpt Pass!
    # Cozy expressive warm button eyes nestled neatly into soft plush brow orbits (>=93% visibility, ZERO bug eyes!)
    eye_center_l = Vector((0.107, -0.580, 0.719))
    eye_radius = (0.049, 0.024, 0.049)

    # 6 Upholstery Tuft Button Centers (3 symmetric pairs on upper-flank quilted cushion panels!)
    tuft_centers = [
        Vector((0.148, 0.180, 0.630)),
        Vector((-0.148, 0.180, 0.630)),
        Vector((0.152, -0.070, 0.644)),
        Vector((-0.152, -0.070, 0.644)),
        Vector((0.236, 0.055, 0.485)),
        Vector((-0.236, 0.055, 0.485)),
    ]

    for v in body_mesh.vertices:
        p = v.co.copy()
        ax = abs(p.x)

        # 1. SHARPLY SCULPTED TUFTED UPHOLSTERY DIMPLES + RAISED CENTER STITCHED BUTTONS!
        for tc in tuft_centers:
            diff = p - tc
            d = diff.length
            if d < 0.102:
                radial = Vector((tc.x, 0.0, tc.z - 0.46)).normalized()
                dimple = smoothstep(0.102, 0.026, d) * 0.046
                btn = smoothstep(0.036, 0.012, d) * 0.044
                p += radial * (btn - dimple)

        # 2. BOLD RAISED PIPED SEAM WELT CORDS around rear/front cushion perimeter & side pillow seams!
        if -0.32 < p.y < 0.34 and p.z > 0.30:
            w_rear_pipe = math.exp(-((p.y - 0.305) / 0.014) ** 2) * smoothstep(0.28, 0.36, p.z)
            w_front_pipe = math.exp(-((p.y + 0.285) / 0.014) ** 2) * smoothstep(0.28, 0.36, p.z)
            w_side_pipe = (
                smoothstep(0.32, 0.26, p.y) * smoothstep(-0.30, -0.24, p.y)
                * math.exp(-((ax - 0.194) / 0.015) ** 2)
                * math.exp(-((p.z - 0.600) / 0.030) ** 2)
            )
            pipe_amp = max(w_rear_pipe, w_front_pipe, w_side_pipe)
            if pipe_amp > 0.02:
                radial = Vector((p.x, 0.0, p.z - 0.46))
                if radial.length > 0.05:
                    p += radial.normalized() * (0.022 * pipe_amp)

        # 3. Cozy plush cheeks & recessed button-eye orbits (ZERO bug eyes!)
        d_cheek = math.sqrt(((ax - 0.168) / 0.075) ** 2 + ((p.y + 0.46) / 0.075) ** 2 + ((p.z - 0.655) / 0.055) ** 2)
        if d_cheek < 1.0:
            w = smoothstep(1.0, 0.0, d_cheek)
            p.x += math.copysign(0.018 * w, p.x)

        d_orb = math.sqrt(((ax - eye_center_l.x) / 0.068) ** 2 + ((p.z - eye_center_l.z) / 0.064) ** 2)
        if d_orb < 1.0 and p.y < -0.45:
            w = smoothstep(1.0, 0.0, d_orb)
            p.y += 0.048 * w

        brow_z = eye_center_l.z + 0.064 - 0.007 * ((ax - eye_center_l.x) / 0.056) ** 2
        d_brow = math.sqrt(((ax - eye_center_l.x) / 0.070) ** 2 + ((p.z - brow_z) / 0.025) ** 2)
        if d_brow < 1.0 and p.y < -0.44:
            w = smoothstep(1.0, 0.0, d_brow)
            p.y -= 0.020 * w
            p.z += 0.009 * w

        # Gentle center nose bridge taper so both button eyes stay >=94% visible in 3/4 view!
        if p.y < -0.51 and ax < 0.084 and p.z > 0.672:
            w_bridge = smoothstep(-0.51, -0.595, p.y) * smoothstep(0.084, 0.0, ax) * smoothstep(0.668, 0.735, p.z)
            p.z -= 0.032 * w_bridge
            p.y += 0.016 * w_bridge

        # 4. Flat cushioned paw pads resting squarely on Z = 0.000
        if p.z < 0.044:
            if p.z < 0.020:
                p.z = max(0.0, p.z * 0.14)

        v.co = p

    min_z = min(v.co.z for v in body_mesh.vertices)
    if abs(min_z) > 1e-6:
        for v in body_mesh.vertices:
            v.co.z -= min_z
        eye_center_l = Vector((eye_center_l.x, eye_center_l.y, eye_center_l.z - min_z))
        tuft_centers = [Vector((tc.x, tc.y, tc.z - min_z)) for tc in tuft_centers]

    for poly in body_mesh.polygons:
        poly.use_smooth = True
    body_mesh.update()

    unwrap_and_pack_uv0(body_obj, margin=0.012)

    # 4-Channel Vertex Colors for Plushdamper:
    #   B = Piped seam welts, tuft buttons, floppy ear tips, chest patch, pom-bob tail, ankle cuffs
    #   A = 0.0 everywhere on 100% matte knitted textile wool (ZERO plastic shine!),
    #       0.85 ONLY on the tiny center upholstery tuft-buttons & collar clasp!
    def damper_accent(co: Vector, _n: Vector) -> float:
        ax = abs(co.x)
        tuft_btn = max((smoothstep(0.042, 0.020, (co - tc).length) for tc in tuft_centers), default=0.0)
        rear_pipe = smoothstep(0.032, 0.012, abs(co.y - 0.305)) * smoothstep(0.28, 0.36, co.z)
        front_pipe = smoothstep(0.032, 0.012, abs(co.y + 0.285)) * smoothstep(0.28, 0.36, co.z)
        side_pipe = (
            smoothstep(0.32, 0.25, co.y) * smoothstep(-0.30, -0.23, co.y)
            * smoothstep(0.032, 0.012, abs(ax - 0.192)) * smoothstep(0.05, 0.018, abs(co.z - 0.595))
        )
        floppy_ear = smoothstep(0.24, 0.30, ax) * smoothstep(0.76, 0.64, co.z)
        crown_tuft = smoothstep(0.83, 0.89, co.z)
        pom_tail = smoothstep(0.51, 0.56, co.y) * smoothstep(0.58, 0.66, co.z)
        paw_pads = smoothstep(0.075, 0.035, co.z)
        return max(tuft_btn, rear_pipe, front_pipe, side_pipe, floppy_ear * 0.90, crown_tuft, pom_tail, paw_pads * 0.85)

    def damper_spec(co: Vector, _n: Vector) -> float:
        # 100% matte fabric body (0.0); ONLY the stitched wooden/shell tuft buttons & nose button carry subtle satin gloss!
        tuft_btn = max((smoothstep(0.030, 0.014, (co - tc).length) for tc in tuft_centers), default=0.0)
        nose_btn = smoothstep(0.038, 0.016, (co - Vector((0.0, -0.645, 0.662))).length)
        ankle_btn = smoothstep(0.035, 0.018, abs(co.z - 0.092)) * smoothstep(0.18, 0.22, abs(co.x)) * 0.35
        return max(tuft_btn * 0.85, nose_btn * 0.90, ankle_btn)

    bake_vertex_colors(body_mesh, damper_accent, damper_spec, ao_samples=36, ao_distance=0.40, smooth_rg=0.18)

    body_mat = create_body_material(
        "Mat_Body_QuadrupedDamper",
        primary_rgb=(0.51, 0.68, 0.52),      # Soft matte sage knitted wool body
        secondary_rgb=(0.82, 0.48, 0.44),    # Warm terracotta-rose piped seams & tuft buttons
        matte_roughness=0.92,                # 100% matte textile fabric!
        spec_roughness=0.32,                 # Subtle satin finish ONLY on tuft buttons!
        matte_metallic=0.0,
        spec_metallic=0.0,
        shadow_tint_rgb=(0.24, 0.36, 0.28),
        coat_on_spec=0.0,
    )
    body_mesh.materials.append(body_mat)

    eye_img = create_stylized_eye_image(
        "Tex_Eyes_QuadrupedDamper",
        iris_inner_rgb=(0.74, 0.42, 0.20),
        iris_outer_rgb=(0.24, 0.12, 0.08),
        sclera_rgb=(0.95, 0.90, 0.82),
        pupil_style="button",
        size=256,
    )
    eye_mat = create_eye_material("Mat_Eyes_QuadrupedDamper", eye_img, emission_strength=0.08)

    eyes_obj = build_eyes_mesh(
        "Eyes",
        eye_center_l=eye_center_l,
        eye_radius=eye_radius,
        eye_yaw_rad=math.radians(20.0),
        eye_pitch_rad=math.radians(-3.0),
        eye_mat=eye_mat,
        back_flatten=0.32,
    )

    # Identical 28-bone canonical quadruped skeleton!
    z_off = -min_z
    bone_defs = [
        ("Root", None, Vector((0.0, 0.0, 0.0)), Vector((0.0, -0.18, 0.0)), True),
        ("Pelvis", "Root", Vector((0.0, 0.28, 0.45 + z_off)), Vector((0.0, 0.10, 0.46 + z_off)), True),
        ("Spine", "Pelvis", Vector((0.0, 0.10, 0.46 + z_off)), Vector((0.0, -0.09, 0.48 + z_off)), True),
        ("Chest", "Spine", Vector((0.0, -0.09, 0.48 + z_off)), Vector((0.0, -0.28, 0.50 + z_off)), True),
        ("Neck", "Chest", Vector((0.0, -0.28, 0.50 + z_off)), Vector((0.0, -0.40, 0.64 + z_off)), True),
        ("Head", "Neck", Vector((0.0, -0.40, 0.64 + z_off)), Vector((0.0, -0.60, 0.69 + z_off)), True),
        ("Eye_L", "Head", eye_center_l, eye_center_l + Vector((0.0, -0.05, 0.0)), True),
        ("Eye_R", "Head", Vector((-eye_center_l.x, eye_center_l.y, eye_center_l.z)),
         Vector((-eye_center_l.x, eye_center_l.y - 0.05, eye_center_l.z)), True),
        ("Ear_L", "Head", Vector((0.18, -0.46, 0.76 + z_off)), Vector((0.33, -0.43, 0.59 + z_off)), True),
        ("Ear_R", "Head", Vector((-0.18, -0.46, 0.76 + z_off)), Vector((-0.33, -0.43, 0.59 + z_off)), True),
        # Front Legs
        ("Leg_FL_Upper", "Chest", Vector((0.185, -0.22, 0.40 + z_off)), Vector((0.182, -0.21, 0.195 + z_off)), True),
        ("Leg_FL_Lower", "Leg_FL_Upper", Vector((0.182, -0.21, 0.195 + z_off)), Vector((0.178, -0.225, 0.05 + z_off)), True),
        ("Leg_FL_Foot", "Leg_FL_Lower", Vector((0.178, -0.225, 0.05 + z_off)), Vector((0.178, -0.31, 0.028 + z_off)), True),
        ("Leg_FR_Upper", "Chest", Vector((-0.185, -0.22, 0.40 + z_off)), Vector((-0.182, -0.21, 0.195 + z_off)), True),
        ("Leg_FR_Lower", "Leg_FR_Upper", Vector((-0.182, -0.21, 0.195 + z_off)), Vector((-0.178, -0.225, 0.05 + z_off)), True),
        ("Leg_FR_Foot", "Leg_FR_Lower", Vector((-0.178, -0.225, 0.05 + z_off)), Vector((-0.178, -0.31, 0.028 + z_off)), True),
        # Back Legs
        ("Leg_BL_Upper", "Pelvis", Vector((0.192, 0.24, 0.39 + z_off)), Vector((0.186, 0.235, 0.19 + z_off)), True),
        ("Leg_BL_Lower", "Leg_BL_Upper", Vector((0.186, 0.235, 0.19 + z_off)), Vector((0.180, 0.275, 0.05 + z_off)), True),
        ("Leg_BL_Foot", "Leg_BL_Lower", Vector((0.180, 0.275, 0.05 + z_off)), Vector((0.178, 0.19, 0.028 + z_off)), True),
        ("Leg_BR_Upper", "Pelvis", Vector((-0.192, 0.24, 0.39 + z_off)), Vector((-0.186, 0.235, 0.19 + z_off)), True),
        ("Leg_BR_Lower", "Leg_BR_Upper", Vector((-0.186, 0.235, 0.19 + z_off)), Vector((-0.180, 0.275, 0.05 + z_off)), True),
        ("Leg_BR_Foot", "Leg_BR_Lower", Vector((-0.180, 0.275, 0.05 + z_off)), Vector((-0.178, 0.19, 0.028 + z_off)), True),
        # Pom-Bob Tail
        ("Tail_01", "Pelvis", Vector((0.0, 0.38, 0.47 + z_off)), Vector((0.0, 0.52, 0.56 + z_off)), True),
        ("Tail_02", "Tail_01", Vector((0.0, 0.52, 0.56 + z_off)), Vector((0.0, 0.57, 0.66 + z_off)), True),
        ("Tail_03", "Tail_02", Vector((0.0, 0.57, 0.66 + z_off)), Vector((0.0, 0.55, 0.76 + z_off)), True),
        # Non-Deforming Modular Sockets
        ("Socket_Head_Crest", "Head", Vector((0.0, -0.45, 0.87 + z_off)), Vector((0.0, -0.44, 0.99 + z_off)), False),
        ("Socket_Back_Shell", "Chest", Vector((0.0, -0.04, 0.68 + z_off)), Vector((0.0, -0.04, 0.80 + z_off)), False),
        ("Socket_Torso_Shell", "Chest", Vector((0.0, -0.04, 0.50 + z_off)), Vector((0.0, -0.04, 0.62 + z_off)), False),
        ("Socket_Tail_Tip", "Tail_03", Vector((0.0, 0.55, 0.76 + z_off)), Vector((0.0, 0.53, 0.86 + z_off)), False),
    ]
    arm_obj = build_armature("Armature", bone_defs)

    bone_capsules: Dict[str, Tuple[Vector, Vector, float, str]] = {}
    fam_map = {
        "Pelvis": ("core", 0.185),
        "Spine": ("core", 0.195),
        "Chest": ("core", 0.190),
        "Neck": ("core", 0.140),
        "Head": ("head", 0.170),
        "Ear_L": ("ear_l", 0.082),
        "Ear_R": ("ear_r", 0.082),
        "Leg_FL_Upper": ("leg_fl", 0.100),
        "Leg_FL_Lower": ("leg_fl", 0.088),
        "Leg_FL_Foot": ("leg_fl", 0.095),
        "Leg_FR_Upper": ("leg_fr", 0.100),
        "Leg_FR_Lower": ("leg_fr", 0.088),
        "Leg_FR_Foot": ("leg_fr", 0.095),
        "Leg_BL_Upper": ("leg_bl", 0.104),
        "Leg_BL_Lower": ("leg_bl", 0.090),
        "Leg_BL_Foot": ("leg_bl", 0.095),
        "Leg_BR_Upper": ("leg_br", 0.104),
        "Leg_BR_Lower": ("leg_br", 0.090),
        "Leg_BR_Foot": ("leg_br", 0.095),
        "Tail_01": ("tail", 0.095),
        "Tail_02": ("tail", 0.088),
        "Tail_03": ("tail", 0.085),
    }
    for bname, _p, head, tail, use_def in bone_defs:
        if use_def and bname in fam_map:
            bfam, rad = fam_map[bname]
            bone_capsules[bname] = (head, tail, rad, bfam)

    def damper_region_fn(p: Vector) -> str:
        if p.y > 0.39 and p.z > 0.38 + z_off:
            return "tail"
        if p.y < -0.36 and p.z > 0.54 + z_off:
            return "head_l" if p.x >= 0 else "head_r"
        if p.y < 0.0:
            return "front_l" if p.x >= 0 else "front_r"
        return "rear_l" if p.x >= 0 else "rear_r"

    allowed_fams = {
        "head_l": ("head", "core", "ear_l"),
        "head_r": ("head", "core", "ear_r"),
        "front_l": ("core", "leg_fl", "head"),
        "front_r": ("core", "leg_fr", "head"),
        "rear_l": ("core", "leg_bl", "tail"),
        "rear_r": ("core", "leg_br", "tail"),
        "tail": ("tail", "core"),
    }

    assign_smooth_skin_weights(body_obj, arm_obj, bone_capsules, damper_region_fn, allowed_fams, smooth_iters=9)

    for mesh_obj in (body_obj, eyes_obj):
        mesh_obj.parent = arm_obj
        mod = mesh_obj.modifiers.new("Armature", "ARMATURE")
        mod.object = arm_obj

    # All 8 Synchronized Shape Keys (bounded <= 2.0x stretch!)
    head_pivot = Vector((0.0, -0.40, 0.64 + z_off))
    torso_mid_z = 0.47 + z_off

    for mesh_obj in (body_obj, eyes_obj):
        is_eyes = (mesh_obj is eyes_obj)
        mesh_obj.shape_key_add(name="Basis", from_mix=False)
        basis_coords = [v.co.copy() for v in mesh_obj.data.vertices]

        for sk_name in ALL_SHAPE_KEYS:
            sk = mesh_obj.shape_key_add(name=sk_name, from_mix=False)
            for vi, base_p in enumerate(basis_coords):
                p = base_p.copy()
                ax = abs(p.x)

                if sk_name == "torso_roundness":
                    if not is_eyes:
                        wt = (
                            smoothstep(0.36, 0.16, p.y)
                            * smoothstep(-0.34, -0.16, p.y)
                            * smoothstep(0.28 + z_off, 0.42 + z_off, p.z)
                        )
                        p.x *= (1.0 + 0.16 * wt)
                        p.z = torso_mid_z + (p.z - torso_mid_z) * (1.0 + 0.12 * wt)

                elif sk_name == "torso_elongation":
                    dy_half = 0.056
                    if p.y <= -0.24:
                        dy = -dy_half
                    elif p.y >= 0.24:
                        dy = dy_half
                    else:
                        dy = dy_half * (p.y / 0.24)
                    p.y += dy

                elif sk_name == "limb_length_ratio":
                    dz_leg = 0.062
                    if p.z <= 0.042:
                        dz = 0.0
                    elif p.z >= 0.34 + z_off:
                        dz = dz_leg
                    else:
                        dz = dz_leg * smoothstep(0.042, 0.34 + z_off, p.z)
                    p.z += dz

                elif sk_name == "head_scale_ratio":
                    wh = 1.0 if is_eyes else (
                        smoothstep(-0.33, -0.44, p.y) * smoothstep(0.52 + z_off, 0.62 + z_off, p.z)
                    )
                    scale = 1.0 + 0.14 * wh
                    p = head_pivot + (p - head_pivot) * scale

                elif sk_name == "crest_prominence":
                    if not is_eyes:
                        w_dorsal = (
                            smoothstep(0.60 + z_off, 0.70 + z_off, p.z)
                            * smoothstep(0.18, 0.00, p.y)
                            * smoothstep(-0.26, -0.10, p.y)
                        )
                        w_tuft = smoothstep(0.80 + z_off, 0.92 + z_off, p.z) * smoothstep(-0.32, -0.44, p.y)
                        p.z += 0.036 * w_dorsal + 0.040 * w_tuft

                elif sk_name == "tail_volume":
                    if not is_eyes:
                        w_tail = smoothstep(0.38, 0.52, p.y) * smoothstep(0.40 + z_off, 0.54 + z_off, p.z)
                        p.x *= (1.0 + 0.24 * w_tail)
                        p.y += 0.022 * w_tail
                        p.z += 0.018 * w_tail

                elif sk_name == "face_blink":
                    if is_eyes:
                        c_eye = Vector((math.copysign(eye_center_l.x, p.x), eye_center_l.y, eye_center_l.z))
                        p.z = c_eye.z + (p.z - c_eye.z) * 0.40
                        p.y += 0.005
                    else:
                        d_upper = math.sqrt(((ax - eye_center_l.x) / 0.070) ** 2 + ((p.z - (eye_center_l.z + 0.050)) / 0.048) ** 2)
                        if d_upper < 1.0 and p.y < -0.45:
                            w = smoothstep(1.0, 0.0, d_upper)
                            p.z -= 0.014 * w
                            p.y -= 0.005 * w
                        d_lower = math.sqrt(((ax - eye_center_l.x) / 0.066) ** 2 + ((p.z - (eye_center_l.z - 0.042)) / 0.042) ** 2)
                        if d_lower < 1.0 and p.y < -0.45:
                            w = smoothstep(1.0, 0.0, d_lower)
                            p.z += 0.008 * w

                elif sk_name == "face_fierce":
                    if is_eyes:
                        c_eye = Vector((math.copysign(eye_center_l.x, p.x), eye_center_l.y, eye_center_l.z))
                        p.z = c_eye.z + (p.z - c_eye.z) * 0.85
                    else:
                        d_brow = math.sqrt(((ax - eye_center_l.x) / 0.080) ** 2 + ((p.z - (eye_center_l.z + 0.054)) / 0.044) ** 2)
                        if d_brow < 1.0 and p.y < -0.44:
                            w = smoothstep(1.0, 0.0, d_brow)
                            t_in = clamp((eye_center_l.x - ax) / 0.058, -1.0, 1.0)
                            p.z -= 0.011 * w * t_in + 0.003 * w
                            p.y -= 0.007 * w

                sk.data[vi].co = p

    _author_quadruped_animations(arm_obj)

    collider_entry = compute_colliders_metadata(
        archetype="quadruped_damper",
        arm_obj=arm_obj,
        meshes=[body_obj, eyes_obj],
        foot_bones=[
            ("Leg_FL_Foot", Vector((0.178, -0.265, 0.0)), 0.092),
            ("Leg_FR_Foot", Vector((-0.178, -0.265, 0.0)), 0.092),
            ("Leg_BL_Foot", Vector((0.178, 0.235, 0.0)), 0.092),
            ("Leg_BR_Foot", Vector((-0.178, 0.235, 0.0)), 0.092),
        ],
        head_radius=0.195,
        torso_radius=0.255,
        pelvis_radius=0.235,
    )

    glb_path = out_dir / "quadruped_damper_template.glb"
    usdz_path = out_dir / "quadruped_damper_template.usdz"
    turnaround_path = out_dir / "quadruped_damper_turnaround.png"
    export_archetype_assets(arm_obj, [body_obj, eyes_obj], glb_path, usdz_path, turnaround_path)

    return {
        "archetype": "quadruped_damper",
        "glb": str(glb_path),
        "usdz": str(usdz_path),
        "turnaround": str(turnaround_path),
        "build_time_ms": round((time.perf_counter() - t0) * 1000.0, 1),
        "colliders": collider_entry,
    }


# ---------------------------------------------------------------------------
# Archetype 4: floating_construct (Lumenfacet / Prismlens - Cut-Glass Desk Prism)
# ---------------------------------------------------------------------------

def build_floating_construct(out_dir: Path) -> Dict:
    t0 = time.perf_counter()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30

    cage = OrganicQuadCage()
    rx_ax = Vector((1.0, 0.0, 0.0))
    fwd_ax = Vector((0.0, -1.0, 0.0))

    # Longitudinal creases along the 3 sharp equilateral triangular desk-prism apex ridges!
    # In 12-seg ring: front apex verts (0, 11), back-left corner verts (3, 4), back-right corner verts (7, 8)
    tri_edges = (0, 3, 4, 7, 8, 11)

    # 12-ring HERO CUT-GLASS DESK PRISM Construct:
    # Broad architectural equilateral triangular cut-glass prism body -> recessed optical collar ->
    # chamfered triangular prism head hood with deeply recessed optical visor -> sharp prism apex!
    rings = [
        # 0: Lower chamfered crystal prism keel (3 broad geometric tripod crystal tips extrude row 0!)
        RingSpec(Vector((0.0, 0.00, 0.250)), rx_ax, fwd_ax, 0.165, 0.160, 0.150, 0.0, "pelvis", crease=0.92, shape_mode="prism_tri", long_creases=tri_edges),
        # 1: Broad lower equilateral triangular prism base
        RingSpec(Vector((0.0, 0.00, 0.365)), rx_ax, fwd_ax, 0.240, 0.228, 0.205, 0.0, "pelvis", crease=0.90, shape_mode="prism_tri", long_creases=tri_edges),
        # 2: HERO WIDE CUT-GLASS DESK PRISM CORE (broad flat optical facets!)
        RingSpec(Vector((0.0, -0.006, 0.495)), rx_ax, fwd_ax, 0.295, 0.268, 0.238, 0.0, "torso", crease=0.92, shape_mode="prism_tri", long_creases=tri_edges),
        # 3: Upper chamfered triangular prism shoulder shell (broad crystal shield-wings row 2-3!)
        RingSpec(Vector((0.0, -0.010, 0.625)), rx_ax, fwd_ax, 0.292, 0.258, 0.232, 0.0, "chest", crease=0.94, shape_mode="prism_tri", long_creases=tri_edges),
        # 4: Upper optical bevel shoulder cap
        RingSpec(Vector((0.0, -0.008, 0.700)), rx_ax, fwd_ax, 0.236, 0.206, 0.192, 0.0, "chest", crease=0.92, shape_mode="prism_tri", long_creases=tri_edges),
        # 5: Recessed frosted-bezel optical resonance neck collar (UV seam ring!)
        RingSpec(Vector((0.0, -0.012, 0.745)), rx_ax, fwd_ax, 0.132, 0.124, 0.120, 0.0, "neck", seam_ring=True, crease=0.84, shape_mode="hex_crystal"),
        # 6: Sharp beveled optical chin-shield bezel
        RingSpec(Vector((0.0, -0.016, 0.798)), rx_ax, fwd_ax, 0.196, 0.184, 0.172, 0.0, "head", crease=0.90, shape_mode="hex_crystal"),
        # 7: Deeply recessed optical visor plane (glowing dual prism optic eyes nest cleanly inside!)
        RingSpec(Vector((0.0, -0.012, 0.866)), rx_ax, fwd_ax, 0.222, 0.192, 0.184, 0.0, "head", crease=0.76, shape_mode="hex_crystal"),
        # 8: Sharp overhanging triangular prism brow hood!
        RingSpec(Vector((0.0, -0.022, 0.935)), rx_ax, fwd_ax, 0.234, 0.226, 0.196, 0.0, "head", crease=0.95, shape_mode="prism_tri", long_creases=tri_edges),
        # 9: Upper triangular desk-prism helmet bevel (compact twin prism crown shards row 8!)
        RingSpec(Vector((0.0, -0.006, 1.008)), rx_ax, fwd_ax, 0.174, 0.172, 0.158, 0.0, "head", crease=0.92, shape_mode="prism_tri", long_creases=tri_edges),
        # 10: Sharp triangular prism crown spire taper
        RingSpec(Vector((0.0, 0.002, 1.076)), rx_ax, fwd_ax, 0.106, 0.106, 0.098, 0.0, "head", crease=0.94, shape_mode="prism_tri", long_creases=tri_edges),
        # 11: Sharp crystal prism crown tip cap
        RingSpec(Vector((0.0, 0.006, 1.124)), rx_ax, fwd_ax, 0.050, 0.050, 0.048, 0.0, "head", crease=0.94, shape_mode="prism_tri"),
    ]
    cage.build_loft(rings, n_seg=12)

    # Dorsal midline vertical UV seam (vert 5)
    for i in range(len(cage.loft_rings) - 1):
        e = cage.bm.edges.get((cage.loft_rings[i][5], cage.loft_rings[i + 1][5]))
        if e:
            e.seam = True

    # Collect patch faces BEFORE extrusions
    # 3 Tripod crystal lower prongs (equilateral triangle enclosing CoM!):
    prong_fl_patch = [cage.loft_faces[0][1]]       # front-left lower keel
    prong_fr_patch = [cage.loft_faces[0][9]]       # front-right lower keel
    prong_b_patch = [cage.loft_faces[0][5]]        # rear-center lower keel
    # Twin articulated orbiting/swept crystal prism wing-fins:
    wing_l_patch = [cage.loft_faces[2][2], cage.loft_faces[3][2]]   # 6-vert left crystal wing-fin
    wing_r_patch = [cage.loft_faces[2][8], cage.loft_faces[3][8]]   # 6-vert right crystal wing-fin
    # Swept crystal brow fin-shards:
    shard_l_patch = [cage.loft_faces[8][1]]        # 4-vert left crown prism shard
    shard_r_patch = [cage.loft_faces[8][9]]        # 4-vert right crown prism shard
    # Dorsal prism crest spire + counter-tail rudder:
    crest_patch = [cage.loft_faces[9][5]]          # 4-vert dorsal crystal crown spire
    tail_patch = [cage.loft_faces[1][5]]           # 4-vert rear crystalline pendulum rudder

    ax_x = Vector((1.0, 0.0, 0.0))
    ax_fwd = Vector((0.0, -1.0, 0.0))
    ax_z = Vector((0.0, 0.0, 1.0))

    # 1. ARCHITECTURAL TRI-PRONG CRYSTALLINE LOWER TRIPOD (broad beveled crystal spires, NOT stick legs!)
    for side, patch, reg in (
        (1.0, prong_fl_patch, "prong_fl"),
        (-1.0, prong_fr_patch, "prong_fr"),
    ):
        ax_lat = Vector((side, 0.0, 0.0))
        stations = [
            (Vector((side * 0.155, -0.095, 0.195)), ax_lat, ax_fwd, 0.088, 0.084, 0.88),
            (Vector((side * 0.180, -0.135, 0.100)), ax_lat, ax_fwd, 0.068, 0.066, 0.90),
            (Vector((side * 0.182, -0.152, 0.022)), ax_lat, ax_fwd, 0.052, 0.052, 0.92),
        ]
        cage.extrude_appendage(
            patch, stations, region=reg, cap_offset=Vector((0.0, -0.008, -0.022)),
            long_crease=0.90,
        )

    prong_b_stations = [
        (Vector((0.0, 0.145, 0.195)), ax_x, ax_fwd, 0.092, 0.086, 0.88),
        (Vector((0.0, 0.192, 0.100)), ax_x, ax_fwd, 0.070, 0.068, 0.90),
        (Vector((0.0, 0.205, 0.022)), ax_x, ax_fwd, 0.054, 0.054, 0.92),
    ]
    cage.extrude_appendage(
        prong_b_patch, prong_b_stations, region="prong_b", cap_offset=Vector((0.0, 0.008, -0.022)),
        long_crease=0.90,
    )

    # 2. TWIN BROAD SWEPT FACETED CUT-GLASS SHIELD-WINGS (architectural crystal plates flanking desk prism!)
    for side, patch, reg in (
        (1.0, wing_l_patch, "wing_l"),
        (-1.0, wing_r_patch, "wing_r"),
    ):
        ax_blade_thick = Vector((0.0, -0.94, 0.34)).normalized()
        ax_blade_span = Vector((side * 0.20, 0.32, 0.92)).normalized()
        stations = [
            (Vector((side * 0.285, 0.020, 0.560)), ax_blade_thick, ax_blade_span, 0.044, 0.125, 0.90),
            (Vector((side * 0.375, 0.068, 0.625)), ax_blade_thick, ax_blade_span, 0.046, 0.175, 0.94),
            (Vector((side * 0.448, 0.118, 0.705)), ax_blade_thick, ax_blade_span, 0.032, 0.125, 0.94),
            (Vector((side * 0.488, 0.155, 0.775)), ax_blade_thick, ax_blade_span, 0.018, 0.054, 0.94),
        ]
        cage.extrude_appendage(
            patch, stations, region=reg, cap_offset=Vector((side * 0.032, 0.024, 0.042)),
            long_crease=0.94,
        )

    # 3. Compact Sharp Triangular Prism Brow-Crown Shards (clean faceted optical crest fins!)
    for side, patch, reg in (
        (1.0, shard_l_patch, "shard_l"),
        (-1.0, shard_r_patch, "shard_r"),
    ):
        ax_perp = Vector((side * 0.72, 0.0, -0.69)).normalized()
        shard_stations = [
            (Vector((side * 0.205, 0.012, 0.985)), ax_fwd, ax_perp, 0.044, 0.062, 0.92),
            (Vector((side * 0.252, 0.045, 1.058)), ax_fwd, ax_perp, 0.026, 0.038, 0.94),
        ]
        cage.extrude_appendage(
            patch, shard_stations, region=reg, cap_offset=Vector((side * 0.024, 0.022, 0.032)),
            long_crease=0.94,
        )

    # 4. Swept Triangular Dorsal Prism Spire
    crest_stations = [
        (Vector((0.0, 0.065, 1.072)), ax_x, Vector((0.0, -0.82, 0.57)).normalized(), 0.044, 0.064, 0.92),
        (Vector((0.0, 0.118, 1.135)), ax_x, Vector((0.0, -0.74, 0.67)).normalized(), 0.026, 0.040, 0.94),
    ]
    cage.extrude_appendage(
        crest_patch, crest_stations, region="crest", cap_offset=Vector((0.0, 0.028, 0.032)),
        long_crease=0.94,
    )

    # 5. Broad Faceted Crystalline Counter-Tail Rudder
    tail_stations = [
        (Vector((0.0, 0.235, 0.390)), ax_x, Vector((0.0, -0.25, 0.97)).normalized(), 0.062, 0.088, 0.90),
        (Vector((0.0, 0.335, 0.445)), ax_x, Vector((0.0, -0.58, 0.81)).normalized(), 0.052, 0.092, 0.92),
        (Vector((0.0, 0.405, 0.540)), ax_x, Vector((0.0, -0.85, 0.52)).normalized(), 0.038, 0.068, 0.94),
        (Vector((0.0, 0.425, 0.625)), ax_x, Vector((0.0, -0.96, 0.28)).normalized(), 0.022, 0.038, 0.94),
    ]
    cage.extrude_appendage(
        tail_patch, tail_stations, region="tail", cap_offset=Vector((0.0, 0.012, 0.040)),
        long_crease=0.94,
    )

    cage.finalize_and_recalc()

    body_mesh = bpy.data.meshes.new("FloatingConstruct_BodyMesh")
    cage.bm.to_mesh(body_mesh)
    cage.bm.free()

    body_obj = bpy.data.objects.new("Body", body_mesh)
    bpy.context.scene.collection.objects.link(body_obj)

    subsurf = body_obj.modifiers.new("Subsurf", "SUBSURF")
    subsurf.levels = 2
    subsurf.render_levels = 2
    subsurf.boundary_smooth = "ALL"

    bpy.ops.object.select_all(action="DESELECT")
    body_obj.select_set(True)
    bpy.context.view_layer.objects.active = body_obj
    bpy.ops.object.modifier_apply(modifier="Subsurf")

    # Post-Subdivision Cut-Glass Desk-Prism Facet & Deep Recessed Optical Visor Sculpt Pass
    # Eyes recessed deeply inside the dark frosted optical visor beneath the sharp crystal prism brow!
    eye_center_l = Vector((0.090, -0.172, 0.866))
    eye_radius = (0.046, 0.019, 0.036)

    for v in body_mesh.vertices:
        p = v.co.copy()
        ax = abs(p.x)

        # 1. DEEPLY RECESSED HORIZONTAL OPTICAL VISOR CHANNEL across front head face!
        if 0.818 < p.z < 0.912 and p.y < -0.06 and ax < 0.195:
            w_z = smoothstep(0.818, 0.842, p.z) * smoothstep(0.912, 0.886, p.z)
            w_x = smoothstep(0.195, 0.145, ax)
            p.y += 0.044 * w_z * w_x

        # 2. Sharp overhanging triangular crystal brow visor lip cleanly above optic eyes
        if 0.904 < p.z < 0.974 and p.y < -0.08 and ax < 0.205:
            w_b = smoothstep(0.904, 0.928, p.z) * smoothstep(0.974, 0.940, p.z) * smoothstep(0.205, 0.02, ax)
            p.y -= 0.028 * w_b
            p.z += 0.008 * w_b

        # 3. Crisp recessed diamond prism aperture frame on front chest!
        d_chest_core = abs(p.x) / 0.115 + abs(p.z - 0.555) / 0.130
        if d_chest_core < 1.0 and p.y < -0.12:
            w_frame = smoothstep(1.0, 0.78, d_chest_core) * smoothstep(0.45, 0.72, d_chest_core)
            w_gem = smoothstep(0.55, 0.0, d_chest_core)
            p.y += 0.020 * w_frame
            p.y -= 0.022 * w_gem

        # 4. Flatten 3 crystal tripod anchor tips cleanly onto exact Z = 0.000!
        if p.z < 0.036:
            if p.z < 0.016:
                p.z = max(0.0, p.z * 0.08)

        v.co = p

    min_z = min(v.co.z for v in body_mesh.vertices)
    if abs(min_z) > 1e-6:
        for v in body_mesh.vertices:
            v.co.z -= min_z
        eye_center_l = Vector((eye_center_l.x, eye_center_l.y, eye_center_l.z - min_z))

    # Crisp auto-faceted look: keep smooth shading on curved necks/visor while high edge creases keep prism bevels razor-crisp!
    for poly in body_mesh.polygons:
        poly.use_smooth = True
    body_mesh.update()

    unwrap_and_pack_uv0(body_obj, margin=0.012)

    # 4-Channel Vertex Colors for Cut-Glass Desk Prism:
    #   B = Luminous cyan-white optical core diamond, crown prism facets, wing-fin outer blades, tripod tips
    #   A = 0.0 on satin frosted-quartz bezel housings (neck collar, visor recess, wing-root struts)
    #       1.0 on razor-crisp high-gloss cut-glass prism faces, wing shards, crown pyramid, tripod crystal tips!
    def prism_accent(co: Vector, _n: Vector) -> float:
        ax = abs(co.x)
        chest_gem = smoothstep(0.62, 0.25, abs(co.x) / 0.095 + abs(co.z - 0.565) / 0.115) * smoothstep(-0.10, -0.18, co.y)
        wing_blades = smoothstep(0.32, 0.44, ax)
        crown_spire = smoothstep(0.98, 1.07, co.z)
        tripod_tips = smoothstep(0.11, 0.03, co.z)
        tail_fin = smoothstep(0.32, 0.44, co.y)
        return max(chest_gem, wing_blades * 0.92, crown_spire, tripod_tips * 0.88, tail_fin * 0.90)

    def prism_spec(co: Vector, _n: Vector) -> float:
        ax = abs(co.x)
        # Matte/frosted dark optical visor slot & frosted neck bezel collar = 0.0
        in_visor = smoothstep(0.81, 0.835, co.z) * smoothstep(0.905, 0.880, co.z) * smoothstep(-0.04, -0.10, co.y) * smoothstep(0.18, 0.14, ax)
        in_collar = smoothstep(0.695, 0.720, co.z) * smoothstep(0.775, 0.750, co.z)
        in_strut = smoothstep(0.22, 0.26, ax) * smoothstep(0.35, 0.30, ax) * smoothstep(0.48, 0.54, co.z) * smoothstep(0.66, 0.60, co.z)
        frosted = max(in_visor, in_collar, in_strut)
        return clamp(1.0 - frosted, 0.0, 1.0)

    bake_vertex_colors(body_mesh, prism_accent, prism_spec, ao_samples=36, ao_distance=0.38, smooth_rg=0.14)

    body_mat = create_body_material(
        "Mat_Body_FloatingConstruct",
        primary_rgb=(0.45, 0.56, 0.92),      # Cut-glass optical periwinkle-indigo crystal
        secondary_rgb=(0.76, 0.94, 0.98),    # Luminous cyan-ice prism facets & refracted core
        matte_roughness=0.68,                # Frosted sandblasted bezel housing & visor slot
        spec_roughness=0.12,                 # Razor-sharp polished optical cut-glass facets!
        matte_metallic=0.18,
        spec_metallic=0.22,
        shadow_tint_rgb=(0.18, 0.22, 0.48),
        coat_on_spec=0.65,
    )
    body_mesh.materials.append(body_mat)

    eye_img = create_stylized_eye_image(
        "Tex_Eyes_FloatingConstruct",
        iris_inner_rgb=(0.45, 0.96, 1.0),
        iris_outer_rgb=(0.24, 0.42, 0.96),
        sclera_rgb=(0.10, 0.14, 0.24),
        pupil_style="prism",
        size=256,
    )
    eye_mat = create_eye_material("Mat_Eyes_FloatingConstruct", eye_img, emission_strength=0.45)

    eyes_obj = build_eyes_mesh(
        "Eyes",
        eye_center_l=eye_center_l,
        eye_radius=eye_radius,
        eye_yaw_rad=math.radians(16.0),
        eye_pitch_rad=math.radians(-2.0),
        eye_mat=eye_mat,
        back_flatten=0.28,
        almond_skew=0.16,
    )

    z_off = -min_z
    # 26 bones total (23 deform + 3 non-deforming sockets -> <=32 deform / <=64 total!)
    bone_defs = [
        ("Root", None, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.16)), True),
        ("Pelvis", "Root", Vector((0.0, 0.00, 0.30 + z_off)), Vector((0.0, 0.00, 0.44 + z_off)), True),
        ("Spine", "Pelvis", Vector((0.0, 0.00, 0.44 + z_off)), Vector((0.0, -0.006, 0.56 + z_off)), True),
        ("Chest", "Spine", Vector((0.0, -0.006, 0.56 + z_off)), Vector((0.0, -0.010, 0.70 + z_off)), True),
        ("Neck", "Chest", Vector((0.0, -0.010, 0.70 + z_off)), Vector((0.0, -0.014, 0.77 + z_off)), True),
        ("Head", "Neck", Vector((0.0, -0.014, 0.77 + z_off)), Vector((0.0, -0.008, 1.08 + z_off)), True),
        ("Eye_L", "Head", eye_center_l, eye_center_l + Vector((0.0, -0.055, 0.0)), True),
        ("Eye_R", "Head", Vector((-eye_center_l.x, eye_center_l.y, eye_center_l.z)),
         Vector((-eye_center_l.x, eye_center_l.y - 0.055, eye_center_l.z)), True),
        # Twin Articulated Hovering Prism Wing-Fins (6 bones)
        ("Wing_L_Upper", "Chest", Vector((0.25, 0.01, 0.56 + z_off)), Vector((0.375, 0.068, 0.625 + z_off)), True),
        ("Wing_L_Mid", "Wing_L_Upper", Vector((0.375, 0.068, 0.625 + z_off)), Vector((0.448, 0.118, 0.705 + z_off)), True),
        ("Wing_L_Tip", "Wing_L_Mid", Vector((0.448, 0.118, 0.705 + z_off)), Vector((0.51, 0.17, 0.80 + z_off)), True),
        ("Wing_R_Upper", "Chest", Vector((-0.25, 0.01, 0.56 + z_off)), Vector((-0.375, 0.068, 0.625 + z_off)), True),
        ("Wing_R_Mid", "Wing_R_Upper", Vector((-0.375, 0.068, 0.625 + z_off)), Vector((-0.448, 0.118, 0.705 + z_off)), True),
        ("Wing_R_Tip", "Wing_R_Mid", Vector((-0.448, 0.118, 0.705 + z_off)), Vector((-0.51, 0.17, 0.80 + z_off)), True),
        # Tri-Prong Lower Crystalline Tripod Stabilizers (6 bones)
        ("Prong_FL_Upper", "Pelvis", Vector((0.10, -0.06, 0.26 + z_off)), Vector((0.18, -0.14, 0.11 + z_off)), True),
        ("Prong_FL_Tip", "Prong_FL_Upper", Vector((0.18, -0.14, 0.11 + z_off)), Vector((0.185, -0.16, 0.005 + z_off)), True),
        ("Prong_FR_Upper", "Pelvis", Vector((-0.10, -0.06, 0.26 + z_off)), Vector((-0.18, -0.14, 0.11 + z_off)), True),
        ("Prong_FR_Tip", "Prong_FR_Upper", Vector((-0.18, -0.14, 0.11 + z_off)), Vector((-0.185, -0.16, 0.005 + z_off)), True),
        ("Prong_B_Upper", "Pelvis", Vector((0.0, 0.10, 0.26 + z_off)), Vector((0.0, 0.195, 0.11 + z_off)), True),
        ("Prong_B_Tip", "Prong_B_Upper", Vector((0.0, 0.195, 0.11 + z_off)), Vector((0.0, 0.21, 0.005 + z_off)), True),
        # Crystalline Counter-Tail Rudder (3 bones)
        ("Tail_01", "Pelvis", Vector((0.0, 0.17, 0.37 + z_off)), Vector((0.0, 0.34, 0.43 + z_off)), True),
        ("Tail_02", "Tail_01", Vector((0.0, 0.34, 0.43 + z_off)), Vector((0.0, 0.45, 0.55 + z_off)), True),
        ("Tail_03", "Tail_02", Vector((0.0, 0.45, 0.55 + z_off)), Vector((0.0, 0.49, 0.69 + z_off)), True),
        # Non-Deforming Modular Sockets (4 bones)
        ("Socket_Head_Crest", "Head", Vector((0.0, 0.02, 1.11 + z_off)), Vector((0.0, 0.02, 1.24 + z_off)), False),
        ("Socket_Back_Shell", "Chest", Vector((0.0, 0.20, 0.60 + z_off)), Vector((0.0, 0.32, 0.64 + z_off)), False),
        ("Socket_Torso_Shell", "Chest", Vector((0.0, -0.01, 0.56 + z_off)), Vector((0.0, -0.01, 0.68 + z_off)), False),
        ("Socket_Tail_Tip", "Tail_03", Vector((0.0, 0.49, 0.69 + z_off)), Vector((0.0, 0.51, 0.80 + z_off)), False),
    ]
    arm_obj = build_armature("Armature", bone_defs)

    bone_capsules: Dict[str, Tuple[Vector, Vector, float, str]] = {}
    fam_map = {
        "Pelvis": ("core", 0.15),
        "Spine": ("core", 0.17),
        "Chest": ("core", 0.18),
        "Neck": ("core", 0.11),
        "Head": ("head", 0.19),
        "Wing_L_Upper": ("wing_l", 0.105),
        "Wing_L_Mid": ("wing_l", 0.115),
        "Wing_L_Tip": ("wing_l", 0.095),
        "Wing_R_Upper": ("wing_r", 0.105),
        "Wing_R_Mid": ("wing_r", 0.115),
        "Wing_R_Tip": ("wing_r", 0.095),
        "Prong_FL_Upper": ("prong_fl", 0.080),
        "Prong_FL_Tip": ("prong_fl", 0.075),
        "Prong_FR_Upper": ("prong_fr", 0.080),
        "Prong_FR_Tip": ("prong_fr", 0.075),
        "Prong_B_Upper": ("prong_b", 0.082),
        "Prong_B_Tip": ("prong_b", 0.075),
        "Tail_01": ("tail", 0.088),
        "Tail_02": ("tail", 0.080),
        "Tail_03": ("tail", 0.074),
    }
    for bname, _p, head, tail, use_def in bone_defs:
        if use_def and bname in fam_map:
            bfam, rad = fam_map[bname]
            bone_capsules[bname] = (head, tail, rad, bfam)

    def prism_region_fn(p: Vector) -> str:
        if p.y > 0.19 and p.z > 0.31 + z_off and abs(p.x) < 0.14:
            return "tail"
        if p.z < 0.26 + z_off:
            if p.y > 0.05:
                return "prong_b"
            return "prong_fl" if p.x >= 0 else "prong_fr"
        if abs(p.x) > 0.255 and p.z < 0.94 + z_off:
            return "wing_l" if p.x >= 0 else "wing_r"
        if p.z > 0.74 + z_off:
            return "head"
        return "core_l" if p.x >= 0 else "core_r"

    allowed_fams = {
        "core_l": ("core", "wing_l", "head", "tail"),
        "core_r": ("core", "wing_r", "head", "tail"),
        "head": ("head", "core"),
        "wing_l": ("wing_l", "core"),
        "wing_r": ("wing_r", "core"),
        "prong_fl": ("prong_fl", "core"),
        "prong_fr": ("prong_fr", "core"),
        "prong_b": ("prong_b", "core"),
        "tail": ("tail", "core"),
    }

    assign_smooth_skin_weights(body_obj, arm_obj, bone_capsules, prism_region_fn, allowed_fams, smooth_iters=8)

    for mesh_obj in (body_obj, eyes_obj):
        mesh_obj.parent = arm_obj
        mod = mesh_obj.modifiers.new("Armature", "ARMATURE")
        mod.object = arm_obj

    # 8 Synchronized Shape Keys (smooth bounded stretch <= 2.0x!)
    head_pivot = Vector((0.0, -0.014, 0.77 + z_off))
    torso_center = Vector((0.0, -0.008, 0.56 + z_off))

    for mesh_obj in (body_obj, eyes_obj):
        is_eyes = (mesh_obj is eyes_obj)
        mesh_obj.shape_key_add(name="Basis", from_mix=False)
        basis_coords = [v.co.copy() for v in mesh_obj.data.vertices]

        for sk_name in ALL_SHAPE_KEYS:
            sk = mesh_obj.shape_key_add(name=sk_name, from_mix=False)
            for vi, base_p in enumerate(basis_coords):
                p = base_p.copy()
                ax = abs(p.x)

                if sk_name == "torso_roundness":
                    if not is_eyes:
                        wt = smoothstep(0.25 + z_off, 0.44 + z_off, p.z) * smoothstep(0.76 + z_off, 0.62 + z_off, p.z)
                        w_core = smoothstep(0.36, 0.20, ax) * smoothstep(0.26, 0.14, p.y)
                        w = wt * w_core
                        p.x *= (1.0 + 0.18 * w)
                        p.y = torso_center.y + (p.y - torso_center.y) * (1.0 + 0.16 * w)

                elif sk_name == "torso_elongation":
                    dz_torso = 0.068
                    if p.z <= 0.28 + z_off:
                        dz = 0.0
                    elif p.z >= 0.72 + z_off:
                        dz = dz_torso
                    else:
                        dz = dz_torso * smoothstep(0.28 + z_off, 0.72 + z_off, p.z)
                    p.z += dz

                elif sk_name == "limb_length_ratio":
                    dz_leg = 0.065
                    if p.z <= 0.036:
                        dz = 0.0
                    elif p.z >= 0.28 + z_off:
                        dz = dz_leg
                    else:
                        dz = dz_leg * smoothstep(0.036, 0.28 + z_off, p.z)
                    p.z += dz
                    # Also extend wing-fin span slightly for dramatic prism silhouette scaling!
                    if not is_eyes and ax > 0.26:
                        w_wing = smoothstep(0.26, 0.56, ax)
                        p.x += math.copysign(0.055 * w_wing, p.x)
                        p.z += 0.025 * w_wing

                elif sk_name == "head_scale_ratio":
                    wh = 1.0 if is_eyes else smoothstep(0.71 + z_off, 0.80 + z_off, p.z)
                    scale = 1.0 + 0.14 * wh
                    p = head_pivot + (p - head_pivot) * scale

                elif sk_name == "crest_prominence":
                    if not is_eyes:
                        w_crest = smoothstep(0.92 + z_off, 1.12 + z_off, p.z)
                        p.z += 0.048 * w_crest
                        p.y += 0.024 * w_crest
                        p.x += math.copysign(0.024 * w_crest * smoothstep(0.14, 0.28, ax), p.x)

                elif sk_name == "tail_volume":
                    if not is_eyes:
                        w_tail = smoothstep(0.20, 0.36, p.y) * smoothstep(0.32 + z_off, 0.44 + z_off, p.z) * smoothstep(0.18, 0.08, ax)
                        p.x *= (1.0 + 0.24 * w_tail)
                        p.y += 0.030 * w_tail
                        p.z += 0.024 * w_tail

                elif sk_name == "face_blink":
                    if is_eyes:
                        c_eye = Vector((math.copysign(eye_center_l.x, p.x), eye_center_l.y, eye_center_l.z))
                        p.z = c_eye.z + (p.z - c_eye.z) * 0.36
                        p.y += 0.005
                    else:
                        d_upper = math.sqrt(((ax - eye_center_l.x) / 0.075) ** 2 + ((p.z - (eye_center_l.z + 0.048)) / 0.048) ** 2)
                        if d_upper < 1.0 and p.y < -0.07:
                            w = smoothstep(1.0, 0.0, d_upper)
                            p.z -= 0.014 * w
                            p.y -= 0.005 * w
                        d_lower = math.sqrt(((ax - eye_center_l.x) / 0.070) ** 2 + ((p.z - (eye_center_l.z - 0.042)) / 0.042) ** 2)
                        if d_lower < 1.0 and p.y < -0.07:
                            w = smoothstep(1.0, 0.0, d_lower)
                            p.z += 0.008 * w

                elif sk_name == "face_fierce":
                    if is_eyes:
                        c_eye = Vector((math.copysign(eye_center_l.x, p.x), eye_center_l.y, eye_center_l.z))
                        p.z = c_eye.z + (p.z - c_eye.z) * 0.84
                    else:
                        d_brow = math.sqrt(((ax - eye_center_l.x) / 0.086) ** 2 + ((p.z - (eye_center_l.z + 0.056)) / 0.044) ** 2)
                        if d_brow < 1.0 and p.y < -0.07:
                            w = smoothstep(1.0, 0.0, d_brow)
                            t_in = clamp((eye_center_l.x - ax) / 0.062, -1.0, 1.0)
                            p.z -= 0.011 * w * t_in + 0.003 * w
                            p.y -= 0.008 * w

                sk.data[vi].co = p

    # 5 Canonical NLA Animations - Note: in Idle_Breath & Walk_Cycle, Pelvis lifts smoothly ALOFT (+0.10–0.13m)
    # while lower crystal tripod prongs gracefully tuck inward like a hovering optical prism construct!
    author_action_on_nla(arm_obj, "Idle_Breath", {
        1: {
            "Pelvis": ((0.0, 0.0, 0.095), (2.0, 0.0, 0.0)),
            "Spine": (None, (-2.0, 0.0, 0.0)),
            "Head": (None, (2.0, 2.0, 0.0)),
            "Wing_L_Upper": (None, (0.0, -6.0, -6.0)),
            "Wing_L_Mid": (None, (0.0, -4.0, -4.0)),
            "Wing_R_Upper": (None, (0.0, 6.0, 6.0)),
            "Wing_R_Mid": (None, (0.0, 4.0, 4.0)),
            "Prong_FL_Upper": (None, (10.0, 0.0, 8.0)),
            "Prong_FR_Upper": (None, (10.0, 0.0, -8.0)),
            "Prong_B_Upper": (None, (-12.0, 0.0, 0.0)),
            "Tail_01": (None, (6.0, 0.0, -6.0)),
        },
        30: {
            "Pelvis": ((0.0, 0.0, 0.135), (-2.0, 0.0, 0.0)),
            "Spine": (None, (2.0, 0.0, 0.0)),
            "Head": (None, (-2.0, -2.0, 2.0)),
            "Wing_L_Upper": (None, (0.0, 8.0, 6.0)),
            "Wing_L_Mid": (None, (0.0, 6.0, 5.0)),
            "Wing_R_Upper": (None, (0.0, -8.0, -6.0)),
            "Wing_R_Mid": (None, (0.0, -6.0, -5.0)),
            "Prong_FL_Upper": (None, (16.0, 0.0, 12.0)),
            "Prong_FR_Upper": (None, (16.0, 0.0, -12.0)),
            "Prong_B_Upper": (None, (-16.0, 0.0, 0.0)),
            "Tail_01": (None, (-6.0, 0.0, 6.0)),
        },
        60: {
            "Pelvis": ((0.0, 0.0, 0.095), (2.0, 0.0, 0.0)),
            "Spine": (None, (-2.0, 0.0, 0.0)),
            "Head": (None, (2.0, 2.0, 0.0)),
            "Wing_L_Upper": (None, (0.0, -6.0, -6.0)),
            "Wing_L_Mid": (None, (0.0, -4.0, -4.0)),
            "Wing_R_Upper": (None, (0.0, 6.0, 6.0)),
            "Wing_R_Mid": (None, (0.0, 4.0, 4.0)),
            "Prong_FL_Upper": (None, (10.0, 0.0, 8.0)),
            "Prong_FR_Upper": (None, (10.0, 0.0, -8.0)),
            "Prong_B_Upper": (None, (-12.0, 0.0, 0.0)),
            "Tail_01": (None, (6.0, 0.0, -6.0)),
        },
    })

    author_action_on_nla(arm_obj, "Walk_Cycle", {
        1: {
            "Pelvis": ((0.0, 0.0, 0.115), (10.0, 3.0, 0.0)),
            "Spine": (None, (4.0, -2.0, 0.0)),
            "Head": (None, (-12.0, 0.0, 0.0)),
            "Wing_L_Upper": (None, (-10.0, -8.0, -10.0)),
            "Wing_L_Mid": (None, (0.0, -6.0, -6.0)),
            "Wing_R_Upper": (None, (-10.0, 8.0, 10.0)),
            "Wing_R_Mid": (None, (0.0, 6.0, 6.0)),
            "Prong_FL_Upper": (None, (20.0, 0.0, 10.0)),
            "Prong_FR_Upper": (None, (20.0, 0.0, -10.0)),
            "Prong_B_Upper": (None, (-18.0, 0.0, 0.0)),
            "Tail_01": (None, (12.0, 0.0, -8.0)),
        },
        17: {
            "Pelvis": ((0.0, 0.0, 0.145), (12.0, -3.0, 0.0)),
            "Spine": (None, (4.0, 2.0, 0.0)),
            "Head": (None, (-14.0, 0.0, 0.0)),
            "Wing_L_Upper": (None, (-14.0, 8.0, 8.0)),
            "Wing_L_Mid": (None, (0.0, 6.0, 6.0)),
            "Wing_R_Upper": (None, (-14.0, -8.0, -8.0)),
            "Wing_R_Mid": (None, (0.0, -6.0, -6.0)),
            "Prong_FL_Upper": (None, (24.0, 0.0, 14.0)),
            "Prong_FR_Upper": (None, (24.0, 0.0, -14.0)),
            "Prong_B_Upper": (None, (-22.0, 0.0, 0.0)),
            "Tail_01": (None, (14.0, 0.0, 8.0)),
        },
        33: {
            "Pelvis": ((0.0, 0.0, 0.115), (10.0, 3.0, 0.0)),
            "Spine": (None, (4.0, -2.0, 0.0)),
            "Head": (None, (-12.0, 0.0, 0.0)),
            "Wing_L_Upper": (None, (-10.0, -8.0, -10.0)),
            "Wing_L_Mid": (None, (0.0, -6.0, -6.0)),
            "Wing_R_Upper": (None, (-10.0, 8.0, 10.0)),
            "Wing_R_Mid": (None, (0.0, 6.0, 6.0)),
            "Prong_FL_Upper": (None, (20.0, 0.0, 10.0)),
            "Prong_FR_Upper": (None, (20.0, 0.0, -10.0)),
            "Prong_B_Upper": (None, (-18.0, 0.0, 0.0)),
            "Tail_01": (None, (12.0, 0.0, -8.0)),
        },
    })

    atk_bones = ("Pelvis", "Spine", "Chest", "Head", "Wing_L_Upper", "Wing_L_Mid", "Wing_R_Upper", "Wing_R_Mid", "Prong_FL_Upper", "Prong_FR_Upper", "Prong_B_Upper", "Tail_01")
    author_action_on_nla(arm_obj, "Attack_Strike", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in atk_bones},
        9: {
            "Pelvis": ((0.0, 0.055, 0.065), (-10.0, 0.0, 0.0)),
            "Spine": (None, (-8.0, 0.0, 0.0)),
            "Chest": (None, (-6.0, 0.0, 0.0)),
            "Head": (None, (12.0, 0.0, 0.0)),
            "Wing_L_Upper": (None, (0.0, -14.0, 16.0)),
            "Wing_L_Mid": (None, (0.0, -10.0, 10.0)),
            "Wing_R_Upper": (None, (0.0, 14.0, -16.0)),
            "Wing_R_Mid": (None, (0.0, 10.0, -10.0)),
            "Prong_FL_Upper": (None, (16.0, 0.0, 10.0)),
            "Prong_FR_Upper": (None, (16.0, 0.0, -10.0)),
            "Prong_B_Upper": (None, (-14.0, 0.0, 0.0)),
            "Tail_01": (None, (-12.0, 0.0, 0.0)),
        },
        16: {
            "Pelvis": ((0.0, -0.090, 0.110), (14.0, 0.0, 0.0)),
            "Spine": (None, (10.0, 0.0, 0.0)),
            "Chest": (None, (10.0, 0.0, 0.0)),
            "Head": (None, (-14.0, 0.0, 0.0)),
            "Wing_L_Upper": (None, (12.0, 14.0, -18.0)),
            "Wing_L_Mid": (None, (0.0, 10.0, -12.0)),
            "Wing_R_Upper": (None, (12.0, -14.0, 18.0)),
            "Wing_R_Mid": (None, (0.0, -10.0, 12.0)),
            "Prong_FL_Upper": (None, (-14.0, 0.0, -8.0)),
            "Prong_FR_Upper": (None, (-14.0, 0.0, 8.0)),
            "Prong_B_Upper": (None, (14.0, 0.0, 0.0)),
            "Tail_01": (None, (16.0, 0.0, 0.0)),
        },
        30: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in atk_bones},
    })

    hit_bones = ("Pelvis", "Spine", "Head", "Wing_L_Upper", "Wing_R_Upper")
    author_action_on_nla(arm_obj, "Hit_React", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in hit_bones},
        7: {
            "Pelvis": ((0.0, 0.065, 0.020), (-12.0, 0.0, 5.0)),
            "Spine": (None, (-10.0, 0.0, -4.0)),
            "Head": (None, (-12.0, 6.0, 0.0)),
            "Wing_L_Upper": (None, (-14.0, -14.0, 12.0)),
            "Wing_R_Upper": (None, (-14.0, 14.0, -12.0)),
        },
        24: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in hit_bones},
    })

    sq_bones = ("Pelvis", "Spine", "Chest", "Head", "Wing_L_Upper", "Wing_L_Mid", "Wing_R_Upper", "Wing_R_Mid", "Prong_FL_Upper", "Prong_FL_Tip", "Prong_FR_Upper", "Prong_FR_Tip", "Prong_B_Upper", "Prong_B_Tip", "Tail_01")
    author_action_on_nla(arm_obj, "Stress_Squat", {
        1: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in sq_bones},
        15: {
            "Pelvis": ((0.0, 0.010, -0.068), (10.0, 0.0, 0.0)),
            "Spine": (None, (9.0, 0.0, 0.0)),
            "Chest": (None, (8.0, 0.0, 0.0)),
            "Head": (None, (-16.0, 0.0, 0.0)),
            "Wing_L_Upper": (None, (10.0, -16.0, -14.0)),
            "Wing_L_Mid": (None, (0.0, -10.0, -10.0)),
            "Wing_R_Upper": (None, (10.0, 16.0, 14.0)),
            "Wing_R_Mid": (None, (0.0, 10.0, 10.0)),
            "Prong_FL_Upper": (None, (-22.0, 0.0, -16.0)),
            "Prong_FL_Tip": (None, (18.0, 0.0, 12.0)),
            "Prong_FR_Upper": (None, (-22.0, 0.0, 16.0)),
            "Prong_FR_Tip": (None, (18.0, 0.0, -12.0)),
            "Prong_B_Upper": (None, (24.0, 0.0, 0.0)),
            "Prong_B_Tip": (None, (-18.0, 0.0, 0.0)),
            "Tail_01": (None, (14.0, 0.0, 0.0)),
        },
        30: {b: ((0.0, 0.0, 0.0) if b == "Pelvis" else None, (0.0, 0.0, 0.0)) for b in sq_bones},
    })

    collider_entry = compute_colliders_metadata(
        archetype="floating_construct",
        arm_obj=arm_obj,
        meshes=[body_obj, eyes_obj],
        foot_bones=[
            ("Prong_FL_Tip", Vector((0.185, -0.158, 0.0)), 0.070),
            ("Prong_FR_Tip", Vector((-0.185, -0.158, 0.0)), 0.070),
            ("Prong_B_Tip", Vector((0.0, 0.210, 0.0)), 0.070),
        ],
        head_radius=0.195,
        torso_radius=0.255,
        pelvis_radius=0.175,
    )

    glb_path = out_dir / "floating_construct_template.glb"
    usdz_path = out_dir / "floating_construct_template.usdz"
    turnaround_path = out_dir / "floating_construct_turnaround.png"
    export_archetype_assets(arm_obj, [body_obj, eyes_obj], glb_path, usdz_path, turnaround_path)

    return {
        "archetype": "floating_construct",
        "glb": str(glb_path),
        "usdz": str(usdz_path),
        "turnaround": str(turnaround_path),
        "build_time_ms": round((time.perf_counter() - t0) * 1000.0, 1),
        "colliders": collider_entry,
    }


# ---------------------------------------------------------------------------
# 11 Sculpted Watertight Blender Modular Socket Parts (outputs/parts/*.glb)
# ---------------------------------------------------------------------------

def _add_loft_tube(
    bm: bmesh.types.BMesh,
    stations: Sequence[Tuple[Vector, Vector, Vector, float, float]],
    n_seg: int = 10,
    closed_loop: bool = False,
    cap_start_offset: Optional[Vector] = None,
    cap_end_offset: Optional[Vector] = None,
) -> None:
    """Append a watertight manifold sculpted tube/torus/spire to an existing BMesh."""
    rings: List[List[bmesh.types.BMVert]] = []
    for center, ax_a, ax_b, ra, rb in stations:
        aa = ax_a.normalized()
        ab = ax_b.normalized()
        ring = []
        for k in range(n_seg):
            ang = (k / float(n_seg)) * 2.0 * math.pi
            pos = center + aa * (math.cos(ang) * ra) + ab * (math.sin(ang) * rb)
            ring.append(bm.verts.new(pos))
        rings.append(ring)

    n_rings = len(rings)
    n_spans = n_rings if closed_loop else (n_rings - 1)
    for i in range(n_spans):
        r0 = rings[i]
        r1 = rings[(i + 1) % n_rings]
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))

    if not closed_loop:
        c0 = sum((v.co for v in rings[0]), Vector((0, 0, 0))) / n_seg
        if cap_start_offset is not None:
            c0 += cap_start_offset
        vc0 = bm.verts.new(c0)
        for k in range(n_seg):
            bm.faces.new((rings[0][(k + 1) % n_seg], rings[0][k], vc0))

        c1 = sum((v.co for v in rings[-1]), Vector((0, 0, 0))) / n_seg
        if cap_end_offset is not None:
            c1 += cap_end_offset
        vc1 = bm.verts.new(c1)
        for k in range(n_seg):
            bm.faces.new((rings[-1][k], rings[-1][(k + 1) % n_seg], vc1))


def _export_modular_part(
    part_name: str,
    bm: bmesh.types.BMesh,
    accent_fn: Callable[[Vector, Vector], float],
    spec_fn: Callable[[Vector, Vector], float],
    parts_dir: Path,
    flat_shaded: bool = False,
    subdiv_levels: int = 0,
) -> Dict:
    bpy.ops.wm.read_factory_settings(use_empty=True)

    bm.normal_update()
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    non_man = [e for e in bm.edges if not e.is_manifold]
    if non_man:
        raise RuntimeError(f"Modular part '{part_name}' has {len(non_man)} non-manifold edges!")

    mesh = bpy.data.meshes.new(part_name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(part_name, mesh)
    bpy.context.scene.collection.objects.link(obj)

    if subdiv_levels > 0:
        sub = obj.modifiers.new("Subsurf", "SUBSURF")
        sub.levels = subdiv_levels
        sub.render_levels = subdiv_levels
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier="Subsurf")

    for poly in obj.data.polygons:
        poly.use_smooth = not flat_shaded
    obj.data.update()

    # Smart UV project clean UV0 for procedural shaders
    if not obj.data.uv_layers:
        obj.data.uv_layers.new(name="UVMap")
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")

    bake_vertex_colors(obj.data, accent_fn, spec_fn, ao_samples=24, ao_distance=0.22, smooth_rg=0.20)

    mat = create_body_material(
        "Mat_" + part_name,
        primary_rgb=(0.76, 0.45, 0.30),
        secondary_rgb=(0.94, 0.88, 0.76),
        matte_roughness=0.72,
        spec_roughness=0.20,
    )
    obj.data.materials.append(mat)

    obj.data.calc_loop_triangles()
    tri_count = len(obj.data.loop_triangles)

    glb_path = parts_dir / f"{part_name}.glb"
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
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
    )
    return {
        "part": part_name,
        "glb": str(glb_path),
        "tris": tri_count,
        "bytes": os.path.getsize(glb_path),
    }


def build_modular_parts(out_dir: Path) -> List[Dict]:
    """
    Build all 11 sculpted, watertight Blender modular socket parts (`outputs/parts/*.glb`)
    oriented cleanly with mounting base at origin (0,0,0) and growing along +Z (exports to +Y glTF).
    """
    parts_dir = out_dir / "parts"
    parts_dir.mkdir(parents=True, exist_ok=True)
    results: List[Dict] = []
    ax_x = Vector((1.0, 0.0, 0.0))
    ax_y = Vector((0.0, 1.0, 0.0))
    ax_z = Vector((0.0, 0.0, 1.0))

    # --- 1. crest_glaze_rim.glb: Fluted Ceramic Vessel Crown Halo & Spout Bead ---
    bm = bmesh.new()
    n_ring = 16
    ring_st = []
    for i in range(n_ring):
        a = (i / float(n_ring)) * 2.0 * math.pi
        rad_maj = 0.082
        z_wave = 0.036 + 0.016 * math.cos(a) + 0.008 * math.cos(a * 3.0)
        c = Vector((math.sin(a) * rad_maj, -math.cos(a) * rad_maj, z_wave))
        radial = Vector((math.sin(a), -math.cos(a), 0.0)).normalized()
        thick = 0.022 + 0.007 * math.cos(a)
        ring_st.append((c, radial, ax_z, thick * 0.85, thick))
    _add_loft_tube(bm, ring_st, n_seg=8, closed_loop=True)
    # Central kiln steam-drop bead perched at front lip
    _add_loft_tube(bm, [
        (Vector((0.0, -0.072, 0.035)), ax_x, ax_y, 0.022, 0.022),
        (Vector((0.0, -0.088, 0.072)), ax_x, ax_y, 0.018, 0.024),
        (Vector((0.0, -0.078, 0.102)), ax_x, ax_y, 0.008, 0.010),
    ], n_seg=8, cap_start_offset=Vector((0, 0, -0.012)), cap_end_offset=Vector((0, 0, 0.012)))
    results.append(_export_modular_part(
        "crest_glaze_rim", bm,
        accent_fn=lambda co, _n: smoothstep(0.025, 0.075, co.z),
        spec_fn=lambda co, _n: smoothstep(0.018, 0.055, co.z),
        parts_dir=parts_dir, subdiv_levels=1,
    ))

    # --- 2. crest_copper_antenna.glb: Twin-Coil Copper Tesla Spark-Prong Tuning Fork ---
    bm = bmesh.new()
    # Ribbed ceramic insulator base collar
    _add_loft_tube(bm, [
        (Vector((0.0, 0.0, -0.005)), ax_x, ax_y, 0.036, 0.036),
        (Vector((0.0, 0.0, 0.018)), ax_x, ax_y, 0.042, 0.042),
        (Vector((0.0, 0.0, 0.032)), ax_x, ax_y, 0.026, 0.026),
        (Vector((0.0, 0.0, 0.048)), ax_x, ax_y, 0.038, 0.038),
        (Vector((0.0, 0.0, 0.068)), ax_x, ax_y, 0.022, 0.022),
    ], n_seg=10, cap_start_offset=Vector((0, 0, -0.010)), cap_end_offset=Vector((0, 0, 0.010)))
    # Twin arched copper electrode prongs with sphere-bulb spark tips
    for s in (-1.0, 1.0):
        _add_loft_tube(bm, [
            (Vector((s * 0.014, 0.0, 0.055)), ax_x, ax_y, 0.014, 0.014),
            (Vector((s * 0.046, 0.008, 0.110)), ax_x, ax_y, 0.012, 0.012),
            (Vector((s * 0.054, 0.014, 0.165)), ax_x, ax_y, 0.009, 0.009),
            (Vector((s * 0.042, 0.012, 0.195)), ax_x, ax_y, 0.018, 0.018),
        ], n_seg=8, cap_start_offset=Vector((0, 0, -0.008)), cap_end_offset=Vector((0, 0, 0.014)))
    results.append(_export_modular_part(
        "crest_copper_antenna", bm,
        accent_fn=lambda co, _n: smoothstep(0.14, 0.19, co.z),
        spec_fn=lambda co, _n: smoothstep(0.045, 0.075, co.z),
        parts_dir=parts_dir,
    ))

    # --- 3. crest_plush_tuft.glb: 3-Lobe Stitched Yarn Cushion Tuft & Center Button ---
    bm = bmesh.new()
    for ang_deg, lean, h in ((0.0, 0.02, 0.105), (125.0, 0.052, 0.088), (235.0, 0.052, 0.088)):
        rad = math.radians(ang_deg)
        dx, dy = math.sin(rad) * lean, -math.cos(rad) * lean
        _add_loft_tube(bm, [
            (Vector((dx * 0.25, dy * 0.25, -0.005)), ax_x, ax_y, 0.032, 0.032),
            (Vector((dx * 0.70, dy * 0.70, h * 0.45)), ax_x, ax_y, 0.046, 0.042),
            (Vector((dx * 1.05, dy * 1.05, h * 0.85)), ax_x, ax_y, 0.036, 0.034),
            (Vector((dx * 1.15, dy * 1.15, h)), ax_x, ax_y, 0.018, 0.018),
        ], n_seg=8, cap_start_offset=Vector((0, 0, -0.012)), cap_end_offset=Vector((0, 0, 0.015)))
    # Cute center stitched button cap
    _add_loft_tube(bm, [
        (Vector((0.0, -0.018, 0.010)), ax_x, ax_z, 0.022, 0.018),
        (Vector((0.0, -0.036, 0.022)), ax_x, ax_z, 0.020, 0.016),
    ], n_seg=8, cap_start_offset=Vector((0, 0.008, 0)), cap_end_offset=Vector((0, -0.008, 0)))
    results.append(_export_modular_part(
        "crest_plush_tuft", bm,
        accent_fn=lambda co, _n: smoothstep(0.025, 0.095, co.z),
        spec_fn=lambda co, _n: smoothstep(0.032, 0.014, (co - Vector((0.0, -0.036, 0.022))).length) * 0.85,
        parts_dir=parts_dir, subdiv_levels=1,
    ))

    # --- 4. crest_facet_crown.glb: Sharp Tri-Shard Cut-Glass Optical Diadem ---
    bm = bmesh.new()
    for sx, sy, h, w in ((0.0, -0.01, 0.165, 0.036), (0.058, 0.012, 0.125, 0.026), (-0.058, 0.012, 0.125, 0.026)):
        tilt_x = sx * 0.45
        _add_loft_tube(bm, [
            (Vector((sx * 0.7, sy, -0.006)), ax_x, ax_y, w * 0.85, w * 0.72),
            (Vector((sx + tilt_x * 0.4, sy + 0.01, h * 0.35)), ax_x, ax_y, w, w * 0.82),
            (Vector((sx + tilt_x, sy + 0.025, h * 0.82)), ax_x, ax_y, w * 0.48, w * 0.40),
        ], n_seg=6, cap_start_offset=Vector((0, 0, -0.014)), cap_end_offset=Vector((tilt_x * 0.3, 0.01, h * 0.24)))
    results.append(_export_modular_part(
        "crest_facet_crown", bm,
        accent_fn=lambda co, _n: smoothstep(0.04, 0.14, co.z),
        spec_fn=lambda co, _n: 0.95,
        parts_dir=parts_dir, flat_shaded=True,
    ))

    # --- 5. shell_vessel_handle.glb: Glazed Kiln-Spout Thumb-Crest & Ceramic Collar Boss ---
    bm = bmesh.new()
    # Sculpted glazed stoneware lid-collar & thumb-arch crest (mounts cleanly on upper back rim!)
    _add_loft_tube(bm, [
        (Vector((0.0, 0.0, -0.010)), ax_x, ax_y, 0.068, 0.048),
        (Vector((0.0, 0.0, 0.024)), ax_x, ax_y, 0.078, 0.054),
        (Vector((0.0, 0.008, 0.058)), ax_x, ax_y, 0.052, 0.038),
        (Vector((0.0, 0.016, 0.095)), ax_x, ax_y, 0.026, 0.022),
    ], n_seg=10, cap_start_offset=Vector((0, 0, -0.012)), cap_end_offset=Vector((0, 0.008, 0.020)))
    # Fluted ceramic ear-scroll side wings
    for s in (-1.0, 1.0):
        _add_loft_tube(bm, [
            (Vector((s * 0.050, 0.0, 0.015)), ax_y, ax_z, 0.024, 0.022),
            (Vector((s * 0.088, 0.012, 0.032)), ax_y, ax_z, 0.020, 0.018),
            (Vector((s * 0.098, 0.024, 0.058)), ax_y, ax_z, 0.013, 0.013),
        ], n_seg=8, cap_start_offset=Vector((-s * 0.01, 0, 0)), cap_end_offset=Vector((s * 0.008, 0.008, 0.014)))
    results.append(_export_modular_part(
        "shell_vessel_handle", bm,
        accent_fn=lambda co, _n: smoothstep(0.015, 0.075, co.z),
        spec_fn=lambda co, _n: smoothstep(0.010, 0.045, co.z),
        parts_dir=parts_dir, subdiv_levels=1,
    ))

    # --- 6. shell_helical_coil.glb: Stacked Helical Copper Dynamo Spring Pack ---
    bm = bmesh.new()
    # Machined insulated front & rear end-caps + 3.5-turn true helical copper spring coil!
    for y_cap in (-0.095, 0.095):
        _add_loft_tube(bm, [
            (Vector((0.0, y_cap - 0.014, 0.045)), ax_x, ax_z, 0.068, 0.052),
            (Vector((0.0, y_cap, 0.045)), ax_x, ax_z, 0.076, 0.058),
            (Vector((0.0, y_cap + 0.014, 0.045)), ax_x, ax_z, 0.068, 0.052),
        ], n_seg=10, cap_start_offset=Vector((0, -0.010, 0)), cap_end_offset=Vector((0, 0.010, 0)))
    # Helical copper coil wire spiraling cleanly between the two insulated caps!
    n_h = 34
    h_st = []
    for i in range(n_h):
        t = i / float(n_h - 1)
        ang = t * 3.5 * 2.0 * math.pi
        y_pos = lerp(-0.088, 0.088, t)
        rad_x, rad_z = 0.062, 0.046
        c = Vector((math.cos(ang) * rad_x, y_pos, 0.048 + math.sin(ang) * rad_z))
        radial = Vector((math.cos(ang), 0.0, math.sin(ang))).normalized()
        h_st.append((c, radial, ax_y, 0.014, 0.014))
    _add_loft_tube(bm, h_st, n_seg=6, cap_start_offset=Vector((0, -0.008, 0)), cap_end_offset=Vector((0, 0.008, 0)))
    results.append(_export_modular_part(
        "shell_helical_coil", bm,
        accent_fn=lambda co, _n: smoothstep(0.068, 0.095, abs(co.y)) * 0.25 + smoothstep(0.075, 0.105, co.z) * 0.85,
        spec_fn=lambda co, _n: smoothstep(0.090, 0.072, abs(co.y)),
        parts_dir=parts_dir,
    ))

    # --- 7. shell_quilted_bolster.glb: Tufted Quilted Mini Bolster Cushion Pack ---
    bm = bmesh.new()
    # Stuffed cushion cylinder with cinched piped end-rings!
    _add_loft_tube(bm, [
        (Vector((-0.110, 0.0, 0.044)), ax_y, ax_z, 0.054, 0.042),
        (Vector((-0.092, 0.0, 0.044)), ax_y, ax_z, 0.072, 0.056),  # left piped rim
        (Vector((-0.045, 0.0, 0.048)), ax_y, ax_z, 0.082, 0.064),  # left pillow bay
        (Vector((0.000, 0.0, 0.044)), ax_y, ax_z, 0.068, 0.050),   # central quilted cinch strap!
        (Vector((0.045, 0.0, 0.048)), ax_y, ax_z, 0.082, 0.064),   # right pillow bay
        (Vector((0.092, 0.0, 0.044)), ax_y, ax_z, 0.072, 0.056),   # right piped rim
        (Vector((0.110, 0.0, 0.044)), ax_y, ax_z, 0.054, 0.042),
    ], n_seg=10, cap_start_offset=Vector((-0.018, 0, 0)), cap_end_offset=Vector((0.018, 0, 0)))
    results.append(_export_modular_part(
        "shell_quilted_bolster", bm,
        accent_fn=lambda co, _n: max(smoothstep(0.022, 0.006, abs(co.x)), smoothstep(0.078, 0.096, abs(co.x))),
        spec_fn=lambda co, _n: smoothstep(0.018, 0.005, abs(co.x)) * smoothstep(0.07, 0.095, co.z) * 0.65,
        parts_dir=parts_dir, subdiv_levels=1,
    ))

    # --- 8. shell_prism_fin.glb: Tri-Blade Cut-Glass Dorsal Optical Prism Fin Array ---
    bm = bmesh.new()
    for sx, sy, h, w in ((0.0, 0.0, 0.175, 0.042), (0.058, 0.028, 0.125, 0.028), (-0.058, 0.028, 0.125, 0.028)):
        _add_loft_tube(bm, [
            (Vector((sx * 0.6, sy, -0.008)), ax_x, ax_y, w * 0.65, w * 1.15),
            (Vector((sx, sy + 0.018, h * 0.40)), ax_x, ax_y, w * 0.75, w * 1.35),
            (Vector((sx * 1.25, sy + 0.042, h * 0.85)), ax_x, ax_y, w * 0.35, w * 0.65),
        ], n_seg=6, cap_start_offset=Vector((0, 0, -0.012)), cap_end_offset=Vector((sx * 0.25, 0.024, h * 0.22)))
    results.append(_export_modular_part(
        "shell_prism_fin", bm,
        accent_fn=lambda co, _n: smoothstep(0.04, 0.15, co.z),
        spec_fn=lambda co, _n: 0.96,
        parts_dir=parts_dir, flat_shaded=True,
    ))

    # --- 9. tail_glaze_plume.glb: Sculpted Curled Glaze-Drip / Yarn-Tuft Tail Plume ---
    bm = bmesh.new()
    _add_loft_tube(bm, [
        (Vector((0.0, 0.0, -0.006)), ax_x, ax_y, 0.032, 0.032),
        (Vector((0.0, 0.006, 0.036)), ax_x, ax_y, 0.054, 0.050),
        (Vector((0.0, -0.008, 0.088)), ax_x, ax_y, 0.048, 0.042),
        (Vector((0.0, -0.036, 0.132)), ax_x, ax_y, 0.026, 0.024),
        (Vector((0.0, -0.052, 0.156)), ax_x, ax_y, 0.012, 0.012),
    ], n_seg=10, cap_start_offset=Vector((0, 0, -0.010)), cap_end_offset=Vector((0, -0.012, 0.014)))
    results.append(_export_modular_part(
        "tail_glaze_plume", bm,
        accent_fn=lambda co, _n: smoothstep(0.02, 0.12, co.z),
        spec_fn=lambda co, _n: smoothstep(0.03, 0.11, co.z) * 0.88,
        parts_dir=parts_dir, subdiv_levels=1,
    ))

    # --- 10. tail_spark_prong.glb: Bifurcated Copper Spark-Gap Electrode Caliper ---
    bm = bmesh.new()
    # Insulator sleeve base
    _add_loft_tube(bm, [
        (Vector((0.0, 0.0, -0.006)), ax_x, ax_y, 0.034, 0.034),
        (Vector((0.0, 0.0, 0.022)), ax_x, ax_y, 0.042, 0.042),
        (Vector((0.0, 0.0, 0.044)), ax_x, ax_y, 0.030, 0.030),
    ], n_seg=8, cap_start_offset=Vector((0, 0, -0.010)), cap_end_offset=Vector((0, 0, 0.008)))
    # Twin curved lightning-caliper copper tines
    for s in (-1.0, 1.0):
        _add_loft_tube(bm, [
            (Vector((s * 0.016, 0.0, 0.036)), ax_x, ax_y, 0.018, 0.016),
            (Vector((s * 0.058, 0.0, 0.088)), ax_x, ax_y, 0.016, 0.014),
            (Vector((s * 0.054, 0.0, 0.145)), ax_x, ax_y, 0.012, 0.011),
            (Vector((s * 0.024, 0.0, 0.175)), ax_x, ax_y, 0.009, 0.009),
        ], n_seg=6, cap_start_offset=Vector((0, 0, -0.008)), cap_end_offset=Vector((-s * 0.012, 0, 0.016)))
    results.append(_export_modular_part(
        "tail_spark_prong", bm,
        accent_fn=lambda co, _n: smoothstep(0.11, 0.17, co.z),
        spec_fn=lambda co, _n: smoothstep(0.032, 0.055, co.z),
        parts_dir=parts_dir, flat_shaded=True,
    ))

    # --- 11. tail_crystal_spike.glb: Faceted Cut-Glass Bipyramid Optical Spearhead ---
    bm = bmesh.new()
    _add_loft_tube(bm, [
        (Vector((0.0, 0.0, -0.006)), ax_x, ax_y, 0.024, 0.024),
        (Vector((0.0, 0.0, 0.048)), ax_x, ax_y, 0.056, 0.044),
        (Vector((0.0, 0.0, 0.115)), ax_x, ax_y, 0.034, 0.028),
        (Vector((0.0, 0.0, 0.168)), ax_x, ax_y, 0.012, 0.010),
    ], n_seg=6, cap_start_offset=Vector((0, 0, -0.014)), cap_end_offset=Vector((0, 0, 0.026)))
    results.append(_export_modular_part(
        "tail_crystal_spike", bm,
        accent_fn=lambda co, _n: smoothstep(0.05, 0.16, co.z),
        spec_fn=lambda co, _n: 0.98,
        parts_dir=parts_dir, flat_shaded=True,
    ))

    return results


# ---------------------------------------------------------------------------
# Collider Metadata Computation (glTF / Godot +Y up, +Z forward)
# ---------------------------------------------------------------------------

def compute_colliders_metadata(
    archetype: str,
    arm_obj: bpy.types.Object,
    meshes: Sequence[bpy.types.Object],
    foot_bones: Sequence[Tuple[str, Vector, float]],
    head_radius: float,
    torso_radius: float,
    pelvis_radius: float,
) -> Dict:
    all_pts = [obj.matrix_world @ v.co for obj in meshes for v in obj.data.vertices]
    xs = [p.x for p in all_pts]
    ys = [p.y for p in all_pts]
    zs = [p.z for p in all_pts]
    bmin = Vector((min(xs), min(ys), min(zs)))
    bmax = Vector((max(xs), max(ys), max(zs)))
    com = sum(all_pts, Vector((0, 0, 0))) / len(all_pts)

    height = bmax.z - bmin.z
    half_x = 0.5 * (bmax.x - bmin.x)
    half_y = 0.5 * (bmax.y - bmin.y)
    cap_radius = min(max(half_x, half_y) * 0.72, height * 0.45)
    cap_height = max(height, 2.0 * cap_radius)
    cap_center_bl = Vector((0.5 * (bmin.x + bmax.x), 0.5 * (bmin.y + bmax.y), bmin.z + 0.5 * cap_height))

    def bone_mid(bname: str) -> Vector:
        b = arm_obj.data.bones[bname]
        return 0.5 * (b.head_local + b.tail_local)

    hurtboxes = [
        {"name": "hurtbox_head", "bone": "Head", "world_center_rest_m": bl_to_gltf(bone_mid("Head")), "radius_m": round(head_radius, 4)},
        {"name": "hurtbox_torso", "bone": "Chest", "world_center_rest_m": bl_to_gltf(bone_mid("Chest")), "radius_m": round(torso_radius, 4)},
        {"name": "hurtbox_pelvis", "bone": "Pelvis", "world_center_rest_m": bl_to_gltf(bone_mid("Pelvis")), "radius_m": round(pelvis_radius, 4)},
    ]

    pads = [
        {"bone": bname, "position_m": bl_to_gltf(pos_bl), "radius_m": round(rad, 4), "normal": [0.0, 1.0, 0.0]}
        for bname, pos_bl, rad in foot_bones
    ]

    sockets = {
        sname: {
            "parent_bone": arm_obj.data.bones[sname].parent.name if arm_obj.data.bones[sname].parent else None,
            "position_m": bl_to_gltf(arm_obj.data.bones[sname].head_local),
        }
        for sname in SOCKET_BONES
    }

    gltf_min = [round(bmin.x, 5), round(bmin.z, 5), round(-bmax.y, 5)]
    gltf_max = [round(bmax.x, 5), round(bmax.z, 5), round(-bmin.y, 5)]
    gltf_size = [round(gltf_max[i] - gltf_min[i], 5) for i in range(3)]

    return {
        "archetype": archetype,
        "coordinate_system": "gltf_godot_yup_zforward",
        "bounds_m": {"min": gltf_min, "max": gltf_max, "size": gltf_size},
        "center_of_mass_m": bl_to_gltf(com),
        "root_capsule": {
            "center_m": bl_to_gltf(cap_center_bl),
            "radius_m": round(cap_radius, 4),
            "height_m": round(cap_height, 4),
            "axis": "Y",
            "bottom_y_m": round(bmin.z, 5),
            "top_y_m": round(bmin.z + cap_height, 5),
        },
        "hurtboxes": hurtboxes,
        "ground_contact_pads": pads,
        "sockets": sockets,
    }


# ---------------------------------------------------------------------------
# Export GLB + USDZ + Crisp 1024x1024 2x2 Headless EEVEE Turnaround Sheet
# ---------------------------------------------------------------------------

def render_turnaround_sheet(
    meshes: Sequence[bpy.types.Object],
    out_png: Path,
    tile_res: int = 512,
) -> None:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = tile_res
    scene.render.resolution_y = tile_res
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"

    world = bpy.data.worlds.new("StudioWorld")
    scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.16, 0.18, 0.22, 1.0)
        bg.inputs["Strength"].default_value = 1.05

    lights = []
    for lname, energy, col, pos, rot_deg in (
        ("KeyLight", 3.6, (1.0, 0.96, 0.90), (2.2, -2.5, 2.8), (44, 0, 38)),
        ("FillLight", 1.7, (0.82, 0.90, 1.0), (-2.5, -1.8, 1.6), (60, 0, -54)),
        ("RimLight", 2.6, (0.88, 0.95, 1.0), (0.4, 2.8, 2.2), (52, 0, 168)),
    ):
        ld = bpy.data.lights.new(lname, type="SUN")
        ld.energy = energy
        ld.color = col
        lo = bpy.data.objects.new(lname, ld)
        lo.location = pos
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        scene.collection.objects.link(lo)
        lights.append(lo)

    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=0.95, depth=0.01, location=(0, 0, -0.0055))
    ground = bpy.context.active_object
    gmat = bpy.data.materials.new("GroundMat")
    gbsdf = gmat.node_tree.nodes.get("Principled BSDF")
    if gbsdf:
        gbsdf.inputs["Base Color"].default_value = (0.25, 0.28, 0.32, 1.0)
        gbsdf.inputs["Roughness"].default_value = 0.88
    ground.data.materials.append(gmat)

    pts = [obj.matrix_world @ v.co for obj in meshes for v in obj.data.vertices]
    bmin = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    bmax = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    center = 0.5 * (bmin + bmax)
    radius = max((p - center).length for p in pts)
    dist = radius * 3.1

    cam_data = bpy.data.cameras.new("TurnaroundCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = radius * 2.48
    cam_obj = bpy.data.objects.new("TurnaroundCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    az = math.radians(32.0)
    el = math.radians(12.0)
    hero_dir = Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el))).normalized()
    views = [
        ("front", Vector((0.0, -1.0, 0.05)).normalized()),
        ("hero_3_4", hero_dir),
        ("side", Vector((1.0, 0.0, 0.05)).normalized()),
        ("top", Vector((0.0, -0.02, 1.0)).normalized()),
    ]

    tiles: List[np.ndarray] = []
    tmp_tile = out_png.parent / f"._{out_png.stem}_tile.png"
    for _vname, vdir in views:
        cam_obj.location = center + vdir * dist
        look_dir = (center - cam_obj.location).normalized()
        cam_obj.rotation_euler = look_dir.to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(tmp_tile)
        bpy.ops.render.render(write_still=True)

        img = bpy.data.images.load(str(tmp_tile))
        arr = np.empty(tile_res * tile_res * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        bpy.data.images.remove(img)
        tiles.append(arr.reshape((tile_res, tile_res, 4)))

    if tmp_tile.exists():
        tmp_tile.unlink()

    grid = np.zeros((tile_res * 2, tile_res * 2, 4), dtype=np.float32)
    grid[tile_res:, :tile_res] = tiles[0]
    grid[tile_res:, tile_res:] = tiles[1]
    grid[:tile_res, :tile_res] = tiles[2]
    grid[:tile_res, tile_res:] = tiles[3]

    out_img = bpy.data.images.new("TurnaroundGrid", width=tile_res * 2, height=tile_res * 2, alpha=True)
    out_img.pixels.foreach_set(grid.ravel())
    out_img.filepath_raw = str(out_png)
    out_img.file_format = "PNG"
    out_img.save()
    bpy.data.images.remove(out_img)

    for obj in [cam_obj, ground] + lights:
        bpy.data.objects.remove(obj, do_unlink=True)


def export_archetype_assets(
    arm_obj: bpy.types.Object,
    meshes: Sequence[bpy.types.Object],
    glb_path: Path,
    usdz_path: Path,
    turnaround_path: Path,
) -> None:
    reset_pose(arm_obj)
    for m in meshes:
        if m.data.shape_keys:
            for kb in m.data.shape_keys.key_blocks:
                kb.value = 0.0

    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    for m in meshes:
        m.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj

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
        export_def_bones=False,
        export_skins=True,
        export_all_influences=False,
        export_influence_nb=4,
        export_morph=True,
        export_morph_normal=True,
        export_animations=True,
        export_animation_mode="NLA_TRACKS",
        export_nla_strips=True,
        export_reset_pose_bones=True,
        export_optimize_animation_size=True,
    )

    render_turnaround_sheet(meshes, turnaround_path, tile_res=512)

    # Blender 5.2's UsdShade converter crashes if ShaderNodeAttribute links drive scalar
    # Roughness/Metallic/Coat/Specular sockets; detach only those scalar links before USDZ export
    # while keeping Base Color & Eye image textures 100% intact for QuickLook!
    for m in meshes:
        for mat in m.data.materials:
            if mat and mat.node_tree:
                bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
                if bsdf is not None:
                    for sock_name, fallback in (
                        ("Roughness", 0.65),
                        ("Metallic", 0.08),
                        ("Coat Weight", 0.0),
                        ("Specular IOR Level", 0.35),
                    ):
                        if sock_name in bsdf.inputs and bsdf.inputs[sock_name].is_linked:
                            for lnk in list(bsdf.inputs[sock_name].links):
                                mat.node_tree.links.remove(lnk)
                            bsdf.inputs[sock_name].default_value = fallback

    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    for m in meshes:
        m.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj

    bpy.ops.wm.usd_export(
        filepath=str(usdz_path),
        selected_objects_only=True,
        export_animation=True,
        export_uvmaps=True,
    )


# ---------------------------------------------------------------------------
# Main CLI Entrypoint
# ---------------------------------------------------------------------------

def parse_args(argv: List[str]) -> argparse.Namespace:
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description="Compile Scanmon Object-DNA archetype templates & sculpted modular parts.")
    parser.add_argument(
        "--out",
        type=str,
        default=str(Path(__file__).resolve().parent.parent / "outputs"),
        help="Output directory for .glb, .usdz, parts/*.glb, colliders.json, and turnaround PNGs.",
    )
    parser.add_argument(
        "--only",
        type=str,
        default=None,
        help="Optional comma-separated subset to build (e.g. biped_hopper,biped_neutral,quadruped,quadruped_damper,floating_construct,parts).",
    )
    return parser.parse_args(argv)


def main() -> None:
    t_total = time.perf_counter()
    args = parse_args(sys.argv)
    out_dir = Path(args.out).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    wanted = None
    if args.only:
        wanted = {s.strip() for s in args.only.split(",") if s.strip()}

    builders = [
        ("biped_hopper", build_biped_hopper),
        ("biped_neutral", build_biped_neutral),
        ("quadruped", build_quadruped),
        ("quadruped_damper", build_quadruped_damper),
        ("floating_construct", build_floating_construct),
    ]

    results = []
    for name, fn in builders:
        if wanted is None or name in wanted:
            results.append(fn(out_dir))

    parts_results = []
    if wanted is None or "parts" in wanted:
        parts_results = build_modular_parts(out_dir)

    colliders_path = out_dir / "colliders.json"
    existing_arch = {}
    if wanted is not None and colliders_path.exists():
        try:
            existing_arch = json.loads(colliders_path.read_text(encoding="utf-8")).get("archetypes", {})
        except Exception:
            existing_arch = {}
    for r in results:
        existing_arch[r["archetype"]] = r["colliders"]

    colliders_doc = {
        "schema_version": "scanmon.colliders.v1",
        "coordinate_system": "gltf_godot_yup_zforward",
        "blender_version": bpy.app.version_string,
        "archetypes": existing_arch,
    }
    colliders_path.write_text(json.dumps(colliders_doc, indent=2) + "\n", encoding="utf-8")

    total_ms = (time.perf_counter() - t_total) * 1000.0
    summary = {
        "status": "OK",
        "blender_version": bpy.app.version_string,
        "total_build_time_ms": round(total_ms, 1),
        "colliders_json": str(colliders_path),
        "archetypes": [
            {
                "archetype": r["archetype"],
                "glb": r["glb"],
                "glb_bytes": os.path.getsize(r["glb"]),
                "usdz": r["usdz"],
                "usdz_bytes": os.path.getsize(r["usdz"]),
                "turnaround": r["turnaround"],
                "build_time_ms": r["build_time_ms"],
            }
            for r in results
        ],
        "modular_parts": parts_results,
    }
    print("=== ARCHETYPE_COMPILER_SUMMARY ===")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
