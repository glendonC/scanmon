#!/usr/bin/env python3
"""
Scanmon World Lab - NYC Real 3D Asset Factory & PBR Facade Compiler (Blender 5.2.3 LTS)
========================================================================================
Offline Asset Compiler:
  1. Calibrates verified CC0 1K PBR ground/masonry textures from Poly Haven & ambientCG
     so ground surfaces NEVER blow out to white (plaza granite ~0.60 sRGB, asphalt ~#52565E).
  2. Synthesizes/bakes 4 crisp 1024x1024 NYC architectural facade PBR tile atlases
     (albedo + RNM/Sobel OpenGL normal + glass-vs-masonry roughness):
       - brownstone_facade_{albedo,normal,roughness}.png
       - soho_cast_iron_facade_{albedo,normal,roughness}.png
       - limestone_civic_facade_{albedo,normal,roughness}.png
       - modern_midrise_facade_{albedo,normal,roughness}.png
  3. Sculpts, UV-unwraps, textures, and exports all 10 hero NYC .glb assets (+Y up, y=0.0):
       - washington_square_arch.glb
       - washington_square_fountain.glb
       - nyc_dep_hydrant.glb
       - nyc_cast_iron_lamp.glb
       - nyc_park_bench.glb
       - nyc_stone_planter.glb
       - nyc_bronze_bell_pylon.glb
       - nyc_leafy_tree_a.glb
       - nyc_leafy_tree_b.glb
       - nyc_yellow_cab.glb
  4. Sculpts, rigs (19-bone humanoid Armature), skins (<=4 influences), textures (maskable
     neutral woven wool coat + CC0 denim + leather bag + stylized head/hair), and animates
     (Idle, Walk, Flee, Spectate NLA clips) client/godot-app/assets/world/characters/nyc_pedestrian.glb.
  5. Renders 5 EEVEE inspection contact sheets into tools/world-lab/outputs/asset_previews/.

Usage:
  /opt/homebrew/bin/blender --background --python-exit-code 1 --python \
      tools/world-lab/scripts/build_nyc_assets.py -- \
      --cache-dir /tmp/scanmon_cc0_cache \
      --only all
"""

from __future__ import annotations

import argparse
import json
import math
import os
import random
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Dict, List, Optional, Sequence, Tuple

import bpy
import bmesh
import numpy as np
from mathutils import Euler, Matrix, Quaternion, Vector


# ---------------------------------------------------------------------------
# Paths & Global Defaults
# ---------------------------------------------------------------------------

REPO_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_CACHE_DIR = Path("/tmp/scanmon_cc0_cache")
DEFAULT_TEXTURES_OUT = REPO_ROOT / "client/godot-app/assets/world/textures"
DEFAULT_PROPS_OUT = REPO_ROOT / "client/godot-app/assets/world/props"
DEFAULT_CHAR_OUT = REPO_ROOT / "client/godot-app/assets/world/characters"
DEFAULT_PREVIEWS_OUT = REPO_ROOT / "tools/world-lab/outputs/asset_previews"


# ---------------------------------------------------------------------------
# Pure Numpy Image / Normal / PBR Helpers (Top-Down Row Order y=0 Top)
# ---------------------------------------------------------------------------

def load_png_raw(path: Path, target_size: Optional[int] = None) -> np.ndarray:
    """Load PNG/JPG raw encoded floats [0,1] as (H, W, 4) top-down array (no gamma shift)."""
    img = bpy.data.images.load(str(path), check_existing=False)
    img.colorspace_settings.name = "Non-Color"
    if target_size is not None and (img.size[0] != target_size or img.size[1] != target_size):
        img.scale(target_size, target_size)
    w, h = img.size[0], img.size[1]
    buf = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(buf)
    bpy.data.images.remove(img)
    arr = buf.reshape((h, w, 4))
    return arr[::-1].copy()  # flip Blender bottom-up -> top-down


def save_png_raw(path: Path, arr_topdown: np.ndarray, has_alpha: bool = False) -> None:
    """Save (H, W, 3 or 4) top-down float32 [0,1] directly as exact 8-bit PNG."""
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

    img = bpy.data.images.new(f"tmp_save_{path.stem}", width=w, height=h, alpha=has_alpha)
    img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(flipped.ravel())
    img.filepath_raw = str(path)
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def tile_array(arr: np.ndarray, reps_y: int, reps_x: int, out_size: int = 1024) -> np.ndarray:
    """Tile (H,W,C) seamlessly by reps_y x reps_x and downsample cleanly to out_size."""
    h, w, c = arr.shape
    sub_h = out_size // reps_y
    sub_w = out_size // reps_x
    # Simple area-friendly strided resize via index mapping
    yi = (np.linspace(0, h - 1, sub_h)).astype(np.int32)
    xi = (np.linspace(0, w - 1, sub_w)).astype(np.int32)
    small = arr[yi][:, xi]
    tiled = np.tile(small, (reps_y, reps_x, 1))
    if tiled.shape[0] != out_size or tiled.shape[1] != out_size:
        yi2 = np.linspace(0, tiled.shape[0] - 1, out_size).astype(np.int32)
        xi2 = np.linspace(0, tiled.shape[1] - 1, out_size).astype(np.int32)
        tiled = tiled[yi2][:, xi2]
    return tiled.astype(np.float32)


def box_blur_periodic(arr: np.ndarray, radius: int = 2) -> np.ndarray:
    """Fast periodic separable box blur for soft AO / drop shadows / height bevels."""
    if radius <= 0:
        return arr.copy()
    k = 2 * radius + 1
    out = np.zeros_like(arr, dtype=np.float32)
    for d in range(-radius, radius + 1):
        out += np.roll(arr, d, axis=1)
    out /= float(k)
    out2 = np.zeros_like(arr, dtype=np.float32)
    for d in range(-radius, radius + 1):
        out2 += np.roll(out, d, axis=0)
    return out2 / float(k)


def height_to_normal_gl(height: np.ndarray, strength: float = 4.5) -> np.ndarray:
    """Convert periodic top-down height [0,1] into OpenGL normal map RGB [0,1] (+X right, +Y up)."""
    h_l = np.roll(height, 1, axis=1)
    h_r = np.roll(height, -1, axis=1)
    h_u = np.roll(height, 1, axis=0)
    h_d = np.roll(height, -1, axis=0)
    h_ul = np.roll(h_u, 1, axis=1)
    h_ur = np.roll(h_u, -1, axis=1)
    h_dl = np.roll(h_d, 1, axis=1)
    h_dr = np.roll(h_d, -1, axis=1)

    # Sobel derivatives (dx = right - left; dy_up = up - down since y=0 is top)
    dx = (h_ur + 2.0 * h_r + h_dr - (h_ul + 2.0 * h_l + h_dl)) * 0.25
    dy_up = (h_ul + 2.0 * h_u + h_ur - (h_dl + 2.0 * h_d + h_dr)) * 0.25

    nx = -dx * strength
    ny = -dy_up * strength
    nz = np.ones_like(height, dtype=np.float32)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([nx * inv_len * 0.5 + 0.5, ny * inv_len * 0.5 + 0.5, nz * inv_len * 0.5 + 0.5], axis=-1)
    return np.clip(rgb, 0.0, 1.0)


def blend_normals_rnm(base_rgb: np.ndarray, detail_rgb: np.ndarray, detail_weight: float = 1.0) -> np.ndarray:
    """Reoriented Normal Mapping (RNM) combining two OpenGL [0,1] normal maps cleanly."""
    t = base_rgb * 2.0 - 1.0
    u = detail_rgb * 2.0 - 1.0
    u[..., 0] *= detail_weight
    u[..., 1] *= detail_weight
    u_len = np.sqrt(np.sum(u * u, axis=-1, keepdims=True) + 1e-8)
    u = u / u_len

    t_mod = np.stack([t[..., 0], t[..., 1], t[..., 2] + 1.0], axis=-1)
    u_mod = np.stack([-u[..., 0], -u[..., 1], u[..., 2]], axis=-1)
    dot = np.sum(t_mod * u_mod, axis=-1, keepdims=True)
    r = t_mod * (dot / np.maximum(t_mod[..., 2:3], 1e-4)) - u_mod
    r_len = np.sqrt(np.sum(r * r, axis=-1, keepdims=True) + 1e-8)
    r = r / r_len
    return np.clip(r * 0.5 + 0.5, 0.0, 1.0)


def calibrate_albedo(
    rgb: np.ndarray,
    target_rgb: Tuple[float, float, float],
    contrast: float = 1.05,
    sat_scale: float = 1.0,
) -> np.ndarray:
    """Calibrate an sRGB albedo texture to target mean RGB while preserving natural micro-contrast."""
    mean_c = np.maximum(rgb.mean(axis=(0, 1), keepdims=True), 1e-4)
    luma_m = float(0.2126 * mean_c[0, 0, 0] + 0.7152 * mean_c[0, 0, 1] + 0.0722 * mean_c[0, 0, 2])
    tgt = np.array(target_rgb, dtype=np.float32).reshape((1, 1, 3))
    tgt_luma = float(0.2126 * target_rgb[0] + 0.7152 * target_rgb[1] + 0.0722 * target_rgb[2])

    # Extract zero-mean micro-variation around channel means
    delta = (rgb - mean_c) * contrast
    # Scale delta gracefully so very dark textures lifted up retain natural grain without clipping
    gain = min(1.85, max(0.55, tgt_luma / max(luma_m, 0.05)))
    out = tgt + delta * (0.55 + 0.45 * gain)

    if sat_scale != 1.0:
        lum = (0.2126 * out[..., 0:1] + 0.7152 * out[..., 1:2] + 0.0722 * out[..., 2:3])
        out = lum + (out - lum) * sat_scale
    return np.clip(out, 0.03, 0.94)


def make_value_noise_2d(h: int, w: int, grid: int, seed: int) -> np.ndarray:
    """Tileable bilinear periodic 2D value noise in [0,1]."""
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
    # Smoothstep interpolation
    fy = fy * fy * (3.0 - 2.0 * fy)
    fx = fx * fx * (3.0 - 2.0 * fx)

    v00 = g[np.ix_(y0, x0)]
    v10 = g[np.ix_(y0, x1)]
    v01 = g[np.ix_(y1, x0)]
    v11 = g[np.ix_(y1, x1)]
    top = v00 * (1.0 - fx[None, :]) + v10 * fx[None, :]
    bot = v01 * (1.0 - fx[None, :]) + v11 * fx[None, :]
    return top * (1.0 - fy[:, None]) + bot * fy[:, None]


# ---------------------------------------------------------------------------
# PART 1: CC0 Ground Calibration + Baked 1024x1024 NYC Architectural Facades
# ---------------------------------------------------------------------------

class FacadeCanvas:
    """1024x1024 layered PBR facade painter producing albedo, height->normal, roughness & AO."""

    def __init__(self, size: int, base_albedo: np.ndarray, base_normal: np.ndarray, base_rough: np.ndarray):
        self.size = size
        self.albedo = base_albedo[..., :3].astype(np.float32).copy()
        self.base_normal = base_normal[..., :3].astype(np.float32).copy()
        self.roughness = base_rough[..., 0].astype(np.float32).copy()
        self.height = np.full((size, size), 0.50, dtype=np.float32)
        self.ao = np.ones((size, size), dtype=np.float32)
        self.base_norm_mask = np.ones((size, size), dtype=np.float32)  # 0 on glass

    def fill_rect(
        self,
        x0: int,
        y0: int,
        x1: int,
        y1: int,
        color: Optional[Tuple[float, float, float]] = None,
        height: Optional[float] = None,
        rough: Optional[float] = None,
        ao: Optional[float] = None,
        base_blend: float = 0.0,
        norm_mask: Optional[float] = None,
    ) -> None:
        s = self.size
        xa, xb = max(0, x0), min(s, x1)
        ya, yb = max(0, y0), min(s, y1)
        if xa >= xb or ya >= yb:
            return
        if color is not None:
            col = np.array(color, dtype=np.float32).reshape((1, 1, 3))
            if base_blend > 0.0:
                self.albedo[ya:yb, xa:xb] = self.albedo[ya:yb, xa:xb] * base_blend + col * (1.0 - base_blend)
            else:
                self.albedo[ya:yb, xa:xb] = col
        if height is not None:
            self.height[ya:yb, xa:xb] = height
        if rough is not None:
            self.roughness[ya:yb, xa:xb] = rough
        if ao is not None:
            self.ao[ya:yb, xa:xb] = np.minimum(self.ao[ya:yb, xa:xb], ao)
        if norm_mask is not None:
            self.base_norm_mask[ya:yb, xa:xb] = norm_mask

    def fill_mask(
        self,
        mask: np.ndarray,
        color: Optional[Tuple[float, float, float]] = None,
        height: Optional[float] = None,
        rough: Optional[float] = None,
        ao: Optional[float] = None,
        base_blend: float = 0.0,
        norm_mask: Optional[float] = None,
    ) -> None:
        if color is not None:
            col = np.array(color, dtype=np.float32)
            if base_blend > 0.0:
                self.albedo[mask] = self.albedo[mask] * base_blend + col * (1.0 - base_blend)
            else:
                self.albedo[mask] = col
        if height is not None:
            self.height[mask] = height
        if rough is not None:
            self.roughness[mask] = rough
        if ao is not None:
            self.ao[mask] = np.minimum(self.ao[mask], ao)
        if norm_mask is not None:
            self.base_norm_mask[mask] = norm_mask

    def paint_glass_pane(
        self,
        x0: int,
        y0: int,
        x1: int,
        y1: int,
        rng: random.Random,
        tint: Tuple[float, float, float] = (0.14, 0.19, 0.25),
        arch_top: bool = False,
        rough: float = 0.12,
    ) -> np.ndarray:
        """Paint recessed reflective architectural glass with diagonal sky reflection & interior depth."""
        s = self.size
        yy, xx = np.mgrid[y0:y1, x0:x1]
        h = max(1, y1 - y0)
        w = max(1, x1 - x0)
        u = (xx - x0) / float(w)
        v = (yy - y0) / float(h)

        if arch_top:
            rad = w * 0.5
            cy = y0 + rad
            cx = (x0 + x1) * 0.5
            in_rect = yy >= cy
            in_circle = ((xx - cx) ** 2 + (yy - cy) ** 2) <= (rad * rad)
            local_mask = in_rect | in_circle
        else:
            local_mask = np.ones((h, w), dtype=bool)

        # Base dark reflective architectural glass + diagonal sky highlight
        diag = np.clip(0.55 - 0.55 * u - 0.35 * v, 0.0, 1.0)
        sky_band = np.exp(-((u * 0.75 + v * 0.55 - 0.42) ** 2) / 0.035) * 0.18
        sky_col = np.array([0.48, 0.58, 0.70], dtype=np.float32)
        base = np.array(tint, dtype=np.float32) * (0.85 + 0.30 * rng.random())

        glass = base[None, None, :] + (diag[..., None] * 0.16 + sky_band[..., None]) * sky_col[None, None, :]

        # Subtle architectural interior hint: blinds at top OR warm cozy room glow at bottom
        mode = rng.random()
        if mode < 0.38:
            # Subtle upper horizontal venetian blinds / curtain shadow
            blind_drop = 0.22 + 0.28 * rng.random()
            in_blind = v < blind_drop
            stripes = 0.88 + 0.12 * np.sin(v * 95.0)
            blind_col = np.array([0.52, 0.50, 0.46], dtype=np.float32) * stripes[..., None]
            glass = np.where(in_blind[..., None], glass * 0.55 + blind_col * 0.45, glass)
        elif mode < 0.70:
            # Subtle warm sunlit interior ambiance near lower half
            warm = np.clip((v - 0.28) * 1.3, 0.0, 1.0) * (1.0 - np.abs(u - 0.5) * 1.4)
            warm = np.clip(warm, 0.0, 1.0)
            warm_col = np.array([0.62, 0.48, 0.31], dtype=np.float32)
            glass = glass * (1.0 - warm[..., None] * 0.32) + warm_col[None, None, :] * (warm[..., None] * 0.32)

        # Dark soft shadow along inner perimeter reveal
        edge_d = np.minimum(np.minimum(u, 1.0 - u), np.minimum(v, 1.0 - v))
        edge_ao = np.clip(edge_d * 10.0, 0.42, 1.0)
        glass *= edge_ao[..., None]

        sub_alb = self.albedo[y0:y1, x0:x1]
        sub_alb[local_mask] = np.clip(glass[local_mask], 0.04, 0.82)
        self.height[y0:y1, x0:x1][local_mask] = 0.08
        self.roughness[y0:y1, x0:x1][local_mask] = rough
        self.base_norm_mask[y0:y1, x0:x1][local_mask] = 0.0
        return local_mask

    def finalize(self, normal_strength: float = 5.5, base_normal_strength: float = 0.65) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
        """Bake soft AO drop shadow + Sobel/RNM OpenGL normal map + clean roughness."""
        # Automatic subtle downward cast shadow from raised ledges/sills/cornices!
        h_above = np.roll(self.height, 4, axis=0)
        h_above2 = np.roll(self.height, 9, axis=0)
        drop = np.clip((h_above - self.height) * 1.15 + (h_above2 - self.height) * 0.55, 0.0, 0.42)
        drop_soft = box_blur_periodic(drop, radius=3)

        # Subtle crevice AO where height dips below neighborhood
        h_blur = box_blur_periodic(self.height, radius=5)
        crevice = np.clip((h_blur - self.height) * 1.2, 0.0, 0.30)

        ao_final = np.clip(self.ao * (1.0 - drop_soft * 0.72) * (1.0 - crevice * 0.55), 0.36, 1.0)
        albedo_out = np.clip(self.albedo * ao_final[..., None], 0.03, 0.94)

        # Soften height slightly (1px) for clean chamfered normal transitions
        h_smooth = box_blur_periodic(self.height, radius=1)
        arch_normal = height_to_normal_gl(h_smooth, strength=normal_strength)

        # Flatten base normal where glass is present
        flat_n = np.array([0.5, 0.5, 1.0], dtype=np.float32).reshape((1, 1, 3))
        masked_base = flat_n * (1.0 - self.base_norm_mask[..., None]) + self.base_normal * self.base_norm_mask[..., None]
        normal_out = blend_normals_rnm(arch_normal, masked_base, detail_weight=base_normal_strength)

        rough_out = np.clip(self.roughness, 0.08, 0.98)
        return albedo_out, normal_out, rough_out


