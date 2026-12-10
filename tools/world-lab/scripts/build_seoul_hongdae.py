#!/usr/bin/env python3
"""
Scanmon World Lab - Seoul: Hongdae Neon Alley & Hanok Courtyard World & 3D Asset Compiler
=========================================================================================
Fourth Iconic Global City Pilot (Blender 5.2.3 LTS)

Compiles and generates the complete playable Fourth Global City World for Scanmon:
  1. `client/godot-app/assets/world/seoul/seoul_hongdae_0_0.world_chunk.v1.json`
     Honest provenance (`CURATED_GLOBAL_CITY_PILOT`, `osm_derived: false`),
     256m x 256m chunk, 64m visual sub-chunks, 40 strictly convex non-overlapping
     Hongdae brick/glass boutique & K-indie concrete buildings (0 building overlaps,
     0 walkable-zone overlaps), 32 interactive Tier-A props + 20 autumn gingko trees,
     and clean stitched walkable zones.
  2. `client/godot-app/assets/world/seoul/seoul_manifest.v1.json`
     Top-level `provenance.license_mode: "CURATED_GLOBAL_CITY_PILOT"`, Hongdae
     building metadata (4 distinct storefront signs), prop GLB roles, fairy string-light
     spans, 6 cruising Haechi orange taxi routes, and spawn points.
  3. 4 Compact 512x512 Tileable Seoul PBR Texture Sets (+ 2 emissive masks + 4 distinct
     Hongdae cafe/record/studio signage textures - total Seoul pack <= 3.5 MB!):
       - seoul_hongdae_paver_{albedo,normal,roughness}.png
       - seoul_brick_boutique_{albedo,normal,roughness,emissive}.png
       - seoul_indie_concrete_{albedo,normal,roughness,emissive}.png
       - seoul_street_asphalt_{albedo,normal,roughness}.png
       - seoul_sign_{cafe,vinyl,studio,bakery}.png
  4. 5 Sculpted, Stylized, Mobile-Budget Blender 5.2.3 LTS `.glb` Hero Assets (+Y up, Y=0):
       - seoul_hanok_pavilion.glb   (<= 3,500 tris)
       - seoul_busking_stage.glb    (<= 2,200 tris)
       - seoul_orange_taxi.glb      (<= 2,000 tris)
       - seoul_pocha_cart.glb       (<= 1,800 tris)
       - seoul_street_terrace.glb   (<= 1,400 tris)
  5. Optional EEVEE 3x2 studio inspection contact sheet for visual verification.

Usage:
  /opt/homebrew/bin/blender --background --python-exit-code 1 --python \
      tools/world-lab/scripts/build_seoul_hongdae.py -- \
      --preview-out tools/world-lab/outputs/seoul_props_contact_sheet.png
"""

from __future__ import annotations

import argparse
import datetime
import json
import math
import struct
import sys
import time
import zlib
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
DEFAULT_SEOUL_OUT = REPO_ROOT / "client/godot-app/assets/world/seoul"
DEFAULT_TEMP_TEX_DIR = Path("/tmp/scanmon_seoul_tex_cache")
DEFAULT_PREVIEW_PNG = REPO_ROOT / "tools/world-lab/outputs/seoul_props_contact_sheet.png"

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
# Crisp 5x7 Geometric Bitmap Font (Zero External Font Dependencies)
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
    "J": ["00111", "00010", "00010", "00010", "10010", "10010", "01100"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    "Q": ["01110", "10001", "10001", "10001", "10101", "10010", "01101"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "V": ["10001", "10001", "10001", "10001", "10001", "01010", "00100"],
    "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
    "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
    "Z": ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
    "0": ["01110", "10011", "10101", "10101", "11001", "10001", "01110"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
    "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
    "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
    "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
    "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
    "&": ["01100", "10010", "10100", "01000", "10101", "10010", "01101"],
    ".": ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
    "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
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
    spacing_px: int = 1,
    mask_out: Optional[np.ndarray] = None,
) -> None:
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
# Ultra-Lean Standards-Compliant PNG Encoder (RGB / Grayscale, zlib level 9)
# ---------------------------------------------------------------------------

def _png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type)
    crc = zlib.crc32(data, crc) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def save_png_optimal(path: Path, arr_topdown: np.ndarray, grayscale: bool = False) -> None:
    """Write an optimal 8-bit standard PNG (color_type=0 Grayscale or 2 RGB) using Sub scanline filter."""
    path.parent.mkdir(parents=True, exist_ok=True)
    if grayscale:
        if arr_topdown.ndim == 3:
            g = arr_topdown[..., 0]
        else:
            g = arr_topdown
        u8 = np.clip(np.rint(g * 255.0), 0, 255).astype(np.uint8)
        h, w = u8.shape
        color_type = 0
        bpp = 1
        rows = u8
    else:
        if arr_topdown.ndim == 2:
            rgb = np.stack([arr_topdown, arr_topdown, arr_topdown], axis=-1)
        else:
            rgb = arr_topdown[..., :3]
        u8 = np.clip(np.rint(rgb * 255.0), 0, 255).astype(np.uint8)
        h, w = u8.shape[:2]
        color_type = 2
        bpp = 3
        rows = u8.reshape(h, w * 3)

    # Apply PNG Sub filter (type 1) per scanline for crisp lossless high-ratio compression
    filtered = np.empty((h, 1 + rows.shape[1]), dtype=np.uint8)
    filtered[:, 0] = 1  # Sub filter
    filtered[:, 1 : 1 + bpp] = rows[:, :bpp]
    filtered[:, 1 + bpp :] = (rows[:, bpp:].astype(np.int16) - rows[:, :-bpp].astype(np.int16)) & 0xFF

    ihdr = struct.pack(">IIBBBBB", w, h, 8, color_type, 0, 0, 0)
    idat = zlib.compress(filtered.tobytes(), level=9)
    png_bytes = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", idat)
        + _png_chunk(b"IEND", b"")
    )
    path.write_bytes(png_bytes)


def box_blur_periodic(arr: np.ndarray, radius: int = 2) -> np.ndarray:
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


def make_fbm_2d(h: int, w: int, octaves: Sequence[Tuple[int, float]], seed: int) -> np.ndarray:
    acc = np.zeros((h, w), dtype=np.float32)
    wsum = 0.0
    for idx, (grid, weight) in enumerate(octaves):
        acc += weight * make_value_noise_2d(h, w, grid, seed + idx * 97)
        wsum += weight
    return acc / max(wsum, 1e-6)


def height_to_normal_gl(hgt: np.ndarray, strength: float = 3.0) -> np.ndarray:
    dx = (np.roll(hgt, -1, axis=1) - np.roll(hgt, 1, axis=1)) * 0.5 * strength
    dy = (np.roll(hgt, -1, axis=0) - np.roll(hgt, 1, axis=0)) * 0.5 * strength
    nx = -dx
    ny = dy  # OpenGL +Y up
    nz = np.ones_like(hgt, dtype=np.float32)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    out = np.empty((hgt.shape[0], hgt.shape[1], 3), dtype=np.float32)
    out[..., 0] = np.clip(nx * inv_len * 0.5 + 0.5, 0.0, 1.0)
    out[..., 1] = np.clip(ny * inv_len * 0.5 + 0.5, 0.0, 1.0)
    out[..., 2] = np.clip(nz * inv_len * 0.5 + 0.5, 0.0, 1.0)
    return out


# ---------------------------------------------------------------------------
# PART 1: Compact 512x512 Tileable Seoul Hongdae PBR Texture Sets & 4 Signs
# ---------------------------------------------------------------------------

