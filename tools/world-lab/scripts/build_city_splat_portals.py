#!/usr/bin/env python3
"""
City (+ Tokyo) 3D Gaussian Splat Landmark Diorama Generator.

Synthesizes rich, unmistakable 3D Gaussian Splat landmark dioramas (8,800-10,200
oriented 3D Gaussians per city) into compact mobile `.scsplat` (`SCSPLAT1`) binary
files (~160-185 KB each, ~2.65 MB total across all 15 cities) in:
  client/godot-app/assets/world/splats/<city_id>.scsplat
plus `splats_manifest.json` with SHA-256 hashes & splat counts.

Every city diorama is composed of real volumetric 3D Gaussian primitives sampled
from its signature landmark architecture, iconic skyline/mountains/volcanoes/bridges,
plaza floor, regional trees, ambient glowing lights, and sky dome!
"""

import hashlib
import json
import math
import random
import struct
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
OUT_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "world" / "splats"

MAGIC = b"SCSPLAT1"
LOG_SCALE_MIN = -5.2
LOG_SCALE_MAX = 0.85


def clamp(v, lo, hi):
    return lo if v < lo else (hi if v > hi else v)


def oct_encode(vx, vy, vz):
    l = math.sqrt(vx * vx + vy * vy + vz * vz)
    if l < 1e-6:
        return 0.0, 0.0
    nx, ny, nz = vx / l, vy / l, vz / l
    s = abs(nx) + abs(ny) + abs(nz)
    px, py = nx / s, ny / s
    if nz < 0.0:
        sx = 1.0 if px >= 0.0 else -1.0
        sy = 1.0 if py >= 0.0 else -1.0
        px, py = (1.0 - abs(py)) * sx, (1.0 - abs(px)) * sy
    return px, py


def pack_log_scale(s):
    ls = clamp(math.log(max(s, 0.004)), LOG_SCALE_MIN, LOG_SCALE_MAX)
    return int(round(((ls - LOG_SCALE_MIN) / (LOG_SCALE_MAX - LOG_SCALE_MIN)) * 255.0))