def build_all_textures(cache_dir: Path, textures_out: Path) -> Dict[str, Dict]:
    """Calibrate all 6 CC0 ground/masonry PBR sets and synthesize 4 NYC facade PBR atlases."""
    print("[textures] Calibrating 6 CC0 ground/masonry PBR sets + baking 4 NYC facade PBR atlases...")
    textures_out.mkdir(parents=True, exist_ok=True)
    stats: Dict[str, Dict] = {}

    def cache_p(slot: str, kind: str) -> Path:
        return cache_dir / slot / f"{slot}_{kind}.png"

    # --- A. Calibrate 6 Real CC0 Ground / Masonry PBR Sets ---
    ground_specs = [
        # (slot, target_rgb, contrast, sat_scale, rough_min, rough_max)
        ("plaza_granite",     (0.615, 0.598, 0.568), 1.15, 0.85, 0.68, 0.92),  # warm muted grey-beige ~0.60 sRGB
        ("park_grass",        (0.285, 0.395, 0.215), 1.05, 0.92, 0.82, 0.96),  # lush muted NYC park grass
        ("nyc_asphalt",       (0.322, 0.337, 0.369), 1.02, 0.88, 0.76, 0.94),  # dark warm charcoal #52565E
        ("sidewalk_concrete", (0.575, 0.562, 0.538), 1.08, 0.80, 0.78, 0.94),  # NYC brushed concrete slabs
        ("roof_tar_gravel",   (0.425, 0.415, 0.405), 1.06, 0.72, 0.84, 0.97),  # urban gravel/tar roof
        ("limestone_marble",  (0.745, 0.715, 0.658), 1.02, 0.88, 0.54, 0.80),  # warm Tuckahoe limestone/marble
    ]

    for slot, tgt_rgb, contrast, sat_s, r_lo, r_hi in ground_specs:
        alb = load_png_raw(cache_p(slot, "albedo"), target_size=1024)
        nrm = load_png_raw(cache_p(slot, "normal"), target_size=1024)
        rgh = load_png_raw(cache_p(slot, "roughness"), target_size=1024)

        alb_cal = calibrate_albedo(alb[..., :3], tgt_rgb, contrast=contrast, sat_scale=sat_s)
        # Subtle tile grout darkening boost on plaza_granite so flagstones read cleanly from distance
        if slot == "plaza_granite":
            raw_luma = 0.2126 * alb[..., 0] + 0.7152 * alb[..., 1] + 0.0722 * alb[..., 2]
            grout = np.clip((0.27 - raw_luma) * 5.0, 0.0, 1.0)
            alb_cal = np.clip(alb_cal * (1.0 - grout[..., None] * 0.24), 0.15, 0.82)

        rgh_v = rgh[..., 0]
        r_min, r_max = float(rgh_v.min()), float(rgh_v.max())
        if r_max - r_min > 1e-3:
            rgh_cal = r_lo + (rgh_v - r_min) / (r_max - r_min) * (r_hi - r_lo)
        else:
            rgh_cal = np.full_like(rgh_v, 0.5 * (r_lo + r_hi))

        save_png_raw(textures_out / f"{slot}_albedo.png", alb_cal, has_alpha=False)
        save_png_raw(textures_out / f"{slot}_normal.png", nrm[..., :3], has_alpha=False)
        save_png_raw(textures_out / f"{slot}_roughness.png", rgh_cal, has_alpha=False)

        mean_rgb = alb_cal.mean(axis=(0, 1))
        luma = float(0.2126 * mean_rgb[0] + 0.7152 * mean_rgb[1] + 0.0722 * mean_rgb[2])
        stats[slot] = {"size": "1024x1024", "mean_srgb_luma": round(luma, 3)}
        print(f"  [cal] {slot:20s} luma={luma:.3f} rgb=({mean_rgb[0]:.2f},{mean_rgb[1]:.2f},{mean_rgb[2]:.2f})")

    # --- Load CC0 architectural base materials for facade baking ---
    brick_alb = tile_array(load_png_raw(cache_p("base_red_brick", "albedo"), 1024), 2, 2, 1024)
    brick_nrm = tile_array(load_png_raw(cache_p("base_red_brick", "normal"), 1024), 2, 2, 1024)
    brick_rgh = tile_array(load_png_raw(cache_p("base_red_brick", "roughness"), 1024), 2, 2, 1024)

    sand_alb = tile_array(load_png_raw(cache_p("base_sandstone", "albedo"), 1024), 2, 2, 1024)
    sand_nrm = tile_array(load_png_raw(cache_p("base_sandstone", "normal"), 1024), 2, 2, 1024)
    sand_rgh = tile_array(load_png_raw(cache_p("base_sandstone", "roughness"), 1024), 2, 2, 1024)

    iron_alb = tile_array(load_png_raw(cache_p("base_metal_plate", "albedo"), 1024), 2, 2, 1024)
    iron_nrm = tile_array(load_png_raw(cache_p("base_metal_plate", "normal"), 1024), 2, 2, 1024)
    iron_rgh = tile_array(load_png_raw(cache_p("base_metal_plate", "roughness"), 1024), 2, 2, 1024)

    marb_alb = load_png_raw(textures_out / "limestone_marble_albedo.png", 1024)
    conc_alb = load_png_raw(textures_out / "sidewalk_concrete_albedo.png", 1024)
    conc_nrm = load_png_raw(textures_out / "sidewalk_concrete_normal.png", 1024)
    conc_rgh = load_png_raw(textures_out / "sidewalk_concrete_roughness.png", 1024)

    # -----------------------------------------------------------------------
    # FACADE 1: Greenwich Village Brownstone / Brick Townhouse (3 stories x 4 bays)
    # -----------------------------------------------------------------------
    rng = random.Random(401)
    bs_base = calibrate_albedo(brick_alb[..., :3], (0.52, 0.34, 0.27), contrast=1.18, sat_scale=1.08)
    bs_rgh = np.clip(0.76 + (brick_rgh[..., 0] - 0.5) * 0.22, 0.74, 0.90)
    fc = FacadeCanvas(1024, bs_base, brick_nrm, np.repeat(bs_rgh[..., None], 4, axis=-1))

    stone_trim = (0.74, 0.69, 0.61)
    stone_dark = (0.56, 0.50, 0.44)
    sash_cream = (0.82, 0.80, 0.74)

    stories = 3
    bays = 4
    story_edges = [0, 341, 682, 1024]
    bay_w = 256

    for s_idx in range(stories):
        sy0, sy1 = story_edges[s_idx], story_edges[s_idx + 1]
        sh = sy1 - sy0
        # Top cornice / stone belt course per story
        fc.fill_rect(0, sy0, 1024, sy0 + 20, color=stone_trim, height=0.80, rough=0.78, base_blend=0.22)
        fc.fill_rect(0, sy0 + 20, 1024, sy0 + 28, color=stone_dark, height=0.68, rough=0.82, base_blend=0.25)
        # Bracket corbels along belt course
        for bx in range(8, 1024, 32):
            fc.fill_rect(bx, sy0 + 22, bx + 12, sy0 + 36, color=stone_trim, height=0.78, rough=0.80, base_blend=0.18)

        # Lower masonry stringcourse
        fc.fill_rect(0, sy1 - 12, 1024, sy1, color=stone_dark, height=0.62, rough=0.84, base_blend=0.28)

        for b_idx in range(bays):
            bx0 = b_idx * bay_w
            cx = bx0 + bay_w // 2
            wx0, wx1 = cx - 68, cx + 68
            wy0, wy1 = sy0 + 78, sy1 - 54

            # Projecting brownstone/limestone pedimented lintel + keystone
            fc.fill_rect(wx0 - 16, wy0 - 30, wx1 + 16, wy0 - 20, color=stone_trim, height=0.86, rough=0.78, base_blend=0.18)
            fc.fill_rect(wx0 - 10, wy0 - 20, wx1 + 10, wy0 - 2, color=stone_trim, height=0.74, rough=0.80, base_blend=0.22)
            # Central carved keystone
            fc.fill_rect(cx - 14, wy0 - 34, cx + 14, wy0 - 1, color=(0.79, 0.74, 0.66), height=0.90, rough=0.76, base_blend=0.15)

            # Deep masonry window reveal
            fc.fill_rect(wx0 - 4, wy0 - 2, wx1 + 4, wy1 + 4, color=(0.24, 0.20, 0.17), height=0.22, rough=0.86, ao=0.65)

            # Outer wooden sash frame
            fc.fill_rect(wx0, wy0, wx1, wy1, color=sash_cream, height=0.34, rough=0.52, norm_mask=0.15)

            # Recessed reflective glass
            fc.paint_glass_pane(wx0 + 10, wy0 + 10, wx1 - 10, wy1 - 10, rng, tint=(0.11, 0.16, 0.22), rough=0.12)

            # Double-hung sash meeting rail + delicate 2x2 muntins
            mid_y = (wy0 + wy1) // 2
            fc.fill_rect(wx0 + 6, mid_y - 5, wx1 - 6, mid_y + 5, color=sash_cream, height=0.36, rough=0.50, norm_mask=0.1)
            fc.fill_rect(cx - 3, wy0 + 8, cx + 3, wy1 - 8, color=sash_cream, height=0.32, rough=0.52, norm_mask=0.1)
            # Quarter transom muntins
            fc.fill_rect(wx0 + 8, (wy0 + mid_y) // 2 - 2, wx1 - 8, (wy0 + mid_y) // 2 + 2, color=sash_cream, height=0.30, rough=0.52, norm_mask=0.1)
            fc.fill_rect(wx0 + 8, (mid_y + wy1) // 2 - 2, wx1 - 8, (mid_y + wy1) // 2 + 2, color=sash_cream, height=0.30, rough=0.52, norm_mask=0.1)

            # Projecting carved limestone window sill + twin under-sill corbels
            fc.fill_rect(wx0 - 14, wy1, wx1 + 14, wy1 + 18, color=stone_trim, height=0.88, rough=0.78, base_blend=0.18)
            fc.fill_rect(wx0 - 8, wy1 + 18, wx0 + 8, wy1 + 30, color=stone_dark, height=0.74, rough=0.82, base_blend=0.22)
            fc.fill_rect(wx1 - 8, wy1 + 18, wx1 + 8, wy1 + 30, color=stone_dark, height=0.74, rough=0.82, base_blend=0.22)

    alb, nrm, rgh = fc.finalize(normal_strength=6.0, base_normal_strength=0.65)
    save_png_raw(textures_out / "brownstone_facade_albedo.png", alb)
    save_png_raw(textures_out / "brownstone_facade_normal.png", nrm)
    save_png_raw(textures_out / "brownstone_facade_roughness.png", rgh)
    stats["brownstone_facade"] = {"size": "1024x1024", "mean_srgb_luma": round(float(alb.mean()), 3)}

    # -----------------------------------------------------------------------
    # FACADE 2: Northern SoHo Cast-Iron Historic District (3 stories x 4 arched bays)
    # -----------------------------------------------------------------------
    rng = random.Random(402)
    ci_base = calibrate_albedo(iron_alb[..., :3], (0.69, 0.68, 0.64), contrast=0.85, sat_scale=0.35)
    ci_rgh = np.clip(0.68 + (iron_rgh[..., 0] - 0.5) * 0.24, 0.58, 0.84)
    fc2 = FacadeCanvas(1024, ci_base, iron_nrm, np.repeat(ci_rgh[..., None], 4, axis=-1))

    iron_hi = (0.76, 0.75, 0.71)
    iron_mid = (0.63, 0.62, 0.58)
    iron_dark = (0.44, 0.45, 0.44)
    fire_escape_col = (0.16, 0.18, 0.19)
    yy_all, xx_all = np.mgrid[0:1024, 0:1024]

    for s_idx in range(stories):
        sy0, sy1 = story_edges[s_idx], story_edges[s_idx + 1]
        # Prominent projecting cast-iron entablature & dentil cornice
        fc2.fill_rect(0, sy0, 1024, sy0 + 18, color=iron_hi, height=0.90, rough=0.62, base_blend=0.16)
        fc2.fill_rect(0, sy0 + 18, 1024, sy0 + 34, color=iron_mid, height=0.72, rough=0.70, base_blend=0.22)
        # Crisp dentil modillion row
        for dx in range(4, 1024, 20):
            fc2.fill_rect(dx, sy0 + 19, dx + 10, sy0 + 31, color=iron_hi, height=0.85, rough=0.64, base_blend=0.15)
        # Recessed frieze band
        fc2.fill_rect(0, sy0 + 34, 1024, sy0 + 50, color=iron_dark, height=0.56, rough=0.74, base_blend=0.22)
        # Story base rail
        fc2.fill_rect(0, sy1 - 16, 1024, sy1, color=iron_hi, height=0.78, rough=0.66, base_blend=0.18)

        for b_idx in range(bays):
            bx0 = b_idx * bay_w
            cx = bx0 + bay_w // 2
            # Twin fluted Corinthian cast-iron pilasters at bay boundaries
            for px in (bx0, bx0 + bay_w - 30):
                fc2.fill_rect(px, sy0 + 50, px + 30, sy1 - 16, color=iron_hi, height=0.80, rough=0.64, base_blend=0.16)
                # 3 vertical flutes per pilaster
                for fl in (5, 13, 21):
                    fc2.fill_rect(px + fl, sy0 + 78, px + fl + 4, sy1 - 36, color=iron_dark, height=0.62, rough=0.72, base_blend=0.20)
                # Sculpted Corinthian capital & plinth base
                fc2.fill_rect(px - 3, sy0 + 50, px + 33, sy0 + 74, color=(0.80, 0.79, 0.74), height=0.88, rough=0.62, base_blend=0.12)
                fc2.fill_rect(px - 2, sy1 - 36, px + 32, sy1 - 16, color=iron_mid, height=0.84, rough=0.68, base_blend=0.18)

            # Tall arched SoHo loft window opening
            wx0, wx1 = bx0 + 38, bx0 + bay_w - 38
            wy0, wy1 = sy0 + 62, sy1 - 22
            rad = (wx1 - wx0) * 0.5
            acy = wy0 + rad

            # Molded archivolt ring around semicircular arch top
            dist_c = np.sqrt((xx_all - cx) ** 2 + (yy_all - acy) ** 2)
            ring_m = (yy_all <= acy) & (dist_c >= rad - 2) & (dist_c <= rad + 13)
            fc2.fill_mask(ring_m, color=iron_hi, height=0.84, rough=0.62, base_blend=0.15)
            # Crown keystone above arch
            fc2.fill_rect(cx - 10, wy0 - 12, cx + 10, wy0 + 10, color=(0.82, 0.80, 0.75), height=0.92, rough=0.60, base_blend=0.12)

            # Recessed dark arch frame + reflective loft studio glass
            in_arch_frame = ((yy_all >= acy) & (yy_all <= wy1) & (xx_all >= wx0 - 4) & (xx_all <= wx1 + 4)) | (
                (yy_all < acy) & (dist_c <= rad + 2)
            )
            fc2.fill_mask(in_arch_frame, color=(0.24, 0.26, 0.28), height=0.26, rough=0.58, norm_mask=0.15)

            local_glass = fc2.paint_glass_pane(
                wx0 + 5, wy0 + 5, wx1 - 5, wy1 - 5, rng, tint=(0.13, 0.18, 0.24), arch_top=True, rough=0.11
            )
            # Crisp thin cast-iron loft muntin grid (3 columns x 4 rows) inside glass
            sub_y0, sub_x0 = wy0 + 5, wx0 + 5
            gw, gh = (wx1 - 5) - sub_x0, (wy1 - 5) - sub_y0
            muntin_mask = np.zeros_like(local_glass)
            for frac_x in (0.33, 0.67):
                mx = int(gw * frac_x)
                muntin_mask[:, max(0, mx - 2):min(gw, mx + 3)] = True
            for frac_y in (0.36, 0.60, 0.80):
                my = int(gh * frac_y)
                muntin_mask[max(0, my - 2):min(gh, my + 3), :] = True
            muntin_mask &= local_glass
            fc2.albedo[sub_y0:wy1 - 5, sub_x0:wx1 - 5][muntin_mask] = np.array([0.36, 0.37, 0.37], dtype=np.float32)
            fc2.height[sub_y0:wy1 - 5, sub_x0:wx1 - 5][muntin_mask] = 0.32
            fc2.roughness[sub_y0:wy1 - 5, sub_x0:wx1 - 5][muntin_mask] = 0.50

        # Iconic subtle wrought-iron SoHo fire-escape balcony across bays 1 & 2
        fex0, fex1 = 256 + 18, 768 - 18
        fey_bot = sy1 - 14
        fey_top = sy1 - 76
        # Balcony floor girder
        fc2.fill_rect(fex0, fey_bot - 9, fex1, fey_bot, color=fire_escape_col, height=0.96, rough=0.52, norm_mask=0.05)
        # Top handrail
        fc2.fill_rect(fex0, fey_top, fex1, fey_top + 5, color=fire_escape_col, height=0.95, rough=0.52, norm_mask=0.05)
        # Vertical picket balusters
        for px in range(fex0, fex1 + 1, 18):
            fc2.fill_rect(px, fey_top, px + 3, fey_bot, color=fire_escape_col, height=0.93, rough=0.54, norm_mask=0.05)
        # Diagonal fire-escape iron stair flight connecting stories
        x_start = fex0 + 40 if (s_idx % 2 == 0) else fex1 - 40
        x_end = fex1 - 80 if (s_idx % 2 == 0) else fex0 + 80
        for t_i in range(180):
            t = t_i / 179.0
            lx = int(x_start + (x_end - x_start) * t)
            ly = int(sy0 + (fey_bot - 10 - sy0) * t)
            fc2.fill_rect(lx - 3, ly - 3, lx + 4, ly + 4, color=fire_escape_col, height=0.96, rough=0.52, norm_mask=0.05)
            if t_i % 14 == 0:
                fc2.fill_rect(lx - 14, ly - 2, lx + 14, ly + 2, color=fire_escape_col, height=0.94, rough=0.54, norm_mask=0.05)

    alb2, nrm2, rgh2 = fc2.finalize(normal_strength=6.5, base_normal_strength=0.45)
    save_png_raw(textures_out / "soho_cast_iron_facade_albedo.png", alb2)
    save_png_raw(textures_out / "soho_cast_iron_facade_normal.png", nrm2)
    save_png_raw(textures_out / "soho_cast_iron_facade_roughness.png", rgh2)
    stats["soho_cast_iron_facade"] = {"size": "1024x1024", "mean_srgb_luma": round(float(alb2.mean()), 3)}

    # -----------------------------------------------------------------------
    # FACADE 3: NYU / Washington Square Monumental Limestone Civic (3 stories x 4 bays)
    # -----------------------------------------------------------------------
    rng = random.Random(403)
    ls_mix = sand_alb[..., :3] * 0.62 + marb_alb[..., :3] * 0.38
    ls_base = calibrate_albedo(ls_mix, (0.72, 0.69, 0.62), contrast=1.05, sat_scale=0.78)
    ls_rgh = np.clip(0.78 + (sand_rgh[..., 0] - 0.5) * 0.18, 0.72, 0.90)
    fc3 = FacadeCanvas(1024, ls_base, sand_nrm, np.repeat(ls_rgh[..., None], 4, axis=-1))

    lime_hi = (0.79, 0.76, 0.69)
    lime_mid = (0.67, 0.64, 0.57)
    lime_groove = (0.52, 0.49, 0.43)
    bronze_mul = (0.24, 0.22, 0.19)

    for s_idx in range(stories):
        sy0, sy1 = story_edges[s_idx], story_edges[s_idx + 1]
        # Rusticated horizontal ashlar joint grooves across piers
        for gy in range(sy0 + 48, sy1 - 20, 44):
            fc3.fill_rect(0, gy, 1024, gy + 4, color=lime_groove, height=0.38, rough=0.86, base_blend=0.25)

        # Monumental carved cornice & stringcourse
        fc3.fill_rect(0, sy0, 1024, sy0 + 22, color=lime_hi, height=0.88, rough=0.74, base_blend=0.20)
        fc3.fill_rect(0, sy0 + 22, 1024, sy0 + 34, color=lime_mid, height=0.72, rough=0.80, base_blend=0.22)
        for dx in range(6, 1024, 24):
            fc3.fill_rect(dx, sy0 + 22, dx + 12, sy0 + 32, color=lime_hi, height=0.82, rough=0.76, base_blend=0.18)

        for b_idx in range(bays):
            bx0 = b_idx * bay_w
            cx = bx0 + bay_w // 2
            wx0, wx1 = cx - 72, cx + 72
            wy0, wy1 = sy0 + 66, sy1 - 72

            # Carved limestone pilasters flanking bay
            fc3.fill_rect(bx0 + 4, sy0 + 36, bx0 + 42, sy1 - 6, color=lime_hi, height=0.70, rough=0.78, base_blend=0.35)
            fc3.fill_rect(bx0 + bay_w - 42, sy0 + 36, bx0 + bay_w - 4, sy1 - 6, color=lime_hi, height=0.70, rough=0.78, base_blend=0.35)

            # Recessed classical spandrel tablet under each window
            fc3.fill_rect(wx0 + 2, wy1 + 16, wx1 - 2, sy1 - 12, color=lime_mid, height=0.40, rough=0.82, base_blend=0.25)
            fc3.fill_rect(wx0 + 12, wy1 + 24, wx1 - 12, sy1 - 20, color=lime_hi, height=0.62, rough=0.78, base_blend=0.25)

            # Deep stone jamb & civic arched/rectangular window
            use_arch = (s_idx == 0)
            fc3.fill_rect(wx0 - 10, wy0 - 12, wx1 + 10, wy0, color=lime_hi, height=0.82, rough=0.76, base_blend=0.20)
            fc3.fill_rect(wx0 - 4, wy0, wx1 + 4, wy1 + 4, color=(0.30, 0.28, 0.25), height=0.20, rough=0.84, ao=0.65)
            fc3.fill_rect(wx0, wy0, wx1, wy1, color=bronze_mul, height=0.32, rough=0.44, norm_mask=0.1)

            local_g = fc3.paint_glass_pane(
                wx0 + 7, wy0 + 7, wx1 - 7, wy1 - 7, rng, tint=(0.14, 0.18, 0.23), arch_top=use_arch, rough=0.13
            )
            # Bronze civic mullion grid
            sub_y0, sub_x0 = wy0 + 7, wx0 + 7
            gw, gh = (wx1 - 7) - sub_x0, (wy1 - 7) - sub_y0
            mm = np.zeros_like(local_g)
            for fx in (0.33, 0.67):
                mx = int(gw * fx)
                mm[:, max(0, mx - 2):min(gw, mx + 3)] = True
            for fy in (0.34, 0.67):
                my = int(gh * fy)
                mm[max(0, my - 3):min(gh, my + 3), :] = True
            mm &= local_g
            fc3.albedo[sub_y0:wy1 - 7, sub_x0:wx1 - 7][mm] = np.array(bronze_mul, dtype=np.float32)
            fc3.height[sub_y0:wy1 - 7, sub_x0:wx1 - 7][mm] = 0.34
            fc3.roughness[sub_y0:wy1 - 7, sub_x0:wx1 - 7][mm] = 0.44

            # Projecting stone sill
            fc3.fill_rect(wx0 - 12, wy1, wx1 + 12, wy1 + 14, color=lime_hi, height=0.86, rough=0.76, base_blend=0.18)

    alb3, nrm3, rgh3 = fc3.finalize(normal_strength=5.8, base_normal_strength=0.58)
    save_png_raw(textures_out / "limestone_civic_facade_albedo.png", alb3)
    save_png_raw(textures_out / "limestone_civic_facade_normal.png", nrm3)
    save_png_raw(textures_out / "limestone_civic_facade_roughness.png", rgh3)
    stats["limestone_civic_facade"] = {"size": "1024x1024", "mean_srgb_luma": round(float(alb3.mean()), 3)}

    # -----------------------------------------------------------------------
    # FACADE 4: Modern Manhattan Midrise Curtain-Wall & Precast Spandrel (4 stories x 4 bays)
    # -----------------------------------------------------------------------
    rng = random.Random(404)
    mod_base = calibrate_albedo(conc_alb[..., :3], (0.64, 0.63, 0.60), contrast=0.78, sat_scale=0.50)
    mod_rgh = np.clip(0.76 + (conc_rgh[..., 0] - 0.5) * 0.14, 0.72, 0.88)
    fc4 = FacadeCanvas(1024, mod_base, conc_nrm, np.repeat(mod_rgh[..., None], 4, axis=-1))

    mullion_col = (0.21, 0.23, 0.26)
    spandrel_col = (0.58, 0.57, 0.55)
    spandrel_dark = (0.34, 0.37, 0.41)

    for s_idx in range(4):
        sy0 = s_idx * 256
        sy1 = sy0 + 256
        # Horizontal precast architectural spandrel band with clean shadow reveal
        fc4.fill_rect(0, sy0, 1024, sy0 + 54, color=spandrel_col, height=0.78, rough=0.78, base_blend=0.35)
        fc4.fill_rect(0, sy0 + 54, 1024, sy0 + 62, color=mullion_col, height=0.62, rough=0.36, norm_mask=0.1)
        # Expansion seams in precast concrete
        for sx in range(0, 1024, 256):
            fc4.fill_rect(sx, sy0, sx + 4, sy0 + 54, color=(0.36, 0.36, 0.35), height=0.44, rough=0.84)
        # Bottom dark aluminum sill transom
        fc4.fill_rect(0, sy1 - 10, 1024, sy1, color=mullion_col, height=0.66, rough=0.35, norm_mask=0.1)

        for b_idx in range(4):
            bx0 = b_idx * 256
            # Vertical precast pier column + anodized aluminum side mullions
            fc4.fill_rect(bx0, sy0, bx0 + 28, sy1, color=spandrel_col, height=0.80, rough=0.78, base_blend=0.35)
            fc4.fill_rect(bx0 + 28, sy0 + 54, bx0 + 38, sy1, color=mullion_col, height=0.64, rough=0.34, norm_mask=0.05)
            fc4.fill_rect(bx0 + 246, sy0 + 54, bx0 + 256, sy1, color=mullion_col, height=0.64, rough=0.34, norm_mask=0.05)

            # Deep recessed tinted curtain-wall glass (split into 2 sleek modern panes + dark lower spandrel glass)
            gx0, gx1 = bx0 + 38, bx0 + 246
            gy0, gy1 = sy0 + 62, sy1 - 10
            mid_x = (gx0 + gx1) // 2
            fc4.paint_glass_pane(gx0, gy0, mid_x - 3, gy1, rng, tint=(0.14, 0.21, 0.28), rough=0.10)
            fc4.paint_glass_pane(mid_x + 3, gy0, gx1, gy1, rng, tint=(0.13, 0.20, 0.27), rough=0.10)
            # Crisp central aluminum vertical mullion & upper transom
            fc4.fill_rect(mid_x - 3, gy0, mid_x + 3, gy1, color=mullion_col, height=0.60, rough=0.34, norm_mask=0.05)
            fc4.fill_rect(gx0, gy0 + 44, gx1, gy0 + 50, color=mullion_col, height=0.58, rough=0.34, norm_mask=0.05)
            # Subtle interior dark spandrel strip behind glass bottom
            fc4.fill_rect(gx0, gy1 - 24, gx1, gy1, color=spandrel_dark, height=0.10, rough=0.14, base_blend=0.45, norm_mask=0.0)

    alb4, nrm4, rgh4 = fc4.finalize(normal_strength=5.0, base_normal_strength=0.40)
    save_png_raw(textures_out / "modern_midrise_facade_albedo.png", alb4)
    save_png_raw(textures_out / "modern_midrise_facade_normal.png", nrm4)
    save_png_raw(textures_out / "modern_midrise_facade_roughness.png", rgh4)
    stats["modern_midrise_facade"] = {"size": "1024x1024", "mean_srgb_luma": round(float(alb4.mean()), 3)}

    print(f"[textures] Completed 10 PBR sets (30 PNGs) in {textures_out}")
    return stats


def build_leaf_cluster_textures(cache_dir: Path) -> Tuple[Path, Path]:
    """Generate crisp 512x512 RGBA alpha-cutout London Plane / Elm branchlet with ~46 crisp small leaves."""
    out_alb = cache_dir / "_leaf_cluster_rgba.png"
    out_nrm = cache_dir / "_leaf_cluster_normal.png"
    s = 512
    yy, xx = np.mgrid[0:s, 0:s]
    u = (xx / float(s)) * 2.0 - 1.0  # -1..1
    v = 1.0 - (yy / float(s)) * 2.0  # +1 top, -1 bottom

    rgba = np.zeros((s, s, 4), dtype=np.float32)
    height = np.zeros((s, s), dtype=np.float32)

    # Central delicate forked woody branchlet twigs
    stem_x = 0.03 * np.sin(v * 4.0)
    stem_w = 0.015 * np.clip(1.0 - (v + 1.0) * 0.45, 0.25, 1.0)
    stem_mask = (np.abs(u - stem_x) < stem_w) & (v > -0.88) & (v < 0.72)
    # Two diagonal side sub-twigs
    twig_l = (np.abs((u + 0.02) + (v + 0.25) * 0.75) < 0.010) & (v > -0.35) & (v < 0.35) & (u < 0.02) & (u > -0.58)
    twig_r = (np.abs((u - 0.02) - (v + 0.20) * 0.75) < 0.010) & (v > -0.30) & (v < 0.38) & (u > -0.02) & (u < 0.58)
    all_twig = stem_mask | twig_l | twig_r
    rgba[all_twig] = [0.30, 0.24, 0.17, 1.0]
    height[all_twig] = 0.32

    # Paint 46 delicate, finely-serrated overlapping leaves in varied sunlit olive/sage/emerald tones!
    rng = random.Random(108)
    leaves = []
    # Layered organic cluster distribution inside soft circular/oval sprig envelope (keeps crisp airy edges!)
    for ring_r, count, l_sz, w_sz, shade_base in (
        (0.00,  3, 0.19, 0.125, 1.12),
        (0.24, 11, 0.18, 0.120, 1.06),
        (0.46, 16, 0.17, 0.112, 0.98),
        (0.66, 16, 0.15, 0.100, 0.90),
    ):
        for i in range(count):
            a = (i / float(max(count, 1))) * math.tau + rng.uniform(-0.28, 0.28)
            r = ring_r * rng.uniform(0.82, 1.12)
            cx = r * math.cos(a) * 1.04
            cy = r * math.sin(a) * 0.98 + 0.02
            # Point leaves naturally outward from twig center with organic variation
            leaf_ang = math.atan2(cx, cy) + rng.uniform(-0.55, 0.55)
            ln = l_sz * rng.uniform(0.85, 1.20)
            wd = w_sz * rng.uniform(0.85, 1.18)
            sh = shade_base * rng.uniform(0.84, 1.14)
            leaves.append((cx, cy, leaf_ang, ln, wd, sh))

    # Draw outer/darker leaves first, inner sunlit leaves on top for real 3D foliage depth!
    leaves.sort(key=lambda item: item[5])

    for cx, cy, ang, ln, wd, shade in leaves:
        ca, sa = math.cos(ang), math.sin(ang)
        du = u - cx
        dv = v - cy
        lx = (du * ca - dv * sa) / wd
        ly = (du * sa + dv * ca) / ln

        t = (ly + 1.0) * 0.5
        valid_y = (t >= 0.0) & (t <= 1.0)
        base_env = np.sin(np.clip(t, 0.0, 1.0) * math.pi) ** 0.70
        lobe = 1.0 + 0.18 * np.sin(np.clip(t, 0.0, 1.0) * math.pi * 3.0) + 0.07 * np.sin(t * 26.0)
        half_w = base_env * lobe
        inside = valid_y & (np.abs(lx) <= half_w)

        midrib = np.exp(-((lx * 8.5) ** 2))
        veins = np.exp(-((np.sin((ly * 4.2 - np.abs(lx) * 3.0) * math.pi)) ** 2) * 12.0) * 0.30
        tip_sun = 0.86 + 0.26 * np.clip(t, 0.0, 1.0)
        hue_j = rng.uniform(-0.045, 0.045)

        col_r = (0.34 + hue_j) * shade * tip_sun + midrib * 0.08
        col_g = (0.48 + hue_j * 0.4) * shade * tip_sun + midrib * 0.10 - veins * 0.04
        col_b = (0.21 - hue_j * 0.25) * shade * tip_sun + midrib * 0.03

        rgba[..., 0] = np.where(inside, np.clip(col_r, 0.07, 0.86), rgba[..., 0])
        rgba[..., 1] = np.where(inside, np.clip(col_g, 0.12, 0.88), rgba[..., 1])
        rgba[..., 2] = np.where(inside, np.clip(col_b, 0.05, 0.60), rgba[..., 2])
        rgba[..., 3] = np.where(inside, 1.0, rgba[..., 3])

        leaf_h = 0.50 + 0.28 * (1.0 - np.minimum(1.0, np.abs(lx) / np.maximum(half_w, 0.05))) + midrib * 0.12
        height = np.where(inside, leaf_h, height)

    nrm = height_to_normal_gl(box_blur_periodic(height, radius=1), strength=3.2)
    save_png_raw(out_alb, rgba, has_alpha=True)
    save_png_raw(out_nrm, nrm, has_alpha=False)
    return out_alb, out_nrm


def build_taxi_textures(cache_dir: Path) -> Tuple[Path, Path]:
    """Generate crisp NYC Yellow Cab checkered side-decal texture & glowing TAXI roof medallion texture."""
    out_side = cache_dir / "_taxi_side_livery.png"
    out_sign = cache_dir / "_taxi_roof_sign.png"

    # 1. Side door livery (512x256): rich taxi yellow + crisp B/W NYC checkerboard stripe + medallion emblem
    w, h = 512, 256
    img = np.zeros((h, w, 3), dtype=np.float32)
    img[..., 0] = 0.93
    img[..., 1] = 0.68
    img[..., 2] = 0.07

    # Crisp 2-row black & white NYC checkered stripe along mid-belt
    y_stripe0, y_stripe1 = 112, 144
    cell = 16
    for y in range(y_stripe0, y_stripe1):
        for x in range(w):
            is_black = (((y - y_stripe0) // cell) + (x // cell)) % 2 == 0
            if is_black:
                img[y, x] = (0.09, 0.09, 0.10)
            else:
                img[y, x] = (0.94, 0.93, 0.90)
    # Thin dark pin-stripes framing the checkerboard
    img[y_stripe0 - 3:y_stripe0, :] = (0.10, 0.10, 0.11)
    img[y_stripe1:y_stripe1 + 3, :] = (0.10, 0.10, 0.11)

    # Dark medallion badge rectangle above stripe in center ("NYC TAXI" stylized bars)
    img[66:100, 176:336] = (0.11, 0.11, 0.12)
    img[70:96, 180:332] = (0.95, 0.72, 0.10)
    # Stylized bold T-A-X-I pixel glyph blocks inside badge
    _draw_block_taxi_letters(img, x0=196, y0=74, scale=3, color=(0.08, 0.08, 0.09))
    save_png_raw(out_side, img, has_alpha=False)

    # 2. Glowing amber roof TAXI sign (256x128)
    sw, sh = 256, 128
    sign = np.zeros((sh, sw, 3), dtype=np.float32)
    sign[..., 0] = 1.00
    sign[..., 1] = 0.78
    sign[..., 2] = 0.22
    # Dark outer bezel border
    sign[:12, :] = (0.12, 0.12, 0.13)
    sign[-12:, :] = (0.12, 0.12, 0.13)
    sign[:, :12] = (0.12, 0.12, 0.13)
    sign[:, -12:] = (0.12, 0.12, 0.13)
    _draw_block_taxi_letters(sign, x0=36, y0=32, scale=10, color=(0.08, 0.08, 0.09))
    save_png_raw(out_sign, sign, has_alpha=False)
    return out_side, out_sign


def _draw_block_taxi_letters(img: np.ndarray, x0: int, y0: int, scale: int, color: Tuple[float, float, float]) -> None:
    """Draw bold crisp pixel-font 'TAXI' into an RGB numpy array."""
    glyphs = {
        "T": ["11111", "00100", "00100", "00100", "00100", "00100"],
        "A": ["01110", "10001", "10001", "11111", "10001", "10001"],
        "X": ["10001", "01010", "00100", "00100", "01010", "10001"],
        "I": ["111",   "010",   "010",   "010",   "010",   "111"],
    }
    cx = x0
    col = np.array(color, dtype=np.float32)
    for ch in "TAXI":
        rows = glyphs[ch]
        for r_i, row in enumerate(rows):
            for c_i, bit in enumerate(row):
                if bit == "1":
                    ya = y0 + r_i * scale
                    xa = cx + c_i * scale
                    img[ya:ya + scale, xa:xa + scale] = col
        cx += (len(rows[0]) + 1) * scale


def build_pedestrian_textures(cache_dir: Path) -> Dict[str, Path]:
    """Prepare calibrated neutral wool coat (maskable for Godot palette!) & charcoal denim."""
    out: Dict[str, Path] = {}

    # 1. Neutral maskable woven wool coat from CC0 'caban' (desaturated & lifted to ~#DFDCD6)
    wool_alb = load_png_raw(cache_dir / "pedestrian_wool" / "pedestrian_wool_albedo.png", 512)
    wool_nrm = load_png_raw(cache_dir / "pedestrian_wool" / "pedestrian_wool_normal.png", 512)
    wool_rgh = load_png_raw(cache_dir / "pedestrian_wool" / "pedestrian_wool_roughness.png", 512)
    lum = 0.299 * wool_alb[..., 0] + 0.587 * wool_alb[..., 1] + 0.114 * wool_alb[..., 2]
    lum_m = float(lum.mean())
    neutral = np.clip(0.84 + (lum - lum_m) * 0.55, 0.65, 0.96)
    coat_rgb = np.stack([neutral * 1.00, neutral * 0.99, neutral * 0.96], axis=-1)
    coat_rgh = np.clip(0.78 + (wool_rgh[..., 0] - 0.5) * 0.16, 0.72, 0.92)

    p_coat_a = cache_dir / "_ped_coat_albedo.png"
    p_coat_n = cache_dir / "_ped_coat_normal.png"
    p_coat_r = cache_dir / "_ped_coat_roughness.png"
    save_png_raw(p_coat_a, coat_rgb)
    save_png_raw(p_coat_n, wool_nrm[..., :3])
    save_png_raw(p_coat_r, coat_rgh)
    out.update({"coat_albedo": p_coat_a, "coat_normal": p_coat_n, "coat_roughness": p_coat_r})

    # 2. Dark Manhattan indigo-charcoal denim trousers from CC0 'denim_fabric_03'
    den_alb = load_png_raw(cache_dir / "pedestrian_denim" / "pedestrian_denim_albedo.png", 512)
    den_nrm = load_png_raw(cache_dir / "pedestrian_denim" / "pedestrian_denim_normal.png", 512)
    den_rgh = load_png_raw(cache_dir / "pedestrian_denim" / "pedestrian_denim_roughness.png", 512)
    den_cal = calibrate_albedo(den_alb[..., :3], (0.21, 0.24, 0.30), contrast=1.1, sat_scale=0.82)
    p_den_a = cache_dir / "_ped_denim_albedo.png"
    p_den_n = cache_dir / "_ped_denim_normal.png"
    p_den_r = cache_dir / "_ped_denim_roughness.png"
    save_png_raw(p_den_a, den_cal)
    save_png_raw(p_den_n, den_nrm[..., :3])
    save_png_raw(p_den_r, np.clip(0.76 + (den_rgh[..., 0] - 0.5) * 0.16, 0.72, 0.90))
    out.update({"denim_albedo": p_den_a, "denim_normal": p_den_n, "denim_roughness": p_den_r})

    # 3. Calibrated London Plane bark (512x512 for crisp compact .glb size)
    bark_a = load_png_raw(cache_dir / "tree_bark_platanus" / "tree_bark_platanus_albedo.png", 512)
    bark_n = load_png_raw(cache_dir / "tree_bark_platanus" / "tree_bark_platanus_normal.png", 512)
    bark_r = load_png_raw(cache_dir / "tree_bark_platanus" / "tree_bark_platanus_roughness.png", 512)
    bark_cal = calibrate_albedo(bark_a[..., :3], (0.37, 0.32, 0.26), contrast=1.25, sat_scale=0.92)
    p_bark_a = cache_dir / "_bark_albedo.png"
    p_bark_n = cache_dir / "_bark_normal.png"
    p_bark_r = cache_dir / "_bark_roughness.png"
    save_png_raw(p_bark_a, bark_cal)
    save_png_raw(p_bark_n, bark_n[..., :3])
    save_png_raw(p_bark_r, np.clip(0.84 + (bark_r[..., 0] - 0.5) * 0.14, 0.78, 0.96))
    out.update({"bark_albedo": p_bark_a, "bark_normal": p_bark_n, "bark_roughness": p_bark_r})

    # 4. Calibrated cedar-green NYC Parks bench wood slats (512x512)
    wood_a = load_png_raw(cache_dir / "bench_wood_planks" / "bench_wood_planks_albedo.png", 512)
    wood_n = load_png_raw(cache_dir / "bench_wood_planks" / "bench_wood_planks_normal.png", 512)
    wood_r = load_png_raw(cache_dir / "bench_wood_planks" / "bench_wood_planks_roughness.png", 512)
    wood_cal = calibrate_albedo(wood_a[..., :3], (0.44, 0.31, 0.21), contrast=1.18, sat_scale=1.05)
    p_wood_a = cache_dir / "_bench_wood_albedo.png"
    p_wood_n = cache_dir / "_bench_wood_normal.png"
    p_wood_r = cache_dir / "_bench_wood_roughness.png"
    save_png_raw(p_wood_a, wood_cal)
    save_png_raw(p_wood_n, wood_n[..., :3])
    save_png_raw(p_wood_r, np.clip(0.66 + (wood_r[..., 0] - 0.5) * 0.22, 0.56, 0.86))
    out.update({"wood_albedo": p_wood_a, "wood_normal": p_wood_n, "wood_roughness": p_wood_r})

    # 5. Calibrated dark gunmetal / sand-cast NYC Parks iron (512x512, smooth cast micro-grain - NO diamond treadplate!)
    iron_r = load_png_raw(cache_dir / "base_metal_plate" / "base_metal_plate_roughness.png", 512)
    cast_grain = make_value_noise_2d(512, 512, 64, seed=91) * 0.6 + make_value_noise_2d(512, 512, 128, seed=92) * 0.4
    iron_cal = np.stack([
        0.145 + (cast_grain - 0.5) * 0.045,
        0.165 + (cast_grain - 0.5) * 0.045,
        0.158 + (cast_grain - 0.5) * 0.045,
    ], axis=-1)
    iron_nrm_smooth = height_to_normal_gl(cast_grain, strength=1.4)
    p_iron_a = cache_dir / "_iron_albedo.png"
    p_iron_n = cache_dir / "_iron_normal.png"
    p_iron_r = cache_dir / "_iron_roughness.png"
    save_png_raw(p_iron_a, iron_cal)
    save_png_raw(p_iron_n, iron_nrm_smooth)
    save_png_raw(p_iron_r, np.clip(0.40 + (iron_r[..., 0] - 0.5) * 0.18 + (cast_grain - 0.5) * 0.12, 0.30, 0.58))
    out.update({"iron_albedo": p_iron_a, "iron_normal": p_iron_n, "iron_roughness": p_iron_r})

    # 6. Downscaled 512x512 marble & granite for compact self-contained landmark GLBs
    for src_slot, key in [("limestone_marble", "marble"), ("plaza_granite", "granite")]:
        src_dir = DEFAULT_TEXTURES_OUT
        for kind in ("albedo", "normal", "roughness"):
            arr = load_png_raw(src_dir / f"{src_slot}_{kind}.png", 512)
            dst = cache_dir / f"_{key}_{kind}_512.png"
            save_png_raw(dst, arr[..., :3] if kind != "roughness" else arr[..., 0])
            out[f"{key}_{kind}"] = dst

    return out


# ---------------------------------------------------------------------------
# Blender Scene, Material, BMesh & GLTF Export Helpers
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
    roughness: float = 0.65,
    albedo_path: Optional[Path] = None,
    normal_path: Optional[Path] = None,
    roughness_path: Optional[Path] = None,
    normal_strength: float = 0.85,
    emission_color: Optional[Tuple[float, float, float]] = None,
    emission_strength: float = 0.0,
    alpha_clip: bool = False,
    double_sided: bool = False,
    use_vertex_color_multiply: bool = False,
    alpha_value: float = 1.0,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.use_backface_culling = not double_sided

    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if alpha_value < 0.999:
        bsdf.inputs["Alpha"].default_value = alpha_value
        mat.blend_method = "BLEND"

    if albedo_path is not None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = _load_packed_image(albedo_path, is_color=True)
        tex.location = (-520, 260)
        if use_vertex_color_multiply:
            vc = nt.nodes.new("ShaderNodeVertexColor")
            vc.layer_name = "Col"
            vc.location = (-520, 480)
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 1.0
            mix.location = (-240, 320)
            nt.links.new(tex.outputs["Color"], mix.inputs["A"])
            nt.links.new(vc.outputs["Color"], mix.inputs["B"])
            nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
        else:
            nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        if alpha_clip:
            # Blender 5.2 glTF exporter emits alphaMode="MASK" + alphaCutoff when Alpha passes via Math GREATER_THAN
            gt = nt.nodes.new("ShaderNodeMath")
            gt.operation = "GREATER_THAN"
            gt.inputs[1].default_value = 0.45
            gt.location = (-240, 120)
            nt.links.new(tex.outputs["Alpha"], gt.inputs[0])
            nt.links.new(gt.outputs["Value"], bsdf.inputs["Alpha"])
            mat.blend_method = "CLIP"
            mat.alpha_threshold = 0.45

    if roughness_path is not None:
        rtex = nt.nodes.new("ShaderNodeTexImage")
        rtex.image = _load_packed_image(roughness_path, is_color=False)
        rtex.location = (-520, -20)
        nt.links.new(rtex.outputs["Color"], bsdf.inputs["Roughness"])

    if normal_path is not None:
        ntex = nt.nodes.new("ShaderNodeTexImage")
        ntex.image = _load_packed_image(normal_path, is_color=False)
        ntex.location = (-520, -300)
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value = normal_strength
        nmap.location = (-240, -300)
        nt.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    if emission_color is not None and emission_strength > 0.0:
        if albedo_path is not None and emission_color == (-1.0, -1.0, -1.0):
            # Link albedo texture directly to emission (e.g. glowing TAXI sign!)
            for n in nt.nodes:
                if n.type == "TEX_IMAGE":
                    nt.links.new(n.outputs["Color"], bsdf.inputs["Emission Color"])
                    break
        else:
            bsdf.inputs["Emission Color"].default_value = (*emission_color, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength

    return mat


def bm_add_box(bm: bmesh.types.BMesh, center: Tuple[float, float, float], size: Tuple[float, float, float], mat_idx: int = 0, bevel: float = 0.0) -> List[bmesh.types.BMVert]:
    """Create a box with optional edge bevel and material index."""
    cx, cy, cz = center
    sx, sy, sz = size
    mat = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = ret["verts"]
    vset = set(verts)
    faces = [f for f in bm.faces if all(v in vset for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    if bevel > 0.0:
        edges = list({e for f in faces for e in f.edges})
        res = bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=2, affect="EDGES", clamp_overlap=True)
        for f in res.get("faces", []):
            f.material_index = mat_idx
    return verts


def bm_add_lathe(
    bm: bmesh.types.BMesh,
    profile_rz: Sequence[Tuple[float, float]],
    segments: int = 24,
    center_xy: Tuple[float, float] = (0.0, 0.0),
    mat_idx: int = 0,
    smooth: bool = True,
    cap_bottom: bool = True,
    cap_top: bool = True,
    flute_count: int = 0,
    flute_depth: float = 0.0,
) -> None:
    """Create a manifold lathe/revolved mesh from (radius, z) profile rings."""
    cx, cy = center_xy
    rings: List[List[bmesh.types.BMVert]] = []
    for r, z in profile_rz:
        ring = []
        for i in range(segments):
            ang = (i / float(segments)) * math.tau
            rr = r
            if flute_count > 0 and flute_depth > 0.0 and r > 0.01:
                rr = r - flute_depth * (0.5 + 0.5 * math.cos(ang * flute_count))
            v = bm.verts.new((cx + rr * math.cos(ang), cy + rr * math.sin(ang), z))
            ring.append(v)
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
            f.smooth = False
        except ValueError:
            pass
    if cap_top and profile_rz[-1][0] > 1e-4:
        try:
            f = bm.faces.new(rings[-1])
            f.material_index = mat_idx
            f.smooth = False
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
    uv_scale: float = 1.0,
) -> None:
    """Sweep a circular cross-section cleanly along a 3D polyline with parallel-transport frames."""
    n = len(points)
    if n < 2:
        return
    rings: List[List[bmesh.types.BMVert]] = []
    uv_layer = bm.loops.layers.uv.verify()

    tang = (points[1] - points[0]).normalized()
    ref = Vector((0, 0, 1)) if abs(tang.z) < 0.9 else Vector((1, 0, 0))
    norm = tang.cross(ref).normalized()
    binorm = tang.cross(norm).normalized()

    cum_len = [0.0]
    for i in range(1, n):
        cum_len.append(cum_len[-1] + (points[i] - points[i - 1]).length)

    for idx, (pt, rad) in enumerate(zip(points, radii)):
        if idx > 0:
            new_t = (points[min(idx + 1, n - 1)] - points[max(idx - 1, 0)]).normalized()
            if new_t.length_squared > 1e-8:
                rot = tang.rotation_difference(new_t)
                norm = (rot @ norm).normalized()
                binorm = new_t.cross(norm).normalized()
                tang = new_t
        ring = []
        for s in range(segments):
            ang = (s / float(segments)) * math.tau
            offset = (norm * math.cos(ang) + binorm * math.sin(ang)) * rad
            ring.append(bm.verts.new(pt + offset))
        rings.append(ring)

    for k in range(n - 1):
        r0, r1 = rings[k], rings[k + 1]
        v0 = cum_len[k] * uv_scale
        v1 = cum_len[k + 1] * uv_scale
        for s in range(segments):
            s2 = (s + 1) % segments
            u0 = s / float(segments)
            u1 = (s + 1) / float(segments)
            try:
                f = bm.faces.new((r0[s], r0[s2], r1[s2], r1[s]))
                f.material_index = mat_idx
                f.smooth = smooth
                uvs = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
                for loop, uv in zip(f.loops, uvs):
                    loop[uv_layer].uv = uv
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


def apply_box_uv(bm: bmesh.types.BMesh, meters_per_tile: float = 2.5, skip_existing_nonzero: bool = False) -> None:
    """Clean triplanar / box UV projection in real-world meters."""
    uv_layer = bm.loops.layers.uv.verify()
    inv = 1.0 / max(meters_per_tile, 0.05)
    for f in bm.faces:
        if skip_existing_nonzero:
            has_uv = any(loop[uv_layer].uv.length_squared > 1e-6 for loop in f.loops)
            if has_uv:
                continue
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                loop[uv_layer].uv = (co.x * inv, co.y * inv)
            elif ax >= ay:
                loop[uv_layer].uv = (co.y * inv, co.z * inv)
            else:
                loop[uv_layer].uv = (co.x * inv, co.z * inv)


def finalize_bmesh_object(
    name: str,
    bm: bmesh.types.BMesh,
    materials: Sequence[bpy.types.Material],
    uv_tile_m: float = 2.0,
    skip_existing_uv: bool = False,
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


def export_glb(objs: Sequence[bpy.types.Object], out_path: Path, animated: bool = False) -> Dict:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

    tris = count_tris(objs)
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
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=True,
        export_def_bones=False,
        export_skins=animated,
        export_all_influences=False,
        export_influence_nb=4,
        export_animations=animated,
        export_animation_mode="NLA_TRACKS" if animated else "ACTIONS",
        export_nla_strips=animated,
        export_reset_pose_bones=animated,
        export_optimize_animation_size=True,
    )
    size_kb = out_path.stat().st_size / 1024.0
    info = {
        "file": out_path.name,
        "tris": tris,
        "size_kb": round(size_kb, 1),
        "dims_m_xyz_gltf": [
            round(bmax.x - bmin.x, 3),
            round(bmax.z - bmin.z, 3),
            round(bmax.y - bmin.y, 3),
        ],
        "min_y_gltf": round(bmin.z, 4),
    }
    print(f"  [glb] {out_path.name:34s} tris={tris:5d} dims(W,H,D)={info['dims_m_xyz_gltf']} minY={info['min_y_gltf']} ({size_kb:.1f} KB)")
    return info


# ---------------------------------------------------------------------------
# EEVEE Multi-Panel Contact Sheet Renderer (Blender 5.2)
# ---------------------------------------------------------------------------

def render_contact_sheet(
    panels: Sequence[Tuple[str, Sequence[bpy.types.Object], Vector, Optional[Callable[[], None]]]],
    out_png: Path,
    cols: int,
    rows: int,
    tile_w: int = 440,
    tile_h: int = 440,
    bg_color: Tuple[float, float, float] = (0.18, 0.21, 0.25),
) -> None:
    """Render a multi-panel EEVEE studio contact sheet for visual verification."""
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = tile_w
    scene.render.resolution_y = tile_h
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"

    world = bpy.data.worlds.new("PreviewWorld")
    world.use_nodes = True
    scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (*bg_color, 1.0)
        bg.inputs["Strength"].default_value = 0.85

    lights = []
    for lname, energy, col, rot_deg in (
        ("KeySun", 3.6, (1.0, 0.96, 0.90), (48, 0, 36)),
        ("FillSun", 1.3, (0.82, 0.90, 1.0), (58, 0, -64)),
        ("RimSun", 1.8, (1.0, 0.95, 0.88), (44, 0, 165)),
    ):
        ld = bpy.data.lights.new(lname, type="SUN")
        ld.energy = energy
        ld.color = col
        lo = bpy.data.objects.new(lname, ld)
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        scene.collection.objects.link(lo)
        lights.append(lo)

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 45.0
    cam_data.clip_start = 0.05
    cam_data.clip_end = 500.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    # Subtle neutral studio pedestal disk
    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=1.0, depth=0.02, location=(0, 0, -0.011))
    ground = bpy.context.active_object
    gmat = make_pbr_mat("StudioFloor", base_color=(0.28, 0.30, 0.33), roughness=0.88)
    ground.data.materials.append(gmat)

    all_scene_meshes = [o for o in scene.objects if o.type == "MESH" and o != ground]
    grid = np.zeros((rows * tile_h, cols * tile_w, 4), dtype=np.float32)
    grid[..., :3] = bg_color
    grid[..., 3] = 1.0
    tmp_tile = out_png.parent / f"._{out_png.stem}_tile.png"
    out_png.parent.mkdir(parents=True, exist_ok=True)

    for idx, (_label, objs, view_dir, pre_hook) in enumerate(panels):
        if idx >= cols * rows:
            break
        # Hide everything except active panel objects + ground
        active_set = set(objs)
        for m in all_scene_meshes:
            m.hide_render = m not in active_set
        if pre_hook is not None:
            pre_hook()
            bpy.context.view_layer.update()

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

        ground.scale = (radius * 2.2, radius * 2.2, 1.0)
        ground.location = (center.x, center.y, bmin.z - 0.012)

        vdir = view_dir.normalized()
        dist = radius * 3.05
        cam_obj.location = center + vdir * dist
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
    print(f"  [preview] Saved {out_png}")


# ---------------------------------------------------------------------------
# PART 2A: Hero NYC Landmarks (Washington Square Arch & Fountain)
# ---------------------------------------------------------------------------

def build_washington_square_arch(tex: Dict[str, Path]) -> Tuple[bpy.types.Object, Dict]:
    """Stanford White 1892 Washington Square Arch: ~19m W x 23.5m H, 9m x 14m open vaulted center!"""
    marble = make_pbr_mat(
        "ArchMarble",
        albedo_path=tex["marble_albedo"],
        normal_path=tex["marble_normal"],
        roughness_path=tex["marble_roughness"],
        normal_strength=0.75,
    )
    granite = make_pbr_mat(
        "ArchGranitePlinth",
        albedo_path=tex["granite_albedo"],
        normal_path=tex["granite_normal"],
        roughness_path=tex["granite_roughness"],
        normal_strength=0.80,
    )
    marble_recess = make_pbr_mat(
        "ArchRecessMarble",
        base_color=(0.56, 0.52, 0.46),
        roughness=0.78,
        normal_path=tex["marble_normal"],
        normal_strength=0.65,
    )
    bronze_trim = make_pbr_mat("ArchBronzePlaque", base_color=(0.30, 0.28, 0.24), metallic=0.55, roughness=0.48)

    bm = bmesh.new()
    # Indices: 0=marble, 1=granite, 2=marble_recess, 3=bronze_trim

    half_span = 4.50     # 9.0m clear walk-under opening!
    pier_w = 4.80        # pier outer edge at +-9.30m (total width ~19.0m with plinths/cornice)
    pier_outer = half_span + pier_w  # 9.30m
    depth = 5.80         # Y: -2.90..+2.90
    hd = depth * 0.5
    spring_z = 9.50      # arch springs at 9.5m, crown soffit at 14.0m!
    entab_z0 = 15.80
    entab_z1 = 18.80
    attic_top = 23.50

    # 1. Twin Stepped Granite Pedestals + Marble Piers (West & East)
    for sign in (-1.0, 1.0):
        px = sign * (half_span + pier_w * 0.5)
        # Stepped granite base plinths
        bm_add_box(bm, (px, 0.0, 0.40), (pier_w + 0.65, depth + 0.65, 0.80), mat_idx=1, bevel=0.04)
        bm_add_box(bm, (px, 0.0, 1.12), (pier_w + 0.35, depth + 0.35, 0.64), mat_idx=1)
        # Main marble pier shaft up to springline
        bm_add_box(bm, (px, 0.0, 5.47), (pier_w, depth, spring_z - 1.44), mat_idx=0)
        # Sculpted recessed panels on outer East/West pier faces
        bm_add_box(bm, (sign * (pier_outer + 0.03), 0.0, 5.40), (0.14, 3.20, 5.60), mat_idx=2)
        # Projecting impost capital molding at springline (z=9.10..9.65)
        bm_add_box(bm, (px, 0.0, 9.24), (pier_w + 0.32, depth + 0.32, 0.28), mat_idx=0)
        bm_add_box(bm, (px, 0.0, 9.54), (pier_w + 0.52, depth + 0.52, 0.32), mat_idx=0, bevel=0.03)

        # Twin fluted classical pilasters on BOTH North (-Y) and South (+Y) faces (8 pilasters total!)
        for face_s in (-1.0, 1.0):
            fy = face_s * (hd + 0.22)
            # Decorative recessed pier panel between pilasters
            bm_add_box(bm, (px, face_s * (hd + 0.02), 5.40), (2.20, 0.12, 5.20), mat_idx=2)
            # Molded sculpture pedestal plinth in front of pier (iconic George Washington statue plinths!)
            bm_add_box(bm, (px, face_s * (hd + 0.58), 2.15), (1.75, 0.95, 2.90), mat_idx=0)
            bm_add_box(bm, (px, face_s * (hd + 0.58), 3.72), (1.92, 1.08, 0.26), mat_idx=0)
            # Classical carved relief stele & draped bust monument above plinth (clean architectural relief)
            bm_add_box(bm, (px, face_s * (hd + 0.44), 5.55), (1.28, 0.56, 3.40), mat_idx=0)
            bm_add_box(bm, (px, face_s * (hd + 0.68), 5.55), (0.84, 0.20, 2.65), mat_idx=2)
            bm_add_box(bm, (px, face_s * (hd + 0.44), 7.42), (1.46, 0.68, 0.34), mat_idx=0)

            for pil_off in (-1.70, 1.70):
                pil_x = px + pil_off
                # Attic pilaster base
                bm_add_box(bm, (pil_x, fy, 1.70), (0.86, 0.56, 0.52), mat_idx=0)
                # Pilaster shaft rising up to architrave (z=1.96..14.90)
                bm_add_box(bm, (pil_x, fy, 8.43), (0.68, 0.44, 12.94), mat_idx=0)
                # Subtle vertical flute ribs on pilaster face
                for fl_dx in (-0.18, 0.0, 0.18):
                    bm_add_box(bm, (pil_x + fl_dx, face_s * (hd + 0.44), 8.43), (0.07, 0.06, 12.20), mat_idx=2)
                # Carved Corinthian-inspired tiered capital (z=14.90..15.80)
                bm_add_box(bm, (pil_x, fy, 15.14), (0.84, 0.56, 0.48), mat_idx=0)
                bm_add_box(bm, (pil_x, fy, 15.58), (1.02, 0.68, 0.42), mat_idx=0)

    # 2. Genuine Curved Semicircular Barrel-Vault Arch + Spandrel Walls (z=9.50..15.80)
    arch_segs = 24
    inner_front = []
    inner_back = []
    outer_front = []
    outer_back = []
    for i in range(arch_segs + 1):
        ang = math.pi * (1.0 - i / float(arch_segs))  # pi (left) -> 0 (right)
        ix = half_span * math.cos(ang)
        iz = spring_z + half_span * math.sin(ang)
        # Project outer boundary onto the rectangular spandrel frame X in [-pier_outer, pier_outer], Z=entab_z0
        # Map cleanly: lower quarter maps to side pier edges, middle half maps along top entablature
        if i <= 3:
            ox = -pier_outer
            oz = spring_z + (entab_z0 - spring_z) * (i / 3.0)
        elif i >= arch_segs - 3:
            ox = pier_outer
            oz = spring_z + (entab_z0 - spring_z) * ((arch_segs - i) / 3.0)
        else:
            t_top = (i - 3) / float(arch_segs - 6)
            ox = -pier_outer + (2.0 * pier_outer) * t_top
            oz = entab_z0

        inner_front.append(bm.verts.new((ix, -hd, iz)))
        inner_back.append(bm.verts.new((ix,  hd, iz)))
        outer_front.append(bm.verts.new((ox, -hd, oz)))
        outer_back.append(bm.verts.new((ox,  hd, oz)))

    for i in range(arch_segs):
        # Vault soffit underside
        f_sof = bm.faces.new((inner_front[i], inner_back[i], inner_back[i + 1], inner_front[i + 1]))
        f_sof.material_index = 0
        f_sof.smooth = True
        # Front (-Y) & Back (+Y) spandrel walls
        f_fr = bm.faces.new((inner_front[i], inner_front[i + 1], outer_front[i + 1], outer_front[i]))
        f_fr.material_index = 0
        f_bk = bm.faces.new((inner_back[i + 1], inner_back[i], outer_back[i], outer_back[i + 1]))
        f_bk.material_index = 0
        # Outer edge cap
        f_out = bm.faces.new((outer_front[i], outer_front[i + 1], outer_back[i + 1], outer_back[i]))
        f_out.material_index = 0

    # Recessed 3D Coffered Rosettes inside the Barrel Vault Soffit!
    coffer_rows_y = (-1.65, 0.0, 1.65)
    for row_y in coffer_rows_y:
        for ci in range(9):
            ang = math.pi * (0.10 + 0.80 * (ci + 0.5) / 9.0)
            cx = (half_span - 0.04) * math.cos(ang)
            cz = spring_z + (half_span - 0.04) * math.sin(ang)
            # Rotate frame box tangent to barrel vault
            rot = Matrix.Rotation(-(ang - math.pi * 0.5), 4, "Y")
            mat_frame = Matrix.Translation((cx, row_y, cz)) @ rot @ Matrix.Diagonal((0.88, 1.18, 0.16, 1.0))
            ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat_frame)
            vset = set(ret["verts"])
            for f in bm.faces:
                if all(v in vset for v in f.verts):
                    f.material_index = 2
            # Center carved rosette stud inside coffer
            mat_stud = Matrix.Translation((cx, row_y, cz)) @ rot @ Matrix.Diagonal((0.36, 0.36, 0.22, 1.0))
            ret2 = bmesh.ops.create_cube(bm, size=1.0, matrix=mat_stud)
            vset2 = set(ret2["verts"])
            for f in bm.faces:
                if all(v in vset2 for v in f.verts):
                    f.material_index = 0

    # Radial Carved Voussoir Arch Ring & Prominent Keystone on North & South faces
    voussoir_n = 15
    for vi in range(voussoir_n):
        ang = math.pi * (0.04 + 0.92 * vi / float(voussoir_n - 1))
        is_key = (vi == voussoir_n // 2)
        rad_mid = half_span + (0.62 if is_key else 0.44)
        vw = 0.96 if is_key else 0.72
        vh = 1.28 if is_key else 0.86
        vd = 0.46 if is_key else 0.28
        vx = rad_mid * math.cos(ang)
        vz = spring_z + rad_mid * math.sin(ang)
        rot = Matrix.Rotation(-(ang - math.pi * 0.5), 4, "Y")
        for face_s in (-1.0, 1.0):
            m = Matrix.Translation((vx, face_s * (hd + vd * 0.42), vz)) @ rot @ Matrix.Diagonal((vw, vd, vh, 1.0))
            ret = bmesh.ops.create_cube(bm, size=1.0, matrix=m)
            vset = set(ret["verts"])
            for f in bm.faces:
                if all(v in vset for v in f.verts):
                    f.material_index = 0

    # Carved Spandrel Relief Medallions (4 corners)
    for sx in (-4.45, 4.45):
        for face_s in (-1.0, 1.0):
            m = Matrix.Translation((sx, face_s * (hd + 0.14), 14.35)) @ Matrix.Rotation(math.pi * 0.5, 4, "X")
            ret = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=14, radius1=0.68, radius2=0.58, depth=0.22, matrix=m)
            vset = set(ret["verts"])
            for f in bm.faces:
                if all(v in vset for v in f.verts):
                    f.material_index = 0

    # 3. Monumental Classical Entablature (z=15.80..18.80)
    # Architrave
    bm_add_box(bm, (0.0, 0.0, 16.18), (pier_outer * 2.0 + 0.40, depth + 0.50, 0.76), mat_idx=0)
    # Frieze + recessed classical inscription panel
    bm_add_box(bm, (0.0, 0.0, 17.12), (pier_outer * 2.0 + 0.16, depth + 0.24, 1.12), mat_idx=0)
    for face_s in (-1.0, 1.0):
        bm_add_box(bm, (0.0, face_s * (hd + 0.15), 17.12), (14.4, 0.08, 0.62), mat_idx=2)
        bm_add_box(bm, (0.0, face_s * (hd + 0.19), 17.12), (12.0, 0.04, 0.20), mat_idx=3)
    # Repeating 3D Dentil & Modillion Cornice Blocks
    for dx in np.linspace(-pier_outer - 0.15, pier_outer + 0.15, 25):
        for face_s in (-1.0, 1.0):
            bm_add_box(bm, (float(dx), face_s * (hd + 0.44), 17.88), (0.34, 0.42, 0.36), mat_idx=0)
    for dy in np.linspace(-hd, hd, 8):
        for side_s in (-1.0, 1.0):
            bm_add_box(bm, (side_s * (pier_outer + 0.34), float(dy), 17.88), (0.42, 0.34, 0.36), mat_idx=0)
    # Heavy projecting Corona Cornice Slab
    bm_add_box(bm, (0.0, 0.0, 18.42), (pier_outer * 2.0 + 1.55, depth + 1.65, 0.76), mat_idx=0, bevel=0.05)

    # 4. Attic Story & Stepped Parapet (z=18.80..23.50)
    bm_add_box(bm, (0.0, 0.0, 20.55), (pier_outer * 2.0 - 0.25, depth - 0.20, 3.50), mat_idx=0)
    # Recessed attic inscription tablet
    for face_s in (-1.0, 1.0):
        bm_add_box(bm, (0.0, face_s * (hd - 0.04), 20.55), (8.60, 0.16, 2.15), mat_idx=2)
        # 4 attic pilaster piers flanking tablet
        for ax in (-7.20, -4.85, 4.85, 7.20):
            bm_add_box(bm, (ax, face_s * (hd + 0.05), 20.55), (1.05, 0.36, 3.30), mat_idx=0)
    # Attic cornice cap & stepped central parapet crest to exact 23.50m
    bm_add_box(bm, (0.0, 0.0, 22.52), (pier_outer * 2.0 + 0.45, depth + 0.45, 0.52), mat_idx=0)
    bm_add_box(bm, (0.0, 0.0, 23.14), (10.40, depth - 0.80, 0.72), mat_idx=0)

    obj = finalize_bmesh_object("WashingtonSquareArch", bm, [marble, granite, marble_recess, bronze_trim], uv_tile_m=3.6)
    return obj, {"clear_arch_w_m": 9.0, "clear_arch_h_m": 14.0}


def build_washington_square_fountain(tex: Dict[str, Path]) -> bpy.types.Object:
    """Washington Square Park Fountain: 13m outer diameter, 3.2m tall tiered bronze & stone centerpiece."""
    marble = make_pbr_mat(
        "FountainLimestone",
        albedo_path=tex["marble_albedo"],
        normal_path=tex["marble_normal"],
        roughness_path=tex["marble_roughness"],
        normal_strength=0.75,
    )
    granite = make_pbr_mat(
        "FountainGranite",
        albedo_path=tex["granite_albedo"],
        normal_path=tex["granite_normal"],
        roughness_path=tex["granite_roughness"],
        normal_strength=0.80,
    )
    bronze = make_pbr_mat(
        "FountainBronze",
        base_color=(0.30, 0.34, 0.28),
        metallic=0.76,
        roughness=0.38,
        normal_path=tex["iron_normal"],
        normal_strength=0.45,
    )
    water = make_pbr_mat(
        "FountainWater",
        base_color=(0.24, 0.48, 0.52),
        metallic=0.05,
        roughness=0.06,
        normal_path=tex["marble_normal"],
        normal_strength=0.12,
    )

    bm = bmesh.new()
    # 0=marble, 1=granite, 2=bronze, 3=water

    # 1. Stepped outer circular granite promenade step & seating curb (R=6.50m)
    step_profile = [
        (6.50, 0.00),
        (6.50, 0.16),
        (6.14, 0.18),
        (6.14, 0.34),
        (5.84, 0.36),
        (5.84, 0.00),
    ]
    bm_add_lathe(bm, step_profile, segments=40, mat_idx=1, smooth=True, cap_bottom=True, cap_top=False)

    # 2. Carved circular limestone basin wall with molded bullnose coping lip (R=5.82m -> inner R=5.12m)
    basin_profile = [
        (5.82, 0.34),
        (5.78, 0.72),
        (5.92, 0.76),  # overhanging coping lip
        (5.94, 0.84),
        (5.82, 0.90),  # rounded top coping
        (5.26, 0.90),
        (5.12, 0.84),
        (5.12, 0.22),  # inner pool wall
        (1.68, 0.20),  # pool floor
    ]
    bm_add_lathe(bm, basin_profile, segments=40, mat_idx=0, smooth=True, cap_bottom=False, cap_top=False)

    # 16 carved classical exterior buttress blocks around basin perimeter
    for i in range(16):
        ang = (i / 16.0) * math.tau
        bx, by = 5.82 * math.cos(ang), 5.82 * math.sin(ang)
        m = Matrix.Translation((bx, by, 0.56)) @ Matrix.Rotation(ang, 4, "Z") @ Matrix.Diagonal((0.28, 0.52, 0.44, 1.0))
        ret = bmesh.ops.create_cube(bm, size=1.0, matrix=m)
        vset = set(ret["verts"])
        for f in bm.faces:
            if all(v in vset for v in f.verts):
                f.material_index = 0

    # 3. Shimmering recessed water surface disk (z=0.70m)
    water_prof = [(1.45, 0.70), (5.14, 0.70), (5.14, 0.66), (1.45, 0.66)]
    bm_add_lathe(bm, water_prof, segments=36, mat_idx=3, smooth=True, cap_bottom=False, cap_top=False)

    # 4. Central Octagonal Stepped Granite Plinth Island (z=0.0..1.05m)
    plinth_prof = [(1.72, 0.16), (1.72, 0.76), (1.50, 0.82), (1.42, 1.05), (1.15, 1.08)]
    bm_add_lathe(bm, plinth_prof, segments=8, mat_idx=1, smooth=False, cap_bottom=False, cap_top=True)

    # 5. Fluted Marble Pedestal + Wide Lower Splash Bowl (z=1.05..2.02m)
    lower_ped = [
        (0.95, 1.06),
        (0.76, 1.18),
        (0.56, 1.32),
        (0.50, 1.62),
        (0.72, 1.74),
        (1.42, 1.84),
        (1.72, 1.94),  # wide fluted lower bowl outer rim
        (1.66, 2.02),
        (1.48, 2.00),
        (1.30, 1.88),
        (0.54, 1.82),
    ]
    bm_add_lathe(bm, lower_ped, segments=28, mat_idx=0, smooth=True, cap_bottom=False, cap_top=False, flute_count=14, flute_depth=0.025)

    # Water inside lower bowl
    bm_add_lathe(bm, [(0.48, 1.94), (1.50, 1.94), (1.50, 1.90)], segments=24, mat_idx=3, smooth=True, cap_bottom=False, cap_top=False)

    # 6. Ornate Tiered Bronze Upper Urn, Splash Saucer & Jet Nozzle Finial (z=1.82..3.20m)
    upper_bronze = [
        (0.52, 1.84),
        (0.36, 2.04),
        (0.42, 2.26),
        (0.28, 2.48),
        (0.68, 2.64),
        (0.84, 2.74),  # upper splash saucer rim
        (0.78, 2.80),
        (0.58, 2.72),
        (0.24, 2.68),
        (0.18, 2.94),
        (0.10, 3.12),
        (0.04, 3.20),
    ]
    bm_add_lathe(bm, upper_bronze, segments=24, mat_idx=2, smooth=True, cap_bottom=False, cap_top=True)

    obj = finalize_bmesh_object("WashingtonSquareFountain", bm, [marble, granite, bronze, water], uv_tile_m=2.6)
    return obj


# ---------------------------------------------------------------------------
# PART 2B: NYC Hero Street Props & Iconic Yellow Cab
# ---------------------------------------------------------------------------

def build_nyc_dep_hydrant(tex: Dict[str, Path]) -> bpy.types.Object:
    """Iconic NYC DEP Cast-Iron Fire Hydrant (~0.88m tall): gunmetal fluted barrel, brass nozzles, chains, silver/crimson bonnet."""
    iron_body = make_pbr_mat(
        "HydrantCastIron",
        albedo_path=tex["iron_albedo"],
        normal_path=tex["iron_normal"],
        roughness_path=tex["iron_roughness"],
        metallic=0.68,
        normal_strength=0.70,
    )
    cap_red = make_pbr_mat(
        "HydrantCrimsonBonnet",
        base_color=(0.44, 0.07, 0.055),
        metallic=0.18,
        roughness=0.34,
        normal_path=tex["iron_normal"],
        normal_strength=0.30,
    )
    silver_collar = make_pbr_mat("HydrantSilverTrim", base_color=(0.74, 0.76, 0.78), metallic=0.84, roughness=0.28)
    brass_nozzle = make_pbr_mat("HydrantBrassNozzle", base_color=(0.72, 0.56, 0.26), metallic=0.82, roughness=0.34)

    bm = bmesh.new()
    # 0=iron_body, 1=cap_red, 2=silver_collar, 3=brass_nozzle

    # Ground flange + tapered fluted barrel + upper collar
    barrel_prof = [
        (0.205, 0.00),
        (0.205, 0.055),
        (0.175, 0.075),
        (0.152, 0.12),
        (0.140, 0.56),
        (0.165, 0.59),
        (0.168, 0.63),
        (0.146, 0.65),
    ]
    bm_add_lathe(bm, barrel_prof, segments=20, mat_idx=0, smooth=True, cap_bottom=True, cap_top=False, flute_count=10, flute_depth=0.007)

    # 6 flange bolts around base & 6 around upper collar
    for bz, br in ((0.068, 0.182), (0.635, 0.152)):
        for i in range(6):
            ang = (i / 6.0) * math.tau
            m = Matrix.Translation((br * math.cos(ang), br * math.sin(ang), bz))
            ret = bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=0.015, radius2=0.014, depth=0.022, matrix=m)
            vset = set(ret["verts"])
            for f in bm.faces:
                if all(v in vset for v in f.verts):
                    f.material_index = 2

    # Silver collar ring + crimson domed bonnet + pentagon operating nut (z=0.64..0.88m)
    bm_add_lathe(bm, [(0.150, 0.64), (0.156, 0.665), (0.148, 0.685)], segments=20, mat_idx=2, smooth=True, cap_bottom=False, cap_top=False)
    bonnet_prof = [(0.146, 0.685), (0.142, 0.73), (0.118, 0.775), (0.076, 0.805), (0.042, 0.818)]
    bm_add_lathe(bm, bonnet_prof, segments=20, mat_idx=1, smooth=True, cap_bottom=False, cap_top=True)
    # Pentagon operating nut at top
    bm_add_lathe(bm, [(0.036, 0.815), (0.034, 0.875), (0.028, 0.880)], segments=5, mat_idx=3, smooth=False, cap_bottom=False, cap_top=True)

    # Twin side brass hose nozzles (+X / -X) & front pumper steamer nozzle (-Y)
    nozzle_specs = [
        (Vector((0.15, 0.0, 0.48)), Vector((1, 0, 0)), 0.056, 0.085),
        (Vector((-0.15, 0.0, 0.48)), Vector((-1, 0, 0)), 0.056, 0.085),
        (Vector((0.0, -0.15, 0.44)), Vector((0, -1, 0)), 0.074, 0.095),
    ]
    for origin, axis, rad, length in nozzle_specs:
        q = Vector((0, 0, 1)).rotation_difference(axis).to_matrix().to_4x4()
        # Cast-iron collar boss
        m0 = Matrix.Translation(origin) @ q
        ret0 = bmesh.ops.create_cone(bm, cap_ends=True, segments=12, radius1=rad * 1.15, radius2=rad * 1.05, depth=0.05, matrix=m0)
        vset0 = set(ret0["verts"])
        for f in bm.faces:
            if all(v in vset0 for v in f.verts):
                f.material_index = 0
                f.smooth = True
        # Threaded brass cap
        m1 = Matrix.Translation(origin + axis * (length * 0.55)) @ q
        ret1 = bmesh.ops.create_cone(bm, cap_ends=True, segments=12, radius1=rad, radius2=rad * 0.94, depth=0.055, matrix=m1)
        vset1 = set(ret1["verts"])
        for f in bm.faces:
            if all(v in vset1 for v in f.verts):
                f.material_index = 3
                f.smooth = True
        # Pentagon lug nut on nozzle cap
        m2 = Matrix.Translation(origin + axis * (length * 0.92)) @ q
        ret2 = bmesh.ops.create_cone(bm, cap_ends=True, segments=5, radius1=rad * 0.36, radius2=rad * 0.34, depth=0.026, matrix=m2)
        vset2 = set(ret2["verts"])
        for f in bm.faces:
            if all(v in vset2 for v in f.verts):
                f.material_index = 3

        # Draped hanging security chain from nozzle cap up to collar!
        p_cap = origin + axis * (length * 0.80)
        p_col = axis * 0.155 + Vector((0, 0, 0.62))
        chain_pts = []
        for ci in range(7):
            t = ci / 6.0
            p = p_cap.lerp(p_col, t)
            sag = math.sin(t * math.pi) * 0.095
            p.z -= sag
            p += axis * (math.sin(t * math.pi) * 0.025)
            chain_pts.append(p)
        bm_add_tube(bm, chain_pts, [0.007] * len(chain_pts), segments=5, mat_idx=2, smooth=True, cap_ends=True)

    return finalize_bmesh_object("NYCDepHydrant", bm, [iron_body, cap_red, silver_collar, brass_nozzle], uv_tile_m=0.8)


def build_nyc_cast_iron_lamp(tex: Dict[str, Path]) -> bpy.types.Object:
    """Classic NYC Parks / Greenwich Village Fluted Cast-Iron Streetlamp (~4.40m tall)."""
    iron = make_pbr_mat(
        "LampCastIron",
        albedo_path=tex["iron_albedo"],
        normal_path=tex["iron_normal"],
        roughness_path=tex["iron_roughness"],
        metallic=0.72,
        normal_strength=0.65,
    )
    bronze = make_pbr_mat("LampBronzeFinial", base_color=(0.36, 0.31, 0.22), metallic=0.80, roughness=0.34)
    globe = make_pbr_mat(
        "LampFrostedGlobe",
        base_color=(0.98, 0.93, 0.80),
        roughness=0.22,
        emission_color=(1.0, 0.88, 0.62),
        emission_strength=2.2,
    )

    bm = bmesh.new()
    # 0=iron, 1=bronze, 2=globe

    # 1. Octagonal stepped plinth base (z=0.00..0.92m)
    plinth = [
        (0.27, 0.00),
        (0.27, 0.12),
        (0.23, 0.18),
        (0.22, 0.24),
        (0.185, 0.72),
        (0.205, 0.78),
        (0.165, 0.86),
        (0.135, 0.92),
    ]
    bm_add_lathe(bm, plinth, segments=8, mat_idx=0, smooth=False, cap_bottom=True, cap_top=False)

    # 2. Tapered fluted cast-iron shaft + acanthus collar (z=0.92..3.66m)
    shaft = [
        (0.135, 0.92),
        (0.118, 1.04),
        (0.102, 1.80),
        (0.088, 2.70),
        (0.078, 3.32),
        (0.115, 3.42),  # collar torus
        (0.086, 3.48),
        (0.132, 3.58),  # flared acanthus capital
        (0.158, 3.66),
    ]
    bm_add_lathe(bm, shaft, segments=20, mat_idx=0, smooth=True, cap_bottom=False, cap_top=True, flute_count=10, flute_depth=0.008)

    # 3. Luminous teardrop frosted-glass luminaire globe (z=3.66..4.20m)
    globe_prof = [
        (0.125, 3.66),
        (0.185, 3.78),
        (0.225, 3.94),
        (0.215, 4.08),
        (0.165, 4.18),
        (0.120, 4.21),
    ]
    bm_add_lathe(bm, globe_prof, segments=20, mat_idx=2, smooth=True, cap_bottom=False, cap_top=True)

    # 4. 4-ribbed curved iron lantern cradle hugging the frosted globe
    for i in range(4):
        ang = (i / 4.0) * math.tau + math.pi * 0.25
        d = Vector((math.cos(ang), math.sin(ang), 0.0))
        pts = [
            d * 0.145 + Vector((0, 0, 3.62)),
            d * 0.205 + Vector((0, 0, 3.78)),
            d * 0.242 + Vector((0, 0, 3.95)),
            d * 0.228 + Vector((0, 0, 4.10)),
            d * 0.155 + Vector((0, 0, 4.21)),
        ]
        bm_add_tube(bm, pts, [0.014, 0.012, 0.012, 0.012, 0.013], segments=6, mat_idx=0, smooth=True)

    # 5. Turned bronze dome cap & pointed spire finial (z=4.19..4.40m)
    cap_prof = [
        (0.175, 4.19),
        (0.165, 4.23),
        (0.110, 4.28),
        (0.042, 4.31),
        (0.048, 4.34),
        (0.016, 4.37),
        (0.004, 4.40),
    ]
    bm_add_lathe(bm, cap_prof, segments=16, mat_idx=1, smooth=True, cap_bottom=True, cap_top=True)

    return finalize_bmesh_object("NYCCastIronLamp", bm, [iron, bronze, globe], uv_tile_m=1.2)


def build_nyc_park_bench(tex: Dict[str, Path]) -> bpy.types.Object:
    """Authentic 1939 NYC World's Fair Park Bench (~1.90m W x 0.86m H): wrought-iron scrollwork + 9 wooden slats."""
    iron = make_pbr_mat(
        "BenchCastIron",
        albedo_path=tex["iron_albedo"],
        normal_path=tex["iron_normal"],
        roughness_path=tex["iron_roughness"],
        metallic=0.70,
        normal_strength=0.60,
    )
    wood = make_pbr_mat(
        "BenchWoodSlats",
        albedo_path=tex["wood_albedo"],
        normal_path=tex["wood_normal"],
        roughness_path=tex["wood_roughness"],
        normal_strength=0.75,
    )

    bm = bmesh.new()
    # 0=iron, 1=wood

    # Ergonomic 1939 World's Fair slat cross-section curve (Y = forward/back, Z = height)
    # Bench faces -Y (glTF +Z)
    slat_specs = [
        # 5 contoured seat slats (front edge -> rear crease)
        (-0.26, 0.435,  14.0),
        (-0.18, 0.452,   4.0),
        (-0.09, 0.448,  -5.0),
        ( 0.00, 0.432, -10.0),
        ( 0.09, 0.415, -14.0),
        # 4 reclining ergonomic backrest slats
        ( 0.17, 0.525,  72.0),
        ( 0.21, 0.625,  76.0),
        ( 0.24, 0.725,  79.0),
        ( 0.26, 0.825,  82.0),
    ]
    bench_w = 1.90
    for sy, sz, pitch_deg in slat_specs:
        m = (
            Matrix.Translation((0.0, sy, sz))
            @ Matrix.Rotation(math.radians(pitch_deg), 4, "X")
            @ Matrix.Diagonal((bench_w, 0.074, 0.024, 1.0))
        )
        ret = bmesh.ops.create_cube(bm, size=1.0, matrix=m)
        vset = set(ret["verts"])
        faces = [f for f in bm.faces if all(v in vset for v in f.verts)]
        for f in faces:
            f.material_index = 1
        edges = list({e for f in faces for e in f.edges})
        res = bmesh.ops.bevel(bm, geom=edges, offset=0.005, segments=1, affect="EDGES", clamp_overlap=True)
        for f in res.get("faces", []):
            f.material_index = 1

    # 3 Cast-Iron Scrollwork Leg & Armrest Frames (x = -0.78, 0.0, +0.78)
    for fx in (-0.78, 0.0, 0.78):
        is_end = abs(fx) > 0.1
        # Curved seat-to-back iron cradle spine underneath slats
        spine_pts = [
            Vector((fx, -0.26, 0.41)),
            Vector((fx, -0.10, 0.42)),
            Vector((fx,  0.10, 0.39)),
            Vector((fx,  0.16, 0.48)),
            Vector((fx,  0.23, 0.68)),
            Vector((fx,  0.27, 0.85)),
        ]
        bm_add_tube(bm, spine_pts, [0.020] * len(spine_pts), segments=6, mat_idx=0, smooth=True)

        # Swept front leg + curved rear leg meeting ground cleanly at z=0.0
        front_leg = [
            Vector((fx, -0.24, 0.00)),
            Vector((fx, -0.22, 0.20)),
            Vector((fx, -0.18, 0.41)),
        ]
        rear_leg = [
            Vector((fx,  0.28, 0.00)),
            Vector((fx,  0.22, 0.22)),
            Vector((fx,  0.12, 0.40)),
        ]
        bm_add_tube(bm, front_leg, [0.024, 0.021, 0.020], segments=6, mat_idx=0, smooth=True)
        bm_add_tube(bm, rear_leg, [0.024, 0.021, 0.020], segments=6, mat_idx=0, smooth=True)

        # Iconic 1939 World's Fair double-circle scrollwork rings between front & rear legs!
        for cy, cz, cr in ((-0.08, 0.24, 0.11), (0.11, 0.24, 0.10)):
            ring_pts = [
                Vector((fx, cy + cr * math.cos(a), cz + cr * math.sin(a)))
                for a in np.linspace(0, math.tau, 10)
            ]
            bm_add_tube(bm, ring_pts, [0.013] * len(ring_pts), segments=4, mat_idx=0, smooth=True, cap_ends=False)

        # Graceful curved wrought-iron armrest loop on outer ends!
        if is_end:
            arm_pts = [
                Vector((fx, -0.22, 0.42)),
                Vector((fx, -0.25, 0.56)),
                Vector((fx, -0.16, 0.64)),
                Vector((fx,  0.04, 0.63)),
                Vector((fx,  0.19, 0.60)),
            ]
            bm_add_tube(bm, arm_pts, [0.018, 0.018, 0.020, 0.018, 0.017], segments=5, mat_idx=0, smooth=True)

    # Under-seat iron cross-stretcher bar tying all 3 legs rigidly together
    bm_add_tube(bm, [Vector((-0.78, 0.02, 0.26)), Vector((0.78, 0.02, 0.26))], [0.014, 0.014], segments=4, mat_idx=0)

    return finalize_bmesh_object("NYCParkBench", bm, [iron, wood], uv_tile_m=1.2)


def build_nyc_stone_planter(tex: Dict[str, Path]) -> bpy.types.Object:
    """Carved limestone street planter (1.80m W x 1.12m H) with dark soil + multi-frond leafy shrubs & blossoms (ZERO spheres!)."""
    stone = make_pbr_mat(
        "PlanterLimestone",
        albedo_path=tex["marble_albedo"],
        normal_path=tex["marble_normal"],
        roughness_path=tex["marble_roughness"],
        normal_strength=0.80,
    )
    soil = make_pbr_mat("PlanterSoil", base_color=(0.18, 0.14, 0.11), roughness=0.96, normal_path=tex["granite_normal"], normal_strength=0.85)
    leaf_dark = make_pbr_mat("ShrubLeafDark", base_color=(0.18, 0.30, 0.14), roughness=0.72, double_sided=True)
    leaf_mid = make_pbr_mat("ShrubLeafMid", base_color=(0.28, 0.43, 0.19), roughness=0.68, double_sided=True)
    leaf_sun = make_pbr_mat("ShrubLeafSun", base_color=(0.40, 0.53, 0.24), roughness=0.64, double_sided=True)
    blossom = make_pbr_mat("ShrubBlossom", base_color=(0.90, 0.72, 0.28), roughness=0.55, double_sided=True)

    bm = bmesh.new()
    # 0=stone, 1=soil, 2=leaf_dark, 3=leaf_mid, 4=leaf_sun, 5=blossom

    # Carved stepped stone planter basin (z=0.0..0.64m)
    bm_add_box(bm, (0.0, 0.0, 0.06), (1.76, 1.12, 0.12), mat_idx=0, bevel=0.02)
    bm_add_box(bm, (0.0, 0.0, 0.34), (1.64, 1.00, 0.46), mat_idx=0, bevel=0.025)
    # Recessed decorative side panels
    for sy in (-0.50, 0.50):
        bm_add_box(bm, (-0.42, sy, 0.34), (0.58, 0.05, 0.28), mat_idx=0, bevel=0.012)
        bm_add_box(bm, ( 0.42, sy, 0.34), (0.58, 0.05, 0.28), mat_idx=0, bevel=0.012)
    # Projecting beveled coping rim (4 walls forming open top basin!)
    bm_add_box(bm, (0.0, -0.50, 0.60), (1.82, 0.16, 0.10), mat_idx=0, bevel=0.02)
    bm_add_box(bm, (0.0,  0.50, 0.60), (1.82, 0.16, 0.10), mat_idx=0, bevel=0.02)
    bm_add_box(bm, (-0.83, 0.0, 0.60), (0.16, 0.88, 0.10), mat_idx=0, bevel=0.02)
    bm_add_box(bm, ( 0.83, 0.0, 0.60), (0.16, 0.88, 0.10), mat_idx=0, bevel=0.02)

    # Dark soil bed mound inside planter
    bm_add_box(bm, (0.0, 0.0, 0.55), (1.50, 0.84, 0.08), mat_idx=1, bevel=0.03)

    # Layered lush multi-frond sculptural leafy shrubs filling basin + anchored blossoms (ZERO spheres, ZERO floating!)
    rng = random.Random(512)
    rosette_centers = [
        (-0.54, -0.14, 0.56, 0.56),
        (-0.22, -0.12, 0.56, 0.58),
        ( 0.18, -0.10, 0.56, 0.60),
        ( 0.54, -0.12, 0.56, 0.56),
        (-0.46,  0.16, 0.56, 0.54),
        ( 0.00,  0.16, 0.56, 0.62),
        ( 0.46,  0.15, 0.56, 0.55),
    ]

    def add_curved_frond(origin: Vector, yaw: float, pitch: float, length: float, width: float, mat_idx: int) -> Vector:
        """Create a sculpted arched 3-quad tapered botanical leaf frond and return its tip world pos."""
        d_xy = Vector((math.cos(yaw), math.sin(yaw), 0.0))
        side = Vector((-math.sin(yaw), math.cos(yaw), 0.0))
        ts = (0.0, 0.38, 0.74, 1.0)
        ws = (0.24, 1.0, 0.64, 0.0)
        pts_l, pts_r = [], []
        tip_co = origin.copy()
        for t, wf in zip(ts, ws):
            horiz = length * t * math.cos(pitch)
            vert = length * (t * math.sin(pitch) - 0.34 * t * t)
            spine = origin + d_xy * horiz + Vector((0, 0, vert))
            if wf < 0.01:
                tip_co = spine
                tip = bm.verts.new(spine)
                pts_l.append(tip)
                pts_r.append(tip)
            else:
                v_cup = Vector((0, 0, 0.018 * wf))
                pts_l.append(bm.verts.new(spine - side * (width * 0.5 * wf) + v_cup))
                pts_r.append(bm.verts.new(spine + side * (width * 0.5 * wf) + v_cup))
        for k in range(2):
            f = bm.faces.new((pts_l[k], pts_r[k], pts_r[k + 1], pts_l[k + 1]))
            f.material_index = mat_idx
            f.smooth = True
        f_tip = bm.faces.new((pts_l[2], pts_r[2], pts_l[3]))
        f_tip.material_index = mat_idx
        f_tip.smooth = True
        return tip_co

    for rcx, rcy, rcz, scale in rosette_centers:
        # Outer spilling dark leaves, mid-tier olive leaves, upright sunlit inner foliage!
        blossom_anchors: List[Vector] = []
        for layer_idx, (n_fronds, pitch_deg, l_mul, w_mul, m_idx) in enumerate((
            (7, 30.0, 0.92, 0.32, 2),
            (6, 54.0, 0.96, 0.28, 3),
            (5, 76.0, 0.88, 0.24, 4),
        )):
            for fi in range(n_fronds):
                yaw = (fi / float(n_fronds)) * math.tau + layer_idx * 0.55 + rng.uniform(-0.22, 0.22)
                pitch = math.radians(pitch_deg + rng.uniform(-7.0, 7.0))
                org = Vector((rcx + rng.uniform(-0.07, 0.07), rcy + rng.uniform(-0.07, 0.07), rcz))
                tip = add_curved_frond(org, yaw, pitch, scale * l_mul * rng.uniform(0.88, 1.12), scale * w_mul, m_idx)
                if layer_idx == 2 and fi % 2 == 0:
                    blossom_anchors.append(org.lerp(tip, 0.82))

        # Anchor warm marigold blossom florets DIRECTLY onto foliage stalks (zero floating!)
        for bpos in blossom_anchors[:2]:
            for pi in range(5):
                add_curved_frond(bpos, pi * (math.tau / 5.0) + rng.uniform(-0.15, 0.15), math.radians(28.0), 0.085, 0.055, 5)

    return finalize_bmesh_object("NYCStonePlanter", bm, [stone, soil, leaf_dark, leaf_mid, leaf_sun, blossom], uv_tile_m=1.4)


def build_nyc_bronze_bell_pylon(tex: Dict[str, Path]) -> bpy.types.Object:
    """Carved stone & wrought-iron resonance frame cradling a sculpted patinated bronze bell (~2.60m tall)."""
    stone = make_pbr_mat(
        "PylonLimestone",
        albedo_path=tex["marble_albedo"],
        normal_path=tex["marble_normal"],
        roughness_path=tex["marble_roughness"],
        normal_strength=0.75,
    )
    iron = make_pbr_mat(
        "PylonWroughtIron",
        albedo_path=tex["iron_albedo"],
        normal_path=tex["iron_normal"],
        roughness_path=tex["iron_roughness"],
        metallic=0.74,
        normal_strength=0.60,
    )
    bronze = make_pbr_mat(
        "PylonAntiqueBronze",
        base_color=(0.48, 0.42, 0.26),
        metallic=0.84,
        roughness=0.34,
        normal_path=tex["iron_normal"],
        normal_strength=0.38,
    )
    verdigris = make_pbr_mat("PylonVerdigrisAccent", base_color=(0.30, 0.48, 0.42), metallic=0.45, roughness=0.58)

    bm = bmesh.new()
    # 0=stone, 1=iron, 2=bronze, 3=verdigris

    # 1. Stepped carved limestone base plinth (z=0.0..0.60m)
    bm_add_box(bm, (0.0, 0.0, 0.10), (1.30, 0.78, 0.20), mat_idx=0)
    bm_add_box(bm, (0.0, 0.0, 0.36), (1.12, 0.62, 0.34), mat_idx=0)
    bm_add_box(bm, (0.0, 0.0, 0.56), (1.18, 0.68, 0.09), mat_idx=0, bevel=0.015)
    # Recessed bronze plaque on front of plinth
    bm_add_box(bm, (0.0, -0.32, 0.36), (0.62, 0.04, 0.20), mat_idx=2)

    # 2. Twin tapered stone-and-iron resonance uprights + arched iron yoke crossbeam (z=0.60..2.60m)
    for sx in (-0.46, 0.46):
        bm_add_box(bm, (sx, 0.0, 1.44), (0.14, 0.16, 1.68), mat_idx=1)
        # Decorative cast-iron scroll knee brackets
        br_pts = [
            Vector((sx, 0.0, 0.62)),
            Vector((sx * 0.72, 0.0, 0.76)),
            Vector((sx * 0.86, 0.0, 0.96)),
            Vector((sx, 0.0, 1.05)),
        ]
        bm_add_tube(bm, br_pts, [0.022] * len(br_pts), segments=5, mat_idx=1, smooth=True)
        # Column cap spheres/finials
        bm_add_lathe(bm, [(0.09, 2.26), (0.10, 2.31), (0.07, 2.36)], segments=10, center_xy=(sx, 0.0), mat_idx=1, smooth=True)

    # Arched top iron resonance arch & crossbeam axle
    arch_pts = [
        Vector((-0.46 * math.cos(a), 0.0, 2.18 + 0.28 * math.sin(a)))
        for a in np.linspace(0, math.pi, 11)
    ]
    bm_add_tube(bm, arch_pts, [0.045] * len(arch_pts), segments=6, mat_idx=1, smooth=True)
    # Horizontal axle bar supporting bell yoke
    bm_add_tube(bm, [Vector((-0.48, 0.0, 2.14)), Vector((0.48, 0.0, 2.14))], [0.032, 0.032], segments=6, mat_idx=1, smooth=True)
    # Crown crest finial reaching exact z=2.60m
    bm_add_lathe(bm, [(0.065, 2.44), (0.045, 2.50), (0.055, 2.54), (0.015, 2.58), (0.004, 2.60)], segments=10, mat_idx=2, smooth=True)

    # 3. Sculpted Flared Antique Patinated Bronze Bell (z=1.30..2.14m)
    # Iron headstock yoke cradle
    bm_add_box(bm, (0.0, 0.0, 2.12), (0.34, 0.14, 0.12), mat_idx=1)
    # Authentic lathe-turned bell profile (crown -> shoulder -> waist -> flared sound bow -> thickened lip -> hollow interior)
    bell_prof = [
        (0.08, 2.08),
        (0.14, 2.02),
        (0.18, 1.92),
        (0.19, 1.76),
        (0.24, 1.56),
        (0.32, 1.38),
        (0.35, 1.32),  # flared sound bow rim
        (0.32, 1.29),
        (0.27, 1.32),  # inner hollow skirt
        (0.18, 1.64),
        (0.10, 1.94),
    ]
    bm_add_lathe(bm, bell_prof, segments=20, mat_idx=2, smooth=True, cap_bottom=False, cap_top=True)
    # Subtle verdigris decorative ring bands on bell shoulder & sound bow
    for bz, br in ((1.93, 0.184), (1.42, 0.305)):
        bm_add_lathe(bm, [(br, bz - 0.015), (br + 0.012, bz), (br, bz + 0.015)], segments=20, mat_idx=3, smooth=True, cap_bottom=False, cap_top=False)

    # Hanging bronze clapper & strike ball peeking below bell rim!
    bm_add_tube(bm, [Vector((0.0, 0.0, 1.94)), Vector((0.0, 0.0, 1.22))], [0.016, 0.018], segments=5, mat_idx=1)
    bm_add_lathe(bm, [(0.02, 1.18), (0.062, 1.22), (0.068, 1.27), (0.050, 1.32), (0.02, 1.34)], segments=10, mat_idx=2, smooth=True)

    return finalize_bmesh_object("NYCBronzeBellPylon", bm, [stone, iron, bronze, verdigris], uv_tile_m=1.2)


def build_nyc_yellow_cab(tex: Dict[str, Path], side_tex: Path, sign_tex: Path) -> bpy.types.Object:
    """Iconic Stylized NYC Yellow Cab (~4.60m L x 1.88m W x 1.58m H, facing -Y Blender -> +Z glTF)."""
    paint_yellow = make_pbr_mat("CabYellowPaint", base_color=(0.94, 0.63, 0.02), metallic=0.14, roughness=0.22)
    livery_side = make_pbr_mat("CabCheckerLivery", albedo_path=side_tex, metallic=0.12, roughness=0.24)
    glass = make_pbr_mat("CabTintedGlass", base_color=(0.08, 0.12, 0.17), metallic=0.28, roughness=0.07)
    trim_dark = make_pbr_mat("CabDarkTrim", base_color=(0.11, 0.12, 0.13), metallic=0.15, roughness=0.58)
    chrome = make_pbr_mat("CabChrome", base_color=(0.84, 0.86, 0.88), metallic=0.90, roughness=0.18)
    tire_rubber = make_pbr_mat("CabTireRubber", base_color=(0.11, 0.11, 0.12), metallic=0.0, roughness=0.84)
    headlight = make_pbr_mat("CabHeadlight", base_color=(0.98, 0.96, 0.88), roughness=0.12, emission_color=(1.0, 0.96, 0.84), emission_strength=2.5)
    taillight = make_pbr_mat("CabTaillight", base_color=(0.82, 0.10, 0.08), roughness=0.16, emission_color=(0.95, 0.12, 0.08), emission_strength=1.9)
    taxi_sign = make_pbr_mat("CabRoofSign", albedo_path=sign_tex, roughness=0.20, emission_color=(-1.0, -1.0, -1.0), emission_strength=2.4)

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    # 0=paint_yellow, 1=livery_side, 2=glass, 3=trim_dark, 4=chrome, 5=tire_rubber, 6=headlight, 7=taillight, 8=taxi_sign

    # 1. Sleek Multi-Station Curved Sedan/Crossover Body Loft (exact 4.60m L x 1.88m W!)
    # (y, hw_bot, hw_belt, hw_top, z_bot, z_belt, z_top)
    slices = [
        (-2.26, 0.76, 0.78, 0.68, 0.24, 0.56, 0.63),  # front nose tip
        (-2.02, 0.87, 0.91, 0.82, 0.22, 0.76, 0.82),  # curved front fender/hood
        (-1.38, 0.90, 0.94, 0.86, 0.22, 0.84, 0.88),  # front wheel arch
        (-0.96, 0.90, 0.93, 0.86, 0.22, 0.88, 0.90),  # cowl / windshield base
        (-0.34, 0.90, 0.92, 0.72, 0.22, 0.90, 1.40),  # A-pillar / front roof arch
        ( 0.22, 0.90, 0.92, 0.72, 0.22, 0.91, 1.43),  # gently crowned roof apex
        ( 0.78, 0.90, 0.92, 0.72, 0.22, 0.92, 1.40),  # rear roof arch
        ( 1.44, 0.90, 0.93, 0.84, 0.24, 0.94, 0.97),  # trunk deck front
        ( 2.04, 0.86, 0.89, 0.78, 0.26, 0.86, 0.91),  # curved trunk lip
        ( 2.26, 0.75, 0.78, 0.68, 0.28, 0.62, 0.68),  # rear bumper tip
    ]

    rings = []
    for y, hwb, hwm, hwt, zb, zm, zt in slices:
        ring = [
            bm.verts.new((-hwb, y, zb)),
            bm.verts.new((-hwm, y, zm)),
            bm.verts.new((-hwt, y, zt)),
            bm.verts.new(( hwt, y, zt)),
            bm.verts.new(( hwm, y, zm)),
            bm.verts.new(( hwb, y, zb)),
        ]
        rings.append(ring)

    for k in range(len(slices) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for s in range(6):
            s2 = (s + 1) % 6
            f = bm.faces.new((r0[s], r1[s], r1[s2], r0[s2]))
            f.smooth = True
            is_left_door = (s == 0) and (2 <= k <= 6)
            is_right_door = (s == 4) and (2 <= k <= 6)
            is_windshield = (s == 2) and (k == 3)
            is_rear_glass = (s == 2) and (k == 6)
            is_side_glass = (s in (1, 3)) and (k in (3, 4, 5, 6))
            is_underbody = (s == 5)

            if is_underbody:
                f.material_index = 3
                f.smooth = False
            elif is_windshield or is_rear_glass or is_side_glass:
                f.material_index = 2
                f.smooth = False
            elif is_left_door or is_right_door:
                f.material_index = 1
                for loop in f.loops:
                    co = loop.vert.co
                    u = (co.y + 1.38) / 2.82
                    v = (co.z - 0.22) / 0.70
                    loop[uv_layer].uv = (u, v)
            else:
                f.material_index = 0
                for loop in f.loops:
                    loop[uv_layer].uv = (0.1, 0.1)

    f_front = bm.faces.new(list(reversed(rings[0])))
    f_front.material_index = 3
    f_rear = bm.faces.new(rings[-1])
    f_rear.material_index = 3

    # Painted Yellow Structural A/B/C Roof Pillars & Roof Cantrails framing the dark glass cleanly!
    for sx in (-1.0, 1.0):
        # Swept yellow A-pillar (cowl -> roof front)
        bm_add_tube(bm, [Vector((sx * 0.87, -0.94, 0.89)), Vector((sx * 0.73, -0.34, 1.40))], [0.042, 0.038], segments=6, mat_idx=0, smooth=True)
        # Yellow roof side rail (front -> rear)
        bm_add_tube(bm, [Vector((sx * 0.73, -0.34, 1.40)), Vector((sx * 0.73, 0.22, 1.43)), Vector((sx * 0.73, 0.78, 1.40))], [0.038, 0.040, 0.038], segments=6, mat_idx=0, smooth=True)
        # Yellow C-pillar (roof rear -> trunk deck)
        bm_add_tube(bm, [Vector((sx * 0.73, 0.78, 1.40)), Vector((sx * 0.86, 1.42, 0.96))], [0.046, 0.052], segments=6, mat_idx=0, smooth=True)
        # Dark B-pillar center divider
        bm_add_tube(bm, [Vector((sx * 0.90, 0.16, 0.90)), Vector((sx * 0.73, 0.16, 1.41))], [0.036, 0.032], segments=6, mat_idx=3, smooth=True)
        # Silver door handles
        for hy in (-0.18, 0.62):
            bm_add_box(bm, (sx * 0.93, hy, 0.79), (0.035, 0.14, 0.032), mat_idx=4, bevel=0.008)
        # Sculpted side mirrors
        bm_add_box(bm, (sx * 0.97, -0.78, 0.96), (0.14, 0.09, 0.08), mat_idx=0, bevel=0.02)
        bm_add_box(bm, (sx * 0.89, -0.78, 0.93), (0.09, 0.04, 0.035), mat_idx=3)

    # Dark lower front/rear bumpers & side rocker skirts
    bm_add_box(bm, (0.0, -2.23, 0.28), (1.66, 0.18, 0.18), mat_idx=3, bevel=0.035)
    bm_add_box(bm, (0.0,  2.23, 0.30), (1.64, 0.18, 0.18), mat_idx=3, bevel=0.035)
    for sx in (-0.89, 0.89):
        bm_add_box(bm, (sx, 0.0, 0.23), (0.08, 2.18, 0.10), mat_idx=3, bevel=0.02)

    # Front chrome slatted grille, bright headlights, rear wraparound taillights & license plates
    bm_add_box(bm, (0.0, -2.26, 0.52), (0.86, 0.07, 0.22), mat_idx=3, bevel=0.02)
    for gz in (0.46, 0.52, 0.58):
        bm_add_box(bm, (0.0, -2.29, gz), (0.80, 0.035, 0.020), mat_idx=4)
    for sx in (-0.62, 0.62):
        bm_add_box(bm, (sx, -2.19, 0.58), (0.34, 0.14, 0.14), mat_idx=6, bevel=0.025)
        bm_add_box(bm, (sx,  2.19, 0.64), (0.38, 0.14, 0.15), mat_idx=7, bevel=0.025)
    bm_add_box(bm, (0.0, -2.30, 0.30), (0.32, 0.025, 0.15), mat_idx=0)
    bm_add_box(bm, (0.0,  2.29, 0.52), (0.32, 0.025, 0.15), mat_idx=0)

    # Iconic Glowing Amber Roof 'TAXI' Medallion Light Sign (z=1.43..1.58m!)
    bm_add_box(bm, (0.0, 0.12, 1.445), (0.64, 0.22, 0.04), mat_idx=3, bevel=0.01)
    ret_s = bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0.0, 0.12, 1.515)) @ Matrix.Diagonal((0.58, 0.18, 0.13, 1.0)))
    vset_s = set(ret_s["verts"])
    for f in bm.faces:
        if all(v in vset_s for v in f.verts):
            if abs(f.normal.y) > 0.7:
                f.material_index = 8
                for loop in f.loops:
                    co = loop.vert.co
                    u = (co.x + 0.29) / 0.58
                    if f.normal.y > 0:
                        u = 1.0 - u
                    v = (co.z - 1.45) / 0.13
                    loop[uv_layer].uv = (u, v)
            else:
                f.material_index = 3

    # 4 Sculpted Wheel Wells + Tires + 5-Spoke Alloy Rims resting cleanly at z=0.0!
    wheel_r = 0.33
    wheel_w = 0.22
    for wy in (-1.36, 1.36):
        for sx in (-1.0, 1.0):
            wx = sx * 0.83
            m_well = Matrix.Translation((sx * 0.80, wy, wheel_r + 0.03)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y")
            ret_w = bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=wheel_r + 0.065, radius2=wheel_r + 0.065, depth=0.22, matrix=m_well)
            vset_w = set(ret_w["verts"])
            for f in bm.faces:
                if all(v in vset_w for v in f.verts):
                    f.material_index = 3

            tire_prof = [
                (0.21, -wheel_w * 0.5),
                (wheel_r - 0.03, -wheel_w * 0.5),
                (wheel_r, -wheel_w * 0.36),
                (wheel_r,  wheel_w * 0.36),
                (wheel_r - 0.03,  wheel_w * 0.5),
                (0.21,  wheel_w * 0.5),
            ]
            bm_t = bmesh.new()
            bm_add_lathe(bm_t, tire_prof, segments=18, mat_idx=5, smooth=True, cap_bottom=False, cap_top=False)
            bm_add_lathe(bm_t, [(0.215, -0.07), (0.215, 0.07)], segments=14, mat_idx=4, smooth=True, cap_bottom=True, cap_top=True)
            out_z = wheel_w * 0.36 if sx > 0 else -wheel_w * 0.36
            for sp_i in range(5):
                ang = (sp_i / 5.0) * math.tau
                sp_m = Matrix.Translation((0.11 * math.cos(ang), 0.11 * math.sin(ang), out_z)) @ Matrix.Rotation(ang, 4, "Z") @ Matrix.Diagonal((0.18, 0.040, 0.030, 1.0))
                ret_sp = bmesh.ops.create_cube(bm_t, size=1.0, matrix=sp_m)
                vs = set(ret_sp["verts"])
                for f in bm_t.faces:
                    if all(v in vs for v in f.verts):
                        f.material_index = 4
            rot_x = Matrix.Translation((wx, wy, wheel_r)) @ Matrix.Rotation(math.pi * 0.5, 4, "Y")
            bmesh.ops.transform(bm_t, matrix=rot_x, verts=bm_t.verts)

            vert_map = {}
            for v in bm_t.verts:
                vert_map[v] = bm.verts.new(v.co)
            for f in bm_t.faces:
                try:
                    nf = bm.faces.new([vert_map[v] for v in f.verts])
                    nf.material_index = f.material_index
                    nf.smooth = f.smooth
                except ValueError:
                    pass
            bm_t.free()

    return finalize_bmesh_object(
        "NYCYellowCab",
        bm,
        [paint_yellow, livery_side, glass, trim_dark, chrome, tire_rubber, headlight, taillight, taxi_sign],
        uv_tile_m=1.2,
        skip_existing_uv=True,
    )


