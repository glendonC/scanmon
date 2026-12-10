#!/usr/bin/env python3
"""
Scanmon Creature Lab - Automated Rigid Object-DNA Shell Synthesizer & 6-Gate QA (Blender 5.2 LTS)
=================================================================================================
Compounding Species Rigid Snap-to-Socket Shell Factory:
  - Builds stylized, watertight manifold, non-deforming **Torso Shell** (`Socket_Back_Shell`)
    and **Head Crest** (`Socket_Head_Crest`) `.glb` assets tailored to any scanned object motif:
      * `camera_rangefinder` - Vintage 35mm film camera (twin-deck housing, stepped glass
                                     lens barrel, fluted focus ring, knurled dials, pentaprism crest)
      * `sneaker_runner` - Running sneaker (sculpted rocker midsole, speed-stripe saddle,
                                     heel counter cup, eyelet lace ridge, padded tongue collar crest)
      * `desk_lamp_dome` - Brass banker's/architect desk lamp (curved parabolic hood,
                                     rolled lip, articulated twin-arm bracket, rotary switch crest)
      * `headphone_cans`, `hardcover_tome`, `umbrella_canopy`, `musical_instrument`,
        `wheeled_deck`, `vessel_flask`, `generic_sculpted_carapace`
  - Bakes full 4-channel `COLOR_0` RGBA:
      R = discrete dihedral curvature (edge wear / glaze break)
      G = hemisphere raycast cavity Ambient Occlusion
      B = accent zone mask (0.0 primary, 0.5 secondary, 1.0 accent feature)
      A = selective specular mask (matte leather/fabric -> satin -> glass lens / brass / eyelets)
  - Enforces all 6 Rigid Shell QA Gates via true round-trip GLB re-import:
      1. Watertight manifold topology (0 non-manifold edges/verts, 0 degenerate faces, vol > 0)
      2. Mobile tri budget (<= 3,500 tris per shell)
      3. Clean UV0 (0 OOB, < 0.01 overlap) + non-constant baked COLOR_0 RGBA variation
      4. Bounded socket envelope (zero head/eye occlusion on canonical living rigs)
      5. Crisp EEVEE 2-view turnaround preview PNG (`<slug>_preview.png`, 1024x512)
      6. Valid glTF 2.0 binary < 400 KB + exact SHA-256 digest

Usage:
  /opt/homebrew/bin/blender --background --python-exit-code 1 --python \
      tools/creature-lab/scripts/synthesize_object_shell.py -- \
      --spec <spec.json> --out <dir>
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import struct
import sys
import time
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Dict, Iterator, List, Optional, Sequence, Tuple

import bpy
import bmesh
import numpy as np
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree


# ---------------------------------------------------------------------------
# Frozen QA Thresholds & Socket Envelopes (glTF +Y up, +Z forward)
# ---------------------------------------------------------------------------

MAX_SHELL_TRIS = 3500
MAX_SHELL_BYTES = 400_000
MAX_UV_OVERLAP_RATIO = 0.01

# Safe socket envelopes in glTF coords (+X, +Y up, +Z forward) around socket origin (0,0,0)
SOCKET_ENVELOPES_GLTF: Dict[str, Tuple[Tuple[float, float], Tuple[float, float], Tuple[float, float]]] = {
    # (x_min, x_max), (y_min, y_max), (z_min, z_max)
    "torso": ((-0.25, 0.25), (-0.21, 0.25), (-0.25, 0.17)),
    "chassis": ((-0.25, 0.25), (-0.22, 0.25), (-0.25, 0.25)),
    "crest": ((-0.17, 0.17), (-0.05, 0.23), (-0.17, 0.17)),
}


def clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, float(v)))


# ---------------------------------------------------------------------------
# Watertight Manifold BMesh Sculpting Primitives (Tagged with Accent & Specular)
# ---------------------------------------------------------------------------

class ShellBuilder:
    """Accumulates watertight closed manifold sub-volumes with per-face accent & specular tags."""

    def __init__(self) -> None:
        self.bm = bmesh.new()
        self.accent_layer = self.bm.faces.layers.float.new("accent_zone")
        self.spec_layer = self.bm.faces.layers.float.new("specular_mask")
        self.part_id_layer = self.bm.faces.layers.int.new("part_id")
        self._next_part_id = 1
        self._part_matrix: Optional[Matrix] = None

    @contextmanager
    def part_transform(
        self,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        scale: Tuple[float, float, float] = (1.0, 1.0, 1.0),
        mirror_x: bool = False,
    ) -> Iterator[None]:
        """Apply a hierarchical attachment transform (with safe X-mirroring) to all sub-volumes added inside."""
        mat_s = Matrix.Diagonal((
            clamp(scale[0], 0.12, 2.6),
            clamp(scale[1], 0.12, 2.6),
            clamp(scale[2], 0.12, 2.6),
            1.0,
        ))
        mat_r = Euler(tuple(math.radians(clamp(a, -180.0, 180.0)) for a in rot_deg), "XYZ").to_matrix().to_4x4()
        mat_t = Matrix.Translation(Vector((
            clamp(loc[0], -0.35, 0.35),
            clamp(loc[1], -0.35, 0.35),
            clamp(loc[2], -0.35, 0.35),
        )))
        mat = mat_t @ mat_r @ mat_s
        if mirror_x:
            mat = Matrix.Diagonal((-1.0, 1.0, 1.0, 1.0)) @ mat
        prev = self._part_matrix
        self._part_matrix = mat if prev is None else (prev @ mat)
        try:
            yield
        finally:
            self._part_matrix = prev

    def estimated_tri_count(self) -> int:
        total = 0
        for f in self.bm.faces:
            n = len(f.verts)
            if n >= 3:
                total += n - 2
        return total

    def _tag_faces(self, faces: Sequence[bmesh.types.BMFace], accent: float, specular: float) -> int:
        pid = self._next_part_id
        self._next_part_id += 1
        for f in faces:
            f[self.accent_layer] = clamp(accent, 0.0, 1.0)
            f[self.spec_layer] = clamp(specular, 0.0, 1.0)
            f[self.part_id_layer] = pid
        return pid

    def _transform_verts(
        self,
        verts: Sequence[bmesh.types.BMVert],
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        scale: Tuple[float, float, float] = (1.0, 1.0, 1.0),
    ) -> None:
        mat_s = Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0))
        mat_r = Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix().to_4x4()
        mat_t = Matrix.Translation(Vector(loc))
        mat = mat_t @ mat_r @ mat_s
        for v in verts:
            v.co = mat @ v.co

    def add_beveled_box(
        self,
        size: Tuple[float, float, float],
        *,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        bevel_frac: float = 0.14,
        segments: int = 2,
        accent: float = 0.0,
        specular: float = 0.35,
    ) -> None:
        """Create a closed watertight chamfered/beveled box."""
        tmp = bmesh.new()
        bmesh.ops.create_cube(tmp, size=1.0)
        sx, sy, sz = size
        for v in tmp.verts:
            v.co.x *= sx
            v.co.y *= sy
            v.co.z *= sz
        bev_w = min(sx, sy, sz) * clamp(bevel_frac, 0.03, 0.32)
        if bev_w > 1e-4:
            bmesh.ops.bevel(
                tmp,
                geom=list(tmp.edges),
                offset=bev_w,
                segments=segments,
                profile=0.55,
                affect="EDGES",
                clamp_overlap=True,
            )
        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, loc=loc, rot_deg=rot_deg, accent=accent, specular=specular)

    def add_lathe_solid(
        self,
        profile_rz: Sequence[Tuple[float, float]],
        *,
        n_seg: int = 20,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        scale: Tuple[float, float, float] = (1.0, 1.0, 1.0),
        accent: float = 0.0,
        specular: float = 0.5,
        flute_amp: float = 0.0,
        flute_freq: int = 12,
    ) -> None:
        """Revolve a closed 2D `(radius, z)` profile around local Z into a watertight manifold solid."""
        assert len(profile_rz) >= 2
        tmp = bmesh.new()
        rings: List[List[bmesh.types.BMVert]] = []
        for r, z in profile_rz:
            r_safe = max(0.0015, float(r))
            ring: List[bmesh.types.BMVert] = []
            for k in range(n_seg):
                ang = (2.0 * math.pi * k) / n_seg
                flute = 1.0 + flute_amp * math.cos(flute_freq * ang) if flute_amp > 0.0 else 1.0
                rr = r_safe * flute
                ring.append(tmp.verts.new((rr * math.cos(ang), rr * math.sin(ang), float(z))))
            rings.append(ring)

        for i in range(len(rings) - 1):
            r0, r1 = rings[i], rings[i + 1]
            for k in range(n_seg):
                kn = (k + 1) % n_seg
                tmp.faces.new((r0[k], r0[kn], r1[kn], r1[k]))

        # Clean triangle-fan endcaps at start and end z
        z0 = float(profile_rz[0][1])
        z1 = float(profile_rz[-1][1])
        c0 = tmp.verts.new((0.0, 0.0, z0))
        c1 = tmp.verts.new((0.0, 0.0, z1))
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            tmp.faces.new((rings[0][kn], rings[0][k], c0))
            tmp.faces.new((rings[-1][k], rings[-1][kn], c1))

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, loc=loc, rot_deg=rot_deg, scale=scale, accent=accent, specular=specular)

    def add_loft_solid(
        self,
        stations: Sequence[Tuple[Vector, float, float, float]],
        *,
        axis: str = "Y",
        n_seg: int = 16,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        accent: float = 0.0,
        specular: float = 0.4,
    ) -> None:
        """Loft a series of `(center, rx, rz_or_ry, squircle_p)` cross-sections into a closed solid."""
        tmp = bmesh.new()
        rings: List[List[bmesh.types.BMVert]] = []
        for center, ra, rb, sq in stations:
            ring: List[bmesh.types.BMVert] = []
            p = max(2.0, float(sq))
            for k in range(n_seg):
                ang = (2.0 * math.pi * k) / n_seg
                ca, sa = math.cos(ang), math.sin(ang)
                if p > 2.01:
                    denom = (abs(ca) ** p + abs(sa) ** p) ** (1.0 / p)
                    ca /= denom
                    sa /= denom
                if axis == "Y":
                    pt = center + Vector((ca * ra, 0.0, sa * rb))
                elif axis == "X":
                    pt = center + Vector((0.0, ca * ra, sa * rb))
                else:
                    pt = center + Vector((ca * ra, sa * rb, 0.0))
                ring.append(tmp.verts.new(pt))
            rings.append(ring)

        for i in range(len(rings) - 1):
            r0, r1 = rings[i], rings[i + 1]
            for k in range(n_seg):
                kn = (k + 1) % n_seg
                tmp.faces.new((r0[k], r0[kn], r1[kn], r1[k]))

        c0 = tmp.verts.new(stations[0][0])
        c1 = tmp.verts.new(stations[-1][0])
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            tmp.faces.new((rings[0][kn], rings[0][k], c0))
            tmp.faces.new((rings[-1][k], rings[-1][kn], c1))

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, loc=loc, rot_deg=rot_deg, accent=accent, specular=specular)

    def add_curved_tube(
        self,
        points: Sequence[Vector],
        radii: Sequence[float],
        *,
        n_seg: int = 12,
        closed_loop: bool = False,
        accent: float = 0.0,
        specular: float = 0.6,
    ) -> None:
        """Sweep a watertight manifold tube along a 3D spine curve."""
        pts = [Vector(p) for p in points]
        n_pts = len(pts)
        assert n_pts >= 2
        tmp = bmesh.new()
        rings: List[List[bmesh.types.BMVert]] = []

        prev_n: Optional[Vector] = None
        for i in range(n_pts):
            if closed_loop:
                t = (pts[(i + 1) % n_pts] - pts[(i - 1) % n_pts]).normalized()
            elif i == 0:
                t = (pts[1] - pts[0]).normalized()
            elif i == n_pts - 1:
                t = (pts[-1] - pts[-2]).normalized()
            else:
                t = (pts[i + 1] - pts[i - 1]).normalized()

            if prev_n is None:
                up = Vector((0.0, 0.0, 1.0)) if abs(t.z) < 0.9 else Vector((1.0, 0.0, 0.0))
                n_vec = t.cross(up).normalized()
            else:
                # Parallel transport frame to prevent twisting
                n_vec = (prev_n - t * prev_n.dot(t))
                if n_vec.length < 1e-6:
                    n_vec = t.orthogonal()
                n_vec.normalize()
            b_vec = t.cross(n_vec).normalized()
            prev_n = n_vec

            r = float(radii[min(i, len(radii) - 1)])
            ring = []
            for k in range(n_seg):
                ang = (2.0 * math.pi * k) / n_seg
                pos = pts[i] + (n_vec * math.cos(ang) + b_vec * math.sin(ang)) * r
                ring.append(tmp.verts.new(pos))
            rings.append(ring)

        seg_count = n_pts if closed_loop else n_pts - 1
        for i in range(seg_count):
            r0 = rings[i]
            r1 = rings[(i + 1) % n_pts]
            for k in range(n_seg):
                kn = (k + 1) % n_seg
                tmp.faces.new((r0[k], r0[kn], r1[kn], r1[k]))

        if not closed_loop:
            c0 = tmp.verts.new(pts[0])
            c1 = tmp.verts.new(pts[-1])
            for k in range(n_seg):
                kn = (k + 1) % n_seg
                tmp.faces.new((rings[0][kn], rings[0][k], c0))
                tmp.faces.new((rings[-1][k], rings[-1][kn], c1))

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, accent=accent, specular=specular)

    def add_arched_hood(
        self,
        *,
        width: float,
        radius_outer: float,
        thickness: float,
        arc_span_deg: float = 175.0,
        n_arc: int = 16,
        n_len: int = 4,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        accent: float = 0.0,
        specular: float = 0.9,
    ) -> None:
        """Build a watertight thick curved banker's lamp hood / cowl shell with solid thickness."""
        tmp = bmesh.new()
        r_out = float(radius_outer)
        r_in = max(0.01, r_out - float(thickness))
        half_span = math.radians(arc_span_deg) * 0.5
        xs = [(-width * 0.5) + width * (i / n_len) for i in range(n_len + 1)]

        # Create closed cross-section loop (outer arc -> inner arc reversed) at each X station
        loops: List[List[bmesh.types.BMVert]] = []
        for x in xs:
            # Slight crown taper at outer ends for artisanal silhouette
            end_factor = 1.0 - 0.06 * ((2.0 * x / max(width, 1e-4)) ** 2)
            loop_verts: List[bmesh.types.BMVert] = []
            # Outer arc left -> right
            for j in range(n_arc + 1):
                ang = -half_span + (2.0 * half_span) * (j / n_arc)
                y = math.sin(ang) * r_out * end_factor
                z = math.cos(ang) * r_out * end_factor
                loop_verts.append(tmp.verts.new((x, y, z)))
            # Inner arc right -> left
            for j in range(n_arc, -1, -1):
                ang = -half_span + (2.0 * half_span) * (j / n_arc)
                y = math.sin(ang) * r_in * end_factor
                z = math.cos(ang) * r_in * end_factor
                loop_verts.append(tmp.verts.new((x, y, z)))
            loops.append(loop_verts)

        n_ring = len(loops[0])
        for i in range(len(loops) - 1):
            l0, l1 = loops[i], loops[i + 1]
            for k in range(n_ring):
                kn = (k + 1) % n_ring
                tmp.faces.new((l0[k], l0[kn], l1[kn], l1[k]))

        # Solid quad end-caps connecting outer arc directly to inner arc (watertight!)
        n_o = n_arc + 1
        for end_idx, flip in ((0, True), (-1, False)):
            lv = loops[end_idx]
            for j in range(n_arc):
                o0 = lv[j]
                o1 = lv[j + 1]
                i1 = lv[n_ring - 1 - (j + 1)]
                i0 = lv[n_ring - 1 - j]
                quad = (o1, o0, i0, i1) if flip else (o0, o1, i1, i0)
                tmp.faces.new(quad)

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, loc=loc, rot_deg=rot_deg, accent=accent, specular=specular)

    def add_torus_solid(
        self,
        *,
        major_r: float,
        minor_r: float,
        n_major: int = 18,
        n_minor: int = 8,
        plane: str = "XY",
        oval_a: float = 1.0,
        oval_b: float = 1.0,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        accent: float = 0.48,
        specular: float = 0.7,
    ) -> None:
        """Analytic closed watertight manifold torus / bezel ring (zero parallel-transport twist)."""
        tmp = bmesh.new()
        mr = max(0.006, float(major_r))
        nr = max(0.002, min(mr * 0.65, float(minor_r)))
        rings: List[List[bmesh.types.BMVert]] = []
        for i in range(n_major):
            theta = (2.0 * math.pi * i) / n_major
            ct, st = math.cos(theta), math.sin(theta)
            cx = mr * oval_a * ct
            cy = mr * oval_b * st
            tx = -mr * oval_a * st
            ty = mr * oval_b * ct
            t_len = max(1e-6, math.hypot(tx, ty))
            nx = ty / t_len
            ny = -tx / t_len
            ring: List[bmesh.types.BMVert] = []
            for j in range(n_minor):
                phi = (2.0 * math.pi * j) / n_minor
                cp, sp = math.cos(phi), math.sin(phi)
                px = cx + nx * (nr * cp)
                py = cy + ny * (nr * cp)
                pz = nr * sp
                if plane == "YZ":
                    pt = Vector((pz, px, py))
                elif plane == "XZ":
                    pt = Vector((px, pz, py))
                else:
                    pt = Vector((px, py, pz))
                ring.append(tmp.verts.new(pt))
            rings.append(ring)

        for i in range(n_major):
            r0 = rings[i]
            r1 = rings[(i + 1) % n_major]
            for j in range(n_minor):
                jn = (j + 1) % n_minor
                tmp.faces.new((r0[j], r1[j], r1[jn], r0[jn]))

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, loc=loc, rot_deg=rot_deg, accent=accent, specular=specular)

    def add_tapered_prism(
        self,
        *,
        sections: Sequence[Tuple[float, float, float, float]],
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        accent: float = 0.0,
        specular: float = 0.6,
    ) -> None:
        """Closed watertight tapered rectangular/trapezoidal loft along local X: [(x, half_y, z_bot, z_top), ...]."""
        assert len(sections) >= 2
        tmp = bmesh.new()
        rings: List[List[bmesh.types.BMVert]] = []
        for x, hy, zb, zt in sections:
            hy_s = max(0.002, float(hy))
            zb_f = float(zb)
            zt_f = max(zb_f + 0.003, float(zt))
            ring = [
                tmp.verts.new((float(x), -hy_s, zb_f)),
                tmp.verts.new((float(x), +hy_s, zb_f)),
                tmp.verts.new((float(x), +hy_s, zt_f)),
                tmp.verts.new((float(x), -hy_s, zt_f)),
            ]
            rings.append(ring)

        for i in range(len(rings) - 1):
            r0, r1 = rings[i], rings[i + 1]
            for k in range(4):
                kn = (k + 1) % 4
                tmp.faces.new((r0[k], r0[kn], r1[kn], r1[k]))

        tmp.faces.new((rings[0][3], rings[0][2], rings[0][1], rings[0][0]))
        tmp.faces.new((rings[-1][0], rings[-1][1], rings[-1][2], rings[-1][3]))

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, loc=loc, rot_deg=rot_deg, accent=accent, specular=specular)

    def add_curved_sheet(
        self,
        *,
        width_x: float,
        thickness: float,
        profile_yz: Sequence[Tuple[float, float]],
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        accent: float = 0.48,
        specular: float = 0.25,
    ) -> None:
        """Watertight extruded curved sheet (leaf, blade, toast slice, curved wing) along profile_yz."""
        assert len(profile_yz) >= 2
        tmp = bmesh.new()
        hx = max(0.003, width_x * 0.5)
        ht = max(0.002, thickness * 0.5)

        front_l: List[bmesh.types.BMVert] = []
        front_r: List[bmesh.types.BMVert] = []
        back_l: List[bmesh.types.BMVert] = []
        back_r: List[bmesh.types.BMVert] = []

        n_pts = len(profile_yz)
        for idx, (py, pz) in enumerate(profile_yz):
            if idx == 0:
                dy = profile_yz[1][0] - py
                dz = profile_yz[1][1] - pz
            elif idx == n_pts - 1:
                dy = py - profile_yz[idx - 1][0]
                dz = pz - profile_yz[idx - 1][1]
            else:
                dy = profile_yz[idx + 1][0] - profile_yz[idx - 1][0]
                dz = profile_yz[idx + 1][1] - profile_yz[idx - 1][1]
            tlen = max(1e-6, math.hypot(dy, dz))
            ny = dz / tlen
            nz = -dy / tlen

            front_l.append(tmp.verts.new((-hx, py + ny * ht, pz + nz * ht)))
            front_r.append(tmp.verts.new((+hx, py + ny * ht, pz + nz * ht)))
            back_l.append(tmp.verts.new((-hx, py - ny * ht, pz - nz * ht)))
            back_r.append(tmp.verts.new((+hx, py - ny * ht, pz - nz * ht)))

        for i in range(n_pts - 1):
            tmp.faces.new((front_l[i], front_r[i], front_r[i + 1], front_l[i + 1]))
            tmp.faces.new((back_r[i], back_l[i], back_l[i + 1], back_r[i + 1]))
            tmp.faces.new((back_l[i], front_l[i], front_l[i + 1], back_l[i + 1]))
            tmp.faces.new((front_r[i], back_r[i], back_r[i + 1], front_r[i + 1]))

        tmp.faces.new((back_l[0], back_r[0], front_r[0], front_l[0]))
        tmp.faces.new((front_l[-1], front_r[-1], back_r[-1], back_l[-1]))

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, loc=loc, rot_deg=rot_deg, accent=accent, specular=specular)

    def add_faceted_gem(
        self,
        *,
        rx: float = 0.06,
        ry: float = 0.06,
        rz: float = 0.08,
        n_sides: int = 8,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        accent: float = 0.0,
        specular: float = 0.85,
    ) -> None:
        """Watertight faceted crystal / foliage cluster / gem polyhedron."""
        prof = [
            (rx * 0.25, -rz),
            (rx * 0.85, -rz * 0.45),
            (rx * 1.00, 0.0),
            (rx * 0.82, rz * 0.50),
            (rx * 0.22, rz),
        ]
        sy = max(0.25, ry / max(rx, 1e-4))
        self.add_lathe_solid(
            prof,
            n_seg=max(5, n_sides),
            loc=loc,
            rot_deg=rot_deg,
            scale=(1.0, sy, 1.0),
            accent=accent,
            specular=specular,
        )

    def _merge_tmp(
        self,
        tmp: bmesh.types.BMesh,
        *,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        scale: Tuple[float, float, float] = (1.0, 1.0, 1.0),
        accent: float = 0.0,
        specular: float = 0.4,
    ) -> None:
        self._transform_verts(list(tmp.verts), loc=loc, rot_deg=rot_deg, scale=scale)
        if self._part_matrix is not None:
            # Tiny deterministic sub-millimeter anti-coplanar offset (<= 7e-5 m, strictly non-zero per part)
            # prevents flush-stacked or X-mirrored compositional sub-parts from welding during GLB UV-seam QA.
            pid_idx = self._next_part_id
            eps_v = Vector((
                math.sin(pid_idx * 1.73205) * 4.5e-5,
                math.cos(pid_idx * 2.23607) * 4.5e-5,
                math.sin(pid_idx * 3.14159 + 0.7) * 4.5e-5,
            ))
            for v in tmp.verts:
                v.co = (self._part_matrix @ v.co) + eps_v
            if self._part_matrix.determinant() < 0.0:
                bmesh.ops.reverse_faces(tmp, faces=list(tmp.faces))
        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        v_map: Dict[bmesh.types.BMVert, bmesh.types.BMVert] = {}
        for v in tmp.verts:
            v_map[v] = self.bm.verts.new(v.co)
        new_faces: List[bmesh.types.BMFace] = []
        for f in tmp.faces:
            nf = self.bm.faces.new([v_map[v] for v in f.verts])
            new_faces.append(nf)
        self._tag_faces(new_faces, accent=accent, specular=specular)
        tmp.free()

    def finalize_to_mesh_object(
        self,
        *,
        name: str,
        socket_slot: str,
        width_scale: float = 1.0,
        height_scale: float = 1.0,
        depth_scale: float = 1.0,
        orient_front_forward: bool = False,
    ) -> bpy.types.Object:
        """Apply parametric scales, clamp into safe socket envelope, unwrap UV0 & bake COLOR_0."""
        # In object_chassis mode, rotate Blender +Y showcase details 180 deg around Z -> -Y
        # so glTF export (+Y up, +Z forward) faces the object's front hero details directly toward +Z!
        if orient_front_forward:
            for v in self.bm.verts:
                v.co.x = -v.co.x
                v.co.y = -v.co.y

        # 1. Apply parametric proportion scales (Blender: X=width, Y=depth, Z=height)
        for v in self.bm.verts:
            v.co.x *= clamp(width_scale, 0.72, 1.35)
            v.co.y *= clamp(depth_scale, 0.72, 1.35)
            v.co.z *= clamp(height_scale, 0.72, 1.35)

        # 2. Fit strictly inside safe socket envelope (Gate 4 guarantee!)
        self._fit_to_socket_envelope(socket_slot)

        # Ensure clean triangulation & normals
        bmesh.ops.triangulate(self.bm, faces=list(self.bm.faces))
        bmesh.ops.recalc_face_normals(self.bm, faces=list(self.bm.faces))
        self.bm.normal_update()

        # Extract per-face accent & specular BEFORE converting to bpy.types.Mesh
        self.bm.faces.ensure_lookup_table()
        face_accent = np.array([f[self.accent_layer] for f in self.bm.faces], dtype=np.float32)
        face_spec = np.array([f[self.spec_layer] for f in self.bm.faces], dtype=np.float32)

        # Compute discrete per-vertex curvature (R) and BVH hemisphere AO (G)
        vert_curv, vert_ao = self._compute_curvature_and_ao()

        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)
        self.bm.free()

        for p in mesh.polygons:
            p.use_smooth = True

        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)

        # 3. Clean UV0 unwrap (zero OOB, <0.01 overlap guaranteed!)
        self._unwrap_clean_uv0(obj)

        # 4. Bake 4-channel COLOR_0 RGBA (CORNER FLOAT_COLOR)
        col_attr = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
        mesh.color_attributes.active_color = col_attr
        mesh.color_attributes.render_color_index = 0

        n_loops = len(mesh.loops)
        rgba = np.zeros((n_loops, 4), dtype=np.float32)
        loop_vids = np.empty(n_loops, dtype=np.int32)
        mesh.loops.foreach_get("vertex_index", loop_vids)

        rgba[:, 0] = vert_curv[loop_vids]
        rgba[:, 1] = vert_ao[loop_vids]

        # Assign per-face accent (B) and selective specular (A) cleanly onto face corners
        for poly_idx, poly in enumerate(mesh.polygons):
            acc_v = float(face_accent[poly_idx])
            spc_v = float(face_spec[poly_idx])
            for li in poly.loop_indices:
                rgba[li, 2] = acc_v
                rgba[li, 3] = spc_v

        col_attr.data.foreach_set("color", rgba.ravel())
        return obj

    def _fit_to_socket_envelope(self, socket_slot: str) -> None:
        (gx_min, gx_max), (gy_min, gy_max), (gz_min, gz_max) = SOCKET_ENVELOPES_GLTF[socket_slot]
        # Convert glTF envelope -> Blender envelope (bx=gx, by=-gz, bz=gy) with 6% safety margin
        margin = 0.06
        bx_min, bx_max = gx_min * (1.0 - margin), gx_max * (1.0 - margin)
        bz_min, bz_max = gy_min * (1.0 - margin), gy_max * (1.0 - margin)
        by_min, by_max = -gz_max * (1.0 - margin), -gz_min * (1.0 - margin)

        xs = [v.co.x for v in self.bm.verts]
        ys = [v.co.y for v in self.bm.verts]
        zs = [v.co.z for v in self.bm.verts]
        cur_cx = 0.5 * (min(xs) + max(xs))
        cur_cy = 0.5 * (min(ys) + max(ys))
        cur_cz = 0.5 * (min(zs) + max(zs))
        cur_sx = max(1e-5, max(xs) - min(xs))
        cur_sy = max(1e-5, max(ys) - min(ys))
        cur_sz = max(1e-5, max(zs) - min(zs))

        env_sx = bx_max - bx_min
        env_sy = by_max - by_min
        env_sz = bz_max - bz_min

        # Uniform scale down ONLY if exceeding envelope (or scale up if too tiny < 0.10m)
        fit_scale = min(env_sx / cur_sx, env_sy / cur_sy, env_sz / cur_sz)
        if fit_scale < 1.0:
            s = fit_scale
        elif max(cur_sx, cur_sy, cur_sz) < 0.14:
            s = min(fit_scale, 0.22 / max(cur_sx, cur_sy, cur_sz))
        else:
            s = 1.0

        # Target center anchored cleanly in envelope (crest rests slightly above z=0; chassis centered at origin)
        tgt_cx = 0.0
        if socket_slot == "chassis":
            tgt_cy = 0.0
            tgt_cz = 0.0
        elif socket_slot == "torso":
            tgt_cy = 0.5 * (by_min + by_max)
            tgt_cz = 0.5 * (bz_min + bz_max)
        else:
            tgt_cy = 0.0
            tgt_cz = bz_min + 0.5 * cur_sz * s + 0.01
        # Clamp target center so scaled extents sit strictly inside [min, max]
        tgt_cz = clamp(tgt_cz, bz_min + 0.5 * cur_sz * s, bz_max - 0.5 * cur_sz * s)
        tgt_cy = clamp(tgt_cy, by_min + 0.5 * cur_sy * s, by_max - 0.5 * cur_sy * s)

        for v in self.bm.verts:
            v.co.x = (v.co.x - cur_cx) * s + tgt_cx
            v.co.y = (v.co.y - cur_cy) * s + tgt_cy
            v.co.z = (v.co.z - cur_cz) * s + tgt_cz

    def _compute_curvature_and_ao(self) -> Tuple[np.ndarray, np.ndarray]:
        self.bm.verts.ensure_lookup_table()
        n_verts = len(self.bm.verts)
        curv = np.zeros(n_verts, dtype=np.float32)

        # Discrete mean edge-angle curvature (high on bevels & sculpted ridges)
        for i, v in enumerate(self.bm.verts):
            angles = []
            for e in v.link_edges:
                if len(e.link_faces) == 2:
                    ang = e.calc_face_angle(0.0)
                    angles.append(ang)
            if angles:
                mean_ang = sum(angles) / len(angles)
                curv[i] = clamp(0.14 + (mean_ang / (math.pi * 0.55)) * 0.82, 0.08, 0.98)
            else:
                curv[i] = 0.45

        # Normalize curvature spread nicely across [0.12, 0.94] so bevels read crisply
        c_min, c_max = float(curv.min()), float(curv.max())
        if c_max - c_min > 1e-4:
            curv = 0.12 + 0.82 * ((curv - c_min) / (c_max - c_min))

        # BVH hemisphere ambient occlusion (24 deterministic Fibonacci hemisphere directions)
        bvh = BVHTree.FromBMesh(self.bm)
        n_rays = 24
        golden = math.pi * (3.0 - math.sqrt(5.0))
        hemi_dirs: List[Vector] = []
        for k in range(n_rays):
            z = (k + 0.5) / n_rays
            r = math.sqrt(max(0.0, 1.0 - z * z))
            theta = golden * k
            hemi_dirs.append(Vector((r * math.cos(theta), r * math.sin(theta), z)))

        ao = np.ones(n_verts, dtype=np.float32)
        ray_dist = 0.14
        for i, v in enumerate(self.bm.verts):
            nrm = v.normal.normalized()
            if nrm.length < 1e-5:
                continue
            ref = Vector((0.0, 0.0, 1.0)) if abs(nrm.z) < 0.9 else Vector((1.0, 0.0, 0.0))
            tx = nrm.cross(ref).normalized()
            ty = nrm.cross(tx).normalized()
            origin = v.co + nrm * 0.0025
            hits = 0
            for d in hemi_dirs:
                world_d = (tx * d.x + ty * d.y + nrm * d.z).normalized()
                hit_loc, _hn, _hi, hit_dist = bvh.ray_cast(origin, world_d, ray_dist)
                if hit_loc is not None and hit_dist is not None and hit_dist > 0.001:
                    hits += 1
            occ = hits / float(n_rays)
            ao[i] = clamp(1.0 - occ * 0.72, 0.24, 1.0)

        return curv, ao

    def _unwrap_clean_uv0(self, obj: bpy.types.Object) -> None:
        mesh = obj.data
        if not mesh.uv_layers:
            mesh.uv_layers.new(name="UVMap")
        mesh.uv_layers.active_index = 0

        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        # Smart UV Project guarantees zero self-overlapping islands on complex beveled/lathed rigid shells
        bpy.ops.uv.smart_project(
            angle_limit=math.radians(52.0),
            island_margin=0.022,
            area_weight=0.0,
            correct_aspect=True,
            scale_to_bounds=True,
        )
        bpy.ops.object.mode_set(mode="OBJECT")

        uv_data = mesh.uv_layers.active.data
        coords = np.empty(len(uv_data) * 2, dtype=np.float32)
        uv_data.foreach_get("uv", coords)
        coords = np.clip(coords, 0.004, 0.996)
        uv_data.foreach_set("uv", coords)


