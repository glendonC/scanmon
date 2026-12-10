#!/usr/bin/env python3
"""
Generate compact stylized signage polish textures for (London) and P2-9 (Tokyo),
and mirror top-level `provenance.license_mode: "CURATED_GLOBAL_CITY_PILOT"` into Tokyo & London
manifests ().
"""

from __future__ import annotations

import json
import math
import struct
import zlib
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np

REPO_ROOT = Path(__file__).resolve().parents[3]
TOKYO_DIR = REPO_ROOT / "client/godot-app/assets/world/tokyo"
LONDON_DIR = REPO_ROOT / "client/godot-app/assets/world/london"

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
    "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
    "&": ["01100", "10010", "10100", "01000", "10101", "10010", "01101"],
    ".": ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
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


def _png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(data, zlib.crc32(chunk_type)) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def save_png_rgb(path: Path, arr_rgb: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    u8 = np.clip(np.rint(arr_rgb[..., :3] * 255.0), 0, 255).astype(np.uint8)
    h, w = u8.shape[:2]
    rows = u8.reshape(h, w * 3)
    filtered = np.empty((h, 1 + w * 3), dtype=np.uint8)
    filtered[:, 0] = 1
    filtered[:, 1:4] = rows[:, :3]
    filtered[:, 4:] = (rows[:, 3:].astype(np.int16) - rows[:, :-3].astype(np.int16)) & 0xFF
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    idat = zlib.compress(filtered.tobytes(), level=9)
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", idat)
        + _png_chunk(b"IEND", b"")
    )


def generate_tokyo_billboards() -> None:
    """Create 3 additional distinct 512x256 Shibuya LED billboards (total 4 distinct graphics!)."""
    tex_dir = TOKYO_DIR / "textures"
    w, h = 512, 256
    yy, xx = np.mgrid[0:h, 0:w]
    scan = np.where((yy % 4) == 0, 0.88, 1.0)[..., None].astype(np.float32)

    # Billboard 02: Electric Cyan & Mint Tech Grid ("SHIBUYA 109 · NEO VISION")
    b2 = np.zeros((h, w, 3), dtype=np.float32)
    t_x = xx.astype(np.float32) / float(w)
    b2[..., 0] = 0.05 + 0.08 * t_x
    b2[..., 1] = 0.24 + 0.36 * (1.0 - t_x)
    b2[..., 2] = 0.44 + 0.40 * t_x
    # Perspective cyber-grid lines
    grid = ((xx % 32) < 2) | ((yy % 32) < 2)
    b2 = np.where(grid[..., None], b2 * 1.25 + 0.06, b2)
    # Diamond geometric prism emblem on left (cx=104, cy=128)
    diamond = (np.abs(xx - 104) + np.abs(yy - 128)) < 68
    inner_d = (np.abs(xx - 104) + np.abs(yy - 128)) < 48
    b2[diamond] = (0.96, 0.98, 1.00)
    b2[inner_d] = (0.08, 0.86, 0.78)
    b2[np.abs(xx - 104) + np.abs(yy - 128) < 24] = (0.10, 0.16, 0.34)
    # Bold neon framing
    b2[:10, :] = (0.08, 0.10, 0.16)
    b2[-10:, :] = (0.08, 0.10, 0.16)
    b2[:, :10] = (0.08, 0.10, 0.16)
    b2[:, -10:] = (0.08, 0.10, 0.16)
    b2[178:218, 200:472] = (0.08, 0.12, 0.24)
    draw_crisp_text(b2, "SHIBUYA 109", (336, 78), scale_x=4, scale_y=6, color=(0.98, 0.99, 1.00), spacing_px=1)
    draw_crisp_text(b2, "NEO TOKYO", (336, 138), scale_x=4, scale_y=4, color=(0.24, 0.98, 0.86), spacing_px=1)
    draw_crisp_text(b2, "LIVE VISION", (336, 198), scale_x=3, scale_y=3, color=(1.00, 0.86, 0.28), spacing_px=1)
    save_png_rgb(tex_dir / "shibuya_led_billboard_02.png", np.clip(b2 * scan, 0.0, 1.0))

    # Billboard 03: Warm Amber Gold & Deep Indigo ("CAT STREET SOUND · RECORDS")
    b3 = np.zeros((h, w, 3), dtype=np.float32)
    t_y = yy.astype(np.float32) / float(h)
    b3[..., 0] = 0.14 + 0.10 * t_y
    b3[..., 1] = 0.11 + 0.06 * t_y
    b3[..., 2] = 0.26 + 0.14 * (1.0 - t_y)
    # Bold warm amber & coral chevron bands on right
    chev = ((xx - yy) > 220) & ((xx - yy) < 270)
    chev2 = ((xx - yy) > 282) & ((xx - yy) < 312)
    b3[chev] = (0.98, 0.72, 0.18)
    b3[chev2] = (0.98, 0.36, 0.28)
    # Bold soundwave spectrum bars across bottom-left
    bar_h = [42, 86, 118, 68, 102, 134, 78, 56]
    for i, bh in enumerate(bar_h):
        x0 = 28 + i * 22
        col = (1.00, 0.82, 0.24) if i % 2 == 0 else (0.98, 0.44, 0.34)
        b3[222 - bh : 222, x0 : x0 + 15] = col
    b3[:10, :] = (0.07, 0.07, 0.11)
    b3[-10:, :] = (0.07, 0.07, 0.11)
    b3[:, :10] = (0.07, 0.07, 0.11)
    b3[:, -10:] = (0.07, 0.07, 0.11)
    draw_crisp_text(b3, "CAT STREET", (332, 86), scale_x=4, scale_y=5, color=(1.00, 0.90, 0.44), spacing_px=1)
    draw_crisp_text(b3, "SOUND HALL", (332, 148), scale_x=4, scale_y=4, color=(0.98, 0.96, 0.92), spacing_px=1)
    draw_crisp_text(b3, "VINYL LIVE", (332, 204), scale_x=3, scale_y=3, color=(0.98, 0.48, 0.38), spacing_px=1)
    save_png_rgb(tex_dir / "shibuya_led_billboard_03.png", np.clip(b3 * scan, 0.0, 1.0))

    # Billboard 04: Sakura Rose & Matcha Emerald ("HACHIKO MATCHA · CAFE")
    b4 = np.zeros((h, w, 3), dtype=np.float32)
    b4[..., 0] = 0.08 + 0.14 * t_x
    b4[..., 1] = 0.30 + 0.16 * (1.0 - t_y)
    b4[..., 2] = 0.24 + 0.12 * t_y
    # Warm cream minimalist Tokyo poster block on left + geometric sakura petal flower
    b4[22:234, 24:198] = (0.96, 0.93, 0.86)
    cx, cy = 111, 128
    for ang_deg in range(0, 360, 72):
        rad = math.radians(ang_deg)
        px = cx + int(math.cos(rad) * 34)
        py = cy + int(math.sin(rad) * 34)
        pr2 = (xx - px) ** 2 + (yy - py) ** 2
        b4[pr2 <= 24 ** 2] = (0.98, 0.56, 0.72)
    b4[((xx - cx) ** 2 + (yy - cy) ** 2) <= 14 ** 2] = (0.98, 0.82, 0.26)
    b4[:10, :] = (0.08, 0.12, 0.11)
    b4[-10:, :] = (0.08, 0.12, 0.11)
    b4[:, :10] = (0.08, 0.12, 0.11)
    b4[:, -10:] = (0.08, 0.12, 0.11)
    draw_crisp_text(b4, "HACHIKO", (352, 82), scale_x=5, scale_y=6, color=(0.99, 0.96, 0.90), spacing_px=1)
    draw_crisp_text(b4, "MATCHA BAR", (352, 150), scale_x=4, scale_y=4, color=(1.00, 0.72, 0.82), spacing_px=1)
    draw_crisp_text(b4, "SHIBUYA CAFE", (352, 206), scale_x=3, scale_y=3, color=(0.86, 0.98, 0.76), spacing_px=1)
    save_png_rgb(tex_dir / "shibuya_led_billboard_04.png", np.clip(b4 * scan, 0.0, 1.0))

    print(f"[tokyo polish] Generated 3 new distinct Shibuya LED billboards in {tex_dir}")