# ---------------------------------------------------------------------------
# PART 2C: Sculpted Branching Leafy Urban NYC Trees (ZERO Spheres on Sticks!)
# ---------------------------------------------------------------------------

def build_nyc_leafy_tree(
    name: str,
    tex: Dict[str, Path],
    leaf_rgba: Path,
    leaf_nrm: Path,
    total_height: float,
    crown_spread: float,
    seed: int,
) -> bpy.types.Object:
    """
    Sculpted branching urban London Plane / Elm street tree:
    - Flared rooted trunk + 5 curved primary limbs + 15 secondary branches (real CC0 bark_platanus!)
    - ~135 cupped 3D alpha-cutout leafy sprig cards in sunlit olive/sage/warm-green dappled canopy!
    """
    bark_mat = make_pbr_mat(
        f"{name}_Bark",
        albedo_path=tex["bark_albedo"],
        normal_path=tex["bark_normal"],
        roughness_path=tex["bark_roughness"],
        normal_strength=0.95,
    )
    leaf_mat = make_pbr_mat(
        f"{name}_Foliage",
        albedo_path=leaf_rgba,
        normal_path=leaf_nrm,
        roughness=0.62,
        normal_strength=0.55,
        alpha_clip=True,
        double_sided=True,
        use_vertex_color_multiply=True,
    )

    rng = random.Random(seed)
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    col_layer = bm.loops.layers.color.new("Col")

    trunk_h = total_height * 0.36
    base_r = total_height * 0.036

    # 1. Organic Slightly Curved Trunk with Flared Root Buttress Collar
    lean_x = rng.uniform(-0.14, 0.14)
    lean_y = rng.uniform(-0.14, 0.14)
    trunk_pts = []
    trunk_rads = []
    for i in range(7):
        t = i / 6.0
        z = t * trunk_h
        flare = 1.55 * math.exp(-t * 9.0)
        r = base_r * (1.0 - 0.34 * t + flare * 0.36)
        wx = lean_x * t + math.sin(t * math.pi) * rng.uniform(-0.04, 0.04)
        wy = lean_y * t + math.cos(t * math.pi) * rng.uniform(-0.04, 0.04)
        trunk_pts.append(Vector((wx, wy, z)))
        trunk_rads.append(r)
    bm_add_tube(bm, trunk_pts, trunk_rads, segments=10, mat_idx=0, smooth=True, cap_ends=True, uv_scale=0.65)

    # 5 Organic Flared Surface Root Buttresses anchoring trunk seamlessly into y=0!
    for ri in range(5):
        ang = (ri / 5.0) * math.tau + rng.uniform(-0.22, 0.22)
        d = Vector((math.cos(ang), math.sin(ang), 0.0))
        rpts = [
            Vector((0, 0, trunk_h * 0.22)) + d * (base_r * 0.45),
            Vector((0, 0, trunk_h * 0.08)) + d * (base_r * 1.15),
            Vector((0, 0, 0.02)) + d * (base_r * 1.85),
        ]
        bm_add_tube(bm, rpts, [base_r * 0.42, base_r * 0.30, base_r * 0.14], segments=6, mat_idx=0, smooth=True, uv_scale=0.8)

    # 2. Primary Ascending Boughs (5) -> Secondary Spreading Limbs (15) -> Tiered Natural Crown
    fork_origin = trunk_pts[-1]
    foliage_anchors: List[Tuple[Vector, Vector, float]] = []

    n_primary = 5
    for pi in range(n_primary):
        az = (pi / float(n_primary)) * math.tau + rng.uniform(-0.22, 0.22)
        elev = math.radians(rng.uniform(44.0, 62.0))  # taller graceful ascending NYC Plane/Elm boughs!
        plen = total_height * rng.uniform(0.32, 0.40)
        dir_xy = Vector((math.cos(az), math.sin(az), 0.0))
        p_pts = []
        p_rads = []
        p_r0 = trunk_rads[-1] * rng.uniform(0.56, 0.68)
        for k in range(5):
            t = k / 4.0
            r_horiz = plen * math.cos(elev) * (t + 0.14 * t * t) * (crown_spread / (total_height * 0.72))
            r_vert = plen * math.sin(elev) * (t - 0.06 * t * t)
            pt = fork_origin + dir_xy * r_horiz + Vector((0, 0, r_vert))
            pt.x += rng.uniform(-0.07, 0.07) * t
            pt.y += rng.uniform(-0.07, 0.07) * t
            p_pts.append(pt)
            p_rads.append(p_r0 * (1.0 - 0.56 * t))
        bm_add_tube(bm, p_pts, p_rads, segments=7, mat_idx=0, smooth=True, cap_ends=True, uv_scale=0.9)

        # Spawn 3 secondary limbs per primary bough (15 secondary branches!)
        for si in range(3):
            attach_idx = 2 + (si % 3)
            start_pt = p_pts[min(attach_idx, len(p_pts) - 1)]
            s_az = az + (si - 1) * rng.uniform(0.52, 0.80) + rng.uniform(-0.16, 0.16)
            s_elev = math.radians(rng.uniform(28.0, 62.0))
            slen = total_height * rng.uniform(0.17, 0.25)
            s_dir_xy = Vector((math.cos(s_az), math.sin(s_az), 0.0))
            s_pts = []
            s_rads = []
            s_r0 = p_rads[min(attach_idx, len(p_rads) - 1)] * 0.66
            for k in range(4):
                t = k / 3.0
                pt = start_pt + s_dir_xy * (slen * math.cos(s_elev) * t) + Vector((0, 0, slen * math.sin(s_elev) * t))
                s_pts.append(pt)
                s_rads.append(max(0.018, s_r0 * (1.0 - 0.68 * t)))
            bm_add_tube(bm, s_pts, s_rads, segments=5, mat_idx=0, smooth=True, cap_ends=True, uv_scale=1.1)

            foliage_anchors.append((s_pts[2], (s_pts[2] - fork_origin).normalized(), crown_spread * 0.14))
            foliage_anchors.append((s_pts[3], (s_pts[3] - fork_origin).normalized(), crown_spread * 0.16))

    # Central upper ascending leader + 3 upper crown boughs creating a lush organic domed top!
    apex_pts = [
        fork_origin,
        fork_origin + Vector((rng.uniform(-0.14, 0.14), rng.uniform(-0.14, 0.14), total_height * 0.20)),
        fork_origin + Vector((rng.uniform(-0.18, 0.18), rng.uniform(-0.18, 0.18), total_height * 0.39)),
        fork_origin + Vector((rng.uniform(-0.16, 0.16), rng.uniform(-0.16, 0.16), total_height * 0.54)),
    ]
    bm_add_tube(bm, apex_pts, [trunk_rads[-1] * 0.58, trunk_rads[-1] * 0.42, trunk_rads[-1] * 0.26, 0.025], segments=6, mat_idx=0, smooth=True)
    for ui in range(4):
        u_az = (ui / 4.0) * math.tau + rng.uniform(-0.3, 0.3)
        u_dir = Vector((math.cos(u_az) * 0.65, math.sin(u_az) * 0.65, 0.76)).normalized()
        u_p0 = apex_pts[2]
        u_p1 = u_p0 + u_dir * (total_height * 0.18)
        bm_add_tube(bm, [u_p0, u_p1], [0.065, 0.022], segments=5, mat_idx=0, smooth=True)
        foliage_anchors.append((u_p1, u_dir, crown_spread * 0.15))
    foliage_anchors.append((apex_pts[2], Vector((0, 0, 1)), crown_spread * 0.15))
    foliage_anchors.append((apex_pts[3], Vector((0, 0, 1)), crown_spread * 0.17))

    for f in bm.faces:
        for lp in f.loops:
            lp[col_layer] = (1.0, 1.0, 1.0, 1.0)

    # 3. Layered Cupped 3D Alpha-Cutout Leaf-Cluster Foliage Tufts (~260 crisp finely-leaved branchlets!)
    crown_center = Vector((0.0, 0.0, total_height * 0.66))
    palette = [
        (0.95, 1.02, 0.80),  # sunlit warm olive-green
        (0.84, 0.94, 0.76),  # fresh summer canopy green
        (0.75, 0.88, 0.71),  # cool sage-green
        (1.04, 1.03, 0.75),  # warm sunlit leaf highlight
    ]

    def add_cupped_leaf_card(center: Vector, normal_hint: Vector, size: float, tint: Tuple[float, float, float]) -> None:
        up_ref = Vector((0, 0, 1)) if abs(normal_hint.z) < 0.92 else Vector((1, 0, 0))
        u_ax = normal_hint.cross(up_ref).normalized()
        v_ax = normal_hint.cross(u_ax).normalized()
        roll = rng.uniform(0, math.tau)
        cr, sr = math.cos(roll), math.sin(roll)
        ax1 = u_ax * cr + v_ax * sr
        ax2 = -u_ax * sr + v_ax * cr
        hs = size * 0.5
        bend = size * 0.16

        v_tl = bm.verts.new(center - ax1 * hs + ax2 * hs - normal_hint * bend)
        v_tc = bm.verts.new(center + ax2 * hs + normal_hint * (bend * 0.5))
        v_tr = bm.verts.new(center + ax1 * hs + ax2 * hs - normal_hint * bend)
        v_bl = bm.verts.new(center - ax1 * hs - ax2 * hs - normal_hint * bend)
        v_bc = bm.verts.new(center - ax2 * hs + normal_hint * (bend * 0.5))
        v_br = bm.verts.new(center + ax1 * hs - ax2 * hs - normal_hint * bend)

        for quad_verts, quad_uvs in (
            ((v_bl, v_bc, v_tc, v_tl), ((0.0, 0.0), (0.5, 0.0), (0.5, 1.0), (0.0, 1.0))),
            ((v_bc, v_br, v_tr, v_tc), ((0.5, 0.0), (1.0, 0.0), (1.0, 1.0), (0.5, 1.0))),
        ):
            f = bm.faces.new(quad_verts)
            f.material_index = 1
            f.smooth = True
            for lp, uv in zip(f.loops, quad_uvs):
                lp[uv_layer].uv = uv
                lp[col_layer] = (*tint, 1.0)

    for anchor_pos, out_dir, spread_r in foliage_anchors:
        # 7 richly layered, variously tilted branchlet cards clustered organically around every twig tip!
        for _ in range(7):
            jitter = Vector((
                rng.uniform(-spread_r, spread_r),
                rng.uniform(-spread_r, spread_r),
                rng.uniform(-spread_r * 0.65, spread_r * 0.80),
            ))
            pos = anchor_pos + jitter
            pos.z = min(pos.z, total_height - 0.30)
            card_norm = (out_dir * 0.55 + Vector((rng.uniform(-0.8, 0.8), rng.uniform(-0.8, 0.8), rng.uniform(0.10, 0.90)))).normalized()
            card_size = rng.uniform(0.82, 1.24) * (total_height / 8.0)

            h_frac = max(0.0, min(1.0, (pos.z - trunk_h) / max(total_height - trunk_h, 1.0)))
            dist_c = (pos - crown_center).length / max(crown_spread * 0.60, 1.0)
            shade = 0.64 + 0.25 * h_frac + 0.14 * min(1.0, dist_c)
            base_t = rng.choice(palette)
            tint = (
                min(1.12, base_t[0] * shade),
                min(1.12, base_t[1] * shade),
                min(1.04, base_t[2] * shade),
            )
            add_cupped_leaf_card(pos, card_norm, card_size, tint)

    obj = finalize_bmesh_object(name, bm, [bark_mat, leaf_mat], uv_tile_m=0.0, seat_on_z0=True)
    return obj