# ---------------------------------------------------------------------------
# Hero Object-DNA Motif Sculptors (Unmistakable Silhouettes + Beveled Craft)
# ---------------------------------------------------------------------------

def build_camera_rangefinder(bevel_ratio: float) -> Tuple[ShellBuilder, ShellBuilder]:
    """Vintage 35mm Rangefinder Film Camera: twin-deck housing, stepped glass lens, dials & viewfinder crest."""
    torso = ShellBuilder()
    # 1. Leatherette main rangefinder body (matte low specular)
    torso.add_beveled_box(
        (0.32, 0.145, 0.195),
        loc=(0.0, 0.02, 0.0),
        bevel_frac=clamp(bevel_ratio, 0.10, 0.22),
        segments=2,
        accent=0.0,
        specular=0.14,
    )
    # 2. Brushed satin-chrome upper deck plate & baseplate flange (secondary trim, bright specular)
    torso.add_beveled_box(
        (0.328, 0.152, 0.048),
        loc=(0.0, 0.02, 0.098),
        bevel_frac=0.18,
        segments=2,
        accent=0.48,
        specular=0.86,
    )
    torso.add_beveled_box(
        (0.324, 0.148, 0.026),
        loc=(0.0, 0.02, -0.098),
        bevel_frac=0.16,
        segments=2,
        accent=0.48,
        specular=0.82,
    )
    # 3. Sculpted stepped telephoto/rangefinder lens barrel projecting rearward (+Y in Blender = back of shell)
    lens_profile = [
        (0.088, 0.0),
        (0.088, 0.022),
        (0.078, 0.026),
        (0.078, 0.058),
        (0.071, 0.064),
        (0.074, 0.096),
        (0.068, 0.108),
        (0.058, 0.114),
    ]
    torso.add_lathe_solid(
        lens_profile,
        n_seg=22,
        loc=(0.0, 0.088, -0.005),
        rot_deg=(-90.0, 0.0, 0.0),
        accent=0.48,
        specular=0.78,
        flute_amp=0.022,
        flute_freq=18,
    )
    # 4. Recessed cyan-coated convex optical glass element (accent=1.0, max glass specular=1.0!)
    glass_profile = [
        (0.056, 0.0),
        (0.055, 0.012),
        (0.042, 0.020),
        (0.020, 0.024),
    ]
    torso.add_lathe_solid(
        glass_profile,
        n_seg=18,
        loc=(0.0, 0.194, -0.005),
        rot_deg=(-90.0, 0.0, 0.0),
        accent=1.0,
        specular=1.0,
    )
    # 5. Chrome knurled shutter speed dial (right) & film rewind knob + crank (left)
    dial_profile = [(0.028, 0.0), (0.030, 0.016), (0.028, 0.030), (0.022, 0.034)]
    torso.add_lathe_solid(
        dial_profile, n_seg=16, loc=(0.098, 0.020, 0.120),
        accent=0.48, specular=0.92, flute_amp=0.04, flute_freq=14,
    )
    torso.add_lathe_solid(
        [(0.032, 0.0), (0.032, 0.022), (0.026, 0.028)], n_seg=16,
        loc=(-0.105, 0.020, 0.120), accent=0.48, specular=0.90, flute_amp=0.03, flute_freq=12,
    )
    # Shutter release button & side strap lugs
    torso.add_lathe_solid(
        [(0.012, 0.0), (0.012, 0.016), (0.009, 0.020)], n_seg=12,
        loc=(0.132, 0.038, 0.122), accent=1.0, specular=0.98,
    )
    for sx in (-1.0, 1.0):
        torso.add_beveled_box(
            (0.022, 0.024, 0.036), loc=(sx * 0.168, 0.02, 0.068),
            bevel_frac=0.22, accent=0.48, specular=0.88,
        )

    # Head Crest: Iconic Pentaprism / Hot-Shoe Optical Viewfinder + Pop-Up Flash Crown
    crest = ShellBuilder()
    # Stepped pentaprism prism house
    crest_stations = [
        (Vector((0.0, 0.0, 0.0)), 0.088, 0.072, 3.2),
        (Vector((0.0, 0.004, 0.046)), 0.074, 0.064, 3.0),
        (Vector((0.0, 0.008, 0.088)), 0.042, 0.052, 2.6),
        (Vector((0.0, 0.010, 0.106)), 0.018, 0.034, 2.2),
    ]
    crest.add_loft_solid(crest_stations, axis="Z", n_seg=14, accent=0.48, specular=0.86)
    # Recessed frosted rangefinder optical glass window facing forward (-Y)
    crest.add_beveled_box(
        (0.068, 0.024, 0.036), loc=(0.0, -0.064, 0.042),
        bevel_frac=0.18, accent=1.0, specular=1.0,
    )
    # Hot-shoe mount rail + twin machined chrome flash wings
    crest.add_beveled_box(
        (0.054, 0.048, 0.014), loc=(0.0, 0.006, 0.112),
        bevel_frac=0.20, accent=0.0, specular=0.65,
    )
    for sx in (-1.0, 1.0):
        crest.add_beveled_box(
            (0.024, 0.042, 0.024), loc=(sx * 0.084, 0.0, 0.024),
            bevel_frac=0.20, accent=1.0, specular=0.95,
        )
    return torso, crest


