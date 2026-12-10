#!/usr/bin/env python3
"""
SCANMON Towering Everyday-Object Kaiju Raid Bosses (Blender 5.2.3 LTS)
===============================================================================
Constructs, skins, animates, validates (6 QA gates via true GLB round-trip
re-import), renders a crisp 2048x2048 2x2 EEVEE hero contact sheet with a
1.72 m Human Trainer scale reference beside each boss, writes
`tools/creature-lab/outputs/bosses/bosses_qa_report.json`, exports all 4 GLBs
to `tools/creature-lab/outputs/bosses/`, and copies them byte-identically
(SHA-256 verified) to `client/godot-app/assets/creatures/bosses/`.

Boss Lineup (Native Exported glTF Height 12.0–13.0 m, Grounded at y = 0.000 m):
  1. `boss_nyc_boiler_hydrant.glb` - BOILER-HYDRANT LEVIATHAN (NYC, 12.0 m)
       Weakpoints: `Weakpoint_1_SteamValve`, `Weakpoint_2_BoilerCore`
  2. `boss_tokyo_jihanki_rex.glb` - JIHANKI-REX (Tokyo, 13.0 m)
       Weakpoints: `Weakpoint_1_DrinkBay`, `Weakpoint_2_CoinCore`
  3. `boss_london_chrono_box.glb` - CHRONO-BOX SOVEREIGN (London, 12.2 m)
       Weakpoints: `Weakpoint_1_OpalCrown`, `Weakpoint_2_ClockCore`
  4. `boss_seoul_ampstack_kaiju.glb` - AMPSTACK-KAIJU (Seoul, 12.2 m)
       Weakpoints: `Weakpoint_1_Subwoofer`, `Weakpoint_2_CassetteCore`

Skeleton (10 bones):
  Root, Pelvis, Torso, Head, Arm_L, Arm_R, Leg_L, Leg_R, Weakpoint_1, Weakpoint_2

NLA Animation Clips (5 clips exported per GLB):
  Idle_Loom, Telegraph_Slam, Shockwave_Roar, Stagger_Reeling, Weakpoint_Break

Usage:
  /opt/homebrew/bin/blender --background --python-exit-code 1 --python \
      tools/creature-lab/scripts/build_kaiju_bosses.py
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import shutil
import struct
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import bpy
import bmesh
import numpy as np
from mathutils import Euler, Matrix, Vector


# =============================================================================
# CONSTANTS & FROZEN QA THRESHOLDS
# =============================================================================

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
OUT_DIR = REPO_ROOT / "tools" / "creature-lab" / "outputs" / "bosses"
GODOT_BOSSES_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "creatures" / "bosses"

CONTACT_SHEET_PATH = OUT_DIR / "bosses_turnaround_sheet.png"
QA_REPORT_PATH = OUT_DIR / "bosses_qa_report.json"

REQUIRED_BONES: Tuple[str, ...] = (
    "Root",
    "Pelvis",
    "Torso",
    "Head",
    "Arm_L",
    "Arm_R",
    "Leg_L",
    "Leg_R",
    "Weakpoint_1",
    "Weakpoint_2",
)

REQUIRED_ANIMATIONS: Tuple[str, ...] = (
    "Idle_Loom",
    "Telegraph_Slam",
    "Shockwave_Roar",
    "Stagger_Reeling",
    "Weakpoint_Break",
)

MAX_TRIS_PER_BOSS = 18_000
MIN_TRIS_PER_BOSS = 3_500
MAX_GLB_BYTES = 1_800_000  # Strict <= 1.8 MB (under both 1.8e6 and 1.8 MiB)
MIN_HEIGHT_M = 11.5
MAX_HEIGHT_M = 13.5
GROUND_TOL_M = 0.025  # <= 25 mm tolerance (target exact 0.000 m)
HUMAN_REF_HEIGHT_M = 1.72


def clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, float(v)))


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


# =============================================================================
# PURE-NUMPY PROCEDURAL TEXTURE & LABEL RASTERIZER (ZERO EXTERNAL DEPS)
# =============================================================================

# Crisp 5x7 uppercase bitmap font (row 0 = top)
FONT_5X7: Dict[str, Tuple[str, ...]] = {
    "A": ("01110", "10001", "10001", "11111", "10001", "10001", "10001"),
    "B": ("11110", "10001", "10001", "11110", "10001", "10001", "11110"),
    "C": ("01111", "10000", "10000", "10000", "10000", "10000", "01111"),
    "D": ("11110", "10001", "10001", "10001", "10001", "10001", "11110"),
    "E": ("11111", "10000", "10000", "11110", "10000", "10000", "11111"),
    "F": ("11111", "10000", "10000", "11110", "10000", "10000", "10000"),
    "G": ("01111", "10000", "10000", "10111", "10001", "10001", "01111"),
    "H": ("10001", "10001", "10001", "11111", "10001", "10001", "10001"),
    "I": ("11111", "00100", "00100", "00100", "00100", "00100", "11111"),
    "J": ("00111", "00010", "00010", "00010", "10010", "10010", "01100"),
    "K": ("10001", "10010", "10100", "11000", "10100", "10010", "10001"),
    "L": ("10000", "10000", "10000", "10000", "10000", "10000", "11111"),
    "M": ("10001", "11011", "10101", "10101", "10001", "10001", "10001"),
    "N": ("10001", "11001", "10101", "10011", "10001", "10001", "10001"),
    "O": ("01110", "10001", "10001", "10001", "10001", "10001", "01110"),
    "P": ("11110", "10001", "10001", "11110", "10000", "10000", "10000"),
    "Q": ("01110", "10001", "10001", "10001", "10101", "10010", "01101"),
    "R": ("11110", "10001", "10001", "11110", "10100", "10010", "10001"),
    "S": ("01111", "10000", "10000", "01110", "00001", "00001", "11110"),
    "T": ("11111", "00100", "00100", "00100", "00100", "00100", "00100"),
    "U": ("10001", "10001", "10001", "10001", "10001", "10001", "01110"),
    "V": ("10001", "10001", "10001", "10001", "10001", "01010", "00100"),
    "W": ("10001", "10001", "10001", "10101", "10101", "11011", "10001"),
    "X": ("10001", "10001", "01010", "00100", "01010", "10001", "10001"),
    "Y": ("10001", "10001", "01010", "00100", "00100", "00100", "00100"),
    "Z": ("11111", "00001", "00010", "00100", "01000", "10000", "11111"),
    "0": ("01110", "10011", "10101", "10101", "11001", "10001", "01110"),
    "1": ("00100", "01100", "00100", "00100", "00100", "00100", "01110"),
    "2": ("01110", "10001", "00001", "00110", "01000", "10000", "11111"),
    "3": ("11110", "00001", "00001", "01110", "00001", "00001", "11110"),
    "4": ("00010", "00110", "01010", "10010", "11111", "00010", "00010"),
    "5": ("11111", "10000", "11110", "00001", "00001", "10001", "01110"),
    "6": ("01110", "10000", "11110", "10001", "10001", "10001", "01110"),
    "7": ("11111", "00001", "00010", "00100", "01000", "01000", "01000"),
    "8": ("01110", "10001", "10001", "01110", "10001", "10001", "01110"),
    "9": ("01110", "10001", "10001", "01111", "00001", "00010", "01100"),
    "-": ("00000", "00000", "00000", "11111", "00000", "00000", "00000"),
    "+": ("00000", "00100", "00100", "11111", "00100", "00100", "00000"),
    ",": ("00000", "00000", "00000", "00000", "00110", "00100", "01000"),
    ".": ("00000", "00000", "00000", "00000", "00000", "01100", "01100"),
    ":": ("00000", "00100", "00100", "00000", "00100", "00100", "00000"),
    "|": ("00100", "00100", "00100", "00100", "00100", "00100", "00100"),
    "/": ("00001", "00010", "00010", "00100", "01000", "01000", "10000"),
    "¥": ("10001", "01010", "00100", "11111", "00100", "11111", "00100"),
    " ": ("00000", "00000", "00000", "00000", "00000", "00000", "00000"),
}


class TexCanvas:
    """Top-down pixel canvas (y=0 at top) convertible to Blender bottom-up RGBA Image."""

    def __init__(self, width: int, height: int, bg: Tuple[float, float, float, float]) -> None:
        self.w = width
        self.h = height
        self.buf = np.empty((height, width, 4), dtype=np.float32)
        self.buf[:, :, 0] = bg[0]
        self.buf[:, :, 1] = bg[1]
        self.buf[:, :, 2] = bg[2]
        self.buf[:, :, 3] = bg[3]

    def fill_rect(self, x0: int, y0: int, x1: int, y1: int, col: Tuple[float, float, float, float]) -> None:
        xa = max(0, min(self.w, int(x0)))
        xb = max(0, min(self.w, int(x1)))
        ya = max(0, min(self.h, int(y0)))
        yb = max(0, min(self.h, int(y1)))
        if xb <= xa or yb <= ya:
            return
        alpha = float(col[3])
        if alpha >= 0.999:
            self.buf[ya:yb, xa:xb, :3] = col[:3]
            self.buf[ya:yb, xa:xb, 3] = 1.0
        else:
            src = np.array(col[:3], dtype=np.float32)
            self.buf[ya:yb, xa:xb, :3] = self.buf[ya:yb, xa:xb, :3] * (1.0 - alpha) + src * alpha

    def stroke_rect(self, x0: int, y0: int, x1: int, y1: int, thick: int, col: Tuple[float, float, float, float]) -> None:
        self.fill_rect(x0, y0, x1, y0 + thick, col)
        self.fill_rect(x0, y1 - thick, x1, y1, col)
        self.fill_rect(x0, y0, x0 + thick, y1, col)
        self.fill_rect(x1 - thick, y0, x1, y1, col)

    def fill_circle(self, cx: float, cy: float, r: float, col: Tuple[float, float, float, float]) -> None:
        yy, xx = np.ogrid[: self.h, : self.w]
        dist2 = (xx - cx) ** 2 + (yy - cy) ** 2
        mask = dist2 <= r * r
        self.buf[mask, :3] = col[:3]
        self.buf[mask, 3] = 1.0

    def fill_ring(
        self,
        cx: float,
        cy: float,
        r_inner: float,
        r_outer: float,
        col: Tuple[float, float, float, float],
        ang_start_deg: Optional[float] = None,
        ang_end_deg: Optional[float] = None,
    ) -> None:
        yy, xx = np.ogrid[: self.h, : self.w]
        dx = xx - cx
        dy = yy - cy
        dist2 = dx * dx + dy * dy
        mask = (dist2 >= r_inner * r_inner) & (dist2 <= r_outer * r_outer)
        if ang_start_deg is not None and ang_end_deg is not None:
            ang = np.degrees(np.arctan2(dy, dx))
            # Normalize to [0, 360)
            ang = (ang + 360.0) % 360.0
            a0 = ang_start_deg % 360.0
            a1 = ang_end_deg % 360.0
            if a0 <= a1:
                mask &= (ang >= a0) & (ang <= a1)
            else:
                mask &= (ang >= a0) | (ang <= a1)
        self.buf[mask, :3] = col[:3]
        self.buf[mask, 3] = 1.0

    def draw_line(
        self,
        x0: float,
        y0: float,
        x1: float,
        y1: float,
        thickness: float,
        col: Tuple[float, float, float, float],
    ) -> None:
        steps = max(2, int(math.hypot(x1 - x0, y1 - y0) * 1.6))
        rad = max(0.8, thickness * 0.5)
        for i in range(steps + 1):
            t = i / steps
            px = x0 + (x1 - x0) * t
            py = y0 + (y1 - y0) * t
            xa = max(0, int(px - rad - 1))
            xb = min(self.w, int(px + rad + 2))
            ya = max(0, int(py - rad - 1))
            yb = min(self.h, int(py + rad + 2))
            if xb <= xa or yb <= ya:
                continue
            yy, xx = np.ogrid[ya:yb, xa:xb]
            m = (xx - px) ** 2 + (yy - py) ** 2 <= rad * rad
            sub = self.buf[ya:yb, xa:xb]
            sub[m, :3] = col[:3]
            sub[m, 3] = 1.0

    def draw_text(
        self,
        text: str,
        x: int,
        y: int,
        scale: int,
        col: Tuple[float, float, float, float],
        spacing: int = 1,
        center_x: bool = False,
    ) -> None:
        s = text.upper()
        char_w = (5 + spacing) * scale
        total_w = len(s) * char_w - spacing * scale
        cx = int(x - total_w * 0.5) if center_x else int(x)
        for ch in s:
            glyph = FONT_5X7.get(ch, FONT_5X7[" "])
            for row_i, row_str in enumerate(glyph):
                for col_i, bit in enumerate(row_str):
                    if bit == "1":
                        self.fill_rect(
                            cx + col_i * scale,
                            y + row_i * scale,
                            cx + (col_i + 1) * scale,
                            y + (row_i + 1) * scale,
                            col,
                        )
            cx += char_w

    def to_blender_image(self, name: str) -> bpy.types.Image:
        """Create a packed Blender image (bottom-up pixel layout) for glTF embedding."""
        img = bpy.data.images.new(name, width=self.w, height=self.h, alpha=True)
        # Flip vertically so row 0 is top of UV (v=1)
        flipped = np.ascontiguousarray(self.buf[::-1, :, :], dtype=np.float32)
        img.pixels.foreach_set(flipped.ravel())
        img.pack()
        return img


def draw_text_on_bottom_up_buffer(
    buf_bottom_up: np.ndarray,
    text: str,
    x_left: int,
    y_from_top: int,
    scale: int,
    col: Tuple[float, float, float],
    bg_pad: Optional[Tuple[int, int, Tuple[float, float, float, float]]] = None,
) -> None:
    """Stamp crisp text directly onto a Blender bottom-up float32 RGBA image buffer."""
    h, w, _ = buf_bottom_up.shape
    s = text.upper()
    char_w = 6 * scale
    tw = len(s) * char_w - scale
    th = 7 * scale
    if bg_pad is not None:
        px, py, bcol = bg_pad
        ya_top = max(0, y_from_top - py)
        yb_top = min(h, y_from_top + th + py)
        xa = max(0, x_left - px)
        xb = min(w, x_left + tw + px)
        y0_bu = h - yb_top
        y1_bu = h - ya_top
        a = bcol[3]
        buf_bottom_up[y0_bu:y1_bu, xa:xb, :3] = (
            buf_bottom_up[y0_bu:y1_bu, xa:xb, :3] * (1.0 - a)
            + np.array(bcol[:3], dtype=np.float32) * a
        )
    cx = x_left
    for ch in s:
        glyph = FONT_5X7.get(ch, FONT_5X7[" "])
        for row_i, row_str in enumerate(glyph):
            for col_i, bit in enumerate(row_str):
                if bit == "1":
                    xa = max(0, cx + col_i * scale)
                    xb = min(w, cx + (col_i + 1) * scale)
                    yt0 = max(0, y_from_top + row_i * scale)
                    yt1 = min(h, y_from_top + (row_i + 1) * scale)
                    buf_bottom_up[h - yt1 : h - yt0, xa:xb, :3] = col
                    buf_bottom_up[h - yt1 : h - yt0, xa:xb, 3] = 1.0
        cx += char_w


# --- Bespoke Procedural Graphic Textures (Tiny, Crisp, Embedded in GLB) ---

def build_tex_pressure_gauge() -> bpy.types.Image:
    """Crisp amber-glowing NYC boiler pressure gauge dial with vivid redline & thick dark needle."""
    c = TexCanvas(256, 256, (0.28, 0.16, 0.04, 1.0))
    # Outer bronze bezel shadow & glowing warm-amber dial face
    c.fill_circle(128, 128, 124, (0.18, 0.10, 0.02, 1.0))
    c.fill_circle(128, 128, 114, (0.96, 0.70, 0.24, 1.0))
    c.fill_circle(128, 128, 96, (1.00, 0.84, 0.44, 1.0))
    # Bold crimson danger arc & amber caution arc
    c.fill_ring(128, 128, 78, 108, (0.86, 0.06, 0.03, 1.0), ang_start_deg=-40, ang_end_deg=48)
    c.fill_ring(128, 128, 78, 108, (0.96, 0.36, 0.02, 1.0), ang_start_deg=-115, ang_end_deg=-40)
    # 17 bold black radial dial ticks
    for i in range(17):
        ang_deg = 135.0 + (270.0 * i) / 16.0
        rad = math.radians(ang_deg)
        r0 = 66.0 if i % 4 == 0 else 80.0
        r1 = 108.0
        thick = 7.5 if i % 4 == 0 else 3.8
        c.draw_line(
            128 + r0 * math.cos(rad),
            128 + r0 * math.sin(rad),
            128 + r1 * math.cos(rad),
            128 + r1 * math.sin(rad),
            thick,
            (0.02, 0.01, 0.01, 1.0),
        )
    # Bold PSI lettering
    c.draw_text("PSI", 128, 166, scale=4, col=(0.03, 0.02, 0.01, 1.0), center_x=True)
    # Thick pitch-black dial needle buried deep in the redline!
    n_ang = math.radians(-16.0)
    c.draw_line(
        128 - 28 * math.cos(n_ang),
        128 - 28 * math.sin(n_ang),
        128 + 94 * math.cos(n_ang),
        128 + 94 * math.sin(n_ang),
        12.0,
        (0.02, 0.01, 0.01, 1.0),
    )
    c.fill_circle(128, 128, 22, (0.72, 0.06, 0.03, 1.0))
    c.fill_circle(128, 128, 10, (0.96, 0.72, 0.14, 1.0))
    return c.to_blender_image("Tex_PressureGauge")


def build_tex_jihanki_visor() -> bpy.types.Image:
    """High-contrast backlit electric-cyan Tokyo vending visor with digital ¥150 & optical eyes."""
    c = TexCanvas(256, 128, (0.008, 0.025, 0.055, 1.0))
    # Subtle cyber scanlines
    for y in range(6, 122, 8):
        c.fill_rect(8, y, 248, y + 2, (0.015, 0.10, 0.18, 1.0))
    # Vivid electric-cyan neon border frame
    c.stroke_rect(4, 4, 252, 124, 5, (0.02, 0.88, 1.0, 1.0))
    # Twin sharp angled electric-cyan kaiju optical eyes!
    c.fill_rect(18, 24, 82, 68, (0.02, 0.82, 1.0, 1.0))
    c.fill_rect(28, 34, 72, 58, (0.75, 0.98, 1.0, 1.0))
    c.fill_rect(174, 24, 238, 68, (0.02, 0.82, 1.0, 1.0))
    c.fill_rect(184, 34, 228, 58, (0.75, 0.98, 1.0, 1.0))
    # Central digital ¥150 amber-gold LED price readout
    c.fill_rect(90, 20, 166, 74, (0.01, 0.02, 0.04, 1.0))
    c.stroke_rect(90, 20, 166, 74, 3, (1.0, 0.66, 0.04, 1.0))
    c.draw_text("¥150", 128, 34, scale=3, col=(1.0, 0.78, 0.08, 1.0), center_x=True)
    # Bottom iconic COLD (blue) / HOT (red) glowing vending strip
    c.fill_rect(16, 84, 124, 112, (0.02, 0.42, 0.98, 1.0))
    c.fill_rect(132, 84, 240, 112, (0.96, 0.10, 0.08, 1.0))
    c.draw_text("COLD", 70, 91, scale=2, col=(0.98, 1.0, 1.0, 1.0), center_x=True)
    c.draw_text("HOT", 186, 91, scale=2, col=(1.0, 0.96, 0.90, 1.0), center_x=True)
    return c.to_blender_image("Tex_JihankiVisor")


def build_tex_jihanki_neon_fin() -> bpy.types.Image:
    """Shibuya rooftop vertical neon signage graphic for Jihanki-Rex antenna fins."""
    c = TexCanvas(128, 256, (0.012, 0.016, 0.042, 1.0))
    c.stroke_rect(4, 4, 124, 252, 7, (0.02, 0.88, 1.0, 1.0))
    c.stroke_rect(14, 14, 114, 242, 4, (1.0, 0.08, 0.52, 1.0))
    # High-contrast stylized vertical Japanese neon signage blocks
    glyph_y = [30, 84, 138, 192]
    cols = [
        (0.04, 0.92, 1.0, 1.0),
        (1.0, 0.12, 0.56, 1.0),
        (0.04, 0.92, 1.0, 1.0),
        (1.0, 0.74, 0.06, 1.0),
    ]
    for gy, col in zip(glyph_y, cols):
        c.fill_rect(26, gy, 102, gy + 11, col)
        c.fill_rect(42, gy + 17, 86, gy + 25, col)
        c.fill_rect(32, gy + 31, 96, gy + 40, col)
        c.fill_rect(57, gy, 71, gy + 40, col)
    return c.to_blender_image("Tex_JihankiNeonFin")


def build_tex_k6_telephone() -> bpy.types.Image:
    """Crisp illuminated warm-ivory K6 London telephone box 'TELEPHONE' opal glass."""
    c = TexCanvas(256, 64, (0.98, 0.88, 0.62, 1.0))
    c.stroke_rect(2, 2, 254, 62, 5, (0.48, 0.02, 0.03, 1.0))
    c.draw_text("TELEPHONE", 128, 17, scale=4, col=(0.42, 0.015, 0.025, 1.0), center_x=True)
    return c.to_blender_image("Tex_K6Telephone")


def build_tex_westminster_clock() -> bpy.types.Image:
    """Antique Westminster gilded brass pocket-watch clock dial with bold XII / III / VI / IX."""
    c = TexCanvas(256, 256, (0.96, 0.86, 0.58, 1.0))
    c.fill_circle(128, 128, 124, (0.62, 0.40, 0.08, 1.0))
    c.fill_circle(128, 128, 114, (0.98, 0.88, 0.60, 1.0))
    c.fill_ring(128, 128, 102, 112, (0.04, 0.03, 0.02, 1.0))
    c.fill_ring(128, 128, 64, 69, (0.58, 0.36, 0.08, 1.0))
    for i in range(60):
        ang = math.radians(i * 6.0 - 90.0)
        is_hr = (i % 5 == 0)
        r0 = 84.0 if is_hr else 96.0
        r1 = 104.0
        thick = 6.5 if is_hr else 2.2
        c.draw_line(
            128 + r0 * math.cos(ang),
            128 + r0 * math.sin(ang),
            128 + r1 * math.cos(ang),
            128 + r1 * math.sin(ang),
            thick,
            (0.03, 0.02, 0.01, 1.0),
        )
    c.draw_text("XII", 128, 34, scale=3, col=(0.04, 0.02, 0.01, 1.0), center_x=True)
    c.draw_text("VI", 128, 198, scale=3, col=(0.04, 0.02, 0.01, 1.0), center_x=True)
    c.draw_text("IX", 34, 118, scale=3, col=(0.04, 0.02, 0.01, 1.0), center_x=False)
    c.draw_text("III", 188, 118, scale=3, col=(0.04, 0.02, 0.01, 1.0), center_x=False)
    for deg, length, thick in ((-145.0, 58.0, 10.0), (-30.0, 82.0, 7.0)):
        rad = math.radians(deg)
        c.draw_line(128, 128, 128 + length * math.cos(rad), 128 + length * math.sin(rad), thick, (0.03, 0.02, 0.01, 1.0))
    c.fill_circle(128, 128, 14, (0.76, 0.50, 0.10, 1.0))
    return c.to_blender_image("Tex_WestminsterClock")


def build_tex_vu_meter() -> bpy.types.Image:
    """Glowing LED green-amber-red audio VU-meter spectrum visor for Ampstack-Kaiju."""
    c = TexCanvas(256, 128, (0.008, 0.008, 0.014, 1.0))
    c.stroke_rect(4, 4, 252, 124, 4, (0.82, 0.58, 0.14, 1.0))
    heights = [7, 9, 10, 8, 6, 9, 9, 6, 8, 10, 9, 7]
    col_w = 15
    gap_x = 5
    start_x = 12
    for ci, lv in enumerate(heights):
        x0 = start_x + ci * (col_w + gap_x)
        for seg in range(10):
            y1 = 114 - seg * 9
            y0 = y1 - 6
            if seg < lv:
                if seg < 5:
                    col = (0.04, 0.96, 0.24, 1.0)  # Saturated neon green
                elif seg < 8:
                    col = (1.0, 0.64, 0.02, 1.0)   # Saturated amber
                else:
                    col = (1.0, 0.08, 0.08, 1.0)   # Saturated peak red
            else:
                col = (0.04, 0.045, 0.06, 1.0)
            c.fill_rect(x0, y0, x0 + col_w, y1, col)
    c.draw_text("VU PEAK +6DB", 128, 10, scale=2, col=(1.0, 0.78, 0.22, 1.0), center_x=True)
    return c.to_blender_image("Tex_VUMeter")


def build_tex_amp_grille() -> bpy.types.Image:
    """Classic Marshall deep dark woven acoustic speaker grille cloth texture."""
    c = TexCanvas(128, 128, (0.03, 0.028, 0.026, 1.0))
    yy, xx = np.mgrid[:128, :128]
    diag1 = ((xx + yy) % 8 < 2).astype(np.float32)
    diag2 = ((xx - yy) % 8 < 2).astype(np.float32)
    weave = np.clip(diag1 * 0.55 + diag2 * 0.45, 0.0, 1.0)
    c.buf[:, :, 0] = 0.024 + 0.055 * weave
    c.buf[:, :, 1] = 0.022 + 0.048 * weave
    c.buf[:, :, 2] = 0.022 + 0.040 * weave
    c.buf[:, :, 3] = 1.0
    return c.to_blender_image("Tex_AmpGrille")


def build_tex_coin_price() -> bpy.types.Image:
    """Glowing digital ¥150 price display plate for Jihanki-Rex CoinCore weakpoint."""
    c = TexCanvas(128, 64, (0.01, 0.015, 0.025, 1.0))
    c.stroke_rect(3, 3, 125, 61, 4, (1.0, 0.62, 0.04, 1.0))
    c.draw_text("¥150", 64, 17, scale=4, col=(1.0, 0.76, 0.08, 1.0), center_x=True)
    return c.to_blender_image("Tex_CoinPrice")


# =============================================================================
# MATERIAL FACTORY (CLEAN BLENDER 5.2.3 LTS PRINCIPLED PBR + GLTF EMISSIVES)
# =============================================================================

def make_pbr_material(
    name: str,
    base_color: Tuple[float, float, float],
    metallic: float = 0.0,
    roughness: float = 0.45,
    emission_color: Optional[Tuple[float, float, float]] = None,
    emission_strength: float = 0.0,
    coat: float = 0.0,
    image: Optional[bpy.types.Image] = None,
    emissive_from_image: bool = False,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    if mat.node_tree is None:
        mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
    bsdf.inputs["Metallic"].default_value = clamp(metallic, 0.0, 1.0)
    bsdf.inputs["Roughness"].default_value = clamp(roughness, 0.04, 1.0)
    if "Coat Weight" in bsdf.inputs and coat > 0.0:
        bsdf.inputs["Coat Weight"].default_value = clamp(coat, 0.0, 1.0)
        bsdf.inputs["Coat Roughness"].default_value = 0.12

    if image is not None:
        tex_node = nt.nodes.new("ShaderNodeTexImage")
        tex_node.image = image
        tex_node.location = (-360, 260)
        nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Base Color"])
        if emissive_from_image and emission_strength > 0.0:
            nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = float(emission_strength)
    elif emission_color is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission_color, 1.0)
        bsdf.inputs["Emission Strength"].default_value = float(emission_strength)

    return mat


# =============================================================================
# SCULPTED MECHANICAL KAIJU BMESH BUILDER (ZERO RAW UNSHAPED PRIMITIVES!)
# =============================================================================

class KaijuMeshBuilder:
    """
    Accumulates rich, sculpted watertight mechanical sub-volumes into one BMesh,
    tracking per-face material slots, per-vertex mechanical bone weights, smooth
    shading flags, and clean UV0 coordinates (including exact planar UVs for
    gauges, dials, signs, and screens!).
    """

    def __init__(self, mat_palette: Dict[str, bpy.types.Material]) -> None:
        self.mat_palette = mat_palette
        self.mat_names: List[str] = []
        self.mat_to_idx: Dict[str, int] = {}
        self.bone_names: List[str] = list(REQUIRED_BONES)
        self.bone_to_idx: Dict[str, int] = {b: i for i, b in enumerate(self.bone_names)}

        self.bm = bmesh.new()
        self.uv_layer = self.bm.loops.layers.uv.new("UVMap")
        self.bone_layer = self.bm.verts.layers.int.new("bone_idx")

    def _get_mat_idx(self, mat_name: str) -> int:
        if mat_name not in self.mat_to_idx:
            assert mat_name in self.mat_palette, f"Unknown material '{mat_name}'"
            self.mat_to_idx[mat_name] = len(self.mat_names)
            self.mat_names.append(mat_name)
        return self.mat_to_idx[mat_name]

    def _merge_tmp(
        self,
        tmp: bmesh.types.BMesh,
        *,
        mat: str,
        bone: str,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        scale: Tuple[float, float, float] = (1.0, 1.0, 1.0),
        smooth: bool = False,
        uv_mode: str = "box",
        planar_bounds: Optional[Tuple[float, float, float, float]] = None,
    ) -> None:
        mat_idx = self._get_mat_idx(mat)
        b_idx = self.bone_to_idx[bone]

        # Compute local planar UVs BEFORE world transform if requested
        tmp_uv = tmp.loops.layers.uv.new("tmp_uv")
        tmp.verts.ensure_lookup_table()
        if uv_mode == "planar_y_front":
            # Front face facing -Y: u = x, v = z (normalized to local bbox or explicit bounds)
            xs = [v.co.x for v in tmp.verts]
            zs = [v.co.z for v in tmp.verts]
            x0, x1 = (planar_bounds[0], planar_bounds[1]) if planar_bounds else (min(xs), max(xs))
            z0, z1 = (planar_bounds[2], planar_bounds[3]) if planar_bounds else (min(zs), max(zs))
            dx = max(1e-5, x1 - x0)
            dz = max(1e-5, z1 - z0)
            for f in tmp.faces:
                for lp in f.loops:
                    u = clamp((lp.vert.co.x - x0) / dx, 0.0, 1.0)
                    v = clamp((lp.vert.co.z - z0) / dz, 0.0, 1.0)
                    lp[tmp_uv].uv = (u, v)
        elif uv_mode == "planar_x":
            ys = [v.co.y for v in tmp.verts]
            zs = [v.co.z for v in tmp.verts]
            y0, y1 = min(ys), max(ys)
            z0, z1 = min(zs), max(zs)
            dy = max(1e-5, y1 - y0)
            dz = max(1e-5, z1 - z0)
            for f in tmp.faces:
                for lp in f.loops:
                    u = clamp((lp.vert.co.y - y0) / dy, 0.0, 1.0)
                    v = clamp((lp.vert.co.z - z0) / dz, 0.0, 1.0)
                    lp[tmp_uv].uv = (u, v)
        elif uv_mode == "planar_z":
            xs = [v.co.x for v in tmp.verts]
            ys = [v.co.y for v in tmp.verts]
            x0, x1 = min(xs), max(xs)
            y0, y1 = min(ys), max(ys)
            dx = max(1e-5, x1 - x0)
            dy = max(1e-5, y1 - y0)
            for f in tmp.faces:
                for lp in f.loops:
                    u = clamp((lp.vert.co.x - x0) / dx, 0.0, 1.0)
                    v = clamp((lp.vert.co.y - y0) / dy, 0.0, 1.0)
                    lp[tmp_uv].uv = (u, v)
        else:
            # Clean triplanar box UV in [0.02, 0.98]
            xs = [v.co.x for v in tmp.verts]
            ys = [v.co.y for v in tmp.verts]
            zs = [v.co.z for v in tmp.verts]
            span = max(1e-4, max(max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs)))
            mx, my, mz = min(xs), min(ys), min(zs)
            for f in tmp.faces:
                n = f.normal
                ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
                for lp in f.loops:
                    co = lp.vert.co
                    if az >= ax and az >= ay:
                        u, v = (co.x - mx) / span, (co.y - my) / span
                    elif ay >= ax:
                        u, v = (co.x - mx) / span, (co.z - mz) / span
                    else:
                        u, v = (co.y - my) / span, (co.z - mz) / span
                    lp[tmp_uv].uv = (clamp(u, 0.0, 1.0), clamp(v, 0.0, 1.0))

        # Apply transform
        mat_s = Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0))
        mat_r = Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix().to_4x4()
        mat_t = Matrix.Translation(Vector(loc))
        xform = mat_t @ mat_r @ mat_s

        vert_map: Dict[bmesh.types.BMVert, bmesh.types.BMVert] = {}
        for v in tmp.verts:
            nv = self.bm.verts.new(xform @ v.co)
            nv[self.bone_layer] = b_idx
            vert_map[v] = nv

        for f in tmp.faces:
            try:
                nf = self.bm.faces.new([vert_map[v] for v in f.verts])
                nf.material_index = mat_idx
                nf.smooth = smooth
                for dst_lp, src_lp in zip(nf.loops, f.loops):
                    dst_lp[self.uv_layer].uv = src_lp[tmp_uv].uv
            except ValueError:
                pass

        tmp.free()

    # --- Sculpted Architectural / Mechanical Primitives ---

    def add_chamfered_block(
        self,
        size: Tuple[float, float, float],
        *,
        mat: str,
        bone: str,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        bevel_frac: float = 0.14,
        segments: int = 1,
        smooth: bool = False,
        uv_mode: str = "box",
    ) -> None:
        """Watertight beveled/chamfered mechanical block (never a raw 6-face cube)."""
        tmp = bmesh.new()
        bmesh.ops.create_cube(tmp, size=1.0)
        sx, sy, sz = size
        for v in tmp.verts:
            v.co.x *= sx
            v.co.y *= sy
            v.co.z *= sz
        bev = min(sx, sy, sz) * clamp(bevel_frac, 0.04, 0.34)
        bmesh.ops.bevel(
            tmp,
            geom=list(tmp.edges),
            offset=bev,
            segments=segments,
            profile=0.55,
            affect="EDGES",
            clamp_overlap=True,
        )
        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, mat=mat, bone=bone, loc=loc, rot_deg=rot_deg, smooth=smooth, uv_mode=uv_mode)

    def add_curved_hull_z(
        self,
        sections: Sequence[Tuple[float, float, float, float]],
        *,
        mat: str,
        bone: str,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        corner_r_frac: float = 0.18,
        corner_segs: int = 2,
        smooth: bool = False,
    ) -> None:
        """
        Loft a sculpted rounded-corner armor/cabinet hull along local Z.
        sections = [(z, half_x, half_y, y_offset), ...]
        """
        assert len(sections) >= 2
        tmp = bmesh.new()
        rings: List[List[bmesh.types.BMVert]] = []
        # Build rounded rectangle cross-section with 4 corners * (corner_segs+1) vertices
        for z, hx, hy, y_off in sections:
            cr = min(hx, hy) * clamp(corner_r_frac, 0.04, 0.42)
            ring: List[bmesh.types.BMVert] = []
            corners = [
                (hx - cr, hy - cr, 0.0, 90.0),
                (-hx + cr, hy - cr, 90.0, 180.0),
                (-hx + cr, -hy + cr, 180.0, 270.0),
                (hx - cr, -hy + cr, 270.0, 360.0),
            ]
            for cx, cy, a0, a1 in corners:
                for s in range(corner_segs + 1):
                    ang = math.radians(a0 + (a1 - a0) * (s / max(1, corner_segs)))
                    px = cx + cr * math.cos(ang)
                    py = cy + cr * math.sin(ang) + y_off
                    ring.append(tmp.verts.new((px, py, z)))
            rings.append(ring)

        n_ring = len(rings[0])
        for i in range(len(rings) - 1):
            r0, r1 = rings[i], rings[i + 1]
            for k in range(n_ring):
                kn = (k + 1) % n_ring
                tmp.faces.new((r0[k], r0[kn], r1[kn], r1[k]))

        # Clean fan endcaps
        c_bot = tmp.verts.new((0.0, sections[0][3], sections[0][0]))
        c_top = tmp.verts.new((0.0, sections[-1][3], sections[-1][0]))
        for k in range(n_ring):
            kn = (k + 1) % n_ring
            tmp.faces.new((rings[0][kn], rings[0][k], c_bot))
            tmp.faces.new((rings[-1][k], rings[-1][kn], c_top))

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, mat=mat, bone=bone, loc=loc, rot_deg=rot_deg, smooth=smooth)

    def add_lathe(
        self,
        profile_rz: Sequence[Tuple[float, float]],
        *,
        mat: str,
        bone: str,
        n_seg: int = 20,
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        scale: Tuple[float, float, float] = (1.0, 1.0, 1.0),
        flute_amp: float = 0.0,
        flute_freq: int = 12,
        smooth: bool = True,
        uv_mode: str = "box",
    ) -> None:
        """Revolve a custom (radius, z) profile into a sculpted watertight solid."""
        assert len(profile_rz) >= 2
        tmp = bmesh.new()
        rings: List[List[bmesh.types.BMVert]] = []
        for r, z in profile_rz:
            r_s = max(0.002, float(r))
            ring: List[bmesh.types.BMVert] = []
            for k in range(n_seg):
                ang = (2.0 * math.pi * k) / n_seg
                flute = 1.0 + flute_amp * math.cos(flute_freq * ang) if flute_amp != 0.0 else 1.0
                rr = r_s * flute
                ring.append(tmp.verts.new((rr * math.cos(ang), rr * math.sin(ang), float(z))))
            rings.append(ring)

        for i in range(len(rings) - 1):
            r0, r1 = rings[i], rings[i + 1]
            for k in range(n_seg):
                kn = (k + 1) % n_seg
                tmp.faces.new((r0[k], r0[kn], r1[kn], r1[k]))

        c0 = tmp.verts.new((0.0, 0.0, float(profile_rz[0][1])))
        c1 = tmp.verts.new((0.0, 0.0, float(profile_rz[-1][1])))
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            tmp.faces.new((rings[0][kn], rings[0][k], c0))
            tmp.faces.new((rings[-1][k], rings[-1][kn], c1))

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(
            tmp, mat=mat, bone=bone, loc=loc, rot_deg=rot_deg, scale=scale, smooth=smooth, uv_mode=uv_mode
        )

    def add_torus(
        self,
        major_r: float,
        minor_r: float,
        *,
        mat: str,
        bone: str,
        n_major: int = 24,
        n_minor: int = 10,
        plane: str = "XY",
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        smooth: bool = True,
    ) -> None:
        """Analytic watertight torus ring in XY, XZ, or YZ plane."""
        tmp = bmesh.new()
        rings: List[List[bmesh.types.BMVert]] = []
        for i in range(n_major):
            theta = (2.0 * math.pi * i) / n_major
            ct, st = math.cos(theta), math.sin(theta)
            ring: List[bmesh.types.BMVert] = []
            for j in range(n_minor):
                phi = (2.0 * math.pi * j) / n_minor
                cp, sp = math.cos(phi), math.sin(phi)
                rr = major_r + minor_r * cp
                px = rr * ct
                py = rr * st
                pz = minor_r * sp
                if plane == "XZ":
                    pt = Vector((px, pz, py))
                elif plane == "YZ":
                    pt = Vector((pz, px, py))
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
        self._merge_tmp(tmp, mat=mat, bone=bone, loc=loc, rot_deg=rot_deg, smooth=smooth)

    def add_pipe_path(
        self,
        points: Sequence[Tuple[float, float, float]],
        radius: float,
        *,
        mat: str,
        bone: str,
        n_seg: int = 10,
        smooth: bool = True,
    ) -> None:
        """Watertight swept cylindrical pipe/cable along an arbitrary 3D polyline."""
        assert len(points) >= 2
        pts = [Vector(p) for p in points]
        tmp = bmesh.new()
        rings: List[List[bmesh.types.BMVert]] = []

        prev_n = Vector((1.0, 0.0, 0.0))
        for i, p in enumerate(pts):
            if i == 0:
                tang = (pts[1] - pts[0]).normalized()
            elif i == len(pts) - 1:
                tang = (pts[-1] - pts[-2]).normalized()
            else:
                t0 = (pts[i] - pts[i - 1]).normalized()
                t1 = (pts[i + 1] - pts[i]).normalized()
                tang = (t0 + t1)
                tang = tang.normalized() if tang.length > 1e-5 else t0

            # Parallel-transport orthogonal frame
            if i == 0:
                ref = Vector((0.0, 0.0, 1.0)) if abs(tang.z) < 0.9 else Vector((1.0, 0.0, 0.0))
                n_vec = tang.cross(ref).normalized()
            else:
                n_vec = prev_n - tang * prev_n.dot(tang)
                if n_vec.length < 1e-5:
                    ref = Vector((0.0, 0.0, 1.0)) if abs(tang.z) < 0.9 else Vector((1.0, 0.0, 0.0))
                    n_vec = tang.cross(ref)
                n_vec.normalize()
            b_vec = tang.cross(n_vec).normalized()
            prev_n = n_vec

            ring: List[bmesh.types.BMVert] = []
            for k in range(n_seg):
                ang = (2.0 * math.pi * k) / n_seg
                offset = (n_vec * math.cos(ang) + b_vec * math.sin(ang)) * radius
                ring.append(tmp.verts.new(p + offset))
            rings.append(ring)

        for i in range(len(rings) - 1):
            r0, r1 = rings[i], rings[i + 1]
            for k in range(n_seg):
                kn = (k + 1) % n_seg
                tmp.faces.new((r0[k], r0[kn], r1[kn], r1[k]))

        c0 = tmp.verts.new(pts[0])
        c1 = tmp.verts.new(pts[-1])
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            tmp.faces.new((rings[0][kn], rings[0][k], c0))
            tmp.faces.new((rings[-1][k], rings[-1][kn], c1))

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, mat=mat, bone=bone, smooth=smooth)

    def add_gear(
        self,
        outer_r: float,
        root_r: float,
        inner_r: float,
        thickness: float,
        *,
        n_teeth: int = 14,
        n_spokes: int = 6,
        mat: str,
        bone: str,
        plane: str = "XZ",
        loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> None:
        """True sculpted toothed mechanical clockwork gear ring + spokes + central hub."""
        # Outer toothed rim
        tmp = bmesh.new()
        n_prof = n_teeth * 4
        half_t = thickness * 0.5
        rim_in = max(inner_r * 1.15, root_r * 0.72)

        def make_pt(r: float, ang: float, z: float) -> Vector:
            x, y = r * math.cos(ang), r * math.sin(ang)
            if plane == "XZ":
                return Vector((x, z, y))
            elif plane == "YZ":
                return Vector((z, x, y))
            return Vector((x, y, z))

        outer_f: List[bmesh.types.BMVert] = []
        outer_b: List[bmesh.types.BMVert] = []
        inner_f: List[bmesh.types.BMVert] = []
        inner_b: List[bmesh.types.BMVert] = []

        for i in range(n_teeth):
            base_ang = (2.0 * math.pi * i) / n_teeth
            step = (2.0 * math.pi) / n_teeth
            pts_ang_r = [
                (base_ang + 0.00 * step, root_r),
                (base_ang + 0.14 * step, outer_r),
                (base_ang + 0.44 * step, outer_r),
                (base_ang + 0.58 * step, root_r),
            ]
            for ang, rad in pts_ang_r:
                outer_f.append(tmp.verts.new(make_pt(rad, ang, -half_t)))
                outer_b.append(tmp.verts.new(make_pt(rad, ang, +half_t)))
                inner_f.append(tmp.verts.new(make_pt(rim_in, ang, -half_t)))
                inner_b.append(tmp.verts.new(make_pt(rim_in, ang, +half_t)))

        for k in range(n_prof):
            kn = (k + 1) % n_prof
            # Outer tooth surface
            tmp.faces.new((outer_f[k], outer_f[kn], outer_b[kn], outer_b[k]))
            # Inner cutout surface
            tmp.faces.new((inner_b[k], inner_b[kn], inner_f[kn], inner_f[k]))
            # Front & back annular faces
            tmp.faces.new((inner_f[k], inner_f[kn], outer_f[kn], outer_f[k]))
            tmp.faces.new((outer_b[k], outer_b[kn], inner_b[kn], inner_b[k]))

        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(tmp, mat=mat, bone=bone, loc=loc, rot_deg=rot_deg, smooth=False)

        # Spokes connecting inner hub to toothed rim
        spoke_len = rim_in * 1.05
        spoke_w = max(0.05, outer_r * 0.11)
        rot_m = Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix()
        loc_v = Vector(loc)
        for s in range(n_spokes):
            ang = (2.0 * math.pi * s) / n_spokes
            ang_deg = math.degrees(ang)
            if plane == "XZ":
                local_off = Vector((math.cos(ang) * spoke_len * 0.5, 0.0, math.sin(ang) * spoke_len * 0.5))
                s_rot = (rot_deg[0], rot_deg[1] - ang_deg, rot_deg[2])
                size = (spoke_len, thickness * 0.72, spoke_w)
            elif plane == "YZ":
                local_off = Vector((0.0, math.cos(ang) * spoke_len * 0.5, math.sin(ang) * spoke_len * 0.5))
                s_rot = (rot_deg[0] + ang_deg, rot_deg[1], rot_deg[2])
                size = (thickness * 0.72, spoke_len, spoke_w)
            else:
                local_off = Vector((math.cos(ang) * spoke_len * 0.5, math.sin(ang) * spoke_len * 0.5, 0.0))
                s_rot = (rot_deg[0], rot_deg[1], rot_deg[2] + ang_deg)
                size = (spoke_len, spoke_w, thickness * 0.72)
            w_pos = loc_v + rot_m @ local_off
            self.add_chamfered_block(
                size, mat=mat, bone=bone, loc=(w_pos.x, w_pos.y, w_pos.z), rot_deg=s_rot, bevel_frac=0.18
            )

        # Hub boss
        hub_rot = (90.0, 0.0, 0.0) if plane == "XZ" else ((0.0, 90.0, 0.0) if plane == "YZ" else (0.0, 0.0, 0.0))
        hub_r = max(inner_r, outer_r * 0.24)
        self.add_lathe(
            [
                (hub_r * 0.85, -thickness * 0.72),
                (hub_r, -thickness * 0.58),
                (hub_r, +thickness * 0.58),
                (hub_r * 0.85, +thickness * 0.72),
            ],
            mat=mat,
            bone=bone,
            n_seg=14,
            loc=loc,
            rot_deg=hub_rot,
            smooth=False,
        )

    def add_bolt_ring(
        self,
        center: Tuple[float, float, float],
        radius: float,
        n_bolts: int,
        bolt_r: float,
        bolt_h: float,
        *,
        mat: str,
        bone: str,
        axis: str = "Z",
        radial_out: bool = False,
    ) -> None:
        """Ring of crisp hexagonal bolt heads around a flange or collar."""
        cx, cy, cz = center
        for i in range(n_bolts):
            ang = (2.0 * math.pi * i) / n_bolts
            ca, sa = math.cos(ang), math.sin(ang)
            if axis == "Z":
                px, py, pz = cx + radius * ca, cy + radius * sa, cz
                rot = (0.0, 90.0, math.degrees(ang)) if radial_out else (0.0, 0.0, math.degrees(ang))
            elif axis == "Y":
                px, py, pz = cx + radius * ca, cy, cz + radius * sa
                rot = (90.0, 0.0, 0.0)
            else:
                px, py, pz = cx, cy + radius * ca, cz + radius * sa
                rot = (0.0, 90.0, 0.0)
            self.add_lathe(
                [(bolt_r, 0.0), (bolt_r, bolt_h * 0.75), (bolt_r * 0.76, bolt_h)],
                mat=mat,
                bone=bone,
                n_seg=6,
                loc=(px, py, pz),
                rot_deg=rot,
                smooth=False,
            )

    def add_textured_plate(
        self,
        width: float,
        height: float,
        thickness: float,
        *,
        mat: str,
        bone: str,
        loc: Tuple[float, float, float],
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> None:
        """Thin beveled display/sign plate whose -Y front face maps cleanly to UV [0, 1]."""
        self.add_chamfered_block(
            (width, thickness, height),
            mat=mat,
            bone=bone,
            loc=loc,
            rot_deg=rot_deg,
            bevel_frac=0.06,
            segments=1,
            smooth=False,
            uv_mode="planar_y_front",
        )

    def add_textured_disc(
        self,
        radius: float,
        thickness: float,
        *,
        mat: str,
        bone: str,
        loc: Tuple[float, float, float],
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        n_seg: int = 24,
    ) -> None:
        """Circular dial/clock face facing -Y with exact centered [0, 1] planar UV mapping."""
        tmp = bmesh.new()
        hy = thickness * 0.5
        ring_f = []
        ring_b = []
        for k in range(n_seg):
            ang = (2.0 * math.pi * k) / n_seg
            px = radius * math.cos(ang)
            pz = radius * math.sin(ang)
            ring_f.append(tmp.verts.new((px, -hy, pz)))
            ring_b.append(tmp.verts.new((px, +hy, pz)))
        cf = tmp.verts.new((0.0, -hy, 0.0))
        cb = tmp.verts.new((0.0, +hy, 0.0))
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            tmp.faces.new((ring_f[k], ring_f[kn], cf))
            tmp.faces.new((ring_b[kn], ring_b[k], cb))
            tmp.faces.new((ring_f[kn], ring_f[k], ring_b[k], ring_b[kn]))
        bmesh.ops.recalc_face_normals(tmp, faces=list(tmp.faces))
        self._merge_tmp(
            tmp,
            mat=mat,
            bone=bone,
            loc=loc,
            rot_deg=rot_deg,
            smooth=False,
            uv_mode="planar_y_front",
            planar_bounds=(-radius, radius, -radius, radius),
        )

    def add_louver_bank(
        self,
        width: float,
        depth: float,
        height: float,
        n_slats: int,
        *,
        mat: str,
        bone: str,
        loc: Tuple[float, float, float],
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> None:
        """Architectural slatted ventilation louver bank."""
        slat_h = (height / max(1, n_slats)) * 0.45
        step = height / max(1, n_slats)
        rot_m = Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix()
        loc_v = Vector(loc)
        for i in range(n_slats):
            z_off = -height * 0.5 + (i + 0.5) * step
            w_pos = loc_v + rot_m @ Vector((0.0, 0.0, z_off))
            self.add_chamfered_block(
                (width, depth, slat_h),
                mat=mat,
                bone=bone,
                loc=(w_pos.x, w_pos.y, w_pos.z),
                rot_deg=(rot_deg[0] + 22.0, rot_deg[1], rot_deg[2]),
                bevel_frac=0.18,
            )

    def bounds_z(self) -> Tuple[float, float]:
        zs = [v.co.z for v in self.bm.verts]
        return (min(zs), max(zs)) if zs else (0.0, 0.0)

    def shift_and_scale(self, dz: float, scale: float) -> None:
        for v in self.bm.verts:
            v.co.z += dz
            v.co *= scale

    def to_object(self, name: str, arm_obj: bpy.types.Object) -> bpy.types.Object:
        """Convert accumulated BMesh to a cleanly skinned, multi-material Blender Mesh Object."""
        # Remove any tiny degenerate faces before exporting
        deg = [f for f in self.bm.faces if f.calc_area() < 1e-8]
        if deg:
            bmesh.ops.delete(self.bm, geom=deg, context="FACES")

        bmesh.ops.recalc_face_normals(self.bm, faces=list(self.bm.faces))

        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)

        # Assign material slots in exact recorded order
        for mname in self.mat_names:
            mesh.materials.append(self.mat_palette[mname])

        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.parent = arm_obj

        # Armature modifier
        mod = obj.modifiers.new(name="Armature", type="ARMATURE")
        mod.object = arm_obj

        # Populate exact bone vertex groups directly from vert bone_idx layer
        self.bm.verts.ensure_lookup_table()
        vg_map: Dict[int, bpy.types.VertexGroup] = {}
        buckets: Dict[int, List[int]] = {}
        for vi, v in enumerate(self.bm.verts):
            bi = int(v[self.bone_layer])
            buckets.setdefault(bi, []).append(vi)

        for bi, v_indices in buckets.items():
            bname = self.bone_names[bi]
            vg = obj.vertex_groups.new(name=bname)
            vg.add(v_indices, 1.0, "REPLACE")
            vg_map[bi] = vg

        self.bm.free()
        mesh.update()
        return obj


# =============================================================================
# ARMATURE & 5 NLA ANIMATION CLIPS (BLENDER 5.2.3 LTS ACTION_SLOT API)
# =============================================================================

def build_kaiju_armature(
    name: str,
    bone_defs: Sequence[Tuple[str, Optional[str], Tuple[float, float, float], Tuple[float, float, float]]],
) -> bpy.types.Object:
    arm_data = bpy.data.armatures.new(f"{name}_ArmatureData")
    arm_obj = bpy.data.objects.new(name, arm_data)
    bpy.context.scene.collection.objects.link(arm_obj)

    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    created: Dict[str, bpy.types.EditBone] = {}
    for bname, pname, head, tail in bone_defs:
        eb = arm_data.edit_bones.new(bname)
        eb.head = Vector(head)
        eb.tail = Vector(tail)
        eb.roll = 0.0
        eb.use_deform = True
        eb.use_connect = False
        if pname is not None:
            eb.parent = created[pname]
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
        pb.scale = (1.0, 1.0, 1.0)


def author_nla_clip(
    arm_obj: bpy.types.Object,
    action_name: str,
    keyframes: Dict[
        int,
        Dict[
            str,
            Tuple[
                Optional[Tuple[float, float, float]],
                Optional[Tuple[float, float, float]],
                Optional[Tuple[float, float, float]],
            ],
        ],
    ],
) -> bpy.types.Action:
    """Author a crisp NLA strip using Blender 5.2.3 LTS action_slot binding."""
    if arm_obj.animation_data is None:
        arm_obj.animation_data_create()

    reset_pose(arm_obj)
    act = bpy.data.actions.new(name=action_name)
    arm_obj.animation_data.action = act

    animated_bones = set()
    for bmap in keyframes.values():
        animated_bones.update(bmap.keys())

    sorted_frames = sorted(keyframes.keys())
    for frame in sorted_frames:
        reset_pose(arm_obj)
        bmap = keyframes[frame]
        for bname in sorted(animated_bones):
            pb = arm_obj.pose.bones[bname]
            loc, rot_deg, scl = bmap.get(bname, (None, None, None))
            if loc is not None:
                pb.location = loc
            if rot_deg is not None:
                pb.rotation_euler = tuple(math.radians(a) for a in rot_deg)
            if scl is not None:
                pb.scale = scl
            pb.keyframe_insert(data_path="location", frame=frame)
            pb.keyframe_insert(data_path="rotation_euler", frame=frame)
            if scl is not None:
                pb.keyframe_insert(data_path="scale", frame=frame)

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


def author_kaiju_animations(arm_obj: bpy.types.Object, boss_id: str) -> None:
    """
    Author all 5 mandatory Raid Boss NLA animation clips:
      1. Idle_Loom - Heavy mechanical looming breathing + signature weakpoint spin/pulse
      2. Telegraph_Slam - Dramatic wind-up raising cannons/hammer/gatlings/fists HIGH overhead
      3. Shockwave_Roar - Violent downward ground slam & torso roar
      4. Stagger_Reeling - Kneeling/hunched poise-break reeling stagger
      5. Weakpoint_Break - Sharp armor-shatter flinch & recoil

    Bone axis reminder (roll=0):
      - Vertical (+Z) bones (Pelvis, Torso, Head, Weakpoint_*):
          loc.y = world +Z (up/down), rot.x > 0 tilts forward (-Y), rot.y = yaw twist, rot.z = roll
      - Downward (-Z) bones (Arm_L, Arm_R, Leg_L, Leg_R):
          rot.x < 0 swings forward & overhead (-Y -> +Z)!
          rot.z < 0 flares Arm_L outward (+X); rot.z > 0 flares Arm_R outward (-X).
    """
    # Boss-specific Weakpoint_1 & Weakpoint_2 idle motion flavor
    wp1_idle_mid = (None, (0.0, 120.0, 0.0), None) if boss_id == "boiler_hydrant" else (
        ((0.0, 0.0, -0.14), (0.0, 0.0, 0.0), (1.03, 1.03, 1.03)) if boss_id == "ampstack_kaiju" else
        (None, (2.0, 0.0, 0.0), (1.02, 1.02, 1.02))
    )
    wp2_idle_mid = (None, (0.0, 0.0, 180.0), None) if boss_id == "chrono_box" else (
        ((0.0, 0.0, -0.08), (0.0, 0.0, 0.0), (1.04, 1.04, 1.04))
    )

    # 1. Idle_Loom (60 frames @ 30fps = 2.0s seamless loop)
    author_nla_clip(
        arm_obj,
        "Idle_Loom",
        {
            1: {
                "Pelvis": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), None),
                "Torso": (None, (2.0, 0.0, 0.0), None),
                "Head": (None, (-2.0, -3.0, 0.0), None),
                "Arm_L": (None, (-8.0, 0.0, -4.0), None),
                "Arm_R": (None, (-12.0, 0.0, 4.0), None),
                "Leg_L": (None, (0.0, 0.0, 0.0), None),
                "Leg_R": (None, (0.0, 0.0, 0.0), None),
                "Weakpoint_1": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
                "Weakpoint_2": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
            },
            31: {
                "Pelvis": ((0.0, 0.16, 0.0), (-2.0, 0.0, 0.0), None),
                "Torso": (None, (-4.5, 2.5, 0.0), None),
                "Head": (None, (3.5, 4.0, 0.0), None),
                "Arm_L": (None, (-16.0, 0.0, -9.0), None),
                "Arm_R": (None, (-20.0, 0.0, 9.0), None),
                "Leg_L": (None, (3.0, 0.0, 0.0), None),
                "Leg_R": (None, (3.0, 0.0, 0.0), None),
                "Weakpoint_1": wp1_idle_mid,
                "Weakpoint_2": wp2_idle_mid,
            },
            61: {
                "Pelvis": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), None),
                "Torso": (None, (2.0, 0.0, 0.0), None),
                "Head": (None, (-2.0, -3.0, 0.0), None),
                "Arm_L": (None, (-8.0, 0.0, -4.0), None),
                "Arm_R": (None, (-12.0, 0.0, 4.0), None),
                "Leg_L": (None, (0.0, 0.0, 0.0), None),
                "Leg_R": (None, (0.0, 0.0, 0.0), None),
                "Weakpoint_1": ((0.0, 0.0, 0.0), (0.0, 360.0 if boss_id == "boiler_hydrant" else 0.0, 0.0), (1.0, 1.0, 1.0)),
                "Weakpoint_2": ((0.0, 0.0, 0.0), (0.0, 0.0, 360.0 if boss_id == "chrono_box" else 0.0), (1.0, 1.0, 1.0)),
            },
        },
    )

    # 2. Telegraph_Slam (36 frames @ 30fps = 1.2s dramatic overhead wind-up)
    author_nla_clip(
        arm_obj,
        "Telegraph_Slam",
        {
            1: {
                "Pelvis": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), None),
                "Torso": (None, (0.0, 0.0, 0.0), None),
                "Head": (None, (0.0, 0.0, 0.0), None),
                "Arm_L": (None, (-8.0, 0.0, -4.0), None),
                "Arm_R": (None, (-12.0, 0.0, 4.0), None),
                "Leg_L": (None, (0.0, 0.0, 0.0), None),
                "Leg_R": (None, (0.0, 0.0, 0.0), None),
                "Weakpoint_1": (None, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
                "Weakpoint_2": (None, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
            },
            14: {
                "Pelvis": ((0.0, -0.45, 0.0), (6.0, 0.0, 0.0), None),
                "Torso": (None, (-10.0, 0.0, 0.0), None),
                "Head": (None, (-12.0, 0.0, 0.0), None),
                "Arm_L": (None, (-95.0, 0.0, -24.0), None),
                "Arm_R": (None, (-105.0, 0.0, 24.0), None),
                "Leg_L": (None, (-14.0, 0.0, -5.0), None),
                "Leg_R": (None, (-14.0, 0.0, 5.0), None),
                "Weakpoint_1": (None, (0.0, 90.0, 0.0), (1.08, 1.08, 1.08)),
                "Weakpoint_2": (None, (0.0, 0.0, 0.0), (1.10, 1.10, 1.10)),
            },
            30: {
                "Pelvis": ((0.0, 0.35, 0.0), (-8.0, 0.0, 0.0), None),
                "Torso": (None, (-22.0, 0.0, 0.0), None),
                "Head": (None, (-22.0, 0.0, 0.0), None),
                "Arm_L": (None, (-148.0, 0.0, -18.0), None),
                "Arm_R": (None, (-154.0, 0.0, 18.0), None),
                "Leg_L": (None, (8.0, 0.0, -4.0), None),
                "Leg_R": (None, (8.0, 0.0, 4.0), None),
                "Weakpoint_1": (None, (0.0, 240.0, 0.0), (1.14, 1.14, 1.14)),
                "Weakpoint_2": (None, (0.0, 0.0, 0.0), (1.16, 1.16, 1.16)),
            },
            37: {
                "Pelvis": ((0.0, 0.25, 0.0), (-6.0, 0.0, 0.0), None),
                "Torso": (None, (-20.0, 0.0, 0.0), None),
                "Head": (None, (-20.0, 0.0, 0.0), None),
                "Arm_L": (None, (-144.0, 0.0, -20.0), None),
                "Arm_R": (None, (-150.0, 0.0, 20.0), None),
                "Leg_L": (None, (6.0, 0.0, -4.0), None),
                "Leg_R": (None, (6.0, 0.0, 4.0), None),
                "Weakpoint_1": (None, (0.0, 300.0, 0.0), (1.12, 1.12, 1.12)),
                "Weakpoint_2": (None, (0.0, 0.0, 0.0), (1.14, 1.14, 1.14)),
            },
        },
    )

    # 3. Shockwave_Roar (30 frames @ 30fps = 1.0s violent slam & roar!)
    author_nla_clip(
        arm_obj,
        "Shockwave_Roar",
        {
            1: {
                "Pelvis": ((0.0, 0.25, 0.0), (-6.0, 0.0, 0.0), None),
                "Torso": (None, (-20.0, 0.0, 0.0), None),
                "Head": (None, (-18.0, 0.0, 0.0), None),
                "Arm_L": (None, (-145.0, 0.0, -18.0), None),
                "Arm_R": (None, (-150.0, 0.0, 18.0), None),
                "Leg_L": (None, (6.0, 0.0, 0.0), None),
                "Leg_R": (None, (6.0, 0.0, 0.0), None),
                "Weakpoint_1": (None, (0.0, 0.0, 0.0), (1.12, 1.12, 1.12)),
                "Weakpoint_2": (None, (0.0, 0.0, 0.0), (1.14, 1.14, 1.14)),
            },
            9: {
                # IMPACT FRAME - slammed violently downward!
                "Pelvis": ((0.0, -0.95, 0.0), (16.0, 0.0, 0.0), None),
                "Torso": (None, (28.0, 0.0, 0.0), None),
                "Head": (None, (14.0, 0.0, 0.0), None),
                "Arm_L": (None, (-36.0, 0.0, -10.0), None),
                "Arm_R": (None, (-42.0, 0.0, 10.0), None),
                "Leg_L": (None, (-22.0, 0.0, -8.0), None),
                "Leg_R": (None, (-22.0, 0.0, 8.0), None),
                "Weakpoint_1": (None, (0.0, 180.0, 0.0), (1.18, 1.18, 1.18)),
                "Weakpoint_2": (None, (0.0, 0.0, 0.0), (1.20, 1.20, 1.20)),
            },
            18: {
                # MIGHTY SHOCKWAVE ROAR!
                "Pelvis": ((0.0, -0.25, 0.0), (-4.0, 0.0, 0.0), None),
                "Torso": (None, (-16.0, 0.0, 0.0), None),
                "Head": (None, (-26.0, 0.0, 0.0), None),
                "Arm_L": (None, (-25.0, 0.0, -48.0), None),
                "Arm_R": (None, (-25.0, 0.0, 48.0), None),
                "Leg_L": (None, (-6.0, 0.0, -5.0), None),
                "Leg_R": (None, (-6.0, 0.0, 5.0), None),
                "Weakpoint_1": (None, (0.0, 320.0, 0.0), (1.15, 1.15, 1.15)),
                "Weakpoint_2": (None, (0.0, 0.0, 0.0), (1.15, 1.15, 1.15)),
            },
            31: {
                "Pelvis": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), None),
                "Torso": (None, (0.0, 0.0, 0.0), None),
                "Head": (None, (0.0, 0.0, 0.0), None),
                "Arm_L": (None, (-8.0, 0.0, -4.0), None),
                "Arm_R": (None, (-12.0, 0.0, 4.0), None),
                "Leg_L": (None, (0.0, 0.0, 0.0), None),
                "Leg_R": (None, (0.0, 0.0, 0.0), None),
                "Weakpoint_1": (None, (0.0, 360.0, 0.0), (1.0, 1.0, 1.0)),
                "Weakpoint_2": (None, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
            },
        },
    )

    # 4. Stagger_Reeling (48 frames @ 30fps = 1.6s kneeling / hunched reeling stagger)
    author_nla_clip(
        arm_obj,
        "Stagger_Reeling",
        {
            1: {
                "Pelvis": ((0.0, -1.25, 0.0), (18.0, 0.0, -4.0), None),
                "Torso": (None, (24.0, -6.0, -5.0), None),
                "Head": (None, (22.0, -8.0, -8.0), None),
                "Arm_L": (None, (-14.0, 0.0, -14.0), None),
                "Arm_R": (None, (-10.0, 0.0, 14.0), None),
                "Leg_L": (None, (-28.0, 0.0, -10.0), None),
                "Leg_R": (None, (-24.0, 0.0, 10.0), None),
                "Weakpoint_1": (None, (8.0, 0.0, -6.0), None),
                "Weakpoint_2": (None, (4.0, 0.0, 0.0), None),
            },
            25: {
                "Pelvis": ((0.0, -1.42, 0.0), (22.0, 0.0, 5.0), None),
                "Torso": (None, (30.0, 7.0, 6.0), None),
                "Head": (None, (28.0, 9.0, 8.0), None),
                "Arm_L": (None, (-24.0, 0.0, -8.0), None),
                "Arm_R": (None, (-22.0, 0.0, 8.0), None),
                "Leg_L": (None, (-30.0, 0.0, -12.0), None),
                "Leg_R": (None, (-32.0, 0.0, 12.0), None),
                "Weakpoint_1": (None, (12.0, 0.0, 7.0), None),
                "Weakpoint_2": (None, (6.0, 0.0, 0.0), None),
            },
            49: {
                "Pelvis": ((0.0, -1.25, 0.0), (18.0, 0.0, -4.0), None),
                "Torso": (None, (24.0, -6.0, -5.0), None),
                "Head": (None, (22.0, -8.0, -8.0), None),
                "Arm_L": (None, (-14.0, 0.0, -14.0), None),
                "Arm_R": (None, (-10.0, 0.0, 14.0), None),
                "Leg_L": (None, (-28.0, 0.0, -10.0), None),
                "Leg_R": (None, (-24.0, 0.0, 10.0), None),
                "Weakpoint_1": (None, (8.0, 0.0, -6.0), None),
                "Weakpoint_2": (None, (4.0, 0.0, 0.0), None),
            },
        },
    )

    # 5. Weakpoint_Break (24 frames @ 30fps = 0.8s sharp flinch & recoil on shatter)
    author_nla_clip(
        arm_obj,
        "Weakpoint_Break",
        {
            1: {
                "Pelvis": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), None),
                "Torso": (None, (0.0, 0.0, 0.0), None),
                "Head": (None, (0.0, 0.0, 0.0), None),
                "Arm_L": (None, (-8.0, 0.0, -4.0), None),
                "Arm_R": (None, (-12.0, 0.0, 4.0), None),
                "Weakpoint_1": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
                "Weakpoint_2": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
            },
            6: {
                # VIOLENT SHATTER RECOIL!
                "Pelvis": ((0.0, -0.35, -0.35), (-14.0, 12.0, 6.0), None),
                "Torso": (None, (-24.0, 18.0, 10.0), None),
                "Head": (None, (-28.0, -16.0, -14.0), None),
                "Arm_L": (None, (-40.0, 0.0, -56.0), None),
                "Arm_R": (None, (-34.0, 0.0, 52.0), None),
                "Weakpoint_1": ((0.0, 0.25, 0.0), (-22.0, 35.0, 18.0), (0.85, 0.85, 0.85)),
                "Weakpoint_2": ((0.0, 0.0, 0.22), (18.0, -24.0, -15.0), (0.82, 0.82, 0.82)),
            },
            14: {
                "Pelvis": ((0.0, -0.55, -0.20), (8.0, -8.0, -4.0), None),
                "Torso": (None, (14.0, -10.0, -6.0), None),
                "Head": (None, (16.0, 10.0, 8.0), None),
                "Arm_L": (None, (-18.0, 0.0, -28.0), None),
                "Arm_R": (None, (-18.0, 0.0, 26.0), None),
                "Weakpoint_1": ((0.0, -0.10, 0.0), (14.0, -18.0, -10.0), (0.94, 0.94, 0.94)),
                "Weakpoint_2": ((0.0, 0.0, -0.08), (-10.0, 12.0, 8.0), (0.94, 0.94, 0.94)),
            },
            25: {
                "Pelvis": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), None),
                "Torso": (None, (0.0, 0.0, 0.0), None),
                "Head": (None, (0.0, 0.0, 0.0), None),
                "Arm_L": (None, (-8.0, 0.0, -4.0), None),
                "Arm_R": (None, (-12.0, 0.0, 4.0), None),
                "Weakpoint_1": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
                "Weakpoint_2": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
            },
        },
    )


# =============================================================================
# BOSS 1: BOILER-HYDRANT LEVIATHAN (NYC WASHINGTON SQUARE - 12.0 m)
# =============================================================================

def build_boss_boiler_hydrant() -> Tuple[bpy.types.Object, List[bpy.types.Object], Dict[str, Any]]:
    """
    NYC DEP Cast-Iron Fire Hydrant & Pressurized Copper Espresso-Boiler Kaiju (12.0 m).
    Weakpoints:
      - `Weakpoint_1_SteamValve`: Oversized spoked brass/red-gold steam-valve wheel crown atop dome head
      - `Weakpoint_2_BoilerCore`: Glowing pressurized copper espresso-boiler glass sight-tube & magma core
    """
    tex_gauge = build_tex_pressure_gauge()

    mats = {
        "crimson_iron": make_pbr_material("Mat_HydrantCrimson", (0.52, 0.025, 0.03), metallic=0.30, roughness=0.34, coat=0.45),
        "gunmetal": make_pbr_material("Mat_HydrantGunmetal", (0.045, 0.052, 0.068), metallic=0.84, roughness=0.38),
        "copper": make_pbr_material("Mat_EspressoCopper", (0.68, 0.25, 0.08), metallic=0.92, roughness=0.24),
        "brass": make_pbr_material("Mat_WeatheredBrass", (0.84, 0.56, 0.14), metallic=0.92, roughness=0.22),
        "bronze": make_pbr_material("Mat_NozzleBronze", (0.48, 0.26, 0.09), metallic=0.88, roughness=0.30),
        "steel": make_pbr_material("Mat_HydraulicSteel", (0.76, 0.80, 0.86), metallic=0.95, roughness=0.16),
        "gauge_dial": make_pbr_material(
            "Mat_PressureGaugeDial", (1.0, 0.86, 0.54), metallic=0.0, roughness=0.12,
            image=tex_gauge, emissive_from_image=True, emission_strength=1.15,
        ),
        "magma_core": make_pbr_material(
            "Mat_MagmaSteamCore", (1.0, 0.22, 0.01), metallic=0.0, roughness=0.10,
            emission_color=(1.0, 0.20, 0.01), emission_strength=2.2,
        ),
        "amber_glow": make_pbr_material(
            "Mat_ValveAmberGlow", (1.0, 0.62, 0.06), metallic=0.18, roughness=0.16,
            emission_color=(1.0, 0.52, 0.04), emission_strength=2.6,
        ),
        "valve_red": make_pbr_material(
            "Mat_SteamValveRed", (0.78, 0.04, 0.03), metallic=0.32, roughness=0.24,
            emission_color=(0.92, 0.10, 0.02), emission_strength=1.1, coat=0.55,
        ),
    }

    body = KaijuMeshBuilder(mats)
    wp1 = KaijuMeshBuilder(mats)  # Weakpoint_1_SteamValve
    wp2 = KaijuMeshBuilder(mats)  # Weakpoint_2_BoilerCore

    # --- 1. ARTICULATED HYDRAULIC CAST-IRON PISTON LEGS (z = 0.0 -> 3.65 m) ---
    for side, bname in ((+1.0, "Leg_L"), (-1.0, "Leg_R")):
        lx = side * 1.65
        # Heavy octagonal flanged pipe-base footpad grounded cleanly at z = 0.000
        body.add_lathe(
            [
                (1.12, 0.00),
                (1.12, 0.24),
                (0.98, 0.34),
                (0.84, 0.38),
                (0.84, 0.66),
                (0.66, 0.78),
            ],
            mat="gunmetal", bone=bname, n_seg=8, loc=(lx, 0.0, 0.0), smooth=False,
        )
        body.add_bolt_ring((lx, 0.0, 0.24), 0.96, 8, 0.085, 0.11, mat="brass", bone=bname)

        # 3 Bolted iron toe claws per foot (2 front, 1 rear heel stabilizer)
        for tx_off, ty_off, yaw in ((-0.46, -0.98, 16.0), (0.46, -0.98, -16.0), (0.0, 0.98, 180.0)):
            body.add_chamfered_block(
                (0.46, 0.72, 0.40), mat="crimson_iron", bone=bname,
                loc=(lx + tx_off, ty_off, 0.21), rot_deg=(8.0, 0.0, yaw), bevel_frac=0.22,
            )
            body.add_chamfered_block(
                (0.28, 0.26, 0.24), mat="brass", bone=bname,
                loc=(lx + tx_off * 1.15, ty_off * 1.18, 0.13), rot_deg=(0.0, 0.0, yaw), bevel_frac=0.20,
            )

        # Dual gleaming steel hydraulic piston shafts + ribbed crimson shin greave
        for py in (-0.28, 0.28):
            body.add_lathe(
                [(0.22, 0.62), (0.22, 2.20), (0.28, 2.25), (0.28, 2.48)],
                mat="steel", bone=bname, n_seg=12, loc=(lx, py, 0.0),
            )
        # Heavy front cast-iron ribbed shin shield
        body.add_curved_hull_z(
            [
                (0.68, 0.68, 0.56, -0.18),
                (1.35, 0.74, 0.62, -0.22),
                (2.12, 0.66, 0.54, -0.15),
            ],
            mat="crimson_iron", bone=bname, loc=(lx, 0.0, 0.0), corner_r_frac=0.25,
        )
        # Bolted knee armor drum & brass knee cap
        body.add_lathe(
            [(0.54, -0.58), (0.64, -0.45), (0.64, 0.45), (0.54, 0.58)],
            mat="gunmetal", bone=bname, n_seg=12, loc=(lx, -0.12, 2.22), rot_deg=(0.0, 90.0, 0.0),
        )
        body.add_chamfered_block(
            (0.92, 0.48, 0.78), mat="brass", bone=bname,
            loc=(lx, -0.64, 2.26), rot_deg=(-10.0, 0.0, 0.0), bevel_frac=0.24,
        )
        # Outer copper steam hose looping calf to thigh
        body.add_pipe_path(
            [
                (lx + side * 0.58, 0.10, 0.90),
                (lx + side * 0.94, 0.22, 1.55),
                (lx + side * 0.92, 0.16, 2.45),
                (lx + side * 0.62, 0.06, 3.10),
            ],
            radius=0.14, mat="copper", bone=bname, n_seg=8,
        )
        # Upper thigh octagonal iron column
        body.add_lathe(
            [(0.58, 2.38), (0.74, 2.75), (0.80, 3.55), (0.68, 3.72)],
            mat="gunmetal", bone=bname, n_seg=8, loc=(lx, 0.0, 0.0), smooth=False,
        )
        body.add_lathe(
            [(0.84, 3.05), (0.86, 3.30), (0.84, 3.34)],
            mat="copper", bone=bname, n_seg=12, loc=(lx, 0.0, 0.0),
        )

    # --- 2. PELVIS: FLARED HYDRANT BASE FLANGE & HIP MANIFOLDS (z = 3.20 -> 4.55 m) ---
    body.add_lathe(
        [
            (1.62, 3.25),
            (2.18, 3.42),
            (2.26, 3.68),
            (2.12, 3.82),
            (1.86, 3.92),
            (1.86, 4.48),
        ],
        mat="gunmetal", bone="Pelvis", n_seg=16, loc=(0.0, 0.0, 0.0), smooth=False,
    )
    body.add_bolt_ring((0.0, 0.0, 3.72), 2.08, 12, 0.11, 0.16, mat="brass", bone="Pelvis")
    # Front riveted pelvis codpiece flange & brass badge
    body.add_chamfered_block((1.55, 0.95, 1.15), mat="crimson_iron", bone="Pelvis", loc=(0.0, -1.65, 3.72), bevel_frac=0.20)
    body.add_chamfered_block((0.92, 0.28, 0.72), mat="brass", bone="Pelvis", loc=(0.0, -2.06, 3.76), bevel_frac=0.22)
    # Rear copper blow-off valve cylinder
    body.add_lathe(
        [(0.65, -0.95), (0.76, -0.82), (0.76, 0.82), (0.65, 0.95)],
        mat="copper", bone="Pelvis", n_seg=14, loc=(0.0, 1.75, 3.90), rot_deg=(0.0, 90.0, 0.0),
    )

    # --- 3. COLOSSAL RIBBED NYC HYDRANT BARREL TORSO (z = 4.30 -> 8.85 m) ---
    # Iconic 12-fluted cast-iron crimson hydrant barrel swelling proudly at the chest!
    body.add_lathe(
        [
            (1.82, 4.30),
            (2.04, 4.65),
            (2.00, 5.20),
            (2.16, 6.20),
            (2.28, 7.35),
            (2.16, 8.20),
            (1.94, 8.65),
            (1.72, 8.85),
        ],
        mat="crimson_iron", bone="Torso", n_seg=24, flute_amp=0.055, flute_freq=12, smooth=True,
    )
    # Lower, mid, and upper heavy cast-iron/brass bolted flange collars
    for fz, fr, fmat in ((4.58, 2.26, "gunmetal"), (8.36, 2.28, "gunmetal"), (8.68, 2.06, "brass")):
        body.add_lathe(
            [(fr - 0.18, fz - 0.16), (fr, fz - 0.11), (fr, fz + 0.11), (fr - 0.18, fz + 0.16)],
            mat=fmat, bone="Torso", n_seg=20, smooth=False,
        )
        body.add_bolt_ring((0.0, 0.0, fz + 0.10), fr - 0.09, 10, 0.095, 0.12, mat="brass" if fmat == "gunmetal" else "gunmetal", bone="Torso")

    # Sculpted riveted brass pectoral flange plates flanking the center boiler chest cavity
    for side in (+1.0, -1.0):
        body.add_chamfered_block(
            (1.12, 0.56, 2.30), mat="brass", bone="Torso",
            loc=(side * 1.48, -1.78, 6.55), rot_deg=(0.0, 0.0, side * -26.0), bevel_frac=0.16,
        )
        body.add_chamfered_block(
            (0.86, 0.34, 1.85), mat="copper", bone="Torso",
            loc=(side * 1.44, -1.98, 6.55), rot_deg=(0.0, 0.0, side * -26.0), bevel_frac=0.18,
        )
        # Curved copper espresso steam feed pipes arcing from shoulders into boiler chest
        body.add_pipe_path(
            [
                (side * 2.15, 0.35, 8.15),
                (side * 2.45, -0.75, 7.85),
                (side * 1.85, -1.92, 7.25),
                (side * 0.92, -2.18, 6.95),
            ],
            radius=0.17, mat="copper", bone="Torso", n_seg=10,
        )

    # Heavy flanged pipe-T shoulder pauldrons & domed brass caps
    for side in (+1.0, -1.0):
        sx = side * 2.48
        body.add_lathe(
            [(0.82, 0.0), (1.02, 0.18), (1.08, 0.72), (0.98, 1.05), (0.72, 1.24)],
            mat="crimson_iron", bone="Torso", n_seg=16,
            loc=(sx - side * 0.55, 0.0, 7.75), rot_deg=(0.0, side * 90.0, 0.0),
        )
        # Overhead curved gunmetal shoulder armor hood
        body.add_chamfered_block(
            (1.45, 1.92, 0.52), mat="gunmetal", bone="Torso",
            loc=(sx + side * 0.05, 0.0, 8.62), rot_deg=(0.0, side * 18.0, 0.0), bevel_frac=0.22,
        )
        body.add_chamfered_block(
            (1.18, 1.56, 0.22), mat="brass", bone="Torso",
            loc=(sx + side * 0.10, 0.0, 8.85), rot_deg=(0.0, side * 18.0, 0.0), bevel_frac=0.22,
        )

    # Back Twin Pressurized Copper Espresso-Boiler Tanks & Twin Angled Exhaust Stacks!
    for side in (+1.0, -1.0):
        bx = side * 1.15
        body.add_lathe(
            [
                (0.55, 4.95),
                (0.86, 5.25),
                (0.88, 7.75),
                (0.76, 8.15),
                (0.45, 8.40),
                (0.32, 8.60),
            ],
            mat="copper", bone="Torso", n_seg=16, loc=(bx, 1.95, 0.0),
        )
        # Brass pressure straps around each boiler tank
        for sz in (5.65, 6.60, 7.55):
            body.add_torus(0.89, 0.08, mat="brass", bone="Torso", n_major=18, n_minor=8, loc=(bx, 1.95, sz))
        # Tall twin steam-exhaust smokestacks rising dramatically behind the shoulders!
        body.add_lathe(
            [
                (0.32, 0.0),
                (0.34, 1.45),
                (0.46, 1.62),
                (0.46, 1.88),
                (0.30, 1.98),
            ],
            mat="gunmetal", bone="Torso", n_seg=12,
            loc=(bx * 1.12, 1.92, 8.20), rot_deg=(-14.0, side * 14.0, 0.0),
        )
        # Glowing hot ember rim inside exhaust stack
        body.add_torus(
            0.34, 0.06, mat="amber_glow", bone="Torso", n_major=14, n_minor=6,
            loc=(bx * 1.12 + side * 0.44, 2.36, 10.02), rot_deg=(-14.0, side * 14.0, 0.0),
        )

    # --- 4. WEAKPOINT 2: GLOWING PRESSURIZED COPPER BOILER CORE (z = 5.25 -> 7.65 m) ---
    # Heavy bolted copper & brass furnace bezel embedded in center chest
    wp2.add_lathe(
        [
            (0.96, -0.25),
            (1.06, 0.00),
            (1.06, 0.34),
            (0.86, 0.42),
        ],
        mat="copper", bone="Weakpoint_2", n_seg=18, loc=(0.0, -2.02, 6.45), rot_deg=(90.0, 0.0, 0.0), smooth=False,
    )
    wp2.add_bolt_ring((0.0, -2.30, 6.45), 0.94, 10, 0.075, 0.10, mat="brass", bone="Weakpoint_2", axis="Y")
    # Tall glowing magma-steam glass sight-tube core!
    wp2.add_lathe(
        [
            (0.42, 5.38),
            (0.62, 5.58),
            (0.66, 6.45),
            (0.62, 7.32),
            (0.42, 7.52),
        ],
        mat="magma_core", bone="Weakpoint_2", n_seg=20, loc=(0.0, -2.28, 0.0),
    )
    # 3 Brass protective pressure cage rings & 4 vertical guard bars around the sight-tube
    for rz in (5.68, 6.45, 7.22):
        wp2.add_torus(0.71, 0.075, mat="brass", bone="Weakpoint_2", n_major=20, n_minor=8, loc=(0.0, -2.28, rz))
    for ang_deg in (-65.0, -22.0, 22.0, 65.0):
        rad = math.radians(ang_deg - 90.0)
        gx = 0.72 * math.cos(rad)
        gy = -2.28 + 0.72 * math.sin(rad)
        wp2.add_lathe(
            [(0.065, 5.45), (0.065, 7.45)], mat="brass", bone="Weakpoint_2", n_seg=8, loc=(gx, gy, 0.0),
        )
    # Top & bottom brass boiler cap domes
    for cz in (5.38, 7.52):
        wp2.add_lathe(
            [(0.72, cz - 0.14), (0.76, cz), (0.64, cz + 0.16)],
            mat="brass", bone="Weakpoint_2", n_seg=14, loc=(0.0, -2.28, 0.0), smooth=False,
        )

    # --- 5. TWIN BRONZE SIDE NOZZLE CANNON ARMS (Arm_L, Arm_R) ---
    for side, bname, fwd_tilt in ((+1.0, "Arm_L", 16.0), (-1.0, "Arm_R", 26.0)):
        ax = side * 2.95
        # Shoulder ball-pipe joint & upper hydraulic arm strut
        body.add_lathe(
            [(0.52, -0.45), (0.62, 0.0), (0.52, 0.45)],
            mat="gunmetal", bone=bname, n_seg=14, loc=(ax, 0.0, 7.55), rot_deg=(0.0, 90.0, 0.0),
        )
        body.add_lathe(
            [(0.52, 5.85), (0.60, 6.35), (0.64, 7.35), (0.54, 7.65)],
            mat="crimson_iron", bone=bname, n_seg=12, loc=(ax + side * 0.18, 0.0, 0.0),
        )
        # Elbow pipe joint drum
        body.add_lathe(
            [(0.56, -0.52), (0.64, -0.36), (0.64, 0.36), (0.56, 0.52)],
            mat="bronze", bone=bname, n_seg=14, loc=(ax + side * 0.22, -0.15, 5.75), rot_deg=(0.0, 90.0, 0.0),
        )
        # MASSIVE ICONIC HYDRANT SIDE-NOZZLE CANNON FOREARM (TRUE HOLLOW RECESSED BORE)!
        cannon_loc = (ax + side * 0.28, -0.78, 4.95)
        cannon_rot = (90.0 - fwd_tilt, 0.0, side * -6.0)
        c_mat = Euler(tuple(math.radians(a) for a in cannon_rot), "XYZ").to_matrix()
        c_v = Vector(cannon_loc)
        body.add_lathe(
            [
                (0.56, -0.95),  # Rear breech cap
                (0.76, -0.78),  # Hexagonal hose coupling flange
                (0.76, -0.42),
                (0.64, -0.32),  # Fluted barrel body
                (0.68, 0.65),
                (0.86, 0.80),   # Massive flared bronze nozzle collar!
                (0.86, 1.18),
                (0.74, 1.32),
                (0.62, 1.32),   # Hollow outer nozzle rim
                (0.56, 1.12),   # Stepped recessed inner bore wall!
            ],
            mat="bronze", bone=bname, n_seg=16, flute_amp=0.04, flute_freq=8,
            loc=cannon_loc, rot_deg=cannon_rot, smooth=False,
        )
        # Crimson heavy cast-iron barrel jacket sleeve around mid-cannon
        body.add_lathe(
            [(0.72, -0.25), (0.76, -0.10), (0.76, 0.55), (0.72, 0.68)],
            mat="crimson_iron", bone=bname, n_seg=12, loc=cannon_loc, rot_deg=cannon_rot,
        )
        # Dark recessed bore ring + deep fiery magma-steam furnace throat set INSIDE nozzle!
        bore_pos = c_v + c_mat @ Vector((0.0, 0.0, 1.16))
        body.add_torus(0.60, 0.09, mat="gunmetal", bone=bname, n_major=16, n_minor=8, loc=(bore_pos.x, bore_pos.y, bore_pos.z), rot_deg=cannon_rot)
        m_pos = c_v + c_mat @ Vector((0.0, 0.0, 1.08))
        body.add_lathe(
            [(0.48, -0.06), (0.48, 0.04), (0.30, 0.08)],
            mat="magma_core", bone=bname, n_seg=14, loc=(m_pos.x, m_pos.y, m_pos.z), rot_deg=cannon_rot,
        )
        # Hydrant nozzle side hose-cap lugs (classic NYC steamer-nozzle wrench lugs!)
        for lug_ang in (0.0, 180.0):
            la = math.radians(lug_ang)
            l_pos = c_v + c_mat @ Vector((0.86 * math.cos(la), 0.86 * math.sin(la), 1.00))
            body.add_chamfered_block(
                (0.24, 0.24, 0.22), mat="brass", bone=bname,
                loc=(l_pos.x, l_pos.y, l_pos.z), rot_deg=cannon_rot, bevel_frac=0.22,
            )
        # Brass breech nut
        b_pos = c_v + c_mat @ Vector((0.0, 0.0, -1.02))
        body.add_lathe(
            [(0.34, 0.0), (0.34, 0.24), (0.24, 0.30)],
            mat="brass", bone=bname, n_seg=6, loc=(b_pos.x, b_pos.y, b_pos.z), rot_deg=cannon_rot, smooth=False,
        )

    # --- 6. DOMED HYDRANT BONNET HEAD & GLOWING PRESSURE-GAUGE EYES (z = 8.75 -> 10.65 m) ---
    body.add_lathe(
        [
            (1.60, 8.72),
            (1.78, 8.95),
            (1.76, 9.18),
            (1.62, 9.32),
            (1.68, 9.75),
            (1.52, 10.18),
            (1.15, 10.50),
            (0.68, 10.68),
        ],
        mat="crimson_iron", bone="Head", n_seg=24, flute_amp=0.04, flute_freq=12, smooth=True,
    )
    body.add_lathe(
        [(1.74, 8.96), (1.88, 9.04), (1.88, 9.20), (1.72, 9.28)],
        mat="brass", bone="Head", n_seg=20, smooth=False,
    )
    # TWIN OVERSIZED GLOWING BRASS PRESSURE-GAUGE EYES (OPEN BEZEL RIM + UNOBSTRUCTED DIAL FACE!)
    for side in (+1.0, -1.0):
        ex = side * 0.72
        ey = -1.56
        ez = 9.78
        erot = (6.0, 0.0, side * -18.0)
        e_mat = Euler(tuple(math.radians(a) for a in erot), "XYZ").to_matrix()
        # Stepped brass gauge casing (ends cleanly at local z = +0.34 so dial sits proud at -0.38!)
        body.add_lathe(
            [(0.52, -0.34), (0.58, -0.24), (0.58, 0.22), (0.65, 0.28), (0.65, 0.34), (0.54, 0.34)],
            mat="brass", bone="Head", n_seg=20,
            loc=(ex, ey, ez), rot_deg=(96.0, 0.0, side * -18.0), smooth=False,
        )
        # Coaxial luminous pressure-gauge dial face cleanly in front of casing (-0.37)!
        dial_pos = Vector((ex, ey, ez)) + e_mat @ Vector((0.0, -0.37, 0.0))
        body.add_textured_disc(
            0.53, 0.07, mat="gauge_dial", bone="Head",
            loc=(dial_pos.x, dial_pos.y, dial_pos.z), rot_deg=erot, n_seg=24,
        )
        # Proud open brass bezel torus framing the glowing dial without covering it!
        rim_pos = Vector((ex, ey, ez)) + e_mat @ Vector((0.0, -0.40, 0.0))
        body.add_torus(
            0.56, 0.085, mat="brass", bone="Head", n_major=20, n_minor=8, plane="XZ",
            loc=(rim_pos.x, rim_pos.y, rim_pos.z), rot_deg=erot,
        )
        # Angry menacing angled cast-iron brow visor plate above each gauge eye!
        brow_pos = Vector((ex, ey, ez)) + e_mat @ Vector((0.0, -0.26, 0.58))
        body.add_chamfered_block(
            (1.16, 0.46, 0.22), mat="gunmetal", bone="Head",
            loc=(brow_pos.x, brow_pos.y, brow_pos.z), rot_deg=(12.0, side * 14.0, side * -18.0), bevel_frac=0.22,
        )
    # Lower cast-iron steam-vent jaw grille beneath the eyes
    body.add_chamfered_block((1.35, 0.48, 0.54), mat="gunmetal", bone="Head", loc=(0.0, -1.68, 9.08), bevel_frac=0.18)
    body.add_louver_bank(1.06, 0.20, 0.36, 4, mat="amber_glow", bone="Head", loc=(0.0, -1.90, 9.08))

    # --- 7. WEAKPOINT 1: OVERSIZED SPOKED STEAM-VALVE WHEEL CROWN (z = 10.58 -> 12.00 m) ---
    # Heavy pentagonal brass hydrant operating spindle rising from dome apex
    wp1.add_lathe(
        [
            (0.62, 10.58),
            (0.54, 10.75),
            (0.42, 10.85),
            (0.42, 11.42),
            (0.60, 11.52),
            (0.60, 11.86),
            (0.44, 12.00),
        ],
        mat="brass", bone="Weakpoint_1", n_seg=5, smooth=False,  # True 5-sided NYC hydrant pentagon nut!
    )
    # Glowing amber spindle energy collar
    wp1.add_torus(0.48, 0.09, mat="amber_glow", bone="Weakpoint_1", n_major=16, n_minor=8, loc=(0.0, 0.0, 11.10))
    # MASSIVE SPOKED CRIMSON-AND-GOLD STEAM-VALVE HANDWHEEL!
    wheel_z = 11.42
    wheel_r = 1.46
    wp1.add_torus(wheel_r, 0.17, mat="valve_red", bone="Weakpoint_1", n_major=28, n_minor=10, loc=(0.0, 0.0, wheel_z))
    wp1.add_torus(wheel_r - 0.18, 0.075, mat="amber_glow", bone="Weakpoint_1", n_major=24, n_minor=8, loc=(0.0, 0.0, wheel_z))
    # 6 Sculpted beveled spokes + outer grip lugs
    for k in range(6):
        ang_deg = k * 60.0
        ang = math.radians(ang_deg)
        sx = math.cos(ang) * (wheel_r * 0.52)
        sy = math.sin(ang) * (wheel_r * 0.52)
        wp1.add_chamfered_block(
            (wheel_r * 0.92, 0.22, 0.18), mat="brass", bone="Weakpoint_1",
            loc=(sx, sy, wheel_z), rot_deg=(0.0, 0.0, ang_deg), bevel_frac=0.22,
        )
        # Outer knurled valve grip knob on rim
        gx = math.cos(ang) * (wheel_r + 0.14)
        gy = math.sin(ang) * (wheel_r + 0.14)
        wp1.add_lathe(
            [(0.11, -0.16), (0.14, 0.0), (0.11, 0.16)],
            mat="amber_glow", bone="Weakpoint_1", n_seg=8, loc=(gx, gy, wheel_z),
        )
    # Glowing pentagonal beacon cap at apex (z = 12.00 m)
    wp1.add_lathe(
        [(0.46, 11.78), (0.36, 11.96), (0.16, 12.04)],
        mat="amber_glow", bone="Weakpoint_1", n_seg=5, smooth=False,
    )

    # Normalize exact grounding (z_min = 0.000 m) & exact target height = 12.000 m
    target_h = 12.00
    all_builders = (body, wp1, wp2)
    z_min = min(b.bounds_z()[0] for b in all_builders)
    z_max = max(b.bounds_z()[1] for b in all_builders)
    scale = target_h / max(1e-4, z_max - z_min)
    for b in all_builders:
        b.shift_and_scale(-z_min, scale)

    def sc(pt: Tuple[float, float, float]) -> Tuple[float, float, float]:
        return (pt[0] * scale, pt[1] * scale, (pt[2] - z_min) * scale)

    arm_obj = build_kaiju_armature(
        "BoilerHydrant_Rig",
        [
            ("Root", None, sc((0.0, 0.0, 0.0)), sc((0.0, 0.0, 1.4))),
            ("Pelvis", "Root", sc((0.0, 0.0, 3.65)), sc((0.0, 0.0, 4.65))),
            ("Torso", "Pelvis", sc((0.0, 0.0, 4.45)), sc((0.0, 0.0, 8.65))),
            ("Head", "Torso", sc((0.0, 0.0, 8.80)), sc((0.0, 0.0, 10.60))),
            ("Arm_L", "Torso", sc((2.95, 0.0, 7.55)), sc((3.15, -0.4, 4.60))),
            ("Arm_R", "Torso", sc((-2.95, 0.0, 7.55)), sc((-3.15, -0.4, 4.60))),
            ("Leg_L", "Pelvis", sc((1.65, 0.0, 3.55)), sc((1.65, 0.0, 0.35))),
            ("Leg_R", "Pelvis", sc((-1.65, 0.0, 3.55)), sc((-1.65, 0.0, 0.35))),
            ("Weakpoint_1", "Head", sc((0.0, 0.0, 10.65)), sc((0.0, 0.0, 11.95))),
            ("Weakpoint_2", "Torso", sc((0.0, -2.25, 6.45)), sc((0.0, -2.25, 7.55))),
        ],
    )

    body_obj = body.to_object("BoilerHydrant_Body", arm_obj)
    wp1_obj = wp1.to_object("Weakpoint_1_SteamValve", arm_obj)
    wp2_obj = wp2.to_object("Weakpoint_2_BoilerCore", arm_obj)
    author_kaiju_animations(arm_obj, "boiler_hydrant")

    meta = {
        "boss_id": "boiler_hydrant",
        "filename": "boss_nyc_boiler_hydrant.glb",
        "display_name": "BOILER-HYDRANT LEVIATHAN",
        "city": "NYC WASHINGTON SQUARE",
        "target_height_m": target_h,
        "weakpoint_1": "Weakpoint_1_SteamValve",
        "weakpoint_2": "Weakpoint_2_BoilerCore",
    }
    return arm_obj, [body_obj, wp1_obj, wp2_obj], meta


# =============================================================================
# BOSS 2: JIHANKI-REX (TOKYO SHIBUYA SCRAMBLE - 13.0 m)
# =============================================================================

def build_boss_jihanki_rex() -> Tuple[bpy.types.Object, List[bpy.types.Object], Dict[str, Any]]:
    """
    Colossal Glowing Japanese Beverage Vending-Machine Kaiju Mech (13.0 m).
    Weakpoints:
      - `Weakpoint_1_DrinkBay`: Illuminated turquoise/amber glass display bay & drink can matrix
      - `Weakpoint_2_CoinCore`: Glowing electric-gold backlit coin-acceptor & dispenser core reactor
    """
    tex_visor = build_tex_jihanki_visor()
    tex_neon = build_tex_jihanki_neon_fin()
    tex_coin = build_tex_coin_price()

    mats = {
        "shibuya_red": make_pbr_material("Mat_JihankiRed", (0.70, 0.03, 0.04), metallic=0.18, roughness=0.20, coat=0.72),
        "pearl_white": make_pbr_material("Mat_JihankiPearl", (0.86, 0.88, 0.92), metallic=0.10, roughness=0.24, coat=0.55),
        "gunmetal": make_pbr_material("Mat_MechGunmetal", (0.04, 0.05, 0.07), metallic=0.82, roughness=0.36),
        "aluminum": make_pbr_material("Mat_BrushedAlum", (0.72, 0.76, 0.82), metallic=0.92, roughness=0.22),
        "rubber_tread": make_pbr_material("Mat_TreadRubber", (0.025, 0.028, 0.035), metallic=0.05, roughness=0.72),
        "cyan_neon": make_pbr_material(
            "Mat_ShibuyaCyanNeon", (0.02, 0.86, 1.0), metallic=0.0, roughness=0.12,
            emission_color=(0.02, 0.82, 1.0), emission_strength=2.8,
        ),
        "magenta_neon": make_pbr_material(
            "Mat_ShibuyaMagentaNeon", (1.0, 0.08, 0.54), metallic=0.0, roughness=0.12,
            emission_color=(1.0, 0.08, 0.52), emission_strength=2.6,
        ),
        "cold_blue": make_pbr_material(
            "Mat_ColdDrinkBar", (0.02, 0.42, 1.0), metallic=0.0, roughness=0.18,
            emission_color=(0.02, 0.45, 1.0), emission_strength=2.2,
        ),
        "hot_red": make_pbr_material(
            "Mat_HotDrinkBar", (1.0, 0.08, 0.05), metallic=0.0, roughness=0.18,
            emission_color=(1.0, 0.10, 0.04), emission_strength=2.2,
        ),
        "coin_gold": make_pbr_material(
            "Mat_CoinCoreGold", (1.0, 0.58, 0.03), metallic=0.35, roughness=0.14,
            emission_color=(1.0, 0.54, 0.02), emission_strength=2.8,
        ),
        "bay_backlight": make_pbr_material(
            "Mat_DrinkBayBacklight", (0.04, 0.34, 0.48), metallic=0.0, roughness=0.18,
            emission_color=(0.04, 0.52, 0.72), emission_strength=1.55,
        ),
        "visor_tex": make_pbr_material(
            "Mat_JihankiVisorTex", (0.85, 0.98, 1.0), metallic=0.0, roughness=0.10,
            image=tex_visor, emissive_from_image=True, emission_strength=1.45,
        ),
        "neon_fin_tex": make_pbr_material(
            "Mat_JihankiNeonFinTex", (0.95, 0.95, 1.0), metallic=0.0, roughness=0.14,
            image=tex_neon, emissive_from_image=True, emission_strength=1.9,
        ),
        "coin_price_tex": make_pbr_material(
            "Mat_CoinPriceTex", (1.0, 0.82, 0.22), metallic=0.0, roughness=0.12,
            image=tex_coin, emissive_from_image=True, emission_strength=1.7,
        ),
        # Saturated glossy metallic beverage can palettes!
        "can_teal": make_pbr_material("Mat_CanTeal", (0.02, 0.62, 0.68), metallic=0.68, roughness=0.18, coat=0.6),
        "can_gold": make_pbr_material("Mat_CanGold", (0.92, 0.58, 0.04), metallic=0.78, roughness=0.18, coat=0.6),
        "can_crimson": make_pbr_material("Mat_CanCrimson", (0.82, 0.04, 0.06), metallic=0.62, roughness=0.18, coat=0.6),
        "can_matcha": make_pbr_material("Mat_CanMatcha", (0.14, 0.64, 0.14), metallic=0.58, roughness=0.20, coat=0.55),
        "can_citrus": make_pbr_material("Mat_CanCitrus", (0.96, 0.32, 0.02), metallic=0.62, roughness=0.18, coat=0.6),
    }

    body = KaijuMeshBuilder(mats)
    wp1 = KaijuMeshBuilder(mats)  # Weakpoint_1_DrinkBay
    wp2 = KaijuMeshBuilder(mats)  # Weakpoint_2_CoinCore

    # --- 1. HEAVY ARMORED URBAN TREAD-LEGS (z = 0.0 -> 3.90 m) ---
    for side, bname in ((+1.0, "Leg_L"), (-1.0, "Leg_R")):
        lx = side * 1.78
        # Sculpted heavy tank-tread foot pod resting flush at z = 0.000
        body.add_chamfered_block(
            (1.36, 2.55, 0.96), mat="rubber_tread", bone=bname, loc=(lx, -0.10, 0.48), bevel_frac=0.26, segments=2,
        )
        # Sculpted red armored tread fender & front toe bumper
        body.add_chamfered_block(
            (1.48, 2.15, 0.54), mat="shibuya_red", bone=bname, loc=(lx, -0.05, 0.86), bevel_frac=0.22,
        )
        body.add_chamfered_block(
            (1.22, 0.62, 0.56), mat="pearl_white", bone=bname,
            loc=(lx, -1.24, 0.54), rot_deg=(18.0, 0.0, 0.0), bevel_frac=0.20,
        )
        # 4 Visible metallic road-wheel rollers along outer & inner track flanks
        for ry in (-0.82, -0.28, 0.26, 0.80):
            body.add_lathe(
                [(0.28, -0.74), (0.31, -0.68), (0.31, 0.68), (0.28, 0.74)],
                mat="aluminum", bone=bname, n_seg=12, loc=(lx, ry - 0.10, 0.36), rot_deg=(0.0, 90.0, 0.0),
            )
        # Chunky angular Tokyo mech shin armor (pearl white + red stripe + glowing cyan knee slit)
        body.add_curved_hull_z(
            [
                (1.05, 0.68, 0.76, -0.06),
                (1.85, 0.82, 0.88, -0.12),
                (2.68, 0.74, 0.78, -0.06),
            ],
            mat="pearl_white", bone=bname, loc=(lx, 0.0, 0.0), corner_r_frac=0.16,
        )
        body.add_chamfered_block((0.36, 0.26, 1.48), mat="shibuya_red", bone=bname, loc=(lx, -0.86, 1.88), bevel_frac=0.18)
        body.add_chamfered_block((0.92, 0.36, 0.68), mat="gunmetal", bone=bname, loc=(lx, -0.84, 2.66), bevel_frac=0.22)
        body.add_chamfered_block((0.68, 0.16, 0.16), mat="cyan_neon", bone=bname, loc=(lx, -0.98, 2.74), bevel_frac=0.20)
        # Armored mech thighs
        body.add_curved_hull_z(
            [
                (2.62, 0.62, 0.68, 0.0),
                (3.30, 0.76, 0.80, -0.04),
                (3.92, 0.68, 0.72, 0.0),
            ],
            mat="gunmetal", bone=bname, loc=(lx, 0.0, 0.0), corner_r_frac=0.18,
        )
        body.add_chamfered_block(
            (0.28, 1.02, 1.05), mat="shibuya_red", bone=bname,
            loc=(lx + side * 0.74, 0.0, 3.30), rot_deg=(0.0, side * -8.0, 0.0), bevel_frac=0.20,
        )

    # --- 2. PELVIS: ICONIC VENDING PICKUP DISPENSER CHUTE WAIST (z = 3.55 -> 4.95 m) ---
    body.add_curved_hull_z(
        [
            (3.55, 2.05, 1.12, 0.0),
            (4.25, 2.24, 1.24, -0.06),
            (4.92, 2.10, 1.18, 0.0),
        ],
        mat="shibuya_red", bone="Pelvis", corner_r_frac=0.16,
    )
    # Recessed iconic TAKE-OUT drink pickup bin flap on front pelvis!
    body.add_chamfered_block((2.75, 0.42, 0.88), mat="gunmetal", bone="Pelvis", loc=(0.0, -1.16, 4.18), bevel_frac=0.14)
    body.add_chamfered_block(
        (2.42, 0.16, 0.64), mat="aluminum", bone="Pelvis",
        loc=(0.0, -1.32, 4.22), rot_deg=(-12.0, 0.0, 0.0), bevel_frac=0.16,
    )
    # Side hip skirt armor wings
    for side in (+1.0, -1.0):
        body.add_chamfered_block(
            (0.42, 1.48, 0.92), mat="pearl_white", bone="Pelvis",
            loc=(side * 2.38, -0.02, 4.10), rot_deg=(0.0, side * 14.0, 0.0), bevel_frac=0.18,
        )

    # --- 3. TOWERING CURVED RED-AND-PEARL-WHITE VENDING CHASSIS TORSO (z = 4.82 -> 10.22 m) ---
    # Sculpted bowed curved vending monoblock (pearl-white upper, glossy Shibuya red frame & base)
    body.add_curved_hull_z(
        [
            (4.82, 2.02, 1.18, 0.08),
            (5.45, 2.26, 1.32, 0.02),
            (7.50, 2.36, 1.38, 0.00),
            (9.65, 2.28, 1.34, 0.02),
            (10.22, 2.02, 1.18, 0.06),
        ],
        mat="shibuya_red", bone="Torso", corner_r_frac=0.18, corner_segs=3,
    )
    # Pearl-white sculpted curved side & upper faceplate cowling wrapping the torso!
    body.add_curved_hull_z(
        [
            (6.48, 2.40, 1.30, -0.02),
            (8.20, 2.44, 1.32, -0.04),
            (9.95, 2.32, 1.24, 0.00),
            (10.26, 2.08, 1.12, 0.04),
        ],
        mat="pearl_white", bone="Torso", corner_r_frac=0.18, corner_segs=2,
    )
    # Flank ventilation louver banks & glowing cyan vertical accent strips
    for side in (+1.0, -1.0):
        body.add_louver_bank(
            1.42, 0.24, 1.85, 6, mat="gunmetal", bone="Torso",
            loc=(side * 2.42, 0.10, 6.20), rot_deg=(0.0, 0.0, side * 90.0),
        )
        body.add_chamfered_block(
            (0.16, 0.20, 3.20), mat="cyan_neon", bone="Torso",
            loc=(side * 2.38, -0.96, 8.15), bevel_frac=0.22,
        )
    # Back Industrial Chiller Radiator & Twin Freon Condenser Tanks!
    body.add_chamfered_block((2.85, 0.78, 3.30), mat="gunmetal", bone="Torso", loc=(0.0, 1.56, 7.65), bevel_frac=0.16)
    body.add_louver_bank(2.35, 0.24, 2.45, 7, mat="aluminum", bone="Torso", loc=(0.0, 1.94, 7.65))
    for side in (+1.0, -1.0):
        body.add_lathe(
            [(0.42, 5.20), (0.56, 5.45), (0.56, 6.85), (0.42, 7.10)],
            mat="aluminum", bone="Torso", n_seg=12, loc=(side * 1.10, 1.65, 0.0),
        )
    # Broad chamfered Tokyo mech shoulder pauldrons
    for side in (+1.0, -1.0):
        sx = side * 2.95
        body.add_chamfered_block(
            (1.36, 1.85, 1.42), mat="shibuya_red", bone="Torso",
            loc=(sx, 0.0, 9.28), rot_deg=(0.0, side * 14.0, 0.0), bevel_frac=0.22, segments=2,
        )
        body.add_chamfered_block(
            (1.12, 1.52, 0.36), mat="pearl_white", bone="Torso",
            loc=(sx + side * 0.10, 0.0, 9.96), rot_deg=(0.0, side * 14.0, 0.0), bevel_frac=0.22,
        )
        body.add_chamfered_block(
            (0.18, 1.38, 0.22), mat="cyan_neon", bone="Torso",
            loc=(sx + side * 0.68, 0.0, 9.35), rot_deg=(0.0, side * 14.0, 0.0), bevel_frac=0.20,
        )

    # --- 4. WEAKPOINT 1: ILLUMINATED GLASS DRINK-BAY CHEST MATRIX (z = 6.95 -> 9.65 m) ---
    # Glowing cyan-framed brushed-aluminum display showcase bezel
    bay_y = -1.36
    bay_z = 8.30
    wp1.add_chamfered_block((3.58, 0.36, 2.66), mat="aluminum", bone="Weakpoint_1", loc=(0.0, bay_y, bay_z), bevel_frac=0.14)
    # Glowing cyan neon showcase border rails (top, bottom, left, right)
    wp1.add_chamfered_block((3.44, 0.22, 0.14), mat="cyan_neon", bone="Weakpoint_1", loc=(0.0, bay_y - 0.14, bay_z + 1.24), bevel_frac=0.20)
    wp1.add_chamfered_block((3.44, 0.22, 0.14), mat="cyan_neon", bone="Weakpoint_1", loc=(0.0, bay_y - 0.14, bay_z - 1.24), bevel_frac=0.20)
    for side in (+1.0, -1.0):
        wp1.add_chamfered_block((0.14, 0.22, 2.54), mat="cyan_neon", bone="Weakpoint_1", loc=(side * 1.68, bay_y - 0.14, bay_z), bevel_frac=0.20)
    # Bright luminous inner showcase backlight panel
    wp1.add_chamfered_block((3.18, 0.10, 2.32), mat="bay_backlight", bone="Weakpoint_1", loc=(0.0, bay_y - 0.02, bay_z), bevel_frac=0.08)

    # 3 Tiered Display Shelves + Iconic Blue COLD / Red HOT bars + 21 Sculpted Beverage Cans!
    can_mats = ("can_teal", "can_gold", "can_crimson", "can_matcha", "can_citrus", "can_teal", "can_crimson")
    shelf_specs = [
        (bay_z + 0.48, "cold_blue", 0),
        (bay_z - 0.26, "cold_blue", 2),
        (bay_z - 1.00, "hot_red", 4),
    ]
    for sz, bar_mat, mat_shift in shelf_specs:
        # Shelf ledge + glowing COLD/HOT indicator strip
        wp1.add_chamfered_block((3.14, 0.42, 0.09), mat="aluminum", bone="Weakpoint_1", loc=(0.0, bay_y - 0.16, sz - 0.04), bevel_frac=0.20)
        wp1.add_chamfered_block((3.04, 0.12, 0.12), mat=bar_mat, bone="Weakpoint_1", loc=(0.0, bay_y - 0.36, sz - 0.08), bevel_frac=0.20)
        # 7 Individual sculpted cylindrical beverage cans per shelf!
        for ci in range(7):
            cx = -1.26 + ci * 0.42
            cm = can_mats[(ci + mat_shift) % len(can_mats)]
            wp1.add_lathe(
                [(0.12, 0.00), (0.15, 0.04), (0.15, 0.46), (0.12, 0.54), (0.13, 0.56)],
                mat=cm, bone="Weakpoint_1", n_seg=10,
                loc=(cx, bay_y - 0.22, sz + 0.01), rot_deg=(7.0, 0.0, 0.0), smooth=True,
            )

    # --- 5. WEAKPOINT 2: ELECTRIC-GOLD COIN-ACCEPTOR & CORE REACTOR (z = 5.30 -> 6.65 m) ---
    core_y = -1.42
    core_z = 5.95
    wp2.add_chamfered_block((2.32, 0.46, 1.24), mat="gunmetal", bone="Weakpoint_2", loc=(0.0, core_y, core_z), bevel_frac=0.16)
    wp2.add_chamfered_block((2.16, 0.18, 1.08), mat="gunmetal", bone="Weakpoint_2", loc=(0.0, core_y - 0.18, core_z), bevel_frac=0.18)
    # Central blazing electric-gold coin reactor lens & outer gold torus bezel!
    wp2.add_torus(0.45, 0.095, mat="coin_gold", bone="Weakpoint_2", n_major=20, n_minor=8, plane="XZ", loc=(0.0, core_y - 0.28, core_z))
    wp2.add_lathe(
        [(0.34, -0.06), (0.34, 0.14), (0.22, 0.24)],
        mat="coin_gold", bone="Weakpoint_2", n_seg=16, loc=(0.0, core_y - 0.26, core_z), rot_deg=(90.0, 0.0, 0.0),
    )
    # Sculpted glowing coin slot bezel & digital ¥150 price display (right) + illuminated buttons (left)
    wp2.add_textured_plate(0.68, 0.36, 0.12, mat="coin_price_tex", bone="Weakpoint_2", loc=(0.74, core_y - 0.30, core_z + 0.22))
    wp2.add_chamfered_block((0.36, 0.18, 0.42), mat="coin_gold", bone="Weakpoint_2", loc=(0.74, core_y - 0.28, core_z - 0.24), bevel_frac=0.22)
    wp2.add_chamfered_block((0.08, 0.12, 0.24), mat="gunmetal", bone="Weakpoint_2", loc=(0.74, core_y - 0.36, core_z - 0.24), bevel_frac=0.20)
    for bi in range(3):
        wp2.add_chamfered_block(
            (0.42, 0.14, 0.20), mat="cyan_neon" if bi < 2 else "hot_red", bone="Weakpoint_2",
            loc=(-0.74, core_y - 0.30, core_z + 0.28 - bi * 0.28), bevel_frac=0.22,
        )

    # --- 6. TWIN CHILLED-CAN ROTARY GATLING ARM PODS (Arm_L, Arm_R) ---
    for side, bname, fwd_tilt in ((+1.0, "Arm_L", 22.0), (-1.0, "Arm_R", 28.0)):
        ax = side * 3.18
        # Upper red-and-white mecha arm + dark mechanical elbow
        body.add_chamfered_block((0.92, 0.96, 1.75), mat="pearl_white", bone=bname, loc=(ax, 0.0, 8.05), bevel_frac=0.20)
        body.add_lathe(
            [(0.52, -0.52), (0.58, 0.0), (0.52, 0.52)],
            mat="gunmetal", bone=bname, n_seg=12, loc=(ax, -0.10, 7.00), rot_deg=(0.0, 90.0, 0.0),
        )
        # Gatling forearm receiver housing + frost-cyan ammo drum
        g_loc = (ax + side * 0.12, -0.78, 5.75)
        g_rot = (90.0 - fwd_tilt, 0.0, side * -5.0)
        g_mat = Euler(tuple(math.radians(a) for a in g_rot), "XYZ").to_matrix()
        g_v = Vector(g_loc)

        # Receiver chassis
        body.add_lathe(
            [(0.68, -1.15), (0.82, -0.95), (0.82, -0.15), (0.68, 0.05)],
            mat="shibuya_red", bone=bname, n_seg=14, loc=g_loc, rot_deg=g_rot,
        )
        # Glowing frost-cyan cooling collar ring around gatling breech
        c_pos = g_v + g_mat @ Vector((0.0, 0.0, -0.12))
        body.add_torus(0.76, 0.09, mat="cyan_neon", bone=bname, n_major=18, n_minor=8, loc=(c_pos.x, c_pos.y, c_pos.z), rot_deg=g_rot)
        # Side-mounted chilled-can drum magazine!
        d_pos = g_v + g_mat @ Vector((side * 0.78, 0.0, -0.62))
        body.add_lathe(
            [(0.44, -0.42), (0.48, -0.35), (0.48, 0.35), (0.44, 0.42)],
            mat="can_teal" if side > 0 else "can_gold", bone=bname, n_seg=12,
            loc=(d_pos.x, d_pos.y, d_pos.z), rot_deg=g_rot,
        )
        # 6 Individual Rotating Steel Gatling Barrels + Dual Perforated Barrel Clamps!
        for bk in range(6):
            ang = math.radians(bk * 60.0)
            bx_o = 0.40 * math.cos(ang)
            by_o = 0.40 * math.sin(ang)
            b_pos = g_v + g_mat @ Vector((bx_o, by_o, 0.0))
            body.add_lathe(
                [(0.115, -0.05), (0.115, 1.78), (0.135, 1.85), (0.095, 1.92)],
                mat="aluminum", bone=bname, n_seg=8, loc=(b_pos.x, b_pos.y, b_pos.z), rot_deg=g_rot,
            )
        for clamp_z, cmat in ((0.75, "gunmetal"), (1.58, "cyan_neon")):
            cl_pos = g_v + g_mat @ Vector((0.0, 0.0, clamp_z))
            body.add_torus(0.54, 0.085, mat=cmat, bone=bname, n_major=18, n_minor=8, loc=(cl_pos.x, cl_pos.y, cl_pos.z), rot_deg=g_rot)

    # --- 7. BACKLIT CYAN VISOR HEAD & ROOFTOP NEON JAPANESE SIGNAGE ANTENNA FINS (z = 10.15 -> 13.00 m) ---
    # Neck turret collar
    body.add_lathe(
        [(0.95, 10.05), (0.98, 10.42), (0.88, 10.52)],
        mat="gunmetal", bone="Head", n_seg=14,
    )
    # Angular pearl-white & red Tokyo mecha-kiosk head unit
    body.add_curved_hull_z(
        [
            (10.40, 1.24, 0.96, -0.04),
            (11.15, 1.38, 1.06, -0.08),
            (11.78, 1.22, 0.98, -0.02),
            (11.98, 0.98, 0.82, 0.04),
        ],
        mat="pearl_white", bone="Head", corner_r_frac=0.16,
    )
    # Sleek red brow crest visor overhang (cleared above cyan optical eyes & ¥150 readout!)
    body.add_chamfered_block(
        (2.68, 1.48, 0.32), mat="shibuya_red", bone="Head",
        loc=(0.0, -0.36, 11.84), rot_deg=(8.0, 0.0, 0.0), bevel_frac=0.22,
    )
    # BACKLIT CYAN DIGITAL PRICE / COIN-SLOT VISOR FACEPLATE (crisp ¥150 + glowing cyan eyes!)
    body.add_textured_plate(
        2.16, 0.96, 0.14, mat="visor_tex", bone="Head", loc=(0.0, -1.06, 11.08),
    )
    # Twin Bold Swept-Out Rooftop Neon Japanese Signage Kaiju Antenna Fins (soaring to 13.00 m!)
    for side in (+1.0, -1.0):
        # Dark steel structural V-fin blade frame
        body.add_chamfered_block(
            (0.30, 0.96, 1.88), mat="gunmetal", bone="Head",
            loc=(side * 1.32, 0.10, 12.22), rot_deg=(-12.0, side * 18.0, 0.0), bevel_frac=0.16,
        )
        # Glowing neon Japanese signage blade face (bold & crisp from front 3/4!)
        body.add_textured_plate(
            0.68, 1.66, 0.14, mat="neon_fin_tex", bone="Head",
            loc=(side * 1.32, -0.38, 12.24), rot_deg=(-12.0, side * 18.0, 0.0),
        )
        # Glowing hot-magenta & cyan top neon spire reaching exact 13.00 m!
        body.add_chamfered_block(
            (0.18, 0.42, 0.44), mat="magenta_neon", bone="Head",
            loc=(side * 1.56, 0.24, 12.96), rot_deg=(-12.0, side * 18.0, 0.0), bevel_frac=0.20,
        )
    # Central backlit rooftop crest signboard between fins
    body.add_chamfered_block((1.62, 0.40, 0.62), mat="shibuya_red", bone="Head", loc=(0.0, 0.0, 12.24), bevel_frac=0.18)
    body.add_chamfered_block((1.38, 0.18, 0.36), mat="cyan_neon", bone="Head", loc=(0.0, -0.18, 12.24), bevel_frac=0.18)

    # Normalize exact grounding (z_min = 0.000 m) & exact target height = 13.000 m
    target_h = 13.00
    all_builders = (body, wp1, wp2)
    z_min = min(b.bounds_z()[0] for b in all_builders)
    z_max = max(b.bounds_z()[1] for b in all_builders)
    scale = target_h / max(1e-4, z_max - z_min)
    for b in all_builders:
        b.shift_and_scale(-z_min, scale)

    def sc(pt: Tuple[float, float, float]) -> Tuple[float, float, float]:
        return (pt[0] * scale, pt[1] * scale, (pt[2] - z_min) * scale)

    arm_obj = build_kaiju_armature(
        "JihankiRex_Rig",
        [
            ("Root", None, sc((0.0, 0.0, 0.0)), sc((0.0, 0.0, 1.5))),
            ("Pelvis", "Root", sc((0.0, 0.0, 4.10)), sc((0.0, 0.0, 5.10))),
            ("Torso", "Pelvis", sc((0.0, 0.0, 4.90)), sc((0.0, 0.0, 10.05))),
            ("Head", "Torso", sc((0.0, 0.0, 10.25)), sc((0.0, 0.0, 12.75))),
            ("Arm_L", "Torso", sc((3.18, 0.0, 8.85)), sc((3.30, -0.4, 5.45))),
            ("Arm_R", "Torso", sc((-3.18, 0.0, 8.85)), sc((-3.30, -0.4, 5.45))),
            ("Leg_L", "Pelvis", sc((1.78, 0.0, 3.80)), sc((1.78, 0.0, 0.35))),
            ("Leg_R", "Pelvis", sc((-1.78, 0.0, 3.80)), sc((-1.78, 0.0, 0.35))),
            ("Weakpoint_1", "Torso", sc((0.0, -1.40, 8.30)), sc((0.0, -1.40, 9.45))),
            ("Weakpoint_2", "Torso", sc((0.0, -1.45, 5.95)), sc((0.0, -1.45, 6.65))),
        ],
    )

    body_obj = body.to_object("JihankiRex_Body", arm_obj)
    wp1_obj = wp1.to_object("Weakpoint_1_DrinkBay", arm_obj)
    wp2_obj = wp2.to_object("Weakpoint_2_CoinCore", arm_obj)
    author_kaiju_animations(arm_obj, "jihanki_rex")

    meta = {
        "boss_id": "jihanki_rex",
        "filename": "boss_tokyo_jihanki_rex.glb",
        "display_name": "JIHANKI-REX",
        "city": "TOKYO SHIBUYA SCRAMBLE",
        "target_height_m": target_h,
        "weakpoint_1": "Weakpoint_1_DrinkBay",
        "weakpoint_2": "Weakpoint_2_CoinCore",
    }
    return arm_obj, [body_obj, wp1_obj, wp2_obj], meta


# =============================================================================
# BOSS 3: CHRONO-BOX SOVEREIGN (LONDON SOHO COURTYARD - 12.2 m)
# =============================================================================

def build_boss_chrono_box() -> Tuple[bpy.types.Object, List[bpy.types.Object], Dict[str, Any]]:
    """
    Towering Crimson Jubilee K6 London Red Telephone-Box & Antique Westminster
    Brass Pocket-Watch Sentinel (12.2 m).
    Weakpoints:
      - `Weakpoint_1_OpalCrown`: Glowing imperial opal dome & 'TELEPHONE' frieze crown atop head
      - `Weakpoint_2_ClockCore`: Exposed spinning golden Westminster escapement gear-wheel heart
    """
    tex_phone = build_tex_k6_telephone()
    tex_clock = build_tex_westminster_clock()

    mats = {
        "k6_crimson": make_pbr_material("Mat_K6Crimson", (0.56, 0.022, 0.032), metallic=0.20, roughness=0.24, coat=0.68),
        "gilded_brass": make_pbr_material("Mat_WestminsterBrass", (0.88, 0.60, 0.14), metallic=0.94, roughness=0.20),
        "antique_bronze": make_pbr_material("Mat_AntiqueBronze", (0.065, 0.048, 0.036), metallic=0.84, roughness=0.36),
        "dark_iron": make_pbr_material("Mat_CastIronDark", (0.035, 0.038, 0.048), metallic=0.80, roughness=0.40),
        "opal_glass": make_pbr_material(
            "Mat_K6OpalGlass", (1.0, 0.86, 0.48), metallic=0.0, roughness=0.14,
            emission_color=(1.0, 0.72, 0.24), emission_strength=1.45,
        ),
        "opal_crown_glow": make_pbr_material(
            "Mat_OpalCrownBeacon", (1.0, 0.88, 0.44), metallic=0.05, roughness=0.10,
            emission_color=(1.0, 0.72, 0.14), emission_strength=2.8,
        ),
        "clock_core_glow": make_pbr_material(
            "Mat_ClockEscapementGlow", (1.0, 0.62, 0.05), metallic=0.42, roughness=0.14,
            emission_color=(1.0, 0.56, 0.04), emission_strength=3.0,
        ),
        "telephone_sign": make_pbr_material(
            "Mat_K6TelephoneSign", (1.0, 0.90, 0.66), metallic=0.0, roughness=0.14,
            image=tex_phone, emissive_from_image=True, emission_strength=1.30,
        ),
        "clock_face": make_pbr_material(
            "Mat_WestminsterClockFace", (0.98, 0.88, 0.64), metallic=0.0, roughness=0.14,
            image=tex_clock, emissive_from_image=True, emission_strength=1.05,
        ),
    }

    body = KaijuMeshBuilder(mats)
    wp1 = KaijuMeshBuilder(mats)  # Weakpoint_1_OpalCrown
    wp2 = KaijuMeshBuilder(mats)  # Weakpoint_2_ClockCore

    # --- 1. ARMORED BRASS-AND-CRIMSON HERALDIC LEGS (z = 0.0 -> 3.70 m) ---
    for side, bname in ((+1.0, "Leg_L"), (-1.0, "Leg_R")):
        lx = side * 1.56
        # Heavy Georgian cast-iron plinth sabaton foot grounded at z = 0.000
        body.add_curved_hull_z(
            [
                (0.00, 0.86, 1.12, -0.18),
                (0.32, 0.84, 1.08, -0.18),
                (0.56, 0.70, 0.86, -0.10),
                (0.76, 0.58, 0.68, -0.04),
            ],
            mat="dark_iron", bone=bname, loc=(lx, 0.0, 0.0), corner_r_frac=0.16,
        )
        # Gilded brass toe-plate trim & heraldic boot clasp
        body.add_chamfered_block(
            (1.14, 0.56, 0.42), mat="gilded_brass", bone=bname,
            loc=(lx, -1.04, 0.26), rot_deg=(12.0, 0.0, 0.0), bevel_frac=0.22,
        )
        # Tall crimson armored shin greave with fluted corner pilasters & brass piping
        body.add_curved_hull_z(
            [
                (0.72, 0.64, 0.66, -0.06),
                (1.55, 0.76, 0.76, -0.10),
                (2.38, 0.68, 0.70, -0.04),
            ],
            mat="k6_crimson", bone=bname, loc=(lx, 0.0, 0.0), corner_r_frac=0.16,
        )
        # Vertical gilded brass shin crest ridge
        body.add_chamfered_block((0.24, 0.24, 1.58), mat="gilded_brass", bone=bname, loc=(lx, -0.78, 1.56), bevel_frac=0.20)
        # Ornate circular brass clockwork gear-medallion knee guard!
        body.add_gear(
            0.52, 0.42, 0.18, 0.24, n_teeth=10, n_spokes=4,
            mat="gilded_brass", bone=bname, plane="XZ", loc=(lx, -0.78, 2.38),
        )
        # Articulated antique-bronze thigh + crimson heraldic hip tasset
        body.add_lathe(
            [(0.52, 2.42), (0.66, 2.95), (0.68, 3.65)],
            mat="antique_bronze", bone=bname, n_seg=10, loc=(lx, 0.0, 0.0), smooth=False,
        )
        body.add_chamfered_block(
            (0.32, 1.12, 1.15), mat="k6_crimson", bone=bname,
            loc=(lx + side * 0.64, -0.04, 3.12), rot_deg=(0.0, side * -12.0, 0.0), bevel_frac=0.18,
        )
        body.add_chamfered_block(
            (0.16, 0.92, 0.94), mat="gilded_brass", bone=bname,
            loc=(lx + side * 0.74, -0.04, 3.12), rot_deg=(0.0, side * -12.0, 0.0), bevel_frac=0.18,
        )

    # --- 2. PELVIS: K6 CAST-IRON PLINTH BELT & HERALDIC TABARD (z = 3.30 -> 4.55 m) ---
    body.add_curved_hull_z(
        [
            (3.32, 1.88, 1.24, 0.0),
            (3.92, 2.04, 1.38, 0.0),
            (4.52, 1.92, 1.30, 0.0),
        ],
        mat="dark_iron", bone="Pelvis", corner_r_frac=0.12,
    )
    # Gilded brass royal waist cornice band + front crimson tabard shield
    body.add_chamfered_block((4.16, 2.84, 0.28), mat="gilded_brass", bone="Pelvis", loc=(0.0, 0.0, 4.44), bevel_frac=0.20)
    body.add_chamfered_block((1.38, 0.36, 1.48), mat="k6_crimson", bone="Pelvis", loc=(0.0, -1.42, 3.62), bevel_frac=0.18)
    body.add_chamfered_block((0.88, 0.18, 0.88), mat="gilded_brass", bone="Pelvis", loc=(0.0, -1.56, 3.74), rot_deg=(0.0, 45.0, 0.0), bevel_frac=0.20)

    # --- 3. ICONIC JUBILEE K6 LONDON RED TELEPHONE-BOX TORSO (z = 4.48 -> 9.38 m) ---
    # Core dark interior housing behind the illuminated multi-pane K6 windows
    body.add_chamfered_block((3.40, 2.48, 4.78), mat="antique_bronze", bone="Torso", loc=(0.0, 0.0, 6.88), bevel_frac=0.06)
    # Heavy crimson K6 base plinth & top Georgian architrave cornice
    body.add_chamfered_block((3.92, 3.04, 0.56), mat="k6_crimson", bone="Torso", loc=(0.0, 0.0, 4.76), bevel_frac=0.12)
    body.add_chamfered_block((4.06, 3.16, 0.58), mat="k6_crimson", bone="Torso", loc=(0.0, 0.0, 9.10), bevel_frac=0.12)
    body.add_chamfered_block((4.22, 3.28, 0.22), mat="gilded_brass", bone="Torso", loc=(0.0, 0.0, 9.38), bevel_frac=0.20)

    # 4 ICONIC FLUTED K6 CAST-IRON CORNER PILASTERS!
    for sx in (-1.78, +1.78):
        for sy in (-1.34, +1.34):
            body.add_lathe(
                [(0.34, 4.65), (0.30, 4.95), (0.28, 8.85), (0.34, 9.15)],
                mat="k6_crimson", bone="Torso", n_seg=12, flute_amp=0.08, flute_freq=6,
                loc=(sx, sy, 0.0), smooth=False,
            )

    # ICONIC MULTI-PANE ILLUMINATED GOLDEN-CREAM K6 SIDE WINDOWS & FRONT WINDOW FRAME!
    # Left & Right flanks: glowing golden opal glass divided by crisp K6 crimson mullions & transoms
    for side in (+1.0, -1.0):
        wx = side * 1.76
        body.add_chamfered_block((0.18, 2.26, 3.68), mat="opal_glass", bone="Torso", loc=(wx, 0.0, 6.92), bevel_frac=0.08)
        # 2 vertical crimson mullions + 4 horizontal glazing bars on each flank!
        for my in (-0.52, 0.52):
            body.add_chamfered_block((0.26, 0.14, 3.82), mat="k6_crimson", bone="Torso", loc=(wx + side * 0.04, my, 6.92), bevel_frac=0.18)
        for mz in (5.58, 6.46, 7.36, 8.24):
            body.add_chamfered_block((0.26, 2.38, 0.14), mat="k6_crimson", bone="Torso", loc=(wx + side * 0.04, 0.0, mz), bevel_frac=0.18)

    # Front K6 door frame: glowing outer side panes + deep arched clockwork showcase bay in center!
    for side in (+1.0, -1.0):
        # Outer front vertical illuminated pane strips flanking the open clockwork heart
        body.add_chamfered_block((0.52, 0.22, 3.72), mat="opal_glass", bone="Torso", loc=(side * 1.28, -1.28, 6.92), bevel_frac=0.08)
        body.add_chamfered_block((0.18, 0.34, 3.86), mat="k6_crimson", bone="Torso", loc=(side * 0.98, -1.34, 6.92), bevel_frac=0.16)
        for mz in (5.58, 6.46, 7.36, 8.24):
            body.add_chamfered_block((0.68, 0.30, 0.14), mat="k6_crimson", bone="Torso", loc=(side * 1.28, -1.34, mz), bevel_frac=0.18)
    # Recessed dark clock-chamber backing behind the chest clockwork core so golden gears POP!
    body.add_chamfered_block((1.92, 0.14, 3.64), mat="dark_iron", bone="Torso", loc=(0.0, -1.16, 6.92), bevel_frac=0.08)
    # Brass ornate door handle & crimson cross-lintels framing top/bottom of chest window
    body.add_chamfered_block((3.44, 0.34, 0.22), mat="k6_crimson", bone="Torso", loc=(0.0, -1.36, 8.76), bevel_frac=0.16)
    body.add_chamfered_block((3.44, 0.34, 0.22), mat="k6_crimson", bone="Torso", loc=(0.0, -1.36, 5.12), bevel_frac=0.16)

    # Back Georgian paneled door + Giant Antique Brass Winding Key protruding from rear!
    body.add_chamfered_block((3.10, 0.28, 3.80), mat="k6_crimson", bone="Torso", loc=(0.0, 1.32, 6.92), bevel_frac=0.10)
    body.add_lathe(
        [(0.22, 0.0), (0.24, 1.15)], mat="gilded_brass", bone="Torso", n_seg=10,
        loc=(0.0, 1.45, 7.05), rot_deg=(-90.0, 0.0, 0.0),
    )
    for side in (+1.0, -1.0):
        body.add_torus(
            0.54, 0.12, mat="gilded_brass", bone="Torso", n_major=16, n_minor=8, plane="XZ",
            loc=(side * 0.56, 2.52, 7.05),
        )

    # Domed crimson & gilded-brass K6 pediment shoulder pauldrons (LOCAL Z CENTERED so rotation pivots at shoulder!)
    for side in (+1.0, -1.0):
        sx = side * 2.48
        body.add_curved_hull_z(
            [
                (-0.52, 0.86, 1.16, 0.0),
                (0.06, 0.96, 1.24, 0.0),
                (0.50, 0.72, 0.94, 0.0),
                (0.68, 0.44, 0.58, 0.0),
            ],
            mat="k6_crimson", bone="Torso", loc=(sx, 0.0, 8.62), rot_deg=(0.0, side * 14.0, 0.0), corner_r_frac=0.24,
        )
        body.add_chamfered_block(
            (1.78, 2.38, 0.22), mat="gilded_brass", bone="Torso",
            loc=(sx, 0.0, 8.22), rot_deg=(0.0, side * 14.0, 0.0), bevel_frac=0.20,
        )
        # Brass hinge mount anchoring pauldron solidly into K6 torso cornice
        body.add_chamfered_block(
            (0.95, 1.45, 0.82), mat="antique_bronze", bone="Torso",
            loc=(side * 2.04, 0.0, 8.25), bevel_frac=0.18,
        )

    # --- 4. WEAKPOINT 2: SPINNING GOLDEN WESTMINSTER ESCAPEMENT GEAR-WHEEL HEART (z = 5.65 -> 8.25 m) ---
    # Exposed blazing golden interlocking clockwork escapement right inside the K6 chest window!
    wp2.add_gear(
        1.12, 0.92, 0.26, 0.26, n_teeth=16, n_spokes=6,
        mat="gilded_brass", bone="Weakpoint_2", plane="XZ", loc=(0.0, -1.46, 6.95),
    )
    # Glowing radiant golden escapement balance ring & jewel heart!
    wp2.add_torus(0.68, 0.085, mat="clock_core_glow", bone="Weakpoint_2", n_major=22, n_minor=8, plane="XZ", loc=(0.0, -1.56, 6.95))
    wp2.add_lathe(
        [(0.34, -0.14), (0.38, 0.0), (0.34, 0.14), (0.18, 0.24)],
        mat="clock_core_glow", bone="Weakpoint_2", n_seg=16, loc=(0.0, -1.56, 6.95), rot_deg=(90.0, 0.0, 0.0),
    )
    # 2 Interlocking offset satellite planetary gears inside chest frame
    wp2.add_gear(
        0.54, 0.43, 0.14, 0.22, n_teeth=10, n_spokes=4,
        mat="clock_core_glow", bone="Weakpoint_2", plane="XZ", loc=(0.64, -1.36, 7.72),
    )
    wp2.add_gear(
        0.54, 0.43, 0.14, 0.22, n_teeth=10, n_spokes=4,
        mat="clock_core_glow", bone="Weakpoint_2", plane="XZ", loc=(-0.64, -1.36, 6.18),
    )

    # --- 5. LEFT ARM (ROTARY-DIAL BUCKLER SHIELD) & RIGHT ARM (SWINGING POCKET-WATCH PENDULUM HAMMER!) ---
    # Left Arm (`Arm_L`, +X)
    ax_l = 2.68
    body.add_lathe([(0.44, 6.50), (0.50, 7.20), (0.52, 8.15)], mat="antique_bronze", bone="Arm_L", n_seg=12, loc=(ax_l, 0.0, 0.0))
    body.add_chamfered_block((0.92, 0.96, 1.95), mat="k6_crimson", bone="Arm_L", loc=(ax_l + 0.12, -0.35, 5.45), rot_deg=(16.0, 0.0, 0.0), bevel_frac=0.22)
    body.add_chamfered_block((0.84, 0.90, 0.88), mat="gilded_brass", bone="Arm_L", loc=(ax_l + 0.14, -0.62, 4.35), rot_deg=(16.0, 0.0, 0.0), bevel_frac=0.22)
    # Sculpted Vintage London Rotary Telephone Dial Shield on outer left forearm!
    dial_loc = (ax_l + 0.72, -0.38, 5.45)
    body.add_lathe(
        [(0.96, -0.16), (1.06, -0.06), (1.06, 0.12), (0.94, 0.20)],
        mat="gilded_brass", bone="Arm_L", n_seg=22, loc=dial_loc, rot_deg=(0.0, 90.0, 0.0), smooth=False,
    )
    body.add_lathe(
        [(0.42, 0.12), (0.42, 0.24), (0.30, 0.28)],
        mat="opal_glass", bone="Arm_L", n_seg=14, loc=dial_loc, rot_deg=(0.0, 90.0, 0.0),
    )
    # 10 Rotary dial finger-hole rings around the buckler perimeter
    for dk in range(10):
        ang = math.radians(-115.0 + dk * 26.0)
        body.add_torus(
            0.12, 0.035, mat="dark_iron", bone="Arm_L", n_major=10, n_minor=6, plane="YZ",
            loc=(dial_loc[0] + 0.22, dial_loc[1] + 0.72 * math.cos(ang), dial_loc[2] + 0.72 * math.sin(ang)),
        )

    # Right Arm (`Arm_R`, -X) holding MASSIVE SWINGING BRASS POCKET-WATCH PENDULUM HAMMER!
    ax_r = -2.68
    body.add_lathe([(0.44, 6.50), (0.50, 7.20), (0.52, 8.15)], mat="antique_bronze", bone="Arm_R", n_seg=12, loc=(ax_r, 0.0, 0.0))
    body.add_chamfered_block(
        (0.92, 0.96, 1.95), mat="k6_crimson", bone="Arm_R",
        loc=(ax_r - 0.12, -0.45, 5.55), rot_deg=(28.0, 0.0, 0.0), bevel_frac=0.22,
    )
    body.add_chamfered_block(
        (0.86, 0.92, 0.88), mat="gilded_brass", bone="Arm_R",
        loc=(ax_r - 0.16, -0.92, 4.55), rot_deg=(28.0, 0.0, 0.0), bevel_frac=0.22,
    )

    # MASSIVE WESTMINSTER BRASS POCKET-WATCH PENDULUM HAMMER!
    # Haft held diagonally forward & downward from right gauntlet, head poised at z ~ 2.15 m (well clear of floor!)
    haft_p0 = Vector((ax_r - 0.18, 0.25, 5.75))     # Upper pommel behind hand
    haft_p1 = Vector((ax_r - 0.35, -2.55, 2.35))    # Lower junction into giant pocket-watch hammerhead
    body.add_pipe_path([(haft_p0.x, haft_p0.y, haft_p0.z), (haft_p1.x, haft_p1.y, haft_p1.z)], 0.19, mat="gilded_brass", bone="Arm_R", n_seg=12)
    # Ornate pommel finial & grip collars
    body.add_lathe(
        [(0.32, 0.0), (0.40, 0.18), (0.28, 0.38)], mat="gilded_brass", bone="Arm_R", n_seg=10,
        loc=(haft_p0.x, haft_p0.y, haft_p0.z), rot_deg=(-48.0, 0.0, 0.0),
    )
    # Colossal Antique Brass Pocket-Watch Hammerhead (radius 1.22 m!)
    wh = Vector((ax_r - 0.38, -2.95, 1.85))
    # Main chamfered gilded-brass pocket-watch case (rotated facing slightly toward hero 3/4 camera!)
    wh_rot_y = -24.0
    body.add_lathe(
        [
            (0.96, -0.52),
            (1.22, -0.34),
            (1.28, 0.00),
            (1.22, 0.34),
            (0.96, 0.52),
        ],
        mat="gilded_brass", bone="Arm_R", n_seg=24,
        loc=(wh.x, wh.y, wh.z), rot_deg=(90.0, 0.0, wh_rot_y), smooth=True,
    )
    # Beveled crimson rim band & brass crown/bow at the neck of the pocket watch
    body.add_torus(1.26, 0.12, mat="k6_crimson", bone="Arm_R", n_major=24, n_minor=8, plane="XZ", loc=(wh.x, wh.y, wh.z), rot_deg=(0.0, 0.0, wh_rot_y))
    # Crisp glowing Roman Numeral Westminster Clock Face on FRONT & BACK of the pocket-watch hammer!
    fwd_n = Euler((0.0, 0.0, math.radians(wh_rot_y)), "XYZ").to_matrix() @ Vector((0.0, -0.52, 0.0))
    body.add_textured_disc(
        0.94, 0.08, mat="clock_face", bone="Arm_R",
        loc=(wh.x + fwd_n.x, wh.y + fwd_n.y, wh.z), rot_deg=(0.0, 0.0, wh_rot_y), n_seg=24,
    )
    body.add_textured_disc(
        0.94, 0.08, mat="clock_face", bone="Arm_R",
        loc=(wh.x - fwd_n.x, wh.y - fwd_n.y, wh.z), rot_deg=(0.0, 0.0, wh_rot_y + 180.0), n_seg=24,
    )
    # Pocket-watch bow ring & knurled winding crown collar
    body.add_torus(0.46, 0.09, mat="gilded_brass", bone="Arm_R", n_major=16, n_minor=8, plane="XZ", loc=(wh.x, wh.y + 0.55, wh.z + 1.05))

    # --- 6. CROWNED TIMEPIECE HEAD (z = 9.35 -> 10.62 m) ---
    body.add_curved_hull_z(
        [
            (9.35, 1.32, 1.18, 0.0),
            (10.05, 1.44, 1.28, 0.0),
            (10.58, 1.38, 1.24, 0.0),
        ],
        mat="k6_crimson", bone="Head", corner_r_frac=0.14,
    )
    # Antique brass faceplate visor with glowing horological aperture eyes
    body.add_chamfered_block((1.96, 0.34, 0.92), mat="antique_bronze", bone="Head", loc=(0.0, -1.24, 9.96), bevel_frac=0.18)
    for side in (+1.0, -1.0):
        body.add_torus(0.28, 0.06, mat="gilded_brass", bone="Head", n_major=16, n_minor=8, plane="XZ", loc=(side * 0.48, -1.40, 10.02))
        body.add_lathe(
            [(0.22, -0.05), (0.22, 0.08)], mat="clock_core_glow", bone="Head", n_seg=12,
            loc=(side * 0.48, -1.39, 10.02), rot_deg=(90.0, 0.0, 0.0),
        )
        # Brass ear-gear medallions
        body.add_gear(0.40, 0.32, 0.14, 0.18, n_teeth=8, n_spokes=4, mat="gilded_brass", bone="Head", plane="YZ", loc=(side * 1.48, 0.0, 9.98))

    # --- 7. WEAKPOINT 1: ILLUMINATED IMPERIAL OPAL DOME & 'TELEPHONE' FRIEZE CROWN (z = 10.55 -> 12.20 m) ---
    # Iconic 4-sided K6 illuminated 'TELEPHONE' transom frieze box!
    wp1.add_chamfered_block((3.12, 2.52, 0.68), mat="k6_crimson", bone="Weakpoint_1", loc=(0.0, 0.0, 10.90), bevel_frac=0.10)
    # Crisp backlit 'TELEPHONE' opal signage on front, back, left, and right!
    wp1.add_textured_plate(2.68, 0.50, 0.10, mat="telephone_sign", bone="Weakpoint_1", loc=(0.0, -1.27, 10.90))
    wp1.add_textured_plate(2.68, 0.50, 0.10, mat="telephone_sign", bone="Weakpoint_1", loc=(0.0, 1.27, 10.90), rot_deg=(0.0, 0.0, 180.0))
    wp1.add_textured_plate(2.08, 0.50, 0.10, mat="telephone_sign", bone="Weakpoint_1", loc=(1.57, 0.0, 10.90), rot_deg=(0.0, 0.0, 90.0))
    wp1.add_textured_plate(2.08, 0.50, 0.10, mat="telephone_sign", bone="Weakpoint_1", loc=(-1.57, 0.0, 10.90), rot_deg=(0.0, 0.0, -90.0))
    # Signature Sir Giles Gilbert Scott domed K6 roof + glowing imperial brass & opal crown lantern!
    wp1.add_curved_hull_z(
        [
            (11.20, 1.66, 1.36, 0.0),
            (11.46, 1.54, 1.26, 0.0),
            (11.68, 1.18, 0.98, 0.0),
            (11.82, 0.68, 0.58, 0.0),
        ],
        mat="k6_crimson", bone="Weakpoint_1", corner_r_frac=0.26, corner_segs=3,
    )
    # Glowing imperial opal dome beacon + ornate gilded brass Tudor crown arches reaching 12.20 m!
    wp1.add_lathe(
        [(0.78, 11.60), (0.90, 11.82), (0.74, 12.06), (0.38, 12.20), (0.16, 12.30)],
        mat="opal_crown_glow", bone="Weakpoint_1", n_seg=18, smooth=True,
    )
    wp1.add_torus(0.86, 0.095, mat="gilded_brass", bone="Weakpoint_1", n_major=20, n_minor=8, loc=(0.0, 0.0, 11.68))
    # 4 Gilded brass imperial crown arch ribs embracing the glowing opal lantern!
    for c_ang in (0.0, 90.0):
        wp1.add_torus(
            0.84, 0.06, mat="gilded_brass", bone="Weakpoint_1", n_major=18, n_minor=6,
            plane="XZ", loc=(0.0, 0.0, 11.72), rot_deg=(0.0, 0.0, c_ang),
        )
    wp1.add_lathe(
        [(0.20, 12.16), (0.14, 12.38), (0.04, 12.50)], mat="gilded_brass", bone="Weakpoint_1", n_seg=8,
    )

    # Normalize exact grounding (z_min = 0.000 m) & exact target height = 12.200 m
    target_h = 12.20
    all_builders = (body, wp1, wp2)
    z_min = min(b.bounds_z()[0] for b in all_builders)
    z_max = max(b.bounds_z()[1] for b in all_builders)
    scale = target_h / max(1e-4, z_max - z_min)
    for b in all_builders:
        b.shift_and_scale(-z_min, scale)

    def sc(pt: Tuple[float, float, float]) -> Tuple[float, float, float]:
        return (pt[0] * scale, pt[1] * scale, (pt[2] - z_min) * scale)

    arm_obj = build_kaiju_armature(
        "ChronoBox_Rig",
        [
            ("Root", None, sc((0.0, 0.0, 0.0)), sc((0.0, 0.0, 1.4))),
            ("Pelvis", "Root", sc((0.0, 0.0, 3.85)), sc((0.0, 0.0, 4.75))),
            ("Torso", "Pelvis", sc((0.0, 0.0, 4.55)), sc((0.0, 0.0, 9.25))),
            ("Head", "Torso", sc((0.0, 0.0, 9.35)), sc((0.0, 0.0, 10.65))),
            ("Arm_L", "Torso", sc((2.68, 0.0, 8.15)), sc((2.80, -0.4, 4.50))),
            ("Arm_R", "Torso", sc((-2.68, 0.0, 8.15)), sc((-2.85, -0.6, 4.50))),
            ("Leg_L", "Pelvis", sc((1.56, 0.0, 3.60)), sc((1.56, 0.0, 0.35))),
            ("Leg_R", "Pelvis", sc((-1.56, 0.0, 3.60)), sc((-1.56, 0.0, 0.35))),
            ("Weakpoint_1", "Head", sc((0.0, 0.0, 10.65)), sc((0.0, 0.0, 12.15))),
            ("Weakpoint_2", "Torso", sc((0.0, -1.46, 6.95)), sc((0.0, -1.46, 8.05))),
        ],
    )

    body_obj = body.to_object("ChronoBox_Body", arm_obj)
    wp1_obj = wp1.to_object("Weakpoint_1_OpalCrown", arm_obj)
    wp2_obj = wp2.to_object("Weakpoint_2_ClockCore", arm_obj)
    author_kaiju_animations(arm_obj, "chrono_box")

    meta = {
        "boss_id": "chrono_box",
        "filename": "boss_london_chrono_box.glb",
        "display_name": "CHRONO-BOX SOVEREIGN",
        "city": "LONDON SOHO COURTYARD",
        "target_height_m": target_h,
        "weakpoint_1": "Weakpoint_1_OpalCrown",
        "weakpoint_2": "Weakpoint_2_ClockCore",
    }
    return arm_obj, [body_obj, wp1_obj, wp2_obj], meta


# =============================================================================
# BOSS 4: AMPSTACK-KAIJU (SEOUL HONGDAE ALLEY - 12.2 m)
# =============================================================================

def build_boss_ampstack_kaiju() -> Tuple[bpy.types.Object, List[bpy.types.Object], Dict[str, Any]]:
    """
    Towering Marshall Full-Stack Guitar Amplifier & Vintage Boombox Cassette-Deck
    Colossus (12.2 m).
    Weakpoints:
      - `Weakpoint_1_Subwoofer`: Twin luminous gold-ringed bronze-cone bass subwoofer domes
      - `Weakpoint_2_CassetteCore`: Glowing neon-violet & amber spinning dual-reel cassette core
    """
    tex_vu = build_tex_vu_meter()
    tex_grille = build_tex_amp_grille()

    mats = {
        "tolex_black": make_pbr_material("Mat_AmpTolexBlack", (0.022, 0.024, 0.030), metallic=0.16, roughness=0.44, coat=0.22),
        "amp_grille": make_pbr_material("Mat_AmpGrilleCloth", (0.08, 0.075, 0.070), metallic=0.14, roughness=0.72, image=tex_grille),
        "marshall_gold": make_pbr_material("Mat_MarshallGold", (0.88, 0.62, 0.14), metallic=0.94, roughness=0.20),
        "silver_deck": make_pbr_material("Mat_VintageSilver", (0.72, 0.76, 0.82), metallic=0.92, roughness=0.22),
        "bronze_cone": make_pbr_material("Mat_SubwooferBronze", (0.58, 0.28, 0.08), metallic=0.90, roughness=0.24),
        "rubber_surround": make_pbr_material("Mat_SpeakerRubber", (0.018, 0.020, 0.024), metallic=0.04, roughness=0.65),
        "gold_glow": make_pbr_material(
            "Mat_SubwooferGoldGlow", (1.0, 0.58, 0.04), metallic=0.28, roughness=0.14,
            emission_color=(1.0, 0.54, 0.02), emission_strength=2.7,
        ),
        "neon_violet": make_pbr_material(
            "Mat_CassetteNeonViolet", (0.50, 0.02, 1.0), metallic=0.10, roughness=0.12,
            emission_color=(0.52, 0.02, 1.0), emission_strength=2.1,
        ),
        "amber_reel": make_pbr_material(
            "Mat_CassetteAmberGlow", (1.0, 0.48, 0.02), metallic=0.22, roughness=0.16,
            emission_color=(1.0, 0.44, 0.02), emission_strength=2.4,
        ),
        "tube_orange": make_pbr_material(
            "Mat_VacuumTubeGlow", (1.0, 0.30, 0.02), metallic=0.0, roughness=0.14,
            emission_color=(1.0, 0.26, 0.02), emission_strength=3.0,
        ),
        "vu_visor": make_pbr_material(
            "Mat_VUMeterVisor", (1.0, 1.0, 1.0), metallic=0.0, roughness=0.10,
            image=tex_vu, emissive_from_image=True, emission_strength=1.85,
        ),
    }

    body = KaijuMeshBuilder(mats)
    wp1 = KaijuMeshBuilder(mats)  # Weakpoint_1_Subwoofer
    wp2 = KaijuMeshBuilder(mats)  # Weakpoint_2_CassetteCore

    # --- 1. HEAVY AMP-CASE LEGS (z = 0.0 -> 3.68 m) ---
    for side, bname in ((+1.0, "Leg_L"), (-1.0, "Leg_R")):
        lx = side * 1.74
        # Road-case amp-cabinet foot grounded flush at z = 0.000
        body.add_chamfered_block((1.48, 2.28, 0.78), mat="tolex_black", bone=bname, loc=(lx, -0.14, 0.39), bevel_frac=0.14, segments=2)
        # Gleaming brass road-case corner protectors on foot corners!
        for cx in (-0.68, 0.68):
            for cy in (-1.22, 0.94):
                body.add_chamfered_block((0.26, 0.26, 0.30), mat="marshall_gold", bone=bname, loc=(lx + cx, cy, 0.66), bevel_frac=0.24)
        # Front gold piping & recessed chrome side carry bar
        body.add_chamfered_block((1.24, 0.14, 0.14), mat="marshall_gold", bone=bname, loc=(lx, -1.26, 0.52), bevel_frac=0.20)
        body.add_chamfered_block((0.18, 0.88, 0.20), mat="silver_deck", bone=bname, loc=(lx + side * 0.76, -0.10, 0.42), bevel_frac=0.20)

        # Angled Marshall 4x12 speaker-cabinet shins!
        body.add_curved_hull_z(
            [
                (0.76, 0.66, 0.78, -0.04),
                (1.62, 0.78, 0.86, -0.10),
                (2.42, 0.72, 0.78, -0.04),
            ],
            mat="tolex_black", bone=bname, loc=(lx, 0.0, 0.0), corner_r_frac=0.12,
        )
        # Front woven speaker grille panel + gold piping border + mini bass reflex port!
        body.add_chamfered_block((1.16, 0.16, 1.38), mat="amp_grille", bone=bname, loc=(lx, -0.82, 1.60), bevel_frac=0.10)
        body.add_torus(0.38, 0.06, mat="marshall_gold", bone=bname, n_major=18, n_minor=8, plane="XZ", loc=(lx, -0.88, 1.56))
        body.add_lathe(
            [(0.32, -0.04), (0.20, 0.08), (0.14, 0.14)],
            mat="bronze_cone", bone=bname, n_seg=14, loc=(lx, -0.86, 1.56), rot_deg=(90.0, 0.0, 0.0),
        )
        # Flight-case knee latch & silver aluminum knee block
        body.add_chamfered_block((1.08, 0.48, 0.56), mat="silver_deck", bone=bname, loc=(lx, -0.78, 2.48), bevel_frac=0.20)
        body.add_chamfered_block((0.72, 0.16, 0.16), mat="neon_violet", bone=bname, loc=(lx, -1.00, 2.48), bevel_frac=0.20)
        # Heavy flight-case thighs + coiled guitar-cable power conduit
        body.add_curved_hull_z(
            [
                (2.44, 0.62, 0.68, 0.0),
                (3.12, 0.74, 0.76, -0.02),
                (3.68, 0.68, 0.70, 0.0),
            ],
            mat="tolex_black", bone=bname, loc=(lx, 0.0, 0.0), corner_r_frac=0.14,
        )
        body.add_pipe_path(
            [
                (lx + side * 0.68, 0.12, 1.05),
                (lx + side * 0.96, 0.24, 1.85),
                (lx + side * 0.94, 0.14, 2.75),
                (lx + side * 0.66, 0.04, 3.45),
            ],
            radius=0.12, mat="marshall_gold", bone=bname, n_seg=8,
        )

    # --- 2. PELVIS: BRUSHED-ALUMINUM FLIGHT-CASE WAIST CHASSIS (z = 3.30 -> 4.52 m) ---
    body.add_curved_hull_z(
        [
            (3.32, 2.02, 1.18, 0.0),
            (3.92, 2.22, 1.28, -0.04),
            (4.52, 2.12, 1.24, 0.0),
        ],
        mat="silver_deck", bone="Pelvis", corner_r_frac=0.12,
    )
    body.add_chamfered_block((3.82, 0.24, 0.22), mat="neon_violet", bone="Pelvis", loc=(0.0, -1.26, 3.92), bevel_frac=0.20)
    body.add_chamfered_block((1.54, 0.42, 0.92), mat="tolex_black", bone="Pelvis", loc=(0.0, -1.22, 3.88), bevel_frac=0.18)
    body.add_chamfered_block((1.16, 0.18, 0.24), mat="marshall_gold", bone="Pelvis", loc=(0.0, -1.42, 3.98), bevel_frac=0.18)

    # --- 3. MASSIVE MARSHALL FULL-STACK SPEAKER-CABINET TORSO (z = 4.46 -> 9.48 m) ---
    # Lower straight cab + Upper slightly slanted Marshall 4x12 cab silhouette!
    body.add_curved_hull_z(
        [
            (4.46, 2.16, 1.28, 0.00),
            (6.50, 2.34, 1.38, -0.02),
            (8.55, 2.38, 1.32, 0.06),
            (9.48, 2.24, 1.20, 0.12),
        ],
        mat="tolex_black", bone="Torso", corner_r_frac=0.12, corner_segs=2,
    )
    # Textured acoustic speaker grille cloth face covering the upper/mid chest cabinet
    body.add_chamfered_block((4.18, 0.16, 3.85), mat="amp_grille", bone="Torso", loc=(0.0, -1.28, 6.72), bevel_frac=0.08)

    # Gleaming MARSHALL GOLD PIPING BORDER RAILS & BRASS CORNER PROTECTORS!
    body.add_chamfered_block((4.52, 0.18, 0.16), mat="marshall_gold", bone="Torso", loc=(0.0, -1.36, 8.72), bevel_frac=0.20)
    body.add_chamfered_block((4.52, 0.18, 0.16), mat="marshall_gold", bone="Torso", loc=(0.0, -1.36, 4.62), bevel_frac=0.20)
    for side in (+1.0, -1.0):
        body.add_chamfered_block((0.16, 0.18, 4.22), mat="marshall_gold", bone="Torso", loc=(side * 2.26, -1.36, 6.67), bevel_frac=0.20)
        # Sculpted brass corner protectors at all 4 front corners
        for cz in (4.62, 9.32):
            body.add_chamfered_block((0.46, 0.46, 0.46), mat="marshall_gold", bone="Torso", loc=(side * 2.22, -1.16, cz), bevel_frac=0.24)
            body.add_chamfered_block((0.46, 0.46, 0.46), mat="marshall_gold", bone="Torso", loc=(side * 2.22, 1.18, cz), bevel_frac=0.24)

    # Iconic Brushed-Gold Marshall Control Faceplate Strip across top chest brow (z = 8.95 m) + 8 Knurled Knobs!
    body.add_chamfered_block((4.24, 0.24, 0.56), mat="marshall_gold", bone="Torso", loc=(0.0, -1.24, 9.04), bevel_frac=0.14)
    for ki in range(8):
        kx = -1.68 + ki * 0.48
        body.add_lathe(
            [(0.12, 0.0), (0.13, 0.14), (0.10, 0.22)],
            mat="tolex_black" if ki != 7 else "tube_orange", bone="Torso", n_seg=10,
            loc=(kx, -1.34, 9.04), rot_deg=(90.0, 0.0, 0.0),
        )
        body.add_lathe(
            [(0.09, 0.18), (0.09, 0.24)],
            mat="marshall_gold", bone="Torso", n_seg=8,
            loc=(kx, -1.34, 9.04), rot_deg=(90.0, 0.0, 0.0),
        )

    # Back Exposed Glowing EL34 Vacuum-Tube Power Amp Bay & Steel Cage!
    body.add_chamfered_block((3.45, 0.62, 2.25), mat="silver_deck", bone="Torso", loc=(0.0, 1.48, 7.55), bevel_frac=0.14)
    for ti in range(6):
        tx = -1.25 + ti * 0.50
        body.add_lathe(
            [(0.14, 6.75), (0.18, 6.95), (0.18, 7.95), (0.13, 8.20), (0.06, 8.32)],
            mat="tube_orange", bone="Torso", n_seg=10, loc=(tx, 1.72, 0.0),
        )
    # Protective steel cage bars over vacuum tubes
    for bz in (7.10, 7.75, 8.35):
        body.add_chamfered_block((3.25, 0.12, 0.10), mat="tolex_black", bone="Torso", loc=(0.0, 1.98, bz), bevel_frac=0.20)

    # Chunky Angled Stage-Monitor Shoulder Pauldrons!
    for side in (+1.0, -1.0):
        sx = side * 2.98
        body.add_chamfered_block(
            (1.42, 1.88, 1.38), mat="tolex_black", bone="Torso",
            loc=(sx, 0.0, 8.68), rot_deg=(0.0, side * 16.0, 0.0), bevel_frac=0.18, segments=2,
        )
        body.add_chamfered_block(
            (1.18, 1.56, 0.22), mat="marshall_gold", bone="Torso",
            loc=(sx + side * 0.12, 0.0, 9.34), rot_deg=(0.0, side * 16.0, 0.0), bevel_frac=0.20,
        )
        # Horn tweeter port on front of each shoulder monitor!
        body.add_chamfered_block(
            (0.92, 0.24, 0.58), mat="silver_deck", bone="Torso",
            loc=(sx, -0.94, 8.70), rot_deg=(0.0, side * 16.0, 0.0), bevel_frac=0.18,
        )
        body.add_chamfered_block(
            (0.68, 0.14, 0.34), mat="neon_violet", bone="Torso",
            loc=(sx, -1.04, 8.70), rot_deg=(0.0, side * 16.0, 0.0), bevel_frac=0.18,
        )

    # --- 4. WEAKPOINT 1: TWIN LUMINOUS GOLD-RINGED BRONZE-CONE BASS SUBWOOFERS (z = 6.75 -> 8.65 m) ---
    for side in (+1.0, -1.0):
        sx = side * 1.12
        sy = -1.36
        sz = 7.62
        # Heavy sculpted cast-aluminum speaker basket flange + 8 mounting bolts
        wp1.add_lathe(
            [(0.86, -0.06), (0.98, 0.02), (0.98, 0.16), (0.86, 0.22)],
            mat="silver_deck", bone="Weakpoint_1", n_seg=22, loc=(sx, sy, sz), rot_deg=(90.0, 0.0, 0.0), smooth=False,
        )
        wp1.add_bolt_ring((sx, sy - 0.18, sz), 0.90, 8, 0.055, 0.08, mat="marshall_gold", bone="Weakpoint_1", axis="Y")
        # Corrugated rubber surround roll
        wp1.add_torus(0.78, 0.11, mat="rubber_surround", bone="Weakpoint_1", n_major=22, n_minor=8, plane="XZ", loc=(sx, sy - 0.16, sz))
        # Luminous glowing gold acoustic halo ring!
        wp1.add_torus(0.84, 0.065, mat="gold_glow", bone="Weakpoint_1", n_major=24, n_minor=8, plane="XZ", loc=(sx, sy - 0.22, sz))
        # Deep sculpted bronze parabolic speaker cone + blazing glowing center dust-cap dome!
        wp1.add_lathe(
            [(0.74, -0.14), (0.56, 0.02), (0.34, 0.18), (0.28, 0.20)],
            mat="bronze_cone", bone="Weakpoint_1", n_seg=20, loc=(sx, sy - 0.06, sz), rot_deg=(90.0, 0.0, 0.0), smooth=True,
        )
        wp1.add_lathe(
            [(0.34, -0.04), (0.32, 0.12), (0.22, 0.24), (0.08, 0.30)],
            mat="gold_glow", bone="Weakpoint_1", n_seg=18, loc=(sx, sy - 0.16, sz), rot_deg=(90.0, 0.0, 0.0), smooth=True,
        )

    # --- 5. WEAKPOINT 2: GLOWING NEON-VIOLET & AMBER DUAL-REEL CASSETTE CORE (z = 4.78 -> 6.32 m) ---
    cy = -1.42
    cz = 5.56
    # Vintage brushed-silver boombox cassette deck housing & chrome bezel
    wp2.add_chamfered_block((2.76, 0.44, 1.38), mat="silver_deck", bone="Weakpoint_2", loc=(0.0, cy, cz), bevel_frac=0.14)
    wp2.add_chamfered_block((2.46, 0.18, 1.06), mat="tolex_black", bone="Weakpoint_2", loc=(0.0, cy - 0.18, cz + 0.06), bevel_frac=0.12)
    # Glowing neon-violet cassette window border & tape bridge
    wp2.add_chamfered_block((2.32, 0.12, 0.10), mat="neon_violet", bone="Weakpoint_2", loc=(0.0, cy - 0.26, cz + 0.56), bevel_frac=0.20)
    wp2.add_chamfered_block((2.32, 0.12, 0.10), mat="neon_violet", bone="Weakpoint_2", loc=(0.0, cy - 0.26, cz - 0.42), bevel_frac=0.20)
    wp2.add_chamfered_block((1.24, 0.10, 0.38), mat="neon_violet", bone="Weakpoint_2", loc=(0.0, cy - 0.24, cz + 0.08), bevel_frac=0.18)
    # TWIN EXPOSED GLOWING SPINNING SPOKED TAPE REELS (neon-violet & amber)!
    for side, rmat in ((+1.0, "amber_reel"), (-1.0, "amber_reel")):
        wp2.add_gear(
            0.44, 0.36, 0.14, 0.18, n_teeth=8, n_spokes=4,
            mat=rmat, bone="Weakpoint_2", plane="XZ", loc=(side * 0.64, cy - 0.28, cz + 0.08),
        )
        wp2.add_torus(0.46, 0.05, mat="neon_violet", bone="Weakpoint_2", n_major=18, n_minor=6, plane="XZ", loc=(side * 0.64, cy - 0.32, cz + 0.08))
    # 5 Chunky metallic boombox mechanical transport buttons underneath (PLAY/REC/FF/REW/EJECT)
    for bi in range(5):
        bx = -0.88 + bi * 0.44
        bmat = "tube_orange" if bi == 1 else "silver_deck"
        wp2.add_chamfered_block((0.32, 0.24, 0.20), mat=bmat, bone="Weakpoint_2", loc=(bx, cy - 0.26, cz - 0.56), rot_deg=(-12.0, 0.0, 0.0), bevel_frac=0.20)

    # --- 6. HEAVY ACOUSTIC SPEAKER-HORN FISTS (Arm_L, Arm_R) ---
    for side, bname, fwd_tilt in ((+1.0, "Arm_L", 14.0), (-1.0, "Arm_R", 20.0)):
        ax = side * 3.20
        # Flight-case upper arm + heavy coiled steel elbow joint
        body.add_chamfered_block((0.92, 0.96, 1.72), mat="tolex_black", bone=bname, loc=(ax, 0.0, 7.45), bevel_frac=0.18)
        body.add_lathe(
            [(0.48, -0.52), (0.56, 0.0), (0.48, 0.52)],
            mat="silver_deck", bone=bname, n_seg=12, loc=(ax, -0.06, 6.45), rot_deg=(0.0, 90.0, 0.0),
        )
        # COLOSSAL ACOUSTIC SPEAKER-HORN MEGA-FIST FOREARM (LOCAL Z CENTERED so horn & brass knuckles stay front!)
        fx = ax + side * 0.16
        body.add_curved_hull_z(
            [
                (-1.26, 0.78, 0.84, -0.14),
                (-0.42, 0.88, 0.94, -0.10),
                (0.84, 0.76, 0.80, -0.04),
                (1.36, 0.58, 0.62, 0.02),
            ],
            mat="tolex_black", bone=bname, loc=(fx, -0.26, 4.92), rot_deg=(fwd_tilt * 0.35, 0.0, 0.0), corner_r_frac=0.14,
        )
        # Brass corner caps & heavy gold knuckle-guard bar on speaker fist!
        body.add_chamfered_block((1.72, 0.26, 0.34), mat="marshall_gold", bone=bname, loc=(fx, -1.26, 4.26), bevel_frac=0.22)
        for cz_f in (3.84, 5.76):
            body.add_chamfered_block((0.36, 0.36, 0.36), mat="marshall_gold", bone=bname, loc=(fx + side * 0.76, -1.06, cz_f), bevel_frac=0.24)
        # Recessed glowing neon-violet acoustic speaker-horn throat on front fist face!
        body.add_chamfered_block((1.24, 0.26, 1.02), mat="silver_deck", bone=bname, loc=(fx, -1.16, 5.08), bevel_frac=0.18)
        body.add_chamfered_block((0.92, 0.18, 0.70), mat="neon_violet", bone=bname, loc=(fx, -1.26, 5.08), bevel_frac=0.18)
        # Outer side speaker port on fist flank
        body.add_torus(0.42, 0.07, mat="marshall_gold", bone=bname, n_major=16, n_minor=6, plane="YZ", loc=(fx + side * 0.88, -0.26, 4.95))
        body.add_lathe(
            [(0.36, -0.05), (0.24, 0.08), (0.14, 0.14)],
            mat="bronze_cone", bone=bname, n_seg=14, loc=(fx + side * 0.84, -0.26, 4.95), rot_deg=(0.0, side * 90.0, 0.0),
        )
        # Chunky articulated metallic speaker-fist finger blocks & thumb
        for fi in range(3):
            body.add_chamfered_block(
                (0.40, 0.44, 0.56), mat="silver_deck", bone=bname,
                loc=(fx + (-0.46 + fi * 0.46), -1.02, 3.68), bevel_frac=0.22,
            )
        body.add_chamfered_block(
            (0.40, 0.46, 0.64), mat="marshall_gold", bone=bname,
            loc=(ax - side * 0.64, -0.88, 3.88), rot_deg=(0.0, side * 24.0, 0.0), bevel_frac=0.22,
        )

    # --- 7. WIDE GLOWING LED VU-METER VISOR HEAD + TWIN RADIO WHIP ANTENNAE (z = 9.40 -> 12.20 m) ---
    body.add_lathe([(0.92, 9.35), (0.98, 9.65)], mat="silver_deck", bone="Head", n_seg=12)
    # Wide vintage boombox / stereo receiver head housing!
    body.add_curved_hull_z(
        [
            (9.62, 1.48, 0.92, -0.04),
            (10.35, 1.60, 1.00, -0.08),
            (10.98, 1.50, 0.94, -0.04),
            (11.12, 1.36, 0.84, 0.00),
        ],
        mat="tolex_black", bone="Head", corner_r_frac=0.14,
    )
    # Brushed-silver stereo faceplate bezel + heavy chrome boombox carry-handle arch across top!
    body.add_chamfered_block((2.98, 0.24, 1.24), mat="silver_deck", bone="Head", loc=(0.0, -0.94, 10.34), bevel_frac=0.14)
    # WIDE GLOWING LED GREEN-AMBER-RED VU-METER VISOR SCREEN!
    body.add_textured_plate(2.54, 0.94, 0.12, mat="vu_visor", bone="Head", loc=(0.0, -1.06, 10.34))
    # Twin rotary brass cheek tuning knobs on the sides of the head
    for side in (+1.0, -1.0):
        body.add_lathe(
            [(0.36, -0.18), (0.40, 0.0), (0.36, 0.18)],
            mat="marshall_gold", bone="Head", n_seg=14, loc=(side * 1.66, -0.10, 10.34), rot_deg=(0.0, 90.0, 0.0),
        )
    # Iconic chrome boombox carry-handle arch spanning the crown!
    body.add_pipe_path(
        [
            (-1.26, 0.0, 11.02),
            (-1.22, 0.0, 11.56),
            (1.22, 0.0, 11.56),
            (1.26, 0.0, 11.02),
        ],
        radius=0.13, mat="silver_deck", bone="Head", n_seg=10,
    )
    # TWIN TELESCOPING RADIO WHIP ANTENNAE (reaching exact 12.20 m with glowing tips!)
    for side in (+1.0, -1.0):
        # Telescoping stepped antenna base & angled rod
        a_base = (side * 1.18, 0.24, 11.00)
        a_mid = (side * 1.48, 0.34, 11.68)
        a_tip = (side * 1.72, 0.42, 12.16)
        body.add_pipe_path([a_base, a_mid], 0.095, mat="silver_deck", bone="Head", n_seg=8)
        body.add_pipe_path([a_mid, a_tip], 0.055, mat="silver_deck", bone="Head", n_seg=8)
        body.add_lathe(
            [(0.06, -0.09), (0.11, 0.0), (0.06, 0.09)],
            mat="neon_violet", bone="Head", n_seg=10, loc=a_tip,
        )

    # Normalize exact grounding (z_min = 0.000 m) & exact target height = 12.200 m
    target_h = 12.20
    all_builders = (body, wp1, wp2)
    z_min = min(b.bounds_z()[0] for b in all_builders)
    z_max = max(b.bounds_z()[1] for b in all_builders)
    scale = target_h / max(1e-4, z_max - z_min)
    for b in all_builders:
        b.shift_and_scale(-z_min, scale)

    def sc(pt: Tuple[float, float, float]) -> Tuple[float, float, float]:
        return (pt[0] * scale, pt[1] * scale, (pt[2] - z_min) * scale)

    arm_obj = build_kaiju_armature(
        "AmpstackKaiju_Rig",
        [
            ("Root", None, sc((0.0, 0.0, 0.0)), sc((0.0, 0.0, 1.4))),
            ("Pelvis", "Root", sc((0.0, 0.0, 3.85)), sc((0.0, 0.0, 4.70))),
            ("Torso", "Pelvis", sc((0.0, 0.0, 4.55)), sc((0.0, 0.0, 9.40))),
            ("Head", "Torso", sc((0.0, 0.0, 9.50)), sc((0.0, 0.0, 11.80))),
            ("Arm_L", "Torso", sc((3.20, 0.0, 8.40)), sc((3.35, -0.3, 4.30))),
            ("Arm_R", "Torso", sc((-3.20, 0.0, 8.40)), sc((-3.35, -0.3, 4.30))),
            ("Leg_L", "Pelvis", sc((1.74, 0.0, 3.55)), sc((1.74, 0.0, 0.35))),
            ("Leg_R", "Pelvis", sc((-1.74, 0.0, 3.55)), sc((-1.74, 0.0, 0.35))),
            ("Weakpoint_1", "Torso", sc((0.0, -1.40, 7.62)), sc((0.0, -1.40, 8.62))),
            ("Weakpoint_2", "Torso", sc((0.0, -1.45, 5.56)), sc((0.0, -1.45, 6.45))),
        ],
    )

    body_obj = body.to_object("AmpstackKaiju_Body", arm_obj)
    wp1_obj = wp1.to_object("Weakpoint_1_Subwoofer", arm_obj)
    wp2_obj = wp2.to_object("Weakpoint_2_CassetteCore", arm_obj)
    author_kaiju_animations(arm_obj, "ampstack_kaiju")

    meta = {
        "boss_id": "ampstack_kaiju",
        "filename": "boss_seoul_ampstack_kaiju.glb",
        "display_name": "AMPSTACK-KAIJU",
        "city": "SEOUL HONGDAE ALLEY",
        "target_height_m": target_h,
        "weakpoint_1": "Weakpoint_1_Subwoofer",
        "weakpoint_2": "Weakpoint_2_CassetteCore",
    }
    return arm_obj, [body_obj, wp1_obj, wp2_obj], meta


# =============================================================================
# GLB EXPORT & TRUE ROUND-TRIP 6-GATE QA VALIDATION
# =============================================================================

def export_boss_glb(
    arm_obj: bpy.types.Object,
    meshes: Sequence[bpy.types.Object],
    glb_path: Path,
) -> None:
    reset_pose(arm_obj)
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
        export_image_format="AUTO",
        export_def_bones=False,
        export_skins=True,
        export_all_influences=False,
        export_influence_nb=4,
        export_animations=True,
        export_animation_mode="NLA_TRACKS",
        export_nla_strips=True,
        export_reset_pose_bones=True,
        export_optimize_animation_size=True,
    )


def parse_glb_json(glb_path: Path) -> Dict[str, Any]:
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


def validate_boss_glb_roundtrip(
    glb_path: Path,
    godot_glb_path: Path,
    meta: Dict[str, Any],
) -> Dict[str, Any]:
    """
    True 6-Gate QA validator via raw glTF 2.0 JSON inspection + fresh Blender
    round-trip re-import (`bpy.ops.import_scene.gltf`).
    """
    failures: List[str] = []

    # Parse raw GLB header & JSON
    glb_bytes = glb_path.stat().st_size
    glb_sha256 = sha256_file(glb_path)
    gltf = parse_glb_json(glb_path)

    # Copy byte-identically to client/godot-app/assets/creatures/bosses/
    godot_glb_path.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(glb_path, godot_glb_path)
    godot_sha256 = sha256_file(godot_glb_path)
    godot_byte_identical = (glb_sha256 == godot_sha256) and (glb_bytes == godot_glb_path.stat().st_size)

    # Fresh empty Blender scene -> re-import GLB
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(glb_path))
    bpy.context.view_layer.update()

    gltf_node_names_set = {n.get("name", "") for n in gltf.get("nodes", [])}
    arm_objs = [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]
    # Filter out Blender glTF importer's internal bone-shape helper mesh (e.g. 'Icosphere')
    mesh_objs = [
        o for o in bpy.context.scene.objects
        if o.type == "MESH" and (o.name in gltf_node_names_set)
    ]

    # Ensure rest pose for accurate bounding measurement
    for a in arm_objs:
        if a.animation_data:
            a.animation_data.action = None
            for tr in a.animation_data.nla_tracks:
                tr.mute = True
        reset_pose(a)
    bpy.context.view_layer.update()

    # Compute world bounds across all re-imported meshes (Blender Z-up -> glTF Y-up)
    all_pts: List[Vector] = []
    total_tris = 0
    nan_verts = 0
    zero_area_tris = 0
    mesh_summaries: Dict[str, Dict[str, Any]] = {}

    depsgraph = bpy.context.evaluated_depsgraph_get()
    for mo in mesh_objs:
        ev_obj = mo.evaluated_get(depsgraph)
        ev_mesh = ev_obj.to_mesh()
        ev_mesh.calc_loop_triangles()
        n_tris = len(ev_mesh.loop_triangles)
        total_tris += n_tris

        m_pts: List[Vector] = []
        mw = ev_obj.matrix_world
        for v in ev_mesh.vertices:
            p = mw @ v.co
            if not (math.isfinite(p.x) and math.isfinite(p.y) and math.isfinite(p.z)):
                nan_verts += 1
                continue
            m_pts.append(p)
            all_pts.append(p)

        for lt in ev_mesh.loop_triangles:
            if lt.area < 1e-9:
                zero_area_tris += 1

        if m_pts:
            bmin_bl = Vector((min(p.x for p in m_pts), min(p.y for p in m_pts), min(p.z for p in m_pts)))
            bmax_bl = Vector((max(p.x for p in m_pts), max(p.y for p in m_pts), max(p.z for p in m_pts)))
            # Convert Blender (X, Y, Z) -> glTF (X, Z, -Y)
            g_min = [round(bmin_bl.x, 4), round(bmin_bl.z, 4), round(-bmax_bl.y, 4)]
            g_max = [round(bmax_bl.x, 4), round(bmax_bl.z, 4), round(-bmin_bl.y, 4)]
            g_size = [round(g_max[i] - g_min[i], 4) for i in range(3)]
            g_center = [round(0.5 * (g_min[i] + g_max[i]), 4) for i in range(3)]
        else:
            g_min = g_max = g_size = g_center = [0.0, 0.0, 0.0]

        has_emissive = False
        for mat in mo.data.materials:
            if mat and mat.node_tree is not None:
                bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
                if bsdf:
                    es = bsdf.inputs["Emission Strength"].default_value
                    ec = bsdf.inputs["Emission Color"].default_value
                    if es > 0.4 and (ec[0] + ec[1] + ec[2] > 0.2 or bsdf.inputs["Emission Color"].is_linked):
                        has_emissive = True

        mesh_summaries[mo.name] = {
            "mesh_data_name": mo.data.name,
            "triangles": n_tris,
            "vertices": len(ev_mesh.vertices),
            "bounds_gltf_min": g_min,
            "bounds_gltf_max": g_max,
            "size_gltf_m": g_size,
            "center_gltf_m": g_center,
            "volume_m3": round(g_size[0] * g_size[1] * g_size[2], 4),
            "has_uv0": len(mo.data.uv_layers) > 0,
            "has_emissive_material": has_emissive,
            "material_count": len(mo.data.materials),
        }
        ev_obj.to_mesh_clear()

    if not all_pts:
        failures.append("GATE1_NO_VERTICES_IMPORTED")
        total_min_y = 0.0
        total_max_y = 0.0
        total_height_m = 0.0
        width_x_m = 0.0
        depth_z_m = 0.0
    else:
        total_min_y = min(p.z for p in all_pts)
        total_max_y = max(p.z for p in all_pts)
        total_height_m = total_max_y - total_min_y
        width_x_m = max(p.x for p in all_pts) - min(p.x for p in all_pts)
        depth_z_m = max(p.y for p in all_pts) - min(p.y for p in all_pts)

    # --- GATE 1: Towering Scale & Grounding ---
    gate1_ok = (MIN_HEIGHT_M <= total_height_m <= MAX_HEIGHT_M) and (abs(total_min_y) <= GROUND_TOL_M)
    if not (MIN_HEIGHT_M <= total_height_m <= MAX_HEIGHT_M):
        failures.append(f"GATE1_HEIGHT_OOB({total_height_m:.3f}m not in [{MIN_HEIGHT_M}, {MAX_HEIGHT_M}])")
    if abs(total_min_y) > GROUND_TOL_M:
        failures.append(f"GATE1_GROUNDING_ERROR(min_y={total_min_y:.4f}m, tol=±{GROUND_TOL_M}m)")

    # --- GATE 2: Mobile Tri & GLB Size Budget ---
    gate2_ok = (MIN_TRIS_PER_BOSS <= total_tris <= MAX_TRIS_PER_BOSS) and (glb_bytes <= MAX_GLB_BYTES)
    if total_tris > MAX_TRIS_PER_BOSS:
        failures.append(f"GATE2_TRIS_EXCEEDED({total_tris} > {MAX_TRIS_PER_BOSS})")
    if total_tris < MIN_TRIS_PER_BOSS:
        failures.append(f"GATE2_TRIS_TOO_LOW({total_tris} < {MIN_TRIS_PER_BOSS})")
    if glb_bytes > MAX_GLB_BYTES:
        failures.append(f"GATE2_GLB_TOO_LARGE({glb_bytes} > {MAX_GLB_BYTES})")

    # --- GATE 3: 10-Bone Skeleton & 5 NLA Animation Clips ---
    imported_bones = sorted({b.name for a in arm_objs for b in a.data.bones})
    missing_bones = [b for b in REQUIRED_BONES if b not in imported_bones]
    gltf_anims = [a.get("name", "") for a in gltf.get("animations", [])]
    missing_anims = [a for a in REQUIRED_ANIMATIONS if a not in gltf_anims]
    empty_anims = [
        a.get("name", "") for a in gltf.get("animations", []) if len(a.get("channels", [])) == 0
    ]
    gate3_ok = (len(arm_objs) >= 1) and (not missing_bones) and (not missing_anims) and (not empty_anims)
    if len(arm_objs) < 1:
        failures.append("GATE3_NO_ARMATURE")
    if missing_bones:
        failures.append(f"GATE3_MISSING_BONES({missing_bones})")
    if missing_anims:
        failures.append(f"GATE3_MISSING_ANIMS({missing_anims})")
    if empty_anims:
        failures.append(f"GATE3_EMPTY_ANIMS({empty_anims})")

    # --- GATE 4: Distinct Named Weakpoint Meshes ---
    wp1_name = meta["weakpoint_1"]
    wp2_name = meta["weakpoint_2"]
    gltf_node_names = [n.get("name", "") for n in gltf.get("nodes", [])]
    gltf_mesh_names = [m.get("name", "") for m in gltf.get("meshes", [])]

    wp_ok = True
    wp_dist_m = 0.0
    for wname in (wp1_name, wp2_name):
        if wname not in mesh_summaries:
            failures.append(f"GATE4_WEAKPOINT_MISSING_IN_SCENE({wname})")
            wp_ok = False
        else:
            ws = mesh_summaries[wname]
            if ws["volume_m3"] < 0.05 or min(ws["size_gltf_m"]) < 0.12:
                failures.append(f"GATE4_WEAKPOINT_DEGENERATE_BBOX({wname}, size={ws['size_gltf_m']})")
                wp_ok = False
            if not ws["has_emissive_material"]:
                failures.append(f"GATE4_WEAKPOINT_NOT_EMISSIVE({wname})")
                wp_ok = False
        if wname not in gltf_node_names:
            failures.append(f"GATE4_WEAKPOINT_MISSING_GLTF_NODE({wname})")
            wp_ok = False
        if wname not in gltf_mesh_names:
            failures.append(f"GATE4_WEAKPOINT_MISSING_GLTF_MESH({wname})")
            wp_ok = False

    if wp1_name in mesh_summaries and wp2_name in mesh_summaries:
        c1 = Vector(mesh_summaries[wp1_name]["center_gltf_m"])
        c2 = Vector(mesh_summaries[wp2_name]["center_gltf_m"])
        wp_dist_m = round((c1 - c2).length, 4)
        if wp_dist_m < 1.0:
            failures.append(f"GATE4_WEAKPOINTS_NOT_DISTINCT(dist={wp_dist_m}m)")
            wp_ok = False

    # --- GATE 5: Clean Topology, Skinning, UVs & Emissive Materials ---
    skinned_prims = 0
    total_prims = 0
    for gm in gltf.get("meshes", []):
        for prim in gm.get("primitives", []):
            total_prims += 1
            attrs = prim.get("attributes", {})
            if "JOINTS_0" in attrs and "WEIGHTS_0" in attrs:
                skinned_prims += 1
    gate5_ok = (nan_verts == 0) and (zero_area_tris == 0) and (skinned_prims == total_prims) and (total_prims > 0)
    if nan_verts > 0:
        failures.append(f"GATE5_NAN_VERTS({nan_verts})")
    if zero_area_tris > 0:
        failures.append(f"GATE5_DEGENERATE_TRIS({zero_area_tris})")
    if skinned_prims != total_prims:
        failures.append(f"GATE5_UNSKINNED_PRIMS({skinned_prims}/{total_prims})")

    # --- GATE 6: Byte-Identical Godot Copy ---
    gate6_ok = godot_byte_identical
    if not gate6_ok:
        failures.append("GATE6_GODOT_COPY_HASH_MISMATCH")

    return {
        "boss_id": meta["boss_id"],
        "display_name": meta["display_name"],
        "city": meta["city"],
        "output_glb": str(glb_path),
        "godot_glb": str(godot_glb_path),
        "glb_bytes": glb_bytes,
        "glb_mb": round(glb_bytes / 1_000_000.0, 4),
        "sha256": glb_sha256,
        "godot_byte_identical": godot_byte_identical,
        "height_gltf_m": round(total_height_m, 4),
        "ground_min_y_gltf_m": round(total_min_y, 5),
        "width_x_m": round(width_x_m, 4),
        "depth_z_m": round(depth_z_m, 4),
        "total_triangles": total_tris,
        "bones": imported_bones,
        "animations": gltf_anims,
        "weakpoints": {
            "weakpoint_1": wp1_name,
            "weakpoint_2": wp2_name,
            "centroid_separation_m": wp_dist_m,
            "details": {
                wp1_name: mesh_summaries.get(wp1_name, {}),
                wp2_name: mesh_summaries.get(wp2_name, {}),
            },
        },
        "meshes": mesh_summaries,
        "gates": {
            "gate1_scale_and_grounding": gate1_ok,
            "gate2_tris_and_glb_size": gate2_ok,
            "gate3_skeleton_and_5_nla_clips": gate3_ok,
            "gate4_distinct_emissive_weakpoints": wp_ok,
            "gate5_clean_topology_and_skinning": gate5_ok,
            "gate6_byte_identical_godot_copy": gate6_ok,
        },
        "qa_passed": len(failures) == 0,
        "failures": failures,
    }


# =============================================================================
# 2x2 EEVEE HERO CONTACT SHEET WITH 1.72m HUMAN TRAINER SCALE SILHOUETTE
# =============================================================================

def add_human_scale_reference(x_pos: float, y_pos: float) -> List[bpy.types.Object]:
    """
    Sculpt a crisp, unmistakable bright glowing 1.72 m Human Trainer silhouette
    (grounded cleanly at z = 0.000 m -> 1.720 m) beside the Kaiju boss's foot!
    """
    h_mat = make_pbr_material(
        "Mat_HumanScaleRef", (0.20, 0.94, 1.0), metallic=0.05, roughness=0.25,
        emission_color=(0.24, 0.92, 1.0), emission_strength=2.2,
    )
    ped_mat = make_pbr_material(
        "Mat_HumanPedestal", (0.95, 0.98, 1.0), metallic=0.1, roughness=0.3,
        emission_color=(0.35, 0.94, 1.0), emission_strength=1.5,
    )
    bm = bmesh.new()
    tmp_palette = {"h": h_mat, "p": ped_mat}
    hb = KaijuMeshBuilder(tmp_palette)

    # Glowing scale ring marker on floor around feet (radius 0.45 m)
    hb.add_torus(0.42, 0.025, mat="p", bone="Root", n_major=20, n_minor=6, loc=(x_pos, y_pos, 0.025))
    # Legs (z = 0.00 -> 0.86 m)
    for s in (-1.0, 1.0):
        hb.add_lathe(
            [(0.075, 0.00), (0.070, 0.44), (0.095, 0.86)],
            mat="h", bone="Root", n_seg=10, loc=(x_pos + s * 0.11, y_pos, 0.0),
        )
    # Torso & jacket shoulders (z = 0.84 -> 1.44 m)
    hb.add_curved_hull_z(
        [
            (0.84, 0.16, 0.10, 0.0),
            (1.14, 0.18, 0.11, 0.0),
            (1.42, 0.22, 0.11, 0.0),
        ],
        mat="h", bone="Root", loc=(x_pos, y_pos, 0.0), corner_r_frac=0.35,
    )
    # Arms (z = 0.82 -> 1.38 m)
    for s in (-1.0, 1.0):
        hb.add_lathe(
            [(0.052, 0.80), (0.062, 1.12), (0.068, 1.38)],
            mat="h", bone="Root", n_seg=8, loc=(x_pos + s * 0.26, y_pos, 0.0),
        )
    # Head + cap visor (z = 1.44 -> 1.720 m EXACT!)
    hb.add_lathe(
        [(0.06, 1.42), (0.115, 1.50), (0.125, 1.59), (0.105, 1.68), (0.04, 1.720)],
        mat="h", bone="Root", n_seg=14, loc=(x_pos, y_pos, 0.0),
    )

    # Convert to static mesh object without armature
    bmesh.ops.recalc_face_normals(hb.bm, faces=list(hb.bm.faces))
    mesh = bpy.data.meshes.new("HumanScaleRef_172cm")
    hb.bm.to_mesh(mesh)
    for mname in hb.mat_names:
        mesh.materials.append(tmp_palette[mname])
    hb.bm.free()
    obj = bpy.data.objects.new("HumanScaleRef_172cm", mesh)
    bpy.context.scene.collection.objects.link(obj)
    return [obj]


def add_studio_floor_and_scale_backdrop() -> List[bpy.types.Object]:
    """Dark architectural studio plaza disc + glowing subtle meter rings + vertical height ruler ticks."""
    objs: List[bpy.types.Object] = []
    # Main dark satin architectural studio floor (top flush at z = -0.002 m)
    bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=18.0, depth=0.10, location=(0.0, 0.0, -0.052))
    floor = bpy.context.active_object
    floor.name = "StudioFloor"
    fmat = make_pbr_material("Mat_StudioFloor", (0.028, 0.034, 0.048), metallic=0.18, roughness=0.46)
    floor.data.materials.append(fmat)
    objs.append(floor)

    # Crisp subtle concentric scale rings on floor (radius 3m, 6m, 9m) + height gauge ticks behind human
    ring_mat = make_pbr_material(
        "Mat_ScaleRings", (0.20, 0.42, 0.62), metallic=0.0, roughness=0.35,
        emission_color=(0.18, 0.48, 0.72), emission_strength=1.05,
    )
    rb = KaijuMeshBuilder({"r": ring_mat})
    for rad in (3.0, 5.5, 8.0):
        rb.add_torus(rad, 0.035, mat="r", bone="Root", n_major=48, n_minor=6, loc=(0.0, 0.0, 0.015))
    # Subtle vertical scale pole on far right (+X = 5.35 m, Y = 1.4 m) with 1.72m, 4m, 8m, 12m tick notches
    rb.add_lathe([(0.035, 0.0), (0.035, 13.0)], mat="r", bone="Root", n_seg=8, loc=(5.35, 1.4, 0.0))
    for tz in (1.72, 4.0, 8.0, 12.0):
        rb.add_chamfered_block((0.55, 0.06, 0.06), mat="r", bone="Root", loc=(5.08, 1.4, tz), bevel_frac=0.2)

    mesh = bpy.data.meshes.new("ScaleGuides")
    rb.bm.to_mesh(mesh)
    mesh.materials.append(ring_mat)
    rb.bm.free()
    g_obj = bpy.data.objects.new("ScaleGuides", mesh)
    bpy.context.scene.collection.objects.link(g_obj)
    objs.append(g_obj)
    return objs


def render_boss_hero_tile(glb_path: Path, meta: Dict[str, Any], tile_res: int = 1024) -> np.ndarray:
    """
    Re-import the ACTUAL exported GLB into a clean EEVEE studio scene alongside
    a glowing 1.72 m Human Trainer silhouette and render a crisp heroic 3/4 view!
    """
    gltf = parse_glb_json(glb_path)
    gltf_node_names_set = {n.get("name", "") for n in gltf.get("nodes", [])}

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(glb_path))

    # Remove Blender glTF importer's internal bone-shape helper mesh (e.g. 'Icosphere')
    for o in list(bpy.context.scene.objects):
        if o.type == "MESH" and o.name not in gltf_node_names_set:
            bpy.data.objects.remove(o, do_unlink=True)

    # Ensure rest pose (clean heroic silhouette)
    for o in bpy.context.scene.objects:
        if o.type == "ARMATURE":
            if o.animation_data:
                o.animation_data.action = None
                for tr in o.animation_data.nla_tracks:
                    tr.mute = True
            reset_pose(o)
    bpy.context.view_layer.update()

    # Measure boss bounds so framing is tight, majestic, and uniform
    boss_meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    pts = [o.matrix_world @ v.co for o in boss_meshes for v in o.data.vertices]
    bmin = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    bmax = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    boss_h = bmax.z - bmin.z

    # Place 1.72m Human Trainer reference cleanly beside the boss's left foot (+X, slightly forward -Y)
    human_x = max(3.65, bmax.x * 0.82 + 0.95)
    add_human_scale_reference(human_x, -1.65)
    add_studio_floor_and_scale_backdrop()

    # Configure Blender 5.2 EEVEE cinematic twilight studio atmosphere
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = tile_res
    scene.render.resolution_y = tile_res
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"

    world = bpy.data.worlds.new("KaijuStudioWorld")
    scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.030, 0.040, 0.066, 1.0)
        bg.inputs["Strength"].default_value = 0.62

    # Dramatic cinematic 3-point + crisp edge rim so dark Tolex, metals, crimson lacquer, & emissives POP!
    light_specs = [
        ("KeySun", "SUN", 3.3, (1.00, 0.94, 0.86), (42.0, 0.0, 32.0)),
        ("FillSun", "SUN", 1.35, (0.68, 0.84, 1.00), (58.0, 0.0, -54.0)),
        ("RimSun", "SUN", 3.8, (0.86, 0.94, 1.00), (48.0, 0.0, 170.0)),
    ]
    for lname, ltype, energy, col, rot_deg in light_specs:
        ld = bpy.data.lights.new(lname, type=ltype)
        ld.energy = energy
        ld.color = col
        lo = bpy.data.objects.new(lname, ld)
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        scene.collection.objects.link(lo)

    # Balanced front area fill so dark armor details & sculpted contours remain crisp
    al = bpy.data.lights.new("FrontBounceArea", type="AREA")
    al.energy = 720.0
    al.size = 10.0
    al.color = (0.92, 0.95, 1.0)
    ao = bpy.data.objects.new("FrontBounceArea", al)
    ao.location = (2.5, -13.0, 5.5)
    look_a = (Vector((0.0, 0.0, 6.2)) - ao.location).normalized()
    ao.rotation_euler = look_a.to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(ao)

    # Heroic low-angle perspective camera (slightly looking up for true towering Kaiju scale!)
    cam_data = bpy.data.cameras.new("HeroCam")
    cam_data.type = "PERSP"
    cam_data.lens = 42.0
    cam_data.clip_start = 0.1
    cam_data.clip_end = 250.0
    cam_obj = bpy.data.objects.new("HeroCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    target = Vector((0.42, 0.0, boss_h * 0.49))
    az = math.radians(24.0)   # 3/4 view showing front + boss's left (+X) + right weapon (-X) cleanly!
    el = math.radians(7.0)    # Slightly elevated above ground so floor grounding & towering verticality both shine
    dist = boss_h * 1.92
    cam_dir = Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el))).normalized()
    cam_obj.location = target + cam_dir * dist
    cam_obj.rotation_euler = (target - cam_obj.location).normalized().to_track_quat("-Z", "Y").to_euler()

    tmp_png = OUT_DIR / f"._tile_{meta['boss_id']}.png"
    scene.render.filepath = str(tmp_png)
    bpy.ops.render.render(write_still=True)

    img = bpy.data.images.load(str(tmp_png))
    arr = np.empty(tile_res * tile_res * 4, dtype=np.float32)
    img.pixels.foreach_get(arr)
    bpy.data.images.remove(img)
    if tmp_png.exists():
        tmp_png.unlink()

    tile = arr.reshape((tile_res, tile_res, 4))

    # Stamp crisp top-left title banner & bottom-right 1.72m Human Scale callout!
    draw_text_on_bottom_up_buffer(
        tile,
        f"{meta['display_name']}  |  {meta['height_actual_m']:.2f}M",
        x_left=24,
        y_from_top=24,
        scale=3,
        col=(1.0, 0.96, 0.86),
        bg_pad=(14, 10, (0.04, 0.06, 0.10, 0.78)),
    )
    draw_text_on_bottom_up_buffer(
        tile,
        f"{meta['city']}  |  {meta['tris']:,} TRIS  |  {meta['glb_kb']:.0f} KB",
        x_left=24,
        y_from_top=62,
        scale=2,
        col=(0.56, 0.88, 1.0),
        bg_pad=(10, 6, (0.04, 0.06, 0.10, 0.72)),
    )
    draw_text_on_bottom_up_buffer(
        tile,
        "HUMAN REF: 1.72M",
        x_left=tile_res - 252,
        y_from_top=tile_res - 42,
        scale=2,
        col=(0.24, 0.96, 1.0),
        bg_pad=(10, 6, (0.04, 0.06, 0.10, 0.78)),
    )
    return tile


def write_2x2_contact_sheet(tiles: Sequence[np.ndarray], out_png: Path) -> None:
    """Composite 4 1024x1024 boss renders into a crisp 2048x2048 2x2 PNG contact sheet."""
    assert len(tiles) == 4
    t_res = tiles[0].shape[0]
    sep = 8
    total = t_res * 2 + sep
    grid = np.zeros((total, total, 4), dtype=np.float32)
    grid[:, :, :3] = 0.05
    grid[:, :, 3] = 1.0

    # Blender image buffer is bottom-up: top row sits at y = [t_res + sep : total]
    grid[t_res + sep :, :t_res] = tiles[0]          # Top-left: NYC Boiler-Hydrant
    grid[t_res + sep :, t_res + sep :] = tiles[1]   # Top-right: Tokyo Jihanki-Rex
    grid[:t_res, :t_res] = tiles[2]                 # Bottom-left: London Chrono-Box
    grid[:t_res, t_res + sep :] = tiles[3]          # Bottom-right: Seoul Ampstack-Kaiju

    out_img = bpy.data.images.new("KaijuBossesTurnaroundSheet", width=total, height=total, alpha=True)
    out_img.pixels.foreach_set(grid.ravel())
    out_img.filepath_raw = str(out_png)
    out_img.file_format = "PNG"
    out_img.save()
    bpy.data.images.remove(out_img)


# =============================================================================
# MAIN PIPELINE ORCHESTRATOR
# =============================================================================

def parse_args(argv: List[str]) -> argparse.Namespace:
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description="Build & validate Kaiju Raid Bosses (Blender 5.2.3 LTS).")
    parser.add_argument("--tile-res", type=int, default=1024, help="Per-boss tile resolution for 2x2 contact sheet.")
    parser.add_argument("--only", type=str, default=None, help="Optional comma-separated boss_ids to build.")
    return parser.parse_args(argv)


def main() -> None:
    t_all = time.perf_counter()
    args = parse_args(sys.argv)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    GODOT_BOSSES_DIR.mkdir(parents=True, exist_ok=True)

    builders: List[Tuple[str, Callable[[], Tuple[bpy.types.Object, List[bpy.types.Object], Dict[str, Any]]]]] = [
        ("boiler_hydrant", build_boss_boiler_hydrant),
        ("jihanki_rex", build_boss_jihanki_rex),
        ("chrono_box", build_boss_chrono_box),
        ("ampstack_kaiju", build_boss_ampstack_kaiju),
    ]

    wanted = None
    if args.only:
        wanted = {s.strip() for s in args.only.split(",") if s.strip()}

    boss_reports: List[Dict[str, Any]] = []
    rendered_tiles: List[np.ndarray] = []
    all_passed = True

    for boss_id, build_fn in builders:
        if wanted is not None and boss_id not in wanted:
            continue
        t0 = time.perf_counter()
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.context.scene.render.fps = 30

        arm_obj, meshes, meta = build_fn()
        glb_path = OUT_DIR / meta["filename"]
        godot_glb_path = GODOT_BOSSES_DIR / meta["filename"]

        export_boss_glb(arm_obj, meshes, glb_path)
        qa = validate_boss_glb_roundtrip(glb_path, godot_glb_path, meta)
        qa["build_time_ms"] = round((time.perf_counter() - t0) * 1000.0, 1)
        boss_reports.append(qa)
        if not qa["qa_passed"]:
            all_passed = False

        # Render hero tile from the actual re-imported GLB
        tile_meta = dict(meta)
        tile_meta["height_actual_m"] = qa["height_gltf_m"]
        tile_meta["tris"] = qa["total_triangles"]
        tile_meta["glb_kb"] = qa["glb_bytes"] / 1024.0
        rendered_tiles.append(render_boss_hero_tile(glb_path, tile_meta, tile_res=args.tile_res))

    if len(rendered_tiles) == 4:
        write_2x2_contact_sheet(rendered_tiles, CONTACT_SHEET_PATH)

    contact_sheet_bytes = CONTACT_SHEET_PATH.stat().st_size if CONTACT_SHEET_PATH.is_file() else 0
    if len(rendered_tiles) == 4 and contact_sheet_bytes < 10_000:
        all_passed = False

    report = {
        "schema_version": "scanmon.kaiju_bosses_qa.v1",
        "blender_version": bpy.app.version_string,
        "coordinate_system": "gltf_godot_yup_zforward",
        "total_build_time_ms": round((time.perf_counter() - t_all) * 1000.0, 1),
        "qa_thresholds": {
            "height_range_m": [MIN_HEIGHT_M, MAX_HEIGHT_M],
            "ground_tolerance_m": GROUND_TOL_M,
            "max_triangles_per_boss": MAX_TRIS_PER_BOSS,
            "max_glb_bytes": MAX_GLB_BYTES,
            "required_bones": list(REQUIRED_BONES),
            "required_animations": list(REQUIRED_ANIMATIONS),
        },
        "contact_sheet": {
            "path": str(CONTACT_SHEET_PATH),
            "bytes": contact_sheet_bytes,
            "human_scale_reference_m": HUMAN_REF_HEIGHT_M,
        },
        "all_qa_passed": all_passed,
        "bosses": boss_reports,
    }

    QA_REPORT_PATH.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print("=== KAIJU_BOSSES_QA_REPORT ===")
    print(json.dumps(report, indent=2))

    if not all_passed:
        sys.exit(1)


if __name__ == "__main__":
    main()