# ---------------------------------------------------------------------------
# PART 3: Rigged, Skinned, Textured 3D Human Pedestrian (1.72m, 19 Bones, 4 NLA Clips!)
# ---------------------------------------------------------------------------

@dataclass
class PedRing:
    z: float
    cy: float
    rx: float
    ry_front: float
    ry_back: float
    x_offset: float = 0.0
    part_tag: str = "torso"
    mat_idx: int = 0


PED_PART_NAMES: Tuple[str, ...] = (
    "torso",
    "coat_skirt",
    "pelvis",
    "spine",
    "chest",
    "neck",
    "head",
    "bag",
    "upperarm_L",
    "lowerarm_L",
    "hand_L",
    "upperarm_R",
    "lowerarm_R",
    "hand_R",
    "thigh_L",
    "shin_L",
    "foot_L",
    "thigh_R",
    "shin_R",
    "foot_R",
)
PED_PART_TO_ID: Dict[str, int] = {name: idx for idx, name in enumerate(PED_PART_NAMES)}


def _append_loft_mesh(
    bm: bmesh.types.BMesh,
    rings: Sequence[PedRing],
    segs: int,
    tag_layer: bmesh.types.BMLayerItem,
    cap_bottom: bool = True,
    cap_top: bool = True,
    smooth: bool = True,
    uv_scale: float = 1.6,
) -> List[bmesh.types.BMVert]:
    """Build clean pure-quad organic lofted anatomy with C-level BMesh int layer part tags."""
    uv_layer = bm.loops.layers.uv.verify()
    v_rings: List[List[bmesh.types.BMVert]] = []
    all_verts: List[bmesh.types.BMVert] = []

    for sp in rings:
        tid = PED_PART_TO_ID[sp.part_tag]
        ring = []
        for s in range(segs):
            ang = (s / float(segs)) * math.tau
            ca = math.cos(ang)
            sa = math.sin(ang)  # -1 is front (-Y), +1 is back (+Y)
            ry = sp.ry_front if sa < 0 else sp.ry_back
            x = sp.x_offset + sp.rx * ca
            y = sp.cy + ry * sa
            v = bm.verts.new((x, y, sp.z))
            v[tag_layer] = tid
            ring.append(v)
            all_verts.append(v)
        v_rings.append(ring)

    for k in range(len(v_rings) - 1):
        r0, r1 = v_rings[k], v_rings[k + 1]
        v_uv0 = rings[k].z * uv_scale
        v_uv1 = rings[k + 1].z * uv_scale
        m_idx = rings[k].mat_idx
        for s in range(segs):
            s2 = (s + 1) % segs
            u0 = s / float(segs)
            u1 = (s + 1) / float(segs)
            f = bm.faces.new((r0[s], r0[s2], r1[s2], r1[s]))
            f.material_index = m_idx
            f.smooth = smooth
            for lp, uv in zip(f.loops, ((u0, v_uv0), (u1, v_uv0), (u1, v_uv1), (u0, v_uv1))):
                lp[uv_layer].uv = uv

    if cap_bottom:
        fb = bm.faces.new(list(reversed(v_rings[0])))
        fb.material_index = rings[0].mat_idx
        fb.smooth = False
    if cap_top:
        ft = bm.faces.new(v_rings[-1])
        ft.material_index = rings[-1].mat_idx
        ft.smooth = False
    return all_verts


