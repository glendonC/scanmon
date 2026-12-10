#!/usr/bin/env python3
"""
Scanmon World Lab - Extra Sculpted NYC Street-Life Props (Blender 5.2.3 LTS)
============================================================================
Builds 5 crisp, stylized, textured, mobile-budget .glb Manhattan street-life
props into `client/godot-app/assets/world/props/` and renders a studio EEVEE
contact sheet into `tools/world-lab/outputs/asset_previews/06_nyc_extra_street_props.png`:

  1. nyc_alamo_cube.glb (~500 tris) - Iconic black weathered-bronze tilted
                                             Astor Place Alamo Cube on rotated pedestal
  2. nyc_subway_entrance.glb (~900 tris) - Classic green cast-iron Manhattan subway
                                             stair railing, illuminated globes & sign
  3. nyc_cafe_awning_set.glb (~800 tris) - Greenwich Village striped canvas cafe
                                             awning + 2 wrought-iron bistro tables & chairs
  4. nyc_traffic_signal.glb (~600 tris) - Iconic yellow NYC steel mast arm with
                                             glowing R/A/G traffic lights & crosswalk box
  5. nyc_pigeon.glb (~260 tris) - Stylized low-poly Manhattan gliding pigeon

All packed base PBR textures come exclusively from verified CC0 1.0 assets
already cataloged in `client/godot-app/assets/ATTRIBUTION.md` plus original
procedural graphics synthesized deterministically below.

Usage:
  /opt/homebrew/bin/blender --background --python-exit-code 1 --python \
      tools/world-lab/scripts/build_nyc_extra_props.py
"""

from __future__ import annotations

import argparse
import json
import math
import sys
import time
from pathlib import Path
from typing import Callable, Dict, List, Optional, Sequence, Tuple

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector


# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------

REPO_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_CACHE_DIR = Path("/tmp/scanmon_cc0_cache")
DEFAULT_TEXTURES_DIR = REPO_ROOT / "client/godot-app/assets/world/textures"
DEFAULT_PROPS_OUT = REPO_ROOT / "client/godot-app/assets/world/props"
DEFAULT_PREVIEWS_OUT = REPO_ROOT / "tools/world-lab/outputs/asset_previews"


# ---------------------------------------------------------------------------
# Pure Numpy Procedural Texture & Normal Helpers (Top-Down Row Order y=0 Top)
# ---------------------------------------------------------------------------

def load_png_raw(path: Path, target_size: Optional[int] = None) -> np.ndarray:
    img = bpy.data.images.load(str(path), check_existing=False)
    img.colorspace_settings.name = "Non-Color"
    if target_size is not None and (img.size[0] != target_size or img.size[1] != target_size):
        img.scale(target_size, target_size)
    w, h = img.size[0], img.size[1]
    buf = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(buf)
    bpy.data.images.remove(img)
    return buf.reshape((h, w, 4))[::-1].copy()


def save_png_raw(path: Path, arr_topdown: np.ndarray, has_alpha: bool = False) -> None:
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

    img = bpy.data.images.new(f"tmp_extra_{path.stem}", width=w, height=h, alpha=has_alpha)
    img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(flipped.ravel())
    img.filepath_raw = str(path)
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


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


def height_to_normal_gl(height: np.ndarray, strength: float = 3.2) -> np.ndarray:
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
    rgb = np.stack(
        [nx * inv_len * 0.5 + 0.5, ny * inv_len * 0.5 + 0.5, nz * inv_len * 0.5 + 0.5],
        axis=-1,
    )
    return np.clip(rgb, 0.0, 1.0)


def _draw_pixel_text(
    img: np.ndarray,
    text: str,
    x0: int,
    y0: int,
    scale: int,
    color: Tuple[float, float, float],
) -> None:
    glyphs = {
        "S": ["01111", "10000", "01110", "00001", "11110"],
        "U": ["10001", "10001", "10001", "10001", "01110"],
        "B": ["11110", "10001", "11110", "10001", "11110"],
        "W": ["10001", "10001", "10101", "11011", "10001"],
        "A": ["01110", "10001", "11111", "10001", "10001"],
        "Y": ["10001", "01010", "00100", "00100", "00100"],
        "N": ["10001", "11001", "10101", "10011", "10001"],
        "C": ["01111", "10000", "10000", "10000", "01111"],
        "T": ["11111", "00100", "00100", "00100", "00100"],
        "O": ["01110", "10001", "10001", "10001", "01110"],
        "R": ["11110", "10001", "11110", "10100", "10010"],
        "P": ["11110", "10001", "11110", "10000", "10000"],
        "L": ["10000", "10000", "10000", "10000", "11111"],
        "E": ["11111", "10000", "11110", "10000", "11111"],
        "V": ["10001", "10001", "10001", "01010", "00100"],
        "4": ["10001", "10001", "11111", "00001", "00001"],
        "H": ["10001", "10001", "11111", "10001", "10001"],
        " ": ["000", "000", "000", "000", "000"],
    }
    cx = x0
    col = np.array(color, dtype=np.float32)
    h, w = img.shape[:2]
    for ch in text.upper():
        rows = glyphs.get(ch, glyphs[" "])
        for r_i, row in enumerate(rows):
            for c_i, bit in enumerate(row):
                if bit == "1":
                    ya = max(0, y0 + r_i * scale)
                    yb = min(h, ya + scale)
                    xa = max(0, cx + c_i * scale)
                    xb = min(w, xa + scale)
                    img[ya:yb, xa:xb] = col
        cx += (len(rows[0]) + 1) * scale


def _draw_filled_circle(
    img: np.ndarray,
    cx: float,
    cy: float,
    r: float,
    color: Tuple[float, float, float],
) -> None:
    h, w = img.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w]
    mask = ((xx - cx) ** 2 + (yy - cy) ** 2) <= (r * r)
    img[mask] = np.array(color, dtype=np.float32)


