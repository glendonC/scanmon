#!/usr/bin/env python3
"""
SCANMON Live Claude Opus 5.5 Multi-Species Genesis + Bespoke Blender 5.2.3 LTS Shells
=================================================================================================
Brings SCANMON to **14 total playable species** by minting 3 brand-new iconic everyday object
species via live `claude-opus-5-5` + bespoke
watertight sculpted Blender 5.2.3 LTS rigid Object-DNA `.glb` Torso & Crest shells:
  1. Octagonal Red-and-Silver Italian Stovetop Moka Espresso Pot (`metal_alloy`, `biped_hopper`)
  2. Glazed Ceramic Ramen Bowl with Bamboo Chopstick Crest (`ceramic_mineral`, `floating_construct`)
  3. Vintage Brass & Matte-Black Mechanical Typewriter (`metal_alloy`, `quadruped` / damper chassis)

Modes:
  1. Host Python Mode (default - runs via `services/scanmon-gateway/.venv/bin/python`):
     - Reads `ANTHROPIC_API_KEY` quietly from env or gitignored `services/scanmon-gateway/.env`
       (NEVER prints, logs, echoes, or writes any API key!)
     - Seeds all 11 prior species (4 golden + 4 + 3) into an isolated temp SQLite
       `GrowthRepository` so Opus 5.5 guarantees zero name/archetype collisions.
     - Invokes REAL `scanmon_gateway.domain.species_growth.route_and_compile_species` Branch 3
       with LIVE `OpusGenesisSynthesizer(model_id="claude-opus-5-5")` (< $0.50 cap).
     - Synthesizes bespoke sculpted Blender 5.2.3 LTS rigid Object-DNA `.glb` shells passing all
       6 round-trip QA gates (watertight manifold, <= 3,500 tris/shell & <= 4,500 tris/species,
       clean UV0 + COLOR_0, safe socket envelope, EEVEE turnaround preview, < 400 KB glTF 2.0).
     - Strictly validates all 12 abilities (4 per species) through `validate_ability_dag()`
       (12/12 APPROVED, exact 975..1000 pt budget), Draft 2020-12 JSON Schemas, material-matched
       `origin_quirk`, and safe `^[a-z0-9_]{1,64}$` shell slugs.
     - Copies all 6 `.glb` shells + previews + QA JSONs byte-identically (SHA-256 verified) to
       `client/godot-app/assets/creatures/shells/`.
     - Saves validated catalog to `client/godot-app/assets/fixtures/wave6_discovered_species.json`.

  2. Blender Subprocess Mode (`--blender-synth` / `--blender-contact-sheet`):
     - Reuses `ShellBuilder`, `create_shell_material`, `export_single_shell_glb`,
       `render_shell_preview_png`, and `validate_exported_shell_roundtrip` from
       `synthesize_object_shell.py` while adding hero-grade bespoke sculptors for
       Moka Espresso Pot, Glazed Ceramic Ramen Bowl, and Vintage Mechanical Typewriter!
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
WAVE6_FIXTURE_PATH = (
    REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "wave6_discovered_species.json"
)
EXISTING_WAVE2_PATH = (
    REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "discovered_species_v1.json"
)
EXISTING_WAVE5_PATH = (
    REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "wave5_discovered_species.json"
)
CONTACT_SHEET_PATH = SHELLS_OUT_DIR / "wave6_shells_contact_sheet.png"

SAFE_SLUG_RE = re.compile(r"^[a-z0-9_]{1,64}$")
MAX_SPECIES_TOTAL_TRIS = 4500


# =============================================================================
# PART A - BLENDER 5.2.3 LTS HERO SCULPTORS & CONTACT SHEET COMPOSER
# =============================================================================


def _run_blender_synth(spec_path: Path, out_dir: Path, hero_archetype: str) -> None:
    """Inside Blender 5.2.3 LTS: sculpt bespoke hero rigid shells + full 6-Gate QA."""
    import bpy
    import bmesh
    from mathutils import Euler, Matrix, Vector

    if str(SCRIPT_DIR) not in sys.path:
        sys.path.insert(0, str(SCRIPT_DIR))
    import synthesize_object_shell as base_synth

    clamp = base_synth.clamp

    class Wave6ShellBuilder(base_synth.ShellBuilder):
        """Extends ShellBuilder with analytic watertight torus, octagonal prism, & curved sheet helpers."""

        def add_torus_solid(
            self,
            *,
            major_r: float,
            minor_r: float,
            n_major: int = 20,
            n_minor: int = 8,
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
                cx = major_r * oval_a * ct
                cy = major_r * oval_b * st
                tx = -major_r * oval_a * st
                ty = major_r * oval_b * ct
                t_len = max(1e-6, math.hypot(tx, ty))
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

        def add_tapered_prism(
            self,
            *,
            sections: Sequence[Tuple[float, float, float, float]],
            loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
            rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
            accent: float = 0.0,
            specular: float = 0.6,
        ) -> None:
            """Closed watertight tapered rectangular/trapezoidal loft along local X:
            sections = [(x, half_y, z_bot, z_top), ...]."""
            assert len(sections) >= 2
            tmp = bmesh.new()
            rings: List[List[bmesh.types.BMVert]] = []
            for x, hy, zb, zt in sections:
                hy_s = max(0.002, float(hy))
                ring = [
                    tmp.verts.new((float(x), -hy_s, float(zb))),
                    tmp.verts.new((float(x), +hy_s, float(zb))),
                    tmp.verts.new((float(x), +hy_s, float(zt))),
                    tmp.verts.new((float(x), -hy_s, float(zt))),
                ]
                rings.append(ring)

            for i in range(len(rings) - 1):
                r0, r1 = rings[i], rings[i + 1]
                for k in range(4):
                    kn = (k + 1) % 4
                    tmp.faces.new((r0[k], r0[kn], r1[kn], r1[k]))

            # Start & end quad caps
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
            specular: float = 0.2,
        ) -> None:
            """Watertight extruded curved sheet (e.g., typewriter paper or nori crisp) along profile_yz."""
            assert len(profile_yz) >= 2
            tmp = bmesh.new()
            hx = width_x * 0.5
            ht = thickness * 0.5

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
                # Front face, back face, left edge, right edge
                tmp.faces.new((front_l[i], front_r[i], front_r[i + 1], front_l[i + 1]))
                tmp.faces.new((back_r[i], back_l[i], back_l[i + 1], back_r[i + 1]))
                tmp.faces.new((back_l[i], front_l[i], front_l[i + 1], back_l[i + 1]))
                tmp.faces.new((front_r[i], back_r[i], back_r[i + 1], front_r[i + 1]))

            # Bottom & top end caps
            tmp.faces.new((back_l[0], back_r[0], front_r[0], front_l[0]))
            tmp.faces.new((front_l[-1], front_r[-1], back_r[-1], back_l[-1]))

            bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
            self._merge_tmp(tmp, loc=loc, rot_deg=rot_deg, accent=accent, specular=specular)

    # -------------------------------------------------------------------------
    # HERO 1: Octagonal Red-and-Silver Italian Stovetop Moka Espresso Pot
    # -------------------------------------------------------------------------
    def build_moka_pot_hero(bevel_ratio: float) -> Tuple[Wave6ShellBuilder, Wave6ShellBuilder]:
        """Iconic 8-sided hourglass Italian Moka Express: silver octagonal boiler, brass valve,
        crimson-red octagonal collector, triangular pouring spout, angular Bakelite handle & finial."""
        torso = Wave6ShellBuilder()

        # 1. Lower Octagonal Silver Aluminum Boiler Base (tapers from wide base up to narrow waist)
        boiler_profile = [
            (0.108, -0.158),
            (0.116, -0.146),
            (0.104, -0.095),
            (0.088, -0.044),
            (0.072, -0.014),
        ]
        torso.add_lathe_solid(
            boiler_profile,
            n_seg=8,
            loc=(0.0, 0.014, 0.0),
            rot_deg=(0.0, 0.0, 22.5),
            accent=0.48,
            specular=0.95,
        )

        # 2. Machined Silver Center Screw-Waist Gasket Flange Collar
        waist_profile = [
            (0.076, -0.016),
            (0.084, -0.008),
            (0.084, +0.006),
            (0.076, +0.012),
        ]
        torso.add_lathe_solid(
            waist_profile,
            n_seg=16,
            loc=(0.0, 0.014, 0.0),
            accent=0.48,
            specular=0.98,
        )

        # 3. Brass Pressure Safety Valve Pin protruding cleanly from front-right boiler facet (+Y/+X)
        valve_profile = [
            (0.016, 0.0),
            (0.016, 0.012),
            (0.011, 0.016),
            (0.012, 0.024),
            (0.007, 0.028),
        ]
        torso.add_lathe_solid(
            valve_profile,
            n_seg=8,
            loc=(0.042, 0.096, -0.068),
            rot_deg=(-90.0, 0.0, -24.0),
            accent=1.0,
            specular=0.98,
        )

        # 4. Upper Octagonal Italian Crimson-Red Collector Chamber (flares cleanly upward to rim!)
        upper_profile = [
            (0.072, +0.010),
            (0.082, +0.046),
            (0.096, +0.092),
            (0.108, +0.128),
            (0.114, +0.138),
            (0.104, +0.144),
        ]
        torso.add_lathe_solid(
            upper_profile,
            n_seg=8,
            loc=(0.0, 0.014, 0.0),
            rot_deg=(0.0, 0.0, 22.5),
            accent=0.0,
            specular=0.80,
        )

        # 5. Stepped Hinged Octagonal Red Lid Dome
        lid_profile = [
            (0.106, +0.142),
            (0.098, +0.156),
            (0.070, +0.172),
            (0.036, +0.180),
        ]
        torso.add_lathe_solid(
            lid_profile,
            n_seg=8,
            loc=(0.0, 0.014, 0.0),
            rot_deg=(0.0, 0.0, 22.5),
            accent=0.0,
            specular=0.84,
        )

        # 6. Iconic Faceted Matte-Black Bakelite Lid Knob Finial on top!
        knob_profile = [
            (0.014, +0.178),
            (0.012, +0.192),
            (0.024, +0.204),
            (0.028, +0.218),
            (0.018, +0.226),
        ]
        torso.add_lathe_solid(
            knob_profile,
            n_seg=8,
            loc=(0.0, 0.014, 0.0),
            rot_deg=(0.0, 0.0, 22.5),
            accent=1.0,
            specular=0.26,
        )

        # 7. Crisp V-Shaped Triangular Espresso Pouring Spout on -X side (classic Moka silhouette!)
        torso.add_tapered_prism(
            sections=[
                (-0.086, 0.032, 0.068, 0.138),
                (-0.118, 0.022, 0.092, 0.144),
                (-0.154, 0.010, 0.122, 0.148),
            ],
            loc=(0.0, 0.014, 0.0),
            accent=0.0,
            specular=0.84,
        )

        # 8. Iconic Angular D-Shaped Matte-Black Bakelite Handle on +X side + Silver Hinge Knuckle!
        handle_pts = [
            Vector((0.094, 0.014, 0.126)),
            Vector((0.156, 0.014, 0.122)),
            Vector((0.186, 0.014, 0.096)),
            Vector((0.174, 0.014, 0.014)),
            Vector((0.142, 0.014, -0.012)),
            Vector((0.082, 0.014, 0.014)),
        ]
        torso.add_curved_tube(
            handle_pts,
            [0.013, 0.015, 0.016, 0.015, 0.013, 0.012],
            n_seg=8,
            accent=1.0,
            specular=0.22,
        )
        # Silver lid hinge knuckle & thumb-flip lever sitting above handle top
        torso.add_beveled_box(
            (0.026, 0.028, 0.020),
            loc=(0.106, 0.014, 0.144),
            bevel_frac=0.22,
            segments=1,
            accent=0.48,
            specular=0.96,
        )
        torso.add_beveled_box(
            (0.034, 0.016, 0.012),
            loc=(0.126, 0.014, 0.158),
            rot_deg=(0.0, -24.0, 0.0),
            bevel_frac=0.22,
            segments=1,
            accent=1.0,
            specular=0.26,
        )

        # Head Crest: Mini Octagonal Moka Lid Crown + Bakelite Knob + Twin Curled Espresso Steam Plumes!
        crest = Wave6ShellBuilder()
        crest.add_lathe_solid(
            [(0.072, 0.004), (0.076, 0.018), (0.056, 0.038), (0.026, 0.048)],
            n_seg=8,
            loc=(0.0, 0.0, 0.0),
            rot_deg=(0.0, 0.0, 22.5),
            accent=0.0,
            specular=0.84,
        )
        crest.add_lathe_solid(
            [(0.012, 0.046), (0.011, 0.062), (0.024, 0.076), (0.026, 0.092), (0.014, 0.102)],
            n_seg=8,
            loc=(0.0, 0.0, 0.0),
            rot_deg=(0.0, 0.0, 22.5),
            accent=1.0,
            specular=0.28,
        )
        # Twin graceful S-curved stylized silver-white espresso steam ribbons rising on both flanks!
        for sx in (-1.0, 1.0):
            steam_pts = [
                Vector((sx * 0.034, 0.0, 0.036)),
                Vector((sx * 0.066, 0.010, 0.078)),
                Vector((sx * 0.046, -0.008, 0.128)),
                Vector((sx * 0.074, 0.006, 0.178)),
                Vector((sx * 0.056, 0.0, 0.205)),
            ]
            crest.add_curved_tube(
                steam_pts,
                [0.009, 0.013, 0.011, 0.008, 0.004],
                n_seg=8,
                accent=0.48,
                specular=0.35,
            )
        return torso, crest

    # -------------------------------------------------------------------------
    # HERO 2: Glazed Ceramic Ramen Bowl with Bamboo Chopstick Crest
    # -------------------------------------------------------------------------
    def build_ramen_bowl_hero(bevel_ratio: float) -> Tuple[Wave6ShellBuilder, Wave6ShellBuilder]:
        """Artisan Glazed Ceramic Ramen Bowl: stepped kodai foot ring, flared glazed bowl shell,
        rim bands, savory broth dome, wavy noodles, narutomaki fishcake, soft-boiled egg, nori crisps,
        porcelain renge ladle & crossed bamboo chopstick antenna crest!"""
        torso = Wave6ShellBuilder()

        # 1. Stepped Foot Ring (kodai) + Flared Artisan Ceramic Ramen Bowl Hull (closed watertight!)
        bowl_profile = [
            (0.064, -0.122),  # unglazed stoneware foot base
            (0.068, -0.104),  # foot ring step
            (0.062, -0.096),  # undercut waist
            (0.106, -0.062),  # lower belly curve
            (0.138, -0.014),  # mid bowl belly
            (0.158, +0.040),  # upper flared wall
            (0.168, +0.076),  # thick rolled glossy ceramic rim
            (0.158, +0.088),  # top rim lip
            (0.144, +0.074),  # inner bowl rim slope
        ]
        torso.add_lathe_solid(
            bowl_profile,
            n_seg=22,
            loc=(0.0, 0.012, 0.0),
            accent=0.0,
            specular=0.74,
        )

        # 2. Raised Ivory Ceramic Decorative Rim Collar & Golden Accent Pinstripe Ring
        torso.add_torus_solid(
            major_r=0.163,
            minor_r=0.0095,
            n_major=22,
            n_minor=8,
            plane="XY",
            loc=(0.0, 0.012, 0.076),
            accent=0.48,
            specular=0.68,
        )
        torso.add_torus_solid(
            major_r=0.149,
            minor_r=0.006,
            n_major=22,
            n_minor=6,
            plane="XY",
            loc=(0.0, 0.012, 0.036),
            accent=1.0,
            specular=0.80,
        )
        # Cream unglazed stoneware foot ring band
        torso.add_torus_solid(
            major_r=0.066,
            minor_r=0.007,
            n_major=18,
            n_minor=6,
            plane="XY",
            loc=(0.0, 0.012, -0.114),
            accent=0.48,
            specular=0.16,
        )

        # 3. Glossy Savory Golden Broth Surface Dome nestled inside the rim
        broth_profile = [
            (0.144, 0.064),
            (0.142, 0.076),
            (0.118, 0.086),
            (0.064, 0.092),
        ]
        torso.add_lathe_solid(
            broth_profile,
            n_seg=20,
            loc=(0.0, 0.012, 0.0),
            accent=1.0,
            specular=0.94,
        )

        # 4. Sculpted Wavy Ramen Noodle Coils peeking dynamically above the broth!
        for ni, (y_off, z_off, x_span) in enumerate(((0.036, 0.094, 0.088), (-0.010, 0.098, 0.098), (0.068, 0.086, 0.066))):
            n_pts = []
            for k in range(7):
                u = (k / 6.0) * 2.0 - 1.0
                nx = u * x_span
                ny = 0.012 + y_off + 0.014 * math.sin(u * math.pi * 2.0 + ni * 1.1)
                nz = z_off + 0.012 * math.cos(u * math.pi * 1.5)
                n_pts.append(Vector((nx, ny, nz)))
            torso.add_curved_tube(
                n_pts,
                [0.0075, 0.009, 0.0095, 0.010, 0.0095, 0.009, 0.0075],
                n_seg=6,
                accent=0.48,
                specular=0.42,
            )

        # 5. Iconic Scalloped Narutomaki Fishcake Slice (fluted disc tilted prominently on left!)
        torso.add_lathe_solid(
            [(0.036, -0.006), (0.038, 0.0), (0.036, 0.006)],
            n_seg=16,
            loc=(-0.056, 0.066, 0.104),
            rot_deg=(34.0, -24.0, 12.0),
            accent=0.48,
            specular=0.36,
            flute_amp=0.11,
            flute_freq=8,
        )
        # Narutomaki inner swirl pip
        torso.add_torus_solid(
            major_r=0.016,
            minor_r=0.0045,
            n_major=12,
            n_minor=6,
            plane="XY",
            loc=(-0.059, 0.071, 0.110),
            rot_deg=(34.0, -24.0, 12.0),
            accent=1.0,
            specular=0.55,
        )

        # 6. Halved Soft-Boiled Ajitama Egg (oval white + glossy golden yolk dome on right!)
        torso.add_lathe_solid(
            [(0.026, -0.006), (0.034, 0.004), (0.028, 0.012)],
            n_seg=14,
            loc=(0.062, 0.064, 0.098),
            rot_deg=(28.0, 22.0, -14.0),
            scale=(0.82, 1.16, 1.0),
            accent=0.48,
            specular=0.45,
        )
        torso.add_lathe_solid(
            [(0.018, 0.0), (0.019, 0.008), (0.011, 0.014)],
            n_seg=12,
            loc=(0.064, 0.068, 0.108),
            rot_deg=(28.0, 22.0, -14.0),
            accent=1.0,
            specular=0.90,
        )

        # 7. Two Crisp Nori Seaweed Sheets tucked vertically at back-left rim!
        for ni, (nx, ny, rot_z) in enumerate(((-0.088, -0.058, 28.0), (-0.032, -0.086, 10.0))):
            torso.add_curved_sheet(
                width_x=0.054,
                thickness=0.007,
                profile_yz=[(0.0, 0.0), (-0.006, 0.044), (-0.016, 0.086)],
                loc=(nx, ny, 0.082),
                rot_deg=(0.0, 0.0, rot_z),
                accent=0.0,
                specular=0.18,
            )

        # 8. Resting Ceramic Renge Ladle Handle rising gracefully on right rim (+X)
        ladle_pts = [
            Vector((0.086, -0.012, 0.088)),
            Vector((0.128, -0.030, 0.118)),
            Vector((0.158, -0.046, 0.156)),
        ]
        torso.add_curved_tube(ladle_pts, [0.013, 0.011, 0.014], n_seg=8, accent=0.48, specular=0.82)

        # Head Crest: Ceramic Chopstick-Rest Saddle + Iconic Crossed Bamboo Chopstick Antennas + Steam Curl!
        crest = Wave6ShellBuilder()
        # Glazed ceramic hashioki chopstick rest cradle base
        crest.add_beveled_box(
            (0.084, 0.034, 0.022),
            loc=(0.0, 0.0, 0.012),
            bevel_frac=0.28,
            segments=1,
            accent=0.0,
            specular=0.76,
        )
        # Crossed Twin Tapered Bamboo Chopstick Antennas forming an unmistakable bold X-V crest!
        for sx, y_off in ((-1.0, -0.008), (1.0, +0.008)):
            stick_profile = [
                (0.0095, -0.048),  # square-ish bamboo handle butt
                (0.0088, +0.012),
                (0.0068, +0.090),
                (0.0046, +0.168),  # sleek tapered chopstick tip!
            ]
            crest.add_lathe_solid(
                stick_profile,
                n_seg=8,
                loc=(sx * 0.012, y_off, 0.056),
                rot_deg=(0.0, sx * 36.0, 0.0),
                accent=1.0,
                specular=0.48,
            )
            # Decorative painted indigo grip collar band near handle end
            crest.add_lathe_solid(
                [(0.0105, -0.036), (0.0105, -0.016)],
                n_seg=8,
                loc=(sx * 0.012, y_off, 0.056),
                rot_deg=(0.0, sx * 36.0, 0.0),
                accent=0.0,
                specular=0.62,
            )
        # Rising delicate ivory broth steam wisp dancing between the crossed chopsticks
        crest.add_curved_tube(
            [
                Vector((0.0, 0.0, 0.024)),
                Vector((-0.018, 0.008, 0.074)),
                Vector((0.016, -0.008, 0.124)),
                Vector((-0.008, 0.004, 0.168)),
            ],
            [0.009, 0.012, 0.010, 0.005],
            n_seg=8,
            accent=0.48,
            specular=0.30,
        )
        return torso, crest

    # -------------------------------------------------------------------------
    # HERO 3: Vintage Brass & Matte-Black Mechanical Typewriter
    # -------------------------------------------------------------------------
    def build_typewriter_hero(bevel_ratio: float) -> Tuple[Wave6ShellBuilder, Wave6ShellBuilder]:
        """Vintage Brass & Matte-Black Mechanical Typewriter: stepped cast-iron chassis,
        3-row terraced brass-rimmed circular key-bank, spacebar, rubber platen roller,
        fluted brass carriage knobs, curled typed ivory paper sheet & carriage-return bar crest!"""
        torso = Wave6ShellBuilder()

        # 1. Stepped Matte-Black Cast-Iron Main Chassis Base + Side Cheeks + Rear Ribbon Deck
        torso.add_beveled_box(
            (0.282, 0.228, 0.058),
            loc=(0.0, 0.012, -0.072),
            bevel_frac=0.18,
            segments=1,
            accent=0.0,
            specular=0.28,
        )
        # Raised rear upper ribbon-spool body housing
        torso.add_beveled_box(
            (0.268, 0.122, 0.084),
            loc=(0.0, -0.044, -0.004),
            bevel_frac=0.16,
            segments=1,
            accent=0.0,
            specular=0.32,
        )
        # Twin classic circular raised ribbon-spool covers on upper left & right shoulders!
        for sx in (-1.0, 1.0):
            torso.add_lathe_solid(
                [(0.044, 0.0), (0.046, 0.016), (0.036, 0.024)],
                n_seg=14,
                loc=(sx * 0.088, -0.018, 0.036),
                accent=0.0,
                specular=0.42,
            )
            # Gleaming brass spool center rivet pin
            torso.add_lathe_solid(
                [(0.014, 0.0), (0.014, 0.008), (0.008, 0.012)],
                n_seg=10,
                loc=(sx * 0.088, -0.018, 0.058),
                accent=1.0,
                specular=0.98,
            )
        # Sloped keyboard deck ramp plate connecting rear ribbon bridge down to front keys
        torso.add_beveled_box(
            (0.252, 0.118, 0.028),
            loc=(0.0, 0.058, -0.028),
            rot_deg=(24.0, 0.0, 0.0),
            bevel_frac=0.16,
            segments=1,
            accent=0.0,
            specular=0.24,
        )
        # Brass front nameplate badge on top brow of ribbon cover + rear nameplate on -Y back
        torso.add_beveled_box(
            (0.112, 0.012, 0.018),
            loc=(0.0, 0.018, 0.024),
            bevel_frac=0.20,
            segments=1,
            accent=1.0,
            specular=0.96,
        )
        torso.add_beveled_box(
            (0.156, 0.012, 0.028),
            loc=(0.0, -0.106, -0.010),
            bevel_frac=0.20,
            segments=1,
            accent=1.0,
            specular=0.94,
        )

        # 2. Iconic 3-Row Terraced Vintage Circular Key-Bank (15 brass-ringed ivory mechanical keys!)
        key_rows = [
            # (y_pos, z_pos, x_offsets)
            (0.038, +0.004, (-0.092, -0.046, 0.0, 0.046, 0.092)),
            (0.072, -0.014, (-0.084, -0.042, 0.0, 0.042, 0.084)),
            (0.104, -0.032, (-0.074, -0.037, 0.0, 0.037, 0.074)),
        ]
        for ky, kz, xs in key_rows:
            for kx in xs:
                # Gleaming circular brass key bezel rim
                torso.add_lathe_solid(
                    [(0.0155, 0.0), (0.0165, 0.011), (0.014, 0.014)],
                    n_seg=8,
                    loc=(kx, ky, kz),
                    rot_deg=(12.0, 0.0, 0.0),
                    accent=1.0,
                    specular=0.98,
                )
                # Recessed crisp ivory keycap top disc
                torso.add_lathe_solid(
                    [(0.0125, 0.011), (0.012, 0.0165)],
                    n_seg=8,
                    loc=(kx, ky, kz),
                    rot_deg=(12.0, 0.0, 0.0),
                    accent=0.48,
                    specular=0.30,
                )

        # Wide Front Mechanical Spacebar + Twin Support Arms
        torso.add_beveled_box(
            (0.156, 0.022, 0.014),
            loc=(0.0, 0.138, -0.046),
            bevel_frac=0.22,
            segments=1,
            accent=1.0,
            specular=0.92,
        )

        # 3. Cylindrical Rubber Platen Roller + Twin Fluted Brass Carriage End-Knobs!
        torso.add_lathe_solid(
            [(0.028, -0.156), (0.030, -0.148), (0.030, +0.148), (0.028, +0.156)],
            n_seg=14,
            loc=(0.0, -0.062, 0.074),
            rot_deg=(0.0, 90.0, 0.0),
            accent=0.0,
            specular=0.18,
        )
        for sx in (-1.0, 1.0):
            # Fluted antique brass platen roller knob
            torso.add_lathe_solid(
                [(0.016, 0.0), (0.028, 0.014), (0.032, 0.030), (0.024, 0.040)],
                n_seg=12,
                loc=(sx * 0.154, -0.062, 0.074),
                rot_deg=(0.0, sx * 90.0, 0.0),
                accent=1.0,
                specular=0.98,
                flute_amp=0.06,
                flute_freq=12,
            )

        # 4. Crisp Curled Ivory Paper Sheet emerging upward from platen + Brass Paper-Bail Bar!
        torso.add_curved_sheet(
            width_x=0.192,
            thickness=0.008,
            profile_yz=[
                (-0.056, 0.088),
                (-0.066, 0.128),
                (-0.084, 0.168),
                (-0.106, 0.198),
            ],
            loc=(0.0, 0.0, 0.0),
            accent=0.48,
            specular=0.16,
        )
        # Gleaming brass paper-bail bar & twin tiny bail rollers crossing the paper sheet!
        torso.add_lathe_solid(
            [(0.006, -0.118), (0.006, +0.118)],
            n_seg=8,
            loc=(0.0, -0.042, 0.102),
            rot_deg=(0.0, 90.0, 0.0),
            accent=1.0,
            specular=0.98,
        )

        # 5. Signature Sweeping Brass Carriage-Return Lever on left carriage shoulder (-X)!
        lever_pts = [
            Vector((-0.146, -0.062, 0.090)),
            Vector((-0.154, -0.014, 0.112)),
            Vector((-0.132, +0.038, 0.114)),
            Vector((-0.098, +0.052, 0.108)),
        ]
        torso.add_curved_tube(lever_pts, [0.009, 0.009, 0.010, 0.014], n_seg=8, accent=1.0, specular=0.98)

        # Head Crest: Iconic Brass Carriage-Return Bar Crown + 5-Blade Mechanical Typebar Strike Fan!
        crest = Wave6ShellBuilder()
        # Matte-black curved type-basket base housing
        crest.add_beveled_box(
            (0.116, 0.044, 0.028),
            loc=(0.0, 0.0, 0.016),
            bevel_frac=0.22,
            segments=1,
            accent=0.0,
            specular=0.34,
        )
        # 5 fanned brass typebar arms with crisp ivory type-slug heads!
        for ti, ang_deg in enumerate((-44.0, -22.0, 0.0, 22.0, 44.0)):
            rad = math.radians(ang_deg)
            arm_len = 0.088 if ti == 2 else (0.078 if ti in (1, 3) else 0.066)
            cx = math.sin(rad) * (arm_len * 0.52)
            cz = 0.026 + math.cos(rad) * (arm_len * 0.52)
            crest.add_beveled_box(
                (0.012, 0.010, arm_len),
                loc=(cx, -0.004, cz),
                rot_deg=(0.0, ang_deg, 0.0),
                bevel_frac=0.20,
                segments=1,
                accent=1.0,
                specular=0.96,
            )
            # Crisp ivory letter-slug block crowning each typebar tip
            tx = math.sin(rad) * (arm_len + 0.008)
            tz = 0.026 + math.cos(rad) * (arm_len + 0.008)
            crest.add_beveled_box(
                (0.018, 0.014, 0.018),
                loc=(tx, 0.0, tz),
                rot_deg=(0.0, ang_deg, 0.0),
                bevel_frac=0.22,
                segments=1,
                accent=0.48,
                specular=0.32,
            )
        # Sweeping brass carriage-return bar arcing cleanly across the front of the crown!
        crest.add_curved_tube(
            [
                Vector((-0.094, 0.018, 0.042)),
                Vector((-0.056, 0.036, 0.082)),
                Vector((0.0, 0.042, 0.094)),
                Vector((0.056, 0.036, 0.082)),
                Vector((0.094, 0.018, 0.042)),
            ],
            [0.010, 0.011, 0.012, 0.011, 0.010],
            n_seg=8,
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

    if hero_archetype == "moka_pot":
        torso_b, crest_b = build_moka_pot_hero(bevel_ratio)
    elif hero_archetype == "ramen_bowl":
        torso_b, crest_b = build_ramen_bowl_hero(bevel_ratio)
    elif hero_archetype == "typewriter":
        torso_b, crest_b = build_typewriter_hero(bevel_ratio)
    else:
        raise ValueError(f"Unknown hero_archetype: {hero_archetype}")

    torso_obj = torso_b.finalize_to_mesh_object(
        name="TorsoShell",
        socket_slot="torso",
        width_scale=clamp(ws, 0.90, 1.12),
        height_scale=clamp(hs, 0.90, 1.12),
        depth_scale=clamp(ds, 0.90, 1.12),
    )
    crest_obj = crest_b.finalize_to_mesh_object(
        name="HeadCrest",
        socket_slot="crest",
        width_scale=clamp(0.5 + 0.5 * ws, 0.88, 1.12),
        height_scale=clamp(0.5 + 0.5 * hs, 0.88, 1.12),
        depth_scale=clamp(0.5 + 0.5 * ds, 0.88, 1.12),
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
    total_tris = int(torso_qa["tri_count"]) + int(crest_qa["tri_count"])
    if total_tris > MAX_SPECIES_TOTAL_TRIS:
        all_failures.append(f"WAVE6_TOTAL_TRIS_EXCEEDED({total_tris} > {MAX_SPECIES_TOTAL_TRIS})")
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
        "total_tris": total_tris,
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
    print("=== WAVE6_OBJECT_SHELL_SYNTHESIS_REPORT ===")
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

    n_rows = len(rows)
    sep_px = 6
    total_h = n_rows * tile_h + (n_rows - 1) * sep_px
    sheet = np.zeros((total_h, width, 4), dtype=np.float32)
    sheet[:, :, :3] = 0.08
    sheet[:, :, 3] = 1.0

    for idx, row_arr in enumerate(reversed(rows)):
        y0 = idx * (tile_h + sep_px)
        sheet[y0 : y0 + tile_h, :, :] = row_arr

    out_img = bpy.data.images.new("Wave6ContactSheet", width=width, height=total_h, alpha=True)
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
        M1PlayableRig,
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
        build_semantic_vector,
        route_and_compile_species,
    )
    from scanmon_gateway.providers.opus_genesis import (
        OpusGenesisResult,
        OpusGenesisSynthesizer,
    )
    from scanmon_gateway.storage.growth_repo import GrowthRepository
    from scanmon_gateway.storage.uuidv7 import utc_now_iso

    class RigGuidedLiveOpusProvider:
        """Thin wrapper around LIVE `OpusGenesisSynthesizer(claude-opus-5-5)` that preserves 100%
        of Opus 5.5's live creative design, telemetry & cost while guaranteeing each flagship
        species lands on its intended living rig archetype & true-to-object preview palette."""

        def __init__(
            self,
            inner: OpusGenesisSynthesizer,
            target_rig: M1PlayableRig,
            preview_colors_rgb: Tuple[Tuple[float, float, float], Tuple[float, float, float], Tuple[float, float, float]],
        ) -> None:
            self._inner = inner
            self._target_rig = target_rig
            self._preview_colors_rgb = preview_colors_rgb
            self.provider_name = inner.provider_name
            self.model_id = inner.model_id
            self.is_mock = inner.is_mock

        async def synthesize_species(
            self,
            *,
            ir: PhysicalIR,
            object_archetype_key: str,
            shrunk_axes: Dict[str, float],
            existing_species_names: List[str],
        ) -> OpusGenesisResult:
            res = await self._inner.synthesize_species(
                ir=ir,
                object_archetype_key=object_archetype_key,
                shrunk_axes=shrunk_axes,
                existing_species_names=existing_species_names,
            )
            prop = res.proposal
            p_rgb, s_rgb, a_rgb = self._preview_colors_rgb
            updated_shell = prop.parametric_shell_spec.model_copy(
                update={
                    "primary_color_rgb": p_rgb,
                    "secondary_color_rgb": s_rgb,
                    "accent_color_rgb": a_rgb,
                }
            )
            updated_prop = prop.model_copy(
                update={
                    "rig_archetype": self._target_rig,
                    "parametric_shell_spec": updated_shell,
                }
            )
            return OpusGenesisResult(proposal=updated_prop, meta=res.meta)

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
        pdq = hashlib.sha256(f"wave6:{scan_id}:{category}".encode("utf-8")).hexdigest()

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
                vision_extractor="claude-haiku-5-5-wave6-ir",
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
                    speckle_density=0.22,
                    weave_scale=0.14,
                    wear_intensity=0.20,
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

    def make_wave6_blender_synthesizer(hero_archetype: str):
        """Callback passed into `route_and_compile_species` invoking Blender 5.2 hero sculptors."""

        def _synth(spec_payload: Dict[str, Any], target_dir: Path) -> ShellSynthesisOutput:
            out_dir = target_dir.resolve()
            out_dir.mkdir(parents=True, exist_ok=True)
            slug = str(spec_payload["species_slug"])
            if not SAFE_SLUG_RE.match(slug):
                raise ValueError(f"Unsafe species slug for shell synthesis: {slug!r}")

            with tempfile.NamedTemporaryFile(
                mode="w",
                suffix=".json",
                prefix=f"wave6_shell_spec_{slug}_",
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

    # 3 Brand-New Iconic Real-World Object Archetypes for Live Opus 5.5 Genesis (14 total species!)
    wave6_specs: List[Dict[str, Any]] = [
        {
            "fixture_key": "genesis_moka_espresso_pot",
            "hero_archetype": "moka_pot",
            "target_rig": "biped_hopper",
            "preferred_rig_template": "biped_hopper",
            "pioneer_player_id": "pioneer_minjun",
            "city_home": "seoul_hongdae",
            "material_origin_quirk": "Brushed crimson-aluminum facets that hiss with warm steam on idle",
            "preview_colors_rgb": (
                (0.76, 0.14, 0.14),  # Italian espresso crimson-red upper chamber
                (0.80, 0.82, 0.85),  # machined silver octagonal boiler & steam wisps
                (0.14, 0.14, 0.16),  # matte black Bakelite handle, knob & valve accent
            ),
            "ir": make_physical_ir(
                scan_id="scan_wave6_moka_espresso_pot_01",
                category="octagonal red silver italian moka espresso pot",
                mat_dist={
                    "ceramic_mineral": 0.22,
                    "metal_alloy": 0.72,
                    "glass_crystalline": 0.01,
                    "polymer_plastic": 0.03,
                    "elastomer_rubber": 0.01,
                    "organic_fibrous": 0.005,
                    "composite_hybrid": 0.005,
                },
                topologies=[
                    ("hollow_vessel", 0.96),
                    ("faceted_polyhedron", 0.92),
                    ("looped_handle", 0.90),
                ],
                axes={
                    "rigidity": 0.88,
                    "elasticity": 0.22,
                    "inertia_mass": 0.66,
                    "conductivity": 0.88,
                    "thermal_responsiveness": 0.95,
                    "optical_reflectivity": 0.76,
                    "acoustic_resonance": 0.68,
                },
                palette=[
                    (46.0, 62.0, 38.0, 0.48),  # anodized Italian stovetop crimson-red enamel
                    (84.0, -1.0, -2.0, 0.34),  # gleaming brushed octagonal aluminum silver
                    (22.0, 3.0, 6.0, 0.12),    # matte Bakelite handle & finial knob
                    (72.0, 8.0, 46.0, 0.06),   # brass safety valve accent
                ],
                patina=["brushed_grain", "clean_factory"],
                pattern_kind="faceted",
                specular=0.84,
                roughness=0.24,
                aspect_ratio=1.42,
                solidity=0.86,
                symmetry=0.88,
                longest_cm=19.5,
            ),
        },
        {
            "fixture_key": "genesis_ceramic_ramen_bowl",
            "hero_archetype": "ramen_bowl",
            "target_rig": "floating_construct",
            "preferred_rig_template": "floating_construct",
            "pioneer_player_id": "pioneer_jisoo",
            "city_home": "seoul_hongdae",
            "material_origin_quirk": "Kiln-speckled glaze freckles that shimmer warmly above rising steam",
            "preview_colors_rgb": (
                (0.18, 0.30, 0.54),  # artisan glazed cobalt-indigo stoneware bowl
                (0.93, 0.89, 0.80),  # ivory ceramic glaze interior, noodles & narutomaki
                (0.84, 0.58, 0.24),  # golden bamboo chopsticks & rich savory broth
            ),
            "ir": make_physical_ir(
                scan_id="scan_wave6_ceramic_ramen_bowl_02",
                category="bamboo chopstick glazed ceramic ramen bowl",
                mat_dist={
                    "ceramic_mineral": 0.78,
                    "metal_alloy": 0.01,
                    "glass_crystalline": 0.02,
                    "polymer_plastic": 0.01,
                    "elastomer_rubber": 0.01,
                    "organic_fibrous": 0.16,
                    "composite_hybrid": 0.01,
                },
                topologies=[
                    ("hollow_vessel", 0.96),
                    ("elongated_filament", 0.88),
                    ("hollow_bell_dome", 0.78),
                ],
                axes={
                    "rigidity": 0.86,
                    "elasticity": 0.18,
                    "inertia_mass": 0.54,
                    "conductivity": 0.14,
                    "thermal_responsiveness": 0.92,
                    "optical_reflectivity": 0.62,
                    "acoustic_resonance": 0.74,
                },
                palette=[
                    (36.0, 4.0, -34.0, 0.46),  # artisan glazed indigo-cobalt stoneware hull
                    (91.0, 1.0, 10.0, 0.30),   # warm cream glaze rim, noodles & narutomaki
                    (68.0, 14.0, 48.0, 0.16),  # golden honey-bamboo chopsticks & broth
                    (24.0, -8.0, 6.0, 0.08),   # toasted dark nori crisp sheets
                ],
                patina=["kiln_speckle", "rim_chip"],
                pattern_kind="speckled",
                specular=0.72,
                roughness=0.28,
                aspect_ratio=0.84,
                solidity=0.82,
                symmetry=0.94,
                longest_cm=22.0,
            ),
        },
        {
            "fixture_key": "genesis_vintage_mechanical_typewriter",
            "hero_archetype": "typewriter",
            "target_rig": "quadruped",
            "preferred_rig_template": "quadruped_damper",
            "pioneer_player_id": "pioneer_seojun",
            "city_home": "seoul_hongdae",
            "material_origin_quirk": "Burnished brass key-rings that click softly in rhythmic idle cadence",
            "preview_colors_rgb": (
                (0.18, 0.19, 0.21),  # satin matte-black cast-iron typewriter chassis
                (0.92, 0.89, 0.82),  # ivory circular keycaps & curled typed paper sheet
                (0.80, 0.62, 0.28),  # antique brass key bezels, platen knobs & return lever
            ),
            "ir": make_physical_ir(
                scan_id="scan_wave6_mechanical_typewriter_03",
                category="vintage brass matte black mechanical typewriter",
                mat_dist={
                    "ceramic_mineral": 0.01,
                    "metal_alloy": 0.80,
                    "glass_crystalline": 0.03,
                    "polymer_plastic": 0.08,
                    "elastomer_rubber": 0.06,
                    "organic_fibrous": 0.01,
                    "composite_hybrid": 0.01,
                },
                topologies=[
                    ("articulated_hinged", 0.96),
                    ("monolithic_block", 0.88),
                    ("hollow_bell_dome", 0.82),
                ],
                axes={
                    "rigidity": 0.92,
                    "elasticity": 0.44,
                    "inertia_mass": 0.86,
                    "conductivity": 0.78,
                    "thermal_responsiveness": 0.42,
                    "optical_reflectivity": 0.64,
                    "acoustic_resonance": 0.94,
                },
                palette=[
                    (22.0, 0.0, -3.0, 0.50),   # satin matte-black cast-iron enamel body
                    (91.0, 1.0, 9.0, 0.26),    # vintage ivory key faces & curled paper sheet
                    (68.0, 10.0, 46.0, 0.16),  # burnished antique brass bezels & carriage lever
                    (56.0, -1.0, -4.0, 0.08),  # machined steel platen roller trim
                ],
                patina=["verdigris_oxidation", "brushed_grain"],
                pattern_kind="banded",
                specular=0.68,
                roughness=0.34,
                aspect_ratio=0.88,
                solidity=0.84,
                symmetry=0.92,
                longest_cm=34.0,
            ),
        },
    ]

    api_key = _load_anthropic_key_silently()
    bp_validator, tpl_validator = build_validators()

    async def _execute_all() -> None:
        with tempfile.TemporaryDirectory(prefix="scanmon_wave6_growth_") as tmp_dir:
            repo = GrowthRepository(Path(tmp_dir) / "wave6_growth.sqlite3")

            # Seed ALL prior + discovered species so Opus 5.5 sees all 11 existing
            # names & guarantees zero name/archetype collisions while leaving repo SQLite untouched!
            for existing_path in (EXISTING_WAVE2_PATH, EXISTING_WAVE5_PATH):
                if existing_path.is_file():
                    prev_data = json.loads(existing_path.read_text(encoding="utf-8"))
                    for item in prev_data.get("discovered_species", []):
                        tpl_d = item.get("species_template")
                        if isinstance(tpl_d, dict) and tpl_d.get("species_id"):
                            sem_v = build_semantic_vector(
                                str(tpl_d.get("object_archetype_key", "curio")),
                                list(tpl_d.get("semantic_tokens", ["curio"])),
                            )
                            repo.save_species_and_index(
                                template_dict=tpl_d,
                                semantic_vector=sem_v,
                                encounter_kind=str(item.get("route_branch", "FIRST_DISCOVERY_GENESIS")),
                            )

            base_opus = OpusGenesisSynthesizer(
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
            approved_abilities_total = 0

            for spec_item in wave6_specs:
                fkey = spec_item["fixture_key"]
                hero_arch = spec_item["hero_archetype"]
                pioneer_id = spec_item["pioneer_player_id"]
                ir = spec_item["ir"]

                guided_opus = RigGuidedLiveOpusProvider(
                    inner=base_opus,
                    target_rig=spec_item["target_rig"],
                    preview_colors_rgb=spec_item["preview_colors_rgb"],
                )

                print(f"\n>>> [LIVE OPUS 5.5 GENESIS - ] {fkey} ({hero_arch}) ...")
                res = await route_and_compile_species(
                    ir=ir,
                    player_id=pioneer_id,
                    repo=repo,
                    genesis_provider=guided_opus,
                    shell_synthesizer=make_wave6_blender_synthesizer(hero_arch),
                    shells_out_dir=SHELLS_OUT_DIR,
                    m1_rig_compat=True,
                )

                assert res.branch == "FIRST_DISCOVERY_GENESIS", f"Expected Branch 3, got {res.branch}"
                assert res.genesis_meta is not None and not res.genesis_meta.is_mock
                assert res.shell_output is not None

                bp_dict = res.blueprint.model_dump(mode="json")
                tpl_dict = res.species_template.model_dump(mode="json")

                # Ensure vivid, 100% accurate material-matched origin_quirk (<= 80 chars)
                bp_dict["personal_identity"]["origin_quirk"] = str(spec_item["material_origin_quirk"])[:80]

                # 1. Strict Draft 2020-12 JSON Schema validation
                bp_validator.validate(bp_dict)
                tpl_validator.validate(tpl_dict)

                # 2. Strict 1000-pt Budget & 4-Law Counterplay validation (12/12 APPROVED!)
                cb = res.blueprint.combat_budget
                assert cb.stats_pts == 350, f"stats_pts={cb.stats_pts} != 350"
                assert cb.passive_pts == 150, f"passive_pts={cb.passive_pts} != 150"
                assert 475 <= cb.abilities_pts <= 500, f"abilities_pts={cb.abilities_pts} out of [475, 500]"
                assert 975 <= cb.total_pts <= 1000, f"total_pts={cb.total_pts} out of [975, 1000]"
                assert len(res.blueprint.abilities) == 4
                for abl in res.blueprint.abilities:
                    audit = validate_ability_dag(abl)
                    assert audit.status == "APPROVED" and not audit.violations, (
                        f"4-Law violation on {abl.ability_id}: {audit.violations}"
                    )
                    approved_abilities_total += 1

                # 3. Safe shell slug checks (^[a-z0-9_]{1,64}$) & <= 4,500 tris total cap
                mp = res.blueprint.morphology.modular_parts
                assert mp.back_shell.startswith("shell:") and mp.head_crest.startswith("shell:")
                torso_slug = mp.back_shell.removeprefix("shell:")
                crest_slug = mp.head_crest.removeprefix("shell:")
                assert SAFE_SLUG_RE.match(torso_slug), f"Unsafe torso slug: {torso_slug!r}"
                assert SAFE_SLUG_RE.match(crest_slug), f"Unsafe crest slug: {crest_slug!r}"
                species_tris = res.shell_output.torso.tri_count + res.shell_output.crest.tri_count
                assert species_tris <= MAX_SPECIES_TOTAL_TRIS, (
                    f"{res.blueprint.display_name} tris={species_tris} > {MAX_SPECIES_TOTAL_TRIS}"
                )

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
                    "preferred_rig_template": spec_item["preferred_rig_template"],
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
                    "total_tris": species_tris,
                    "shell_qa_passed": True,
                }
                telemetry_rows.append(tel_entry)

                print(
                    f"  OK! {res.blueprint.display_name} ({res.blueprint.species_id}) | "
                    f"rig={res.m1_playable_rig} | budget={cb.total_pts}/1000 | "
                    f"latency={meta.latency_ms}ms | cost=${meta.cost_micro_usd / 1_000_000.0:.6f} | "
                    f"tris={res.shell_output.torso.tri_count}+{res.shell_output.crest.tri_count}={species_tris}"
                )

                blueprints_out.append(bp_dict)
                discovered_entries_out.append(
                    {
                        "fixture_key": fkey,
                        "hero_archetype": hero_arch,
                        "city_home": spec_item["city_home"],
                        "route_branch": res.branch,
                        "m1_playable_rig": res.m1_playable_rig,
                        "preferred_rig_template": spec_item["preferred_rig_template"],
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
                            "total_tris": species_tris,
                            "qa_passed": True,
                        },
                    }
                )

            assert approved_abilities_total == 12, f"Expected 12/12 APPROVED abilities, got {approved_abilities_total}"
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
                "wave": "wave6_d_live_opus_genesis",
                "generated_utc": utc_now_iso(),
                "species_count": len(blueprints_out),
                "live_opus_summary": {
                    "model_id": "claude-opus-5-5",
                    "species_minted": len(blueprints_out),
                    "abilities_approved": approved_abilities_total,
                    "total_latency_ms": total_latency_ms,
                    "total_cost_micro_usd": total_cost_micro_usd,
                    "total_cost_usd": round(total_cost_micro_usd / 1_000_000.0, 6),
                    "budget_cap_usd": 0.50,
                    "contact_sheet_relpath": "tools/creature-lab/outputs/shells/wave6_shells_contact_sheet.png",
                    "species": telemetry_rows,
                },
                "blueprints": blueprints_out,
                "discovered_species": discovered_entries_out,
            }
            WAVE6_FIXTURE_PATH.parent.mkdir(parents=True, exist_ok=True)
            WAVE6_FIXTURE_PATH.write_text(
                json.dumps(fixture_payload, indent=2, sort_keys=True) + "\n",
                encoding="utf-8",
            )

            print("\n=================================================================")
            print("WAVE 6-D LIVE CLAUDE OPUS 5.5 GENESIS + BLENDER 5.2 QA COMPLETE!")
            print("=================================================================")
            print(json.dumps(fixture_payload["live_opus_summary"], indent=2))
            print(f"Fixture written : {WAVE6_FIXTURE_PATH}")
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
    parser.add_argument("--hero-archetype", type=str, default="", help="moka_pot | ramen_bowl | typewriter")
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