def build_nyc_pedestrian(tex: Dict[str, Path], out_glb: Path) -> Tuple[bpy.types.Object, bpy.types.Object, Dict]:
    """
    Build a high-craft, properly proportioned, rigged & PBR-textured stylized 3D NYC pedestrian:
      - 1.72m tall, feet flat at exact y = 0.000m, facing -Y Blender -> +Z glTF/Godot
      - Maskable neutral woven-wool coat ('PedestrianCoat') using CC0 'caban' normal/roughness
      - Sculpted NYC trench coat w/ smooth upturned collar & draped knit scarf, CC0 denim trousers,
        sleek sneakers, leather crossbody bag, rounded deltoid shoulders, articulated hands,
        clean stylized sculpted head & wavy layered hair
      - Clean 19-bone humanoid Armature, C-layer part-tagged smooth skinning (<=4 influences/vert)
      - 4 embedded NLA animation clips: Idle, Walk, Flee, Spectate
    """
    clear_scene()

    # Materials (material 0 = 'PedestrianCoat' with clean neutral maskable albedo for Godot COAT_PALETTE!)
    mat_coat = make_pbr_mat(
        "PedestrianCoat",
        albedo_path=tex["coat_albedo"],
        normal_path=tex["coat_normal"],
        roughness_path=tex["coat_roughness"],
        normal_strength=0.65,
    )
    mat_scarf = make_pbr_mat("PedestrianScarf", base_color=(0.34, 0.08, 0.09), roughness=0.90, normal_path=tex["coat_normal"], normal_strength=0.55)
    mat_trousers = make_pbr_mat(
        "PedestrianTrousers",
        albedo_path=tex["denim_albedo"],
        normal_path=tex["denim_normal"],
        roughness_path=tex["denim_roughness"],
        normal_strength=0.60,
    )
    mat_shoes = make_pbr_mat("PedestrianShoes", base_color=(0.20, 0.17, 0.15), roughness=0.52)
    mat_sole = make_pbr_mat("PedestrianShoeSole", base_color=(0.82, 0.80, 0.76), roughness=0.72)
    mat_skin = make_pbr_mat("PedestrianSkin", base_color=(0.80, 0.61, 0.49), roughness=0.66)
    mat_hair = make_pbr_mat("PedestrianHair", base_color=(0.19, 0.13, 0.09), roughness=0.60)
    mat_bag = make_pbr_mat("PedestrianBag", base_color=(0.44, 0.26, 0.15), roughness=0.50)
    mat_eyes = make_pbr_mat("PedestrianEyes", base_color=(0.09, 0.09, 0.10), roughness=0.20)
    materials = [mat_coat, mat_scarf, mat_trousers, mat_shoes, mat_sole, mat_skin, mat_hair, mat_bag, mat_eyes]
    # Mat indices: 0=coat, 1=scarf, 2=trousers, 3=shoes, 4=sole, 5=skin, 6=hair, 7=bag, 8=eyes

    bm = bmesh.new()
    tag_layer = bm.verts.layers.int.new("part_tag")

    def tag_verts(verts: Sequence[bmesh.types.BMVert], part_name: str) -> None:
        tid = PED_PART_TO_ID[part_name]
        for v in verts:
            v[tag_layer] = tid

    # 1. Tailored NYC Wool Peacoat / Trench Torso & Clean Flared Hem (z=0.75..1.41m - zero thigh poke-through!)
    torso_rings = [
        PedRing(0.75,  0.004, 0.214, 0.162, 0.168, 0.0, "coat_skirt", 0),  # crisp hip-length flared coat hem
        PedRing(0.84,  0.004, 0.198, 0.146, 0.152, 0.0, "coat_skirt", 0),  # upper hip
        PedRing(0.93,  0.002, 0.178, 0.126, 0.132, 0.0, "pelvis",     0),  # tailored waist
        PedRing(1.04,  0.000, 0.172, 0.122, 0.126, 0.0, "spine",      0),  # ribcage
        PedRing(1.17, -0.003, 0.192, 0.134, 0.134, 0.0, "chest",      0),  # chest
        PedRing(1.29, -0.002, 0.208, 0.126, 0.126, 0.0, "chest",      0),  # tailored shoulders
        PedRing(1.36,  0.002, 0.160, 0.106, 0.108, 0.0, "chest",      0),  # trapezius slope
        PedRing(1.41,  0.004, 0.098, 0.088, 0.092, 0.0, "chest",      0),  # collar top
    ]
    _append_loft_mesh(bm, torso_rings, segs=18, tag_layer=tag_layer, cap_bottom=True, cap_top=True)

    # Cozy Draped Deep Burgundy NYC Knit Scarf around Collar + Flat Front Tail tucked neatly on chest!
    scarf_rings = [
        PedRing(1.34, -0.004, 0.114, 0.116, 0.108, 0.0, "chest", 1),
        PedRing(1.39, -0.004, 0.106, 0.110, 0.102, 0.0, "chest", 1),
        PedRing(1.44,  0.000, 0.088, 0.090, 0.088, 0.0, "neck",  1),
    ]
    _append_loft_mesh(bm, scarf_rings, segs=16, tag_layer=tag_layer, cap_bottom=True, cap_top=True)
    scarf_tail_rings = [
        PedRing(1.08, -0.134, 0.042, 0.014, 0.014, -0.028, "spine", 1),
        PedRing(1.20, -0.142, 0.046, 0.015, 0.015, -0.022, "chest", 1),
        PedRing(1.34, -0.116, 0.050, 0.017, 0.016, -0.012, "chest", 1),
    ]
    _append_loft_mesh(bm, scarf_tail_rings, segs=10, tag_layer=tag_layer, cap_bottom=True, cap_top=True)

    # Waist coat belt + flush dark horn coat buttons along front placket
    belt_rings = [
        PedRing(0.95, 0.002, 0.180, 0.128, 0.134, 0.0, "spine", 0),
        PedRing(0.99, 0.002, 0.178, 0.127, 0.133, 0.0, "spine", 0),
    ]
    _append_loft_mesh(bm, belt_rings, segs=18, tag_layer=tag_layer, cap_bottom=False, cap_top=False)
    for bz, by_front, btag in ((0.86, -0.144, "pelvis"), (1.04, -0.124, "spine"), (1.17, -0.136, "chest")):
        ret_b = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.011, matrix=Matrix.Translation((0.032, by_front, bz)) @ Matrix.Diagonal((1.0, 0.45, 1.0, 1.0)))
        tag_verts(ret_b["verts"], btag)
        vs = set(ret_b["verts"])
        for f in bm.faces:
            if all(v in vs for v in f.verts):
                f.material_index = 3
                f.smooth = True

    # 2. Clean Sculpted Neck + Smooth Stylized Human Head + Nose + Ears + Eyes + Layered Wavy Hair (z=1.42..1.72m!)
    head_rings = [
        PedRing(1.42,  0.004, 0.050, 0.050, 0.052, 0.0, "neck", 5),
        PedRing(1.47,  0.002, 0.048, 0.050, 0.052, 0.0, "neck", 5),
        PedRing(1.495, -0.014, 0.058, 0.068, 0.054, 0.0, "head", 5),  # crisp jawline & chin
        PedRing(1.535, -0.014, 0.076, 0.084, 0.076, 0.0, "head", 5),  # cheeks / lower face
        PedRing(1.585, -0.008, 0.082, 0.090, 0.088, 0.0, "head", 5),  # eyes / temples
        PedRing(1.635, -0.002, 0.080, 0.086, 0.090, 0.0, "head", 5),  # forehead
        PedRing(1.675,  0.004, 0.066, 0.068, 0.076, 0.0, "head", 5),  # upper cranium
        PedRing(1.698,  0.006, 0.032, 0.034, 0.038, 0.0, "head", 5),  # crown top
    ]
    _append_loft_mesh(bm, head_rings, segs=16, tag_layer=tag_layer, cap_bottom=False, cap_top=True)

    # Subtle sculpted nose cleanly embedded in face front (y=-0.096)
    m_nose = Matrix.Translation((0.0, -0.098, 1.572)) @ Matrix.Rotation(math.radians(-16.0), 4, "X") @ Matrix.Diagonal((0.018, 0.022, 0.030, 1.0))
    ret_n = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.55, matrix=m_nose)
    tag_verts(ret_n["verts"], "head")
    vs_n = set(ret_n["verts"])
    for f in bm.faces:
        if all(v in vs_n for v in f.verts):
            f.material_index = 5
            f.smooth = True

    # Clean ears, expressive dark stylized eyes & subtle brows (strictly proud of face surface, ZERO clipping!)
    for sx in (-1.0, 1.0):
        m_ear = Matrix.Translation((sx * 0.084, 0.002, 1.582)) @ Matrix.Diagonal((0.016, 0.020, 0.032, 1.0))
        ret_e = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.60, matrix=m_ear)
        tag_verts(ret_e["verts"], "head")
        vs_e = set(ret_e["verts"])
        for f in bm.faces:
            if all(v in vs_e for v in f.verts):
                f.material_index = 5
                f.smooth = True

        m_eye = Matrix.Translation((sx * 0.031, -0.089, 1.592)) @ Matrix.Diagonal((0.011, 0.009, 0.013, 1.0))
        ret_ey = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.85, matrix=m_eye)
        tag_verts(ret_ey["verts"], "head")
        vs_ey = set(ret_ey["verts"])
        for f in bm.faces:
            if all(v in vs_ey for v in f.verts):
                f.material_index = 8
                f.smooth = True

        m_br = Matrix.Translation((sx * 0.032, -0.090, 1.610)) @ Matrix.Diagonal((0.023, 0.008, 0.006, 1.0))
        ret_br = bmesh.ops.create_cube(bm, size=1.0, matrix=m_br)
        tag_verts(ret_br["verts"], "head")
        vs_br = set(ret_br["verts"])
        for f in bm.faces:
            if all(v in vs_br for v in f.verts):
                f.material_index = 6

    # Clean Layered Stylized NYC Hair Shell (strictly outside cranium by +1.5cm, zero forehead clipping!)
    hair_rings = [
        PedRing(1.525, 0.044, 0.078, 0.022, 0.068, 0.0, "head", 6),  # clean nape taper
        PedRing(1.585, 0.034, 0.092, 0.044, 0.094, 0.0, "head", 6),  # behind ears
        PedRing(1.638, 0.016, 0.098, 0.092, 0.106, 0.0, "head", 6),  # full hair volume above brows
        PedRing(1.682, 0.008, 0.086, 0.092, 0.098, 0.0, "head", 6),  # lush rounded crown
        PedRing(1.712, 0.006, 0.052, 0.058, 0.062, 0.0, "head", 6),  # upper wave
        PedRing(1.720, 0.006, 0.018, 0.020, 0.022, 0.0, "head", 6),  # exact 1.720m top!
    ]
    _append_loft_mesh(bm, hair_rings, segs=16, tag_layer=tag_layer, cap_bottom=True, cap_top=True)
    # Stylish swept side-parted forelock above left/center brow
    m_bang = Matrix.Translation((-0.018, -0.084, 1.648)) @ Matrix.Rotation(math.radians(14.0), 4, "Z") @ Matrix.Diagonal((0.110, 0.044, 0.036, 1.0))
    ret_bg = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=0.58, matrix=m_bang)
    tag_verts(ret_bg["verts"], "head")
    vs_bg = set(ret_bg["verts"])
    for f in bm.faces:
        if all(v in vs_bg for v in f.verts):
            f.material_index = 6
            f.smooth = True

    # 3. Seamless Tailored Raglan Shoulders + Tapered Sleeves + Articulated Sculpted Hands
    for side_s, sfx in ((1.0, "L"), (-1.0, "R")):
        # Smooth tailored shoulder cap flush with upper coat sleeve (zero puff-shoulder bulge!)
        m_sh = Matrix.Translation((side_s * 0.184, 0.002, 1.292)) @ Matrix.Diagonal((0.062, 0.065, 0.064, 1.0))
        ret_sh = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0, matrix=m_sh)
        tag_verts(ret_sh["verts"], f"upperarm_{sfx}")
        vs_sh = set(ret_sh["verts"])
        for f in bm.faces:
            if all(v in vs_sh for v in f.verts):
                f.material_index = 0
                f.smooth = True

        arm_stations = [
            (side_s * 0.174,  0.002, 1.318, 0.060, 0.063, f"upperarm_{sfx}", 0),
            (side_s * 0.214,  0.006, 1.245, 0.056, 0.058, f"upperarm_{sfx}", 0),
            (side_s * 0.240,  0.010, 1.135, 0.051, 0.053, f"upperarm_{sfx}", 0),
            (side_s * 0.258,  0.006, 1.030, 0.047, 0.048, f"lowerarm_{sfx}", 0),  # elbow
            (side_s * 0.274, -0.014, 0.920, 0.043, 0.044, f"lowerarm_{sfx}", 0),  # forearm
            (side_s * 0.284, -0.028, 0.828, 0.041, 0.040, f"lowerarm_{sfx}", 0),  # coat cuff
            (side_s * 0.286, -0.030, 0.806, 0.029, 0.028, f"hand_{sfx}",     5),  # wrist
            (side_s * 0.288, -0.035, 0.755, 0.026, 0.035, f"hand_{sfx}",     5),  # palm
            (side_s * 0.286, -0.037, 0.702, 0.017, 0.022, f"hand_{sfx}",     5),  # fingers
        ]
        arm_rings = [PedRing(z, y, rx, ry, ry, x, tag, mi) for (x, y, z, rx, ry, tag, mi) in arm_stations]
        _append_loft_mesh(bm, arm_rings, segs=12, tag_layer=tag_layer, cap_bottom=True, cap_top=True)

        m_th = Matrix.Translation((side_s * 0.264, -0.056, 0.764)) @ Matrix.Diagonal((0.014, 0.022, 0.028, 1.0))
        ret_t = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.72, matrix=m_th)
        tag_verts(ret_t["verts"], f"hand_{sfx}")
        vs_t = set(ret_t["verts"])
        for f in bm.faces:
            if all(v in vs_t for v in f.verts):
                f.material_index = 5
                f.smooth = True

    # 4. Sculpted Tapered Denim Trousers & Cleanly Aligned Urban Sneakers (exact z = 0.000m!)
    for side_s, sfx in ((1.0, "L"), (-1.0, "R")):
        lx = side_s * 0.096
        leg_rings = [
            PedRing(0.84,  0.004, 0.078, 0.080, 0.084, lx, f"thigh_{sfx}", 2),  # tucked cleanly inside coat hem!
            PedRing(0.68,  0.004, 0.074, 0.076, 0.080, lx, f"thigh_{sfx}", 2),
            PedRing(0.50,  0.000, 0.066, 0.066, 0.070, lx, f"shin_{sfx}",  2),
            PedRing(0.32,  0.006, 0.060, 0.060, 0.064, lx, f"shin_{sfx}",  2),
            PedRing(0.118, 0.004, 0.054, 0.055, 0.055, lx, f"shin_{sfx}",  2),
        ]
        _append_loft_mesh(bm, leg_rings, segs=14, tag_layer=tag_layer, cap_bottom=True, cap_top=True)

        # Clean matching sole & shoe upper profiles (zero jagged step!)
        shoe_rings = [
            PedRing(0.000, -0.032, 0.053, 0.112, 0.074, lx, f"foot_{sfx}", 4),  # exact flat sole y=0.000
            PedRing(0.024, -0.032, 0.055, 0.115, 0.076, lx, f"foot_{sfx}", 4),  # crisp white midsole
            PedRing(0.028, -0.031, 0.054, 0.113, 0.075, lx, f"foot_{sfx}", 3),  # shoe upper rim
            PedRing(0.062, -0.022, 0.051, 0.096, 0.069, lx, f"foot_{sfx}", 3),  # toe box / vamp
            PedRing(0.092, -0.008, 0.049, 0.070, 0.060, lx, f"foot_{sfx}", 3),  # instep
            PedRing(0.125,  0.004, 0.048, 0.054, 0.054, lx, f"foot_{sfx}", 3),  # ankle collar
        ]
        _append_loft_mesh(bm, shoe_rings, segs=14, tag_layer=tag_layer, cap_bottom=True, cap_top=True)

    # 5. Cognac Leather Crossbody Messenger Bag + Strap
    bag_m = Matrix.Translation((-0.212, 0.022, 0.85)) @ Matrix.Rotation(math.radians(-6.0), 4, "Y") @ Matrix.Diagonal((0.082, 0.22, 0.21, 1.0))
    ret_bag = bmesh.ops.create_cube(bm, size=1.0, matrix=bag_m)
    vs_bag = set(ret_bag["verts"])
    tag_verts(list(vs_bag), "bag")
    faces_bag = [f for f in bm.faces if all(v in vs_bag for v in f.verts)]
    for f in faces_bag:
        f.material_index = 7
    res_b = bmesh.ops.bevel(bm, geom=list({e for f in faces_bag for e in f.edges}), offset=0.018, segments=2, affect="EDGES", clamp_overlap=True)
    for f in res_b.get("faces", []):
        f.material_index = 7
        f.smooth = True
    tag_verts([v for v in res_b.get("verts", []) if v.is_valid], "bag")

    # Diagonal crossbody leather strap draping cleanly OVER left shoulder & scarf -> right hip bag
    strap_pts = [
        Vector((-0.20, -0.02, 0.94)),
        Vector((-0.10, -0.145, 1.06)),
        Vector(( 0.03, -0.156, 1.22)),
        Vector(( 0.12, -0.072, 1.365)),
        Vector(( 0.11,  0.078, 1.36)),
        Vector((-0.02,  0.144, 1.18)),
        Vector((-0.14,  0.132, 1.03)),
        Vector((-0.20,  0.042, 0.94)),
    ]
    pre_n = len(bm.verts)
    bm_add_tube(bm, strap_pts, [0.014] * len(strap_pts), segments=6, mat_idx=7, smooth=True, cap_ends=False)
    bm.verts.ensure_lookup_table()
    for v in list(bm.verts)[pre_n:]:
        v[tag_layer] = PED_PART_TO_ID["chest" if v.co.z > 1.12 else "spine"]

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    apply_box_uv(bm, meters_per_tile=0.75, skip_existing_nonzero=True)

    # Normalize exact height to 1.720m resting cleanly at z = 0.000m AND extract exact C-layer part tags!
    bm.verts.ensure_lookup_table()
    min_z = min(v.co.z for v in bm.verts)
    max_z = max(v.co.z for v in bm.verts)
    scale_h = 1.720 / max(max_z - min_z, 0.1)
    for v in bm.verts:
        v.co.z = (v.co.z - min_z) * scale_h
        v.co.x *= scale_h
        v.co.y *= scale_h

    ordered_tags = [PED_PART_NAMES[v[tag_layer]] for v in bm.verts]

    mesh = bpy.data.meshes.new("NYCPedestrianMesh")
    bm.to_mesh(mesh)
    bm.free()
    for m in materials:
        mesh.materials.append(m)
    mesh_obj = bpy.data.objects.new("NYCPedestrian", mesh)
    bpy.context.scene.collection.objects.link(mesh_obj)

    # -----------------------------------------------------------------------
    # Build Clean 19-Bone Humanoid Armature
    # -----------------------------------------------------------------------
    arm_data = bpy.data.armatures.new("PedestrianRig")
    arm_obj = bpy.data.objects.new("Armature", arm_data)
    bpy.context.scene.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    # (name, parent, head, tail) - exact 19 deform bones!
    bone_defs = [
        ("Pelvis",      None,         ( 0.000,  0.004, 0.900), ( 0.000,  0.004, 1.000)),
        ("Spine",       "Pelvis",     ( 0.000,  0.004, 1.000), ( 0.000,  0.000, 1.150)),
        ("Chest",       "Spine",      ( 0.000,  0.000, 1.150), ( 0.000,  0.000, 1.380)),
        ("Neck",        "Chest",      ( 0.000,  0.002, 1.380), ( 0.000,  0.002, 1.480)),
        ("Head",        "Neck",       ( 0.000,  0.002, 1.480), ( 0.000,  0.002, 1.700)),
        ("Shoulder_L",  "Chest",      ( 0.055,  0.002, 1.310), ( 0.195,  0.002, 1.295)),
        ("UpperArm_L",  "Shoulder_L", ( 0.195,  0.002, 1.295), ( 0.266,  0.006, 1.030)),
        ("LowerArm_L",  "UpperArm_L", ( 0.266,  0.006, 1.030), ( 0.294, -0.030, 0.806)),
        ("Hand_L",      "LowerArm_L", ( 0.294, -0.030, 0.806), ( 0.294, -0.037, 0.702)),
        ("Shoulder_R",  "Chest",      (-0.055,  0.002, 1.310), (-0.195,  0.002, 1.295)),
        ("UpperArm_R",  "Shoulder_R", (-0.195,  0.002, 1.295), (-0.266,  0.006, 1.030)),
        ("LowerArm_R",  "UpperArm_R", (-0.266,  0.006, 1.030), (-0.294, -0.030, 0.806)),
        ("Hand_R",      "LowerArm_R", (-0.294, -0.030, 0.806), (-0.294, -0.037, 0.702)),
        ("Thigh_L",     "Pelvis",     ( 0.098,  0.005, 0.880), ( 0.098,  0.000, 0.500)),
        ("Shin_L",      "Thigh_L",    ( 0.098,  0.000, 0.500), ( 0.098,  0.004, 0.105)),
        ("Foot_L",      "Shin_L",     ( 0.098,  0.004, 0.105), ( 0.098, -0.135, 0.025)),
        ("Thigh_R",     "Pelvis",     (-0.098,  0.005, 0.880), (-0.098,  0.000, 0.500)),
        ("Shin_R",      "Thigh_R",    (-0.098,  0.000, 0.500), (-0.098,  0.004, 0.105)),
        ("Foot_R",      "Shin_R",     (-0.098,  0.004, 0.105), (-0.098, -0.135, 0.025)),
    ]

    eb_map: Dict[str, bpy.types.EditBone] = {}
    bone_segs: Dict[str, Tuple[Vector, Vector]] = {}
    for bname, parent_name, head, tail in bone_defs:
        eb = arm_data.edit_bones.new(bname)
        eb.head = Vector(head) * scale_h
        eb.tail = Vector(tail) * scale_h
        eb.use_deform = True
        if parent_name:
            eb.parent = eb_map[parent_name]
        eb_map[bname] = eb
        bone_segs[bname] = (eb.head.copy(), eb.tail.copy())

    bpy.ops.object.mode_set(mode="OBJECT")

    # Parent mesh to armature + smooth part-aware skin weights (strictly <= 4 influences/vert!)
    mesh_obj.parent = arm_obj
    arm_mod = mesh_obj.modifiers.new("Armature", type="ARMATURE")
    arm_mod.object = arm_obj

    vgroups: Dict[str, bpy.types.VertexGroup] = {
        bname: mesh_obj.vertex_groups.new(name=bname) for bname, *_ in bone_defs
    }

    def smooth01(a: float, b: float, x: float) -> float:
        if abs(b - a) < 1e-6:
            return 0.0
        t = max(0.0, min(1.0, (x - a) / (b - a)))
        return t * t * (3.0 - 2.0 * t)

    for v_idx, v in enumerate(mesh.vertices):
        co = v.co
        z = co.z
        x = co.x
        tag = ordered_tags[v_idx]
        w: Dict[str, float] = {}

        if tag == "head":
            t_n = smooth01(1.48 * scale_h, 1.52 * scale_h, z)
            w["Head"] = max(0.15, t_n)
            w["Neck"] = 1.0 - w["Head"]
        elif tag == "neck":
            t_n = smooth01(1.38 * scale_h, 1.48 * scale_h, z)
            w["Neck"] = 0.75 * t_n + 0.25
            w["Chest"] = 1.0 - w["Neck"]
        elif tag == "chest":
            t_ch = smooth01(1.10 * scale_h, 1.24 * scale_h, z)
            w["Chest"] = 0.25 + 0.75 * t_ch
            w["Spine"] = 1.0 - w["Chest"]
        elif tag == "spine":
            t_sp = smooth01(0.92 * scale_h, 1.14 * scale_h, z)
            w["Spine"] = 0.55 + 0.35 * (1.0 - abs(t_sp - 0.5) * 2.0)
            w["Chest"] = 0.45 * t_sp
            w["Pelvis"] = 0.45 * (1.0 - t_sp)
        elif tag == "pelvis" or tag == "bag":
            w["Pelvis"] = 0.78
            w["Spine"] = 0.22
        elif tag == "coat_skirt":
            # Smoothly blend coat hem mostly with Thigh_L/R so even full Flee stride never clips!
            t_hip = smooth01(0.75 * scale_h, 0.92 * scale_h, z)
            thigh_w = (1.0 - t_hip) * 0.85
            side_blend = smooth01(-0.07 * scale_h, 0.07 * scale_h, x)
            w["Pelvis"] = 1.0 - thigh_w
            if side_blend > 0.02:
                w["Thigh_L"] = thigh_w * side_blend
            if (1.0 - side_blend) > 0.02:
                w["Thigh_R"] = thigh_w * (1.0 - side_blend)
        elif tag.startswith("upperarm_"):
            sfx = tag[-1]
            t_el = smooth01(1.00 * scale_h, 1.14 * scale_h, z)
            t_sh = smooth01(1.24 * scale_h, 1.34 * scale_h, z)
            w[f"UpperArm_{sfx}"] = max(0.30, t_el * (1.0 - 0.45 * t_sh))
            w[f"Shoulder_{sfx}"] = 0.45 * t_sh
            w[f"LowerArm_{sfx}"] = 1.0 - t_el
        elif tag.startswith("lowerarm_"):
            sfx = tag[-1]
            t_el = smooth01(0.96 * scale_h, 1.06 * scale_h, z)
            t_wr = smooth01(0.79 * scale_h, 0.85 * scale_h, z)
            w[f"LowerArm_{sfx}"] = max(0.35, (1.0 - 0.35 * t_el) * t_wr)
            w[f"UpperArm_{sfx}"] = 0.35 * t_el
            w[f"Hand_{sfx}"] = 1.0 - t_wr
        elif tag.startswith("hand_"):
            sfx = tag[-1]
            t_wr = smooth01(0.77 * scale_h, 0.82 * scale_h, z)
            w[f"Hand_{sfx}"] = 1.0 - 0.35 * t_wr
            w[f"LowerArm_{sfx}"] = 0.35 * t_wr
        elif tag.startswith("thigh_"):
            sfx = tag[-1]
            t_kn = smooth01(0.47 * scale_h, 0.56 * scale_h, z)
            t_hp = smooth01(0.80 * scale_h, 0.89 * scale_h, z)
            w[f"Thigh_{sfx}"] = max(0.35, t_kn * (1.0 - 0.35 * t_hp))
            w["Pelvis"] = 0.35 * t_hp
            w[f"Shin_{sfx}"] = 1.0 - t_kn
        elif tag.startswith("shin_"):
            sfx = tag[-1]
            t_kn = smooth01(0.45 * scale_h, 0.54 * scale_h, z)
            t_ak = smooth01(0.10 * scale_h, 0.16 * scale_h, z)
            w[f"Shin_{sfx}"] = max(0.40, (1.0 - 0.40 * t_kn) * t_ak)
            w[f"Thigh_{sfx}"] = 0.40 * t_kn
            w[f"Foot_{sfx}"] = 1.0 - t_ak
        elif tag.startswith("foot_"):
            sfx = tag[-1]
            t_ak = smooth01(0.09 * scale_h, 0.14 * scale_h, z)
            w[f"Foot_{sfx}"] = 1.0 - 0.30 * t_ak
            w[f"Shin_{sfx}"] = 0.30 * t_ak
        else:
            w["Pelvis"] = 1.0

        # Prune <=4 top weights and normalize to exact 1.0
        top = sorted([(k, val) for k, val in w.items() if val > 1e-4], key=lambda kv: -kv[1])[:4]
        tot = sum(val for _, val in top)
        for bname, val in top:
            vgroups[bname].add([v_idx], val / tot, "REPLACE")

    # -----------------------------------------------------------------------
    # Author 4 Expressive Embedded NLA Animation Clips (Blender 5.2 Action Slots!)
    # Exact required names: Idle, Walk, Flee, Spectate
    # -----------------------------------------------------------------------
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = "XYZ"

    if arm_obj.animation_data is None:
        arm_obj.animation_data_create()

    def reset_pose() -> None:
        for pb in arm_obj.pose.bones:
            pb.location = (0.0, 0.0, 0.0)
            pb.rotation_euler = (0.0, 0.0, 0.0)
            pb.scale = (1.0, 1.0, 1.0)

    def bake_clip(action_name: str, keyframes: Dict[int, Dict[str, Tuple[Optional[Tuple[float, float, float]], Optional[Tuple[float, float, float]]]]]) -> None:
        reset_pose()
        act = bpy.data.actions.new(name=action_name)
        arm_obj.animation_data.action = act

        animated_bones = sorted({bn for bmap in keyframes.values() for bn in bmap.keys()})
        sorted_frames = sorted(keyframes.keys())
        for frame in sorted_frames:
            reset_pose()
            bmap = keyframes[frame]
            for bn in animated_bones:
                pb = arm_obj.pose.bones[bn]
                loc, rot_deg = bmap.get(bn, (None, None))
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
        reset_pose()

    # Note on bone local axes in Blender:
    # Vertical bones pointing +Z (Pelvis, Spine, Chest, Neck, Head): local X = pitch forward(+)/back(-), local Y = yaw, local Z = roll
    # Downward limb bones (Thigh, Shin, UpperArm, LowerArm): local X = swing forward/back (let's verify exact sign!)
    # For a bone from (0, 0, Z_top) to (0, 0, Z_bot): +Y is down, +Z is back (+Y world), +X is left (+X world).
    # Rotating +X swings the distal end FORWARD (-Y world = +Z glTF)!
    # Let's check: Thigh head=(0.098, 0, 0.88), tail=(0.098, 0, 0.50). Vector is (0, 0, -0.38).
    # Right-hand rule around +X: thumb +X, fingers curl from +Y to +Z, so (0, 0, -1) rotates toward +Y (backward)!
    # Thus NEGATIVE X rotation on Thigh swings leg FORWARD (-Y world = +Z glTF), POSITIVE X swings leg BACKWARD!
    # For Shin (knee bend backward toward +Y world): POSITIVE X bends knee backward!
    # For UpperArm/LowerArm: NEGATIVE X swings arm FORWARD (-Y world = +Z glTF); NEGATIVE X on LowerArm bends elbow FORWARD!

    # 1. Idle (60 frames = 2.0s loop): relaxed NYC stance, breathing, casual look around
    idle_kf: Dict[int, Dict] = {}
    for f in (0, 15, 30, 45, 60):
        ph = (f / 60.0) * math.tau
        s1 = math.sin(ph)
        c1 = math.cos(ph)
        idle_kf[f] = {
            "Pelvis":     ((0.008 * s1, 0.0, 0.006 * math.sin(ph * 2.0)), (0.0, 0.0, 1.5 * s1)),
            "Spine":      (None, (1.5 + 1.2 * c1, 0.0, -1.2 * s1)),
            "Chest":      (None, (1.5 - 1.4 * c1, 1.8 * s1, 0.0)),
            "Head":       (None, (-1.0 + 1.5 * c1, 10.0 * s1, 1.5 * s1)),
            "UpperArm_L": (None, (-3.0 + 2.5 * s1, 0.0, 4.0)),
            "LowerArm_L": (None, (-10.0 - 2.0 * c1, 0.0, 0.0)),
            "UpperArm_R": (None, (-3.0 - 2.5 * s1, 0.0, -4.0)),
            "LowerArm_R": (None, (-10.0 + 2.0 * c1, 0.0, 0.0)),
            "Thigh_L":    (None, (-2.0, 0.0, 1.0)),
            "Shin_L":     (None, (3.0, 0.0, 0.0)),
            "Thigh_R":    (None, (2.0, 0.0, -1.0)),
            "Shin_R":     (None, (3.0, 0.0, 0.0)),
        }
    bake_clip("Idle", idle_kf)

    # 2. Walk (32 frames = 1.07s natural Manhattan brisk walk cycle!)
    walk_kf: Dict[int, Dict] = {}
    for f in range(0, 33, 4):
        ph = (f / 32.0) * math.tau
        s = math.sin(ph)
        c = math.cos(ph)
        bounce = -0.024 * abs(s) + 0.012
        # Left leg forward when s > 0, right leg forward when s < 0
        th_l = -26.0 * s
        th_r =  26.0 * s
        sh_l = max(2.0, 34.0 * max(0.0, c) + 8.0 * max(0.0, -s))
        sh_r = max(2.0, 34.0 * max(0.0, -c) + 8.0 * max(0.0, s))
        ft_l = -12.0 * s + 8.0 * max(0.0, c)
        ft_r =  12.0 * s + 8.0 * max(0.0, -c)
        # Opposite arm swing! Right arm forward when Left leg forward (s > 0)
        ua_l =  22.0 * s
        ua_r = -22.0 * s
        la_l = -14.0 - 12.0 * max(0.0, -s)
        la_r = -14.0 - 12.0 * max(0.0, s)

        walk_kf[f] = {
            "Pelvis":     ((0.0, 0.0, bounce), (2.5, 5.5 * s, 2.8 * c)),
            "Spine":      (None, (3.0, -3.5 * s, -2.0 * c)),
            "Chest":      (None, (2.0, -6.5 * s, -1.5 * c)),
            "Head":       (None, (-3.0, 3.0 * s, 0.0)),
            "Thigh_L":    (None, (th_l, 0.0, 0.0)),
            "Shin_L":     (None, (sh_l, 0.0, 0.0)),
            "Foot_L":     (None, (ft_l, 0.0, 0.0)),
            "Thigh_R":    (None, (th_r, 0.0, 0.0)),
            "Shin_R":     (None, (sh_r, 0.0, 0.0)),
            "Foot_R":     (None, (ft_r, 0.0, 0.0)),
            "UpperArm_L": (None, (ua_l, 0.0, 4.0)),
            "LowerArm_L": (None, (la_l, 0.0, 0.0)),
            "UpperArm_R": (None, (ua_r, 0.0, -4.0)),
            "LowerArm_R": (None, (la_r, 0.0, 0.0)),
        }
    bake_clip("Walk", walk_kf)

    # 3. Flee (20 frames = 0.67s urgent forward-leaning jog with bent pumping arms!)
    flee_kf: Dict[int, Dict] = {}
    for f in range(0, 21, 2):
        ph = (f / 20.0) * math.tau
        s = math.sin(ph)
        c = math.cos(ph)
        bounce = -0.048 * abs(s) + 0.025
        th_l = -46.0 * s - 8.0
        th_r =  46.0 * s - 8.0
        sh_l = max(8.0, 62.0 * max(0.0, c) + 20.0 * max(0.0, -s))
        sh_r = max(8.0, 62.0 * max(0.0, -c) + 20.0 * max(0.0, s))
        ua_l =  42.0 * s - 6.0
        ua_r = -42.0 * s - 6.0
        flee_kf[f] = {
            "Pelvis":     ((0.0, 0.0, bounce), (10.0, 9.0 * s, 3.5 * c)),
            "Spine":      (None, (10.0, -6.0 * s, -2.5 * c)),
            "Chest":      (None, (8.0, -10.0 * s, 0.0)),
            "Head":       (None, (-14.0, 5.0 * s, 0.0)),
            "Thigh_L":    (None, (th_l, 0.0, 0.0)),
            "Shin_L":     (None, (sh_l, 0.0, 0.0)),
            "Foot_L":     (None, (-14.0 * s, 0.0, 0.0)),
            "Thigh_R":    (None, (th_r, 0.0, 0.0)),
            "Shin_R":     (None, (sh_r, 0.0, 0.0)),
            "Foot_R":     (None, (14.0 * s, 0.0, 0.0)),
            "UpperArm_L": (None, (ua_l, 0.0, 10.0)),
            "LowerArm_L": (None, (-72.0 - 14.0 * max(0.0, -s), 0.0, 0.0)),
            "UpperArm_R": (None, (ua_r, 0.0, -10.0)),
            "LowerArm_R": (None, (-72.0 - 14.0 * max(0.0, s), 0.0, 0.0)),
        }
    bake_clip("Flee", flee_kf)

    # 4. Spectate (60 frames = 2.0s loop): leaning forward excitedly watching battle + animated arm cheer!
    spec_kf: Dict[int, Dict] = {}
    for f in (0, 10, 20, 30, 40, 50, 60):
        ph = (f / 60.0) * math.tau
        s = math.sin(ph)
        cheer = max(0.0, math.sin((f / 60.0) * math.tau - 0.6))  # peaks around f=25..40
        spec_kf[f] = {
            "Pelvis":     ((0.0, 0.0, -0.015 + 0.022 * abs(math.sin(ph * 2.0))), (5.0, 4.0 * s, 2.0 * s)),
            "Spine":      (None, (7.0 + 3.0 * cheer, 0.0, -1.5 * s)),
            "Chest":      (None, (5.0 - 2.0 * cheer, -5.0 * s, 0.0)),
            "Head":       (None, (-8.0 - 5.0 * cheer, 8.0 * s, 2.5 * cheer)),
            "Thigh_L":    (None, (-8.0, 0.0, 3.0)),
            "Shin_L":     (None, (12.0, 0.0, 0.0)),
            "Thigh_R":    (None, (6.0, 0.0, -3.0)),
            "Shin_R":     (None, (10.0, 0.0, 0.0)),
            "UpperArm_L": (None, (-26.0 - 15.0 * cheer, 0.0, 12.0)),
            "LowerArm_L": (None, (-44.0 - 16.0 * cheer, 0.0, 0.0)),
            "UpperArm_R": (None, (-28.0 - 102.0 * cheer, 0.0, -14.0 - 18.0 * cheer)),
            "LowerArm_R": (None, (-38.0 - 28.0 * cheer, 0.0, 0.0)),
        }
    bake_clip("Spectate", spec_kf)

    reset_pose()
    bpy.context.view_layer.update()
    info = export_glb([arm_obj, mesh_obj], out_glb, animated=True)
    info["bones"] = len(bone_defs)
    info["animations"] = ["Idle", "Walk", "Flee", "Spectate"]
    return arm_obj, mesh_obj, info