def build_sneaker_runner(bevel_ratio: float) -> Tuple[ShellBuilder, ShellBuilder]:
    """Running Sneaker: sculpted wavy foam midsole, aerodynamic upper saddle, heel counter, lace eyelets & tongue crest."""
    torso = ShellBuilder()
    # 1. Sculpted rocker foam midsole (high-contrast white/accent wave profile along Y)
    midsole_stations = [
        (Vector((0.0, -0.175, -0.048)), 0.062, 0.020, 2.6),  # rocker toe tip
        (Vector((0.0, -0.110, -0.064)), 0.094, 0.028, 3.0),  # forefoot flex
        (Vector((0.0, -0.015, -0.068)), 0.088, 0.034, 3.0),  # midfoot arch
        (Vector((0.0, 0.088, -0.062)), 0.098, 0.044, 3.2),   # cushioned heel wedge
        (Vector((0.0, 0.165, -0.052)), 0.082, 0.042, 2.8),   # beveled rear flare
    ]
    torso.add_loft_solid(midsole_stations, axis="Y", n_seg=14, accent=0.48, specular=0.28)

    # 2. Aerodynamic knit-mesh upper carapace shell
    upper_stations = [
        (Vector((0.0, -0.165, -0.026)), 0.056, 0.024, 2.4),  # sculpted toebox
        (Vector((0.0, -0.095, -0.012)), 0.086, 0.044, 2.5),  # vamp
        (Vector((0.0, -0.005, 0.016)), 0.084, 0.066, 2.4),   # midfoot saddle
        (Vector((0.0, 0.085, 0.022)), 0.086, 0.072, 2.6),    # quarter collar
        (Vector((0.0, 0.148, 0.008)), 0.074, 0.054, 2.6),    # curved heel cup
    ]
    torso.add_loft_solid(upper_stations, axis="Y", n_seg=14, accent=0.0, specular=0.14)

    # 3. Wrap-around rigid heel counter stabilizer & pull-tab loop (accent=1.0)
    torso.add_arched_hood(
        width=0.074, radius_outer=0.088, thickness=0.018, arc_span_deg=155.0,
        n_arc=12, n_len=2, loc=(0.0, 0.125, -0.012), rot_deg=(0.0, 90.0, 90.0),
        accent=1.0, specular=0.68,
    )
    # 4. Dynamic swept side speed-stripes on both flanks (accent=1.0)
    for sx in (-1.0, 1.0):
        stripe_pts = [
            Vector((sx * 0.086, -0.095, -0.022)),
            Vector((sx * 0.092, -0.025, 0.004)),
            Vector((sx * 0.090, 0.058, 0.032)),
            Vector((sx * 0.082, 0.120, 0.048)),
        ]
        torso.add_curved_tube(stripe_pts, [0.010, 0.014, 0.013, 0.009], n_seg=8, accent=1.0, specular=0.58)

    # 5. Four pairs of chamfered metallic lace eyelets + crossed lace bars on dorsal vamp
    for i in range(4):
        y_pos = -0.078 + i * 0.034
        z_pos = 0.034 + i * 0.015
        for sx in (-1.0, 1.0):
            torso.add_lathe_solid(
                [(0.010, 0.0), (0.010, 0.008), (0.006, 0.010)],
                n_seg=10, loc=(sx * 0.042, y_pos, z_pos),
                accent=1.0, specular=0.98,
            )
        # Sculpted lace bar bridging eyelets
        torso.add_curved_tube(
            [
                Vector((-0.040, y_pos, z_pos + 0.006)),
                Vector((0.0, y_pos + 0.004, z_pos + 0.014)),
                Vector((0.040, y_pos, z_pos + 0.006)),
            ],
            [0.007, 0.008, 0.007],
            n_seg=8,
            accent=0.48,
            specular=0.22,
        )

    # Head Crest: Swept Padded Sneaker Tongue & Collar Fin + Crossed Lace Loops with Metallic Aglets
    crest = ShellBuilder()
    tongue_stations = [
        (Vector((0.0, -0.020, 0.0)), 0.056, 0.022, 2.4),
        (Vector((0.0, -0.004, 0.048)), 0.062, 0.026, 2.6),
        (Vector((0.0, 0.022, 0.098)), 0.054, 0.022, 2.6),
        (Vector((0.0, 0.048, 0.132)), 0.036, 0.014, 2.2),
    ]
    crest.add_loft_solid(tongue_stations, axis="Z", n_seg=12, accent=0.0, specular=0.16)
    # Raised woven tongue emblem badge
    crest.add_beveled_box(
        (0.054, 0.018, 0.034), loc=(0.0, -0.014, 0.088), rot_deg=(-22.0, 0.0, 0.0),
        bevel_frac=0.22, accent=1.0, specular=0.55,
    )
    # Twin sculpted shoelace bow-loops (distinct left/right anchor points) + center knot + metallic aglets
    crest.add_beveled_box(
        (0.024, 0.022, 0.020), loc=(0.0, -0.020, 0.034),
        bevel_frac=0.28, accent=0.48, specular=0.22,
    )
    for sx in (-1.0, 1.0):
        bow_pts = [
            Vector((sx * 0.009, -0.018, 0.034)),
            Vector((sx * 0.052, -0.028, 0.066)),
            Vector((sx * 0.068, 0.014, 0.056)),
            Vector((sx * 0.022, 0.004, 0.026)),
        ]
        crest.add_curved_tube(bow_pts, [0.009, 0.011, 0.010, 0.008], n_seg=8, accent=0.48, specular=0.25)
        crest.add_lathe_solid(
            [(0.008, 0.0), (0.008, 0.026), (0.005, 0.032)],
            n_seg=10, loc=(sx * 0.066, 0.014, 0.044), rot_deg=(18.0, sx * 24.0, 0.0),
            accent=1.0, specular=0.98,
        )
    return torso, crest