def build_seoul_pbr_textures(tex_out: Path) -> Dict[str, Dict]:
    tex_out.mkdir(parents=True, exist_ok=True)
    stats: Dict[str, Dict] = {}
    s = 512
    yy, xx = np.mgrid[0:s, 0:s]

    # -----------------------------------------------------------------------
    # 1. seoul_hongdae_paver_{albedo,normal,roughness}.png (512x512)
    #    Hongdae cultural walkway: dark Jeju basalt pavers inlaid with pale
    #    speckled Korean terrazzo border bands & subtle warm mortar seams.
    # -----------------------------------------------------------------------
    basalt_n = make_fbm_2d(s, s, [(8, 0.40), (24, 0.35), (64, 0.25)], seed=2101)
    speck_n = make_fbm_2d(s, s, [(48, 0.55), (96, 0.45)], seed=2102)
    terrazzo_chip = make_value_noise_2d(s, s, 64, seed=2103)

    # 8x8 running-bond pavers + horizontal pale terrazzo accent band every 4 rows
    tile_h = 64
    tile_w = 128
    row_id = yy // tile_h
    col_off = (row_id % 2) * (tile_w // 2)
    col_id = ((xx + col_off) % s) // tile_w
    ly = yy % tile_h
    lx = (xx + col_off) % tile_w
    is_mortar = (ly < 3) | (lx < 3)
    is_terrazzo_row = (row_id == 0) | (row_id == 4)

    tile_hash = (((row_id * 37 + col_id * 53) % 13) / 13.0) - 0.5

    alb1 = np.zeros((s, s, 3), dtype=np.float32)
    # Warm-charcoal Jeju basalt slabs
    b_val = 0.31 + tile_hash * 0.06 + (basalt_n - 0.5) * 0.07 + (speck_n - 0.5) * 0.03
    basalt_rgb = np.stack([b_val * 0.98, b_val * 0.97, b_val * 1.01], axis=-1)

    # Speckled warm Korean cream-terrazzo walkway band with subtle coral/sage stone chips
    t_val = 0.72 + tile_hash * 0.04 + (basalt_n - 0.5) * 0.05
    terrazzo_rgb = np.stack([t_val * 1.01, t_val * 0.99, t_val * 0.95], axis=-1)
    chip_dark = terrazzo_chip < 0.10
    chip_warm = terrazzo_chip > 0.90
    terrazzo_rgb = np.where(chip_dark[..., None], (0.42, 0.44, 0.47), terrazzo_rgb)
    terrazzo_rgb = np.where(chip_warm[..., None], (0.80, 0.68, 0.58), terrazzo_rgb)

    alb1 = np.where(is_terrazzo_row[..., None], terrazzo_rgb, basalt_rgb)
    alb1 = np.where(is_mortar[..., None], (0.21, 0.21, 0.22), alb1)

    hgt1 = np.where(is_mortar, 0.28, 0.72 + (basalt_n - 0.5) * 0.14 + tile_hash * 0.05)
    hgt1 = box_blur_periodic(hgt1, radius=1)
    rgh1 = np.where(
        is_mortar,
        0.88,
        np.where(is_terrazzo_row, 0.56 + (basalt_n - 0.5) * 0.10, 0.68 + (basalt_n - 0.5) * 0.12),
    )
    rgh1 = np.clip(rgh1, 0.34, 0.92)

    save_png_optimal(tex_out / "seoul_hongdae_paver_albedo.png", alb1, grayscale=False)
    save_png_optimal(tex_out / "seoul_hongdae_paver_normal.png", height_to_normal_gl(hgt1, strength=2.6), grayscale=False)
    save_png_optimal(tex_out / "seoul_hongdae_paver_roughness.png", rgh1, grayscale=True)
    stats["seoul_hongdae_paver"] = {"size": "512x512", "mean_luma": round(float(alb1.mean()), 3)}

    # -----------------------------------------------------------------------
    # 2. seoul_brick_boutique_{albedo,normal,roughness,emissive}.png (512x512)
    #    Iconic Hongdae/Yeonnam warm grey-clay brick (`jeokbyeokdol`) with crisp
    #    black-steel floor-to-ceiling café boutique windows & warm loft glow.
    # -----------------------------------------------------------------------
    br_n = make_fbm_2d(s, s, [(10, 0.45), (32, 0.35), (64, 0.20)], seed=2201)
    br_row = yy // 16
    br_off = (br_row % 2) * 24
    br_col = ((xx + br_off) % s) // 48
    br_mortar = ((yy % 16) < 2) | (((xx + br_off) % 48) < 2)
    br_var = (((br_row * 29 + br_col * 43) % 9) / 9.0) - 0.5

    # Warm Korean dove-grey & kiln-clay brick tone
    alb2 = np.zeros((s, s, 3), dtype=np.float32)
    bv = 0.49 + br_var * 0.08 + (br_n - 0.5) * 0.07
    alb2[..., 0] = np.clip(bv * 1.05, 0.25, 0.72)
    alb2[..., 1] = np.clip(bv * 0.99, 0.24, 0.68)
    alb2[..., 2] = np.clip(bv * 0.95, 0.23, 0.66)
    alb2 = np.where(br_mortar[..., None], (0.64, 0.62, 0.59), alb2)
    hgt2 = np.where(br_mortar, 0.38, 0.74 + br_var * 0.08 + (br_n - 0.5) * 0.08)
    rgh2 = np.where(br_mortar, 0.88, np.clip(0.76 + (br_n - 0.5) * 0.12, 0.56, 0.90))
    emi2 = np.zeros((s, s, 3), dtype=np.float32)

    # Architectural horizontal dark-steel floor spandrel bands (2 stories per 512px tile!)
    for sy0, sy1 in [(0, 18), (246, 266)]:
        alb2[sy0:sy1, :] = (0.18, 0.19, 0.21)
        hgt2[sy0:sy1, :] = 0.88
        rgh2[sy0:sy1, :] = 0.42

    # 3 crisp tall black-mullion glass boutique windows per story (2 stories x 3 bays = 6 windows)
    win_rows = [(34, 224), (284, 488)]
    win_cols = [(22, 152), (190, 322), (360, 490)]
    for ri, (wy0, wy1) in enumerate(win_rows):
        for ci, (wx0, wx1) in enumerate(win_cols):
            # Outer charcoal aluminum window frame
            alb2[wy0 - 7 : wy1 + 7, wx0 - 7 : wx1 + 7] = (0.13, 0.14, 0.16)
            hgt2[wy0 - 7 : wy1 + 7, wx0 - 7 : wx1 + 7] = 0.84
            rgh2[wy0 - 7 : wy1 + 7, wx0 - 7 : wx1 + 7] = 0.36

            # Warm cozy Hongdae café/loft interior glow
            wy_rel = (yy[wy0:wy1, wx0:wx1] - wy0).astype(np.float32) / float(wy1 - wy0)
            is_lit = (ri == 1) or ((ci + ri) % 2 == 0)
            if is_lit:
                g_col = np.stack([
                    0.82 - 0.16 * wy_rel,
                    0.66 - 0.14 * wy_rel,
                    0.44 - 0.10 * wy_rel,
                ], axis=-1)
                e_col = np.stack([
                    0.96 - 0.14 * wy_rel,
                    0.72 - 0.12 * wy_rel,
                    0.40 - 0.08 * wy_rel,
                ], axis=-1)
            else:
                g_col = np.stack([
                    0.26 + 0.08 * (1.0 - wy_rel),
                    0.31 + 0.10 * (1.0 - wy_rel),
                    0.38 + 0.12 * (1.0 - wy_rel),
                ], axis=-1)
                e_col = np.zeros((wy1 - wy0, wx1 - wx0, 3), dtype=np.float32)

            alb2[wy0:wy1, wx0:wx1] = g_col
            emi2[wy0:wy1, wx0:wx1] = e_col
            hgt2[wy0:wy1, wx0:wx1] = 0.24
            rgh2[wy0:wy1, wx0:wx1] = 0.14

            # Crisp interior steel mullions (vertical center + horizontal transom)
            mx = (wx0 + wx1) // 2
            my = wy0 + int((wy1 - wy0) * 0.34)
            alb2[wy0:wy1, mx - 3 : mx + 3] = (0.13, 0.14, 0.16)
            emi2[wy0:wy1, mx - 3 : mx + 3] = (0.0, 0.0, 0.0)
            hgt2[wy0:wy1, mx - 3 : mx + 3] = 0.72
            alb2[my - 3 : my + 3, wx0:wx1] = (0.13, 0.14, 0.16)
            emi2[my - 3 : my + 3, wx0:wx1] = (0.0, 0.0, 0.0)
            hgt2[my - 3 : my + 3, wx0:wx1] = 0.72

    save_png_optimal(tex_out / "seoul_brick_boutique_albedo.png", alb2, grayscale=False)
    save_png_optimal(tex_out / "seoul_brick_boutique_normal.png", height_to_normal_gl(box_blur_periodic(hgt2, 1), strength=3.0), grayscale=False)
    save_png_optimal(tex_out / "seoul_brick_boutique_roughness.png", rgh2, grayscale=True)
    save_png_optimal(tex_out / "seoul_brick_boutique_emissive.png", emi2, grayscale=False)
    stats["seoul_brick_boutique"] = {"size": "512x512", "mean_luma": round(float(alb2.mean()), 3)}

    # -----------------------------------------------------------------------
    # 3. seoul_indie_concrete_{albedo,normal,roughness,emissive}.png (512x512)
    #    Modern Korean exposed board-form architectural concrete (`nochul concrete`)
    #    with pastel coral/mint/cream trim bands & wide studio glass showcases!
    # -----------------------------------------------------------------------
    con_n = make_fbm_2d(s, s, [(8, 0.50), (24, 0.35), (64, 0.15)], seed=2301)
    cv = 0.72 + (con_n - 0.5) * 0.08
    alb3 = np.stack([cv * 1.00, cv * 0.99, cv * 0.97], axis=-1)
    hgt3 = 0.68 + (con_n - 0.5) * 0.08
    rgh3 = np.clip(0.72 + (con_n - 0.5) * 0.12, 0.52, 0.88)
    emi3 = np.zeros((s, s, 3), dtype=np.float32)

    # Architectural formwork tie-rod seams & subtle panel grid
    for py in range(0, s, 128):
        alb3[py : py + 3, :] *= 0.80
        hgt3[py : py + 3, :] = 0.42
    for px in range(0, s, 128):
        alb3[:, px : px + 2] *= 0.84
        hgt3[:, px : px + 2] = 0.46

    # Pastel mint & warm coral Hongdae K-indie architectural accent fascia strips
    alb3[236:258, :] = (0.64, 0.82, 0.76)  # soft pastel Korean celadon-mint accent!
    rgh3[236:258, :] = 0.46
    alb3[0:18, :] = (0.86, 0.56, 0.50)     # warm pastel coral-terracotta trim!
    rgh3[0:18, :] = 0.46

    # Wide K-indie gallery & music-studio ribbon windows (upper loft + lower showcase)
    for ri, (wy0, wy1) in enumerate([(42, 212), (284, 484)]):
        for ci, (wx0, wx1) in enumerate([(26, 238), (274, 486)]):
            alb3[wy0 - 6 : wy1 + 6, wx0 - 6 : wx1 + 6] = (0.20, 0.22, 0.26)
            hgt3[wy0 - 6 : wy1 + 6, wx0 - 6 : wx1 + 6] = 0.86
            wy_rel = (yy[wy0:wy1, wx0:wx1] - wy0).astype(np.float32) / float(wy1 - wy0)
            if ri == 1:
                # Warm golden-rose boutique interior
                alb3[wy0:wy1, wx0:wx1] = np.stack([0.84 - 0.14 * wy_rel, 0.68 - 0.12 * wy_rel, 0.58 - 0.12 * wy_rel], axis=-1)
                emi3[wy0:wy1, wx0:wx1] = np.stack([0.92 - 0.12 * wy_rel, 0.68 - 0.10 * wy_rel, 0.52 - 0.10 * wy_rel], axis=-1)
            else:
                if ci == 0:
                    # Subtle lavender-cyan Hongdae indie synth studio glow!
                    alb3[wy0:wy1, wx0:wx1] = np.stack([0.52, 0.62, 0.84], axis=-1)
                    emi3[wy0:wy1, wx0:wx1] = np.stack([0.56, 0.68, 0.96], axis=-1)
                else:
                    alb3[wy0:wy1, wx0:wx1] = np.stack([0.78, 0.66, 0.48], axis=-1)
                    emi3[wy0:wy1, wx0:wx1] = np.stack([0.88, 0.68, 0.42], axis=-1)
            hgt3[wy0:wy1, wx0:wx1] = 0.22
            rgh3[wy0:wy1, wx0:wx1] = 0.16
            # Clean vertical mullions splitting each studio ribbon window into 3 panes
            for frac in (0.33, 0.67):
                mx = int(wx0 + (wx1 - wx0) * frac)
                alb3[wy0:wy1, mx - 2 : mx + 2] = (0.20, 0.22, 0.26)
                emi3[wy0:wy1, mx - 2 : mx + 2] = (0.0, 0.0, 0.0)

    save_png_optimal(tex_out / "seoul_indie_concrete_albedo.png", alb3, grayscale=False)
    save_png_optimal(tex_out / "seoul_indie_concrete_normal.png", height_to_normal_gl(box_blur_periodic(hgt3, 1), strength=2.6), grayscale=False)
    save_png_optimal(tex_out / "seoul_indie_concrete_roughness.png", rgh3, grayscale=True)
    save_png_optimal(tex_out / "seoul_indie_concrete_emissive.png", emi3, grayscale=False)
    stats["seoul_indie_concrete"] = {"size": "512x512", "mean_luma": round(float(alb3.mean()), 3)}

    # -----------------------------------------------------------------------
    # 4. seoul_street_asphalt_{albedo,normal,roughness}.png (512x512)
    #    Smooth fine-grain Seoul urban asphalt with subtle crosswalk bars and
    #    sparkle-free satin roughness floor (>= 0.36 -> silky evening sheen!).
    # -----------------------------------------------------------------------
    a_macro = make_fbm_2d(s, s, [(6, 0.50), (16, 0.35), (36, 0.15)], seed=2401)
    a_fine = make_fbm_2d(s, s, [(48, 0.60), (96, 0.40)], seed=2402)
    a_damp = np.clip((make_fbm_2d(s, s, [(6, 0.65), (14, 0.35)], seed=2403) - 0.46) * 2.2, 0.0, 1.0)
    a_damp = box_blur_periodic(a_damp, radius=3)

    base_a = (0.20 + (a_macro - 0.5) * 0.05 + (a_fine - 0.5) * 0.03) * (1.0 - 0.14 * a_damp)
    alb4 = np.stack([
        np.clip(base_a * 0.96, 0.10, 0.34),
        np.clip(base_a * 0.99, 0.10, 0.36),
        np.clip(base_a * 1.05, 0.11, 0.39),
    ], axis=-1)

    # Crisp Korean crosswalk border marking strip along edges of the asphalt tile
    paint_mask = np.zeros((s, s), dtype=bool)
    # 4 crisp white thermoplastic crosswalk bars across middle band (y=210..302)
    for bx in range(28, s - 28, 128):
        paint_mask[214:298, bx : bx + 72] = True
    # Subtle Korean yellow edge stop-line hint at top/bottom seam
    yellow_mask = (yy < 10) | (yy >= s - 10)
    alb4 = np.where(paint_mask[..., None], (0.85, 0.85, 0.83), alb4)
    alb4 = np.where(yellow_mask[..., None], (0.86, 0.70, 0.22), alb4)

    # Smooth low-noise height & satin roughness floor >= 0.36 (ZERO twilight specular sparkle!)
    hgt4 = box_blur_periodic(0.50 + (a_fine - 0.5) * 0.18 + (a_macro - 0.5) * 0.08 + paint_mask.astype(np.float32) * 0.10, radius=1)
    rgh4 = np.clip(0.76 - a_damp * 0.32 + (a_fine - 0.5) * 0.05, 0.36, 0.86)
    rgh4 = np.where(paint_mask | yellow_mask, np.clip(0.54 - a_damp * 0.14, 0.38, 0.66), rgh4)

    save_png_optimal(tex_out / "seoul_street_asphalt_albedo.png", alb4, grayscale=False)
    save_png_optimal(tex_out / "seoul_street_asphalt_normal.png", height_to_normal_gl(hgt4, strength=1.8), grayscale=False)
    save_png_optimal(tex_out / "seoul_street_asphalt_roughness.png", rgh4, grayscale=True)
    stats["seoul_street_asphalt"] = {"size": "512x512", "mean_luma": round(float(alb4.mean()), 3)}

    # -----------------------------------------------------------------------
    # 5. Four Distinct Stylized Hongdae Storefront Signage Facades (512x128)
    #    Guarantees zero duplicate identical signs on neighboring shops!
    # -----------------------------------------------------------------------
    sw, sh = 512, 128
    s_yy, s_xx = np.mgrid[0:sh, 0:sw]

    def _save_sign(fname: str, bg: Tuple[float, float, float], border: Tuple[float, float, float],
                   title: str, sub: str, title_col: Tuple[float, float, float],
                   sub_col: Tuple[float, float, float], icon_fn) -> None:
        img = np.zeros((sh, sw, 3), dtype=np.float32)
        img[:, :] = bg
        # Subtle vertical architectural gradient
        grad = 0.88 + 0.20 * (1.0 - s_yy.astype(np.float32) / float(sh))
        img = np.clip(img * grad[..., None], 0.0, 1.0)
        # Double crisp neon/brass border
        img[:8, :] = border
        img[-8:, :] = border
        img[:, :8] = border
        img[:, -8:] = border
        img[13:16, 14 : sw - 14] = tuple(min(1.0, c * 1.15) for c in border)
        img[sh - 16 : sh - 13, 14 : sw - 14] = tuple(min(1.0, c * 1.15) for c in border)
        icon_fn(img)
        draw_crisp_text(img, title, (300, 48), scale_x=4, scale_y=5, color=title_col, spacing_px=1)
        draw_crisp_text(img, sub, (300, 92), scale_x=3, scale_y=3, color=sub_col, spacing_px=1)
        save_png_optimal(tex_out / fname, img, grayscale=False)

    def _icon_cafe(img: np.ndarray) -> None:
        # Warm steaming espresso cup icon on left (x=28..106)
        img[52:98, 42:92] = (0.95, 0.88, 0.74)
        img[62:88, 92:104] = (0.95, 0.88, 0.74)
        img[68:82, 92:98] = (0.16, 0.11, 0.09)
        img[98:106, 34:100] = (0.88, 0.68, 0.34)
        # Steam curls
        for sx_c in (54, 67, 80):
            img[28:46, sx_c - 2 : sx_c + 2] = (0.98, 0.74, 0.36)

    def _icon_vinyl(img: np.ndarray) -> None:
        # Spinning electric cyan/magenta LP vinyl record emblem
        r2 = (s_xx - 68) ** 2 + (s_yy - 64) ** 2
        img[(r2 <= 42 ** 2)] = (0.10, 0.11, 0.16)
        img[(r2 <= 38 ** 2) & (r2 >= 34 ** 2)] = (0.16, 0.88, 0.96)
        img[(r2 <= 28 ** 2) & (r2 >= 25 ** 2)] = (0.96, 0.32, 0.68)
        img[(r2 <= 16 ** 2)] = (0.96, 0.34, 0.56)
        img[(r2 <= 5 ** 2)] = (0.96, 0.96, 0.98)

    def _icon_studio(img: np.ndarray) -> None:
        # Coral & violet Hongdae live synth equalizer bars
        heights = [28, 52, 74, 44, 66, 36]
        cols = [(0.98, 0.38, 0.42), (0.98, 0.66, 0.24), (0.64, 0.44, 0.98)]
        for bi, bh in enumerate(heights):
            bx0 = 26 + bi * 14
            img[102 - bh : 102, bx0 : bx0 + 10] = cols[bi % 3]

    def _icon_bakery(img: np.ndarray) -> None:
        # Warm golden bakery emblem + pastel mint botanical leaf
        r2 = (s_xx - 68) ** 2 + (s_yy - 66) ** 2
        img[r2 <= 38 ** 2] = (0.96, 0.91, 0.78)
        img[(r2 <= 32 ** 2) & (s_yy >= 54)] = (0.86, 0.56, 0.26)
        img[(r2 <= 22 ** 2) & (s_yy < 58)] = (0.34, 0.72, 0.56)

    _save_sign(
        "seoul_sign_cafe.png",
        bg=(0.16, 0.11, 0.09), border=(0.88, 0.68, 0.34),
        title="HONGDAE ROAST", sub="SPECIALTY COFFEE",
        title_col=(0.98, 0.92, 0.76), sub_col=(0.95, 0.72, 0.38),
        icon_fn=_icon_cafe,
    )
    _save_sign(
        "seoul_sign_vinyl.png",
        bg=(0.10, 0.11, 0.22), border=(0.18, 0.86, 0.96),
        title="INDIE VINYL", sub="SEOUL RECORDS & TAPE",
        title_col=(0.94, 0.98, 1.00), sub_col=(0.98, 0.46, 0.76),
        icon_fn=_icon_vinyl,
    )
    _save_sign(
        "seoul_sign_studio.png",
        bg=(0.18, 0.10, 0.24), border=(0.98, 0.40, 0.48),
        title="MAPO SOUND", sub="LIVE SYNTH STUDIO",
        title_col=(1.00, 0.90, 0.74), sub_col=(0.68, 0.86, 1.00),
        icon_fn=_icon_studio,
    )
    _save_sign(
        "seoul_sign_bakery.png",
        bg=(0.15, 0.30, 0.26), border=(0.92, 0.84, 0.66),
        title="YEONNAM BAKE", sub="HANOK TEA & PASTRY",
        title_col=(0.98, 0.95, 0.86), sub_col=(0.96, 0.74, 0.52),
        icon_fn=_icon_bakery,
    )
    stats["seoul_storefront_signs"] = {"count": 4, "size": "512x128"}

    print(f"[seoul textures] Baked 4 compact 512x512 PBR sets + 4 Hongdae signs into {tex_out}")
    return stats


# ---------------------------------------------------------------------------
# PART 2: Compact Packed Prop Textures (Hanok Plaque, Busking, Taxi, Pocha)
# ---------------------------------------------------------------------------

def build_prop_textures(tmp_dir: Path) -> Dict[str, Path]:
    tmp_dir.mkdir(parents=True, exist_ok=True)
    out: Dict[str, Path] = {}

    # 1. Hanok Courtyard Pavilion Lacquered Plaque (`HONGDAE HANOK`) 256x64
    pw, ph = 256, 64
    plq = np.full((ph, pw, 3), (0.12, 0.14, 0.22), dtype=np.float32)
    plq[:6, :] = (0.86, 0.68, 0.24)
    plq[-6:, :] = (0.86, 0.68, 0.24)
    plq[:, :6] = (0.86, 0.68, 0.24)
    plq[:, -6:] = (0.86, 0.68, 0.24)
    plq[10:54, 12:24] = (0.14, 0.50, 0.40)
    plq[10:54, pw - 24 : pw - 12] = (0.14, 0.50, 0.40)
    draw_crisp_text(plq, "HONGDAE", (pw // 2, 24), scale_x=3, scale_y=3, color=(0.98, 0.86, 0.36), spacing_px=1)
    draw_crisp_text(plq, "HANOK", (pw // 2, 46), scale_x=3, scale_y=2, color=(0.94, 0.92, 0.84), spacing_px=2)
    p1 = tmp_dir / "seoul_hanok_plaque.png"
    save_png_optimal(p1, plq, grayscale=False)
    out["hanok_plaque"] = p1

    # 2. Hongdae Busking Stage Truss Header Banner 256x64
    bw, bh = 256, 64
    bsk = np.full((bh, bw, 3), (0.11, 0.09, 0.18), dtype=np.float32)
    bsk[:5, :] = (0.98, 0.36, 0.48)
    bsk[-5:, :] = (0.20, 0.86, 0.96)
    draw_crisp_text(bsk, "HONGDAE LIVE", (bw // 2, 24), scale_x=3, scale_y=3, color=(1.00, 0.92, 0.42), spacing_px=1)
    draw_crisp_text(bsk, "BUSKING ZONE", (bw // 2, 47), scale_x=2, scale_y=2, color=(0.45, 0.94, 1.00), spacing_px=2)
    p2 = tmp_dir / "seoul_busking_banner.png"
    save_png_optimal(p2, bsk, grayscale=False)
    out["busking_banner"] = p2

    # 3. Seoul Haechi Orange Taxi Roof Sign ("TAXI") 256x64
    tw, th = 256, 64
    ts = np.full((th, tw, 3), (0.99, 0.96, 0.88), dtype=np.float32)
    ts[:7, :] = (0.92, 0.36, 0.10)
    ts[-7:, :] = (0.92, 0.36, 0.10)
    ts[:, :7] = (0.92, 0.36, 0.10)
    ts[:, -7:] = (0.92, 0.36, 0.10)
    draw_crisp_text(ts, "TAXI", (tw // 2, th // 2), scale_x=7, scale_y=6, color=(0.14, 0.12, 0.14), spacing_px=2)
    p3 = tmp_dir / "seoul_taxi_roof_sign.png"
    save_png_optimal(p3, ts, grayscale=False)
    out["taxi_sign"] = p3

    # 4. Seoul Taxi Side Haechi Stripe Livery 256x64
    lw, lh = 256, 64
    lv = np.full((lh, lw, 3), (0.92, 0.36, 0.10), dtype=np.float32)
    lv[44:58, :] = (0.82, 0.84, 0.88)  # sleek silver lower sill band
    lv[12:40, 26:230] = (0.96, 0.94, 0.90)
    draw_crisp_text(lv, "SEOUL TAXI", (lw // 2, 26), scale_x=3, scale_y=3, color=(0.86, 0.30, 0.08), spacing_px=1)
    p4 = tmp_dir / "seoul_taxi_livery.png"
    save_png_optimal(p4, lv, grayscale=False)
    out["taxi_livery"] = p4

    # 5. Korean Pocha Street-Food Signboard 256x64
    fw, fh = 256, 64
    pf = np.full((fh, fw, 3), (0.98, 0.92, 0.78), dtype=np.float32)
    pf[:6, :] = (0.86, 0.24, 0.10)
    pf[-6:, :] = (0.86, 0.24, 0.10)
    pf[:, :6] = (0.86, 0.24, 0.10)
    pf[:, -6:] = (0.86, 0.24, 0.10)
    draw_crisp_text(pf, "HONGDAE", (fw // 2, 23), scale_x=3, scale_y=3, color=(0.84, 0.18, 0.08), spacing_px=1)
    draw_crisp_text(pf, "POCHA HOT", (fw // 2, 46), scale_x=3, scale_y=2, color=(0.14, 0.14, 0.18), spacing_px=1)
    p5 = tmp_dir / "seoul_pocha_sign.png"
    save_png_optimal(p5, pf, grayscale=False)
    out["pocha_sign"] = p5

    return out


# ---------------------------------------------------------------------------
# Blender 5.2.3 LTS Scene, Material, BMesh & GLB Export Helpers
# ---------------------------------------------------------------------------

def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30


def _load_packed_image(path: Path, is_color: bool = True) -> bpy.types.Image:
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


def bm_add_cylinder(
    bm: bmesh.types.BMesh,
    center: Tuple[float, float, float],
    r_bot: float,
    r_top: float,
    height: float,
    segments: int = 10,
    mat_idx: int = 0,
    rot_euler: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    smooth: bool = True,
) -> None:
    mat = Matrix.Translation(center)
    if any(abs(a) > 1e-6 for a in rot_euler):
        mat = (
            mat
            @ Matrix.Rotation(rot_euler[2], 4, "Z")
            @ Matrix.Rotation(rot_euler[1], 4, "Y")
            @ Matrix.Rotation(rot_euler[0], 4, "X")
        )
    ret = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=r_bot,
        radius2=r_top,
        depth=height,
        matrix=mat,
    )
    vset = set(ret["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx
            f.smooth = smooth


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


def apply_box_uv(bm: bmesh.types.BMesh, meters_per_tile: float = 1.6, skip_existing_nonzero: bool = True) -> None:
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
    seat_on_z0: bool = True,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if uv_tile_m > 0.0:
        apply_box_uv(bm, meters_per_tile=uv_tile_m, skip_existing_nonzero=True)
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
    print(f"  [seoul glb] {out_path.name:28s} tris={tris:4d}/{max_tris:<4d} dims(W,H,D)={info['dims_m_xyz_gltf']} ({size_kb:.1f} KB)")
    return info


# ---------------------------------------------------------------------------
# PART 3: 5 Bespoke Sculpted Blender 5.2.3 LTS Seoul Hongdae `.glb` Assets
# ---------------------------------------------------------------------------

def build_seoul_hanok_pavilion(ptex: Dict[str, Path]) -> bpy.types.Object:
    """1. Curved Korean Giwa-Tiled Hip-and-Gable Hanok Courtyard Pavilion / Landmark Arch (<= 3,500 tris)."""
    granite = make_pbr_mat("HanokGranitePlinth", base_color=(0.64, 0.63, 0.60), metallic=0.02, roughness=0.78)
    crimson = make_pbr_mat("HanokCrimsonTimber", base_color=(0.58, 0.14, 0.13), metallic=0.04, roughness=0.44)
    jade = make_pbr_mat("HanokDancheongJade", base_color=(0.12, 0.44, 0.36), metallic=0.06, roughness=0.46)
    ochre = make_pbr_mat("HanokDancheongOchre", base_color=(0.82, 0.62, 0.22), metallic=0.14, roughness=0.38)
    giwa_dark = make_pbr_mat("HanokGiwaCharcoalTile", base_color=(0.17, 0.19, 0.23), metallic=0.12, roughness=0.52, double_sided=True)
    giwa_ridge = make_pbr_mat("HanokGiwaRidgeSlate", base_color=(0.24, 0.27, 0.31), metallic=0.14, roughness=0.46)
    plaster = make_pbr_mat("HanokLimePlaster", base_color=(0.88, 0.85, 0.78), metallic=0.0, roughness=0.84)
    plaque_mat = make_pbr_mat(
        "HanokCourtyardPlaque_Emissive",
        albedo_path=ptex["hanok_plaque"],
        roughness=0.28,
        emission_color=(-1.0, -1.0, -1.0),
        emission_strength=0.45,
    )
    lantern_glow = make_pbr_mat(
        "HanokHanjiLantern_Emissive",
        base_color=(1.00, 0.86, 0.56),
        roughness=0.22,
        emission_color=(1.00, 0.78, 0.38),
        emission_strength=1.85,
    )
    # 0=granite, 1=crimson, 2=jade, 3=ochre, 4=giwa_dark, 5=giwa_ridge, 6=plaster, 7=plaque, 8=lantern
    bm = bmesh.new()

    # 1. Four Stepped Granite Corner Plinth Stones (`juchutdol`) & Crimson Timber Columns (`gidung`)
    #    Centered at x = ±3.10, y = ±1.45 -> wide OPEN 5.4m walkable central span!
    for sx in (-3.10, 3.10):
        for sy in (-1.45, 1.45):
            # Stepped octagonal granite foundation stone
            bm_add_box(bm, (sx, sy, 0.14), (0.86, 0.86, 0.28), mat_idx=0, bevel=0.05)
            bm_add_cylinder(bm, (sx, sy, 0.36), 0.32, 0.26, 0.20, segments=8, mat_idx=0, smooth=False)
            # Tapered crimson Korean wooden column with entasis collar
            bm_add_cylinder(bm, (sx, sy, 1.88), 0.22, 0.19, 2.86, segments=10, mat_idx=1, smooth=True)
            # Carved dancheong emerald & gold capital rings
            bm_add_cylinder(bm, (sx, sy, 3.28), 0.24, 0.24, 0.16, segments=10, mat_idx=2, smooth=False)
            bm_add_box(bm, (sx, sy, 3.46), (0.56, 0.56, 0.20), mat_idx=3, bevel=0.03)
            # Bracket arm extensions (`gongpo`) fanning outward
            bm_add_box(bm, (sx, sy, 3.64), (0.84, 0.24, 0.18), mat_idx=2)
            bm_add_box(bm, (sx, sy, 3.64), (0.24, 0.84, 0.18), mat_idx=1)

    # 2. Dancheong Painted Architrave Beams (`changbang`) & Tie-Beams framing all 4 sides
    for sy in (-1.45, 1.45):
        bm_add_box(bm, (0.0, sy, 3.24), (6.65, 0.28, 0.24), mat_idx=2)
        bm_add_box(bm, (0.0, sy, 3.48), (7.10, 0.34, 0.18), mat_idx=1)
        bm_add_box(bm, (0.0, sy, 3.66), (7.50, 0.40, 0.16), mat_idx=3)
    for sx in (-3.10, 3.10):
        bm_add_box(bm, (sx, 0.0, 3.24), (0.28, 3.30, 0.24), mat_idx=2)
        bm_add_box(bm, (sx, 0.0, 3.48), (0.34, 3.70, 0.18), mat_idx=1)
        bm_add_box(bm, (sx, 0.0, 3.66), (0.40, 4.10, 0.16), mat_idx=3)

    # Traditional sculpted wood bracket spacers (`hwalban`) along main front/back eaves
    for bx in (-1.95, -0.65, 0.65, 1.95):
        for sy in (-1.45, 1.45):
            bm_add_box(bm, (bx, sy, 3.48), (0.24, 0.46, 0.30), mat_idx=3)
            bm_add_box(bm, (bx, sy, 3.68), (0.36, 0.64, 0.14), mat_idx=2)

    # Exposed circular dancheong eave rafters (`seokkarae`) under front & back overhangs
    for rx in np.linspace(-3.55, 3.55, 13):
        for sy_dir in (-1.0, 1.0):
            bm_add_cylinder(
                bm,
                (float(rx), sy_dir * 1.92, 3.78),
                0.055, 0.055, 1.15,
                segments=6,
                mat_idx=1 if int(round(rx * 2)) % 2 == 0 else 2,
                rot_euler=(sy_dir * -1.32, 0.0, 0.0),
                smooth=False,
            )

    # 3. Ornate Central Hanok Courtyard Plaque ("HONGDAE HANOK") facing BOTH -Y and +Y
    bm_add_textured_quad_slab(bm, (0.0, -1.66, 3.18), (2.25, 0.12, 0.62), "-y", mat_face=7, mat_edge=3)
    bm_add_textured_quad_slab(bm, (0.0,  1.66, 3.18), (2.25, 0.12, 0.62), "+y", mat_face=7, mat_edge=3)

    # 4. Sculpted Curved Korean Hip-and-Gable (`Paljak-Jibung`) Giwa Roof with Upturned Eave Corners!
    #    Lofted 9 x 9 parametric catenary grid with graceful corner flare (`cheoma` wing sweep!)
    nu, nv = 9, 9  # 8x8 quads = 128 tris for crisp smooth curve!
    grid_v: List[List[bmesh.types.BMVert]] = []
    for iu in range(nu):
        u = -1.0 + 2.0 * (iu / float(nu - 1))  # -1..+1 along X
        row: List[bmesh.types.BMVert] = []
        for iv in range(nv):
            v = -1.0 + 2.0 * (iv / float(nv - 1))  # -1..+1 along Y
            # Planform flares slightly wider at eaves corners
            x = u * (4.15 + 0.25 * (v * v))
            y = v * (2.55 + 0.20 * (u * u))
            # True hip-and-gable height profile: high central ridge along |u|<0.45, concave catenary slope + corner swoop!
            dx_ridge = max(0.0, abs(u) - 0.42) / 0.58
            slope_t = max(abs(v), dx_ridge)
            # Concave Korean giwa curve (steep near ridge, flattens gracefully toward eaves)
            z_base = 5.48 - 1.72 * (slope_t ** 0.72)
            # Signature Korean upturned eave corner flare (`gwitsot-eum`)!
            corner_lift = 0.42 * (abs(u) ** 2.4) * (abs(v) ** 1.6) + 0.14 * (abs(u) ** 3.0)
            z = z_base + corner_lift
            row.append(bm.verts.new((x, y, z)))
        grid_v.append(row)

    # Create roof surface & under-soffit thickness
    roof_top_faces = []
    for iu in range(nu - 1):
        for iv in range(nv - 1):
            f = bm.faces.new((
                grid_v[iu][iv],
                grid_v[iu + 1][iv],
                grid_v[iu + 1][iv + 1],
                grid_v[iu][iv + 1],
            ))
            f.material_index = 4
            f.smooth = True
            roof_top_faces.append(f)

    # Extrude slight roof thickness (0.14m) downward so eaves have solid visual volume from street level
    ret_ext = bmesh.ops.extrude_face_region(bm, geom=roof_top_faces)
    ext_verts = [ele for ele in ret_ext["geom"] if isinstance(ele, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, verts=ext_verts, vec=(0.0, 0.0, -0.15))
    for ele in ret_ext["geom"]:
        if isinstance(ele, bmesh.types.BMFace):
            ele.material_index = 4

    # White lime-plaster upper gable triangle walls (`happak`) at X = ±2.45
    for sx_s in (-1.0, 1.0):
        bm_add_box(bm, (sx_s * 2.18, 0.0, 4.45), (0.16, 1.95, 1.05), mat_idx=6)
        bm_add_box(bm, (sx_s * 2.24, 0.0, 4.45), (0.08, 0.16, 1.02), mat_idx=1)

    # Sculpted Curved Giwa Roof Tile Ribs (9 prominent ribs sweeping front & back for unmistakable texture!)
    for rx in np.linspace(-3.4, 3.4, 9):
        u_r = float(rx) / 4.25
        for side_y in (-1.0, 1.0):
            pts = []
            for k in range(5):
                vt = side_y * (0.08 + 0.90 * (k / 4.0))
                dx_r = max(0.0, abs(u_r) - 0.42) / 0.58
                st = max(abs(vt), dx_r)
                zz = 5.50 - 1.72 * (st ** 0.72) + 0.42 * (abs(u_r) ** 2.4) * (abs(vt) ** 1.6) + 0.14 * (abs(u_r) ** 3.0)
                pts.append(Vector((u_r * (4.15 + 0.25 * vt * vt), vt * (2.55 + 0.20 * u_r * u_r), zz + 0.04)))
            for k in range(len(pts) - 1):
                mid = 0.5 * (pts[k] + pts[k + 1])
                dv = pts[k + 1] - pts[k]
                L = dv.length
                if L > 0.05:
                    pitch = math.atan2(dv.z, math.hypot(dv.x, dv.y))
                    yaw = math.atan2(dv.y, dv.x)
                    bm_add_box(
                        bm,
                        (mid.x, mid.y, mid.z),
                        (L + 0.04, 0.10, 0.08),
                        mat_idx=5,
                        rot_euler=(0.0, -pitch, yaw),
                    )

    # Curved Main Roof Ridge (`yongmaru`) + Upturned Ceramic End-Finials (`chimi`)!
    bm_add_box(bm, (0.0, 0.0, 5.56), (3.85, 0.28, 0.24), mat_idx=5, bevel=0.04)
    for sx_f in (-1.92, 1.92):
        bm_add_box(bm, (sx_f, 0.0, 5.76), (0.36, 0.32, 0.34), mat_idx=3, bevel=0.04)

    # 4 Sweeping Diagonal Hip Ridges (`chunaemaru`) leading to upturned corner dragon-head finials
    for sx_s in (-1.0, 1.0):
        for sy_s in (-1.0, 1.0):
            p0 = Vector((sx_s * 1.85, sy_s * 0.10, 5.52))
            p1 = Vector((sx_s * 4.32, sy_s * 2.72, 4.32))
            mid = 0.5 * (p0 + p1)
            dv = p1 - p0
            pitch = math.atan2(dv.z, math.hypot(dv.x, dv.y))
            yaw = math.atan2(dv.y, dv.x)
            bm_add_box(bm, (mid.x, mid.y, mid.z), (dv.length, 0.18, 0.16), mat_idx=5, rot_euler=(0.0, -pitch, yaw))
            # Upturned ceramic eave finial ornament
            bm_add_box(bm, (p1.x, p1.y, p1.z + 0.14), (0.18, 0.18, 0.26), mat_idx=3)

    # 5. High Suspended Glowing Hanji Courtyard Lantern (`z = 3.55` -> clear 3.2m headroom!)
    bm_add_cylinder(bm, (0.0, 0.0, 4.15), 0.025, 0.025, 0.65, segments=6, mat_idx=5)
    bm_add_box(bm, (0.0, 0.0, 3.68), (0.44, 0.44, 0.54), mat_idx=8, bevel=0.04)
    bm_add_box(bm, (0.0, 0.0, 3.97), (0.50, 0.50, 0.07), mat_idx=1)
    bm_add_box(bm, (0.0, 0.0, 3.39), (0.50, 0.50, 0.07), mat_idx=1)

    return finalize_bmesh_object(
        "SeoulHanokPavilion",
        bm,
        [granite, crimson, jade, ochre, giwa_dark, giwa_ridge, plaster, plaque_mat, lantern_glow],
        uv_tile_m=1.6,
        seat_on_z0=True,
    )


def build_seoul_busking_stage(ptex: Dict[str, Path]) -> bpy.types.Object:
    """2. Hongdae Cultural Street Busking Arch + Marshall Twin Speaker Stacks + Fairy-Light Truss (<= 2,200 tris)."""
    wood_deck = make_pbr_mat("BuskingCedarDeck", base_color=(0.54, 0.36, 0.21), metallic=0.02, roughness=0.66)
    stage_steel = make_pbr_mat("BuskingStageFrame", base_color=(0.15, 0.16, 0.19), metallic=0.68, roughness=0.38)
    truss_alu = make_pbr_mat("BuskingAluminumTruss", base_color=(0.74, 0.77, 0.80), metallic=0.86, roughness=0.28)
    amp_tolex = make_pbr_mat("MarshallBlackTolex", base_color=(0.09, 0.09, 0.11), metallic=0.14, roughness=0.68)
    amp_grille = make_pbr_mat("MarshallWovenGrille", base_color=(0.24, 0.22, 0.20), metallic=0.18, roughness=0.76)
    amp_gold = make_pbr_mat("MarshallBrassPanel", base_color=(0.86, 0.68, 0.24), metallic=0.88, roughness=0.24)
    fairy_glow = make_pbr_mat(
        "BuskingFairyBulb_Emissive",
        base_color=(1.00, 0.90, 0.62),
        roughness=0.14,
        emission_color=(1.00, 0.84, 0.42),
        emission_strength=2.40,
    )
    neon_led = make_pbr_mat(
        "BuskingNeonEdge_Emissive",
        base_color=(0.22, 0.88, 1.00),
        roughness=0.16,
        emission_color=(0.18, 0.84, 1.00),
        emission_strength=1.90,
    )
    banner_mat = make_pbr_mat(
        "BuskingHeaderBanner_Emissive",
        albedo_path=ptex["busking_banner"],
        roughness=0.22,
        emission_color=(-1.0, -1.0, -1.0),
        emission_strength=0.95,
    )
    # 0=wood, 1=steel, 2=alu, 3=tolex, 4=grille, 5=gold, 6=fairy, 7=neon_led, 8=banner
    bm = bmesh.new()

    # 1. Raised Hongdae Timber Performance Deck (5.2m W x 2.4m D x 0.24m H) + Neon Rim + Front Step
    bm_add_box(bm, (0.0, 0.0, 0.12), (5.20, 2.40, 0.24), mat_idx=1)
    bm_add_box(bm, (0.0, 0.0, 0.255), (5.04, 2.26, 0.04), mat_idx=0)
    # Warm glowing front edge neon strip
    bm_add_box(bm, (0.0, -1.21, 0.19), (4.92, 0.05, 0.06), mat_idx=7)
    # Front access step
    bm_add_box(bm, (0.0, -1.36, 0.06), (2.20, 0.34, 0.12), mat_idx=0)

    # 2. Twin Brushed-Aluminum Box-Truss Vertical Towers (x = ±2.36) + Top Span (z = 3.55)
    for sx in (-2.36, 2.36):
        # Heavy steel baseplate
        bm_add_box(bm, (sx, 0.0, 0.29), (0.48, 0.48, 0.06), mat_idx=1)
        # 4 corner chord rails of each vertical truss tower
        for dx in (-0.14, 0.14):
            for dy in (-0.14, 0.14):
                bm_add_box(bm, (sx + dx, dy, 1.94), (0.045, 0.045, 3.24), mat_idx=2)
        # Crisp horizontal cross-rungs along truss tower
        for rz in (0.72, 1.32, 1.92, 2.52, 3.12):
            bm_add_box(bm, (sx, 0.0, rz), (0.30, 0.30, 0.04), mat_idx=2)

    # Top horizontal box-truss bridge span (z = 3.44 .. 3.72)
    for dy in (-0.14, 0.14):
        for dz in (3.44, 3.72):
            bm_add_box(bm, (0.0, dy, dz), (5.08, 0.048, 0.048), mat_idx=2)
    for rx in (-1.90, -1.26, -0.63, 0.0, 0.63, 1.26, 1.90):
        bm_add_box(bm, (rx, 0.0, 3.58), (0.045, 0.30, 0.30), mat_idx=2)

    # Illuminated "HONGDAE LIVE · BUSKING ZONE" Header Banner mounted on top truss!
    bm_add_textured_quad_slab(bm, (0.0, -0.20, 3.60), (2.95, 0.09, 0.64), "-y", mat_face=8, mat_edge=1)
    bm_add_textured_quad_slab(bm, (0.0,  0.20, 3.60), (2.95, 0.09, 0.64), "+y", mat_face=8, mat_edge=1)

    # Stage PAR Can Spotlights angled down onto stage + 11 Warm Glowing Fairy-Light Bulbs!
    for sx in (-1.65, 1.65):
        bm_add_cylinder(bm, (sx, -0.22, 3.30), 0.11, 0.08, 0.24, segments=8, mat_idx=1, rot_euler=(0.65, 0.0, 0.0))
        bm_add_ellipsoid(bm, (sx, -0.28, 3.22), (0.08, 0.08, 0.05), u_segs=6, v_segs=4, mat_idx=6)

    for bi in range(11):
        u = (bi / 10.0) * 2.0 - 1.0
        bx = u * 2.15
        sag = 0.28 * (1.0 - u * u)
        bz = 3.34 - sag
        bm_add_ellipsoid(bm, (bx, -0.16, bz), (0.065, 0.065, 0.075), u_segs=6, v_segs=4, mat_idx=6)

    # 3. Iconic Twin Marshall-Style Full Speaker Stacks (Left & Right of Stage!)
    for sx_s in (-1.0, 1.0):
        ax = sx_s * 1.68
        ay = 0.42
        yaw = sx_s * -0.22  # slightly angled inward toward audience
        # Lower 4x12 Cabinet (0.76m W x 0.40m D x 0.78m H)
        bm_add_box(bm, (ax, ay, 0.66), (0.76, 0.40, 0.78), mat_idx=3, bevel=0.02, rot_euler=(0.0, 0.0, yaw))
        # Woven speaker grille face
        gx = ax + math.sin(yaw) * 0.19
        gy = ay - math.cos(yaw) * 0.19
        bm_add_box(bm, (gx, gy, 0.66), (0.66, 0.05, 0.68), mat_idx=4, rot_euler=(0.0, 0.0, yaw))
        # Iconic gold horizontal piping badge across lower grille
        bm_add_box(bm, (gx + math.sin(yaw) * 0.03, gy - math.cos(yaw) * 0.03, 0.88), (0.36, 0.03, 0.07), mat_idx=5, rot_euler=(0.0, 0.0, yaw))
        # Upper Angled 4x12 Cabinet
        bm_add_box(bm, (ax, ay, 1.42), (0.76, 0.38, 0.74), mat_idx=3, bevel=0.02, rot_euler=(0.0, 0.0, yaw))
        bm_add_box(bm, (gx, gy, 1.42), (0.66, 0.05, 0.64), mat_idx=4, rot_euler=(0.0, 0.0, yaw))
        # Top Amplifier Head Unit with Gleaming Brass-Gold Control Faceplate!
        bm_add_box(bm, (ax, ay, 1.94), (0.74, 0.32, 0.28), mat_idx=3, bevel=0.015, rot_euler=(0.0, 0.0, yaw))
        bm_add_box(bm, (gx + math.sin(yaw) * 0.02, gy - math.cos(yaw) * 0.02, 1.91), (0.66, 0.04, 0.11), mat_idx=5, rot_euler=(0.0, 0.0, yaw))

    # 4. Angled Stage Monitor Wedge + Indie Synth Keyboard on X-Stand + Vocal Mic Stand!
    # Stage wedge front-right
    bm_add_box(bm, (0.65, -0.72, 0.39), (0.56, 0.34, 0.26), mat_idx=3, rot_euler=(-0.42, 0.0, 0.12))
    bm_add_box(bm, (0.65, -0.76, 0.44), (0.48, 0.26, 0.04), mat_idx=4, rot_euler=(-0.42, 0.0, 0.12))
    # Vocal mic stand center-front
    bm_add_cylinder(bm, (0.0, -0.45, 0.30), 0.16, 0.16, 0.04, segments=8, mat_idx=1)
    bm_add_cylinder(bm, (0.0, -0.45, 0.94), 0.018, 0.016, 1.28, segments=6, mat_idx=2)
    bm_add_ellipsoid(bm, (0.0, -0.50, 1.60), (0.045, 0.06, 0.045), u_segs=6, v_segs=4, mat_idx=2)
    # Indie synth keyboard on X-stand center-left
    bm_add_box(bm, (-0.58, 0.05, 0.66), (0.045, 0.42, 0.86), mat_idx=1, rot_euler=(0.0, 0.45, 0.0))
    bm_add_box(bm, (-0.58, 0.05, 0.66), (0.045, 0.42, 0.86), mat_idx=1, rot_euler=(0.0, -0.45, 0.0))
    bm_add_box(bm, (-0.58, 0.05, 1.06), (0.96, 0.34, 0.08), mat_idx=1, bevel=0.01)
    bm_add_box(bm, (-0.58, -0.02, 1.11), (0.86, 0.16, 0.03), mat_idx=6)

    return finalize_bmesh_object(
        "SeoulBuskingStage",
        bm,
        [wood_deck, stage_steel, truss_alu, amp_tolex, amp_grille, amp_gold, fairy_glow, neon_led, banner_mat],
        uv_tile_m=1.4,
        seat_on_z0=True,
    )


def build_seoul_orange_taxi(ptex: Dict[str, Path]) -> bpy.types.Object:
    """3. Iconic Seoul Haechi Orange-and-Silver Sedan Taxi with Illuminated 'TAXI' Roof Sign (<= 2,000 tris, front=-Y)."""
    haechi_orange = make_pbr_mat("SeoulHaechiOrange", base_color=(0.90, 0.34, 0.08), metallic=0.24, roughness=0.22)
    silver_trim = make_pbr_mat("SeoulTaxiSilverTrim", base_color=(0.80, 0.83, 0.87), metallic=0.78, roughness=0.24)
    glass = make_pbr_mat("SeoulTaxiGlass", base_color=(0.11, 0.16, 0.22), metallic=0.28, roughness=0.08)
    dark_trim = make_pbr_mat("SeoulTaxiDarkTrim", base_color=(0.11, 0.12, 0.14), metallic=0.22, roughness=0.52)
    tire_mat = make_pbr_mat("SeoulTaxiTire", base_color=(0.09, 0.09, 0.10), metallic=0.0, roughness=0.84)
    headlight = make_pbr_mat("SeoulTaxiHeadlight_Emissive", base_color=(1.0, 0.96, 0.88), roughness=0.10, emission_color=(1.0, 0.95, 0.84), emission_strength=2.6)
    taillight = make_pbr_mat("SeoulTaxiTaillight_Emissive", base_color=(0.94, 0.10, 0.12), roughness=0.14, emission_color=(0.98, 0.12, 0.12), emission_strength=2.2)
    roof_sign = make_pbr_mat(
        "SeoulTaxiRoofSign_Emissive",
        albedo_path=ptex["taxi_sign"],
        roughness=0.18,
        emission_color=(-1.0, -1.0, -1.0),
        emission_strength=1.95,
    )
    door_livery = make_pbr_mat("SeoulTaxiDoorLivery", albedo_path=ptex["taxi_livery"], metallic=0.18, roughness=0.24)
    # 0=orange, 1=silver, 2=glass, 3=dark_trim, 4=tire, 5=headlight, 6=taillight, 7=roof_sign, 8=door_livery
    bm = bmesh.new()

    # 1. Sculpted Sleek Modern Korean Sedan Profile (Lofted along Y: front=-2.26m, rear=+2.26m)
    #    Each station: (y, half_w_bot, half_w_belt, half_w_top, z_bot, z_belt, z_top)
    stations = [
        (-2.24, 0.78, 0.82, 0.72, 0.24, 0.62, 0.68),  # sleek front nose bumper
        (-1.86, 0.86, 0.90, 0.78, 0.22, 0.82, 0.90),  # front hood & fenders
        (-1.12, 0.88, 0.91, 0.78, 0.22, 0.92, 0.96),  # cowl base of windshield
        (-0.52, 0.88, 0.91, 0.68, 0.22, 0.96, 1.46),  # raked A-pillar / front roof
        ( 0.68, 0.88, 0.91, 0.68, 0.22, 0.96, 1.46),  # rear roofline
        ( 1.38, 0.87, 0.90, 0.76, 0.24, 0.96, 1.00),  # rear decklid / C-pillar base
        ( 2.18, 0.82, 0.85, 0.76, 0.26, 0.88, 0.94),  # sculpted rear trunk lip
        ( 2.26, 0.74, 0.78, 0.70, 0.28, 0.70, 0.76),  # rear bumper tail
    ]
    rings = []
    for y, wb, wm, wt, zb, zm, zt in stations:
        pts = [
            (-wb, y, zb), (wb, y, zb),
            (wm, y, zm), (wt, y, zt),
            (-wt, y, zt), (-wm, y, zm),
        ]
        rings.append([bm.verts.new(p) for p in pts])

    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(6):
            k2 = (k + 1) % 6
            f = bm.faces.new((r0[k], r0[k2], r1[k2], r1[k]))
            # Assign metallic silver roof & lower sill trim, tinted cabin windows, Haechi orange body!
            if k == 3 and i in (2, 3, 4):
                # Roof panel (i==3) silver metallic, windshield (i==2) & rear glass (i==4) dark glass
                f.material_index = 1 if i == 3 else 2
            elif k in (2, 4) and i == 3:
                f.material_index = 2  # side cabin windows
            elif k == 0:
                f.material_index = 3  # underbody chassis
            else:
                f.material_index = 0  # Seoul Haechi orange paint!
            f.smooth = (k not in (0, 3))

    # Cap front nose & rear tail
    bm.faces.new(list(reversed(rings[0]))).material_index = 0
    bm.faces.new(rings[-1]).material_index = 0

    # 2. Sleek Silver Side Sill Trim & Haechi Door Livery Plaques!
    for sx_s in (-1.0, 1.0):
        bm_add_box(bm, (sx_s * 0.90, 0.02, 0.30), (0.06, 2.42, 0.14), mat_idx=1)
        bm_add_textured_quad_slab(
            bm,
            (sx_s * 0.915, 0.04, 0.68),
            (0.03, 1.56, 0.42),
            "+x" if sx_s > 0 else "-x",
            mat_face=8,
            mat_edge=0,
        )
        # Side mirrors
        bm_add_box(bm, (sx_s * 0.96, -0.78, 1.00), (0.18, 0.12, 0.10), mat_idx=0, bevel=0.02)

    # 3. Front Dark Grille, Silver Chrome Bumper Accent, LED Headlights & Wrap-Around Taillights!
    bm_add_box(bm, (0.0, -2.25, 0.56), (0.98, 0.08, 0.24), mat_idx=3, bevel=0.02)
    bm_add_box(bm, (0.0, -2.27, 0.42), (1.42, 0.06, 0.07), mat_idx=1)
    for sx_l in (-0.64, 0.64):
        bm_add_box(bm, (sx_l, -2.20, 0.68), (0.34, 0.10, 0.13), mat_idx=5, bevel=0.015)
        bm_add_box(bm, (sx_l,  2.22, 0.78), (0.38, 0.08, 0.14), mat_idx=6, bevel=0.015)
    # Korean taxi yellow license plates front & back
    bm_add_box(bm, (0.0, -2.28, 0.48), (0.44, 0.04, 0.12), mat_idx=7)
    bm_add_box(bm, (0.0,  2.28, 0.62), (0.44, 0.04, 0.12), mat_idx=7)

    # 4. Iconic Seoul Illuminated Aerodynamic "TAXI" Roof Sign!
    bm_add_box(bm, (0.0, -0.10, 1.50), (0.52, 0.22, 0.06), mat_idx=3)
    bm_add_textured_quad_slab(bm, (0.0, -0.10, 1.62), (0.50, 0.16, 0.20), "-y", mat_face=7, mat_edge=0)
    bm_add_textured_quad_slab(bm, (0.0, -0.09, 1.62), (0.50, 0.16, 0.20), "+y", mat_face=7, mat_edge=0)

    # 5. Four Sculpted Wheels with Metallic Silver Alloy Rims
    for wx in (-0.86, 0.86):
        for wy in (-1.36, 1.32):
            bm_add_cylinder(bm, (wx, wy, 0.34), 0.34, 0.34, 0.24, segments=12, mat_idx=4, rot_euler=(0.0, math.pi * 0.5, 0.0))
            bm_add_cylinder(bm, (wx + (0.04 if wx > 0 else -0.04), wy, 0.34), 0.21, 0.21, 0.20, segments=10, mat_idx=1, rot_euler=(0.0, math.pi * 0.5, 0.0))

    return finalize_bmesh_object(
        "SeoulOrangeTaxi",
        bm,
        [haechi_orange, silver_trim, glass, dark_trim, tire_mat, headlight, taillight, roof_sign, door_livery],
        uv_tile_m=1.2,
        seat_on_z0=True,
    )


def build_seoul_pocha_cart(ptex: Dict[str, Path]) -> bpy.types.Object:
    """4. Korean Street-Food Orange Tarpaulin Pocha Canopy Stall with Warm Lantern & Steam Counter (<= 1,800 tris)."""
    tarp_orange = make_pbr_mat("PochaOrangeTarp", base_color=(0.94, 0.38, 0.08), metallic=0.02, roughness=0.46, double_sided=True)
    tarp_stripe = make_pbr_mat("PochaWarmCreamStripe", base_color=(0.96, 0.86, 0.68), metallic=0.0, roughness=0.52, double_sided=True)
    steel_cart = make_pbr_mat("PochaStainlessCounter", base_color=(0.76, 0.79, 0.82), metallic=0.84, roughness=0.26)
    dark_frame = make_pbr_mat("PochaIronFrame", base_color=(0.16, 0.17, 0.20), metallic=0.62, roughness=0.44)
    wood_bar = make_pbr_mat("PochaWarmWoodBar", base_color=(0.56, 0.36, 0.20), metallic=0.0, roughness=0.64)
    spicy_red = make_pbr_mat("PochaTteokbokkiGlow", base_color=(0.88, 0.16, 0.08), roughness=0.26, emission_color=(0.92, 0.24, 0.08), emission_strength=0.65)
    lantern_glow = make_pbr_mat(
        "PochaInteriorLantern_Emissive",
        base_color=(1.00, 0.88, 0.56),
        roughness=0.18,
        emission_color=(1.00, 0.74, 0.28),
        emission_strength=2.65,
    )
    sign_mat = make_pbr_mat(
        "PochaSignboard_Emissive",
        albedo_path=ptex["pocha_sign"],
        roughness=0.24,
        emission_color=(-1.0, -1.0, -1.0),
        emission_strength=0.85,
    )
    # 0=orange_tarp, 1=cream_stripe, 2=steel, 3=iron_frame, 4=wood, 5=spicy_tteok, 6=lantern, 7=sign
    bm = bmesh.new()

    # 1. Steel Street-Food Cart Chassis, Wheels & Serving Counter (2.15m W x 1.05m D)
    bm_add_box(bm, (0.0, 0.10, 0.58), (2.05, 0.92, 0.62), mat_idx=2, bevel=0.02)
    bm_add_box(bm, (0.0, 0.10, 0.92), (2.18, 1.06, 0.07), mat_idx=2, bevel=0.015)
    # Front timber eating bar ledge
    bm_add_box(bm, (0.0, -0.52, 0.88), (2.16, 0.30, 0.06), mat_idx=4, bevel=0.01)

    # Twin Recessed Boiling Steam Counter Vats (Spicy Red Tteokbokki + Warm Golden Odeng Broth!)
    bm_add_box(bm, (-0.48, 0.12, 0.97), (0.72, 0.58, 0.08), mat_idx=3)
    bm_add_box(bm, (-0.48, 0.12, 1.00), (0.64, 0.50, 0.04), mat_idx=5)  # bubbling spicy gochujang red!
    bm_add_box(bm, ( 0.48, 0.12, 0.97), (0.72, 0.58, 0.08), mat_idx=3)
    bm_add_box(bm, ( 0.48, 0.12, 1.00), (0.64, 0.50, 0.04), mat_idx=6)  # warm steaming fishcake broth!

    # Pneumatic Cart Wheels (Left & Right) + Rear Stabilizer Legs
    for wx in (-1.08, 1.08):
        bm_add_cylinder(bm, (wx, 0.18, 0.30), 0.30, 0.30, 0.10, segments=12, mat_idx=3, rot_euler=(0.0, math.pi * 0.5, 0.0))
        bm_add_cylinder(bm, (wx, 0.18, 0.30), 0.16, 0.16, 0.12, segments=8, mat_idx=2, rot_euler=(0.0, math.pi * 0.5, 0.0))
    for lx in (-0.88, 0.88):
        bm_add_cylinder(bm, (lx, -0.28, 0.16), 0.035, 0.035, 0.32, segments=6, mat_idx=3)

    # 2. Tubular Steel Canopy Frame Poles (4 corners supporting the orange pocha roof)
    for px in (-1.22, 1.22):
        for py in (-0.72, 0.72):
            bm_add_cylinder(bm, (px, py, 1.02), 0.03, 0.03, 2.04, segments=6, mat_idx=3)

    # 3. Sculpted Pitched Korean Orange Tarpaulin Pocha Canopy Roof + Rolled Side Curtains!
    #    Sloped roof panels meeting at z=2.45m ridge with scalloped orange/cream overhang valance
    roof_pts = [
        (-1.38, -0.88, 1.98), (1.38, -0.88, 1.98),
        ( 1.38,  0.00, 2.46), (-1.38,  0.00, 2.46),
        ( 1.38,  0.88, 1.98), (-1.38,  0.88, 1.98),
    ]
    rv = [bm.verts.new(p) for p in roof_pts]
    f_front = bm.faces.new((rv[0], rv[1], rv[2], rv[3]))
    f_back = bm.faces.new((rv[3], rv[2], rv[4], rv[5]))
    f_gl = bm.faces.new((rv[5], rv[0], rv[3]))
    f_gr = bm.faces.new((rv[1], rv[4], rv[2]))
    for f in (f_front, f_back, f_gl, f_gr):
        f.material_index = 0

    # Alternating orange & warm cream scalloped canopy overhang skirt on all 4 sides
    for vi in range(5):
        vx = -1.10 + vi * 0.55
        bm_add_box(bm, (vx, -0.88, 1.86), (0.54, 0.04, 0.24), mat_idx=0 if vi % 2 == 0 else 1)
        bm_add_box(bm, (vx,  0.88, 1.86), (0.54, 0.04, 0.24), mat_idx=0 if vi % 2 == 0 else 1)
    # Cozy orange tarpaulin back wind-screen & rolled-up side flaps
    bm_add_box(bm, (0.0, 0.82, 1.18), (2.56, 0.05, 1.35), mat_idx=0)
    for sx in (-1.28, 1.28):
        bm_add_box(bm, (sx, 0.36, 1.30), (0.05, 0.92, 1.12), mat_idx=0)

    # 4. Illuminated "HONGDAE POCHA" Front Signboard + Warm Glowing Interior Paper Lantern!
    bm_add_textured_quad_slab(bm, (0.0, -0.92, 2.16), (1.56, 0.07, 0.36), "-y", mat_face=7, mat_edge=3)
    bm_add_cylinder(bm, (0.0, -0.05, 2.18), 0.015, 0.015, 0.36, segments=6, mat_idx=3)
    bm_add_ellipsoid(bm, (0.0, -0.05, 1.86), (0.18, 0.18, 0.24), u_segs=8, v_segs=6, mat_idx=6)
    bm_add_cylinder(bm, (0.0, -0.05, 2.09), 0.09, 0.09, 0.04, segments=8, mat_idx=3)
    bm_add_cylinder(bm, (0.0, -0.05, 1.63), 0.09, 0.09, 0.04, segments=8, mat_idx=3)

    # 5. Three Classic Pocha Street-Food Stools along the Front Bar!
    for st_x in (-0.68, 0.0, 0.68):
        bm_add_cylinder(bm, (st_x, -0.78, 0.46), 0.16, 0.16, 0.05, segments=8, mat_idx=0)
        bm_add_cylinder(bm, (st_x, -0.78, 0.23), 0.025, 0.025, 0.44, segments=6, mat_idx=2)
        bm_add_cylinder(bm, (st_x, -0.78, 0.03), 0.14, 0.12, 0.04, segments=8, mat_idx=3)

    return finalize_bmesh_object(
        "SeoulPochaCart",
        bm,
        [tarp_orange, tarp_stripe, steel_cart, dark_frame, wood_bar, spicy_red, lantern_glow, sign_mat],
        uv_tile_m=1.2,
        seat_on_z0=True,
    )


def build_seoul_street_terrace() -> bpy.types.Object:
    """5. Stylized Hongdae Café Terrace Wooden Deck, Striped Umbrella & Pastel Terrazzo Planter Bollards (<= 1,400 tris)."""
    cedar_deck = make_pbr_mat("TerraceWarmCedar", base_color=(0.64, 0.44, 0.26), metallic=0.0, roughness=0.62)
    steel_dark = make_pbr_mat("TerraceCharcoalSteel", base_color=(0.16, 0.18, 0.21), metallic=0.64, roughness=0.38)
    umb_mint = make_pbr_mat("TerraceUmbrellaMint", base_color=(0.44, 0.76, 0.66), metallic=0.0, roughness=0.58, double_sided=True)
    umb_cream = make_pbr_mat("TerraceUmbrellaCream", base_color=(0.95, 0.92, 0.85), metallic=0.0, roughness=0.58, double_sided=True)
    terrazzo_pastel = make_pbr_mat("TerracePastelTerrazzo", base_color=(0.88, 0.83, 0.78), metallic=0.02, roughness=0.68)
    terrazzo_blush = make_pbr_mat("TerraceBlushTrim", base_color=(0.88, 0.66, 0.62), metallic=0.02, roughness=0.64)
    foliage_green = make_pbr_mat("TerraceShrubFoliage", base_color=(0.24, 0.48, 0.26), metallic=0.0, roughness=0.72)
    brass = make_pbr_mat("TerraceBrassAccent", base_color=(0.86, 0.70, 0.30), metallic=0.86, roughness=0.26)
    # 0=cedar, 1=steel, 2=mint, 3=cream, 4=terrazzo, 5=blush, 6=foliage, 7=brass
    bm = bmesh.new()

    # 1. Slatted Warm Cedar Café Terrace Wooden Deck (2.96m W x 2.10m D x 0.14m H)
    bm_add_box(bm, (0.0, 0.0, 0.06), (2.96, 2.10, 0.12), mat_idx=1, bevel=0.015)
    for pi in range(7):
        py = -0.84 + pi * 0.28
        bm_add_box(bm, (0.0, py, 0.135), (2.82, 0.24, 0.03), mat_idx=0)

    # 2. Central Marble-Topped Café Bistro Table + Two Curved Bistro Chairs + Coffee Cups!
    bm_add_cylinder(bm, (0.0, 0.0, 0.17), 0.26, 0.22, 0.05, segments=10, mat_idx=1)
    bm_add_cylinder(bm, (0.0, 0.0, 0.50), 0.04, 0.04, 0.68, segments=8, mat_idx=1)
    bm_add_cylinder(bm, (0.0, 0.0, 0.85), 0.46, 0.46, 0.045, segments=12, mat_idx=4)
    # Brass rim around table + twin iced coffee cups
    bm_add_cylinder(bm, (-0.14, 0.08, 0.94), 0.04, 0.048, 0.13, segments=8, mat_idx=3)
    bm_add_cylinder(bm, ( 0.15,-0.07, 0.94), 0.04, 0.048, 0.13, segments=8, mat_idx=2)

    for side in (-1.0, 1.0):
        cx = side * 0.78
        bm_add_box(bm, (cx, 0.0, 0.54), (0.42, 0.42, 0.05), mat_idx=0)
        bm_add_box(bm, (cx + side * 0.19, 0.0, 0.78), (0.05, 0.42, 0.44), mat_idx=0)
        for lx in (-0.16, 0.16):
            for ly in (-0.16, 0.16):
                bm_add_cylinder(bm, (cx + lx, ly, 0.34), 0.018, 0.018, 0.38, segments=5, mat_idx=1)

    # 3. Striped Mint-and-Cream Hongdae Café Umbrella (8-gore faceted octagonal canopy!)
    bm_add_cylinder(bm, (0.0, 0.0, 1.54), 0.032, 0.028, 1.88, segments=6, mat_idx=1)
    bm_add_ellipsoid(bm, (0.0, 0.0, 2.52), (0.055, 0.055, 0.075), u_segs=6, v_segs=3, mat_idx=7)
    apex = bm.verts.new((0.0, 0.0, 2.48))
    rim_v = []
    val_v = []
    segs = 8
    rad_u = 1.28
    for i in range(segs):
        ang = (i / float(segs)) * math.tau
        rim_v.append(bm.verts.new((rad_u * math.cos(ang), rad_u * math.sin(ang), 2.08)))
        val_v.append(bm.verts.new((rad_u * math.cos(ang), rad_u * math.sin(ang), 1.93)))
    for i in range(segs):
        j = (i + 1) % segs
        mi = 2 if (i % 2 == 0) else 3
        f_top = bm.faces.new((apex, rim_v[i], rim_v[j]))
        f_top.material_index = mi
        f_val = bm.faces.new((rim_v[i], val_v[i], val_v[j], rim_v[j]))
        f_val.material_index = mi

    # 4. Pastel Terrazzo Planter Bollards on Flanking Deck Corners with Lush Rosemary Shrubs!
    for px, py in [(-1.24, -0.78), (1.24, -0.78), (-1.24, 0.78), (1.24, 0.78)]:
        bm_add_box(bm, (px, py, 0.42), (0.42, 0.42, 0.54), mat_idx=4)
        bm_add_box(bm, (px, py, 0.68), (0.46, 0.46, 0.07), mat_idx=5)
        # Multi-lobe sculpted evergreen café shrub cluster (lean mobile tri budget!)
        bm_add_ellipsoid(bm, (px, py, 0.84), (0.20, 0.18, 0.18), u_segs=6, v_segs=3, mat_idx=6)
        bm_add_ellipsoid(bm, (px + 0.09, py - 0.06, 0.88), (0.14, 0.14, 0.13), u_segs=5, v_segs=3, mat_idx=6)
        bm_add_ellipsoid(bm, (px - 0.08, py + 0.07, 0.87), (0.14, 0.15, 0.13), u_segs=5, v_segs=3, mat_idx=6)

    return finalize_bmesh_object(
        "SeoulStreetTerrace",
        bm,
        [cedar_deck, steel_dark, umb_mint, umb_cream, terrazzo_pastel, terrazzo_blush, foliage_green, brass],
        uv_tile_m=1.2,
        seat_on_z0=True,
    )


# ---------------------------------------------------------------------------
# PART 4: Compile Seoul Hongdae World Chunk JSON & Manifest JSON (0 Overlaps!)
# ---------------------------------------------------------------------------

def _rect_poly(x0: float, z0: float, x1: float, z1: float) -> List[List[float]]:
    return [
        [round(x0, 2), round(z0, 2)],
        [round(x1, 2), round(z0, 2)],
        [round(x1, 2), round(z1, 2)],
        [round(x0, 2), round(z1, 2)],
    ]


def _subchunk_for_rect(x0: float, z0: float, x1: float, z1: float) -> List[int]:
    cx = 0.5 * (x0 + x1)
    cz = 0.5 * (z0 + z1)
    sx = max(0, min(3, int(math.floor((cx + 128.0) / 64.0))))
    sz = max(0, min(3, int(math.floor((cz + 128.0) / 64.0))))
    return [sx, sz]


def compile_seoul_hongdae_chunk(out_dir: Path) -> Tuple[Dict, Dict]:
    out_dir.mkdir(parents=True, exist_ok=True)

    buildings: List[Dict] = []
    building_meta: Dict[str, Dict] = {}
    bldg_rects: List[Tuple[str, float, float, float, float]] = []

    def add_bldg(
        bid: str,
        x0: float,
        z0: float,
        x1: float,
        z1: float,
        height_m: float,
        seoul_subtype: str,
        sign_variant: int,
        style_v1: str = "modern_midrise",
        has_terrace_canopy: bool = True,
    ) -> None:
        assert x1 > x0 + 2.0 and z1 > z0 + 2.0, f"Degenerate building {bid}"
        assert -126.0 <= x0 < x1 <= 126.0 and -126.0 <= z0 < z1 <= 126.0, f"Out-of-bounds building {bid}"
        buildings.append({
            "id": bid,
            "bin": None,
            "subchunk_xy": _subchunk_for_rect(x0, z0, x1, z1),
            "footprint_xz": _rect_poly(x0, z0, x1, z1),
            "height_m": round(height_m, 1),
            "construction_year": 2016 if seoul_subtype != "modern_tower" else 2021,
            "style_archetype": style_v1,
            "material_mask": MAT_BRITTLE | MAT_FERROUS,
        })
        building_meta[bid] = {
            "seoul_subtype": seoul_subtype,
            "sign_variant": sign_variant % 4,
            "has_canopy": has_terrace_canopy,
        }
        bldg_rects.append((bid, x0, z0, x1, z1))

    # -----------------------------------------------------------------------
    # 40 Strictly Non-Overlapping Convex Hongdae & Hanok Courtyard Buildings
    # -----------------------------------------------------------------------
    # 1. NW Inner Block (West of Hanok Promenade, North of West Alley): 6 buildings
    add_bldg("hongdae_hanok_corner_nw", -29.0, -38.0, -17.0, -23.0, 12.5, "brick_boutique", 0, "village_brownstone")
    add_bldg("hongdae_nw_cafe_01",      -43.5, -38.0, -30.5, -23.0, 15.0, "indie_concrete", 1, "modern_midrise")
    add_bldg("hongdae_nw_studio_02",    -29.0, -54.5, -17.0, -39.5, 14.0, "indie_concrete", 2, "modern_midrise")
    add_bldg("hongdae_nw_brick_03",     -43.5, -54.5, -30.5, -39.5, 17.5, "brick_boutique", 3, "village_brownstone")
    add_bldg("hongdae_nw_loft_04",      -29.0, -72.0, -17.0, -56.0, 13.5, "brick_boutique", 3, "village_brownstone")
    add_bldg("hongdae_nw_midrise_05",   -43.5, -72.0, -30.5, -56.0, 20.0, "modern_tower",   0, "modern_midrise")

    # 2. NE Inner Block (East of Hanok Promenade, North of East Alley): 6 buildings
    add_bldg("hongdae_hanok_corner_ne",  17.0, -38.0,  29.0, -23.0, 13.0, "indie_concrete", 1, "modern_midrise")
    add_bldg("hongdae_ne_bakery_01",     30.5, -38.0,  43.5, -23.0, 16.0, "brick_boutique", 3, "village_brownstone")
    add_bldg("hongdae_ne_brick_02",      17.0, -54.5,  29.0, -39.5, 14.5, "brick_boutique", 0, "village_brownstone")
    add_bldg("hongdae_ne_studio_03",     30.5, -54.5,  43.5, -39.5, 18.0, "indie_concrete", 2, "modern_midrise")
    add_bldg("hongdae_ne_gallery_04",    17.0, -72.0,  29.0, -56.0, 13.0, "indie_concrete", 2, "modern_midrise")
    add_bldg("hongdae_ne_midrise_05",    30.5, -72.0,  43.5, -56.0, 21.0, "modern_tower",   1, "modern_midrise")

    # 3. West Central Plaza Flanking Blocks (Busking Stage West): 4 buildings
    add_bldg("hongdae_busking_vinyl_w",  -34.0, -21.5, -25.0,  -9.0, 14.0, "indie_concrete", 2, "modern_midrise")
    add_bldg("hongdae_wausan_studio_nw", -44.0, -21.5, -35.2,  -9.0, 18.5, "brick_boutique", 0, "village_brownstone")
    add_bldg("hongdae_roastery_sw",      -34.0,   9.0, -25.0,  21.5, 13.5, "brick_boutique", 0, "village_brownstone")
    add_bldg("hongdae_wausan_gallery_sw",-44.0,   9.0, -35.2,  21.5, 19.0, "indie_concrete", 3, "modern_midrise")

    # 4. East Central Plaza Flanking Blocks (Pocha Alley East): 4 buildings
    add_bldg("hongdae_pocha_cafe_en",     25.0, -21.5,  34.0,  -9.0, 13.0, "brick_boutique", 3, "village_brownstone")
    add_bldg("hongdae_eoul_studio_ne",    35.2, -21.5,  44.0,  -9.0, 17.5, "indie_concrete", 1, "modern_midrise")
    add_bldg("hongdae_vinyl_corner_se",   25.0,   9.0,  34.0,  21.5, 14.5, "indie_concrete", 1, "modern_midrise")
    add_bldg("hongdae_eoul_brick_se",     35.2,   9.0,  44.0,  21.5, 18.0, "brick_boutique", 2, "village_brownstone")

    # 5. South of Yanghwa-ro Boulevard (Hongik Univ. Station Frontage): 6 buildings
    add_bldg("yanghwa_station_tower_w1", -46.0,  51.0, -22.0,  76.0, 28.0, "modern_tower",   0, "modern_midrise")
    add_bldg("yanghwa_station_plaza_c1", -20.0,  51.0,  -1.5,  74.0, 24.0, "indie_concrete", 1, "limestone_civic")
    add_bldg("yanghwa_station_plaza_c2",   1.5,  51.0,  20.0,  74.0, 26.0, "brick_boutique", 2, "soho_cast_iron")
    add_bldg("yanghwa_station_tower_e1",  22.0,  51.0,  46.0,  76.0, 30.0, "modern_tower",   3, "modern_midrise")
    add_bldg("hongik_south_block_sw",    -44.0,  80.0,  -4.0, 110.0, 34.0, "modern_tower",   2, "modern_midrise", False)
    add_bldg("hongik_south_block_se",      4.0,  80.0,  44.0, 110.0, 32.0, "modern_tower",   0, "modern_midrise", False)

    # 6. West of Wausan-ro (Yeonnam & Sangsu Skyline): 5 buildings
    add_bldg("yeonnam_west_block_n1",   -106.0, -72.0, -66.5, -40.0, 22.0, "brick_boutique", 3, "village_brownstone", False)
    add_bldg("yeonnam_west_block_n2",   -106.0, -36.0, -66.5,  -6.0, 24.0, "indie_concrete", 1, "modern_midrise", False)
    add_bldg("sangsu_west_block_s1",    -106.0,  -2.0, -66.5,  22.0, 21.0, "brick_boutique", 0, "village_brownstone", False)
    add_bldg("sangsu_west_tower_s2",    -106.0,  48.0, -66.5,  82.0, 36.0, "modern_tower",   2, "modern_midrise", False)
    add_bldg("yeonnam_nw_corner",       -106.0,-116.0, -66.5, -94.0, 26.0, "modern_tower",   1, "modern_midrise", False)

    # 7. East of Eoulmadang-ro (Donggyo-dong & Hongik Skyline): 5 buildings
    add_bldg("donggyo_east_block_n1",     66.5, -72.0, 106.0, -40.0, 23.0, "indie_concrete", 0, "modern_midrise", False)
    add_bldg("donggyo_east_block_n2",     66.5, -36.0, 106.0,  -6.0, 25.0, "brick_boutique", 2, "village_brownstone", False)
    add_bldg("hongik_east_block_s1",      66.5,  -2.0, 106.0,  22.0, 22.0, "indie_concrete", 3, "modern_midrise", False)
    add_bldg("hongik_east_tower_s2",      66.5,  48.0, 106.0,  82.0, 38.0, "modern_tower",   1, "modern_midrise", False)
    add_bldg("donggyo_ne_corner",         66.5,-116.0, 106.0, -94.0, 28.0, "modern_tower",   3, "modern_midrise", False)

    # 8. North of Sinchon-ro: 4 buildings
    add_bldg("sinchon_north_w1",         -46.0,-118.0, -24.0, -94.0, 24.0, "brick_boutique", 2, "village_brownstone", False)
    add_bldg("sinchon_north_c1",         -22.0,-118.0,  -2.0, -94.0, 20.0, "indie_concrete", 0, "modern_midrise", False)
    add_bldg("sinchon_north_c2",           2.0,-118.0,  22.0, -94.0, 22.0, "brick_boutique", 3, "village_brownstone", False)
    add_bldg("sinchon_north_e1",          24.0,-118.0,  46.0, -94.0, 26.0, "modern_tower",   1, "modern_midrise", False)

    # -----------------------------------------------------------------------
    # Parks / Plazas & Walkable Zones (100% Overlap-Free with All 40 Buildings!)
    # -----------------------------------------------------------------------
    parks = [
        {
            "id": "hongdae_central_plaza",
            "name": "Hongdae Cultural Walking Plaza",
            "polygon_xz": _rect_poly(-24.0, -22.0, 24.0, 24.0),
        },
        {
            "id": "hongdae_hanok_courtyard",
            "name": "Yeonnam Hanok Heritage Courtyard",
            "polygon_xz": _rect_poly(-16.0, -72.0, 16.0, -22.0),
        },
        {
            "id": "hongdae_west_cafe_promenade",
            "name": "Wausan Boutique Café Lane",
            "polygon_xz": _rect_poly(-48.0, -8.0, -24.0, 8.0),
        },
        {
            "id": "hongdae_east_pocha_promenade",
            "name": "Eoulmadang Pocha & Vinyl Lane",
            "polygon_xz": _rect_poly(24.0, -8.0, 48.0, 8.0),
        },
    ]

    walkable_zones = [
        {"id": "wz_hongdae_central_plaza",  "kind": "park_plaza", "bounds_xz": [-24.0, -22.0,  24.0,  24.0]},
        {"id": "wz_hanok_north_courtyard",  "kind": "park_plaza", "bounds_xz": [-16.0, -74.0,  16.0, -22.0]},
        {"id": "wz_west_cafe_alley",        "kind": "sidewalk",   "bounds_xz": [-48.0,  -8.0, -24.0,   8.0]},
        {"id": "wz_east_pocha_alley",       "kind": "sidewalk",   "bounds_xz": [ 24.0,  -8.0,  48.0,   8.0]},
        {"id": "wz_yanghwa_crosswalk_c",    "kind": "crosswalk",  "bounds_xz": [-10.0,  24.0,  10.0,  44.0]},
        {"id": "wz_yanghwa_south_walk",     "kind": "sidewalk",   "bounds_xz": [-48.0,  44.0,  48.0,  50.0]},
        {"id": "wz_yanghwa_north_walk_w",   "kind": "sidewalk",   "bounds_xz": [-48.0,  22.0, -24.0,  24.0]},
        {"id": "wz_yanghwa_north_walk_e",   "kind": "sidewalk",   "bounds_xz": [ 24.0,  22.0,  48.0,  24.0]},
        {"id": "wz_wausan_east_sidewalk",   "kind": "sidewalk",   "bounds_xz": [-48.0, -74.0, -45.0,  24.0]},
        {"id": "wz_eoul_west_sidewalk",     "kind": "sidewalk",   "bounds_xz": [ 45.0, -74.0,  48.0,  24.0]},
        {"id": "wz_sinchon_crosswalk_n",    "kind": "crosswalk",  "bounds_xz": [-10.0, -92.0,  10.0, -74.0]},
    ]

    # Strict compile-time mathematical verification: 0 building-to-building & 0 building-to-walkable overlaps!
    for i in range(len(bldg_rects)):
        id_a, ax0, az0, ax1, az1 = bldg_rects[i]
        for j in range(i + 1, len(bldg_rects)):
            id_b, bx0, bz0, bx1, bz1 = bldg_rects[j]
            if ax0 < bx1 and ax1 > bx0 and az0 < bz1 and az1 > bz0:
                raise RuntimeError(f"Building overlap detected: {id_a} overlaps {id_b}")
        for wz in walkable_zones:
            wx0, wz0, wx1, wz1 = wz["bounds_xz"]
            if ax0 < wx1 and ax1 > wx0 and az0 < wz1 and az1 > wz0:
                raise RuntimeError(f"Building {id_a} overlaps walkable zone {wz['id']}")

    # -----------------------------------------------------------------------
    # 32 Interactive Tier-A Props + 20 Autumn Gingko Trees = 52 Total Props!
    # -----------------------------------------------------------------------
    props: List[Dict] = []
    prop_meta: Dict[str, Dict] = {}

    def add_prop(
        pid: str,
        v1_kind: str,
        seoul_kind: str,
        pos: Tuple[float, float],
        radius_m: float,
        height_m: float,
        mat_mask: int,
        yaw_deg: float = 0.0,
    ) -> None:
        props.append({
            "id": pid,
            "kind": v1_kind,
            "pos_xz": [round(pos[0], 2), round(pos[1], 2)],
            "radius_m": round(radius_m, 2),
            "height_m": round(height_m, 2),
            "material_mask": mat_mask,
            "initial_state": "NORMAL",
        })
        prop_meta[pid] = {
            "seoul_kind": seoul_kind,
            "yaw_deg": round(yaw_deg, 1),
        }

    # 1. Curved Giwa Hanok Courtyard Pavilions / Landmark Arches (2 - MAT_RESONANT, open 5.4m span!)
    add_prop("seoul_hanok_pavilion_main",  "arch_landmark", "seoul_hanok_pavilion", (0.0, -21.5), 1.60, 5.85, MAT_RESONANT, yaw_deg=0.0)
    add_prop("seoul_hanok_pavilion_north", "arch_landmark", "seoul_hanok_pavilion", (0.0, -57.5), 1.60, 5.85, MAT_RESONANT, yaw_deg=180.0)

    # 2. Hongdae Cultural Busking Stages w/ Twin Marshall Amps (2 - MAT_FERROUS | MAT_RESONANT!)
    add_prop("seoul_busking_stage_main",   "bronze_bell_pylon", "seoul_busking_stage", (-16.2,  3.5), 1.85, 3.95, MAT_FERROUS | MAT_RESONANT, yaw_deg=90.0)
    add_prop("seoul_busking_stage_north",  "bronze_bell_pylon", "seoul_busking_stage", (-11.2,-39.5), 1.85, 3.95, MAT_FERROUS | MAT_RESONANT, yaw_deg=90.0)

    # 3. Acoustic Bronze Street Gongs / Chimes (2 - MAT_RESONANT | MAT_FERROUS!)
    add_prop("seoul_bronze_gong_hanok",    "bronze_bell_pylon", "seoul_bronze_gong",   ( 10.5,-34.0), 0.72, 2.85, MAT_RESONANT | MAT_FERROUS, yaw_deg=-45.0)
    add_prop("seoul_bronze_gong_plaza",    "bronze_bell_pylon", "seoul_bronze_gong",   (  9.2, 13.5), 0.72, 2.85, MAT_RESONANT | MAT_FERROUS, yaw_deg=-135.0)

    # 4. Crimson Sculpted Korean Street Hydrants (6 - MAT_PRESSURIZED_WATER | MAT_FERROUS!)
    hydrant_spots = [
        ("seoul_hydrant_01", (-19.5, -14.5)),
        ("seoul_hydrant_02", ( 19.5, -14.5)),
        ("seoul_hydrant_03", (-19.5,  18.5)),
        ("seoul_hydrant_04", ( 19.5,  18.5)),
        ("seoul_hydrant_05", (-12.8, -32.0)),
        ("seoul_hydrant_06", ( 12.8, -48.0)),
    ]
    for pid, pos in hydrant_spots:
        add_prop(pid, "dep_hydrant", "seoul_crimson_hydrant", pos, 0.36, 1.05, MAT_PRESSURIZED_WATER | MAT_FERROUS)

    # 5. Glowing Orange Tarpaulin Korean Pocha Street-Food Stalls (4 - MAT_THERMAL_IGNITABLE | MAT_FERROUS!)
    pocha_spots = [
        ("seoul_pocha_01", ( 18.2,  -7.5), -90.0),
        ("seoul_pocha_02", ( 18.2,   2.5), -90.0),
        ("seoul_pocha_03", ( 18.2,  11.5), -90.0),
        ("seoul_pocha_04", ( 31.5,  -4.2),   0.0),
    ]
    for pid, pos, yaw in pocha_spots:
        add_prop(pid, "stone_planter", "seoul_pocha_cart", pos, 1.25, 2.48, MAT_THERMAL_IGNITABLE | MAT_FERROUS, yaw_deg=yaw)

    # 6. Stylized Hongdae Café Terraces w/ Striped Umbrella & Pastel Terrazzo Planters (6 - MAT_BRITTLE!)
    terrace_spots = [
        ("seoul_terrace_01", (-18.5, -10.5),  90.0),
        ("seoul_terrace_02", (-18.5,  12.5),  90.0),
        ("seoul_terrace_03", (-11.8, -28.0),  90.0),
        ("seoul_terrace_04", ( 11.8, -28.0), -90.0),
        ("seoul_terrace_05", (-33.0,   4.2), 180.0),
        ("seoul_terrace_06", ( 33.0,   4.2), 180.0),
    ]
    for pid, pos, yaw in terrace_spots:
        add_prop(pid, "stone_planter", "seoul_street_terrace", pos, 1.20, 2.55, MAT_BRITTLE, yaw_deg=yaw)

    # 7. Interactive Glass Café Storefront Awning Showcases (4 - MAT_BRITTLE | MAT_FERROUS!)
    glass_spots = [
        ("seoul_cafe_glass_01", (-22.6, -15.5),  90.0),
        ("seoul_cafe_glass_02", ( 22.6, -15.5), -90.0),
        ("seoul_cafe_glass_03", (-22.6,  15.5),  90.0),
        ("seoul_cafe_glass_04", ( 22.6,  15.5), -90.0),
    ]
    for pid, pos, yaw in glass_spots:
        add_prop(pid, "park_bench", "seoul_glass_storefront", pos, 0.95, 2.65, MAT_BRITTLE | MAT_FERROUS, yaw_deg=yaw)

    # 8. Sculpted Hongdae Promenade Streetlamps (6 - MAT_FERROUS!)
    lamp_spots = [
        ("seoul_lamp_01", (-12.5, -19.5),   0.0),
        ("seoul_lamp_02", ( 12.5, -19.5),   0.0),
        ("seoul_lamp_03", (-12.5,  20.5),   0.0),
        ("seoul_lamp_04", ( 12.5,  20.5),   0.0),
        ("seoul_lamp_05", ( -9.2, -45.5),  90.0),
        ("seoul_lamp_06", (  9.2, -45.5), -90.0),
    ]
    for pid, pos, yaw in lamp_spots:
        add_prop(pid, "cast_iron_lamp", "seoul_street_lamp", pos, 0.30, 4.40, MAT_FERROUS, yaw_deg=yaw)

    # 9. 20 Golden-Amber Autumn Gingko Trees (`street_tree`, MultiMesh GLB tinted golden-amber!)
    gingko_spots = [
        (-21.2, -19.5), ( 21.2, -19.5), (-21.2,  21.5), ( 21.2,  21.5),
        (-13.8, -24.5), ( 13.8, -24.5), (-13.8, -36.5), ( 13.8, -36.5),
        (-13.8, -50.0), ( 13.8, -50.0), (-13.8, -64.0), ( 13.8, -64.0),
        (-28.5,  -6.2), (-40.5,  -6.2), (-28.5,   6.2), (-40.5,   6.2),
        ( 28.5,  -6.2), ( 40.5,  -6.2), ( 28.5,   6.2), ( 40.5,   6.2),
    ]
    for idx, pos in enumerate(gingko_spots, start=1):
        add_prop(
            f"seoul_gingko_{idx:02d}",
            "street_tree",
            "seoul_gingko_tree",
            pos,
            radius_m=0.52,
            height_m=6.6 + (idx % 3) * 0.65,
            mat_mask=MAT_CLIMBABLE_LAUNCH | MAT_THERMAL_IGNITABLE,
            yaw_deg=(idx * 137.5) % 360.0,
        )

    # -----------------------------------------------------------------------
    # Warm Overhead Hongdae Fairy String-Light Spans
    # -----------------------------------------------------------------------
    string_light_spans = [
        {"z": -28.0, "x0": -15.5, "x1": 15.5, "y": 5.6, "count": 9},
        {"z": -38.0, "x0": -15.5, "x1": 15.5, "y": 5.7, "count": 9},
        {"z": -48.0, "x0": -15.5, "x1": 15.5, "y": 5.6, "count": 9},
        {"z": -16.5, "x0": -23.5, "x1": -6.5, "y": 5.4, "count": 7},
        {"z": -16.5, "x0":   6.5, "x1": 23.5, "y": 5.4, "count": 7},
        {"z":   0.0, "x0":  16.5, "x1": 24.0, "y": 4.9, "count": 6},
    ]

    # -----------------------------------------------------------------------
    # 6 Cruising Seoul Haechi Orange Taxis on Perimeter Avenues (Korean Right-Hand Traffic!)
    # -----------------------------------------------------------------------
    taxi_routes = [
        {"name": "Yanghwa_Taxi_EB1",   "a": [-116.0,  37.8], "b": [ 116.0,  37.8], "speed": 8.4, "phase": 0.22},
        {"name": "Yanghwa_Taxi_EB2",   "a": [-116.0,  37.8], "b": [ 116.0,  37.8], "speed": 8.1, "phase": 0.68},
        {"name": "Yanghwa_Taxi_WB1",   "a": [ 116.0,  30.2], "b": [-116.0,  30.2], "speed": 8.2, "phase": 0.42},
        {"name": "Wausan_Taxi_SB",     "a": [ -59.5,-114.0], "b": [ -59.5, 114.0], "speed": 7.6, "phase": 0.35},
        {"name": "Eoulmadang_Taxi_NB", "a": [  59.5, 114.0], "b": [  59.5,-114.0], "speed": 7.8, "phase": 0.54},
        {"name": "Sinchon_Taxi_WB",    "a": [ 114.0, -86.2], "b": [-114.0, -86.2], "speed": 7.5, "phase": 0.61},
    ]

    now_utc = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    chunk_data = {
        "schema_version": "scanmon.world_chunk.v1",
        "chunk_id": "seoul_hongdae_0_0",
        "district": "seoul_hongdae_hanok",
        "provenance": {
            "license_mode": "CURATED_GLOBAL_CITY_PILOT",
            "sources": [
                "source_dataset: curated_seoul_hongdae_hanok_pilot_v1 (osm_derived: false)",
                "Scanmon Curated Global City Pilot — Seoul Hongdae Neon Alley & Hanok Courtyard (40 convex footprints, 5 Blender 5.2.3 LTS sculpted GLBs, and 4 compact 512x512 PBR texture sets authored in-house; zero OSM/ODbL)",
            ],
            "generated_utc": now_utc,
        },
        "origin_wgs84": {
            "lat": 37.5563,
            "lon": 126.9236,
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
        "schema_version": "scanmon.seoul_manifest.v1",
        "city_id": "seoul_hongdae",
        "city_name": "Seoul — Hongdae & Hanok",
        "subtitle": "Hongdae Busking · Hanok Courtyard · Pocha Alley",
        "provenance": {
            "license_mode": "CURATED_GLOBAL_CITY_PILOT",
            "source_dataset": "curated_seoul_hongdae_hanok_pilot_v1",
            "osm_derived": False,
            "generated_utc": now_utc,
        },
        "city_license_mode": "CURATED_GLOBAL_CITY_PILOT",
        "source_dataset": "curated_seoul_hongdae_hanok_pilot_v1",
        "osm_derived": False,
        "chunk_file": "seoul_hongdae_0_0.world_chunk.v1.json",
        "spawn_position": [0.0, 0.0, 12.0],
        "rival_spawn_position": [6.5, 0.0, 4.0],
        "spawn_look_target": [0.0, 3.6, -21.5],
        "courtyard_center_xz": [0.0, 0.0],
        "building_meta": building_meta,
        "prop_meta": prop_meta,
        "string_light_spans": string_light_spans,
        "taxi_routes": taxi_routes,
        "counts": {
            "buildings": len(buildings),
            "parks": len(parks),
            "interactive_props": sum(1 for p in props if p["kind"] != "street_tree"),
            "gingko_trees": sum(1 for p in props if p["kind"] == "street_tree"),
            "total_props": len(props),
            "walkable_zones": len(walkable_zones),
            "string_light_spans": len(string_light_spans),
            "taxi_routes": len(taxi_routes),
        },
    }

    chunk_path = out_dir / "seoul_hongdae_0_0.world_chunk.v1.json"
    manifest_path = out_dir / "seoul_manifest.v1.json"
    chunk_path.write_text(json.dumps(chunk_data, indent=2) + "\n", encoding="utf-8")
    manifest_path.write_text(json.dumps(manifest_data, indent=2) + "\n", encoding="utf-8")
    print(
        f"[seoul chunk] Compiled {chunk_path.name}: {len(buildings)} convex buildings, "
        f"{manifest_data['counts']['interactive_props']} interactive props + "
        f"{manifest_data['counts']['gingko_trees']} gingko trees, 0 overlaps!"
    )
    return chunk_data, manifest_data


# ---------------------------------------------------------------------------
# Studio Contact Sheet Preview Renderer (Visual QA of All 5 Sculpted GLBs)
# ---------------------------------------------------------------------------

def render_seoul_contact_sheet(
    panels: Sequence[Tuple[str, Sequence[bpy.types.Object], Vector]],
    out_path: Path,
) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = 480
    scene.render.resolution_y = 360
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"

    world = bpy.data.worlds.new("SeoulStudioWorld")
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.14, 0.16, 0.22, 1.0)
    bg.inputs["Strength"].default_value = 0.75
    scene.world = world

    sun_data = bpy.data.lights.new("KeySun", type="SUN")
    sun_data.energy = 3.2
    sun_data.color = (1.0, 0.94, 0.85)
    sun_obj = bpy.data.objects.new("KeySun", sun_data)
    sun_obj.rotation_euler = (math.radians(52), 0.0, math.radians(-38))
    scene.collection.objects.link(sun_obj)

    fill_data = bpy.data.lights.new("FillSun", type="SUN")
    fill_data.energy = 1.1
    fill_data.color = (0.76, 0.84, 1.0)
    fill_obj = bpy.data.objects.new("FillSun", fill_data)
    fill_obj.rotation_euler = (math.radians(40), 0.0, math.radians(140))
    scene.collection.objects.link(fill_obj)

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 42.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    all_prop_objs = [o for _, objs, _ in panels for o in objs]
    tile_imgs: List[np.ndarray] = []
    tmp_tile = Path("/tmp/seoul_contact_tile.png")

    for title, objs, view_dir in panels:
        for o in all_prop_objs:
            o.hide_render = True
        for o in objs:
            o.hide_render = False
        pts = [o.matrix_world @ v.co for o in objs if o.type == "MESH" for v in o.data.vertices]
        bmin = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        bmax = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        center = 0.5 * (bmin + bmax)
        radius = max((bmax - bmin).length * 0.5, 0.5)
        dist = radius * 2.55
        cam_pos = center + view_dir.normalized() * dist
        cam_obj.location = cam_pos
        direction = (center - cam_pos).normalized()
        cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(tmp_tile)
        bpy.ops.render.render(write_still=True)

        img = bpy.data.images.load(str(tmp_tile), check_existing=False)
        img.colorspace_settings.name = "Non-Color"
        w, h = img.size[0], img.size[1]
        buf = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(buf)
        bpy.data.images.remove(img)
        arr = buf.reshape((h, w, 4))[::-1, :, :3].copy()
        arr[:34, :] = arr[:34, :] * 0.35 + np.array([0.06, 0.07, 0.11], dtype=np.float32)
        draw_crisp_text(arr, title, (w // 2, 17), scale_x=2, scale_y=2, color=(0.98, 0.90, 0.58), spacing_px=1)
        tile_imgs.append(arr)

    # Compose 3x2 contact sheet (5 panels + dark summary tile)
    th, tw = tile_imgs[0].shape[:2]
    blank = np.full((th, tw, 3), (0.10, 0.11, 0.16), dtype=np.float32)
    draw_crisp_text(blank, "SEOUL HONGDAE", (tw // 2, th // 2 - 24), scale_x=3, scale_y=3, color=(1.0, 0.72, 0.32), spacing_px=1)
    draw_crisp_text(blank, "5 SCULPTED GLBS", (tw // 2, th // 2 + 24), scale_x=2, scale_y=2, color=(0.55, 0.92, 1.0), spacing_px=1)
    while len(tile_imgs) < 6:
        tile_imgs.append(blank)

    sheet = np.zeros((th * 2, tw * 3, 3), dtype=np.float32)
    for idx, t_arr in enumerate(tile_imgs[:6]):
        r, c = divmod(idx, 3)
        sheet[r * th : (r + 1) * th, c * tw : (c + 1) * tw] = t_arr
    save_png_optimal(out_path, sheet, grayscale=False)
    print(f"[seoul preview] Rendered studio contact sheet -> {out_path}")


# ---------------------------------------------------------------------------
# Main Orchestrator
# ---------------------------------------------------------------------------

def main() -> int:
    argv = sys.argv
    argv = argv[argv.index("--") + 1 :] if "--" in argv else []

    parser = argparse.ArgumentParser(description="Build Seoul Hongdae chunk, 5 GLBs, and 4 compact PBR sets.")
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_SEOUL_OUT)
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

    # 1. Compile Seoul Hongdae World Chunk & Manifest JSON
    _chunk, manifest = compile_seoul_hongdae_chunk(out_dir)
    report["chunk"] = manifest["counts"]

    # 2. Bake 4 Compact 512x512 Seoul PBR Texture Sets + 4 Hongdae Storefront Signs
    clear_scene()
    report["textures"] = build_seoul_pbr_textures(textures_out)

    # 3. Bake Compact Packed Prop Textures
    ptex = build_prop_textures(tmp_tex_dir)

    # 4. Build & Export all 5 Sculpted Seoul Hero `.glb` Assets (strict mobile tri budgets!)
    print("\n[seoul glbs] Building 5 sculpted Blender 5.2.3 LTS Seoul Hongdae hero assets...")
    clear_scene()

    o_hanok = build_seoul_hanok_pavilion(ptex)
    o_stage = build_seoul_busking_stage(ptex)
    o_taxi = build_seoul_orange_taxi(ptex)
    o_pocha = build_seoul_pocha_cart(ptex)
    o_terrace = build_seoul_street_terrace()

    props_report: Dict[str, Dict] = {}
    props_report["seoul_hanok_pavilion"] = export_glb([o_hanok], props_out / "seoul_hanok_pavilion.glb", max_tris=3500)
    props_report["seoul_busking_stage"] = export_glb([o_stage], props_out / "seoul_busking_stage.glb", max_tris=2200)
    props_report["seoul_orange_taxi"] = export_glb([o_taxi], props_out / "seoul_orange_taxi.glb", max_tris=2000)
    props_report["seoul_pocha_cart"] = export_glb([o_pocha], props_out / "seoul_pocha_cart.glb", max_tris=1800)
    props_report["seoul_street_terrace"] = export_glb([o_terrace], props_out / "seoul_street_terrace.glb", max_tris=1400)
    report["props"] = props_report

    # 5. Render EEVEE Studio Contact Sheet
    if not args.skip_preview:
        panels = [
            ("HANOK PAVILION", [o_hanok], Vector((0.68, -1.35, 0.42))),
            ("BUSKING STAGE",  [o_stage], Vector((0.72, -1.35, 0.36))),
            ("ORANGE TAXI",    [o_taxi],  Vector((1.05, -1.15, 0.38))),
            ("POCHA CART",     [o_pocha], Vector((0.85, -1.25, 0.38))),
            ("CAFE TERRACE",   [o_terrace], Vector((0.90, -1.15, 0.52))),
        ]
        render_seoul_contact_sheet(panels, preview_out)

    # Calculate total Seoul asset pack footprint on disk
    total_bytes = sum(p.stat().st_size for p in out_dir.rglob("*") if p.is_file())
    report["total_asset_pack_mb"] = round(total_bytes / (1024.0 * 1024.0), 3)
    report["total_asset_pack_bytes"] = total_bytes
    report["elapsed_s"] = round(time.perf_counter() - t0, 2)

    if report["total_asset_pack_mb"] > 3.5:
        raise RuntimeError(f"SEOUL DISK BUDGET EXCEEDED: {report['total_asset_pack_mb']:.3f} MB > 3.5 MB!")

    print(
        f"\n[seoul build] COMPLETE in {report['elapsed_s']}s! "
        f"Total pack size = {report['total_asset_pack_mb']:.3f} MB (<= 3.5 MB budget)"
    )
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
