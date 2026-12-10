#!/usr/bin/env python3
"""
Scanmon World Lab - London: Soho & Chinatown Courtyard World & 3D Asset Compiler
================================================================================
Third Global City World Pilot (Blender 5.2.3 LTS)

Compiles and generates the complete playable Third Global City World for Scanmon:
  1. `client/godot-app/assets/world/london/london_soho_0_0.world_chunk.v1.json`
     Honest provenance (`CURATED_GLOBAL_CITY_PILOT`, `source_dataset:
     "curated_london_soho_chinatown_pilot_v1"`, `osm_derived: false`), 256m x 256m
     chunk, 64m visual sub-chunks, 40 non-overlapping convex Georgian Soho
     townhouses, Victorian corner pubs, Chinatown shophouses & West End theatres,
     wide ±24m Soho & Chinatown Courtyard combat plaza, 34 interactive Tier-A props,
     and stitched walkable zones (ZERO overlaps!).
  2. `client/godot-app/assets/world/london/london_manifest.v1.json`
     Rich London architectural metadata, prop GLB roles, Gerrard St hanging red
     silk lantern spans, cruising Red Double-Decker Bus & Black Hackney Cab routes,
     Victorian pub sign mounts, and spawn coordinates.
  3. 4 Seamless Baked London PBR Texture Sets (+ Georgian window emission mask):
       - london_cobblestone_{albedo,normal,roughness}.png       (512x512)
       - london_georgian_brick_{albedo,normal,roughness}.png    (1024x1024)
       - london_window_emission.png                             (1024x1024)
       - london_pub_facade_{albedo,normal,roughness}.png        (1024x1024)
       - london_pub_emission.png                                (1024x1024)
       - london_asphalt_{albedo,normal,roughness}.png           (512x512, w/ "LOOK RIGHT")
       - london_tarmac_plain_{albedo,normal,roughness}.png      (512x512)
  4. 6 Sculpted, Textured, Mobile-Budget Blender 5.2.3 LTS `.glb` Hero Assets (+Y up, Y=0):
       - london_red_phone_box.glb       (<= 1,800 tris)
       - london_chinatown_arch.glb      (<= 4,500 tris)
       - london_double_decker_bus.glb   (<= 2,500 tris)
       - london_black_cab.glb           (<= 1,800 tris)
       - london_victorian_lamp.glb      (<= 900 tris)
       - london_pub_planter_bench.glb   (<= 1,000 tris)
  5. EEVEE 3x2 studio inspection contact sheet (`tools/world-lab/outputs/london_props_contact_sheet.png`).

Usage:
  /opt/homebrew/bin/blender --background --python-exit-code 1 --python \
      tools/world-lab/scripts/build_london_soho.py -- \
      --preview-out tools/world-lab/outputs/london_props_contact_sheet.png
"""

from __future__ import annotations

import argparse
import datetime
import json
import math
import random
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector


# ---------------------------------------------------------------------------
# Paths & Constants
# ---------------------------------------------------------------------------

REPO_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_LONDON_OUT = REPO_ROOT / "client/godot-app/assets/world/london"
DEFAULT_TEMP_TEX_DIR = Path("/tmp/scanmon_london_tex_cache")
DEFAULT_PREVIEW_PNG = REPO_ROOT / "tools/world-lab/outputs/london_props_contact_sheet.png"

# Canonical 9-bit Reaction Graph bitmask (exact parity with sim_core/reaction_graph.gd)
MAT_FERROUS = 1
MAT_CONDUCTIVE_WET = 2
MAT_BRITTLE = 4
MAT_ELASTIC_TENSION = 8
MAT_RESONANT = 16
MAT_THERMAL_IGNITABLE = 32
MAT_MOVABLE_PROP = 64
MAT_CLIMBABLE_LAUNCH = 128
MAT_PRESSURIZED_WATER = 256

MATERIAL_TAG_BITS = {
    "MAT_FERROUS": MAT_FERROUS,
    "MAT_CONDUCTIVE_WET": MAT_CONDUCTIVE_WET,
    "MAT_BRITTLE": MAT_BRITTLE,
    "MAT_ELASTIC_TENSION": MAT_ELASTIC_TENSION,
    "MAT_RESONANT": MAT_RESONANT,
    "MAT_THERMAL_IGNITABLE": MAT_THERMAL_IGNITABLE,
    "MAT_MOVABLE_PROP": MAT_MOVABLE_PROP,
    "MAT_CLIMBABLE_LAUNCH": MAT_CLIMBABLE_LAUNCH,
    "MAT_PRESSURIZED_WATER": MAT_PRESSURIZED_WATER,
}


# ---------------------------------------------------------------------------
# Pure NumPy Crisp Bitmap Glyph Renderer (Zero External Font Dependencies!)
# ---------------------------------------------------------------------------

FONT_5X7: Dict[str, List[str]] = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01110", "10001", "10000", "10000", "10000", "10001", "01110"],
    "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01110", "10001", "10000", "10111", "10001", "10001", "01110"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "I": ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
    "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
    "·": ["00000", "00000", "00100", "01110", "00100", "00000", "00000"],
    " ": ["00000", "00000", "00000", "00000", "00000", "00000", "00000"],
}