# ---------------------------------------------------------------------------
# PART 4: Texture Contact Sheet Composer (05_pbr_textures_sheet.png)
# ---------------------------------------------------------------------------

def render_textures_contact_sheet(textures_out: Path, out_png: Path) -> None:
    """Compose a 5x2 (10-tile) crisp contact sheet showing all 6 ground/stone + 4 NYC facade albedos."""
    names = [
        "plaza_granite_albedo.png",
        "park_grass_albedo.png",
        "nyc_asphalt_albedo.png",
        "sidewalk_concrete_albedo.png",
        "roof_tar_gravel_albedo.png",
        "limestone_marble_albedo.png",
        "brownstone_facade_albedo.png",
        "soho_cast_iron_facade_albedo.png",
        "limestone_civic_facade_albedo.png",
        "modern_midrise_facade_albedo.png",
    ]
    tile = 320
    pad = 12
    cols, rows = 5, 2
    sheet_w = cols * tile + (cols + 1) * pad
    sheet_h = rows * tile + (rows + 1) * pad
    canvas = np.full((sheet_h, sheet_w, 3), 0.14, dtype=np.float32)

    for idx, fname in enumerate(names):
        p = textures_out / fname
        if not p.exists():
            continue
        arr = load_png_raw(p, target_size=tile)[..., :3]
        r_i = idx // cols
        c_i = idx % cols
        y0 = pad + r_i * (tile + pad)
        x0 = pad + c_i * (tile + pad)
        canvas[y0:y0 + tile, x0:x0 + tile] = arr

    save_png_raw(out_png, canvas, has_alpha=False)
    print(f"  [preview] Saved {out_png}")