def prepare_extra_textures(cache_dir: Path, textures_dir: Path, props_out: Path) -> Dict[str, Path]:
    """Prepare crisp compact PBR maps for the 5 extra NYC street-life props."""
    cache_dir.mkdir(parents=True, exist_ok=True)
    out: Dict[str, Path] = {}

    # 1. Reuse existing CC0 512px granite, marble & cast-iron maps (with clean fallback)
    for key, src_stem in (("granite", "plaza_granite"), ("marble", "limestone_marble")):
        for kind in ("albedo", "normal", "roughness"):
            cached = cache_dir / f"_{key}_{kind}_512.png"
            if not cached.exists():
                src = textures_dir / f"{src_stem}_{kind}.png"
                if src.exists():
                    arr = load_png_raw(src, 256)
                    save_png_raw(cached, arr[..., :3] if kind != "roughness" else arr[..., 0])
            if cached.exists():
                out[f"{key}_{kind}"] = cached

    # Cast-iron maps
    iron_n = cache_dir / "_iron_normal.png"
    iron_r = cache_dir / "_iron_roughness.png"
    if not iron_n.exists():
        fb_n = props_out / "nyc_cast_iron_lamp__iron_normal.png"
        if fb_n.exists():
            iron_n = fb_n
    if not iron_r.exists():
        fb_r = props_out / "nyc_cast_iron_lamp__iron_roughness.png"
        if fb_r.exists():
            iron_r = fb_r
    if iron_n.exists():
        out["iron_normal"] = iron_n
    if iron_r.exists():
        out["iron_roughness"] = iron_r

    # 2. Alamo Cube weathered architectural dark bronze (256x256 compact PBR)
    n1 = make_value_noise_2d(256, 256, 24, seed=401)
    n2 = make_value_noise_2d(256, 256, 64, seed=402)
    grain = n1 * 0.62 + n2 * 0.38
    # Subtle brushed directional patina + warm dark espresso-bronze undertone
    alamo_alb = np.stack(
        [
            0.095 + (grain - 0.5) * 0.045,
            0.092 + (grain - 0.5) * 0.042,
            0.088 + (grain - 0.5) * 0.036,
        ],
        axis=-1,
    )
    # Subtle warm bronze burnished highlights near panel ridges
    yy, xx = np.mgrid[0:256, 0:256]
    edge_dist = np.minimum(np.minimum(xx, 255 - xx), np.minimum(yy, 255 - yy))
    burnish = np.clip(1.0 - edge_dist / 14.0, 0.0, 1.0) * 0.055
    alamo_alb[..., 0] += burnish * 1.15
    alamo_alb[..., 1] += burnish * 0.88
    alamo_alb[..., 2] += burnish * 0.52
    alamo_rgh = np.clip(0.38 + (grain - 0.5) * 0.22 - burnish * 1.4, 0.22, 0.60)
    alamo_nrm = height_to_normal_gl(grain, strength=1.6)

    p_aa = cache_dir / "_extra_alamo_albedo.png"
    p_an = cache_dir / "_extra_alamo_normal.png"
    p_ar = cache_dir / "_extra_alamo_roughness.png"
    save_png_raw(p_aa, alamo_alb)
    save_png_raw(p_an, alamo_nrm)
    save_png_raw(p_ar, alamo_rgh)
    out.update({"alamo_albedo": p_aa, "alamo_normal": p_an, "alamo_roughness": p_ar})

    # 3. Classic NYC MTA Subway Entrance Header Sign (512x128 crisp enamel sign!)
    sign_h, sign_w = 128, 512
    sign_img = np.zeros((sign_h, sign_w, 3), dtype=np.float32)
    sign_img[:, :] = np.array([0.045, 0.050, 0.058], dtype=np.float32)
    # Crisp white top horizontal pinstripe (signature Massimo Vignelli NYC Subway rule!)
    sign_img[16:22, 18:sign_w - 18] = np.array([0.92, 0.92, 0.90], dtype=np.float32)
    # Bold crisp white "SUBWAY" lettering
    _draw_pixel_text(sign_img, "SUBWAY", x0=30, y0=40, scale=8, color=(0.94, 0.94, 0.92))
    # Iconic colored NYC line bullets on right side (6 green, N/R yellow, A/C blue, F orange)
    bullets = [
        (345, 68, 22, (0.08, 0.54, 0.25)),  # Lex Green (6 - Astor Place!)
        (398, 68, 22, (0.86, 0.44, 0.12)),  # 6th Ave Orange (F/M - W 4th!)
        (451, 68, 22, (0.14, 0.40, 0.78)),  # 8th Ave Blue (A/C/E - W 4th!)
    ]
    for bx, by, br, bcol in bullets:
        _draw_filled_circle(sign_img, bx, by, br, bcol)
        _draw_filled_circle(sign_img, bx, by, br * 0.34, (0.95, 0.95, 0.94))
    p_sub_sign = cache_dir / "_extra_subway_sign.png"
    save_png_raw(p_sub_sign, sign_img)
    out["subway_sign"] = p_sub_sign

    # 4. Greenwich Village Striped Canvas Cafe Awning Texture (256x256)
    aw_h, aw_w = 256, 256
    weave = make_value_noise_2d(aw_h, aw_w, 64, seed=409) * 0.5 + make_value_noise_2d(aw_h, aw_w, 128, seed=410) * 0.5
    yy, xx = np.mgrid[0:aw_h, 0:aw_w]
    stripe_idx = ((xx // 32) % 2).astype(np.float32)
    # Warm Village bistro terracotta-burgundy & sunlit cream canvas stripes
    c_terra = np.array([0.58, 0.20, 0.16], dtype=np.float32)
    c_cream = np.array([0.86, 0.81, 0.72], dtype=np.float32)
    aw_alb = (
        c_terra[None, None, :] * (1.0 - stripe_idx[..., None])
        + c_cream[None, None, :] * stripe_idx[..., None]
    )
    # Add fine gold pinstripe along stripe borders + woven canvas thread texture
    border = ((xx % 32) <= 1) | ((xx % 32) >= 30)
    aw_alb[border] = aw_alb[border] * 0.82 + np.array([0.14, 0.10, 0.05], dtype=np.float32)
    aw_alb = np.clip(aw_alb + (weave[..., None] - 0.5) * 0.055, 0.05, 0.94)
    aw_nrm = height_to_normal_gl(weave, strength=1.25)

    p_awa = cache_dir / "_extra_awning_albedo.png"
    p_awn = cache_dir / "_extra_awning_normal.png"
    save_png_raw(p_awa, aw_alb)
    save_png_raw(p_awn, aw_nrm)
    out.update({"awning_albedo": p_awa, "awning_normal": p_awn})

    # 5. Classic NYC Street Name Sign Blade ("BLEECKER ST" / "ASTOR PL")
    st_h, st_w = 64, 256
    st_img = np.zeros((st_h, st_w, 3), dtype=np.float32)
    st_img[:, :] = np.array([0.07, 0.34, 0.18], dtype=np.float32)
    st_img[4:8, 6:st_w - 6] = np.array([0.92, 0.93, 0.90], dtype=np.float32)
    st_img[st_h - 8:st_h - 4, 6:st_w - 6] = np.array([0.92, 0.93, 0.90], dtype=np.float32)
    _draw_pixel_text(st_img, "W 4TH ST", x0=18, y0=18, scale=5, color=(0.95, 0.96, 0.94))
    p_st = cache_dir / "_extra_street_blade.png"
    save_png_raw(p_st, st_img)
    out["street_blade"] = p_st

    # 6. Manhattan Pigeon Feather Atlas (256x256 crisp gradient + wingbars + iridescent neck!)
    # Mapped cleanly by region UV (note Blender UV v=1 is image top y=0, v=0 is image bottom y=255):
    #   U in [0.00..0.34]: Blue-grey slate body & breast (top darker slate, lower lighter pearl)
    #   U in [0.34..0.67]: Wing plumage with smooth dark charcoal NYC pigeon wingbars + dark trailing primaries!
    #   U in [0.67..1.00]: Iridescent emerald-teal & amethyst neck band + dark slate head + black-tipped tail
    pg_h, pg_w = 256, 256
    f_noise = make_value_noise_2d(pg_h, pg_w, 48, seed=420)
    yy, xx = np.mgrid[0:pg_h, 0:pg_w]
    u = xx / float(pg_w - 1)
    v = yy / float(pg_h - 1)  # 0 top (Blender v=1), 1 bottom (Blender v=0)

    pg = np.zeros((pg_h, pg_w, 3), dtype=np.float32)
    # Region 1: Body slate blue-grey (soft lighter breast underside)
    m1 = u < 0.34
    pg[m1, 0] = (0.43 + 0.14 * v)[m1]
    pg[m1, 1] = (0.47 + 0.13 * v)[m1]
    pg[m1, 2] = (0.53 + 0.12 * v)[m1]

    # Region 2: Wing coverts (light dove-grey leading) -> twin charcoal wingbars -> dark primaries trailing!
    m2 = (u >= 0.34) & (u < 0.67)
    pg[m2, 0] = (0.52 - 0.08 * v)[m2]
    pg[m2, 1] = (0.56 - 0.08 * v)[m2]
    pg[m2, 2] = (0.62 - 0.07 * v)[m2]
    # Twin crisp dark wingbars (inner-mid wing) + charcoal trailing flight feathers
    u_wing = (u - 0.34) / 0.33  # 0 shoulder -> 1 wingtip
    bar1 = m2 & (u_wing < 0.72) & (v > 0.44) & (v < 0.53)
    bar2 = m2 & (u_wing < 0.78) & (v > 0.61) & (v < 0.70)
    primaries = m2 & ((v > 0.79) | (u_wing > 0.80))
    pg[bar1 | bar2] = np.array([0.13, 0.14, 0.17], dtype=np.float32)
    pg[primaries] = np.array([0.18, 0.20, 0.24], dtype=np.float32)

    # Region 3: Dark slate head (v<0.25), iridescent emerald-violet neck (0.25..0.68), dark-tipped tail (0.72..1.0)
    m3 = u >= 0.67
    pg[m3] = np.array([0.27, 0.31, 0.36], dtype=np.float32)
    irid_green = m3 & (v > 0.26) & (v < 0.48)
    irid_violet = m3 & (v >= 0.48) & (v < 0.68)
    tail_mid = m3 & (v >= 0.68) & (v < 0.85)
    tail_tip = m3 & (v >= 0.85)
    pg[irid_green] = np.array([0.15, 0.44, 0.35], dtype=np.float32)
    pg[irid_violet] = np.array([0.35, 0.23, 0.43], dtype=np.float32)
    pg[tail_mid] = np.array([0.42, 0.46, 0.52], dtype=np.float32)
    pg[tail_tip] = np.array([0.11, 0.12, 0.15], dtype=np.float32)

    pg = np.clip(pg + (f_noise[..., None] - 0.5) * 0.045, 0.05, 0.92)
    p_pg = cache_dir / "_extra_pigeon_albedo.png"
    save_png_raw(p_pg, pg)
    out["pigeon_albedo"] = p_pg

    return out


# ---------------------------------------------------------------------------
# Blender Scene, Material, BMesh & Export Helpers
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
    normal_strength: float = 0.80,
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

    if albedo_path is not None and albedo_path.exists():
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = _load_packed_image(albedo_path, is_color=True)
        tex.location = (-500, 260)
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])

    if roughness_path is not None and roughness_path.exists():
        rtex = nt.nodes.new("ShaderNodeTexImage")
        rtex.image = _load_packed_image(roughness_path, is_color=False)
        rtex.location = (-500, -20)
        nt.links.new(rtex.outputs["Color"], bsdf.inputs["Roughness"])

    if normal_path is not None and normal_path.exists():
        ntex = nt.nodes.new("ShaderNodeTexImage")
        ntex.image = _load_packed_image(normal_path, is_color=False)
        ntex.location = (-500, -300)
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value = normal_strength
        nmap.location = (-240, -300)
        nt.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    if emission_color is not None and emission_strength > 0.0:
        if albedo_path is not None and emission_color == (-1.0, -1.0, -1.0):
            for n in nt.nodes:
                if n.type == "TEX_IMAGE":
                    nt.links.new(n.outputs["Color"], bsdf.inputs["Emission Color"])
                    break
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
    rot_euler: Optional[Tuple[float, float, float]] = None,
) -> List[bmesh.types.BMVert]:
    cx, cy, cz = center
    sx, sy, sz = size
    rot_m = Euler(rot_euler, "XYZ").to_matrix().to_4x4() if rot_euler else Matrix.Identity(4)
    mat = Matrix.Translation((cx, cy, cz)) @ rot_m @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = ret["verts"]
    vset = set(verts)
    faces = [f for f in bm.faces if all(v in vset for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    if bevel > 0.0:
        edges = list({e for f in faces for e in f.edges})
        res = bmesh.ops.bevel(
            bm, geom=edges, offset=bevel, segments=bevel_segments, affect="EDGES", clamp_overlap=True
        )
        for f in res.get("faces", []):
            f.material_index = mat_idx
    return verts


def bm_add_cyl(
    bm: bmesh.types.BMesh,
    p0: Tuple[float, float, float],
    p1: Tuple[float, float, float],
    r0: float,
    r1: float,
    segments: int = 10,
    mat_idx: int = 0,
    smooth: bool = True,
    cap_ends: bool = True,
) -> List[bmesh.types.BMVert]:
    v0 = Vector(p0)
    v1 = Vector(p1)
    axis = v1 - v0
    length = axis.length
    if length < 1e-5:
        return []
    axis_n = axis / length
    ref = Vector((1.0, 0.0, 0.0)) if abs(axis_n.x) < 0.85 else Vector((0.0, 1.0, 0.0))
    t1 = axis_n.cross(ref).normalized()
    t2 = axis_n.cross(t1).normalized()

    ring0 = []
    ring1 = []
    for i in range(segments):
        a = (i / float(segments)) * math.tau
        d = t1 * math.cos(a) + t2 * math.sin(a)
        ring0.append(bm.verts.new(v0 + d * r0))
        ring1.append(bm.verts.new(v1 + d * r1))

    for i in range(segments):
        j = (i + 1) % segments
        try:
            f = bm.faces.new((ring0[i], ring0[j], ring1[j], ring1[i]))
            f.material_index = mat_idx
            f.smooth = smooth
        except ValueError:
            pass

    if cap_ends:
        try:
            fb = bm.faces.new(list(reversed(ring0)))
            fb.material_index = mat_idx
            fb.smooth = False
        except ValueError:
            pass
        try:
            ft = bm.faces.new(ring1)
            ft.material_index = mat_idx
            ft.smooth = False
        except ValueError:
            pass
    return ring0 + ring1


def bm_add_uv_sphere(
    bm: bmesh.types.BMesh,
    center: Tuple[float, float, float],
    radius: float,
    u_segs: int = 10,
    v_rings: int = 6,
    mat_idx: int = 0,
    scale_xyz: Tuple[float, float, float] = (1.0, 1.0, 1.0),
    top_mat_idx: Optional[int] = None,
    split_z_local: float = 0.0,
) -> List[bmesh.types.BMVert]:
    mat = Matrix.Translation(center) @ Matrix.Diagonal((scale_xyz[0], scale_xyz[1], scale_xyz[2], 1.0))
    ret = bmesh.ops.create_uvsphere(bm, u_segments=u_segs, v_segments=v_rings, radius=radius, matrix=mat)
    verts = ret["verts"]
    vset = set(verts)
    cz = center[2]
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.smooth = True
            if top_mat_idx is not None:
                fc = f.calc_center_median()
                f.material_index = top_mat_idx if (fc.z - cz) >= split_z_local else mat_idx
            else:
                f.material_index = mat_idx
    return verts


def bm_add_uv_quad(
    bm: bmesh.types.BMesh,
    pts: Sequence[Tuple[float, float, float]],
    uvs: Sequence[Tuple[float, float]],
    mat_idx: int = 0,
) -> Optional[bmesh.types.BMFace]:
    uv_layer = bm.loops.layers.uv.verify()
    vs = [bm.verts.new(p) for p in pts]
    try:
        f = bm.faces.new(vs)
        f.material_index = mat_idx
        f.smooth = False
        for loop, uv in zip(f.loops, uvs):
            loop[uv_layer].uv = uv
        return f
    except ValueError:
        return None


def apply_box_uv(bm: bmesh.types.BMesh, meters_per_tile: float = 1.6, skip_existing: bool = True) -> None:
    uv_layer = bm.loops.layers.uv.verify()
    inv = 1.0 / max(meters_per_tile, 0.05)
    for f in bm.faces:
        if skip_existing and any(loop[uv_layer].uv.length_squared > 1e-6 for loop in f.loops):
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


def finalize_object(
    name: str,
    bm: bmesh.types.BMesh,
    materials: Sequence[bpy.types.Material],
    uv_tile_m: float = 1.6,
    seat_on_z0: bool = True,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if uv_tile_m > 0.0:
        apply_box_uv(bm, meters_per_tile=uv_tile_m, skip_existing=True)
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


def export_glb(objs: Sequence[bpy.types.Object], out_path: Path) -> Dict:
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
        export_vertex_color="NONE",
        export_skins=False,
        export_animations=False,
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
    print(
        f"  [glb] {out_path.name:28s} tris={tris:4d} dims(W,H,D)={info['dims_m_xyz_gltf']} "
        f"minY={info['min_y_gltf']} ({size_kb:.1f} KB)"
    )
    return info


# ---------------------------------------------------------------------------
# PROP 1: Iconic Astor Place Alamo Cube (~500 tris)
# ---------------------------------------------------------------------------

def build_nyc_alamo_cube(tex: Dict[str, Path]) -> bpy.types.Object:
    """Iconic Tony Rosenthal Astor Place black weathered-bronze tilted Alamo Cube on corner pedestal."""
    mat_bronze = make_pbr_mat(
        "AlamoWeatheredBronze",
        base_color=(0.10, 0.095, 0.09),
        metallic=0.86,
        roughness=0.38,
        albedo_path=tex.get("alamo_albedo"),
        normal_path=tex.get("alamo_normal"),
        roughness_path=tex.get("alamo_roughness"),
        normal_strength=0.65,
    )
    mat_bronze_recess = make_pbr_mat(
        "AlamoBronzeRecess",
        base_color=(0.055, 0.055, 0.058),
        metallic=0.78,
        roughness=0.52,
        normal_path=tex.get("alamo_normal"),
        normal_strength=0.45,
    )
    mat_granite = make_pbr_mat(
        "AlamoGranitePlinth",
        base_color=(0.56, 0.54, 0.50),
        metallic=0.02,
        roughness=0.84,
        albedo_path=tex.get("granite_albedo"),
        normal_path=tex.get("granite_normal"),
        roughness_path=tex.get("granite_roughness"),
        normal_strength=0.75,
    )
    mat_brass_plaque = make_pbr_mat(
        "AlamoBrassTrim",
        base_color=(0.58, 0.45, 0.24),
        metallic=0.88,
        roughness=0.32,
    )

    bm = bmesh.new()

    # 1. Grounded stepped octagonal granite plaza pedestal (y=0..0.44m)
    bm_add_cyl(bm, (0, 0, 0.0), (0, 0, 0.24), 1.32, 1.24, segments=8, mat_idx=2, smooth=False)
    bm_add_cyl(bm, (0, 0, 0.24), (0, 0, 0.42), 1.06, 0.98, segments=8, mat_idx=2, smooth=False)
    # Bronze swivel turntable collar & central structural pivot stem
    bm_add_cyl(bm, (0, 0, 0.42), (0, 0, 0.54), 0.56, 0.50, segments=12, mat_idx=0, smooth=True)
    bm_add_cyl(bm, (0, 0, 0.54), (0, 0, 1.08), 0.30, 0.26, segments=10, mat_idx=0, smooth=True)
    # Commemorative brass plaque on front granite step
    bm_add_box(bm, (0.0, -1.04, 0.32), (0.48, 0.05, 0.16), mat_idx=3)

    # 2. Tilted 2.48 m architectural bronze Alamo Cube balanced on its bottom corner!
    # Exact body-diagonal vertical rotation:
    # Step 1: rotate 45 deg around Z -> corner (1,1,1) moves to (0, sqrt(2), 1)
    # Step 2: rotate atan(sqrt(2)) around X (~54.7356 deg) -> body diagonal aligns along +Z!
    side = 2.46
    half_diag = side * math.sqrt(3.0) * 0.5  # ~2.13 m
    cube_center = Vector((0.0, 0.0, 0.72 + half_diag))  # bottom vertex nests securely inside pivot collar!

    rot_z = Matrix.Rotation(math.radians(45.0), 4, "Z")
    rot_x = Matrix.Rotation(math.atan(math.sqrt(2.0)), 4, "X")
    # Extra yaw so relief faces present dramatically to street view
    rot_yaw = Matrix.Rotation(math.radians(18.0), 4, "Z")
    cube_xform = Matrix.Translation(cube_center) @ rot_yaw @ rot_x @ rot_z

    # Build the cube & its signature architectural bronze relief bands in a local sub-bmesh,
    # then transform into the tilted corner orientation!
    sub = bmesh.new()
    # Core slightly beveled solid bronze cube
    bm_add_box(sub, (0, 0, 0), (side, side, side), mat_idx=0, bevel=0.055, bevel_segments=1)

    # Signature Tony Rosenthal Alamo Cube sculptural face reliefs (6 faces):
    # Each face gets bold asymmetrical modernist geometric bronze ribs + recessed dark shadow plates!
    hs = side * 0.5
    face_configs = [
        # (normal_axis, sign, rib_pattern_variant)
        ("X",  1, 0),
        ("X", -1, 1),
        ("Y",  1, 1),
        ("Y", -1, 0),
        ("Z",  1, 0),
        ("Z", -1, 1),
    ]
    for axis, sgn, variant in face_configs:
        # Build local relief pieces on +Z face then rotate into place
        if axis == "Z" and sgn == 1:
            fmat = Matrix.Identity(4)
        elif axis == "Z" and sgn == -1:
            fmat = Matrix.Rotation(math.pi, 4, "X")
        elif axis == "X" and sgn == 1:
            fmat = Matrix.Rotation(math.pi * 0.5, 4, "Y")
        elif axis == "X" and sgn == -1:
            fmat = Matrix.Rotation(-math.pi * 0.5, 4, "Y")
        elif axis == "Y" and sgn == 1:
            fmat = Matrix.Rotation(-math.pi * 0.5, 4, "X")
        else:
            fmat = Matrix.Rotation(math.pi * 0.5, 4, "X")

        # Recessed dark inner shadow frame
        r_verts = bm_add_box(sub, (0.0, 0.0, hs + 0.008), (side * 0.78, side * 0.78, 0.024), mat_idx=1)
        bmesh.ops.transform(sub, matrix=fmat, verts=r_verts)

        # Bold architectural modernist bronze relief ribs (exact Alamo Cube aesthetic!)
        if variant == 0:
            ribs = [
                ((-0.34, 0.14, hs + 0.036), (0.86, 0.22, 0.065)),
                ((0.36, -0.26, hs + 0.036), (0.24, 1.18, 0.065)),
                ((-0.18, -0.46, hs + 0.036), (0.98, 0.20, 0.065)),
            ]
        else:
            ribs = [
                ((0.26, 0.34, hs + 0.036), (1.02, 0.22, 0.065)),
                ((-0.42, -0.10, hs + 0.036), (0.24, 1.16, 0.065)),
                ((0.10, -0.34, hs + 0.036), (0.72, 0.22, 0.065)),
            ]
        for rpos, rsz in ribs:
            v_rib = bm_add_box(sub, rpos, rsz, mat_idx=0)
            bmesh.ops.transform(sub, matrix=fmat, verts=v_rib)

    bmesh.ops.transform(sub, matrix=cube_xform, verts=sub.verts)

    # Copy transformed sub-bmesh into main bm
    tmp_mesh = bpy.data.meshes.new("_tmp_alamo_sub")
    sub.to_mesh(tmp_mesh)
    sub.free()
    bm.from_mesh(tmp_mesh)
    bpy.data.meshes.remove(tmp_mesh)

    return finalize_object(
        "NYCAlamoCube",
        bm,
        [mat_bronze, mat_bronze_recess, mat_granite, mat_brass_plaque],
        uv_tile_m=1.8,
        seat_on_z0=True,
    )


# ---------------------------------------------------------------------------
# PROP 2: Classic NYC Cast-Iron Subway Entrance (~900 tris)
# ---------------------------------------------------------------------------

def build_nyc_subway_entrance(tex: Dict[str, Path]) -> bpy.types.Object:
    """Classic dark-green cast-iron Manhattan subway stair railing, glowing entrance globes & MTA sign."""
    mat_green_iron = make_pbr_mat(
        "SubwayGreenCastIron",
        base_color=(0.11, 0.26, 0.17),
        metallic=0.68,
        roughness=0.40,
        normal_path=tex.get("iron_normal"),
        roughness_path=tex.get("iron_roughness"),
        normal_strength=0.45,
    )
    mat_granite = make_pbr_mat(
        "SubwayGraniteCurb",
        base_color=(0.55, 0.53, 0.49),
        metallic=0.02,
        roughness=0.84,
        albedo_path=tex.get("granite_albedo"),
        normal_path=tex.get("granite_normal"),
        roughness_path=tex.get("granite_roughness"),
        normal_strength=0.70,
    )
    mat_stair_dark = make_pbr_mat(
        "SubwayStairwellDark",
        base_color=(0.16, 0.17, 0.18),
        metallic=0.05,
        roughness=0.90,
    )
    mat_globe_white = make_pbr_mat(
        "SubwayGlobeGlow",
        base_color=(0.98, 0.96, 0.88),
        metallic=0.0,
        roughness=0.18,
        emission_color=(1.0, 0.93, 0.76),
        emission_strength=1.45,
    )
    mat_globe_green = make_pbr_mat(
        "SubwayGlobeGreenCrown",
        base_color=(0.10, 0.56, 0.28),
        metallic=0.05,
        roughness=0.20,
        emission_color=(0.16, 0.78, 0.38),
        emission_strength=1.15,
    )
    mat_sign = make_pbr_mat(
        "SubwayHeaderSign",
        base_color=(1.0, 1.0, 1.0),
        metallic=0.12,
        roughness=0.28,
        albedo_path=tex.get("subway_sign"),
        emission_color=(-1.0, -1.0, -1.0),
        emission_strength=0.45,
        double_sided=True,
    )

    bm = bmesh.new()

    # Footprint: W = 2.04 m (X in [-1.02, +1.02]), D = 3.20 m (Y in [-1.60, +1.60])
    # Front open stair mouth at -Y (-1.60); closed back rail at +Y (+1.60)
    hw = 0.96
    hd = 1.56
    curb_h = 0.22
    rail_h = 1.12

    # 1. U-shaped granite perimeter curb wall around stairwell opening
    bm_add_box(bm, (-hw, 0.0, curb_h * 0.5), (0.20, hd * 2.0 + 0.16, curb_h), mat_idx=1)
    bm_add_box(bm, (hw, 0.0, curb_h * 0.5), (0.20, hd * 2.0 + 0.16, curb_h), mat_idx=1)
    bm_add_box(bm, (0.0, hd, curb_h * 0.5), (hw * 2.0 - 0.16, 0.22, curb_h), mat_idx=1)

    # Dark recessed stairwell slab + 4 descending tread bands (visual depth!)
    bm_add_box(bm, (0.0, 0.06, 0.03), (hw * 1.80, hd * 1.88, 0.06), mat_idx=2)
    for s_i in range(4):
        sy = -1.15 + s_i * 0.62
        sh = max(0.05, 0.15 - s_i * 0.028)
        bm_add_box(bm, (0.0, sy, sh * 0.5 + 0.03), (hw * 1.66, 0.34, sh), mat_idx=1 if s_i % 2 == 0 else 2)

    # 2. Classic NYC Green Cast-Iron Perimeter Railing (top rail, mid rail, kick panel, vertical pickets)
    # Left & Right side rails
    for sx in (-hw, hw):
        # Lower solid green cast-iron kick plate
        bm_add_box(bm, (sx, 0.04, curb_h + 0.14), (0.065, hd * 1.94, 0.24), mat_idx=0)
        # Top handrail & mid rail
        bm_add_box(bm, (sx, 0.04, rail_h), (0.08, hd * 1.96, 0.065), mat_idx=0)
        bm_add_box(bm, (sx, 0.04, rail_h - 0.14), (0.055, hd * 1.94, 0.045), mat_idx=0)
        # Mid vertical newel post + 7 crisp balusters per side
        bm_add_box(bm, (sx, 0.0, curb_h + 0.48), (0.095, 0.095, 0.96), mat_idx=0)
        for bi in range(6):
            by = -1.20 + bi * 0.48
            if abs(by) < 0.12:
                continue
            bm_add_box(bm, (sx, by, curb_h + 0.52), (0.035, 0.035, 0.68), mat_idx=0)

    # Back closed railing (+Y = hd)
    bm_add_box(bm, (0.0, hd, curb_h + 0.14), (hw * 2.0, 0.065, 0.24), mat_idx=0)
    bm_add_box(bm, (0.0, hd, rail_h), (hw * 2.06, 0.08, 0.065), mat_idx=0)
    bm_add_box(bm, (0.0, hd, rail_h - 0.14), (hw * 1.98, 0.055, 0.045), mat_idx=0)
    for bx in (-hw, hw):
        bm_add_box(bm, (bx, hd, curb_h + 0.52), (0.11, 0.11, 1.04), mat_idx=0)
        bm_add_uv_sphere(bm, (bx, hd, rail_h + 0.14), 0.07, u_segs=6, v_rings=4, mat_idx=0)
    for bi in range(4):
        bx = -0.60 + bi * 0.40
        bm_add_box(bm, (bx, hd, curb_h + 0.52), (0.035, 0.035, 0.68), mat_idx=0)

    # 3. Twin Iconic Front Subway Globe Lamp Posts (-Y = -hd)
    post_top_z = 2.84
    for sx in (-hw, hw):
        # Fluted cast-iron base plinth + tapered vertical column
        bm_add_cyl(bm, (sx, -hd, curb_h), (sx, -hd, 0.85), 0.11, 0.085, segments=8, mat_idx=0, smooth=False)
        bm_add_cyl(bm, (sx, -hd, 0.85), (sx, -hd, post_top_z - 0.16), 0.07, 0.055, segments=8, mat_idx=0, smooth=True)
        # Decorative collar cup holding the iconic subway globe
        bm_add_cyl(bm, (sx, -hd, post_top_z - 0.18), (sx, -hd, post_top_z - 0.05), 0.065, 0.125, segments=8, mat_idx=0, smooth=True)
        # Classic NYC Half-Green / Half-White Illuminated Glass Globe!
        bm_add_uv_sphere(
            bm,
            (sx, -hd, post_top_z + 0.12),
            radius=0.19,
            u_segs=10,
            v_rings=6,
            mat_idx=3,          # glowing warm-white lower half
            top_mat_idx=4,      # iconic glowing emerald-green upper crown
            split_z_local=0.01,
        )
        # Tiny bronze finial on top of globe
        bm_add_cyl(bm, (sx, -hd, post_top_z + 0.30), (sx, -hd, post_top_z + 0.37), 0.03, 0.008, segments=6, mat_idx=0)

    # 4. Iconic Horizontal Black/White MTA Header Sign Beam spanning between front lamp posts!
    sign_z = 2.38
    sign_w = hw * 2.0 - 0.06
    sign_h = 0.44
    sign_d = 0.10
    # Dark steel housing backing box
    bm_add_box(bm, (0.0, -hd, sign_z), (sign_w + 0.06, sign_d, sign_h + 0.06), mat_idx=0)
    # Front (-Y) and Back (+Y) crisp UV-mapped SUBWAY enamel faceplates!
    hz = sign_h * 0.5
    hx = sign_w * 0.5
    y_front = -hd - sign_d * 0.5 - 0.010
    y_back = -hd + sign_d * 0.5 + 0.010
    bm_add_uv_quad(
        bm,
        [(-hx, y_front, sign_z - hz), (hx, y_front, sign_z - hz), (hx, y_front, sign_z + hz), (-hx, y_front, sign_z + hz)],
        [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)],
        mat_idx=5,
    )
    bm_add_uv_quad(
        bm,
        [(hx, y_back, sign_z - hz), (-hx, y_back, sign_z - hz), (-hx, y_back, sign_z + hz), (hx, y_back, sign_z + hz)],
        [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)],
        mat_idx=5,
    )

    return finalize_object(
        "NYCSubwayEntrance",
        bm,
        [mat_green_iron, mat_granite, mat_stair_dark, mat_globe_white, mat_globe_green, mat_sign],
        uv_tile_m=1.4,
        seat_on_z0=True,
    )


# ---------------------------------------------------------------------------
# PROP 3: Greenwich Village Cafe Awning & Bistro Table Set (~800 tris)
# ---------------------------------------------------------------------------

def build_nyc_cafe_awning_set(tex: Dict[str, Path]) -> bpy.types.Object:
    """Greenwich Village striped canvas cafe awning + 2 round marble/wrought-iron bistro tables & 4 chairs."""
    mat_awning = make_pbr_mat(
        "VillageCafeAwningCanvas",
        base_color=(0.74, 0.34, 0.26),
        metallic=0.0,
        roughness=0.88,
        albedo_path=tex.get("awning_albedo"),
        normal_path=tex.get("awning_normal"),
        normal_strength=0.55,
        double_sided=True,
    )
    mat_iron = make_pbr_mat(
        "BistroWroughtIron",
        base_color=(0.11, 0.12, 0.13),
        metallic=0.78,
        roughness=0.38,
        normal_path=tex.get("iron_normal"),
        normal_strength=0.40,
    )
    mat_marble = make_pbr_mat(
        "BistroMarbleTop",
        base_color=(0.88, 0.85, 0.80),
        metallic=0.02,
        roughness=0.26,
        albedo_path=tex.get("marble_albedo"),
        normal_path=tex.get("marble_normal"),
        normal_strength=0.35,
    )
    mat_brass = make_pbr_mat(
        "BistroBrassRim",
        base_color=(0.74, 0.58, 0.30),
        metallic=0.88,
        roughness=0.28,
    )
    mat_cane = make_pbr_mat(
        "BistroSeatCane",
        base_color=(0.66, 0.50, 0.31),
        metallic=0.0,
        roughness=0.72,
    )

    bm = bmesh.new()

    # 1. Freestanding Village Cafe Awning Frame (stands cleanly along building sidewalks!)
    # Rear posts at Y = +0.72, canopy projects forward to Y = -0.78 (depth 1.50m), width 3.40m
    aw_hw = 1.70
    y_back = 0.72
    y_front = -0.76
    z_top = 2.88
    z_front = 2.18

    # Two slender rear cast-iron columns + cross-beam + diagonal brackets supporting the awning
    for px in (-aw_hw + 0.08, aw_hw - 0.08):
        bm_add_cyl(bm, (px, y_back, 0.0), (px, y_back, z_top), 0.055, 0.045, segments=6, mat_idx=1)
        bm_add_cyl(bm, (px, y_back, 0.0), (px, y_back, 0.10), 0.11, 0.09, segments=6, mat_idx=1)
        # Forward sloping canopy side arm
        bm_add_cyl(bm, (px, y_back, z_top - 0.05), (px, y_front, z_front), 0.032, 0.028, segments=6, mat_idx=1)
        # Diagonal wrought-iron brace underneath
        bm_add_cyl(bm, (px, y_back, z_front - 0.38), (px, y_front + 0.42, z_front + 0.18), 0.024, 0.024, segments=6, mat_idx=1)
    # Rear top header bar + front awning roller bar
    bm_add_cyl(bm, (-aw_hw, y_back, z_top - 0.04), (aw_hw, y_back, z_top - 0.04), 0.035, 0.035, segments=6, mat_idx=1)
    bm_add_cyl(bm, (-aw_hw, y_front, z_front), (aw_hw, y_front, z_front), 0.030, 0.030, segments=6, mat_idx=1)

    # Sloped Striped Canvas Canopy + Triangular Side Cheeks + Scalloped Front Valance!
    # Main sloped awning sheet (explicit clean UVs across width so stripes run straight front-to-back!)
    bm_add_uv_quad(
        bm,
        [(-aw_hw, y_front, z_front), (aw_hw, y_front, z_front), (aw_hw, y_back, z_top), (-aw_hw, y_back, z_top)],
        [(0.0, 0.0), (2.0, 0.0), (2.0, 1.0), (0.0, 1.0)],
        mat_idx=0,
    )
    # Hanging front valance flap (scalloped feel via 8 segmented wave tabs along the bottom!)
    val_h = 0.24
    segs = 8
    for i in range(segs):
        u0 = (i / float(segs)) * 2.0
        u1 = ((i + 1) / float(segs)) * 2.0
        x0 = -aw_hw + (i / float(segs)) * (2.0 * aw_hw)
        x1 = -aw_hw + ((i + 1) / float(segs)) * (2.0 * aw_hw)
        xm = 0.5 * (x0 + x1)
        # Scalloped 4-vert trapezoid tab
        bm_add_uv_quad(
            bm,
            [(x0 + 0.03, y_front, z_front - val_h), (x1 - 0.03, y_front, z_front - val_h), (x1, y_front, z_front), (x0, y_front, z_front)],
            [(u0, 0.0), (u1, 0.0), (u1, 0.22), (u0, 0.22)],
            mat_idx=0,
        )
        _ = xm

    # Left & right triangular awning side cheeks
    uv_layer = bm.loops.layers.uv.verify()
    for sx, flip in ((-aw_hw, False), (aw_hw, True)):
        p_a = bm.verts.new((sx, y_back, z_top))
        p_b = bm.verts.new((sx, y_front, z_front))
        p_c = bm.verts.new((sx, y_back, z_front))
        try:
            f = bm.faces.new((p_a, p_b, p_c) if not flip else (p_a, p_c, p_b))
            f.material_index = 0
            for loop, uv in zip(f.loops, [(0.0, 1.0), (0.5, 0.0), (0.0, 0.0)]):
                loop[uv_layer].uv = uv
        except ValueError:
            pass

    # 2. Two Round Parisian/Village Marble-Top Bistro Tables + Espresso Cups!
    for tx in (-0.84, 0.84):
        ty = -0.05
        # Tripod wrought-iron pedestal base (3 flared feet)
        for fi in range(3):
            ang = math.radians(fi * 120.0 + 30.0)
            fx = tx + math.cos(ang) * 0.26
            fy = ty + math.sin(ang) * 0.26
            bm_add_cyl(bm, (tx, ty, 0.14), (fx, fy, 0.02), 0.028, 0.022, segments=5, mat_idx=1)
        # Central cast-iron column
        bm_add_cyl(bm, (tx, ty, 0.08), (tx, ty, 0.72), 0.042, 0.032, segments=6, mat_idx=1)
        # Brass banding rim + round marble tabletop
        bm_add_cyl(bm, (tx, ty, 0.71), (tx, ty, 0.755), 0.37, 0.37, segments=10, mat_idx=3, smooth=True)
        bm_add_cyl(bm, (tx, ty, 0.72), (tx, ty, 0.765), 0.355, 0.355, segments=10, mat_idx=2, smooth=False)
        # Tiny ceramic coffee cup accent on each table!
        bm_add_cyl(bm, (tx + 0.11, ty - 0.07, 0.765), (tx + 0.11, ty - 0.07, 0.84), 0.036, 0.042, segments=5, mat_idx=2)

        # Two Village Sidewalk Bistro Chairs flanking each table (slight organic angle!)
        for side_s, yaw_deg in ((-1.0, 12.0), (1.0, -168.0)):
            cx = tx + side_s * 0.56
            cy = ty - 0.04 * side_s
            yaw = math.radians(yaw_deg)
            c_cos = math.cos(yaw)
            c_sin = math.sin(yaw)

            def _rot_pt(lx: float, ly: float, lz: float) -> Tuple[float, float, float]:
                return (cx + lx * c_cos - ly * c_sin, cy + lx * c_sin + ly * c_cos, lz)

            # Seat disk (woven rattan/cane look)
            bm_add_cyl(bm, (cx, cy, 0.43), (cx, cy, 0.465), 0.20, 0.20, segments=6, mat_idx=4, smooth=False)
            # 4 slender wrought-iron legs
            for lx, ly in ((-0.14, -0.14), (0.14, -0.14), (0.14, 0.14), (-0.14, 0.14)):
                bm_add_cyl(bm, _rot_pt(lx * 1.15, ly * 1.15, 0.0), _rot_pt(lx, ly, 0.44), 0.014, 0.015, segments=3, mat_idx=1)
            # Curved-feel twin rear uprights + horizontal cane backrest slat
            bm_add_cyl(bm, _rot_pt(-0.14, -0.14, 0.44), _rot_pt(-0.18, -0.14, 0.86), 0.014, 0.013, segments=3, mat_idx=1)
            bm_add_cyl(bm, _rot_pt(-0.14, 0.14, 0.44), _rot_pt(-0.18, 0.14, 0.86), 0.014, 0.013, segments=3, mat_idx=1)
            bm_add_cyl(bm, _rot_pt(-0.18, -0.14, 0.85), _rot_pt(-0.18, 0.14, 0.85), 0.015, 0.015, segments=3, mat_idx=1)
            bm_add_box(bm, _rot_pt(-0.17, 0.0, 0.72), (0.032, 0.27, 0.14), mat_idx=4, rot_euler=(0.0, 0.0, yaw))

    return finalize_object(
        "NYCCafeAwningSet",
        bm,
        [mat_awning, mat_iron, mat_marble, mat_brass, mat_cane],
        uv_tile_m=1.2,
        seat_on_z0=True,
    )


# ---------------------------------------------------------------------------
# PROP 4: Iconic Yellow NYC Street Corner Traffic Signal (~600 tris)
# ---------------------------------------------------------------------------

def build_nyc_traffic_signal(tex: Dict[str, Path]) -> bpy.types.Object:
    """Iconic yellow NYC steel street-corner mast arm with glowing R/A/G signals & crosswalk box."""
    mat_steel = make_pbr_mat(
        "NYCPoleSteel",
        base_color=(0.17, 0.19, 0.21),
        metallic=0.78,
        roughness=0.40,
        normal_path=tex.get("iron_normal"),
        roughness_path=tex.get("iron_roughness"),
        normal_strength=0.45,
    )
    mat_nyc_yellow = make_pbr_mat(
        "NYCTrafficYellow",
        base_color=(0.86, 0.62, 0.09),
        metallic=0.22,
        roughness=0.34,
    )
    mat_visor_dark = make_pbr_mat(
        "TrafficSignalHousingDark",
        base_color=(0.07, 0.08, 0.09),
        metallic=0.35,
        roughness=0.55,
    )
    mat_red = make_pbr_mat(
        "SignalRedGlow",
        base_color=(0.95, 0.05, 0.04),
        roughness=0.16,
        emission_color=(1.0, 0.06, 0.03),
        emission_strength=1.4,
    )
    mat_amber = make_pbr_mat(
        "SignalAmberGlow",
        base_color=(0.98, 0.56, 0.02),
        roughness=0.16,
        emission_color=(1.0, 0.52, 0.02),
        emission_strength=0.95,
    )
    mat_green = make_pbr_mat(
        "SignalGreenGlow",
        base_color=(0.02, 0.86, 0.30),
        roughness=0.16,
        emission_color=(0.04, 0.94, 0.34),
        emission_strength=1.8,
    )
    mat_walk = make_pbr_mat(
        "SignalWalkGlow",
        base_color=(0.96, 0.92, 0.84),
        roughness=0.20,
        emission_color=(1.0, 0.94, 0.82),
        emission_strength=1.5,
    )
    mat_blade = make_pbr_mat(
        "NYCStreetBladeSign",
        base_color=(1.0, 1.0, 1.0),
        metallic=0.15,
        roughness=0.32,
        albedo_path=tex.get("street_blade"),
        double_sided=True,
    )

    bm = bmesh.new()

    # 1. Classic Manhattan octagonal cast-iron pole base + tapered steel mast (y=0..5.45m)
    bm_add_cyl(bm, (0, 0, 0.0), (0, 0, 0.18), 0.28, 0.25, segments=8, mat_idx=0, smooth=False)
    bm_add_cyl(bm, (0, 0, 0.18), (0, 0, 0.95), 0.20, 0.15, segments=8, mat_idx=0, smooth=False)
    bm_add_cyl(bm, (0, 0, 0.95), (0, 0, 5.35), 0.12, 0.085, segments=10, mat_idx=0, smooth=True)
    # Top finial cap
    bm_add_uv_sphere(bm, (0, 0, 5.42), 0.10, u_segs=8, v_rings=5, mat_idx=0)

    # 2. Horizontal cantilevered NYC mast arm extending along +X (2.15m reach at z = 4.95m)
    arm_z = 4.95
    arm_len = 2.15
    bm_add_cyl(bm, (0.0, 0.0, arm_z), (arm_len, 0.0, arm_z + 0.12), 0.072, 0.052, segments=8, mat_idx=0)
    # Decorative curved-feel diagonal gusset strut bracing arm
    bm_add_cyl(bm, (0.0, 0.0, arm_z - 0.62), (0.85, 0.0, arm_z + 0.04), 0.036, 0.032, segments=6, mat_idx=0)
    # Classic NYC green street-name sign blade mounted on mast arm!
    bm_add_box(bm, (0.86, 0.0, arm_z + 0.24), (0.88, 0.04, 0.22), mat_idx=0)
    bm_add_uv_quad(
        bm,
        [(0.43, -0.026, arm_z + 0.14), (1.29, -0.026, arm_z + 0.14), (1.29, -0.026, arm_z + 0.34), (0.43, -0.026, arm_z + 0.34)],
        [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)],
        mat_idx=7,
    )
    bm_add_uv_quad(
        bm,
        [(1.29, 0.026, arm_z + 0.14), (0.43, 0.026, arm_z + 0.14), (0.43, 0.026, arm_z + 0.34), (1.29, 0.026, arm_z + 0.34)],
        [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)],
        mat_idx=7,
    )

    # 3. Iconic Yellow NYC 3-Aspect Hanging Signal Housing at end of mast arm!
    sig_x = arm_len - 0.18
    sig_z = arm_z - 0.52
    # Hanging mounting bracket
    bm_add_cyl(bm, (sig_x, 0.0, arm_z + 0.10), (sig_x, 0.0, sig_z + 0.48), 0.032, 0.032, segments=6, mat_idx=0)
    # Yellow cast-aluminum housing body (beveled crisp box)
    bm_add_box(bm, (sig_x, 0.0, sig_z), (0.34, 0.30, 0.94), mat_idx=1, bevel=0.025, bevel_segments=1)
    # Dark front lens face plate
    bm_add_box(bm, (sig_x, -0.152, sig_z), (0.28, 0.02, 0.86), mat_idx=2)

    # Red (top), Amber (mid), Green (bottom) glowing lenses + sculpted sun hoods!
    lens_specs = [
        (sig_z + 0.27, 3),  # Red
        (sig_z + 0.00, 4),  # Amber
        (sig_z - 0.27, 5),  # Green
    ]
    for lz, l_mat in lens_specs:
        # Glowing circular lens protruding forward (-Y)
        bm_add_cyl(bm, (sig_x, -0.155, lz), (sig_x, -0.185, lz), 0.095, 0.088, segments=10, mat_idx=l_mat, smooth=True)
        # Yellow top sun-visor hood overhanging the lens
        bm_add_box(bm, (sig_x, -0.23, lz + 0.095), (0.22, 0.15, 0.024), mat_idx=1)
        bm_add_box(bm, (sig_x - 0.10, -0.21, lz + 0.045), (0.022, 0.12, 0.10), mat_idx=1)
        bm_add_box(bm, (sig_x + 0.10, -0.21, lz + 0.045), (0.022, 0.12, 0.10), mat_idx=1)

    # 4. Iconic NYC Pedestrian Crosswalk Signal Box mounted on vertical pole (z = 2.68m)
    cw_z = 2.68
    bm_add_cyl(bm, (0.0, 0.0, cw_z), (0.24, 0.0, cw_z), 0.032, 0.032, segments=6, mat_idx=0)
    bm_add_box(bm, (0.32, 0.0, cw_z), (0.26, 0.24, 0.36), mat_idx=1, bevel=0.016, bevel_segments=1)
    bm_add_box(bm, (0.32, -0.125, cw_z), (0.21, 0.02, 0.30), mat_idx=2)
    # Glowing pedestrian WALK / countdown face
    bm_add_box(bm, (0.32, -0.138, cw_z - 0.01), (0.14, 0.012, 0.18), mat_idx=6)
    # Sun hood over crosswalk screen
    bm_add_box(bm, (0.32, -0.19, cw_z + 0.14), (0.22, 0.13, 0.02), mat_idx=2)

    return finalize_object(
        "NYCTrafficSignal",
        bm,
        [mat_steel, mat_nyc_yellow, mat_visor_dark, mat_red, mat_amber, mat_green, mat_walk, mat_blade],
        uv_tile_m=1.4,
        seat_on_z0=True,
    )


