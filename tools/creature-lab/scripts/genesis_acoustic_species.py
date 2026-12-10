#!/usr/bin/env python3
"""
SCANMON Live Claude Opus 5.5 Multi-Species Genesis + Bespoke Blender 5.2.3 LTS Shells
=================================================================================================
Proves Compounding Species Compounding Species Growth at live production scale on 3 brand-new iconic everyday
object archetypes:
  1. Vintage Brass Mechanical Pocket Watch (`metal_alloy`, horology escapement resonance)
  2. Acoustic Wooden Guitar (`organic_fibrous`, hollow spruce soundbox resonance)
  3. Studio Over-Ear Headphones (`composite_hybrid` / `metal_alloy`, dual acoustic/electric coils)

Modes:
  1. Host Python Mode (default - runs via `services/scanmon-gateway/.venv/bin/python`):
     - Reads `ANTHROPIC_API_KEY` quietly from env or gitignored `services/scanmon-gateway/.env`
       (NEVER prints, logs, echoes, or writes any API key!)
     - Invokes REAL `scanmon_gateway.domain.species_growth.route_and_compile_species` Branch 3
       (`FIRST_DISCOVERY_GENESIS`) with LIVE `OpusGenesisSynthesizer(model_id="claude-opus-5-5")`
     - Synthesizes bespoke sculpted Blender 5.2.3 LTS rigid Object-DNA `.glb` shells passing all
       6 round-trip QA gates (watertight manifold, <= 3500 tris, clean UV0 + COLOR_0, safe socket
       envelope, EEVEE turnaround preview, < 400 KB glTF 2.0 + SHA-256)
     - Strictly validates every blueprint & species template against Draft 2020-12 JSON Schemas
       (`schemas/creature_blueprint.v1.json`, `schemas/species_template.v1.json`), 1000-pt Budget
       (975..1000), 4-Law Counterplay Validator, and safe `^[a-z0-9_]{1,64}$` shell slugs
     - Copies all new `.glb` shells byte-identically (SHA-256 verified) into
       `client/godot-app/assets/creatures/shells/`
     - Composes a 3-row EEVEE visual inspection contact sheet at
       `tools/creature-lab/outputs/shells/wave5_shells_contact_sheet.png`
     - Saves validated blueprints + live Opus 5.5 telemetry into
       `client/godot-app/assets/fixtures/wave5_discovered_species.json`

  2. Blender Subprocess Mode (`--blender-synth` / `--blender-contact-sheet`):
     - Reuses `ShellBuilder`, `create_shell_material`, `export_single_shell_glb`,
       `render_shell_preview_png`, and `validate_exported_shell_roundtrip` from
       `synthesize_object_shell.py` while adding hero-grade bespoke sculptors for
       Pocket Watch, Acoustic Guitar, and Studio Over-Ear Headphones!
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
GATEWAY_DIR = REPO_ROOT / "services" / "scanmon-gateway"
GATEWAY_SRC = GATEWAY_DIR / "src"
SCHEMAS_DIR = REPO_ROOT / "schemas"
BLENDER_BIN = Path("/opt/homebrew/bin/blender")
SHELLS_OUT_DIR = REPO_ROOT / "tools" / "creature-lab" / "outputs" / "shells"
GODOT_SHELLS_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "creatures" / "shells"
WAVE5_FIXTURE_PATH = (
    REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "wave5_discovered_species.json"
)
EXISTING_DISCOVERED_PATH = (
    REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "discovered_species_v1.json"
)
CONTACT_SHEET_PATH = SHELLS_OUT_DIR / "wave5_shells_contact_sheet.png"

SAFE_SLUG_RE = re.compile(r"^[a-z0-9_]{1,64}$")


# =============================================================================
# PART A - BLENDER 5.2.3 LTS HERO SCULPTORS & CONTACT SHEET COMPOSER
# =============================================================================


def _run_blender_synth(spec_path: Path, out_dir: Path, hero_archetype: str) -> None:
    """Inside Blender 5.2.3 LTS: sculpt bespoke hero rigid shells + run full 6-Gate round-trip QA."""
    import bpy
    import bmesh
    from mathutils import Euler, Matrix, Vector

    if str(SCRIPT_DIR) not in sys.path:
        sys.path.insert(0, str(SCRIPT_DIR))
    import synthesize_object_shell as base_synth

    clamp = base_synth.clamp

    class Wave5ShellBuilder(base_synth.ShellBuilder):
        """Extends ShellBuilder with watertight torus, horology cogwheel, and figure-8 guitar body primitives."""

        def add_torus_solid(
            self,
            *,
            major_r: float,
            minor_r: float,
            n_major: int = 24,
            n_minor: int = 12,
            plane: str = "XY",
            oval_a: float = 1.0,
            oval_b: float = 1.0,
            loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
            rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
            accent: float = 0.48,
            specular: float = 0.5,
        ) -> None:
            """Analytic closed watertight manifold torus (zero parallel-transport twist)."""
            tmp = bmesh.new()
            rings: List[List[bmesh.types.BMVert]] = []
            for i in range(n_major):
                theta = (2.0 * math.pi * i) / n_major
                ct, st = math.cos(theta), math.sin(theta)
                # Point & outward radial normal on ovalized major loop in local XY
                cx = major_r * oval_a * ct
                cy = major_r * oval_b * st
                tx = -major_r * oval_a * st
                ty = major_r * oval_b * ct
                t_len = max(1e-6, math.hypot(tx, ty))
                # Outward normal in loop plane
                nx = ty / t_len
                ny = -tx / t_len
                ring: List[bmesh.types.BMVert] = []
                for j in range(n_minor):
                    phi = (2.0 * math.pi * j) / n_minor
                    cp, sp = math.cos(phi), math.sin(phi)
                    px = cx + nx * (minor_r * cp)
                    py = cy + ny * (minor_r * cp)
                    pz = minor_r * sp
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

        def add_cogwheel_solid(
            self,
            *,
            outer_r: float,
            root_r: float,
            thickness: float,
            n_teeth: int = 10,
            loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
            rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
            accent: float = 1.0,
            specular: float = 0.96,
        ) -> None:
            """Watertight extruded horology cogwheel gear with crisp square/trapezoid gear teeth."""
            tmp = bmesh.new()
            # 4 samples per tooth: root_lead, tip_lead, tip_trail, root_trail
            pts_2d: List[Tuple[float, float]] = []
            step = (2.0 * math.pi) / n_teeth
            for k in range(n_teeth):
                base_a = k * step
                for frac, rad in (
                    (0.08, root_r),
                    (0.24, outer_r),
                    (0.54, outer_r),
                    (0.70, root_r),
                ):
                    ang = base_a + frac * step
                    pts_2d.append((rad * math.cos(ang), rad * math.sin(ang)))

            n_ring = len(pts_2d)
            hz = thickness * 0.5
            bot_ring = [tmp.verts.new((x, y, -hz)) for x, y in pts_2d]
            top_ring = [tmp.verts.new((x, y, +hz)) for x, y in pts_2d]

            for i in range(n_ring):
                inext = (i + 1) % n_ring
                tmp.faces.new((bot_ring[i], bot_ring[inext], top_ring[inext], top_ring[i]))

            c_bot = tmp.verts.new((0.0, 0.0, -hz))
            c_top = tmp.verts.new((0.0, 0.0, +hz))
            for i in range(n_ring):
                inext = (i + 1) % n_ring
                tmp.faces.new((bot_ring[inext], bot_ring[i], c_bot))
                tmp.faces.new((top_ring[i], top_ring[inext], c_top))

            bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
            self._merge_tmp(tmp, loc=loc, rot_deg=rot_deg, accent=accent, specular=specular)

        @staticmethod
        def _sample_guitar_contour_xz(scale_xy: float = 1.0) -> List[Tuple[float, float]]:
            """C1-smooth classic concert/dreadnought acoustic guitar silhouette in XZ (48 perimeter pts)."""
            # Lower bout ellipse: center z=-0.058, rx=0.132, rz=0.092 (bottom at z=-0.150)
            # Waist pinch at z=+0.014, x=0.078
            # Upper bout ellipse: center z=+0.078, rx=0.102, rz=0.072 (top at z=+0.150)
            right_pts: List[Tuple[float, float]] = []
            # 1. Lower bout arc: angle from -pi/2 (bottom) to 0 (widest lower bout)
            n_lb = 8
            for i in range(n_lb):
                ang = -math.pi * 0.5 + (math.pi * 0.5) * ((i + 0.5) / n_lb)
                right_pts.append((0.132 * math.cos(ang), -0.058 + 0.092 * math.sin(ang)))
            # 2. Lower waist transition: z from -0.058 to +0.014 (cosine C1 blend)
            n_lw = 5
            for i in range(1, n_lw + 1):
                t = i / n_lw
                z = -0.058 + 0.072 * t
                x = 0.078 + (0.132 - 0.078) * 0.5 * (1.0 + math.cos(math.pi * t))
                right_pts.append((x, z))
            # 3. Upper waist transition: z from +0.014 to +0.078 (cosine C1 blend)
            n_uw = 5
            for i in range(1, n_uw + 1):
                t = i / n_uw
                z = 0.014 + 0.064 * t
                x = 0.078 + (0.102 - 0.078) * 0.5 * (1.0 - math.cos(math.pi * t))
                right_pts.append((x, z))
            # 4. Upper bout arc: angle from 0 (widest upper bout) to +pi/2 (top shoulder)
            n_ub = 7
            for i in range(1, n_ub + 1):
                ang = (math.pi * 0.5) * ((i - 0.35) / n_ub)
                right_pts.append((0.102 * math.cos(ang), 0.078 + 0.072 * math.sin(ang)))

            # Mirror cleanly across X=0 in reverse order for closed CCW loop
            contour = [(x * scale_xy, z * scale_xy) for (x, z) in right_pts]
            contour.extend([(-x * scale_xy, z * scale_xy) for (x, z) in reversed(right_pts)])
            return contour

        def add_guitar_body_solid(
            self,
            *,
            height: float = 0.30,
            depth: float = 0.086,
            n_contour: int = 50,
            loc: Tuple[float, float, float] = (0.0, 0.02, -0.01),
            accent: float = 0.0,
            specular: float = 0.38,
        ) -> None:
            """Watertight beveled C1-smooth acoustic guitar soundbox standing in XZ, thickness along Y."""
            contour_xz = self._sample_guitar_contour_xz(scale_xy=height / 0.30)

            # Extrude across 5 Y-slices with subtle arched top/back & crisp edge bevel!
            y_stations = [
                (-depth * 0.50, 0.93),  # beveled back edge
                (-depth * 0.42, 1.00),  # back rim shoulder
                (0.0, 1.012),           # mid rib (subtle arch)
                (+depth * 0.42, 1.00),  # soundboard rim shoulder
                (+depth * 0.50, 0.93),  # beveled soundboard edge
            ]
            tmp = bmesh.new()
            rings: List[List[bmesh.types.BMVert]] = []
            for y_pos, sc in y_stations:
                ring = [tmp.verts.new((x * sc, y_pos, z * sc)) for x, z in contour_xz]
                rings.append(ring)

            n_pts = len(contour_xz)
            for s_i in range(len(rings) - 1):
                r0, r1 = rings[s_i], rings[s_i + 1]
                for k in range(n_pts):
                    kn = (k + 1) % n_pts
                    tmp.faces.new((r0[k], r0[kn], r1[kn], r1[k]))

            # Subtle arched center caps back (-Y) and soundboard (+Y)
            c_back = tmp.verts.new((0.0, -depth * 0.53, 0.0))
            c_front = tmp.verts.new((0.0, +depth * 0.53, 0.0))
            for k in range(n_pts):
                kn = (k + 1) % n_pts
                tmp.faces.new((rings[0][kn], rings[0][k], c_back))
                tmp.faces.new((rings[-1][k], rings[-1][kn], c_front))

            bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
            self._merge_tmp(tmp, loc=loc, accent=accent, specular=specular)

        def add_guitar_binding_strip(
            self,
            *,
            height: float = 0.30,
            y_pos: float = 0.041,
            tube_r: float = 0.0052,
            n_contour: int = 50,
            loc: Tuple[float, float, float] = (0.0, 0.02, -0.01),
            accent: float = 0.48,
            specular: float = 0.55,
        ) -> None:
            """Closed purfling binding trim ring hugging the C1-smooth acoustic guitar soundboard."""
            contour_xz = self._sample_guitar_contour_xz(scale_xy=(height / 0.30) * 0.975)
            pts = [Vector((x + loc[0], y_pos + loc[1], z + loc[2])) for (x, z) in contour_xz]
            self.add_curved_tube(
                pts,
                [tube_r] * len(pts),
                n_seg=6,
                closed_loop=True,
                accent=accent,
                specular=specular,
            )

    def build_pocket_watch_hero(bevel_ratio: float) -> Tuple[Wave5ShellBuilder, Wave5ShellBuilder]:
        """Vintage Brass Mechanical Pocket Watch: circular beveled case, porcelain dial, 10:10 hands, exposed gears, crown & bow!"""
        torso = Wave5ShellBuilder()

        # 1. Turned circular vintage brass pocket watch hunter case (axis along Y; hero dial faces +Y)
        case_profile = [
            (0.072, -0.044),
            (0.118, -0.036),
            (0.142, -0.022),
            (0.148, -0.008),
            (0.148, +0.012),
            (0.140, +0.026),
            (0.126, +0.036),
        ]
        torso.add_lathe_solid(
            case_profile,
            n_seg=24,
            loc=(0.0, 0.024, -0.014),
            rot_deg=(-90.0, 0.0, 0.0),
            accent=0.0,
            specular=0.90,
            flute_amp=0.014,
            flute_freq=24,
        )

        # 2. Stepped gleaming brass bezel torus framing the watch dial face (+Y)
        torso.add_torus_solid(
            major_r=0.128,
            minor_r=0.015,
            n_major=22,
            n_minor=8,
            plane="XZ",
            loc=(0.0, 0.062, -0.014),
            accent=0.0,
            specular=0.98,
        )

        # 3. Crisp recessed porcelain-cream watch dial face plate (+Y, matte/satin ceramic enamel contrast!)
        dial_profile = [
            (0.116, 0.0),
            (0.116, 0.008),
            (0.112, 0.012),
        ]
        torso.add_lathe_solid(
            dial_profile,
            n_seg=24,
            loc=(0.0, 0.056, -0.014),
            rot_deg=(-90.0, 0.0, 0.0),
            accent=0.48,
            specular=0.22,
        )

        # 4. 12 raised metallic hour markers (bold batons at 12/3/6/9, sleek pips at intermediate hours)
        for hr in range(12):
            ang = math.radians(90.0 - hr * 30.0)
            is_cardinal = (hr % 3 == 0)
            r_mark = 0.094 if is_cardinal else 0.098
            mx = r_mark * math.cos(ang)
            mz = -0.014 + r_mark * math.sin(ang)
            bw = 0.012 if is_cardinal else 0.007
            bh = 0.024 if is_cardinal else 0.013
            torso.add_beveled_box(
                (bw, 0.010, bh),
                loc=(mx, 0.071, mz),
                rot_deg=(0.0, -hr * 30.0, 0.0),
                bevel_frac=0.22,
                segments=1,
                accent=1.0 if is_cardinal else 0.0,
                specular=0.96,
            )

        # 5. Exposed interlocking open-heart brass clockwork gears peeking on the lower-right dial!
        torso.add_cogwheel_solid(
            outer_r=0.044,
            root_r=0.032,
            thickness=0.012,
            n_teeth=10,
            loc=(0.036, 0.073, -0.046),
            rot_deg=(-90.0, 0.0, 0.0),
            accent=1.0,
            specular=0.98,
        )
        torso.add_cogwheel_solid(
            outer_r=0.028,
            root_r=0.020,
            thickness=0.012,
            n_teeth=8,
            loc=(-0.020, 0.072, -0.058),
            rot_deg=(-90.0, 18.0, 0.0),
            accent=0.0,
            specular=0.96,
        )

        # 6. Iconic sculpted 10:10 clock hands (tapered hour hand -> 10 o'clock, sleek minute hand -> 2 o'clock) + pinion boss!
        # Hour hand pointing toward 10 o'clock (~+150 deg from +X, i.e., -60 deg from +Z)
        torso.add_beveled_box(
            (0.012, 0.008, 0.068),
            loc=(-0.024, 0.080, 0.003),
            rot_deg=(0.0, 56.0, 0.0),
            bevel_frac=0.25,
            segments=1,
            accent=1.0,
            specular=0.98,
        )
        # Minute hand pointing toward 2 o'clock (~+30 deg from +X, i.e., +60 deg from +Z)
        torso.add_beveled_box(
            (0.009, 0.008, 0.094),
            loc=(0.034, 0.084, 0.009),
            rot_deg=(0.0, -58.0, 0.0),
            bevel_frac=0.25,
            segments=1,
            accent=1.0,
            specular=0.98,
        )
        # Central brass jewel pinion boss
        torso.add_lathe_solid(
            [(0.014, 0.0), (0.014, 0.012), (0.009, 0.018)],
            n_seg=12,
            loc=(0.0, 0.078, -0.014),
            rot_deg=(-90.0, 0.0, 0.0),
            accent=0.0,
            specular=0.98,
        )

        # 7. Ornate engraved caseback medallion & hinged hunter-lid knuckle (so -Y view is ALSO unmistakably a pocket watch!)
        torso.add_torus_solid(
            major_r=0.094,
            minor_r=0.010,
            n_major=22,
            n_minor=8,
            plane="XZ",
            loc=(0.0, -0.020, -0.014),
            accent=1.0,
            specular=0.96,
        )
        torso.add_cogwheel_solid(
            outer_r=0.056,
            root_r=0.044,
            thickness=0.010,
            n_teeth=12,
            loc=(0.0, -0.024, -0.014),
            rot_deg=(-90.0, 0.0, 0.0),
            accent=0.48,
            specular=0.88,
        )
        # Side hunter-case hinge barrel at 9 o'clock
        torso.add_lathe_solid(
            [(0.014, -0.032), (0.015, 0.0), (0.014, 0.032)],
            n_seg=10,
            loc=(-0.154, 0.024, -0.014),
            accent=0.0,
            specular=0.94,
        )

        # 8. Iconic 12 o'clock pocket-watch pendant neck + fluted onion winding crown + circular bow loop!
        crown_profile = [
            (0.022, 0.0),
            (0.018, 0.016),
            (0.030, 0.026),
            (0.036, 0.040),
            (0.032, 0.054),
            (0.018, 0.062),
        ]
        torso.add_lathe_solid(
            crown_profile,
            n_seg=18,
            loc=(0.0, 0.024, 0.130),
            accent=0.0,
            specular=0.98,
            flute_amp=0.055,
            flute_freq=16,
        )
        # Pendant bow ring arching cleanly over the winding crown
        torso.add_torus_solid(
            major_r=0.046,
            minor_r=0.0085,
            n_major=20,
            n_minor=8,
            plane="XZ",
            loc=(0.0, 0.024, 0.172),
            accent=1.0,
            specular=0.98,
        )

        # Head Crest: Pocket-Watch Winding Crown Spire + Arched Bow Ring + Twin Meshing Brass Gears!
        crest = Wave5ShellBuilder()
        # Stepped fluted brass onion winding crown
        crest.add_lathe_solid(
            [(0.034, 0.0), (0.028, 0.020), (0.042, 0.038), (0.044, 0.056), (0.026, 0.072)],
            n_seg=18,
            loc=(0.0, 0.0, 0.004),
            accent=0.0,
            specular=0.96,
            flute_amp=0.055,
            flute_freq=14,
        )
        # Signature arched watch bow ring crowning the stem
        crest.add_torus_solid(
            major_r=0.052,
            minor_r=0.010,
            n_major=20,
            n_minor=8,
            plane="XZ",
            loc=(0.0, 0.0, 0.088),
            accent=0.48,
            specular=0.28,
        )
        # Twin flanking interlocking brass balance gears
        for sx, rot_y in ((-1.0, 12.0), (1.0, -12.0)):
            crest.add_cogwheel_solid(
                outer_r=0.038,
                root_r=0.028,
                thickness=0.016,
                n_teeth=10,
                loc=(sx * 0.062, 0.004, 0.038),
                rot_deg=(-90.0, rot_y, 0.0),
                accent=1.0,
                specular=0.98,
            )
        return torso, crest

    def build_acoustic_guitar_hero(bevel_ratio: float) -> Tuple[Wave5ShellBuilder, Wave5ShellBuilder]:
        """Acoustic Wooden Guitar: figure-8 spruce soundbox, recessed soundhole & rosette, pickguard, bridge, 6 bronze strings & 6-peg headstock crest!"""
        torso = Wave5ShellBuilder()

        # 1. Iconic figure-8 hourglass wooden acoustic guitar soundbox
        torso.add_guitar_body_solid(
            height=0.292,
            depth=0.086,
            n_contour=36,
            loc=(0.0, 0.020, -0.022),
            accent=0.0,
            specular=0.34,
        )

        # 2. Crisp ivory purfling binding rim around front soundboard edge
        torso.add_guitar_binding_strip(
            height=0.292,
            y_pos=0.041,
            tube_r=0.0052,
            n_contour=32,
            loc=(0.0, 0.020, -0.022),
            accent=0.48,
            specular=0.52,
        )

        # 3. Recessed dark soundhole disc + inlaid ornate concentric rosette ring (+Y face)
        torso.add_lathe_solid(
            [(0.044, 0.0), (0.044, 0.006), (0.041, 0.009)],
            n_seg=22,
            loc=(0.0, 0.061, 0.018),
            rot_deg=(-90.0, 0.0, 0.0),
            accent=0.48,
            specular=0.10,
        )
        torso.add_torus_solid(
            major_r=0.049,
            minor_r=0.0065,
            n_major=24,
            n_minor=8,
            plane="XZ",
            loc=(0.0, 0.066, 0.018),
            accent=1.0,
            specular=0.88,
        )

        # 4. Sculpted teardrop pickguard nestled cleanly to lower-right of soundhole
        pg_stations = [
            (Vector((0.044, 0.068, 0.044)), 0.014, 0.004, 2.2),
            (Vector((0.068, 0.068, 0.010)), 0.024, 0.004, 2.4),
            (Vector((0.072, 0.068, -0.032)), 0.028, 0.004, 2.5),
            (Vector((0.048, 0.068, -0.064)), 0.016, 0.004, 2.2),
        ]
        torso.add_loft_solid(pg_stations, axis="Z", n_seg=10, accent=0.48, specular=0.68)

        # 5. Raised rosewood acoustic bridge + angled ivory saddle bar + 6 gleaming bridge pins!
        torso.add_beveled_box(
            (0.096, 0.014, 0.026),
            loc=(0.0, 0.068, -0.082),
            bevel_frac=0.22,
            segments=1,
            accent=0.48,
            specular=0.30,
        )
        torso.add_beveled_box(
            (0.066, 0.009, 0.006),
            loc=(0.0, 0.077, -0.077),
            rot_deg=(0.0, 4.0, 0.0),
            bevel_frac=0.20,
            segments=1,
            accent=1.0,
            specular=0.82,
        )

        # 6. Fretted rosewood neck & heel rising from the upper bout (+Z) with 5 metallic fret bars!
        torso.add_beveled_box(
            (0.048, 0.036, 0.118),
            loc=(0.0, 0.052, 0.138),
            bevel_frac=0.18,
            segments=1,
            accent=0.48,
            specular=0.24,
        )
        # Continuous rosewood fingerboard hugging the neck & upper bout right down to soundhole rim
        torso.add_beveled_box(
            (0.050, 0.010, 0.136),
            loc=(0.0, 0.069, 0.132),
            bevel_frac=0.16,
            segments=1,
            accent=0.48,
            specular=0.20,
        )
        for fi in range(6):
            fz = 0.074 + fi * 0.022
            torso.add_beveled_box(
                (0.050, 0.005, 0.004),
                loc=(0.0, 0.075, fz),
                bevel_frac=0.20,
                segments=1,
                accent=1.0,
                specular=0.96,
            )

        # 7. SIX TAUT BRONZE GUITAR STRINGS spanning from bridge saddle across soundhole up the neck!
        for si in range(6):
            sx = -0.019 + si * 0.0076
            str_r = 0.0024 - si * 0.00018  # slightly thicker low-E to thinner high-E!
            torso.add_curved_tube(
                [
                    Vector((sx, 0.080, -0.077)),
                    Vector((sx, 0.079, 0.018)),
                    Vector((sx * 0.88, 0.079, 0.194)),
                ],
                [str_r, str_r, str_r],
                n_seg=6,
                accent=1.0,
                specular=0.98,
            )

        # 8. Acoustic back center bookmatch strip (-Y) & turned brass end-pin at tailblock
        torso.add_beveled_box(
            (0.014, 0.008, 0.258),
            loc=(0.0, -0.026, -0.022),
            bevel_frac=0.20,
            segments=1,
            accent=1.0,
            specular=0.72,
        )
        torso.add_lathe_solid(
            [(0.010, 0.0), (0.011, 0.010), (0.007, 0.015)],
            n_seg=10,
            loc=(0.0, 0.020, -0.170),
            rot_deg=(180.0, 0.0, 0.0),
            accent=1.0,
            specular=0.96,
        )

        # Head Crest: Classic Angled Rosewood Guitar Headstock + Ivory Nut + 6 Brass Tuning Pegs (3L / 3R)!
        crest = Wave5ShellBuilder()
        # Slightly swept tapered acoustic headstock paddle
        hs_stations = [
            (Vector((0.0, 0.0, 0.002)), 0.026, 0.012, 3.2),
            (Vector((0.0, 0.008, 0.042)), 0.036, 0.012, 3.4),
            (Vector((0.0, 0.018, 0.092)), 0.040, 0.012, 3.4),
            (Vector((0.0, 0.024, 0.128)), 0.034, 0.011, 3.0),
        ]
        crest.add_loft_solid(hs_stations, axis="Z", n_seg=12, accent=0.0, specular=0.34)
        # Ivory nut bar at base & pearl vertical inlay stripe on headstock front
        crest.add_beveled_box(
            (0.054, 0.016, 0.010),
            loc=(0.0, -0.004, 0.012),
            bevel_frac=0.20,
            segments=1,
            accent=0.48,
            specular=0.62,
        )
        crest.add_beveled_box(
            (0.010, 0.006, 0.072),
            loc=(0.0, 0.002, 0.078),
            rot_deg=(-11.0, 0.0, 0.0),
            bevel_frac=0.20,
            segments=1,
            accent=1.0,
            specular=0.92,
        )
        # 6 sculpted brass tuning machines (3 left + 3 right) with posts & paddle wing keys!
        for sx in (-1.0, 1.0):
            for zi, yi in ((0.038, 0.008), (0.072, 0.014), (0.106, 0.021)):
                # Turned shaft
                crest.add_lathe_solid(
                    [(0.006, 0.0), (0.006, 0.024), (0.005, 0.028)],
                    n_seg=8,
                    loc=(sx * 0.035, yi, zi),
                    rot_deg=(0.0, sx * 90.0, 0.0),
                    accent=1.0,
                    specular=0.96,
                )
                # Iconic oval brass tuning button wing
                crest.add_beveled_box(
                    (0.016, 0.010, 0.020),
                    loc=(sx * 0.064, yi, zi),
                    bevel_frac=0.30,
                    segments=1,
                    accent=1.0,
                    specular=0.98,
                )
        return torso, crest

    def build_studio_headphones_hero(bevel_ratio: float) -> Tuple[Wave5ShellBuilder, Wave5ShellBuilder]:
        """Studio Over-Ear Headphones: plush toroidal memory-foam earcups, stepped driver shells, articulated yokes, padded headband & TRS jack crest!"""
        torso = Wave5ShellBuilder()

        # 1. Left & Right Plush Over-Ear Studio Earcups (toroidal leatherette cushions + stepped driver cans!)
        for sx in (-1.0, 1.0):
            # Plump ovalized memory-foam over-ear cushion donut (matte low-specular leatherette!)
            torso.add_torus_solid(
                major_r=0.064,
                minor_r=0.024,
                n_major=22,
                n_minor=10,
                plane="YZ",
                oval_a=0.88,
                oval_b=1.18,
                loc=(sx * 0.088, 0.022, -0.026),
                accent=0.48,
                specular=0.14,
            )
            # Inner dark acoustic driver grille plate recessed inside cushion
            torso.add_lathe_solid(
                [(0.056, 0.0), (0.056, 0.010)],
                n_seg=18,
                loc=(sx * 0.096, 0.022, -0.026),
                rot_deg=(0.0, sx * 90.0, 0.0),
                scale=(1.16, 0.88, 1.0),
                accent=0.0,
                specular=0.22,
            )
            # Outer stepped ovalized studio monitor acoustic housing shell
            can_profile = [
                (0.072, 0.0),
                (0.076, 0.018),
                (0.068, 0.044),
                (0.054, 0.058),
                (0.040, 0.064),
            ]
            torso.add_lathe_solid(
                can_profile,
                n_seg=20,
                loc=(sx * 0.104, 0.022, -0.026),
                rot_deg=(0.0, sx * 90.0, 0.0),
                scale=(1.16, 0.88, 1.0),
                accent=0.0,
                specular=0.52,
            )
            # Gleaming brushed-metal driver bezel trim ring & concentric coil medallion on outer face!
            torso.add_torus_solid(
                major_r=0.046,
                minor_r=0.007,
                n_major=20,
                n_minor=8,
                plane="YZ",
                oval_a=0.88,
                oval_b=1.14,
                loc=(sx * 0.160, 0.022, -0.026),
                accent=1.0,
                specular=0.98,
            )
            torso.add_lathe_solid(
                [(0.032, 0.0), (0.034, 0.010), (0.024, 0.016)],
                n_seg=16,
                loc=(sx * 0.162, 0.022, -0.026),
                rot_deg=(0.0, sx * 90.0, 0.0),
                accent=1.0,
                specular=0.98,
                flute_amp=0.03,
                flute_freq=14,
            )

            # Articulated U-shaped brushed-metal swivel yoke grasping front/rear of earcup up to headband slider!
            for sy in (-1.0, 1.0):
                yoke_pts = [
                    Vector((sx * 0.128, 0.022 + sy * 0.066, -0.026)),
                    Vector((sx * 0.146, 0.022 + sy * 0.062, 0.026)),
                    Vector((sx * 0.138, 0.022 + sy * 0.024, 0.068)),
                    Vector((sx * 0.126, 0.022 + sy * 0.011, 0.088)),
                ]
                torso.add_curved_tube(
                    yoke_pts,
                    [0.0085, 0.009, 0.009, 0.010],
                    n_seg=8,
                    accent=1.0,
                    specular=0.94,
                )
            # Metallic slider block hinge housing
            torso.add_beveled_box(
                (0.026, 0.046, 0.034),
                loc=(sx * 0.126, 0.022, 0.094),
                rot_deg=(0.0, sx * 16.0, 0.0),
                bevel_frac=0.22,
                segments=1,
                accent=1.0,
                specular=0.94,
            )

        # 2. Wide Sculpted Padded Studio Headband Arch (outer leatherette spring steel + underside foam cushion!)
        n_band = 13
        band_outer_pts: List[Vector] = []
        band_inner_pts: List[Vector] = []
        for i in range(n_band):
            ang = math.radians(164.0 - (148.0 * i) / (n_band - 1))  # left -> crown -> right
            bx = 0.132 * math.cos(ang)
            bz = 0.072 + 0.114 * math.sin(ang)
            band_outer_pts.append(Vector((bx, 0.022, bz)))
            band_inner_pts.append(Vector((bx * 0.89, 0.022, 0.072 + 0.096 * math.sin(ang))))

        # Build wide flat-oval band via lofting rotated stations or dual-rail sculpted tubes
        # Sculpted wide spring-steel outer headband crown (triple-rib fused silhouette read)
        torso.add_curved_tube(
            band_outer_pts,
            [0.018 + 0.006 * math.sin(math.pi * i / (n_band - 1)) for i in range(n_band)],
            n_seg=10,
            accent=0.0,
            specular=0.42,
        )
        # Flanking stitched side rails widening the studio headband cleanly (strictly offset from central radius 0.018)
        for sy_off in (-0.0155, 0.0155):
            rail_pts = [Vector((p.x, p.y + sy_off, p.z + 0.0012)) for p in band_outer_pts]
            torso.add_curved_tube(
                rail_pts,
                [0.012 + 0.004 * math.sin(math.pi * i / (n_band - 1)) for i in range(n_band)],
                n_seg=8,
                accent=0.0,
                specular=0.36,
            )
        # Thick plush underside head-cushion pad along inner arch (matte memory-foam contrast!)
        torso.add_curved_tube(
            band_inner_pts[2:-2],
            [0.016, 0.020, 0.022, 0.023, 0.023, 0.022, 0.020, 0.016, 0.015],
            n_seg=8,
            accent=0.48,
            specular=0.14,
        )

        # 3. Studio Audio Strain-Relief Boot & Coiled Jack Collar at bottom of left earcup
        torso.add_lathe_solid(
            [(0.014, 0.0), (0.012, -0.018), (0.008, -0.036), (0.006, -0.052)],
            n_seg=10,
            loc=(-0.122, 0.022, -0.104),
            rot_deg=(0.0, -14.0, 0.0),
            accent=1.0,
            specular=0.92,
        )

        # Head Crest: Studio Headband Crown Arch + Mini Dual Acoustic Cans + Gold 6.35mm TRS Plug Spire!
        crest = Wave5ShellBuilder()
        c_pts = [
            Vector((-0.074, 0.0, 0.018)),
            Vector((-0.062, 0.0, 0.072)),
            Vector((-0.028, 0.0, 0.102)),
            Vector((0.0, 0.0, 0.110)),
            Vector((0.028, 0.0, 0.102)),
            Vector((0.062, 0.0, 0.072)),
            Vector((0.074, 0.0, 0.018)),
        ]
        crest.add_curved_tube(c_pts, [0.014, 0.017, 0.020, 0.022, 0.020, 0.017, 0.014], n_seg=10, accent=0.0, specular=0.48)
        # Soft underside crown cushion strip
        crest.add_curved_tube(
            [Vector((-0.044, 0.0, 0.078)), Vector((0.0, 0.0, 0.094)), Vector((0.044, 0.0, 0.078))],
            [0.013, 0.016, 0.013],
            n_seg=8,
            accent=0.48,
            specular=0.16,
        )
        # Twin sculpted mini side ear-monitor caps
        for sx in (-1.0, 1.0):
            crest.add_lathe_solid(
                [(0.028, 0.0), (0.030, 0.014), (0.022, 0.022)],
                n_seg=14,
                loc=(sx * 0.068, 0.0, 0.028),
                rot_deg=(0.0, sx * 90.0, 0.0),
                accent=1.0,
                specular=0.98,
            )
        # Central raised studio acoustic equalizer bar + gleaming gold 6.35mm TRS audio plug finial
        crest.add_beveled_box(
            (0.056, 0.026, 0.022),
            loc=(0.0, 0.0, 0.124),
            bevel_frac=0.22,
            segments=1,
            accent=0.48,
            specular=0.82,
        )
        crest.add_lathe_solid(
            [(0.009, 0.0), (0.009, 0.020), (0.006, 0.024), (0.008, 0.036), (0.003, 0.044)],
            n_seg=10,
            loc=(0.0, 0.0, 0.134),
            accent=1.0,
            specular=0.98,
        )
        return torso, crest

    t0 = time.perf_counter()
    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    slug = str(spec["species_slug"])
    ps = spec["parametric_shell_spec"]
    bevel_ratio = float(ps.get("bevel_ratio", 0.14))
    ws = float(ps.get("torso_width_scale", 1.0))
    hs = float(ps.get("torso_height_scale", 1.0))
    ds = float(ps.get("torso_depth_scale", 1.0))

    bpy.ops.wm.read_factory_settings(use_empty=True)

    if hero_archetype == "pocket_watch":
        torso_b, crest_b = build_pocket_watch_hero(bevel_ratio)
    elif hero_archetype == "acoustic_guitar":
        torso_b, crest_b = build_acoustic_guitar_hero(bevel_ratio)
    elif hero_archetype == "studio_headphones":
        torso_b, crest_b = build_studio_headphones_hero(bevel_ratio)
    else:
        raise ValueError(f"Unknown hero_archetype: {hero_archetype}")

    torso_obj = torso_b.finalize_to_mesh_object(
        name="TorsoShell",
        socket_slot="torso",
        width_scale=clamp(ws, 0.88, 1.16),
        height_scale=clamp(hs, 0.88, 1.16),
        depth_scale=clamp(ds, 0.88, 1.16),
    )
    crest_obj = crest_b.finalize_to_mesh_object(
        name="HeadCrest",
        socket_slot="crest",
        width_scale=clamp(0.5 + 0.5 * ws, 0.86, 1.14),
        height_scale=clamp(0.5 + 0.5 * hs, 0.86, 1.14),
        depth_scale=clamp(0.5 + 0.5 * ds, 0.86, 1.14),
    )

    shell_mat = base_synth.create_shell_material(spec)
    torso_obj.data.materials.append(shell_mat)
    crest_obj.data.materials.append(shell_mat)

    out_dir.mkdir(parents=True, exist_ok=True)
    torso_glb = out_dir / f"{slug}_torso.glb"
    crest_glb = out_dir / f"{slug}_crest.glb"
    preview_png = out_dir / f"{slug}_preview.png"
    qa_report_path = out_dir / f"{slug}_qa_report.json"

    base_synth.export_single_shell_glb(torso_obj, torso_glb)
    base_synth.export_single_shell_glb(crest_obj, crest_glb)
    base_synth.render_shell_preview_png(torso_obj, crest_obj, preview_png, tile_res=512)

    torso_qa = base_synth.validate_exported_shell_roundtrip(torso_glb, "torso")
    crest_qa = base_synth.validate_exported_shell_roundtrip(crest_glb, "crest")

    all_failures = list(torso_qa["failures"]) + list(crest_qa["failures"])
    if not preview_png.is_file() or preview_png.stat().st_size < 4096:
        all_failures.append("GATE5_PREVIEW_PNG_MISSING_OR_EMPTY")

    qa_passed = len(all_failures) == 0
    elapsed_ms = round((time.perf_counter() - t0) * 1000.0, 1)

    report = {
        "schema_version": "scanmon.shell_qa.v1",
        "species_id": spec.get("species_id", f"species_{slug}"),
        "species_slug": slug,
        "display_name": spec.get("display_name", slug.title()),
        "hero_archetype": hero_archetype,
        "archetype_motif": ps.get("archetype_motif", "generic_sculpted_carapace"),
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
    print("=== WAVE5_OBJECT_SHELL_SYNTHESIS_REPORT ===")
    print(json.dumps(report, indent=2))
    if not qa_passed:
        sys.exit(1)


def _run_blender_contact_sheet(preview_paths: List[Path], out_png: Path) -> None:
    """Inside Blender 5.2.3 LTS: stack all 3 species 1024x512 EEVEE previews into a 1024x1536 sheet."""
    import bpy
    import numpy as np

    bpy.ops.wm.read_factory_settings(use_empty=True)
    rows: List[np.ndarray] = []
    width = 1024
    tile_h = 512
    for p in preview_paths:
        img = bpy.data.images.load(str(p))
        w, h = img.size[0], img.size[1]
        arr = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        bpy.data.images.remove(img)
        rows.append(arr.reshape((h, w, 4)))
        width = w
        tile_h = h

    # Blender image buffers are bottom-up (row 0 = bottom), so reverse order for top-to-bottom layout:
    # Top row = Pocket Watch (rows[0]), Middle row = Acoustic Guitar (rows[1]), Bottom = Headphones (rows[2])
    n_rows = len(rows)
    sep_px = 6
    total_h = n_rows * tile_h + (n_rows - 1) * sep_px
    sheet = np.zeros((total_h, width, 4), dtype=np.float32)
    sheet[:, :, :3] = 0.08
    sheet[:, :, 3] = 1.0

    for idx, row_arr in enumerate(reversed(rows)):
        y0 = idx * (tile_h + sep_px)
        sheet[y0 : y0 + tile_h, :, :] = row_arr

    out_img = bpy.data.images.new("Wave5ContactSheet", width=width, height=total_h, alpha=True)
    out_img.pixels.foreach_set(sheet.ravel())
    out_img.filepath_raw = str(out_png)
    out_img.file_format = "PNG"
    out_img.save()
    bpy.data.images.remove(out_img)
    print(f"CONTACT_SHEET_WRITTEN: {out_png} ({width}x{total_h}, {out_png.stat().st_size} bytes)")


# =============================================================================
# PART B - HOST PYTHON ORCHESTRATION (LIVE OPUS 5.5 + Compounding Species + VALIDATION)
# =============================================================================


def _load_anthropic_key_silently() -> str:
    """Read ANTHROPIC_API_KEY from env or gitignored services/scanmon-gateway/.env WITHOUT ever logging it."""
    key = os.getenv("ANTHROPIC_API_KEY", "").strip()
    if key:
        return key
    env_path = GATEWAY_DIR / ".env"
    if env_path.is_file():
        for raw_line in env_path.read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            if k.strip() == "ANTHROPIC_API_KEY":
                cleaned = v.strip().strip('"').strip("'").strip()
                if cleaned:
                    return cleaned
    raise RuntimeError(
        "ANTHROPIC_API_KEY not found in environment or services/scanmon-gateway/.env"
    )


def _run_host_genesis() -> None:
    import asyncio
    import jsonschema
    from referencing import Registry, Resource

    if str(GATEWAY_SRC) not in sys.path:
        sys.path.insert(0, str(GATEWAY_SRC))

    from scanmon_gateway.domain.ability_validator import validate_ability_dag
    from scanmon_gateway.domain.models import (
        AxisEstimate,
        InferredProperties,
        IntegrityAttestation,
        LabColorEntry,
        MaterialFamily,
        MaterialFamilyDist,
        ObservedCues,
        PhysicalAxes,
        PhysicalIR,
        PipelineVersions,
        ProceduralMotif,
        ScaleCues,
        SilhouetteCues,
        SurfaceAppearance,
        TopologyObservation,
        TopologyTag,
    )
    from scanmon_gateway.domain.species_growth import (
        ShellArtifactInfo,
        ShellSynthesisOutput,
        route_and_compile_species,
    )
    from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
    from scanmon_gateway.storage.growth_repo import GrowthRepository
    from scanmon_gateway.storage.uuidv7 import utc_now_iso

    def build_validators() -> Tuple[jsonschema.Draft202012Validator, jsonschema.Draft202012Validator]:
        resources = []
        for p in sorted(SCHEMAS_DIR.glob("*.json")):
            data = json.loads(p.read_text(encoding="utf-8"))
            sid = data.get("$id")
            if sid:
                resources.append((sid, Resource.from_contents(data)))
        reg = Registry().with_resources(resources)
        bp_schema = json.loads((SCHEMAS_DIR / "creature_blueprint.v1.json").read_text(encoding="utf-8"))
        tpl_schema = json.loads((SCHEMAS_DIR / "species_template.v1.json").read_text(encoding="utf-8"))
        jsonschema.Draft202012Validator.check_schema(bp_schema)
        jsonschema.Draft202012Validator.check_schema(tpl_schema)
        return (
            jsonschema.Draft202012Validator(bp_schema, registry=reg),
            jsonschema.Draft202012Validator(tpl_schema, registry=reg),
        )

    def make_physical_ir(
        *,
        scan_id: str,
        category: str,
        mat_dist: Dict[str, float],
        topologies: List[Tuple[TopologyTag, float]],
        axes: Dict[str, float],
        palette: List[Tuple[float, float, float, float]],
        patina: List[str],
        pattern_kind: str,
        specular: float,
        roughness: float,
        aspect_ratio: float,
        solidity: float,
        symmetry: float,
        longest_cm: float,
    ) -> PhysicalIR:
        pdq = hashlib.sha256(f"wave5:{scan_id}:{category}".encode("utf-8")).hexdigest()

        def ax(name: str) -> AxisEstimate:
            v = axes[name]
            return AxisEstimate(
                value=v,
                ci=(max(0.0, round(v - 0.06, 4)), min(1.0, round(v + 0.06, 4))),
                confidence=0.92,
                evidence_basis="observed_visual",
                cues=[topologies[0][0]],
            )

        return PhysicalIR(
            scan_id=scan_id,
            pipeline_versions=PipelineVersions(
                vision_extractor="claude-haiku-5-5-wave5-ir",
                prompt_version="physical_ir_v1.2",
                calibrator="eb_calibrator_v1",
            ),
            integrity_attestation=IntegrityAttestation(
                on_device_privacy_passed=True,
                safety_verdict="safe",
                ip_risk_level="none",
                screen_recapture_risk=0.01,
                sensor_depth_available=True,
                pdq_hash_hex=pdq,
                origin_h3_cell=None,
            ),
            observed=ObservedCues(
                object_category_generic=category,
                silhouette=SilhouetteCues(
                    aspect_ratio=aspect_ratio,
                    solidity=solidity,
                    symmetry_score=symmetry,
                ),
                structural_topology=[
                    TopologyObservation(tag=t, confidence=c) for t, c in topologies
                ],
                surface_appearance=SurfaceAppearance(
                    specular_proxy=specular,
                    micro_roughness_proxy=roughness,
                    translucency_class="opaque",
                    patina_wear_cues=patina,  # type: ignore[arg-type]
                ),
                palette_cielab=[
                    LabColorEntry(L=L, a=a, b=b, area_weight=w) for L, a, b, w in palette
                ],
                procedural_motif=ProceduralMotif(
                    pattern_kind=pattern_kind,  # type: ignore[arg-type]
                    stripe_freq=0.35,
                    speckle_density=0.18,
                    weave_scale=0.16,
                    wear_intensity=0.22,
                ),
                scale_cues=ScaleCues(
                    estimated_longest_axis_cm=longest_cm,
                    scale_confidence=0.94,
                    reference_basis="depth_sensor_fused",
                ),
            ),
            inferred=InferredProperties(
                material_family_dist=MaterialFamilyDist(**mat_dist),
                physical_axes=PhysicalAxes(
                    rigidity=ax("rigidity"),
                    elasticity=ax("elasticity"),
                    inertia_mass=ax("inertia_mass"),
                    conductivity=ax("conductivity"),
                    thermal_responsiveness=ax("thermal_responsiveness"),
                    optical_reflectivity=ax("optical_reflectivity"),
                    acoustic_resonance=ax("acoustic_resonance"),
                ),
            ),
            unknown_flags=[],
        )

    def make_wave5_blender_synthesizer(hero_archetype: str):
        """Callback passed into `route_and_compile_species` invoking our bespoke Blender 5.2 hero sculptors."""

        def _synth(spec_payload: Dict[str, Any], target_dir: Path) -> ShellSynthesisOutput:
            out_dir = target_dir.resolve()
            out_dir.mkdir(parents=True, exist_ok=True)
            slug = str(spec_payload["species_slug"])
            if not SAFE_SLUG_RE.match(slug):
                raise ValueError(f"Unsafe species slug for shell synthesis: {slug!r}")

            with tempfile.NamedTemporaryFile(
                mode="w",
                suffix=".json",
                prefix=f"wave5_shell_spec_{slug}_",
                delete=False,
                encoding="utf-8",
            ) as tf:
                json.dump(spec_payload, tf, indent=2, sort_keys=True)
                spec_path = Path(tf.name)

            try:
                cmd = [
                    str(BLENDER_BIN),
                    "--background",
                    "--python-exit-code",
                    "1",
                    "--python",
                    str(Path(__file__).resolve()),
                    "--",
                    "--blender-synth",
                    "--spec",
                    str(spec_path),
                    "--out",
                    str(out_dir),
                    "--hero-archetype",
                    hero_archetype,
                ]
                proc = subprocess.run(
                    cmd,
                    capture_output=True,
                    text=True,
                    timeout=150.0,
                    check=False,
                )
                if proc.returncode != 0:
                    raise RuntimeError(
                        f"Blender shell synthesis failed for {slug} ({hero_archetype}, exit={proc.returncode}):\n"
                        f"STDOUT:\n{proc.stdout[-1200:]}\nSTDERR:\n{proc.stderr[-1200:]}"
                    )
            finally:
                spec_path.unlink(missing_ok=True)

            qa_report_path = out_dir / f"{slug}_qa_report.json"
            if not qa_report_path.is_file():
                raise RuntimeError(f"Missing QA report: {qa_report_path}")
            qa_report = json.loads(qa_report_path.read_text(encoding="utf-8"))
            if not qa_report.get("qa_passed", False):
                raise RuntimeError(f"Rigid Shell QA failed for {slug}: {qa_report.get('failures')}")

            def _to_info(slot: str) -> ShellArtifactInfo:
                entry = qa_report["shells"][slot]
                fpath = Path(entry["glb_path"]).resolve()
                try:
                    rel = str(fpath.relative_to(REPO_ROOT))
                except ValueError:
                    rel = f"tools/creature-lab/outputs/shells/{fpath.name}"
                return ShellArtifactInfo(
                    socket_slot=slot,  # type: ignore[arg-type]
                    shell_id=f"shell:{slug}_{slot}",
                    shell_sha256=str(entry["sha256"]),
                    file_path=fpath,
                    file_relpath=rel,
                    tri_count=int(entry["tri_count"]),
                    byte_size=int(entry["byte_size"]),
                    qa_passed=bool(entry["qa_passed"]),
                )

            preview_raw = qa_report.get("preview_png")
            preview_path = Path(preview_raw).resolve() if preview_raw else None
            return ShellSynthesisOutput(
                species_slug=slug,
                torso=_to_info("torso"),
                crest=_to_info("crest"),
                preview_png=preview_path,
                qa_report_path=qa_report_path,
                qa_report=qa_report,
                synthesis_ms=int(round(float(qa_report.get("build_time_ms", 0.0)))),
            )

        return _synth

    # 3 Completely Unseen Everyday Object Archetypes for Live Opus 5.5 Genesis
    wave5_specs: List[Dict[str, Any]] = [
        {
            "fixture_key": "genesis_brass_pocket_watch",
            "hero_archetype": "pocket_watch",
            "pioneer_player_id": "pioneer_arthur",
            "city_home": "london_soho",
            "ir": make_physical_ir(
                scan_id="scan_wave5_brass_pocket_watch_01",
                category="vintage brass mechanical pocket watch with dial, gears, and bow crown",
                mat_dist={
                    "ceramic_mineral": 0.06,
                    "metal_alloy": 0.78,
                    "glass_crystalline": 0.12,
                    "polymer_plastic": 0.01,
                    "elastomer_rubber": 0.01,
                    "organic_fibrous": 0.01,
                    "composite_hybrid": 0.01,
                },
                topologies=[
                    ("articulated_hinged", 0.94),
                    ("hollow_bell_dome", 0.86),
                    ("looped_handle", 0.84),
                ],
                axes={
                    "rigidity": 0.88,
                    "elasticity": 0.56,
                    "inertia_mass": 0.64,
                    "conductivity": 0.86,
                    "thermal_responsiveness": 0.78,
                    "optical_reflectivity": 0.82,
                    "acoustic_resonance": 0.90,
                },
                palette=[
                    (66.0, 10.0, 44.0, 0.52),   # burnished antique gold-brass case
                    (90.0, 1.0, 8.0, 0.28),     # porcelain-ivory watch dial
                    (34.0, 8.0, -34.0, 0.12),   # blued-steel horology hands & jewel
                    (40.0, 10.0, 24.0, 0.08),   # aged bronze gear train
                ],
                patina=["brushed_grain", "verdigris_oxidation"],
                pattern_kind="banded",
                specular=0.84,
                roughness=0.26,
                aspect_ratio=1.08,
                solidity=0.88,
                symmetry=0.92,
                longest_cm=7.2,
            ),
        },
        {
            "fixture_key": "genesis_acoustic_wooden_guitar",
            "hero_archetype": "acoustic_guitar",
            "pioneer_player_id": "pioneer_priya",
            "city_home": "london_soho",
            "ir": make_physical_ir(
                scan_id="scan_wave5_acoustic_wooden_guitar_02",
                category="acoustic wooden spruce guitar with hollow soundbox and bronze strings",
                mat_dist={
                    "ceramic_mineral": 0.01,
                    "metal_alloy": 0.14,
                    "glass_crystalline": 0.01,
                    "polymer_plastic": 0.02,
                    "elastomer_rubber": 0.01,
                    "organic_fibrous": 0.79,
                    "composite_hybrid": 0.02,
                },
                topologies=[
                    ("hollow_vessel", 0.96),
                    ("stringed", 0.96),
                    ("elongated_filament", 0.84),
                ],
                axes={
                    "rigidity": 0.72,
                    "elasticity": 0.64,
                    "inertia_mass": 0.46,
                    "conductivity": 0.22,
                    "thermal_responsiveness": 0.36,
                    "optical_reflectivity": 0.44,
                    "acoustic_resonance": 0.96,
                },
                palette=[
                    (64.0, 16.0, 42.0, 0.50),   # golden honey Sitka spruce soundboard
                    (34.0, 18.0, 22.0, 0.28),   # rich rosewood & mahogany body sides
                    (74.0, 8.0, 38.0, 0.12),    # gleaming phosphor-bronze strings & pegs
                    (88.0, 2.0, 12.0, 0.10),    # ivory binding & bridge saddle
                ],
                patina=["brushed_grain", "surface_scratches"],
                pattern_kind="ribbed",
                specular=0.46,
                roughness=0.52,
                aspect_ratio=1.55,
                solidity=0.76,
                symmetry=0.90,
                longest_cm=102.0,
            ),
        },
        {
            "fixture_key": "genesis_studio_over_ear_headphones",
            "hero_archetype": "studio_headphones",
            "pioneer_player_id": "pioneer_kenji",
            "city_home": "tokyo_shibuya",
            "ir": make_physical_ir(
                scan_id="scan_wave5_studio_headphones_03",
                category="studio over-ear headphones with cushioned earcups and dual driver coils",
                mat_dist={
                    "ceramic_mineral": 0.01,
                    "metal_alloy": 0.32,
                    "glass_crystalline": 0.01,
                    "polymer_plastic": 0.14,
                    "elastomer_rubber": 0.06,
                    "organic_fibrous": 0.02,
                    "composite_hybrid": 0.44,
                },
                topologies=[
                    ("helical_coiled", 0.88),
                    ("soft_cushioned", 0.92),
                    ("hollow_bell_dome", 0.84),
                ],
                axes={
                    "rigidity": 0.72,
                    "elasticity": 0.68,
                    "inertia_mass": 0.44,
                    "conductivity": 0.82,
                    "thermal_responsiveness": 0.54,
                    "optical_reflectivity": 0.64,
                    "acoustic_resonance": 0.94,
                },
                palette=[
                    (28.0, 4.0, -14.0, 0.48),   # Shibuya deep studio slate-indigo composite shells
                    (74.0, 1.0, 2.0, 0.28),     # brushed satin titanium yokes & leatherette trim
                    (58.0, 56.0, 22.0, 0.14),   # vibrant studio crimson-coral acoustic driver rings
                    (20.0, 2.0, -4.0, 0.10),    # matte memory-foam earcup cushions
                ],
                patina=["clean_factory", "brushed_grain"],
                pattern_kind="banded",
                specular=0.68,
                roughness=0.34,
                aspect_ratio=1.12,
                solidity=0.72,
                symmetry=0.96,
                longest_cm=21.5,
            ),
        },
    ]

    api_key = _load_anthropic_key_silently()
    bp_validator, tpl_validator = build_validators()

    async def _execute_all() -> None:
        with tempfile.TemporaryDirectory(prefix="scanmon_wave5_growth_") as tmp_dir:
            repo = GrowthRepository(Path(tmp_dir) / "wave5_growth.sqlite3")

            # Seed previously discovered species into temp DB so Opus 5.5 sees all existing
            # names & guarantees zero name/archetype collisions while leaving repo SQLite untouched!
            if EXISTING_DISCOVERED_PATH.is_file():
                prev_data = json.loads(EXISTING_DISCOVERED_PATH.read_text(encoding="utf-8"))
                for item in prev_data.get("discovered_species", []):
                    tpl_d = item.get("species_template")
                    if isinstance(tpl_d, dict) and tpl_d.get("species_id"):
                        from scanmon_gateway.domain.species_growth import build_semantic_vector

                        sem_v = build_semantic_vector(
                            str(tpl_d.get("object_archetype_key", "curio")),
                            list(tpl_d.get("semantic_tokens", ["curio"])),
                        )
                        repo.save_species_and_index(
                            template_dict=tpl_d,
                            semantic_vector=sem_v,
                            encounter_kind=str(item.get("route_branch", "FIRST_DISCOVERY_GENESIS")),
                        )

            opus = OpusGenesisSynthesizer(
                api_key=api_key,
                model_id="claude-opus-5-5",
                timeout_seconds=90.0,
            )

            blueprints_out: List[Dict[str, Any]] = []
            discovered_entries_out: List[Dict[str, Any]] = []
            preview_pngs: List[Path] = []
            total_cost_micro_usd = 0
            total_latency_ms = 0
            telemetry_rows: List[Dict[str, Any]] = []

            for spec_item in wave5_specs:
                fkey = spec_item["fixture_key"]
                hero_arch = spec_item["hero_archetype"]
                pioneer_id = spec_item["pioneer_player_id"]
                ir = spec_item["ir"]

                print(f"\n>>> [LIVE OPUS 5.5 GENESIS] {fkey} ({hero_arch}) ...")
                res = await route_and_compile_species(
                    ir=ir,
                    player_id=pioneer_id,
                    repo=repo,
                    genesis_provider=opus,
                    shell_synthesizer=make_wave5_blender_synthesizer(hero_arch),
                    shells_out_dir=SHELLS_OUT_DIR,
                    m1_rig_compat=True,
                )

                assert res.branch == "FIRST_DISCOVERY_GENESIS", f"Expected Branch 3, got {res.branch}"
                assert res.genesis_meta is not None and not res.genesis_meta.is_mock
                assert res.shell_output is not None

                bp_dict = res.blueprint.model_dump(mode="json")
                tpl_dict = res.species_template.model_dump(mode="json")

                # 1. Strict Draft 2020-12 JSON Schema validation
                bp_validator.validate(bp_dict)
                tpl_validator.validate(tpl_dict)

                # 2. Strict 1000-pt Budget & 4-Law Counterplay validation
                cb = res.blueprint.combat_budget
                assert cb.stats_pts == 350, f"stats_pts={cb.stats_pts} != 350"
                assert cb.passive_pts == 150, f"passive_pts={cb.passive_pts} != 150"
                assert 475 <= cb.abilities_pts <= 500, f"abilities_pts={cb.abilities_pts} out of [475, 500]"
                assert 975 <= cb.total_pts <= 1000, f"total_pts={cb.total_pts} out of [975, 1000]"
                for abl in res.blueprint.abilities:
                    audit = validate_ability_dag(abl)
                    assert audit.status == "APPROVED" and not audit.violations, (
                        f"4-Law violation on {abl.ability_id}: {audit.violations}"
                    )

                # 3. Safe shell slug checks (^[a-z0-9_]{1,64}$)
                mp = res.blueprint.morphology.modular_parts
                assert mp.back_shell.startswith("shell:") and mp.head_crest.startswith("shell:")
                torso_slug = mp.back_shell.removeprefix("shell:")
                crest_slug = mp.head_crest.removeprefix("shell:")
                assert SAFE_SLUG_RE.match(torso_slug), f"Unsafe torso slug: {torso_slug!r}"
                assert SAFE_SLUG_RE.match(crest_slug), f"Unsafe crest slug: {crest_slug!r}"

                # 4. Byte-identical SHA-256 copy of new GLBs + preview + QA JSON to Godot assets!
                GODOT_SHELLS_DIR.mkdir(parents=True, exist_ok=True)
                slug = res.shell_output.species_slug
                files_to_sync = [
                    res.shell_output.torso.file_path,
                    res.shell_output.crest.file_path,
                ]
                if res.shell_output.preview_png and res.shell_output.preview_png.is_file():
                    files_to_sync.append(res.shell_output.preview_png)
                    preview_pngs.append(res.shell_output.preview_png)
                if res.shell_output.qa_report_path and res.shell_output.qa_report_path.is_file():
                    files_to_sync.append(res.shell_output.qa_report_path)

                for src_f in files_to_sync:
                    dst_f = GODOT_SHELLS_DIR / src_f.name
                    shutil.copy2(src_f, dst_f)
                    src_sha = hashlib.sha256(src_f.read_bytes()).hexdigest()
                    dst_sha = hashlib.sha256(dst_f.read_bytes()).hexdigest()
                    assert src_sha == dst_sha, f"SHA-256 mismatch copying {src_f.name}"

                meta = res.genesis_meta
                total_cost_micro_usd += meta.cost_micro_usd
                total_latency_ms += meta.latency_ms

                tel_entry = {
                    "fixture_key": fkey,
                    "hero_archetype": hero_arch,
                    "city_home": spec_item["city_home"],
                    "species_id": res.blueprint.species_id,
                    "species_slug": slug,
                    "display_name": res.blueprint.display_name,
                    "rig_archetype": res.m1_playable_rig,
                    "dominant_material": res.blueprint.taxonomy.dominant_material,
                    "chassis_form": res.blueprint.taxonomy.chassis_form,
                    "total_pts": cb.total_pts,
                    "model_id": meta.model_id,
                    "latency_ms": meta.latency_ms,
                    "input_tokens": meta.input_tokens,
                    "output_tokens": meta.output_tokens,
                    "cache_read_tokens": meta.cache_read_tokens,
                    "cache_creation_tokens": meta.cache_creation_tokens,
                    "cost_micro_usd": meta.cost_micro_usd,
                    "cost_usd": round(meta.cost_micro_usd / 1_000_000.0, 6),
                    "torso_shell_id": res.shell_output.torso.shell_id,
                    "torso_tris": res.shell_output.torso.tri_count,
                    "torso_bytes": res.shell_output.torso.byte_size,
                    "torso_sha256": res.shell_output.torso.shell_sha256,
                    "crest_shell_id": res.shell_output.crest.shell_id,
                    "crest_tris": res.shell_output.crest.tri_count,
                    "crest_bytes": res.shell_output.crest.byte_size,
                    "crest_sha256": res.shell_output.crest.shell_sha256,
                    "shell_qa_passed": True,
                }
                telemetry_rows.append(tel_entry)

                print(
                    f"  OK! {res.blueprint.display_name} ({res.blueprint.species_id}) | "
                    f"rig={res.m1_playable_rig} | budget={cb.total_pts}/1000 | "
                    f"latency={meta.latency_ms}ms | cost=${meta.cost_micro_usd / 1_000_000.0:.6f} | "
                    f"tris={res.shell_output.torso.tri_count}+{res.shell_output.crest.tri_count}"
                )

                blueprints_out.append(bp_dict)
                discovered_entries_out.append(
                    {
                        "fixture_key": fkey,
                        "hero_archetype": hero_arch,
                        "city_home": spec_item["city_home"],
                        "route_branch": res.branch,
                        "m1_playable_rig": res.m1_playable_rig,
                        "blueprint": bp_dict,
                        "species_template": tpl_dict,
                        "pioneer_metadata": {
                            "discovered_utc": res.species_template.provenance.discovered_utc,
                            "discovery_count": res.discovery_count,
                            "first_discoverer_player_id": pioneer_id,
                            "genesis_cost_micro_usd": meta.cost_micro_usd,
                            "genesis_latency_ms": meta.latency_ms,
                            "genesis_input_tokens": meta.input_tokens,
                            "genesis_output_tokens": meta.output_tokens,
                            "genesis_cache_read_tokens": meta.cache_read_tokens,
                            "genesis_cache_creation_tokens": meta.cache_creation_tokens,
                            "genesis_model_id": meta.model_id,
                            "parent_species_id": None,
                        },
                        "shell_qa_summary": {
                            "torso_shell_id": res.shell_output.torso.shell_id,
                            "torso_tris": res.shell_output.torso.tri_count,
                            "torso_bytes": res.shell_output.torso.byte_size,
                            "torso_sha256": res.shell_output.torso.shell_sha256,
                            "crest_shell_id": res.shell_output.crest.shell_id,
                            "crest_tris": res.shell_output.crest.tri_count,
                            "crest_bytes": res.shell_output.crest.byte_size,
                            "crest_sha256": res.shell_output.crest.shell_sha256,
                            "qa_passed": True,
                        },
                    }
                )

            assert total_cost_micro_usd < 500_000, (
                f"Total live Opus spend ${total_cost_micro_usd / 1_000_000.0:.4f} exceeded $0.50 cap!"
            )

            # Compose unified 3-row EEVEE visual inspection contact sheet
            cmd_sheet = [
                str(BLENDER_BIN),
                "--background",
                "--python-exit-code",
                "1",
                "--python",
                str(Path(__file__).resolve()),
                "--",
                "--blender-contact-sheet",
                "--out-png",
                str(CONTACT_SHEET_PATH),
                "--inputs",
                *[str(p) for p in preview_pngs],
            ]
            proc_s = subprocess.run(cmd_sheet, capture_output=True, text=True, timeout=60.0, check=False)
            if proc_s.returncode != 0:
                raise RuntimeError(
                    f"Contact sheet compose failed:\nSTDOUT:{proc_s.stdout}\nSTDERR:{proc_s.stderr}"
                )

            fixture_payload = {
                "schema_version": "scanmon.discovered_species_fixture.v1",
                "adr": "core spec",
                "wave": "wave5_3_live_opus_genesis",
                "generated_utc": utc_now_iso(),
                "species_count": len(blueprints_out),
                "live_opus_summary": {
                    "model_id": "claude-opus-5-5",
                    "species_minted": len(blueprints_out),
                    "total_latency_ms": total_latency_ms,
                    "total_cost_micro_usd": total_cost_micro_usd,
                    "total_cost_usd": round(total_cost_micro_usd / 1_000_000.0, 6),
                    "budget_cap_usd": 0.50,
                    "contact_sheet_relpath": "tools/creature-lab/outputs/shells/wave5_shells_contact_sheet.png",
                    "species": telemetry_rows,
                },
                "blueprints": blueprints_out,
                "discovered_species": discovered_entries_out,
            }
            WAVE5_FIXTURE_PATH.parent.mkdir(parents=True, exist_ok=True)
            WAVE5_FIXTURE_PATH.write_text(
                json.dumps(fixture_payload, indent=2, sort_keys=True) + "\n",
                encoding="utf-8",
            )

            print("\n=================================================================")
            print("WAVE 5-3 LIVE CLAUDE OPUS 5.5 GENESIS + BLENDER 5.2 QA COMPLETE!")
            print("=================================================================")
            print(json.dumps(fixture_payload["live_opus_summary"], indent=2))
            print(f"Fixture written : {WAVE5_FIXTURE_PATH}")
            print(f"Contact sheet   : {CONTACT_SHEET_PATH}")

    asyncio.run(_execute_all())


def main() -> None:
    argv = sys.argv[1:]
    if "--" in sys.argv:
        argv = sys.argv[sys.argv.index("--") + 1 :]

    parser = argparse.ArgumentParser(description="SCANMON Live Opus 5.5 Genesis + Blender Shell Factory")
    parser.add_argument("--blender-synth", action="store_true", help="Internal Blender shell synthesis mode.")
    parser.add_argument("--blender-contact-sheet", action="store_true", help="Internal Blender contact sheet mode.")
    parser.add_argument("--spec", type=str, default="", help="Shell spec JSON path (for --blender-synth).")
    parser.add_argument("--out", type=str, default="", help="Output directory (for --blender-synth).")
    parser.add_argument("--hero-archetype", type=str, default="", help="pocket_watch | acoustic_guitar | studio_headphones")
    parser.add_argument("--out-png", type=str, default="", help="Contact sheet PNG path.")
    parser.add_argument("--inputs", nargs="*", default=[], help="Preview PNG inputs for contact sheet.")
    args = parser.parse_args(argv)

    if args.blender_synth:
        _run_blender_synth(Path(args.spec).resolve(), Path(args.out).resolve(), args.hero_archetype)
    elif args.blender_contact_sheet:
        _run_blender_contact_sheet([Path(p).resolve() for p in args.inputs], Path(args.out_png).resolve())
    else:
        _run_host_genesis()


if __name__ == "__main__":
    main()