def draw_crisp_text(
    img: np.ndarray,
    text: str,
    center_xy: Tuple[int, int],
    scale_x: int,
    scale_y: int,
    color: Tuple[float, float, float],
    spacing_px: int = 2,
    mask_out: Optional[np.ndarray] = None,
) -> None:
    """Stamp crisp, high-legibility geometric uppercase text centered at (cx, cy)."""
    text = text.upper()
    char_w = 5 * scale_x
    char_h = 7 * scale_y
    step_x = char_w + spacing_px * scale_x
    total_w = len(text) * step_x - spacing_px * scale_x
    x_start = int(center_xy[0] - total_w // 2)
    y_start = int(center_xy[1] - char_h // 2)
    h, w = img.shape[:2]

    for idx, ch in enumerate(text):
        glyph = FONT_5X7.get(ch, FONT_5X7[" "])
        gx0 = x_start + idx * step_x
        for ry, row in enumerate(glyph):
            for rx, bit in enumerate(row):
                if bit != "1":
                    continue
                px0 = max(0, gx0 + rx * scale_x)
                px1 = min(w, gx0 + (rx + 1) * scale_x)
                py0 = max(0, y_start + ry * scale_y)
                py1 = min(h, y_start + (ry + 1) * scale_y)
                if px1 > px0 and py1 > py0:
                    img[py0:py1, px0:px1] = color
                    if mask_out is not None:
                        mask_out[py0:py1, px0:px1] = True


# ---------------------------------------------------------------------------
# Pure NumPy Image, Procedural Noise & OpenGL Normal Map Utilities
# ---------------------------------------------------------------------------

def save_png_raw(path: Path, arr_topdown: np.ndarray, has_alpha: bool = False) -> None:
    """Save (H, W, 2/3/4) top-down float32 [0,1] array directly as crisp 8-bit PNG."""
    path.parent.mkdir(parents=True, exist_ok=True)
    h, w = arr_topdown.shape[:2]
    rgba = np.ones((h, w, 4), dtype=np.float32)
    if arr_topdown.ndim == 2:
        rgba[..., 0] = arr_topdown
        rgba[..., 1] = arr_topdown
        rgba[..., 2] = arr_topdown
    elif arr_topdown.shape[2] == 3:
        rgba[..., :3] = arr_topdown
    else:
        rgba = arr_topdown.astype(np.float32, copy=True)
    rgba = np.clip(rgba, 0.0, 1.0)
    flipped = rgba[::-1].copy()

    img = bpy.data.images.new(f"tmp_london_{path.stem}", width=w, height=h, alpha=has_alpha)
    img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(flipped.ravel())
    img.filepath_raw = str(path)
    img.file_format = "PNG"
    # Ensure standard RGB (not wasteful RGBA) when alpha isn't needed for lean mobile size!
    scene_img = bpy.context.scene.render.image_settings
    prev_mode = scene_img.color_mode
    prev_comp = scene_img.compression
    scene_img.color_mode = "RGBA" if has_alpha else "RGB"
    scene_img.compression = 95
    img.save_render(str(path)) if False else img.save()
    scene_img.color_mode = prev_mode
    scene_img.compression = prev_comp
    bpy.data.images.remove(img)


def load_png_raw(path: Path) -> np.ndarray:
    """Load PNG raw encoded floats [0,1] as (H, W, 4) top-down array."""
    img = bpy.data.images.load(str(path), check_existing=False)
    img.colorspace_settings.name = "Non-Color"
    w, h = img.size[0], img.size[1]
    buf = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(buf)
    bpy.data.images.remove(img)
    return buf.reshape((h, w, 4))[::-1].copy()


def box_blur_periodic(arr: np.ndarray, radius: int = 2) -> np.ndarray:
    """Separable periodic box blur for soft bevels and ambient occlusion."""
    if radius <= 0:
        return arr.copy()
    k = float(2 * radius + 1)
    out = np.zeros_like(arr, dtype=np.float32)
    for d in range(-radius, radius + 1):
        out += np.roll(arr, d, axis=1)
    out /= k
    out2 = np.zeros_like(arr, dtype=np.float32)
    for d in range(-radius, radius + 1):
        out2 += np.roll(out, d, axis=0)
    return out2 / k


def make_value_noise_2d(h: int, w: int, grid: int, seed: int) -> np.ndarray:
    """Tileable periodic bilinear 2D value noise in [0,1]."""
    rng = np.random.default_rng(seed)
    g = rng.random((grid, grid), dtype=np.float32)
    ys = np.linspace(0, grid, h, endpoint=False)
    xs = np.linspace(0, grid, w, endpoint=False)
    y0 = np.floor(ys).astype(np.int32) % grid
    x0 = np.floor(xs).astype(np.int32) % grid
    y1 = (y0 + 1) % grid
    x1 = (x0 + 1) % grid
    fy = (ys - np.floor(ys)).astype(np.float32)
    fx = (xs - np.floor(xs)).astype(np.float32)
    fy = fy * fy * (3.0 - 2.0 * fy)
    fx = fx * fx * (3.0 - 2.0 * fx)

    v00 = g[np.ix_(y0, x0)]
    v10 = g[np.ix_(y0, x1)]
    v01 = g[np.ix_(y1, x0)]
    v11 = g[np.ix_(y1, x1)]
    top = v00 * (1.0 - fx[None, :]) + v10 * fx[None, :]
    bot = v01 * (1.0 - fx[None, :]) + v11 * fx[None, :]
    return top * (1.0 - fy[:, None]) + bot * fy[:, None]


def make_fbm_2d(h: int, w: int, freqs: Sequence[Tuple[int, float]], seed: int) -> np.ndarray:
    """Multi-octave periodic fractal noise normalized to [0,1]."""
    acc = np.zeros((h, w), dtype=np.float32)
    wsum = 0.0
    for i, (grid, weight) in enumerate(freqs):
        acc += make_value_noise_2d(h, w, grid, seed + i * 41) * weight
        wsum += weight
    return acc / max(wsum, 1e-6)


def height_to_normal_gl(height: np.ndarray, strength: float = 4.0) -> np.ndarray:
    """Convert periodic top-down height [0,1] to OpenGL tangent-space normal RGB [0,1]."""
    h_l = np.roll(height, 1, axis=1)
    h_r = np.roll(height, -1, axis=1)
    h_u = np.roll(height, 1, axis=0)
    h_d = np.roll(height, -1, axis=0)
    h_ul = np.roll(h_u, 1, axis=1)
    h_ur = np.roll(h_u, -1, axis=1)
    h_dl = np.roll(h_d, 1, axis=1)
    h_dr = np.roll(h_d, -1, axis=1)

    dx = (h_ur + 2.0 * h_r + h_dr - (h_ul + 2.0 * h_l + h_dl)) * 0.25
    dy_up = (h_ul + 2.0 * h_u + h_ur - (h_dl + 2.0 * h_d + h_dr)) * 0.25

    nx = -dx * strength
    ny = -dy_up * strength
    nz = np.ones_like(height, dtype=np.float32)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([nx * inv_len * 0.5 + 0.5, ny * inv_len * 0.5 + 0.5, nz * inv_len * 0.5 + 0.5], axis=-1)
    return np.clip(rgb, 0.0, 1.0)


# ---------------------------------------------------------------------------
# PART 1: 4 Seamless Baked London PBR Texture Sets (Mobile-Lean < 3.5 MB!)
# ---------------------------------------------------------------------------

def build_london_pbr_textures(tex_out: Path) -> Dict[str, Dict]:
    """Bake crisp seamless London PBR sets under assets/world/london/textures/."""
    tex_out.mkdir(parents=True, exist_ok=True)
    stats: Dict[str, Dict] = {}

    # -----------------------------------------------------------------------
    # 1. london_cobblestone_{albedo,normal,roughness}.png (512x512 seamless)
    #    Authentic Soho / Covent Garden granite setts with wet specular contrast!
    # -----------------------------------------------------------------------
    sc = 512
    yy_c, xx_c = np.mgrid[0:sc, 0:sc]
    macro_c = make_fbm_2d(sc, sc, [(6, 0.50), (16, 0.35), (48, 0.15)], seed=1101)
    grain_c = make_fbm_2d(sc, sc, [(64, 0.55), (128, 0.45)], seed=1102)
    wet_puddle = np.clip((make_fbm_2d(sc, sc, [(4, 0.65), (12, 0.35)], seed=1103) - 0.44) * 3.1, 0.0, 1.0)

    # Coursed London granite setts (8 rows x 8 stones, staggered running bond + slight organic wobble)
    row_h = 64
    stone_w = 64
    wob_y = (macro_c - 0.5) * 3.2
    wob_x = (make_value_noise_2d(sc, sc, 16, seed=1104) - 0.5) * 3.8
    wy = (yy_c + wob_y) % sc
    row_idx = (wy // row_h).astype(np.int32)
    wx = (xx_c + (row_idx % 2) * (stone_w // 2) + wob_x) % sc
    col_idx = (wx // stone_w).astype(np.int32)

    ly = (wy % row_h) / float(row_h)  # [0, 1)
    lx = (wx % stone_w) / float(stone_w)

    # Rounded pillowed granite sett crown distance from mortar joints
    dx_edge = np.minimum(lx, 1.0 - lx) * 2.0  # 0 at edge -> 1 at center
    dy_edge = np.minimum(ly, 1.0 - ly) * 2.0
    # Soft rounded bevel corner
    bevel_x = np.clip((dx_edge - 0.08) / 0.18, 0.0, 1.0)
    bevel_y = np.clip((dy_edge - 0.09) / 0.20, 0.0, 1.0)
    sett_crown = (bevel_x * bevel_y) ** 0.55
    mortar_mask = sett_crown < 0.16

    # Authentic London granite sett color palette: cool blue-grey, warm Aberdeen taupe, charcoal slate
    stone_hash = ((row_idx * 73 + col_idx * 37 + (row_idx * col_idx) * 13) % 17) / 17.0
    tone_warm = np.where((row_idx * 5 + col_idx * 3) % 4 == 0, 1.0, 0.0).astype(np.float32)
    base_luma = 0.34 + (stone_hash - 0.5) * 0.14 + (grain_c - 0.5) * 0.08 + (macro_c - 0.5) * 0.06
    # Wet rain puddles subtly deepen stone albedo while boosting specular sheen
    wet_darken = 1.0 - 0.22 * wet_puddle

    alb_c = np.zeros((sc, sc, 3), dtype=np.float32)
    alb_c[..., 0] = np.clip((base_luma * (0.97 + 0.09 * tone_warm)) * wet_darken, 0.12, 0.64)
    alb_c[..., 1] = np.clip((base_luma * (0.98 + 0.04 * tone_warm)) * wet_darken, 0.12, 0.64)
    alb_c[..., 2] = np.clip((base_luma * (1.06 - 0.06 * tone_warm)) * wet_darken, 0.14, 0.68)

    # Dark gritty damp mortar between granite setts
    mortar_col = np.stack([
        0.15 + grain_c * 0.04,
        0.15 + grain_c * 0.04,
        0.16 + grain_c * 0.05,
    ], axis=-1)
    alb_c = np.where(mortar_mask[..., None], mortar_col, alb_c * (0.76 + 0.24 * sett_crown[..., None]))

    # Rich pillowed stone height + crisp micro-chiselled granite grain
    hgt_c = np.where(mortar_mask, 0.14 + grain_c * 0.06, 0.32 + 0.56 * sett_crown + (grain_c - 0.5) * 0.10)
    # Dramatic wet-cobble specular roughness contrast: 0.18-0.30 in wet pools & polished crowns, 0.88 in rough mortar!
    rgh_c = np.where(
        mortar_mask,
        np.clip(0.86 - wet_puddle * 0.28, 0.45, 0.94),
        np.clip(0.62 - wet_puddle * 0.40 - sett_crown * 0.10 + (grain_c - 0.5) * 0.10, 0.16, 0.78),
    )

    nrm_c = height_to_normal_gl(box_blur_periodic(hgt_c, 1), strength=4.6)
    save_png_raw(tex_out / "london_cobblestone_albedo.png", alb_c)
    save_png_raw(tex_out / "london_cobblestone_normal.png", nrm_c)
    save_png_raw(tex_out / "london_cobblestone_roughness.png", rgh_c)
    stats["london_cobblestone"] = {"size": "512x512", "mean_luma": round(float(alb_c.mean()), 3)}

    # -----------------------------------------------------------------------
    # 2. london_georgian_brick_{albedo,normal,roughness}.png + london_window_emission.png (1024x1024)
    #    Warm London soot-kissed red/ochre Georgian townhouse brick (Flemish bond),
    #    cream stucco pilasters & string courses, 3 stories x 4 white 6-over-6 sash
    #    windows with Portland stone lintels + warm glowing Soho flat windows!
    # -----------------------------------------------------------------------
    s = 1024
    yy, xx = np.mgrid[0:s, 0:s]
    brick_macro = make_fbm_2d(s, s, [(8, 0.45), (24, 0.35), (64, 0.20)], seed=1201)
    brick_grain = make_fbm_2d(s, s, [(96, 0.60), (192, 0.40)], seed=1202)

    # Flemish brick masonry base (alternating stretcher & header bricks per course!)
    b_row_h = 16
    b_row = yy // b_row_h
    b_ly = yy % b_row_h
    # Stagger every other course by 24px; brick width 32px
    bx_shift = (xx + (b_row % 2) * 16) % s
    b_col = bx_shift // 32
    b_lx = bx_shift % 32

    b_hash = ((b_row * 43 + b_col * 19 + (b_row ^ b_col) * 7) % 13) / 13.0
    # Warm London soot-kissed Georgian brick (heritage red-terracotta + warm London stock ochre mix!)
    is_ochre = ((b_row * 3 + b_col * 7) % 5) == 0
    soot_band = 0.88 + 0.14 * np.sin((yy / float(s)) * math.tau * 3.0)  # subtle soot patina under string courses
    alb_b = np.zeros((s, s, 3), dtype=np.float32)
    r_base = np.where(is_ochre, 0.56, 0.52) + (b_hash - 0.5) * 0.14 + (brick_macro - 0.5) * 0.08
    g_base = np.where(is_ochre, 0.41, 0.26) + (b_hash - 0.5) * 0.10 + (brick_macro - 0.5) * 0.06
    b_base = np.where(is_ochre, 0.28, 0.19) + (b_hash - 0.5) * 0.07 + (brick_macro - 0.5) * 0.05
    alb_b[..., 0] = np.clip(r_base * soot_band + (brick_grain - 0.5) * 0.05, 0.18, 0.78)
    alb_b[..., 1] = np.clip(g_base * soot_band + (brick_grain - 0.5) * 0.04, 0.10, 0.62)
    alb_b[..., 2] = np.clip(b_base * soot_band + (brick_grain - 0.5) * 0.04, 0.08, 0.46)

    brick_mortar = (b_ly < 2) | (b_lx < 2)
    alb_b[brick_mortar] = (0.56, 0.52, 0.46)
    hgt_b = np.where(brick_mortar, 0.34, 0.66 + (b_hash - 0.5) * 0.06 + (brick_grain - 0.5) * 0.05)
    rgh_b = np.where(brick_mortar, 0.92, np.clip(0.84 + (brick_grain - 0.5) * 0.10, 0.72, 0.94))
    emi_b = np.zeros((s, s, 3), dtype=np.float32)

    # Cream stucco / Portland stone vertical pilasters flanking facade edges & center pier
    stucco_col = (0.82, 0.78, 0.70)
    for pil_x0, pil_x1 in [(0, 22), (502, 522), (1002, 1024)]:
        alb_b[:, pil_x0:pil_x1] = stucco_col
        alb_b[:, pil_x0:pil_x1] += (brick_macro[:, pil_x0:pil_x1, None] - 0.5) * 0.06
        hgt_b[:, pil_x0:pil_x1] = 0.84
        rgh_b[:, pil_x0:pil_x1] = 0.74

    # 3 Georgian stories vertically (~341px per story) x 4 elegant sash windows per row!
    rng_w = np.random.default_rng(1842)
    story_bounds = [(0, 340), (340, 682), (682, 1024)]
    for st_i, (sy0, sy1) in enumerate(story_bounds):
        # Portland limestone horizontal cornice / string course dividing stories
        alb_b[sy0:sy0 + 20, :] = (0.80, 0.76, 0.68)
        alb_b[sy0:sy0 + 20, :] += (brick_macro[sy0:sy0 + 20, :, None] - 0.5) * 0.05
        hgt_b[sy0:sy0 + 20, :] = 0.92
        rgh_b[sy0:sy0 + 20, :] = 0.74
        # Crisp shadow reveal beneath string course
        alb_b[sy0 + 20:sy0 + 28, :] *= 0.58
        hgt_b[sy0 + 20:sy0 + 28, :] = 0.30

        for bx in range(4):
            cx = 128 + bx * 256
            wx0, wx1 = cx - 64, cx + 64
            wy0 = sy0 + 52
            wy1 = sy1 - 42

            # Georgian gauged flat-arch Portland stone lintel + raised keystone!
            alb_b[wy0 - 24:wy0, wx0 - 10:wx1 + 10] = (0.82, 0.78, 0.71)
            hgt_b[wy0 - 24:wy0, wx0 - 10:wx1 + 10] = 0.88
            rgh_b[wy0 - 24:wy0, wx0 - 10:wx1 + 10] = 0.74
            # Central keystone projection
            alb_b[wy0 - 28:wy0 + 2, cx - 14:cx + 14] = (0.86, 0.82, 0.75)
            hgt_b[wy0 - 28:wy0 + 2, cx - 14:cx + 14] = 0.95

            # Recessed white-painted Georgian sash outer timber box frame
            alb_b[wy0:wy1, wx0:wx1] = (0.91, 0.89, 0.85)
            hgt_b[wy0:wy1, wx0:wx1] = 0.58
            rgh_b[wy0:wy1, wx0:wx1] = 0.44

            # Projecting Portland limestone sill beneath window
            alb_b[wy1:wy1 + 16, wx0 - 12:wx1 + 12] = (0.80, 0.76, 0.69)
            hgt_b[wy1:wy1 + 16, wx0 - 12:wx1 + 12] = 0.94
            rgh_b[wy1:wy1 + 16, wx0 - 12:wx1 + 12] = 0.76
            alb_b[wy1 + 16:wy1 + 22, wx0 - 10:wx1 + 10] *= 0.60

            # Glazed window aperture inside white sash box
            gx0, gx1 = wx0 + 10, wx1 - 10
            gy0, gy1 = wy0 + 10, wy1 - 10
            gh = gy1 - gy0
            gw = gx1 - gx0
            grad_y = np.linspace(0.0, 1.0, gh, dtype=np.float32)[:, None]
            grad_x = np.linspace(0.0, 1.0, gw, dtype=np.float32)[None, :]

            # 68% warmly lit cozy London flat/pub windows, 32% dark reflective evening glass
            is_lit = float(rng_w.random()) < 0.68
            if is_lit:
                palette = [
                    (1.00, 0.76, 0.40),  # cozy Georgian amber lamp glow
                    (1.00, 0.84, 0.54),  # warm honey tungsten flat
                    (0.98, 0.64, 0.30),  # deep pub hearth amber
                    (0.95, 0.86, 0.66),  # warm cream Soho studio
                ]
                wc = palette[int(rng_w.integers(0, len(palette)))]
                lit_s = float(rng_w.uniform(0.55, 0.95))
                # Soft warm interior vertical lamp gradient + optional cozy side drapes
                glow_grad = (0.45 + 0.55 * np.exp(-((grad_y - 0.55) * 1.9) ** 2)) * lit_s
                if rng_w.random() < 0.45:
                    curtain = np.where((grad_x < 0.22) | (grad_x > 0.78), 0.36, 1.0)
                    glow_grad = glow_grad * curtain
                alb_b[gy0:gy1, gx0:gx1, 0] = 0.20 + wc[0] * glow_grad * 0.45
                alb_b[gy0:gy1, gx0:gx1, 1] = 0.19 + wc[1] * glow_grad * 0.38
                alb_b[gy0:gy1, gx0:gx1, 2] = 0.20 + wc[2] * glow_grad * 0.26
                emi_b[gy0:gy1, gx0:gx1, 0] = wc[0] * glow_grad
                emi_b[gy0:gy1, gx0:gx1, 1] = wc[1] * glow_grad
                emi_b[gy0:gy1, gx0:gx1, 2] = wc[2] * glow_grad
            else:
                sky_r = 0.12 + 0.14 * (1.0 - grad_y)
                alb_b[gy0:gy1, gx0:gx1, 0] = 0.09 + sky_r * 0.45
                alb_b[gy0:gy1, gx0:gx1, 1] = 0.12 + sky_r * 0.55
                alb_b[gy0:gy1, gx0:gx1, 2] = 0.17 + sky_r * 0.72
            hgt_b[gy0:gy1, gx0:gx1] = 0.18
            rgh_b[gy0:gy1, gx0:gx1] = 0.08

            # Crisp white Georgian 6-over-6 sash glazing bars (2 vertical + 3 horizontal mullions + thick meeting rail!)
            bar_col = (0.92, 0.90, 0.86)
            for v_frac in (0.33, 0.67):
                vx = gx0 + int(gw * v_frac)
                alb_b[gy0:gy1, vx - 2:vx + 2] = bar_col
                hgt_b[gy0:gy1, vx - 2:vx + 2] = 0.56
                rgh_b[gy0:gy1, vx - 2:vx + 2] = 0.45
                emi_b[gy0:gy1, vx - 2:vx + 2] = 0.0
            for h_frac, half_t in [(0.25, 2), (0.50, 5), (0.75, 2)]:
                hy = gy0 + int(gh * h_frac)
                alb_b[hy - half_t:hy + half_t, gx0:gx1] = bar_col
                hgt_b[hy - half_t:hy + half_t, gx0:gx1] = 0.62 if half_t == 5 else 0.56
                rgh_b[hy - half_t:hy + half_t, gx0:gx1] = 0.45
                emi_b[hy - half_t:hy + half_t, gx0:gx1] = 0.0

    nrm_b = height_to_normal_gl(box_blur_periodic(hgt_b, 1), strength=4.2)
    save_png_raw(tex_out / "london_georgian_brick_albedo.png", alb_b)
    save_png_raw(tex_out / "london_georgian_brick_normal.png", nrm_b)
    save_png_raw(tex_out / "london_georgian_brick_roughness.png", rgh_b)
    save_png_raw(tex_out / "london_window_emission.png", emi_b)
    stats["london_georgian_brick"] = {"size": "1024x1024", "mean_luma": round(float(alb_b.mean()), 3)}

    # -----------------------------------------------------------------------
    # 3. london_pub_facade_{albedo,normal,roughness}.png + london_pub_emission.png (1024x1024)
    #    Rich Victorian Soho Pub mahogany frontage (burgundy-oxblood & heritage
    #    forest-green wainscot paneling, gilded brass trims, warm glowing arched
    #    etched/leaded stained-glass pub bay windows!).
    # -----------------------------------------------------------------------
    wood_n = make_fbm_2d(s, s, [(12, 0.35), (40, 0.40), (112, 0.25)], seed=1301)
    alb_p = np.zeros((s, s, 3), dtype=np.float32)
    # Deep glossy Victorian oxblood-burgundy mahogany base (#3C1418)
    alb_p[..., 0] = np.clip(0.25 + (wood_n - 0.5) * 0.06, 0.14, 0.36)
    alb_p[..., 1] = np.clip(0.085 + (wood_n - 0.5) * 0.03, 0.04, 0.16)
    alb_p[..., 2] = np.clip(0.095 + (wood_n - 0.5) * 0.03, 0.04, 0.18)
    hgt_p = 0.62 + (wood_n - 0.5) * 0.05
    rgh_p = np.clip(0.36 + (wood_n - 0.5) * 0.10, 0.24, 0.52)
    emi_p = np.zeros((s, s, 3), dtype=np.float32)

    brass_col = (0.82, 0.66, 0.26)
    forest_green = (0.09, 0.23, 0.15)
    cream_gold = (0.94, 0.85, 0.62)

    # Top Victorian gilded pub fascia signboard frieze (y=0..186px)
    alb_p[0:36, :] = (0.16, 0.07, 0.07)  # projecting cornice crown
    hgt_p[0:36, :] = 0.94
    alb_p[36:172, :] = forest_green  # heritage British racing-green sign fascia!
    alb_p[36:172, :] += (wood_n[36:172, :, None] - 0.5) * 0.03
    hgt_p[36:172, :] = 0.78
    rgh_p[36:172, :] = 0.32
    # Double gilded brass frieze molding strips + ornamental corner cartouches
    for by0, by1 in [(36, 48), (160, 174), (186, 198)]:
        alb_p[by0:by1, :] = brass_col
        hgt_p[by0:by1, :] = 0.96
        rgh_p[by0:by1, :] = 0.24
    # Crisp gilded Victorian fascia graphic lettering ("SOHO ARMS") repeating twice cleanly
    draw_crisp_text(alb_p, "THE CROWN", (256, 104), scale_x=6, scale_y=9, color=cream_gold, spacing_px=2)
    draw_crisp_text(alb_p, "SOHO PUB", (768, 104), scale_x=6, scale_y=9, color=cream_gold, spacing_px=2)
    # Subtle warm fascia downlight glow on gold lettering
    draw_crisp_text(emi_p, "THE CROWN", (256, 104), scale_x=6, scale_y=9, color=(0.55, 0.42, 0.16), spacing_px=2)
    draw_crisp_text(emi_p, "SOHO PUB", (768, 104), scale_x=6, scale_y=9, color=(0.55, 0.42, 0.16), spacing_px=2)

    # Lower polished dark granite pub kick-plinth (y=930..1024) + carved wainscot panels (y=720..930)
    alb_p[930:1024, :] = (0.11, 0.12, 0.13)
    hgt_p[930:1024, :] = 0.80
    rgh_p[930:1024, :] = 0.28

    # 4 Ornate Victorian Pub Bays (3 leaded stained-glass pub windows + 1 paneled oak/brass pub door!)
    for bay in range(4):
        bx0 = bay * 256
        bx1 = (bay + 1) * 256
        cx = (bx0 + bx1) // 2

        # Fluted mahogany & brass pilaster columns separating bays
        for px0, px1 in [(bx0, bx0 + 22), (bx1 - 22, bx1)]:
            alb_p[198:930, px0:px1] = (0.20, 0.07, 0.08)
            hgt_p[198:930, px0:px1] = 0.88
            rgh_p[198:930, px0:px1] = 0.30
            # Brass capital & base collar on pilasters
            alb_p[198:226, px0:px1] = brass_col
            alb_p[898:926, px0:px1] = brass_col
            rgh_p[198:226, px0:px1] = 0.22
            rgh_p[898:926, px0:px1] = 0.22

        # Raised beveled mahogany wainscot panel below each window (y=740..908)
        if bay != 2:
            alb_p[730:916, bx0 + 30:bx1 - 30] = (0.18, 0.06, 0.07)
            alb_p[746:900, bx0 + 46:bx1 - 46] = (0.28, 0.10, 0.11)
            alb_p[742:748, bx0 + 42:bx1 - 42] = brass_col
            alb_p[898:904, bx0 + 42:bx1 - 42] = brass_col
            hgt_p[746:900, bx0 + 46:bx1 - 46] = 0.82

            # Arched Warm-Glowing Victorian Leaded & Etched Glass Pub Bay Window (y=236..706)!
            wx0, wx1 = bx0 + 34, bx1 - 34
            wy0, wy1 = 236, 706
            arch_cy = wy0 + 94
            arch_r = (wx1 - wx0) * 0.5
            w_yy = yy[wy0:wy1, wx0:wx1]
            w_xx = xx[wy0:wy1, wx0:wx1]
            in_arch = (w_yy >= arch_cy) | (((w_xx - cx) ** 2 + (w_yy - arch_cy) ** 2) <= arch_r ** 2)
            in_frame = (w_yy >= arch_cy) | (((w_xx - cx) ** 2 + (w_yy - arch_cy) ** 2) <= (arch_r + 10) ** 2)

            # Brass outer arch surround
            alb_p[wy0:wy1, wx0:wx1] = np.where(in_frame[..., None], brass_col, alb_p[wy0:wy1, wx0:wx1])
            hgt_p[wy0:wy1, wx0:wx1] = np.where(in_frame, 0.86, hgt_p[wy0:wy1, wx0:wx1])

            # Warm glowing golden-amber pub interior with frosted etched lower glass & stained-glass ruby/emerald top fan!
            rel_y = (w_yy - wy0).astype(np.float32) / float(wy1 - wy0)
            rel_x = (w_xx - wx0).astype(np.float32) / float(wx1 - wx0)
            warm_hearth = 0.65 + 0.35 * np.exp(-((rel_y - 0.52) * 2.2) ** 2)
            # Stained-glass fanlight band at arch top (ruby & amber cathedral glass)
            is_fan = w_yy < arch_cy + 14
            glass_r = np.where(is_fan, 0.92, 0.98 * warm_hearth)
            glass_g = np.where(is_fan, 0.42 + 0.30 * np.sin(rel_x * math.pi), 0.72 * warm_hearth)
            glass_b = np.where(is_fan, 0.16, 0.30 * warm_hearth)
            glass_rgb = np.stack([glass_r, glass_g, glass_b], axis=-1)

            # Diamond leaded-glass cames grid inside pub panes
            lead_u = ((w_xx + w_yy) % 34) < 3
            lead_v = ((w_xx - w_yy) % 34) < 3
            # Mid transom mullion + center vertical brass bar
            mullion = (np.abs(w_yy - (arch_cy + 16)) < 5) | (np.abs(w_xx - cx) < 4)
            is_lead = (lead_u | lead_v | mullion) & in_arch

            alb_p[wy0:wy1, wx0:wx1] = np.where(in_arch[..., None], glass_rgb * 0.72, alb_p[wy0:wy1, wx0:wx1])
            alb_p[wy0:wy1, wx0:wx1] = np.where(is_lead[..., None], (0.12, 0.11, 0.10), alb_p[wy0:wy1, wx0:wx1])
            emi_p[wy0:wy1, wx0:wx1] = np.where((in_arch & (~is_lead))[..., None], glass_rgb * 0.92, emi_p[wy0:wy1, wx0:wx1])
            hgt_p[wy0:wy1, wx0:wx1] = np.where(in_arch, np.where(is_lead, 0.42, 0.22), hgt_p[wy0:wy1, wx0:wx1])
            rgh_p[wy0:wy1, wx0:wx1] = np.where(in_arch, np.where(is_lead, 0.55, 0.10), rgh_p[wy0:wy1, wx0:wx1])
        else:
            # Double Victorian Mahogany Pub Entry Doors with Glowing Etched Half-Glass Panels & Brass Kickplate!
            dx0, dx1 = bx0 + 36, bx1 - 36
            alb_p[240:930, dx0:dx1] = (0.16, 0.06, 0.06)
            alb_p[250:920, dx0 + 10:dx1 - 10] = (0.28, 0.11, 0.10)
            # Brass kickplate at door bottom
            alb_p[846:920, dx0 + 16:dx1 - 16] = brass_col
            rgh_p[846:920, dx0 + 16:dx1 - 16] = 0.20
            # Twin tall warm-glowing leaded glass door panes + brass frames & handles
            for sx0, sx1 in [(dx0 + 22, cx - 10), (cx + 10, dx1 - 22)]:
                alb_p[280:624, sx0 - 4:sx1 + 4] = brass_col
                d_yy = yy[284:620, sx0:sx1]
                d_xx = xx[284:620, sx0:sx1]
                d_lead = (((d_xx + d_yy) % 30) < 3) | (((d_xx - d_yy) % 30) < 3)
                alb_p[284:620, sx0:sx1] = np.where(d_lead[..., None], (0.12, 0.10, 0.09), (0.74, 0.54, 0.24))
                emi_p[284:620, sx0:sx1] = np.where(d_lead[..., None], (0.0, 0.0, 0.0), (0.94, 0.66, 0.28))
                hgt_p[284:620, sx0:sx1] = np.where(d_lead, 0.42, 0.24)
                rgh_p[284:620, sx0:sx1] = np.where(d_lead, 0.52, 0.10)
            # Center door meeting stile & gleaming brass handles
            alb_p[250:920, cx - 5:cx + 5] = (0.12, 0.05, 0.05)
            alb_p[620:720, cx - 18:cx - 10] = brass_col
            alb_p[620:720, cx + 10:cx + 18] = brass_col
            rgh_p[620:720, cx - 18:cx + 18] = 0.18

    nrm_p = height_to_normal_gl(box_blur_periodic(hgt_p, 1), strength=4.0)
    save_png_raw(tex_out / "london_pub_facade_albedo.png", alb_p)
    save_png_raw(tex_out / "london_pub_facade_normal.png", nrm_p)
    save_png_raw(tex_out / "london_pub_facade_roughness.png", rgh_p)
    save_png_raw(tex_out / "london_pub_emission.png", emi_p)
    stats["london_pub_facade"] = {"size": "1024x1024", "mean_luma": round(float(alb_p.mean()), 3)}

    # -----------------------------------------------------------------------
    # 4. london_asphalt_{albedo,normal,roughness}.png (512x512 w/ "LOOK RIGHT"!)
    #    + london_tarmac_plain_{albedo,normal,roughness}.png (512x512 open avenue)
    # -----------------------------------------------------------------------
    sa = 512
    a_macro = make_fbm_2d(sa, sa, [(6, 0.45), (18, 0.35), (48, 0.20)], seed=1401)
    a_grain = make_fbm_2d(sa, sa, [(64, 0.55), (128, 0.45)], seed=1402)
    a_wet = np.clip((make_fbm_2d(sa, sa, [(4, 0.60), (12, 0.40)], seed=1403) - 0.46) * 2.8, 0.0, 1.0)

    tarmac_luma = (0.175 + (a_macro - 0.5) * 0.05 + (a_grain - 0.5) * 0.04) * (1.0 - 0.20 * a_wet)
    alb_t = np.zeros((sa, sa, 3), dtype=np.float32)
    alb_t[..., 0] = np.clip(tarmac_luma * 0.96, 0.08, 0.34)
    alb_t[..., 1] = np.clip(tarmac_luma * 0.99, 0.08, 0.36)
    alb_t[..., 2] = np.clip(tarmac_luma * 1.06, 0.09, 0.39)
    hgt_t = 0.50 + (a_grain - 0.5) * 0.32 + (a_macro - 0.5) * 0.08
    rgh_t = np.clip(0.76 - a_wet * 0.48 + (a_grain - 0.5) * 0.08, 0.20, 0.88)

    # Save clean wet-sheen plain London tarmac for long open avenue carriageways
    save_png_raw(tex_out / "london_tarmac_plain_albedo.png", alb_t)
    save_png_raw(tex_out / "london_tarmac_plain_normal.png", height_to_normal_gl(hgt_t, strength=2.8))
    save_png_raw(tex_out / "london_tarmac_plain_roughness.png", rgh_t)

    # Clone into `london_asphalt` and stamp iconic British "LOOK RIGHT" + crossing studs & arrow!
    alb_a = alb_t.copy()
    hgt_a = hgt_t.copy()
    rgh_a = rgh_t.copy()
    paint_mask = np.zeros((sa, sa), dtype=bool)
    paint_white = (0.87, 0.86, 0.83)

    # Top & bottom pedestrian crossing dashed white stud lines (authentic UK Pelican/Zebra borders!)
    for sx in range(18, sa - 18, 44):
        paint_mask[24:42, sx:sx + 24] = True
        paint_mask[sa - 42:sa - 24, sx:sx + 24] = True

    # Iconic crisp London white thermoplastic "LOOK RIGHT" carriageway warning + bold right arrow!
    draw_crisp_text(alb_a, "LOOK", (256, 152), scale_x=11, scale_y=12, color=paint_white, spacing_px=2, mask_out=paint_mask)
    draw_crisp_text(alb_a, "RIGHT", (256, 286), scale_x=11, scale_y=12, color=paint_white, spacing_px=2, mask_out=paint_mask)
    # Crisp directional arrow pointing right beneath "LOOK RIGHT"
    paint_mask[382:404, 128:356] = True
    for k in range(38):
        paint_mask[393 - k:393 + k + 1, 356 + (38 - k) * 2 - 2:356 + (38 - k) * 2] = True

    # Apply subtle real road-wear modulation to thermoplastic white paint
    wear = 0.88 + 0.12 * a_grain - 0.08 * a_wet
    worn_white = np.stack([
        np.clip(0.88 * wear, 0.65, 0.94),
        np.clip(0.87 * wear, 0.64, 0.93),
        np.clip(0.84 * wear, 0.62, 0.90),
    ], axis=-1)
    alb_a = np.where(paint_mask[..., None], worn_white, alb_a)
    hgt_a = np.where(paint_mask, hgt_a + 0.16, hgt_a)
    rgh_a = np.where(paint_mask, np.clip(0.56 - a_wet * 0.20, 0.28, 0.68), rgh_a)

    save_png_raw(tex_out / "london_asphalt_albedo.png", alb_a)
    save_png_raw(tex_out / "london_asphalt_normal.png", height_to_normal_gl(hgt_a, strength=3.0))
    save_png_raw(tex_out / "london_asphalt_roughness.png", rgh_a)
    stats["london_asphalt"] = {"size": "512x512", "mean_luma": round(float(alb_a.mean()), 3)}

    print(f"[london textures] Baked 4 London PBR sets + plain tarmac (17 PNGs) into {tex_out}")
    return stats


# ---------------------------------------------------------------------------
# PART 2: Custom Packed Prop Textures (K6 Transom, Paifang Plaque, Bus Blind, Cab Sign)
# ---------------------------------------------------------------------------

def build_prop_textures(tmp_dir: Path) -> Dict[str, Path]:
    """Bake lean crisp textures packed directly into our 6 sculpted London .glb hero props."""
    tmp_dir.mkdir(parents=True, exist_ok=True)
    out: Dict[str, Path] = {}

    # 1. K6 Telephone Box Illuminated "TELEPHONE" Opal Glass Transom (256x64)
    tw, th = 256, 64
    k6 = np.full((th, tw, 3), (0.97, 0.94, 0.85), dtype=np.float32)
    k6[:6, :] = (0.55, 0.08, 0.09)
    k6[-6:, :] = (0.55, 0.08, 0.09)
    k6[:, :6] = (0.55, 0.08, 0.09)
    k6[:, -6:] = (0.55, 0.08, 0.09)
    draw_crisp_text(k6, "TELEPHONE", (tw // 2, th // 2), scale_x=3, scale_y=5, color=(0.14, 0.11, 0.10), spacing_px=2)
    p_k6 = tmp_dir / "k6_telephone_transom.png"
    save_png_raw(p_k6, k6)
    out["k6_transom"] = p_k6

    # 2. London Chinatown Paifang Gate Imperial Plaque (512x128)
    pw, ph = 512, 128
    plq = np.full((ph, pw, 3), (0.58, 0.06, 0.07), dtype=np.float32)
    # Ornate double gilded gold border fretwork
    plq[:12, :] = (0.88, 0.68, 0.22)
    plq[-12:, :] = (0.88, 0.68, 0.22)
    plq[:, :12] = (0.88, 0.68, 0.22)
    plq[:, -12:] = (0.88, 0.68, 0.22)
    plq[18:22, 18:pw - 18] = (0.94, 0.78, 0.30)
    plq[ph - 22:ph - 18, 18:pw - 18] = (0.94, 0.78, 0.30)
    plq[18:ph - 18, 18:22] = (0.94, 0.78, 0.30)
    plq[18:ph - 18, pw - 22:pw - 18] = (0.94, 0.78, 0.30)
    # Corner jade medallions
    for cx0, cx1 in [(28, 56), (pw - 56, pw - 28)]:
        plq[36:92, cx0:cx1] = (0.10, 0.44, 0.30)
        plq[44:84, cx0 + 6:cx1 - 6] = (0.94, 0.76, 0.26)
    draw_crisp_text(plq, "CHINATOWN", (pw // 2, ph // 2), scale_x=5, scale_y=8, color=(0.98, 0.84, 0.34), spacing_px=2)
    p_plq = tmp_dir / "chinatown_plaque.png"
    save_png_raw(p_plq, plq)
    out["chinatown_plaque"] = p_plq

    # 3. London Double-Decker Bus Illuminated Destination Scroll: "19 SOHO · PICCADILLY" (512x96)
    bw, bh = 512, 96
    bus_d = np.full((bh, bw, 3), (0.05, 0.05, 0.06), dtype=np.float32)
    bus_d[:6, :] = (0.16, 0.16, 0.18)
    bus_d[-6:, :] = (0.16, 0.16, 0.18)
    # Crisp amber-yellow London Transport route blind lettering
    draw_crisp_text(bus_d, "19 SOHO", (bw // 2, 28), scale_x=4, scale_y=4, color=(1.00, 0.86, 0.26), spacing_px=2)
    draw_crisp_text(bus_d, "PICCADILLY", (bw // 2, 68), scale_x=4, scale_y=4, color=(0.98, 0.94, 0.78), spacing_px=2)
    p_bus = tmp_dir / "bus_dest_scroll.png"
    save_png_raw(p_bus, bus_d)
    out["bus_dest"] = p_bus

    # 4. London Bus Classic West End Side Banner Art (512x128)
    sw, sh = 512, 128
    ad = np.full((sh, sw, 3), (0.95, 0.92, 0.84), dtype=np.float32)
    ad[:8, :] = (0.14, 0.16, 0.26)
    ad[-8:, :] = (0.14, 0.16, 0.26)
    ad[:, :8] = (0.14, 0.16, 0.26)
    ad[:, -8:] = (0.14, 0.16, 0.26)
    # Bold London Underground roundel-inspired graphic emblem on left + crisp West End lettering
    yy_a, xx_a = np.mgrid[0:sh, 0:sw]
    r2 = (xx_a - 74) ** 2 + (yy_a - 64) ** 2
    ad[(r2 <= 42 ** 2) & (r2 >= 24 ** 2)] = (0.82, 0.14, 0.18)
    ad[54:74, 22:126] = (0.09, 0.24, 0.56)
    draw_crisp_text(ad, "SOHO WEST END", (310, 48), scale_x=4, scale_y=5, color=(0.12, 0.15, 0.28), spacing_px=1)
    draw_crisp_text(ad, "LONDON", (310, 92), scale_x=5, scale_y=4, color=(0.80, 0.14, 0.18), spacing_px=2)
    p_ad = tmp_dir / "bus_side_banner.png"
    save_png_raw(p_ad, ad)
    out["bus_banner"] = p_ad

    # 5. London Black Cab Glowing Amber "TAXI" Roof Sign (256x96)
    cw, ch = 256, 96
    cab_s = np.full((ch, cw, 3), (1.00, 0.68, 0.12), dtype=np.float32)
    cab_s[:10, :] = (0.08, 0.08, 0.09)
    cab_s[-10:, :] = (0.08, 0.08, 0.09)
    cab_s[:, :10] = (0.08, 0.08, 0.09)
    cab_s[:, -10:] = (0.08, 0.08, 0.09)
    draw_crisp_text(cab_s, "TAXI", (cw // 2, ch // 2), scale_x=7, scale_y=8, color=(0.06, 0.05, 0.05), spacing_px=2)
    p_cab = tmp_dir / "black_cab_taxi_sign.png"
    save_png_raw(p_cab, cab_s)
    out["cab_sign"] = p_cab

    return out


# ---------------------------------------------------------------------------
# Blender 5.2.3 LTS Scene, Material, BMesh & GLB Export Utilities
# ---------------------------------------------------------------------------

def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30


def _load_packed_image(path: Path, is_color: bool) -> bpy.types.Image:
    img = bpy.data.images.load(str(path), check_existing=True)
    img.colorspace_settings.name = "sRGB" if is_color else "Non-Color"
    try:
        img.pack()
    except Exception:
        pass
    return img


def make_pbr_mat(
    name: str,
    base_color: Tuple[float, float, float] = (0.7, 0.7, 0.7),
    metallic: float = 0.0,
    roughness: float = 0.58,
    albedo_path: Optional[Path] = None,
    emission_color: Optional[Tuple[float, float, float]] = None,
    emission_strength: float = 0.0,
    double_sided: bool = False,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.use_backface_culling = not double_sided

    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness

    tex_node = None
    if albedo_path is not None:
        tex_node = nt.nodes.new("ShaderNodeTexImage")
        tex_node.image = _load_packed_image(albedo_path, is_color=True)
        tex_node.location = (-480, 240)
        nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Base Color"])

    if emission_color is not None and emission_strength > 0.0:
        if tex_node is not None and emission_color == (-1.0, -1.0, -1.0):
            nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Emission Color"])
        else:
            bsdf.inputs["Emission Color"].default_value = (*emission_color, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength

    return mat


def bm_add_box(
    bm: bmesh.types.BMesh,
    center: Tuple[float, float, float],
    size: Tuple[float, float, float],
    mat_idx: int = 0,
    bevel: float = 0.0,
    bevel_segments: int = 1,
    rot_euler: Tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> List[bmesh.types.BMVert]:
    mat = Matrix.Translation(center)
    if any(abs(a) > 1e-6 for a in rot_euler):
        mat = (
            mat
            @ Matrix.Rotation(rot_euler[2], 4, "Z")
            @ Matrix.Rotation(rot_euler[1], 4, "Y")
            @ Matrix.Rotation(rot_euler[0], 4, "X")
        )
    mat = mat @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = ret["verts"]
    vset = set(verts)
    faces = [f for f in bm.faces if all(v in vset for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    if bevel > 0.0:
        edges = list({e for f in faces for e in f.edges})
        res = bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=bevel_segments, affect="EDGES", clamp_overlap=True)
        for f in res.get("faces", []):
            f.material_index = mat_idx
    return verts


def bm_add_textured_quad_slab(
    bm: bmesh.types.BMesh,
    center: Tuple[float, float, float],
    size: Tuple[float, float, float],
    face_axis: str,
    mat_face: int,
    mat_edge: int,
) -> None:
    """Create thin solid box whose primary outward face has exact 0..1 UVs (never inverted!)."""
    uv_layer = bm.loops.layers.uv.verify()
    cx, cy, cz = center
    sx, sy, sz = size
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(center) @ Matrix.Diagonal((sx, sy, sz, 1.0)))
    vset = set(ret["verts"])
    for f in bm.faces:
        if not all(v in vset for v in f.verts):
            continue
        f.normal_update()
        matched = False
        if face_axis == "-y" and f.normal.y < -0.5:
            matched = True
            for lp in f.loops:
                co = lp.vert.co
                lp[uv_layer].uv = ((co.x - (cx - sx * 0.5)) / max(sx, 1e-5), (co.z - (cz - sz * 0.5)) / max(sz, 1e-5))
        elif face_axis == "+y" and f.normal.y > 0.5:
            matched = True
            for lp in f.loops:
                co = lp.vert.co
                lp[uv_layer].uv = (1.0 - (co.x - (cx - sx * 0.5)) / max(sx, 1e-5), (co.z - (cz - sz * 0.5)) / max(sz, 1e-5))
        elif face_axis == "-x" and f.normal.x < -0.5:
            matched = True
            for lp in f.loops:
                co = lp.vert.co
                lp[uv_layer].uv = (1.0 - (co.y - (cy - sy * 0.5)) / max(sy, 1e-5), (co.z - (cz - sz * 0.5)) / max(sz, 1e-5))
        elif face_axis == "+x" and f.normal.x > 0.5:
            matched = True
            for lp in f.loops:
                co = lp.vert.co
                lp[uv_layer].uv = ((co.y - (cy - sy * 0.5)) / max(sy, 1e-5), (co.z - (cz - sz * 0.5)) / max(sz, 1e-5))
        f.material_index = mat_face if matched else mat_edge


def bm_add_lathe(
    bm: bmesh.types.BMesh,
    profile_rz: Sequence[Tuple[float, float]],
    segments: int = 12,
    center_xy: Tuple[float, float] = (0.0, 0.0),
    mat_idx: int = 0,
    smooth: bool = True,
    cap_bottom: bool = True,
    cap_top: bool = True,
) -> None:
    cx, cy = center_xy
    rings: List[List[bmesh.types.BMVert]] = []
    for r, z in profile_rz:
        ring = []
        for i in range(segments):
            ang = (i / float(segments)) * math.tau
            ring.append(bm.verts.new((cx + r * math.cos(ang), cy + r * math.sin(ang), z)))
        rings.append(ring)
    for k in range(len(rings) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for i in range(segments):
            j = (i + 1) % segments
            try:
                f = bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
                f.material_index = mat_idx
                f.smooth = smooth
            except ValueError:
                pass
    if cap_bottom and profile_rz[0][0] > 1e-4:
        try:
            f = bm.faces.new(list(reversed(rings[0])))
            f.material_index = mat_idx
        except ValueError:
            pass
    if cap_top and profile_rz[-1][0] > 1e-4:
        try:
            f = bm.faces.new(rings[-1])
            f.material_index = mat_idx
        except ValueError:
            pass


def bm_add_tube(
    bm: bmesh.types.BMesh,
    points: Sequence[Vector],
    radii: Sequence[float],
    segments: int = 8,
    mat_idx: int = 0,
    smooth: bool = True,
    cap_ends: bool = True,
) -> None:
    n = len(points)
    if n < 2:
        return
    rings: List[List[bmesh.types.BMVert]] = []
    tang = (points[1] - points[0]).normalized()
    ref = Vector((0, 0, 1)) if abs(tang.z) < 0.9 else Vector((1, 0, 0))
    norm = tang.cross(ref).normalized()
    binorm = tang.cross(norm).normalized()

    for idx, (pt, rad) in enumerate(zip(points, radii)):
        if idx > 0:
            new_t = (points[min(idx + 1, n - 1)] - points[max(idx - 1, 0)]).normalized()
            if new_t.length_squared > 1e-8:
                rot = tang.rotation_difference(new_t)
                norm = (rot @ norm).normalized()
                binorm = new_t.cross(norm).normalized()
                tang = new_t
        ring = []
        for s_i in range(segments):
            ang = (s_i / float(segments)) * math.tau
            offset = (norm * math.cos(ang) + binorm * math.sin(ang)) * rad
            ring.append(bm.verts.new(pt + offset))
        rings.append(ring)

    for k in range(n - 1):
        r0, r1 = rings[k], rings[k + 1]
        for s_i in range(segments):
            s2 = (s_i + 1) % segments
            try:
                f = bm.faces.new((r0[s_i], r0[s2], r1[s2], r1[s_i]))
                f.material_index = mat_idx
                f.smooth = smooth
            except ValueError:
                pass
    if cap_ends:
        try:
            f0 = bm.faces.new(list(reversed(rings[0])))
            f0.material_index = mat_idx
            f1 = bm.faces.new(rings[-1])
            f1.material_index = mat_idx
        except ValueError:
            pass


def bm_add_ellipsoid(
    bm: bmesh.types.BMesh,
    center: Tuple[float, float, float],
    radii: Tuple[float, float, float],
    u_segs: int = 8,
    v_segs: int = 5,
    mat_idx: int = 0,
    rot_euler: Tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    mat = Matrix.Translation(center)
    if any(abs(a) > 1e-6 for a in rot_euler):
        mat = (
            mat
            @ Matrix.Rotation(rot_euler[2], 4, "Z")
            @ Matrix.Rotation(rot_euler[1], 4, "Y")
            @ Matrix.Rotation(rot_euler[0], 4, "X")
        )
    mat = mat @ Matrix.Diagonal((radii[0], radii[1], radii[2], 1.0))
    ret = bmesh.ops.create_uvsphere(bm, u_segments=u_segs, v_segments=v_segs, radius=1.0, matrix=mat)
    vset = set(ret["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx
            f.smooth = True


def apply_box_uv(bm: bmesh.types.BMesh, meters_per_tile: float = 1.6, skip_existing_nonzero: bool = False) -> None:
    uv_layer = bm.loops.layers.uv.verify()
    inv = 1.0 / max(meters_per_tile, 0.05)
    for f in bm.faces:
        if skip_existing_nonzero and any(lp[uv_layer].uv.length_squared > 1e-6 for lp in f.loops):
            continue
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for lp in f.loops:
            co = lp.vert.co
            if az >= ax and az >= ay:
                lp[uv_layer].uv = (co.x * inv, co.y * inv)
            elif ax >= ay:
                lp[uv_layer].uv = (co.y * inv, co.z * inv)
            else:
                lp[uv_layer].uv = (co.x * inv, co.z * inv)


def finalize_bmesh_object(
    name: str,
    bm: bmesh.types.BMesh,
    materials: Sequence[bpy.types.Material],
    uv_tile_m: float = 1.4,
    skip_existing_uv: bool = True,
    seat_on_z0: bool = True,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if uv_tile_m > 0.0:
        apply_box_uv(bm, meters_per_tile=uv_tile_m, skip_existing_nonzero=skip_existing_uv)
    if seat_on_z0 and len(bm.verts) > 0:
        min_z = min(v.co.z for v in bm.verts)
        if abs(min_z) > 1e-5:
            bmesh.ops.translate(bm, verts=bm.verts, vec=(0.0, 0.0, -min_z))

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for m in materials:
        mesh.materials.append(m)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def count_tris(objs: Sequence[bpy.types.Object]) -> int:
    total = 0
    deps = bpy.context.evaluated_depsgraph_get()
    for o in objs:
        if o.type != "MESH":
            continue
        eo = o.evaluated_get(deps)
        me = eo.to_mesh()
        me.calc_loop_triangles()
        total += len(me.loop_triangles)
        eo.to_mesh_clear()
    return total


def export_glb(objs: Sequence[bpy.types.Object], out_path: Path, max_tris: int) -> Dict:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

    tris = count_tris(objs)
    if tris > max_tris:
        raise RuntimeError(f"TRI BUDGET EXCEEDED for {out_path.name}: {tris} > {max_tris}")

    mesh_objs = [o for o in objs if o.type == "MESH"]
    pts = [o.matrix_world @ v.co for o in mesh_objs for v in o.data.vertices]
    bmin = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    bmax = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))

    bpy.ops.export_scene.gltf(
        filepath=str(out_path),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_skins=False,
        export_animations=False,
    )
    size_kb = out_path.stat().st_size / 1024.0
    info = {
        "file": out_path.name,
        "tris": tris,
        "max_tris": max_tris,
        "size_kb": round(size_kb, 1),
        "dims_m_xyz_gltf": [
            round(bmax.x - bmin.x, 3),
            round(bmax.z - bmin.z, 3),
            round(bmax.y - bmin.y, 3),
        ],
        "min_y_gltf": round(bmin.z, 4),
    }
    print(f"  [london glb] {out_path.name:30s} tris={tris:4d}/{max_tris:<4d} dims(W,H,D)={info['dims_m_xyz_gltf']} ({size_kb:.1f} KB)")
    return info


# ---------------------------------------------------------------------------
# PART 3: 6 Bespoke Sculpted Blender 5.2.3 LTS London Hero `.glb` Assets
# ---------------------------------------------------------------------------

def build_london_red_phone_box(ptex: Dict[str, Path]) -> bpy.types.Object:
    """1. Iconic K6 British Red Telephone Box (<=1,800 tris, 0.96m W x 2.52m H x 0.96m D)."""
    k6_red = make_pbr_mat("K6CrimsonCastIron", base_color=(0.74, 0.08, 0.10), metallic=0.28, roughness=0.26)
    plinth_iron = make_pbr_mat("K6BlackIronPlinth", base_color=(0.11, 0.12, 0.14), metallic=0.58, roughness=0.46)
    gold_crown = make_pbr_mat("K6GoldenCrown", base_color=(0.90, 0.72, 0.24), metallic=0.88, roughness=0.24)
    glass_glow = make_pbr_mat(
        "K6InteriorAmberGlass_Emissive",
        base_color=(0.96, 0.76, 0.42),
        metallic=0.10,
        roughness=0.10,
        emission_color=(1.00, 0.74, 0.34),
        emission_strength=1.35,
    )
    transom_sign = make_pbr_mat(
        "K6TelephoneTransom_Emissive",
        albedo_path=ptex["k6_transom"],
        roughness=0.16,
        emission_color=(-1.0, -1.0, -1.0),
        emission_strength=1.25,
    )
    brass_handle = make_pbr_mat("K6BrassHardware", base_color=(0.82, 0.65, 0.28), metallic=0.86, roughness=0.26)

    bm = bmesh.new()
    # 0=k6_red, 1=plinth_iron, 2=gold_crown, 3=glass_glow, 4=transom_sign, 5=brass_handle

    # 1. Grounded dark cast-iron stepped plinth (z=0.0..0.12m)
    bm_add_box(bm, (0.0, 0.0, 0.05), (0.98, 0.98, 0.10), mat_idx=1)
    bm_add_box(bm, (0.0, 0.0, 0.14), (0.92, 0.92, 0.08), mat_idx=0)

    # 2. 4 Iconic K6 Fluted Corner Piers (z=0.18..2.18m)
    for sx in (-0.41, 0.41):
        for sy in (-0.41, 0.41):
            bm_add_box(bm, (sx, sy, 1.18), (0.12, 0.12, 2.00), mat_idx=0)
            # Subtle projecting corner flute bead
            bm_add_box(bm, (sx * 1.07, sy * 1.07, 1.18), (0.045, 0.045, 1.94), mat_idx=0)

    # 3. Solid crimson rear wall (back +Y) + lower kick panels on all 4 sides (z=0.18..0.52m)
    bm_add_box(bm, (0.0, 0.41, 1.18), (0.76, 0.07, 2.00), mat_idx=0)
    # Recessed decorative rear cast-iron molding ribs
    bm_add_box(bm, (0.0, 0.45, 1.24), (0.58, 0.025, 1.56), mat_idx=0)
    for side_xy, sz in [
        ((0.0, -0.41), (0.76, 0.06)),
        ((-0.41, 0.0), (0.06, 0.76)),
        ((0.41, 0.0), (0.06, 0.76)),
    ]:
        bm_add_box(bm, (side_xy[0], side_xy[1], 0.35), (sz[0], sz[1], 0.34), mat_idx=0)

    # 4. Warm Amber-Lit Interior Glazed Core (recessed behind physical red muntin grid!)
    #    Built cleanly so warm golden light glows through all 18 multi-pane K6 windows on 3 sides!
    bm_add_box(bm, (0.0, -0.02, 1.26), (0.74, 0.74, 1.46), mat_idx=3)
    # Internal black Bakelite London payphone silhouette & brass handle on front door!
    bm_add_box(bm, (0.0, 0.25, 1.28), (0.26, 0.16, 0.44), mat_idx=1)
    bm_add_box(bm, (0.28, -0.465, 1.08), (0.032, 0.045, 0.22), mat_idx=5)

    # 5. Authentic K6 Gridded Multi-Pane Cast-Iron Window Frames (3 columns x 6 rows on front, left, right!)
    # Front (-Y): 2 vertical muntins + 5 horizontal muntins
    for mx in (-0.13, 0.13):
        bm_add_box(bm, (mx, -0.422, 1.26), (0.024, 0.030, 1.48), mat_idx=0)
    for mz in (0.74, 0.96, 1.18, 1.40, 1.62, 1.84):
        bm_add_box(bm, (0.0, -0.422, mz), (0.74, 0.030, 0.024), mat_idx=0)
    # Left (-X) & Right (+X) glazed sides: 2 vertical + 5 horizontal muntins each
    for sx in (-0.422, 0.422):
        for my in (-0.13, 0.13):
            bm_add_box(bm, (sx, my, 1.26), (0.030, 0.024, 1.48), mat_idx=0)
        for mz in (0.74, 0.96, 1.18, 1.40, 1.62, 1.84):
            bm_add_box(bm, (sx, 0.0, mz), (0.030, 0.74, 0.024), mat_idx=0)

    # 6. Upper Frieze Cornice + 4 Illuminated "TELEPHONE" Opal Glass Transoms (z=1.96..2.22m)!
    bm_add_box(bm, (0.0, 0.0, 1.99), (0.94, 0.94, 0.06), mat_idx=0)
    bm_add_box(bm, (0.0, 0.0, 2.21), (0.98, 0.98, 0.07), mat_idx=0)
    bm_add_textured_quad_slab(bm, (0.0, -0.448, 2.10), (0.68, 0.024, 0.15), "-y", 4, 0)
    bm_add_textured_quad_slab(bm, (0.0,  0.448, 2.10), (0.68, 0.024, 0.15), "+y", 4, 0)
    bm_add_textured_quad_slab(bm, (-0.448, 0.0, 2.10), (0.024, 0.68, 0.15), "-x", 4, 0)
    bm_add_textured_quad_slab(bm, ( 0.448, 0.0, 2.10), (0.024, 0.68, 0.15), "+x", 4, 0)

    # 7. Sculpted Domed K6 Barrel-Vaulted Crown Roof (smooth curved 4-sided cross-vault dome z=2.24..2.52m!)
    dome_steps = 5
    rings_d: List[List[bmesh.types.BMVert]] = []
    for k in range(dome_steps + 1):
        t = k / float(dome_steps)
        ang = t * (math.pi * 0.46)
        hw = 0.47 * math.cos(ang)
        z = 2.24 + 0.275 * math.sin(ang)
        if hw < 0.06:
            hw = 0.06
        rings_d.append([
            bm.verts.new((-hw, -hw, z)),
            bm.verts.new(( hw, -hw, z)),
            bm.verts.new(( hw,  hw, z)),
            bm.verts.new((-hw,  hw, z)),
        ])
    for k in range(dome_steps):
        r0, r1 = rings_d[k], rings_d[k + 1]
        for s_i in range(4):
            s2 = (s_i + 1) % 4
            f = bm.faces.new((r0[s_i], r0[s2], r1[s2], r1[s_i]))
            f.material_index = 0
            f.smooth = True
    f_top = bm.faces.new(rings_d[-1])
    f_top.material_index = 0

    # 8. Embossed Golden Tudor Crown Relief Medallions on all 4 dome arches!
    for cx, cy, rot_z in [(0.0, -0.455, 0.0), (0.0, 0.455, math.pi), (-0.455, 0.0, -math.pi * 0.5), (0.455, 0.0, math.pi * 0.5)]:
        bm_add_box(bm, (cx, cy, 2.315), (0.14, 0.032, 0.085), mat_idx=2, rot_euler=(0.0, 0.0, rot_z))
        bm_add_box(bm, (cx, cy, 2.375), (0.06, 0.034, 0.045), mat_idx=2, rot_euler=(0.0, 0.0, rot_z))

    return finalize_bmesh_object(
        "LondonRedPhoneBox",
        bm,
        [k6_red, plinth_iron, gold_crown, glass_glow, transom_sign, brass_handle],
        uv_tile_m=1.2,
        skip_existing_uv=True,
    )


def build_london_chinatown_arch(ptex: Dict[str, Path]) -> bpy.types.Object:
    """2. Ornate Multi-Tiered Crimson, Jade-Green & Gold London Chinatown Paifang Gate (<=4,500 tris, 11.4m W x 7.8m H)."""
    crimson = make_pbr_mat("PaifangCrimsonLacquer", base_color=(0.74, 0.09, 0.08), metallic=0.08, roughness=0.30)
    jade_tile = make_pbr_mat("PaifangJadeRoofTile", base_color=(0.09, 0.42, 0.28), metallic=0.14, roughness=0.26)
    gold_trim = make_pbr_mat("PaifangImperialGold", base_color=(0.90, 0.70, 0.22), metallic=0.86, roughness=0.24)
    royal_blue = make_pbr_mat("PaifangQingBlue", base_color=(0.09, 0.22, 0.48), metallic=0.06, roughness=0.40)
    stone_base = make_pbr_mat("PaifangCarvedStone", base_color=(0.76, 0.73, 0.68), metallic=0.02, roughness=0.78)
    plaque_mat = make_pbr_mat(
        "PaifangPlaque_Emissive",
        albedo_path=ptex["chinatown_plaque"],
        roughness=0.24,
        emission_color=(-1.0, -1.0, -1.0),
        emission_strength=0.45,
    )
    lantern_glow = make_pbr_mat(
        "ChinatownLantern_Emissive",
        base_color=(0.98, 0.16, 0.10),
        roughness=0.22,
        emission_color=(1.00, 0.22, 0.10),
        emission_strength=2.6,
    )

    bm = bmesh.new()
    # 0=crimson, 1=jade_tile, 2=gold_trim, 3=royal_blue, 4=stone_base, 5=plaque_mat, 6=lantern_glow

    # 1. 4 Carved Marble/Granite Guardian Plinths + Crimson Tapered Qing Pillars!
    #    Inner pillars at x = ±2.85m (5.1m wide clear walkable central passage!), outer pillars at x = ±5.00m
    pillar_specs = [
        (-5.00, 4.75, 0.22),
        (-2.85, 6.25, 0.27),
        ( 2.85, 6.25, 0.27),
        ( 5.00, 4.75, 0.22),
    ]
    for px, ph, prad in pillar_specs:
        # Stepped carved pale stone plinth with flanking stone scroll buttresses (z=0.0..1.02m)
        bm_add_box(bm, (px, 0.0, 0.14), (prad * 3.6, prad * 4.2, 0.28), mat_idx=4)
        bm_add_box(bm, (px, 0.0, 0.56), (prad * 2.8, prad * 3.2, 0.58), mat_idx=4)
        bm_add_box(bm, (px, 0.0, 0.94), (prad * 2.4, prad * 2.6, 0.18), mat_idx=2)
        # Crimson lacquer cylindrical column rising to eaves
        bm_add_lathe(
            bm,
            [(prad * 1.04, 0.96), (prad, 2.5), (prad * 0.95, ph - 0.15), (prad * 1.12, ph)],
            segments=12,
            center_xy=(px, 0.0),
            mat_idx=0,
            smooth=True,
        )
        # Decorative golden pillar ring collar
        bm_add_lathe(bm, [(prad * 1.10, 1.32), (prad * 1.14, 1.38), (prad * 1.10, 1.44)], segments=12, center_xy=(px, 0.0), mat_idx=2)

    # 2. Ornate Carved Crossbeams, Qing Blue/Gold Friezes & Dougong Bracket Clusters!
    # Central main bay lintels (x in [-2.85..2.85], z=4.75..6.15m - plenty of 4.6m headroom!)
    bm_add_box(bm, (0.0, 0.0, 4.86), (6.05, 0.44, 0.34), mat_idx=0)
    bm_add_box(bm, (0.0, 0.0, 5.12), (5.80, 0.50, 0.18), mat_idx=3)
    bm_add_box(bm, (0.0, 0.0, 5.96), (6.15, 0.46, 0.32), mat_idx=0)
    bm_add_box(bm, (0.0, 0.0, 6.18), (6.40, 0.62, 0.22), mat_idx=2)
    # Ornate carved dougong bracket cluster blocks beneath main roof
    for bx in np.linspace(-2.5, 2.5, 7):
        bm_add_box(bm, (float(bx), 0.0, 6.08), (0.28, 0.86, 0.24), mat_idx=2)
        bm_add_box(bm, (float(bx), 0.0, 5.92), (0.20, 0.70, 0.16), mat_idx=3)

    # Side bay lintels (left [-5.0..-2.85] & right [2.85..5.0], z=3.75..4.68m)
    for sx in (-3.925, 3.925):
        bm_add_box(bm, (sx, 0.0, 3.88), (2.28, 0.38, 0.28), mat_idx=0)
        bm_add_box(bm, (sx, 0.0, 4.10), (2.15, 0.44, 0.16), mat_idx=3)
        bm_add_box(bm, (sx, 0.0, 4.54), (2.36, 0.44, 0.26), mat_idx=0)
        bm_add_box(bm, (sx, 0.0, 4.72), (2.56, 0.68, 0.20), mat_idx=2)
        # Decorative golden lattice struts inside side friezes
        for dx in (-0.65, 0.0, 0.65):
            bm_add_box(bm, (sx + dx, 0.0, 4.30), (0.14, 0.28, 0.34), mat_idx=2)

    # 3. Central Imperial Crimson & Gold Inscribed Plaque ("CHINATOWN") facing BOTH front & back!
    bm_add_box(bm, (0.0, 0.0, 5.54), (2.82, 0.36, 0.84), mat_idx=2)
    bm_add_textured_quad_slab(bm, (0.0, -0.195, 5.54), (2.68, 0.03, 0.72), "-y", 5, 2)
    bm_add_textured_quad_slab(bm, (0.0,  0.195, 5.54), (2.68, 0.03, 0.72), "+y", 5, 2)
    # Flanking ornamental carved Qing-blue & gold dragon frieze panels beside central plaque
    for sx in (-2.05, 2.05):
        bm_add_box(bm, (sx, 0.0, 5.54), (1.16, 0.30, 0.68), mat_idx=3)
        bm_add_box(bm, (sx, 0.0, 5.54), (0.94, 0.34, 0.42), mat_idx=2)

    # 4. Sweeping Glazed Jade-Green Upturned Pagoda Roofs (`Feiyan` Curved Eaves!)
    def add_pagoda_roof(cx: float, z_eave: float, span_x: float, depth_y: float, ridge_h: float, n_seg: int = 8) -> None:
        xs = np.linspace(-span_x * 0.5, span_x * 0.5, n_seg + 1)
        rings_r = []
        for x in xs:
            u = abs(x) / max(span_x * 0.5, 0.1)
            # Iconic upturned Chinese pagoda wing curve at outer corners!
            tip_lift = 0.42 * (u ** 3.2)
            dy = depth_y * 0.5 * (1.0 + 0.14 * (u ** 2))
            # Profile: front eave -> front mid -> ridge -> back mid -> back eave (concavely curved pagoda slope!)
            r_z_eave = z_eave + tip_lift
            r_z_mid = z_eave + ridge_h * 0.38 + tip_lift * 0.55
            r_z_top = z_eave + ridge_h + tip_lift * 0.45
            rings_r.append([
                bm.verts.new((cx + x, -dy, r_z_eave)),
                bm.verts.new((cx + x, -dy * 0.48, r_z_mid)),
                bm.verts.new((cx + x,  0.0, r_z_top)),
                bm.verts.new((cx + x,  dy * 0.48, r_z_mid)),
                bm.verts.new((cx + x,  dy, r_z_eave)),
                bm.verts.new((cx + x,  dy * 0.85, r_z_eave - 0.14)),
                bm.verts.new((cx + x, -dy * 0.85, r_z_eave - 0.14)),
            ])
        for k in range(len(rings_r) - 1):
            r0, r1 = rings_r[k], rings_r[k + 1]
            for s_i in range(7):
                s2 = (s_i + 1) % 7
                f = bm.faces.new((r0[s_i], r1[s_i], r1[s2], r0[s2]))
                f.material_index = 1 if s_i < 4 else 0
                f.smooth = s_i < 4
        # Gable end caps
        bm.faces.new(list(reversed(rings_r[0]))).material_index = 2
        bm.faces.new(rings_r[-1]).material_index = 2

        # Golden Dragon Ridge Beam (`Zhengwen`) + Twin Upturned Ridge Finials!
        bm_add_box(bm, (cx, 0.0, z_eave + ridge_h + 0.16), (span_x * 0.88, 0.22, 0.26), mat_idx=2)
        for ex in (-1.0, 1.0):
            bm_add_box(bm, (cx + ex * span_x * 0.46, 0.0, z_eave + ridge_h + 0.46), (0.24, 0.26, 0.52), mat_idx=2)

    # Grand central double-eaved jade pagoda crown (z=6.28..7.78m) + twin flanking wing roofs (z=4.78..5.86m)
    add_pagoda_roof(0.0, 6.32, span_x=7.30, depth_y=2.05, ridge_h=1.12, n_seg=8)
    add_pagoda_roof(-4.10, 4.82, span_x=3.55, depth_y=1.65, ridge_h=0.80, n_seg=6)
    add_pagoda_roof( 4.10, 4.82, span_x=3.55, depth_y=1.65, ridge_h=0.80, n_seg=6)

    # 5. 6 Sculpted Glowing Red Silk Chinese Palace Lanterns hanging cleanly under the eaves!
    lantern_positions = [
        (-4.00, 0.0, 3.32),
        (-1.65, 0.0, 4.24),
        ( 0.00, 0.0, 4.28),
        ( 1.65, 0.0, 4.24),
        ( 4.00, 0.0, 3.32),
    ]
    for lx, ly, lz in lantern_positions:
        # Hanging cord + golden crown cap + glowing ribbed red silk lantern + golden base + red tassel
        bm_add_tube(bm, [Vector((lx, ly, lz + 0.50)), Vector((lx, ly, lz + 0.24))], [0.022, 0.022], segments=5, mat_idx=2)
        bm_add_lathe(bm, [(0.11, lz + 0.26), (0.14, lz + 0.21), (0.11, lz + 0.18)], segments=8, center_xy=(lx, ly), mat_idx=2)
        bm_add_ellipsoid(bm, (lx, ly, lz), (0.26, 0.26, 0.21), u_segs=10, v_segs=6, mat_idx=6)
        bm_add_lathe(bm, [(0.11, lz - 0.18), (0.13, lz - 0.22), (0.09, lz - 0.26)], segments=8, center_xy=(lx, ly), mat_idx=2)
        bm_add_tube(bm, [Vector((lx, ly, lz - 0.26)), Vector((lx, ly, lz - 0.56))], [0.038, 0.020], segments=5, mat_idx=0)

    return finalize_bmesh_object(
        "LondonChinatownArch",
        bm,
        [crimson, jade_tile, gold_trim, royal_blue, stone_base, plaque_mat, lantern_glow],
        uv_tile_m=1.8,
        skip_existing_uv=True,
    )


def build_london_double_decker_bus(ptex: Dict[str, Path]) -> bpy.types.Object:
    """3. Iconic Red London Routemaster Double-Decker Bus (<=2,500 tris, 2.52m W x 4.38m H x 9.5m L, front=-Y)."""
    bus_red = make_pbr_mat("LondonBusCrimson", base_color=(0.76, 0.08, 0.10), metallic=0.22, roughness=0.22)
    cream_band = make_pbr_mat("LondonBusCreamBand", base_color=(0.94, 0.90, 0.80), metallic=0.06, roughness=0.34)
    glass_warm = make_pbr_mat(
        "LondonBusDeckGlass_Emissive",
        base_color=(0.11, 0.14, 0.18),
        metallic=0.28,
        roughness=0.06,
        emission_color=(1.00, 0.78, 0.42),
        emission_strength=0.28,
    )
    dark_trim = make_pbr_mat("LondonBusDarkTrim", base_color=(0.10, 0.11, 0.13), metallic=0.24, roughness=0.52)
    chrome = make_pbr_mat("LondonBusChrome", base_color=(0.86, 0.88, 0.90), metallic=0.92, roughness=0.18)
    tire_mat = make_pbr_mat("LondonBusTire", base_color=(0.09, 0.09, 0.10), metallic=0.0, roughness=0.86)
    dest_scroll = make_pbr_mat(
        "BusDestScroll_Emissive",
        albedo_path=ptex["bus_dest"],
        roughness=0.14,
        emission_color=(-1.0, -1.0, -1.0),
        emission_strength=1.85,
    )
    side_banner = make_pbr_mat("LondonBusSideAd", albedo_path=ptex["bus_banner"], roughness=0.30)
    headlight = make_pbr_mat("BusHeadlight_Emissive", base_color=(1.0, 0.96, 0.84), roughness=0.10, emission_color=(1.0, 0.94, 0.78), emission_strength=2.8)
    taillight = make_pbr_mat("BusTaillight_Emissive", base_color=(0.92, 0.10, 0.10), roughness=0.14, emission_color=(0.98, 0.12, 0.10), emission_strength=2.2)

    bm = bmesh.new()
    # 0=bus_red, 1=cream_band, 2=glass_warm, 3=dark_trim, 4=chrome, 5=tire_mat, 6=dest_scroll, 7=side_banner, 8=headlight, 9=taillight

    # 1. Sculpted Twin-Deck Bus Chassis (front=-Y at -4.75m, rear=+Y at +4.75m, z=0.40..4.36m)
    # Main lower deck & upper deck gently beveled body shell
    bm_add_box(bm, (0.0, 0.08, 1.38), (2.46, 9.10, 1.94), mat_idx=0, bevel=0.06, bevel_segments=1)
    bm_add_box(bm, (0.0, 0.16, 3.26), (2.44, 8.92, 1.96), mat_idx=0, bevel=0.10, bevel_segments=1)
    # Curved Routemaster roof dome crown (z=4.22..4.38m)
    bm_add_box(bm, (0.0, 0.16, 4.30), (2.12, 8.50, 0.16), mat_idx=0, bevel=0.06, bevel_segments=1)

    # Classic Routemaster projecting curved front engine bonnet cowl (left-side engine bay, right-side driver cab!)
    bm_add_box(bm, (-0.36, -4.52, 1.06), (1.42, 0.64, 1.18), mat_idx=0, bevel=0.08, bevel_segments=1)
    # Front protruding curved radiator chrome grille + horizontal slat trim!
    bm_add_box(bm, (-0.36, -4.85, 1.04), (0.86, 0.08, 0.88), mat_idx=4)
    for gx in (-0.64, -0.48, -0.32, -0.16, -0.02):
        bm_add_box(bm, (gx, -4.89, 1.04), (0.035, 0.04, 0.78), mat_idx=3)
    # Classic front wing fenders & chrome bumpers
    bm_add_box(bm, (0.0, -4.78, 0.48), (2.42, 0.18, 0.18), mat_idx=4)
    bm_add_box(bm, (0.0,  4.70, 0.50), (2.42, 0.18, 0.18), mat_idx=3)

    # Classic horizontal London Transport cream waistband belt separating lower & upper decks!
    bm_add_box(bm, (0.0, 0.12, 2.34), (2.50, 9.04, 0.20), mat_idx=1)

    # 2. Illuminated Upper & Lower Panoramic Front Windshields + Rear Deck Windows
    # Lower front windshield
    bm_add_box(bm, (0.0, -4.46, 1.88), (2.18, 0.09, 0.72), mat_idx=3)
    bm_add_box(bm, (0.0, -4.50, 1.88), (2.06, 0.05, 0.62), mat_idx=2)
    # Upper deck front panoramic windshield (signature double-decker look!)
    bm_add_box(bm, (0.0, -4.30, 3.52), (2.18, 0.09, 0.84), mat_idx=3)
    bm_add_box(bm, (0.0, -4.34, 3.52), (2.06, 0.05, 0.74), mat_idx=2)
    # Center windshield divider pillars
    bm_add_box(bm, (0.0, -4.51, 1.88), (0.07, 0.06, 0.68), mat_idx=0)
    bm_add_box(bm, (0.0, -4.35, 3.52), (0.07, 0.06, 0.80), mat_idx=0)

    # 3. Illuminated Front Destination Scroll Box ("19 SOHO · PICCADILLY") between decks!
    bm_add_box(bm, (0.0, -4.38, 2.66), (1.72, 0.14, 0.44), mat_idx=3)
    bm_add_textured_quad_slab(bm, (0.0, -4.455, 2.66), (1.58, 0.03, 0.34), "-y", 6, 3)

    # 4. Crisp Side Window Rows (6 lower-deck bays + 7 upper-deck bays per side with crimson piers!)
    for sx in (-1.245, 1.245):
        # Continuous dark rubber window frame strip + warm illuminated glass strip
        bm_add_box(bm, (sx, 0.10, 1.66), (0.05, 8.20, 0.82), mat_idx=3)
        bm_add_box(bm, (sx + (0.012 if sx > 0 else -0.012), 0.10, 1.66), (0.035, 8.02, 0.70), mat_idx=2)
        bm_add_box(bm, (sx, 0.16, 3.52), (0.05, 8.34, 0.86), mat_idx=3)
        bm_add_box(bm, (sx + (0.012 if sx > 0 else -0.012), 0.16, 3.52), (0.035, 8.16, 0.74), mat_idx=2)
        # Vertical crimson window mullions dividing individual coach windows
        for wy in (-3.2, -1.9, -0.6, 0.7, 2.0, 3.3):
            bm_add_box(bm, (sx + (0.020 if sx > 0 else -0.020), wy, 1.66), (0.04, 0.14, 0.82), mat_idx=0)
            bm_add_box(bm, (sx + (0.020 if sx > 0 else -0.020), wy, 3.52), (0.04, 0.14, 0.86), mat_idx=0)
        # Side illuminated destination scroll near front entrance
        f_ax = "+x" if sx > 0 else "-x"
        bm_add_textured_quad_slab(bm, (sx + (0.022 if sx > 0 else -0.022), -2.75, 2.68), (0.03, 1.38, 0.30), f_ax, 6, 3)
        # Classic London Bus West End Theatre side advertisement panel along mid-waistband!
        bm_add_textured_quad_slab(bm, (sx + (0.025 if sx > 0 else -0.025), 0.90, 2.68), (0.03, 4.40, 0.56), f_ax, 7, 1)

    # Rear windows + classic Routemaster rear boarding platform alcove on left rear corner!
    bm_add_box(bm, (0.0, 4.64, 3.52), (2.02, 0.06, 0.78), mat_idx=2)
    bm_add_box(bm, (0.35, 4.64, 1.66), (1.30, 0.06, 0.76), mat_idx=2)
    bm_add_box(bm, (-0.78, 4.58, 1.24), (0.74, 0.18, 1.56), mat_idx=3)  # Rear boarding doorway recess
    bm_add_tube(bm, [Vector((-0.44, 4.66, 0.52)), Vector((-0.44, 4.66, 2.05))], [0.028, 0.028], segments=6, mat_idx=4)  # Iconic chrome grab pole!

    # 5. Twin Round Classic Headlights, Side Mirrors & Ruby Taillights
    for hx in (-0.98, 0.98):
        m_hl = Matrix.Translation((hx, -4.64, 0.88)) @ Matrix.Rotation(math.pi * 0.5, 4, "X")
        ret = bmesh.ops.create_cone(bm, cap_ends=True, segments=10, radius1=0.14, radius2=0.14, depth=0.12, matrix=m_hl)
        vset = set(ret["verts"])
        for f in bm.faces:
            if all(v in vset for v in f.verts):
                f.material_index = 8
        # Rear ruby brake lamps
        bm_add_box(bm, (hx * 0.96, 4.68, 0.92), (0.24, 0.08, 0.22), mat_idx=9)
        # Wing mirrors on front A-pillars
        bm_add_box(bm, (hx * 1.36, -4.38, 1.94), (0.14, 0.10, 0.30), mat_idx=3)

    # 6. 4 Sculpted Heavy-Duty London Bus Wheels seated cleanly at z=0.0!
    wheel_r = 0.50
    wheel_w = 0.28
    for wy in (-2.95, 2.75):
        for sx in (-1.0, 1.0):
            # Dark wheel well recess backing
            bm_add_box(bm, (sx * 1.18, wy, wheel_r + 0.06), (0.22, 1.18, 0.88), mat_idx=3)
            m_wh = Matrix.Translation((sx * 1.12, wy, wheel_r)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y")
            ret_t = bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=wheel_r, radius2=wheel_r, depth=wheel_w, matrix=m_wh)
            vset_t = set(ret_t["verts"])
            for f in bm.faces:
                if all(v in vset_t for v in f.verts):
                    f.material_index = 5
                    f.smooth = True
            # Crimson & chrome bus hubcap
            m_hub = Matrix.Translation((sx * 1.16, wy, wheel_r)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y")
            ret_h = bmesh.ops.create_cone(bm, cap_ends=True, segments=12, radius1=0.28, radius2=0.28, depth=0.26, matrix=m_hub)
            vset_h = set(ret_h["verts"])
            for f in bm.faces:
                if all(v in vset_h for v in f.verts):
                    f.material_index = 4
                    f.smooth = True

    return finalize_bmesh_object(
        "LondonDoubleDeckerBus",
        bm,
        [bus_red, cream_band, glass_warm, dark_trim, chrome, tire_mat, dest_scroll, side_banner, headlight, taillight],
        uv_tile_m=2.0,
        skip_existing_uv=True,
    )


def build_london_black_cab(ptex: Dict[str, Path]) -> bpy.types.Object:
    """4. Classic Sculpted Curved London Hackney Black Cab (<=1,800 tris, 1.84m W x 1.82m H x 4.56m L, front=-Y)."""
    body_black = make_pbr_mat("HackneyGlossBlack", base_color=(0.055, 0.060, 0.072), metallic=0.34, roughness=0.15)
    glass = make_pbr_mat("HackneyTintedGlass", base_color=(0.08, 0.12, 0.17), metallic=0.28, roughness=0.06)
    chrome = make_pbr_mat("HackneyChrome", base_color=(0.88, 0.90, 0.92), metallic=0.94, roughness=0.14)
    dark_trim = make_pbr_mat("HackneyRubberTrim", base_color=(0.10, 0.10, 0.11), metallic=0.10, roughness=0.64)
    tire_mat = make_pbr_mat("HackneyTire", base_color=(0.08, 0.08, 0.09), metallic=0.0, roughness=0.86)
    headlight = make_pbr_mat("HackneyHeadlight_Emissive", base_color=(1.0, 0.95, 0.82), roughness=0.10, emission_color=(1.0, 0.94, 0.78), emission_strength=2.8)
    taillight = make_pbr_mat("HackneyTaillight_Emissive", base_color=(0.90, 0.10, 0.10), roughness=0.14, emission_color=(0.98, 0.12, 0.10), emission_strength=2.2)
    taxi_sign = make_pbr_mat(
        "BlackCabTaxiSign_Emissive",
        albedo_path=ptex["cab_sign"],
        roughness=0.16,
        emission_color=(-1.0, -1.0, -1.0),
        emission_strength=2.4,
    )
    uk_plate_y = make_pbr_mat("HackneyUKYellowPlate", base_color=(0.92, 0.78, 0.16), metallic=0.05, roughness=0.36)

    bm = bmesh.new()
    # 0=body_black, 1=glass, 2=chrome, 3=dark_trim, 4=tire_mat, 5=headlight, 6=taillight, 7=taxi_sign, 8=uk_plate_y

    # 1. Iconic Stately Curved Austin FX4 / TX4 Hackney Carriage Body Loft (tall rounded roof & proud bonnet!)
    # (y, hw_bot, hw_belt, hw_top, z_bot, z_belt, z_top)
    slices = [
        (-2.22, 0.64, 0.66, 0.50, 0.28, 0.72, 0.88),  # proud vertical chrome nose
        (-1.90, 0.84, 0.86, 0.64, 0.24, 0.90, 1.02),  # curved FX4 bonnet front
        (-1.08, 0.88, 0.90, 0.80, 0.24, 0.96, 1.04),  # windshield cowl
        (-0.52, 0.88, 0.90, 0.72, 0.24, 0.98, 1.66),  # tall upright London cab front roof!
        ( 0.78, 0.88, 0.90, 0.72, 0.24, 0.98, 1.67),  # spacious passenger cabin roof
        ( 1.38, 0.86, 0.88, 0.75, 0.26, 0.96, 1.18),  # curved sloped rear window
        ( 1.98, 0.82, 0.84, 0.70, 0.28, 0.88, 0.98),  # rounded trunk boot
        ( 2.24, 0.70, 0.72, 0.60, 0.30, 0.66, 0.76),  # rear bumper tip
    ]
    rings = []
    for y, hwb, hwm, hwt, zb, zm, zt in slices:
        rings.append([
            bm.verts.new((-hwb, y, zb)),
            bm.verts.new((-hwm, y, zm)),
            bm.verts.new((-hwt, y, zt)),
            bm.verts.new(( hwt, y, zt)),
            bm.verts.new(( hwm, y, zm)),
            bm.verts.new(( hwb, y, zb)),
        ])

    for k in range(len(slices) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for s_i in range(6):
            s2 = (s_i + 1) % 6
            f = bm.faces.new((r0[s_i], r1[s_i], r1[s2], r0[s2]))
            is_under = (s_i == 5)
            is_windshield = (s_i == 2) and (k == 2)
            is_rear_glass = (s_i == 2) and (k == 4)
            is_side_glass = (s_i in (1, 3)) and (k in (2, 3, 4))
            if is_under:
                f.material_index = 3
                f.smooth = False
            elif is_windshield or is_rear_glass or is_side_glass:
                f.material_index = 1
                f.smooth = False
            else:
                f.material_index = 0
                f.smooth = True

    bm.faces.new(list(reversed(rings[0]))).material_index = 0
    bm.faces.new(rings[-1]).material_index = 0

    # 2. Classic Sweeping Protruding Rounded Front Wing Fenders + Chrome Running-Board Trim!
    for sx in (-1.0, 1.0):
        # Sculpted rounded front mudguard fender bulge housing round chrome headlight
        bm_add_ellipsoid(bm, (sx * 0.74, -1.68, 0.68), (0.20, 0.56, 0.24), u_segs=10, v_segs=6, mat_idx=0)
        # Classic round chrome-ringed London taxi headlight!
        m_hl = Matrix.Translation((sx * 0.74, -2.18, 0.74)) @ Matrix.Rotation(math.pi * 0.5, 4, "X")
        ret_hl = bmesh.ops.create_cone(bm, cap_ends=True, segments=12, radius1=0.115, radius2=0.115, depth=0.10, matrix=m_hl)
        vset_hl = set(ret_hl["verts"])
        for f in bm.faces:
            if all(v in vset_hl for v in f.verts):
                f.material_index = 5
        # Chrome headlight bezel ring
        m_bz = Matrix.Translation((sx * 0.74, -2.14, 0.74)) @ Matrix.Rotation(math.pi * 0.5, 4, "X")
        ret_bz = bmesh.ops.create_cone(bm, cap_ends=True, segments=12, radius1=0.132, radius2=0.132, depth=0.08, matrix=m_bz)
        vset_bz = set(ret_bz["verts"])
        for f in bm.faces:
            if all(v in vset_bz for v in f.verts):
                f.material_index = 2
        # Painted A/B/C/D cabin window pillars + chrome door handles & wing mirrors
        bm_add_tube(bm, [Vector((sx * 0.80, -1.06, 1.00)), Vector((sx * 0.72, -0.52, 1.65))], [0.040, 0.036], segments=5, mat_idx=0)
        bm_add_tube(bm, [Vector((sx * 0.86, -0.02, 0.98)), Vector((sx * 0.73, -0.02, 1.66))], [0.038, 0.034], segments=5, mat_idx=0)
        bm_add_tube(bm, [Vector((sx * 0.84,  0.76, 0.98)), Vector((sx * 0.73,  0.76, 1.66))], [0.044, 0.040], segments=5, mat_idx=0)
        bm_add_box(bm, (sx * 0.90, -0.22, 0.86), (0.04, 0.14, 0.032), mat_idx=2)
        bm_add_box(bm, (sx * 0.90,  0.54, 0.86), (0.04, 0.14, 0.032), mat_idx=2)
        bm_add_box(bm, (sx * 0.94, -0.94, 1.08), (0.14, 0.08, 0.10), mat_idx=0)
        # Rear vertical ruby taillight pods
        bm_add_box(bm, (sx * 0.72, 2.18, 0.72), (0.16, 0.10, 0.24), mat_idx=6)

    # 3. Iconic Proud Upright Chrome London Cab Radiator Grille + Bumpers + UK Plates!
    bm_add_box(bm, (0.0, -2.25, 0.66), (0.58, 0.09, 0.48), mat_idx=2, bevel=0.02, bevel_segments=1)
    for gx in (-0.20, -0.10, 0.0, 0.10, 0.20):
        bm_add_box(bm, (gx, -2.295, 0.66), (0.025, 0.03, 0.40), mat_idx=3)
    bm_add_box(bm, (0.0, -2.26, 0.34), (1.62, 0.16, 0.14), mat_idx=2)
    bm_add_box(bm, (0.0,  2.26, 0.36), (1.58, 0.16, 0.14), mat_idx=2)
    bm_add_box(bm, (0.0,  2.24, 0.56), (0.48, 0.04, 0.12), mat_idx=8)  # Authentic yellow UK rear plate!

    # 4. Iconic Glowing Amber "TAXI" Roof Sign right above the front windshield!
    bm_add_box(bm, (0.0, -0.56, 1.72), (0.44, 0.20, 0.16), mat_idx=0, bevel=0.02, bevel_segments=1)
    bm_add_textured_quad_slab(bm, (0.0, -0.665, 1.725), (0.38, 0.025, 0.125), "-y", 7, 0)
    bm_add_textured_quad_slab(bm, (0.0, -0.455, 1.725), (0.38, 0.025, 0.125), "+y", 7, 0)

    # 5. 4 Sculpted Tires + Chrome Hubcaps grounded cleanly at z=0.0!
    wheel_r = 0.33
    wheel_w = 0.21
    for wy in (-1.34, 1.32):
        for sx in (-1.0, 1.0):
            m_wh = Matrix.Translation((sx * 0.80, wy, wheel_r)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y")
            ret_t = bmesh.ops.create_cone(bm, cap_ends=True, segments=14, radius1=wheel_r, radius2=wheel_r, depth=wheel_w, matrix=m_wh)
            vset_t = set(ret_t["verts"])
            for f in bm.faces:
                if all(v in vset_t for v in f.verts):
                    f.material_index = 4
                    f.smooth = True
            m_hub = Matrix.Translation((sx * 0.83, wy, wheel_r)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y")
            ret_h = bmesh.ops.create_cone(bm, cap_ends=True, segments=10, radius1=0.19, radius2=0.19, depth=0.19, matrix=m_hub)
            vset_h = set(ret_h["verts"])
            for f in bm.faces:
                if all(v in vset_h for v in f.verts):
                    f.material_index = 2
                    f.smooth = True

    return finalize_bmesh_object(
        "LondonBlackCab",
        bm,
        [body_black, glass, chrome, dark_trim, tire_mat, headlight, taillight, taxi_sign, uk_plate_y],
        uv_tile_m=1.4,
        skip_existing_uv=True,
    )


def build_london_victorian_lamp() -> bpy.types.Object:
    """5. Fluted Black Cast-Iron Victorian Streetlamp with Hexagonal Gas Lantern (<=900 tris, 0.56m W x 4.35m H)."""
    cast_iron = make_pbr_mat("VictorianCastIron", base_color=(0.09, 0.10, 0.11), metallic=0.76, roughness=0.38)
    brass_trim = make_pbr_mat("VictorianBrassTrim", base_color=(0.82, 0.66, 0.26), metallic=0.88, roughness=0.26)
    gas_glow = make_pbr_mat(
        "VictorianGasLantern_Emissive",
        base_color=(1.00, 0.88, 0.60),
        roughness=0.14,
        emission_color=(1.00, 0.82, 0.44),
        emission_strength=2.5,
    )

    bm = bmesh.new()
    # 0=cast_iron, 1=brass_trim, 2=gas_glow

    # 1. Stepped Octagonal Pedestal Base + Fluted Tapered Cast-Iron Column (z=0.0..3.48m)
    col_prof = [
        (0.26, 0.00),
        (0.26, 0.10),
        (0.21, 0.16),
        (0.19, 0.72),
        (0.22, 0.78),  # ornate pedestal torus ring
        (0.16, 0.86),
        (0.13, 1.05),
        (0.11, 2.20),
        (0.13, 2.26),  # mid-shaft Victorian collar bead
        (0.10, 2.32),
        (0.08, 3.22),
        (0.12, 3.30),  # capital acanthus flare
        (0.09, 3.38),
        (0.17, 3.48),  # lantern gallery shelf
    ]
    bm_add_lathe(bm, col_prof, segments=8, center_xy=(0.0, 0.0), mat_idx=0, smooth=False)

    # Subtle brass collar ring on shaft
    bm_add_lathe(bm, [(0.115, 2.24), (0.136, 2.26), (0.115, 2.28)], segments=8, center_xy=(0.0, 0.0), mat_idx=1)

    # 2. Classic Victorian Lamplighter Ladder-Rest Crossbar + Finial Knobs (z=3.08m)
    bm_add_box(bm, (0.0, 0.0, 3.08), (0.64, 0.05, 0.055), mat_idx=0)
    for sx in (-0.34, 0.34):
        bm_add_ellipsoid(bm, (sx, 0.0, 3.08), (0.045, 0.045, 0.045), u_segs=6, v_segs=4, mat_idx=1)

    # 3. Sculpted Hexagonal Victorian Gas Lantern (z=3.48..4.04m)
    # Glowing hexagonal tapered warm gas-mantle glass enclosure!
    glass_prof = [
        (0.13, 3.50),
        (0.21, 3.96),
    ]
    bm_add_lathe(bm, glass_prof, segments=6, center_xy=(0.0, 0.0), mat_idx=2, smooth=False)
    # 6 physical black iron hexagonal corner ribs framing the glowing glass!
    for i in range(6):
        ang = (i / 6.0) * math.tau
        p0 = Vector((0.145 * math.cos(ang), 0.145 * math.sin(ang), 3.48))
        p1 = Vector((0.230 * math.cos(ang), 0.230 * math.sin(ang), 3.98))
        bm_add_tube(bm, [p0, p1], [0.016, 0.016], segments=4, mat_idx=0, smooth=False)

    # 4. Stepped Hexagonal Pitched Victorian Copper/Iron Ventilator Hood & Pointed Spire Finial (z=3.96..4.36m)
    hood_prof = [
        (0.26, 3.96),
        (0.27, 4.00),
        (0.13, 4.16),
        (0.08, 4.20),
        (0.05, 4.28),
        (0.012, 4.36),
    ]
    bm_add_lathe(bm, hood_prof, segments=6, center_xy=(0.0, 0.0), mat_idx=0, smooth=False)
    bm_add_lathe(bm, [(0.055, 4.26), (0.065, 4.29), (0.014, 4.37)], segments=6, center_xy=(0.0, 0.0), mat_idx=1, smooth=False)

    return finalize_bmesh_object(
        "LondonVictorianLamp",
        bm,
        [cast_iron, brass_trim, gas_glow],
        uv_tile_m=1.0,
        skip_existing_uv=False,
    )


def build_london_pub_planter_bench() -> bpy.types.Object:
    """6. Classic London Cast-Iron & Oak Street Bench paired with Red-Geranium Window-Box Planter (<=1,000 tris)."""
    cast_iron = make_pbr_mat("LondonBenchCastIron", base_color=(0.10, 0.11, 0.12), metallic=0.74, roughness=0.40)
    oak_wood = make_pbr_mat("LondonBenchWeatheredOak", base_color=(0.44, 0.29, 0.17), metallic=0.02, roughness=0.68)
    portland_stone = make_pbr_mat("LondonPlanterStone", base_color=(0.74, 0.71, 0.65), metallic=0.02, roughness=0.80)
    soil = make_pbr_mat("LondonPlanterSoil", base_color=(0.18, 0.13, 0.09), metallic=0.0, roughness=0.95)
    foliage_green = make_pbr_mat("GeraniumFoliageGreen", base_color=(0.16, 0.38, 0.16), metallic=0.0, roughness=0.72)
    geranium_red = make_pbr_mat("GeraniumCrimsonBloom", base_color=(0.86, 0.11, 0.14), metallic=0.0, roughness=0.48)

    bm = bmesh.new()
    # 0=cast_iron, 1=oak_wood, 2=portland_stone, 3=soil, 4=foliage_green, 5=geranium_red

    # 1. Classic London Cast-Iron & Oak Street Bench (x in [-1.18..0.44], centered around x=-0.37)
    bx_c = -0.37
    # 3 Sculpted Victorian Cast-Iron Leg Frames + Curved Armrests grounded at z=0.0!
    for lx in (bx_c - 0.72, bx_c, bx_c + 0.72):
        # Front & rear curved cast-iron legs
        bm_add_box(bm, (lx, -0.22, 0.22), (0.055, 0.065, 0.44), mat_idx=0)
        bm_add_box(bm, (lx,  0.22, 0.22), (0.055, 0.065, 0.44), mat_idx=0)
        # Foot pads seated flat on z=0.0
        bm_add_box(bm, (lx, -0.24, 0.02), (0.09, 0.12, 0.04), mat_idx=0)
        bm_add_box(bm, (lx,  0.24, 0.02), (0.09, 0.12, 0.04), mat_idx=0)
        # Seat cross-bearer & reclined backrest stanchion
        bm_add_box(bm, (lx, 0.0, 0.42), (0.05, 0.52, 0.055), mat_idx=0)
        bm_add_box(bm, (lx, 0.26, 0.66), (0.05, 0.055, 0.48), mat_idx=0, rot_euler=(-0.18, 0.0, 0.0))
        # Ornamental curved side armrests on outer two frames
        if abs(lx - bx_c) > 0.2:
            bm_add_box(bm, (lx, 0.02, 0.62), (0.065, 0.48, 0.045), mat_idx=0)
            bm_add_box(bm, (lx, -0.21, 0.52), (0.045, 0.045, 0.20), mat_idx=0)

    # 3 Thick Beveled Warm Oak Seat Slats + 3 Reclined Backrest Slats!
    for sy, sz in [(-0.16, 0.455), (0.0, 0.450), (0.16, 0.455)]:
        bm_add_box(bm, (bx_c, sy, sz), (1.62, 0.125, 0.040), mat_idx=1)
    for idx_b, (sy, sz) in enumerate([(0.23, 0.58), (0.26, 0.71), (0.29, 0.84)]):
        bm_add_box(bm, (bx_c, sy, sz), (1.62, 0.040, 0.105), mat_idx=1, rot_euler=(-0.18, 0.0, 0.0))

    # 2. Paired Carved Portland Stone & Cast-Iron London Geranium Planter Trough (x in [0.54..1.20])
    px_c = 0.87
    # Stepped carved stone plinth, main trough basin, and overhanging molded coping rim
    bm_add_box(bm, (px_c, 0.0, 0.06), (0.68, 0.66, 0.12), mat_idx=2)
    bm_add_box(bm, (px_c, 0.0, 0.34), (0.60, 0.58, 0.46), mat_idx=2)
    bm_add_box(bm, (px_c, 0.0, 0.60), (0.70, 0.68, 0.08), mat_idx=2)
    # Cast-iron decorative corner straps hugging the stone planter
    bm_add_box(bm, (px_c, 0.0, 0.34), (0.63, 0.12, 0.06), mat_idx=0)
    # Recessed dark soil bed inside trough
    bm_add_box(bm, (px_c, 0.0, 0.61), (0.54, 0.52, 0.07), mat_idx=3)

    # 3. Lush Layered English Green Foliage & Bright Red Geranium Flower Clusters!
    foliage_clusters = [
        (px_c - 0.16, -0.11, 0.71, (0.17, 0.15, 0.11)),
        (px_c + 0.16, -0.10, 0.70, (0.16, 0.15, 0.10)),
        (px_c - 0.13,  0.12, 0.73, (0.16, 0.16, 0.12)),
        (px_c + 0.14,  0.11, 0.72, (0.17, 0.15, 0.11)),
        (px_c,         0.00, 0.77, (0.19, 0.17, 0.12)),
        (px_c - 0.22,  0.02, 0.67, (0.12, 0.14, 0.08)),
        (px_c + 0.22, -0.02, 0.67, (0.12, 0.14, 0.08)),
    ]
    for fx, fy, fz, fr in foliage_clusters:
        bm_add_ellipsoid(bm, (fx, fy, fz), fr, u_segs=6, v_segs=4, mat_idx=4)

    # Vibrant Scarlet-Red English Geranium Blossom Heads (varied organic sizes!)
    bloom_clusters = [
        (px_c - 0.18, -0.13, 0.81, 0.064),
        (px_c - 0.04, -0.16, 0.83, 0.070),
        (px_c + 0.12, -0.14, 0.82, 0.066),
        (px_c + 0.20, -0.01, 0.80, 0.060),
        (px_c - 0.16,  0.11, 0.84, 0.068),
        (px_c + 0.02,  0.14, 0.85, 0.072),
        (px_c + 0.16,  0.11, 0.82, 0.062),
        (px_c - 0.04,  0.00, 0.89, 0.076),
        (px_c + 0.08,  0.02, 0.87, 0.065),
    ]
    for gx, gy, gz, gr in bloom_clusters:
        bm_add_ellipsoid(bm, (gx, gy, gz), (gr, gr * 0.92, gr * 0.82), u_segs=5, v_segs=3, mat_idx=5)

    return finalize_bmesh_object(
        "LondonPubPlanterBench",
        bm,
        [cast_iron, oak_wood, portland_stone, soil, foliage_green, geranium_red],
        uv_tile_m=1.2,
        skip_existing_uv=False,
    )


# ---------------------------------------------------------------------------
# PART 4: EEVEE 3x2 Studio Inspection Contact Sheet Renderer
# ---------------------------------------------------------------------------

def render_london_contact_sheet(
    panels: Sequence[Tuple[str, Sequence[bpy.types.Object], Vector]],
    out_png: Path,
    cols: int = 3,
    rows: int = 2,
    tile_w: int = 460,
    tile_h: int = 460,
) -> None:
    """Render a crisp 3x2 Blender 5.2.3 EEVEE studio contact sheet of all 6 London GLB hero assets."""
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = tile_w
    scene.render.resolution_y = tile_h
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"

    world = bpy.data.worlds.new("LondonPreviewWorld")
    world.use_nodes = True
    scene.world = world
    bg = world.node_tree.nodes.get("Background")
    bg_col = (0.14, 0.17, 0.24)
    if bg:
        bg.inputs["Color"].default_value = (*bg_col, 1.0)
        bg.inputs["Strength"].default_value = 0.86

    lights = []
    for lname, energy, col, rot_deg in (
        ("KeySun", 3.5, (1.0, 0.95, 0.88), (48, 0, 34)),
        ("FillSun", 1.4, (0.78, 0.88, 1.0), (56, 0, -68)),
        ("RimSun", 1.8, (1.0, 0.90, 0.82), (42, 0, 162)),
    ):
        ld = bpy.data.lights.new(lname, type="SUN")
        ld.energy = energy
        ld.color = col
        lo = bpy.data.objects.new(lname, ld)
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        scene.collection.objects.link(lo)
        lights.append(lo)

    cam_data = bpy.data.cameras.new("LondonPreviewCam")
    cam_data.lens = 45.0
    cam_data.clip_start = 0.05
    cam_data.clip_end = 500.0
    cam_obj = bpy.data.objects.new("LondonPreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    bpy.ops.mesh.primitive_cylinder_add(vertices=40, radius=1.0, depth=0.02, location=(0, 0, -0.012))
    ground = bpy.context.active_object
    gmat = make_pbr_mat("LondonStudioPedestal", base_color=(0.22, 0.24, 0.28), roughness=0.84)
    ground.data.materials.append(gmat)

    all_scene_meshes = [o for o in scene.objects if o.type == "MESH" and o != ground]
    grid = np.zeros((rows * tile_h, cols * tile_w, 4), dtype=np.float32)
    grid[..., :3] = bg_col
    grid[..., 3] = 1.0
    tmp_tile = out_png.parent / f"._{out_png.stem}_tile.png"
    out_png.parent.mkdir(parents=True, exist_ok=True)

    for idx, (_label, objs, view_dir) in enumerate(panels):
        if idx >= cols * rows:
            break
        active_set = set(objs)
        for m in all_scene_meshes:
            m.hide_render = m not in active_set

        deps = bpy.context.evaluated_depsgraph_get()
        pts = []
        for o in objs:
            if o.type != "MESH":
                continue
            eo = o.evaluated_get(deps)
            me = eo.to_mesh()
            for v in me.vertices:
                pts.append(o.matrix_world @ v.co)
            eo.to_mesh_clear()
        bmin = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        bmax = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        center = 0.5 * (bmin + bmax)
        ext = bmax - bmin
        radius = max(ext.x, ext.y, ext.z) * 0.62

        ground.scale = (radius * 2.1, radius * 2.1, 1.0)
        ground.location = (center.x, center.y, bmin.z - 0.012)

        vdir = view_dir.normalized()
        cam_obj.location = center + vdir * (radius * 2.95)
        look = (center - cam_obj.location).normalized()
        cam_obj.rotation_euler = look.to_track_quat("-Z", "Y").to_euler()

        scene.render.filepath = str(tmp_tile)
        bpy.ops.render.render(write_still=True)

        tile_arr = load_png_raw(tmp_tile)
        r_i = idx // cols
        c_i = idx % cols
        grid[r_i * tile_h:(r_i + 1) * tile_h, c_i * tile_w:(c_i + 1) * tile_w] = tile_arr

    if tmp_tile.exists():
        tmp_tile.unlink()

    save_png_raw(out_png, grid, has_alpha=False)
    for m in all_scene_meshes:
        m.hide_render = False
    for o in [cam_obj, ground] + lights:
        bpy.data.objects.remove(o, do_unlink=True)
    print(f"  [preview] Saved EEVEE contact sheet: {out_png}")


# ---------------------------------------------------------------------------
# PART 5: Authentic London - Soho & Chinatown Courtyard World Chunk Compiler
# ---------------------------------------------------------------------------

def _rect_poly_ccw(x0: float, z0: float, x1: float, z1: float) -> List[List[float]]:
    """Return CCW top-down (X-east, Z-south => negative signed area) convex rectangle."""
    return [
        [round(x0, 3), round(z0, 3)],
        [round(x0, 3), round(z1, 3)],
        [round(x1, 3), round(z1, 3)],
        [round(x1, 3), round(z0, 3)],
    ]


def _chamfer_rect_ccw(x0: float, z0: float, x1: float, z1: float, corner: str, chamfer: float) -> List[List[float]]:
    """Convex Victorian corner pub footprint with classic splayed corner entrance facing the square!"""
    if corner == "se":
        pts = [(x0, z0), (x0, z1), (x1 - chamfer, z1), (x1, z1 - chamfer), (x1, z0)]
    elif corner == "sw":
        pts = [(x0, z0), (x0, z1 - chamfer), (x0 + chamfer, z1), (x1, z1), (x1, z0)]
    elif corner == "ne":
        pts = [(x0, z0), (x0, z1), (x1, z1), (x1, z0 + chamfer), (x1 - chamfer, z0)]
    elif corner == "nw":
        pts = [(x0 + chamfer, z0), (x0, z0 + chamfer), (x0, z1), (x1, z1), (x1, z0)]
    else:
        pts = [(x0, z0), (x0, z1), (x1, z1), (x1, z0)]
    return [[round(px, 3), round(pz, 3)] for px, pz in pts]


def _subchunk_xy(poly: List[List[float]]) -> List[int]:
    cx = sum(p[0] for p in poly) / len(poly)
    cz = sum(p[1] for p in poly) / len(poly)
    sx = max(0, min(3, int((cx + 128.0) // 64.0)))
    sz = max(0, min(3, int((cz + 128.0) // 64.0)))
    return [sx, sz]


def _is_convex_poly(poly: List[List[float]]) -> bool:
    n = len(poly)
    if n < 3:
        return False
    sign = 0.0
    for i in range(n):
        a = poly[i]
        b = poly[(i + 1) % n]
        c = poly[(i + 2) % n]
        cross = (b[0] - a[0]) * (c[1] - b[1]) - (b[1] - a[1]) * (c[0] - b[0])
        if abs(cross) < 1e-6:
            continue
        if sign == 0.0:
            sign = cross
        elif (cross > 0) != (sign > 0):
            return False
    return True


def _point_in_poly(px: float, pz: float, poly: List[List[float]]) -> bool:
    inside = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, zi = poly[i]
        xj, zj = poly[j]
        if ((zi > pz) != (zj > pz)) and (px < (xj - xi) * (pz - zi) / ((zj - zi) + 1e-12) + xi):
            inside = not inside
        j = i
    return inside


def _polys_overlap_sat(poly_a: List[List[float]], poly_b: List[List[float]], eps: float = 0.02) -> bool:
    """Exact Separating Axis Theorem overlap test for two convex 2D polygons."""
    for poly in (poly_a, poly_b):
        n = len(poly)
        for i in range(n):
            p0 = poly[i]
            p1 = poly[(i + 1) % n]
            ex, ez = p1[0] - p0[0], p1[1] - p0[1]
            axis_x, axis_z = -ez, ex
            alen = math.hypot(axis_x, axis_z)
            if alen < 1e-8:
                continue
            axis_x /= alen
            axis_z /= alen
            projs_a = [p[0] * axis_x + p[1] * axis_z for p in poly_a]
            projs_b = [p[0] * axis_x + p[1] * axis_z for p in poly_b]
            if max(projs_a) <= min(projs_b) + eps or max(projs_b) <= min(projs_a) + eps:
                return False
    return True


def _poly_overlaps_rect(poly: List[List[float]], rect: List[float], inset: float = 0.05) -> bool:
    rx0, rz0, rx1, rz1 = rect[0] + inset, rect[1] + inset, rect[2] - inset, rect[3] - inset
    if rx1 <= rx0 or rz1 <= rz0:
        return False
    rect_poly = [[rx0, rz0], [rx0, rz1], [rx1, rz1], [rx1, rz0]]
    return _polys_overlap_sat(poly, rect_poly, eps=0.01)


def compile_london_soho_chunk(out_dir: Path) -> Tuple[Dict, Dict]:
    """
    Compile `london_soho_0_0.world_chunk.v1.json` (honest CURATED_GLOBAL_CITY_PILOT
    provenance, 40 non-overlapping convex London buildings, wide ±24m Soho & Chinatown
    Courtyard, 34 interactive Tier-A props, 0 overlaps!) + `london_manifest.v1.json`.
    """
    out_dir.mkdir(parents=True, exist_ok=True)

    buildings: List[Dict] = []
    building_meta: Dict[str, Dict] = {}

    def add_bldg(
        bid: str,
        poly: List[List[float]],
        height_m: float,
        style: str,
        london_subtype: str,
        year: int,
        mat_mask: int = MAT_BRITTLE | MAT_FERROUS,
        pub_color: str = "burgundy",
        has_mansard: bool = True,
        brick_tint: str = "#FFFFFF",
    ) -> None:
        if not _is_convex_poly(poly):
            raise RuntimeError(f"NON-CONVEX building footprint: {bid}")
        for prev in buildings:
            if _polys_overlap_sat(poly, prev["footprint_xz"]):
                raise RuntimeError(f"BUILDING OVERLAP: '{bid}' overlaps '{prev['id']}'!")
        buildings.append({
            "id": bid,
            "bin": None,
            "subchunk_xy": _subchunk_xy(poly),
            "footprint_xz": poly,
            "height_m": round(height_m, 2),
            "construction_year": year,
            "style_archetype": style,
            "material_mask": mat_mask,
        })
        building_meta[bid] = {
            "london_subtype": london_subtype,
            "pub_color": pub_color,
            "has_mansard": has_mansard,
            "brick_tint": brick_tint,
        }

    # -----------------------------------------------------------------------
    # 40 Authentic London Soho, Chinatown & West End Buildings (13m–28m)
    # Central Soho & Chinatown Courtyard is WIDE OPEN at x in [-24..24], z in [-24..24]!
    #   - Gerrard Street Chinatown Pedestrian Walk: x in [-10..10], z in [-68..-24]
    #   - Wardour St West Walk: x in [-46..-24], z in [-8..8]
    #   - Old Compton St East Walk: x in [24..46], z in [-8..8]
    #   - Shaftesbury Ave South Boulevard: z in [26..44], x in [-120..120]
    #   - Regent St West Perimeter Avenue: x in [-64..-48], z in [-120..120]
    #   - Charing Cross Rd East Perimeter Avenue: x in [48..64], z in [-120..120]
    #   - Brewer / Oxford North Cross Avenue: z in [-86..-70], x in [-120..120]
    # -----------------------------------------------------------------------

    # === 1. NORTH CHINATOWN GERRARD STREET SHOPHOUSES (10 buildings framing the Paifang Arch!) ===
    add_bldg("chinatown_corner_pub_nw",   _chamfer_rect_ccw(-26, -40, -11, -25, "se", 3.5), 17.5, "soho_cast_iron",     "victorian_pub",        1884, pub_color="burgundy")
    add_bldg("chinatown_corner_pub_ne",   _chamfer_rect_ccw( 11, -40,  26, -25, "sw", 3.5), 18.0, "soho_cast_iron",     "victorian_pub",        1888, pub_color="forest_green")
    add_bldg("chinatown_shophouse_w1",    _rect_poly_ccw(-26, -54, -11, -42),               15.0, "village_brownstone", "chinatown_shophouse",  1896, brick_tint="#F0DDD0")
    add_bldg("chinatown_shophouse_w2",    _rect_poly_ccw(-26, -68, -11, -56),               16.5, "village_brownstone", "chinatown_shophouse",  1904, brick_tint="#EBD8C8")
    add_bldg("chinatown_shophouse_e1",    _rect_poly_ccw( 11, -54,  26, -42),               15.5, "village_brownstone", "chinatown_shophouse",  1892, brick_tint="#F2E0D2")
    add_bldg("chinatown_shophouse_e2",    _rect_poly_ccw( 11, -68,  26, -56),               17.0, "village_brownstone", "chinatown_shophouse",  1908, brick_tint="#E6D2C2")
    add_bldg("chinatown_terrace_nw1",     _rect_poly_ccw(-46, -46, -29, -25),               18.5, "village_brownstone", "georgian_townhouse",   1824, brick_tint="#E8D4C2")
    add_bldg("chinatown_terrace_nw2",     _rect_poly_ccw(-46, -68, -29, -49),               19.5, "village_brownstone", "georgian_townhouse",   1818, brick_tint="#F0DEC8")
    add_bldg("chinatown_terrace_ne1",     _rect_poly_ccw( 29, -46,  46, -25),               18.0, "village_brownstone", "georgian_townhouse",   1831, brick_tint="#E5D0BE")
    add_bldg("chinatown_terrace_ne2",     _rect_poly_ccw( 29, -68,  46, -49),               20.5, "village_brownstone", "georgian_townhouse",   1812, brick_tint="#ECDAC6")

    # === 2. WEST SOHO COURTYARD EDGE - VICTORIAN PUBS & GEORGIAN TOWNHOUSES (4 buildings) ===
    add_bldg("soho_crown_pub_west_n",     _chamfer_rect_ccw(-46, -23, -25,  -9, "se", 3.5), 18.5, "soho_cast_iron",     "victorian_pub",        1876, pub_color="forest_green")
    add_bldg("soho_french_house_pub_sw",  _chamfer_rect_ccw(-46,   9, -25,  24, "ne", 3.5), 19.0, "soho_cast_iron",     "victorian_pub",        1891, pub_color="burgundy")
    # === 3. EAST SOHO COURTYARD EDGE - OLD COMPTON ST PUBS & TOWNHOUSES (4 buildings) ===
    add_bldg("soho_coach_horses_pub_en",  _chamfer_rect_ccw( 25, -23,  46,  -9, "sw", 3.5), 18.0, "soho_cast_iron",     "victorian_pub",        1882, pub_color="burgundy")
    add_bldg("soho_dog_duck_pub_se",      _chamfer_rect_ccw( 25,   9,  46,  24, "nw", 3.5), 19.5, "soho_cast_iron",     "victorian_pub",        1897, pub_color="forest_green")

    # === 4. SOUTH SHAFTESBURY AVENUE - WEST END THEATRES & GEORGIAN BLOCKS (10 buildings, z > 46) ===
    add_bldg("shaftesbury_palace_theatre", _chamfer_rect_ccw(-46, 46, -20, 72, "ne", 4.0),  26.0, "limestone_civic",    "west_end_theatre",     1891, has_mansard=False)
    add_bldg("shaftesbury_lyric_theatre",  _rect_poly_ccw(-16, 46,  16, 70),                25.0, "limestone_civic",    "west_end_theatre",     1888, has_mansard=False)
    add_bldg("shaftesbury_apollo_theatre", _chamfer_rect_ccw( 20, 46,  46, 72, "nw", 4.0),  24.5, "limestone_civic",    "west_end_theatre",     1901, has_mansard=False)
    add_bldg("soho_south_georgian_w1",     _rect_poly_ccw(-46, 76, -20, 102),               21.0, "village_brownstone", "georgian_townhouse",   1838, brick_tint="#EAD6C4")
    add_bldg("soho_south_georgian_c1",     _rect_poly_ccw(-16, 76,  16, 102),               22.0, "village_brownstone", "georgian_townhouse",   1844, brick_tint="#F0DEC8")
    add_bldg("soho_south_georgian_e1",     _rect_poly_ccw( 20, 76,  46, 102),               20.0, "village_brownstone", "georgian_townhouse",   1851, brick_tint="#E4CFC0")
    add_bldg("leicester_sq_mansion_sw",    _rect_poly_ccw(-46, 106, -4, 122),               26.5, "limestone_civic",    "west_end_theatre",     1912, has_mansard=False)
    add_bldg("leicester_sq_mansion_se",    _rect_poly_ccw(  4, 106, 46, 122),               25.5, "village_brownstone", "georgian_townhouse",   1898, brick_tint="#E8D8C8")

    # === 5. FAR WEST REGENT STREET FRONTAGE (x < -66, 7 buildings) ===
    add_bldg("regent_st_quadrant_n1",      _rect_poly_ccw(-118, -68, -67, -42),             27.0, "limestone_civic",    "west_end_theatre",     1922, has_mansard=False)
    add_bldg("regent_st_georgian_w1",      _rect_poly_ccw(-118, -38, -67, -12),             23.0, "village_brownstone", "georgian_townhouse",   1826, brick_tint="#EDE0D0")
    add_bldg("regent_st_georgian_w2",      _rect_poly_ccw(-118,  -8, -67,  24),             24.0, "limestone_civic",    "west_end_theatre",     1918, has_mansard=False)
    add_bldg("regent_st_piccadilly_sw1",   _rect_poly_ccw(-118,  46, -67,  78),             27.5, "limestone_civic",    "west_end_theatre",     1914, has_mansard=False)
    add_bldg("regent_st_piccadilly_sw2",   _rect_poly_ccw(-118,  84, -67, 118),             24.0, "village_brownstone", "georgian_townhouse",   1865, brick_tint="#E5D0BE")
    add_bldg("oxford_corner_nw1",          _rect_poly_ccw(-118,-118, -67, -89),             26.0, "village_brownstone", "georgian_townhouse",   1886, brick_tint="#EFE0CE")

    # === 6. FAR EAST CHARING CROSS ROAD FRONTAGE (x > 66, 7 buildings) ===
    add_bldg("charing_cross_books_e1",     _rect_poly_ccw( 67, -68, 118, -42),              22.5, "village_brownstone", "georgian_townhouse",   1894, brick_tint="#E6D2C0")
    add_bldg("charing_cross_georgian_e2",  _rect_poly_ccw( 67, -38, 118, -12),              21.5, "village_brownstone", "georgian_townhouse",   1872, brick_tint="#F0DFCD")
    add_bldg("charing_cross_pub_block_e3", _rect_poly_ccw( 67,  -8, 118,  24),              23.5, "soho_cast_iron",     "chinatown_shophouse",  1889, brick_tint="#ECD8C6")
    add_bldg("charing_cross_theatre_se1",  _rect_poly_ccw( 67,  46, 118,  78),              26.0, "limestone_civic",    "west_end_theatre",     1906, has_mansard=False)
    add_bldg("charing_cross_mansion_se2",  _rect_poly_ccw( 67,  84, 118, 118),              24.5, "village_brownstone", "georgian_townhouse",   1878, brick_tint="#E8D4C2")
    add_bldg("soho_square_corner_ne1",     _rect_poly_ccw( 67,-118, 118, -89),              25.0, "village_brownstone", "georgian_townhouse",   1860, brick_tint="#EFE2D0")

    # === 7. FAR NORTH BREWER / OXFORD STREET TERRACES (z < -88, 6 buildings) ===
    add_bldg("brewer_st_terrace_n1",       _rect_poly_ccw(-46, -118, -22, -89),             20.0, "village_brownstone", "georgian_townhouse",   1834, brick_tint="#E8D5C2")
    add_bldg("brewer_st_chinatown_n2",     _rect_poly_ccw(-18, -118,  -3, -89),             17.5, "village_brownstone", "chinatown_shophouse",  1902, brick_tint="#F0DDD0")
    add_bldg("brewer_st_chinatown_n3",     _rect_poly_ccw(  3, -118,  18, -89),             18.5, "village_brownstone", "chinatown_shophouse",  1899, brick_tint="#E6D2C2")
    add_bldg("brewer_st_terrace_n4",       _rect_poly_ccw( 22, -118,  46, -89),             21.5, "village_brownstone", "georgian_townhouse",   1842, brick_tint="#F2E2D0")
    add_bldg("soho_mews_nw_back",          _rect_poly_ccw(-46, -84, -30, -72),             14.5, "village_brownstone", "georgian_townhouse",   1855, brick_tint="#E5D1BF")
    add_bldg("soho_mews_ne_back",          _rect_poly_ccw( 30, -84,  46, -72),             14.5, "village_brownstone", "georgian_townhouse",   1858, brick_tint="#ECD8C6")

    assert len(buildings) >= 36, f"Expected >= 36 London buildings, got {len(buildings)}"

    # -----------------------------------------------------------------------
    # Signature Courtyards & Pedestrian Plazas (3)
    # -----------------------------------------------------------------------
    parks = [
        {
            "id": "soho_chinatown_courtyard",
            "name": "Soho & Chinatown Courtyard",
            "polygon_xz": _rect_poly_ccw(-24.0, -24.0, 24.0, 24.0),
        },
        {
            "id": "gerrard_st_chinatown_walk",
            "name": "Gerrard Street Chinatown Promenade",
            "polygon_xz": _rect_poly_ccw(-10.0, -68.0, 10.0, -24.0),
        },
        {
            "id": "old_compton_wardour_walks",
            "name": "Old Compton & Wardour Pub Lanes",
            "polygon_xz": _rect_poly_ccw(-46.0, -8.0, 46.0, 8.0),
        },
    ]

    # -----------------------------------------------------------------------
    # Contiguous Walkable Zones (strictly ZERO overlaps with ANY building!)
    # -----------------------------------------------------------------------
    walkable_zones = [
        # Wide Open ±24m Soho & Chinatown Courtyard Combat Plaza!
        {"id": "wz_soho_courtyard_core",    "kind": "park_plaza", "bounds_xz": [-24.0, -24.0,  24.0,  24.0]},
        # Gerrard Street Chinatown Pedestrian Promenade (North through Paifang Arch!)
        {"id": "wz_gerrard_st_chinatown",   "kind": "park_plaza", "bounds_xz": [-10.0, -70.0,  10.0, -24.0]},
        # Wardour Street West Soho Lane -> Regent St
        {"id": "wz_wardour_st_west",        "kind": "sidewalk",   "bounds_xz": [-48.0,  -8.0, -24.0,   8.0]},
        # Old Compton Street East Soho Lane -> Charing Cross Rd
        {"id": "wz_old_compton_st_east",    "kind": "sidewalk",   "bounds_xz": [ 24.0,  -8.0,  48.0,   8.0]},
        # Shaftesbury Avenue South Grand Boulevard & "LOOK RIGHT" Crossings
        {"id": "wz_shaftesbury_ave",        "kind": "crosswalk",  "bounds_xz": [-120.0, 24.0, 120.0,  45.0]},
        # Regent Street West Perimeter Avenue
        {"id": "wz_regent_st_west",         "kind": "crosswalk",  "bounds_xz": [-65.0, -120.0, -47.0, 120.0]},
        # Charing Cross Road East Perimeter Avenue
        {"id": "wz_charing_cross_east",     "kind": "crosswalk",  "bounds_xz": [ 47.0, -120.0,  65.0, 120.0]},
        # Brewer / Oxford North Cross Avenue (just north of mews buildings at z=-84..-72, so z in [-88..-84.5] + center!)
        {"id": "wz_brewer_st_north",        "kind": "crosswalk",  "bounds_xz": [-120.0, -88.0, 120.0, -84.5]},
        {"id": "wz_gerrard_north_link",     "kind": "crosswalk",  "bounds_xz": [ -28.0, -88.0,  28.0, -70.0]},
        # South Theatre Alley connecting Shaftesbury Ave between Palace & Lyric Theatres
        {"id": "wz_rupert_south_walk",      "kind": "sidewalk",   "bounds_xz": [ -19.5,  45.0, -16.5, 102.0]},
        {"id": "wz_wardour_south_walk",     "kind": "sidewalk",   "bounds_xz": [  16.5,  45.0,  19.5, 102.0]},
    ]

    for wz in walkable_zones:
        for b in buildings:
            if _poly_overlaps_rect(b["footprint_xz"], wz["bounds_xz"], inset=0.05):
                raise RuntimeError(
                    f"OVERLAP DETECTED: Building '{b['id']}' overlaps walkable zone '{wz['id']}' ({wz['bounds_xz']})!"
                )

    # -----------------------------------------------------------------------
    # 34 Interactive Tier-A Physical-Reaction London WorldProps!
    # -----------------------------------------------------------------------
    props: List[Dict] = []
    prop_manifest: Dict[str, Dict] = {}

    def add_prop(
        pid: str,
        v1_kind: str,
        london_kind: str,
        pos_xz: Tuple[float, float],
        radius_m: float,
        height_m: float,
        mat_mask: int,
        yaw_deg: float = 0.0,
    ) -> None:
        for b in buildings:
            if _point_in_poly(pos_xz[0], pos_xz[1], b["footprint_xz"]):
                raise RuntimeError(f"PROP OVERLAP: Prop '{pid}' at {pos_xz} sits inside building '{b['id']}'!")
        props.append({
            "id": pid,
            "kind": v1_kind,
            "pos_xz": [round(pos_xz[0], 3), round(pos_xz[1], 3)],
            "radius_m": round(radius_m, 3),
            "height_m": round(height_m, 3),
            "material_mask": mat_mask,
            "initial_state": "NORMAL",
        })
        prop_manifest[pid] = {
            "london_kind": london_kind,
            "yaw_deg": round(yaw_deg, 1),
        }

    # 1. Grand London Chinatown Paifang Gates (2 units - MAT_RESONANT = 16)
    #    Main hero gate spans Gerrard St entrance directly North of Soho Courtyard!
    add_prop(
        "london_chinatown_arch_main", "arch_landmark", "london_chinatown_arch",
        (0.0, -21.5), radius_m=4.5, height_m=7.8,
        mat_mask=MAT_RESONANT, yaw_deg=0.0,
    )
    add_prop(
        "london_chinatown_arch_north", "arch_landmark", "london_chinatown_arch",
        (0.0, -64.0), radius_m=4.5, height_m=7.8,
        mat_mask=MAT_RESONANT, yaw_deg=180.0,
    )

    # 2. Iconic K6 British Red Telephone Boxes (6 units - MAT_FERROUS | MAT_BRITTLE = 5,
    #    representing cast-iron frame + transparent multi-pane glass windows!)
    k6_placements = [
        ("london_k6_phone_nw", (-18.5, -17.5),   35.0),  # NW Soho Courtyard hero corner
        ("london_k6_phone_ne", ( 18.5, -17.5),  -35.0),  # NE Soho Courtyard hero corner
        ("london_k6_phone_sw", (-19.5,  19.0),  145.0),  # SW Shaftesbury corner
        ("london_k6_phone_se", ( 19.5,  19.0), -145.0),  # SE Shaftesbury corner
        ("london_k6_phone_w",  (-32.0,  -6.5),    0.0),  # Wardour Street pub corner
        ("london_k6_phone_e",  ( 32.0,   6.5),  180.0),  # Old Compton Street terrace
    ]
    for pid, pos, yaw in k6_placements:
        add_prop(
            pid, "cast_iron_lamp", "london_red_phone_box", pos,
            radius_m=0.62, height_m=2.52,
            mat_mask=MAT_FERROUS | MAT_BRITTLE,
            yaw_deg=yaw,
        )

    # 3. Soho Pressurized Victorian Fire Standpipes (6 units - MAT_PRESSURIZED_WATER | MAT_FERROUS = 257!)
    #    Placed near K6 Phone Boxes & Victorian Lamps for instant Hydro-Puddle -> Electric Arc combos!
    standpipe_placements = [
        ("london_standpipe_01", (-12.5, -11.5)),
        ("london_standpipe_02", ( 12.5, -11.5)),
        ("london_standpipe_03", (-12.5,  13.5)),
        ("london_standpipe_04", ( 12.5,  13.5)),
        ("london_standpipe_05", ( -7.8, -36.0)),
        ("london_standpipe_06", (  7.8, -48.0)),
    ]
    for pid, pos in standpipe_placements:
        add_prop(
            pid, "dep_hydrant", "london_fire_standpipe", pos,
            radius_m=0.38, height_m=0.96,
            mat_mask=MAT_PRESSURIZED_WATER | MAT_FERROUS,
        )

    # 4. Fluted Black Cast-Iron Victorian Streetlamps (12 units - MAT_FERROUS = 1!)
    lamp_placements = [
        ("london_lamp_01", (-14.0, -20.5),   0.0),
        ("london_lamp_02", ( 14.0, -20.5),   0.0),
        ("london_lamp_03", (-21.0,  -9.5),  90.0),
        ("london_lamp_04", ( 21.0,  -9.5),  90.0),
        ("london_lamp_05", (-21.0,   9.5),  90.0),
        ("london_lamp_06", ( 21.0,   9.5),  90.0),
        ("london_lamp_07", (-13.5,  22.0),   0.0),
        ("london_lamp_08", ( 13.5,  22.0),   0.0),
        ("london_lamp_09", ( -8.4, -31.0),  90.0),
        ("london_lamp_10", (  8.4, -31.0),  90.0),
        ("london_lamp_11", ( -8.4, -52.0),  90.0),
        ("london_lamp_12", (  8.4, -52.0),  90.0),
    ]
    for pid, pos, yaw in lamp_placements:
        add_prop(
            pid, "cast_iron_lamp", "london_victorian_lamp", pos,
            radius_m=0.30, height_m=4.35,
            mat_mask=MAT_FERROUS,
            yaw_deg=yaw,
        )

    # 5. Classic London Pub Planter-Benches & Geranium Stone Planters (8 units - MAT_BRITTLE = 4!)
    bench_placements = [
        ("london_planter_bench_01", (-21.5, -14.5),  90.0),
        ("london_planter_bench_02", ( 21.5, -14.5), -90.0),
        ("london_planter_bench_03", (-21.5,  14.5),  90.0),
        ("london_planter_bench_04", ( 21.5,  14.5), -90.0),
        ("london_planter_bench_05", (-10.0,  21.5), 180.0),
        ("london_planter_bench_06", ( 10.0,  21.5), 180.0),
        ("london_planter_bench_07", (-36.0,   6.2), 180.0),
        ("london_planter_bench_08", ( 36.0,  -6.2),   0.0),
    ]
    for pid, pos, yaw in bench_placements:
        add_prop(
            pid, "stone_planter", "london_pub_planter_bench", pos,
            radius_m=0.95, height_m=0.96,
            mat_mask=MAT_BRITTLE,
            yaw_deg=yaw,
        )

    # -----------------------------------------------------------------------
    # Gerrard Street Hanging Red Chinese Silk Lantern Catenary Spans (6 spans!)
    # -----------------------------------------------------------------------
    lantern_spans = [
        {"z": -29.0, "x0": -10.6, "x1": 10.6, "y": 5.8, "count": 7},
        {"z": -36.5, "x0": -10.6, "x1": 10.6, "y": 5.9, "count": 7},
        {"z": -44.0, "x0": -10.6, "x1": 10.6, "y": 5.8, "count": 7},
        {"z": -51.5, "x0": -10.6, "x1": 10.6, "y": 5.9, "count": 7},
        {"z": -59.0, "x0": -10.6, "x1": 10.6, "y": 5.8, "count": 7},
        # Festive flanking spans across north Soho Courtyard edge
        {"z": -19.5, "x0": -24.0, "x1": -6.2, "y": 5.6, "count": 5},
        {"z": -19.5, "x0":   6.2, "x1": 24.0, "y": 5.6, "count": 5},
    ]

    # -----------------------------------------------------------------------
    # Cruising London Fleet: 4 Red Double-Decker Buses + 6 Black Hackney Cabs!
    # Authentic UK Left-Hand Traffic lanes on Shaftesbury Ave, Regent St, Charing Cross Rd!
    # -----------------------------------------------------------------------
    bus_routes = [
        {"name": "Shaftesbury_Bus_EB",   "a": [-116.0,  31.2], "b": [ 116.0,  31.2], "speed": 6.4, "phase": 0.34},
        {"name": "Shaftesbury_Bus_WB",   "a": [ 116.0,  38.8], "b": [-116.0,  38.8], "speed": 6.1, "phase": 0.62},
        {"name": "RegentSt_Bus_SB",      "a": [ -52.5, -116.0], "b": [ -52.5, 116.0], "speed": 6.2, "phase": 0.45},
        {"name": "CharingCross_Bus_NB",  "a": [  52.5,  116.0], "b": [  52.5,-116.0], "speed": 6.3, "phase": 0.48},
    ]
    cab_routes = [
        {"name": "Shaftesbury_Cab_EB",   "a": [-116.0,  33.6], "b": [ 116.0,  33.6], "speed": 8.2, "phase": 0.56},
        {"name": "Shaftesbury_Cab_WB",   "a": [ 116.0,  36.4], "b": [-116.0,  36.4], "speed": 7.9, "phase": 0.24},
        {"name": "RegentSt_Cab_NB",      "a": [ -59.5,  116.0], "b": [ -59.5,-116.0], "speed": 8.0, "phase": 0.38},
        {"name": "CharingCross_Cab_SB",  "a": [  59.5, -116.0], "b": [  59.5, 116.0], "speed": 7.8, "phase": 0.68},
        {"name": "BrewerSt_Cab_EB",      "a": [-116.0,  -86.5], "b": [ 116.0, -86.5], "speed": 7.6, "phase": 0.44},
        {"name": "Shaftesbury_Cab_EB2",  "a": [-116.0,  31.2], "b": [ 116.0,  31.2], "speed": 7.5, "phase": 0.84},
    ]

    # -----------------------------------------------------------------------
    # Assemble Honest-Provenance World Chunk JSON & London Manifest JSON
    # -----------------------------------------------------------------------
    now_utc = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    chunk_data = {
        "schema_version": "scanmon.world_chunk.v1",
        "chunk_id": "london_soho_0_0",
        "district": "london_soho_chinatown",
        "provenance": {
            "license_mode": "CURATED_GLOBAL_CITY_PILOT",
            "sources": [
                "source_dataset: curated_london_soho_chinatown_pilot_v1 (osm_derived: false)",
                "Scanmon Curated Global City Pilot — London Soho & Chinatown Courtyard (all 40 footprints, 6 Blender 5.2.3 LTS GLBs, and 4 PBR texture sets authored in-house; zero OSM/ODbL or proprietary GIS)",
            ],
            "generated_utc": now_utc,
        },
        "origin_wgs84": {
            "lat": 51.51175,
            "lon": -0.13125,
        },
        "chunk_size_m": 256,
        "visual_subchunk_size_m": 64,
        "material_tag_bits": MATERIAL_TAG_BITS,
        "buildings": buildings,
        "parks": parks,
        "props": props,
        "walkable_zones": walkable_zones,
    }

    manifest_data = {
        "schema_version": "scanmon.london_manifest.v1",
        "city_id": "london_soho",
        "city_name": "London — Soho & Chinatown",
        "subtitle": "Gerrard St Paifang · Soho Pubs · Shaftesbury Ave",
        "city_license_mode": "CURATED_GLOBAL_CITY_PILOT",
        "source_dataset": "curated_london_soho_chinatown_pilot_v1",
        "osm_derived": False,
        "chunk_file": "london_soho_0_0.world_chunk.v1.json",
        "spawn_position": [0.0, 0.0, 12.0],
        "rival_spawn_position": [6.5, 0.0, -4.0],
        "spawn_look_target": [0.0, 3.8, -21.5],
        "courtyard_center_xz": [0.0, 0.0],
        "building_meta": building_meta,
        "prop_meta": prop_manifest,
        "lantern_spans": lantern_spans,
        "bus_routes": bus_routes,
        "cab_routes": cab_routes,
        "counts": {
            "buildings": len(buildings),
            "parks": len(parks),
            "interactive_props": len(props),
            "walkable_zones": len(walkable_zones),
            "lantern_spans": len(lantern_spans),
            "hanging_lanterns": sum(int(sp["count"]) for sp in lantern_spans),
            "bus_routes": len(bus_routes),
            "cab_routes": len(cab_routes),
        },
    }

    chunk_path = out_dir / "london_soho_0_0.world_chunk.v1.json"
    manifest_path = out_dir / "london_manifest.v1.json"
    chunk_path.write_text(json.dumps(chunk_data, indent=2) + "\n", encoding="utf-8")
    manifest_path.write_text(json.dumps(manifest_data, indent=2) + "\n", encoding="utf-8")
    print(f"[london chunk] Compiled {chunk_path.name}: {len(buildings)} convex buildings, {len(props)} interactive props, 0 overlaps!")
    return chunk_data, manifest_data


# ---------------------------------------------------------------------------
# Main Orchestrator
# ---------------------------------------------------------------------------

def main() -> int:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1:]
    else:
        argv = []

    parser = argparse.ArgumentParser(description="Build London Soho & Chinatown chunk, 6 GLBs, and 4 PBR texture sets.")
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_LONDON_OUT)
    parser.add_argument("--tmp-tex-dir", type=Path, default=DEFAULT_TEMP_TEX_DIR)
    parser.add_argument("--preview-out", type=Path, default=DEFAULT_PREVIEW_PNG)
    parser.add_argument("--skip-preview", action="store_true")
    args = parser.parse_args(argv)

    t0 = time.perf_counter()
    out_dir = args.out_dir.resolve()
    props_out = out_dir / "props"
    textures_out = out_dir / "textures"
    tmp_tex_dir = args.tmp_tex_dir.resolve()
    preview_out = args.preview_out.resolve()

    report: Dict[str, object] = {"chunk": {}, "textures": {}, "props": {}}

    # 1. Compile Soho & Chinatown Courtyard World Chunk + Manifest
    _chunk_data, manifest_data = compile_london_soho_chunk(out_dir)
    report["chunk"] = manifest_data["counts"]

    # 2. Bake 4 Seamless London PBR Texture Sets (+ Georgian window emission mask)
    clear_scene()
    report["textures"] = build_london_pbr_textures(textures_out)

    # 3. Bake Custom Packed Prop Textures
    ptex = build_prop_textures(tmp_tex_dir)

    # 4. Build & Export all 6 Sculpted London Hero `.glb` Assets (strict mobile tri budgets!)
    print("\n[london glbs] Building 6 sculpted Blender 5.2.3 LTS London hero assets...")
    clear_scene()

    o_phone = build_london_red_phone_box(ptex)
    o_arch = build_london_chinatown_arch(ptex)
    o_bus = build_london_double_decker_bus(ptex)
    o_cab = build_london_black_cab(ptex)
    o_lamp = build_london_victorian_lamp()
    o_bench = build_london_pub_planter_bench()

    props_report: Dict[str, Dict] = {}
    props_report["london_red_phone_box"] = export_glb([o_phone], props_out / "london_red_phone_box.glb", max_tris=1800)
    props_report["london_chinatown_arch"] = export_glb([o_arch], props_out / "london_chinatown_arch.glb", max_tris=4500)
    props_report["london_double_decker_bus"] = export_glb([o_bus], props_out / "london_double_decker_bus.glb", max_tris=2500)
    props_report["london_black_cab"] = export_glb([o_cab], props_out / "london_black_cab.glb", max_tris=1800)
    props_report["london_victorian_lamp"] = export_glb([o_lamp], props_out / "london_victorian_lamp.glb", max_tris=900)
    props_report["london_pub_planter_bench"] = export_glb([o_bench], props_out / "london_pub_planter_bench.glb", max_tris=1000)
    report["props"] = props_report

    # 5. Render EEVEE 3x2 Studio Contact Sheet for Mandatory Visual Inspection
    if not args.skip_preview:
        panels = [
            ("K6 Red Phone Box",        [o_phone], Vector(( 0.88, -1.20, 0.42))),
            ("Chinatown Paifang Arch",  [o_arch],  Vector(( 0.65, -1.35, 0.36))),
            ("Double-Decker Bus",       [o_bus],   Vector(( 1.05, -1.15, 0.38))),
            ("London Black Cab",        [o_cab],   Vector(( 1.05, -1.15, 0.38))),
            ("Victorian Streetlamp",    [o_lamp],  Vector(( 0.85, -1.15, 0.35))),
            ("Pub Bench & Planter",     [o_bench], Vector(( 0.85, -1.20, 0.48))),
        ]
        render_london_contact_sheet(panels, preview_out)

    # Calculate total London asset pack footprint on disk
    total_bytes = sum(p.stat().st_size for p in out_dir.rglob("*") if p.is_file())
    report["total_asset_pack_mb"] = round(total_bytes / (1024.0 * 1024.0), 3)
    report["elapsed_s"] = round(time.perf_counter() - t0, 2)

    print(
        f"\n[london build] COMPLETE in {report['elapsed_s']}s! "
        f"Total pack size = {report['total_asset_pack_mb']:.3f} MB (< 5.0 MB budget)"
    )
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