# ---------------------------------------------------------------------------
# PROP 5: Stylized Gliding Manhattan Pigeon (~260 tris)
# ---------------------------------------------------------------------------

def build_nyc_pigeon(tex: Dict[str, Path]) -> bpy.types.Object:
    """Stylized low-poly Manhattan pigeon gliding gracefully (nose along -Y Blender -> +Z glTF!)."""
    mat_plumage = make_pbr_mat(
        "ManhattanPigeonPlumage",
        base_color=(0.56, 0.60, 0.66),
        metallic=0.05,
        roughness=0.68,
        albedo_path=tex.get("pigeon_albedo"),
        double_sided=True,
    )
    mat_beak = make_pbr_mat(
        "PigeonBeakAndFeet",
        base_color=(0.24, 0.21, 0.22),
        roughness=0.45,
    )
    mat_eye = make_pbr_mat(
        "PigeonAmberEye",
        base_color=(0.86, 0.46, 0.10),
        roughness=0.18,
        emission_color=(0.90, 0.48, 0.12),
        emission_strength=0.18,
    )

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()

    # Orientation note: Blender -Y maps to glTF +Z (forward), Blender +Z maps to glTF +Y (up)!
    # So build nose pointing toward -Y (so in Godot +Z is forward along velocity!).

    # 1. Sculpted lofted body from tail base (+Y = +0.14) -> plump breast -> neck -> rounded head (-Y = -0.17)
    # Each station: (y_pos, z_center, rx_width, rz_height, uv_region_u, uv_v)
    stations = [
        ( 0.135,  0.005, 0.022, 0.014, 0.16, 0.20),  # tail root
        ( 0.075,  0.004, 0.052, 0.044, 0.16, 0.42),  # rump
        ( 0.005,  0.000, 0.068, 0.058, 0.16, 0.65),  # broad torso
        (-0.068,  0.008, 0.062, 0.056, 0.16, 0.85),  # plump chest
        (-0.108,  0.036, 0.036, 0.036, 0.82, 0.42),  # iridescent emerald-violet neck collar!
        (-0.142,  0.058, 0.030, 0.028, 0.82, 0.18),  # head crown
        (-0.168,  0.052, 0.014, 0.012, 0.82, 0.12),  # forehead / cere
    ]
    n_ring = 8
    rings: List[List[bmesh.types.BMVert]] = []
    for y_p, z_c, rx, rz, _u_reg, _v_val in stations:
        ring = []
        for i in range(n_ring):
            ang = (i / float(n_ring)) * math.tau
            vx = math.cos(ang) * rx
            vz = z_c + math.sin(ang) * rz
            ring.append(bm.verts.new((vx, y_p, vz)))
        rings.append(ring)

    for k in range(len(rings) - 1):
        r0, r1 = rings[k], rings[k + 1]
        u_reg = stations[k + 1][4]
        v0 = stations[k][5]
        v1 = stations[k + 1][5]
        for i in range(n_ring):
            j = (i + 1) % n_ring
            f = bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
            f.material_index = 0
            f.smooth = True
            # Vary U slightly across top vs underside so belly looks lighter!
            top_fac = 0.5 - 0.5 * math.sin(((i + 0.5) / float(n_ring)) * math.tau)
            u_a = u_reg + (0.04 if top_fac > 0.5 else -0.04)
            for loop, uv in zip(f.loops, [(u_a, v0), (u_a + 0.02, v0), (u_a + 0.02, v1), (u_a, v1)]):
                loop[uv_layer].uv = uv

    # Cap nose tip and tail root
    nose_tip = bm.verts.new((0.0, -0.180, 0.050))
    for i in range(n_ring):
        j = (i + 1) % n_ring
        f = bm.faces.new((rings[-1][i], rings[-1][j], nose_tip))
        f.material_index = 0
        f.smooth = True
        for loop in f.loops:
            loop[uv_layer].uv = (0.80, 0.10)

    # Tapered dark pigeon beak pointing forward (-Y)
    bm_add_cyl(bm, (0.0, -0.168, 0.050), (0.0, -0.206, 0.044), 0.011, 0.002, segments=5, mat_idx=1, smooth=True)

    # Crisp amber side eyes
    for sx in (-1.0, 1.0):
        bm_add_uv_sphere(bm, (sx * 0.025, -0.148, 0.062), 0.007, u_segs=6, v_rings=4, mat_idx=2)

    # 2. Fanned Slate-and-Charcoal Tail Feathers (+Y = +0.13 -> +0.27)
    tail_v = [
        bm.verts.new((-0.024, 0.125, 0.008)),
        bm.verts.new(( 0.024, 0.125, 0.008)),
        bm.verts.new(( 0.062, 0.258, 0.018)),
        bm.verts.new(( 0.000, 0.272, 0.020)),
        bm.verts.new((-0.062, 0.258, 0.018)),
    ]
    # Split fan into 2 clean quads with dark-tipped tail UVs (u ~ 0.84, v 0.72 -> 0.94)
    ft1 = bm.faces.new((tail_v[0], tail_v[1], tail_v[3], tail_v[4]))
    ft2 = bm.faces.new((tail_v[1], tail_v[2], tail_v[3]))
    for f, fuvs in (
        (ft1, [(0.82, 0.28), (0.86, 0.28), (0.86, 0.05), (0.82, 0.05)]),
        (ft2, [(0.86, 0.28), (0.90, 0.05), (0.86, 0.05)]),
    ):
        f.material_index = 0
        f.smooth = False
        for loop, uv in zip(f.loops, fuvs):
            loop[uv_layer].uv = uv

    # 3. Sculpted Swept Gliding Wings (left -X & right +X, gentle graceful dihedral lift!)
    # 4 span stations from shoulder -> inner covert -> wrist -> swept wingtip with thickness for crisp silhouette!
    for side in (-1.0, 1.0):
        # Each station: (x_span, y_lead, y_trail, z_top, z_bot, uv_u)
        w_stations = [
            (side * 0.050, -0.062, 0.065,  0.030,  0.010, 0.37),
            (side * 0.145, -0.072, 0.078,  0.068,  0.052, 0.46),
            (side * 0.245, -0.045, 0.095,  0.095,  0.084, 0.56),
            (side * 0.320,  0.015, 0.105,  0.086,  0.080, 0.64),
        ]
        # Build upper & lower airfoil strips (clean low-poly ~44 tris per wing!)
        top_l, top_t, bot_l, bot_t = [], [], [], []
        for wx, yl, yt, zt, zb, _uu in w_stations:
            top_l.append(bm.verts.new((wx, yl, zt)))
            top_t.append(bm.verts.new((wx, yt, zt - 0.006)))
            bot_l.append(bm.verts.new((wx, yl, zb)))
            bot_t.append(bm.verts.new((wx, yt, zb)))

        for k in range(len(w_stations) - 1):
            u0 = w_stations[k][5]
            u1 = w_stations[k + 1][5]
            # Upper wing surface: leading edge = v_blender 0.88 (top dove-grey), trailing = v_blender 0.12 (twin dark bars + dark primaries!)
            quads = [
                # Top surface
                ((top_l[k], top_l[k + 1], top_t[k + 1], top_t[k]) if side > 0 else (top_l[k + 1], top_l[k], top_t[k], top_t[k + 1]),
                 [(u0, 0.88), (u1, 0.88), (u1, 0.12), (u0, 0.12)] if side > 0 else [(u1, 0.88), (u0, 0.88), (u0, 0.12), (u1, 0.12)]),
                # Bottom surface
                ((bot_l[k + 1], bot_l[k], bot_t[k], bot_t[k + 1]) if side > 0 else (bot_l[k], bot_l[k + 1], bot_t[k + 1], bot_t[k]),
                 [(0.18, 0.20), (0.24, 0.20), (0.24, 0.08), (0.18, 0.08)]),
                # Leading edge bevel
                ((bot_l[k], bot_l[k + 1], top_l[k + 1], top_l[k]) if side > 0 else (bot_l[k + 1], bot_l[k], top_l[k], top_l[k + 1]),
                 [(u0, 0.90), (u1, 0.90), (u1, 0.85), (u0, 0.85)]),
                # Trailing edge closure
                ((top_t[k], top_t[k + 1], bot_t[k + 1], bot_t[k]) if side > 0 else (top_t[k + 1], top_t[k], bot_t[k], bot_t[k + 1]),
                 [(u0, 0.14), (u1, 0.14), (u1, 0.08), (u0, 0.08)]),
            ]
            for qv, quv in quads:
                try:
                    f = bm.faces.new(qv)
                    f.material_index = 0
                    f.smooth = True
                    for loop, uv in zip(f.loops, quv):
                        loop[uv_layer].uv = uv
                except ValueError:
                    pass
        # Cap wingtip cleanly
        try:
            ftip = bm.faces.new(
                (bot_l[-1], bot_t[-1], top_t[-1], top_l[-1]) if side > 0 else (bot_t[-1], bot_l[-1], top_l[-1], top_t[-1])
            )
            ftip.material_index = 0
            for loop in ftip.loops:
                loop[uv_layer].uv = (0.63, 0.88)
        except ValueError:
            pass

    # Center pigeon vertically around z=0 for clean aerial MultiMesh flight!
    return finalize_object(
        "NYCPigeon",
        bm,
        [mat_plumage, mat_beak, mat_eye],
        uv_tile_m=0.0,  # preserve our exact painted feather atlas UVs!
        seat_on_z0=False,
    )