def build_desk_lamp_dome(bevel_ratio: float) -> Tuple[ShellBuilder, ShellBuilder]:
    """Brass Banker's / Architect Desk Lamp: curved parabolic shade hood, brass endcaps, articulated twin-arm bracket & rotary finial crest."""
    torso = ShellBuilder()
    # 1. Iconic curved banker's / architect parabolic lamp hood carapace (lacquered enamel satin)
    torso.add_arched_hood(
        width=0.29, radius_outer=0.118, thickness=0.018, arc_span_deg=178.0,
        n_arc=16, n_len=4, loc=(0.0, 0.032, 0.048), rot_deg=(18.0, 0.0, 0.0),
        accent=0.48, specular=0.58,
    )
    # 2. Glowing warm frosted glass underside diffuser cylinder tucked cleanly under hood
    torso.add_lathe_solid(
        [(0.042, -0.115), (0.048, -0.085), (0.048, 0.085), (0.042, 0.115)],
        n_seg=14, loc=(0.0, 0.035, 0.036), rot_deg=(0.0, 90.0, 0.0),
        accent=1.0, specular=0.98,
    )
    # 3. Machined brass end-cap knuckles & decorative vent crown ridge
    for sx in (-1.0, 1.0):
        torso.add_lathe_solid(
            [(0.034, 0.0), (0.036, 0.018), (0.022, 0.026)],
            n_seg=14, loc=(sx * 0.146, 0.035, 0.048), rot_deg=(0.0, sx * 90.0, 0.0),
            accent=0.0, specular=0.96, flute_amp=0.04, flute_freq=12,
        )
    torso.add_beveled_box(
        (0.18, 0.044, 0.024), loc=(0.0, 0.012, 0.162), rot_deg=(18.0, 0.0, 0.0),
        bevel_frac=0.22, accent=0.0, specular=0.92,
    )
    # 4. Articulated twin-arm brass architect gooseneck / parallelogram bracket hugging the socket
    for sx in (-1.0, 1.0):
        arm_pts = [
            Vector((sx * 0.115, 0.035, 0.042)),
            Vector((sx * 0.095, 0.110, -0.012)),
            Vector((sx * 0.056, 0.072, -0.095)),
            Vector((sx * 0.038, 0.005, -0.125)),
        ]
        torso.add_curved_tube(arm_pts, [0.013, 0.014, 0.014, 0.015], n_seg=10, accent=0.0, specular=0.95)
    # 5. Weighted stepped antique brass pedestal base + matte felt under-pad (tactile material contrast)
    ped_profile = [
        (0.095, -0.140),
        (0.092, -0.126),
        (0.076, -0.118),
        (0.068, -0.105),
        (0.048, -0.098),
    ]
    torso.add_lathe_solid(ped_profile, n_seg=18, loc=(0.0, 0.012, 0.0), accent=0.0, specular=0.92)
    torso.add_lathe_solid(
        [(0.097, -0.154), (0.097, -0.141)], n_seg=18, loc=(0.0, 0.012, 0.0),
        accent=0.48, specular=0.18,
    )

    # Head Crest: Miniature Brass Canopy Visor + Knurled Rotary Switch Finial + Pull-Chain Acorn
    crest = ShellBuilder()
    crest.add_arched_hood(
        width=0.145, radius_outer=0.064, thickness=0.012, arc_span_deg=160.0,
        n_arc=12, n_len=2, loc=(0.0, 0.008, 0.048), rot_deg=(-14.0, 0.0, 0.0),
        accent=0.48, specular=0.32,
    )
    # Knurled brass rotary dimmer switch spire on top
    finial_profile = [
        (0.024, 0.0),
        (0.026, 0.016),
        (0.016, 0.024),
        (0.028, 0.042),
        (0.028, 0.062),
        (0.014, 0.076),
    ]
    crest.add_lathe_solid(
        finial_profile, n_seg=14, loc=(0.0, 0.005, 0.096),
        accent=0.0, specular=0.98, flute_amp=0.05, flute_freq=14,
    )
    # Curved pull-chain & gleaming acorn tip
    crest.add_curved_tube(
        [
            Vector((0.048, 0.010, 0.062)),
            Vector((0.068, 0.032, 0.042)),
            Vector((0.064, 0.044, 0.014)),
        ],
        [0.006, 0.006, 0.009],
        n_seg=8,
        accent=1.0,
        specular=0.98,
    )
    return torso, crest


def build_generic_motif(motif: str, bevel_ratio: float) -> Tuple[ShellBuilder, ShellBuilder]:
    """Tailored watertight sculpted builders for additional everyday object motifs."""
    torso = ShellBuilder()
    crest = ShellBuilder()

    if motif == "headphone_cans":
        # Twin beveled over-ear acoustic cans + sculpted arch headband
        for sx in (-1.0, 1.0):
            torso.add_lathe_solid(
                [(0.078, 0.0), (0.088, 0.022), (0.082, 0.052), (0.062, 0.066)],
                n_seg=18, loc=(sx * 0.095, 0.02, 0.0), rot_deg=(0.0, sx * 90.0, 0.0),
                accent=0.0, specular=0.72,
            )
            torso.add_lathe_solid(
                [(0.052, 0.0), (0.054, 0.012), (0.044, 0.018)],
                n_seg=16, loc=(sx * 0.160, 0.02, 0.0), rot_deg=(0.0, sx * 90.0, 0.0),
                accent=1.0, specular=0.96,
            )
        arch_pts = [
            Vector((-0.115, 0.02, 0.04)),
            Vector((-0.095, 0.02, 0.135)),
            Vector((0.0, 0.02, 0.168)),
            Vector((0.095, 0.02, 0.135)),
            Vector((0.115, 0.02, 0.04)),
        ]
        torso.add_curved_tube(arch_pts, [0.018, 0.022, 0.026, 0.022, 0.018], n_seg=10, accent=0.48, specular=0.45)
        crest.add_curved_tube(
            [Vector((-0.075, 0.0, 0.01)), Vector((-0.055, 0.0, 0.085)), Vector((0.0, 0.0, 0.11)),
             Vector((0.055, 0.0, 0.085)), Vector((0.075, 0.0, 0.01))],
            [0.014, 0.018, 0.022, 0.018, 0.014], n_seg=10, accent=0.48, specular=0.82,
        )
        crest.add_beveled_box((0.06, 0.024, 0.024), loc=(0.0, 0.0, 0.118), accent=1.0, specular=0.96)
        return torso, crest

    if motif == "musical_instrument":
        # Hourglass acoustic soundbox carapace + soundhole rosette + bridge
        sb_stations = [
            (Vector((0.0, 0.02, -0.15)), 0.095, 0.052, 2.4),
            (Vector((0.0, 0.02, -0.075)), 0.132, 0.062, 2.5),
            (Vector((0.0, 0.02, 0.008)), 0.088, 0.058, 2.3),
            (Vector((0.0, 0.02, 0.088)), 0.112, 0.058, 2.4),
            (Vector((0.0, 0.02, 0.155)), 0.072, 0.046, 2.2),
        ]
        torso.add_loft_solid(sb_stations, axis="Z", n_seg=16, accent=0.0, specular=0.42)
        torso.add_lathe_solid(
            [(0.048, 0.0), (0.048, 0.012), (0.038, 0.016)],
            n_seg=18, loc=(0.0, 0.076, 0.036), rot_deg=(-90.0, 0.0, 0.0),
            accent=1.0, specular=0.86,
        )
        torso.add_beveled_box((0.098, 0.022, 0.024), loc=(0.0, 0.082, -0.065), accent=0.48, specular=0.65)
        # Headstock + brass tuning pegs crest
        crest.add_beveled_box((0.062, 0.026, 0.115), loc=(0.0, 0.01, 0.062), rot_deg=(-12.0, 0.0, 0.0), accent=0.0, specular=0.45)
        for sx in (-1.0, 1.0):
            for zi in (0.038, 0.072, 0.104):
                crest.add_lathe_solid(
                    [(0.008, 0.0), (0.010, 0.022), (0.012, 0.028)],
                    n_seg=10, loc=(sx * 0.032, 0.008, zi), rot_deg=(0.0, sx * 90.0, 0.0),
                    accent=1.0, specular=0.96,
                )
        return torso, crest

    if motif == "wheeled_deck":
        # Curved skateboard kicktail deck + forged trucks + 4 urethane wheels
        deck_pts = [
            Vector((0.0, -0.175, 0.038)),
            Vector((0.0, -0.105, 0.005)),
            Vector((0.0, 0.0, 0.0)),
            Vector((0.0, 0.105, 0.005)),
            Vector((0.0, 0.175, 0.042)),
        ]
        deck_stations = [
            (deck_pts[0], 0.074, 0.012, 2.8),
            (deck_pts[1], 0.098, 0.014, 3.4),
            (deck_pts[2], 0.102, 0.014, 3.6),
            (deck_pts[3], 0.098, 0.014, 3.4),
            (deck_pts[4], 0.074, 0.012, 2.8),
        ]
        torso.add_loft_solid(deck_stations, axis="Y", n_seg=14, accent=0.0, specular=0.22)
        for sy in (-0.095, 0.095):
            torso.add_beveled_box((0.145, 0.026, 0.032), loc=(0.0, sy, -0.022), accent=0.48, specular=0.92)
            for sx in (-1.0, 1.0):
                torso.add_lathe_solid(
                    [(0.028, -0.018), (0.030, -0.012), (0.030, 0.012), (0.028, 0.018)],
                    n_seg=14, loc=(sx * 0.082, sy, -0.034), rot_deg=(0.0, 90.0, 0.0),
                    accent=1.0, specular=0.72,
                )
        crest.add_beveled_box((0.088, 0.082, 0.022), loc=(0.0, 0.01, 0.042), rot_deg=(-26.0, 0.0, 0.0), accent=0.0, specular=0.25)
        for sx in (-1.0, 1.0):
            crest.add_lathe_solid(
                [(0.012, 0.0), (0.012, 0.016), (0.008, 0.020)],
                n_seg=10, loc=(sx * 0.028, -0.006, 0.056), accent=1.0, specular=0.96,
            )
        return torso, crest

    # Hardcover tome, umbrella canopy, vessel flask, or versatile sculpted armored carapace
    if motif == "hardcover_tome":
        torso.add_beveled_box((0.24, 0.085, 0.28), loc=(0.0, 0.02, 0.0), bevel_frac=0.14, accent=0.0, specular=0.28)
        torso.add_beveled_box((0.21, 0.068, 0.255), loc=(0.014, 0.02, 0.0), bevel_frac=0.08, accent=0.48, specular=0.16)
        for zi in (-0.09, 0.0, 0.09):
            torso.add_beveled_box((0.036, 0.096, 0.020), loc=(-0.115, 0.02, zi), bevel_frac=0.22, accent=1.0, specular=0.92)
        crest.add_beveled_box((0.095, 0.032, 0.085), loc=(0.0, 0.0, 0.048), rot_deg=(-12.0, 0.0, 0.0), accent=1.0, specular=0.78)
        crest.add_beveled_box((0.056, 0.044, 0.038), loc=(0.0, 0.0, 0.018), accent=0.48, specular=0.88)
        return torso, crest

    if motif == "umbrella_canopy":
        canopy_prof = [
            (0.165, -0.02), (0.150, 0.025), (0.115, 0.070), (0.065, 0.105), (0.018, 0.125),
        ]
        torso.add_lathe_solid(canopy_prof, n_seg=16, loc=(0.0, 0.02, 0.0), accent=0.0, specular=0.42, flute_amp=0.06, flute_freq=8)
        torso.add_lathe_solid([(0.014, -0.12), (0.012, 0.155), (0.006, 0.175)], n_seg=10, loc=(0.0, 0.02, 0.0), accent=1.0, specular=0.96)
        crest.add_lathe_solid([(0.068, 0.0), (0.042, 0.048), (0.014, 0.110), (0.008, 0.135)], n_seg=14, accent=1.0, specular=0.94, flute_amp=0.05, flute_freq=8)
        return torso, crest

    # Versatile sculpted chamfered object carapace + crest
    stations = [
        (Vector((0.0, 0.02, -0.13)), 0.11, 0.07, 2.8),
        (Vector((0.0, 0.02, -0.04)), 0.15, 0.09, 3.0),
        (Vector((0.0, 0.02, 0.06)), 0.135, 0.085, 2.8),
        (Vector((0.0, 0.02, 0.13)), 0.085, 0.058, 2.4),
    ]
    torso.add_loft_solid(stations, axis="Z", n_seg=16, accent=0.0, specular=0.35)
    torso.add_beveled_box((0.18, 0.052, 0.12), loc=(0.0, 0.082, 0.01), bevel_frac=clamp(bevel_ratio, 0.10, 0.25), accent=0.48, specular=0.78)
    torso.add_lathe_solid([(0.046, 0.0), (0.046, 0.022), (0.032, 0.032)], n_seg=16, loc=(0.0, 0.104, 0.01), rot_deg=(-90.0, 0.0, 0.0), accent=1.0, specular=0.96)
    crest.add_beveled_box((0.082, 0.064, 0.056), loc=(0.0, 0.0, 0.036), bevel_frac=0.22, accent=0.48, specular=0.76)
    crest.add_lathe_solid([(0.026, 0.0), (0.018, 0.052), (0.008, 0.072)], n_seg=12, loc=(0.0, 0.0, 0.062), accent=1.0, specular=0.96)
    return torso, crest