# ---------------------------------------------------------------------------
# Main Orchestrator
# ---------------------------------------------------------------------------

def main() -> int:
    # Extract args after '--' if running under Blender
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1:]
    else:
        argv = []

    parser = argparse.ArgumentParser(description="Build NYC 3D GLBs and PBR textures via Blender 5.2.")
    parser.add_argument("--cache-dir", type=Path, default=DEFAULT_CACHE_DIR)
    parser.add_argument("--textures-out", type=Path, default=DEFAULT_TEXTURES_OUT)
    parser.add_argument("--props-out", type=Path, default=DEFAULT_PROPS_OUT)
    parser.add_argument("--char-out", type=Path, default=DEFAULT_CHAR_OUT)
    parser.add_argument("--previews-out", type=Path, default=DEFAULT_PREVIEWS_OUT)
    parser.add_argument(
        "--only",
        choices=["all", "textures", "landmarks", "props", "trees", "pedestrian"],
        default="all",
    )
    args = parser.parse_args(argv)

    t0 = time.perf_counter()
    cache_dir = args.cache_dir.resolve()
    textures_out = args.textures_out.resolve()
    props_out = args.props_out.resolve()
    char_out = args.char_out.resolve()
    previews_out = args.previews_out.resolve()

    report: Dict[str, object] = {"textures": {}, "props": {}, "characters": {}}

    # 1. Textures (ground calibration + 4 baked NYC facades + 05_pbr_textures_sheet.png)
    if args.only in ("all", "textures"):
        report["textures"] = build_all_textures(cache_dir, textures_out)
        render_textures_contact_sheet(textures_out, previews_out / "05_pbr_textures_sheet.png")

    # Prepare supporting packed textures for 3D GLBs
    if args.only in ("all", "landmarks", "props", "trees", "pedestrian"):
        tex = build_pedestrian_textures(cache_dir)
    else:
        tex = {}

    # 2. Hero Landmarks (Arch + Fountain) -> 01_landmarks_arch_fountain.png
    if args.only in ("all", "landmarks"):
        print("[landmarks] Building Washington Square Arch & Fountain...")
        clear_scene()
        arch_obj, arch_meta = build_washington_square_arch(tex)
        a_info = export_glb([arch_obj], props_out / "washington_square_arch.glb")
        a_info.update(arch_meta)
        report["props"]["washington_square_arch.glb"] = a_info

        fountain_obj = build_washington_square_fountain(tex)
        f_info = export_glb([fountain_obj], props_out / "washington_square_fountain.glb")
        report["props"]["washington_square_fountain.glb"] = f_info

        render_contact_sheet(
            [
                ("Arch Front", [arch_obj], Vector((0.36, -0.92, 0.22)), None),
                ("Arch Vault", [arch_obj], Vector((0.72, -0.68, 0.14)), None),
                ("Fountain 3/4", [fountain_obj], Vector((0.65, -0.65, 0.42)), None),
                ("Fountain Close", [fountain_obj], Vector((0.15, -0.94, 0.30)), None),
            ],
            previews_out / "01_landmarks_arch_fountain.png",
            cols=2,
            rows=2,
            tile_w=512,
            tile_h=512,
        )

    # 3. Street Props & Yellow Cab -> 02_street_props_and_cab.png
    if args.only in ("all", "props"):
        print("[props] Building NYC Street Props & Iconic Yellow Cab...")
        clear_scene()
        side_tex, sign_tex = build_taxi_textures(cache_dir)

        hydrant = build_nyc_dep_hydrant(tex)
        report["props"]["nyc_dep_hydrant.glb"] = export_glb([hydrant], props_out / "nyc_dep_hydrant.glb")

        lamp = build_nyc_cast_iron_lamp(tex)
        report["props"]["nyc_cast_iron_lamp.glb"] = export_glb([lamp], props_out / "nyc_cast_iron_lamp.glb")

        bench = build_nyc_park_bench(tex)
        report["props"]["nyc_park_bench.glb"] = export_glb([bench], props_out / "nyc_park_bench.glb")

        planter = build_nyc_stone_planter(tex)
        report["props"]["nyc_stone_planter.glb"] = export_glb([planter], props_out / "nyc_stone_planter.glb")

        bell = build_nyc_bronze_bell_pylon(tex)
        report["props"]["nyc_bronze_bell_pylon.glb"] = export_glb([bell], props_out / "nyc_bronze_bell_pylon.glb")

        cab = build_nyc_yellow_cab(tex, side_tex, sign_tex)
        report["props"]["nyc_yellow_cab.glb"] = export_glb([cab], props_out / "nyc_yellow_cab.glb")

        render_contact_sheet(
            [
                ("Hydrant", [hydrant], Vector((0.55, -0.80, 0.32)), None),
                ("Lamp", [lamp], Vector((0.45, -0.86, 0.24)), None),
                ("Bench", [bench], Vector((0.62, -0.74, 0.32)), None),
                ("Planter", [planter], Vector((0.58, -0.76, 0.42)), None),
                ("Bell Pylon", [bell], Vector((0.46, -0.86, 0.24)), None),
                ("Yellow Cab", [cab], Vector((0.68, -0.68, 0.28)), None),
            ],
            previews_out / "02_street_props_and_cab.png",
            cols=3,
            rows=2,
            tile_w=460,
            tile_h=460,
        )

    # 4. Branching Leafy Urban NYC Trees -> 03_branching_trees.png
    if args.only in ("all", "trees"):
        print("[trees] Building Branching Leafy Urban NYC Trees A & B...")
        clear_scene()
        leaf_rgba, leaf_nrm = build_leaf_cluster_textures(cache_dir)

        tree_a = build_nyc_leafy_tree("NYCLeafyTreeA", tex, leaf_rgba, leaf_nrm, total_height=7.5, crown_spread=5.4, seed=101)
        report["props"]["nyc_leafy_tree_a.glb"] = export_glb([tree_a], props_out / "nyc_leafy_tree_a.glb")

        tree_b = build_nyc_leafy_tree("NYCLeafyTreeB", tex, leaf_rgba, leaf_nrm, total_height=9.0, crown_spread=6.5, seed=207)
        report["props"]["nyc_leafy_tree_b.glb"] = export_glb([tree_b], props_out / "nyc_leafy_tree_b.glb")

        render_contact_sheet(
            [
                ("Tree A Hero", [tree_a], Vector((0.55, -0.82, 0.16)), None),
                ("Tree A Canopy Under", [tree_a], Vector((-0.78, -0.60, -0.05)), None),
                ("Tree B Hero", [tree_b], Vector((0.52, -0.84, 0.18)), None),
                ("Tree B Side", [tree_b], Vector((-0.82, 0.55, 0.12)), None),
            ],
            previews_out / "03_branching_trees.png",
            cols=2,
            rows=2,
            tile_w=512,
            tile_h=512,
            bg_color=(0.48, 0.62, 0.78),  # sunlit sky blue so alpha-cutout leafy crown silhouettes pop!
        )

    # 5. Rigged, Skinned, Animated 3D Human Pedestrian -> 04_rigged_pedestrian.png
    if args.only in ("all", "pedestrian"):
        print("[pedestrian] Building Rigged 3D Human Pedestrian (19 bones, Idle/Walk/Flee/Spectate)...")
        arm_obj, ped_mesh, ped_info = build_nyc_pedestrian(tex, char_out / "nyc_pedestrian.glb")
        report["characters"]["nyc_pedestrian.glb"] = ped_info

        def set_pose_from_clip(clip_name: str, frame: int) -> None:
            act = bpy.data.actions.get(clip_name)
            if act is not None:
                arm_obj.animation_data.use_nla = False
                arm_obj.animation_data.action = act
                if act.slots:
                    arm_obj.animation_data.action_slot = act.slots[0]
                bpy.context.scene.frame_set(frame)

        def set_rest_pose() -> None:
            arm_obj.animation_data.use_nla = False
            arm_obj.animation_data.action = None
            for pb in arm_obj.pose.bones:
                pb.location = (0, 0, 0)
                pb.rotation_euler = (0, 0, 0)

        render_contact_sheet(
            [
                ("Front Rest", [ped_mesh], Vector((0.02, -1.0, 0.08)), set_rest_pose),
                ("Hero 3/4 Rest", [ped_mesh], Vector((0.58, -0.80, 0.12)), set_rest_pose),
                ("Walk Stride Pose", [ped_mesh], Vector((0.76, -0.64, 0.10)), lambda: set_pose_from_clip("Walk", 8)),
                ("Spectate Cheer Pose", [ped_mesh], Vector((0.46, -0.88, 0.12)), lambda: set_pose_from_clip("Spectate", 30)),
            ],
            previews_out / "04_rigged_pedestrian.png",
            cols=2,
            rows=2,
            tile_w=480,
            tile_h=480,
        )

    dt = time.perf_counter() - t0
    print(f"[build_nyc_assets] Finished (--only {args.only}) in {dt:.1f}s")
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