# ---------------------------------------------------------------------------
# EEVEE Multi-Panel Studio Contact Sheet Renderer
# ---------------------------------------------------------------------------

def render_contact_sheet(
    panels: Sequence[Tuple[str, Sequence[bpy.types.Object], Vector]],
    out_png: Path,
    cols: int = 3,
    rows: int = 2,
    tile_w: int = 460,
    tile_h: int = 460,
    bg_color: Tuple[float, float, float] = (0.18, 0.21, 0.26),
) -> None:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = tile_w
    scene.render.resolution_y = tile_h
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"

    world = bpy.data.worlds.new("ExtraPreviewWorld")
    world.use_nodes = True
    scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (*bg_color, 1.0)
        bg.inputs["Strength"].default_value = 0.90

    for lname, energy, col, rot_deg in (
        ("KeySun", 3.6, (1.0, 0.96, 0.90), (48, 0, 36)),
        ("FillSun", 1.4, (0.82, 0.90, 1.0), (58, 0, -64)),
        ("RimSun", 1.8, (1.0, 0.95, 0.88), (44, 0, 165)),
    ):
        ld = bpy.data.lights.new(lname, type="SUN")
        ld.energy = energy
        ld.color = col
        lo = bpy.data.objects.new(lname, ld)
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        scene.collection.objects.link(lo)

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 45.0
    cam_data.clip_start = 0.02
    cam_data.clip_end = 500.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=1.0, depth=0.02, location=(0, 0, -0.011))
    ground = bpy.context.active_object
    gmat = make_pbr_mat("StudioFloor", base_color=(0.28, 0.30, 0.34), roughness=0.88)
    ground.data.materials.append(gmat)

    all_scene_meshes = [o for o in scene.objects if o.type == "MESH" and o != ground]
    grid = np.zeros((rows * tile_h, cols * tile_w, 4), dtype=np.float32)
    grid[..., :3] = bg_color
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

        # Hide studio floor for aerial gliding pigeon so wings read crisply against sky backdrop!
        is_flying = any(o.name == "NYCPigeon" for o in objs)
        ground.hide_render = is_flying
        if not is_flying:
            ground.scale = (radius * 2.2, radius * 2.2, 1.0)
            ground.location = (center.x, center.y, bmin.z - 0.012)

        vdir = view_dir.normalized()
        dist = radius * 2.95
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
    print(f"  [preview] Saved {out_png}")