# ---------------------------------------------------------------------------
# Infinite Compositional 3D Part-Graph Grammar (40 Watertight Sub-Parts)
# ---------------------------------------------------------------------------

ZONE_TO_ACCENT: Dict[str, float] = {
    "primary": 0.0,
    "secondary": 0.48,
    "accent": 1.0,
}


def _seg(base: int, lod_level: int, min_seg: int = 6) -> int:
    if lod_level <= 0:
        return max(min_seg, base)
    if lod_level == 1:
        return max(min_seg, int(round(base * 0.72)))
    return max(min_seg, int(round(base * 0.52)))


def _bev_seg(base: int, lod_level: int) -> int:
    if lod_level <= 0:
        return max(1, base)
    return 1


def _part_rounded_housing(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    b.add_beveled_box((0.24, 0.14, 0.17), bevel_frac=0.18, segments=_bev_seg(2, lod), accent=acc, specular=spc)


def _part_retro_dome_housing(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Classic Art Deco / mid-century toaster & jukebox crowned rounded-shoulder loft
    n = _seg(16, lod, 10)
    stations = [
        (Vector((0.0, 0.0, -0.095)), 0.132, 0.078, 3.6),
        (Vector((0.0, 0.0, -0.055)), 0.138, 0.082, 3.8),
        (Vector((0.0, 0.0, +0.025)), 0.132, 0.078, 3.4),
        (Vector((0.0, 0.0, +0.072)), 0.114, 0.068, 2.8),
        (Vector((0.0, 0.0, +0.096)), 0.082, 0.048, 2.4),
    ]
    b.add_loft_solid(stations, axis="Z", n_seg=n, accent=acc, specular=spc)


def _part_hourglass_soundbox(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Pinched acoustic figure-8 body (violin / ukulele / cello / guitar)
    n = _seg(16, lod, 10)
    stations = [
        (Vector((0.0, 0.0, -0.135)), 0.082, 0.036, 2.5),
        (Vector((0.0, 0.0, -0.072)), 0.122, 0.042, 2.6),
        (Vector((0.0, 0.0, +0.004)), 0.066, 0.038, 2.2),
        (Vector((0.0, 0.0, +0.076)), 0.098, 0.040, 2.5),
        (Vector((0.0, 0.0, +0.135)), 0.056, 0.032, 2.2),
    ]
    b.add_loft_solid(stations, axis="Z", n_seg=n, accent=acc, specular=spc)


def _part_tapered_pot(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Flared stoneware bonsai pot / vessel with thickened lip rim & recessed foot
    n = _seg(14, lod, 8)
    prof = [
        (0.084, -0.075),
        (0.092, -0.062),
        (0.112, -0.015),
        (0.130, +0.048),
        (0.140, +0.064),
        (0.136, +0.078),
        (0.118, +0.074),
    ]
    b.add_lathe_solid(prof, n_seg=n, accent=acc, specular=spc)


def _part_ergonomic_grip_shell(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Contoured central gamepad chassis with curved faceplates & recessed bridge
    n = _seg(14, lod, 10)
    stations = [
        (Vector((-0.125, 0.0, 0.008)), 0.052, 0.046, 2.6),
        (Vector((-0.075, 0.004, 0.014)), 0.062, 0.052, 2.8),
        (Vector((0.0, 0.006, 0.020)), 0.052, 0.042, 2.8),
        (Vector((+0.075, 0.004, 0.014)), 0.062, 0.052, 2.8),
        (Vector((+0.125, 0.0, 0.008)), 0.052, 0.046, 2.6),
    ]
    b.add_loft_solid(stations, axis="X", n_seg=n, accent=acc, specular=spc)


def _part_kicktail_deck(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Concave skateboard / cruiser board deck with upturned nose & tail kicktails
    n = _seg(14, lod, 8)
    stations = [
        (Vector((0.0, -0.165, +0.036)), 0.064, 0.010, 2.8),
        (Vector((0.0, -0.100, +0.004)), 0.092, 0.013, 3.4),
        (Vector((0.0, 0.0, 0.0)), 0.096, 0.013, 3.6),
        (Vector((0.0, +0.100, +0.004)), 0.092, 0.013, 3.4),
        (Vector((0.0, +0.165, +0.036)), 0.064, 0.010, 2.8),
    ]
    b.add_loft_solid(stations, axis="Y", n_seg=n, accent=acc, specular=spc)


def _part_faceted_carapace(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    b.add_faceted_gem(rx=0.115, ry=0.075, rz=0.125, n_sides=_seg(8, lod, 6), accent=acc, specular=spc)


def _part_stepped_lens_barrel(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    prof = [
        (0.068, 0.0),
        (0.068, 0.022),
        (0.058, 0.028),
        (0.058, 0.058),
        (0.052, 0.076),
        (0.044, 0.084),
    ]
    b.add_lathe_solid(
        prof, n_seg=_seg(18, lod, 10), rot_deg=(-90.0, 0.0, 0.0),
        accent=acc, specular=spc, flute_amp=0.024, flute_freq=14,
    )


def _part_convex_glass_dome(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    prof = [
        (0.052, 0.0),
        (0.050, 0.014),
        (0.038, 0.026),
        (0.018, 0.032),
    ]
    b.add_lathe_solid(prof, n_seg=_seg(16, lod, 10), accent=acc, specular=spc)


def _part_bezel_ring(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    b.add_torus_solid(
        major_r=0.052, minor_r=0.010, n_major=_seg(18, lod, 10), n_minor=_seg(8, lod, 6),
        plane="XY", accent=acc, specular=spc,
    )


def _part_toaster_slot_bay(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Recessed toasted/cartridge slot channel bordered by crisp metallic collar frame
    b.add_beveled_box((0.155, 0.032, 0.024), bevel_frac=0.22, segments=_bev_seg(1, lod), accent=acc, specular=spc)
    b.add_beveled_box(
        (0.132, 0.016, 0.028), loc=(0.0, 0.0, 0.004), bevel_frac=0.16,
        segments=1, accent=0.0 if acc > 0.4 else 0.48, specular=0.14,
    )


def _part_viewfinder_prism(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    stations = [
        (Vector((0.0, 0.0, 0.0)), 0.068, 0.052, 3.2),
        (Vector((0.0, 0.004, 0.042)), 0.054, 0.046, 3.0),
        (Vector((0.0, 0.006, 0.076)), 0.026, 0.034, 2.4),
    ]
    b.add_loft_solid(stations, axis="Z", n_seg=_seg(12, lod, 8), accent=acc, specular=spc)


def _part_arched_handle(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    pts = [
        Vector((-0.075, 0.0, 0.0)),
        Vector((-0.070, 0.0, 0.056)),
        Vector((0.0, 0.0, 0.082)),
        Vector((+0.070, 0.0, 0.056)),
        Vector((+0.075, 0.0, 0.0)),
    ]
    b.add_curved_tube(pts, [0.012, 0.014, 0.016, 0.014, 0.012], n_seg=_seg(10, lod, 6), accent=acc, specular=spc)


def _part_toggled_lever(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Spring-loaded vintage toaster push-down lever / mechanical switch arm with sculpted tab
    b.add_beveled_box((0.018, 0.022, 0.062), loc=(0.0, 0.0, 0.0), bevel_frac=0.20, segments=1, accent=0.48, specular=0.88)
    b.add_beveled_box((0.048, 0.034, 0.022), loc=(0.024, 0.0, 0.014), bevel_frac=0.28, segments=_bev_seg(2, lod), accent=acc, specular=spc)


def _part_headband_arch(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    pts = [
        Vector((-0.110, 0.0, 0.0)),
        Vector((-0.095, 0.0, 0.078)),
        Vector((0.0, 0.0, 0.112)),
        Vector((+0.095, 0.0, 0.078)),
        Vector((+0.110, 0.0, 0.0)),
    ]
    b.add_curved_tube(pts, [0.014, 0.019, 0.024, 0.019, 0.014], n_seg=_seg(10, lod, 6), accent=acc, specular=spc)


def _part_scroll_handle(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Classical S/C-scroll volute handle
    pts = [
        Vector((0.0, 0.0, -0.055)),
        Vector((0.052, 0.0, -0.032)),
        Vector((0.068, 0.0, +0.018)),
        Vector((0.042, 0.0, +0.062)),
        Vector((0.008, 0.0, +0.052)),
        Vector((0.022, 0.0, +0.028)),
    ]
    b.add_curved_tube(pts, [0.011, 0.013, 0.014, 0.012, 0.010, 0.008], n_seg=_seg(9, lod, 6), accent=acc, specular=spc)


def _part_ribbed_grip_horn(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Contoured ergonomic gamepad horn grip tapering smoothly downward & outward
    n = _seg(12, lod, 8)
    stations = [
        (Vector((0.0, 0.0, +0.042)), 0.044, 0.036, 2.4),
        (Vector((0.016, 0.006, 0.0)), 0.038, 0.033, 2.3),
        (Vector((0.034, 0.012, -0.048)), 0.030, 0.027, 2.2),
        (Vector((0.044, 0.016, -0.088)), 0.020, 0.019, 2.1),
    ]
    b.add_loft_solid(stations, axis="Z", n_seg=n, accent=acc, specular=spc)


def _part_tapered_spout(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    b.add_tapered_prism(
        sections=[
            (0.0, 0.028, -0.028, 0.028),
            (0.045, 0.020, -0.008, 0.036),
            (0.088, 0.010, +0.014, 0.042),
        ],
        accent=acc, specular=spc,
    )


def _part_fretted_neck(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Tapered instrument neck + fretboard + raised metallic frets (X=width, Y=depth, Z=length)
    stations = [
        (Vector((0.0, 0.0, -0.090)), 0.024, 0.011, 2.8),
        (Vector((0.0, 0.0, +0.095)), 0.018, 0.009, 2.8),
    ]
    b.add_loft_solid(stations, axis="Z", n_seg=_seg(10, lod, 6), accent=acc, specular=spc)
    n_frets = 4 if lod <= 0 else 3
    for i in range(n_frets):
        zf = -0.055 + i * 0.038
        b.add_beveled_box((0.040, 0.007, 0.005), loc=(0.0, 0.011, zf), bevel_frac=0.18, segments=1, accent=1.0, specular=0.92)


def _part_tensioned_strings(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # 4 parallel taut watertight instrument strings + bridge saddle bar
    b.add_beveled_box((0.054, 0.012, 0.010), loc=(0.0, 0.0, -0.072), bevel_frac=0.20, segments=1, accent=0.48, specular=0.55)
    n_str = 4 if lod <= 1 else 3
    for i in range(n_str):
        t = (i / max(1, n_str - 1)) - 0.5
        sx = t * 0.034
        b.add_beveled_box((0.004, 0.004, 0.165), loc=(sx, 0.004, 0.010), bevel_frac=0.15, segments=1, accent=acc, specular=spc)


def _part_violin_scroll_headstock(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Pegbox + classical carved volute scroll + twin side tuning pegs
    b.add_beveled_box((0.032, 0.024, 0.078), loc=(0.0, 0.0, 0.034), bevel_frac=0.20, segments=1, accent=acc, specular=spc)
    # Coiled scroll curl at top of pegbox
    curl_pts = [
        Vector((0.0, 0.0, 0.072)),
        Vector((0.0, 0.024, 0.094)),
        Vector((0.0, 0.030, 0.118)),
        Vector((0.0, 0.006, 0.126)),
        Vector((0.0, -0.010, 0.108)),
        Vector((0.0, 0.006, 0.098)),
    ]
    b.add_curved_tube(curl_pts, [0.014, 0.013, 0.011, 0.010, 0.009, 0.008], n_seg=_seg(8, lod, 6), accent=acc, specular=spc)
    # 4 ebony/brass side tuning pegs
    for sx in (-1.0, 1.0):
        for zp in (0.024, 0.056):
            b.add_lathe_solid(
                [(0.005, 0.0), (0.006, 0.018), (0.011, 0.024), (0.007, 0.028)],
                n_seg=_seg(8, lod, 6), loc=(sx * 0.015, 0.0, zp), rot_deg=(0.0, sx * 90.0, 0.0),
                accent=1.0, specular=0.88,
            )


def _part_chamfered_blade(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    b.add_tapered_prism(
        sections=[
            (-0.085, 0.008, -0.018, 0.024),
            (0.0, 0.007, -0.022, 0.026),
            (+0.075, 0.004, -0.012, 0.018),
            (+0.110, 0.002, 0.0, 0.008),
        ],
        accent=acc, specular=spc,
    )


def _part_gooseneck_tube(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    pts = [
        Vector((0.0, 0.0, -0.080)),
        Vector((0.018, 0.028, -0.025)),
        Vector((-0.014, 0.042, +0.035)),
        Vector((0.006, 0.012, +0.085)),
    ]
    b.add_curved_tube(pts, [0.014, 0.012, 0.011, 0.010], n_seg=_seg(10, lod, 6), accent=acc, specular=spc)


def _part_parabolic_shade(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    b.add_arched_hood(
        width=0.19, radius_outer=0.088, thickness=0.015, arc_span_deg=172.0,
        n_arc=_seg(14, lod, 8), n_len=2 if lod <= 0 else 1, accent=acc, specular=spc,
    )


def _part_fluted_canopy(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    prof = [
        (0.125, -0.015),
        (0.112, 0.022),
        (0.082, 0.056),
        (0.042, 0.080),
        (0.014, 0.092),
    ]
    b.add_lathe_solid(prof, n_seg=_seg(16, lod, 10), accent=acc, specular=spc, flute_amp=0.06, flute_freq=8)


def _part_gnarled_trunk(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Expressive S-curving tapering bonsai trunk with root flare
    pts = [
        Vector((0.0, 0.0, -0.065)),
        Vector((-0.022, 0.008, -0.015)),
        Vector((+0.026, -0.008, +0.042)),
        Vector((-0.012, 0.006, +0.092)),
        Vector((+0.008, 0.0, +0.128)),
    ]
    b.add_curved_tube(pts, [0.032, 0.025, 0.020, 0.015, 0.011], n_seg=_seg(10, lod, 6), accent=acc, specular=spc)


def _part_foliage_pad(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Layered cloud-pruned bonsai canopy pad (3 overlapping sculpted organic cushions)
    n = _seg(10, lod, 6)
    b.add_faceted_gem(rx=0.072, ry=0.054, rz=0.030, n_sides=n, loc=(0.0, 0.0, 0.0), accent=acc, specular=spc)
    b.add_faceted_gem(rx=0.050, ry=0.040, rz=0.024, n_sides=n, loc=(-0.036, 0.012, 0.012), accent=acc, specular=spc)
    b.add_faceted_gem(rx=0.048, ry=0.038, rz=0.022, n_sides=n, loc=(+0.036, -0.010, 0.010), accent=acc, specular=spc)


def _part_folded_leaf(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Graceful arched botanical leaf / origami fin with pointed tip
    stations = [
        (Vector((0.0, -0.065, 0.0)), 0.012, 0.006, 2.2),
        (Vector((0.0, -0.018, 0.014)), 0.038, 0.008, 2.4),
        (Vector((0.0, +0.032, 0.016)), 0.030, 0.007, 2.3),
        (Vector((0.0, +0.072, 0.004)), 0.008, 0.004, 2.0),
    ]
    b.add_loft_solid(stations, axis="Y", n_seg=_seg(10, lod, 6), accent=acc, specular=spc)


def _part_bread_slice_crest(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Iconic arched-crown artisanal toast slice (rounded bakery top + crisp crust rim!)
    n = _seg(12, lod, 8)
    stations = [
        (Vector((0.0, 0.0, -0.058)), 0.054, 0.014, 3.6),
        (Vector((0.0, 0.0, +0.005)), 0.056, 0.015, 3.4),
        (Vector((0.0, 0.0, +0.042)), 0.064, 0.016, 2.8),
        (Vector((0.0, 0.0, +0.066)), 0.042, 0.014, 2.2),
    ]
    b.add_loft_solid(stations, axis="Z", n_seg=n, accent=acc, specular=spc)


def _part_axle_truck(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Forged skateboard truck baseplate + hanger beam + axle rod
    b.add_beveled_box((0.054, 0.044, 0.012), loc=(0.0, 0.0, 0.014), bevel_frac=0.20, segments=1, accent=acc, specular=spc)
    b.add_beveled_box((0.128, 0.020, 0.020), loc=(0.0, 0.0, -0.008), bevel_frac=0.22, segments=1, accent=acc, specular=spc)


def _part_beveled_wheel(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Rounded urethane skate wheel / pulley (axle along local Z; rot=(0,90,0) aligns axle along X!)
    prof = [
        (0.024, -0.018),
        (0.030, -0.013),
        (0.031, 0.0),
        (0.030, +0.013),
        (0.024, +0.018),
    ]
    b.add_lathe_solid(prof, n_seg=_seg(14, lod, 8), accent=acc, specular=spc)


def _part_claw_foot_pad(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    prof = [
        (0.024, -0.018),
        (0.026, -0.008),
        (0.020, +0.010),
        (0.016, +0.018),
    ]
    b.add_lathe_solid(prof, n_seg=_seg(10, lod, 6), accent=acc, specular=spc)


def _part_aero_fin(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    stations = [
        (Vector((0.0, -0.018, 0.0)), 0.042, 0.014, 2.6),
        (Vector((0.0, +0.004, 0.042)), 0.036, 0.012, 2.5),
        (Vector((0.0, +0.032, 0.088)), 0.020, 0.008, 2.2),
    ]
    b.add_loft_solid(stations, axis="Z", n_seg=_seg(10, lod, 6), accent=acc, specular=spc)


def _part_tail_bow_loop(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    pts = [
        Vector((0.0, 0.0, 0.0)),
        Vector((0.042, -0.012, 0.036)),
        Vector((0.056, 0.014, 0.026)),
        Vector((0.014, 0.006, -0.004)),
    ]
    b.add_curved_tube(pts, [0.008, 0.010, 0.009, 0.007], n_seg=_seg(8, lod, 6), accent=acc, specular=spc)


def _part_knurled_dial(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    prof = [
        (0.024, 0.0),
        (0.026, 0.012),
        (0.025, 0.024),
        (0.019, 0.028),
    ]
    b.add_lathe_solid(prof, n_seg=_seg(14, lod, 8), accent=acc, specular=spc, flute_amp=0.045, flute_freq=12)


def _part_dpad_cross(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Crisp chamfered 4-way directional pad cross in XY plane (depth along Z; rot=(90,0,0) faces +Y!)
    b.add_beveled_box((0.056, 0.020, 0.018), bevel_frac=0.22, segments=1, accent=acc, specular=spc)
    b.add_beveled_box((0.020, 0.056, 0.018), bevel_frac=0.22, segments=1, accent=acc, specular=spc)


def _part_thumbstick_cap(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Stalked concave analog joystick dome pointing +Z (rot=(90,0,0) projects along +Y!)
    prof = [
        (0.016, 0.0),
        (0.010, 0.014),
        (0.010, 0.022),
        (0.026, 0.028),
        (0.028, 0.036),
        (0.022, 0.034),
    ]
    b.add_lathe_solid(prof, n_seg=_seg(12, lod, 8), accent=acc, specular=spc)


def _part_button_cluster(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # 4-button diamond face-button cluster in XY plane pointing +Z (rot=(90,0,0) faces +Y!)
    n = _seg(10, lod, 6)
    prof = [(0.011, 0.0), (0.011, 0.012), (0.008, 0.016)]
    for dx, dy in ((0.0, 0.022), (0.0, -0.022), (0.022, 0.0), (-0.022, 0.0)):
        b.add_lathe_solid(prof, n_seg=n, loc=(dx, dy, 0.0), accent=acc, specular=spc)


def _part_louver_vent_grille(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Parallel beveled cooling slats / retro appliance heat fins / speaker grille
    n_slats = 4 if lod <= 1 else 3
    for i in range(n_slats):
        z_off = -0.032 + (0.064 * i / max(1, n_slats - 1))
        b.add_beveled_box((0.095, 0.012, 0.008), loc=(0.0, 0.0, z_off), bevel_frac=0.22, segments=1, accent=acc, specular=spc)


def _part_decorative_band_trim(b: ShellBuilder, acc: float, spc: float, lod: int) -> None:
    # Raised chrome beltline molding / inlaid trim bar
    b.add_beveled_box((0.235, 0.018, 0.018), bevel_frac=0.28, segments=_bev_seg(2, lod), accent=acc, specular=spc)


COMPOSITIONAL_PART_BUILDERS: Dict[str, Callable[[ShellBuilder, float, float, int], None]] = {
    "rounded_housing": _part_rounded_housing,
    "retro_dome_housing": _part_retro_dome_housing,
    "hourglass_soundbox": _part_hourglass_soundbox,
    "tapered_pot": _part_tapered_pot,
    "ergonomic_grip_shell": _part_ergonomic_grip_shell,
    "kicktail_deck": _part_kicktail_deck,
    "faceted_carapace": _part_faceted_carapace,
    "stepped_lens_barrel": _part_stepped_lens_barrel,
    "convex_glass_dome": _part_convex_glass_dome,
    "bezel_ring": _part_bezel_ring,
    "toaster_slot_bay": _part_toaster_slot_bay,
    "viewfinder_prism": _part_viewfinder_prism,
    "arched_handle": _part_arched_handle,
    "toggled_lever": _part_toggled_lever,
    "headband_arch": _part_headband_arch,
    "scroll_handle": _part_scroll_handle,
    "ribbed_grip_horn": _part_ribbed_grip_horn,
    "tapered_spout": _part_tapered_spout,
    "fretted_neck": _part_fretted_neck,
    "tensioned_strings": _part_tensioned_strings,
    "violin_scroll_headstock": _part_violin_scroll_headstock,
    "chamfered_blade": _part_chamfered_blade,
    "gooseneck_tube": _part_gooseneck_tube,
    "parabolic_shade": _part_parabolic_shade,
    "fluted_canopy": _part_fluted_canopy,
    "gnarled_trunk": _part_gnarled_trunk,
    "foliage_pad": _part_foliage_pad,
    "folded_leaf": _part_folded_leaf,
    "bread_slice_crest": _part_bread_slice_crest,
    "axle_truck": _part_axle_truck,
    "beveled_wheel": _part_beveled_wheel,
    "claw_foot_pad": _part_claw_foot_pad,
    "aero_fin": _part_aero_fin,
    "tail_bow_loop": _part_tail_bow_loop,
    "knurled_dial": _part_knurled_dial,
    "dpad_cross": _part_dpad_cross,
    "thumbstick_cap": _part_thumbstick_cap,
    "button_cluster": _part_button_cluster,
    "louver_vent_grille": _part_louver_vent_grille,
    "decorative_band_trim": _part_decorative_band_trim,
}

assert len(COMPOSITIONAL_PART_BUILDERS) == 40, f"Expected 40 compositional parts, got {len(COMPOSITIONAL_PART_BUILDERS)}"


_SMALL_CREST_DETAIL_PARTS = frozenset({
    "button_cluster",
    "knurled_dial",
    "beveled_wheel",
    "toggled_lever",
    "claw_foot_pad",
    "dpad_cross",
    "thumbstick_cap",
    "decorative_band_trim",
})


def _bvh_from_faces(faces: Sequence[bmesh.types.BMFace]) -> Optional[BVHTree]:
    if not faces:
        return None
    verts_list: List[Vector] = []
    v_to_idx: Dict[bmesh.types.BMVert, int] = {}
    polys: List[Tuple[int, ...]] = []
    for f in faces:
        idxs = []
        for v in f.verts:
            idx = v_to_idx.get(v)
            if idx is None:
                idx = len(verts_list)
                v_to_idx[v] = idx
                verts_list.append(v.co.copy())
            idxs.append(idx)
        if len(idxs) >= 3:
            polys.append(tuple(idxs))
    if not polys:
        return None
    return BVHTree.FromPolygons(verts_list, polys)


def _snap_verts_to_bvh_if_detached(
    new_verts: Sequence[bmesh.types.BMVert],
    new_faces: Sequence[bmesh.types.BMFace],
    existing_bvh: Optional[BVHTree],
    embed_m: float = 0.0055,
) -> None:
    """If a newly placed compositional sub-part floats detached in air, slide it along the shortest vector into solid contact."""
    if existing_bvh is None or not new_verts or not new_faces:
        return
    new_bvh = _bvh_from_faces(new_faces)
    if new_bvh is not None and existing_bvh.overlap(new_bvh):
        return  # Already intersects / contacts solidly!

    # Check if part center is already enclosed inside existing_bvh (odd ray-parity)
    center = sum((v.co for v in new_verts), Vector((0.0, 0.0, 0.0))) / float(len(new_verts))
    hit_loc, _hn, _hi, _hd = existing_bvh.ray_cast(center, Vector((0.0, 0.0, 1.0)))
    if hit_loc is not None:
        # Check opposite ray too as lightweight enclosure check
        hit_dn, _hn2, _hi2, _hd2 = existing_bvh.ray_cast(center, Vector((0.0, 0.0, -1.0)))
        if hit_dn is not None:
            return

    best_dist = 1e9
    best_delta = Vector((0.0, 0.0, 0.0))
    for v in new_verts:
        loc_near, _nrm, _idx, dist = existing_bvh.find_nearest(v.co)
        if loc_near is not None and dist is not None and dist < best_dist:
            best_dist = float(dist)
            best_delta = loc_near - v.co

    if best_dist > 0.0015 and best_dist < 1.0 and best_delta.length > 1e-6:
        shift = best_delta.normalized() * (best_dist + embed_m)
        for v in new_verts:
            v.co += shift


def _build_single_part_graph_shell(parts_raw: Sequence[Dict], *, is_crest: bool = False) -> ShellBuilder:
    """Compile a list of compositional part-graph nodes into a watertight, structurally cohesive, tri-budgeted ShellBuilder."""
    nodes = [dict(p) for p in parts_raw if isinstance(p, dict)]
    if not nodes:
        nodes = [
            {"part": "faceted_carapace" if not is_crest else "aero_fin", "loc": [0.0, 0.0, 0.0], "rot_deg": [0.0, 0.0, 0.0], "scale": [1.0, 1.0, 1.0], "mirror_x": False, "zone": "primary", "specular": 0.30},
            {"part": "decorative_band_trim" if not is_crest else "knurled_dial", "loc": [0.0, 0.04, 0.03], "rot_deg": [0.0, 0.0, 0.0], "scale": [0.7, 0.7, 0.7], "mirror_x": False, "zone": "accent", "specular": 0.90},
        ]

    # Guarantee COLOR_0 B (accent_zone) and A (specular_mask) contrast so Gate 3 never fails
    accents = [ZONE_TO_ACCENT.get(str(n.get("zone", "primary")).lower(), 0.0) for n in nodes]
    specs = [clamp(float(n.get("specular", 0.45)), 0.05, 1.0) for n in nodes]
    if len(nodes) == 1:
        nodes.append({
            "part": "knurled_dial" if is_crest else "decorative_band_trim",
            "loc": [0.0, 0.01, 0.055 if is_crest else 0.0],
            "rot_deg": [0.0, 0.0, 0.0],
            "scale": [0.75, 0.75, 0.75],
            "mirror_x": False,
            "zone": "accent" if accents[0] < 0.5 else "primary",
            "specular": 0.94 if specs[0] < 0.55 else 0.20,
        })
    else:
        if max(accents) - min(accents) < 0.40:
            nodes[0]["zone"] = "primary"
            nodes[-1]["zone"] = "accent"
        if max(specs) - min(specs) < 0.25:
            nodes[0]["specular"] = 0.22
            nodes[-1]["specular"] = 0.92

    # Estimate instance count to pick initial LOD; retry tighter LOD if estimated tris > MAX_SHELL_TRIS - 120
    inst_count = sum(2 if bool(n.get("mirror_x", False)) else 1 for n in nodes)
    start_lod = 0 if inst_count <= 7 else (1 if inst_count <= 13 else 2)

    builder: Optional[ShellBuilder] = None
    for lod_level in range(start_lod, 3):
        candidate = ShellBuilder()

        # If a crest begins with tiny detail switches/buttons (e.g. controller crest), anchor them on a sculpted crown plinth
        first_part = str(nodes[0].get("part", "")).strip().lower()
        if is_crest and first_part in _SMALL_CREST_DETAIL_PARTS:
            candidate.add_beveled_box(
                (0.105, 0.052, 0.028),
                loc=(0.0, 0.0, 0.022),
                bevel_frac=0.28,
                segments=1,
                accent=0.0,
                specular=0.42,
            )

        for node in nodes:
            part_name = str(node.get("part", "rounded_housing")).strip().lower()
            fn = COMPOSITIONAL_PART_BUILDERS.get(part_name, _part_rounded_housing)
            raw_loc = node.get("loc", [0.0, 0.0, 0.0])
            raw_rot = node.get("rot_deg", [0.0, 0.0, 0.0])
            raw_sc = node.get("scale", [1.0, 1.0, 1.0])
            loc = (float(raw_loc[0]), float(raw_loc[1]), float(raw_loc[2]))
            rot = (float(raw_rot[0]), float(raw_rot[1]), float(raw_rot[2]))
            sc = (float(raw_sc[0]), float(raw_sc[1]), float(raw_sc[2]))
            acc = ZONE_TO_ACCENT.get(str(node.get("zone", "primary")).lower(), 0.0)
            spc = clamp(float(node.get("specular", 0.45)), 0.05, 1.0)
            mirror_x = bool(node.get("mirror_x", False))

            # Build BVH of existing solid BEFORE placing this node (keeps mirror_x pairs 100% symmetric!)
            candidate.bm.verts.ensure_lookup_table()
            candidate.bm.faces.ensure_lookup_table()
            pre_faces = list(candidate.bm.faces)
            existing_bvh = _bvh_from_faces(pre_faces) if pre_faces else None

            v0 = len(candidate.bm.verts)
            f0 = len(candidate.bm.faces)
            with candidate.part_transform(loc=loc, rot_deg=rot, scale=sc, mirror_x=False):
                fn(candidate, acc, spc, lod_level)
            candidate.bm.verts.ensure_lookup_table()
            candidate.bm.faces.ensure_lookup_table()
            _snap_verts_to_bvh_if_detached(
                list(candidate.bm.verts)[v0:],
                list(candidate.bm.faces)[f0:],
                existing_bvh,
            )

            if mirror_x and abs(loc[0]) >= 0.005:
                v1 = len(candidate.bm.verts)
                f1 = len(candidate.bm.faces)
                with candidate.part_transform(loc=loc, rot_deg=rot, scale=sc, mirror_x=True):
                    fn(candidate, acc, spc, lod_level)
                candidate.bm.verts.ensure_lookup_table()
                candidate.bm.faces.ensure_lookup_table()
                _snap_verts_to_bvh_if_detached(
                    list(candidate.bm.verts)[v1:],
                    list(candidate.bm.faces)[f1:],
                    existing_bvh,
                )

        if candidate.estimated_tri_count() <= MAX_SHELL_TRIS - 60 or lod_level == 2:
            builder = candidate
            break
        candidate.bm.free()

    assert builder is not None
    return builder


def build_compositional_part_graph(spec: Dict) -> Tuple[ShellBuilder, ShellBuilder]:
    """Build Torso Shell & Head Crest directly from an LLM-composed 40-part parametric graph."""
    ps = spec["parametric_shell_spec"]
    pg = ps.get("part_graph") or {}
    torso_parts = pg.get("torso_parts") or []
    crest_parts = pg.get("crest_parts") or []
    torso_b = _build_single_part_graph_shell(torso_parts, is_crest=False)
    crest_b = _build_single_part_graph_shell(crest_parts, is_crest=True)
    return torso_b, crest_b


def build_motif_shells(spec: Dict) -> Tuple[bpy.types.Object, bpy.types.Object]:
    ps = spec["parametric_shell_spec"]
    motif = str(ps.get("archetype_motif", "generic_sculpted_carapace"))
    part_graph = ps.get("part_graph")
    bevel_ratio = float(ps.get("bevel_ratio", 0.14))
    ws = float(ps.get("torso_width_scale", 1.0))
    hs = float(ps.get("torso_height_scale", 1.0))
    ds = float(ps.get("torso_depth_scale", 1.0))

    if isinstance(part_graph, dict) and (part_graph.get("torso_parts") or part_graph.get("crest_parts")):
        torso_b, crest_b = build_compositional_part_graph(spec)
    elif motif == "camera_rangefinder":
        torso_b, crest_b = build_camera_rangefinder(bevel_ratio)
    elif motif == "sneaker_runner":
        torso_b, crest_b = build_sneaker_runner(bevel_ratio)
    elif motif == "desk_lamp_dome":
        torso_b, crest_b = build_desk_lamp_dome(bevel_ratio)
    else:
        torso_b, crest_b = build_generic_motif(motif, bevel_ratio)

    body_mode = str(ps.get("body_mode", "host_rig")).strip().lower()
    is_chassis = body_mode == "object_chassis"
    torso_slot = "chassis" if is_chassis else "torso"
    orient_fwd = is_chassis and bool(ps.get("orient_front_forward", True))

    torso_obj = torso_b.finalize_to_mesh_object(
        name="TorsoShell",
        socket_slot=torso_slot,
        width_scale=ws,
        height_scale=hs,
        depth_scale=ds,
        orient_front_forward=orient_fwd,
    )
    crest_obj = crest_b.finalize_to_mesh_object(
        name="HeadCrest",
        socket_slot="crest",
        width_scale=clamp(0.5 + 0.5 * ws, 0.8, 1.2),
        height_scale=clamp(0.5 + 0.5 * hs, 0.8, 1.2),
        depth_scale=clamp(0.5 + 0.5 * ds, 0.8, 1.2),
        orient_front_forward=orient_fwd,
    )
    return torso_obj, crest_obj


# ---------------------------------------------------------------------------
# COLOR_0-Driven Studio Material (Used in EEVEE Preview & GLB Export)
# ---------------------------------------------------------------------------

def _srgb_to_linear(rgb: Sequence[float]) -> Tuple[float, float, float]:
    out = []
    for c in rgb[:3]:
        v = clamp(c, 0.0, 1.0)
        out.append(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
    return (out[0], out[1], out[2])


def create_shell_material(spec: Dict) -> bpy.types.Material:
    ps = spec["parametric_shell_spec"]
    c_prim = _srgb_to_linear(ps.get("primary_color_rgb", [0.30, 0.35, 0.42]))
    c_sec = _srgb_to_linear(ps.get("secondary_color_rgb", [0.78, 0.76, 0.72]))
    c_acc = _srgb_to_linear(ps.get("accent_color_rgb", [0.85, 0.55, 0.22]))
    dom_mat = str(spec.get("dominant_material", "composite_hybrid"))

    mat = bpy.data.materials.new(name=f"Mat_{spec['species_slug']}_Shell")
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    attr = nt.nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "Color"
    sep = nt.nodes.new("ShaderNodeSeparateColor")

    # Mix primary -> secondary (for B in [0, 0.5]) and -> accent (for B in [0.5, 1.0])
    map_lo = nt.nodes.new("ShaderNodeMapRange")
    map_lo.inputs["From Min"].default_value = 0.0
    map_lo.inputs["From Max"].default_value = 0.5
    map_lo.clamp = True

    map_hi = nt.nodes.new("ShaderNodeMapRange")
    map_hi.inputs["From Min"].default_value = 0.5
    map_hi.inputs["From Max"].default_value = 1.0
    map_hi.clamp = True

    mix1 = nt.nodes.new("ShaderNodeMix")
    mix1.data_type = "RGBA"
    mix1.inputs["A"].default_value = (*c_prim, 1.0)
    mix1.inputs["B"].default_value = (*c_sec, 1.0)

    mix2 = nt.nodes.new("ShaderNodeMix")
    mix2.data_type = "RGBA"
    mix2.inputs["B"].default_value = (*c_acc, 1.0)

    # Subtle edge curvature highlight (R) + cavity AO shadow (G)
    mix_ao = nt.nodes.new("ShaderNodeMix")
    mix_ao.data_type = "RGBA"
    mix_ao.blend_type = "MULTIPLY"
    mix_ao.inputs["Factor"].default_value = 0.55

    ao_lift = nt.nodes.new("ShaderNodeMapRange")
    ao_lift.inputs["From Min"].default_value = 0.0
    ao_lift.inputs["From Max"].default_value = 1.0
    ao_lift.inputs["To Min"].default_value = 0.45
    ao_lift.inputs["To Max"].default_value = 1.05
    ao_lift.clamp = True

    # Selective specular mask (Alpha channel) drives Roughness & Metallic cleanly!
    rough_map = nt.nodes.new("ShaderNodeMapRange")
    rough_map.inputs["From Min"].default_value = 0.0
    rough_map.inputs["From Max"].default_value = 1.0
    rough_map.inputs["To Min"].default_value = 0.78
    rough_map.inputs["To Max"].default_value = 0.12
    rough_map.clamp = True

    metal_map = nt.nodes.new("ShaderNodeMapRange")
    metal_map.inputs["From Min"].default_value = 0.55
    metal_map.inputs["From Max"].default_value = 0.98
    metal_map.inputs["To Min"].default_value = 0.10 if dom_mat != "metal_alloy" else 0.45
    metal_map.inputs["To Max"].default_value = 0.90 if dom_mat in ("metal_alloy", "composite_hybrid") else 0.55
    metal_map.clamp = True

    nt.links.new(attr.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Blue"], map_lo.inputs["Value"])
    nt.links.new(sep.outputs["Blue"], map_hi.inputs["Value"])
    nt.links.new(map_lo.outputs["Result"], mix1.inputs["Factor"])
    nt.links.new(mix1.outputs["Result"], mix2.inputs["A"])
    nt.links.new(map_hi.outputs["Result"], mix2.inputs["Factor"])
    nt.links.new(sep.outputs["Green"], ao_lift.inputs["Value"])
    nt.links.new(mix2.outputs["Result"], mix_ao.inputs["A"])
    nt.links.new(ao_lift.outputs["Result"], mix_ao.inputs["B"])
    nt.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

    nt.links.new(attr.outputs["Alpha"], rough_map.inputs["Value"])
    nt.links.new(rough_map.outputs["Result"], bsdf.inputs["Roughness"])
    nt.links.new(attr.outputs["Alpha"], metal_map.inputs["Value"])
    nt.links.new(metal_map.outputs["Result"], bsdf.inputs["Metallic"])

    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 0.35
        bsdf.inputs["Coat Roughness"].default_value = 0.18

    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


# ---------------------------------------------------------------------------
# Export GLB + Crisp 2-View EEVEE Turnaround Preview PNG
# ---------------------------------------------------------------------------

def export_single_shell_glb(obj: bpy.types.Object, glb_path: Path) -> None:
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
        export_animations=False,
    )


def render_shell_preview_png(
    torso_obj: bpy.types.Object,
    crest_obj: bpy.types.Object,
    out_png: Path,
    tile_res: int = 512,
) -> None:
    """Render a crisp 2-view (1024x512) EEVEE studio turnaround preview of Torso Shell + Head Crest."""
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = tile_res
    scene.render.resolution_y = tile_res
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"

    # Stage torso shell cleanly at center-left and head crest cleanly separated on right of plinth
    orig_t = torso_obj.location.copy()
    orig_c = crest_obj.location.copy()
    torso_obj.location = Vector((-0.095, 0.0, 0.155))
    crest_obj.location = Vector((0.235, 0.0, 0.130))

    world = bpy.data.worlds.new("ShellStudioWorld")
    scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.14, 0.16, 0.21, 1.0)
        bg.inputs["Strength"].default_value = 1.0

    lights = []
    for lname, energy, pos, rot_deg, color in (
        ("KeyLight", 4.5, (2.2, -2.4, 2.8), (46, 0, 38), (1.0, 0.96, 0.90)),
        ("FillLight", 2.0, (-2.6, -1.6, 1.4), (64, 0, -56), (0.82, 0.90, 1.0)),
        ("RimLight", 3.2, (0.3, 2.8, 2.0), (54, 0, 172), (0.94, 0.96, 1.0)),
    ):
        ld = bpy.data.lights.new(lname, type="SUN")
        ld.energy = energy
        ld.color = color
        lo = bpy.data.objects.new(lname, ld)
        lo.location = pos
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        scene.collection.objects.link(lo)
        lights.append(lo)

    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=0.42, depth=0.016, location=(0.04, 0.0, -0.008))
    plinth = bpy.context.active_object
    pmat = bpy.data.materials.new("StudioPlinthMat")
    pbsdf = pmat.node_tree.nodes.get("Principled BSDF")
    if pbsdf:
        pbsdf.inputs["Base Color"].default_value = (0.22, 0.25, 0.30, 1.0)
        pbsdf.inputs["Roughness"].default_value = 0.72
    plinth.data.materials.append(pmat)

    bpy.context.view_layer.update()
    pts = [obj.matrix_world @ v.co for obj in (torso_obj, crest_obj) for v in obj.data.vertices]
    bmin = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    bmax = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    center = 0.5 * (bmin + bmax)
    radius = max(0.18, max((p - center).length for p in pts))
    dist = radius * 3.0

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = radius * 2.45
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    # 2 hero views: Left = Front-Right 3/4 (+Y lens/back detail visible!), Right = Opposite Rear-Left 3/4
    views = [
        Vector((0.62, 0.74, 0.36)).normalized(),
        Vector((-0.66, -0.68, 0.34)).normalized(),
    ]

    tiles: List[np.ndarray] = []
    tmp_tile = out_png.parent / f"._{out_png.stem}_tile.png"
    for vdir in views:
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

    # Compose crisp 2-view side-by-side 1024x512 PNG
    banner = np.zeros((tile_res, tile_res * 2, 4), dtype=np.float32)
    banner[:, :tile_res] = tiles[0]
    banner[:, tile_res:] = tiles[1]
    # Crisp 2px center divider line
    banner[:, tile_res - 1 : tile_res + 1, :3] = 0.35
    banner[:, tile_res - 1 : tile_res + 1, 3] = 1.0

    out_img = bpy.data.images.new("ShellPreview2View", width=tile_res * 2, height=tile_res, alpha=True)
    out_img.pixels.foreach_set(banner.ravel())
    out_img.filepath_raw = str(out_png)
    out_img.file_format = "PNG"
    out_img.save()
    bpy.data.images.remove(out_img)

    torso_obj.location = orig_t
    crest_obj.location = orig_c
    for obj in [cam_obj, plinth] + lights:
        bpy.data.objects.remove(obj, do_unlink=True)


# ---------------------------------------------------------------------------
# True Round-Trip 6-Gate Rigid Shell QA Validator
# ---------------------------------------------------------------------------

def parse_glb_json(glb_path: Path) -> Dict:
    with glb_path.open("rb") as f:
        header = f.read(12)
        if len(header) < 12:
            raise ValueError("Truncated GLB header")
        magic, version, _length = struct.unpack("<III", header)
        if magic != 0x46546C67 or version != 2:
            raise ValueError(f"Invalid GLB magic={hex(magic)} version={version}")
        chunk_len, chunk_type = struct.unpack("<II", f.read(8))
        if chunk_type != 0x4E4F534A:
            raise ValueError("First GLB chunk is not JSON")
        return json.loads(f.read(chunk_len).decode("utf-8"))


def check_uv_overlaps(mesh: bpy.types.Mesh, grid_res: int = 384, shrink: float = 0.94) -> Tuple[float, int]:
    if not mesh.uv_layers:
        return 1.0, len(mesh.loops)
    uv_layer = mesh.uv_layers[0].data
    n_loops = len(mesh.loops)
    uvs = np.empty(n_loops * 2, dtype=np.float64)
    uv_layer.foreach_get("uv", uvs)
    uvs = uvs.reshape((n_loops, 2))
    oob = int(np.sum((uvs < -1e-4) | (uvs > 1.0 + 1e-4) | (~np.isfinite(uvs))))

    mesh.calc_loop_triangles()
    count_grid = np.zeros((grid_res, grid_res), dtype=np.int32)
    s = grid_res - 1
    for lt in mesh.loop_triangles:
        p0, p1, p2 = uvs[lt.loops[0]], uvs[lt.loops[1]], uvs[lt.loops[2]]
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
    return (overlapped / covered) if covered > 0 else 0.0, oob


def validate_exported_shell_roundtrip(glb_path: Path, socket_slot: str) -> Dict:
    """True round-trip GLB re-import enforcing all 6 Rigid Shell QA Gates."""
    failures: List[str] = []

    # Gate 6a: Binary glTF 2.0 header, size < 400 KB & SHA-256 digest
    raw_bytes = glb_path.read_bytes()
    byte_size = len(raw_bytes)
    sha256_hex = hashlib.sha256(raw_bytes).hexdigest()
    glb_json = parse_glb_json(glb_path)
    if byte_size >= MAX_SHELL_BYTES:
        failures.append(f"GATE6_SIZE: {byte_size} bytes >= {MAX_SHELL_BYTES}")

    has_gltf_color0 = False
    has_gltf_uv0 = False
    for m in glb_json.get("meshes", []):
        for prim in m.get("primitives", []):
            attrs = prim.get("attributes", {})
            if "COLOR_0" in attrs:
                has_gltf_color0 = True
            if "TEXCOORD_0" in attrs:
                has_gltf_uv0 = True
    if not has_gltf_color0:
        failures.append("GATE6_MISSING_COLOR_0: glTF primitive lacks COLOR_0 attribute")
    if not has_gltf_uv0:
        failures.append("GATE6_MISSING_TEXCOORD_0: glTF primitive lacks TEXCOORD_0 attribute")

    # Fresh empty scene round-trip GLB import
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(glb_path))
    mesh_objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not mesh_objs:
        return {
            "socket_slot": socket_slot,
            "glb_path": str(glb_path),
            "sha256": sha256_hex,
            "byte_size": byte_size,
            "tri_count": 0,
            "qa_passed": False,
            "failures": failures + ["GATE1_NO_MESH: Imported GLB contains zero mesh objects"],
        }

    obj = mesh_objs[0]
    mesh = obj.data

    # Gate 1: Watertight manifold topology & positive signed volume
    # Weld coincident glTF UV-seam vertex duplicates (dist=1e-5 m) so true 3D
    # topological watertightness is tested (real holes/T-junctions still fail!).
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.transform(bm, matrix=obj.matrix_world, verts=list(bm.verts))
    degen_faces = sum(1 for f in bm.faces if f.calc_area() < 1e-10)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=1e-5)
    bm.edges.ensure_lookup_table()
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()

    non_manifold_edges = sum(1 for e in bm.edges if not e.is_manifold)
    non_manifold_verts = sum(1 for v in bm.verts if not v.is_manifold)
    signed_vol = float(bm.calc_volume(signed=True))

    if non_manifold_edges > 0:
        failures.append(f"GATE1_NON_MANIFOLD_EDGES: {non_manifold_edges}")
    if non_manifold_verts > 0:
        failures.append(f"GATE1_NON_MANIFOLD_VERTS: {non_manifold_verts}")
    if degen_faces > 0:
        failures.append(f"GATE1_DEGENERATE_FACES: {degen_faces}")
    if signed_vol <= 0.0:
        failures.append(f"GATE1_NON_POSITIVE_VOLUME: {signed_vol:.8f}")

    # Gate 2: Mobile tri budget <= 3,500 tris
    mesh.calc_loop_triangles()
    tri_count = len(mesh.loop_triangles)
    if tri_count <= 0 or tri_count > MAX_SHELL_TRIS:
        failures.append(f"GATE2_TRI_BUDGET: {tri_count} not in 1..{MAX_SHELL_TRIS}")

    # Gate 3: Clean UV0 + non-constant baked COLOR_0 RGBA
    uv_overlap, uv_oob = check_uv_overlaps(mesh)
    if uv_oob > 0:
        failures.append(f"GATE3_UV_OOB: {uv_oob} out-of-bounds UV coords")
    if uv_overlap >= MAX_UV_OVERLAP_RATIO:
        failures.append(f"GATE3_UV_OVERLAP: {uv_overlap:.4f} >= {MAX_UV_OVERLAP_RATIO}")

    color_stds = [0.0, 0.0, 0.0, 0.0]
    color_ranges = [0.0, 0.0, 0.0, 0.0]
    if not mesh.color_attributes:
        failures.append("GATE3_MISSING_COLOR_ATTR: Re-imported mesh has no color_attributes")
    else:
        ca = mesh.color_attributes[0]
        raw_c = np.empty(len(ca.data) * 4, dtype=np.float32)
        ca.data.foreach_get("color", raw_c)
        rgba = raw_c.reshape((-1, 4))
        for ch in range(4):
            color_stds[ch] = round(float(rgba[:, ch].std()), 5)
            color_ranges[ch] = round(float(rgba[:, ch].max() - rgba[:, ch].min()), 5)
        if color_stds[0] < 0.01 or color_stds[1] < 0.005 or color_ranges[2] < 0.25 or color_ranges[3] < 0.15:
            failures.append(
                f"GATE3_COLOR0_VARIATION_LOW: stds={color_stds} ranges={color_ranges}"
            )

    # Gate 4: Bounded socket envelope (convert Blender world -> glTF +Y up, +Z forward)
    pts_gltf = np.array(
        [[v.co.x, v.co.z, -v.co.y] for v in bm.verts],
        dtype=np.float64,
    )
    bm.free()

    bmin = [round(float(pts_gltf[:, i].min()), 5) for i in range(3)]
    bmax = [round(float(pts_gltf[:, i].max()), 5) for i in range(3)]
    (ex_min, ex_max), (ey_min, ey_max), (ez_min, ez_max) = SOCKET_ENVELOPES_GLTF[socket_slot]
    tol = 0.005
    if (
        bmin[0] < ex_min - tol or bmax[0] > ex_max + tol
        or bmin[1] < ey_min - tol or bmax[1] > ey_max + tol
        or bmin[2] < ez_min - tol or bmax[2] > ez_max + tol
    ):
        failures.append(
            f"GATE4_SOCKET_ENVELOPE: bounds min={bmin} max={bmax} exceed {SOCKET_ENVELOPES_GLTF[socket_slot]}"
        )

    return {
        "socket_slot": socket_slot,
        "glb_path": str(glb_path),
        "sha256": sha256_hex,
        "byte_size": byte_size,
        "tri_count": tri_count,
        "non_manifold_edges": non_manifold_edges,
        "non_manifold_verts": non_manifold_verts,
        "degenerate_faces": degen_faces,
        "signed_volume_m3": round(signed_vol, 7),
        "uv_oob_count": uv_oob,
        "uv_overlap_ratio": round(uv_overlap, 5),
        "color0_channel_std": color_stds,
        "color0_channel_range": color_ranges,
        "bounds_gltf_min": bmin,
        "bounds_gltf_max": bmax,
        "qa_passed": len(failures) == 0,
        "failures": failures,
    }


# ---------------------------------------------------------------------------
# Main CLI Entrypoint
# ---------------------------------------------------------------------------

def parse_args(argv: List[str]) -> argparse.Namespace:
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description="Synthesize Compounding Species Rigid Object-DNA Shells + 6-Gate QA.")
    parser.add_argument("--spec", type=str, required=True, help="Path to species shell spec JSON.")
    parser.add_argument("--out", type=str, required=True, help="Output directory for .glb, preview PNG & QA JSON.")
    return parser.parse_args(argv)


def main() -> None:
    t0 = time.perf_counter()
    args = parse_args(sys.argv)
    spec_path = Path(args.spec).resolve()
    out_dir = Path(args.out).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    slug = str(spec["species_slug"])

    bpy.ops.wm.read_factory_settings(use_empty=True)
    torso_obj, crest_obj = build_motif_shells(spec)
    shell_mat = create_shell_material(spec)
    torso_obj.data.materials.append(shell_mat)
    crest_obj.data.materials.append(shell_mat)

    torso_glb = out_dir / f"{slug}_torso.glb"
    crest_glb = out_dir / f"{slug}_crest.glb"
    preview_png = out_dir / f"{slug}_preview.png"
    qa_report_path = out_dir / f"{slug}_qa_report.json"

    export_single_shell_glb(torso_obj, torso_glb)
    export_single_shell_glb(crest_obj, crest_glb)

    # Gate 5: Crisp EEVEE 2-view turnaround preview PNG
    render_shell_preview_png(torso_obj, crest_obj, preview_png, tile_res=512)

    # True round-trip QA validation on both exported GLBs
    body_mode = str(spec["parametric_shell_spec"].get("body_mode", "host_rig")).strip().lower()
    torso_qa_slot = "chassis" if body_mode == "object_chassis" else "torso"
    torso_qa = validate_exported_shell_roundtrip(torso_glb, torso_qa_slot)
    crest_qa = validate_exported_shell_roundtrip(crest_glb, "crest")

    all_failures = list(torso_qa["failures"]) + list(crest_qa["failures"])
    if not preview_png.is_file() or preview_png.stat().st_size < 4096:
        all_failures.append("GATE5_PREVIEW_PNG_MISSING_OR_EMPTY")

    qa_passed = len(all_failures) == 0
    elapsed_ms = round((time.perf_counter() - t0) * 1000.0, 1)

    pg = spec["parametric_shell_spec"].get("part_graph")
    uses_pg = isinstance(pg, dict) and bool(pg.get("torso_parts") or pg.get("crest_parts"))
    report = {
        "schema_version": "scanmon.shell_qa.v1",
        "species_id": spec.get("species_id", f"species_{slug}"),
        "species_slug": slug,
        "display_name": spec.get("display_name", slug.title()),
        "archetype_motif": spec["parametric_shell_spec"]["archetype_motif"],
        "body_mode": body_mode,
        "face_archetype": spec["parametric_shell_spec"].get("face_archetype"),
        "face_mount": spec["parametric_shell_spec"].get("face_mount"),
        "limb_kit": spec["parametric_shell_spec"].get("limb_kit"),
        "uses_part_graph": uses_pg,
        "compositional_catalog_size": len(COMPOSITIONAL_PART_BUILDERS),
        "compositional_part_counts": {
            "torso": len(pg.get("torso_parts", [])) if uses_pg else 0,
            "crest": len(pg.get("crest_parts", [])) if uses_pg else 0,
        },
        "blender_version": bpy.app.version_string,
        "build_time_ms": elapsed_ms,
        "preview_png": str(preview_png),
        "preview_bytes": preview_png.stat().st_size if preview_png.is_file() else 0,
        "qa_passed": qa_passed,
        "failures": all_failures,
        "shells": {
            "torso": torso_qa,
            "crest": crest_qa,
        },
    }
    qa_report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    print("=== OBJECT_SHELL_SYNTHESIS_REPORT ===")
    print(json.dumps(report, indent=2))
    if not qa_passed:
        sys.exit(1)


if __name__ == "__main__":
    main()
