#!/usr/bin/env python3
"""Generate an original 1024x1024 flagship iOS App Icon for SCANMON.

Aesthetic: Direction A (QOVES Editorial + Optical Aperture) - warm terracotta-vermilion
field with deep cobalt optical ring, crisp Leica corner viewfinder brackets, chromatic
dot-matrix accent, and a bold geometric Kilnmug silhouette emblem in warm bone cream.
Zero external assets; 100% original procedural vector-antialiased supersampled render.
"""
from __future__ import annotations

import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter


def build_scanmon_icon(out_path: Path) -> None:
    # Render at 2048x2048 (2x supersampling) and downsample with LANCZOS for razor-crisp edges
    S = 2048
    cx, cy = S // 2, S // 2

    # 1. Rich editorial radial-gradient terracotta backdrop (iOS clips corners automatically -> full bleed!)
    base = Image.new("RGBA", (S, S), (217, 107, 67, 255))
    px = base.load()
    for y in range(S):
        ny = (y - cy * 0.88) / (S * 0.68)
        for x in range(S):
            nx = (x - cx * 0.96) / (S * 0.68)
            d = min(1.35, math.hypot(nx, ny))
            # Warm sunlit terracotta center -> rich burnt sienna rim with subtle deep slate vignette
            t = max(0.0, min(1.0, d / 1.25))
            r = int(232 * (1.0 - t) + 148 * t)
            g = int(124 * (1.0 - t) + 52 * t)
            b = int(76 * (1.0 - t) + 38 * t)
            px[x, y] = (r, g, b, 255)

    draw = ImageDraw.Draw(base, "RGBA")

    # 2. Subtle @Inmerson diagonal halftone dot matrix in top-right and bottom-left corners
    spacing = 52
    for gy in range(80, S - 80, spacing):
        for gx in range(80, S - 80, spacing):
            dist_c = math.hypot(gx - cx, gy - cy)
            if 580 < dist_c < 980:
                diag = ((gx - cx) - (gy - cy)) / S
                strength = max(0.0, min(1.0, abs(diag) * 1.45 - 0.18))
                if strength > 0.08:
                    rad = 4.0 + strength * 12.0
                    alpha = int(28 + strength * 68)
                    col = (255, 236, 214, alpha) if diag > 0 else (34, 62, 134, int(alpha * 0.9))
                    draw.ellipse((gx - rad, gy - rad, gx + rad, gy + rad), fill=col)

    # 3. Deep Obsidian-Cobalt circular optical aperture chamber (center hero medallion)
    ring_r = 650
    # Soft ambient drop shadow behind medallion
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sdraw = ImageDraw.Draw(shadow)
    sdraw.ellipse((cx - ring_r - 12, cy - ring_r + 36, cx + ring_r + 12, cy + ring_r + 60), fill=(36, 14, 10, 128))
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=42))
    base.alpha_composite(shadow)
    draw = ImageDraw.Draw(base, "RGBA")

    # Outer warm bone rim + deep cobalt optical core
    draw.ellipse((cx - ring_r, cy - ring_r, cx + ring_r, cy + ring_r), fill=(247, 239, 228, 255))
    inner_r = 610
    draw.ellipse((cx - inner_r, cy - inner_r, cx + inner_r, cy + inner_r), fill=(26, 48, 104, 255))

    # Smooth continuous inner cobalt radial glow (zero banding!)
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gpx = glow.load()
    gcy = cy - 64
    for y in range(cy - inner_r - 2, cy + inner_r + 2):
        dy = (y - gcy) / float(inner_r)
        for x in range(cx - inner_r - 2, cx + inner_r + 2):
            dx = (x - cx) / float(inner_r)
            d = math.hypot(dx, dy)
            if d <= 1.25:
                frac = max(0.0, min(1.0, 1.0 - d / 1.12))
                frac = frac * frac * (3.0 - 2.0 * frac)
                gpx[x, y] = (
                    int(22 + 56 * frac),
                    int(46 + 96 * frac),
                    int(108 + 132 * frac),
                    255,
                )
    # Mask glow to inner circle
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).ellipse((cx - inner_r, cy - inner_r, cx + inner_r, cy + inner_r), fill=255)
    base.paste(glow, (0, 0), mask)
    draw = ImageDraw.Draw(base, "RGBA")

    # Fine precision optical astrolabe ticks inside medallion
    tick_r_out = 568
    tick_r_in = 536
    draw.ellipse((cx - 552, cy - 552, cx + 552, cy + 552), outline=(146, 198, 255, 95), width=5)
    for deg in range(0, 360, 15):
        ang = math.radians(deg)
        r0 = tick_r_in - (16 if deg % 45 == 0 else 0)
        w = 8 if deg % 45 == 0 else 4
        col = (247, 239, 228, 190) if deg % 45 == 0 else (146, 198, 255, 110)
        x0, y0 = cx + math.cos(ang) * r0, cy + math.sin(ang) * r0
        x1, y1 = cx + math.cos(ang) * tick_r_out, cy + math.sin(ang) * tick_r_out
        draw.line((x0, y0, x1, y1), fill=col, width=w)

    # 4. Iconic Geometric Kilnmug Silhouette Emblem (stoneware vessel torso + seamless handle + ears + luminous eyes!)
    mx, my = cx - 28, cy + 56

    # Seamless mug handle loop anchored solidly into the stoneware vessel body
    draw.rounded_rectangle((mx + 145, my - 46, mx + 368, my + 206), radius=124, outline=(248, 240, 228, 255), width=58)
    draw.rounded_rectangle((mx + 160, my - 31, mx + 353, my + 191), radius=110, outline=(230, 114, 70, 255), width=20)

    # Playful twin ceramic horn-ears rising above head
    left_ear = [(mx - 178, my - 210), (mx - 268, my - 454), (mx - 132, my - 384), (mx - 68, my - 230)]
    right_ear = [(mx + 178, my - 210), (mx + 268, my - 454), (mx + 132, my - 384), (mx + 68, my - 230)]
    draw.polygon(left_ear, fill=(248, 240, 228, 255))
    draw.polygon(right_ear, fill=(248, 240, 228, 255))
    draw.polygon([(mx - 268, my - 454), (mx - 200, my - 414), (mx - 222, my - 344)], fill=(238, 122, 74, 255))
    draw.polygon([(mx + 268, my - 454), (mx + 200, my - 414), (mx + 222, my - 344)], fill=(238, 122, 74, 255))

    # Expressive rounded head
    draw.rounded_rectangle((mx - 232, my - 296, mx + 232, my - 10), radius=146, fill=(238, 124, 78, 255))

    # Stoneware vessel torso (warm terracotta clay)
    draw.rounded_rectangle((mx - 242, my - 46, mx + 242, my + 306), radius=122, fill=(224, 102, 58, 255))
    # Sturdy little feet
    draw.rounded_rectangle((mx - 168, my + 240, mx - 48, my + 362), radius=52, fill=(208, 88, 48, 255))
    draw.rounded_rectangle((mx + 48, my + 240, mx + 168, my + 362), radius=52, fill=(208, 88, 48, 255))

    # Iconic dipped cream-glaze flared mug rim collar (unmistakable ceramic coffee mug DNA!)
    draw.rounded_rectangle((mx - 274, my - 74, mx + 274, my + 60), radius=60, fill=(250, 243, 232, 255))
    for dx_c, r_drip in [(-168, 48), (-58, 58), (62, 50), (166, 44)]:
        draw.ellipse((mx + dx_c - r_drip, my + 12, mx + dx_c + r_drip, my + 12 + r_drip * 1.9), fill=(250, 243, 232, 255))
    draw.rounded_rectangle((mx - 234, my - 56, mx + 234, my - 30), radius=13, fill=(255, 255, 255, 200))

    # Glossy expressive Kilnmug eyes (amber iris + deep obsidian pupil + crisp twin catchlights)
    for ex in (mx - 92, mx + 92):
        ey = my - 162
        draw.ellipse((ex - 60, ey - 64, ex + 60, ey + 64), fill=(116, 44, 24, 220))
        draw.ellipse((ex - 54, ey - 58, ex + 54, ey + 58), fill=(252, 247, 238, 255))
        draw.ellipse((ex - 45, ey - 49, ex + 45, ey + 49), fill=(242, 168, 52, 255))
        draw.ellipse((ex - 31, ey - 35, ex + 31, ey + 35), fill=(22, 24, 34, 255))
        draw.ellipse((ex - 22, ey - 31, ex + 3, ey - 6), fill=(255, 255, 255, 255))
        draw.ellipse((ex + 9, ey + 9, ex + 22, ey + 22), fill=(255, 245, 224, 235))

    # 5. Four Leica-style optical viewfinder corner brackets (clean editorial framing!)
    pad = 212
    arm = 162
    thick = 28
    bracket_col = (252, 245, 236, 245)
    corners = [
        (pad, pad, 1, 1),
        (S - pad, pad, -1, 1),
        (pad, S - pad, 1, -1),
        (S - pad, S - pad, -1, -1),
    ]
    for x0, y0, sx, sy in corners:
        # Horizontal arm
        hx1 = x0 + sx * arm
        draw.rounded_rectangle(
            (min(x0, hx1), y0 - thick // 2, max(x0, hx1), y0 + thick // 2),
            radius=12,
            fill=bracket_col,
        )
        # Vertical arm
        vy1 = y0 + sy * arm
        draw.rounded_rectangle(
            (x0 - thick // 2, min(y0, vy1), x0 + thick // 2, max(y0, vy1)),
            radius=12,
            fill=bracket_col,
        )

    # 6. Downsample cleanly to 1024x1024 opaque RGB PNG (iOS App Store requirement: no alpha channel!)
    final_rgb = base.resize((1024, 1024), Image.Resampling.LANCZOS).convert("RGB")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    final_rgb.save(out_path, format="PNG", optimize=True)
    print(f"Generated flagship Scanmon iOS App Icon: {out_path} ({out_path.stat().st_size} bytes, 1024x1024 RGB)")


if __name__ == "__main__":
    build_scanmon_icon(
        Path(__file__).resolve().parent.parent / "client/godot-app/assets/icons/scanmon_app_icon_1024.png"
    )