def generate_london_fascias() -> None:
    """Create 4 distinct Victorian Soho storefront fascia signboard textures (512x96)."""
    tex_dir = LONDON_DIR / "textures"
    w, h = 512, 96
    specs = [
        ("london_fascia_crown_pub.png",      "THE CROWN SOHO PUB",  (0.08, 0.23, 0.15), (0.86, 0.68, 0.24), (0.97, 0.90, 0.66)),
        ("london_fascia_wardour_books.png",  "WARDOUR ST. BOOKS",   (0.11, 0.16, 0.29), (0.86, 0.70, 0.30), (0.97, 0.94, 0.84)),
        ("london_fascia_chinatown_tea.png",  "CHINATOWN TEA HOUSE", (0.44, 0.10, 0.11), (0.90, 0.72, 0.24), (0.98, 0.88, 0.56)),
        ("london_fascia_soho_vinyl.png",     "SOHO VINYL & BRASS",  (0.16, 0.17, 0.20), (0.84, 0.66, 0.26), (0.98, 0.86, 0.52)),
    ]
    for fname, title, bg, border, text_col in specs:
        img = np.zeros((h, w, 3), dtype=np.float32)
        img[:, :] = bg
        # Rich double brass Victorian signboard molding frame
        img[:8, :] = border
        img[-8:, :] = border
        img[:, :8] = border
        img[:, -8:] = border
        img[13:16, 14 : w - 14] = border
        img[h - 16 : h - 13, 14 : w - 14] = border
        # Corner brass rosettes
        for rx0, rx1 in [(16, 24), (w - 24, w - 16)]:
            img[44:52, rx0:rx1] = border
        sx = 3 if len(title) >= 18 else 4
        draw_crisp_text(img, title, (w // 2, h // 2), scale_x=sx, scale_y=5, color=text_col, spacing_px=1)
        save_png_rgb(tex_dir / fname, img)

    print(f"[london polish] Generated 4 distinct Soho storefront fascia textures in {tex_dir}")


def update_manifests_provenance() -> None:
    """ Mirror top-level `provenance.license_mode: CURATED_GLOBAL_CITY_PILOT` in Tokyo & London manifests."""
    targets = [
        (TOKYO_DIR / "tokyo_manifest.v1.json", "curated_tokyo_shibuya_pilot_v1"),
        (LONDON_DIR / "london_manifest.v1.json", "curated_london_soho_chinatown_pilot_v1"),
    ]
    for mpath, default_ds in targets:
        data = json.loads(mpath.read_text(encoding="utf-8"))
        # Preserve key order cleanly while inserting top-level `provenance` block
        prov = {
            "license_mode": "CURATED_GLOBAL_CITY_PILOT",
            "source_dataset": data.get("source_dataset", default_ds),
            "osm_derived": False,
        }
        data["provenance"] = prov
        data["city_license_mode"] = "CURATED_GLOBAL_CITY_PILOT"
        data["osm_derived"] = False
        mpath.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        print(f"[manifest P2-7] Updated {mpath.name} with top-level provenance.license_mode=CURATED_GLOBAL_CITY_PILOT")


def main() -> int:
    generate_tokyo_billboards()
    generate_london_fascias()
    update_manifests_provenance()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