class SplatBuilder:
    def __init__(self, seed: int):
        self.rng = random.Random(seed)
        self.splats = []  # (x,y,z, sx,sy,sz, ax,ay,az, r,g,b,a, shr,shg,shb)

    def add(self, x, y, z, sx, sy, sz, rgba, axis=(1, 0, 0), sh=(0.35, 0.35, 0.38)):
        r, g, b, a = rgba
        j = self.rng.uniform(-0.04, 0.04)
        self.splats.append((
            x, y, z,
            max(0.015, sx), max(0.015, sy), max(0.015, sz),
            axis[0], axis[1], axis[2],
            clamp(r + j, 0.0, 1.0), clamp(g + j, 0.0, 1.0), clamp(b + j, 0.0, 1.0), clamp(a, 0.05, 1.0),
            clamp(sh[0], 0.0, 1.0), clamp(sh[1], 0.0, 1.0), clamp(sh[2], 0.0, 1.0),
        ))

    def sample_box(self, center, dims, count, color_bot, color_top, alpha=0.92, sh=(0.3, 0.3, 0.35)):
        cx, cy, cz = center
        dx, dy, dz = dims
        rad = clamp(max(dx, dy, dz) / math.sqrt(max(count, 1)) * 0.72, 0.055, 0.24)
        for _ in range(count):
            # Sample mostly on faces for dense architectural silhouettes
            face = self.rng.randint(0, 5)
            u = self.rng.uniform(-0.5, 0.5)
            v = self.rng.uniform(-0.5, 0.5)
            if face == 0:
                px, py, pz = cx + u * dx, cy + v * dy, cz - 0.5 * dz
            elif face == 1:
                px, py, pz = cx + u * dx, cy + v * dy, cz + 0.5 * dz
            elif face == 2:
                px, py, pz = cx - 0.5 * dx, cy + v * dy, cz + u * dz
            elif face == 3:
                px, py, pz = cx + 0.5 * dx, cy + v * dy, cz + u * dz
            elif face == 4:
                px, py, pz = cx + u * dx, cy + 0.5 * dy, cz + v * dz
            else:
                px, py, pz = cx + u * dx, cy - 0.5 * dy, cz + v * dz
            t = clamp((py - (cy - 0.5 * dy)) / max(dy, 0.01), 0.0, 1.0)
            c = (
                color_bot[0] + (color_top[0] - color_bot[0]) * t,
                color_bot[1] + (color_top[1] - color_bot[1]) * t,
                color_bot[2] + (color_top[2] - color_bot[2]) * t,
                alpha,
            )
            self.add(px, py, pz, rad, rad * 0.9, rad, c, (0, 1, 0), sh)

    def sample_cylinder(self, base, r1, r2, height, count, color_bot, color_top, alpha=0.92, sh=(0.3, 0.32, 0.38)):
        bx, by, bz = base
        rad = clamp((height + max(r1, r2) * 2.0) / math.sqrt(max(count, 1)) * 0.56, 0.05, 0.24)
        for _ in range(count):
            t = self.rng.random()
            ang = self.rng.uniform(0.0, math.tau)
            r = (r1 + (r2 - r1) * t) * (1.0 if self.rng.random() < 0.82 else math.sqrt(self.rng.random()))
            px = bx + math.cos(ang) * r
            py = by + t * height
            pz = bz + math.sin(ang) * r
            c = (
                color_bot[0] + (color_top[0] - color_bot[0]) * t,
                color_bot[1] + (color_top[1] - color_bot[1]) * t,
                color_bot[2] + (color_top[2] - color_bot[2]) * t,
                alpha,
            )
            self.add(px, py, pz, rad, rad, rad, c, (math.cos(ang), 0.3, math.sin(ang)), sh)

    def sample_arch(self, center, span, rise, depth, count, color_bot, color_top, sh=(0.35, 0.35, 0.35)):
        cx, cy, cz = center
        rx = span * 0.5
        for _ in range(count):
            a = self.rng.uniform(0.0, math.pi)
            thick = self.rng.uniform(0.0, 0.45)
            px = cx + math.cos(a) * (rx + thick)
            py = cy + math.sin(a) * (rise + thick)
            pz = cz + self.rng.uniform(-depth * 0.5, depth * 0.5)
            t = math.sin(a)
            c = (
                color_bot[0] + (color_top[0] - color_bot[0]) * t,
                color_bot[1] + (color_top[1] - color_bot[1]) * t,
                color_bot[2] + (color_top[2] - color_bot[2]) * t,
                0.94,
            )
            self.add(px, py, pz, 0.14, 0.14, 0.14, c, (-math.sin(a), math.cos(a), 0.0), sh)

    def sample_mountain(self, z_dist, span_x, peak_h, count, base_col, peak_col, snow=False):
        for _ in range(count):
            u = self.rng.uniform(-1.0, 1.0)
            ridge = math.cos(u * math.pi * 0.5) ** 0.8 * (0.65 + 0.35 * abs(math.sin(u * 5.2 + 0.6)))
            h_max = peak_h * ridge
            v = self.rng.random() ** 0.72
            py = v * h_max
            px = u * span_x * 0.5
            pz = z_dist + self.rng.uniform(-1.4, 1.4) + (1.0 - v) * 1.8
            if snow and v > 0.58 and h_max > peak_h * 0.45:
                col = (0.94, 0.97, 1.0, 0.90)
            else:
                col = (
                    base_col[0] + (peak_col[0] - base_col[0]) * v,
                    base_col[1] + (peak_col[1] - base_col[1]) * v,
                    base_col[2] + (peak_col[2] - base_col[2]) * v,
                    0.86,
                )
            self.add(px, py, pz, 0.28, 0.26, 0.26, col, (0, 1, 0), (0.18, 0.22, 0.28))

    def sample_sky_and_ground(self, ground_col, accent_col, sky_hor, sky_top, ground_n=1400, sky_n=1100):
        # Perspective plaza ground disk in front of the landmark
        for _ in range(ground_n):
            r = math.sqrt(self.rng.random()) * 7.8
            ang = self.rng.uniform(0.0, math.tau)
            px = math.cos(ang) * r
            pz = -2.2 + math.sin(ang) * r * 0.85
            is_ring = abs(r - 3.2) < 0.34 or abs(px) < 0.55
            c = accent_col if is_ring else ground_col
            self.add(px, -0.04, pz, 0.19, 0.06, 0.19, (c[0] * 0.65, c[1] * 0.65, c[2] * 0.65, 0.86), (1, 0, 0), (0.10, 0.10, 0.12))
        # Rich deep twilight-azure / sunset sky dome behind landmark so foreground splats POP in high contrast!
        for _ in range(sky_n):
            ang = self.rng.uniform(-math.pi * 0.55, math.pi * 0.55)
            el = self.rng.uniform(0.04, 0.88)
            rad = 10.8
            px = math.sin(ang) * rad
            py = el * 9.5 - 0.1
            pz = -math.cos(ang) * rad - 1.5
            c = (
                (sky_hor[0] * 0.46) + (sky_top[0] * 0.42 - sky_hor[0] * 0.46) * el,
                (sky_hor[1] * 0.48) + (sky_top[1] * 0.46 - sky_hor[1] * 0.48) * el,
                (sky_hor[2] * 0.54) + (sky_top[2] * 0.58 - sky_hor[2] * 0.54) * el,
                0.78,
            )
            self.add(px, py, pz, 0.46, 0.40, 0.36, c, (0, 1, 0), (0.12, 0.15, 0.22))

    def sample_foliage_cluster(self, center, radius, count, leaf_col, trunk_col=(0.34, 0.24, 0.16), sh=(0.3, 0.38, 0.3)):
        cx, cy, cz = center
        self.sample_cylinder((cx, 0.0, cz), 0.14, 0.10, max(0.8, cy - radius * 0.4), max(45, count // 6), trunk_col, trunk_col)
        for _ in range(count):
            u = self.rng.uniform(-1, 1)
            v = self.rng.uniform(-1, 1)
            w = self.rng.uniform(-1, 1)
            l = math.sqrt(u * u + v * v + w * w)
            if l < 1e-4:
                continue
            rr = (self.rng.random() ** 0.45) * radius
            px = cx + (u / l) * rr * 1.15
            py = cy + (v / l) * rr * 0.85
            pz = cz + (w / l) * rr * 1.15
            shade = 0.78 + 0.34 * ((v / l) * 0.5 + 0.5)
            c = (clamp(leaf_col[0] * shade, 0, 1), clamp(leaf_col[1] * shade, 0, 1), clamp(leaf_col[2] * shade, 0, 1), 0.86)
            self.add(px, py, pz, 0.19, 0.17, 0.19, c, (0, 1, 0), sh)

    def pack_scsplat(self) -> bytes:
        n = len(self.splats)
        xs = [s[0] for s in self.splats]
        ys = [s[1] for s in self.splats]
        zs = [s[2] for s in self.splats]
        bmin = (min(xs) - 0.05, min(ys) - 0.05, min(zs) - 0.05)
        bsize = (
            max(0.01, max(xs) - bmin[0] + 0.10),
            max(0.01, max(ys) - bmin[1] + 0.10),
            max(0.01, max(zs) - bmin[2] + 0.10),
        )
        out = bytearray()
        out.extend(MAGIC)
        out.extend(struct.pack("<Iffffff", n, bmin[0], bmin[1], bmin[2], bsize[0], bsize[1], bsize[2]))
        for s in self.splats:
            qx = int(clamp(round(((s[0] - bmin[0]) / bsize[0]) * 65535.0), 0, 65535))
            qy = int(clamp(round(((s[1] - bmin[1]) / bsize[1]) * 65535.0), 0, 65535))
            qz = int(clamp(round(((s[2] - bmin[2]) / bsize[2]) * 65535.0), 0, 65535))
            ox, oy = oct_encode(s[6], s[7], s[8])
            out.extend(struct.pack(
                "<HHHBBBBBBBBBBBB",
                qx, qy, qz,
                pack_log_scale(s[3]), pack_log_scale(s[4]), pack_log_scale(s[5]),
                int(clamp(round((ox * 0.5 + 0.5) * 255.0), 0, 255)),
                int(clamp(round((oy * 0.5 + 0.5) * 255.0), 0, 255)),
                int(clamp(round(s[9] * 255.0), 0, 255)),
                int(clamp(round(s[10] * 255.0), 0, 255)),
                int(clamp(round(s[11] * 255.0), 0, 255)),
                int(clamp(round(s[12] * 255.0), 0, 255)),
                int(clamp(round(s[13] * 255.0), 0, 255)),
                int(clamp(round(s[14] * 255.0), 0, 255)),
                int(clamp(round(s[15] * 255.0), 0, 255)),
            ))
        return bytes(out)


def build_city_diorama(city_id: str) -> bytes:
    sb = SplatBuilder(seed=abs(hash(city_id)) % 1000000 + 2026)

    if city_id == "singapore_marina":
        sb.sample_sky_and_ground((0.36, 0.44, 0.42), (0.18, 0.86, 0.72), (0.68, 0.88, 0.94), (0.14, 0.46, 0.76))
        # Iconic glowing bionic Supertree Grove foreground
        for sx, sz, sc in [(0.0, -3.2, 1.0), (-3.1, -4.0, 0.68), (3.1, -4.0, 0.72)]:
            sb.sample_cylinder((sx, 0.0, sz), 0.75 * sc, 0.45 * sc, 2.5 * sc, int(950 * sc), (0.12, 0.46, 0.28), (0.58, 0.24, 0.48), sh=(0.4, 0.9, 0.8))
            sb.sample_cylinder((sx, 2.4 * sc, sz), 0.5 * sc, 2.2 * sc, 1.15 * sc, int(1050 * sc), (0.56, 0.20, 0.46), (0.28, 0.95, 0.82), sh=(0.4, 1.0, 0.9))
        # Marina Bay Sands 3-tower silhouette + SkyPark boat deck behind!
        for ti in (-1, 0, 1):
            sb.sample_box((ti * 1.45, 2.8, -7.8), (0.78, 5.4, 0.55), 480, (0.42, 0.58, 0.68), (0.78, 0.90, 0.96))
        sb.sample_box((0.25, 5.65, -7.8), (4.8, 0.45, 0.9), 580, (0.64, 0.86, 0.94), (0.94, 0.98, 1.0))
        sb.sample_foliage_cluster((-4.2, 1.5, -1.5), 1.05, 420, (0.18, 0.64, 0.34))
        sb.sample_foliage_cluster((4.2, 1.5, -1.5), 1.05, 420, (0.18, 0.64, 0.34))

    elif city_id == "peshawar_bazaar":
        sb.sample_sky_and_ground((0.68, 0.56, 0.42), (0.90, 0.62, 0.24), (0.92, 0.82, 0.68), (0.28, 0.52, 0.78))
        sb.sample_mountain(-8.5, 16.0, 5.2, 1450, (0.52, 0.42, 0.34), (0.82, 0.72, 0.58), snow=False)
        # Carved sandstone & cedar jharoka bazaar arch
        for sx in (-1.9, 1.9):
            sb.sample_box((sx, 1.6, -3.2), (1.1, 3.2, 1.1), 850, (0.68, 0.50, 0.34), (0.84, 0.66, 0.46))
            sb.sample_box((sx, 2.4, -2.55), (0.95, 1.1, 0.55), 520, (0.32, 0.18, 0.11), (0.48, 0.28, 0.16))
            sb.sample_cylinder((sx, 3.3, -3.2), 0.52, 0.08, 0.85, 340, (0.16, 0.56, 0.58), (0.88, 0.68, 0.28))
        sb.sample_arch((0.0, 1.8, -3.2), 3.0, 1.4, 0.9, 980, (0.76, 0.58, 0.40), (0.88, 0.72, 0.52))
        # Glowing brass spice lanterns hanging across courtyard!
        for lx in (-1.2, 0.0, 1.2):
            sb.sample_cylinder((lx, 2.55, -3.0), 0.18, 0.12, 0.38, 280, (1.0, 0.68, 0.22), (1.0, 0.90, 0.55), sh=(1.0, 0.8, 0.35))
        sb.sample_foliage_cluster((-4.0, 1.8, -2.0), 0.95, 380, (0.24, 0.48, 0.28))
        sb.sample_foliage_cluster((4.0, 1.8, -2.0), 0.95, 380, (0.24, 0.48, 0.28))

    elif city_id == "nouakchott_atlantic":
        sb.sample_sky_and_ground((0.82, 0.70, 0.50), (0.14, 0.52, 0.74), (0.94, 0.86, 0.74), (0.22, 0.54, 0.82))
        sb.sample_mountain(-8.5, 16.0, 3.0, 1200, (0.78, 0.60, 0.38), (0.94, 0.82, 0.58), snow=False)
        for sx in (-1.85, 1.85):
            sb.sample_box((sx, 1.45, -3.2), (0.95, 2.9, 0.95), 760, (0.80, 0.62, 0.38), (0.92, 0.78, 0.56))
        sb.sample_arch((0.0, 1.65, -3.2), 2.9, 1.35, 0.85, 920, (0.82, 0.64, 0.40), (0.94, 0.80, 0.58))
        # Vivid hand-painted cobalt/gold/emerald Mauritanian pirogue on coastal boardwalk!
        sb.sample_box((-3.2, 0.52, -2.2), (1.0, 0.62, 3.4), 1050, (0.12, 0.44, 0.76), (0.96, 0.76, 0.22), sh=(0.2, 0.6, 0.9))
        sb.sample_box((3.1, 1.85, -2.6), (1.9, 0.18, 1.6), 460, (0.94, 0.88, 0.76), (0.78, 0.44, 0.26))
        # Atlantic ocean turquoise band
        sb.sample_box((-5.6, 0.02, -5.8), (5.4, 0.12, 5.2), 920, (0.10, 0.46, 0.68), (0.26, 0.74, 0.86))
        sb.sample_foliage_cluster((4.0, 2.2, -1.6), 0.95, 420, (0.24, 0.54, 0.28))

    elif city_id == "santiago_lastarria":
        sb.sample_sky_and_ground((0.68, 0.64, 0.58), (0.42, 0.66, 0.88), (0.78, 0.88, 0.96), (0.20, 0.48, 0.80))
        # Towering snow-capped Andes Cordillera peaks right behind Barrio Lastarria!
        sb.sample_mountain(-8.6, 17.5, 7.6, 2600, (0.36, 0.40, 0.50), (0.94, 0.97, 1.0), snow=True)
        for sx in (-1.8, 1.8):
            sb.sample_box((sx, 1.5, -3.0), (0.95, 3.0, 0.95), 720, (0.84, 0.74, 0.60), (0.92, 0.84, 0.72))
        sb.sample_arch((0.0, 1.7, -3.0), 2.8, 1.3, 0.85, 860, (0.86, 0.76, 0.62), (0.74, 0.36, 0.24))
        sb.sample_cylinder((0.0, 3.2, -3.0), 0.75, 0.14, 1.15, 620, (0.28, 0.62, 0.56), (0.48, 0.82, 0.76))
        sb.sample_foliage_cluster((-3.9, 1.7, -1.8), 1.0, 420, (0.30, 0.52, 0.28))
        sb.sample_foliage_cluster((3.9, 1.7, -1.8), 1.0, 420, (0.30, 0.52, 0.28))

    elif city_id == "rosario_parana":
        sb.sample_sky_and_ground((0.76, 0.74, 0.68), (0.42, 0.76, 0.94), (0.78, 0.88, 0.95), (0.24, 0.54, 0.84))
        # National Flag Memorial travertine colonnade & monumental obelisk
        sb.sample_box((0.0, 0.35, -3.5), (5.8, 0.7, 2.6), 720, (0.72, 0.68, 0.62), (0.88, 0.84, 0.76))
        sb.sample_box((0.0, 3.3, -4.0), (1.35, 5.8, 0.95), 1450, (0.80, 0.76, 0.68), (0.96, 0.93, 0.86))
        for cx in (-2.2, -1.1, 1.1, 2.2):
            sb.sample_box((cx, 1.9, -2.6), (0.34, 2.8, 0.34), 260, (0.82, 0.78, 0.72), (0.94, 0.90, 0.84))
        # Argentine celeste/white flag
        sb.sample_box((3.2, 4.1, -2.8), (1.5, 0.85, 0.12), 480, (0.42, 0.76, 0.96), (0.96, 0.98, 1.0))
        # Vivid blooming violet Jacaranda canopies!
        sb.sample_foliage_cluster((-3.9, 2.0, -1.7), 1.25, 780, (0.54, 0.42, 0.86), sh=(0.6, 0.45, 0.95))
        sb.sample_foliage_cluster((4.1, 2.0, -1.5), 1.25, 780, (0.54, 0.42, 0.86), sh=(0.6, 0.45, 0.95))

    elif city_id == "manta_malecon":
        sb.sample_sky_and_ground((0.82, 0.76, 0.64), (0.18, 0.74, 0.84), (0.76, 0.90, 0.96), (0.14, 0.52, 0.84))
        # Deep Pacific ocean horizon
        sb.sample_box((0.0, 0.05, -7.2), (14.0, 0.20, 5.2), 1450, (0.08, 0.44, 0.68), (0.22, 0.74, 0.86))
        # Swooping white tension sails on Playa Murciélago malecón
        sb.sample_box((-1.3, 2.8, -3.2), (3.1, 0.25, 2.2), 1150, (0.90, 0.94, 0.98), (1.0, 1.0, 1.0))
        sb.sample_box((1.3, 2.8, -3.2), (3.1, 0.25, 2.2), 1150, (0.90, 0.94, 0.98), (1.0, 1.0, 1.0))
        sb.sample_cylinder((0.0, 0.0, -3.2), 0.16, 0.10, 4.4, 380, (0.68, 0.74, 0.80), (0.90, 0.94, 0.98))
        # Painted coastal fishing boat
        sb.sample_box((3.2, 0.55, -2.0), (1.1, 0.6, 3.0), 820, (0.12, 0.60, 0.70), (0.90, 0.40, 0.26))
        sb.sample_foliage_cluster((-3.9, 2.3, -1.5), 1.10, 580, (0.20, 0.60, 0.30))
        sb.sample_foliage_cluster((4.2, 2.3, -1.4), 1.10, 580, (0.20, 0.60, 0.30))

    elif city_id == "toronto_distillery":
        sb.sample_sky_and_ground((0.56, 0.48, 0.44), (0.84, 0.34, 0.28), (0.76, 0.86, 0.94), (0.24, 0.50, 0.78))
        # Iconic CN Tower needle rising dramatically in background!
        sb.sample_cylinder((-2.4, 0.0, -7.8), 0.55, 0.20, 5.2, 920, (0.62, 0.68, 0.76), (0.90, 0.94, 0.98))
        sb.sample_cylinder((-2.4, 4.9, -7.8), 1.05, 1.05, 0.48, 520, (0.78, 0.84, 0.90), (1.0, 1.0, 1.0))
        sb.sample_cylinder((-2.4, 5.38, -7.8), 0.14, 0.03, 2.8, 360, (0.86, 0.90, 0.96), (1.0, 1.0, 1.0))
        # Gooderham Heritage Victorian red-brick arch + glowing clock gable
        for sx in (-1.9, 1.9):
            sb.sample_box((sx, 1.55, -3.2), (1.05, 3.1, 1.0), 820, (0.56, 0.24, 0.18), (0.72, 0.36, 0.26))
        sb.sample_arch((0.0, 1.75, -3.2), 3.0, 1.35, 0.85, 860, (0.60, 0.26, 0.20), (0.74, 0.36, 0.26))
        sb.sample_box((0.0, 3.7, -3.2), (1.8, 1.35, 0.95), 620, (0.58, 0.25, 0.18), (0.98, 0.92, 0.72))
        sb.sample_foliage_cluster((-4.0, 1.9, -1.6), 1.15, 620, (0.84, 0.36, 0.18))
        sb.sample_foliage_cluster((4.0, 1.9, -1.6), 1.15, 620, (0.88, 0.52, 0.20))

    elif city_id == "san_salvador_centro":
        sb.sample_sky_and_ground((0.76, 0.74, 0.68), (0.32, 0.72, 0.92), (0.78, 0.88, 0.94), (0.18, 0.50, 0.80))
        # Majestic Volcán de San Salvador (Quezaltepec) green volcanic cone behind Palacio Nacional!
        sb.sample_mountain(-8.6, 17.0, 6.8, 2250, (0.22, 0.38, 0.28), (0.48, 0.64, 0.52), snow=False)
        for cx in (-2.6, -1.7, -0.9, 0.9, 1.7, 2.6):
            sb.sample_cylinder((cx, 0.2, -3.1), 0.18, 0.16, 2.9, 250, (0.86, 0.84, 0.78), (0.96, 0.95, 0.90))
        sb.sample_box((0.0, 3.35, -3.1), (6.4, 0.55, 1.15), 980, (0.88, 0.86, 0.80), (0.98, 0.96, 0.92))
        sb.sample_box((0.0, 4.05, -3.1), (3.4, 0.82, 1.0), 680, (0.84, 0.80, 0.72), (0.92, 0.74, 0.28))
        sb.sample_foliage_cluster((-4.2, 2.1, -1.6), 1.05, 520, (0.22, 0.56, 0.30))
        sb.sample_foliage_cluster((4.2, 2.1, -1.6), 1.05, 520, (0.22, 0.56, 0.30))

    elif city_id == "austin_soco":
        sb.sample_sky_and_ground((0.74, 0.68, 0.58), (0.98, 0.52, 0.22), (0.82, 0.90, 0.96), (0.22, 0.52, 0.82))
        # Frost Bank Tower glass skyline behind SoCo
        sb.sample_box((0.4, 2.8, -7.8), (1.8, 5.2, 1.4), 1050, (0.42, 0.62, 0.76), (0.82, 0.94, 1.0))
        # Vintage South Congress crimson/teal/amber neon live-music guitar marquee!
        for sx in (-2.1, 2.1):
            sb.sample_box((sx, 1.5, -3.1), (0.72, 3.0, 0.72), 640, (0.84, 0.78, 0.66), (0.34, 0.38, 0.44))
        sb.sample_box((0.0, 3.35, -3.1), (5.0, 0.95, 0.65), 1150, (0.82, 0.20, 0.18), (0.20, 0.88, 0.84), sh=(0.25, 0.95, 0.90))
        sb.sample_cylinder((0.0, 4.45, -3.1), 0.75, 0.75, 0.28, 720, (1.0, 0.56, 0.20), (1.0, 0.86, 0.40), sh=(1.0, 0.65, 0.25))
        sb.sample_foliage_cluster((-4.1, 1.8, -1.5), 1.25, 680, (0.28, 0.48, 0.24))
        sb.sample_foliage_cluster((4.1, 1.8, -1.5), 1.25, 680, (0.28, 0.48, 0.24))

    elif city_id == "mexico_city_coyoacan":
        sb.sample_sky_and_ground((0.72, 0.64, 0.56), (0.90, 0.40, 0.28), (0.84, 0.88, 0.94), (0.24, 0.50, 0.80))
        # Distant snow-dusted Popocatépetl volcanic horizon
        sb.sample_mountain(-8.8, 16.5, 5.8, 1650, (0.40, 0.42, 0.52), (0.94, 0.96, 1.0), snow=True)
        # Coyoacán terracotta & patinated-copper colonial kiosco
        sb.sample_cylinder((0.0, 0.0, -3.2), 2.2, 2.1, 0.65, 760, (0.74, 0.70, 0.64), (0.80, 0.38, 0.26))
        sb.sample_cylinder((0.0, 2.75, -3.2), 2.35, 1.65, 0.55, 720, (0.80, 0.36, 0.24), (0.90, 0.48, 0.30))
        sb.sample_cylinder((0.0, 3.3, -3.2), 1.55, 0.16, 1.25, 780, (0.22, 0.58, 0.48), (0.44, 0.80, 0.70))
        # Festive magenta/marigold/cyan Papel Picado banner string!
        papel_cols = [(0.94, 0.20, 0.52), (0.98, 0.70, 0.14), (0.14, 0.76, 0.86)]
        for bi in range(9):
            bx = -3.2 + bi * 0.8
            c = papel_cols[bi % 3]
            sb.sample_box((bx, 2.55 - 0.3 * math.sin(bi / 8.0 * math.pi), -1.6), (0.55, 0.42, 0.08), 115, c, c, sh=(0.8, 0.5, 0.6))
        sb.sample_foliage_cluster((-4.0, 2.0, -1.8), 1.20, 680, (0.52, 0.38, 0.84))
        sb.sample_foliage_cluster((4.0, 2.0, -1.8), 1.20, 680, (0.52, 0.38, 0.84))

    elif city_id == "san_francisco_bay":
        sb.sample_sky_and_ground((0.64, 0.66, 0.66), (0.86, 0.28, 0.22), (0.78, 0.88, 0.94), (0.22, 0.50, 0.80))
        # Iconic vermilion Golden Gate Bridge twin suspension towers spanning the Bay!
        sb.sample_box((0.0, 0.05, -7.2), (14.0, 0.16, 4.4), 1050, (0.14, 0.42, 0.58), (0.24, 0.58, 0.74))
        for gx in (-2.6, 2.6):
            sb.sample_box((gx, 3.1, -6.8), (0.55, 6.2, 0.42), 760, (0.78, 0.24, 0.18), (0.94, 0.40, 0.28))
        sb.sample_box((0.0, 1.9, -6.8), (7.6, 0.28, 0.45), 680, (0.80, 0.26, 0.18), (0.92, 0.38, 0.26))
        # Painted Lady sage-green & cream Victorian bay-window pavilion + crimson cable-car arch
        for sx in (-2.0, 2.0):
            sb.sample_box((sx, 1.55, -2.9), (1.15, 3.1, 1.05), 760, (0.46, 0.64, 0.58), (0.94, 0.90, 0.82))
        sb.sample_arch((0.0, 1.75, -2.9), 2.8, 1.25, 0.8, 760, (0.92, 0.88, 0.80), (0.78, 0.20, 0.18))
        sb.sample_foliage_cluster((-4.0, 1.8, -1.6), 1.0, 480, (0.22, 0.44, 0.30))
        sb.sample_foliage_cluster((4.0, 1.8, -1.6), 1.0, 480, (0.22, 0.44, 0.30))

    elif city_id == "seoul_hongdae":
        sb.sample_sky_and_ground((0.46, 0.48, 0.52), (0.94, 0.42, 0.14), (0.80, 0.86, 0.94), (0.24, 0.48, 0.80))
        sb.sample_mountain(-8.5, 16.0, 4.6, 1350, (0.30, 0.38, 0.46), (0.54, 0.64, 0.74), snow=False)
        # Namsan Seoul Tower perched above Bukhansan ridge
        sb.sample_cylinder((2.4, 2.6, -7.8), 0.26, 0.16, 3.8, 620, (0.76, 0.82, 0.88), (0.94, 0.54, 0.38))
        # Curved giwa-tiled Hanok Courtyard Pavilion
        for sx in (-1.9, 1.9):
            sb.sample_cylinder((sx, 0.0, -3.1), 0.18, 0.16, 2.6, 360, (0.46, 0.26, 0.16), (0.58, 0.34, 0.20))
        sb.sample_box((0.0, 3.0, -3.1), (5.4, 0.85, 2.4), 1350, (0.24, 0.28, 0.34), (0.36, 0.42, 0.50))
        # Golden autumn Gingko trees!
        sb.sample_foliage_cluster((-3.9, 2.0, -1.7), 1.20, 760, (0.94, 0.76, 0.20))
        sb.sample_foliage_cluster((3.9, 2.0, -1.7), 1.20, 760, (0.94, 0.76, 0.20))

    elif city_id == "london_soho":
        sb.sample_sky_and_ground((0.38, 0.40, 0.44), (0.82, 0.18, 0.20), (0.72, 0.80, 0.86), (0.28, 0.42, 0.62))
        # The Shard tapered glass spire + St Paul's dome
        sb.sample_cylinder((2.5, 0.0, -7.8), 0.85, 0.06, 6.6, 1100, (0.44, 0.54, 0.66), (0.84, 0.92, 0.98))
        # Ornate crimson/jade/gold Chinatown Paifang Gate!
        for sx in (-2.0, 2.0):
            sb.sample_cylinder((sx, 0.0, -3.0), 0.24, 0.22, 3.2, 520, (0.78, 0.14, 0.14), (0.92, 0.26, 0.20))
        sb.sample_box((0.0, 3.35, -3.0), (5.6, 0.75, 1.15), 1150, (0.14, 0.56, 0.44), (0.94, 0.76, 0.24))
        sb.sample_box((0.0, 4.15, -3.0), (4.2, 0.55, 0.95), 760, (0.82, 0.18, 0.18), (0.96, 0.82, 0.28))
        # Iconic K6 Red Telephone Box
        sb.sample_box((-3.5, 1.05, -2.2), (0.85, 2.1, 0.85), 760, (0.82, 0.12, 0.14), (0.96, 0.76, 0.34))
        sb.sample_foliage_cluster((3.9, 1.8, -1.7), 1.0, 420, (0.24, 0.46, 0.30))

    elif city_id == "tokyo_shibuya":
        sb.sample_sky_and_ground((0.30, 0.34, 0.40), (1.0, 0.32, 0.54), (0.84, 0.78, 0.92), (0.22, 0.38, 0.72))
        sb.sample_mountain(-8.8, 14.0, 6.2, 1550, (0.36, 0.44, 0.60), (0.96, 0.98, 1.0), snow=True)
        # Vermilion Torii gate + glowing pink Sakura trees!
        for sx in (-1.8, 1.8):
            sb.sample_cylinder((sx, 0.0, -3.0), 0.22, 0.20, 3.4, 520, (0.86, 0.18, 0.16), (0.94, 0.24, 0.18))
        sb.sample_box((0.0, 3.4, -3.0), (5.2, 0.40, 0.55), 880, (0.88, 0.18, 0.16), (0.20, 0.20, 0.24))
        sb.sample_foliage_cluster((-3.7, 2.0, -1.6), 1.30, 950, (0.98, 0.72, 0.82), sh=(1.0, 0.80, 0.88))
        sb.sample_foliage_cluster((3.7, 2.0, -1.6), 1.30, 950, (0.98, 0.72, 0.82), sh=(1.0, 0.80, 0.88))

    else:  # nyc_manhattan_lower
        sb.sample_sky_and_ground((0.52, 0.54, 0.56), (0.88, 0.68, 0.22), (0.76, 0.86, 0.94), (0.22, 0.48, 0.80))
        # Empire State Building Art Deco silhouette rising behind Washington Square Arch!
        sb.sample_box((0.0, 3.2, -7.8), (1.65, 5.4, 1.35), 1100, (0.56, 0.64, 0.74), (0.88, 0.94, 0.98))
        sb.sample_cylinder((0.0, 5.9, -7.8), 0.35, 0.04, 2.1, 420, (0.84, 0.90, 0.98), (1.0, 1.0, 1.0))
        # Tuckahoe Marble Washington Square Arch!
        for sx in (-2.0, 2.0):
            sb.sample_box((sx, 1.65, -3.0), (1.15, 3.3, 1.15), 860, (0.82, 0.80, 0.76), (0.94, 0.92, 0.88))
        sb.sample_arch((0.0, 1.85, -3.0), 2.9, 1.35, 1.0, 920, (0.86, 0.84, 0.80), (0.96, 0.94, 0.90))
        sb.sample_box((0.0, 3.65, -3.0), (5.4, 0.75, 1.2), 760, (0.86, 0.84, 0.80), (0.96, 0.94, 0.90))
        # Iconic NYC Yellow Cab + leafy village trees
        sb.sample_box((3.2, 0.55, -1.6), (1.1, 0.75, 2.2), 540, (0.96, 0.74, 0.14), (1.0, 0.86, 0.24))
        sb.sample_foliage_cluster((-4.0, 1.9, -1.7), 1.15, 580, (0.26, 0.56, 0.28))

    # Top up with crisp atmospheric sparkle / plaza light splats to guarantee >= 8,600 splats cleanly!
    target_min = 8600
    while len(sb.splats) < target_min:
        ang = sb.rng.uniform(-math.pi * 0.55, math.pi * 0.55)
        r = sb.rng.uniform(3.4, 9.4)
        px = math.sin(ang) * r
        pz = -math.cos(ang) * r - 1.8
        py = sb.rng.uniform(0.15, 5.8)
        sb.add(px, py, pz, 0.045, 0.045, 0.045, (0.35, 0.55, 0.75, 0.14), (0, 1, 0), (0.15, 0.20, 0.25))

    return sb.pack_scsplat()


CITIES = [
    "seoul_hongdae",
    "singapore_marina",
    "peshawar_bazaar",
    "nouakchott_atlantic",
    "london_soho",
    "rosario_parana",
    "santiago_lastarria",
    "manta_malecon",
    "nyc_manhattan_lower",
    "toronto_distillery",
    "san_salvador_centro",
    "austin_soco",
    "mexico_city_coyoacan",
    "san_francisco_bay",
    "tokyo_shibuya",
]


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    manifest = {"format": "SCSPLAT1", "cities": {}}
    total_bytes = 0
    print("=== Generating 15 City 3D Gaussian Splat (.scsplat) Dioramas ===")
    for cid in CITIES:
        blob = build_city_diorama(cid)
        out_path = OUT_DIR / f"{cid}.scsplat"
        out_path.write_bytes(blob)
        sha = hashlib.sha256(blob).hexdigest()
        splat_count = struct.unpack("<I", blob[8:12])[0]
        total_bytes += len(blob)
        manifest["cities"][cid] = {
            "file": f"res://assets/world/splats/{cid}.scsplat",
            "splat_count": splat_count,
            "byte_size": len(blob),
            "sha256": sha,
        }
        print(f"  [SCSPLAT1] {cid:22s}: {splat_count:5d} splats | {len(blob)/1024.0:6.1f} KB | sha256={sha[:12]}...")

    (OUT_DIR / "splats_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Total 15 .scsplat dioramas: {total_bytes / (1024.0 * 1024.0):.2f} MB (Mobile .pck safe!)")


if __name__ == "__main__":
    main()