# ---------------------------------------------------------------------------
# Main Entrypoint
# ---------------------------------------------------------------------------

def main() -> int:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Build 5 extra sculpted NYC street-life GLB props via Blender 5.2.")
    parser.add_argument("--cache-dir", type=Path, default=DEFAULT_CACHE_DIR)
    parser.add_argument("--textures-dir", type=Path, default=DEFAULT_TEXTURES_DIR)
    parser.add_argument("--props-out", type=Path, default=DEFAULT_PROPS_OUT)
    parser.add_argument("--previews-out", type=Path, default=DEFAULT_PREVIEWS_OUT)
    args = parser.parse_args(argv)

    t0 = time.perf_counter()
    clear_scene()
    tex = prepare_extra_textures(args.cache_dir.resolve(), args.textures_dir.resolve(), args.props_out.resolve())

    report: Dict[str, Dict] = {}

    alamo = build_nyc_alamo_cube(tex)
    report["nyc_alamo_cube.glb"] = export_glb([alamo], args.props_out / "nyc_alamo_cube.glb")

    subway = build_nyc_subway_entrance(tex)
    report["nyc_subway_entrance.glb"] = export_glb([subway], args.props_out / "nyc_subway_entrance.glb")

    cafe = build_nyc_cafe_awning_set(tex)
    report["nyc_cafe_awning_set.glb"] = export_glb([cafe], args.props_out / "nyc_cafe_awning_set.glb")

    signal = build_nyc_traffic_signal(tex)
    report["nyc_traffic_signal.glb"] = export_glb([signal], args.props_out / "nyc_traffic_signal.glb")

    pigeon = build_nyc_pigeon(tex)
    report["nyc_pigeon.glb"] = export_glb([pigeon], args.props_out / "nyc_pigeon.glb")

    render_contact_sheet(
        [
            ("Alamo Cube Hero", [alamo], Vector((0.62, -0.74, 0.28))),
            ("Subway Entrance", [subway], Vector((0.58, -0.78, 0.28))),
            ("Cafe Awning Set", [cafe], Vector((0.46, -0.84, 0.28))),
            ("Traffic Signal", [signal], Vector((0.42, -0.86, 0.20))),
            ("Pigeon Top 3/4", [pigeon], Vector((0.55, -0.68, 0.52))),
            ("Pigeon Side Glide", [pigeon], Vector((0.86, -0.45, 0.22))),
        ],
        args.previews_out / "06_nyc_extra_street_props.png",
        cols=3,
        rows=2,
        tile_w=460,
        tile_h=460,
    )

    dt = time.perf_counter() - t0
    print(f"[build_nyc_extra_props] Finished all 5 props + contact sheet in {dt:.1f}s")
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
